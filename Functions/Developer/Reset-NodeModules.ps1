function Reset-NodeModules
{
    <#
    .SYNOPSIS
        Reinstalls npm dependencies for Node.js projects with optional recursion.

    .DESCRIPTION
        Uses Remove-NodeModules to remove each project's node_modules folder, then runs
        npm install from that project directory. If the folder is already absent, it
        proceeds with the install. Requires npm on PATH. With -Recurse, a project failure
        is reported as an error and processing continues with the next project by default.

    .PARAMETER Path
        The root directory to search for package.json. Defaults to the current directory.

    .PARAMETER Recurse
        Searches the root and its subdirectories for projects. Without this switch, only
        the root directory is inspected.

    .PARAMETER ExcludeDirectory
        Directory names to exclude from the search. Defaults to @('.git'). The search
        always skips node_modules directories and does not follow directory links.

    .PARAMETER RemovePackageLock
        Removes each project's package-lock.json before npm install so npm can generate
        a fresh lockfile.

    .EXAMPLE
        PS > Reset-NodeModules

        Reinstalls dependencies for the project in the current directory.

    .EXAMPLE
        PS > Reset-NodeModules -Path ~/Projects -Recurse

        Reinstalls dependencies for each project in ~/Projects and its subdirectories.

    .EXAMPLE
        PS > Reset-NodeModules -Path ~/Projects -Recurse -WhatIf

        Previews the cleanup and install for each discovered project.

    .EXAMPLE
        PS > Reset-NodeModules -RemovePackageLock

        Removes node_modules and package-lock.json, then reinstalls dependencies in the current project.

    .OUTPUTS
        System.String
        Output from npm install.

    .LINK
        Remove-NodeModules
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([String])]
    param(
        [Parameter(Position = 0)]
        [ValidateNotNullOrEmpty()]
        [String]$Path = (Get-Location).Path,

        [Parameter()]
        [Switch]$Recurse,

        [Parameter()]
        [String[]]$ExcludeDirectory = @('.git'),

        [Parameter()]
        [Switch]$RemovePackageLock
    )

    $project = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($project.PSProvider.Name -ne 'FileSystem' -or -not $project.PSIsContainer)
    {
        throw "Expected a file system directory at '$Path'."
    }

    if (-not (Get-Variable -Name 'PwshProfileNodeProjectDiscovery' -Scope Script -ErrorAction SilentlyContinue))
    {
        $helperDirectory = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'Private') -ChildPath 'Node'
        . (Join-Path -Path $helperDirectory -ChildPath 'NodeProjectDiscovery.ps1')
    }

    $rootPath = $project.FullName
    $projectPaths = @(& $script:PwshProfileNodeProjectDiscovery -RootPath $rootPath -ExcludeDirectory $ExcludeDirectory -Recurse:$Recurse)
    if ($projectPaths.Count -eq 0)
    {
        if (-not $Recurse)
        {
            throw "No package.json was found in the search scope at '$rootPath'."
        }

        Write-Warning "No Node.js project files found in '$rootPath'."
        return
    }

    if (-not $WhatIfPreference)
    {
        $npmCommand = Get-Command -Name 'npm' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $npmCommand)
        {
            throw 'npm is not available on PATH. Install Node.js with npm and try again.'
        }

        if (-not (Test-Path -LiteralPath 'Function:\Remove-NodeModules'))
        {
            . (Join-Path -Path $PSScriptRoot -ChildPath 'Remove-NodeModules.ps1')
        }
    }

    $action = if ($RemovePackageLock)
    {
        'Remove node_modules and package-lock.json, then run npm install'
    }
    else
    {
        'Remove node_modules and run npm install'
    }

    foreach ($projectPath in $projectPaths)
    {
        if (-not $PSCmdlet.ShouldProcess($projectPath, $action))
        {
            continue
        }

        try
        {
            Push-Location -LiteralPath $projectPath -ErrorAction Stop
            try
            {
                $nodeModulesPath = Join-Path -Path $projectPath -ChildPath 'node_modules'
                # Escape the literal project path for the wildcard-aware cleanup command.
                $cleanupParams = @{
                    Path = [WildcardPattern]::Escape($projectPath)
                    ExcludeDirectory = $ExcludeDirectory
                    NoSizeCalculation = $true
                    Confirm = $false
                    ErrorAction = 'Stop'
                }
                $cleanupFailures = @(Remove-NodeModules @cleanupParams | Where-Object {
                        $null -ne $_ -and $_.PSObject.Properties['Errors'] -and ($_.Errors -as [Int64]) -gt 0
                    })
                if ($cleanupFailures.Count -gt 0 -or (Test-Path -LiteralPath $nodeModulesPath -ErrorAction Stop))
                {
                    throw "Could not clear node_modules in '$projectPath'."
                }

                $manifestPath = Join-Path -Path $projectPath -ChildPath 'package.json'
                if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf -ErrorAction Stop))
                {
                    throw "No package.json was found in '$projectPath' after cleanup."
                }

                if ($RemovePackageLock)
                {
                    $packageLockPath = Join-Path -Path $projectPath -ChildPath 'package-lock.json'
                    if (Test-Path -LiteralPath $packageLockPath -PathType Leaf -ErrorAction Stop)
                    {
                        Remove-Item -LiteralPath $packageLockPath -Force -Confirm:$false -ErrorAction Stop
                    }
                }

                & $npmCommand install
                if ($LASTEXITCODE -ne 0)
                {
                    throw "npm install failed in '$projectPath' with exit code $LASTEXITCODE."
                }
            }
            finally
            {
                Pop-Location
            }
        }
        catch
        {
            if (-not $Recurse)
            {
                throw
            }

            Write-Error -ErrorRecord $_
        }
    }
}

# Create 'Reinstall-NodeModules' alias only if it doesn't already exist
if (-not (Get-Alias -Name 'Reinstall-NodeModules' -ErrorAction SilentlyContinue))
{
    try
    {
        Write-Verbose "Creating 'Reinstall-NodeModules' alias for Reset-NodeModules"
        Set-Alias -Name 'Reinstall-NodeModules' -Value 'Reset-NodeModules' -Force -ErrorAction Stop
    }
    catch
    {
        Write-Warning "Reset-NodeModules: Could not create 'Reinstall-NodeModules' alias: $($_.Exception.Message)"
    }
}
