#!/usr/bin/env bats
# Tests for bin/ferryhand, the dispatcher. Run: bats tests/   (MOVE_CLAUDE_BASH=/bin/bash for another bash)
# Each test runs a copy of bin/ferryhand and bin/move-claude in a temp folder whose path has a space.

# shellcheck disable=SC2016,SC2030,SC2031 # each @test runs in its own subshell; single-quoted code runs in a child bash
load test_helper

setup() {
  set_home "home"
  unset CDPATH CLAUDE_CONFIG_DIR XDG_STATE_HOME MOVE_CLAUDE_BACKUP_DIR
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  BASH_BIN=$(command -v "${MOVE_CLAUDE_BASH:-bash}")
  REPO_BIN="$BATS_TEST_DIRNAME/../bin"
  INST="$BATS_TEST_TMPDIR/inst dir/bin"
  mkdir -p "$INST"
  cp "$REPO_BIN/ferryhand" "$REPO_BIN/move-claude" "$INST/"
  FH="$INST/ferryhand"
  PLUG="$BATS_TEST_TMPDIR/plug ins"
  mkdir -p "$PLUG"
}

# fh ARG...: run the copied dispatcher, never on a terminal.
fh() {
  run "$BASH_BIN" "$FH" "$@" </dev/null
}

# make_plugin DIR NAME BODY [MARKER]: an executable ferryhand-NAME Bash script in DIR.
make_plugin() {
  local f="$1/ferryhand-$2"
  {
    echo '#!/usr/bin/env bash'
    if [[ -n ${4:-} ]]; then echo "# ferryhand-tool: $4"; fi
    printf '%s\n' "$3"
  } >"$f"
  chmod +x "$f"
}

# make_bundled NAME CONTENT: a file next to the copied dispatcher.
make_bundled() {
  printf '%s' "$2" >"$INST/$1"
  chmod +x "$INST/$1"
}

# ----------------------------------------------------------------------------- help, list, version

@test "no arguments: help with the tool list, exit 0" {
  fh
  [ "$status" -eq 0 ]
  [[ $output == *"Usage:"* ]] || false
  [[ $output == *"ferryhand <tool> [args...]"* ]] || false
  [[ $output == *"  move-claude "*"Copy a Claude Code conversation to another account"* ]] || false
}

@test "-h, --help and help print the same help" {
  fh
  local expected=$output
  for opt in -h --help help; do
    fh "$opt"
    [ "$status" -eq 0 ]
    [ "$output" = "$expected" ]
  done
}

@test "list and ls show move-claude with its description" {
  fh list
  [ "$status" -eq 0 ]
  [[ $output == *"  move-claude      Copy a Claude Code conversation to another account, so you can --resume it there"* ]] || false
  local expected=$output
  fh ls
  [ "$status" -eq 0 ]
  [ "$output" = "$expected" ]
}

@test "list leaves out programs without the marker, shims, binaries and ferryhand itself" {
  make_bundled unrelated $'#!/usr/bin/env bash\necho unrelated\n'
  make_bundled tool.sh $'#!/usr/bin/env bash\n# ferryhand-tool: has an extension\n'
  make_bundled late "#!/usr/bin/env bash$(printf '\n#%.0s' {1..20})"$'\n# ferryhand-tool: marker too late\n'
  make_bundled blob $'\177ELF\001\001\n# ferryhand-tool: not a script\n'
  make_bundled ferryhand-extra $'#!/usr/bin/env bash\n# ferryhand-tool: a plugin name, not bundled\n'
  cp "$REPO_BIN/move-claude.cmd" "$INST/"
  mkdir "$INST/somedir"
  fh list
  [ "$status" -eq 0 ]
  [[ $output == *"move-claude"* ]] || false
  for word in unrelated tool.sh late "marker too late" blob "not a script" extra "move-claude.cmd" somedir; do
    [[ $output != *"$word"* ]] || false
  done
  run grep -c '^  ferryhand ' <<<"$output"
  [ "$output" = 0 ]
}

@test "a program without the marker is not a tool: exit 2" {
  make_bundled unrelated $'#!/usr/bin/env bash\necho ran unrelated\n'
  fh unrelated
  [ "$status" -eq 2 ]
  [[ $output == *"unknown tool: unrelated"* ]] || false
  [[ $output != *"ran unrelated"* ]] || false
}

@test "the marker is read from CRLF files without the carriage return" {
  make_bundled crlf $'#!/usr/bin/env bash\r\n# ferryhand-tool:   Tool with Windows line endings\r\necho hi\r\n'
  fh list
  [ "$status" -eq 0 ]
  [[ $output == *"  crlf             Tool with Windows line endings"* ]] || false
  [[ $output != *$'\r'* ]] || false
}

