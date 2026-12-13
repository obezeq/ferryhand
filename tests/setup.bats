#!/usr/bin/env bats
# Tests for setup.sh. Run: bats tests/   (MOVE_CLAUDE_BASH=/bin/bash for another bash)
# Every test gets a fake, empty $HOME, with ZDOTDIR and XDG_CONFIG_HOME inside it, so
# no shell startup file outside the test's temp folder can change (even with --yes).

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset FERRYHAND_PREFIX NO_COLOR
  export ZDOTDIR="$HOME" XDG_CONFIG_HOME="$HOME/.config"
  export SHELL=/bin/zsh # ~/.zshrc on every platform
  REPO="$BATS_TEST_DIRNAME/.."
  PREFIX="$BATS_TEST_TMPDIR/prefix"
}

is_windows() {
  case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; esac
  return 1
}

# run_setup ARG...: run the repository's setup.sh, never on a terminal.
run_setup() {
  run "${MOVE_CLAUDE_BASH:-bash}" "$REPO/setup.sh" "$@" </dev/null
}

# fake_repo TOOL...: a copy of setup.sh with a bin/ holding TOOLs that print "TOOL 0.1.0".
fake_repo() {
  local t
  FAKE="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$FAKE/bin"
  cp "$REPO/setup.sh" "$FAKE/setup.sh"
  for t in "$@"; do
    printf '#!/usr/bin/env bash\n# part of ferryhand (test fixture)\necho "%s 0.1.0"\n' "$t" >"$FAKE/bin/$t"
    chmod 0755 "$FAKE/bin/$t"
  done
}

run_fake() {
  run "${MOVE_CLAUDE_BASH:-bash}" "$FAKE/setup.sh" "$@" </dev/null
}

# shellcheck disable=SC2012 # the permission string is all we read
perms_of() { ls -ld "$1" | cut -c1-10; }

# Carriage returns are checked with tr and cmp, which see the bytes as they are. Not
# with grep: Git for Windows' grep drops every CR from a file with CRLF line endings.
# And never through a command substitution: bash re-reads its text, where $'\r' is
# now a raw CR, and Git Bash's bash drops raw CRs from the code it reads, so
# $(grep -c $'\r' FILE) would really run grep -c ''.

# crlf_lines FILE: FILE with every line ending in CRLF.
crlf_lines() {
  local line
  tr -d '\r' <"$1" | while IFS= read -r line || [ -n "$line" ]; do printf '%s\r\n' "$line"; done
}

rc_files_absent() {
  local f
  for f in .zshrc .bashrc .bash_profile .bash_login .profile .cshrc .tcshrc .config/fish/config.fish; do
    [ ! -e "$HOME/$f" ] || return 1
  done
}

# ----------------------------------------------------------------------------- CLI

@test "setup.sh --help shows usage and exits 0" {
  run_setup --help
  [ "$status" -eq 0 ]
  [[ $output == *"Usage: ./setup.sh [TOOL...]"* ]] || false
  for opt in --prefix --uninstall --list --yes --no-modify-path --force --help FERRYHAND_PREFIX "Exit status"; do
    [[ $output == *"$opt"* ]] || false
  done
  [ ! -e "$PREFIX" ]
}

@test "setup.sh: unknown option exits 2" {
  run_setup --bogus
  [ "$status" -eq 2 ]
  [[ $output == *"unknown option: --bogus"* ]] || false
  [[ $output == *"--help"* ]] || false
}

@test "setup.sh: --prefix without a directory exits 2" {
  run_setup --prefix
  [ "$status" -eq 2 ]
  run_setup --prefix=
  [ "$status" -eq 2 ]
}

@test "setup.sh --list prints the tools and installs nothing" {
  run_setup --list --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'ferryhand\nmove-claude')" ]
  [ ! -e "$PREFIX" ]
}

@test "setup.sh: unknown tool exits 2 and installs nothing" {
  run_setup nope --prefix "$PREFIX"
  [ "$status" -eq 2 ]
  [[ $output == *"unknown tool: nope"* ]] || false
  [[ $output == *"move-claude"* ]] || false
  [ ! -e "$PREFIX" ]
}

@test "setup.sh: output has no colour codes when not on a terminal" {
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output != *$'\033'* ]] || false
}

