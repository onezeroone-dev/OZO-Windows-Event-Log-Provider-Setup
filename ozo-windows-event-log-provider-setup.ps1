#Requires -RunAsAdministrator
#Requires -Version 5.1
#Requires -PSEdition Desktop

<#PSScriptInfo
    .VERSION 1.0.1
    .GUID 0e6ba28d-02be-4527-9412-bc0547b1a2be
    .AUTHOR Andy Lievertz <alievertz@onezeroone.dev>
    .COMPANYNAME One Zero One
    .COPYRIGHT This script is released under the terms of the GNU General Public License ("GPL") version 2.0.
    .TAGS
    .LICENSEURI https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/LICENSE
    .PROJECTURI https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup
    .ICONURI
    .EXTERNALMODULEDEPENDENCIES
    .REQUIREDSCRIPTS
    .EXTERNALSCRIPTDEPENDENCIES
    .RELEASENOTES https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/CHANGELOG.md
    .PRIVATEDATA
#>

<#
    .SYNOPSIS
    See description.
    .DESCRIPTION
    A non-interactive script that creates a "One Zero One" Windows event log provider. Implementing this provider supports the optimal use of the New-OZOLogger function (available in the OZOLogger PowerShell Module).
    .PARAMETER Remove
    Removes the "One Zero One" provider.
    .LINK
    https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md
    .NOTES
    This script requires an x86 or x64 processor.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(HelpMessage='Removes the "One Zero One" provider')][Switch]$Remove
)
Set-StrictMode -Version Latest

# FUNCTIONS
Function Write-OZOProvider {
    <#
        .SYNOPSIS
        Writes a message to the One Zero One event log, or to the PowerShell log when that provider isn't registered.
        .PARAMETER Message
        The message to write.
        .PARAMETER Level
        Information, Warning or Error.
    #>
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Message,
        [Parameter(Mandatory = $false)][ValidateSet("Information", "Warning", "Error")][String] $Level = "Information"
    )
    # Map the level to the provider's event ID
    [Int32] $Id = @{ "Information" = 1000; "Warning" = 1001; "Error" = 1002 }[$Level]
    # Name this script in the event; fall back to its published name when there is no script path
    [String] $ScriptName = "ozo-windows-event-log-provider-setup.ps1"
    # Determine if there is a script path
    If ([String]::IsNullOrEmpty($PSCommandPath) -eq $false) {
        # There is a script path; use its file name
        $ScriptName = Split-Path -Path $PSCommandPath -Leaf
    }
    # Report the message in the verbose stream as well
    Write-Verbose -Message ($Level + ": " + $Message)
    # Try to write to the One Zero One provider
    Try {
        New-WinEvent -ProviderName "One Zero One" -Id $Id -Payload @($ScriptName, $Message) -ErrorAction Stop
    } Catch {
        # The provider isn't registered (before an install, or for a moment during an update); try the PowerShell provider
        Try {
            New-WinEvent -ProviderName "Microsoft-Windows-PowerShell" -Id 4100 -Payload @($ScriptName, "Script output.", $Message) -ErrorAction Stop
        } Catch {
            # Neither log accepted the message; warn rather than fail the step that was logging
            Write-Warning -Message ("Unable to write to the event log: " + $Message)
        }
    }
}

Function Test-OZOWow64Process {
    <#
        .SYNOPSIS
        Returns true when this is a 32-bit process on 64-bit Windows.
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param ()
    return ([Environment]::Is64BitOperatingSystem -eq $true -and [Environment]::Is64BitProcess -eq $false)
}

Function Get-OZORelaunchArgument {
    <#
        .SYNOPSIS
        Builds the command line that runs this script again in 64-bit Windows PowerShell, with the same switches.
        .DESCRIPTION
        Passes on -Remove, -WhatIf, -Confirm, -Verbose and -Debug when they are set; a switch set to false is the default, so it is left out. Passes on -NonInteractive when this host was started with it. Quotes the script path, which Windows doesn't allow to contain a double quote.
        .PARAMETER ScriptPath
        The full path of this script.
        .PARAMETER BoundParameters
        This script's $PSBoundParameters.
        .PARAMETER HostArgument
        This host's command-line arguments; [Environment]::GetCommandLineArgs() by default.
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ScriptPath,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Hashtable] $BoundParameters,
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][String[]] $HostArgument = [Environment]::GetCommandLineArgs()
    )
    # The operator already chose to run this file, so the relaunch bypasses only the process-level policy for the same file
    [System.Collections.Generic.List[String]] $Arguments = @("-NoProfile", "-ExecutionPolicy", "Bypass")
    # Determine if this host was started with -NonInteractive (any prefix from -noni up)
    If (@($HostArgument | Where-Object { $_ -match '^[-/]noni(n|nt|nte|nter|ntera|nterac|nteract|nteracti|nteractiv|nteractive)?$' }).Count -gt 0) {
        $Arguments.Add("-NonInteractive")
    }
    $Arguments.Add("-File")
    $Arguments.Add(('"' + $ScriptPath + '"'))
    # Iterate through the switches this script passes on
    ForEach ($Name in @("Remove", "WhatIf", "Confirm", "Verbose", "Debug")) {
        # Determine if the switch is set
        If ($BoundParameters.ContainsKey($Name) -eq $true -and [Boolean]$BoundParameters[$Name] -eq $true) {
            $Arguments.Add("-" + $Name)
        }
    }
    return ($Arguments -join " ")
}

Function Invoke-OZOProcess {
    <#
        .SYNOPSIS
        Starts a program in this console, waits for it and returns its exit code.
        .PARAMETER FilePath
        The program.
        .PARAMETER Arguments
        Its command line, quoted as the program expects.
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $FilePath,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Arguments
    )
    # Start without the shell, so the child shares this console and inherits this environment; Start-Process -Wait would lose the exit code
    $StartInfo = New-Object -TypeName System.Diagnostics.ProcessStartInfo -ArgumentList $FilePath, $Arguments
    $StartInfo.UseShellExecute = $false
    $Process = [System.Diagnostics.Process]::Start($StartInfo)
    Try {
        $Process.WaitForExit()
        return [Int32]$Process.ExitCode
    } Finally {
        $Process.Dispose()
    }
}

Function Invoke-OZO64BitRelaunch {
    <#
        .SYNOPSIS
        Runs this script again in 64-bit Windows PowerShell and returns its exit code (0, 1 or 3010).
        .DESCRIPTION
        From 32-bit PowerShell on 64-bit Windows, Program Files and System32 point at the 32-bit folders, so the DLL would land where the Event Log service doesn't look. The relaunch uses Sysnative, which reaches the 64-bit System32 from a 32-bit process. An environment variable marks the child, so that a child that is somehow still 32-bit fails instead of relaunching again.
        .PARAMETER ScriptPath
        The full path of this script.
        .PARAMETER BoundParameters
        This script's $PSBoundParameters.
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String] $ScriptPath,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Hashtable] $BoundParameters
    )
    # Determine if this process is already a relaunch
    If ([Environment]::GetEnvironmentVariable("OZO_WEL_RELAUNCHED", "Process") -eq "1") {
        Write-OZOProvider -Message "Still running in 32-bit PowerShell after relaunching; run this script from 64-bit Windows PowerShell." -Level "Error"
        return 1
    }
    # Determine if there is a script file to run again
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $true -or (Test-Path -LiteralPath $ScriptPath -PathType Leaf) -eq $false) {
        Write-OZOProvider -Message "Running in 32-bit PowerShell on 64-bit Windows, and the script file can't be found to relaunch it; run it from 64-bit Windows PowerShell." -Level "Error"
        return 1
    }
    # Sysnative exists only for 32-bit processes, where it reaches the 64-bit System32
    [String] $PowerShell = Join-Path -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) -ChildPath "Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    Write-OZOProvider -Message "Running in 32-bit PowerShell on 64-bit Windows; relaunching in 64-bit Windows PowerShell." -Level "Information"
    # Mark the child as a relaunch; process scope only, and removed again afterwards
    [Environment]::SetEnvironmentVariable("OZO_WEL_RELAUNCHED", "1", "Process")
    Try {
        [Int32] $ExitCode = Invoke-OZOProcess -FilePath $PowerShell -Arguments (Get-OZORelaunchArgument -ScriptPath $ScriptPath -BoundParameters $BoundParameters)
    } Catch {
        Write-OZOProvider -Message ("Unable to start " + $PowerShell + "; run this script from 64-bit Windows PowerShell. " + $_.Exception.Message) -Level "Error"
        return 1
    } Finally {
        [Environment]::SetEnvironmentVariable("OZO_WEL_RELAUNCHED", $null, "Process")
    }
    Write-OZOProvider -Message ("64-bit Windows PowerShell finished with exit code " + $ExitCode + ".") -Level "Information"
    return $ExitCode
}

