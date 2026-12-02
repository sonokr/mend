# Verification — Mend 0.1.0

Checked on 2026-12-02.

## Local automated checks

- **32 Spoon tests** passed with LuaJIT. The suite uses fake screens, preferences, menus, timers, application lifecycle, and settings. It does not change any installed application's settings.
- **18 installer tests** passed with Python 3.9 using temporary directories. These cover preserving existing configuration, idempotent setup, backups, atomic rollback, symlink/path refusal, comment-aware detection, and copying only Lua files.
- Public-source checks and reproducible ZIP packaging passed.
- The installer preview on a Mac with the old personal helper correctly refused to overwrite/mix that helper. An outside-home configuration directory was also rejected.

## Hammerspoon runtime smoke check

Environment: Apple Silicon, macOS 27.2.1, Hammerspoon 1.1.1, Rectangle 0.85 installed.

Loaded the actual distributable Spoon in an isolated Lua environment inside Hammerspoon. The menu, canvas icon, clock, and screen APIs were real. Preference commands and stored settings were redirected to in-memory fakes, and automatic Rectangle restart/hotkey registration were disabled for this check.

Confirmed:

- Starting unconfigured issued no preference commands.
- Selecting the current primary display activated the simulated margin and real menu clock.
- The dynamic English menu and template icon were constructed successfully.
- Turning protection off retained the alternate clock.
- Explicit restore recovered the simulated original preference values.
- Stopping the temporary Spoon removed its resources. The user's existing Mend configuration remained running.

## Limits of these checks

This release has **not** been tested end-to-end on a freshly erased Mac, on Intel hardware, or with every Hammerspoon/Rectangle version. Fresh Homebrew dependency installs, physical display hot-plug/lid/sleep sequences, real preference-restoration/restart failure scenarios, and multiple displays simultaneously need broader hardware testing.

The older personal helper's real Rectangle integration is prior experience, not proof that every path in this packaged Spoon has been exercised. The distributed version should be treated as an initial preview. A GitHub workflow also runs the Lua tests with Lua 5.4, tests the installer, checks public source, and builds the ZIP; see the workflow result for that separate evidence.
