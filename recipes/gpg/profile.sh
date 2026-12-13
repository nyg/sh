[ -d "$XDG_DATA_HOME/gnupg" ] || return 0

export GNUPGHOME="$XDG_DATA_HOME"/gnupg
