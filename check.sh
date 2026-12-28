#!/bin/bash
# Checks whether this Mac shows which windows are in Stage Manager's strip.
# It only looks: it installs nothing, changes nothing and reads no window titles.
# Run it with Stage Manager on and a few apps open:
#   bash check.sh
set -euo pipefail
[ "$(uname)" = "Darwin" ] || { echo "Stopped: this is for a Mac." >&2; exit 1; }

echo "macOS $(sw_vers -productVersion), Stage Manager setting: $(defaults read com.apple.WindowManager GloballyEnabled 2>/dev/null || echo 'not set')"
[ -d /Applications/Hammerspoon.app ] && echo "Hammerspoon is already in Applications."
osascript -l JavaScript - <<'JS'
ObjC.import('Cocoa');
ObjC.import('CoreGraphics');

function run() {
    // 1 = on screen only, 16 = without the desktop
    const list = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1 | 16, 0))) || [];
    const screen = $.NSScreen.screens.objectAtIndex(0).frame.size;
    const lines = [];
    let stage = 0, strip = 0, unclear = 0, manager = 0;

    list.forEach((w) => {
        const b = w.kCGWindowBounds;
        const owner = w.kCGWindowOwnerName || '?';
        if (owner === 'WindowManager') manager += 1;
        else if (w.kCGWindowLayer !== 0 || w.kCGWindowAlpha === 0) return;

        let where;
        if (owner === 'WindowManager') where = '(Stage Manager itself)';
        else if (b.Width <= screen.width * 0.2 && b.Height <= screen.height * 0.35) { where = 'STRIP'; strip += 1; }
        else if (b.Width >= 300 && b.Height >= 200) { where = 'STAGE'; stage += 1; }
        else { where = 'unclear'; unclear += 1; }

        const box = [b.X, b.Y, b.Width, b.Height].map(Math.round);
        lines.push(where.padEnd(24) + owner.padEnd(24) + 'at ' + box[0] + ',' + box[1] + '  size ' + box[2] + 'x' + box[3]);
    });

    lines.sort();
    lines.unshift('Main screen ' + screen.width + 'x' + screen.height, '');
    lines.push('', 'On the stage: ' + stage + '   In the strip: ' + strip + '   Unclear: ' + unclear + '   Stage Manager windows: ' + manager);
    lines.push(stage > 0 && strip > 0
        ? 'RESULT: this Mac shows the difference. Check that the STRIP lines match what you see at the side.'
        : 'RESULT: not shown. If there were windows in the strip just now, Scooch may not work on this Mac.');
    return lines.join('\n');
}
JS
