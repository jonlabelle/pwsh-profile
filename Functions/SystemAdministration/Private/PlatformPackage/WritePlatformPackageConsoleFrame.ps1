function WritePlatformPackageConsoleFrame
{
    <#
    .SYNOPSIS
        Writes a platform package frame from the top of the visible console window.
    #>
    param(
        [Parameter(Mandatory)]
        [String]$Text
    )

    [Console]::SetCursorPosition(0, [Console]::WindowTop)
    [Console]::Write($Text)
}
