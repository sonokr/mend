<p align="center"><img src="docs/assets/icon.svg" width="112" height="112" alt="Mend pixel icon: a small diagonal patch"></p>
<h1 align="center">Mend</h1>
<p align="center">Make room for the part of your screen that still works.</p>
<p align="center">A Hammerspoon Spoon for Rectangle. Right-edge protection, one switch, and a readable clock.</p>

[日本語](docs/README.ja.md) · [How it works](#how-it-works) · [Install](#install) · [Restore](#restore--uninstall)

Mend keeps Rectangle-arranged windows out of a damaged right edge. Select the affected display, choose how much of its right edge to avoid, and keep using Rectangle's shortcuts and drag snapping.

This is a **Hammerspoon configuration plugin**, not a standalone Mac app. You need both [Hammerspoon](https://www.hammerspoon.org/) and the free [Rectangle](https://rectangleapp.com/).

## Features

- **Native Rectangle gaps.** Rectangle calculates window positions with the margin from the start, including keyboard shortcuts and drag previews.
- **Choose your display.** No display identifiers or machine-specific paths are bundled. Nothing is applied until you select a display.
- **Main-display scope.** Protection applies when the selected display is the macOS main display. An external main display uses no extra right gap unless you explicitly selected that display.
- **Adjustable margin.** Presets and a custom percentage of the display width.
- **One switch.** Toggle protection from the menu or with `Control + Option + Command + B`.
- **Alternate clock.** Show the time alongside Mend's icon, where you can move it out of the damaged area. The clock stays available when protection is off.
- **A shared pixel family.** A 7×7 diagonal patch mark and a fixed-width pixel clock, coordinated with Rim's ink, ivory, and mint palette. Menu-bar images adapt to the system's light/dark appearance. Both marks use 2pt square cells inside an 18pt frame; Mend uses an in-memory vector image so AppKit renders whole-pixel blocks at the destination display scale, without resizing a canvas bitmap.
- **Restore your previous settings.** Mend saves the two Rectangle preferences it manages before changing them.

<img src="docs/assets/brand-preview.svg" width="1000" alt="Mend and Rim share a pixel icon family; pixel clock shown in light and dark menu bars">

## Install

### Quick setup on a new Mac

Install [Homebrew](https://brew.sh/) first if you want the dependency apps installed for you. Then download this repository, or clone it:

```sh
git clone https://github.com/sonokr/mend.git
cd mend
python3 scripts/install.py          # Preview; changes nothing
python3 scripts/install.py --apply  # Install missing apps and configure Mend
```

The installer skips matching apps already in `/Applications` or your user Applications directory, copies the Spoon, and appends a small managed block to the active Hammerspoon configuration. Existing configuration and a previous Mend installation are backed up locally before replacement. Running the installer again does not duplicate the block.

Open Hammerspoon or choose **Reload Config**, finish the normal app permissions prompts, and choose your affected display in Mend. Permissions and the target display are deliberately not selected for you. A new Mac gets its own display selection; copying an old hardware identifier is not required.

For manually installed dependencies, use `python3 scripts/install.py --apply --skip-deps`. Use `--config-dir PATH` to select a different Hammerspoon directory. A symlinked `init.lua` or an old personal Mend helper requires [manual installation](#manual-installation), so the installer will leave it alone and explain why.

### Manual installation

1. Install Hammerspoon and Rectangle, and complete their normal initial setup. Rectangle needs Accessibility permission to move windows.
2. Download `Mend.spoon.zip` from a published [release](https://github.com/sonokr/mend/releases), or build it from source using the command below. If no release is listed yet, use the source installation.
3. Unzip it and double-click `Mend.spoon` to import it into Hammerspoon. Alternatively, copy the folder into the `Spoons` directory alongside your Hammerspoon `init.lua`.
4. Add these lines to your existing `init.lua` without replacing its other contents:

```lua
hs.loadSpoon("Mend")
spoon.Mend:start()
```

5. Reload your Hammerspoon configuration. Open Mend's menu and choose the affected display under **Choose Display**.
6. Choose a margin under **Right Edge**. Start with a conservative value and reduce it until your windows fit the visible area.
7. Hold `Command` and drag Mend's menu-bar item left until the clock and icon are fully visible. If a menu-bar manager hides Mend, put it in that manager's always-visible section.

The usual configuration directory is `~/.hammerspoon`, but a custom Hammerspoon directory is also supported. Mend uses the directory Hammerspoon is configured to load; it does not replace your `init.lua`.

### Install from source

Download or clone this repository and copy the `Mend.spoon` directory to your Hammerspoon `Spoons` directory. To create the same ZIP used for releases:

```sh
python3 scripts/package.py
```

### Optional configuration

The menu saves your choices locally. You can also explicitly override those choices in `init.lua`:

```lua
hs.loadSpoon("Mend")
spoon.Mend:configure({
    rightFraction = 0.05, -- 5% of the display width; not physical centimetres
    showClock = true,
    clockStyle = "pixel", -- or "system" for native text
    clockFormat = "%H:%M",
    hotkey = { { "ctrl", "alt", "cmd" }, "B" },
    restartRectangle = true,
}):start()
```

Choose the target display in the menu. Advanced users can set `screenUUID` explicitly, but do not copy someone else's display UUID. To remove Mend's hotkey, set `hotkey = false`.

**Clock Style → Pixel** draws the digits without requiring an installed font. **System** uses native text. Custom formats containing letters or other unsupported pixel characters automatically use native text so no information is lost. The tooltip and menu also show the time as text.

Options supplied in `configure` override the saved menu choices every time the configuration loads. Omit `configure` and use only `spoon.Mend:start()` if you want the menu to remain authoritative. Configuration overrides are saved locally too; removing an override line does not erase the last saved value.

## How it works

Mend updates only these preferences in `com.knollsoft.Rectangle`:

- `screenEdgeGapRight`
- `screenEdgeGapsOnMainScreenOnly`

The percentage is converted to logical screen points, rounded up to the nearest half point. Rectangle is gracefully restarted after a changed setting so it picks up the new values. This can briefly interrupt Rectangle's shortcuts. Set `restartRectangle = false` if you prefer to restart Rectangle yourself.

Mend watches display configuration changes and refreshes its clock. It does **not** monitor or reposition individual windows. Existing windows are not moved automatically: use a Rectangle action again to arrange them with the current margin.

It cannot change macOS's built-in tiling, reserve physical pixels for every app, move the system clock, or repair the display. The alternate clock is a separate Hammerspoon menu item. A hidden menu bar or a menu-bar manager can also hide it.

Protection is intended for the selected display **as the main display**. Mend does not add a margin to a selected secondary display, and does not create per-display Rectangle rules. It does not change the values of other edge gaps. However, Rectangle's main-screen-only flag scopes **all** edge gaps: while protection is active, existing top/bottom/left gaps also apply only on the main display. Mend returns this flag to its saved original value when protection becomes inactive.

## Restore & uninstall

1. Open Mend's menu and choose **Restore Previous Rectangle Settings…**. Confirm the restore and let Rectangle restart if necessary.
2. Remove the `hs.loadSpoon("Mend")` and `spoon.Mend` lines from `init.lua`.
3. Reload Hammerspoon, then remove `Mend.spoon` from its `Spoons` directory.

`spoon.Mend:stop()` removes Mend's menu, hotkey, and watchers, but **does not restore Rectangle's preferences**. This avoids repeatedly restoring and reapplying gaps during normal Hammerspoon reloads. Restore before uninstalling, or call `spoon.Mend:restoreRectangle()` explicitly.

The baseline is stored locally in Hammerspoon's settings so it survives a reload or forced quit. It contains only the original values and existence of the two preferences above. If another tool also changes those keys, Mend's restore brings back the saved baseline; coordinate those tools before restoring.

If restoring fails, Mend pauses further preference changes until you retry **Restore Previous Rectangle Settings…** or explicitly enable protection again. An interrupted Rectangle relaunch is remembered and retried when Mend next starts. If Rectangle does not quit within three seconds or cannot reopen, Mend reports the error; open Rectangle manually instead of force-quitting it.

If Mend reports a corrupt saved baseline, it will not guess the original settings. First stop Mend and record your desired Rectangle settings manually. Only if you accept discarding the unavailable baseline, run these lines in the Hammerspoon Console:

```lua
spoon.Mend:stop()
hs.settings.clear("Mend.rectangleBaseline")
hs.settings.clear("Mend.restorePending")
spoon.Mend:configure({ enabled = false }):start()
```

These lines discard restore data; they do not restore or clear Rectangle preferences. Set Rectangle back to your desired values manually before enabling Mend again.

### Replacing an older personal script

Do not run both versions at once. Remove the old helper's `dofile(...)` line and reload Hammerspoon before starting this Spoon. Keep a backup of your configuration. The first saved baseline is whatever Rectangle contains when the Spoon first takes control; it is not a reconstruction of settings from before the old helper was installed.

## Privacy

Mend keeps its configuration, selected display identifier, and restore data on your Mac. It has no telemetry, update checker, or network requests. Hammerspoon and Rectangle retain their own permissions and behavior. See [SECURITY.md](SECURITY.md).

## Development

Run the mocked tests with Lua 5.4 or LuaJIT:

```sh
lua tests/run.lua
lua tests/brand.lua
# Or, on a Mac with LuaJIT installed:
luajit tests/run.lua
luajit tests/brand.lua
python3 scripts/check_public.py
python3 scripts/package.py
```

The tests use fake screens, preferences, applications, and timers. They do not modify your real Rectangle or Hammerspoon settings. See [VERIFICATION.md](VERIFICATION.md) for the checks performed and remaining hardware checks.

## License

[MIT](LICENSE) © 2026 sonokr. Hammerspoon and Rectangle are separate projects with their own licenses. Neither is bundled.
