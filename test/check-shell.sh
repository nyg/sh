#!/usr/bin/env sh
#
# Usage:
#   test/check-shell.sh desktop|server true|false

set -u

role=$1
runtimes=$2
status=0

echo "==> zsh startup output"
if [ "$(uname)" = Darwin ]
then
    output=$(TERM=xterm-256color script -q /dev/null zsh -lic exit < /dev/null 2>&1)
else
    output=$(TERM=xterm-256color script -qec 'zsh -lic exit' /dev/null < /dev/null 2>&1)
fi
output=$(echo "$output" | tr -d '\r\b' | sed 's/\^D//g' | grep -v '^[[:space:]]*$')
if [ -n "$output" ]
then
    echo "$output"
    status=1
fi

commands="git vim zsh chezmoi"
[ "$(uname)" = Darwin ] && commands="$commands brew gpg"
[ "$runtimes" = true ] && commands="$commands mise node pnpm python"
[ "$runtimes" = true ] && [ "$role" = desktop ] && commands="$commands java vtsls"

for cmd in $commands
do
    echo "==> $cmd"
    if command -v "$cmd"
    then
        version=$("$cmd" --version < /dev/null 2>&1) || status=1
        echo "$version" | head -n 1
    else
        echo "$cmd not found"
        status=1
    fi
done

echo "==> git identity"
git config user.name && git config user.email || status=1

echo "==> powerlevel10k"
[ -r "$XDG_DATA_HOME/zsh/powerlevel10k/powerlevel10k.zsh-theme" ] || status=1

echo "==> rc.d in bash"
bash -ic 'alias gs' < /dev/null 2> /dev/null || status=1

exit $status
