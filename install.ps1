<#
    .SYNOPSIS
        Installs or restores the pwsh-profile configuration with automatic backups and optional preservation of local profile content.

    .DESCRIPTION
        `install.ps1` detects the active PowerShell profile directory (Windows PowerShell 5.1 or PowerShell Core on macOS, Linux, and Windows),
        backs up replaceable existing contents, preserves the `Functions/Local`, `Help`, `Modules`, `PSReadLine`, and `Scripts` paths plus the root-level
        `powershell.config.json` file in place by default, and then deploys the
        latest profile files from this repository (via `git clone`) or from a local path. You can also point the script at a previous backup to restore it.

        When installing from a remote repository, the script will use `git clone` if Git is available. If Git is not installed, it will
        automatically fall back to downloading and extracting the repository as a zip file from GitHub.

        Backups are created in the parent directory of your profile with the format: `{ProfileDirectory}-backup-{yyyyMMdd-HHmmss}`
        Example: `C:\Users\YourName\Documents\WindowsPowerShell-backup-20250116-143022`

        To restore from a backup, use: `pwsh -NoProfile -File ./install.ps1 -RestorePath 'path\to\backup'`

        When downloading the script and piping it to `pwsh -` or `powershell -`, PowerShell does not pass named installer
        parameters to the downloaded script. Use the pipe form only for the default install. To pass parameters such as
        `-FullCloneHistory`, `-SkipBackup`, `-RestorePath`, or `-WhatIf`, save the script first and run it with `-File`.

    .PARAMETER ProfileRoot
        Overrides the detected profile root directory (defaults to `Split-Path -Parent $PROFILE`).

    .PARAMETER RepositoryUrl
        Specifies the Git repository to clone when installing. Defaults to the main pwsh-profile repository.

    .PARAMETER LocalSourcePath
        Copies profile files from an existing local directory instead of cloning from Git.

    .PARAMETER BackupPath
        Optional explicit destination for the backup folder. When omitted a timestamped directory is created beside the profile.

    .PARAMETER SkipBackup
        Prevents the script from backing up the current profile directory before installing.
        Note: Backups are automatically skipped during restore operations (when using -RestorePath)
        unless you explicitly provide -BackupPath to force a backup during restore.

    .PARAMETER SkipPreserveDirectories
        Skips saving and restoring the default local profile paths during installation.

    .PARAMETER PreserveDirectories
        Overrides the list of relative profile paths to preserve/restore (defaults to `Functions/Local`, `Help`, `Modules`, `PSReadLine`, `Scripts`, `powershell.config.json`).

    .PARAMETER RestorePath
        When supplied, skips installation and restores the profile from the provided backup directory.

    .PARAMETER FullCloneHistory
        Clones the full Git history when installing from a repository. By default, the script performs a shallow clone (`--depth 1`).

    .PARAMETER WhatIf
        Shows which profile paths would be backed up, preserved, removed, copied, cloned, or restored without changing files.

    .EXAMPLE
        PS > irm 'https://raw.githubusercontent.com/jonlabelle/pwsh-profile/main/install.ps1' | pwsh -NoProfile -ExecutionPolicy Bypass -

        Downloads and runs the default installer with PowerShell Core.

    .EXAMPLE
        PS > irm 'https://raw.githubusercontent.com/jonlabelle/pwsh-profile/main/install.ps1' | powershell -NoProfile -ExecutionPolicy Bypass -

        Downloads and runs the default installer for PowerShell Desktop.

    .EXAMPLE
        PS > $installScript = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'pwsh-profile-install.ps1'
        PS > irm 'https://raw.githubusercontent.com/jonlabelle/pwsh-profile/main/install.ps1' -OutFile $installScript
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File $installScript -FullCloneHistory -SkipBackup -Verbose

        Downloads the installer to a temporary file and runs it with parameters. Use `powershell` instead of `pwsh` when
        installing for Windows PowerShell Desktop 5.1.

    .EXAMPLE
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File ./install.ps1 -Verbose

        Installs from the GitHub repository. Uses git clone if Git is available, otherwise downloads and extracts as a zip file.

    .EXAMPLE
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File ./install.ps1 -LocalSourcePath (Get-Location)

        Installs the profile from an already-cloned local repository.

    .EXAMPLE
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File ./install.ps1 -RestorePath 'C:\Backups\WindowsPowerShell-backup-20250101-120000'

        Restores a previously backed-up profile directory.

    .EXAMPLE
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File ./install.ps1 -SkipBackup -PreserveDirectories @('Modules')

        Installs without creating a backup while only preserving the `Modules` directory.

    .EXAMPLE
        # List available backups
        PS > Get-ChildItem -Path (Split-Path -Parent $PROFILE) -Filter '*-backup-*' | Sort-Object Name -Descending

        # Restore from the most recent backup
        PS > pwsh -NoProfile -File ./install.ps1 -RestorePath 'C:\Users\YourName\Documents\WindowsPowerShell-backup-20250116-143022'

        Restores the profile without creating an additional backup (default behavior for restore operations).

    .EXAMPLE
        PS > pwsh -NoProfile -File ./install.ps1 -RestorePath 'C:\Backups\old-backup' -BackupPath 'C:\Backups\pre-restore-backup'

        Restores from a backup while explicitly creating a backup of the current state first.
        This is useful if you want to preserve the current state before restoring.

    .EXAMPLE
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File ./install.ps1 -LocalSourcePath (Get-Location) -WhatIf -Verbose

        Performs a dry run that shows which profile paths would be removed, backed up, preserved, or copied without actually changing anything.

    .EXAMPLE
        PS > pwsh -NoProfile -ExecutionPolicy Bypass -File ./install.ps1 -FullCloneHistory -Verbose

        Installs from the Git repository using a full clone history (all commits) instead of a shallow clone.

    .NOTES
        The script will use `git` when available for cloning, otherwise it downloads the repository as a zip file.
        Run with `-Verbose` to see detailed progress, especially when preserving local profile paths or restoring backups.

        Execution Policy (Windows only):
        On Windows, you may need to set the execution policy to load profile scripts. macOS and Linux do not enforce
        execution policies. If you encounter an execution policy error on Windows after installation, run this command
        in a regular PowerShell window (no administrator privileges required):

        PS > Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser

        The CurrentUser scope affects only your user account and does not require administrator privileges.

        Backup Behavior:
        - During installation: A backup is created automatically unless -SkipBackup is specified. When preserved paths are kept in place, the backup skips those paths because the installer does not replace them.
        - During restore: No backup is created by default (since you're restoring to a previous state)
        - To force a backup during restore, explicitly provide -BackupPath with a destination path

        Parameter Conflicts:
        The following parameter combinations are not allowed and will produce clear error messages:
        - RestorePath cannot be used with LocalSourcePath or RepositoryUrl (restore vs. install)
        - LocalSourcePath cannot be used with RepositoryUrl (choose one installation source)
        - SkipPreserveDirectories cannot be used with PreserveDirectories (contradictory options)
        - RestorePath cannot be used with PreserveDirectories or SkipPreserveDirectories (restore doesn't preserve selectively)

        Author: Jon LaBelle
        License: MIT
        Source: https://github.com/jonlabelle/pwsh-profile/install.ps1

    .LINK
        https://github.com/jonlabelle/pwsh-profile
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$ProfileRoot,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$RepositoryUrl = 'https://github.com/jonlabelle/pwsh-profile.git',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$LocalSourcePath,

    [Parameter()]
    [string]$BackupPath,

    [Parameter()]
    [switch]$SkipBackup,

    [Parameter()]
    [switch]$SkipPreserveDirectories,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string[]]$PreserveDirectories = @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts', 'powershell.config.json'),

    [Parameter()]
    [string]$RestorePath,

    [Parameter()]
    [switch]$FullCloneHistory
)

