<#
    更新スクリプト（update-xampp-*.ps1）に書いてある、入れ替え先の部品の版（以下「ピン」）を読みます。
    スクリプトは実行せず、PowerShell の構文木から値を取り出します。tests と tools から読み込んで使います。

    ピンを書き換えるのは tools\release-common.ps1 の Set-PinValue です。
#>

# もとにする公式の XAMPP。Official は、公式の配布物に入っている部品の版（README とリリースノートの表、試験に使う）。
# PhpSupportEnd は php.net による PHP の系列のセキュリティサポートの期限。新しい版から順に書き、先に書いたものを先に表示する。
# Recommended を付けたものが、インストーラーのおすすめ
$XamppBases = [ordered]@{
    '8.6.0'  = @{
        PhpSeries     = '8.6'
        PhpSupportEnd = '2030-12-31'
        MariaDbSeries = '10.11'
        Official      = [ordered]@{
            Php = '8.6.0'; Apache = '2.4.72'; OpenSsl = '3.5.10'; MariaDb = '10.11.20'; PhpMyAdmin = '5.2.3'; ArchiveTar = '1.4.0'; CaBundle = '2026-11-05'
        }
        # 公式はインストーラーだけを配布している（Apache Friends が公開している MD5 は 4411462d4294bca82f55a9e206624180、
        # SHA-1 は 88e800affd9096e24095d5cde1a6baf0fcbc54c3）
        Download      = @{
            File   = 'xampp-windows-x64-8.6.0-2-VS18-installer.exe'
            Sha256 = '7224D4D9A38B296D668A306E4C26C4D045CF9D24C32B5AC9ACE4FAD57EBFDC1F'
            Urls   = @('https://downloads.sourceforge.net/project/xampp/XAMPP%20Windows/8.6.0/xampp-windows-x64-8.6.0-2-VS18-installer.exe')
        }
    }
    '8.5.13' = @{
        Recommended   = $true
        PhpSeries     = '8.5'
        PhpSupportEnd = '2029-12-31'
        MariaDbSeries = '10.11'
        Official      = [ordered]@{
            Php = '8.5.13'; Apache = '2.4.71'; OpenSsl = '3.5.9'; MariaDb = '10.11.19'; PhpMyAdmin = '5.2.3'; ArchiveTar = '1.4.0'; CaBundle = '2026-11-05'
        }
        # 公式はインストーラーだけを配布している（SourceForge が公開している MD5 は b88f4fd2d775effe560a75957fd41502）
        Download      = @{
            File   = 'xampp-windows-x64-8.5.13-0-VS17-installer.exe'
            Sha256 = 'C23B29639715D3A9800DC86B0274F6CACC4B5114556F474A84F42D4CBBA7E640'
            Urls   = @('https://downloads.sourceforge.net/project/xampp/XAMPP%20Windows/8.5.13/xampp-windows-x64-8.5.13-0-VS17-installer.exe')
        }
        # Apache Friends の作り直し版（インストーラーのファイル名の末尾の番号）。ReviewedBuild までは確かめ済みで、自動リリースは
        # これより新しい作り直しを Issue で知らせる。Rebuild は、作り直し版の XAMPP からの更新の確認（tests\ci-test.ps1 の
        # rebuilt-8.5.13）に使う（Apache Friends が公開している MD5 は 79e5baf44dfb4de1ddfe085281e722e3、
        # SHA-1 は 30907be34cc01579f5fb1d7f50c428a7d64cb354）
        ReviewedBuild = 2
        Rebuild       = @{
            File   = 'xampp-windows-x64-8.5.13-2-VS17-installer.exe'
            Sha256 = 'DD0DDDAC577A2BB9A3A0BBEADC3D52A64B5C822F2662F339C067451B5EF898A3'
            Urls   = @('https://downloads.sourceforge.net/project/xampp/XAMPP%20Windows/8.5.13/xampp-windows-x64-8.5.13-2-VS17-installer.exe')
        }
    }
    '8.2.12' = @{
        PhpSeries     = '8.2'
        PhpSupportEnd = '2026-12-31'
        MariaDbSeries = '11.4'
        Official      = [ordered]@{
            Php = '8.2.12'; Apache = '2.4.58'; OpenSsl = '3.1.3'; MariaDb = '10.4.32'; PhpMyAdmin = '5.2.1'; ArchiveTar = '1.4.0'; CaBundle = '2022-04-26'
        }
        # build-package.ps1 の $Bases と同じもの（SourceForge が公開している MD5 は 1ff00bb5ee8466b4bbb8cb1c4ca51dfa）
        Download      = @{
            File   = 'xampp-windows-x64-8.2.12-0-VS16.zip'
            Sha256 = '5f925bdb474d1daec61461ce76649b2464e446f95342254248369a3043066108'
            Urls   = @('https://downloads.sourceforge.net/project/xampp/XAMPP%20Windows/8.2.12/xampp-windows-x64-8.2.12-0-VS16.zip')
        }
    }
}

