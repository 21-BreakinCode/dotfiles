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

record_installed() { mkdir -p "$(dirname "$INSTALLED_JSON")"; printf '%s\n' "$@" | jq -Rn '{plugins: ([inputs | {(.): [{scope:"user",version:"1"}]}] | add)}' >"$INSTALLED_JSON"; }
reinstall_runs=0
has_terminal() { [[ "$terminal" == yes ]]; }
terminal=yes
cmd_reinstall() { reinstall_runs=$((reinstall_runs + 1)); }
record_installed "${PLUGINS[@]:1}"
cmd_sync_if_changed >/dev/null; cmd_sync_if_changed >/dev/null
assert_eq 2 "$reinstall_runs" "a missing plugin makes the next run sync again"
record_installed "${PLUGINS[@]}"
echo '{"enabledPlugins":{"hookify@claude-plugins-official":true}}' >"$settings"
cmd_sync_if_changed >/dev/null
assert_fails_hash() { [[ ! -f "$SYNCED_LISTS_HASH_FILE" ]] || { echo "  FAIL $1" >&2; failures=$((failures + 1)); }; }
assert_fails_hash "a plugin that is still on at user scope is not synced"
echo '{"enabledPlugins":{"hookify@claude-plugins-official":false}}' >"$settings"
claude() { return 1; }
echo '{"enabledPlugins":{"cs-jira@appier-cc-plugins":true,"cs-qa@appier-cc-plugins":false,"cs-ops@appier-cc-plugins":true}}' >"$settings"
record_installed "${PLUGINS[@]}" cs-jira@appier-cc-plugins cs-qa@appier-cc-plugins cs-ops@appier-cc-plugins
CLAUDE_SYNC_APPIER_CC_PLUGINS=y CLAUDE_SYNC_CS_ADS_INSIGHT=y install_optional
assert_eq "cs-qa@appier-cc-plugins cs-ads-insight@cs-ads-insight" "$(echo $UNSYNCED_OPTIONAL_PLUGINS)" "a failed enable and a failed install are both reported"
unset -f claude
UNSYNCED_OPTIONAL_PLUGINS="x@y"; cmd_sync_if_changed >/dev/null; UNSYNCED_OPTIONAL_PLUGINS=""
assert_fails_hash "a failed optional install is not synced"
terminal=no; cmd_sync_if_changed >/dev/null; terminal=yes
assert_fails_hash "a run without a terminal is not synced"
reinstall_runs=2
cmd_sync_if_changed >/dev/null; cmd_sync_if_changed >/dev/null
assert_eq 3 "$reinstall_runs" "unchanged lists skip the sync"
echo old >"$SYNCED_LISTS_HASH_FILE"; cmd_sync_if_changed >/dev/null
assert_eq 4 "$reinstall_runs" "changed lists sync again"
assert_eq 1 "$(printf '%s\n' "${USER_SCOPE_OFF_PLUGINS[@]}" | grep -c '^hookify@')" "hookify is off at user scope"

[[ $failures -eq 0 ]] && echo "claude-sync tests passed" || { echo "$failures failure(s)"; exit 1; }
