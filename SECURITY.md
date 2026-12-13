# Security policy

## Supported versions
Only the latest release of OZO Windows Event Log Provider Setup on the PowerShell Gallery gets security fixes. A fix comes as a new release there; to get it, run `Update-Script -Name ozo-windows-event-log-provider-setup` in an Administrator Windows PowerShell session, then run the script again.

## Reporting a vulnerability
Please report security problems privately, not in a public issue:

- **Preferred:** use GitHub's private vulnerability reporting: on this repository's **Security** tab, select **Report a vulnerability**.
- **Or by email:** alievertz@onezeroone.dev.

Say which release you used, what you found and how to reproduce it. Remove user names, computer names and anything else that identifies people or computers from the logs and screenshots you send. This is a one-person project maintained in spare time: reports are read and answered as soon as possible, but there's no guaranteed response time, and fixes come with no warranty (see [License](README.md#license)).

## Risks accepted by design
Reports about these alone aren't treated as vulnerabilities. The README and the [usage guide](GUIDE.md) say more about each.

- **Any local user can write to the One Zero One log, and read it.** One Zero One scripts that run as standard users need to write to it. So an event's text doesn't prove which script wrote it, and the log can be filled until older events are overwritten. See [Who can write to the log](GUIDE.md#who-can-write-to-the-log).
- **A newer OZOLogger that's already installed for all users is trusted without a check.** The script checks only the version that it installs, 1.2.1.
- **A copy of OZOLogger installed for one user hides the all-users copy** that the script installed and checked. See [OZOLogger](README.md#ozologger).
- **In 32-bit Windows PowerShell on 64-bit Windows, the script runs itself again with `-ExecutionPolicy Bypass`,** for that one process only. See [32-bit Windows PowerShell](README.md#32-bit-windows-powershell).
- **When the NuGet package provider is missing, the script installs it for all users,** because PowerShellGet needs it to download OZOLogger. PowerShell downloads the provider from Microsoft, as it does for any first `Install-Module`, and HTTPS is its only protection: unlike OZOLogger, the provider's signature and hash aren't checked. If it can't be installed, the event log provider is still set up, OZOLogger isn't installed, and the script exits with 1. See [Prerequisites](README.md#prerequisites).
- **The message DLLs embedded in the script aren't signed.** They contain only message text and no code, and the tests pin their SHA256 hashes.

A way around one of these safeguards is still worth reporting: for example, a way to make the script install an OZOLogger that isn't version 1.2.1 or that fails its signature or hash check, a way for a standard user to change the provider's files in Program Files, or a change that the script makes with `-WhatIf`.
