#Requires -RunAsAdministrator
#Requires -Version 5.1
#Requires -PSEdition Desktop

<#PSScriptInfo
    .VERSION 1.0.1
    .GUID 0e6ba28d-02be-4527-9412-bc0547b1a2be
    .AUTHOR Andy Lievertz <alievertz@onezeroone.dev>
    .COMPANYNAME One Zero One
    .COPYRIGHT Copyright (C) 2024-2026 Andy Lievertz. Released under the GNU General Public License, version 2 only (GPL-2.0-only).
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
    Installs, updates or removes the One Zero One Windows event log provider.
    .DESCRIPTION
    The ozo-windows-event-log-provider-setup script installs the "One Zero One" Windows event log provider, which the OZOLogger module and other One Zero One scripts write to. It writes a message DLL and an instrumentation manifest, both embedded in the script, to the One Zero One\OZO-Windows-Event-Log-Provider folder in Program Files, registers them with wevtutil, and enables the One Zero One/Operational log with a maximum size of at least 20 MB. It then makes sure that version 1.2.1 of the OZOLogger module is installed for all users; when it isn't, the script downloads it from the PowerShell Gallery and checks its signatures before installing it. PowerShellGet needs the NuGet package provider for that download, so the script installs the provider for all users when it's missing. PowerShell downloads the provider from Microsoft over HTTPS, as it does the first time Install-Module is used on a computer; unlike OZOLogger, the provider's signature and hash aren't checked.

    The script can run again at any time. When the installed files differ from the ones in the script, it updates them, and keeps a larger log size that an administrator set. When they're current, it changes nothing, except to enable the log if it was disabled, to grow it to 20 MB if it's smaller, and to delete old copies of the files that an earlier update couldn't delete.

    With the Remove parameter, the script unregisters the provider and deletes its files instead. It leaves the log's events and the OZOLogger module in place.

    The script runs only in an elevated Windows PowerShell 5.1 session; PowerShell 7 refuses to run it. Started from 32-bit Windows PowerShell on 64-bit Windows, it runs itself again in 64-bit Windows PowerShell and exits with that run's exit code.
    .PARAMETER Remove
    Unregisters the One Zero One provider and deletes its DLL, its manifest and its folder in Program Files. The log's events and the OZOLogger module are left in place. On a computer without the provider, the script reports that there is nothing to remove and exits with 0. If the provider's folder is still there because an earlier run with Remove couldn't delete it, the script deletes the folder instead and exits with 0. If the provider's folder, or the One Zero One folder above it, is a link or junction, or the script can't tell, it deletes neither and logs a warning; it still exits with 0.
    .PARAMETER WhatIf
    Shows what would happen if the script runs. The script doesn't change the computer, but it still reads the provider's state and logs its messages.
    .PARAMETER Confirm
    Prompts you for confirmation before the script installs, updates or removes the provider, changes the log's settings or installs OZOLogger.
    .EXAMPLE
    ozo-windows-event-log-provider-setup
    Installs the One Zero One provider, or updates it when the installed files differ, and makes sure that OZOLogger 1.2.1 is installed for all users.
    .EXAMPLE
    ozo-windows-event-log-provider-setup -Remove
    Unregisters the provider and deletes its files, leaving the log's events in place.
    .EXAMPLE
    ozo-windows-event-log-provider-setup -WhatIf
    Shows what the script would install, update or change, without changing anything.
    .INPUTS
    None. You can't pipe objects to this script.
    .OUTPUTS
    None. The script doesn't write objects to the pipeline. It writes its messages to the One Zero One log, or to the Microsoft-Windows-PowerShell/Operational log while the provider isn't registered, and to the verbose stream.

    The exit code is 0 on success, including when there is nothing to remove, when the PowerShell Gallery can't be reached to download OZOLogger, and with the WhatIf parameter. It is 1 when the script fails: for example, when wevtutil reports an error, when the processor isn't x86 or x64, when OZOLogger fails its signature or version check or can't be installed, or when the NuGet package provider that the download needs can't be installed. When OZOLogger is the only problem, the provider is already installed and its log set up, even though the exit code is 1. The script never needs a restart, so it doesn't return 3010, the One Zero One exit code for "restart needed".
    .LINK
    https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md
    .LINK
    https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/GUIDE.md
    .NOTES
    This script requires Administrator privileges, Windows PowerShell 5.1 and an x86 or x64 processor; ARM64 isn't supported. Any local user can write to the One Zero One log, and read it. A copy of OZOLogger installed for the current user only, in Documents\WindowsPowerShell\Modules, comes first in the module path, so PowerShell loads it instead of the all-users copy that this script installs and checks.

    Copyright (C) 2024-2026 Andy Lievertz. SPDX-License-Identifier: GPL-2.0-only. This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
#>
# Parameters
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(HelpMessage='Unregisters the One Zero One provider and deletes its DLL, its manifest and its folder in Program Files. The log''s events and the OZOLogger module are left in place. On a computer without the provider, the script reports that there is nothing to remove and exits with 0. If the provider''s folder is still there because an earlier run with Remove couldn''t delete it, the script deletes the folder instead and exits with 0. If the provider''s folder, or the One Zero One folder above it, is a link or junction, or the script can''t tell, it deletes neither and logs a warning; it still exits with 0.')][Switch]$Remove
)
# Use strict mode to catch uninitialized variables and missing properties
Set-StrictMode -Version Latest

# FUNCTIONS
# Write-OZOProvider function
Function Write-OZOProvider {
    <#
        .SYNOPSIS
        Writes a message to the One Zero One log, or to the PowerShell log when that provider isn't registered.
        .PARAMETER Message
        Specifies the message to write.
        .PARAMETER Level
        Specifies the message's level: Information, Warning or Error. The default is Information.
    #>
    # Parameters
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Message,
        [Parameter(Mandatory = $false)][ValidateSet("Information", "Warning", "Error")][String] $Level = "Information"
    )
    # Map the level to the provider's event ID
    [Int32] $Id = @{ "Information" = 1000; "Warning" = 1001; "Error" = 1002 }[$Level]
    # Set the script name to its published name, for when there is no script path
    [String] $ScriptName = "ozo-windows-event-log-provider-setup.ps1"
    # Determine if there is a script path
    If ([String]::IsNullOrEmpty($PSCommandPath) -eq $false) {
        # There is a script path; use its file name
        $ScriptName = Split-Path -Path $PSCommandPath -Leaf
    }
    # Write the message to the verbose stream as well
    Write-Verbose -Message ($Level + ": " + $Message)
    # Try to write to the One Zero One provider
    Try {
        New-WinEvent -ProviderName "One Zero One" -Id $Id -Payload @($ScriptName, $Message) -ErrorAction Stop
        # Success
    } Catch {
        # Failure; the provider is most likely not registered (before an install, or briefly during an update), so try the PowerShell provider
        Try {
            New-WinEvent -ProviderName "Microsoft-Windows-PowerShell" -Id 4100 -Payload @($ScriptName, "Script output.", $Message) -ErrorAction Stop
            # Success
        } Catch {
            # Failure; neither log accepted the message, so warn rather than fail the step that was logging
            Write-Warning -Message ("Unable to write to the event log: " + $Message)
        }
    }
}

# Test-OZOWow64Process function
Function Test-OZOWow64Process {
    <#
        .SYNOPSIS
        Returns true when this is a 32-bit process on 64-bit Windows.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param ()
    # Return true when the operating system is 64-bit and this process isn't
    return ([Environment]::Is64BitOperatingSystem -eq $true -and [Environment]::Is64BitProcess -eq $false)
}

# Get-OZORelaunchArgument function
Function Get-OZORelaunchArgument {
    <#
        .SYNOPSIS
        Builds the command line that runs this script again in 64-bit Windows PowerShell, with the same switches.
        .DESCRIPTION
        Passes on -Remove, -WhatIf, -Confirm, -Verbose and -Debug when they are set; a switch set to false is the default, so it is left out. Passes on -NonInteractive when this host was started with it. Quotes the script path, which Windows doesn't allow to contain a double quote.
        .PARAMETER ScriptPath
        Specifies the full path of this script.
        .PARAMETER BoundParameters
        Specifies this script's $PSBoundParameters.
        .PARAMETER HostArgument
        Specifies this host's command-line arguments. The default is [Environment]::GetCommandLineArgs().
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ScriptPath,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Hashtable] $BoundParameters,
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][String[]] $HostArgument = [Environment]::GetCommandLineArgs()
    )
    # Start with the execution policy; the operator already chose to run this file, so the relaunch bypasses only the process-level policy for the same file
    [System.Collections.Generic.List[String]] $Arguments = @("-NoProfile", "-ExecutionPolicy", "Bypass")
    # Determine if this host was started with -NonInteractive (any prefix from -noni up)
    If (@($HostArgument | Where-Object { $_ -match '^[-/]noni(n|nt|nte|nter|ntera|nterac|nteract|nteracti|nteractiv|nteractive)?$' }).Count -gt 0) {
        # Host was started with -NonInteractive; pass it on
        $Arguments.Add("-NonInteractive")
    }
    # Add the script path, quoted
    $Arguments.Add("-File")
    $Arguments.Add(('"' + $ScriptPath + '"'))
    # Iterate over the switches this script passes on
    ForEach ($Name in @("Remove", "WhatIf", "Confirm", "Verbose", "Debug")) {
        # Determine if the switch is set
        If ($BoundParameters.ContainsKey($Name) -eq $true -and [Boolean]$BoundParameters[$Name] -eq $true) {
            # Switch is set; pass it on
            $Arguments.Add("-" + $Name)
        }
    }
    # Return the arguments as one command line
    return ($Arguments -join " ")
}

# Invoke-OZOProcess function
Function Invoke-OZOProcess {
    <#
        .SYNOPSIS
        Starts a program in this console, waits for it and returns its exit code.
        .PARAMETER FilePath
        Specifies the program to start.
        .PARAMETER Arguments
        Specifies the program's command line, quoted as the program expects.
    #>
    # Parameters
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
    # Try to wait for the program to finish
    Try {
        $Process.WaitForExit()
        # Success; return its exit code
        return [Int32]$Process.ExitCode
    } Finally {
        # Release the process
        $Process.Dispose()
    }
}

