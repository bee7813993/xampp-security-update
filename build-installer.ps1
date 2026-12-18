<#
.SYNOPSIS
    部品を更新した XAMPP のインストーラーを、Inno Setup で作ります（XAMPP 8.2.12 版と 8.5.13 版）。

.DESCRIPTION
    build-package.ps1 で作った作業フォルダ（work\stage-<版>\xampp）を次の部品に分け、installer\xampp-setup.iss を
    コンパイルして dist フォルダにセットアップ（.exe）と、その SHA-256 を書き出します。
    セットアップの最初に表示する説明（installer\notice-ja.txt）には、入る部品の版を埋め込みます。

      core        Apache、PHP、XAMPP コントロールパネルなど（必須）
      mariadb     MariaDB（mysql フォルダと mysql_start.bat / mysql_stop.bat）
      phpmyadmin  phpMyAdmin
      update      既存の XAMPP を更新するときに使うもの。更新スクリプト（scripts）と、その版の XAMPP の更新に使う
                  公式の配布物（files。downloads フォルダから写す）

    セットアップは、インストール先に同じ系列の XAMPP があると、新しく入れずに update の更新スクリプトでその XAMPP を
    更新します（htdocs、設定、データベースのデータは残します）。

    次のものは入れません。
      - サポートが終わっている、または古い部品: Perl、Tomcat、FileZilla Server、Mercury Mail、Webalizer、fake sendmail
      - PHP に同梱の LGPL の DLL（enchant 拡張と、それが使う glib）
      - php\windowsXamppPhp（公式の XAMPP に入っている、使われていない PHP の写し）
      - HTTPS 用の証明書と秘密鍵（インストールのときに、その PC だけの鍵で作る）

    新しく入れる場合に限り、次の設定を強化します（既存の XAMPP の更新では、設定は変えません）。
      - /php-cgi/ で php-cgi.exe を公開しない（httpd-xampp.conf の ScriptAlias をコメントにする）
      - /cgi-bin/ は、この PC からだけ使えるようにする（httpd.conf）
      - dashboard の phpinfo.php は、この PC からだけ見られるようにする（httpd-xampp.conf）
      - MariaDB は 127.0.0.1 だけで待ち受ける（my.ini の bind-address）
    また、新しく入れる場合は php.ini の zip 拡張を有効にします（ZipArchive を使うアプリのため）。

.PARAMETER Base
    もとにする XAMPP の版（8.6.0、8.5.13、8.2.12）。build-package.ps1 の -Base と同じものを指定します。

.PARAMETER Iscc
    Inno Setup の ISCC.exe。省略すると、よくあるインストール先から探します。

.EXAMPLE
    .\build-package.ps1 -Base 8.2.12
    .\build-installer.ps1 -Base 8.2.12
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('8.2.12', '8.5.13', '8.6.0')]
    [string]$Base,
    [string]$Iscc,
    [string]$WorkDir,
    [string]$OutDir
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'xampp-update-common.ps1')
. (Join-Path $PSScriptRoot 'tools\pins.ps1')

# Windows PowerShell 5.1 を -File で起動すると param の既定値では $PSScriptRoot が空なので、ここで決める
if (-not $WorkDir) { $WorkDir = Join-Path $PSScriptRoot 'work' }
if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot 'dist' }

# 版ごとの設定。AppGuid はインストーラーの AppId（版ごとに別の製品として登録する。8.2.12 版は以前のリリースと同じ）
$Installers = @{
    '8.2.12' = @{ AppGuid = 'BB7364E5-EE3F-4445-8B9B-B8B60ACC0445' }
    '8.5.13' = @{ AppGuid = 'B9498663-4B8D-4B84-BD12-371116791948' }
    '8.6.0'  = @{ AppGuid = '95FB95FE-8E60-43FC-B68E-4D33363A7768' }
}
# MariaDB の系列ごとのサポート期限
$MariaDbSupport = @{
    '10.11' = '2028 年 2 月'
    '11.4'  = '2029 年 5 月'
}

