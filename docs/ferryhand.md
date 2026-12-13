# ferryhand (the command)

One command for every ferryhand tool: `ferryhand <tool> [args...]`. Part of [ferryhand](../README.md).

`ferryhand` is a small dispatcher, in the style of `git` and `kubectl`. It lists the tools, shows their help and runs them. Every tool is also its own command, so `ferryhand move-claude ...` and `move-claude ...` do exactly the same thing. Use whichever you prefer.

## Contents

- [Usage](#usage)
- [How tools are discovered](#how-tools-are-discovered)
- [How tools are run](#how-tools-are-run)
- [Writing a plugin](#writing-a-plugin)
- [The marker line](#the-marker-line)
- [Adding a bundled tool](#adding-a-bundled-tool)
- [FAQ and troubleshooting](#faq-and-troubleshooting)

Install: see the [main README](../README.md#install). `setup.sh` and `setup.ps1` install `ferryhand` next to the tools.

## Usage

```text
ferryhand                      help, with the list of tools
ferryhand <tool> [args...]     run a tool with the given arguments
ferryhand list                 list the tools (alias: ls)
ferryhand help [<tool>]        the general help, or a tool's own help (same as <tool> --help)
ferryhand --version            show ferryhand's version (also -V and version)
ferryhand -h | --help          the general help
```

Exit status:

| Status | Meaning |
|---|---|
| the tool's own | When `ferryhand` runs a tool (including `help <tool>`), the exit status is the tool's. |
| 0 | `list`, `help` and `--version` succeeded. |
| 1 | `ferryhand` itself failed (for example, it could not find its own folder). |
| 2 | Usage error: unknown tool, unknown option, an invalid tool name, or extra arguments to `list`, `help` or `--version`. |

For an unknown tool, `ferryhand` suggests the closest names (a typo or two away, the same first three letters, or containing what you typed):

```console
$ ferryhand mvoe-claude
ferryhand: unknown tool: mvoe-claude (did you mean: move-claude?)
Run 'ferryhand help' for the list of commands.
```

### Examples

```bash
ferryhand list                              # what is installed
ferryhand help move-claude                  # move-claude's own help
ferryhand move-claude                       # list recent Claude Code conversations
ferryhand move-claude 0322d61e claude-e     # continue conversation 0322d61e in account claude-e
```

## How tools are discovered

`ferryhand` knows two kinds of tools.

**Bundled tools** live in the same folder as the `ferryhand` script. If `ferryhand` is a symbolic link (for example `~/bin/ferryhand -> ~/src/ferryhand/bin/ferryhand`), the links are followed first, so the folder is the one holding the real script, here `~/src/ferryhand/bin`. A file in that folder is a bundled tool only if all of these hold:

- its first line starts with `#!` (it is a script),
- it has the [marker line](#the-marker-line) within its first 15 lines,
- its name has no dot (so `move-claude.cmd` shims and files like `notes.txt` are skipped) and does not start with `ferryhand-`,
- its name is not `ferryhand` or a built-in command (`list`, `ls`, `help`, `version`).

The marker is what lets `ferryhand` share a folder such as `~/.local/bin` with hundreds of unrelated programs: only files that say they are ferryhand tools are listed. Binaries are recognised by their first two bytes and skipped without being read through.

**Plugins** are executables named `ferryhand-<name>` in any folder on your `PATH`. `ferryhand <name>` runs `ferryhand-<name>`. On Windows, `ferryhand-<name>.exe`, `.cmd`, `.bat` and `.com` also count, and the extension is dropped from the name.

When two tools share a name, the first one found wins:

1. Bundled tools come before plugins.
2. Plugins are searched in `PATH` order, as the shell does.
3. Built-in commands (`list`, `ls`, `help`, `version`) always win: a tool with one of those names is ignored.

Empty `PATH` entries (as in `PATH=:/usr/bin` or a trailing `:`) mean the current folder to the shell. `ferryhand` skips them on purpose, so a folder you happen to `cd` into, such as a freshly cloned repository, cannot add plugins.

Tool names cannot contain `/` or `\`, spaces, or start with `.` or `-`. `ferryhand ../somewhere/script` is rejected with exit status 2 rather than run.

## How tools are run

`ferryhand` replaces itself with the tool (`exec`). The tool gets your arguments unchanged, the same standard input, output and error, and its exit status becomes `ferryhand`'s. Nothing is buffered or rewritten, so `ferryhand <tool>` is safe in pipes and scripts.

- **Bundled Bash tools** (a `#!` line that names `bash`, directly or through `env`) run under the same `bash` that runs `ferryhand`. This works even when the files lost their exec bit (a ZIP download, a copy from Windows, a file system without permissions), and it keeps the bash you chose: `/bin/bash ferryhand move-claude` runs `move-claude` under `/bin/bash` too, not the first `bash` on `PATH`.
- **Other executables** run directly.
- **A bundled tool that is not executable and is not a Bash script** runs through the interpreter on its `#!` line, as the kernel would.

`ferryhand help <tool>` runs `<tool> --help`, so every tool (and plugin) should accept `--help`.

`ferryhand` itself needs Bash 3.2 or newer. Running it with `sh ferryhand` or `zsh ferryhand` hands it over to `bash`. On Windows, `ferryhand.cmd` runs it with Git Bash, so it also works from PowerShell and `cmd`.

## Writing a plugin

A plugin is any program named `ferryhand-<name>` on your `PATH`; it can be written in any language. A minimal one in Bash:

```bash
#!/usr/bin/env bash
# ferryhand-tool: Say hello to everyone named on the command line
set -Eeuo pipefail

case "${1:-}" in
  -h | --help)
    echo "Usage: ferryhand hello NAME..."
    exit 0
    ;;
esac
for name in "$@"; do echo "hello, $name"; done
```

Save it as `~/.local/bin/ferryhand-hello` (or any folder on your `PATH`), then:

```bash
chmod +x ~/.local/bin/ferryhand-hello
ferryhand hello world        # hello, world
ferryhand list               #   hello            Say hello to everyone named on the command line
ferryhand help hello         # Usage: ferryhand hello NAME...
```

Guidelines:

- Make it executable. A `ferryhand-<name>` file without the exec bit is not a plugin.
- Add the [marker line](#the-marker-line) if the plugin is a script: it becomes the plugin's description in `ferryhand list`. Without it, the list shows `(plugin: <path>)`. Compiled plugins always show the path.
- Handle `--help` and exit 0, because `ferryhand help <name>` runs `<name> --help`.
- Follow the usual exit codes: 0 success, 1 error, 2 usage error.
- Do not name a plugin after a bundled tool or a built-in command: it would never run.
- On Windows, a plugin can be a Bash script (run from Git Bash), an `.exe`, or a `.cmd` / `.bat` file in a folder on `PATH`.

## The marker line

The marker line is one comment line near the top of a script:

```bash
# ferryhand-tool: <one-line description>
```

The rules:

- The line starts with exactly `# ferryhand-tool:` (a `#`, one space, `ferryhand-tool:`), with nothing before it.
- It is within the first 15 lines of the file. The `#!` line counts as line 1.
- The rest of the line, without leading spaces (and without a trailing carriage return in CRLF files), is the description shown by `ferryhand list` and `ferryhand help`. Keep it to one short sentence, without a final period, so the list stays on one line per tool.
- Only the first marker line counts.

It works in any language whose comments start with `#`: Bash, POSIX sh, Python, Ruby, Perl. For example, in `move-claude`:

```bash
#!/usr/bin/env bash
#
# ferryhand-tool: Copy a Claude Code conversation to another account, so you can --resume it there
```

The marker is required for bundled tools (it is what makes them tools) and optional for plugins (it only provides the description).

## Adding a bundled tool

To add a tool to this repository, in short:

1. Create `bin/<name>`: a Bash script (Bash 3.2 compatible) with the marker line in its header.
2. Add `bin/<name>.cmd`, a copy of `bin/move-claude.cmd` with the tool name changed, so it runs from PowerShell and `cmd` on Windows. CI fails for a tool without its shim.
3. Add `tests/<name>.bats` and `docs/<name>.md`, and a row in the README's tool table.

The full checklist, with the header to start from and the safety rules, is [Adding a new tool](../CONTRIBUTING.md#adding-a-new-tool) in CONTRIBUTING.md. `setup.sh`, `setup.ps1`, `ferryhand list` and `ferryhand help` pick the new tool up without further changes.

## FAQ and troubleshooting

**`ferryhand list` does not show a tool I installed.** Check that the tool is in the same folder as the real `ferryhand` script (after symbolic links), that its first line is a `#!` line, and that the marker line is within its first 15 lines. For a plugin, check that it is named `ferryhand-<name>`, is executable, and that its folder is on your `PATH` (an empty entry for the current folder does not count).

**Which file does `ferryhand <name>` run?** `ferryhand list` shows the description; for plugins without a marker it shows the path. Bundled tools win over plugins, and the first plugin on `PATH` wins over later ones.

**Can a tool have a dot in its name?** A plugin can (`ferryhand-my.tool` runs as `ferryhand my.tool`). A bundled tool cannot, because a dot marks files such as `.cmd` shims that are not tools.

**Does `ferryhand` add anything to a tool's behaviour?** No. It only finds the tool and runs it with your arguments; the tool's output, errors and exit status are passed through untouched.
