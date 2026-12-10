#!/usr/bin/env sh
# https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo

set -eu

. "$(dirname "$0")/../common.sh"

if is_os Linux && is_installed apt
then
    echo Adding GPG key…
    key=/etc/apt/keyrings/vscodium.gpg
    curl -fsS https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg \
        | gpg --dearmor \
        | sudo tee $key > /dev/null

    arch=$(uname -m)
    if [ "$(uname -m)" = "aarch64" ]
    then
        arch="arm64"
    fi

    echo Adding repository…
    echo "deb [arch=$arch signed-by=$key] https://download.vscodium.com/debs vscodium main" \
        | sudo tee /etc/apt/sources.list.d/vscodium.list

    echo Installing VSCodium…
    sudo apt update
    sudo apt install -y codium

    echo Done!
else
    echo Could not install VSCodium >&2
    exit 1
fi
