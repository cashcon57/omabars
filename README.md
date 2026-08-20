# Omabars

macOS-style window controls for Hyprland on Omarchy: styled title bars with
traffic-light buttons, a hover reveal for fullscreen windows, and colours that
follow your Omarchy theme.

## Requires

    yay -S hyprland-plugin-hyprbars

Omarchy plugin manifests cannot declare package dependencies, so this is on you.
The plugin is **version-locked** to Hyprland (`>=0.56.0 <0.57.0`), so a compositor
bump will break it until the AUR package catches up. Omabars guards its config on
the `.so` existing — you lose the bars, not your session.

## Install

    omarchy plugin add https://github.com/cashcon57/omabars.git --enable
    cp bin/* ~/.local/bin/
    omarchy hook install theme-set ~/.local/bin/omarchy-hyprbars-theme

Then add to `~/.config/hypr/looknfeel.lua`:

```lua
local omabars = os.getenv("HOME") .. "/.config/hypr/omabars.lua"
local f = io.open(omabars, "r")
if f then f:close() dofile(omabars) end
```

## How it works

The widget writes `~/.config/omarchy/omabars.json`. `omabars-apply` turns that
plus the active theme into `~/.config/hypr/omabars.lua`. Nothing hand-writes
hyprbars config, so the widget, the CLI and the theme hook cannot drift apart.

## Styles

| style | buttons |
| --- | --- |
| `macos` | fixed red/yellow/green — the only preset with a hardcoded palette |
| `theme` | your theme's `red`/`yellow`/`green` |
| `minimal` | theme colours, no title |

## Fullscreen

Hyprland strips all decorations in true fullscreen and hyprbars has no
fullscreen handling at all. Omabars adds a hover strip at the top edge that
reveals the same controls. Green uses `omarchy-fullscreen-space`, which moves
the window to its own workspace at the end of the list — macOS Spaces
behaviour — and returns it home when toggled off.

## Known limits (upstream, not fixable here)

* Buttons are always circles. hyprbars draws them in `barDeco.cpp` and exposes
  no rounding option.
* Button glyphs render in a hardcoded `sans` at a hardcoded 0.62 × button size,
  so glyph choice is the only lever over their appearance.

## License

MIT