@test "setup.sh works when started with sh" {
  run sh "$REPO/setup.sh" --list </dev/null
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'ferryhand\nmove-claude')" ]
}

@test "setup.sh works under bash in POSIX mode (macOS /bin/sh is bash 3.2 as sh)" {
  local bash_path dir="$BATS_TEST_TMPDIR/shbin"
  bash_path="$(command -v "${MOVE_CLAUDE_BASH:-bash}")"
  # bash --posix, then bash started under the name sh: both parse in POSIX mode, where
  # bash < 5.1 rejects "< <(...)"; the uninstall reads its rc files that way.
  run "$bash_path" --posix "$REPO/setup.sh" --prefix "$PREFIX" </dev/null
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/move-claude" ]
  run "$bash_path" --posix "$REPO/setup.sh" --uninstall --prefix "$PREFIX" </dev/null
  [ "$status" -eq 0 ]
  [ ! -e "$PREFIX/move-claude" ]
  is_windows && return 0 # no symlinks to bash.exe there
  mkdir -p "$dir"
  ln -s "$bash_path" "$dir/sh"
  run "$dir/sh" "$REPO/setup.sh" --prefix "$PREFIX" </dev/null
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/move-claude" ]
  run "$dir/sh" "$REPO/setup.sh" --uninstall --prefix "$PREFIX" </dev/null
  [ "$status" -eq 0 ]
  [[ $output == *"removed $PREFIX/move-claude"* ]] || false
  [ ! -e "$PREFIX/move-claude" ]
}

# sourced_by SHELL...: source setup.sh from SHELL and report what happened after it.
sourced_by() {
  run "$@" -c '. "$1"; echo "status $?"; echo "shell survived"' _ "$REPO/setup.sh"
  [[ $output == *"setup.sh: error: run it, do not source it: ./setup.sh"* ]] || false
  [[ $output == *"status 1"* ]] || false
  [[ $output == *"shell survived" ]] || false
  [ ! -e "$HOME/.local/bin" ]
}

@test "setup.sh refuses to be sourced, and leaves the shell running" {
  sourced_by "${MOVE_CLAUDE_BASH:-bash}"
  sourced_by sh # dash, BusyBox ash, or bash as sh
  # zsh and ksh would otherwise "exec bash" and replace the user's shell.
  local other
  for other in zsh ksh mksh dash; do
    if command -v "$other" >/dev/null 2>&1; then sourced_by "$other"; fi
  done
  if command -v busybox >/dev/null 2>&1; then sourced_by busybox sh; fi
}

@test "setup.sh refuses to be sourced from a script, but runs from one" {
  printf '. "$1"\necho "status $?"\n' >"$BATS_TEST_TMPDIR/caller.sh"
  run sh "$BATS_TEST_TMPDIR/caller.sh" "$REPO/setup.sh"
  [[ $output == *"do not source it"* ]] || false
  [[ $output == *"status 1"* ]] || false
  printf 'sh "$1" --list\n' >"$BATS_TEST_TMPDIR/caller.sh"
  run sh "$BATS_TEST_TMPDIR/caller.sh" "$REPO/setup.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'ferryhand\nmove-claude')" ]
}

@test "setup.sh runs when started with zsh" {
  command -v zsh >/dev/null 2>&1 || skip "zsh is not installed"
  run zsh "$REPO/setup.sh" --prefix "$PREFIX" </dev/null
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/move-claude" ]
}

@test "setup.sh refuses to run under sudo, but runs as plain root" {
  is_windows && skip "no sudo on Windows"
  local as_root=()
  if [ "$(id -u)" -ne 0 ]; then
    # A user namespace makes us root (EUID 0) without real privileges.
    unshare -r true 2>/dev/null || skip "needs root or unshare -r"
    as_root=(unshare -r)
  fi
  run ${as_root[@]+"${as_root[@]}"} env SUDO_USER=someone "${MOVE_CLAUDE_BASH:-bash}" "$REPO/setup.sh" --prefix "$PREFIX" </dev/null
  [ "$status" -eq 1 ]
  [[ $output == *"setup.sh: error: run setup.sh as yourself, without sudo"* ]] || false
  [ ! -e "$PREFIX" ]
  rc_files_absent

  # Plain root with no SUDO_USER (a container, say) installs as usual.
  run ${as_root[@]+"${as_root[@]}"} env SUDO_USER= "${MOVE_CLAUDE_BASH:-bash}" "$REPO/setup.sh" --prefix "$PREFIX" </dev/null
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/move-claude" ]

  run ${as_root[@]+"${as_root[@]}"} env SUDO_USER=someone "${MOVE_CLAUDE_BASH:-bash}" "$REPO/setup.sh" --uninstall --prefix "$PREFIX" </dev/null
  [ "$status" -eq 1 ]
  [[ $output == *"without sudo"* ]] || false
  [ -x "$PREFIX/move-claude" ]
}

