# OZO Windows Event Log Provider Manifest and DLL Build
This page is for maintainers. It explains how to change the provider's instrumentation manifest (`ozo-messages.man`), rebuild the message DLLs from it, and embed both in the setup script as base64 (text-encoded binary).

## Required Tools
|Tool|Source|
|----|------|
|`ecmangen.exe`|Windows 10 SDK 10.0.15063.468, from the [Windows SDK archive page](https://developer.microsoft.com/en-us/windows/downloads/sdk-archive); see [How to compile manifest file with MC.exe?](https://stackoverflow.com/questions/27000235/how-to-compile-manifest-file-with-mc-exe)|
|`link.exe`|Visual Studio [command-line build tools](https://visualstudio.microsoft.com/downloads/)|
|`mc.exe`|[Windows SDK](https://developer.microsoft.com/en-us/windows/downloads/windows-sdk)|
|`rc.exe`|[Windows SDK](https://developer.microsoft.com/en-us/windows/downloads/windows-sdk)|

## Procedure
1. Use `ecmangen.exe` to edit the manifest, `ozo-messages.man`, in the repository root (see the related links below). Keep the provider name, GUID, channel, event IDs and levels, and the two string fields: OZOLogger and other One Zero One scripts depend on them, and a unit test checks them.
1. Open the _Visual Studio x64 Native Tools Command Prompt_ in the repository root, then compile the manifest and build the DLL for x86 and x64. `ozo-messages-compile.cmd` runs the same commands.

   ```bat
   mc ozo-messages.man
   rc -r -fo ozo-messages.res ozo-messages.rc
   link -machine:x86 -dll -noentry -out:ozo-messages-x86.dll ozo-messages.res
   link -machine:x64 -dll -noentry -out:ozo-messages-x64.dll ozo-messages.res
   ```

   For future builds, add `/Brepro` to both `link` commands (for example `link /Brepro -machine:x86 ...`). It leaves the time stamp out of the DLL, so the same source always builds the same bytes and the hashes pinned in the tests stay meaningful. The DLLs embedded today were built without it.
1. In Windows PowerShell, from the repository root, convert the DLLs into base64 strings:

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath .\ozo-messages-x86.dll).ProviderPath))
   [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath .\ozo-messages-x64.dll).ProviderPath))
   ```

1. Paste the strings into `ozo-windows-event-log-provider-setup.ps1` as the values of `$dllx86Base64` and `$dllx64Base64`.
1. If you changed `ozo-messages.man`, convert it the same way, from the repository root:

   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath .\ozo-messages.man).ProviderPath))
   ```

   Paste the string into the script as the value of `$manifestBase64`. The script writes these exact bytes to the installed manifest.
1. Update the SHA256 hashes pinned in `Tests\Unit\File.Tests.ps1` for every file that changed (get them with `Get-FileHash`), and run the unit tests (see the [README](README.md#running-the-tests)).
1. Sign the script and publish it to the PowerShell Gallery.

### The embedded manifest's bytes
The embedded copy is `ozo-messages.man` exactly as this repository checks it out: ASCII, **CRLF line endings, no byte order mark (BOM) and no final newline**. Git stores the file with LF line endings and `.gitattributes` turns them into CRLF on checkout, so convert the file from a checkout that uses this repository's `.gitattributes`. A copy with LF line endings, a BOM or a final newline gives different base64, and every installed computer would then reinstall the provider once. The unit tests check that the base64 decodes to the checked-out file byte for byte.

## Related Links
* [How to compile manifest file with MC.exe?](https://stackoverflow.com/questions/27000235/how-to-compile-manifest-file-with-mc-exe)
* [Writing to the event log in .NET - the right way](http://blog.dlgordon.com/2012/06/writing-to-event-log-in-net-right-way.html)
* [Creating an ETW Provider Step by Step](https://kallanreed.com/2016/05/28/creating-an-etw-provider-step-by-step/)
* [Writing to Event Log - the right way](https://cymbeline.ch/index.html%3Fp=239.html)
* [Message Text Files](https://learn.microsoft.com/en-us/windows/win32/eventlog/message-text-files)
* [Windows SDK](https://developer.microsoft.com/en-us/windows/downloads/windows-sdk)
* [Windows SDK archive page](https://developer.microsoft.com/en-us/windows/downloads/sdk-archive)
