#!/usr/bin/env bash
set -euo pipefail

# ── Plugin Registry ──────────────────────────────────────────────
# Edit these arrays to add/remove plugins.

MARKETPLACES=(
	"anthropics/claude-plugins-official"
	"21-BreakinCode/cc-plugins"
	# language
	"AminBlg/SimpleEnglish"
	# diagram
	"cathrynlavery/diagram-design"
	# html answers
	"QingYunA/answer-me-with-html"
	# review inbox: wStack asks its task questions there
	"backnotprop/plannotator"
)

PLUGINS=(
	# official
	"code-simplifier@claude-plugins-official"
	"hookify@claude-plugins-official"
	"pr-review-toolkit@claude-plugins-official"
	"context7@claude-plugins-official"
	"claude-code-setup@claude-plugins-official"
	"superpowers@claude-plugins-official"
	# official: lsp
	"typescript-lsp@claude-plugins-official"
	"pyright-lsp@claude-plugins-official"
	"gopls-lsp@claude-plugins-official"
	# official: superpowers
	# workflow (21-BreakinCode)
	"autoresearch@21-cc-plugins"
	"clean-code-naming@21-cc-plugins"
	"code-reviewer@21-cc-plugins"
	"obsidian-kit@21-cc-plugins"
	# language
	"simple-english@simple-english"
	# diagram
	"diagram-design@diagram-design"
	# html answers
	"answer-me-with-html@answer-me-with-html"
	# task workflow, with the settings band (needs answer-me-with-html, listed above)
	"wstack@21-cc-plugins"
	# review inbox for wStack asks (needs the plannotator program, see check_plannotator_cli)
	"plannotator@plannotator"
	"plannotator-run@plannotator"
)

# Marketplaces whose source repo changed under the same name (name|repo).
# A Mac that registered another repo gets it removed, so 'marketplace add' registers this one.
FORKED_MARKETPLACES=(
	"answer-me-with-html|QingYunA/answer-me-with-html" # the 21-BreakinCode fork is retired
)

# Plugins that moved to another marketplace (old key|new key). A sync copies each one's
# settings (pluginConfigs) to the new key, then removes the retired marketplaces below,
# which also uninstalls the old copies. The install pass then installs the new keys.
MOVED_PLUGINS=(
	"autoresearch@21-breakincode|autoresearch@21-cc-plugins"
	"code-reviewer@21-breakincode|code-reviewer@21-cc-plugins"
	"obsidian-kit@21-breakincode|obsidian-kit@21-cc-plugins"
	"wstack@wstack|wstack@21-cc-plugins"
)
RETIRED_MARKETPLACES=(
	"21-breakincode" # renamed to 21-cc-plugins
	"wstack"         # wStack is listed in 21-cc-plugins
	"alexgreensh-token-optimizer" # dropped from MARKETPLACES in bbc1666 (2026-09-28)
	"ponytail"                    # dropped from MARKETPLACES and PLUGINS (2026-12-20)
)

# Kept off at user scope on every sync, still installed. The @synced keys are the
# claude.ai copies of plugins that PLUGINS installs from a marketplace. The official
# plugins had no use in 30 days and add their agent and skill listings to every call.
# hookify starts Python before and after every tool call, so a project with hookify rules turns it on
# in its own .claude/settings.json.
USER_SCOPE_OFF_PLUGINS=(
	"diagram-design@synced"
	"simple-english@synced"
	"pr-review-toolkit@claude-plugins-official"
	"code-simplifier@claude-plugins-official"
	"claude-code-setup@claude-plugins-official"
	"context7@claude-plugins-official"
	"hookify@claude-plugins-official"
)

# Optional marketplaces — prompted at install/reinstall time.
# To skip the prompt non-interactively, set env vars to `y` or `n`, e.g.
#   CLAUDE_SYNC_APPIER_CC_PLUGINS=y claude-sync install
OPTIONAL_MARKETPLACES=(
	# key|github-repo|plugins (space-separated)
	"appier-cc-plugins|william-hung-appier/appier-cc-plugins|cs-jira@appier-cc-plugins cs-qa@appier-cc-plugins cs-ops@appier-cc-plugins"
	"cs-ads-insight|william-hung-appier/cs-ads-insight|cs-ads-insight@cs-ads-insight"
)

# ── Paths ────────────────────────────────────────────────────────

