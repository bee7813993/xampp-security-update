<#
.SYNOPSIS
    自動リリースの最初の段階: 上流の新しい版を調べ、自動で入れ替えてよいものをピンと README に書き、リリースを作るかを決めます。

.DESCRIPTION
    1. 上流（php.net、Apache Lounge、MariaDB、phpMyAdmin、curl.se、PEAR、Apache Friends）の最新版を調べる
    2. 自動で入れ替えてよいもの（同じ系列の新しい版で、公開から -MinAgeHours たったもの）を確かめてから、
       更新スクリプトのピンと README の版を書き換える。人が確かめるものは、auto-release ラベルの Issue で知らせる
    3. 書き換えたあとのピンが、公開されている最新のリリースと違えば、リリースを作る（-Mode auto では公開まで）。
       -Mode dry-run では、違いがなくても下書きのリリースまで作る（ワークフローの確かめ）。
       書き換えたものは auto-release/<タグ> ブランチに commit して push する（後の段階は、その commit でビルドする）
    4. 後の段階に渡す値を、GitHub Actions のステップの出力（build、sha、tag、branch、previous、title、mode）に書く

    -Local を付けると、Issue を作らず、commit と push もしません（この PC で試すとき。ピンと README は書き換えます）。

.PARAMETER MinAgeHours
    上流で公開されてから、自動で入れ替えるまで待つ時間（時間）。0 なら待ちません。ここの既定値は、リポジトリ変数
    AUTO_RELEASE_MIN_AGE_HOURS も、手で動かしたときの入力もない場合に使われます。

.EXAMPLE
    .\tools\ci-check.ps1 -Mode dry-run -Local
#>
[CmdletBinding()]
param(
    [ValidateSet('auto', 'dry-run', 'rebuild')]
    [string]$Mode = 'auto',
    [ValidateRange(0, [int]::MaxValue)]
    [int]$MinAgeHours = 24,
    [string]$DownloadDir,
    [string]$PlanFile,
    [switch]$Local
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'release-common.ps1')
if (-not $DownloadDir) { $DownloadDir = Join-Path $RepoRoot 'downloads' }
if (-not $PlanFile) { $PlanFile = Join-Path $RepoRoot 'work\plan.json' }

$CheckedSources = @('php.net', 'Apache Lounge', 'MariaDB', 'phpMyAdmin', 'curl.se', 'PEAR', 'Apache Friends', 'php.net（サポート期限）')
$BotName = 'github-actions[bot]'
$BotEmail = '41898282+github-actions[bot]@users.noreply.github.com'

function Write-PlanSummary($Pins, $Upstream, $Plan) {
    $rows = @('| 部品 | このリポジトリ | 上流の最新版 |', '| --- | --- | --- |')
    foreach ($series in $Pins.Php.Keys) {
        $u = $Upstream.Php[$series]
        $rows += '| PHP {0} 系 | {1} | {2} |' -f $series, $Pins.Php[$series].Version, $(if ($u -and -not $u.Missing) { $u.Version } else { '（不明）' })
    }
    $rows += '| Apache | {0} | {1} |' -f $Pins.Apache.File, $(if ($Upstream.Apache -and -not $Upstream.Apache.Missing) { $Upstream.Apache.File } else { '（不明）' })
    foreach ($series in $Pins.MariaDb.Keys) {
        $u = $Upstream.MariaDb[$series]
        $rows += '| MariaDB {0} 系 | {1} | {2} |' -f $series, $Pins.MariaDb[$series].Version, $(if ($u -and -not $u.Missing) { $u.Version } else { '（不明）' })
    }
    $rows += '| phpMyAdmin | {0} | {1} |' -f $Pins.PhpMyAdmin.Version, $(if ($Upstream.PhpMyAdmin -and -not $Upstream.PhpMyAdmin.Missing) { $Upstream.PhpMyAdmin.Version } else { '（不明）' })
    $rows += '| CA バンドル | {0} | {1} |' -f $Pins.CaBundle.Version, $(if ($Upstream.CaBundle) { $Upstream.CaBundle.Version } else { '（不明）' })
    $rows += '| Archive_Tar | {0} | {1} |' -f $Pins.ArchiveTar.Version, $(if ($Upstream.ArchiveTar) { $Upstream.ArchiveTar.Version } else { '（不明）' })
    $lines = @('### 上流の新しい版', '') + $rows + @('')
    foreach ($item in @($Plan.Auto)) { $lines += "- 自動で入れ替える: $($item.Label) $($item.From) → $($item.To)" }
    foreach ($item in @($Plan.Waiting)) { $lines += "- 公開から $MinAgeHours 時間たつのを待つ: $($item.Label) $($item.To)（公開 $($item.Upstream.ReleasedAt)）" }
    foreach ($item in @($Plan.Manual)) { $lines += "- 人が確かめる: $($item.Title)" }
    foreach ($item in @($Plan.Errors)) { $lines += "- 調べられなかった: $($item.Source)（$($item.Message)）" }
    Add-StepSummary ($lines -join "`n")
    foreach ($line in $lines) {
        Write-Info $line
    }
}

