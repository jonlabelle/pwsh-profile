#Requires -Modules Pester

BeforeAll {
    $helperPath = $PSScriptRoot
    $helperPathSegments = @(
        '..', '..', '..', '..', '..'
        'Functions', 'SystemAdministration', 'Private', 'PlatformPackage', 'WritePlatformPackagePickerFrame.ps1'
    )
    foreach ($segment in $helperPathSegments)
    {
        $helperPath = Join-Path -Path $helperPath -ChildPath $segment
    }
    . $helperPath

    $script:ControlGroups = [ordered]@{
        Actions = [ordered]@{ Enter = 'Install'; Space = 'Select'; A = 'Select all' }
        Browse = [ordered]@{ 'Up/Down' = 'Move'; F = 'Filter' }
        Screen = [ordered]@{ '?' = 'Help'; Esc = 'Cancel'; Backspace = 'Menu' }
    }
    $script:Package = [PSCustomObject]@{
        Name = 'Git'
        Id = 'Git.Git'
        PackageManager = 'winget'
        Source = 'winget'
        Publisher = 'Git community'
        Installed = $true
        InstalledVersion = '2.43.0'
        LatestVersion = '2.44.0'
        Description = "Distributed version control for tracking changes`nand collaborating on source code."
    }
}

Describe 'GetPlatformPackagePickerControlLines' {
    It 'aligns the closing brackets across the shortcut groups' {
        $lines = @(GetPlatformPackagePickerControlLines -Groups $script:ControlGroups -ContentWidth 100)

        $lines.Count | Should-Be 3
        $lines[0].Text.IndexOf(']') | Should-Be $lines[1].Text.IndexOf(']')
        $lines[0].Text.IndexOf(']') | Should-Be $lines[2].Text.IndexOf(']')
        $lines[0].Text.IndexOf(']', 20) | Should-Be $lines[1].Text.IndexOf(']', 20)
        $lines[0].Text.IndexOf(']', 40) | Should-Be $lines[2].Text.IndexOf(']', 40)
    }

    It 'wraps whole shortcuts into the first column at narrow widths' {
        $lines = @(GetPlatformPackagePickerControlLines -Groups $script:ControlGroups -ContentWidth 36)
        $text = $lines.Text -join "`n"

        $lines.Count | Should-BeGreaterThan 3
        $text | Should-MatchString '(?m)^ +\[A\] Select all$'
        $text | Should-MatchString '(?m)^ +\[Backspace\] Menu$'
        foreach ($line in $lines)
        {
            $line.Text.Length | Should-BeLessThanOrEqual 36
        }
    }
}

Describe 'TestPlatformPackagePickerAllSelected' {
    It 'treats every matching row as selected when rows share a selection key' {
        $packages = @([PSCustomObject]@{ Id = 'git' }, [PSCustomObject]@{ Id = 'git' })
        $selectedKeys = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
        [void]$selectedKeys.Add('Git')
        $getKey = { param($Package) $Package.Id }

        TestPlatformPackagePickerAllSelected -Packages $packages -SelectedKeys $selectedKeys -GetPackageKey $getKey | Should-Be $true
    }

    It 'returns false when there are no matching packages' {
        $selectedKeys = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
        [void]$selectedKeys.Add('git')

        TestPlatformPackagePickerAllSelected -Packages @() -SelectedKeys $selectedKeys -GetPackageKey { param($Package) $Package.Id } | Should-Be $false
    }
}

Describe 'GetPlatformPackagePickerSelectedPackages' {
    It 'returns every matching record when two rows share a selection key' {
        $packages = @(
            [PSCustomObject]@{ Id = 'git'; Version = '1.0' }
            [PSCustomObject]@{ Id = 'curl'; Version = '2.0' }
            [PSCustomObject]@{ Id = 'git'; Version = '3.0' }
        )
        $keys = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
        [void]$keys.Add('Git')
        $getKey = { param($Package) $Package.Id }

        $targets = GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $keys -GetPackageKey $getKey -Cache @{}

        $targets.Count | Should-Be 2
        ($targets.Version -join ', ') | Should-Be '1.0, 3.0'
    }

    It 'reuses the targets across redraws and refreshes them when the selection or inventory changes' {
        $packages = @([PSCustomObject]@{ Id = 'git' }, [PSCustomObject]@{ Id = 'curl' })
        $keys = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $getKey = { param($Package) $Package.Id }
        $cache = @{}

        $empty = GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $keys -GetPackageKey $getKey -Cache $cache
        $empty.Count | Should-Be 0

        [void]$keys.Add('git')
        $targets = GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $keys -GetPackageKey $getKey -Cache $cache
        $redrawn = GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $keys -GetPackageKey $getKey -Cache $cache
        [Object]::ReferenceEquals($targets, $redrawn) | Should-Be $true

        [void]$keys.Remove('git')
        [void]$keys.Add('curl')
        $targets = GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $keys -GetPackageKey $getKey -Cache $cache
        $targets.Id | Should-Be 'curl'

        $packages = @([PSCustomObject]@{ Id = 'curl'; Version = '8.8' })
        $targets = GetPlatformPackagePickerSelectedPackages -Packages $packages -SelectedKeys $keys -GetPackageKey $getKey -Cache $cache
        $targets.Version | Should-Be '8.8'
    }
}

