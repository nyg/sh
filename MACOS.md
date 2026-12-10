## Test

Run the post-install flow below in a throwaway VM of the future OS, using [Tart](https://tart.run) and a Cirrus Labs vanilla image. An image of a newer OS may need a newer host, e.g. the macOS 27 image needs Tahoe.

```sh
brew install openai/tools/tart
tart clone ghcr.io/cirruslabs/macos-<name>-vanilla:<version> <vm>

test/macos-vm.sh <vm>      # with a Brewfile reduced to chezmoi, gnupg, jq, mise and pinentry-mac
test/macos-vm.sh -b <vm>   # with the full Brewfile
```

Each run clones `<vm>`, so it stays untouched, and writes its logs to `test/logs`. The terminal running it needs the Local Network permission to reach the VM.

## Before

1. Create Time Machine backups on two differents disks.
2. Create a bootable USB key for the future OS:
   1. Click on App Store download link in https://support.apple.com/en-us/HT201372.
   3. Execute command `sudo /Applications/Install\ macOS\ Monterey.app/Contents/Resources/createinstallmedia --volume /Volumes/<MyVolume>`
3. Manually backup some files:
   1. `cd ~/.local/share/chezmoi; ./backup/macos.sh`
   2. Backup resulting file.
   3. Backup Movies/Pictures/Music.
   4. Backup iTerm2 configuration manually.

## During

1. Boot from the USB key using the Option key.
2. Reformat disk with Disk Utility (do not encrypt).
3. Start install.

## After

1. Update macOS and configure auto-update settings.
2. Configure iCloud settings.
3. Download and setup 1Password: https://1password.com/downloads/mac/.
4. Install [Homebrew](https://brew.sh), then `brew install chezmoi` and `chezmoi init --apply nyg/sh` (answers: `desktop`, runtimes yes). The packages of the Brewfile install meanwhile, so configure System Preferences and macOS apps preferences.
5. Copy the SSH keys: `cp /Volumes/<path-to-ssh-keys> ~/.ssh`, then switch the clone to SSH: `chezmoi git -- remote set-url origin git@github.com:nyg/sh.git`.
6. Run the manual installs this Mac needs, e.g. `~/.local/share/chezmoi/install/mvnd.sh`.
7. Restore the back-up (App Store, application preferences, etc.)
