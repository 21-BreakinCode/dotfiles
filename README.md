# dotfiles

This repository holds personal dotfiles. The repository is the only real copy of each file.

Pushdot and pulldot share one flow:

```md
┌─────┐                   ┌────────────┐                       ┌────────┐
│ You │                   │ Local Repo │                       │ GitHub │
└─────┘                   └────────────┘                       └────────┘
   │                             │                                  │
   │        edit ~/.zshrc        │                                  │
   ├─────────────────────────────→                                  │
   │                             │                                  │
   │           pushdot           │                                  │
   ├─────────────────────────────→                                  │
   │                             │                                  │
   │                             │        add, commit, push         │
   │                             ├──────────────────────────────────→
   │                             │                                  │
   │           pulldot           │                                  │
   ├─────────────────────────────→                                  │
   │                             │                                  │
   │                             │            git pull              │
   │                             ├──────────────────────────────────→
   │                             │                                  │
   │                             │         latest commits           │
   │                             ←──────────────────────────────────┤
   │                             │                                  │
   │        relink files         │                                  │
   ←─────────────────────────────┤                                  │
   │                             │                                  │
```

Pushdot runs add, commit, and push. Pulldot runs git pull, then bootstrap.sh. Bootstrap.sh relinks each file like this:

```txt
┌───────┐   ┌─────────────────┐   ┌───────┐   ┌──────────┐
│ zshrc │ → │ rm -rf ~/.zshrc │ → │ ln -s │ → │ ~/.zshrc │
└───────┘   └─────────────────┘   └───────┘   └──────────┘
```

> Do not add secrets to this repository. The repository is public.
> Put local secrets in `~/.zsh-custom/env.zsh`. The sync process never reads or writes that file.

## Installed packages

Pushbrewfile and pullbrewfile follow the same flow, for installed packages instead of
dotfiles:

```md
┌─────┐                   ┌────────────┐                       ┌────────┐
│ You │                   │ Local Repo │                       │ GitHub │
└─────┘                   └────────────┘                       └────────┘
   │                             │                                  │
   │        pushbrewfile         │                                  │
   ├─────────────────────────────→                                  │
   │                             │                                  │
   │                             │     dump, add, commit, push      │
   │                             ├──────────────────────────────────→
   │                             │                                  │
   │        pullbrewfile         │                                  │
   ├─────────────────────────────→                                  │
   │                             │                                  │
   │                             │            git pull              │
   │                             ├──────────────────────────────────→
   │                             │                                  │
   │                             │         latest commits           │
   │                             ←──────────────────────────────────┤
   │                             │                                  │
   │     brew bundle install     │                                  │
   ←─────────────────────────────┤                                  │
   │                             │                                  │
```

Pushbrewfile merges this Mac's packages into `config/Brewfile`, then adds, commits, and
pushes. The merge covers formulae, casks, Mac App Store apps, VS Code extensions, and go,
cargo, uv, and npm packages. It never removes a line, so a Mac without some app keeps that
app in the file. To stop syncing a package, delete its line by hand. Pullbrewfile runs git
pull, `brew bundle install`, then `mise install` for the tools in `config/mise-config.toml`.

## New machine

Run this command:

```bash
sh -c "$(curl -fsSL https://raw.githubusercontent.com/21-BreakinCode/dotfiles/main/bootstrap.sh)"
```

The command does the following:

- It clones the repository to `~/Projects/breakincode/dotfiles`.
- It links the files of this repository into place. The `link` lines of [bootstrap.sh](bootstrap.sh) name each file and its place.
- If the machine does not have Homebrew, it installs Homebrew.
- It installs herdr.
- If the folder `~/.zsh-custom/` is missing, it creates the folder.
- If `git`, `gh`, or a git identity is missing, it prints a message.

If this machine already has its own `~/.zshrc` or other listed file, the command replaces it with the repository version. This is intentional. It is not a bug.

The command does not install packages from `config/Brewfile`. Run `pullbrewfile` after bootstrap.sh to install them.

## Folders and GitHub accounts

The folder of a repository decides its git identity, its SSH key, and the gh
account. `config/gitconfig` sets no global identity, so git refuses to commit in
a repository outside these two folders.

| Folder | Identity file | SSH key | GitHub account |
| --- | --- | --- | --- |
| `~/Projects/Appier/<org>/<repo>` | `gitconfig-appier` in the private `claude-appier-config` repository | `~/.ssh/william-hung-appier` | `william-hung-appier` |
| `~/Projects/breakincode/<repo>` | `config/gitconfig-breakincode` | `~/.ssh/github-breakin-code` | `21-BreakinCode` |

