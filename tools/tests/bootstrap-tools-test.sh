#!/usr/bin/env bash
set -uo pipefail
# Tests for merge-claude-settings.sh and build-herdr-helpers.sh. Every file is in a temp folder.

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP"' EXIT
failures=0
assert_eq() { if [[ "$1" == "$2" ]]; then echo "PASS $3"; else echo "FAIL $3: expected [$1] got [$2]"; failures=1; fi; }

base="$TEST_TMP/base.json" live="$TEST_TMP/claude/settings.json"
merge() { "$TOOLS_DIR/merge-claude-settings.sh" "$base" "$live" 2>/dev/null; }
live_json() { jq -Sc . "$live"; }

echo '{"theme":"dark","env":{"A":"1","B":"2"},"hooks":{"Stop":[{"x":1}]}}' >"$base"
merge
assert_eq '{"env":{"A":"1","B":"2"},"hooks":{"Stop":[{"x":1}]},"theme":"dark"}' "$(live_json)" "a new Mac gets the base"

jq '.model = "m" | .env.MINE = "3" | .theme = "light" | .env.B = "changed here"' "$live" >"$TEST_TMP/edited" && cp "$TEST_TMP/edited" "$live"
merge
assert_eq '["m","3","dark","2"]' "$(jq -c '[.model, .env.MINE, .theme, .env.B]' "$live")" "base keys win and other keys stay"

echo '{"theme":"dark","env":{"A":"1"}}' >"$base"
merge
assert_eq '{"env":{"A":"1","MINE":"3"},"hooks":{},"model":"m","theme":"dark"}' "$(live_json)" "a key removed from the base leaves, a local key stays"

echo '{"theme":"dark","env":{"A":"1","C":"9"}}' >"$base"; merge
jq '.env.C = "changed here"' "$live" >"$TEST_TMP/edited" && cp "$TEST_TMP/edited" "$live"
echo '{"theme":"dark","env":{"A":"1"}}' >"$base"; merge
assert_eq "changed here" "$(jq -r .env.C "$live")" "a removed key that this Mac changed stays"

# A second name for the old file keeps its full text only when the merge replaces the file instead of rewriting it.
ln "$live" "$TEST_TMP/open-reader"; old_text="$(cat "$live")"
echo '{"theme":"blue"}' >"$base"; merge
assert_eq "$old_text" "$(cat "$TEST_TMP/open-reader")" "a reader of the old file never sees half a file"

chmod 600 "$live"; merge; assert_eq 600 "$(stat -f %Lp "$live")" "the file mode stays"

before="$(live_json)"; echo '{broken' >"$base"
merge; assert_eq 1 "$(( $? != 0 ))" "a broken base fails"
assert_eq "$before" "$(live_json)" "a broken base leaves the live file unchanged"
echo '{"theme":"dark"}' >"$base"; merge
assert_eq dark "$(jq -r .theme "$live")" "a repaired base merges again"
assert_eq 0 "$(find "$TEST_TMP/claude" -name 'settings.json.*' | wc -l | tr -d ' ')" "no temp file stays"

export HERDR_APP_DIR="$TEST_TMP/herdr-app" GO_CALLS="$TEST_TMP/go-calls"
mkdir -p "$TEST_TMP/bin" "$HERDR_APP_DIR"/helpers/{branch-pr,branch-jira} "$HERDR_APP_DIR"/mods/{branch-pr,branch-jira}/bin
cat >"$TEST_TMP/bin/go" <<'STUB'
#!/bin/bash
echo "$2" >>"$GO_CALLS"
[[ ! -e "$2/broken" ]] || exit 1
echo built >"$5"; chmod +x "$5"
STUB
chmod +x "$TEST_TMP/bin/go"
touch "$HERDR_APP_DIR"/helpers/{branch-pr,branch-jira}/main.go
build() { : >"$GO_CALLS"; PATH="$TEST_TMP/bin:$PATH" "$TOOLS_DIR/build-herdr-helpers.sh" >/dev/null; wc -l <"$GO_CALLS" | tr -d ' '; }
assert_eq 2 "$(build)" "missing helpers are built"
assert_eq 0 "$(build)" "current helpers are not built"
touch -t 203001010000 "$HERDR_APP_DIR/helpers/branch-pr/main.go"
assert_eq 1 "$(build)" "a helper with newer source is built again"
touch "$HERDR_APP_DIR/helpers/branch-pr/broken"
"$TOOLS_DIR/build-herdr-helpers.sh" >/dev/null 2>&1; PATH="$TEST_TMP/bin:$PATH" "$TOOLS_DIR/build-herdr-helpers.sh" >/dev/null
assert_eq 0 "$?" "a failed build does not stop bootstrap.sh"
exit "$failures"
