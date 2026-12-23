BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/MediaProcessing/Invoke-FFmpeg.ps1"

    # Check if ffmpeg is available for integration testing
    $script:HasFFmpeg = $null -ne (Get-Command 'ffmpeg' -ErrorAction SilentlyContinue)
}

Describe 'Invoke-FFmpeg' -Tag 'Unit' {
    Context 'Parameter Validation' {
        It 'Should have Recurse parameter' {
            $command = Get-Command Invoke-FFmpeg
            $command.Parameters.ContainsKey('Recurse') | Should-Be $true
        }

        It 'Should not have NoRecursion parameter' {
            $command = Get-Command Invoke-FFmpeg
            $command.Parameters.ContainsKey('NoRecursion') | Should-Be $false
        }

        It 'Should have Exclude parameter' {
            $command = Get-Command Invoke-FFmpeg
            $command.Parameters.ContainsKey('Exclude') | Should-Be $true
        }

        It 'Should have Filter parameter' {
            $command = Get-Command Invoke-FFmpeg
            $command.Parameters.ContainsKey('Filter') | Should-Be $true
        }

        It 'Should not have Extension parameter' {
            $command = Get-Command Invoke-FFmpeg
            $command.Parameters.ContainsKey('Extension') | Should-Be $false
        }

        It 'Should have default Path value' {
            $command = Get-Command Invoke-FFmpeg
            $pathParam = $command.Parameters['Path']
            $pathParam.Attributes.Where({$_ -is [System.Management.Automation.ParameterAttribute]})[0].Mandatory | Should-Be $false
        }
    }

    Context 'Parameter Types' {
        It 'Should have Recurse as Switch parameter' {
            $command = Get-Command Invoke-FFmpeg
            $recurseParam = $command.Parameters['Recurse']
            $recurseParam.ParameterType.Name | Should-Be 'SwitchParameter'
        }

        It 'Should have Exclude as String array parameter' {
            $command = Get-Command Invoke-FFmpeg
            $excludeParam = $command.Parameters['Exclude']
            $excludeParam.ParameterType.Name | Should-Be 'String[]'
        }

        It 'Should have Filter as String array parameter' {
            $command = Get-Command Invoke-FFmpeg
            $filterParam = $command.Parameters['Filter']
            $filterParam.ParameterType.Name | Should-Be 'String[]'
        }
    }

    Context 'Default Parameter Values' {
        It 'Should default Filter to *.mkv' {
            $command = Get-Command Invoke-FFmpeg
            $parameterAst = $command.ScriptBlock.Ast.Find({
                    param($node)
                    $node -is [System.Management.Automation.Language.ParameterAst] -and
                    $node.Name.VariablePath.UserPath -eq 'Filter'
                }, $true)

            $parameterAst.DefaultValue.Extent.Text | Should-Be "@('*.mkv')"
        }
    }

    Context 'Filter Behavior' {
        BeforeAll {
            $script:filterTestRoot = Join-Path -Path $TestDrive -ChildPath 'FFmpegFilterTest'
            New-Item -Path $script:filterTestRoot -ItemType Directory -Force | Out-Null

            New-Item -Path (Join-Path -Path $script:filterTestRoot -ChildPath 'default-video.mkv') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $script:filterTestRoot -ChildPath 'filtered-video.avi') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $script:filterTestRoot -ChildPath 'secondary-video.mov') -ItemType File -Force | Out-Null

            # A leaf path is sufficient because -WhatIf prevents execution.
            $script:fakeFFmpegPath = Join-Path -Path $script:filterTestRoot -ChildPath 'fake-ffmpeg'
            New-Item -Path $script:fakeFFmpegPath -ItemType File -Force | Out-Null
        }

        It 'Should use all supplied Filter values when scanning directories' {
            $information = @()
            $null = Invoke-FFmpeg -Path $script:filterTestRoot -Filter '*.avi', '*.mov' -FFmpegPath $script:fakeFFmpegPath -WhatIf -InformationVariable information
            $messages = ($information | ForEach-Object { $_.MessageData }) -join [Environment]::NewLine

            $messages | Should-MatchString "Processing: 'filtered-video.avi'"
            $messages | Should-MatchString "Processing: 'secondary-video.mov'"
            $messages | Should-NotMatchString 'default-video.mkv'
        }

        It 'Uses the monochrome summary palette and keeps its Boolean result ANSI-free' {
            $script:ThemeHostOutput = [System.Collections.Generic.List[String]]::new()
            Mock -CommandName Write-Host -MockWith {
                if ($null -ne $Object)
                {
                    $script:ThemeHostOutput.Add([String]$Object)
                }
            }

            $result = Invoke-FFmpeg -Path $script:filterTestRoot -Filter '*.avi', '*.mov' -FFmpegPath $script:fakeFFmpegPath -WhatIf
            $escapeCharacter = [String][Char]27
            $ansiPattern = "$escapeCharacter\[[0-9;]*m"
            $rawOutput = $script:ThemeHostOutput -join ''
            $codes = @([Regex]::Matches($rawOutput, $ansiPattern).Value | Sort-Object -Unique)

            $result | Should-Be $true
            $codes.Count | Should-Be 4
            $codes | Should-ContainCollection "$escapeCharacter[38;5;37m"
            $codes | Should-ContainCollection "$escapeCharacter[38;5;244m"
            $codes | Should-ContainCollection "$escapeCharacter[33m"
            $codes | Should-ContainCollection "$escapeCharacter[0m"
            $codes | Should-NotContainCollection "$escapeCharacter[91m"
            ([String]$result) | Should-NotMatchString ([Regex]::Escape($escapeCharacter))
        }
    }

    Context 'Default Behavior' {
        BeforeAll {
            # Create test directory structure
            $testRoot = Join-Path -Path $TestDrive -ChildPath 'FFmpegTest'
            $subDir = Join-Path -Path $testRoot -ChildPath 'SubDirectory'
            New-Item -Path $testRoot -ItemType Directory -Force | Out-Null
            New-Item -Path $subDir -ItemType Directory -Force | Out-Null

            # Create mock video files
            New-Item -Path (Join-Path -Path $testRoot -ChildPath 'video1.mkv') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $subDir -ChildPath 'video2.mkv') -ItemType File -Force | Out-Null
        }

        It 'Should process non-recursively by default with -WhatIf' -Skip:(-not $script:HasFFmpeg) {
            # This test requires ffmpeg to be installed
            if (-not $script:HasFFmpeg)
            {
                Set-ItResult -Skipped -Because 'ffmpeg is not available on this system'
                return
            }

            # Test with -WhatIf to avoid actual processing
            { Invoke-FFmpeg -Path $testRoot -WhatIf } | Should -Not -Throw
        }

        It 'Should process recursively when -Recurse is specified with -WhatIf' -Skip:(-not $script:HasFFmpeg) {
            # This test requires ffmpeg to be installed
            if (-not $script:HasFFmpeg)
            {
                Set-ItResult -Skipped -Because 'ffmpeg is not available on this system'
                return
            }

            # Test with -WhatIf to avoid actual processing
            { Invoke-FFmpeg -Path $testRoot -Recurse -WhatIf } | Should -Not -Throw
        }
    }

    Context 'Individual File Support' {
        BeforeAll {
            # Create test directory and files
            $testRoot = Join-Path -Path $TestDrive -ChildPath 'FFmpegFileTest'
            New-Item -Path $testRoot -ItemType Directory -Force | Out-Null

            # Create mock video files
            $script:testVideoFile = Join-Path -Path $testRoot -ChildPath 'test-video.mkv'
            $script:testNonVideoFile = Join-Path -Path $testRoot -ChildPath 'test-document.txt'
            New-Item -Path $script:testVideoFile -ItemType File -Force | Out-Null
            New-Item -Path $script:testNonVideoFile -ItemType File -Force | Out-Null
        }

        It 'Should accept individual video file paths with -WhatIf' -Skip:(-not $script:HasFFmpeg) {
            if (-not $script:HasFFmpeg)
            {
                Set-ItResult -Skipped -Because 'ffmpeg is not available on this system'
                return
            }

            # Should not throw when given an individual video file
            { Invoke-FFmpeg -Path $script:testVideoFile -WhatIf } | Should -Not -Throw
        }

        It 'Should process explicitly specified files regardless of Filters with -WhatIf' -Skip:(-not $script:HasFFmpeg) {
            if (-not $script:HasFFmpeg)
            {
                Set-ItResult -Skipped -Because 'ffmpeg is not available on this system'
                return
            }

            { Invoke-FFmpeg -Path $script:testNonVideoFile -Filter '*.mkv' -WhatIf } | Should -Not -Throw
        }

        It 'Should handle non-existent file paths gracefully' -Skip:(-not $script:HasFFmpeg) {
            if (-not $script:HasFFmpeg)
            {
                Set-ItResult -Skipped -Because 'ffmpeg is not available on this system'
                return
            }

            $nonExistentFile = Join-Path -Path $TestDrive -ChildPath 'does-not-exist.mkv'

            # Should handle gracefully and not crash
            { Invoke-FFmpeg -Path $nonExistentFile -WhatIf -ErrorAction SilentlyContinue } | Should -Not -Throw
        }

        It 'Should support pipeline input for individual files' {
            $command = Get-Command Invoke-FFmpeg
            $pathParam = $command.Parameters['Path']

            # Check that Path parameter supports pipeline input
            $pipelineAttributes = $pathParam.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] }
            $pipelineSupport = $pipelineAttributes | Where-Object { $_.ValueFromPipeline -eq $true -or $_.ValueFromPipelineByPropertyName -eq $true }
            $pipelineSupport | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Closed Captions' {
        BeforeAll {
            $testRoot = Join-Path -Path $TestDrive -ChildPath 'FFmpegClosedCaptions'
            New-Item -Path $testRoot -ItemType Directory -Force | Out-Null

            # Ensure Get-MediaInfo is available for mocking by loading the real function if needed
            if (-not (Get-Command -Name 'Get-MediaInfo' -ErrorAction SilentlyContinue))
            {
                $repoRoot = $PSScriptRoot
                foreach ($segment in '..', '..', '..')
                {
                    $repoRoot = Join-Path -Path $repoRoot -ChildPath $segment
                }

                $categoryDirectory = Join-Path -Path (Join-Path -Path $repoRoot -ChildPath 'Functions') -ChildPath 'MediaProcessing'
                $getMediaInfoPath = Join-Path -Path $categoryDirectory -ChildPath 'Get-MediaInfo.ps1'
                . $getMediaInfoPath
            }

            $script:ccVideoPath = Join-Path -Path $testRoot -ChildPath 'cc-source.mkv'
            Set-Content -Path $script:ccVideoPath -Value 'fake video data'

            $script:ffmpegLogPath = Join-Path -Path $testRoot -ChildPath 'ffmpeg-args.log'
            $script:fakeFFmpegPath = Join-Path -Path $testRoot -ChildPath 'ffmpeg.ps1'
            $ffprobeShimPath = Join-Path -Path $testRoot -ChildPath 'ffprobe.ps1'

            # Fake ffmpeg shim writes received arguments to a log file for inspection
            $ffmpegShimContent = @(
                'param(',
                '    [Parameter(ValueFromRemainingArguments = $true)]',
                '    [string[]]$Args',
                ')',
                ("`$Args -join ' ' | Out-File -FilePath '{0}' -Append -Encoding utf8" -f $script:ffmpegLogPath),
                'exit 0'
            ) -join [Environment]::NewLine
            Set-Content -Path $script:fakeFFmpegPath -Value $ffmpegShimContent -Encoding UTF8

            # Provide a stub ffprobe path for dependency resolution
            Set-Content -Path $ffprobeShimPath -Value '#!/usr/bin/env pwsh' -Encoding UTF8
        }

        BeforeEach {
            if (Test-Path -Path $script:ffmpegLogPath)
            {
                Remove-Item -Path $script:ffmpegLogPath -Force
            }
        }

        It 'Should map closed captions from input to output when subtitles are included' {
            Mock -CommandName Get-MediaInfo -MockWith {
                [pscustomobject]@{
                    Audio = @(
                        [pscustomobject]@{
                            Channels = 2
                            SampleRate = 48000
                            Codec = 'aac'
                        }
                    )
                    Subtitles = @(
                        [pscustomobject]@{
                            Index = 2
                            Codec = 'eia_608'
                            CodecLong = 'CEA-608 closed captions'
                            Language = 'eng'
                            Title = 'CC'
                            Forced = $false
                            Default = $true
                            HearingImpaired = $false
                        }
                    )
                }
            }

            Invoke-FFmpeg -Path $script:ccVideoPath -FFmpegPath $script:fakeFFmpegPath -Force | Out-Null

            $loggedArgs = Get-Content -Path $script:ffmpegLogPath
            $loggedArgs | Should -Not -BeNullOrEmpty
            ($loggedArgs -join ' ') | Should-MatchString '-c:s(?::0)? (copy|mov_text)'
            ($loggedArgs -join ' ') | Should-MatchString '-map (0:2|0:s\\?)'
        }
    }
}
