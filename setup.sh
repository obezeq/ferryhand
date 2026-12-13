#!/usr/bin/env bash
# setup.sh - install or uninstall the ferryhand tools.
# https://github.com/obezeq/ferryhand - MIT License
#
# Works with Bash 3.2+ (the stock bash on macOS) on Linux, macOS, WSL and
# Windows (Git Bash, MSYS2, Cygwin), using only POSIX utilities that behave the
# same with GNU, BSD and BusyBox. It never uses sudo, and it writes only inside
# the install directory plus, if you agree (and did not pass --no-modify-path),
# one PATH line in your shell's startup file. On Windows without Git Bash, use setup.ps1 from PowerShell.

# Plain POSIX sh up to "set +o posix", so `sh setup.sh` and `zsh setup.sh` still work.

# Refuse to be sourced, before anything that could exit or replace the caller's
# shell. bash and zsh can tell directly. Other shells allow "return" only in a
# sourced file, except that dash (and some ash builds) also allow it at the top
# level of a script they run, so there $0 must also not be this file.
_ferryhand_sourced=0
if [ -n "${ZSH_VERSION:-}" ]; then
  case "${ZSH_EVAL_CONTEXT:-}" in *:file) _ferryhand_sourced=1 ;; esac
elif [ -n "${BASH_VERSION:-}" ]; then
  [ "${BASH_SOURCE[0]}" = "$0" ] || _ferryhand_sourced=1
elif (return 0 2>/dev/null); then
  # The pattern is the second line of this file: is $0 this script?
  grep -q -e '^# setup\.sh - install or uninstall the ferryhand tools' -- "$0" 2>/dev/null || _ferryhand_sourced=1
fi
if [ "$_ferryhand_sourced" -eq 1 ]; then
  unset _ferryhand_sourced
  echo 'setup.sh: error: run it, do not source it: ./setup.sh' >&2
  return 1
fi
unset _ferryhand_sourced

if [ -z "${BASH_VERSION:-}" ]; then
  if command -v bash >/dev/null 2>&1 && [ -f "$0" ]; then
    exec bash "$0" "$@"
  fi
  echo "setup.sh: error: this script needs bash. Run: bash setup.sh" >&2
  exit 1
fi
if [ "${BASH_VERSINFO[0]}" -lt 3 ] || { [ "${BASH_VERSINFO[0]}" -eq 3 ] && [ "${BASH_VERSINFO[1]}" -lt 2 ]; }; then
  echo "setup.sh: error: bash 3.2 or newer is required (this is bash $BASH_VERSION)" >&2
  exit 1
fi
# bash runs in POSIX mode when started as sh (macOS /bin/sh is bash 3.2) or with
# POSIXLY_CORRECT set; there bash < 5.1 cannot parse the "< <(...)" used below.
set +o posix 2>/dev/null || true

set -euo pipefail
unset CDPATH
export LC_ALL=C # predictable globbing, matching and messages

PROG="setup.sh"
REPO_URL="https://github.com/obezeq/ferryhand"
RC_MARKER="# Added by ferryhand setup.sh"
# What the tools need at run time (setup.sh itself uses a subset of these).
REQUIRED_TOOLS=(awk cat cmp cp cut date find grep head mkdir mktemp sed sort stat tail tr wc)

# ---------- output ----------
# Colour only on a terminal, and never with NO_COLOR (https://no-color.org) or TERM=dumb.
wants_color() { [ -t "$1" ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ]; }
if wants_color 1; then
  C_BOLD=$'\033[1m' C_GREEN=$'\033[32m' C_RESET=$'\033[0m'
else
  C_BOLD="" C_GREEN="" C_RESET=""
fi
if wants_color 2; then
  C_RED=$'\033[31m' C_YELLOW=$'\033[33m' C_ERESET=$'\033[0m'
else
  C_RED="" C_YELLOW="" C_ERESET=""
fi

