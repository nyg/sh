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

## macOS versions

| macOS | Mac | What works |
| --- | --- | --- |
| 11 to 27 | Apple Silicon | `sh-setup` with every recipe. Homebrew supports only macOS 15 and later. On older versions it still runs, but often builds packages from source, and it plans to drop macOS 11 in September 2027 or later. |
| 14 to 26 | Intel | `sh-setup` with every recipe, with Homebrew from [Intelbrew](https://github.com/d4rkwyng/intelbrew). |
| 11 to 13 | Intel | `sh-setup`, but Homebrew builds many packages from source, which can take hours. |
| 10.12.1 to 10.15 | Intel | The setup command above only copies configuration files, because Homebrew needs macOS 11. |
| 10.4 to 10.12.0 | Intel or PowerPC | The same files, sent from another Mac: the system `curl` cannot download from GitHub, whose certificates these versions do not trust. |

Homebrew's installer refuses Intel Macs since September 2026, and Homebrew no longer builds packages for them. From macOS 14, the `brew` recipe therefore installs Intelbrew, a fork of Homebrew that builds the most used packages for Intel. One person maintains it, and its packages are that person's builds. The download is about 1.5 GB, and 620 MB more with casks. The settings that select the fork are in `/usr/local/etc/homebrew/brew.env`. An Intel Mac that already has Homebrew keeps it as it is.

On macOS 10, `copy-config.sh` replaces comtrya and `sh-setup`. It copies the files of the `sh`, `bash`, `zsh`, `aliases` and `vim` recipes and installs nothing. The files of `git` and powerlevel10k come with them only where the ports system below installed `git` and zsh, because these systems have no `git` and powerlevel10k needs zsh 5.1. `ssh` is left out because its config needs OpenSSH 7.3. A file that was there before is kept in `~/.local/state/sh/backup`, the first time only.

To send the files from a clone of this repository on another computer, then copy them all:

```sh
COPYFILE_DISABLE=1 tar --format ustar -cf - copy-config.sh install-ports.sh recipes | ssh <old-mac> 'mkdir -p .local/share/sh && tar -xf - -C .local/share/sh && sh .local/share/sh/copy-config.sh'
```

Give `copy-config.sh` the names of recipes to copy only those, such as `copy-config.sh bash vim`. The files of `sh` always come with them. Run the same command again to update.

`copy-config.sh` is tested with the bash, zsh and vim versions of macOS 10.4 to 10.12, built for Linux. Of these systems themselves, only 10.6.8 is tested, on an iMac G5.

### Packages on PowerPC Macs

Homebrew does not run on these systems, so packages come from a fork of MacPorts, installed once by hand:

* 10.6 and 10.5: [PowerPC Ports](https://powerpc-ports.org/installation.html), which has ready-made packages for both and needs Xcode's command-line tools: Xcode 3.1.4 on 10.5, and on the community build of 10.6 its own [Developer Tools package](https://forums.macrumors.com/threads/10-6-snow-leopard-powerpc-development.2439769/), without Xcode. On 10.5 its guide's `archive_sites.conf` and key are needed for the 32-bit packages, on 10.6 the installer sets them.
* 10.4: [TigerPorts](http://tigerports.su), which needs Xcode 2.5 and compiles most packages.

Then, on the old Mac:

```sh
sh .local/share/sh/install-ports.sh
sh .local/share/sh/copy-config.sh
```

`install-ports.sh` installs `git`, `zsh`, `bat`, `jless`, `jq` and `tree`, or the packages given as arguments. It updates the ports tree at most once a week, which takes ten minutes on a G5, and never compiles: the errors name each package, or package it depends on, that has no ready-made build. For a Perl module that `git` needs (`p5.34-…`), `sudo port install <module>` builds it in a minute, then run the script again. Compiling other packages can download or build a whole GCC, which can take very long. `bat` and `jless` are ready-made only for 10.6. There is no `eza`, `duf` or mise for PowerPC.

To use the new zsh as the login shell, add `/opt/local/bin/zsh` to `/etc/shells`, then run `chsh -s /opt/local/bin/zsh`.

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
* `copy-config.sh` copies configuration files on macOS 10, where comtrya and `sh-setup` are not used.
* `install-ports.sh` installs packages on PowerPC Macs that have a MacPorts fork.
* `catalog.yaml` the tree shown by `sh-setup`: labels, groups, package lists and version choices.
* `recipes/<name>/main.yaml` one comtrya manifest per recipe, with its files next to it and the recipes it needs in `depends`.
* `recipes/<name>/uninstall.yaml` optional, undoes the recipe. It runs only when `sh-setup` passes `-D remove=<name>`, so it starts with `where: variables.remove == "<name>"`.
* `recipes/<name>/upgrade.yaml` optional, upgrades what the recipe installed. It runs only when `sh-setup upgrade` passes `-D upgrade=<name>`, so it starts with `where: variables.upgrade == "<name>"`.
* `setup` the source of `sh-setup`, in Rust with ratatui.
* `test/linux-container.sh` applies a selection in a Debian container, or in an Arch one with Omarchy's packages when given `omarchy`. `-m` first installs the old layout to check the migration. `test/macos-vm.sh` does the same in a Tart macOS VM, Homebrew included. `test/old-shells` checks `copy-config.sh` and the files it copies in the shells of old macOS versions.

## Releasing sh-setup

Bump `version` in `setup/Cargo.toml`, merge it, then run the Release workflow on `master`. It publishes `sh-setup-v<version>` with binaries for Linux and macOS, both on x86_64 and arm64, and `install.sh` installs the latest release.

## Other machines

* [macOS](MACOS.md),
* [Raspberry Pi 5, server](RPI5-server.md),
* [Raspberry Pi 5, desktop](RPI5-desktop.md),
* [Keychron keyboards](KEYCHRON.md).

## TODO

* Move documentation to cs-notes
* Complete and link RPI5.md
* KEYCHRON.md