@test "setup.sh from a lone copy without bin/ explains what to do" {
  mkdir -p "$BATS_TEST_TMPDIR/lone"
  cp "$REPO/setup.sh" "$BATS_TEST_TMPDIR/lone/"
  run "${MOVE_CLAUDE_BASH:-bash}" "$BATS_TEST_TMPDIR/lone/setup.sh" --prefix "$PREFIX" </dev/null
  [ "$status" -eq 1 ]
  [[ $output == *"no tools found"* ]] || false
  [[ $output == *"git clone https://github.com/obezeq/ferryhand.git"* ]] || false
  [ ! -e "$PREFIX" ]
}

# ----------------------------------------------------------------------------- install

@test "setup.sh installs every tool, mode 755, and verifies it" {
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/move-claude" ]
  cmp -s "$REPO/bin/move-claude" "$PREFIX/move-claude"
  [[ $output == *"$PREFIX/move-claude (installed)"* ]] || false
  [[ $output == *"ok: move-claude "[0-9]* ]] || false
  if is_windows; then
    crlf_lines "$REPO/bin/move-claude.cmd" | cmp -s - "$PREFIX/move-claude.cmd"
  else
    [ "$(perms_of "$PREFIX/move-claude")" = "-rwxr-xr-x" ]
    [ ! -e "$PREFIX/move-claude.cmd" ]
  fi
  run "$PREFIX/move-claude" --version
  [ "$status" -eq 0 ]
}

@test "setup.sh installs ferryhand, verifies it, and it finds the tools next to it" {
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/ferryhand" ]
  cmp -s "$REPO/bin/ferryhand" "$PREFIX/ferryhand"
  [[ $output == *"$PREFIX/ferryhand (installed)"* ]] || false
  [[ $output == *"ok: ferryhand "[0-9]* ]] || false
  cd "$BATS_TEST_TMPDIR" # not the repository: the tools must come from the prefix
  run "$PREFIX/ferryhand" list
  [ "$status" -eq 0 ]
  [[ $output == *"move-claude"*"Copy a Claude Code conversation"* ]] || false
  run "$PREFIX/ferryhand" move-claude --version
  [ "$status" -eq 0 ]
  [[ $output == "move-claude "[0-9]* ]] || false
}

@test "setup.sh TOOL installs only that tool" {
  fake_repo alpha beta
  run_fake --list
  [ "$output" = "$(printf 'alpha\nbeta')" ]
  run_fake beta beta --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/beta" ]
  [ ! -e "$PREFIX/alpha" ]
  [[ $output == *"ok: beta 0.1.0"* ]] || false
  [ "$(grep -c "(installed)" <<<"$output")" -eq 1 ]
}

@test "setup.sh installs move-claude when named" {
  run_setup move-claude --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ -x "$PREFIX/move-claude" ]
}

@test "setup.sh: --prefix with spaces, --prefix=DIR and FERRYHAND_PREFIX" {
  local dir="$BATS_TEST_TMPDIR/my tools/bin dir"
  run_setup --prefix "$dir"
  [ "$status" -eq 0 ]
  [ -x "$dir/move-claude" ]
  [[ $output == *"Installing to $dir:"* ]] || false

  run_setup "--prefix=$dir 2/"
  [ "$status" -eq 0 ]
  [ -x "$dir 2/move-claude" ]

  FERRYHAND_PREFIX="$dir 3" run_setup
  [ "$status" -eq 0 ]
  [ -x "$dir 3/move-claude" ]
}

