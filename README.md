<p align="center">
  <img src="docs/wordmark.svg" width="400" alt="Scooch">
</p>

<p align="center">
  <b>Auto-tiling for Stage Manager on the Mac.</b><br>
  Scooch arranges the windows on your stage by how many there are, and leaves the strip alone.
</p>

<!--
  A real screen recording can take this spot. Drag the video into this file in
  GitHub's web editor and it gives you a link to put here, above the animation.
-->

<p align="center">
  <img src="docs/demo.gif" width="800" alt="Animation. One window sits at three quarters of the screen. A second is dragged in from the strip and the two become halves. The pointer rests at the left edge, both windows move over and the strip slides out. A third window makes one large and two small. Dragging swaps two windows, then makes three columns, then stacks two again. As windows close, the rest grow back.">
</p>

<p align="center"><sub>An animation, not a screen recording. The apps are invented, but Scooch's own code decided where each window goes and how it glides there.</sub></p>

## What goes where

Open a window, close one or switch stages, and Scooch does the rest.

<table>
  <tr>
    <td width="33%" align="center" valign="top"><b>One</b><br><img src="docs/layout-one.png" alt="One window, centered, three quarters of the width"><br><sub>Three quarters of the width, or the size and shape you choose</sub></td>
    <td width="33%" align="center" valign="top"><b>Two</b><br><img src="docs/layout-two.png" alt="Two windows, side by side"><br><sub>Halves</sub></td>
    <td width="33%" align="center" valign="top"><b>Three</b><br><img src="docs/layout-three.png" alt="Three windows: one large on the left, two stacked on the right"><br><sub>One large, two small</sub></td>
  </tr>
  <tr>
    <td width="33%" align="center" valign="top"><b>Three, as columns</b><br><img src="docs/layout-columns.png" alt="Three windows as equal columns"><br><sub>Each stage remembers which you prefer</sub></td>
    <td width="33%" align="center" valign="top"><b>Four</b><br><img src="docs/layout-four.png" alt="Four windows, one in each quarter"><br><sub>Quarters</sub></td>
    <td width="33%" align="center" valign="top"><b>Five or more</b><br><img src="docs/layout-five.png" alt="Five windows: four quarters, with two layered at the bottom left"><br><sub>Quarters, with the rest layered at the bottom left</sub></td>
  </tr>
</table>

## Why I built this

I needed a frictionless way to manage my onscreen real estate, and I couldn't believe the lack of options.

## Everything by dragging

- **Swap two windows:** drag one by its title bar and drop it on the other. The spot it would take lights up.
- **Three columns:** drop a window on the line between left and right.
- **Back to one large, two small:** drop a column low on another one, and the two stack.
- **Change the split:** drag the edge between two windows, and the other side follows.
- **Changed your mind?** Drop it anywhere else, and it glides back.

A window on its own stays the way you size it.

## Room for the strip

Two windows side by side cover the place where Stage Manager's strip goes. Rest your pointer near that edge of the screen for a third of a second, and the windows scooch over so the strip can come out. Move away, and they glide back.

There's also **Show the Strip** in the menu, and a setting that always leaves room for it.

## Settings

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img align="right" src="docs/settings-light.png" width="300" alt="The settings window: spacing, the Stage Manager strip, a single window's size and shape, and three windows">
</picture>

Choose **Settings…** from the Scooch icon in the menu bar. Your windows follow the sliders as you move them.

- **Spacing** between windows and around the edges
- **The strip:** show it when the pointer rests at the edge, or always leave room
- **A single window's** size and shape
- **Three windows:** one large and two small, or columns

Shortcuts, if you like them:

| Keys | |
|---|---|
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>Return</kbd> | Make this window the main one |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>L</kbd> / <kbd>H</kbd> | Left side wider / narrower |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>I</kbd> | Show what Scooch sees |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>T</kbd> | Pause or resume |

<br clear="right">

## Install

