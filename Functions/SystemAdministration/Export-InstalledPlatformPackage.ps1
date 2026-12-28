if (-not (Test-Path -LiteralPath 'Function:\Get-PlatformPackageSourceCompletion'))
{
    . (Join-Path -Path (
            Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'Private') -ChildPath 'PlatformPackage'
        ) -ChildPath 'GetPlatformPackageSourceCompletion.ps1')
}

function Export-InstalledPlatformPackage
{
    <#
    .SYNOPSIS
        Exports installed platform package records to JSON or CSV.

    .DESCRIPTION
        Writes normalized package records to a JSON or CSV file. With no package input,
        queries installed packages with Get-PlatformPackage. Package records can also be
        piped from Get-PlatformPackage or supplied through -Package. The export format is
        inferred from the file extension by default, or can be supplied explicitly with
        -Format. Each record includes an InstallCommand for supported package managers
        when the package has a usable name or identifier.

        Use -DependencyMode DependsOn to include direct dependency relationships, or
        -DependencyMode Both to include direct and reverse dependency relationships where
        the selected package manager supports them. winget does not expose reverse
        dependency metadata, so Both is rejected for winget package records. Homebrew
        reverse relationships are limited to installed dependents so the export reflects
        the local package graph without evaluating the entire trusted formula catalog.

    .PARAMETER Package
        Installed package records to export. Objects returned by Get-PlatformPackage or
        Show-InstalledPlatformPackage can be piped directly into this function. If omitted
        without pipeline input, installed packages are queried automatically.

    .PARAMETER Path
        Output file path. .json and .csv extensions are inferred when -Format is Auto.

    .PARAMETER Format
        Export format. Auto infers the format from the output path extension.

    .PARAMETER FilterSource
        Exports only packages whose Source matches this value (case insensitive).

    .PARAMETER DependencyMode
        Dependency relationships to include. None exports package records only. DependsOn
        includes direct dependencies. Both includes direct dependencies and packages that
        require each exported package. Homebrew reverse relationships include installed
        dependents only. winget supports only None and DependsOn.

    .PARAMETER ShowProgress
        Writes progress while dependency relationships are resolved.

    .EXAMPLE
        PS > Get-PlatformPackage | Export-InstalledPlatformPackage -Path ./packages.json

        Exports installed packages to JSON.

    .EXAMPLE
        PS > Get-PlatformPackage -Name 'git' | Export-InstalledPlatformPackage -Path ./git.csv -DependencyMode Both

        Exports the matching package to CSV with direct and reverse dependency
        relationships.

    .EXAMPLE
        PS > Get-PlatformPackage | Export-InstalledPlatformPackage -Path ./packages -Format Csv

        Exports installed packages to CSV when the path does not have a .csv extension.

    .EXAMPLE
        PS > Get-PlatformPackage | Export-InstalledPlatformPackage -Path ./casks.json -FilterSource homebrew/cask

        Exports only installed Homebrew casks.

    .EXAMPLE
        PS > Export-InstalledPlatformPackage -Path ./winget.json -FilterSource winget

        Queries installed packages and exports only those from the winget source.

    .OUTPUTS
        System.Management.Automation.PSCustomObject

    .NOTES
        Author: Jon LaBelle
        License: MIT
        Source: https://github.com/jonlabelle/pwsh-profile/blob/main/Functions/SystemAdministration/Export-InstalledPlatformPackage.ps1

    .LINK
        https://github.com/jonlabelle/pwsh-profile/blob/main/Functions/SystemAdministration/Export-InstalledPlatformPackage.ps1
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Position = 0, ValueFromPipeline)]
        [PSCustomObject[]]$Package = @(),

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [String]$Path,

        [Parameter()]
        [ValidateSet('Auto', 'Json', 'Csv')]
        [String]$Format = 'Auto',

        [Parameter()]
        [ArgumentCompleter({
                Get-PlatformPackageSourceCompletion -WordToComplete $args[2] -BoundParameters $args[4]
            })]
        [String]$FilterSource = '',

        [Parameter()]
        [ValidateSet('None', 'DependsOn', 'Both')]
        [String]$DependencyMode = 'None',

        [Parameter(DontShow = $true)]
        [ScriptBlock]$CommandRunner,

        [Parameter(DontShow = $true)]
        [ScriptBlock]$CancelRequested,

        [Parameter(DontShow = $true)]
        [Switch]$ShowProgress
    )

    begin
    {
        $packageRecords = New-Object 'System.Collections.Generic.List[PSCustomObject]'
        $discoverInstalledPackages = -not $MyInvocation.ExpectingInput -and -not $PSBoundParameters.ContainsKey('Package')

        $packageThemeEscape = [String][Char]27
        $packageThemeAccent = $packageThemeEscape + '[38;5;37m'
        $packageThemeMuted = $packageThemeEscape + '[38;5;244m'
        $packageThemeWarning = $packageThemeEscape + '[33m'
        $packageThemeCritical = $packageThemeEscape + '[91m'
        $packageThemeReset = $packageThemeEscape + '[0m'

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

        function Get-ExportDependencyPathIfNeeded
        {
            param(
                [Parameter(Mandatory)]
                [String]$FunctionName,

                [Parameter(Mandatory)]
                [String]$RelativePath
            )

            if (Test-Path -LiteralPath "Function:\$FunctionName")
            {
                return $null
            }

            $dependencyPath = Join-Path -Path $PSScriptRoot -ChildPath $RelativePath
            $dependencyPath = [System.IO.Path]::GetFullPath($dependencyPath)
            if (Test-Path -Path $dependencyPath -PathType Leaf)
            {
                return $dependencyPath
            }

            throw "Required function '$FunctionName' could not be found. Expected location: $dependencyPath"
        }

        function Get-PackageExportFormatFromPath
        {
            param(
                [Parameter(Mandatory)]
                [String]$ExportPath
            )

            $extension = [System.IO.Path]::GetExtension($ExportPath)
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

        function Resolve-PackageExportFormat
        {
            param(
                [Parameter(Mandatory)]
                [String]$ExportPath,

                [Parameter(Mandatory)]
                [ValidateSet('Auto', 'Json', 'Csv')]
                [String]$RequestedFormat
            )

            if ($RequestedFormat -ne 'Auto')
            {
                return $RequestedFormat
            }

            $inferredFormat = Get-PackageExportFormatFromPath -ExportPath $ExportPath
            if (-not [String]::IsNullOrWhiteSpace($inferredFormat))
            {
                return $inferredFormat
            }

            throw "Export format could not be inferred from '$ExportPath'. Use -Format Json or -Format Csv."
        }

        function Resolve-PackageExportPath
        {
            param(
                [Parameter(Mandatory)]
                [String]$ExportPath
            )

            $expandedPath = $ExportPath.Trim()
            # Expand %VARIABLE% style (Windows environment variables)
            $expandedPath = [System.Environment]::ExpandEnvironmentVariables($expandedPath)
            # Expand $HOME (PowerShell home variable, case-insensitive)
            $homeMatches = [System.Text.RegularExpressions.Regex]::Matches($expandedPath, '(?i)\$HOME')
            if ($homeMatches.Count -gt 0)
            {
                $homeDir = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::UserProfile)
                for ($i = $homeMatches.Count - 1; $i -ge 0; $i--)
                {
                    $homeMatch = $homeMatches[$i]
                    $expandedPath = $expandedPath.Remove($homeMatch.Index, $homeMatch.Length).Insert($homeMatch.Index, $homeDir)
                }
            }
            # Expand $env:VARNAME style
            $envVarMatches = [System.Text.RegularExpressions.Regex]::Matches($expandedPath, '(?i)\$env:([A-Za-z_][A-Za-z0-9_]*)')
            for ($i = $envVarMatches.Count - 1; $i -ge 0; $i--)
            {
                $envVarMatch = $envVarMatches[$i]
                $varValue = [System.Environment]::GetEnvironmentVariable($envVarMatch.Groups[1].Value)
                if ($null -ne $varValue)
                {
                    $expandedPath = $expandedPath.Remove($envVarMatch.Index, $envVarMatch.Length).Insert($envVarMatch.Index, $varValue)
                }
            }
            try
            {
                $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($expandedPath)
            }
            catch
            {
                throw "Invalid export path '$ExportPath': $($_.Exception.Message)"
            }

            if (Test-Path -LiteralPath $resolvedPath -PathType Container)
            {
                throw "Export path points to a directory: $resolvedPath"
            }

            $parentPath = Split-Path -Path $resolvedPath -Parent
            if (-not [String]::IsNullOrWhiteSpace($parentPath) -and -not (Test-Path -LiteralPath $parentPath -PathType Container))
            {
                throw "Export directory does not exist: $parentPath"
            }

            if (-not [String]::IsNullOrWhiteSpace($parentPath))
            {
                $probeFile = Join-Path -Path $parentPath -ChildPath ([System.IO.Path]::GetRandomFileName())
                try
                {
                    [System.IO.File]::Create($probeFile).Dispose()
                }
                catch
                {
                    throw "Export directory is not writable: $parentPath ($($_.Exception.Message))"
                }
                finally
                {
                    if (Test-Path -LiteralPath $probeFile)
                    {
                        Remove-Item -LiteralPath $probeFile -Force -ErrorAction SilentlyContinue
                    }
                }
            }

            return $resolvedPath
        }

        function Test-PackageExportCancelRequested
        {
            if ($CancelRequested)
            {
                return [Bool](& $CancelRequested)
            }

            return $false
        }

        function Write-PackageExportProgress
        {
            param(
                [Parameter(Mandatory)]
                [PSCustomObject]$PackageRecord,

                [Parameter()]
                [Int32]$PackageIndex = 0,

                [Parameter()]
                [Int32]$PackageCount = 0,

                [Parameter()]
                [String]$Direction = '',

                [Parameter()]
                [String]$ExportPath = ''
            )

            if (-not $ShowProgress)
            {
                return
            }

            Clear-Host
            Write-PackageThemeText 'Exporting installed packages...' -ForegroundColor Cyan
            if ($PackageCount -gt 0 -and $PackageIndex -gt 0)
            {
                Write-PackageThemeText "Package: $PackageIndex of $PackageCount - $($PackageRecord.Name)" -ForegroundColor White
            }
            else
            {
                Write-PackageThemeText "Package: $($PackageRecord.Name)" -ForegroundColor White
            }

            if (-not [String]::IsNullOrWhiteSpace($Direction))
            {
                Write-PackageThemeText "Resolving: $Direction" -ForegroundColor DarkGray
            }

            if (-not [String]::IsNullOrWhiteSpace($ExportPath))
            {
                Write-PackageThemeText 'File: ' -NoNewline -ForegroundColor DarkGray
                Write-PackageThemeText $ExportPath
            }

            Write-PackageThemeText ''
            if ($CancelRequested)
            {
                Write-PackageThemeText '   [Esc]' -NoNewline -ForegroundColor Cyan
                Write-PackageThemeText ' Cancel between dependency lookups' -ForegroundColor DarkGray
            }
            Write-PackageThemeText '[Ctrl+C]' -NoNewline -ForegroundColor Cyan
            Write-PackageThemeText ' Stop the current lookup' -ForegroundColor DarkGray
        }

        function Get-PackageExportDependencyData
        {
            param(
                [Parameter(Mandatory)]
                [PSCustomObject]$PackageRecord,

                [Parameter(Mandatory)]
                [ValidateSet('DependsOn', 'Both')]
                [String]$RequestedDependencyMode,

                [Parameter()]
                [Int32]$PackageIndex = 0,

                [Parameter()]
                [Int32]$PackageCount = 0,

                [Parameter()]
                [String]$ExportPath = ''
            )

            $dependencyRecords = @()
            $dependencyErrors = @()
            $directions = if ($RequestedDependencyMode -eq 'Both') { @('DependsOn', 'RequiredBy') } else { @('DependsOn') }

            foreach ($direction in $directions)
            {
                if (Test-PackageExportCancelRequested)
                {
                    throw [System.OperationCanceledException]::new('Export canceled.')
                }

                Write-PackageExportProgress -PackageRecord $PackageRecord -PackageIndex $PackageIndex -PackageCount $PackageCount -Direction $direction -ExportPath $ExportPath

                $parameters = @{
                    Package = @($PackageRecord)
                    Direction = $direction
                    PackageManager = $PackageRecord.PackageManager
                }
                if ($direction -eq 'RequiredBy' -and $PackageRecord.PackageManager -eq 'brew')
                {
                    $parameters.InstalledOnly = $true
                }
                if ($CommandRunner)
                {
                    $parameters.CommandRunner = $CommandRunner
                }

                try
                {
                    foreach ($dependencyRecord in @(Get-PlatformPackageDependency @parameters))
                    {
                        $dependencyRecords += [PSCustomObject]@{
                            Direction = $dependencyRecord.Direction
                            Relationship = $dependencyRecord.Relationship
                            RelatedPackage = $dependencyRecord.RelatedPackage
                            DependencyType = $dependencyRecord.DependencyType
                            Installed = $dependencyRecord.Installed
                            Notes = $dependencyRecord.Notes
                        }
                    }
                }
                catch
                {
                    if ($_.Exception -is [System.OperationCanceledException])
                    {
                        throw
                    }

                    $dependencyErrors += "$direction`: $($_.Exception.Message)"
                }

                if (Test-PackageExportCancelRequested)
                {
                    throw [System.OperationCanceledException]::new('Export canceled.')
                }
            }

            return [PSCustomObject]@{
                Records = @($dependencyRecords)
                Error = ($dependencyErrors -join '; ')
            }
        }

        function Format-PackageInstallArgument
        {
            param(
                [Parameter(Mandatory)]
                [String]$Value,

                [Parameter(Mandatory)]
                [ValidateSet('PowerShell', 'Posix')]
                [String]$Shell
            )

            $argument = $Value.Trim()
            if ($argument -match '^[A-Za-z0-9_./:@+-]+$')
            {
                return $argument
            }

            $quote = [String][Char]39
            if ($Shell -eq 'PowerShell')
            {
                return $quote + $argument.Replace($quote, $quote + $quote) + $quote
            }

            $escapedQuote = $quote + [Char]92 + $quote + $quote
            return $quote + $argument.Replace($quote, $escapedQuote) + $quote
        }

        function Get-PackageExportInstallCommand
        {
            param(
                [Parameter(Mandatory)]
                [PSCustomObject]$PackageRecord
            )

            $managerName = "$($PackageRecord.PackageManager)".Trim().ToLowerInvariant()
            $packageName = "$($PackageRecord.Name)".Trim()
            $packageId = "$($PackageRecord.Id)".Trim()

            switch ($managerName)
            {
                'winget'
                {
                    if ([String]::IsNullOrWhiteSpace($packageId)) { return '' }
                    $idArgument = Format-PackageInstallArgument -Value $packageId -Shell PowerShell
                    $command = "winget install --id $idArgument --exact"
                    $source = "$($PackageRecord.Source)".Trim()
                    if (-not [String]::IsNullOrWhiteSpace($source))
                    {
                        $sourceArgument = Format-PackageInstallArgument -Value $source -Shell PowerShell
                        $command += " --source $sourceArgument"
                    }
                    return $command
                }
                'brew'
                {
                    if ([String]::IsNullOrWhiteSpace($packageName)) { return '' }
                    $nameArgument = Format-PackageInstallArgument -Value $packageName -Shell Posix
                    if ($PackageRecord.Type -eq 'Cask')
                    {
                        return "brew install --cask $nameArgument"
                    }
                    return "brew install $nameArgument"
                }
                'apt'
                {
                    if ([String]::IsNullOrWhiteSpace($packageName)) { return '' }
                    $nameArgument = Format-PackageInstallArgument -Value $packageName -Shell Posix
                    return "apt install $nameArgument"
                }
                'apk'
                {
                    if ([String]::IsNullOrWhiteSpace($packageName)) { return '' }
                    $packageArgument = $packageName
                    $requestedConstraint = "$($PackageRecord.RequestedConstraint)".Trim()
                    if (-not [String]::IsNullOrWhiteSpace($requestedConstraint) -and
                        $requestedConstraint -match "^$([Regex]::Escape($packageName))(?=@|[<>=~]|$)")
                    {
                        $packageArgument = $requestedConstraint
                    }
                    $formattedArgument = Format-PackageInstallArgument -Value $packageArgument -Shell Posix
                    return "apk add $formattedArgument"
                }
                default { return '' }
            }
        }

        function ConvertTo-PackageExportRecord
        {
            param(
                [Parameter(Mandatory)]
                [PSCustomObject]$PackageRecord,

                [Parameter(Mandatory)]
                [ValidateSet('Json', 'Csv')]
                [String]$ResolvedFormat,

                [Parameter()]
                [ValidateSet('None', 'DependsOn', 'Both')]
                [String]$RequestedDependencyMode = 'None',

                [Parameter()]
                [Int32]$PackageIndex = 0,

                [Parameter()]
                [Int32]$PackageCount = 0,

                [Parameter()]
                [String]$ExportPath = ''
            )

            $dependencyRecords = @()
            $dependencyLookupError = ''
            if ($RequestedDependencyMode -ne 'None')
            {
                $dependencyData = Get-PackageExportDependencyData -PackageRecord $PackageRecord -RequestedDependencyMode $RequestedDependencyMode -PackageIndex $PackageIndex -PackageCount $PackageCount -ExportPath $ExportPath
                $dependencyRecords = @($dependencyData.Records)
                $dependencyLookupError = "$($dependencyData.Error)"
            }

            $baseRecord = [Ordered]@{
                Name = $PackageRecord.Name
                Id = $PackageRecord.Id
                PackageManager = $PackageRecord.PackageManager
                PackageManagerDisplayName = $PackageRecord.PackageManagerDisplayName
                InstallCommand = Get-PackageExportInstallCommand -PackageRecord $PackageRecord
                Type = $PackageRecord.Type
                InstalledVersion = $PackageRecord.InstalledVersion
                Source = $PackageRecord.Source
                Publisher = $PackageRecord.Publisher
                Description = $PackageRecord.Description
                Notes = $PackageRecord.Notes
            }

            if ($PackageRecord.PSObject.Properties['RequestedConstraint'])
            {
                $baseRecord['RequestedConstraint'] = $PackageRecord.RequestedConstraint
            }

            if ($ResolvedFormat -eq 'Csv')
            {
                $baseRecord['DependsOn'] = (($dependencyRecords | Where-Object { $_.Direction -eq 'DependsOn' } | ForEach-Object { $_.RelatedPackage }) -join '; ')
                $baseRecord['RequiredBy'] = (($dependencyRecords | Where-Object { $_.Direction -eq 'RequiredBy' } | ForEach-Object { $_.RelatedPackage }) -join '; ')
                $baseRecord['DependencyLookupError'] = $dependencyLookupError
                return [PSCustomObject]$baseRecord
            }

            $baseRecord['Dependencies'] = @($dependencyRecords)
            $baseRecord['DependencyLookupError'] = $dependencyLookupError
            return [PSCustomObject]$baseRecord
        }
    }

    process
    {
        foreach ($packageRecord in @($Package | Where-Object { $null -ne $_ }))
        {
            if (-not [String]::IsNullOrWhiteSpace($FilterSource) -and "$($packageRecord.Source)".Trim() -ine $FilterSource.Trim())
            {
                continue
            }
            $packageRecords.Add($packageRecord)
        }
    }

    end
    {
        if ($discoverInstalledPackages)
        {
            $getPlatformPackagePath = Get-ExportDependencyPathIfNeeded -FunctionName 'Get-PlatformPackage' -RelativePath 'Get-PlatformPackage.ps1'
            if ($getPlatformPackagePath)
            {
                . $getPlatformPackagePath
            }

            $queryParameters = @{}
            if ($CommandRunner)
            {
                $queryParameters.CommandRunner = $CommandRunner
            }

            foreach ($packageRecord in @(Get-PlatformPackage @queryParameters))
            {
                if ($null -eq $packageRecord -or
                    (-not [String]::IsNullOrWhiteSpace($FilterSource) -and "$($packageRecord.Source)".Trim() -ine $FilterSource.Trim()))
                {
                    continue
                }
                $packageRecords.Add($packageRecord)
            }
        }

        if ($packageRecords.Count -eq 0)
        {
            if (-not [String]::IsNullOrWhiteSpace($FilterSource))
            {
                throw "No packages matched FilterSource '$FilterSource'."
            }
            throw 'No packages are available for the current scope'
        }

        if ($DependencyMode -eq 'Both' -and @($packageRecords | Where-Object { $_.PackageManager -eq 'winget' }).Count -gt 0)
        {
            throw "Value 'Both' for parameter -DependencyMode is not supported by package manager 'winget'. winget supports only 'None' and 'DependsOn' because it does not expose reverse dependency metadata."
        }

        $resolvedPath = Resolve-PackageExportPath -ExportPath $Path
        $resolvedFormat = Resolve-PackageExportFormat -ExportPath $resolvedPath -RequestedFormat $Format

        if ($DependencyMode -ne 'None')
        {
            $dependencyPath = Get-ExportDependencyPathIfNeeded -FunctionName 'Get-PlatformPackageDependency' -RelativePath 'Get-PlatformPackageDependency.ps1'
            if (-not [String]::IsNullOrWhiteSpace($dependencyPath))
            {
                try
                {
                    . $dependencyPath
                }
                catch
                {
                    throw "Failed to load required dependency 'Get-PlatformPackageDependency' from '$dependencyPath': $($_.Exception.Message)"
                }
            }
        }

        $exportRecords = New-Object 'System.Collections.Generic.List[PSCustomObject]'
        for ($packageIndex = 0; $packageIndex -lt $packageRecords.Count; $packageIndex++)
        {
            if (Test-PackageExportCancelRequested)
            {
                throw [System.OperationCanceledException]::new('Export canceled.')
            }

            $packageRecord = $packageRecords[$packageIndex]
            if ($DependencyMode -eq 'None')
            {
                Write-PackageExportProgress -PackageRecord $packageRecord -PackageIndex ($packageIndex + 1) -PackageCount $packageRecords.Count -ExportPath $resolvedPath
            }
            $exportRecords.Add((ConvertTo-PackageExportRecord -PackageRecord $packageRecord -ResolvedFormat $resolvedFormat -RequestedDependencyMode $DependencyMode -PackageIndex ($packageIndex + 1) -PackageCount $packageRecords.Count -ExportPath $resolvedPath))
        }

        switch ($resolvedFormat)
        {
            'Json'
            {
                $jsonText = ConvertTo-Json -InputObject @($exportRecords) -Depth 8
                Set-Content -LiteralPath $resolvedPath -Value $jsonText -Encoding UTF8
            }
            'Csv'
            {
                $exportRecords | Export-Csv -LiteralPath $resolvedPath -NoTypeInformation -Encoding UTF8
            }
        }

        return [PSCustomObject]@{
            PSTypeName = 'InstalledPlatformPackage.ExportResult'
            Path = $resolvedPath
            Format = $resolvedFormat.ToUpperInvariant()
            Count = $exportRecords.Count
            DependencyMode = $DependencyMode
            IncludeDependencies = $DependencyMode -ne 'None'
        }
    }
}
