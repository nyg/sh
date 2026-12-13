## Test

Apply the recipes in a throwaway VM of the future OS, using [Tart](https://tart.run) and a Cirrus Labs vanilla image. An image of a newer OS may need a newer host, e.g. the macOS 27 image needs Tahoe.

```sh
brew install openai/tools/tart
tart clone ghcr.io/cirruslabs/macos-<name>-vanilla:<version> <vm>

test/macos-vm.sh <vm>
```

Each run clones `<vm>`, so it stays untouched, and writes its logs to `test/logs`. The terminal running it needs the Local Network permission to reach the VM.

## Before

1. Create Time Machine backups on two differents disks.
2. Create a bootable USB key for the future OS:
   1. Click on App Store download link in https://support.apple.com/en-us/HT201372.
   3. Execute command `sudo /Applications/Install\ macOS\ Monterey.app/Contents/Resources/createinstallmedia --volume /Volumes/<MyVolume>`
3. Manually backup some files:
   1. `~/.config/sh/selection.yaml`, the recipes selected in `sh-setup`.
   2. Backup Movies/Pictures/Music.
   3. Backup iTerm2 configuration manually.

## During

1. Boot from the USB key using the Option key.
2. Reformat disk with Disk Utility (do not encrypt).
3. Start install.

## After

1. Update macOS and configure auto-update settings.
2. Configure iCloud settings.
3. Download and setup 1Password: https://1password.com/downloads/mac/.
4. Copy the SSH keys to `~/.ssh` and the saved `selection.yaml` to `~/.config/sh/`.
5. Run `curl -fsSL https://raw.githubusercontent.com/nyg/sh/master/install.sh | sh`, check the selection (zsh, vim, git, ssh, gpg, fonts, Homebrew formulae and casks, colima, mise with node, python and java) and apply it.
6. While it runs, configure System Preferences and macOS apps preferences.
7. Restore back-up (App Store, etc.)
