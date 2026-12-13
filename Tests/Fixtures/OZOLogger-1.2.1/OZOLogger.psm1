# Copyright (C) 2024-2026 Andy Lievertz
# This module is free software, released under the GNU General Public License,
# version 2 only (GPL-2.0-only). It comes with no warranty, to the extent permitted
# by law; see sections 11 and 12 of the licence:
# https://www.gnu.org/licenses/old-licenses/gpl-2.0.html
# SPDX-License-Identifier: GPL-2.0-only

# Use strict mode for the whole module
Set-StrictMode -Version Latest

# Set the provider check result to $null; Test-OZOLoggerProvider sets it on its first call, once per module import
$script:OZOLoggerProviderAvailable = $null

# CLASSES
# OZOLogger class
Class OZOLogger {
    # PROPERTIES: Booleans
    [Boolean] $writeOutput = $true
    # PROPERTIES: PSCustomObject Lists
    [System.Collections.Generic.List[PSCustomObject]] $Events = @()
    # PROPERTIES: Strings
    Hidden [String] $scriptName = $null
    # METHODS: Constructor method
    OZOLogger($ScriptName) {
        # Set properties
        $this.scriptName = $ScriptName
    }
    # METHODS: Write method
    [Void] Write([String]$Message,[String]$Level) {
        # Set the defaults; an unknown level is written as Information
        [Int32] $Id = 1000
        [String] $LevelName = "Information"
        # Switch on Level to set the event ID and the level name used in Events and for console output
        Switch($Level.ToLower()) {
            # Level is success; use event 1000 and break
            "success"     { $Id = 1000; $LevelName = "Success";     break }
            # Level is information; use event 1000 and break
            "information" { $Id = 1000; $LevelName = "Information"; break }
            # Level is warning; use event 1001 and break
            "warning"     { $Id = 1001; $LevelName = "Warning";     break }
            # Level is error; use event 1002 and break
            "error"       { $Id = 1002; $LevelName = "Error";       break }
        }
        # Set the event message, truncated to fit the event size limit; the Events list and the console keep the full message
        [String] $EventMessage = (ConvertTo-OZOLoggerEventMessage -Message $Message)
        # Control variable
        [Boolean] $Written = $false
        # Determine if the One Zero One provider is installed; it is checked once per module import
        If ((Test-OZOLoggerProvider) -eq $true) {
            # Provider is installed; try to write the event to it
            Try {
                New-WinEvent -ProviderName "One Zero One" -Id $Id -Payload $this.scriptName,$EventMessage -ErrorAction Stop
                # Success; record that the event was written
                $Written = $true
            } Catch {
                # Failure; report it in the verbose stream and fall back to the PowerShell provider
                Write-Verbose -Message ("OZOLogger could not write to the One Zero One provider: " + $_.Exception.Message)
            }
        }
        # Determine if the event has not been written yet
        If ($Written -eq $false) {
            # Event has not been written; try event 4100 on the Microsoft-Windows-PowerShell provider, with the 1.1.0 "Script output." marker that administrators' filters rely on
            Try {
                New-WinEvent -ProviderName "Microsoft-Windows-PowerShell" -Id 4100 -Payload $this.scriptName,"Script output.",$EventMessage -ErrorAction Stop
                # Success
            } Catch {
                # Failure; neither provider could be written, so report it in the verbose stream only, because a logger shouldn't stop its caller
                Write-Verbose -Message ("OZOLogger could not write to the event log: " + $_.Exception.Message)
            }
        }
        # Add this event to the Events list before any console output, so a console error that stops the caller can't lose it
        $this.Events.Add(([PSCustomObject]@{
            "Level"   = $LevelName
            "Message" = $Message
        }))
        # Determine if writeOutput is true and the session is user-interactive
        If ($this.writeOutput -eq $true -And (Test-OZOLoggerUserInteractive) -eq $true) {
            # Console output is on in an interactive session; switch on LevelName to write to the console stream for the level
            Switch($LevelName) {
                # LevelName is Success; write the message to the host in green
                "Success"     { Write-Host -ForegroundColor "Green" $Message }
                # LevelName is Information; write the message to the host
                "Information" { Write-Host $Message }
                # LevelName is Warning; write a warning
                "Warning"     { Write-Warning -Message $Message }
                # LevelName is Error; write an error, which follows only the global ErrorActionPreference because this is a class method
                "Error"       { Write-Error -Message $Message }
            }
        }
    }
    # METHODS: SetConsoleOutput method
    [Void] SetConsoleOutput([String]$Setting) {
        # Set the valid settings
        [Array] $Settings = @("on","off")
        # Determine if Setting is not a valid setting; an invalid Setting becomes "on"
        If ($Settings -NotContains $Setting.ToLower()) { $Setting = "on" }
        # Switch on Setting to set writeOutput
        Switch($Setting.ToLower()) {
            # Setting is on; turn console output on
            "on"  { $this.writeOutput = $true  }
            # Setting is off; turn console output off
            "off" { $this.writeOutput = $false }
        }
    }
}

# FUNCTIONS
# Test-OZOLoggerProvider function
Function Test-OZOLoggerProvider {
    # Private, not exported; return whether the One Zero One provider is installed, checking once per module import and giving the install hint once, in the verbose stream only
    # Parameters
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param()
    # Determine if the provider has not been checked yet in this import
    If ($null -eq $script:OZOLoggerProviderAvailable) {
        # Provider has not been checked; try to find it
        Try {
            $script:OZOLoggerProviderAvailable = ($null -ne (Get-WinEvent -ListProvider "One Zero One" -ErrorAction SilentlyContinue))
            # Success
        } Catch {
            # Failure; Get-WinEvent failed or doesn't exist on this platform, so treat the provider as missing
            $script:OZOLoggerProviderAvailable = $false
        }
        # Determine if the provider is missing
        If ($script:OZOLoggerProviderAvailable -eq $false) {
            # Provider is missing; give the install hint once per import
            Write-Verbose -Message 'Please install the "One Zero One" Windows Event Log provider to support the optimal use of the OZOLogger module; until then, events are written to Microsoft-Windows-PowerShell/Operational as event 4100. See https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md for more information. A provider installed during this session is used after the module is imported again.'
        }
    }
    # Return
    return $script:OZOLoggerProviderAvailable
}

