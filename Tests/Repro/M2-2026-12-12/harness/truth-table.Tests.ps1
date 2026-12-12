# M2 repro harness for ozo-windows-event-log-provider-setup.ps1 (not for the repo).
# Runs a sandbox copy of the real script with only line 1 (#Requires -RunAsAdministrator) removed.
BeforeAll {
    $real = 'C:\Users\aliev\Git\Orchestrator\OZO-Windows-Event-Log-Provider-Setup\ozo-windows-event-log-provider-setup.ps1'
    $lines = Get-Content -LiteralPath $real
    if ($lines[0] -ne '#Requires -RunAsAdministrator') { throw 'Unexpected line 1' }
    $script:SUT = Join-Path $PSScriptRoot 'sut-copy.ps1'
    $body = @($lines[1..($lines.Count - 1)])
    if ($env:OZO_STRICT -eq '1') { $body = @($body[0..33]) + 'Set-StrictMode -Version Latest' + @($body[34..($body.Count - 1)]) }
    Set-Content -LiteralPath $script:SUT -Value $body -Encoding UTF8
    $script:RealPF = $env:ProgramFiles
    # Extract the payloads from the real script by AST, to seed "unchanged" files exactly as the script writes them
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($real, [ref]$null, [ref]$null)
    $assign = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Parent -is [System.Management.Automation.Language.NamedBlockAst] }, $false)
    foreach ($a in $assign) {
        $name = $a.Left.Child.VariablePath.UserPath
        if ($name -in 'dllx64Base64','manifestXML') { Set-Variable -Scope Script -Name $name -Value $a.Right.Expression.Value }
    }

    function New-FakeMachine {
        param([Boolean]$Registered = $false, [Object[]]$Arch = @(9), [Boolean]$ModInstalled = $true, [Boolean]$ModImported = $false, [Boolean]$WevtFails = $false)
        $global:R = @{
            Registered = $Registered; Arch = $Arch; ModInstalled = $ModInstalled; ModImported = $ModImported; WevtFails = $WevtFails
            Wevt = [System.Collections.Generic.List[Object]]::new(); Events = [System.Collections.Generic.List[Object]]::new(); Mod = [System.Collections.Generic.List[String]]::new()
        }
        $pf = Join-Path $TestDrive ('pf-' + [Guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $pf
        $env:ProgramFiles = $pf
        $script:Dir = Join-Path $pf 'One Zero One\OZO-Windows-Event-Log-Provider'
        $script:Dll = Join-Path $script:Dir 'ozo-messages.dll'
        $script:Man = Join-Path $script:Dir 'ozo-messages.man'
    }
    function Set-InstalledFiles {
        param([Switch]$DllDiffers, [Switch]$ManifestDiffers, [Switch]$NoManifest)
        $null = New-Item -ItemType Directory -Path $script:Dir -Force
        $bytes = [Convert]::FromBase64String($script:dllx64Base64)
        if ($DllDiffers) { $bytes[200] = $bytes[200] -bxor 0xFF }
        [IO.File]::WriteAllBytes($script:Dll, $bytes)
        if (-not $NoManifest) {
            $m = $script:manifestXML; if ($ManifestDiffers) { $m = $m -replace '%1%r%2', '%1 %2' }
            $m | Out-File -FilePath $script:Man
        }
    }
    function Invoke-Sut {
        param([Switch]$Remove, [Switch]$WhatIf, [Switch]$KeepGlobal)
        if (-not $KeepGlobal) { Remove-Variable -Name oesConfiguration -Scope Global -ErrorAction SilentlyContinue }
        $script:Errs = @(); $script:Threw = $null
        try { $out = & $script:SUT -Remove:$Remove -WhatIf:$WhatIf 2>&1; $script:Errs = @($out | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) }
        catch { $script:Threw = $_ }
        $script:Msgs = @($global:R.Events | ForEach-Object { $_.Payload })
        Write-Host ("    wevtutil: [" + (($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] + $(if ($_.WhatIf) { '(WhatIf)' }) }) -join ', ') + "]  modules: [" + ($global:R.Mod -join ', ') + "]  errors: " + $script:Errs.Count + $(if ($script:Threw) { '  THREW: ' + $script:Threw }))
        foreach ($e in $script:Errs) { Write-Host ('      error: ' + $e.Exception.Message) }
    }
    function Get-SutEvents { param([String]$Like) @($global:R.Events | Where-Object { $_.Payload -like $Like }) }
}
AfterAll { $env:ProgramFiles = $script:RealPF; Remove-Variable -Name R, oesConfiguration -Scope Global -ErrorAction SilentlyContinue }

