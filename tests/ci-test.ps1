<#
.SYNOPSIS
    GitHub Actions の使い捨ての Windows で、インストーラーと更新スクリプトの確認を 1 つ行います（自動リリース用）。

.DESCRIPTION
    tests\sandbox-inside.ps1 の手順を組み合わせた確認（-Scenario）を、この Windows の C:\xampp で行います。
    結果は -OutDir に書き出し（summary.json と各手順のログ）、問題があれば終了コード 1 で終わります。
    C:\xampp に XAMPP を入れるため、GitHub Actions の中でだけ動きます。

    確認（-Scenario。<版> は tools\pins.ps1 の $XamppBases の版）:
      export-<版>      公式の XAMPP のインストーラー（8.6.0、8.5.13）で C:\xampp に入れ、zip に書き出す（ビルドに使う。確認ではない）
      new-<版>         その版のインストーラーで新しく入れる（tests\installer-test.ps1）
      official-<版>    公式の XAMPP を、その版のインストーラーで更新する
      rebuilt-8.5.13   Apache Friends が作り直した公式の XAMPP 8.5.13（tools\pins.ps1 の Rebuild。Apache と MariaDB は入れ替え先と
                       同じ版）を、8.5.13 版のインストーラーで更新する（すでに新しい部品はそのままにすることを確かめる）
      official-8.2.12  公式の XAMPP 8.2.12 の zip を展開し、別の系列のインストーラーが断ることと、8.2.12 版で更新できることを確かめる
      scripts-<版>     公式の XAMPP を、更新スクリプト（update-xampp.bat と同じ処理）で更新する
      previous-<版>    前のリリースのその版のインストーラーで入れた XAMPP を、新しいインストーラーで更新する
                       （前のリリースにその版のインストーラーがなければ、省略したことを summary.json に書いて終わる）

    更新の確認（official、scripts、previous）では、tests\smoke-test.ps1 -ApplyUpdate が、更新の前に元の MariaDB に
    データを書き込んで強制終了させ、更新後に移行されたことと、-Restore で更新前と同じに戻ることも確かめます。

.PARAMETER DistDir
    新しいインストーラーのあるフォルダ（既定は dist）。

.PARAMETER PreviousDir
    前のリリースのインストーラーのあるフォルダ（previous-* で使う。既定は work\previous）。

.EXAMPLE
    .\tests\ci-test.ps1 -Scenario official-8.5.13
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('export-8.6.0', 'export-8.5.13', 'new-8.6.0', 'new-8.5.13', 'new-8.2.12', 'official-8.6.0', 'official-8.5.13', 'rebuilt-8.5.13', 'official-8.2.12',
        'scripts-8.6.0', 'scripts-8.5.13', 'scripts-8.2.12', 'previous-8.6.0', 'previous-8.5.13', 'previous-8.2.12')]
    [string]$Scenario,
    [string]$DistDir,
    [string]$PreviousDir,
    [string]$OutDir
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $repoRoot 'xampp-update-common.ps1')
. (Join-Path $repoRoot 'tools\pins.ps1')
if (-not $DistDir) { $DistDir = Join-Path $repoRoot 'dist' }
if (-not $PreviousDir) { $PreviousDir = Join-Path $repoRoot 'work\previous' }
if (-not $OutDir) { $OutDir = Join-Path $repoRoot "work\ci\$Scenario" }
$downloads = Join-Path $repoRoot 'downloads'

# 確かめること（Order はリリースノートに書く順）
$Scenarios = [ordered]@{
    'export-8.6.0'    = @{ Order = 0; Description = '公式の XAMPP 8.6.0 を入れて書き出す' }
    'export-8.5.13'   = @{ Order = 0; Description = '公式の XAMPP 8.5.13 を入れて書き出す' }
    'new-8.6.0'       = @{ Order = 1; Description = '8.6.0 版のインストーラーで新しく入れる' }
    'new-8.5.13'      = @{ Order = 2; Description = '8.5.13 版のインストーラーで新しく入れる' }
    'new-8.2.12'      = @{ Order = 3; Description = '8.2.12 版のインストーラーで新しく入れる' }
    'official-8.6.0'  = @{ Order = 4; Description = '公式の XAMPP 8.6.0 を、8.6.0 版のインストーラーで更新する（サイレント）' }
    'official-8.5.13' = @{ Order = 5; Description = '公式の XAMPP 8.5.13 を、8.5.13 版のインストーラーで更新する（サイレント）' }
    'rebuilt-8.5.13'  = @{ Order = 6; Description = 'Apache Friends が作り直した公式の XAMPP 8.5.13 を、8.5.13 版のインストーラーで更新する（サイレント。すでに新しい部品はそのままにする）' }
    'official-8.2.12' = @{ Order = 7; Description = '公式の XAMPP 8.2.12 の zip を展開した XAMPP を、8.2.12 版のインストーラーで更新する（別の系列のインストーラーは更新を断り、何も変えない）' }
    'scripts-8.6.0'   = @{ Order = 8; Description = '公式の XAMPP 8.6.0 を、更新スクリプトで更新する' }
    'scripts-8.5.13'  = @{ Order = 9; Description = '公式の XAMPP 8.5.13 を、更新スクリプトで更新する' }
    'scripts-8.2.12'  = @{ Order = 10; Description = '公式の XAMPP 8.2.12 の zip を展開した XAMPP を、更新スクリプトで更新する' }
    'previous-8.6.0'  = @{ Order = 11; Description = '前のリリースの 8.6.0 版のインストーラーで入れた XAMPP を、8.6.0 版のインストーラーで更新する' }
    'previous-8.5.13' = @{ Order = 12; Description = '前のリリースの 8.5.13 版のインストーラーで入れた XAMPP を、8.5.13 版のインストーラーで更新する' }
    'previous-8.2.12' = @{ Order = 13; Description = '前のリリースの 8.2.12 版のインストーラーで入れた XAMPP を、8.2.12 版のインストーラーで更新する' }
}

