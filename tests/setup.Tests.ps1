#Requires -Version 5.1
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

<#
.SYNOPSIS
    Pester 5 tests for setup.ps1, the Windows installer.

.DESCRIPTION
    Every test runs setup.ps1 in a child PowerShell process (the same
    powershell.exe or pwsh that runs Pester) against a fake checkout in
    $TestDrive, so exit codes are real and nothing outside $TestDrive is
    touched. FERRYHAND_SETUP_TEST=1 makes Git Bash optional and skips every
    Path change, which also lets the suite run on Linux and macOS pwsh.

    Run:  Invoke-Pester ./tests/setup.Tests.ps1 -Output Detailed
#>

BeforeDiscovery {
    # Used by -Skip, which is evaluated during discovery.
    # On Windows, setup.ps1 verifies with Git Bash (never the WSL launcher).
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $script:HasBash = [bool]$env:ProgramFiles -and (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'Git\bin\bash.exe'))
    } else {
        $script:HasBash = $null -ne (Get-Command -Name 'bash' -CommandType Application -ErrorAction SilentlyContinue)
    }
}

BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:SetupScript = Join-Path $script:RepoRoot 'setup.ps1'
    $script:PowerShellExe = (Get-Process -Id $PID).Path
    $script:SavedTestFlag = $env:FERRYHAND_SETUP_TEST
    $script:SavedPrefix = $env:FERRYHAND_PREFIX
    $env:FERRYHAND_SETUP_TEST = '1'
    Remove-Item -Path Env:FERRYHAND_PREFIX -ErrorAction SilentlyContinue

    # The bash setup.ps1 verifies with in test mode (see BeforeDiscovery).
    $script:BashPath = $null
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        if ($env:ProgramFiles) {
            $candidate = Join-Path $env:ProgramFiles 'Git\bin\bash.exe'
            if (Test-Path -LiteralPath $candidate) { $script:BashPath = $candidate }
        }
    } else {
        $command = @(Get-Command -Name 'bash' -CommandType Application -ErrorAction SilentlyContinue)
        if ($command.Count -gt 0) { $script:BashPath = $command[0].Path }
    }

    # Runs a native command and returns its exit code and output (stdout and
    # stderr). In Windows PowerShell 5.1, native stderr becomes an error record,
    # which $ErrorActionPreference = 'Stop' (set by GitHub's "shell: powershell")
    # turns into a terminating error, so relax it for this call only.
    function Invoke-Native {
        param([string] $FilePath, [string[]] $Arguments = @())
        $ErrorActionPreference = 'Continue'
        $output = & $FilePath @Arguments 2>&1 | ForEach-Object { "$_" }
        return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = (@($output) -join "`n") }
    }

    # Runs setup.ps1 from $Checkout in a child process and returns its exit
    # code, stdout lines and stderr text.
    function Invoke-Setup {
        param([string] $Checkout, [string[]] $Arguments = @())
        # See Invoke-Native: stderr must not stop the test in Windows PowerShell 5.1.
        $ErrorActionPreference = 'Continue'
        $stderrFile = Join-Path $TestDrive "stderr-$([guid]::NewGuid().ToString('N')).txt"
        $scriptPath = Join-Path $Checkout 'setup.ps1'
        $stdout = & $script:PowerShellExe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $scriptPath @Arguments 2> $stderrFile
        $result = [pscustomobject]@{
            ExitCode = $LASTEXITCODE
            Output   = @($stdout | ForEach-Object { "$_" })
            Error    = (Get-Content -LiteralPath $stderrFile -Raw -ErrorAction SilentlyContinue)
        }
        if ($null -eq $result.Error) { $result.Error = '' }
        return $result
    }

    # Returns the stdout lines of Invoke-Setup as one line, for matching a
    # Write-Warning message. The Windows PowerShell 5.1 console host prints
    # warnings word-wrapped at the console width (120 columns on the GitHub
    # runner), even into a pipe, so a warning that names a long path arrives
    # split over two lines at a space; PowerShell 7 prints it on one line.
    # Joining the lines with a space and collapsing each run of whitespace
    # into one space undoes that wrap, and gives the same text under both.
    function Join-Output([string[]] $Lines) {
        return (@($Lines) -join ' ') -replace '\s+', ' '
    }

    # Creates a fake checkout: setup.ps1 plus bin/alpha (CRLF + BOM),
    # bin/alpha.cmd (CRLF) and bin/beta (LF, no .cmd shim). Neither tool names
    # the project, so -Uninstall recognises them by their content.
    function Initialize-FakeCheckout {
        param([string] $Name)
        $root = Join-Path $TestDrive $Name
        $bin = Join-Path $root 'bin'
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        Copy-Item -LiteralPath $script:SetupScript -Destination $root
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $alpha = "#!/usr/bin/env bash`r`necho 'alpha 1.2.3'`r`n"
        [IO.File]::WriteAllBytes((Join-Path $bin 'alpha'), [byte[]](0xEF, 0xBB, 0xBF) + $utf8.GetBytes($alpha))
        [IO.File]::WriteAllBytes((Join-Path $bin 'alpha.cmd'), $utf8.GetBytes("@echo off`r`ncall :here`r`n`"%GITBASH%`" `"%HERE%alpha`" %*`r`nexit /b`r`n:here`r`nset `"HERE=%~dp0`"`r`n"))
        [IO.File]::WriteAllBytes((Join-Path $bin 'beta'), $utf8.GetBytes("#!/usr/bin/env bash`necho 'beta 0.1.0'`n"))
        [IO.File]::WriteAllBytes((Join-Path $bin 'README.md'), $utf8.GetBytes("not a tool`n"))
        return $root
    }
}

