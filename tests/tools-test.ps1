<#
.SYNOPSIS
    自動リリースの道具（tools\pins.ps1、tools\release-common.ps1）を確かめます。

.DESCRIPTION
    更新スクリプトと README の写しを一時フォルダに作り、その中だけを書き換えて、次のことを確かめます。
    上流には問い合わせません（上流の版は、この試験の中で作ったものを使います）。
      - ピンを読めること、書き換えたピンを読み直せること（文字列、配列、ハッシュテーブルへの追加、配列の先頭への追加）
      - 古いピンに対して、上流に新しい版があるときに、自動で入れ替えるもの・待つもの・人が確かめるものに正しく分けること
      - 自動で入れ替えたあとのピンが、上流の値と同じになること
      - README の版（<!--v:...--> と「入れ替える部品」の表）がピンに合わせて書き換わること
      - リリースノートと前のリリースへの案内を作れること
      - PE ファイルの読み込む関数を読めること

.EXAMPLE
    .\tests\tools-test.ps1
#>
[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$sourceRoot = Split-Path -Parent $PSScriptRoot
$work = Join-Path ([IO.Path]::GetTempPath()) ('xampp-tools-test-' + [guid]::NewGuid().ToString('N'))
$copy = Join-Path $work 'repo'
New-Item -ItemType Directory -Force -Path (Join-Path $copy 'tools') | Out-Null
foreach ($file in @(Get-ChildItem -LiteralPath $sourceRoot -File | Where-Object { $_.Name -like 'update-xampp*.ps1' -or $_.Name -in 'xampp-update-common.ps1', 'README.md' })) {
    Copy-Item -LiteralPath $file.FullName -Destination $copy
}
foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $sourceRoot 'tools') -Filter '*.ps1' -File)) {
    Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $copy 'tools')
}
# 写しの道具を読み込む（$RepoRoot は写しのフォルダになる）
. (Join-Path $copy 'tools\release-common.ps1')
# zip を取得して確かめる処理は、この試験では行わない
function Test-AutoCandidate($Pins, $Item, [string]$DownloadDir) { return $null }

$results = New-Object 'System.Collections.Generic.List[object]'
function Add-Result([string]$Name, [bool]$Ok, [string]$Detail) {
    $mark = 'NG'
    $color = 'Red'
    if ($Ok) {
        $mark = 'OK'
        $color = 'Green'
    }
    $results.Add([pscustomobject]@{ Result = $mark; Check = $Name; Detail = $Detail })
    Write-Host ('  [{0}] {1}: {2}' -f $mark, $Name, $Detail) -ForegroundColor $color
}

function Test-Step([string]$Name, [scriptblock]$Block) {
    try {
        $detail = & $Block
        Add-Result $Name $true ([string]$detail)
    } catch {
        Add-Result $Name $false $_.Exception.Message
    }
}

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) {
        throw $Message
    }
}

$now = [DateTimeOffset]::UtcNow
$longAgo = $now.AddDays(-3).ToString('o')
$fakeHash = 'F' * 64

# 版の 3 つめの数を $Delta だけ動かす（8.5.13 → 8.5.12 など）
function Step-Version([string]$Version, [int]$Delta) {
    $parts = $Version -split '\.'
    $parts[2] = [string]([Math]::Max(0, [int]$parts[2] + $Delta))
    return $parts -join '.'
}

