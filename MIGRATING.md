# Migrating from the old layout

The old layout cloned this repository into `~/.user-sh` and symlinked its files into `$HOME`. chezmoi writes regular files instead, from its own clone in `~/.local/share/chezmoi`, and never touches `~/.user-sh`.

Until `~/.user-sh` is removed, going back means restoring the links. `configure/bash.sh` and `configure/zsh.sh` move the files chezmoi wrote to `~/.user-sh/backup` first; the other files can be linked over:

```sh
cd ~/.user-sh
./configure/bash.sh
./configure/zsh.sh
ln -sf ~/.user-sh/etc/git/config ~/.config/git/config
ln -sf ~/.user-sh/etc/vim/vimrc ~/.config/vim/vimrc
ln -sf ~/.user-sh/etc/npm/npmrc ~/.config/npm/npmrc
```

## Every machine

1. Install chezmoi: `brew install chezmoi` on macOS, `sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin"` elsewhere.
2. Clone and answer the questions, without applying anything yet: `chezmoi init nyg/sh`, adding `--branch chezmoi-migration` while the change is not merged.
3. Review what would change: `chezmoi diff`. Files that are symlinks into `~/.user-sh` today show up as replaced by regular files.
4. Apply from a terminal, so that `chsh` can ask for your password when switching the login shell to zsh: `chezmoi apply`.
5. Log out and back in.

Once the branch is merged, move the clone back to `master`: `chezmoi git -- switch master && chezmoi update`.

## Raspberry Pi 5

Answers: `server`, runtimes yes.

* `~/.zshrc` was created by the uv installer and is not read once `ZDOTDIR` is set: remove it.
* The uv installer also appended `. "$HOME/.local/share/../bin/env"` to the old `bashrc` and `profile`. The new files leave it out, `profile.d/01-local-path.sh` already puts `~/.local/bin` on the path.
* gitdeck: chezmoi rewrites its unit and start script to use mise's node, then restarts it. Check it with `systemctl --user status gitdeck`.
* autoscout24-trends and broker-dashboard: their units set a `PATH` with `~/.user-sh/etc/nvm/shims` and `~/.local/share/pyenv/shims`, which keep working while those directories exist. Replace both with `%h/.local/share/mise/shims`, then `systemctl --user daemon-reload` and restart them.
* profile-availability and yt-summarizer: their `.venv` links to a pyenv Python. Rebuild each with mise's, e.g. `make install-service PYTHON="$(mise which python3)"` for yt-summarizer.
* Then remove `~/.user-sh`, `~/.local/share/nvm` and `~/.local/share/pyenv`.

## mm09

Answers: `server`, runtimes no.

* The profile sets `DOCKER_CONFIG` to `~/.config/docker`. Move the registry login there before pulling grid-bot images: `mkdir -p ~/.config/docker && mv ~/.docker/config.json ~/.config/docker/`.

## MacBook Pro

Answers: `desktop`, runtimes yes.

* The Brewfile is this Mac's current list, so `brew bundle` only adds chezmoi, jq and mise. Keep it in sync with `brew bundle dump --file=- --formula --cask --tap`.
* `~/.ssh/config` no longer includes `~/.ssh/orchard.conf` nor `~/.colima/ssh_config`. Move the first into the included directory: `mv ~/.ssh/orchard.conf ~/.ssh/config.d/orchard`.
* The npm token in `~/.config/npm/npmrc` is kept: chezmoi manages the other lines and leaves `_authToken` lines as they are.
* The git config gets the `gh` credential helper when `gh` is installed, and the bun and cargo lines of the old `zshenv` move to `.zshrc` and `profile.d/01-local-path.sh`.
* mise replaces jenv, nvm and pyenv: node, pnpm, Python 3, Temurin 27, and the TypeScript language servers that were global npm packages. Reinstall any other global npm or pip package from mise or uv.
* Then remove `~/.user-sh`, `~/.local/share/jenv`, `~/.local/share/nvm` and `~/.local/share/pyenv`, and archive the `sh-mbp24` repository.