step() { printf '%s==>%s %s\n' "$C_BOLD" "$C_RESET" "$*"; }
ok() { printf '%s  ok:%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '%s: %swarning:%s %s\n' "$PROG" "$C_YELLOW" "$C_ERESET" "$*" >&2; }
die() {
  printf '%s: %serror:%s %s\n' "$PROG" "$C_RED" "$C_ERESET" "$*" >&2
  exit 1
}
usage_err() {
  printf '%s: %serror:%s %s\n' "$PROG" "$C_RED" "$C_ERESET" "$*" >&2
  printf "Try '%s --help' for usage.\n" "$PROG" >&2
  exit 2
}

usage() {
  cat <<EOF
Usage: ./setup.sh [TOOL...] [options]

Install the ferryhand tools (every tool in bin/, or only the TOOLs named) into a
directory on your PATH. Running it again is safe: it updates the tools in place.

Options:
  --prefix DIR      install directory (default: \$FERRYHAND_PREFIX, else ~/.local/bin)
  --uninstall       remove the tools (and their .cmd shims) from the install directory
  --list            list the available tools and exit
  -y, --yes         do not ask; add the install directory to your PATH if needed
  --no-modify-path  never edit a shell startup file (the PATH line is still shown)
  --force           replace a same-named file in the install directory that
                    ferryhand did not install (without it, such a file is skipped)
  -h, --help        show this help

Examples:
  ./setup.sh                          install every tool
  ./setup.sh move-claude              install only move-claude
  ./setup.sh --prefix /opt/tools/bin  install somewhere else
  ./setup.sh --yes --no-modify-path   install without asking or editing startup files
  ./setup.sh --uninstall              remove every tool

If the install directory is not on your PATH, setup.sh shows the line to add to
your shell's startup file and adds it once if you agree (or pass --yes), unless
you pass --no-modify-path. It never uses sudo. On Windows, run it from Git Bash,
or run setup.ps1 from PowerShell.

Exit status: 0 success, 1 error (including a file skipped because ferryhand did
not install it), 2 usage error.
EOF
}

TMP_FILE=""
trap '[ -z "$TMP_FILE" ] || rm -f -- "$TMP_FILE"' EXIT
trap 'exit 130' INT # exiting runs the EXIT trap, so no temp file is left behind
trap 'exit 143' TERM

# ---------- arguments ----------
PREFIX="${FERRYHAND_PREFIX:-}"
ACTION="install"
LIST=0
ASSUME_YES=0
MODIFY_PATH=1
FORCE=0
REQUESTED=()

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      if [ $# -lt 2 ] || [ -z "$2" ]; then usage_err "--prefix requires a directory"; fi
      PREFIX="$2"
      shift 2
      ;;
    --prefix=*)
      PREFIX="${1#--prefix=}"
      [ -n "$PREFIX" ] || usage_err "--prefix requires a directory"
      shift
      ;;
    --uninstall) ACTION="uninstall"; shift ;;
    --list) LIST=1; shift ;;
    -y | --yes) ASSUME_YES=1; shift ;;
    --no-modify-path) MODIFY_PATH=0; shift ;;
    --force) FORCE=1; shift ;;
    -h | --help) usage; exit 0 ;;
    --)
      shift
      while [ $# -gt 0 ]; do REQUESTED+=("$1"); shift; done
      ;;
    -*) usage_err "unknown option: $1" ;;
    *) REQUESTED+=("$1"); shift ;;
  esac
done

# ---------- tools ----------
case "${BASH_SOURCE[0]}" in
  */*) SCRIPT_DIR="${BASH_SOURCE[0]%/*}" ;;
  *) SCRIPT_DIR="." ;;
esac
SCRIPT_DIR="$(cd -- "${SCRIPT_DIR:-/}" && pwd -P)" || die "cannot open the folder setup.sh is in"
BIN_DIR="$SCRIPT_DIR/bin"

# A tool is a regular file in bin/ whose name has no extension (globs are sorted).
AVAILABLE=()
for f in "$BIN_DIR"/*; do
  [ -f "$f" ] || continue
  name="${f##*/}"
  case "$name" in *.*) continue ;; esac
  AVAILABLE+=("$name")
done
if [ "${#AVAILABLE[@]}" -eq 0 ]; then
  die "no tools found in $BIN_DIR. setup.sh installs the tools from the bin/ folder next to it, so run it from a full copy of the repository:
  git clone $REPO_URL.git && cd ferryhand && ./setup.sh"
fi

if [ "$LIST" -eq 1 ]; then
  printf '%s\n' "${AVAILABLE[@]}"
  exit 0
fi

contains() { # NEEDLE [ITEM...]: is NEEDLE one of the ITEMs?
  local needle="$1" item
  shift
  for item in "$@"; do
    if [ "$item" = "$needle" ]; then return 0; fi
  done
  return 1
}