# 上流の状態（Get-UpstreamState と同じ形）を、ピンから作る
function New-FakeUpstream($Pins) {
    $state = [ordered]@{ Php = [ordered]@{}; MariaDb = [ordered]@{}; Errors = @() }
    foreach ($series in $Pins.Php.Keys) {
        $p = $Pins.Php[$series]
        $state.Php[$series] = [pscustomobject]@{ Missing = $false; Version = $p.Version; Toolsets = @(Get-PhpToolset $p.File); File = $p.File; Sha256 = $p.Sha256; Urls = @($p.Urls); ReleasedAt = $longAgo }
    }
    $a = $Pins.Apache
    $state.Apache = [pscustomobject]@{ Missing = $false; Toolsets = @('VS18'); Version = $a.Version; Build = (Get-ApacheBuild $a.File); File = $a.File; Sha256 = $a.Sha256
        Urls = @($a.Urls); ChecksumUrl = "$($a.Urls[0]).txt"; ReleasedAt = $longAgo; OpenSsl = $a.OpenSsl }
    foreach ($series in $Pins.MariaDb.Keys) {
        $m = $Pins.MariaDb[$series]
        $state.MariaDb[$series] = [pscustomobject]@{ Missing = $false; Version = $m.Version; File = $m.File; Folder = $m.Folder; Sha256 = $m.Sha256; Urls = @($m.Urls); ReleasedAt = $longAgo }
    }
    $pma = $Pins.PhpMyAdmin
    $state.PhpMyAdmin = [pscustomobject]@{ Missing = $false; Version = $pma.Version; File = $pma.File; Folder = $pma.Folder; Sha256 = $pma.Sha256; Urls = @($pma.Urls); ReleasedAt = $longAgo; NewerBranches = @() }
    $ca = $Pins.CaBundle
    $state.CaBundle = [pscustomobject]@{ Missing = $false; Version = $ca.Version; File = $ca.File; Sha256 = $ca.Sha256; Urls = @($ca.Urls); ReleasedAt = $longAgo }
    $state.ArchiveTar = [pscustomobject]@{ Missing = $false; Version = $Pins.ArchiveTar.Version }
    $rows = @($XamppBases.Keys | ForEach-Object { [pscustomobject]@{ Version = $_; Build = (Get-ReviewedXamppBuild $_); File = ''; Includes = '' } })
    $state.Xampp = [pscustomobject]@{ Missing = $false; Versions = @($XamppBases.Keys); Rows = $rows }
    $state.PhpState = [pscustomobject]@{ Missing = $false; Series = [ordered]@{ '8.2' = [pscustomobject]@{ State = 'security'; SecurityEnd = $now.AddDays(20).ToString('o') }; '8.5' = [pscustomobject]@{ State = 'stable'; SecurityEnd = '2029-12-31T00:00:00+00:00' } } }
    return $state
}

