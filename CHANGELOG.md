# OZO Window Event Log Provider Setup Change Log

## Unreleased

Behaviour changes, in plain words (the version number is decided at release):

- **Exit codes:** the script now exits with 1 when it fails and 0 when it succeeds. Before, it always exited with 0, even when it failed. It fails, for example, when `wevtutil` reports an error, on an unsupported processor such as ARM64, when the processor can't be read, when an unexpected error happens, or when the downloaded OZOLogger fails its signature check.
- **`-Remove`** now also deletes `ozo-messages.dll`, `ozo-messages.man` and the provider's folder in Program Files (`One Zero One\OZO-Windows-Event-Log-Provider`), and the `One Zero One` folder above it when that is empty. It leaves the event log file (the log's history) alone. If a file can't be deleted because Windows is still using it, that is a warning, not a failure. On a machine without the provider, `-Remove` now says there is nothing to remove and exits with 0; before, it installed the provider.
- **Updates:** a machine whose installed DLL or manifest differs from this version's is now updated. Before, an existing installation was never updated. The new files are written and put in place before the old provider is unregistered, so a failed update leaves the old provider working.
- **The manifest file** is now written as an exact copy of `ozo-messages.man`. Version 1.0.1 wrote it in a different text encoding, so a machine set up with 1.0.1 is updated once, the first time this version runs, and is left alone after that.
- **`-WhatIf`** now changes nothing; before, it still registered the provider and wrote files. **`-Confirm`** now asks before it installs, updates or removes the provider, changes the log's settings or installs OZOLogger.
- **OZOLogger** is now checked on every run (but not with `-Remove`), including when the provider is already up to date. The script installs exactly version 1.2.1, for all users, only from the PowerShell Gallery, and only after checking that every file is signed by One Zero One's code-signing certificate. It no longer updates OZOLogger to whatever is newest. If a newer OZOLogger is already installed for all users, it is left alone. If the Gallery can't be reached, the script logs a warning and still exits with 0; if the signature or version check fails, it installs nothing and exits with 1.
- **The One Zero One log** is now at least 20 MB (it was 1 MB). A larger size that an administrator set is kept, also through updates. If the log has been disabled, the script enables it again and logs a warning.
- **32-bit PowerShell on 64-bit Windows:** the script now runs itself again in 64-bit Windows PowerShell and passes on its exit code. Before, it put the DLL where the event log service doesn't look.
- **PowerShell 7:** the script now requires Windows PowerShell 5.1 and refuses to run in PowerShell 7.
- **Servers with two or more processors** are now supported; before, the script failed on them.
- The script finds `wevtutil.exe` and Program Files through Windows rather than through environment variables, and no longer leaves a global variable behind in the session that ran it.

|Date|Version|Comment|
|----|-------|-------|
|2024-Dec-15|1.0.1|Corrected DLL and manifest path in manifest XML.|
|2024-Dec-13|1.0.0|Initial release.|
