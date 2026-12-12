#!/bin/sh

set -eu

mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/vim" \
         "${XDG_CONFIG_HOME:-$HOME/.config}" \
         "${XDG_DATA_HOME:-$HOME/.local/share}" \
         "${XDG_STATE_HOME:-$HOME/.local/state}/bash" \
         "${XDG_STATE_HOME:-$HOME/.local/state}/less" \
         "${XDG_STATE_HOME:-$HOME/.local/state}/node" \
         "${XDG_STATE_HOME:-$HOME/.local/state}/zsh" \
         "$HOME/.local/bin"
