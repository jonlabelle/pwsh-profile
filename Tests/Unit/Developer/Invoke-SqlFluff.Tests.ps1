#Requires -Modules Pester

<#
.SYNOPSIS
    Unit tests for Invoke-SqlFluff.

.DESCRIPTION
    Validates command selection (local SQLFluff vs Docker fallback), Docker
    prerequisite checks, argument construction, volume mounting, SQL file
    discovery, config file handling, ShouldProcess gating, and exit code behavior.
#>

BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/Developer/Invoke-SqlFluff.ps1"

    # Deterministic shim used by Get-Command mocks so tests do not depend on Docker being installed.
    $script:DockerCommandName = 'pwshDockerTestShim'
    $script:DockerShimInvocations = @()
    $script:SqlFluffCommandName = 'pwshSqlFluffTestShim'
    $script:SqlFluffShimInvocations = @()

    function pwshDockerTestShim
    {
        param(
            [Parameter(ValueFromRemainingArguments = $true)]
            [Object[]]$RemainingArgs
        )

        $argsArray = @($RemainingArgs)
        $script:DockerShimInvocations += , $argsArray

        $global:LASTEXITCODE = 0
        return @('shim output')
    }

    function pwshSqlFluffTestShim
    {
        param(
            [Parameter(ValueFromRemainingArguments = $true)]
            [Object[]]$RemainingArgs
        )

        $argsArray = @($RemainingArgs)
        $script:SqlFluffShimInvocations += , $argsArray

        $global:LASTEXITCODE = 0
        return @('shim output')
    }
}

AfterAll {
    Remove-Item -Path Function:\pwshDockerTestShim -ErrorAction SilentlyContinue
    Remove-Item -Path Function:\pwshSqlFluffTestShim -ErrorAction SilentlyContinue
}

