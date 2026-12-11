<#
.SYNOPSIS
    Windows サンドボックスの中で、XAMPP のインストールや更新スクリプトを試します（この PC の XAMPP には触れません）。

.DESCRIPTION
    Windows サンドボックス（閉じると中身が消える使い捨ての Windows）を起動し、その中で tests\sandbox-inside.ps1 に
    -Steps の手順を書いた順に実行させます。結果は結果のフォルダ（既定は work\sandbox\<日時>\out）に書き出され、
    サンドボックスは終わると自動で閉じます。Windows の機能「Windows サンドボックス」を有効にしておく必要があります。

    サンドボックスに渡すもの（どれも読み取り専用）:
      - このリポジトリの更新スクリプトとテストの写し（このスクリプトを実行した時点のもの）
      - downloads フォルダのうち、更新スクリプトが使う配布物（Apache の zip など）
      - -OfficialInstaller、-VcRedist、-Setup で指定したファイル

    サンドボックスはネットワークにつなぎません。更新に使う配布物は、先に downloads フォルダに用意しておいてください。

    手順（-Steps）:
      VcCheck        Visual C++ ランタイムがない状態で -Setup のインストーラーを実行し、インストールを断ることを確かめる
      VcRedist       Visual C++ 再頒布可能パッケージ（x64、-VcRedist）を入れる
      Official       公式の XAMPP のインストーラー（-OfficialInstaller）で、C:\xampp に無人インストールする
      Export         C:\xampp を zip（-ExportName）にして結果のフォルダに書き出す（build-package.ps1 -BaseZip で使える）
      Observe        C:\xampp の部品の版や、Apache から読み込む DLL などを調べ（observe.txt）、
                     tests\smoke-test.ps1 -XamppDir で動作を確かめる（-ObserveArgs を smoke-test.ps1 に渡す）
      OldPhp         C:\xampp\php に -OldPhpZip（php.net の古い版の zip）を上書きして、古い XAMPP の状態にする
                     （XAMPP の PHP は php.net の版そのものなので、PHP を入れ替える手順を確かめるのに使う）
      BaseSetup      -BaseSetup のインストーラー（このリポジトリの以前のリリースのものなど）で、C:\xampp に
                     サイレントでインストールする（そのあとの Update で、以前のリリースからの更新を確かめる）
      OfficialZip    公式の XAMPP の zip（-OfficialZip）を C:\xampp に展開し、install\install.php でパスを合わせる
      RefuseSetup    -OtherSetup のインストーラー（別の系列のもの）を C:\xampp に向けて実行し、更新を断って、
                     何も変えないことを確かめる
      Update         tests\smoke-test.ps1 -XamppDir -ApplyUpdate で、更新スクリプトの適用と元に戻す手順を確かめる
                     （-UpdateArgs を smoke-test.ps1 に渡す）。-UpdateSetup を指定すると、更新スクリプトの代わりに、
                     そのインストーラーで C:\xampp をサイレントで更新する（smoke-test.ps1 -UpdateSetup。
                     -UpdateArgs に ExpectUninstall = 'Present' / 'Absent' も指定できる）
      GuiUpdate      -UpdateSetup のインストーラーを、画面で操作したときと同じように（UI Automation でボタンを押して）
                     実行し、C:\xampp を更新する。更新の確認、準備完了、更新中の画面、完了ページを確かめ、
                     画面を結果のフォルダの gui-*.png に残す（そのあとの Observe で、更新した XAMPP の動作を確かめられる）
      InstallerTest  tests\installer-test.ps1 で -Setup のインストーラーを確かめる（-InstallerTestArgs を渡す）

.EXAMPLE
    # 公式の XAMPP を入れて中身を zip に書き出し、そのままの状態を調べる
    .\tests\sandbox-test.ps1 -Steps VcRedist, Official, Export, Observe `
        -OfficialInstaller .\downloads\official\xampp-windows-x64-8.5.13-0-VS17-installer.exe `
        -VcRedist .\downloads\vcredist\vc_redist.x64.exe -ExportName xampp-8.5.13-installed.zip