AfterAll {
    if ($null -eq $script:SavedTestFlag) {
        Remove-Item -Path Env:FERRYHAND_SETUP_TEST -ErrorAction SilentlyContinue
    } else {
        $env:FERRYHAND_SETUP_TEST = $script:SavedTestFlag
    }
    if ($null -ne $script:SavedPrefix) { $env:FERRYHAND_PREFIX = $script:SavedPrefix }
}

Describe 'setup.ps1 source' {
    It 'is plain ASCII, so Windows PowerShell 5.1 reads it correctly without a BOM' {
        $bytes = [IO.File]::ReadAllBytes($script:SetupScript)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }

    It 'parses without syntax errors' {
        $tokens = $null
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($script:SetupScript, [ref] $tokens, [ref] $errors)
        $errors | Should -BeNullOrEmpty
    }

    It 'has comment-based help for every parameter' {
        $help = Get-Help $script:SetupScript -Full
        $help.Synopsis | Should -Match 'ferryhand'
        $documented = @($help.parameters.parameter | ForEach-Object { $_.name })
        foreach ($name in 'Tool', 'Prefix', 'Uninstall', 'List', 'Yes', 'NoModifyPath', 'Force') {
            $documented | Should -Contain $name
        }
        @($help.examples.example).Count | Should -BeGreaterThan 0
    }

    It 'supports -WhatIf and -Confirm' {
        $command = Get-Command $script:SetupScript
        $command.Parameters.Keys | Should -Contain 'WhatIf'
        $command.Parameters.Keys | Should -Contain 'Confirm'
    }
}

