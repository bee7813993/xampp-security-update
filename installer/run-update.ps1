<#
.SYNOPSIS
    インストーラー（installer\xampp-setup.iss）が、既存の XAMPP を更新するときに実行するスクリプトです。

.DESCRIPTION
    同じフォルダの update-xampp.ps1 を、確認の問い合わせなし（-Yes）で実行し、画面に出したものを
    -LogFile にも残します。更新に使う公式の配布物（Apache Lounge の zip など）は -FilesDir に置かれています。
    終了コードは update-xampp.ps1 のもの（0 は成功）を返します。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$XamppDir,
    [Parameter(Mandatory = $true)][string]$FilesDir,
    [Parameter(Mandatory = $true)][string]$LogFile
)

$ErrorActionPreference = 'Continue'
try {
    $Host.UI.RawUI.WindowTitle = 'XAMPP を更新しています'
} catch { }
Write-Host 'XAMPP を更新しています。終わるまで、この画面を閉じないでください。'
Write-Host ''

# update-xampp.ps1 は部品ごとのスクリプトを別のプロセスで実行するので、その出力もまとめて受け取る
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'update-xampp.ps1') `
    -XamppDir $XamppDir -DownloadDir $FilesDir -Yes 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $LogFile
$code = $LASTEXITCODE
# Windows PowerShell 5.1 の Tee-Object は UTF-16 で書くので、同じ文字コードで書き足す
Add-Content -LiteralPath $LogFile -Value ('終了コード: {0}' -f $code) -Encoding Unicode
exit $code