@test "list with no tools says so" {
  local lone="$BATS_TEST_TMPDIR/lone"
  mkdir -p "$lone"
  cp "$REPO_BIN/ferryhand" "$lone/"
  run "$BASH_BIN" "$lone/ferryhand" list
  [ "$status" -eq 0 ]
  [[ $output != *"move-claude"* ]] || false
}

@test "the repository's own bin/ferryhand lists move-claude" {
  run "$BASH_BIN" "$REPO_BIN/ferryhand" list
  [ "$status" -eq 0 ]
  [[ $output == *"  move-claude "* ]] || false
  [[ $output != *".cmd"* ]] || false
}

@test "--version, -V and version print the version" {
  for opt in --version -V version; do
    fh "$opt"
    [ "$status" -eq 0 ]
    [[ $output =~ ^ferryhand\ [0-9]+\.[0-9]+\.[0-9]+$ ]] || false
  done
}

@test "extra arguments to list, version and help exit 2" {
  fh list extra
  [ "$status" -eq 2 ]
  fh --version extra
  [ "$status" -eq 2 ]
  fh help move-claude extra
  [ "$status" -eq 2 ]
}

# ----------------------------------------------------------------------------- help <tool>

@test "help move-claude shows move-claude's own help, exit 0" {
  run "$BASH_BIN" "$INST/move-claude" --help
  [ "$status" -eq 0 ]
  local expected=$output
  for opt in help --help -h; do
    fh "$opt" move-claude
    [ "$status" -eq 0 ]
    [ "$output" = "$expected" ]
  done
  [[ $output == *"move-claude"*"Usage:"* ]] || false
}

@test "help of an unknown tool exits 2" {
  fh help nosuchtool
  [ "$status" -eq 2 ]
  [[ $output == *"unknown tool: nosuchtool"* ]] || false
}

@test "help of a built-in command shows the general help" {
  fh help list
  [ "$status" -eq 0 ]
  [[ $output == *"Usage:"* ]] || false
}

# ----------------------------------------------------------------------------- running tools

@test "arguments, stdout, stderr and the exit status pass through" {
  make_plugin "$PLUG" hello 'printf "args:"; printf " [%s]" "$@"; printf "\n"; echo "to stderr" >&2; exit 3'
  PATH="$PLUG:$PATH"
  local out="$BATS_TEST_TMPDIR/out" err="$BATS_TEST_TMPDIR/err" st=0
  "$BASH_BIN" "$FH" hello a "b c" "" '*' --flag >"$out" 2>"$err" </dev/null || st=$?
  [ "$st" -eq 3 ]
  [ "$(cat "$out")" = 'args: [a] [b c] [] [*] [--flag]' ]
  [ "$(cat "$err")" = 'to stderr' ]
}

@test "stdin passes through" {
  make_plugin "$PLUG" echoin 'tr a-z A-Z'
  PATH="$PLUG:$PATH"
  run "$BASH_BIN" -c 'printf "piped text\n" | "$0" "$1" echoin' "$BASH_BIN" "$FH"
  [ "$status" -eq 0 ]
  [ "$output" = "PIPED TEXT" ]
}

@test "move-claude --version runs through the dispatcher" {
  fh move-claude --version
  [ "$status" -eq 0 ]
  [[ $output =~ ^move-claude\ [0-9]+\.[0-9]+\.[0-9]+$ ]] || false
}

@test "move-claude --bogus exits 2 with its message on stderr only" {
  fh move-claude --bogus
  [ "$status" -eq 2 ]
  [[ $output == *"unknown option: --bogus"* ]] || false
  local out="$BATS_TEST_TMPDIR/out" err="$BATS_TEST_TMPDIR/err" st=0
  "$BASH_BIN" "$FH" move-claude --bogus >"$out" 2>"$err" </dev/null || st=$?
  [ "$st" -eq 2 ]
  [ ! -s "$out" ]
  grep -q "unknown option: --bogus" "$err"
}

@test "move-claude runs end to end through the dispatcher" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  fh move-claude "${ID1:0:8}" claude-e --yes
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

# ----------------------------------------------------------------------------- unknown tools and options

