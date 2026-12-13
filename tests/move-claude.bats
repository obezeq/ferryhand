#!/usr/bin/env bats
# Tests for bin/move-claude. Run: bats tests/   (MOVE_CLAUDE_BASH=/bin/bash for another bash)
# Every [[ ]] assertion ends in "|| false": before Bash 4.1 (macOS /bin/bash is 3.2) a failing
# [[ ]] does not trigger errexit, so bats would let it pass unless it is the last command.

load test_helper

# ----------------------------------------------------------------------------- CLI basics

@test "--version prints the version" {
  run_tool --version
  [ "$status" -eq 0 ]
  [[ $output =~ ^move-claude\ [0-9]+\.[0-9]+\.[0-9]+$ ]] || false
}

@test "--help shows usage and exits 0" {
  run_tool --help
  [ "$status" -eq 0 ]
  [[ $output == *"Usage:"* ]] || false
  [[ $output == *"--force"* ]] || false
  [[ $output == *"MOVE_CLAUDE_BACKUP_DIR"* ]] || false
}

@test "unknown option exits 2" {
  run_tool --bogus
  [ "$status" -eq 2 ]
  [[ $output == *"unknown option: --bogus"* ]] || false
}

@test "bad session ID exits 2" {
  make_account "$HOME/.claude"
  run_tool 'ab!cd' claude-e
  [ "$status" -eq 2 ]
  [[ $output == *"not a session ID"* ]] || false
  run_tool abc claude-e
  [ "$status" -eq 2 ]
}

@test "too many arguments exits 2" {
  run_tool "$ID1" claude-e claude extra
  [ "$status" -eq 2 ]
  [[ $output == *"too many arguments"* ]] || false
}

@test "missing destination exits 2" {
  run_tool "$ID1"
  [ "$status" -eq 2 ]
  [[ $output == *"missing destination"* ]] || false
}

@test "invalid account name exits 2" {
  run_tool "$ID1" 'bad name'
  [ "$status" -eq 2 ]
  [[ $output == *"invalid account name"* ]] || false
  run_tool "$ID1" 'x;y'
  [ "$status" -eq 2 ]
}

@test "-n needs a positive number" {
  run_tool list -n 0
  [ "$status" -eq 2 ]
  run_tool list -n
  [ "$status" -eq 2 ]
}

@test "'--' with nothing after it lists conversations" {
  make_session "$HOME/.claude" "$ID1"
  run_tool --
  [ "$status" -eq 0 ]
  [[ $output == *"$ID1"* ]] || false
}

# ----------------------------------------------------------------------------- accounts

@test "accounts: detects ~/.claude, ~/.claude-e, ~/.cc-work and ~/.config/claude" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  make_session "$HOME/.cc-work" "$ID2"
  make_account "$HOME/.config/claude"
  run_tool accounts
  [ "$status" -eq 0 ]
  [[ $output == *"ACCOUNT"*"FOLDER"* ]] || false
  echo "$output" | grep -E '^claude +~/\.claude +1 +claude$'
  echo "$output" | grep -E '^claude-e +~/\.claude-e +0 '
  echo "$output" | grep -E '^cc-work +~/\.cc-work +1 '
  echo "$output" | grep -E '^~/\.config/claude +~/\.config/claude +0 '
}

@test "accounts: a folder named by an alias in ~/.zshrc is shown by the alias name" {
  make_account "$HOME/.claude-e"
  # shellcheck disable=SC2016
  printf '%s\n' 'alias ce='"'"'CLAUDE_CONFIG_DIR="$HOME/.claude-e" claude'"'" >"$HOME/.zshrc"
  run_tool accounts
  [ "$status" -eq 0 ]
  echo "$output" | grep -E '^ce +~/\.claude-e +0 +ce$'
}

@test "accounts: a folder outside ~ named by a one-line function in ~/.bashrc is found" {
  local dir="$BATS_TEST_TMPDIR/elsewhere/acct"
  make_session "$dir" "$ID1"
  printf 'work() { CLAUDE_CONFIG_DIR=%s claude "$@"; }\n' "$dir" >"$HOME/.bashrc"
  run_tool accounts
  [ "$status" -eq 0 ]
  echo "$output" | grep -E '^work +.*elsewhere/acct +1 +work$'
}

