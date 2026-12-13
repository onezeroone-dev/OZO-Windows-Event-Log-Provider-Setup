$real = 'C:\Users\aliev\Git\Orchestrator\OZO-Windows-Event-Log-Provider-Setup\ozo-windows-event-log-provider-setup.ps1'
$lines = Get-Content -LiteralPath $real
$stubs = @'
# --- REPRO STUBS (script scope, so they shadow the real commands) ---
function Get-CimInstance { param($ClassName) $env:OZO_ARCH -split ',' | ForEach-Object { [PSCustomObject]@{ Architecture = [UInt16]$_ } } }
function Get-WinEvent { param($ListProvider, $ErrorAction) if ($env:OZO_REG -eq '1') { 'One Zero One' } else { throw 'no provider' } }
function New-WinEvent { param($ProviderName, $Id, $Payload, $ErrorAction) [Console]::WriteLine("EVENT $Id $($Payload -join ' | ')") }
function Start-Process { param($FilePath, $ArgumentList, [Switch]$NoNewWindow, [Switch]$Wait) [Console]::WriteLine("STUB wevtutil $ArgumentList") }
function Get-Module { param($Name, [Switch]$ListAvailable) }
function Update-Module { param($Name, $ErrorAction) [Console]::WriteLine("STUB Update-Module $Name") }
function Install-Module { param($Name, $ErrorAction) [Console]::WriteLine("STUB Install-Module $Name") }
'@
# Insert the stubs after the param block (line 35 of the real file), dropping line 1
$out = @($lines[1..34]) + $stubs + @($lines[35..($lines.Count - 1)])
Set-Content -LiteralPath (Join-Path $PSScriptRoot 'sut-stubbed.ps1') -Value $out -Encoding UTF8
