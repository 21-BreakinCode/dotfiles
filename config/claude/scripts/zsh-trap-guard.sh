#!/usr/bin/env bash
set -Eeuo pipefail
# Fail open: the guard never blocks work because of its own error.
trap 'exit 0' ERR

# Usage: zsh-trap-guard.sh  (Claude Code PreToolUse JSON of a Bash call on stdin)
# zsh changes two things that bash users write without a thought, and no zsh option turns them off:
#   "$ref:catalog"   zsh reads :c as a modifier, so the text turns into "refatalog"
#   ${PIPESTATUS[0]} is empty in zsh
# The other traps are off through setopt in the SessionStart hook of settings.base.json.
[[ "${CLAUDE_CODE_SHELL:-${SHELL:-}}" == *zsh ]] || exit 0
input="$(cat)"

# The modifier letters of zsh, with a word character after them. "$file:t" and "$file:r.png" are wanted modifiers.
modifier_trap='\$[A-Za-z_][A-Za-z0-9_]*:[acehlqrstuAPQ][A-Za-z0-9_/-]'
# Most calls hold neither, so they start no other program.
[[ "$input" =~ $modifier_trap || "$input" == *PIPESTATUS* ]] || exit 0

# Text that zsh does not expand is no trap: '...', a comment, an escaped dollar, a heredoc with a quoted delimiter, and what
# bash -c or a bash heredoc runs. In a heredoc with a bare delimiter, zsh expands also a # line and quoted text,
# so its body is read apart. The alarm ends a text that takes too long, and the guard then fails open.
expanded_text="$(jq -r 'select(.tool_name == "Bash") | .tool_input.command // empty' <<<"$input" | perl -0777 -pe '
  BEGIN { alarm 10 }
  s/<<-?\s*(["\x27])(\w+)\1.*?\n\s*\2(?=\n|\z)//gs;
  s/\b(?:ba)?sh\s+(?:-\S+\s+)*-\w*c\s+(?:"(?:[^"\\]|\\.)*"|\x27[^\x27]*\x27)//gs;
  my @bodies; s/(?<!<)<<-?[ \t]*(\w[\w-]*)([^\n]*)\n((?:(?![ \t]*\1(?:\n|\z))[^\n]*\n)*)[ \t]*\1(?=\n|\z)/push @bodies, $3; "$2\n"/ge;
  s/("(?:[^"\\]|\\.)*")|\x27[^\x27]*\x27|\\.|(?<!\S)#[^\n]*/($1 \/\/ "") =~ s{\\.}{}gsr/gse;
  $_ .= "\n" . join("", @bodies) =~ s{\\.}{}gsr;')"

deny() {
  jq -n --arg reason "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}
if [[ "$expanded_text" =~ $modifier_trap ]]; then
  found="${BASH_REMATCH[0]}"
  name="${found#\$}"; name="${name%%:*}"
  deny "zsh-trap-guard: zsh reads \"$found\" as a modifier and changes the value. Write \"\${$name}:...\" and run it again."
fi
if [[ "$expanded_text" =~ \$\{?PIPESTATUS ]]; then
  deny "zsh-trap-guard: PIPESTATUS is empty in zsh. Use \${pipestatus[1]} (it starts at 1), or put the lines in a bash script file."
fi
