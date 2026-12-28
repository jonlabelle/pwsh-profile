#Requires -Modules Pester

BeforeAll {
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/SystemAdministration/Export-InstalledPlatformPackage.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Get-PlatformPackage.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Get-PlatformPackageDependency.ps1"
}

Describe 'Export-InstalledPlatformPackage' {
    BeforeEach {
        Mock -CommandName Write-Host -MockWith {}
        Mock -CommandName Clear-Host -MockWith {}
    }

    It 'exports piped package records to inferred JSON' {
        $packages = @(
            [PSCustomObject]@{
                Name = 'git'
                Id = 'git'
                PackageManager = 'brew'
                PackageManagerDisplayName = 'Homebrew'
                Type = 'Formula'
                InstalledVersion = '2.44.0'
                Source = 'homebrew/formula'
                Publisher = 'Homebrew'
                Description = ''
                Notes = ''
            }
            [PSCustomObject]@{
                Name = 'curl'
                Id = 'curl'
                PackageManager = 'brew'
                PackageManagerDisplayName = 'Homebrew'
                Type = 'Formula'
                InstalledVersion = '8.7.1'
                Source = 'homebrew/formula'
                Publisher = 'Homebrew'
                Description = ''
                Notes = ''
            }
        )

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'packages.json'
        $result = @($packages | Export-InstalledPlatformPackage -Path $exportPath)

        $result.Count | Should-Be 1
        $result[0].Format | Should-Be 'JSON'
        $result[0].Count | Should-Be 2
        $exportedPackages = Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json
        $exportedPackages.Count | Should-Be 2
        ($exportedPackages | Where-Object { $_.Name -eq 'git' }).InstalledVersion | Should-Be '2.44.0'
        ($exportedPackages | Where-Object { $_.Name -eq 'git' }).InstallCommand | Should-Be 'brew install git'
        Should-Invoke -CommandName Write-Host -Times 0 -Exactly
    }

    It 'queries installed packages for a standalone source-filtered export' {
        Mock -CommandName Get-PlatformPackage -MockWith {
            [PSCustomObject]@{ Name = 'Git'; Id = 'Git.Git'; PackageManager = 'winget'; Source = 'winget' }
            [PSCustomObject]@{ Name = 'PowerToys'; Id = 'Microsoft.PowerToys'; PackageManager = 'winget'; Source = 'winget' }
            [PSCustomObject]@{ Name = 'Store app'; Id = 'Store.App'; PackageManager = 'winget'; Source = 'msstore' }
        }
        $exportPath = Join-Path -Path $TestDrive -ChildPath 'winget-only.json'

        $result = Export-InstalledPlatformPackage -Path $exportPath -FilterSource winget

        $result.Count | Should-Be 2
        $exported = Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json
        $exported.Count | Should-Be 2
        @($exported | ForEach-Object { $_.Name }) | Should-ContainCollection 'Git', 'PowerToys'
        foreach ($record in $exported)
        {
            $record.Source | Should-Be 'winget'
        }
        Should-Invoke -CommandName Get-PlatformPackage -Times 1 -Exactly
    }

    It 'does not query installed packages for an empty pipeline' {
        Mock -CommandName Get-PlatformPackage -MockWith {
            throw 'Get-PlatformPackage should not be called for pipeline input.'
        }
        $exportPath = Join-Path -Path $TestDrive -ChildPath 'empty-pipeline.json'

        { @() | Export-InstalledPlatformPackage -Path $exportPath } | Should-Throw '*No packages are available*'
        Should-Invoke -CommandName Get-PlatformPackage -Times 0 -Exactly
    }

    It 'filters piped records by source before exporting' {
        $packages = @(
            [PSCustomObject]@{ Name = 'git'; Id = 'git'; PackageManager = 'brew'; Source = 'homebrew/core' }
            [PSCustomObject]@{ Name = 'code'; Id = 'code'; PackageManager = 'brew'; Source = 'homebrew/cask' }
            [PSCustomObject]@{ Name = 'other'; Id = 'other'; PackageManager = 'brew'; Source = 'homebrew/core' }
        )
        $exportPath = Join-Path -Path $TestDrive -ChildPath 'filtered-packages.json'

        $result = $packages | Export-InstalledPlatformPackage -Path $exportPath -FilterSource 'HOMEBREW/CASK'

        $result.Count | Should-Be 1
        $exported = @(Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json)
        $exported.Count | Should-Be 1
        $exported[0].Name | Should-Be 'code'
    }

    It 'does not create a file when no package matches the source' {
        $package = [PSCustomObject]@{ Name = 'git'; Id = 'git'; PackageManager = 'brew'; Source = 'homebrew/core' }
        $exportPath = Join-Path -Path $TestDrive -ChildPath 'no-source-match.json'

        { Export-InstalledPlatformPackage -Package $package -Path $exportPath -FilterSource 'homebrew/cask' } |
            Should-Throw "*No packages matched FilterSource 'homebrew/cask'*"
        Test-Path -LiteralPath $exportPath | Should-BeFalse
    }

    It 'offers unique source completions from directly supplied packages' {
        $packages = @(
            [PSCustomObject]@{ Source = 'homebrew/core' }
            [PSCustomObject]@{ Source = 'homebrew/cask' }
            [PSCustomObject]@{ Source = 'HOMEBREW/CORE' }
            [PSCustomObject]@{ Source = '' }
        )

        $completions = @(Get-PlatformPackageSourceCompletion -WordToComplete 'homebrew/c' -BoundParameters @{ Package = $packages })

        $completions.Count | Should-Be 2
        @($completions.ListItemText) | Should-ContainCollection 'homebrew/cask', 'homebrew/core'
        @($completions.CompletionText) | Should-ContainCollection "'homebrew/cask'", "'homebrew/core'"
    }

    It 'uses FilterSource tab completion for a bound Package variable' {
        $packages = @([PSCustomObject]@{ Source = "team's apps" })
        $sourcePrefix = ($packages[0].Source -split "'")[0]
        $line = 'Export-InstalledPlatformPackage -Package $packages -Path out.json -FilterSource {0}' -f $sourcePrefix

        $completions = @((TabExpansion2 -inputScript $line -cursorColumn $line.Length).CompletionMatches)

        $completions.Count | Should-Be 1
        $completions[0].CompletionText | Should-Be "'team''s apps'"
    }

    It 'exports the install command for <Description>' -TestCases @(
        @{ Description = 'a Homebrew formula'; Manager = 'brew'; Name = 'ffmpeg'; Id = 'ffmpeg'; Type = 'Formula'; Source = 'homebrew/core'; Constraint = ''; Extension = 'json'; Expected = 'brew install ffmpeg' }
        @{ Description = 'a Homebrew cask'; Manager = 'brew'; Name = 'visual-studio-code'; Id = 'visual-studio-code'; Type = 'Cask'; Source = 'homebrew/cask'; Constraint = ''; Extension = 'csv'; Expected = 'brew install --cask visual-studio-code' }
        @{ Description = 'a WinGet package with a source'; Manager = 'winget'; Name = 'Git'; Id = 'Git.Git'; Type = 'Package'; Source = 'winget'; Constraint = ''; Extension = 'csv'; Expected = 'winget install --id Git.Git --exact --source winget' }
        @{ Description = 'an APT package'; Manager = 'apt'; Name = 'ffmpeg'; Id = 'ffmpeg'; Type = 'amd64'; Source = 'stable'; Constraint = ''; Extension = 'json'; Expected = 'apt install ffmpeg' }
        @{ Description = 'an APK package with a requested constraint'; Manager = 'apk'; Name = 'py3-requests'; Id = 'py3-requests'; Type = 'Package'; Source = 'apk'; Constraint = 'py3-requests=2.31.0-r0'; Extension = 'csv'; Expected = "apk add 'py3-requests=2.31.0-r0'" }
        @{ Description = 'an unsupported manager'; Manager = 'other'; Name = 'ffmpeg'; Id = 'ffmpeg'; Type = 'Package'; Source = ''; Constraint = ''; Extension = 'csv'; Expected = '' }
        @{ Description = 'a WinGet package without an ID'; Manager = 'winget'; Name = 'Git'; Id = ''; Type = 'Package'; Source = 'winget'; Constraint = ''; Extension = 'json'; Expected = '' }
        @{ Description = 'a package name requiring POSIX quoting'; Manager = 'brew'; Name = "formula's tool"; Id = ''; Type = 'Formula'; Source = ''; Constraint = ''; Extension = 'json'; Expected = "brew install 'formula'\''s tool'" }
        @{ Description = 'a WinGet source requiring PowerShell quoting'; Manager = 'winget'; Name = 'Git'; Id = 'Git.Git'; Type = 'Package'; Source = "team's apps"; Constraint = ''; Extension = 'json'; Expected = "winget install --id Git.Git --exact --source 'team''s apps'" }
    ) {
        param($Description, $Manager, $Name, $Id, $Type, $Source, $Constraint, $Extension, $Expected)

        $package = [PSCustomObject]@{
            Name = $Name
            Id = $Id
            PackageManager = $Manager
            PackageManagerDisplayName = $Manager
            Type = $Type
            InstalledVersion = '1.0'
            Source = $Source
            Publisher = ''
            Description = ''
            Notes = ''
        }
        if ($Constraint)
        {
            $package | Add-Member -MemberType NoteProperty -Name RequestedConstraint -Value $Constraint
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath "install-command.$Extension"
        $null = Export-InstalledPlatformPackage -Package $package -Path $exportPath
        $exportedPackage = if ($Extension -eq 'csv') { Import-Csv -LiteralPath $exportPath } else { Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json }

        $exportedPackage.InstallCommand | Should-Be $Expected
    }

    It 'preserves APK world constraints in exports' {
        $package = [PSCustomObject]@{
            Name = 'py3-requests'
            Id = 'py3-requests'
            PackageManager = 'apk'
            PackageManagerDisplayName = 'APK'
            Type = 'Package'
            InstalledVersion = '2.31.0-r0'
            Source = 'apk'
            Publisher = 'Alpine'
            Description = ''
            Notes = ''
            RequestedConstraint = 'py3-requests=2.31.0-r0'
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'apk-requested-packages.json'
        $null = Export-InstalledPlatformPackage -Package $package -Path $exportPath

        $exportedPackage = Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json
        $exportedPackage.RequestedConstraint | Should-Be 'py3-requests=2.31.0-r0'

        $csvPath = Join-Path -Path $TestDrive -ChildPath 'apk-requested-packages.csv'
        $null = Export-InstalledPlatformPackage -Package $package -Path $csvPath
        $csvPackage = Import-Csv -LiteralPath $csvPath
        $csvPackage.RequestedConstraint | Should-Be 'py3-requests=2.31.0-r0'
    }

    It 'uses the accent and muted palette for progress output' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }
        $script:ThemeOutput = [System.Collections.Generic.List[String]]::new()
        Mock -CommandName Write-Host -MockWith {
            param([Object]$Object)
            if ($null -ne $Object)
            {
                $script:ThemeOutput.Add((@($Object) -join ''))
            }
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'packages-progress.json'
        $null = Export-InstalledPlatformPackage -Package $package -Path $exportPath -ShowProgress

        $escapeCharacter = [String][Char]27
        $ansiPattern = [Regex]::Escape($escapeCharacter) + '\[[0-9;]*m'
        $codes = @(
            $script:ThemeOutput |
                ForEach-Object { [Regex]::Matches($_, $ansiPattern).Value } |
                Sort-Object -Unique
        )
        $plainOutput = @($script:ThemeOutput | ForEach-Object { $_ -replace $ansiPattern, '' })

        $codes.Count | Should-Be 3
        $codes | Should-ContainCollection "$escapeCharacter[38;5;37m"
        $codes | Should-ContainCollection "$escapeCharacter[38;5;244m"
        $codes | Should-ContainCollection "$escapeCharacter[0m"
        $plainOutput | Should-ContainCollection 'Exporting installed packages...'
        ($plainOutput -join '') | Should-MatchString ([Regex]::Escape("File: $exportPath"))
        $plainOutput | Should-ContainCollection '[Ctrl+C]'
    }

    It 'exports CSV with direct dependencies' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        Mock -CommandName Get-PlatformPackageDependency -MockWith {
            param(
                [Object[]]$Package,
                [String]$Direction,
                [String]$PackageManager,
                [Switch]$InstalledOnly
            )

            [PSCustomObject]@{
                Direction = $Direction
                Relationship = "$($Package[0].Name) -> openssl"
                RelatedPackage = 'openssl'
                DependencyType = 'Dependency'
                Installed = $true
                Notes = ''
            }
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'packages.csv'
        $result = @(Export-InstalledPlatformPackage -Package $package -Path $exportPath -DependencyMode DependsOn)

        $result.Count | Should-Be 1
        $result[0].Format | Should-Be 'CSV'
        $result[0].DependencyMode | Should-Be 'DependsOn'
        $exportedPackages = @(Import-Csv -LiteralPath $exportPath)
        $exportedPackages.Count | Should-Be 1
        $exportedPackages[0].DependsOn | Should-Be 'openssl'
        $exportedPackages[0].RequiredBy | Should-Be ''
        Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'DependsOn' } -Times 1
        Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'RequiredBy' } -Times 0 -Exactly
    }

    It 'exports CSV with both dependency directions when DependencyMode is Both' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        Mock -CommandName Get-PlatformPackageDependency -MockWith {
            param(
                [Object[]]$Package,
                [String]$Direction,
                [String]$PackageManager,
                [Switch]$InstalledOnly
            )

            if ($Direction -eq 'DependsOn')
            {
                return @([PSCustomObject]@{
                        Direction = $Direction
                        Relationship = "$($Package[0].Name) -> openssl"
                        RelatedPackage = 'openssl'
                        DependencyType = 'Dependency'
                        Installed = $true
                        Notes = ''
                    })
            }

            return @([PSCustomObject]@{
                    Direction = $Direction
                    Relationship = "git-extras -> $($Package[0].Name)"
                    RelatedPackage = 'git-extras'
                    DependencyType = 'Dependent'
                    Installed = $true
                    Notes = ''
                })
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'git-both.csv'
        $result = @(Export-InstalledPlatformPackage -Package $package -Path $exportPath -DependencyMode Both)

        $result.Count | Should-Be 1
        $result[0].Format | Should-Be 'CSV'
        $result[0].DependencyMode | Should-Be 'Both'
        $result[0].IncludeDependencies | Should-BeTruthy
        $exportedPackages = @(Import-Csv -LiteralPath $exportPath)
        $exportedPackages.Count | Should-Be 1
        $exportedPackages[0].DependsOn | Should-Be 'openssl'
        $exportedPackages[0].RequiredBy | Should-Be 'git-extras'
        Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'DependsOn' } -Times 1
        Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'RequiredBy' -and $InstalledOnly } -Times 1
    }

    It 'rejects Both dependency export mode for winget records' {
        $package = [PSCustomObject]@{
            Name = 'Git'
            Id = 'Git.Git'
            PackageManager = 'winget'
            PackageManagerDisplayName = 'Windows Package Manager'
            Type = 'Package'
            InstalledVersion = '2.45.1'
            Source = 'winget'
        }
        $exportPath = Join-Path -Path $TestDrive -ChildPath 'winget-both.json'

        { Export-InstalledPlatformPackage -Package $package -Path $exportPath -DependencyMode Both } |
            Should-Throw -ExceptionMessage "*Value 'Both' for parameter -DependencyMode*package manager 'winget'*supports only 'None' and 'DependsOn'*"

        Test-Path -LiteralPath $exportPath | Should-BeFalsy
    }

    It 'sets IncludeDependencies to false on the result when DependencyMode is None' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'git-none.json'
        $result = @(Export-InstalledPlatformPackage -Package $package -Path $exportPath)

        $result.Count | Should-Be 1
        $result[0].DependencyMode | Should-Be 'None'
        $result[0].IncludeDependencies | Should-BeFalsy
    }

    It 'throws when no packages are supplied' {
        $exportPath = Join-Path -Path $TestDrive -ChildPath 'empty.json'

        { Export-InstalledPlatformPackage -Package @() -Path $exportPath } |
            Should-Throw -ExceptionMessage '*No packages are available for the current scope*'
    }

    It 'throws when format cannot be inferred from the export path extension' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'packages'

        { Export-InstalledPlatformPackage -Package $package -Path $exportPath } |
            Should-Throw -ExceptionMessage '*Export format could not be inferred*'
    }

    It 'uses explicit Format override when path extension is ambiguous' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'packages'
        $result = @(Export-InstalledPlatformPackage -Package $package -Path $exportPath -Format Csv)

        $result.Count | Should-Be 1
        $result[0].Format | Should-Be 'CSV'
        Test-Path -LiteralPath $exportPath | Should-BeTruthy
        $exportedPackages = @(Import-Csv -LiteralPath $exportPath)
        $exportedPackages.Count | Should-Be 1
        $exportedPackages[0].Name | Should-Be 'git'
    }

    It 'uses explicit Format Json override even when path has a csv extension' {
        $package = [PSCustomObject]@{
            Name = 'curl'
            Id = 'curl'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '8.7.1'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        $exportPath = Join-Path -Path $TestDrive -ChildPath 'packages.csv'
        $result = @(Export-InstalledPlatformPackage -Package $package -Path $exportPath -Format Json)

        $result.Count | Should-Be 1
        $result[0].Format | Should-Be 'JSON'
        $exportedJson = Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json
        $exportedJson | Should -Not -BeNullOrEmpty
    }

    It 'throws when path points to an existing directory' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        { Export-InstalledPlatformPackage -Package $package -Path $TestDrive } |
            Should-Throw -ExceptionMessage '*points to a directory*'
    }

    It 'throws when the parent directory does not exist' {
        $package = [PSCustomObject]@{
            Name = 'git'
            Id = 'git'
            PackageManager = 'brew'
            PackageManagerDisplayName = 'Homebrew'
            Type = 'Formula'
            InstalledVersion = '2.44.0'
            Source = 'homebrew/formula'
            Publisher = 'Homebrew'
            Description = ''
            Notes = ''
        }

        $exportPath = Join-Path -Path (Join-Path -Path $TestDrive -ChildPath 'nonexistent-dir') -ChildPath 'packages.json'

        { Export-InstalledPlatformPackage -Package $package -Path $exportPath } |
            Should-Throw -ExceptionMessage '*Export directory does not exist*'
    }
}
