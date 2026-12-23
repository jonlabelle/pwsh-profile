# PowerShell Profile Codebase Instructions

Use only the sections relevant to the current task; treat examples as patterns, not mandatory boilerplate.

- Do NOT create summaries of work performed in Markdown files.
- Clean up temporary files created during any task.
- For temporary files created during tests, use system-level temp directories (e.g. `[System.IO.Path]::GetTempPath()`) instead of directories inside the repository, and always clean them up after use.

## Architecture Overview

This is a modern, **cross-platform PowerShell profile system** that provides utility functions for Windows, macOS, and Linux. Functions are auto-loaded via dot-sourcing from the `Functions/{Category}` directory.

**Core Structure:**

- `Microsoft.PowerShell_profile.ps1` - Main profile that dot-sources all functions
- `Functions/{Category}` - Individual functions (one per file)
- `PSScriptAnalyzerSettings.psd1` - Linting configuration
- `.github/workflows/ci.yml` - Cross-platform CI testing

## Cross-Platform Compatibility Requirements

**CRITICAL:** All code must be compatible with:

- PowerShell Desktop 5.1 (Windows only)
- PowerShell Core 6.2+ (Windows, macOS, Linux)

### Platform Detection Pattern

```powershell
if ($PSVersionTable.PSVersion.Major -lt 6)
{
    # PowerShell 5.1 - Windows only
    $script:IsWindowsPlatform = $true
}
else
{
    # PowerShell Core - use built-in variables
    $script:IsWindowsPlatform = $IsWindows
    $script:IsMacOSPlatform = $IsMacOS
    $script:IsLinuxPlatform = $IsLinux
}
```

### Variable Naming Conventions

- Use TitleCase for main function variables: `$OutputPath`, `$DnsResult`, `$Path`; or `-OutputPath`, `-DnsName`, `-Path`
- Use camelCase variables for internal logic: `$tempFile`, `$dnsEntries`, `$isValid`

### Cross-Platform Considerations

- **DNS Resolution:** Use `[System.Net.Dns]::GetHostAddresses()` instead of Windows-only `Resolve-DnsName`
- **File Paths:** Use `[System.IO.Path]::` methods for cross-platform compatibility
- **Join-Path Usage:** Always use named parameters `-Path` and `-ChildPath` for PowerShell 5.1 compatibility. Join one segment at a time when constructing paths from known directory and file names. Never use `-AdditionalChildPath` (not available in PS 5.1):

  ```powershell
  # CORRECT - Works in PS 5.1 and Core
  $fullPath = Join-Path -Path $baseDir -ChildPath 'subdir'
  $nestedPath = Join-Path -Path (Join-Path -Path $baseDir -ChildPath 'subdir') -ChildPath 'file.txt'

  # WRONG - Positional parameters (avoid for clarity)
  $fullPath = Join-Path $baseDir 'subdir'

  # WRONG - Not available in PowerShell 5.1
  $fullPath = Join-Path -Path $baseDir -ChildPath 'subdir' -AdditionalChildPath 'file.txt'
  ```

- **Path Resolution:** For arbitrary strings/variables (and to normalize to an absolute path without requiring the path to exist), including the `~` symbol:

  ```powershell
  # Inside advanced functions (with [CmdletBinding()]) - PREFERRED for PS 5.1 compatibility:
  $OutputPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)

  # In regular functions or scripts:
  $OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)

  # Note: Does NOT require the target to exist.
  # Note: Use $PSCmdlet version in advanced functions for better pipeline/PS 5.1 compatibility.
  ```

- **Network Testing:** Prefer .NET Socket classes over Windows-specific cmdlets
- **Admin Detection:** `Test-Admin` function only works on Windows

### Splatting and Parameter Attributes

- Use splatting for cmdlet calls with multiple parameters for readability
- Avoid backticks for line continuation; instead, use splatting or parentheses

### File Encoding for Unicode Characters

**CRITICAL for PowerShell 5.1 compatibility:**

PowerShell 5.1 requires UTF-8 with BOM (Byte Order Mark) to properly parse files containing Unicode characters such as:

- Box-drawing characters (═, ║, ╔, ╗, ╚, ╝, ┌, ┐, └, ┘, ├, ┤, ┬, ┴, ┼, │, ─)
- Block elements (█, ▓, ▒, ░, ▄, ▀, ▁, ▂, ▃, ▅, ▆, ▇)
- Special symbols (✓, ✗, ✖, •, ○, ●)

