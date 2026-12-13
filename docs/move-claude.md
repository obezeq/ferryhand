# move-claude

Continue a Claude Code conversation in a different account, with one command. Part of [ferryhand](../README.md).

`move-claude` copies a Claude Code conversation (a *session*) from one Claude Code account to another on the same machine, so you can pick it up with `--resume` under the other account.

## Contents

- [Why](#why)
- [Example session](#example-session)
- [Usage](#usage)
- [Creating a new account](#creating-a-new-account)
- [How accounts are detected](#how-accounts-are-detected)
- [What gets copied](#what-gets-copied)
- [Safety](#safety)
- [FAQ and troubleshooting](#faq-and-troubleshooting)

## Why

Claude Code keeps each account in its own config folder (the one `CLAUDE_CONFIG_DIR` points to; `~/.claude` by default). Many people run several accounts side by side, usually with shell aliases such as:

```bash
alias claude-work='CLAUDE_CONFIG_DIR="$HOME/.claude-work" claude'
```

Conversations live inside the account's folder, so a conversation started in one account is invisible to the others. That hurts when one account hits its usage limit in the middle of a task and you want to carry on with another. `move-claude` copies everything the conversation needs (transcript, subagents, project memory, checkpoints and more) so `--resume` finds it in the other account.

Install: see the [main README](../README.md#install). `ferryhand move-claude ...` runs the same command through the [ferryhand dispatcher](ferryhand.md).

## Example session

```console
$ move-claude accounts
ACCOUNT          FOLDER                        CONVS  OPEN WITH
cc-work          ~/.cc-work                        1  CLAUDE_CONFIG_DIR="$HOME/.cc-work" claude
claude           ~/.claude                         2  claude
claude-e         ~/.claude-e                       1  claude-e

$ move-claude
Recent conversations (newest first):

2026-12-12 19:46  claude         0322d61e-7c4b-4f1a-9e2d-5b8a1c6f0e93
                  ~/projects/api · "fix the login bug"
2026-12-12 11:02  claude-e       9a41c0de-6b2f-4e8d-a1c3-7f5e9b0d2a44
                  ~/projects/api · "add rate limiting"
2026-12-10 15:00  claude         5d0c2b77-3e1a-4f60-8b9c-2a7e4d1f0c33
                  ~/projects/web · "update the README"
2026-12-09 17:30  cc-work        e17b4a90-2c5d-4b3e-9f81-6a0d3c7e5b12
                  ~/projects/web · "draft the release notes"

Next to each conversation is the account holding its newest copy.
Copy one with:  move-claude <ID> <account>    (e.g. move-claude 0322d61e claude-e)

$ move-claude 0322 claude-e
Conversation: 0322d61e-7c4b-4f1a-9e2d-5b8a1c6f0e93
From:         claude   ->   To: claude-e
Project:      /home/me/projects/api

Copied:
  - conversation (412 lines)
  - subagents and saved results (12 files)
  - project memory (3 files new or updated)
  - /rewind checkpoints (8 files)
  - prompt history (18)

Done. To continue the conversation with claude-e:
  cd "/home/me/projects/api"
  claude-e --resume 0322d61e-7c4b-4f1a-9e2d-5b8a1c6f0e93

The copy in claude is left untouched. Keep using only the one in claude-e.
```

`claude-e` is listed by its alias name because `~/.bashrc` has `alias claude-e='CLAUDE_CONFIG_DIR="$HOME/.claude-e" claude'`. A conversation that is open in a running Claude Code gets `[OPEN]` after its ID in the list, and a conversation with copies in several accounts is listed once, under its newest copy, with `(older copy in: claude)` at the end of its second line.

## Usage

```text
move-claude                          list recent conversations across all accounts
move-claude list [-n N]              list the N most recent conversations (default 15; alias: ls)
move-claude accounts                 list the Claude Code accounts found on this machine
move-claude <ID> <dest> [<source>]   copy conversation <ID> into account <dest>
```

**Arguments**

- `<ID>`: the session ID. Any unique prefix of 4 or more characters works (for example `0322d61e`). A path to the conversation's `.jsonl` file works too; only the ID is taken from it. If a prefix matches several conversations, `move-claude` lists them and stops.
- `<dest>` and `<source>`: an account, given as any of:
  - the name shown by `move-claude accounts` (`claude`, `claude-e`, `cc-work`...); `claude` and `default` always mean `~/.claude`;
  - the name of a shell alias or function that sets `CLAUDE_CONFIG_DIR` (see [How accounts are detected](#how-accounts-are-detected));
  - a short name: `e` means `~/.e` if that folder exists, otherwise `~/.claude-e` if that one does;
  - a path to the account's folder: `~/...`, absolute, or `C:\...` on Windows.
- `<source>` is optional. By default it is the newest copy of the conversation in any account other than the destination.

**Options**

| Option | Meaning |
|---|---|
| `-f`, `--force` | Copy even if the conversation is open, or newer in the destination. |
| `-y`, `--yes` | Create the destination account without asking if it does not exist. |
| `-n`, `--limit N` | How many conversations `move-claude list` shows. |
| `-h`, `--help` | Show the help. |
| `-V`, `--version` | Show the version. |

**Environment**

| Variable | Default | Meaning |
|---|---|---|
| `MOVE_CLAUDE_BACKUP_DIR` | `${XDG_STATE_HOME:-~/.local/state}/ferryhand/move-claude/backups` | Where backups of overwritten files are stored. |
| `CLAUDE_CONFIG_DIR` | unset | If set, this folder is also checked for an account. |

**Exit codes:** `0` success (including "already in that account"), `1` error or refusal, `2` usage error.

### Examples

```bash
# See what is there
move-claude
move-claude list -n 50
move-claude accounts

# Copy a conversation into an existing account (the source is found automatically)
move-claude 0322d61e claude-e

# Choose the source when the conversation exists in several accounts
move-claude 0322d61e claude-e cc-work

# Use folder paths instead of names
move-claude 0322d61e ~/.claude-e ~/.claude
move-claude ~/.claude/projects/-home-me-projects-api/0322d61e-7c4b-4f1a-9e2d-5b8a1c6f0e93.jsonl ~/.claude-e

# Create a new account on the fly (asks first; --yes skips the question)
move-claude 0322d61e newacct
```

## Creating a new account

If the destination folder does not exist, or exists but is **empty**, `move-claude` offers to create it as a new account. When the folder does not exist, it first prints the accounts it did find, sorted by name, so you can spot a typo. Then it asks:

```text
Create ~/.newacct as a new account and copy the conversation there? [y/N]
```

Answer `y` and it creates the folder (private, mode 700), copies the conversation, and prints how to open it. Any other answer changes nothing and exits with status 1. The parent folder must already exist: `move-claude` creates only the account folder itself.

Without a terminal (scripts, CI) it does not ask: it refuses with exit status 1 unless you pass `--yes`.

A new account has no login yet. Open it once, for example with `CLAUDE_CONFIG_DIR="$HOME/.newacct" claude`, and run `/login`; after that, `--resume` works. If the new folder sits directly in your home folder and no alias opens it yet, `move-claude` also prints an alias line to add to your shell's startup file:

```bash
alias newacct='CLAUDE_CONFIG_DIR="$HOME/.newacct" claude'
```

## How accounts are detected

Nothing is hard-coded. `move-claude` looks at:

- every hidden folder in `$HOME` (for example `~/.claude`, `~/.claude-e`, `~/.cc-work`),
- every folder matching `~/.config/*claude*`,
- the folder in `$CLAUDE_CONFIG_DIR`, if set,
- every folder that an alias or one-line function sets `CLAUDE_CONFIG_DIR` to in `~/.bashrc`, `~/.zshrc`, `~/.bash_aliases`, `~/.zsh_aliases`, `~/.aliases`, `~/.profile`, `~/.bash_profile` or `~/.zprofile`. These files are only read, never run. Both of these forms are found, and the alias or function name becomes the account's name:

  ```bash
  alias claude-e='CLAUDE_CONFIG_DIR="$HOME/.claude-e" claude'
  cc-work() { CLAUDE_CONFIG_DIR=~/.cc-work claude "$@"; }
  ```

A folder counts as an account only **if its contents look like Claude Code's**: a `projects/` folder, plus either conversation files in it or one of `history.jsonl`, `.claude.json`, `.credentials.json`, `file-history/`, `sessions/` or `shell-snapshots/`. Folders are recognised by content, not by name, so `~/.cache` or `~/.config` are never mistaken for accounts. Symbolic links are resolved, so one folder reached by two paths is one account.

`move-claude accounts` lists the accounts sorted by the name it shows for them, compared byte by byte (so `Work` comes before `claude`), which gives the same order on every machine and in every locale.

## What gets copied

Paths are relative to the account's config folder. `<project>` is the folder Claude Code names after the conversation's working directory.

| Item | Where it lives | How it is handled |
|---|---|---|
| Conversation transcript | `projects/<project>/<ID>.jsonl` | Copied, unless the destination already has an identical copy. |
| Subagent transcripts and saved tool results | `projects/<project>/<ID>/` | Copied file by file. |
| Project memory | `projects/<project>/memory/` | Merged: see below. Also merges the memory of the git repository's root folder when the conversation ran in a subfolder or a git worktree (needs `git`). |
| `/rewind` checkpoints | `file-history/<ID>/` | Copied file by file. |
| Task list | `tasks/<ID>/` | Replaced as a whole, so a finished task cannot linger. The `.lock` file is never copied. |
| Plan-mode plans | `plans/<name>.md` | Copied, for every plan the transcript refers to. |
| Prompt history (up arrow) | `history.jsonl` | The lines of this conversation that the destination lacks are appended. |
| Pasted-content cache | `paste-cache/` | Files the destination lacks are copied; existing files are left alone. The cache is not organised by conversation, so this includes other conversations' pastes. Skipped when the conversation has no prompt history. |
| Session environment, image cache, uploads | `session-env/<ID>/`, `image-cache/<ID>/`, `uploads/<ID>/` | Copied file by file. Not listed in the output. |

"Copied file by file" means: files missing from the destination are added, identical files are skipped, and a destination file that differs is backed up and then replaced.

Project memory is merged file by file:

- a file missing from the destination is copied;
- `MEMORY.md`, the memory index, is combined: the newer of the two files is kept, and the other file's entries for memory files it does not index yet are appended;
- any other file that differs is replaced only if the source copy is newer.

Nothing is ever deleted from the destination's memory. Project memory is shared by every conversation of that project in an account, so a file missing from the source may still matter to another conversation in the destination. The flip side: a memory file you deleted in one account is still there in the other account, and copying a conversation back does not remove it. Delete it in that account too.

If the destination has a copy of the same conversation in a *different* project folder (which would confuse `--resume`), that copy is backed up and removed.

Anything replaced or removed in the destination is backed up first (see [Safety](#safety)). The source account is never changed.

## Safety

- **Never changes the source.** `move-claude` *copies*; afterwards keep using only the destination copy.
- **Backups.** Anything it replaces or removes in the destination is first saved to:

  ```text
  ${MOVE_CLAUDE_BACKUP_DIR:-${XDG_STATE_HOME:-~/.local/state}/ferryhand/move-claude/backups}/<YYYYmmdd-HHMMSS>-<first 8 chars of ID>.<random>/<account folder name without leading dot>/<path inside the account>
  ```

  Whenever it makes a backup, the output names the backup folder.
- **Open conversations.** It refuses if the conversation is open in a running Claude Code, in the source or in the destination. Close it with `/exit` first.
- **Newer destination.** It refuses if the destination copy differs and is newer than the source, meaning you already continued it there.
- **Not an account.** If the destination is an existing, non-empty folder that does not look like a Claude Code account, it refuses. This protects folders such as `~/.config`.
- **Private by default.** It runs with `umask 077`: new account folders (mode 700), backups and temporary files are readable only by you. Login credentials are never copied.
- **Local only.** It touches only local files and sends nothing anywhere.

> [!WARNING]
> `--force` skips the open-conversation and newer-copy checks. Use it only when you are sure, for example after a crashed Claude Code left a stale session file behind. Overwritten files are still backed up.

## FAQ and troubleshooting

**"the conversation is OPEN in ..."**
Type `/exit` in that Claude Code window (it may be in the source or the destination account), then run `move-claude` again. If no Claude Code is running and you still get this, a crash left a stale session file behind: use `--force`.

**"the copy in ... is NEWER than the one in ..."**
You already continued this conversation in the destination account, and copying again would overwrite that work. Keep using the destination copy (the error prints the `--resume` command), or pass `--force` to overwrite it; the old copy goes to the backup folder.

**"no conversation with ID ... in any account" or "source account not found"**
Run `move-claude` to list the conversations and `move-claude accounts` to see what was detected. Pass the account name exactly as shown, an alias name, or a path such as `~/.my-folder`. If an account is missing from the list, check that its folder has a `projects/` folder (see [How accounts are detected](#how-accounts-are-detected)). A destination that does not exist yet starts the [new-account prompt](#creating-a-new-account) instead.

**"... exists but is not a Claude Code account folder"**
The destination you named is an existing folder that is not an account, so `move-claude` will not write into it. Check the name with `move-claude accounts`, or pick a new name to create a new account.

**It refuses to create the account when run from a script.**
Without a terminal it does not ask. Pass `--yes`.

**The new account asks me to log in.**
Expected: a new account has no credentials. Run `CLAUDE_CONFIG_DIR="$HOME/.NAME" claude`, then `/login`. After that, `--resume` works.

**Windows: paths and PowerShell.**
Run `move-claude` from Git Bash, or from PowerShell and `cmd` through the `move-claude.cmd` shim that `setup.ps1` (and `setup.sh` in Git Bash) installs. Paths can be given as `~/...`, `C:/...` or `C:\...`. If PowerShell cannot find the command, open a new terminal after installing so it picks up the new `Path`.

**Why copy instead of move?**
A copy cannot lose your conversation. If anything goes wrong, the original is still in the source account. Delete the source copy yourself when you are happy with the result.

**Where are the backups?**
In the backup folder described under [Safety](#safety); the output of each run that made a backup names it. Backups contain conversation data, so treat them as private. Nothing deletes them automatically.

**How do I undo a copy?**
Copy the files back from the backup folder into the destination account. The backup mirrors the account's layout: `<backup>/<account folder name without dot>/<path inside the account>` goes back to `<account folder>/<path inside the account>`. Then remove the copied conversation files you no longer want from the destination. If nothing was overwritten there is no backup; just remove the copied files. Lines appended to `history.jsonl` are not backed up (nothing in that file was overwritten); remove them by hand if you need to. The source is never modified, so it needs no undo.
