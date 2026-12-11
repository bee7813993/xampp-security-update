<#
    tests\sandbox-test.ps1 が Windows サンドボックスの中で実行するスクリプトです（この PC で直接は実行しません）。
    C:\host\out\config.json の手順を順に実行して結果を C:\host\out に書き出し、最後にサンドボックスの Windows を終了します。

    tests\ci-test.ps1 は、GitHub Actions の使い捨ての Windows の中で、-Out と -Source を指定して実行します
    （このときは Windows を終了しません）。C:\xampp に XAMPP を入れるため、Windows サンドボックスと GitHub Actions の
    ほかでは実行を断ります。
#>
param(
    [string]$Out = 'C:\host\out',
    [string]$Source = 'C:\host\repo'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Windows サンドボックスの中（ユーザーは WDAGUtilityAccount）か、GitHub Actions の中でだけ動く
$InSandbox = $env:USERNAME -eq 'WDAGUtilityAccount'
$InCi = $env:GITHUB_ACTIONS -eq 'true'
if (-not $InSandbox -and -not $InCi) {
    Write-Host '[エラー] このスクリプトは C:\xampp に XAMPP を入れるため、Windows サンドボックスか GitHub Actions の中でだけ実行します。' -ForegroundColor Red
    exit 2
}

$ProgressLog = Join-Path $Out 'progress.log'
$Repo = 'C:\repo'
$Xampp = 'C:\xampp'
$Utf8 = New-Object Text.UTF8Encoding($false)
$Results = New-Object 'System.Collections.Generic.List[object]'

function Write-Log([string]$Message) {
    [IO.File]::AppendAllText($ProgressLog, ('{0:HH:mm:ss} {1}' -f (Get-Date), $Message) + "`r`n", $Utf8)
}

function Add-StepResult([string]$Step, [bool]$Ok, [string]$Detail) {
    $Results.Add([pscustomobject]@{ Step = $Step; Ok = $Ok; Detail = $Detail })
    Write-Log ('[{0}] {1}: {2}' -f $(if ($Ok) { 'OK' } else { 'NG' }), $Step, $Detail)
}

# config.json の引数（-ObserveArgs など）を、スクリプトに渡す形にする。true は -Name だけにする
function ConvertTo-ArgumentList($Object) {
    $list = @()
    if (-not $Object) {
        return $list
    }
    foreach ($property in $Object.PSObject.Properties) {
        if ($property.Value -is [bool]) {
            if ($property.Value) {
                $list += "-$($property.Name)"
            }
        } else {
            $list += @("-$($property.Name)", [string]$property.Value)
        }
    }
    return $list
}

# PowerShell のスクリプトを別のプロセスで実行し、出力を UTF-8 のファイルに書く
function Invoke-PsScript([string]$Script, [string[]]$Arguments, [string]$OutputFile) {
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $saved
    }
    [IO.File]::WriteAllLines($OutputFile, [string[]]$lines, $Utf8)
    $summary = @($lines | Where-Object { $_ -match '項目' } | Select-Object -Last 1)
    return [pscustomobject]@{ ExitCode = $code; Summary = ([string]($summary -join '')).Trim() }
}

function Start-Program([string]$FilePath, [string[]]$Arguments) {
    $process = Start-Process -FilePath $FilePath -ArgumentList $Arguments -PassThru
    # Windows PowerShell 5.1 では、ハンドルを先に取っておかないと終了コードが読めないことがある
    $null = $process.Handle
    return $process
}

# $ParentId から起動された子プロセスが終わるまで待つ（インストーラーが別のプロセスで続きを行う場合のため）
function Wait-ChildProcess([int]$ParentId, [int]$TimeoutSeconds) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $children = @(Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId = $ParentId" -ErrorAction SilentlyContinue)
        if ($children.Count -eq 0) {
            return
        }
        Start-Sleep -Seconds 2
    }
}

function Get-FileVersionText([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        return '（なし）'
    }
    $item = Get-Item -LiteralPath $Path
    return '{0}（{1:N0} バイト）' -f ([string]$item.VersionInfo.FileVersion).Trim(), $item.Length
}

function Step-VcCheck {
    $runtime = Join-Path $env:SystemRoot 'System32\vcruntime140.dll'
    $before = Get-FileVersionText $runtime
    $log = Join-Path $Out 'vccheck-setup.log'
    $dir = 'C:\vccheck\xampp'
    $process = Start-Program $config.Setup @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', "/DIR=`"$dir`"", "/LOG=`"$log`"")
    $process.WaitForExit()
    $checks = @()
    if (Test-Path -LiteralPath $log) {
        $checks = @(Select-String -LiteralPath $log -Pattern 'VC\+\+ runtime check: (.+)$' | ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() })
    }
    $installed = Test-Path -LiteralPath (Join-Path $dir 'xampp-control.exe')
    $ok = ($process.ExitCode -ne 0) -and -not $installed -and ($checks.Count -ge 1)
    Add-StepResult 'VcCheck' $ok ('vcruntime140.dll: {0}、セットアップの終了コード {1}、インストールされた: {2}、ログ: {3}' -f $before, $process.ExitCode, $installed, ($checks -join '、'))
}

