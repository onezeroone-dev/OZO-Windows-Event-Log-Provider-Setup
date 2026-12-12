Import-Module PowerShellGet -ErrorAction Stop
Import-Module Pester -MinimumVersion 6.0
$c = New-PesterConfiguration; $c.Run.Path = (Join-Path $PSScriptRoot 'truth-table.Tests.ps1'); $c.Output.Verbosity = 'Detailed'; $c.Run.PassThru = $true
$r = Invoke-Pester -Configuration $c
"RESULT $($PSVersionTable.PSVersion): passed=$($r.PassedCount) failed=$($r.FailedCount)"
