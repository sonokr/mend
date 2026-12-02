--- === Mend ===
---
--- Keeps windows out of a damaged RIGHT screen edge by configuring Rectangle's
--- native `screenEdgeGapRight` / `screenEdgeGapsOnMainScreenOnly` preferences.
--- Mend never watches or moves windows; Rectangle applies the margin itself.
---
--- License: MIT

local obj = {}
obj.__index = obj

obj.name = "Mend"
obj.version = "0.1.2"
obj.author = "sonokr"
obj.homepage = "https://github.com/sonokr/mend"
obj.license = "MIT"

local BUNDLE_ID = "com.knollsoft.Rectangle"
local KEY_GAP = "screenEdgeGapRight"
local KEY_MAIN = "screenEdgeGapsOnMainScreenOnly"
local DEFAULTS = "/usr/bin/defaults"
local CONFIG_KEY = "Mend.config"
local BASELINE_KEY = "Mend.rectangleBaseline"
local RESTORE_PENDING_KEY = "Mend.restorePending"
local RELAUNCH_PENDING_KEY = "Mend.rectangleRelaunchPending"
local RECTANGLE_URL = "https://rectangleapp.com/"
local SOURCE_DIRECTORY = debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or "."
local Brand = dofile(SOURCE_DIRECTORY .. "/brand.lua")

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

local function isFinite(n)
  return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

local function report(e)
  local s = tostring(e)
  if not s:find("^Mend:") then s = "Mend: " .. s end
  print(s)
end

local function safe(f)
  return function(...)
    local ok, e = pcall(f, ...)
    if not ok then report(e) end
  end
end