Describe 'setup.ps1 helpers (in-process, Windows-only logic mocked)' {
    BeforeAll {
        # Load only the function definitions: running the script itself would
        # execute its main body (and its exit statements) in this process.
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:SetupScript, [ref] $null, [ref] $null)
        $definitions = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)
        foreach ($definition in $definitions) { . ([scriptblock]::Create($definition.Extent.Text)) }
        $script:ProgName = 'setup.ps1'
        $InformationPreference = 'SilentlyContinue'
        $script:EnvNames = 'CLAUDE_CODE_GIT_BASH_PATH', 'ProgramFiles', 'ProgramW6432', 'ProgramFiles(x86)', 'LOCALAPPDATA', 'Path'
    }

    BeforeEach {
        $script:SavedEnv = @{}
        foreach ($name in $script:EnvNames) {
            $script:SavedEnv[$name] = [Environment]::GetEnvironmentVariable($name)
        }
        Set-Variable -Name Yes -Value $false # read by setup.ps1's functions (dynamic scope)
        Set-Variable -Name NoModifyPath -Value $false # read by setup.ps1's functions (dynamic scope)
        Set-Variable -Name Force -Value $false # read by setup.ps1's functions (dynamic scope)
        Mock Exit-WithUsageError { throw "usage: $Message" }
    }

    AfterEach {
        foreach ($name in $script:EnvNames) {
            [Environment]::SetEnvironmentVariable($name, $script:SavedEnv[$name])
        }
    }

    Context 'Path entries' {
        It 'matches entries case-insensitively, ignoring quotes and trailing separators' {
            Test-PathListContain 'C:\Windows;"C:\Users\Me\.local\bin\";D:\x' 'c:\users\me\.local\BIN' | Should -BeTrue
            Test-PathListContain 'C:\Windows;D:\x' 'C:\Users\Me\.local\bin' | Should -BeFalse
            Test-PathListContain '' 'C:\x' | Should -BeFalse
        }

        It 'expands %VARIABLES% before comparing' {
            $env:LOCALAPPDATA = 'C:\Users\Me\AppData\Local'
            Test-PathListContain 'C:\a;%LOCALAPPDATA%\bin' 'C:\Users\Me\AppData\Local\bin' | Should -BeTrue
        }
    }

    Context 'Register-UserPath' {
        BeforeEach {
            Mock Get-UserPathRaw { [pscustomobject]@{ Value = 'C:\a;%LOCALAPPDATA%\x;'; Kind = 'ExpandString' } }
            Mock Get-MachinePath { 'C:\Windows\system32;C:\Windows' }
            Mock Set-UserPathRaw { $true }
            Mock Read-Consent { $false }
            $env:Path = 'C:\Windows'
        }

        It 'appends to the raw user Path (keeping %VARIABLES%) with -Yes, and updates this session' {
            Mock Read-Consent { $true }
            Register-UserPath 'C:\tools'
            Should -Invoke Set-UserPathRaw -Times 1 -Exactly -ParameterFilter {
                $Value -eq 'C:\a;%LOCALAPPDATA%\x;C:\tools' -and $Kind -eq 'ExpandString'
            }
            $env:Path | Should -Be 'C:\Windows;C:\tools'
        }

        It 'changes nothing when consent is refused' {
            Register-UserPath 'C:\tools'
            Should -Invoke Read-Consent -Times 1 -Exactly
            Should -Invoke Set-UserPathRaw -Times 0 -Exactly
            $env:Path | Should -Be 'C:\Windows'
        }

        It 'never asks or writes with -NoModifyPath, even with -Yes' {
            Set-Variable -Name Yes -Value $true # read by setup.ps1's functions (dynamic scope)
            Set-Variable -Name NoModifyPath -Value $true # read by setup.ps1's functions (dynamic scope)
            Register-UserPath 'C:\tools'
            Should -Invoke Read-Consent -Times 0 -Exactly
            Should -Invoke Set-UserPathRaw -Times 0 -Exactly
        }

        It 'does not add a folder already on the user Path' {
            Mock Get-UserPathRaw { [pscustomobject]@{ Value = 'C:\a;C:\Tools\'; Kind = 'ExpandString' } }
            Register-UserPath 'C:\tools'
            Should -Invoke Set-UserPathRaw -Times 0 -Exactly
            Should -Invoke Read-Consent -Times 0 -Exactly
            $env:Path | Should -Be 'C:\Windows;C:\tools'
        }

        It 'does not add a folder already on the machine Path' {
            Mock Get-MachinePath { 'C:\Windows;C:\tools' }
            Register-UserPath 'C:\tools'
            Should -Invoke Set-UserPathRaw -Times 0 -Exactly
        }
    }

    Context 'Unregister-UserPath' {
        BeforeEach {
            Mock Get-UserPathRaw { [pscustomobject]@{ Value = 'C:\a;C:\gone-tools\;D:\b'; Kind = 'ExpandString' } }
            Mock Set-UserPathRaw { $true }
            Mock Read-Consent { $true }
        }

        It 'removes every matching entry and keeps the others' {
            $env:Path = 'C:\a;C:\gone-tools;D:\b'
            Unregister-UserPath 'C:\gone-tools'
            Should -Invoke Set-UserPathRaw -Times 1 -Exactly -ParameterFilter { $Value -eq 'C:\a;D:\b' }
            $env:Path | Should -Be 'C:\a;D:\b'
        }

        It 'keeps the entry while the folder still holds other files (e.g. claude.exe)' {
            $folder = Join-Path $TestDrive 'shared-bin'
            New-Item -ItemType Directory -Path $folder -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $folder 'claude.exe') -Value 'x'
            Mock Get-UserPathRaw { [pscustomobject]@{ Value = "C:\a;$folder"; Kind = 'ExpandString' } }
            Unregister-UserPath $folder
            Should -Invoke Read-Consent -Times 0 -Exactly
            Should -Invoke Set-UserPathRaw -Times 0 -Exactly
        }

        It 'never writes with -NoModifyPath' {
            Set-Variable -Name NoModifyPath -Value $true # read by setup.ps1's functions (dynamic scope)
            Unregister-UserPath 'C:\gone-tools'
            Should -Invoke Set-UserPathRaw -Times 0 -Exactly
        }
    }

    Context 'Find-GitBash' {
        BeforeEach {
            Mock Get-ItemPropertyValue { throw 'no Git for Windows registry key' }
            foreach ($name in $script:EnvNames) {
                if ($name -ne 'Path') { [Environment]::SetEnvironmentVariable($name, $null) }
            }
            $script:FakeBash = Join-Path $TestDrive 'custom/bash.exe'
            New-Item -ItemType File -Path $script:FakeBash -Force | Out-Null
        }

        It 'prefers CLAUDE_CODE_GIT_BASH_PATH' {
            $env:CLAUDE_CODE_GIT_BASH_PATH = $script:FakeBash
            $env:ProgramFiles = $TestDrive
            New-Item -ItemType File -Path (Join-Path $TestDrive 'Git/bin/bash.exe') -Force | Out-Null
            Find-GitBash | Should -Be $script:FakeBash
        }

        It 'falls back to Program Files when CLAUDE_CODE_GIT_BASH_PATH does not exist' {
            $env:CLAUDE_CODE_GIT_BASH_PATH = Join-Path $TestDrive 'missing/bash.exe'
            $env:ProgramFiles = $TestDrive
            New-Item -ItemType File -Path (Join-Path $TestDrive 'Git/bin/bash.exe') -Force | Out-Null
            Find-GitBash -WarningAction SilentlyContinue -WarningVariable warnings | Should -Be ([IO.Path]::Combine($TestDrive, 'Git', 'bin', 'bash.exe'))
            "$warnings" | Should -Match 'CLAUDE_CODE_GIT_BASH_PATH is set but'
        }

        It 'uses the Git for Windows registry InstallPath' {
            Mock Get-ItemPropertyValue { Join-Path $TestDrive 'custom/..' } -ParameterFilter { $LiteralPath -like 'HKLM:*' }
            New-Item -ItemType File -Path (Join-Path $TestDrive 'bin/bash.exe') -Force | Out-Null
            Find-GitBash | Should -Be ([IO.Path]::Combine((Join-Path $TestDrive 'custom/..'), 'bin', 'bash.exe'))
        }

        It 'skips the WSL launcher in System32 when falling back to bash on the Path' {
            Mock Get-Command {
                [pscustomobject]@{ Path = 'C:\Windows\System32\bash.exe' }
                [pscustomobject]@{ Path = 'D:\Git\bin\bash.exe' }
            }
            Find-GitBash | Should -Be 'D:\Git\bin\bash.exe'
        }

        It 'returns nothing when only the WSL launcher exists' {
            Mock Get-Command { [pscustomobject]@{ Path = 'C:\WINDOWS\system32\bash.exe' } }
            Find-GitBash | Should -BeNullOrEmpty
        }
    }

    Context 'Tool selection and line endings' {
        It 'resolves names case-insensitively to the canonical name, without duplicates' {
            Resolve-ToolSelection -Requested 'Move-Claude', 'move-claude' -Available 'move-claude', 'other' | Should -Be @('move-claude')
        }

        It 'reports an unknown tool as a usage error' {
            { Resolve-ToolSelection -Requested 'nope' -Available 'move-claude' } | Should -Throw 'usage: unknown tool: nope*'
        }

        It 'strips the BOM and every CR, and nothing else' {
            $bytes = [byte[]](0xEF, 0xBB, 0xBF, 0x61, 0x0D, 0x0A, 0xC3, 0xA9, 0x0D, 0x0A)
            $result = ConvertTo-LfByte $bytes
            [Convert]::ToBase64String($result) | Should -Be ([Convert]::ToBase64String([byte[]](0x61, 0x0A, 0xC3, 0xA9, 0x0A)))
        }
    }

    Context 'Test-InstalledByFerryhand (setup.sh is_ours)' {
        BeforeEach {
            $script:Bin = Join-Path $TestDrive ("bin-" + [guid]::NewGuid().ToString('N'))
            $script:Dir = Join-Path $TestDrive ("dir-" + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $script:Bin, $script:Dir -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $script:Bin 'tool'), "#!/usr/bin/env bash`r`necho tool`r`n")
        }

        It 'accepts a tool that names the project' {
            [IO.File]::WriteAllText((Join-Path $script:Dir 'tool'), "#!/usr/bin/env bash`n# ferryhand-tool: an older version`n")
            Test-InstalledByFerryhand -Path (Join-Path $script:Dir 'tool') -ToolName 'tool' -BinDir $script:Bin | Should -BeTrue
        }

        It 'accepts a tool equal to bin\<tool> with LF line endings' {
            [IO.File]::WriteAllText((Join-Path $script:Dir 'tool'), "#!/usr/bin/env bash`necho tool`n")
            Test-InstalledByFerryhand -Path (Join-Path $script:Dir 'tool') -ToolName 'tool' -BinDir $script:Bin | Should -BeTrue
        }

        It 'rejects any other file of the same name' {
            [IO.File]::WriteAllText((Join-Path $script:Dir 'tool'), "#!/usr/bin/env bash`necho someone else`n")
            Test-InstalledByFerryhand -Path (Join-Path $script:Dir 'tool') -ToolName 'tool' -BinDir $script:Bin | Should -BeFalse
        }

        It 'accepts a shim that runs %HERE%<tool> or %~dp0<tool> and rejects any other .cmd' {
            $shim = Join-Path $script:Dir 'tool.cmd'
            [IO.File]::WriteAllText($shim, "@echo off`r`ncall :here`r`n`"%GITBASH%`" `"%HERE%tool`" %*`r`n")
            Test-InstalledByFerryhand -Path $shim -ToolName 'tool' -BinDir $script:Bin -Shim | Should -BeTrue
            # A shim from before the :here subroutine.
            [IO.File]::WriteAllText($shim, "@echo off`r`n`"%GITBASH%`" `"%~dp0tool`" %*`r`n")
            Test-InstalledByFerryhand -Path $shim -ToolName 'tool' -BinDir $script:Bin -Shim | Should -BeTrue
            # Naming the project is not enough for a shim.
            [IO.File]::WriteAllText($shim, "@echo off`r`nrem ferryhand`r`n`"%~dp0other`" %*`r`n")
            Test-InstalledByFerryhand -Path $shim -ToolName 'tool' -BinDir $script:Bin -Shim | Should -BeFalse
        }
    }

    Context 'Install-ToolFile' {
        It 'returns $true when it writes and $false when -WhatIf skips the write' {
            $source = Join-Path $TestDrive 'itf-source'
            $destination = Join-Path $TestDrive 'itf-destination'
            [IO.File]::WriteAllText($source, "x`n")
            Install-ToolFile -Source $source -Destination $destination -WhatIf | Should -BeFalse
            $destination | Should -Not -Exist
            Install-ToolFile -Source $source -Destination $destination | Should -BeTrue
            $destination | Should -Exist
        }
    }

    Context 'Invoke-Install' {
        BeforeEach {
            $script:TestMode = $true
            $script:Bin = Join-Path $TestDrive ("bin-" + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $script:Bin -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $script:Bin 'alpha'), "#!/usr/bin/env bash`n")
            [IO.File]::WriteAllText((Join-Path $script:Bin 'alpha.cmd'), "@echo off`r`n")
            Mock New-InstallDirectory { $true }
            Mock Invoke-NativeCapture { [pscustomobject]@{ ExitCode = 0; Output = 'alpha 1.0.0' } }
            Mock Write-Ok { }
            Mock Write-Step { }
            Mock Write-Detail { }
        }

        AfterEach {
            Remove-Variable -Name TestMode -Scope Script -ErrorAction SilentlyContinue
        }

        It 'reports and verifies nothing when every write is declined (-Confirm answered No)' {
            Mock Install-ToolFile { $false }
            Invoke-Install -Tools 'alpha' -Directory (Join-Path $TestDrive 'never') -BinDir $script:Bin
            Should -Invoke Write-Ok -Times 0 -Exactly
            Should -Invoke Invoke-NativeCapture -Times 0 -Exactly
            Should -Invoke Write-Step -Times 1 -Exactly -ParameterFilter { $Message -eq 'Nothing was installed' }
        }

        It 'reports and verifies only the tools it wrote' {
            Mock Install-ToolFile { $true } -ParameterFilter { $Destination -like '*alpha' }
            Mock Install-ToolFile { $false } -ParameterFilter { $Destination -like '*.cmd' }
            $bashFound = [bool](Get-Command -Name 'bash' -CommandType Application -ErrorAction SilentlyContinue)
            Invoke-Install -Tools 'alpha' -Directory (Join-Path $TestDrive 'never') -BinDir $script:Bin
            Should -Invoke Write-Ok -Times 1 -Exactly -ParameterFilter { $Message -like 'installed *alpha' }
            Should -Invoke Write-Ok -Times 0 -Exactly -ParameterFilter { $Message -like '*.cmd*' }
            if ($bashFound -and -not ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)) {
                Should -Invoke Invoke-NativeCapture -Times 1 -Exactly
            }
        }

        It 'installs nothing when creating the folder is declined' {
            Mock New-InstallDirectory { $false }
            Mock Install-ToolFile { $true }
            Invoke-Install -Tools 'alpha' -Directory (Join-Path $TestDrive 'never') -BinDir $script:Bin
            Should -Invoke Install-ToolFile -Times 0 -Exactly
        }

        It 'returns no skipped files when everything is written' {
            Mock Install-ToolFile { $true }
            $skipped = Invoke-Install -Tools 'alpha' -Directory (Join-Path $TestDrive 'never') -BinDir $script:Bin
            $skipped.Count | Should -Be 0
        }

        It 'returns the files it skipped, writes the others, and does not verify a skipped tool' {
            $directory = Join-Path $TestDrive ("dir-" + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $directory 'alpha'), "#!/bin/sh`necho someone else`n")
            Mock Install-ToolFile { $true }
            $WarningPreference = 'SilentlyContinue' # Invoke-Install is not an advanced function
            $skipped = Invoke-Install -Tools 'alpha' -Directory $directory -BinDir $script:Bin
            @($skipped) | Should -Be @((Join-Path $directory 'alpha'))
            Should -Invoke Install-ToolFile -Times 1 -Exactly -ParameterFilter { $Destination -like '*alpha.cmd' }
            Should -Invoke Install-ToolFile -Times 0 -Exactly -ParameterFilter { $Destination -notlike '*.cmd' }
            Should -Invoke Invoke-NativeCapture -Times 0 -Exactly
        }
    }

    Context 'Test-InstallAllowed' {
        BeforeEach {
            $script:Bin = Join-Path $TestDrive ("bin-" + [guid]::NewGuid().ToString('N'))
            $script:Dir = Join-Path $TestDrive ("dir-" + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $script:Bin, $script:Dir -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $script:Bin 'tool'), "#!/usr/bin/env bash`necho tool`n")
            $script:Target = Join-Path $script:Dir 'tool'
        }

        It 'allows a destination that does not exist' {
            Test-InstallAllowed -Destination $script:Target -ToolName 'tool' -BinDir $script:Bin | Should -BeTrue
        }

        It 'allows a file ferryhand installed' {
            [IO.File]::WriteAllText($script:Target, "#!/usr/bin/env bash`n# ferryhand-tool: an older version`n")
            Test-InstallAllowed -Destination $script:Target -ToolName 'tool' -BinDir $script:Bin | Should -BeTrue
        }

        It 'refuses, with a warning, a file ferryhand did not install' {
            [IO.File]::WriteAllText($script:Target, "#!/bin/sh`necho someone else`n")
            Test-InstallAllowed -Destination $script:Target -ToolName 'tool' -BinDir $script:Bin -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeFalse
            "$warnings" | Should -BeExactly "skipped ${script:Target}: not installed by ferryhand (use -Force to replace it)"
        }

        It 'refuses a .cmd that does not run the tool' {
            [IO.File]::WriteAllText("$($script:Target).cmd", "@echo off`r`nrem ferryhand`r`necho other`r`n")
            Test-InstallAllowed -Destination "$($script:Target).cmd" -ToolName 'tool' -BinDir $script:Bin -Shim -WarningAction SilentlyContinue | Should -BeFalse
        }

        It 'allows a file ferryhand did not install with -Force, without a warning' {
            Set-Variable -Name Force -Value $true # read by setup.ps1's functions (dynamic scope)
            [IO.File]::WriteAllText($script:Target, "#!/bin/sh`necho someone else`n")
            Test-InstallAllowed -Destination $script:Target -ToolName 'tool' -BinDir $script:Bin -WarningVariable warnings | Should -BeTrue
            $warnings | Should -BeNullOrEmpty
        }
    }

    Context 'Confirm-AdminSession' {
        It 'goes on silently in a session that is not elevated' {
            Mock Test-Elevated { $false }
            Mock Read-Consent { $false }
            Confirm-AdminSession -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeTrue
            $warnings | Should -BeNullOrEmpty
            Should -Invoke Read-Consent -Times 0 -Exactly
        }

        It 'warns about the administrator profile and stops without consent' {
            Mock Test-Elevated { $true }
            Mock Read-Consent { $false }
            Confirm-AdminSession -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeFalse
            "$warnings" | Should -Match 'does not need administrator rights'
            "$warnings" | Should -Match 'HKCU'
        }

        It 'goes on with consent (or -Yes)' {
            Mock Test-Elevated { $true }
            Mock Read-Consent { $true }
            Confirm-AdminSession -WarningAction SilentlyContinue | Should -BeTrue
        }

        It 'is never elevated outside Windows' -Skip:([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
            Test-Elevated | Should -BeFalse
        }
    }
}

