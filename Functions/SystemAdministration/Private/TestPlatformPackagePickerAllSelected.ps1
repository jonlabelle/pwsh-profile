function TestPlatformPackagePickerAllSelected
{
    <#
    .SYNOPSIS
        Checks whether every matching package in the picker is selected.

    .PARAMETER Packages
        All packages matching the current filters, including other pages.

    .PARAMETER SelectedKeys
        The picker's selection keys, including selections outside the current filters.

    .PARAMETER GetPackageKey
        The script block that returns the selection key for a package record.

    .OUTPUTS
        System.Boolean. Returns true when the set of matches is nonempty and fully selected.
    #>
    [CmdletBinding()]
    [OutputType([Bool])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [Object[]]$Packages,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[String]]$SelectedKeys,

        [Parameter(Mandatory)]
        [ScriptBlock]$GetPackageKey
    )

    if ($Packages.Count -eq 0 -or $SelectedKeys.Count -eq 0)
    {
        return $false
    }

    foreach ($package in $Packages)
    {
        $key = & $GetPackageKey -Package $package
        if (-not $SelectedKeys.Contains($key))
        {
            return $false
        }
    }

    return $true
}