Set-StrictMode -Version Latest

# Save current preferences and set error/progress preferences for the script
$savedErrorActionPreference = $ErrorActionPreference
$savedProgressPreference = $ProgressPreference

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# Determine the appropriate PowerShell executable name
$psExecutable = if ($PSVersionTable.PSVersion.Major -lt 6) { 'powershell' } else { 'pwsh' }

# Used to restore the working directory after installation
$originalLocation = $null

# Preserve the script-level bound parameters for helper functions. Functions have
# their own $PSBoundParameters dictionary, so they cannot read this value directly.
$installerBoundParameters = @{} + $PSBoundParameters

function Test-ParameterConflicts
{
    <#
    .SYNOPSIS
        Validates that mutually exclusive parameters are not used together.

    .DESCRIPTION
        Checks for conflicting parameter combinations and throws clear error messages
        when incompatible parameters are used together.

    .NOTES
        This approach requires more code, but provides clearer error messaging than Parameter Sets.
    #>
    param()

    if ($RestorePath -and $LocalSourcePath)
    {
        Write-Error 'Cannot use both RestorePath and LocalSourcePath parameters together. Use RestorePath to restore from a backup, or LocalSourcePath to install from a local directory.'
        return $false
    }

    if ($RestorePath -and $RepositoryUrl -and $installerBoundParameters.ContainsKey('RepositoryUrl'))
    {
        Write-Error 'Cannot use both RestorePath and RepositoryUrl parameters together. Use RestorePath to restore from a backup, or RepositoryUrl to install from a Git repository.'
        return $false
    }

    if ($LocalSourcePath -and $RepositoryUrl -and $installerBoundParameters.ContainsKey('RepositoryUrl'))
    {
        Write-Error 'Cannot use both LocalSourcePath and RepositoryUrl parameters together. Use LocalSourcePath to install from a local directory, or RepositoryUrl to clone from a Git repository.'
        return $false
    }

    if ($SkipPreserveDirectories -and $PreserveDirectories -and $PSBoundParameters.ContainsKey('PreserveDirectories'))
    {
        Write-Error 'Cannot use both SkipPreserveDirectories and PreserveDirectories parameters together. Use SkipPreserveDirectories to skip preservation entirely, or PreserveDirectories to specify custom directories to preserve.'
        return $false
    }

    if ($RestorePath -and $PreserveDirectories -and $installerBoundParameters.ContainsKey('PreserveDirectories'))
    {
        Write-Error 'Cannot use both RestorePath and PreserveDirectories parameters together. RestorePath restores the entire backup directory without selective preservation.'
        return $false
    }

    if ($RestorePath -and $SkipPreserveDirectories)
    {
        Write-Error 'Cannot use both RestorePath and SkipPreserveDirectories parameters together. RestorePath restores the entire backup directory without selective preservation.'
        return $false
    }

    return $true
}

function Resolve-ProviderPath
{
    param(
        [Parameter(Mandatory)]
        [string]$PathToResolve
    )

    if (-not $PathToResolve)
    {
        throw 'Path cannot be empty.'
    }

    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PathToResolve)
}

function Get-DefaultProfileRoot
{
    param()

    if (-not $PROFILE)
    {
        throw 'Unable to determine $PROFILE for the current session.'
    }

    return Split-Path -Parent $PROFILE
}

function Get-BackupDestinationPath
{
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter()]
        [string]$DestinationPath
    )

    if ($DestinationPath)
    {
        return Resolve-ProviderPath -PathToResolve $DestinationPath
    }

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    return '{0}-backup-{1}' -f $SourcePath, $timestamp
}

