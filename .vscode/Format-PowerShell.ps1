<#
.SYNOPSIS
    Checks or applies formatting to PowerShell files.

.DESCRIPTION
    Uses PSScriptAnalyzer's Invoke-Formatter with the PowerShell formatting
    settings in .vscode/settings.json. By default, the script checks tracked
    and non-ignored untracked .ps1, .psm1, and .psd1 files across the project.

    Check mode reports files that need formatting and exits with code 1 when
    it finds formatting differences.

.PARAMETER Write
    Applies formatting changes in place and preserves each file's detected encoding.

.PARAMETER LiteralPath
    Used to format a single PowerShell file.
    Relative paths are resolved from the current directory.
    Wildcard characters are treated literally.

.EXAMPLE
    pwsh -NoProfile -File ./.vscode/Format-PowerShell.ps1

    Lists project files that need formatting.

.EXAMPLE
    pwsh -NoProfile -File ./.vscode/Format-PowerShell.ps1 -Write

    Applies formatting changes across the project.

.EXAMPLE
    pwsh -NoProfile -File ./.vscode/Format-PowerShell.ps1 -LiteralPath './Functions/Utilities/Format-Byte.ps1'

    Checks the formatting of Format-Byte.ps1.

.EXAMPLE
    pwsh -NoProfile -File ./.vscode/Format-PowerShell.ps1 -Write -LiteralPath './PSScriptAnalyzerSettings.psd1'

    Applies formatting changes to PSScriptAnalyzerSettings.psd1.

.OUTPUTS
    System.String
    Status messages for files that need formatting or were formatted,
    followed by a summary.

.NOTES
    Requires PSScriptAnalyzer. Project mode also requires Git.
    Run the examples from the repository root.
#>

#Requires -Modules PSScriptAnalyzer

[CmdletBinding()]
param(
    # When specified, applies formatting changes in place.
    [switch]
    $Write,

    # Used to format a single PowerShell file.
    [ValidateNotNullOrEmpty()]
    [string]
    $LiteralPath
)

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

if ($LiteralPath)
{
    $paths = @($LiteralPath)
}
else
{
    $gitPaths = git -C $root ls-files -z --cached --others --exclude-standard -- ':(icase)*.ps1' ':(icase)*.psm1' ':(icase)*.psd1'
    if ($LASTEXITCODE -ne 0)
    {
        throw 'Git could not enumerate the project files.'
    }
    $paths = ($gitPaths -join "`n").Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)
}

$changes = 0
foreach ($displayPath in $paths)
{
    $path = if ($LiteralPath) { $displayPath } else { Join-Path -Path $root -ChildPath $displayPath }
    $file = if (Test-Path -LiteralPath $path -PathType Leaf) { Get-Item -LiteralPath $path -Force }
    if ($file -isnot [IO.FileInfo] -or $file.LinkType -or $file.Extension -notin '.ps1', '.psm1', '.psd1')
    {
        if ($LiteralPath)
        {
            throw "Cannot format '$displayPath'. Specify an existing regular .ps1, .psm1, or .psd1 file."
        }
        continue
    }

    # Detect a BOM when present; keep BOM-less UTF-8 files BOM-less on write.
    $reader = [IO.StreamReader]::new($file.FullName, [Text.UTF8Encoding]::new($false, $true), $true)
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

    $settings.Rules.PSUseConsistentIndentation.IndentationSize = if ($file.Extension -eq '.psd1') { 2 } else { 4 }
    try
    {
        $formatted = Invoke-Formatter -ScriptDefinition $source -Settings $settings
    }
    catch
    {
        throw "Cannot format '$displayPath': $_"
    }
    if ($null -eq $formatted)
    {
        throw "The formatter returned no text for '$displayPath'."
    }
    if ([string]::Equals($source, $formatted, [StringComparison]::Ordinal))
    {
        continue
    }

    $changes++
    if ($Write)
    {
        [IO.File]::WriteAllText($file.FullName, $formatted, $encoding)
        Write-Output "Formatted: $displayPath"
    }
    else
    {
        Write-Output "Needs formatting: $displayPath"
    }
}

if ($changes -eq 0)
{
    if ($Write)
    {
        Write-Output 'No formatting changes needed.'
    }
    else
    {
        Write-Output 'Formatting check passed. No files need formatting.'
    }
}
elseif ($Write)
{
    Write-Output "Files formatted: $changes"
}
else
{
    Write-Output "Formatting check complete. Files needing formatting: $changes"
    exit 1
}
