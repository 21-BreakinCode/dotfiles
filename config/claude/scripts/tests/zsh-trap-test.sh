#!/usr/bin/env bash
# The zsh traps of Claude's Bash calls: the setopt line of settings.base.json, and zsh-trap-guard.sh.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
guard="$repo_root/config/claude/scripts/zsh-trap-guard.sh"
settings="$repo_root/config/claude/settings.base.json"
passed=0 failed=0
check() { if [[ "$2" == "$3" ]]; then passed=$((passed + 1)); else failed=$((failed + 1)); printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi; }

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
env_file="$work_dir/env.sh"
setopt_hook="$(jq -r '.hooks.SessionStart[].hooks[].command | select(contains("setopt"))' "$settings")"
check "settings hold one setopt hook" 1 "$(grep -c setopt <<<"$setopt_hook")"
CLAUDE_ENV_FILE="$env_file" bash -c "$setopt_hook"

# Claude Code runs the env file and then the command in one shell.
in_zsh() { zsh -fc "[ -z \"$1\" ] || source \"$1\"; eval \"\$0\"" "$2" 2>&1 || true; }
split='list="a b"; set -- $list; echo $#'
check "trap shows: no word split" 1 "$(in_zsh "" "$split")"
check "fixed: word split" 2 "$(in_zsh "$env_file" "$split")"
check "trap shows: echo =====" "yes" "$([[ "$(in_zsh "" "echo =====")" == *"not found"* ]] && echo yes)"
check "fixed: echo =====" "=====" "$(in_zsh "$env_file" "echo =====")"
check "trap shows: a glob with no match" "yes" "$([[ "$(in_zsh "" "echo /nope/*.zz")" == *"no matches"* ]] && echo yes)"
check "fixed: a glob with no match" "/nope/*.zz" "$(in_zsh "$env_file" "echo /nope/*.zz")"
check "the env file does nothing in bash" "ok" "$(bash -c "set -e; source '$env_file'; echo ok" 2>&1)"
check "with no CLAUDE_ENV_FILE the hook exits 0" 0 "$(env -u CLAUDE_ENV_FILE bash -c "$setopt_hook" >/dev/null 2>&1; echo $?)"
check "the guard is a Bash PreToolUse hook" 1 "$(jq '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.command | endswith("zsh-trap-guard.sh"))] | length' "$settings")"
check "the context window stays 800000" 800000 "$(jq .autoCompactWindow "$settings")"

decide() {  # <command> [<shell>]
  jq -n --arg command "$1" '{tool_name: "Bash", tool_input: {command: $command}}' \
    | env -u CLAUDE_CODE_SHELL SHELL="${2:-/bin/zsh}" bash "$guard" | jq -r '.hookSpecificOutput.permissionDecision // empty'
}
denies() { check "denies: $1" deny "$(decide "$1")"; }
allows() { check "allows: $1" "" "$(decide "$1")"; }
denies 'git show $C:catalog/x.json'
denies 'git show "$ref:src/app.py"'
denies 'false | cat; echo "${PIPESTATUS[0]}"'
denies 'echo $PIPESTATUS'
allows 'git show "${C}:catalog/x.json"'
allows 'echo "$file:t" "$file:r.png"'
allows 'curl "http://$HOST:8080/a"'
allows 'export PATH="$HOME/bin:$PATH"'
allows "grep -n '\$C:catalog' notes.md"
allows $'cat > run.sh <<\'EOF\'\necho "${PIPESTATUS[0]}" "$C:catalog"\nEOF'
allows "bash -c 'false | true; echo \"\${PIPESTATUS[0]}\"'"
allows 'echo "${pipestatus[1]}"'
allows 'ls'
# zsh expands none of these: an escaped dollar and a comment.
allows 'ssh h "export PATH=\$PATH:sbin"'
allows 'echo "\$x:abc"'
denies $'cat <<EOF\n# $ref:catalog\nEOF'
denies $'cat <<EOF\nit\'s $ref:catalog, it\'s\nEOF'
allows $'cat <<EOF\n# \\$ref:catalog\nEOF'
denies $'cat <<END-X\n# $ref:catalog\nEND-X'
allows $'cat <<EOF # $ref:catalog\nplain\nEOF'
allows $'cat <<EOF; echo \'$ref:catalog\'\nplain\nEOF'
unterminated="$(printf '<<a %.0s' $(seq 1 300)) \$ref:catalog $(printf '\n%.0s' $(seq 1 3000))x"
started=$SECONDS; decide "$unterminated" >/dev/null
check "a long text with no heredoc end answers in under 15 s" yes "$([ $((SECONDS - started)) -lt 15 ] && echo yes || echo no)"
allows 'ls # $ref:catalog'
denies 'echo "it'"'"'s # $ref:catalog"'
denies 'ls # a note
git show $ref:catalog'
check "a bash user is never stopped" "" "$(decide 'echo $PIPESTATUS' /bin/bash)"
check "the refusal names the fix" "yes" "$(jq -n '{tool_name: "Bash", tool_input: {command: "git show $C:catalog"}}' | env -u CLAUDE_CODE_SHELL SHELL=/bin/zsh bash "$guard" | grep -qF '${C}:' && echo yes)"
check "broken input fails open" 0 "$(printf 'PIPESTATUS {' | SHELL=/bin/zsh bash "$guard" >/dev/null 2>&1; echo $?)"

echo "passed: $passed failed: $failed"
[[ "$failed" == 0 ]]