.EXAMPLE
    # Visual C++ ランタイムの確認と、インストーラーの確認
    .\tests\sandbox-test.ps1 -Steps VcCheck, VcRedist, InstallerTest -Setup .\dist\xampp-setup.exe `
        -VcRedist .\downloads\vcredist\vc_redist.x64.exe
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('VcCheck', 'VcRedist', 'Official', 'OfficialZip', 'Export', 'Observe', 'OldPhp', 'BaseSetup', 'RefuseSetup', 'Update', 'GuiUpdate', 'InstallerTest')]
    [string[]]$Steps,
    [string]$OfficialInstaller,
    [string]$OfficialZip,
    [string]$VcRedist,
    [string]$Setup,
    [string]$OldPhpZip,
    [string]$BaseSetup,
    [string]$OtherSetup,
    [string]$UpdateSetup,
    [string]$ExportName = 'xampp-installed.zip',
    [hashtable]$ObserveArgs = @{},
    [hashtable]$UpdateArgs = @{},
    [hashtable]$InstallerTestArgs = @{},
    [string]$RunDir,
    [int]$TimeoutMinutes = 90,
    [int]$MemoryMB = 8192,
    [switch]$KeepOpen
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = Split-Path -Parent $PSScriptRoot
# Windows PowerShell 5.1 を -File で起動すると param の既定値では $PSScriptRoot が空なので、ここで決める
if (-not $RunDir) { $RunDir = Join-Path $repoRoot ('work\sandbox\' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
$SandboxExe = Join-Path $env:SystemRoot 'System32\WindowsSandbox.exe'
# Windows サンドボックスの画面や接続を受け持つプロセス（同時に 1 つしか起動できない）
$SandboxProcessNames = 'WindowsSandbox', 'WindowsSandboxClient', 'WindowsSandboxRemoteSession', 'WindowsSandboxServer'

# $Since を渡すと、その時刻より後に起動したもの（今回起動したもの）だけを返す
function Get-SandboxProcess([Nullable[datetime]]$Since) {
    @(Get-Process -Name $SandboxProcessNames -ErrorAction SilentlyContinue | Where-Object {
        if (-not $Since) {
            return $true
        }
        try { $_.StartTime -ge $Since } catch { $false }
    })
}

# 手順に必要なファイルがそろっているか
function Assert-Input([string]$Path, [string]$Name, [string[]]$NeededBy) {
    if (@($Steps | Where-Object { $NeededBy -contains $_ }).Count -eq 0) {
        return $null
    }
    if (-not $Path) {
        throw "-Steps $($NeededBy -join ' / ') には -$Name を指定してください。"
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "ファイルが見つかりません: $Path"
    }
    return (Resolve-Path -LiteralPath $Path).Path
}

# 更新スクリプトが使う配布物（各スクリプトの $Release などの File）のうち、downloads にあるもの
function Get-ReleaseFileName {
    $names = @()
    foreach ($script in @(Get-ChildItem -LiteralPath $repoRoot -Filter 'update-xampp-*.ps1' -File)) {
        foreach ($match in [regex]::Matches([IO.File]::ReadAllText($script.FullName), "(?m)^\s*File\s*=\s*'([^']+)'")) {
            $names += $match.Groups[1].Value
        }
    }
    $downloads = Join-Path $repoRoot 'downloads'
    return @($names | Select-Object -Unique | Where-Object { Test-Path -LiteralPath (Join-Path $downloads $_) })
}

function ConvertTo-XmlText([string]$Text) {
    return [Security.SecurityElement]::Escape($Text)
}

$launched = $null
$launchedAt = $null
try {
    if (-not (Test-Path -LiteralPath $SandboxExe)) {
        throw 'Windows サンドボックスが使えません。Windows の機能の「Windows サンドボックス」を有効にして、PC を再起動してください。'
    }
    if (@(Get-SandboxProcess).Count -gt 0) {
        throw 'Windows サンドボックスがすでに起動しています（同時に 1 つしか起動できません）。閉じてから、もう一度実行してください。'
    }
    $inputs = [ordered]@{
        Official = Assert-Input $OfficialInstaller 'OfficialInstaller' @('Official')
        VcRedist = Assert-Input $VcRedist 'VcRedist' @('VcRedist')
        Setup    = Assert-Input $Setup 'Setup' @('VcCheck', 'InstallerTest')
        OldPhp   = Assert-Input $OldPhpZip 'OldPhpZip' @('OldPhp')
        Base     = Assert-Input $BaseSetup 'BaseSetup' @('BaseSetup')
        Zip      = Assert-Input $OfficialZip 'OfficialZip' @('OfficialZip')
        Other    = Assert-Input $OtherSetup 'OtherSetup' @('RefuseSetup')
        Update   = Assert-Input $UpdateSetup 'UpdateSetup' @('GuiUpdate')
    }
    # Update の -UpdateSetup は省略できる（省略すると更新スクリプトで更新する）
    if ($UpdateSetup -and -not $inputs.Update) {
        $inputs.Update = Assert-Input $UpdateSetup 'UpdateSetup' @('Update')
    }

    Write-Host "==> 準備: $RunDir"
    $snapshot = Join-Path $RunDir 'repo'
    $out = Join-Path $RunDir 'out'
    $downloadsCopy = Join-Path $snapshot 'downloads'
    New-Item -ItemType Directory -Force -Path $snapshot, $out, (Join-Path $snapshot 'tests'), (Join-Path $snapshot 'tools'), $downloadsCopy | Out-Null
    # 実行した時点のスクリプトの写しを渡す（サンドボックスで試している間に手元のファイルを変えても影響しないように）
    foreach ($file in @(Get-ChildItem -LiteralPath $repoRoot -File | Where-Object { $_.Extension -in '.ps1', '.bat' })) {
        Copy-Item -LiteralPath $file.FullName -Destination $snapshot -Force
    }
    foreach ($folder in 'tests', 'tools') {
        foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $repoRoot $folder) -Filter '*.ps1' -File)) {
            Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $snapshot $folder) -Force
        }
    }
    $releaseFiles = @(Get-ReleaseFileName)
    foreach ($name in $releaseFiles) {
        Copy-Item -LiteralPath (Join-Path $repoRoot "downloads\$name") -Destination $downloadsCopy -Force
    }
    Write-Host "    更新に使う配布物: $(if ($releaseFiles.Count) { $releaseFiles -join ', ' } else { 'なし' })"

    # 入力のファイルは、フォルダごと C:\host\in\<番号> として渡す
    $mapped = [ordered]@{}
    $sandboxPath = @{}
    foreach ($key in @($inputs.Keys)) {
        $path = $inputs[$key]
        if (-not $path) {
            continue
        }
        $folder = Split-Path -Parent $path
        if (-not $mapped.Contains($folder)) {
            $mapped[$folder] = 'C:\host\in\{0}' -f ($mapped.Count + 1)
        }
        $sandboxPath[$key] = Join-Path $mapped[$folder] (Split-Path -Leaf $path)
    }

    $config = [ordered]@{
        Steps             = $Steps
        OfficialInstaller = $sandboxPath['Official']
        VcRedist          = $sandboxPath['VcRedist']
        Setup             = $sandboxPath['Setup']
        OldPhpZip         = $sandboxPath['OldPhp']
        BaseSetup         = $sandboxPath['Base']
        OfficialZip       = $sandboxPath['Zip']
        OtherSetup        = $sandboxPath['Other']
        UpdateSetup       = $sandboxPath['Update']
        ExportName        = $ExportName
        ObserveArgs       = $ObserveArgs
        UpdateArgs        = $UpdateArgs
        InstallerTestArgs = $InstallerTestArgs
        KeepOpen          = [bool]$KeepOpen
    }
    [IO.File]::WriteAllText((Join-Path $out 'config.json'), ($config | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))

    $folders = @(
        @{ Host = $snapshot; Sandbox = 'C:\host\repo'; ReadOnly = $true }
        @{ Host = $out; Sandbox = 'C:\host\out'; ReadOnly = $false }
    )
    foreach ($folder in $mapped.Keys) {
        $folders += @{ Host = $folder; Sandbox = $mapped[$folder]; ReadOnly = $true }
    }
    $xml = @('<Configuration>', '  <VGpu>Disable</VGpu>', '  <Networking>Disable</Networking>', '  <ClipboardRedirection>Disable</ClipboardRedirection>',
        '  <PrinterRedirection>Disable</PrinterRedirection>', '  <AudioInput>Disable</AudioInput>', '  <VideoInput>Disable</VideoInput>',
        "  <MemoryInMB>$MemoryMB</MemoryInMB>", '  <MappedFolders>')
    foreach ($folder in $folders) {
        $xml += '    <MappedFolder>'
        $xml += "      <HostFolder>$(ConvertTo-XmlText $folder.Host)</HostFolder>"
        $xml += "      <SandboxFolder>$(ConvertTo-XmlText $folder.Sandbox)</SandboxFolder>"
        $xml += "      <ReadOnly>$($folder.ReadOnly.ToString().ToLowerInvariant())</ReadOnly>"
        $xml += '    </MappedFolder>'
    }
    # ログオンしたら、まず印のファイル（logon.txt）を書いてから中のスクリプトを実行し、画面への出力も残す
    # （スクリプトが始まらないときに、ログオンのコマンドが動いたかどうかを見分けられるように）
    $command = 'cmd.exe /c "echo %DATE% %TIME% > C:\host\out\logon.txt & powershell.exe -NoProfile -ExecutionPolicy Bypass ' +
        '-File C:\host\repo\tests\sandbox-inside.ps1 > C:\host\out\console.txt 2>&1"'
    $xml += @('  </MappedFolders>', '  <LogonCommand>', "    <Command>$(ConvertTo-XmlText $command)</Command>", '  </LogonCommand>', '</Configuration>')
    $wsb = Join-Path $RunDir 'sandbox.wsb'
    [IO.File]::WriteAllLines($wsb, [string[]]$xml, (New-Object Text.UTF8Encoding($false)))

    Write-Host "==> Windows サンドボックスを起動（手順: $($Steps -join ', ')）"
    $launchedAt = Get-Date
    $launched = Start-Process -FilePath $SandboxExe -ArgumentList "`"$wsb`"" -PassThru

    $resultFile = Join-Path $out 'result.json'
    $progressLog = Join-Path $out 'progress.log'
    $shown = 0
    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $lastActivity = Get-Date
    while (-not (Test-Path -LiteralPath $resultFile)) {
        if ((Get-Date) -gt $deadline) {
            throw "$TimeoutMinutes 分たっても終わりませんでした。途中までの記録: $progressLog"
        }
        Start-Sleep -Seconds 5
        if (Test-Path -LiteralPath $progressLog) {
            $lines = @(Get-Content -LiteralPath $progressLog -Encoding UTF8)
            for (; $shown -lt $lines.Count; $shown++) {
                Write-Host "    $($lines[$shown])"
                $lastActivity = Get-Date
            }
        }
        if (Test-Path -LiteralPath $resultFile) {
            break
        }
        # サンドボックスが始まらない、閉じたのに結果がない、記録が長く止まっている場合は、待ち続けない
        if ((Get-Date) -gt $launchedAt.AddMinutes(5) -and -not (Test-Path -LiteralPath (Join-Path $out 'logon.txt'))) {
            throw 'Windows サンドボックスが 5 分たってもログオンのコマンドを実行しません。サンドボックスのウィンドウにエラーが出ていないか確かめてください。'
        }
        if ((Get-Date) -gt $launchedAt.AddMinutes(3) -and @(Get-SandboxProcess $launchedAt.AddSeconds(-5)).Count -eq 0) {
            throw "Windows サンドボックスが、結果を書かずに閉じました。途中までの記録: $progressLog"
        }
        if ((Get-Date) -gt $lastActivity.AddMinutes(30)) {
            throw "サンドボックスの記録が 30 分止まっているため、打ち切ります。途中までの記録: $progressLog"
        }
    }
    if (Test-Path -LiteralPath $progressLog) {
        $lines = @(Get-Content -LiteralPath $progressLog -Encoding UTF8)
        for (; $shown -lt $lines.Count; $shown++) {
            Write-Host "    $($lines[$shown])"
        }
    }
    $result = [IO.File]::ReadAllText($resultFile) | ConvertFrom-Json
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    $result = $null
} finally {
    if ($launchedAt -and -not $KeepOpen) {
        # サンドボックスの中から Windows を終了するので、閉じるのを待つ。閉じなければ、今回起動したものだけを終わらせる
        $since = $launchedAt.AddSeconds(-5)
        for ($i = 0; $i -lt 60 -and @(Get-SandboxProcess $since).Count -gt 0; $i++) {
            Start-Sleep -Seconds 2
        }
        foreach ($process in @(Get-SandboxProcess $since)) {
            Write-Host "    サンドボックスのプロセスを終了します: $($process.Name)（PID $($process.Id)）"
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        }
    }
}

if (-not $result) {
    exit 1
}
Write-Host ''
foreach ($step in @($result.Results)) {
    $mark = 'NG'
    $color = 'Red'
    if ($step.Ok) {
        $mark = 'OK'
        $color = 'Green'
    }
    Write-Host ('  [{0}] {1}: {2}' -f $mark, $step.Step, $step.Detail) -ForegroundColor $color
}
Write-Host "結果のフォルダ: $out"
if (@($result.Results | Where-Object { -not $_.Ok }).Count -gt 0) {
    exit 1
}
exit 0