@test "setup.sh installs to ~/.local/bin by default and expands a literal ~" {
  run_setup
  [ "$status" -eq 0 ]
  [ -x "$HOME/.local/bin/move-claude" ]
  run_setup '--prefix=~/tools'
  [ "$status" -eq 0 ]
  [ -x "$HOME/tools/move-claude" ]
  [ ! -e "./~" ]
}

@test "setup.sh: a relative --prefix becomes absolute" {
  mkdir -p "$BATS_TEST_TMPDIR/cwd"
  cd "$BATS_TEST_TMPDIR/cwd"
  run_setup --prefix rel/bin
  [ "$status" -eq 0 ]
  [ -x "$BATS_TEST_TMPDIR/cwd/rel/bin/move-claude" ]
  [[ $output == *"Installing to $BATS_TEST_TMPDIR/cwd/rel/bin:"* ]] || false
}

@test "setup.sh: re-installing is safe and leaves no temp files" {
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"$PREFIX/move-claude (unchanged)"* ]] || false
  [[ $output == *"$PREFIX/ferryhand (unchanged)"* ]] || false
  cmp -s "$REPO/bin/move-claude" "$PREFIX/move-claude"
  cmp -s "$REPO/bin/ferryhand" "$PREFIX/ferryhand"
  [ -z "$(ls -A "$PREFIX" | grep '^\.' || true)" ] # temp files are .TOOL.XXXXXX
}

@test "setup.sh replaces an outdated copy" {
  mkdir -p "$PREFIX"
  # An older ferryhand release: it names the project, so it is ours to update.
  printf '#!/bin/sh\n# https://github.com/obezeq/ferryhand\necho old\n' >"$PREFIX/move-claude"
  chmod 0600 "$PREFIX/move-claude"
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"$PREFIX/move-claude (updated)"* ]] || false
  cmp -s "$REPO/bin/move-claude" "$PREFIX/move-claude"
  is_windows || [ "$(perms_of "$PREFIX/move-claude")" = "-rwxr-xr-x" ]
}

@test "setup.sh skips a same-named file it did not install, and exits 1" {
  fake_repo alpha beta
  mkdir -p "$PREFIX"
  printf '#!/bin/sh\necho somebody else\n' >"$PREFIX/alpha"
  chmod 0700 "$PREFIX/alpha"
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 1 ]
  [[ $output == *"setup.sh: warning: skipped $PREFIX/alpha: not installed by ferryhand (use --force to replace it)"* ]] || false
  [[ $output == *"setup.sh: error: skipped 1 file(s)"* ]] || false
  [[ $output != *"$PREFIX/alpha ("* ]] # no installed/updated line for it
  [[ $output != *"ok: alpha 0.1.0"* ]] # the foreign file is not run either
  [[ $output != *"Done."* ]] || false
  [ "$(cat "$PREFIX/alpha")" = "$(printf '#!/bin/sh\necho somebody else')" ]
  is_windows || [ "$(perms_of "$PREFIX/alpha")" = "-rwx------" ]
  # The other tools are still installed and verified.
  [ -x "$PREFIX/beta" ]
  [[ $output == *"$PREFIX/beta (installed)"* ]] || false
  [[ $output == *"ok: beta 0.1.0"* ]] || false
}

@test "setup.sh skips a dangling symlink it did not install" {
  is_windows && skip "no symlinks on Windows"
  fake_repo alpha
  mkdir -p "$PREFIX"
  ln -s "$BATS_TEST_TMPDIR/nowhere" "$PREFIX/alpha"
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 1 ]
  [[ $output == *"skipped $PREFIX/alpha: not installed by ferryhand"* ]] || false
  [ -L "$PREFIX/alpha" ]
}

@test "setup.sh --force replaces a same-named file it did not install" {
  fake_repo alpha beta
  mkdir -p "$PREFIX"
  printf '#!/bin/sh\necho somebody else\n' >"$PREFIX/alpha"
  run_fake --force --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output != *"skipped"* ]] || false
  [[ $output == *"$PREFIX/alpha (updated)"* ]] || false
  [[ $output == *"ok: alpha 0.1.0"* ]] || false
  cmp -s "$FAKE/bin/alpha" "$PREFIX/alpha"
  is_windows || [ "$(perms_of "$PREFIX/alpha")" = "-rwxr-xr-x" ]
}

