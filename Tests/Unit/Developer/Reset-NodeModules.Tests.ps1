#Requires -Modules Pester

BeforeAll {
    $script:previousProgressPreference = $Global:ProgressPreference
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/Developer/Remove-NodeModules.ps1"
    . "$PSScriptRoot/../../../Functions/Developer/Reset-NodeModules.ps1"
    . "$PSScriptRoot/../../TestCleanupUtilities.ps1"

    function Invoke-TestNpm
    {
        # Brackets in the current path can break relative -LiteralPath checks in Windows PowerShell 5.1.
        $location = Get-Location
        $script:npmCalls += [PSCustomObject]@{
            Arguments = $args -join ' '
            Location = $location.Path
            HasNodeModules = Test-Path -LiteralPath (Join-Path -Path $location.ProviderPath -ChildPath 'node_modules')
            HasPackageLock = Test-Path -LiteralPath (Join-Path -Path $location.ProviderPath -ChildPath 'package-lock.json')
        }
        $global:LASTEXITCODE = $script:npmExitCode
        'npm output'
    }

    $script:npmShim = Get-Command -Name Invoke-TestNpm -CommandType Function
    $script:originalGetCommand = Get-Command -Name Get-Command -CommandType Cmdlet
    $script:originalRemoveItem = Get-Command -Name Remove-Item -CommandType Cmdlet
}

AfterAll {
    $Global:ProgressPreference = $script:previousProgressPreference
}

