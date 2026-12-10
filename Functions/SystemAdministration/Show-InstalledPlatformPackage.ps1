if (-not (Test-Path -LiteralPath 'Function:\Get-PlatformPackageSourceCompletion'))
{
    . (Join-Path -Path $PSScriptRoot -ChildPath 'Private/GetPlatformPackageSourceCompletion.ps1')
}

function Show-InstalledPlatformPackage
{
    <#
    .SYNOPSIS
        Displays installed packages from the native platform package manager.

    .DESCRIPTION
        Gets installed packages by calling Get-PlatformPackage and renders them in a
        interactive browser when a console is available. The browser supports paging,
        source and name filtering, dependency inspection, JSON/CSV export, and package
        actions on winget, Homebrew, apt, and apk.

        Use -NonInteractive to bypass the interactive browser and return package objects
        directly. Use -ExportPath to bypass the interactive browser and write installed
        package records to JSON or CSV. Use -PassThru to select one or more packages in
        the browser and return them when Enter is pressed. If nothing is selected, Enter
        returns the current package. Press I in the browser to switch between all installed
        packages and explicitly requested packages, including in dependency-target selection.

    .PARAMETER Name
        Optional package names or wildcard patterns to include. Matches package Name or Id.

    .PARAMETER ExcludePackage
        Optional package names or wildcard patterns to exclude. Matches package Name or Id.

    .PARAMETER ExplicitOnly
        Opens the browser with packages identified by the native package manager as
        explicitly requested. Press I in the browser to switch inventory scope. Homebrew
        casks are omitted, WinGet is unsupported, and APK world constraints are preserved
        in matching package records.

    .PARAMETER FilterSource
        Sets the initial source filter in the interactive browser. When specified, the browser
        opens showing only packages from this source. Press S in the browser to cycle through
        available sources. With -ExportPath, exports only packages from this source.

    .PARAMETER NonInteractive
        Returns installed package records without opening the interactive browser. The
        previous -AsObject spelling is retained as an alias.

    .PARAMETER PassThru
        Allows packages to be selected in the interactive browser and returns the selected
        package records when Enter is pressed. If nothing is selected, returns the current
        package record.

    .PARAMETER ExportPath
        Writes matching installed package records to this file without opening the
        interactive browser.

    .PARAMETER ExportFormat
        Export format. Auto infers JSON or CSV from the ExportPath extension.

    .PARAMETER ExportDependencyMode
        Dependency relationships to include in the export. None exports package records
        only. DependsOn includes direct dependencies. Both includes direct dependencies
        and required-by relationships. winget supports only None and DependsOn; requesting
        Both for winget throws an unsupported-value error.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage

        Opens the interactive installed package browser for the detected package manager.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -Name 'git*'

        Opens the browser filtered to packages whose name or id matches git*.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -ExcludePackage '*preview*'

        Opens the browser excluding packages whose name or id matches *preview*.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -NonInteractive

        Returns installed packages as objects without opening the browser.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -ExplicitOnly -ExportPath ./requested-packages.json

        Exports explicitly requested packages supported by the detected package manager.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -NonInteractive | Format-Table Name, InstalledVersion, Source

        Returns installed packages and formats them as a table.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -ExportPath ./installed-packages.json

        Exports installed packages to JSON without opening the browser.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -FilterSource homebrew/cask -ExportPath ./casks.json

        Exports only installed packages from the selected source.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -Name 'git' -ExportPath ./git.csv -ExportDependencyMode Both

        Exports matching packages to CSV with direct and required-by dependency
        relationships.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -PassThru

        Opens the browser, lets you select packages with Space, and returns the selected
        records when Enter is pressed. If nothing is selected, Enter returns the current
        package.

        Press E in the browser to export the visible packages, or the selected packages
        when selection mode has active selections, to JSON or CSV.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -PassThru -Name 'node*' | Format-Table

        Opens the browser for matching node packages and formats the selected results.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -PackageManager winget

        Opens the browser using winget.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -PackageManager brew

        Opens the browser using Homebrew.

    .EXAMPLE
        PS > Show-InstalledPlatformPackage -Verbose

        Opens the browser and writes dependency-loading details to verbose output.

    .OUTPUTS
        System.Management.Automation.PSCustomObject

    .NOTES
        Author: Jon LaBelle
        License: MIT
        Source: https://github.com/jonlabelle/pwsh-profile/blob/main/Functions/SystemAdministration/Show-InstalledPlatformPackage.ps1

    .LINK
        https://github.com/jonlabelle/pwsh-profile/blob/main/Functions/SystemAdministration/Show-InstalledPlatformPackage.ps1
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject], [PSCustomObject[]], [Object[]])]
    param(
        [Parameter(Position = 0)]
        [Alias('PackageName', 'Include', 'IncludePackage')]
        [String[]]$Name = @(),

        [Parameter()]
        [Alias('Exclude')]
        [String[]]$ExcludePackage = @(),

        [Parameter()]
        [Switch]$ExplicitOnly,

        [Parameter()]
        [ArgumentCompleter({
                Get-PlatformPackageSourceCompletion -WordToComplete $args[2] -BoundParameters $args[4]
            })]
        [String]$FilterSource = '',

        [Parameter()]
        [Alias('AsObject')]
        [Switch]$NonInteractive,

        [Parameter()]
        [Switch]$PassThru,

        [Parameter()]
        [String]$ExportPath = '',

        [Parameter()]
        [ValidateSet('Auto', 'Json', 'Csv')]
        [String]$ExportFormat = 'Auto',

        [Parameter()]
        [ValidateSet('None', 'DependsOn', 'Both')]
        [String]$ExportDependencyMode = 'None',

        [Parameter(DontShow = $true)]
        [ValidateSet('Auto', 'winget', 'brew', 'apt', 'apk')]
        [String]$PackageManager = 'Auto',

        [Parameter(DontShow = $true)]
        [ScriptBlock]$CommandRunner,

        [Parameter(DontShow = $true)]
        [ScriptBlock]$ActionNoticeCallback,

        [Parameter(DontShow = $true)]
        [ScriptBlock]$KeyReader,

        [Parameter(DontShow = $true)]
        [ScriptBlock]$ExportCancelRequested,

        [Parameter(DontShow = $true)]
        [Switch]$ShowExportProgress,

        [Parameter(DontShow = $true)]
        [ValidateRange(0, 500)]
        [Int32]$PickerPageSize = 0,

        [Parameter(DontShow = $true)]
        [Switch]$ReturnToPlatformPackageManagerOnBackKey,

        [Parameter(DontShow = $true)]
        [ValidateSet('Default', 'Dependency')]
        [String]$PickerMode = 'Default'
    )

    begin
    {
        $packageThemeEscape = [String][Char]27
        $packageThemeAccent = $packageThemeEscape + '[38;5;37m'
        $packageThemeMuted = $packageThemeEscape + '[38;5;244m'
        $packageThemeWarning = $packageThemeEscape + '[33m'
        $packageThemeCritical = $packageThemeEscape + '[91m'
        $packageThemeReset = $packageThemeEscape + '[0m'

        if (-not (Test-Path -LiteralPath 'Function:\ConvertToPlatformPackagePickerLayout'))
        {
            $pickerLayoutPath = Join-Path -Path $PSScriptRoot -ChildPath 'Private/ConvertToPlatformPackagePickerLayout.ps1'
            . $pickerLayoutPath
        }

        if (-not (Test-Path -LiteralPath 'Function:\GetPlatformPackagePickerEmptyState'))
        {
            $pickerEmptyStatePath = Join-Path -Path $PSScriptRoot -ChildPath 'Private/GetPlatformPackagePickerEmptyState.ps1'
            . $pickerEmptyStatePath
        }

        if (-not (Test-Path -LiteralPath 'Function:\GetPlatformPackagePickerSelectionBar'))
        {
            $pickerSelectionBarPath = Join-Path -Path $PSScriptRoot -ChildPath 'Private/GetPlatformPackagePickerSelectionBar.ps1'
            . $pickerSelectionBarPath
        }

        function Write-PackageThemeText
        {
            param(
                [Parameter(Position = 0)]
                [AllowNull()]
                [Object]$Object = '',

                [Parameter()]
                [Switch]$NoNewline,

                [Parameter()]
                [AllowNull()]
                [Object]$ForegroundColor
            )

            $text = if ($null -eq $Object) { '' } else { [String]$Object }
            $color = switch ([String]$ForegroundColor)
            {
                'White' { $packageThemeEscape + '[97m'; break }
                { $_ -in 'Green', 'DarkGreen', 'Cyan', 'DarkCyan' } { $packageThemeAccent; break }
                { $_ -in 'Gray', 'DarkGray' } { $packageThemeMuted; break }
                { $_ -in 'Yellow', 'DarkYellow' } { $packageThemeWarning; break }
                { $_ -in 'Red', 'DarkRed' } { $packageThemeCritical; break }
                default { '' }
            }

            if (-not $color)
            {
                Write-Host $text -NoNewline:$NoNewline.IsPresent
                return
            }

            Write-Host -Object @($color, $text, $packageThemeReset) -Separator '' -NoNewline:$NoNewline.IsPresent
        }

        function Get-DependencyPathIfNeeded
        {
            param(
                [Parameter(Mandatory)]
                [String]$FunctionName,

                [Parameter(Mandatory)]
                [String]$RelativePath
            )

            if (-not (Test-Path -LiteralPath "Function:\$FunctionName"))
            {
                Write-Verbose "$FunctionName is required - attempting to load it"

                $dependencyPath = Join-Path -Path $PSScriptRoot -ChildPath $RelativePath
                $dependencyPath = [System.IO.Path]::GetFullPath($dependencyPath)

                if (Test-Path -Path $dependencyPath -PathType Leaf)
                {
                    return $dependencyPath
                }

                throw "Required function '$FunctionName' could not be found. Expected location: $dependencyPath"
            }

            Write-Verbose "$FunctionName is already loaded"
            return $null
        }

        $getPlatformPackagePath = Get-DependencyPathIfNeeded -FunctionName 'Get-PlatformPackage' -RelativePath 'Get-PlatformPackage.ps1'
        if (-not [String]::IsNullOrWhiteSpace($getPlatformPackagePath))
        {
            try
            {
                . $getPlatformPackagePath
                Write-Verbose "Loaded Get-PlatformPackage from: $getPlatformPackagePath"
            }
            catch
            {
                throw "Failed to load required dependency 'Get-PlatformPackage' from '$getPlatformPackagePath': $($_.Exception.Message)"
            }
        }

        $getPlatformPackageDependencyPath = Get-DependencyPathIfNeeded -FunctionName 'Get-PlatformPackageDependency' -RelativePath 'Get-PlatformPackageDependency.ps1'
        if (-not [String]::IsNullOrWhiteSpace($getPlatformPackageDependencyPath))
        {
            try
            {
                . $getPlatformPackageDependencyPath
                Write-Verbose "Loaded Get-PlatformPackageDependency from: $getPlatformPackageDependencyPath"
            }
            catch
            {
                throw "Failed to load required dependency 'Get-PlatformPackageDependency' from '$getPlatformPackageDependencyPath': $($_.Exception.Message)"
            }
        }

        $exportInstalledPlatformPackagePath = Get-DependencyPathIfNeeded -FunctionName 'Export-InstalledPlatformPackage' -RelativePath 'Export-InstalledPlatformPackage.ps1'
        if (-not [String]::IsNullOrWhiteSpace($exportInstalledPlatformPackagePath))
        {
            try
            {
                . $exportInstalledPlatformPackagePath
                Write-Verbose "Loaded Export-InstalledPlatformPackage from: $exportInstalledPlatformPackagePath"
            }
            catch
            {
                throw "Failed to load required dependency 'Export-InstalledPlatformPackage' from '$exportInstalledPlatformPackagePath': $($_.Exception.Message)"
            }
        }

        $removePlatformPackagePath = Get-DependencyPathIfNeeded -FunctionName 'Remove-PlatformPackage' -RelativePath 'Remove-PlatformPackage.ps1'
        if (-not [String]::IsNullOrWhiteSpace($removePlatformPackagePath))
        {
            try
            {
                . $removePlatformPackagePath
                Write-Verbose "Loaded Remove-PlatformPackage from: $removePlatformPackagePath"
            }
            catch
            {
                throw "Failed to load required dependency 'Remove-PlatformPackage' from '$removePlatformPackagePath': $($_.Exception.Message)"
            }
        }

        $upgradePlatformPackagePath = Get-DependencyPathIfNeeded -FunctionName 'Upgrade-PlatformPackage' -RelativePath 'Upgrade-PlatformPackage.ps1'
        if (-not [String]::IsNullOrWhiteSpace($upgradePlatformPackagePath))
        {
            try
            {
                . $upgradePlatformPackagePath
                Write-Verbose "Loaded Upgrade-PlatformPackage from: $upgradePlatformPackagePath"
            }
            catch
            {
                throw "Failed to load required dependency 'Upgrade-PlatformPackage' from '$upgradePlatformPackagePath': $($_.Exception.Message)"
            }
        }

        function ConvertTo-PackageText
        {
            param(
                [Parameter()]
                [Object]$Value
            )

            if ($null -eq $Value)
            {
                return ''
            }

            $items = @($Value) |
                Where-Object { $null -ne $_ -and -not [String]::IsNullOrWhiteSpace("$($_)") } |
                ForEach-Object { "$($_)".Trim() }

            return ($items -join ', ')
        }

        function Get-FirstPropertyValue
        {
            param(
                [Parameter()]
                [Object]$InputObject,

                [Parameter(Mandatory)]
                [String[]]$PropertyName
            )

            if ($null -eq $InputObject)
            {
                return $null
            }

            foreach ($propertyName in $PropertyName)
            {
                $property = $InputObject.PSObject.Properties[$propertyName]
                if ($property)
                {
                    $value = $property.Value
                    if ($null -ne $value -and -not [String]::IsNullOrWhiteSpace((ConvertTo-PackageText -Value $value)))
                    {
                        return $value
                    }
                }
            }

            return $null
        }

        function Test-PackageManagerCommandAvailable
        {
            param(
                [Parameter(Mandatory)]
                [ValidateNotNullOrEmpty()]
                [String]$Name
            )

            if ($CommandRunner)
            {
                return $true
            }

            return $null -ne (Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue |
                    Select-Object -First 1)
        }

        function Test-InteractiveWingetDescriptionEnrichmentShouldBeSkipped
        {
            $requestedManager = $PackageManager.ToLowerInvariant()
            if ($requestedManager -eq 'winget')
            {
                return $true
            }

            if ($requestedManager -ne 'auto')
            {
                return $false
            }

            $isWindowsPlatform = if ($PSVersionTable.PSVersion.Major -lt 6) { $true } else { [Bool]$IsWindows }
            return $isWindowsPlatform -and (Test-PackageManagerCommandAvailable -Name 'winget')
        }

        function Invoke-PackageManagerCommand
        {
            param(
                [Parameter(Mandatory)]
                [ValidateNotNullOrEmpty()]
                [String]$Command,

                [Parameter()]
                [String[]]$Arguments = @()
            )

            if ($CommandRunner)
            {
                $runnerOutput = & $CommandRunner -Command $Command -Arguments $Arguments
                $runnerOutputItems = @($runnerOutput)

                if ($runnerOutputItems.Count -eq 1)
                {
                    $item = $runnerOutputItems[0]

                    if ($item -is [System.Collections.IDictionary] -and $item.Contains('ExitCode') -and $item.Contains('Output'))
                    {
                        return [PSCustomObject]@{
                            ExitCode = [Int32]$item['ExitCode']
                            Output = @($item['Output'])
                        }
                    }

                    if ($item -and $item.PSObject.Properties['ExitCode'] -and $item.PSObject.Properties['Output'])
                    {
                        return [PSCustomObject]@{
                            ExitCode = [Int32]$item.ExitCode
                            Output = @($item.Output)
                        }
                    }
                }

                return [PSCustomObject]@{
                    ExitCode = 0
                    Output = @($runnerOutputItems)
                }
            }

            try
            {
                $output = @(& $Command @Arguments 2>&1)

                return [PSCustomObject]@{
                    ExitCode = if ($null -ne $LASTEXITCODE) { [Int32]$LASTEXITCODE } else { 0 }
                    Output = @($output)
                }
            }
            catch
            {
                return [PSCustomObject]@{
                    ExitCode = 1
                    Output = @($_.Exception.Message)
                }
            }
        }

        function Get-WingetPackageDescription
        {
            param(
                [Parameter(Mandatory)]
                [PSCustomObject]$Manager,

                [Parameter(Mandatory)]
                [PSCustomObject]$Package
            )

            $arguments = @('show')
            if (-not [String]::IsNullOrWhiteSpace($Package.Id))
            {
                $arguments += @('--id', $Package.Id, '--exact')
            }
            elseif (-not [String]::IsNullOrWhiteSpace($Package.Name))
            {
                $arguments += $Package.Name
            }
            else
            {
                return ''
            }

            $jsonResult = Invoke-PackageManagerCommand -Command $Manager.Command -Arguments ($arguments + @('--accept-source-agreements', '--output', 'json'))
            if ($jsonResult.ExitCode -eq 0)
            {
                $lines = @($jsonResult.Output | ForEach-Object { "$($_)" })
                $startIndex = -1
                for ($i = 0; $i -lt $lines.Count; $i++)
                {
                    $trimmedLine = $lines[$i].Trim()
                    if ($trimmedLine.StartsWith('{') -or $trimmedLine.StartsWith('['))
                    {
                        $startIndex = $i
                        break
                    }
                }

                if ($startIndex -ge 0)
                {
                    $jsonText = ($lines[$startIndex..($lines.Count - 1)] -join "`n").Trim()
                    if (-not [String]::IsNullOrWhiteSpace($jsonText))
                    {
                        try
                        {
                            $json = $jsonText | ConvertFrom-Json
                            $candidatePackages = @()

                            if ($json -is [Array])
                            {
                                $candidatePackages += @($json)
                            }
                            elseif ($json.PSObject.Properties['Data'])
                            {
                                $candidatePackages += @($json.Data)
                            }
                            elseif ($json.PSObject.Properties['Packages'])
                            {
                                $candidatePackages += @($json.Packages)
                            }
                            elseif ($json.PSObject.Properties['DefaultLocale'] -or $json.PSObject.Properties['Description'])
                            {
                                $candidatePackages += @($json)
                            }

                            foreach ($candidatePackage in $candidatePackages)
                            {
                                $description = ConvertTo-PackageText -Value (Get-FirstPropertyValue -InputObject $candidatePackage -PropertyName @('Description', 'ShortDescription', 'Summary', 'PackageDescription'))
                                if (-not [String]::IsNullOrWhiteSpace($description))
                                {
                                    return $description
                                }

                                $defaultLocale = Get-FirstPropertyValue -InputObject $candidatePackage -PropertyName @('DefaultLocale', 'Locale')
                                if ($null -ne $defaultLocale)
                                {
                                    $description = ConvertTo-PackageText -Value (Get-FirstPropertyValue -InputObject $defaultLocale -PropertyName @('Description', 'ShortDescription', 'Summary'))
                                    if (-not [String]::IsNullOrWhiteSpace($description))
                                    {
                                        return $description
                                    }
                                }
                            }
                        }
                        catch
                        {
                            Write-Verbose "Unable to parse winget show JSON output: $($_.Exception.Message)"
                        }
                    }
                }
            }

            $arguments += '--accept-source-agreements'
            $result = Invoke-PackageManagerCommand -Command $Manager.Command -Arguments $arguments
            if ($result.ExitCode -ne 0)
            {
                return ''
            }

            $descriptionLines = New-Object 'System.Collections.Generic.List[String]'
            $inDescription = $false

            foreach ($line in @($result.Output | ForEach-Object { "$($_)" }))
            {
                if (-not $inDescription)
                {
                    if ($line -match '^\s*Description\s*:\s*(?<Value>.*)$')
                    {
                        $inDescription = $true
                        $initialDescription = $Matches.Value.Trim()
                        if (-not [String]::IsNullOrWhiteSpace($initialDescription))
                        {
                            $descriptionLines.Add($initialDescription)
                        }
                    }

                    continue
                }

                if ($line -match '^[A-Za-z][A-Za-z\s]+\s*:')
                {
                    break
                }

                $trimmedLine = $line.Trim()
                if ([String]::IsNullOrWhiteSpace($trimmedLine) -or $trimmedLine -match '^-{3,}$')
                {
                    continue
                }

                $descriptionLines.Add($trimmedLine)
            }

            return (($descriptionLines | Where-Object { -not [String]::IsNullOrWhiteSpace($_) }) -join ' ').Trim()
        }

        function Select-InstalledPackageRecords
        {
            param(
                [Parameter()]
                [PSCustomObject[]]$InstalledPackages = @(),

                [Parameter()]
                [ScriptBlock]$KeyReader,

                [Parameter()]
                [Int32]$PageSize = 0,

                [Parameter()]
                [Switch]$EnableSelection,

                [Parameter()]
                [String]$SourceFilter = '',

                [Parameter()]
                [ScriptBlock]$CommandRunner,

                [Parameter()]
                [Hashtable]$PackageQueryParameters,

                [Parameter()]
                [Switch]$ExplicitOnly,

                [Parameter()]
                [ScriptBlock]$ActionNoticeCallback,

                [Parameter()]
                [Switch]$ReturnToPlatformPackageManagerOnBackKey,

                [Parameter()]
                [ValidateSet('Default', 'Dependency')]
                [String]$PickerMode = 'Default'
            )

            function Get-PackageActionFirstFailureMessage
            {
                param(
                    [Parameter()]
                    [Object]$ActionResult
                )

                if ($null -eq $ActionResult)
                {
                    return ''
                }

                $resultProperty = $ActionResult.PSObject.Properties['Results']
                if ($resultProperty)
                {
                    foreach ($result in @($resultProperty.Value))
                    {
                        if ($null -eq $result)
                        {
                            continue
                        }

                        $status = ConvertTo-PackageText -Value (Get-FirstPropertyValue -InputObject $result -PropertyName @('Status'))
                        if ($status -ne 'Failed')
                        {
                            continue
                        }

                        $message = ConvertTo-PackageText -Value (Get-FirstPropertyValue -InputObject $result -PropertyName @('Message', 'ErrorMessage', 'Error'))
                        if (-not [String]::IsNullOrWhiteSpace($message))
                        {
                            return $message
                        }

                        $informationalOutput = Get-FirstPropertyValue -InputObject $result -PropertyName @('InformationalOutput')
                        $informationalMessage = ConvertTo-PackageText -Value $informationalOutput
                        if (-not [String]::IsNullOrWhiteSpace($informationalMessage))
                        {
                            return $informationalMessage
                        }
                    }
                }

                $informationalResultsProperty = $ActionResult.PSObject.Properties['InformationalResults']
                if ($informationalResultsProperty)
                {
                    foreach ($informationalResult in @($informationalResultsProperty.Value))
                    {
                        if ($null -eq $informationalResult)
                        {
                            continue
                        }

                        $status = ConvertTo-PackageText -Value (Get-FirstPropertyValue -InputObject $informationalResult -PropertyName @('Status'))
                        if ($status -ne 'Failed')
                        {
                            continue
                        }

                        $lines = Get-FirstPropertyValue -InputObject $informationalResult -PropertyName @('Lines')
                        $message = ConvertTo-PackageText -Value $lines
                        if (-not [String]::IsNullOrWhiteSpace($message))
                        {
                            return $message
                        }
                    }
                }

                return ConvertTo-PackageText -Value (Get-FirstPropertyValue -InputObject $ActionResult -PropertyName @('Message', 'ErrorMessage', 'Error'))
            }

            function Get-PackageActionNotice
            {
                param(
                    [Parameter(Mandatory)]
                    [ValidateSet('Remove', 'Upgrade')]
                    [String]$Action,

                    [Parameter(Mandatory)]
                    [PSCustomObject]$Package,

                    [Parameter()]
                    [PSCustomObject]$ActionResult
                )

                $packageLabel = if (-not [String]::IsNullOrWhiteSpace($Package.Name)) { $Package.Name } else { $Package.Id }
                $verb = if ($Action -eq 'Remove') { 'Removal' } else { 'Upgrade' }
                if ($null -eq $ActionResult)
                {
                    return "$verb of ${packageLabel}: no result was returned, so command execution could not be confirmed."
                }

                $resultRecords = @($ActionResult.Results | Where-Object { $null -ne $_ })
                $firstResult = $resultRecords | Select-Object -First 1
                $status = if ($null -ne $firstResult -and $firstResult.PSObject.Properties['Status']) { [String]$firstResult.Status } else { '' }
                $completedCount = if ($Action -eq 'Remove') { [Int32]$ActionResult.Removed } else { [Int32]$ActionResult.Upgraded }
                $failedCount = [Int32]$ActionResult.Failed
                $skippedCount = [Int32]$ActionResult.Skipped
                $countLabel = if ($Action -eq 'Remove') { 'Removed' } else { 'Upgraded' }

                if ($status -eq 'Skipped')
                {
                    $reason = if ($firstResult.PSObject.Properties['Message']) { [String]$firstResult.Message } else { '' }
                    if ($reason -eq 'Skipped by ShouldProcess')
                    {
                        return "$verb of $packageLabel was not performed; no package-manager command was run (ShouldProcess skipped it)."
                    }

                    if (-not [String]::IsNullOrWhiteSpace($reason))
                    {
                        return "$verb of $packageLabel was not performed: $reason"
                    }

                    return "$verb of $packageLabel was not performed; the package action was skipped."
                }

                if ($status -eq 'Failed' -or $failedCount -gt 0)
                {
                    $failureMessage = Get-PackageActionFirstFailureMessage -ActionResult $ActionResult
                    $failureText = if ([String]::IsNullOrWhiteSpace($failureMessage)) { "Failed: $failedCount." } else { "Failed: $failedCount. $failureMessage" }
                    return "$verb of $packageLabel did not complete. $failureText"
                }

                if (($Action -eq 'Remove' -and $status -eq 'Removed') -or ($Action -eq 'Upgrade' -and $status -eq 'Upgraded'))
                {
                    return "$verb of $packageLabel completed. ${countLabel}: $completedCount; Failed: $failedCount; Skipped: $skippedCount."
                }

                if ($completedCount -eq 0 -and $failedCount -eq 0 -and $skippedCount -eq 0)
                {
                    return "$verb of $packageLabel was not performed; no package action was reported."
                }

                return "$verb of $packageLabel finished. ${countLabel}: $completedCount; Failed: $failedCount; Skipped: $skippedCount."
            }

            if ($InstalledPackages.Count -eq 0)
            {
                return @()
            }

            $isDependencySelection = $PickerMode -eq 'Dependency'
            $allPackages = $InstalledPackages
            $packageManagerDisplayName = $allPackages[0].PackageManagerDisplayName
            $isExplicitOnly = $ExplicitOnly.IsPresent
            $uniqueSources = @($allPackages | ForEach-Object { $_.Source } | Where-Object { -not [String]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
            $hasEmptySource = @($allPackages | Where-Object { [String]::IsNullOrWhiteSpace($_.Source) }).Count -gt 0
            $availableSources = @('All') + $uniqueSources
            $hasSourceFilter = $uniqueSources.Count -gt 1 -or ($uniqueSources.Count -eq 1 -and $hasEmptySource)
            $sourceFilterIndex = 0
            if ($hasSourceFilter -and -not [String]::IsNullOrWhiteSpace($SourceFilter))
            {
                for ($si = 1; $si -lt $availableSources.Count; $si++)
                {
                    if ($availableSources[$si] -ieq $SourceFilter)
                    {
                        $sourceFilterIndex = $si
                        break
                    }
                }
            }
            elseif ($hasSourceFilter)
            {
                $isWingetContext = @($allPackages | Where-Object { "$($_.PackageManager)" -ieq 'winget' }).Count -gt 0
                if ($isWingetContext)
                {
                    for ($si = 1; $si -lt $availableSources.Count; $si++)
                    {
                        if ($availableSources[$si] -ieq 'winget')
                        {
                            $sourceFilterIndex = $si
                            break
                        }
                    }
                }
            }

            function Get-FilteredVisiblePackages
            {
                param(
                    [Parameter(Mandatory)]
                    [Int32]$SourceIndex,

                    [Parameter()]
                    [String]$NameFilter = ''
                )

                $sourcePackages = @(
                    if ($availableSources[$SourceIndex] -eq 'All')
                    {
                        $allPackages
                    }
                    else
                    {
                        $allPackages | Where-Object { $_.Source -eq $availableSources[$SourceIndex] }
                    }
                )

                if ([String]::IsNullOrWhiteSpace($NameFilter))
                {
                    return @($sourcePackages)
                }

                $namePattern = "*$NameFilter*"
                return @($sourcePackages | Where-Object { $_.Name -like $namePattern -or $_.Id -like $namePattern })
            }

            function Get-PackageInventoryScope
            {
                param(
                    [Parameter(Mandatory)]
                    [Switch]$RequestedOnly
                )

                $queryParameters = $PackageQueryParameters.Clone()
                $null = $queryParameters.Remove('ExplicitOnly')
                if ($RequestedOnly)
                {
                    $queryParameters.ExplicitOnly = $true
                }
                $packages = @(Get-PlatformPackage @queryParameters)
                $sources = @($packages | ForEach-Object { $_.Source } | Where-Object { -not [String]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
                $hasEmptyPackageSource = @($packages | Where-Object { [String]::IsNullOrWhiteSpace($_.Source) }).Count -gt 0

                [PSCustomObject]@{
                    Packages = $packages
                    IsExplicitOnly = $RequestedOnly.IsPresent
                    UniqueSources = $sources
                    HasEmptySource = $hasEmptyPackageSource
                    AvailableSources = @('All') + $sources
                    HasSourceFilter = $sources.Count -gt 1 -or ($sources.Count -eq 1 -and $hasEmptyPackageSource)
                }
            }

            function Read-PackageNameFilter
            {
                param(
                    [Parameter()]
                    [String]$CurrentFilter = ''
                )

                $restoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                $pickerRenderState.UseInPlaceRedraw = $false
                $pickerRenderState.RenderedLineCount = 0

                $workingFilter = "$CurrentFilter"
                try
                {
                    while ($true)
                    {
                        Clear-Host
                        Write-PackageThemeText 'Filter installed packages' -ForegroundColor Cyan
                        Write-PackageThemeText 'Type package name text to match Name or Id.' -ForegroundColor DarkGray
                        Write-PackageThemeText ''
                        Write-PackageThemeText "Current filter: $workingFilter" -ForegroundColor White
                        Write-PackageThemeText ''
                        Write-PackageThemeText 'Enter: apply filter  Backspace: delete  Ctrl+U: clear  Esc/Ctrl+C: cancel' -ForegroundColor DarkGray

                        $filterKey = & $KeyReader
                        $isFilterControlC = $filterKey.Key -eq [ConsoleKey]::C -and (($filterKey.Modifiers -band [ConsoleModifiers]::Control) -eq [ConsoleModifiers]::Control)
                        $isFilterControlC = $isFilterControlC -or ([Int32][Char]$filterKey.KeyChar -eq 3)
                        if ($filterKey.Key -eq [ConsoleKey]::Escape -or $isFilterControlC)
                        {
                            return [PSCustomObject]@{
                                Applied = $false
                                Value = $CurrentFilter
                            }
                        }

                        if ($filterKey.Key -eq [ConsoleKey]::Enter)
                        {
                            return [PSCustomObject]@{
                                Applied = $true
                                Value = $workingFilter.Trim()
                            }
                        }

                        if ($filterKey.Key -eq [ConsoleKey]::Backspace)
                        {
                            if ($workingFilter.Length -gt 0)
                            {
                                $workingFilter = $workingFilter.Substring(0, $workingFilter.Length - 1)
                            }

                            continue
                        }

                        $isCtrlU = $filterKey.Key -eq [ConsoleKey]::U -and (($filterKey.Modifiers -band [ConsoleModifiers]::Control) -eq [ConsoleModifiers]::Control)
                        if ($isCtrlU)
                        {
                            $workingFilter = ''
                            continue
                        }

                        if (-not [Char]::IsControl($filterKey.KeyChar))
                        {
                            $workingFilter += $filterKey.KeyChar
                        }
                    }
                }
                finally
                {
                    Clear-Host
                    $pickerRenderState.UseInPlaceRedraw = $restoreInPlaceRedraw
                    $pickerRenderState.RenderedLineCount = 0
                }
            }

            $nameFilterText = ''
            $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)

            $usingConsoleKeyReader = $false
            if ($null -eq $KeyReader)
            {
                try
                {
                    if ([Console]::IsInputRedirected)
                    {
                        throw 'Console input is redirected.'
                    }
                }
                catch
                {
                    throw 'Interactive package browsing requires an attached console. Use Get-PlatformPackage or Show-InstalledPlatformPackage -NonInteractive in non-interactive sessions.'
                }

                $KeyReader = { [Console]::ReadKey($true) }
                $usingConsoleKeyReader = $true
            }

            function Format-PickerCell
            {
                param(
                    [Parameter()]
                    [String]$Text,

                    [Parameter(Mandatory)]
                    [Int32]$Width
                )

                $value = if ($null -eq $Text) { '' } else { $Text }
                if ($value.Length -gt $Width)
                {
                    return $value.Substring(0, [Math]::Max(1, $Width - 1)) + '~'
                }

                return $value.PadRight($Width)
            }

            function Test-PackagePickerCancelKey
            {
                param(
                    [Parameter(Mandatory)]
                    [ConsoleKeyInfo]$KeyInfo
                )

                $isControlC = $KeyInfo.Key -eq [ConsoleKey]::C -and (($KeyInfo.Modifiers -band [ConsoleModifiers]::Control) -eq [ConsoleModifiers]::Control)
                $isControlC = $isControlC -or ([Int32][Char]$KeyInfo.KeyChar -eq 3)

                return $KeyInfo.Key -in @([ConsoleKey]::Escape, [ConsoleKey]::Q) -or $isControlC
            }

            function Test-PackagePickerManagerBackKey
            {
                param(
                    [Parameter(Mandatory)]
                    [ConsoleKeyInfo]$KeyInfo
                )

                return $ReturnToPlatformPackageManagerOnBackKey -and $KeyInfo.Key -in @([ConsoleKey]::Backspace, [ConsoleKey]::Delete)
            }

            function Test-PackagePickerHelpKey
            {
                param(
                    [Parameter(Mandatory)]
                    [ConsoleKeyInfo]$KeyInfo
                )

                return $KeyInfo.KeyChar -eq '?'
            }

            function Get-PackagePickerPageSize
            {
                param(
                    [Parameter(Mandatory)]
                    [Int32]$RequestedPageSize,

                    [Parameter(Mandatory)]
                    [Int32]$ItemCount,

                    [Parameter()]
                    [Int32]$CurrentPageSize = 0,

                    [Parameter()]
                    [Int32]$RenderedLineCount = 0
                )

                if ($RequestedPageSize -gt 0)
                {
                    return [Math]::Min($RequestedPageSize, [Math]::Max(1, $ItemCount))
                }

                $fallbackPageSize = [Math]::Min(15, [Math]::Max(1, $ItemCount))

                try
                {
                    $windowHeight = 0

                    if ($Host -and $Host.UI -and $Host.UI.RawUI)
                    {
                        $windowHeight = [Int32]$Host.UI.RawUI.WindowSize.Height
                    }

                    if ($windowHeight -le 0 -and -not [Console]::IsOutputRedirected)
                    {
                        $windowHeight = [Console]::WindowHeight
                    }

                    if ($windowHeight -gt 0)
                    {
                        if ($CurrentPageSize -gt 0 -and $RenderedLineCount -gt 0)
                        {
                            # In-place redraw has no trailing newline; the Write-Host fallback needs one spare row.
                            $trailingRowCount = if ($pickerRenderState.UseInPlaceRedraw) { 0 } else { 1 }
                            $targetLineCount = $windowHeight - $trailingRowCount
                            $adjustedPageSize = $CurrentPageSize + $targetLineCount - $RenderedLineCount
                            return [Math]::Min([Math]::Max(1, $adjustedPageSize), [Math]::Max(1, $ItemCount))
                        }

                        # Reserve the fixed picker chrome, including the rounded top and bottom borders.
                        $reservedRows = 19
                        return [Math]::Min([Math]::Max(1, $windowHeight - $reservedRows), [Math]::Max(1, $ItemCount))
                    }
                }
                catch
                {
                    Write-Verbose "Unable to determine console height for package browser: $($_.Exception.Message)"
                }

                return $fallbackPageSize
            }

            function Get-PickerConsoleBufferWidth
            {
                $bufferWidth = 0

                try
                {
                    if (-not [Console]::IsOutputRedirected)
                    {
                        $bufferWidth = [Int32][Console]::BufferWidth
                    }
                }
                catch
                {
                    $bufferWidth = 0
                }

                if ($bufferWidth -le 0)
                {
                    try
                    {
                        if ($Host -and $Host.UI -and $Host.UI.RawUI)
                        {
                            $bufferWidth = [Int32]$Host.UI.RawUI.BufferSize.Width
                        }
                    }
                    catch
                    {
                        $bufferWidth = 0
                    }
                }

                return [Math]::Max(0, $bufferWidth)
            }

            function Get-PickerConsoleWindowHeight
            {
                $windowHeight = 0

                try
                {
                    if ($Host -and $Host.UI -and $Host.UI.RawUI)
                    {
                        $windowHeight = [Int32]$Host.UI.RawUI.WindowSize.Height
                    }

                    if ($windowHeight -le 0 -and -not [Console]::IsOutputRedirected)
                    {
                        $windowHeight = [Int32][Console]::WindowHeight
                    }
                }
                catch
                {
                    $windowHeight = 0
                }

                return [Math]::Max(0, $windowHeight)
            }

            function Get-PackagePickerKey
            {
                param(
                    [Parameter(Mandatory)]
                    [PSCustomObject]$Package
                )

                return "$($Package.PackageManager)::$($Package.Source)::$($Package.Id)::$($Package.Name)::$($Package.Type)"
            }

            function Get-PackageTypeDisplay
            {
                param(
                    [Parameter()]
                    [String]$Type
                )

                if ([String]::IsNullOrWhiteSpace($Type))
                {
                    return ''
                }

                switch -Regex ($Type)
                {
                    '^Package$' { return 'Pkg' }
                    '^Formula$' { return 'Form' }
                    default { return $Type }
                }
            }

            function Get-PackagePickerTextMaximum
            {
                param(
                    [Parameter()]
                    [Object[]]$Values = @(),

                    [Parameter(Mandatory)]
                    [Int32]$Minimum,

                    [Parameter(Mandatory)]
                    [Int32]$Maximum
                )

                $measuredMaximum = @(
                    $Values |
                        Where-Object { $null -ne $_ } |
                        ForEach-Object { "$_".Length } |
                        Measure-Object -Maximum
                )[0].Maximum

                if ($null -eq $measuredMaximum)
                {
                    $measuredMaximum = 0
                }

                return [Math]::Min($Maximum, [Math]::Max($Minimum, [Int32]$measuredMaximum))
            }

            function Get-PackagePickerFrameWidth
            {
                $bufferWidth = Get-PickerConsoleBufferWidth
                if ($bufferWidth -le 0)
                {
                    return 119
                }

                return [Math]::Max(60, ($bufferWidth - 1))
            }

            function Get-PackagePickerTableLineWidth
            {
                param(
                    [Parameter(Mandatory)]
                    [PSCustomObject]$ColumnWidths,

                    [Parameter()]
                    [Switch]$IncludesSelection
                )

                $prefixWidth = if ($IncludesSelection) { 6 } else { 2 }
                return $prefixWidth + [Int32]$ColumnWidths.Name + 1 + [Int32]$ColumnWidths.Id + 1 + [Int32]$ColumnWidths.Version + 1 + [Int32]$ColumnWidths.Type + 1 + [Int32]$ColumnWidths.Source
            }

            function Compress-PackagePickerTableWidths
            {
                param(
                    [Parameter(Mandatory)]
                    [PSCustomObject]$ColumnWidths,

                    [Parameter(Mandatory)]
                    [Int32]$MaximumWidth,

                    [Parameter()]
                    [Switch]$IncludesSelection
                )

                $minimumWidths = @{
                    Name = 8
                    Id = 10
                    Version = 7
                    Type = 3
                    Source = 5
                }
                $shrinkOrder = @('Id', 'Name', 'Version', 'Source', 'Type')

                while ((Get-PackagePickerTableLineWidth -ColumnWidths $ColumnWidths -IncludesSelection:$IncludesSelection.IsPresent) -gt $MaximumWidth)
                {
                    $shrunk = $false
                    foreach ($columnName in $shrinkOrder)
                    {
                        if ([Int32]$ColumnWidths.$columnName -gt [Int32]$minimumWidths[$columnName])
                        {
                            $ColumnWidths.$columnName = [Int32]$ColumnWidths.$columnName - 1
                            $shrunk = $true
                            if ((Get-PackagePickerTableLineWidth -ColumnWidths $ColumnWidths -IncludesSelection:$IncludesSelection.IsPresent) -le $MaximumWidth)
                            {
                                break
                            }
                        }
                    }

                    if (-not $shrunk)
                    {
                        break
                    }
                }

                return $ColumnWidths
            }

            $pickerFrameWidth = Get-PackagePickerFrameWidth
            $columnWidths = [PSCustomObject]@{
                Name = Get-PackagePickerTextMaximum -Values @($InstalledPackages | ForEach-Object { $_.Name }) -Minimum 12 -Maximum 30
                Id = Get-PackagePickerTextMaximum -Values @($InstalledPackages | ForEach-Object { $_.Id }) -Minimum 14 -Maximum 32
                Version = Get-PackagePickerTextMaximum -Values @($InstalledPackages | ForEach-Object { $_.InstalledVersion }) -Minimum 8 -Maximum 16
                Type = Get-PackagePickerTextMaximum -Values @($InstalledPackages | ForEach-Object { Get-PackageTypeDisplay -Type $_.Type }) -Minimum 3 -Maximum 7
                Source = Get-PackagePickerTextMaximum -Values @($InstalledPackages | ForEach-Object { $_.Source }) -Minimum 5 -Maximum 32
            }
            $columnWidths = Compress-PackagePickerTableWidths -ColumnWidths $columnWidths -MaximumWidth ($pickerFrameWidth - 4) -IncludesSelection:$EnableSelection.IsPresent
            $nameWidth = [Int32]$columnWidths.Name
            $idWidth = [Int32]$columnWidths.Id
            $versionWidth = [Int32]$columnWidths.Version
            $typeWidth = [Int32]$columnWidths.Type
            $sourceWidth = [Int32]$columnWidths.Source
            $requestedPageSize = $PageSize
            $pageSize = Get-PackagePickerPageSize -RequestedPageSize $requestedPageSize -ItemCount $InstalledPackages.Count

            $selectedKeys = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
            $wingetDescriptionAttempted = @{}
            $pendingWingetDescriptionLookupKey = ''
            $cursor = 0
            $topIndex = 0
            $restoreTreatControlCAsInput = $false
            $previousTreatControlCAsInput = $false
            $pickerRenderState = @{
                UseInPlaceRedraw = $false
                ConsoleBufferWidth = 0
                ConsoleWindowHeight = 0
                RenderedLineCount = 0
            }

            function Format-PickerFrameLine
            {
                param(
                    [Parameter()]
                    [String]$Text = '',

                    [Parameter()]
                    [Nullable[ConsoleColor]]$ForegroundColor
                )

                [PSCustomObject]@{
                    Text = $Text
                    ForegroundColor = $ForegroundColor
                }
            }

            function Get-PackageActionNoticeFrameLines
            {
                param(
                    [Parameter(Mandatory)]
                    [String]$Text,

                    [Parameter(Mandatory)]
                    [ConsoleColor]$TextColor
                )

                $availableFrameWidth = $pickerFrameWidth
                if ($pickerRenderState.UseInPlaceRedraw -and $pickerRenderState.ConsoleBufferWidth -gt 0)
                {
                    $availableFrameWidth = [Math]::Max(40, $pickerRenderState.ConsoleBufferWidth - 1)
                }

                $frameWidth = [Math]::Max(40, $availableFrameWidth - 4)
                $contentWidth = $frameWidth - 4
                $horizontal = [String][Char]0x2500
                $topLeft = [String][Char]0x256D
                $topRight = [String][Char]0x256E
                $bottomLeft = [String][Char]0x2570
                $bottomRight = [String][Char]0x256F
                $vertical = [String][Char]0x2502
                $titleToken = ' NOTICE '
                $titleRuleWidth = [Math]::Max(0, $frameWidth - $titleToken.Length - 3)
                $lines = [System.Collections.Generic.List[Object]]::new()
                $noticeTextLines = [System.Collections.Generic.List[String]]::new()
                $lines.Add((Format-PickerFrameLine -Text ($topLeft + $horizontal + $titleToken + ($horizontal * $titleRuleWidth) + $topRight) -ForegroundColor Cyan))

                $remainingText = [System.Text.RegularExpressions.Regex]::Replace($Text, '\s+', ' ').Trim()
                while ($remainingText.Length -gt $contentWidth)
                {
                    $breakAt = $remainingText.LastIndexOf(' ', $contentWidth)
                    if ($breakAt -le 0)
                    {
                        $breakAt = $contentWidth
                    }

                    $lineText = $remainingText.Substring(0, $breakAt).TrimEnd()
                    $noticeTextLines.Add($lineText)
                    $remainingText = $remainingText.Substring($breakAt).TrimStart()
                }

                $noticeTextLines.Add($remainingText)
                foreach ($lineText in $noticeTextLines)
                {
                    $segments = @(
                        [PSCustomObject]@{ Text = $vertical; ForegroundColor = [ConsoleColor]::Cyan }
                        [PSCustomObject]@{ Text = (' ' + $lineText.PadRight($contentWidth) + ' '); ForegroundColor = $TextColor }
                        [PSCustomObject]@{ Text = $vertical; ForegroundColor = [ConsoleColor]::Cyan }
                    )
                    $lines.Add([PSCustomObject]@{
                            Text = ($segments.Text -join '')
                            ForegroundColor = $null
                            Segments = $segments
                        })
                }

                $lines.Add((Format-PickerFrameLine -Text ($bottomLeft + ($horizontal * ($frameWidth - 2)) + $bottomRight) -ForegroundColor Cyan))
                return $lines.ToArray()
            }

            function Get-PickerFrameLineText
            {
                param(
                    [Parameter()]
                    [Object]$Line
                )

                if ($null -eq $Line)
                {
                    return ''
                }

                $textProperty = @($Line.PSObject.Properties.Match('Text'))[0]
                if ($null -ne $textProperty)
                {
                    return "$($textProperty.Value)"
                }

                return "$Line"
            }

            function Get-PickerFrameLineColor
            {
                param(
                    [Parameter()]
                    [Object]$Line
                )

                if ($null -eq $Line)
                {
                    return $null
                }

                $colorProperty = @($Line.PSObject.Properties.Match('ForegroundColor'))[0]
                if ($null -eq $colorProperty -or $null -eq $colorProperty.Value)
                {
                    return $null
                }

                return [ConsoleColor]$colorProperty.Value
            }

            function Format-PickerColumnText
            {
                param(
                    [Parameter()]
                    [String]$Text,

                    [Parameter(Mandatory)]
                    [Int32]$Width
                )

                $value = if ($null -eq $Text) { '' } else { $Text }
                if ($value.Length -gt $Width)
                {
                    if ($Width -le 1)
                    {
                        return $value.Substring(0, 1)
                    }

                    return $value.Substring(0, [Math]::Max(1, $Width - 1)) + '~'
                }

                return $value.PadRight($Width)
            }

            function Get-SideBySideFrameLines
            {
                param(
                    [Parameter(Mandatory)]
                    [Object[]]$LeftLines,

                    [Parameter(Mandatory)]
                    [Object[]]$RightLines
                )

                $consoleWidth = if ($pickerRenderState.ConsoleBufferWidth -gt 0) { $pickerRenderState.ConsoleBufferWidth } else { 120 }
                $gapWidth = 4
                $usableWidth = [Math]::Max(40, $consoleWidth - $gapWidth)
                $leftWidth = [Math]::Max(38, [Int32][Math]::Floor($usableWidth * 0.62))
                if ($leftWidth -gt ($usableWidth - 20))
                {
                    $leftWidth = [Math]::Max(20, $usableWidth - 20)
                }

                $rightWidth = [Math]::Max(20, $usableWidth - $leftWidth)
                if (($leftWidth + $rightWidth) -gt $usableWidth)
                {
                    $leftWidth = [Math]::Max(20, $usableWidth - $rightWidth)
                }

                $lineCount = [Math]::Max($LeftLines.Count, $RightLines.Count)
                $combinedLines = @()

                for ($lineIndex = 0; $lineIndex -lt $lineCount; $lineIndex++)
                {
                    $leftLine = if ($lineIndex -lt $LeftLines.Count) { $LeftLines[$lineIndex] } else { $null }
                    $rightLine = if ($lineIndex -lt $RightLines.Count) { $RightLines[$lineIndex] } else { $null }

                    $leftText = Format-PickerColumnText -Text (Get-PickerFrameLineText -Line $leftLine) -Width $leftWidth
                    $rightText = Format-PickerColumnText -Text (Get-PickerFrameLineText -Line $rightLine) -Width $rightWidth
                    $combinedText = $leftText + (' ' * $gapWidth) + $rightText

                    $combinedColor = Get-PickerFrameLineColor -Line $leftLine
                    if ($null -eq $combinedColor)
                    {
                        $combinedColor = Get-PickerFrameLineColor -Line $rightLine
                    }

                    $combinedLines += Format-PickerFrameLine -Text $combinedText -ForegroundColor $combinedColor
                }

                return $combinedLines
            }

            function Write-PickerFrame
            {
                param(
                    [Parameter()]
                    [Object[]]$HeaderLines = @(),

                    [Parameter()]
                    [Object[]]$BodyLines = @(),

                    [Parameter()]
                    [Object[]]$FooterLines = @(),

                    [Parameter()]
                    [Switch]$MeasureOnly
                )

                $boxVertical = [String][Char]0x2502

                $currentBufferWidth = Get-PickerConsoleBufferWidth
                if ($currentBufferWidth -gt 0)
                {
                    $pickerRenderState.ConsoleBufferWidth = $currentBufferWidth
                }

                $frameWidth = $pickerFrameWidth
                if ($pickerRenderState.UseInPlaceRedraw -and $pickerRenderState.ConsoleBufferWidth -gt 0)
                {
                    $frameWidth = [Math]::Max(40, ([Int32]$pickerRenderState.ConsoleBufferWidth - 1))
                }

                $contentWidth = [Math]::Max(1, $frameWidth - 4)
                $minimumLineCount = if ($MeasureOnly) { 0 } else { $pickerRenderState.RenderedLineCount }
                $outputLines = @(ConvertToPlatformPackagePickerLayout -HeaderLines $HeaderLines -BodyLines $BodyLines -FooterLines $FooterLines -FrameWidth $frameWidth -MinimumLineCount $minimumLineCount -AllowWidthExpansion:(-not $pickerRenderState.UseInPlaceRedraw))
                $frameWidth = $outputLines[0].Text.Length
                $contentWidth = $frameWidth - 4

                if ($MeasureOnly)
                {
                    return $outputLines.Count
                }

                if (-not $pickerRenderState.UseInPlaceRedraw)
                {
                    Clear-Host
                    foreach ($line in $outputLines)
                    {
                        if ($line.Kind -eq 'Border')
                        {
                            Write-PackageThemeText $line.Text -ForegroundColor Cyan
                        }
                        elseif ($line.Kind -eq 'Panel')
                        {
                            Write-PackageThemeText "$boxVertical " -NoNewline -ForegroundColor Cyan
                            Write-PackageThemeText $line.Text -NoNewline -ForegroundColor $line.ForegroundColor
                            Write-PackageThemeText (' ' * ([Math]::Max(0, $contentWidth - $line.Text.Length))) -NoNewline
                            Write-PackageThemeText " $boxVertical" -ForegroundColor Cyan
                        }
                        elseif (@($line.Segments).Count -gt 0)
                        {
                            for ($segmentIndex = 0; $segmentIndex -lt $line.Segments.Count; $segmentIndex++)
                            {
                                if ($segmentIndex -lt ($line.Segments.Count - 1))
                                {
                                    Write-PackageThemeText $line.Segments[$segmentIndex].Text -NoNewline -ForegroundColor $line.Segments[$segmentIndex].ForegroundColor
                                }
                                else
                                {
                                    Write-PackageThemeText $line.Segments[$segmentIndex].Text -ForegroundColor $line.Segments[$segmentIndex].ForegroundColor
                                }
                            }
                        }
                        else
                        {
                            Write-PackageThemeText $line.Text -ForegroundColor $line.ForegroundColor
                        }
                    }

                    return
                }

                try
                {
                    [Console]::SetCursorPosition(0, 0)
                    for ($lineIndex = 0; $lineIndex -lt $outputLines.Count; $lineIndex++)
                    {
                        if ($lineIndex -gt 0)
                        {
                            [Console]::Write("`r`n")
                        }

                        $line = $outputLines[$lineIndex]
                        $lineColor = switch ([String]$line.ForegroundColor)
                        {
                            { $_ -in 'Green', 'DarkGreen', 'Cyan', 'DarkCyan' } { $packageThemeAccent; break }
                            { $_ -in 'Gray', 'DarkGray' } { $packageThemeMuted; break }
                            { $_ -in 'Yellow', 'DarkYellow' } { $packageThemeWarning; break }
                            { $_ -in 'Red', 'DarkRed' } { $packageThemeCritical; break }
                            default { '' }
                        }
                        if (@($line.Segments).Count -gt 0)
                        {
                            $styledSegments = foreach ($segment in $line.Segments)
                            {
                                $segmentColor = switch ([String]$segment.ForegroundColor)
                                {
                                    'White' { $packageThemeEscape + '[97m'; break }
                                    { $_ -in 'Green', 'DarkGreen', 'Cyan', 'DarkCyan' } { $packageThemeAccent; break }
                                    { $_ -in 'Gray', 'DarkGray' } { $packageThemeMuted; break }
                                    { $_ -in 'Yellow', 'DarkYellow' } { $packageThemeWarning; break }
                                    { $_ -in 'Red', 'DarkRed' } { $packageThemeCritical; break }
                                    default { '' }
                                }
                                if ($segmentColor)
                                {
                                    "$segmentColor$($segment.Text)$packageThemeReset"
                                }
                                else
                                {
                                    [String]$segment.Text
                                }
                            }
                            $lineText = ($styledSegments -join '') + (' ' * [Math]::Max(0, $frameWidth - $line.Text.Length))
                        }
                        elseif ($line.Kind -eq 'Border')
                        {
                            $lineText = "$packageThemeAccent$($line.Text)$packageThemeReset"
                        }
                        elseif ($line.Kind -eq 'Panel')
                        {
                            $panelText = $line.Text.PadRight($contentWidth)
                            $styledText = if ($lineColor) { "$lineColor$panelText$packageThemeReset" } else { $panelText }
                            $lineText = "$packageThemeAccent$boxVertical $packageThemeReset$styledText$packageThemeAccent $boxVertical$packageThemeReset"
                        }
                        else
                        {
                            $plainText = $line.Text.PadRight($frameWidth)
                            $lineText = if ($lineColor) { "$lineColor$plainText$packageThemeReset" } else { $plainText }
                        }
                        [Console]::Write($lineText)
                    }
                    $pickerRenderState.RenderedLineCount = $outputLines.Count
                }
                catch
                {
                    $pickerRenderState.UseInPlaceRedraw = $false
                    Write-PickerFrame -HeaderLines $HeaderLines -BodyLines $BodyLines -FooterLines $FooterLines
                }
            }

            function Clear-PickerFrame
            {
                if (-not $pickerRenderState.UseInPlaceRedraw)
                {
                    Clear-Host
                    return
                }

                try
                {
                    if ($pickerRenderState.RenderedLineCount -gt 0)
                    {
                        $currentBufferWidth = Get-PickerConsoleBufferWidth
                        if ($currentBufferWidth -gt 0)
                        {
                            $pickerRenderState.ConsoleBufferWidth = $currentBufferWidth
                        }

                        $frameWidth = [Math]::Max(1, ([Int32]$pickerRenderState.ConsoleBufferWidth - 1))
                        $blankLine = ''.PadRight($frameWidth)
                        $clearLines = for ($lineIndex = 0; $lineIndex -lt $pickerRenderState.RenderedLineCount; $lineIndex++)
                        {
                            $blankLine
                        }

                        [Console]::SetCursorPosition(0, 0)
                        [Console]::Write(($clearLines -join "`r`n"))
                        [Console]::SetCursorPosition(0, 0)
                    }

                    $pickerRenderState.RenderedLineCount = 0
                }
                catch
                {
                    $pickerRenderState.UseInPlaceRedraw = $false
                    Clear-Host
                }
            }

            function Get-PickerViewportSummary
            {
                param(
                    [Parameter(Mandatory)]
                    [Int32]$TopIndex,

                    [Parameter(Mandatory)]
                    [Int32]$BottomIndex,

                    [Parameter(Mandatory)]
                    [Int32]$VisibleCount,

                    [Parameter(Mandatory)]
                    [Int32]$TotalCount,

                    [Parameter()]
                    [Int32]$SelectedCount = -1,

                    [Parameter()]
                    [String]$FilterText = ''
                )

                $visibleText = if ($VisibleCount -le 0)
                {
                    '0 visible'
                }
                else
                {
                    "$($TopIndex + 1)-$($BottomIndex + 1) of $VisibleCount visible"
                }

                $parts = @($visibleText, "$TotalCount total")
                if ($SelectedCount -ge 0)
                {
                    $parts += "$SelectedCount selected"
                }

                if (-not [String]::IsNullOrWhiteSpace($FilterText))
                {
                    $parts += $FilterText
                }

                return ($parts -join "  $([char]0x00B7)  ")
            }

            function Clear-PendingConsoleInput
            {
                if (-not $usingConsoleKeyReader)
                {
                    return
                }

                try
                {
                    if ([Console]::IsInputRedirected)
                    {
                        return
                    }

                    while ([Console]::KeyAvailable)
                    {
                        $null = [Console]::ReadKey($true)
                    }
                }
                catch
                {
                    Write-Verbose "Unable to clear pending console input: $($_.Exception.Message)"
                }
            }

            function Read-PackagePickerNavigationKey
            {
                if (-not $usingConsoleKeyReader)
                {
                    return (& $KeyReader)
                }

                while ($true)
                {
                    try
                    {
                        $currentBufferWidth = Get-PickerConsoleBufferWidth
                        $currentWindowHeight = Get-PickerConsoleWindowHeight
                        $widthChanged = $currentBufferWidth -gt 0 -and $currentBufferWidth -ne $pickerRenderState.ConsoleBufferWidth
                        $heightChanged = $currentWindowHeight -gt 0 -and $currentWindowHeight -ne $pickerRenderState.ConsoleWindowHeight

                        if ($widthChanged -or $heightChanged)
                        {
                            if ($currentBufferWidth -gt 0)
                            {
                                $pickerRenderState.ConsoleBufferWidth = $currentBufferWidth
                            }
                            if ($currentWindowHeight -gt 0)
                            {
                                $pickerRenderState.ConsoleWindowHeight = $currentWindowHeight
                            }

                            $pickerRenderState.RenderedLineCount = 0
                            Clear-Host
                            return $null
                        }

                        if ([Console]::KeyAvailable)
                        {
                            return [Console]::ReadKey($true)
                        }
                    }
                    catch
                    {
                        return (& $KeyReader)
                    }

                    [Threading.Thread]::Sleep(50)
                }
            }

            function Disable-PickerTerminalEcho
            {
                if (-not $usingConsoleKeyReader)
                {
                    return $null
                }

                $isWindowsPlatform = if ($PSVersionTable.PSVersion.Major -lt 6) { $true } else { [Bool]$IsWindows }
                if ($isWindowsPlatform)
                {
                    return $null
                }

                try
                {
                    if ([Console]::IsInputRedirected)
                    {
                        return $null
                    }
                }
                catch
                {
                    return $null
                }

                $sttyCommand = Get-Command -Name 'stty' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -eq $sttyCommand)
                {
                    return $null
                }

                try
                {
                    $sttyState = @(& $sttyCommand.Source '-g' 2>$null) | Select-Object -First 1
                    if ([String]::IsNullOrWhiteSpace("$sttyState"))
                    {
                        return $null
                    }

                    $null = & $sttyCommand.Source '-echo' 2>$null
                    return "$sttyState"
                }
                catch
                {
                    Write-Verbose "Unable to disable terminal echo: $($_.Exception.Message)"
                    return $null
                }
            }

            function Restore-PickerTerminalEcho
            {
                param(
                    [Parameter()]
                    [String]$State
                )

                if ([String]::IsNullOrWhiteSpace($State))
                {
                    return
                }

                $sttyCommand = Get-Command -Name 'stty' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -eq $sttyCommand)
                {
                    return
                }

                try
                {
                    $null = & $sttyCommand.Source $State 2>$null
                }
                catch
                {
                    Write-Verbose "Unable to restore terminal echo: $($_.Exception.Message)"
                }
            }

            function Show-PackagePickerHelp
            {
                function Write-PackagePickerHelpItem
                {
                    param(
                        [Parameter(Mandatory)]
                        [String]$Shortcut,

                        [Parameter(Mandatory)]
                        [String]$Description
                    )

                    Write-PackageThemeText '  - ' -NoNewline -ForegroundColor White
                    Write-PackageThemeText "$Shortcut`: " -NoNewline -ForegroundColor White
                    Write-PackageThemeText $Description -ForegroundColor DarkGray
                }

                $restoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                $pickerRenderState.UseInPlaceRedraw = $false
                $pickerRenderState.RenderedLineCount = 0

                Clear-Host
                Write-PackageThemeText "$([char]0x25CF) " -NoNewline -ForegroundColor Cyan
                $helpTitle = if ($isDependencySelection) { 'Dependency Package Selection Help' } else { 'Show-InstalledPlatformPackage Help' }
                $helpDescription = if ($isDependencySelection) { 'Keyboard reference for choosing dependency lookup targets.' } else { 'Keyboard reference for installed package browsing.' }
                Write-PackageThemeText $helpTitle -ForegroundColor Cyan
                Write-PackageThemeText $helpDescription -ForegroundColor DarkGray
                Write-PackageThemeText ''
                Write-PackageThemeText "$([char]0x25C8) NAVIGATION" -ForegroundColor Cyan
                Write-PackagePickerHelpItem -Shortcut 'Up/Down' -Description 'move one package'
                Write-PackagePickerHelpItem -Shortcut 'PageUp/PageDown' -Description 'move one page'
                Write-PackagePickerHelpItem -Shortcut 'Home/End' -Description 'move to the first or last package'
                Write-PackagePickerHelpItem -Shortcut 'I' -Description 'toggle between all installed and explicitly requested packages'

                if ($hasSourceFilter)
                {
                    Write-PackageThemeText ''
                    Write-PackageThemeText "$([char]0x25BE) SOURCE FILTER" -ForegroundColor Cyan
                    Write-PackagePickerHelpItem -Shortcut 'S' -Description "cycle source: $($availableSources -join ' | ')"
                }

                Write-PackageThemeText ''
                Write-PackageThemeText "$([char]0x25BE) NAME FILTER" -ForegroundColor Cyan
                Write-PackagePickerHelpItem -Shortcut 'F' -Description 'set a name/id filter (blank value clears it)'

                Write-PackageThemeText ''
                Write-PackageThemeText "$([char]0x25B8) ACTIONS" -ForegroundColor Cyan
                Write-PackagePickerHelpItem -Shortcut 'D' -Description 'open or close the dependency view for the current package'
                Write-PackagePickerHelpItem -Shortcut 'B' -Description 'return to the package list from the dependency view'
                Write-PackagePickerHelpItem -Shortcut 'V' -Description 'load a missing winget description when available'
                if (-not $isDependencySelection)
                {
                    Write-PackagePickerHelpItem -Shortcut 'E' -Description 'export visible packages, or selected packages when any are selected, to JSON or CSV'
                    Write-PackagePickerHelpItem -Shortcut 'R' -Description 'remove the current package (with confirmation)'
                    Write-PackagePickerHelpItem -Shortcut 'U' -Description 'upgrade the current package (with confirmation)'
                }
                Write-PackagePickerHelpItem -Shortcut 'Q, Esc, or Ctrl+C' -Description 'exit the browser'
                Write-PackagePickerHelpItem -Shortcut '?' -Description 'show this help'

                if ($EnableSelection)
                {
                    Write-PackageThemeText ''
                    Write-PackageThemeText "$([char]0x25C6) SELECTION" -ForegroundColor Cyan
                    Write-PackagePickerHelpItem -Shortcut 'Space' -Description 'select or clear the current package'
                    Write-PackagePickerHelpItem -Shortcut 'A' -Description 'select or clear all visible packages'
                    $enterDescription = if ($isDependencySelection) { 'inspect selected packages, or the current package if none are selected' } else { 'return selected packages, or the current package if none are selected' }
                    Write-PackagePickerHelpItem -Shortcut 'Enter' -Description $enterDescription
                }

                Write-PackageThemeText ''
                Write-PackageThemeText "$([char]0x25C2) RETURN" -ForegroundColor Cyan
                Write-PackageThemeText 'Press any key to return to the picker. Q/Esc/Ctrl+C exits.' -ForegroundColor DarkGray

                $helpKey = & $KeyReader
                Clear-Host
                $pickerRenderState.UseInPlaceRedraw = $restoreInPlaceRedraw
                $pickerRenderState.RenderedLineCount = 0
                return (Test-PackagePickerCancelKey -KeyInfo $helpKey)
            }

            function Read-PackageActionConfirmation
            {
                param(
                    [Parameter(Mandatory)]
                    [String]$Action,

                    [Parameter(Mandatory)]
                    [PSCustomObject]$Package
                )

                $restoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                $pickerRenderState.UseInPlaceRedraw = $false
                $pickerRenderState.RenderedLineCount = 0

                try
                {
                    while ($true)
                    {
                        Clear-Host
                        Write-PackageThemeText "$Action package" -ForegroundColor Cyan
                        Write-PackageThemeText ''
                        Write-PackageThemeText "Package: $($Package.Name)" -ForegroundColor White
                        Write-PackageThemeText "Id: $($Package.Id)" -ForegroundColor White
                        Write-PackageThemeText "Source: $($Package.Source)" -ForegroundColor White
                        Write-PackageThemeText ''
                        Write-PackageThemeText "Press Y to $($Action.ToLowerInvariant()) this package, or N to cancel." -ForegroundColor DarkGray

                        $confirmKey = & $KeyReader
                        if ($confirmKey.Key -eq [ConsoleKey]::Y)
                        {
                            return $true
                        }

                        if ($confirmKey.Key -eq [ConsoleKey]::N -or (Test-PackagePickerCancelKey -KeyInfo $confirmKey))
                        {
                            return $false
                        }
                    }
                }
                finally
                {
                    Clear-Host
                    $pickerRenderState.UseInPlaceRedraw = $restoreInPlaceRedraw
                    $pickerRenderState.RenderedLineCount = 0
                }
            }

            function Test-PackageTextPromptCancelKey
            {
                param(
                    [Parameter(Mandatory)]
                    [ConsoleKeyInfo]$KeyInfo
                )

                $isControlC = $KeyInfo.Key -eq [ConsoleKey]::C -and (($KeyInfo.Modifiers -band [ConsoleModifiers]::Control) -eq [ConsoleModifiers]::Control)
                $isControlC = $isControlC -or ([Int32][Char]$KeyInfo.KeyChar -eq 3)

                return $KeyInfo.Key -eq [ConsoleKey]::Escape -or $isControlC
            }

            function Read-PackageExportPath
            {
                param(
                    [Parameter(Mandatory)]
                    [String]$ScopeDescription
                )

                $restoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                $pickerRenderState.UseInPlaceRedraw = $false
                $pickerRenderState.RenderedLineCount = 0

                $workingPath = ''
                $validationMessage = ''
                try
                {
                    while ($true)
                    {
                        Clear-Host
                        Write-PackageThemeText 'Export packages' -ForegroundColor Cyan
                        Write-PackageThemeText ''
                        Write-PackageThemeText "Scope: $ScopeDescription" -ForegroundColor White
                        Write-PackageThemeText 'Formats: .json and .csv are supported. The format is inferred from the file extension.' -ForegroundColor DarkGray
                        Write-PackageThemeText ''
                        Write-PackageThemeText "File: $workingPath" -ForegroundColor White
                        if (-not [String]::IsNullOrWhiteSpace($validationMessage))
                        {
                            Write-PackageThemeText $validationMessage -ForegroundColor DarkYellow
                        }
                        Write-PackageThemeText ''
                        Write-PackageThemeText 'Enter: continue  Backspace: delete  Ctrl+U: clear  Esc/Ctrl+C: cancel' -ForegroundColor DarkGray

                        $pathKey = & $KeyReader
                        if (Test-PackageTextPromptCancelKey -KeyInfo $pathKey)
                        {
                            return $null
                        }

                        if ($pathKey.Key -eq [ConsoleKey]::Enter)
                        {
                            $candidatePath = $workingPath.Trim()
                            if ([String]::IsNullOrWhiteSpace($candidatePath))
                            {
                                $validationMessage = 'File path is required.'
                                continue
                            }

                            return $candidatePath
                        }

                        if ($pathKey.Key -eq [ConsoleKey]::Backspace)
                        {
                            if ($workingPath.Length -gt 0)
                            {
                                $workingPath = $workingPath.Substring(0, $workingPath.Length - 1)
                            }

                            $validationMessage = ''
                            continue
                        }

                        $isCtrlU = $pathKey.Key -eq [ConsoleKey]::U -and (($pathKey.Modifiers -band [ConsoleModifiers]::Control) -eq [ConsoleModifiers]::Control)
                        if ($isCtrlU)
                        {
                            $workingPath = ''
                            $validationMessage = ''
                            continue
                        }

                        if (-not [Char]::IsControl($pathKey.KeyChar))
                        {
                            $workingPath += $pathKey.KeyChar
                            $validationMessage = ''
                        }
                    }
                }
                finally
                {
                    Clear-Host
                    $pickerRenderState.UseInPlaceRedraw = $restoreInPlaceRedraw
                    $pickerRenderState.RenderedLineCount = 0
                }
            }

            function Get-PackageExportFormatFromPath
            {
                param(
                    [Parameter(Mandatory)]
                    [String]$Path
                )

                $extension = [System.IO.Path]::GetExtension($Path)
                if ([String]::IsNullOrWhiteSpace($extension))
                {
                    return ''
                }

                switch ($extension.ToLowerInvariant())
                {
                    '.json' { return 'Json' }
                    '.csv' { return 'Csv' }
                    default { return '' }
                }
            }

            function Read-PackageExportFormat
            {
                param(
                    [Parameter(Mandatory)]
                    [String]$Path
                )

                $restoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                $pickerRenderState.UseInPlaceRedraw = $false
                $pickerRenderState.RenderedLineCount = 0

                try
                {
                    while ($true)
                    {
                        Clear-Host
                        Write-PackageThemeText 'Choose export format' -ForegroundColor Cyan
                        Write-PackageThemeText ''
                        Write-PackageThemeText "File: $Path" -ForegroundColor White
                        Write-PackageThemeText 'The file extension does not identify a supported format.' -ForegroundColor DarkYellow
                        Write-PackageThemeText ''
                        Write-PackageThemeText 'J: JSON  C: CSV  Esc/Ctrl+C: cancel' -ForegroundColor DarkGray

                        $formatKey = & $KeyReader
                        if (Test-PackageTextPromptCancelKey -KeyInfo $formatKey)
                        {
                            return ''
                        }

                        if ($formatKey.Key -eq [ConsoleKey]::J)
                        {
                            return 'Json'
                        }

                        if ($formatKey.Key -eq [ConsoleKey]::C)
                        {
                            return 'Csv'
                        }
                    }
                }
                finally
                {
                    Clear-Host
                    $pickerRenderState.UseInPlaceRedraw = $restoreInPlaceRedraw
                    $pickerRenderState.RenderedLineCount = 0
                }
            }

            function Read-PackageExportDependencyChoice
            {
                param(
                    [Parameter(Mandatory)]
                    [String]$Format,

                    [Parameter(Mandatory)]
                    [String]$ScopeDescription
                )

                $restoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                $pickerRenderState.UseInPlaceRedraw = $false
                $pickerRenderState.RenderedLineCount = 0

                try
                {
                    while ($true)
                    {
                        Clear-Host
                        Write-PackageThemeText 'Export packages' -ForegroundColor Cyan
                        Write-PackageThemeText ''
                        Write-PackageThemeText "Scope: $ScopeDescription" -ForegroundColor White
                        Write-PackageThemeText "Format: $Format" -ForegroundColor White
                        Write-PackageThemeText ''
                        Write-PackageThemeText 'Include dependency relationships in the export?' -ForegroundColor White
                        Write-PackageThemeText 'Dependency lookup can be slow for large exports.' -ForegroundColor DarkYellow
                        Write-PackageThemeText 'D/Y: direct dependencies  B: direct + required-by  N/Enter: packages only  Esc/Ctrl+C: cancel' -ForegroundColor DarkGray

                        $dependencyKey = & $KeyReader
                        if (Test-PackageTextPromptCancelKey -KeyInfo $dependencyKey)
                        {
                            return [PSCustomObject]@{
                                Canceled = $true
                                Include = $false
                                Mode = 'None'
                            }
                        }

                        if ($dependencyKey.Key -eq [ConsoleKey]::D -or $dependencyKey.Key -eq [ConsoleKey]::Y)
                        {
                            return [PSCustomObject]@{
                                Canceled = $false
                                Include = $true
                                Mode = 'DependsOn'
                            }
                        }

                        if ($dependencyKey.Key -eq [ConsoleKey]::B)
                        {
                            return [PSCustomObject]@{
                                Canceled = $false
                                Include = $true
                                Mode = 'Both'
                            }
                        }

                        if ($dependencyKey.Key -eq [ConsoleKey]::N -or $dependencyKey.Key -eq [ConsoleKey]::Enter)
                        {
                            return [PSCustomObject]@{
                                Canceled = $false
                                Include = $false
                                Mode = 'None'
                            }
                        }
                    }
                }
                finally
                {
                    Clear-Host
                    $pickerRenderState.UseInPlaceRedraw = $restoreInPlaceRedraw
                    $pickerRenderState.RenderedLineCount = 0
                }
            }

            function Get-PackageExportTarget
            {
                if ($EnableSelection -and $selectedKeys.Count -gt 0)
                {
                    $selectedPackages = @($allPackages | Where-Object { $selectedKeys.Contains((Get-PackagePickerKey -Package $_)) })
                    return [PSCustomObject]@{
                        Packages = $selectedPackages
                        ScopeDescription = "$($selectedPackages.Count) selected package(s)"
                    }
                }

                return [PSCustomObject]@{
                    Packages = @($visiblePackages)
                    ScopeDescription = "$($visiblePackages.Count) visible package(s)"
                }
            }

            function Test-PackageExportCancelRequested
            {
                if (-not $usingConsoleKeyReader)
                {
                    return $false
                }

                try
                {
                    if ([Console]::IsInputRedirected)
                    {
                        return $false
                    }

                    while ([Console]::KeyAvailable)
                    {
                        $cancelKey = [Console]::ReadKey($true)
                        if ($cancelKey.Key -eq [ConsoleKey]::Escape)
                        {
                            return $true
                        }

                        $isControlC = $cancelKey.Key -eq [ConsoleKey]::C -and (($cancelKey.Modifiers -band [ConsoleModifiers]::Control) -eq [ConsoleModifiers]::Control)
                        $isControlC = $isControlC -or ([Int32][Char]$cancelKey.KeyChar -eq 3)
                        if ($isControlC)
                        {
                            return $true
                        }
                    }
                }
                catch
                {
                    Write-Verbose "Unable to inspect pending export cancel keys: $($_.Exception.Message)"
                }

                return $false
            }

            function Invoke-PackageExportPrompt
            {
                $exportTarget = Get-PackageExportTarget
                if (@($exportTarget.Packages).Count -eq 0)
                {
                    return [PSCustomObject]@{
                        Succeeded = $false
                        Message = 'Export failed: no packages are available for the current scope'
                    }
                }

                $exportPath = Read-PackageExportPath -ScopeDescription $exportTarget.ScopeDescription
                if ([String]::IsNullOrWhiteSpace($exportPath))
                {
                    return $null
                }

                $exportFormat = Get-PackageExportFormatFromPath -Path $exportPath
                if ([String]::IsNullOrWhiteSpace($exportFormat))
                {
                    $exportFormat = Read-PackageExportFormat -Path $exportPath
                    if ([String]::IsNullOrWhiteSpace($exportFormat))
                    {
                        return $null
                    }
                }

                $dependencyChoice = Read-PackageExportDependencyChoice -Format $exportFormat.ToUpperInvariant() -ScopeDescription $exportTarget.ScopeDescription
                if ($dependencyChoice.Canceled)
                {
                    return $null
                }

                try
                {
                    Clear-Host
                    Write-PackageThemeText 'Exporting installed packages...' -ForegroundColor Cyan
                    Write-PackageThemeText "Scope: $($exportTarget.ScopeDescription)" -ForegroundColor White
                    Write-PackageThemeText "File: $exportPath" -ForegroundColor White
                    if ($dependencyChoice.Include)
                    {
                        Write-PackageThemeText 'Resolving dependencies...' -ForegroundColor DarkGray
                    }

                    $exportTreatControlCAsInputChanged = $false
                    $exportPreviousTreatControlCAsInput = $false
                    if ($usingConsoleKeyReader)
                    {
                        try
                        {
                            $exportPreviousTreatControlCAsInput = [Console]::TreatControlCAsInput
                            [Console]::TreatControlCAsInput = $false
                            $exportTreatControlCAsInputChanged = $true
                        }
                        catch
                        {
                            Write-Verbose "Unable to enable Ctrl+C interruption during export: $($_.Exception.Message)"
                        }
                    }

                    try
                    {
                        $packageExportCancelRequested = ${function:Test-PackageExportCancelRequested}.GetNewClosure()
                        $exportParameters = @{
                            Package = @($exportTarget.Packages)
                            Path = $exportPath
                            Format = $exportFormat
                            DependencyMode = $dependencyChoice.Mode
                            ShowProgress = $true
                            CancelRequested = $packageExportCancelRequested
                        }
                        if ($CommandRunner)
                        {
                            $exportParameters.CommandRunner = $CommandRunner
                        }

                        $exportResult = Export-InstalledPlatformPackage @exportParameters
                    }
                    finally
                    {
                        if ($exportTreatControlCAsInputChanged)
                        {
                            try
                            {
                                [Console]::TreatControlCAsInput = $exportPreviousTreatControlCAsInput
                            }
                            catch
                            {
                                Write-Verbose "Unable to restore Ctrl+C picker handling after export: $($_.Exception.Message)"
                            }
                        }
                    }

                    $dependencyText = switch ($exportResult.DependencyMode)
                    {
                        'DependsOn' { ' with dependencies' }
                        'Both' { ' with dependencies and required-by relationships' }
                        default { '' }
                    }
                    return [PSCustomObject]@{
                        Succeeded = $true
                        Message = "Exported $($exportResult.Count) package(s)$dependencyText to $($exportResult.Path) ($($exportResult.Format))"
                    }
                }
                catch [System.OperationCanceledException]
                {
                    return [PSCustomObject]@{
                        Succeeded = $false
                        Message = 'Export canceled.'
                    }
                }
                catch [System.Management.Automation.PipelineStoppedException]
                {
                    return [PSCustomObject]@{
                        Succeeded = $false
                        Message = 'Export canceled.'
                    }
                }
                catch
                {
                    return [PSCustomObject]@{
                        Succeeded = $false
                        Message = "Export failed: $($_.Exception.Message)"
                    }
                }
                finally
                {
                    Clear-Host
                    $pickerRenderState.RenderedLineCount = 0
                }
            }

            function Get-DependencyPanelSections
            {
                param(
                    [Parameter(Mandatory)]
                    [PSCustomObject]$Package
                )

                $sections = @()
                foreach ($direction in @('DependsOn', 'RequiredBy'))
                {
                    $parameters = @{
                        Package = @($Package)
                        Direction = $direction
                        PackageManager = $Package.PackageManager
                    }
                    if ($CommandRunner)
                    {
                        $parameters.CommandRunner = $CommandRunner
                    }

                    try
                    {
                        $records = @(Get-PlatformPackageDependency @parameters)
                        if ($records.Count -eq 0)
                        {
                            $sections += [PSCustomObject]@{
                                Direction = $direction
                                Error = ''
                                Lines = @('(none found)')
                            }
                            continue
                        }

                        $lines = @()
                        foreach ($record in $records | Select-Object -First 8)
                        {
                            $installedMarker = if ($record.Installed) { ' [installed]' } else { '' }
                            $lines += "- $($record.RelatedPackage) ($($record.DependencyType))$installedMarker"
                        }

                        if ($records.Count -gt $lines.Count)
                        {
                            $lines += "... and $($records.Count - $lines.Count) more"
                        }

                        $sections += [PSCustomObject]@{
                            Direction = $direction
                            Error = ''
                            Lines = $lines
                        }
                    }
                    catch
                    {
                        $sections += [PSCustomObject]@{
                            Direction = $direction
                            Error = $_.Exception.Message
                            Lines = @()
                        }
                    }
                }

                return $sections
            }

            try
            {
                if ($usingConsoleKeyReader)
                {
                    $previousTreatControlCAsInput = [Console]::TreatControlCAsInput
                    [Console]::TreatControlCAsInput = $true
                    $restoreTreatControlCAsInput = $true

                    $pickerRenderState.ConsoleBufferWidth = Get-PickerConsoleBufferWidth
                    $pickerRenderState.ConsoleWindowHeight = Get-PickerConsoleWindowHeight
                    if ($pickerRenderState.ConsoleBufferWidth -gt 0)
                    {
                        try
                        {
                            Clear-Host
                            $pickerRenderState.UseInPlaceRedraw = $true
                        }
                        catch
                        {
                            $pickerRenderState.UseInPlaceRedraw = $false
                        }
                    }
                }

                $showDependencyPanel = $false
                $dependencyPanelRestoreInPlaceRedraw = $null
                $dependencyPanelPackageKey = ''
                $dependencyPanelSections = @()
                $pendingDependencyPanelPackage = $null
                $actionStatus = ''
                $actionStatusColor = [ConsoleColor]::DarkGray

                while ($true)
                {
                    if ($cursor -lt $topIndex)
                    {
                        $topIndex = $cursor
                    }
                    elseif ($cursor -ge ($topIndex + $pageSize))
                    {
                        $topIndex = $cursor - $pageSize + 1
                    }

                    if ($topIndex -lt 0)
                    {
                        $topIndex = 0
                    }

                    $maxTopIndex = [Math]::Max(0, $visiblePackages.Count - $pageSize)
                    if ($topIndex -gt $maxTopIndex)
                    {
                        $topIndex = $maxTopIndex
                    }

                    $bottomIndex = [Math]::Min($visiblePackages.Count - 1, $topIndex + $pageSize - 1)
                    $currentPackage = if ($visiblePackages.Count -gt 0) { $visiblePackages[$cursor] } else { $null }
                    $currentPackageLookupKey = if ($null -ne $currentPackage -and -not [String]::IsNullOrWhiteSpace($currentPackage.Id))
                    {
                        $currentPackage.Id.Trim().ToLowerInvariant()
                    }
                    elseif ($null -ne $currentPackage -and -not [String]::IsNullOrWhiteSpace($currentPackage.Name))
                    {
                        $currentPackage.Name.Trim().ToLowerInvariant()
                    }
                    else
                    {
                        ''
                    }
                    $isCurrentWingetDescriptionPending =
                    $null -ne $currentPackage -and
                    -not [String]::IsNullOrWhiteSpace($pendingWingetDescriptionLookupKey) -and
                    $pendingWingetDescriptionLookupKey -eq $currentPackageLookupKey
                    $canResolveCurrentWingetDescription =
                    $null -ne $currentPackage -and
                    $currentPackage.PackageManager -eq 'winget' -and
                    [String]::IsNullOrWhiteSpace($currentPackage.Description) -and
                    -not [String]::IsNullOrWhiteSpace($currentPackageLookupKey) -and
                    -not $wingetDescriptionAttempted.ContainsKey($currentPackageLookupKey)

                    $pickerTitle = if ($isDependencySelection) { 'DEPENDENCY LOOKUP' } else { 'INSTALLED PACKAGES' }
                    $headerLines = @(
                        (Format-PickerFrameLine -Text "$pickerTitle / $($packageManagerDisplayName.ToUpperInvariant())" -ForegroundColor Cyan)
                    )
                    $bodyLines = @()
                    $footerLines = @()

                    if ($showDependencyPanel -and $null -ne $currentPackage -and $dependencyPanelPackageKey -ne $currentPackageLookupKey)
                    {
                        $pendingDependencyPanelPackage = $currentPackage
                        $dependencyPanelSections = @(
                            [PSCustomObject]@{
                                Direction = 'Resolving'
                                Error = ''
                                Lines = @('Resolving dependencies...')
                            }
                        )
                    }

                    $sourceHint = if ($hasSourceFilter) { "S: [$($availableSources[$sourceFilterIndex])]  " } else { '' }
                    $nameFilterHintValue = if ([String]::IsNullOrWhiteSpace($nameFilterText)) { 'all' } else { $nameFilterText }
                    $nameFilterHint = "F: [$nameFilterHintValue]  "
                    $inventoryScopeHint = if ($isExplicitOnly) { 'I: explicit-only' } else { 'I: all packages' }

                    if ($showDependencyPanel)
                    {
                        $currentVersion = if ([String]::IsNullOrWhiteSpace($currentPackage.InstalledVersion)) { 'n/a' } else { $currentPackage.InstalledVersion }
                        $currentSource = if ([String]::IsNullOrWhiteSpace($currentPackage.Source)) { 'n/a' } else { $currentPackage.Source }
                        $currentPublisher = if ([String]::IsNullOrWhiteSpace($currentPackage.Publisher)) { 'n/a' } else { $currentPackage.Publisher }
                        $currentDescription = if (-not [String]::IsNullOrWhiteSpace($currentPackage.Description))
                        {
                            $currentPackage.Description
                        }
                        elseif (-not [String]::IsNullOrWhiteSpace($currentPackage.Notes))
                        {
                            $currentPackage.Notes
                        }
                        elseif ($isCurrentWingetDescriptionPending)
                        {
                            'retrieving description...'
                        }
                        elseif ($currentPackage.PackageManager -eq 'winget' -and -not [String]::IsNullOrWhiteSpace($currentPackageLookupKey))
                        {
                            if ($wingetDescriptionAttempted.ContainsKey($currentPackageLookupKey)) { 'description unavailable' } else { '<press V to load>' }
                        }
                        else
                        {
                            'n/a'
                        }

                        $inventorySummary = if ($isExplicitOnly) { 'inventory: explicitly requested' } else { 'inventory: all installed' }
                        $dependencyFilterSummary = @($inventorySummary, "filter: $nameFilterHintValue")
                        if ($hasSourceFilter)
                        {
                            $dependencyFilterSummary += "source: $($availableSources[$sourceFilterIndex])"
                        }

                        $dependencyPanelKeys = if ($isDependencySelection)
                        {
                            "Keys: B/Backspace/Delete/LeftArrow back  V details  ${inventoryScopeHint}  ${nameFilterHint}"
                        }
                        else
                        {
                            "Keys: B/Backspace/Delete/LeftArrow back  V details  E export  ${inventoryScopeHint}  ${nameFilterHint}"
                        }

                        $headerLines = @(
                            (Format-PickerFrameLine -Text "PACKAGE RELATIONSHIPS / $($packageManagerDisplayName.ToUpperInvariant())" -ForegroundColor Cyan)
                            (Format-PickerFrameLine -Text (Get-PickerViewportSummary -TopIndex $topIndex -BottomIndex $bottomIndex -VisibleCount $visiblePackages.Count -TotalCount $allPackages.Count -SelectedCount (-1) -FilterText ($dependencyFilterSummary -join "  $([char]0x00B7)  ")) -ForegroundColor White)
                        )
                        $footerLines = @(
                            (Format-PickerFrameLine -Text $dependencyPanelKeys -ForegroundColor White)
                            (Format-PickerFrameLine -Text "Nav: ${sourceHint}Home/End/PgUp/PgDn  ?: help  Q/Esc/Ctrl+C exit" -ForegroundColor DarkGray)
                        )
                        $bodyLines = @(
                            (Format-PickerFrameLine -Text "$([char]0x25C7) PACKAGE DETAILS" -ForegroundColor Cyan)
                            (Format-PickerFrameLine -Text ('Current: {0}' -f $currentPackage.Name) -ForegroundColor White)
                            (Format-PickerFrameLine -Text ('Id: {0}  {1}  Source: {2}  {1}  Publisher: {3}' -f $currentPackage.Id, ([char]0x2022), $currentSource, $currentPublisher) -ForegroundColor DarkGray)
                            (Format-PickerFrameLine -Text ('Version: {0}' -f $currentVersion) -ForegroundColor DarkGray)
                            (Format-PickerFrameLine -Text ('Description: {0}' -f $currentDescription) -ForegroundColor DarkGray)
                            ''
                            (Format-PickerFrameLine -Text "$([char]0x25C9) RELATIONSHIPS" -ForegroundColor Cyan)
                            (Format-PickerFrameLine -Text 'Dependencies [DependsOn + RequiredBy]' -ForegroundColor White)
                        )

                        foreach ($dependencySection in $dependencyPanelSections)
                        {
                            if ($dependencySection.Direction -eq 'Resolving')
                            {
                                $bodyLines += ''
                                foreach ($dependencyLine in $dependencySection.Lines)
                                {
                                    $bodyLines += Format-PickerFrameLine -Text $dependencyLine -ForegroundColor DarkGray
                                }

                                continue
                            }

                            $bodyLines += ''
                            $bodyLines += Format-PickerFrameLine -Text ("Dependencies [$($dependencySection.Direction)]") -ForegroundColor White

                            if (-not [String]::IsNullOrWhiteSpace($dependencySection.Error))
                            {
                                $bodyLines += Format-PickerFrameLine -Text ("Dependency lookup failed: $($dependencySection.Error)") -ForegroundColor DarkYellow
                                continue
                            }

                            foreach ($dependencyLine in $dependencySection.Lines)
                            {
                                $bodyLines += $dependencyLine
                            }
                        }

                        $bodyLines += ''
                        $bodyLines += Format-PickerFrameLine -Text "$([char]0x25C8) NAVIGATION" -ForegroundColor Cyan
                        $bodyLines += Format-PickerFrameLine -Text 'Press B/Backspace/Delete/LeftArrow to return to the package list.' -ForegroundColor DarkGray
                        Write-PickerFrame -HeaderLines $headerLines -BodyLines $bodyLines -FooterLines $footerLines

                        if ($null -ne $pendingDependencyPanelPackage)
                        {
                            $terminalEchoState = Disable-PickerTerminalEcho
                            try
                            {
                                $dependencyPanelSections = @(Get-DependencyPanelSections -Package $pendingDependencyPanelPackage)
                            }
                            finally
                            {
                                Restore-PickerTerminalEcho -State $terminalEchoState
                            }

                            $dependencyPanelPackageKey = $currentPackageLookupKey
                            $pendingDependencyPanelPackage = $null
                            Clear-PendingConsoleInput
                            continue
                        }
                    }
                    else
                    {
                        $managerNavigationHint = if ($ReturnToPlatformPackageManagerOnBackKey) { '  Backspace/Delete: menu' } else { '' }
                        $inventorySummary = if ($isExplicitOnly) { 'inventory: explicitly requested' } else { 'inventory: all installed' }
                        if ($EnableSelection)
                        {
                            $filterSummary = @($inventorySummary, "filter: $nameFilterHintValue")
                            if ($hasSourceFilter)
                            {
                                $filterSummary += "source: $($availableSources[$sourceFilterIndex])"
                            }
                            $headerLines += Format-PickerFrameLine -Text (Get-PickerViewportSummary -TopIndex $topIndex -BottomIndex $bottomIndex -VisibleCount $visiblePackages.Count -TotalCount $allPackages.Count -SelectedCount $selectedKeys.Count -FilterText ($filterSummary -join "  $([char]0x00B7)  ")) -ForegroundColor White
                            $headerLines += Format-PickerFrameLine -Text (GetPlatformPackagePickerSelectionBar -SelectedCount $selectedKeys.Count -TotalCount $allPackages.Count) -ForegroundColor Cyan
                            $selectionControls = if ($isDependencySelection)
                            {
                                "Keys: Space select  Enter inspect  D preview  V details  ${inventoryScopeHint}  A toggle all  F: [$nameFilterHintValue]"
                            }
                            else
                            {
                                "Keys: Space select  Enter return  D deps  V details  E export  R remove  U upgrade  ${inventoryScopeHint}  A toggle all  F: [$nameFilterHintValue]"
                            }
                            $footerLines = @(
                                (Format-PickerFrameLine -Text $selectionControls -ForegroundColor White)
                                (Format-PickerFrameLine -Text "Nav: ${sourceHint}Home/End/PgUp/PgDn  ?: help  Q/Esc/Ctrl+C exit$managerNavigationHint" -ForegroundColor DarkGray)
                            )
                            $bodyLines += Format-PickerFrameLine -Text ('  {0} {1} {2} {3} {4} {5}' -f 'Sel', (Format-PickerCell -Text 'Name' -Width $nameWidth), (Format-PickerCell -Text 'Id' -Width $idWidth), (Format-PickerCell -Text 'Ver' -Width $versionWidth), (Format-PickerCell -Text 'Typ' -Width $typeWidth), (Format-PickerCell -Text 'Src' -Width $sourceWidth)) -ForegroundColor DarkGray
                            $bodyLines += Format-PickerFrameLine -Text ('- {0} {1} {2} {3} {4} {5}' -f '---', ('-' * $nameWidth), ('-' * $idWidth), ('-' * $versionWidth), ('-' * $typeWidth), ('-' * $sourceWidth)) -ForegroundColor DarkGray
                        }
                        else
                        {
                            $filterSummary = @($inventorySummary, "filter: $nameFilterHintValue")
                            if ($hasSourceFilter)
                            {
                                $filterSummary += "source: $($availableSources[$sourceFilterIndex])"
                            }
                            $headerLines += Format-PickerFrameLine -Text (Get-PickerViewportSummary -TopIndex $topIndex -BottomIndex $bottomIndex -VisibleCount $visiblePackages.Count -TotalCount $allPackages.Count -FilterText ($filterSummary -join "  $([char]0x00B7)  ")) -ForegroundColor White
                            $footerLines = @(
                                (Format-PickerFrameLine -Text "Keys: D deps  V details  E export  R remove  U upgrade  ${inventoryScopeHint}  F: [$nameFilterHintValue]" -ForegroundColor White)
                                (Format-PickerFrameLine -Text "Nav: ${sourceHint}Home/End/PgUp/PgDn  ?: help  Q/Esc/Ctrl+C exit$managerNavigationHint" -ForegroundColor DarkGray)
                            )
                            $bodyLines += Format-PickerFrameLine -Text ('  {0} {1} {2} {3} {4}' -f (Format-PickerCell -Text 'Name' -Width $nameWidth), (Format-PickerCell -Text 'Id' -Width $idWidth), (Format-PickerCell -Text 'Ver' -Width $versionWidth), (Format-PickerCell -Text 'Typ' -Width $typeWidth), (Format-PickerCell -Text 'Src' -Width $sourceWidth)) -ForegroundColor DarkGray
                            $bodyLines += Format-PickerFrameLine -Text ('- {0} {1} {2} {3} {4}' -f ('-' * $nameWidth), ('-' * $idWidth), ('-' * $versionWidth), ('-' * $typeWidth), ('-' * $sourceWidth)) -ForegroundColor DarkGray
                        }

                        if ($visiblePackages.Count -eq 0)
                        {
                            if ([String]::IsNullOrWhiteSpace($nameFilterText))
                            {
                                $bodyLines += GetPlatformPackagePickerEmptyState -Message 'No matching packages' -Hint 'Press I to change inventory scope or S to cycle sources.' -FrameWidth $pickerFrameWidth
                            }
                            else
                            {
                                $emptyKeys = @('F', 'I')
                                if ($hasSourceFilter)
                                {
                                    $emptyKeys += 'S'
                                }

                                $bodyLines += GetPlatformPackagePickerEmptyState -Message 'No matching packages' -Hint 'Nothing matches the active filters.', "Press $($emptyKeys -join ' or ') to adjust." -FrameWidth $pickerFrameWidth
                            }
                            Write-PickerFrame -HeaderLines $headerLines -BodyLines $bodyLines -FooterLines $footerLines

                            $key = Read-PackagePickerNavigationKey
                            if ($null -eq $key)
                            {
                                continue
                            }
                            if (Test-PackagePickerManagerBackKey -KeyInfo $key)
                            {
                                Clear-PickerFrame
                                return @()
                            }

                            if (Test-PackagePickerCancelKey -KeyInfo $key)
                            {
                                Clear-PickerFrame
                                return @()
                            }

                            if (Test-PackagePickerHelpKey -KeyInfo $key)
                            {
                                if (Show-PackagePickerHelp) { Clear-PickerFrame; return @() }
                                continue
                            }

                            if ($hasSourceFilter -and $key.Key -eq [ConsoleKey]::S)
                            {
                                $sourceFilterIndex = ($sourceFilterIndex + 1) % $availableSources.Count
                                $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)
                                $cursor = 0
                                $topIndex = 0
                            }

                            if ($key.Key -eq [ConsoleKey]::F)
                            {
                                $filterResult = Read-PackageNameFilter -CurrentFilter $nameFilterText
                                if ($filterResult.Applied)
                                {
                                    $nameFilterText = "$($filterResult.Value)"
                                    $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)
                                    $cursor = 0
                                    $topIndex = 0
                                }
                            }

                            if ($key.Key -eq [ConsoleKey]::I)
                            {
                                try
                                {
                                    $nextExplicitOnly = -not $isExplicitOnly
                                    $inventoryScope = Get-PackageInventoryScope -RequestedOnly:$nextExplicitOnly
                                    Clear-PickerFrame
                                    $allPackages = @($inventoryScope.Packages)
                                    $isExplicitOnly = $inventoryScope.IsExplicitOnly
                                    $uniqueSources = @($inventoryScope.UniqueSources)
                                    $hasEmptySource = $inventoryScope.HasEmptySource
                                    $availableSources = @($inventoryScope.AvailableSources)
                                    $hasSourceFilter = $inventoryScope.HasSourceFilter
                                    $sourceFilterIndex = 0
                                    $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)
                                    $selectedKeys.Clear()
                                    $cursor = 0
                                    $topIndex = 0
                                    $showDependencyPanel = $false
                                    $dependencyPanelRestoreInPlaceRedraw = $null
                                    $pendingDependencyPanelPackage = $null
                                    $actionStatus = ''
                                }
                                catch
                                {
                                    $actionStatus = "Unable to change inventory scope: $($_.Exception.Message)"
                                    $actionStatusColor = [ConsoleColor]::DarkYellow
                                }
                            }

                            continue
                        }

                        for ($i = $topIndex; $i -le $bottomIndex; $i++)
                        {
                            $package = $visiblePackages[$i]
                            $pkgKey = Get-PackagePickerKey -Package $package
                            $cursorMarker = if ($i -eq $cursor) { '>' } else { ' ' }

                            if ($EnableSelection)
                            {
                                $selectedMarker = if ($selectedKeys.Contains($pkgKey)) { '[x]' } else { '[ ]' }
                                $packageLine = ('{0} {1} {2} {3} {4} {5} {6}' -f $cursorMarker, $selectedMarker, (Format-PickerCell -Text $package.Name -Width $nameWidth), (Format-PickerCell -Text $package.Id -Width $idWidth), (Format-PickerCell -Text $package.InstalledVersion -Width $versionWidth), (Format-PickerCell -Text (Get-PackageTypeDisplay -Type $package.Type) -Width $typeWidth), (Format-PickerCell -Text $package.Source -Width $sourceWidth))
                            }
                            else
                            {
                                $packageLine = ('{0} {1} {2} {3} {4} {5}' -f $cursorMarker, (Format-PickerCell -Text $package.Name -Width $nameWidth), (Format-PickerCell -Text $package.Id -Width $idWidth), (Format-PickerCell -Text $package.InstalledVersion -Width $versionWidth), (Format-PickerCell -Text (Get-PackageTypeDisplay -Type $package.Type) -Width $typeWidth), (Format-PickerCell -Text $package.Source -Width $sourceWidth))
                            }

                            if ($i -eq $cursor -and $EnableSelection -and $selectedKeys.Contains($pkgKey))
                            {
                                $bodyLines += Format-PickerFrameLine -Text $packageLine -ForegroundColor Green
                            }
                            elseif ($i -eq $cursor)
                            {
                                $bodyLines += Format-PickerFrameLine -Text $packageLine -ForegroundColor Cyan
                            }
                            elseif ($EnableSelection -and $selectedKeys.Contains($pkgKey))
                            {
                                $bodyLines += Format-PickerFrameLine -Text $packageLine -ForegroundColor Green
                            }
                            else
                            {
                                $bodyLines += $packageLine
                            }
                        }

                        $currentVersion = if ([String]::IsNullOrWhiteSpace($currentPackage.InstalledVersion)) { 'n/a' } else { $currentPackage.InstalledVersion }
                        $currentSource = if ([String]::IsNullOrWhiteSpace($currentPackage.Source)) { 'n/a' } else { $currentPackage.Source }
                        $currentPublisher = if ([String]::IsNullOrWhiteSpace($currentPackage.Publisher)) { 'n/a' } else { $currentPackage.Publisher }
                        $currentDescription = if (-not [String]::IsNullOrWhiteSpace($currentPackage.Description))
                        {
                            $currentPackage.Description
                        }
                        elseif (-not [String]::IsNullOrWhiteSpace($currentPackage.Notes))
                        {
                            $currentPackage.Notes
                        }
                        elseif ($isCurrentWingetDescriptionPending)
                        {
                            'retrieving description...'
                        }
                        elseif ($currentPackage.PackageManager -eq 'winget' -and -not [String]::IsNullOrWhiteSpace($currentPackageLookupKey))
                        {
                            if ($wingetDescriptionAttempted.ContainsKey($currentPackageLookupKey)) { 'description unavailable' } else { '<press V to load>' }
                        }
                        else
                        {
                            'n/a'
                        }

                        $bodyLines += ''
                        $bodyLines += Format-PickerFrameLine -Text "$([char]0x25C7) PACKAGE DETAILS" -ForegroundColor Cyan
                        $bodyLines += Format-PickerFrameLine -Text ('Current: {0}' -f $currentPackage.Name) -ForegroundColor White
                        $bodyLines += Format-PickerFrameLine -Text ('Id: {0}  {1}  Source: {2}  {1}  Publisher: {3}' -f $currentPackage.Id, ([char]0x2022), $currentSource, $currentPublisher) -ForegroundColor DarkGray
                        $bodyLines += Format-PickerFrameLine -Text ('Version: {0}' -f $currentVersion) -ForegroundColor DarkGray
                        $bodyLines += Format-PickerFrameLine -Text ('Description: {0}' -f $currentDescription) -ForegroundColor DarkGray

                        if (-not [String]::IsNullOrWhiteSpace($actionStatus))
                        {
                            $bodyLines += ''
                            $bodyLines += @(Get-PackageActionNoticeFrameLines -Text $actionStatus -TextColor $actionStatusColor)
                        }

                        if ($requestedPageSize -le 0)
                        {
                            # Measure the fully wrapped frame before drawing so automatic paging fills the window.
                            $renderedLineCount = Write-PickerFrame -HeaderLines $headerLines -BodyLines $bodyLines -FooterLines $footerLines -MeasureOnly
                            $adjustedPageSize = Get-PackagePickerPageSize -RequestedPageSize $requestedPageSize -ItemCount $visiblePackages.Count -CurrentPageSize $pageSize -RenderedLineCount $renderedLineCount
                            if ($adjustedPageSize -ne $pageSize)
                            {
                                $pageSize = $adjustedPageSize
                                continue
                            }
                        }

                        Write-PickerFrame -HeaderLines $headerLines -BodyLines $bodyLines -FooterLines $footerLines
                    }

                    if ($isCurrentWingetDescriptionPending)
                    {
                        $wingetDescriptionAttempted[$currentPackageLookupKey] = $true
                        $resolvedDescription = Get-WingetPackageDescription -Manager ([PSCustomObject]@{
                                Name = $currentPackage.PackageManager
                                DisplayName = $currentPackage.PackageManagerDisplayName
                                Command = $currentPackage.PackageManager
                            }) -Package $currentPackage

                        if (-not [String]::IsNullOrWhiteSpace($resolvedDescription))
                        {
                            $currentPackage.Description = $resolvedDescription
                        }

                        $pendingWingetDescriptionLookupKey = ''
                        continue
                    }

                    $key = Read-PackagePickerNavigationKey
                    if ($null -eq $key)
                    {
                        continue
                    }
                    if (-not $showDependencyPanel -and (Test-PackagePickerManagerBackKey -KeyInfo $key))
                    {
                        Clear-PickerFrame
                        return @()
                    }

                    if (Test-PackagePickerCancelKey -KeyInfo $key)
                    {
                        Clear-PickerFrame
                        return @()
                    }

                    if (Test-PackagePickerHelpKey -KeyInfo $key)
                    {
                        if (Show-PackagePickerHelp)
                        {
                            Clear-PickerFrame
                            return @()
                        }

                        continue
                    }

                    switch ($key.Key)
                    {
                        'UpArrow'
                        {
                            if ($cursor -gt 0)
                            {
                                $cursor--
                            }
                        }
                        'DownArrow'
                        {
                            if ($cursor -lt ($visiblePackages.Count - 1))
                            {
                                $cursor++
                            }
                        }
                        'PageUp'
                        {
                            $cursor = [Math]::Max(0, $cursor - $pageSize)
                        }
                        'PageDown'
                        {
                            $cursor = [Math]::Min($visiblePackages.Count - 1, $cursor + $pageSize)
                        }
                        'Home'
                        {
                            $cursor = 0
                        }
                        'End'
                        {
                            $cursor = $visiblePackages.Count - 1
                        }
                        'Spacebar'
                        {
                            if ($EnableSelection)
                            {
                                $pkgKey = Get-PackagePickerKey -Package $visiblePackages[$cursor]
                                if ($selectedKeys.Contains($pkgKey)) { $null = $selectedKeys.Remove($pkgKey) }
                                else { $null = $selectedKeys.Add($pkgKey) }
                            }
                        }
                        'A'
                        {
                            if ($EnableSelection)
                            {
                                $allVisibleSelected = @($visiblePackages | Where-Object { -not $selectedKeys.Contains((Get-PackagePickerKey -Package $_)) }).Count -eq 0
                                if ($allVisibleSelected)
                                {
                                    foreach ($vp in $visiblePackages) { $null = $selectedKeys.Remove((Get-PackagePickerKey -Package $vp)) }
                                }
                                else
                                {
                                    foreach ($vp in $visiblePackages) { $null = $selectedKeys.Add((Get-PackagePickerKey -Package $vp)) }
                                }
                            }
                        }
                        'D'
                        {
                            $showDependencyPanel = -not $showDependencyPanel
                            if ($showDependencyPanel)
                            {
                                $dependencyPanelRestoreInPlaceRedraw = $pickerRenderState.UseInPlaceRedraw
                                $pickerRenderState.UseInPlaceRedraw = $false
                                $pickerRenderState.RenderedLineCount = 0
                                $dependencyPanelPackageKey = ''
                                $pendingDependencyPanelPackage = $null
                            }
                            elseif ($null -ne $dependencyPanelRestoreInPlaceRedraw)
                            {
                                $pickerRenderState.UseInPlaceRedraw = $dependencyPanelRestoreInPlaceRedraw
                                $dependencyPanelRestoreInPlaceRedraw = $null
                                $pickerRenderState.RenderedLineCount = 0
                                $pendingDependencyPanelPackage = $null
                            }
                        }
                        'B'
                        {
                            if ($showDependencyPanel)
                            {
                                $showDependencyPanel = $false
                                if ($null -ne $dependencyPanelRestoreInPlaceRedraw)
                                {
                                    $pickerRenderState.UseInPlaceRedraw = $dependencyPanelRestoreInPlaceRedraw
                                    $dependencyPanelRestoreInPlaceRedraw = $null
                                    $pickerRenderState.RenderedLineCount = 0
                                    $pendingDependencyPanelPackage = $null
                                }
                            }
                        }
                        'Backspace'
                        {
                            if ($showDependencyPanel)
                            {
                                $showDependencyPanel = $false
                                if ($null -ne $dependencyPanelRestoreInPlaceRedraw)
                                {
                                    $pickerRenderState.UseInPlaceRedraw = $dependencyPanelRestoreInPlaceRedraw
                                    $dependencyPanelRestoreInPlaceRedraw = $null
                                    $pickerRenderState.RenderedLineCount = 0
                                    $pendingDependencyPanelPackage = $null
                                }
                            }
                        }
                        'Delete'
                        {
                            if ($showDependencyPanel)
                            {
                                $showDependencyPanel = $false
                                if ($null -ne $dependencyPanelRestoreInPlaceRedraw)
                                {
                                    $pickerRenderState.UseInPlaceRedraw = $dependencyPanelRestoreInPlaceRedraw
                                    $dependencyPanelRestoreInPlaceRedraw = $null
                                    $pickerRenderState.RenderedLineCount = 0
                                    $pendingDependencyPanelPackage = $null
                                }
                            }
                        }
                        'LeftArrow'
                        {
                            if ($showDependencyPanel)
                            {
                                $showDependencyPanel = $false
                                if ($null -ne $dependencyPanelRestoreInPlaceRedraw)
                                {
                                    $pickerRenderState.UseInPlaceRedraw = $dependencyPanelRestoreInPlaceRedraw
                                    $dependencyPanelRestoreInPlaceRedraw = $null
                                    $pickerRenderState.RenderedLineCount = 0
                                    $pendingDependencyPanelPackage = $null
                                }
                            }
                        }
                        'V'
                        {
                            if ($canResolveCurrentWingetDescription)
                            {
                                $pendingWingetDescriptionLookupKey = $currentPackageLookupKey
                            }
                        }
                        'E'
                        {
                            if ($isDependencySelection)
                            {
                                continue
                            }

                            $exportResult = Invoke-PackageExportPrompt
                            if ($null -ne $exportResult)
                            {
                                $actionStatus = $exportResult.Message
                                $actionStatusColor = if ($exportResult.Succeeded) { [ConsoleColor]::Green } else { [ConsoleColor]::DarkYellow }
                            }
                        }
                        'R'
                        {
                            if ($isDependencySelection)
                            {
                                continue
                            }

                            if ($null -ne $currentPackage)
                            {
                                if (Read-PackageActionConfirmation -Action 'Remove' -Package $currentPackage)
                                {
                                    $targetPackage = if (-not [String]::IsNullOrWhiteSpace($currentPackage.Id)) { $currentPackage.Id } else { $currentPackage.Name }
                                    $removeParameters = @{
                                        PackageManager = $currentPackage.PackageManager
                                        IncludePackage = @($targetPackage)
                                        All = $true
                                        FilterSource = $currentPackage.Source
                                        Confirm = $false
                                    }
                                    if ($CommandRunner)
                                    {
                                        $removeParameters.CommandRunner = $CommandRunner
                                    }

                                    try
                                    {
                                        $removeResult = Remove-PlatformPackage @removeParameters
                                        $actionStatus = Get-PackageActionNotice -Action Remove -Package $currentPackage -ActionResult $removeResult
                                        $actionStatusColor = if ([Int32]$removeResult.Removed -gt 0 -and [Int32]$removeResult.Failed -eq 0 -and [Int32]$removeResult.Skipped -eq 0) { [ConsoleColor]::White } else { [ConsoleColor]::DarkYellow }
                                    }
                                    catch
                                    {
                                        $actionStatus = "Removal of $($currentPackage.Name) could not be confirmed: $($_.Exception.Message)"
                                        $actionStatusColor = [ConsoleColor]::DarkYellow
                                    }
                                }
                                else
                                {
                                    $actionStatus = "Removal of $($currentPackage.Name) was not performed; confirmation was declined."
                                    $actionStatusColor = [ConsoleColor]::DarkYellow
                                }

                                if ($ActionNoticeCallback -and -not [String]::IsNullOrWhiteSpace($actionStatus))
                                {
                                    & $ActionNoticeCallback -Message $actionStatus -Color $actionStatusColor
                                }
                            }
                        }
                        'U'
                        {
                            if ($isDependencySelection)
                            {
                                continue
                            }

                            if ($null -ne $currentPackage)
                            {
                                if (Read-PackageActionConfirmation -Action 'Upgrade' -Package $currentPackage)
                                {
                                    $targetPackage = if (-not [String]::IsNullOrWhiteSpace($currentPackage.Id)) { $currentPackage.Id } else { $currentPackage.Name }
                                    $upgradeParameters = @{
                                        PackageManager = $currentPackage.PackageManager
                                        IncludePackage = @($targetPackage)
                                        All = $true
                                        FilterSource = $currentPackage.Source
                                        SkipRefresh = $true
                                        Confirm = $false
                                    }
                                    if ($CommandRunner)
                                    {
                                        $upgradeParameters.CommandRunner = $CommandRunner
                                    }

                                    try
                                    {
                                        $upgradeResult = Upgrade-PlatformPackage @upgradeParameters
                                        $actionStatus = Get-PackageActionNotice -Action Upgrade -Package $currentPackage -ActionResult $upgradeResult
                                        $actionStatusColor = if ([Int32]$upgradeResult.Upgraded -gt 0 -and [Int32]$upgradeResult.Failed -eq 0 -and [Int32]$upgradeResult.Skipped -eq 0) { [ConsoleColor]::White } else { [ConsoleColor]::DarkYellow }
                                    }
                                    catch
                                    {
                                        $actionStatus = "Upgrade of $($currentPackage.Name) could not be confirmed: $($_.Exception.Message)"
                                        $actionStatusColor = [ConsoleColor]::DarkYellow
                                    }
                                }
                                else
                                {
                                    $actionStatus = "Upgrade of $($currentPackage.Name) was not performed; confirmation was declined."
                                    $actionStatusColor = [ConsoleColor]::DarkYellow
                                }

                                if ($ActionNoticeCallback -and -not [String]::IsNullOrWhiteSpace($actionStatus))
                                {
                                    & $ActionNoticeCallback -Message $actionStatus -Color $actionStatusColor
                                }
                            }
                        }
                        'S'
                        {
                            if ($hasSourceFilter)
                            {
                                $sourceFilterIndex = ($sourceFilterIndex + 1) % $availableSources.Count
                                $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)
                                $cursor = 0
                                $topIndex = 0
                            }
                        }
                        'F'
                        {
                            $filterResult = Read-PackageNameFilter -CurrentFilter $nameFilterText
                            if ($filterResult.Applied)
                            {
                                $nameFilterText = "$($filterResult.Value)"
                                $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)
                                $cursor = 0
                                $topIndex = 0
                            }
                        }
                        'I'
                        {
                            try
                            {
                                $nextExplicitOnly = -not $isExplicitOnly
                                $inventoryScope = Get-PackageInventoryScope -RequestedOnly:$nextExplicitOnly
                                Clear-PickerFrame
                                $allPackages = @($inventoryScope.Packages)
                                $isExplicitOnly = $inventoryScope.IsExplicitOnly
                                $uniqueSources = @($inventoryScope.UniqueSources)
                                $hasEmptySource = $inventoryScope.HasEmptySource
                                $availableSources = @($inventoryScope.AvailableSources)
                                $hasSourceFilter = $inventoryScope.HasSourceFilter
                                $sourceFilterIndex = 0
                                $visiblePackages = @(Get-FilteredVisiblePackages -SourceIndex $sourceFilterIndex -NameFilter $nameFilterText)
                                $selectedKeys.Clear()
                                $cursor = 0
                                $topIndex = 0
                                if ($null -ne $dependencyPanelRestoreInPlaceRedraw)
                                {
                                    $pickerRenderState.UseInPlaceRedraw = $dependencyPanelRestoreInPlaceRedraw
                                    $dependencyPanelRestoreInPlaceRedraw = $null
                                    $pickerRenderState.RenderedLineCount = 0
                                }
                                $showDependencyPanel = $false
                                $pendingDependencyPanelPackage = $null
                                $actionStatus = ''
                            }
                            catch
                            {
                                $actionStatus = "Unable to change inventory scope: $($_.Exception.Message)"
                                $actionStatusColor = [ConsoleColor]::DarkYellow
                            }
                        }
                        'Enter'
                        {
                            if (-not $EnableSelection)
                            {
                                break
                            }

                            Clear-PickerFrame

                            $selectedPackages = @($allPackages | Where-Object { $selectedKeys.Contains((Get-PackagePickerKey -Package $_)) })
                            if ($selectedPackages.Count -eq 0)
                            {
                                $selectedPackages = @($visiblePackages[$cursor])
                            }

                            return $selectedPackages
                        }
                    }
                }
            }
            finally
            {
                if ($restoreTreatControlCAsInput)
                {
                    [Console]::TreatControlCAsInput = $previousTreatControlCAsInput
                }
            }
        }
    }

    process
    {
        $getPlatformPackageParameters = @{
            PackageManager = $PackageManager
            Name = $Name
            ExcludePackage = $ExcludePackage
            CommandRunner = $CommandRunner
        }
        if ($ExplicitOnly)
        {
            $getPlatformPackageParameters.ExplicitOnly = $true
        }

        if (-not $NonInteractive -and (Test-InteractiveWingetDescriptionEnrichmentShouldBeSkipped))
        {
            $getPlatformPackageParameters.SkipDescriptionEnrichment = $true
        }

        if (-not [String]::IsNullOrWhiteSpace($ExportPath) -and -not $CommandRunner)
        {
            Write-PackageThemeText 'Loading packages...' -ForegroundColor Cyan
        }

        if (-not [String]::IsNullOrWhiteSpace($ExportPath) -and $ShowExportProgress)
        {
            $getPlatformPackageParameters.DescriptionProgressCallback = {
                param(
                    [PSCustomObject]$Package,
                    [Int32]$Index,
                    [Int32]$Count
                )

                Clear-Host
                Write-PackageThemeText 'Loading packages...' -ForegroundColor Cyan
                Write-PackageThemeText "Package: $Index of $Count - $($Package.Name)" -ForegroundColor White
                Write-PackageThemeText 'Retrieving winget descriptions...' -ForegroundColor DarkGray
            }
        }

        $installedPackages = @(Get-PlatformPackage @getPlatformPackageParameters)

        if (-not [String]::IsNullOrWhiteSpace($ExportPath))
        {
            $exportParameters = @{
                Package = $installedPackages
                Path = $ExportPath
                Format = $ExportFormat
                DependencyMode = $ExportDependencyMode
                FilterSource = $FilterSource
            }
            if ($ShowExportProgress)
            {
                $exportParameters.ShowProgress = $true
            }
            if ($ExportCancelRequested)
            {
                $exportParameters.CancelRequested = $ExportCancelRequested
            }
            if ($CommandRunner)
            {
                $exportParameters.CommandRunner = $CommandRunner
            }

            return (Export-InstalledPlatformPackage @exportParameters)
        }

        if ($NonInteractive)
        {
            return $installedPackages
        }

        if ($installedPackages.Count -eq 0)
        {
            $hasInputFilter = $Name.Count -gt 0 -or $ExcludePackage.Count -gt 0 -or $ExplicitOnly -or -not [String]::IsNullOrWhiteSpace($FilterSource)
            $emptyMessage = if ($hasInputFilter) { 'No installed packages matched the requested filters.' } else { 'No installed packages found.' }
            Write-PackageThemeText $emptyMessage -ForegroundColor White
            return @()
        }

        $selectedPackages = @(
            Select-InstalledPackageRecords -InstalledPackages $installedPackages -KeyReader $KeyReader -PageSize $PickerPageSize -EnableSelection:$PassThru.IsPresent -SourceFilter $FilterSource -CommandRunner $CommandRunner -PackageQueryParameters $getPlatformPackageParameters -ExplicitOnly:$ExplicitOnly.IsPresent -ActionNoticeCallback $ActionNoticeCallback -ReturnToPlatformPackageManagerOnBackKey:$ReturnToPlatformPackageManagerOnBackKey -PickerMode $PickerMode
        )

        if ($PassThru)
        {
            return $selectedPackages
        }

        return @()
    }
}
