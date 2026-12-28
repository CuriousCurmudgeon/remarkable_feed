#!/bin/sh
# Installs and enables the daily timer for the current user. The units point at
# this checkout, so run it again after moving the folder or changing how Elixir
# is installed.
set -eu

dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
units=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user

for tool in mix rmapi; do
  command -v "$tool" >/dev/null || { echo "$tool is not on your PATH" >&2; exit 1; }
done

# systemd starts jobs with a bare PATH, so record where the tools are. asdf and
# mise are included because their shims call them.
path=
for tool in mix erl rmapi asdf mise; do
  found=$(command -v "$tool") || continue
  case $found in /*) ;; *) continue ;; esac
  bin=$(dirname -- "$found")
  case ":$path:" in *":$bin:"*) ;; *) path=${path:+$path:}$bin ;; esac
done
path=$path:/usr/local/bin:/usr/bin:/bin

(cd "$dir" && MIX_ENV=prod mix do deps.get + compile) </dev/null

mkdir -p "$units"
# Remove first: an older install may have left symlinks into the checkout.
rm -f "$units/remarkable-feed.service" "$units/remarkable-feed.timer"
sed -e "s|@DIR@|$dir|" -e "s|@PATH@|$path|" -e "s|@MIX@|$(command -v mix)|" \
  "$dir/systemd/remarkable-feed.service.in" > "$units/remarkable-feed.service"
cp "$dir/systemd/remarkable-feed.timer" "$units/remarkable-feed.timer"

systemctl --user daemon-reload
systemctl --user reenable remarkable-feed.timer
systemctl --user restart remarkable-feed.timer
systemctl --user list-timers remarkable-feed.timer --no-pager
