# Prejump training packs in Rocket League, through Hebnix

A Hebnix plugin (`hebnix-plugin/prejump`) that searches prejump.com in a window and opens packs.

## Install

1. Run `powershell -ExecutionPolicy Bypass -File install.ps1`.
2. In Hebnix, open Plugins, reload, and turn on **Prejump Launcher**.

## Use

1. In Rocket League, open the Training Browser (Play > Training > Custom Training), so **Enter Code** is on screen.
2. Press F7 to open the search window, find a pack and press Launch.
3. Click **Enter Code** (or press X on a controller). The plugin types the code and starts the pack.

Neither Rocket League nor Hebnix has a command to open a pack by code, and the arrow keys, Tab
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
