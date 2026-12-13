# Function tests: the script's functions, loaded from the real file by AST, tested one at a time.
# The file wrappers write only inside TestDrive here; commands that reach the machine (wevtutil, the event log, PowerShellGet) are mocked.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake machine lives in one global so that mock bodies can reach it; inside a mock, $script: can mean the script under test (powershell-pitfalls.md).')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build fake state in memory and in TestDrive; they have no -WhatIf to honour.')]
Param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    Import-Module -Name PowerShellGet -ErrorAction Stop
    $script:Payload = Get-OZOPayload -Path $script:OZOScriptPath
    . (Get-OZOFunctionScriptBlock -Path $script:OZOScriptPath)

    Function New-OZOTestConfiguration {
        # A configuration like Get-OZOProviderConfiguration's, with every path inside TestDrive
        $Root = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("cfg-" + [Guid]::NewGuid().ToString("N"))
        $Folder = Join-Path -Path $Root -ChildPath "One Zero One\OZO-Windows-Event-Log-Provider"
        return [PSCustomObject]@{
            ProviderName        = "One Zero One"
            ChannelNames        = @("Operational")
            LogMinimumSizeBytes = [Int64]20971520
            DllBase64           = $script:Payload.dllx64Base64
            ManifestBase64      = $script:Payload.manifestBase64
            FolderPath          = $Folder
            DllPath             = (Join-Path -Path $Folder -ChildPath "ozo-messages.dll")
            ManifestPath        = (Join-Path -Path $Folder -ChildPath "ozo-messages.man")
            WevtutilPath        = (Join-Path -Path $Root -ChildPath "fake-wevtutil.exe")
            ModuleName          = "OZOLogger"
            ModuleVersion       = "1.2.1"
            ModuleThumbprint    = @("19427FB7C35C0984D42122170FA173B9242D529D")
            ModuleFileHash      = $script:OZOLoggerHash.Clone()
            ModuleRoot          = (Join-Path -Path $Root -ChildPath "WindowsPowerShell\Modules")
            NuGetMinimumVersion = "2.8.5.201"
        }
    }
}

AfterAll {
    Remove-Variable -Name OZOFake -Scope Global -ErrorAction SilentlyContinue
}

Describe "Get-OZOProviderAction (MF2, C5)" {
    It "decides <Expected> when -Remove is <Remove>, the provider exists is <Exists> and the files changed is <Changed>" -ForEach @(
        @{ Remove = $false; Exists = $false; Changed = $false; Expected = "Install" },
        @{ Remove = $false; Exists = $false; Changed = $true;  Expected = "Install" },
        @{ Remove = $false; Exists = $true;  Changed = $false; Expected = "Skip" },
        @{ Remove = $false; Exists = $true;  Changed = $true;  Expected = "Update" },
        @{ Remove = $true;  Exists = $true;  Changed = $false; Expected = "Remove" },
        @{ Remove = $true;  Exists = $true;  Changed = $true;  Expected = "Remove" },
        @{ Remove = $true;  Exists = $false; Changed = $false; Expected = "NothingToRemove" },
        @{ Remove = $true;  Exists = $false; Changed = $true;  Expected = "NothingToRemove" }
    ) {
        Get-OZOProviderAction -ProviderExists $Exists -FilesChanged $Changed -Remove $Remove | Should -BeExactly $Expected
    }
}

Describe "Test-OZOFileCurrent (MF1, D8)" {
    BeforeAll {
        Mock New-WinEvent { }
    }
    It "is false when the file is missing" {
        Test-OZOFileCurrent -LiteralPath (Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "missing.dll") -Base64 "QUJD" -Kind "DLL" | Should -BeFalse
    }
    It "is true when the file is byte-for-byte the payload" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "same.dll"
        [System.IO.File]::WriteAllBytes($Path, [System.Convert]::FromBase64String($script:Payload.dllx64Base64))
        Test-OZOFileCurrent -LiteralPath $Path -Base64 $script:Payload.dllx64Base64 -Kind "DLL" | Should -BeTrue
    }
    It "is false when one byte differs" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "one-byte.dll"
        $Bytes = [System.Convert]::FromBase64String($script:Payload.dllx64Base64)
        $Bytes[1000] = $Bytes[1000] -bxor 1
        [System.IO.File]::WriteAllBytes($Path, $Bytes)
        Test-OZOFileCurrent -LiteralPath $Path -Base64 $script:Payload.dllx64Base64 -Kind "DLL" | Should -BeFalse
    }
    It "is false when the base64 differs only in letter case, which Compare-Object would call equal" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "case.dll"
        [System.IO.File]::WriteAllBytes($Path, [System.Convert]::FromBase64String("qujd"))
        Test-OZOFileCurrent -LiteralPath $Path -Base64 "QUJD" -Kind "DLL" | Should -BeFalse
    }
    It "is false for the UTF-16 manifest that version 1.0.1 wrote, so that install is updated once" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "old.man"
        $script:Payload.manifestXML | Out-File -LiteralPath $Path
        Test-OZOFileCurrent -LiteralPath $Path -Base64 $script:Payload.manifestBase64 -Kind "Manifest" | Should -BeFalse
    }
    It "is true for the manifest written from the payload" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "new.man"
        [System.IO.File]::WriteAllBytes($Path, [System.Convert]::FromBase64String($script:Payload.manifestBase64))
        Test-OZOFileCurrent -LiteralPath $Path -Base64 $script:Payload.manifestBase64 -Kind "Manifest" | Should -BeTrue
    }
}

