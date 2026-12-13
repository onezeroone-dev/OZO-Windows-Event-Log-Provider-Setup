# Sources

| Source | Accessed | What it established | Status |
|---|---|---|---|
| [../ozo-windows-event-log-provider-setup.ps1](../ozo-windows-event-log-provider-setup.ps1) | 2026-12-04 | Behaviour, classes, embedded DLLs and manifest (v1.0.1) | Current |
| [../README.md](../README.md), [../GUIDE.md](../GUIDE.md), [../MANIFEST.md](../MANIFEST.md), [../CHANGELOG.md](../CHANGELOG.md) | 2026-12-04 | Usage, provider contract, build procedure, history | Current |
| [../ozo-messages.man](../ozo-messages.man), [../ozo-messages-compile.cmd](../ozo-messages-compile.cmd), [../.gitignore](../.gitignore) | 2026-12-04 | Manifest source matches the embedded copy; build outputs not committed | Current |
| `Invoke-ScriptAnalyzer` 1.25.0 output | 2026-12-04 | Lint baseline in KNOWLEDGE.md | Current |
| Local behaviour check of `Compare-Object ... -eq $true` in pwsh 7.6.10 and powershell 5.1 | 2026-12-04 | The change-detection expression is always falsy | Current |
| `~/Git/Orchestrator/claude/CLAUDE.md`, `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` | 2026-12-04 | Testing standard, compatibility rule, lab client VM | Current |
| [Win32_Processor](https://learn.microsoft.com/windows/win32/cimwin32prov/win32-processor) (linked from the script) | not fetched | Architecture codes 0/9/12 | To confirm in M2 |
| [reviews/m2-code-review-2026-12-12.md](reviews/m2-code-review-2026-12-12.md) | 2026-12-12 | Confirmed bugs with repros; testability spike (Pester mocks reach class methods) | Current |
| [reviews/security-review-2026-12-12.md](reviews/security-review-2026-12-12.md) | 2026-12-12 | Security findings; DLLs rebuild identically from `ozo-messages.man`; PowerShellGet 2.2.5 defaults to CurrentUser scope | Current |
| [reviews/linny-lab-checks-2026-12-12.md](reviews/linny-lab-checks-2026-12-12.md) | 2026-12-12 | Mapped DLL can't be overwritten but can be renamed; 1 MB is the schema minimum; bitness doesn't matter; Microsoft Learn sources inside | Current (two lab questions open) |
| `~/Git/Orchestrator/claude/knowledge/verified-module-upgrade.md` | 2026-12-12 | Save, verify signatures, then copy: the model for the OZOLogger install (D6) | Current |
| [OneGet/oneget](https://github.com/OneGet/oneget) source, PackageManagement 1.1 to 1.4 (`BootstrapRequest.cs:196-215, 276-278`, `ProviderServicesImpl.cs:167-188`) and the live bootstrap feed (`cdn.oneget.org`) | 2026-12-12 | The NuGet provider bootstrap has no signature check and checks a hash only if the feed lists one (it doesn't); only HTTPS protects it. The in-box 1.0.0.1 has no published source | Current; basis of D15, supersedes the inference behind D11 N2 |
| [reviews/security-review-3-2026-12-12.md](reviews/security-review-3-2026-12-12.md) | 2026-12-12 | PaulBlart's third read: R1 NuGet bootstrap HTTPS-only (Low), R2 junction guard | Current |
| [reviews/integration-run-2-2026-12-12.md](reviews/integration-run-2-2026-12-12.md) | 2026-12-12 | 13 of 13 integration tests pass on the lab client; NuGet 2.8.5.208 DLL hash and Microsoft signer from a fresh download; F1-F4 | Current (F1/F2 fixed, lab rerun pending) |
