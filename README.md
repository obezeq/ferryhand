<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.svg">
    <img src="assets/banner-light.svg" alt="ferryhand: a ferry carrying a conversation from ~/.claude to ~/.claude-e" width="100%">
  </picture>
</p>

<p align="center">
  <strong>Small command-line tools that carry your AI coding agents' work across accounts.</strong><br>
  One Bash script per tool. No runtime, no package manager, no network.
</p>

<p align="center">
  <a href="https://github.com/obezeq/ferryhand/actions/workflows/ci.yml"><img alt="CI status" src="https://img.shields.io/github/actions/workflow/status/obezeq/ferryhand/ci.yml?branch=main&style=flat-square&label=CI&labelColor=13294b"></a>
  <a href="https://github.com/obezeq/ferryhand/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/obezeq/ferryhand?style=flat-square&label=release&labelColor=13294b&color=d8432f"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-f5b43a?style=flat-square&labelColor=13294b"></a>
  <a href="#install"><img alt="Platforms: Linux, macOS, Windows, WSL" src="https://img.shields.io/badge/platforms-Linux%20%C2%B7%20macOS%20%C2%B7%20Windows%20%C2%B7%20WSL-2f7fab?style=flat-square&labelColor=13294b"></a>
  <a href="#install"><img alt="Bash 3.2 or newer" src="https://img.shields.io/badge/bash-3.2%2B-0c9a5c?style=flat-square&labelColor=13294b&logo=gnubash&logoColor=white"></a>
</p>

<p align="center">
  <a href="#install"><b>Install</b></a>
  &nbsp;·&nbsp;
  <a href="#tools"><b>Tools</b></a>
  &nbsp;·&nbsp;
  <a href="#how-it-works"><b>How it works</b></a>
  &nbsp;·&nbsp;
  <a href="#safety"><b>Safety</b></a>
  &nbsp;·&nbsp;
  <a href="#contributing"><b>Contributing</b></a>
</p>

<br>

You run Claude Code with more than one account. One of them hits its usage limit in the middle of a task, and the conversation you need is locked inside that account's folder. ferryhand carries it across: `ferryhand move-claude` copies the conversation into another account, with its subagents, project memory, `/rewind` checkpoints and prompt history, so `--resume` picks it up there where you left off.

*Why the name?* A **ferry** carries things safely across (Old English *ferian*, "to carry"); a **hand**, like a deckhand, does the chores that keep the ship running.

> [!NOTE]
> Unofficial community project. Not affiliated with, endorsed by, or supported by Anthropic, OpenAI, Google or any other agent vendor. Product names are used only to say what a tool works with.

## The crossing

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/demo-dark.svg">
    <img src="assets/demo-light.svg" alt="A terminal running 'ferryhand move-claude 0322d61e claude-e'. It copies the conversation, subagents, project memory, /rewind checkpoints, task list, plan and prompt history from the claude account to claude-e, then prints the command to resume it there: claude-e --resume 0322d61e-7c4b-4f1a-9e2d-5b8a1c6f0e93.">
  </picture>
</p>

<p align="center"><sub>Real output of <code>bin/move-claude</code>, run against sample accounts.</sub></p>

## Quick start

```bash
git clone https://github.com/obezeq/ferryhand.git && cd ferryhand
./setup.sh                                 # install ferryhand and its tools into ~/.local/bin
ferryhand move-claude                      # list recent conversations across all accounts
ferryhand move-claude 0322d61e claude-e    # copy one into the account "claude-e"
```