function Step-VcRedist {
    $process = Start-Program $config.VcRedist @('/install', '/quiet', '/norestart', '/log', "`"$(Join-Path $Out 'vcredist.log')`"")
    $process.WaitForExit()
    $versions = foreach ($name in 'vcruntime140.dll', 'msvcp140.dll') {
        '{0} {1}' -f $name, (Get-FileVersionText (Join-Path $env:SystemRoot "System32\$name"))
    }
    $ok = ($process.ExitCode -in 0, 3010) -and (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\vcruntime140.dll'))
    Add-StepResult 'VcRedist' $ok ('終了コード {0}、{1}' -f $process.ExitCode, ($versions -join '、'))
    if (-not $ok) {
        throw 'Visual C++ 再頒布可能パッケージを入れられませんでした。'
    }
}

function Step-Official {
    New-Item -ItemType Directory -Force -Path 'C:\temp' | Out-Null
    $installer = Join-Path 'C:\temp' (Split-Path -Leaf $config.OfficialInstaller)
    Copy-Item -LiteralPath $config.OfficialInstaller -Destination $installer -Force
    # 公式のインストーラー（BitRock InstallBuilder）の無人インストール。受け付けないオプションがあると
    # 終了コード 1 ですぐに終わる（XAMPP 8.5.13 は --launchapps を受け付けない）ため、だめなら減らして試す
    # （配列の配列は 1 つにまとめられてしまうので、ハッシュテーブルに入れる）
    $attempts = @(
        @{ Args = @('--mode', 'unattended', '--unattendedmodeui', 'none', '--prefix', $Xampp) }
        @{ Args = @('--mode', 'unattended') }
    )
    $details = @()
    $installed = $false
    for ($i = 0; $i -lt $attempts.Count -and -not $installed; $i++) {
        $arguments = $attempts[$i].Args + @('--debugtrace', (Join-Path $Out ('bitrock-trace-{0}.txt' -f ($i + 1))))
        Write-Log ('公式のインストーラーを実行（試行 {0}）: {1}' -f ($i + 1), ($attempts[$i].Args -join ' '))
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $process = Start-Program $installer $arguments
        $code = 'timeout'
        if ($process.WaitForExit(30 * 60 * 1000)) {
            $code = $process.ExitCode
        } else {
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        }
        Wait-ChildProcess $process.Id 600
        $installed = Test-Path -LiteralPath (Join-Path $Xampp 'xampp-control.exe')
        $details += '試行 {0}: 終了コード {1}、{2:N0} 秒' -f ($i + 1), $code, $watch.Elapsed.TotalSeconds
        Write-Log $details[-1]
    }
    # 公式のインストーラーは、最後に install\install.php（設定ファイルのパスの書き換え）を start /MIN で起動したまま
    # 終わるので、C:\xampp のプログラムがすべて終わるまで待つ（コントロールパネルが起動していれば閉じる）
    Get-Process -Name 'xampp-control' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt 300) {
        $running = @(Get-Process | Where-Object { try { $_.Path -and $_.Path.StartsWith("$Xampp\", [StringComparison]::OrdinalIgnoreCase) } catch { $false } })
        if ($running.Count -eq 0) {
            break
        }
        Start-Sleep -Seconds 2
    }
    Write-Log ('C:\xampp のプログラムが終わるまで {0:N0} 秒待ちました' -f $watch.Elapsed.TotalSeconds)

    $logs = Join-Path $Out 'official-logs'
    New-Item -ItemType Directory -Force -Path $logs | Out-Null
    foreach ($dir in @($env:TEMP, (Join-Path $env:SystemRoot 'Temp'))) {
        Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'bitrock*' -or $_.Extension -eq '.log' } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $logs -Force -ErrorAction SilentlyContinue }
    }
    foreach ($key in 'HKLM\SOFTWARE\xampp', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\xampp') {
        $file = Join-Path $logs ('reg-{0}.reg' -f ($key -replace '^.*\\', ''))
        $null = Invoke-Native 'reg.exe' @('export', $key, $file, '/y')
    }
    $startMenu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'
    $shortcuts = @(Get-ChildItem -LiteralPath $startMenu -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.FullName -match '(?i)xampp' } | ForEach-Object { $_.FullName })
    [IO.File]::WriteAllLines((Join-Path $logs 'start-menu.txt'), [string[]]$shortcuts, $Utf8)

    Add-StepResult 'Official' $installed ($details -join ' / ')
    if (-not $installed) {
        throw '公式の XAMPP をインストールできませんでした。'
    }
}

function Step-Export {
    $zip = Join-Path 'C:\temp' $config.ExportName
    New-Item -ItemType Directory -Force -Path 'C:\temp' | Out-Null
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    $files = @(Get-ChildItem -LiteralPath $Xampp -File -Recurse -Force)
    $result = Invoke-Native (Join-Path $env:SystemRoot 'System32\tar.exe') @('-a', '-c', '-f', $zip, '-C', 'C:\', 'xampp')
    if ($result.ExitCode -ne 0) {
        Add-StepResult 'Export' $false "tar.exe の終了コード $($result.ExitCode): $($result.Output.Trim())"
        throw 'zip を作れませんでした。'
    }
    Copy-Item -LiteralPath $zip -Destination (Join-Path $Out $config.ExportName) -Force
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    Add-StepResult 'Export' $true ('{0}（{1:N0} MB、{2} ファイル、SHA-256 {3}）' -f $config.ExportName, ((Get-Item -LiteralPath $zip).Length / 1MB), $files.Count, $hash)
}

# 公式の XAMPP の状態を書き出す（部品の版、apache\bin にある PHP 用の DLL、Apache から読み込めない DLL など）
function Write-Observation([string]$File) {
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('== 版')
    $lines.Add('PHP（php8ts.dll）: ' + (Get-Item -LiteralPath "$Xampp\php\php8ts.dll").VersionInfo.ProductVersion)
    $lines.Add('Apache（httpd.exe）: ' + (Get-FileVersionText "$Xampp\apache\bin\httpd.exe"))
    $lines.Add('MariaDB（mysqld.exe）: ' + (Get-FileVersionText "$Xampp\mysql\bin\mysqld.exe"))
    $pmaVersion = '?'
    $pmaFile = "$Xampp\phpMyAdmin\libraries\classes\Version.php"
    if ((Test-Path -LiteralPath $pmaFile) -and ((Get-Content -LiteralPath $pmaFile -Raw) -match "VERSION\s*=\s*'([\d.]+)'")) {
        $pmaVersion = $Matches[1]
    }
    $lines.Add("phpMyAdmin: $pmaVersion")
    $lines.Add('apache\bin\openssl.exe version: ' + (Invoke-Native "$Xampp\apache\bin\openssl.exe" @('version')).Output.Trim())
    $lines.Add('php -n -r OPENSSL_VERSION_TEXT: ' + (Invoke-Native "$Xampp\php\php.exe" @('-n', '-r', 'echo OPENSSL_VERSION_TEXT;')).Output.Trim())

    $lines.Add('== PHP の DLL と、apache\bin の同じ名前の DLL')
    foreach ($dll in @(Get-ChildItem -LiteralPath "$Xampp\php" -Filter '*.dll' -File | Sort-Object Name)) {
        $copy = Join-Path "$Xampp\apache\bin" $dll.Name
        $state = 'apache\bin になし'
        if (Test-Path -LiteralPath $copy) {
            $state = if (Test-SameFile $dll.FullName $copy) { 'apache\bin に同じもの' } else { 'apache\bin に別のもの ' + (Get-FileVersionText $copy) }
        }
        $lines.Add(('{0} {1}: {2}' -f $dll.Name, (Get-FileVersionText $dll.FullName), $state))
    }
    $missing = Find-ApacheMissingDependency $Xampp
    $lines.Add('== Apache から読み込めない DLL（Find-ApacheMissingDependency）')
    $lines.Add('php フォルダにだけあるもの: ' + $(if (@($missing.Add).Count) { $missing.Add -join ', ' } else { 'なし' }))
    $lines.Add('どこにもないもの: ' + $(if (@($missing.Unresolved).Count) { $missing.Unresolved -join ', ' } else { 'なし' }))

    $lines.Add('== PEAR と CA バンドル')
    $registry = "$Xampp\php\pear\.registry\archive_tar.reg"
    $tar = '（なし）'
    if ((Test-Path -LiteralPath $registry) -and ([IO.File]::ReadAllText($registry) -match 's:7:"version";a:2:\{s:7:"release";s:\d+:"([^"]+)"')) {
        $tar = $Matches[1]
    }
    $lines.Add("Archive_Tar: $tar")
    foreach ($bundle in @(Get-ChildItem -LiteralPath "$Xampp\apache\bin", "$Xampp\php" -Recurse -File -Include '*.crt', '*.pem' -ErrorAction SilentlyContinue)) {
        $text = [IO.File]::ReadAllText($bundle.FullName)
        $date = if ($text -match 'as of:\s*([^\r\n]+)') { $Matches[1].Trim() } else { '-' }
        $lines.Add(('{0}: Mozilla のデータ {1}、証明書 {2} 件、SHA-256 {3}' -f $bundle.FullName.Substring($Xampp.Length + 1), $date,
            ([regex]::Matches($text, 'BEGIN CERTIFICATE')).Count, (Get-FileHash -LiteralPath $bundle.FullName -Algorithm SHA256).Hash))
    }
    $ini = "$Xampp\php\php.ini"
    $lines.Add('php.ini の CA 関係: ' + ((@(Select-String -LiteralPath $ini -Pattern '^\s*(curl\.cainfo|openssl\.cafile|openssl\.capath)\s*=' | ForEach-Object { $_.Line.Trim() })) -join ' | '))
    $lines.Add('php.ini で有効な拡張: ' + ((@(Select-String -LiteralPath $ini -Pattern '^\s*(zend_)?extension\s*=' | ForEach-Object { $_.Line.Trim() })) -join ', '))

    $lines.Add('== HTTPS の証明書')
    $cert = "$Xampp\apache\conf\ssl.crt\server.crt"
    if (Test-Path -LiteralPath $cert) {
        $text = (Invoke-Native "$Xampp\apache\bin\openssl.exe" @('x509', '-in', $cert, '-noout', '-text')).Output
        foreach ($pattern in 'Public-Key:\s*\(\d+ bit\)', 'Signature Algorithm:\s*\S+', 'Subject:[^\n]*', 'Not After\s*:[^\n]*') {
            if ($text -match $pattern) {
                $lines.Add($Matches[0].Trim())
            }
        }
    } else {
        $lines.Add('（なし）')
    }

    $lines.Add('== インストール先の記録')
    foreach ($name in 'install\install.sys', 'properties.ini') {
        $path = Join-Path $Xampp $name
        $lines.Add("-- $name")
        if (Test-Path -LiteralPath $path) {
            foreach ($line in [IO.File]::ReadAllLines($path)) {
                $lines.Add($line)
            }
        } else {
            $lines.Add('（なし）')
        }
    }
    $lines.Add('-- C:\xampp の直下')
    foreach ($item in @(Get-ChildItem -LiteralPath $Xampp -Force | Sort-Object Name)) {
        $lines.Add($(if ($item.PSIsContainer) { "$($item.Name)\" } else { '{0}（{1:N0} バイト）' -f $item.Name, $item.Length }))
    }
    [IO.File]::WriteAllLines($File, [string[]]$lines, $Utf8)
}

function Step-Observe {
    Write-Observation (Join-Path $Out 'observe.txt')
    $arguments = @('-XamppDir', $Xampp, '-WorkDir', 'C:\work\smoke-observe') + @(ConvertTo-ArgumentList $config.ObserveArgs)
    $result = Invoke-PsScript (Join-Path $Repo 'tests\smoke-test.ps1') $arguments (Join-Path $Out 'smoke-observe.txt')
    Add-StepResult 'Observe' ($result.ExitCode -eq 0) ('smoke-test.ps1 の終了コード {0}、{1}（observe.txt、smoke-observe.txt）' -f $result.ExitCode, $result.Summary)
}

function Step-OldPhp {
    $php = Join-Path $Xampp 'php'
    $before = (Get-Item -LiteralPath "$php\php8ts.dll").VersionInfo.ProductVersion.Trim()
    $result = Invoke-Native (Join-Path $env:SystemRoot 'System32\tar.exe') @('-xf', $config.OldPhpZip, '-C', $php)
    $after = (Get-Item -LiteralPath "$php\php8ts.dll").VersionInfo.ProductVersion.Trim()
    $ok = ($result.ExitCode -eq 0) -and ($after -ne $before)
    Add-StepResult 'OldPhp' $ok ('php フォルダを PHP {0} から {1} にしました（{2}）' -f $before, $after, (Split-Path -Leaf $config.OldPhpZip))
    if (-not $ok) {
        throw '古い PHP を上書きできませんでした。'
    }
}

function Step-BaseSetup {
    $log = Join-Path $Out 'basesetup.log'
    $process = Start-Program $config.BaseSetup @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', '/TYPE=full',
        '/MERGETASKS="!startmenuicon"', "/DIR=`"$Xampp`"", "/LOG=`"$log`"")
    $process.WaitForExit()
    $installed = Test-Path -LiteralPath (Join-Path $Xampp 'xampp-control.exe')
    $detail = '終了コード {0}（{1}）' -f $process.ExitCode, (Split-Path -Leaf $config.BaseSetup)
    if ($installed) {
        $detail += '、PHP {0}、Apache {1}、MariaDB {2}' -f (Get-Item -LiteralPath "$Xampp\php\php8ts.dll").VersionInfo.ProductVersion.Trim(),
            (Get-FileVersionText "$Xampp\apache\bin\httpd.exe"), (Get-FileVersionText "$Xampp\mysql\bin\mysqld.exe")
    }
    $ok = ($process.ExitCode -eq 0) -and $installed
    Add-StepResult 'BaseSetup' $ok $detail
    if (-not $ok) {
        throw 'インストーラーで C:\xampp に入れられませんでした。'
    }
}

