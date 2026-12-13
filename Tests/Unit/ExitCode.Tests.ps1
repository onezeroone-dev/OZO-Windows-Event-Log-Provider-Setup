# Exit-code tests: run a stubbed copy of the script with a real "powershell.exe -File", as operators and automation do.
# Pester runs every test inside a try, which hides what a caller without one sees, so exit codes are checked from a child process.
# The stubs replace every command that reads or changes the machine, and refuse any path outside this test's TestDrive folder.
# ScriptPath lets the same tests run against another version of the script, for example version 1.0.1.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSReviewUnusedParameter", "ScriptPath", Justification = "Pester container data; read in BeforeAll.")]
Param (
    [Parameter(Mandatory = $false)][String] $ScriptPath = ""
)

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    $script:Target = $script:OZOScriptPath
    If ([String]::IsNullOrEmpty($ScriptPath) -eq $false) { $script:Target = $ScriptPath }
    # The stubs, inserted just before "# MAIN"; they are script-scope functions, so they win over cmdlets and over the script's own functions defined above them
    $script:Stub = @'
# --- TEST STUBS (Tests\Unit\ExitCode.Tests.ps1): every command that reads or changes the machine is replaced ---
If ([String]::IsNullOrEmpty($env:OZO_TEST_ROOT) -or $env:OZO_TEST_ROOT.StartsWith([System.IO.Path]::GetTempPath(), [System.StringComparison]::OrdinalIgnoreCase) -eq $false) { [Console]::WriteLine("STUB GUARD: OZO_TEST_ROOT isn't under TEMP"); exit 99 }
$env:ProgramFiles = Join-Path -Path $env:OZO_TEST_ROOT -ChildPath "pf"
Function Assert-OZOStubPath { Param ([String] $Path) If ([System.IO.Path]::GetFullPath($Path).StartsWith($env:OZO_TEST_ROOT, [System.StringComparison]::OrdinalIgnoreCase) -eq $false) { throw ("STUB GUARD: refusing " + $Path) } }
Function Get-CimInstance { Param ($ClassName, $ErrorAction) If ($env:OZO_ARCH -eq "throw") { throw "Fake CIM failure." }; $env:OZO_ARCH -split "," | ForEach-Object { [PSCustomObject]@{ Architecture = [UInt16]$_ } } }
Function Get-WinEvent { Param ($ListProvider, $ListLog, $ErrorAction) If ($env:OZO_REG -ne "1") { throw "Fake: not registered." }; If ($null -ne $ListLog) { return [PSCustomObject]@{ IsEnabled = $true; MaximumSizeInBytes = 20971520 } }; return "One Zero One" }
Function New-WinEvent { Param ($ProviderName, $Id, $Payload, $ErrorAction) [Console]::WriteLine("EVENT " + $Id + " " + ($Payload -join " | ")) }
Function Start-Process { Param ($FilePath, $ArgumentList, [Switch] $NoNewWindow, [Switch] $Wait) [Console]::WriteLine("WEVTUTIL " + $ArgumentList) }
Function Invoke-OZOWevtutil { [CmdletBinding(SupportsShouldProcess = $true)] Param ($Path, $ArgumentList, $Target) [Console]::WriteLine("WEVTUTIL " + ($ArgumentList -join " ")); If ($ArgumentList[0] -eq $env:OZO_WEVT_FAIL) { return 5 }; return 0 }
Function Get-OZOProgramFilesPath { Join-Path -Path $env:OZO_TEST_ROOT -ChildPath "pf" }
Function Get-OZOWevtutilPath { Join-Path -Path $env:OZO_TEST_ROOT -ChildPath "wevtutil.exe" }
Function Write-OZOProviderFile { [CmdletBinding(SupportsShouldProcess = $true)] Param ($LiteralPath, [Byte[]] $Bytes) Assert-OZOStubPath $LiteralPath; If ($PSCmdlet.ShouldProcess($LiteralPath, "Write file")) { [System.IO.File]::WriteAllBytes($LiteralPath, $Bytes) } }
Function Move-OZOItem { [CmdletBinding(SupportsShouldProcess = $true)] Param ($LiteralPath, $Destination) Assert-OZOStubPath $LiteralPath; Assert-OZOStubPath $Destination; If ($PSCmdlet.ShouldProcess($LiteralPath, "Move")) { If (Test-Path -LiteralPath $LiteralPath -PathType Container) { [System.IO.Directory]::Move($LiteralPath, $Destination) } Else { [System.IO.File]::Move($LiteralPath, $Destination) } } }
Function Remove-OZOItem { [CmdletBinding(SupportsShouldProcess = $true)] Param ($LiteralPath) Assert-OZOStubPath $LiteralPath; If ((Test-Path -LiteralPath $LiteralPath) -and $PSCmdlet.ShouldProcess($LiteralPath, "Delete")) { Remove-Item -LiteralPath $LiteralPath -Recurse -Force -Confirm:$false -ErrorAction Stop } }
Function New-OZOFolder { [CmdletBinding(SupportsShouldProcess = $true)] Param ($LiteralPath) Assert-OZOStubPath $LiteralPath; If ((Test-Path -LiteralPath $LiteralPath -PathType Container) -eq $false -and $PSCmdlet.ShouldProcess($LiteralPath, "Create folder")) { $null = New-Item -ItemType Directory -Path $LiteralPath -Force -Confirm:$false -ErrorAction Stop } }
Function Get-Module { Param ($Name, [Switch] $ListAvailable, $ErrorAction) }
Function Save-Module { [CmdletBinding(SupportsShouldProcess = $true)] Param ($Name, $RequiredVersion, $Repository, $Path, [Switch] $Force) If ($env:OZO_GALLERY -eq "offline") { throw "Fake: the Gallery can't be reached." }; Assert-OZOStubPath $Path; $Folder = Join-Path -Path (Join-Path -Path $Path -ChildPath $Name) -ChildPath ([String]$RequiredVersion); $null = New-Item -ItemType Directory -Path $Folder -Force; ForEach ($File in @(($Name + ".psd1"), ($Name + ".psm1"))) { [System.IO.File]::WriteAllBytes((Join-Path -Path $Folder -ChildPath $File), [System.IO.File]::ReadAllBytes((Join-Path -Path $env:OZO_FIXTURE -ChildPath $File))) }; If ([String]::IsNullOrEmpty($env:OZO_TAMPER) -eq $false) { [System.IO.File]::AppendAllText((Join-Path -Path $Folder -ChildPath $env:OZO_TAMPER), "`r`n# not the published bytes`r`n") } }
Function Get-AuthenticodeSignature { Param ($LiteralPath) $Thumbprint = "19427FB7C35C0984D42122170FA173B9242D529D"; If ($env:OZO_SIGNER -eq "bad") { $Thumbprint = "0000000000000000000000000000000000000000" }; [PSCustomObject]@{ Status = "Valid"; SignatureType = "Authenticode"; SignerCertificate = [PSCustomObject]@{ Thumbprint = $Thumbprint }; TimeStamperCertificate = [PSCustomObject]@{ Thumbprint = "TS" } } }
Function Get-PackageProvider { Param ($Name, [Switch] $ListAvailable, $ErrorAction) If ($env:OZO_NUGET -ne "missing" -and $env:OZO_NUGET -ne "fail") { [PSCustomObject]@{ Name = "NuGet"; Version = "2.8.5.208" } } }
Function Install-PackageProvider { [CmdletBinding(SupportsShouldProcess = $true)] Param ($Name, $MinimumVersion, [Switch] $Force, $Scope) [Console]::WriteLine("NUGET Install-PackageProvider " + $Name + " " + $MinimumVersion + " " + $Scope); If ($env:OZO_NUGET -eq "fail") { throw "Fake: unable to download the NuGet provider." } }
Function Wait-OZOFileRelease { Param ($Seconds) [Console]::WriteLine("WAIT " + $Seconds) }
Function Update-Module { Param ($Name, $ErrorAction) [Console]::WriteLine("MODULE Update-Module " + $Name) }
Function Install-Module { Param ($Name, $ErrorAction) [Console]::WriteLine("MODULE Install-Module " + $Name) }
If ($env:OZO_ACTION_THROWS -eq "1") { Function Get-OZOProviderAction { throw [System.InvalidOperationException]::new("Fake unexpected failure.") } }
# --- END TEST STUBS ---
'@
    $script:Copy = New-OZOSandboxCopy -Path $script:Target -Stub $script:Stub
    $script:PowerShell64 = Join-Path -Path $PSHOME -ChildPath "powershell.exe"
    $script:PowerShell32 = Join-Path -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::SystemX86)) -ChildPath "WindowsPowerShell\v1.0\powershell.exe"

    Function Invoke-OZOChild {
        # Runs the stubbed copy with "powershell.exe -File" and the given fake machine; sets $script:Out and $script:Code
        Param (
            [String[]] $Argument = @(),
            [Hashtable] $Machine = @{},
            [String] $PowerShell = $script:PowerShell64,
            [Switch] $LoggerInstalled,
            [Switch] $ProviderFolderLeftover
        )
        $Root = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("child-" + [Guid]::NewGuid().ToString("N"))
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $Root -ChildPath "pf")
        $script:Root = $Root
        # Determine if the provider's folder should be there without a registered provider, as an earlier -Remove that couldn't delete it leaves it
        If ($ProviderFolderLeftover) {
            $Folder = Join-Path -Path $Root -ChildPath "pf\One Zero One\OZO-Windows-Event-Log-Provider"
            $null = New-Item -ItemType Directory -Path $Folder -Force
            [System.IO.File]::WriteAllText((Join-Path -Path $Folder -ChildPath "ozo-messages.dll"), "leftover")
        }
        # Determine if OZOLogger 1.2.1 should already be installed for all users: the genuine fixture files, so the real hash check runs
        If ($LoggerInstalled) {
            $Module = Join-Path -Path $Root -ChildPath "pf\WindowsPowerShell\Modules\OZOLogger\1.2.1"
            $null = New-Item -ItemType Directory -Path $Module -Force
            ForEach ($File in @("OZOLogger.psd1", "OZOLogger.psm1")) { [System.IO.File]::WriteAllBytes((Join-Path -Path $Module -ChildPath $File), [System.IO.File]::ReadAllBytes((Join-Path -Path $script:OZOLoggerFixture -ChildPath $File))) }
        }
        $Variables = @{ OZO_TEST_ROOT = $Root; OZO_ARCH = "9"; OZO_REG = "0"; OZO_WEVT_FAIL = ""; OZO_GALLERY = ""; OZO_SIGNER = ""; OZO_ACTION_THROWS = ""; OZO_FIXTURE = $script:OZOLoggerFixture; OZO_TAMPER = ""; OZO_NUGET = "" }
        ForEach ($Key in $Machine.Keys) { $Variables[$Key] = $Machine[$Key] }
        Try {
            ForEach ($Key in $Variables.Keys) { [Environment]::SetEnvironmentVariable($Key, $Variables[$Key], "Process") }
            $script:Out = (@(& $PowerShell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:Copy @Argument 2>&1) | ForEach-Object { [String]$_ }) -join "`n"
            $script:Code = $LASTEXITCODE
        } Finally {
            ForEach ($Key in $Variables.Keys) { [Environment]::SetEnvironmentVariable($Key, $null, "Process") }
        }
    }
}