function New-ProfileBackup
{
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter()]
        [string]$DestinationPath,

        [Parameter()]
        [string[]]$ExcludeRelativePaths = @()
    )

    if (-not (Test-Path -Path $SourcePath))
    {
        return $null
    }

    $resolvedDestination = Get-BackupDestinationPath -SourcePath $SourcePath -DestinationPath $DestinationPath
    Write-Verbose "Creating backup at $resolvedDestination"
    if ($PSCmdlet.ShouldProcess($resolvedDestination, "Backup profile from '$SourcePath'"))
    {
        Write-Host ''
        Write-Host "Backing up existing profile to: $resolvedDestination ..." -ForegroundColor Cyan
        if ($ExcludeRelativePaths.Count -gt 0)
        {
            Assert-DirectoryExists -Path $resolvedDestination
            Copy-ProfileSourceContent -SourcePath $SourcePath -DestinationPath $resolvedDestination -ExcludeRelativePaths $ExcludeRelativePaths
            Write-Host "Backup skipped preserved paths kept in place: $($ExcludeRelativePaths -join ', ')" -ForegroundColor Gray
        }
        else
        {
            Copy-Item -Path $SourcePath -Destination $resolvedDestination -Recurse -Force
        }
        Write-Host 'Backup complete.' -ForegroundColor Gray
        Write-Host ''
    }
    return $resolvedDestination
}

function Save-PreservedPaths
{
    param(
        [Parameter(Mandatory)]
        [string]$SourceRoot,

        [Parameter(Mandatory)]
        [string[]]$PathsToPreserve
    )

    $preservedItems = @()

    foreach ($relativePath in $PathsToPreserve)
    {
        $sourcePath = Join-Path -Path $SourceRoot -ChildPath $relativePath
        if (Test-Path -Path $sourcePath)
        {
            Write-Host "  Keeping in place: $relativePath ..." -ForegroundColor Gray
            $preservedItems += [PSCustomObject]@{
                Name = $relativePath
                SourcePath = $sourcePath
                IsDirectory = Test-Path -Path $sourcePath -PathType Container
            }
        }
    }

    if ($preservedItems.Count -eq 0)
    {
        return $null
    }

    return [PSCustomObject]@{
        TempRoot = $null
        Items = $preservedItems
        PreserveInPlace = $true
    }
}

function Remove-PreservationTempData
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$PreservationData
    )

    if ($PreservationData.TempRoot -and (Test-Path -Path $PreservationData.TempRoot))
    {
        Remove-Item -Path $PreservationData.TempRoot -Recurse -Force
    }
}

function Restore-PreservedPaths
{
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$PreservationData,

        [Parameter(Mandatory)]
        [string]$DestinationRoot
    )

    if ($PreservationData.PSObject.Properties['PreserveInPlace'] -and $PreservationData.PreserveInPlace)
    {
        return
    }

    foreach ($item in $PreservationData.Items)
    {
        $destinationPath = Join-Path -Path $DestinationRoot -ChildPath $item.Name
        Write-Host "  Restoring: $($item.Name) ..." -ForegroundColor Gray
        if ($item.IsDirectory)
        {
            if (-not (Test-Path -Path $destinationPath))
            {
                New-Item -Path $destinationPath -ItemType Directory -Force | Out-Null
            }

            Copy-Item -Path (Join-Path -Path $item.TempPath -ChildPath '*') -Destination $destinationPath -Recurse -Force
        }
        else
        {
            $destinationParent = Split-Path -Parent $destinationPath
            if ($destinationParent -and -not (Test-Path -Path $destinationParent))
            {
                New-Item -Path $destinationParent -ItemType Directory -Force | Out-Null
            }

            Copy-Item -Path $item.TempPath -Destination $destinationPath -Force
        }
    }

    Remove-PreservationTempData -PreservationData $PreservationData
}

function Get-NormalizedProfilePath
{
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    return [System.IO.Path]::GetFullPath($Path).TrimEnd(
        [System.IO.Path]::DirectorySeparatorChar,
        [System.IO.Path]::AltDirectorySeparatorChar
    )
}

function Test-PathIsSameOrChild
{
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$BasePath
    )

    $normalizedPath = Get-NormalizedProfilePath -Path $Path
    $normalizedBasePath = Get-NormalizedProfilePath -Path $BasePath
    $comparison = [System.StringComparison]::OrdinalIgnoreCase

    return $normalizedPath.Equals($normalizedBasePath, $comparison) -or
    $normalizedPath.StartsWith(
        $normalizedBasePath + [System.IO.Path]::DirectorySeparatorChar,
        $comparison
    )
}

function Test-PathHasProtectedDescendant
{
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string[]]$ProtectedPaths
    )

    foreach ($protectedPath in $ProtectedPaths)
    {
        if ((Test-PathIsSameOrChild -Path $protectedPath -BasePath $Path) -and
            -not (Test-PathIsSameOrChild -Path $Path -BasePath $protectedPath))
        {
            return $true
        }
    }

    return $false
}

function Remove-ProfileItemExceptPreserved
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string[]]$PreservedPaths
    )

    foreach ($preservedPath in $PreservedPaths)
    {
        if (Test-PathIsSameOrChild -Path $Path -BasePath $preservedPath)
        {
            Write-Verbose "Keeping preserved profile path: $Path"
            return
        }
    }

    if ((Test-Path -Path $Path -PathType Container) -and
        (Test-PathHasProtectedDescendant -Path $Path -ProtectedPaths $PreservedPaths))
    {
        Get-ChildItem -Path $Path -Force | ForEach-Object {
            Remove-ProfileItemExceptPreserved -Path $_.FullName -PreservedPaths $PreservedPaths
        }
        return
    }

    Remove-Item -Path $Path -Recurse -Force -ErrorAction Stop
}

function Remove-ProfileContentsExceptPreserved
{
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [PSCustomObject]$PreservationData
    )

    $preservedPaths = @(
        $PreservationData.Items | ForEach-Object {
            Join-Path -Path $Path -ChildPath $_.Name
        }
    )

    Get-ChildItem -Path $Path -Force | ForEach-Object {
        Remove-ProfileItemExceptPreserved -Path $_.FullName -PreservedPaths $preservedPaths
    }
}

function Test-IsPowerShellCoreUnix
{
    param()

    if ($PSVersionTable.PSVersion.Major -lt 6)
    {
        return $false
    }

    $isWindowsValue = Get-Variable -Name IsWindows -ValueOnly -ErrorAction SilentlyContinue
    return -not $isWindowsValue
}

