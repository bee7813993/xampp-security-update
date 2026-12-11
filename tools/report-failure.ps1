<#
.SYNOPSIS
    自動リリースが途中で失敗したことを、auto-release ラベルの Issue で知らせます。

.DESCRIPTION
    「[自動リリース] 自動リリースに失敗しました」の Issue が開いていれば、そこに今回の実行の記録へのリンクを足し、
    なければ作ります。次に自動リリースがリリースを公開すると、この Issue は自動で閉じます。
    -Branch を指定すると、作業用のブランチ（auto-release/...）を消します（ピンを書き換えた commit は、次の実行で作り直します）。
#>
[CmdletBinding()]
param(
    [string]$Stage,
    [string]$Tag,
    [string]$Branch
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'release-common.ps1')

try {
    $repository = Get-Repository
    $run = Get-RunUrl
    $what = '自動リリース'
    if ($Tag) {
        $what = "自動リリース（$Tag）"
    }
    $text = "$what が途中で失敗しました（失敗した段階: $Stage）。リリースは公開していません。`n`n[実行の記録]($run)`n`n" +
        '上流やネットワークの一時的な問題なら、次の定期実行で作り直します。同じ失敗が続くときは、実行の記録を確かめてください。'
    Initialize-IssueLabel $repository
    $open = @(Get-AutoIssue $repository 'open' | Where-Object { $_.title -eq $FailureIssueTitle })
    if ($open.Count -gt 0) {
        Add-IssueComment $repository $open[0].number $text
    } else {
        New-AutoIssue $repository $FailureIssueTitle ($text + "`n`n次に自動リリースがリリースを公開すると、この Issue は自動で閉じます。")
    }
    if ($Branch -and $Branch -like 'auto-release/*') {
        $deleted = Invoke-Native 'git' @('-C', $RepoRoot, 'push', 'origin', '--delete', $Branch)
        if ($deleted.ExitCode -ne 0) {
            Write-Note "ブランチ $Branch を消せませんでした: $($deleted.Output.Trim())"
        }
    }
    exit 0
} catch {
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