# 確認を省略したことを summary.json に書く（前のリリースにその版のインストーラーがないときなど）
function Write-SkippedSummary([string]$Reason) {
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    $summary = [ordered]@{
        Scenario    = $Scenario
        Order       = $Scenarios[$Scenario].Order
        Description = $Scenarios[$Scenario].Description
        Ok          = $true
        Skipped     = $true
        Reason      = $Reason
        Steps       = @()
    }
    [IO.File]::WriteAllText((Join-Path $OutDir 'summary.json'), (ConvertTo-Json -InputObject $summary -Depth 5), (New-Object Text.UTF8Encoding($false)))
    Write-Host "$($Scenario): 省略しました（$Reason）" -ForegroundColor Yellow
}

function Find-Setup([string]$Dir, [string]$Base) {
    $found = @(Get-ChildItem -LiteralPath $Dir -Filter "xampp-$Base-*-setup.exe" -File -ErrorAction SilentlyContinue)
    if ($found.Count -ne 1) {
        throw "$Dir に XAMPP $Base 版のインストーラーが $($found.Count) 個あります（1 個のはず）。"
    }
    return $found[0].FullName
}

# 公式の XAMPP の配布物（-Rebuild を付けると、Apache Friends の作り直し版）
function Get-OfficialFile([string]$Base, [switch]$Rebuild) {
    $info = $XamppBases[$Base].Download
    if ($Rebuild) {
        if (-not $XamppBases[$Base].ContainsKey('Rebuild')) {
            throw "XAMPP $Base の作り直し版（tools\pins.ps1 の Rebuild）がありません。"
        }
        $info = $XamppBases[$Base].Rebuild
    }
    $folder = $downloads
    if ($info.File -like '*.exe') {
        $folder = Join-Path $downloads 'official'
    }
    $path = Join-Path $folder $info.File
    Save-VerifiedFile $info.Urls $path $info.Sha256
    return $path
}

