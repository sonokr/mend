-- Mend: a diagonal patch on Rim's 7x7 grid, with optional 3x5 pixel clock.
local Brand = {}

Brand.palette = {
  ink   = { red = 0.067, green = 0.098, blue = 0.106, alpha = 1 },
  ivory = { red = 0.91,  green = 0.94,  blue = 0.88,  alpha = 1 },
  mint  = { red = 0.55,  green = 0.84,  blue = 0.67,  alpha = 1 },
}

local ACTIVE = { "....##.", "...#..#", "..#...#", ".#.+.#.", "#...#..", "#..#...", ".##...." }
local PAUSED = { "....#..", "...#..#", "..#...#", ".#...#.", "#...#..", "#..#...", "..#...." }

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

-- A vector PDF lets AppKit rasterize each 2pt block at the destination scale,
-- like Rim's NSImage drawing handler. No canvas snapshot or bitmap resizing.
function Brand.pdf(active, clockText)
  local layout, err = Brand.layout(active, clockText)
  if not layout then return nil, err end
  local commands = { "0 g" }
  for _, p in ipairs(layout.pixels) do
    commands[#commands + 1] = string.format("%d %d %d %d re f",
      p.x, layout.height - p.y - p.h, p.w, p.h)
  end
  local stream = table.concat(commands, "\n") .. "\n"
  local objects = {
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    string.format("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources << >> /Contents 4 0 R >>",
      layout.width, layout.height),
    "<< /Length " .. #stream .. " >>\nstream\n" .. stream .. "endstream",
  }
  local pdf, offsets = "%PDF-1.4\n", {}
  for i, object in ipairs(objects) do
    offsets[i] = #pdf
    pdf = pdf .. i .. " 0 obj\n" .. object .. "\nendobj\n"
  end
  local xref = #pdf
  pdf = pdf .. "xref\n0 5\n0000000000 65535 f \n"
  for _, offset in ipairs(offsets) do pdf = pdf .. string.format("%010d 00000 n \n", offset) end
  return pdf .. "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n" .. xref .. "\n%%EOF\n"
end

function Brand.render(active, clockText, hsAPI)
  local api = hsAPI or hs
  if not (api and api.image and api.image.imageFromURL and api.base64 and api.base64.encode) then
    return nil, "hs.image/hs.base64 unavailable"
  end
  local pdf, err = Brand.pdf(active, clockText)
  if not pdf then return nil, err end
  local ok, image = pcall(function()
    -- This is an in-memory data URL; no network or temporary file is used.
    local img = api.image.imageFromURL("data:application/pdf;base64," .. api.base64.encode(pdf))
    if not img then error("Could not decode pixel PDF") end
    img:template(true)
    return img
  end)
  if not ok then return nil, tostring(image) end
  return image
end

return Brand