You need macOS 13 or later with Stage Manager turned on, and [Hammerspoon](https://www.hammerspoon.org/), the free app that Scooch runs inside.

1. Install Hammerspoon from [its website](https://www.hammerspoon.org/), or with `brew install --cask hammerspoon`.
2. Get Scooch: clone it as below, or choose **Code > Download ZIP** on this page and open Terminal in that folder.

   ```
   git clone https://github.com/officialerictm/scooch.git
   cd scooch
   ```

3. Have a look at [`install.sh`](install.sh), which is short. Then run it:

   ```
   bash install.sh
   ```

4. If Hammerspoon is new on your Mac, turn it on in **System Settings > Privacy & Security > Accessibility**. That's the permission macOS wants before any app can move another app's windows.

Not sure it will work on your Mac? `bash check.sh` only looks, and tells you whether it can tell your stage from your strip.

To have Scooch there after a restart, turn on **Launch Hammerspoon at login** in Hammerspoon's preferences. To update, get the new version and run `install.sh` again. To remove it, run `bash uninstall.sh`.

<details>
<summary>By hand</summary>

Double-click `Scooch.spoon`, or put it in `~/.hammerspoon/Spoons`. Then add this to `~/.hammerspoon/init.lua` and choose **Reload Config** from Hammerspoon's menu:

```lua
hs.loadSpoon("Scooch"):bindHotkeys(spoon.Scooch.defaultHotkeys):start()
```

</details>

<details>
<summary>More to change in <code>init.lua</code></summary>

Replace the line that loads Scooch with your own version. Everything here is optional:

```lua
hs.loadSpoon("Scooch")
spoon.Scooch.moveTime = 0.2                           -- seconds a move takes; 0 for no animation
spoon.Scooch.leaveAlone["com.example.app"] = true     -- never arrange this app
spoon.Scooch.restTime = 0.5                           -- rest longer at the edge before windows move
spoon.Scooch:bindHotkeys({ pause = { { "cmd", "alt" }, "p" } })     -- only the shortcuts you want
spoon.Scooch:start()
```

The top of [`Scooch.spoon/init.lua`](Scooch.spoon/init.lua) lists them all.

</details>

## How it works

Apple doesn't document a way to ask what's on the current stage. Scooch works it out from two things:

- **Size.** A window in the strip is drawn as a thumbnail, while its app still reports the full size. On the stage, the two match.
- **Stage Manager's own list.** Its accessibility information names the windows in the strip.

If a window fits neither picture, Scooch touches nothing until things are clear. It looks several times a second, waits for windows to settle, and never moves one while you're holding the mouse button.

It never goes online, and it doesn't read window titles or contents. It saves your settings and, for each stage of three that you've switched, which apps were on it. All of that stays on your Mac.

## Good to know

- Scooch is new. It has been used on one Mac, with macOS 27.2.1 and one display.
- Making room for the strip is the newest part and has had the least real use. Several displays, and a Dock on the left (which moves the strip to the right), have only been tested in code.
- It leans on details of Stage Manager that Apple doesn't document, so a macOS update could break it. If so, please open an issue with your macOS version.
- An app that won't go as narrow as its spot can overlap its neighbor. In columns, Scooch makes room for it. Windows that won't go as short as their spot get room too.
- System Settings and Hammerspoon's own windows are left alone, and so is any window that can't be resized.
- macOS may offer its own tiling when you drag a window to the very edge of the screen. You can turn that off in **System Settings > Desktop & Dock**.

## Tests

The tests run Scooch against a pretend Mac, with windows, a strip, displays, a pointer and a clock, so they need neither a Mac nor Hammerspoon:

```
lua5.4 tests/test.lua      # arranging, dragging, the strip, settings
bash tests/scripts.sh      # installing and uninstalling
```

## Thanks

- [Hammerspoon](https://www.hammerspoon.org/), which does the hard part of talking to macOS.
- [Rectangle](https://github.com/rxhanson/Rectangle), whose source showed that Stage Manager lists the windows in its strip.
- [mac-computer-use](https://github.com/TheGuyWithoutH/mac-computer-use/blob/main/NOTES.md), whose notes describe how strip windows are drawn small.

No code from these projects is included.

## License

[MIT](LICENSE) © 2026 Eric Martin

---

Designed by Eric Martin, built with Claude.
