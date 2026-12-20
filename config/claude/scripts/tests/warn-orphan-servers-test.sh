#!/usr/bin/env bash
set -uo pipefail

# Tests for warn-orphan-servers.py. Starts real python http.server processes on 127.0.0.1 port 0 and stops them at exit.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$TESTS_DIR/../warn-orphan-servers.py"
REPORTED_PIDS_DIR="$(python3 -c 'import tempfile; print(tempfile.gettempdir())')/claude-warn-orphan-servers"
failures=0

check() { local label="$1"; shift; if "$@"; then echo "  PASS  $label"; else echo "  FAIL  $label"; failures=$((failures + 1)); fi; }
output_has() { [[ "$hook_output" == *"$1"* ]]; }
output_lacks() { [[ "$hook_output" != *"$1"* ]]; }
run_hook() { hook_output="$(printf '{"session_id":"%s","stop_hook_active":%s}' "$1" "$2" | python3 "$HOOK")"; }

claude_temp_dir="$(mktemp -d /tmp/claude-orphan-test.XXXXXX)"
other_temp_dir="$(mktemp -d)"
session_id="orphan-test-$$"
started_pids=()
cleanup() {
  [ "${#started_pids[@]}" -eq 0 ] || kill "${started_pids[@]}" 2>/dev/null  # the servers may be gone
  rm -rf "$claude_temp_dir" "$other_temp_dir" "$REPORTED_PIDS_DIR/$session_id" "$REPORTED_PIDS_DIR/$session_id-2"
}
trap cleanup EXIT

# start_orphan <dir> <pid file> [--directory <dir>]: the subshell exits at once, so launchd becomes the parent.
start_orphan() {
  local serve_dir="$1" pid_file="$2"; shift 2
  (cd "$serve_dir" || exit 1; python3 -m http.server --bind 127.0.0.1 0 "$@" >/dev/null 2>&1 & echo $! >"$pid_file")
  started_pids+=("$(cat "$pid_file")")
}

start_orphan "$other_temp_dir" "$other_temp_dir/arg.pid" --directory "$claude_temp_dir"
orphan_by_arg_pid="$(cat "$other_temp_dir/arg.pid")"
start_orphan "$claude_temp_dir" "$other_temp_dir/cwd.pid"
orphan_by_cwd_pid="$(cat "$other_temp_dir/cwd.pid")"
start_orphan "$other_temp_dir" "$other_temp_dir/outside.pid"
orphan_outside_pid="$(cat "$other_temp_dir/outside.pid")"
python3 -m http.server --bind 127.0.0.1 0 --directory "$claude_temp_dir" >/dev/null 2>&1 &
live_parent_pid=$!
started_pids+=("$live_parent_pid")
sleep 1

has_launchd_parent() { [ "$(ps -o ppid= -p "$1" | tr -d ' ')" = 1 ]; }
check "test setup: the orphan by argument has launchd as parent" has_launchd_parent "$orphan_by_arg_pid"
check "test setup: the orphan by working folder has launchd as parent" has_launchd_parent "$orphan_by_cwd_pid"

run_hook "$session_id" false
check "blocks the turn end" output_has '"decision": "block"'
check "names an orphan that serves a Claude temp folder by argument" output_has "PID $orphan_by_arg_pid:"
check "names an orphan whose working folder is a Claude temp folder" output_has "PID $orphan_by_cwd_pid:"
check "skips an orphan outside Claude temp folders" output_lacks "PID $orphan_outside_pid:"
check "skips a server whose parent still runs" output_lacks "PID $live_parent_pid:"

run_hook "$session_id" false
check "reports each server once per session" output_lacks "PID $orphan_by_arg_pid:"

run_hook "$session_id-2" true
check "stays quiet when the Stop hook already blocked this turn" [ -z "$hook_output" ]

kill "$orphan_by_arg_pid" "$orphan_by_cwd_pid"
sleep 0.5
run_hook "$session_id-2" false
check "a stopped server is not reported" output_lacks "PID $orphan_by_arg_pid:"

echo ""
echo "Failed: $failures"
[ "$failures" -eq 0 ]