Describe 'ozo-windows-event-log-provider-setup.ps1 (sandbox copy, fake machine)' {
    BeforeEach {
        Mock Get-CimInstance { $global:R.Arch | ForEach-Object { [PSCustomObject]@{ Architecture = [UInt16]$_ } } }
        Mock Get-WinEvent { if ($global:R.Registered) { [PSCustomObject]@{ Name = 'One Zero One' } } else { throw [System.Exception]::new('There is not an event provider on the localhost computer that matches "One Zero One".') } }
        Mock New-WinEvent { $global:R.Events.Add([PSCustomObject]@{ Provider = $ProviderName; Id = $Id; Payload = ($Payload -join ' | ') }) }
        Mock Start-Process {
            $a = [String]$ArgumentList; $global:R.Wevt.Add([PSCustomObject]@{ Args = $a; WhatIf = [Boolean]$WhatIfPreference })
            if ($global:R.WevtFails) { return }
            switch -Wildcard ($a) { 'im *' { $global:R.Registered = $true } 'um *' { $global:R.Registered = $false } }
        }
        Mock Get-Module -ParameterFilter { $Name -contains 'OZOLogger' } {
            if ($ListAvailable) { if ($global:R.ModInstalled) { [PSCustomObject]@{ Name = 'OZOLogger' } } }
            elseif ($global:R.ModImported) { [PSCustomObject]@{ Name = 'OZOLogger' } }
        }
        Mock Update-Module { $global:R.Mod.Add("Update $Name") }
        Mock Install-Module { $global:R.Mod.Add("Install $Name") }
    }

    Context 'Truth table' {
        It 'T1 fresh machine, no -Remove: installs (im, sl), writes both files' {
            New-FakeMachine; Invoke-Sut
            ($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] }) -join ',' | Should -Be 'im,sl'
            $global:R.Registered | Should -BeTrue
            Test-Path -LiteralPath $script:Dll | Should -BeTrue
        }
        It 'T2 idempotence: a second run changes nothing (no wevtutil calls, no writes)' {
            New-FakeMachine; Invoke-Sut
            $global:R.Wevt.Clear(); $before = (Get-Item -LiteralPath $script:Dll).LastWriteTimeUtc
            Start-Sleep -Milliseconds 50; Invoke-Sut
            $global:R.Wevt.Count | Should -Be 0
            (Get-Item -LiteralPath $script:Dll).LastWriteTimeUtc | Should -Be $before
        }
        It 'T3 provider registered, DLL on disk differs from payload: updates (um, im, sl) and replaces the DLL' {
            New-FakeMachine -Registered $true; Set-InstalledFiles -DllDiffers; Invoke-Sut
            ($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] }) -join ',' | Should -Be 'um,im,sl'
            [Convert]::ToBase64String([IO.File]::ReadAllBytes($script:Dll)) | Should -BeExactly $script:dllx64Base64
        }
        It 'T4 provider registered, manifest on disk differs: updates (um, im, sl)' {
            New-FakeMachine -Registered $true; Set-InstalledFiles -ManifestDiffers; Invoke-Sut
            ($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] }) -join ',' | Should -Be 'um,im,sl'
        }
        It 'T5 provider registered, -Remove: unregisters (um only) and removes its files' {
            New-FakeMachine -Registered $true; Set-InstalledFiles; Invoke-Sut -Remove
            ($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] }) -join ',' | Should -Be 'um'
            $global:R.Registered | Should -BeFalse
            Test-Path -LiteralPath $script:Dir | Should -BeFalse -Because 'removal should not leave files in Program Files'
        }
        It 'T6 provider NOT registered, -Remove: does nothing' {
            New-FakeMachine -Registered $false; Invoke-Sut -Remove
            $global:R.Wevt.Count | Should -Be 0
            $global:R.Registered | Should -BeFalse
        }
        It 'T7 provider registered, -Remove, install folder missing: still unregisters, and says so honestly' {
            New-FakeMachine -Registered $true; Invoke-Sut -Remove
            ($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] }) -join ',' | Should -Be 'um'
            $script:Errs.Count | Should -Be 0
        }
        It 'T8 wevtutil im fails on a fresh machine: no success message' {
            New-FakeMachine -WevtFails $true; Invoke-Sut
            $global:R.Registered | Should -BeFalse
            @(Get-SutEvents '*Thank you for installing*').Count | Should -Be 0
        }
        It 'T9 ARM64 (Architecture 12): rejected, nothing changed, Error event' {
            New-FakeMachine -Arch 12; Invoke-Sut
            $global:R.Wevt.Count | Should -Be 0
            @($global:R.Events | Where-Object Id -eq 1002).Count | Should -BeGreaterThan 0
        }
        It 'T10 two-socket x64 (Architecture 9, 9): treated as x64 and installs' {
            New-FakeMachine -Arch 9, 9; Invoke-Sut
            ($global:R.Wevt | ForEach-Object { ($_.Args -split ' ')[0] }) -join ',' | Should -Be 'im,sl'
        }
        It 'T11 registered provider but DLL locked during update: provider must not be left unregistered' {
            New-FakeMachine -Registered $true; Set-InstalledFiles -NoManifest   # manifest missing => manifestChanged => update path
            $lock = [IO.File]::Open($script:Dll, 'Open', 'Read', 'Read')   # readers allowed, writers blocked (like a loaded image)
            try { Invoke-Sut } finally { $lock.Dispose() }
            $global:R.Registered | Should -BeTrue
        }
    }

    Context '-WhatIf' {
        It 'W1 fresh machine with -WhatIf: no wevtutil call and no file writes' {
            New-FakeMachine; Invoke-Sut -WhatIf
            $global:R.Wevt.Count | Should -Be 0
            Test-Path -LiteralPath $script:Dll | Should -BeFalse
        }
        It 'W2 files left by an earlier -Remove, provider unregistered, -WhatIf: DLL untouched, no wevtutil' {
            New-FakeMachine; Set-InstalledFiles -DllDiffers
            $before = [IO.File]::ReadAllBytes($script:Dll)
            Invoke-Sut -WhatIf
            [Convert]::ToBase64String([IO.File]::ReadAllBytes($script:Dll)) | Should -BeExactly ([Convert]::ToBase64String($before))
            $global:R.Wevt.Count | Should -Be 0
        }
    }

    Context 'OZOLogger install (functional only)' {
        It 'M1 OZOLogger installed but not imported (normal fresh powershell.exe): updated' {
            New-FakeMachine -ModInstalled $true -ModImported $false; Invoke-Sut
            $global:R.Mod -join ',' | Should -Be 'Update OZOLogger'
        }
        It 'M2 OZOLogger not installed: installed' {
            New-FakeMachine -ModInstalled $false -ModImported $false; Invoke-Sut
            $global:R.Mod -join ',' | Should -Match 'Install OZOLogger'
        }
        It 'M3 OZOLogger imported in the session: updated' {
            New-FakeMachine -ModInstalled $true -ModImported $true; Invoke-Sut
            $global:R.Mod -join ',' | Should -Be 'Update OZOLogger'
        }
        It 'M4 provider already registered and unchanged (skip path): OZOLogger still ensured (D3)' {
            New-FakeMachine -Registered $true -ModInstalled $false; Set-InstalledFiles; Invoke-Sut
            $global:R.Mod -join ',' | Should -Match 'Install OZOLogger'
        }
    }

    Context 'Global state' {
        It 'G1 the script leaves no global behind' {
            New-FakeMachine; Invoke-Sut
            Get-Variable -Name oesConfiguration -Scope Global -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        }
        It 'G2 a failed construction does not reuse the previous run''s configuration' {
            New-FakeMachine; Invoke-Sut                     # leaves a valid global
            $global:R.Wevt.Clear(); $global:R.Registered = $false; $global:R.Arch = @(9, 9)
            Invoke-Sut -KeepGlobal                          # constructor should fail on the array
            $global:R.Wevt.Count | Should -Be 0
        }
    }
}