Describe "Exit codes from powershell.exe -File (MF6)" {
    It "E1 a fresh install exits 0" {
        Invoke-OZOChild
        $script:Out | Should -Match "WEVTUTIL im "
        $script:Out | Should -Match "Thank you for installing"
        $script:Code | Should -Be 0
    }
    It "E2 ARM64 exits 1 (D2)" {
        Invoke-OZOChild -Machine @{ OZO_ARCH = "12" }
        $script:Out | Should -Match "12 \(ARM64\) is not supported"
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Code | Should -Be 1
    }
    It "E3 a processor probe that fails exits 1" {
        Invoke-OZOChild -Machine @{ OZO_ARCH = "throw" }
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Code | Should -Be 1
    }
    It "E4 a two-socket x64 server installs and exits 0 (MF7)" {
        Invoke-OZOChild -Machine @{ OZO_ARCH = "9,9" }
        $script:Out | Should -Match "WEVTUTIL im "
        $script:Code | Should -Be 0
    }
    It "E5 a failed wevtutil im exits 1 (MF4)" {
        Invoke-OZOChild -Machine @{ OZO_WEVT_FAIL = "im" }
        $script:Out | Should -Match "wevtutil im failed with exit code 5"
        $script:Code | Should -Be 1
    }
    It "E6 -Remove without a provider exits 0 and changes nothing (MF2)" {
        Invoke-OZOChild -Argument @("-Remove")
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Out | Should -Match "nothing to remove"
        $script:Code | Should -Be 0
    }
    It "E7 an unexpected exception exits 1, not 0" {
        Invoke-OZOChild -Machine @{ OZO_ACTION_THROWS = "1" }
        $script:Out | Should -Match "Unexpected error: Fake unexpected failure"
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Code | Should -Be 1
    }
    It "E8 an unreachable Gallery warns and exits 0 (D6)" {
        Invoke-OZOChild -Machine @{ OZO_GALLERY = "offline" }
        $script:Out | Should -Match "EVENT 1001 .*Unable to download OZOLogger 1\.2\.1"
        $script:Code | Should -Be 0
    }
    It "E9 a download signed by another certificate exits 1 (M1, D6)" {
        Invoke-OZOChild -Machine @{ OZO_SIGNER = "bad" }
        $script:Out | Should -Match "failed the signature check"
        Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath "pf\WindowsPowerShell\Modules\OZOLogger\1.2.1") | Should -BeFalse
        $script:Code | Should -Be 1
    }
    It "E11 a download validly signed by the Sectigo certificate whose module file isn't the published 1.2.1 file exits 1 (N1)" {
        # OZO_SIGNER stays empty, so the stubbed Get-AuthenticodeSignature reports Valid, timestamped and the Sectigo thumbprint for the tampered file
        Invoke-OZOChild -Machine @{ OZO_TAMPER = "OZOLogger.psm1" }
        $script:Out | Should -Match "OZOLogger\.psm1: Signed by 19427FB7C35C0984D42122170FA173B9242D529D; SHA256 [0-9A-F]{64} differs from the pinned hash"
        Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath "pf\WindowsPowerShell\Modules\OZOLogger\1.2.1") | Should -BeFalse
        $script:Code | Should -Be 1
    }
    It "E10 -WhatIf on a fresh machine exits 0 and changes nothing (MF3)" {
        Invoke-OZOChild -Argument @("-WhatIf")
        # Version 1.0.1 also called no wevtutil here, but only because it crashed first on the folder -WhatIf hadn't created
        $script:Out | Should -Not -Match "Exception|Could not find a part of the path"
        $script:Out | Should -Not -Match "WEVTUTIL"
        Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath "pf\One Zero One") | Should -BeFalse
        Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath "pf\WindowsPowerShell") | Should -BeFalse
        $script:Code | Should -Be 0
    }
    It "E12 -WhatIf with OZOLogger 1.2.1 already installed checks it and exits 0 (I5)" {
        # Get-FileHash isn't stubbed: 5.1's real one returns nothing under powershell.exe -File -WhatIf, which made this exit 1
        Invoke-OZOChild -Argument @("-WhatIf") -LoggerInstalled
        $script:Out | Should -Not -Match "Unexpected error|Exception"
        $script:Out | Should -Match "OZOLogger 1\.2\.1 is installed and its signatures are valid"
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Code | Should -Be 0
    }
    It "E13 a NuGet provider that can't be installed warns, naming the command to run, and exits 1 after registering the event log provider (SF9, D14)" {
        Invoke-OZOChild -Machine @{ OZO_NUGET = "fail" }
        $script:Out | Should -Match "WEVTUTIL im "
        $script:Out | Should -Match "NUGET Install-PackageProvider NuGet 2\.8\.5\.201 AllUsers"
        $script:Out | Should -Match "EVENT 1001 .*Unable to install the NuGet package provider.*Install-PackageProvider -Name NuGet -MinimumVersion 2\.8\.5\.201 -Force -Scope AllUsers"
        $script:Out | Should -Not -Match "Unable to download OZOLogger"
        # The provider is registered first, then the NuGet provider is tried
        $script:Out.IndexOf("WEVTUTIL im ") | Should -BeLessThan $script:Out.IndexOf("NUGET Install-PackageProvider")
        $script:Code | Should -Be 1
    }
    It "E15 -Remove without a provider but with its folder left over deletes the folder and exits 0 (D14)" {
        Invoke-OZOChild -Argument @("-Remove") -ProviderFolderLeftover
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Out | Should -Match "Removed the leftover provider folder"
        Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath "pf\One Zero One") | Should -BeFalse
        $script:Code | Should -Be 0
    }
    It "E14 a missing NuGet provider is installed, then OZOLogger, and the run exits 0 (SF9)" {
        Invoke-OZOChild -Machine @{ OZO_NUGET = "missing" }
        $script:Out | Should -Match "NUGET Install-PackageProvider NuGet 2\.8\.5\.201 AllUsers"
        $script:Out | Should -Match "Installed OZOLogger 1\.2\.1 for all users"
        $script:Code | Should -Be 0
    }
}

