#!/bin/bash
# Installs Scooch into Hammerspoon. From this folder:
#   bash install.sh
#
# What it does, and nothing else:
#   1. copies Scooch.spoon to ~/.hammerspoon/Spoons
#   2. adds one line to ~/.hammerspoon/init.lua, keeping what's there
#   3. restarts Hammerspoon
# Run it again to update. uninstall.sh takes it back off.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${HOME:?}/.hammerspoon"
SPOON="$CONFIG/Spoons/Scooch.spoon"
LINE='hs.loadSpoon("Scooch"):bindHotkeys(spoon.Scooch.defaultHotkeys):start() -- added by Scooch'

stop() { echo "Stopped: $1 Nothing was changed." >&2; exit 1; }

# Check first, before touching anything.
[ "$(uname)" = "Darwin" ] || stop "Scooch is for a Mac."
[ -f "$HERE/Scooch.spoon/init.lua" ] || stop "Scooch.spoon isn't next to this script."
open -Ra Hammerspoon 2>/dev/null || stop "Scooch runs inside Hammerspoon, a free app. Get it from https://www.hammerspoon.org, then run this again."
if defaults read org.hammerspoon.Hammerspoon MJConfigFile >/dev/null 2>&1; then
    stop "your Hammerspoon setup lives somewhere other than ~/.hammerspoon. See \"By hand\" in the README."
fi

if [ -L "$SPOON" ]; then
    echo "Scooch.spoon is a link to another folder, so I left it as it is."
else
    mkdir -p "$SPOON"
    cp "$HERE/Scooch.spoon/init.lua" "$SPOON/init.lua"
fi

touch "$CONFIG/init.lua"
if ! grep -qE '^[^-]*loadSpoon\("Scooch"' "$CONFIG/init.lua"; then
    # Start on a new line even if the file doesn't end with one.
    [ -z "$(tail -c 1 "$CONFIG/init.lua")" ] || echo >> "$CONFIG/init.lua"
    echo "$LINE" >> "$CONFIG/init.lua"
fi

pkill -x Hammerspoon || true
sleep 1
open -a Hammerspoon

cat <<'DONE'
Scooch is installed. Look for its icon in the menu bar.

If Hammerspoon is new here, macOS needs your OK before it can move windows:
  System Settings > Privacy & Security > Accessibility > turn on Hammerspoon
If windows still don't move after that, quit Hammerspoon and open it again.
DONE
