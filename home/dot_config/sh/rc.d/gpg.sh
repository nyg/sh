[ -d "${XDG_DATA_HOME:-$HOME/.local/share}/gnupg" ] || return 0

export GNUPGHOME="${XDG_DATA_HOME:-$HOME/.local/share}"/gnupg
export GPG_TTY=$(tty)