# core に入れないもの（XAMPP のフォルダからの相対パス）
$ExcludedDirs = @(
    'perl', 'tomcat', 'FileZillaFTP', 'MercuryMail', 'webalizer', 'sendmail'  # サポート切れ・古い部品
    'mysql', 'phpMyAdmin'                                                     # 別の部品にする
    'php\lib\enchant'                                                         # LGPL（enchant 拡張用）
    # 公式の XAMPP に入っている、php.net の PHP の写し。どこからも使われておらず、XAMPP 8.2.12 では更新前の
    # 古い PHP のまま残り、LGPL の DLL も含むため入れない
    'php\windowsXamppPhp'
)
$ExcludedFiles = @(
    'catalina_service.bat', 'catalina_start.bat', 'catalina_stop.bat'
    'filezilla_setup.bat', 'filezilla_start.bat', 'filezilla_stop.bat'
    'filezilla_service.bat'  # XAMPP 8.6.0 の新しい FileZilla Server 用
    'mercury_start.bat', 'mercury_stop.bat'
    'mysql_start.bat', 'mysql_stop.bat'
    'php\glib-2.dll', 'php\gmodule-2.dll', 'php\gobject-2.dll', 'php\libenchant2.dll', 'php\ext\php_enchant.dll'
    'apache\conf\ssl.crt\server.crt', 'apache\conf\ssl.key\server.key'
)

function Find-Iscc {
    if ($Iscc) {
        return (Resolve-Path -LiteralPath $Iscc).Path
    }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 7\ISCC.exe')
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
        (Join-Path $env:ProgramFiles 'Inno Setup 7\ISCC.exe')
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
    )
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path) {
            return $path
        }
    }
    throw 'Inno Setup の ISCC.exe が見つかりません。-Iscc で指定してください。'
}

# 設定ファイルの $Pattern を $Replacement（{NL} は改行）に置き換える。1 か所だけ見つからない場合は、
# XAMPP の設定が想定と違うので止める。文字コードを崩さないよう、1 バイトを 1 文字として扱う Latin-1 で読み書きする。
function Edit-ConfigOnce([string]$Path, [string]$Pattern, [string]$Replacement, [string]$Label) {
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $text = [IO.File]::ReadAllText($Path, $latin1)
    $newline = "`n"
    if ($text.Contains("`r`n")) {
        $newline = "`r`n"
    }
    $count = ([regex]::Matches($text, $Pattern)).Count
    if ($count -ne 1) {
        throw "$($Label): 書き換える箇所が $count か所見つかりました（1 か所のはず）: $Path"
    }
    [IO.File]::WriteAllText($Path, [regex]::Replace($text, $Pattern, $Replacement.Replace('{NL}', $newline)), $latin1)
    Write-Info $Label
}

# 新しく入れる場合だけの設定の強化。パスは XAMPP の書き方（/xampp/...）のままで、インストールのときに install.php が書き換える。
function Set-InstallerHardening([string]$Parts) {
    $xamppConf = Join-Path $Parts 'core\apache\conf\extra\httpd-xampp.conf'
    $xamppText = [IO.File]::ReadAllText($xamppConf, [Text.Encoding]::GetEncoding(28591))
    if ($xamppText -notmatch '(?m)^[ \t]*ScriptAlias[ \t]+/php-cgi/' -and $xamppText -match '(?m)^[ \t]*#[ \t]*ScriptAlias[ \t]+/php-cgi/') {
        # XAMPP 8.6.0 からは、公式の XAMPP でもコメントになっている
        Write-Info '/php-cgi/ で php-cgi.exe を公開しない（公式の XAMPP で、すでにコメントになっている）'
    }
    else {
        Edit-ConfigOnce $xamppConf '(?m)^ScriptAlias /php-cgi/ "/xampp/php/"[ \t]*(?=\r?\n)' (
            '# Disabled by the xampp-security-update installer: PHP runs as mod_php, so php-cgi.exe{NL}' +
            '# does not need to be reachable over HTTP. Uncomment this only if you switch to PHP-CGI.{NL}' +
            '#ScriptAlias /php-cgi/ "/xampp/php/"') '/php-cgi/ で php-cgi.exe を公開しない'
    }
    Edit-ConfigOnce $xamppConf '(<Directory "/xampp/htdocs/xampp">(?:(?!</Directory>)[\s\S])*?</Directory>)' (
        '$1{NL}{NL}' +
        '# Added by the xampp-security-update installer: phpinfo.php shows the paths and settings{NL}' +
        '# of this server, so it is only available from this PC.{NL}' +
        '<Directory "/xampp/htdocs/dashboard">{NL}' +
        '    <Files "phpinfo.php">{NL}' +
        '        Require local{NL}' +
        '    </Files>{NL}' +
        '</Directory>') 'dashboard の phpinfo.php は、この PC からだけ見られるようにする'
    Edit-ConfigOnce (Join-Path $Parts 'core\apache\conf\httpd.conf') '(<Directory "/xampp/cgi-bin">\r?\n(?:(?!</Directory>)[^\n]*\n)*?)([ \t]*)Require all granted' (
        '$1$2# Changed by the xampp-security-update installer: CGI scripts are only available from this PC.{NL}' +
        '$2Require local') '/cgi-bin/ は、この PC からだけ使えるようにする'
    Edit-ConfigOnce (Join-Path $Parts 'mariadb\mysql\bin\my.ini') '(?m)^# bind-address="127\.0\.0\.1"[ \t]*(?=\r?\n)' (
        '# Enabled by the xampp-security-update installer: accept connections only from this PC.{NL}' +
        'bind-address="127.0.0.1"') 'MariaDB は 127.0.0.1 だけで待ち受ける'
}