**Requirements:**

1. **All `.ps1` files with Unicode characters MUST be saved as UTF-8 with BOM**
2. **Use `[char]` notation for Unicode characters in code when possible:**

   ```powershell
   # GOOD - Works in both PS 5.1 and Core
   $sparkChars = @(' ', [char]0x2581, [char]0x2582, [char]0x2583, [char]0x2584, [char]0x2585, [char]0x2586, [char]0x2587, [char]0x2588)

   # PROBLEMATIC in PS 5.1 without BOM
   $sparkChars = @(' ', '▁', '▂', '▃', '▄', '▅', '▆', '▇', '█')
   ```

3. **Never use curly quotes in code** - always use straight quotes:
   - ❌ WRONG: `'string'` or `"string"` (curly quotes)
   - ✅ CORRECT: `'string'` or `"string"` (straight quotes)

**How to add UTF-8 BOM to a file:**

```powershell
$path = "path\to\file.ps1"
$content = Get-Content -Path $path -Raw -Encoding UTF8
$utf8WithBom = New-Object System.Text.UTF8Encoding $true
[System.IO.File]::WriteAllText($path, $content, $utf8WithBom)
```

Alternatively, use the [`Convert-LineEnding`](../Functions/Utilities/Convert-LineEnding.ps1) function which can convert encoding in a single command:

```powershell
Convert-LineEnding -Path "path\to\file.ps1" -Encoding UTF8BOM
```

**Testing for encoding issues:**

Always test functions in both PowerShell 5.1 and Core:

```powershell
# Test in PowerShell 5.1
powershell -NoProfile -File ".\Functions\Category\Function.ps1"

# Test in PowerShell Core
pwsh -NoProfile -File ".\Functions\Category\Function.ps1"
```

### Graphical Console Output

Use this convention only for functions that intentionally render a dashboard, graph, framed report, picker, or other rich console UI. Ordinary progress and one-line status messages are not theme targets.

[`Show-FileStorageMetrics`](../Functions/Utilities/Show-FileStorageMetrics.ps1) is the visual reference, but other functions should retain layouts appropriate to their content.

Use one fixed monochrome palette:

- Accent: `ESC[38;5;37m` for titles, frames, selected rows, filled bars, and healthy emphasis
- Muted: `ESC[38;5;244m` for metadata, hints, dividers, empty bars, and secondary labels
- Primary: the terminal's default foreground for values and body text
- Reset: `ESC[0m` after every styled segment

Keep yellow only for real warnings, skipped/WhatIf states, or degraded metrics. Keep red only for real errors, failures, unreachable states, or critical metrics. Do not use decorative green, magenta, bright cyan, or yellow.

Implementation requirements:

- Define the three ANSI sequences locally in the graphical function; do not add a public theme command, theme registry, or `-Theme` parameter.
- Do not add terminal capability detection or compatibility fallbacks for the theme.
- Preserve an existing `-NoColor` or `-Ascii` option, but do not add one solely for the theme.
- Format, truncate, and pad plain text before applying ANSI so escape bytes never affect visible-width calculations.
- Keep ANSI out of object, CSV, JSON, and other programmatic output.
- Ensure each rendered line ends in a reset and add focused tests for the exact Accent, Muted, and Reset codes.
- Save PowerShell files containing literal Unicode as UTF-8 with BOM.

## Function Development Patterns

### Standard Function Structure

```powershell
function Verb-Noun {
    <#
    .SYNOPSIS
        Brief description

    .DESCRIPTION
        Detailed description with cross-platform notes

    .PARAMETER Name
        Parameter description

    .EXAMPLE
        PS > Verb-Noun -Name 'example'

        Usage example with expected output

    .OUTPUTS
        Return type description
    #>
    [CmdletBinding()]
    [OutputType([Type])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [ValidateNotNullOrEmpty()]
        [String]
        $Name
    )

    begin
    {
        Write-Verbose 'Starting function'
    }
    process
    {
        # Main logic here
    }
    end
    {
        Write-Verbose 'Function completed'
    }
}
```

### Error Handling Patterns

