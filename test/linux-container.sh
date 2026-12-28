#!/usr/bin/env sh

set -eu

usage()
{
    echo "Usage: $0 [-m] [-p platform] [-k] [image]" >&2
    exit 1
}

migrate=0
platform=linux/arm64
keep=0

while getopts mp:k opt
do
    case $opt in
        m) migrate=1 ;;
        p) platform=$OPTARG ;;
        k) keep=1 ;;
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
[ $# -le 1 ] || usage

image=${1:-debian:13}
arch=${platform#linux/}
repo_dir=$(cd "$(dirname "$0")/.." && pwd)
container=sh-test-$(date +%Y%m%d-%H%M%S)
log_dir="$repo_dir/test/logs/$container"
comtrya_version=$(sed -n 's/.*COMTRYA_VERSION:-\(v[0-9.]*\)}.*/\1/p' "$repo_dir/install.sh")
ghostty=1
[ "$image" != debian:12 ] || ghostty=0
passed=0
failed=0

case $arch in
    arm64) comtrya_arch=aarch64 ;;
    amd64) comtrya_arch=x86_64 ;;
    *) usage ;;
esac

mkdir -p "$log_dir"

cleanup()
{
    if [ $keep -eq 1 ]
    then
        echo "Container $container kept running: docker exec -it -u user $container bash -l"
        echo "Remove it with: docker rm -f $container"
    else
        docker rm -f "$container" > /dev/null 2>&1 || true
    fi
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
    if docker exec -u user -e USER=user -e SHELL=/bin/bash -w /home/user "$container" bash -lc "$command" < /dev/null > "$log" 2>&1
    then
        passed=$((passed + 1))
        echo "ok ($(($(date +%s) - start))s)"
    else
        failed=$((failed + 1))
        echo "FAILED ($(($(date +%s) - start))s), see $log"
        tail -n 5 "$log" | sed 's/^/    /'
    fi
}

echo "Building sh-setup for $platform…"
mkdir -p "$repo_dir/setup/target/linux-$arch"
docker run --rm --platform "$platform" \
    -v "$repo_dir/setup:/src:ro" \
    -v "$repo_dir/setup/target/linux-$arch:/target" \
    -v "sh-setup-cargo-$arch:/usr/local/cargo/registry" \
    -e CARGO_TARGET_DIR=/target -w /src \
    rust:alpine sh -c 'apk add -q musl-dev && cargo build --release --locked --quiet' > "$log_dir/build.log" 2>&1

echo "Starting $image as ${container}…"
docker run -d --name "$container" --platform "$platform" "$image" sleep infinity > /dev/null
docker exec "$container" sh -c 'apt-get update -qq \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates curl git sudo > /dev/null \
    && useradd -m -s /bin/bash user \
    && echo "user ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/user' > "$log_dir/setup.log" 2>&1

if [ $migrate -eq 1 ]
then
    step "old layout" 'git clone -q --depth 1 --branch old-layout https://github.com/nyg/sh.git "$HOME/.user-sh" \
        && cd "$HOME/.user-sh" \
        && ./configure/xdg.sh \
        && ./configure/bash.sh \
        && printf "Old Name\nold@example.com\n" | bash -lc ./configure/git.sh \
        && bash -lc ./configure/vim.sh \
        && echo "//registry.npmjs.org/:_authToken=npm_fake" >> etc/npm/npmrc \
        && mkdir -p "$HOME/.config/npm" \
        && ln -s "$HOME/.user-sh/etc/npm/npmrc" "$HOME/.config/npm/npmrc" \
        && ln -s "$HOME/.user-sh/etc/git/config" "$HOME/.user-sh/backup/link" \
        && { git status --porcelain && git diff; } > "$HOME/old-checkout.before"'
fi

COPYFILE_DISABLE=1 tar -C "$repo_dir" --no-xattrs -cf - catalog.yaml recipes \
    | docker exec -i -u user "$container" sh -c 'mkdir -p "$HOME/.local/share/sh" "$HOME/.local/bin" && tar -C "$HOME/.local/share/sh" -xf -'
docker cp "$repo_dir/setup/target/linux-$arch/release/sh-setup" "$container:/home/user/.local/bin/sh-setup"
docker exec -u user "$container" sh -c 'touch "$HOME/.local/bin/h2shell.sh" "$HOME/.local/bin/apt-update.sh"'
docker exec "$container" sh -c 'for command in systemctl loginctl
    do
        printf "#!/bin/sh\necho \"$command \$*\" >> /tmp/systemd.log\n" > /usr/local/bin/$command
        chmod +x /usr/local/bin/$command
    done
    install -m 666 /dev/null /tmp/systemd.log'