CLAUDE_DIR="${HOME}/.claude"
INSTALLED_JSON="${CLAUDE_DIR}/plugins/installed_plugins.json"
MARKETPLACES_DIR="${CLAUDE_DIR}/plugins/marketplaces"
MARKETPLACE_PULL_TIMEOUT_SECONDS=30
LOCAL_PLUGINS_DIR="${CLAUDE_DIR}/plugins/local"
UNSYNCED_OPTIONAL_PLUGINS=""
SYNCED_LISTS_HASH_FILE="${CLAUDE_DIR}/plugins/.claude-sync-lists.sha256"

# ── Helpers ──────────────────────────────────────────────────────

get_installed_sha() {
	local plugin_key="$1"
	if [[ ! -f "$INSTALLED_JSON" ]]; then
		echo ""
		return
	fi
	if command -v jq &>/dev/null; then
		jq -r ".plugins[\"${plugin_key}\"][0].gitCommitSha // empty" "$INSTALLED_JSON" 2>/dev/null || echo ""
	else
		echo ""
	fi
}

get_installed_version() {
	jq -r ".plugins[\"$1\"][0].version // empty" "$INSTALLED_JSON" 2>/dev/null || echo ""
}

# The version a fresh install would get. Comparing it with the installed version means a
# plugin reinstalls only when it changed; the marketplace repo HEAD moves on any commit to
# any plugin in a monorepo, so comparing HEADs reinstalled nearly every plugin each run.
# Order: marketplace.json version, then the plugin's plugin.json version, then the pinned
# source sha (url sources), then the marketplace's 12-char HEAD, which is the version
# Claude Code records for an unversioned plugin.
get_expected_version() {
	local plugin_key="$1"
	local plugin_name="${plugin_key%%@*}"
	local marketplace_dir="${MARKETPLACES_DIR}/${plugin_key##*@}"
	local manifest="${marketplace_dir}/.claude-plugin/marketplace.json"
	[[ -f "$manifest" ]] || { echo ""; return; }

	local entry version source_path
	entry=$(jq -c --arg name "$plugin_name" '.plugins[] | select(.name == $name)' "$manifest" 2>/dev/null)
	[[ -n "$entry" ]] || { echo ""; return; }

	version=$(jq -r '.version // empty' <<<"$entry")
	if [[ -z "$version" ]]; then
		source_path=$(jq -r 'if (.source | type) == "string" then .source else empty end' <<<"$entry")
		[[ -n "$source_path" ]] && version=$(jq -r '.version // empty' "${marketplace_dir}/${source_path}/.claude-plugin/plugin.json" 2>/dev/null)
	fi
	# The 21-cc-plugins hub keeps a snapshot of each plugin it lists from another repository.
	if [[ -z "$version" ]]; then
		version=$(jq -r '.version // empty' "${marketplace_dir}/external/${plugin_name}/.claude-plugin/plugin.json" 2>/dev/null)
	fi
	if [[ -z "$version" ]]; then
		version=$(jq -r 'if (.source | type) == "object" then (.source.sha // empty) else empty end' <<<"$entry")
		[[ -n "$version" ]] && { echo "sha:${version}"; return; }
	fi
	[[ -z "$version" && -d "${marketplace_dir}/.git" ]] && version=$(git -C "$marketplace_dir" rev-parse --short=12 HEAD 2>/dev/null)
	echo "$version"
}

prompt_optional() {
	# Per-item yes/no prompt; honors CLAUDE_SYNC_<KEY> env override
	# (key uppercased, hyphens → underscores). Returns 0 = yes, 1 = no.
	local key="$1"
	local label="${2:-marketplace}"
	local env_var="CLAUDE_SYNC_$(echo "$key" | tr '[:lower:]-' '[:upper:]_')"
	local override="${!env_var:-}"

	if [[ "$override" =~ ^[yY]$ ]]; then return 0; fi
	if [[ "$override" =~ ^[nN]$ ]]; then return 1; fi

	# No override — only prompt on a TTY; default to skip otherwise
	if [[ ! -t 0 ]]; then return 1; fi

	read -r -p "  Sync optional ${label} '${key}'? [y/N] " ans
	[[ "$ans" =~ ^[yY]$ ]]
}

use_forked_marketplaces() {
	local known="${CLAUDE_DIR}/plugins/known_marketplaces.json"
	for entry in "${FORKED_MARKETPLACES[@]}"; do
		local name="${entry%%|*}" repo="${entry#*|}" current
		current=$(jq -r --arg name "$name" '.[$name].source.repo // empty' "$known" 2>/dev/null || true)
		[[ -z "$current" || "$current" == "$repo" ]] && continue
		echo "  ~ marketplace ${name}: ${current} -> ${repo}"
		claude plugin marketplace remove "$name" 2>/dev/null || true
	done
}