- Use specific exception types: `catch [System.Net.Sockets.SocketException]`
- Return `$false` for expected failures (like DNS not found)
- Re-throw unexpected errors: `throw $_`
- Always include verbose logging: `Write-Verbose "Error: $($_.Exception.Message)"`
- When an external executable dependency or platform requirement is missing, include a non-executing install hint when a verified package name or winget package id exists for the current platform. Assume profile functions are already auto-loaded and package-manager detection is automatic, call `Install-PlatformPackage` directly without `-PackageManager`, and include its project-root path `./Functions/SystemAdministration/Install-PlatformPackage.ps1` for discoverability:

  ```powershell
  Install-PlatformPackage -Name <package-name>|<winget-package-id>
  ```

  Do not automatically run the install command. Prefer official packages, and use `-Name` for both Homebrew/APT/APK package names and exact winget package identifiers. If no verified package exists for the detected platform/package manager, omit the hint rather than guessing.

### Validation Patterns

- Use `ValidateScript` for complex validation (e.g., IP addresses)
- Include helpful error messages in validation failures
- Use `ValidateSet` for enumerated values
- Support pipeline input with `ValueFromPipeline`

### Loading Dependencies on Other Profile Functions

When a function requires another function from this repository as a dependency, use a helper function to load it on demand. This allows functions to be loaded individually (outside the profile) while still ensuring dependencies are available.

