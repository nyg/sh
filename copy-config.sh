#!/bin/sh
set -eu

recipes=$(cd "$(dirname "$0")" && pwd)/recipes
backup=$HOME/.local/state/sh/backup
ports=/opt/local/bin

usage() {
    echo "Usage: $0 [sh | bash | zsh | aliases | vim | git]..." >&2
    echo "Copies the configuration of the given recipes, or of all of them." >&2
    exit 1
}

copy() {
    case $1 in
        /*) from=$1 ;;
        *) from=$recipes/$1 ;;
    esac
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
    copy sh/profile.d/10-ports.sh .config/sh/profile.d/10-ports.sh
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
    p10k=$HOME/.local/share/zsh/powerlevel10k
    if [ -x $ports/zsh ] && [ -x $ports/git ] && [ ! -f "$p10k/powerlevel10k.zsh-theme" ]; then
        rm -rf "$p10k"
        $ports/git clone -q --depth=1 https://github.com/romkatv/powerlevel10k.git "$p10k"
    fi
}

copy_aliases() {
    copy aliases/rc.sh .config/sh/rc.d/aliases.sh
}

copy_vim() {
    mkdir -p "$HOME/.cache/vim"
    copy vim/vimrc .config/vim/vimrc
    copy vim/profile.sh .config/sh/profile.d/30-vim.sh
}

copy_git() {
    rendered=$HOME/.local/state/sh/git-config
    mkdir -p "$HOME/.local/state/sh"
    sed -e '/{%.*== "omarchy"/,/{%.*endif/d' -e '/{%.*registered/,/{%.*endif/d' -e '/{%/d' \
        -e 's/{{.*value="\([^"]*\)".*}}/\1/' "$recipes/git/config" > "$rendered"
    copy "$rendered" .config/git/config
    rm "$rendered"
    copy git/global-ignore .config/git/global-ignore
    copy git/rc.sh .config/sh/rc.d/git.sh
}

if [ $# -eq 0 ]; then
    set -- bash zsh aliases vim
    [ ! -x $ports/git ] || set -- "$@" git
fi

for recipe; do
    case $recipe in
        sh | bash | zsh | aliases | vim | git) ;;
        *) usage ;;
    esac
done

copy_sh
for recipe; do
    copy_"$recipe"
done