copy_moved_plugin_settings() {
	local settings="${CLAUDE_DIR}/settings.json" entry old_key new_key updated
	[[ -f "$settings" ]] || return 0
	for entry in "${MOVED_PLUGINS[@]}"; do
		old_key="${entry%%|*}" new_key="${entry#*|}"
		jq -e --arg old "$old_key" --arg new "$new_key" \
			'(.pluginConfigs[$old] != null) and (.pluginConfigs[$new] == null)' "$settings" >/dev/null 2>&1 || continue
		updated=$(jq --arg old "$old_key" --arg new "$new_key" '.pluginConfigs[$new] = .pluginConfigs[$old]' "$settings") || return 1
		printf '%s\n' "$updated" >"${settings}.tmp" && mv "${settings}.tmp" "$settings"
		echo "  ~ settings of ${old_key} -> ${new_key}"
	done
}

remove_retired_marketplaces() {
	local known="${CLAUDE_DIR}/plugins/known_marketplaces.json" name
	copy_moved_plugin_settings
	for name in "${RETIRED_MARKETPLACES[@]}"; do
		# 'marketplace remove' keeps the downloaded copies, so delete them here.
		rm -rf "${CLAUDE_DIR}/plugins/cache/${name}"
		jq -e --arg name "$name" 'has($name)' "$known" >/dev/null 2>&1 || continue
		echo "  - marketplace ${name} (retired)"
		claude plugin marketplace remove "$name" 2>/dev/null || true
	done
}

disable_user_scope_off_plugins() {
	# Runs after every install or update pass, so a sync never turns these back on at user scope.
	for plugin in "${USER_SCOPE_OFF_PLUGINS[@]}"; do
		claude plugin disable "$plugin" --scope user 2>/dev/null || true
	done
}