@test "setup.sh still updates a file it installed earlier, without --force" {
  fake_repo alpha
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  # A newer release in the repository: the installed copy matches no longer.
  printf '#!/usr/bin/env bash\n# part of ferryhand (test fixture)\necho "alpha 0.2.0"\n' >"$FAKE/bin/alpha"
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output != *"skipped"* ]] || false
  [[ $output == *"$PREFIX/alpha (updated)"* ]] || false
  [[ $output == *"ok: alpha 0.2.0"* ]] || false
  # A copy that matches bin/ byte for byte is ours even without the project name.
  printf '#!/bin/sh\necho "alpha 0.3.0"\n' >"$FAKE/bin/alpha"
  cp "$FAKE/bin/alpha" "$PREFIX/alpha"
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"$PREFIX/alpha (unchanged)"* ]] || false
}

@test "setup.sh on Git Bash skips a .cmd shim it did not install" {
  fake_windows
  mkdir -p "$PREFIX"
  local other="$BATS_TEST_TMPDIR/other.cmd"
  printf '@echo off\r\necho other\r\n' >"$other"
  cp "$other" "$PREFIX/move-claude.cmd"
  run_setup move-claude --prefix "$PREFIX"
  [ "$status" -eq 1 ]
  [[ $output == *"skipped $PREFIX/move-claude.cmd: not installed by ferryhand"* ]] || false
  cmp -s "$other" "$PREFIX/move-claude.cmd"
  [ -x "$PREFIX/move-claude" ]
  run_setup move-claude --force --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  grep -qF '%HERE%move-claude"' "$PREFIX/move-claude.cmd"
  crlf_lines "$REPO/bin/move-claude.cmd" | cmp -s - "$PREFIX/move-claude.cmd"
}

# crlf_repo: a fake_repo with an LF tool, alpha, and a CRLF one, crlf.
crlf_repo() {
  fake_repo alpha crlf
  printf '#!/usr/bin/env bash\r\necho "crlf 0.1.0"\r\n' >"$FAKE/bin/crlf"
}

# installed_with_lf: run_fake installed crlf_repo's tools with LF, and said so for crlf only.
installed_with_lf() {
  [ "$status" -eq 0 ]
  [[ $output == *"bin/crlf has CRLF line endings; installing it with LF"* ]] || false
  [[ $output != *"bin/alpha has CRLF"* ]] || false
  printf '#!/usr/bin/env bash\necho "crlf 0.1.0"\n' | cmp -s - "$PREFIX/crlf"
  cmp -s "$FAKE/bin/alpha" "$PREFIX/alpha"
  [[ $output == *"ok: crlf 0.1.0"* ]] || false
}

@test "setup.sh installs a CRLF checkout with LF line endings" {
  crlf_repo
  run_fake --prefix "$PREFIX"
  installed_with_lf
}

@test "setup.sh on Git Bash installs a CRLF checkout with LF line endings" {
  fake_windows
  crlf_repo
  # Git for Windows' grep (and fake_windows' one) cannot see the CRs.
  run grep -c "$(printf '\r')" "$FAKE/bin/crlf"
  [ "$output" = "0" ]
  run_fake --prefix "$PREFIX"
  installed_with_lf
}

@test "setup.sh fails when an installed tool does not run" {
  fake_repo broken
  printf '#!/usr/bin/env bash\necho "boom" >&2\nexit 3\n' >"$FAKE/bin/broken"
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 1 ]
  [[ $output == *"the installed broken does not run"* ]] || false
  [[ $output == *"boom"* ]] || false
}

@test "setup.sh: a prefix that is a file is an error" {
  : >"$PREFIX"
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 1 ]
  [[ $output == *"not a directory"* ]] || false
}

@test "setup.sh: an unwritable prefix is an error, with no sudo" {
  is_windows && skip "no POSIX permissions on Windows"
  [ "$(id -u)" -ne 0 ] || skip "root can write anywhere"
  mkdir -p "$PREFIX"
  chmod 0555 "$PREFIX"
  run_setup --prefix "$PREFIX"
  chmod 0755 "$PREFIX"
  [ "$status" -eq 1 ]
  [[ $output == *"cannot write to $PREFIX"* ]] || false
  [ ! -e "$PREFIX/move-claude" ]
}

