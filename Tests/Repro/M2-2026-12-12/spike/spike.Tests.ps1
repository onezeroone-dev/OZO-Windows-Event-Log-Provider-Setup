BeforeAll { $script:Target = Join-Path $PSScriptRoot 'target.ps1' }
Describe 'Pester mocks reach commands called from class methods in a script run with &' {
    BeforeAll {
        Mock Get-CimInstance { [PSCustomObject]@{ Architecture = 42 } }
        Mock New-WinEvent { }
        Mock Start-Process { }
        Mock Install-Module { }
        & $script:Target
    }
    It 'Get-CimInstance from a constructor is mocked' { Should -Invoke Get-CimInstance -Times 1 -Exactly -Scope Describe; $Global:spikeCfg.Seen | Should -Be '42' }
    It 'New-WinEvent from a script function called by a constructor is mocked' { Should -Invoke New-WinEvent -Times 1 -Exactly -Scope Describe -ParameterFilter { $Payload -eq 'from ctor' } }
    It 'Start-Process from a hidden method is mocked' { Should -Invoke Start-Process -Times 1 -Exactly -Scope Describe }
    It 'Install-Module (script-module function) from a hidden method is mocked' { Should -Invoke Install-Module -Times 1 -Exactly -Scope Describe }
}
