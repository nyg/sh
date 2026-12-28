# sh

My dotfiles and the tools of my machines, as [comtrya](https://comtrya.dev) recipes chosen from a terminal list.

## Setup

```sh
curl -fsSL https://raw.githubusercontent.com/nyg/sh/master/install.sh | sh
```

This downloads the repository to `~/.local/share/sh`, installs comtrya and `sh-setup` to `~/.local/bin`, then opens `sh-setup`: a list of the recipes in `catalog.yaml`, none selected at first, where space selects a recipe and also marks the recipes it depends on. Enter shows what will be applied, then applies it with comtrya, or shows a dry run first. Packages and the login shell need sudo, which asks for the password once.

`sh-setup` saves the selection to `~/.config/sh/selection.yaml` and the comtrya configuration to `~/.config/Comtrya.yaml` (`~/Library/Application Support/Comtrya.yaml` on macOS). Later, `sh-setup update` downloads the latest recipes, comtrya and `sh-setup`, then `sh-setup apply` applies the saved selection without the list, and `sh-setup` alone opens the list to change it. `sh-setup apply --dry-run` shows what would change.

`sh-setup apply` installs what is missing and copies the configuration, but keeps the installed versions. `sh-setup upgrade` moves them: it lists what the applied recipes installed and the system packages, all ticked, and upgrades what stays ticked. `sh-setup upgrade gitdeck node` upgrades the named recipes without the list, and `--dry-run` works here too.

A recipe unselected after being applied is undone when it has an uninstall recipe, and stays installed otherwise.

On a machine set up with the old layout, a clone in `~/.$USER-sh` with links into it, the first run replaces those links with copies and leaves the clone alone, so it can be deleted afterwards, except on a machine where `install/ssh-server.sh` ran: `/etc/ssh/sshd_config.d/custom.conf` is a link into it, to replace with a copy first. The old scripts are at the `old-layout` tag.

A recipe that takes over files from another, like `bash` and `aliases` from the shell profile, is selected in a saved selection where that recipe was applied, so the files stay up to date. This happens once: unselected afterwards, it stays off.

## Omarchy

Run `omarchy update` before the first `sh-setup`, so that pacman finds the packages in the versions the mirror has. `sh-setup` hides what [Omarchy](https://omarchy.org) already covers: `curl`, `eza`, `jq`, `unzip` and the apt packages. Omarchy's own mise is used, and `omarchy update` keeps upgrading it with the system packages, so `sh-setup upgrade` offers neither.

The recipes that would replace a file of Omarchy build on it instead, and their settings win over Omarchy's:

* `bash` keeps Omarchy's prompt, history, aliases and functions, and loads the aliases of the other recipes after them. Lines added to `~/.bashrc` by hand are lost, as everywhere. Unselecting it puts back the `~/.bashrc` of a new Omarchy user.
* `git` includes Omarchy's git config, and leaves the editor to `$EDITOR`.
* `sh` loads `~/.profile` into the desktop session, from `~/.config/uwsm/env.d/50-sh`, so log out and in after the first apply.
* `zsh` does not touch Omarchy's bash configuration, but Omarchy's aliases and functions only exist in bash.

`omarchy reinstall configs` puts Omarchy's own files back, `sh-setup apply` then restores these.

## Backup

The `restic` recipe installs `restic-host` and a timer that runs `restic-host backup` every night around 02:00, as root. It does nothing until `/etc/restic` holds:

* `env` with `RESTIC_REPOSITORY`, any repository restic supports,
* `password`, the password that encrypts the repository: keep a copy elsewhere, nothing can be restored without it,
* `paths`, the files and directories to save, one per line, and optionally `excludes`,
* `before.d`, optional, executables to run first, for example to copy a database that is in use.

`sudo restic-host init` creates the repository. Any other restic command works the same way, such as `sudo restic-host snapshots` or `sudo restic-host restore latest --target / --include /etc/wireguard`. Unselecting the recipe keeps `/etc/restic` and the repository.

## Layout

* `install.sh` the one-liner above, which `sh-setup update` also runs with `SH_INSTALL_ONLY=1`. `SH_BRANCH`, `SH_SETUP_VERSION` (a release tag) and `SH_SETUP_BIN` (a local binary) override what it installs.
* `catalog.yaml` the tree shown by `sh-setup`: labels, groups, package lists and version choices.
* `recipes/<name>/main.yaml` one comtrya manifest per recipe, with its files next to it and the recipes it needs in `depends`.
* `recipes/<name>/uninstall.yaml` optional, undoes the recipe. It runs only when `sh-setup` passes `-D remove=<name>`, so it starts with `where: variables.remove == "<name>"`.
* `recipes/<name>/upgrade.yaml` optional, upgrades what the recipe installed. It runs only when `sh-setup upgrade` passes `-D upgrade=<name>`, so it starts with `where: variables.upgrade == "<name>"`.
* `setup` the source of `sh-setup`, in Rust with ratatui.
* `test/linux-container.sh` applies a selection in a Debian container, or in an Arch one with Omarchy's packages when given `omarchy`. `-m` first installs the old layout to check the migration. `test/macos-vm.sh` does the same in a Tart macOS VM, Homebrew included.

## Releasing sh-setup

Bump `version` in `setup/Cargo.toml`, merge it, then run the Release workflow on `master`. It publishes `sh-setup-v<version>` with a binary for Linux on x86_64 and arm64 and for macOS on Apple Silicon, and `install.sh` installs the latest release.

## Other machines

* [macOS](MACOS.md),
* [Raspberry Pi 5, server](RPI5-server.md),
* [Raspberry Pi 5, desktop](RPI5-desktop.md),
* [Keychron keyboards](KEYCHRON.md).

## TODO

* Move documentation to cs-notes
* Complete and link RPI5.md
* KEYCHRON.md