function Get-UnixFileType
{
    param(
        [Parameter(Mandatory)]
        [string]$LiteralPath
    )

    $statCommand = Get-Command -Name stat -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $statCommand)
    {
        return $null
    }

    try
    {
        $bsdFileType = & $statCommand.Source -f '%HT' $LiteralPath 2>$null | Select-Object -First 1
        if ($LASTEXITCODE -eq 0 -and $bsdFileType -match '^(Regular File|Directory|Symbolic Link|Fifo File|Socket|Character Special File|Block Special File)$')
        {
            return $bsdFileType
        }

        $gnuFileType = & $statCommand.Source -c '%F' $LiteralPath 2>$null | Select-Object -First 1
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($gnuFileType))
        {
            return $gnuFileType
        }
    }
    catch
    {
        return $null
    }

    return $null
}

function Test-PathIsUnixSpecialFile
{
    param(
        [Parameter(Mandatory)]
        [string]$LiteralPath
    )

    if (-not (Test-IsPowerShellCoreUnix))
    {
        return $false
    }

    $fileType = Get-UnixFileType -LiteralPath $LiteralPath
    if ([string]::IsNullOrWhiteSpace($fileType))
    {
        return $false
    }

    return $fileType -match '(?i)\b(fifo|socket|character|block|device|pipe)\b'
}

function Copy-ProfileItem
{
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$DestinationPath,

        [Parameter()]
        [string[]]$ExcludedSourcePaths
    )

    foreach ($excludedSourcePath in $ExcludedSourcePaths)
    {
        if (Test-PathIsSameOrChild -Path $SourcePath -BasePath $excludedSourcePath)
        {
            Write-Verbose "Skipping preserved profile path from source copy: $SourcePath"
            return
        }
    }

    if (Test-Path -Path $SourcePath -PathType Container)
    {
        if (-not (Test-Path -Path $DestinationPath))
        {
            New-Item -Path $DestinationPath -ItemType Directory -Force | Out-Null
        }

        Get-ChildItem -Path $SourcePath -Force | ForEach-Object {
            $childDestination = Join-Path -Path $DestinationPath -ChildPath $_.Name
            Copy-ProfileItem -SourcePath $_.FullName -DestinationPath $childDestination -ExcludedSourcePaths $ExcludedSourcePaths
        }
        return
    }

    # Skip Unix sockets, named pipes, and device files without opening them.
    if (Test-PathIsUnixSpecialFile -LiteralPath $SourcePath)
    {
        Write-Verbose "Skipping non-copyable special file: $SourcePath"
        return
    }

    $destinationParent = Split-Path -Parent $DestinationPath
    if ($destinationParent -and -not (Test-Path -Path $destinationParent))
    {
        New-Item -Path $destinationParent -ItemType Directory -Force | Out-Null
    }

    Copy-Item -Path $SourcePath -Destination $DestinationPath -Force
}

function Copy-ProfileSourceContent
{
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$DestinationPath,

        [Parameter()]
        [string[]]$ExcludeRelativePaths = @()
    )

    $excludedSourcePaths = @(
        $ExcludeRelativePaths | ForEach-Object {
            Join-Path -Path $SourcePath -ChildPath $_
        }
    )

    Get-ChildItem -Path $SourcePath -Force | ForEach-Object {
        $targetPath = Join-Path -Path $DestinationPath -ChildPath $_.Name
        Copy-ProfileItem -SourcePath $_.FullName -DestinationPath $targetPath -ExcludedSourcePaths $excludedSourcePaths
    }
}

function Assert-DirectoryExists
{
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -Path $Path))
    {
        New-Item -Path $Path -ItemType Directory -Force | Out-Null
    }
}

function Test-ExecutionPolicyRequiresAction
{
    param()

    # Execution policies are only enforced on Windows
    $isWindowsPlatform = if ($PSVersionTable.PSVersion.Major -lt 6) { $true } else { $IsWindows }
    if (-not $isWindowsPlatform)
    {
        return $false
    }

    try
    {
        # Check the effective execution policy (what PowerShell will actually enforce)
        $effectivePolicy = Get-ExecutionPolicy -ErrorAction Stop

        # Define policies that allow script execution without issues
        $permissivePolicies = @('RemoteSigned', 'Unrestricted', 'Bypass')

        # If the effective policy is already permissive, no action is required
        # This is the most important check - if PowerShell will actually run scripts, we're good
        if ($permissivePolicies -contains $effectivePolicy)
        {
            return $false
        }

        # If we get here, the effective policy is Restricted, AllSigned, or something else restrictive
        # In this case, action IS required
        return $true
    }
    catch
    {
        # If we can't determine the policy, assume no action is needed
        # (Better to not show the message than to show it incorrectly)
        return $false
    }
}

function Show-ExecutionPolicyGuidance
{
    param()

    if (-not (Test-ExecutionPolicyRequiresAction))
    {
        return
    }

    Write-Host 'If you encounter an execution policy error when PowerShell starts, run:' -ForegroundColor Yellow
    Write-Host '  Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser' -ForegroundColor Gray
    Write-Host ''
}

