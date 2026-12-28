#!/bin/sh
set -eu

main() {
    branch=${SH_BRANCH:-master}
    setup_version=${SH_SETUP_VERSION:-latest}
    comtrya_version=${COMTRYA_VERSION:-v0.13.0}
    repo_dir=${XDG_DATA_HOME:-$HOME/.local/share}/sh
    bin_dir=$HOME/.local/bin
    copy_only=0

    case "$(uname -s)" in
        Darwin)
            setup_os=apple-darwin comtrya_os=apple-darwin
            case "$(sw_vers -productVersion)" in
                10.*) copy_only=1 ;;
            esac
            ;;
        Linux) setup_os=unknown-linux-musl comtrya_os=unknown-linux-gnu ;;
        *) fail "unsupported system: $(uname -s)" ;;
    esac
    case "$(uname -m)" in
        arm64 | aarch64) arch=aarch64 ;;
        x86_64 | amd64) arch=x86_64 ;;
        *) fail "unsupported CPU: $(uname -m)" ;;
    esac

    mkdir -p "$bin_dir" "$(dirname "$repo_dir")"
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT

    echo "Downloading the $branch branch of nyg/sh to $repo_dir"
    fetch "https://github.com/nyg/sh/archive/refs/heads/$branch.tar.gz" "$tmp/sh.tar.gz"
    mkdir "$tmp/sh"
    tar -xzf "$tmp/sh.tar.gz" -C "$tmp/sh" --strip-components 1
    rm -rf "$repo_dir"
    mv "$tmp/sh" "$repo_dir"

    if [ $copy_only -eq 1 ]; then
        echo "Homebrew needs macOS 11, so only the configuration files are copied"
        sh "$repo_dir/copy-config.sh" "$@"
        return
    fi

    if [ "$("$bin_dir/comtrya" version 2>/dev/null)" != "${comtrya_version#v}" ]; then
        echo "Installing comtrya $comtrya_version to $bin_dir"
        fetch "https://github.com/comtrya/comtrya/releases/download/$comtrya_version/comtrya-$arch-$comtrya_os" "$tmp/comtrya"
        install -m 755 "$tmp/comtrya" "$bin_dir/comtrya"
    fi

    if [ -n "${SH_SETUP_BIN:-}" ]; then
        install -m 755 "$SH_SETUP_BIN" "$bin_dir/sh-setup"
    else
        case "$setup_version" in
            latest) release=latest/download ;;
            *) release=download/$setup_version ;;
        esac
        echo "Installing sh-setup ($setup_version) to $bin_dir"
        fetch "https://github.com/nyg/sh/releases/$release/sh-setup-$arch-$setup_os" "$tmp/sh-setup"
        install -m 755 "$tmp/sh-setup" "$bin_dir/sh-setup"
    fi

    if [ "${SH_INSTALL_ONLY:-}" = 1 ]; then
        return
    fi

    if [ "$setup_os" = apple-darwin ] && [ -t 1 ]; then
        # sh-setup waits for keys with kqueue, which refuses /dev/tty on macOS
        "$bin_dir/sh-setup" --repo "$repo_dir" "$@" <&1
    elif (exec </dev/tty) 2>/dev/null; then
        "$bin_dir/sh-setup" --repo "$repo_dir" "$@" </dev/tty
    else
        "$bin_dir/sh-setup" --repo "$repo_dir" "$@"
    fi
}

fetch() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        fail "curl or wget is needed"
    fi
}

fail() {
    echo "install.sh: $1" >&2
    exit 1
}

main "$@"
