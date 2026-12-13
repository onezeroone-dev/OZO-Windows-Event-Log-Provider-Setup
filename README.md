# OZO Windows Event Log Provider Setup

Installs, updates or removes the One Zero One Windows event log provider.

To write to the provider from your own scripts, see the [usage guide](GUIDE.md).

## Description
The `ozo-windows-event-log-provider-setup` script installs the _One Zero One_ Windows event log provider. A provider is what lets a program write its own named events to the Windows Event Log. This one adds the log _Applications and Services Logs > One Zero One > Operational_, which the [OZOLogger](https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module/blob/main/README.md) module and other One Zero One scripts write to. It's for administrators who run One Zero One scripts and want their messages in one place.

The script:

1. Writes a message DLL and an instrumentation manifest (`ozo-messages.dll` and `ozo-messages.man`), both embedded in the script, to `One Zero One\OZO-Windows-Event-Log-Provider` in Program Files.
1. Registers them with `wevtutil`, the Windows Event Log command-line tool.
1. Enables the One Zero One log with a maximum size of at least 20 MB. When the log is full, the newest events overwrite the oldest.
1. Makes sure that version 1.2.1 of the OZOLogger module is installed for all users. If it isn't, the script downloads it from the PowerShell Gallery and checks its signatures and file hashes before installing it. The download needs the NuGet package provider, which the script installs for all users if it's missing.

You can run the script again at any time. If the installed files differ from the ones in the script, it updates them. If they're current, it changes nothing, except to enable the log if it was disabled, to grow it to 20 MB if it's smaller, and to delete old copies of the files that an earlier update couldn't delete because Windows was still using them. It never makes the log smaller than an administrator set it, and never changes its retention setting.

