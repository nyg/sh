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
distribution=debian
tools="curl htop jq tree unzip"
upgrades="eza gitdeck mise node python zsh"
first_upgrade="System packages"
if [ "$image" = omarchy ]
then
    [ $migrate -eq 0 ] || usage
    image=ogarcia/archlinux
    distribution=omarchy
    tools="htop tree"
    upgrades="gitdeck node python zsh"
    first_upgrade=powerlevel10k
fi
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

on()
{
    [ "$1" != "$distribution" ] || step "$2" "$3"
}

echo "Building sh-setup for ${platform}…"
mkdir -p "$repo_dir/setup/target/linux-$arch"
docker run --rm --platform "$platform" \
    -v "$repo_dir/setup:/src:ro" \
    -v "$repo_dir/setup/target/linux-$arch:/target" \
    -v "sh-setup-cargo-$arch:/usr/local/cargo/registry" \
    -e CARGO_TARGET_DIR=/target -w /src \
    rust:alpine sh -c 'apk add -q musl-dev && cargo build --release --locked --quiet' > "$log_dir/build.log" 2>&1

echo "Starting $image as ${container}…"
docker run -d --name "$container" --platform "$platform" "$image" sleep infinity > /dev/null
if [ $distribution = omarchy ]
then
    # Omarchy's own packages, without its desktop. The image skips the
    # documentation and translations of packages, which Omarchy does not.
    docker exec "$container" bash -c 'set -e
        sed -i "/^NoExtract/d; /^\[community\]/,/^Include/d; /^\[aur\]/,/^Include/d" /etc/pacman.conf
        printf "[omarchy]\nSigLevel = Optional TrustAll\nServer = https://pkgs.omarchy.org/stable/\$arch\n" > /etc/pacman.d/omarchy.conf
        sed -i "s|^\[core\]|Include = /etc/pacman.d/omarchy.conf\n\n[core]|" /etc/pacman.conf
        pacman -Syu --noconfirm --needed base-devel bash-completion bat eza fontconfig fzf git jq less mise-bin omarchy-nvim omarchy-settings starship unzip vi zoxide
        printf "#!/bin/sh\npacman -Q \"\$@\" > /dev/null 2>&1\n" > /usr/local/bin/installed' > "$log_dir/setup.log" 2>&1
else
    docker exec "$container" sh -c 'set -e
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates curl git sudo > /dev/null
        printf "#!/bin/sh\nfor p; do dpkg-query -W -f=\"\\\${Status}\" \$p 2> /dev/null | grep -q \"ok installed\" || exit 1; done\n" > /usr/local/bin/installed' > "$log_dir/setup.log" 2>&1
fi
docker exec "$container" sh -c 'chmod +x /usr/local/bin/installed \
    && useradd -m -s /bin/bash user \
    && echo "user ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/user' >> "$log_dir/setup.log" 2>&1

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

COPYFILE_DISABLE=1 tar -C "$repo_dir" --no-xattrs -cf - catalog.yaml copy-config.sh recipes \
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
[ $ghostty -eq 0 ] || step "ghostty" 'installed ghostty'
step "restic set up" 'sudo test -f /etc/restic/env && test "$(sudo stat -c %a /etc/restic)" = 700 && grep -qx "systemctl enable --now restic-host.timer" /tmp/systemd.log && ! sudo restic-host snapshots > "$HOME/out" 2>&1 && grep "Set RESTIC_REPOSITORY in /etc/restic/env" "$HOME/out"'
step "restic backup" 'mkdir -p "$HOME/data/skipped" && echo one > "$HOME/data/file" && touch "$HOME/data/skipped/file" \
    && sudo sh -c "echo RESTIC_REPOSITORY=/var/backups/restic > /etc/restic/env && echo secret > /etc/restic/password && echo $HOME/data > /etc/restic/paths && echo $HOME/data/skipped > /etc/restic/excludes && mkdir /etc/restic/before.d && printf \"#!/bin/sh\necho hook > $HOME/data/hook\n\" > /etc/restic/before.d/hook && chmod +x /etc/restic/before.d/hook" \
    && sudo restic-host init && sudo restic-host backup && echo two > "$HOME/data/file" && sudo restic-host backup && sudo restic-host backup && sudo restic-host check && test "$(sudo restic-host snapshots --json | jq length)" -lt 3'
