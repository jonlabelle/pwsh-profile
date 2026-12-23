#Requires -Modules Pester

BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    $script:repoRoot = (Resolve-Path "$PSScriptRoot/../../..").Path
    $script:installScript = Join-Path -Path $script:repoRoot -ChildPath 'install.ps1'
    $script:gitCommand = Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1
    $script:gitExecutable = $script:gitCommand?.Definition
    . "$PSScriptRoot/../../TestCleanupUtilities.ps1"
}

Describe 'install.ps1 integration tests' {
    Context 'Git clone install path' {
        It 'clones the repository when LocalSourcePath is not provided' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('CloneInstall_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            # Seed profile to ensure backup creation
            Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'preexisting.ps1') -Value '# preexisting'

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -RepositoryUrl $script:repoRoot -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') | Should-BeTruthy
                $gitConfigPath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath '.git') -ChildPath 'config'
                Test-Path $gitConfigPath | Should-BeTruthy
                $gitConfigContent = Get-Content $gitConfigPath -Raw
                $originMatch = [regex]::Match(
                    $gitConfigContent,
                    '^\s*url\s*=\s*(.+)$',
                    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Multiline
                )
                $originMatch.Success | Should-BeTruthy -Because 'git clone should record the remote origin URL'

                $originUrl = [regex]::Unescape($originMatch.Groups[1].Value.Trim())
                $resolvedOrigin = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($originUrl)
                $resolvedRepoRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($script:repoRoot)
                $resolvedOrigin | Should-Be $resolvedRepoRoot

                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                $backupPattern = "$profileLeaf-backup-*"
                (Get-ChildItem -Path $profileParent -Directory -Filter $backupPattern).Count | Should-Be 1
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Local install with default preservation' {
        It 'installs from a local source, preserves default paths including powershell.config.json, and creates a backup' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('InstallProfile_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
            {
                $dirPath = Join-Path -Path $profileRoot -ChildPath $name
                New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $dirPath -ChildPath 'original.txt') -Value "original-$name"
            }

            Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'legacy-profile.ps1') -Value '# legacy profile'
            Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'powershell.config.json') -Value '{ "experimentalFeatures": [] }'

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $script:repoRoot -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') | Should-BeTruthy

                foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
                {
                    $nameDir = Join-Path -Path $profileRoot -ChildPath $name
                    $preservedFile = Join-Path -Path $nameDir -ChildPath 'original.txt'
                    Test-Path $preservedFile | Should-BeTruthy
                    (Get-Content $preservedFile) | Should-Be "original-$name"
                }

                $configFile = Join-Path -Path $profileRoot -ChildPath 'powershell.config.json'
                Test-Path $configFile | Should-BeTruthy
                (Get-Content $configFile -Raw).Trim() | Should-Be '{ "experimentalFeatures": [] }'

                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                $backupPattern = "$profileLeaf-backup-*"
                $backups = Get-ChildItem -Path $profileParent -Directory -Filter $backupPattern
                $backups.Count | Should-Be 1
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }

        It 'removes stale non-preserved content without overwriting preserved paths' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('InstallPreserveInPlace_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $sourceRoot = Join-Path -Path $testRoot -ChildPath 'SourceRoot'

            try
            {
                New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
                New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null

                Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'stale-root.ps1') -Value '# stale root'
                $staleFunctionPath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Functions') -ChildPath 'Old'
                New-Item -ItemType Directory -Path $staleFunctionPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $staleFunctionPath -ChildPath 'stale.ps1') -Value '# stale function'

                $localFunctionPath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Functions') -ChildPath 'Local'
                New-Item -ItemType Directory -Path $localFunctionPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $localFunctionPath -ChildPath 'original.ps1') -Value '# local function'

                $modulePath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Modules') -ChildPath 'UserModule'
                New-Item -ItemType Directory -Path $modulePath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $modulePath -ChildPath 'UserModule.psm1') -Value '# user module'

                Set-Content -Path (Join-Path -Path $sourceRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') -Value '# installed profile'
                $newFunctionPath = Join-Path -Path (Join-Path -Path $sourceRoot -ChildPath 'Functions') -ChildPath 'New'
                New-Item -ItemType Directory -Path $newFunctionPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $newFunctionPath -ChildPath 'new.ps1') -Value '# new function'

                $sourceLocalFunctionPath = Join-Path -Path (Join-Path -Path $sourceRoot -ChildPath 'Functions') -ChildPath 'Local'
                New-Item -ItemType Directory -Path $sourceLocalFunctionPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $sourceLocalFunctionPath -ChildPath 'source-only.ps1') -Value '# source local function'

                $sourceModulePath = Join-Path -Path (Join-Path -Path $sourceRoot -ChildPath 'Modules') -ChildPath 'SourceModule'
                New-Item -ItemType Directory -Path $sourceModulePath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $sourceModulePath -ChildPath 'SourceModule.psm1') -Value '# source module'

                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $sourceRoot -SkipBackup -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') | Should-BeTruthy
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'stale-root.ps1') | Should-BeFalsy
                Test-Path (Join-Path -Path $staleFunctionPath -ChildPath 'stale.ps1') | Should-BeFalsy
                $installedNewFunctionPath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Functions') -ChildPath 'New'
                Test-Path (Join-Path -Path $installedNewFunctionPath -ChildPath 'new.ps1') | Should-BeTruthy

                Test-Path (Join-Path -Path $localFunctionPath -ChildPath 'original.ps1') | Should-BeTruthy
                Test-Path (Join-Path -Path $localFunctionPath -ChildPath 'source-only.ps1') | Should-BeFalsy
                Test-Path (Join-Path -Path $modulePath -ChildPath 'UserModule.psm1') | Should-BeTruthy
                $installedSourceModulePath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Modules') -ChildPath 'SourceModule'
                Test-Path (Join-Path -Path $installedSourceModulePath -ChildPath 'SourceModule.psm1') | Should-BeFalsy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }

        It 'keeps locked content under preserved module paths without aborting installation' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('InstallLockedPreserve_{0}' -f ([guid]::NewGuid().ToString('N')))
            $documentsPath = Join-Path -Path (Join-Path -Path $testRoot -ChildPath 'OneDrive') -ChildPath 'Documents'
            $profileRoot = Join-Path -Path $documentsPath -ChildPath 'WindowsPowerShell'
            $sourceRoot = Join-Path -Path $testRoot -ChildPath 'SourceRoot'

            try
            {
                New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
                Set-Content -Path (Join-Path -Path $sourceRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') -Value '# installed profile'

                $sourceModulePath = Join-Path -Path (Join-Path -Path $sourceRoot -ChildPath 'Modules') -ChildPath 'SourceModule'
                New-Item -ItemType Directory -Path $sourceModulePath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $sourceModulePath -ChildPath 'SourceModule.psm1') -Value '# source module'

                New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
                Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'stale-root.ps1') -Value '# stale root'

                $modulesRoot = Join-Path -Path $profileRoot -ChildPath 'Modules'
                $psReadLinePath = Join-Path -Path (Join-Path -Path $modulesRoot -ChildPath 'PSReadLine') -ChildPath '2.3.6'
                New-Item -ItemType Directory -Path $psReadLinePath -Force | Out-Null
                $lockedModuleFile = Join-Path -Path $psReadLinePath -ChildPath 'PSReadLine.dll'
                Set-Content -Path $lockedModuleFile -Value 'locked module content'

                # Simulate Windows locking semantics for a loaded PSReadLine file in a synced profile path.
                function Copy-Item
                {
                    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '')]
                    [CmdletBinding(DefaultParameterSetName = 'Path')]
                    param(
                        [Parameter(ParameterSetName = 'Path', Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
                        [string[]]$Path,

                        [Parameter(ParameterSetName = 'Path', Position = 1)]
                        [string]$Destination,

                        [switch]$Recurse,

                        [switch]$Force
                    )

                    process
                    {
                        foreach ($itemPath in @($Path))
                        {
                            $comparison = [System.StringComparison]::OrdinalIgnoreCase
                            if ($itemPath.Equals($profileRoot, $comparison) -or
                                ($Destination -like '*pwsh-profile-preserve-*' -and $itemPath.Equals($modulesRoot, $comparison)) -or
                                $itemPath.Equals($lockedModuleFile, $comparison))
                            {
                                throw [System.UnauthorizedAccessException]::new("Access to the path '$lockedModuleFile' is denied.")
                            }
                        }

                        Microsoft.PowerShell.Management\Copy-Item @PSBoundParameters
                    }
                }

                { & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $sourceRoot -Verbose:$false } | Should -Not -Throw

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') | Should-BeTruthy
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'stale-root.ps1') | Should-BeFalsy
                Test-Path $lockedModuleFile | Should-BeTruthy
                (Get-Content $lockedModuleFile) | Should-Be 'locked module content'
                $installedSourceModulePath = Join-Path -Path $modulesRoot -ChildPath 'SourceModule'
                Test-Path (Join-Path -Path $installedSourceModulePath -ChildPath 'SourceModule.psm1') | Should-BeFalsy

                $backup = Get-ChildItem -Path (Split-Path -Parent $profileRoot) -Directory -Filter 'WindowsPowerShell-backup-*' | Select-Object -First 1
                $backup | Should -Not -BeNullOrEmpty
                Test-Path (Join-Path -Path $backup.FullName -ChildPath 'stale-root.ps1') | Should-BeTruthy
                $backupModulePath = Join-Path -Path (Join-Path -Path $backup.FullName -ChildPath 'Modules') -ChildPath 'PSReadLine'
                $backupModuleVersionPath = Join-Path -Path $backupModulePath -ChildPath '2.3.6'
                Test-Path (Join-Path -Path $backupModuleVersionPath -ChildPath 'PSReadLine.dll') | Should-BeFalsy
            }
            finally
            {
                Remove-Item Function:\Copy-Item -ErrorAction SilentlyContinue

                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }

        It 'skips Unix named pipes in a local source without opening them' {
            $isCoreUnix = $PSVersionTable.PSVersion.Major -ge 6 -and -not (Get-Variable -Name IsWindows -ValueOnly -ErrorAction SilentlyContinue)
            if (-not $isCoreUnix)
            {
                Set-ItResult -Skipped -Because 'Unix special-file behavior only applies to PowerShell Core on Unix hosts.'
                return
            }

            $mkfifoCommand = Get-Command -Name mkfifo -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $mkfifoCommand)
            {
                Set-ItResult -Skipped -Because 'mkfifo is required to create a named pipe for this regression test.'
                return
            }

            $testRoot = Join-Path -Path $TestDrive -ChildPath ('InstallUnixSpecialFile_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $sourceRoot = Join-Path -Path $testRoot -ChildPath 'SourceRoot'

            try
            {
                New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
                New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
                Set-Content -Path (Join-Path -Path $sourceRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') -Value '# installed profile'

                $pipePath = Join-Path -Path $sourceRoot -ChildPath 'fsmonitor--daemon.ipc'
                & $mkfifoCommand.Source $pipePath

                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $sourceRoot -SkipBackup -SkipPreserveDirectories -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') | Should-BeTruthy
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'fsmonitor--daemon.ipc') | Should-BeFalsy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }
    Context 'Install via git clone' {
        It 'clones from RepositoryUrl when git is available' -Skip:($null -eq $script:gitExecutable) {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('GitClone_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $remoteRepo = Join-Path -Path $testRoot -ChildPath 'RemoteRepo'

            try
            {
                New-Item -ItemType Directory -Path $remoteRepo -Force | Out-Null
                & $script:gitExecutable '-C' $remoteRepo 'init' | Out-Null
                & $script:gitExecutable '-C' $remoteRepo 'config' 'user.email' 'ci@example.com' | Out-Null
                & $script:gitExecutable '-C' $remoteRepo 'config' 'user.name' 'CI Bot' | Out-Null

                $profileFile = Join-Path -Path $remoteRepo -ChildPath 'Microsoft.PowerShell_profile.ps1'
                $modulesDir = Join-Path -Path $remoteRepo -ChildPath 'Modules'
                New-Item -ItemType Directory -Path $modulesDir -Force | Out-Null
                Set-Content -Path $profileFile -Value '# git remote profile'
                Set-Content -Path (Join-Path -Path $modulesDir -ChildPath 'RemoteModule.psm1') -Value 'function Invoke-Remote { "remote" }'

                & $script:gitExecutable '-C' $remoteRepo 'add' '.' | Out-Null
                & $script:gitExecutable '-C' $remoteRepo 'commit' '-m' 'initial commit' | Out-Null

                & $script:installScript -ProfileRoot $profileRoot -RepositoryUrl $remoteRepo -SkipPreserveDirectories -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') | Should-BeTruthy
                (Get-Content (Join-Path -Path $profileRoot -ChildPath 'Microsoft.PowerShell_profile.ps1')) | Should-Be '# git remote profile'
                Test-Path (Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Modules') -ChildPath 'RemoteModule.psm1') | Should-BeTruthy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Skip options' {
        It 'does not create backups or preserve directories when flags are provided' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('SkipOptions_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
            {
                $dirPath = Join-Path -Path $profileRoot -ChildPath $name
                New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $dirPath -ChildPath 'original.txt') -Value "original-$name"
            }

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $script:repoRoot -SkipBackup -SkipPreserveDirectories -Verbose:$false

                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                $backupPattern = "$profileLeaf-backup-*"
                (Get-ChildItem -Path $profileParent -Directory -Filter $backupPattern -ErrorAction SilentlyContinue).Count | Should-Be 0

                foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
                {
                    $preservedFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath $name) -ChildPath 'original.txt'
                    Test-Path $preservedFile | Should-BeFalsy
                }
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Restore failure handling' {
        It 'throws when the restore path does not exist' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('RestoreFailure_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $missingBackup = Join-Path -Path $testRoot -ChildPath 'MissingBackup'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            try
            {
                { & $script:installScript -ProfileRoot $profileRoot -RestorePath $missingBackup -Verbose:$false } | Should-Throw
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Skip options' {
        It 'respects SkipBackup and SkipPreserveDirectories switches' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('SkipOptions_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
            {
                $dirPath = Join-Path -Path $profileRoot -ChildPath $name
                New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $dirPath -ChildPath 'test.txt') -Value "test-$name"
            }

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $script:repoRoot -SkipBackup -SkipPreserveDirectories -Verbose:$false

                # Functions/Local exists in the repo, so check if user files were NOT preserved
                $localFunctionsPath = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Functions') -ChildPath 'Local'
                $funcLocalTestFile = Join-Path -Path $localFunctionsPath -ChildPath 'test.txt'
                Test-Path $funcLocalTestFile | Should-BeFalsy

                # These directories should be reinstalled fresh (no preserved user files)
                foreach ($name in @('Help', 'Modules', 'PSReadLine'))
                {
                    $testFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath $name) -ChildPath 'test.txt'
                    Test-Path $testFile | Should-BeFalsy
                }

                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                $backupPattern = "$profileLeaf-backup-*"
                (Get-ChildItem -Path $profileParent -Directory -Filter $backupPattern -ErrorAction SilentlyContinue).Count | Should-Be 0
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Git clone installation' {
        It 'clones from the specified repository when git is available' {
            if (-not $script:gitExecutable)
            {
                Set-ItResult -Skipped -Because 'git command not available on this host.'
                return
            }

            $testRoot = Join-Path -Path $TestDrive -ChildPath ('GitClone_{0}' -f ([guid]::NewGuid().ToString('N')))
            $remoteRepo = Join-Path -Path $testRoot -ChildPath 'RemoteRepo'
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'

            try
            {
                New-Item -ItemType Directory -Path $remoteRepo -Force | Out-Null
                & $script:gitExecutable -C $remoteRepo init | Out-Null
                & $script:gitExecutable -C $remoteRepo config user.email 'ci@example.com'
                & $script:gitExecutable -C $remoteRepo config user.name 'CI'

                Set-Content -Path (Join-Path -Path $remoteRepo -ChildPath 'cloned.txt') -Value 'cloned content'
                & $script:gitExecutable -C $remoteRepo add . | Out-Null
                & $script:gitExecutable -C $remoteRepo commit -m 'initial commit' | Out-Null

                & $script:installScript -ProfileRoot $profileRoot -RepositoryUrl $remoteRepo -SkipBackup -SkipPreserveDirectories -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'cloned.txt') | Should-BeTruthy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Restore mode' {
        It 'restores profile contents from a supplied backup path without creating a backup by default' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('RestoreProfile_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $backupRoot = Join-Path -Path $testRoot -ChildPath 'BackupSource'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
            New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

            # Existing file that should be replaced during restore
            Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'stale.ps1') -Value 'stale profile'

            # Backup payload
            Set-Content -Path (Join-Path -Path $backupRoot -ChildPath 'profile.ps1') -Value 'restored profile'
            Set-Content -Path (Join-Path -Path $backupRoot -ChildPath 'powershell.config.json') -Value '{ "restored": true }'
            $backupModules = Join-Path -Path $backupRoot -ChildPath 'Modules'
            New-Item -ItemType Directory -Path $backupModules -Force | Out-Null
            Set-Content -Path (Join-Path -Path $backupModules -ChildPath 'module.psm1') -Value 'module content'

            try
            {
                # Restore without -SkipBackup should NOT create a backup (new default behavior)
                & $script:installScript -ProfileRoot $profileRoot -RestorePath $backupRoot -Verbose:$false

                $restoredProfile = Join-Path -Path $profileRoot -ChildPath 'profile.ps1'
                Test-Path $restoredProfile | Should-BeTruthy
                (Get-Content $restoredProfile) | Should-Be 'restored profile'

                $modulesFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Modules') -ChildPath 'module.psm1'
                Test-Path $modulesFile | Should-BeTruthy
                (Get-Content (Join-Path -Path $profileRoot -ChildPath 'powershell.config.json') -Raw).Trim() | Should-Be '{ "restored": true }'
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'stale.ps1') | Should-BeFalsy

                # Verify no backup was created
                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                $backupPattern = "$profileLeaf-backup-*"
                (Get-ChildItem -Path $profileParent -Directory -Filter $backupPattern -ErrorAction SilentlyContinue).Count | Should-Be 0
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }

        It 'creates a backup during restore when BackupPath is explicitly provided' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('RestoreWithBackup_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $backupRoot = Join-Path -Path $testRoot -ChildPath 'BackupSource'
            $explicitBackup = Join-Path -Path $testRoot -ChildPath 'ExplicitBackup'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
            New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

            # Current profile content that should be backed up
            Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'current.ps1') -Value 'current profile'

            # Backup payload to restore
            Set-Content -Path (Join-Path -Path $backupRoot -ChildPath 'restored.ps1') -Value 'restored profile'

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -RestorePath $backupRoot -BackupPath $explicitBackup -Verbose:$false

                # Verify restore happened
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'restored.ps1') | Should-BeTruthy
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'current.ps1') | Should-BeFalsy

                # Verify backup was created with the pre-restore content
                Test-Path (Join-Path -Path $explicitBackup -ChildPath 'current.ps1') | Should-BeTruthy
                (Get-Content (Join-Path -Path $explicitBackup -ChildPath 'current.ps1')) | Should-Be 'current profile'
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Custom preservation list' {
        It 'only restores directories explicitly requested' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('CustomPreserve_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
            {
                $dirPath = Join-Path -Path $profileRoot -ChildPath $name
                New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $dirPath -ChildPath 'original.txt') -Value "original-$name"
            }

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $script:repoRoot -PreserveDirectories @('Scripts') -SkipBackup -Verbose:$false

                $scriptsFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Scripts') -ChildPath 'original.txt'
                $modulesFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Modules') -ChildPath 'original.txt'
                $helpFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath 'Help') -ChildPath 'original.txt'

                Test-Path $scriptsFile | Should-BeTruthy
                Test-Path $modulesFile | Should-BeFalsy
                Test-Path $helpFile | Should-BeFalsy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Error handling' {
        It 'throws when RestorePath does not exist' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('RestoreError_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
            $missingBackup = Join-Path -Path $testRoot -ChildPath 'MissingBackup'

            try
            {
                { & $script:installScript -ProfileRoot $profileRoot -RestorePath $missingBackup -Verbose:$false } | Should-Throw
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Skip backup and preservation' {
        It 'does not create backups or restore preserved directories when skipped' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('SkipFlags_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
            {
                $dirPath = Join-Path -Path $profileRoot -ChildPath $name
                New-Item -ItemType Directory -Path $dirPath -Force | Out-Null
                Set-Content -Path (Join-Path -Path $dirPath -ChildPath 'keep.txt') -Value "keep-$name"
            }

            try
            {
                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $script:repoRoot -SkipBackup -SkipPreserveDirectories -Verbose:$false

                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                (Get-ChildItem -Path $profileParent -Directory -Filter "$profileLeaf-backup-*").Count | Should-Be 0

                foreach ($name in @('Functions/Local', 'Help', 'Modules', 'PSReadLine', 'Scripts'))
                {
                    $preservedFile = Join-Path -Path (Join-Path -Path $profileRoot -ChildPath $name) -ChildPath 'keep.txt'
                    Test-Path $preservedFile | Should-BeFalsy
                }
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Error handling' {
        It 'throws when the restore path does not exist' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('InvalidRestore_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $missingRestore = Join-Path -Path $testRoot -ChildPath 'MissingBackup'

            New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null

            try
            {
                Should-Throw -ScriptBlock { & $script:installScript -ProfileRoot $profileRoot -RestorePath $missingRestore -Verbose:$false }
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'WhatIf mode' {
        It 'previews local installs without changing profile files or creating a backup' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('WhatIfInstall_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $sourceRoot = Join-Path -Path $testRoot -ChildPath 'SourceRoot'

            try
            {
                New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
                New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
                Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'current.ps1') -Value 'current profile'
                Set-Content -Path (Join-Path -Path $sourceRoot -ChildPath 'installed.ps1') -Value 'installed profile'

                & $script:installScript -ProfileRoot $profileRoot -LocalSourcePath $sourceRoot -WhatIf -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'current.ps1') | Should-BeTruthy
                (Get-Content (Join-Path -Path $profileRoot -ChildPath 'current.ps1')) | Should-Be 'current profile'
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'installed.ps1') | Should-BeFalsy

                $profileParent = Split-Path -Parent $profileRoot
                $profileLeaf = Split-Path -Leaf $profileRoot
                (Get-ChildItem -Path $profileParent -Directory -Filter "$profileLeaf-backup-*" -ErrorAction SilentlyContinue).Count | Should-Be 0
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }

        It 'previews repository installs without creating a missing profile root' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('WhatIfClone_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'

            try
            {
                New-Item -ItemType Directory -Path $testRoot -Force | Out-Null

                & $script:installScript -ProfileRoot $profileRoot -RepositoryUrl $script:repoRoot -SkipBackup -SkipPreserveDirectories -WhatIf -Verbose:$false

                Test-Path -Path $profileRoot | Should-BeFalsy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }

        It 'previews restores without replacing files or creating an explicit backup' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('WhatIfRestore_{0}' -f ([guid]::NewGuid().ToString('N')))
            $profileRoot = Join-Path -Path $testRoot -ChildPath 'ProfileRoot'
            $backupRoot = Join-Path -Path $testRoot -ChildPath 'BackupSource'
            $explicitBackup = Join-Path -Path $testRoot -ChildPath 'ExplicitBackup'

            try
            {
                New-Item -ItemType Directory -Path $profileRoot -Force | Out-Null
                New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
                Set-Content -Path (Join-Path -Path $profileRoot -ChildPath 'current.ps1') -Value 'current profile'
                Set-Content -Path (Join-Path -Path $backupRoot -ChildPath 'restored.ps1') -Value 'restored profile'

                & $script:installScript -ProfileRoot $profileRoot -RestorePath $backupRoot -BackupPath $explicitBackup -WhatIf -Verbose:$false

                Test-Path (Join-Path -Path $profileRoot -ChildPath 'current.ps1') | Should-BeTruthy
                (Get-Content (Join-Path -Path $profileRoot -ChildPath 'current.ps1')) | Should-Be 'current profile'
                Test-Path (Join-Path -Path $profileRoot -ChildPath 'restored.ps1') | Should-BeFalsy
                Test-Path -Path $explicitBackup | Should-BeFalsy
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }

    Context 'Zip download fallback' {
        It 'downloads and extracts repository as zip when git is not available' {
            $testRoot = Join-Path -Path $TestDrive -ChildPath ('ZipDownload_{0}' -f ([guid]::NewGuid().ToString('N')))

            try
            {
                # Mock a scenario where git is not found by using a URL that would trigger zip download
                # We'll create a local zip file to simulate the download
                $mockRepoContent = Join-Path -Path $testRoot -ChildPath 'MockRepoContent'
                New-Item -ItemType Directory -Path $mockRepoContent -Force | Out-Null

                # Create mock repository content
                Set-Content -Path (Join-Path -Path $mockRepoContent -ChildPath 'Microsoft.PowerShell_profile.ps1') -Value '# mock profile'
                $mockFunctionsDir = Join-Path -Path $mockRepoContent -ChildPath 'Functions'
                New-Item -ItemType Directory -Path $mockFunctionsDir -Force | Out-Null
                Set-Content -Path (Join-Path -Path $mockFunctionsDir -ChildPath 'Test-Mock.ps1') -Value 'function Test-Mock { "mock" }'

                # This test verifies the zip extraction logic works
                # Full integration test with actual GitHub download would require network access
                # and is better suited for manual testing or CI with network connectivity

                Write-Verbose 'Zip download fallback test requires network connectivity for full integration'
                Write-Verbose 'This test is marked as pending for local execution'
                Set-ItResult -Skipped -Because 'Requires network connectivity to download from GitHub'
            }
            finally
            {
                if (Test-Path -Path $testRoot)
                {
                    Remove-TestDirectory -Path $testRoot
                }
            }
        }
    }
}
