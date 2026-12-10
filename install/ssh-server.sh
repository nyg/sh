#!/usr/bin/env sh

set -eu

. "$(dirname "$0")/../common.sh"

if is_os Linux && is_installed apt
then
    echo Installing openssh-server…
    sudo apt install -y openssh-server

    echo Enabling ssh.service
    sudo systemctl enable ssh

    echo Copying SSH configuration file…
    sudo install -m 644 "$SH_DIR/install/ssh-server.conf" /etc/ssh/sshd_config.d/custom.conf

    echo Done!
else
    echo Unsupported OS >&2
    exit 1
fi
