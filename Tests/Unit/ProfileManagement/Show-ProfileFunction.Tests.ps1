#Requires -Modules Pester

<#
.SYNOPSIS
    Unit tests for Show-ProfileFunction function.

.DESCRIPTION
    Tests the Show-ProfileFunction function including category filtering,
    short alias resolution, display name matching, and output formatting.

.NOTES
    These tests use a temporary Functions directory structure with mock .ps1 files
    to avoid coupling to the actual profile contents.
#>

BeforeAll {
    # Suppress progress bars to prevent freezing in non-interactive environments
    $Global:ProgressPreference = 'SilentlyContinue'

    # Load the function under test
    . "$PSScriptRoot/../../../Functions/ProfileManagement/Show-ProfileFunction.ps1"

    # Create a temporary Functions directory structure for testing
    $script:TestRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "ShowProfileFunctionsTests-$(Get-Random)"
    $script:TestFunctionsDir = Join-Path -Path $script:TestRoot -ChildPath 'Functions'

    # Clean up from any prior run
    if (Test-Path $script:TestRoot)
    {
        Remove-Item -Path $script:TestRoot -Recurse -Force
    }

    # Create category directories and mock function files
    $categories = @{
        'ActiveDirectory' = @(
            @{ Name = 'Test-ADCredential'; Synopsis = 'Test Active Directory credentials.' }
        )
        'Developer' = @(
            @{ Name = 'Import-DotEnv'; Synopsis = 'Loads environment variables from dotenv files.' }
            @{ Name = 'Get-DotNetVersion'; Synopsis = 'Gets installed .NET Framework versions.' }
        )
        'NetworkAndDns' = @(
            @{ Name = 'Test-Port'; Synopsis = 'Tests TCP or UDP port connectivity.' }
            @{ Name = 'Get-DnsRecord'; Synopsis = 'Retrieves DNS records for a domain.' }
        )
        'SystemAdministration' = @(
            @{ Name = 'Test-Admin'; Synopsis = 'Determines if session has elevated privileges.' }
        )
        'Utilities' = @(
            @{ Name = 'Format-Byte'; Synopsis = 'Formats byte quantities into human-friendly units.' }
        )
        'PrivateOnly' = @(
            @{ Name = 'Get-PrivateFileFunction'; FileName = 'PrivateFile'; Synopsis = 'Must be hidden because its file name is private.' }
            @{ Name = 'PrivateFunction'; FileName = 'Get-PrivateFunction'; Synopsis = 'Must be hidden because its function name is private.' }
        )
    }

    foreach ($catName in $categories.Keys)
    {
        $catDir = Join-Path -Path $script:TestFunctionsDir -ChildPath $catName
        New-Item -Path $catDir -ItemType Directory -Force | Out-Null

        foreach ($func in $categories[$catName])
        {
            $funcContent = @"
function $($func.Name)
{
    <#
    .SYNOPSIS
        $($func.Synopsis)
    #>
    [CmdletBinding()]
    param()
    Write-Output 'mock'
}
"@
            if ($func.Name -eq 'Test-ADCredential')
            {
                $funcContent += "`nSet-Alias -Name 'tad' -Value 'Test-ADCredential'`n"
            }

            $fileName = if ($func.FileName) { $func.FileName } else { $func.Name }
            $funcFile = Join-Path -Path $catDir -ChildPath "$fileName.ps1"
            [System.IO.File]::WriteAllText($funcFile, $funcContent, [System.Text.UTF8Encoding]::new($false))
        }
    }

    # Create a mock profile file so the function can resolve the Functions path
    $profileContent = '# mock profile'
    $profileFile = Join-Path -Path $script:TestRoot -ChildPath 'Microsoft.PowerShell_profile.ps1'
    [System.IO.File]::WriteAllText($profileFile, $profileContent, [System.Text.UTF8Encoding]::new($false))
}

