#!/usr/bin/env bash
set -uo pipefail
# Tests for config/bin/gh with a stub gh. HOME is a temp folder, so no real account is touched.

WRAPPER="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/config/bin/gh"
HOME="$(cd "$(mktemp -d)" && pwd -P)"; export HOME
trap 'rm -rf "$HOME"' EXIT
export REAL_GH="$HOME/real-gh"
unset GH_TOKEN
cat >"$REAL_GH" <<'STUB'
#!/bin/bash
if [[ "$*" == "auth token --user 21-BreakinCode" ]]; then
  [[ ! -e "$HOME/logged-out" ]] || exit 1
  echo personal-token; exit
fi
echo "token=${GH_TOKEN:-none} args=$*"
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$REAL_GH"

failures=0
assert_eq() { if [[ "$1" == "$2" ]]; then echo "PASS $3"; else echo "FAIL $3: expected [$1] got [$2]"; failures=1; fi; }
gh_in() { local folder="$1"; shift; (builtin cd "$folder" && "$WRAPPER" "$@"); }

personal="$HOME/Projects/breakincode/app" other="$HOME/Projects/Appier/app" worktree="$HOME/Projects/worktrees/app/x"
git init -q "$personal"; git init -q "$other"; mkdir -p "$personal/src" "$HOME/Projects/breakincode-old"
git -C "$personal" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$personal" worktree add -q "$worktree" -b x

assert_eq "token=personal-token args=pr list" "$(gh_in "$personal" pr list)" "personal repository"
assert_eq "token=personal-token args=pr list" "$(gh_in "$personal/src" pr list)" "subfolder of a personal repository"
assert_eq "token=personal-token args=pr list" "$(gh_in "$worktree" pr list)" "worktree of a personal repository"
assert_eq "token=personal-token args=pr list" "$(gh_in "$HOME/Projects/breakincode" pr list)" "folder of the personal repositories"
assert_eq "token=none args=pr list" "$(gh_in "$other" pr list)" "work repository keeps the active account"
assert_eq "token=none args=pr list" "$(gh_in "$HOME/Projects/breakincode-old" pr list)" "folder with a similar name"
assert_eq "token=mine args=pr list" "$(GH_TOKEN=mine gh_in "$personal" pr list)" "a set GH_TOKEN wins"
assert_eq "token=none args=auth switch" "$(gh_in "$personal" auth switch)" "account commands get no token"
assert_eq "token=personal-token args=pr create --title a b" "$(gh_in "$personal" pr create --title "a b")" "arguments pass through"
STUB_EXIT=4 gh_in "$personal" pr list >/dev/null; assert_eq 4 "$?" "exit code passes through"
touch "$HOME/logged-out"
assert_eq "token=none args=pr list" "$(gh_in "$personal" pr list)" "no personal login falls back to the active account"
exit "$failures"