# Invoke-OZO64BitRelaunch function
Function Invoke-OZO64BitRelaunch {
    <#
        .SYNOPSIS
        Runs this script again in 64-bit Windows PowerShell and returns that run's exit code.
        .DESCRIPTION
        From 32-bit PowerShell on 64-bit Windows, Program Files and System32 point at the 32-bit folders, so the DLL would land where the Event Log service doesn't look. The relaunch uses Sysnative, which reaches the 64-bit System32 from a 32-bit process. An environment variable marks the child, so that a child that is somehow still 32-bit fails instead of relaunching again. Returns 1 when the relaunch can't run.
        .PARAMETER ScriptPath
        Specifies the full path of this script.
        .PARAMETER BoundParameters
        Specifies this script's $PSBoundParameters.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][String] $ScriptPath,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][Hashtable] $BoundParameters
    )
    # Determine if this process is already a relaunch
    If ([Environment]::GetEnvironmentVariable("OZO_WEL_RELAUNCHED", "Process") -eq "1") {
        # Process is a relaunch and still 32-bit; log an error
        Write-OZOProvider -Message "Still running in 32-bit PowerShell after relaunching; run this script from 64-bit Windows PowerShell." -Level "Error"
        # Return
        return 1
    }
    # Determine if there is no script file to run again
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $true -or (Test-Path -LiteralPath $ScriptPath -PathType Leaf) -eq $false) {
        # There is no script file; log an error
        Write-OZOProvider -Message "Running in 32-bit PowerShell on 64-bit Windows, and the script file can't be found to relaunch it; run it from 64-bit Windows PowerShell." -Level "Error"
        # Return
        return 1
    }
    # Set the path of 64-bit Windows PowerShell; Sysnative exists only for 32-bit processes, where it reaches the 64-bit System32
    [String] $PowerShell = Join-Path -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) -ChildPath "Sysnative\WindowsPowerShell\v1.0\powershell.exe"
    Write-OZOProvider -Message "Running in 32-bit PowerShell on 64-bit Windows; relaunching in 64-bit Windows PowerShell." -Level "Information"
    # Mark the child as a relaunch; process scope only, and removed again afterwards
    [Environment]::SetEnvironmentVariable("OZO_WEL_RELAUNCHED", "1", "Process")
    # Try to run this script in 64-bit Windows PowerShell
    Try {
        [Int32] $ExitCode = Invoke-OZOProcess -FilePath $PowerShell -Arguments (Get-OZORelaunchArgument -ScriptPath $ScriptPath -BoundParameters $BoundParameters)
        # Success
    } Catch {
        # Failure; log an error
        Write-OZOProvider -Message ("Unable to start " + $PowerShell + "; run this script from 64-bit Windows PowerShell. " + $_.Exception.Message) -Level "Error"
        # Return
        return 1
    } Finally {
        # Remove the relaunch mark
        [Environment]::SetEnvironmentVariable("OZO_WEL_RELAUNCHED", $null, "Process")
    }
    # Log the child's exit code
    Write-OZOProvider -Message ("64-bit Windows PowerShell finished with exit code " + $ExitCode + ".") -Level "Information"
    # Return
    return $ExitCode
}

# Get-OZOProgramFilesPath function
Function Get-OZOProgramFilesPath {
    <#
        .SYNOPSIS
        Returns the Program Files folder, from Windows rather than from the process environment.
        .DESCRIPTION
        The script relaunches itself from 32-bit PowerShell on 64-bit Windows, so this always runs in a native process and gets the folder the Event Log service expands %PROGRAMFILES% to.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param ()
    # Return the Program Files folder
    return [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
}

# Get-OZOWevtutilPath function
Function Get-OZOWevtutilPath {
    <#
        .SYNOPSIS
        Returns the path of wevtutil.exe in System32, from Windows rather than from the process environment.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param ()
    # Return the path of wevtutil.exe
    return (Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "wevtutil.exe")
}

# Get-OZOProcessorArchitecture function
Function Get-OZOProcessorArchitecture {
    <#
        .SYNOPSIS
        Returns the processor architecture number (0 x86, 9 x64, 12 ARM64), or -1 when the processors disagree or none is reported.
        .DESCRIPTION
        CIM_Processor returns one object per socket, so a two-socket server returns two. Throws when the processors can't be read.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([Int32])]
    Param ()
    # Get the distinct architectures of all processors
    [Object[]] $Architectures = @(Get-CimInstance -ClassName CIM_Processor -ErrorAction Stop | Select-Object -ExpandProperty Architecture -Unique)
    # Determine if every processor reports the same architecture
    If ($Architectures.Count -eq 1) {
        # Every processor reports the same architecture; return it
        return [Int32]$Architectures[0]
    }
    # Return -1 for no architecture or a mix, which is unsupported
    return -1
}

# Get-OZOProviderConfiguration function
Function Get-OZOProviderConfiguration {
    <#
        .SYNOPSIS
        Builds the configuration: names, paths, the processor architecture and the DLL for it.
        .DESCRIPTION
        DllBase64 is $null when the processor isn't x86 or x64. Throws when the processor can't be read.
        .PARAMETER Dllx86Base64
        Specifies the x86 message DLL, base64-encoded.
        .PARAMETER Dllx64Base64
        Specifies the x64 message DLL, base64-encoded.
        .PARAMETER ManifestBase64
        Specifies the provider's instrumentation manifest: the exact bytes of ozo-messages.man, base64-encoded.
    #>
    # Parameters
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
    # Get the processor architecture, with no DLL until one is chosen; see https://learn.microsoft.com/en-us/windows/win32/cimwin32prov/win32-processor
    [Int32]  $Architecture     = Get-OZOProcessorArchitecture
    [String] $ArchitectureName = "unknown or mixed"
    $DllBase64 = $null
    # Switch on the architecture to name it and choose the DLL; only x86 and x64 have one
    Switch ($Architecture) {
        0 {
            # Architecture is x86; name it and choose the x86 DLL
            $ArchitectureName = "x86"
            $DllBase64        = $Dllx86Base64
        }
        9 {
            # Architecture is x64; name it and choose the x64 DLL
            $ArchitectureName = "x64"
            $DllBase64        = $Dllx64Base64
        }
        5 {
            # Architecture is ARM; name it, with no DLL
            $ArchitectureName = "ARM"
        }
        6 {
            # Architecture is Itanium; name it, with no DLL
            $ArchitectureName = "Itanium"
        }
        12 {
            # Architecture is ARM64; name it, with no DLL
            $ArchitectureName = "ARM64"
        }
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
        # The SHA256 of each code file of OZOLogger 1.2.1 as published on the PowerShell Gallery; a new ModuleVersion needs new hashes, set together (KNOWLEDGE.md)
        ModuleFileHash            = @{
            "OZOLogger.psd1" = "EB0C138DE76D648D25A1AACAEB1E4521E7EDC2D28D4BFBB5B7C3D5E5941CA057"
            "OZOLogger.psm1" = "3EA724C7CE3CE770C74A2AF18B56BD3F85194AA46B7998A918A0CF1895A72B79"
        }
        ModuleRoot               = (Join-Path -Path $ProgramFiles -ChildPath "WindowsPowerShell\Modules")
        # The lowest NuGet package provider version that PowerShellGet accepts for Save-Module
        NuGetMinimumVersion      = "2.8.5.201"
    }
}

# Test-OZOProviderRegistered function
Function Test-OZOProviderRegistered {
    <#
        .SYNOPSIS
        Returns true when the provider is registered.
        .PARAMETER ProviderName
        Specifies the provider's name.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ProviderName
    )
    # Try to get the provider
    Try {
        $null = Get-WinEvent -ListProvider $ProviderName -ErrorAction Stop
        # Success; the provider exists, so log it and return true
        Write-OZOProvider -Message "Provider exists." -Level "Information"
        return $true
    } Catch {
        # Failure; the provider does not exist, so log it and return false
        Write-OZOProvider -Message "Provider does not exist." -Level "Information"
        return $false
    }
}

# Test-OZOFileCurrent function
Function Test-OZOFileCurrent {
    <#
        .SYNOPSIS
        Returns true when an installed file (the DLL or the manifest) is byte-for-byte the payload.
        .PARAMETER LiteralPath
        Specifies the installed file.
        .PARAMETER Base64
        Specifies the payload, base64-encoded.
        .PARAMETER Kind
        Specifies the kind of file, DLL or Manifest, for the log messages.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $LiteralPath,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Base64,
        [Parameter(Mandatory = $true)][ValidateSet("DLL", "Manifest")][String] $Kind
    )
    # Set the words for the log messages, for the manifest
    [String] $Plural = "manifests"
    [String] $Lower  = "manifest"
    # Determine if this is the DLL
    If ($Kind -eq "DLL") {
        # This is the DLL; use the words for the DLL
        $Plural = "DLLs"
        $Lower  = "DLL"
    }
    # Determine if the file does not exist
    If ((Test-Path -LiteralPath $LiteralPath -PathType Leaf) -eq $false) {
        # File does not exist; log it and return false
        Write-OZOProvider -Message ($Kind + " does not exist.") -Level "Information"
        return $false
    }
    # File exists; log it
    Write-OZOProvider -Message ($Kind + " exists.") -Level "Information"
    # Determine if the file differs from the payload; base64 is case-sensitive, so compare with -cne
    If ([System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($LiteralPath)) -cne $Base64) {
        # File differs from the payload; log it and return false
        Write-OZOProvider -Message ("There are differences between the " + $Plural + ".") -Level "Information"
        return $false
    }
    # File matches the payload; log it and return true
    Write-OZOProvider -Message ("The " + $Lower + " has not changed.") -Level "Information"
    return $true
}

# Get-OZOProviderAction function
Function Get-OZOProviderAction {
    <#
        .SYNOPSIS
        Decides what to do: Install, Update, Skip, Remove or NothingToRemove.
        .PARAMETER ProviderExists
        Specifies whether the provider is registered.
        .PARAMETER FilesChanged
        Specifies whether the installed DLL or manifest is missing or differs from the payload.
        .PARAMETER Remove
        Specifies whether the operator asked for removal.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][Boolean] $ProviderExists,
        [Parameter(Mandatory = $true)][Boolean] $FilesChanged,
        [Parameter(Mandatory = $true)][Boolean] $Remove
    )
    # Determine if the operator asked for removal
    If ($Remove -eq $true) {
        # Operator asked for removal; determine if there is a provider to remove
        If ($ProviderExists -eq $true) {
            # There is a provider; return Remove
            return "Remove"
        }
        # Return NothingToRemove, since there is no provider
        return "NothingToRemove"
    }
    # Determine if the provider is missing
    If ($ProviderExists -eq $false) {
        # Provider is missing; return Install
        return "Install"
    }
    # Determine if the DLL or manifest has changed
    If ($FilesChanged -eq $true) {
        # DLL or manifest has changed; return Update
        return "Update"
    }
    # Return Skip, since the provider is registered and its files are current
    return "Skip"
}