# 新しく入れる場合の php.ini で、zip 拡張を有効にする。Apache から読み込めない DLL がないことも確かめる
function Enable-InstallerExtension([string]$Parts) {
    $core = Join-Path $Parts 'core'
    Edit-ConfigOnce (Join-Path $core 'php\php.ini') '(?m)^;extension=zip[ \t]*(?=\r?\n)' 'extension=zip' 'PHP の zip 拡張を有効にする'
    $missing = Find-ApacheMissingDependency $core
    if (@($missing.Add).Count -gt 0 -or @($missing.Unresolved).Count -gt 0) {
        throw ('Apache から読み込めない DLL があります: {0}' -f ((@($missing.Add) + @($missing.Unresolved)) -join ', '))
    }
}

# 既存の XAMPP の更新に使うもの（update\scripts と update\files）を作る。files には、更新スクリプトが使う公式の配布物
# （各スクリプトの File）のうち、この版の XAMPP の更新に使うもの（PHP と MariaDB は、作業フォルダと同じ系列のもの）を写す
function New-UpdateKit([string]$Parts, $Versions) {
    $scripts = Join-Path $Parts 'update\scripts'
    $files = Join-Path $Parts 'update\files'
    New-Item -ItemType Directory -Force -Path $scripts, $files | Out-Null
    $names = @(Get-ChildItem -LiteralPath $PSScriptRoot -File | Where-Object { $_.Name -like 'update-xampp*' -and $_.Extension -in '.ps1', '.bat' } | ForEach-Object Name) +
        @('xampp-update-common.ps1', 'README.md', 'LICENSE')
    foreach ($name in $names) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $scripts -Force
    }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'installer\run-update.ps1') -Destination $scripts -Force

    $phpSeries = ($Versions.Php -split '\.')[0..1] -join '.'
    $mariaDbSeries = ($Versions.MariaDb -split '\.')[0..1] -join '.'
    $wanted = @()
    foreach ($script in @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'update-xampp-*.ps1' -File)) {
        foreach ($match in [regex]::Matches([IO.File]::ReadAllText($script.FullName), "(?m)^\s*File\s*=\s*'([^']+)'")) {
            $file = $match.Groups[1].Value
            if ($file -match '^php-(\d+\.\d+)\.' -and $Matches[1] -ne $phpSeries) {
                continue
            }
            if ($file -match '^mariadb-(\d+\.\d+)\.' -and $Matches[1] -ne $mariaDbSeries) {
                continue
            }
            $wanted += $file
        }
    }
    $downloads = Join-Path $PSScriptRoot 'downloads'
    foreach ($file in @($wanted | Select-Object -Unique)) {
        $path = Join-Path $downloads $file
        if (-not (Test-Path -LiteralPath $path)) {
            throw "更新に使う配布物が downloads フォルダにありません: $file（update-xampp.bat を一度実行するなどして用意してください）"
        }
        Copy-Item -LiteralPath $path -Destination $files -Force
        Write-Info ('{0}（{1:N0} MB）' -f $file, ((Get-Item -LiteralPath $path).Length / 1MB))
    }
    return $phpSeries
}

function Get-VersionText([string]$Path, [int]$Parts) {
    $version = ((Get-Item -LiteralPath $Path).VersionInfo.FileVersion -split ' ')[0].Trim()
    return ($version -split '\.')[0..($Parts - 1)] -join '.'
}

