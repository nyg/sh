#!/bin/sh
set -eu

recipes=$(cd "$(dirname "$0")" && pwd)/recipes
backup=$HOME/.local/state/sh/backup

usage() {
    echo "Usage: $0 [sh | bash | zsh | aliases | vim]..." >&2
    echo "Copies the configuration of the given recipes, or of all of them." >&2
    exit 1
}

copy() {
    from=$recipes/$1
    to=$HOME/$2
    if [ ! -h "$to" ] && cmp -s "$from" "$to"; then
        return
    fi
    if [ -e "$to" ] && [ ! -e "$backup/$2" ]; then
        mkdir -p "$(dirname "$backup/$2")"
        cp -p "$to" "$backup/$2"
        echo "$2, previous file in $backup/$2"
    else
        echo "$2"
    fi
    mkdir -p "$(dirname "$to")"
    rm -f "$to"
    cp "$from" "$to"
}

copy_sh() {
    mkdir -p "$HOME/.local/bin" "$HOME/.local/state/less" "$HOME/.local/state/node"
    copy sh/profile .profile
    copy sh/hushlogin .hushlogin
    copy sh/profile.d/01-local-path.sh .config/sh/profile.d/01-local-path.sh
}

copy_bash() {
    mkdir -p "$HOME/.local/state/bash"
    copy bash/bash_profile .bash_profile
    copy bash/bashrc .bashrc
    copy bash/inputrc .inputrc
}

copy_zsh() {
    mkdir -p "$HOME/.local/state/zsh"
    copy zsh/zshenv .zshenv
    copy zsh/zshenv-zdotdir .config/zsh/.zshenv
    copy zsh/zprofile .config/zsh/.zprofile
    copy zsh/zshrc .config/zsh/.zshrc
    copy zsh/p10k/instant-prompt.zsh .config/zsh/p10k/instant-prompt.zsh
    copy zsh/p10k/prompt-lean.zsh .config/zsh/p10k/prompt-lean.zsh
    copy zsh/zsh-aliases.sh .config/sh/rc.d/zsh-aliases.sh
}

copy_aliases() {
    copy aliases/rc.sh .config/sh/rc.d/aliases.sh
}

copy_vim() {
    mkdir -p "$HOME/.cache/vim"
    copy vim/vimrc .config/vim/vimrc
    copy vim/profile.sh .config/sh/profile.d/30-vim.sh
}

[ $# -gt 0 ] || set -- bash zsh aliases vim

for recipe; do
    case $recipe in
        sh | bash | zsh | aliases | vim) ;;
        *) usage ;;
    esac
done

copy_sh
for recipe; do
    copy_"$recipe"
done