Use the `Function:` drive to check whether a profile function is already loaded. Resolve shared dependencies once before entering a loop. An exact-name `Get-Command` lookup can trigger module autoloading. [PowerShell issue #28002](https://github.com/PowerShell/PowerShell/issues/28002)

**Pattern:**

```powershell
function Your-Function
{
    param(...)

    begin
    {
        # Helper function to load dependencies on demand
        function Import-DependencyIfNeeded
        {
            param(
                [Parameter(Mandatory)]
                [String]
                $FunctionName,

                [Parameter(Mandatory)]
                [String[]]
                $PathSegments
            )

            if (-not (Test-Path -LiteralPath "Function:\$FunctionName"))
            {
                Write-Verbose "$FunctionName is required - attempting to load it"

                # Resolve path from current script location
                $dependencyPath = $PSScriptRoot
                foreach ($segment in $PathSegments)
                {
                    $dependencyPath = Join-Path -Path $dependencyPath -ChildPath $segment
                }

                $dependencyPath = [System.IO.Path]::GetFullPath($dependencyPath)

                if (Test-Path -Path $dependencyPath -PathType Leaf)
                {
                    try
                    {
                        . $dependencyPath
                        Write-Verbose "Loaded $FunctionName from: $dependencyPath"
                    }
                    catch
                    {
                        throw "Failed to load required dependency '$FunctionName' from '$dependencyPath': $($_.Exception.Message)"
                    }
                }
                else
                {
                    throw "Required function '$FunctionName' could not be found. Expected location: $dependencyPath"
                }
            }
            else
            {
                Write-Verbose "$FunctionName is already loaded"
            }
        }

        # Load dependency if needed
        . Import-DependencyIfNeeded -FunctionName 'Some-RequiredFunction' -PathSegments '..', 'Category', 'Some-RequiredFunction.ps1'
    }

    process
    {
        # Use the dependency
        Some-RequiredFunction -Parameter 'value'
    }
}
```

**Example from `Import-DotEnv`:**

```powershell
# Load Invoke-ElevatedCommand if needed for Machine scope
if ($Scope -eq 'Machine' -and $script:IsWindowsPlatform)
{
    . Import-DependencyIfNeeded -FunctionName 'Invoke-ElevatedCommand' -PathSegments '..', 'SystemAdministration', 'Invoke-ElevatedCommand.ps1'
}
```

**Key Benefits:**

- Functions can be dot-sourced individually without knowing dependency locations
- Dependencies are only loaded when needed (conditional loading)
- Clear error messages if dependencies are missing
- Works with relative paths using `$PSScriptRoot`

For a private script that stores its helper in a script-scoped variable, check that variable with `Get-Variable -Name $helperVariableName -Scope Script -ErrorAction SilentlyContinue` before dot-sourcing the file. The Node.js commands use this pattern for [NodeProjectDiscovery.ps1](../Functions/Developer/Private/Node/NodeProjectDiscovery.ps1).

## Testing and Quality

### Test execution

Don't run the _full_ test suite locally unless absolutely necessary; or explicitly asked to do so.

Targeted testing examples:

```powershell
# Run a single test file
Invoke-Pester -Path .\Tests\Unit\Utilities\Search-DelimitedFile.Tests.ps1

# Run tests in a specific Describe/Context block
Invoke-Pester -Path .\Tests\Unit\Utilities\Search-DelimitedFile.Tests.ps1 -FullNameFilter '*Parameter metadata*'

# Run a single test case (It block)
Invoke-Pester -Path .\Tests\Unit\Utilities\Search-DelimitedFile.Tests.ps1 -FullNameFilter '*Declares Criteria as mandatory and Path as optional*'
```

### Suppressing Progress Bars in Tests

All Pester test files must suppress progress indicators in the top-level `BeforeAll` block to prevent freezing in non-interactive environments (CI, background terminals):

```powershell
BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    # Load the function under test
    . "$PSScriptRoot/../../../Functions/Category/Verb-Noun.ps1"
}
```

### Development Workflow

```bash
# Run linting (matches CI)
pwsh -Command "Invoke-ScriptAnalyzer -Settings PSScriptAnalyzerSettings.psd1 -Path . -Recurse"

# Test function interactively
pwsh -NoProfile -Command ". ./Functions/YourFunction.ps1; Test-YourFunction -Verbose"
```

### CI Pipeline

- Full unit and integration tests run on macOS, Ubuntu, and Windows with PowerShell Core
- Windows PowerShell Desktop 5.1 runs unit tests by default as a compatibility pass
- Desktop integration or full-suite runs can be started manually with the workflow dispatch test scope input
- Each test job publishes a timing summary from `testresults.xml`
- PSScriptAnalyzer must pass with zero errors
- Warnings are acceptable but tracked

## Project-Specific Conventions

### Creating Aliases

Place alias registration at the end of the same file, after the function definition. Guard it with `Get-Command -Name '<alias>' -ErrorAction Ignore` so an existing command keeps the name and an expected miss stays out of `$Error`.

Call `Set-Alias` with `-ErrorAction Stop` inside `try`/`catch`. Omit `-Force` and report registration failures with `Write-Warning`.

`Get-WhichCommand` filters the lookup with `-CommandType Application` so a native `which` executable takes precedence.

```powershell
# Create 'which' alias only if the native which command doesn't exist
if (-not (Get-Command -Name 'which' -CommandType Application -ErrorAction Ignore))
{
    try
    {
        Write-Verbose "Creating 'which' alias for Get-WhichCommand"
        Set-Alias -Name 'which' -Value 'Get-WhichCommand' -ErrorAction Stop
    }
    catch
    {
        Write-Warning "Get-WhichCommand: Could not create 'which' alias: $($_.Exception.Message)"
    }
}
```

The default `Get-Command` lookup checks across PowerShell command types.

- `Alias` - Existing aliases
- `Function` - PowerShell functions (including profile functions)
- `Cmdlet` - Built-in PowerShell cmdlets
- `Application` - Native executables in PATH (like which, base64, etc.)
- `ExternalScript` - PowerShell script files (.ps1)
- `Filter` - PowerShell filters
- `Configuration` - DSC configurations

### Suppressed PSScriptAnalyzer Rules

- `PSAvoidUsingWriteHost` - Allow `Write-Host` for user-facing output

### File Organization

- One function per file in `Functions/{Category}`
- File naming: `Verb-Noun.ps1` (matches function name)
- Auto-loaded by profile via dot-sourcing pattern

### Profile Management

- `Update-Profile` - Git pulls latest changes (requires restart to reload profile)
- Custom prompt function changes `PS >` color to cyan

## Key Functions Reference

- **Test-DnsNameResolution**: Cross-platform DNS testing using .NET methods
- **Invoke-FFmpeg**: Complex media processing with platform-specific executable detection
- **Test-Port**: Network connectivity testing with TCP/UDP support
- **Test-ADCredential**: Windows-only Active Directory authentication
- **Get-IP**: Advanced IP address and subnet calculations with custom methods

## Integration Points

- **Git Integration**: Profile updates via `git pull` in `Update-Profile`
- **External Tools**: FFmpeg path detection across platforms
- **System APIs**: Direct .NET class usage for cross-platform functionality
- **PowerShell Modules**: PSScriptAnalyzer for code quality enforcement
