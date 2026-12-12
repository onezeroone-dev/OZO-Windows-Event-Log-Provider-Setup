[CmdletBinding(SupportsShouldProcess = $true)]
param([Switch]$Flag)
Class SpikeConfig {
    [String] $Seen
    SpikeConfig() { $this.Seen = (Get-CimInstance -ClassName CIM_Processor).Architecture; Write-Probe -Message 'from ctor' }
}
Class SpikeMain {
    SpikeMain() { $this.Run() }
    Hidden [Void] Run() { Start-Process -FilePath 'C:\nonexistent\wevtutil.exe' -ArgumentList 'im x' -Wait -NoNewWindow; Install-Module -Name NotARealModuleXyz }
}
Function Write-Probe { param([String]$Message) New-WinEvent -ProviderName 'Spike' -Id 1 -Payload $Message }
$Global:spikeCfg = [SpikeConfig]::new()
[SpikeMain]::new() | Out-Null