@test "accounts: ~/.cache with projects/ and ~/.config are not accounts" {
  make_account "$HOME/.claude"
  mkdir -p "$HOME/.cache/projects/foo" "$HOME/.config/projects"
  : >"$HOME/.cache/projects/foo/notes.jsonl"
  run_tool accounts
  [ "$status" -eq 0 ]
  [[ $output != *".cache"* ]] || false
  [[ $output != *"~/.config "* ]] || false
  [[ $output != *"config "* ]] || false
}

@test "accounts: sorted by name in byte order, whatever the folder order or locale" {
  make_account "$HOME/.claude"
  make_account "$HOME/.claude-e"
  make_account "$HOME/.cc-work"
  make_account "$HOME/.mid"
  # shellcheck disable=SC2016
  printf '%s\n' \
    'alias zz='"'"'CLAUDE_CONFIG_DIR="$HOME/.cc-work" claude'"'" \
    'alias aa='"'"'CLAUDE_CONFIG_DIR="$HOME/.claude-e" claude'"'" \
    'alias Work='"'"'CLAUDE_CONFIG_DIR="$HOME/.mid" claude'"'" >"$HOME/.bashrc"
  # A natural-language locale would sort "aa" before "Work"; use one when the system has it.
  local loc
  loc=$(locale -a 2>/dev/null | grep -i -m1 '^en_US\.utf-*8$') || loc=""
  if [[ -n $loc ]]; then export LC_ALL=$loc; fi
  run_tool accounts
  [ "$status" -eq 0 ]
  [ "$(echo "$output" | sed 1d | awk '{ print $1 }' | tr '\n' ' ')" = "Work aa claude zz " ]
}

@test "accounts: no accounts at all exits 1" {
  run_tool accounts
  [ "$status" -eq 1 ]
  [[ $output == *"no Claude Code accounts"* ]] || false
}

# ----------------------------------------------------------------------------- list

@test "list: newest first, with project and last prompt" {
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "older prompt"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID3" "$HOME/work/proj" "newer prompt"
  run_tool list
  [ "$status" -eq 0 ]
  local first second
  first=$(echo "$output" | grep -n "$ID3" | cut -d: -f1)
  second=$(echo "$output" | grep -n "$ID1" | cut -d: -f1)
  [ "$first" -lt "$second" ]
  [[ $output == *'~/work/proj · "newer prompt"'* ]] || false
  echo "$output" | grep -E "^2026-01-01 00:00  claude +$ID1"
}

@test "list: the same ID in two accounts is shown once, with the older copy noted" {
  make_session "$HOME/.claude" "$ID1"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID1"
  run_tool
  [ "$status" -eq 0 ]
  [ "$(echo "$output" | grep -c " $ID1\$")" -eq 1 ]
  echo "$output" | grep -E "claude-e +$ID1"
  [[ $output == *"(older copy in: claude)"* ]] || false
}

@test "list -n 1 shows only the newest conversation" {
  make_session "$HOME/.claude" "$ID1"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude" "$ID3"
  run_tool list -n 1
  [ "$status" -eq 0 ]
  [[ $output == *"$ID3"* ]] || false
  [[ $output != *"$ID1"* ]] || false
}

@test "list: an open conversation is marked [OPEN]" {
  is_windows && skip "fake process detection is POSIX-only"
  make_session "$HOME/.claude" "$ID1"
  open_session "$HOME/.claude" "$ID1"
  run_tool list
  [ "$status" -eq 0 ]
  [[ $output == *"$ID1  [OPEN]"* ]] || false
}

# ----------------------------------------------------------------------------- move: basics

@test "move claude -> claude-e copies the transcript" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  cmp "$(transcript "$HOME/.claude" "$ID1")" "$(transcript "$HOME/.claude-e" "$ID1")"
  [[ $output == *"From:         claude   ->   To: claude-e"* ]] || false
  [[ $output == *"conversation (2 lines)"* ]] || false
  [[ $output == *"--resume $ID1"* ]] || false
  # the source is untouched and nothing was backed up
  [ "$(backup_count)" -eq 0 ]
}

@test "move claude-e -> claude (other direction)" {
  make_session "$HOME/.claude-e" "$ID1"
  make_account "$HOME/.claude"
  run_tool "$ID1" claude
  [ "$status" -eq 0 ]
  cmp "$(transcript "$HOME/.claude-e" "$ID1")" "$(transcript "$HOME/.claude" "$ID1")"
  [[ $output == *"  claude --resume $ID1"* ]] || false
}

