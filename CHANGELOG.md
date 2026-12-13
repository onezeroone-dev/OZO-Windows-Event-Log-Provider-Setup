# OZO Windows Event Log Provider Setup Change Log

## 1.1.0 (2026-Dec-12)

### What to expect when you upgrade
- **The first run reinstalls the provider once.** Version 1.0.1 wrote the manifest in a different text encoding, so on a computer set up with 1.0.1, the first run of this version unregisters the provider and registers it again. After that, the script leaves it alone until its files change.
- **The One Zero One log grows to 20 MB.** It was 1 MB, which filled up after about 1,400 events. When the log is full, the newest events overwrite the oldest, as before. A larger size that an administrator set is kept, also through updates, and the retention setting isn't changed.
- **Failures now exit with 1.** Version 1.0.1 always exited with 0, even when it failed. If you call the script from another script or a deployment tool, check its exit code.
- **PowerShell 7 is refused.** The script requires Windows PowerShell 5.1, and PowerShell 7 now refuses to start it. Run it in Windows PowerShell.
- **The NuGet package provider may be installed for all users.** PowerShellGet needs it to download OZOLogger. When it's missing, the script installs it with `Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers`, without a prompt, so the script also works when started with `-NonInteractive`. PowerShell downloads it from Microsoft over HTTPS, as it does the first time `Install-Module` is used on a computer; unlike OZOLogger, its signature and hash aren't checked. If installing it fails, OZOLogger isn't installed and the script exits with 1.

### Fixed
- **Updates work.** A computer whose installed DLL or manifest differs from this version's is now updated; before, an existing installation was never updated. The new files are put in place before the old provider is unregistered, so a failed update leaves the old provider working.
- **`-Remove` removes.** On a computer without the provider, it now reports that there is nothing to remove and exits with 0; before, it installed the provider. It now also deletes `ozo-messages.dll`, `ozo-messages.man` and the provider's folder in Program Files (`One Zero One\OZO-Windows-Event-Log-Provider`), and the `One Zero One` folder above it if that is empty. It leaves the log's history (its `.evtx` file) and OZOLogger in place. Windows can go on using the DLL for a few seconds after the provider is unregistered, so if a file can't be deleted, the script waits 2 seconds and tries once more; if it still can't, that is a warning, not a failure, and running the script with `-Remove` again later deletes the leftover folder.
- **`-Remove` doesn't delete through a link or junction.** If the provider's folder or the `One Zero One` folder is a link or junction, or the script can't tell, it deletes neither and logs a warning instead, because deleting through the link could delete files somewhere else. A registered provider is still unregistered, and the script exits with 0.
- **`-WhatIf` changes nothing.** Before, it still registered the provider and wrote files. **`-Confirm`** now asks before the script installs, updates or removes the provider, changes the log's settings or installs OZOLogger.
- **OZOLogger is installed.** In a normal run, version 1.0.1 never installed or updated it.
- **32-bit Windows PowerShell on 64-bit Windows:** the script now runs itself again in 64-bit Windows PowerShell and exits with that run's exit code. Before, it put the DLL where the Event Log service doesn't look.
- **Servers with two or more processors** are now supported; before, the script failed on them.
- The script finds `wevtutil.exe` and Program Files through Windows rather than through environment variables, and no longer leaves a global variable behind in the session that ran it.

### Changed
- **The script fails with exit code 1** when, for example, `wevtutil` reports an error, the processor isn't x86 or x64 (ARM64 isn't supported), the processor can't be read, OZOLogger fails its checks or can't be installed, the NuGet package provider that OZOLogger's download needs can't be installed, or an unexpected error happens.
- **OZOLogger is checked on every run** (but not with `-Remove`), including when the provider is already up to date. The script installs exactly version 1.2.1, for all users, only from the PowerShell Gallery, and only after checking that every code file is signed with the maintainer's code-signing certificate, whose thumbprint is pinned in the script, and that each code file matches the SHA256 hash pinned in the script. It no longer updates OZOLogger to whatever is newest. If a newer OZOLogger is already installed for all users, it's left alone, without a check. If the Gallery can't be reached, the script logs a warning and still exits with 0. If the NuGet package provider can't be installed, the script logs a warning that names the command that installs the provider, and exits with 1; the event log provider is already installed and its log set up by then. If a check fails, it installs nothing and exits with 1.
- **A disabled One Zero One log is enabled again,** with a warning. The warning is written after the log is enabled, so that it isn't lost.
- **Files left by an earlier update are cleared on every run.** When Windows was still using the previous DLL during an update, the script leaves a `.old-<id>` copy in the provider's folder; any later run now deletes it, including a run that finds the provider up to date. A file that is still in use is left for the next run, without a warning.
- **The manifest is written as an exact copy of `ozo-messages.man`.**

|Date|Version|Comment|
|----|-------|-------|
|2026-Dec-12|1.1.0|Fixed updates, `-Remove`, `-WhatIf`, exit codes, OZOLogger installation and 32-bit PowerShell; the log grows to 20 MB; PowerShell 7 is refused.|
|2024-Dec-15|1.0.1|Corrected DLL and manifest path in manifest XML.|
|2024-Dec-13|1.0.0|Initial release.|