# ----------------------------------------------------------------------------- uninstall

@test "setup.sh --uninstall removes exactly what it installed" {
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  printf 'mine\n' >"$PREFIX/other-tool"
  run_setup --uninstall --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"removed $PREFIX/move-claude"* ]] || false
  [[ $output == *"removed $PREFIX/ferryhand"* ]] || false
  [ ! -e "$PREFIX/move-claude" ]
  [ ! -e "$PREFIX/move-claude.cmd" ]
  [ ! -e "$PREFIX/ferryhand" ]
  [ ! -e "$PREFIX/ferryhand.cmd" ]
  [ -f "$PREFIX/other-tool" ]
  run_setup --uninstall --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"nothing to remove"* ]] || false
}

@test "setup.sh --uninstall TOOL removes only that tool" {
  fake_repo alpha beta
  run_fake --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  run_fake --uninstall alpha --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ ! -e "$PREFIX/alpha" ]
  [ -x "$PREFIX/beta" ]
}

@test "setup.sh --uninstall keeps a same-named file it did not install" {
  mkdir -p "$PREFIX"
  printf '#!/bin/sh\necho somebody else\n' >"$PREFIX/move-claude"
  printf '@echo off\r\necho other\r\n' >"$PREFIX/move-claude.cmd"
  run_setup --uninstall --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"kept $PREFIX/move-claude: it was not installed by ferryhand"* ]] || false
  [ -f "$PREFIX/move-claude" ]
  [ -f "$PREFIX/move-claude.cmd" ]
}

@test "setup.sh --uninstall removes the shim it installs, and an older one" {
  mkdir -p "$PREFIX"
  cp "$REPO/bin/move-claude.cmd" "$PREFIX/move-claude.cmd"
  printf '@echo off\r\n"%%GITBASH%%" "%%~dp0ferryhand" %%*\r\n' >"$PREFIX/ferryhand.cmd"
  run_setup --uninstall --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [ ! -e "$PREFIX/move-claude.cmd" ]
  [ ! -e "$PREFIX/ferryhand.cmd" ]
}

@test "setup.sh --uninstall points at the PATH line it added" {
  run_setup --yes --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  run_setup --uninstall --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  [[ $output == *"$HOME/.zshrc still has the PATH line"* ]] || false
  grep -qF "# Added by ferryhand setup.sh" "$HOME/.zshrc"
}

# ----------------------------------------------------------------------------- PATH

@test "setup.sh shows the PATH line when the prefix is not on PATH" {
  run_setup
  [ "$status" -eq 0 ]
  [[ $output == *"$HOME/.local/bin is not on your PATH"* ]] || false
  [[ $output == *"Add this line to $HOME/.zshrc:"* ]] || false
  [[ $output == *'export PATH="$HOME/.local/bin:$PATH"'* ]] || false
}

@test "setup.sh says nothing to add when the prefix is on PATH" {
  PATH="$PREFIX/:$PATH" run_setup --prefix "$PREFIX" --yes
  [ "$status" -eq 0 ]
  [[ $output == *"$PREFIX is on your PATH"* ]] || false
  [[ $output == *"Done. Try: ferryhand --help"* ]] || false
  rc_files_absent
}

@test "setup.sh without a terminal and without --yes edits no rc file" {
  for sh in zsh bash fish sh tcsh; do
    SHELL="/bin/$sh" run_setup --prefix "$PREFIX"
    [ "$status" -eq 0 ]
    [[ $output == *"was not changed"* ]] || false
  done
  rc_files_absent
}

@test "setup.sh --yes --no-modify-path shows the PATH line and edits no rc file" {
  for sh in zsh bash fish sh tcsh; do
    SHELL="/bin/$sh" run_setup --yes --no-modify-path
    [ "$status" -eq 0 ]
    [[ $output == *"Add this line to "* ]] || false
    [[ $output == *"was not changed (--no-modify-path)"* ]] || false
    [[ $output != *"added it to"* ]] || false
  done
  rc_files_absent
  # An existing rc file is left byte for byte as it was.
  printf 'alias ll="ls -l"\n' >"$HOME/.zshrc"
  run_setup --yes --no-modify-path
  [ "$status" -eq 0 ]
  [[ $output == *'export PATH="$HOME/.local/bin:$PATH"'* ]] || false
  [ "$(cat "$HOME/.zshrc")" = 'alias ll="ls -l"' ]
}