Describe 'GetPlatformPackagePickerTableLayout' {
    BeforeAll {
        $script:UpgradeWidths = [ordered]@{ Name = 12; Id = 14; Installed = 8; Latest = 8; Type = 3; Source = 5 }
        $script:WingetColumns = @('Selected', 'RemovePrevious', 'Interactive', 'SkipDependencies')
    }

    It 'spells out package and option headings in a wide table' {
        $layout = GetPlatformPackagePickerTableLayout -PreferredWidths $script:UpgradeWidths -AvailableWidth 120 -LeadingColumns $script:WingetColumns -ShrinkInOrder

        $layout.Header | Should-MatchString '^\s+Sel\s+Remove old version\s+Interactive\s+Skip dependencies\s+Name\s+Id\s+Installed\s+Available\s+Type\s+Source\s*$'
        $layout.RowWidth | Should-BeLessThanOrEqual 120
        $layout.Divider.Length | Should-Be $layout.Header.Length
        $layout.ColumnWidths.RemovePrevious | Should-Be 'Remove old version'.Length
        $layout.ColumnWidths.SkipDependencies | Should-Be 'Skip dependencies'.Length
    }

    It 'expands headings independently as room becomes available' {
        $layout = GetPlatformPackagePickerTableLayout -PreferredWidths $script:UpgradeWidths -AvailableWidth 63 -LeadingColumns Selected

        $layout.Header | Should-MatchString '^\s+Sel\s+Name\s+Id\s+Installed\s+Available\s+Typ\s+Src\s*$'
        $layout.ColumnWidths.Name | Should-Be $script:UpgradeWidths.Name
        $layout.ColumnWidths.Id | Should-Be $script:UpgradeWidths.Id
        $layout.RowWidth | Should-Be 63
    }

    It 'fits the compact WinGet headings and divider in a narrow table' {
        $layout = GetPlatformPackagePickerTableLayout -PreferredWidths $script:UpgradeWidths -AvailableWidth 55 -LeadingColumns $script:WingetColumns -ShrinkInOrder

        $layout.Header | Should-MatchString '^\s+Sel\s+RmOld\s+UI\s+NoDeps\s+Name\s+Id\s+Inst\s+Avail\s+Typ\s+Src\s*$'
        $layout.Header.Length | Should-Be 55
        $layout.Divider.Length | Should-Be 55
    }
}

Describe 'GetPlatformPackagePickerDetailLines' {
    It 'aligns registry metadata and shows installed status' {
        $lines = @(GetPlatformPackagePickerDetailLines -Package $script:Package -Mode Registry -FrameWidth 90)
        $idLine = $lines | Where-Object { $_.Text -like '  ID *' }
        $installedLine = $lines | Where-Object { $_.Text -like '  Installed *' }

        $idLine.Text | Should-MatchString 'Git\.Git +Source +winget$'
        $installedLine.Text | Should-MatchString 'yes +Publisher +Git community$'
        $idLine.Text.IndexOf('Source') | Should-Be $installedLine.Text.IndexOf('Publisher')
    }

    It 'stacks metadata and wraps description text under its value' {
        $lines = @(GetPlatformPackagePickerDetailLines -Package $script:Package -Mode Upgrade -FrameWidth 44)
        $descriptionLines = @($lines.Text -match '^(  Description  | {15})\S')

        $lines.Text | Should-ContainCollection '  Source       winget'
        $lines.Text | Should-ContainCollection '  Publisher    Git community'
        $descriptionLines.Count | Should-BeGreaterThan 1
        (($descriptionLines | ForEach-Object { $_.Substring(15) }) -join ' ') | Should-Be ($script:Package.Description -replace '\n', ' ')
    }
}

