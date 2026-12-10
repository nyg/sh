# sh

Dotfiles and machine setup, applied with [chezmoi](https://www.chezmoi.io), with language runtimes managed by [mise](https://mise.jdx.dev).

## Bootstrap

macOS, after installing [Homebrew](https://brew.sh):

```sh
brew install chezmoi
chezmoi init --apply nyg/sh
```

Debian, Ubuntu or Raspberry Pi OS, with `curl` and `git` installed:

```sh
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin" init --apply nyg/sh
```

`chezmoi init` clones this repository into `~/.local/share/chezmoi` and asks four questions, saved in `~/.config/chezmoi/chezmoi.toml`, outside the repository:

* machine role, `desktop` or `server`: desktops also get the GUI apt packages, the MesloLGS fonts for powerlevel10k, Java and the TypeScript language servers,
* whether to install language runtimes with mise,
* git user name and email.

To answer them again, run `chezmoi init --prompt`.

## Daily use

```sh
chezmoi update            # pull this repository and apply it
chezmoi diff              # what apply would change
chezmoi apply             # write the files and run the scripts whose input changed
chezmoi edit ~/.profile   # edit the source of a managed file
chezmoi cd                # open a shell in the repository, to commit and push
mise upgrade              # upgrade node, python, pnpm, java…
apt-update.sh             # apt update, full-upgrade, autoremove and clean
```

## How it works

`.chezmoiroot` points chezmoi at `home`, which mirrors `$HOME`: `dot_` stands for a leading dot, `private_` for a `0700` or `0600` mode, `executable_` for the executable bit, and `.tmpl` files are rendered with the machine's answers and OS.

* `home/.chezmoiscripts` runs the packages, mise, fonts, gitdeck and login shell steps, each only when its input changes,
* `home/.packages` holds the `Brewfile` for macOS, the apt lists for Debian, and the OpenBSD packages,
* `home/.chezmoiexternal.toml.tmpl` downloads powerlevel10k and the MesloLGS fonts,
* `home/dot_config/mise/config.toml.tmpl` lists the runtimes,
* `install`, `configure`, `update`, `uninstall` are scripts to run by hand, for software only some machines need, e.g. `~/.local/share/chezmoi/install/postman.sh`,
* `backup` backs up a Mac before reinstalling it,
* `test` runs the setup in Debian containers and a macOS VM.

The shell reads `~/.profile` in login shells, which exports the environment and sources `~/.config/sh/profile.d/*`. Interactive shells read `~/.bashrc` or `~/.config/zsh/.zshrc`, both sourcing `~/.config/sh/rc.d/*`. See [AGENTS.md](AGENTS.md) for the conventions these files follow.

## Tests

```sh
test/linux-container.sh -m debian:12                     # server with runtimes, migrated from the old layout
test/linux-container.sh -n -p linux/amd64 debian:13      # server without runtimes, on x86_64
test/linux-container.sh -r desktop debian:13             # desktop
test/macos-vm.sh mac27                                   # macOS in a Tart VM, with a reduced Brewfile unless -b
```

## Other machines

* [Migrating from the old layout](MIGRATING.md),
* [macOS](MACOS.md),
* [Raspberry Pi 5, server](RPI5-server.md),
* [Raspberry Pi 5, desktop](RPI5-desktop.md),
* [Keychron keyboards](KEYCHRON.md).

## TODO

* Fix install of Terminator on Kali
* Move documentation to cs-notes
* Complete and link RPI5.md
* KEYCHRON.md
