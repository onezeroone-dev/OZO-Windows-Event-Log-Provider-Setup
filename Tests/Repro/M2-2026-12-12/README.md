# M2 review repros (2026-12-12)

Pshelly's harness and small repros from the M2 code review
(`agents-documentation/reviews/m2-code-review-2026-12-12.md`), moved here from
a temporary folder so they survive. They were written against version 1.0.1
and hard-code paths on the human's workstation; they are evidence, not part of
the test suite, and PSScriptAnalyzer is run without this folder.

The generated copies of the script (`harness\sut-copy.ps1`,
`child\sut-stubbed.ps1`) weren't kept: `harness\truth-table.Tests.ps1` and
`child\build.ps1` make them from the script. To repeat the review against
version 1.0.1, save `git show 11d48c8:ozo-windows-event-log-provider-setup.ps1`
and point them at that copy. The suite's own old-code check is
`Tests\Invoke-UnitTests.ps1 -ScriptPath <copy>`.
