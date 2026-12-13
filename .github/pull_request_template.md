## What and why

<!-- What does this change, and what problem does it solve? Link the issue: "Fixes #123". -->

**Affects:** <!-- ferryhand / move-claude / setup.sh / setup.ps1 / a new tool / docs / CI -->

## How I tested it

<!-- The commands you ran, on which OS, with which Bash (and PowerShell) version. -->

## Checklist

<!-- Tick what applies and delete the rest. How to run each check: https://github.com/obezeq/ferryhand/blob/main/CONTRIBUTING.md#running-the-checks -->

- [ ] ShellCheck reports nothing for `bin/*` (not `*.cmd`), `setup.sh` and `tests/*.bash`, at `--severity=style`
- [ ] `bats tests/` passes, and also under Bash 3.2 (macOS `/bin/bash`, or the `bash:3.2` Docker command)
- [ ] Portable: no Bash 4+ features, only flags that GNU, BSD and BusyBox tools share, works in Git Bash
- [ ] Safe: deletes no user data, backs up anything it overwrites, uses no network
- [ ] `setup.ps1` or a `.cmd` shim changed: PSScriptAnalyzer (with `.github/linters/PSScriptAnalyzerSettings.psd1`) reports no warnings and the Pester tests pass
- [ ] `.github/` changed: actionlint and zizmor report nothing
- [ ] New tool: marker line, `--help` and `--version`, `bin/<tool>.cmd`, `tests/<tool>.bats`, `docs/<tool>.md`, README row, issue and PR template lists
- [ ] Docs updated, and an entry added under `## [Unreleased]` in `CHANGELOG.md`
- [ ] Title and commits follow Conventional Commits, scoped to the tool or area: `feat(move-claude): ...`, `fix(setup): ...`
