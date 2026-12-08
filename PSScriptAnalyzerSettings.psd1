# PSScriptAnalyzerSettings.psd1
#
# This file is used to configure the behavior of PSScriptAnalyzer,
# a static code checker for PowerShell scripts.
#
# Example usage:
# Invoke-ScriptAnalyzer -Settings PSScriptAnalyzerSettings.psd1 -Path . -Recurse

@{
  # Exclude specific rules globally
  ExcludeRules = @(
    'PSAvoidUsingWriteHost', # Used intentionally in certain scenarios
    'PSReviewUnusedParameter', # This rule is broken and reports false positives
    'PSAvoidUsingComputerNameHardcoded' # Acceptable in test scripts
    'PSAvoidUsingConvertToSecureStringWithPlainText' # Acceptable in test scripts
    'PSAvoidUsingBrokenHashAlgorithms' # SHA1 and MD5 still have plenty of legitimate use cases
    'PSUseBOMForUnicodeEncodedFile' # Disabled to avoid BOM insertion in existing files
    'PSUseSingularNouns' # Disabled due to frequent false positives in cmdlet naming
  )

  # Enable specific rules globally
  Rules = @{
    PSUseCompatibleSyntax = @{

      # This turns the rule on (setting it to false will turn it off)
      Enable = $true

      # List of targeted PowerShell versions
      TargetVersions = @(
        '5.1',  # Windows PowerShell (legacy)
        '7.7'   # Latest stable
      )
    }
  }
}
