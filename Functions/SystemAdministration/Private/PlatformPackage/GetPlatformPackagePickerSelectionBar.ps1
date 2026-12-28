function GetPlatformPackagePickerSelectionBar
{
    <#
    .SYNOPSIS
        Builds a compact selection-progress bar for the platform package pickers.

    .DESCRIPTION
        Produces a single-line, at-a-glance selection indicator for the interactive
        package pickers that support multi-select (search, install, upgrade, remove, and
        installed browsing). The bar renders as a filled/empty block gauge followed by the
        selected and total counts, for example: 'Selected [########........] 4/12'.

        When at least one package is selected, the bar always shows a minimum of one filled
        cell so selection progress is visible even for large package sets.

    .PARAMETER SelectedCount
        Number of currently selected packages.

    .PARAMETER TotalCount
        Total number of selectable packages.

    .PARAMETER BarWidth
        Number of cells in the gauge. Defaults to 16.

    .PARAMETER AsFrameLine
        Returns a picker line with accent-colored filled cells, muted empty cells and
        label, and the count in the terminal's default foreground.

    .OUTPUTS
        System.String or PSCustomObject. Plain selection bar text or a picker line with color segments.
    #>
    [CmdletBinding()]
    [OutputType([String], [PSCustomObject])]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(0, 2147483647)]
        [Int32]$SelectedCount,

        [Parameter(Mandatory)]
        [ValidateRange(0, 2147483647)]
        [Int32]$TotalCount,

        [Parameter()]
        [ValidateRange(4, 64)]
        [Int32]$BarWidth = 16,

        [Parameter()]
        [Switch]$AsFrameLine
    )

    $filledChar = [String][Char]0x2588
    $emptyChar = [String][Char]0x2591

    $clampedSelected = [Math]::Min([Math]::Max(0, $SelectedCount), [Math]::Max(0, $TotalCount))

    $filledCells = if ($TotalCount -le 0)
    {
        0
    }
    else
    {
        [Int32][Math]::Round(($clampedSelected / $TotalCount) * $BarWidth)
    }

    if ($clampedSelected -gt 0 -and $filledCells -le 0)
    {
        $filledCells = 1
    }

    $filledCells = [Math]::Min([Math]::Max(0, $filledCells), $BarWidth)
    $emptyCells = $BarWidth - $filledCells

    $filledBar = $filledChar * $filledCells
    $emptyBar = $emptyChar * $emptyCells
    $countText = "$clampedSelected/$TotalCount"
    $text = "Selected [$filledBar$emptyBar] $countText"

    if ($AsFrameLine)
    {
        $segments = @(
            [PSCustomObject]@{ Text = 'Selected ['; ForegroundColor = 'DarkGray' }
            if ($filledCells -gt 0)
            {
                [PSCustomObject]@{ Text = $filledBar; ForegroundColor = 'Cyan' }
            }
            [PSCustomObject]@{ Text = "$emptyBar] "; ForegroundColor = 'DarkGray' }
            [PSCustomObject]@{ Text = $countText; ForegroundColor = $null }
        )
        return [PSCustomObject]@{ Text = $text; Segments = $segments }
    }

    return $text
}
