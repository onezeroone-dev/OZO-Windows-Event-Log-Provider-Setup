param([String]$Arch, [String]$Reg, [String[]]$SutArgs, [Switch]$TwoRunsSameSession)
$env:ProgramFiles = Join-Path $PSScriptRoot 'pf'; $env:OZO_ARCH = $Arch; $env:OZO_REG = $Reg
if ($env:ProgramFiles -notlike "$env:TEMP*") { throw 'redirect failed; refusing to run' }
$sut = Join-Path $PSScriptRoot 'sut-stubbed.ps1'
if ($TwoRunsSameSession) {
    # First run (valid x64) leaves the global; second run (two sockets) fails construction. No try anywhere.
    $cmd = "`$env:OZO_ARCH='9'; & '$sut'; [Console]::WriteLine('--- second run, two sockets, same session ---'); `$env:OZO_ARCH='9,9'; & '$sut'"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $cmd
} else {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $sut @SutArgs
}
"exit code: $LASTEXITCODE"
