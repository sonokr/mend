-- Run: luajit tests/brand.lua  (from repo root)
local Brand = dofile("Mend.spoon/brand.lua")
local function eq(a, b, m) if a ~= b then error((m or "eq") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function ok(v, m) if not v then error(m or "assert", 2) end end

-- pattern copies
local a, b = Brand.pattern(true), Brand.pattern(true)
ok(a ~= b, "fresh table"); a[1] = "xxxxxxx"; eq(Brand.pattern(true)[1], ".####..", "copy isolated")
eq(#Brand.pattern(false), 7); eq(Brand.pattern(true)[3], "#...+++"); eq(Brand.pattern(false)[3], "#......")

-- palette
eq(Brand.palette.ink.red, 0.067); eq(Brand.palette.ivory.green, 0.94); eq(Brand.palette.mint.blue, 0.67)

-- icon layout
local L = Brand.layout(true)
eq(L.width, 18); eq(L.height, 18)
local body, accent = 0, 0
for _, p in ipairs(L.pixels) do
  eq(p.w, 2); eq(p.h, 2)
  for _, v in ipairs({ p.x, p.y }) do eq(v, math.floor(v), "integer"); ok(v >= 2 and v <= 14, "bounds") end
  if p.accent then accent = accent + 1 else body = body + 1 end
end
eq(accent, 7); eq(body, 15, "body count")
local P = Brand.layout(false)
local pa = 0; for _, p in ipairs(P.pixels) do if p.accent then pa = pa + 1 end end
eq(pa, 0)

-- clock
local C = Brand.layout(true, "12:34")
eq(C.width, 60); eq(C.height, 18)
for _, p in ipairs(C.pixels) do
  ok(p.x == math.floor(p.x) and p.y == math.floor(p.y), "integer")
  ok(p.x + p.w <= C.width - 2 and p.y >= 2 and p.y + p.h <= 16, "in bounds")
  if p.x >= 24 then eq(p.accent, false); ok(p.y >= 4 and p.y + p.h <= 14, "clock vertical") end
end
eq(Brand.layout(true, "00:00").width, 60); eq(Brand.layout(true, "88:19").width, 60)
eq(Brand.layout(true, "").width, 18, "empty = no clock")
local lead = Brand.layout(true, "07:05")
local minX = 1e9; for _, p in ipairs(lead.pixels) do if p.x >= 24 and p.x < minX then minX = p.x end end
eq(minX, 24, "leading zero drawn")

-- glyphs distinct and non-empty
local seen = {}
for _, ch in ipairs({ "0","1","2","3","4","5","6","7","8","9",":" }) do
  local g = Brand.glyph(ch); ok(g, ch); eq(#g, 5)
  local s, n = table.concat(g), 0
  for _ in s:gmatch("#") do n = n + 1 end
  ok(n > 0, "nonempty " .. ch); ok(not seen[s], "unique " .. ch); seen[s] = true
end

-- rejection
for _, bad in ipairs({ "1 2", "12:34 PM", "a", "1\n2", "1\0" , string.rep("1", 33), 5 }) do
  local r, err = Brand.layout(true, bad); eq(r, nil, "rejects"); ok(err, "has error")
end
ok(Brand.layout(true, string.rep("1", 32)), "32 ok")

-- fake canvas render
local function fake(failAt)
  local f = { made = {}, }
  f.canvas = { new = function(frame)
    local c = { rects = {}, frame = frame, deleted = false }
    f.made[#f.made + 1] = c
    function c:appendElements(e)
      if failAt and #self.rects >= failAt then error("boom") end
      self.rects[#self.rects + 1] = e
    end
    function c:imageFromCanvas() local img = { tmpl = false }; function img:template(v) self.tmpl = v end; self.img = img; return img end
    function c:delete() self.deleted = true end
    return c
  end }
  return f
end
local f = fake()
local img = Brand.render(true, "12:34", f)
local c = f.made[1]
ok(img and img.tmpl, "template"); ok(c.deleted, "deleted"); eq(c.frame.w, 60)
eq(#c.rects, #Brand.layout(true, "12:34").pixels)
for _, e in ipairs(c.rects) do eq(e.action, "fill"); eq(e.fillColor.red, 0); eq(e.frame.w, 2) end
local f2 = fake(3)
local r, err = Brand.render(true, nil, f2)
eq(r, nil); ok(err and err:find("boom"), "error reported"); ok(f2.made[1].deleted, "deleted on failure")
local r3, e3 = Brand.render(true, "x", fake()); eq(r3, nil); ok(e3)
eq(select(1, Brand.render(true, nil, {})), nil)
print("brand tests passed")