# Invoke-OZOWevtutil function
Function Invoke-OZOWevtutil {
    <#
        .SYNOPSIS
        Runs wevtutil.exe and returns its exit code; under -WhatIf it doesn't run and returns 0.
        .PARAMETER Path
        Specifies the full path of wevtutil.exe.
        .PARAMETER ArgumentList
        Specifies the arguments, one per element; PowerShell quotes elements that contain spaces.
        .PARAMETER Target
        Specifies what the change acts on, for the WhatIf and Confirm messages.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]   $Path,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $ArgumentList,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]   $Target
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($Target, ("wevtutil " + ($ArgumentList -join " ")))) {
        # Operator wants the change; run wevtutil with the call operator, so $LASTEXITCODE is set, keep its output in the verbose stream, and don't let an inherited -ErrorAction Stop turn its standard error into an exception
        $ErrorActionPreference = "Continue"
        & $Path @ArgumentList 2>&1 | ForEach-Object { Write-Verbose -Message ([String]$_) }
        # Return its exit code
        return [Int32]$LASTEXITCODE
    }
    # Return 0, since nothing ran (-WhatIf, or declined at -Confirm)
    return 0
}

# Write-OZOProviderFile function
Function Write-OZOProviderFile {
    <#
        .SYNOPSIS
        Writes bytes to a file, replacing it.
        .PARAMETER LiteralPath
        Specifies the full path of the file.
        .PARAMETER Bytes
        Specifies the content to write.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath,
        [Parameter(Mandatory = $true)][Byte[]] $Bytes
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($LiteralPath, "Write file")) {
        # Operator wants the change; write the file
        [System.IO.File]::WriteAllBytes($LiteralPath, $Bytes)
    }
}

# Move-OZOItem function
Function Move-OZOItem {
    <#
        .SYNOPSIS
        Renames or moves a file or folder; refuses when the destination exists.
        .PARAMETER LiteralPath
        Specifies the full path of the file or folder.
        .PARAMETER Destination
        Specifies the full path it moves to.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath,
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $Destination
    )
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess($LiteralPath, ("Move to " + $Destination))) {
        # Operator wants the change; determine if the item is a folder
        If ((Test-Path -LiteralPath $LiteralPath -PathType Container) -eq $true) {
            # Item is a folder; move the folder
            [System.IO.Directory]::Move($LiteralPath, $Destination)
        } Else {
            # Item is a file; move the file
            [System.IO.File]::Move($LiteralPath, $Destination)
        }
    }
}

# Remove-OZOItem function
Function Remove-OZOItem {
    <#
        .SYNOPSIS
        Deletes a file or a folder with its contents; does nothing when it doesn't exist. Throws on failure.
        .PARAMETER LiteralPath
        Specifies the full path of the file or folder.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath
    )
    # Determine if the item exists
    If ((Test-Path -LiteralPath $LiteralPath) -eq $true) {
        # Item exists; determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($LiteralPath, "Delete")) {
            # Operator wants the change; delete the item
            Remove-Item -LiteralPath $LiteralPath -Recurse -Force -Confirm:$false -ErrorAction Stop
        }
    }
}

# Wait-OZOFileRelease function
Function Wait-OZOFileRelease {
    <#
        .SYNOPSIS
        Waits for a number of seconds, so that the Event Log service can release a DLL it still maps. Tests mock it, so they don't wait.
        .PARAMETER Seconds
        Specifies how long to wait, in seconds.
    #>
    # Parameters
    [CmdletBinding()]
    Param (
        [Parameter(Mandatory = $true)][ValidateRange(1, 60)][Int32] $Seconds
    )
    # Wait
    Start-Sleep -Seconds $Seconds
}

# New-OZOFolder function
Function New-OZOFolder {
    <#
        .SYNOPSIS
        Creates a folder and any missing parents; does nothing when it exists. Throws on failure.
        .PARAMETER LiteralPath
        Specifies the full path of the folder.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath
    )
    # Determine if the folder is missing
    If ((Test-Path -LiteralPath $LiteralPath -PathType Container) -eq $false) {
        # Folder is missing; determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($LiteralPath, "Create folder")) {
            # Operator wants the change; create the folder
            $null = New-Item -ItemType Directory -Path $LiteralPath -Force -Confirm:$false -ErrorAction Stop
        }
    }
}

# Clear-OZOProviderLeftover function
Function Clear-OZOProviderLeftover {
    <#
        .SYNOPSIS
        Deletes .new and .old files that an earlier, interrupted or locked update left in the provider's folder.
        .DESCRIPTION
        Runs on every install, update and already-current run. A file the Event Log service still maps can't be deleted; that is reported in the verbose stream and left for a later run, and so is a folder that can't be listed.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Determine if the provider's folder exists
    If ((Test-Path -LiteralPath $Configuration.FolderPath -PathType Container) -eq $true) {
        # Folder exists; try to list the leftovers: ozo-messages.dll.new-<id>, ozo-messages.man.old-<id> and so on
        Try {
            [Object[]] $Leftovers = @(Get-ChildItem -LiteralPath $Configuration.FolderPath -File -Force -ErrorAction Stop | Where-Object { $_.Name -match '^ozo-messages\.(dll|man)\.(new|old)-[0-9a-f]{32}$' })
            # Success
        } Catch {
            # Failure; report it in the verbose stream and leave the leftovers for a later run
            Write-Verbose -Message ("Unable to list the leftover files in " + $Configuration.FolderPath + "; a later run will try again. " + $_.Exception.Message)
            # Return
            return
        }
        # Iterate over the leftovers
        ForEach ($Leftover in $Leftovers) {
            # Determine if the operator wants this change
            If ($PSCmdlet.ShouldProcess($Leftover.FullName, "Delete leftover file")) {
                # Operator wants the change; try to delete the leftover
                Try {
                    Remove-OZOItem -LiteralPath $Leftover.FullName -Confirm:$false
                    # Success
                } Catch {
                    # Failure; the file is still in use, so report it in the verbose stream and leave it for a later run
                    Write-Verbose -Message ("Leftover file " + $Leftover.FullName + " is still in use; it will be deleted by a later run. " + $_.Exception.Message)
                }
            }
        }
    }
}

# Get-OZOChannelSetting function
Function Get-OZOChannelSetting {
    <#
        .SYNOPSIS
        Returns each of the provider's channels that exists, with whether it's enabled and its maximum size in bytes.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Iterate over the channels
    ForEach ($ChannelName in $Configuration.ChannelNames) {
        # Build the channel's full name
        [String] $Channel = $Configuration.ProviderName + "/" + $ChannelName
        # Try to read the channel's settings
        Try {
            $Log = Get-WinEvent -ListLog $Channel -ErrorAction Stop
            # Success; output the channel's settings
            [PSCustomObject]@{ Channel = $Channel; Enabled = [Boolean]$Log.IsEnabled; MaximumSizeInBytes = [Int64]$Log.MaximumSizeInBytes }
        } Catch {
            # Failure; the channel doesn't exist or can't be read, so leave it out
            Write-Verbose -Message ("Unable to read the settings of " + $Channel + ": " + $_.Exception.Message)
        }
    }
}

# Set-OZOProviderChannel function
Function Set-OZOProviderChannel {
    <#
        .SYNOPSIS
        Enables the provider's channels and makes each at least the configured size (20 MB), never smaller than it was. Returns true on success.
        .DESCRIPTION
        Reads each channel's settings and runs wevtutil sl only when the channel is disabled or smaller than it should be, so a run that changes nothing calls nothing. The size is the largest of the configured size, the size now, and the size before an update (PreviousSetting), so a larger size an administrator set survives updates. Retention isn't touched: the manifest leaves it at the default, circular. Any further channel settings belong here.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
        .PARAMETER PreviousSetting
        Specifies the channels' settings from Get-OZOChannelSetting, read before an update unregistered them.
        .PARAMETER WarnIfDisabled
        Logs a warning when a channel was disabled, once wevtutil has enabled it, so that the warning isn't lost. Use it where the provider was already current, where a disabled channel means someone turned it off.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration,
        [Parameter(Mandatory = $false)][AllowEmptyCollection()][PSCustomObject[]] $PreviousSetting = @(),
        [Parameter(Mandatory = $false)][Switch] $WarnIfDisabled
    )
    # Get the channels' settings now
    [Object[]] $Current = @(Get-OZOChannelSetting -Configuration $Configuration)
    # Iterate over the channels
    ForEach ($ChannelName in $Configuration.ChannelNames) {
        # Build the channel's full name, and start from the configured size
        [String] $Channel = $Configuration.ProviderName + "/" + $ChannelName
        [Int64] $Size = $Configuration.LogMinimumSizeBytes
        # Iterate over what is known of the channel now and before the update, to take the largest size
        ForEach ($Setting in @(@($Current) + @($PreviousSetting) | Where-Object { $null -ne $_ -and $_.Channel -eq $Channel })) {
            # Determine if this is a larger size
            If ($Setting.MaximumSizeInBytes -gt $Size) {
                # Larger size; use it
                $Size = $Setting.MaximumSizeInBytes
            }
        }
        # Get this channel's settings now
        [Object[]] $Now = @($Current | Where-Object { $_.Channel -eq $Channel })
        # Determine if the channel is enabled and at least the right size already
        If ($Now.Count -eq 1 -and $Now[0].Enabled -eq $true -and $Now[0].MaximumSizeInBytes -ge $Size) {
            # Channel is enabled and large enough; go on to the next channel
            Continue
        }
        # Determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($Channel, ("Enable the channel and set its maximum size to " + $Size + " bytes"))) {
            # Operator wants the change; enable the channel and set its size
            [Int32] $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("sl", $Channel, "/e:true", ("/ms:" + $Size)) -Target $Channel -Confirm:$false
            # Determine if wevtutil failed
            If ($ExitCode -ne 0) {
                # wevtutil failed; log an error and return false
                Write-OZOProvider -Message ("wevtutil sl failed with exit code " + $ExitCode + "; the channel " + $Channel + " may not be enabled or the right size.") -Level "Error"
                return $false
            }
            # wevtutil succeeded; determine if the channel existed but was disabled, and a warning was asked for (only now, because a disabled channel drops events without an error)
            If ($Now.Count -eq 1 -and $Now[0].Enabled -eq $false -and $WarnIfDisabled -eq $true) {
                # Channel was disabled; log a warning
                Write-OZOProvider -Message ("The channel " + $Channel + " was disabled, so this script enabled it again.") -Level "Warning"
            }
            # Log the channel's new settings
            Write-OZOProvider -Message ("Enabled the channel " + $Channel + " with a maximum size of " + $Size + " bytes.") -Level "Information"
        }
    }
    # Return
    return $true
}