function Step-OfficialZip {
    $result = Invoke-Native (Join-Path $env:SystemRoot 'System32\tar.exe') @('-xf', $config.OfficialZip, '-C', 'C:\')
    if ($result.ExitCode -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $Xampp 'xampp-control.exe'))) {
        Add-StepResult 'OfficialZip' $false "展開できませんでした: $($result.Output.Trim())"
        throw '公式の zip を展開できませんでした。'
    }
    # setup_xampp.bat と同じく、install\install.php でパスを C:\xampp に合わせる
    Push-Location -LiteralPath $Xampp
    try {
        $relocate = Invoke-Native (Join-Path $Xampp 'php\php.exe') @('-n', '-d', 'output_buffering=0', 'install\install.php')
    } finally {
        Pop-Location
    }
    $ok = ($relocate.ExitCode -eq 0) -and (Select-String -LiteralPath (Join-Path $Xampp 'apache\conf\extra\httpd-xampp.conf') -SimpleMatch 'C:/xampp/php' -Quiet)
    Add-StepResult 'OfficialZip' $ok ('{0} を展開、install.php の終了コード {1}、PHP {2}、Apache {3}、MariaDB {4}' -f (Split-Path -Leaf $config.OfficialZip), $relocate.ExitCode,
        (Get-Item -LiteralPath "$Xampp\php\php8ts.dll").VersionInfo.ProductVersion.Trim(), (Get-FileVersionText "$Xampp\apache\bin\httpd.exe"), (Get-FileVersionText "$Xampp\mysql\bin\mysqld.exe"))
    if (-not $ok) {
        throw 'パスを合わせられませんでした。'
    }
}

