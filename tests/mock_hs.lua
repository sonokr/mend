-- Minimal in-memory fake of the Hammerspoon APIs Mend uses. No live system access.
local function copy(v)
  if type(v) ~= "table" then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = copy(x) end
  return o
end

return function()
  local env = {
    prefs = {}, writes = {}, execs = {}, installed = true, running = false,
    kills = 0, launches = 0, alerts = {}, opened = {}, clipboard = nil, store = {},
    timers = {}, watchers = {}, hotkeys = {}, menubars = {},
    screens = {}, primary = 1, failWrites = false, failReads = false,
    dialogButton = "Cancel", promptButton = "Cancel", promptText = "",
  }
  local KEYMAP = { screenEdgeGapRight = "gap", screenEdgeGapsOnMainScreenOnly = "main" }
  local hs = {}

  hs.execute = function(cmd)
    env.execs[#env.execs + 1] = cmd
    local c = cmd:gsub(" 2>&1$", "")
    local verb, key, rest = c:match("^/usr/bin/defaults (%a+) com%.knollsoft%.Rectangle (%S+)%s*(.*)$")
    local k = KEYMAP[key or ""]
    assert(verb and k, "unexpected command: " .. cmd)
    if verb == "read" then
      if env.failReads then return "unexpected failure\n", false, "exit", 1 end
      local v = env.prefs[k]
      if v == nil then
        return "The domain/default pair of (com.knollsoft.Rectangle, " .. key .. ") does not exist\n", false, "exit", 1
      end
      if type(v) == "boolean" then v = v and "1" or "0" end
      return tostring(v) .. "\n", true, "exit", 0
    elseif verb == "write" then
      if env.failWrites or env.failWriteKey == k then return "error", false, "exit", 1 end
      local kind, val = rest:match("^%-(%a+) (%S+)$")
      assert(kind, "bad write args: " .. cmd)
      local v
      if kind == "bool" then v = (val == "true") else v = tonumber(val) end
      env.prefs[k] = v
      env.writes[#env.writes + 1] = "write " .. k
      return "", true, "exit", 0
    elseif verb == "delete" then
      if env.failWrites or env.failWriteKey == k then return "error", false, "exit", 1 end
      env.prefs[k] = nil
      env.writes[#env.writes + 1] = "delete " .. k
      return "", true, "exit", 0
    end
    error("unexpected verb " .. verb)
  end

  hs.settings = {
    get = function(k) return copy(env.store[k]) end,
    set = function(k, v) env.store[k] = copy(v) end,
    clear = function(k) env.store[k] = nil end,
  }

  local function mk(s)
    return {
      getUUID = function() return s.uuid end,
      name = function() return s.name end,
      fullFrame = function() return { x = 0, y = 0, w = s.w, h = 900 } end,
    }
  end
  hs.screen = {
    allScreens = function()
      local out = {}
      for i, s in ipairs(env.screens) do out[i] = mk(s) end
      return out
    end,
    primaryScreen = function() return env.screens[env.primary] and mk(env.screens[env.primary]) or nil end,
    watcher = { new = function(fn)
      local w = { fn = fn, running = false }
      function w:start() self.running = true; return self end
      function w:stop() self.running = false; return self end
      env.watchers[#env.watchers + 1] = w
      return w
    end },
  }

  local function newTimer(kind, interval, fn)
    local t = { kind = kind, interval = interval, fn = fn, running = true }
    function t:stop() self.running = false; return self end
    function t:fire() if self.running then if self.kind == "after" then self.running = false end; self.fn(self) end end
    env.timers[#env.timers + 1] = t
    return t
  end
  hs.timer = {
    doEvery = function(i, fn) return newTimer("every", i, fn) end,
    doAfter = function(i, fn) return newTimer("after", i, fn) end,
  }
  function env.fire(interval)
    local list = {}
    for _, t in ipairs(env.timers) do list[#list + 1] = t end
    for _, t in ipairs(list) do if t.running and t.interval == interval then t:fire() end end
  end
  function env.activeTimers(interval)
    local n = 0
    for _, t in ipairs(env.timers) do
      if t.running and (interval == nil or t.interval == interval) then n = n + 1 end
    end
    return n
  end

  hs.menubar = { new = function(_, name)
    local m = { autosave = name, titleCalls = 0, deleted = false }
    function m:setTitle(t) self.title = t; self.titleCalls = self.titleCalls + 1; return self end
    function m:setIcon(i, tpl) self.icon = i; self.template = tpl; return self end
    function m:setTooltip(t) self.tooltip = t; return self end
    function m:setMenu(f) self.menuFn = f; return self end
    function m:delete() self.deleted = true end
    env.menubars[#env.menubars + 1] = m
    return m
  end }

  hs.canvas = { new = function(frame)
    local c = { frame = frame, elements = {} }
    function c:appendElements(...)
      for _, element in ipairs({...}) do self.elements[#self.elements + 1] = element end
      return self
    end
    function c:imageFromCanvas()
      return { width = self.frame.w, pixels = copy(self.elements),
        template = function(img, v) img.isTemplate = v; return img end }
    end
    function c:delete() end
    return c
  end }

  hs.hotkey = { new = function(mods, key, fn)
    local h = { mods = mods, key = key, fn = fn, enabled = false, deleted = false }
    function h:enable() self.enabled = true; return self end
    function h:delete() self.deleted = true; self.enabled = false end
    env.hotkeys[#env.hotkeys + 1] = h
    return h
  end }

  hs.application = {
    pathForBundleID = function(id)
      assert(id == "com.knollsoft.Rectangle")
      return env.installed and "/Applications/Rectangle.app" or nil
    end,
    applicationsForBundleID = function()
      if env.running then return { { kill = function() env.kills = env.kills + 1; return true end } } end
      return {}
    end,
    launchOrFocusByBundleID = function(id)
      assert(id == "com.knollsoft.Rectangle")
      env.launches = env.launches + 1
      if env.failLaunch then return false end
      env.running = true
      return true
    end,
  }

  hs.alert = { show = function(msg) env.alerts[#env.alerts + 1] = msg end }
  hs.dialog = {
    blockAlert = function() return env.dialogButton end,
    textPrompt = function() return env.promptButton, env.promptText end,
  }
  hs.pasteboard = { setContents = function(s) env.clipboard = s end }
  hs.urlevent = { openURL = function(u) env.opened[#env.opened + 1] = u end }

  env.hs = hs
  _G.hs = hs
  return env
end