Describe 'Invoke-SqlFluff' {
    BeforeEach {
        $script:TestDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sqlfluff-tests-$(Get-Random)"
        New-Item -Path $script:TestDir -ItemType Directory -Force | Out-Null

        # Reset shim state for each test
        $script:DockerShimInvocations = @()
        $script:SqlFluffShimInvocations = @()

        # Default to Docker fallback mode for deterministic tests unless a test
        # explicitly mocks a local SQLFluff command.
        Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'sqlfluff' } -MockWith { $null }
    }

    AfterEach {
        if (Test-Path -LiteralPath $script:TestDir)
        {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Context 'Prerequisite validation' {
        It 'Throws when Docker is not installed' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith { $null }

            { Invoke-SqlFluff -Mode lint -Path 'test.sql' } | Should-Throw 'Docker is not installed or not available in PATH. Please install Docker and try again.'
        }

        It 'Throws when Docker daemon is not running' {
            function script:pwshDockerTestShimDaemonDown
            {
                param(
                    [Parameter(ValueFromRemainingArguments = $true)]
                    [Object[]]$RemainingArgs
                )

                $argsArray = @($RemainingArgs)
                $script:DockerShimInvocations += , $argsArray

                $global:LASTEXITCODE = 1
                return @('daemon down')
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = 'pwshDockerTestShimDaemonDown'
                    Source = '/usr/local/bin/docker'
                }
            }

            { Invoke-SqlFluff -Mode lint -Path 'test.sql' } | Should-Throw '*daemon is not running*'

            Remove-Item -Path Function:\pwshDockerTestShimDaemonDown -ErrorAction SilentlyContinue
        }
    }

    Context 'Command selection' {
        BeforeEach {
            $script:SqlFile = Join-Path -Path $script:TestDir -ChildPath 'query.sql'
            'SELECT 1' | Set-Content -LiteralPath $script:SqlFile
            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Prefers local SQLFluff when available' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'sqlfluff' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:SqlFluffCommandName
                    Source = '/usr/local/bin/sqlfluff'
                }
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $script:SqlFluffShimInvocations.Count | Should-Be 1
            $script:DockerShimInvocations.Count | Should-Be 0
        }

        It 'Skips Docker prerequisite checks when local SQLFluff is available' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'sqlfluff' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:SqlFluffCommandName
                    Source = '/usr/local/bin/sqlfluff'
                }
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith { $null }

            { Invoke-SqlFluff -Mode lint -Path $script:SqlFile } | Should -Not -Throw
            Should-Invoke -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -Times 0 -Exactly
        }

        It 'Falls back to Docker when local SQLFluff is not available' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $script:SqlFluffShimInvocations.Count | Should-Be 0
        }

        It 'Uses Docker when Runtime is explicitly set to Docker' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'sqlfluff' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:SqlFluffCommandName
                    Source = '/usr/local/bin/sqlfluff'
                }
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -Runtime Docker | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $script:SqlFluffShimInvocations.Count | Should-Be 0
        }

        It 'Uses local SQLFluff when Runtime is explicitly set to Local' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'sqlfluff' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:SqlFluffCommandName
                    Source = '/usr/local/bin/sqlfluff'
                }
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith { $null }

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -Runtime Local | Out-Null

            $script:SqlFluffShimInvocations.Count | Should-Be 1
            $script:DockerShimInvocations.Count | Should-Be 0
        }
    }

    Context 'Parameter validation' {
        It 'Rejects invalid Mode "<Value>"' -ForEach @(
            @{ Value = 'check' }
            @{ Value = 'analyze' }
            @{ Value = '' }
        ) {
            { Invoke-SqlFluff -Mode $Value -Path 'test.sql' } | Should-Throw
        }

        It 'Accepts valid Mode "<Value>"' -ForEach @(
            @{ Value = 'lint' }
            @{ Value = 'fix' }
            @{ Value = 'format' }
        ) {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            $sqlFile = Join-Path -Path $script:TestDir -ChildPath 'test.sql'
            'SELECT 1' | Set-Content -LiteralPath $sqlFile

            Push-Location $script:TestDir
            try
            {
                { Invoke-SqlFluff -Mode $Value -Path $sqlFile -Confirm:$false } | Should -Not -Throw '*Cannot validate argument*'
            }
            finally
            {
                Pop-Location
            }
        }

        It 'Rejects empty Path' {
            { Invoke-SqlFluff -Mode lint -Path '' } | Should-Throw
        }

        It 'Rejects using Path and LiteralPath together' {
            { Invoke-SqlFluff -Mode lint -Path 'test.sql' -LiteralPath 'test.sql' } | Should-Throw
        }

        It 'Rejects empty ImageTag' {
            { Invoke-SqlFluff -Mode lint -Path 'test.sql' -ImageTag '' } | Should-Throw
        }

        It 'Rejects invalid Runtime' {
            { Invoke-SqlFluff -Mode lint -Path 'test.sql' -Runtime 'Container' } | Should-Throw
        }
    }

    Context 'Explicit runtime prerequisites' {
        It 'Throws when Runtime is Local and local SQLFluff is not installed' {
            { Invoke-SqlFluff -Mode lint -Path 'test.sql' -Runtime Local } | Should-Throw 'SQLFluff is not installed or not available in PATH. Install SQLFluff or use -Runtime Docker.'
        }

        It 'Throws when Runtime is Docker and Docker is not installed even if local SQLFluff is available' {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'sqlfluff' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:SqlFluffCommandName
                    Source = '/usr/local/bin/sqlfluff'
                }
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith { $null }

            { Invoke-SqlFluff -Mode lint -Path 'test.sql' -Runtime Docker } | Should-Throw 'Docker is not installed or not available in PATH. Please install Docker and try again.'
        }
    }

    Context 'Docker argument construction' {
        BeforeEach {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            # Create a SQL file for testing
            $script:SqlFile = Join-Path -Path $script:TestDir -ChildPath 'query.sql'
            'SELECT 1' | Set-Content -LiteralPath $script:SqlFile

            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Passes the correct mode "<Mode>" to SQLFluff' -ForEach @(
            @{ Mode = 'lint' }
            @{ Mode = 'fix' }
            @{ Mode = 'format' }
        ) {
            Invoke-SqlFluff -Mode $Mode -Path $script:SqlFile -Confirm:$false | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection $Mode
        }

        It 'Uses -i and --rm flags for docker run' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection '-i'
            $runCall | Should-ContainCollection '--rm'
        }

        It 'Mounts the working directory as /sql volume' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection '-v'
            $volArg = $runCall | Where-Object { $_ -match ':/sql$' }
            $volArg | Should -Not -BeNullOrEmpty
        }

        It 'Uses correct image reference with default tag' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection 'sqlfluff/sqlfluff:latest'
        }

        It 'Uses correct image reference with custom tag' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -ImageTag '3.0.0' | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection 'sqlfluff/sqlfluff:3.0.0'
        }

        It 'Passes --dialect with the correct value' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -Dialect tsql | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection '--dialect'
            $runCall | Should-ContainCollection 'tsql'
        }

        It 'Defaults to --dialect ansi when no config file and no dialect are provided' {
            Mock -CommandName Test-Path {
                param([string[]]$LiteralPath, [string[]]$Path, [string]$PathType)
                if ($PathType -eq 'Container') { return $false }
                return $true
            }
            Mock -CommandName Test-Path -ParameterFilter {
                $LiteralPath -and $LiteralPath -match '(^|[\\/])\.sqlfluff$'
            } -MockWith { $false }

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection '--dialect'
            $runCall | Should-ContainCollection 'ansi'
        }

        It 'Appends additional arguments' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -AdditionalArgs '--exclude-rules', 'LT01' | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection '--exclude-rules'
            $runCall | Should-ContainCollection 'LT01'
        }

        It 'Includes relative SQL file path in docker args' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection 'query.sql'
        }
    }

    Context 'Config file handling' {
        BeforeEach {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            $script:SqlFile = Join-Path -Path $script:TestDir -ChildPath 'query.sql'
            'SELECT 1' | Set-Content -LiteralPath $script:SqlFile

            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Mounts config file and passes --config when config exists' {
            $configFile = Join-Path -Path $script:TestDir -ChildPath '.sqlfluff'
            '[sqlfluff]' | Set-Content -LiteralPath $configFile

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -ConfigPath $configFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection '--config'
            $runCall | Should-ContainCollection '/config/.sqlfluff'

            # Verify the volume mount for the config file
            $volArgs = @()
            for ($i = 0; $i -lt $runCall.Count; $i++)
            {
                if ($runCall[$i] -eq '-v' -and ($i + 1) -lt $runCall.Count)
                {
                    $volArgs += $runCall[$i + 1]
                }
            }
            $configMount = $volArgs | Where-Object { $_ -match ':/config/' }
            $configMount | Should -Not -BeNullOrEmpty
        }

        It 'Does not pass a default dialect when a config file is provided and -Dialect is omitted' {
            $configFile = Join-Path -Path $script:TestDir -ChildPath '.sqlfluff'
            '[sqlfluff]' | Set-Content -LiteralPath $configFile

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile -ConfigPath $configFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-NotContainCollection '--dialect'
        }

        It 'Throws when explicitly specified config file does not exist' {
            { Invoke-SqlFluff -Mode lint -Path $script:SqlFile -ConfigPath '/nonexistent/.sqlfluff' } | Should-Throw 'Config file not found*'
        }

        It 'Throws when explicitly specified config path does not exist' {
            $missingConfig = Join-Path -Path (Join-Path -Path $script:TestDir -ChildPath 'no-such-dir') -ChildPath '.sqlfluff'

            { Invoke-SqlFluff -Mode lint -Path $script:SqlFile -ConfigPath $missingConfig } | Should-Throw 'Config file not found*'
        }

        It 'Runs without --config when default config is not found' {
            # Point default config to a path that doesn't exist by not passing -ConfigPath
            # We can't easily override the default, so instead verify behavior when config exists
            # by checking that --config is absent when no config file is mounted.

            # Create a mock scenario where the default config doesn't exist
            # The function defaults to $HOME/.sqlfluff - we just check args don't include --config
            # when no config is explicitly provided and no default exists.
            Mock -CommandName Test-Path {
                param([string[]]$LiteralPath, [string[]]$Path, [string]$PathType)
                if ($PathType -eq 'Container') { return $false }
                return $true
            }
            Mock -CommandName Test-Path -ParameterFilter { $LiteralPath -and $LiteralPath -match '(^|[\\/])\.sqlfluff$' } -MockWith { $false }

            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            if ($runCall)
            {
                $runCall | Should-NotContainCollection '--config'
            }
        }
    }

    Context 'SQL file discovery' {
        BeforeEach {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Discovers *.sql files when no Path is provided' {
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'a.sql')
            'SELECT 2' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'b.sql')

            Invoke-SqlFluff -Mode lint | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 2
        }

        It 'Warns when no *.sql files are found in working directory' {
            # Empty TestDir has no SQL files
            $result = Invoke-SqlFluff -Mode lint 3>&1

            $warnings = @($result | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $warnings.Count | Should-BeGreaterThan 0
            $warnings[0].Message | Should-BeLikeString '*No *.sql files found*'
        }

        It 'Expands directories to contained *.sql files' {
            $subDir = Join-Path -Path $script:TestDir -ChildPath 'subdir'
            New-Item -Path $subDir -ItemType Directory -Force | Out-Null
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $subDir -ChildPath 'inner.sql')

            Invoke-SqlFluff -Mode lint -Path $subDir | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 1
        }

        It 'Discovers files recursively with -Recurse' {
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'top.sql')
            $subDir = Join-Path -Path $script:TestDir -ChildPath 'nested'
            New-Item -Path $subDir -ItemType Directory -Force | Out-Null
            'SELECT 2' | Set-Content -LiteralPath (Join-Path -Path $subDir -ChildPath 'deep.sql')

            Invoke-SqlFluff -Mode lint -Recurse | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 2
        }

        It 'Expands wildcard Path patterns to matching SQL files' {
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'a.sql')
            'SELECT 2' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'b.sql')
            'SELECT 3' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'c.txt')

            Invoke-SqlFluff -Mode lint -Path '*.sql' | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 2
        }

        It 'Expands wildcard Path patterns recursively with -Recurse' {
            $subDir = Join-Path -Path (Join-Path -Path $script:TestDir -ChildPath 'nested') -ChildPath 'deeper'
            New-Item -Path $subDir -ItemType Directory -Force | Out-Null
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $subDir -ChildPath 'one.sql')
            'SELECT 2' | Set-Content -LiteralPath (Join-Path -Path $subDir -ChildPath 'two.sql')

            Invoke-SqlFluff -Mode lint -Path '*.sql' -Recurse | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 2
        }

        It 'Treats wildcard characters literally with LiteralPath' {
            $specialName = 'report[1].sql'
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath $specialName)

            Invoke-SqlFluff -Mode lint -LiteralPath $specialName | Out-Null

            $runCall = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' } | Select-Object -First 1
            $runCall | Should -Not -BeNullOrEmpty
            $runCall | Should-ContainCollection $specialName
        }
    }

    Context 'Exit code handling' {
        BeforeEach {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            $script:SqlFile = Join-Path -Path $script:TestDir -ChildPath 'query.sql'
            'SELECT 1' | Set-Content -LiteralPath $script:SqlFile

            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Returns exit code 0 on success' {
            $result = @(Invoke-SqlFluff -Mode lint -Path $script:SqlFile)

            $result[-1] | Should-Be 0
        }

        It 'Returns non-zero exit code on lint violations and writes warning' {
            function script:pwshDockerTestShimFail
            {
                param(
                    [Parameter(ValueFromRemainingArguments = $true)]
                    [Object[]]$RemainingArgs
                )

                $argsArray = @($RemainingArgs)
                $script:DockerShimInvocations += , $argsArray

                if ($argsArray.Count -gt 0 -and $argsArray[0] -eq 'run')
                {
                    $global:LASTEXITCODE = 1
                    return @('violation output')
                }
                $global:LASTEXITCODE = 0
                return @('info output')
            }

            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = 'pwshDockerTestShimFail'
                    Source = '/usr/local/bin/docker'
                }
            }

            $result = @(Invoke-SqlFluff -Mode lint -Path $script:SqlFile 3>&1)

            $exitCode = $result | Where-Object { $_ -is [Int32] -or $_ -is [Int64] }
            $exitCode | Should-Be 1

            Remove-Item -Path Function:\pwshDockerTestShimFail -ErrorAction SilentlyContinue
        }
    }

    Context 'ShouldProcess gating' {
        BeforeEach {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            $script:SqlFile = Join-Path -Path $script:TestDir -ChildPath 'query.sql'
            'SELECT 1' | Set-Content -LiteralPath $script:SqlFile

            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Does not execute Docker run when -WhatIf is specified for fix mode' {
            Invoke-SqlFluff -Mode fix -Path $script:SqlFile -WhatIf | Out-Null

            $runCalls = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' }
            $runCalls | Should -BeNullOrEmpty
        }

        It 'Does not execute Docker run when -WhatIf is specified for format mode' {
            Invoke-SqlFluff -Mode format -Path $script:SqlFile -WhatIf | Out-Null

            $runCalls = $script:DockerShimInvocations | Where-Object { $_ -contains 'run' }
            $runCalls | Should -BeNullOrEmpty
        }

        It 'Executes Docker run for lint mode without ShouldProcess prompt' {
            Invoke-SqlFluff -Mode lint -Path $script:SqlFile | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 1
        }
    }

    Context 'Pipeline input' {
        BeforeEach {
            Mock -CommandName Get-Command -ParameterFilter { $Name -eq 'docker' } -MockWith {
                [PSCustomObject]@{
                    Name = $script:DockerCommandName
                    Source = '/usr/local/bin/docker'
                }
            }

            Push-Location $script:TestDir
        }

        AfterEach {
            Pop-Location
        }

        It 'Accepts FileInfo objects from pipeline' {
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'piped.sql')

            Get-ChildItem -Path $script:TestDir -Filter '*.sql' | Invoke-SqlFluff -Mode lint | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 1
        }

        It 'Processes multiple files from pipeline' {
            'SELECT 1' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'one.sql')
            'SELECT 2' | Set-Content -LiteralPath (Join-Path -Path $script:TestDir -ChildPath 'two.sql')

            Get-ChildItem -Path $script:TestDir -Filter '*.sql' | Invoke-SqlFluff -Mode lint | Out-Null

            $runCalls = @($script:DockerShimInvocations | Where-Object { $_ -contains 'run' })
            $runCalls.Count | Should-Be 2
        }
    }
}
