# PSScriptAnalyzer settings for setup.ps1, used by the "lint (PSScriptAnalyzer)" CI job.
# Run locally:
#   Invoke-ScriptAnalyzer -Path ./setup.ps1 -Settings ./.github/linters/PSScriptAnalyzerSettings.psd1
@{
    # All default rules run; findings of severity Warning or Error fail CI.
    Severity     = @('Error', 'Warning', 'Information')

    ExcludeRules = @(
        # setup.ps1 is an interactive installer: its progress messages are meant
        # for the console. Since PowerShell 5.0, Write-Host writes to the
        # Information stream, so the output can still be captured or silenced.
        'PSAvoidUsingWriteHost'
    )

    Rules        = @{
        # setup.ps1 must run on Windows PowerShell 5.1 and PowerShell 7+.
        PSUseCompatibleSyntax   = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
        # Profiles shipped with PSScriptAnalyzer: Windows Server 2019 with
        # Windows PowerShell 5.1 (.NET Framework) and with PowerShell 7 (.NET Core).
        PSUseCompatibleCommands = @{
            Enable         = $true
            TargetProfiles = @(
                'win-8_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework'
                'win-8_x64_10.0.17763.0_7.0.0_x64_3.1.2_core'
            )
        }
        PSUseCompatibleTypes    = @{
            Enable         = $true
            TargetProfiles = @(
                'win-8_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework'
                'win-8_x64_10.0.17763.0_7.0.0_x64_3.1.2_core'
            )
        }
    }
}