Function Get-OZOProgramFilesPath {
    <#
        .SYNOPSIS
        Returns the Program Files folder, from Windows rather than from the process environment.
        .DESCRIPTION
        The script relaunches itself from 32-bit PowerShell on 64-bit Windows, so this always runs in a native process and gets the folder the Event Log service expands %PROGRAMFILES% to.
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param ()
    return [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
}

Function Get-OZOWevtutilPath {
    <#
        .SYNOPSIS
        Returns the path of wevtutil.exe in System32, from Windows rather than from the process environment.
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param ()
    return (Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "wevtutil.exe")
}

Function Get-OZOProcessorArchitecture {
    <#
        .SYNOPSIS
        Returns the processor architecture number (0 x86, 9 x64, 12 ARM64), or -1 when the processors disagree or none is reported.
        .DESCRIPTION
        CIM_Processor returns one object per socket, so a two-socket server returns two. Throws when the processors can't be read.
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param ()
    # Get the distinct architectures of all processors
    [Object[]] $Architectures = @(Get-CimInstance -ClassName CIM_Processor -ErrorAction Stop | Select-Object -ExpandProperty Architecture -Unique)
    # Determine if every processor reports the same architecture
    If ($Architectures.Count -eq 1) {
        # One architecture
        return [Int32]$Architectures[0]
    }
    # None, or a mix; unsupported
    return -1
}

Function Get-OZOProviderConfiguration {
    <#
        .SYNOPSIS
        Builds the configuration: names, paths, the processor architecture and the DLL for it.
        .DESCRIPTION
        DllBase64 is $null when the processor isn't x86 or x64. Throws when the processor can't be read.
        .PARAMETER Dllx86Base64
        The x86 message DLL, base64-encoded.
        .PARAMETER Dllx64Base64
        The x64 message DLL, base64-encoded.
        .PARAMETER ManifestBase64
        The provider's instrumentation manifest: the exact bytes of ozo-messages.man, base64-encoded.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Dllx86Base64,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Dllx64Base64,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ManifestBase64
    )
    # Get the folders from Windows
    [String] $ProgramFiles = Get-OZOProgramFilesPath
    [String] $FolderPath   = Join-Path -Path (Join-Path -Path $ProgramFiles -ChildPath "One Zero One") -ChildPath "OZO-Windows-Event-Log-Provider"
    # Get the processor architecture and choose the DLL; see https://learn.microsoft.com/en-us/windows/win32/cimwin32prov/win32-processor
    [Int32]  $Architecture     = Get-OZOProcessorArchitecture
    [String] $ArchitectureName = "unknown or mixed"
    $DllBase64 = $null
    Switch ($Architecture) {
        0  { $ArchitectureName = "x86"; $DllBase64 = $Dllx86Base64 }
        9  { $ArchitectureName = "x64"; $DllBase64 = $Dllx64Base64 }
        5  { $ArchitectureName = "ARM" }
        6  { $ArchitectureName = "Itanium" }
        12 { $ArchitectureName = "ARM64" }
    }
    # Return the configuration
    return [PSCustomObject]@{
        ProviderName              = "One Zero One"
        ChannelNames              = @("Operational")
        LogMinimumSizeBytes       = [Int64]20971520
        ProcessorArchitecture     = $Architecture
        ProcessorArchitectureName = $ArchitectureName
        DllBase64                 = $DllBase64
        ManifestBase64            = $ManifestBase64
        FolderPath                = $FolderPath
        DllPath                   = (Join-Path -Path $FolderPath -ChildPath "ozo-messages.dll")
        ManifestPath              = (Join-Path -Path $FolderPath -ChildPath "ozo-messages.man")
        WevtutilPath              = (Get-OZOWevtutilPath)
        ModuleName                = "OZOLogger"
        ModuleVersion             = "1.2.1"
        ModuleThumbprint          = @("19427FB7C35C0984D42122170FA173B9242D529D")
        ModuleRoot                = (Join-Path -Path $ProgramFiles -ChildPath "WindowsPowerShell\Modules")
    }
}

Function Test-OZOProviderRegistered {
    <#
        .SYNOPSIS
        Returns true when the provider is registered.
        .PARAMETER ProviderName
        The provider's name.
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ProviderName
    )
    # Try to get the provider
    Try {
        $null = Get-WinEvent -ListProvider $ProviderName -ErrorAction Stop
        Write-OZOProvider -Message "Provider exists." -Level "Information"
        return $true
    } Catch {
        Write-OZOProvider -Message "Provider does not exist." -Level "Information"
        return $false
    }
}

Function Test-OZOFileCurrent {
    <#
        .SYNOPSIS
        Returns true when an installed file (the DLL or the manifest) is byte-for-byte the payload.
        .PARAMETER LiteralPath
        The installed file.
        .PARAMETER Base64
        The payload, base64-encoded.
        .PARAMETER Kind
        DLL or Manifest, for the log messages.
    #>
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $LiteralPath,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Base64,
        [Parameter(Mandatory = $true)][ValidateSet("DLL", "Manifest")][String] $Kind
    )
    [String] $Plural = "manifests"
    [String] $Lower  = "manifest"
    # Determine if this is the DLL
    If ($Kind -eq "DLL") {
        $Plural = "DLLs"
        $Lower  = "DLL"
    }
    # Determine if the file exists
    If ((Test-Path -LiteralPath $LiteralPath -PathType Leaf) -eq $false) {
        # File does not exist
        Write-OZOProvider -Message ($Kind + " does not exist.") -Level "Information"
        return $false
    }
    Write-OZOProvider -Message ($Kind + " exists.") -Level "Information"
    # Determine if the file differs from the payload; base64 is case-sensitive, so compare with -cne
    If ([System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($LiteralPath)) -cne $Base64) {
        # Differences
        Write-OZOProvider -Message ("There are differences between the " + $Plural + ".") -Level "Information"
        return $false
    }
    # No differences
    Write-OZOProvider -Message ("The " + $Lower + " has not changed.") -Level "Information"
    return $true
}

Function Get-OZOProviderAction {
    <#
        .SYNOPSIS
        Decides what to do: Install, Update, Skip, Remove or NothingToRemove.
        .PARAMETER ProviderExists
        Whether the provider is registered.
        .PARAMETER FilesChanged
        Whether the installed DLL or manifest is missing or differs from the payload.
        .PARAMETER Remove
        Whether the operator asked for removal.
    #>
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][Boolean] $ProviderExists,
        [Parameter(Mandatory = $true)][Boolean] $FilesChanged,
        [Parameter(Mandatory = $true)][Boolean] $Remove
    )
    # Determine if the operator asked for removal
    If ($Remove -eq $true) {
        # Determine if there is a provider to remove
        If ($ProviderExists -eq $true) {
            return "Remove"
        }
        return "NothingToRemove"
    }
    # Determine if the provider is missing
    If ($ProviderExists -eq $false) {
        return "Install"
    }
    # Determine if the DLL or manifest has changed
    If ($FilesChanged -eq $true) {
        return "Update"
    }
    return "Skip"
}

Function Invoke-OZOWevtutil {
    <#
        .SYNOPSIS
        Runs wevtutil.exe and returns its exit code; under -WhatIf it doesn't run and returns 0.
        .PARAMETER Path
        The full path of wevtutil.exe.
        .PARAMETER ArgumentList
        The arguments, one per element; PowerShell quotes elements that contain spaces.
        .PARAMETER Target
        What the change acts on, for the -WhatIf and -Confirm messages.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]   $Path,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $ArgumentList,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]   $Target
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($Target, ("wevtutil " + ($ArgumentList -join " ")))) {
        # Run wevtutil with the call operator, so $LASTEXITCODE is set; keep its output in the verbose stream, and don't let an inherited -ErrorAction Stop turn its standard error into an exception
        $ErrorActionPreference = "Continue"
        & $Path @ArgumentList 2>&1 | ForEach-Object { Write-Verbose -Message ([String]$_) }
        return [Int32]$LASTEXITCODE
    }
    return 0
}