# Restore-OZOProviderFile function
Function Restore-OZOProviderFile {
    <#
        .SYNOPSIS
        Puts back the installed files that an update renamed to .old, and deletes the staged .new files. Returns true when everything was put back.
        .PARAMETER File
        Specifies the file records from Install-OZOProvider (Path, Staged, Backup).
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([Boolean])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject[]] $File
    )
    # Control variable
    [Boolean] $Restored = $true
    # Iterate over the files
    ForEach ($Record in $File) {
        # Determine if the operator wants this change
        If ($PSCmdlet.ShouldProcess($Record.Path, "Restore the previous file")) {
            # Operator wants the change; try to restore the file
            Try {
                # Determine if the previous file was renamed aside
                If ((Test-Path -LiteralPath $Record.Backup -PathType Leaf) -eq $true) {
                    # Previous file was renamed aside; delete the new file at the real name, then rename the previous one back
                    Remove-OZOItem -LiteralPath $Record.Path -Confirm:$false
                    Move-OZOItem -LiteralPath $Record.Backup -Destination $Record.Path -Confirm:$false
                }
                # Delete the staged copy, if it's still there
                Remove-OZOItem -LiteralPath $Record.Staged -Confirm:$false
                # Success
            } Catch {
                # Failure; log an error and remember it
                Write-OZOProvider -Message ("Unable to restore " + $Record.Path + ": " + $_.Exception.Message) -Level "Error"
                $Restored = $false
            }
        }
    }
    # Return
    return $Restored
}

# Install-OZOProvider function
Function Install-OZOProvider {
    <#
        .SYNOPSIS
        Installs or updates the provider. Returns Done, Failed or Skipped (-WhatIf, or declined at -Confirm).
        .DESCRIPTION
        Writes the new files beside the installed ones first and checks them, then renames the installed files aside and the new ones into place, and only then unregisters the old provider and registers the new one. A failure before the unregistration leaves the installed provider as it was; a failure to register puts the previous files back and registers them again. Renaming works even while the Event Log service maps the DLL, which overwriting doesn't.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
        .PARAMETER ProviderExists
        Specifies whether the provider is registered now (an update) or not (an install).
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration,
        [Parameter(Mandatory = $true)][Boolean] $ProviderExists
    )
    # Describe the operation as an install
    [String] $Operation = "Install the event log provider"
    # Determine if this is an update
    If ($ProviderExists -eq $true) {
        # This is an update; describe it as one
        $Operation = "Update the event log provider"
    }
    # Determine if the operator declines this change
    If ($PSCmdlet.ShouldProcess($Configuration.ProviderName, $Operation) -eq $false) {
        # Operator declines (-WhatIf, or no at -Confirm); return Skipped
        return "Skipped"
    }
    Write-OZOProvider -Message "Adding provider." -Level "Information"
    # Describe the two files: the installed name, the staged .new name and the .old name the installed file is renamed to
    [String] $Suffix = [Guid]::NewGuid().ToString("N")
    [PSCustomObject[]] $Files = @(
        [PSCustomObject]@{ Path = $Configuration.DllPath; Staged = ($Configuration.DllPath + ".new-" + $Suffix); Backup = ($Configuration.DllPath + ".old-" + $Suffix); Bytes = [System.Convert]::FromBase64String($Configuration.DllBase64) },
        [PSCustomObject]@{ Path = $Configuration.ManifestPath; Staged = ($Configuration.ManifestPath + ".new-" + $Suffix); Backup = ($Configuration.ManifestPath + ".old-" + $Suffix); Bytes = [System.Convert]::FromBase64String($Configuration.ManifestBase64) }
    )
    ## STAGE
    # Try to create the folder, clear what earlier runs left, and write the .new files and read them back; nothing registered is touched yet
    Try {
        New-OZOFolder -LiteralPath $Configuration.FolderPath -Confirm:$false
        Clear-OZOProviderLeftover -Configuration $Configuration -Confirm:$false
        # Iterate over the files to write each staged copy
        ForEach ($Record in $Files) {
            Write-OZOProviderFile -LiteralPath $Record.Staged -Bytes $Record.Bytes -Confirm:$false
            # Determine if the staged file doesn't read back exactly as written
            If ([System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Record.Staged)) -cne [System.Convert]::ToBase64String($Record.Bytes)) {
                # Staged file differs from the payload; throw to the Catch
                throw ("The staged file " + $Record.Staged + " doesn't match the payload.")
            }
        }
        # Success
    } Catch {
        # Failure; log an error and delete the staged files
        Write-OZOProvider -Message ("Unable to write the new provider files; the installed provider was not changed. " + $_.Exception.Message) -Level "Error"
        $null = Restore-OZOProviderFile -File $Files -Confirm:$false
        # Return
        return "Failed"
    }
    ## SWAP
    # Try to rename each installed file to .old, then the .new file to the real name
    Try {
        # Iterate over the files
        ForEach ($Record in $Files) {
            # Determine if there is an installed file
            If ((Test-Path -LiteralPath $Record.Path -PathType Leaf) -eq $true) {
                # There is an installed file; rename it to .old
                Move-OZOItem -LiteralPath $Record.Path -Destination $Record.Backup -Confirm:$false
            }
            # Rename the .new file to the real name
            Move-OZOItem -LiteralPath $Record.Staged -Destination $Record.Path -Confirm:$false
        }
        # Success
    } Catch {
        # Failure; log an error and put the installed files back
        Write-OZOProvider -Message ("Unable to put the new provider files in place; the installed provider was not changed. " + $_.Exception.Message) -Level "Error"
        $null = Restore-OZOProviderFile -File $Files -Confirm:$false
        # Return
        return "Failed"
    }
    ## UNREGISTER
    # Set the defaults for an install, which has nothing to unregister
    [Int32] $ExitCode = 0
    [Object[]] $PreviousSetting = @()
    # Determine if a provider is registered
    If ($ProviderExists -eq $true) {
        # Provider is registered; unregister it with the manifest it was registered from (the .old copy), or with the new one, which has the same GUID, when it was missing
        [String] $OldManifest = $Configuration.ManifestPath
        # Determine if the installed manifest was renamed aside
        If ((Test-Path -LiteralPath $Files[1].Backup -PathType Leaf) -eq $true) {
            # Installed manifest was renamed aside; use the .old copy
            $OldManifest = $Files[1].Backup
        }
        # Read the channels' settings first: um deletes them, and a larger size an administrator set must survive
        $PreviousSetting = @(Get-OZOChannelSetting -Configuration $Configuration)
        # Unregister the provider
        Write-OZOProvider -Message "Removing provider." -Level "Information"
        $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("um", $OldManifest) -Target $Configuration.ProviderName -Confirm:$false
        # Determine if wevtutil failed
        If ($ExitCode -ne 0) {
            # wevtutil failed; log an error and put the installed files back
            Write-OZOProvider -Message ("wevtutil um failed with exit code " + $ExitCode + "; the installed provider is still registered and its files were put back.") -Level "Error"
            $null = Restore-OZOProviderFile -File $Files -Confirm:$false
            # Return
            return "Failed"
        }
    }
    ## REGISTER
    # Register the new manifest
    $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("im", $Configuration.ManifestPath) -Target $Configuration.ProviderName -Confirm:$false
    # Determine if wevtutil failed
    If ($ExitCode -ne 0) {
        # wevtutil failed; log an error
        Write-OZOProvider -Message ("wevtutil im failed with exit code " + $ExitCode + ".") -Level "Error"
        # Determine if a provider was registered before
        If ($ProviderExists -eq $true) {
            # Provider was registered before; put the previous files back and register them again
            [Boolean] $Restored = Restore-OZOProviderFile -File $Files -Confirm:$false
            [Int32] $RestoreCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("im", $Configuration.ManifestPath) -Target $Configuration.ProviderName -Confirm:$false
            # Determine if the previous provider is registered again
            If ($Restored -eq $true -and $RestoreCode -eq 0) {
                # Previous provider is registered again; log a warning
                Write-OZOProvider -Message "The previous provider was registered again." -Level "Warning"
            } Else {
                # Previous provider is not registered again; log an error
                Write-OZOProvider -Message ("Unable to register the previous provider again (wevtutil im exit code " + $RestoreCode + "); run this script again.") -Level "Error"
            }
        }
        # Return
        return "Failed"
    }
    ## CHANNELS
    # Determine if setting up the channels fails
    If ((Set-OZOProviderChannel -Configuration $Configuration -PreviousSetting $PreviousSetting -Confirm:$false) -eq $false) {
        # Setting up the channels failed; return Failed
        return "Failed"
    }
    ## CLEAN UP
    # Iterate over the files to delete the .old copies; the service may still map the old DLL, so a refusal is only a warning
    ForEach ($Record in $Files) {
        # Try to delete the .old copy
        Try {
            Remove-OZOItem -LiteralPath $Record.Backup -Confirm:$false
            # Success
        } Catch {
            # Failure; log a warning, since the next run deletes it
            Write-OZOProvider -Message ("Unable to delete the previous file " + $Record.Backup + " because it's still in use, so it was left in place; the next run of this script deletes it. " + $_.Exception.Message) -Level "Warning"
        }
    }
    # Return
    return "Done"
}

