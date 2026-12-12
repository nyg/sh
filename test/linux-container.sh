#!/usr/bin/env sh

set -eu

usage()
{
    echo "Usage: $0 [-r desktop|server] [-n] [-m] [-p platform] [-k] [image]" >&2
    exit 1
}

role=server
runtimes=true
migrate=0
platform=
keep=0

while getopts r:nmp:k opt
do
    case $opt in
        r) role=$OPTARG ;;
        n) runtimes=false ;;
        m) migrate=1 ;;
        p) platform=$OPTARG ;;
        k) keep=1 ;;
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
[ $# -le 1 ] || usage

image=${1:-debian:13}
repo_dir=$(cd "$(dirname "$0")/.." && pwd)
container=sh-test-$(date +%Y%m%d-%H%M%S)
log_dir="$repo_dir/test/logs/$container"
passed=0
failed=0

mkdir -p "$log_dir"

cleanup()
{
    if [ $keep -eq 1 ]
    then
        echo "Container $container kept running: docker exec -it -u user $container zsh -l"
        echo "Remove it with: docker rm -f $container"
    else
        docker rm -f "$container" > /dev/null 2>&1 || true
    fi
}

trap cleanup EXIT
trap 'exit 130' INT TERM

as_root()
{
    docker exec -i "$container" sh -c "$1"
}

as_user()
{
    docker exec -i -u user -w /home/user -e HOME=/home/user -e USER=user -e SHELL=/bin/bash -e TERM=xterm-256color "$container" sh -c "$1"
}

step()
{
    name=$1
    command=$2
    log="$log_dir/$(printf '%02d' $((passed + failed + 1)))-$(echo "$name" | tr ' /' '--').log"
    start=$(date +%s)

    printf '%-28s ' "$name"
    if as_user "$command" < /dev/null > "$log" 2>&1
    then
        passed=$((passed + 1))
        echo "ok ($(($(date +%s) - start))s)"
    else
        failed=$((failed + 1))
        echo "FAILED ($(($(date +%s) - start))s), see $log"
        tail -n 5 "$log" | sed 's/^/    /'
    fi
}

echo "Starting $image as ${container}…"
docker run -d --name "$container" ${platform:+--platform "$platform"} "$image" sleep infinity > /dev/null

echo Creating user with passwordless sudo…
as_root 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq sudo curl git ca-certificates > /dev/null' > "$log_dir/00-setup.log" 2>&1
as_root 'useradd -m -s /bin/bash user && echo "user ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/user'

echo Copying checkout to the container…
COPYFILE_DISABLE=1 tar -C "$repo_dir" --no-xattrs --exclude .git --exclude .claude --exclude test/logs --exclude .DS_Store -cf - . \
    | as_root 'mkdir -p /home/user/.local/share/chezmoi && tar -C /home/user/.local/share/chezmoi -xf - && chown -R user /home/user/.local'

echo "Running steps, logs in $log_dir"

if [ $migrate -eq 1 ]
then
    step "old layout from master" 'git clone -q --depth 1 https://github.com/nyg/sh.git "$HOME/.user-sh" \
        && cd "$HOME/.user-sh" \
        && ./configure/xdg.sh \
        && ./configure/bash.sh \
        && printf "Old Name\nold@example.com\n" | bash -lc ./configure/git.sh \
        && bash -lc ./configure/vim.sh \
        && echo "//registry.npmjs.org/:_authToken=npm_fake" >> etc/npm/npmrc \
        && mkdir -p "$HOME/.config/npm" \
        && ln -s "$HOME/.user-sh/etc/npm/npmrc" "$HOME/.config/npm/npmrc"'
fi

step "install chezmoi" 'sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin"'
step "chezmoi init --apply" "\"\$HOME/.local/bin/chezmoi\" init --apply \
    --promptChoice 'Machine role=$role' \
    --promptBool 'Install language runtimes with mise=$runtimes' \
    --promptString 'Git user name=Test User,Git user email=test@example.com'"
step "second apply runs nothing" 'output=$("$HOME/.local/bin/chezmoi" apply --verbose 2>&1); echo "$output"; [ -z "$output" ]'
step "chezmoi verify" '"$HOME/.local/bin/chezmoi" verify'
step "shell check" "zsh -lc 'sh ~/.local/share/chezmoi/test/check-shell.sh $role $runtimes'"

if [ $migrate -eq 1 ]
then
    step "npm token kept" 'grep -q "_authToken=npm_fake" "$HOME/.config/npm/npmrc" && [ ! -L "$HOME/.config/npm/npmrc" ]'
    step "symlinks replaced" 'for f in .profile .bashrc .inputrc .config/git/config .config/vim/vimrc; do [ -f "$HOME/$f" ] && [ ! -L "$HOME/$f" ] || { echo "$f"; exit 1; }; done'
fi

echo
echo "$passed passed, $failed failed, logs in $log_dir"
[ $failed -eq 0 ]