@test "unknown tool exits 2 and suggests a close name" {
  fh mvoe-claude
  [ "$status" -eq 2 ]
  [[ $output == *"unknown tool: mvoe-claude (did you mean: move-claude?)"* ]] || false
  [[ $output == *"Run 'ferryhand help'"* ]] || false
  fh move
  [ "$status" -eq 2 ]
  [[ $output == *"did you mean: move-claude?"* ]] || false
  fh lsit
  [ "$status" -eq 2 ]
  [[ $output == *"did you mean: list?"* ]] || false
}

@test "unknown tool with nothing close exits 2 without a suggestion" {
  fh zzzzzz
  [ "$status" -eq 2 ]
  [[ $output == *"unknown tool: zzzzzz"* ]] || false
  [[ $output != *"did you mean"* ]] || false
}

@test "unknown option exits 2" {
  fh --bogus
  [ "$status" -eq 2 ]
  [[ $output == *"unknown option: --bogus"* ]] || false
}

@test "names that are paths or empty are rejected with exit 2" {
  for name in "" ../bin/move-claude "$INST/move-claude" ./move-claude .hidden; do
    fh "$name"
    [ "$status" -eq 2 ]
    [[ $output != *"Usage:"*"move-claude"*"--force"* ]] || false
  done
}

# ----------------------------------------------------------------------------- plugins

@test "a ferryhand-<name> plugin on PATH (folder with a space) runs with its arguments" {
  make_plugin "$PLUG" hello 'echo "hello from plugin: $*"'
  PATH="$PLUG:$PATH"
  fh hello big world
  [ "$status" -eq 0 ]
  [ "$output" = "hello from plugin: big world" ]
  fh list
  [[ $output == *"  hello            (plugin: $PLUG/ferryhand-hello)"* ]] || false
}

@test "a plugin's marker line is its description, and help passes --help" {
  make_plugin "$PLUG" greet 'echo "greet got: $*"' "Say hello"
  PATH="$PLUG:$PATH"
  fh list
  [[ $output == *"  greet            Say hello"* ]] || false
  fh help greet
  [ "$status" -eq 0 ]
  [ "$output" = "greet got: --help" ]
}

@test "a bundled tool wins over a plugin of the same name" {
  make_plugin "$PLUG" move-claude 'echo SHADOW'
  PATH="$PLUG:$PATH"
  fh move-claude --version
  [ "$status" -eq 0 ]
  [[ $output == move-claude\ * ]] || false
}

@test "the first plugin on PATH wins" {
  local second="$BATS_TEST_TMPDIR/second"
  mkdir -p "$second"
  make_plugin "$PLUG" dup 'echo first'
  make_plugin "$second" dup 'echo second'
  PATH="$PLUG:$second:$PATH"
  fh dup
  [ "$output" = first ]
  fh list
  run grep -c '^  dup ' <<<"$output"
  [ "$output" = 1 ]
}

@test "plugins and bundled files named like a built-in command are ignored" {
  make_plugin "$PLUG" list 'echo PLUGIN-LIST'
  make_plugin "$PLUG" version 'echo PLUGIN-VERSION'
  make_bundled help $'#!/usr/bin/env bash\n# ferryhand-tool: bundled help\necho BUNDLED-HELP\n'
  PATH="$PLUG:$PATH"
  fh list
  [ "$status" -eq 0 ]
  [[ $output != *PLUGIN* && $output != *"bundled help"* ]] || false
  [[ $output != *"  list "* && $output != *"  version "* && $output != *"  help "* ]] || false
  fh version
  [[ $output == ferryhand\ * ]] || false
}

@test "sh ferryhand re-runs itself with bash" {
  run sh "$FH" --version
  [ "$status" -eq 0 ]
  [[ $output =~ ^ferryhand\ [0-9]+\.[0-9]+\.[0-9]+$ ]] || false
}

@test "non-executable ferryhand-<name> files are not plugins" {
  printf 'echo should not run\n' >"$PLUG/ferryhand-noexec"
  chmod -x "$PLUG/ferryhand-noexec"
  PATH="$PLUG:$PATH"
  fh noexec
  [ "$status" -eq 2 ]
  fh list
  [[ $output != *noexec* ]] || false
}

@test "empty PATH entries do not make the current folder a plugin folder" {
  local here="$BATS_TEST_TMPDIR/here"
  mkdir -p "$here"
  make_plugin "$here" evil 'echo EVIL'
  make_plugin "$PLUG" good 'echo GOOD'
  cd "$here"
  PATH=":$PLUG::$PATH:"
  fh evil
  [ "$status" -eq 2 ]
  [[ $output != *EVIL* ]] || false
  fh good
  [ "$output" = GOOD ]
  fh list
  [[ $output != *evil* ]] || false
}

