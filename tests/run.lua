-- Pure Lua test runner (Lua 5.1+ / LuaJIT / 5.4). Run from the repository root:
--   luajit tests/run.lua      or      lua tests/run.lua
-- Uses a fake `hs` (tests/mock_hs.lua); nothing touches a real system.
local script = (arg and arg[0]) or "tests/run.lua"
local ROOT = script:match("^(.*)/tests/[^/]*$") or "."
local newEnv = dofile(ROOT .. "/tests/mock_hs.lua")

-- Deterministic clock: os.date("%H:%M") returns CLOCK when set.
local CLOCK
local realDate = os.date
os.date = function(fmt, ...)
  if fmt == "%H:%M" and CLOCK then return CLOCK end
  return realDate(fmt, ...)
end

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("ok   - " .. name)
  else failed = failed + 1; print("FAIL - " .. name .. "\n       " .. tostring(err)) end
end

local function eq(a, b, msg)
  if a ~= b then error((msg or "values differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function truthy(v, msg) if not v then error(msg or "expected truthy", 2) end end

local function boot(setup)
  CLOCK = nil
  local env = newEnv()
  env.screens = { { uuid = "UUID-A", name = "Main", w = 1440 }, { uuid = "UUID-B", name = "Ext", w = 2560 } }
  env.primary = 1
  if setup then setup(env) end
  local Mend = dofile(ROOT .. "/Mend.spoon/init.lua")
  return env, Mend
end

local function bar(env) return env.menubars[#env.menubars] end
local function find(items, title)
  for _, it in ipairs(items) do
    if it.title == title then return it end
    if it.menu then local r = find(it.menu, title); if r then return r end end
  end
end
local function menuItem(env, title) return find(bar(env).menuFn(), title) end
local function switchPrimary(env, idx)
  env.primary = idx
  env.watchers[1].fn()
  env.fire(0.15)
end
local function nwrites(env) return #env.writes end

---------------------------------------------------------------------------

test("metadata", function()
  local _, M = boot()
  eq(M.name, "Mend"); eq(M.version, "0.1.3"); eq(M.author, "sonokr"); eq(M.license, "MIT")
  eq(M.homepage, "https://github.com/sonokr/mend")
end)

test("unconfigured start: no prefs access, no restart, menu offers Choose Display", function()
  local env, M = boot(function(e) e.running = true end)
  M:start()
  eq(#env.execs, 0, "no defaults commands"); eq(env.kills, 0)
  eq(bar(env).autosave, "Mend")
  local st = M:status()
  eq(st.configured, false); eq(st.active, false); eq(st.clockVisible, false); eq(st.baselineSaved, false)
  truthy(menuItem(env, "Choose Display"), "Choose Display menu")
  eq(menuItem(env, "Enable Protection").disabled, true)
  M:setEnabled(true); M:toggle(); M:toggle()
  eq(#env.execs, 0, "toggling while unconfigured touches nothing")
  eq(M:restoreRectangle(), true)
  eq(#env.execs, 0, "restore without baseline touches nothing")
end)

test("selected primary: gap rounded up to half points and applied", function()
  local cases = { { 1440, 0.05, 72 }, { 1512, 0.05, 76 }, { 1001, 0.05, 50.5 }, { 1000, 0.0125, 12.5 } }
  for _, c in ipairs(cases) do
    local env, M = boot(function(e) e.screens[1].w = c[1] end)
    M:configure({ screenUUID = "UUID-A", rightFraction = c[2], hotkey = false }):start()
    eq(env.prefs.gap, c[3], "gap for width " .. c[1])
    eq(env.prefs.main, true)
    eq(M:status().gap, c[3]); eq(M:status().active, true)
  end
end)

test("external primary: gap 0 and original scope; follows primary changes (debounced)", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  eq(env.prefs.gap, 72)
  local before = nwrites(env)
  for _ = 1, 3 do env.watchers[1].fn() end
  eq(env.activeTimers(0.15), 1, "rapid events collapse into one pending refresh")
  eq(nwrites(env), before, "nothing applied before debounce elapses")
  env.primary = 2
  env.fire(0.15)
  eq(env.prefs.gap, 0); eq(env.prefs.main, nil)
  eq(M:status().active, false); eq(M:status().gap, 0)
  switchPrimary(env, 1)
  eq(env.prefs.gap, 72, "returns when the selected display is primary again")
end)

test("selected display not primary does not apply a gap", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-B", hotkey = false }):start()
  eq(env.prefs.gap or 0, 0); eq(env.prefs.main, nil)
  eq(#env.execs, 0, "no ownership or preference access before protection is needed")
  eq(M:status().active, false); eq(M:status().gap, 0)
end)

test("protection disabled: nothing touched, clock still shown; disabling later sets gap 0", function()
  CLOCK = nil
  local env, M = boot()
  CLOCK = "09:05"
  M:configure({ screenUUID = "UUID-A", enabled = false, hotkey = false }):start()
  eq(#env.execs, 0, "no prefs access while disabled and never owned")
  eq(bar(env).title, ""); eq(M.clockText, "09:05"); eq(M:status().clockVisible, true)
  truthy(bar(env).icon.width > 18, "clock pixels share the status image")
  M:setEnabled(true)
  eq(env.prefs.gap, 72)
  M:setEnabled(false)
  eq(env.prefs.gap, 0)
  eq(M.clockText, "09:05", "clock stays with protection off")
end)

test("clock: redraws only on change, hidden when another display is primary", function()
  local env, M = boot()
  CLOCK = "09:05"
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  local calls = bar(env).titleCalls
  env.fire(1)
  eq(bar(env).titleCalls, calls, "unchanged minute: no redraw")
  CLOCK = "09:06"; env.fire(1)
  eq(M.clockText, "09:06"); eq(bar(env).title, ""); eq(bar(env).titleCalls, calls + 1)
  switchPrimary(env, 2)
  eq(bar(env).title, ""); eq(M:status().clockVisible, false)
  switchPrimary(env, 1)
  eq(M.clockText, "09:06", "clock returns with the selected display as primary")
  M:configure({ screenUUID = "UUID-B" })
  eq(bar(env).title, "", "selected non-primary display shows no clock")
  M:configure({ screenUUID = "UUID-A", showClock = false })
  eq(bar(env).title, "")
end)

test("persistence: saved fields load, configure overrides, baseline never in config", function()
  local env, M = boot(function(e)
    e.store["Mend.config"] = { screenUUID = "UUID-B", rightFraction = 0.1, showClock = false,
      clockFormat = "%H", restartRectangle = "yes", bogus = 1 }
  end)
  M:configure({ rightFraction = 0.02 })
  local c = env.store["Mend.config"]
  eq(c.screenUUID, "UUID-B"); eq(c.rightFraction, 0.02); eq(c.showClock, false); eq(c.clockFormat, "%H")
  eq(c.restartRectangle, true, "invalid saved value falls back to default"); eq(c.bogus, nil)
  eq(env.store["Mend.rectangleBaseline"], nil); eq(#env.execs, 0)
  -- a fresh "reload" picks the saved values up
  local _, M2 = boot(function(e) e.store["Mend.config"] = c end)
  eq(M2:status().configured, true)
end)

test("clock style: pixel digits, optional native text, and custom-format fallback", function()
  local env, M = boot()
  CLOCK = "09:05"
  M:configure({screenUUID="UUID-A",hotkey=false}):start()
  eq(bar(env).title, ""); eq(bar(env).icon.width, 60)
  eq(menuItem(env,"Pixel").checked,true)
  local first = bar(env).icon
  env.fire(1); eq(bar(env).icon, first, "same minute reuses the displayed image")
  CLOCK = "09:06"; env.fire(1)
  truthy(bar(env).icon ~= first, "minute change renders new pixels")
  menuItem(env,"System").fn()
  eq(bar(env).title, "09:06"); eq(bar(env).icon.width, 18)
  eq(env.store["Mend.config"].clockStyle,"system")
  M:configure({clockStyle="pixel", clockFormat="ABC"})
  eq(bar(env).title,"ABC", "unrenderable formats preserve their text")
  eq(bar(env).icon.width,18)
  M:configure({clockFormat="%H:%M",showClock=false})
  eq(bar(env).title,""); eq(bar(env).icon.width,18)
end)

test("image decoder failure clears old pixels and retains a usable text clock", function()
  local env, M = boot()
  CLOCK = "09:05"
  M:configure({screenUUID="UUID-A",hotkey=false}):start()
  truthy(bar(env).icon)
  env.hs.image.imageFromURL = function() return nil end
  CLOCK = "09:06"; env.fire(1)
  eq(bar(env).icon, nil, "stale clock image is removed")
  eq(bar(env).title, "09:06", "time remains available as text")
  M:configure({showClock=false})
  eq(bar(env).title, "Mend", "menu remains reachable without any image")
end)

test("invalid configuration raises before any side effect", function()
  local env, M = boot()
  local bad = {
    { rightFraction = -0.1 }, { rightFraction = 0.41 }, { rightFraction = "0.1" }, { rightFraction = 0 / 0 },
    { clockFormat = "" }, { clockFormat = string.rep("x", 100) }, { clockFormat = 5 },
    { clockFormat = "*t" }, { clockFormat = "%H\n%M" },
    { showClock = "yes" }, { hotkey = { "x" } }, { restartRectangle = 1 }, { screenUUID = 5 },
    { clockStyle = "unsupported" },
    { nonsense = true }, { screenUUID = "UUID-A", rightFraction = 0.9 },
    { hotkey = { {}, "B" } }, { hotkey = { { "unknown" }, "B" } },
    { hotkey = { { named = "ctrl" }, "B" } }, { hotkey = { { "ctrl", "ctrl" }, "B" } },
  }
  for i, opts in ipairs(bad) do
    local ok, err = pcall(M.configure, M, opts)
    eq(ok, false, "case " .. i .. " must fail")
    truthy(tostring(err):find("Mend:", 1, true), "message mentions Mend")
  end
  eq(env.store["Mend.config"], nil, "nothing persisted"); eq(#env.execs, 0)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  local w = nwrites(env)
  pcall(M.configure, M, { rightFraction = 0.9 })
  eq(nwrites(env), w); eq(env.prefs.gap, 72); eq(env.store["Mend.config"].rightFraction, 0.05)
end)

test("Rectangle missing: no defaults commands, error reported, website only on click", function()
  local env, M = boot(function(e) e.installed = false end)
  M:configure({ screenUUID = "UUID-A" }):start()
  eq(#env.execs, 0); eq(M:status().error, "Rectangle is not installed"); eq(M:status().active, false)
  local item = menuItem(env, "Open Rectangle Website")
  truthy(item); eq(#env.opened, 0)
  item.fn()
  eq(env.opened[1], "https://rectangleapp.com/")
  eq(M:restoreRectangle(), true); eq(#env.execs, 0)
end)

test("unchanged preferences: no write, no baseline, no restart", function()
  local env, M = boot(function(e) e.prefs.gap = 72; e.prefs.main = true; e.running = true end)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  eq(nwrites(env), 0); eq(env.kills, 0); eq(M:status().baselineSaved, false); eq(M:status().active, true)
end)

test("read failure other than missing key: no writes, error surfaced", function()
  local env, M = boot(function(e) e.failReads = true end)
  M:configure({ screenUUID = "UUID-A" }):start()
  eq(nwrites(env), 0); truthy(M:status().error); eq(M:status().active, false)
end)

test("invalid saved baseline blocks all prefs writes", function()
  local env, M = boot(function(e) e.store["Mend.rectangleBaseline"] = { gap = "x" } end)
  M:configure({ screenUUID = "UUID-A" }):start()
  eq(#env.execs, 0); truthy(M:status().error)
  eq(M:restoreRectangle(), false); eq(#env.execs, 0)
end)

test("restore: originally missing keys are deleted, ownership released, no reapply", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  local b = env.store["Mend.rectangleBaseline"]
  eq(b.gap.exists, false); eq(b.main.exists, false)
  M:configure({ rightFraction = 0.1 })
  eq(env.prefs.gap, 144)
  eq(env.store["Mend.rectangleBaseline"].gap.exists, false, "baseline never overwritten")
  eq(M:restoreRectangle(), true)
  eq(env.prefs.gap, nil); eq(env.prefs.main, nil)
  eq(env.store["Mend.rectangleBaseline"], nil)
  local st = M:status()
  eq(st.enabled, false); eq(st.baselineSaved, false); eq(st.active, false)
  eq(env.store["Mend.config"].enabled, false)
  local w = nwrites(env)
  switchPrimary(env, 2); switchPrimary(env, 1)
  eq(nwrites(env), w, "screen changes after restore must not reapply")
  M:setEnabled(true)
  eq(env.prefs.gap, 144, "explicit enable applies again")
end)

test("restore: existing values and mixed existence are preserved", function()
  local env, M = boot(function(e) e.prefs.gap = 10 end) -- gap exists, main missing
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  eq(env.prefs.gap, 72)
  eq(M:restoreRectangle(), true)
  eq(env.prefs.gap, 10); eq(env.prefs.main, nil)
  local env2, M2 = boot(function(e) e.prefs.gap = 10; e.prefs.main = false end)
  M2:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  M2:restoreRectangle()
  eq(env2.prefs.gap, 10); eq(env2.prefs.main, false)
end)

test("restore without a target uses a baseline left by a previous run", function()
  local env, M = boot(function(e)
    e.prefs.gap = 72; e.prefs.main = true
    e.store["Mend.rectangleBaseline"] = { gap = { exists = false }, main = { exists = false } }
  end)
  M:start()
  eq(#env.execs, 0, "unconfigured start leaves prefs alone even with a baseline")
  eq(M:restoreRectangle(), true)
  eq(env.prefs.gap, nil); eq(env.prefs.main, nil); eq(env.store["Mend.rectangleBaseline"], nil)
end)

test("failed restore keeps the baseline and can be retried", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  env.failWrites = true
  local ok = M:restoreRectangle()
  eq(ok, false); truthy(env.store["Mend.rectangleBaseline"], "baseline kept"); eq(M:status().enabled, false)
  env.failWrites = false
  eq(M:restoreRectangle(), true); eq(env.store["Mend.rectangleBaseline"], nil); eq(env.prefs.gap, nil)
end)

test("stop cleans up, is idempotent, does not restore prefs; start is idempotent", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-A" }):start():start()
  eq(#env.menubars, 1, "second start is a no-op")
  eq(#env.hotkeys, 1); eq(env.hotkeys[1].mods[1], "ctrl"); eq(env.hotkeys[1].key, "B")
  M:stop(); M:stop()
  eq(bar(env).deleted, true); eq(env.watchers[1].running, false); eq(env.hotkeys[1].deleted, true)
  eq(env.activeTimers(), 0); eq(M:status().started, false)
  eq(M:status().clockVisible, false)
  eq(env.prefs.gap, 72, "stop leaves Rectangle's settings alone")
  M:start()
  eq(#env.menubars, 2); eq(env.activeTimers(1), 1); eq(env.menubars[2].deleted, false)
end)

test("restart only when Rectangle is running; relaunch after it quits", function()
  local env, M = boot(function(e) e.running = false end)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  eq(env.kills, 0); eq(env.launches, 0); eq(M:status().pendingRestart, false)
  local env2, M2 = boot(function(e) e.running = true end)
  M2:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  eq(env2.kills, 1); eq(M2:status().pendingRestart, true); eq(env2.launches, 0)
  M2:configure({ rightFraction = 0.1 })
  eq(env2.prefs.gap, 144); eq(env2.kills, 1, "reconfigure during pending restart is coalesced")
  env2.fire(0.1)
  eq(env2.launches, 0, "still running: keep waiting")
  env2.running = false
  env2.fire(0.1)
  eq(env2.launches, 1); eq(M2:status().pendingRestart, false); eq(env2.activeTimers(0.1), 0)
end)

test("restartRectangle=false never quits Rectangle", function()
  local env, M = boot(function(e) e.running = true end)
  M:configure({ screenUUID = "UUID-A", restartRectangle = false, hotkey = false }):start()
  eq(env.prefs.gap, 72); eq(env.kills, 0)
end)

test("restart timeout: bounded, error surfaced, no force kill or relaunch", function()
  local env, M = boot(function(e) e.running = true end)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  for _ = 1, 30 do env.fire(0.1) end
  eq(M:status().pendingRestart, true); eq(env.launches, 0); eq(env.kills, 1)
  truthy(tostring(M:status().error):find("did not quit", 1, true))
  eq(env.activeTimers(0.1), 0)
end)

test("temporary loss of all displays does not rewrite preferences or restart", function()
  local env, M = boot(function(e) e.running = true end)
  M:configure({ screenUUID = "UUID-A", hotkey = false, restartRectangle = false }):start()
  local writes, kills = nwrites(env), env.kills
  env.primary = 99
  env.watchers[1].fn(); env.fire(0.15)
  eq(nwrites(env), writes); eq(env.prefs.gap, 72); eq(env.kills, kills)
  eq(M:status().clockVisible, false)
  switchPrimary(env, 1)
  eq(M:status().active, true); eq(nwrites(env), writes)
end)

test("inactive protection restores original scope of unrelated edge gaps", function()
  local env, M = boot(function(e) e.prefs.gap = 9; e.prefs.main = false end)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  eq(env.prefs.main, true)
  M:setEnabled(false)
  eq(env.prefs.gap, 0); eq(env.prefs.main, false)
end)

test("corrupt scalar and out-of-range baselines fail without throwing or writing", function()
  for _, value in ipairs({ 7, "invalid", { gap = { exists = true, value = 1e7 }, main = { exists = false } } }) do
    local env, M = boot(function(e) e.store["Mend.rectangleBaseline"] = value end)
    M:configure({screenUUID="UUID-A",hotkey=false}):start()
    local called, restored = pcall(M.restoreRectangle, M)
    eq(called, true); eq(restored, false); eq(#env.execs, 0)
  end
end)

test("partial write restores the previous gap and retains recovery baseline", function()
  local env, M = boot(function(e) e.prefs.gap = 9; e.prefs.main = false; e.failWriteKey = "main" end)
  M:configure({screenUUID="UUID-A",hotkey=false}):start()
  eq(env.prefs.gap, 9); eq(env.prefs.main, false)
  truthy(M:status().error); truthy(env.store["Mend.rectangleBaseline"])
  eq(env.kills, 0)
end)

test("failed restore is not overwritten by later display refresh or reload", function()
  local env, M = boot(function(e) e.prefs.gap = 9; e.prefs.main = false end)
  M:configure({screenUUID="UUID-A",hotkey=false}):start()
  env.failWriteKey = "main"
  eq(M:restoreRectangle(), false); eq(env.prefs.gap, 9)
  local before = nwrites(env)
  env.watchers[1].fn(); env.fire(0.15)
  eq(nwrites(env), before); eq(env.prefs.gap, 9)
  M:stop()
  local M2 = dofile(ROOT .. "/Mend.spoon/init.lua")
  M2:start(); eq(nwrites(env), before)
  env.failWriteKey = nil
  eq(M2:restoreRectangle(), true); eq(env.prefs.gap, 9); eq(env.prefs.main, false)
end)

test("failed Rectangle relaunch is reported and recovered on the next start", function()
  local env, M = boot(function(e) e.running = true; e.failLaunch = true end)
  M:configure({screenUUID="UUID-A",hotkey=false}):start()
  env.running = false; env.fire(0.1)
  truthy(M:status().error:find("relaunch",1,true))
  eq(env.store["Mend.rectangleRelaunchPending"], true)
  M:stop(); env.failLaunch = false
  local M2 = dofile(ROOT .. "/Mend.spoon/init.lua")
  M2:start(); eq(env.launches, 2); eq(env.running, true)
  eq(env.store["Mend.rectangleRelaunchPending"], nil)
end)

test("stop during pending restart never strands Rectangle", function()
  local env, M = boot(function(e) e.running = true end)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  env.running = false -- already quit
  M:stop()
  eq(env.launches, 1); eq(env.activeTimers(0.1), 0)
  local env2, M2 = boot(function(e) e.running = true end)
  M2:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  M2:stop()
  eq(env2.launches, 0); eq(env2.activeTimers(0.1), 1, "poller outlives stop")
  env2.running = false; env2.fire(0.1)
  eq(env2.launches, 1); eq(env2.activeTimers(0.1), 0)
end)

test("hotkey toggles protection; hotkey=false binds nothing; rebind on configure", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-A" }):start()
  env.hotkeys[1].fn()
  eq(M:status().enabled, false); eq(env.prefs.gap, 0)
  env.hotkeys[1].fn()
  eq(env.prefs.gap, 72)
  M:configure({ hotkey = { { "cmd" }, "M" } })
  eq(env.hotkeys[1].deleted, true); eq(env.hotkeys[2].key, "M")
  M:configure({ hotkey = false })
  eq(env.hotkeys[2].deleted, true); eq(#env.hotkeys, 2)
end)

test("menu actions: choose display, edge presets, custom prompt, clock toggle", function()
  local env, M = boot()
  M:start()
  eq(menuItem(env, "Main").checked, false)
  menuItem(env, "Ext").fn()
  eq(M:status().configured, true); eq(env.store["Mend.config"].screenUUID, "UUID-B")
  eq(menuItem(env, "Ext").checked, true)
  menuItem(env, "Main").fn()
  eq(env.prefs.gap, 72)
  menuItem(env, "8%").fn()
  eq(env.store["Mend.config"].rightFraction, 0.08); eq(menuItem(env, "8%").checked, true)
  env.promptButton, env.promptText = "Save", "2.5"
  menuItem(env, "Custom...").fn()
  eq(env.store["Mend.config"].rightFraction, 0.025)
  env.promptText = "abc"
  menuItem(env, "Custom...").fn()
  eq(env.store["Mend.config"].rightFraction, 0.025, "bad input ignored")
  env.promptButton, env.promptText = "Cancel", "9"
  menuItem(env, "Custom...").fn()
  eq(env.store["Mend.config"].rightFraction, 0.025)
  menuItem(env, "Show Clock").fn()
  eq(env.store["Mend.config"].showClock, false); eq(bar(env).title, "")
  menuItem(env, "Copy Current Configuration").fn()
  truthy(env.clipboard:find('screenUUID = "UUID-A"', 1, true))
  truthy(find(bar(env).menuFn(), "Shortcut: ⌃⌥⌘B"))
end)

test("menu restore asks for confirmation first", function()
  local env, M = boot(function(e) e.prefs.gap = 10; e.prefs.main = false end)
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  env.dialogButton = "Cancel"
  menuItem(env, "Restore Previous Rectangle Settings...").fn()
  eq(env.prefs.gap, 72); eq(M:status().enabled, true)
  env.dialogButton = "Restore"
  menuItem(env, "Restore Previous Rectangle Settings...").fn()
  eq(env.prefs.gap, 10); eq(env.prefs.main, false); eq(M:status().enabled, false)
end)

test("only static defaults commands are ever executed", function()
  local env, M = boot()
  M:configure({ screenUUID = "UUID-A", hotkey = false }):start()
  M:restoreRectangle()
  for _, cmd in ipairs(env.execs) do
    truthy(cmd:find("^/usr/bin/defaults (%a+) com%.knollsoft%.Rectangle screenEdgeGap"), cmd)
    truthy(not cmd:find("[;|`$&<>]", 1) or cmd:find(" 2>&1$"), cmd)
  end
end)

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