docker exec "$container" chown -R user /home/user/.local
docker exec -i -u user "$container" sh -c 'mkdir -p "$HOME/.config/sh" && cat > "$HOME/.config/sh/selection.yaml"' <<'EOF'
selected:
- zsh
- fonts
- vim
- git
- gitdeck
- restic
- ssh
- gpg
- tools
- eza
- node
- python
- ghostty
- scripts.apt-update.sh
- scripts.oprt.sh
- scripts.portainer.sh
applied:
- sh
- tools
EOF
[ $ghostty -eq 1 ] || docker exec -u user "$container" sed -i '/^- ghostty$/d' /home/user/.config/sh/selection.yaml

echo "Running steps, logs in $log_dir"
step "install comtrya" "curl -fsSL -o \$HOME/.local/bin/comtrya https://github.com/comtrya/comtrya/releases/download/$comtrya_version/comtrya-$comtrya_arch-unknown-linux-gnu && chmod +x \$HOME/.local/bin/comtrya"
step "sh-setup apply" '$HOME/.local/bin/sh-setup apply'
step "second sh-setup apply" '$HOME/.local/bin/sh-setup apply'
step "scripts picked" 'test -x "$HOME/.local/bin/portainer.sh" && test -x "$HOME/.local/bin/oprt.sh" && test ! -e "$HOME/.local/bin/h2shell.sh" && test ! -e "$HOME/.local/bin/apt-update.sh"'
step "gitdeck" 'test -s "$HOME/.local/opt/gitdeck/dist/server.js" && grep -qx "systemctl --user restart gitdeck.service" /tmp/systemd.log'
[ $ghostty -eq 0 ] || step "ghostty" 'dpkg -s ghostty > /dev/null'
step "restic set up" 'sudo test -f /etc/restic/env && test "$(sudo stat -c %a /etc/restic)" = 700 && grep -qx "systemctl enable --now restic-host.timer" /tmp/systemd.log && ! sudo restic-host snapshots > "$HOME/out" 2>&1 && grep "Set RESTIC_REPOSITORY in /etc/restic/env" "$HOME/out"'
step "restic backup" 'mkdir -p "$HOME/data/skipped" && echo one > "$HOME/data/file" && touch "$HOME/data/skipped/file" \
    && sudo sh -c "echo RESTIC_REPOSITORY=/var/backups/restic > /etc/restic/env && echo secret > /etc/restic/password && echo $HOME/data > /etc/restic/paths && echo $HOME/data/skipped > /etc/restic/excludes && mkdir /etc/restic/before.d && printf \"#!/bin/sh\necho hook > $HOME/data/hook\n\" > /etc/restic/before.d/hook && chmod +x /etc/restic/before.d/hook" \
    && sudo restic-host init && sudo restic-host backup && echo two > "$HOME/data/file" && sudo restic-host backup && sudo restic-host backup && sudo restic-host check && test "$(sudo restic-host snapshots --json | jq length)" -lt 3'