Describe 'Reset-NodeModules' -Tag 'Unit' {
    BeforeEach {
        $script:workspacePath = Join-Path -Path $TestDrive -ChildPath ([Guid]::NewGuid().ToString())
        $script:projectPath = Join-Path -Path $script:workspacePath -ChildPath 'project [1]'
        $script:manifestPath = Join-Path -Path $script:projectPath -ChildPath 'package.json'
        $script:nodeModulesPath = Join-Path -Path $script:projectPath -ChildPath 'node_modules'
        $script:packageLockPath = Join-Path -Path $script:projectPath -ChildPath 'package-lock.json'
        $null = New-Item -Path $script:nodeModulesPath -ItemType Directory -Force
        '{}' | Set-Content -LiteralPath $script:manifestPath
        '{}' | Set-Content -LiteralPath $script:packageLockPath

        $script:npmCalls = @()
        $script:npmExitCode = 0
        $script:previousExitCode = $global:LASTEXITCODE
        Mock -CommandName Get-Command -MockWith {
            & $script:originalGetCommand @PesterBoundParameters
        }
        Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'npm' } -MockWith { $script:npmShim }
        Mock -CommandName Write-Host -MockWith {}
    }

    AfterEach {
        $global:LASTEXITCODE = $script:previousExitCode
    }

    It 'Removes only the target dependencies before running npm install in the project' {
        $otherNodeModules = Join-Path -Path (Join-Path -Path $script:workspacePath -ChildPath 'project 1') -ChildPath 'node_modules'
        $null = New-Item -Path $otherNodeModules -ItemType Directory -Force
        $originalLocation = (Get-Location).Path

        Reset-NodeModules -Path $script:projectPath | Should-Be 'npm output'

        $script:npmCalls.Count | Should-Be 1
        $script:npmCalls[0].Arguments | Should-Be 'install'
        $script:npmCalls[0].Location | Should-Be $script:projectPath
        $script:npmCalls[0].HasNodeModules | Should-BeFalsy
        $script:npmCalls[0].HasPackageLock | Should-BeTruthy
        Test-Path -LiteralPath $otherNodeModules | Should-BeTruthy
        (Get-Location).Path | Should-Be $originalLocation
    }

    It 'Installs from the current project when the cleanup targets are already absent' {
        Remove-Item -LiteralPath $script:nodeModulesPath, $script:packageLockPath
        Push-Location -LiteralPath $script:projectPath
        try
        {
            Reset-NodeModules -RemovePackageLock | Out-Null
        }
        finally
        {
            Pop-Location
        }

        $script:npmCalls.Count | Should-Be 1
        $script:npmCalls[0].Location | Should-Be $script:projectPath
    }

    It 'Skips cleanup and install with WhatIf' {
        Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'npm' } -MockWith { $null }

        Reset-NodeModules -Path $script:projectPath -RemovePackageLock -WhatIf

        Test-Path -LiteralPath $script:nodeModulesPath | Should-BeTruthy
        Test-Path -LiteralPath $script:packageLockPath | Should-BeTruthy
        $script:npmCalls.Count | Should-Be 0
        Should-Invoke -CommandName Get-Command -ParameterFilter { $Name -eq 'Remove-NodeModules' -or $Name -eq 'npm' } -Times 0 -Exactly
    }

    It 'Removes the existing package lock before installing when requested' {
        Reset-NodeModules -Path $script:projectPath -RemovePackageLock | Out-Null

        $script:npmCalls.Count | Should-Be 1
        $script:npmCalls[0].HasNodeModules | Should-BeFalsy
        $script:npmCalls[0].HasPackageLock | Should-BeFalsy
    }

    It 'Skips npm and restores the location if the package lock cannot be removed' {
        $originalLocation = (Get-Location).Path
        Mock -CommandName Remove-Item -MockWith {
            & $script:originalRemoveItem @PesterBoundParameters
        }
        Mock -CommandName Remove-Item -ParameterFilter { $LiteralPath -contains $script:packageLockPath } -MockWith {
            throw 'Could not remove package-lock.json'
        }

        { Reset-NodeModules -Path $script:projectPath -RemovePackageLock } | Should-Throw '*Could not remove package-lock.json*'

        $script:npmCalls.Count | Should-Be 0
        (Get-Location).Path | Should-Be $originalLocation
    }

    It 'Requires a project manifest before changing anything' {
        Remove-Item -LiteralPath $script:manifestPath

        { Reset-NodeModules -Path $script:projectPath } | Should-Throw '*No package.json*'

        Test-Path -LiteralPath $script:nodeModulesPath | Should-BeTruthy
        $script:npmCalls.Count | Should-Be 0
    }

    It 'Keeps the existing dependencies when npm is unavailable' {
        Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'npm' } -MockWith { $null }

        { Reset-NodeModules -Path $script:projectPath } | Should-Throw '*npm is not available on PATH*'

        Test-Path -LiteralPath $script:nodeModulesPath | Should-BeTruthy
    }

    It 'Installs after successful cleanup with <Description>' -ForEach @(
        @{ Description = 'no summary'; CleanupOutput = $null }
        @{ Description = 'an object without stats properties'; CleanupOutput = [PSCustomObject]@{ Status = 'Cleaned' } }
        @{ Description = 'a partial summary mixed with other output'; CleanupOutput = @('Cleanup complete', [PSCustomObject]@{ Errors = 0 }) }
    ) {
        Mock -CommandName Remove-NodeModules -MockWith {
            Remove-Item -LiteralPath $script:nodeModulesPath
            $CleanupOutput
        }

        Reset-NodeModules -Path $script:projectPath -ErrorAction Stop | Out-Null

        $script:npmCalls.Count | Should-Be 1
        $script:npmCalls[0].HasNodeModules | Should-BeFalsy
    }

    It 'Skips npm and restores the location when cleanup reports an error among other output' {
        $originalLocation = (Get-Location).Path
        Remove-Item -LiteralPath $script:nodeModulesPath
        Mock -CommandName Remove-NodeModules -MockWith {
            'Cleanup status'
            [PSCustomObject]@{ Errors = 1 }
        }

        { Reset-NodeModules -Path $script:projectPath -RemovePackageLock } | Should-Throw '*Could not clear node_modules*'

        $script:npmCalls.Count | Should-Be 0
        Test-Path -LiteralPath $script:packageLockPath | Should-BeTruthy
        (Get-Location).Path | Should-Be $originalLocation
    }

    It 'Skips npm if the project manifest disappears during cleanup' {
        Mock -CommandName Remove-NodeModules -MockWith {
            Remove-Item -LiteralPath $script:nodeModulesPath, $script:manifestPath
        }

        { Reset-NodeModules -Path $script:projectPath -RemovePackageLock } | Should-Throw '*No package.json*after cleanup*'

        $script:npmCalls.Count | Should-Be 0
        Test-Path -LiteralPath $script:packageLockPath | Should-BeTruthy
    }

    It 'Warns with the searched path when recursion finds no projects' {
        Remove-Item -LiteralPath $script:manifestPath

        Reset-NodeModules -Path $script:workspacePath -Recurse -WarningAction SilentlyContinue -WarningVariable resetWarnings

        @($resetWarnings).Count | Should-Be 1
        $resetWarnings[0].Message | Should-MatchString ([Regex]::Escape($script:workspacePath))
        $script:npmCalls.Count | Should-Be 0
    }

    It 'Reports the npm exit code and restores the location on install failure' {
        $script:npmExitCode = 17
        $originalLocation = (Get-Location).Path

        { Reset-NodeModules -Path $script:projectPath } | Should-Throw '*exit code 17*'

        (Get-Location).Path | Should-Be $originalLocation
    }

    Context 'Recursive reinstall' {
        BeforeEach {
            $script:nestedProjectPath = Join-Path -Path (Join-Path -Path $script:projectPath -ChildPath 'packages') -ChildPath 'app [2]'
            $script:nestedNodeModulesPath = Join-Path -Path $script:nestedProjectPath -ChildPath 'node_modules'
            $null = New-Item -Path $script:nestedNodeModulesPath -ItemType Directory -Force
            '{}' | Set-Content -LiteralPath (Join-Path -Path $script:nestedProjectPath -ChildPath 'package.json')
            '{}' | Set-Content -LiteralPath (Join-Path -Path $script:nestedProjectPath -ChildPath 'package-lock.json')
        }

        It 'Reinstalls dependencies in each discovered project and skips excluded directories' {
            $excludedNodeModules = foreach ($directoryName in @('.git', 'node_modules', 'vendor'))
            {
                $excludedProjectPath = Join-Path -Path $script:workspacePath -ChildPath $directoryName
                $modulesPath = Join-Path -Path $excludedProjectPath -ChildPath 'node_modules'
                $null = New-Item -Path $modulesPath -ItemType Directory -Force
                '{}' | Set-Content -LiteralPath (Join-Path -Path $excludedProjectPath -ChildPath 'package.json')
                $modulesPath
            }

            Reset-NodeModules -Path $script:workspacePath -Recurse -ExcludeDirectory @('.git', 'vendor') -RemovePackageLock -ErrorAction Stop | Out-Null

            Should-Invoke -CommandName Get-Command -ParameterFilter { $Name -eq 'npm' } -Times 1 -Exactly
            $script:npmCalls.Count | Should-Be 2
            $script:npmCalls[0].Location | Should-Be $script:projectPath
            $script:npmCalls[1].Location | Should-Be $script:nestedProjectPath
            $script:npmCalls.HasNodeModules | Should-NotContainCollection $true
            $script:npmCalls.HasPackageLock | Should-NotContainCollection $true
            foreach ($modulesPath in $excludedNodeModules)
            {
                Test-Path -LiteralPath $modulesPath | Should-BeTruthy
            }
        }

        It 'Resets the specified project only when Recurse is omitted' {
            Reset-NodeModules -Path $script:projectPath | Out-Null

            $script:npmCalls.Count | Should-Be 1
            $script:npmCalls[0].Location | Should-Be $script:projectPath
            Test-Path -LiteralPath $script:nestedNodeModulesPath | Should-BeTruthy
        }

        It 'Skips projects reached through directory links in both commands' {
            $linkedProject = Join-Path -Path $TestDrive -ChildPath 'linked-project-target'
            $linkedModules = Join-Path -Path $linkedProject -ChildPath 'node_modules'
            $linkPath = Join-Path -Path $script:workspacePath -ChildPath 'linked-project'
            $null = New-Item -Path $linkedModules -ItemType Directory -Force
            '{}' | Set-Content -LiteralPath (Join-Path -Path $linkedProject -ChildPath 'package.json')
            $linkType = if ($PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows) { 'Junction' } else { 'SymbolicLink' }

            try
            {
                $null = New-Item -Path $linkPath -ItemType $linkType -Target $linkedProject -ErrorAction Stop
            }
            catch
            {
                Set-ItResult -Skipped -Because "Creating a directory link failed: $($_.Exception.Message)"
                return
            }

            try
            {
                Test-Path -LiteralPath (Join-Path -Path $linkPath -ChildPath 'package.json') | Should-BeTruthy
                $cleanup = Remove-NodeModules -Path $script:workspacePath -Recurse -WhatIf -ErrorAction Stop
                $cleanup.TotalProjectsFound | Should-Be 2

                Reset-NodeModules -Path $script:workspacePath -Recurse -ErrorAction Stop | Out-Null

                $script:npmCalls.Count | Should-Be 2
                Test-Path -LiteralPath $linkedModules | Should-BeTruthy
            }
            finally
            {
                Remove-TestSymbolicLink -Path $linkPath
            }
        }

        It 'Previews recursive cleanup and install with WhatIf' {
            Reset-NodeModules -Path $script:workspacePath -Recurse -WhatIf

            $script:npmCalls.Count | Should-Be 0
            Test-Path -LiteralPath $script:nodeModulesPath | Should-BeTruthy
            Test-Path -LiteralPath $script:nestedNodeModulesPath | Should-BeTruthy
        }

        It 'Reports a failed cleanup and continues with the next project' {
            Remove-Item -LiteralPath $script:nodeModulesPath
            'blocked' | Set-Content -LiteralPath $script:nodeModulesPath
            $originalLocation = (Get-Location).Path

            Reset-NodeModules -Path $script:projectPath -Recurse -ErrorAction SilentlyContinue -ErrorVariable resetErrors | Out-Null

            ($resetErrors.Exception.Message -join ' ') | Should-MatchString 'Could not clear node_modules'
            $script:npmCalls.Count | Should-Be 1
            $script:npmCalls[0].Location | Should-Be $script:nestedProjectPath
            (Get-Location).Path | Should-Be $originalLocation
        }
    }
}