# 作業フォルダの XAMPP に入っている部品の版（説明に書くもの）
function Get-StageVersion([string]$Stage) {
    $versions = @{
        Php        = (Get-Item -LiteralPath (Join-Path $Stage 'php\php8ts.dll')).VersionInfo.ProductVersion.Trim()
        Apache     = Get-VersionText (Join-Path $Stage 'apache\bin\httpd.exe') 3
        MariaDb    = Get-VersionText (Join-Path $Stage 'mysql\bin\mysqld.exe') 3
        PhpMyAdmin = 'unknown'
        OpenSsl    = 'unknown'
        ArchiveTar = 'unknown'
        CaBundle   = 'unknown'
    }
    $versionFile = Join-Path $Stage 'phpMyAdmin\libraries\classes\Version.php'
    if ((Test-Path -LiteralPath $versionFile) -and ((Get-Content -LiteralPath $versionFile -Raw) -match "VERSION\s*=\s*'([\d.]+)'")) {
        $versions.PhpMyAdmin = $Matches[1]
    }
    $openSsl = Invoke-Native (Join-Path $Stage 'apache\bin\openssl.exe') @('version')
    if ($openSsl.Output -match 'OpenSSL (\d+\.\d+\.\d+)') {
        $versions.OpenSsl = $Matches[1]
    }
    $registry = Join-Path $Stage 'php\pear\.registry\archive_tar.reg'
    if ((Test-Path -LiteralPath $registry) -and ([IO.File]::ReadAllText($registry) -match 's:7:"version";a:2:\{s:7:"release";s:\d+:"([^"]+)"')) {
        $versions.ArchiveTar = $Matches[1]
    }
    # CA バンドルの先頭の「Certificate data from Mozilla as of: Thu Dec  3 04:12:02 2026 GMT」から日付を読む
    $caBundle = Join-Path $Stage 'apache\bin\curl-ca-bundle.crt'
    if ((Test-Path -LiteralPath $caBundle) -and ([IO.File]::ReadAllText($caBundle) -match 'as of:\s*\w+\s+(\w+)\s+(\d+)\s+[\d:]+\s+(\d{4})')) {
        $date = [datetime]::ParseExact(('{0} {1} {2}' -f $Matches[1], $Matches[2], $Matches[3]), 'MMM d yyyy', [Globalization.CultureInfo]::InvariantCulture)
        $versions.CaBundle = $date.ToString('yyyy-MM-dd')
    }
    return $versions
}

# 説明に書く PHP の修正の内容（update-xampp-php.ps1 の Fixes）。公式の XAMPP と同じ PHP なら、そのことも書く
function Get-PhpNote([string]$PhpVersion) {
    $series = ($PhpVersion -split '\.')[0..1] -join '.'
    $fixes = (Get-XamppPins $PSScriptRoot).Php[$series].Fixes
    if ($PhpVersion -eq $XamppBases[$Base].Official.Php) {
        return "XAMPP $Base に含まれる php.net 公式の Windows 版。修正済みの脆弱性: $fixes"
    }
    return "php.net 公式の Windows 版。修正された脆弱性: $fixes"
}

# installer\notice-ja.txt の {名前} を埋めて、Inno Setup が読める UTF-8（BOM 付き）で書き出す
function New-NoticeFile([string]$Template, [string]$Path, [hashtable]$Values) {
    $text = [IO.File]::ReadAllText($Template, [Text.Encoding]::UTF8)
    foreach ($key in $Values.Keys) {
        $text = $text.Replace('{' + $key + '}', [string]$Values[$key])
    }
    if ($text -match '\{[A-Za-z]+\}') {
        throw "説明の $($Matches[0]) を埋められませんでした: $Template"
    }
    [IO.File]::WriteAllText($Path, $text, (New-Object Text.UTF8Encoding($true)))
}

