"== $($PSVersionTable.PSVersion)"
class Cfg { [String]$x = 'a' }
# Set-Variable as on line 318, at script scope
$Global:cfgRepro = [Cfg]::new()
Set-Variable -Name $Global:cfgRepro -Option ReadOnly
'Set-Variable created a variable named: ' + ((Get-Variable -Scope Script | Where-Object Name -eq 'Cfg').Name)
'Its value is null: ' + ($null -eq (Get-Variable -Name Cfg -Scope Script).Value)
$Global:cfgRepro.x = 'changed'; '$Global:cfgRepro still writable (property): ' + $Global:cfgRepro.x
$Global:cfgRepro = [Cfg]::new(); 'still reassignable: ' + ($null -ne $Global:cfgRepro)
# The "obvious" fix makes a re-run in the same session fail
Set-Variable -Name cfgRepro -Scope Global -Option ReadOnly
try { $Global:cfgRepro = [Cfg]::new(); 'second assignment OK' } catch { 'obvious fix, second run in same session: ' + $_.Exception.Message }
Remove-Variable -Name cfgRepro -Scope Global -Force
# Get-Module without -ListAvailable in a fresh process
'OZOLogger installed (ListAvailable): ' + [Boolean](Get-Module -Name OZOLogger -ListAvailable)
'OZOLogger seen by Get-Module (line 222 form): ' + [Boolean](Get-Module -Name OZOLogger)
# Start-Process -Wait with a failing child
$LASTEXITCODE = 0; $o = Start-Process -FilePath "$env:windir\System32\cmd.exe" -ArgumentList '/c exit 5' -NoNewWindow -Wait
'Start-Process -Wait, child exit 5: output=' + ($null -eq $o) + ' $?=' + $? + ' LASTEXITCODE=' + $LASTEXITCODE
$p = Start-Process -FilePath "$env:windir\System32\cmd.exe" -ArgumentList '/c exit 5' -NoNewWindow -Wait -PassThru
'with -PassThru: ExitCode=' + $p.ExitCode
& "$env:windir\System32\cmd.exe" /c exit 5; 'call operator: LASTEXITCODE=' + $LASTEXITCODE
