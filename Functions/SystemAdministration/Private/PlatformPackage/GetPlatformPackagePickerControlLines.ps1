function GetPlatformPackagePickerControlLines
{
    <#
    .SYNOPSIS
        Lays out the shortcut groups for a platform package picker.

    .PARAMETER Groups
        Ordered group names mapped to ordered dictionaries of keys and descriptions.

    .PARAMETER ContentWidth
        Character width inside the controls panel.

    .EXAMPLE
        GetPlatformPackagePickerControlLines -Groups ([ordered]@{ Screen = [ordered]@{ '?' = 'Help'; Esc = 'Exit' } }) -ContentWidth 56

    .OUTPUTS
        Line objects with plain text and colored segments.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Groups,

        [Parameter(Mandatory)]
        [Int32]$ContentWidth
    )

    # Measure keys and descriptions separately to line up the closing brackets.
    $keyWidths = @(0, 0, 0)
    $descriptionWidths = @(0, 0, 0)
    $labelWidth = 9
    foreach ($group in $Groups.GetEnumerator())
    {
        $labelWidth = [Math]::Max($labelWidth, $group.Key.Length + 2)
        $index = 0
        foreach ($shortcut in $group.Value.GetEnumerator())
        {
            $column = $index % $keyWidths.Count
            $keyWidths[$column] = [Math]::Max($keyWidths[$column], $shortcut.Key.Length + 2)
            $descriptionWidths[$column] = [Math]::Max($descriptionWidths[$column], $shortcut.Value.Length)
            $index++
        }
    }
    $columnGap = 2
    $firstKeyEnd = $labelWidth + $keyWidths[0]
    $secondKeyEnd = $firstKeyEnd + 1 + $descriptionWidths[0] + $columnGap + $keyWidths[1]
    $thirdKeyEnd = $secondKeyEnd + 1 + $descriptionWidths[1] + $columnGap + $keyWidths[2]
    $keyEnds = @($firstKeyEnd, $secondKeyEnd, $thirdKeyEnd)

    foreach ($group in $Groups.GetEnumerator())
    {
        if ($group.Value.Count -eq 0)
        {
            continue
        }

        $segments = @([PSCustomObject]@{ Text = $group.Key; ForegroundColor = 'DarkGray' })
        $lineWidth = $group.Key.Length
        $column = 0
        foreach ($shortcut in $group.Value.GetEnumerator())
        {
            $key = "[$($shortcut.Key)]"
            $description = ' ' + $shortcut.Value
            $keyEnd = $keyEnds[$column % $keyEnds.Count]
            $keyStart = $keyEnd - $key.Length
            if ($column -gt 0 -and ($column -eq $keyEnds.Count -or $keyEnd + $description.Length -gt $ContentWidth -or $keyStart -lt ($lineWidth + $columnGap)))
            {
                [PSCustomObject]@{ Text = ($segments.Text -join ''); Segments = $segments }
                $segments = @()
                $lineWidth = 0
                $column = 0
                $keyEnd = [Math]::Max($key.Length, [Math]::Min($firstKeyEnd, $ContentWidth - $description.Length))
                $keyStart = $keyEnd - $key.Length
            }

            $padding = ' ' * ($keyStart - $lineWidth)
            $segments += [PSCustomObject]@{ Text = $padding + $key; ForegroundColor = 'Cyan' }
            $segments += [PSCustomObject]@{ Text = $description; ForegroundColor = $null }
            $lineWidth = $keyEnd + $description.Length
            $column++
        }
        [PSCustomObject]@{ Text = ($segments.Text -join ''); Segments = $segments }
    }
}
