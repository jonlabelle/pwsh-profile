#Requires -Modules Pester

<#
.SYNOPSIS
    Unit tests for Copy-Directory function.

.DESCRIPTION
    Tests the Copy-Directory function which copies directories recursively
    with support for excluding specific directories and controlling how existing files
    are handled.

.NOTES
    These tests verify:
    - Parameter validation and defaults
    - UpdateMode enum handling (Skip, Overwrite, IfNewer, Prompt)
    - Path resolution (relative, absolute, ~)
    - Directory exclusion logic
    - File handling modes
    - Output object format
    - Error handling
#>

BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    # Import the function under test
    . "$PSScriptRoot/../../../Functions/Utilities/Copy-Directory.ps1"
}

Describe 'Copy-Directory' {
    Context 'Parameter Validation' {
        It 'Should have mandatory Source parameter' {
            $command = Get-Command Copy-Directory
            $sourceParam = $command.Parameters['Source']
            $sourceParam.Attributes.Mandatory | Should-ContainCollection $true
        }

        It 'Should have mandatory Destination parameter' {
            $command = Get-Command Copy-Directory
            $destParam = $command.Parameters['Destination']
            $destParam.Attributes.Mandatory | Should-ContainCollection $true
        }

        It 'Should have optional ExcludeDirectories parameter' {
            $command = Get-Command Copy-Directory
            $excludeParam = $command.Parameters['ExcludeDirectories']
            $excludeParam.Attributes.Mandatory | Should-NotContainCollection $true
        }

        It 'Should have optional ExcludeFiles parameter' {
            $command = Get-Command Copy-Directory
            $excludeParam = $command.Parameters['ExcludeFiles']
            $excludeParam.Attributes.Mandatory | Should-NotContainCollection $true
        }

        It 'Should have UpdateMode parameter with correct default' {
            $command = Get-Command Copy-Directory
            $updateModeParam = $command.Parameters['UpdateMode']
            $updateModeParam | Should -Not -BeNullOrEmpty
        }

        It 'Should validate UpdateMode parameter has correct values' {
            $command = Get-Command Copy-Directory
            $updateModeParam = $command.Parameters['UpdateMode']
            $validateSet = $updateModeParam.Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] }
            $validateSet.ValidValues | Should-ContainCollection 'Skip'
            $validateSet.ValidValues | Should-ContainCollection 'Overwrite'
            $validateSet.ValidValues | Should-ContainCollection 'IfNewer'
            $validateSet.ValidValues | Should-ContainCollection 'Prompt'
            $validateSet.ValidValues.Count | Should-Be 4
        }

        It 'Should support ShouldProcess (WhatIf/Confirm)' {
            $command = Get-Command Copy-Directory
            $command.Parameters.ContainsKey('WhatIf') | Should-Be $true
            $command.Parameters.ContainsKey('Confirm') | Should-Be $true
        }

        It 'Should expose optional Recurse switch' {
            $command = Get-Command Copy-Directory
            $recurseParam = $command.Parameters['Recurse']
            $recurseParam | Should -Not -BeNullOrEmpty
            $recurseParam.Attributes.Mandatory | Should-NotContainCollection $true
        }

        It 'Should have optional ThrottleLimit parameter' {
            $command = Get-Command Copy-Directory
            $throttleParam = $command.Parameters['ThrottleLimit']
            $throttleParam | Should -Not -BeNullOrEmpty
            $throttleParam.Attributes.Mandatory | Should-NotContainCollection $true
        }

        It 'Should have ThrottleLimit parameter with ValidateRange(1,32)' {
            $command = Get-Command Copy-Directory
            $throttleParam = $command.Parameters['ThrottleLimit']
            $validateRange = $throttleParam.Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateRangeAttribute] }
            $validateRange | Should -Not -BeNullOrEmpty
            $validateRange.MinRange | Should-Be 1
            $validateRange.MaxRange | Should-Be 32
        }

        It 'Should have ThrottleLimit parameter type Int32' {
            $command = Get-Command Copy-Directory
            $throttleParam = $command.Parameters['ThrottleLimit']
            $throttleParam.ParameterType | Should-Be ([Int32])
        }
    }

    Context 'ThrottleLimit Parameter' {
        It 'Should accept ThrottleLimit of 1 (sequential mode)' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'throttle1_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'throttle1_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path "$testSource\test.txt"

            { Copy-Directory -Source $testSource -Destination $testDest -ThrottleLimit 1 } | Should -Not -Throw
            Test-Path "$testDest\test.txt" | Should-BeTruthy
        }

        It 'Should accept ThrottleLimit of 8' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'throttle8_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'throttle8_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path "$testSource\test.txt"

            { Copy-Directory -Source $testSource -Destination $testDest -ThrottleLimit 8 } | Should -Not -Throw
            Test-Path "$testDest\test.txt" | Should-BeTruthy
        }

        It 'Should accept ThrottleLimit of 32 (maximum)' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'throttle32_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'throttle32_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path "$testSource\test.txt"

            { Copy-Directory -Source $testSource -Destination $testDest -ThrottleLimit 32 } | Should -Not -Throw
            Test-Path "$testDest\test.txt" | Should-BeTruthy
        }

        It 'Should reject ThrottleLimit of 0' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'throttle0_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'throttle0_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null

            { Copy-Directory -Source $testSource -Destination $testDest -ThrottleLimit 0 } | Should-Throw
        }

        It 'Should reject ThrottleLimit greater than 32' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'throttle33_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'throttle33_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null

            { Copy-Directory -Source $testSource -Destination $testDest -ThrottleLimit 33 } | Should-Throw
        }

        It 'Should disable parallel processing when UpdateMode is Prompt' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'prompt_parallel_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'prompt_parallel_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path "$testSource\test.txt"

            # Prompt mode with ThrottleLimit > 1 should still work (parallel is disabled internally)
            { Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Prompt -ThrottleLimit 8 -WhatIf } | Should -Not -Throw
        }

        It 'Should copy files correctly with parallel processing' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'parallel_copy_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'parallel_copy_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null

            # Create multiple files to trigger parallel processing
            1..10 | ForEach-Object {
                "content $_" | Set-Content -Path "$testSource\file$_.txt"
            }

            $result = Copy-Directory -Source $testSource -Destination $testDest -ThrottleLimit 4

            $result.TotalFiles | Should-Be 10
            1..10 | ForEach-Object {
                Test-Path "$testDest\file$_.txt" | Should-BeTruthy
                (Get-Content -Path "$testDest\file$_.txt") | Should-Be "content $_"
            }
        }

        It 'Should produce identical results with sequential and parallel modes' {
            $testSourceSeq = Join-Path -Path $TestDrive -ChildPath 'seq_mode_source'
            $testDestSeq = Join-Path -Path $TestDrive -ChildPath 'seq_mode_dest'
            $testSourcePar = Join-Path -Path $TestDrive -ChildPath 'par_mode_source'
            $testDestPar = Join-Path -Path $TestDrive -ChildPath 'par_mode_dest'

            # Create identical source structures
            New-Item -ItemType Directory -Path $testSourceSeq -Force | Out-Null
            New-Item -ItemType Directory -Path $testSourcePar -Force | Out-Null
            1..5 | ForEach-Object {
                "content $_" | Set-Content -Path "$testSourceSeq\file$_.txt"
                "content $_" | Set-Content -Path "$testSourcePar\file$_.txt"
            }

            $resultSeq = Copy-Directory -Source $testSourceSeq -Destination $testDestSeq -ThrottleLimit 1
            $resultPar = Copy-Directory -Source $testSourcePar -Destination $testDestPar -ThrottleLimit 4

            $resultSeq.TotalFiles | Should-Be $resultPar.TotalFiles
            $resultSeq.FilesSkipped | Should-Be $resultPar.FilesSkipped
            $resultSeq.FilesOverwritten | Should-Be $resultPar.FilesOverwritten
        }
    }

    Context 'Non-recursive behavior' {
        It 'Should skip subdirectories when Recurse is not specified' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'nonrecursive_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'nonrecursive_dest'

            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path -Path $testSource -ChildPath 'subdir') -Force | Out-Null
            'root content' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'root.txt')
            'nested content' | Set-Content -Path (Join-Path -Path (Join-Path -Path $testSource -ChildPath 'subdir') -ChildPath 'nested.txt')

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip

            Test-Path (Join-Path -Path $testDest -ChildPath 'root.txt') | Should-BeTruthy
            Test-Path (Join-Path -Path (Join-Path -Path $testDest -ChildPath 'subdir') -ChildPath 'nested.txt') | Should-BeFalsy
            $result.TotalDirectories | Should-Be 0
        }
    }

    Context 'UpdateMode Parameter' {
        It 'Should default to Skip mode' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'default_mode_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'default_mode_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path "$testSource\test.txt"

            # Create destination file first
            New-Item -ItemType Directory -Path $testDest -Force | Out-Null
            'old content' | Set-Content -Path "$testDest\test.txt"

            $result = Copy-Directory -Source $testSource -Destination $testDest -Recurse

            $result.FilesSkipped | Should-Be 1
            (Get-Content -Path "$testDest\test.txt") | Should-Be 'old content'
        }
        It 'Should return PSCustomObject with expected properties' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'destination'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip -Recurse

            $result | Should -Not -BeNullOrEmpty
            $result.PSObject.Properties.Name | Should-ContainCollection 'TotalFiles'
            $result.PSObject.Properties.Name | Should-ContainCollection 'TotalDirectories'
            $result.PSObject.Properties.Name | Should-ContainCollection 'ExcludedDirectories'
            $result.PSObject.Properties.Name | Should-ContainCollection 'FilesSkipped'
            $result.PSObject.Properties.Name | Should-ContainCollection 'FilesOverwritten'
            $result.PSObject.Properties.Name | Should-ContainCollection 'Duration'
        }

        It 'Should have correct property types' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'destination'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip -Recurse

            $result.TotalFiles | Should-HaveType ([Int32])
            $result.TotalDirectories | Should-HaveType ([Int32])
            $result.ExcludedDirectories | Should-HaveType ([Int32])
            $result.FilesSkipped | Should-HaveType ([Int32])
            $result.FilesOverwritten | Should-HaveType ([Int32])
            $result.Duration | Should-HaveType ([TimeSpan])
        }

        It 'Should have zero values for empty source directory' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'empty_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'empty_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip -Recurse

            $result.TotalFiles | Should-Be 0
            $result.TotalDirectories | Should-Be 0
            $result.ExcludedDirectories | Should-Be 0
            $result.FilesSkipped | Should-Be 0
            $result.FilesOverwritten | Should-Be 0
        }
    }

    Context 'Path Resolution' {
        It 'Should handle absolute paths' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'absolute_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'absolute_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'test content' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'test.txt')

            { Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip -Recurse } | Should -Not -Throw

            Test-Path $testDest | Should-Be $true
        }

        It 'Should handle relative paths' {
            $originalLocation = Get-Location
            try
            {
                Set-Location -Path $TestDrive
                New-Item -ItemType Directory -Path 'relative_source' -Force | Out-Null
                'test' | Set-Content -Path 'relative_source\test.txt'

                { Copy-Directory -Source './relative_source' -Destination './relative_dest' -UpdateMode Skip -Recurse } | Should -Not -Throw

                Test-Path 'relative_dest' | Should-Be $true
            }
            finally
            {
                Set-Location -Path $originalLocation
            }
        }

        It 'Should throw error for non-existent source directory' {
            $nonExistentSource = Join-Path -Path $TestDrive -ChildPath 'non_existent'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'dest'

            { Copy-Directory -Source $nonExistentSource -Destination $testDest -UpdateMode Skip -Recurse } | Should-Throw
        }

        It 'Should throw when source and destination are the same directory' {
            $testPath = Join-Path -Path $TestDrive -ChildPath 'same_path'
            New-Item -ItemType Directory -Path $testPath -Force | Out-Null
            'content' | Set-Content -Path (Join-Path -Path $testPath -ChildPath 'test.txt')

            {
                Copy-Directory -Source $testPath -Destination $testPath -UpdateMode Skip -Recurse
            } | Should-Throw -ExceptionMessage '*same directory*'
        }

        It 'Should throw when recursive destination is inside source' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'nested_source_guard'
            $testDest = Join-Path -Path $testSource -ChildPath 'backup'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'test.txt')

            {
                Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip -Recurse
            } | Should-Throw -ExceptionMessage '*inside the source directory*'
        }

        It 'Should throw when destination path exists as a file' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'source_for_file_dest'
            $testDestFile = Join-Path -Path $TestDrive -ChildPath 'destination_file.txt'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'content' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'test.txt')
            'not a directory' | Set-Content -Path $testDestFile

            {
                Copy-Directory -Source $testSource -Destination $testDestFile -UpdateMode Skip
            } | Should-Throw -ExceptionMessage '*exists as a file*'
        }

        It 'Should allow non-recursive copy when destination is inside source' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'nonrecursive_nested_source'
            $testDest = Join-Path -Path $testSource -ChildPath 'backup'
            New-Item -ItemType Directory -Path "$testSource\subdir" -Force | Out-Null
            'root content' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'root.txt')
            'nested content' | Set-Content -Path (Join-Path -Path (Join-Path -Path $testSource -ChildPath 'subdir') -ChildPath 'nested.txt')

            {
                Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip
            } | Should -Not -Throw

            Test-Path (Join-Path -Path $testDest -ChildPath 'root.txt') | Should-BeTruthy
            Test-Path (Join-Path -Path (Join-Path -Path $testDest -ChildPath 'subdir') -ChildPath 'nested.txt') | Should-BeFalsy
        }
    }

    Context 'Directory Exclusion' {
        It 'Should exclude specified directories' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'exclude_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\.git" -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\include" -Force | Out-Null
            'test' | Set-Content -Path "$testSource\.git\config"
            'test' | Set-Content -Path "$testSource\include\file.txt"

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeDirectories '.git' -UpdateMode Skip -Recurse

            $result.ExcludedDirectories | Should-Be 1
            Test-Path "$testDest\.git" | Should-Be $false
            Test-Path "$testDest\include" | Should-Be $true
        }

        It 'Should exclude multiple directories' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'multi_exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'multi_exclude_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\.git" -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\node_modules" -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\bin" -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\src" -Force | Out-Null
            'test' | Set-Content -Path "$testSource\src\main.ps1"

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeDirectories '.git', 'node_modules', 'bin' -UpdateMode Skip -Recurse

            $result.ExcludedDirectories | Should-Be 3
            Test-Path "$testDest\.git" | Should-Be $false
            Test-Path "$testDest\node_modules" | Should-Be $false
            Test-Path "$testDest\bin" | Should-Be $false
            Test-Path "$testDest\src" | Should-Be $true
        }

        It 'Should perform case-insensitive directory exclusion' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'case_exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'case_exclude_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\.GIT" -Force | Out-Null
            'test' | Set-Content -Path "$testSource\.GIT\config"

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeDirectories '.git' -UpdateMode Skip -Recurse

            $result.ExcludedDirectories | Should-Be 1
            Test-Path "$testDest\.GIT" | Should-Be $false
        }

        It 'Should support wildcard directory exclusions' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'wildcard_exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'wildcard_exclude_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\cache-api" -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\cache-ui" -Force | Out-Null
            New-Item -ItemType Directory -Path "$testSource\src" -Force | Out-Null
            'cached' | Set-Content -Path "$testSource\cache-api\one.txt"
            'cached' | Set-Content -Path "$testSource\cache-ui\two.txt"
            'source' | Set-Content -Path "$testSource\src\main.txt"

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeDirectories 'cache-*' -UpdateMode Skip -Recurse

            $result.ExcludedDirectories | Should-Be 2
            Test-Path "$testDest\cache-api" | Should-Be $false
            Test-Path "$testDest\cache-ui" | Should-Be $false
            Test-Path "$testDest\src\main.txt" | Should-Be $true
        }

        It 'Should exclude specified files' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'exclude_files_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'exclude_files_dest'
            $nestedSource = Join-Path -Path $testSource -ChildPath 'nested'

            New-Item -ItemType Directory -Path $nestedSource -Force | Out-Null
            'keep' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'keep.txt')
            'skip' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'secret.txt')
            'nested keep' | Set-Content -Path (Join-Path -Path $nestedSource -ChildPath 'keep.md')
            'nested skip' | Set-Content -Path (Join-Path -Path $nestedSource -ChildPath 'secret.txt')

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeFiles 'secret.txt' -UpdateMode Skip -Recurse

            $result.TotalFiles | Should-Be 2
            Test-Path (Join-Path -Path $testDest -ChildPath 'keep.txt') | Should-BeTruthy
            Test-Path (Join-Path -Path $testDest -ChildPath 'secret.txt') | Should-BeFalsy
            Test-Path (Join-Path -Path (Join-Path -Path $testDest -ChildPath 'nested') -ChildPath 'keep.md') | Should-BeTruthy
            Test-Path (Join-Path -Path (Join-Path -Path $testDest -ChildPath 'nested') -ChildPath 'secret.txt') | Should-BeFalsy
        }

        It 'Should support wildcard file exclusions' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'wildcard_file_exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'wildcard_file_exclude_dest'
            $nestedSource = Join-Path -Path $testSource -ChildPath 'nested'

            New-Item -ItemType Directory -Path $nestedSource -Force | Out-Null
            'keep' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'keep.txt')
            'log root' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'debug.log')
            'log nested' | Set-Content -Path (Join-Path -Path $nestedSource -ChildPath 'trace.log')
            'nested keep' | Set-Content -Path (Join-Path -Path $nestedSource -ChildPath 'data.json')

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeFiles '*.log' -UpdateMode Skip -Recurse

            $result.TotalFiles | Should-Be 2
            Test-Path (Join-Path -Path $testDest -ChildPath 'keep.txt') | Should-BeTruthy
            Test-Path (Join-Path -Path $testDest -ChildPath 'debug.log') | Should-BeFalsy
            Test-Path (Join-Path -Path (Join-Path -Path $testDest -ChildPath 'nested') -ChildPath 'trace.log') | Should-BeFalsy
            Test-Path (Join-Path -Path (Join-Path -Path $testDest -ChildPath 'nested') -ChildPath 'data.json') | Should-BeTruthy
        }

        It 'Should perform case-insensitive file exclusion' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'case_file_exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'case_file_exclude_dest'

            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'skip' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'README.MD')
            'keep' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'notes.txt')

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeFiles 'readme.md' -UpdateMode Skip -Recurse

            $result.TotalFiles | Should-Be 1
            Test-Path (Join-Path -Path $testDest -ChildPath 'README.MD') | Should-BeFalsy
            Test-Path (Join-Path -Path $testDest -ChildPath 'notes.txt') | Should-BeTruthy
        }

        It 'Should exclude files and directories when using native tools' {
            $nativeToolName = if ($IsWindowsPlatform) { 'robocopy' } else { 'rsync' }
            if (-not (Get-Command -Name $nativeToolName -ErrorAction SilentlyContinue))
            {
                Set-ItResult -Skipped -Because "$nativeToolName is not available on this system"
                return
            }

            $testSource = Join-Path -Path $TestDrive -ChildPath 'native_exclude_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'native_exclude_dest'
            $gitDir = Join-Path -Path $testSource -ChildPath '.git'

            New-Item -ItemType Directory -Path $gitDir -Force | Out-Null
            'keep' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'keep.txt')
            'skip' | Set-Content -Path (Join-Path -Path $testSource -ChildPath 'debug.log')
            'git config' | Set-Content -Path (Join-Path -Path $gitDir -ChildPath 'config')

            $result = Copy-Directory -Source $testSource -Destination $testDest -ExcludeDirectories '.git' -ExcludeFiles '*.log' -UpdateMode Skip -Recurse -UseNativeTools

            $result.TotalFiles | Should-Be 1
            Test-Path (Join-Path -Path $testDest -ChildPath 'keep.txt') | Should-BeTruthy
            Test-Path (Join-Path -Path $testDest -ChildPath 'debug.log') | Should-BeFalsy
            Test-Path (Join-Path -Path $testDest -ChildPath '.git') | Should-BeFalsy
        }

        It 'Should accept Skip mode explicitly' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'skip_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'skip_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'new content' | Set-Content -Path "$testSource\test.txt"

            # Create destination file first
            New-Item -ItemType Directory -Path $testDest -Force | Out-Null
            'old content' | Set-Content -Path "$testDest\test.txt"

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Skip -Recurse

            $result.FilesSkipped | Should-Be 1
            (Get-Content -Path "$testDest\test.txt") | Should-Be 'old content'
        }

        It 'Should accept Overwrite mode' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'overwrite_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'overwrite_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'new content' | Set-Content -Path "$testSource\test.txt"

            # Create destination file first
            New-Item -ItemType Directory -Path $testDest -Force | Out-Null
            'old content' | Set-Content -Path "$testDest\test.txt"

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Overwrite -Recurse

            $result.FilesOverwritten | Should-Be 1
            (Get-Content -Path "$testDest\test.txt") | Should-Be 'new content'
        }

        It 'Should accept IfNewer mode' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'ifnewer_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'ifnewer_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'new content' | Set-Content -Path "$testSource\test.txt"

            # Create destination file with older timestamp
            New-Item -ItemType Directory -Path $testDest -Force | Out-Null
            'old content' | Set-Content -Path "$testDest\test.txt"
            (Get-Item -Path "$testDest\test.txt").LastWriteTime = (Get-Date).AddDays(-1)

            $result = Copy-Directory -Source $testSource -Destination $testDest -UpdateMode IfNewer -Recurse

            $result.FilesOverwritten | Should-Be 1
            (Get-Content -Path "$testDest\test.txt") | Should-Be 'new content'
        }

        It 'Should accept Prompt mode' {
            $testSource = Join-Path -Path $TestDrive -ChildPath 'prompt_source'
            $testDest = Join-Path -Path $TestDrive -ChildPath 'prompt_dest'
            New-Item -ItemType Directory -Path $testSource -Force | Out-Null
            'new content' | Set-Content -Path "$testSource\test.txt"

            # Create destination file first
            New-Item -ItemType Directory -Path $testDest -Force | Out-Null
            'old content' | Set-Content -Path "$testDest\test.txt"

            # Mock WhatIf to avoid actual prompt
            Copy-Directory -Source $testSource -Destination $testDest -UpdateMode Prompt -WhatIf -Recurse | Out-Null

            # With -WhatIf, no actual copy happens
            (Get-Content -Path "$testDest\test.txt") | Should-Be 'old content'
        }
    }
}
