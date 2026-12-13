# sh

## Setup

```sh
curl -fsSL https://raw.githubusercontent.com/nyg/sh/comtrya-prototype/install.sh | sh
```

This downloads the repository to `~/.local/share/sh`, installs [comtrya](https://comtrya.dev) and `sh-setup` to `~/.local/bin`, then opens `sh-setup`: a list of the recipes in `catalog.yaml`, where space selects a recipe and also marks the recipes it depends on. Enter shows what will be applied, then applies it with comtrya, or shows a dry run first.

`sh-setup` saves the selection to `~/.config/sh/selection.yaml` and the comtrya configuration to `~/.config/Comtrya.yaml` (`~/Library/Application Support/Comtrya.yaml` on macOS). Run the same command again to get the latest recipes and change the selection, or `sh-setup --apply` to apply the saved selection without the list.

* `catalog.yaml` the tree shown by `sh-setup`: labels, groups, package lists and version choices,
* `recipes/<name>/main.yaml` one comtrya manifest per recipe, with its files next to it and the recipes it needs in `depends`,
* `recipes/<name>/uninstall.yaml` optional, undoes the recipe when it is unselected after being applied. It runs only when `sh-setup` passes `-D remove=<name>`, so it starts with `where: variables.remove == "<name>"`. Unselected recipes without one stay installed,
* `setup` the source of `sh-setup`, in Rust with ratatui.
* `test/linux-container.sh` applies a selection in a Debian container, `-m` first installs the old layout from master to check the migration. `test/macos-vm.sh` does the same in a Tart macOS VM, Homebrew included.

## Bootstrap

```sh
# curl
sh <(curl -s https://raw.githubusercontent.com/nyg/sh/master/bootstrap.sh)

# wget
sh <(wget -q -O - https://raw.githubusercontent.com/nyg/sh/master/bootstrap.sh)
```

This will install `git` and clone this repository in `$HOME/.$USER-sh`.

## Description

Files are divided in multiple folders:

* `etc` configuration files, one folder per software,
* `bin` miscellaneous scripts, directory is added to the path,
* `install` installation scripts, one per software,
* `uninstall` uninstallation scripts,
* `configure` configuration scripts (for softwares that are already installed),
* `update` update scripts for installed softwares,
* `softwares` install location for zsh plugins, standalone applications such as Postman or SQLDeveloper go into `~/.local/opt`,
* `backup` backup scripts for specific OSes,
* `test` run of the macOS post-install flow in a throwaway Tart VM.

`common.sh` holds the helpers shared by these scripts.

The shell reads `etc/sh/profile` in login shells, which exports the environment and sources `etc/sh/profile.d/*`. Interactive shells read `etc/bash/bashrc` or `etc/zsh/zshrc`, both sourcing `etc/sh/rc.d/*`, where install scripts symlink the initialization of each software. See [AGENTS.md](AGENTS.md) for the conventions these files follow.

## Examples

Examples of post-install flows.

### Ubuntu VM

```sh
sh <(wget -q -O - https://raw.githubusercontent.com/nyg/sh/master/bootstrap.sh)

./configure/xdg.sh

./configure/zsh.sh
./install/zsh-p10k.sh
./install/zsh-defer.sh # optional (used for nvm)
./configure/profile.sh # if display manager doesn't start a login shell

apt-update.sh

./configure/git.sh

./install/misc-linux-apt.sh
./configure/vim.sh

./install/ssh-server.sh
# copy GitHub keys from host
#   scp ~/.ssh/git@github.com* <user>@<ip>:~/.ssh/
# change repo remote url to ssh
#   git remote set-url origin git@github.com:nyg/sh.git

./install/nvm.sh
./install/pyenv.sh
./install/jenv.sh

./install/visualvm.sh
./install/jetbrains-toolbox.sh
./install/sqldeveloper.sh

./install/brave-browser.sh
./install/postman.sh
./install/sublime-text.sh
./install/typora.sh
./install/vscodium.sh
```

### Other machines

* [macOS](MACOS.md),
* [Raspberry Pi 5, server](RPI5-server.md),
* [Raspberry Pi 5, desktop](RPI5-desktop.md),
* [Keychron keyboards](KEYCHRON.md).

## TODO

* Fix install of Terminator on Kali
* Move documentation to cs-notes
* Complete and link RPI5.md
* KEYCHRON.md