try {
    $stage = Join-Path $WorkDir "stage-$Base\xampp"
    if (-not (Test-Path -LiteralPath (Join-Path $stage 'xampp-control.exe'))) {
        throw "build-package.ps1 -Base $Base を先に実行してください（$stage がありません）。"
    }
    $versions = Get-StageVersion $stage
    Write-Step ('XAMPP {0}: PHP {1}、Apache {2}（OpenSSL {3}）、MariaDB {4}、phpMyAdmin {5}' -f $Base, $versions.Php, $versions.Apache,
        $versions.OpenSsl, $versions.MariaDb, $versions.PhpMyAdmin)
    $mariaDbSeries = ($versions.MariaDb -split '\.')[0..1] -join '.'
    if (-not $MariaDbSupport.ContainsKey($mariaDbSeries)) {
        throw "MariaDB $($versions.MariaDb) のサポート期限が分かりません（build-installer.ps1 の `$MariaDbSupport に追加してください）。"
    }

    Write-Step '部品ごとに分ける'
    $parts = Join-Path $WorkDir "installer-$Base"
    if (Test-Path -LiteralPath $parts) {
        Remove-Item -LiteralPath $parts -Recurse -Force
    }
    $core = Join-Path $parts 'core'
    $options = @('/E', '/COPY:DAT', '/XD') + @($ExcludedDirs | ForEach-Object { Join-Path $stage $_ }) +
        @('/XF') + @($ExcludedFiles | ForEach-Object { Join-Path $stage $_ })
    Invoke-Robocopy $stage $core $options
    $leftover = @(@($ExcludedDirs) + @($ExcludedFiles) | Where-Object { Test-Path -LiteralPath (Join-Path $core $_) })
    if ($leftover.Count -gt 0) {
        throw "除外したはずのファイルが残っています: $($leftover -join ', ')"
    }
    Invoke-Robocopy (Join-Path $stage 'mysql') (Join-Path $parts 'mariadb\mysql') @('/E', '/COPY:DAT')
    foreach ($name in 'mysql_start.bat', 'mysql_stop.bat') {
        Copy-Item -LiteralPath (Join-Path $stage $name) -Destination (Join-Path $parts 'mariadb') -Force
    }
    Invoke-Robocopy (Join-Path $stage 'phpMyAdmin') (Join-Path $parts 'phpmyadmin\phpMyAdmin') @('/E', '/COPY:DAT')

    Write-Step '新しく入れる場合の設定の強化'
    Set-InstallerHardening $parts
    Enable-InstallerExtension $parts

    Write-Step '既存の XAMPP の更新に使うもの'
    $phpSeries = New-UpdateKit $parts $versions

    foreach ($part in 'core', 'mariadb', 'phpmyadmin', 'update') {
        $files = @(Get-ChildItem -LiteralPath (Join-Path $parts $part) -File -Recurse)
        Write-Info ('{0,-11} {1,6} ファイル、{2,6:N0} MB' -f $part, $files.Count, (($files | Measure-Object Length -Sum).Sum / 1MB))
    }

    Write-Step 'セットアップの説明（notice-ja.txt）に版を埋める'
    $notice = Join-Path $parts 'notice-ja.txt'
    New-NoticeFile (Join-Path $PSScriptRoot 'installer\notice-ja.txt') $notice @{
        XamppVersion      = $Base
        PhpSeries         = $phpSeries
        ApacheVersion     = $versions.Apache
        OpenSslVersion    = $versions.OpenSsl
        PhpVersion        = $versions.Php
        PhpNote           = Get-PhpNote $versions.Php
        MariaDbVersion    = $versions.MariaDb
        MariaDbSupport    = $MariaDbSupport[$mariaDbSeries]
        PhpMyAdminVersion = $versions.PhpMyAdmin
        ArchiveTarVersion = $versions.ArchiveTar
        CaBundleVersion   = $versions.CaBundle
    }
    Write-Info $notice

    Write-Step 'Inno Setup でコンパイル（数分かかります）'
    $iscc = Find-Iscc
    Write-Info $iscc
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    $name = 'xampp-{0}-php{1}-apache{2}-mariadb{3}-setup' -f $Base, $versions.Php, $versions.Apache, $versions.MariaDb
    $defines = @(
        "/DStageDir=$parts"
        "/DUpdateKitDir=$(Join-Path $parts 'update')"
        "/DPhpSeries=$phpSeries"
        # 別の系列の XAMPP を指定されたときの案内（「PHP 8.6 系の XAMPP は XAMPP 8.6.0 版、…」）
        "/DSeriesGuide=$((@($XamppBases.Keys | ForEach-Object { 'PHP {0} 系の XAMPP は XAMPP {1} 版' -f $XamppBases[$_].PhpSeries, $_ })) -join '、')"
        "/DNoticeFile=$notice"
        "/DAppGuid=$($Installers[$Base].AppGuid)"
        "/DXamppVersion=$Base"
        "/DAppVersion=$Base-php$($versions.Php)-apache$($versions.Apache)-mariadb$($versions.MariaDb)"
        "/DPhpVersion=$($versions.Php)"
        "/DApacheVersion=$($versions.Apache)"
        "/DMariaDbVersion=$($versions.MariaDb)"
        "/DPhpMyAdminVersion=$($versions.PhpMyAdmin)"
        "/DFileVersion=$(Get-Date -Format 'yyyy.M.d').0"
        "/DOutputDir=$OutDir"
        "/DOutputBaseFilename=$name"
    )
    $result = Invoke-Native $iscc ($defines + @('/Q', (Join-Path $PSScriptRoot 'installer\xampp-setup.iss')))
    if ($result.ExitCode -ne 0) {
        throw "コンパイルに失敗しました。`n$($result.Output)"
    }
    $out = Join-Path $OutDir "$name.exe"
    $hash = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$out.sha256" -Value "$hash *$name.exe" -Encoding Ascii

    Write-Host ''
    Write-Host ('完成: {0}（{1:N0} MB）' -f $out, ((Get-Item -LiteralPath $out).Length / 1MB)) -ForegroundColor Green
    Write-Host "SHA-256: $hash"
    exit 0
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
