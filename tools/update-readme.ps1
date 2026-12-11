<#
.SYNOPSIS
    README.md の版を、更新スクリプトのピン（入れ替え先の版）に合わせて書き直します。

.DESCRIPTION
    README の次の箇所を書き直します。ほかの文はそのままです。
      - <!--v:キー-->値<!--/v--> で囲んだ値（キーの例: Php:8.5、Apache:File、MariaDb:11.4:Source、Setup:8.5.13）
      - <!-- auto:components <版> --> と <!-- /auto:components --> の間の「入れ替える部品」の表の「更新後」の列
        （版が変わった行は、「主な理由」に上流の修正内容へのリンクを付ける）

.PARAMETER Check
    書き直さずに、README がピンと合っているかだけを確かめます（合っていなければ終了コード 1）。

.EXAMPLE
    .\tools\update-readme.ps1 -Check
#>
[CmdletBinding()]
param(
    [switch]$Check
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'release-common.ps1')

try {
    $pins = Get-XamppPins $RepoRoot
    $path = Join-Path $RepoRoot 'README.md'
    $text = [IO.File]::ReadAllText($path)
    $new = Update-ReadmeText $text $pins
    if ($new -eq $text) {
        Write-Host 'README の版は、更新スクリプトのピンと合っています。' -ForegroundColor Green
        exit 0
    }
    if ($Check) {
        Write-Host 'README の版が、更新スクリプトのピンと合っていません。.\tools\update-readme.ps1 で書き直してください。' -ForegroundColor Red
        exit 1
    }
    Write-Utf8File $path $new -Bom:(Test-FileBom $path)
    Write-Host 'README の版を書き直しました。' -ForegroundColor Green
    exit 0
} catch {
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
