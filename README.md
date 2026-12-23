# Prejump training packs in Rocket League, through Hebnix

- `hebnix-plugin/prejump`: Hebnix plugin. Searches prejump.com in a window and opens packs.
- `browser-extension`: adds a Launch button beside every pack code on prejump.com. Also launches a
  selected code on any page (right-click) or a typed code (toolbar popup). Works in Chrome, Brave and Edge.

## Install

1. Run `powershell -ExecutionPolicy Bypass -File install.ps1`. If your browser does not save to
   Downloads, add `-DownloadsDir "D:\that\folder"`.
2. In Hebnix, open Plugins, reload, and turn on **Prejump Launcher**.
3. In the browser, open `chrome://extensions`, turn on Developer mode, choose **Load unpacked** and
   pick the `browser-extension` folder.
4. In the browser's download settings, turn off **Ask where to save each file**.

## Record the menu route (once)

Neither Rocket League nor Hebnix has a command to open a pack by code. The plugin replays your own
key presses instead. In the plugin's settings press **Record**, then use only the keyboard:

1. At the Rocket League main menu, press F8.
2. Go to the box where you enter a pack code. Press F8.
3. Type any pack code. Press F8.
4. Start the pack. Press F8 if recording does not end by itself.

Record it again if a game update moves the menus. If keys get missed, raise **Slow down key presses**.

## Use

F7 opens the search window. After pressing Launch there or in the browser, switch to the Rocket League
main menu; the pack opens from there. A request is dropped after 2 minutes.

Hebnix blocks these key presses during a match, and freeplay and training count as one, so leave to the
main menu first. Losing focus stops a launch.

## How the browser reaches the plugin

Hebnix plugins cannot accept connections, so the extension saves `Downloads/HebnixPrejump/launch.json`
and the plugin watches that file. The plugin checks the code and ignores anything older than 2 minutes.

## Tests

    pip install lupa
    python tests/test_plugin.py
    node tests/test_extension.mjs "C:\path\to\brave.exe"
    node tests/test_extension.mjs "C:\path\to\brave.exe" ask
