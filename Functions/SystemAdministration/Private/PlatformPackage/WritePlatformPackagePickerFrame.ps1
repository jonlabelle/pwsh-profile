foreach ($pickerHelper in 'ConvertToPlatformPackagePickerLayout', 'GetPlatformPackagePickerControlLines', 'GetPlatformPackagePickerDetailLines', 'GetPlatformPackagePickerEmptyState', 'GetPlatformPackagePickerSelectedPackages', 'GetPlatformPackagePickerTableLayout', 'TestPlatformPackagePickerAllSelected', 'WritePlatformPackageConsoleFrame')
{
    if (-not (Test-Path -LiteralPath "Function:\$pickerHelper"))
    {
        . (Join-Path -Path $PSScriptRoot -ChildPath "$pickerHelper.ps1")
    }
}

function WritePlatformPackagePickerFrame
{
    <#
    .SYNOPSIS
        Measures or draws the package picker's framed terminal layout.

    .DESCRIPTION
        Formats the details and controls at the current console width. Draws in place
        when the host supports it and falls back to clearing and writing the frame.

    .EXAMPLE
        WritePlatformPackagePickerFrame -HeaderLines 'Packages' -BodyLines 'No matches' -FrameWidth 80 -RenderState $state

    .OUTPUTS
        Frame width and line count when MeasureOnly is set.
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [Object[]]$HeaderLines = @(),

        [Parameter()]
        [Object[]]$BodyLines = @(),

        [Parameter()]
        [Object[]]$AfterDetailsLines = @(),

        [Parameter()]
        [String]$EmptyStateHint = '',

        [Parameter()]
        [System.Collections.IDictionary]$ControlGroups = @{},

        [Parameter()]
        [PSCustomObject]$Package,

        [Parameter()]
        [ValidateSet('Installed', 'Registry', 'Upgrade')]
        [String]$DetailMode = 'Installed',

        [Parameter()]
        [Switch]$DescriptionPending,

        [Parameter()]
        [Switch]$CanLoadDescription,

        [Parameter(Mandatory)]
        [Int32]$FrameWidth,

        [Parameter()]
        [Int32]$ConsoleWidth,

        [Parameter(Mandatory)]
        [Hashtable]$RenderState,

        [Parameter()]
        [Switch]$MeasureOnly
    )

    if ($ConsoleWidth -gt 0)
    {
        $RenderState.ConsoleBufferWidth = $ConsoleWidth
        $FrameWidth = [Math]::Max(40, $ConsoleWidth - 1)
    }

    if ($null -ne $Package)
    {
        if ($BodyLines.Count -gt 0)
        {
            $BodyLines += ''
        }
        $BodyLines += @(GetPlatformPackagePickerDetailLines -Package $Package -FrameWidth $FrameWidth -Mode $DetailMode -DescriptionPending:$DescriptionPending -CanLoadDescription:$CanLoadDescription)
    }
    elseif ($EmptyStateHint)
    {
        $BodyLines += @(GetPlatformPackagePickerEmptyState -Message 'No matching packages' -Hint $EmptyStateHint -FrameWidth $FrameWidth)
    }
    $footerLines = @(GetPlatformPackagePickerControlLines -Groups $ControlGroups -ContentWidth ($FrameWidth - 4))
    $minimumLineCount = if ($MeasureOnly -or -not $RenderState.UseInPlaceRedraw) { 0 } else { $RenderState.RenderedLineCount }
    $layoutParameters = @{
        HeaderLines = $HeaderLines
        BodyLines = $BodyLines + $AfterDetailsLines
        FooterLines = $footerLines
        FrameWidth = $FrameWidth
        MinimumLineCount = $minimumLineCount
        AllowWidthExpansion = -not $RenderState.UseInPlaceRedraw -and [Console]::IsOutputRedirected
    }
    $outputLines = @(ConvertToPlatformPackagePickerLayout @layoutParameters)
    $FrameWidth = $outputLines[0].Text.Length
    $contentWidth = $FrameWidth - 4

    if ($MeasureOnly)
    {
        return [PSCustomObject]@{
            FrameWidth = $FrameWidth
            LineCount = $outputLines.Count
        }
    }

    $escape = [String][Char]27
    $accent = $escape + '[38;5;37m'
    $muted = $escape + '[38;5;244m'
    $warning = $escape + '[33m'
    $critical = $escape + '[91m'
    $reset = $escape + '[0m'
    $vertical = [String][Char]0x2502

    function Get-SegmentColor
    {
        param([Object]$ForegroundColor)

        switch ([String]$ForegroundColor)
        {
            { $_ -in 'Green', 'DarkGreen', 'Cyan', 'DarkCyan' } { $accent; break }
            { $_ -in 'Gray', 'DarkGray' } { $muted; break }
            { $_ -in 'Yellow', 'DarkYellow' } { $warning; break }
            { $_ -in 'Red', 'DarkRed' } { $critical; break }
        }
    }

    if ($RenderState.UseInPlaceRedraw)
    {
        try
        {
            $styledLines = foreach ($line in $outputLines)
            {
                if ($line.Kind -eq 'Border')
                {
                    "$accent$($line.Text)$reset"
                    continue
                }

                $segments = if ($line.Segments.Count -gt 0) { $line.Segments } else { $line }
                $styledSegments = foreach ($segment in $segments)
                {
                    $color = Get-SegmentColor -ForegroundColor $segment.ForegroundColor
                    if ($color) { "$color$($segment.Text)$reset" } else { $segment.Text }
                }
                $isPanel = $line.Kind -eq 'Panel'
                $lineWidth = if ($isPanel) { $contentWidth } else { $FrameWidth }
                $lineText = ($styledSegments -join '') + (' ' * ($lineWidth - $line.Text.Length))
                if ($isPanel)
                {
                    $lineText = "$accent$vertical $reset$lineText$accent $vertical$reset"
                }
                $lineText
            }
            WritePlatformPackageConsoleFrame -Text ($styledLines -join "`r`n")

            $RenderState.RenderedLineCount = $outputLines.Count
            if ($RenderState.ConsoleWindowHeight -gt 0)
            {
                # Taller frames can scroll. Only the visible rows need to be overwritten on the next draw.
                $RenderState.RenderedLineCount = [Math]::Min($RenderState.RenderedLineCount, $RenderState.ConsoleWindowHeight)
            }
            return
        }
        catch
        {
            $RenderState.UseInPlaceRedraw = $false
            Write-Verbose "Unable to redraw the package picker in place: $($_.Exception.Message)"
        }
    }

    try
    {
        Clear-Host
    }
    catch
    {
        Write-Verbose "Unable to clear the package picker host view: $($_.Exception.Message)"
    }

    foreach ($line in $outputLines)
    {
        if ($line.Kind -eq 'Border')
        {
            Write-Host -Object @($accent, $line.Text, $reset) -Separator ''
            continue
        }

        $isPanel = $line.Kind -eq 'Panel'
        if ($isPanel)
        {
            Write-Host -Object @($accent, "$vertical ", $reset) -Separator '' -NoNewline
        }

        $segments = @(if ($line.Segments.Count -gt 0) { $line.Segments } else { $line })
        for ($segmentIndex = 0; $segmentIndex -lt $segments.Count; $segmentIndex++)
        {
            $segment = $segments[$segmentIndex]
            $color = Get-SegmentColor -ForegroundColor $segment.ForegroundColor
            $noNewline = $isPanel -or $segmentIndex -lt ($segments.Count - 1)
            if ($color)
            {
                Write-Host -Object @($color, $segment.Text, $reset) -Separator '' -NoNewline:$noNewline
            }
            else
            {
                Write-Host $segment.Text -NoNewline:$noNewline
            }
        }

        if ($isPanel)
        {
            Write-Host (' ' * ($contentWidth - $line.Text.Length)) -NoNewline
            Write-Host -Object @($accent, " $vertical", $reset) -Separator ''
        }
    }
}

