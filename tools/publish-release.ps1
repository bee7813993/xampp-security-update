<#
.SYNOPSIS
    自動リリースの最後の段階: ビルドと確認に合格したものを、リリースとして公開します（-Mode dry-run では下書きまで）。

.DESCRIPTION
    -Mode auto:
      1. すべての確認（tests\ci-test.ps1 の summary.json）が合格していることを確かめる
      2. main が、ビルドした commit（-Sha）の手前から進んでいないことを確かめる
      3. Apache のミラーのリリースがまだなければ作る（更新スクリプトが Apache Lounge から取得できないときに使う）
      4. main を -Sha まで進める（ブランチで commit した場合）
      5. リリースを公開して Latest にし、アップロードしたファイルの SHA-256 を確かめる
      6. 前のリリースの先頭に、新しいリリースへの案内を足す
      7. 作業用のブランチを消し、自動リリースの失敗の Issue が開いていれば閉じる
    -Mode dry-run:
      リリースを下書きで作るだけです（main、ミラー、前のリリースは変えません）。

.PARAMETER ReleaseDir
    tools\build-release.ps1 が作ったフォルダ（build-info.json を含む）。

.PARAMETER TestDir
    tests\ci-test.ps1 の結果のフォルダ（中の */summary.json を読む）。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('auto', 'dry-run')]
    [string]$Mode,
    [Parameter(Mandatory = $true)]
    [string]$Tag,
    [Parameter(Mandatory = $true)]
    [string]$Sha,
    [Parameter(Mandatory = $true)]
    [string]$Title,
    [string]$Branch,
    [string]$PreviousTag,
    [Parameter(Mandatory = $true)]
    [string]$ReleaseDir,
    [Parameter(Mandatory = $true)]
    [string]$TestDir
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'release-common.ps1')

# このリリースに入れる、前のリリースからの commit（自動リリースが作った commit とマージを除く）
function Get-ReleaseCommit([string]$From, [string]$To) {
    if (-not $From) {
        return @()
    }
    $log = Invoke-Git @('log', '--no-merges', '--format=%an%x09%s', "$From..$To")
    return @($log -split "`n" | Where-Object { $_ } | ForEach-Object {
        $parts = $_ -split "`t", 2
        if ($parts[0] -ne 'github-actions[bot]') {
            $parts[1]
        }
    })
}

