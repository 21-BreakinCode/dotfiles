#!/usr/bin/env bash
set -Eeuo pipefail
# Fail open: the guard never blocks work because of its own error.
trap 'exit 0' ERR

# Usage: worktree-guard.sh prompt|tool  (Claude Code hook JSON on stdin)
CACHE_DIR="${WT_CACHE:-$HOME/.cache/wt}"
mode="${1:-}"
input="$(cat)"
# Every Bash rule needs the word git, so most Bash calls end here, before any jq starts.
# JSON escapes the quotes inside a string, so a bare "Bash" is only ever the tool name.
[[ "$mode" == tool && "$input" == *'"Bash"'* && "$input" != *git* ]] && exit 0

FIELD_SEPARATOR=$'\037'
# Input that is not JSON gives no fields, so cwd stays empty and the guard exits. read returns 1 at the end of its input.
# The command is last, so a separator inside it cannot cut it short.
IFS="$FIELD_SEPARATOR" read -r -d '' cwd session_id tool_name target_path prompt command < <(
  jq -j '[.cwd, .session_id, .tool_name, (.tool_input.file_path // .tool_input.notebook_path), .prompt, .tool_input.command]
    | map(. // "" | tostring) | join("\u001f")' <<<"$input" 2>/dev/null
) || true
[[ -n "$cwd" ]] || exit 0
override_file="$CACHE_DIR/override-$session_id"
shown_file="$CACHE_DIR/shown-$session_id"

# Sets repo_main, repo_name, is_linked_worktree, is_protected, default_branch. Returns 1 outside a git repo.
load_repo_state() {
  local git_dir common_dir branch
  { read -r git_dir; read -r common_dir; } < <(git -C "$cwd" rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null) || return 1
  [[ -n "$common_dir" ]] || return 1
  repo_main="${common_dir%/.git}"
  repo_name="$(basename "$repo_main")"
  is_protected=false
  is_linked_worktree=false
  [[ "$git_dir" == "$common_dir" ]] || { is_linked_worktree=true; return 0; }
  default_branch="$(find_default_branch)"
  branch="$(git -C "$cwd" symbolic-ref --short -q HEAD)" || return 0
  [[ "$branch" == "$default_branch" ]] && is_protected=true
  return 0
}

find_default_branch() {
  local origin_head configured
  if origin_head="$(git -C "$cwd" symbolic-ref --short -q refs/remotes/origin/HEAD)"; then echo "${origin_head#origin/}"; return; fi
  if configured="$(git -C "$cwd" config init.defaultBranch)"; then echo "$configured"; return; fi
  if git -C "$cwd" show-ref --verify --quiet refs/heads/main; then echo main; return; fi
  echo master
}

# Prints target as an absolute path with symlinks resolved in its existing parent folder.
canonical_path() {
  local target="$1" parent
  [[ "$target" == /* ]] || target="$cwd/$target"
  parent="$(cd "$(dirname "$target")" 2>/dev/null && pwd -P)" || { echo "$target"; return; }
  echo "$parent/$(basename "$target")"
}

# Prints the folder that the first git command matching $1 acts on: its -C path, resolved against cwd, or cwd.
# shortcut: a -C path with $ or ` keeps cwd, because only the shell can expand it; parse assignments if that bites.
git_target_dir() {
  local dir
  dir="$(grep -Eo "$1" <<<"$command" | head -1 | sed -nE 's/.*git[[:space:]]+-C[[:space:]]+([^[:space:]]+).*/\1/p')"
  dir="${dir//\"/}"; dir="${dir//\'/}"
  [[ -n "$dir" && "$dir" != *[\$\`]* ]] || { echo "$cwd"; return; }
  [[ "$dir" == "~" || "$dir" == "~/"* ]] && dir="$HOME${dir:1}"
  [[ "$dir" == /* ]] || dir="$cwd/$dir"
  echo "$dir"
}

# True when the command is one plain `git commit -m '<message>'` and the index only adds files under the folder
# that the repo opted in with `git config wt.commitOnMainPaths <folder>`. A chained command, a flag such as -a,
# or a pathspec could commit files that this check does not see, so the whole command must match.
adds_only_opted_in_files() {
  local allowed_folder staged_changes
  local plain_commit="^git([[:space:]]+-C[[:space:]]+[^][:space:];&|<>()\$\`]+)?[[:space:]]+commit([[:space:]]+-q)?[[:space:]]+-m[[:space:]]+'[^']*'[[:space:]]*\$"
  [[ "$command" =~ $plain_commit ]] || return 1
  allowed_folder="$(git -C "$cwd" config wt.commitOnMainPaths)" || return 1
  [[ -n "$allowed_folder" ]] || return 1
  staged_changes="$(git -C "$cwd" diff --cached --no-renames --name-status)" || return 1
  [[ -n "$staged_changes" ]] || return 1
  awk -F'\t' -v folder="${allowed_folder%/}/" '$1 != "A" || index($2, folder) != 1 { bad = 1 } END { exit bad }' <<<"$staged_changes"
}

deny() {
  jq -nc --arg reason "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
}

# Prints the pending-prune text for worktrees not yet shown in this session, and records them as shown.
pending_hint() {
  local pending_file="$CACHE_DIR/pending/$repo_name.json" unshown shown_so_far=/dev/null
  [[ -f "$pending_file" ]] || return 0
  [[ -f "$shown_file" ]] && shown_so_far="$shown_file"
  unshown="$(jq -c --rawfile shown "$shown_so_far" '[.[] | select(.path as $p | ($shown | split("\n") | index($p)) == null)]' "$pending_file")"
  [[ "$unshown" != "[]" ]] || return 0
  mkdir -p "$CACHE_DIR"
  jq -r '.[].path' <<<"$unshown" >>"$shown_file"
  echo "Merged worktrees hold git-ignored files, so removal waits for the person's decision:"
  jq -r '.[] | "- \(.path) (branch \(.branch)), ignored: \(.ignored | join(", "))"' <<<"$unshown"
  echo "Before any other work, ask the person with AskUserQuestion whether to remove each one. On yes, run \`wt prune --confirm <path>\`. On no, run \`wt prune --keep <path>\`."
}

run_prompt_mode() {
  local context
  load_repo_state || exit 0
  context="$(pending_hint)"
  if [[ "$is_protected" == true ]]; then
    if grep -Eq '(^|[[:space:]])!main([[:space:]]|$)' <<<"$prompt"; then
      mkdir -p "$CACHE_DIR"; touch "$override_file"
      context+="${context:+$'\n'}Override active for this session: edits on $default_branch in the main checkout are allowed."
    elif [[ ! -e "$override_file" ]]; then
      context+="${context:+$'\n'}You are on $default_branch in the main checkout of $repo_name. Before you edit files for this request, call EnterWorktree with name \`<type>/<slug>\` (type from feat, fix, refactor, docs, test, chore, perf, ci). For questions that change no files, do not call it."
    fi
  fi
  [[ -n "$context" ]] || exit 0
  jq -nc --arg context "$context" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$context}}'
}

run_tool_mode() {
  local target
  local worktree_shape='(^|[;&|[:space:]])git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?worktree[[:space:]]+(add|remove)'
  local new_branch_shape='(^|[;&|[:space:]])git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?(checkout[[:space:]]+-[bB]|switch[[:space:]]+(-[cC]|--create|--force-create))([[:space:]]|$)'
  local commit_shape='(^|[;&|[:space:]])git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?commit'
  case "$tool_name" in
    Bash)
      if grep -Eq "$worktree_shape" <<<"$command"; then
        deny "Use \`wt new <branch>\` or EnterWorktree to create, ExitWorktree (action remove) for this session's worktree, \`wt prune\` for merged ones, or ask the person."
        return
      fi
      if grep -Eq "$new_branch_shape" <<<"$command"; then
        cwd="$(git_target_dir "$new_branch_shape")"
        load_repo_state || return 0
        [[ "$is_linked_worktree" == true ]] || return 0
        deny "One worktree holds one branch: a branch made here has no wtBase, so \`wt prune\` never removes it. Start the new branch with \`wt new <branch>\` or EnterWorktree."
        return
      fi
      grep -Eq "$commit_shape" <<<"$command" || return 0
      cwd="$(git_target_dir "$commit_shape")"
      load_repo_state || return 0
      [[ "$is_protected" == true && ! -e "$override_file" ]] || return 0
      if adds_only_opted_in_files; then return 0; fi
      deny "You are on $default_branch in the main checkout of $repo_name. Call EnterWorktree first, then commit there. To work here anyway, the person can say \"!main\"." ;;
    Edit|Write|MultiEdit|NotebookEdit)
      load_repo_state || return 0
      target="$(canonical_path "$target_path")"
      [[ "$is_protected" == true && ! -e "$override_file" && "$target" == "$repo_main/"* ]] || return 0
      deny "You are on $default_branch in the main checkout of $repo_name. Call EnterWorktree first, then edit there. To work here anyway, the person can say \"!main\"." ;;
  esac
}

case "$mode" in
  prompt) run_prompt_mode ;;
  tool) run_tool_mode ;;
esac
