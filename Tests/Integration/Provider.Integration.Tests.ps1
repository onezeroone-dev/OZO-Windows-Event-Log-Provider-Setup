# Integration tests: run the real script, elevated, on the lab client VM. They register and remove the real provider.
# Run only through Tests\Invoke-IntegrationTests.ps1, which refuses any machine but the one named on its command line.
# They also record the answers to two lab questions (D7) in a findings file: whether the Event Log service keeps the message DLL mapped,
# and what wevtutil um leaves in the registry.

BeforeAll {
    # Refuse to run unless the runner set this machine's name as the target
    If ([String]::IsNullOrEmpty($env:OZO_WEL_INTEGRATION) -or $env:OZO_WEL_INTEGRATION -ne $env:COMPUTERNAME) {
        throw "Run the integration tests only through Tests\Invoke-IntegrationTests.ps1 on the lab client VM."
    }
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    $script:Payload = Get-OZOPayload -Path $script:OZOScriptPath
    $script:PowerShell = Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "WindowsPowerShell\v1.0\powershell.exe"
    $script:PowerShell32 = Join-Path -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::SystemX86)) -ChildPath "WindowsPowerShell\v1.0\powershell.exe"
    $script:Folder = Join-Path -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)) -ChildPath "One Zero One\OZO-Windows-Event-Log-Provider"
    $script:Dll = Join-Path -Path $script:Folder -ChildPath "ozo-messages.dll"
    $script:Manifest = Join-Path -Path $script:Folder -ChildPath "ozo-messages.man"
    $script:Channel = "One Zero One/Operational"
    $script:Wevtutil = Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "wevtutil.exe"
    $script:PublisherKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Publishers\{1A87849A-29DF-464E-8AE9-71D981A0667C}"
    $script:ChannelKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WINEVT\Channels\One Zero One/Operational"
    $script:Findings = $env:OZO_WEL_FINDINGS
    # The channel keeps its events across -Remove and reinstall, so event searches take only events from this run (or from a later start); the tests run on the lab client, so this time and the events' times come from the same clock
    $script:RunStart = Get-Date

    Function Invoke-OZOReal {
        # Runs the real script with powershell.exe -File; sets $script:Code and $script:Out
        Param ([String[]] $Argument = @(), [String] $PowerShell = $script:PowerShell)
        $script:Out = (@(& $PowerShell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:OZOScriptPath @Argument 2>&1) | ForEach-Object { [String]$_ }) -join "`n"
        $script:Code = $LASTEXITCODE
    }
    Function Add-OZOFinding {
        # Records an observation for Linny and the human
        Param ([String] $Text)
        Add-Content -LiteralPath $script:Findings -Value ((Get-Date -Format "s") + " " + $Text)
    }
    Function Test-OZOWritable {
        # True when the file can be opened for writing; a DLL the Event Log service maps as an image resource can't be
        Param ([String] $Path)
        Try {
            $Stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::ReadWrite)
            $Stream.Dispose()
            return $true
        } Catch {
            return $false
        }
    }
}

