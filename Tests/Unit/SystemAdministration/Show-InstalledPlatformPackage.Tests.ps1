#Requires -Modules Pester

BeforeAll {
    $Global:ProgressPreference = 'SilentlyContinue'

    . "$PSScriptRoot/../../../Functions/SystemAdministration/Export-InstalledPlatformPackage.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Show-InstalledPlatformPackage.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Get-PlatformPackage.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Get-PlatformPackageDependency.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Remove-PlatformPackage.ps1"
    . "$PSScriptRoot/../../../Functions/SystemAdministration/Upgrade-PlatformPackage.ps1"
    . "$PSScriptRoot/PlatformPackageTestHelpers.ps1"

    function Get-CapturedPickerText
    {
        $fragments = foreach ($item in $script:HostOutput)
        {
            ([String]::Join('', [String[]]$item)) -replace "$([Char]27)\[[0-9;]*m", ''
        }

        return ((($fragments -join ' ') -replace '\u2502', ' ') -replace '\s+', ' ').Trim()
    }
}

Describe 'Show-InstalledPlatformPackage' {
    BeforeEach {
        $script:Invocations = New-Object 'System.Collections.Generic.List[Object]'
        $script:HostOutput = New-Object 'System.Collections.Generic.List[Object]'
        Mock -CommandName Write-Host -MockWith { $script:HostOutput.Add($Object) }
        Mock -CommandName Clear-Host -MockWith {}
    }

    Context 'Object output' {
        It 'completes FilterSource from the selected manager inventory' {
            Mock -CommandName Get-PlatformPackage -MockWith {
                [PSCustomObject]@{ Source = 'msstore' }
                [PSCustomObject]@{ Source = 'winget' }
            }

            $line = 'Show-InstalledPlatformPackage -PackageManager winget -FilterSource ms'
            $completions = @((TabExpansion2 -inputScript $line -cursorColumn $line.Length).CompletionMatches)

            $completions.Count | Should-Be 1
            $completions[0].CompletionText | Should-Be "'msstore'"
            Should-Invoke -CommandName Get-PlatformPackage -ParameterFilter { $PackageManager -eq 'winget' -and $SkipDescriptionEnrichment } -Times 1
        }

        It 'returns installed packages as objects when NonInteractive is used' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @('visual-studio-code 1.89.0'))
            }

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -NonInteractive -CommandRunner $runner)

            $result.Count | Should-Be 2
            ($result | Where-Object { $_.Name -eq 'git' }).InstalledVersion | Should-Be '2.44.0'
            ($result | Where-Object { $_.Name -eq 'git' }).Publisher | Should-Be 'Homebrew'
        }

        It 'keeps AsObject as an alias for NonInteractive output' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -AsObject -CommandRunner $runner)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'git'
            $result[0].PackageManager | Should-Be 'brew'
            Should-Invoke -CommandName Write-Host -Times 0 -Exactly
        }

        It 'exports installed packages to inferred JSON without opening the picker' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'installed-packages.json'
            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -ExportPath $exportPath)

            $result.Count | Should-Be 1
            $result[0].Format | Should-Be 'JSON'
            $result[0].Count | Should-Be 2
            $result[0].DependencyMode | Should-Be 'None'
            Test-Path -LiteralPath $exportPath | Should-BeTruthy
            $exportedPackages = Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json
            $exportedPackages.Count | Should-Be 2
            ($exportedPackages | Where-Object { $_.Name -eq 'git' }).InstalledVersion | Should-Be '2.44.0'
            Should-Invoke -CommandName Write-Host -Times 0 -Exactly
        }

        It 'applies FilterSource to ExportPath output' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @('visual-studio-code 1.89.0'))
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'casks-only.json'
            $result = Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -ExportPath $exportPath -FilterSource 'HOMEBREW/CASK'

            $result.Count | Should-Be 1
            $exported = @(Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json)
            $exported.Count | Should-Be 1
            $exported[0].Name | Should-Be 'visual-studio-code'
        }

        It 'exports only explicitly requested formulae when ExplicitOnly is used' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
                'brew list --installed-on-request' = (& $script:NewTestCommandResponse -Output @('curl'))
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'requested-packages.json'
            $result = @(Show-InstalledPlatformPackage -PackageManager brew -ExplicitOnly -CommandRunner $runner -ExportPath $exportPath)

            $result[0].Count | Should-Be 1
            $exportedPackages = @(Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json)
            $exportedPackages.Count | Should-Be 1
            $exportedPackages[0].Name | Should-Be 'curl'
            @($script:Invocations | Where-Object { $_.Key -eq 'brew list --installed-on-request' }).Count | Should-Be 1
            Should-Invoke -CommandName Write-Host -Times 0 -Exactly
        }

        It 'exports installed packages to explicit CSV with dependency relationships' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith {
                param(
                    [Object[]]$Package,
                    [String]$Direction,
                    [String]$PackageManager,
                    [ScriptBlock]$CommandRunner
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
                        Installed = $false
                        Notes = ''
                    })
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'installed-packages-export'
            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -ExportPath $exportPath -ExportFormat Csv -ExportDependencyMode Both)

            $result.Count | Should-Be 1
            $result[0].Format | Should-Be 'CSV'
            $result[0].DependencyMode | Should-Be 'Both'
            $exportedPackages = @(Import-Csv -LiteralPath $exportPath)
            $exportedPackages.Count | Should-Be 1
            $exportedPackages[0].DependsOn | Should-Be 'openssl'
            $exportedPackages[0].RequiredBy | Should-Be 'git-extras'
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'DependsOn' } -Times 1
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'RequiredBy' } -Times 1
            Should-Invoke -CommandName Write-Host -Times 0 -Exactly
        }

        It 'shows dependency resolution progress when export progress is requested' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith {
                param(
                    [Object[]]$Package,
                    [String]$Direction,
                    [String]$PackageManager,
                    [ScriptBlock]$CommandRunner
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

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'installed-packages-progress.csv'
            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -ExportPath $exportPath -ExportFormat Csv -ExportDependencyMode Both -ShowExportProgress)

            $result.Count | Should-Be 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Exporting installed packages...' } -Times 2
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Package: 1 of 1 - git' } -Times 2
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Resolving: DependsOn' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Resolving: RequiredBy' } -Times 1
            $escapeCharacter = [String][Char]27
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$escapeCharacter[38;5;37m" } -Times 2
        }

        It 'updates the manager export view while loading winget descriptions' {
            $wingetListJson = @{
                Sources = @(
                    @{
                        Packages = @(
                            @{ PackageName = 'Git'; PackageIdentifier = 'Git.Git'; Version = '2.45.1'; Source = 'winget' }
                            @{ PackageName = 'PowerToys'; PackageIdentifier = 'Microsoft.PowerToys'; Version = '0.80.0'; Source = 'winget' }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress
            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetListJson))
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'winget-packages.json'
            $result = @(Show-InstalledPlatformPackage -PackageManager winget -NonInteractive -CommandRunner $runner -ExportPath $exportPath -ShowExportProgress)

            $result.Count | Should-Be 1
            $result[0].Count | Should-Be 2
            $visibleOutput = Get-CapturedPickerText
            $visibleOutput | Should-MatchString 'Loading packages.*Package: 1 of 2 - Git.*Retrieving winget descriptions'
            $visibleOutput | Should-MatchString 'Loading packages.*Package: 2 of 2 - PowerToys.*Retrieving winget descriptions'
            (Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json).Count | Should-Be 2
        }
    }

    Context 'Interactive browsing' {
        It 'returns no output when cancelled' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keyReader = {
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            }

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*CONTROLS*' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$([char]0x25C7) PACKAGE DETAILS" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' View dependencies' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Exit' } -Times 1
            (Get-CapturedPickerText) | Should-MatchString '(?s)Actions.*\[Enter\] View dependencies.*Browse.*\[F\] Set name/ID filter.*Package.*\[R\] Remove highlighted.*Screen.*\[Esc\] Exit'
            (Get-CapturedPickerText -like '*1-1 of 1 visible*inventory: all installed*filter: all*') | Should-Be $true
            $escapeCharacter = [String][Char]27
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$escapeCharacter[38;5;37m" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$escapeCharacter[38;5;244m" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$escapeCharacter[0m" } -Times 1
        }

        It 'opens dependencies when Enter is pressed in browse mode' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith { @() }
            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Get-PlatformPackageDependency -Times 2 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Package list' } -Times 1
        }

        It 'ignores Backspace and Delete as manager navigation when not launched by the manager' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new([Char]8, [ConsoleKey]::Backspace, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]0, [ConsoleKey]::Delete, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' View dependencies' } -Times 3
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -match '^\s*\[Backspace\]$' } -Times 0 -Exactly
        }

        It 'returns to the manager menu on <Name> when manager navigation is enabled' -TestCases @(
            @{ Name = 'Backspace'; Key = [ConsoleKey]::Backspace; CharCode = 8 }
            @{ Name = 'Delete'; Key = [ConsoleKey]::Delete; CharCode = 0 }
        ) {
            param($Name, $Key, $CharCode)

            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keyReader = {
                [System.ConsoleKeyInfo]::new([Char]$CharCode, $Key, $false, $false, $false)
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -ReturnToPlatformPackageManagerOnBackKey)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' View dependencies' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Menu' } -Times 1
        }

        It 'renders only the current viewport for long package lists' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @(
                        'pkg-01 1.0.0'
                        'pkg-02 1.0.0'
                        'pkg-03 1.0.0'
                        'pkg-04 1.0.0'
                    ))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keyReader = {
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            }

            $null = Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PickerPageSize 2

            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*pkg-01*' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*pkg-02*' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*pkg-03*' } -Times 0 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*pkg-04*' } -Times 0 -Exactly
        }

        It 'shows the Space action for the highlighted package and returns the selection with PassThru' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @('visual-studio-code 1.89.0'))
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new(' ', [ConsoleKey]::Spacebar, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]0, [ConsoleKey]::DownArrow, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]0, [ConsoleKey]::UpArrow, $false, $false, $false)
                [System.ConsoleKeyInfo]::new(' ', [ConsoleKey]::Spacebar, $false, $false, $false)
                [System.ConsoleKeyInfo]::new(' ', [ConsoleKey]::Spacebar, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PickerPageSize 1 -PassThru)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'git'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Return highlighted' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Return 1 selected' } -Times 1
            $actions = [Regex]::Matches((Get-CapturedPickerText), '\[Space\] (Select|Deselect)\b').Value -join '|'
            $actions | Should-Be '[Space] Select|[Space] Deselect|[Space] Select|[Space] Deselect|[Space] Select|[Space] Deselect'
        }

        It 'updates the bulk-selection label across pages and clears only matching packages' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = Get-TestCommandResponse -Output @('curl 8.7.1', 'git 2.44.0', 'git-lfs 3.5.1')
                'brew list --cask --versions' = Get-TestCommandResponse -Output @()
            }
            $keyReader = & $script:NewKeyReader -Values @(
                [ConsoleKeyInfo]::new(' ', [ConsoleKey]::Spacebar, $false, $false, $false)
                [ConsoleKeyInfo]::new('f', [ConsoleKey]::F, $false, $false, $false)
                [ConsoleKeyInfo]::new('g', [ConsoleKey]::G, $false, $false, $false)
                [ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
                [ConsoleKeyInfo]::new(' ', [ConsoleKey]::Spacebar, $false, $false, $false)
                [ConsoleKeyInfo]::new('a', [ConsoleKey]::A, $false, $false, $false)
                [ConsoleKeyInfo]::new('a', [ConsoleKey]::A, $false, $false, $false)
                [ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            )

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PickerPageSize 1 -PassThru)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'curl'
            $actions = [Regex]::Matches((Get-CapturedPickerText), '\[A\] (Select|Clear) all').Value -join '|'
            $actions | Should-Be '[A] Select all|[A] Select all|[A] Select all|[A] Select all|[A] Clear all|[A] Select all'
            $returnActions = [Regex]::Matches((Get-CapturedPickerText), '\[Enter\] Return (highlighted|\d+ selected)').Value -join '|'
            $returnActions | Should-Be '[Enter] Return highlighted|[Enter] Return 1 selected|[Enter] Return 1 selected|[Enter] Return 2 selected|[Enter] Return 3 selected|[Enter] Return 1 selected'
        }

        It 'uses a focused picker when selecting dependency lookup targets' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keyReader = {
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            }

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru -PickerMode Dependency)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'git'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'DEPENDENCY LOOKUP / HOMEBREW' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Inspect highlighted' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*E export*' -or $Object -like '*R remove*' -or $Object -like '*U upgrade*' } -Times 0 -Exactly
        }

        It 'toggles the installed package browser to explicitly requested packages with I' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
                'brew list --installed-on-request' = (& $script:NewTestCommandResponse -Output @('curl'))
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('i', [ConsoleKey]::I, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'curl'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Show requested only' } -Times 1 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Show all installed' } -Times 1 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*inventory: explicitly requested*' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { (@($Object) -join '') -like '*NOTICE*' } -Times 0 -Exactly
        }

        It 'toggles the dependency target picker to explicitly requested packages with I' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
                'brew list --installed-on-request' = (& $script:NewTestCommandResponse -Output @('curl'))
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('i', [ConsoleKey]::I, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru -PickerMode Dependency)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'curl'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'DEPENDENCY LOOKUP / HOMEBREW' } -Times 2
        }

        It 'returns the current package when PassThru is used without a selection' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @('visual-studio-code 1.89.0'))
            }

            $keyReader = {
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            }

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'git'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Return highlighted' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*source: All*' } -Times 1
        }

        It 'shows keyboard help when question mark is pressed and returns on Esc' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('?', [ConsoleKey]::Oem2, $true, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]27, [ConsoleKey]::Escape, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$([char]0x25C8) NAVIGATION" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$([char]0x25C2) RETURN" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Show-InstalledPlatformPackage Help' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Enter or D: ' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'view dependencies for the highlighted package' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Esc: ' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' View dependencies' } -Times 2 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'V: ' } -Times 0 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'I: ' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'switch between all installed and explicitly requested packages' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'E: ' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'export visible packages, or selected packages when any are selected, to JSON or CSV' } -Times 1
        }

        It 'loads missing winget descriptions only when V is pressed' {
            $wingetListJson = @{
                Sources = @(
                    @{
                        Packages = @(
                            @{
                                PackageName = 'Git'
                                PackageIdentifier = 'Git.Git'
                                Version = '2.45.1'
                                Source = 'winget'
                            }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress
            $wingetShowJson = @{
                DefaultLocale = @{
                    Description = 'Distributed version control system'
                }
            } | ConvertTo-Json -Depth 4 -Compress

            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetListJson))
                'winget show --id Git.Git --exact --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetShowJson))
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('v', [ConsoleKey]::V, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Press V to load' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Loading description...' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Distributed version control system' } -Times 1
            @($script:Invocations | Where-Object { $_.Key -eq 'winget show --id Git.Git --exact --accept-source-agreements --output json' }).Count | Should-Be 1
        }

        It 'starts at winget and previews the next source throughout the cycle' {
            $wingetListJson = @{
                Sources = @(
                    @{
                        Packages = @(
                            @{
                                PackageName = 'Git'
                                PackageIdentifier = 'Git.Git'
                                Version = '2.45.1'
                                Source = 'winget'
                            }
                            @{
                                PackageName = 'App Installer'
                                PackageIdentifier = 'Microsoft.AppInstaller'
                                Version = '1.24.12371.0'
                                Source = 'msstore'
                            }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress

            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetListJson))
            }

            $keyReader = & $script:NewKeyReader -Values @(
                [ConsoleKeyInfo]::new('s', [ConsoleKey]::S, $false, $false, $false)
                [ConsoleKeyInfo]::new('s', [ConsoleKey]::S, $false, $false, $false)
                [ConsoleKeyInfo]::new('s', [ConsoleKey]::S, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            )

            $result = @(Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            $sourceTransitions = [Regex]::Matches((Get-CapturedPickerText), 'source: (?:winget|All|msstore)\b|Show (?:all sources|winget|msstore)\b').Value -join '|'
            $sourceTransitions | Should-Be 'source: winget|Show all sources|source: All|Show msstore|source: msstore|Show winget|source: winget|Show all sources'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -match '^\s*\[I\]$' } -Times 0 -Exactly
        }

        It 'keeps picker table rows within the current console width' {
            $wingetListJson = @{
                Sources = @(
                    @{
                        Packages = @(
                            @{
                                PackageName = 'Git'
                                PackageIdentifier = 'Git.Git'
                                Version = '17.0.1010.2'
                                Source = 'homebrew/core'
                            }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress

            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetListJson))
            }

            $keyReader = {
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            }

            $null = Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader

            $tableLines = @(
                $script:HostOutput |
                    ForEach-Object { ([String]::Join('', [String[]]$_)) -replace "$([Char]27)\[[0-9;]*m", '' } |
                    Where-Object {
                        $_ -match '^\s+Name\s+' -or
                        $_ -match '^>\s+'
                    }
            )

            $tableLines.Count | Should-BeGreaterThan 1
            ($tableLines | Where-Object { $_ -match '^\s+Name\s+' } | Select-Object -First 1) | Should-MatchString '\b(?:Version|Ver)\b'
            ($tableLines | Where-Object { $_ -match '^\s+Name\s+' } | Select-Object -First 1) | Should-MatchString '\b(?:Type|Typ)\b'
            ($tableLines | Where-Object { $_ -match '^\s+Name\s+' } | Select-Object -First 1) | Should-MatchString '\b(?:Source|Src)\b'
            ($tableLines | Where-Object { $_ -match '^>\s+' } | Select-Object -First 1) | Should-MatchString 'homebrew/core'
            (($tableLines | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum) | Should-BeLessThanOrEqual (Get-TestPickerLineLimit)
        }

        It 'shows both dependency directions from the picker with D' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith {
                param(
                    [Object[]]$Package,
                    [String]$Direction,
                    [String]$PackageManager,
                    [ScriptBlock]$CommandRunner
                )

                if ($Direction -eq 'DependsOn')
                {
                    return @([PSCustomObject]@{ RelatedPackage = 'gettext'; DependencyType = 'Dependency'; Installed = $true })
                }

                return @([PSCustomObject]@{ RelatedPackage = 'curl'; DependencyType = 'Dependent'; Installed = $true })
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('d', [ConsoleKey]::D, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'DependsOn' } -Times 1
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'RequiredBy' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'PACKAGE RELATIONSHIPS / HOMEBREW' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$([char]0x25C7) PACKAGE DETAILS" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq "$([char]0x25C9) RELATIONSHIPS" } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -match '^\s*\[Backspace\]$' } -Times 0 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Resolving dependencies...' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Dependencies [DependsOn + RequiredBy]' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Dependencies [DependsOn]' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Dependencies [RequiredBy]' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Package list' } -Times 1
        }

        It 'shows only direct dependencies for winget from the picker with D' {
            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = Get-TestCommandResponse -ExitCode 1 -Output @('Unrecognized argument: --output')
                'winget list --accept-source-agreements' = Get-TestCommandResponse -Output @(
                    'Name               Id                          Version Source'
                    '--------------------------------------------------------------'
                    'Git                Git.Git                     2.44.0  winget'
                )
                'winget show --id Git.Git --exact --accept-source-agreements' = Get-TestCommandResponse -Output @(
                    'Dependencies:'
                    '  Package Dependencies:'
                    '    Microsoft.VCRedist.2015+.x64'
                )
            }
            $keyReader = & $script:NewKeyReader -Values @(
                [ConsoleKeyInfo]::new('d', [ConsoleKey]::D, $false, $false, $false)
                [ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            )

            $null = Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader

            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Dependencies [DependsOn]' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*Microsoft.VCRedist.2015+.x64*' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -match 'RequiredBy|Dependency lookup failed' } -Times 0 -Exactly
        }

        It 'returns from dependency view to the package list on <Name> when manager navigation is enabled' -TestCases @(
            @{ Name = 'Esc'; Key = [ConsoleKey]::Escape; CharCode = 27 }
            @{ Name = 'Backspace'; Key = [ConsoleKey]::Backspace; CharCode = 8 }
            @{ Name = 'Delete'; Key = [ConsoleKey]::Delete; CharCode = 0 }
        ) {
            param($Name, $Key, $CharCode)

            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith {
                param(
                    [Object[]]$Package,
                    [String]$Direction,
                    [String]$PackageManager,
                    [ScriptBlock]$CommandRunner
                )

                return @([PSCustomObject]@{ RelatedPackage = 'gettext'; DependencyType = 'Dependency'; Installed = $true })
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('d', [ConsoleKey]::D, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('r', [ConsoleKey]::R, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]$CharCode, $Key, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -ReturnToPlatformPackageManagerOnBackKey)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' View dependencies' } -Times 2 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Remove package' } -Times 0 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'PACKAGE RELATIONSHIPS / HOMEBREW' } -Times 2
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Package list' } -Times 2
        }

        It 'invokes Remove-PlatformPackage from the picker when R is confirmed' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Remove-PlatformPackage -MockWith {
                [PSCustomObject]@{
                    Removed = 1
                    Failed = 0
                    Skipped = 0
                    Results = @([PSCustomObject]@{ Status = 'Removed' })
                }
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('r', [ConsoleKey]::R, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('y', [ConsoleKey]::Y, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Remove-PlatformPackage -ParameterFilter {
                $PackageManager -eq 'brew' -and
                $All -and
                @($IncludePackage).Count -eq 1 -and
                @($IncludePackage)[0] -eq 'git'
            } -Times 1
            (Get-CapturedPickerText) | Should-MatchString 'Removal of git completed\. Removed: 1; Failed: 0; Skipped: 0\.'
        }

        It 'shows winget remediation text after a browser-launched remove failure' {
            $wingetListJson = @{
                Sources = @(
                    @{
                        SourceDetails = @{
                            Name = 'winget'
                        }
                        Packages = @(
                            @{
                                PackageName = 'Pandoc'
                                PackageIdentifier = 'JohnMacFarlane.Pandoc'
                                Version = '3.9.0.2'
                            }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress
            $removeFailureMessage = 'winget uninstall --id JohnMacFarlane.Pandoc --exact --source winget --accept-source-agreements failed. Remediation: close running Pandoc processes and retry the uninstall.'
            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetListJson))
                'winget uninstall --id JohnMacFarlane.Pandoc --exact --source winget --accept-source-agreements' = (& $script:NewTestCommandResponse -ExitCode 1603 -Output @($removeFailureMessage))
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('r', [ConsoleKey]::R, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('y', [ConsoleKey]::Y, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader -ReturnToPlatformPackageManagerOnBackKey -WarningAction SilentlyContinue)

            $result.Count | Should-Be 0
            $visibleOutput = Get-CapturedPickerText
            $visibleOutput | Should-MatchString 'Removal of Pandoc did not complete\. Failed: 1\.'
            $visibleOutput | Should-MatchString 'winget uninstall --id JohnMacFarlane\.Pandoc --exact --source winget --accept-source-agreements'
            $visibleOutput | Should-MatchString 'Remediation: close running Pandoc processes and retry the uninstall'
        }

        It 'invokes Upgrade-PlatformPackage from the picker when U is confirmed' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Upgrade-PlatformPackage -MockWith {
                [PSCustomObject]@{
                    Upgraded = 1
                    Failed = 0
                    Skipped = 0
                    Results = @([PSCustomObject]@{ Status = 'Upgraded' })
                }
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('u', [ConsoleKey]::U, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('y', [ConsoleKey]::Y, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Should-Invoke -CommandName Upgrade-PlatformPackage -ParameterFilter {
                $PackageManager -eq 'brew' -and
                $All -and
                $SkipRefresh -and
                @($IncludePackage).Count -eq 1 -and
                @($IncludePackage)[0] -eq 'git'
            } -Times 1
            (Get-CapturedPickerText) | Should-MatchString 'Upgrade of git completed\. Upgraded: 1; Failed: 0; Skipped: 0\.'
        }

        It 'explains when the highlighted winget package has no available upgrade' {
            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = Get-TestCommandResponse -Output @(
                    '{"Sources":[{"SourceDetails":{"Name":"winget"},"Packages":['
                    '{"PackageName":"Git","PackageIdentifier":"Git.Git","Version":"2.44.0"},'
                    '{"PackageName":"PowerShell","PackageIdentifier":"Microsoft.PowerShell","Version":"7.4.2"}]}]}'
                )
                'winget upgrade --accept-source-agreements --output json' = Get-TestCommandResponse -Output @(
                    '{"Sources":[{"SourceDetails":{"Name":"winget"},"Packages":['
                    '{"PackageName":"PowerShell","PackageIdentifier":"Microsoft.PowerShell","Version":"7.4.2","Available":"7.4.3"}]}]}'
                )
            }
            $keyReader = & $script:NewKeyReader -Values @(
                [ConsoleKeyInfo]::new('u', [ConsoleKey]::U, $false, $false, $false)
                [ConsoleKeyInfo]::new('y', [ConsoleKey]::Y, $false, $false, $false)
                [ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            )

            $null = Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader

            (Get-CapturedPickerText) | Should-MatchString 'No upgrade is available for Git\.'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'No package upgrades matched the requested filters.' } -Times 1
            @($script:Invocations | Where-Object { $_.StreamOutput }).Count | Should-Be 0
        }

        It 'shows winget remediation text after a browser-launched upgrade failure' {
            $wingetListJson = @{
                Sources = @(
                    @{
                        Packages = @(
                            @{
                                PackageName = 'Pandoc 3.9.0.2'
                                PackageIdentifier = 'JohnMacFarlane.Pandoc'
                                Version = '3.9.0.2'
                                Source = 'winget'
                            }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress
            $wingetUpgradeJson = @{
                Sources = @(
                    @{
                        SourceDetails = @{
                            Name = 'winget'
                        }
                        Packages = @(
                            @{
                                PackageName = 'Pandoc 3.9.0.2'
                                PackageIdentifier = 'JohnMacFarlane.Pandoc'
                                Version = '3.9.0.2'
                                Available = '3.10'
                            }
                        )
                    }
                )
            } | ConvertTo-Json -Depth 6 -Compress
            $runner = & $script:NewPackageCommandRunner @{
                'winget list --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetListJson))
                'winget upgrade --accept-source-agreements --output json' = (& $script:NewTestCommandResponse -Output @($wingetUpgradeJson))
                'winget upgrade --id JohnMacFarlane.Pandoc --exact --source winget --accept-package-agreements --accept-source-agreements' = (& $script:NewTestCommandResponse -ExitCode -1978335184 -Output @())
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('u', [ConsoleKey]::U, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('y', [ConsoleKey]::Y, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager winget -CommandRunner $runner -KeyReader $keyReader -ReturnToPlatformPackageManagerOnBackKey -WarningAction SilentlyContinue)

            $result.Count | Should-Be 0
            $visibleOutput = Get-CapturedPickerText
            $visibleOutput | Should-MatchString 'Upgrade of Pandoc 3\.9\.0\.2 did not complete\. Failed: 1\.'
            $visibleOutput | Should-MatchString 'APPINSTALLER_CLI_ERROR_EXEC_UNINSTALL_COMMAND_FAILED'
            $visibleOutput | Should-MatchString 'Running uninstall command failed'
            $visibleOutput | Should-MatchString 'winget uninstall --id JohnMacFarlane\.Pandoc --exact --source winget'
            $visibleOutput | Should-MatchString 'winget install --id JohnMacFarlane\.Pandoc --exact --source winget'
        }

        It 'exports visible packages from the picker with Enter accepting JSON and packages only' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'installed-packages'
            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $keys.Enqueue([System.ConsoleKeyInfo]::new('e', [ConsoleKey]::E, $false, $false, $false))
            foreach ($pathChar in $exportPath.ToCharArray())
            {
                $keys.Enqueue([System.ConsoleKeyInfo]::new($pathChar, [ConsoleKey]::A, $false, $false, $false))
            }
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true))
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            Test-Path -LiteralPath $exportPath | Should-BeTruthy
            $exportedPackages = Get-Content -LiteralPath $exportPath -Raw | ConvertFrom-Json
            $exportedPackages.Count | Should-Be 2
            ($exportedPackages | Where-Object { $_.Name -eq 'git' }).InstalledVersion | Should-Be '2.44.0'
            ($exportedPackages | Where-Object { $_.Name -eq 'git' }).InstallCommand | Should-Be 'brew install git'
            ($exportedPackages | Where-Object { $_.Name -eq 'curl' }).PackageManager | Should-Be 'brew'
            (Get-CapturedPickerText) | Should-MatchString 'Exported 2 package\(s\) to .*installed-packages \(JSON\)'
        }

        It 'exports selected packages to CSV with dependencies from the picker' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith {
                param(
                    [Object[]]$Package,
                    [String]$Direction,
                    [String]$PackageManager,
                    [ScriptBlock]$CommandRunner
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
                        Installed = $false
                        Notes = ''
                    })
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'selected-packages.csv'
            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $keys.Enqueue([System.ConsoleKeyInfo]::new(' ', [ConsoleKey]::Spacebar, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new('e', [ConsoleKey]::E, $false, $false, $false))
            foreach ($pathChar in $exportPath.ToCharArray())
            {
                $keys.Enqueue([System.ConsoleKeyInfo]::new($pathChar, [ConsoleKey]::A, $false, $false, $false))
            }
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new('3', [ConsoleKey]::D3, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true))
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru)

            $result.Count | Should-Be 0
            Test-Path -LiteralPath $exportPath | Should-BeTruthy
            $exportedPackages = @(Import-Csv -LiteralPath $exportPath)
            $exportedPackages.Count | Should-Be 1
            $exportedPackages[0].Name | Should-Be 'curl'
            $exportedPackages[0].DependsOn | Should-Be 'openssl'
            $exportedPackages[0].RequiredBy | Should-Be 'git-extras'
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'DependsOn' } -Times 1
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'RequiredBy' } -Times 1
            (Get-CapturedPickerText) | Should-MatchString 'Exported 1 package\(s\) with dependencies and required-by relationships to .*selected-packages\.csv \(CSV\)'
        }

        It 'exports direct dependencies without resolving required-by relationships' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            Mock -CommandName Get-PlatformPackageDependency -MockWith {
                param(
                    [Object[]]$Package,
                    [String]$Direction,
                    [String]$PackageManager,
                    [ScriptBlock]$CommandRunner
                )

                return @([PSCustomObject]@{
                        Direction = $Direction
                        Relationship = "$($Package[0].Name) -> openssl"
                        RelatedPackage = 'openssl'
                        DependencyType = 'Dependency'
                        Installed = $true
                        Notes = ''
                    })
            }

            $exportPath = Join-Path -Path $TestDrive -ChildPath 'direct-dependencies.csv'
            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            $keys.Enqueue([System.ConsoleKeyInfo]::new('e', [ConsoleKey]::E, $false, $false, $false))
            foreach ($pathChar in $exportPath.ToCharArray())
            {
                $keys.Enqueue([System.ConsoleKeyInfo]::new($pathChar, [ConsoleKey]::A, $false, $false, $false))
            }
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new('y', [ConsoleKey]::Y, $false, $false, $false))
            $keys.Enqueue([System.ConsoleKeyInfo]::new([Char]3, [ConsoleKey]::C, $false, $false, $true))
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader)

            $result.Count | Should-Be 0
            $exportedPackages = @(Import-Csv -LiteralPath $exportPath)
            $exportedPackages[0].DependsOn | Should-Be 'openssl'
            $exportedPackages[0].RequiredBy | Should-Be ''
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'DependsOn' } -Times 1
            Should-Invoke -CommandName Get-PlatformPackageDependency -ParameterFilter { $Direction -eq 'RequiredBy' } -Times 0 -Exactly
        }

        It 'filters picker results by package name when F is pressed' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'curl 8.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('f', [ConsoleKey]::F, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('g', [ConsoleKey]::G, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'git'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Current filter: g' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Set name/ID filter' } -Times 1 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Edit name/ID filter' } -Times 1 -Exactly
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*filter: g*' } -Times 1
        }

        It 'treats lowercase q as filter text instead of cancel' {
            $runner = & $script:NewPackageCommandRunner @{
                'brew list --formula --versions' = (& $script:NewTestCommandResponse -Output @('git 2.44.0', 'jq 1.7.1'))
                'brew list --cask --versions' = (& $script:NewTestCommandResponse -Output @())
            }

            $keys = [System.Collections.Generic.Queue[System.ConsoleKeyInfo]]::new()
            @(
                [System.ConsoleKeyInfo]::new('f', [ConsoleKey]::F, $false, $false, $false)
                [System.ConsoleKeyInfo]::new('q', [ConsoleKey]::Q, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
                [System.ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false)
            ) | ForEach-Object { $keys.Enqueue($_) }
            $keyReader = {
                return $keys.Dequeue()
            }.GetNewClosure()

            $result = @(Show-InstalledPlatformPackage -PackageManager brew -CommandRunner $runner -KeyReader $keyReader -PassThru)

            $result.Count | Should-Be 1
            $result[0].Name | Should-Be 'jq'
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Current filter: q' } -Times 1
            Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '*filter: q*' } -Times 1
        }
    }
}
