# Helpers for the ozo-windows-event-log-provider-setup unit tests. Dot-source this file in a BeforeAll block.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake machine lives in one global so that mock bodies can reach it; inside a mock, $script: can mean the script under test (powershell-pitfalls.md).')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers that build fake state in memory and in TestDrive; they have no -WhatIf to honour.')]
Param ()
# Nothing here changes the machine: every path the fakes write to must be inside Pester's TestDrive.

# Paths
$script:OZORepoRoot   = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath "..\.."))
$script:OZOScriptName = "ozo-windows-event-log-provider-setup.ps1"
$script:OZOScriptPath = Join-Path -Path $script:OZORepoRoot -ChildPath $script:OZOScriptName
# The Sectigo code-signing certificate that signs OZOLogger 1.2.1 (OZO-Publish-PowerShell KNOWLEDGE.md, "Code-signing identities")
$script:OZOSectigoThumbprint = "19427FB7C35C0984D42122170FA173B9242D529D"
# The genuine OZOLogger 1.2.1 code files from the PowerShell Gallery, which the fakes install; their bytes must match the script's pinned SHA256 hashes (N1), so .gitattributes marks them -text
$script:OZOLoggerFixture = Join-Path -Path $script:OZORepoRoot -ChildPath "Tests\Fixtures\OZOLogger-1.2.1"
$script:OZOLoggerHash = @{
    "OZOLogger.psd1" = "EB0C138DE76D648D25A1AACAEB1E4521E7EDC2D28D4BFBB5B7C3D5E5941CA057"
    "OZOLogger.psm1" = "3EA724C7CE3CE770C74A2AF18B56BD3F85194AA46B7998A918A0CF1895A72B79"
}

Function Get-OZOScriptAst {
    # Parses a script file and returns its AST; throws on parse errors
    Param ([Parameter(Mandatory = $true)][String] $Path)
    $Tokens = $null
    $Errors = $null
    $Ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$Tokens, [ref]$Errors)
    If (@($Errors).Count -gt 0) { throw ("Parse errors in " + $Path + ": " + ($Errors -join "; ")) }
    return $Ast
}

Function Get-OZOPayload {
    # Returns the script's embedded payload (the two base64 DLLs and the base64 manifest) as a hashtable, read from the top-level assignments; manifestXML is the decoded manifest text
    Param ([Parameter(Mandatory = $true)][String] $Path)
    $Ast = Get-OZOScriptAst -Path $Path
    $Payload = @{}
    ForEach ($Assignment in @($Ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.AssignmentStatementAst] })) {
        $Left = $Assignment.Left
        If ($Left -is [System.Management.Automation.Language.ConvertExpressionAst]) { $Left = $Left.Child }
        $Name = $Left.VariablePath.UserPath
        If (@("dllx86Base64", "dllx64Base64", "manifestBase64") -contains $Name) {
            $Payload[$Name] = $Assignment.Right.Expression.Value
        }
    }
    If ($Payload.Count -ne 3) { throw ("Expected three payload assignments in " + $Path + ", found " + $Payload.Count) }
    $Payload["manifestXML"] = [System.Text.Encoding]::ASCII.GetString([System.Convert]::FromBase64String($Payload.manifestBase64))
    return $Payload
}