function GetPlatformPackagePickerFieldLine
{
    param(
        [String]$Label,
        [String]$Value
    )

    $labelText = "${Label}: "
    return [PSCustomObject]@{
        Text = $labelText + $Value
        Segments = @(
            [PSCustomObject]@{ Text = $labelText; ForegroundColor = 'DarkGray' }
            [PSCustomObject]@{ Text = $Value; ForegroundColor = $null }
        )
    }
}

function WritePlatformPackagePickerFilter
{
    <#
    .SYNOPSIS
        Draws the package name filter with the standard picker controls.
    #>
    param(
        [String]$Title,
        [String]$Value,
        [Int32]$FrameWidth,
        [Int32]$ConsoleWidth,
        [Hashtable]$RenderState
    )

    $filterFrame = @{
        HeaderLines = @(
            [PSCustomObject]@{ Text = $Title; ForegroundColor = 'Cyan' }
            [PSCustomObject]@{ Text = 'Match a package name or ID.'; ForegroundColor = 'DarkGray' }
        )
        BodyLines = @(
            [PSCustomObject]@{ Text = "$([Char]0x25BE) FILTER"; ForegroundColor = 'Cyan' }
            "Current filter: $Value"
        )
        ControlGroups = [ordered]@{
            Filter = [ordered]@{ Enter = 'Apply filter'; Backspace = 'Delete character'; 'Ctrl+U' = 'Clear text' }
            Screen = [ordered]@{ Esc = 'Cancel' }
        }
        FrameWidth = $FrameWidth
        ConsoleWidth = $ConsoleWidth
        RenderState = $RenderState
    }
    WritePlatformPackagePickerFrame @filterFrame
}

