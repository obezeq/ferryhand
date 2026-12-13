#Requires -Version 5.1

<#
.SYNOPSIS
    Install or uninstall the ferryhand tools on Windows.

.DESCRIPTION
    setup.ps1 is the Windows installer for ferryhand. It copies every tool in
    bin\ (or only the ones named with -Tool) into a folder on your Path, together
    with its .cmd shim, so the tools work from PowerShell, cmd and Git Bash.

    The tools are Bash scripts, so Git for Windows (Git Bash) is required. The
    installer looks for bash.exe in this order: $env:CLAUDE_CODE_GIT_BASH_PATH,
    the Git for Windows registry key (HKLM, then HKCU), Program Files, Program
    Files (x86), %LOCALAPPDATA%\Programs\Git, and finally bash on the Path
    (skipping the WSL launcher in System32).

    Each tool is written with LF line endings (UTF-8, no BOM), even when the
    checkout has CRLF line endings. Each .cmd shim is copied unchanged.

    A file of the same name in the install folder that ferryhand did not
    install (someone else's program) is never overwritten: setup.ps1 skips it
    with a warning, installs the rest, and exits with code 1. Use -Force to
    replace such files. Files an earlier setup.ps1 or setup.sh installed are
    always updated.

    The install folder is added to your user Path only with your consent (-Yes,
    or answering the prompt), never when -NoModifyPath is given, never twice,
    and never to the machine Path.

    setup.ps1 does not need administrator rights. In an elevated session it
    warns and asks before going on (or goes on with -Yes): if you elevated
    with another account, its profile and user Path would get the tools.

    Works in Windows PowerShell 5.1 and PowerShell 7+. On Linux and macOS, use
    setup.sh instead. If script execution is disabled on your machine, run:

        powershell -ExecutionPolicy Bypass -File .\setup.ps1

    The bypass applies only to that one PowerShell process; it does not change
    your execution policy.

.PARAMETER Tool
    The tools to install or uninstall (default: every tool in bin\). Run with
    -List to see them. Several names can be given as an array or as one
    comma-separated string.

.PARAMETER Prefix
    The install folder. Default: $env:FERRYHAND_PREFIX if set, otherwise
    $env:USERPROFILE\.local\bin (the folder Claude Code's native Windows
    installer also uses).

.PARAMETER Uninstall
    Remove the tools and their .cmd shims from the install folder. A file of
    the same name that ferryhand did not install is kept, with a warning. If
    the folder is then empty, offer to remove it from your user Path.

.PARAMETER List
    List the available tools and exit.

.PARAMETER Yes
    Answer yes to prompts (adding the install folder to, or removing it from,
    your user Path, and going on in an elevated session).

.PARAMETER NoModifyPath
    Never change your user Path. setup.ps1 prints the command to do it yourself.

.PARAMETER Force
    Replace a file of the same name in the install folder even if ferryhand did
    not install it. Without -Force, such a file is skipped with a warning and
    setup.ps1 exits with code 1 once the other tools are installed.

.EXAMPLE
    .\setup.ps1

    Install every tool into $env:USERPROFILE\.local\bin and ask before adding
    that folder to your user Path.

.EXAMPLE
    .\setup.ps1 move-claude -Yes

    Install only move-claude and add the install folder to your user Path
    without asking.

.EXAMPLE
    .\setup.ps1 -Prefix D:\tools -NoModifyPath -WhatIf

    Show what would be installed into D:\tools, without changing anything.

.EXAMPLE
    .\setup.ps1 move-claude -Force

    Install move-claude, replacing a move-claude or move-claude.cmd in the
    install folder that ferryhand did not install.

.EXAMPLE
    .\setup.ps1 -Uninstall

    Remove every installed tool and its .cmd shim.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\setup.ps1 -Yes

    Install when running scripts is disabled. The bypass applies only to this
    process.

.INPUTS
    None. You cannot pipe objects to setup.ps1.

.OUTPUTS
    System.String. With -List, the names of the available tools. Progress
    messages go to the information stream (hide them with -InformationAction
    SilentlyContinue).

.NOTES
    Exit codes: 0 success, 1 error (including a file skipped because
    ferryhand did not install it; see -Force), 2 usage error (an unknown tool
    or an invalid prefix). Parameter errors that PowerShell itself reports (an
    unknown parameter, -List with -Uninstall) exit with 1 under -File.
    Supports -WhatIf and -Confirm.

.LINK
    https://github.com/obezeq/ferryhand
#>
[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    [Parameter(ParameterSetName = 'Install', Position = 0)]
    [Parameter(ParameterSetName = 'Uninstall', Position = 0)]
    [ValidateNotNullOrEmpty()]
    [string[]] $Tool,

    [Parameter(ParameterSetName = 'Install')]
    [Parameter(ParameterSetName = 'Uninstall')]
    [ValidateNotNullOrEmpty()]
    [string] $Prefix,

    [Parameter(ParameterSetName = 'Uninstall', Mandatory)]
    [switch] $Uninstall,

    [Parameter(ParameterSetName = 'List', Mandatory)]
    [switch] $List,

    [Parameter(ParameterSetName = 'Install')]
    [Parameter(ParameterSetName = 'Uninstall')]
    [switch] $Yes,

    [Parameter(ParameterSetName = 'Install')]
    [Parameter(ParameterSetName = 'Uninstall')]
    [switch] $NoModifyPath,

    [Parameter(ParameterSetName = 'Install')]
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# Application control (AppLocker, WDAC) runs unsigned scripts in
# ConstrainedLanguage mode, where the .NET calls below are blocked. Check this
# first, with nothing but cmdlets.
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Warning "setup.ps1 cannot run in $($ExecutionContext.SessionState.LanguageMode) mode (set by an application control policy). Install from Git Bash with ./setup.sh instead."
    exit 1
}
# Show progress messages unless the caller chose otherwise (-InformationAction).
if (-not $PSBoundParameters.ContainsKey('InformationAction')) {
    $InformationPreference = 'Continue'
}

$script:ProgName = 'setup.ps1'
$script:GitForWindowsUrl = 'https://git-scm.com/download/win'
# Hidden switch for the test suite (tests/setup.Tests.ps1): Git Bash becomes
# optional, every Path change is skipped, and Linux/macOS pwsh is allowed, so
# the copy logic can be tested anywhere. Not meant for users.
$script:TestMode = ($env:FERRYHAND_SETUP_TEST -eq '1')

# ---------------------------------------------------------------- output

function Write-Step([string] $Message) { Write-Information "==> $Message" }
function Write-Ok([string] $Message) { Write-Information "  ok: $Message" }
function Write-Detail([string] $Message) { Write-Information "    $Message" }

function Write-ErrorLine([string] $Message) {
    [Console]::Error.WriteLine("$($script:ProgName): error: $Message")
}

function Exit-WithError([string] $Message) {
    Write-ErrorLine $Message
    exit 1
}

function Exit-WithUsageError([string] $Message) {
    Write-ErrorLine $Message
    [Console]::Error.WriteLine("Try 'Get-Help .\$($script:ProgName) -Detailed' for usage.")
    exit 2
}

# ---------------------------------------------------------------- helpers

function Test-WindowsHost {
    # $IsWindows does not exist in Windows PowerShell 5.1.
    return [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
}

function Get-AvailableTool([string] $BinDir) {
    # A tool is a file in bin\ whose name has no extension (the .cmd shims and
    # anything else with a dot are skipped).
    $names = @(Get-ChildItem -LiteralPath $BinDir -File |
            Where-Object { $_.Name -notmatch '\.' } |
            ForEach-Object { $_.Name })
    [Array]::Sort($names, [StringComparer]::Ordinal)
    return , $names
}

function Resolve-ToolSelection([string[]] $Requested, [string[]] $Available) {
    if (-not $Requested) { return , $Available }
    $selected = New-Object System.Collections.Generic.List[string]
    # With powershell -File, "-Tool a,b" arrives as the single string "a,b".
    foreach ($name in @($Requested | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() })) {
        if (-not $name) { continue }
        $match = @($Available | Where-Object { $_ -eq $name })
        if ($match.Count -eq 0) {
            Exit-WithUsageError "unknown tool: $name (available: $($Available -join ' '))"
        }
        if (-not $selected.Contains($match[0])) { $selected.Add($match[0]) }
    }
    if ($selected.Count -eq 0) { Exit-WithUsageError 'no tool named' }
    return , $selected.ToArray()
}

function Resolve-InstallPrefix([string] $Requested) {
    $value = $Requested
    if (-not $value) { $value = $env:FERRYHAND_PREFIX }
    if (-not $value) {
        $profileDir = $env:USERPROFILE
        if (-not $profileDir) { $profileDir = [Environment]::GetFolderPath('UserProfile') }
        $value = [IO.Path]::Combine($profileDir, '.local', 'bin')
    }
    $value = [Environment]::ExpandEnvironmentVariables($value.Trim().Trim('"'))
    if (-not $value) { Exit-WithUsageError 'empty prefix' }
    if ($value.Contains(';')) { Exit-WithUsageError "the prefix must not contain ';': $value" }
    # Resolve relative paths and ~ against the PowerShell location (not the
    # process directory, which .NET would use).
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($value)
    $root = [IO.Path]::GetPathRoot($full)
    if ($full.Length -gt $root.Length) { $full = $full.TrimEnd('\', '/') }
    return $full
}

function Find-GitBash {
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:CLAUDE_CODE_GIT_BASH_PATH) {
        if ([IO.File]::Exists($env:CLAUDE_CODE_GIT_BASH_PATH)) {
            return $env:CLAUDE_CODE_GIT_BASH_PATH
        }
        Write-Warning "CLAUDE_CODE_GIT_BASH_PATH is set but '$($env:CLAUDE_CODE_GIT_BASH_PATH)' does not exist; looking elsewhere"
    }
    foreach ($key in 'HKLM:\SOFTWARE\GitForWindows', 'HKCU:\SOFTWARE\GitForWindows') {
        try {
            $installPath = Get-ItemPropertyValue -LiteralPath $key -Name 'InstallPath' -ErrorAction Stop
            if ($installPath) { $candidates.Add([IO.Path]::Combine($installPath, 'bin', 'bash.exe')) }
        } catch {
            Write-Verbose "no Git for Windows install recorded in $key"
        }
    }
    # ProgramW6432 is the 64-bit Program Files, also from a 32-bit PowerShell.
    foreach ($base in $env:ProgramFiles, $env:ProgramW6432, ${env:ProgramFiles(x86)}) {
        if ($base) { $candidates.Add([IO.Path]::Combine($base, 'Git', 'bin', 'bash.exe')) }
    }
    if ($env:LOCALAPPDATA) {
        $candidates.Add([IO.Path]::Combine($env:LOCALAPPDATA, 'Programs', 'Git', 'bin', 'bash.exe'))
    }
    # [IO.File]::Exists never throws, even for a malformed path.
    foreach ($candidate in $candidates) {
        if ([IO.File]::Exists($candidate)) { return $candidate }
    }
    # Last resort: bash on the Path, skipping the WSL launcher (System32) and
    # the Microsoft Store app aliases (WindowsApps), which are not Git Bash.
    foreach ($command in @(Get-Command -Name 'bash' -CommandType Application -All -ErrorAction SilentlyContinue)) {
        if ($command.Path -notmatch '\\(System32|SysNative|SysWOW64|WindowsApps)\\') {
            return $command.Path
        }
    }
    return $null
}

function Invoke-NativeCapture([string] $FilePath, [string[]] $ArgumentList) {
    # Windows PowerShell 5.1 turns native stderr into terminating errors when
    # $ErrorActionPreference is Stop, so relax it for this call only.
    $ErrorActionPreference = 'Continue'
    $output = & $FilePath @ArgumentList 2>&1 | ForEach-Object { "$_" }
    return [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = (@($output) -join "`n").Trim()
    }
}

function ConvertTo-LfByte([byte[]] $Bytes) {
    # Drop a UTF-8 BOM (it would break the #! line) and every CR byte, which
    # turns CRLF (autocrlf checkouts, zip downloads) into LF. Byte-level, so
    # the text encoding is never touched.
    $start = 0
    if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) {
        $start = 3
    }
    $stream = New-Object System.IO.MemoryStream ($Bytes.Length)
    for ($i = $start; $i -lt $Bytes.Length; $i++) {
        if ($Bytes[$i] -ne 13) { $stream.WriteByte($Bytes[$i]) }
    }
    return , $stream.ToArray()
}

function Install-ToolFile {
    # Returns $true if the file was written, $false if -WhatIf or a -Confirm
    # answer of No skipped it.
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [string] $Source,
        [Parameter(Mandatory)] [string] $Destination,
        [switch] $NormalizeLineEndings
    )
    if (-not $PSCmdlet.ShouldProcess($Destination, "Install $(Split-Path -Leaf $Source)")) { return $false }
    $bytes = [IO.File]::ReadAllBytes($Source)
    if ($NormalizeLineEndings) {
        if ([Array]::IndexOf($bytes, [byte]13) -ge 0) {
            Write-Detail "$(Split-Path -Leaf $Source) has CRLF line endings; converting to LF"
        }
        $bytes = ConvertTo-LfByte $bytes
    }
    # Write a temp file next to the destination, then swap it in, so a failed
    # copy never leaves a half-written tool behind.
    $temp = "$Destination.tmp.$PID"
    try {
        [IO.File]::WriteAllBytes($temp, $bytes)
        if ([IO.File]::Exists($Destination)) { [IO.File]::Delete($Destination) }
        [IO.File]::Move($temp, $Destination)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
    return $true
}

function New-InstallDirectory {
    # Returns $true if the directory exists (now), $false if -WhatIf or a
    # -Confirm answer of No skipped creating it.
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [string] $Path)
    if (Test-Path -LiteralPath $Path -PathType Container) { return $true }
    if (-not $PSCmdlet.ShouldProcess($Path, 'Create directory')) { return $false }
    [void][IO.Directory]::CreateDirectory($Path)
    return $true
}

