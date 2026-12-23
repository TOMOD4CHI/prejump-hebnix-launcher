# Prejump training packs in Rocket League, through Hebnix

A Hebnix plugin (`hebnix-plugin/prejump`) that searches prejump.com in a window and opens packs.

## Install

1. Run `powershell -ExecutionPolicy Bypass -File install.ps1`.
2. In Hebnix, open Plugins, reload, and turn on **Prejump Launcher**.

The same plugin works in both editions of Hebnix. What matters is whether the game has the patch:

| | Without the patch | With the patch |
|---|---|---|
| Launch from | the Training Browser | any menu |
| You do | press Launch, then click Enter Code | press Launch |
| Game files | untouched | `TAGame.upk` is changed by Hebnix |

The plugin finds out by itself: it asks the game to open the pack, and if the game does not answer within
a second it asks for the click instead.

## Direct launch (needs the patch)

The patch (`hebnix-patch/load-training-pack.lua`) makes the game's `LoadReplay` Stats API command accept a pack code.
It changes one function in Rocket League's `TAGame.upk`. Easy Anti-Cheat runs with the game, and nobody can
promise that a changed game file is safe for your account.

1. Run `powershell -ExecutionPolicy Bypass -File install.ps1 -Patch`.
2. In Hebnix, open Settings > System and set the edition to **Hebnix**. The full edition may also set up its own game patches.
3. Close Rocket League, then quit Hebnix from its tray icon and start it again. The Dev patches window opens by itself.
4. Press **Apply** next to `load-training-pack`. It must then say **applied**.
5. Start the game.

If you applied this patch under its earlier name, `prejump-launch`, press **Remove** next to that one first: two patches
cannot change the same function. Then delete `prejump-launch.lua` from `%APPDATA%\Hebnix\patches`.

Closing the Dev patches window hides it for good. To get it back, run step 1 again and restart Hebnix, or hold Ctrl
and press up, up, down, down, left, right, left, right in Hebnix (this only works while no web page part has the focus).

If launches still ask for the click, look in `Launch.log`: "missing FileName or Path" means the patch is not applied, and
lines starting with "LoadTrainingPack:" show how far a patched launch got.

The patch stays in the game when you switch back to Hebnix Lite, so direct launch keeps working there. Lite does not
put it back after a game update or a file verify, though; for that, switch to full Hebnix and apply it again.
Switching to Lite does not remove the patch either.

**Remove** in the same window puts the original function back (with the game closed). After a game update the patch
may refuse to apply until it is adjusted; the click method keeps working. To stop using direct launch without
removing the patch, turn it off in the plugin's settings.

## Launch with a click (no patch)

1. In Rocket League, open the Training Browser (Play > Training > Custom Training), so **Enter Code** is on screen.
2. Press F7 to open the search window, find a pack and press Launch.
3. Click **Enter Code** (or press X on a controller). The plugin types the code and starts the pack.

Without the patch, neither Rocket League nor Hebnix has a command to open a pack by code, and the arrow keys, Tab
and Page Down do not reach Enter Code, which is why that click is yours. The first click in the game after a launch counts as
Enter Code, so do not click anything else first. If the click is not noticed, or typing
is interrupted, press F8 with the code box open: it clears the box and enters the last pack's code again.
Nothing is retried by itself.

The code goes in all at once, like a paste. If characters go missing, turn that off in the plugin's settings.

Escape cancels, and a launch is dropped after 2 minutes without the click. Hebnix blocks key presses
during a match, and freeplay counts as one, so launches are refused there. Losing focus while the code
is typed stops the launch.

## Tests

    pip install lupa
    python tests/test_plugin.py