With `-Remove`, the script unregisters the provider and deletes its files instead. See [What -Remove deletes](#what--remove-deletes).

## Prerequisites
- Windows on an x86 or x64 processor. ARM64 isn't supported.
- **Windows PowerShell 5.1**, in an elevated (_Run as Administrator_) session. PowerShell 7 refuses to run the script, because it requires the Desktop edition (`#Requires -PSEdition Desktop`).
- Access to the [PowerShell Gallery](https://learn.microsoft.com/powershell/gallery/overview), to download OZOLogger the first time. Without it, the provider is still installed; see [Exit codes](#exit-codes).
- The NuGet package provider, which PowerShellGet needs to download from the Gallery. If it's missing, the script installs it for all users, without asking. PowerShell downloads it from Microsoft over HTTPS, as it does the first time `Install-Module` is used on a computer; unlike OZOLogger, its signature and hash aren't checked. If installing it fails, the event log provider is still installed, but OZOLogger isn't, and the script exits with 1; the warning in the log gives the command that installs NuGet.

## Installation
This script is published to the PowerShell Gallery. In an Administrator Windows PowerShell session, run:

```powershell
Install-Script -Name ozo-windows-event-log-provider-setup
```

### Upgrading from version 1.0.1
- **The first run reinstalls the provider once.** Version 1.0.1 wrote the manifest in a different text encoding, so the new version sees it as changed, unregisters the provider and registers it again. Later runs leave it alone.
- **The One Zero One log grows from 1 MB to 20 MB.**
- **Failures now exit with 1.** Version 1.0.1 always exited with 0. If you call the script from another script or a deployment tool, check its exit code.
- **PowerShell 7 is refused.** Run the script in Windows PowerShell 5.1.
- **`-Remove` now deletes the files too,** and does nothing on a computer without the provider. Version 1.0.1 installed the provider instead.
- **The NuGet package provider may be installed for all users,** if it's missing, so that OZOLogger can be downloaded.

The [change log](CHANGELOG.md) lists every change.

## Syntax
```powershell
ozo-windows-event-log-provider-setup
    [-Remove]
    [-WhatIf]
    [-Confirm]
    [<CommonParameters>]
```

## Parameters
|Parameter|Description|
|---------|-----------|
|`Remove`|Unregisters the One Zero One provider and deletes its DLL, its manifest and its folder in Program Files. The log's events and the OZOLogger module are left in place. On a computer without the provider, the script reports that there is nothing to remove and exits with 0. If the provider's folder is still there because an earlier run with `-Remove` couldn't delete it, the script deletes the folder instead and exits with 0. If the provider's folder, or the `One Zero One` folder above it, is a link or junction, or the script can't tell, it deletes neither and logs a warning; it still exits with 0. See [What -Remove deletes](#what--remove-deletes).|
|`WhatIf`|Shows what would happen if the script runs. The script doesn't change the computer, but it still reads the provider's state, runs its checks and logs its messages.|
|`Confirm`|Prompts you for confirmation before the script installs, updates or removes the provider, changes the log's settings or installs OZOLogger.|

## Examples
### Example 1: Install or update the provider
```powershell
ozo-windows-event-log-provider-setup
```

Installs the One Zero One provider, or updates it if the installed files differ, and makes sure that OZOLogger 1.2.1 is installed for all users.

### Example 2: Remove the provider
```powershell
ozo-windows-event-log-provider-setup -Remove
```

Unregisters the provider and deletes its files, leaving the log's events in place.

### Example 3: Show what would change
```powershell
ozo-windows-event-log-provider-setup -WhatIf
```

Shows what the script would install, update or change, without changing anything.

## What -Remove deletes
`-Remove` unregisters the provider, then deletes:

- `ozo-messages.dll` and `ozo-messages.man`
- their folder, `One Zero One\OZO-Windows-Event-Log-Provider`, in Program Files
- the `One Zero One` folder above it, if nothing else is in it

**It leaves the log's history:** the events already written stay in the log's `.evtx` file in `%SystemRoot%\System32\winevt\Logs` until you delete that file. It also leaves OZOLogger installed. Windows can go on using the DLL for a few seconds after the provider is unregistered, so if a file can't be deleted, the script waits 2 seconds and tries once more. If it still can't, the script logs a warning and still exits with 0, because the provider itself is gone; run the script with `-Remove` again later to delete the folder.

**It doesn't delete through a link or junction.** If either folder is a link or junction, or the script can't tell, it deletes neither folder, logs a warning and still exits with 0, because deleting through the link could delete files somewhere else. Check where the link points; if you delete it by hand, delete only the link, not the folder it points to.

## OZOLogger
The script installs exactly version 1.2.1 of OZOLogger, for all users, in `Program Files\WindowsPowerShell\Modules`. It downloads it only from the PowerShell Gallery, and installs it only after checking that every code file is signed with the maintainer's code-signing certificate, whose thumbprint is pinned in the script, that each code file's SHA256 hash matches the one pinned in the script, and that the module declares version 1.2.1. It never uses `Install-Module` or `Update-Module`. If a newer OZOLogger is already installed for all users, the script leaves it alone without checking it. A new OZOLogger release needs a new release of this script to raise the pinned version and its file hashes.

**A copy of OZOLogger installed for one user hides the all-users copy.** PowerShell looks in your own `Documents\WindowsPowerShell\Modules` folder first, so `Import-Module OZOLogger` loads a per-user copy instead of the one that this script installed and checked. To see which copies are installed, run:

```powershell
Get-Module -Name OZOLogger -ListAvailable | Select-Object -Property Name, Version, ModuleBase
```

## 32-bit Windows PowerShell
On 64-bit Windows, 32-bit Windows PowerShell sees the 32-bit Program Files and System32 folders, so the DLL would land where the Event Log service doesn't look. When the script finds itself in 32-bit Windows PowerShell on 64-bit Windows, it runs itself again in 64-bit Windows PowerShell, with the same switches, and exits with that run's exit code. The second run uses `-ExecutionPolicy Bypass` for that one process only, because you already chose to run the same file.

## Outputs
### Exit codes
The script uses the One Zero One exit codes.

|Code|Meaning|
|----|-------|
|0|Success. This includes a run that changed nothing, `-Remove` with nothing to remove, a run with `-WhatIf` whose checks passed, and a run where the provider is installed but the PowerShell Gallery couldn't be reached to download OZOLogger. In that last case the script logs a warning; run it again later. If the NuGet package provider is missing too, installing it also fails, and the script exits with 1 instead.|
|1|Failure: for example, `wevtutil` reported an error, the processor isn't x86 or x64, the processor couldn't be read, OZOLogger failed its signature, hash or version check or couldn't be installed, the NuGet package provider that the OZOLogger download needs couldn't be installed, or an unexpected error stopped the script. When only the OZOLogger step failed, the event log provider is installed and its log set up.|
|3010|Not used. The One Zero One code for "restart needed"; this script never needs a restart.|

The script doesn't write objects to the pipeline.

### Messages
Messages are written to the Windows Event Log:

- in _Applications and Services Logs > One Zero One > Operational_, once the provider is registered;
- otherwise, in _Applications and Services Logs > Microsoft > Windows > PowerShell > Operational_, as event 4100.

During an install, update or `-Remove`, Windows PowerShell 5.1 also logs warnings of its own as event 4100 in the PowerShell log, apparently one for each error that the script expects and handles, such as "No provider found with name One Zero One." before the provider is registered. These are expected and don't mean that the script failed; its own messages are the ones described above, and its exit code says whether it succeeded.

Use `-Verbose` to see them in the console as well.

## Notes
Any local user can write to the One Zero One log, and read it. See the [usage guide](GUIDE.md#who-can-write-to-the-log).

## Running the tests
The unit tests need Pester 5.5 or later and run in Windows PowerShell 5.1, in a session that isn't elevated. Every command that reads or changes the machine is faked, so they never register or remove the real provider. From the repository root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

The integration tests register and remove the real provider, so they run only on a lab machine, elevated: `.\Tests\Invoke-IntegrationTests.ps1 -LabComputerName <that machine's name>`.

## Changelog
See the [change log](CHANGELOG.md). To rebuild the message DLLs or change the manifest, see [building the manifest and DLLs](MANIFEST.md). To report a security problem, see the [security policy](SECURITY.md).

## License
Copyright (C) 2024-2026 Andy Lievertz.

This script is free software, released under the [GNU General Public License, version 2 only (GPL-2.0-only)](LICENSE). It comes with no warranty, to the extent permitted by law; see sections 11 and 12 of the licence.

## Trademarks
Microsoft, PowerShell, Visual Studio and Windows are trademarks of the Microsoft group of companies. Claude and Claude Code are trademarks of Anthropic. This project isn't affiliated with, sponsored by or endorsed by either company; their names are used only to identify the software that the script works with or was built with.

## Acknowledgements
Special thanks to my employer, [Sonic Healthcare USA](https://sonichealthcareusa.com), who has supported the growth of my PowerShell skillset and enabled me to contribute portions of my work product to the PowerShell community.

This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Pshelly (PowerShell code review, fixes and tests), PaulBlart (security review), Linny (event log behaviour checks), Commela (comments and documentation), Lawra (licensing review) and Contesta (test audit, mutation testing and the official test runs). The consultant and the agents are all Claude, run with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