- Both identity files rewrite `https://github.com/` to SSH, so an HTTPS remote also
  uses the key of its folder. Outside both folders, git uses `gh` as the HTTPS
  credential helper, with the active gh account.
- A `21-BreakinCode` SSH URL uses the personal key in every folder, because
  `config/gitconfig` sends it to the `github-breakincode` host of `config/ssh-config`.
  So a clone outside `~/Projects/breakincode/`, such as a Claude Code plugin install,
  can read the private repositories.
- gh has one active account. `config/bin/gh`, linked to `~/.local/bin/gh`, uses the `21-BreakinCode`
  login inside a repository under `~/Projects/breakincode/`, and in a worktree of one. Scripts and
  Claude Code use it too. A `GH_TOKEN` that is already set wins.
- Name each folder under `~/Projects/breakincode/` like its GitHub repository, with
  no subfolders.

Clone a new repository into the folder of its owner. If a push fails with the wrong
account, look at the folder and the remote first.

## Claude Code statusline

Claude Code writes to `~/.claude/settings.json` itself, so this repo does not link it.
`tools/merge-claude-settings.sh`, which `bootstrap.sh` runs, merges `config/claude/settings.base.json` into it instead.
Keys from the repo file win, and every other key stays. A key that you remove from the repo file also leaves each Mac, unless that Mac changed its value. The repo file holds these keys:

- `statusLine` runs `~/.claude/scripts/statusline.sh`.
- `autoCompactWindow` sets the compaction window to 800000 tokens. A window that `/autocompact` saves for one model, under `modelSettings`, wins over it.
- `cleanupPeriodDays` keeps local session transcripts for 120 days.
- `theme`, `tui`, `editorMode`, and `agentPushNotifEnabled` hold interface preferences. If you change one on a Mac, also change it in the repo file. Otherwise the next `bootstrap.sh` puts the old value back.
- `bashOutputMaxChars` sets 12000 characters. Claude Code saves longer Bash output to a file, and Claude gets a preview and the file path.
- `skillOverrides` lists 14 skills by name only and hides `steward` and `ship-local` from Claude. You can still type each one.
- `hooks` runs the worktree and session hooks.
- `env` sets the Plannotator and simple-english variables, and `CLAUDE_CODE_FORK_SUBAGENT=0`. `config/zshrc` exports the same value for the shell.

## Appier Claude files

The Appier Claude Code files live in the private repository `william-hung-appier/claude-appier-config`, not in this public repository. The `README.md` of that repository lists its files.

- `pushdot` also pulls that clone, runs `links.sh scan`, then commits and pushes it. If the clone is missing, `pushdot` skips this step.
- Over HTTPS, git uses the token of the `william-hung-appier` gh account. If `~/.gitconfig` rewrites GitHub URLs to SSH, git uses your SSH key.
- If your uncommitted edits in the clone conflict with the remote, `pushdot` and `pulldot` stop and print the fix.
- After bootstrap.sh, `pulldot` asks `Also sync Appier Claude config? [Y/n]`. If you answer Y, it clones or pulls that repository, then runs `links.sh apply`. If skillshare is installed, it then runs `skillshare sync`.
- That repository also holds the work skills, in `skills/`. `links.sh apply` links each one into `~/.claude/skills` and `~/.agents/skills`. This repository holds the skillshare source with the personal skills (`config/skillshare/skills/`), `config/skillshare/config.yaml`, and the herdr `skillshare` mod and layout.
- On a computer without Appier work, answer n.

On a new computer, log in to gh as `william-hung-appier`, then run `pulldot` and answer Y. After you clone the Appier projects, run `pulldot` again to link them.

## Every day

```bash
pushdot        # commit and push local edits, then the Appier Claude files
pulldot        # pull the latest version, run bootstrap.sh again, then ask about the Appier Claude files
pushbrewfile   # merge installed packages into config/Brewfile, commit, and push
pullbrewfile   # pull, install packages from config/Brewfile, then run mise install
```

The file `tools/dotsync.sh` defines these commands. `.zshrc` sources that file.

`pulldot` syncs the Claude plugins only when `config/claude/scripts/claude-sync.sh` changed. To get plugin updates or an optional plugin at any time, run `claude-sync reinstall`.

The hookify plugin is off by default, because it starts Python before and after every tool call. A project with hookify rules turns it on in its own `.claude/settings.json`.

After `pulldot`, read [removed-tools.md](docs/removed-tools.md). It lists each tool that this repository removed, and the commands that delete its leftover files on your Mac.