Describe "From 32-bit Windows PowerShell on 64-bit Windows (D7)" {
    BeforeAll {
        $script:Has32 = [Environment]::Is64BitOperatingSystem -and (Test-Path -LiteralPath $script:PowerShell32 -PathType Leaf)
    }
    It "W64a relaunches in 64-bit Windows PowerShell, which installs, and exits 0" {
        If (-not $script:Has32) { Set-ItResult -Skipped -Because "this machine has no 32-bit Windows PowerShell" }
        Invoke-OZOChild -PowerShell $script:PowerShell32
        $script:Out | Should -Match "relaunching in 64-bit Windows PowerShell"
        $script:Out | Should -Match "WEVTUTIL im "
        $script:Out | Should -Match "finished with exit code 0"
        $script:Code | Should -Be 0
    }
    It "W64b passes on the 64-bit child's exit code 1" {
        If (-not $script:Has32) { Set-ItResult -Skipped -Because "this machine has no 32-bit Windows PowerShell" }
        Invoke-OZOChild -PowerShell $script:PowerShell32 -Machine @{ OZO_WEVT_FAIL = "im" }
        $script:Out | Should -Match "wevtutil im failed with exit code 5"
        $script:Code | Should -Be 1
    }
    It "W64c passes on -Remove" {
        If (-not $script:Has32) { Set-ItResult -Skipped -Because "this machine has no 32-bit Windows PowerShell" }
        Invoke-OZOChild -PowerShell $script:PowerShell32 -Argument @("-Remove")
        $script:Out | Should -Match "relaunching in 64-bit Windows PowerShell"
        $script:Out | Should -Match "nothing to remove"
        $script:Out | Should -Not -Match "WEVTUTIL"
        $script:Code | Should -Be 0
    }
}
