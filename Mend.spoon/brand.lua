-- Mend pixel mark: 7x7 hard-square icon (2pt cells) plus optional 3x5 pixel clock.
local Brand = {}

Brand.palette = {
  ink   = { red = 0.067, green = 0.098, blue = 0.106, alpha = 1 },
  ivory = { red = 0.91,  green = 0.94,  blue = 0.88,  alpha = 1 },
  mint  = { red = 0.55,  green = 0.84,  blue = 0.67,  alpha = 1 },
}

local ACTIVE = { ".####..", "#....#.", "#...+++", "#....+.", "#...+++", "#....#.", ".####.." }
local PAUSED = { ".####..", "#....#.", "#......", "#......", "#......", "#....#.", ".####.." }

local GLYPHS = {
  ["0"] = { "###", "#.#", "#.#", "#.#", "###" },
  ["1"] = { ".#.", "##.", ".#.", ".#.", "###" },
  ["2"] = { "###", "..#", "###", "#..", "###" },
  ["3"] = { "###", "..#", "###", "..#", "###" },
  ["4"] = { "#.#", "#.#", "###", "..#", "..#" },
  ["5"] = { "###", "#..", "###", "..#", "###" },
  ["6"] = { "###", "#..", "###", "#.#", "###" },
  ["7"] = { "###", "..#", "..#", ".#.", ".#." },
  ["8"] = { "###", "#.#", "###", "#.#", "###" },
  ["9"] = { "###", "#.#", "###", "..#", "###" },
  [":"] = { ".", "#", ".", "#", "." },
}

local CELL, HEIGHT, MAX_TEXT = 2, 18, 32
local ICON_X, ICON_Y, CLOCK_X, CLOCK_Y, GAP, PAD = 2, 2, 24, 4, 2, 2

function Brand.pattern(active)
  local src, out = active and ACTIVE or PAUSED, {}
  for i, row in ipairs(src) do out[i] = row end
  return out
end

function Brand.glyph(ch)
  local g = GLYPHS[ch]
  if not g then return nil end
  local out = {}
  for i, row in ipairs(g) do out[i] = row end
  return out
end

local function addRows(pixels, rows, ox, oy)
  for r, row in ipairs(rows) do
    for c = 1, #row do
      local ch = row:sub(c, c)
      if ch ~= "." then
        pixels[#pixels + 1] = {
          x = ox + (c - 1) * CELL, y = oy + (r - 1) * CELL,
          w = CELL, h = CELL, accent = (ch == "+"),
        }
      end
    end
  end
end

function Brand.layout(active, clockText)
  if clockText ~= nil and type(clockText) ~= "string" then
    return nil, "clock text must be a string"
  end
  if clockText and #clockText > MAX_TEXT then return nil, "clock text too long" end
  if clockText and clockText:find("[%z\n\r]") then return nil, "invalid clock text" end
  if clockText == "" then clockText = nil end
  if clockText then
    for i = 1, #clockText do
      if not GLYPHS[clockText:sub(i, i)] then
        return nil, "unsupported clock character: " .. clockText:sub(i, i)
      end
    end
  end

  local pixels = {}
  addRows(pixels, Brand.pattern(active), ICON_X, ICON_Y)
  local width = ICON_X * 2 + 7 * CELL
  if clockText then
    local x = CLOCK_X
    for i = 1, #clockText do
      local rows = GLYPHS[clockText:sub(i, i)]
      addRows(pixels, rows, x, CLOCK_Y)
      x = x + #rows[1] * CELL + GAP
    end
    width = x - GAP + PAD
  end
  return { width = width, height = HEIGHT, pixels = pixels }
end

function Brand.render(active, clockText, hsAPI)
  local api = hsAPI or hs
  if not (api and api.canvas and api.canvas.new) then return nil, "hs.canvas unavailable" end
  local layout, err = Brand.layout(active, clockText)
  if not layout then return nil, err end

  local canvas
  local ok, image = pcall(function()
    canvas = api.canvas.new({ x = 0, y = 0, w = layout.width, h = layout.height })
    for _, p in ipairs(layout.pixels) do
      canvas:appendElements({
        type = "rectangle", action = "fill",
        fillColor = { red = 0, green = 0, blue = 0, alpha = 1 },
        frame = { x = p.x, y = p.y, w = p.w, h = p.h },
      })
    end
    local img = canvas:imageFromCanvas()
    if not img then error("imageFromCanvas failed") end
    img:template(true)
    return img
  end)
  if canvas then pcall(function() canvas:delete() end) end
  if not ok then return nil, tostring(image) end
  return image
end

return Brand