# 別の系列のインストーラーは、C:\xampp を更新せずに（新しくも入れずに）終わること
function Step-RefuseSetup {
    $watched = 'php\php8ts.dll', 'apache\bin\httpd.exe', 'mysql\bin\mysqld.exe', 'php\php.ini', 'apache\conf\httpd.conf'
    $before = @{}
    foreach ($item in $watched) {
        $before[$item] = (Get-FileHash -LiteralPath (Join-Path $Xampp $item)).Hash
    }
    $log = Join-Path $Out 'refuse-setup.log'
    $process = Start-Program $config.OtherSetup @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', "/DIR=`"$Xampp`"", "/LOG=`"$log`"")
    $process.WaitForExit()
    $changed = @($watched | Where-Object { (Get-FileHash -LiteralPath (Join-Path $Xampp $_)).Hash -ne $before[$_] })
    $kit = Test-Path -LiteralPath (Join-Path $Xampp 'xampp-security-update')
    $ok = ($process.ExitCode -ne 0) -and ($changed.Count -eq 0) -and -not $kit
    Add-StepResult 'RefuseSetup' $ok ('{0} の終了コード {1}、変わったファイル {2} 個、xampp-security-update: {3}' -f (Split-Path -Leaf $config.OtherSetup), $process.ExitCode, $changed.Count, $kit)
}