function Invoke-InstallWhatIfPreview
{
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)]
        [string]$ResolvedProfileRoot,

        [Parameter()]
        [string]$ResolvedRestorePath,

        [Parameter()]
        [string]$ResolvedLocalSourcePath
    )

    Write-Host ''
    Write-Host 'WhatIf: Previewing PowerShell profile changes. No files will be changed.' -ForegroundColor Yellow

    $profileExists = Test-Path -Path $ResolvedProfileRoot

    if ($ResolvedRestorePath)
    {
        if (-not (Test-Path -Path $ResolvedRestorePath -PathType Container))
        {
            throw "Backup path not found: $ResolvedRestorePath"
        }

        if ($installerBoundParameters.ContainsKey('BackupPath') -and $profileExists)
        {
            $backupDestination = Get-BackupDestinationPath -SourcePath $ResolvedProfileRoot -DestinationPath $BackupPath
            $null = $PSCmdlet.ShouldProcess($backupDestination, "Backup profile from '$ResolvedProfileRoot'")
        }

        if ($profileExists)
        {
            $null = $PSCmdlet.ShouldProcess($ResolvedProfileRoot, 'Remove existing profile directory before restore')
        }

        $null = $PSCmdlet.ShouldProcess($ResolvedProfileRoot, "Restore profile from '$ResolvedRestorePath'")
        Write-Host ''
        Write-Host 'WhatIf: Profile restore preview complete. No changes were made.' -ForegroundColor Yellow
        Write-Host ''
        return
    }

    $pathsToPreserve = @()
    if (-not $SkipPreserveDirectories -and $profileExists)
    {
        foreach ($relativePath in $PreserveDirectories)
        {
            $sourcePath = Join-Path -Path $ResolvedProfileRoot -ChildPath $relativePath
            if (Test-Path -Path $sourcePath)
            {
                $pathsToPreserve += [PSCustomObject]@{
                    Name = $relativePath
                    Path = $sourcePath
                }
            }
        }

        if ($pathsToPreserve.Count -gt 0)
        {
            Write-Host ''
            Write-Host 'Preserving local profile paths ...' -ForegroundColor Cyan
            foreach ($item in $pathsToPreserve)
            {
                Write-Host "  Would preserve: $($item.Name)" -ForegroundColor Gray
                $null = $PSCmdlet.ShouldProcess($item.Path, "Preserve local profile path '$($item.Name)'")
            }
        }
    }

    if (-not $SkipBackup -and $profileExists)
    {
        $backupDestination = Get-BackupDestinationPath -SourcePath $ResolvedProfileRoot -DestinationPath $BackupPath
        $null = $PSCmdlet.ShouldProcess($backupDestination, "Backup profile from '$ResolvedProfileRoot'")
    }

    if ($profileExists)
    {
        $removeAction = if ($pathsToPreserve.Count -gt 0)
        {
            'Remove existing profile content except preserved paths'
        }
        else
        {
            'Remove existing profile directory'
        }
        $null = $PSCmdlet.ShouldProcess($ResolvedProfileRoot, $removeAction)
    }

    if ($ResolvedLocalSourcePath)
    {
        if (-not (Test-Path -Path $ResolvedLocalSourcePath -PathType Container))
        {
            throw "Local source path not found: $ResolvedLocalSourcePath"
        }

        $copyAction = if ($pathsToPreserve.Count -gt 0)
        {
            "Copy profile files from '$ResolvedLocalSourcePath' without overwriting preserved paths"
        }
        else
        {
            "Copy profile files from '$ResolvedLocalSourcePath'"
        }
        $null = $PSCmdlet.ShouldProcess($ResolvedProfileRoot, $copyAction)
    }
    else
    {
        $cloneMode = if ($FullCloneHistory) { 'full history' } else { 'shallow (--depth 1)' }
        $sourceAction = if (Get-Command -Name git -ErrorAction SilentlyContinue)
        {
            "Clone repository ($cloneMode) from '$RepositoryUrl'"
        }
        else
        {
            "Download repository archive from '$RepositoryUrl'"
        }

        if ($pathsToPreserve.Count -gt 0)
        {
            $sourceAction = "$sourceAction without overwriting preserved paths"
        }

        $null = $PSCmdlet.ShouldProcess($ResolvedProfileRoot, $sourceAction)
    }

    if ($pathsToPreserve.Count -gt 0)
    {
        Write-Host ''
        Write-Host 'Keeping preserved paths in place ...' -ForegroundColor Cyan
        foreach ($item in $pathsToPreserve)
        {
            Write-Host "  Would keep: $($item.Name)" -ForegroundColor Gray
        }
    }

    Write-Host ''
    Write-Host 'WhatIf: Profile install preview complete. No changes were made.' -ForegroundColor Yellow
    Write-Host ''
}

function Invoke-RepositoryDownload
{
    param(
        [Parameter(Mandatory)]
        [string]$Repository,

        [Parameter(Mandatory)]
        [string]$Destination,

        [Parameter()]
        [switch]$FullHistory
    )

    $parentDirectory = Split-Path -Parent $Destination
    if ($parentDirectory)
    {
        Assert-DirectoryExists -Path $parentDirectory
    }

    $gitCommand = Get-Command -Name git -ErrorAction SilentlyContinue
    if ($gitCommand)
    {
        $cloneMode = if ($FullHistory) { 'full history' } else { 'shallow (--depth 1)' }
        Write-Host ''
        Write-Host "Cloning repository ($cloneMode) from: $Repository ..." -ForegroundColor Cyan
        Write-Verbose "Git found, cloning $Repository into $Destination using $cloneMode"
        $gitExecutable = $gitCommand.Definition
        # Temporarily suppress error action to prevent Git's stderr from terminating in PS Desktop 5.1
        $previousErrorAction = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $cloneArgs = if ($FullHistory)
        {
            @('clone', $Repository, $Destination)
        }
        else
        {
            @('clone', '--depth', '1', $Repository, $Destination)
        }
        $gitOutput = & $gitExecutable @cloneArgs 2>&1
        $ErrorActionPreference = $previousErrorAction

        if ($LASTEXITCODE -ne 0)
        {
            $errorMsg = "Git clone failed with exit code $LASTEXITCODE"
            if ($gitOutput)
            {
                $errorMsg += ". Git output: $($gitOutput -join '; ')"
            }
            throw $errorMsg
        }
        $gitOutput | ForEach-Object { Write-Verbose $_ }
        Write-Host 'Clone complete.' -ForegroundColor Gray
        Write-Host ''
    }
    else
    {
        Write-Verbose 'Git not found, downloading repository as zip archive'
        Write-Host ''
        Write-Host 'Git not found, downloading repository as archive ...' -ForegroundColor Cyan
        Invoke-ZipDownload -Repository $Repository -Destination $Destination
    }
}