try {
    Write-Host "==> 自動リリースの道具の確認（作業フォルダ: $work）"
    $current = Get-XamppPins $RepoRoot
    $readme = [IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'))
    $newest = @($XamppBases.Keys)[0]
    $official = $XamppBases[$newest].Official
    $phpSeries = $XamppBases[$newest].PhpSeries
    $mariaSeries = $XamppBases[$newest].MariaDbSeries

    Test-Step 'ピンを読む' {
        foreach ($base in $XamppBases.Keys) {
            Assert-True ($current.Php.Contains($XamppBases[$base].PhpSeries)) "PHP $($XamppBases[$base].PhpSeries) 系のピンがありません。"
            Assert-True ($current.MariaDb.Contains($XamppBases[$base].MariaDbSeries)) "MariaDB $($XamppBases[$base].MariaDbSeries) 系のピンがありません。"
        }
        foreach ($pin in @(@($current.Php.Values) + @($current.Apache) + @($current.MariaDb.Values) + @($current.PhpMyAdmin, $current.CaBundle, $current.ArchiveTar))) {
            Assert-True ($pin.Version -and $pin.File -and $pin.Sha256 -match '^[0-9A-Fa-f]{64}$' -and @($pin.Urls).Count -ge 1) "$($pin.File) のピンが足りません。"
        }
        'PHP {0}、Apache {1}、MariaDB {2}、phpMyAdmin {3}、CA バンドル {4}' -f (@($current.Php.Values | ForEach-Object Version) -join ' / '), $current.Apache.Version,
            (@($current.MariaDb.Values | ForEach-Object Version) -join ' / '), $current.PhpMyAdmin.Version, $current.CaBundle.Version
    }

    Test-Step 'README の版がピンと合っている' {
        Assert-True ((Update-ReadmeText $readme $current) -eq $readme) 'README を今のピンで書き直すと変わります（tools\update-readme.ps1 で直してください）。'
        $markers = [regex]::Matches($readme, '<!--v:([^>]+)-->').Count
        "<!--v:...--> が $markers か所"
    }

    Test-Step 'README の知らないキーは止める' {
        $failed = $false
        try { Get-ReadmeValue 'Php:9.9' $current | Out-Null } catch { $failed = $true }
        Assert-True $failed '知らないキーで止まりませんでした。'
        'Php:9.9 で止まる'
    }

    # 今より 1 つ古い版のピン（上流に新しい版がある状態を作る）
    $oldApache = Step-Version $current.Apache.Version -1
    $old = @{
        Php    = @{ Version = (Step-Version $current.Php[$phpSeries].Version -1) }
        Apache = @{ Version = $oldApache; File = "httpd-$oldApache-250101-Win64-VS18.zip"; Sha256 = ('B' * 64); OpenSsl = '3.5.4' }
        Maria  = @{ Version = (Step-Version $current.MariaDb[$mariaSeries].Version -1) }
    }
    $old.Php.File = 'php-{0}-Win32-{1}-x64.zip' -f $old.Php.Version, (Get-PhpToolset $current.Php[$phpSeries].File)
    $old.Maria.File = "mariadb-$($old.Maria.Version)-winx64.zip"
    $old.Maria.Folder = "mariadb-$($old.Maria.Version)-winx64"
    Test-Step 'ピンを古い版に書き換える' {
        Set-PinValue $RepoRoot @(
            @{ Source = 'Php'; Keys = @($phpSeries, 'Version'); Value = $old.Php.Version }
            @{ Source = 'Php'; Keys = @($phpSeries, 'File'); Value = $old.Php.File }
            @{ Source = 'Php'; Keys = @($phpSeries, 'Sha256'); Value = ('a' * 64) }
            @{ Source = 'Php'; Keys = @($phpSeries, 'Urls'); Value = @("https://example.invalid/$($old.Php.File)") }
            @{ Source = 'Apache'; Keys = @('Version'); Value = $old.Apache.Version }
            @{ Source = 'Apache'; Keys = @('File'); Value = $old.Apache.File }
            @{ Source = 'Apache'; Keys = @('Sha256'); Value = $old.Apache.Sha256 }
            @{ Source = 'Apache'; Keys = @('OpenSsl'); Value = $old.Apache.OpenSsl }
            @{ Source = 'MariaDb'; Keys = @($mariaSeries, 'Version'); Value = $old.Maria.Version }
            @{ Source = 'MariaDb'; Keys = @($mariaSeries, 'File'); Value = $old.Maria.File }
            @{ Source = 'MariaDb'; Keys = @($mariaSeries, 'Folder'); Value = $old.Maria.Folder }
            @{ Source = 'MariaDb'; Keys = @($mariaSeries, 'Sha256'); Value = ('C' * 64) }
        )
        $pins = Get-XamppPins $RepoRoot
        Assert-True ($pins.Php[$phpSeries].Version -eq $old.Php.Version -and $pins.Php[$phpSeries].Sha256 -eq ('a' * 64)) "PHP $phpSeries のピンが書き換わっていません。"
        Assert-True (@($pins.Php[$phpSeries].Urls).Count -eq 1 -and $pins.Php[$phpSeries].Urls[0] -like '*example.invalid*') "PHP $phpSeries の URL（1 つの配列）が書き換わっていません。"
        foreach ($series in @($current.Php.Keys | Where-Object { $_ -ne $phpSeries })) {
            Assert-True ($pins.Php[$series].Version -eq $current.Php[$series].Version) "PHP $series のピンまで変わりました。"
        }
        Assert-True ($pins.Apache.File -eq $old.Apache.File -and $pins.MariaDb[$mariaSeries].Folder -eq $old.Maria.Folder) 'Apache か MariaDB のピンが書き換わっていません。'
        $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'update-xampp-php.ps1'))
        Assert-True ($text.Contains("        Urls    = @('https://example.invalid/$($old.Php.File)')`r`n")) '1 つだけの配列の書き方が想定と違います。'
        Assert-True (Test-FileBom (Join-Path $RepoRoot 'update-xampp-php.ps1')) 'BOM がなくなりました。'
        "PHP $($old.Php.Version)、Apache $($old.Apache.Version)、MariaDB $($old.Maria.Version) にした"
    }

    $oldPins = Get-XamppPins $RepoRoot
    Test-Step 'README を古い版に合わせる' {
        [void](Update-Readme $RepoRoot $oldPins)
        $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'))
        Assert-True ($text.Contains("<!--v:Php:$phpSeries-->$($old.Php.Version)<!--/v--> に入れ替えます")) 'PHP の版が書き換わっていません。'
        Assert-True ($text.Contains("<!--v:Apache:File-->``$($old.Apache.File)``<!--/v-->")) 'Apache のファイル名（コードの書式）が書き換わっていません。'
        # 公式の XAMPP と同じ版なら「入れ替えない」、違えば版と、上流の修正内容へのリンク
        $phpAfter = $old.Php.Version
        if ($phpAfter -eq $official.Php) {
            $phpAfter = '入れ替えない'
        }
        Assert-True ($text -match ('\| PHP \| {0} \| {1} \| [^|]*<!--auto-->' -f [regex]::Escape($official.Php), [regex]::Escape($phpAfter))) "$newest の表の PHP の行が想定と違います。"
        $old82 = $XamppBases[@($XamppBases.Keys)[-1]].Official
        Assert-True ($text -match ('\| Apache \| {0}（OpenSSL {1}） \| {2}（OpenSSL 3\.5\.4） \| [^|]*<!--auto-->' -f [regex]::Escape($old82.Apache), [regex]::Escape($old82.OpenSsl), [regex]::Escape($old.Apache.Version))) '公式の XAMPP 8.2.12 の表の Apache の行が想定と違います。'
        $setup = 'xampp-{0}-php{1}-apache{2}-mariadb{3}-setup.exe' -f $newest, $old.Php.Version, $old.Apache.Version, $old.Maria.Version
        Assert-True ($text.Contains("<!--v:Setup:$newest-->``$setup``<!--/v-->")) 'インストーラーの名前が想定と違います。'
        $updated = @()
        if ($old.Php.Version -ne $official.Php) { $updated += 'PHP' }
        if ($old.Apache.Version -ne $official.Apache) { $updated += 'Apache' }
        if ($old.Maria.Version -ne $official.MariaDb) { $updated += 'MariaDB' }
        if ($current.PhpMyAdmin.Version -ne $official.PhpMyAdmin) { $updated += 'phpMyAdmin' }
        Assert-True ($text.Contains("<!--v:Setup:$($newest):Updated-->$(Join-JapaneseList $updated)<!--/v-->")) 'インストーラーの説明（入れ替える部品）が想定と違います。'
        '版の値、表、インストーラーの名前が書き換わる'
    }

    $upstream = New-FakeUpstream $current
    Test-Step '上流に新しい版があるときに自動で入れ替えるもの' {
        $plan = Get-UpdatePlan $oldPins $upstream 24 $now
        $kinds = @($plan.Auto | ForEach-Object { '{0}{1}' -f $_.Kind, $_.Series }) -join ','
        Assert-True ($kinds -eq "Php$phpSeries,Apache,MariaDb$mariaSeries") "自動で入れ替えるものが想定と違います: $kinds"
        Assert-True (@($plan.Manual).Count -eq 0 -and @($plan.Waiting).Count -eq 0) "人が確かめるもの・待つものがあります: $(@($plan.Manual | ForEach-Object Title) -join ', ')"
        $kinds
    }

    Test-Step '自動で入れ替えたピンが上流と同じになる' {
        $plan = Get-UpdatePlan $oldPins $upstream 24 $now
        $plan = Invoke-AutoUpdate $plan $RepoRoot (Join-Path $work 'downloads')
        $pins = Get-XamppPins $RepoRoot
        foreach ($pair in @(@($pins.Php[$phpSeries], $current.Php[$phpSeries]), @($pins.Apache, $current.Apache), @($pins.MariaDb[$mariaSeries], $current.MariaDb[$mariaSeries]))) {
            $a = $pair[0]
            $b = $pair[1]
            Assert-True ($a.Version -eq $b.Version -and $a.File -eq $b.File -and $a.Sha256 -eq $b.Sha256 -and (@($a.Urls) -join ' ') -eq (@($b.Urls) -join ' ')) "$($b.File) のピンが上流と違います。"
        }
        Assert-True ($pins.Apache.OpenSsl -eq $current.Apache.OpenSsl) 'Apache の OpenSSL の版が上流と違います。'
        $version = $current.Php[$phpSeries].Version
        Assert-True ($pins.Php[$phpSeries].Fixes -like "*。最新の修正は $version までの修正（https://www.php.net/ChangeLog-8.php#$version）") "PHP の Fixes が想定と違います: $($pins.Php[$phpSeries].Fixes)"
        $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'update-xampp-php.ps1'))
        if (@($current.Php[$phpSeries].Urls).Count -gt 1) {
            Assert-True ($text.Contains("        Urls    = @(`r`n            '$($current.Php[$phpSeries].Urls[0])'`r`n")) '複数の URL の配列の書き方が想定と違います。'
        }
        # 2 回目は、上の Fixes の自動の部分を置き換える（増えていかない）
        Set-PinValue $RepoRoot @(@{ Source = 'Php'; Keys = @($phpSeries, 'Version'); Value = $old.Php.Version })
        $null = Invoke-AutoUpdate (Get-UpdatePlan (Get-XamppPins $RepoRoot) $upstream 24 $now) $RepoRoot (Join-Path $work 'downloads')
        $fixes = (Get-XamppPins $RepoRoot).Php[$phpSeries].Fixes
        Assert-True (([regex]::Matches($fixes, '最新の修正は')).Count -eq 1) "Fixes の自動の部分が増えました: $fixes"
        "PHP $phpSeries、Apache、MariaDB $mariaSeries のピンが上流と同じ"
    }

    Test-Step 'README を新しい版に合わせる' {
        $pins = Get-XamppPins $RepoRoot
        [void](Update-Readme $RepoRoot $pins)
        $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'))
        $strip = { param($t) [regex]::Replace(([regex]::Replace($t, '(?s)<!-- auto:components .*?<!-- /auto:components -->', '')), '<!--auto-->.*?<!--/auto-->', '') }
        Assert-True ((& $strip $text) -eq (& $strip $readme)) '「入れ替える部品」の表のほかが、もとの README と違います。'
        $phpAfter = $current.Php[$phpSeries].Version
        if ($phpAfter -eq $official.Php) {
            $phpAfter = '入れ替えない'
        }
        Assert-True ($text -match ('\| PHP \| {0} \| {1} \| ' -f [regex]::Escape($official.Php), [regex]::Escape($phpAfter))) "$newest の表の PHP の行が想定と違います。"
        Assert-True ((Update-ReadmeText $text $pins) -eq $text) 'もう一度書き直すと変わります。'
        '表のほかは、もとの README と同じ'
    }

    Test-Step 'CA バンドルの入れ替え（以前の版を Known と Installed に足す）' {
        $pins = Get-XamppPins $RepoRoot
        $fake = New-FakeUpstream $pins
        $newDate = [datetime]::ParseExact($pins.CaBundle.Version, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture).AddDays(30).ToString('yyyy-MM-dd')
        $fake.CaBundle = [pscustomobject]@{ Missing = $false; Version = $newDate; File = "cacert-$newDate.pem"; Sha256 = $fakeHash; Urls = @("https://curl.se/ca/cacert-$newDate.pem"); ReleasedAt = $longAgo }
        $plan = Invoke-AutoUpdate (Get-UpdatePlan $pins $fake 24 $now) $RepoRoot (Join-Path $work 'downloads')
        Assert-True ((@($plan.Auto | ForEach-Object Kind) -join ',') -eq 'CaBundle') 'CA バンドルだけを入れ替えるはずです。'
        $after = (Get-XamppPins $RepoRoot).CaBundle
        Assert-True ($after.Version -eq $newDate -and $after.Sha256 -eq $fakeHash) 'CA バンドルのピンが書き換わっていません。'
        Assert-True ($after.Known.Contains($pins.CaBundle.Sha256)) '以前の版が Known にありません。'
        Assert-True ($after.Installed[0] -eq $fakeHash -and @($after.Installed).Count -eq @($pins.CaBundle.Installed).Count + 1) '新しい版が Installed の先頭にありません。'
        $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'update-xampp-php.ps1'))
        if (-not $pins.CaBundle.Known.Contains($pins.CaBundle.Sha256)) {
            Assert-True ($text.Contains("        '$($pins.CaBundle.Sha256)' = '$($pins.CaBundle.Version)'  # このスクリプトの以前の版`r`n    }")) 'Known に足した行の書き方が想定と違います。'
        }
        Assert-True ($text.Contains("    Installed = @(`r`n        '$fakeHash'`r`n")) 'Installed に足した行の書き方が想定と違います。'
        "Known に以前の版、Installed の先頭に新しい版（$newDate）"
    }

    Test-Step '人が確かめるもの・待つものに分ける' {
        $pins = Get-XamppPins $RepoRoot
        $fake = New-FakeUpstream $pins
        $otherSeries = @($pins.Php.Keys | Where-Object { $_ -ne $phpSeries })[0]
        $otherMaria = @($pins.MariaDb.Keys | Where-Object { $_ -ne $mariaSeries })[0]
        # 公開から 1 時間しかたっていない、もう 1 つの PHP の系列の新しい版
        $newer = Step-Version $pins.Php[$otherSeries].Version 1
        $toolset = Get-PhpToolset $pins.Php[$otherSeries].File
        $fake.Php[$otherSeries] = [pscustomobject]@{ Missing = $false; Version = $newer; Toolsets = @($toolset); File = "php-$newer-Win32-$toolset-x64.zip"; Sha256 = $fakeHash; Urls = @('https://example.invalid/'); ReleasedAt = $now.AddHours(-1).ToString('o') }
        # PHP の新しい版が、別の Visual Studio の版でだけ出た
        $phpNewer = Step-Version $pins.Php[$phpSeries].Version 1
        $fake.Php[$phpSeries] = [pscustomobject]@{ Missing = $false; Version = $phpNewer; Toolsets = @('vs99'); File = $null }
        # MariaDB の一方は同じ版のまま SHA-256 が変わり、もう一方は上流のほうが古い
        $m = $pins.MariaDb[$otherMaria]
        $fake.MariaDb[$otherMaria] = [pscustomobject]@{ Missing = $false; Version = $m.Version; File = $m.File; Folder = $m.Folder; Sha256 = $fakeHash; Urls = @($m.Urls); ReleasedAt = $longAgo }
        $mariaOlder = Step-Version $pins.MariaDb[$mariaSeries].Version -100
        if ($mariaOlder -eq $pins.MariaDb[$mariaSeries].Version) {
            $mariaOlder = '{0}.0' -f $mariaSeries
            $fake.MariaDb[$mariaSeries] = $null
        } else {
            $fake.MariaDb[$mariaSeries] = [pscustomobject]@{ Missing = $false; Version = $mariaOlder; File = "mariadb-$mariaOlder-winx64.zip"; Folder = "mariadb-$mariaOlder-winx64"; Sha256 = $fakeHash; Urls = @('https://example.invalid/'); ReleasedAt = $longAgo }
        }
        # Apache は次の系列
        $apacheMajor = '{0}.{1}.0' -f ($pins.Apache.Version -split '\.')[0], ([int]($pins.Apache.Version -split '\.')[1] + 2)
        $fake.Apache = [pscustomobject]@{ Missing = $false; Toolsets = @('VS18'); Version = $apacheMajor; Build = '270101'; File = "httpd-$apacheMajor-270101-Win64-VS18.zip"; Sha256 = $fakeHash; Urls = @('https://example.invalid/'); ChecksumUrl = ''; ReleasedAt = $longAgo }
        $pmaNext = '{0}.0.0' -f ([int]($pins.PhpMyAdmin.Version -split '\.')[0] + 1)
        $fake.PhpMyAdmin.NewerBranches = @($pmaNext)
        $tarNext = '{0}.{1}.0' -f ($pins.ArchiveTar.Version -split '\.')[0], ([int]($pins.ArchiveTar.Version -split '\.')[1] + 1)
        $fake.ArchiveTar = [pscustomobject]@{ Missing = $false; Version = $tarNext; Url = "https://github.com/pear/Archive_Tar/releases/tag/$tarNext" }
        # 公式の XAMPP: 系列の新しい版（もとにする 2 つの系列のそれぞれ）、新しい系列、もとにする版の作り直し、関係のない古い系列
        $xamppPatch = Step-Version $newest 1
        $xamppMinor = '{0}.{1}.0' -f ($newest -split '\.')[0], ([int]($newest -split '\.')[1] + 1)
        # もとにする版のどれとも違う、古い系列（8.6.0、8.5.13、8.2.12 なら 8.4）
        $baseSeries = @($XamppBases.Keys | ForEach-Object { Get-SeriesText $_ })
        $olderMinor = [int]($newest -split '\.')[1] - 1
        while ($olderMinor -gt 0 -and $baseSeries -contains ('{0}.{1}' -f ($newest -split '\.')[0], $olderMinor)) {
            $olderMinor--
        }
        $xamppOlder = '{0}.{1}.30' -f ($newest -split '\.')[0], $olderMinor
        $otherBase = @($XamppBases.Keys)[-1]
        $otherPatch = Step-Version $otherBase 1
        $rebuild = (Get-ReviewedXamppBuild $newest) + 1
        $fake.Xampp = [pscustomobject]@{ Missing = $false; Versions = @(); Rows = @(
            [pscustomobject]@{ Version = $xamppOlder; Build = 0; File = ''; Includes = '' }
            [pscustomobject]@{ Version = $otherPatch; Build = 0; File = ''; Includes = '' }
            [pscustomobject]@{ Version = $newest; Build = $rebuild; File = "xampp-windows-x64-$newest-$rebuild-VS17-installer.exe"; Includes = 'Includes: Apache 2.4.99, OpenSSL 9.9.9' }
            [pscustomobject]@{ Version = $xamppPatch; Build = 0; File = ''; Includes = '' }
            [pscustomobject]@{ Version = $xamppMinor; Build = 0; File = ''; Includes = '' }
        ) }
        $fake.PhpState.Series[$otherSeries] = [pscustomobject]@{ State = 'eol'; SecurityEnd = $now.AddDays(-1).ToString('o') }
        $fake.Errors = @([pscustomobject]@{ Source = 'Apache Friends'; Message = 'テスト' })
        $plan = Get-UpdatePlan $pins $fake 24 $now
        $ids = @($plan.Manual | ForEach-Object Id)
        $expected = @("php-toolset-$phpSeries-$phpNewer", "hash-MariaDb-$otherMaria-$($m.Version)", "apache-series-$apacheMajor", "phpmyadmin-$pmaNext",
            "archivetar-$tarNext", "xampp-$xamppPatch", "xampp-$xamppMinor", "xampp-$otherPatch", "xampp-rebuild-$newest-$rebuild", "php-eol-$otherSeries")
        if ($fake.MariaDb[$mariaSeries]) {
            $expected += "older-MariaDb-$mariaSeries"
        }
        $missing = @($expected | Where-Object { $ids -notcontains $_ })
        $extra = @($ids | Where-Object { $expected -notcontains $_ })
        Assert-True ($missing.Count -eq 0 -and $extra.Count -eq 0) "人が確かめるものが想定と違います（足りない: $($missing -join ', ')、余分: $($extra -join ', ')）"
        Assert-True (@($plan.Auto).Count -eq 0) "自動で入れ替えるものがあります: $(@($plan.Auto | ForEach-Object Label) -join ', ')"
        Assert-True ((@($plan.Waiting | ForEach-Object { "$($_.Kind)$($_.Series)" }) -join ',') -eq "Php$otherSeries") '待つものが想定と違います。'
        Assert-True (@($plan.Errors).Count -eq 1) '調べられなかったものが引き継がれていません。'
        Assert-True (@($plan.Manual | Where-Object { $_.Title -notlike '`[自動リリース`] *' }).Count -eq 0) 'Issue の題名の形が違います。'
        $rebuildItem = @($plan.Manual | Where-Object { $_.Id -eq "xampp-rebuild-$newest-$rebuild" })[0]
        Assert-True ($rebuildItem.Body.Contains('Includes: Apache 2.4.99, OpenSSL 9.9.9')) '作り直し版の Issue に、同梱の部品が書かれていません。'
        $tarItem = @($plan.Manual | Where-Object { $_.Id -eq "archivetar-$tarNext" })[0]
        Assert-True ($tarItem.Body.Contains("https://github.com/pear/Archive_Tar/releases/tag/$tarNext")) 'Archive_Tar の Issue に、GitHub のリリースが書かれていません。'
        "人が確かめるもの $($ids.Count) 件、待つもの 1 件"
    }

    Test-Step '同じ版の作り直し（Apache）は自動で入れ替える' {
        $pins = Get-XamppPins $RepoRoot
        $fake = New-FakeUpstream $pins
        $a = $pins.Apache
        $build = [string]([int](Get-ApacheBuild $a.File) + 1)
        $file = 'httpd-{0}-{1}-Win64-VS18.zip' -f $a.Version, $build
        $fake.Apache = [pscustomobject]@{ Missing = $false; Toolsets = @('VS18'); Version = $a.Version; Build = $build; File = $file; Sha256 = $fakeHash; Urls = @("https://example.invalid/$file"); ChecksumUrl = ''; ReleasedAt = $longAgo; OpenSsl = $a.OpenSsl }
        $plan = Get-UpdatePlan $pins $fake 24 $now
        Assert-True ((@($plan.Auto | ForEach-Object Kind) -join ',') -eq 'Apache') 'Apache の作り直しを自動で入れ替えません。'
        "$($a.File) → $file"
    }

    Test-Step 'リリースノートを作る' {
        $pins = Get-XamppPins $RepoRoot
        $tag = 'xampp-{0}-20990101' -f ($XamppBases.Keys -join '-')
        $files = @(
            [pscustomobject]@{ Kind = 'setup'; Name = (Get-SetupFileName $newest $pins); Description = "XAMPP $newest 版のインストーラー" }
            [pscustomobject]@{ Kind = 'scripts'; Name = (Get-ScriptsZipName $tag); Description = '更新スクリプト' }
        )
        $tests = @(
            [pscustomobject]@{ Order = 2; Description = '公式の XAMPP をインストーラーで更新'; Ok = $true; Steps = @([pscustomobject]@{ Step = 'Update'; Ok = $true; Detail = 'smoke-test.ps1 -ApplyUpdate の終了コード 0、すべての確認に通りました（26 項目）。（smoke-update.txt）' }) }
            [pscustomobject]@{ Order = 1; Description = '新しく入れる'; Ok = $true; Steps = @([pscustomobject]@{ Step = 'InstallerTest'; Ok = $true; Detail = 'installer-test.ps1 の終了コード 0、すべての確認に通りました（16 項目）。（installer-test.txt）' }) }
        )
        $notes = New-ReleaseNotes -Pins $pins -PreviousPins $oldPins -PreviousTag 'xampp-previous' -Tag $tag `
            -Repository 'example/xampp-security-update' -Files $files -Tests $tests -Commits @('fix: 例') -RunnerOs 'Windows Server'
        Assert-True ($notes -notmatch '\{\d\}') '埋め込まれていない {0} などがあります。'
        Assert-True ($notes.Contains("| PHP $phpSeries 系 | $($old.Php.Version) | $($current.Php[$phpSeries].Version) |")) "変わった部品の表に PHP $phpSeries がありません。"
        Assert-True ($notes.Contains("| Apache | $($old.Apache.Version)（250101 ビルド、OpenSSL 3.5.4） |")) '変わった部品の表に Apache がありません。'
        Assert-True ($notes.Contains("- 新しく入れる: 16 項目すべて問題なし`n- 公式の XAMPP をインストーラーで更新: 26 項目すべて問題なし")) '確認した内容の行が想定と違います。'
        Assert-True ($notes.Contains("``$(Get-ScriptsZipName $tag)`` をダウンロード")) '更新スクリプトの zip の名前がありません。'
        $title = Get-ChangeTitle (Compare-Pins $oldPins $pins)
        $expectedTitle = 'PHP {0}、Apache {1}、MariaDB {2}、CA バンドル {3} 版' -f $current.Php[$phpSeries].Version, $current.Apache.Version, $current.MariaDb[$mariaSeries].Version, $pins.CaBundle.Version
        Assert-True ($title -eq $expectedTitle) "タイトルが想定と違います: $title"
        $note = Get-SupersededNote $tag 'example/xampp-security-update' $title
        Assert-True ($note.StartsWith("> [!NOTE]`n> 新しいリリース [$tag](https://github.com/example/xampp-security-update/releases/tag/$tag)")) '前のリリースへの案内が想定と違います。'
        $mirror = Get-MirrorNotes $pins
        Assert-True ($mirror.Contains("$(Format-JapaneseDate (Get-ApacheBuildDate $pins.Apache.File))ビルド、VS18、OpenSSL $($pins.Apache.OpenSsl)")) 'ミラーの説明が想定と違います。'
        $same = New-ReleaseNotes -Pins $pins -PreviousPins $pins -PreviousTag 'xampp-previous' -Tag $tag -Repository 'example/xampp-security-update' -Files $files -Tests $tests -Commits @() -RunnerOs 'Windows Server'
        Assert-True ($same.Contains('部品の版は、[前のリリース（xampp-previous）]')) '部品の版が変わらないときの文が想定と違います。'
        # 前のリリースになかった版（いちばん新しい版の PHP の系列がピンにない）は「追加」になる
        Assert-True ((Get-ReleaseSummary $oldPins $pins) -eq "$title への更新") "要約が想定と違います: $(Get-ReleaseSummary $oldPins $pins)"
        $withoutNewest = Get-XamppPins $RepoRoot
        $withoutNewest.Php.Remove($phpSeries)
        $summary = Get-ReleaseSummary $withoutNewest $pins
        Assert-True ($summary -eq "XAMPP $newest 版の追加") "版を追加したときの要約が想定と違います: $summary"
        $added = New-ReleaseNotes -Pins $pins -PreviousPins $withoutNewest -PreviousTag 'xampp-previous' -Tag $tag -Repository 'example/xampp-security-update' -Files $files -Tests $tests -Commits @() -RunnerOs 'Windows Server'
        Assert-True ($added.Contains("XAMPP $newest 版を追加しました。")) '版を追加したときの文がありません。'
        "{0:N0} 文字、タイトル: $title" -f $notes.Length
    }

    Test-Step 'PE ファイルの読み込む関数を読む' {
        $exe = Join-Path (Get-SystemDir) 'notepad.exe'
        $imports = @(Get-PeImportFunction $exe)
        Assert-True ($imports.Count -gt 10) "notepad.exe から読み込む関数を読めません（$($imports.Count) 個）。"
        $odd = @($imports | Where-Object { $_ -notmatch '^[a-z0-9_.-]+\.(dll|drv|exe)!(#\d+|[A-Za-z_?@$][^!]*)$' })
        Assert-True ($odd.Count -eq 0) "読み込む関数の形が想定と違います: $($odd[0..2] -join ', ')"
        $apacheZip = Join-Path $sourceRoot "downloads\$($current.Apache.File)"
        if (Test-Path -LiteralPath $apacheZip) {
            $dir = Join-Path $work 'apache'
            Expand-ZipFile $apacheZip $dir
            $vc = Get-VcRuntimeImport $dir
            Assert-True ($vc.Count -gt 0) 'Apache の zip から Visual C++ ランタイムの関数を読めません。'
            return "notepad.exe $($imports.Count) 個、Apache の Visual C++ ランタイムの関数 $($vc.Count) 個"
        }
        "notepad.exe $($imports.Count) 個（downloads に Apache の zip がないので、Apache は確かめていない）"
    }
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

$ng = @($results | Where-Object { $_.Result -eq 'NG' })
Write-Host ''
if ($ng.Count -eq 0) {
    Write-Host ('{0} 項目すべて問題なし' -f $results.Count) -ForegroundColor Green
    exit 0
}
Write-Host ('{0} 項目中 {1} 項目に問題があります' -f $results.Count, $ng.Count) -ForegroundColor Red
exit 1
