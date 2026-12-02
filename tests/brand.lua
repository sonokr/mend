-- Run: luajit tests/brand.lua  (from repo root)
local Brand = dofile("Mend.spoon/brand.lua")
local function eq(a, b, m) if a ~= b then error((m or "eq") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function ok(v, m) if not v then error(m or "assert", 2) end end

-- pattern copies
local a, b = Brand.pattern(true), Brand.pattern(true)
ok(a ~= b, "fresh table"); a[1] = "xxxxxxx"; eq(Brand.pattern(true)[1], "....##.", "copy isolated")
eq(#Brand.pattern(false), 7); eq(Brand.pattern(true)[4], ".#.+.#."); eq(Brand.pattern(false)[4], ".#...#.")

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
eq(accent, 1); eq(body, 14, "Rim-matched body weight")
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

-- Vector output retains geometry at the destination scale, with valid offsets.
local pdf = assert(Brand.pdf(true, "12:34"))
ok(pdf:sub(1, 8) == "%PDF-1.4", "PDF header")
ok(pdf:find("/MediaBox [0 0 60 18]", 1, true), "logical bounds")
local xref = tonumber(pdf:match("startxref\n(%d+)"))
eq(pdf:sub(xref + 1, xref + 4), "xref", "cross-reference offset")
for offset in pdf:gmatch("(%d%d%d%d%d%d%d%d%d%d) 00000 n") do
  ok(pdf:sub(tonumber(offset) + 1):match("^%d 0 obj"), "object offset")
end
local stream = pdf:match("stream\n(.-)endstream")
eq(#stream, tonumber(pdf:match("/Length (%d+)")), "stream byte length")
local count = 0
for x, y, w, h in stream:gmatch("(%d+) (%d+) (%d+) (%d+) re f") do
  count = count + 1
  local p = C.pixels[count]
  eq(tonumber(x), p.x); eq(tonumber(y), C.height - p.y - p.h)
  eq(tonumber(w), p.w); eq(tonumber(h), p.h)
end
eq(count, #C.pixels, "no lost blocks")
local f = { base64 = { encode = function(data) return data end } }
f.image = { imageFromURL = function(url)
  eq(url, "data:application/pdf;base64," .. pdf)
  local img = {}; function img:template(value) self.tmpl = value end
  return img
end }
ok(Brand.render(true, "12:34", f).tmpl, "template")
f.image.imageFromURL = function() return nil end
eq(select(1, Brand.render(true, nil, f)), nil, "decoder failure")
f.image.imageFromURL = function() error("decode failed") end
local r, err = Brand.render(true, nil, f)
eq(r, nil); ok(err:find("decode failed"), "error surfaced")
eq(select(1, Brand.render(true, "x", f)), nil, "unsupported format")
eq(select(1, Brand.render(true, nil, {})), nil, "missing API")
print("brand tests passed")
