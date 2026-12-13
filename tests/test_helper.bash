# Shared fixtures for the move-claude bats tests.
# Kept Bash 3.2 compatible (macOS stock bash): no associative arrays, no mapfile.
# shellcheck shell=bash

# Fixed session IDs. ID1 and ID2 share the prefix 11111111 (ambiguous prefix tests).
# shellcheck disable=SC2034 # used by the .bats files
ID1=11111111-aaaa-4bbb-8ccc-000000000001
ID2=11111111-aaaa-4bbb-8ccc-000000000002
ID3=33333333-aaaa-4bbb-8ccc-000000000003
FAKE_PID=""

setup() {
  set_home "home"
  unset CLAUDE_CONFIG_DIR XDG_STATE_HOME MOVE_CLAUDE_BACKUP_DIR
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  BACKUPS="$HOME/.local/state/ferryhand/move-claude/backups"
}

teardown() {
  if [[ -n $FAKE_PID ]]; then
    kill "$FAKE_PID" 2>/dev/null || true
    wait "$FAKE_PID" 2>/dev/null || true
  fi
}

# set_home NAME: a fresh, empty fake $HOME under the test's temp folder (NAME may hold spaces).
set_home() {
  export HOME="$BATS_TEST_TMPDIR/$1"
  mkdir -p "$HOME"
  BACKUPS="$HOME/.local/state/ferryhand/move-claude/backups"
}

# set_home_via_link LINK TARGET [NAME]: a fake $HOME whose path goes through a symlink, so its
# logical and physical forms differ, as on real machines:
#   set_home_via_link var private/var        macOS: /var -> /private/var (temp folders live there)
#   set_home_via_link RUNNER~1 runneradmin   Windows: an 8.3 short name vs the long name
# Sets HOME_REAL to the physical form (every symlink resolved, the test folder's own too:
# it is under /var on macOS). Skips the test where symlinks cannot be made (Git Bash copies
# instead of linking by default).
set_home_via_link() {
  local base="$BATS_TEST_TMPDIR/links"
  mkdir -p "$base/$2"
  if ! ln -s "$2" "$base/$1" 2>/dev/null || [ ! -L "$base/$1" ]; then
    skip "symlinks are not available"
  fi
  export HOME="$base/$1/${3:-home}"
  mkdir -p "$HOME"
  # shellcheck disable=SC2034 # used by the .bats files
  HOME_REAL=$(cd -P -- "$HOME" && pwd -P)
  BACKUPS="$HOME/.local/state/ferryhand/move-claude/backups"
}

# fake_bsd_chmod: put first on PATH a chmod that reads its arguments like BSD / macOS chmod:
# option parsing stops at the mode, so in "chmod 700 -- DIR" the "--" is a file name.
fake_bsd_chmod() {
  local bin="$BATS_TEST_TMPDIR/bsd-bin" real
  real=$(command -v chmod)
  mkdir -p "$bin"
  cat >"$bin/chmod" <<EOF
#!/bin/sh
seen_mode=0
for a in "\$@"; do
  if [ "\$seen_mode" = 1 ] && [ "\$a" = "--" ]; then
    echo "chmod: --: No such file or directory" >&2
    exit 1
  fi
  case \$a in -*) ;; *) seen_mode=1 ;; esac
done
exec "$real" "\$@"
EOF
  "$real" +x "$bin/chmod"
  export PATH="$bin:$PATH"
}

is_windows() {
  case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) return 0 ;; esac
  return 1
}

# Path as Claude Code records it (C:/... on Windows).
native() {
  if is_windows && command -v cygpath >/dev/null 2>&1; then cygpath -m -- "$1"; else printf '%s\n' "$1"; fi
}

# Project folder name Claude Code derives from a working directory.
proj_of() { native "$1" | sed 's/[^a-zA-Z0-9]/-/g'; }

run_tool() {
  run "${MOVE_CLAUDE_BASH:-bash}" "$BATS_TEST_DIRNAME/../bin/move-claude" "$@" </dev/null
}

# make_account DIR: an (empty) account folder Claude Code has set up.
make_account() {
  mkdir -p "$1/projects" "$1/shell-snapshots"
}

