BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/MediaProcessing/Get-ImageMetadata.ps1"
    . "$PSScriptRoot/../../../Functions/MediaProcessing/Remove-ImageMetadata.ps1"
}

Describe 'Remove-ImageMetadata' -Tag 'Unit' {
    Context 'Parameter Validation' {
        It 'Should have Recurse parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('Recurse') | Should-Be $true
        }

        It 'Should have Exclude parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('Exclude') | Should-Be $true
        }

        It 'Should have Filter parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('Filter') | Should-Be $true
        }

        It 'Should have ExifToolPath parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('ExifToolPath') | Should-Be $true
        }

        It 'Should have ImageMagickPath parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('ImageMagickPath') | Should-Be $true
        }

        It 'Should have OutputPath parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('OutputPath') | Should-Be $true
        }

        It 'Should have Force parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('Force') | Should-Be $true
        }

        It 'Should have KeepBackup parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('KeepBackup') | Should-Be $true
        }

        It 'Should have PreserveFileTimestamp parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('PreserveFileTimestamp') | Should-Be $true
        }

        It 'Should have ResetFileTimestamp parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('ResetFileTimestamp') | Should-Be $true
        }

        It 'Should have ResetTimestamp parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('ResetTimestamp') | Should-Be $true
        }

        It 'Should have Paranoid parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('Paranoid') | Should-Be $true
        }

        It 'Should have Verify parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('Verify') | Should-Be $true
        }

        It 'Should have PassThru parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters.ContainsKey('PassThru') | Should-Be $true
        }

        It 'Should scope Force to OutputPath parameter sets' {
            $command = Get-Command Remove-ImageMetadata
            $parameterSetNames = @($command.Parameters['Force'].ParameterSets.Keys)

            $parameterSetNames | Should-ContainCollection 'Output'
            $parameterSetNames | Should-ContainCollection 'OutputParanoid'
            $parameterSetNames | Should-NotContainCollection 'InPlace'
            $parameterSetNames | Should-NotContainCollection 'InPlaceParanoid'
        }

        It 'Should keep timestamp preservation and reset options in separate parameter sets' {
            $command = Get-Command Remove-ImageMetadata
            $preserveParameterSetNames = @($command.Parameters['PreserveFileTimestamp'].ParameterSets.Keys)
            $resetParameterSetNames = @($command.Parameters['ResetFileTimestamp'].ParameterSets.Keys)

            @($preserveParameterSetNames | Where-Object { $resetParameterSetNames -contains $_ }) | Should -BeNullOrEmpty
        }

        It 'Should only expose ResetTimestamp in reset timestamp parameter sets' {
            $command = Get-Command Remove-ImageMetadata
            $parameterSetNames = @($command.Parameters['ResetTimestamp'].ParameterSets.Keys)

            $parameterSetNames | Should-ContainCollection 'InPlaceResetTimestamp'
            $parameterSetNames | Should-ContainCollection 'OutputResetTimestamp'
            @($parameterSetNames | Where-Object { $_ -notmatch 'ResetTimestamp$' }) | Should -BeNullOrEmpty
        }

        It 'Should only expose ImageMagickPath in Paranoid parameter sets' {
            $command = Get-Command Remove-ImageMetadata
            $parameterSetNames = @($command.Parameters['ImageMagickPath'].ParameterSets.Keys)

            $parameterSetNames | Should-ContainCollection 'InPlaceParanoid'
            $parameterSetNames | Should-ContainCollection 'OutputParanoid'
            @($parameterSetNames | Where-Object { $_ -notmatch 'Paranoid' }) | Should -BeNullOrEmpty
        }
    }

    Context 'Parameter Types' {
        It 'Should have Recurse as Switch parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['Recurse'].ParameterType.Name | Should-Be 'SwitchParameter'
        }

        It 'Should have Exclude as String array parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['Exclude'].ParameterType.Name | Should-Be 'String[]'
        }

        It 'Should have Filter as String array parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['Filter'].ParameterType.Name | Should-Be 'String[]'
        }

        It 'Should have OutputPath as String parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['OutputPath'].ParameterType.Name | Should-Be 'String'
        }

        It 'Should have ResetTimestamp as DateTime parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['ResetTimestamp'].ParameterType.Name | Should-Be 'DateTime'
        }

        It 'Should have Paranoid as Switch parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['Paranoid'].ParameterType.Name | Should-Be 'SwitchParameter'
        }

        It 'Should have Verify as Switch parameter' {
            $command = Get-Command Remove-ImageMetadata
            $command.Parameters['Verify'].ParameterType.Name | Should-Be 'SwitchParameter'
        }

        It 'Should support pipeline input for Path' {
            $command = Get-Command Remove-ImageMetadata
            $pathParam = $command.Parameters['Path']
            $pipelineAttributes = $pathParam.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] }
            $pipelineSupport = $pipelineAttributes | Where-Object { $_.ValueFromPipeline -eq $true -or $_.ValueFromPipelineByPropertyName -eq $true }
            $pipelineSupport | Should -Not -BeNullOrEmpty
        }

        It 'Should include file and directory aliases for Path' {
            $command = Get-Command Remove-ImageMetadata
            $aliases = $command.Parameters['Path'].Aliases
            $aliases | Should-ContainCollection 'FilePath'
            $aliases | Should-ContainCollection 'FullName'
            $aliases | Should-ContainCollection 'Directory'
        }
    }

    Context 'Dependency Install Hints' {
        BeforeEach {
            $script:DependencyHintRoot = Join-Path -Path $TestDrive -ChildPath "DependencyHintTest-$(Get-Random)"
            New-Item -Path $script:DependencyHintRoot -ItemType Directory -Force | Out-Null

            $script:DependencyHintImage = Join-Path -Path $script:DependencyHintRoot -ChildPath 'photo.jpg'
            $script:DependencyHintExifTool = Join-Path -Path $script:DependencyHintRoot -ChildPath 'exiftool.ps1'

            'fake image bytes' | Set-Content -LiteralPath $script:DependencyHintImage -Encoding UTF8
            "'1 image files updated'" | Set-Content -LiteralPath $script:DependencyHintExifTool -Encoding UTF8
        }

        It 'Should include an Install-PlatformPackage hint when ExifTool is missing' {
            $missingExifToolPath = Join-Path -Path $script:DependencyHintRoot -ChildPath 'missing-exiftool'
            $exception = $null

            try
            {
                Remove-ImageMetadata -Path $script:DependencyHintImage -ExifToolPath $missingExifToolPath -ErrorAction Stop
            }
            catch
            {
                $exception = $_.Exception
            }

            $exception | Should -Not -BeNullOrEmpty
            $exception.Message | Should-BeLikeString '*Install-PlatformPackage.ps1*'
            $exception.Message | Should-NotBeLikeString '*. ./Functions/SystemAdministration/Install-PlatformPackage.ps1*'
            $exception.Message | Should-NotBeLikeString '*-PackageManager*'
            $exception.Message | Should-NotBeLikeString '*-Id*'
            $exception.Message | Should-MatchString '(-Name OliverBetz\.ExifTool|-Name exiftool|-Name libimage-exiftool-perl)'
        }

        It 'Should include an Install-PlatformPackage hint when ImageMagick is missing' {
            $missingImageMagickPath = Join-Path -Path $script:DependencyHintRoot -ChildPath 'missing-magick'
            $exception = $null

            try
            {
                Remove-ImageMetadata -Path $script:DependencyHintImage -ExifToolPath $script:DependencyHintExifTool -Paranoid -ImageMagickPath $missingImageMagickPath -ErrorAction Stop
            }
            catch
            {
                $exception = $_.Exception
            }

            $exception | Should -Not -BeNullOrEmpty
            $exception.Message | Should-BeLikeString '*Install-PlatformPackage.ps1*'
            $exception.Message | Should-NotBeLikeString '*. ./Functions/SystemAdministration/Install-PlatformPackage.ps1*'
            $exception.Message | Should-NotBeLikeString '*-PackageManager*'
            $exception.Message | Should-NotBeLikeString '*-Id*'
            $exception.Message | Should-MatchString '(-Name ImageMagick\.ImageMagick|-Name imagemagick)'
        }
    }

    Context 'Default Behavior' {
        BeforeAll {
            $script:TestRoot = Join-Path -Path $TestDrive -ChildPath 'ImageMetadataTest'
            $script:SubDir = Join-Path -Path $script:TestRoot -ChildPath 'SubDirectory'
            $script:GitDir = Join-Path -Path $script:TestRoot -ChildPath '.git'

            New-Item -Path $script:TestRoot -ItemType Directory -Force | Out-Null
            New-Item -Path $script:SubDir -ItemType Directory -Force | Out-Null
            New-Item -Path $script:GitDir -ItemType Directory -Force | Out-Null

            New-Item -Path (Join-Path -Path $script:TestRoot -ChildPath 'photo1.jpg') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $script:TestRoot -ChildPath 'photo2.png') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $script:TestRoot -ChildPath 'notes.txt') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $script:SubDir -ChildPath 'photo3.jpg') -ItemType File -Force | Out-Null
            New-Item -Path (Join-Path -Path $script:GitDir -ChildPath 'hidden.jpg') -ItemType File -Force | Out-Null
        }

        It 'Should process image files non-recursively by default with -WhatIf' {
            $results = Remove-ImageMetadata -Path $script:TestRoot -WhatIf -PassThru

            $results.Count | Should-Be 2
            $results.Name | Should-ContainCollection 'photo1.jpg'
            $results.Name | Should-ContainCollection 'photo2.png'
            $results.Name | Should-NotContainCollection 'photo3.jpg'
            $results.Name | Should-NotContainCollection 'notes.txt'
        }

        It 'Should process recursively when -Recurse is specified with -WhatIf' {
            $results = Remove-ImageMetadata -Path $script:TestRoot -Recurse -WhatIf -PassThru

            $results.Name | Should-ContainCollection 'photo1.jpg'
            $results.Name | Should-ContainCollection 'photo2.png'
            $results.Name | Should-ContainCollection 'photo3.jpg'
        }

        It 'Should respect Exclude parameter when using -Recurse with -WhatIf' {
            $results = Remove-ImageMetadata -Path $script:TestRoot -Recurse -Exclude @('.git', 'SubDirectory') -WhatIf -PassThru

            $results.Name | Should-ContainCollection 'photo1.jpg'
            $results.Name | Should-ContainCollection 'photo2.png'
            $results.Name | Should-NotContainCollection 'photo3.jpg'
            $results.Name | Should-NotContainCollection 'hidden.jpg'
        }

        It 'Should honor custom Filter with -WhatIf' {
            $results = @(Remove-ImageMetadata -Path $script:TestRoot -Filter '*.png' -WhatIf -PassThru)

            $results.Count | Should-Be 1
            $results.Name | Should-ContainCollection 'photo2.png'
        }
    }

    Context 'Individual File Support' {
        BeforeAll {
            $script:FileTestRoot = Join-Path -Path $TestDrive -ChildPath 'ImageMetadataFileTest'
            New-Item -Path $script:FileTestRoot -ItemType Directory -Force | Out-Null

            $script:TestImageFile = Join-Path -Path $script:FileTestRoot -ChildPath 'single-photo.jpg'
            $script:TestNonImageFile = Join-Path -Path $script:FileTestRoot -ChildPath 'document.txt'

            New-Item -Path $script:TestImageFile -ItemType File -Force | Out-Null
            New-Item -Path $script:TestNonImageFile -ItemType File -Force | Out-Null
        }

        It 'Should accept an individual image file path with -WhatIf' {
            { Remove-ImageMetadata -Path $script:TestImageFile -WhatIf } | Should -Not -Throw
        }

        It 'Should warn when an individual file does not match supported filters' {
            $null = Remove-ImageMetadata -Path $script:TestNonImageFile -WhatIf -WarningVariable warnings 2>&1
            $warnings | Should -Not -BeNullOrEmpty
        }

        It 'Should report an error for a missing path' {
            $missingPath = Join-Path -Path $TestDrive -ChildPath 'missing-photo.jpg'

            $null = Remove-ImageMetadata -Path $missingPath -WhatIf -ErrorAction SilentlyContinue -ErrorVariable errors

            $errors.Count | Should-BeGreaterThan 0
            $errors[0].Exception.Message | Should-BeLikeString '*not found*'
        }

        It 'Should accept image files from the pipeline with -WhatIf' {
            $result = @(Get-Item -LiteralPath $script:TestImageFile | Remove-ImageMetadata -WhatIf -PassThru)

            $result.Count | Should-Be 1
            $result.Name | Should-Be 'single-photo.jpg'
        }
    }

    Context 'ExifTool Invocation' {
        BeforeEach {
            $script:InvokeTestRoot = Join-Path -Path $TestDrive -ChildPath "ExifToolInvokeTest-$(Get-Random)"
            New-Item -Path $script:InvokeTestRoot -ItemType Directory -Force | Out-Null

            $script:SampleImage = Join-Path -Path $script:InvokeTestRoot -ChildPath 'metadata-photo.jpg'
            $script:ExifToolLogPath = Join-Path -Path $script:InvokeTestRoot -ChildPath 'exiftool-args.log'
            $script:ExifToolStatePath = Join-Path -Path $script:InvokeTestRoot -ChildPath 'metadata-removed.state'
            $script:FakeExifToolPath = Join-Path -Path $script:InvokeTestRoot -ChildPath 'exiftool.ps1'

            'fake image bytes' | Set-Content -LiteralPath $script:SampleImage -Encoding UTF8

            $escapedLogPath = $script:ExifToolLogPath.Replace("'", "''")
            $escapedStatePath = $script:ExifToolStatePath.Replace("'", "''")
            $fakeExifToolContent = @(
                'param(',
                '    [Parameter(ValueFromRemainingArguments = $true)]',
                '    [Object[]]$RemainingArgs',
                ')',
                ("`$RemainingArgs -join [Environment]::NewLine | Add-Content -LiteralPath '{0}' -Encoding UTF8" -f $escapedLogPath),
                ("Add-Content -LiteralPath '{0}' -Value '---' -Encoding UTF8" -f $escapedLogPath),
                ("`$statePath = '{0}'" -f $escapedStatePath),
                'if ($RemainingArgs -contains ''-j'') {',
                '    $filePath = [String]$RemainingArgs[$RemainingArgs.Count - 1]',
                '    $metadata = [ordered]@{}',
                '    $metadata[''SourceFile''] = $filePath',
                '    $metadata[''File:FileName''] = [System.IO.Path]::GetFileName($filePath)',
                '    if (-not (Test-Path -LiteralPath $statePath)) {',
                '        $metadata[''EXIF:Make''] = ''Test Camera''',
                '        $metadata[''XMP:Title''] = ''Private Album''',
                '    }',
                '    $global:LASTEXITCODE = 0',
                '    [PSCustomObject]$metadata | ConvertTo-Json -Depth 8',
                '    return',
                '}',
                'if ($RemainingArgs -contains ''-all='') {',
                "    Set-Content -LiteralPath `$statePath -Value 'removed' -Encoding UTF8",
                '    $global:LASTEXITCODE = 0',
                "    '1 image files updated'",
                '    return',
                '}',
                '$global:LASTEXITCODE = 0',
                "'1 image files updated'"
            ) -join [Environment]::NewLine

            Set-Content -LiteralPath $script:FakeExifToolPath -Value $fakeExifToolContent -Encoding UTF8
        }

        It 'Should call ExifTool with metadata removal arguments' {
            $result = Remove-ImageMetadata -Path $script:SampleImage -ExifToolPath $script:FakeExifToolPath -PassThru

            $loggedArgs = Get-Content -LiteralPath $script:ExifToolLogPath
            $loggedArgs | Should-ContainCollection '-overwrite_original'
            $loggedArgs | Should-ContainCollection '-all='
            $loggedArgs | Should-ContainCollection '-CommonIFD0='
            $loggedArgs | Should-ContainCollection $script:SampleImage
            $result.MetadataRemoved | Should-Be $true
            $result.ExitCode | Should-Be 0
            $result.RemovedMetadataTagCount | Should-Be 2
            $result.RemovedMetadataTags | Should-ContainCollection 'EXIF:Make'
            $result.RemovedMetadataTags | Should-ContainCollection 'XMP:Title'
        }

        It 'Should omit overwrite_original when KeepBackup is specified' {
            Remove-ImageMetadata -Path $script:SampleImage -ExifToolPath $script:FakeExifToolPath -KeepBackup | Out-Null

            $loggedArgs = Get-Content -LiteralPath $script:ExifToolLogPath
            $loggedArgs | Should-NotContainCollection '-overwrite_original'
            $loggedArgs | Should-ContainCollection '-all='
        }

        It 'Should pass -P when PreserveFileTimestamp is specified' {
            Remove-ImageMetadata -Path $script:SampleImage -ExifToolPath $script:FakeExifToolPath -PreserveFileTimestamp | Out-Null

            $loggedArgs = Get-Content -LiteralPath $script:ExifToolLogPath
            $loggedArgs | Should-ContainCollection '-P'
            $loggedArgs | Should-ContainCollection '-all='
        }
    }

    Context 'Additional Privacy Modes' {
        BeforeEach {
            $script:PrivacyTestRoot = Join-Path -Path $TestDrive -ChildPath "PrivacyModeTest-$(Get-Random)"
            New-Item -Path $script:PrivacyTestRoot -ItemType Directory -Force | Out-Null

            $script:PrivacySourceImage = Join-Path -Path $script:PrivacyTestRoot -ChildPath 'private-photo.jpg'
            $script:PrivacyOutputDir = Join-Path -Path $script:PrivacyTestRoot -ChildPath 'clean'
            $script:PrivacyOutputImage = Join-Path -Path $script:PrivacyOutputDir -ChildPath 'private-photo.jpg'
            $script:PrivacyExifToolLogPath = Join-Path -Path $script:PrivacyTestRoot -ChildPath 'exiftool-privacy-args.log'
            $script:PrivacyImageMagickLogPath = Join-Path -Path $script:PrivacyTestRoot -ChildPath 'imagemagick-args.log'
            $script:PrivacyFakeExifToolPath = Join-Path -Path $script:PrivacyTestRoot -ChildPath 'exiftool.ps1'
            $script:PrivacyFakeImageMagickPath = Join-Path -Path $script:PrivacyTestRoot -ChildPath 'magick.ps1'

            'source image bytes' | Set-Content -LiteralPath $script:PrivacySourceImage -Encoding UTF8

            $escapedExifLogPath = $script:PrivacyExifToolLogPath.Replace("'", "''")
            $fakeExifToolContent = @(
                'param(',
                '    [Parameter(ValueFromRemainingArguments = $true)]',
                '    [Object[]]$RemainingArgs',
                ')',
                ("`$RemainingArgs -join [Environment]::NewLine | Add-Content -LiteralPath '{0}' -Encoding UTF8" -f $escapedExifLogPath),
                "Add-Content -LiteralPath '$escapedExifLogPath' -Value '---' -Encoding UTF8",
                'if ($RemainingArgs -contains ''-all='') {',
                '    $global:LASTEXITCODE = 0',
                '    ''1 image files updated''',
                '}',
                'else {',
                '    $global:LASTEXITCODE = 0',
                '    @{ SourceFile = [String]$RemainingArgs[-1] } | ConvertTo-Json',
                '}'
            ) -join [Environment]::NewLine

            Set-Content -LiteralPath $script:PrivacyFakeExifToolPath -Value $fakeExifToolContent -Encoding UTF8

            $escapedImageMagickLogPath = $script:PrivacyImageMagickLogPath.Replace("'", "''")
            $fakeImageMagickContent = @(
                'param(',
                '    [Parameter(ValueFromRemainingArguments = $true)]',
                '    [Object[]]$RemainingArgs',
                ')',
                ("`$RemainingArgs -join [Environment]::NewLine | Set-Content -LiteralPath '{0}' -Encoding UTF8" -f $escapedImageMagickLogPath),
                '$sourcePath = [String]$RemainingArgs[0]',
                '$destinationPath = [String]$RemainingArgs[$RemainingArgs.Count - 1]',
                "Set-Content -LiteralPath `$destinationPath -Value 're-encoded image bytes' -Encoding UTF8",
                '$global:LASTEXITCODE = 0',
                "''"
            ) -join [Environment]::NewLine

            Set-Content -LiteralPath $script:PrivacyFakeImageMagickPath -Value $fakeImageMagickContent -Encoding UTF8
        }

        It 'Should write sanitized copies to OutputPath without modifying the source path' {
            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -PassThru

            Test-Path -LiteralPath $script:PrivacyOutputImage | Should-Be $true
            Test-Path -LiteralPath $script:PrivacySourceImage | Should-Be $true
            $result.SourcePath | Should-Be $script:PrivacySourceImage
            $result.Path | Should-Be $script:PrivacyOutputImage
            $result.OutputCopied | Should-Be $true
            $result.MetadataRemoved | Should-Be $true
        }

        It 'Should not overwrite an existing OutputPath target unless Force is specified' {
            New-Item -Path $script:PrivacyOutputDir -ItemType Directory -Force | Out-Null
            'existing clean image' | Set-Content -LiteralPath $script:PrivacyOutputImage -Encoding UTF8

            $null = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -PassThru -ErrorAction SilentlyContinue -ErrorVariable errors

            $errors.Count | Should-BeGreaterThan 0
            $errors[0].Exception.Message | Should-BeLikeString '*already exists*'
            Get-Content -LiteralPath $script:PrivacyOutputImage | Should-Be 'existing clean image'
        }

        It 'Should overwrite an existing OutputPath target when Force is specified' {
            New-Item -Path $script:PrivacyOutputDir -ItemType Directory -Force | Out-Null
            'existing clean image' | Set-Content -LiteralPath $script:PrivacyOutputImage -Encoding UTF8

            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -Force -PassThru

            Get-Content -LiteralPath $script:PrivacyOutputImage | Should-Be 'source image bytes'
            $result.MetadataRemoved | Should-Be $true
            $result.OutputCopied | Should-Be $true
        }

        It 'Should reset filesystem timestamps when ResetFileTimestamp is specified' {
            $resetTimestamp = [DateTime]::SpecifyKind([DateTime]'1999-12-31T00:00:00', [DateTimeKind]::Utc)

            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -ResetFileTimestamp -ResetTimestamp $resetTimestamp -PassThru
            $outputFile = Get-Item -LiteralPath $script:PrivacyOutputImage

            $result.TimestampReset | Should-Be $true
            $outputFile.LastWriteTimeUtc.ToString('o') | Should-Be $resetTimestamp.ToString('o')
        }

        It 'Should reject conflicting timestamp options' {
            { Remove-ImageMetadata -Path $script:PrivacySourceImage -ExifToolPath $script:PrivacyFakeExifToolPath -PreserveFileTimestamp -ResetFileTimestamp } |
                Should-Throw
        }

        It 'Should re-encode through ImageMagick in Paranoid mode' {
            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -ImageMagickPath $script:PrivacyFakeImageMagickPath -Paranoid -PassThru

            Test-Path -LiteralPath $script:PrivacyOutputImage | Should-Be $true
            $imageMagickArgs = Get-Content -LiteralPath $script:PrivacyImageMagickLogPath
            $imageMagickArgs | Should-ContainCollection $script:PrivacySourceImage
            $imageMagickArgs | Should-ContainCollection '-strip'
            $result.Paranoid | Should-Be $true
            $result.MetadataRemoved | Should-Be $true
        }

        It 'Should re-encode in place through ImageMagick in Paranoid mode without Force' {
            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -ExifToolPath $script:PrivacyFakeExifToolPath -ImageMagickPath $script:PrivacyFakeImageMagickPath -Paranoid -PassThru

            Get-Content -LiteralPath $script:PrivacySourceImage | Should-Be 're-encoded image bytes'
            $result.Path | Should-Be $script:PrivacySourceImage
            $result.Paranoid | Should-Be $true
            $result.MetadataRemoved | Should-Be $true
        }

        It 'Should surface remaining metadata tag values when output-path verification is incomplete' {
            Mock -CommandName Get-ImageMetadata -MockWith {
                [PSCustomObject]@{
                    Path = $Path[0]
                    Metadata = [ordered]@{
                        'EXIF:Make' = 'Test Camera'
                        'XMP:Title' = 'Private Album'
                    }
                }
            }

            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -Verify -PassThru

            $result | Should -Not -BeNullOrEmpty
            $result.MetadataRemoved | Should-Be $false
            $result.Verified | Should-Be $false
            $result.Path | Should-Be $script:PrivacyOutputImage
            $result.OutputCopied | Should-Be $true
            $result.RemainingMetadataTags | Should-ContainCollection '[EXIF] Make = Test Camera'
            $result.RemainingMetadataTags | Should-ContainCollection '[XMP] Title = Private Album'
            Should-Invoke -CommandName Get-ImageMetadata -Times 1 -Exactly -ParameterFilter { $Path -eq $script:PrivacySourceImage }
            Should-Invoke -CommandName Get-ImageMetadata -Times 1 -Exactly -ParameterFilter { $PrivacyOnly -and $Path -eq $script:PrivacyOutputImage }
        }

        It 'Should surface remaining metadata tag values when in-place verification is incomplete' {
            Mock -CommandName Get-ImageMetadata -MockWith {
                [PSCustomObject]@{
                    Path = $script:PrivacySourceImage
                    Name = 'private-photo.jpg'
                    Metadata = [ordered]@{
                        'GPS:GPSLatitude' = 41.88
                        'IPTC:Keywords' = @('private', 'home')
                    }
                }
            }

            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -ExifToolPath $script:PrivacyFakeExifToolPath -Verify -PassThru

            $result | Should -Not -BeNullOrEmpty
            $result.Verified | Should-Be $false
            $result.Path | Should-Be $script:PrivacySourceImage
            $result.OutputCopied | Should-Be $false
            $result.RemainingMetadataTags | Should-ContainCollection '[GPS] GPSLatitude = 41.88'
            $result.RemainingMetadataTags | Should-ContainCollection '[IPTC] Keywords = private, home'
            Should-Invoke -CommandName Get-ImageMetadata -Times 2 -Exactly -ParameterFilter { $Path -eq $script:PrivacySourceImage }
        }

        It 'Should fail verification when the output metadata read yields no result' {
            Mock -CommandName Get-ImageMetadata -ParameterFilter { $Path -eq $script:PrivacyOutputImage } -MockWith { return }

            $result = Remove-ImageMetadata -Path $script:PrivacySourceImage -OutputPath $script:PrivacyOutputDir -ExifToolPath $script:PrivacyFakeExifToolPath -Verify -WarningAction SilentlyContinue

            $result.MetadataRemoved | Should-Be $false
            $result.Verified | Should-Be $false
            $result.ExitCode | Should-Be 0
            $result.RemainingMetadataTags[0] | Should-BeLikeString 'Verification failed:*'
        }
    }
}