local function lit(v)
  if type(v) == "string" then return ("%q"):format(v) end
  if type(v) == "table" then
    local parts = {}
    for _, x in ipairs(v) do parts[#parts + 1] = lit(x) end
    return "{" .. table.concat(parts, ", ") .. "}"
  end
  return tostring(v)
end

-- Points are rounded UP to the nearest half point. The epsilon only absorbs
-- binary floating point noise (e.g. 1440 * 0.05 * 2 = 144.00000000000003).
local function roundGap(width, fraction)
  return math.ceil(width * fraction * 2 - 1e-9) / 2
end

---------------------------------------------------------------------------
-- Configuration schema
---------------------------------------------------------------------------

local function isBool(v) return type(v) == "boolean" end
local VALID_MODIFIERS = { cmd = true, alt = true, ctrl = true, shift = true, fn = true }

local FIELDS = {
  screenUUID = { function(v) return type(v) == "string" and #v > 0 and #v <= 128 end,
    "a non-empty string (display UUID)" },
  rightFraction = { function(v) return isFinite(v) and v >= 0 and v <= 0.4 end,
    "a number between 0 and 0.4" },
  showClock = { isBool, "a boolean" },
  clockStyle = { function(v) return v == "pixel" or v == "system" end,
    "'pixel' or 'system'" },
  clockFormat = { function(v)
      if type(v) ~= "string" or #v < 1 or #v > 32 or v:find("[%z\r\n]") then return false end
      local ok, result = pcall(os.date, v, 0)
      return ok and type(result) == "string"
    end, "an os.date format string of 1-32 characters" },
  hotkey = { function(v)
      if v == false then return true end
      if type(v) ~= "table" or type(v[1]) ~= "table" or #v[1] == 0
          or type(v[2]) ~= "string" or #v[2] == 0 or #v[2] > 32 then
        return false
      end
      for key in pairs(v) do if key ~= 1 and key ~= 2 then return false end end
      local seen = {}
      for key, modifier in pairs(v[1]) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #v[1]
            or not VALID_MODIFIERS[modifier] or seen[modifier] then return false end
        seen[modifier] = true
      end
      return true
    end, "false or {{modifiers}, key}" },
  restartRectangle = { isBool, "a boolean" },
  enabled = { isBool, "a boolean" },
}

local function defaultConfig()
  return {
    rightFraction = 0.05,
    showClock = true,
    clockStyle = "pixel",
    clockFormat = "%H:%M",
    hotkey = { { "ctrl", "alt", "cmd" }, "B" },
    restartRectangle = true,
    enabled = true,
  }
end

---------------------------------------------------------------------------
-- Rectangle adapter (static /usr/bin/defaults commands only)
---------------------------------------------------------------------------

local function installed()
  local p = hs.application.pathForBundleID(BUNDLE_ID)
  return type(p) == "string" and p ~= ""
end

local function runningApp()
  local apps = hs.application.applicationsForBundleID(BUNDLE_ID)
  return apps and apps[1] or nil
end

local function run(cmd)
  local out, ok = hs.execute(cmd)
  return out or "", ok and true or false
end

-- Returns {exists=bool, value=number|boolean} or nil, message.
-- A missing key is distinguished from any other failure; failures never lead to writes.
local function readKey(key, wantBool)
  local out, ok = run(("%s read %s %s 2>&1"):format(DEFAULTS, BUNDLE_ID, key))
  if ok then
    local t = (out:gsub("%s+", ""))
    local v
    if wantBool then
      if t == "1" or t == "true" then v = true elseif t == "0" or t == "false" then v = false end
    else
      v = tonumber(t)
      if not isFinite(v) then v = nil end
    end
    if v == nil then return nil, "Unexpected value in Rectangle preferences" end
    return { exists = true, value = v }
  end
  if out:find("does not exist", 1, true) then return { exists = false } end
  return nil, "Could not read Rectangle preferences"
end

local function readState()
  local g, e = readKey(KEY_GAP, false)
  if not g then return nil, nil, e end
  local m, e2 = readKey(KEY_MAIN, true)
  if not m then return nil, nil, e2 end
  return g, m
end

local function writeKey(key, value)
  local arg
  if type(value) == "boolean" then
    arg = "-bool " .. (value and "true" or "false")
  elseif isFinite(value) and math.abs(value) <= 1e6 then
    if value == math.floor(value) then
      arg = ("-int %d"):format(value)
    else
      arg = ("-float %.6g"):format(value)
    end
  else
    return false
  end
  local _, ok = run(("%s write %s %s %s"):format(DEFAULTS, BUNDLE_ID, key, arg))
  return ok
end

local function deleteKey(key)
  local out, ok = run(("%s delete %s %s 2>&1"):format(DEFAULTS, BUNDLE_ID, key))
  return ok or out:find("does not exist", 1, true) ~= nil
end

local function sameState(a, b)
  if a.exists ~= b.exists then return false end
  if not a.exists then return true end
  if type(a.value) == "number" then
    return type(b.value) == "number" and math.abs(a.value - b.value) < 1e-6
  end
  return a.value == b.value
end

local function restoreKey(key, cur, base)
  if sameState(cur, base) then return true end
  if base.exists then return writeKey(key, base.value) end
  return deleteKey(key)
end

---------------------------------------------------------------------------
-- Persistence
---------------------------------------------------------------------------

local function validBaselineEntry(e, wantBool)
  if type(e) ~= "table" or type(e.exists) ~= "boolean" then return false end
  if not e.exists then return true end
  if wantBool then return type(e.value) == "boolean" end
  return isFinite(e.value) and math.abs(e.value) <= 1e6
end

-- Returns baseline | nil (none saved) | nil, message (saved but invalid).
local function loadBaseline()
  local b = hs.settings.get(BASELINE_KEY)
  if b == nil then return nil end
  if type(b) == "table" and validBaselineEntry(b.gap, false) and validBaselineEntry(b.main, true) then
    return { gap = copy(b.gap), main = copy(b.main) }
  end
  return nil, "Saved Rectangle baseline is invalid; Mend will not change Rectangle settings"
end

function obj:_load()
  if self.cfg then return end
  local cfg = defaultConfig()
  local saved = hs.settings.get(CONFIG_KEY)
  if type(saved) == "table" then
    for k, spec in pairs(FIELDS) do
      local v = saved[k]
      if v ~= nil and spec[1](v) then cfg[k] = copy(v) end
    end
  end
  self.cfg = cfg
end

function obj:_persist()
  hs.settings.set(CONFIG_KEY, copy(self.cfg))
end

---------------------------------------------------------------------------
-- Errors
---------------------------------------------------------------------------

function obj:_setError(msg)
  if msg and msg ~= self.err then
    report(msg)
    pcall(hs.alert.show, "Mend: " .. msg)
  end
  self.err = msg
end

---------------------------------------------------------------------------
-- Rectangle restart (bounded, graceful, never force-kills)
---------------------------------------------------------------------------

-- Prefs are already written when this runs, so a restart requested while one is
-- pending is covered by the pending relaunch. The poller only references `self.restart`,
-- so it still finishes (and relaunches Rectangle) if Mend is stopped meanwhile.
function obj:_launchRectangle()
  if hs.application.launchOrFocusByBundleID(BUNDLE_ID) then
    hs.settings.clear(RELAUNCH_PENDING_KEY)
    return true
  end
  self:_setError("Could not relaunch Rectangle; open it manually")
  self:_updateUI()
  return false
end

function obj:_restartRectangle(recovering)
  if self.restart then return end
  local app = runningApp()
  if not app then
    if recovering then self:_launchRectangle() end
    return
  end
  local r = { tries = 0 }
  self.restart = r
  hs.settings.set(RELAUNCH_PENDING_KEY, true)
  if not recovering then app:kill() end
  r.timer = hs.timer.doEvery(0.1, safe(function()
    r.tries = r.tries + 1
    if not runningApp() then
      r.timer:stop()
      self.restart = nil
      self:_launchRectangle()
    elseif r.tries >= 30 then
      r.timer:stop()
      self.restart = nil
      self:_setError("Rectangle did not quit; restart it manually to apply the new margin")
      self:_updateUI()
    end
  end))
end

---------------------------------------------------------------------------
-- Core: make Rectangle's prefs match the desired state
---------------------------------------------------------------------------

function obj:_reconcile()
  local cfg = self.cfg
  local primary = hs.screen.primaryScreen()
  -- Screen topology is transiently absent during sleep/undocking. Do not
  -- interpret that as a request to clear protection and restart Rectangle.
  if not primary or #(hs.screen.allScreens() or {}) == 0 then
    self.selectedPrimary = false
    return
  end
  self.gap, self.active = nil, false
  local target = cfg.screenUUID
  self.selectedPrimary = target ~= nil and primary:getUUID() == target
  if not target then self:_setError(nil); return end -- unconfigured: never touch Rectangle

  if hs.settings.get(RESTORE_PENDING_KEY) then
    self:_setError("A Rectangle restore is pending; retry Restore Previous Rectangle Settings")
    return
  end

  local base, berr = loadBaseline()
  if berr then self:_setError(berr); return end
  local want = 0
  if cfg.enabled and self.selectedPrimary then
    want = roundGap(primary:fullFrame().w, cfg.rightFraction)
  end
  if want == 0 and not base then self:_setError(nil); self.gap = 0; return end
  if not installed() then self:_setError("Rectangle is not installed"); return end

  local g, m, err = readState()
  if err then self:_setError(err); return end
  local needGap = math.abs((g.exists and g.value or 0) - want) > 1e-6
  -- This Rectangle flag scopes ALL edge gaps. Return its original value when
  -- inactive so unrelated top/bottom/left gaps regain their original scope.
  local desiredMain = want > 0 and { exists = true, value = true } or base.main
  local needMain = not sameState(m, desiredMain)
  local changed = false
  if needGap or needMain then
    if not base then -- snapshot existence and value BEFORE the first write; never overwritten
      hs.settings.set(BASELINE_KEY, { gap = copy(g), main = copy(m) })
    end
    if needGap and not writeKey(KEY_GAP, want) then
      self:_setError("Could not write Rectangle preferences"); return
    end
    if needMain and not restoreKey(KEY_MAIN, m, desiredMain) then
      local rolledBack = not needGap or restoreKey(KEY_GAP, { exists = true, value = want }, g)
      self:_setError(rolledBack and "Could not write Rectangle preferences; previous gap restored"
        or "Could not write Rectangle preferences; use Restore Previous Rectangle Settings")
      return
    end
    changed = true
  end
  self.gap, self.active = want, want > 0
  self:_setError(nil)
  if changed and cfg.restartRectangle then self:_restartRectangle() end
end

function obj:_refresh()
  local ok, e = pcall(self._reconcile, self)
  if not ok then self:_setError(tostring(e)) end
  self:_updateUI()
end

---------------------------------------------------------------------------
-- Menu bar item
---------------------------------------------------------------------------

function obj:_clockVisible()
  local c = self.cfg
  return self.started == true and c ~= nil and c.showClock
    and c.screenUUID ~= nil and self.selectedPrimary == true
end

function obj:_drawClock()
  if not self.item then return end
  local text = self:_clockVisible() and os.date(self.cfg.clockFormat) or ""
  local renderKey = tostring(self.active == true) .. "|" .. self.cfg.clockStyle .. "|" .. text
  if renderKey == self.renderKey then return end
  self.clockText, self.renderKey = text, renderKey
  local pixelText = self.cfg.clockStyle == "pixel" and text ~= "" and text or nil
  local image = Brand.render(self.active == true, pixelText, hs)
  local title = self.cfg.clockStyle == "system" and text or ""
  if not image then
    -- Custom date formats may contain letters. Preserve every character using
    -- native text instead of dropping unsupported pixel glyphs.
    image = Brand.render(self.active == true, nil, hs)
    title = text
  end
  self.item:setIcon(image, true) -- Clear a previous image if both render attempts failed.
  self.item:setTitle((not image and title == "") and "Mend" or title)
  self.item:setTooltip((self.tooltip or "Mend") .. "\n" .. os.date("%Y-%m-%d %H:%M"))
end

function obj:_updateUI()
  local item = self.item
  if not item then return end
  local tip
  if self.err then tip = "Mend: " .. self.err
  elseif not self.cfg.screenUUID then tip = "Mend: choose a display"
  elseif self.active then tip = ("Mend: keeping %g pt free on the right edge"):format(self.gap)
  else tip = "Mend: protection inactive" end
  self.tooltip = tip
  self.renderKey = nil
  self:_drawClock()
end

local MOD_SYMBOLS = { cmd = "⌘", alt = "⌥", ctrl = "⌃", shift = "⇧" }
local function hotkeyText(hk)
  local s = ""
  for _, m in ipairs(hk[1]) do s = s .. (MOD_SYMBOLS[m] or m .. "+") end
  return s .. hk[2]:upper()
end

function obj:_configSnippet()
  local c = self.cfg
  local lines = { "spoon.Mend:configure({" }
  if c.screenUUID then lines[#lines + 1] = "  screenUUID = " .. lit(c.screenUUID) .. "," end
  lines[#lines + 1] = "  rightFraction = " .. lit(c.rightFraction) .. ","
  lines[#lines + 1] = "  showClock = " .. lit(c.showClock) .. ","
  lines[#lines + 1] = "  clockStyle = " .. lit(c.clockStyle) .. ","
  lines[#lines + 1] = "  clockFormat = " .. lit(c.clockFormat) .. ","
  lines[#lines + 1] = "  hotkey = " .. lit(c.hotkey) .. ","
  lines[#lines + 1] = "  restartRectangle = " .. lit(c.restartRectangle) .. ","
  lines[#lines + 1] = "})"
  return table.concat(lines, "\n")
end

function obj:_menu()
  local cfg = self.cfg
  local items = {}
  local function add(t) items[#items + 1] = t end
  local function act(f)
    return function(...)
      local ok, e = pcall(f, ...)
      if not ok then report(e); pcall(hs.alert.show, (tostring(e):gsub("^Mend: ?", "Mend: "))) end
    end
  end

  add({ title = "Mend", disabled = true })
  add({ title = os.date("%Y-%m-%d (%a)"), disabled = true })
  add({ title = os.date("Time: %H:%M"), disabled = true })
  add({ title = "-" })
  if self.err then
    add({ title = "Error: " .. self.err, disabled = true })
  elseif not cfg.screenUUID then
    add({ title = "Choose a display to get started", disabled = true })
  end
  if not installed() then
    add({ title = "Open Rectangle Website", fn = act(function() hs.urlevent.openURL(RECTANGLE_URL) end) })
  end

  add({ title = "Enable Protection", checked = cfg.enabled and cfg.screenUUID ~= nil,
        disabled = cfg.screenUUID == nil,
        fn = act(function() self:setEnabled(not self.cfg.enabled) end) })

  local displays, found = {}, false
  for _, s in ipairs(hs.screen.allScreens() or {}) do
    local uuid = s:getUUID()
    local isTarget = uuid == cfg.screenUUID
    found = found or isTarget
    displays[#displays + 1] = { title = s:name() or "Display", checked = isTarget,
      fn = act(function() self:configure({ screenUUID = uuid, enabled = true }) end) }
  end
  if cfg.screenUUID and not found then
    displays[#displays + 1] = { title = "Saved display (not connected)", checked = true, disabled = true }
  end
  if #displays == 0 then displays[1] = { title = "No displays found", disabled = true } end
  add({ title = "Choose Display", menu = displays })

  local edge, matched = {}, false
  for _, p in ipairs({ 1, 2, 3, 5, 8, 10 }) do
    local on = math.abs(cfg.rightFraction * 100 - p) < 1e-6
    matched = matched or on
    edge[#edge + 1] = { title = p .. "%", checked = on,
      fn = act(function() self:configure({ rightFraction = p / 100 }) end) }
  end
  edge[#edge + 1] = { title = "-" }
  edge[#edge + 1] = { title = "Custom...", checked = not matched, fn = act(function()
    local btn, text = hs.dialog.textPrompt("Mend", "Right edge to avoid (%)",
      ("%g"):format(cfg.rightFraction * 100), "Save", "Cancel")
    if btn ~= "Save" then return end
    local pct = tonumber(text)
    if not pct then error("Mend: enter a number from 0 to 40", 0) end
    self:configure({ rightFraction = pct / 100 })
  end) }
  add({ title = "Right Edge", menu = edge })

  add({ title = "Show Clock", checked = cfg.showClock,
        fn = act(function() self:configure({ showClock = not self.cfg.showClock }) end) })
  add({ title = "Clock Style", menu = {
    { title = "Pixel", checked = cfg.clockStyle == "pixel",
      fn = act(function() self:configure({ clockStyle = "pixel" }) end) },
    { title = "System", checked = cfg.clockStyle == "system",
      fn = act(function() self:configure({ clockStyle = "system" }) end) },
  } })
  add({ title = "-" })
  add({ title = "Applies only while the chosen display is the macOS primary display", disabled = true })
  add({ title = cfg.hotkey and ("Shortcut: " .. hotkeyText(cfg.hotkey)) or "Keyboard shortcut disabled",
        disabled = true })
  add({ title = "-" })
  add({ title = "Copy Current Configuration",
        fn = act(function() hs.pasteboard.setContents(self:_configSnippet()) end) })
  add({ title = "Restore Previous Rectangle Settings...", fn = act(function()
    local btn = hs.dialog.blockAlert("Restore previous Rectangle settings?",
      "Mend will put Rectangle's right-edge gap settings back to what they were before Mend " ..
      "first changed them, and turn protection off.", "Restore", "Cancel")
    if btn == "Restore" then
      local ok, e = self:restoreRectangle()
      hs.alert.show(ok and "Mend: Rectangle settings restored" or ("Mend: " .. tostring(e)))
    end
  end) })
  return items
end

---------------------------------------------------------------------------
-- Hotkey
---------------------------------------------------------------------------

function obj:_bindHotkey()
  if self.hotkeyObj then self.hotkeyObj:delete(); self.hotkeyObj = nil end
  local hk = self.cfg.hotkey
  if not hk then return end
  local ok, h = pcall(hs.hotkey.new, hk[1], hk[2], safe(function()
    self:toggle()
    hs.alert.show(self.cfg.enabled and "Mend: protection on" or "Mend: protection off")
  end))
  if ok and h then self.hotkeyObj = h:enable() else report("could not bind hotkey") end
end

---------------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------------

--- Mend:configure(opts) -> Mend
--- Validates all options first (raising before any change), then merges them over
--- the saved configuration and persists the result.
function obj:configure(opts)
  opts = opts or {}
  if type(opts) ~= "table" then error("Mend: configure expects a table", 2) end
  for k, v in pairs(opts) do
    local spec = FIELDS[k]
    if not spec then error("Mend: unknown option '" .. tostring(k) .. "'", 2) end
    if not spec[1](v) then error(("Mend: option '%s' must be %s"):format(k, spec[2]), 2) end
  end
  self:_load()
  for k, v in pairs(opts) do self.cfg[k] = copy(v) end
  if opts.enabled == true then hs.settings.clear(RESTORE_PENDING_KEY) end
  self:_persist()
  if self.started then
    self:_bindHotkey()
    self:_refresh()
  end
  return self
end

function obj:start()
  if self.started then return self end
  self:_load()
  local item = hs.menubar.new(true, "Mend")
  if not item then error("Mend: could not create the menu bar item", 2) end
  self.item = item
  item:setMenu(function() return self:_menu() end)
  self.started = true
  self:_bindHotkey()
  self.screenWatcher = hs.screen.watcher.new(function()
    if self.debounce then self.debounce:stop() end
    self.debounce = hs.timer.doAfter(0.15, safe(function()
      self.debounce = nil
      self:_refresh()
    end))
  end):start()
  self.clockTimer = hs.timer.doEvery(1, safe(function() self:_drawClock() end))
  self:_refresh()
  if hs.settings.get(RELAUNCH_PENDING_KEY) and not self.restart then
    self:_restartRectangle(true)
  end
  return self
end

--- Stops UI, timers and watchers. Does NOT restore Rectangle's settings
--- (use restoreRectangle() before uninstalling).
function obj:stop()
  if not self.started then return self end
  self.started = false
  if self.clockTimer then self.clockTimer:stop(); self.clockTimer = nil end
  if self.debounce then self.debounce:stop(); self.debounce = nil end
  if self.screenWatcher then self.screenWatcher:stop(); self.screenWatcher = nil end
  if self.hotkeyObj then self.hotkeyObj:delete(); self.hotkeyObj = nil end
  if self.item then self.item:delete(); self.item = nil end
  self.clockText = nil
  self.renderKey = nil
  -- Never strand Rectangle: if it already quit, relaunch now; otherwise the bounded
  -- poller keeps running (it is independent of the started state) and relaunches it.
  local r = self.restart
  if r and not runningApp() then
    r.timer:stop()
    self.restart = nil
    self:_launchRectangle()
  end
  return self
end

function obj:setEnabled(enabled)
  if type(enabled) ~= "boolean" then error("Mend: setEnabled expects a boolean", 2) end
  self:_load()
  self.cfg.enabled = enabled
  if enabled then hs.settings.clear(RESTORE_PENDING_KEY) end
  self:_persist()
  if self.started then self:_refresh() end
  return self
end

function obj:toggle()
  self:_load()
  return self:setEnabled(not self.cfg.enabled)
end

function obj:status()
  self:_load()
  return {
    configured = self.cfg.screenUUID ~= nil,
    enabled = self.cfg.enabled,
    active = self.active == true,
    clockVisible = self:_clockVisible() and true or false,
    gap = self.gap,
    error = self.err,
    pendingRestart = self.restart ~= nil or hs.settings.get(RELAUNCH_PENDING_KEY) == true,
    baselineSaved = hs.settings.get(BASELINE_KEY) ~= nil,
    started = self.started == true,
  }
end

--- Restores ONLY the two Rectangle keys Mend owns to their saved original state
--- (removing keys that did not exist), turns protection off and releases ownership.
--- Returns true, or false plus a message (the saved baseline is kept on failure).
function obj:restoreRectangle()
  self:_load()
  self.cfg.enabled = false -- nothing may reapply until the user enables protection again
  self:_persist()
  hs.settings.set(RESTORE_PENDING_KEY, true)
  local base, berr = loadBaseline()
  local fail
  if berr then
    fail = berr
  elseif base then
    if not installed() then
      fail = "Rectangle is not installed"
    else
      local g, m, err = readState()
      if err then
        fail = err
      else
        local okG = restoreKey(KEY_GAP, g, base.gap)
        local okM = restoreKey(KEY_MAIN, m, base.main)
        if okG and okM then
          hs.settings.clear(BASELINE_KEY)
          if (not sameState(g, base.gap) or not sameState(m, base.main)) and self.cfg.restartRectangle then
            self:_restartRectangle()
          end
        else
          fail = "Could not restore Rectangle preferences"
        end
      end
    end
  end
  if fail then
    self:_setError(fail)
    self:_updateUI()
    return false, fail
  end
  self.gap, self.active = nil, false
  hs.settings.clear(RESTORE_PENDING_KEY)
  if self.started then self:_refresh() else self:_setError(nil) end
  return true
end

return obj
