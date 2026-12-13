# Changelog

All notable changes to this project are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
The repository is tagged `vX.Y.Z`; each tool also has its own version, shown by `<tool> --version`.

## [Unreleased]

## [1.0.0] - 2026-12-12

First release.

### Added

- **`ferryhand` 1.0.0**, one entry point for every tool: `ferryhand <tool> [args]`, `ferryhand list` (alias `ls`), `ferryhand help [<tool>]` and `ferryhand --version`.
  - Lists the scripts next to it that carry a `# ferryhand-tool:` marker line, so it can share a folder such as `~/.local/bin` with other programs.
  - Runs any `ferryhand-<name>` executable on `PATH` as a plugin, like `git` and `kubectl`.
  - Suggests the closest names for a mistyped tool, and passes arguments, input, output and exit status through unchanged.
- **`move-claude` 1.0.0** copies a Claude Code conversation from one account (config folder) to another, so you can continue it there with `--resume`.
  - `move-claude <ID> <dest> [<source>]` copies a conversation, given by a unique ID prefix of 4 or more characters or by the path of its `.jsonl` file.
  - `move-claude` and `move-claude list [-n N]` list recent conversations across all accounts; `move-claude accounts` lists the accounts, sorted by name in byte order so the list is the same in every locale.
  - Finds accounts by their content: hidden folders in `$HOME`, `~/.config/*claude*`, `$CLAUDE_CONFIG_DIR`, and folders named by `CLAUDE_CONFIG_DIR=` aliases and one-line functions in common shell startup files. An account can be given by name, alias or path.
  - Copies the transcript, subagent transcripts and saved tool results, `/rewind` checkpoints, the task list, plans, the conversation's prompt history lines, pasted content, and its session environment, image cache and uploads. Merges project memory, including the repository root's memory for sessions in a subfolder or git worktree.
  - Refuses when the conversation is open in a running Claude Code, when the destination copy is newer, or when the destination is not a Claude Code account; `--force` skips the first two checks.
  - Backs up everything it would overwrite to `${XDG_STATE_HOME:-~/.local/state}/ferryhand/move-claude/backups/` (or `MOVE_CLAUDE_BACKUP_DIR`). Never changes the source.
  - Creates a missing destination account (mode 700) after asking, or with `--yes`, and suggests an alias for it.
- **`setup.sh`**, the installer for Linux, macOS, WSL and Git Bash: installs every tool in `bin/` (or the ones named) into `~/.local/bin` or `--prefix DIR`, with `--list`, `--uninstall`, `--yes`, `--no-modify-path` and `--force`. Installs atomically, verifies each tool with `--version`, and offers to add one `PATH` line to your shell's startup file; `--no-modify-path` never edits a startup file and only shows the line. Skips, with a warning and exit status 1, a same-named file in the install folder that ferryhand did not install, unless `--force` is given. Never uses `sudo`.
- **`setup.ps1`**, the installer for Windows PowerShell 5.1 and PowerShell 7: the same job from PowerShell, with `-Prefix`, `-List`, `-Uninstall`, `-Yes`, `-NoModifyPath`, `-Force`, `-WhatIf` and `-Confirm`. Finds Git Bash, installs the tools with LF line endings, and adds the install folder to the user `Path` only with your consent. Like `setup.sh`, skips a same-named file that ferryhand did not install unless `-Force` is given.
- **Windows shims** `ferryhand.cmd` and `move-claude.cmd`, which run the tools with Git Bash from PowerShell and `cmd`.
- **CI** on Linux, macOS (including the stock Bash 3.2), Windows (Git Bash, PowerShell 7 and Windows PowerShell 5.1) and Bash 3.2 in Docker, with ShellCheck, PSScriptAnalyzer, actionlint and zizmor.
- **Release workflow** that publishes source archives, a `SHA256SUMS` file and a signed build provenance attestation for every `vX.Y.Z` tag.

[Unreleased]: https://github.com/obezeq/ferryhand/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/obezeq/ferryhand/releases/tag/v1.0.0