function Assert-ReleaseAsset([string]$Repository, [string]$ReleaseTag, [object[]]$Files, [string]$Dir) {
    $json = Invoke-Gh @('release', 'view', $ReleaseTag, '--repo', $Repository, '--json', 'assets')
    $assets = @(($json | ConvertFrom-Json).assets)
    foreach ($file in $Files) {
        $path = Join-Path $Dir $file.Name
        $asset = @($assets | Where-Object { $_.name -eq $file.Name })
        if ($asset.Count -ne 1) {
            throw "リリース $ReleaseTag に $($file.Name) がありません。"
        }
        if ([long]$asset[0].size -ne (Get-Item -LiteralPath $path).Length) {
            throw "リリース $ReleaseTag の $($file.Name) の大きさが違います。"
        }
        $digest = [string]$asset[0].digest
        if ($digest -and $digest -ne ('sha256:' + (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant())) {
            throw "リリース $ReleaseTag の $($file.Name) の SHA-256 が違います。"
        }
    }
}

try {
    $repository = Get-Repository
    $info = [IO.File]::ReadAllText((Join-Path $ReleaseDir 'build-info.json')) | ConvertFrom-Json
    if ($info.Tag -ne $Tag -or $info.Commit -ne $Sha) {
        throw "ビルドしたもの（$($info.Tag)、$($info.Commit)）が、公開するもの（$Tag、$Sha）と違います。"
    }
    $files = @($info.Files)

    Write-Step '確認の結果'
    $tests = @()
    foreach ($file in @(Get-ChildItem -LiteralPath $TestDir -Recurse -Filter 'summary.json' -File)) {
        $tests += [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json
    }
    # もとにする版ごとの確認（新しく入れる、公式の XAMPP の更新、更新スクリプト）と、作り直し版からの更新（tools\pins.ps1 の
    # Rebuild があるもの）、前のリリースからの更新（前のリリースにその版がなければ、省略したことが書かれている）
    $expected = @()
    foreach ($base in $XamppBases.Keys) {
        $expected += "new-$base", "official-$base", "scripts-$base"
        if ($XamppBases[$base].ContainsKey('Rebuild')) {
            $expected += "rebuilt-$base"
        }
        if ($PreviousTag) {
            $expected += "previous-$base"
        }
    }
    foreach ($name in $expected) {
        $found = @($tests | Where-Object { $_.Scenario -eq $name })
        if ($found.Count -ne 1 -or -not $found[0].Ok) {
            throw "確認 $name に合格していません。"
        }
        if ($found[0].PSObject.Properties['Skipped'] -and $found[0].Skipped) {
            Write-Info "$($name): 省略（$($found[0].Reason)）"
        } else {
            Write-Info "$($name): 合格"
        }
    }

    $pins = Get-PinsAtRef $Sha
    $previousPins = $null
    if ($PreviousTag) {
        $previousPins = Get-PinsAtRef $PreviousTag
    }
    $notes = New-ReleaseNotes -Pins $pins -PreviousPins $previousPins -PreviousTag $PreviousTag -Tag $Tag -Repository $repository `
        -Files $files -Tests $tests -Commits (Get-ReleaseCommit $PreviousTag $Sha) -RunnerOs $info.RunnerOs
    # 前のリリースへの案内に書く、変わった部品（タイトルの「（自動作成）」は付けない）
    $changeSummary = $Title
    if ($previousPins) {
        $changeTitle = Get-ChangeTitle (Compare-Pins $previousPins $pins)
        if ($changeTitle) {
            $changeSummary = "$changeTitle への更新"
        }
    }
    $notesFile = Join-Path $ReleaseDir 'release-notes.md'
    Write-Utf8File $notesFile $notes
    Add-StepSummary ("### リリースノート（$Tag）`n`n" + $notes)
    $assets = @($files | ForEach-Object { Join-Path $ReleaseDir $_.Name })

    if ($Mode -eq 'dry-run') {
        Write-Step "下書きのリリースを作る: $Tag"
        $url = Invoke-Gh (@('release', 'create', $Tag, '--repo', $repository, '--draft', '--title', $Title, '--notes-file', $notesFile, '--target', $Sha) + $assets)
        Assert-ReleaseAsset $repository $Tag $files $ReleaseDir
        Write-Info "下書き: $($url.Trim())"
        if ($info.NeedMirror) {
            Write-Info "公開するときは、Apache のミラー（$($info.MirrorTag)）も作ります。"
        }
        if ($PreviousTag) {
            Write-Info "公開するときは、$PreviousTag の先頭に次の案内を足します:"
            Write-Info (Get-SupersededNote $Tag $repository $changeSummary)
        }
        Add-StepSummary "下書きのリリース: $($url.Trim())"
        exit 0
    }

    Write-Step 'main が進んでいないことを確かめる'
    Invoke-Git @('fetch', '--quiet', 'origin', 'main') | Out-Null
    $main = (Invoke-Git @('rev-parse', 'origin/main')).Trim()
    $ancestor = Invoke-Native 'git' @('-C', $RepoRoot, 'merge-base', '--is-ancestor', $main, $Sha)
    if ($ancestor.ExitCode -ne 0) {
        throw "ビルドしている間に main が進みました（main は $main）。次の自動リリースで作り直します。"
    }

    if ($info.NeedMirror) {
        $mirrorTag = $info.MirrorTag
        $exists = Invoke-Native 'gh' @('release', 'view', $mirrorTag, '--repo', $repository, '--json', 'tagName')
        if ($exists.ExitCode -ne 0) {
            Write-Step "Apache のミラーを作る: $mirrorTag"
            $mirrorDir = Join-Path $ReleaseDir 'mirror'
            $mirrorFiles = @(Get-ChildItem -LiteralPath $mirrorDir -File | ForEach-Object { $_.FullName })
            if ((Get-FileHash -LiteralPath (Join-Path $mirrorDir $pins.Apache.File) -Algorithm SHA256).Hash -ne $pins.Apache.Sha256) {
                throw 'ミラーに置く Apache の zip の SHA-256 が、ピンと違います。'
            }
            $mirrorNotes = Join-Path $ReleaseDir 'mirror-notes.md'
            Write-Utf8File $mirrorNotes (Get-MirrorNotes $pins)
            Invoke-Gh (@('release', 'create', $mirrorTag, '--repo', $repository, '--title', (Get-MirrorTitle $pins), '--notes-file', $mirrorNotes, '--target', $Sha, '--latest=false') + $mirrorFiles) | Out-Null
        }
    }

    if ($Branch) {
        Write-Step "main を $Sha まで進める"
        Invoke-Git @('push', 'origin', "$($Sha):refs/heads/main") | Out-Null
    }

    Write-Step "リリースを公開する: $Tag"
    $url = Invoke-Gh (@('release', 'create', $Tag, '--repo', $repository, '--title', $Title, '--notes-file', $notesFile, '--target', $Sha, '--latest') + $assets)
    Assert-ReleaseAsset $repository $Tag $files $ReleaseDir
    Write-Info $url.Trim()

    if ($PreviousTag) {
        Write-Step "前のリリース（$PreviousTag）に案内を足す"
        try {
            $body = (Invoke-Gh @('release', 'view', $PreviousTag, '--repo', $repository, '--json', 'body') | ConvertFrom-Json).body
            if (-not $body.Contains("/releases/tag/$Tag)")) {
                $bodyFile = Join-Path $ReleaseDir 'previous-notes.md'
                Write-Utf8File $bodyFile ((Get-SupersededNote $Tag $repository $changeSummary) + $body)
                Invoke-Gh @('release', 'edit', $PreviousTag, '--repo', $repository, '--notes-file', $bodyFile) | Out-Null
            }
        } catch {
            # 新しいリリースは公開済みなので、ここでは止めずに知らせるだけにする
            Write-Note "前のリリースに案内を足せませんでした: $($_.Exception.Message)"
            Add-StepSummary "前のリリース（$PreviousTag）に、新しいリリースへの案内を足せませんでした。"
        }
    }

    if ($Branch) {
        $deleted = Invoke-Native 'git' @('-C', $RepoRoot, 'push', 'origin', '--delete', $Branch)
        if ($deleted.ExitCode -ne 0) {
            Write-Note "ブランチ $Branch を消せませんでした: $($deleted.Output.Trim())"
        }
    }
    # 公開したあとの片付けなので、失敗してもリリースは公開済みとして扱う
    try {
        foreach ($issue in @(Get-AutoIssue $repository 'open' | Where-Object { $_.title -eq $FailureIssueTitle })) {
            Add-IssueComment $repository $issue.number "自動リリースが $Tag を公開しました。" -Close
        }
    } catch {
        Write-Note "自動リリースの失敗の Issue を閉じられませんでした: $($_.Exception.Message)"
    }
    Add-StepSummary "公開したリリース: $($url.Trim())"
    Write-Host "公開しました: $($url.Trim())" -ForegroundColor Green
    exit 0
} catch {
    Write-Host ''
    Write-Host "[エラー] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    exit 1
}