# インストーラーのおすすめ（$XamppBases の Recommended。なければ先頭のもの）
function Get-RecommendedBase {
    foreach ($base in $XamppBases.Keys) {
        if ($XamppBases[$base].ContainsKey('Recommended') -and $XamppBases[$base].Recommended) {
            return $base
        }
    }
    return @($XamppBases.Keys)[0]
}

# ピンの置き場所（スクリプトと、その中の変数）
$PinSources = [ordered]@{
    Php        = @{ Script = 'update-xampp-php.ps1'; Variable = 'Releases' }
    PhpFixed   = @{ Script = 'update-xampp-php.ps1'; Variable = 'FixedVersions' }
    ArchiveTar = @{ Script = 'update-xampp-php.ps1'; Variable = 'ArchiveTar' }
    CaBundle   = @{ Script = 'update-xampp-php.ps1'; Variable = 'CaBundle' }
    Apache     = @{ Script = 'update-xampp-apache.ps1'; Variable = 'Release' }
    MariaDb    = @{ Script = 'update-xampp-mariadb.ps1'; Variable = 'Releases' }
    PhpMyAdmin = @{ Script = 'update-xampp-phpmyadmin.ps1'; Variable = 'Release' }
}

# スクリプトを読んで構文木にする。Text は BOM を除いた本文（構文木の位置はこの本文の位置）
function Read-ScriptAst([string]$Path) {
    $text = [IO.File]::ReadAllText($Path)
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        throw ('{0} を読めません: {1}' -f (Split-Path -Leaf $Path), $errors[0].Message)
    }
    return [pscustomobject]@{ Path = $Path; Text = $text; Ast = $ast }
}

# スクリプトの一番外側の「$Variable = @{ ... }」のハッシュテーブル（関数の中は見ない）
function Find-PinHashtable($Ast, [string]$Variable) {
    $found = @($Ast.FindAll({
        param($node)
        ($node -is [System.Management.Automation.Language.AssignmentStatementAst]) -and
        ($node.Left -is [System.Management.Automation.Language.VariableExpressionAst]) -and
        ($node.Left.VariablePath.UserPath -eq $Variable)
    }, $false) | ForEach-Object {
        $right = Get-PinValueAst $_.Right
        if ($right -is [System.Management.Automation.Language.HashtableAst]) {
            $right
        }
    })
    if ($found.Count -ne 1) {
        throw "`$$Variable = @{ ... } が $($found.Count) か所あります（1 か所のはず）。"
    }
    return $found[0]
}

# ハッシュテーブルの値の構文木を、文字列、文字列の配列、順序付きのハッシュテーブルにする（それ以外は $null）
function Get-PinValueAst($Statement) {
    $node = $Statement
    if ($node -is [System.Management.Automation.Language.PipelineAst]) {
        $node = $node.GetPureExpression()
    }
    if ($node -is [System.Management.Automation.Language.CommandExpressionAst]) {
        $node = $node.Expression
    }
    return $node
}

