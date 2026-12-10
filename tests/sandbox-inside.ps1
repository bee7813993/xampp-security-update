<#
    tests\sandbox-test.ps1 が Windows サンドボックスの中で実行するスクリプトです（この PC で直接は実行しません）。
    C:\host\out\config.json の手順を順に実行して結果を C:\host\out に書き出し、最後にサンドボックスの Windows を終了します。
#>
param(
    [string]$Out = 'C:\host\out'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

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

function Step-Update {
    $arguments = @('-XamppDir', $Xampp, '-ApplyUpdate', '-WorkDir', 'C:\work\smoke-update') + @(ConvertTo-ArgumentList $config.UpdateArgs)
    $result = Invoke-PsScript (Join-Path $Repo 'tests\smoke-test.ps1') $arguments (Join-Path $Out 'smoke-update.txt')
    Add-StepResult 'Update' ($result.ExitCode -eq 0) ('smoke-test.ps1 -ApplyUpdate の終了コード {0}、{1}（smoke-update.txt）' -f $result.ExitCode, $result.Summary)
}

function Step-InstallerTest {
    $arguments = @('-Setup', $config.Setup) + @(ConvertTo-ArgumentList $config.InstallerTestArgs)
    $result = Invoke-PsScript (Join-Path $Repo 'tests\installer-test.ps1') $arguments (Join-Path $Out 'installer-test.txt')
    Add-StepResult 'InstallerTest' ($result.ExitCode -eq 0) ('installer-test.ps1 の終了コード {0}、{1}（installer-test.txt）' -f $result.ExitCode, $result.Summary)
}

$config = $null
try {
    Write-Log 'サンドボックスで開始'
    $config = [IO.File]::ReadAllText((Join-Path $Out 'config.json')) | ConvertFrom-Json
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $admin = (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    Write-Log ('Windows {0}、ユーザー {1}、管理者として実行: {2}、コードページ {3}' -f [Environment]::OSVersion.Version, $identity.Name, $admin, [Console]::OutputEncoding.CodePage)

    # スクリプトの写しを書き込めるフォルダに移す（テストは repo の中に work フォルダを作るため）
    $copy = & robocopy.exe 'C:\host\repo' $Repo /E /R:1 /W:1 /NP /NFL /NDL /NJH /NJS
    if ($LASTEXITCODE -ge 8) {
        throw "スクリプトをコピーできませんでした: $copy"
    }
    . (Join-Path $Repo 'xampp-update-common.ps1')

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
            'Update' { Step-Update }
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
        # 結果を書けなくても、サンドボックスは必ず閉じる（ホスト側は、結果がないまま閉じたことを失敗として扱う）
        if (-not ($config -and $config.KeepOpen)) {
            & shutdown.exe /s /t 0
        }
    }
}