# make_session ACCOUNT ID [CWD] [PROMPT]: a transcript; sets SESSION_FILE and SESSION_PROJ.
make_session() {
  local acc=$1 id=$2 cwd=${3:-$HOME/work/proj} prompt=${4:-hello from $2}
  make_account "$acc"
  mkdir -p "$cwd"
  SESSION_PROJ=$(proj_of "$cwd")
  mkdir -p "$acc/projects/$SESSION_PROJ"
  SESSION_FILE="$acc/projects/$SESSION_PROJ/$id.jsonl"
  printf '{"type":"user","cwd":"%s","sessionId":"%s","message":{"content":"hi"}}\n' "$(native "$cwd")" "$id" >"$SESSION_FILE"
  printf '{"type":"last-prompt","lastPrompt":"%s","sessionId":"%s"}\n' "$prompt" "$id" >>"$SESSION_FILE"
}

# transcript ACCOUNT ID: path of that session's transcript in the default project.
transcript() { printf '%s\n' "$1/projects/$(proj_of "$HOME/work/proj")/$2.jsonl"; }

# make_old FILE...: set an old mtime (no sleeps needed for "newer" comparisons).
make_old() { touch -t 202601010000 "$@"; }

add_subagents() { # ACCOUNT ID [CONTENT]
  local d
  d="$(dirname "$(transcript "$1" "$2")")/$2/subagents"
  mkdir -p "$d"
  printf '%s\n' "${3:-agent a1}" >"$d/agent-a1.jsonl"
}

memdir() { printf '%s\n' "$1/projects/$(proj_of "${2:-$HOME/work/proj}")/memory"; }

add_memory() { # ACCOUNT FILE CONTENT [CWD]
  local d
  d=$(memdir "$1" "${4:-}")
  mkdir -p "$d"
  printf '%s\n' "$3" >"$d/$2"
}

add_file_history() { # ACCOUNT ID
  mkdir -p "$1/file-history/$2"
  printf 'v1\n' >"$1/file-history/$2/abc123@v1"
}

add_tasks() { # ACCOUNT ID
  mkdir -p "$1/tasks/$2"
  printf '{"id":"1","subject":"do it"}\n' >"$1/tasks/$2/1.json"
  : >"$1/tasks/$2/.lock"
}

add_plan_slug() { # ACCOUNT ID SLUG: plan referenced by "slug":"..." in the transcript
  local f
  f=$(transcript "$1" "$2")
  printf '{"type":"user","slug":"%s","sessionId":"%s"}\n' "$3" "$2" >>"$f"
  mkdir -p "$1/plans"
  printf '# plan %s\n' "$3" >"$1/plans/$3.md"
}

add_plan_path() { # ACCOUNT ID NAME: plan referenced as plans/NAME.md in the transcript
  local f
  f=$(transcript "$1" "$2")
  printf '{"type":"assistant","text":"wrote plans/%s.md","sessionId":"%s"}\n' "$3" "$2" >>"$f"
  mkdir -p "$1/plans"
  printf '# plan %s\n' "$3" >"$1/plans/$3.md"
}

add_history() { # ACCOUNT ID PROMPT
  printf '{"display":"%s","timestamp":1,"sessionId":"%s"}\n' "$3" "$2" >>"$1/history.jsonl"
}

add_paste() { # ACCOUNT NAME CONTENT
  mkdir -p "$1/paste-cache"
  printf '%s\n' "$3" >"$1/paste-cache/$2"
}

# open_session ACCOUNT ID: a live process whose command line contains "claude" holds it open.
open_session() {
  local bin="$BATS_TEST_TMPDIR/claude-bin"
  mkdir -p "$bin" "$1/sessions"
  ln -sf "$(command -v sleep)" "$bin/sleep"
  "$bin/sleep" 60 >/dev/null 2>&1 3>&- &
  FAKE_PID=$!
  printf '{"pid":%s,"sessionId":"%s","cwd":"/x"}\n' "$FAKE_PID" "$2" >"$1/sessions/$FAKE_PID.json"
}

# stale_session ACCOUNT ID: a sessions file whose pid is dead.
stale_session() {
  local pid
  mkdir -p "$1/sessions"
  sh -c 'exit 0' &
  pid=$!
  wait "$pid" || true
  printf '{"pid":%s,"sessionId":"%s"}\n' "$pid" "$2" >"$1/sessions/$pid.json"
}

# shellcheck disable=SC2012 # the permission string is all we read
perms_of() { ls -ld "$1" | cut -c1-10; }

# backup_count [DIR]: number of files under the backup root.
backup_count() { find "${1:-$BACKUPS}" -type f 2>/dev/null | wc -l | tr -d ' '; }
