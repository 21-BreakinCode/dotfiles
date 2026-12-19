# Removed tools

This file lists the tools that this repository no longer installs, and the files each tool leaves on a Mac. `pulldot`, `claude-sync`, and `pullbrewfile` do not delete most of these files. So after you pull, run the steps of each tool below on every Mac that had it.

Each step is safe to run on a Mac that never had the tool. A missing file is skipped.

## ponytail (Claude Code plugin)

Removed on 2026-12-20. Commit `2af1d77` moved the `ponytail` marketplace to `RETIRED_MARKETPLACES` in `config/claude/scripts/claude-sync.sh`.

The next `claude-sync` unregisters the marketplace and deletes `~/.claude/plugins/cache/ponytail`. Delete the rest yourself:

```bash
claude plugin uninstall ponytail@ponytail --scope user 2>/dev/null
claude plugin marketplace remove ponytail 2>/dev/null
rm -rf ~/.claude/plugins/cache/ponytail ~/.claude/plugins/marketplaces/ponytail \
  ~/.claude/plugins/data/ponytail-ponytail \
  ~/.claude/.ponytail-active ~/.claude/.ponytail-statusline-nudged ~/.claude/ponytail-modes \
  ~/.config/ponytail
find ~/.claude/plugins/store -name 'ponytail_ponytail-*.json' -delete 2>/dev/null
```

If you used Hermes Agent with ponytail, the Hermes steps below delete its copy too.

## token-optimizer (Claude Code plugin and VS Code extension)

The marketplace `alexgreensh-token-optimizer` left `MARKETPLACES` in commit bbc1666 (2026-09-28), and it is in `RETIRED_MARKETPLACES`. Commit `3cf7f57` (2026-12-20) removed its VS Code extension from `config/Brewfile`.

`claude-sync` removes the marketplace and its cache. `brew bundle` does not uninstall an extension that the Brewfile stops listing. The plugin also installed a LaunchAgent. When its script is gone, the agent fails, and macOS starts it again every 10 seconds. Delete the rest yourself:

```bash
launchctl bootout "gui/$(id -u)/com.token-optimizer.dashboard" 2>/dev/null
rm -f ~/Library/LaunchAgents/com.token-optimizer.dashboard.plist
code --uninstall-extension alexgreensh.token-optimizer-statusline 2>/dev/null
rm -rf ~/.claude/plugins/data/token-optimizer-alexgreensh-token-optimizer \
  ~/.claude/token-optimizer ~/.claude/_backups/token-optimizer ~/.cache/token-optimizer
rmdir ~/.claude/_backups 2>/dev/null
```

## Hermes Agent

Removed on 2026-12-20. This repository never installed Hermes Agent, so no sync removes it. The repository `21-BreakinCode/hermes-agent` is archived on GitHub.

1. Delete the app, its data, and its commands:

   ```bash
   rm -rf ~/.hermes /Applications/Hermes.app ~/.local/state/hermes \
     ~/Library/Application\ Support/Hermes ~/Library/WebKit/com.nousresearch.hermes.setup \
     ~/Library/Caches/com.nousresearch.hermes.setup
   rm -f ~/.local/bin/hermes ~/.local/bin/hermes-acp ~/.local/bin/hermes-agent \
     ~/hermes-install.sh ~/hermes-install.log
   defaults delete com.nousresearch.hermes 2>/dev/null
   rm -f ~/Library/Preferences/com.nousresearch.hermes.plist
   ```

2. Delete the `node`, `npm`, and `npx` links that the installer put in `~/.local/bin`. For each link, the loop reads its target. If the target is in `~/.hermes`, the loop deletes the link:

   ```bash
   for command_name in node npm npx; do
     case "$(readlink ~/.local/bin/$command_name)" in "$HOME/.hermes/"*) rm ~/.local/bin/$command_name ;; esac
   done
   ```

3. Open `~/.zprofile` and `~/.profile`, and delete the two lines under the comment that starts with `# Hermes Agent`. These files are not in this repository. `config/zshrc` already puts `~/.local/bin` on the PATH.

4. If no project on the Mac uses uv's Python 3.11, run `uv python uninstall 3.11`. The installer added that Python for Hermes.

5. If `~/.hermes/.env` or `~/.hermes/auth.json` held API keys or bot tokens, revoke them at each provider. Deleting the files does not revoke them.

6. Let Obsidian Sync finish on the Mac. Then make sure that the Service Mapping table in the LifeOS note `01Project/BreakinCode/handover_handler__initiation.md` has no `hermes-agent` row. If the row is there, delete it. wStack's `contract-path.sh` reads that table to find the contract folder of a repository. The same sync also deletes `01Project/BreakinCode/Services/hermes-agent/` and the archived task `Workflow/Tasks/_archive/2026-W50/2026-12-10-hermes-service-contract/`.

## Standalone uv in ~/.local/bin

Removed on 2026-12-20. The uv install script puts `uv` and `uvx` in `~/.local/bin` and writes `~/.config/uv/uv-receipt.json`. `config/mise-config.toml` now installs uv, so that copy is a stale duplicate. On this Mac it was uv 0.6.9 from March 2025.

When `~/.local/bin` comes before mise in the PATH, as in a plain `zsh -c` shell, `brew bundle dump --uv` runs the old copy. Then `pushbrewfile` fails with `error: unexpected argument '--show-with' found`.

If the receipt exists, delete the copy:

```bash
if [ -f ~/.config/uv/uv-receipt.json ]; then
  rm -f ~/.local/bin/uv ~/.local/bin/uvx ~/.config/uv/uv-receipt.json
  rmdir ~/.config/uv 2>/dev/null
fi
```

Keep `~/.local/bin/env`, because `~/.profile` sources it.

## Make sure that nothing is left

Run these commands after the steps above. On a clean Mac, each command prints nothing.

```bash
claude plugin marketplace list | grep -i -E 'ponytail|token-optimizer'
launchctl list | grep -i token-optimizer
code --list-extensions | grep -i token-optimizer
ls -d ~/.hermes /Applications/Hermes.app ~/.config/ponytail ~/.claude/token-optimizer 2>/dev/null
grep -n 'hermes-agent' ~/Projects/LifeOS/01Project/BreakinCode/handover_handler__initiation.md 2>/dev/null
ls ~/.local/bin/uv ~/.local/bin/uvx ~/.config/uv/uv-receipt.json 2>/dev/null
```

When you remove another tool, add a section to this file with the date, the commit, and the cleanup commands.