# ConvertTo-OZOLoggerEventMessage function
Function ConvertTo-OZOLoggerEventMessage {
    # Private, not exported; return the message, truncated to 30,000 characters ending in " [truncated]" if it is longer, because an event over the 64 KB ETW limit is lost
    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param(
        [Parameter(Mandatory=$true)][AllowEmptyString()][String] $Message
    )
    # Set the limit and the suffix
    [Int32] $Limit = 30000
    [String] $Suffix = " [truncated]"
    # Determine if the message is longer than the limit
    If ($Message.Length -gt $Limit) {
        # Message is longer than the limit; return it truncated, with the suffix, at exactly the limit
        return ($Message.Substring(0, ($Limit - $Suffix.Length)) + $Suffix)
    }
    # Return the message unchanged; it is within the limit
    return $Message
}

# Test-OZOLoggerUserInteractive function
Function Test-OZOLoggerUserInteractive {
    # Private, not exported; a function rather than an inline check so that the unit tests can mock it
    # Parameters
    [CmdletBinding()]
    [OutputType([Boolean])]
    Param()
    # Return whether the session is user-interactive
    return [Environment]::UserInteractive
}

# New-OZOLogger function
Function New-OZOLogger {
    <#
        .SYNOPSIS
        Creates an OZOLogger object for writing events to the Windows Event Log.
        .DESCRIPTION
        The New-OZOLogger function returns an OZOLogger object. Its Write method writes a message to the Windows Event Log at the level you choose, adds it to the object's Events list and, in a user-interactive session, writes it to the console. Each event names the calling script as its source, or "Command-line input:" when the function is called from the command line.

        When the One Zero One provider is installed, events go to the One Zero One/Operational log as event 1000 (Success and Information), 1001 (Warning) or 1002 (Error). Otherwise they go to the Microsoft-Windows-PowerShell/Operational log as event 4100, always at level Information.
        .EXAMPLE
        $ozoLogger = New-OZOLogger
        $ozoLogger.Write("The backup finished.","Information")

        This example creates an OZOLogger object and writes an Information event. In a user-interactive session, the message is also written to the console.
        .EXAMPLE
        $ozoLogger = New-OZOLogger
        $ozoLogger.SetConsoleOutput("off")
        $ozoLogger.Write("The backup failed.","Error")
        $ozoLogger.Events

        This example turns console output off, writes an Error event, and then lists the events the object has written, with their levels and messages.
        .INPUTS
        None
        .OUTPUTS
        OZOLogger. This function returns an OZOLogger object.
        .LINK
        https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module/blob/main/Documentation/New-OZOLogger.md
        .NOTES
        The Write method writes Error messages to the console with Write-Error. Because Write is a class method, that error follows only the global $ErrorActionPreference: -ErrorAction on the calling function and a local $ErrorActionPreference don't act on it, and a global $ErrorActionPreference of Stop makes it stop the caller. Redirection such as 2>$null hides it.

        The install hint (when the One Zero One provider is missing) and any failure to write an event are reported only in the verbose stream, and a caller's own -Verbose doesn't reach the Write method. To see them, set $global:VerbosePreference = "Continue", or use Write-OZOProvider -Verbose.
    #>

    # Parameters
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an object in memory only; it changes no system state.')]
    [CmdletBinding()]
    [OutputType('OZOLogger')]
    Param()
    # Determine if this function was called from the command line rather than from a script
    If ([String]::IsNullOrEmpty($MyInvocation.ScriptName)) {
        # Called from the command line; return an OZOLogger object with "Command-line input:" as the source
        return [OZOLogger]::new("Command-line input:")
    } Else {
        # Called from a script; return an OZOLogger object with the script name as the source
        return [OZOLogger]::new(((Split-Path -Path $MyInvocation.ScriptName -Leaf) + ":"))
    }
}

# Write-OZOProvider function
Function Write-OZOProvider {
    <#
        .SYNOPSIS
        Writes a message to the Windows Event Log.
        .DESCRIPTION
        The Write-OZOProvider function writes one message to the Windows Event Log at the level you choose. Each event names the calling script as its source, or "Command-line input:" when the function is called from the command line. It's a one-line alternative to New-OZOLogger for scripts that don't need an Events list. By default, it writes nothing to the console.

        When the One Zero One provider is installed, the event goes to the One Zero One/Operational log as event 1000 (Success and Information), 1001 (Warning) or 1002 (Error). Otherwise it goes to the Microsoft-Windows-PowerShell/Operational log as event 4100, always at level Information.
        .PARAMETER Message
        Specifies the message to write. A message over 30,000 characters is truncated in the event and ends in " [truncated]".
        .PARAMETER Level
        Specifies the level of the event: Success, Information, Warning or Error. Any other value is written as Information. The default is Information.
        .PARAMETER WriteToConsole
        Writes the message to the console as well as to the event log, when the session is user-interactive.
        .EXAMPLE
        Write-OZOProvider -Message "The backup finished." -Level "Success"

        This command writes a Success event, which is event 1000 when the One Zero One provider is installed.
        .EXAMPLE
        Write-OZOProvider "The disk is nearly full." "Warning"

        This command passes the message and the level by position: Message is first and Level is second.
        .EXAMPLE
        Write-OZOProvider -Message "The backup failed." -Level "Error" -WriteToConsole

        This command writes an Error event and, in a user-interactive session, also writes the message as a PowerShell error.
        .EXAMPLE
        Write-OZOProvider -Message "Testing the event log." -Verbose

        This command writes an Information event and shows the install hint, or any failure to write the event, in the verbose stream.
        .INPUTS
        None
        .OUTPUTS
        None. This function returns no output.
        .LINK
        https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module/blob/main/Documentation/Write-OZOProvider.md
        .NOTES
        Message is the first positional parameter and Level is the second; these positions are part of the module's public interface and won't change.

        With WriteToConsole, Error messages are written with Write-Error; -ErrorAction on this function acts on that error, as does the global $ErrorActionPreference.

        The install hint (when the One Zero One provider is missing) and any failure to write an event are reported only in the verbose stream; use -Verbose to see them. A failure to write an event never stops the caller.
    #>

    # Parameters
    [CmdletBinding()]
    Param(
        [Parameter(Mandatory=$true,Position=0,HelpMessage="Specifies the message to write. A message over 30,000 characters is truncated in the event and ends in "" [truncated]"".")][String] $Message,
        [Parameter(Mandatory=$false,Position=1,HelpMessage="Specifies the level of the event: Success, Information, Warning or Error. Any other value is written as Information. The default is Information.")][String] $Level = "Information",
        [Parameter(Mandatory=$false,HelpMessage="Writes the message to the console as well as to the event log, when the session is user-interactive.")][Switch] $WriteToConsole
    )
    # Determine if this function was called from the command line rather than from a script; take the caller's name here, because New-OZOLogger would name this module file
    If ([String]::IsNullOrEmpty($MyInvocation.ScriptName)) {
        # Called from the command line; create an OZOLogger object with "Command-line input:" as the source
        [OZOLogger] $ozoLogger = [OZOLogger]::new("Command-line input:")
    } Else {
        # Called from a script; create an OZOLogger object with the calling script's name as the source
        [OZOLogger] $ozoLogger = [OZOLogger]::new(((Split-Path -Path $MyInvocation.ScriptName -Leaf) + ":"))
    }
    # Determine if WriteToConsole was not specified
    If ($WriteToConsole.IsPresent -eq $false) {
        # WriteToConsole was not specified; turn console output off
        $ozoLogger.SetConsoleOutput("off")
    }
    # Write the event, and the console output if it is on
    $ozoLogger.Write($Message,$Level)
}

