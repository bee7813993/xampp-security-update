<#
.SYNOPSIS
    公式の XAMPP（8.6.0、8.5.13、8.2.12）の部品を更新した、XAMPP 一式の zip を作ります（手元で使う用）。

.DESCRIPTION
    1. もとにする XAMPP を用意する
       - 8.2.12: SourceForge の XAMPP 公式プロジェクトから xampp-windows-x64-8.2.12-0-VS16.zip を取得して照合する
       - 8.5.13: 公式はインストーラーしか配布していないため、tests\sandbox-test.ps1 で公式のインストーラーを
         Windows サンドボックスに無人インストールして書き出した zip を、-BaseZip で渡す（README の手順を参照）。
         インストール先に合わせて書き換えられた設定ファイルのパスを、公式の zip と同じ書き方（\xampp、/xampp）に戻し、
         インストーラーが作ったもの（アンインストーラー、install\install.sys など）を除く
    2. 作業フォルダ（work\stage-<版>）に展開し、update-xampp-php.ps1、update-xampp-apache.ps1、update-xampp-mariadb.ps1、
       update-xampp-phpmyadmin.ps1 を -Staging で適用する（MariaDB のデータの移行では、MariaDB を 127.0.0.1 の
       空いているポートで一時的に起動する）。更新の必要がない部品は、そのままにする
    3. dist フォルダに zip と、その SHA-256 を書き出す

    出来上がる zip には XAMPP、MariaDB、phpMyAdmin などの GPL のソフトウェアが含まれます。
    人に配る場合は、対応するソースコードの提供など、各ライセンスの条件を満たす必要があります。
    work\stage-<版> は build-installer.ps1 がインストーラーを作るときにも使います。

.PARAMETER Base
    もとにする XAMPP の版（8.6.0、8.5.13、8.2.12）。

.PARAMETER BaseZip
    もとにする XAMPP の zip。8.5.13 では必須です（公式のインストーラーで入れたものを書き出した zip）。
    8.2.12 で省略すると、公式の zip を downloads フォルダに取得します。

.PARAMETER NoHarden
    php.ini を変更しません（session.upload_progress.enabled は PHP 既定の On のまま）。

.PARAMETER PhpOnly
    PHP だけを更新します（Apache、MariaDB、phpMyAdmin は更新しません）。

.EXAMPLE
    .\build-package.ps1 -Base 8.2.12

.EXAMPLE
    .\build-package.ps1 -Base 8.5.13 -BaseZip .\work\sandbox\official\out\xampp-windows-x64-8.5.13-0-VS17-installed.zip
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('8.2.12', '8.5.13', '8.6.0')]
    [string]$Base,
    [string]$BaseZip,
    [string]$DownloadDir,
    [string]$WorkDir,
    [string]$OutDir,
    [switch]$NoHarden,
    [switch]$PhpOnly
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'xampp-update-common.ps1')

# Windows PowerShell 5.1 を -File で起動すると param の既定値では $PSScriptRoot が空なので、ここで決める
if (-not $DownloadDir) { $DownloadDir = Join-Path $PSScriptRoot 'downloads' }
if (-not $WorkDir) { $WorkDir = Join-Path $PSScriptRoot 'work' }
if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot 'dist' }

