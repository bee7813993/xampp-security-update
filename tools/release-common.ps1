<#
    自動リリース（.github\workflows\auto-release.yml）の各段階が使う関数です。
    単独では実行せず、tools フォルダのスクリプトからドットソースで読み込みます。

    - 上流（php.net、Apache Lounge、MariaDB、phpMyAdmin、curl.se、PEAR、Apache Friends）の新しい版を調べる
    - 自動で入れ替えてよい変化かを決める（だめなものは Issue で人に知らせる）
    - 更新スクリプトのピン（入れ替え先の版、ファイル名、SHA-256、URL）と README を書き換える
    - リリースノートを作る
#>

$ToolsDir = $PSScriptRoot
$RepoRoot = Split-Path -Parent $ToolsDir
. (Join-Path $RepoRoot 'xampp-update-common.ps1')
. (Join-Path $ToolsDir 'pins.ps1')

$UserAgent = 'xampp-security-update-version-check'
$Jst = [TimeSpan]::FromHours(9)
# gh と git の出力（日本語を含む）を UTF-8 として読む
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)

# ---------------------------------------------------------------------------
# 小さな道具
# ---------------------------------------------------------------------------

function Write-Utf8File([string]$Path, [string]$Text, [switch]$Bom) {
    $dir = Split-Path -Parent $Path
    if ($dir) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding([bool]$Bom)))
}

function Test-FileBom([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    return ($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB) -and ($bytes[2] -eq 0xBF)
}

function Assert-Match([string]$Value, [string]$Pattern, [string]$Label) {
    if ($Value -cnotmatch $Pattern) {
        throw "$Label の値が想定と違います: '$Value'"
    }
}

function Assert-VersionText([string]$Value, [string]$Label) {
    Assert-Match $Value '^\d+\.\d+\.\d+$' $Label
}

function Assert-Sha256Text([string]$Value, [string]$Label) {
    Assert-Match $Value '^[0-9A-Fa-f]{64}$' "$Label の SHA-256"
}

function Compare-VersionText([string]$Left, [string]$Right) {
    return ([version]$Left).CompareTo([version]$Right)
}

function Get-SeriesText([string]$Version) {
    return (($Version -split '\.')[0..1]) -join '.'
}

function ConvertTo-DateTimeOffset([string]$Text) {
    $value = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$value)) {
        return $value
    }
    throw "日時を読めません: '$Text'"
}

function Format-JstDate([DateTimeOffset]$Value) {
    return $Value.ToOffset($Jst).ToString('yyyy-MM-dd')
}

# 日本語の並べ方（2 つは「A と B」、3 つ以上は「A、B、C」）
function Join-JapaneseList([string[]]$Items) {
    $list = @($Items | Where-Object { $_ })
    if ($list.Count -eq 2) {
        return '{0} と {1}' -f $list[0], $list[1]
    }
    return $list -join '、'
}

function Invoke-Checked([string]$FilePath, [string[]]$Arguments) {
    $result = Invoke-Native $FilePath $Arguments
    if ($result.ExitCode -ne 0) {
        throw ('{0} {1} が失敗しました（終了コード {2}）: {3}' -f (Split-Path -Leaf $FilePath), ($Arguments -join ' '), $result.ExitCode, $result.Output.Trim())
    }
    return $result.Output
}

function Invoke-Git([string[]]$Arguments) {
    return Invoke-Checked 'git' (@('-C', $RepoRoot) + $Arguments)
}

function Invoke-Gh([string[]]$Arguments) {
    return Invoke-Checked 'gh' $Arguments
}

# GitHub Actions のステップの出力
function Set-StepOutput([string]$Name, [string]$Value) {
    if ($env:GITHUB_OUTPUT) {
        [IO.File]::AppendAllText($env:GITHUB_OUTPUT, "$Name=$Value`n", (New-Object Text.UTF8Encoding($false)))
    }
    Write-Info "$Name = $Value"
}

# GitHub Actions の実行結果の画面（ジョブの概要）に Markdown を足す
function Add-StepSummary([string]$Markdown) {
    if ($env:GITHUB_STEP_SUMMARY) {
        [IO.File]::AppendAllText($env:GITHUB_STEP_SUMMARY, $Markdown + "`n", (New-Object Text.UTF8Encoding($false)))
    }
}

function Get-Repository {
    if ($env:GITHUB_REPOSITORY) {
        return $env:GITHUB_REPOSITORY
    }
    $url = (Invoke-Git @('remote', 'get-url', 'origin')).Trim()
    if ($url -match 'github\.com[:/]([^/]+/[^/]+?)(\.git)?$') {
        return $Matches[1]
    }
    throw "GitHub のリポジトリが分かりません: $url"
}

# ---------------------------------------------------------------------------
# HTTP
# ---------------------------------------------------------------------------

$HttpCache = @{}

function Invoke-HttpText([string]$Url) {
    if ($HttpCache.ContainsKey($Url)) {
        return $HttpCache[$Url]
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $failure = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers @{ 'User-Agent' = $UserAgent } -TimeoutSec 90
            $content = $response.Content
            if ($content -is [byte[]]) {
                $content = [Text.Encoding]::UTF8.GetString($content)
            }
            $HttpCache[$Url] = [string]$content
            return $HttpCache[$Url]
        } catch {
            $failure = $_.Exception.Message
            Start-Sleep -Seconds (10 * $attempt)
        }
    }
    throw "$Url を取得できません: $failure"
}

function Invoke-HttpJson([string]$Url) {
    return (Invoke-HttpText $Url) | ConvertFrom-Json
}

# GitHub の API。GitHub Actions では GH_TOKEN を付けて、回数の制限にかからないようにする
function Invoke-GitHubApi([string]$Path) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'User-Agent' = $UserAgent; 'Accept' = 'application/vnd.github+json' }
    if ($env:GH_TOKEN) {
        $headers['Authorization'] = "Bearer $env:GH_TOKEN"
    }
    $url = "https://api.github.com/$Path"
    $failure = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $response = Invoke-WebRequest -Uri $url -UseBasicParsing -Headers $headers -TimeoutSec 60
            $content = $response.Content
            if ($content -is [byte[]]) {
                $content = [Text.Encoding]::UTF8.GetString($content)
            }
            return $content | ConvertFrom-Json
        } catch {
            $failure = $_.Exception.Message
            Start-Sleep -Seconds (10 * $attempt)
        }
    }
    throw "$url を取得できません: $failure"
}

# HTML の一部を、タグを除いた 1 行の文字列にする
function ConvertFrom-HtmlText([string]$Html) {
    $text = [Net.WebUtility]::HtmlDecode([regex]::Replace($Html, '<[^>]+>', ' '))
    return ([regex]::Replace($text, '\s+', ' ')).Trim()
}

# 更新日時（Last-Modified）。取れなければ $null
function Get-HttpLastModified([string]$Url) {
    try {
        $response = Invoke-WebRequest -Uri $Url -Method Head -UseBasicParsing -Headers @{ 'User-Agent' = $UserAgent } -TimeoutSec 60
        $value = $response.Headers['Last-Modified']
        if ($value -is [array]) {
            $value = $value[0]
        }
        if ($value) {
            return ConvertTo-DateTimeOffset ([string]$value)
        }
    } catch {
        Write-Info "Last-Modified を取得できません: $Url（$($_.Exception.Message)）"
    }
    return $null
}