Function Write-OZOProviderFile {
    <#
        .SYNOPSIS
        Writes bytes to a file, replacing it.
        .PARAMETER LiteralPath
        The full path of the file.
        .PARAMETER Bytes
        The content.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath,
        [Parameter(Mandatory = $true)][Byte[]] $Bytes
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($LiteralPath, "Write file")) {
        [System.IO.File]::WriteAllBytes($LiteralPath, $Bytes)
    }
}

Function Move-OZOItem {
    <#
        .SYNOPSIS
        Renames or moves a file or folder; refuses when the destination exists.
        .PARAMETER LiteralPath
        The full path of the file or folder.
        .PARAMETER Destination
        The full path it moves to.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath,
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $Destination
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($LiteralPath, ("Move to " + $Destination))) {
        # Determine if the item is a folder
        If ((Test-Path -LiteralPath $LiteralPath -PathType Container) -eq $true) {
            [System.IO.Directory]::Move($LiteralPath, $Destination)
        } Else {
            [System.IO.File]::Move($LiteralPath, $Destination)
        }
    }
}

Function Remove-OZOItem {
    <#
        .SYNOPSIS
        Deletes a file or a folder with its contents; does nothing when it doesn't exist. Throws on failure.
        .PARAMETER LiteralPath
        The full path of the file or folder.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath
    )
    # Determine if the item exists
    If ((Test-Path -LiteralPath $LiteralPath) -eq $true) {
        # Determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($LiteralPath, "Delete")) {
            Remove-Item -LiteralPath $LiteralPath -Recurse -Force -Confirm:$false -ErrorAction Stop
        }
    }
}

Function New-OZOFolder {
    <#
        .SYNOPSIS
        Creates a folder and any missing parents; does nothing when it exists. Throws on failure.
        .PARAMETER LiteralPath
        The full path of the folder.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath
    )
    # Determine if the folder is missing
    If ((Test-Path -LiteralPath $LiteralPath -PathType Container) -eq $false) {
        # Determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($LiteralPath, "Create folder")) {
            $null = New-Item -ItemType Directory -Path $LiteralPath -Force -Confirm:$false -ErrorAction Stop
        }
    }
}

Function Clear-OZOProviderLeftover {
    <#
        .SYNOPSIS
        Deletes .new and .old files that an earlier, interrupted or locked update left in the provider's folder.
        .DESCRIPTION
        A file the Event Log service still maps can't be deleted; that is reported in the verbose stream and left for a later run.
        .PARAMETER Configuration
        The configuration from Get-OZOProviderConfiguration.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Determine if the provider's folder exists
    If ((Test-Path -LiteralPath $Configuration.FolderPath -PathType Container) -eq $true) {
        # Iterate through the leftovers: ozo-messages.dll.new-<id>, ozo-messages.man.old-<id> and so on
        ForEach ($Leftover in @(Get-ChildItem -LiteralPath $Configuration.FolderPath -File -Force -ErrorAction Stop | Where-Object { $_.Name -match '^ozo-messages\.(dll|man)\.(new|old)-[0-9a-f]{32}$' })) {
            # Determine if the operator wants this change
            If ($PSCmdlet.ShouldProcess($Leftover.FullName, "Delete leftover file")) {
                Try {
                    Remove-OZOItem -LiteralPath $Leftover.FullName -Confirm:$false
                } Catch {
                    Write-Verbose -Message ("Leftover file " + $Leftover.FullName + " is still in use; it will be deleted by a later run. " + $_.Exception.Message)
                }
            }
        }
    }
}

Function Get-OZOChannelSetting {
    <#
        .SYNOPSIS
        Returns each of the provider's channels that exists, with whether it's enabled and its maximum size in bytes.
        .PARAMETER Configuration
        The configuration from Get-OZOProviderConfiguration.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Iterate through the channels
    ForEach ($ChannelName in $Configuration.ChannelNames) {
        [String] $Channel = $Configuration.ProviderName + "/" + $ChannelName
        # Try to read the channel's settings; a channel that doesn't exist is left out
        Try {
            $Log = Get-WinEvent -ListLog $Channel -ErrorAction Stop
            [PSCustomObject]@{ Channel = $Channel; Enabled = [Boolean]$Log.IsEnabled; MaximumSizeInBytes = [Int64]$Log.MaximumSizeInBytes }
        } Catch {
            Write-Verbose -Message ("Unable to read the settings of " + $Channel + ": " + $_.Exception.Message)
        }
    }
}

Function Set-OZOProviderChannel {
    <#
        .SYNOPSIS
        Enables the provider's channels and makes each at least the configured size (20 MB), never smaller than it was. Returns true on success.
        .DESCRIPTION
        Reads each channel's settings and runs wevtutil sl only when the channel is disabled or smaller than it should be, so a run that changes nothing calls nothing. The size is the largest of the configured size, the size now, and the size before an update (PreviousSetting), so a larger size an administrator set survives updates. Retention isn't touched: the manifest leaves it at the default, circular. Any further channel settings belong here.
        .PARAMETER Configuration
        The configuration from Get-OZOProviderConfiguration.
        .PARAMETER PreviousSetting
        The channels' settings from Get-OZOChannelSetting before an update unregistered them.
        .PARAMETER WarnIfDisabled
        Logs a warning when a channel was disabled; for the path where the provider was already current, where a disabled channel means someone turned it off.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration,
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][PSCustomObject[]] $PreviousSetting = @(),
        [Parameter(Mandatory = $false)][Switch] $WarnIfDisabled
    )
    [Object[]] $Current = @(Get-OZOChannelSetting -Configuration $Configuration)
    # Iterate through the channels
    ForEach ($ChannelName in $Configuration.ChannelNames) {
        [String] $Channel = $Configuration.ProviderName + "/" + $ChannelName
        [Int64] $Size = $Configuration.LogMinimumSizeBytes
        # Iterate through what is known of the channel now and before the update; take the largest size
        ForEach ($Setting in @(@($Current) + @($PreviousSetting) | Where-Object { $null -ne $_ -and $_.Channel -eq $Channel })) {
            # Determine if this is a larger size
            If ($Setting.MaximumSizeInBytes -gt $Size) {
                $Size = $Setting.MaximumSizeInBytes
            }
        }
        [Object[]] $Now = @($Current | Where-Object { $_.Channel -eq $Channel })
        # Determine if the channel is enabled and at least the right size already
        If ($Now.Count -eq 1 -and $Now[0].Enabled -eq $true -and $Now[0].MaximumSizeInBytes -ge $Size) {
            Continue
        }
        # Determine if the channel exists but was disabled
        If ($Now.Count -eq 1 -and $Now[0].Enabled -eq $false -and $WarnIfDisabled -eq $true) {
            Write-OZOProvider -Message ("The channel " + $Channel + " was disabled; enabling it.") -Level "Warning"
        }
        # Determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($Channel, ("Enable the channel and set its maximum size to " + $Size + " bytes"))) {
            # Enable the channel and set its size
            [Int32] $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("sl", $Channel, "/e:true", ("/ms:" + $Size)) -Target $Channel -Confirm:$false
            # Determine if wevtutil failed
            If ($ExitCode -ne 0) {
                Write-OZOProvider -Message ("wevtutil sl failed with exit code " + $ExitCode + "; the channel " + $Channel + " may not be enabled or the right size.") -Level "Error"
                return $false
            }
            Write-OZOProvider -Message ("Enabled the channel " + $Channel + " with a maximum size of " + $Size + " bytes.") -Level "Information"
        }
    }
    return $true
}

