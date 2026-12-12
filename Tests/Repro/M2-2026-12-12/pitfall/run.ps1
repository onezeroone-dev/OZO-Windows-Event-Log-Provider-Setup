param([Switch]$Reverse)
Import-Module Pester -MinimumVersion 6.0
$c = New-PesterConfiguration; $c.Run.Path = (Join-Path $PSScriptRoot 'a.Tests.ps1'); $c.Output.Verbosity='Detailed'
Invoke-Pester -Configuration $c