# 一時ファイルに取得して SHA-256 を返す
function Get-RemoteFileHash([string]$Url) {
    $temp = [IO.Path]::GetTempFileName()
    try {
        $curl = Join-Path (Get-SystemDir) 'curl.exe'
        Invoke-Checked $curl @('-fsSL', '--retry', '2', '-A', $UserAgent, '-o', $temp, $Url) | Out-Null
        return (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash
    } finally {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------------------
# 上流の最新版
# ---------------------------------------------------------------------------

# php.net の Windows 版（スレッドセーフ版、x64）。Toolset は vs16、vs17 など
function Get-UpstreamPhp([string]$Series, [string]$Toolset) {
    $json = Invoke-HttpJson 'https://downloads.php.net/~windows/releases/releases.json'
    $entry = $json.PSObject.Properties[$Series]
    if (-not $entry) {
        return [pscustomobject]@{ Missing = $true; Toolsets = @() }
    }
    $entry = $entry.Value
    $version = [string]$entry.version
    Assert-VersionText $version "PHP $Series"
    if ((Get-SeriesText $version) -ne $Series) {
        throw "PHP $Series の版が $version になっています。"
    }
    $toolsets = @($entry.PSObject.Properties | Where-Object { $_.Name -match '^ts-(vs\d+)-x64$' } | ForEach-Object { $Matches[1] })
    $build = $entry.PSObject.Properties["ts-$Toolset-x64"]
    if (-not $build) {
        return [pscustomobject]@{ Missing = $false; Version = $version; Toolsets = $toolsets; File = $null }
    }
    $build = $build.Value
    $file = [string]$build.zip.path
    Assert-Match $file ('^php-{0}-Win32-{1}-x64\.zip$' -f [regex]::Escape($version), $Toolset) "PHP $version のファイル名"
    $sha = [string]$build.zip.sha256
    Assert-Sha256Text $sha $file
    return [pscustomobject]@{
        Missing    = $false
        Version    = $version
        Toolsets   = $toolsets
        File       = $file
        Sha256     = $sha.ToLowerInvariant()
        Urls       = @("https://downloads.php.net/~windows/releases/$file", "https://downloads.php.net/~windows/releases/archives/$file")
        ReleasedAt = (ConvertTo-DateTimeOffset ([string]$build.mtime)).ToString('o')
    }
}

# Apache Lounge の Windows 版（Toolset は VS18 など）。同じ版でもビルドし直されることがある（ファイル名の日付が変わる）
function Get-UpstreamApache([string]$Toolset, [string]$Repository) {
    $page = Invoke-HttpText 'https://www.apachelounge.com/download/'
    $links = @([regex]::Matches($page, 'href="(/download/(VS\d+)/binaries/(httpd-(\d+\.\d+\.\d+)-(\d{6})-Win64-(VS\d+)\.zip))"') | ForEach-Object {
        [pscustomobject]@{ Path = $_.Groups[1].Value; File = $_.Groups[3].Value; Version = $_.Groups[4].Value; Build = $_.Groups[5].Value; Toolset = $_.Groups[6].Value }
    })
    $toolsets = @($links | ForEach-Object Toolset | Select-Object -Unique)
    $candidates = @($links | Where-Object { $_.Toolset -eq $Toolset } | Sort-Object @{ Expression = { [version]$_.Version } }, Build -Descending)
    if ($candidates.Count -eq 0) {
        return [pscustomobject]@{ Missing = $true; Toolsets = $toolsets }
    }
    $latest = $candidates[0]
    $url = 'https://www.apachelounge.com' + $latest.Path
    $checksums = Invoke-HttpText "$url.txt"
    $pattern = 'SHA256-Checksum for:\s*{0}:\s*([0-9A-Fa-f]{{64}})' -f [regex]::Escape($latest.File)
    if ($checksums -notmatch $pattern) {
        throw "$($latest.File).txt に SHA-256 がありません。"
    }
    $released = Get-HttpLastModified $url
    if (-not $released) {
        $released = New-Object DateTimeOffset ([datetime]::ParseExact($latest.Build, 'yyMMdd', [Globalization.CultureInfo]::InvariantCulture)), ([TimeSpan]::Zero)
    }
    return [pscustomobject]@{
        Missing     = $false
        Toolsets    = $toolsets
        Version     = $latest.Version
        Build       = $latest.Build
        File        = $latest.File
        Sha256      = $Matches[1].ToUpperInvariant()
        Urls        = @($url, "https://github.com/$Repository/releases/download/mirror-httpd-$($latest.Version)-$($latest.Build)/$($latest.File)")
        ChecksumUrl = "$url.txt"
        ReleasedAt  = $released.ToString('o')
    }
}

# MariaDB の系列（10.11 など）の最新版
function Get-UpstreamMariaDb([string]$Series) {
    $list = Invoke-HttpJson "https://downloads.mariadb.org/rest-api/mariadb/$Series/"
    $releases = @($list.releases.PSObject.Properties | Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' -and (Get-SeriesText $_.Name) -eq $Series } |
        Sort-Object @{ Expression = { [version]$_.Name } } -Descending)
    if ($releases.Count -eq 0) {
        return [pscustomobject]@{ Missing = $true }
    }
    $version = $releases[0].Name
    $detail = Invoke-HttpJson "https://downloads.mariadb.org/rest-api/mariadb/$version/"
    $data = $detail.release_data.PSObject.Properties[$version].Value
    $files = @($data.files)
    $zipName = "mariadb-$version-winx64.zip"
    $zip = @($files | Where-Object { $_.file_name -eq $zipName })
    $sourceName = "mariadb-$version.tar.gz"
    $source = @($files | Where-Object { $_.file_name -eq $sourceName })
    if ($zip.Count -ne 1 -or $source.Count -ne 1) {
        throw "MariaDB $version の $zipName か $sourceName が見つかりません。"
    }
    $sha = [string]$zip[0].checksum.sha256sum
    Assert-Sha256Text $sha $zipName
    $sourceSha = [string]$source[0].checksum.sha256sum
    Assert-Sha256Text $sourceSha $sourceName
    return [pscustomobject]@{
        Missing      = $false
        Version      = $version
        File         = $zipName
        Folder       = "mariadb-$version-winx64"
        Sha256       = $sha.ToUpperInvariant()
        Urls         = @("https://archive.mariadb.org/mariadb-$version/winx64-packages/$zipName", "https://downloads.mariadb.org/rest-api/mariadb/$version/$zipName")
        ReleasedAt   = (ConvertTo-DateTimeOffset ([string]$data.date_of_release)).ToString('o')
        SourceFile   = $sourceName
        SourceSha256 = $sourceSha.ToUpperInvariant()
        SourceUrls   = @("https://archive.mariadb.org/mariadb-$version/source/$sourceName", "https://downloads.mariadb.org/rest-api/mariadb/$version/$sourceName")
    }
}

function Get-PhpMyAdminFile([string]$Version, [string]$Name) {
    $url = "https://files.phpmyadmin.net/phpMyAdmin/$Version/$Name"
    $text = Invoke-HttpText "$url.sha256"
    if ($text -notmatch '^\s*([0-9A-Fa-f]{64})') {
        throw "$Name.sha256 を読めません。"
    }
    return [pscustomobject]@{ File = $Name; Sha256 = $Matches[1].ToUpperInvariant(); Urls = @($url) }
}

# phpMyAdmin の、$Branch（5.2 など）の最新版と、それより新しい系列
function Get-UpstreamPhpMyAdmin([string]$Branch) {
    $json = Invoke-HttpJson 'https://www.phpmyadmin.net/home_page/version.json'
    $releases = @($json.releases | Where-Object { [string]$_.version -match '^\d+\.\d+\.\d+$' })
    $same = @($releases | Where-Object { (Get-SeriesText $_.version) -eq $Branch } | Sort-Object @{ Expression = { [version]$_.version } } -Descending)
    $newer = @($releases | Where-Object { [version](Get-SeriesText $_.version) -gt [version]$Branch } | ForEach-Object { [string]$_.version })
    if ($same.Count -eq 0) {
        return [pscustomobject]@{ Missing = $true; NewerBranches = $newer }
    }
    $version = [string]$same[0].version
    $zip = Get-PhpMyAdminFile $version "phpMyAdmin-$version-all-languages.zip"
    $source = Get-PhpMyAdminFile $version "phpMyAdmin-$version-source.tar.xz"
    $released = $null
    if ([string]$json.version -eq $version -and $json.date) {
        $released = (ConvertTo-DateTimeOffset ([string]$json.date)).ToString('o')
    } elseif ($same[0].PSObject.Properties['date'] -and $same[0].date) {
        $released = (ConvertTo-DateTimeOffset ([string]$same[0].date)).ToString('o')
    }
    return [pscustomobject]@{
        Missing       = $false
        Version       = $version
        File          = $zip.File
        Folder        = "phpMyAdmin-$version-all-languages"
        Sha256        = $zip.Sha256
        Urls          = $zip.Urls
        ReleasedAt    = $released
        SourceFile    = $source.File
        SourceSha256  = $source.Sha256
        SourceUrls    = $source.Urls
        NewerBranches = $newer
    }
}

# curl.se の CA バンドル。最新の cacert.pem の SHA-256 と、日付付きのファイルの SHA-256 が一致するものを使う
function Get-UpstreamCaBundle {
    $text = Invoke-HttpText 'https://curl.se/ca/cacert.pem.sha256'
    if ($text -notmatch '^\s*([0-9A-Fa-f]{64})') {
        throw 'cacert.pem.sha256 を読めません。'
    }
    $sha = $Matches[1].ToUpperInvariant()
    $page = Invoke-HttpText 'https://curl.se/docs/caextract.html'
    $dates = @([regex]::Matches($page, 'cacert-(\d{4}-\d{2}-\d{2})\.pem') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | Sort-Object -Descending)
    if ($dates.Count -eq 0) {
        throw 'curl.se の CA バンドルの一覧を読めません。'
    }
    $date = $dates[0]
    $url = "https://curl.se/ca/cacert-$date.pem"
    $actual = Get-RemoteFileHash $url
    if ($actual -ne $sha) {
        throw "curl.se の cacert-$date.pem が、最新の cacert.pem と違います（一覧の更新待ちかもしれません）。"
    }
    return [pscustomobject]@{
        Missing    = $false
        Version    = $date
        File       = "cacert-$date.pem"
        Sha256     = $sha
        Urls       = @($url)
        ReleasedAt = (ConvertTo-DateTimeOffset "${date}T00:00:00Z").ToString('o')
    }
}

# PEAR の Archive_Tar（新しい版が出たら、人が確かめて入れ替える）。PEAR は 2026 年に終了し、pear.php.net は過去の配布物を
# 残すだけになったため、開発が続いている GitHub の pear/Archive_Tar のリリースで調べる
function Get-UpstreamArchiveTar {
    $release = Invoke-GitHubApi 'repos/pear/Archive_Tar/releases/latest'
    $version = ([string]$release.tag_name).TrimStart('v')
    Assert-VersionText $version 'Archive_Tar'
    return [pscustomobject]@{ Missing = $false; Version = $version; Url = [string]$release.html_url; ReleasedAt = [string]$release.published_at }
}

# Apache Friends が配布している公式の XAMPP for Windows。ダウンロードページの Windows 版の表の行ごとに、版、作り直しの番号
# （インストーラーのファイル名の末尾の番号。xampp-windows-x64-8.5.13-2-VS17-installer.exe の 2）、同梱の部品（What's Included?）を読む
function Get-UpstreamXampp {
    $page = Invoke-HttpText 'https://www.apachefriends.org/download.html'
    $installer = 'xampp-windows-x64-(\d+\.\d+\.\d+)-(\d+)-V[SC]\d+-installer\.exe'
    $rows = @()
    foreach ($match in [regex]::Matches($page, '(?s)<tr>\s*<td[^>]*>\s*(\d+\.\d+\.\d+) / PHP \d+\.\d+\.\d+\s*</td>(.*?)</tr>')) {
        $rest = $match.Groups[2].Value
        $link = [regex]::Match($rest, 'href="([^"]*/XAMPP%20Windows/[^"]*?(' + $installer + '))"')
        if (-not $link.Success) {
            continue
        }
        $includes = ''
        $notes = [regex]::Match($rest, 'data-dropdown="([^"]+)"')
        if ($notes.Success) {
            $block = [regex]::Match($page, '(?s)id="' + [regex]::Escape($notes.Groups[1].Value) + '"[^>]*>(.*?)</(?:div|ul)>')
            if ($block.Success) {
                $includes = ConvertFrom-HtmlText $block.Groups[1].Value
            }
        }
        $rows += [pscustomobject]@{ Version = $link.Groups[3].Value; Build = [int]$link.Groups[4].Value; File = $link.Groups[2].Value; Includes = $includes }
    }
    if ($rows.Count -eq 0) {
        # 表の形が変わったときは、インストーラーのファイル名だけから読む
        foreach ($match in [regex]::Matches($page, $installer)) {
            $rows += [pscustomobject]@{ Version = $match.Groups[1].Value; Build = [int]$match.Groups[2].Value; File = $match.Value; Includes = '' }
        }
    }
    if ($rows.Count -eq 0) {
        throw 'Apache Friends のダウンロードページから、XAMPP for Windows の版を読めません。'
    }
    # 同じ版が複数あれば、作り直しの番号がいちばん大きいもの
    $latest = @($rows | Group-Object Version | ForEach-Object { @($_.Group | Sort-Object Build -Descending)[0] } | Sort-Object @{ Expression = { [version]$_.Version } })
    return [pscustomobject]@{ Missing = $false; Versions = @($latest | ForEach-Object Version); Rows = $latest }
}

# もとにする公式の XAMPP $Base の、確かめ済みの作り直しの番号（tools\pins.ps1 の ReviewedBuild。なければ、使っている配布物のファイル名の番号）
function Get-ReviewedXamppBuild([string]$Base) {
    $info = $XamppBases[$Base]
    if ($info.ContainsKey('ReviewedBuild')) {
        return [int]$info.ReviewedBuild
    }
    if ($info.Download.File -match '^xampp-windows-x64-\d+\.\d+\.\d+-(\d+)-') {
        return [int]$Matches[1]
    }
    return 0
}

# PHP の系列ごとのサポート期限（php.net）
function Get-UpstreamPhpState {
    $json = Invoke-HttpJson 'https://www.php.net/releases/states.php'
    $states = [ordered]@{}
    foreach ($major in $json.PSObject.Properties) {
        foreach ($series in $major.Value.PSObject.Properties) {
            $states[$series.Name] = [pscustomobject]@{ State = [string]$series.Value.state; SecurityEnd = [string]$series.Value.security_support_end }
        }
    }
    return [pscustomobject]@{ Missing = $false; Series = $states }
}

function Get-PhpToolset([string]$File) {
    if ($File -match '-Win32-(vs\d+)-x64\.zip$') {
        return $Matches[1]
    }
    throw "PHP のファイル名から、ビルドに使った Visual Studio の版を読めません: $File"
}

function Get-ApacheToolset([string]$File) {
    if ($File -match '^httpd-\d+\.\d+\.\d+-\d{6}-Win64-(VS\d+)\.zip$') {
        return $Matches[1]
    }
    throw "Apache のファイル名を読めません: $File"
}

function Get-ApacheBuild([string]$File) {
    if ($File -match '^httpd-\d+\.\d+\.\d+-(\d{6})-Win64-VS\d+\.zip$') {
        return $Matches[1]
    }
    throw "Apache のファイル名を読めません: $File"
}

# 上流をまとめて調べる。調べられなかったものは Errors に入れ、ほかは続ける
function Get-UpstreamState($Pins, [string]$Repository) {
    $state = [ordered]@{ Php = [ordered]@{}; MariaDb = [ordered]@{}; Errors = @() }
    $try = {
        param([string]$Source, [scriptblock]$Block)
        try {
            & $Block
        } catch {
            $state.Errors += [pscustomobject]@{ Source = $Source; Message = $_.Exception.Message }
            Write-Note "$Source を調べられませんでした: $($_.Exception.Message)"
            $null
        }
    }
    foreach ($series in $Pins.Php.Keys) {
        $toolset = Get-PhpToolset $Pins.Php[$series].File
        $state.Php[$series] = & $try 'php.net' { Get-UpstreamPhp $series $toolset }
    }
    $state.Apache = & $try 'Apache Lounge' { Get-UpstreamApache (Get-ApacheToolset $Pins.Apache.File) $Repository }
    foreach ($series in $Pins.MariaDb.Keys) {
        $state.MariaDb[$series] = & $try 'MariaDB' { Get-UpstreamMariaDb $series }
    }
    $state.PhpMyAdmin = & $try 'phpMyAdmin' { Get-UpstreamPhpMyAdmin (Get-SeriesText $Pins.PhpMyAdmin.Version) }
    $state.CaBundle = & $try 'curl.se' { Get-UpstreamCaBundle }
    $state.ArchiveTar = & $try 'PEAR' { Get-UpstreamArchiveTar }
    $state.Xampp = & $try 'Apache Friends' { Get-UpstreamXampp }
    $state.PhpState = & $try 'php.net（サポート期限）' { Get-UpstreamPhpState }
    return $state
}

# ---------------------------------------------------------------------------
# 自動で入れ替えるものを決める
# ---------------------------------------------------------------------------

function New-ManualItem([string]$Id, [string]$Title, [string]$Body) {
    return [pscustomobject]@{ Id = $Id; Title = "[自動リリース] $Title"; Body = $Body }
}

# 上流で公開されてから $MinAgeHours たったか（公開日時が分からなければ、たったものとする）
function Test-Settled($Upstream, [int]$MinAgeHours, [DateTimeOffset]$Now) {
    if (-not $Upstream.ReleasedAt) {
        return $true
    }
    $released = ConvertTo-DateTimeOffset ([string]$Upstream.ReleasedAt)
    return ($Now - $released).TotalHours -ge $MinAgeHours
}

# $Upstream と今のピンを比べて、自動で入れ替えるもの（Auto）、公開から時間がたつのを待つもの（Waiting）、
# 人が確かめるもの（Manual）に分ける
function Get-UpdatePlan($Pins, $Upstream, [int]$MinAgeHours, [DateTimeOffset]$Now) {
    $plan = [ordered]@{
        Auto    = @()
        Waiting = @()
        Manual  = @()
        Errors  = @($Upstream.Errors)
    }
    $consider = {
        param([string]$Kind, [string]$Series, [string]$Label, $Pinned, $Latest, [string]$FromText, [string]$ToText, [int]$Order)
        if (-not $Latest -or $Latest.Missing) {
            return
        }
        if ($Order -lt 0) {
            $plan.Manual += New-ManualItem "older-$Kind-$Series" "$Label の上流の最新版（$ToText）が、このリポジトリの版（$FromText）より古くなっています" (
                "上流で $Label の版が取り下げられた可能性があります。自動リリースでは入れ替えません。`n`n" +
                "- このリポジトリの版: $FromText`n- 上流の最新版: $ToText`n`n上流の告知を確かめてください。")
            return
        }
        if ($Order -eq 0) {
            if ($Pinned.Sha256 -ne $Latest.Sha256) {
                $plan.Manual += New-ManualItem "hash-$Kind-$Series-$ToText" "$Label $ToText の SHA-256 が変わりました" (
                    "同じファイル名（``$($Latest.File)``）のまま、上流が公開している SHA-256 が変わりました。自動リリースでは入れ替えません。`n`n" +
                    "- このリポジトリの値: ``$($Pinned.Sha256)```n- 上流の値: ``$($Latest.Sha256)```n`n" +
                    "上流が作り直した理由（告知など）を確かめてから、手で更新するか、このまま閉じてください。")
            }
            return
        }
        $item = [pscustomobject]@{ Kind = $Kind; Series = $Series; Label = $Label; From = $FromText; To = $ToText; Upstream = $Latest }
        if (Test-Settled $Latest $MinAgeHours $Now) {
            $plan.Auto += $item
        } else {
            $plan.Waiting += $item
        }
    }

    foreach ($series in $Pins.Php.Keys) {
        $pinned = $Pins.Php[$series]
        $latest = $Upstream.Php[$series]
        if (-not $latest) {
            continue
        }
        if ($latest.Missing) {
            $plan.Manual += New-ManualItem "php-missing-$series" "php.net の Windows 版の一覧に PHP $series 系がありません" (
                "``https://downloads.php.net/~windows/releases/releases.json`` に PHP $series 系がなくなりました（サポートが終わった可能性があります）。`n" +
                "PHP $series 系の更新は自動では行えません。")
            continue
        }
        $toolset = Get-PhpToolset $pinned.File
        if (-not $latest.File) {
            $plan.Manual += New-ManualItem "php-toolset-$series-$($latest.Version)" "PHP $($latest.Version) の Windows 版の作り方が変わりました" (
                "PHP $series 系の最新版 $($latest.Version) に、これまでと同じ ``$toolset`` のスレッドセーフ版（x64）がありません（あるもの: $($latest.Toolsets -join ', ')）。`n" +
                "Visual C++ ランタイムや Apache との組み合わせを確かめる必要があるため、自動では入れ替えません。")
            continue
        }
        & $consider 'Php' $series "PHP $series 系" $pinned $latest $pinned.Version $latest.Version (Compare-VersionText $latest.Version $pinned.Version)
    }

    $apache = $Upstream.Apache
    if ($apache -and $apache.Missing) {
        $plan.Manual += New-ManualItem 'apache-toolset' "Apache Lounge に $(Get-ApacheToolset $Pins.Apache.File) の版がありません" (
            "Apache Lounge のダウンロードページに、これまでと同じ $(Get-ApacheToolset $Pins.Apache.File) の Windows 版が見つかりません（あるもの: $($apache.Toolsets -join ', ')）。`n" +
            'Visual C++ ランタイムの条件などが変わるため、自動では入れ替えません。')
    } elseif ($apache) {
        $pinnedBuild = Get-ApacheBuild $Pins.Apache.File
        $order = Compare-VersionText $apache.Version $Pins.Apache.Version
        if ($order -eq 0) {
            $order = [string]::CompareOrdinal($apache.Build, $pinnedBuild)
        }
        if ((Get-SeriesText $apache.Version) -ne (Get-SeriesText $Pins.Apache.Version)) {
            $plan.Manual += New-ManualItem "apache-series-$($apache.Version)" "Apache $($apache.Version) が出ました" (
                "Apache Lounge に Apache $($apache.Version) が出ました。$(Get-SeriesText $Pins.Apache.Version) 系以外への入れ替えは、自動では行いません。")
        } else {
            & $consider 'Apache' '' 'Apache' $Pins.Apache $apache ('{0}（{1} ビルド）' -f $Pins.Apache.Version, $pinnedBuild) ('{0}（{1} ビルド）' -f $apache.Version, $apache.Build) $order
        }
    }

    foreach ($series in $Pins.MariaDb.Keys) {
        $pinned = $Pins.MariaDb[$series]
        $latest = $Upstream.MariaDb[$series]
        if ($latest -and $latest.Missing) {
            $plan.Manual += New-ManualItem "mariadb-missing-$series" "MariaDB $series 系の版が見つかりません" 'MariaDB の REST API に、この系列の版がありません。'
            continue
        }
        if ($latest) {
            & $consider 'MariaDb' $series "MariaDB $series 系" $pinned $latest $pinned.Version $latest.Version (Compare-VersionText $latest.Version $pinned.Version)
        }
    }

    $pma = $Upstream.PhpMyAdmin
    if ($pma) {
        foreach ($version in @($pma.NewerBranches)) {
            $plan.Manual += New-ManualItem "phpmyadmin-$version" "phpMyAdmin $version が出ました" (
                "phpMyAdmin の新しい系列 $version が出ました。対応する PHP の版などを確かめる必要があるため、自動では入れ替えません" +
                "（$(Get-SeriesText $Pins.PhpMyAdmin.Version) 系の修正版は、自動で入れ替えます）。`n`nhttps://www.phpmyadmin.net/news/")
        }
        if (-not $pma.Missing) {
            & $consider 'PhpMyAdmin' '' 'phpMyAdmin' $Pins.PhpMyAdmin $pma $Pins.PhpMyAdmin.Version $pma.Version (Compare-VersionText $pma.Version $Pins.PhpMyAdmin.Version)
        }
    }

    $ca = $Upstream.CaBundle
    if ($ca) {
        & $consider 'CaBundle' '' 'CA バンドル' $Pins.CaBundle $ca "$($Pins.CaBundle.Version) 版" "$($ca.Version) 版" ([string]::CompareOrdinal($ca.Version, $Pins.CaBundle.Version))
    }

    $tar = $Upstream.ArchiveTar
    if ($tar -and (Compare-VersionText $tar.Version $Pins.ArchiveTar.Version) -gt 0) {
        $plan.Manual += New-ManualItem "archivetar-$($tar.Version)" "PEAR の Archive_Tar $($tar.Version) が出ました" (
            "GitHub の pear/Archive_Tar に $($tar.Version) が出ました（このリポジトリは $($Pins.ArchiveTar.Version)）。PEAR は終了したため、" +
            "pear.php.net に新しい版の配布物（.tgz）は出ません。リリースノートで修正の内容（セキュリティの修正か、新しい PHP への対応か）を確かめ、" +
            "入れ替えるときは、GitHub のタグの Archive/Tar.php を使うように update-xampp-php.ps1 の `$ArchiveTar を手で更新してください。`n`n" +
            $(if ($tar.PSObject.Properties['Url'] -and $tar.Url) { $tar.Url } else { 'https://github.com/pear/Archive_Tar/releases' }))
    }

    $xampp = $Upstream.Xampp
    if ($xampp) {
        $rows = @()
        if ($xampp.PSObject.Properties['Rows']) {
            $rows = @($xampp.Rows)
        } else {
            $rows = @($xampp.Versions | ForEach-Object { [pscustomobject]@{ Version = $_; Build = 0; File = ''; Includes = '' } })
        }
        $newestBase = @($XamppBases.Keys | Sort-Object @{ Expression = { [version]$_ } } -Descending)[0]
        foreach ($row in $rows) {
            $version = $row.Version
            $included = ''
            if ($row.Includes) {
                $included = "`n`n配布ページに書かれている同梱の部品: $($row.Includes)"
            }
            $newer = @($XamppBases.Keys | Where-Object { (Get-SeriesText $_) -eq (Get-SeriesText $version) -and (Compare-VersionText $version $_) -gt 0 })
            if ($newer.Count -gt 0 -or (Compare-VersionText (Get-SeriesText $version) (Get-SeriesText $newestBase)) -gt 0) {
                $plan.Manual += New-ManualItem "xampp-$version" "公式の XAMPP $version が出ました" (
                    "Apache Friends が XAMPP for Windows $version を公開しました。もとにする XAMPP の更新（build-package.ps1 の `$Bases、" +
                    "tools\pins.ps1 の `$XamppBases、インストーラーなど）は自動では行いません。`n`n" +
                    "それまでの間も、今の版（$($XamppBases.Keys -join ' / ')）をもとにした部品の更新は自動で続けます。$included`n`nhttps://www.apachefriends.org/download.html")
            }
            if ($XamppBases.Contains($version) -and $row.Build -gt (Get-ReviewedXamppBuild $version)) {
                $plan.Manual += New-ManualItem "xampp-rebuild-$version-$($row.Build)" "公式の XAMPP $version の作り直し版（$version-$($row.Build)）が出ました" (
                    "Apache Friends が XAMPP for Windows $version を作り直しました（$($row.File)）。同梱の部品が変わっている可能性があります。`n`n" +
                    "この作り直し版の XAMPP を、更新スクリプトとインストーラーで更新できるかを確かめてから、tools\pins.ps1 の `$XamppBases の " +
                    "ReviewedBuild を $($row.Build) にしてください（Rebuild に配布物を書くと、自動リリースの確認に作り直し版からの更新が加わります）。" +
                    "$included`n`nhttps://www.apachefriends.org/download.html")
            }
        }
    }

    $phpState = $Upstream.PhpState
    if ($phpState) {
        foreach ($series in $Pins.Php.Keys) {
            $state = $phpState.Series[$series]
            if ($state -and $state.SecurityEnd -and (ConvertTo-DateTimeOffset $state.SecurityEnd) -lt $Now) {
                $plan.Manual += New-ManualItem "php-eol-$series" "PHP $series 系のサポートが終わりました" (
                    "php.net による PHP $series 系のセキュリティサポートは $(Format-JstDate (ConvertTo-DateTimeOffset $state.SecurityEnd)) に終わりました。" +
                    "これからは修正版が出ないため、PHP $series 系を使う XAMPP の扱い（README の案内、インストーラーを配り続けるか）を決めてください。")
            }
        }
    }
    return $plan
}

# ---------------------------------------------------------------------------
# ピンの書き換え
# ---------------------------------------------------------------------------

function ConvertTo-PsLiteral([string]$Value) {
    return "'" + $Value.Replace("'", "''") + "'"
}

function Get-LineStart([string]$Text, [int]$Offset) {
    if ($Offset -le 0) {
        return 0
    }
    return $Text.LastIndexOf("`n", $Offset - 1) + 1
}

function Get-LineIndent([string]$Text, [int]$Offset) {
    $start = Get-LineStart $Text $Offset
    $end = $start
    while ($end -lt $Text.Length -and ($Text[$end] -eq ' ' -or $Text[$end] -eq "`t")) {
        $end++
    }
    return $Text.Substring($start, $end - $start)
}

# 更新スクリプトのピンを書き換える。$Edits の各要素は次のどれか（Source は $PinSources の名前、Keys はたどるキー）。
#   @{ Source = 'Php'; Keys = @('8.5', 'Version'); Value = '8.5.14' }          文字列を置き換える
#   @{ Source = 'Php'; Keys = @('8.5', 'Urls'); Value = @('https://...') }      配列を置き換える
#   @{ Source = 'CaBundle'; Keys = @('Known'); AddEntry = @{ Key = '...'; Value = '...'; Comment = '...' } }
#   @{ Source = 'CaBundle'; Keys = @('Installed'); Prepend = '...' }            複数行の配列の先頭に足す
function Set-PinValue([string]$Root, [object[]]$Edits) {
    foreach ($group in @($Edits | Group-Object { $PinSources[$_.Source].Script })) {
        $path = Join-Path $Root $group.Name
        $bom = Test-FileBom $path
        $doc = Read-ScriptAst $path
        $text = $doc.Text
        $newline = "`n"
        if ($text.Contains("`r`n")) {
            $newline = "`r`n"
        }
        $changes = @()
        foreach ($edit in $group.Group) {
            $table = Find-PinHashtable $doc.Ast $PinSources[$edit.Source].Variable
            $node = Find-PinNode $table $edit.Keys
            $label = '{0}/{1}' -f $edit.Source, ($edit.Keys -join '/')
            if ($edit.Contains('AddEntry')) {
                if ($node -isnot [System.Management.Automation.Language.HashtableAst] -or $node.KeyValuePairs.Count -eq 0) {
                    throw "$label に項目を足せません（項目のあるハッシュテーブルではありません）。"
                }
                $indent = Get-LineIndent $text $node.KeyValuePairs[0].Item1.Extent.StartOffset
                $line = $indent + (ConvertTo-PsLiteral $edit.AddEntry.Key) + ' = ' + (ConvertTo-PsLiteral $edit.AddEntry.Value)
                if ($edit.AddEntry.Comment) {
                    $line += '  # ' + $edit.AddEntry.Comment
                }
                $at = Get-LineStart $text ($node.Extent.EndOffset - 1)
                $changes += @{ Start = $at; End = $at; Text = $line + $newline }
            } elseif ($edit.Contains('Prepend')) {
                $statements = @()
                if ($node -is [System.Management.Automation.Language.ArrayExpressionAst]) {
                    $statements = @($node.SubExpression.Statements)
                }
                if ($statements.Count -eq 0 -or $statements[0].Extent.StartLineNumber -eq $node.Extent.StartLineNumber) {
                    throw "$label の先頭に足せません（複数行の @( ... ) ではありません）。"
                }
                $first = $statements[0].Extent.StartOffset
                $at = Get-LineStart $text $first
                $changes += @{ Start = $at; End = $at; Text = (Get-LineIndent $text $first) + (ConvertTo-PsLiteral $edit.Prepend) + $newline }
            } elseif ($edit.Value -is [array]) {
                if ($node -isnot [System.Management.Automation.Language.ArrayExpressionAst]) {
                    throw "$label は @( ... ) ではありません。"
                }
                $values = @($edit.Value)
                if ($values.Count -eq 1) {
                    $literal = '@(' + (ConvertTo-PsLiteral $values[0]) + ')'
                } else {
                    $indent = Get-LineIndent $text $node.Extent.StartOffset
                    $literal = '@(' + $newline + (($values | ForEach-Object { $indent + '    ' + (ConvertTo-PsLiteral $_) + $newline }) -join '') + $indent + ')'
                }
                $changes += @{ Start = $node.Extent.StartOffset; End = $node.Extent.EndOffset; Text = $literal }
            } else {
                if ($node -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) {
                    throw "$label は文字列ではありません。"
                }
                $changes += @{ Start = $node.Extent.StartOffset; End = $node.Extent.EndOffset; Text = (ConvertTo-PsLiteral ([string]$edit.Value)) }
            }
        }
        $sorted = @($changes | Sort-Object { $_.Start } -Descending)
        for ($i = 1; $i -lt $sorted.Count; $i++) {
            if ($sorted[$i].End -gt $sorted[$i - 1].Start) {
                throw "$($group.Name) の書き換えが重なっています。"
            }
        }
        foreach ($change in $sorted) {
            $text = $text.Substring(0, $change.Start) + $change.Text + $text.Substring($change.End)
        }
        $tokens = $null
        $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
        if ($errors -and $errors.Count -gt 0) {
            throw "$($group.Name) を書き換えると構文が壊れます: $($errors[0].Message)"
        }
        Write-Utf8File $path $text -Bom:$bom
    }
}

# 上流の版 $Item（Get-UpdatePlan の Auto の要素）に合わせるための書き換え
function Get-PinEdit($Pins, $Item) {
    $up = $Item.Upstream
    switch ($Item.Kind) {
        'Php' {
            $series = $Item.Series
            # Fixes は、更新スクリプトが「修正された脆弱性: ...」と表示する。人が書いた部分は残し、自動で足した部分は置き換える
            $fixes = [string]$Pins.Php[$series].Fixes
            $marker = '。最新の修正は '
            $index = $fixes.IndexOf($marker)
            if ($index -ge 0) {
                $fixes = $fixes.Substring(0, $index)
            }
            $fixes = '{0}{1}{2} までの修正（https://www.php.net/ChangeLog-8.php#{2}）' -f $fixes, $marker, $up.Version
            return @(
                @{ Source = 'Php'; Keys = @($series, 'Version'); Value = $up.Version }
                @{ Source = 'Php'; Keys = @($series, 'File'); Value = $up.File }
                @{ Source = 'Php'; Keys = @($series, 'Sha256'); Value = $up.Sha256 }
                @{ Source = 'Php'; Keys = @($series, 'Urls'); Value = @($up.Urls) }
                @{ Source = 'Php'; Keys = @($series, 'Fixes'); Value = $fixes }
            )
        }
        'Apache' {
            return @(
                @{ Source = 'Apache'; Keys = @('Version'); Value = $up.Version }
                @{ Source = 'Apache'; Keys = @('File'); Value = $up.File }
                @{ Source = 'Apache'; Keys = @('Sha256'); Value = $up.Sha256 }
                @{ Source = 'Apache'; Keys = @('Urls'); Value = @($up.Urls) }
                @{ Source = 'Apache'; Keys = @('OpenSsl'); Value = $up.OpenSsl }
            )
        }
        'MariaDb' {
            $series = $Item.Series
            return @(
                @{ Source = 'MariaDb'; Keys = @($series, 'Version'); Value = $up.Version }
                @{ Source = 'MariaDb'; Keys = @($series, 'File'); Value = $up.File }
                @{ Source = 'MariaDb'; Keys = @($series, 'Folder'); Value = $up.Folder }
                @{ Source = 'MariaDb'; Keys = @($series, 'Sha256'); Value = $up.Sha256 }
                @{ Source = 'MariaDb'; Keys = @($series, 'Urls'); Value = @($up.Urls) }
            )
        }
        'PhpMyAdmin' {
            return @(
                @{ Source = 'PhpMyAdmin'; Keys = @('Version'); Value = $up.Version }
                @{ Source = 'PhpMyAdmin'; Keys = @('File'); Value = $up.File }
                @{ Source = 'PhpMyAdmin'; Keys = @('Folder'); Value = $up.Folder }
                @{ Source = 'PhpMyAdmin'; Keys = @('Sha256'); Value = $up.Sha256 }
                @{ Source = 'PhpMyAdmin'; Keys = @('Urls'); Value = @($up.Urls) }
            )
        }
        'CaBundle' {
            $current = $Pins.CaBundle
            $edits = @(
                @{ Source = 'CaBundle'; Keys = @('Version'); Value = $up.Version }
                @{ Source = 'CaBundle'; Keys = @('File'); Value = $up.File }
                @{ Source = 'CaBundle'; Keys = @('Sha256'); Value = $up.Sha256 }
                @{ Source = 'CaBundle'; Keys = @('Urls'); Value = @($up.Urls) }
            )
            # 今の版は「このスクリプトの以前の版が入れたもの」として置き換えの対象にし、新しい版は -Restore で戻せるようにする
            if (-not $current.Known.Contains($current.Sha256)) {
                $edits += @{ Source = 'CaBundle'; Keys = @('Known'); AddEntry = @{ Key = $current.Sha256; Value = $current.Version; Comment = 'このスクリプトの以前の版' } }
            }
            if (@($current.Installed) -notcontains $up.Sha256) {
                $edits += @{ Source = 'CaBundle'; Keys = @('Installed'); Prepend = $up.Sha256 }
            }
            return $edits
        }
        default {
            throw "知らない部品です: $($Item.Kind)"
        }
    }
}

# ---------------------------------------------------------------------------
# PE の読み込む関数（Visual C++ ランタイムの関数が増えていないかを確かめる）
# ---------------------------------------------------------------------------

# DLL 名と関数名（序数で読み込むものは #番号）の組
function Get-PeImportFunction([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 0x40 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
        return @()
    }
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    if ($pe -lt 0 -or $pe + 24 -ge $bytes.Length -or [BitConverter]::ToUInt32($bytes, $pe) -ne 0x4550) {
        return @()
    }
    $sectionCount = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $optionalHeader = $pe + 24
    $sectionTable = $optionalHeader + [BitConverter]::ToUInt16($bytes, $pe + 20)
    $is64 = [BitConverter]::ToUInt16($bytes, $optionalHeader) -eq 0x20B
    $dataDirectory = $optionalHeader + 96
    $thunkSize = 4
    if ($is64) {
        $dataDirectory = $optionalHeader + 112
        $thunkSize = 8
    }
    $toOffset = {
        param([long]$Rva)
        for ($i = 0; $i -lt $sectionCount; $i++) {
            $section = $sectionTable + 40 * $i
            $start = [long][BitConverter]::ToUInt32($bytes, $section + 12)
            $size = [Math]::Max([long][BitConverter]::ToUInt32($bytes, $section + 8), [long][BitConverter]::ToUInt32($bytes, $section + 16))
            if ($Rva -ge $start -and $Rva -lt $start + $size) {
                return [long]($Rva - $start + [BitConverter]::ToUInt32($bytes, $section + 20))
            }
        }
        return [long]-1
    }
    $readName = {
        param([long]$Offset)
        $end = $Offset
        while ($end -lt $bytes.Length -and $bytes[$end] -ne 0) {
            $end++
        }
        return [Text.Encoding]::ASCII.GetString($bytes, [int]$Offset, [int]($end - $Offset))
    }
    $result = @()
    # 通常のインポート（記述子 20 バイト: +0 名前の表、+12 DLL 名、+16 アドレスの表）と、
    # 遅延読み込み（記述子 32 バイト: +4 DLL 名、+16 名前の表）
    foreach ($table in @(@{ Index = 1; Size = 20; NameAt = 12; ListAt = 0; FallbackAt = 16 }, @{ Index = 13; Size = 32; NameAt = 4; ListAt = 16; FallbackAt = -1 })) {
        $rva = [BitConverter]::ToUInt32($bytes, $dataDirectory + 8 * $table.Index)
        if ($rva -eq 0) {
            continue
        }
        $offset = & $toOffset $rva
        while ($offset -ge 0 -and $offset + $table.Size -le $bytes.Length) {
            $nameRva = [BitConverter]::ToUInt32($bytes, [int]($offset + $table.NameAt))
            if ($nameRva -eq 0) {
                break
            }
            $dll = (& $readName (& $toOffset $nameRva)).ToLowerInvariant()
            $listRva = [BitConverter]::ToUInt32($bytes, [int]($offset + $table.ListAt))
            if ($listRva -eq 0 -and $table.FallbackAt -ge 0) {
                $listRva = [BitConverter]::ToUInt32($bytes, [int]($offset + $table.FallbackAt))
            }
            $thunk = & $toOffset $listRva
            $topBit = [uint32]2147483648
            while ($thunk -ge 0 -and $thunk + $thunkSize -le $bytes.Length) {
                # 64 ビットの項目は、上位 32 ビットの最上位ビットが序数の印（名前の RVA は下位 31 ビット）
                $low = [BitConverter]::ToUInt32($bytes, [int]$thunk)
                $high = [uint32]0
                if ($is64) {
                    $high = [BitConverter]::ToUInt32($bytes, [int]$thunk + 4)
                }
                if ($low -eq 0 -and $high -eq 0) {
                    break
                }
                $flag = $low
                if ($is64) {
                    $flag = $high
                }
                if (($flag -band $topBit) -ne 0) {
                    $result += '{0}!#{1}' -f $dll, ($low -band 0xFFFF)
                } else {
                    $result += '{0}!{1}' -f $dll, (& $readName ((& $toOffset ([long]($low -band 0x7FFFFFFF))) + 2))
                }
                $thunk += $thunkSize
            }
            $offset += $table.Size
        }
    }
    return $result
}

# フォルダの中の EXE と DLL が Visual C++ ランタイム（vcruntime140*.dll、msvcp140*.dll など）から読み込む関数
function Get-VcRuntimeImport([string]$Dir) {
    $set = New-Object 'System.Collections.Generic.SortedSet[string]' ([StringComparer]::Ordinal)
    foreach ($file in @(Get-ChildItem -LiteralPath $Dir -Recurse -File | Where-Object { $_.Extension -in '.exe', '.dll', '.so' })) {
        foreach ($import in @(Get-PeImportFunction $file.FullName)) {
            if ($import -match '^(vcruntime140(_1)?|msvcp140(_\d+|_atomic_wait|_codecvt_ids)?|concrt140|vcomp140|vccorlib140)\.dll!') {
                [void]$set.Add($import)
            }
        }
    }
    return ,$set
}

# ---------------------------------------------------------------------------
# README
# ---------------------------------------------------------------------------

# README の <!--v:キー-->値<!--/v--> の値
function Get-ReadmeValue([string]$Key, $Pins) {
    $parts = $Key -split ':'
    $component = $parts[0]
    switch ($component) {
        'Php' {
            $pin = $Pins.Php[$parts[1]]
            if (-not $pin) { break }
            if ($parts.Count -eq 2) { return $pin.Version }
            if ($parts[2] -eq 'File') { return $pin.File }
        }
        'PhpFixed' {
            if ($Pins.PhpFixed.Contains($parts[1])) { return $Pins.PhpFixed[$parts[1]] }
        }
        'Apache' {
            if ($parts.Count -eq 1) { return $Pins.Apache.Version }
            if ($parts[1] -eq 'File') { return $Pins.Apache.File }
            if ($parts[1] -eq 'OpenSsl') { return $Pins.Apache.OpenSsl }
        }
        'MariaDb' {
            $pin = $Pins.MariaDb[$parts[1]]
            if (-not $pin) { break }
            if ($parts.Count -eq 2) { return $pin.Version }
            switch ($parts[2]) {
                'File' { return $pin.File }
                'Source' { return "mariadb-$($pin.Version).tar.gz" }
                'Support' { return $pin.Support }
                'Notes' { return '[MariaDB {0} のリリースノート](https://mariadb.com/docs/release-notes/community-server/{1}/{0})' -f $pin.Version, $parts[1] }
            }
        }
        'PhpMyAdmin' {
            if ($parts.Count -eq 1) { return $Pins.PhpMyAdmin.Version }
            if ($parts[1] -eq 'File') { return $Pins.PhpMyAdmin.File }
            if ($parts[1] -eq 'Source') { return "phpMyAdmin-$($Pins.PhpMyAdmin.Version)-source.tar.xz" }
        }
        'ArchiveTar' {
            if ($parts.Count -eq 1) { return $Pins.ArchiveTar.Version }
            if ($parts[1] -eq 'File') { return $Pins.ArchiveTar.File }
        }
        'CaBundle' {
            if ($parts.Count -eq 1) { return $Pins.CaBundle.Version }
            if ($parts[1] -eq 'File') { return $Pins.CaBundle.File }
        }
        'Setup' {
            $base = $parts[1]
            if (-not $XamppBases.Contains($base)) { break }
            if ($parts.Count -eq 2) { return Get-SetupFileName $base $Pins }
            if ($parts[2] -eq 'Updated') { return Join-JapaneseList (Get-UpdatedComponent $base $Pins) }
        }
    }
    throw "README の <!--v:$Key--> が分かりません。"
}

# 公式の XAMPP $Base から入れ替える主な部品（インストーラーの説明に使う）
function Get-UpdatedComponent([string]$Base, $Pins) {
    $info = $XamppBases[$Base]
    $official = $info.Official
    $list = @()
    if ($Pins.Php[$info.PhpSeries].Version -ne $official.Php) { $list += 'PHP' }
    if ($Pins.Apache.Version -ne $official.Apache) { $list += 'Apache' }
    if ($Pins.MariaDb[$info.MariaDbSeries].Version -ne $official.MariaDb) { $list += 'MariaDB' }
    if ($Pins.PhpMyAdmin.Version -ne $official.PhpMyAdmin) { $list += 'phpMyAdmin' }
    return $list
}

# 「入れ替える部品」の表の行の部品名 → ピンの部品
function Get-ComponentKey([string]$Name) {
    switch -Regex ($Name) {
        '^PHP$' { return 'Php' }
        '^Apache$' { return 'Apache' }
        '^MariaDB$' { return 'MariaDb' }
        '^phpMyAdmin$' { return 'PhpMyAdmin' }
        'Archive_Tar' { return 'ArchiveTar' }
        '^CA バンドル' { return 'CaBundle' }
    }
    return $null
}

# 公式の XAMPP $Base の部品 $Key を、入れ替えたあとの版（表の「更新後」）。入れ替えないときは $null
function Get-ComponentAfter([string]$Key, [string]$Base, $Pins) {
    $info = $XamppBases[$Base]
    $official = $info.Official
    switch ($Key) {
        'Php' { $value = $Pins.Php[$info.PhpSeries].Version; if ($value -eq $official.Php) { return $null }; return $value }
        'Apache' {
            if ($Pins.Apache.Version -eq $official.Apache -and $Pins.Apache.OpenSsl -eq $official.OpenSsl) { return $null }
            return '{0}（OpenSSL {1}）' -f $Pins.Apache.Version, $Pins.Apache.OpenSsl
        }
        'MariaDb' { $value = $Pins.MariaDb[$info.MariaDbSeries].Version; if ($value -eq $official.MariaDb) { return $null }; return $value }
        'PhpMyAdmin' { $value = $Pins.PhpMyAdmin.Version; if ($value -eq $official.PhpMyAdmin) { return $null }; return $value }
        'ArchiveTar' { $value = $Pins.ArchiveTar.Version; if ($value -eq $official.ArchiveTar) { return $null }; return $value }
        'CaBundle' { $value = $Pins.CaBundle.Version; if ($value -eq $official.CaBundle) { return $null }; return "$value 版" }
    }
    return $null
}

# 部品 $Key の今の版の修正内容へのリンク
function Get-ComponentLink([string]$Key, [string]$Base, $Pins) {
    $info = $XamppBases[$Base]
    switch ($Key) {
        'Php' { $v = $Pins.Php[$info.PhpSeries].Version; return "[$v までの修正](https://www.php.net/ChangeLog-8.php#$v)" }
        'Apache' { return '[Apache 2.4 の脆弱性の一覧](https://httpd.apache.org/security/vulnerabilities_24.html)、[Apache Lounge の変更履歴](https://www.apachelounge.com/Changelog-2.4.html)' }
        'MariaDb' { return Get-ReadmeValue "MariaDb:$($info.MariaDbSeries):Notes" $Pins }
        'PhpMyAdmin' { $v = $Pins.PhpMyAdmin.Version; return "[phpMyAdmin $v](https://www.phpmyadmin.net/files/$v/)、[セキュリティ情報](https://www.phpmyadmin.net/security/)" }
        'ArchiveTar' { $v = $Pins.ArchiveTar.Version; return "[Archive_Tar $v](https://github.com/pear/Archive_Tar/releases/tag/$v)" }
        'CaBundle' { return '[curl.se](https://curl.se/docs/caextract.html)' }
    }
    return ''
}

# 「入れ替える部品」の表（<!-- auto:components <版> --> ... <!-- /auto:components -->）の「更新後」を今のピンに合わせる。
# 「更新後」が変わった行は、理由の欄に自動のリンク（<!--auto-->...<!--/auto-->）を付ける（「入れ替えない」だった行は、理由をリンクだけにする）
function Update-ComponentTable([string]$Base, [string]$Table, $Pins) {
    $lines = $Table -split "`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i].TrimEnd("`r")
        if ($line -notmatch '^\|(.+)\|\s*$') {
            continue
        }
        $cells = @($Matches[1] -split '\|' | ForEach-Object { $_.Trim() })
        if ($cells.Count -ne 4) {
            continue
        }
        $key = Get-ComponentKey $cells[0]
        if (-not $key) {
            continue
        }
        $after = Get-ComponentAfter $key $Base $Pins
        if (-not $after) {
            $after = '入れ替えない'
        }
        if ($cells[2] -eq $after) {
            continue
        }
        $reason = [regex]::Replace($cells[3], '<!--auto-->.*?<!--/auto-->', '').Trim()
        $link = Get-ComponentLink $key $Base $Pins
        if ($key -eq 'CaBundle' -and $cells[2] -ne '入れ替えない') {
            # CA バンドルの理由（同梱のものが古い、など）は、版が変わっても変わらない
        } elseif ($cells[2] -eq '入れ替えない' -or -not $reason) {
            $reason = "<!--auto-->$link<!--/auto-->"
        } else {
            $reason = "$reason<!--auto-->（最新: $link）<!--/auto-->"
        }
        $cells[2] = $after
        $cells[3] = $reason
        $lines[$i] = '| ' + ($cells -join ' | ') + ' |' + $(if ($lines[$i].EndsWith("`r")) { "`r" } else { '' })
    }
    return $lines -join "`n"
}

# README の版を今のピンに合わせた本文
function Update-ReadmeText([string]$Text, $Pins) {
    $text = [regex]::Replace($Text, '<!--v:([A-Za-z0-9:._-]+)-->(.*?)<!--/v-->', {
        param($match)
        $value = Get-ReadmeValue $match.Groups[1].Value $Pins
        $old = $match.Groups[2].Value
        if ($old.Length -ge 2 -and $old.StartsWith('`') -and $old.EndsWith('`')) {
            $value = '`' + $value + '`'
        }
        return '<!--v:{0}-->{1}<!--/v-->' -f $match.Groups[1].Value, $value
    })
    $text = [regex]::Replace($text, '(?s)(<!-- auto:components (\S+) -->)(.*?)(<!-- /auto:components -->)', {
        param($match)
        return $match.Groups[1].Value + (Update-ComponentTable $match.Groups[2].Value $match.Groups[3].Value $Pins) + $match.Groups[4].Value
    })
    return $text
}

function Update-Readme([string]$Root, $Pins) {
    $path = Join-Path $Root 'README.md'
    $text = [IO.File]::ReadAllText($path)
    $new = Update-ReadmeText $text $Pins
    if ($new -ne $text) {
        Write-Utf8File $path $new -Bom:(Test-FileBom $path)
        return $true
    }
    return $false
}

# ---------------------------------------------------------------------------
# 以前のリリース
# ---------------------------------------------------------------------------

# git の $Ref の時点の更新スクリプトのピン
function Get-PinsAtRef([string]$Ref) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('xampp-pins-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $temp | Out-Null
    try {
        foreach ($script in @($PinSources.Values | ForEach-Object { $_.Script } | Select-Object -Unique)) {
            $result = Invoke-Native 'git' @('-C', $RepoRoot, 'show', "${Ref}:$script")
            if ($result.ExitCode -ne 0) {
                throw "$Ref の $script を読めません: $($result.Output.Trim())"
            }
            # Invoke-Native は行を LF でつなぐ（構文木を読むだけなので改行の違いは問題ない）。先頭の BOM は除いて書き直す
            Write-Utf8File (Join-Path $temp $script) ($result.Output.TrimStart([char]0xFEFF)) -Bom
        }
        return Get-XamppPins $temp
    } finally {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 公開されている最新のリリース（Latest）のタグ
function Get-LatestReleaseTag([string]$Repository) {
    $json = Invoke-Gh @('release', 'list', '--repo', $Repository, '--limit', '30', '--json', 'tagName,isLatest,isDraft,isPrerelease')
    # Windows PowerShell 5.1 の ConvertFrom-Json は配列を 1 つのオブジェクトとして返すので、foreach で 1 つずつ見る
    foreach ($release in ($json | ConvertFrom-Json)) {
        if ($release.isLatest -and -not $release.isDraft) {
            return [string]$release.tagName
        }
    }
    return $null
}

# 2 つのピンの、リリースに関わる違い（部品ごと）
function Compare-Pins($Old, $New) {
    $changes = @()
    foreach ($series in $New.Php.Keys) {
        $o = $Old.Php[$series]
        $n = $New.Php[$series]
        if (-not $o -or $o.File -ne $n.File -or $o.Sha256 -ne $n.Sha256) {
            $changes += [pscustomobject]@{ Key = 'Php'; Series = $series; Label = "PHP $series 系"; From = $(if ($o) { $o.Version } else { '（なし）' }); To = $n.Version
                Link = "[ChangeLog](https://www.php.net/ChangeLog-8.php#$($n.Version))" }
        }
    }
    if ($Old.Apache.File -ne $New.Apache.File -or $Old.Apache.Sha256 -ne $New.Apache.Sha256) {
        $changes += [pscustomobject]@{ Key = 'Apache'; Series = ''; Label = 'Apache'
            From = '{0}（{1} ビルド、OpenSSL {2}）' -f $Old.Apache.Version, (Get-ApacheBuild $Old.Apache.File), $Old.Apache.OpenSsl
            To = '{0}（{1} ビルド、OpenSSL {2}）' -f $New.Apache.Version, (Get-ApacheBuild $New.Apache.File), $New.Apache.OpenSsl
            Link = '[Apache 2.4 の脆弱性の一覧](https://httpd.apache.org/security/vulnerabilities_24.html)、[Apache Lounge の変更履歴](https://www.apachelounge.com/Changelog-2.4.html)' }
    }
    foreach ($series in $New.MariaDb.Keys) {
        $o = $Old.MariaDb[$series]
        $n = $New.MariaDb[$series]
        if (-not $o -or $o.File -ne $n.File -or $o.Sha256 -ne $n.Sha256) {
            $changes += [pscustomobject]@{ Key = 'MariaDb'; Series = $series; Label = "MariaDB $series 系"; From = $(if ($o) { $o.Version } else { '（なし）' }); To = $n.Version
                Link = "[リリースノート](https://mariadb.com/docs/release-notes/community-server/$series/$($n.Version))" }
        }
    }
    if ($Old.PhpMyAdmin.File -ne $New.PhpMyAdmin.File -or $Old.PhpMyAdmin.Sha256 -ne $New.PhpMyAdmin.Sha256) {
        $changes += [pscustomobject]@{ Key = 'PhpMyAdmin'; Series = ''; Label = 'phpMyAdmin'; From = $Old.PhpMyAdmin.Version; To = $New.PhpMyAdmin.Version
            Link = "[phpMyAdmin $($New.PhpMyAdmin.Version)](https://www.phpmyadmin.net/files/$($New.PhpMyAdmin.Version)/)、[セキュリティ情報](https://www.phpmyadmin.net/security/)" }
    }
    if ($Old.ArchiveTar.File -ne $New.ArchiveTar.File -or $Old.ArchiveTar.Sha256 -ne $New.ArchiveTar.Sha256) {
        $changes += [pscustomobject]@{ Key = 'ArchiveTar'; Series = ''; Label = 'PEAR の Archive_Tar'; From = $Old.ArchiveTar.Version; To = $New.ArchiveTar.Version
            Link = "[Archive_Tar $($New.ArchiveTar.Version)](https://github.com/pear/Archive_Tar/releases/tag/$($New.ArchiveTar.Version))" }
    }
    if ($Old.CaBundle.File -ne $New.CaBundle.File -or $Old.CaBundle.Sha256 -ne $New.CaBundle.Sha256) {
        $changes += [pscustomobject]@{ Key = 'CaBundle'; Series = ''; Label = 'CA バンドル'; From = "$($Old.CaBundle.Version) 版"; To = "$($New.CaBundle.Version) 版"
            Link = '[curl.se](https://curl.se/docs/caextract.html)' }
    }
    return $changes
}

# 前のリリースになかった、もとにする XAMPP の版（その版の PHP の系列が、前のリリースのピンにないもの）
function Get-AddedBase($PreviousPins) {
    if (-not $PreviousPins) {
        return @()
    }
    return @($XamppBases.Keys | Where-Object { -not $PreviousPins.Php.Contains($XamppBases[$_].PhpSeries) })
}

# リリースの要約（タイトルと、前のリリースへの案内に使う）。前のリリースになかった版は「追加」とし、その版の PHP は
# 部品の更新に数えない。例:「PHP 8.5.14 / 8.2.37 への更新」「XAMPP 8.6.0 版の追加と、Archive_Tar 1.6.1 への更新」
function Get-ReleaseSummary($PreviousPins, $Pins) {
    $added = @(Get-AddedBase $PreviousPins)
    $addedSeries = @($added | ForEach-Object { $XamppBases[$_].PhpSeries })
    $changes = @(Compare-Pins $PreviousPins $Pins | Where-Object { -not ($_.Key -eq 'Php' -and $addedSeries -contains $_.Series) })
    $parts = @()
    if ($added.Count -gt 0) {
        $parts += (Join-JapaneseList @($added | ForEach-Object { "XAMPP $_ 版" })) + 'の追加'
    }
    if ($changes.Count -gt 0) {
        $parts += (Get-ChangeTitle $changes) + ' への更新'
    }
    return $parts -join 'と、'
}

# リリースのタイトルに入れる変化（「PHP 8.5.14 / 8.2.37、MariaDB 10.11.21」など）
function Get-ChangeTitle($Changes) {
    $groups = [ordered]@{}
    foreach ($change in $Changes) {
        $name = switch ($change.Key) {
            'Php' { 'PHP' }
            'MariaDb' { 'MariaDB' }
            'CaBundle' { 'CA バンドル' }
            'ArchiveTar' { 'Archive_Tar' }
            default { $change.Label }
        }
        $value = $change.To
        if ($change.Key -eq 'Apache') {
            $value = $change.To -replace '（.*$', ''
        }
        if (-not $groups.Contains($name)) {
            $groups[$name] = @()
        }
        $groups[$name] += $value
    }
    return (@($groups.Keys | ForEach-Object { '{0} {1}' -f $_, ($groups[$_] -join ' / ') }) -join '、')
}

# ---------------------------------------------------------------------------
# 自動で入れ替える前の確認と、ピンの書き換え
# ---------------------------------------------------------------------------

function Expand-PeFile([string]$Zip, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Recurse -Force
    }
    Expand-ZipFile $Zip $Destination
}

# 新しい zip が Visual C++ ランタイムから読み込む関数が、今の zip より増えていないか（増えた関数の一覧を返す）。
# インストーラーと更新スクリプトが確かめる Visual C++ ランタイムの版（update-xampp-apache.ps1 の VcRuntime）は、
# 今の zip で確かめたものなので、読み込む関数が増えていなければ、そのままでよい
function Get-AddedVcRuntimeImport([string]$OldZip, [string]$NewZip) {
    $work = Join-Path ([IO.Path]::GetTempPath()) ('xampp-vc-' + [guid]::NewGuid().ToString('N'))
    try {
        Expand-PeFile $OldZip (Join-Path $work 'old')
        Expand-PeFile $NewZip (Join-Path $work 'new')
        $old = Get-VcRuntimeImport (Join-Path $work 'old')
        $new = Get-VcRuntimeImport (Join-Path $work 'new')
        return @($new | Where-Object { -not $old.Contains($_) })
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-ZipOpenSslVersion([string]$Zip) {
    $work = Join-Path ([IO.Path]::GetTempPath()) ('xampp-openssl-' + [guid]::NewGuid().ToString('N'))
    try {
        Expand-PeFile $Zip $work
        $exe = @(Get-ChildItem -LiteralPath $work -Recurse -Filter 'openssl.exe' -File | Where-Object { $_.DirectoryName -match '\\bin$' })
        if ($exe.Count -ne 1) {
            throw "$(Split-Path -Leaf $Zip) に bin\openssl.exe が見つかりません。"
        }
        $result = Invoke-Native $exe[0].FullName @('version')
        if ($result.Output -notmatch 'OpenSSL (\d+\.\d+\.\d+)') {
            throw "OpenSSL の版を読めません: $($result.Output.Trim())"
        }
        return $Matches[1]
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 自動で入れ替える前に、zip の中身で確かめる（Apache と MariaDB）。問題があれば理由を返す（なければ $null）
function Test-AutoCandidate($Pins, $Item, [string]$DownloadDir) {
    $up = $Item.Upstream
    switch ($Item.Kind) {
        'Apache' {
            $newZip = Join-Path $DownloadDir $up.File
            # ミラーはまだないので、Apache Lounge からだけ取得する
            Save-VerifiedFile @($up.Urls[0]) $newZip $up.Sha256
            $oldZip = Join-Path $DownloadDir $Pins.Apache.File
            Save-VerifiedFile $Pins.Apache.Urls $oldZip $Pins.Apache.Sha256
            $openSsl = Get-ZipOpenSslVersion $newZip
            $up | Add-Member -NotePropertyName OpenSsl -NotePropertyValue $openSsl -Force
            if ((Get-SeriesText $openSsl) -ne (Get-SeriesText $Pins.Apache.OpenSsl)) {
                return "同梱の OpenSSL の系列が変わります（$($Pins.Apache.OpenSsl) → $openSsl）。Apache の中で動く PHP の openssl 拡張と curl 拡張もこの OpenSSL を使うため、人が確かめてから入れ替えてください。"
            }
            $added = @(Get-AddedVcRuntimeImport $oldZip $newZip)
            if ($added.Count -gt 0) {
                return "Visual C++ ランタイムから新しく読み込む関数があります（$($added -join ', ')）。必要なランタイムの版（update-xampp-apache.ps1 の VcRuntime、installer\xampp-setup.iss の確認）を見直す必要があります。"
            }
        }
        'MariaDb' {
            $pinned = $Pins.MariaDb[$Item.Series]
            $newZip = Join-Path $DownloadDir $up.File
            Save-VerifiedFile $up.Urls $newZip $up.Sha256
            $oldZip = Join-Path $DownloadDir $pinned.File
            Save-VerifiedFile $pinned.Urls $oldZip $pinned.Sha256
            $added = @(Get-AddedVcRuntimeImport $oldZip $newZip)
            if ($added.Count -gt 0) {
                return "Visual C++ ランタイムから新しく読み込む関数があります（$($added -join ', ')）。必要なランタイムの版を見直す必要があります。"
            }
        }
    }
    return $null
}

# Get-UpdatePlan の Auto を、確かめてからピンに書く。入れ替えられなかったものは Manual に移す
function Invoke-AutoUpdate($Plan, [string]$Root, [string]$DownloadDir) {
    $pins = Get-XamppPins $Root
    $applied = @()
    $edits = @()
    foreach ($item in @($Plan.Auto)) {
        $problem = $null
        try {
            $problem = Test-AutoCandidate $pins $item $DownloadDir
        } catch {
            $problem = "確かめる途中で失敗しました: $($_.Exception.Message)"
        }
        if ($problem) {
            $Plan.Manual += New-ManualItem ('blocked-{0}-{1}-{2}' -f $item.Kind, $item.Series, $item.To) "$($item.Label) $($item.To) は自動で入れ替えられません" (
                "$($item.Label) を $($item.From) から $($item.To) に入れ替える前の確認で、問題が見つかりました。`n`n$problem")
            Write-Note "$($item.Label) $($item.To): $problem"
            continue
        }
        $edits += Get-PinEdit $pins $item
        $applied += $item
    }
    if ($edits.Count -gt 0) {
        Set-PinValue $Root $edits
        # 書いた値を読み直して確かめる
        $after = Get-XamppPins $Root
        foreach ($item in $applied) {
            $pin = switch ($item.Kind) {
                'Php' { $after.Php[$item.Series] }
                'MariaDb' { $after.MariaDb[$item.Series] }
                default { $after[$item.Kind] }
            }
            if ($pin.Version -ne $item.Upstream.Version -or $pin.File -ne $item.Upstream.File -or $pin.Sha256 -ne $item.Upstream.Sha256) {
                throw "$($item.Label) のピンを書き換えられませんでした。"
            }
        }
    }
    $Plan.Auto = $applied
    return $Plan
}

# ---------------------------------------------------------------------------
# Issue（人が確かめること、失敗の知らせ）
# ---------------------------------------------------------------------------

$IssueLabel = 'auto-release'
$FailureIssueTitle = '[自動リリース] 自動リリースに失敗しました'

function Initialize-IssueLabel([string]$Repository) {
    Invoke-Gh @('label', 'create', $IssueLabel, '--repo', $Repository, '--color', 'FBCA04', '--description', 'Automatic release notifications', '--force') | Out-Null
}

# 自動リリースの Issue（$State は open、closed、all）
function Get-AutoIssue([string]$Repository, [string]$State) {
    $json = Invoke-Gh @('issue', 'list', '--repo', $Repository, '--label', $IssueLabel, '--state', $State, '--limit', '200', '--json', 'number,title,state')
    $issues = @()
    foreach ($issue in ($json | ConvertFrom-Json)) {
        $issues += $issue
    }
    return $issues
}

function New-AutoIssue([string]$Repository, [string]$Title, [string]$Body) {
    $file = [IO.Path]::GetTempFileName()
    try {
        Write-Utf8File $file $Body
        $url = Invoke-Gh @('issue', 'create', '--repo', $Repository, '--title', $Title, '--body-file', $file, '--label', $IssueLabel)
        Write-Info "Issue を作りました: $($url.Trim())"
    } finally {
        Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
    }
}

function Add-IssueComment([string]$Repository, [int]$Number, [string]$Body, [switch]$Close) {
    $file = [IO.Path]::GetTempFileName()
    try {
        Write-Utf8File $file $Body
        if ($Close) {
            Invoke-Gh @('issue', 'close', [string]$Number, '--repo', $Repository, '--comment', $Body) | Out-Null
        } else {
            Invoke-Gh @('issue', 'comment', [string]$Number, '--repo', $Repository, '--body-file', $file) | Out-Null
        }
    } finally {
        Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
    }
}

function Get-RunUrl {
    if ($env:GITHUB_SERVER_URL -and $env:GITHUB_REPOSITORY -and $env:GITHUB_RUN_ID) {
        return '{0}/{1}/actions/runs/{2}' -f $env:GITHUB_SERVER_URL, $env:GITHUB_REPOSITORY, $env:GITHUB_RUN_ID
    }
    return ''
}

# 人が確かめること（Manual）は、同じ題名の Issue がまだなければ作る（閉じたものも含めて 1 回だけ）。
# 上流を調べられなかったものは、開いている Issue がなければ作り、調べられるようになったら閉じる
function Sync-AutoIssue([string]$Repository, $Plan, [string[]]$CheckedSources) {
    Initialize-IssueLabel $Repository
    $all = @(Get-AutoIssue $Repository 'all')
    $run = Get-RunUrl
    foreach ($item in @($Plan.Manual)) {
        if (@($all | Where-Object { $_.title -eq $item.Title }).Count -gt 0) {
            continue
        }
        $body = $item.Body + "`n`n---`n自動リリースのワークフローが作りました。"
        if ($run) {
            $body += "（[実行の記録]($run)）"
        }
        New-AutoIssue $Repository $item.Title $body
    }
    $failing = @($Plan.Errors | ForEach-Object { $_.Source } | Select-Object -Unique)
    foreach ($source in $failing) {
        $title = "[自動リリース] $source の新しい版を調べられません"
        if (@($all | Where-Object { $_.title -eq $title -and $_.state -eq 'OPEN' }).Count -gt 0) {
            continue
        }
        $messages = @($Plan.Errors | Where-Object { $_.Source -eq $source } | ForEach-Object { '- ' + $_.Message })
        $body = "$source の新しい版を調べられませんでした。この間、$source の部品は自動で更新されません（ほかの部品は続けます）。`n`n" + ($messages -join "`n") +
            "`n`n調べられるようになると、この Issue は自動で閉じます。"
        if ($run) {
            $body += "`n`n[実行の記録]($run)"
        }
        New-AutoIssue $Repository $title $body
    }
    foreach ($source in $CheckedSources) {
        if ($failing -contains $source) {
            continue
        }
        $title = "[自動リリース] $source の新しい版を調べられません"
        foreach ($issue in @($all | Where-Object { $_.title -eq $title -and $_.state -eq 'OPEN' })) {
            Add-IssueComment $Repository $issue.number "$source の新しい版を、また調べられるようになりました。" -Close
        }
    }
}

# ---------------------------------------------------------------------------
# リリースのタグとファイル
# ---------------------------------------------------------------------------

# xampp-8.5.13-8.2.12-20270115 のようなタグ（同じ日にもう 1 つ作るときは -2、-3 ...）
function Get-NewReleaseTag([DateTimeOffset]$Now) {
    $prefix = 'xampp-{0}-{1}' -f ($XamppBases.Keys -join '-'), $Now.ToOffset($Jst).ToString('yyyyMMdd')
    $existing = @((Invoke-Git @('ls-remote', '--tags', 'origin')) -split "`n" | ForEach-Object {
        if ($_ -match 'refs/tags/([^\^\s]+)') { $Matches[1] }
    })
    $tag = $prefix
    for ($i = 2; $existing -contains $tag; $i++) {
        $tag = "$prefix-$i"
    }
    return $tag
}

function Get-ScriptsZipName([string]$Tag) {
    return 'xampp-security-update-{0}.zip' -f ($Tag -replace '^xampp-', '')
}

# 更新スクリプトの zip に入れるファイル（以前のリリースと同じ並び）
function Get-ScriptsZipEntry {
    $names = @('update-xampp.bat', 'update-xampp.ps1')
    foreach ($part in 'php', 'apache', 'mariadb', 'phpmyadmin') {
        $names += "update-xampp-$part.bat", "update-xampp-$part.ps1"
    }
    return $names + @('xampp-update-common.ps1', 'README.md', 'LICENSE')
}

# Apache のミラー（このリポジトリのリリース。Apache Lounge は最新版しか置かないため）のタグ
function Get-ApacheMirrorTag($Pins) {
    return 'mirror-httpd-{0}-{1}' -f $Pins.Apache.Version, (Get-ApacheBuild $Pins.Apache.File)
}

# ---------------------------------------------------------------------------
# リリースノート
# ---------------------------------------------------------------------------

function Format-JapaneseDate([string]$Date) {
    $value = [datetime]::ParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    return '{0} 年 {1} 月 {2} 日' -f $value.Year, $value.Month, $value.Day
}

function Get-ApacheBuildDate([string]$File) {
    $build = Get-ApacheBuild $File
    return [datetime]::ParseExact($build, 'yyMMdd', [Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
}

# 公式の XAMPP $Base と、このリリースの部品の表
function Get-BaseTable([string]$Base, $Pins) {
    $official = $XamppBases[$Base].Official
    $rows = @(
        @{ Key = 'Php'; Name = 'PHP'; Official = $official.Php }
        @{ Key = 'Apache'; Name = 'Apache'; Official = '{0}（OpenSSL {1}）' -f $official.Apache, $official.OpenSsl }
        @{ Key = 'MariaDb'; Name = 'MariaDB'; Official = $official.MariaDb }
        @{ Key = 'PhpMyAdmin'; Name = 'phpMyAdmin'; Official = $official.PhpMyAdmin }
        @{ Key = 'ArchiveTar'; Name = 'PEAR の Archive_Tar'; Official = $official.ArchiveTar }
        @{ Key = 'CaBundle'; Name = 'CA バンドル（PHP が証明書の検証に使う）'; Official = "$($official.CaBundle) 版" }
    )
    $lines = @("| 部品 | XAMPP $Base | 更新後 |", '| --- | --- | --- |')
    foreach ($row in $rows) {
        $after = Get-ComponentAfter $row.Key $Base $Pins
        if (-not $after) {
            $after = '入れ替えない'
        }
        $lines += '| {0} | {1} | {2} |' -f $row.Name, $row.Official, $after
    }
    return $lines -join "`n"
}

# ci-test.ps1 が書いた summary.json（試験ごと）から、「確認した内容」の行。tests\smoke-test.ps1 と tests\installer-test.ps1 は、
# 結果を「すべての確認に通りました（26 項目）。」のように書く
function Get-TestLine($Summaries) {
    $lines = @()
    foreach ($summary in @($Summaries | Sort-Object Order)) {
        if ($summary.PSObject.Properties['Skipped'] -and $summary.Skipped) {
            continue
        }
        $counts = @($summary.Steps | ForEach-Object { if ($_.Detail -match '（(\d+) 項目）') { [int]$Matches[1] } })
        $result = 'すべて問題なし'
        if ($counts.Count -gt 0) {
            $result = '{0} 項目すべて問題なし' -f ($counts | Measure-Object -Sum).Sum
        }
        $lines += '- {0}: {1}' -f $summary.Description, $result
    }
    return $lines -join "`n"
}

function New-ReleaseNotes {
    param(
        $Pins,
        $PreviousPins,
        [string]$PreviousTag,
        [string]$Tag,
        [string]$Repository,
        [object[]]$Files,
        [object[]]$Tests,
        [string[]]$Commits,
        [string]$RunnerOs
    )
    $baseList = Join-JapaneseList @($XamppBases.Keys | ForEach-Object { "XAMPP $_" })
    $recommended = Get-RecommendedBase
    $sb = New-Object Text.StringBuilder
    $add = { param([string]$Line) [void]$sb.Append($Line + "`n") }

    & $add "XAMPP for Windows の Apache、PHP、MariaDB などを、脆弱性を修正した新しいものに入れ替える更新スクリプトとインストーラーです。$baseList に対応しています。Apache Friends（XAMPP の開発元）による公式の配布物ではありません。"
    & $add ''
    & $add '> [!NOTE]'
    & $add '> このリリースは、上流で公開された新しい版を GitHub Actions が見つけて、自動で作成・確認・公開したものです。確認した内容は、下の「確認した内容」を見てください。'
    & $add ''
    & $add '## このリリースで変わったこと'
    & $add ''
    foreach ($base in @(Get-AddedBase $PreviousPins)) {
        & $add ('XAMPP {0} 版を追加しました。公式の XAMPP {0} をもとにした一式とインストーラーがあり、XAMPP {1}.x（PHP {2} 系）は、インストーラーでも更新スクリプトでも更新できます。' -f $base, (Get-SeriesText $base), $XamppBases[$base].PhpSeries)
        & $add ''
    }
    $changes = @()
    if ($PreviousPins) {
        $changes = @(Compare-Pins $PreviousPins $Pins)
    }
    $previousLink = '前のリリース'
    if ($PreviousTag) {
        $previousLink = '[前のリリース（{0}）](https://github.com/{1}/releases/tag/{0})' -f $PreviousTag, $Repository
    }
    if ($changes.Count -gt 0) {
        & $add "$previousLink から、次の部品を新しい版にしました。"
        & $add ''
        & $add '| 部品 | 前のリリース | このリリース | 修正内容 |'
        & $add '| --- | --- | --- | --- |'
        foreach ($change in $changes) {
            & $add ('| {0} | {1} | {2} | {3} |' -f $change.Label, $change.From, $change.To, $change.Link)
        }
    } else {
        & $add "部品の版は、$previousLink と同じです。"
    }
    & $add ''
    if (@($Commits).Count -gt 0) {
        & $add '前のリリースからの、スクリプトなどの変更:'
        & $add ''
        foreach ($commit in $Commits) {
            & $add "- $commit"
        }
        & $add ''
    } else {
        & $add '更新スクリプトとインストーラーの処理は、前のリリースと同じです。'
        & $add ''
    }
    foreach ($base in $XamppBases.Keys) {
        & $add "### XAMPP $base"
        & $add ''
        & $add (Get-BaseTable $base $Pins)
        & $add ''
    }

    $scriptsZip = @($Files | Where-Object { $_.Kind -eq 'scripts' })[0].Name
    & $add '## 既存の XAMPP を更新する'
    & $add ''
    & $add 'インストーラーか、更新スクリプト（`update-xampp.bat`）のどちらかを使います。どちらも同じ処理です。'
    & $add ''
    & $add '**インストーラーで更新する**'
    & $add ''
    & $add '1. XAMPP コントロールパネルで Apache と MySQL を Stop します。'
    $series = @($XamppBases.Keys | ForEach-Object { 'XAMPP {0}.x なら {1} 版' -f (Get-SeriesText $_), $_ }) -join '、'
    & $add "2. ${series}のインストーラーを実行し、インストール先にその XAMPP のフォルダ（例: ``C:\xampp``）を指定します。「この XAMPP を更新しますか？」と表示されたら「はい」を選びます。"
    & $add '3. 更新しているあいだは、更新スクリプトの画面が開きます（数分かかります。閉じないでください）。'
    & $add '4. 終わったら、XAMPP コントロールパネルで Apache と MySQL を Start します。'
    & $add ''
    & $add '更新前に戻すときは、XAMPP のフォルダの `xampp-security-update\update-xampp.bat` を `-Restore` を付けて実行します。'
    & $add ''
    & $add '**更新スクリプトで更新する**'
    & $add ''
    & $add '1. XAMPP コントロールパネルで Apache と MySQL を Stop します。'
    & $add "2. 下の ``$scriptsZip`` をダウンロードして展開し、``update-xampp.bat`` をダブルクリックします。各部品で内容を確認して ``y`` を入力します。"
    & $add '3. 完了したら Apache と MySQL を Start します。'
    & $add ''
    & $add 'XAMPP 8.3.x / 8.4.x は、更新スクリプトでだけ更新できます（PHP は入れ替えません）。以前のリリースで更新した XAMPP や、以前のリリースのインストーラーで入れた XAMPP も、そのまま更新できます。'
    & $add ''
    & $add '## 新しく入れる'
    & $add ''
    & $add '| インストーラー | 中身 |'
    & $add '| --- | --- |'
    foreach ($base in $XamppBases.Keys) {
        $note = '（PHP {0} が必要な場合）' -f $XamppBases[$base].PhpSeries
        if ($base -eq $recommended) {
            $note = '（おすすめ）'
        }
        & $add ('| `{0}` | 公式の XAMPP {1} をもとに、{2} などを更新したもの{3} |' -f (Get-SetupFileName $base $Pins), $base, (Join-JapaneseList (Get-UpdatedComponent $base $Pins)), $note)
    }
    & $add ''
    & $add 'Apache、PHP、XAMPP コントロールパネルは必須で、MariaDB と phpMyAdmin は選んで入れられます。サポートが終わっているか古い Perl、Tomcat、FileZilla Server、Mercury Mail、Webalizer、fake sendmail は入りません。インストーラーは、以前のリリースと同じ製品として登録されます。'
    & $add ''
    & $add 'XAMPP の初期設定から次の点を変えています（既存の XAMPP の更新では、これらの変更は加えません）。'
    & $add ''
    & $add '- `/php-cgi/` で `php-cgi.exe` を公開しない（PHP は Apache のモジュールとして動くため不要です）'
    & $add '- `/cgi-bin/` と、ダッシュボードの `phpinfo.php` は、この PC からだけ使える'
    & $add '- MariaDB は 127.0.0.1 だけで待ち受ける（ほかの PC からは接続できません）'
    & $add '- PHP の zip 拡張を有効にする'
    & $add ''
    $vc = ($Pins.Apache.VcRuntime -split '\.')[0..1] -join '.'
    & $add "Microsoft Visual C++ 再頒布可能パッケージ（x64）$vc 以上が必要です。コード署名がないため、SmartScreen の警告が出ることがあります。下の ``SHA256SUMS.txt`` の SHA-256 と照合してから実行してください。"
    & $add ''
    & $add '## 確認した内容'
    & $add ''
    & $add "GitHub Actions の使い捨ての Windows（$RunnerOs）で確かめました。インストールを伴う確認は、それぞれ別の新しい Windows で行っています。インストーラーと更新スクリプトでの更新では、更新の前に、元の MariaDB にデータを書き込んで（XAMPP と同じく）強制終了させ、そのデータが新しい版に移行されることと、``update-xampp.bat -Restore`` で更新前とまったく同じに戻ることも確かめています。"
    & $add ''
    & $add (Get-TestLine $Tests)
    & $add ''
    & $add '## ファイル'
    & $add ''
    & $add '| ファイル | 内容 |'
    & $add '| --- | --- |'
    foreach ($file in $Files) {
        & $add ('| `{0}` | {1} |' -f $file.Name, $file.Description)
    }
    & $add ''
    & $add '## 注意'
    & $add ''
    foreach ($base in $XamppBases.Keys) {
        $end = $XamppBases[$base].PhpSupportEnd
        if (-not $end) {
            continue
        }
        $endDate = [datetime]::ParseExact($end, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $today = [DateTimeOffset]::UtcNow.ToOffset($Jst).Date
        if ($endDate -lt $today) {
            & $add ('- PHP {0} 系のサポートは {1}に終わりました。XAMPP {2} 版の PHP は、これ以上更新されません。XAMPP {3} 版への移行を検討してください。' -f $XamppBases[$base].PhpSeries, (Format-JapaneseDate $end), $base, $recommended)
        } elseif (($endDate - $today).TotalDays -le 366) {
            & $add ('- PHP {0} 系のサポートは {1}で終わります。それ以降は修正版が出ないため、XAMPP {2} 版への移行を検討してください。' -f $XamppBases[$base].PhpSeries, (Format-JapaneseDate $end), $recommended)
        }
    }
    & $add '- XAMPP は開発用の環境です。インターネットには公開しないでください。'
    return $sb.ToString()
}

# 新しいリリースが出たことを、前のリリースの先頭に足す文
function Get-SupersededNote([string]$Tag, [string]$Repository, [string]$ChangeTitle) {
    return "> [!NOTE]`n> 新しいリリース [$Tag](https://github.com/$Repository/releases/tag/$Tag) があります（$ChangeTitle）。新しいリリースを使ってください。`n`n"
}

function Get-MirrorNotes($Pins) {
    $date = Get-ApacheBuildDate $Pins.Apache.File
    $toolset = Get-ApacheToolset $Pins.Apache.File
    $file = $Pins.Apache.File
    return @"
[Apache Lounge](https://www.apachelounge.com/download/) が配布している Apache HTTP Server $($Pins.Apache.Version) の Windows 版（$(Format-JapaneseDate $date)ビルド、$toolset、OpenSSL $($Pins.Apache.OpenSsl)）を、そのままの形で置いています。Apache Lounge は最新版しか置かないため、``update-xampp-apache.bat`` が Apache Lounge から取得できないときに使います。

| ファイル | 内容 |
| --- | --- |
| ``$file`` | Apache Lounge の配布物（未改変） |
| ``$file.txt`` | Apache Lounge が公開しているチェックサム |

SHA-256: ``$($Pins.Apache.Sha256)``

Apache HTTP Server は Apache License 2.0 で配布されています。同梱のライブラリのライセンスは、zip 内の ``Apache24\LICENSE.txt`` と ``Apache24\NOTICE.txt`` を参照してください。ソースコードは [httpd.apache.org](https://httpd.apache.org/download.cgi) から入手できます。

Apache HTTP Server、Apache、および Apache のフェザーロゴは、The Apache Software Foundation の商標です。

"@
}

function Get-MirrorTitle($Pins) {
    return 'Apache Lounge httpd {0}（{1} ビルド）のミラー' -f $Pins.Apache.Version, (Get-ApacheBuildDate $Pins.Apache.File)
}