function Step-Update {
    $arguments = @('-XamppDir', $Xampp, '-ApplyUpdate', '-WorkDir', 'C:\work\smoke-update') + @(ConvertTo-ArgumentList $config.UpdateArgs)
    if ($config.UpdateSetup) {
        $arguments += @('-UpdateSetup', $config.UpdateSetup)
    }
    $result = Invoke-PsScript (Join-Path $Repo 'tests\smoke-test.ps1') $arguments (Join-Path $Out 'smoke-update.txt')
    Add-StepResult 'Update' ($result.ExitCode -eq 0) ('smoke-test.ps1 -ApplyUpdate の終了コード {0}、{1}（smoke-update.txt）' -f $result.ExitCode, $result.Summary)
}

function Step-InstallerTest {
    $arguments = @('-Setup', $config.Setup) + @(ConvertTo-ArgumentList $config.InstallerTestArgs)
    $result = Invoke-PsScript (Join-Path $Repo 'tests\installer-test.ps1') $arguments (Join-Path $Out 'installer-test.txt')
    Add-StepResult 'InstallerTest' ($result.ExitCode -eq 0) ('installer-test.ps1 の終了コード {0}、{1}（installer-test.txt）' -f $result.ExitCode, $result.Summary)
}

# 画面の操作（Step-GuiUpdate）に使う Windows の関数。Inno Setup の画面のボタンや文字は、それぞれがウィンドウなので、
# UI Automation ではなく、ウィンドウを直接たどって読み書きする
$GuiHelperSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class SandboxGui {
    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [StructLayout(LayoutKind.Sequential)] private struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr hWnd, StringBuilder name, int size);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr hWnd, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint message, IntPtr wParam, StringBuilder lParam, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "SendMessageTimeoutW")]
    private static extern IntPtr SendMessageTimeoutString(IntPtr hWnd, uint message, IntPtr wParam, string lParam, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();

    private const uint WM_SETTEXT = 0x000C, WM_GETTEXT = 0x000D, WM_COMMAND = 0x0111, SMTO_ABORTIFHUNG = 0x0002;

    public static string GetClass(IntPtr hWnd) {
        StringBuilder name = new StringBuilder(256);
        GetClassName(hWnd, name, name.Capacity);
        return name.ToString();
    }

    // ほかのプロセスのコントロールの文字は、GetWindowText では読めないので WM_GETTEXT で読む
    public static string GetText(IntPtr hWnd) {
        StringBuilder text = new StringBuilder(8192);
        IntPtr result;
        SendMessageTimeout(hWnd, WM_GETTEXT, new IntPtr(text.Capacity), text, SMTO_ABORTIFHUNG, 5000, out result);
        return text.ToString();
    }

    public static bool SetText(IntPtr hWnd, string text) {
        IntPtr result;
        return SendMessageTimeoutString(hWnd, WM_SETTEXT, IntPtr.Zero, text, SMTO_ABORTIFHUNG, 5000, out result) != IntPtr.Zero;
    }

    public static int GetProcessId(IntPtr hWnd) {
        uint processId;
        GetWindowThreadProcessId(hWnd, out processId);
        return (int)processId;
    }

    public static int[] GetRect(IntPtr hWnd) {
        RECT rect;
        if (!GetWindowRect(hWnd, out rect)) {
            return null;
        }
        return new int[] { rect.Left, rect.Top, rect.Right, rect.Bottom };
    }

    // 表示されているトップレベルのウィンドウ（className を指定すると、そのクラス名のものだけ）
    public static IntPtr[] GetTopWindows(string className) {
        List<IntPtr> found = new List<IntPtr>();
        EnumWindows(delegate (IntPtr hWnd, IntPtr lParam) {
            if (IsWindowVisible(hWnd) && (String.IsNullOrEmpty(className) || GetClass(hWnd) == className)) {
                found.Add(hWnd);
            }
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }

    // 子孫のウィンドウ（表示されていないものも含む）
    public static IntPtr[] GetChildren(IntPtr parent) {
        List<IntPtr> found = new List<IntPtr>();
        EnumChildWindows(parent, delegate (IntPtr hWnd, IntPtr lParam) {
            found.Add(hWnd);
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }

    // ボタンを押したときと同じ通知（WM_COMMAND の BN_CLICKED）を親のウィンドウに送る。
    // 送ったらすぐ戻るので、ボタンを押して確認の画面が出ても、ここで待たされない
    public static bool Click(IntPtr button) {
        return PostMessage(GetParent(button), WM_COMMAND, new IntPtr(GetDlgCtrlID(button) & 0xFFFF), button);
    }

    public static bool Post(IntPtr hWnd, uint message, int wParam) {
        return PostMessage(hWnd, message, new IntPtr(wParam), IntPtr.Zero);
    }
}
'@

function Initialize-Gui {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
    if (-not ('SandboxGui' -as [type])) {
        Add-Type -TypeDefinition $GuiHelperSource
    }
    # 画面の座標を、表示の拡大率にかかわらず実際の画素で扱う
    [void][SandboxGui]::SetProcessDPIAware()
}

# クラス名が $ClassNames のどれかで、タイトルに $TitlePart を含むウィンドウが出るまで待つ（出なければ IntPtr.Zero）。
# $ProcessId を指定すると、そのプロセスのウィンドウだけを見る
function Wait-GuiWindow([string[]]$ClassNames, [string]$TitlePart, [int]$TimeoutSeconds, [int]$ProcessId = 0) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        foreach ($className in $ClassNames) {
            foreach ($window in [SandboxGui]::GetTopWindows($className)) {
                if ($ProcessId -ne 0 -and [SandboxGui]::GetProcessId($window) -ne $ProcessId) {
                    continue
                }
                if (-not $TitlePart -or ([SandboxGui]::GetText($window)).Contains($TitlePart)) {
                    return $window
                }
            }
        }
        if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            return [IntPtr]::Zero
        }
        Start-Sleep -Milliseconds 500
    }
}

# $Window の中で表示されていて使える、クラス名が $Class、文字が $Text（どちらも -like）のウィンドウ。なければ IntPtr.Zero
function Find-GuiChild([IntPtr]$Window, [string]$Class, [string]$Text) {
    foreach ($child in [SandboxGui]::GetChildren($Window)) {
        if ([SandboxGui]::IsWindowVisible($child) -and [SandboxGui]::IsWindowEnabled($child) -and
            [SandboxGui]::GetClass($child) -like $Class -and [SandboxGui]::GetText($child) -like $Text) {
            return $child
        }
    }
    return [IntPtr]::Zero
}

# 表示されているトップレベルのウィンドウと、$Window の中のウィンドウの一覧を書き出す（うまく進まないときの調べもの用）
function Write-GuiWindowList([IntPtr]$Window, [string]$Name) {
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('== 表示されているトップレベルのウィンドウ')
    foreach ($top in [SandboxGui]::GetTopWindows('')) {
        $lines.Add(('{0}  "{1}"' -f [SandboxGui]::GetClass($top), ([SandboxGui]::GetText($top) -replace '\s+', ' ')))
    }
    if ($Window -ne [IntPtr]::Zero) {
        $lines.Add('== セットアップの画面の中')
        foreach ($child in [SandboxGui]::GetChildren($Window)) {
            $lines.Add(('{0}  表示 {1}、使える {2}  "{3}"' -f [SandboxGui]::GetClass($child), [SandboxGui]::IsWindowVisible($child),
                [SandboxGui]::IsWindowEnabled($child), ([SandboxGui]::GetText($child) -replace '\s+', ' ')))
        }
    }
    [IO.File]::WriteAllLines((Join-Path $Out $Name), [string[]]$lines, $Utf8)
}

function Wait-GuiChild([IntPtr]$Window, [string]$Class, [string]$Text, [int]$TimeoutSeconds) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $child = Find-GuiChild $Window $Class $Text
        if ($child -ne [IntPtr]::Zero) {
            return $child
        }
        if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            Write-GuiWindowList $Window 'gui-windows.txt'
            throw "「$Text」が $TimeoutSeconds 秒たっても出ません（ウィンドウの一覧: gui-windows.txt）。"
        }
        Start-Sleep -Milliseconds 500
    }
}

