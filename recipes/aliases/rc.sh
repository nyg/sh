is_os() {
    [ "$(uname)" = "$1" ]
}

is_installed() {
    command -v "$1" >/dev/null 2>&1
}

#
# OS Specific

if is_os Linux
then
    alias l='LC_COLLATE=C ls -AFl --color=auto --group-directories-first --si'
    alias open='xdg-open'
    alias d64='base64 -d <<< '

elif is_os Darwin
then
    alias d64='base64 -D <<< '
    is_installed gls && alias ll='LC_COLLATE=C gls -AFl --color=auto --group-directories-first --si'
    is_installed bat && alias cat='bat'
    [ -d /Applications/Typora.app ] && alias typora='open -a Typora'

    if is_installed gls
    then
        alias l=ll
    else
        alias l='ls -FAGlh'
    fi
fi

if is_installed eza
then
    alias l='eza -lagF --group-directories-first --time-style=long-iso'
fi

# utilities
alias c='clear;clear'
alias cdc='cd;c'
alias tree='tree -aCF --dirsfirst -I .git'
alias d='du -hd1 | sort -h'
alias df='df -h'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias p='echo -e "${PATH//:/\\n}"'
if diff --color "$HOME/.profile" "$HOME/.profile" >/dev/null 2>&1
then
    alias diff='diff --color -y --suppress-common-lines'
fi
alias x='exit'
alias o='open .'
alias grep='grep --color'

# Vagrant
alias vl='vagrant box list'
alias vu='vagrant up'

# Maven
if is_installed mvnd
then
    alias mvn='mvnd'
fi

alias mci='mvn clean install'
alias mcis='mvn clean install -Ddependency-check.skip=true -DskipTests -Dmaven.test.skip -Dspotbugs.skip=true -Dfindbugs.skip=true -Dpmd.skip=true -Dmaven.javadoc.skip=true -Dcheckstyle.skip=true -Djsp.compile.skip=true'
alias mcds='mvn clean deploy -Ddependency-check.skip=true -DskipTests -Dmaven.test.skip -Dspotbugs.skip=true -Dfindbugs.skip=true -Dpmd.skip=true -Dmaven.javadoc.skip=true -Dcheckstyle.skip=true -Djsp.compile.skip=true'
alias mbp='mvn buildplan:list -Dbuildplan.showLifecycles'
alias mep='mvn help:effective-pom -Dverbose'
alias mpu='mvn versions:display-property-updates | grep -- "->"'

# OpenSSL
sha() {
    # usage: sha 256 abcdef
    echo -n $2 | openssl dgst -sha$1
}

# md5
is_installed md5sum && alias md5='md5sum'

# Base64
alias b64='base64 <<< '

# sshpass
SSHPASS_FILE="$HOME/.config/sshpass/password.gpg"
if is_installed sshpass && [ -r "$SSHPASS_FILE" ]
then
    alias ssh='sshpass -f <(gpg -dq "$SSHPASS_FILE") ssh -o StrictHostKeyChecking=no'
    alias scp='sshpass -f <(gpg -dq "$SSHPASS_FILE") scp -o StrictHostKeyChecking=no'
    alias ssho='/bin/ssh'
    alias scpo='/bin/scp'
fi

# vscodium
if is_installed codium && ! is_installed code
then
    alias code='codium'
fi
