#!/usr/bin/env sh

set -eu

echo Adding brew cron job…
crontab "$(dirname "$0")/brew-cron.txt"

echo Done!
