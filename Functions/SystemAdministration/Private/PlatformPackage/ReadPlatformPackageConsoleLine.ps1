function ReadPlatformPackageConsoleLine
{
    <#
    .SYNOPSIS
        Reads a console prompt with Enter to submit and Esc to cancel.
    #>
    $buffer = [System.Text.StringBuilder]::new()
    while ($true)
    {
        $key = [Console]::ReadKey($true)
        if ($key.Key -eq [ConsoleKey]::Enter)
        {
            [Console]::WriteLine()
            return $buffer.ToString()
        }

        if ($key.Key -eq [ConsoleKey]::Escape -or $key.KeyChar -eq [Char]3)
        {
            [Console]::WriteLine()
            return $null
        }

        if ($key.Key -eq [ConsoleKey]::Backspace)
        {
            if ($buffer.Length -gt 0)
            {
                $buffer.Length = $buffer.Length - 1
                [Console]::Write("`b `b")
            }
            continue
        }

        if (-not [Char]::IsControl($key.KeyChar))
        {
            [void]$buffer.Append($key.KeyChar)
            [Console]::Write($key.KeyChar)
        }
    }
}
