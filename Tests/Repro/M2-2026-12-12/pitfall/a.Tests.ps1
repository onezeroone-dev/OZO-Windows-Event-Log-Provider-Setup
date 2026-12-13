Describe 'mock order' {
    It 'filtered Get-Module mock first, then Mock Update-Module' { Mock Get-Module -ParameterFilter { $Name -contains 'X' } { }; { Mock Update-Module { } } | Should -Not -Throw }
    It 'Mock Update-Module with no Get-Module mock' { { Mock Update-Module { } } | Should -Not -Throw }
}