# Remove-OZOProviderFolder function
Function Remove-OZOProviderFolder {
    <#
        .SYNOPSIS
        Deletes the provider's folder in Program Files, and the One Zero One folder above it when that is empty. Returns Done, Warned (the folder couldn't be deleted, or was left because a link or junction was found) or Skipped (-WhatIf, or declined at -Confirm).
        .DESCRIPTION
        If either folder is a link or junction (a reparse point), or its attributes can't be read, the function deletes nothing and logs a warning, because a recursive delete could follow the link and delete files in another folder. The Event Log service can keep the DLL mapped for a few seconds after wevtutil um, so a folder that can't be deleted is tried again once, after 2 seconds; if that fails too, the function logs a warning that tells the operator to run this script with -Remove again later. Other One Zero One software may use the One Zero One folder, so it's deleted only when empty.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
        .PARAMETER WarningPrefix
        Specifies the start of the warning logged when the folder can't be deleted; the folder's path and the advice follow it.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $WarningPrefix
    )
    # Determine if the operator declines this change
    If ($PSCmdlet.ShouldProcess($Configuration.FolderPath, "Delete the provider's folder") -eq $false) {
        # Operator declines (-WhatIf, or no at -Confirm); return Skipped
        return "Skipped"
    }
    # Iterate over the provider's folder and the One Zero One folder above it; a recursive delete could follow a link or junction to somewhere else
    ForEach ($Path in @($Configuration.FolderPath, (Split-Path -Path $Configuration.FolderPath -Parent))) {
        # Control variable
        [Boolean] $IsLink = $false
        # Determine if the folder exists
        If ((Test-Path -LiteralPath $Path) -eq $true) {
            # Folder exists; try to read whether it's a link or junction (a reparse point)
            Try {
                $IsLink = (((Get-Item -LiteralPath $Path -Force -ErrorAction Stop).Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
                # Success
            } Catch {
                # Failure; treat it as a link or junction, so nothing is deleted
                Write-Verbose -Message ("Unable to read the attributes of " + $Path + ". " + $_.Exception.Message)
                $IsLink = $true
            }
        }
        # Determine if the folder is a link or junction
        If ($IsLink -eq $true) {
            # Folder is a link or junction; log a warning and delete nothing
            Write-OZOProvider -Message ($WarningPrefix + " " + $Configuration.FolderPath + " wasn't deleted, because " + $Path + " is a link or junction (or its attributes couldn't be read). Check where it points; if you delete it by hand, delete only the link, not the folder it points to.") -Level "Warning"
            # Return
            return "Warned"
        }
    }
    # Control variable
    [String] $Result = "Done"
    # Try to delete the provider's folder
    Try {
        # Try to delete it now
        Try {
            Remove-OZOItem -LiteralPath $Configuration.FolderPath -Confirm:$false
            # Success
        } Catch {
            # Failure; right after um, the Event Log service can keep the DLL mapped for a few seconds, so wait and try once more
            Write-Verbose -Message ("Unable to delete " + $Configuration.FolderPath + "; trying again in 2 seconds. " + $_.Exception.Message)
            Wait-OZOFileRelease -Seconds 2
            Remove-OZOItem -LiteralPath $Configuration.FolderPath -Confirm:$false
        }
        # Success
    } Catch {
        # Failure; log a warning that a later run with -Remove deletes the folder
        Write-OZOProvider -Message ($WarningPrefix + " " + $Configuration.FolderPath + " couldn't be deleted (the DLL may still be in use); run this script with -Remove again later. " + $_.Exception.Message) -Level "Warning"
        $Result = "Warned"
    }
    # Determine if the One Zero One folder exists and is now empty; other One Zero One software may use it
    [String] $Parent = Split-Path -Path $Configuration.FolderPath -Parent
    If ((Test-Path -LiteralPath $Parent -PathType Container) -eq $true -and @(Get-ChildItem -LiteralPath $Parent -Force -ErrorAction SilentlyContinue).Count -eq 0) {
        # Folder is empty; try to delete it
        Try {
            Remove-OZOItem -LiteralPath $Parent -Confirm:$false
            # Success
        } Catch {
            # Failure; log a warning
            Write-OZOProvider -Message ("Unable to delete the empty folder " + $Parent + ". " + $_.Exception.Message) -Level "Warning"
        }
    }
    # Return
    return $Result
}

# Uninstall-OZOProvider function
Function Uninstall-OZOProvider {
    <#
        .SYNOPSIS
        Unregisters the provider and deletes its folder in Program Files. Returns Done, Failed or Skipped (-WhatIf, or declined at -Confirm).
        .DESCRIPTION
        Unregisters with the installed manifest, or with the payload manifest when it's missing. Then calls Remove-OZOProviderFolder to delete the provider's folder, and the One Zero One folder above it when that is empty. A folder that still can't be deleted after one retry is a warning, since the provider itself is gone. The log's events (its .evtx file) are left in place.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Determine if the operator declines this change
    If ($PSCmdlet.ShouldProcess($Configuration.ProviderName, "Remove the event log provider and its files") -eq $false) {
        # Operator declines (-WhatIf, or no at -Confirm); return Skipped
        return "Skipped"
    }
    Write-OZOProvider -Message "Removing provider." -Level "Information"
    # Try to make sure there is a manifest to unregister with
    Try {
        # Determine if the installed manifest is missing
        If ((Test-Path -LiteralPath $Configuration.ManifestPath -PathType Leaf) -eq $false) {
            # Installed manifest is missing; write the payload manifest (same GUID) where it belongs, since the folder is deleted afterwards anyway
            Write-OZOProvider -Message "Provider exists but manifest is missing; attempting to remove based on the payload manifest." -Level "Warning"
            New-OZOFolder -LiteralPath $Configuration.FolderPath -Confirm:$false
            Write-OZOProviderFile -LiteralPath $Configuration.ManifestPath -Bytes ([System.Convert]::FromBase64String($Configuration.ManifestBase64)) -Confirm:$false
        }
        # Success
    } Catch {
        # Failure; log an error
        Write-OZOProvider -Message ("Unable to write the payload manifest; the provider is still registered. " + $_.Exception.Message) -Level "Error"
        # Return
        return "Failed"
    }
    # Unregister the provider
    [Int32] $ExitCode = Invoke-OZOWevtutil -Path $Configuration.WevtutilPath -ArgumentList @("um", $Configuration.ManifestPath) -Target $Configuration.ProviderName -Confirm:$false
    # Determine if wevtutil failed
    If ($ExitCode -ne 0) {
        # wevtutil failed; log an error
        Write-OZOProvider -Message ("wevtutil um failed with exit code " + $ExitCode + "; the provider is still registered.") -Level "Error"
        # Return
        return "Failed"
    }
    # Delete the provider's folder; a failure is a warning, since the provider itself is gone
    $null = Remove-OZOProviderFolder -Configuration $Configuration -WarningPrefix "The provider was removed, but its folder" -Confirm:$false
    # Return
    return "Done"
}

# Get-OZOFileSha256 function
Function Get-OZOFileSha256 {
    <#
        .SYNOPSIS
        Returns a file's SHA256 hash as 64 uppercase hexadecimal digits, the same text as Get-FileHash. Throws when the file can't be read.
        .DESCRIPTION
        Hashes with .NET instead of Get-FileHash. In Windows PowerShell 5.1, Get-FileHash is a script function that obeys a global WhatIf preference and then returns nothing, and powershell.exe -File <script> -WhatIf sets one. The file is opened for reading only, and other processes may read it at the same time.
        .PARAMETER LiteralPath
        Specifies the full path of the file.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][ValidateScript({ [System.IO.Path]::IsPathRooted($_) })][String] $LiteralPath
    )
    # Nothing is open yet
    $Stream = $null
    $Sha256 = $null
    # Try to hash the file
    Try {
        $Stream = [System.IO.File]::Open($LiteralPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        $Sha256 = [System.Security.Cryptography.SHA256]::Create()
        # Return the hash as hexadecimal digits without dashes
        return ([System.BitConverter]::ToString($Sha256.ComputeHash($Stream)) -replace "-", "")
    } Finally {
        # Determine if the hash algorithm was created
        If ($null -ne $Sha256) {
            # Algorithm was created; dispose it
            $Sha256.Dispose()
        }
        # Determine if the file was opened
        If ($null -ne $Stream) {
            # File was opened; close it
            $Stream.Dispose()
        }
    }
}

# Test-OZOModuleFile function
Function Test-OZOModuleFile {
    <#
        .SYNOPSIS
        Checks every file in one or more saved or installed module folders before the modules are used.
        .DESCRIPTION
        From the team's verified-upgrade procedure. Walks each folder recursively, hidden files included. A code file (.ps1, .psm1, .psd1, .ps1xml, .cdxml, .cat, .dll, .exe) passes only when its Authenticode signature is Valid, carries a timestamp and was made by a certificate whose thumbprint is in AllowedThumbprint, or when its name and SHA256 hash match a PinnedFile entry. When RequiredFileHash is given, a code file must also have exactly its pinned hash, and every pinned file must be present: the signature and the hash, not either. LICENSE and PSGetModuleInfo.xml pass without a check only when they sit beside the module's manifest. Anything else, and any link or junction, fails. Returns one object per file, and one per missing pinned file; nothing is thrown for a failed file.
        .PARAMETER Path
        Specifies the folders to check.
        .PARAMETER AllowedThumbprint
        Specifies the SHA1 thumbprints of the signing certificates to accept.
        .PARAMETER PinnedFile
        Specifies known unsigned files to accept, as hashtables with Name and Sha256 keys.
        .PARAMETER RequiredFileHash
        Specifies the exact SHA256 hash that each code file must have as well as its signature, as a hashtable from the file's path within the folder (OZOLogger.psm1) to the hash. A code file not in it fails, and so does a file in it that is missing.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    Param (
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $Path,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String[]] $AllowedThumbprint,
        [Parameter(Mandatory = $false)][Hashtable[]] $PinnedFile = @(),
        [Parameter(Mandatory = $false)][Hashtable] $RequiredFileHash = @{}
    )
    # Set the extensions of code files, which must be signed, and the names of data files, which needn't be
    $CodeExtensions = @('.ps1', '.psm1', '.psd1', '.ps1xml', '.cdxml', '.cat', '.dll', '.exe')
    $DataFileNames  = @('LICENSE', 'PSGetModuleInfo.xml')
    # Iterate over the folders
    ForEach ($Folder in $Path) {
        # Get the folder's full path, to name each file by its path within it, and an empty list of the code files found
        $Root      = (Get-Item -LiteralPath $Folder -Force -ErrorAction Stop).FullName.TrimEnd('\')
        $CodeFound = @{}
        # Get everything in the folder, hidden items included
        $Items = @(Get-ChildItem -LiteralPath $Folder -Recurse -Force -ErrorAction Stop)
        # Determine if the folder holds no files at all
        If (@($Items | Where-Object { -not $_.PSIsContainer }).Count -eq 0) {
            # Folder holds no files; output a failure
            [PSCustomObject]@{ Result = 'Fail'; Path = $Folder; Detail = 'No files found' }
        }
        # Iterate over the items
        ForEach ($Item in $Items) {
            # Set the result to fail until a check passes
            $Result = 'Fail'
            # Determine if the item is a link or junction
            If ($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                # Item is a link or junction; it fails
                $Detail = 'Link or junction'
            # ElseIf determine if the item is a folder
            } ElseIf ($Item.PSIsContainer) {
                # Item is a folder; skip it, since its files are checked one by one
                Continue
            # ElseIf determine if the item is a code file
            } ElseIf ($CodeExtensions -contains $Item.Extension.ToLowerInvariant()) {
                # Item is a code file; get its signature, its hash and any pinned entry that matches it
                $Signature = Get-AuthenticodeSignature -LiteralPath $Item.FullName
                $Hash      = Get-OZOFileSha256 -LiteralPath $Item.FullName
                $Pinned    = @($PinnedFile | Where-Object { $_.Name -eq $Item.Name -and $_.Sha256 -eq $Hash })
                $Signer    = $Signature.SignerCertificate
                # Determine if the file is validly signed, timestamped and by an allowed certificate
                If ($Signature.Status -eq 'Valid' -and $Signature.SignatureType -eq 'Authenticode' -and $null -ne $Signer -and $AllowedThumbprint -contains $Signer.Thumbprint -and $null -ne $Signature.TimeStamperCertificate) {
                    # File is validly signed by an allowed certificate; it passes
                    $Result = 'Pass'
                    $Detail = 'Signed by ' + $Signer.Thumbprint
                # ElseIf determine if the file is pinned
                } ElseIf ($Pinned.Count -gt 0) {
                    # File is pinned; it passes
                    $Result = 'Pass'
                    $Detail = 'Unsigned; SHA256 matches the pinned hash'
                } Else {
                    # File is neither validly signed nor pinned; it fails, so describe its signature
                    $Thumbprint = 'none'
                    # Determine if there is a signer to name
                    If ($null -ne $Signer) {
                        # Signer exists; name it by its thumbprint
                        $Thumbprint = $Signer.Thumbprint
                    }
                    $Detail = 'Status ' + $Signature.Status + '; signer ' + $Thumbprint + '; timestamped ' + ($null -ne $Signature.TimeStamperCertificate)
                }
                # Get the file's path within the folder, and record that it was found
                $RelativePath = $Item.FullName.Substring($Root.Length + 1)
                $CodeFound[$RelativePath] = $true
                # Determine if the file passed and its hash must also be exactly the pinned one
                If ($Result -eq 'Pass' -and $RequiredFileHash.Count -gt 0) {
                    # Hash must match too; determine if the file has no pinned hash
                    If ($RequiredFileHash.ContainsKey($RelativePath) -eq $false) {
                        # File has no pinned hash; it fails
                        $Result = 'Fail'
                        $Detail = $Detail + '; code file with no pinned hash'
                    # ElseIf determine if the file's hash differs from the pinned one
                    } ElseIf ($RequiredFileHash[$RelativePath] -ne $Hash) {
                        # Hash differs; it fails, whatever its signature
                        $Result = 'Fail'
                        $Detail = $Detail + '; SHA256 ' + $Hash + ' differs from the pinned hash'
                    } Else {
                        # Hash matches; it passes
                        $Detail = $Detail + '; SHA256 matches the pinned hash'
                    }
                }
            # ElseIf determine if the item is a data file
            } ElseIf ($DataFileNames -contains $Item.Name) {
                # Item is a data file; it passes only beside the module's manifest: <Name>\<Version>\<file> or <Name>\<file>
                $Directory = $Item.Directory
                $ManifestNames = @(($Directory.Name + '.psd1'))
                # Determine if the folder has a parent, whose name is the module's when this is a version folder
                If ($null -ne $Directory.Parent) {
                    # Parent exists; add the manifest name it would give
                    $ManifestNames += ($Directory.Parent.Name + '.psd1')
                }
                # Determine if a manifest sits beside the data file
                If (@($ManifestNames | Where-Object { Test-Path -LiteralPath (Join-Path -Path $Directory.FullName -ChildPath $_) -PathType Leaf }).Count -gt 0) {
                    # A manifest sits beside it; it passes
                    $Result = 'Pass'
                    $Detail = 'Data file beside the manifest, not code'
                } Else {
                    # No manifest sits beside it; it fails
                    $Detail = 'Data file name outside the module root'
                }
            } Else {
                # Item is an unexpected file type; it fails
                $Detail = 'Unexpected file type'
            }
            # Output the item's result
            [PSCustomObject]@{ Result = $Result; Path = $Item.FullName; Detail = $Detail }
        }
        # Iterate over the pinned files that weren't found, in a fixed order
        ForEach ($Missing in @($RequiredFileHash.Keys | Where-Object { $CodeFound.ContainsKey($_) -eq $false } | Sort-Object)) {
            # Output a failure for the missing file
            [PSCustomObject]@{ Result = 'Fail'; Path = (Join-Path -Path $Root -ChildPath $Missing); Detail = 'Pinned file missing' }
        }
    }
}

