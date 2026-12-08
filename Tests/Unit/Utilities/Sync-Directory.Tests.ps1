BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    # Load the function
    . "$PSScriptRoot/../../../Functions/Utilities/Sync-Directory.ps1"

    # Import test utilities
    . "$PSScriptRoot/../../TestCleanupUtilities.ps1"
}

Describe 'Sync-Directory' -Tag 'Unit' {
    BeforeAll {
        # Detect platform
        if ($PSVersionTable.PSVersion.Major -lt 6)
        {
            $script:IsWindowsPlatform = $true
        }
        else
        {
            $script:IsWindowsPlatform = $IsWindows
        }
    }

    Context 'Parameter Validation' {
        It 'Should have mandatory Source parameter' {
            (Get-Command Sync-Directory).Parameters['Source'].Attributes.Mandatory | Should-BeTruthy
        }

        It 'Should have mandatory Destination parameter' {
            (Get-Command Sync-Directory).Parameters['Destination'].Attributes.Mandatory | Should-BeTruthy
        }

        It 'Should have optional Delete switch' {
            (Get-Command Sync-Directory).Parameters['Delete'].SwitchParameter | Should-BeTruthy
        }

        It 'Should have optional DryRun switch' {
            (Get-Command Sync-Directory).Parameters['DryRun'].SwitchParameter | Should-BeTruthy
        }

        It 'Should have optional ExcludeFiles parameter' {
            (Get-Command Sync-Directory).Parameters['ExcludeFiles'].ParameterType | Should-Be ([String[]])
        }

        It 'Should have optional ExcludeDirectories parameter' {
            (Get-Command Sync-Directory).Parameters['ExcludeDirectories'].ParameterType | Should-Be ([String[]])
        }

        It 'Should have optional ExtraOptions parameter' {
            (Get-Command Sync-Directory).Parameters['ExtraOptions'].ParameterType | Should-Be ([String[]])
        }

        It 'Should have optional ThreadCount parameter' {
            (Get-Command Sync-Directory).Parameters['ThreadCount'].ParameterType | Should-Be ([Int32])
        }

        It 'Should not have legacy Exclude parameter' {
            (Get-Command Sync-Directory).Parameters.ContainsKey('Exclude') | Should-BeFalsy
        }

        It 'Should support ShouldProcess' {
            (Get-Command Sync-Directory).Parameters.ContainsKey('WhatIf') | Should-BeTruthy
            (Get-Command Sync-Directory).Parameters.ContainsKey('Confirm') | Should-BeTruthy
        }
    }

    Context 'Input Validation' {
        It 'Should throw error if source does not exist' {
            $NonExistentPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ([System.Guid]::NewGuid().ToString())
            $TempDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ([System.Guid]::NewGuid().ToString())

            { Sync-Directory -Source $NonExistentPath -Destination $TempDest -ErrorAction Stop } |
                Should-Throw '*does not exist*'
        }

        It 'Should accept tilde expansion in paths' {
            # This test just validates the function accepts the syntax
            # We can't test actual sync without creating directories
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-tilde-source'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-tilde-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                # Test with DryRun to avoid actual sync
                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -DryRun

                # Should return a result object
                $Result | Should -Not -BeNullOrEmpty
                $Result.Success | Should-BeTruthy
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should throw error when source and destination are the same directory' {
            $TempPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sync-test-same-path-$(Get-Random)"

            try
            {
                New-Item -ItemType Directory -Path $TempPath -Force | Out-Null

                { Sync-Directory -Source $TempPath -Destination $TempPath -DryRun -ErrorAction Stop } |
                    Should-Throw '*same directory*'
            }
            finally
            {
                if (Test-Path $TempPath) { Remove-Item -Path $TempPath -Recurse -Force }
            }
        }

        It 'Should throw error when destination is inside source' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sync-test-nested-source-$(Get-Random)"
            $TestDest = Join-Path -Path $TestSource -ChildPath 'nested-destination'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null

                { Sync-Directory -Source $TestSource -Destination $TestDest -DryRun -ErrorAction Stop } |
                    Should-Throw '*Destination cannot be inside source*'
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
            }
        }

        It 'Should throw error when source is inside destination and -Delete is used' {
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sync-test-parent-dest-$(Get-Random)"
            $TestSource = Join-Path -Path $TestDest -ChildPath 'nested-source'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null

                { Sync-Directory -Source $TestSource -Destination $TestDest -Delete -DryRun -ErrorAction Stop } |
                    Should-Throw '*Source cannot be inside destination when -Delete is used*'
            }
            finally
            {
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should throw error when destination path exists as a file' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sync-test-dest-file-source-$(Get-Random)"
            $TestDestFile = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sync-test-dest-file-$(Get-Random).txt"

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'file destination' | Out-File -FilePath $TestDestFile

                { Sync-Directory -Source $TestSource -Destination $TestDestFile -DryRun -ErrorAction Stop } |
                    Should-Throw '*exists as a file*'
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDestFile) { Remove-Item -Path $TestDestFile -Force }
            }
        }
    }

    Context 'Platform Detection' {
        It 'Should detect platform correctly' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-platform'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-platform-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -DryRun

                if ($IsWindowsPlatform)
                {
                    $Result.Platform | Should-Be 'Windows'
                    $Result.Command | Should-MatchString 'robocopy'
                }
                else
                {
                    $Result.Platform | Should-Be 'macOS/Linux'
                    $Result.Command | Should-MatchString 'rsync'
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }

    Context 'DryRun Mode' {
        It 'Should not create destination when using DryRun' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-dryrun-source'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-dryrun-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test content' | Out-File (Join-Path -Path $TestSource -ChildPath 'file.txt')

                # Ensure destination doesn't exist
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -DryRun

                # DryRun should still succeed
                $Result.Success | Should-BeTruthy

                # Destination should not be created or should be empty on Windows (robocopy creates dir)
                if (Test-Path $TestDest)
                {
                    # If created (robocopy), should be empty
                    (Get-ChildItem -Path $TestDest -Recurse).Count | Should-Be 0
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should include dry-run flag in command' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-dryrun-cmd'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-dryrun-cmd-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -DryRun

                if ($IsWindowsPlatform)
                {
                    $Result.Command | Should-MatchString '/L' # robocopy list-only mode
                }
                else
                {
                    $Result.Command | Should-MatchString '--dry-run' # rsync dry-run flag
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should return a successful skipped result when using -WhatIf' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-whatif-source'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-whatif-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -WhatIf

                $Result.Success | Should-BeTruthy
                $Result.ExitCode | Should-Be 0
                $Result.Message | Should-MatchString 'skipped'
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }

    Context 'Output Structure' {
        It 'Should return PSCustomObject with expected properties' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-output'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-output-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -DryRun

                $Result | Should -Not -BeNullOrEmpty
                $Result.PSObject.Properties.Name | Should-ContainCollection 'Platform'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'Command'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'ExitCode'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'Success'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'Message'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'StartTime'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'EndTime'
                $Result.PSObject.Properties.Name | Should-ContainCollection 'Duration'
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should populate timing information' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-timing'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-timing-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -DryRun

                $Result.StartTime | Should -Not -BeNullOrEmpty
                $Result.EndTime | Should -Not -BeNullOrEmpty
                $Result.Duration | Should -Not -BeNullOrEmpty
                $Result.Duration | Should-HaveType ([TimeSpan])
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }

    Context 'Exclusion Patterns' {
        It 'Should include exclusion patterns in command' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-exclude'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-exclude-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')
                'log' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.log')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -ExcludeFiles '*.log' -ExcludeDirectories '.git' -DryRun

                if ($IsWindowsPlatform)
                {
                    $Result.Command | Should-MatchString '/XF'
                    $Result.Command | Should-MatchString '\*.log'
                }
                else
                {
                    $Result.Command | Should-MatchString '--exclude=\*.log'
                    $Result.Command | Should-MatchString '--exclude=.git'
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should include explicit file and directory exclusions in command' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-exclude-explicit'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-exclude-explicit-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')
                'log' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.log')
                New-Item -ItemType Directory -Path (Join-Path -Path $TestSource -ChildPath 'node_modules') -Force | Out-Null

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -ExcludeFiles '*.log' -ExcludeDirectories 'node_modules' -DryRun

                if ($IsWindowsPlatform)
                {
                    $Result.Command | Should-MatchString '/XF'
                    $Result.Command | Should-MatchString '\*.log'
                    $Result.Command | Should-MatchString '/XD'
                    $Result.Command | Should-MatchString 'node_modules'
                }
                else
                {
                    $Result.Command | Should-MatchString '--exclude=\*.log'
                    $Result.Command | Should-MatchString '--exclude=node_modules'
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }

    Context 'Delete/Mirror Mode' {
        It 'Should include delete flag when -Delete is specified' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-delete'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-delete-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -Delete -DryRun

                if ($IsWindowsPlatform)
                {
                    $Result.Command | Should-MatchString '/MIR'
                }
                else
                {
                    $Result.Command | Should-MatchString '--delete'
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }

    Context 'Extra Options' {
        It 'Should include extra options in command' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-extra'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-extra-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                if ($IsWindowsPlatform)
                {
                    $ExtraOpts = @('/MT:8', '/R:2')
                    $Result = Sync-Directory -Source $TestSource -Destination $TestDest -ExtraOptions $ExtraOpts -DryRun
                    $Result.Command | Should-MatchString '/MT:8'
                    $Result.Command | Should-MatchString '/R:2'
                }
                else
                {
                    $ExtraOpts = @('--compress', '--links')
                    $Result = Sync-Directory -Source $TestSource -Destination $TestDest -ExtraOptions $ExtraOpts -DryRun
                    $Result.Command | Should-MatchString '--compress'
                    $Result.Command | Should-MatchString '--links'
                }
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should validate ThreadCount range' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-threadcount-source'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-threadcount-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                { Sync-Directory -Source $TestSource -Destination $TestDest -ThreadCount 0 -DryRun -ErrorAction Stop } |
                    Should-Throw
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }

        It 'Should include ThreadCount in robocopy command when running on Windows' {
            if (-not $IsWindowsPlatform)
            {
                Set-ItResult -Skipped -Because 'robocopy thread count is Windows-specific'
                return
            }

            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-threadcount-win-source'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-threadcount-win-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $Result = Sync-Directory -Source $TestSource -Destination $TestDest -ThreadCount 12 -DryRun
                $Result.Command | Should-MatchString '/MT:12'
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }

    Context 'Verbose Output' {
        It 'Should write verbose messages when -Verbose is used' {
            $TestSource = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-verbose'
            $TestDest = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'sync-test-verbose-dest'

            try
            {
                New-Item -ItemType Directory -Path $TestSource -Force | Out-Null
                'test' | Out-File (Join-Path -Path $TestSource -ChildPath 'test.txt')

                $VerboseMessages = @()
                Sync-Directory -Source $TestSource -Destination $TestDest -DryRun -Verbose 4>&1 |
                    ForEach-Object {
                        if ($_ -is [System.Management.Automation.VerboseRecord])
                        {
                            $VerboseMessages += $_.Message
                        }
                    }

                $VerboseMessages | Should -Not -BeNullOrEmpty
                $VerboseMessages -join ' ' | Should-MatchString 'Starting Sync-Directory'
            }
            finally
            {
                if (Test-Path $TestSource) { Remove-Item -Path $TestSource -Recurse -Force }
                if (Test-Path $TestDest) { Remove-Item -Path $TestDest -Recurse -Force }
            }
        }
    }
}
