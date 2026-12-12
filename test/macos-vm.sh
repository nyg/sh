#!/usr/bin/env sh

set -eu

usage()
{
    echo "Usage: $0 [-b] [-s disk-size-gb] [-k] [base-vm]" >&2
    exit 1
}

full_brewfile=0
disk_size=100
keep=0

while getopts bs:k opt
do
    case $opt in
        b) full_brewfile=1 ;;
        s) disk_size=$OPTARG ;;
        k) keep=1 ;;
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
[ $# -le 1 ] || usage

base=${1:-mac27}
repo_dir=$(cd "$(dirname "$0")/.." && pwd)
vm=sh-test-$(date +%Y%m%d-%H%M%S)
log_dir="$repo_dir/test/logs/$vm"
work_dir=$(mktemp -d /tmp/sh-test.XXXXXX)
ip=
passed=0
failed=0

mkdir -p "$log_dir"

# Cirrus Labs images have an admin user whose password is admin.
printf '#!/bin/sh\necho admin\n' > "$work_dir/askpass"
chmod +x "$work_dir/askpass"

vm_ssh()
{
    SSH_ASKPASS="$work_dir/askpass" SSH_ASKPASS_REQUIRE=force ssh \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o LogLevel=ERROR \
        -o PubkeyAuthentication=no \
        -o ConnectTimeout=5 \
        -o ServerAliveInterval=30 \
        -o ControlMaster=auto \
        -o ControlPath="$work_dir/ssh.sock" \
        -o ControlPersist=yes \
        "admin@$ip" "$@"
}

cleanup()
{
    [ -n "$ip" ] && vm_ssh -O exit >/dev/null 2>&1 || true

    if [ $keep -eq 1 ]
    then
        echo "VM $vm kept running: ssh admin@$ip (password admin)"
        echo "Remove it with: tart stop $vm && tart delete $vm"
    else
        tart stop "$vm" >/dev/null 2>&1 || true
        tart delete "$vm" >/dev/null 2>&1 || true
    fi

    rm -rf "$work_dir"
}

trap cleanup EXIT
trap 'exit 130' INT TERM

step()
{
    name=$1
    command=$2
    input=${3:-/dev/null}
    log="$log_dir/$(printf '%02d' $((passed + failed + 1)))-$(echo "$name" | tr ' /' '--').log"
    start=$(date +%s)

    printf '%-24s ' "$name"
    if vm_ssh "$command" < "$input" > "$log" 2>&1
    then
        passed=$((passed + 1))
        echo "ok ($(($(date +%s) - start))s)"
    else
        failed=$((failed + 1))
        echo "FAILED ($(($(date +%s) - start))s), see $log"
        tail -n 5 "$log" | sed 's/^/    /'
    fi
}

# Each step runs in a new login zsh, so it sees what previous steps added to the profile.
in_login_shell()
{
    echo "NONINTERACTIVE=1 zsh -lc '$1'"
}

echo "Cloning $base into ${vm}…"
tart clone "$base" "$vm"
tart set "$vm" --disk-size "$disk_size"

echo Booting…
tart run --no-graphics "$vm" > "$log_dir/tart-run.log" 2>&1 &
ip=$(tart ip --wait 180 "$vm")

echo "Waiting for SSH on ${ip}…"
tries=0
until vm_ssh true < /dev/null 2>/dev/null
do
    tries=$((tries + 1))
    if [ $tries -ge 60 ]
    then
        echo "Could not connect to $ip, check that your terminal has the Local Network permission" >&2
        exit 1
    fi
    sleep 2
done

echo Copying checkout to the VM…
COPYFILE_DISABLE=1 tar -C "$repo_dir" --no-xattrs --exclude .git --exclude .claude --exclude test/logs --exclude .DS_Store -cf - . \
    | vm_ssh 'mkdir -p "$HOME/.local/share/chezmoi" && tar -C "$HOME/.local/share/chezmoi" -xf -'

if [ $full_brewfile -eq 0 ]
then
    printf 'brew "chezmoi"\nbrew "gnupg"\nbrew "jq"\nbrew "mise"\nbrew "pinentry-mac"\n' \
        | vm_ssh 'cat > "$HOME/.local/share/chezmoi/home/.packages/Brewfile"'
fi

chezmoi=/opt/homebrew/bin/chezmoi

echo "Running steps, logs in $log_dir"
step "install Homebrew" 'NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
step "install chezmoi" "$(in_login_shell '/opt/homebrew/bin/brew install chezmoi')"
step "chezmoi init --apply" "$(in_login_shell "$chezmoi init --apply --promptChoice \"Machine role=desktop\" --promptBool \"Install language runtimes with mise=true\" --promptString \"Git user name=Test User,Git user email=test@example.com\"")"
step "second apply runs nothing" "$(in_login_shell "output=\$($chezmoi apply --verbose 2>&1); echo \"\$output\"; [ -z \"\$output\" ]")"
step "chezmoi verify" "$(in_login_shell "$chezmoi verify")"
step "shell check" "$(in_login_shell 'sh "$HOME/.local/share/chezmoi/test/check-shell.sh" desktop true')"

echo
echo "$passed passed, $failed failed, logs in $log_dir"
[ $failed -eq 0 ]