Describe 'WritePlatformPackagePickerFrame' {
    BeforeEach {
        Mock -CommandName Clear-Host -MockWith {}
        Mock -CommandName Write-Host -MockWith {}
    }

    It 'measures the same number of lines it writes for a narrow host' {
        $frame = @{
            HeaderLines = @('PACKAGE SEARCH')
            ControlGroups = $script:ControlGroups
            Package = $script:Package
            FrameWidth = 44
            RenderState = @{ UseInPlaceRedraw = $false; RenderedLineCount = 0 }
        }

        $measurement = WritePlatformPackagePickerFrame @frame -MeasureOnly
        Should-Invoke -CommandName Write-Host -Times 0 -Exactly

        WritePlatformPackagePickerFrame @frame
        $measurement.FrameWidth | Should-Be 44
        Should-Invoke -CommandName Write-Host -ParameterFilter { -not $NoNewline } -Times $measurement.LineCount -Exactly
        Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -match '^\s*\[Enter\]$' } -Times 1 -Exactly
    }

    It 'uses the common footer for the name filter' {
        $state = @{ UseInPlaceRedraw = $false; RenderedLineCount = 0 }

        WritePlatformPackagePickerFilter -Title 'Filter installed packages' -Value 'git' -FrameWidth 60 -RenderState $state

        Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq 'Current filter: git' } -Times 1 -Exactly
        Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -like '* CONTROLS *' } -Times 1 -Exactly
        Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq ' Apply filter' } -Times 1 -Exactly
    }

    It 'overwrites the visible rows when a long relationship frame is replaced' {
        $script:ConsoleFrames = [System.Collections.Generic.List[String]]::new()
        Mock -CommandName WritePlatformPackageConsoleFrame -MockWith { $script:ConsoleFrames.Add($Text) }
        $state = @{ UseInPlaceRedraw = $true; ConsoleWindowHeight = 12; RenderedLineCount = 0 }
        $relationshipLines = @(1..15 | ForEach-Object { "Dependency $_" })

        WritePlatformPackagePickerFrame -HeaderLines 'RELATIONSHIPS' -BodyLines $relationshipLines -FrameWidth 60 -RenderState $state
        $state.RenderedLineCount | Should-Be 12
        WritePlatformPackagePickerFrame -HeaderLines 'INSTALLED PACKAGES' -BodyLines 'git' -FrameWidth 60 -RenderState $state

        $script:ConsoleFrames[0] | Should-MatchString 'Dependency 15'
        $replacementLines = $script:ConsoleFrames[1] -split "`r`n"
        $replacementLines.Count | Should-Be 12
        $replacementLines[11] | Should-Be (' ' * 60)
        Should-Invoke -CommandName Clear-Host -Times 0 -Exactly
    }

    It 'renders name filter edits in place using the picker render state' {
        $script:ConsoleFrames = [System.Collections.Generic.List[String]]::new()
        Mock -CommandName WritePlatformPackageConsoleFrame -MockWith { $script:ConsoleFrames.Add($Text) }
        $state = @{ UseInPlaceRedraw = $true; ConsoleBufferWidth = 61; ConsoleWindowHeight = 24; RenderedLineCount = 20 }
        $keys = [System.Collections.Generic.Queue[ConsoleKeyInfo]]::new()
        $keys.Enqueue([ConsoleKeyInfo]::new([Char]8, [ConsoleKey]::Backspace, $false, $false, $false))
        $keys.Enqueue([ConsoleKeyInfo]::new([Char]13, [ConsoleKey]::Enter, $false, $false, $false))

        $filter = ReadPlatformPackagePickerFilter -Title 'Filter installed packages' -CurrentFilter 'git' -FrameWidth 60 -RenderState $state -ReadKey { $keys.Dequeue() }

        $filter.Applied | Should-Be $true
        $filter.Value | Should-Be 'gi'
        $script:ConsoleFrames[0] | Should-MatchString 'Current filter: git '
        $script:ConsoleFrames[1] | Should-MatchString 'Current filter: gi\s'
        $state.RenderedLineCount | Should-Be 20
        Should-Invoke -CommandName Clear-Host -Times 0 -Exactly
    }

    It 'centers the empty state at the resized console width' {
        $frame = @{
            HeaderLines = @('INSTALLED PACKAGES')
            EmptyStateHint = 'Change the filters or inventory scope.'
            FrameWidth = 120
            ConsoleWidth = 52
            RenderState = @{ UseInPlaceRedraw = $false; RenderedLineCount = 0 }
        }
        $expectedMessage = (GetPlatformPackagePickerEmptyState -Message 'No matching packages' -FrameWidth 51)[2].Text

        WritePlatformPackagePickerFrame @frame

        Should-Invoke -CommandName Write-Host -ParameterFilter { $Object -eq $expectedMessage } -Times 1 -Exactly
    }
}