function Invoke-GuiButton([IntPtr]$Window, [string]$Text, [int]$TimeoutSeconds = 60) {
    $button = Wait-GuiChild $Window '*Button*' $Text $TimeoutSeconds
    if (-not [SandboxGui]::Click($button)) {
        throw "ボタン「$Text」を押せませんでした。"
    }
}

# メッセージボックスのボタン（ID が $Id）を押す。ボタンがウィンドウでないタスクダイアログには、TDM_CLICK_BUTTON を送る
function Invoke-GuiDialogButton([IntPtr]$Dialog, [string]$Text, [int]$Id) {
    $button = Find-GuiChild $Dialog '*Button*' $Text
    if ($button -ne [IntPtr]::Zero) {
        [void][SandboxGui]::Click($button)
        return
    }
    [void][SandboxGui]::Post($Dialog, 0x0466, $Id)
    [void][SandboxGui]::Post($Dialog, 0x0111, $Id)
}

# ウィンドウの中で見えている文字（ボタンと入力欄を除く）。読めなければ UI Automation で読む（タスクダイアログなど）
function Get-GuiText([IntPtr]$Window) {
    $texts = foreach ($child in [SandboxGui]::GetChildren($Window)) {
        $class = [SandboxGui]::GetClass($child)
        if ([SandboxGui]::IsWindowVisible($child) -and $class -notlike '*Button*' -and $class -notlike '*Edit*') {
            $text = [SandboxGui]::GetText($child)
            if ($text) {
                $text
            }
        }
    }
    $joined = ((@($texts) -join ' ') -replace '\s+', ' ').Trim()
    if ($joined) {
        return $joined
    }
    try {
        $element = [System.Windows.Automation.AutomationElement]::FromHandle($Window)
        $condition = New-Object System.Windows.Automation.PropertyCondition(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)
        $texts = foreach ($item in $element.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)) {
            $item.Current.Name
        }
        return ((@($texts) -join ' ') -replace '\s+', ' ').Trim()
    } catch {
        return ''
    }
}

# $Windows（なければ画面全体）の範囲を、結果のフォルダに $Name（png）として保存する
function Save-GuiScreen([string]$Name, $Saved, [IntPtr[]]$Windows = @()) {
    try {
        $screen = [System.Windows.Forms.SystemInformation]::VirtualScreen
        $left = $screen.Right; $top = $screen.Bottom; $right = $screen.Left; $bottom = $screen.Top
        foreach ($window in $Windows) {
            $rect = [SandboxGui]::GetRect($window)
            if ($rect) {
                $left = [Math]::Min($left, $rect[0] - 16); $top = [Math]::Min($top, $rect[1] - 16)
                $right = [Math]::Max($right, $rect[2] + 16); $bottom = [Math]::Max($bottom, $rect[3] + 16)
            }
        }
        if ($right -le $left -or $bottom -le $top) {
            $left = $screen.Left; $top = $screen.Top; $right = $screen.Right; $bottom = $screen.Bottom
        }
        $left = [Math]::Max($left, $screen.Left); $top = [Math]::Max($top, $screen.Top)
        $right = [Math]::Min($right, $screen.Right); $bottom = [Math]::Min($bottom, $screen.Bottom)
        $bitmap = New-Object System.Drawing.Bitmap(($right - $left), ($bottom - $top))
        try {
            $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
            try {
                $graphics.CopyFromScreen($left, $top, 0, 0, $bitmap.Size)
            } finally {
                $graphics.Dispose()
            }
            $bitmap.Save((Join-Path $Out $Name), [System.Drawing.Imaging.ImageFormat]::Png)
        } finally {
            $bitmap.Dispose()
        }
        $Saved.Add($Name)
    } catch {
        Write-Log "画面を保存できませんでした（$Name）: $($_.Exception.Message)"
    }
}

