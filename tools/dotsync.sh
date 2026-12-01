# Sourced by .zshrc — defines pushdot/pulldot for the public dotfiles repo.
# Repo is the source of truth; ~/.zshrc etc. are symlinks into it, so editing
# them directly is already "in" git — pushdot just commits and ships it.

DOTFILES_REPO="$HOME/Projects/breakincode/dotfiles"

# The Appier Claude config lives in a private work repo, never in this public one.
# Its links.sh records and restores the links into ~/.claude and the Appier projects.
APPIER_CONFIG_DIR="$HOME/Projects/Appier/william-hung-appier/claude-appier-config"
APPIER_CONFIG_URL="https://github.com/william-hung-appier/claude-appier-config.git"
APPIER_GH_ACCOUNT="william-hung-appier"

# git with the work account's token, the same way pushdot uses 21-BreakinCode's.
_appier_git() {
  git -c credential.helper= \
      -c credential.helper="!f() { echo username=x-access-token; echo \"password=\$(gh auth token -u $APPIER_GH_ACCOUNT)\"; }; f" \
      "$@"
}

# Pull the Appier config and keep live edits. Stop when they conflict with the remote,
# so a file with conflict markers never reaches the projects or the next push.
_appier_pull() {
  if [[ -z "$(git -C "$APPIER_CONFIG_DIR" ls-files -u)" ]]; then
    _appier_git -C "$APPIER_CONFIG_DIR" pull --rebase --autostash || return 1
  fi
  if [[ -n "$(git -C "$APPIER_CONFIG_DIR" ls-files -u)" ]]; then
    echo "  ! Your local edits conflict with the remote in $APPIER_CONFIG_DIR."
    echo "    Fix the conflict markers, then run: git -C $APPIER_CONFIG_DIR reset && git -C $APPIER_CONFIG_DIR stash drop"
    return 1
  fi
}

# answer-me-with-html comes from our fork: upstream plus the word-level diff patch (upstream issue
# QingYunA/answer-me-with-html#475). pulldot merges upstream into the fork before claude-sync installs it.
# Once #475 ships upstream, delete this block and point claude-sync.sh back at QingYunA/answer-me-with-html.
AMHTML_FORK_DIR="$HOME/Projects/breakincode/answer-me-with-html"
AMHTML_FORK_URL="https://github.com/21-BreakinCode/answer-me-with-html.git"
AMHTML_UPSTREAM_URL="https://github.com/QingYunA/answer-me-with-html.git"
AMHTML_BUNDLE="skills/answer-me-with-html/scripts/am.mjs"

_breakincode_git() {
  git -c credential.helper= \
      -c credential.helper='!f() { echo username=x-access-token; echo "password=$(gh auth token -u 21-BreakinCode)"; }; f' \
      "$@"
}