step "restic restore" 'rm -rf "$HOME/data" && sudo restic-host restore latest --target / --include "$HOME/data" && grep -qx two "$HOME/data/file" && grep -qx hook "$HOME/data/hook" && test ! -e "$HOME/data/skipped" && test "$(stat -c %U "$HOME/data/file")" = user'
step "restic hook that fails" 'sudo sh -c "printf \"#!/bin/sh\nexit 1\n\" > /etc/restic/before.d/hook" && ! sudo restic-host backup && test "$(sudo restic-host ls latest | grep -c "/data/file$")" -eq 1'
step "fonts" 'test "$(fc-list | grep -c "MesloLGS NF")" -eq 4 && for s in Regular Bold Italic "Bold Italic"; do test -s "$HOME/.local/share/fonts/MesloLGS NF $s.ttf" || exit 1; done'
step "broken clone replaced" 'd="$HOME/.local/share/zsh/powerlevel10k" && find "$d" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} + && test ! -e "$d/powerlevel10k.zsh-theme" && $HOME/.local/bin/sh-setup apply && test -f "$d/powerlevel10k.zsh-theme"'
step "killed comtrya reported" 'mkdir -p "$HOME/fake" && printf "#!/bin/sh\nkill -ILL \$\$\n" > "$HOME/fake/comtrya" && chmod +x "$HOME/fake/comtrya" && ! PATH="$HOME/fake:$PATH" $HOME/.local/bin/sh-setup apply > "$HOME/fake/out" 2>&1 && grep "comtrya was killed by signal: 4" "$HOME/fake/out"'
step "cli tools carried over" 'dpkg -s curl htop jq tree unzip > /dev/null && for t in curl htop jq tree unzip; do sed -n "/^selected:/,/^[a-z]/p" "$HOME/.config/sh/selection.yaml" | grep -qx -- "- $t" || exit 1; done'
step "l uses eza" '{ if apt-cache show eza > /dev/null 2>&1; then dpkg -s eza > /dev/null; else test -x "$HOME/.local/bin/eza"; fi; } && bash -lic "alias l" 2>/dev/null | grep -q "eza -lagF" && zsh -lic "l /" | grep -q "usr/"'
step "split recipes selected" 'f="$HOME/.config/sh/selection.yaml" && grep -q "^known:" "$f" && sed -n "/^selected:/,/^[a-z]/p" "$f" | grep -qx -- "- bash" && sed -n "/^selected:/,/^[a-z]/p" "$f" | grep -qx -- "- aliases"'
step "login shell is zsh" 'test "$(getent passwd user | cut -d: -f7)" = /usr/bin/zsh'
step "zsh starts quietly" 'test -z "$(TERM=xterm-256color script -qec "zsh -lic exit" /dev/null | tr -d "\r")"'
step "runtimes" 'zsh -lc "node --version && pnpm --version"'
step "python follows .python-version" 'mkdir -p "$HOME/pv" && echo 3.14 > "$HOME/pv/.python-version" && zsh -lc "mise install -q python@3.14 && cd \"$HOME/pv\" && python3 --version" | grep -q "^Python 3\.14\." && zsh -lc "python3 --version" | grep -qv "^Python 3\.14\."'
step "login path" 'zsh -lc "echo \$PATH" | grep -E "^$HOME/.local/share/mise/shims:$HOME/.local/bin:.*:/usr/sbin(:|$)"'
step "bash login path" 'bash -lc "echo \$PATH" | grep -E "^$HOME/.local/share/mise/shims:$HOME/.local/bin:.*:/usr/sbin(:|$)"'
step "bash starts quietly" 'test -z "$(TERM=xterm-256color script -qec "bash -lic :" /dev/null | tr -d "\r")"'
step "no login message" 'test -f "$HOME/.hushlogin"'
step "env in login sh" 'test "$(sh -lc "echo \$GNUPGHOME")" = "$HOME/.local/share/gnupg" && sh -lc "echo \$VIMINIT" | grep -q vimrc && sh -lc "echo \$EDITOR" | grep -qx vim && test ! -e "$HOME/.config/sh/rc.d/vimenv.sh"'
step "bash reads rc.d" 'bash -lic "alias l gs && type mise" 2>/dev/null | grep -q "mise is a function" && ! bash -lic "alias hist" 2>/dev/null'
step "go back to older versions" 'git -C "$HOME/.local/share/zsh/powerlevel10k" fetch -q --depth=2 \
    && for d in share/zsh/powerlevel10k opt/gitdeck; do git -C "$HOME/.local/$d" reset -q --hard HEAD~1 && git -C "$HOME/.local/$d" rev-parse HEAD || exit 1; done > "$HOME/old-commits" \
    && new=$(mise current pnpm) && old=$(mise ls-remote pnpm@${new%%.*} | grep -v "[a-z]" | grep -B1 -x "$new" | head -n 1) && test "$old" != "$new" \
    && mise install -q "pnpm@$old" && mise uninstall -q "pnpm@$new" && echo "$old" > "$HOME/old-pnpm" \
    && { test ! -e "$HOME/.local/bin/eza" || printf "#!/bin/sh\necho old\n" > "$HOME/.local/bin/eza"; } && touch "$HOME/before"'
step "apply keeps the versions" '$HOME/.local/bin/sh-setup apply \
    && for d in share/zsh/powerlevel10k opt/gitdeck; do git -C "$HOME/.local/$d" rev-parse HEAD; done | diff "$HOME/old-commits" - \
    && test -z "$(find "$HOME/.local/opt/gitdeck/dist/server.js" -newer "$HOME/before")" \
    && test "$(zsh -lc "pnpm --version")" = "$(cat "$HOME/old-pnpm")" \
    && { test ! -e "$HOME/.local/bin/eza" || eza | grep -qx old; }'
step "upgrade from the list" '{ sleep 2; printf a; sleep 1; printf " "; sleep 1; printf "\r"; } | script -qec "stty rows 40 cols 120; $HOME/.local/bin/sh-setup upgrade --dry-run" "$HOME/list" > /dev/null && test "$(grep -c "Upgrading .*(dry run)" "$HOME/list")" -eq 1 && grep "Upgrading System packages (dry run)" "$HOME/list"'
step "upgrade by name" ': > /tmp/systemd.log && $HOME/.local/bin/sh-setup upgrade eza gitdeck mise node python zsh \
    && for d in share/zsh/powerlevel10k opt/gitdeck; do test "$(git -C "$HOME/.local/$d" rev-parse HEAD)" = "$(git -C "$HOME/.local/$d" ls-remote origin HEAD | cut -f1)" || exit 1; done \
    && test -n "$(find "$HOME/.local/opt/gitdeck/dist/server.js" -newer "$HOME/before")" && grep -qx "systemctl --user restart gitdeck.service" /tmp/systemd.log \
    && test "$(zsh -lc "pnpm --version")" != "$(cat "$HOME/old-pnpm")" && eza --version | grep "^v0"'
