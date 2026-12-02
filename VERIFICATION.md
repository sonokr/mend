# Verification — Mend 0.1.3

Checked on 2026-12-02.

## Local automated checks

- **34 Spoon tests** passed with LuaJIT. The suite uses fake screens, preferences, menus, timers, application lifecycle, and settings. It does not change any installed application's settings.
- The pixel-renderer suite passed: icon geometry, all digit glyphs, fixed-width layouts, rejected input, template images, valid PDF offsets/stream lengths, and decoder failures.
- **18 installer tests** passed with Python 3.9 using temporary directories. These cover preserving existing configuration, idempotent setup, backups, atomic rollback, symlink/path refusal, comment-aware detection, and copying only Lua files.
- Public-source checks and reproducible ZIP packaging passed.
- The installer preview on a Mac with the old personal helper correctly refused to overwrite/mix that helper. An outside-home configuration directory was also rejected.

## Hammerspoon runtime smoke check

Environment: Apple Silicon, macOS 27.2.1, Hammerspoon 1.1.1, Rectangle 0.85 installed.

Loaded the actual distributable Spoon in an isolated Lua environment inside Hammerspoon. The menu, vector image, clock, and screen APIs were real. Preference commands and stored settings were redirected to in-memory fakes, and automatic Rectangle restart/hotkey registration were disabled for this check.

Confirmed:

- Starting unconfigured issued no preference commands.
- Selecting the current primary display activated the simulated margin and real menu clock.
- The dynamic English menu and template icon were constructed successfully.
- The installed helper's combined `yyyy/mm/dd hh:mm:ss` date/time row was confirmed in Hammerspoon; Date/Time are no longer separate rows.
- The pixel clock rendered as a 60 × 18 pt image, switched to native text with an 18 × 18 pt icon, and returned to pixel mode.
- Turning protection off retained the alternate clock.
- Explicit restore recovered the simulated original preference values.
- Stopping the temporary Spoon removed its resources. The user's existing Mend configuration remained running.

## Native pixel comparison with Rim

Compared Mend's vector image with the public Rim `RimBrand.statusImage` implementation using AppKit bitmap contexts at 1× (18 × 18 px) and 2× (36 × 36 px). Each raster was checked against its canonical 7×7 pattern: all four images matched exactly, with no partially transparent edge pixels. Both marks use 2pt cells and a 2pt inset within an 18pt frame. Mend's body uses the same 14 lit cells as Rim, with one additional center patch cell.

The actual Hammerspoon icon and clock exports were also checked: their alpha channels contained only fully transparent or fully opaque pixels. This checks rasterization, not physical panel appearance or the macOS compositor at every scaled resolution.

## Installed personal helper

Updated the existing personal helper with the same pixel renderer, preserved its display selection and margin, and reloaded it in Hammerspoon. The renderer loaded, the clock timer was running, and the English Pixel/System menu was constructed. The primary display at verification time was external, so the alternate clock correctly remained hidden. No built-in-display screenshot was captured during this check. The helper was backed up before replacement.

## Limits of these checks

This release has **not** been tested end-to-end on a freshly erased Mac, on Intel hardware, or with every Hammerspoon/Rectangle version. Fresh Homebrew dependency installs, physical display hot-plug/lid/sleep sequences, real preference-restoration/restart failure scenarios, and multiple displays simultaneously need broader hardware testing.

The older personal helper's real Rectangle integration is prior experience, not proof that every path in this packaged Spoon has been exercised. The distributed version should be treated as an initial preview. A GitHub workflow also runs the Lua tests with Lua 5.4, tests the installer, checks public source, and builds the ZIP; see the workflow result for that separate evidence.