Function Restore-OZOProviderFile {
    <#
        .SYNOPSIS
        Puts back the installed files that an update renamed to .old, and deletes the staged .new files. Returns true when everything was put back.
        .PARAMETER File
        The file records from Install-OZOProvider (Path, Staged, Backup).
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject[]] $File
    )
    [Boolean] $Restored = $true
    # Iterate through the files
    ForEach ($Record in $File) {
        # Determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($Record.Path, "Restore the previous file")) {
            Try {
                # Determine if the previous file was renamed aside
                If ((Test-Path -LiteralPath $Record.Backup -PathType Leaf) -eq $true) {
                    # Previous file renamed aside; delete the new file at the real name, then rename the previous one back
                    Remove-OZOItem -LiteralPath $Record.Path -Confirm:$false
                    Move-OZOItem -LiteralPath $Record.Backup -Destination $Record.Path -Confirm:$false
                }
                # Delete the staged copy, if it's still there
                Remove-OZOItem -LiteralPath $Record.Staged -Confirm:$false
            } Catch {
                Write-OZOProvider -Message ("Unable to restore " + $Record.Path + ": " + $_.Exception.Message) -Level "Error"
                $Restored = $false
            }
        }
    }
    return $Restored
}

Function Install-OZOProvider {
    <#
        .SYNOPSIS
        Installs or updates the provider. Returns Done, Failed or Skipped (-WhatIf, or declined at -Confirm).
        .DESCRIPTION
        Writes the new files beside the installed ones first and checks them, then renames the installed files aside and the new ones into place, and only then unregisters the old provider and registers the new one. A failure before the unregistration leaves the installed provider as it was; a failure to register puts the previous files back and registers them again. Renaming works even while the Event Log service maps the DLL, which overwriting doesn't.
        .PARAMETER Configuration
        The configuration from Get-OZOProviderConfiguration.
        .PARAMETER ProviderExists
        Whether the provider is registered now (an update) or not (an install).
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration,
        [Parameter(Mandatory = $true)][Boolean] $ProviderExists
    )
    [String] $Operation = "Install the event log provider"
    # Determine if this is an update
    If ($ProviderExists -eq $true) {
        $Operation = "Update the event log provider"
    }
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($Configuration.ProviderName, $Operation) -eq $false) {
        return "Skipped"
    }
    Write-OZOProvider -Message "Adding provider." -Level "Information"
    # Describe the two files: the installed name, the staged .new name and the .old name the installed file is renamed to
    [String] $Suffix = [Guid]::NewGuid().ToString("N")
    [PSCustomObject[]] $Files = @(
        [PSCustomObject]@{ Path = $Configuration.DllPath; Staged = ($Configuration.DllPath + ".new-" + $Suffix); Backup = ($Configuration.DllPath + ".old-" + $Suffix); Bytes = [System.Convert]::FromBase64String($Configuration.DllBase64) },
        [PSCustomObject]@{ Path = $Configuration.ManifestPath; Staged = ($Configuration.ManifestPath + ".new-" + $Suffix); Backup = ($Configuration.ManifestPath + ".old-" + $Suffix); Bytes = [System.Convert]::FromBase64String($Configuration.ManifestBase64) }
    )
    # 1. Stage: create the folder, clear what earlier runs left, write the .new files and read them back; nothing registered is touched yet
    Try {
        New-OZOFolder -LiteralPath $Configuration.FolderPath -Confirm:$false
        Clear-OZOProviderLeftover -Configuration $Configuration -Confirm:$false
        ForEach ($Record in $Files) {
            Write-OZOProviderFile -LiteralPath $Record.Staged -Bytes $Record.Bytes -Confirm:$false
            # Determine if the staged file reads back exactly as written
            If ([System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Record.Staged)) -cne [System.Convert]::ToBase64String($Record.Bytes)) {
                throw ("The staged file " + $Record.Staged + " doesn't match the payload.")
            }
        }
    } Catch {
        Write-OZOProvider -Message ("Unable to write the new provider files; the installed provider was not changed. " + $_.Exception.Message) -Level "Error"
        $null = Restore-OZOProviderFile -File $Files -Confirm:$false
        return "Failed"
    }
    # 2. Swap: rename each installed file to .old, then the .new file to the real name
    Try {
        ForEach ($Record in $Files) {
            # Determine if there is an installed file
            If ((Test-Path -LiteralPath $Record.Path -PathType Leaf) -eq $true) {
                Move-OZOItem -LiteralPath $Record.Path -Destination $Record.Backup -Confirm:$false
            }
            Move-OZOItem -LiteralPath $Record.Staged -Destination $Record.Path -Confirm:$false
        }
    } Catch {
        Write-OZOProvider -Message ("Unable to put the new provider files in place; the installed provider was not changed. " + $_.Exception.Message) -Level "Error"
        $null = Restore-OZOProviderFile -File $Files -Confirm:$false
        return "Failed"
    }
    # 3. Determine if a provider is registered
    [Int32] $ExitCode = 0
    [Object[]] $PreviousSetting = @()
    If ($ProviderExists -eq $true) {
        # Registered; unregister it with the manifest it was registered from (the .old copy), or with the new one, which has the same GUID, when it was missing
        [String] $OldManifest = $Configuration.ManifestPath
        # Determine if the installed manifest was renamed aside
        If ((Test-Path -LiteralPath $Files[1].Backup -PathType Leaf) -eq $true) {
            $OldManifest = $Files[1].Backup
        }
        # Read the channels' settings first: um deletes them, and a larger size an administrator set must survive
        $PreviousSetting = @(Get-OZOChannelSetting -Configuration $Configuration)
        Write-OZOProvider -Message "Removing provider." -Level "Information"
        $ExitCode =Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("um", $OldManifest) -Target $Configuration.ProviderName -Confirm:$false
        # Determine if wevtutil failed
        If ($ExitCode -ne 0) {
            Write-OZOProvider -Message ("wevtutil um failed with exit code " + $ExitCode + "; the installed provider is still registered and its files were put back.") -Level "Error"
            $null = Restore-OZOProviderFile -File $Files -Confirm:$false
            return "Failed"
        }
    }
    # 4. Register the new manifest
    $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("im", $Configuration.ManifestPath) -Target $Configuration.ProviderName -Confirm:$false
    # Determine if wevtutil failed
    If ($ExitCode -ne 0) {
        Write-OZOProvider -Message ("wevtutil im failed with exit code " + $ExitCode + ".") -Level "Error"
        # Determine if a provider was registered before
        If ($ProviderExists -eq $true) {
            # Put the previous files back and register them again
            [Boolean] $Restored = Restore-OZOProviderFile -File $Files -Confirm:$false
            [Int32] $RestoreCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("im", $Configuration.ManifestPath) -Target $Configuration.ProviderName -Confirm:$false
            # Determine if the previous provider is registered again
            If ($Restored -eq $true -and $RestoreCode -eq 0) {
                Write-OZOProvider -Message "The previous provider was registered again." -Level "Warning"
            } Else {
                Write-OZOProvider -Message ("Unable to register the previous provider again (wevtutil im exit code " + $RestoreCode + "); run this script again.") -Level "Error"
            }
        }
        return "Failed"
    }
    # 5. Set up the channels
    If ((Set-OZOProviderChannel -Configuration $Configuration -PreviousSetting $PreviousSetting -Confirm:$false) -eq $false) {
        return "Failed"
    }
    # 6. Delete the .old files; the service may still map the old DLL, so a refusal is only a warning
    ForEach ($Record in $Files) {
        Try {
            Remove-OZOItem -LiteralPath $Record.Backup -Confirm:$false
        } Catch {
            Write-OZOProvider -Message ("Unable to delete the previous file " + $Record.Backup + " (it may still be in use); a later run will delete it. " + $_.Exception.Message) -Level "Warning"
        }
    }
    return "Done"
}

