# Sourced by .zshrc — defines pushdot/pulldot for the public dotfiles repo.
# Repo is the source of truth; ~/.zshrc etc. are symlinks into it, so editing
# them directly is already "in" git — pushdot just commits and ships it.

DOTFILES_REPO="$HOME/Projects/breakincode/dotfiles"

# The Appier Claude config lives in a private work repo, never in this public one.
# Its links.sh records and restores the links into ~/.claude and the Appier projects.
# pushdot and pulldot call this function first. Claude Code's shell snapshot keeps
# functions but drops plain variables, so top-level variables are empty in `!pulldot`.
set_appier_config_vars() {
  APPIER_CONFIG_DIR="$HOME/Projects/Appier/william-hung-appier/claude-appier-config"
  APPIER_CONFIG_URL="https://github.com/william-hung-appier/claude-appier-config.git"
  APPIER_GH_ACCOUNT="william-hung-appier"
}

# git with the work account's token, the same way pushdot uses 21-BreakinCode's.
appier_git_with_work_token() {
  git -c credential.helper= \
      -c credential.helper="!f() { echo username=x-access-token; echo \"password=\$(gh auth token -u $APPIER_GH_ACCOUNT)\"; }; f" \
      "$@"
}

# Pull the Appier config and keep live edits. Stop when they conflict with the remote,
# so a file with conflict markers never reaches the projects or the next push.
appier_pull_keeping_edits() {
  if [[ -z "$(git -C "$APPIER_CONFIG_DIR" ls-files -u)" ]]; then
    appier_git_with_work_token -C "$APPIER_CONFIG_DIR" pull --rebase --autostash || return 1
  fi
  if [[ -n "$(git -C "$APPIER_CONFIG_DIR" ls-files -u)" ]]; then
    echo "  ! Your local edits conflict with the remote in $APPIER_CONFIG_DIR."
    echo "    Fix the conflict markers, then run: git -C $APPIER_CONFIG_DIR reset && git -C $APPIER_CONFIG_DIR stash drop"
    return 1
  fi
}

pushdot() {
  set_appier_config_vars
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
    appier_pull_keeping_edits || return 1
    ./links.sh scan || return 1
    git add -A
    git diff --cached --quiet || git commit -m "sync: $(date +%F)" || return 1
    appier_git_with_work_token push
  ) || return $?
  return $dotfiles_status
}

pulldot() {
  set_appier_config_vars
  (
    cd "${DOTFILES_REPO:-$HOME/Projects/breakincode/dotfiles}" || return 1
    git pull && ./bootstrap.sh
  ) || return 1
  echo "Removed tools: read ${DOTFILES_REPO:-$HOME/Projects/breakincode/dotfiles}/docs/removed-tools.md and delete what this Mac still has."

  local answer
  printf 'Also sync Appier Claude config? [Y/n] '
  read -r answer
  [[ "$answer" == [nN]* ]] && return 0
  if ! gh auth token -u "$APPIER_GH_ACCOUNT" >/dev/null 2>&1; then
    echo "  ! gh is not logged in as $APPIER_GH_ACCOUNT. Run 'gh auth login', then pulldot again."
    return 1
  fi
  if [[ -d "$APPIER_CONFIG_DIR/.git" ]]; then
    appier_pull_keeping_edits || return 1
  else
    appier_git_with_work_token clone "$APPIER_CONFIG_URL" "$APPIER_CONFIG_DIR" || return 1
  fi
  "$APPIER_CONFIG_DIR/links.sh" apply || return 1
  # links.sh linked the work skills; sync links the personal skills from dotfiles and keeps those external links.
  if command -v skillshare >/dev/null; then skillshare sync -g --no-tui; fi
}

# Merge this Mac's packages into config/Brewfile. Entries other Macs added stay, so a Mac
# that lacks an app never removes it. To stop syncing a package, delete its line by hand.
# Dumped entries win on the same type and name. `go "cmd/..."` lines are mise's own go
# binaries, not packages. Taps sort first, because formulae need their tap installed.
merge_installed_packages_into_brewfile() {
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
    merge_installed_packages_into_brewfile || return 1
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
