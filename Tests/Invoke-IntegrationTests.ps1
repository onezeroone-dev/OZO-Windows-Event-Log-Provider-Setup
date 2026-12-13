<#
    .SYNOPSIS
    Runs the ozo-windows-event-log-provider-setup integration tests on the lab client VM.
    .DESCRIPTION
    The integration tests run the real script, elevated: they register, update and remove the real "One Zero One" provider and install OZOLogger. Run them only on the lab client VM, when asked. The script refuses to run unless the session is elevated, it is Windows PowerShell 5.1, and LabComputerName matches this computer's name; it also refuses the human's workstation.

    It writes the tests' observations (whether the Event Log service maps the DLL, what wevtutil um leaves in the registry, whether OZOLogger was installed) to a findings file and prints its path. It exits with 0 only when every test passed.

    Before a run, move the OZOLogger folder out of C:\Program Files\WindowsPowerShell\Modules. Test I9 counts only an OZOLogger 1.2.1 that this run installed, or a warning from this run that the Gallery or the NuGet provider couldn't be reached, so it fails if OZOLogger is left there. To exercise the NuGet provider install as well, also move the all-users NuGet provider (C:\Program Files\PackageManagement\ProviderAssemblies\nuget) aside.
    .PARAMETER LabComputerName
    This computer's name, typed out, as confirmation that this is the lab machine.
    .PARAMETER Output
    Specifies the Pester output verbosity. The default is Detailed.
    .EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-IntegrationTests.ps1 -LabComputerName <the lab client's name>
#>
[CmdletBinding()]
Param (
    [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$LabComputerName,
    [Parameter(Mandatory = $false)][ValidateSet("None", "Normal", "Detailed", "Diagnostic")][String]$Output = "Detailed"
)
# Determine if this is the named lab machine, and not the human's workstation
If ($LabComputerName -ne $env:COMPUTERNAME -or $env:COMPUTERNAME -eq "ZA-XPS-8940") {
    Write-Error -Message ("Refusing to run: this computer is " + $env:COMPUTERNAME + ". Run the integration tests only on the lab client VM, naming it with -LabComputerName.") -ErrorAction Continue
    exit 1
}
# Determine if the session is elevated
If ((New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -eq $false) {
    Write-Error -Message "Run the integration tests in an elevated Windows PowerShell 5.1 session." -ErrorAction Continue
    exit 1
}
# Determine if this is Windows PowerShell 5.1
If ($PSVersionTable.PSEdition -ne "Desktop") {
    Write-Error -Message "Run the integration tests in Windows PowerShell 5.1." -ErrorAction Continue
    exit 1
}
Import-Module -Name Pester -MinimumVersion 5.5.0 -ErrorAction Stop
# Tell the test file which machine it may run on, and where to write findings
$Findings = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ("ozo-wel-integration-findings-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".txt")
[Environment]::SetEnvironmentVariable("OZO_WEL_INTEGRATION", $env:COMPUTERNAME, "Process")
[Environment]::SetEnvironmentVariable("OZO_WEL_FINDINGS", $Findings, "Process")
Try {
    $Configuration = New-PesterConfiguration
    $Configuration.Run.Path = Join-Path -Path $PSScriptRoot -ChildPath "Integration"
    $Configuration.Run.PassThru = $true
    $Configuration.Filter.Tag = @("Integration")
    $Configuration.Output.Verbosity = $Output
    $Result = Invoke-Pester -Configuration $Configuration
} Finally {
    [Environment]::SetEnvironmentVariable("OZO_WEL_INTEGRATION", $null, "Process")
    [Environment]::SetEnvironmentVariable("OZO_WEL_FINDINGS", $null, "Process")
}
Write-Output ("Findings: " + $Findings)
# Determine if the run did not pass
If ($Result.Result -ne "Passed") {
    exit ([Math]::Max(1, ($Result.FailedCount + $Result.FailedContainersCount + $Result.FailedBlocksCount)))
}
exit 0