@test "a Windows-style ferryhand-<name>.cmd plugin is listed and run as <name>" {
  if is_windows; then skip "a #! script named .cmd is not a batch file"; fi
  printf '#!/bin/sh\necho "winplug: $*"\n' >"$PLUG/ferryhand-winplug.cmd"
  chmod +x "$PLUG/ferryhand-winplug.cmd"
  PATH="$PLUG:$PATH"
  fh list
  [[ $output == *"  winplug "* ]] || false
  [[ $output != *"winplug.cmd "* ]] || false
  fh winplug x
  [ "$status" -eq 0 ]
  [ "$output" = "winplug: x" ]
}

# ----------------------------------------------------------------------------- install layouts

@test "a symlinked ferryhand still finds the bundled tools (absolute and relative links)" {
  local links="$BATS_TEST_TMPDIR/links dir"
  mkdir -p "$links"
  ln -s "$FH" "$links/fh"
  if [[ ! -L "$links/fh" ]]; then skip "symbolic links are not available here"; fi
  (cd "$links" && ln -s fh fh-chain && ln -s "../inst dir/bin/ferryhand" fh-rel)
  # A tool next to the link is not bundled: only the real folder counts.
  printf '#!/usr/bin/env bash\n# ferryhand-tool: decoy next to the link\n' >"$links/decoy"
  for link in fh fh-chain fh-rel; do
    run "$BASH_BIN" "$links/$link" list
    [ "$status" -eq 0 ]
    [[ $output == *"  move-claude "* ]] || false
    [[ $output != *decoy* ]] || false
    run "$BASH_BIN" "$links/$link" move-claude --version
    [ "$status" -eq 0 ]
    [[ $output == move-claude\ * ]] || false
  done
}

@test "a symlinked install folder works" {
  ln -s "$INST" "$BATS_TEST_TMPDIR/linked bin"
  if [[ ! -L "$BATS_TEST_TMPDIR/linked bin" ]]; then skip "symbolic links are not available here"; fi
  run "$BASH_BIN" "$BATS_TEST_TMPDIR/linked bin/ferryhand" move-claude --version
  [ "$status" -eq 0 ]
  [[ $output == move-claude\ * ]] || false
}

@test "works when the files lost their exec bit" {
  chmod -x "$FH" "$INST/move-claude"
  fh list
  [[ $output == *"  move-claude "* ]] || false
  fh move-claude --version
  [ "$status" -eq 0 ]
  [[ $output == move-claude\ * ]] || false
  fh help move-claude
  [ "$status" -eq 0 ]
  [[ $output == *"Usage:"* ]] || false
}

@test "a bundled non-Bash tool without the exec bit runs through its #! line" {
  printf '#!/bin/sh\n# ferryhand-tool: A POSIX sh tool\necho "sh tool: $*"\n' >"$INST/shtool"
  chmod -x "$INST/shtool"
  fh list
  [[ $output == *"  shtool           A POSIX sh tool"* ]] || false
  fh shtool a b
  [ "$status" -eq 0 ]
  [ "$output" = "sh tool: a b" ]
}

@test "bundled Bash tools run under the same bash as ferryhand, not the first bash on PATH" {
  make_bundled whichbash $'#!/usr/bin/env bash\n# ferryhand-tool: Print the running bash\necho "$BASH"\n'
  printf '#!/bin/sh\necho "wrong bash"\n' >"$PLUG/bash"
  chmod +x "$PLUG/bash"
  PATH="$PLUG:$PATH"
  fh whichbash
  [ "$status" -eq 0 ]
  [ "$output" = "$("$BASH_BIN" -c 'echo "$BASH"')" ]
}

@test "run as 'bash ferryhand' from its folder, and found on PATH" {
  cd "$INST"
  run "$BASH_BIN" ferryhand list
  [ "$status" -eq 0 ]
  [[ $output == *"  move-claude "* ]] || false
  cd "$BATS_TEST_TMPDIR"
  PATH="$INST:$PATH"
  run "$BASH_BIN" ferryhand move-claude --version
  [ "$status" -eq 0 ]
  [[ $output == move-claude\ * ]] || false
}

@test "CDPATH does not change where the tools are looked for" {
  mkdir -p "$BATS_TEST_TMPDIR/other/bin"
  cd "$BATS_TEST_TMPDIR/inst dir"
  CDPATH="$BATS_TEST_TMPDIR/other" run "$BASH_BIN" bin/ferryhand list
  [ "$status" -eq 0 ]
  [[ $output == *"  move-claude "* ]] || false
  [[ $output != *"$BATS_TEST_TMPDIR/other"* ]] || false
}