Describe "Get-OZOProcessorArchitecture (MF7)" {
    It "returns <Expected> for processors reporting <Label>" -ForEach @(
        @{ Label = "0"; Architecture = @(0); Expected = 0 },
        @{ Label = "9"; Architecture = @(9); Expected = 9 },
        @{ Label = "12"; Architecture = @(12); Expected = 12 },
        @{ Label = "9 and 9 (two sockets)"; Architecture = @(9, 9); Expected = 9 },
        @{ Label = "9 and 0 (mixed)"; Architecture = @(9, 0); Expected = -1 },
        @{ Label = "nothing"; Architecture = @(); Expected = -1 }
    ) {
        $script:Arch = $Architecture
        Mock Get-CimInstance { $script:Arch | ForEach-Object { [PSCustomObject]@{ Architecture = [UInt16]$_ } } }
        Get-OZOProcessorArchitecture | Should -Be $Expected
    }
    It "throws when the processors can't be read" {
        Mock Get-CimInstance { throw [System.Exception]::new("Fake CIM failure.") }
        { Get-OZOProcessorArchitecture } | Should -Throw "*Fake CIM failure*"
    }
}

Describe "Get-OZOProviderConfiguration (D2, L2)" {
    BeforeEach {
        $script:SavedWindir = $env:windir
        $script:SavedProgramFiles = $env:ProgramFiles
    }
    AfterEach {
        $env:windir = $script:SavedWindir
        $env:ProgramFiles = $script:SavedProgramFiles
    }
    It "chooses the <Name> DLL for architecture <Architecture>" -ForEach @(
        @{ Architecture = 0; Name = "x86"; Key = "dllx86Base64" },
        @{ Architecture = 9; Name = "x64"; Key = "dllx64Base64" }
    ) {
        $script:Arch = $Architecture
        Mock Get-CimInstance { [PSCustomObject]@{ Architecture = [UInt16]$script:Arch } }
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $script:Payload.dllx86Base64 -Dllx64Base64 $script:Payload.dllx64Base64 -ManifestBase64 $script:Payload.manifestBase64
        $Configuration.DllBase64 | Should -BeExactly $script:Payload[$Key]
        $Configuration.ProcessorArchitectureName | Should -Be $Name
    }
    It "has no DLL for ARM64, and names it" {
        Mock Get-CimInstance { [PSCustomObject]@{ Architecture = [UInt16]12 } }
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $script:Payload.dllx86Base64 -Dllx64Base64 $script:Payload.dllx64Base64 -ManifestBase64 $script:Payload.manifestBase64
        $Configuration.DllBase64 | Should -BeNullOrEmpty
        $Configuration.ProcessorArchitectureName | Should -Be "ARM64"
    }
    It "finds wevtutil and Program Files from Windows, not from the windir and ProgramFiles environment variables (L2)" {
        Mock Get-CimInstance { [PSCustomObject]@{ Architecture = [UInt16]9 } }
        $env:windir = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "planted-windir"
        $env:ProgramFiles = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "planted-pf"
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $script:Payload.dllx86Base64 -Dllx64Base64 $script:Payload.dllx64Base64 -ManifestBase64 $script:Payload.manifestBase64
        $Configuration.WevtutilPath | Should -Be (Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "wevtutil.exe")
        $Configuration.FolderPath | Should -Be (Join-Path -Path ([Environment]::GetFolderPath("ProgramFiles")) -ChildPath "One Zero One\OZO-Windows-Event-Log-Provider")
        $Configuration.ModuleRoot | Should -Be (Join-Path -Path ([Environment]::GetFolderPath("ProgramFiles")) -ChildPath "WindowsPowerShell\Modules")
        $Configuration.FolderPath | Should -Not -BeLike "*planted*"
    }
    It "pins OZOLogger 1.2.1 to the Sectigo certificate, and the log to at least 20 MB (D6, D7)" {
        Mock Get-CimInstance { [PSCustomObject]@{ Architecture = [UInt16]9 } }
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $script:Payload.dllx86Base64 -Dllx64Base64 $script:Payload.dllx64Base64 -ManifestBase64 $script:Payload.manifestBase64
        $Configuration.ModuleName | Should -BeExactly "OZOLogger"
        $Configuration.ModuleVersion | Should -BeExactly "1.2.1"
        @($Configuration.ModuleThumbprint) | Should -Be @("19427FB7C35C0984D42122170FA173B9242D529D")
        $Configuration.LogMinimumSizeBytes | Should -Be 20971520
        $Configuration.ProviderName | Should -BeExactly "One Zero One"
        @($Configuration.ChannelNames) | Should -Be @("Operational")
    }
    It "pins the SHA256 of each OZOLogger 1.2.1 code file, exactly the published Gallery files (N1)" {
        Mock Get-CimInstance { [PSCustomObject]@{ Architecture = [UInt16]9 } }
        $Configuration = Get-OZOProviderConfiguration -Dllx86Base64 $script:Payload.dllx86Base64 -Dllx64Base64 $script:Payload.dllx64Base64 -ManifestBase64 $script:Payload.manifestBase64
        @($Configuration.ModuleFileHash.Keys | Sort-Object) | Should -Be @("OZOLogger.psd1", "OZOLogger.psm1")
        $Configuration.ModuleFileHash["OZOLogger.psd1"] | Should -BeExactly "EB0C138DE76D648D25A1AACAEB1E4521E7EDC2D28D4BFBB5B7C3D5E5941CA057"
        $Configuration.ModuleFileHash["OZOLogger.psm1"] | Should -BeExactly "3EA724C7CE3CE770C74A2AF18B56BD3F85194AA46B7998A918A0CF1895A72B79"
    }
    It "has test fixtures whose bytes match the pinned hashes, so Git hasn't changed them (N1)" {
        ForEach ($Name in @("OZOLogger.psd1", "OZOLogger.psm1")) {
            (Get-FileHash -LiteralPath (Join-Path -Path $script:OZOLoggerFixture -ChildPath $Name) -Algorithm SHA256).Hash | Should -BeExactly $script:OZOLoggerHash[$Name]
        }
    }
}