# Clear-OZOModuleLeftover function
Function Clear-OZOModuleLeftover {
    <#
        .SYNOPSIS
        Deletes the hidden .save and .verify folders that an earlier, killed run of Install-OZOLoggerModule left in the module's folder.
        .DESCRIPTION
        Only folders named exactly .<version>.save-<id> or .<version>.verify-<id>, where <id> is 32 lowercase hexadecimal digits, are deleted; links and junctions are left alone. A folder that can't be listed or deleted is reported in the verbose stream and left for a later run.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    [String] $ModuleFolder = Join-Path -Path $Configuration.ModuleRoot -ChildPath $Configuration.ModuleName
    # Determine if the module's folder exists
    If ((Test-Path -LiteralPath $ModuleFolder -PathType Container) -eq $true) {
        # Folder exists; try to list the leftovers: .1.2.1.save-<id>, .1.2.1.verify-<id> and so on
        Try {
            [Object[]] $Leftovers = @(Get-ChildItem -LiteralPath $ModuleFolder -Directory -Force -ErrorAction Stop | Where-Object { $_.Name -cmatch '^\.\d+(\.\d+){1,3}\.(save|verify)-[0-9a-f]{32}$' -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })
            # Success
        } Catch {
            # Failure; report it in the verbose stream and leave the leftovers for a later run
            Write-Verbose -Message ("Unable to list the leftover folders in " + $ModuleFolder + "; a later run will try again. " + $_.Exception.Message)
            # Return
            return
        }
        # Iterate over the leftovers
        ForEach ($Leftover in $Leftovers) {
            # Determine if the operator wants this change
            If ($PSCmdlet.ShouldProcess($Leftover.FullName, "Delete leftover folder")) {
                # Operator wants the change; try to delete the leftover
                Try {
                    Remove-OZOItem -LiteralPath $Leftover.FullName -Confirm:$false
                    # Success
                } Catch {
                    # Failure; report it in the verbose stream and leave it for a later run
                    Write-Verbose -Message ("Unable to delete the leftover folder " + $Leftover.FullName + "; a later run will try again. " + $_.Exception.Message)
                }
            }
        }
    }
}

# Install-OZONuGetProvider function
Function Install-OZONuGetProvider {
    <#
        .SYNOPSIS
        Installs the NuGet package provider for all users when no version of at least MinimumVersion is installed. Throws when the install fails.
        .DESCRIPTION
        PowerShellGet needs the NuGet provider to download from the PowerShell Gallery. When it's missing, Save-Module asks to install it even with -Force, and under -NonInteractive that question fails, so the provider is installed here first. Does nothing when a recent enough version is installed. PackageManagement downloads the provider over HTTPS and checks neither a signature nor a hash, so HTTPS is its only protection (D15).
        .PARAMETER MinimumVersion
        Specifies the lowest NuGet provider version that PowerShellGet accepts.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    Param (
        [Parameter(Mandatory = $true)][Version] $MinimumVersion
    )
    # Determine if a NuGet provider of at least the minimum version is installed; -ListAvailable lists the installed providers without downloading anything
    If (@(Get-PackageProvider -Name "NuGet" -ListAvailable -ErrorAction SilentlyContinue | Where-Object { [Version]([String]$_.Version) -ge $MinimumVersion }).Count -gt 0) {
        # Provider is installed; return
        return
    }
    # Determine if the operator wants this change
    If ($PSCmdlet.ShouldProcess(("NuGet package provider " + $MinimumVersion + " or later"), "Install for all users")) {
        # Operator wants the change; install the provider without prompting, and log it
        $null = Install-PackageProvider -Name "NuGet" -MinimumVersion $MinimumVersion -Force -Scope "AllUsers" -Confirm:$false -ErrorAction Stop
        Write-OZOProvider -Message "Installed the NuGet package provider for all users; PowerShellGet needs it to download from the PowerShell Gallery." -Level "Information"
    }
}

