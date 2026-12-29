# AGENTS.md

Personal dotfiles and machine provisioning. `install.sh` downloads this repository to `~/.local/share/sh` and runs `sh-setup`, which applies the selected recipes with comtrya. Targets macOS (Homebrew), Debian-based Linux (apt), Raspberry Pi OS included, and Omarchy (pacman). Other Arch-based systems are not supported. The [README](README.md) covers usage and layout.

## Recipes

* One comtrya manifest per recipe in `recipes/<name>/main.yaml`; comtrya names it after its directory, and `uninstall.yaml` and `upgrade.yaml` next to it become `<name>.uninstall` and `<name>.upgrade`. A nested directory joins the names with a dot: `recipes/tools/htop` is `tools.htop`. Every `.yaml` file under `recipes` is read as a manifest, so a config file a recipe copies must not end in `.yaml` (`colima/lima-override`).
* A recipe appears in `sh-setup` only through `catalog.yaml`. Its `depends` are the recipes `sh-setup` marks with it, and comtrya runs them first.
* `os` in `catalog.yaml`, on an entry or on its `upgrade`, lists the systems that show it: `macos`, `linux`, or a distribution, `debian` or `omarchy`. `sh-setup` finds the distribution from `apt-get`, or from `pacman` and `/usr/share/omarchy`, and passes it to the recipes as `variables.distribution`, which macOS does not have.
* On Omarchy a recipe never replaces what Omarchy ships or upgrades: hide the recipe if it adds nothing, otherwise load Omarchy's file first and the recipe's settings after it (`bash/bashrc-omarchy`, the `include` in `git/config`). Terminals there are not login shells and the session sets its own `EDITOR`, so `sh` loads `~/.profile` from `~/.config/uwsm/env.d`, which the session reads after Omarchy's environment.
* Nothing in the catalog is `default: true` except the version picked once a `pick: one` recipe is selected. A recipe that takes files over from another gets `from: <recipe>`: `sh-setup` selects it in a saved selection where that recipe is in `applied` and not yet in `known`, the recipes the selection has seen. `applied` also holds the recipes of an apply that failed, so that unselecting one still runs its uninstall recipe.
* Manifests are `version: 2` unless they build a package list from a variable. Version 2 renders Tera templates value by value, so a list cannot come from a variable and a loop cannot wrap YAML; version 1 renders the whole file first, which `apt` and `brew` need for `list: {{ variables.x | split(pat=" ") | json_encode() | safe }}`. Version 1 has no `title` and no `register`, and reads `file.copy` sources from the recipe's `files` directory.
* `where` is Rhai. Reading `registered.x` fails the action at plan time when the action that registers `x` did not run, even behind a false `where` operand, so register unconditionally and branch on the value.
* `file.copy` writes through symlinks.
* Download with `git` and `curl` in a `command.run`, not with `git.clone` and `file.download`: comtrya 0.13.0 crashes on its own HTTPS downloads on CPUs as old as a Core 2 Duo, and a clone that crashes leaves a directory that `git.clone` then skips. Test for a file of the clone, not for its directory.
* comtrya's own Homebrew bootstrap is broken, so the `brew` recipe installs Homebrew and the recipes that install packages on macOS depend on it. comtrya has no default package provider on Raspberry Pi OS nor on Omarchy, so `sh-setup` writes `package_provider`: `apt` or `pacman`.
* Homebrew's installer refuses Intel Macs, so the `brew` recipe runs the last version that accepts them, pinned to its commit, and from macOS 14 has it install Intelbrew. `/usr/local/etc/homebrew/brew.env` selects the fork and is written last, so an interrupted install is resumed by the next apply. The file turns off Homebrew's API, so casks need the `homebrew/cask` tap. A Homebrew that is already there is left alone.
* Homebrew refuses macOS older than 11, so `install.sh` runs `copy-config.sh` on macOS 10 instead of installing comtrya and `sh-setup`. It repeats what the `sh`, `bash`, `zsh`, `aliases` and `vim` recipes copy: a file added to one of them goes in `copy-config.sh` too, or in the exceptions of `test/old-shells/check.sh`. It adds what the recipes do not have: `profile.d/10-ports.sh`, for the `PATH` of MacPorts and its forks, and, where these installed `git`, the files of the `git` recipe. It renders `git/config` with `sed`, which knows only the template blocks that are there now.
* `install-ports.sh` runs `port -b`, which never compiles, because a missing package on a PowerPC Mac would otherwise start by compiling GCC. The user installs the ports system, the script does not.
* Commands run with a minimal `PATH`: give `command.run` an `env` `PATH` with `~/.local/bin`, mise's shims and Homebrew when it needs them.
* An uninstall recipe starts with `where: variables.remove == "<name>"`: `sh-setup` runs it with `-D remove=<name>`, and the guard keeps it from running when comtrya runs every manifest in the directory.
* `sh-setup apply` installs what is missing and configures it, `sh-setup upgrade` moves versions: `main.yaml` must not upgrade or rebuild what is there. `ghostty` is the exception, its version is in the recipe.
* An upgrade recipe starts with `where: variables.upgrade == "<name>"`, run with `-D upgrade=<name>`. It upgrades what its recipe downloads itself, through the package manager where that installed it (`tools.eza`, `mise`). A recipe that only installs packages has none, `apt.upgrade`, `brew.upgrade` and `omarchy update` cover them. Never call `pacman -Syu` on Omarchy, a hook of its own refuses it.
* `sh-setup upgrade` offers the applied recipes that have an upgrade recipe. `upgrade` in `catalog.yaml` gives such an entry another `label` or `note`, and `always: true` offers it on machines where the recipe is not applied.
* comtrya logs what a command prints only when the command fails, so `apt.upgrade` and `brew.upgrade` write to `/dev/tty`.
* A recipe installs a program only where the system does not ship it, and otherwise only configures it: bash ships everywhere, zsh and vim on macOS. Its uninstall recipe removes the configuration, and the program only where the recipe installed it. `tools.curl` has no uninstall recipe, because `sh-setup update` downloads with it.
* `scripts` copies the picked scripts to `~/.local/bin` and keeps their names in `~/.local/state/sh/scripts`, so the next apply removes the ones unpicked since.
* `restic` is generic: this repository is public, so the repository address, the paths and the password of a machine stay in its `/etc/restic`, never in the recipe. Its uninstall recipe keeps `/etc/restic`, which can hold the only copy of the password.
* `file.copy` with `privileged: true` still checks for changes as the user, so it cannot compare a file that only root can read: install those with `install -m 600` in a privileged `command.run`.