Describe "Get-OZORelaunchArgument (D7)" {
    It "runs the script by its quoted path, with no switches when none were given" {
        Get-OZORelaunchArgument -ScriptPath "C:\Some Folder\ozo.ps1" -BoundParameters @{} -HostArgument @("powershell.exe") | Should -BeExactly '-NoProfile -ExecutionPolicy Bypass -File "C:\Some Folder\ozo.ps1"'
    }
    It "passes on the switches that are set, and leaves out the ones set to false" {
        $Bound = @{ Remove = [Switch]$true; WhatIf = [Switch]$true; Confirm = [Switch]$false; Verbose = [Switch]$true }
        Get-OZORelaunchArgument -ScriptPath "C:\x.ps1" -BoundParameters $Bound -HostArgument @() | Should -BeExactly '-NoProfile -ExecutionPolicy Bypass -File "C:\x.ps1" -Remove -WhatIf -Verbose'
    }
    It "passes on -Confirm and -Debug" {
        Get-OZORelaunchArgument -ScriptPath "C:\x.ps1" -BoundParameters @{ Confirm = [Switch]$true; Debug = [Switch]$true } -HostArgument @() | Should -BeExactly '-NoProfile -ExecutionPolicy Bypass -File "C:\x.ps1" -Confirm -Debug'
    }
    It "passes on -NonInteractive when the host was started with <Given>" -ForEach @(@{ Given = "-NonInteractive" }, @{ Given = "-noni" }, @{ Given = "-NonInter" }, @{ Given = "/NonInteractive" }) {
        Get-OZORelaunchArgument -ScriptPath "C:\x.ps1" -BoundParameters @{} -HostArgument @("powershell.exe", $Given, "-File", "C:\x.ps1") | Should -BeExactly '-NoProfile -ExecutionPolicy Bypass -NonInteractive -File "C:\x.ps1"'
    }
    It "doesn't take -NoProfile or -Noninteractivething for -NonInteractive" {
        Get-OZORelaunchArgument -ScriptPath "C:\x.ps1" -BoundParameters @{} -HostArgument @("-NoProfile", "-nonX", "-NonInteractiveX") | Should -Not -Match "NonInteractive"
    }
}

Describe "Invoke-OZOWevtutil (MF3, MF4)" {
    BeforeAll {
        $script:Cmd = Join-Path -Path ([Environment]::SystemDirectory) -ChildPath "cmd.exe"
    }
    It "returns the program's exit code <Code>" -ForEach @(@{ Code = 0 }, @{ Code = 5 }, @{ Code = 15 }) {
        Invoke-OZOWevtutil -Path $script:Cmd -ArgumentList @("/c", "exit", [String]$Code) -Target "test" | Should -Be $Code
    }
    It "doesn't run the program under -WhatIf, and returns 0" {
        Invoke-OZOWevtutil -Path $script:Cmd -ArgumentList @("/c", "exit", "7") -Target "test" -WhatIf | Should -Be 0
    }
    It "passes a path with spaces as one argument" {
        $Folder = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "a b"
        $null = New-Item -ItemType Directory -Path $Folder -Force
        $File = Join-Path -Path $Folder -ChildPath "c d.man"
        [System.IO.File]::WriteAllText($File, "x")
        Invoke-OZOWevtutil -Path $script:Cmd -ArgumentList @("/c", "if", "exist", $File, "(exit", "4)", "else", "(exit", "6)") -Target "test" | Should -Be 4
    }
    It "returns the exit code without throwing when the program writes to standard error under -ErrorAction Stop" {
        $ErrorActionPreference = "Stop"
        Invoke-OZOWevtutil -Path $script:Cmd -ArgumentList @("/c", "echo", "oops", "1>&2", "&", "exit", "3") -Target "test" | Should -Be 3
    }
}

Describe "The file wrappers honour -WhatIf and write only what they're asked (MF3)" {
    It "Write-OZOProviderFile writes the bytes, and nothing under -WhatIf" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "w.bin"
        Write-OZOProviderFile -LiteralPath $Path -Bytes ([Byte[]](1, 2, 3)) -WhatIf
        Test-Path -LiteralPath $Path | Should -BeFalse
        Write-OZOProviderFile -LiteralPath $Path -Bytes ([Byte[]](1, 2, 3))
        [System.IO.File]::ReadAllBytes($Path) | Should -Be @(1, 2, 3)
    }
    It "Write-OZOProviderFile refuses a relative path, which .NET would resolve against the process folder" {
        { Write-OZOProviderFile -LiteralPath "relative.bin" -Bytes ([Byte[]](1)) } | Should -Throw
    }
    It "Move-OZOItem moves a file and a folder, refuses an existing destination, and does nothing under -WhatIf" {
        $Root = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("m-" + [Guid]::NewGuid().ToString("N"))
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $Root -ChildPath "folder")
        [System.IO.File]::WriteAllText((Join-Path -Path $Root -ChildPath "a.txt"), "a")
        [System.IO.File]::WriteAllText((Join-Path -Path $Root -ChildPath "c.txt"), "c")
        Move-OZOItem -LiteralPath (Join-Path -Path $Root -ChildPath "a.txt") -Destination (Join-Path -Path $Root -ChildPath "b.txt") -WhatIf
        Test-Path -LiteralPath (Join-Path -Path $Root -ChildPath "a.txt") | Should -BeTrue
        Move-OZOItem -LiteralPath (Join-Path -Path $Root -ChildPath "a.txt") -Destination (Join-Path -Path $Root -ChildPath "b.txt")
        Test-Path -LiteralPath (Join-Path -Path $Root -ChildPath "b.txt") | Should -BeTrue
        Move-OZOItem -LiteralPath (Join-Path -Path $Root -ChildPath "folder") -Destination (Join-Path -Path $Root -ChildPath "folder2")
        Test-Path -LiteralPath (Join-Path -Path $Root -ChildPath "folder2") -PathType Container | Should -BeTrue
        { Move-OZOItem -LiteralPath (Join-Path -Path $Root -ChildPath "b.txt") -Destination (Join-Path -Path $Root -ChildPath "c.txt") } | Should -Throw
        [System.IO.File]::ReadAllText((Join-Path -Path $Root -ChildPath "c.txt")) | Should -Be "c"
    }
    It "Remove-OZOItem deletes a folder with its contents, ignores a missing path, and does nothing under -WhatIf" {
        $Root = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("r-" + [Guid]::NewGuid().ToString("N"))
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $Root -ChildPath "sub")
        [System.IO.File]::WriteAllText((Join-Path -Path $Root -ChildPath "sub\f.txt"), "f")
        Remove-OZOItem -LiteralPath $Root -WhatIf
        Test-Path -LiteralPath $Root | Should -BeTrue
        Remove-OZOItem -LiteralPath $Root
        Test-Path -LiteralPath $Root | Should -BeFalse
        { Remove-OZOItem -LiteralPath $Root } | Should -Not -Throw
    }
    It "New-OZOFolder creates missing parents, and nothing under -WhatIf" {
        $Path = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("n-" + [Guid]::NewGuid().ToString("N") + "\a\b")
        New-OZOFolder -LiteralPath $Path -WhatIf
        Test-Path -LiteralPath $Path | Should -BeFalse
        New-OZOFolder -LiteralPath $Path
        Test-Path -LiteralPath $Path -PathType Container | Should -BeTrue
    }
    It "Wait-OZOFileRelease waits the given number of seconds" {
        Mock Start-Sleep { }
        Wait-OZOFileRelease -Seconds 2
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 2 }
    }
}