# もとにする XAMPP。Expect は、zip の中の部品の版（ほかの版の zip を渡していないかの確認に使う）
$Bases = @{
    '8.2.12' = @{
        Label  = 'xampp-windows-x64-8.2.12-0-VS16'
        File   = 'xampp-windows-x64-8.2.12-0-VS16.zip'
        Urls   = @('https://downloads.sourceforge.net/project/xampp/XAMPP%20Windows/8.2.12/xampp-windows-x64-8.2.12-0-VS16.zip')
        # SourceForge が公開しているのは MD5（1ff00bb5ee8466b4bbb8cb1c4ca51dfa）だけなので、
        # MD5 の一致を確かめたファイルから求めた SHA-256 で照合する
        Sha256 = '5f925bdb474d1daec61461ce76649b2464e446f95342254248369a3043066108'
        Expect = @{ Php = '8.2.12'; Apache = '2.4.58'; MariaDb = '10.4.32' }
    }
    '8.5.13' = @{
        Label  = 'xampp-windows-x64-8.5.13-0-VS17'
        # 公式のインストーラー（xampp-windows-x64-8.5.13-0-VS17-installer.exe）は、SourceForge が公開している
        # MD5（b88f4fd2d775effe560a75957fd41502）と一致したもの（SHA-256 は C23B2963...4CBBA7E640）を使う
        File   = $null
        Expect = @{ Php = '8.5.13'; Apache = '2.4.71'; MariaDb = '10.11.19' }
    }
    '8.6.0'  = @{
        Label  = 'xampp-windows-x64-8.6.0-2-VS18'
        # 公式のインストーラー（xampp-windows-x64-8.6.0-2-VS18-installer.exe。tools\pins.ps1 の $XamppBases の Download）で
        # 入れたものを書き出した zip を使う
        File   = $null
        Expect = @{ Php = '8.6.0'; Apache = '2.4.72'; MariaDb = '10.11.20' }
    }
}
# 公式のインストーラーが作り、公式の zip にはないもの（XAMPP のフォルダからの相対パス）。アンインストーラー、
# インストーラーの設定の記録、インストーラー独自の起動・停止のスクリプト（インストール先が直接書かれている）、
# インストールの途中で Apache を起動したときのログなど
$InstallerArtifacts = @(
    'uninstall.exe', 'uninstall.dat', 'properties.ini', 'xampp-control.ini', 'install\install.sys', 'ctlscript.bat', 'img',
    'apache\scripts', 'mysql\scripts', 'apache\logs\access.log', 'apache\logs\access_log', 'apache\logs\error.log',
    'apache\logs\error_log', 'apache\logs\ssl_request_log', 'apache\logs\httpd.pid'
)

function Get-ComponentVersion([string]$Root) {
    $versions = [ordered]@{
        Php        = (Get-Item -LiteralPath (Join-Path $Root 'php\php8ts.dll')).VersionInfo.ProductVersion.Trim()
        Apache     = ((Get-Item -LiteralPath (Join-Path $Root 'apache\bin\httpd.exe')).VersionInfo.FileVersion -split ' ')[0].Trim()
        MariaDb    = $null
        PhpMyAdmin = $null
    }
    $mysqld = Join-Path $Root 'mysql\bin\mysqld.exe'
    if (Test-Path -LiteralPath $mysqld) {
        $versions.MariaDb = ((((Get-Item -LiteralPath $mysqld).VersionInfo.FileVersion -split ' ')[0].Trim()) -split '\.')[0..2] -join '.'
    }
    $pma = Join-Path $Root 'phpMyAdmin\libraries\classes\Version.php'
    if ((Test-Path -LiteralPath $pma) -and ((Get-Content -LiteralPath $pma -Raw) -match "VERSION\s*=\s*'([\d.]+)'")) {
        $versions.PhpMyAdmin = $Matches[1]
    }
    return $versions
}