function Test-InstalledByFerryhand {
    # The same test as setup.sh's is_ours, so neither an install (without
    # -Force) nor -Uninstall touches someone else's program that happens to
    # share a tool's name: a tool counts as ours if it names the project or
    # matches bin\<tool> with LF line endings (what Install-ToolFile writes); a
    # .cmd shim if it runs "%HERE%<tool>" (or "%~dp0<tool>", as shims before
    # the :here subroutine did).
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [Parameter(Mandatory)] [string] $ToolName,
        [Parameter(Mandatory)] [string] $BinDir,
        [switch] $Shim
    )
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
    } catch {
        Write-Verbose "cannot read ${Path}: $($_.Exception.Message)"
        return $false
    }
    # Latin-1 maps each byte to one character, so this is a byte-level search
    # that works whatever the file's encoding.
    $text = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
    if ($Shim) { return $text.Contains("%HERE%$ToolName`"") -or $text.Contains("%~dp0$ToolName`"") }
    if ($text.Contains('ferryhand')) { return $true }
    $source = [IO.Path]::Combine($BinDir, $ToolName)
    if (-not [IO.File]::Exists($source)) { return $false }
    $expected = ConvertTo-LfByte ([IO.File]::ReadAllBytes($source))
    return [Convert]::ToBase64String($expected) -ceq [Convert]::ToBase64String($bytes)
}

function Remove-ToolFile {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)] [string] $Path)
    if ($PSCmdlet.ShouldProcess($Path, 'Remove file')) {
        [IO.File]::Delete($Path)
        return $true
    }
    return $false
}

function Test-Elevated {
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not (Test-WindowsHost)) { return $false }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } finally {
        $identity.Dispose()
    }
}

function Confirm-AdminSession {
    # Returns $true to go on. setup.ps1 never needs administrator rights, and
    # elevating with another account (an over-the-shoulder UAC prompt) points
    # USERPROFILE and HKCU at that account: the tools and the Path change would
    # land in the administrator's profile, not the user's.
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    if (-not (Test-Elevated)) { return $true }
    Write-Warning 'This PowerShell runs as administrator, and setup.ps1 does not need administrator rights.'
    Write-Warning "If you elevated with another account, the tools and the Path change go to that account's profile ($env:USERPROFILE) and user Path (HKCU), not yours. Run setup.ps1 from a PowerShell that is not elevated instead."
    if ($WhatIfPreference) { return $true }
    return (Read-Consent 'Continue as administrator?')
}

function Read-Consent([string] $Question) {
    if ($Yes) { return $true }
    if ([Console]::IsInputRedirected) { return $false }
    $choices = New-Object 'System.Collections.ObjectModel.Collection[System.Management.Automation.Host.ChoiceDescription]'
    $choices.Add((New-Object System.Management.Automation.Host.ChoiceDescription '&Yes', 'Yes'))
    $choices.Add((New-Object System.Management.Automation.Host.ChoiceDescription '&No', 'No'))
    try {
        return ($Host.UI.PromptForChoice('', $Question, $choices, 1) -eq 0)
    } catch {
        # A non-interactive host (-NonInteractive, CI) cannot prompt: treat as no.
        return $false
    }
}

# ---------------------------------------------------------------- user Path

function ConvertTo-PathKey([string] $Entry) {
    # Comparison key for a Path entry: env vars expanded, quotes and trailing
    # separators removed. Windows paths are case-insensitive.
    $value = [Environment]::ExpandEnvironmentVariables($Entry).Trim().Trim('"')
    if ($value.Length -gt 3) { $value = $value.TrimEnd('\', '/') }
    return $value.ToLowerInvariant()
}

function Test-PathListContain([string] $PathList, [string] $Directory) {
    if (-not $PathList) { return $false }
    $wanted = ConvertTo-PathKey $Directory
    foreach ($entry in $PathList.Split(';')) {
        if ($entry -and (ConvertTo-PathKey $entry) -eq $wanted) { return $true }
    }
    return $false
}

function Get-UserPathRaw {
    # Read HKCU\Environment\Path without expanding %VARIABLES%, so writing it
    # back keeps entries such as %USERPROFILE%\bin intact.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    if ($null -eq $key) { return [pscustomobject]@{ Value = ''; Kind = 'ExpandString' } }
    try {
        if ($key.GetValueNames() -notcontains 'Path') {
            return [pscustomobject]@{ Value = ''; Kind = 'ExpandString' }
        }
        return [pscustomobject]@{
            Value = [string] $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            Kind  = [string] $key.GetValueKind('Path')
        }
    } finally {
        $key.Close()
    }
}

function Set-UserPathRaw {
    [CmdletBinding(SupportsShouldProcess)]
    param([AllowEmptyString()] [string] $Value, [string] $Kind, [string] $Action)
    if (-not $PSCmdlet.ShouldProcess('user Path (HKCU\Environment)', $Action)) { return $false }
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
    try {
        $valueKind = [Microsoft.Win32.RegistryValueKind]::ExpandString
        if ($Kind -eq 'String' -and -not $Value.Contains('%')) {
            $valueKind = [Microsoft.Win32.RegistryValueKind]::String
        }
        $key.SetValue('Path', $Value, $valueKind)
    } finally {
        $key.Close()
    }
    # Tell Explorer and other programs that the environment changed: .NET
    # broadcasts WM_SETTINGCHANGE after every user-level variable change, so
    # deleting a variable that does not exist is enough (no Add-Type needed).
    [Environment]::SetEnvironmentVariable('FERRYHAND_SETUP_REFRESH', $null, 'User')
    return $true
}

function Add-SessionPath([string] $Directory) {
    if (-not (Test-PathListContain $env:Path $Directory)) {
        $env:Path = ("$env:Path".TrimEnd(';') + ';' + $Directory).TrimStart(';')
    }
}

function Write-ManualPathHint([string] $Directory) {
    Write-Detail "To add $Directory later, run .\setup.ps1 -Yes, or add it under"
    Write-Detail "'Path' in the Environment Variables dialog: rundll32 sysdm.cpl,EditEnvironmentVariables"
}

function Get-MachinePath {
    # Read only: setup.ps1 never changes the machine Path.
    return [Environment]::GetEnvironmentVariable('Path', 'Machine')
}

function Register-UserPath([string] $Directory) {
    $current = Get-UserPathRaw
    if ((Test-PathListContain $current.Value $Directory) -or (Test-PathListContain (Get-MachinePath) $Directory)) {
        Add-SessionPath $Directory
        Write-Ok "$Directory is on your Path"
        return
    }
    Write-Step "$Directory is not on your Path"
    if ($NoModifyPath) {
        Write-Detail 'Not changing your Path (-NoModifyPath).'
        Write-ManualPathHint $Directory
        return
    }
    if (-not $WhatIfPreference -and -not (Read-Consent "Add $Directory to your user Path?")) {
        Write-Detail 'Not changing your Path.'
        Write-ManualPathHint $Directory
        return
    }
    $newValue = $current.Value.TrimEnd(';')
    if ($newValue) { $newValue += ';' }
    $newValue += $Directory
    if (Set-UserPathRaw -Value $newValue -Kind $current.Kind -Action "Add $Directory") {
        Add-SessionPath $Directory
        Write-Ok "added $Directory to your user Path (open a new terminal to pick it up)"
    }
}

function Unregister-UserPath([string] $Directory) {
    $current = Get-UserPathRaw
    if (-not (Test-PathListContain $current.Value $Directory)) { return }
    if (Test-Path -LiteralPath $Directory -PathType Container) {
        if (@(Get-ChildItem -LiteralPath $Directory -Force).Count -gt 0) {
            Write-Detail "$Directory is not empty; leaving it on your Path"
            return
        }
    }
    if ($NoModifyPath) {
        Write-Detail "$Directory is still on your user Path (-NoModifyPath given)"
        return
    }
    if (-not $WhatIfPreference -and -not (Read-Consent "Remove $Directory from your user Path?")) {
        Write-Detail "Leaving $Directory on your user Path"
        return
    }
    $wanted = ConvertTo-PathKey $Directory
    $kept = @($current.Value.Split(';') | Where-Object { -not $_ -or (ConvertTo-PathKey $_) -ne $wanted })
    if (Set-UserPathRaw -Value ($kept -join ';') -Kind $current.Kind -Action "Remove $Directory") {
        $env:Path = (@("$env:Path".Split(';') | Where-Object { -not $_ -or (ConvertTo-PathKey $_) -ne $wanted }) -join ';')
        Write-Ok "removed $Directory from your user Path"
    }
}

# ---------------------------------------------------------------- actions

function Invoke-Uninstall([string[]] $Tools, [string] $Directory, [string] $BinDir) {
    Write-Step "Uninstalling from ${Directory}: $($Tools -join ' ')"
    $removed = $false
    foreach ($name in $Tools) {
        foreach ($isShim in $false, $true) {
            $file = [IO.Path]::Combine($Directory, $(if ($isShim) { "$name.cmd" } else { $name }))
            if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
            if (Test-InstalledByFerryhand -Path $file -ToolName $name -BinDir $BinDir -Shim:$isShim) {
                if (Remove-ToolFile -Path $file) { Write-Ok "removed $file" }
                $removed = $true
            } else {
                Write-Warning "kept ${file}: it was not installed by ferryhand"
            }
        }
    }
    if (-not $removed) { Write-Detail "nothing to remove in $Directory" }
    if ($script:TestMode) {
        Write-Detail 'test mode: not checking your Path'
    } else {
        Unregister-UserPath $Directory
    }
    Write-Detail 'Your backups and agent folders were left untouched.'
}

function Test-InstallAllowed {
    # Returns $true if Install-ToolFile may write $Destination: it does not
    # exist, ferryhand installed it, or -Force was given. Otherwise warns.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)] [string] $Destination,
        [Parameter(Mandatory)] [string] $ToolName,
        [Parameter(Mandatory)] [string] $BinDir,
        [switch] $Shim
    )
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { return $true }
    if (Test-InstalledByFerryhand -Path $Destination -ToolName $ToolName -BinDir $BinDir -Shim:$Shim) { return $true }
    if ($Force) {
        Write-Detail "replacing $Destination, which ferryhand did not install (-Force)"
        return $true
    }
    Write-Warning "skipped ${Destination}: not installed by ferryhand (use -Force to replace it)"
    return $false
}

function Invoke-Install([string[]] $Tools, [string] $Directory, [string] $BinDir) {
    # Returns the files skipped because ferryhand did not install them (see
    # Test-InstallAllowed); the caller exits with code 1 if there are any.
    $skipped = New-Object System.Collections.Generic.List[string]
    Write-Step 'Checking your system'
    Write-Detail "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))"
    $bash = $null
    if ($script:TestMode) {
        # Verify with whatever bash there is, but never fail for lack of one.
        Write-Detail 'test mode: Git Bash is optional'
        if (Test-WindowsHost) {
            $bash = Find-GitBash
        } else {
            $command = @(Get-Command -Name 'bash' -CommandType Application -ErrorAction SilentlyContinue)
            if ($command.Count -gt 0) { $bash = $command[0].Path }
        }
    } else {
        $bash = Find-GitBash
        if (-not $bash) {
            Exit-WithError "Git Bash not found. The tools are Bash scripts and need Git for Windows: $($script:GitForWindowsUrl) (or set CLAUDE_CODE_GIT_BASH_PATH to your bash.exe)"
        }
        Write-Ok "Git Bash: $bash"
    }

    Write-Step "Installing to ${Directory}: $($Tools -join ' ')"
    if (-not (New-InstallDirectory -Path $Directory) -and -not $WhatIfPreference) {
        Write-Step "Nothing was installed: $Directory was not created"
        return , $skipped.ToArray()
    }
    # Only what was really written (not skipped by -WhatIf or -Confirm) is
    # reported, verified and suggested.
    $installed = New-Object System.Collections.Generic.List[string]
    $installedShims = New-Object System.Collections.Generic.List[string]
    foreach ($name in $Tools) {
        $target = [IO.Path]::Combine($Directory, $name)
        if (-not (Test-InstallAllowed -Destination $target -ToolName $name -BinDir $BinDir)) {
            $skipped.Add($target)
        } elseif (Install-ToolFile -Source (Join-Path $BinDir $name) -Destination $target -NormalizeLineEndings) {
            Write-Ok "installed $target"
            $installed.Add($name)
        }
        $shim = Join-Path $BinDir "$name.cmd"
        if (Test-Path -LiteralPath $shim -PathType Leaf) {
            if (-not (Test-InstallAllowed -Destination "$target.cmd" -ToolName $name -BinDir $BinDir -Shim)) {
                $skipped.Add("$target.cmd")
            } elseif (Install-ToolFile -Source $shim -Destination "$target.cmd") {
                Write-Ok "installed $target.cmd (PowerShell/cmd shim)"
                $installedShims.Add($name)
            }
        } else {
            Write-Warning "bin\$name.cmd not found; skipping the PowerShell/cmd shim for $name"
        }
    }

    if ($WhatIfPreference) {
        Write-Detail 'WhatIf: skipping the --version check'
    } elseif ($installed.Count -eq 0 -and $installedShims.Count -eq 0) {
        Write-Step 'Nothing was installed'
        return , $skipped.ToArray()
    } elseif (-not $bash) {
        Write-Step 'Verifying'
        Write-Detail 'bash not found; skipping the --version check'
    } else {
        Write-Step 'Verifying'
        foreach ($name in $installed) {
            $result = Invoke-NativeCapture -FilePath $bash -ArgumentList @([IO.Path]::Combine($Directory, $name), '--version')
            if ($result.ExitCode -ne 0) {
                Exit-WithError "installed $name failed to run '--version': $($result.Output)"
            }
            Write-Ok $result.Output
        }
        if (-not $script:TestMode) {
            # The .cmd shims look for Git Bash on their own; make sure they find it.
            foreach ($name in $installedShims) {
                $shimTarget = [IO.Path]::Combine($Directory, "$name.cmd")
                # A shim is useless without its tool (kept from an earlier
                # install, or not), and must not run a tool ferryhand did not install.
                $toolTarget = [IO.Path]::Combine($Directory, $name)
                if ($skipped.Contains($toolTarget) -or -not (Test-Path -LiteralPath $toolTarget -PathType Leaf)) { continue }
                $result = Invoke-NativeCapture -FilePath $shimTarget -ArgumentList @('--version')
                if ($result.ExitCode -ne 0) {
                    Write-Warning "$name.cmd could not run Git Bash: $($result.Output)"
                    Write-Detail "Set CLAUDE_CODE_GIT_BASH_PATH to '$bash' so the shims find it:"
                    Write-Detail "  [Environment]::SetEnvironmentVariable('CLAUDE_CODE_GIT_BASH_PATH', '$bash', 'User')"
                }
            }
        }
    }

    if ($script:TestMode) {
        Write-Detail 'test mode: not checking your Path'
    } else {
        Register-UserPath $Directory
    }

    if ($WhatIfPreference) {
        Write-Step 'WhatIf: nothing was changed'
    } elseif ($skipped.Count -gt 0) {
        Write-Step "Done, except $($skipped.Count) skipped file(s) (see the warnings above)"
    } else {
        $example = $Tools[0]
        if ($installed.Count -gt 0) { $example = $installed[0] }
        Write-Step "Done. Try: $example --help (from PowerShell, cmd or Git Bash)"
    }
    return , $skipped.ToArray()
}

# ---------------------------------------------------------------- main

if (-not (Test-WindowsHost) -and -not $script:TestMode) {
    Write-ErrorLine 'setup.ps1 is the Windows installer. On Linux and macOS, run ./setup.sh instead.'
    exit 1
}
if (-not $PSScriptRoot) {
    Exit-WithError 'run setup.ps1 as a file from a full checkout of the repository (it reads the tools from bin\)'
}

try {
    $binDir = Join-Path $PSScriptRoot 'bin'
    if (-not (Test-Path -LiteralPath $binDir -PathType Container)) {
        Exit-WithError "no bin folder next to setup.ps1 ($binDir). Run it from a full checkout of the repository."
    }
    $available = Get-AvailableTool -BinDir $binDir
    if ($available.Count -eq 0) {
        Exit-WithError "no tools found in $binDir. Run setup.ps1 from a full checkout of the repository."
    }

    if ($List) {
        $available
        exit 0
    }

    $selected = Resolve-ToolSelection -Requested $Tool -Available $available
    $installDir = Resolve-InstallPrefix -Requested $Prefix

    if (-not $script:TestMode -and -not (Confirm-AdminSession)) {
        Exit-WithError 'stopped: run setup.ps1 from a PowerShell that is not elevated, or pass -Yes to go on as administrator'
    }

    if ($Uninstall) {
        Invoke-Uninstall -Tools $selected -Directory $installDir -BinDir $binDir
    } else {
        $skippedFiles = Invoke-Install -Tools $selected -Directory $installDir -BinDir $binDir
        if ($skippedFiles.Count -gt 0) {
            Exit-WithError "skipped $($skippedFiles.Count) file(s) that ferryhand did not install: $($skippedFiles -join ', '). Run again with -Force to replace them."
        }
    }
    exit 0
} catch {
    Exit-WithError $_.Exception.Message
}
