<#
.SYNOPSIS
    自動リリースのビルド: XAMPP 一式とインストーラー（もとにする版ごと）、更新スクリプトの zip、ソースコードを作り、-OutDir にまとめます。

.DESCRIPTION
    1. 更新スクリプトが使う公式の配布物（ピンのファイル）と、もとにする公式の XAMPP を downloads に用意する（SHA-256 を照合）
    2. 公式がインストーラーだけを配布している版（8.6.0、8.5.13）は、別の Windows で入れて書き出した zip（tests\ci-test.ps1
       -Scenario export-<版>。ワークフローの export の段階）を -ExportDir から使う
    3. build-package.ps1 と build-installer.ps1 で、もとにする版ごとに一式とインストーラーを作る
    4. 更新スクリプトの zip、MariaDB と phpMyAdmin のソースコード、SHA256SUMS.txt、build-info.json（公開の段階が読む）を書き出す
    5. Apache のミラーのリリースがまだなければ、Apache Lounge の zip とチェックサムを mirror フォルダに写す

    C:\xampp に XAMPP を入れるため、GitHub Actions の中でだけ動きます。

.PARAMETER Tag
    作るリリースのタグ（ファイル名に使う）。

.PARAMETER Iscc
    Inno Setup の ISCC.exe（tools\ci-setup.ps1 -InnoSetup が入れたもの）。

.PARAMETER ExportDir
    公式の XAMPP を入れて書き出した zip（xampp-windows-x64-<版>-installed.zip）のあるフォルダ。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Tag,
    [Parameter(Mandatory = $true)]
    [string]$Iscc,
    [Parameter(Mandatory = $true)]
    [string]$ExportDir,
    [string]$OutDir
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'release-common.ps1')
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot 'work\release' }
$downloads = Join-Path $RepoRoot 'downloads'

function Invoke-RepoScript([string]$Script, [string[]]$Arguments) {
    Write-Step "$Script $($Arguments -join ' ')"
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $RepoRoot $Script) @Arguments 2>&1 | ForEach-Object { Write-Host "    $_" }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $saved
    }
    if ($code -ne 0) {
        throw "$Script が失敗しました（終了コード $code）。"
    }
}

# MariaDB の版 $Version のソースコードの tar.gz（MariaDB の REST API が公開している SHA-256 と照合する）
function Save-MariaDbSource([string]$Version, [string]$Destination) {
    $detail = Invoke-HttpJson "https://downloads.mariadb.org/rest-api/mariadb/$Version/"
    $name = "mariadb-$Version.tar.gz"
    $file = @($detail.release_data.PSObject.Properties[$Version].Value.files | Where-Object { $_.file_name -eq $name })
    if ($file.Count -ne 1) {
        throw "MariaDB の REST API に $name がありません。"
    }
    $sha = [string]$file[0].checksum.sha256sum
    Assert-Sha256Text $sha $name
    Save-VerifiedFile @("https://archive.mariadb.org/mariadb-$Version/source/$name", "https://downloads.mariadb.org/rest-api/mariadb/$Version/$name") (Join-Path $Destination $name) $sha
    return $name
}

function New-ScriptsZip([string]$Path) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path -LiteralPath $Path) {
        Remove-Item -LiteralPath $Path -Force
    }
    $zip = [IO.Compression.ZipFile]::Open($Path, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($name in Get-ScriptsZipEntry) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $RepoRoot $name), $name, [IO.Compression.CompressionLevel]::Optimal)
        }
    } finally {
        $zip.Dispose()
    }
}

