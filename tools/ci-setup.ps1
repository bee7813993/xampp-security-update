<#
.SYNOPSIS
    GitHub Actions の Windows に、ビルドと試験に使うもの（Visual C++ 再頒布可能パッケージ、Inno Setup）を入れます。

.DESCRIPTION
    -VcRedist: Microsoft の最新の Visual C++ 再頒布可能パッケージ（x64）を入れ、Apache Lounge の Apache に必要な版
               （update-xampp-apache.ps1 の VcRuntime）以上になったことを確かめます（Microsoft の署名を確かめてから実行します）。
    -InnoSetup: 決まった版の Inno Setup（下の $InnoSetup。SHA-256 を照合します）を C:\InnoSetup に入れます。

    この PC の設定を変えるため、GitHub Actions の中でだけ動きます。
#>
[CmdletBinding()]
param(
    [switch]$VcRedist,
    [switch]$InnoSetup
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'release-common.ps1')

# インストーラーを作る Inno Setup（jrsoftware/issrc の GitHub のリリース）
$InnoSetupRelease = @{
    Version = '7.1.1'
    Url     = 'https://github.com/jrsoftware/issrc/releases/download/is-7_1_1/innosetup-7.1.1-x64.exe'
    Sha256  = '8A5A6711C3766A6E5FB74F280BA0E3551E719CE94538D901FDBD1F8F9920B3F0'
    Dir     = 'C:\InnoSetup'
}

function Get-RuntimeVersion([string]$Name) {
    $path = Join-Path (Get-SystemDir) $Name
    if (-not (Test-Path -LiteralPath $path)) {
        return $null
    }
    return ConvertTo-Version (((Get-Item -LiteralPath $path).VersionInfo.FileVersion -split ' ')[0])
}

try {
    if ($env:GITHUB_ACTIONS -ne 'true') {
        throw 'このスクリプトは、GitHub Actions の中でだけ実行します。'
    }
    $temp = $env:RUNNER_TEMP
    if (-not $temp) {
        $temp = [IO.Path]::GetTempPath()
    }
    if ($VcRedist) {
        Write-Step 'Visual C++ 再頒布可能パッケージ（x64）'
        $required = [version](Get-XamppPins $RepoRoot).Apache.VcRuntime
        $before = Get-RuntimeVersion 'vcruntime140.dll'
        Write-Info "入っている版: $before（必要な版: $required 以上）"
        $installer = Join-Path $temp 'vc_redist.x64.exe'
        Invoke-Checked (Join-Path (Get-SystemDir) 'curl.exe') @('-fsSL', '--retry', '3', '-o', $installer, 'https://aka.ms/vc14/vc_redist.x64.exe') | Out-Null
        $signature = Get-AuthenticodeSignature -FilePath $installer
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
            throw "vc_redist.x64.exe の署名を確かめられません（$($signature.Status)、$($signature.SignerCertificate.Subject)）。"
        }
        $process = Start-Process -FilePath $installer -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru
        # 1638 は、同じか新しい版がすでに入っている
        if ($process.ExitCode -notin 0, 1638, 3010) {
            throw "vc_redist.x64.exe の終了コードが $($process.ExitCode) です。"
        }
        foreach ($name in 'vcruntime140.dll', 'msvcp140.dll') {
            $version = Get-RuntimeVersion $name
            if (-not $version -or $version -lt $required) {
                throw "$name の版（$version）が、必要な版（$required）より古いままです。"
            }
            Write-Info "$name $version"
        }
    }
    if ($InnoSetup) {
        Write-Step "Inno Setup $($InnoSetupRelease.Version)"
        $installer = Join-Path $temp (Split-Path -Leaf $InnoSetupRelease.Url)
        Save-VerifiedFile @($InnoSetupRelease.Url) $installer $InnoSetupRelease.Sha256
        $process = Start-Process -FilePath $installer -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', '/ALLUSERS', "/DIR=`"$($InnoSetupRelease.Dir)`"" -Wait -PassThru
        $iscc = Join-Path $InnoSetupRelease.Dir 'ISCC.exe'
        if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $iscc)) {
            throw "Inno Setup を入れられませんでした（終了コード $($process.ExitCode)）。"
        }
        if (-not (Test-Path -LiteralPath (Join-Path $InnoSetupRelease.Dir 'Languages\Japanese.isl'))) {
            throw 'Inno Setup の日本語のメッセージ（Languages\Japanese.isl）がありません。'
        }
        Set-StepOutput 'iscc' $iscc
    }
    exit 0
} catch {
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