# Export the public functions
Export-ModuleMember -Function `
    New-OZOLogger,
    Write-OZOProvider

# SIG # Begin signature block
# MIIqPAYJKoZIhvcNAQcCoIIqLTCCKikCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCAu7xSPDI7zlSA7
# kyjo4yTOfQN/xP9A46lC7NqLltnr0aCCDJIwggYaMIIEAqADAgECAhBiHW0MUgGe
# O5B5FSCJIRwKMA0GCSqGSIb3DQEBDAUAMFYxCzAJBgNVBAYTAkdCMRgwFgYDVQQK
# Ew9TZWN0aWdvIExpbWl0ZWQxLTArBgNVBAMTJFNlY3RpZ28gUHVibGljIENvZGUg
# U2lnbmluZyBSb290IFI0NjAeFw0yMTAzMjIwMDAwMDBaFw0zNjAzMjEyMzU5NTla
# MFQxCzAJBgNVBAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxKzApBgNV
# BAMTIlNlY3RpZ28gUHVibGljIENvZGUgU2lnbmluZyBDQSBSMzYwggGiMA0GCSqG
# SIb3DQEBAQUAA4IBjwAwggGKAoIBgQCbK51T+jU/jmAGQ2rAz/V/9shTUxjIztNs
# fvxYB5UXeWUzCxEeAEZGbEN4QMgCsJLZUKhWThj/yPqy0iSZhXkZ6Pg2A2NVDgFi
# gOMYzB2OKhdqfWGVoYW3haT29PSTahYkwmMv0b/83nbeECbiMXhSOtbam+/36F09
# fy1tsB8je/RV0mIk8XL/tfCK6cPuYHE215wzrK0h1SWHTxPbPuYkRdkP05ZwmRmT
# nAO5/arnY83jeNzhP06ShdnRqtZlV59+8yv+KIhE5ILMqgOZYAENHNX9SJDm+qxp
# 4VqpB3MV/h53yl41aHU5pledi9lCBbH9JeIkNFICiVHNkRmq4TpxtwfvjsUedyz8
# rNyfQJy/aOs5b4s+ac7IH60B+Ja7TVM+EKv1WuTGwcLmoU3FpOFMbmPj8pz44MPZ
# 1f9+YEQIQty/NQd/2yGgW+ufflcZ/ZE9o1M7a5Jnqf2i2/uMSWymR8r2oQBMdlyh
# 2n5HirY4jKnFH/9gRvd+QOfdRrJZb1sCAwEAAaOCAWQwggFgMB8GA1UdIwQYMBaA
# FDLrkpr/NZZILyhAQnAgNpFcF4XmMB0GA1UdDgQWBBQPKssghyi47G9IritUpimq
# F6TNDDAOBgNVHQ8BAf8EBAMCAYYwEgYDVR0TAQH/BAgwBgEB/wIBADATBgNVHSUE
# DDAKBggrBgEFBQcDAzAbBgNVHSAEFDASMAYGBFUdIAAwCAYGZ4EMAQQBMEsGA1Ud
# HwREMEIwQKA+oDyGOmh0dHA6Ly9jcmwuc2VjdGlnby5jb20vU2VjdGlnb1B1Ymxp
# Y0NvZGVTaWduaW5nUm9vdFI0Ni5jcmwwewYIKwYBBQUHAQEEbzBtMEYGCCsGAQUF
# BzAChjpodHRwOi8vY3J0LnNlY3RpZ28uY29tL1NlY3RpZ29QdWJsaWNDb2RlU2ln
# bmluZ1Jvb3RSNDYucDdjMCMGCCsGAQUFBzABhhdodHRwOi8vb2NzcC5zZWN0aWdv
# LmNvbTANBgkqhkiG9w0BAQwFAAOCAgEABv+C4XdjNm57oRUgmxP/BP6YdURhw1aV
# cdGRP4Wh60BAscjW4HL9hcpkOTz5jUug2oeunbYAowbFC2AKK+cMcXIBD0ZdOaWT
# syNyBBsMLHqafvIhrCymlaS98+QpoBCyKppP0OcxYEdU0hpsaqBBIZOtBajjcw5+
# w/KeFvPYfLF/ldYpmlG+vd0xqlqd099iChnyIMvY5HexjO2AmtsbpVn0OhNcWbWD
# RF/3sBp6fWXhz7DcML4iTAWS+MVXeNLj1lJziVKEoroGs9Mlizg0bUMbOalOhOfC
# ipnx8CaLZeVme5yELg09Jlo8BMe80jO37PU8ejfkP9/uPak7VLwELKxAMcJszkye
# iaerlphwoKx1uHRzNyE6bxuSKcutisqmKL5OTunAvtONEoteSiabkPVSZ2z76mKn
# zAfZxCl/3dq3dUNw4rg3sTCggkHSRqTqlLMS7gjrhTqBmzu1L90Y1KWN/Y5JKdGv
# spbOrTfOXyXvmPL6E52z1NZJ6ctuMFBQZH3pwWvqURR8AgQdULUvrxjUYbHHj95E
# jza63zdrEcxWLDX6xWls/GDnVNueKjWUH3fTv1Y8Wdho698YADR7TNx8X8z2Bev6
# SivBBOHY+uqiirZtg0y9ShQoPzmCcn63Syatatvx157YK9hlcPmVoa1oDE5/L9Uo
# 2bC5a4CH2RwwggZwMIIE2KADAgECAhAbV4ef7ZvUwZ6AKRT0hWSAMA0GCSqGSIb3
# DQEBDAUAMFQxCzAJBgNVBAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQx
# KzApBgNVBAMTIlNlY3RpZ28gUHVibGljIENvZGUgU2lnbmluZyBDQSBSMzYwHhcN
# MjYwOTE0MDAwMDAwWhcNMjcwOTE0MjM1OTU5WjBiMQswCQYDVQQGEwJVUzERMA8G
# A1UECAwIQ29sb3JhZG8xHzAdBgNVBAoMFkxpZXZlcnR6IEFuZHJldyBIdWJlcnQx
# HzAdBgNVBAMMFkxpZXZlcnR6IEFuZHJldyBIdWJlcnQwggIiMA0GCSqGSIb3DQEB
# AQUAA4ICDwAwggIKAoICAQCZl/Kqmb1yMMbn0868VlBqxo7LGu/SDy7bO3wzD6jM
# oxzh2UT4iFxNnIEpHJq9SzxkhNgy60Lhzr0kGxBXypLJVGKP3JpS9inmF3zne/DW
# JcOFkQPkwYAsqEoJ6xt/klQlJqnwaN7AJUwUIgZ/72j37//UcWxltCMxnwT2wVUQ
# 357c3GOafCKfBMUN9dEgUhwxt4x5GZ6Re/WSGKlh+eFtP1wNBsBXoT6Hme5Eu2L5
# vTYl0fmKVAsTGJ9k7eHvLE7IUWXOD6NI548uxFQ2FeISOdCRt0WmYmpWgi6Sj1Ao
# h1zLhsMaLgUPP+BXcOy0cO3zDJ+SZky+S4AB37Y0UBqy9hNvX0WbfQh3BF+2uWYG
# xHYc3FtefKKAbhQGNo9EO4pB0SBh/19a/EbbUpv67CRlO8PmGf8hEk6ic8O628Oj
# kFi5ByIB7y/XKPKCZmeS/TWDrkyMpu8h9NGqHyWONE5oxpqCYMm3a0L92kfdzY5e
# 6vSLDuZZjlANRUm3VLnbxZcD8znUvaDbR+ALdJeSZryev8NVMnfOzwZM6vKzfTPb
# YpFRBo0owFluKK85CKeZ8z+NyKQfvWh5gYXZw0JFZwdE4SE46fnNLJ3z9loFQly+
# 7Dn2zUd/+CxwlRgkuEO1ng6EJ1OAAeA7PixyZob0gjg7ob7YzSK2v4AV/QdQoXa0
# 4QIDAQABo4IBrjCCAaowHwYDVR0jBBgwFoAUDyrLIIcouOxvSK4rVKYpqhekzQww
# HQYDVR0OBBYEFMiE5GpeP6V7hsDSdHBbSjojZscBMA4GA1UdDwEB/wQEAwIHgDAM
# BgNVHRMBAf8EAjAAMBMGA1UdJQQMMAoGCCsGAQUFBwMDMEoGA1UdIARDMEEwNQYM
# KwYBBAGyMQECAQMCMCUwIwYIKwYBBQUHAgEWF2h0dHBzOi8vc2VjdGlnby5jb20v
# Q1BTMAgGBmeBDAEEATBJBgNVHR8EQjBAMD6gPKA6hjhodHRwOi8vY3JsLnNlY3Rp
# Z28uY29tL1NlY3RpZ29QdWJsaWNDb2RlU2lnbmluZ0NBUjM2LmNybDB5BggrBgEF
# BQcBAQRtMGswRAYIKwYBBQUHMAKGOGh0dHA6Ly9jcnQuc2VjdGlnby5jb20vU2Vj
# dGlnb1B1YmxpY0NvZGVTaWduaW5nQ0FSMzYuY3J0MCMGCCsGAQUFBzABhhdodHRw
# Oi8vb2NzcC5zZWN0aWdvLmNvbTAjBgNVHREEHDAagRhhbGlldmVydHpAb25lemVy
# b29uZS5kZXYwDQYJKoZIhvcNAQEMBQADggGBACvVVz+HNOH8p+CBcwmrYBVxmlWN
# kTz84gmJZ/57FF5XK4kHeo6+QFalQkBSkiDheZa13+FdwUYf1zcJu5hfymkZ9zmB
# hLlIkdluT1llv9GKr/tQaJFd2NXoLiJ7ysqRDbu47U1RR7XGU42HZHLUHa00Ha8K
# DHKYeRcCBMhltjpBK4Hw5daTzT+5fLhMHaOy3ZuWn4Fgx8zEcH1/cdEqnWNnNxxC
# WbKcp4sRI0v9uStoUYGpvX8LkYtMUUuWPr7tZAAZiPws6ctOrdROmdEwfyahIMt2
# drMfTXZVPpL/5okl37qOYhzV+u6vEvbc3xeAicAgsgOYkvvx5L2iUyFfGdLbJN4i
# oPTCKcvN7oXFPwHfyGqwBxARyJy3so2OAFvY4AGY/9DwQVE8KZuplrkktC7YMzjB
# 9SjEtvqnyW+h0fHd3H85B8GJiL8slRmIb5f+jJDvmu5RgoaoaMAYeX/V4HXYgpSD
# 92Hq5AwUjjUvj1WPk+AagPBupA+J4OM2S6eO0DGCHQAwghz8AgEBMGgwVDELMAkG
# A1UEBhMCR0IxGDAWBgNVBAoTD1NlY3RpZ28gTGltaXRlZDErMCkGA1UEAxMiU2Vj
# dGlnbyBQdWJsaWMgQ29kZSBTaWduaW5nIENBIFIzNgIQG1eHn+2b1MGegCkU9IVk
# gDANBglghkgBZQMEAgEFAKB8MBAGCisGAQQBgjcCAQwxAjAAMBkGCSqGSIb3DQEJ
# AzEMBgorBgEEAYI3AgEEMBwGCisGAQQBgjcCAQsxDjAMBgorBgEEAYI3AgEVMC8G
# CSqGSIb3DQEJBDEiBCAKvVMlURpDyuAtMAwiA6hh3cAzFeUYw1Ll2PiHPp7NzjAN
# BgkqhkiG9w0BAQEFAASCAgA9mPyfQyXcQSdRv8Xi2dU8m+YTIyq0L/yrpVABm3Vf
# lsrIQKYXJa7XL3EH2lzUzY/r0YYkdeN2Zb8gSjSyBMe7cdqvVzOPSLQ+7BKvpViy
# VdFE9Bwc1EfGKVStOGORtylq+MZCybXgOv0ytKEZqdAvgVmYUaCkXS/r5+vXkSsN
# inGda13ET5ASmqrmWhKPxbrNAuwmzt/BMA5WsiLdDocH/247eOuuy7n257xm+06W
# 7Xp4vXowIOiC+vZu3eHzcbvrdnk/4cpZnn6upSE9A1bZydcOie+po5GdXzVYMmJU
# CaV3HmVXVXOLj8oeLRudFTu+nugtXaiw2odMJPiGGQIfJybsxRIAGKLNfI87YX5L
# AM9vFFnhsjGSjI388ZK15Rk9D8uDwvHG1OQjzI+BmY8BBq1R/wiT1HXuD5SpowSY
# hfrjICmCDwvO8f26l0PnTOuCuS2m5n5ONgaJQvJ+e5bda060z+PixqSvR8pH/mg3
# ptLIpSqXI8/HrlixOVC9FkyjrgxnnGwwMd3xVnIXsoWOHhdFr1RagIU2P3YuOhW0
# cBr190k9b5qSIed1oTYsL1caVHd1KOaZeqlbrWXpAHbCwrP398YTGX7ad+oHdxDn
# SNbuZQPSnHKmVpV9J1mBVP+4TDLFjA3p7pokd31klF0u34UJpbIUJm4EvaBqtD7X
# nqGCGeswghnnBgorBgEEAYI3AwMBMYIZ1zCCGdMGCSqGSIb3DQEHAqCCGcQwghnA
# AgEDMQ8wDQYJYIZIAWUDBAICBQAwgfcGCyqGSIb3DQEJEAEEoIHnBIHkMIHhAgEB
# BgorBgEEAbIxAgEBMDEwDQYJYIZIAWUDBAIBBQAEIO4BpKrWbxTXApWpC9OWPGWy
# b8k9YKd4PGRUi5117W6+AhReEz5fvHNsz94K+4p3QDsvGeUGphgPMjAyNjEyMDkw
# NDIzNTVaoHakdDByMQswCQYDVQQGEwJHQjEXMBUGA1UECBMOR3JlYXRlciBMb25k
# b24xGDAWBgNVBAoTD1NlY3RpZ28gTGltaXRlZDEwMC4GA1UEAxMnU2VjdGlnbyBQ
# dWJsaWMgVGltZSBTdGFtcGluZyBTaWduZXIgUjM3oIIUFzCCBuIwggTKoAMCAQIC
# EQDnTvJVsFBP+tum3/f8i6MVMA0GCSqGSIb3DQEBDAUAMFUxCzAJBgNVBAYTAkdC
# MRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLDAqBgNVBAMTI1NlY3RpZ28gUHVi
# bGljIFRpbWUgU3RhbXBpbmcgQ0EgUjQxMB4XDTI2MDMyNTAwMDAwMFoXDTM3MDYy
# NDIzNTk1OVowcjELMAkGA1UEBhMCR0IxFzAVBgNVBAgTDkdyZWF0ZXIgTG9uZG9u
# MRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxMDAuBgNVBAMTJ1NlY3RpZ28gUHVi
# bGljIFRpbWUgU3RhbXBpbmcgU2lnbmVyIFIzNzCCAiIwDQYJKoZIhvcNAQEBBQAD
# ggIPADCCAgoCggIBALL/w21L3FDZRS0FEXfZuPtUrefibnRSqOT/NNyJLOJhXjQf
# UspqHT+gSSVgbjYThUI/cO+wFQHoOakKQNnSMKdkE8gR69ofXlkk5DAVY/Zlevli
# OUmlvrw2Vuz4SU28rHfb/Vgd17eqpRIvJuO6XE8vPpPzn4c4iorszUF6nwuynKEQ
# /+rqfDmQbFNKsa+5+Z4f4kXwKdUFxUwUDjQWUhiHRwMlUWGF9N91aAvL+9a4sxCg
# qR/ez8W8HJ/XqvSu1vIeb+J6bDFKKgkv3PJkMMpQ0BsdeXR2FejZXFRXY1w9dZe6
# gqyMv7px+TpWbYMefECUV0WxoEMgXUk6RKcLo94uUHOdmfZu4Xe8ghglyro3/N4V
# EKTj8dcPPvOBGxFEx1QH6uHKTkWhloGPDScurcZnd8KUtTHl6zmlQDHM04MwGfsm
# QViKnYEAYE8RHl5XRE6GTq0ZMb59SIyJX6+CODVic/kW+dhbIS1Z5AP8HaGne/PR
# G+12QzSneKDJp3Ot+k4GrmmlWT9iy6FNCQ/32K+d4cAZ+Ll7uWbEn6Z6gE+tEu7M
# yZvzWvPNsRKMkcyyflFW1zpRyzutwypALXc9Qg7sFsYERNXa58KZXqU9Onc/tck6
# +adQJFM9tW8xOnE//P5I4eDj84IGGKqzgUD37ihC+WST3DfY0YBKWL0ZaubnAgMB
# AAGjggGOMIIBijAfBgNVHSMEGDAWgBQ6dKUMZ8ZCUML9tfzHuyk0gvR6uTAdBgNV
# HQ4EFgQUYRDpehKvUcSF1PLPpHQPUM0gr/gwDgYDVR0PAQH/BAQDAgbAMAwGA1Ud
# EwEB/wQCMAAwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgwSgYDVR0gBEMwQTAIBgZn
# gQwBBAIwNQYMKwYBBAGyMQECAQMIMCUwIwYIKwYBBQUHAgEWF2h0dHBzOi8vc2Vj
# dGlnby5jb20vQ1BTMEoGA1UdHwRDMEEwP6A9oDuGOWh0dHA6Ly9jcmwuc2VjdGln
# by5jb20vU2VjdGlnb1B1YmxpY1RpbWVTdGFtcGluZ0NBUjQxLmNybDB6BggrBgEF
# BQcBAQRuMGwwRQYIKwYBBQUHMAKGOWh0dHA6Ly9jcnQuc2VjdGlnby5jb20vU2Vj
# dGlnb1B1YmxpY1RpbWVTdGFtcGluZ0NBUjQxLmNydDAjBggrBgEFBQcwAYYXaHR0
# cDovL29jc3Auc2VjdGlnby5jb20wDQYJKoZIhvcNAQEMBQADggIBAAPqPY3RrM36
# GXqTpsoHn9TpW5I6z3dkFvc9zPL1W0Egq7j3jtnkbAvRoWeAjGX4ZK4sWsmA+u4E
# JG8okQmybuS/4tDUI5UIQb21n4hG2vihxShrneWB0VoQ2VLQ3jCCRmRtAQ+/7H7W
# VKNiH5Pgl4v2ZTOdPsStzpKnl1YuRrmww/+bcZmLqgk909ywIpZqAfubYfbEMYjI
# ckLk90f2mG+L8qaGSS2JJVM02pV5XltZ1fbOFETpRN/PQhwygIv33qUUjJ1fE4IT
# gw0McMzRqziWdOJP8ocxxw7qXxz1OdRWCalyL1qvUgAFnZTVdSRiMYZKf0wLcQcM
# /1Xf1W4FW9nff8ERX8RZJGt/TtPuMWmUpf6BCv9Q6o8YyUTtknvZRpSQ0nLttWXd
# twsrN2mMgfMuR//gxVrVXvDzCoK/lbiA6dEZOW53lQwBFtEzwE/FH8JdhegyYg4P
# ymZOTZrGBEvgsbxe25yEhJ0IdGa1pwCYsarldJhJVMdNcAOU7jyIMqHcczav3wtI
# Xp/SwbXZ3xX0mfsLfANSJ47G4qPgx1atb6GIlTaQXzu/p4fTQeAIUVzZXT4K984I
# yfuO7NLjWMtog1wGUpZD98pv+4Mt9Y5bvfPUjaUVjtePy1DVdi0rl5ESNYi0zyOm
# XVxtA5zzxu1H7RdLZOZugT/XjX69rY9bMIIGpzCCBI+gAwIBAgIRAJCsCHIg/cWn
# xGtcxw33PQYwDQYJKoZIhvcNAQEMBQAwVzELMAkGA1UEBhMCR0IxGDAWBgNVBAoT
# D1NlY3RpZ28gTGltaXRlZDEuMCwGA1UEAxMlU2VjdGlnbyBQdWJsaWMgVGltZSBT
# dGFtcGluZyBSb290IFI0NjAeFw0yNjAzMjUwMDAwMDBaFw00MTAzMjQyMzU5NTla
# MFUxCzAJBgNVBAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQxLDAqBgNV
# BAMTI1NlY3RpZ28gUHVibGljIFRpbWUgU3RhbXBpbmcgQ0EgUjQxMIICIjANBgkq
# hkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAruRKogGtghxi+WYtW5oDzPDVF8GGSfgb
# UKh6bONxi0wvrI1S8qbAYfvLr/ky5ILVRg//70pgNKq8xC3/WEQodjEwAP2hmkGS
# hoNAUQps4kd6Wwp74Fo7RlwQ1Mp949ytpWQDvCsYBbZccDmBAJC/ggqiuL/c805f
# GcMw6TzIgyBWuUx5PGp9YnheSNPXFzaz0MPtREdZYk4WhtM+hazqasMWVpj0WUAc
# NhN9vO/FAdWy9Gafdb7lmYLDKTTYjwqAY9P9RfixPPjUaJH6mnBSNBdrX7a0Qdlu
# x0ApS0fc48RW1m+W3tq3HiHzch1FHyhiLzCNjc6MUpcV5xalBvPOw/FtQo/AxaJO
# vPCSsVrx0f/WkMpEm3fvVbrY9+oo9rIKv9ducE6VGfwIAtKYedG0bO4Ba1MmlxPc
# ErDqjLwggvrBJu73fwXpkhtE0hzV0psgm2vhQs3pHll9N00SHBdy2qndEcNuDh+4
# 6XouM2hoXCO533YQQOHPEUnMTWOo3hyxx5kjDE5PVqp+x+HS4VAT+WBMG4GzeLr9
# YvZbU5x5YvLdcR1dErV/QRYK55rp019fZFF2NR+TkSW0WcmQ3b5taGcrXg49EpzK
# M6/mEpnSJXg1E13X6GO29rWs/LNvkGzsS8XGoRCGBls6ruofeebSsHADR3GeIE5g
# IU927bjokLECAwEAAaOCAW4wggFqMB8GA1UdIwQYMBaAFPZ3at0//QET/xahbIIC
# L9AKPRQlMB0GA1UdDgQWBBQ6dKUMZ8ZCUML9tfzHuyk0gvR6uTAOBgNVHQ8BAf8E
# BAMCAYYwEgYDVR0TAQH/BAgwBgEB/wIBADATBgNVHSUEDDAKBggrBgEFBQcDCDAj
# BgNVHSAEHDAaMAgGBmeBDAEEAjAOBgwrBgEEAbIxAQIBAwgwTAYDVR0fBEUwQzBB
# oD+gPYY7aHR0cDovL2NybC5zZWN0aWdvLmNvbS9TZWN0aWdvUHVibGljVGltZVN0
# YW1waW5nUm9vdFI0Ni5jcmwwfAYIKwYBBQUHAQEEcDBuMEcGCCsGAQUFBzAChjto
# dHRwOi8vY3J0LnNlY3RpZ28uY29tL1NlY3RpZ29QdWJsaWNUaW1lU3RhbXBpbmdS
# b290UjQ2LnA3YzAjBggrBgEFBQcwAYYXaHR0cDovL29jc3Auc2VjdGlnby5jb20w
# DQYJKoZIhvcNAQEMBQADggIBADLeUkdm8Z4DZvjfKHOhqu+hsdXNt+X5F+48PB6P
# TAJCRgA3qxxO3YbAV7baps4K/+2WWoWUspBkT4T2NXK49NvJAfCsztHSgtqkAQML
# X4KjCypJF/+m2Ktrk993g+gcgKdv1yg9C3JmYdJCnnL0ga+pZ/Wo1+rtXZ8dnwO8
# RCstTN6gYX0ElFi7Y7NpxbdBC1S6bc05V/SA9HC/ojj33W6GdwnpU/iVylSkdkoH
# tHeGIhQLT2ZH0qPM9Wdce8v2fZsDCJQQJ8rll7OGLDbsXa2CLf0MRN9TwzifQ3rE
# uAXOx/TkzkZRFfwL34hf1XqSmaYq2tTMy2LgsPrqC2Z/6ZKb3fgrzU0vphB4wSTW
# ulitY/KlxbvoyKvrBvUCCx4sgeqf8aR65CbvM5MN/d/lahfXipU2NlY0cXcnGS61
# XpmeGKd8It92/lufApZR9x6o5qMJWe0jq4JsfGMGDpIKx7FzkB8gaejuBUW/CJ9P
# hc40+xJRonvVewn4S9yJVRWeM47irGbR9YlN3xruM/yZzhk+rAm9AW06nv7ob6RQ
# kAXR+cTxiAPy620FF41NrViYB4UyKpzfx7x8jh4ubTOMz954YIdqyeiqqtsbBwXj
# WLP0dfMUPA3iIPnPdBKGnodGJTdSlPAMmKJdyvTPqmOXs/LMnf+2Za0Z6FXsIB9z
# 9aXLMIIGgjCCBGqgAwIBAgIQNsKwvXwbOuejs902y8l1aDANBgkqhkiG9w0BAQwF
# ADCBiDELMAkGA1UEBhMCVVMxEzARBgNVBAgTCk5ldyBKZXJzZXkxFDASBgNVBAcT
# C0plcnNleSBDaXR5MR4wHAYDVQQKExVUaGUgVVNFUlRSVVNUIE5ldHdvcmsxLjAs
# BgNVBAMTJVVTRVJUcnVzdCBSU0EgQ2VydGlmaWNhdGlvbiBBdXRob3JpdHkwHhcN
# MjEwMzIyMDAwMDAwWhcNMzgwMTE4MjM1OTU5WjBXMQswCQYDVQQGEwJHQjEYMBYG
# A1UEChMPU2VjdGlnbyBMaW1pdGVkMS4wLAYDVQQDEyVTZWN0aWdvIFB1YmxpYyBU
# aW1lIFN0YW1waW5nIFJvb3QgUjQ2MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIIC
# CgKCAgEAiJ3YuUVnnR3d6LkmgZpUVMB8SQWbzFoVD9mUEES0QUCBdxSZqdTkdizI
# CFNeINCSJS+lV1ipnW5ihkQyC0cRLWXUJzodqpnMRs46npiJPHrfLBOifjfhpdXJ
# 2aHHsPHggGsCi7uE0awqKggE/LkYw3sqaBia67h/3awoqNvGqiFRJ+OTWYmUCO2G
# AXsePHi+/JUNAax3kpqstbl3vcTdOGhtKShvZIvjwulRH87rbukNyHGWX5tNK/WA
# BKf+Gnoi4cmisS7oSimgHUI0Wn/4elNd40BFdSZ1EwpuddZ+Wr7+Dfo0lcHflm/F
# DDrOJ3rWqauUP8hsokDoI7D/yUVI9DAE/WK3Jl3C4LKwIpn1mNzMyptRwsXKrop0
# 6m7NUNHdlTDEMovXAIDGAvYynPt5lutv8lZeI5w3MOlCybAZDpK3Dy1MKo+6aEtE
# 9vtiTMzz/o2dYfdP0KWZwZIXbYsTIlg1YIetCpi5s14qiXOpRsKqFKqav9R1R5vj
# 3NgevsAsvxsAnI8Oa5s2oy25qhsoBIGo/zi6GpxFj+mOdh35Xn91y72J4RGOJEoq
# zEIbW3q0b2iPuWLA911cRxgY5SJYubvjay3nSMbBPPFsyl6mY4/WYucmyS9lo3l7
# jk27MAe145GWxK4O3m3gEFEIkv7kRmefDR7Oe2T1HxAnICQvr9sCAwEAAaOCARYw
# ggESMB8GA1UdIwQYMBaAFFN5v1qqK0rPVIDh2JvAnfKyA2bLMB0GA1UdDgQWBBT2
# d2rdP/0BE/8WoWyCAi/QCj0UJTAOBgNVHQ8BAf8EBAMCAYYwDwYDVR0TAQH/BAUw
# AwEB/zATBgNVHSUEDDAKBggrBgEFBQcDCDARBgNVHSAECjAIMAYGBFUdIAAwUAYD
# VR0fBEkwRzBFoEOgQYY/aHR0cDovL2NybC51c2VydHJ1c3QuY29tL1VTRVJUcnVz
# dFJTQUNlcnRpZmljYXRpb25BdXRob3JpdHkuY3JsMDUGCCsGAQUFBwEBBCkwJzAl
# BggrBgEFBQcwAYYZaHR0cDovL29jc3AudXNlcnRydXN0LmNvbTANBgkqhkiG9w0B
# AQwFAAOCAgEADr5lQe1oRLjlocXUEYfktzsljOt+2sgXke3Y8UPEooU5y39rAARa
# AdAxUeiX1ktLJ3+lgxtoLQhn5cFb3GF2SSZRX8ptQ6IvuD3wz/LNHKpQ5nX8hjsD
# LRhsyeIiJsms9yAWnvdYOdEMq1W61KE9JlBkB20XBee6JaXx4UBErc+YuoSb1SxV
# f7nkNtUjPfcxuFtrQdRMRi/fInV/AobE8Gw/8yBMQKKaHt5eia8ybT8Y/Ffa6HAJ
# yz9gvEOcF1VWXG8OMeM7Vy7Bs6mSIkYeYtddU1ux1dQLbEGur18ut97wgGwDiGin
# CwKPyFO7ApcmVJOtlw9FVJxw/mL1TbyBns4zOgkaXFnnfzg4qbSvnrwyj1NiurMp
# 4pmAWjR+Pb/SIduPnmFzbSN/G8reZCL4fvGlvPFk4Uab/JVCSmj59+/mB2Gn6G/U
# YOy8k60mKcmaAZsEVkhOFuoj4we8CYyaR9vd9PGZKSinaZIkvVjbH/3nlLb0a7SB
# IkiRzfPfS9T+JesylbHa1LtRV9U/7m0q7Ma2CQ/t392ioOssXW7oKLdOmMBl14su
# VFBmbzrt5V5cQPnwtd3UOTpS9oCG+ZZheiIvPgkDmA8FzPsnfXW5qHELB43ET7HH
# FHeRPRYrMBKjkb8/IN7Po0d0hQoF4TeMM+zYAJzoKQnVKOLg8pZVPT8xggSTMIIE
# jwIBATBqMFUxCzAJBgNVBAYTAkdCMRgwFgYDVQQKEw9TZWN0aWdvIExpbWl0ZWQx
# LDAqBgNVBAMTI1NlY3RpZ28gUHVibGljIFRpbWUgU3RhbXBpbmcgQ0EgUjQxAhEA
# 507yVbBQT/rbpt/3/IujFTANBglghkgBZQMEAgIFAKCCAfowGgYJKoZIhvcNAQkD
# MQ0GCyqGSIb3DQEJEAEEMBwGCSqGSIb3DQEJBTEPFw0yNjEyMDkwNDIzNTVaMD8G
# CSqGSIb3DQEJBDEyBDAmqQz0ni6wE++bfsbBV/38my46fyfy5FrEd70aapUVxY/r
# Cdt51ArrIyI9bmSvKXIwggF7BgsqhkiG9w0BCRACDDGCAWowggFmMIIBYjAWBBTp
# eBipKNoVCp/hv5zMequ5oA7urDCBiAQUZcMoaW99TlAs/QPHwgaXGMr7908wcDBb
# pFkwVzELMAkGA1UEBhMCR0IxGDAWBgNVBAoTD1NlY3RpZ28gTGltaXRlZDEuMCwG
# A1UEAxMlU2VjdGlnbyBQdWJsaWMgVGltZSBTdGFtcGluZyBSb290IFI0NgIRAJCs
# CHIg/cWnxGtcxw33PQYwgbwEFIU9Yy2TgoJhfNCQNcSR3pLBQtrHMIGjMIGOpIGL
# MIGIMQswCQYDVQQGEwJVUzETMBEGA1UECBMKTmV3IEplcnNleTEUMBIGA1UEBxML
# SmVyc2V5IENpdHkxHjAcBgNVBAoTFVRoZSBVU0VSVFJVU1QgTmV0d29yazEuMCwG
# A1UEAxMlVVNFUlRydXN0IFJTQSBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eQIQNsKw
# vXwbOuejs902y8l1aDANBgkqhkiG9w0BAQEFAASCAgBIpIof+3/V67O8FQlpGtCD
# NFQ/C3LW5S0bf6hbwZxr+oriNqssPLSHkrgD3UFRRWfOmj0VFUQJ21RjoNuOC1Pj
# QLmFRs29V8FSDxMAGQusFiNNXl+pQz1JLtcwq+nKibEnAMtgyjLOVHIIR6ZSrbB4
# mIXYJ8JLdqk2e1qjNBxCmN2MWohV4fw8IS9npW8UYQOPKSK0wtwqmdSGPfzljRP0
# OflVE1NuY6oy/IqYUrHu0W0hfRw9eDlIl4swYDeNtDWxX4VJhWlUqFxyMT+nGxa0
# lI97h3NTtRthDSSRmajmVUGdtL/e8XXcrNtQZsqmf2S4DGAAwNmZeSr3e1G0I11d
# gSPx7EK6Syk1kRVOsr5WqlpazYg61kyZr+xOyOyHUEx5rzfMhAqgaJ4fvZiRtPJR
# FL+PXndNksDpjXGgtfMmi+pBcXMvVIKL2EJpfZUZCRqQFhlFfv1tUzArA9BjxXZv
# 0Fk6byd5g/E1sh08IEc6hkrmeu7ybIf9W7cv9F4JUTz3EgXXx9tDBdS2UGmtmFNE
# gRaErdU5E/1jkRP2Fa0E/TZp8k/i3nUTULVTMKhAMkF92GsK/nVLAvHZb6bY0TJM
# oS10OWEJgf/neRZ0ryK0PAIOuPw/9e/DEkidekbt2Jksdb+MA1TZaMIhjU+O3VYL
# ePsycEUHaBp8QGRlOcHFmQ==
# SIG # End signature block