Describe 'setup.ps1 behaviour' {
    BeforeEach {
        $script:Checkout = Initialize-FakeCheckout -Name ("repo-" + [guid]::NewGuid().ToString('N'))
        $script:Prefix = Join-Path $TestDrive ("prefix-" + [guid]::NewGuid().ToString('N'))
    }

    It '-List prints the tools (extension-less files in bin/) in order' {
        $result = Invoke-Setup $script:Checkout @('-List')
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be @('alpha', 'beta')
    }

    It 'installs every tool, plus the .cmd shims that exist' {
        $result = Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'alpha' | Should -Exist
        Join-Path $script:Prefix 'alpha.cmd' | Should -Exist
        Join-Path $script:Prefix 'beta' | Should -Exist
        Join-Path $script:Prefix 'beta.cmd' | Should -Not -Exist
        Join-Path $script:Prefix 'README.md' | Should -Not -Exist
        # Write-Warning output: the warning stream, not stderr.
        Join-Output $result.Output | Should -Match 'beta\.cmd not found'
    }

    It 'installs only the named tool' {
        $result = Invoke-Setup $script:Checkout @('beta', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'beta' | Should -Exist
        Join-Path $script:Prefix 'alpha' | Should -Not -Exist
    }

    It 'accepts a comma-separated -Tool list (as passed by powershell -File)' {
        $result = Invoke-Setup $script:Checkout @('-Tool', 'beta,alpha', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'alpha' | Should -Exist
        Join-Path $script:Prefix 'beta' | Should -Exist
    }

    It 'rejects an unknown tool with exit code 2 and changes nothing' {
        $result = Invoke-Setup $script:Checkout @('nope', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 2
        $result.Error | Should -Match 'unknown tool: nope'
        $script:Prefix | Should -Not -Exist
    }

    It 'rejects a prefix containing a semicolon with exit code 2' {
        $result = Invoke-Setup $script:Checkout @('-Prefix', "$($script:Prefix);x")
        $result.ExitCode | Should -Be 2
    }

    It 'converts a CRLF tool to LF and drops the UTF-8 BOM' {
        $result = Invoke-Setup $script:Checkout @('alpha', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        $bytes = [IO.File]::ReadAllBytes((Join-Path $script:Prefix 'alpha'))
        $bytes -contains [byte]13 | Should -BeFalse
        $bytes[0] | Should -Be ([byte][char]'#')
        [Text.Encoding]::UTF8.GetString($bytes) | Should -Be "#!/usr/bin/env bash`necho 'alpha 1.2.3'`n"
        ($result.Output -join "`n") | Should -Match 'converting to LF'
    }

    It 'copies the .cmd shim byte for byte (CRLF kept)' {
        $result = Invoke-Setup $script:Checkout @('alpha', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        $source = [IO.File]::ReadAllBytes((Join-Path $script:Checkout 'bin/alpha.cmd'))
        $installed = [IO.File]::ReadAllBytes((Join-Path $script:Prefix 'alpha.cmd'))
        [Convert]::ToBase64String($installed) | Should -Be ([Convert]::ToBase64String($source))
    }

    It 'leaves an LF tool unchanged' {
        $result = Invoke-Setup $script:Checkout @('beta', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        $source = [IO.File]::ReadAllBytes((Join-Path $script:Checkout 'bin/beta'))
        $installed = [IO.File]::ReadAllBytes((Join-Path $script:Prefix 'beta'))
        [Convert]::ToBase64String($installed) | Should -Be ([Convert]::ToBase64String($source))
    }

    It 'reinstalls over an existing install and leaves no temp files' {
        (Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)).ExitCode | Should -Be 0
        (Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)).ExitCode | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Prefix -Filter '*.tmp.*').Count | Should -Be 0
    }

    It 'uses FERRYHAND_PREFIX when -Prefix is not given' {
        $env:FERRYHAND_PREFIX = $script:Prefix
        try {
            $result = Invoke-Setup $script:Checkout @('beta')
        } finally {
            Remove-Item -Path Env:FERRYHAND_PREFIX
        }
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'beta' | Should -Exist
    }

    It 'verifies each installed tool with --version through bash' -Skip:(-not $script:HasBash) {
        $result = Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        ($result.Output -join "`n") | Should -Match 'alpha 1\.2\.3'
        ($result.Output -join "`n") | Should -Match 'beta 0\.1\.0'
    }

    It 'fails with exit code 1 when an installed tool does not run' -Skip:(-not $script:HasBash) {
        [IO.File]::WriteAllText((Join-Path $script:Checkout 'bin/beta'), "#!/usr/bin/env bash`nexit 3`n")
        $result = Invoke-Setup $script:Checkout @('beta', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 1
        $result.Error | Should -Match "beta failed to run '--version'"
    }

    It 'skips a file ferryhand did not install, installs the rest, and exits 1' {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        New-Item -ItemType Directory -Path $script:Prefix -Force | Out-Null
        $foreign = Join-Path $script:Prefix 'alpha'
        $foreignBytes = $utf8.GetBytes("#!/bin/sh`necho someone else's alpha`n")
        [IO.File]::WriteAllBytes($foreign, $foreignBytes)
        $result = Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 1
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($foreign)) | Should -Be ([Convert]::ToBase64String($foreignBytes))
        Join-Path $script:Prefix 'alpha.cmd' | Should -Exist
        Join-Path $script:Prefix 'beta' | Should -Exist
        Join-Output $result.Output | Should -Match ('skipped ' + [regex]::Escape($foreign) + ': not installed by ferryhand \(use -Force to replace it\)')
        $result.Error | Should -Match 'skipped 1 file\(s\) that ferryhand did not install'
        $result.Error | Should -Match '-Force'
    }

    It 'skips a .cmd of the same name that does not run the tool' {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        New-Item -ItemType Directory -Path $script:Prefix -Force | Out-Null
        $foreign = Join-Path $script:Prefix 'alpha.cmd'
        [IO.File]::WriteAllBytes($foreign, $utf8.GetBytes("@echo off`r`necho someone else's shim`r`n"))
        $result = Invoke-Setup $script:Checkout @('alpha', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 1
        [IO.File]::ReadAllText($foreign) | Should -Match "someone else's shim"
        Join-Path $script:Prefix 'alpha' | Should -Exist
        Join-Output $result.Output | Should -Match ('skipped ' + [regex]::Escape($foreign) + ': not installed by ferryhand \(use -Force to replace it\)')
    }

    It '-Force replaces files ferryhand did not install' {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        New-Item -ItemType Directory -Path $script:Prefix -Force | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'alpha'), $utf8.GetBytes("#!/bin/sh`necho someone else's alpha`n"))
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'alpha.cmd'), $utf8.GetBytes("@echo off`r`necho someone else's shim`r`n"))
        $result = Invoke-Setup $script:Checkout @('alpha', '-Prefix', $script:Prefix, '-Force')
        $result.ExitCode | Should -Be 0 -Because $result.Error
        [IO.File]::ReadAllText((Join-Path $script:Prefix 'alpha')) | Should -Be "#!/usr/bin/env bash`necho 'alpha 1.2.3'`n"
        $source = [IO.File]::ReadAllBytes((Join-Path $script:Checkout 'bin/alpha.cmd'))
        [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $script:Prefix 'alpha.cmd'))) | Should -Be ([Convert]::ToBase64String($source))
        ($result.Output -join "`n") | Should -Not -Match 'skipped'
    }

    It 'updates files an earlier ferryhand installed, without -Force' {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        New-Item -ItemType Directory -Path $script:Prefix -Force | Out-Null
        # An older tool names the project; an older shim used %~dp0.
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'alpha'), $utf8.GetBytes("#!/usr/bin/env bash`n# ferryhand alpha 1.0.0`n"))
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'alpha.cmd'), $utf8.GetBytes("@echo off`r`n`"%GITBASH%`" `"%~dp0alpha`" %*`r`n"))
        $result = Invoke-Setup $script:Checkout @('alpha', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        [IO.File]::ReadAllText((Join-Path $script:Prefix 'alpha')) | Should -Be "#!/usr/bin/env bash`necho 'alpha 1.2.3'`n"
        [IO.File]::ReadAllText((Join-Path $script:Prefix 'alpha.cmd')) | Should -Match ([regex]::Escape('"%HERE%alpha"'))
        ($result.Output -join "`n") | Should -Not -Match 'skipped'
    }

    It '-Force is not accepted with -Uninstall' {
        $result = Invoke-Setup $script:Checkout @('-Uninstall', '-Force', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Not -Be 0
    }

    It '-Uninstall removes exactly the tools and their shims' {
        (Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)).ExitCode | Should -Be 0
        $other = Join-Path $script:Prefix 'claude.exe'
        Set-Content -LiteralPath $other -Value 'someone else'
        $result = Invoke-Setup $script:Checkout @('-Uninstall', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'alpha' | Should -Not -Exist
        Join-Path $script:Prefix 'alpha.cmd' | Should -Not -Exist
        Join-Path $script:Prefix 'beta' | Should -Not -Exist
        $other | Should -Exist
    }

    It '-Uninstall keeps files of the same name that ferryhand did not install' {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        New-Item -ItemType Directory -Path $script:Prefix -Force | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'alpha'), $utf8.GetBytes("#!/bin/sh`necho someone else's alpha`n"))
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'alpha.cmd'), $utf8.GetBytes("@echo off`r`necho someone else's shim`r`n"))
        [IO.File]::WriteAllBytes((Join-Path $script:Prefix 'beta'), $utf8.GetBytes("#!/bin/sh`n# an older ferryhand beta`n"))
        $result = Invoke-Setup $script:Checkout @('-Uninstall', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'alpha' | Should -Exist
        Join-Path $script:Prefix 'alpha.cmd' | Should -Exist
        Join-Path $script:Prefix 'beta' | Should -Not -Exist
        $output = Join-Output $result.Output
        $output | Should -Match ('kept ' + [regex]::Escape((Join-Path $script:Prefix 'alpha')) + ': it was not installed by ferryhand')
        $output | Should -Match ('kept ' + [regex]::Escape((Join-Path $script:Prefix 'alpha.cmd')) + ': it was not installed by ferryhand')
    }

    It '-Uninstall of one tool keeps the others' {
        (Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)).ExitCode | Should -Be 0
        $result = Invoke-Setup $script:Checkout @('alpha', '-Uninstall', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'alpha' | Should -Not -Exist
        Join-Path $script:Prefix 'beta' | Should -Exist
    }

    It '-Uninstall with nothing installed succeeds' {
        $result = Invoke-Setup $script:Checkout @('-Uninstall', '-Prefix', $script:Prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        ($result.Output -join "`n") | Should -Match 'nothing to remove'
    }

    It '-WhatIf makes no changes on install' {
        $result = Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix, '-WhatIf')
        $result.ExitCode | Should -Be 0 -Because $result.Error
        $script:Prefix | Should -Not -Exist
    }

    It '-WhatIf makes no changes on uninstall' {
        (Invoke-Setup $script:Checkout @('-Prefix', $script:Prefix)).ExitCode | Should -Be 0
        $result = Invoke-Setup $script:Checkout @('-Uninstall', '-Prefix', $script:Prefix, '-WhatIf')
        $result.ExitCode | Should -Be 0 -Because $result.Error
        Join-Path $script:Prefix 'alpha' | Should -Exist
        Join-Path $script:Prefix 'alpha.cmd' | Should -Exist
    }

    It 'fails with exit code 1 when bin/ has no tools' {
        Get-ChildItem -LiteralPath (Join-Path $script:Checkout 'bin') -File | Remove-Item
        $result = Invoke-Setup $script:Checkout @('-List')
        $result.ExitCode | Should -Be 1
        $result.Error | Should -Match 'no tools found'
    }
}

