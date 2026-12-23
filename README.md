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

## Use

F7 opens the search window.

1. In Rocket League, open the Training Browser (Play > Training > Custom Training), so **Enter Code** is on screen.
2. Press Launch in the search window or in the browser. Coming from the browser, switch back to the game.
3. Click **Enter Code** (or press X on a controller). The plugin types the code and starts the pack.

Neither Rocket League nor Hebnix has a command to open a pack by code, and the arrow keys, Tab
and Page Down do not reach Enter Code, which is why that click is yours. The first click in the game after a launch counts as
Enter Code, so do not click anything else first. If the click is not noticed, or
typing is interrupted, press F8 with the code box open: it clears the box and enters the last pack's code again. Nothing is retried by itself.

The code goes in all at once, like a paste. If characters go missing, turn that off in the plugin's settings.

Escape cancels, and a launch is dropped after 2 minutes without the click. Hebnix blocks key presses
during a match, and freeplay counts as one, so launches are refused there. Losing focus while the code
is typed stops the launch.

## How the browser reaches the plugin

Hebnix plugins cannot accept connections, so the extension saves `Downloads/HebnixPrejump/launch.json`
and the plugin watches that file. The plugin checks the code and ignores anything older than 2 minutes.

## Tests

    pip install lupa
    python tests/test_plugin.py
    node tests/test_extension.mjs "C:\path\to\brave.exe"
    node tests/test_extension.mjs "C:\path\to\brave.exe" ask