Describe "Get-OZOFileSha256 (I5)" {
    It "returns the SHA256 as 64 uppercase hexadecimal digits, the same as Get-FileHash" {
        $File = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("h-" + [Guid]::NewGuid().ToString("N") + ".txt")
        [System.IO.File]::WriteAllText($File, "abc")
        Get-OZOFileSha256 -LiteralPath $File | Should -BeExactly "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
    }
    It "returns the hash under a global -WhatIf" {
        $File = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("h-" + [Guid]::NewGuid().ToString("N") + ".txt")
        [System.IO.File]::WriteAllText($File, "abc")
        Try {
            $global:WhatIfPreference = $true
            $Hash = Get-OZOFileSha256 -LiteralPath $File
        } Finally {
            $global:WhatIfPreference = $false
        }
        $Hash | Should -BeExactly "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
    }
    It "reads a file that another process has open for reading, and releases it afterwards" {
        $File = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("h-" + [Guid]::NewGuid().ToString("N") + ".txt")
        [System.IO.File]::WriteAllText($File, "abc")
        $Open = [System.IO.File]::Open($File, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        Try {
            Get-OZOFileSha256 -LiteralPath $File | Should -BeExactly "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD"
        } Finally {
            $Open.Dispose()
        }
        # Disposed: the file can be deleted at once
        { [System.IO.File]::Delete($File) } | Should -Not -Throw
    }
    It "throws for a missing file" {
        { Get-OZOFileSha256 -LiteralPath (Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "missing.txt") } | Should -Throw
    }
}

Describe "Install-OZONuGetProvider (SF9)" {
    BeforeEach {
        New-OZOFakeMachine
        . $script:OZOMocks
    }
    # 10.0.0.0 sorts before 2.8.5.201 as text, so it fails if the versions are ever compared as strings instead of as [Version] (mutant MO)
    It "does nothing when NuGet <Version> is installed" -ForEach @(@{ Version = "2.8.5.201" }, @{ Version = "2.8.5.208" }, @{ Version = "3.0.0.1" }, @{ Version = "10.0.0.0" }) {
        $global:OZOFake.NuGetVersion = $Version
        Install-OZONuGetProvider -MinimumVersion "2.8.5.201"
        $global:OZOFake.ProviderInstalls.Count | Should -Be 0
    }
    It "installs NuGet for all users, without prompting, when <Label>" -ForEach @(@{ Label = "it's missing"; Version = $null }, @{ Label = "only an older version is installed"; Version = "2.8.5.122" }) {
        $global:OZOFake.NuGetVersion = $Version
        Install-OZONuGetProvider -MinimumVersion "2.8.5.201"
        $global:OZOFake.ProviderInstalls.Count | Should -Be 1
        $global:OZOFake.ProviderInstalls[0].Name | Should -Be "NuGet"
        $global:OZOFake.ProviderInstalls[0].MinimumVersion | Should -Be "2.8.5.201"
        $global:OZOFake.ProviderInstalls[0].Force | Should -BeTrue
        $global:OZOFake.ProviderInstalls[0].Scope | Should -Be "AllUsers"
        (Get-OZOEventText) -join "`n" | Should -Match "Installed the NuGet package provider for all users"
    }
    It "installs nothing under -WhatIf" {
        $global:OZOFake.NuGetVersion = $null
        Install-OZONuGetProvider -MinimumVersion "2.8.5.201" -WhatIf
        $global:OZOFake.ProviderInstalls.Count | Should -Be 0
    }
    It "throws when the install fails" {
        $global:OZOFake.NuGetVersion = $null
        $global:OZOFake.NuGetInstallFails = $true
        { Install-OZONuGetProvider -MinimumVersion "2.8.5.201" } | Should -Throw "*unable to download the NuGet provider*"
    }
}

Describe "Write-OZOProvider (SF8)" {
    BeforeEach {
        $script:Written = [System.Collections.Generic.List[Object]]::new()
    }
    It "writes <Level> as event <Id> from One Zero One, with the script name and the message" -ForEach @(@{ Level = "Information"; Id = 1000 }, @{ Level = "Warning"; Id = 1001 }, @{ Level = "Error"; Id = 1002 }) {
        Mock New-WinEvent { $script:Written.Add([PSCustomObject]@{ Provider = $ProviderName; Id = $Id; Payload = @($Payload) }) }
        Write-OZOProvider -Message "hello" -Level $Level
        $script:Written.Count | Should -Be 1
        $script:Written[0].Provider | Should -Be "One Zero One"
        $script:Written[0].Id | Should -Be $Id
        $script:Written[0].Payload.Count | Should -Be 2
        $script:Written[0].Payload[1] | Should -Be "hello"
    }
    It "rejects a level it doesn't know, instead of quietly logging it as Information" {
        Mock New-WinEvent { }
        { Write-OZOProvider -Message "hello" -Level "Warn" } | Should -Throw
    }
    It "falls back to the PowerShell provider's event 4100 with three fields when One Zero One isn't registered" {
        Mock New-WinEvent { If ($ProviderName -eq "One Zero One") { throw [System.ArgumentException]::new("not registered") }; $script:Written.Add([PSCustomObject]@{ Provider = $ProviderName; Id = $Id; Payload = @($Payload) }) }
        Write-OZOProvider -Message "hello" -Level "Error"
        $script:Written[0].Provider | Should -Be "Microsoft-Windows-PowerShell"
        $script:Written[0].Id | Should -Be 4100
        $script:Written[0].Payload | Should -Be @($script:Written[0].Payload[0], "Script output.", "hello")
    }
    It "warns instead of throwing when neither log accepts the message" {
        Mock New-WinEvent { throw [System.Exception]::new("no log") }
        $Warnings = @()
        { Write-OZOProvider -Message "hello" -WarningVariable Warnings -WarningAction SilentlyContinue } | Should -Not -Throw
        Write-OZOProvider -Message "hello" -WarningVariable Warnings -WarningAction SilentlyContinue
        ($Warnings -join " ") | Should -Match "Unable to write to the event log: hello"
    }
}

Describe "Test-OZOModuleFile (M1)" {
    BeforeEach {
        $script:Folder = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("mod-" + [Guid]::NewGuid().ToString("N") + "\OZOLogger\1.2.1")
        $null = New-Item -ItemType Directory -Path $script:Folder -Force
        [System.IO.File]::WriteAllText((Join-Path -Path $script:Folder -ChildPath "OZOLogger.psd1"), "@{}")
        [System.IO.File]::WriteAllText((Join-Path -Path $script:Folder -ChildPath "OZOLogger.psm1"), "#")
        $script:Signature = @{ Status = "Valid"; Thumbprint = "19427FB7C35C0984D42122170FA173B9242D529D"; Timestamped = $true }
        Mock Get-AuthenticodeSignature {
            $Stamp = $null
            If ($script:Signature.Timestamped) { $Stamp = [PSCustomObject]@{ Thumbprint = "TS" } }
            [PSCustomObject]@{ Status = $script:Signature.Status; SignatureType = "Authenticode"; SignerCertificate = [PSCustomObject]@{ Thumbprint = $script:Signature.Thumbprint }; TimeStamperCertificate = $Stamp }
        }
    }
    It "passes signed, timestamped files from the allowed certificate, and LICENSE beside the manifest" {
        [System.IO.File]::WriteAllText((Join-Path -Path $script:Folder -ChildPath "LICENSE"), "GPL")
        $Results = @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D")
        $Results.Count | Should -Be 3
        @($Results | Where-Object { $_.Result -ne "Pass" }).Count | Should -Be 0
    }
    It "fails files signed by another certificate" {
        $script:Signature.Thumbprint = "0000000000000000000000000000000000000000"
        @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" | Where-Object { $_.Result -eq "Fail" }).Count | Should -Be 2
    }
    It "fails a signature without a timestamp" {
        $script:Signature.Timestamped = $false
        @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" | Where-Object { $_.Result -eq "Fail" }).Count | Should -Be 2
    }
    It "fails a signature whose status isn't Valid" {
        $script:Signature.Status = "HashMismatch"
        @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" | Where-Object { $_.Result -eq "Fail" }).Count | Should -Be 2
    }
    It "fails an unexpected file type" {
        [System.IO.File]::WriteAllText((Join-Path -Path $script:Folder -ChildPath "notes.txt"), "x")
        @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" | Where-Object { $_.Result -eq "Fail" -and $_.Detail -eq "Unexpected file type" }).Count | Should -Be 1
    }
    It "fails LICENSE in a subfolder" {
        $Sub = Join-Path -Path $script:Folder -ChildPath "sub"
        $null = New-Item -ItemType Directory -Path $Sub
        [System.IO.File]::WriteAllText((Join-Path -Path $Sub -ChildPath "LICENSE"), "x")
        @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" | Where-Object { $_.Result -eq "Fail" }).Count | Should -Be 1
    }
    It "fails an empty folder" {
        $Empty = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("empty-" + [Guid]::NewGuid().ToString("N"))
        $null = New-Item -ItemType Directory -Path $Empty
        @(Test-OZOModuleFile -Path $Empty -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D")[0].Result | Should -Be "Fail"
    }
    Context "with RequiredFileHash (N1)" {
        BeforeEach {
            $script:Hashes = @{
                "OZOLogger.psd1" = (Get-FileHash -LiteralPath (Join-Path -Path $script:Folder -ChildPath "OZOLogger.psd1") -Algorithm SHA256).Hash
                "OZOLogger.psm1" = (Get-FileHash -LiteralPath (Join-Path -Path $script:Folder -ChildPath "OZOLogger.psm1") -Algorithm SHA256).Hash
            }
        }
        It "passes validly signed files whose hashes match" {
            $Results = @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes)
            $Results.Count | Should -Be 2
            @($Results | Where-Object { $_.Result -ne "Pass" }).Count | Should -Be 0
            @($Results | Where-Object { $_.Detail -like "*; SHA256 matches the pinned hash" }).Count | Should -Be 2
        }
        It "still hashes every file when -WhatIf is set globally, as powershell.exe -File script.ps1 -WhatIf sets it (I5)" {
            # 5.1's Get-FileHash is a script function that obeys a global $WhatIfPreference and then returns nothing (powershell-pitfalls.md)
            Try {
                $global:WhatIfPreference = $true
                $Results = @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes)
            } Finally {
                $global:WhatIfPreference = $false
            }
            $Results.Count | Should -Be 2
            @($Results | Where-Object { $_.Result -ne "Pass" }).Count | Should -Be 0
        }
        It "fails a file validly signed by the allowed certificate, with a timestamp, whose bytes differ from the pinned hash" {
            [System.IO.File]::AppendAllText((Join-Path -Path $script:Folder -ChildPath "OZOLogger.psm1"), "# other bytes")
            $Results = @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes)
            $Failed = @($Results | Where-Object { $_.Result -eq "Fail" })
            $Failed.Count | Should -Be 1
            $Failed[0].Path | Should -BeLike "*\OZOLogger.psm1"
            $Failed[0].Detail | Should -Match "^Signed by 19427FB7C35C0984D42122170FA173B9242D529D; SHA256 [0-9A-F]{64} differs from the pinned hash$"
        }
        It "fails a validly signed code file that has no pinned hash" {
            [System.IO.File]::WriteAllText((Join-Path -Path $script:Folder -ChildPath "Helper.ps1"), "#")
            $Failed = @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes | Where-Object { $_.Result -eq "Fail" })
            $Failed.Count | Should -Be 1
            $Failed[0].Detail | Should -Match "no pinned hash"
        }
        It "fails a pinned file in a subfolder: hashes are pinned by path within the folder" {
            $Sub = Join-Path -Path $script:Folder -ChildPath "sub"
            $null = New-Item -ItemType Directory -Path $Sub
            Copy-Item -LiteralPath (Join-Path -Path $script:Folder -ChildPath "OZOLogger.psm1") -Destination $Sub
            @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes | Where-Object { $_.Result -eq "Fail" }).Count | Should -Be 1
        }
        It "fails when a pinned file is missing" {
            Remove-Item -LiteralPath (Join-Path -Path $script:Folder -ChildPath "OZOLogger.psm1")
            $Failed = @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes | Where-Object { $_.Result -eq "Fail" })
            $Failed.Count | Should -Be 1
            $Failed[0].Path | Should -BeLike "*\OZOLogger.psm1"
            $Failed[0].Detail | Should -Be "Pinned file missing"
        }
        It "still fails a file whose hash matches but whose signature is from another certificate" {
            $script:Signature.Thumbprint = "0000000000000000000000000000000000000000"
            @(Test-OZOModuleFile -Path $script:Folder -AllowedThumbprint "19427FB7C35C0984D42122170FA173B9242D529D" -RequiredFileHash $script:Hashes | Where-Object { $_.Result -eq "Fail" }).Count | Should -Be 2
        }
    }
}