# Like 'brew bundle cleanup': a user-scope plugin that no list in this file names is not
# wanted, so removing a line from PLUGINS removes the plugin on every computer at its next sync.
# Project and local installs are per-repo choices and stay.
cleanup_unlisted_plugins() {
	local wanted_plugins=("${PLUGINS[@]}" "${USER_SCOPE_OFF_PLUGINS[@]}") entry optional_plugins
	for entry in "${OPTIONAL_MARKETPLACES[@]}"; do
		read -r -a optional_plugins <<<"${entry##*|}"
		wanted_plugins+=("${optional_plugins[@]}")
	done

	local unlisted_plugins=() plugin_key
	while IFS= read -r plugin_key; do
		[[ "$plugin_key" == *@local ]] && continue
		# Not grep -q: it stops reading early, printf then fails, and pipefail calls a wanted plugin unlisted.
		printf '%s\n' "${wanted_plugins[@]}" | grep -xF "$plugin_key" >/dev/null && continue
		unlisted_plugins+=("$plugin_key")
	done < <(jq -r '.plugins | to_entries[] | select(any(.value[]; .scope == "user")) | .key' "$INSTALLED_JSON" 2>/dev/null)
	[[ ${#unlisted_plugins[@]} -eq 0 ]] && return

	echo "Installed at user scope but not listed in claude-sync.sh:"
	printf '  %s\n' "${unlisted_plugins[@]}"
	if [[ ! -t 0 ]]; then
		echo "  No terminal to ask, so cleanup skipped."
		return
	fi
	local answer
	read -r -p "  Uninstall them? [y/N] " answer
	[[ "$answer" =~ ^[yY]$ ]] || return
	for plugin_key in "${unlisted_plugins[@]}"; do
		if claude plugin uninstall "$plugin_key" --scope user &>/dev/null; then
			echo "  - ${plugin_key}"
		else
			echo "  ! could not uninstall ${plugin_key}"
		fi
	done
}

is_on_at_user_scope() {
	jq -e --arg key "$1" '.enabledPlugins[$key] == true' "${CLAUDE_DIR}/settings.json" >/dev/null 2>&1
}

install_optional() {
	for entry in "${OPTIONAL_MARKETPLACES[@]}"; do
		local key="${entry%%|*}"
		local rest="${entry#*|}"
		local repo="${rest%%|*}"
		local plugins="${rest#*|}"

		if prompt_optional "$key"; then
			claude plugin marketplace add "$repo" 2>/dev/null || true
			for p in $plugins; do
				claude plugin install "$p" 2>/dev/null || true
				[[ -n "$(get_installed_version "$p")" ]] || UNSYNCED_OPTIONAL_PLUGINS+="$p"$'\n'
				# Work plugins stay off at user scope; settings.appier-cs.json enables them per work repo.
				if [[ "$key" == "appier-cc-plugins" ]]; then
					claude plugin disable "$p" --scope user 2>/dev/null || true
					! is_on_at_user_scope "$p" || UNSYNCED_OPTIONAL_PLUGINS+="$p"$'\n'
				fi
			done
		fi
	done
}

# ── Commands ─────────────────────────────────────────────────────

# The plannotator plugin needs the plannotator program. Say so loudly instead of skipping in silence.
check_plannotator_cli() {
	command -v plannotator >/dev/null && return 0  # expected: probe; a missing program is reported on the next line
	echo "WARNING: plannotator is not installed, so wStack asks fall back to typed answers."
	echo "  Install it: curl -fsSL https://plannotator.ai/install.sh | bash -s -- --minimal"
	echo "  Then turn the Inbox on once: plannotator inbox"
}

cmd_install() {
	echo "Installing all Claude plugins..."
	echo ""

	use_forked_marketplaces
	remove_retired_marketplaces
	for mp in "${MARKETPLACES[@]}"; do
		claude plugin marketplace add "$mp" 2>/dev/null || true
	done

	local installed=0
	for plugin in "${PLUGINS[@]}"; do
		# Never install locally-developed plugins — leave them untouched
		[[ "$plugin" == *@local ]] && continue

		claude plugin install "$plugin" 2>/dev/null || true
		installed=$((installed + 1))
	done

	install_optional
	disable_user_scope_off_plugins
	check_plannotator_cli

	echo ""
	echo "Done. ${installed} plugins processed."
}

cmd_reinstall() {
	echo "Checking for plugin updates..."
	echo ""

	use_forked_marketplaces
	remove_retired_marketplaces

	# Ensure marketplaces are registered
	echo "Refreshing ${#MARKETPLACES[@]} marketplaces..."
	for mp in "${MARKETPLACES[@]}"; do
		claude plugin marketplace add "$mp" 2>/dev/null || true
	done

	# Pull latest from remote marketplace caches — 'marketplace add' doesn't fetch new commits.
	# The 'local' marketplace is intentionally skipped — locally-developed plugins are never synced.
	# A large repo (plannotator, ~476 MB) can download for minutes, so each pull gets a time limit.
	local pull_time_limit=()
	command -v timeout >/dev/null && pull_time_limit=(timeout "$MARKETPLACE_PULL_TIMEOUT_SECONDS")
	for mp_dir in "${MARKETPLACES_DIR}"/*/; do
		local mp_name
		mp_name=$(basename "$mp_dir")
		[ "$mp_name" = "local" ] && continue
		[ -d "${mp_dir}.git" ] || continue
		echo "  pulling ${mp_name}..."
		${pull_time_limit[@]+"${pull_time_limit[@]}"} git -C "$mp_dir" pull --ff-only --quiet 2>/dev/null \
			|| echo "  ! ${mp_name}: pull failed or took over ${MARKETPLACE_PULL_TIMEOUT_SECONDS}s, kept the current copy"
	done

	local updated=0
	local skipped=0

	for plugin in "${PLUGINS[@]}"; do
		# Never sync locally-developed plugins — leave them untouched
		[[ "$plugin" == *@local ]] && continue

		local installed_sha
		installed_sha=$(get_installed_sha "$plugin")

		# Not installed yet — install it
		if [[ -z "$installed_sha" ]]; then
			echo "  + ${plugin} (new)"
			claude plugin install "$plugin" 2>/dev/null || true
			updated=$((updated + 1))
			continue
		fi

		local expected_version installed_version
		expected_version=$(get_expected_version "$plugin")
		if [[ "$expected_version" == sha:* ]]; then
			installed_version="sha:${installed_sha}"
		else
			installed_version=$(get_installed_version "$plugin")
		fi

		# Can't determine the expected version — skip (no manifest or jq missing)
		if [[ -z "$expected_version" ]]; then
			skipped=$((skipped + 1))
			continue
		fi

		if [[ "$installed_version" != "$expected_version" ]]; then
			echo "  ~ ${plugin} (${installed_version#sha:} -> ${expected_version#sha:})"
			# 'install' no-ops on an already-installed plugin ("already installed"),
			# so a version bump never lands. 'update' is the verb that moves it.
			claude plugin update "$plugin" 2>/dev/null || true
			updated=$((updated + 1))
		else
			skipped=$((skipped + 1))
		fi
	done

	cleanup_unlisted_plugins

	install_optional
	echo "Turning off user-scope plugins..."
	disable_user_scope_off_plugins

	echo ""
	if [[ $updated -eq 0 ]]; then
		echo "All plugins up to date. (${skipped} checked)"
	else
		echo "Updated ${updated} plugin(s). ${skipped} already current."
	fi
}

has_terminal() { [[ -t 0 ]]; }

# Prints each plugin whose state on this Mac differs from the lists: not installed, or on at user scope against the off list.
list_unsynced_plugins() {
	local plugin
	for plugin in "${PLUGINS[@]}"; do
		[[ -n "$(get_installed_version "$plugin")" ]] || echo "$plugin"
	done
	for plugin in "${USER_SCOPE_OFF_PLUGINS[@]}"; do
		! is_on_at_user_scope "$plugin" || echo "$plugin"
	done
	printf '%s' "$UNSYNCED_OPTIONAL_PLUGINS"
}

# Runs from bootstrap.sh on every pulldot. This file holds every list, so its hash tells if a sync is due.
# A failed step leaves no hash, so the next run tries again. So does a run without a terminal,
# because it skips the questions about optional and unlisted plugins.
cmd_sync_if_changed() {
	local lists_hash unsynced_plugins
	lists_hash=$(shasum -a 256 <"${BASH_SOURCE[0]}")
	if [[ -f "$SYNCED_LISTS_HASH_FILE" && "$(cat "$SYNCED_LISTS_HASH_FILE")" == "$lists_hash" ]]; then
		echo "Claude plugin lists unchanged. For plugin updates and optional plugins, run: claude-sync reinstall"
		return
	fi
	cmd_reinstall
	unsynced_plugins=$(list_unsynced_plugins)
	if [[ -n "$unsynced_plugins" ]]; then
		echo "  ! not synced, so the next bootstrap.sh tries again:" $unsynced_plugins
		return
	fi
	has_terminal || return 0
	echo "$lists_hash" >"$SYNCED_LISTS_HASH_FILE"
}

cmd_update() {
	echo "Updating all plugins via 'claude plugin update'..."
	echo ""

	# Pull latest marketplace sources first
	claude plugin marketplace update 2>/dev/null || true

	local updated=0
	local failed=0

	for plugin in "${PLUGINS[@]}"; do
		[[ "$plugin" == *@local ]] && continue
		if claude plugin update "$plugin" 2>/dev/null; then
			echo "  ✓ ${plugin}"
			updated=$((updated + 1))
		else
			failed=$((failed + 1))
		fi
	done

	# Also update optional plugins that are installed
	for entry in "${OPTIONAL_MARKETPLACES[@]}"; do
		local plugins="${entry##*|}"
		for p in $plugins; do
			if claude plugin update "$p" 2>/dev/null; then
				echo "  ✓ ${p}"
				updated=$((updated + 1))
			else
				failed=$((failed + 1))
			fi
		done
	done

	disable_user_scope_off_plugins

	echo ""
	echo "Updated ${updated} plugin(s). ${failed} skipped (not installed or already current)."
}

cmd_remove() {
	local plugin="${1:-}"
	if [[ -z "$plugin" ]]; then
		echo "Usage: claude-sync remove <plugin-name>"
		echo "Example: claude-sync remove session-learner@local"
		return 1
	fi
	echo "Removing ${plugin}..."
	claude plugin uninstall "$plugin"
}

cmd_help() {
	echo "Usage: claude-sync <command> [args]"
	echo ""
	echo "Commands:"
	echo "  install     Install all plugins (idempotent)"
	echo "  reinstall   Only reinstall plugins with source changes, then offer to uninstall unlisted ones"
	echo "  sync-if-changed  Run reinstall only when the plugin lists changed since the last full sync"
	echo "  update      Update all plugins via 'claude plugin update'"
	echo "  remove      Remove a plugin (claude-sync remove <name>)"
	echo "  help        Show this help"
}

# ── Main ─────────────────────────────────────────────────────────

main() {
	local command="${1:-help}"
	shift 2>/dev/null || true

	case "$command" in
	install) cmd_install ;;
	reinstall) cmd_reinstall ;;
	sync-if-changed) cmd_sync_if_changed ;;
	update) cmd_update ;;
	remove) cmd_remove "$@" ;;
	help | *) cmd_help ;;
	esac
}

# Sourced by tests/claude-sync-test.sh, which calls the helpers without running a command.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
	main "$@"
fi
