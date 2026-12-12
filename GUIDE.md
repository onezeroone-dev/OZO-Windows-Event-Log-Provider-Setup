# OZO Windows Event Log Provider Usage Guide

<img src="ozo-windows-event-log-provider.png" alt="Event Viewer with Applications and Services Logs, One Zero One, Operational selected. The log lists Information and Warning events from the One Zero One source, with event IDs 1000 and 1001. Event 1000 is open: its first line is the script name, ozo-windows-event-log-provider-setup.ps1, and its second line is the message." width="600">

_Windows Event Viewer, showing the One Zero One Operational log._

## Overview
To see the _One Zero One_ log, open Windows Event Viewer and go to _Applications and Services Logs > One Zero One > Operational_. The provider has three event IDs and no categories. To install the provider, see the [README](README.md).

## Event IDs
|Event ID|Display Name|Message format|
|--------|------------|--------------|
|`1000`|Information|`%1`<br>`%2`|
|`1001`|Warning|`%1`<br>`%2`|
|`1002`|Error|`%1`<br>`%2`|

## Log size and retention
The setup script makes the log at least 20 MB. When it's full, the newest events overwrite the oldest (the Windows default, called circular logging), so the log keeps the most recent 20 MB of events. If an administrator has set a larger size, the script keeps it, also when it updates the provider. The script never changes the retention setting, so if an administrator has chosen to archive or keep full logs instead, that choice stays.

Removing the provider with `-Remove` leaves the log's events in its `.evtx` file in `%SystemRoot%\System32\winevt\Logs`.

## Who can write to the log
**Any local user can write to the One Zero One log, and read it.** That's how Windows sets up a log like this one, and One Zero One scripts that run as standard users need it, so the setup script doesn't restrict it. It means:

- **An event's text doesn't prove which script wrote it.** The first line, the script's name, is whatever the writer put there, so anyone who can sign in to the computer, or any program running there, can add events that look like they came from a One Zero One script. Don't treat these events as proof for a security audit, and don't let other tools act on them automatically without checking.
- **Don't write secrets to the log.** Anyone who can sign in to the computer can read it, so never log passwords, keys or tokens, and log only the personal data, such as user names, that you need.

## Writing to the Provider
You can write to this provider with any language that supports [Event Tracing for Windows](https://learn.microsoft.com/en-us/archive/msdn-magazine/2007/april/event-tracing-improve-debugging-and-performance-tuning-with-etw).

### PowerShell Example
The easiest way to use this provider is the companion [`OZOLogger`](https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module/blob/main/README.md) module, which the setup script installs with the provider. Assign the result of `New-OZOLogger` to a variable, then pass a _Message_ and a _Level_ to the _Write_ method of that object. The _Write_ method inserts the running `.ps1` script's name as `%1` and your _Message_ as `%2`, and turns the _Level_ into the matching event ID.

```powershell
Import-Module OZOLogger
$ozoLoggerObject = New-OZOLogger
$ozoLoggerObject.Write("This is a test message.","Information")
```

You can also write to the provider with the `New-WinEvent` cmdlet. Give it two strings, which are inserted as `%1` and `%2` (see the Event ID table above):

```powershell
New-WinEvent -ProviderName "One Zero One" -Id 1000 -Payload "This is line one.","This is line two."
```