try {
    if ($env:GITHUB_ACTIONS -ne 'true') {
        throw 'このスクリプトは C:\xampp に XAMPP を入れるため、GitHub Actions の中でだけ実行します（手元では tests\sandbox-test.ps1 を使ってください）。'
    }
    $base = $Scenario -replace '^[a-z]+-', ''
    $other = @($XamppBases.Keys | Where-Object { $_ -ne $base })[0]
    # tests\sandbox-inside.ps1 は、使わない項目も $null として読む（tests\sandbox-test.ps1 の config.json と同じ項目にする）
    $config = [ordered]@{
        Steps             = @()
        OfficialInstaller = $null
        VcRedist          = $null
        Setup             = $null
        OldPhpZip         = $null
        BaseSetup         = $null
        OfficialZip       = $null
        OtherSetup        = $null
        UpdateSetup       = $null
        ExportName        = 'xampp-installed.zip'
        ObserveArgs       = @{}
        UpdateArgs        = @{}
        InstallerTestArgs = @{}
        KeepOpen          = $true
    }
    switch -Regex ($Scenario) {
        '^export-' {
            $config.Steps = @('Official', 'Export')
            $config.OfficialInstaller = Get-OfficialFile $base
            $config.ExportName = "xampp-windows-x64-$base-installed.zip"
        }
        '^rebuilt-' {
            # Apache Friends の作り直し版。すでに新しい部品（Apache、MariaDB など）はそのままにして、入れ替えの要るものだけを入れ替える
            $config.Steps = @('Official', 'Update')
            $config.OfficialInstaller = Get-OfficialFile $base -Rebuild
            $config.UpdateSetup = Find-Setup $DistDir $base
            $config.UpdateArgs = @{ Base = $base; ExpectUninstall = 'Absent' }
        }
        '^new-' {
            $config.Steps = @('InstallerTest')
            $config.Setup = Find-Setup $DistDir $base
            $config.InstallerTestArgs = @{ Base = $base }
        }
        '^(official|scripts)-' {
            # 公式の配布物がインストーラーなら入れ、zip なら展開する
            if ($XamppBases[$base].Download.File -like '*.exe') {
                $config.Steps = @('Official')
                $config.OfficialInstaller = Get-OfficialFile $base
            } else {
                $config.Steps = @('OfficialZip')
                $config.OfficialZip = Get-OfficialFile $base
            }
            if ($Scenario -like 'official-*') {
                if ($base -eq '8.2.12') {
                    $config.Steps += 'RefuseSetup'
                    $config.OtherSetup = Find-Setup $DistDir $other
                }
                $config.UpdateSetup = Find-Setup $DistDir $base
                $config.UpdateArgs = @{ Base = $base; ExpectUninstall = 'Absent' }
            } else {
                $config.UpdateArgs = @{ Base = $base }
            }
            $config.Steps += 'Update'
        }
        '^previous-' {
            if (@(Get-ChildItem -LiteralPath $PreviousDir -Filter "xampp-$base-*-setup.exe" -File -ErrorAction SilentlyContinue).Count -eq 0) {
                Write-SkippedSummary "前のリリースに XAMPP $base 版のインストーラーがないため"
                exit 0
            }
            $config.Steps = @('BaseSetup', 'Update')
            $config.BaseSetup = Find-Setup $PreviousDir $base
            $config.UpdateSetup = Find-Setup $DistDir $base
            $config.UpdateArgs = @{ Base = $base; ExpectUninstall = 'Present' }
        }
    }

    if (Test-Path -LiteralPath $OutDir) {
        Remove-Item -LiteralPath $OutDir -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    [IO.File]::WriteAllText((Join-Path $OutDir 'config.json'), ($config | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
    Write-Step "$Scenario（$($Scenarios[$Scenario].Description)）: $($config.Steps -join ', ')"

    $inside = Join-Path $repoRoot 'tests\sandbox-inside.ps1'
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $inside -Out $OutDir -Source $repoRoot 2>&1 | ForEach-Object { Write-Host "    $_" }
    } finally {
        $ErrorActionPreference = $saved
    }
    $progress = Join-Path $OutDir 'progress.log'
    if (Test-Path -LiteralPath $progress) {
        Get-Content -LiteralPath $progress -Encoding UTF8 | ForEach-Object { Write-Host "    $_" }
    }
    $resultFile = Join-Path $OutDir 'result.json'
    if (-not (Test-Path -LiteralPath $resultFile)) {
        throw '結果（result.json）がありません。'
    }
    $steps = @(([IO.File]::ReadAllText($resultFile) | ConvertFrom-Json).Results)
    $ok = ($steps.Count -gt 0) -and (@($steps | Where-Object { -not $_.Ok }).Count -eq 0) -and
        (@($config.Steps | Where-Object { @($steps | ForEach-Object Step) -notcontains $_ }).Count -eq 0)
    $summary = [ordered]@{
        Scenario    = $Scenario
        Order       = $Scenarios[$Scenario].Order
        Description = $Scenarios[$Scenario].Description
        Ok          = $ok
        Steps       = @($steps | ForEach-Object { [ordered]@{ Step = $_.Step; Ok = [bool]$_.Ok; Detail = [string]$_.Detail } })
    }
    [IO.File]::WriteAllText((Join-Path $OutDir 'summary.json'), (ConvertTo-Json -InputObject $summary -Depth 5), (New-Object Text.UTF8Encoding($false)))
    foreach ($step in $steps) {
        $mark = 'NG'
        $color = 'Red'
        if ($step.Ok) {
            $mark = 'OK'
            $color = 'Green'
        }
        Write-Host ('[{0}] {1}: {2}' -f $mark, $step.Step, $step.Detail) -ForegroundColor $color
    }
    if ($env:GITHUB_STEP_SUMMARY) {
        $lines = @("### $Scenario", '', $Scenarios[$Scenario].Description, '', '| 手順 | 結果 | 内容 |', '| --- | --- | --- |')
        foreach ($step in $steps) {
            $lines += '| {0} | {1} | {2} |' -f $step.Step, $(if ($step.Ok) { 'OK' } else { 'NG' }), ([string]$step.Detail -replace '\|', '\|')
        }
        [IO.File]::AppendAllText($env:GITHUB_STEP_SUMMARY, ($lines -join "`n") + "`n", (New-Object Text.UTF8Encoding($false)))
    }
    if (-not $ok) {
        throw "$Scenario で問題が見つかりました。"
    }
    Write-Host "$($Scenario): すべて問題なし" -ForegroundColor Green
    exit 0
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