step "upgrade system packages" 'sudo touch /var/run/reboot-required && script -qec "$HOME/.local/bin/sh-setup upgrade apt" "$HOME/apt" > /dev/null && grep "newly installed" "$HOME/apt" && grep "Reboot required" "$HOME/apt"'
step "upgrade of an unknown recipe" '! $HOME/.local/bin/sh-setup upgrade htop > "$HOME/out" 2>&1 && grep "no upgrade for htop here, choose from: apt, " "$HOME/out"'
step "unselect bash, vim, ghostty, oprt.sh" 'sed -i "/^selected:/,/^[a-z]/{/^- bash$/d;/^- vim$/d;/^- ghostty$/d;/^- scripts.oprt.sh$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply'
step "unselect curl, eza, htop, tree" 'sed -i "/^selected:/,/^[a-z]/{/^- curl$/d;/^- eza$/d;/^- htop$/d;/^- tree$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply'
step "unselect restic" 'sed -i "/^selected:/,/^[a-z]/{/^- restic$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply && test ! -e /usr/local/sbin/restic-host && test ! -e /etc/systemd/system/restic-host.timer && sudo grep -qx secret /etc/restic/password && ! dpkg-query -W -f="\${Status}" restic 2>/dev/null | grep -q "ok installed"'
step "eza, htop and tree removed" '! dpkg-query -W -f="\${Status}\n" eza htop tree 2>/dev/null | grep -q "ok installed" && test ! -e "$HOME/.local/bin/eza" && dpkg -s curl jq unzip > /dev/null && zsh -lic "alias l" | grep -q "ls -AFl"'
step "apply that fails midway" 'sed -i "s/^selected:$/&\n- htop/" "$HOME/.config/sh/selection.yaml" && printf "#!/bin/sh\n$HOME/.local/bin/comtrya \"\$@\"\nexit 1\n" > "$HOME/fake/comtrya" && ! PATH="$HOME/fake:$PATH" $HOME/.local/bin/sh-setup apply && dpkg -s htop > /dev/null'
step "its recipe is uninstalled" 'sed -i "/^selected:/,/^[a-z]/{/^- htop$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply && ! dpkg-query -W -f="\${Status}" htop 2>/dev/null | grep -q "ok installed"'
step "ghostty and oprt.sh removed" '! dpkg-query -W -f="\${Status}" ghostty 2>/dev/null | grep -q "ok installed" && test ! -e "$HOME/.local/bin/oprt.sh" && test -x "$HOME/.local/bin/portainer.sh"'
step "bash config removed, bash kept" 'test ! -e "$HOME/.bashrc" && test ! -e "$HOME/.bash_profile" && test ! -e "$HOME/.inputrc" && test -e "$HOME/.local/state/bash/history" && dpkg -s bash bash-completion > /dev/null'
step "vim and its config removed" '! dpkg-query -W -f="\${Status}" vim 2>/dev/null | grep -q "ok installed" && test ! -e "$HOME/.config/vim" && test ! -e "$HOME/.config/sh/profile.d/30-vim.sh" && test -z "$(sh -lc "echo \$EDITOR")"'

if [ $migrate -eq 1 ]
then
    step "no links into old checkout" 'test -z "$(find "$HOME" -maxdepth 4 -path "$HOME/.user-sh" -prune -o -type l -lname "$HOME/.user-sh/*" -print)"'
    step "old checkout untouched" 'cd "$HOME/.user-sh" && test -L backup/link && { git status --porcelain && git diff; } | diff "$HOME/old-checkout.before" -'
    step "npm token kept" 'grep -q _authToken=npm_fake "$HOME/.config/npm/npmrc" && grep -qx save-exact=true "$HOME/.config/npm/npmrc"'
fi

branch=$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD)
step "sh-setup update" "SH_BRANCH=$branch \$HOME/.local/bin/sh-setup update && test -f \$HOME/.local/share/sh/install.sh && \$HOME/.local/bin/sh-setup --help >/dev/null"

echo
echo "$passed passed, $failed failed, logs in $log_dir"
[ $failed -eq 0 ]