function ReadPlatformPackagePickerFilter
{
    <#
    .SYNOPSIS
        Edits a package picker name filter using the current picker frame.
    #>
    param(
        [String]$Title,
        [String]$CurrentFilter,
        [Int32]$FrameWidth,
        [Int32]$ConsoleWidth,
        [Hashtable]$RenderState,
        [ScriptBlock]$ReadKey
    )

    $workingFilter = $CurrentFilter
    while ($true)
    {
        if ($RenderState.ConsoleBufferWidth -gt 0)
        {
            $ConsoleWidth = $RenderState.ConsoleBufferWidth
        }
        WritePlatformPackagePickerFilter -Title $Title -Value $workingFilter -FrameWidth $FrameWidth -ConsoleWidth $ConsoleWidth -RenderState $RenderState

        $key = & $ReadKey
        if ($null -eq $key)
        {
            continue
        }

        $isControlC = $key.KeyChar -eq [Char]3 -or
        ($key.Key -eq [ConsoleKey]::C -and ($key.Modifiers -band [ConsoleModifiers]::Control))
        if ($key.Key -eq [ConsoleKey]::Escape -or $isControlC)
        {
            return [PSCustomObject]@{ Applied = $false; Value = $CurrentFilter }
        }

        if ($key.Key -eq [ConsoleKey]::Enter)
        {
            return [PSCustomObject]@{ Applied = $true; Value = $workingFilter.Trim() }
        }

        if ($key.Key -eq [ConsoleKey]::Backspace)
        {
            if ($workingFilter.Length -gt 0)
            {
                $workingFilter = $workingFilter.Substring(0, $workingFilter.Length - 1)
            }
        }
        elseif ($key.Key -eq [ConsoleKey]::U -and ($key.Modifiers -band [ConsoleModifiers]::Control))
        {
            $workingFilter = ''
        }
        elseif (-not [Char]::IsControl($key.KeyChar))
        {
            $workingFilter += $key.KeyChar
        }
    }
}
