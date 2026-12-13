# Static tests: the script file, its fixed contract, its embedded payload, and the structure that keeps -WhatIf and the tests safe.

BeforeDiscovery {
    $script:HasPwsh = $null -ne (Get-Command -Name pwsh -CommandType Application -ErrorAction SilentlyContinue)
}

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    $script:Ast = Get-OZOScriptAst -Path $script:OZOScriptPath
    $script:Text = [System.IO.File]::ReadAllText($script:OZOScriptPath)
    $script:Payload = Get-OZOPayload -Path $script:OZOScriptPath
    $script:Functions = @($script:Ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
    $script:FunctionNames = @($script:Functions | ForEach-Object { $_.Name })
    $script:Commands = @($script:Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true))

    Function Get-OZOEnclosingFunction {
        # The name of the script function that contains an AST node, or "" at script level
        Param ($Node)
        $Parent = $Node.Parent
        While ($null -ne $Parent -and $Parent -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) { $Parent = $Parent.Parent }
        If ($null -eq $Parent) { return "" }
        return $Parent.Name
    }
    Function Test-OZOInsideShouldProcess {
        # True when the node is inside the body of an If whose condition calls $PSCmdlet.ShouldProcess
        Param ($Node)
        $Parent = $Node.Parent
        While ($null -ne $Parent) {
            If ($Parent -is [System.Management.Automation.Language.IfStatementAst]) {
                ForEach ($Clause in $Parent.Clauses) {
                    If ($Clause.Item1.Extent.Text -match '\$PSCmdlet\.ShouldProcess\(' -and $Node.Extent.StartOffset -ge $Clause.Item2.Extent.StartOffset -and $Node.Extent.EndOffset -le $Clause.Item2.Extent.EndOffset) { return $true }
                }
            }
            $Parent = $Parent.Parent
        }
        return $false
    }
    Function Get-OZOPEShape {
        # Reads the parts of a PE image that matter for a resource-only DLL
        Param ([Byte[]] $Bytes)
        $PE = [BitConverter]::ToInt32($Bytes, 0x3C)
        $Optional = $PE + 24
        $Magic = [BitConverter]::ToUInt16($Bytes, $Optional)
        $Directories = $Optional + 96
        If ($Magic -eq 0x20B) { $Directories = $Optional + 112 }
        $SectionTable = $Optional + [BitConverter]::ToUInt16($Bytes, $PE + 20)
        $Sections = ForEach ($Index in 0..([BitConverter]::ToUInt16($Bytes, $PE + 6) - 1)) {
            $Offset = $SectionTable + (40 * $Index)
            [PSCustomObject]@{ Name = [System.Text.Encoding]::ASCII.GetString($Bytes, $Offset, 8).TrimEnd([Char]0); Characteristics = [BitConverter]::ToUInt32($Bytes, $Offset + 36) }
        }
        return [PSCustomObject]@{
            Mz         = [System.Text.Encoding]::ASCII.GetString($Bytes, 0, 2)
            Signature  = [BitConverter]::ToUInt32($Bytes, $PE)
            Machine    = [BitConverter]::ToUInt16($Bytes, $PE + 4)
            EntryPoint = [BitConverter]::ToUInt32($Bytes, $Optional + 16)
            ImportRva  = [BitConverter]::ToUInt32($Bytes, $Directories + 8)
            ImportSize = [BitConverter]::ToUInt32($Bytes, $Directories + 12)
            Sections   = @($Sections)
        }
    }
}