step "restic restore" 'rm -rf "$HOME/data" && sudo restic-host restore latest --target / --include "$HOME/data" && grep -qx two "$HOME/data/file" && grep -qx hook "$HOME/data/hook" && test ! -e "$HOME/data/skipped" && test "$(stat -c %U "$HOME/data/file")" = user'
step "restic hook that fails" 'sudo sh -c "printf \"#!/bin/sh\nexit 1\n\" > /etc/restic/before.d/hook" && ! sudo restic-host backup && test "$(sudo restic-host ls latest | grep -c "/data/file$")" -eq 1'
step "fonts" 'test "$(fc-list | grep -c "MesloLGS NF")" -eq 4 && for s in Regular Bold Italic "Bold Italic"; do test -s "$HOME/.local/share/fonts/MesloLGS NF $s.ttf" || exit 1; done'
step "broken clone replaced" 'd="$HOME/.local/share/zsh/powerlevel10k" && find "$d" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} + && test ! -e "$d/powerlevel10k.zsh-theme" && $HOME/.local/bin/sh-setup apply && test -f "$d/powerlevel10k.zsh-theme"'
step "killed comtrya reported" 'mkdir -p "$HOME/fake" && printf "#!/bin/sh\nkill -ILL \$\$\n" > "$HOME/fake/comtrya" && chmod +x "$HOME/fake/comtrya" && ! PATH="$HOME/fake:$PATH" $HOME/.local/bin/sh-setup apply > "$HOME/fake/out" 2>&1 && grep "comtrya was killed by signal: 4" "$HOME/fake/out"'
step "cli tools carried over" "installed $tools && for t in $tools; do"' sed -n "/^selected:/,/^[a-z]/p" "$HOME/.config/sh/selection.yaml" | grep -qx -- "- $t" || exit 1; done'
step "l uses eza" '{ installed eza || { ! apt-cache show eza > /dev/null 2>&1 && test -x "$HOME/.local/bin/eza"; }; } && bash -lic "alias l" 2>/dev/null | grep -q "eza -lagF" && zsh -lic "l /" | grep -q "usr/"'
step "split recipes selected" 'f="$HOME/.config/sh/selection.yaml" && grep -q "^known:" "$f" && sed -n "/^selected:/,/^[a-z]/p" "$f" | grep -qx -- "- bash" && sed -n "/^selected:/,/^[a-z]/p" "$f" | grep -qx -- "- aliases"'
on debian "copy-config.sh does the same" 'mkdir "$HOME/copy" && HOME="$HOME/copy" sh "$HOME/.local/share/sh/copy-config.sh" && cd "$HOME/copy" && find . -type f ! -name 10-ports.sh -exec cmp {} "$HOME/{}" \; > "$HOME/out" 2>&1 && ! grep . "$HOME/out"'
step "login shell is zsh" 'test "$(getent passwd user | cut -d: -f7)" = /usr/bin/zsh'
step "zsh starts quietly" 'test -z "$(TERM=xterm-256color script -qec "zsh -lic exit" /dev/null | tr -d "\r")"'
step "runtimes" 'zsh -lc "node --version && pnpm --version"'
step "python follows .python-version" 'mkdir -p "$HOME/pv" && echo 3.14 > "$HOME/pv/.python-version" && zsh -lc "mise install -q python@3.14 && cd \"$HOME/pv\" && python3 --version" | grep -q "^Python 3\.14\." && zsh -lc "python3 --version" | grep -qv "^Python 3\.14\."'
step "login path" 'zsh -lc "echo \$PATH" | grep -E "^($HOME/.local/state/omarchy/agent-accounts/bin:)?$HOME/.local/share/mise/shims:$HOME/.local/bin:.*:/usr/sbin(:|$)"'
step "bash login path" 'bash -lc "echo \$PATH" | grep -E "^($HOME/.local/state/omarchy/agent-accounts/bin:)?$HOME/.local/share/mise/shims:$HOME/.local/bin:.*:/usr/sbin(:|$)"'
step "bash starts quietly" 'test -z "$(TERM=xterm-256color script -qec "bash -lic :" /dev/null | tr -d "\r")"'
step "no login message" 'test -f "$HOME/.hushlogin"'
step "env in login sh" 'test "$(sh -lc "echo \$GNUPGHOME")" = "$HOME/.local/share/gnupg" && sh -lc "echo \$VIMINIT" | grep -q vimrc && sh -lc "echo \$EDITOR" | grep -qx vim && test ! -e "$HOME/.config/sh/rc.d/vimenv.sh"'
step "bash reads rc.d" 'bash -lic "alias l gs && type mise" 2>/dev/null | grep -q "mise is a function" && ! bash -lic "alias hist" 2>/dev/null'
step "vim reads its config" 'printf "call writefile([&number], \$HOME.\"/vimrc-read\") | qa!\n" > "$HOME/probe.vim" && TERM=xterm script -qec "sh -lc \"vim -S \$HOME/probe.vim\"" /dev/null > /dev/null && grep -qx 1 "$HOME/vimrc-read"'
on omarchy "nvim reads its own config" 'mkdir -p "$HOME/.config/probe" && echo "vim.fn.writefile({vim.env.MYVIMRC}, vim.env.HOME .. \"/init-read\")" > "$HOME/.config/probe/init.lua" && NVIM_APPNAME=probe sh -lc "nvim --headless +q" && grep -qx "$HOME/.config/probe/init.lua" "$HOME/init-read"'
on omarchy "bash builds on omarchy" 'bash -ic "type tdl && alias cd gs d && test -n \"\$STARSHIP_SHELL\"" 2>/dev/null | grep "du -hd1"'
on omarchy "bashrc read twice" 'bash -ic ". ~/.bashrc && ! declare -F xdg-open && declare -F open gd && alias open gd && test \"\$(printf \"%s\n\" \"\${PROMPT_COMMAND[@]}\" | grep -c _mise_hook)\" -le 1" 2>"$HOME/err" && ! grep -v "job control\|terminal process group" "$HOME/err"'
on omarchy "mise is omarchy's" 'test ! -e "$HOME/.local/bin/mise" && installed mise-bin'
on omarchy "git builds on omarchy" 'test "$(git config push.autoSetupRemote) $(git config pull.rebase) $(git config user.name)" = "true false nyg" && ! git config core.editor'
on omarchy "desktop session env" 'env -i HOME="$HOME" PATH="$PATH" sh -c ". /usr/share/uwsm/env.d/10-omarchy; . \"\$HOME/.config/uwsm/env.d/50-sh\"; echo \$EDITOR \$GNUPGHOME" 2>/dev/null | grep -qx "vim $HOME/.local/share/gnupg"'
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
step "upgrade from the list" '{ sleep 2; printf a; sleep 1; printf " "; sleep 1; printf "\r"; } | script -qec "stty rows 40 cols 120; $HOME/.local/bin/sh-setup upgrade --dry-run" "$HOME/list" > /dev/null && test "$(grep -c "Upgrading .*(dry run)" "$HOME/list")" -eq 1 && grep "Upgrading '"$first_upgrade"' (dry run)" "$HOME/list"'
step "upgrade by name" ': > /tmp/systemd.log && $HOME/.local/bin/sh-setup upgrade '"$upgrades"' \
    && for d in share/zsh/powerlevel10k opt/gitdeck; do test "$(git -C "$HOME/.local/$d" rev-parse HEAD)" = "$(git -C "$HOME/.local/$d" ls-remote origin HEAD | cut -f1)" || exit 1; done \
    && test -n "$(find "$HOME/.local/opt/gitdeck/dist/server.js" -newer "$HOME/before")" && grep -qx "systemctl --user restart gitdeck.service" /tmp/systemd.log \
    && test "$(zsh -lc "pnpm --version")" != "$(cat "$HOME/old-pnpm")" && eza --version | grep "^v0"'