# install\xamppbasic.inc と xamppserver.inc（install.php がパスを書き換えるファイルの一覧）を読む。
# Kind は書き方（backslash: \xampp、slash: /xampp、doublebackslash: \\xampp）
function Get-RelocationList([string]$Root) {
    $kinds = @{ 'backslashrootreal' = 'backslash'; 'slashrootreal' = 'slash'; 'doublebackslashrootreal' = 'doublebackslash' }
    foreach ($inc in 'xamppbasic.inc', 'xamppserver.inc') {
        $path = Join-Path $Root "install\$inc"
        if (-not (Test-Path -LiteralPath $path)) {
            continue
        }
        foreach ($line in [IO.File]::ReadAllLines($path)) {
            if ($line -match '^\s*\$(backslashrootreal|slashrootreal|doublebackslashrootreal)\[\]\s*=\s*"\$partwampp\\(.+)";') {
                [pscustomobject]@{ Kind = $kinds[$Matches[1]]; Path = ($Matches[2] -replace '\\\\', '\') }
            }
        }
    }
}

# 公式のインストーラーで入れた XAMPP を、公式の zip と同じ形にする。install.php は、一覧のファイルの \xampp などを
# 行ごとに最初の 1 か所だけインストール先に書き換えているので、インストール先を \xampp などに戻す。
function ConvertTo-PortableTree([string]$Root) {
    $installSys = Join-Path $Root 'install\install.sys'
    if (-not (Test-Path -LiteralPath $installSys)) {
        throw 'install\install.sys がありません。公式のインストーラーで入れた XAMPP を書き出した zip を指定してください。'
    }
    $first = @([IO.File]::ReadAllLines($installSys))[0]
    if ($first -notmatch '^DIR = ([A-Za-z]:\\.+?)\s*$') {
        throw "install\install.sys のインストール先を読めません: $first"
    }
    $dir = $Matches[1].TrimEnd('\')
    if ((Split-Path -Leaf $dir) -ne 'xampp') {
        throw "インストール先が \xampp で終わっていません（$dir）。公式のインストーラーで C:\xampp に入れたものを使ってください。"
    }
    $drive = $dir.Substring(0, $dir.Length - '\xampp'.Length)
    Write-Info "インストール先: $dir"
    $forms = @{
        backslash       = @{ From = $drive + '\xampp'; To = '\xampp' }
        slash           = @{ From = ($drive -replace '\\', '/') + '/xampp'; To = '/xampp' }
        doublebackslash = @{ From = ($drive -replace '\\', '\\') + '\\xampp'; To = '\\xampp' }
    }
    $latin1 = [Text.Encoding]::GetEncoding(28591)
    $changed = 0
    foreach ($entry in @(Get-RelocationList $Root)) {
        $file = Join-Path $Root $entry.Path
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            continue
        }
        $form = $forms[$entry.Kind]
        $text = [IO.File]::ReadAllText($file, $latin1)
        $new = [regex]::Replace($text, [regex]::Escape($form.From), $form.To.Replace('$', '$$'), 'IgnoreCase')
        if ($new -ne $text) {
            [IO.File]::WriteAllText($file, $new, $latin1)
            $changed++
        }
    }
    Write-Info "パスを戻したファイル: $changed 個"

    # apache_stop.bat は、インストーラーがインストール先の killprocess.bat を書き込んでいる（公式の zip では
    # 置き換える前の @@BITROCK_INSTALLDIR@@ のままで動かない）ので、同じフォルダの killprocess.bat を呼ぶようにする
    $stopBat = Join-Path $Root 'apache_stop.bat'
    if (Test-Path -LiteralPath $stopBat) {
        $text = [IO.File]::ReadAllText($stopBat, $latin1)
        $new = [regex]::Replace($text, [regex]::Escape($dir + '\killprocess.bat'), '%~dp0killprocess.bat', 'IgnoreCase')
        if ($new -ne $text) {
            [IO.File]::WriteAllText($stopBat, $new, $latin1)
            Write-Info 'apache_stop.bat: killprocess.bat を同じフォルダから呼ぶようにしました'
        }
    }

    foreach ($item in $InstallerArtifacts) {
        $path = Join-Path $Root $item
        if (Test-Path -LiteralPath $path) {
            Remove-Item -LiteralPath $path -Recurse -Force
            Write-Info "除いたもの: $item"
        }
    }
}

$tar = Join-Path (Get-SystemDir) 'tar.exe'
$info = $Bases[$Base]

try {
    Write-Step "XAMPP $Base を用意"
    New-Item -ItemType Directory -Force -Path $DownloadDir, $WorkDir, $OutDir | Out-Null
    if ($BaseZip) {
        $zip = (Resolve-Path -LiteralPath $BaseZip).Path
        if ($info.File -and (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $info.Sha256) {
            throw "SHA-256 が公開値と一致しません: $zip"
        }
    } elseif ($info.File) {
        $zip = Join-Path $DownloadDir $info.File
        Save-VerifiedFile $info.Urls $zip $info.Sha256
        Write-Info "SHA-256 一致: $zip"
    } else {
        throw "XAMPP $Base は公式の zip がないため、-BaseZip で、公式のインストーラーで入れたものを書き出した zip を指定してください（README の手順を参照）。"
    }

    Write-Step '作業フォルダに展開'
    $stage = Join-Path $WorkDir "stage-$Base"
    if (Test-Path -LiteralPath $stage) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    $result = Invoke-Native $tar @('-xf', $zip, '-C', $stage)
    if ($result.ExitCode -ne 0) {
        throw "展開に失敗しました: $($result.Output)"
    }
    $root = Join-Path $stage 'xampp'
    $before = Get-ComponentVersion $root
    foreach ($key in $info.Expect.Keys) {
        if ($before[$key] -ne $info.Expect[$key]) {
            throw "zip の中身が XAMPP $Base と違います（$key $($before[$key])、XAMPP $Base は $($info.Expect[$key])）。"
        }
    }
    Write-Info ('PHP {0}、Apache {1}、MariaDB {2}、phpMyAdmin {3}' -f $before.Php, $before.Apache, $before.MariaDb, $before.PhpMyAdmin)

    if (-not $info.File) {
        Write-Step 'インストール先に合わせたパスを、公式の zip と同じ書き方に戻す'
        ConvertTo-PortableTree $root
    }

    $options = @{ XamppDir = $root; DownloadDir = $DownloadDir; Staging = $true; Yes = $true }
    $phpOptions = $options.Clone()
    if ($NoHarden) {
        $phpOptions.NoHarden = $true
    }
    $parts = @(@{ Name = 'php'; Label = 'PHP'; Options = $phpOptions })
    if (-not $PhpOnly) {
        # MariaDB の移行では、組み立て中のフォルダで MariaDB を 127.0.0.1 の空いているポートに一時的に起動する
        $parts += @(
            @{ Name = 'apache'; Label = 'Apache'; Options = $options }
            @{ Name = 'mariadb'; Label = 'MariaDB'; Options = $options }
            @{ Name = 'phpmyadmin'; Label = 'phpMyAdmin'; Options = $options }
        )
    }
    foreach ($part in $parts) {
        $partOptions = $part.Options
        & (Join-Path $PSScriptRoot "update-xampp-$($part.Name).ps1") @partOptions | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "$($part.Label) の更新に失敗しました。"
        }
    }
    $after = Get-ComponentVersion $root
    $name = '{0}-php{1}' -f $info.Label, $after.Php
    if (-not $PhpOnly) {
        $name += '-apache{0}-mariadb{1}-pma{2}' -f $after.Apache, $after.MariaDb, $after.PhpMyAdmin
    }

    Write-Step 'zip を作成'
    $out = Join-Path $OutDir "$name.zip"
    if (Test-Path -LiteralPath $out) {
        Remove-Item -LiteralPath $out -Force
    }
    $result = Invoke-Native $tar @('-a', '-cf', $out, '-C', $stage, 'xampp')
    if ($result.ExitCode -ne 0) {
        throw "zip の作成に失敗しました: $($result.Output)"
    }
    $hash = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$out.sha256" -Value "$hash *$name.zip" -Encoding Ascii

    Write-Host ''
    foreach ($key in $after.Keys) {
        Write-Host ('{0,-10} {1} -> {2}' -f $key, $before[$key], $after[$key])
    }
    Write-Host "完成: $out" -ForegroundColor Green
    Write-Host "SHA-256: $hash"
    Write-Host 'GPL のソフトウェアを含むため、人に配る場合は README の「ライセンス」を確認してください。'
    exit 0
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