@test "move by unique ID prefix" {
  make_session "$HOME/.claude" "$ID3"
  make_account "$HOME/.claude-e"
  run_tool 3333 claude-e
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID3")" ]
}

@test "move by .jsonl path" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$SESSION_FILE" claude-e
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

@test "move to an alias name" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  # shellcheck disable=SC2016
  printf '%s\n' 'alias ce='"'"'CLAUDE_CONFIG_DIR="$HOME/.claude-e" claude'"'" >"$HOME/.zshrc"
  run_tool "$ID1" ce
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
  [[ $output == *"To: ce"* ]] || false
  [[ $output == *"  ce --resume $ID1"* ]] || false
}

@test "move to ~/.claude-e given as a path" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" '~/.claude-e'
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

@test "move to an absolute path outside HOME" {
  local dir="$BATS_TEST_TMPDIR/accounts/work"
  make_session "$HOME/.claude" "$ID1"
  make_account "$dir"
  run_tool "$ID1" "$dir"
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$dir" "$ID1")" ]
  [[ $output == *"CLAUDE_CONFIG_DIR=\"$dir\" claude --resume $ID1"* ]] || false
}

@test "move: counts are singular for one item" {
  make_session "$HOME/.claude" "$ID1"
  head -n1 "$SESSION_FILE" >"$SESSION_FILE.tmp"
  mv "$SESSION_FILE.tmp" "$SESSION_FILE"
  add_memory "$HOME/.claude" a.md "memory a"
  add_file_history "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output == *"conversation (1 line)"* ]] || false
  [[ $output == *"project memory (1 file new or updated)"* ]] || false
  [[ $output == *"/rewind checkpoints (1 file)"* ]] || false
}

@test "move: counts are plural for several items" {
  make_session "$HOME/.claude" "$ID1"
  add_subagents "$HOME/.claude" "$ID1"
  printf 'agent a2\n' >"$(dirname "$SESSION_FILE")/$ID1/subagents/agent-a2.jsonl"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output == *"conversation (2 lines)"* ]] || false
  [[ $output == *"subagents and saved results (2 files)"* ]] || false
}

@test "move copies subagents" {
  make_session "$HOME/.claude" "$ID1"
  add_subagents "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$(dirname "$(transcript "$HOME/.claude-e" "$ID1")")/$ID1/subagents/agent-a1.jsonl" ]
  [[ $output == *"subagents and saved results (1 file)"* ]] || false
}

@test "move merges memory: new files copied, MEMORY.md keeps both sides' entries" {
  make_session "$HOME/.claude" "$ID1"
  add_memory "$HOME/.claude" a.md "memory a"
  add_memory "$HOME/.claude" MEMORY.md "# Memory
- [A](a.md) - from source"
  make_account "$HOME/.claude-e"
  add_memory "$HOME/.claude-e" b.md "memory b"
  add_memory "$HOME/.claude-e" MEMORY.md "# Memory
- [B](b.md) - from destination"
  make_old "$(memdir "$HOME/.claude-e")/MEMORY.md"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  local d
  d=$(memdir "$HOME/.claude-e")
  [ "$(cat "$d/a.md")" = "memory a" ]
  [ "$(cat "$d/b.md")" = "memory b" ]
  grep -qF '(a.md)' "$d/MEMORY.md"
  grep -qF '(b.md)' "$d/MEMORY.md"
  [ "$(grep -c '^# Memory' "$d/MEMORY.md")" -eq 1 ]
  [[ $output == *"project memory (2 files new or updated)"* ]] || false
  # the previous destination index is backed up
  [ "$(find "$BACKUPS" -name MEMORY.md | wc -l | tr -d ' ')" -eq 1 ]
}

@test "memory: a newer destination file is kept, an older one is replaced with a backup" {
  make_session "$HOME/.claude" "$ID1"
  add_memory "$HOME/.claude" keep.md "src keep"
  add_memory "$HOME/.claude" repl.md "src repl"
  make_old "$(memdir "$HOME/.claude")/keep.md"
  make_account "$HOME/.claude-e"
  add_memory "$HOME/.claude-e" keep.md "dest keep"
  add_memory "$HOME/.claude-e" repl.md "dest repl"
  make_old "$(memdir "$HOME/.claude-e")/repl.md"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ "$(cat "$(memdir "$HOME/.claude-e")/keep.md")" = "dest keep" ]
  [ "$(cat "$(memdir "$HOME/.claude-e")/repl.md")" = "src repl" ]
  [ "$(cat "$(find "$BACKUPS" -name repl.md)")" = "dest repl" ]
}

