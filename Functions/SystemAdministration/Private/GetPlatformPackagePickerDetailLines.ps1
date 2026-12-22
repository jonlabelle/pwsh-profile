function GetPlatformPackagePickerDetailLines
{
    <#
    .SYNOPSIS
        Formats the focused package's metadata for the picker.

    .PARAMETER Package
        The package record currently in focus.

    .PARAMETER FrameWidth
        Available character width for the details.

    .PARAMETER Mode
        Controls whether to show installed status, installed version, or the upgrade version pair.

    .PARAMETER DescriptionPending
        Displays a loading message while a description is being fetched.

    .PARAMETER CanLoadDescription
        Displays the shortcut for loading a missing description.

    .EXAMPLE
        GetPlatformPackagePickerDetailLines -Package $package -FrameWidth 80 -Mode Upgrade

    .OUTPUTS
        Line objects with plain text and colored segments.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [PSCustomObject]$Package,

        [Parameter(Mandatory)]
        [Int32]$FrameWidth,

        [Parameter()]
        [ValidateSet('Installed', 'Registry', 'Upgrade')]
        [String]$Mode = 'Installed',

        [Parameter()]
        [Switch]$DescriptionPending,

        [Parameter()]
        [Switch]$CanLoadDescription
    )

    function Split-DetailText
    {
        param([String]$Text, [Int32]$Width)

        $remaining = $Text
        while ($remaining.Length -gt $Width)
        {
            $breakAt = $remaining.LastIndexOf(' ', $Width)
            if ($breakAt -le 0)
            {
                $breakAt = $Width
            }

            $remaining.Substring(0, $breakAt)
            $remaining = $remaining.Substring($breakAt).TrimStart()
        }

        $remaining
    }

    $description = if (-not [String]::IsNullOrWhiteSpace($Package.Description))
    {
        $Package.Description
    }
    elseif ($Package.PSObject.Properties['Notes'] -and -not [String]::IsNullOrWhiteSpace($Package.Notes))
    {
        $Package.Notes
    }
    elseif ($DescriptionPending)
    {
        'Loading description...'
    }
    elseif ($CanLoadDescription)
    {
        'Press V to load'
    }
    elseif ($Package.PackageManager -eq 'winget')
    {
        'Unavailable'
    }

    if ($Mode -eq 'Registry')
    {
        $fields = [ordered]@{
            ID = $Package.Id
            Installed = if ($Package.Installed) { 'yes' } else { 'no' }
        }
    }
    else
    {
        $version = if ([String]::IsNullOrWhiteSpace($Package.InstalledVersion)) { 'n/a' } else { $Package.InstalledVersion }
        if ($Mode -eq 'Upgrade')
        {
            $latestVersion = if ([String]::IsNullOrWhiteSpace($Package.LatestVersion)) { 'n/a' } else { $Package.LatestVersion }
            $version = '{0} {1} {2}' -f $version, ([Char]0x2192), $latestVersion
        }

        $fields = [ordered]@{
            Version = $version
            ID = $Package.Id
        }
    }
    $leadingLabels = @($fields.Keys)
    $fields['Source'] = $Package.Source
    $fields['Publisher'] = $Package.Publisher
    $fields['Description'] = $description
    foreach ($label in @($fields.Keys))
    {
        $value = ([String]$fields[$label] -replace '\s+', ' ').Trim()
        $fields[$label] = if ($value) { $value } else { 'n/a' }
    }

    $indent = '  '
    $labelWidth = 'Description'.Length + 2
    $valueColumn = $indent.Length + $labelWidth
    $secondaryLabelWidth = 'Publisher'.Length + 2
    $secondaryColumn = [Math]::Max(39, $valueColumn + [Math]::Max($fields[$leadingLabels[0]].Length, $fields[$leadingLabels[1]].Length) + 4)
    $pairedMetadata = $secondaryColumn + $secondaryLabelWidth + [Math]::Max($fields.Source.Length, $fields.Publisher.Length) -le $FrameWidth
    $pairedLabels = @{}
    $pairedLabels[$leadingLabels[0]] = 'Source'
    $pairedLabels[$leadingLabels[1]] = 'Publisher'

    [PSCustomObject]@{ Text = "$([Char]0x25C7) PACKAGE DETAILS"; ForegroundColor = 'Cyan' }
    $packageName = ($Package.Name -replace '\s+', ' ').Trim()
    foreach ($nameLine in (Split-DetailText -Text $packageName -Width ($FrameWidth - $indent.Length)))
    {
        $indent + $nameLine
    }

    foreach ($field in $fields.GetEnumerator())
    {
        if ($pairedMetadata -and $field.Key -in 'Source', 'Publisher')
        {
            continue
        }

        $labelText = $indent + $field.Key.PadRight($labelWidth)
        $secondaryLabel = if ($pairedMetadata) { $pairedLabels[$field.Key] }
        foreach ($valueLine in (Split-DetailText -Text $field.Value -Width ($FrameWidth - $valueColumn)))
        {
            $segments = @(
                [PSCustomObject]@{ Text = $labelText; ForegroundColor = 'DarkGray' }
                [PSCustomObject]@{ Text = $valueLine; ForegroundColor = $null }
            )
            if ($secondaryLabel)
            {
                $gutter = ' ' * ($secondaryColumn - $valueColumn - $valueLine.Length)
                $segments += [PSCustomObject]@{ Text = $gutter + $secondaryLabel.PadRight($secondaryLabelWidth); ForegroundColor = 'DarkGray' }
                $segments += [PSCustomObject]@{ Text = $fields[$secondaryLabel]; ForegroundColor = $null }
            }

            [PSCustomObject]@{ Text = ($segments.Text -join ''); Segments = $segments }
            $labelText = ' ' * $valueColumn
        }
    }
}