# Install-OZOLoggerModule function
Function Install-OZOLoggerModule {
    <#
        .SYNOPSIS
        Makes sure the pinned OZOLogger version is installed for all users, checking its signatures and file hashes. Returns Current, Installed, Skipped, Unavailable, NuGetUnavailable, VerificationFailed or Failed.
        .DESCRIPTION
        First deletes the hidden folders an earlier, killed run left. Leaves OZOLogger alone when a newer version is installed for all users (without checking it), or when the pinned version is and its files pass the check. Otherwise installs the NuGet package provider for all users if it's missing, then saves the pinned version from PSGallery into a hidden folder, checks every file's signature against the publisher's certificate thumbprint, each code file's SHA256 against its pinned hash, and the manifest's version, moves it to a hidden staging folder, checks it again, and only then gives it its version folder name. Never calls Install-Module or Update-Module, so no unchecked OZOLogger files are installed; the NuGet provider itself is protected only by HTTPS. Unavailable means the Gallery couldn't be reached; NuGetUnavailable means the NuGet provider couldn't be installed; VerificationFailed means a check failed, which may mean tampering.
        .PARAMETER Configuration
        Specifies the configuration from Get-OZOProviderConfiguration.
    #>
    # Parameters
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "Medium")]
    [OutputType([String])]
    Param (
        [Parameter(Mandatory = $true)][PSCustomObject] $Configuration
    )
    # Set the module's name, version and label, its all-users folder and its version folder
    [String]  $Name         = $Configuration.ModuleName
    [Version] $Version      = $Configuration.ModuleVersion
    [String]  $Label        = $Name + " " + $Version
    [String]  $ModuleFolder = Join-Path -Path $Configuration.ModuleRoot -ChildPath $Name
    [String]  $Target       = Join-Path -Path $ModuleFolder -ChildPath $Version.ToString()
    # Delete the hidden folders that an earlier, killed run left; this honours -WhatIf and never stops the install
    Clear-OZOModuleLeftover -Configuration $Configuration
    # Get the versions installed for all users (not only the ones imported in this session)
    [Object[]] $Installed = @(Get-Module -Name $Name -ListAvailable -ErrorAction SilentlyContinue | Where-Object { $_.ModuleBase.StartsWith($ModuleFolder + "\", [System.StringComparison]::OrdinalIgnoreCase) })
    # Determine if a newer version is installed for all users
    If (@($Installed | Where-Object { $_.Version -gt $Version }).Count -gt 0) {
        # Newer version is installed; log it and leave it alone
        Write-OZOProvider -Message ("A version of " + $Name + " newer than " + $Version + " is installed for all users; leaving it as it is.") -Level "Information"
        # Return
        return "Current"
    }
    # Determine if the pinned version is installed for all users
    If ((Test-Path -LiteralPath $Target -PathType Container) -eq $true) {
        # Pinned version is installed; keep it only if its files pass the check
        [Object[]] $Failed = @(Test-OZOModuleFile -Path $Target -AllowedThumbprint $Configuration.ModuleThumbprint -RequiredFileHash $Configuration.ModuleFileHash | Where-Object { $_.Result -ne "Pass" })
        # Determine if any file failed
        If ($Failed.Count -gt 0) {
            # A file failed; log an error
            Write-OZOProvider -Message ($Label + " in " + $Target + " failed the signature check; don't use it until it's checked. " + (($Failed | ForEach-Object { $_.Path + ": " + $_.Detail }) -join "; ")) -Level "Error"
            # Return
            return "VerificationFailed"
        }
        # Every file passed; log it
        Write-OZOProvider -Message ($Label + " is installed and its signatures are valid.") -Level "Information"
        # Return
        return "Current"
    }
    # Determine if the operator declines this change
    If ($PSCmdlet.ShouldProcess($Label, "Install for all users from PSGallery after checking its signatures") -eq $false) {
        # Operator declines (-WhatIf, or no at -Confirm); return Skipped
        return "Skipped"
    }
    # Set the hidden folders beside the version folders, which PowerShell doesn't load modules from
    [String] $Suffix  = [Guid]::NewGuid().ToString("N")
    [String] $Save    = Join-Path -Path $ModuleFolder -ChildPath ("." + $Version + ".save-" + $Suffix)
    [String] $Staging = Join-Path -Path $ModuleFolder -ChildPath ("." + $Version + ".verify-" + $Suffix)
    # Try to save, check and install the pinned version
    Try {
        New-OZOFolder -LiteralPath $Save -Confirm:$false
        # Remember the security protocols, to restore them after the download
        $Protocols = [System.Net.ServicePointManager]::SecurityProtocol
        # Try to save the pinned version from PSGallery only
        Try {
            # Add TLS 1.2, which the Gallery needs and older Windows PowerShell 5.1 builds don't offer by default
            [System.Net.ServicePointManager]::SecurityProtocol = $Protocols -bor [System.Net.SecurityProtocolType]::Tls12
            # Try to make sure the NuGet provider is installed, which Save-Module needs; its own offer to install it prompts even with -Force
            Try {
                Install-OZONuGetProvider -MinimumVersion $Configuration.NuGetMinimumVersion -Confirm:$false
                # Success
            } Catch {
                # Failure; log a warning that names the provider and the command that installs it, and leave OZOLogger for a later run
                Write-OZOProvider -Message ("Unable to install the NuGet package provider, so " + $Label + " wasn't installed; PowerShellGet needs the provider to download it. In an elevated Windows PowerShell, run Install-PackageProvider -Name NuGet -MinimumVersion " + $Configuration.NuGetMinimumVersion + " -Force -Scope AllUsers; then run this script again. " + $_.Exception.Message) -Level "Warning"
                # Return
                return "NuGetUnavailable"
            }
            # Save the module; -Force accepts the untrusted-repository notice without prompting, so the script stays non-interactive; Save-Module has no publisher check for -Force to bypass, and every saved file is checked below
            Save-Module -Name $Name -RequiredVersion $Version -Repository "PSGallery" -Path $Save -Force -Confirm:$false -ErrorAction Stop
            # Success
        } Catch {
            # Failure; treat it as an unreachable Gallery and log a warning
            Write-OZOProvider -Message ("Unable to download " + $Label + " from the PowerShell Gallery; run this script again when the Gallery can be reached. " + $_.Exception.Message) -Level "Warning"
            # Return
            return "Unavailable"
        } Finally {
            # Restore the security protocols
            [System.Net.ServicePointManager]::SecurityProtocol = $Protocols
        }
        # Determine if anything other than exactly the pinned module and version was saved
        [String] $SavedModule  = Join-Path -Path $Save -ChildPath $Name
        [String] $SavedVersion = Join-Path -Path $SavedModule -ChildPath $Version.ToString()
        If (@(Get-ChildItem -LiteralPath $Save -Force -ErrorAction Stop).Count -ne 1 -or (Test-Path -LiteralPath $SavedVersion -PathType Container) -eq $false -or @(Get-ChildItem -LiteralPath $SavedModule -Force -ErrorAction Stop).Count -ne 1) {
            # Something else was saved; log an error
            Write-OZOProvider -Message ("The download of " + $Label + " didn't contain exactly " + $Name + "\" + $Version + "; nothing was installed.") -Level "Error"
            # Return
            return "VerificationFailed"
        }
        # Check every saved file
        [Object[]] $Failed = @(Test-OZOModuleFile -Path $SavedVersion -AllowedThumbprint $Configuration.ModuleThumbprint -RequiredFileHash $Configuration.ModuleFileHash | Where-Object { $_.Result -ne "Pass" })
        # Determine if any file failed
        If ($Failed.Count -gt 0) {
            # A file failed; log an error
            Write-OZOProvider -Message ("The download of " + $Label + " failed the signature check; nothing was installed. " + (($Failed | ForEach-Object { $_.Path + ": " + $_.Detail }) -join "; ")) -Level "Error"
            # Return
            return "VerificationFailed"
        }
        # Determine if the signed manifest declares a version other than the pinned one
        [String] $ManifestVersion = (Import-PowerShellDataFile -LiteralPath (Join-Path -Path $SavedVersion -ChildPath ($Name + ".psd1")) -ErrorAction Stop).ModuleVersion
        If ($ManifestVersion -ne $Version.ToString()) {
            # Manifest declares another version; log an error
            Write-OZOProvider -Message ("The download of " + $Label + " declares version " + $ManifestVersion + "; nothing was installed.") -Level "Error"
            # Return
            return "VerificationFailed"
        }
        # Move it to the staging folder and check it again there
        Move-OZOItem -LiteralPath $SavedVersion -Destination $Staging -Confirm:$false
        $Failed = @(Test-OZOModuleFile -Path $Staging -AllowedThumbprint $Configuration.ModuleThumbprint -RequiredFileHash $Configuration.ModuleFileHash | Where-Object { $_.Result -ne "Pass" })
        # Determine if any file failed
        If ($Failed.Count -gt 0) {
            # A file failed; log an error
            Write-OZOProvider -Message ("The staged copy of " + $Label + " failed the signature check; nothing was installed. " + (($Failed | ForEach-Object { $_.Path + ": " + $_.Detail }) -join "; ")) -Level "Error"
            # Return
            return "VerificationFailed"
        }
        # Give it its version folder name, and log the install
        Move-OZOItem -LiteralPath $Staging -Destination $Target -Confirm:$false
        Write-OZOProvider -Message ("Installed " + $Label + " for all users after checking its signatures.") -Level "Information"
        # Success; return Installed
        return "Installed"
    } Catch {
        # Failure; log an error
        Write-OZOProvider -Message ("Unable to install " + $Label + ": " + $_.Exception.Message) -Level "Error"
        # Return
        return "Failed"
    } Finally {
        # Iterate over the hidden folders to delete them; whatever is in them was not installed
        ForEach ($Leftover in @($Save, $Staging)) {
            # Try to delete the folder
            Try {
                Remove-OZOItem -LiteralPath $Leftover -Confirm:$false
                # Success
            } Catch {
                # Failure; log a warning
                Write-OZOProvider -Message ("Unable to delete the temporary folder " + $Leftover + ". " + $_.Exception.Message) -Level "Warning"
            }
        }
    }
}

# Invoke-OZOProviderSetup function
Function Invoke-OZOProviderSetup {
    <#
        .SYNOPSIS
        Installs, updates, skips or removes the provider, then makes sure OZOLogger is installed. Returns the exit code: 0 success, 1 failure.
        .PARAMETER Remove
        Specifies whether the operator asked for removal.
        .PARAMETER Dllx86Base64
        Specifies the x86 message DLL, base64-encoded.
        .PARAMETER Dllx64Base64
        Specifies the x64 message DLL, base64-encoded.
        .PARAMETER ManifestBase64
        Specifies the provider's instrumentation manifest: the exact bytes of ozo-messages.man, base64-encoded.
    #>
    # Parameters
    [CmdletBinding()]
    [OutputType([Int32])]
    Param (
        [Parameter(Mandatory = $true)][Boolean] $Remove,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Dllx86Base64,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $Dllx64Base64,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String] $ManifestBase64
    )
    # Try to build the configuration
    Try {
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $Dllx86Base64 -Dllx64Base64 $Dllx64Base64 -ManifestBase64 $ManifestBase64
        # Success
    } Catch {
        # Failure; the processor architecture couldn't be read, so log an error
        Write-OZOProvider -Message ("Unable to read the processor architecture: " + $_.Exception.Message) -Level "Error"
        # Return
        return 1
    }
    # Determine if the processor is not supported
    If ($null -eq $Configuration.DllBase64) {
        # Processor is not supported; log an error
        Write-OZOProvider -Message ("Processor architecture " + $Configuration.ProcessorArchitecture + " (" + $Configuration.ProcessorArchitectureName + ") is not supported; this script supports x86 and x64.") -Level "Error"
        # Return
        return 1
    }
    # Processor is supported; log it
    Write-OZOProvider -Message "Environment validated." -Level "Information"
    # Inspect the machine and decide what to do
    [Boolean] $ProviderExists = Test-OZOProviderRegistered -ProviderName $Configuration.ProviderName
    [Boolean] $DllCurrent      = Test-OZOFileCurrent -LiteralPath $Configuration.DllPath -Base64 $Configuration.DllBase64 -Kind "DLL"
    [Boolean] $ManifestCurrent = Test-OZOFileCurrent -LiteralPath $Configuration.ManifestPath -Base64 $Configuration.ManifestBase64 -Kind "Manifest"
    [String]  $Action = Get-OZOProviderAction -ProviderExists $ProviderExists -FilesChanged ($DllCurrent -eq $false -or $ManifestCurrent -eq $false) -Remove $Remove
    # Switch on the action to carry it out
    Switch ($Action) {
        "NothingToRemove" {
            # Action is NothingToRemove; determine if the provider's folder is still there, left by an earlier -Remove that couldn't delete it
            If ((Test-Path -LiteralPath $Configuration.FolderPath -PathType Container) -eq $true) {
                # Folder is still there; delete it, honouring -WhatIf and -Confirm, and log it when it's gone (a failure is a warning)
                If ((Remove-OZOProviderFolder -Configuration $Configuration -WarningPrefix "The provider isn't registered, but its folder") -eq "Done") {
                    # Folder is gone; log it
                    Write-OZOProvider -Message ("Removed the leftover provider folder " + $Configuration.FolderPath + ".") -Level "Information"
                }
            } Else {
                # Folder isn't there either; log that there is nothing to remove
                Write-OZOProvider -Message "Provider is not installed; nothing to remove." -Level "Information"
            }
            # Return
            return 0
        }
        "Remove" {
            # Action is Remove; remove the provider
            [String] $Result = Uninstall-OZOProvider -Configuration $Configuration
            # Determine if the removal failed
            If ($Result -eq "Failed") {
                # Removal failed; return 1
                return 1
            }
            # Determine if the removal happened (not -WhatIf)
            If ($Result -eq "Done") {
                # Removal happened; log it
                Write-OZOProvider -Message "Provider removed." -Level "Information"
            }
            # Return
            return 0
        }
        "Skip" {
            # Action is Skip; log it
            Write-OZOProvider -Message "Provider exists and the configuration has not changed; skipping." -Level "Information"
            # Delete the .new and .old files an earlier update couldn't delete; a file still in use is left quietly for a later run
            Clear-OZOProviderLeftover -Configuration $Configuration
            # Determine if making sure the channel is enabled and at least 20 MB fails; earlier versions left it at 1 MB
            If ((Set-OZOProviderChannel -Configuration $Configuration -WarnIfDisabled) -eq $false) {
                # Setting up the channel failed; return 1
                return 1
            }
        }
        Default {
            # Action is Install or Update; install or update the provider
            [String] $Result = Install-OZOProvider -Configuration $Configuration -ProviderExists $ProviderExists
            # Determine if the install or update failed
            If ($Result -eq "Failed") {
                # Install or update failed; return 1
                return 1
            }
            # Determine if the install or update happened (not -WhatIf)
            If ($Result -eq "Done") {
                # Install or update happened; determine if it was an update
                If ($Action -eq "Update") {
                    # It was an update; thank the operator for updating
                    Write-OZOProvider -Message "Thank you for updating the One Zero One Windows event log provider." -Level "Information"
                } Else {
                    # It was an install; thank the operator for installing
                    Write-OZOProvider -Message "Thank you for installing the One Zero One Windows event log provider." -Level "Information"
                }
            }
        }
    }
    # Make sure OZOLogger is installed, now that the provider step succeeded
    [String] $ModuleResult = Install-OZOLoggerModule -Configuration $Configuration
    # Determine if a check failed (possible tampering), the install failed on this machine, or the NuGet provider couldn't be installed (D14)
    If ($ModuleResult -eq "VerificationFailed" -or $ModuleResult -eq "Failed" -or $ModuleResult -eq "NuGetUnavailable") {
        # Check or install failed, or OZOLogger couldn't be downloaded without the NuGet provider; return 1, so deployment tools notice (the event log provider is already set up)
        return 1
    }
    # Return 0; the provider is fine, and an unreachable Gallery was logged as a warning
    return 0
}

# MAIN
# Variables; the embedded payload: the x86 and x64 message DLLs and the exact bytes of ozo-messages.man, base64-encoded
[String] $dllx86Base64 = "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"
[String] $dllx64Base64 = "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"
[String] $manifestBase64 = "PD94bWwgdmVyc2lvbj0iMS4wIj8+DQo8aW5zdHJ1bWVudGF0aW9uTWFuaWZlc3QgeHNpOnNjaGVtYUxvY2F0aW9uPSJodHRwOi8vc2NoZW1hcy5taWNyb3NvZnQuY29tL3dpbi8yMDA0LzA4L2V2ZW50cyBldmVudG1hbi54c2QiIHhtbG5zPSJodHRwOi8vc2NoZW1hcy5taWNyb3NvZnQuY29tL3dpbi8yMDA0LzA4L2V2ZW50cyIgeG1sbnM6d2luPSJodHRwOi8vbWFuaWZlc3RzLm1pY3Jvc29mdC5jb20vd2luLzIwMDQvMDgvd2luZG93cy9ldmVudHMiIHhtbG5zOnhzaT0iaHR0cDovL3d3dy53My5vcmcvMjAwMS9YTUxTY2hlbWEtaW5zdGFuY2UiIHhtbG5zOnhzPSJodHRwOi8vd3d3LnczLm9yZy8yMDAxL1hNTFNjaGVtYSIgeG1sbnM6dHJhY2U9Imh0dHA6Ly9zY2hlbWFzLm1pY3Jvc29mdC5jb20vd2luLzIwMDQvMDgvZXZlbnRzL3RyYWNlIj4NCgk8aW5zdHJ1bWVudGF0aW9uPg0KCQk8ZXZlbnRzPg0KCQkJPHByb3ZpZGVyIG5hbWU9Ik9uZSBaZXJvIE9uZSIgZ3VpZD0iezFBODc4NDlBLTI5REYtNDY0RS04QUU5LTcxRDk4MUEwNjY3Q30iIHN5bWJvbD0iT25lX1plcm9fT25lIiByZXNvdXJjZUZpbGVOYW1lPSIlUFJPR1JBTUZJTEVTJVxPbmUgWmVybyBPbmVcT1pPLVdpbmRvd3MtRXZlbnQtTG9nLVByb3ZpZGVyXG96by1tZXNzYWdlcy5kbGwiIG1lc3NhZ2VGaWxlTmFtZT0iJVBST0dSQU1GSUxFUyVcT25lIFplcm8gT25lXE9aTy1XaW5kb3dzLUV2ZW50LUxvZy1Qcm92aWRlclxvem8tbWVzc2FnZXMuZGxsIj4NCgkJCQk8ZXZlbnRzPg0KCQkJCQk8ZXZlbnQgc3ltYm9sPSJJbmZvcm1hdGlvbiIgdmFsdWU9IjEwMDAiIHZlcnNpb249IjEiIGNoYW5uZWw9Ik9uZSBaZXJvIE9uZS9PcGVyYXRpb25hbCIgbGV2ZWw9IndpbjpJbmZvcm1hdGlvbmFsIiB0ZW1wbGF0ZT0iT1pPRXZlbnRUZW1wbGF0ZSIgbWVzc2FnZT0iJChzdHJpbmcuT25lWmVyb09uZS5ldmVudC4xMDAwLm1lc3NhZ2UpIj48L2V2ZW50Pg0KCQkJCQk8ZXZlbnQgc3ltYm9sPSJXYXJuaW5nIiB2YWx1ZT0iMTAwMSIgdmVyc2lvbj0iMSIgY2hhbm5lbD0iT25lIFplcm8gT25lL09wZXJhdGlvbmFsIiBsZXZlbD0id2luOldhcm5pbmciIHRlbXBsYXRlPSJPWk9FdmVudFRlbXBsYXRlIiBtZXNzYWdlPSIkKHN0cmluZy5PbmVaZXJvT25lLmV2ZW50LjEwMDEubWVzc2FnZSkiPjwvZXZlbnQ+DQoJCQkJCTxldmVudCBzeW1ib2w9IkVycm9yIiB2YWx1ZT0iMTAwMiIgdmVyc2lvbj0iMSIgY2hhbm5lbD0iT25lIFplcm8gT25lL09wZXJhdGlvbmFsIiBsZXZlbD0id2luOkVycm9yIiB0ZW1wbGF0ZT0iT1pPRXZlbnRUZW1wbGF0ZSIgbWVzc2FnZT0iJChzdHJpbmcuT25lWmVyb09uZS5ldmVudC4xMDAyLm1lc3NhZ2UpIj48L2V2ZW50Pg0KCQkJCTwvZXZlbnRzPg0KCQkJCTxsZXZlbHM+PC9sZXZlbHM+DQoJCQkJPGNoYW5uZWxzPg0KCQkJCQk8Y2hhbm5lbCBuYW1lPSJPbmUgWmVybyBPbmUvT3BlcmF0aW9uYWwiIGNoaWQ9Ik9uZSBaZXJvIE9uZS9PcGVyYXRpb25hbCIgc3ltYm9sPSJPbmVfWmVyb19PbmVfT3BlcmF0aW9uYWwiIHR5cGU9Ik9wZXJhdGlvbmFsIiBlbmFibGVkPSJmYWxzZSI+PC9jaGFubmVsPg0KCQkJCTwvY2hhbm5lbHM+DQoJCQkJPHRlbXBsYXRlcz4NCgkJCQkJPHRlbXBsYXRlIHRpZD0iT1pPRXZlbnRUZW1wbGF0ZSI+DQoJCQkJCQk8ZGF0YSBuYW1lPSJTb3VyY2UiIGluVHlwZT0id2luOlVuaWNvZGVTdHJpbmciIG91dFR5cGU9InhzOnN0cmluZyI+PC9kYXRhPg0KCQkJCQkJPGRhdGEgbmFtZT0iTWVzc2FnZSIgaW5UeXBlPSJ3aW46VW5pY29kZVN0cmluZyIgb3V0VHlwZT0ieHM6c3RyaW5nIj48L2RhdGE+DQoJCQkJCTwvdGVtcGxhdGU+DQoJCQkJPC90ZW1wbGF0ZXM+DQoJCQk8L3Byb3ZpZGVyPg0KCQk8L2V2ZW50cz4NCgk8L2luc3RydW1lbnRhdGlvbj4NCgk8bG9jYWxpemF0aW9uPg0KCQk8cmVzb3VyY2VzIGN1bHR1cmU9ImVuLVVTIj4NCgkJCTxzdHJpbmdUYWJsZT4NCgkJCQk8c3RyaW5nIGlkPSJsZXZlbC5XYXJuaW5nIiB2YWx1ZT0iV2FybmluZyI+PC9zdHJpbmc+DQoJCQkJPHN0cmluZyBpZD0ibGV2ZWwuSW5mb3JtYXRpb25hbCIgdmFsdWU9IkluZm9ybWF0aW9uIj48L3N0cmluZz4NCgkJCQk8c3RyaW5nIGlkPSJsZXZlbC5FcnJvciIgdmFsdWU9IkVycm9yIj48L3N0cmluZz4NCgkJCQk8c3RyaW5nIGlkPSJPbmVaZXJvT25lLmV2ZW50LjEwMDIubWVzc2FnZSIgdmFsdWU9IiUxJXIlMiI+PC9zdHJpbmc+DQoJCQkJPHN0cmluZyBpZD0iT25lWmVyb09uZS5ldmVudC4xMDAxLm1lc3NhZ2UiIHZhbHVlPSIlMSVyJTIiPjwvc3RyaW5nPg0KCQkJCTxzdHJpbmcgaWQ9Ik9uZVplcm9PbmUuZXZlbnQuMTAwMC5tZXNzYWdlIiB2YWx1ZT0iJTElciUyIj48L3N0cmluZz4NCgkJCTwvc3RyaW5nVGFibGU+DQoJCTwvcmVzb3VyY2VzPg0KCTwvbG9jYWxpemF0aW9uPg0KPC9pbnN0cnVtZW50YXRpb25NYW5pZmVzdD4="
# Control variable; the exit code is 0 for success and 1 for failure, or the 64-bit run's exit code after a relaunch
[Int32] $ExitCode = 1
# Try to run the setup
Try {
    # Determine if this is 32-bit PowerShell on 64-bit Windows
    If ((Test-OZOWow64Process) -eq $true) {
        # Process is 32-bit; the paths would point at the 32-bit folders, so run again in 64-bit Windows PowerShell and pass on its exit code
        $ExitCode = Invoke-OZO64BitRelaunch -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters
    } Else {
        # Process is native; run the setup
        $ExitCode = Invoke-OZOProviderSetup -Remove $Remove.IsPresent -Dllx86Base64 $dllx86Base64 -Dllx64Base64 $dllx64Base64 -ManifestBase64 $manifestBase64
    }
    # Success
} Catch {
    # Failure; log the unexpected error and set the exit code to 1
    Write-OZOProvider -Message ("Unexpected error: " + $_.Exception.Message) -Level "Error"
    $ExitCode = 1
}
# Exit with the exit code
exit $ExitCode
