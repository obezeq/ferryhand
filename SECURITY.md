# Security Policy

## Reporting a vulnerability

Please do not open a public issue for a security problem. Report it privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**, or go straight to <https://github.com/obezeq/ferryhand/security/advisories/new>.

Include:

- what you found and why it matters,
- the steps or files that reproduce it,
- the affected tool and version (`ferryhand --version`, `move-claude --version`; for `setup.sh` or `setup.ps1`, the release or commit you used),
- your operating system and shell (Bash version; PowerShell version for `setup.ps1`).

You should get a first response within a few days. A confirmed vulnerability is fixed in a new release and disclosed in a GitHub security advisory that credits you, unless you prefer otherwise.

## Scope

In scope: anything in this repository, including

- loss or corruption of user data, or an overwrite without a backup;
- a tool reading or writing outside the folders it is meant to use;
- code execution through crafted input, such as file names, session files or shell startup files;
- `ferryhand` running a program you did not ask for;
- `setup.sh` or `setup.ps1` writing outside the install folder, changing `PATH` without consent, or uninstalling files they did not install;
- weaknesses in the CI and release workflows.

Out of scope: problems in Claude Code, Git for Windows, Bash, PowerShell or other software the tools work with (report those to their vendors), and plugins: a `ferryhand-<name>` program on your `PATH` is your own code, and `ferryhand` runs it with your permissions.

## How the tools protect your data

- **No network.** The tools and both installers read and write local files only. They send nothing anywhere and check for no updates.
- **`move-claude` never changes the source account,** and backs up everything it overwrites in the destination first, under `${XDG_STATE_HOME:-~/.local/state}/ferryhand/move-claude/backups/` or `MOVE_CLAUDE_BACKUP_DIR`. Two things in the destination are replaced rather than merged, both after a backup: the conversation's task list, and an older copy of the same conversation in another project folder, which would break `--resume`.
- **Private files.** `move-claude` runs with `umask 077`: new account folders (mode 700), backups and temporary files are readable only by you. It does not copy login credentials; a new account needs `/login`.
- **Shell startup files are read, never run.** `move-claude` finds account aliases by matching text in `~/.bashrc`, `~/.zshrc` and similar files; it does not source or execute them.
- **`ferryhand` runs only programs that are clearly tools.** Bundled tools must carry the `# ferryhand-tool:` marker line; plugins must be executables named `ferryhand-<name>` on `PATH`. It rejects tool names containing `/` or `\` or starting with `.` or `-`, and ignores empty `PATH` entries, so a folder you `cd` into cannot supply a plugin.
- **`setup.sh`** never uses `sudo` and refuses to run under it. It writes only into the install folder and, if you agree or pass `--yes`, appends one `PATH` line to your shell's startup file.
- **`setup.ps1`** needs no administrator rights and warns before going on in an elevated session. It changes only your user `Path` (never the machine `Path`), only with your consent, keeps `%VARIABLES%` in it intact, and supports `-WhatIf`. The `-ExecutionPolicy Bypass` shown in the README applies to that one PowerShell process only.
- **Uninstalling** with either installer removes only files it recognises as its own; a program of the same name that ferryhand did not install is kept, with a warning.

Conversation files and backups can contain secrets that appeared in your sessions (API keys, tokens, file contents). The tools copy them as they are, between folders you own. Treat backups as private and delete them when you no longer need them; nothing deletes them automatically.

## Verifying a release

Releases are built by [release.yml](.github/workflows/release.yml), only from commits on `main` that passed CI. Each release has two archives, `ferryhand-X.Y.Z.tar.gz` and `ferryhand-X.Y.Z.zip`, a `SHA256SUMS` file and a signed build provenance attestation for both archives. GitHub's automatic "Source code" downloads are not attested; use the `ferryhand-X.Y.Z` archives.

Check the checksums, in the folder holding the downloaded files:

```bash
sha256sum --check --ignore-missing SHA256SUMS    # Linux, Git Bash
shasum -a 256 --check SHA256SUMS                 # macOS (download both archives first)
```

Check with the [GitHub CLI](https://cli.github.com/) that an archive was built from this repository by its release workflow:

```bash
gh attestation verify ferryhand-X.Y.Z.tar.gz --repo obezeq/ferryhand \
  --signer-workflow obezeq/ferryhand/.github/workflows/release.yml
```

## Supported versions

Only the latest release receives security fixes. Each tool's own version is shown by `<tool> --version`.
