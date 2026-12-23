function GetPlatformPackagePickerTableLayout
{
    <#
    .SYNOPSIS
        Sizes a package picker table and spells out its headings where space permits.

    .PARAMETER PreferredWidths
        Ordered widths based on the contents of the package columns.

    .PARAMETER AvailableWidth
        Width available to the table, including its cursor and column separators.

    .PARAMETER LeadingColumns
        Columns before the package data, such as selection and WinGet options.

    .PARAMETER TrailingColumns
        Columns after the package data, such as the registry picker's installed status.

    .PARAMETER ShrinkInOrder
        Shrinks earlier columns down to their preferred minimum before shrinking the next column.

    .EXAMPLE
        GetPlatformPackagePickerTableLayout -PreferredWidths ([ordered]@{ Name = 12; Id = 14; Version = 8 }) -AvailableWidth 60

    .OUTPUTS
        The header, divider, and widths needed to render matching package rows.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$PreferredWidths,

        [Parameter(Mandatory)]
        [Int32]$AvailableWidth,

        [Parameter()]
        [String[]]$LeadingColumns = @(),

        [Parameter()]
        [String[]]$TrailingColumns = @(),

        [Parameter()]
        [Switch]$ShrinkInOrder
    )

    $shortHeadings = @{
        Selected = 'Sel'
        Name = 'Name'
        Id = 'Id'
        Version = 'Ver'
        Installed = 'Inst'
        Latest = 'Avail'
        Type = 'Typ'
        Source = 'Src'
        Purge = 'Purge'
        RemovePrevious = 'RmOld'
        Interactive = 'UI'
        SkipDependencies = 'NoDeps'
    }
    # Give package data priority over option headings when the spare space is limited.
    $fullHeadings = [ordered]@{
        Installed = 'Installed'
        Latest = 'Available'
        Version = 'Version'
        Type = 'Type'
        Source = 'Source'
        Interactive = 'Interactive'
        RemovePrevious = 'Remove old version'
        SkipDependencies = 'Skip dependencies'
    }
    $fixedWidths = @{ Selected = 3; Purge = 5; RemovePrevious = 5; Interactive = 3; SkipDependencies = 6; Installed = 4 }
    $widths = [ordered]@{}
    foreach ($column in $LeadingColumns)
    {
        $widths[$column] = $fixedWidths[$column]
    }
    foreach ($column in $PreferredWidths.Keys)
    {
        $widths[$column] = [Math]::Max($PreferredWidths[$column], $shortHeadings[$column].Length)
    }
    foreach ($column in $TrailingColumns)
    {
        $widths[$column] = $fixedWidths[$column]
    }

    $rowWidth = 2 + ($widths.Count - 1)
    foreach ($width in $widths.Values)
    {
        $rowWidth += $width
    }
    $remainingWidth = $AvailableWidth - $rowWidth

    $shrinkOrder = @('Id', 'Name', 'Version', 'Installed', 'Latest', 'Source', 'Type').Where({ $PreferredWidths.Contains($_) })
    $minimumWidths = @{ Name = 8; Id = 10; Version = 7; Installed = 7; Latest = 7; Type = 3; Source = 5 }
    $compactWidths = @{}
    foreach ($column in $shrinkOrder)
    {
        $compactWidths[$column] = $shortHeadings[$column].Length
    }

    foreach ($floor in $minimumWidths, $compactWidths)
    {
        # Spread further truncation across columns once they reach their preferred minimums.
        $shrinkToMinimumInOrder = $ShrinkInOrder -and $floor -eq $minimumWidths
        while ($remainingWidth -lt 0)
        {
            $spaceBeforePass = $remainingWidth
            foreach ($column in $shrinkOrder)
            {
                if ($widths[$column] -gt $floor[$column])
                {
                    $reduction = if ($shrinkToMinimumInOrder) { [Math]::Min($widths[$column] - $floor[$column], - $remainingWidth) } else { 1 }
                    $widths[$column] -= $reduction
                    $remainingWidth += $reduction
                    if ($remainingWidth -ge 0) { break }
                }
            }
            if ($remainingWidth -eq $spaceBeforePass) { break }
        }
    }

    foreach ($column in $fullHeadings.Keys)
    {
        if ($widths.Contains($column))
        {
            $extraWidth = $fullHeadings[$column].Length - $widths[$column]
            if ($extraWidth -gt 0 -and $extraWidth -le $remainingWidth)
            {
                $widths[$column] += $extraWidth
                $remainingWidth -= $extraWidth
            }
        }
    }

    $headerCells = foreach ($column in $widths.Keys)
    {
        $heading = $fullHeadings[$column]
        if (-not $heading -or $heading.Length -gt $widths[$column])
        {
            $heading = $shortHeadings[$column]
        }
        $heading.PadRight($widths[$column])
    }
    $dividerCells = foreach ($width in $widths.Values) { '-' * $width }
    $header = '  ' + ($headerCells -join ' ')

    return [PSCustomObject]@{
        AvailableWidth = $AvailableWidth
        ColumnWidths = $widths
        Header = $header
        Divider = '- ' + ($dividerCells -join ' ')
        RowWidth = $header.Length
    }
}
