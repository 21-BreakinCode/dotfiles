#!/usr/bin/env bash
set -uo pipefail

# Tests for claude-sync.sh helpers. HOME points at a temp folder, so no real user path is touched.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP"' EXIT
export HOME="$TEST_TMP"
# shellcheck source=../claude-sync.sh
source "$TESTS_DIR/../claude-sync.sh"

failures=0
assert_eq() { [[ "$1" == "$2" ]] || { echo "  FAIL $3: expected [$1] got [$2]" >&2; failures=$((failures + 1)); }; }

hub="$MARKETPLACES_DIR/21-cc-plugins"
mkdir -p "$hub/.claude-plugin" "$hub/external/autoresearch/.claude-plugin"
cat >"$hub/.claude-plugin/marketplace.json" <<'JSON'
{"name":"21-cc-plugins","plugins":[{"name":"autoresearch","source":{"source":"github","repo":"21-BreakinCode/autoresearch"}}]}
JSON
echo '{"name":"autoresearch","version":"2.4.0"}' >"$hub/external/autoresearch/.claude-plugin/plugin.json"
assert_eq "2.4.0" "$(get_expected_version autoresearch@21-cc-plugins)" "github source reads the hub snapshot version"

settings="$CLAUDE_DIR/settings.json"
mkdir -p "$CLAUDE_DIR"
echo '{"model":"x","pluginConfigs":{"wstack@wstack":{"options":{"vault_path":"/v"}}}}' >"$settings"
copy_moved_plugin_settings
assert_eq "/v" "$(jq -r '.pluginConfigs["wstack@21-cc-plugins"].options.vault_path' "$settings")" "moved plugin keeps its settings"
assert_eq "x" "$(jq -r '.model' "$settings")" "other settings stay"

echo '{"pluginConfigs":{"wstack@wstack":{"options":{"vault_path":"/old"}},"wstack@21-cc-plugins":{"options":{"vault_path":"/new"}}}}' >"$settings"
copy_moved_plugin_settings
assert_eq "/new" "$(jq -r '.pluginConfigs["wstack@21-cc-plugins"].options.vault_path' "$settings")" "settings under the new key win"

echo '{"model":"y"}' >"$settings"
copy_moved_plugin_settings
assert_eq '{"model":"y"}' "$(jq -c . "$settings")" "no old settings leaves the file unchanged"

[[ $failures -eq 0 ]] && echo "claude-sync tests passed" || { echo "$failures failure(s)"; exit 1; }