try {
    $repository = Get-Repository
    $now = [DateTimeOffset]::UtcNow
    if ($Mode -eq 'auto' -and $env:GITHUB_REF -and $env:GITHUB_REF -ne 'refs/heads/main') {
        Write-Note "main 以外（$env:GITHUB_REF）では公開しないので、dry-run にします。"
        $Mode = 'dry-run'
    }
    Set-StepOutput 'mode' $Mode

    if (-not $Local -and $env:GITHUB_ACTIONS -eq 'true' -and $env:GITHUB_REF -eq 'refs/heads/main') {
        # 60 日間活動のないリポジトリでは定期実行が止まるので、実行のたびにこのワークフローを有効にし直す
        $enable = Invoke-Native 'gh' @('api', '-X', 'PUT', "repos/$repository/actions/workflows/auto-release.yml/enable")
        if ($enable.ExitCode -ne 0) {
            Write-Note "ワークフローを有効にし直せませんでした: $($enable.Output.Trim())"
        }
    }

    $latestTag = Get-LatestReleaseTag $repository
    Write-Step "公開されている最新のリリース: $latestTag"
    Set-StepOutput 'previous' $latestTag
    $pins = Get-XamppPins $RepoRoot
    if ((Update-ReadmeText ([IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'))) $pins) -ne [IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'))) {
        Write-Note 'README の版が更新スクリプトのピンと合っていません（.\tools\update-readme.ps1 で直せます）。'
    }

    if ($Mode -eq 'rebuild') {
        Write-Step '今の版のままビルドと確認をします（公開はしません）'
        Set-StepOutput 'build' 'true'
        Set-StepOutput 'sha' ((Invoke-Git @('rev-parse', 'HEAD')).Trim())
        Set-StepOutput 'tag' ('{0}-rebuild' -f (Get-NewReleaseTag $now))
        Set-StepOutput 'branch' ''
        Set-StepOutput 'title' '今の版のままのビルドと確認'
        exit 0
    }

    Write-Step '上流の新しい版を調べる'
    Write-Info "自動で入れ替えるのは、上流で公開されてから $MinAgeHours 時間たったもの"
    $upstream = Get-UpstreamState $pins $repository
    $plan = Get-UpdatePlan $pins $upstream $MinAgeHours $now
    $plan = Invoke-AutoUpdate $plan $RepoRoot $DownloadDir
    $newPins = Get-XamppPins $RepoRoot
    $readmeChanged = Update-Readme $RepoRoot $newPins
    Write-PlanSummary $pins $upstream $plan

    # Issue は main の実行だけで作る（ci/ のブランチで試すときは作らない）
    if (-not $Local -and $env:GITHUB_REF -eq 'refs/heads/main') {
        Sync-AutoIssue $repository $plan $CheckedSources
    }

    $changes = @()
    $previousPins = $null
    if ($latestTag) {
        $previousPins = Get-PinsAtRef $latestTag
        $changes = @(Compare-Pins $previousPins $newPins)
    }
    $plan['ReleaseChanges'] = $changes
    Write-Utf8File $PlanFile (ConvertTo-Json -InputObject $plan -Depth 8)

    if ($changes.Count -eq 0 -and $Mode -ne 'dry-run') {
        Write-Step '公開されている最新のリリースと同じ版なので、リリースは作りません'
        Set-StepOutput 'build' 'false'
        exit 0
    }

    $tag = Get-NewReleaseTag $now
    if ($Mode -eq 'dry-run') {
        # 下書きでもタグの名前を使うので、本番のリリースと重ならない名前にする
        $tag += '-dry-run'
    }
    if ($changes.Count -gt 0) {
        $title = (Get-ReleaseSummary $previousPins $newPins) + '（自動作成）'
    } else {
        $title = '部品の版の変わらないビルドと確認（dry-run）'
    }
    Write-Step "リリースを作ります: $tag（$title）"
    foreach ($change in $changes) {
        Write-Info "$($change.Label): $($change.From) → $($change.To)"
    }

    $branch = ''
    $status = (Invoke-Git @('status', '--porcelain', '--', 'update-xampp-*.ps1', 'README.md')).Trim()
    if ($status) {
        $branch = "auto-release/$tag"
        $applied = @($plan.Auto | ForEach-Object { '- {0}: {1} → {2}' -f $_.Label, $_.From, $_.To })
        # 件名は、この実行で入れ替えた部品から作る（前のリリースとの違いがなくても空にならないように）
        $autoChanges = @($plan.Auto | ForEach-Object { [pscustomobject]@{ Key = $_.Kind; Label = $_.Label; To = $_.To } })
        $message = @(
            ('feat: {0} に更新する（自動）' -f (Get-ChangeTitle $autoChanges))
            ''
            '上流で公開された新しい版に、更新スクリプトの入れ替え先（版、ファイル名、SHA-256、URL）と README の版を合わせました。'
            ''
        ) + $applied + @('', '自動リリース（.github/workflows/auto-release.yml）が作りました。')
        if (@($plan.Auto).Count -eq 0) {
            $message = @('docs: README の版を更新スクリプトに合わせる（自動）', '', '自動リリース（.github/workflows/auto-release.yml）が作りました。')
        }
        if ($Local) {
            Write-Note 'commit と push はしません（-Local）。'
            $message | ForEach-Object { Write-Info $_ }
        } else {
            $messageFile = Join-Path $RepoRoot 'work\commit-message.txt'
            Write-Utf8File $messageFile (($message -join "`n") + "`n")
            Invoke-Git @('config', 'user.name', $BotName) | Out-Null
            Invoke-Git @('config', 'user.email', $BotEmail) | Out-Null
            Invoke-Git @('checkout', '-B', $branch) | Out-Null
            Invoke-Git @('add', '--', 'update-xampp-php.ps1', 'update-xampp-apache.ps1', 'update-xampp-mariadb.ps1', 'update-xampp-phpmyadmin.ps1', 'README.md') | Out-Null
            Invoke-Git @('commit', '-F', $messageFile) | Out-Null
            Invoke-Git @('push', '--force', 'origin', "HEAD:refs/heads/$branch") | Out-Null
            Write-Info "commit して push しました: $branch"
        }
    } elseif ($readmeChanged) {
        throw 'README だけが変わりました（想定していない状態です）。'
    }

    Set-StepOutput 'build' 'true'
    Set-StepOutput 'sha' ((Invoke-Git @('rev-parse', 'HEAD')).Trim())
    Set-StepOutput 'tag' $tag
    Set-StepOutput 'branch' $branch
    Set-StepOutput 'title' $title
    exit 0
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    exit 1
}