# The tools to act on: the named ones (each once), or all of them.
TOOLS=()
if [ "${#REQUESTED[@]}" -gt 0 ]; then
  for t in "${REQUESTED[@]}"; do
    contains "$t" "${AVAILABLE[@]}" || usage_err "unknown tool: $t (available: ${AVAILABLE[*]})"
    contains "$t" ${TOOLS[@]+"${TOOLS[@]}"} || TOOLS+=("$t")
  done
else
  TOOLS=("${AVAILABLE[@]}")
fi

# ---------- install directory ----------
if [ -z "$PREFIX" ]; then
  [ -n "${HOME:-}" ] || die "HOME is not set; choose the install directory with --prefix DIR"
  PREFIX="$HOME/.local/bin"
fi
# "--prefix=~/bin" and FERRYHAND_PREFIX="~/bin" arrive with a literal tilde.
case "$PREFIX" in
  \~ | \~/*)
    [ -n "${HOME:-}" ] || die "HOME is not set; cannot expand $PREFIX"
    PREFIX="$HOME${PREFIX#\~}"
    ;;
esac
while [ "${#PREFIX}" -gt 1 ] && [ "${PREFIX%/}" != "$PREFIX" ]; do PREFIX="${PREFIX%/}"; done

# ---------- platform ----------
PLATFORM="other"
IS_WINDOWS=0
UNAME_S="$(uname -s 2>/dev/null || echo unknown)"
case "$UNAME_S" in
  Linux)
    PLATFORM="linux"
    if grep -qi microsoft /proc/version 2>/dev/null; then PLATFORM="wsl"; fi
    ;;
  Darwin) PLATFORM="macos" ;;
  MINGW* | MSYS*) PLATFORM="gitbash"; IS_WINDOWS=1 ;;
  CYGWIN*) PLATFORM="cygwin"; IS_WINDOWS=1 ;;
esac

# ---------- ownership ----------
# What setup.sh installs: the tool (it names the project, or matches bin/) and its
# .cmd shim (it runs "%HERE%<tool>", or "%~dp0<tool>" as shims before the :here
# subroutine did). Uninstall removes only these, and install replaces anything
# else only with --force. setup.ps1's Test-InstalledByFerryhand is the same test.
is_ours() { # FILE TOOL
  local file="$1" tool="$2"
  [ -f "$file" ] || return 1
  case "$file" in
    *.cmd) grep -qF -e "%HERE%$tool\"" -e "%~dp0$tool\"" -- "$file" ;;
    *) grep -qF -- "ferryhand" "$file" || tr -d '\r' <"$BIN_DIR/$tool" | cmp -s - "$file" ;;
  esac
}

# ---------- uninstall ----------
rc_files() { # every startup file setup.sh may have added a PATH line to
  [ -n "${HOME:-}" ] || return 0
  printf '%s\n' "${ZDOTDIR:-$HOME}/.zshrc" "$HOME/.bashrc" "$HOME/.bash_profile" \
    "$HOME/.bash_login" "$HOME/.profile" "$HOME/.cshrc" "$HOME/.tcshrc" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish"
}

do_uninstall() {
  local t file removed=0
  step "Uninstalling from $PREFIX: ${TOOLS[*]}"
  for t in "${TOOLS[@]}"; do
    for file in "$PREFIX/$t" "$PREFIX/$t.cmd"; do
      [ -e "$file" ] || [ -L "$file" ] || continue
      if is_ours "$file" "$t"; then
        rm -f -- "$file" || die "cannot remove $file"
        ok "removed $file"
        removed=1
      else
        warn "kept $file: it was not installed by ferryhand"
      fi
    done
  done
  [ "$removed" -eq 1 ] || info "nothing to remove in $PREFIX"
  info "Your backups and agent folders were not touched."
  while IFS= read -r file; do
    if [ -f "$file" ] && grep -qF -- "$RC_MARKER" "$file"; then
      info "$file still has the PATH line setup.sh added (below \"$RC_MARKER\"); delete it if you no longer need it."
    fi
  done < <(rc_files)
}

# Under sudo, HOME and the files created would belong to the wrong user: root-owned
# tools and rc edits in your home folder. Plain root (a container, say) is fine.
if [ "${EUID:-1}" -eq 0 ] && [ -n "${SUDO_USER:-}" ]; then
  die "run setup.sh as yourself, without sudo"
fi

if [ "$ACTION" = "uninstall" ]; then
  do_uninstall
  exit 0
fi

# ---------- preflight ----------
step "Checking your system"
case "$PLATFORM" in
  linux) info "Platform: Linux" ;;
  wsl) info "Platform: WSL (the tools see the data inside this WSL distribution, not the Windows side)" ;;
  macos) info "Platform: macOS" ;;
  gitbash) info "Platform: Windows (Git Bash / MSYS2)" ;;
  cygwin) info "Platform: Windows (Cygwin)" ;;
  *) warn "untested platform '$UNAME_S'; continuing anyway" ;;
esac
info "bash $BASH_VERSION"

missing=()
for tool in "${REQUIRED_TOOLS[@]}"; do
  command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if [ "${#missing[@]}" -gt 0 ]; then
  {
    printf '%s: %serror:%s missing required commands: %s\n' "$PROG" "$C_RED" "$C_ERESET" "${missing[*]}"
    echo "Install them with your package manager, for example:"
    echo "  Debian/Ubuntu: sudo apt install coreutils findutils grep sed gawk diffutils"
    echo "  Fedora/RHEL:   sudo dnf install coreutils findutils grep sed gawk diffutils"
    echo "  Arch:          sudo pacman -S coreutils findutils grep sed gawk diffutils"
    echo "  openSUSE:      sudo zypper install coreutils findutils grep sed gawk diffutils"
    echo "  Alpine:        apk add coreutils findutils grep sed gawk diffutils"
    echo "  macOS:         xcode-select --install"
  } >&2
  exit 1
fi
ok "required commands present"
command -v git >/dev/null 2>&1 || info "git not found (optional: the tools work without it)"

# ---------- install ----------
if [ -e "$PREFIX" ] && [ ! -d "$PREFIX" ]; then
  die "$PREFIX exists and is not a directory; choose another --prefix"
fi
mkdir -p -- "$PREFIX" || die "cannot create $PREFIX; choose a directory you own with --prefix (setup.sh never uses sudo)"
# Absolute, so the verification, the PATH check and any PATH line are right.
PREFIX="$(cd -- "$PREFIX" && pwd)" || die "cannot open $PREFIX"
step "Installing to $PREFIX: ${TOOLS[*]}"

# install_file SRC DEST EOL: copy SRC to DEST with mode 0755, atomically (a temp
# file in the same directory, then a rename), with EOL line endings: "lf" for
# scripts (bash cannot run CRLF ones), "crlf" for .cmd shims (cmd.exe expects it).
# A DEST that ferryhand did not install (see is_ours) is left alone, with a
# warning, unless --force was given; TOOL names the tool DEST belongs to.
# Sets INSTALL_STATE to installed, updated, unchanged or skipped.
INSTALL_STATE=""
SKIPPED=()
install_file() {
  local src="$1" dest="$2" eol="$3" tool="$4"
  if [ -d "$dest" ] && [ ! -L "$dest" ]; then
    die "$dest is a directory; move it away or choose another --prefix"
  fi
  if [ "$FORCE" -eq 0 ] && { [ -e "$dest" ] || [ -L "$dest" ]; } && ! is_ours "$dest" "$tool"; then
    warn "skipped $dest: not installed by ferryhand (use --force to replace it)"
    SKIPPED+=("$dest")
    INSTALL_STATE="skipped"
    return 0
  fi
  TMP_FILE="$(mktemp "$PREFIX/.${dest##*/}.XXXXXX" 2>/dev/null)" ||
    die "cannot write to $PREFIX; choose a directory you own with --prefix (setup.sh never uses sudo)"
  if [ "$eol" = "lf" ]; then
    tr -d '\r' <"$src" >"$TMP_FILE" || die "cannot copy $src to $PREFIX"
  else
    awk '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$src" >"$TMP_FILE" || die "cannot copy $src to $PREFIX"
  fi
  chmod 0755 "$TMP_FILE" || die "cannot set the mode of $TMP_FILE"
  if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
    INSTALL_STATE="installed"
  elif cmp -s "$TMP_FILE" "$dest"; then
    INSTALL_STATE="unchanged"
  else
    INSTALL_STATE="updated"
  fi
  mv -f -- "$TMP_FILE" "$dest" || die "cannot replace $dest (is it in use?)"
  TMP_FILE=""
}