_amhtml_fix_prompt() {
  echo "  ! answer-me-with-html fork: $1. pulldot stopped before bootstrap."
  echo "    Paste this into Claude Code, then run pulldot again:"
  cat <<EOF
    ----
    In $AMHTML_FORK_DIR (branch main), merge upstream/main ($AMHTML_UPSTREAM_URL) into our fork.
    Why the fork exists: it is upstream plus our word-level diff patch for \`\`\`diff blocks (src/word-diff.js,
    src/diff.js, src/code.js, src/themes/diff.css, and Copy reading data-copy in src/runtime/page.js).
    Upstream issue: QingYunA/answer-me-with-html#475.
    Keep every upstream change and keep the patch working. $AMHTML_BUNDLE is generated: never merge it
    by hand, run npm run build. Run npm test, commit, and push to origin main as 21-BreakinCode.
    If #475 already shipped upstream, drop the fork instead: remove the AMHTML block in tools/dotsync.sh
    and point config/claude/scripts/claude-sync.sh back at QingYunA/answer-me-with-html.
    ----
EOF
}

# Merge upstream into the fork, rebuild the bundle, test the patch, push. Returns 1 with a fix prompt on any failure.
_amhtml_fork_sync() {
  if [[ ! -d "$AMHTML_FORK_DIR/.git" ]]; then
    _breakincode_git clone -q "$AMHTML_FORK_URL" "$AMHTML_FORK_DIR" || return 1
    git -C "$AMHTML_FORK_DIR" remote add upstream "$AMHTML_UPSTREAM_URL" || return 1
  fi
  (
    cd "$AMHTML_FORK_DIR" || return 1
    if [[ -n "$(git status --porcelain)" ]]; then
      _amhtml_fix_prompt "$AMHTML_FORK_DIR has uncommitted changes"
      return 1
    fi
    git switch -q main && _breakincode_git pull -q --ff-only origin main && git fetch -q upstream || {
      _amhtml_fix_prompt "could not update main from the fork or fetch upstream"
      return 1
    }
    if git merge-base --is-ancestor upstream/main HEAD; then
      echo "answer-me-with-html fork: up to date with upstream."
      return 0
    fi
    echo "answer-me-with-html fork: merging upstream..."
    if ! git merge -q --no-edit upstream/main; then
      # The bundle always conflicts; take upstream's copy and rebuild it below.
      git checkout -q --theirs "$AMHTML_BUNDLE" 2>/dev/null && git add "$AMHTML_BUNDLE"
      local conflicted
      conflicted="$(git diff --name-only --diff-filter=U)"
      if [[ -n "$conflicted" ]]; then
        git merge --abort
        _amhtml_fix_prompt "merge conflict in ${conflicted//$'\n'/, }"
        return 1
      fi
      git commit -q --no-edit || return 1
    fi
    if ! { npm ci --silent && npm run build --silent && node --test test/diff.test.js test/code.test.js >/dev/null; }; then
      git reset -q --hard ORIG_HEAD
      _amhtml_fix_prompt "the build or the diff tests failed after the merge"
      return 1
    fi
    git add "$AMHTML_BUNDLE"
    git diff --cached --quiet || git commit -q -m "build: rebuild am.mjs after upstream merge"
    _breakincode_git push -q origin main
  )
}

pushdot() {
  local dotfiles_status=0
  (
    cd "${DOTFILES_REPO:-$HOME/Projects/breakincode/dotfiles}" || return 1
    ./tools/gen-file-map.sh
    git add -A
    git commit -m "sync: $(date +%F)" || echo "Nothing to commit."

    # This repo lives under the 21-BreakinCode gh account, which may not be
    # the active one. `gh auth token -u` fetches its token directly, so the
    # push authenticates correctly without switching any account state.
    git -c credential.helper= \
        -c credential.helper='!f() { echo username=x-access-token; echo "password=$(gh auth token -u 21-BreakinCode)"; }; f' \
        push
  ) || dotfiles_status=$?

  [[ -d "$APPIER_CONFIG_DIR/.git" ]] || return $dotfiles_status
  echo "Appier Claude config:"
  (
    cd "$APPIER_CONFIG_DIR" || return 1
    _appier_pull || return 1
    ./links.sh scan || return 1
    git add -A
    git diff --cached --quiet || git commit -m "sync: $(date +%F)" || return 1
    _appier_git push
  ) || return $?
  return $dotfiles_status
}

pulldot() {
  (
    cd "${DOTFILES_REPO:-$HOME/Projects/breakincode/dotfiles}" || return 1
    git pull && _amhtml_fork_sync && ./bootstrap.sh
  ) || return 1

  local answer
  printf 'Also sync Appier Claude config? [Y/n] '
  read -r answer
  [[ "$answer" == [nN]* ]] && return 0
  if ! gh auth token -u "$APPIER_GH_ACCOUNT" >/dev/null 2>&1; then
    echo "  ! gh is not logged in as $APPIER_GH_ACCOUNT. Run 'gh auth login', then pulldot again."
    return 1
  fi
  if [[ -d "$APPIER_CONFIG_DIR/.git" ]]; then
    _appier_pull || return 1
  else
    _appier_git clone "$APPIER_CONFIG_URL" "$APPIER_CONFIG_DIR" || return 1
  fi
  "$APPIER_CONFIG_DIR/links.sh" apply || return 1
  # links.sh linked the skillshare skills folder; sync puts each skill into ~/.claude/skills and ~/.agents/skills.
  if command -v skillshare >/dev/null; then skillshare sync -g --no-tui; fi
}

# Merge this Mac's packages into config/Brewfile. Entries other Macs added stay, so a Mac
# that lacks an app never removes it. To stop syncing a package, delete its line by hand.
# Dumped entries win on the same type and name. `go "cmd/..."` lines are mise's own go
# binaries, not packages. Taps sort first, because formulae need their tap installed.
_merge_brewfile() {
  local dumped_brewfile merged_brewfile
  dumped_brewfile="$(mktemp)" merged_brewfile="$(mktemp)"
  brew bundle dump --file="$dumped_brewfile" --force --no-describe \
    --mas --vscode --go --cargo --uv --npm || return 1
  awk '
    /^[[:space:]]*(#|$)/ || /^go "cmd\// { next }
    { match($0, /"[^"]*"/); key = $1 " " substr($0, RSTART, RLENGTH) }
    !(key in entry) { entry[key] = $0; type[key] = $1 }
    END {
      split("tap brew cask mas vscode go cargo uv npm", type_order, " ")
      for (i in type_order) rank[type_order[i]] = i
      for (key in entry) printf "%d\t%s\t%s\n", (type[key] in rank ? rank[type[key]] : 99), key, entry[key]
    }' "$dumped_brewfile" config/Brewfile \
    | LC_ALL=C sort -t $'\t' -k1,1n -k2,2 | cut -f3- > "$merged_brewfile"
  mv "$merged_brewfile" config/Brewfile
  rm -f "$dumped_brewfile"
}

pushbrewfile() {
  (
    cd "${DOTFILES_REPO:-$HOME/Projects/breakincode/dotfiles}" || return 1
    _merge_brewfile || return 1
    git add -A
    git commit -m "sync: Brewfile $(date +%F)" || echo "Nothing to commit."

    git -c credential.helper= \
        -c credential.helper='!f() { echo username=x-access-token; echo "password=$(gh auth token -u 21-BreakinCode)"; }; f' \
        push
  )
}

pullbrewfile() {
  (
    cd "${DOTFILES_REPO:-$HOME/Projects/breakincode/dotfiles}" || return 1
    git pull || return 1
    # Run mise even when one Brewfile entry fails, such as a Mac App Store app before sign-in.
    brew bundle install --file=config/Brewfile
    local brew_status=$?
    mise install || return 1
    return $brew_status
  )
}