try {
    if ($env:GITHUB_ACTIONS -ne 'true') {
        throw 'このスクリプトは C:\xampp に XAMPP を入れるため、GitHub Actions の中でだけ実行します。'
    }
    $pins = Get-XamppPins $RepoRoot
    if (Test-Path -LiteralPath $OutDir) {
        Remove-Item -LiteralPath $OutDir -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $OutDir, $downloads | Out-Null

    Write-Step '公式の配布物を用意する'
    $pinned = @($pins.Php.Values) + @($pins.Apache) + @($pins.MariaDb.Values) + @($pins.PhpMyAdmin, $pins.ArchiveTar, $pins.CaBundle)
    foreach ($pin in $pinned) {
        Save-VerifiedFile $pin.Urls (Join-Path $downloads $pin.File) $pin.Sha256
        Write-Info $pin.File
    }
    foreach ($base in $XamppBases.Keys) {
        # 作り直し版（Rebuild）は確認だけに使う。ここで取得しておくと、確認の段階はキャッシュから使える
        $downloadsOfBase = @($XamppBases[$base].Download)
        if ($XamppBases[$base].ContainsKey('Rebuild')) {
            $downloadsOfBase += $XamppBases[$base].Rebuild
        }
        foreach ($info in $downloadsOfBase) {
            $folder = $downloads
            if ($info.File -like '*.exe') {
                $folder = Join-Path $downloads 'official'
            }
            Save-VerifiedFile $info.Urls (Join-Path $folder $info.File) $info.Sha256
            Write-Info $info.File
        }
    }

    foreach ($base in $XamppBases.Keys) {
        if ($XamppBases[$base].Download.File -like '*.exe') {
            $baseZip = Join-Path $ExportDir "xampp-windows-x64-$base-installed.zip"
            if (-not (Test-Path -LiteralPath $baseZip)) {
                throw "公式の XAMPP $base を書き出した zip がありません: $baseZip"
            }
            Invoke-RepoScript 'build-package.ps1' @('-Base', $base, '-BaseZip', $baseZip)
        } else {
            Invoke-RepoScript 'build-package.ps1' @('-Base', $base)
        }
        Invoke-RepoScript 'build-installer.ps1' @('-Base', $base, '-Iscc', $Iscc)
    }

    Write-Step 'リリースのファイルをまとめる'
    $files = @()
    foreach ($base in $XamppBases.Keys) {
        $name = Get-SetupFileName $base $pins
        Copy-Item -LiteralPath (Join-Path $RepoRoot "dist\$name") -Destination $OutDir
        $files += [ordered]@{ Kind = 'setup'; Name = $name; Description = "XAMPP $base 版のインストーラー（XAMPP $(Get-SeriesText $base).x の更新にも使う）" }
    }
    $scriptsZip = Get-ScriptsZipName $Tag
    New-ScriptsZip (Join-Path $OutDir $scriptsZip)
    $files += [ordered]@{ Kind = 'scripts'; Name = $scriptsZip; Description = '既存の XAMPP の更新スクリプト' }
    foreach ($series in $pins.MariaDb.Keys) {
        $name = Save-MariaDbSource $pins.MariaDb[$series].Version $OutDir
        $files += [ordered]@{ Kind = 'source'; Name = $name; Description = 'インストーラーに含まれる MariaDB のソースコード（MariaDB 公式の配布物）' }
    }
    $pmaSource = Get-PhpMyAdminFile $pins.PhpMyAdmin.Version "phpMyAdmin-$($pins.PhpMyAdmin.Version)-source.tar.xz"
    Save-VerifiedFile $pmaSource.Urls (Join-Path $OutDir $pmaSource.File) $pmaSource.Sha256
    $files += [ordered]@{ Kind = 'source'; Name = $pmaSource.File; Description = 'インストーラーに含まれる phpMyAdmin のソースコード（phpMyAdmin 公式の配布物）' }

    $sums = @($files | ForEach-Object { '{0}  {1}' -f (Get-FileHash -LiteralPath (Join-Path $OutDir $_.Name) -Algorithm SHA256).Hash.ToLowerInvariant(), $_.Name })
    Write-Utf8File (Join-Path $OutDir 'SHA256SUMS.txt') (($sums -join "`n") + "`n")
    $files += [ordered]@{ Kind = 'sums'; Name = 'SHA256SUMS.txt'; Description = '上のファイルの SHA-256' }

    # Apache のミラー（update-xampp-apache.ps1 が Apache Lounge から取得できないときに使う）がまだなければ、公開の段階で作る
    $mirrorTag = Get-ApacheMirrorTag $pins
    $mirror = Invoke-Native 'gh' @('release', 'view', $mirrorTag, '--repo', (Get-Repository), '--json', 'tagName')
    $needMirror = $mirror.ExitCode -ne 0
    if ($needMirror) {
        $mirrorDir = Join-Path $OutDir 'mirror'
        New-Item -ItemType Directory -Force -Path $mirrorDir | Out-Null
        Copy-Item -LiteralPath (Join-Path $downloads $pins.Apache.File) -Destination $mirrorDir
        $checksum = Join-Path $mirrorDir "$($pins.Apache.File).txt"
        Invoke-Checked (Join-Path (Get-SystemDir) 'curl.exe') @('-fsSL', '--retry', '2', '-A', $UserAgent, '-o', $checksum, "$($pins.Apache.Urls[0]).txt") | Out-Null
        if (-not ([IO.File]::ReadAllText($checksum)).Contains($pins.Apache.Sha256)) {
            throw "$($pins.Apache.File).txt に、ピンの SHA-256 がありません。"
        }
        Write-Info "Apache のミラー（$mirrorTag）を、公開の段階で作ります。"
    }

    $info = [ordered]@{
        Tag        = $Tag
        Commit     = (Invoke-Git @('rev-parse', 'HEAD')).Trim()
        Files      = $files
        MirrorTag  = $mirrorTag
        NeedMirror = $needMirror
        RunnerOs   = ('{0}（{1}）' -f (Get-CimInstance Win32_OperatingSystem).Caption, [Environment]::OSVersion.Version)
    }
    Write-Utf8File (Join-Path $OutDir 'build-info.json') (ConvertTo-Json -InputObject $info -Depth 5)

    $summary = @('### ビルド', '', '| ファイル | 大きさ |', '| --- | --- |')
    foreach ($file in $files) {
        $summary += '| `{0}` | {1:N1} MB |' -f $file.Name, ((Get-Item -LiteralPath (Join-Path $OutDir $file.Name)).Length / 1MB)
    }
    Add-StepSummary ($summary -join "`n")
    foreach ($line in $sums) {
        Write-Info $line
    }
    Write-Host "完成: $OutDir" -ForegroundColor Green
    exit 0
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