@test "setup.sh --yes adds the PATH line exactly once" {
  run_setup --yes
  [ "$status" -eq 0 ]
  [[ $output == *"added it to $HOME/.zshrc"* ]] || false
  run_setup --yes
  [ "$status" -eq 0 ]
  [[ $output == *"$HOME/.zshrc already adds it"* ]] || false
  [ "$(grep -c 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.zshrc")" -eq 1 ]
  [ "$(grep -c '# Added by ferryhand setup.sh' "$HOME/.zshrc")" -eq 1 ]
}

@test "setup.sh --yes appends to an existing rc file without changing it" {
  printf 'alias ll="ls -l"' >"$HOME/.zshrc" # no trailing newline
  run_setup --yes
  [ "$status" -eq 0 ]
  [ "$(head -n 1 "$HOME/.zshrc")" = 'alias ll="ls -l"' ]
  [ "$(tail -n 1 "$HOME/.zshrc")" = 'export PATH="$HOME/.local/bin:$PATH"' ]
}

@test "setup.sh --yes honours ZDOTDIR" {
  export ZDOTDIR="$HOME/zdot"
  run_setup --yes
  [ "$status" -eq 0 ]
  grep -qF 'export PATH="$HOME/.local/bin:$PATH"' "$ZDOTDIR/.zshrc"
  [ ! -e "$HOME/.zshrc" ]
  run_setup --uninstall
  [ "$status" -eq 0 ]
  [[ $output == *"$ZDOTDIR/.zshrc still has the PATH line"* ]] || false
}

@test "setup.sh --yes uses \$HOME when ZDOTDIR and XDG_CONFIG_HOME are unset" {
  unset ZDOTDIR XDG_CONFIG_HOME # safe: HOME is the test's own
  run_setup --yes
  [ "$status" -eq 0 ]
  grep -qF 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.zshrc"
  SHELL=/usr/bin/fish run_setup --yes
  [ "$status" -eq 0 ]
  [ "$(tail -n 1 "$HOME/.config/fish/config.fish")" = 'fish_add_path "$HOME/.local/bin"' ]
}

@test "setup.sh --yes uses fish syntax for fish" {
  SHELL=/usr/bin/fish run_setup --yes
  [ "$status" -eq 0 ]
  [ "$(tail -n 1 "$HOME/.config/fish/config.fish")" = 'fish_add_path "$HOME/.local/bin"' ]
}

@test "setup.sh --yes honours XDG_CONFIG_HOME for fish" {
  export XDG_CONFIG_HOME="$HOME/xdg"
  SHELL=/usr/bin/fish run_setup --yes
  [ "$status" -eq 0 ]
  [[ $output == *"added it to $XDG_CONFIG_HOME/fish/config.fish"* ]] || false
  [ "$(tail -n 1 "$XDG_CONFIG_HOME/fish/config.fish")" = 'fish_add_path "$HOME/.local/bin"' ]
  rc_files_absent
  run_setup --uninstall
  [ "$status" -eq 0 ]
  [[ $output == *"$XDG_CONFIG_HOME/fish/config.fish still has the PATH line"* ]] || false
}

@test "setup.sh --yes picks the bash startup file for the platform" {
  if [ "$(uname -s)" = Darwin ]; then
    # Login shells on macOS: use the file bash already reads instead of hiding it.
    printf '# mine\n' >"$HOME/.profile"
    SHELL=/bin/bash run_setup --yes
    [ "$status" -eq 0 ]
    grep -qF 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.profile"
    [ ! -e "$HOME/.bash_profile" ]
  else
    SHELL=/bin/bash run_setup --yes
    [ "$status" -eq 0 ]
    grep -qF 'export PATH="$HOME/.local/bin:$PATH"' "$HOME/.bashrc"
  fi
}