Then continue with the command the tool prints, such as `claude-e --resume 0322d61e-...`. On Windows, run `.\setup.ps1` from PowerShell instead ([details](#install)).

> [!TIP]
> Every tool is also its own command: `move-claude 0322d61e claude-e` does exactly the same as `ferryhand move-claude 0322d61e claude-e`. Run `ferryhand list` to see what is installed and `ferryhand help <tool>` for a tool's help.

## Tools

| Tool | For | What it does | Docs |
|---|---|---|---|
| **`ferryhand`** | Any agent | The entry point: lists, explains and runs every tool and plugin. | [Guide](docs/ferryhand.md) |
| **`move-claude`** | Claude Code | Copies a conversation to another account, to resume it there. | [Guide](docs/move-claude.md) |

More tools are on the way. See [Contributing](#contributing) to help build one.

## How it works

Claude Code keeps each account in its own config folder: the one `CLAUDE_CONFIG_DIR` points to, `~/.claude` by default. `move-claude` finds your accounts by their contents, including the folders your shell aliases point to. Before it copies anything, it checks that the conversation is not open, that the destination copy is not newer, and that the destination really is a Claude Code account. Then it carries across everything the conversation needs:

```mermaid
%%{init: {"flowchart": {"nodeSpacing": 14, "rankSpacing": 90}}}%%
flowchart LR
    subgraph SRC["~/.claude · source, never modified"]
        s1["transcript"]
        s2["subagents and tool results"]
        s3["project memory"]
        s4["/rewind checkpoints"]
        s5["task list"]
        s6["plans"]
        s7["prompt history"]
    end

    subgraph DST["~/.claude-e · destination"]
        d1["transcript"]
        d2["subagents and tool results"]
        d3["project memory"]
        d4["/rewind checkpoints"]
        d5["task list"]
        d6["plans"]
        d7["prompt history"]
    end

    BACKUP[("backup folder")]

    s1 -- copied --> d1
    s2 -- copied --> d2
    s3 -- merged --> d3
    s4 -- copied --> d4
    s5 -- replaced --> d5
    s6 -- copied --> d6
    s7 -- "its lines appended" --> d7
    DST -. "anything overwritten<br/>is backed up first" .-> BACKUP

    classDef item fill:#13294b,stroke:#2f7fab,color:#ffffff
    classDef keep fill:#f5b43a,stroke:#b8341f,color:#13294b
    class s1,s2,s3,s4,s5,s6,s7,d1,d2,d3,d4,d5,d6,d7 item
    class BACKUP keep
    style SRC fill:transparent,stroke:#2f7fab,stroke-dasharray:5 4
    style DST fill:transparent,stroke:#d8432f
```

The full list, including the small caches that come along, is in [What gets copied](docs/move-claude.md#what-gets-copied).

## Install

The tools need Bash 3.2 or newer and standard commands every system already has (`find`, `sed`, `grep`, `awk`, `cmp`, `stat`, `date`, `cp`). Both installers copy every tool in `bin/` (or only the ones you name) into one folder and check each with `--version`. Run them again to update.

<details>
<summary><b>Linux</b> &nbsp;·&nbsp; <code>./setup.sh</code></summary>

```bash
git clone https://github.com/obezeq/ferryhand.git && cd ferryhand
./setup.sh                       # every tool, into ~/.local/bin
./setup.sh move-claude           # only some tools
./setup.sh --prefix ~/bin        # another folder (or set FERRYHAND_PREFIX)
./setup.sh --no-modify-path      # never edit a shell startup file
./setup.sh --force               # replace a same-named file ferryhand did not install
./setup.sh --list                # list the available tools
./setup.sh --help                # every option
```

If the install folder is not on your `PATH`, `setup.sh` shows the line to add to your shell's startup file (`~/.bashrc`, `~/.zshrc`, fish's `config.fish` and so on) and adds it only if you answer yes, or if you pass `--yes`. With `--no-modify-path` it never edits a startup file: it still shows the line, for you to add yourself.

If the install folder already holds a file with a tool's name that ferryhand did not install, such as another program called `move-claude`, `setup.sh` leaves it alone with a warning, installs the other tools, and exits with status 1. Move that file away, or pass `--force` to replace it. Files that `setup.sh` or `setup.ps1` installed before are always updated.

`setup.sh` never uses `sudo`, and refuses to run under it. On Alpine, run `apk add bash` first.

</details>

<details>
<summary><b>macOS</b> &nbsp;·&nbsp; <code>./setup.sh</code>, with the stock Bash 3.2</summary>

Same as Linux. It works with the stock Bash 3.2 and BSD tools, so you do not need Homebrew.

```bash
git clone https://github.com/obezeq/ferryhand.git && cd ferryhand
./setup.sh
```

</details>

<details>
<summary><b>Windows</b> &nbsp;·&nbsp; <code>.\setup.ps1</code> from PowerShell, with Git Bash</summary>

The tools are Bash scripts, so install [Git for Windows](https://git-scm.com/download/win) (it includes Git Bash) first. Then, in PowerShell (Windows PowerShell 5.1 or PowerShell 7):

```powershell
git clone https://github.com/obezeq/ferryhand.git
cd ferryhand
.\setup.ps1                     # every tool, into $env:USERPROFILE\.local\bin
.\setup.ps1 move-claude         # only some tools
.\setup.ps1 -Prefix D:\tools    # another folder (or set FERRYHAND_PREFIX)
.\setup.ps1 -NoModifyPath       # never change your user Path
.\setup.ps1 -Force              # replace a same-named file ferryhand did not install
.\setup.ps1 -WhatIf             # show what would change, change nothing
Get-Help .\setup.ps1 -Detailed  # every option
```

`setup.ps1` finds Git Bash (it honours `CLAUDE_CODE_GIT_BASH_PATH`, like Claude Code) and installs each tool with a `.cmd` shim, so the tools run from PowerShell, cmd and Git Bash. It asks before adding the install folder to your **user** `Path` (`-Yes` agrees up front, `-NoModifyPath` never touches it) and never edits the machine `Path`. Like `setup.sh`, it skips a same-named file in the install folder that ferryhand did not install, warns, and exits with code 1 once the other tools are in place; `-Force` replaces such a file. It does not need administrator rights.

If PowerShell says that running scripts is disabled, or that `setup.ps1` is not digitally signed (common after downloading the ZIP), bypass the policy for that one process only. Your execution policy stays as it is.

```powershell
powershell -ExecutionPolicy Bypass -File .\setup.ps1
```

You can also install from Git Bash with `./setup.sh`, as on Linux. Open a new terminal afterwards so `Path` is refreshed.

</details>

<details>
<summary><b>WSL</b> &nbsp;·&nbsp; <code>./setup.sh</code> inside the distribution</summary>

WSL behaves as Linux: run `./setup.sh` inside the distribution. The tools there see the Claude Code data inside WSL, not the Windows side, so install on Windows too if you use Claude Code in both.

</details>

**Uninstall** with `./setup.sh --uninstall` or `.\setup.ps1 -Uninstall` (add tool names to remove only some). Only files that ferryhand installed are removed; your conversations and backups are not touched. `setup.sh` tells you if a `PATH` line it added is still in your startup file, so you can delete it.

## Safety

`move-claude` works on your conversation history, so it is careful by design:

- **Copies, never moves.** The original conversation stays where it was.
- **Never deletes from the source.** The source account is only read.
- **Backs up before overwriting.** Anything it would replace in the destination is saved first, under `~/.local/state/ferryhand/move-claude/backups` (set `MOVE_CLAUDE_BACKUP_DIR` to change it).
- **Refuses if the conversation is open** in a running Claude Code, on either side. Type `/exit` first.
- **Refuses if the destination copy is newer**, because that means you already continued it there.
- **Refuses folders that are not Claude Code accounts**, such as `~/.config`. New account folders are created private (mode 700).
- **No network, no telemetry.** It reads and writes local files only.
- **No `sudo`, no administrator rights.** Both installers write only to your install folder and, if you agree, your `PATH` (`--no-modify-path` or `-NoModifyPath` rules that out). They never replace a program they did not install unless you pass `--force` or `-Force`.

> [!WARNING]
> `--force` skips the open-conversation and newer-copy checks. Use it only when you are sure, for example after a crash left a stale marker behind. Backups are still made.

## FAQ

<details>
<summary><b>How does it know which folders are accounts?</b></summary>

It looks at every hidden folder in your home folder, `~/.config/claude*`, `$CLAUDE_CONFIG_DIR`, and the folders that `CLAUDE_CONFIG_DIR=` aliases in your shell startup files point to. A folder counts only if its contents look like Claude Code's. Run `move-claude accounts` to see what it found. You can always pass an account as a path, such as `~/.claude-e`.

</details>

<details>
<summary><b>Can I copy into an account that does not exist yet?</b></summary>

Yes. Name it, for example `move-claude 0322d61e claude-new`, and it asks whether to create it (pass `--yes` in scripts). Open the new account once with `CLAUDE_CONFIG_DIR=~/.claude-new claude` and run `/login`; after that, `--resume` works.

</details>

<details>
<summary><b>I kept working in the other account. How do I bring the conversation back?</b></summary>

Run the same command the other way round: `move-claude 0322d61e claude`. It copies the newer conversation from `claude-e` back over the older one in `claude`, which is backed up first.

</details>

<details>
<summary><b>How do I undo a copy?</b></summary>

The source was never changed, so it needs no undo. In the destination, remove the copied conversation files and restore anything that was overwritten from the backup folder, which mirrors the account's layout. Step by step: [docs/move-claude.md](docs/move-claude.md#faq-and-troubleshooting).

</details>

<details>
<summary><b>Why Bash, and not Go, Rust or Node?</b></summary>

Bash is already on every machine that runs these agents: Linux, macOS (the stock 3.2) and Windows through Git Bash. A single script you can read in one sitting needs no build, no runtime and no trust in a binary. CI tests every tool on Linux, macOS, Windows and Bash 3.2.

</details>

## Contributing

Bug reports, ideas and new tools are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md): it has the checklist for adding a tool, the code style and the portability rules. Please follow the [Code of Conduct](CODE_OF_CONDUCT.md), and report security issues privately as described in [SECURITY.md](SECURITY.md).

Ideas for the next tools (none of these exist yet):

- move conversations between accounts of other agents, such as Codex or Gemini CLI
- export a conversation to Markdown
- clean up old conversations and caches
- show usage across accounts

Have one of your own? Open a [tool proposal](https://github.com/obezeq/ferryhand/issues/new?template=tool_proposal.yml). You can also ship a tool yourself: any program named `ferryhand-<name>` on your `PATH` runs as `ferryhand <name>` ([how](docs/ferryhand.md#writing-a-plugin)).

## License

[MIT](LICENSE). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

<br>

<p align="center"><sub>Made for people who run more than one agent.</sub></p>