Describe "Install-OZOLoggerModule (M1, L1, MF5, SF9)" {
    BeforeEach {
        New-OZOFakeMachine
        . $script:OZOMocks
        $script:Configuration = New-OZOTestConfiguration
        $script:Configuration.ModuleRoot = Join-Path -Path $global:OZOFake.ProgramFiles -ChildPath "WindowsPowerShell\Modules"
        $script:Target = Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.2.1"
    }
    It "saves exactly OZOLogger 1.2.1 from PSGallery without prompting, checks it, and installs it for all users" {
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Installed"
        $global:OZOFake.Saves.Count | Should -Be 1
        $global:OZOFake.Saves[0].Repository | Should -Be "PSGallery"
        $global:OZOFake.Saves[0].RequiredVersion | Should -Be "1.2.1"
        $global:OZOFake.Saves[0].Force | Should -BeTrue -Because "-Force accepts the untrusted-repository notice without a prompt (SF9)"
        Test-Path -LiteralPath (Join-Path -Path $script:Target -ChildPath "OZOLogger.psd1") | Should -BeTrue
        $global:OZOFake.ModuleCommands -join ";" | Should -Match "Get-Module ListAvailable=True"
        $global:OZOFake.ModuleCommands -join ";" | Should -Not -Match "Update-Module|Install-Module"
    }
    It "restores the TLS settings it changed for the download" {
        $Before = [System.Net.ServicePointManager]::SecurityProtocol
        $null = Install-OZOLoggerModule -Configuration $script:Configuration
        [System.Net.ServicePointManager]::SecurityProtocol | Should -Be $Before
    }
    It "refuses a download with an extra unsigned file" {
        $global:OZOFake.SaveExtraFile = @("payload.ps1")
        $global:OZOFake.BadSignature = @("payload.ps1")
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
    }
    It "refuses a download that brings another module" {
        $global:OZOFake.SaveExtraModule = $true
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
    }
    It "refuses a download whose signed manifest declares another version" {
        $global:OZOFake.SavedManifestVersion = "1.3.0"
        # Pin this manifest's own hash, so the run gets past the hash check and reaches the version check
        $script:Configuration.ModuleFileHash["OZOLogger.psd1"] = [System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash([System.Text.UTF8Encoding]::new($false).GetBytes((Get-OZOFakeManifestText -Version "1.3.0")))).Replace("-", "")
        Mock Write-OZOProvider { $global:OZOFake.Calls.Add("LOG " + $Message) }
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
        $global:OZOFake.Calls -join "`n" | Should -Match "declares version 1\.3\.0"
    }
    It "refuses a download whose module file is validly signed by the Sectigo certificate but isn't the published file, and leaves no hidden folders (N1)" {
        $global:OZOFake.TamperedFile = @("OZOLogger.psm1")
        (New-OZOFakeSignature -Path "OZOLogger.psm1").SignerCertificate.Thumbprint | Should -Be $script:OZOSectigoThumbprint -Because "only the bytes differ, not the signature"
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
        @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force).Count | Should -Be 0
    }
    It "refuses a copy whose bytes change between the two checks (N1)" {
        Mock Move-OZOItem {
            [System.IO.Directory]::Move($LiteralPath, $Destination)
            If ($Destination -like "*.verify-*") { [System.IO.File]::AppendAllText((Join-Path -Path $Destination -ChildPath "OZOLogger.psm1"), "# swapped after the first check") }
        }
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
        Should -Invoke Move-OZOItem -Times 1 -Exactly -Because "the first check passed and only the second failed"
    }
    It "keeps an installed 1.2.1 whose files are the published ones, and downloads nothing (N1)" {
        Set-OZOLoggerFile -Folder $script:Target
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Current"
        $global:OZOFake.Saves.Count | Should -Be 0
    }
    It "reports an installed 1.2.1 that is validly signed but isn't the published file, and downloads nothing (N1)" {
        $global:OZOFake.TamperedFile = @("OZOLogger.psd1")
        Set-OZOLoggerFile -Folder $script:Target
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        $global:OZOFake.Saves.Count | Should -Be 0
    }
    It "refuses a copy that changes between the two checks, and leaves no hidden folders" {
        Mock Get-AuthenticodeSignature { $Signature = New-OZOFakeSignature -Path ([String]$LiteralPath); If ([String]$LiteralPath -like "*.verify-*") { $Signature.SignerCertificate = [PSCustomObject]@{ Thumbprint = "BAD" } }; $Signature }
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "VerificationFailed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
        @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force).Count | Should -Be 0
    }
    It "reports Unavailable when the Gallery can't be reached" {
        $global:OZOFake.GalleryOffline = $true
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Unavailable"
        @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force -ErrorAction SilentlyContinue).Count | Should -Be 0
    }
    It "installs the NuGet provider before saving when it's missing (SF9)" {
        $global:OZOFake.NuGetVersion = $null
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Installed"
        $global:OZOFake.ProviderInstalls.Count | Should -Be 1
        $global:OZOFake.Saves.Count | Should -Be 1
    }
    It "reports NuGetUnavailable, saves nothing and leaves no hidden folders when the NuGet provider can't be installed (SF9)" {
        $global:OZOFake.NuGetVersion = $null
        $global:OZOFake.NuGetInstallFails = $true
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "NuGetUnavailable"
        $global:OZOFake.Saves.Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $global:OZOFake.ModuleFolder -Force -ErrorAction SilentlyContinue).Count | Should -Be 0
        (Get-OZOEventText) -join "`n" | Should -Match "Unable to install the NuGet package provider"
    }
    It "reports Failed when the checked copy can't be put in place" {
        $global:OZOFake.FailOn["Move"] = "*.verify-*"
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Failed"
        Test-Path -LiteralPath $script:Target | Should -BeFalse
    }
    It "leaves a newer version for all users alone" {
        $global:OZOFake.Modules.Add([PSCustomObject]@{ Name = "OZOLogger"; Version = [Version]"1.3.0"; ModuleBase = (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.3.0"); Imported = $false })
        Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Current"
        $global:OZOFake.Saves.Count | Should -Be 0
    }
    It "under -WhatIf downloads and installs nothing" {
        Install-OZOLoggerModule -Configuration $script:Configuration -WhatIf | Should -Be "Skipped"
        $global:OZOFake.Saves.Count | Should -Be 0
        Test-Path -LiteralPath $global:OZOFake.ModuleFolder | Should -BeFalse
    }
    Context "leftovers from a killed run (N7)" {
        BeforeEach {
            $Id = [Guid]::NewGuid().ToString("N")
            # Folders that match .<version>.save-<id> or .<version>.verify-<id>, from this pin and an older one
            $script:Stale = @((".1.2.1.save-" + $Id), (".1.2.1.verify-" + $Id), (".1.2.0.save-" + $Id)) | ForEach-Object { Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath $_ }
            ForEach ($Folder in $script:Stale) { Set-OZOLoggerFile -Folder (Join-Path -Path $Folder -ChildPath "OZOLogger\1.2.1") }
            # Names that don't match exactly, and a file with a matching name, all left alone; the uppercase id is a new one, since NTFS names ignore case
            $script:Kept = @((".1.2.1.save-notanid"), (".1.2.1.save-" + [Guid]::NewGuid().ToString("N").ToUpperInvariant()), ("1.2.1.save-" + $Id), (".1.2.1.old-" + $Id), ("1.1.0")) | ForEach-Object { Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath $_ }
            ForEach ($Folder in $script:Kept) { $null = New-Item -ItemType Directory -Path $Folder -Force }
            $script:KeptFile = Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath (".1.2.1.verify-" + [Guid]::NewGuid().ToString("N"))
            [System.IO.File]::WriteAllText($script:KeptFile, "not a folder")
            $global:OZOFake.Modules.Add([PSCustomObject]@{ Name = "OZOLogger"; Version = [Version]"1.3.0"; ModuleBase = (Join-Path -Path $global:OZOFake.ModuleFolder -ChildPath "1.3.0"); Imported = $false })
        }
        It "deletes exactly the stale .save- and .verify- folders, even when a newer version means nothing is installed" {
            Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Current"
            ForEach ($Folder in $script:Stale) { Test-Path -LiteralPath $Folder | Should -BeFalse }
            ForEach ($Folder in $script:Kept) { Test-Path -LiteralPath $Folder -PathType Container | Should -BeTrue }
            Test-Path -LiteralPath $script:KeptFile -PathType Leaf | Should -BeTrue
        }
        It "under -WhatIf deletes nothing" {
            Install-OZOLoggerModule -Configuration $script:Configuration -WhatIf | Should -Be "Current"
            ForEach ($Folder in $script:Stale) { Test-Path -LiteralPath $Folder | Should -BeTrue }
        }
        It "carries on when a stale folder can't be deleted" {
            $global:OZOFake.FailOn["Remove"] = "*.save-*"
            Install-OZOLoggerModule -Configuration $script:Configuration | Should -Be "Current"
            Test-Path -LiteralPath $script:Stale[1] | Should -BeFalse
        }
    }
}

Describe "Install-OZOProvider with the installed DLL mapped by another process (MF8, Linny's check)" {
    BeforeAll {
        # A child process maps the installed DLL as the Event Log service would: LoadLibraryExW(path, 0, LOAD_LIBRARY_AS_IMAGE_RESOURCE | LOAD_LIBRARY_AS_DATAFILE)
        $script:Holder = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath "hold-dll.ps1"
        [System.IO.File]::WriteAllText($script:Holder, @'
Param ([String] $Dll, [String] $Ready, [String] $Stop)
Add-Type -Namespace OZOTest -Name Native -MemberDefinition '[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern IntPtr LoadLibraryExW(string lpLibFileName, IntPtr hFile, uint dwFlags); [DllImport("kernel32.dll")] public static extern bool FreeLibrary(IntPtr hLibModule);'
$Handle = [OZOTest.Native]::LoadLibraryExW($Dll, [IntPtr]::Zero, 0x22)
If ($Handle -eq [IntPtr]::Zero) { [System.IO.File]::WriteAllText($Ready, "FAIL"); exit 2 }
[System.IO.File]::WriteAllText($Ready, "OK")
$Deadline = (Get-Date).AddSeconds(60)
While (-not (Test-Path -LiteralPath $Stop) -and (Get-Date) -lt $Deadline) { Start-Sleep -Milliseconds 100 }
$null = [OZOTest.Native]::FreeLibrary($Handle)
'@)
    }
    BeforeEach {
        New-OZOFakeMachine -Registered $true -ChannelSize 20971520
        Mock New-WinEvent { $global:OZOFake.Events.Add([PSCustomObject]@{ Provider = $ProviderName; Id = $Id; Payload = ($Payload -join " | ") }) }
        Mock Invoke-OZOWevtutil { Invoke-OZOFakeWevtutil -Arguments $ArgumentList -Source "Invoke-OZOWevtutil" -CallerWhatIf ([Boolean]$WhatIfPreference) }
        Mock Get-WinEvent { [PSCustomObject]@{ IsEnabled = $global:OZOFake.ChannelEnabled; MaximumSizeInBytes = $global:OZOFake.ChannelSize } }
        $script:Configuration = New-OZOTestConfiguration
        $null = New-Item -ItemType Directory -Path $script:Configuration.FolderPath -Force
        # The installed DLL is the x86 one, so the x64 payload is an update; both are valid images
        [System.IO.File]::WriteAllBytes($script:Configuration.DllPath, [System.Convert]::FromBase64String($script:Payload.dllx86Base64))
        [System.IO.File]::WriteAllBytes($script:Configuration.ManifestPath, [System.Convert]::FromBase64String($script:Payload.manifestBase64))
        $script:Ready = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("ready-" + [Guid]::NewGuid().ToString("N"))
        $script:Stop = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("stop-" + [Guid]::NewGuid().ToString("N"))
        $script:Process = Start-Process -FilePath (Join-Path -Path $PSHOME -ChildPath "powershell.exe") -ArgumentList @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", ('"' + $script:Holder + '"'), "-Dll", ('"' + $script:Configuration.DllPath + '"'), "-Ready", ('"' + $script:Ready + '"'), "-Stop", ('"' + $script:Stop + '"')) -WindowStyle Hidden -PassThru
        $null = $script:Process.Handle
        $Deadline = (Get-Date).AddSeconds(30)
        While (-not (Test-Path -LiteralPath $script:Ready) -and (Get-Date) -lt $Deadline) { Start-Sleep -Milliseconds 100 }
    }
    AfterEach {
        [System.IO.File]::WriteAllText($script:Stop, "stop")
        $null = $script:Process.WaitForExit(30000)
    }
    It "the DLL really is mapped: overwriting it in place fails (positive control)" {
        [System.IO.File]::ReadAllText($script:Ready) | Should -Be "OK"
        { [System.IO.File]::WriteAllBytes($script:Configuration.DllPath, [Byte[]](1, 2, 3)) } | Should -Throw
    }
    It "updates anyway by renaming the mapped DLL aside, keeps the provider registered, and warns about the .old file it can't delete yet" {
        Install-OZOProvider -Configuration $script:Configuration -ProviderExists $true | Should -Be "Done"
        (($global:OZOFake.Wevtutil | ForEach-Object { $_.Verb }) -join ",") | Should -Be "um,im,sl"
        $global:OZOFake.Registered | Should -BeTrue
        [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($script:Configuration.DllPath)) | Should -BeExactly $script:Payload.dllx64Base64
        @(Get-ChildItem -LiteralPath $script:Configuration.FolderPath -Filter "ozo-messages.dll.old-*").Count | Should -Be 1
        @($global:OZOFake.Events | Where-Object { $_.Payload -match "Unable to delete the previous file" }).Count | Should -Be 1
        # Once the mapping is released, the next run clears the leftover
        [System.IO.File]::WriteAllText($script:Stop, "stop")
        $null = $script:Process.WaitForExit(30000)
        Clear-OZOProviderLeftover -Configuration $script:Configuration
        @(Get-ChildItem -LiteralPath $script:Configuration.FolderPath -Filter "ozo-messages.dll.old-*").Count | Should -Be 0
    }
}