## Shell initialization

* `recipes/sh/profile`, copied to `~/.profile`, is read by login shells: environment only, nothing specific to one shell, it sources `~/.config/sh/profile.d/*`, numbered, mainly `PATH` entries through `add_to_path`. Each shell recipe sources it from its own login file: `~/.bash_profile` for bash, `.zprofile` for zsh.
* `~/.config/sh/rc.d/*` is sourced by interactive bash and zsh, from the rc files of the `bash` and `zsh` recipes; bash skips the `zsh*` files. A recipe that wires a tool into the shell copies a `profile.sh` into `profile.d` and an `rc.sh` into `rc.d`, the tool's aliases included. Aliases of tools that no recipe installs go in the `aliases` recipe.
* mise is split along that line: its shims go on `PATH` in `profile.d`, so services, hooks and GUI applications find `node` or `python`, and `mise activate` runs in `rc.d`.
* Everything sourced from `profile.d` and `rc.d` must be POSIX and work in dash, bash and zsh, back to the bash 2.05b and zsh 4.2.3 of Mac OS X 10.4. The files of the `bash`, `zsh` and `vim` recipes must load without a message in those versions too, vim 6.2 included. Shell-specific syntax belongs in the `bash` or `zsh` recipe's files.
* The profile exports the XDG base directories with a `${VAR:-default}` fallback, so an inherited value wins, then the per-tool variables, alphabetically. Directories that tools do not create themselves are created by the `sh` recipe.

## sh-setup

Rust 2024 in `setup/`, with ratatui and serde_norway. `catalog.rs` builds the tree from `catalog.yaml` and the recipes' `depends`, `selection.rs` holds what is selected and why, `upgrade.rs` what can be upgraded, `system.rs` reads and writes the files and runs comtrya, `ui.rs` draws the lists.

```sh
cd setup
cargo fmt
cargo clippy --all-targets -- -W clippy::pedantic
cargo test
```

## Tests

`test/linux-container.sh [-m] [-p platform] [image]` builds `sh-setup` for Linux in Docker, applies a selection in a Debian container and checks the result; `-m` first sets up the old layout from the `old-layout` tag to check the migration. Run it with `debian:12` as well for `tools.eza`, which downloads eza's GitHub build where apt has no package, and with `omarchy` for an Arch container with Omarchy's settings, shell, git config and mise but not its desktop. `test/macos-vm.sh [base-vm]` does the same in a clone of a Tart macOS VM. `docker build -t sh-old-shells -f test/old-shells/Dockerfile .` then `docker run --rm sh-old-shells` runs `copy-config.sh` and opens the files it copies in the bash, zsh and vim versions of macOS 10.4 to 10.12. The first two write logs to `test/logs`. Under QEMU emulation of another architecture, `sh-setup`'s list cannot open the terminal and long git clones can crash, so test each architecture on its own hardware.

## Commits

Conventional commit subject only, such as `feat: add a recipe for jq`. Never hard-wrap.