Function Get-OZOFunctionScriptBlock {
    # Returns a script block that defines the script's functions; dot-source it in the test's scope.
    # With -AsStub, each function keeps its attributes and parameters but its body throws, so only a mock can make it work.
    Param (
        [Parameter(Mandatory = $true)][String] $Path,
        [Parameter(Mandatory = $false)][String[]] $Name = @(),
        [Parameter(Mandatory = $false)][Switch] $AsStub
    )
    $Ast = Get-OZOScriptAst -Path $Path
    $Functions = @($Ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
    If ($Name.Count -gt 0) { $Functions = @($Functions | Where-Object { $Name -contains $_.Name }) }
    $Text = ForEach ($Function in $Functions) {
        If ($AsStub) {
            $ParamText = ""
            # A ParamBlockAst's extent doesn't include its attributes ([CmdletBinding()], [OutputType()]), so add them, or the stub loses its common parameters
            If ($null -ne $Function.Body.ParamBlock) { $ParamText = ((@($Function.Body.ParamBlock.Attributes | ForEach-Object { $_.Extent.Text }) + $Function.Body.ParamBlock.Extent.Text) -join "`r`n") }
            "Function " + $Function.Name + " {`r`n" + $ParamText + "`r`nthrow 'Test stub of " + $Function.Name + " called without a mock.'`r`n}"
        } Else {
            $Function.Extent.Text
        }
    }
    return [ScriptBlock]::Create(($Text -join "`r`n"))
}

Function Get-OZOTestDriveRoot {
    # Returns the file-system path of Pester's TestDrive, with a trailing backslash
    return ([System.IO.Path]::GetFullPath((Get-PSDrive -Name TestDrive).Root).TrimEnd("\") + "\")
}

Function Assert-OZOTestDrivePath {
    # Throws unless the path is fully qualified and inside TestDrive, resolved the way .NET will resolve it
    Param ([Parameter(Mandatory = $true)][AllowEmptyString()][String] $Path)
    If ([String]::IsNullOrEmpty($Path) -or $Path -notmatch '^[A-Za-z]:\\') { throw ("Test guard: refusing a path that isn't fully qualified: '" + $Path + "'") }
    $Full = [System.IO.Path]::GetFullPath($Path)
    If ($Full.StartsWith((Get-OZOTestDriveRoot), [System.StringComparison]::OrdinalIgnoreCase) -eq $false) { throw ("Test guard: refusing a path outside TestDrive: '" + $Full + "'") }
}

Function New-OZOSandboxCopy {
    # Copies the script into a TestDrive folder under its own name, without line 1 (#Requires -RunAsAdministrator), so the tests run unelevated.
    # With -Stub, inserts the given text just before the line "# MAIN".
    Param (
        [Parameter(Mandatory = $true)][String] $Path,
        [Parameter(Mandatory = $false)][String] $Stub = ""
    )
    $Lines = @(Get-Content -LiteralPath $Path)
    If ($Lines[0] -cne "#Requires -RunAsAdministrator") { throw "Line 1 of the script isn't exactly '#Requires -RunAsAdministrator'; the sandbox copy would drift." }
    $Body = @($Lines[1..($Lines.Count - 1)])
    If ($Stub -ne "") {
        $Index = [Array]::IndexOf($Body, "# MAIN")
        If ($Index -lt 0) { throw "No '# MAIN' line to insert the stubs before." }
        $Body = @($Body[0..($Index - 1)]) + @($Stub) + @($Body[$Index..($Body.Count - 1)])
    }
    $Folder = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("sut-" + [Guid]::NewGuid().ToString("N"))
    $null = New-Item -ItemType Directory -Path $Folder
    $Copy = Join-Path -Path $Folder -ChildPath $script:OZOScriptName
    [System.IO.File]::WriteAllText($Copy, (($Body -join "`r`n") + "`r`n"), [System.Text.Encoding]::ASCII)
    return $Copy
}

Function New-OZOFakeMachine {
    # Creates the fake machine state that the mocks read and change, with a fresh Program Files folder in TestDrive
    Param (
        [Boolean] $Registered = $false,
        [Object[]] $Architecture = @(9),
        [Boolean] $ChannelEnabled = $true,
        [Int64] $ChannelSize = 1052672
    )
    $ProgramFiles = Join-Path -Path (Get-OZOTestDriveRoot) -ChildPath ("pf-" + [Guid]::NewGuid().ToString("N"))
    $null = New-Item -ItemType Directory -Path $ProgramFiles
    $Folder = Join-Path -Path $ProgramFiles -ChildPath "One Zero One\OZO-Windows-Event-Log-Provider"
    $global:OZOFake = @{
        ProgramFiles         = $ProgramFiles
        Folder               = $Folder
        Dll                  = (Join-Path -Path $Folder -ChildPath "ozo-messages.dll")
        Manifest             = (Join-Path -Path $Folder -ChildPath "ozo-messages.man")
        ModuleFolder         = (Join-Path -Path $ProgramFiles -ChildPath "WindowsPowerShell\Modules\OZOLogger")
        Registered           = $Registered
        RegisteredManifest   = $null
        ChannelEnabled       = ($Registered -and $ChannelEnabled)
        ChannelSize          = $ChannelSize
        Architecture         = $Architecture
        WevtutilExit         = @{}
        Wevtutil             = [System.Collections.Generic.List[Object]]::new()
        Events               = [System.Collections.Generic.List[Object]]::new()
        Calls                = [System.Collections.Generic.List[String]]::new()
        FailOn               = @{}
        Modules              = [System.Collections.Generic.List[Object]]::new()
        GalleryOffline       = $false
        SavedManifestVersion = "1.2.1"
        SaveExtraFile        = @()
        SaveExtraModule      = $false
        LoggerFixture        = $script:OZOLoggerFixture
        TamperedFile         = @()
        BadSignature         = @()
        Saves                = [System.Collections.Generic.List[Object]]::new()
        ModuleCommands       = [System.Collections.Generic.List[String]]::new()
        NuGetVersion         = "2.8.5.208"
        NuGetInstallFails    = $false
        ProviderInstalls     = [System.Collections.Generic.List[Object]]::new()
    }
}

Function Set-OZOWevtutilExit {
    # Queues exit codes for a wevtutil verb (im, um, sl); calls after the queue runs out exit with 0
    Param ([String] $Verb, [Int32[]] $ExitCode)
    $Queue = [System.Collections.Generic.Queue[Int32]]::new()
    ForEach ($Code in $ExitCode) { $Queue.Enqueue($Code) }
    $global:OZOFake.WevtutilExit[$Verb] = $Queue
}

Function Invoke-OZOFakeWevtutil {
    # The fake wevtutil: records the call and changes the fake registration like the real one would
    Param ([String[]] $Arguments, [String] $Source, [Boolean] $CallerWhatIf)
    $Verb = $Arguments[0]
    $global:OZOFake.Wevtutil.Add([PSCustomObject]@{ Verb = $Verb; Arguments = $Arguments; Source = $Source; WhatIf = $CallerWhatIf })
    $Code = 0
    If ($global:OZOFake.WevtutilExit.ContainsKey($Verb) -and $global:OZOFake.WevtutilExit[$Verb].Count -gt 0) { $Code = $global:OZOFake.WevtutilExit[$Verb].Dequeue() }
    # Like the real wevtutil, im and um need the manifest file to exist (exit code 2, file not found), and sl needs the channel (15)
    If ($Code -eq 0 -and @("im", "um") -contains $Verb -and (Test-Path -LiteralPath $Arguments[1] -PathType Leaf) -eq $false) { $Code = 2 }
    If ($Code -eq 0 -and $Verb -eq "sl" -and -not $global:OZOFake.Registered) { $Code = 15 }
    If ($Code -eq 0) {
        Switch ($Verb) {
            # im creates the channel with the manifest's defaults: disabled, 1 MB
            "im" { $global:OZOFake.Registered = $true; $global:OZOFake.RegisteredManifest = [System.IO.File]::ReadAllText($Arguments[1]); $global:OZOFake.ChannelEnabled = $false; $global:OZOFake.ChannelSize = 1052672 }
            # um deletes the channel and its settings
            "um" { $global:OZOFake.Registered = $false; $global:OZOFake.RegisteredManifest = $null; $global:OZOFake.ChannelEnabled = $false; $global:OZOFake.ChannelSize = 0 }
            "sl" {
                ForEach ($Argument in @($Arguments | Select-Object -Skip 2)) {
                    If ($Argument -eq "/e:true") { $global:OZOFake.ChannelEnabled = $true }
                    If ($Argument -match '^/ms:(\d+)$') { $global:OZOFake.ChannelSize = [Int64]$Matches[1] }
                }
            }
        }
    }
    return $Code
}

Function Set-OZOInstalledFile {
    # Puts provider files on the fake machine, as an earlier install would have
    Param (
        [Parameter(Mandatory = $true)][Hashtable] $Payload,
        [Switch] $DllDiffers,
        [Switch] $ManifestDiffers,
        [Switch] $NoDll,
        [Switch] $NoManifest,
        [Switch] $WrittenByOutFile
    )
    $null = New-Item -ItemType Directory -Path $global:OZOFake.Folder -Force
    If (-not $NoDll) {
        $Bytes = [System.Convert]::FromBase64String($Payload.dllx64Base64)
        If ($DllDiffers) { $Bytes[1000] = $Bytes[1000] -bxor 0xFF }
        [System.IO.File]::WriteAllBytes($global:OZOFake.Dll, $Bytes)
    }
    If (-not $NoManifest) {
        $Text = $Payload.manifestXML
        If ($ManifestDiffers) { $Text = $Text.Replace('value="%1%r%2"', 'value="%1 %2"') }
        If ($WrittenByOutFile) {
            # Exactly what version 1.0.1 wrote on Windows PowerShell 5.1: UTF-16 LE with a byte order mark and a final CRLF
            $Text | Out-File -LiteralPath $global:OZOFake.Manifest
        } Else {
            # What this version writes: the exact bytes of ozo-messages.man
            [System.IO.File]::WriteAllBytes($global:OZOFake.Manifest, [System.Text.Encoding]::ASCII.GetBytes($Text))
        }
    }
}

Function Get-OZOFakeManifestText {
    # The manifest a fake writes when a test asks for a version other than 1.2.1; its bytes (UTF-8, no BOM) can't match the pinned hash
    Param ([String] $Version)
    return ("@{ ModuleVersion = '" + $Version + "'; RootModule = 'OZOLogger.psm1' }")
}

Function Set-OZOLoggerFile {
    # Writes the genuine OZOLogger 1.2.1 code files into a folder; files named in TamperedFile get one extra line, so they keep their (faked) valid signature but lose their pinned hash
    Param ([String] $Folder, [String] $ManifestVersion = "1.2.1")
    $null = New-Item -ItemType Directory -Path $Folder -Force
    ForEach ($FileName in @("OZOLogger.psd1", "OZOLogger.psm1")) {
        $Destination = Join-Path -Path $Folder -ChildPath $FileName
        If ($FileName -eq "OZOLogger.psd1" -and $ManifestVersion -ne "1.2.1") {
            [System.IO.File]::WriteAllText($Destination, (Get-OZOFakeManifestText -Version $ManifestVersion))
        } Else {
            [System.IO.File]::WriteAllBytes($Destination, [System.IO.File]::ReadAllBytes((Join-Path -Path $global:OZOFake.LoggerFixture -ChildPath $FileName)))
        }
        If ($global:OZOFake.TamperedFile -contains $FileName) { [System.IO.File]::AppendAllText($Destination, "`r`n# not the published bytes`r`n") }
    }
}

Function New-OZOFakeSavedModule {
    # What the fake Save-Module writes: OZOLogger\<version> with the genuine manifest and module file, plus any extras the test asked for
    Param ([String] $Path, [String] $Name, [String] $Version)
    $Folder = Join-Path -Path (Join-Path -Path $Path -ChildPath $Name) -ChildPath $Version
    Set-OZOLoggerFile -Folder $Folder -ManifestVersion $global:OZOFake.SavedManifestVersion
    ForEach ($Extra in $global:OZOFake.SaveExtraFile) { [System.IO.File]::WriteAllText((Join-Path -Path $Folder -ChildPath $Extra), "# extra") }
    If ($global:OZOFake.SaveExtraModule) { $null = New-Item -ItemType Directory -Path (Join-Path -Path $Path -ChildPath "Extra\1.0.0") -Force }
}

Function New-OZOFakeSignature {
    # A stand-in for Get-AuthenticodeSignature's result; files named in BadSignature get another signer
    Param ([String] $Path)
    # A literal, not $script:OZOSectigoThumbprint: inside a mock, $script: can mean the script under test (powershell-pitfalls.md)
    $Thumbprint = "19427FB7C35C0984D42122170FA173B9242D529D"
    If ($global:OZOFake.BadSignature -contains (Split-Path -Path $Path -Leaf)) { $Thumbprint = "0000000000000000000000000000000000000000" }
    return [PSCustomObject]@{
        Status                 = "Valid"
        SignatureType          = "Authenticode"
        SignerCertificate      = [PSCustomObject]@{ Thumbprint = $Thumbprint }
        TimeStamperCertificate = [PSCustomObject]@{ Thumbprint = "TIMESTAMP" }
    }
}

Function Get-OZOEventText {
    # The recorded events, one string each: "<Id> <payload joined with |>"
    return @($global:OZOFake.Events | ForEach-Object { [String]$_.Id + " " + $_.Payload })
}

# The mocks, as one script block; dot-source it in a BeforeEach (". $script:OZOMocks") so each test gets them.
# Each fake that writes checks the path against TestDrive first. Commands the fixed script must never call (Start-Process, Update-Module,
# Install-Module) still get fakes, so version 1.0.1 can run under the same tests without reaching the machine.
$script:OZOMocks = {
    Mock Get-CimInstance {
        If ($global:OZOFake.Architecture -contains "throw") { throw [System.Exception]::new("Fake CIM failure.") }
        $global:OZOFake.Architecture | ForEach-Object { [PSCustomObject]@{ Architecture = [UInt16]$_ } }
    }
    Mock Get-WinEvent {
        If ($PesterBoundParameters.ContainsKey("ListLog")) {
            If ($global:OZOFake.Registered) { return [PSCustomObject]@{ LogName = "One Zero One/Operational"; IsEnabled = $global:OZOFake.ChannelEnabled; MaximumSizeInBytes = $global:OZOFake.ChannelSize } }
            throw [System.Exception]::new("There is not an event log on the localhost computer that matches ""One Zero One/Operational"".")
        }
        If ($global:OZOFake.Registered) { return [PSCustomObject]@{ Name = "One Zero One" } }
        throw [System.Exception]::new('There is not an event provider on the localhost computer that matches "One Zero One".')
    }
    Mock Test-OZOWow64Process { $false }
    Mock Invoke-OZOProcess { throw "Test guard: Invoke-OZOProcess called without a test's own mock." }
    Mock New-WinEvent {
        If ($ProviderName -eq "One Zero One" -and -not $global:OZOFake.Registered) { throw [System.ArgumentException]::new("Fake: provider not registered.") }
        # ChannelEnabled records whether the channel was enabled when the event was written: a disabled channel drops events without an error (I6)
        $global:OZOFake.Events.Add([PSCustomObject]@{ Provider = $ProviderName; Id = $Id; Payload = ($Payload -join " | "); ChannelEnabled = [Boolean]$global:OZOFake.ChannelEnabled })
    }
    Mock Get-OZOProgramFilesPath { $global:OZOFake.ProgramFiles }
    Mock Get-OZOWevtutilPath { Join-Path -Path $global:OZOFake.ProgramFiles -ChildPath "fake-wevtutil.exe" }
    Mock Invoke-OZOWevtutil { Invoke-OZOFakeWevtutil -Arguments $ArgumentList -Source "Invoke-OZOWevtutil" -CallerWhatIf ([Boolean]$WhatIfPreference) }
    Mock Start-Process {
        # Version 1.0.1 only: 'im "path"' and so on
        $Text = [String]$ArgumentList
        $Verb = $Text.Substring(0, 2)
        $Rest = $Text.Substring(3).Trim('"')
        If ($Verb -eq "sl") { $Rest = ($Text.Substring(3) -split '"')[1] }
        $null = Invoke-OZOFakeWevtutil -Arguments @($Verb, $Rest) -Source "Start-Process" -CallerWhatIf ([Boolean]$WhatIfPreference)
    }
    Mock Write-OZOProviderFile {
        Assert-OZOTestDrivePath -Path $LiteralPath
        $global:OZOFake.Calls.Add("Write " + $LiteralPath)
        If ($global:OZOFake.FailOn.ContainsKey("Write") -and $LiteralPath -like $global:OZOFake.FailOn["Write"]) { throw [System.IO.IOException]::new("Fake write failure.") }
        [System.IO.File]::WriteAllBytes($LiteralPath, $Bytes)
    }
    Mock Move-OZOItem {
        Assert-OZOTestDrivePath -Path $LiteralPath
        Assert-OZOTestDrivePath -Path $Destination
        $global:OZOFake.Calls.Add("Move " + $LiteralPath + " -> " + $Destination)
        If ($global:OZOFake.FailOn.ContainsKey("Move") -and $LiteralPath -like $global:OZOFake.FailOn["Move"]) { throw [System.IO.IOException]::new("Fake: the process cannot access the file because it is being used by another process.") }
        If (Test-Path -LiteralPath $LiteralPath -PathType Container) { [System.IO.Directory]::Move($LiteralPath, $Destination) } Else { [System.IO.File]::Move($LiteralPath, $Destination) }
    }
    Mock Remove-OZOItem {
        Assert-OZOTestDrivePath -Path $LiteralPath
        If (Test-Path -LiteralPath $LiteralPath) {
            $global:OZOFake.Calls.Add("Remove " + $LiteralPath)
            If ($global:OZOFake.FailOn.ContainsKey("Remove") -and $LiteralPath -like $global:OZOFake.FailOn["Remove"]) { throw [System.IO.IOException]::new("Fake: access denied.") }
            Microsoft.PowerShell.Management\Remove-Item -LiteralPath $LiteralPath -Recurse -Force
        }
    }
    Mock New-OZOFolder {
        Assert-OZOTestDrivePath -Path $LiteralPath
        If ((Test-Path -LiteralPath $LiteralPath -PathType Container) -eq $false) {
            $global:OZOFake.Calls.Add("NewFolder " + $LiteralPath)
            $null = Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $LiteralPath -Force
        }
    }
    Mock Get-Module {
        If (@($Name) -contains "OZOLogger") {
            $global:OZOFake.ModuleCommands.Add("Get-Module ListAvailable=" + [Boolean]$ListAvailable)
            If ($ListAvailable) { return @($global:OZOFake.Modules) }
            return @($global:OZOFake.Modules | Where-Object { $_.Imported })
        }
        Microsoft.PowerShell.Core\Get-Module @PesterBoundParameters
    }
    Mock Save-Module {
        $global:OZOFake.Saves.Add([PSCustomObject]@{ Name = $Name; RequiredVersion = [String]$RequiredVersion; Repository = [String]$Repository; Path = $Path; Force = [Boolean]$Force })
        If ($global:OZOFake.GalleryOffline) { throw [System.Exception]::new("Fake: unable to resolve package source 'https://www.powershellgallery.com/api/v2'.") }
        Assert-OZOTestDrivePath -Path $Path
        New-OZOFakeSavedModule -Path $Path -Name $Name -Version ([String]$RequiredVersion)
    }
    Mock Get-AuthenticodeSignature { New-OZOFakeSignature -Path ([String]$LiteralPath) }
    Mock Get-PackageProvider {
        If ($null -ne $global:OZOFake.NuGetVersion -and @($Name) -contains "NuGet") { return [PSCustomObject]@{ Name = "NuGet"; Version = $global:OZOFake.NuGetVersion } }
    }
    Mock Install-PackageProvider {
        $global:OZOFake.ProviderInstalls.Add([PSCustomObject]@{ Name = (@($Name) -join ","); MinimumVersion = [String]$MinimumVersion; Force = [Boolean]$Force; Scope = [String]$Scope })
        If ($global:OZOFake.NuGetInstallFails) { throw [System.Exception]::new("Fake: unable to download the NuGet provider.") }
        $global:OZOFake.NuGetVersion = "2.8.5.208"
    }
    Mock Wait-OZOFileRelease { $global:OZOFake.Calls.Add("Wait " + $Seconds) }
    Mock Update-Module { $global:OZOFake.ModuleCommands.Add("Update-Module " + $Name) }
    Mock Install-Module { $global:OZOFake.ModuleCommands.Add("Install-Module " + $Name) }
}
