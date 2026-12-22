function GetPlatformPackagePickerSelectedPackages
{
    <#
    .SYNOPSIS
        Resolves the picker selection in inventory order.

    .PARAMETER Packages
        The full package inventory, including packages hidden by filters or paging.

    .PARAMETER SelectedKeys
        The picker's current selection keys.

    .PARAMETER GetPackageKey
        The script block that returns the selection key for a package record.

    .PARAMETER Cache
        Picker-local storage that reuses the resolved selection across redraws.

    .EXAMPLE
        GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $selectedKeys -GetPackageKey { param($Package) $Package.Id } -Cache $selectionCache

    .OUTPUTS
        System.Object[]. Every package record that matches a selected key.
    #>
    [CmdletBinding()]
    [OutputType([Object[]])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [Object[]]$Packages,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Collections.Generic.HashSet[String]]$SelectedKeys,

        [Parameter(Mandatory)]
        [ScriptBlock]$GetPackageKey,

        [Parameter(Mandatory)]
        [Hashtable]$Cache
    )

    if ($SelectedKeys.Count -eq 0)
    {
        return , @()
    }

    if (-not [Object]::ReferenceEquals($Packages, $Cache['Packages']) -or -not $SelectedKeys.SetEquals($Cache['SelectedKeys']))
    {
        $Cache['Targets'] = @(
            foreach ($package in $Packages)
            {
                if ($SelectedKeys.Contains((& $GetPackageKey -Package $package)))
                {
                    $package
                }
            }
        )
        $Cache['Packages'] = $Packages
        $Cache['SelectedKeys'] = [System.Collections.Generic.HashSet[String]]::new($SelectedKeys, $SelectedKeys.Comparer)
    }

    return , $Cache['Targets']
}
