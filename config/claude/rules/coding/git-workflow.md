# Git Workflow

## Commit Message Format

```
<type>: <description>

<optional body>
```

Types: feat, fix, refactor, docs, test, chore, perf, ci

## NOT allow to do WITHOUT asking user approval

1. creating PR from local
2. merging using `gh` cli to merge github pull request

## Merging

when using gh cli to merge ALWAYS use `gh pr merge $NUM --merge` merge action. do NOT use squash

## Pull Request Workflow

When creating PRs:

1. Analyze full commit history (not just latest commit)
2. Use `git diff [base-branch]...HEAD` to see all changes
3. Draft comprehensive PR summary
4. Include test plan with TODOs
5. Push with `-u` flag if new branch

## Worktrees

Create and remove git worktrees only with `wt` (`wt new <branch>`, `wt prune`), never with `git worktree add`.

One worktree holds one branch. Start each new branch with `wt new <branch>` or EnterWorktree, not `git checkout -b` inside a worktree. `scripts/worktree-guard.sh` enforces both.
