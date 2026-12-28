#!/usr/bin/env sh

set -eu

usage()
{
    echo "Usage: $0 [-k] [base-vm]" >&2
    exit 1
}

keep=0

while getopts k opt
do
    case $opt in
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
comtrya_version=$(sed -n 's/.*COMTRYA_VERSION:-\(v[0-9.]*\)}.*/\1/p' "$repo_dir/install.sh")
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
    log="$log_dir/$(printf '%02d' $((passed + failed + 1)))-$(echo "$name" | tr ' /' '--').log"
    start=$(date +%s)
    printf '%-28s ' "$name"
    if vm_ssh "zsh -lc '$command'" < /dev/null > "$log" 2>&1
    then
        passed=$((passed + 1))
        echo "ok ($(($(date +%s) - start))s)"
    else
        failed=$((failed + 1))
        echo "FAILED ($(($(date +%s) - start))s), see $log"
        tail -n 5 "$log" | sed 's/^/    /'
    fi
}

echo Building sh-setup…
(cd "$repo_dir/setup" && cargo build --release --quiet)

echo "Cloning $base into ${vm}…"
tart clone "$base" "$vm"
tart set "$vm" --disk-size 100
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

echo Copying the checkout and sh-setup to the VM…
COPYFILE_DISABLE=1 tar -C "$repo_dir" --no-xattrs -cf - catalog.yaml recipes \
    | vm_ssh 'mkdir -p "$HOME/.local/share/sh" "$HOME/.local/bin" && tar -C "$HOME/.local/share/sh" -xf -'
vm_ssh 'cat > "$HOME/.local/bin/sh-setup" && chmod +x "$HOME/.local/bin/sh-setup"' < "$repo_dir/setup/target/release/sh-setup"
vm_ssh 'mkdir -p "$HOME/.config/sh" && cat > "$HOME/.config/sh/selection.yaml"' <<'EOF'
selected:
- bash
- zsh
- aliases
- vim
- git
- ssh
- gpg
- fonts
- colima
- brew-formulae.jq
- brew-formulae.tree
- brew-formulae.nyg/tap/jmxsh
- brew-casks.free-ruler
- node
- scripts.y2s.sh
EOF

echo "Running steps, logs in $log_dir"
step "install comtrya" "curl -fsSL -o \$HOME/.local/bin/comtrya https://github.com/comtrya/comtrya/releases/download/$comtrya_version/comtrya-aarch64-apple-darwin && chmod +x \$HOME/.local/bin/comtrya"
step "sh-setup apply" '$HOME/.local/bin/sh-setup apply'
step "second sh-setup apply" '$HOME/.local/bin/sh-setup apply'
step "brew packages" 'command -v jq tree jmxsh colima docker && test -d "/Applications/Free Ruler.app"'
step "no login message" 'test -f "$HOME/.hushlogin"'
step "login shell and runtimes" 'test "$SHELL" = /bin/zsh && node --version && pnpm --version'
step "gpg and ssh" 'test "$GNUPGHOME" = "$HOME/.local/share/gnupg" && grep -q pinentry-mac "$HOME/.local/share/gnupg/gpg-agent.conf" && ssh -G example.com | grep -q "identitiesonly yes"'
step "fonts" 'for s in Regular Bold Italic "Bold Italic"; do test -s "$HOME/Library/Fonts/MesloLGS NF $s.ttf" || exit 1; done'
step "powerlevel10k" 'test -f "$HOME/.local/share/zsh/powerlevel10k/powerlevel10k.zsh-theme"'
step "bash reads rc.d" 'bash -lic "alias l gs dps brewery" 2>/dev/null && ! bash -lic "alias hist" 2>/dev/null'
step "scripts picked" 'test -x "$HOME/.local/bin/y2s.sh" && test ! -e "$HOME/.local/bin/oprt.sh"'
step "vim is the editor" 'test "$EDITOR" = vim && test -n "$VIMINIT"'
step "upgrade by name" 'd="$HOME/.local/share/zsh/powerlevel10k" && git -C "$d" fetch -q --depth=2 && git -C "$d" reset -q --hard HEAD~1 && $HOME/.local/bin/sh-setup upgrade mise node zsh && test "$(git -C "$d" rev-parse HEAD)" = "$(git -C "$d" ls-remote origin HEAD | cut -f1)"'
step "upgrade Homebrew packages" '$HOME/.local/bin/sh-setup upgrade brew && test -z "$(brew outdated)"'
step "unselect vim" 'sed -i "" "/^selected:/,/^[a-z]/{/^- vim$/d;}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply'
step "vim config removed, vim kept" 'test ! -e "$HOME/.config/vim" && test -z "$EDITOR" && test -x /usr/bin/vim'

echo
echo "$passed passed, $failed failed, logs in $log_dir"
[ $failed -eq 0 ]
