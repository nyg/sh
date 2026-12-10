# AGENTS.md

Personal dotfiles and machine provisioning repository, applied with chezmoi from `~/.local/share/chezmoi`. Targets macOS (brew), Linux (apt) and, occasionally, OpenBSD.

## Layout

* `.chezmoiroot` makes `home` the chezmoi source state, mirroring `$HOME` with chezmoi's `dot_`, `private_`, `executable_`, `modify_` and `.tmpl` naming,
* `home/.chezmoi.toml.tmpl` asks the machine data at `chezmoi init`: `role` (`desktop` or `server`), `runtimes` (bool), git `name` and `email`,
* `home/.chezmoiscripts` run scripts, `run_onchange_` with a hash comment of each input they read, so they rerun when it changes,
* `home/.packages` package lists read by the packages script: `Brewfile`, `apt.txt`, `apt-desktop.txt`, `openbsd.txt`,
* `home/.chezmoiexternal.toml.tmpl` downloaded files: powerlevel10k and the MesloLGS fonts,
* `home/.chezmoiignore` per OS and per machine data exclusions,
* `install`, `configure`, `update`, `uninstall` scripts run by hand, for software only some machines need,
* `common.sh` helpers for those scripts: `SH_DIR`, `is_installed`, `is_os`,
* `backup` backup scripts for specific OSes,
* `test` runs of the setup in Debian containers and a macOS Tart VM,
* root markdown files, per-machine setup walkthroughs.

## Shell initialization

* `home/dot_profile` login shells, environment only, written to `~/.profile` and sourced by `~/.config/zsh/.zprofile`,
* `home/dot_config/sh/profile.d/*` sourced by the profile, numbered, mainly path entries,
* `home/dot_config/sh/rc.d/*` sourced by interactive shells, bash skips the `zsh*` files,
* `home/dot_bashrc`, `home/dot_config/zsh/dot_zshrc` interactive configuration of each shell.

A software needing shell setup gets a file in `profile.d` when it must be reachable outside an interactive shell, and one in `rc.d` for its shell function or completions. Each file returns early when the software is absent, or is excluded in `.chezmoiignore`.

mise follows that split: `profile.d/20-mise.sh` puts its shims on the path, so hooks, launchd jobs, systemd units and GUI applications resolve the right `python`, `java` or `node`, while `rc.d/mise.sh` runs `mise activate` for the shell.

Everything under `home/dot_config/sh` and `home/dot_profile` must be POSIX and work in dash, bash and zsh, as all three source it. Shell specific syntax belongs in `home/dot_bashrc` or `home/dot_config/zsh`.

## Script conventions

Run scripts in `home/.chezmoiscripts`:

* `#!/bin/sh`, then `set -eu`,
* wrap the whole script in a template condition when it only applies to some machines, chezmoi skips an empty script,
* stay idempotent: a new machine, or `chezmoi state delete-bucket --bucket=scriptState`, runs them all again.

Scripts run by hand:

* `#!/usr/bin/env sh`, then `set -eu`, then `. "$(dirname "$0")/../common.sh"`,
* a `bash` or `zsh` shebang only when the script needs their syntax,
* branch on the OS with `is_os Darwin` or `is_os Linux && is_installed apt`,
* install self-contained vendor bundles into `$HOME/.local/opt/<software>` and link their launcher into `$HOME/.local/bin`,
* detect the architecture with `uname -m`, handling both `aarch64` and `arm64`.

## XDG base directories

The profile exports the base directories with a `${VAR:-default}` fallback so that an inherited value is never overridden, then the per software variables, alphabetically. Creating directories belongs in `home/.chezmoiscripts/run_onchange_before_00-xdg-directories.sh`, not in the profile, and is only needed for softwares which do not create their own.

macOS GUI applications inherit their environment from launchd rather than from the profile, so these variables only reach softwares started from a terminal.

## Checks

```sh
sh -n home/dot_profile
dash -eu -c '. ./home/dot_profile'
zsh -n home/dot_config/zsh/dot_zshrc
test/linux-container.sh -m debian:12
```

## Commits

Conventional commit subject, no body unless the reason is not obvious, explaining why rather than what. Never hard-wrap.
