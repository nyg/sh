#!/bin/sh
set -eu

port=/opt/local/bin/port
synced=$HOME/.local/state/sh/ports-synced

if [ ! -x "$port" ]; then
    echo "$port is missing: first install the ports system, see the README" >&2
    exit 1
fi

[ $# -gt 0 ] || set -- git zsh bat jless jq tree

# A G5 needs ten minutes to index the ports tree again.
if ! find "$synced" -mtime -7 2>/dev/null | grep -q .; then
    sudo "$port" sync
    mkdir -p "$HOME/.local/state/sh"
    touch "$synced"
fi

failed=
for package; do
    # Without -b, port compiles what has no ready-made package, compilers included.
    sudo "$port" -bN install "$package" || failed="$failed $package"
done

if [ -n "$failed" ]; then
    echo "Not installed:$failed" >&2
    echo "The errors above name the packages without a ready-made build." >&2
    exit 1
fi