Describe "The real script on the lab client VM" -Tag "Integration" {
    It "I1 starts from a machine without the provider (-Remove first, exit 0)" {
        Invoke-OZOReal -Argument @("-Remove")
        $script:Code | Should -Be 0
        { Get-WinEvent -ListProvider "One Zero One" -ErrorAction Stop } | Should -Throw
    }
    It "I2 installs: exit 0, provider registered, files are the payload, channel enabled at 20 MB or more" {
        Invoke-OZOReal
        $script:Code | Should -Be 0
        (Get-WinEvent -ListProvider "One Zero One" -ErrorAction Stop).Name | Should -Be "One Zero One"
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Dll)) | Should -BeExactly $script:Payload.dllx64Base64
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Manifest)) | Should -BeExactly $script:Payload.manifestBase64
        $Log = Get-WinEvent -ListLog $script:Channel
        $Log.IsEnabled | Should -BeTrue
        $Log.MaximumSizeInBytes | Should -BeGreaterOrEqual 20971520
        Add-OZOFinding ("After the install (one wevtutil sl call with /e:true and /ms:): enabled " + $Log.IsEnabled + ", maximum size " + $Log.MaximumSizeInBytes + ".")
    }
    It "I3 writes an event and reads it back with its message formatted from the DLL" {
        $Text = "Integration " + [Guid]::NewGuid().ToString("N")
        New-WinEvent -ProviderName "One Zero One" -Id 1000 -Payload @("integration", $Text)
        Start-Sleep -Seconds 2
        $Found = @(Get-WinEvent -LogName $script:Channel -MaxEvents 20 | Where-Object { $_.Message -match $Text })
        $Found.Count | Should -Be 1
        Add-OZOFinding ("After formatting an event, the installed DLL can be opened for writing: " + (Test-OZOWritable -Path $script:Dll) + " (False means the Event Log service maps it as an image or image resource; True can still hide a data-file mapping).")
        # Overwriting in place (a truncate) fails in every load mode while a section is mapped (Linny's table), so it is the reliable probe; it writes the same bytes back
        $Bytes = [System.IO.File]::ReadAllBytes($script:Dll)
        Try { [System.IO.File]::WriteAllBytes($script:Dll, $Bytes); Add-OZOFinding "After formatting an event, the installed DLL could be overwritten in place with its own bytes: nothing maps it." } Catch { Add-OZOFinding ("After formatting an event, overwriting the installed DLL in place failed, so a process maps it: " + $_.Exception.Message) }
    }
    It "I4 is idempotent: a second run exits 0 and doesn't rewrite the DLL" {
        $Before = (Get-Item -LiteralPath $script:Dll).LastWriteTimeUtc
        Invoke-OZOReal
        $script:Code | Should -Be 0
        (Get-Item -LiteralPath $script:Dll).LastWriteTimeUtc | Should -Be $Before
    }
    It "I5 changes nothing under -WhatIf" {
        & $script:Wevtutil sl $script:Channel /e:false
        Invoke-OZOReal -Argument @("-WhatIf")
        $script:Code | Should -Be 0
        (Get-WinEvent -ListLog $script:Channel).IsEnabled | Should -BeFalse
    }
    It "I6 enables a disabled channel again on the already-current path, with a warning" {
        $Start = Get-Date
        Invoke-OZOReal
        $script:Code | Should -Be 0
        (Get-WinEvent -ListLog $script:Channel).IsEnabled | Should -BeTrue
        # Only this run's warning counts, and finding it in the channel shows the channel was enabled when it was written (D13 Bug 1); no events at all is an error, which leaves the count at 0
        @(Get-WinEvent -FilterHashtable @{ LogName = $script:Channel; Id = 1001; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "was disabled, so this script enabled it again" }).Count | Should -BeGreaterThan 0
    }
    It "I7 updates a changed DLL while the service may map it, keeps a larger size, and records whether the old DLL was left behind" {
        & $script:Wevtutil sl $script:Channel /ms:52428800
        # Make the installed DLL differ; overwriting fails if it's mapped, so rename it aside first (as the script does)
        $Aside = $script:Dll + ".integration-" + [Guid]::NewGuid().ToString("N")
        [System.IO.File]::Move($script:Dll, $Aside)
        [System.IO.File]::WriteAllBytes($script:Dll, [System.Convert]::FromBase64String($script:Payload.dllx86Base64))
        Try { Remove-Item -LiteralPath $Aside -Force -ErrorAction Stop; Add-OZOFinding "The renamed installed DLL could be deleted at once: no image or image-resource mapping held it (a data-file mapping wouldn't block a delete)." } Catch { Add-OZOFinding ("The renamed installed DLL could not be deleted, so a process maps it as an image or image resource: " + $_.Exception.Message) }
        Invoke-OZOReal
        $script:Code | Should -Be 0
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Dll)) | Should -BeExactly $script:Payload.dllx64Base64
        (Get-WinEvent -ListLog $script:Channel).MaximumSizeInBytes | Should -Be 52428800
        $Left = @(Get-ChildItem -LiteralPath $script:Folder -Force | Where-Object { $_.Name -like "ozo-messages.*.old-*" })
        Add-OZOFinding ("After the update, .old files left behind (the service mapped the old DLL): " + $Left.Count)
    }
    It "I7b updates while the service maps the installed DLL: renames it aside, re-registers, and deletes or warns about the .old copy (MF8)" {
        # Format an event so the service maps the DLL now in place, and check that it does
        $Text = "Integration " + [Guid]::NewGuid().ToString("N")
        New-WinEvent -ProviderName "One Zero One" -Id 1000 -Payload @("integration", $Text)
        Start-Sleep -Seconds 2
        @(Get-WinEvent -LogName $script:Channel -MaxEvents 20 | Where-Object { $_.Message -match $Text }).Count | Should -Be 1
        $Mapped = $false
        Try { [System.IO.File]::WriteAllBytes($script:Dll, [System.IO.File]::ReadAllBytes($script:Dll)) } Catch { $Mapped = $true }
        # Make only the manifest differ (it isn't mapped); the script swaps both files, so the mapped DLL is renamed to .old
        [System.IO.File]::WriteAllBytes($script:Manifest, [System.Convert]::FromBase64String($script:Payload.manifestBase64) + [System.Text.Encoding]::ASCII.GetBytes("<!-- integration -->`r`n"))
        $Start = Get-Date
        Invoke-OZOReal
        $script:Code | Should -Be 0
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Dll)) | Should -BeExactly $script:Payload.dllx64Base64
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Manifest)) | Should -BeExactly $script:Payload.manifestBase64
        (Get-WinEvent -ListProvider "One Zero One" -ErrorAction Stop).Name | Should -Be "One Zero One"
        $Left = @(Get-ChildItem -LiteralPath $script:Folder -Force | Where-Object { $_.Name -like "ozo-messages.*.old-*" })
        $Warned = @(Get-WinEvent -LogName $script:Channel -MaxEvents 30 | Where-Object { $_.TimeCreated -ge $Start -and $_.Id -eq 1001 -and $_.Message -match "Unable to delete the previous file" })
        Add-OZOFinding ("Update with the DLL mapped beforehand (" + $Mapped + "): .old files left " + $Left.Count + " (" + (($Left | ForEach-Object { $_.Name }) -join ", ") + "); delete warnings " + $Warned.Count + ".")
        # A second run clears what the first left
        Invoke-OZOReal
        $script:Code | Should -Be 0
        $Still = @(Get-ChildItem -LiteralPath $script:Folder -Force | Where-Object { $_.Name -like "ozo-messages.*.old-*" })
        Add-OZOFinding ("After a second run, .old files left " + $Still.Count + ".")
    }
    It "I8 from 32-bit Windows PowerShell, relaunches in 64-bit and keeps the files in the native Program Files" {
        If (-not (Test-Path -LiteralPath $script:PowerShell32 -PathType Leaf)) { Set-ItResult -Skipped -Because "no 32-bit Windows PowerShell on this machine" }
        $Start = Get-Date
        Invoke-OZOReal -PowerShell $script:PowerShell32
        $script:Code | Should -Be 0
        Test-Path -LiteralPath (Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath "One Zero One") | Should -BeFalse
        # Only this run's relaunch message counts; no events at all is an error, which leaves the count at 0
        @(Get-WinEvent -FilterHashtable @{ LogName = $script:Channel; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "relaunching in 64-bit Windows PowerShell" }).Count | Should -BeGreaterThan 0
    }
    It "I8b from 32-bit Windows PowerShell, -Remove and a fresh install both go through the relaunch and register for real in the native paths" {
        If (-not (Test-Path -LiteralPath $script:PowerShell32 -PathType Leaf)) { Set-ItResult -Skipped -Because "no 32-bit Windows PowerShell on this machine" }
        $Start = Get-Date
        Invoke-OZOReal -Argument @("-Remove") -PowerShell $script:PowerShell32
        $script:Code | Should -Be 0
        { Get-WinEvent -ListProvider "One Zero One" -ErrorAction Stop } | Should -Throw
        Invoke-OZOReal -PowerShell $script:PowerShell32
        $script:Code | Should -Be 0
        (Get-WinEvent -ListProvider "One Zero One" -ErrorAction Stop).Name | Should -Be "One Zero One"
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Dll)) | Should -BeExactly $script:Payload.dllx64Base64
        Test-Path -LiteralPath (Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath "One Zero One") | Should -BeFalse
        (Get-WinEvent -ListLog $script:Channel).IsEnabled | Should -BeTrue
        # Before the install the provider was gone, so the relaunch message went to the PowerShell log (Write-OZOProvider's fallback), or to the One Zero One log if its old events came back
        $Fallback = @(Get-WinEvent -FilterHashtable @{ LogName = "Microsoft-Windows-PowerShell/Operational"; Id = 4100; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "relaunching in 64-bit Windows PowerShell" })
        $Own = @(Get-WinEvent -LogName $script:Channel -MaxEvents 50 | Where-Object { $_.TimeCreated -ge $Start -and $_.Message -match "relaunching in 64-bit Windows PowerShell" })
        ($Fallback.Count + $Own.Count) | Should -BeGreaterOrEqual 1
        Add-OZOFinding ("32-bit -Remove then install through the relaunch: relaunch messages in the One Zero One log " + $Own.Count + ", in the PowerShell log " + $Fallback.Count + "; the One Zero One log holds " + @(Get-WinEvent -LogName $script:Channel -ErrorAction SilentlyContinue).Count + " events after the reinstall.")
    }
    It "I9 installed OZOLogger 1.2.1 for all users (and the NuGet provider if it was missing), or warned that the Gallery or the NuGet provider couldn't be reached" {
        $ModuleFolder = Join-Path -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)) -ChildPath "WindowsPowerShell\Modules\OZOLogger\1.2.1"
        # Only events since the tests started count (the install in I2 wrote them), so a warning from an earlier run can't pass this test; no events at all is an error, which leaves the list empty
        $Events = @(Get-WinEvent -FilterHashtable @{ LogName = $script:Channel; StartTime = $script:RunStart } -ErrorAction SilentlyContinue)
        # Installed counts only when this run installed it: the manifest is there and this run logged the install, so a 1.2.1 left from before the run (not moved aside) can't pass this test
        $Present = Test-Path -LiteralPath (Join-Path -Path $ModuleFolder -ChildPath "OZOLogger.psd1")
        $InstallLogged = @($Events | Where-Object { $_.Message -match "Installed OZOLogger 1\.2\.1 for all users after checking its signatures" }).Count -gt 0
        $Installed = $Present -and $InstallLogged
        $Created = "n/a"
        # Determine if the version folder exists; then record when it was made, for the findings
        If (Test-Path -LiteralPath $ModuleFolder -PathType Container) {
            $Created = (Get-Item -LiteralPath $ModuleFolder).CreationTime.ToString("s")
        }
        $Warned = @($Events | Where-Object { $_.Message -match "Unable to download OZOLogger 1\.2\.1" }).Count -gt 0
        $NuGetWarned = @($Events | Where-Object { $_.Message -match "Unable to install the NuGet package provider" }).Count -gt 0
        $NuGetInstalled = @($Events | Where-Object { $_.Message -match "Installed the NuGet package provider for all users" }).Count -gt 0
        Add-OZOFinding ("OZOLogger 1.2.1 installed for all users by this run: " + $Installed + " (manifest present " + $Present + ", install logged " + $InstallLogged + ", version folder created " + $Created + ", tests started " + $script:RunStart.ToString("s") + "); Gallery warning: " + $Warned + "; NuGet provider installed by the script: " + $NuGetInstalled + "; NuGet warning: " + $NuGetWarned)
        # The finding is recorded first, so it's there even when this assertion fails
        ($Installed -or $Warned -or $NuGetWarned) | Should -BeTrue -Because "this run should install OZOLogger 1.2.1 or warn why it couldn't; move an installed OZOLogger aside before the run"
    }
    It "I10 -Remove unregisters, deletes the folder (or warns), and records what stays in the registry and the log file" {
        $Start = Get-Date
        Invoke-OZOReal -Argument @("-Remove")
        $script:Code | Should -Be 0
        { Get-WinEvent -ListProvider "One Zero One" -ErrorAction Stop } | Should -Throw
        # Record whether the 2-second retry ran (D13); the provider is gone by then, so the failed deletes (logged by the engine) and the script's warning are 4100 events in the PowerShell log, matched by their text
        $Failures = @(Get-WinEvent -FilterHashtable @{ LogName = "Microsoft-Windows-PowerShell/Operational"; Id = 4100; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "RemoveFileSystemItem" } | Sort-Object -Property TimeCreated)
        $Warnings = @(Get-WinEvent -FilterHashtable @{ LogName = "Microsoft-Windows-PowerShell/Operational"; Id = 4100; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "couldn't be deleted .*run this script with -Remove again later" })
        # The engine logs each failed delete more than once, so failures less than a second apart count as one attempt
        $Attempts = 0
        $Previous = $null
        ForEach ($Failure in $Failures) {
            # Determine if this failure is more than a second after the one before; then it's a new attempt
            If ($null -eq $Previous -or ($Failure.TimeCreated - $Previous).TotalSeconds -gt 1) {
                $Attempts++
            }
            $Previous = $Failure.TimeCreated
        }
        # Determine if any delete failed; then record the seconds from the first failure to the last
        $Span = "n/a"
        If ($Failures.Count -gt 0) {
            $Span = (($Failures[-1].TimeCreated - $Failures[0].TimeCreated).TotalSeconds).ToString("0.00")
        }
        Add-OZOFinding ("I10 folder delete: failed attempts " + $Attempts + " (0: the first delete worked, or nothing was logged; 1: the retry ran and worked; 2: the retry ran and failed too), seconds from the first failure to the last " + $Span + ", '-Remove again later' warnings " + $Warnings.Count + ".")
        Add-OZOFinding ("After -Remove: provider folder exists " + (Test-Path -LiteralPath $script:Folder) + "; publisher key exists " + (Test-Path -LiteralPath $script:PublisherKey) + "; channel key exists " + (Test-Path -LiteralPath $script:ChannelKey) + "; .evtx exists " + (Test-Path -LiteralPath (Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "winevt\Logs\One Zero One%4Operational.evtx")))
    }
    It "I11 -Remove again says there is nothing to remove, or deletes the folder the first -Remove left, and exits 0 (D14)" {
        $Leftover = Test-Path -LiteralPath $script:Folder
        $Start = Get-Date
        Invoke-OZOReal -Argument @("-Remove")
        $script:Code | Should -Be 0
        # Determine if I10 left the folder; then this run deletes it (or warns again), otherwise it has nothing to remove
        If ($Leftover) {
            $Removed = -not (Test-Path -LiteralPath $script:Folder)
            $Fallback = @(Get-WinEvent -FilterHashtable @{ LogName = "Microsoft-Windows-PowerShell/Operational"; Id = 4100; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "Removed the leftover provider folder|couldn't be deleted .*run this script with -Remove again later" })
            # The provider is gone, so the "couldn't be deleted" warning goes to the PowerShell log as event 4100 (Write-OZOProvider's fallback)
            $StillWarned = @($Fallback | Where-Object { $_.Message -match "couldn't be deleted .*run this script with -Remove again later" }).Count -gt 0
            Add-OZOFinding ("Second -Remove with the folder left over: deleted " + $Removed + "; matching messages in the PowerShell log " + $Fallback.Count + "; 'couldn't be deleted' warning " + $StillWarned)
            ($Removed -or $StillWarned) | Should -BeTrue -Because "a second -Remove deletes the leftover folder, or warns that it couldn't (D14)"
        } Else {
            # The provider is gone, so the "nothing to remove" message goes to the PowerShell log as event 4100 (Write-OZOProvider's fallback); no events at all is an error, which leaves the count at 0
            $Nothing = @(Get-WinEvent -FilterHashtable @{ LogName = "Microsoft-Windows-PowerShell/Operational"; Id = 4100; StartTime = $Start } -ErrorAction SilentlyContinue | Where-Object { $_.Message -match "Provider is not installed; nothing to remove\." })
            Add-OZOFinding ("Second -Remove: the first had deleted the folder, so nothing to remove; matching messages in the PowerShell log " + $Nothing.Count)
            $Nothing.Count | Should -BeGreaterThan 0 -Because "a second -Remove with nothing left logs that there is nothing to remove"
        }
    }
}
