# Whole-script tests: run a sandbox copy of the script (line 1, #Requires -RunAsAdministrator, removed) against a fake machine.
# Every command that reads or changes the machine is mocked; the fakes refuse paths outside TestDrive.
# ScriptPath lets the same tests run against another version of the script, for example version 1.0.1, to show which bugs they catch.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake machine lives in one global so that mock bodies can reach it; inside a mock, $script: can mean the script under test (powershell-pitfalls.md).')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build fake state in memory and in TestDrive; they have no -WhatIf to honour.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    # PowerShellGet must be imported before Get-Module is mocked, or mocking Save-Module fails (powershell-pitfalls.md)
    Import-Module -Name PowerShellGet -ErrorAction Stop
    $script:Target = $script:OZOScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }
    $script:Payload = Get-OZOPayload -Path $script:OZOScriptPath
    # The fixed script's own functions that the tests mock, as stubs that throw; the real ones are never loaded here
    . (Get-OZOFunctionScriptBlock -Path $script:OZOScriptPath -Name @("Test-OZOWow64Process", "Invoke-OZOProcess", "Get-OZOProgramFilesPath", "Get-OZOWevtutilPath", "Invoke-OZOWevtutil", "Write-OZOProviderFile", "Move-OZOItem", "Remove-OZOItem", "New-OZOFolder", "Wait-OZOFileRelease") -AsStub)
    $script:RealProgramFiles = $env:ProgramFiles
    # The global variables that exist before any test runs; anything else a test's run leaves behind is removed before the next test, so G1 sees only its own run
    $script:GlobalNames = @(Get-Variable -Scope Global | ForEach-Object { $_.Name })

    Function Invoke-OZOSut {
        # Runs a fresh sandbox copy; records the exit code, errors and anything thrown
        Param ([Switch] $Remove, [Switch] $PassWhatIf, [Switch] $OutsideTry)
        $script:Sut = New-OZOSandboxCopy -Path $script:Target
        # Version 1.0.1 reads $env:ProgramFiles; point it at the fake machine in this process (the fixed script ignores it)
        $env:ProgramFiles = $global:OZOFake.ProgramFiles
        $global:LASTEXITCODE = -999
        $script:Threw = $null
        $script:Errors = @()
        Try {
            If ($OutsideTry) {
                # Pester runs every test inside a try, which stops at an error that a real caller would see written and then carry on past
                $PowerShell = [PowerShell]::Create([System.Management.Automation.RunspaceMode]::CurrentRunspace)
                Try {
                    $null = $PowerShell.AddScript('Param ($Path, $Remove) & $Path -Remove:$Remove').AddArgument($script:Sut).AddArgument([Boolean]$Remove)
                    $null = $PowerShell.Invoke()
                    $script:Errors = @($PowerShell.Streams.Error)
                } Finally {
                    $PowerShell.Dispose()
                }
            } Else {
                $Output = & $script:Sut -Remove:$Remove -WhatIf:$PassWhatIf 2>&1
                $script:Errors = @($Output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
            }
        } Catch {
            $script:Threw = $_
        } Finally {
            $env:ProgramFiles = $script:RealProgramFiles
        }
        $script:ExitCode = $global:LASTEXITCODE
        # Determine if the script ended without calling exit (version 1.0.1 never does); powershell.exe -File reports that as 0
        If ($script:ExitCode -eq -999 -and $null -eq $script:Threw) { $script:ExitCode = 0 }
    }
    Function Get-OZOVerbList {
        # The wevtutil verbs called, in order, joined with commas
        return (($global:OZOFake.Wevtutil | ForEach-Object { $_.Verb }) -join ",")
    }
    Function Set-OZOInstalledModule {
        # Puts a checked OZOLogger version folder for all users on the fake machine, and lists it for Get-Module -ListAvailable
        Param ([String] $Version = "1.2.1", [Switch] $Imported, [Switch] $PerUser)
        $Base = Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath $Version
        If ($PerUser) { $Base = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("Documents\WindowsPowerShell\Modules\OZOLogger\" + $Version) }
        # The genuine 1.2.1 files (another version gets a manifest that declares it); files named in TamperedFile get other bytes
        Set-OZOLoggerFile -Folder $Base -ManifestVersion $Version
        $global:OZOFake.Modules.Add([PSCustomObject]@{ Name = "OZOLogger"; Version = [Version]$Version; ModuleBase = $Base; Imported = [Boolean]$Imported })
    }
    Function ConvertTo-OZOJunction {
        # Moves a folder elsewhere in TestDrive and leaves a junction to it in its place; returns the target's path (R2)
        Param ([Parameter(Mandatory = $true)][String] $Path)
        Assert-OZOTestDrivePath -Path $Path
        $Target = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("target-" + [Guid]::NewGuid().ToString("N"))
        [System.IO.Directory]::Move($Path, $Target)
        $null = New-Item -ItemType Junction -Path $Path -Value $Target
        return $Target
    }
}

AfterAll {
    $env:ProgramFiles = $script:RealProgramFiles
    Remove-Variable -Name OZOFake -Scope Global -ErrorAction SilentlyContinue
}

Describe "ozo-windows-event-log-provider-setup.ps1 on a fake machine" {
    BeforeEach {
        Get-Variable -Scope Global | Where-Object { $script:GlobalNames -notcontains $_.Name -and @("OZOFake", "LASTEXITCODE") -notcontains $_.Name } | ForEach-Object { Remove-Variable -Name $_.Name -Scope Global -Force -ErrorAction SilentlyContinue }
        . $script:OZOMocks
    }

    Context "Install, update, skip and remove" {
        It "T1 installs on a fresh machine: writes both files, registers, enables the channel, exits 0" {
            New-OZOFakeMachine
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "im,sl"
            $global:OZOFake.Registered | Should -BeTrue
            $global:OZOFake.ChannelEnabled | Should -BeTrue
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly $script:Payload.dllx64Base64
            ($global:OZOFake.RegisteredManifest -replace "`r`n", "`n").TrimEnd() | Should -BeExactly ($script:Payload.manifestXML -replace "`r`n", "`n").TrimEnd()
            (Get-OZOEventText) -join "`n" | Should -Match "Thank you for installing"
            # A channel that wevtutil im has just created starts disabled; that isn't an operator's doing, so a fresh install gives no disabled-channel warning
            (Get-OZOEventText) -join "`n" | Should -Not -Match "was disabled"
            @(Get-ChildItem -LiteralPath $global:OZOFake.Folder -Force).Count | Should -Be 2 -Because "no .new or .old files are left behind"
            $script:Threw | Should -BeNullOrEmpty
            $script:ExitCode | Should -Be 0
        }
        It "T2 is idempotent: a second run calls no wevtutil and rewrites nothing (MF1 without updating every run)" {
            New-OZOFakeMachine
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Clear()
            $global:OZOFake.Calls.Clear()
            $Before = (Get-Item -LiteralPath $global:OZOFake.Dll).LastWriteTimeUtc
            Start-Sleep -Milliseconds 50
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            @($global:OZOFake.Calls | Where-Object { $_ -like "Write *" }).Count | Should -Be 0
            (Get-Item -LiteralPath $global:OZOFake.Dll).LastWriteTimeUtc | Should -Be $Before
            (Get-OZOEventText) -join "`n" | Should -Match "configuration has not changed; skipping"
            $script:ExitCode | Should -Be 0
        }
        It "T2b updates an install by version 1.0.1 (UTF-16 manifest) once, writing the exact bytes of ozo-messages.man, then leaves it alone (D8)" {
            New-OZOFakeMachine -Registered $true -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload -WrittenByOutFile
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um,im,sl"
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Manifest)) | Should -BeExactly $script:Payload.manifestBase64
            $script:ExitCode | Should -Be 0
            $global:OZOFake.Wevtutil.Clear()
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            $script:ExitCode | Should -Be 0
        }
        It "T3 updates when the installed DLL differs: um, im, sl, and the DLL is replaced (MF1)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um,im,sl"
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly $script:Payload.dllx64Base64
            (Get-OZOEventText) -join "`n" | Should -Match "Thank you for updating"
            $script:ExitCode | Should -Be 0
        }
        It "T4 updates when the installed manifest differs (MF1)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -ManifestDiffers
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um,im,sl"
            ($global:OZOFake.RegisteredManifest -replace "`r`n", "`n").TrimEnd() | Should -BeExactly ($script:Payload.manifestXML -replace "`r`n", "`n").TrimEnd()
            $script:ExitCode | Should -Be 0
        }
        It "T4b updates when the provider is registered but the manifest is missing, unregistering with the payload manifest" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -NoManifest
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um,im,sl"
            $global:OZOFake.Registered | Should -BeTrue
            $script:ExitCode | Should -Be 0
        }
        It "T5 -Remove unregisters and deletes the files, the provider's folder and the empty One Zero One folder (SF4)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -Remove
            Get-OZOVerbList | Should -Be "um"
            $global:OZOFake.Registered | Should -BeFalse
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            Test-Path -LiteralPath (Split-Path -Path $global:OZOFake.Folder -Parent) | Should -BeFalse
            @($global:OZOFake.Saves).Count | Should -Be 0 -Because "-Remove doesn't touch OZOLogger"
            $script:ExitCode | Should -Be 0
        }
        It "T5b -Remove keeps the One Zero One folder when something else is in it" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            $Other = Join-Path -Path (Split-Path -Path $global:OZOFake.Folder -Parent) -ChildPath "Other"
            $null = New-Item -ItemType Directory -Path $Other
            Invoke-OZOSut -Remove
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            Test-Path -LiteralPath $Other | Should -BeTrue
            $script:ExitCode | Should -Be 0
        }
        It "T5c -Remove warns but succeeds when the folder can't be deleted (the service may map the DLL)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            $global:OZOFake.FailOn["Remove"] = $global:OZOFake.Folder
            Invoke-OZOSut -Remove
            $global:OZOFake.Registered | Should -BeFalse
            @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 -or $_.Payload -match "couldn't be deleted" }).Count | Should -BeGreaterThan 0
            # The warning tells the operator to run the script with -Remove again later, which deletes the leftover folder (D14)
            # With the provider gone, messages go to the PowerShell log (Id 4100), so the warning is found by its text
            $Warnings = @($global:OZOFake.Events | Where-Object { $_.Payload -match "couldn't be deleted" })
            $Warnings.Count | Should -Be 1
            $Warnings[0].Payload | Should -Match "run this script with -Remove again later"
            $Warnings[0].Payload | Should -Not -Match "delete it later"
            # One retry after a short wait, then the warning (D13)
            @($global:OZOFake.Calls | Where-Object { $_ -eq "Wait 2" }).Count | Should -Be 1
            Should -Invoke Remove-OZOItem -Times 2 -Exactly -ParameterFilter { $LiteralPath -eq $global:OZOFake.Folder }
            $script:ExitCode | Should -Be 0
        }
        It "T5d -Remove right after um deletes the folder on the retry when the DLL is released within the wait, without a warning (D13)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            # The first delete of the folder fails, as it does while the Event Log service still maps the DLL; the wait releases it
            $global:OZOFake.FailOn["Remove"] = $global:OZOFake.Folder
            Mock Wait-OZOFileRelease { $global:OZOFake.Calls.Add("Wait " + $Seconds); $global:OZOFake.FailOn.Remove("Remove") }
            Invoke-OZOSut -Remove
            @($global:OZOFake.Calls | Where-Object { $_ -eq "Wait 2" }).Count | Should -Be 1
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            # With the provider gone, a warning would go to the PowerShell log (Id 4100), never as Id 1001, so look for its text
            (Get-OZOEventText) -join "`n" | Should -Not -Match "couldn't be deleted|Unable to delete"
            $script:ExitCode | Should -Be 0
        }
        It "T5e -Remove doesn't wait when the folder is deleted the first time" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -Remove
            Should -Invoke Wait-OZOFileRelease -Times 0 -Exactly
            $script:ExitCode | Should -Be 0
        }
        It "T6 -Remove on a machine without the provider changes nothing, says so and exits 0 (MF2)" {
            New-OZOFakeMachine -Registered $false
            Invoke-OZOSut -Remove
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            $global:OZOFake.Registered | Should -BeFalse
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            (Get-OZOEventText) -join "`n" | Should -Match "nothing to remove"
            $script:ExitCode | Should -Be 0
        }
        It "T6b -Remove with no provider but its folder left by an earlier -Remove deletes the folder, says so and exits 0 (D14)" {
            New-OZOFakeMachine -Registered $false
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -Remove
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            Test-Path -LiteralPath (Split-Path -Path $global:OZOFake.Folder -Parent) | Should -BeFalse -Because "the empty One Zero One folder goes too, as after a normal -Remove"
            (Get-OZOEventText) -join "`n" | Should -Match ("Removed the leftover provider folder " + [Regex]::Escape($global:OZOFake.Folder))
            (Get-OZOEventText) -join "`n" | Should -Not -Match "nothing to remove|couldn't be deleted|Unable to"
            Should -Invoke Wait-OZOFileRelease -Times 0 -Exactly
            @($global:OZOFake.Saves).Count | Should -Be 0 -Because "-Remove doesn't touch OZOLogger"
            $script:ExitCode | Should -Be 0
        }
        It "T6c -Remove deletes a leftover folder on the retry when the first delete fails (D14)" {
            New-OZOFakeMachine -Registered $false
            Set-OZOInstalledFile -Payload $script:Payload
            $global:OZOFake.FailOn["Remove"] = $global:OZOFake.Folder
            Mock Wait-OZOFileRelease { $global:OZOFake.Calls.Add("Wait " + $Seconds); $global:OZOFake.FailOn.Remove("Remove") }
            Invoke-OZOSut -Remove
            @($global:OZOFake.Calls | Where-Object { $_ -eq "Wait 2" }).Count | Should -Be 1
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            (Get-OZOEventText) -join "`n" | Should -Not -Match "couldn't be deleted"
            (Get-OZOEventText) -join "`n" | Should -Match "Removed the leftover provider folder"
            $script:ExitCode | Should -Be 0
        }
        It "T6d -Remove warns, telling the operator to run it again later, and exits 0 when a leftover folder still can't be deleted (D14)" {
            New-OZOFakeMachine -Registered $false
            Set-OZOInstalledFile -Payload $script:Payload
            $global:OZOFake.FailOn["Remove"] = $global:OZOFake.Folder
            Invoke-OZOSut -Remove
            Should -Invoke Remove-OZOItem -Times 2 -Exactly -ParameterFilter { $LiteralPath -eq $global:OZOFake.Folder }
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeTrue
            # No provider is registered, so messages go to the PowerShell log (Id 4100); the warning is found by its text
            $Warnings = @($global:OZOFake.Events | Where-Object { $_.Payload -match "couldn't be deleted" })
            $Warnings.Count | Should -Be 1
            $Warnings[0].Payload | Should -Match ([Regex]::Escape($global:OZOFake.Folder + " couldn't be deleted"))
            $Warnings[0].Payload | Should -Match "run this script with -Remove again later"
            (Get-OZOEventText) -join "`n" | Should -Not -Match "Removed the leftover provider folder"
            $script:ExitCode | Should -Be 0
        }
        It "T6e -Remove unregisters but deletes nothing, warns and exits 0 when the provider's folder is a junction (R2, D15)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            $Target = ConvertTo-OZOJunction -Path $global:OZOFake.Folder
            Invoke-OZOSut -Remove
            $global:OZOFake.Registered | Should -BeFalse
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            (Get-Item -LiteralPath $global:OZOFake.Folder -Force).Attributes -band [System.IO.FileAttributes]::ReparsePoint | Should -BeTrue -Because "the junction is left alone"
            Test-Path -LiteralPath (Join-Path -Path $Target -ChildPath "ozo-messages.dll") | Should -BeTrue -Because "the junction's target is never touched"
            $Warnings = @($global:OZOFake.Events | Where-Object { $_.Payload -match "link or junction" })
            $Warnings.Count | Should -Be 1
            $Warnings[0].Payload | Should -Match ([Regex]::Escape($global:OZOFake.Folder))
            $script:ExitCode | Should -Be 0
        }
        It "T6f -Remove unregisters but deletes nothing, warns and exits 0 when the One Zero One folder is a junction (R2, D15)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            $Parent = Split-Path -Path $global:OZOFake.Folder -Parent
            $Target = ConvertTo-OZOJunction -Path $Parent
            Invoke-OZOSut -Remove
            $global:OZOFake.Registered | Should -BeFalse
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            Test-Path -LiteralPath (Join-Path -Path $Target -ChildPath "OZO-Windows-Event-Log-Provider\ozo-messages.dll") | Should -BeTrue -Because "nothing is deleted through the junction"
            $Warnings = @($global:OZOFake.Events | Where-Object { $_.Payload -match "link or junction" })
            $Warnings.Count | Should -Be 1
            $Warnings[0].Payload | Should -Match ([Regex]::Escape($Parent + " is a link or junction"))
            $script:ExitCode | Should -Be 0
        }
        It "T6g -Remove with no provider leaves a leftover folder that is a junction, warns and exits 0 (R2, D15)" {
            New-OZOFakeMachine -Registered $false
            Set-OZOInstalledFile -Payload $script:Payload
            $Target = ConvertTo-OZOJunction -Path $global:OZOFake.Folder
            Invoke-OZOSut -Remove
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            Test-Path -LiteralPath (Join-Path -Path $Target -ChildPath "ozo-messages.dll") | Should -BeTrue
            (Get-OZOEventText) -join "`n" | Should -Match "link or junction"
            (Get-OZOEventText) -join "`n" | Should -Not -Match "Removed the leftover provider folder"
            $script:ExitCode | Should -Be 0
        }
        It "T6h -Remove deletes nothing and warns when it can't read whether the folder is a junction (fails closed, R2)" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            Mock Get-Item { Microsoft.PowerShell.Management\Get-Item @PesterBoundParameters }
            Mock Get-Item { throw [System.UnauthorizedAccessException]::new("Fake: access denied.") } -ParameterFilter { $LiteralPath -eq $global:OZOFake.Folder }
            Invoke-OZOSut -Remove
            $global:OZOFake.Registered | Should -BeFalse
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            Test-Path -LiteralPath $global:OZOFake.Dll | Should -BeTrue
            @($global:OZOFake.Events | Where-Object { $_.Payload -match "link or junction" }).Count | Should -Be 1
            $script:ExitCode | Should -Be 0
        }
        It "T7-Remove with the provider's folder missing still unregisters, without errors (SF3)" {
            New-OZOFakeMachine -Registered $true
            Invoke-OZOSut -Remove
            Get-OZOVerbList | Should -Be "um"
            $global:OZOFake.Registered | Should -BeFalse
            $script:Errors.Count | Should -Be 0
            $script:Threw | Should -BeNullOrEmpty
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            $script:ExitCode | Should -Be 0
        }
        It "T7b -Remove exits 1 and says so when wevtutil um fails" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            Set-OZOWevtutilExit -Verb "um" -ExitCode 5
            Invoke-OZOSut -Remove
            $global:OZOFake.Registered | Should -BeTrue
            Test-Path -LiteralPath $global:OZOFake.Dll | Should -BeTrue
            (Get-OZOEventText) -join "`n" | Should -Match "wevtutil um failed with exit code 5"
            $script:ExitCode | Should -Be 1
        }
        It "T8 reports a failed wevtutil im as a failure, with no thank-you, and exits 1 (MF4, MF6)" {
            New-OZOFakeMachine
            Set-OZOWevtutilExit -Verb "im" -ExitCode 5
            Invoke-OZOSut
            $global:OZOFake.Registered | Should -BeFalse
            (Get-OZOEventText) -join "`n" | Should -Match "wevtutil im failed with exit code 5"
            (Get-OZOEventText) -join "`n" | Should -Not -Match "Thank you"
            $script:ExitCode | Should -Be 1
        }
        It "T8b reports a failed wevtutil sl and exits 1 (MF4)" {
            New-OZOFakeMachine
            Set-OZOWevtutilExit -Verb "sl" -ExitCode 5
            Invoke-OZOSut
            (Get-OZOEventText) -join "`n" | Should -Match "wevtutil sl failed with exit code 5"
            $script:ExitCode | Should -Be 1
        }
    }

    Context "Processors" {
        It "T9 rejects ARM64 with a clear message, changes nothing and exits 1 (D2, MF6)" {
            New-OZOFakeMachine -Architecture @(12)
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            @($global:OZOFake.Events | Where-Object { $_.Payload -match "12 \(ARM64\) is not supported; this script supports x86 and x64" }).Count | Should -Be 1
            $script:ExitCode | Should -Be 1
        }
        It "T10 treats a two-socket x64 server as x64 and installs (MF7)" {
            New-OZOFakeMachine -Architecture @(9, 9)
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "im,sl"
            $script:ExitCode | Should -Be 0
        }
        It "T10b installs the x86 DLL on an x86 machine" {
            New-OZOFakeMachine -Architecture @(0)
            Invoke-OZOSut
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly $script:Payload.dllx86Base64
            $script:ExitCode | Should -Be 0
        }
        It "T10c exits 1 when the processors can't be read (MF6, MF7)" {
            New-OZOFakeMachine -Architecture @("throw")
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            (Get-OZOEventText) -join "`n" | Should -Match "Unable to read the processor architecture"
            $script:ExitCode | Should -Be 1
        }
    }

    Context "An update that can't complete leaves the provider registered (MF8)" {
        It "T11 keeps the old provider registered when the installed DLL can't be renamed aside" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            $Old = [System.IO.File]::ReadAllBytes($global:OZOFake.Dll)
            $global:OZOFake.FailOn["Move"] = $global:OZOFake.Dll
            Invoke-OZOSut
            @($global:OZOFake.Wevtutil | Where-Object { $_.Verb -eq "um" }).Count | Should -Be 0
            $global:OZOFake.Registered | Should -BeTrue
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly ([System.Convert]::ToBase64String($Old))
            @(Get-ChildItem -LiteralPath $global:OZOFake.Folder -Force).Count | Should -Be 2 -Because "the staged files are cleaned up"
            $script:ExitCode | Should -Be 1
        }
        It "T11b keeps the old provider registered when the new files can't be written" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            $global:OZOFake.FailOn["Write"] = "*ozo-messages.dll*"
            Invoke-OZOSut
            @($global:OZOFake.Wevtutil | Where-Object { $_.Verb -eq "um" }).Count | Should -Be 0
            $global:OZOFake.Registered | Should -BeTrue
            $script:ExitCode | Should -Be 1
        }
        It "T12 puts the old files back and registers them again when wevtutil im fails during an update" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers -ManifestDiffers
            $OldDll = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll))
            $OldManifest = [System.IO.File]::ReadAllText($global:OZOFake.Manifest)
            Set-OZOWevtutilExit -Verb "im" -ExitCode @(5, 0)
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um,im,im"
            $global:OZOFake.Registered | Should -BeTrue
            $global:OZOFake.RegisteredManifest | Should -BeExactly $OldManifest
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly $OldDll
            $script:ExitCode | Should -Be 1
        }
        It "T12b leaves the old provider registered with its files when wevtutil um fails during an update" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            $OldDll = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll))
            Set-OZOWevtutilExit -Verb "um" -ExitCode 5
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um"
            $global:OZOFake.Registered | Should -BeTrue
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly $OldDll
            $script:ExitCode | Should -Be 1
        }
        It "T12c clears .new and .old files that an earlier run left behind" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            $Leftover = $global:OZOFake.Dll + ".old-" + [Guid]::NewGuid().ToString("N")
            [System.IO.File]::WriteAllText($Leftover, "old")
            Invoke-OZOSut
            Test-Path -LiteralPath $Leftover | Should -BeFalse
            $script:ExitCode | Should -Be 0
        }
        It "T12d clears .old files on the already-current path too, and quietly leaves one that is still in use (D13, I7b)" {
            New-OZOFakeMachine -Registered $true -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            $Free = $global:OZOFake.Dll + ".old-" + [Guid]::NewGuid().ToString("N")
            $InUse = $global:OZOFake.Manifest + ".old-" + [Guid]::NewGuid().ToString("N")
            [System.IO.File]::WriteAllText($Free, "old")
            [System.IO.File]::WriteAllText($InUse, "old")
            $global:OZOFake.FailOn["Remove"] = $InUse
            Invoke-OZOSut
            Test-Path -LiteralPath $Free | Should -BeFalse
            Test-Path -LiteralPath $InUse | Should -BeTrue
            $global:OZOFake.Wevtutil.Count | Should -Be 0 -Because "the provider is current"
            @($global:OZOFake.Events | Where-Object { $_.Id -ne 1000 }).Count | Should -Be 0 -Because "a file still in use is skipped quietly"
            $script:ExitCode | Should -Be 0
        }
        It "T12e after an update, the warning about an .old file still in use says it was left and that the next run deletes it (D13)" {
            New-OZOFakeMachine -Registered $true -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            $global:OZOFake.FailOn["Remove"] = "*.dll.old-*"
            Invoke-OZOSut
            $Warnings = @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 })
            $Warnings.Count | Should -Be 1
            $Warnings[0].Payload | Should -Match "Unable to delete the previous file .*ozo-messages\.dll\.old-[0-9a-f]{32} because it's still in use, so it was left in place; the next run of this script deletes it\."
            $script:ExitCode | Should -Be 0
        }
    }

    Context "-WhatIf (MF3)" {
        It "W1 on a fresh machine changes nothing, throws nothing and exits 0" {
            New-OZOFakeMachine
            Invoke-OZOSut -PassWhatIf
            $script:Threw | Should -BeNullOrEmpty
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            Test-Path -LiteralPath $global:OZOFake.Folder | Should -BeFalse
            @($global:OZOFake.Saves).Count | Should -Be 0
            Should -Invoke Write-OZOProviderFile -Times 0 -Exactly
            Should -Invoke Move-OZOItem -Times 0 -Exactly
            Should -Invoke New-OZOFolder -Times 0 -Exactly
            Should -Invoke Start-Process -Times 0 -Exactly
            (Get-OZOEventText) -join "`n" | Should -Not -Match "Thank you"
            $script:ExitCode | Should -Be 0
        }
        It "W2 with files left by an earlier removal leaves the DLL as it was and calls no wevtutil" {
            New-OZOFakeMachine
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            $Before = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll))
            Invoke-OZOSut -PassWhatIf
            [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($global:OZOFake.Dll)) | Should -BeExactly $Before
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            $script:ExitCode | Should -Be 0
        }
        It "W3 with -Remove leaves the provider registered and its files in place" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -Remove -PassWhatIf
            $global:OZOFake.Registered | Should -BeTrue
            Test-Path -LiteralPath $global:OZOFake.Dll | Should -BeTrue
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            $script:ExitCode | Should -Be 0
        }
        It "W3b with -Remove leaves a leftover provider folder in place when no provider is registered (D14)" {
            New-OZOFakeMachine -Registered $false
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -Remove -PassWhatIf
            Test-Path -LiteralPath $global:OZOFake.Dll | Should -BeTrue
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            (Get-OZOEventText) -join "`n" | Should -Not -Match "Removed the leftover provider folder"
            $script:ExitCode | Should -Be 0
        }
        It "W4 doesn't download OZOLogger when the provider is current" {
            New-OZOFakeMachine -Registered $true
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -PassWhatIf
            @($global:OZOFake.Saves).Count | Should -Be 0
            Test-Path -LiteralPath $global:OZOFake.ModuleFolder | Should -BeFalse
            $script:ExitCode | Should -Be 0
        }
        It "W5 doesn't install the NuGet provider when it's missing (SF9)" {
            New-OZOFakeMachine
            $global:OZOFake.NuGetVersion = $null
            Invoke-OZOSut -PassWhatIf
            @($global:OZOFake.ProviderInstalls).Count | Should -Be 0
            $script:ExitCode | Should -Be 0
        }
        It "W6 on a current install deletes no .old files" {
            New-OZOFakeMachine -Registered $true -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            $Leftover = $global:OZOFake.Dll + ".old-" + [Guid]::NewGuid().ToString("N")
            [System.IO.File]::WriteAllText($Leftover, "old")
            Invoke-OZOSut -PassWhatIf
            Test-Path -LiteralPath $Leftover | Should -BeTrue
            Should -Invoke Remove-OZOItem -Times 0 -Exactly
            $script:ExitCode | Should -Be 0
        }
    }

    Context "OZOLogger (MF5, SF5, M1, L1)" {
        It "M1 leaves a checked OZOLogger 1.2.1 for all users alone: no download, no Update-Module" {
            New-OZOFakeMachine
            Set-OZOInstalledModule -Version "1.2.1"
            Invoke-OZOSut
            @($global:OZOFake.Saves).Count | Should -Be 0
            @($global:OZOFake.ModuleCommands | Where-Object { $_ -match "^(Update|Install)-Module" }).Count | Should -Be 0
            $script:ExitCode | Should -Be 0
        }
        It "M2 installs OZOLogger 1.2.1 for all users from PSGallery when it isn't installed" {
            New-OZOFakeMachine
            Invoke-OZOSut
            @($global:OZOFake.Saves).Count | Should -Be 1
            $global:OZOFake.Saves[0].Name | Should -Be "OZOLogger"
            $global:OZOFake.Saves[0].RequiredVersion | Should -Be "1.2.1"
            $global:OZOFake.Saves[0].Repository | Should -Be "PSGallery"
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1\OZOLogger.psm1") | Should -BeTrue
            @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force).Name | Should -Be @("1.2.1") -Because "the hidden save and staging folders are deleted"
            @($global:OZOFake.ModuleCommands | Where-Object { $_ -match "^(Update|Install)-Module" }).Count | Should -Be 0
            $script:ExitCode | Should -Be 0
        }
        It "M3 installs 1.2.1 beside an older OZOLogger that is installed but not imported, without Update-Module (MF5)" {
            New-OZOFakeMachine
            Set-OZOInstalledModule -Version "1.1.0"
            Invoke-OZOSut
            @($global:OZOFake.Saves | Where-Object { $_.RequiredVersion -eq "1.2.1" -and $_.Repository -eq "PSGallery" }).Count | Should -Be 1
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.1.0") | Should -BeTrue
            @($global:OZOFake.ModuleCommands | Where-Object { $_ -match "^(Update|Install)-Module" }).Count | Should -Be 0
            $script:ExitCode | Should -Be 0
        }
        It "M3b installs for all users even when 1.2.1 is installed only for the current user (L1)" {
            New-OZOFakeMachine
            Set-OZOInstalledModule -Version "1.2.1" -PerUser
            Invoke-OZOSut
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1") | Should -BeTrue
            $script:ExitCode | Should -Be 0
        }
        It "M4 still installs OZOLogger when the provider is current (SF5)" {
            New-OZOFakeMachine -Registered $true -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            @($global:OZOFake.Saves).Count | Should -Be 1
            $script:ExitCode | Should -Be 0
        }
        It "M5 refuses a download signed by another certificate, installs nothing and exits 1 (M1, D6)" {
            New-OZOFakeMachine
            $global:OZOFake.BadSignature = @("OZOLogger.psm1")
            Invoke-OZOSut
            $global:OZOFake.Registered | Should -BeTrue -Because "the provider step comes first and succeeded"
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1") | Should -BeFalse
            @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force -ErrorAction SilentlyContinue).Count | Should -Be 0
            (Get-OZOEventText) -join "`n" | Should -Match "failed the signature check"
            $script:ExitCode | Should -Be 1
        }
        It "M6 warns and exits 0 when the Gallery can't be reached (D6)" {
            New-OZOFakeMachine
            $global:OZOFake.GalleryOffline = $true
            Invoke-OZOSut
            $global:OZOFake.Registered | Should -BeTrue
            @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 -and $_.Payload -match "Unable to download OZOLogger 1.2.1" }).Count | Should -Be 1
            $script:ExitCode | Should -Be 0
        }
        It "M7 exits 1 when an installed OZOLogger 1.2.1 fails the signature check (M1, D6)" {
            New-OZOFakeMachine
            Set-OZOInstalledModule -Version "1.2.1"
            $global:OZOFake.BadSignature = @("OZOLogger.psd1")
            Invoke-OZOSut
            @($global:OZOFake.Saves).Count | Should -Be 0
            $script:ExitCode | Should -Be 1
        }
        It "M8 refuses a download whose module file is validly signed by the Sectigo certificate but isn't the published 1.2.1 file, installs nothing and exits 1 (N1)" {
            New-OZOFakeMachine
            $global:OZOFake.TamperedFile = @("OZOLogger.psm1")
            Invoke-OZOSut
            # The tampered file's signature, as the script sees it, is the genuine one; only its bytes differ
            $Signature = New-OZOFakeSignature -Path "OZOLogger.psm1"
            $Signature.Status | Should -Be "Valid"
            $Signature.SignerCertificate.Thumbprint | Should -Be $script:OZOSectigoThumbprint
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1") | Should -BeFalse
            @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force -ErrorAction SilentlyContinue).Count | Should -Be 0
            (Get-OZOEventText) -join "`n" | Should -Match "OZOLogger\.psm1: Signed by 19427FB7C35C0984D42122170FA173B9242D529D; SHA256 [0-9A-F]{64} differs from the pinned hash"
            $script:ExitCode | Should -Be 1
        }
        It "M9 exits 1, and downloads nothing, when an installed OZOLogger 1.2.1 is validly signed but isn't the published file (N1)" {
            New-OZOFakeMachine
            $global:OZOFake.TamperedFile = @("OZOLogger.psm1")
            Set-OZOInstalledModule -Version "1.2.1"
            Invoke-OZOSut
            @($global:OZOFake.Saves).Count | Should -Be 0
            (Get-OZOEventText) -join "`n" | Should -Match "differs from the pinned hash"
            $script:ExitCode | Should -Be 1
        }
        It "M10 deletes the hidden .save- and .verify- folders that a killed run left, and nothing else (N7)" {
            New-OZOFakeMachine
            $Id = [Guid]::NewGuid().ToString("N")
            $Stale = @((Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath (".1.2.1.save-" + $Id)), (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath (".1.2.1.verify-" + $Id)))
            ForEach ($Folder in $Stale) { Set-OZOLoggerFile -Folder (Join-Path -Path $Folder -ChildPath "OZOLogger\1.2.1") }
            Invoke-OZOSut
            ForEach ($Folder in $Stale) { Test-Path -LiteralPath $Folder | Should -BeFalse }
            @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force).Name | Should -Be @("1.2.1")
            $script:ExitCode | Should -Be 0
        }
        It "M11 installs the NuGet provider for all users when it's missing, then installs OZOLogger (SF9)" {
            New-OZOFakeMachine
            $global:OZOFake.NuGetVersion = $null
            Invoke-OZOSut
            @($global:OZOFake.ProviderInstalls).Count | Should -Be 1
            $global:OZOFake.ProviderInstalls[0].Name | Should -Be "NuGet"
            $global:OZOFake.ProviderInstalls[0].MinimumVersion | Should -Be "2.8.5.201"
            $global:OZOFake.ProviderInstalls[0].Force | Should -BeTrue
            $global:OZOFake.ProviderInstalls[0].Scope | Should -Be "AllUsers"
            @($global:OZOFake.Saves).Count | Should -Be 1
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1\OZOLogger.psd1") | Should -BeTrue
            $script:ExitCode | Should -Be 0
        }
        It "M12 installs the NuGet provider when only a version older than 2.8.5.201 is there (SF9)" {
            New-OZOFakeMachine
            $global:OZOFake.NuGetVersion = "2.8.5.122"
            Invoke-OZOSut
            @($global:OZOFake.ProviderInstalls).Count | Should -Be 1
            $script:ExitCode | Should -Be 0
        }
        It "M13 doesn't install the NuGet provider when 2.8.5.201 or later is there (SF9)" {
            New-OZOFakeMachine
            Invoke-OZOSut
            @($global:OZOFake.ProviderInstalls).Count | Should -Be 0
            @($global:OZOFake.Saves).Count | Should -Be 1
            $script:ExitCode | Should -Be 0
        }
        It "M14 warns about the NuGet provider, naming the command to run, not the Gallery, when it can't be installed, and exits 1 after setting up the provider (SF9, D14)" {
            New-OZOFakeMachine
            $global:OZOFake.NuGetVersion = $null
            $global:OZOFake.NuGetInstallFails = $true
            Invoke-OZOSut
            # The event log provider is registered and its channel set up before OZOLogger is looked at, so the failure leaves it working
            $global:OZOFake.Registered | Should -BeTrue
            $global:OZOFake.ChannelEnabled | Should -BeTrue
            (Get-OZOEventText) -join "`n" | Should -Match "Thank you for installing"
            @($global:OZOFake.Saves).Count | Should -Be 0
            $Warnings = @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 })
            $Warnings.Count | Should -Be 1
            $Warnings[0].Payload | Should -Match "NuGet package provider"
            $Warnings[0].Payload | Should -Match ([Regex]::Escape("Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers"))
            $Warnings[0].Payload | Should -Not -Match "Unable to download OZOLogger|Gallery can be reached"
            Test-Path -LiteralPath (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1") | Should -BeFalse
            $script:ExitCode | Should -Be 1 -Because "deployment tools should notice that OZOLogger wasn't installed (D14)"
        }
        It "M14b exits 1 when the NuGet provider can't be installed on a machine whose provider is already current (D14)" {
            New-OZOFakeMachine -Registered $true -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            $global:OZOFake.NuGetVersion = $null
            $global:OZOFake.NuGetInstallFails = $true
            Invoke-OZOSut
            $global:OZOFake.Registered | Should -BeTrue
            @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 -and $_.Payload -match "Unable to install the NuGet package provider" }).Count | Should -Be 1
            $script:ExitCode | Should -Be 1
        }
    }

    Context "The log channel: enabled, 20 MB, never shrunk (D7)" {
        It "C1 a fresh install enables the channel at 20 MB" {
            New-OZOFakeMachine
            Invoke-OZOSut
            $global:OZOFake.ChannelEnabled | Should -BeTrue
            $global:OZOFake.ChannelSize | Should -Be 20971520
            @($global:OZOFake.Wevtutil | Where-Object { $_.Verb -eq "sl" })[0].Arguments | Should -Be @("sl", "One Zero One/Operational", "/e:true", "/ms:20971520")
            $script:ExitCode | Should -Be 0
        }
        It "C2 a current install with a 1 MB log grows it to 20 MB, without a warning" {
            New-OZOFakeMachine -Registered $true -ChannelSize 1052672
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "sl"
            $global:OZOFake.ChannelSize | Should -Be 20971520
            (Get-OZOEventText) -join "`n" | Should -Not -Match "was disabled"
            $script:ExitCode | Should -Be 0
        }
        It "C3 a current install with its channel disabled enables it again, with a warning" {
            New-OZOFakeMachine -Registered $true -ChannelEnabled $false -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "sl"
            $global:OZOFake.ChannelEnabled | Should -BeTrue
            @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 -and $_.Payload -match "One Zero One/Operational was disabled, so this script enabled it again" }).Count | Should -Be 1
            $script:ExitCode | Should -Be 0
        }
        It "C3b logs the disabled-channel warning only once the channel is enabled, since a disabled channel drops it (I6)" {
            New-OZOFakeMachine -Registered $true -ChannelEnabled $false -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut
            $Warning = @($global:OZOFake.Events | Where-Object { $_.Id -eq 1001 -and $_.Payload -match "was disabled" })
            $Warning.Count | Should -Be 1
            $Warning[0].Provider | Should -Be "One Zero One"
            $Warning[0].ChannelEnabled | Should -BeTrue
            $script:ExitCode | Should -Be 0
        }
        It "C3c logs no disabled-channel warning when wevtutil sl fails, only the error" {
            New-OZOFakeMachine -Registered $true -ChannelEnabled $false -ChannelSize 20971520
            Set-OZOInstalledFile -Payload $script:Payload
            Set-OZOWevtutilExit -Verb "sl" -ExitCode 5
            Invoke-OZOSut
            @($global:OZOFake.Events | Where-Object { $_.Payload -match "was disabled" }).Count | Should -Be 0
            @($global:OZOFake.Events | Where-Object { $_.Id -eq 1002 -and $_.Payload -match "wevtutil sl failed" }).Count | Should -Be 1
            $script:ExitCode | Should -Be 1
        }
        It "C4 a current install with a larger size an administrator set is left alone" {
            New-OZOFakeMachine -Registered $true -ChannelSize 104857600
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            $global:OZOFake.ChannelSize | Should -Be 104857600
            $script:ExitCode | Should -Be 0
        }
        It "C5 an update keeps a larger size an administrator set, which um would otherwise reset" {
            New-OZOFakeMachine -Registered $true -ChannelSize 104857600
            Set-OZOInstalledFile -Payload $script:Payload -DllDiffers
            Invoke-OZOSut
            Get-OZOVerbList | Should -Be "um,im,sl"
            $global:OZOFake.ChannelSize | Should -Be 104857600
            $global:OZOFake.ChannelEnabled | Should -BeTrue
            $script:ExitCode | Should -Be 0
        }
        It "C6 an update of a 1 MB install sets 20 MB" {
            New-OZOFakeMachine -Registered $true -ChannelSize 1052672
            Set-OZOInstalledFile -Payload $script:Payload -ManifestDiffers
            Invoke-OZOSut
            $global:OZOFake.ChannelSize | Should -Be 20971520
            $script:ExitCode | Should -Be 0
        }
        It "C7 exits 1 when the channel can't be enabled on a current install" {
            New-OZOFakeMachine -Registered $true -ChannelEnabled $false
            Set-OZOInstalledFile -Payload $script:Payload
            Set-OZOWevtutilExit -Verb "sl" -ExitCode 5
            Invoke-OZOSut
            (Get-OZOEventText) -join "`n" | Should -Match "wevtutil sl failed with exit code 5"
            $script:ExitCode | Should -Be 1
        }
        It "C8 -WhatIf on a current install with a disabled 1 MB channel changes nothing" {
            New-OZOFakeMachine -Registered $true -ChannelEnabled $false
            Set-OZOInstalledFile -Payload $script:Payload
            Invoke-OZOSut -PassWhatIf
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            $global:OZOFake.ChannelEnabled | Should -BeFalse
            $script:ExitCode | Should -Be 0
        }
    }

    Context "32-bit PowerShell on 64-bit Windows (D7)" {
        BeforeEach {
            Mock Test-OZOWow64Process { $true }
            Mock Invoke-OZOProcess { $global:OZOFake.Relaunch = [PSCustomObject]@{ FilePath = $FilePath; Arguments = $Arguments; Marker = [Environment]::GetEnvironmentVariable("OZO_WEL_RELAUNCHED", "Process") }; return $global:OZOFake.RelaunchExit }
        }
        It "R1 relaunches in 64-bit Windows PowerShell through Sysnative, does nothing itself, and passes on exit code <Code>" -ForEach @(@{ Code = 0 }, @{ Code = 1 }, @{ Code = 3010 }) {
            New-OZOFakeMachine
            $global:OZOFake.RelaunchExit = $Code
            Invoke-OZOSut
            $global:OZOFake.Relaunch.FilePath | Should -BeLike "*\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
            $global:OZOFake.Relaunch.Arguments | Should -BeLike ('*-File "' + $script:Sut + '"*')
            $global:OZOFake.Relaunch.Marker | Should -Be "1"
            [Environment]::GetEnvironmentVariable("OZO_WEL_RELAUNCHED", "Process") | Should -BeNullOrEmpty -Because "the marker is removed again"
            Should -Invoke Get-CimInstance -Times 0 -Exactly
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            (Get-OZOEventText) -join "`n" | Should -Match "relaunching in 64-bit Windows PowerShell"
            $script:ExitCode | Should -Be $Code
        }
        It "R2 passes on -Remove and -WhatIf" {
            New-OZOFakeMachine
            $global:OZOFake.RelaunchExit = 0
            Invoke-OZOSut -Remove -PassWhatIf
            $global:OZOFake.Relaunch.Arguments | Should -Match ' -Remove( |$)'
            $global:OZOFake.Relaunch.Arguments | Should -Match ' -WhatIf( |$)'
        }
        It "R3 doesn't pass on switches that weren't given" {
            New-OZOFakeMachine
            $global:OZOFake.RelaunchExit = 0
            Invoke-OZOSut
            $global:OZOFake.Relaunch.Arguments | Should -Not -Match '-Remove|-WhatIf|-Confirm'
        }
        It "R4 refuses to relaunch again from a relaunched process, and exits 1" {
            New-OZOFakeMachine
            [Environment]::SetEnvironmentVariable("OZO_WEL_RELAUNCHED", "1", "Process")
            Try {
                Invoke-OZOSut
            } Finally {
                [Environment]::SetEnvironmentVariable("OZO_WEL_RELAUNCHED", $null, "Process")
            }
            Should -Invoke Invoke-OZOProcess -Times 0 -Exactly
            (Get-OZOEventText) -join "`n" | Should -Match "Still running in 32-bit PowerShell after relaunching"
            $script:ExitCode | Should -Be 1
        }
        It "R5 exits 1 with a clear message when 64-bit Windows PowerShell can't be started" {
            New-OZOFakeMachine
            Mock Invoke-OZOProcess { throw [System.ComponentModel.Win32Exception]::new(2) }
            Invoke-OZOSut
            (Get-OZOEventText) -join "`n" | Should -Match "Unable to start .*Sysnative.*run this script from 64-bit Windows PowerShell"
            [Environment]::GetEnvironmentVariable("OZO_WEL_RELAUNCHED", "Process") | Should -BeNullOrEmpty
            $script:ExitCode | Should -Be 1
        }
    }

    Context "Session state (SF1, SF2, MF6)" {
        It "G1 leaves no global variables behind" {
            New-OZOFakeMachine
            $Before = @(Get-Variable -Scope Global | ForEach-Object { $_.Name })
            Invoke-OZOSut
            @(Get-Variable -Scope Global | ForEach-Object { $_.Name } | Where-Object { $Before -notcontains $_ -and $_ -ne "LASTEXITCODE" }) | Should -BeNullOrEmpty
        }
        It "G2 a failed run in the same session doesn't act on the previous run's configuration, even outside a try" {
            New-OZOFakeMachine
            Invoke-OZOSut
            $global:OZOFake.Wevtutil.Clear()
            $global:OZOFake.Registered = $false
            $global:OZOFake.Architecture = @("throw")
            Invoke-OZOSut -OutsideTry
            $global:OZOFake.Wevtutil.Count | Should -Be 0
            $script:ExitCode | Should -Be 1
        }
    }
}
