"== $($PSVersionTable.PSVersion)"
'Start-Process supports WhatIf: ' + (Get-Command Start-Process).Parameters.ContainsKey('WhatIf')
'Out-File supports WhatIf: ' + (Get-Command Out-File).Parameters.ContainsKey('WhatIf')
'New-WinEvent positional parameters:'
(Get-Command New-WinEvent).ParameterSets | ForEach-Object { $_.Parameters | Where-Object Position -ge 0 | ForEach-Object { "  $($_.Name) pos $($_.Position) type $($_.ParameterType.Name)" } }
'Binding the fallback call shape against a non-existent provider:'
try { New-WinEvent -ProviderName 'OZO-NoSuchProvider-Repro' -Id 4100 ('a.ps1'),'Script output.','msg' -ErrorAction Stop } catch { "  $($_.Exception.GetType().Name) / $($_.FullyQualifiedErrorId): $($_.Exception.Message)" }
'Event 4100 template field count on Microsoft-Windows-PowerShell:'
((Get-WinEvent -ListProvider Microsoft-Windows-PowerShell).Events | Where-Object Id -eq 4100 | Select-Object -First 1).Template