INSTALLED=() # the tools now in PREFIX from this copy of ferryhand
for t in "${TOOLS[@]}"; do
  # tr and cmp see the bytes as they are. grep does not on Git Bash: since Git for
  # Windows 2.56.1(2), its grep drops every CR from a file with CRLF line endings.
  # shellcheck disable=SC2094 # both only read the file
  if ! tr -d '\r' <"$BIN_DIR/$t" | cmp -s - "$BIN_DIR/$t"; then
    info "bin/$t has CRLF line endings; installing it with LF"
  fi
  install_file "$BIN_DIR/$t" "$PREFIX/$t" lf "$t"
  # A skipped tool is someone else's file: no shim for it, and no test run of it.
  [ "$INSTALL_STATE" != "skipped" ] || continue
  ok "$PREFIX/$t ($INSTALL_STATE)"
  INSTALLED+=("$t")
  if [ "$IS_WINDOWS" -eq 1 ]; then
    if [ -f "$BIN_DIR/$t.cmd" ]; then
      install_file "$BIN_DIR/$t.cmd" "$PREFIX/$t.cmd" crlf "$t"
      [ "$INSTALL_STATE" = "skipped" ] || ok "$PREFIX/$t.cmd ($INSTALL_STATE; runs $t from PowerShell and cmd)"
    else
      warn "bin/$t.cmd not found; $t will only run from Git Bash"
    fi
  fi