@test "move copies file-history (/rewind checkpoints)" {
  make_session "$HOME/.claude" "$ID1"
  add_file_history "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$HOME/.claude-e/file-history/$ID1/abc123@v1" ]
  [[ $output == *"/rewind checkpoints"* ]] || false
}

@test "move copies tasks without the .lock file" {
  make_session "$HOME/.claude" "$ID1"
  add_tasks "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$HOME/.claude-e/tasks/$ID1/1.json" ]
  [ ! -e "$HOME/.claude-e/tasks/$ID1/.lock" ]
  [ -e "$HOME/.claude/tasks/$ID1/.lock" ]
  [[ $output == *"task list"* ]] || false
}

@test "move copies plans referenced by slug and by plans/ path" {
  make_session "$HOME/.claude" "$ID1"
  add_plan_slug "$HOME/.claude" "$ID1" happy-blue-fox
  add_plan_path "$HOME/.claude" "$ID1" other-plan
  : >"$HOME/.claude/plans/unrelated.md"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$HOME/.claude-e/plans/happy-blue-fox.md" ]
  [ -f "$HOME/.claude-e/plans/other-plan.md" ]
  [ ! -e "$HOME/.claude-e/plans/unrelated.md" ]
  [[ $output == *"plans (2)"* ]] || false
}

@test "move copies a plan referenced only by slug" {
  make_session "$HOME/.claude" "$ID1"
  add_plan_slug "$HOME/.claude" "$ID1" only-slug
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$HOME/.claude-e/plans/only-slug.md" ]
}

@test "prompt history: only this session's lines, appended once across two runs" {
  make_session "$HOME/.claude" "$ID1"
  add_history "$HOME/.claude" "$ID1" "first"
  add_history "$HOME/.claude" "$ID3" "other session"
  add_history "$HOME/.claude" "$ID1" "second"
  make_account "$HOME/.claude-e"
  printf '{"display":"existing","sessionId":"%s"}' "$ID3" >"$HOME/.claude-e/history.jsonl" # no final newline
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output == *"prompt history (2)"* ]] || false
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output != *"prompt history"* ]] || false
  [ "$(grep -c "\"sessionId\":\"$ID1\"" "$HOME/.claude-e/history.jsonl")" -eq 2 ]
  [ "$(grep -c 'other session' "$HOME/.claude-e/history.jsonl")" -eq 0 ]
  [ "$(wc -l <"$HOME/.claude-e/history.jsonl" | tr -d ' ')" -eq 3 ]
}

@test "paste-cache: missing files copied, existing ones left alone" {
  make_session "$HOME/.claude" "$ID1"
  add_history "$HOME/.claude" "$ID1" "pasted [Pasted text #1]"
  add_paste "$HOME/.claude" aaa.txt "src a"
  add_paste "$HOME/.claude" bbb.txt "src b"
  make_account "$HOME/.claude-e"
  add_paste "$HOME/.claude-e" bbb.txt "dest b"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.claude-e/paste-cache/aaa.txt")" = "src a" ]
  [ "$(cat "$HOME/.claude-e/paste-cache/bbb.txt")" = "dest b" ]
}

@test "second run is idempotent: already identical, nothing backed up" {
  make_session "$HOME/.claude" "$ID1"
  add_memory "$HOME/.claude" MEMORY.md "- [A](a.md)"
  add_memory "$HOME/.claude" a.md "a"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output == *"conversation: already identical in the destination"* ]] || false
  [[ $output == *"project memory: already up to date"* ]] || false
  [[ $output != *"backed up"* ]] || false
  [ "$(backup_count)" -eq 0 ]
}

@test "second run with a task list does not report or create backups" {
  make_session "$HOME/.claude" "$ID1"
  add_tasks "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  if [ "$(backup_count)" -ne 0 ]; then
    false # regression guard
  fi
}

@test "an old duplicate in another project folder of the destination is moved aside (backed up)" {
  make_session "$HOME/.claude" "$ID1"
  make_session "$HOME/.claude-e" "$ID1" "$HOME/work/elsewhere"
  local dup=$SESSION_FILE
  make_old "$dup"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ ! -e "$dup" ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
  [[ $output == *"moved aside an old duplicate"* ]] || false
  [ "$(find "$BACKUPS" -name "$ID1.jsonl" | wc -l | tr -d ' ')" -eq 1 ]
}