Describe "Script file" {
    It "parses in Windows PowerShell 5.1" {
        $script:Ast | Should -Not -BeNullOrEmpty
    }
    It "parses in PowerShell 7 (D4), which it then refuses to run" -Skip:(-not $script:HasPwsh) {
        $Command = '$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile(''' + $script:OZOScriptPath + ''', [ref]$null, [ref]$e); exit @($e).Count'
        & pwsh -NoProfile -NonInteractive -Command $Command
        $LASTEXITCODE | Should -Be 0
    }
    It "requires elevation, Windows PowerShell 5.1 and the Desktop edition (D4, D6), with elevation on line 1" {
        $script:Ast.ScriptRequirements.IsElevationRequired | Should -BeTrue
        $script:Ast.ScriptRequirements.RequiredPSVersion | Should -Be ([Version]"5.1")
        @($script:Ast.ScriptRequirements.RequiredPSEditions) | Should -Be @("Desktop")
        @($script:Ast.ScriptRequirements.RequiredModules).Count | Should -Be 0 -Because "a #Requires module can turn exit 1 into 0 (powershell-pitfalls.md)"
        (Get-Content -LiteralPath $script:OZOScriptPath -TotalCount 1) | Should -BeExactly "#Requires -RunAsAdministrator"
    }
    It "is ASCII with CRLF line endings, no tabs or other control characters, and no trailing white space" {
        $Bytes = [System.IO.File]::ReadAllBytes($script:OZOScriptPath)
        @($Bytes | Where-Object { $_ -gt 126 -or ($_ -lt 32 -and $_ -ne 10 -and $_ -ne 13) }).Count | Should -Be 0
        [Regex]::Matches($script:Text, "(?<!`r)`n").Count | Should -Be 0
        @(Get-Content -LiteralPath $script:OZOScriptPath | Where-Object { $_ -match '[ \t]+$' }).Count | Should -Be 0
    }
    It "sets strict mode" {
        $script:Text | Should -Match '(?m)^Set-StrictMode -Version Latest\r?$'
    }
    It "keeps its command line: a -Remove switch, with -WhatIf and -Confirm" {
        $Remove = @($script:Ast.ParamBlock.Parameters | Where-Object { $_.Name.VariablePath.UserPath -eq "Remove" })
        $Remove.Count | Should -Be 1
        $Remove[0].StaticType | Should -Be ([System.Management.Automation.SwitchParameter])
        @($script:Ast.ParamBlock.Parameters).Count | Should -Be 1
        $script:Ast.ParamBlock.Attributes[0].Extent.Text | Should -Match 'SupportsShouldProcess = \$true'
    }
    It "still has version 1.0.1 in PSScriptInfo; the version is decided at release" {
        $script:Text | Should -Match '(?m)^    \.VERSION 1\.0\.1\r?$'
    }
}

Describe "Embedded manifest (D8)" {
    It "decodes byte-for-byte to ozo-messages.man in the working tree (CRLF, as .gitattributes checks it out)" {
        $File = [System.IO.File]::ReadAllBytes((Join-Path -Path $script:OZORepoRoot -ChildPath "ozo-messages.man"))
        [System.Convert]::ToBase64String($File) | Should -BeExactly $script:Payload.manifestBase64
    }
    It "has the recorded SHA256 (2441 bytes, ASCII, CRLF, no byte order mark, no final newline)" {
        $Bytes = [System.Convert]::FromBase64String($script:Payload.manifestBase64)
        $Bytes.Length | Should -Be 2441
        ([System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)) -replace "-", "") | Should -Be "449C69E8C9E0D4CB8744FD0C258D7CBE9959191171C8C08A399C464C0436C6B6"
    }
    It "keeps the public contract: provider name, GUID, channel, event IDs and levels, two string fields, DLL path" {
        [Xml] $Xml = [System.Text.Encoding]::ASCII.GetString([System.Convert]::FromBase64String($script:Payload.manifestBase64))
        $Namespace = New-Object -TypeName System.Xml.XmlNamespaceManager -ArgumentList $Xml.NameTable
        $Namespace.AddNamespace("e", "http://schemas.microsoft.com/win/2004/08/events")
        $Provider = $Xml.SelectSingleNode("//e:provider", $Namespace)
        $Provider.name | Should -BeExactly "One Zero One"
        $Provider.guid | Should -BeExactly "{1A87849A-29DF-464E-8AE9-71D981A0667C}"
        $Provider.resourceFileName | Should -BeExactly "%PROGRAMFILES%\One Zero One\OZO-Windows-Event-Log-Provider\ozo-messages.dll"
        $Provider.messageFileName | Should -BeExactly "%PROGRAMFILES%\One Zero One\OZO-Windows-Event-Log-Provider\ozo-messages.dll"
        @($Xml.SelectNodes("//e:channel", $Namespace) | ForEach-Object { $_.name }) | Should -Be @("One Zero One/Operational")
        @($Xml.SelectNodes("//e:event", $Namespace) | ForEach-Object { $_.value + "=" + $_.level }) | Should -Be @("1000=win:Informational", "1001=win:Warning", "1002=win:Error")
        @($Xml.SelectNodes("//e:template/e:data", $Namespace) | ForEach-Object { $_.name }) | Should -Be @("Source", "Message")
    }
}

Describe "Embedded message DLLs (L3)" {
    It "the <Name> DLL has the recorded SHA256" -ForEach @(
        @{ Name = "x86"; Key = "dllx86Base64"; Sha256 = "54050EB63E2906CFF787AB62358E775175A4EB0212C581F4751B4D8D494DCD2A" },
        @{ Name = "x64"; Key = "dllx64Base64"; Sha256 = "175EFEFDF9E4EBDAA3A1461F86E01CE8DD57266DACB00B90F88CB43D27D9F1A9" }
    ) {
        $Bytes = [System.Convert]::FromBase64String($script:Payload[$Key])
        ([System.BitConverter]::ToString([System.Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)) -replace "-", "") | Should -Be $Sha256
    }
    It "the <Name> DLL is a 2,560-byte resource-only image: .rdata and .rsrc, nothing executable, no entry point, no imports" -ForEach @(
        @{ Name = "x86"; Key = "dllx86Base64"; Machine = 0x14C },
        @{ Name = "x64"; Key = "dllx64Base64"; Machine = 0x8664 }
    ) {
        $Bytes = [System.Convert]::FromBase64String($script:Payload[$Key])
        $Bytes.Length | Should -Be 2560
        $Shape = Get-OZOPEShape -Bytes $Bytes
        $Shape.Mz | Should -BeExactly "MZ"
        $Shape.Signature | Should -Be 0x4550
        $Shape.Machine | Should -Be $Machine
        $Shape.EntryPoint | Should -Be 0
        $Shape.ImportRva | Should -Be 0
        $Shape.ImportSize | Should -Be 0
        @($Shape.Sections | ForEach-Object { $_.Name }) | Should -Be @(".rdata", ".rsrc")
        # IMAGE_SCN_CNT_CODE 0x20, IMAGE_SCN_MEM_EXECUTE 0x20000000, IMAGE_SCN_MEM_WRITE 0x80000000
        @($Shape.Sections | Where-Object { ($_.Characteristics -band 0xA0000020) -ne 0 }).Count | Should -Be 0
    }
}

Describe "Structure: every change is behind ShouldProcess (MF3), and the tests can't reach the machine" {
    It "calls no forbidden commands: Start-Process, Invoke-Expression, Update-Module, Install-Module, Set-Variable, Add-Type, Compare-Object" {
        $Names = @($script:Commands | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
        $Names.Count | Should -BeGreaterThan 20
        @($Names | Where-Object { @("Start-Process", "Invoke-Expression", "iex", "Update-Module", "Install-Module", "Set-Variable", "Add-Type", "Compare-Object") -contains $_ }) | Should -BeNullOrEmpty
    }
    It "uses no global variables (SF2)" {
        @($script:Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.VariableExpressionAst] -and $Node.VariablePath.IsGlobal }, $true)).Count | Should -Be 0
    }
    It "calls only commands that are harmless, its own functions, or faked in both the mocks and the child-process stubs" {
        $Harmless = @("ForEach-Object", "Where-Object", "Select-Object", "Sort-Object", "Join-Path", "Split-Path", "Test-Path", "Get-Item", "Get-ChildItem", "Get-Content", "Write-Verbose", "Write-Warning", "Set-StrictMode", "New-Object", "Import-PowerShellDataFile", "Remove-Item", "New-Item", "Start-Sleep")
        $Faked = @("Get-CimInstance", "Get-WinEvent", "New-WinEvent", "Get-Module", "Save-Module", "Get-AuthenticodeSignature", "Get-PackageProvider", "Install-PackageProvider")
        $External = @($script:Commands | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ -and $script:FunctionNames -notcontains $_ } | Sort-Object -Unique)
        @($External | Where-Object { $Harmless -notcontains $_ -and $Faked -notcontains $_ }) | Should -BeNullOrEmpty
        # Every faked command, and every wrapper of a change, has a mock and a child-process stub
        $Support = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1"))
        $Stubs = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath "ExitCode.Tests.ps1"))
        ForEach ($Name in ($Faked + @("Invoke-OZOWevtutil", "Write-OZOProviderFile", "Move-OZOItem", "Remove-OZOItem", "New-OZOFolder", "Get-OZOProgramFilesPath", "Get-OZOWevtutilPath", "Wait-OZOFileRelease"))) {
            $Support | Should -Match ("(?m)^    Mock " + [Regex]::Escape($Name) + " \{") -Because ($Name + " needs a mock")
            $Stubs | Should -Match ("(?m)^Function " + [Regex]::Escape($Name) + " \{") -Because ($Name + " needs a child-process stub")
        }
    }
    It "has exactly one call through a variable, wevtutil in Invoke-OZOWevtutil, behind ShouldProcess" {
        $Dynamic = @($script:Commands | Where-Object { $null -eq $_.GetCommandName() })
        $Dynamic.Count | Should -Be 1
        $Dynamic[0].CommandElements[0].Extent.Text | Should -Be '$Path'
        Get-OZOEnclosingFunction -Node $Dynamic[0] | Should -Be "Invoke-OZOWevtutil"
        Test-OZOInsideShouldProcess -Node $Dynamic[0] | Should -BeTrue
    }
    It "calls <Command> only in <Function>, behind ShouldProcess" -ForEach @(
        @{ Command = "Remove-Item"; Function = "Remove-OZOItem" },
        @{ Command = "New-Item"; Function = "New-OZOFolder" }
    ) {
        $Calls = @($script:Commands | Where-Object { $_.GetCommandName() -eq $Command })
        $Calls.Count | Should -BeGreaterThan 0
        ForEach ($Call in $Calls) {
            Get-OZOEnclosingFunction -Node $Call | Should -Be $Function
            Test-OZOInsideShouldProcess -Node $Call | Should -BeTrue
        }
    }
    It "calls the .NET method <Method> only in <Function><Guard>" -ForEach @(
        @{ Method = "WriteAllBytes"; Function = "Write-OZOProviderFile"; Guarded = $true; Guard = ", behind ShouldProcess" },
        @{ Method = "Move"; Function = "Move-OZOItem"; Guarded = $true; Guard = ", behind ShouldProcess" },
        @{ Method = "Start"; Function = "Invoke-OZOProcess"; Guarded = $false; Guard = "" },
        @{ Method = "SetEnvironmentVariable"; Function = "Invoke-OZO64BitRelaunch"; Guarded = $false; Guard = " (process scope only)" }
    ) {
        $Calls = @($script:Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and $Node.Static -and $Node.Member.Extent.Text -eq $Method }, $true))
        $Calls.Count | Should -BeGreaterThan 0
        ForEach ($Call in $Calls) {
            Get-OZOEnclosingFunction -Node $Call | Should -Be $Function
            If ($Guarded) { Test-OZOInsideShouldProcess -Node $Call | Should -BeTrue }
            If ($Method -eq "SetEnvironmentVariable") { $Call.Arguments[-1].Extent.Text | Should -Be '"Process"' }
        }
    }
    It "calls ShouldProcess in every function that declares SupportsShouldProcess" {
        $Declaring = @($script:Functions | Where-Object { $_.Body.ParamBlock.Attributes.Extent.Text -match 'SupportsShouldProcess = \$true' })
        $Declaring.Count | Should -BeGreaterThan 8
        ForEach ($Function in $Declaring) {
            $Function.Body.Extent.Text | Should -Match '\$PSCmdlet\.ShouldProcess\(' -Because $Function.Name
        }
    }
    It "saves OZOLogger only from PSGallery, only the pinned version, after ShouldProcess (M1)" {
        $Saves = @($script:Commands | Where-Object { $_.GetCommandName() -eq "Save-Module" })
        $Saves.Count | Should -Be 1
        Get-OZOEnclosingFunction -Node $Saves[0] | Should -Be "Install-OZOLoggerModule"
        $Saves[0].Extent.Text | Should -Match '-Repository "PSGallery"'
        $Saves[0].Extent.Text | Should -Match '-RequiredVersion \$Version'
        $Function = @($script:Functions | Where-Object { $_.Name -eq "Install-OZOLoggerModule" })[0]
        $Function.Body.Extent.Text.IndexOf('$PSCmdlet.ShouldProcess(') | Should -BeLessThan $Function.Body.Extent.Text.IndexOf('Save-Module')
        $Function.Body.Extent.Text.IndexOf('$PSCmdlet.ShouldProcess(') | Should -BeGreaterThan 0
    }
    It "installs the NuGet provider only in Install-OZONuGetProvider, behind ShouldProcess, for all users, and before Save-Module (SF9)" {
        $Installs = @($script:Commands | Where-Object { $_.GetCommandName() -eq "Install-PackageProvider" })
        $Installs.Count | Should -Be 1
        Get-OZOEnclosingFunction -Node $Installs[0] | Should -Be "Install-OZONuGetProvider"
        Test-OZOInsideShouldProcess -Node $Installs[0] | Should -BeTrue
        $Installs[0].Extent.Text | Should -Match '-Name "NuGet" -MinimumVersion \$MinimumVersion -Force -Scope "AllUsers"'
        $Function = @($script:Functions | Where-Object { $_.Name -eq "Install-OZOLoggerModule" })[0]
        $Function.Body.Extent.Text.IndexOf('Install-OZONuGetProvider') | Should -BeGreaterThan $Function.Body.Extent.Text.IndexOf('$PSCmdlet.ShouldProcess(')
        $Function.Body.Extent.Text.IndexOf('Install-OZONuGetProvider') | Should -BeLessThan $Function.Body.Extent.Text.IndexOf('Save-Module -Name')
    }
    It "doesn't call Get-FileHash, which returns nothing under powershell.exe -File -WhatIf on 5.1 (I5)" {
        @($script:Commands | Where-Object { $_.GetCommandName() -eq "Get-FileHash" }).Count | Should -Be 0
    }
}