done

# ---------- verify ----------
[ "${#INSTALLED[@]}" -eq 0 ] || step "Verifying"
for t in ${INSTALLED[@]+"${INSTALLED[@]}"}; do
  if version="$("$PREFIX/$t" --version </dev/null 2>&1)"; then
    ok "$version"
  else
    die "the installed $t does not run ('$PREFIX/$t --version' failed; if $PREFIX is on a noexec filesystem, choose another --prefix):
$version"
  fi
done

# ---------- PATH ----------
on_path() {
  case ":${PATH:-}:" in *":$PREFIX:"* | *":$PREFIX/:"*) return 0 ;; esac
  return 1
}

# choose_rc: set RC_FILE to the startup file of the user's shell and RC_LINE to the
# line that puts PREFIX on PATH there. RC_FILE stays empty when there is no safe choice.
RC_FILE=""
RC_LINE=""
choose_rc() {
  local dir="$PREFIX" shell_name="${SHELL:-}" f
  shell_name="${shell_name##*/}"
  [ -n "${HOME:-}" ] || return 0
  # Characters that would need escaping inside the double-quoted line: let the user do it.
  case "$PREFIX" in *[\"\`\$\\]* | *$'\n'*) return 0 ;; esac
  # Spell it with $HOME when possible: the portable, familiar form.
  if [ "$HOME" != "/" ]; then
    case "$PREFIX" in "$HOME"/*) dir="\$HOME/${PREFIX#"$HOME"/}" ;; esac
  fi
  RC_LINE="export PATH=\"$dir:\$PATH\""
  case "$shell_name" in
    zsh) RC_FILE="${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash)
      if [ "$PLATFORM" = "macos" ]; then
        # Terminal.app starts login shells, which read the first of these that exists.
        # Creating ~/.bash_profile would hide an existing ~/.bash_login or ~/.profile.
        RC_FILE="$HOME/.bash_profile"
        for f in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
          if [ -f "$f" ]; then
            RC_FILE="$f"
            break
          fi
        done
      else
        RC_FILE="$HOME/.bashrc"
      fi
      ;;
    fish)
      RC_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish"
      RC_LINE="fish_add_path \"$dir\""
      ;;
    tcsh | csh)
      RC_FILE="$HOME/.cshrc"
      if [ "$shell_name" = "tcsh" ] && [ -f "$HOME/.tcshrc" ]; then RC_FILE="$HOME/.tcshrc"; fi
      RC_LINE="setenv PATH \"$dir:\$PATH\""
      ;;
    "" | sh | dash | ash | ksh | ksh93 | mksh | yash) RC_FILE="$HOME/.profile" ;;
    *) RC_LINE="" ;; # nushell, xonsh, elvish...: other syntax, so leave it to the user
  esac
}

if on_path; then
  ok "$PREFIX is on your PATH"
else
  step "$PREFIX is not on your PATH yet"
  choose_rc
  if [ -z "$RC_FILE" ]; then
    info "Add $PREFIX to PATH in your shell's startup file, then open a new terminal."
  elif [ -f "$RC_FILE" ] && grep -qF -- "$RC_LINE" "$RC_FILE"; then
    info "$RC_FILE already adds it; open a new terminal (or run: . \"$RC_FILE\")."
  else
    info "Add this line to $RC_FILE:"
    info "  $RC_LINE"
    add_line=0
    if [ "$MODIFY_PATH" -eq 0 ]; then
      : # --no-modify-path: never ask, never write
    elif [ "$ASSUME_YES" -eq 1 ]; then
      add_line=1
    elif [ -t 0 ] && [ -t 2 ]; then
      answer=""
      printf 'Add it to %s now? [y/N] ' "$RC_FILE" >&2
      IFS= read -r answer || answer=""
      case "$answer" in [yY] | [yY][eE][sS]) add_line=1 ;; esac
    fi
    if [ "$add_line" -eq 1 ]; then
      { mkdir -p -- "${RC_FILE%/*}" && printf '\n%s\n%s\n' "$RC_MARKER" "$RC_LINE" >>"$RC_FILE"; } ||
        die "cannot write to $RC_FILE; add the line yourself"
      ok "added it to $RC_FILE; open a new terminal (or run: . \"$RC_FILE\")"
    elif [ "$MODIFY_PATH" -eq 0 ]; then
      info "$RC_FILE was not changed (--no-modify-path). Add the line yourself."
    else
      info "$RC_FILE was not changed. Add the line yourself, or run setup.sh again with --yes."
    fi
  fi
fi

# The Windows user Path is a REG_EXPAND_SZ value: rewriting it from a one-liner would
# expand its %VARIABLES% for good, so point at the tools that edit it safely instead.
if [ "$IS_WINDOWS" -eq 1 ]; then
  win_prefix="$(cygpath -w "$PREFIX" 2>/dev/null)" || win_prefix="$PREFIX"
  win_ps1="$(cygpath -w "$SCRIPT_DIR/setup.ps1" 2>/dev/null)" || win_ps1="$SCRIPT_DIR/setup.ps1"
  # Double quotes work for both PowerShell and cmd, unless the paths hold characters
  # either of them would expand.
  case "$win_prefix$win_ps1" in
    *[\"\`\$%]*) ps1_cmd="powershell -ExecutionPolicy Bypass -File .\\setup.ps1 -Prefix <the folder above>" ;;
    *) ps1_cmd="powershell -ExecutionPolicy Bypass -File \"$win_ps1\" -Prefix \"$win_prefix\"" ;;
  esac
  step "PowerShell and cmd"
  info "The .cmd shims run the tools from PowerShell and cmd once $win_prefix"
  info "is on your Windows user PATH. If PowerShell or cmd cannot find them, either"
  info "- run setup.ps1 (.\\setup.ps1 in PowerShell), which adds it to PATH safely:"
  info "    $ps1_cmd"
  info "- or add the folder to Path in the dialog this command opens:"
  info "    rundll32 sysdm.cpl,EditEnvironmentVariables"
  info "Then open a new terminal."
fi

# ---------- older tools ----------
if contains move-claude "${TOOLS[@]}"; then
  for old in move-conv move-cc; do
    if old_path="$(command -v "$old" 2>/dev/null)"; then
      step "Note"
      info "Found the older '$old' command ($old_path). move-claude replaces it;"
      info "remove $old when you are ready (setup.sh did not touch it)."
    fi
  done
fi

if [ "${#SKIPPED[@]}" -gt 0 ]; then
  die "skipped ${#SKIPPED[@]} file(s) that ferryhand did not install: ${SKIPPED[*]}
Move them away, or run setup.sh again with --force to replace them."
fi

# Suggest the entry point when it was installed: its help lists every tool.
first_tool="${TOOLS[0]}"
if contains ferryhand "${TOOLS[@]}"; then first_tool="ferryhand"; fi
if on_path; then
  step "Done. Try: $first_tool --help"
else
  step "Done. Once $PREFIX is on your PATH (in a new terminal), try: $first_tool --help"
fi