# ----------------------------------------------------------------------------- move: errors

@test "ambiguous prefix exits 1 and lists the candidates" {
  make_session "$HOME/.claude" "$ID1"
  make_session "$HOME/.claude" "$ID2"
  make_account "$HOME/.claude-e"
  run_tool 11111111 claude-e
  [ "$status" -eq 1 ]
  [[ $output == *"matches several conversations"* ]] || false
  [[ $output == *"$ID1"* ]] || false
  [[ $output == *"$ID2"* ]] || false
  [ ! -d "$HOME/.claude-e/projects/$SESSION_PROJ" ]
}

@test "unknown ID exits 1" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  run_tool deadbeef claude-e
  [ "$status" -eq 1 ]
  [[ $output == *"no conversation with ID 'deadbeef'"* ]] || false
}

@test "a newer copy in the destination is not overwritten" {
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "src"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID1" "$HOME/work/proj" "continued in e"
  run_tool "$ID1" claude-e "$HOME/.claude"
  [ "$status" -eq 1 ]
  [[ $output == *"is NEWER than"* ]] || false
  grep -q "continued in e" "$(transcript "$HOME/.claude-e" "$ID1")"
}

@test "--force overwrites a newer destination copy and backs it up" {
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "src"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID1" "$HOME/work/proj" "continued in e"
  run_tool --force "$ID1" claude-e claude
  [ "$status" -eq 0 ]
  grep -q '"lastPrompt":"src"' "$(transcript "$HOME/.claude-e" "$ID1")"
  local bk
  bk=$(find "$BACKUPS" -name "$ID1.jsonl")
  [ -n "$bk" ]
  [[ $bk == "$BACKUPS"/*-11111111.*/claude-e/projects/*/"$ID1.jsonl" ]] || false
  grep -q "continued in e" "$bk"
  [[ $output == *"backed up in ~/.local/state/ferryhand/move-claude/backups/"* ]] || false
}

@test "--force backs up into MOVE_CLAUDE_BACKUP_DIR when set" {
  export MOVE_CLAUDE_BACKUP_DIR="$BATS_TEST_TMPDIR/my backups"
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "src"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID1" "$HOME/work/proj" "continued in e"
  run_tool -f "$ID1" claude-e claude
  [ "$status" -eq 0 ]
  grep -q "continued in e" "$(find "$MOVE_CLAUDE_BACKUP_DIR" -name "$ID1.jsonl")"
  [ ! -d "$BACKUPS" ]
}

@test "--force also backs up destination subagent files it overwrites" {
  make_session "$HOME/.claude" "$ID1"
  add_subagents "$HOME/.claude" "$ID1" "src agent"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID1"
  add_subagents "$HOME/.claude-e" "$ID1" "dest agent"
  run_tool --force "$ID1" claude-e claude
  [ "$status" -eq 0 ]
  if ! find "$BACKUPS" -name agent-a1.jsonl | grep -q .; then
    false # regression guard
  fi
}

@test "an open conversation in the source is refused" {
  is_windows && skip "fake process detection is POSIX-only"
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  open_session "$HOME/.claude" "$ID1"
  run_tool "$ID1" claude-e
  [ "$status" -eq 1 ]
  [[ $output == *"OPEN in claude"* ]] || false
  [ ! -e "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

@test "an open conversation in the destination is refused" {
  is_windows && skip "fake process detection is POSIX-only"
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  open_session "$HOME/.claude-e" "$ID1"
  run_tool "$ID1" claude-e
  [ "$status" -eq 1 ]
  [[ $output == *"OPEN in claude-e"* ]] || false
}

@test "--force copies an open conversation" {
  is_windows && skip "fake process detection is POSIX-only"
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  open_session "$HOME/.claude" "$ID1"
  run_tool --force "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

@test "a sessions file with a dead pid does not block" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  stale_session "$HOME/.claude" "$ID1"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

# ----------------------------------------------------------------------------- destination account

@test "missing destination without --yes and without a terminal: exit 1, nothing created" {
  make_session "$HOME/.claude" "$ID1"
  run_tool "$ID1" claude-new
  [ "$status" -eq 1 ]
  [[ $output == *"re-run with --yes"* ]] || false
  [ ! -e "$HOME/.claude-new" ]
  [ ! -e "$HOME/.local" ]
}

@test "missing destination with --yes: created private, conversation copied, /login and alias tip" {
  make_session "$HOME/.claude" "$ID1"
  run_tool --yes "$ID1" claude-new
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-new" "$ID1")" ]
  is_windows || [ "$(perms_of "$HOME/.claude-new")" = "drwx------" ]
  [[ $output == *"(new account)"* ]] || false
  [[ $output == *"/login"* ]] || false
  [[ $output == *"alias claude-new='CLAUDE_CONFIG_DIR=\"\$HOME/.claude-new\" claude'"* ]] || false
}

@test "alias tip for a new account in a nested folder is a valid alias" {
  make_session "$HOME/.claude" "$ID1"
  mkdir -p "$HOME/.config"
  run_tool --yes "$ID1" '~/.config/claude2'
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.config/claude2" "$ID1")" ]
  if [[ $output == *"alias config/claude2="* ]]; then
    false # regression guard
  fi
}

@test "a missing destination lists the existing accounts sorted by name" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.cc-work"
  make_account "$HOME/.claude-e"
  # shellcheck disable=SC2016
  printf '%s\n' 'alias zz='"'"'CLAUDE_CONFIG_DIR="$HOME/.cc-work" claude'"'" >"$HOME/.zshrc"
  run_tool --yes "$ID1" claude-new
  [ "$status" -eq 0 ]
  [[ $output == *"Existing accounts:"* ]] || false
  [ "$(echo "$output" | sed -n '/^Existing accounts:/,/^$/p' | awk 'NR > 1 && NF { print $1 }' | tr '\n' ' ')" = "claude claude-e zz " ]
}

@test "an existing empty folder is treated as a new account" {
  make_session "$HOME/.claude" "$ID1"
  mkdir "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 1 ]
  [[ $output == *"--yes"* ]] || false
  run_tool -y "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output == *"(new account)"* ]] || false
  [ -f "$(transcript "$HOME/.claude-e" "$ID1")" ]
}

@test "a new account is created with a BSD / macOS chmod (no '--' after the mode)" {
  fake_bsd_chmod
  make_session "$HOME/.claude" "$ID1"
  run_tool --yes "$ID1" claude-new
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-new" "$ID1")" ]
  is_windows || [ "$(perms_of "$HOME/.claude-new")" = "drwx------" ]
}

@test "an existing non-Claude folder (~/.config) is refused and left untouched" {
  make_session "$HOME/.claude" "$ID1"
  mkdir -p "$HOME/.config/foo"
  run_tool --yes --force "$ID1" '~/.config'
  [ "$status" -eq 1 ]
  [[ $output == *"not a Claude Code account folder"* ]] || false
  [ ! -e "$HOME/.config/projects" ]
  [ "$(find "$HOME/.config" | wc -l | tr -d ' ')" -eq 2 ]
  run_tool --yes "$ID1" config
  [ "$status" -eq 1 ]
}

# ----------------------------------------------------------------------------- source account

@test "an explicit source account is used even if another copy is newer" {
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "from claude"
  make_old "$SESSION_FILE"
  make_session "$HOME/.cc-work" "$ID1" "$HOME/work/proj" "from work"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e claude
  [ "$status" -eq 0 ]
  grep -q '"lastPrompt":"from claude"' "$(transcript "$HOME/.claude-e" "$ID1")"
  run_tool "$ID1" claude-e cc-work
  [ "$status" -eq 0 ]
  grep -q '"lastPrompt":"from work"' "$(transcript "$HOME/.claude-e" "$ID1")"
}

@test "without a source, the newest copy is used and the other one mentioned" {
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "from claude"
  make_old "$SESSION_FILE"
  make_session "$HOME/.cc-work" "$ID1" "$HOME/work/proj" "from work"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  grep -q '"lastPrompt":"from work"' "$(transcript "$HOME/.claude-e" "$ID1")"
  [[ $output == *"another copy is also in claude; using the newest one, from cc-work"* ]] || false
}

@test "source equal to destination exits 2" {
  make_session "$HOME/.claude" "$ID1"
  run_tool "$ID1" claude '~/.claude'
  [ "$status" -eq 2 ]
  [[ $output == *"same account"* ]] || false
}

@test "a source that does not hold the conversation exits 1" {
  make_session "$HOME/.claude" "$ID1"
  make_account "$HOME/.claude-e"
  make_account "$HOME/.cc-work"
  run_tool "$ID1" claude-e cc-work
  [ "$status" -eq 1 ]
  [[ $output == *"not in cc-work"* ]] || false
}

@test "a conversation only in the destination exits 0 with 'already in'" {
  make_session "$HOME/.claude-e" "$ID1"
  make_account "$HOME/.claude"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [[ $output == *"already in claude-e and in no other account"* ]] || false
}

@test "the same account reached through a symlink is not treated as a second account" {
  make_session "$HOME/real-acct" "$ID1"
  add_tasks "$HOME/real-acct" "$ID1"
  ln -s "$HOME/real-acct" "$HOME/.claude-e"
  run_tool "$ID1" "$HOME/real-acct"
  if [ ! -f "$HOME/real-acct/tasks/$ID1/1.json" ]; then
    false # regression guard
  fi
}

# ----------------------------------------------------------------------------- git root memory

@test "memory of the git repository root is copied for a session in a subfolder" {
  command -v git >/dev/null || skip "git not installed"
  git init -q "$HOME/repo"
  mkdir -p "$HOME/repo/sub"
  make_session "$HOME/.claude" "$ID1" "$HOME/repo/sub"
  add_memory "$HOME/.claude" root.md "root memory" "$HOME/repo"
  add_memory "$HOME/.claude" sub.md "sub memory" "$HOME/repo/sub"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  # Diagnostics, shown by bats only if an assertion below fails.
  echo "--- tool output:"; printf '%s\n' "$output"
  echo "--- git rev-parse in repo/sub:"
  git -C "$HOME/repo/sub" rev-parse --show-toplevel --show-prefix --git-common-dir || true
  echo "--- recorded cwd: $(native "$HOME/repo/sub")"
  echo "--- source projects:"; ls "$HOME/.claude/projects"
  echo "--- destination projects:"; ls "$HOME/.claude-e/projects"
  [ "$status" -eq 0 ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME/repo")/root.md")" = "root memory" ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME/repo/sub")/sub.md")" = "sub memory" ]
}

@test "memory of the main repository is copied for a session in a git worktree" {
  command -v git >/dev/null || skip "git not installed"
  git init -q "$HOME/repo"
  git -C "$HOME/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  git -C "$HOME/repo" worktree add -q "$HOME/wt" 2>/dev/null
  make_session "$HOME/.claude" "$ID1" "$HOME/wt"
  add_memory "$HOME/.claude" root.md "root memory" "$HOME/repo"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME/repo")/root.md")" = "root memory" ]
}

# ----------------------------------------------------------------------------- HOME through a symlink
# On macOS the temp folder (and so a test HOME) is under /var -> /private/var; on Windows
# runners it is under C:/Users/RUNNER~1 (a short name of runneradmin). Paths are then seen in
# two forms: the one the user (and Claude Code's recorded "cwd") uses, and the physical one.

@test "HOME through a symlink: list and accounts abbreviate both forms of HOME to ~" {
  set_home_via_link var private/var
  make_session "$HOME/.claude" "$ID1" "$HOME/work/proj" "logical prompt"
  make_old "$SESSION_FILE"
  make_session "$HOME/.claude-e" "$ID3" "$HOME_REAL/work/other" "physical prompt"
  run_tool list
  [ "$status" -eq 0 ]
  [[ $output == *'~/work/proj · "logical prompt"'* ]] || false
  [[ $output == *'~/work/other · "physical prompt"'* ]] || false
  run_tool accounts
  [ "$status" -eq 0 ]
  echo "$output" | grep -E '^claude-e +~/\.claude-e +1 +CLAUDE_CONFIG_DIR="\$HOME/\.claude-e" claude$'
  echo "$output" | grep -E '^claude +~/\.claude +1 +claude$'
}

@test "HOME through a symlink: a destination outside HOME is shown as it was given" {
  set_home_via_link var private/var
  local dir="$BATS_TEST_TMPDIR/links/var/accounts/work"
  make_session "$HOME/.claude" "$ID1"
  make_account "$dir"
  run_tool "$ID1" "$dir"
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$dir" "$ID1")" ]
  [[ $output != *"$(cd -P -- "$dir" && pwd -P)"* ]] || false
  [[ $output == *"CLAUDE_CONFIG_DIR=\"$dir\" claude --resume $ID1"* ]] || false
}

@test "HOME through a symlink: a new account under ~ gets ~ paths and the alias tip" {
  set_home_via_link RUNNER~1 runneradmin
  make_session "$HOME/.claude" "$ID1"
  run_tool --yes "$ID1" claude-new
  [ "$status" -eq 0 ]
  [ -f "$(transcript "$HOME/.claude-new" "$ID1")" ]
  [[ $output != *runneradmin* ]] || false
  [[ $output == *"no folder at ~/.claude-new"* ]] || false
  [[ $output == *"alias claude-new='CLAUDE_CONFIG_DIR=\"\$HOME/.claude-new\" claude'"* ]] || false
}

@test "HOME through a symlink: git root memory is found under the recorded path and the physical one" {
  command -v git >/dev/null || skip "git not installed"
  set_home_via_link var private/var
  git init -q "$HOME/repo"
  mkdir -p "$HOME/repo/sub"
  make_session "$HOME/.claude" "$ID1" "$HOME/repo/sub"
  add_memory "$HOME/.claude" root.md "root memory" "$HOME/repo"
  add_memory "$HOME/.claude" real.md "physical memory" "$HOME_REAL/repo"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME/repo")/root.md")" = "root memory" ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME_REAL/repo")/real.md")" = "physical memory" ]
}

@test "HOME through a short-name link: main repository memory is copied for a git worktree" {
  command -v git >/dev/null || skip "git not installed"
  set_home_via_link RUNNER~1 runneradmin
  git init -q "$HOME/repo"
  git -C "$HOME/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  git -C "$HOME/repo" worktree add -q "$HOME/wt" 2>/dev/null
  make_session "$HOME/.claude" "$ID1" "$HOME/wt"
  add_memory "$HOME/.claude" root.md "root memory" "$HOME/repo"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME/repo")/root.md")" = "root memory" ]
  [ ! -e "$(memdir "$HOME/.claude-e" "$HOME_REAL/repo")" ]
}

@test "HOME through a symlink: a session recorded under the physical path gets the root memory" {
  command -v git >/dev/null || skip "git not installed"
  set_home_via_link var private/var
  git init -q "$HOME/repo"
  mkdir -p "$HOME/repo/sub"
  make_session "$HOME/.claude" "$ID1" "$HOME_REAL/repo/sub"
  add_memory "$HOME/.claude" root.md "root memory" "$HOME_REAL/repo"
  make_account "$HOME/.claude-e"
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  [ "$(cat "$(memdir "$HOME/.claude-e" "$HOME_REAL/repo")/root.md")" = "root memory" ]
}

@test "a ~/.claude that is a symlink to another folder is still the default account" {
  make_session "$HOME/dotfiles/claude" "$ID1"
  ln -s "$HOME/dotfiles/claude" "$HOME/.claude"
  [ -L "$HOME/.claude" ] || skip "symlinks are not available"
  run_tool accounts
  [ "$status" -eq 0 ]
  echo "$output" | grep -E '^claude +~/\.claude +1 +claude$'
  [[ $output != *dotfiles* ]] || false
}

# ----------------------------------------------------------------------------- awkward paths

@test "full move with spaces in HOME" {
  set_home "my home dir"
  make_session "$HOME/.claude" "$ID1"
  add_subagents "$HOME/.claude" "$ID1"
  add_memory "$HOME/.claude" a.md "a"
  add_tasks "$HOME/.claude" "$ID1"
  add_file_history "$HOME/.claude" "$ID1"
  add_history "$HOME/.claude" "$ID1" "hi"
  make_account "$HOME/.claude-e"
  run_tool accounts
  [ "$status" -eq 0 ]
  echo "$output" | grep -E '^claude-e +~/\.claude-e'
  run_tool list
  [ "$status" -eq 0 ]
  [[ $output == *'~/work/proj'* ]] || false
  run_tool "$ID1" claude-e
  [ "$status" -eq 0 ]
  local p
  p="$HOME/.claude-e/projects/$(proj_of "$HOME/work/proj")"
  [ -f "$p/$ID1.jsonl" ]
  [ -f "$p/$ID1/subagents/agent-a1.jsonl" ]
  [ -f "$p/memory/a.md" ]
  [ -f "$HOME/.claude-e/tasks/$ID1/1.json" ]
  [ -f "$HOME/.claude-e/file-history/$ID1/abc123@v1" ]
  grep -q "$ID1" "$HOME/.claude-e/history.jsonl"
  [[ $output == *"cd \"$(native "$HOME/work/proj")\""* ]] || false
}