on debian "upgrade system packages" 'sudo touch /var/run/reboot-required && script -qec "$HOME/.local/bin/sh-setup upgrade apt" "$HOME/apt" > /dev/null && grep "newly installed" "$HOME/apt" && grep "Reboot required" "$HOME/apt"'
step "upgrade of an unknown recipe" '! $HOME/.local/bin/sh-setup upgrade htop > "$HOME/out" 2>&1 && grep "no upgrade for htop here, choose from: " "$HOME/out" > "$HOME/offered" && for u in '"$upgrades"'; do grep -qw -- "$u" "$HOME/offered" || exit 1; done'
on omarchy "omarchy upgrades its packages" '! grep -Ew "apt|eza|mise" "$HOME/offered"'
step "unselect bash, vim, ghostty, oprt.sh" 'sed -i "/^selected:/,/^[a-z]/{/^- bash$/d;/^- vim$/d;/^- ghostty$/d;/^- scripts.oprt.sh$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply'
step "unselect curl, eza, htop, tree" 'sed -i "/^selected:/,/^[a-z]/{/^- curl$/d;/^- eza$/d;/^- htop$/d;/^- tree$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply'
step "unselect restic" 'sed -i "/^selected:/,/^[a-z]/{/^- restic$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply && test ! -e /usr/local/sbin/restic-host && test ! -e /etc/systemd/system/restic-host.timer && sudo grep -qx secret /etc/restic/password && ! installed restic'
step "htop and tree removed" '! installed htop && ! installed tree && installed curl jq unzip'
on omarchy "eza kept" 'installed eza'
on debian "eza removed" '! installed eza && test ! -e "$HOME/.local/bin/eza" && zsh -lic "alias l" | grep -q "ls -AFl"'
step "apply that fails midway" 'sed -i "s/^selected:$/&\n- htop/" "$HOME/.config/sh/selection.yaml" && printf "#!/bin/sh\n$HOME/.local/bin/comtrya \"\$@\"\nexit 1\n" > "$HOME/fake/comtrya" && ! PATH="$HOME/fake:$PATH" $HOME/.local/bin/sh-setup apply && installed htop'
step "its recipe is uninstalled" 'sed -i "/^selected:/,/^[a-z]/{/^- htop$/d}" "$HOME/.config/sh/selection.yaml" && $HOME/.local/bin/sh-setup apply && ! installed htop'
step "ghostty and oprt.sh removed" '! installed ghostty && test ! -e "$HOME/.local/bin/oprt.sh" && test -x "$HOME/.local/bin/portainer.sh"'
on omarchy "omarchy bash config back" 'diff /etc/skel/.bashrc "$HOME/.bashrc" && diff /etc/skel/.bash_profile "$HOME/.bash_profile" && test ! -e "$HOME/.inputrc" && installed bash bash-completion'
on debian "bash config removed, bash kept" 'test ! -e "$HOME/.bashrc" && test ! -e "$HOME/.bash_profile" && test ! -e "$HOME/.inputrc" && test -e "$HOME/.local/state/bash/history" && installed bash bash-completion'
step "vim and its config removed" '! installed vim && test ! -e "$HOME/.config/vim" && test ! -e "$HOME/.config/sh/profile.d/30-vim.sh" && test -z "$(sh -lc "echo \$EDITOR")"'

if [ $migrate -eq 1 ]
then
    step "no links into old checkout" 'test -z "$(find "$HOME" -maxdepth 4 -path "$HOME/.user-sh" -prune -o -type l -lname "$HOME/.user-sh/*" -print)"'
    step "old checkout untouched" 'cd "$HOME/.user-sh" && test -L backup/link && { git status --porcelain && git diff; } | diff "$HOME/old-checkout.before" -'
    step "npm token kept" 'grep -q _authToken=npm_fake "$HOME/.config/npm/npmrc" && grep -qx save-exact=true "$HOME/.config/npm/npmrc"'
fi

branch=$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD)
if ! curl -fsSIL -o /dev/null "https://github.com/nyg/sh/archive/refs/heads/$branch.tar.gz" 2> /dev/null
then
    echo "$branch is not on GitHub, sh-setup update uses master"
    branch=master
fi
step "sh-setup update" "SH_BRANCH=$branch \$HOME/.local/bin/sh-setup update && test -f \$HOME/.local/share/sh/install.sh && \$HOME/.local/bin/sh-setup --help >/dev/null"

echo
echo "$passed passed, $failed failed, logs in $log_dir"
[ $failed -eq 0 ]
