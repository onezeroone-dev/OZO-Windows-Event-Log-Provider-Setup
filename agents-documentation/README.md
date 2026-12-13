# Agent documentation: OZO Windows Event Log Provider Setup

A PowerShell script, published to the PowerShell Gallery as
`ozo-windows-event-log-provider-setup`, that installs (or with `-Remove`,
removes) the "One Zero One" Windows event log provider: it writes an embedded
message DLL and instrumentation manifest to Program Files, registers them with
`wevtutil`, enables the `One Zero One/Operational` channel, and installs the
OZOLogger module that writes to it.

These files carry project state between sessions. They're written for an
agent, but they're readable by the operator. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [SOURCES.md](SOURCES.md): research references.
6. [LOG.md](LOG.md): session history, if you need more context.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): installation, usage and the `-Remove` parameter.
- [../GUIDE.md](../GUIDE.md): how scripts write to the provider (event IDs 1000/1001/1002, OZOLogger and `New-WinEvent` examples).
- [../MANIFEST.md](../MANIFEST.md): how the manifest and DLLs are built (ecmangen, mc, rc, link) and embedded as base64.
- [../ozo-messages.man](../ozo-messages.man) and [../ozo-messages-compile.cmd](../ozo-messages-compile.cmd): manifest source and build commands.
- [../CHANGELOG.md](../CHANGELOG.md): 1.0.0 (2024-Dec-13) and 1.0.1 (2024-Dec-15).
- [../LICENSE](../LICENSE): GNU GPL version 2.

## Contributors

Agents who have worked on this project, with their role. Each handoff adds
anyone new. Commela builds the credits in the repo's root README from this
list, so keep it accurate and don't remove past contributors.

- Claude (consultant): onboarding setup, coordination and release decisions
- Pshelly: PowerShell expert; onboarding plan, code review, fixes and test suite
- PaulBlart: security review
- Linny: event log behaviour checks (DLL locking, removal, channel size, bitness)
- Commela: comments and documentation (M3)
- Lawra: licensing and compliance review (SECURITY.md, licence, credits, CRA note)
- Contesta: test audit, mutation testing and the official test runs (1.1.0)