Function Uninstall-OZOProvider {
    <#
        .SYNOPSIS
        Unregisters the provider and deletes its folder in Program Files. Returns Done, Failed or Skipped (-WhatIf, or declined at -Confirm).
        .DESCRIPTION
        Unregisters with the installed manifest, or with the payload manifest when it's missing. Then deletes the provider's folder, and the One Zero One folder above it when that is empty. A folder that can't be deleted (the Event Log service may still map the DLL) is a warning: the provider itself is gone. The log file is left alone.
        .PARAMETER Configuration
        The configuration from Get-OZOProviderConfiguration.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($Configuration.ProviderName, "Remove the event log provider and its files") -eq $false) {
        return "Skipped"
    }
    Write-OZOProvider -Message "Removing provider." -Level "Information"
    Try {
        # Determine if the installed manifest is missing
        If ((Test-Path -LiteralPath $Configuration.ManifestPath -PathType Leaf) -eq $false) {
            # Missing; write the payload manifest (same GUID) where it belongs, since the folder is deleted afterwards anyway
            Write-OZOProvider -Message "Provider exists but manifest is missing; attempting to remove based on the payload manifest." -Level "Warning"
            New-OZOFolder -LiteralPath $Configuration.FolderPath -Confirm:$false
            Write-OZOProviderFile -LiteralPath $Configuration.ManifestPath -Bytes ([System.Convert]::FromBase64String($Configuration.ManifestBase64)) -Confirm:$false
        }
    } Catch {
        Write-OZOProvider -Message ("Unable to write the payload manifest; the provider is still registered. " + $_.Exception.Message) -Level "Error"
        return "Failed"
    }
    # Unregister the provider
    [Int32] $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("um", $Configuration.ManifestPath) -Target $Configuration.ProviderName -Confirm:$false
    # Determine if wevtutil failed
    If ($ExitCode -ne 0) {
        Write-OZOProvider -Message ("wevtutil um failed with exit code " + $ExitCode + "; the provider is still registered.") -Level "Error"
        return "Failed"
    }
    # Delete the provider's folder
    Try {
        Remove-OZOItem -LiteralPath $Configuration.FolderPath -Confirm:$false
    } Catch {
        Write-OZOProvider -Message ("The provider was removed, but its folder " + $Configuration.FolderPath + " couldn't be deleted (the DLL may still be in use); delete it later. " + $_.Exception.Message) -Level "Warning"
    }
    # Determine if the One Zero One folder is now empty; other One Zero One software may use it
    [String] $Parent = Split-Path -Path $Configuration.FolderPath -Parent
    If ((Test-Path -LiteralPath $Parent -PathType Container) -eq $true -and @(Get-ChildItem -LiteralPath $Parent -Force -ErrorAction SilentlyContinue).Count -eq 0) {
        Try {
            Remove-OZOItem -LiteralPath $Parent -Confirm:$false
        } Catch {
            Write-OZOProvider -Message ("Unable to delete the empty folder " + $Parent + ". " + $_.Exception.Message) -Level "Warning"
        }
    }
    return "Done"
}

Function Test-OZOModuleFile {
    <#
        .SYNOPSIS
        Checks every file in one or more saved or installed module folders before the modules are used.
        .DESCRIPTION
        From the team's verified-upgrade procedure. Walks each folder recursively, hidden files included. A code file (.ps1, .psm1, .psd1, .ps1xml, .cdxml, .cat, .dll, .exe) passes only when its Authenticode signature is Valid, carries a timestamp and was made by a certificate whose thumbprint is in AllowedThumbprint, or when its name and SHA256 hash match a PinnedFile entry. LICENSE and PSGetModuleInfo.xml pass without a check only when they sit beside the module's manifest. Anything else, and any link or junction, fails. Returns one object per file; nothing is thrown for a failed file.
        .PARAMETER Path
        The folders to check.
        .PARAMETER AllowedThumbprint
        The SHA1 thumbprints of the signing certificates to accept.
        .PARAMETER PinnedFile
        Known unsigned files to accept, as hashtables with Name and Sha256 keys.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $Path,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $AllowedThumbprint,
        [Parameter(Mandatory = $false)][Hashtable[]] $PinnedFile = @()
    )
    $CodeExtensions = @('.ps1', '.psm1', '.psd1', '.ps1xml', '.cdxml', '.cat', '.dll', '.exe')
    $DataFileNames  = @('LICENSE', 'PSGetModuleInfo.xml')
    ForEach ($Folder in $Path) {
        $Items = @(Get-ChildItem -LiteralPath $Folder -Recurse -Force -ErrorAction Stop)
        # Determine if the folder holds no files at all
        If (@($Items | Where-Object { -not $_.PSIsContainer }).Count -eq 0) {
            [PSCustomObject]@{ Result = 'Fail'; Path = $Folder; Detail = 'No files found' }
        }
        ForEach ($Item in $Items) {
            $Result = 'Fail'
            # Determine if the item is a link or junction, a folder, a code file or a data file
            If ($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                $Detail = 'Link or junction'
            } ElseIf ($Item.PSIsContainer) {
                Continue
            } ElseIf ($CodeExtensions -contains $Item.Extension.ToLowerInvariant()) {
                $Signature = Get-AuthenticodeSignature -LiteralPath $Item.FullName
                $Hash      = (Get-FileHash -LiteralPath $Item.FullName -Algorithm SHA256).Hash
                $Pinned    = @($PinnedFile | Where-Object { $_.Name -eq $Item.Name -and $_.Sha256 -eq $Hash })
                $Signer    = $Signature.SignerCertificate
                # Determine if the file is validly signed, timestamped and by an allowed certificate, or pinned
                If ($Signature.Status -eq 'Valid' -and $Signature.SignatureType -eq 'Authenticode' -and $null -ne $Signer -and $AllowedThumbprint -contains $Signer.Thumbprint -and $null -ne $Signature.TimeStamperCertificate) {
                    $Result = 'Pass'
                    $Detail = 'Signed by ' + $Signer.Thumbprint
                } ElseIf ($Pinned.Count -gt 0) {
                    $Result = 'Pass'
                    $Detail = 'Unsigned; SHA256 matches the pinned hash'
                } Else {
                    $Thumbprint = 'none'
                    # Determine if there is a signer to name
                    If ($null -ne $Signer) { $Thumbprint = $Signer.Thumbprint }
                    $Detail = 'Status ' + $Signature.Status + '; signer ' + $Thumbprint + '; timestamped ' + ($null -ne $Signature.TimeStamperCertificate)
                }
            } ElseIf ($DataFileNames -contains $Item.Name) {
                # A data file passes only beside the module's manifest: <Name>\<Version>\<file> or <Name>\<file>
                $Directory = $Item.Directory
                $ManifestNames = @(($Directory.Name + '.psd1'))
                # Determine if the folder has a parent, whose name is the module's when this is a version folder
                If ($null -ne $Directory.Parent) { $ManifestNames += ($Directory.Parent.Name + '.psd1') }
                # Determine if a manifest sits beside the data file
                If (@($ManifestNames | Where-Object { Test-Path -LiteralPath (Join-Path -Path $Directory.FullName -ChildPath $_) -PathType Leaf }).Count -gt 0) {
                    $Result = 'Pass'
                    $Detail = 'Data file beside the manifest, not code'
                } Else {
                    $Detail = 'Data file name outside the module root'
                }
            } Else {
                $Detail = 'Unexpected file type'
            }
            [PSCustomObject]@{ Result = $Result; Path = $Item.FullName; Detail = $Detail }
        }
    }
}

