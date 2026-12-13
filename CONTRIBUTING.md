# Contributing to ferryhand

Thanks for your interest in ferryhand. It is a set of small, dependency-free command-line tools for AI coding agents: each tool is one Bash script that runs on Linux, macOS and Windows, never deletes your data and never uses the network. Bug reports, documentation fixes, ideas and new tools are all welcome, and you do not need to be a Bash expert to help. This guide shows how the repository is laid out, how to run every check CI runs, and how to add a tool.

## Contents

- [Ways to contribute](#ways-to-contribute)
- [Repository layout](#repository-layout)
- [Development setup](#development-setup)
- [Running the checks](#running-the-checks)
- [Adding a new tool](#adding-a-new-tool)
- [Plugins: an alternative to bundling](#plugins-an-alternative-to-bundling)
- [Style guide: Bash](#style-guide-bash)
- [Style guide: PowerShell](#style-guide-powershell)
- [Commit messages](#commit-messages)
- [Pull requests and CI](#pull-requests-and-ci)
- [Releasing](#releasing)
- [Getting help](#getting-help)
- [Code of conduct](#code-of-conduct)

## Ways to contribute

- **Report a bug** with the [bug report form](https://github.com/obezeq/ferryhand/issues/new?template=bug_report.yml). Include the exact command, its full output and `<tool> --version`. Remove anything private (conversation text, paths) first.
- **Suggest an improvement** to an existing tool or installer with the [feature request form](https://github.com/obezeq/ferryhand/issues/new?template=feature_request.yml).
- **Propose a new tool** with the [tool proposal form](https://github.com/obezeq/ferryhand/issues/new?template=tool_proposal.yml) before you write it. The form asks what the tool reads and writes and how it avoids data loss; agreeing on that first saves rework.
- **Improve the docs.** Typos, unclear steps and examples that no longer match the real output are all worth a pull request. The docs are [README.md](README.md) and the pages in [docs/](docs/).
- **Write a new tool** once its proposal is accepted: follow [Adding a new tool](#adding-a-new-tool).
- **Report a security problem** privately, never in a public issue: see [SECURITY.md](SECURITY.md).

Using an AI coding agent to write a contribution is fine; this project exists for them. You are still the author: read and understand every line, run the checks yourself, and do not submit code you cannot explain in review.

## Repository layout

```text
ferryhand/
├── bin/
│   ├── ferryhand              the dispatcher: ferryhand <tool> [args], list, help
│   ├── ferryhand.cmd          Windows shim: runs bin/ferryhand with Git Bash
│   ├── move-claude            a tool: one Bash script, no file extension
│   └── move-claude.cmd        its Windows shim (CRLF line endings)
├── docs/
│   ├── ferryhand.md           the dispatcher, plugins and the marker line
│   └── move-claude.md         one page per tool
├── tests/
│   ├── test_helper.bash       shared bats fixtures (fake $HOME, fake Claude Code accounts)
│   ├── ferryhand.bats         bats tests for bin/ferryhand
│   ├── move-claude.bats       bats tests for bin/move-claude
│   ├── setup.bats             bats tests for setup.sh
│   └── setup.Tests.ps1        Pester tests for setup.ps1 and the .cmd shims
├── assets/                    README images (banner and demo, light and dark) and the social preview
├── .github/
│   ├── workflows/ci.yml       lint and test jobs, summed up by the ci-ok job
│   ├── workflows/release.yml  publishes a GitHub release when a vX.Y.Z tag is pushed
│   ├── linters/PSScriptAnalyzerSettings.psd1
│   ├── ISSUE_TEMPLATE/        bug report, feature request and tool proposal forms
│   ├── pull_request_template.md
│   ├── CODEOWNERS
│   └── dependabot.yml         weekly updates of the SHA-pinned GitHub Actions
├── setup.sh                   installer for Linux, macOS, WSL and Git Bash
├── setup.ps1                  installer for Windows PowerShell 5.1 and PowerShell 7+
├── .editorconfig              indentation and line endings for editors
├── .gitattributes             line endings in git: LF everywhere, CRLF for *.cmd
└── CHANGELOG.md, CODE_OF_CONDUCT.md, CONTRIBUTING.md, LICENSE, README.md, SECURITY.md
```

Three rules hold the layout together:

- A **tool** is a file in `bin/` without a file extension. `setup.sh` and `setup.ps1` install every such file, and CI lints every one.
- `ferryhand` lists and runs a file in `bin/` only if it has the **marker line** `# ferryhand-tool: <description>` within its first 15 lines ([details](docs/ferryhand.md#the-marker-line)).
- Every tool has a **`.cmd` shim** next to it, and every shim has its tool. CI fails otherwise.

## Development setup

You need Git, Bash 3.2 or newer, [bats-core](https://github.com/bats-core/bats-core) and [ShellCheck](https://www.shellcheck.net/). For changes to `setup.ps1` or the `.cmd` shims you also need PowerShell 7 with Pester and PSScriptAnalyzer. [Docker](https://docs.docker.com/get-started/get-docker/) is optional: it runs the exact tool versions CI uses, and Bash 3.2, without installing anything else.

```bash
git clone https://github.com/obezeq/ferryhand.git   # or your fork
cd ferryhand
```

### bats-core and ShellCheck

| OS | Command |
|---|---|
| Debian, Ubuntu | `sudo apt install shellcheck bats` |
| Fedora | `sudo dnf install ShellCheck bats` |
| Arch | `sudo pacman -S shellcheck bash-bats` |
| macOS | `brew install shellcheck bats-core` |
| Windows | Work in Git Bash. `scoop install shellcheck` or `choco install shellcheck`, then bats-core from source as below. |

Distribution packages can lag behind; CI uses bats-core v1.14.0 and ShellCheck v0.12.0. To install that bats-core on any OS, Git Bash included:

```bash
git clone --depth 1 --branch v1.14.0 https://github.com/bats-core/bats-core.git ~/.local/src/bats-core
~/.local/src/bats-core/install.sh ~/.local    # puts bats in ~/.local/bin
```

### PowerShell 7, Pester and PSScriptAnalyzer

Install PowerShell 7 ([all options](https://learn.microsoft.com/powershell/scripting/install/installing-powershell)):

| OS | Command |
|---|---|
| Windows | `winget install --id Microsoft.PowerShell --source winget` |
| macOS | `brew install --cask powershell` |
| Linux | `sudo snap install powershell --classic`, or Microsoft's package repository for your distribution |

Then, in `pwsh`, install the module versions CI uses:

```powershell
Install-PSResource -Name PSScriptAnalyzer -Version 1.25.0 -Scope CurrentUser -TrustRepository
Install-PSResource -Name Pester -Version 6.3.0 -Scope CurrentUser -TrustRepository
```

To run the tests under Windows PowerShell 5.1 as well (it ships with the old Pester 3 and without `Install-PSResource`):

```powershell
Install-Module -Name Pester -RequiredVersion 6.3.0 -Scope CurrentUser -Force -SkipPublisherCheck
```

## Running the checks

Run these from the repository root before you open a pull request. Each one mirrors a CI job.

| Check | CI job | When to run it |
|---|---|---|
| [ShellCheck](#shellcheck) | `lint` | always |
| [bats tests](#bats-tests) | `test (ubuntu-latest)`, `test (macos-latest)`, `test (windows-latest)` | always |
| [Bash 3.2 tests](#bash-32-tests) | `test (bash 3.2, Docker)`, and the `/bin/bash` step of `test (macos-latest)` | always |
| [Install smoke test](#install-smoke-test) | the `setup.sh` step of `test (...)` | when you change `setup.sh` or add a tool |
| [PSScriptAnalyzer and Pester](#psscriptanalyzer-and-pester) | `lint (PSScriptAnalyzer)`, `setup.ps1 (pwsh)`, `setup.ps1 (powershell)` | when you change `setup.ps1`, a `.cmd` shim, or add a tool |
| [actionlint and zizmor](#actionlint-and-zizmor) | `lint` | when you change `.github/` |
| [Line endings](#line-endings-shims-and-encodings) | `lint` | when you add or rename files |

### ShellCheck

Every tool in `bin/` (the files without an extension), `setup.sh` and the test helper must pass with no findings at all, style level included:

```bash
shellcheck --severity=style $(find bin -type f ! -name '*.*') setup.sh
shellcheck --severity=style -s bash tests/*.bash
```

The same with Docker and the exact ShellCheck version CI uses:

```bash
sc() { docker run --rm -v "$PWD:/mnt:ro" -w /mnt koalaman/shellcheck:v0.12.0 "$@"; }
sc --severity=style $(find bin -type f ! -name '*.*') setup.sh
sc --severity=style -s bash tests/*.bash
```

### bats tests

```bash
bats tests/                               # everything: the dispatcher, every tool, setup.sh
bats tests/move-claude.bats               # one file
bats --filter 'memory' tests/             # only the tests whose name matches
MOVE_CLAUDE_BASH=/bin/bash bats tests/    # macOS: run the scripts under the stock Bash 3.2
```

Every test runs against a fake `$HOME` inside bats' temporary folder, so your real `~/.claude*` folders, shell startup files and `~/.local/bin` are never touched. The tests start the scripts with the bash named by `MOVE_CLAUDE_BASH` (default: the first `bash` on `PATH`). Despite its name, every test file honours it, and CI uses it to run the whole suite under Bash 3.2.

### Bash 3.2 tests

macOS ships Bash 3.2, so every script must run on it. On Linux, Windows or a Mac whose default bash is newer, use the `bash:3.2` Docker image. This is what the `test (bash 3.2, Docker)` job runs:

```bash
docker run --rm -v "$PWD:/w" -w /w bash:3.2 sh -euc '
  apk add --no-cache git coreutils findutils grep sed gawk diffutils >/dev/null
  git clone -q --depth 1 --branch v1.14.0 https://github.com/bats-core/bats-core.git /tmp/bats
  MOVE_CLAUDE_BASH=/usr/local/bin/bash /tmp/bats/bin/bats tests/'
```

The image is Alpine Linux. To test against the BusyBox versions of `find`, `sed`, `grep`, `awk` and the rest instead of the GNU ones, install only `git`: replace the `apk add` line with `apk add --no-cache git >/dev/null`.

### Install smoke test

CI installs the tools with `setup.sh`, runs them, and uninstalls them. To do the same in a throwaway folder, without touching your real `PATH` or startup files:

```bash
tmp=$(mktemp -d) && mkdir "$tmp/home"
fh_setup() { env HOME="$tmp/home" ZDOTDIR="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" ./setup.sh "$@"; }
fh_setup --prefix "$tmp/bin" --yes --no-modify-path
"$tmp/bin/ferryhand" list
"$tmp/bin/ferryhand" move-claude --version
fh_setup --prefix "$tmp/bin" --uninstall
rm -rf "$tmp"
```

`--no-modify-path` keeps `setup.sh` from editing any shell startup file. The throwaway `HOME`, `ZDOTDIR` and `XDG_CONFIG_HOME` make every startup file it looks at (zsh's `.zshrc` is in `$ZDOTDIR`, fish's `config.fish` under `$XDG_CONFIG_HOME`) one inside `$tmp`, so a mistake cannot reach your real ones either.

When you change how `setup.sh` treats files it did not install, try that too: put another program in the way, check that `setup.sh` skips it with a warning and exits with status 1, then that `--force` replaces it:

```bash
tmp=$(mktemp -d) && mkdir -p "$tmp/home" "$tmp/bin"
fh_setup() { env HOME="$tmp/home" ZDOTDIR="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" ./setup.sh "$@"; }
printf '#!/bin/sh\necho another program\n' >"$tmp/bin/move-claude"
fh_setup --prefix "$tmp/bin" --yes --no-modify-path; echo "exit status $?"   # 1, and move-claude kept
fh_setup --prefix "$tmp/bin" --yes --no-modify-path --force                  # 0, and move-claude replaced
rm -rf "$tmp"
```

### PSScriptAnalyzer and Pester

PSScriptAnalyzer must report no finding of severity Warning or Error with the repository's settings, which also check that `setup.ps1` stays valid for both Windows PowerShell 5.1 and PowerShell 7. Every Pester test must pass. With PowerShell 7 installed:

```powershell
Invoke-ScriptAnalyzer -Path ./setup.ps1 -Settings ./.github/linters/PSScriptAnalyzerSettings.psd1
Invoke-Pester ./tests/setup.Tests.ps1 -Output Detailed
```

The Pester tests run `setup.ps1` in a child process with `FERRYHAND_SETUP_TEST=1`, a hidden test switch that makes Git Bash optional, skips every `Path` change and allows Linux and macOS. They install only into Pester's `$TestDrive`, so they are safe on your machine and run on any OS. They also check that every `bin/<tool>.cmd` exists and is the `move-claude` shim with only the name changed.

Without PowerShell, use Docker. This command installs the CI versions and fails when CI would:

```bash
docker run --rm -v "$PWD:/w:ro" -w /w mcr.microsoft.com/powershell:7.5-ubuntu-24.04 pwsh -NoProfile -Command '
  $ErrorActionPreference = "Stop"
  Install-PSResource -Name PSScriptAnalyzer -Version 1.25.0 -Repository PSGallery -TrustRepository -Quiet
  Install-PSResource -Name Pester -Version 6.3.0 -Repository PSGallery -TrustRepository -Quiet
  $findings = @(Invoke-ScriptAnalyzer -Path ./setup.ps1 -Settings ./.github/linters/PSScriptAnalyzerSettings.psd1)
  $findings | Format-Table -AutoSize
  if ($findings | Where-Object Severity -ne Information) { exit 1 }
  $config = New-PesterConfiguration
  $config.Run.Path = "./tests/setup.Tests.ps1"
  $config.Run.Exit = $true
  $config.Output.Verbosity = "Detailed"
  Invoke-Pester -Configuration $config'
```

CI also installs with `setup.ps1` on real Windows, under both PowerShell 7 and Windows PowerShell 5.1, and runs the installed `.cmd` shims from PowerShell and `cmd`. Docker cannot reproduce that part. If you change `setup.ps1` or a shim and have Windows, try it in a throwaway folder, from both PowerShell versions:

```powershell
.\setup.ps1 -Prefix "$env:TEMP\fh-test" -NoModifyPath
& "$env:TEMP\fh-test\ferryhand.cmd" list
.\setup.ps1 -Prefix "$env:TEMP\fh-test" -Uninstall -NoModifyPath
```

### actionlint and zizmor

For changes under `.github/`, run the workflow linter and the GitHub Actions security auditor at the versions CI uses:

```bash
docker run --rm -v "$PWD:/repo:ro" -w /repo rhysd/actionlint:1.7.12 -color
docker run --rm -v "$PWD:/repo:ro" -w /repo ghcr.io/zizmorcore/zizmor:1.33.1 .
```

Without a GitHub token, zizmor runs offline and skips a few audits that CI runs. With the GitHub CLI you can run them too:

```bash
GH_TOKEN="$(gh auth token)" docker run --rm -e GH_TOKEN -v "$PWD:/repo:ro" -w /repo ghcr.io/zizmorcore/zizmor:1.33.1 .
```

Workflows pin every action to a full commit SHA with a version comment (`uses: actions/checkout@<sha> # v7.0.1`); keep it that way. Dependabot updates the actions. The Docker images, bats-core, Pester and PSScriptAnalyzer versions in the `env:` block of `ci.yml` are bumped by hand, digest or commit included.

### Line endings, shims and encodings

`.gitattributes` stores every file with LF line endings and checks `*.cmd` files out with CRLF, because `cmd.exe` misreads batch files with bare LF. CI also requires a `.cmd` shim for every tool in `bin/` (and a tool for every shim), and PowerShell files that are plain ASCII or start with a UTF-8 BOM, because Windows PowerShell 5.1 misreads anything else. After `git add`, check what git stored:

```bash
git ls-files --eol bin/ setup.sh setup.ps1
```

Every line must show `i/lf`, and the `.cmd` files `w/crlf` as well. If a file shows `i/crlf`, run `git add --renormalize .`.

## Adding a new tool

Open a [tool proposal](https://github.com/obezeq/ferryhand/issues/new?template=tool_proposal.yml) first, then work through this list. `bin/move-claude` is the reference implementation: when in doubt, do what it does.

1. **Name it `<verb>-<agent>`**, in lower case: `move-claude`, `export-codex`. Use `<verb>-agents` for a tool that works across agents. No file extension and no dot (a dot marks files such as `.cmd` shims that are not tools), and not `list`, `ls`, `help` or `version`, which are `ferryhand` commands.

2. **Create `bin/<tool>`** from this header, and make it executable: `chmod +x bin/<tool>` (on Windows, `git update-index --chmod=+x bin/<tool>` after `git add`).

   ```bash
   #!/usr/bin/env bash
   #
   # ferryhand-tool: One-line description shown by `ferryhand list`, without a final period
   # <tool> - what it does, in a sentence or two.
   #
   # https://github.com/obezeq/ferryhand - MIT License - not affiliated with <agent vendor>.
   #
   # Portable by design: Bash >= 3.2 (macOS stock bash), GNU / BSD / BusyBox userlands,
   # Git Bash and Cygwin on Windows. Run `<tool> --help` for usage.

   set -Eeuo pipefail
   shopt -s nullglob
   umask 077 # everything the tool creates is private

   readonly VERSION="0.1.0"
   readonly PROG="<tool>"

   die() {
     printf '%s: error: %s\n' "$PROG" "$*" >&2
     exit 1
   }
   usage_error() {
     printf "%s: %s\nTry '%s --help'.\n" "$PROG" "$*" "$PROG" >&2
     exit 2
   }
   ```

   - The **marker line** must begin with exactly `# ferryhand-tool:` and sit within the first 15 lines. Without it, `ferryhand` neither lists nor runs the tool.
   - Keep the `https://github.com/obezeq/ferryhand` line. `setup.sh --uninstall` and `setup.ps1 -Uninstall` remove an installed file only if it contains the word `ferryhand` (or is byte for byte `bin/<tool>`), so they never delete someone else's program that has the same name.

3. **Command line.**
   - `-h`, `--help` (and `help`) print the usage to stdout and exit 0. `ferryhand help <tool>` runs `<tool> --help`.
   - `-V`, `--version` print exactly `<tool> X.Y.Z` and exit 0. `VERSION` lives in the script; start at `0.1.0`.
   - `--` ends the options.
   - Without arguments, do something read-only (`move-claude` lists recent conversations) or print the usage. Never change anything without arguments.

4. **Exit codes and messages.**
   - `0` success, `1` error, `2` usage error (unknown option, wrong number of arguments, malformed value).
   - Errors go to stderr as `<tool>: error: <message>`, warnings as `<tool>: warning: <message>`. A usage error prints `<tool>: <message>`, then `Try '<tool> --help'.`
   - Say what to do next: `Close it first (type /exit), then run this again.` beats `session busy`.

5. **Safety rules.** Reviewers check every one of them.
   - **Never delete user data.** Copy instead of move, and leave the source untouched.
   - **Back up before you overwrite.** Copy anything you are about to replace to `${XDG_STATE_HOME:-~/.local/state}/ferryhand/<tool>/backups/`, overridable with an environment variable (like `MOVE_CLAUDE_BACKUP_DIR`), and print where the backup went.
   - **Write atomically:** write a temporary file in the same folder, then `mv` it into place.
   - **Refuse when unsure:** when the agent may be using the data (an open session), when the destination is newer, or when a folder does not look like what you expect. Offer `--force` only for checks that are safe to skip, and back up even then.
   - **Ask before creating** anything new, such as an account folder. Accept `--yes` for scripts, and refuse (never hang) when stdin is not a terminal.
   - **Private by default:** `umask 077`, so new folders and backups are readable only by their owner.
   - **No network:** no `curl`, `wget`, telemetry or update checks. Read and write local files only.
   - **Recognise agent folders by their content, not their name,** and never assume a fixed path such as `~/.claude`.

6. **Portability.** Follow the [Bash style guide](#style-guide-bash): Bash 3.2; GNU, BSD and BusyBox tools; Git Bash. If the tool needs a standard command that `setup.sh` does not check for yet, add it to `REQUIRED_TOOLS` in `setup.sh`.

7. **Windows shim.** Copy `bin/move-claude.cmd` to `bin/<tool>.cmd` and replace every `move-claude` with `<tool>`, changing nothing else; a Pester test compares the two. `.gitattributes` gives the shim CRLF line endings.

8. **Tests: `tests/<tool>.bats`.**
   - Run the tool as `run "${MOVE_CLAUDE_BASH:-bash}" "$BATS_TEST_DIRNAME/../bin/<tool>" "$@" </dev/null`, so CI also runs it under Bash 3.2, and never on a terminal.
   - In `setup()`, point `HOME` at a fresh folder under `$BATS_TEST_TMPDIR` and unset every environment variable the tool reads. A test must never touch real agent folders. After `load test_helper`, `set_home NAME` creates and exports such a `HOME`; keep helpers that only your tool needs in its own `.bats` file.
   - Cover `--help`, `--version`, every usage error (exit 2), every command, every refusal (exit 1, nothing changed), what gets backed up, a second run (idempotent), and paths with spaces.

9. **Docs: `docs/<tool>.md`,** modelled on [docs/move-claude.md](docs/move-claude.md): why the tool exists, an example session with real output, usage, options, environment variables, exit codes, exactly what it reads and writes, safety, and FAQ and troubleshooting.

10. **README:** add a row to the [Tools table](README.md#tools).

11. **Issue and PR templates:** add the tool to the `Tool` dropdowns of `.github/ISSUE_TEMPLATE/bug_report.yml` and `feature_request.yml`, and to the tool list in `.github/pull_request_template.md`.

12. **CHANGELOG:** add an entry to an `### Added` list under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md).

Nothing needs registering: `setup.sh`, `setup.ps1`, `ferryhand list`, CI's ShellCheck step and the Pester shim tests all find `bin/<tool>` on their own. Check the result with `bin/ferryhand list` and `bin/ferryhand help <tool>`.

## Plugins: an alternative to bundling

Not every tool belongs in this repository. `ferryhand <name>` also runs any executable named `ferryhand-<name>` on your `PATH`, the way `git` and `kubectl` run their plugins. A plugin can be written in any language, can have dependencies, and follows its own release schedule. Put the marker line in a script plugin and `ferryhand list` shows its description.

Choose a plugin for tools that are personal or experimental, need a runtime or the network, or serve a niche setup. Choose bundling for small, dependency-free tools that many agent users need. See [Writing a plugin](docs/ferryhand.md#writing-a-plugin).

## Style guide: Bash

For everything in `bin/` and for `setup.sh`. `bin/move-claude` shows each rule in practice.

- **Bash 3.2** (macOS `/bin/bash`). Not available there: associative arrays (`declare -A`), `mapfile`/`readarray`, `${var,,}` and `${var^^}`, namerefs (`local -n`), negative array indexes (`${a[-1]}`), `|&`, `;&` and `;;&`, `globstar`, `wait -n`, `$EPOCHSECONDS`. Use parallel indexed arrays instead of associative ones.
- **Strict mode:** `set -Eeuo pipefail` near the top. Under `set -u`, Bash 3.2 fails on an empty array: write `${arr[@]+"${arr[@]}"}`, or check `${#arr[@]}` first.
- **Portable tools only.** No `readlink -f`, `realpath`, `sed -i`, `grep -P` or `find -printf`; no `stat -c` without the BSD `stat -f` fallback, and no `date -d` without the `date -r` fallback. The Bash 3.2 Docker command above tests GNU, and BusyBox on request.
- **Windows (Git Bash, MSYS2, Cygwin):** paths may contain spaces and drive letters (`C:/...`); convert them with `cygpath` when it exists. Do not rely on symbolic links, or on `kill -0` to see Windows processes.
- **Quote every expansion:** `"$var"`, `"$(cmd)"`. Inside `[[ ]]` the left side may stay unquoted; quote the right side unless you mean a pattern.
- **Temporary files:** `mktemp`, never fixed names in `/tmp`, and remove them in an `EXIT` trap.
- **Layout:** 2-space indent, `snake_case` function names, `local` for function variables, `main "$@"` as the last line, sections under `# ----` comment rules.
- **ShellCheck clean at `--severity=style`.** Every `# shellcheck disable=SCxxxx` says why in a comment on the same line.
- **Comments explain why, not what:** `# kill -0 fails with EPERM for another user's process, which is still alive.`
- **Plain, concrete output:** what happened and what to do next. Colour only on a terminal, and never when `NO_COLOR` is set.
- **LF line endings, UTF-8, a final newline.** `.editorconfig` sets this up in most editors.

## Style guide: PowerShell

For `setup.ps1` and `tests/setup.Tests.ps1`.

- **Windows PowerShell 5.1 and PowerShell 7+.** No ternary `? :`, `??`, `?.`, `&&` or `||` pipeline chains, `ForEach-Object -Parallel` or `$IsWindows`. The `PSUseCompatibleSyntax`, `PSUseCompatibleCommands` and `PSUseCompatibleTypes` rules in the PSScriptAnalyzer settings catch most of these.
- **Plain ASCII source,** so Windows PowerShell 5.1 reads it correctly without a BOM.
- **Strict mode:** `Set-StrictMode -Version Latest` and `$ErrorActionPreference = 'Stop'`.
- **Approved verbs and singular nouns** (`Get-AvailableTool`, `Install-ToolFile`), PascalCase parameters, 4-space indent, opening braces on the same line.
- **`-WhatIf` and `-Confirm` work:** every function that changes something has `[CmdletBinding(SupportsShouldProcess)]` and checks `$PSCmdlet.ShouldProcess(...)`.
- **Output:** progress with `Write-Information`, errors on stderr as `setup.ps1: error: <message>`. Exit codes match `setup.sh`: 0 success, 1 error, 2 usage error.
- **Paths:** `-LiteralPath` and `[IO.Path]::Combine`; never `Invoke-Expression`.
- **Consent first:** change the user `Path` only with consent (`-Yes` or the prompt), never touch the machine `Path`, never require administrator rights.
- **Comment-based help** for the script and every parameter; a Pester test checks it.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/): `<type>(<scope>): <summary>`.

- **Type:** `feat` (new behaviour), `fix` (bug fix), `docs`, `test`, `refactor`, `perf`, `ci`, `build` or `chore`.
- **Scope:** the tool (`move-claude`, `ferryhand`) or the area (`setup` for either installer, `release`, `deps`). Leave it out for changes across the repository.
- **Summary:** imperative mood, lower case, no final period, at most about 72 characters.
- **Breaking changes:** add `!` after the scope and a `BREAKING CHANGE:` footer that says what users must change.

```text
feat(move-claude): copy the session's uploads folder
fix(setup): keep %VARIABLES% in the user Path when adding the prefix
feat(ferryhand)!: drop the ls alias
docs: explain the marker line in CONTRIBUTING.md
ci: run the Pester tests under Windows PowerShell 5.1
```

## Pull requests and CI

1. Fork the repository and branch from `main` (`fix/move-claude-open-check`, `feat/export-claude`).
2. Keep each pull request to one change; send refactors separately from behaviour changes.
3. Add or update tests for every behaviour change, and update the tool's page in `docs/` and the `## [Unreleased]` section of `CHANGELOG.md`.
4. Run the [checks](#running-the-checks) that apply.
5. Open the pull request and fill in the template: what changed, why, and how you tested it. Link the issue (`Fixes #123`). Give it a title in the [commit format](#commit-messages), since it may become the commit message when the pull request is squashed.

Every pull request runs [ci.yml](.github/workflows/ci.yml):

| Job | What it checks |
|---|---|
| `lint` | ShellCheck, actionlint, zizmor; line endings per `.gitattributes`; a `.cmd` shim for every tool; PowerShell files ASCII or with a BOM |
| `lint (PSScriptAnalyzer)` | `setup.ps1` against `.github/linters/PSScriptAnalyzerSettings.psd1` |
| `test (ubuntu-latest)`, `test (macos-latest)`, `test (windows-latest)` | `bats tests/`; install, run and uninstall with `setup.sh`; on macOS, the suite again under the stock `/bin/bash` 3.2 |
| `test (bash 3.2, Docker)` | `bats tests/` under Bash 3.2 on Alpine Linux |
| `setup.ps1 (pwsh)`, `setup.ps1 (powershell)` | under PowerShell 7 and Windows PowerShell 5.1: a `-WhatIf` run, install, the `.cmd` shims from PowerShell and `cmd`, uninstall, and the Pester suite |
| `ci-ok` | passes only if every job above passed; this is the status check to require before merging |

The owner listed in [CODEOWNERS](.github/CODEOWNERS) is asked to review automatically. Answer review comments by pushing more commits to the same branch.

## Releasing

Maintainers only. The repository follows [Semantic Versioning](https://semver.org/) with tags `vX.Y.Z`; each tool also has its own `VERSION`, printed by `<tool> --version`.

1. In a pull request titled `chore(release): vX.Y.Z`:
   - Bump `VERSION` in every script in `bin/` that changed since the last release, `bin/ferryhand` included, following SemVer for that script's command line.
   - In `CHANGELOG.md`, rename `## [Unreleased]` to `## [X.Y.Z] - YYYY-MM-DD`, add a new empty `## [Unreleased]` above it, and update the comparison links at the bottom. Give each tool's new version in its entries.
2. Merge it, and wait for `ci-ok` to pass on `main`.
3. Tag that commit and push the tag:

   ```bash
   git switch main && git pull --ff-only
   git tag -a vX.Y.Z -m "ferryhand vX.Y.Z"
   git push origin vX.Y.Z
   ```

The tag starts [release.yml](.github/workflows/release.yml). It refuses a tag whose commit is not on `main` or has no successful `ci-ok` check (it waits up to 20 minutes for a CI run still in progress), and a version without a `## [X.Y.Z]` section in `CHANGELOG.md`. Then it builds `ferryhand-X.Y.Z.tar.gz` and `ferryhand-X.Y.Z.zip` with `git archive`, writes `SHA256SUMS`, creates a signed build provenance attestation for both archives, and publishes the GitHub release with that CHANGELOG section as its notes. A tag with a suffix, such as `v1.1.0-rc.1`, becomes a pre-release. To check a published archive, see [Verifying a release](SECURITY.md#verifying-a-release).

## Getting help

- **Using a tool:** read its page in [docs/](docs/) and the [README](README.md). If they do not answer your question, open a [feature request](https://github.com/obezeq/ferryhand/issues/new?template=feature_request.yml): docs that leave you stuck need fixing.
- **Working on a contribution:** ask in its issue or pull request. Draft pull requests are welcome for early feedback.
- **Security problems:** follow [SECURITY.md](SECURITY.md), never a public issue.

## Code of conduct

Everyone taking part in this project is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).