AfterAll {
    if (Test-Path $script:TestRoot)
    {
        Remove-Item -Path $script:TestRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Show-ProfileFunction' {
    BeforeAll {
        # Override $PROFILE so the function finds our test Functions directory
        $script:OriginalProfile = $PROFILE
        Set-Variable -Name 'PROFILE' -Value (Join-Path -Path $script:TestRoot -ChildPath 'Microsoft.PowerShell_profile.ps1') -Scope Global
    }

    AfterAll {
        Set-Variable -Name 'PROFILE' -Value $script:OriginalProfile -Scope Global
    }

    Context 'No category filter (show all)' {
        It 'Should display all categories when no -Category is specified' {
            $output = Show-ProfileFunction 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
            $outputText | Should-MatchString 'Developer'
            $outputText | Should-MatchString 'Network And Dns'
            $outputText | Should-MatchString 'System Administration'
            $outputText | Should-MatchString 'Utilities'
        }

        It 'Should display all function names when no -Category is specified' {
            $output = Show-ProfileFunction 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Test-ADCredential'
            $outputText | Should-MatchString 'Import-DotEnv'
            $outputText | Should-MatchString 'Test-Port'
            $outputText | Should-MatchString 'Test-Admin'
            $outputText | Should-MatchString 'Format-Byte'
        }

        It 'Should show correct total count across all categories' {
            $output = Show-ProfileFunction 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString '7 functions'
            $outputText | Should-MatchString '5 categories'
        }

        It 'Should not display private files or private functions' {
            $outputText = (Show-ProfileFunction 6>&1 | Out-String)

            $outputText | Should -Not -Match 'PrivateOnly|Get-PrivateFileFunction|PrivateFunction'
            $outputText | Should-MatchString '7 functions'
            $outputText | Should-MatchString '5 categories'
        }
    }

    Context 'Category filtering with folder names' {
        It 'Should filter to a single category by exact folder name' {
            $output = Show-ProfileFunction -Category 'ActiveDirectory' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
            $outputText | Should-MatchString 'Test-ADCredential'
            $outputText | Should-MatchString '1 functions'
            $outputText | Should-MatchString '1 categories'
        }

        It 'Should filter to a single category case-insensitively' {
            $output = Show-ProfileFunction -Category 'activedirectory' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
            $outputText | Should-MatchString 'Test-ADCredential'
        }

        It 'Should filter to multiple categories by folder name' {
            $output = Show-ProfileFunction -Category 'Developer', 'Utilities' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Developer'
            $outputText | Should-MatchString 'Import-DotEnv'
            $outputText | Should-MatchString 'Utilities'
            $outputText | Should-MatchString 'Format-Byte'
            $outputText | Should-MatchString '3 functions'
            $outputText | Should-MatchString '2 categories'
        }

        It 'Should not show categories not requested' {
            $output = Show-ProfileFunction -Category 'Utilities' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-NotMatchString 'Active Directory'
            $outputText | Should-NotMatchString 'Developer'
            $outputText | Should-NotMatchString 'Network And Dns'
        }
    }

    Context 'Category filtering with short aliases' {
        It 'Should resolve "ad" to ActiveDirectory' {
            $output = Show-ProfileFunction -Category 'ad' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
            $outputText | Should-MatchString 'Test-ADCredential'
        }

        It 'Should resolve "dev" to Developer' {
            $output = Show-ProfileFunction -Category 'dev' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Developer'
            $outputText | Should-MatchString 'Import-DotEnv'
        }

        It 'Should resolve "network" to NetworkAndDns' {
            $output = Show-ProfileFunction -Category 'network' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Network And Dns'
            $outputText | Should-MatchString 'Test-Port'
        }

        It 'Should resolve "dns" to NetworkAndDns' {
            $output = Show-ProfileFunction -Category 'dns' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Network And Dns'
        }

        It 'Should resolve "sysadmin" to SystemAdministration' {
            $output = Show-ProfileFunction -Category 'sysadmin' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'System Administration'
            $outputText | Should-MatchString 'Test-Admin'
        }

        It 'Should resolve "sys" to SystemAdministration' {
            $output = Show-ProfileFunction -Category 'sys' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'System Administration'
        }

        It 'Should resolve "admin" to SystemAdministration' {
            $output = Show-ProfileFunction -Category 'admin' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'System Administration'
        }

        It 'Should resolve "utils" to Utilities' {
            $output = Show-ProfileFunction -Category 'utils' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Utilities'
            $outputText | Should-MatchString 'Format-Byte'
        }

        It 'Should resolve "util" to Utilities' {
            $output = Show-ProfileFunction -Category 'util' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Utilities'
        }

        It 'Short aliases should be case-insensitive' {
            $output = Show-ProfileFunction -Category 'AD' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
        }
    }

    Context 'Category filtering with display names (spaced)' {
        It 'Should resolve "Active Directory" (spaced display name)' {
            $output = Show-ProfileFunction -Category 'Active Directory' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
            $outputText | Should-MatchString 'Test-ADCredential'
        }

        It 'Should resolve "Network And Dns" (spaced display name)' {
            $output = Show-ProfileFunction -Category 'Network And Dns' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Network And Dns'
            $outputText | Should-MatchString 'Test-Port'
        }

        It 'Spaced display names should be case-insensitive' {
            $output = Show-ProfileFunction -Category 'active directory' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Active Directory'
        }
    }

    Context 'Category positional parameter' {
        It 'Should accept Category as a positional parameter' {
            $output = Show-ProfileFunction 'dev' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Developer'
            $outputText | Should-MatchString 'Import-DotEnv'
        }
    }

    Context 'Unknown category handling' {
        It 'Should warn for unknown category names' {
            $warnings = Show-ProfileFunction -Category 'bogus' 3>&1
            ($warnings | Out-String) | Should-MatchString "Unknown category: 'bogus'"
        }

        It 'Should warn no valid categories when all are unknown' {
            $warnings = Show-ProfileFunction -Category 'bogus' 3>&1
            ($warnings | Out-String) | Should-MatchString 'No valid categories specified'
        }

        It 'Should show valid category even if another is unknown' {
            $allOutput = Show-ProfileFunction -Category 'dev', 'bogus' *>&1
            $outputText = ($allOutput | Out-String)

            $outputText | Should-MatchString 'Developer'
            $outputText | Should-MatchString "Unknown category: 'bogus'"
        }
    }

    Context 'Synopsis display' {
        It 'Should display the synopsis for each function' {
            $output = Show-ProfileFunction -Category 'ad' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Test Active Directory credentials'
        }

        It 'Should display functions sorted alphabetically within a category' {
            $output = Show-ProfileFunction -Category 'dev' 6>&1
            $outputText = ($output | Out-String)

            # Get-DotNetVersion should appear before Import-DotEnv
            $dotnetPos = $outputText.IndexOf('Get-DotNetVersion')
            $importPos = $outputText.IndexOf('Import-DotEnv')
            $dotnetPos | Should-BeLessThan $importPos
        }
    }

    Context 'Output footer' {
        It 'Should display Get-Help hint in footer' {
            $output = Show-ProfileFunction -Category 'ad' 6>&1
            $outputText = ($output | Out-String)

            $outputText | Should-MatchString 'Get-Help'
        }
    }

    Context 'Console theme' {
        It 'Should use only the monochrome dashboard palette' {
            $script:ThemeHostOutput = [System.Collections.Generic.List[String]]::new()
            Mock -CommandName Write-Host -MockWith {
                if ($null -ne $Object)
                {
                    [void]$script:ThemeHostOutput.Add([String]$Object)
                }
            }

            Show-ProfileFunction -Category 'ad'
            $output = $script:ThemeHostOutput -join [Environment]::NewLine
            $ansiCodes = @(
                [Regex]::Matches($output, "$([Char]27)\[(?<Code>[0-9;]+)m") |
                    ForEach-Object { $_.Groups['Code'].Value } |
                    Sort-Object -Unique
            )

            $ansiCodes | Should-ContainCollection '38;5;37'
            $ansiCodes | Should-ContainCollection '38;5;244'
            $ansiCodes | Should-ContainCollection '0'
            $ansiCodes.Count | Should-Be 3
        }

        It 'Should distinguish muted categories and aliases from accent function names' {
            $script:ThemeHostOutput = [System.Collections.Generic.List[String]]::new()
            Mock -CommandName Write-Host -MockWith {
                if ($null -ne $Object)
                {
                    [void]$script:ThemeHostOutput.Add([String]$Object)
                }
            }

            Show-ProfileFunction -Category 'ad'
            $output = $script:ThemeHostOutput -join [Environment]::NewLine
            $escapeCharacter = [String][Char]27
            $accent = "$escapeCharacter[38;5;37m"
            $muted = "$escapeCharacter[38;5;244m"
            $reset = "$escapeCharacter[0m"

            $output | Should -Match ([Regex]::Escape("${muted}Active Directory:${reset}"))
            $output | Should -Match ([Regex]::Escape("${accent}Test-ADCredential${reset}"))
            $output | Should -Match ([Regex]::Escape("${muted} (tad)${reset}"))
        }

        It 'Should preserve output text after ANSI is removed' {
            $script:ThemeHostOutput = [System.Collections.Generic.List[String]]::new()
            Mock -CommandName Write-Host -MockWith {
                if ($null -ne $Object)
                {
                    [void]$script:ThemeHostOutput.Add([String]$Object)
                }
            }

            Show-ProfileFunction -Category 'ad'
            $output = $script:ThemeHostOutput -join [Environment]::NewLine
            $plainOutput = $output -replace "$([Char]27)\[[0-9;]+m", ''

            $plainOutput | Should-MatchString 'Active Directory'
            $plainOutput | Should-MatchString 'Test-ADCredential'
            $plainOutput | Should-MatchString 'Test Active Directory credentials'
        }
    }
}
