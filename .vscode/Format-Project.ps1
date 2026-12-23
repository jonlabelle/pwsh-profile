#Requires -Modules PSScriptAnalyzer
[CmdletBinding()]
param([switch]$Write)

# This script formats all PowerShell files in the project according to the
# VS Code PowerShell extension's formatting settings defined in ./.vscode/settings.json,
# and applies them using PSScriptAnalyzer's Invoke-Formatter.

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$module = Get-Module -Name PSScriptAnalyzer
$editor = Get-Content -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath 'settings.json') -Raw | ConvertFrom-Json
$preset = $editor.'powershell.codeFormatting.preset'

if ($preset -eq 'Custom') { $preset = '' }
$settingsDirectory = Join-Path -Path $module.ModuleBase -ChildPath 'Settings'
$settings = Import-PowerShellDataFile -Path (Join-Path -Path $settingsDirectory -ChildPath "CodeFormatting$preset.psd1")

# Invoke-Formatter does not read the PowerShell extension's workspace settings,
# but we can grab them ourselves and apply them to the rules.
$rules = $settings.Rules
$rules.PSAlignAssignmentStatement.CheckHashtable = $editor.'powershell.codeFormatting.alignPropertyValuePairs'
$rules.PSUseConsistentWhitespace.CheckInnerBrace = $editor.'powershell.codeFormatting.whitespaceInsideBrace'
$rules.PSUseConsistentWhitespace.CheckOperator = $editor.'powershell.codeFormatting.whitespaceAroundOperator'
$rules.PSUseConsistentWhitespace.IgnoreAssignmentOperatorInsideHashTable = $editor.'powershell.codeFormatting.alignPropertyValuePairs'
$rules.PSUseConsistentWhitespace.CheckPipeForRedundantWhitespace = $editor.'powershell.codeFormatting.trimWhitespaceAroundPipe'
$rules.PSUseConsistentWhitespace.CheckParameter = $editor.'powershell.codeFormatting.whitespaceBetweenParameters'
$rules.PSUseConsistentIndentation.PipelineIndentation = $editor.'powershell.codeFormatting.pipelineIndentationStyle'
$rules.PSUseCorrectCasing.Enable = $editor.'powershell.codeFormatting.useCorrectCasing'
$settings.IncludeRules += 'PSAvoidUsingCmdletAliases', 'PSAvoidUsingDoubleQuotesForConstantString'
$rules.PSAvoidUsingCmdletAliases = @{ Enable = $editor.'powershell.codeFormatting.autoCorrectAliases' }
$rules.PSAvoidUsingDoubleQuotesForConstantString = @{ Enable = $editor.'powershell.codeFormatting.useConstantStrings' }

if (-not $preset)
{
    $rules.PSPlaceOpenBrace.OnSameLine = $editor.'powershell.codeFormatting.openBraceOnSameLine'
}

$paths = git -C $root ls-files -z --cached --others --exclude-standard -- ':(icase)*.ps1' ':(icase)*.psm1' ':(icase)*.psd1'
if ($LASTEXITCODE -ne 0)
{
    throw 'Git could not enumerate the project files.'
}

$changes = 0
foreach ($relativePath in (($paths -join "`n").Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)))
{
    $path = Join-Path -Path $root -ChildPath $relativePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path -Force).LinkType)
    {
        continue
    }

    # Detect a BOM when present; keep BOM-less UTF-8 files BOM-less on write.
    $reader = [IO.StreamReader]::new($path, [Text.UTF8Encoding]::new($false, $true), $true)
    try
    {
        $source = $reader.ReadToEnd()
        $encoding = $reader.CurrentEncoding
    }
    finally
    {
        $reader.Dispose()
    }
    if ($source.Length -eq 0)
    {
        continue
    }

    $settings.Rules.PSUseConsistentIndentation.IndentationSize = if ($path -like '*.psd1') { 2 } else { 4 }
    try
    {
        $formatted = Invoke-Formatter -ScriptDefinition $source -Settings $settings
    }
    catch
    {
        throw "Cannot format '$relativePath': $_"
    }
    if ($null -eq $formatted)
    {
        throw "The formatter returned no text for '$relativePath'."
    }
    if ([string]::Equals($source, $formatted, [StringComparison]::Ordinal))
    {
        continue
    }

    $changes++
    if ($Write)
    {
        [IO.File]::WriteAllText($path, $formatted, $encoding)
        Write-Output "Formatted: $relativePath"
    }
    else
    {
        Write-Output "Needs formatting: $relativePath"
    }
}

if ($changes -gt 0 -and -not $Write)
{
    Write-Output "$changes file(s) need formatting."
    exit 1
}

Write-Output "Formatting complete. $changes file(s) changed."
