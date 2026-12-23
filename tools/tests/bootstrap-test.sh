#!/usr/bin/env bash
set -uo pipefail
# Runs bootstrap.sh in a temp HOME with stub programs. The repository there is a copy of this working tree.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TEST_HOME="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TEST_HOME"' EXIT
TEST_REPO="$TEST_HOME/Projects/breakincode/dotfiles"
STUBS="$TEST_HOME/stubs"
CLAUDE_CALLS="$TEST_HOME/claude-calls"
mkdir -p "$TEST_REPO" "$STUBS"
(builtin cd "$REPO_DIR" && git ls-files -co --exclude-standard | while IFS= read -r file; do [[ ! -e "$file" ]] || echo "$file"; done | tar -cf - -T -) | tar -xf - -C "$TEST_REPO"
git init -q "$TEST_REPO"

cat >"$STUBS/claude" <<'STUB'
#!/bin/bash
echo "$*" >>"$CLAUDE_CALLS"
records="$HOME/.claude/plugins/installed_plugins.json"
if [[ "$1 $2" == "plugin install" && ! -e "$HOME/fail-installs" ]]; then
  mkdir -p "${records%/*}"; [[ -s "$records" ]] || echo '{"plugins":{}}' >"$records"
  jq --arg key "$3" '.plugins[$key] = [{scope:"user",version:"1",gitCommitSha:"abc"}]' "$records" >"$records.tmp" && mv "$records.tmp" "$records"
fi
STUB
for program in brew herdr npx gh plannotator; do printf '#!/bin/bash\nexit 0\n' >"$STUBS/$program"; done
printf '#!/bin/bash\nmkdir -p "$(dirname "$5")"; echo built >"$5"; chmod +x "$5"\n' >"$STUBS/go"
chmod +x "$STUBS"/*

failures=0
check() { local label="$1"; shift; if "$@"; then echo "PASS $label"; else echo "FAIL $label"; failures=1; fi; }
bootstrap() { # prints the number of claude calls
  : >"$CLAUDE_CALLS"
  env -i HOME="$TEST_HOME" CLAUDE_CALLS="$CLAUDE_CALLS" PATH="$STUBS:/opt/homebrew/bin:/usr/bin:/bin" \
    CLAUDE_SYNC_APPIER_CC_PLUGINS=n CLAUDE_SYNC_CS_ADS_INSIGHT=n \
    python3 -c 'import pty, sys; sys.exit(pty.spawn(sys.argv[1:]) >> 8)' bash "$TEST_REPO/bootstrap.sh" </dev/null >"$TEST_HOME/out" 2>&1 || { echo "bootstrap.sh failed:" >&2; tail -5 "$TEST_HOME/out" >&2; }
  wc -l <"$CLAUDE_CALLS" | tr -d ' '
}
finished() { grep -q '^Done\.' "$TEST_HOME/out"; }

touch "$TEST_HOME/fail-installs"
check "run 1 with failed installs calls claude" test "$(bootstrap)" -gt 0
check "run 1 finishes" finished
rm "$TEST_HOME/fail-installs"
check "run 2 tries the failed installs again" test "$(bootstrap)" -gt 0
check "the sync turns hookify off at user scope" grep -qxF 'plugin disable hookify@claude-plugins-official --scope user' "$CLAUDE_CALLS"
check "run 3 with the same lists calls claude zero times" test "$(bootstrap)" = 0
check "run 3 finishes" finished
echo '# a changed list' >>"$TEST_REPO/config/claude/scripts/claude-sync.sh"
check "a changed list syncs again" test "$(bootstrap)" -gt 0
check "gh is linked into the home bin folder" test "$(readlink "$TEST_HOME/.local/bin/gh")" = "$TEST_REPO/config/bin/gh"
check "the settings are merged" test "$(jq -r .statusLine.type "$TEST_HOME/.claude/settings.json")" = command
check "no link is broken" test -z "$(find "$TEST_HOME" -path "$TEST_REPO" -prune -o -type l ! -exec test -e {} \; -print)"
exit "$failures"