Describe 'setup.ps1 on the real checkout' {
    It 'installs and uninstalls the tools in bin/, ferryhand included' {
        $prefix = Join-Path $TestDrive 'real-prefix'
        $result = Invoke-Setup $script:RepoRoot @('-Prefix', $prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        foreach ($name in 'ferryhand', 'ferryhand.cmd', 'move-claude', 'move-claude.cmd') {
            Join-Path $prefix $name | Should -Exist
        }
        foreach ($name in 'ferryhand', 'move-claude') {
            [IO.File]::ReadAllBytes((Join-Path $prefix $name)) -contains [byte]13 | Should -BeFalse
        }
        (Invoke-Setup $script:RepoRoot @('-Uninstall', '-Prefix', $prefix)).ExitCode | Should -Be 0
        @(Get-ChildItem -LiteralPath $prefix).Count | Should -Be 0
    }

    It 'verifies ferryhand with --version, and the installed ferryhand lists move-claude' -Skip:(-not $script:HasBash) {
        $prefix = Join-Path $TestDrive 'real-prefix-bash'
        $result = Invoke-Setup $script:RepoRoot @('-Prefix', $prefix)
        $result.ExitCode | Should -Be 0 -Because $result.Error
        ($result.Output -join "`n") | Should -Match 'ferryhand \d+\.\d+\.\d+'
        $list = Invoke-Native $script:BashPath @((Join-Path $prefix 'ferryhand'), 'list')
        $list.ExitCode | Should -Be 0 -Because $list.Output
        $list.Output | Should -Match '(?m)^\s+move-claude\s'
    }
}

Describe 'the .cmd shims in bin/' {
    BeforeDiscovery {
        $script:ShimCases = @(Get-ChildItem -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'bin') -File |
                Where-Object { $_.Name -notmatch '\.' } |
                ForEach-Object { @{ Tool = $_.Name } })
    }

    BeforeAll {
        $script:BinDir = Join-Path $script:RepoRoot 'bin'
    }

    It 'bin/<Tool>.cmd exists, is ASCII with CRLF line endings, and runs %HERE%<Tool>' -TestCases $script:ShimCases {
        $path = Join-Path $script:BinDir "$Tool.cmd"
        $path | Should -Exist
        $bytes = [IO.File]::ReadAllBytes($path)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
        $text = [Text.Encoding]::ASCII.GetString($bytes)
        $text | Should -Match "`r`n$"
        ($text -replace "`r`n", '') | Should -Not -Match "[`r`n]"
        $text | Should -Match ([regex]::Escape("`"%HERE%$Tool`" %*"))
    }

    It 'takes its folder from a called subroutine, not from %~dp0 in the main body' {
        # When cmd finds a batch file on the PATH through a quoted name, %~dp0
        # (and %~f0) in the main body can point at the current folder; inside a
        # called label, %~dp0 is the folder of the batch file.
        $text = [IO.File]::ReadAllText((Join-Path $script:BinDir 'move-claude.cmd'))
        $label = $text.IndexOf("`r`n:here`r`n", [StringComparison]::Ordinal)
        $label | Should -BeGreaterThan 0
        $main = $text.Substring(0, $label)
        $sub = $text.Substring($label)
        @($main -split "`r`n" | Where-Object { $_ -notmatch '^rem ' -and $_.Contains('%~') -and $_ -match '%~[a-z]*0' }).Count | Should -Be 0
        $main | Should -Match '(?m)^call :here\r$'
        $main.IndexOf('call :here', [StringComparison]::Ordinal) | Should -BeLessThan $main.IndexOf('%HERE%', [StringComparison]::Ordinal)
        $main | Should -Match '(?m)^exit /b %errorlevel%\r$'
        $sub | Should -Match ([regex]::Escape("`r`n:here`r`nset `"HERE=%~dp0`"`r`ngoto :eof`r`n"))
    }

    It 'bin/<Tool>.cmd is the move-claude shim with only the tool name changed' -TestCases $script:ShimCases {
        $reference = [IO.File]::ReadAllText((Join-Path $script:BinDir 'move-claude.cmd'))
        $shim = [IO.File]::ReadAllText((Join-Path $script:BinDir "$Tool.cmd"))
        $shim.Replace($Tool, 'TOOL') | Should -BeExactly $reference.Replace('move-claude', 'TOOL')
    }

    It 'looks for bash.exe only in PATH folders, never in the current folder or through PATHEXT' {
        $text = [IO.File]::ReadAllText((Join-Path $script:BinDir 'move-claude.cmd'))
        $text | Should -Match ([regex]::Escape('where "$PATH:bash.exe"'))
        $text | Should -Not -Match 'where bash[ "]'
        $text | Should -Match ([regex]::Escape('if /i "%%~nxB"=="bash.exe"'))
        $text | Should -Match 'WindowsApps'
    }

    It 'looks up Git Bash in the order setup.ps1 uses' {
        $text = [IO.File]::ReadAllText((Join-Path $script:BinDir 'move-claude.cmd'))
        $order = 'CLAUDE_CODE_GIT_BASH_PATH%"', 'SOFTWARE\GitForWindows', '%ProgramFiles%\Git', '%ProgramW6432%\Git', '%ProgramFiles(x86)%\Git', '%LOCALAPPDATA%\Programs\Git', '$PATH:bash.exe'
        $positions = @($order | ForEach-Object { $text.IndexOf($_, [StringComparison]::Ordinal) })
        $positions | Should -Not -Contain -1
        for ($i = 1; $i -lt $positions.Count; $i++) {
            $positions[$i] | Should -BeGreaterThan $positions[$i - 1] -Because "$($order[$i]) must come after $($order[$i - 1])"
        }
        $text.IndexOf('HKLM HKCU', [StringComparison]::Ordinal) | Should -BeGreaterThan -1
    }
}

Describe 'setup.ps1 outside Windows' {
    It 'points to setup.sh and exits 1 without the test switch' -Skip:([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $env:FERRYHAND_SETUP_TEST = ''
        try {
            $result = Invoke-Setup $script:RepoRoot @('-List')
        } finally {
            $env:FERRYHAND_SETUP_TEST = '1'
        }
        $result.ExitCode | Should -Be 1
        $result.Error | Should -Match 'setup\.sh'
    }
}