@test "setup.sh --yes quotes a prefix with spaces outside HOME" {
  local dir="$BATS_TEST_TMPDIR/my tools"
  run_setup --yes --prefix "$dir"
  [ "$status" -eq 0 ]
  [ "$(tail -n 1 "$HOME/.zshrc")" = "export PATH=\"$dir:\$PATH\"" ]
}

@test "setup.sh does not write a PATH line it cannot quote safely" {
  local dir="$BATS_TEST_TMPDIR/a\$b"
  run_setup --yes --prefix "$dir"
  [ "$status" -eq 0 ]
  [ -x "$dir/move-claude" ]
  [[ $output == *"Add $dir to PATH"* ]] || false
  rc_files_absent
}

# fake_windows: make setup.sh see Git Bash, by putting first on PATH a fake uname, a
# grep that drops the CRs of a CRLF file and, unless there is a real one, a cygpath.
fake_windows() {
  local bin="$BATS_TEST_TMPDIR/fake-windows" real_grep
  real_grep="$(command -v grep)"
  mkdir -p "$bin"
  printf '#!/bin/sh\necho MINGW64_NT-10.0-19045\n' >"$bin/uname"
  # Git for Windows 2.56.1(2) and later ship MSYS2's grep 3.12, patched to read a file
  # with CRLF line endings without any of its CRs (-U turns that off; setup.sh does not
  # use it). This one hands such files to the real grep as CR-less copies.
  {
    printf '#!/bin/sh\nreal=%s tmp=%s\n' "'$real_grep'" "'$bin/grep-tmp'"
    cat <<'EOF'
cr="$(printf '\r')" n=0
mkdir -p "$tmp"
for arg do
  if [ -f "$arg" ] && "$real" -q "$cr\$" "$arg"; then
    n=$((n + 1))
    tr -d '\r' <"$arg" >"$tmp/$$.$n"
    arg="$tmp/$$.$n"
  fi
  set -- "$@" "$arg"
  shift
done
"$real" "$@"
status=$?
rm -f "$tmp/$$".*
exit "$status"
EOF
  } >"$bin/grep"
  if ! command -v cygpath >/dev/null 2>&1; then
    # Git Bash's cygpath -w gives a drive letter and backslashes, unlike the path setup.sh has.
    cat >"$bin/cygpath" <<'EOF'
#!/bin/sh
[ "$#" -eq 2 ] && [ "$1" = -w ] || exit 1
printf 'C:%s\n' "$2" | tr / '\\'
EOF
  fi
  chmod 0755 "$bin"/*
  PATH="$bin:$PATH"
}

@test "setup.sh on Git Bash points at setup.ps1 instead of rewriting the user Path" {
  fake_windows
  run_setup --prefix "$PREFIX"
  [ "$status" -eq 0 ]
  crlf_lines "$REPO/bin/move-claude.cmd" | cmp -s - "$PREFIX/move-claude.cmd"
  [[ $output == *"PowerShell and cmd"* ]] || false
  # The REG_EXPAND_SZ user Path must not be rewritten (that expands its %VARIABLES%).
  [[ $output != *"SetEnvironmentVariable"* ]] || false
  [[ $output == *".\\setup.ps1"* ]] || false
  # PowerShell gets Windows paths (C:\Users\RUNNER~1\...), not the /tmp/... of Git Bash.
  local win_ps1 win_prefix
  win_ps1="$(cygpath -w "$(cd "$REPO" && pwd -P)/setup.ps1")"
  win_prefix="$(cygpath -w "$PREFIX")"
  [ "$win_prefix" != "$PREFIX" ]
  [[ $output == *"powershell -ExecutionPolicy Bypass -File \"$win_ps1\" -Prefix \"$win_prefix\""* ]] || false
  [[ $output == *"once $win_prefix"* ]] || false
  [[ $output == *"rundll32 sysdm.cpl,EditEnvironmentVariables"* ]] || false
}

@test "setup.sh on Git Bash does not print a command it cannot quote" {
  fake_windows
  local dir="$BATS_TEST_TMPDIR/a%b"
  run_setup --prefix "$dir"
  [ "$status" -eq 0 ]
  [[ $output == *"-File .\\setup.ps1 -Prefix <the folder above>"* ]] || false
  [[ $output != *"-Prefix \"$dir\""* ]] || false
}
