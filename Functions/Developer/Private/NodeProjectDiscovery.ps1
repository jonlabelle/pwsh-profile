# Private project discovery shared by Remove-NodeModules and Reset-NodeModules.
$script:PwshProfileNodeProjectDiscovery = {
    [CmdletBinding()]
    [OutputType([String])]
    param(
        [String]$RootPath,
        [String[]]$ExcludeDirectory,
        [Switch]$Recurse
    )

    $excludedNames = @($ExcludeDirectory | Where-Object { $_ }) + 'node_modules'
    Write-Verbose "Skipping $($excludedNames -join ', ') while looking for package.json."

    foreach ($directoryName in $RootPath.Split([System.IO.Path]::DirectorySeparatorChar))
    {
        if ($excludedNames -contains $directoryName)
        {
            Write-Verbose "Skipping excluded path: $RootPath"
            return
        }
    }

    $directoriesToScan = [System.Collections.Generic.Stack[string]]::new()
    $directoriesToScan.Push($RootPath)

    while ($directoriesToScan.Count -gt 0)
    {
        $currentDir = $directoriesToScan.Pop()
        $manifestPath = Join-Path -Path $currentDir -ChildPath 'package.json'
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf -ErrorAction SilentlyContinue)
        {
            $currentDir
        }

        if ($Recurse)
        {
            try
            {
                $childDirectories = Get-ChildItem -LiteralPath $currentDir -Directory -ErrorAction SilentlyContinue
            }
            catch
            {
                Write-Verbose "Could not enumerate directories in '$currentDir': $($_.Exception.Message)"
                continue
            }

            foreach ($childDir in $childDirectories)
            {
                # Skip directory links to keep discovery inside the requested tree.
                if ($excludedNames -contains $childDir.Name -or ($childDir.Attributes -band [System.IO.FileAttributes]::ReparsePoint))
                {
                    continue
                }

                $directoriesToScan.Push($childDir.FullName)
            }
        }
    }
}