function Get-XamppVersionText {
    $parts = @('PHP ' + ([string](Get-Item -LiteralPath "$Xampp\php\php8ts.dll").VersionInfo.ProductVersion).Trim())
    $parts += 'Apache ' + ([string](Get-Item -LiteralPath "$Xampp\apache\bin\httpd.exe").VersionInfo.FileVersion).Trim()
    if (Test-Path -LiteralPath "$Xampp\mysql\bin\mysqld.exe") {
        $parts += 'MariaDB ' + ([string](Get-Item -LiteralPath "$Xampp\mysql\bin\mysqld.exe").VersionInfo.FileVersion).Trim()
    }
    return $parts -join '、'
}

# -UpdateSetup のインストーラーを、画面で操作したときと同じように（ボタンを押して）実行し、C:\xampp を更新する。
# サイレントインストールでは通らない画面（更新の確認、準備完了、更新中の画面、完了ページ）を確かめ、gui-*.png に残す
function Step-GuiUpdate {
    Initialize-Gui
    $shots = New-Object 'System.Collections.Generic.List[string]'
    $log = Join-Path $Out 'gui-setup.log'
    $before = Get-XamppVersionText
    $confirm = ''
    $finished = ''
    $dirShown = ''
    $consoleShown = $false
    $failure = $null
    $wizard = [IntPtr]::Zero
    $process = Start-Program $config.UpdateSetup @('/CURRENTUSER', "/LOG=`"$log`"")
    try {
        $wizard = Wait-GuiWindow @('TWizardForm') '' 120
        if ($wizard -eq [IntPtr]::Zero) {
            Write-GuiWindowList $wizard 'gui-windows.txt'
            throw 'セットアップの画面が出ません（ウィンドウの一覧: gui-windows.txt）。'
        }
        # 確認やエラーのメッセージボックスは、セットアップの画面と同じプロセスのものだけを見る
        $setupProcessId = [SandboxGui]::GetProcessId($wizard)
        # 最初のページ（説明）
        $null = Wait-GuiChild $wizard '*Button*' '次へ*' 60
        Start-Sleep -Seconds 1
        Save-GuiScreen 'gui-1-notice.png' $shots @($wizard)
        Invoke-GuiButton $wizard '次へ*'
        # インストール先のページ。表示されたインストール先を記録し、C:\xampp でなければ C:\xampp にする
        # （クラス名が Edit で終わるもの。説明のページの TRichEditViewer は含めない）
        $edit = Wait-GuiChild $wizard '*Edit' '*' 60
        Start-Sleep -Seconds 1
        Save-GuiScreen 'gui-2-dir.png' $shots @($wizard)
        $dirShown = [SandboxGui]::GetText($edit)
        if ($dirShown -ne $Xampp) {
            [void][SandboxGui]::SetText($edit, $Xampp)
        }
        Invoke-GuiButton $wizard '次へ*'
        # 「この XAMPP を更新しますか？」
        $dialog = Wait-GuiWindow @('#32770') '' 60 $setupProcessId
        if ($dialog -eq [IntPtr]::Zero) {
            Write-GuiWindowList $wizard 'gui-windows.txt'
            throw '更新の確認の画面が出ません（ウィンドウの一覧: gui-windows.txt）。'
        }
        Start-Sleep -Seconds 1
        Save-GuiScreen 'gui-3-confirm.png' $shots @($wizard, $dialog)
        $confirm = Get-GuiText $dialog
        Invoke-GuiDialogButton $dialog 'はい*' 6
        # 準備完了のページ
        $null = Wait-GuiChild $wizard '*Button*' 'インストール*' 60
        Start-Sleep -Seconds 1
        Save-GuiScreen 'gui-4-ready.png' $shots @($wizard)
        Invoke-GuiButton $wizard 'インストール*'
        # 更新スクリプトの画面（コンソール、または Windows ターミナル）
        $console = Wait-GuiWindow @('ConsoleWindowClass', 'CASCADIA_HOSTING_WINDOW_CLASS') 'XAMPP を更新しています' 300
        if ($console -ne [IntPtr]::Zero) {
            $consoleShown = $true
            Start-Sleep -Seconds 20
            Save-GuiScreen 'gui-5-updating.png' $shots @($wizard, $console)
        }
        # 完了ページまで待つ。途中でエラーの画面が出たら、残してから閉じる
        $watch = [Diagnostics.Stopwatch]::StartNew()
        while ((Find-GuiChild $wizard '*Button*' '完了*') -eq [IntPtr]::Zero) {
            $message = Wait-GuiWindow @('#32770') '' 0 $setupProcessId
            if ($message -ne [IntPtr]::Zero) {
                Save-GuiScreen 'gui-error.png' $shots @($wizard, $message)
                $failure = 'エラーの画面: ' + (Get-GuiText $message)
                Invoke-GuiDialogButton $message 'OK*' 1
            }
            if ($watch.Elapsed.TotalMinutes -ge 30) {
                Write-GuiWindowList $wizard 'gui-windows.txt'
                throw '30 分たっても完了ページになりません（ウィンドウの一覧: gui-windows.txt）。'
            }
            Start-Sleep -Seconds 2
        }
        Start-Sleep -Seconds 1
        Save-GuiScreen 'gui-6-finished.png' $shots @($wizard)
        $finished = Get-GuiText $wizard
        Invoke-GuiButton $wizard '完了*'
        if (-not $process.WaitForExit(120 * 1000)) {
            throw 'セットアップが終わりません。'
        }
    } catch {
        $failure = (@($failure, $_.Exception.Message) | Where-Object { $_ }) -join ' / '
        Save-GuiScreen 'gui-failed.png' $shots
        foreach ($child in @(Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId = $($process.Id)" -ErrorAction SilentlyContinue)) {
            Stop-Process -Id $child.ProcessId -Force -ErrorAction SilentlyContinue
        }
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }

    $updateCode = $null
    if (Test-Path -LiteralPath $log) {
        $match = Select-String -LiteralPath $log -Pattern 'XAMPP update: exit code (-?\d+)' | Select-Object -Last 1
        if ($match) {
            $updateCode = [int]$match.Matches[0].Groups[1].Value
        }
    }
    $exitCode = '（終わっていない）'
    if ($process.HasExited) {
        $exitCode = $process.ExitCode
    }
    $kit = Test-Path -LiteralPath (Join-Path $Xampp 'xampp-security-update\update-xampp.bat')
    [IO.File]::WriteAllLines((Join-Path $Out 'gui-texts.txt'), [string[]]@("インストール先の初期値: $dirShown", "更新の確認: $confirm", "完了ページ: $finished"), $Utf8)
    $guide = ($finished -match '更新の記録') -and ($finished -match '-Restore')
    $ok = (-not $failure) -and ($exitCode -eq 0) -and ($updateCode -eq 0) -and $kit -and $consoleShown -and ($confirm -match '更新しますか') -and $guide
    $detail = 'セットアップの終了コード {0}、更新スクリプトの終了コード {1}、{2} → {3}、インストール先の初期値: {4}、更新の確認: {5}、更新中の画面: {6}、完了ページの案内: {7}、画面 {8} 枚（{9}）' -f
        $exitCode, $updateCode, $before, (Get-XamppVersionText), $dirShown, ($confirm -match '更新しますか'), $consoleShown, $guide, $shots.Count, ($shots -join ', ')
    if ($failure) {
        $detail += "、問題: $failure"
    }
    Add-StepResult 'GuiUpdate' $ok $detail
}

$config = $null
try {
    Write-Log $(if ($InSandbox) { 'サンドボックスで開始' } else { 'GitHub Actions で開始' })
    $config = [IO.File]::ReadAllText((Join-Path $Out 'config.json')) | ConvertFrom-Json
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $admin = (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    Write-Log ('Windows {0}、ユーザー {1}、管理者として実行: {2}、コードページ {3}' -f [Environment]::OSVersion.Version, $identity.Name, $admin, [Console]::OutputEncoding.CodePage)

    # スクリプトの写しを書き込めるフォルダに移す（テストは repo の中に work フォルダを作るため）
    $copy = & robocopy.exe $Source $Repo /E /R:1 /W:1 /NP /NFL /NDL /NJH /NJS /XD (Join-Path $Source '.git') (Join-Path $Source 'work') (Join-Path $Source 'dist')
    if ($LASTEXITCODE -ge 8) {
        throw "スクリプトをコピーできませんでした: $copy"
    }
    . (Join-Path $Repo 'xampp-update-common.ps1')

    if (@($config.Steps) -contains 'GuiUpdate') {
        # 画面を確かめるときは、Apache などが初めて待ち受けたときの Windows ファイアウォールの問い合わせ
        # （「アクセスを許可しますか？」）がセットアップの画面の前に出ないようにする（このサンドボックスの中だけ）
        try {
            Set-NetFirewallProfile -Profile Domain, Private, Public -NotifyOnListen False -ErrorAction Stop
        } catch {
            Write-Log "Windows ファイアウォールの問い合わせを止められませんでした: $($_.Exception.Message)"
        }
    }

    foreach ($step in @($config.Steps)) {
        Write-Log "== $step"
        switch ($step) {
            'VcCheck' { Step-VcCheck }
            'VcRedist' { Step-VcRedist }
            'Official' { Step-Official }
            'Export' { Step-Export }
            'Observe' { Step-Observe }
            'OldPhp' { Step-OldPhp }
            'BaseSetup' { Step-BaseSetup }
            'OfficialZip' { Step-OfficialZip }
            'RefuseSetup' { Step-RefuseSetup }
            'Update' { Step-Update }
            'GuiUpdate' { Step-GuiUpdate }
            'InstallerTest' { Step-InstallerTest }
            default { throw "知らない手順です: $step" }
        }
    }
} catch {
    Add-StepResult '実行' $false $_.Exception.Message
} finally {
    try {
        # Windows PowerShell 5.1 では、List を [pscustomobject] に入れると失敗するので、配列にしてから書き出す
        $json = ConvertTo-Json -InputObject @{ Results = $Results.ToArray() } -Depth 4
        [IO.File]::WriteAllText((Join-Path $Out 'result.json.tmp'), $json, $Utf8)
        Move-Item -LiteralPath (Join-Path $Out 'result.json.tmp') -Destination (Join-Path $Out 'result.json') -Force
        Write-Log '終了'
    } catch {
        Write-Log "結果を書き出せませんでした: $($_.Exception.Message)"
    } finally {
        # 結果を書けなくても、サンドボックスは必ず閉じる（ホスト側は、結果がないまま閉じたことを失敗として扱う）。
        # GitHub Actions では終了しない（ci-test.ps1 が結果を読む）
        if ($InSandbox -and -not ($config -and $config.KeepOpen)) {
            & shutdown.exe /s /t 0
        }
    }
}