function Install-RepositoryIntoExistingDestination
{
    param(
        [Parameter(Mandatory)]
        [string]$Repository,

        [Parameter(Mandatory)]
        [string]$Destination,

        [Parameter()]
        [switch]$FullHistory,

        [Parameter()]
        [string[]]$ExcludeRelativePaths = @()
    )

    $tempSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('pwsh-profile-source-{0}' -f ([guid]::NewGuid().ToString('N')))

    try
    {
        Invoke-RepositoryDownload -Repository $Repository -Destination $tempSource -FullHistory:$FullHistory
        Copy-LocalSource -SourcePath $tempSource -DestinationPath $Destination -ExcludeRelativePaths $ExcludeRelativePaths
    }
    finally
    {
        if (Test-Path -Path $tempSource)
        {
            Remove-Item -Path $tempSource -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-ZipDownload
{
    param(
        [Parameter(Mandatory)]
        [string]$Repository,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    # Convert GitHub repository URL to zip download URL
    # https://github.com/user/repo.git -> https://github.com/user/repo/archive/refs/heads/main.zip
    $zipUrl = $Repository -replace '\.git$', '' -replace '$', '/archive/refs/heads/main.zip'

    $tempZip = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "pwsh-profile-$([guid]::NewGuid().ToString('N')).zip"

    try
    {
        Write-Host ''
        Write-Host "Downloading repository from: $zipUrl ..." -ForegroundColor Cyan
        Write-Verbose "Downloading from $zipUrl"
        try
        {
            Invoke-WebRequest -Uri $zipUrl -OutFile $tempZip -UseBasicParsing
        }
        catch
        {
            throw "Failed to download repository from $zipUrl : $($_.Exception.Message)"
        }

        Write-Host ''
        Write-Host 'Extracting repository archive ...' -ForegroundColor Cyan
        Write-Verbose 'Extracting to temporary location'
        $tempExtract = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "pwsh-profile-extract-$([guid]::NewGuid().ToString('N'))"
        try
        {
            Expand-Archive -Path $tempZip -DestinationPath $tempExtract -Force
        }
        catch
        {
            throw "Failed to extract zip archive: $($_.Exception.Message)"
        }

        # GitHub zip archives contain a single top-level directory named {repo}-{branch}
        $extractedDir = Get-ChildItem -Path $tempExtract -Directory | Select-Object -First 1

        if (-not $extractedDir)
        {
            throw 'Failed to find extracted content in zip archive'
        }

        Write-Verbose "Moving extracted content to $Destination"

        # Ensure parent directory exists first
        $parentDir = Split-Path -Parent $Destination
        Write-Verbose "Parent directory: $parentDir"

        if ($parentDir)
        {
            if (-not (Test-Path -Path $parentDir))
            {
                Write-Verbose 'Parent directory does not exist, creating it...'
                try
                {
                    New-Item -Path $parentDir -ItemType Directory -Force -ErrorAction Stop | Out-Null
                    Write-Verbose "Successfully created parent directory: $parentDir"
                }
                catch
                {
                    throw "Failed to create parent directory $parentDir : $($_.Exception.Message)"
                }

                # Verify parent was created
                if (-not (Test-Path -Path $parentDir -PathType Container))
                {
                    throw "Parent directory $parentDir does not exist after creation attempt"
                }
            }
            else
            {
                Write-Verbose "Parent directory already exists: $parentDir"
            }
        }

        # Ensure destination directory exists and is accessible
        Write-Verbose "Checking if destination exists: $Destination"
        if (-not (Test-Path -Path $Destination))
        {
            Write-Verbose 'Destination does not exist, creating it...'
            try
            {
                New-Item -Path $Destination -ItemType Directory -Force -ErrorAction Stop | Out-Null
                Write-Verbose "Successfully created destination directory: $Destination"
            }
            catch
            {
                throw "Failed to create destination directory $Destination : $($_.Exception.Message)"
            }

            # Wait a moment for filesystem to catch up (Windows sometimes has delays)
            Start-Sleep -Milliseconds 100

            # Verify the directory was created successfully
            if (-not (Test-Path -Path $Destination -PathType Container))
            {
                throw "Destination directory $Destination does not exist after creation attempt. Parent exists: $(Test-Path -Path $parentDir)"
            }

            Write-Verbose 'Verified destination directory exists'
        }
        else
        {
            Write-Verbose "Destination directory already exists: $Destination"
        }

        try
        {
            Write-Host ''
            Write-Host 'Copying profile files ...' -ForegroundColor Cyan
            # Copy all items from extracted directory into destination
            Write-Verbose "Source directory: $($extractedDir.FullName)"
            Write-Verbose "Destination directory: $Destination"
            Write-Verbose "Destination exists: $(Test-Path -Path $Destination)"

            # Copy each item individually to avoid path resolution issues on Windows
            Get-ChildItem -Path $extractedDir.FullName -Force | ForEach-Object {
                $itemName = $_.Name
                $sourcePath = $_.FullName
                $destPath = Join-Path -Path $Destination -ChildPath $itemName

                Write-Verbose "Copying: $itemName"

                if ($_.PSIsContainer)
                {
                    # For directories, ensure destination exists then copy contents
                    if (-not (Test-Path -Path $destPath))
                    {
                        New-Item -Path $destPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
                    }
                    Copy-Item -Path (Join-Path -Path $sourcePath -ChildPath '*') -Destination $destPath -Recurse -Force -ErrorAction Stop
                }
                else
                {
                    # For files, copy directly
                    Copy-Item -Path $sourcePath -Destination $destPath -Force -ErrorAction Stop
                }
            }
        }
        catch
        {
            # Provide detailed error information
            $errorDetails = "Failed to copy extracted files to $Destination"
            $errorDetails += "`n  Error: $($_.Exception.Message)"
            $errorDetails += "`n  Destination exists: $(Test-Path -Path $Destination)"
            if (Test-Path -Path $Destination)
            {
                $errorDetails += "`n  Destination is directory: $(Test-Path -Path $Destination -PathType Container)"
            }
            throw $errorDetails
        }

        # Cleanup
        Remove-Item -Path $tempExtract -Recurse -Force -ErrorAction SilentlyContinue
    }
    finally
    {
        if (Test-Path -Path $tempZip)
        {
            Remove-Item -Path $tempZip -Force -ErrorAction SilentlyContinue
        }
    }
}

function Copy-LocalSource
{
    param(
        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$DestinationPath,

        [Parameter()]
        [string[]]$ExcludeRelativePaths = @()
    )

    if (-not (Test-Path -Path $SourcePath -PathType Container))
    {
        throw "Local source path not found: $SourcePath"
    }

    Write-Host ''
    Write-Host "Copying profile files from: $SourcePath ..." -ForegroundColor Cyan
    Write-Verbose "Copying local source from $SourcePath to $DestinationPath"

    # Ensure parent directory exists first
    $parentDir = Split-Path -Parent $DestinationPath
    if ($parentDir -and -not (Test-Path -Path $parentDir))
    {
        New-Item -Path $parentDir -ItemType Directory -Force | Out-Null
        Write-Verbose "Created parent directory: $parentDir"
    }

    # Ensure destination directory exists and is accessible
    if (-not (Test-Path -Path $DestinationPath))
    {
        New-Item -Path $DestinationPath -ItemType Directory -Force | Out-Null
        Write-Verbose "Created destination directory: $DestinationPath"
    }

    # Verify the directory was created successfully
    if (-not (Test-Path -Path $DestinationPath -PathType Container))
    {
        throw "Destination directory $DestinationPath does not exist after creation attempt"
    }

    Copy-ProfileSourceContent -SourcePath $SourcePath -DestinationPath $DestinationPath -ExcludeRelativePaths $ExcludeRelativePaths
}

function Restore-FromBackup
{
    param(
        [Parameter(Mandatory)]
        [string]$BackupSource,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    if (-not (Test-Path -Path $BackupSource -PathType Container))
    {
        throw "Backup path not found: $BackupSource"
    }

    if (Test-Path -Path $Destination)
    {
        Write-Verbose "Removing existing profile directory $Destination"
        Remove-Item -Path $Destination -Recurse -Force
    }

    Assert-DirectoryExists -Path $Destination

    Write-Host ''
    Write-Host "Restoring profile from backup: $BackupSource ..." -ForegroundColor Cyan
    Get-ChildItem -Path $BackupSource -Force | ForEach-Object {
        Write-Host "  Copying: $($_.Name) ..." -ForegroundColor Gray
        Copy-Item -Path $_.FullName -Destination $Destination -Recurse -Force
    }
    Write-Host 'Restore complete.' -ForegroundColor Gray
    Write-Host ''
}

# Only execute installation if the script is being run directly (not dot-sourced).
# This allows the script to be dot-sourced for testing individual functions without
# triggering the installation process.
if ($MyInvocation.InvocationName -ne '.' -and $MyInvocation.Line -notmatch '^\s*\.\s+')
{
    try
    {
        # Enforce minimum supported PowerShell version
        $minimumSupportedVersion = [version]'5.1'
        if ($PSVersionTable.PSVersion -lt $minimumSupportedVersion)
        {
            $upgradeLink = 'https://learn.microsoft.com/powershell/scripting/install/installing-powershell'
            throw (
                'PowerShell {0} detected. This profile requires either Windows PowerShell Desktop 5.1 (Windows only) or PowerShell Core 6.2+ (Windows, Linux, macOS). Please install or switch to a supported PowerShell edition. Learn more: {1}' -f $PSVersionTable.PSVersion, $upgradeLink
            )
        }

        # Validate parameter combinations
        if (-not (Test-ParameterConflicts))
        {
            return
        }

        $resolvedProfileRoot = if ($ProfileRoot) { Resolve-ProviderPath -PathToResolve $ProfileRoot } else { Get-DefaultProfileRoot }
        Write-Verbose "Using profile root: $resolvedProfileRoot"

        $resolvedRestorePath = if ($RestorePath) { Resolve-ProviderPath -PathToResolve $RestorePath } else { $null }
        $resolvedLocalSource = if ($LocalSourcePath) { Resolve-ProviderPath -PathToResolve $LocalSourcePath } else { $null }

        if ($WhatIfPreference)
        {
            Invoke-InstallWhatIfPreview -ResolvedProfileRoot $resolvedProfileRoot -ResolvedRestorePath $resolvedRestorePath -ResolvedLocalSourcePath $resolvedLocalSource
            return
        }

        # Safety check: If current directory is inside the profile directory that will be removed, switch to home directory
        if (-not $RestorePath -and (Test-Path -Path $resolvedProfileRoot))
        {
            $currentLocation = $PWD.Path
            $resolvedCurrent = Resolve-ProviderPath -PathToResolve $currentLocation
            $isInsideProfile = $resolvedCurrent -eq $resolvedProfileRoot -or $resolvedCurrent.StartsWith($resolvedProfileRoot + [System.IO.Path]::DirectorySeparatorChar)

            if ($isInsideProfile)
            {
                $originalLocation = $currentLocation
                $homeDirectory = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::UserProfile)
                Write-Verbose "Current directory is inside profile directory. Temporarily switching to: $homeDirectory"
                Set-Location -Path $homeDirectory
            }
        }

        if ($RestorePath)
        {
            # Only create a backup during restore if BackupPath is explicitly provided
            # This prevents the awkward situation of creating a backup when restoring from one
            if ($installerBoundParameters.ContainsKey('BackupPath') -and (Test-Path -Path $resolvedProfileRoot))
            {
                $createdBackup = New-ProfileBackup -SourcePath $resolvedProfileRoot -DestinationPath $BackupPath
                if ($createdBackup)
                {
                    Write-Host "Profile backup created at $createdBackup"
                    Write-Host ''
                }
            }

            Restore-FromBackup -BackupSource $resolvedRestorePath -Destination $resolvedProfileRoot
            Write-Host ''
            Write-Host 'Profile successfully restored from:' -ForegroundColor Green
            Write-Host "  $resolvedRestorePath" -ForegroundColor Cyan
            Write-Host ''
            Write-Host 'Please restart your PowerShell session to load the restored profile.' -ForegroundColor Yellow
            Write-Host ''

            # Only show execution policy guidance when action is required
            Show-ExecutionPolicyGuidance

            return
        }

        $preservationData = $null
        if (-not $SkipPreserveDirectories -and (Test-Path -Path $resolvedProfileRoot))
        {
            Write-Host ''
            Write-Host 'Preserving local profile paths ...' -ForegroundColor Cyan
            $preservationData = Save-PreservedPaths -SourceRoot $resolvedProfileRoot -PathsToPreserve $PreserveDirectories
            if ($preservationData)
            {
                Write-Host "Preserved profile paths in place: $($preservationData.Items.Name -join ', ')"
            }
        }

        $preservedRelativePaths = @()
        if ($preservationData)
        {
            $preservedRelativePaths = @($preservationData.Items | ForEach-Object { $_.Name })
        }

        $backupLocation = $null
        if (-not $SkipBackup -and (Test-Path -Path $resolvedProfileRoot))
        {
            $backupLocation = New-ProfileBackup -SourcePath $resolvedProfileRoot -DestinationPath $BackupPath -ExcludeRelativePaths $preservedRelativePaths
            if ($backupLocation)
            {
                Write-Host "Profile backed up to: $backupLocation"
            }
        }

        if (Test-Path -Path $resolvedProfileRoot)
        {
            Write-Host ''
            if ($preservationData)
            {
                Write-Host "Removing existing profile content except preserved paths: $resolvedProfileRoot ..." -ForegroundColor Cyan
                Write-Verbose "Removing existing profile content except preserved paths from $resolvedProfileRoot"
            }
            else
            {
                Write-Host "Removing existing profile directory: $resolvedProfileRoot ..." -ForegroundColor Cyan
                Write-Verbose "Removing existing profile directory $resolvedProfileRoot"
            }

            try
            {
                if ($preservationData)
                {
                    Remove-ProfileContentsExceptPreserved -Path $resolvedProfileRoot -PreservationData $preservationData
                }
                else
                {
                    Remove-Item -Path $resolvedProfileRoot -Recurse -Force -ErrorAction Stop
                }
            }
            catch
            {
                # Check if the error is due to files being in use
                if ($_.Exception.Message -match 'being used by another process|cannot access|is in use|Access to the path|denied')
                {
                    Write-Host ''
                    Write-Host 'ERROR: Cannot remove profile directory because files are currently in use.' -ForegroundColor Red
                    Write-Host ''
                    Write-Host 'This may be caused by:' -ForegroundColor Yellow
                    Write-Host '  - Files open in an editor (VS Code, Vim, etc.)' -ForegroundColor Gray
                    Write-Host '  - PowerShell sessions loading functions from the profile' -ForegroundColor Gray
                    Write-Host '  - Antivirus or backup software scanning the directory' -ForegroundColor Gray
                    Write-Host ''
                    Write-Host 'Please close any open files in the profile directory and try again.' -ForegroundColor Yellow
                    Write-Host ''
                    throw
                }
                # Re-throw other errors
                throw
            }
        }

        if ($LocalSourcePath)
        {
            Copy-LocalSource -SourcePath $resolvedLocalSource -DestinationPath $resolvedProfileRoot -ExcludeRelativePaths $preservedRelativePaths
        }
        else
        {
            if ($preservationData)
            {
                Install-RepositoryIntoExistingDestination -Repository $RepositoryUrl -Destination $resolvedProfileRoot -FullHistory:$FullCloneHistory -ExcludeRelativePaths $preservedRelativePaths
            }
            else
            {
                Invoke-RepositoryDownload -Repository $RepositoryUrl -Destination $resolvedProfileRoot -FullHistory:$FullCloneHistory
            }
        }

        if ($preservationData)
        {
            Remove-PreservationTempData -PreservationData $preservationData
        }

        Write-Host ''
        Write-Host 'PowerShell profile installed successfully at:' -ForegroundColor Green
        Write-Host "  $resolvedProfileRoot" -ForegroundColor Cyan
        Write-Host ''

        if ($backupLocation)
        {
            Write-Host 'Your previous profile was backed up to:' -ForegroundColor Yellow
            Write-Host "  $backupLocation" -ForegroundColor Cyan
            Write-Host ''
            Write-Host 'To restore from this backup:' -ForegroundColor Yellow
            Write-Host "  $psExecutable -NoProfile -File ./install.ps1 -RestorePath '$backupLocation'" -ForegroundColor Gray
            Write-Host ''
            Write-Host 'Or manually copy contents from the backup directory to:' -ForegroundColor Yellow
            Write-Host "  $resolvedProfileRoot" -ForegroundColor Gray
            Write-Host ''
        }
        else
        {
            Write-Host 'No backup was created (profile directory did not exist or -SkipBackup was used).' -ForegroundColor Gray
            Write-Host ''
        }

        Write-Host 'Please restart your PowerShell session to load the updated profile.' -ForegroundColor Yellow
        Write-Host ''

        # Only show execution policy guidance when action is required (macOS/Linux don't enforce execution policies)
        Show-ExecutionPolicyGuidance
    }
    catch
    {
        Write-Host ''
        Write-Host 'ERROR: Profile installation failed' -ForegroundColor Red
        Write-Host ''
        Write-Host 'Error details:' -ForegroundColor Yellow
        Write-Host "  $($_.Exception.Message)" -ForegroundColor Gray
        Write-Host ''
        if ($_.Exception.InnerException)
        {
            Write-Host 'Inner exception:' -ForegroundColor Yellow
            Write-Host "  $($_.Exception.InnerException.Message)" -ForegroundColor Gray
            Write-Host ''
        }
        Write-Host 'If the issue persists, please report it at:' -ForegroundColor Yellow
        Write-Host '  https://github.com/jonlabelle/pwsh-profile/issues' -ForegroundColor Cyan
        Write-Host ''
        throw
    }
    finally
    {
        $ErrorActionPreference = $savedErrorActionPreference
        $ProgressPreference = $savedProgressPreference

        # Restore original location if it was changed
        if ($originalLocation -and (Test-Path -Path $originalLocation))
        {
            Write-Verbose "Restoring original location: $originalLocation"
            Set-Location -Path $originalLocation
        }
    }
}
