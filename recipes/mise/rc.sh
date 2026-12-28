command -v mise > /dev/null 2>&1 || return 0
# Omarchy's bashrc has activated it already.
command -v _mise_hook > /dev/null 2>&1 && return 0

if [ -n "${ZSH_VERSION:-}" ]
then
    eval "$(mise activate zsh)"
elif [ -n "${BASH_VERSION:-}" ]
then
    eval "$(mise activate bash)"
fi