function ConvertFrom-PinAst($Node) {
    if ($null -eq $Node) {
        return $null
    }
    if ($Node -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Node.Value
    }
    if ($Node -is [System.Management.Automation.Language.HashtableAst]) {
        $result = [ordered]@{}
        foreach ($pair in $Node.KeyValuePairs) {
            $result[[string]$pair.Item1.Value] = ConvertFrom-PinAst (Get-PinValueAst $pair.Item2)
        }
        return $result
    }
    if ($Node -is [System.Management.Automation.Language.ArrayExpressionAst]) {
        $items = @()
        foreach ($statement in $Node.SubExpression.Statements) {
            $value = Get-PinValueAst $statement
            if ($value -is [System.Management.Automation.Language.ArrayLiteralAst]) {
                foreach ($element in $value.Elements) {
                    $items += ,(ConvertFrom-PinAst $element)
                }
            } else {
                $items += ,(ConvertFrom-PinAst $value)
            }
        }
        return ,$items
    }
    if ($Node -is [System.Management.Automation.Language.ArrayLiteralAst]) {
        return ,@($Node.Elements | ForEach-Object { ConvertFrom-PinAst $_ })
    }
    return $null
}

# ハッシュテーブルの $Keys の順にたどった値の構文木
function Find-PinNode($Hashtable, [string[]]$Keys) {
    $node = $Hashtable
    foreach ($key in $Keys) {
        if ($node -isnot [System.Management.Automation.Language.HashtableAst]) {
            throw "ピン $($Keys -join '/') をたどれません（$key の手前がハッシュテーブルではありません）。"
        }
        $pair = @($node.KeyValuePairs | Where-Object { [string]$_.Item1.Value -eq $key })
        if ($pair.Count -ne 1) {
            throw "ピン $($Keys -join '/') の $key が $($pair.Count) か所あります（1 か所のはず）。"
        }
        $node = Get-PinValueAst $pair[0].Item2
    }
    return $node
}

# リポジトリの更新スクリプトのピンをすべて読む
function Get-XamppPins([string]$RepoRoot) {
    $scripts = @{}
    $pins = [ordered]@{}
    foreach ($name in $PinSources.Keys) {
        $source = $PinSources[$name]
        if (-not $scripts.ContainsKey($source.Script)) {
            $scripts[$source.Script] = Read-ScriptAst (Join-Path $RepoRoot $source.Script)
        }
        $pins[$name] = ConvertFrom-PinAst (Find-PinHashtable $scripts[$source.Script].Ast $source.Variable)
    }
    return $pins
}

# インストーラーのファイル名（build-installer.ps1 と同じ決め方）
function Get-SetupFileName([string]$Base, $Pins) {
    $info = $XamppBases[$Base]
    return 'xampp-{0}-php{1}-apache{2}-mariadb{3}-setup.exe' -f $Base, $Pins.Php[$info.PhpSeries].Version, $Pins.Apache.Version, $Pins.MariaDb[$info.MariaDbSeries].Version
}

# $Base の XAMPP をもとにしたもの（インストーラーで入れたもの、更新スクリプトで更新したもの）に入っているはずの版。
# 試験（tests\installer-test.ps1、tests\smoke-test.ps1）の期待する版の既定値に使う
function Get-ExpectedVersion([string]$RepoRoot, [string]$Base) {
    if (-not $XamppBases.Contains($Base)) {
        throw "もとにする XAMPP の版が分かりません: $Base（$($XamppBases.Keys -join ' / ')）"
    }
    $info = $XamppBases[$Base]
    $pins = Get-XamppPins $RepoRoot
    return [pscustomobject]@{
        Php            = $pins.Php[$info.PhpSeries].Version
        Apache         = $pins.Apache.Version
        OpenSsl        = $pins.Apache.OpenSsl
        MariaDb        = $pins.MariaDb[$info.MariaDbSeries].Version
        PhpMyAdmin     = $pins.PhpMyAdmin.Version
        ArchiveTar     = $pins.ArchiveTar.Version
        CaBundle       = $pins.CaBundle.Version
        CaBundleSha256 = $pins.CaBundle.Sha256
    }
}
