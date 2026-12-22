#!/usr/bin/env bash
set -uo pipefail
# Tests for config/zshrc. HOME is a temp folder with a stub gh that logs its calls.
# usage: [COMPARE_ZSHRC=<file>] zshrc-test.sh [zshrc file]

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ZSHRC="${1:-$REPO_DIR/config/zshrc}"
TEST_HOME="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TEST_HOME"' EXIT
mkdir -p "$TEST_HOME/.local/bin" "$TEST_HOME/Projects/breakincode/app"
cp "$ZSHRC" "$TEST_HOME/.zshrc"; cp "$REPO_DIR/config/zshenv" "$TEST_HOME/.zshenv"
GH_CALLS="$TEST_HOME/gh-calls"
printf '#!/bin/bash\necho "$*" >>"$GH_CALLS"\n' >"$TEST_HOME/.local/bin/gh"; chmod +x "$TEST_HOME/.local/bin/gh"

failures=0
check() { local label="$1"; shift; if "$@"; then echo "PASS $label"; else echo "FAIL $label"; failures=1; fi; }
run_zsh() { # <zsh> <command>
  (builtin cd "$TEST_HOME/Projects/breakincode/app" &&
    env -i HOME="$TEST_HOME" TERM=xterm-256color PATH=/usr/bin:/bin GH_CALLS="$GH_CALLS" "$1" -i -c "$2" 2>"$TEST_HOME/stderr")
}
dump_times() { find "$TEST_HOME" -name '*zcompdump*' ! -name '*.zwc' -exec stat -f '%N %i %Fm' {} + | sort; }

run_zsh /bin/zsh exit
check "a shell start calls no gh" test ! -s "$GH_CALLS"
check "no error text at the start" test -z "$(grep -v "can't change option: zle" "$TEST_HOME/stderr")" # fzf prints that line without a terminal
if [[ -x /opt/homebrew/bin/zsh ]]; then
  run_zsh /opt/homebrew/bin/zsh exit
  before="$(dump_times)"
  run_zsh /bin/zsh exit; run_zsh /opt/homebrew/bin/zsh exit
  check "two zsh versions do not rebuild each other's dump" test "$before" = "$(dump_times)"
fi
check "completion works" test "$(run_zsh /bin/zsh 'print -r -- ${_comps[git]}')" = _git
check "mise and cd are functions" test "$(run_zsh /bin/zsh 'whence -w mise cd | grep -c function')" = 2
check "home bin folder is before Homebrew" test "$(run_zsh /bin/zsh 'whence -p gh')" = "$TEST_HOME/.local/bin/gh"
check "the continuation prompt is stored text" test "$(grep -c '^PROMPT2=.*\$(' "$TEST_HOME/.cache/zsh/starship.zsh")" = 0
if [[ -n "${COMPARE_ZSHRC:-}" ]]; then
  shell_state() { run_zsh /bin/zsh 'alias; setopt; bindkey; print -l $path; print -l EDITOR=$EDITOR TERM=$TERM' | grep -v 'widget-wrapped'; }
  new_state="$(shell_state)"
  cp "$COMPARE_ZSHRC" "$TEST_HOME/.zshrc"; old_state="$(shell_state)"; cp "$ZSHRC" "$TEST_HOME/.zshrc"
  check "aliases, options, key bindings and PATH equal the compared zshrc" diff <(echo "$old_state") <(echo "$new_state")
fi
find "$TEST_HOME" -name '*zcompdump*' -exec touch -t 202601010000 {} +
run_zsh /bin/zsh exit
check "a dump older than a day gets a full check" test -n "$(find "$TEST_HOME" -name '*zcompdump*' -mmin -5)"
run_zsh /bin/zsh 'cleanzshcache' >/dev/null
check "cleanzshcache removes the dumps" test -z "$(dump_times)"
exit "$failures"
