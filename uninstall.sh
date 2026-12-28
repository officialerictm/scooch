#!/bin/bash
# Takes Scooch back off. From this folder:
#   bash uninstall.sh
# It removes the Spoon, the line that install.sh added and Scooch's saved settings.
# Hammerspoon and the rest of your setup stay.
set -euo pipefail

CONFIG="${HOME:?}/.hammerspoon"
SPOON="$CONFIG/Spoons/Scooch.spoon"
LINE='hs.loadSpoon("Scooch"):bindHotkeys(spoon.Scooch.defaultHotkeys):start() -- added by Scooch'

[ "$(uname)" = "Darwin" ] || { echo "Stopped: Scooch is for a Mac." >&2; exit 1; }
if [ ! -e "$SPOON" ] && ! grep -qxF "$LINE" "$CONFIG/init.lua" 2>/dev/null; then
    echo "Scooch isn't installed here. Nothing was changed."
    exit 0
fi

pkill -x Hammerspoon || true
sleep 1

if [ -f "$CONFIG/init.lua" ]; then
    # Written back into the same file, so it can be a link to your dotfiles.
    REST="$(mktemp)"
    grep -vxF "$LINE" "$CONFIG/init.lua" > "$REST" || true
    cat "$REST" > "$CONFIG/init.lua"
    rm -f "$REST"
fi
if [ -L "$SPOON" ]; then
    rm -f "$SPOON"
else
    rm -f "$SPOON/init.lua"
    rmdir "$SPOON" 2>/dev/null || true
fi
for name in scooch scooch.stages; do
    defaults delete org.hammerspoon.Hammerspoon "$name" 2>/dev/null || true
done

if grep -qE '^[^-]*Scooch' "$CONFIG/init.lua" 2>/dev/null; then
    echo "Your init.lua still mentions Scooch in a line of your own. Remove it too."
fi
open -a Hammerspoon
echo "Scooch is gone. Hammerspoon stays; drag it to the Trash if you don't need it."