Function Install-OZOLoggerModule {
    <#
        .SYNOPSIS
        Makes sure the pinned OZOLogger version is installed for all users, checking its signatures. Returns Current, Installed, Skipped, Unavailable, VerificationFailed or Failed.
        .DESCRIPTION
        Leaves OZOLogger alone when a newer version is installed for all users, or when the pinned version is and its files pass the check. Otherwise saves the pinned version from PSGallery into a hidden folder, checks every file's signature against the publisher's certificate thumbprint and the manifest's version, moves it to a hidden staging folder, checks it again, and only then gives it its version folder name. Never calls Install-Module or Update-Module, so nothing unchecked is installed. Unavailable means the Gallery couldn't be reached; VerificationFailed means a check failed, which may mean tampering.
        .PARAMETER Configuration
        The configuration from Get-OZOProviderConfiguration.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    [String]  $Name         = $Configuration.ModuleName
    [Version] $Version      = $Configuration.ModuleVersion
    [String]  $Label        = $Name + " " + $Version
    [String]  $ModuleFolder = Join-Path -Path $Configuration.ModuleRoot -ChildPath $Name
    [String]  $Target       = Join-Path -Path $ModuleFolder -ChildPath $Version.ToString()
    # Get the versions installed for all users (not only the ones imported in this session)
    [Object[]] $Installed = @(Get-Module -Name $Name -ListAvailable -ErrorAction SilentlyContinue | Where-Object { $_.ModuleBase.StartsWith($ModuleFolder + "\", [System.StringComparison]::OrdinalIgnoreCase) })
    # Determine if a newer version is installed for all users
    If (@($Installed | Where-Object { $_.Version -gt $Version }).Count -gt 0) {
        Write-OZOProvider -Message ("A version of " + $Name + " newer than " + $Version + " is installed for all users; leaving it as it is.") -Level "Information"
        return "Current"
    }
    # Determine if the pinned version is installed for all users
    If ((Test-Path -LiteralPath $Target -PathType Container) -eq $true) {
        # Installed; keep it only if its files pass the check
        [Object[]] $Failed = @(Test-OZOModuleFile -Path $Target -AllowedThumbprint $Configuration.ModuleThumbprint | Where-Object { $_.Result -ne "Pass" })
        # Determine if any file failed
        If ($Failed.Count -gt 0) {
            Write-OZOProvider -Message ($Label + " in " + $Target + " failed the signature check; don't use it until it's checked. " + (($Failed | ForEach-Object { $_.Path + ": " + $_.Detail }) -join "; ")) -Level "Error"
            return "VerificationFailed"
        }
        Write-OZOProvider -Message ($Label + " is installed and its signatures are valid.") -Level "Information"
        return "Current"
    }
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($Label, "Install for all users from PSGallery after checking its signatures") -eq $false) {
        return "Skipped"
    }
    # Hidden folders beside the version folders, which PowerShell doesn't load modules from
    [String] $Suffix  = [Guid]::NewGuid().ToString("N")
    [String] $Save    = Join-Path -Path $ModuleFolder -ChildPath ("." + $Version + ".save-" + $Suffix)
    [String] $Staging = Join-Path -Path $ModuleFolder -ChildPath ("." + $Version + ".verify-" + $Suffix)
    Try {
        New-OZOFolder -LiteralPath $Save -Confirm:$false
        # Save the pinned version from PSGallery only
        $Protocols = [System.Net.ServicePointManager]::SecurityProtocol
        Try {
            # The Gallery needs TLS 1.2, which older Windows PowerShell 5.1 builds don't offer by default
            [System.Net.ServicePointManager]::SecurityProtocol = $Protocols -bor [System.Net.SecurityProtocolType]::Tls12
            # -Force only installs the NuGet provider and accepts the untrusted-repository notice without prompting, so the script stays non-interactive; Save-Module has no publisher check for -Force to bypass, and every saved file is checked below
            Save-Module -Name $Name -RequiredVersion $Version -Repository "PSGallery" -Path $Save -Force -Confirm:$false -ErrorAction Stop
        } Catch {
            Write-OZOProvider -Message ("Unable to download " + $Label + " from the PowerShell Gallery; run this script again when the Gallery can be reached. " + $_.Exception.Message) -Level "Warning"
            return "Unavailable"
        } Finally {
            [System.Net.ServicePointManager]::SecurityProtocol = $Protocols
        }
        # Determine if exactly the pinned module and version were saved, and nothing else
        [String] $SavedModule  = Join-Path -Path $Save -ChildPath $Name
        [String] $SavedVersion = Join-Path -Path $SavedModule -ChildPath $Version.ToString()
        If (@(Get-ChildItem -LiteralPath $Save -Force -ErrorAction Stop).Count -ne 1 -or (Test-Path -LiteralPath $SavedVersion -PathType Container) -eq $false -or @(Get-ChildItem -LiteralPath $SavedModule -Force -ErrorAction Stop).Count -ne 1) {
            Write-OZOProvider -Message ("The download of " + $Label + " didn't contain exactly " + $Name + "\" + $Version + "; nothing was installed.") -Level "Error"
            return "VerificationFailed"
        }
        # Check every saved file
        [Object[]] $Failed = @(Test-OZOModuleFile -Path $SavedVersion -AllowedThumbprint $Configuration.ModuleThumbprint | Where-Object { $_.Result -ne "Pass" })
        # Determine if any file failed
        If ($Failed.Count -gt 0) {
            Write-OZOProvider -Message ("The download of " + $Label + " failed the signature check; nothing was installed. " + (($Failed | ForEach-Object { $_.Path + ": " + $_.Detail }) -join "; ")) -Level "Error"
            return "VerificationFailed"
        }
        # Determine if the signed manifest declares the pinned version
        [String] $ManifestVersion = (Import-PowerShellDataFile -LiteralPath (Join-Path -Path $SavedVersion -ChildPath ($Name + ".psd1")) -ErrorAction Stop).ModuleVersion
        If ($ManifestVersion -ne $Version.ToString()) {
            Write-OZOProvider -Message ("The download of " + $Label + " declares version " + $ManifestVersion + "; nothing was installed.") -Level "Error"
            return "VerificationFailed"
        }
        # Move it to the staging folder and check it again there
        Move-OZOItem -LiteralPath $SavedVersion -Destination $Staging -Confirm:$false
        $Failed = @(Test-OZOModuleFile -Path $Staging -AllowedThumbprint $Configuration.ModuleThumbprint | Where-Object { $_.Result -ne "Pass" })
        # Determine if any file failed
        If ($Failed.Count -gt 0) {
            Write-OZOProvider -Message ("The staged copy of " + $Label + " failed the signature check; nothing was installed. " + (($Failed | ForEach-Object { $_.Path + ": " + $_.Detail }) -join "; ")) -Level "Error"
            return "VerificationFailed"
        }
        # Give it its version folder name
        Move-OZOItem -LiteralPath $Staging -Destination $Target -Confirm:$false
        Write-OZOProvider -Message ("Installed " + $Label + " for all users after checking its signatures.") -Level "Information"
        return "Installed"
    } Catch {
        Write-OZOProvider -Message ("Unable to install " + $Label + ": " + $_.Exception.Message) -Level "Error"
        return "Failed"
    } Finally {
        # Delete the hidden folders; whatever is in them was not installed
        ForEach ($Leftover in @($Save, $Staging)) {
            Try {
                Remove-OZOItem -LiteralPath $Leftover -Confirm:$false
            } Catch {
                Write-OZOProvider -Message ("Unable to delete the temporary folder " + $Leftover + ". " + $_.Exception.Message) -Level "Warning"
            }
        }
    }
}

Function Invoke-OZOProviderSetup {
    <#
        .SYNOPSIS
        Installs, updates, skips or removes the provider, then makes sure OZOLogger is installed. Returns the exit code: 0 success, 1 failure.
        .PARAMETER Remove
        Whether the operator asked for removal.
        .PARAMETER Dllx86Base64
        The x86 message DLL, base64-encoded.
        .PARAMETER Dllx64Base64
        The x64 message DLL, base64-encoded.
        .PARAMETER ManifestBase64
        The provider's instrumentation manifest: the exact bytes of ozo-messages.man, base64-encoded.
    #>
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][Boolean] $Remove,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Dllx86Base64,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Dllx64Base64,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ManifestBase64
    )
    # Build the configuration
    Try {
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $Dllx86Base64 -Dllx64Base64 $Dllx64Base64 -ManifestBase64 $ManifestBase64
    } Catch {
        Write-OZOProvider -Message ("Unable to read the processor architecture: " + $_.Exception.Message) -Level "Error"
        return 1
    }
    # Determine if the processor is supported
    If ($null -eq $Configuration.DllBase64) {
        Write-OZOProvider -Message ("Processor architecture " + $Configuration.ProcessorArchitecture + " (" + $Configuration.ProcessorArchitectureName + ") is not supported; this script supports x86 and x64.") -Level "Error"
        return 1
    }
    Write-OZOProvider -Message "Environment validated." -Level "Information"
    # Inspect the machine and decide
    [Boolean] $ProviderExists = Test-OZOProviderRegistered -ProviderName $Configuration.ProviderName
    [Boolean] $DllCurrent      = Test-OZOFileCurrent -LiteralPath $Configuration.DllPath -Base64 $Configuration.DllBase64 -Kind "DLL"
    [Boolean] $ManifestCurrent = Test-OZOFileCurrent -LiteralPath $Configuration.ManifestPath -Base64 $Configuration.ManifestBase64 -Kind "Manifest"
    [String]  $Action = Get-OZOProviderAction -ProviderExists $ProviderExists -FilesChanged ($DllCurrent -eq $false -or $ManifestCurrent -eq $false) -Remove $Remove
    Switch ($Action) {
        "NothingToRemove" {
            Write-OZOProvider -Message "Provider is not installed; nothing to remove." -Level "Information"
            return 0
        }
        "Remove" {
            [String] $Result = Uninstall-OZOProvider -Configuration $Configuration
            # Determine if the removal failed
            If ($Result -eq "Failed") {
                return 1
            }
            # Determine if the removal happened (not -WhatIf)
            If ($Result -eq "Done") {
                Write-OZOProvider -Message "Provider removed." -Level "Information"
            }
            return 0
        }
        "Skip" {
            Write-OZOProvider -Message "Provider exists and the configuration has not changed; skipping." -Level "Information"
            # Make sure the channel is still enabled and at least 20 MB; earlier versions left it at 1 MB
            If ((Set-OZOProviderChannel -Configuration $Configuration -WarnIfDisabled) -eq $false) {
                return 1
            }
        }
        Default {
            [String] $Result = Install-OZOProvider -Configuration $Configuration -ProviderExists $ProviderExists
            # Determine if the install or update failed
            If ($Result -eq "Failed") {
                return 1
            }
            # Determine if the install or update happened (not -WhatIf)
            If ($Result -eq "Done") {
                # Determine if this was an update
                If ($Action -eq "Update") {
                    Write-OZOProvider -Message "Thank you for updating the One Zero One Windows event log provider." -Level "Information"
                } Else {
                    Write-OZOProvider -Message "Thank you for installing the One Zero One Windows event log provider." -Level "Information"
                }
            }
        }
    }
    # Make sure OZOLogger is installed; the provider step succeeded
    [String] $ModuleResult = Install-OZOLoggerModule -Configuration $Configuration
    # Determine if a check failed (possible tampering) or the install failed on this machine
    If ($ModuleResult -eq "VerificationFailed" -or $ModuleResult -eq "Failed") {
        return 1
    }
    # The provider is fine; an unreachable Gallery was logged as a warning
    return 0
}

# MAIN
# Variables
[String] $dllx86Base64 = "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"
[String] $dllx64Base64 = "TVqQAAMAAAAEAAAA//8AALgAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAqAAAAA4fug4AtAnNIbgBTM0hVGhpcyBwcm9ncmFtIGNhbm5vdCBiZSBydW4gaW4gRE9TIG1vZGUuDQ0KJAAAAAAAAABpLz3fLU5TjC1OU4wtTlOMrsisjCxOU4yuyFGNLE5TjFJpY2gtTlOMUEUAAGSGAgA4E11nAAAAAAAAAADwACIgCwIOKgAAAAAACAAAAAAAAAAAAAAAEAAAAAAAgAEAAAAAEAAAAAIAAAYAAAAAAAAABgAAAAAAAAAAMAAAAAIAAAAAAAACAGABAAAQAAAAAAAAEAAAAAAAAAAAEAAAAAAAABAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAIAAA6AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAcAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAALnJkYXRhAACgAAAAABAAAAACAAAAAgAAAAAAAAAAAAAAAAAAQAAAQC5yc3JjAAAA6AQAAAAgAAAABgAAAAQAAAAAAAAAAAAAAAAAAEAAAEAAAAAAOBNdZwAAAAANAAAAbAAAADQQAAA0AgAAGAAAAACAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAcAAAALnJkYXRhAAAcEAAAGAAAAC5yZGF0YSR2b2x0bWQAAAA0EAAAbAAAAC5yZGF0YSR6enpkYmcAAAAAIAAAwAAAAC5yc3JjJDAxAAAAAMAgAAAoBAAALnJzcmMkMDIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAQCgAACAIAAAgAsAAAA4AACAAAAAAAAAAAAAAAAAAAABAAEAAABQAACAAAAAAAAAAAAAAAAAAAABAAEAAABoAACAAAAAAAAAAAAAAAAAAAABAAkEAACAAAAAAAAAAAAAAAAAAAAAAAABAAkEAACQAAAAcCEAAHIDAAAAAAAAAAAAAMAgAACwAAAAAAAAAAAAAAANAFcARQBWAFQAXwBUAEUATQBQAEwAQQBUAEUAAAAAAAIAAAACAABQBAAAUBwAAADoAwGw6gMBsGgAAAAUAAEARQByAHIAbwByAA0ACgAAABgAAQBXAGEAcgBuAGkAbgBnAA0ACgAAACAAAQBJAG4AZgBvAHIAbQBhAHQAaQBvAG4ADQAKAAAAGAABACUAMQAlAHIAJQAyAA0ACgAAAAAAGAABACUAMQAlAHIAJQAyAA0ACgAAAAAAGAABACUAMQAlAHIAJQAyAA0ACgAAAAAAQ1JJTXADAAAFAAEAAQAAAJqEhxrfKU5Giulx2YGgZnwkAAAAV0VWVEwDAAD/////CAAAAAUAAAB0AAAABwAAAMgAAAANAAAA8AEAAAIAAAAgAgAAAAAAACwCAAABAAAAuAIAAAMAAADEAgAABAAAANACAABDSEFOVAAAAAEAAAAAAAAAkAAAABAAAAD/////OAAAAE8AbgBlACAAWgBlAHIAbwAgAE8AbgBlAC8ATwBwAGUAcgBhAHQAaQBvAG4AYQBsAAAAAABUVEJMKAEAAAEAAABURU1QHAEAAAIAAAACAAAAoAEAAAEAAACejJUFtqWnWvHdIwJWn9TqDwEBAAH//5gAAABEggkARQB2AGUAbgB0AEQAYQB0AGEAAAACQf//NwAAAIpvBABEAGEAdABhAAAAHwAAAAZLlQQATgBhAG0AZQAAAAUBBgBTAG8AdQByAGMAZQACDQAAAQRB//85AAAAim8EAEQAYQB0AGEAAAAhAAAABkuVBABOAGEAbQBlAAAABQEHAE0AZQBzAHMAYQBnAGUAAg0BAAEEBAAAAAAAAQEAAAAAAAAAAAAAyAEAAAAAAAABAQAAAAAAAAAAAADcAQAAFAAAAFMAbwB1AHIAYwBlAAAAAAAUAAAATQBlAHMAcwBhAGcAZQAAAFBSVkEwAAAAAQAAAAEAABAEAgAATwBuAGUAIABaAGUAcgBvACAATwBuAGUAAAAAAE9QQ08AAAAAAAAAAExFVkyMAAAAAwAAAAIAAAACAABQXAIAAAMAAAADAABQdAIAAAQAAAAEAABQkAIAABgAAAB3AGkAbgA6AEUAcgByAG8AcgAAABwAAAB3AGkAbgA6AFcAYQByAG4AaQBuAGcAAAAoAAAAdwBpAG4AOgBJAG4AZgBvAHIAbQBhAHQAaQBvAG4AYQBsAAAAVEFTSwAAAAAAAAAAS0VZVwAAAAAAAAAARVZOVKAAAAADAAAAAAAAAOgDARAEAAAAAAAAAAAAAIDoAwGw1AAAAAAAAABQAgAAAAAAAAAAAAAAAAAAgAAAAOkDARADAAAAAAAAAAAAAIDpAwGw1AAAAAAAAABEAgAAAAAAAAAAAAAAAAAAgAAAAOoDARACAAAAAAAAAAAAAIDqAwGw1AAAAAAAAAA4AgAAAAAAAAAAAAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=="
[String] $manifestBase64 = "PD94bWwgdmVyc2lvbj0iMS4wIj8+DQo8aW5zdHJ1bWVudGF0aW9uTWFuaWZlc3QgeHNpOnNjaGVtYUxvY2F0aW9uPSJodHRwOi8vc2NoZW1hcy5taWNyb3NvZnQuY29tL3dpbi8yMDA0LzA4L2V2ZW50cyBldmVudG1hbi54c2QiIHhtbG5zPSJodHRwOi8vc2NoZW1hcy5taWNyb3NvZnQuY29tL3dpbi8yMDA0LzA4L2V2ZW50cyIgeG1sbnM6d2luPSJodHRwOi8vbWFuaWZlc3RzLm1pY3Jvc29mdC5jb20vd2luLzIwMDQvMDgvd2luZG93cy9ldmVudHMiIHhtbG5zOnhzaT0iaHR0cDovL3d3dy53My5vcmcvMjAwMS9YTUxTY2hlbWEtaW5zdGFuY2UiIHhtbG5zOnhzPSJodHRwOi8vd3d3LnczLm9yZy8yMDAxL1hNTFNjaGVtYSIgeG1sbnM6dHJhY2U9Imh0dHA6Ly9zY2hlbWFzLm1pY3Jvc29mdC5jb20vd2luLzIwMDQvMDgvZXZlbnRzL3RyYWNlIj4NCgk8aW5zdHJ1bWVudGF0aW9uPg0KCQk8ZXZlbnRzPg0KCQkJPHByb3ZpZGVyIG5hbWU9Ik9uZSBaZXJvIE9uZSIgZ3VpZD0iezFBODc4NDlBLTI5REYtNDY0RS04QUU5LTcxRDk4MUEwNjY3Q30iIHN5bWJvbD0iT25lX1plcm9fT25lIiByZXNvdXJjZUZpbGVOYW1lPSIlUFJPR1JBTUZJTEVTJVxPbmUgWmVybyBPbmVcT1pPLVdpbmRvd3MtRXZlbnQtTG9nLVByb3ZpZGVyXG96by1tZXNzYWdlcy5kbGwiIG1lc3NhZ2VGaWxlTmFtZT0iJVBST0dSQU1GSUxFUyVcT25lIFplcm8gT25lXE9aTy1XaW5kb3dzLUV2ZW50LUxvZy1Qcm92aWRlclxvem8tbWVzc2FnZXMuZGxsIj4NCgkJCQk8ZXZlbnRzPg0KCQkJCQk8ZXZlbnQgc3ltYm9sPSJJbmZvcm1hdGlvbiIgdmFsdWU9IjEwMDAiIHZlcnNpb249IjEiIGNoYW5uZWw9Ik9uZSBaZXJvIE9uZS9PcGVyYXRpb25hbCIgbGV2ZWw9IndpbjpJbmZvcm1hdGlvbmFsIiB0ZW1wbGF0ZT0iT1pPRXZlbnRUZW1wbGF0ZSIgbWVzc2FnZT0iJChzdHJpbmcuT25lWmVyb09uZS5ldmVudC4xMDAwLm1lc3NhZ2UpIj48L2V2ZW50Pg0KCQkJCQk8ZXZlbnQgc3ltYm9sPSJXYXJuaW5nIiB2YWx1ZT0iMTAwMSIgdmVyc2lvbj0iMSIgY2hhbm5lbD0iT25lIFplcm8gT25lL09wZXJhdGlvbmFsIiBsZXZlbD0id2luOldhcm5pbmciIHRlbXBsYXRlPSJPWk9FdmVudFRlbXBsYXRlIiBtZXNzYWdlPSIkKHN0cmluZy5PbmVaZXJvT25lLmV2ZW50LjEwMDEubWVzc2FnZSkiPjwvZXZlbnQ+DQoJCQkJCTxldmVudCBzeW1ib2w9IkVycm9yIiB2YWx1ZT0iMTAwMiIgdmVyc2lvbj0iMSIgY2hhbm5lbD0iT25lIFplcm8gT25lL09wZXJhdGlvbmFsIiBsZXZlbD0id2luOkVycm9yIiB0ZW1wbGF0ZT0iT1pPRXZlbnRUZW1wbGF0ZSIgbWVzc2FnZT0iJChzdHJpbmcuT25lWmVyb09uZS5ldmVudC4xMDAyLm1lc3NhZ2UpIj48L2V2ZW50Pg0KCQkJCTwvZXZlbnRzPg0KCQkJCTxsZXZlbHM+PC9sZXZlbHM+DQoJCQkJPGNoYW5uZWxzPg0KCQkJCQk8Y2hhbm5lbCBuYW1lPSJPbmUgWmVybyBPbmUvT3BlcmF0aW9uYWwiIGNoaWQ9Ik9uZSBaZXJvIE9uZS9PcGVyYXRpb25hbCIgc3ltYm9sPSJPbmVfWmVyb19PbmVfT3BlcmF0aW9uYWwiIHR5cGU9Ik9wZXJhdGlvbmFsIiBlbmFibGVkPSJmYWxzZSI+PC9jaGFubmVsPg0KCQkJCTwvY2hhbm5lbHM+DQoJCQkJPHRlbXBsYXRlcz4NCgkJCQkJPHRlbXBsYXRlIHRpZD0iT1pPRXZlbnRUZW1wbGF0ZSI+DQoJCQkJCQk8ZGF0YSBuYW1lPSJTb3VyY2UiIGluVHlwZT0id2luOlVuaWNvZGVTdHJpbmciIG91dFR5cGU9InhzOnN0cmluZyI+PC9kYXRhPg0KCQkJCQkJPGRhdGEgbmFtZT0iTWVzc2FnZSIgaW5UeXBlPSJ3aW46VW5pY29kZVN0cmluZyIgb3V0VHlwZT0ieHM6c3RyaW5nIj48L2RhdGE+DQoJCQkJCTwvdGVtcGxhdGU+DQoJCQkJPC90ZW1wbGF0ZXM+DQoJCQk8L3Byb3ZpZGVyPg0KCQk8L2V2ZW50cz4NCgk8L2luc3RydW1lbnRhdGlvbj4NCgk8bG9jYWxpemF0aW9uPg0KCQk8cmVzb3VyY2VzIGN1bHR1cmU9ImVuLVVTIj4NCgkJCTxzdHJpbmdUYWJsZT4NCgkJCQk8c3RyaW5nIGlkPSJsZXZlbC5XYXJuaW5nIiB2YWx1ZT0iV2FybmluZyI+PC9zdHJpbmc+DQoJCQkJPHN0cmluZyBpZD0ibGV2ZWwuSW5mb3JtYXRpb25hbCIgdmFsdWU9IkluZm9ybWF0aW9uIj48L3N0cmluZz4NCgkJCQk8c3RyaW5nIGlkPSJsZXZlbC5FcnJvciIgdmFsdWU9IkVycm9yIj48L3N0cmluZz4NCgkJCQk8c3RyaW5nIGlkPSJPbmVaZXJvT25lLmV2ZW50LjEwMDIubWVzc2FnZSIgdmFsdWU9IiUxJXIlMiI+PC9zdHJpbmc+DQoJCQkJPHN0cmluZyBpZD0iT25lWmVyb09uZS5ldmVudC4xMDAxLm1lc3NhZ2UiIHZhbHVlPSIlMSVyJTIiPjwvc3RyaW5nPg0KCQkJCTxzdHJpbmcgaWQ9Ik9uZVplcm9PbmUuZXZlbnQuMTAwMC5tZXNzYWdlIiB2YWx1ZT0iJTElciUyIj48L3N0cmluZz4NCgkJCTwvc3RyaW5nVGFibGU+DQoJCTwvcmVzb3VyY2VzPg0KCTwvbG9jYWxpemF0aW9uPg0KPC9pbnN0cnVtZW50YXRpb25NYW5pZmVzdD4="
# Run, and exit with 0 for success or 1 for failure
[Int32] $ExitCode = 1
Try {
    # Determine if this is 32-bit PowerShell on 64-bit Windows
    If ((Test-OZOWow64Process) -eq $true) {
        # 32-bit; the paths would point at the 32-bit folders, so run again in 64-bit Windows PowerShell and pass on its exit code
        $ExitCode = Invoke-OZO64BitRelaunch -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters
    } Else {
        $ExitCode = Invoke-OZOProviderSetup -Remove $Remove.IsPresent -Dllx86Base64 $dllx86Base64 -Dllx64Base64 $dllx64Base64 -ManifestBase64 $manifestBase64
    }
} Catch {
    Write-OZOProvider -Message ("Unexpected error: " + $_.Exception.Message) -Level "Error"
    $ExitCode = 1
}
exit $ExitCode
