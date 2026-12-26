-- WoWA Raid: Steps, the boss strategy drawn as slides on the Map tab (D-371; user: "the replay leave it, the steps will
-- not use a combat log it will be the strategy visually ... show me an example before building", then approved the
-- Khalith mock). Data: b.steps in Data\*.lua, hand-written from the boss's own plan / lead text (no log data).
-- Drawn with plain textures only: SetColorTexture squares for lines, cones and arrows (B34), round discs with the
-- TempPortraitAlphaMask mask (H43). No game API is read here.
local ADDON_NAME, ns = ...
local RS = {}
ns.RaidSteps = RS

local ASPECT = 0.47     -- board height / width (the approved mock was 640 x 300)
local GLIDE = 0.9       -- seconds a move takes
local KITE_SPEED = 1.4  -- radians per second round a kite circle
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local ROLE_RGB = { T = { 0.22, 0.54, 0.87 }, M = { 0.85, 0.35, 0.19 }, R = { 0.11, 0.62, 0.46 }, H = { 0.59, 0.77, 0.35 } }
local KIND_RGB = { boss = { 1, 0.82, 0.38 }, add = { 0.83, 0.33, 0.49 }, mob = { 0.6, 0.6, 0.6 } }
local RGB = { red = { 0.89, 0.29, 0.29 }, green = { 0.39, 0.6, 0.13 }, purple = { 0.5, 0.47, 0.87 }, pink = { 0.83, 0.33, 0.49 },
  white = { 0.92, 0.92, 0.92 }, gray = { 0.53, 0.53, 0.53 }, blue = { 0.22, 0.54, 0.87 }, gold = { 1, 0.82, 0.38 },
  frost = { 0.55, 0.8, 1 }, orange = { 0.95, 0.55, 0.15 } }
-- every fx kind the data may use (verify.ps1 check 49 reads this list)
RS.FX = { arrow = true, bad = true, beam = true, cone = true, ring = true, circle = true, tint = true, mobs = true,
  web = true, path = true, wall = true, spot = true }
local ROLE_OF = { T = "tank", M = "melee", R = "ranged", H = "healer" }
local SAY = { { "all", "Everyone" }, { "tank", "Tanks" }, { "healer", "Healers" }, { "melee", "Melee" }, { "ranged", "Ranged" } }
local C_GOLD, C_MUTED = "|cffffd161", "|cff9e9ea8"

function RS.Has(b) return type(b) == "table" and type(b.steps) == "table" and #b.steps > 0 end
-- alt = the label of the other map view (replay / room plan / game map), nil when the boss has none
function RS.Mode(b, alt)
  if not RS.Has(b) then return "other" end
  if not alt then return "steps" end
  return (ns.db and ns.db.walkMode == "replay") and "other" or "steps"
end

local function button(parent, txt, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  ns.Style.SkinButton(b)
  b:SetSize(w, 24)
  b:SetText(txt)
  b:SetScript("OnClick", fn)
  return b
end

-- the two view buttons on top of the Map tab; returns the height used
function RS.Modes(V, b, alt)
  local M = V.stepModes
  if not M then
    M = CreateFrame("Frame", nil, V)
    M:SetSize(420, 24)
    M.s = button(M, "Steps: the strategy", 150, function()
      if ns.db then ns.db.walkMode = "steps" end
      ns.RaidGuideRefresh(true)
    end)
    M.s:SetPoint("LEFT", M, "LEFT", 0, 0)
    M.a = button(M, "", 150, function()
      if ns.db then ns.db.walkMode = "replay" end
      ns.RaidGuideRefresh(true)
    end)
    M.a:SetPoint("LEFT", M.s, "RIGHT", 8, 0)
    V.stepModes = M
  end
  M:ClearAllPoints()
  M:SetPoint("TOPLEFT", V, "TOPLEFT", 0, 0)
  M:Show()
  M.a:SetShown(alt ~= nil)
  if alt then
    M.a:SetText(alt)
    M.a:SetWidth(math.max(120, #alt * 7 + 30))
  end
  local m = RS.Mode(b, alt)
  ns.Style.SetSelected(M.s, m == "steps")
  ns.Style.SetSelected(M.a, m ~= "steps")
  return 24 + 8
end

---------------------------------------------------------------------------
-- drawing pieces (all positions in board pixels; data is in percent of the board, radii in percent of its width)
---------------------------------------------------------------------------
local function masked(parent, layer)
  local t = parent:CreateTexture(nil, layer)
  pcall(function() -- a mask that fails leaves a square, never nothing
    local m = parent:CreateMaskTexture()
    m:SetTexture(MASK)
    m:SetAllPoints(t)
    t:AddMaskTexture(m)
  end)
  return t
end
local function dot(B, x, y, s, c, a)
  if x < 0 or y < 0 or x > B.w or y > B.h then return end
  B.nd = B.nd + 1
  local t = B.dots[B.nd]
  if not t then t = B.fx:CreateTexture(nil, "ARTWORK"); B.dots[B.nd] = t end
  t:SetColorTexture(c[1], c[2], c[3], a or 1)
  t:SetSize(s, s)
  t:ClearAllPoints()
  t:SetPoint("CENTER", B, "TOPLEFT", x, -y)
  t:Show()
end
local function disc(B, x, y, r, c, a)
  B.nc = B.nc + 1
  local t = B.discs[B.nc]
  if not t then t = masked(B.fx, "BORDER"); B.discs[B.nc] = t end
  t:SetColorTexture(c[1], c[2], c[3], a or 1)
  t:SetSize(r * 2, r * 2)
  t:ClearAllPoints()
  t:SetPoint("CENTER", B, "TOPLEFT", x, -y)
  t:Show()
end
local function label(B, x, y, txt, c, point)
  if not txt or txt == "" then return end
  B.nl = B.nl + 1
  local f = B.labels[B.nl]
  if not f then f = B.fx:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); B.labels[B.nl] = f end
  f:SetText(txt)
  f:SetTextColor(c[1], c[2], c[3])
  f:ClearAllPoints()
  f:SetPoint(point or "CENTER", B, "TOPLEFT", x, -y)
  f:Show()
end
local function line(B, x1, y1, x2, y2, c, a, dash, s)
  s = s or 3
  local dx, dy = x2 - x1, y2 - y1
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 1 then return end
  local n = math.max(1, math.floor(len / s))
  for k = 0, n do
    if not dash or math.floor(k * s / 6) % 2 == 0 then dot(B, x1 + dx * k / n, y1 + dy * k / n, s, c, a) end
  end
end
local function head(B, x1, y1, x2, y2, c)
  local ang = math.atan2(y2 - y1, x2 - x1)
  for _, d in ipairs({ 2.6, -2.6 }) do line(B, x2, y2, x2 + 10 * math.cos(ang + d), y2 + 10 * math.sin(ang + d), c, 1, false, 3) end
end
local function ringLine(B, x, y, r, c, a, dash)
  local n = math.max(16, math.floor(2 * math.pi * r / 3))
  for k = 0, n - 1 do
    if not dash or k % 4 < 2 then
      local t = 2 * math.pi * k / n
      dot(B, x + r * math.cos(t), y + r * math.sin(t), 3, c, a)
    end
  end
end
local function cone(B, x, y, tx, ty, deg, c)
  local dir = math.atan2(ty - y, tx - x)
  local len = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
  local half = math.rad(deg / 2)
  local g = 5
  for gx = x - len, x + len, g do
    for gy = y - len, y + len, g do
      local dx, dy = gx - x, gy - y
      local d = math.sqrt(dx * dx + dy * dy)
      if d > 0 and d <= len then
        local da = math.abs((math.atan2(dy, dx) - dir + math.pi) % (2 * math.pi) - math.pi)
        if da <= half then dot(B, gx, gy, g, c, 0.22) end
      end
    end
  end
  for _, s in ipairs({ half, -half }) do line(B, x, y, x + len * math.cos(dir + s), y + len * math.sin(dir + s), c, 0.8, false, 2) end
end

---------------------------------------------------------------------------
-- the board
---------------------------------------------------------------------------
local function px(B, p) return p[1] / 100 * B.w, p[2] / 100 * B.h end
local function rpx(B, r) return r / 100 * B.w end
local function unitKind(B, k)
  local u = B.data.units and B.data.units[k]
  if u then return u[1], u[2] end
  return "player"
end
local function makeUnit(B, k)
  local kind, name = unitKind(B, k)
  local d = kind == "boss" and 34 or kind == "add" and 26 or kind == "mob" and 18 or 20
  local u = CreateFrame("Frame", nil, B.top)
  u:SetSize(d + 14, d + 14)
  u.pz = masked(u, "BACKGROUND")
  u.pz:SetSize(d + 14, d + 14)
  u.pz:SetPoint("CENTER")
  u.pz:SetColorTexture(RGB.green[1], RGB.green[2], RGB.green[3], 0.4)
  u.ring = masked(u, "BORDER")
  u.ring:SetSize(d + 6, d + 6)
  u.ring:SetPoint("CENTER")
  u.ring:SetColorTexture(RGB.green[1], RGB.green[2], RGB.green[3], 1)
  u.body = masked(u, "ARTWORK")
  u.body:SetSize(d, d)
  u.body:SetPoint("CENTER")
  local c = KIND_RGB[kind] or ROLE_RGB[k:sub(1, 1)] or RGB.white
  u.body:SetColorTexture(c[1], c[2], c[3], 1)
  u.txt = u:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  u.txt:SetPoint("CENTER")
  u.name = u:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  u.name:SetPoint("TOP", u.body, "BOTTOM", 0, -1)
  if kind == "player" then
    u.txt:SetText(k:match("^T%d") or k:sub(1, 1))
    u.name:SetText("")
  else
    u.txt:SetText("")
    u.name:SetText(name or k)
  end
  u.kind = kind
  u:SetFrameLevel(B.top:GetFrameLevel() + (kind == "player" and 1 or 3))
  return u
end
-- each step gets its full position table (a step lists only who moves)
local function resolve(data)
  local out, cur = {}, {}
  for i, s in ipairs(data) do
    for k, p in pairs(s.pos or {}) do cur[k] = p end
    local full = {}
    for k, p in pairs(cur) do full[k] = p end
    out[i] = full
  end
  return out
end
local function kitePx(B, kt, ang)
  local cx, cy = px(B, { kt.x, kt.y })
  local r = rpx(B, kt.r)
  return cx + r * math.cos(ang), cy + r * math.sin(ang)
end
local function smooth(f) return f * f * (3 - 2 * f) end
local function placeUnits(B)
  local s = B.data[B.si]
  local to = B.full[B.si]
  local f = smooth(math.min(1, B.t / GLIDE))
  local kt = s.kite
  local myRole = B.focus and (ns.RaidRole())
  local dead = {}
  for _, k in ipairs(s.dead or {}) do dead[k] = true end
  local hid = {} -- units not in the room yet (totems, adds) or gone
  for _, k in ipairs(s.hide or {}) do hid[k] = true end
  for k, u in pairs(B.units) do
    local tx, ty
    if kt and k == kt.unit then tx, ty = kitePx(B, kt, B.ang)
    elseif kt and k == (kt.chaser or "") then tx, ty = kitePx(B, kt, B.ang - 0.45)
    elseif to[k] then tx, ty = px(B, to[k]) end
    if tx and not hid[k] then
      local fr = B.from[k]
      local x, y = tx, ty
      if fr and f < 1 then x, y = fr[1] + (tx - fr[1]) * f, fr[2] + (ty - fr[2]) * f end
      B.shown[k] = { x, y }
      u:ClearAllPoints()
      u:SetPoint("CENTER", B, "TOPLEFT", x, -y)
      local a = 1
      if dead[k] then a = 0.35
      elseif myRole and u.kind == "player" and ROLE_OF[k:sub(1, 1)] ~= myRole then a = 0.3 end
      u:SetAlpha(a)
      u:Show()
    else u:Hide() end
  end
end
local function drawFx(B, s)
  B.nd, B.nc, B.nl = 0, 0, 0
  local function wall(side)
    local w = 7
    if side == "left" then for y = 0, B.h, 6 do dot(B, w / 2, y, w, RGB.gray, 0.8) end
    elseif side == "right" then for y = 0, B.h, 6 do dot(B, B.w - w / 2, y, w, RGB.gray, 0.8) end
    elseif side == "top" then for x = 0, B.w, 6 do dot(B, x, w / 2, w, RGB.gray, 0.8) end
    elseif side == "bottom" then for x = 0, B.w, 6 do dot(B, x, B.h - w / 2, w, RGB.gray, 0.8) end end
  end
  if B.data.wall then wall(B.data.wall) end
  for _, e in ipairs(s.fx or {}) do
    local k = e[1]
    if k == "arrow" or k == "bad" or k == "beam" then
      local x1, y1 = px(B, { e[2], e[3] })
      local x2, y2 = px(B, { e[4], e[5] })
      local c = k == "arrow" and RGB.white or RGB.red
      if k == "beam" then line(B, x1, y1, x2, y2, c, 0.9, false, 5)
      else line(B, x1, y1, x2, y2, c, 0.9, true, 2); head(B, x1, y1, x2, y2, c) end
      if k == "bad" then
        local mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        line(B, mx - 7, my - 7, mx + 7, my + 7, c, 1, false, 3)
        line(B, mx - 7, my + 7, mx + 7, my - 7, c, 1, false, 3)
      end
      label(B, (x1 + x2) / 2, (y1 + y2) / 2 - 12, e[6], c)
    elseif k == "cone" then
      local x, y = px(B, { e[2], e[3] })
      local tx, ty = px(B, { e[4], e[5] })
      cone(B, x, y, tx, ty, e[6] or 60, RGB.red)
      label(B, tx, ty - 14, e[7], RGB.red)
    elseif k == "ring" or k == "circle" or k == "path" then
      local x, y = px(B, { e[2], e[3] })
      local r = rpx(B, e[4])
      local c = RGB[e[6] or (k == "path" and "pink" or k == "ring" and "red" or "purple")] or RGB.purple
      if k == "ring" then disc(B, x, y, r, c, 0.14) end
      ringLine(B, x, y, r, c, 0.9, true)
      label(B, x, math.max(8, y - r - 8), e[5], c)
    elseif k == "tint" then
      local c = RGB[e[2]] or RGB.green
      B.nd = B.nd + 1
      local t = B.dots[B.nd]
      if not t then t = B.fx:CreateTexture(nil, "ARTWORK"); B.dots[B.nd] = t end
      t:SetColorTexture(c[1], c[2], c[3], 0.16)
      t:ClearAllPoints()
      t:SetAllPoints(B)
      t:Show()
      label(B, 10, B.h - 12, e[3], c, "LEFT")
    elseif k == "mobs" then
      for i = 3, #e - 1, 2 do
        local x, y = px(B, { e[i], e[i + 1] })
        disc(B, x, y, 7, RGB.gray, 1)
      end
      if e[3] then
        local x, y = px(B, { e[3], e[4] })
        label(B, x + 14, y, e[2], RGB.white, "LEFT")
      end
    elseif k == "web" then
      local p = B.full[B.si][e[2]]
      if p then
        local x, y = px(B, p)
        ringLine(B, x, y, 17, RGB.white, 1, true)
        label(B, x + 22, y - 6, e[3] or "webbed", RGB.white, "LEFT")
      end
    elseif k == "spot" then
      local x, y = px(B, { e[2], e[3] })
      local c = RGB[e[5] or "purple"] or RGB.purple
      disc(B, x, y, 8, c, 1)
      label(B, x, y - 16, e[4], c)
    elseif k == "wall" then wall(e[2])
    end
  end
  for i = B.nd + 1, #B.dots do B.dots[i]:Hide() end
  for i = B.nc + 1, #B.discs do B.discs[i]:Hide() end
  for i = B.nl + 1, #B.labels do B.labels[i]:Hide() end
  -- health bars (two bosses that must die together, a phase at a %, ...)
  local hp = s.hp
  for i = 1, 2 do
    local r = B.hp[i]
    if hp and hp[i] then
      local nm = B.data.hpNames and B.data.hpNames[i] or ""
      local c = (i == 1) and KIND_RGB.boss or KIND_RGB.add
      r.name:SetText(nm)
      r.fill:SetColorTexture(c[1], c[2], c[3], 1)
      r.fill:SetWidth(math.max(1, 120 * hp[i] / 100))
      r.fill:SetShown(hp[i] > 0)
      r.pct:SetText(hp[i] .. "%" .. (i == 2 and s.hpNote and ("  " .. s.hpNote) or ""))
      r:Show()
    else r:Hide() end
  end
  -- poison on every player, curer rings
  for k, u in pairs(B.units) do
    u.pz:SetShown(s.poison and u.kind == "player" or false)
    local mk = B.data.marks and B.data.marks[k] -- "curer" (green) or a colour name (soak groups, parkers)
    local mc = mk and (RGB[mk] or (mk == "curer" and RGB.green))
    u.ring:SetShown(mc ~= nil)
    if mc then u.ring:SetColorTexture(mc[1], mc[2], mc[3], 1) end
  end
end
-- 1.12.1 (user: "hard to know what spell is refering 2 can we improve the UI there"): a step names its spells
-- (spells = { "Name", ... }, the boss's own timer names); the band above the board shows their icons with the step
-- title, and iconAt = { { x, y }, ... } puts each icon on the board where it lands. Icons: the timer's icon or
-- C_Spell.GetSpellTexture(spell) (B41); a name with no icon still shows in the title.
local function spellTex(e)
  if e.icon then return e.icon end
  if e.spell and C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, e.spell)
    if ok then return t end
  end
end
local function spellsOf(B, s)
  local out = {}
  for _, nm in ipairs(s.spells or {}) do
    local tex
    for _, e in ipairs(B.boss and B.boss.timers or {}) do
      if not tex and type(e.name) == "string" and e.name:lower() == nm:lower() then tex = spellTex(e) end
    end
    out[#out + 1] = { name = nm, tex = tex }
  end
  return out
end
local function drawSpells(B, s)
  local sp = spellsOf(B, s)
  local x, n = 0, 0
  for _, e in ipairs(sp) do
    if e.tex then
      n = n + 1
      local ic = B.bandIcons[n]
      if not ic then
        ic = B.band:CreateTexture(nil, "ARTWORK")
        ic:SetSize(26, 26)
        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        B.bandIcons[n] = ic
      end
      ic:SetTexture(e.tex)
      ic:ClearAllPoints()
      ic:SetPoint("LEFT", B.band, "LEFT", x, 0)
      ic:Show()
      x = x + 30
    end
  end
  for i = n + 1, #B.bandIcons do B.bandIcons[i]:Hide() end
  B.bandText:ClearAllPoints()
  B.bandText:SetPoint("LEFT", B.band, "LEFT", x + (x > 0 and 4 or 0), 0)
  B.bandText:SetWidth(B.w - x - 8)
  B.bandText:SetText(s.title or "")
  -- the same icons on the board, where the spell lands
  local m = 0
  for i, p in ipairs(s.iconAt or {}) do
    local e = sp[i]
    if e and e.tex then
      m = m + 1
      local t = B.icons[m]
      if not t then
        t = { bd = B.fx:CreateTexture(nil, "OVERLAY"), ic = B.fx:CreateTexture(nil, "OVERLAY") }
        t.bd:SetSize(28, 28)
        t.bd:SetColorTexture(0, 0, 0, 0.9)
        t.ic:SetSize(24, 24)
        t.ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t.ic:SetPoint("CENTER", t.bd, "CENTER", 0, 0)
        B.icons[m] = t
      end
      t.ic:SetTexture(e.tex)
      local x2, y2 = px(B, p)
      t.bd:ClearAllPoints()
      t.bd:SetPoint("CENTER", B, "TOPLEFT", x2, -y2)
      t.bd:Show(); t.ic:Show()
    end
  end
  for i = m + 1, #B.icons do B.icons[i].bd:Hide(); B.icons[i].ic:Hide() end
end
local function stepText(B, s, focus)
  local myRole = focus and (ns.RaidRole())
  local L = {}
  for _, r in ipairs(SAY) do
    local t = s.say and s.say[r[1]]
    if t and t ~= "" and (not myRole or r[1] == "all" or r[1] == myRole) then L[#L + 1] = C_GOLD .. r[2] .. ":|r " .. t end
  end
  if s.note then L[#L + 1] = C_MUTED .. s.note .. "|r" end
  return table.concat(L, "\n")
end
local function show(B, i, how) -- how: "now" = no glide, "jump" = glide from where the raid stands, "play" = from the step before
  local s = B.data[i]
  if not s then return end
  B.si = i
  B.from = {}
  if how == "play" and i > 1 then
    for k, p in pairs(B.full[i - 1]) do B.from[k] = { px(B, p) } end
  else
    for k, p in pairs(B.shown) do B.from[k] = p end
  end
  B.t = how == "now" and GLIDE or 0
  B.ang = -0.3
  drawFx(B, s)
  drawSpells(B, s)
  B.cap:SetText(stepText(B, s, B.focus))
  B.count:SetText(i == 1 and "Before the pull" or ("Step %d of %d"):format(i - 1, #B.data - 1))
  B.prev:SetEnabled(i > 1)
  B.next:SetEnabled(i < #B.data)
  placeUnits(B)
end
local function build(V)
  local B = CreateFrame("Frame", nil, V)
  B.w = math.floor(V:GetWidth() + 0.5)
  if B.w < 100 then B.w = 600 end
  B.h = math.floor(B.w * ASPECT + 0.5)
  B:SetSize(B.w, B.h)
  B.bg = B:CreateTexture(nil, "BACKGROUND")
  B.bg:SetAllPoints(B)
  B.bg:SetColorTexture(0, 0, 0, 0.55)
  B.fx = CreateFrame("Frame", nil, B)
  B.fx:SetAllPoints(B)
  B.top = CreateFrame("Frame", nil, B)
  B.top:SetAllPoints(B)
  B.top:SetFrameLevel(B.fx:GetFrameLevel() + 2)
  B.dots, B.discs, B.labels, B.units, B.shown = {}, {}, {}, {}, {}
  B.nd, B.nc, B.nl = 0, 0, 0
  B.hp = {}
  for i = 1, 2 do
    local r = CreateFrame("Frame", nil, B.top)
    r:SetSize(260, 14)
    r:SetPoint("TOPLEFT", B, "TOPLEFT", 10, -8 - (i - 1) * 18)
    r:SetFrameLevel(B.top:GetFrameLevel() + 5)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.name:SetWidth(56)
    r.name:SetJustifyH("LEFT")
    r.bg = r:CreateTexture(nil, "BORDER")
    r.bg:SetSize(120, 10)
    r.bg:SetPoint("LEFT", r, "LEFT", 60, 0)
    r.bg:SetColorTexture(0.25, 0.25, 0.28, 1)
    r.fill = r:CreateTexture(nil, "ARTWORK")
    r.fill:SetHeight(10)
    r.fill:SetPoint("LEFT", r.bg, "LEFT", 0, 0)
    r.pct = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.pct:SetPoint("LEFT", r.bg, "RIGHT", 6, 0)
    B.hp[i] = r
  end
  -- controls above the board, text below it
  B.bar = CreateFrame("Frame", nil, V)
  B.bar:SetSize(B.w, 24)
  B.prev = button(B.bar, "Previous", 84, function() show(B, B.si - 1, "jump") end)
  B.prev:SetPoint("LEFT", B.bar, "LEFT", 0, 0)
  B.next = button(B.bar, "Next", 84, function() show(B, B.si + 1, "jump") end)
  B.next:SetPoint("LEFT", B.prev, "RIGHT", 8, 0)
  B.again = button(B.bar, "Play this step", 116, function() show(B, B.si, "play") end)
  B.again:SetPoint("LEFT", B.next, "RIGHT", 8, 0)
  B.foc = button(B.bar, "My role only", 104, function(self)
    B.focus = not B.focus
    ns.Style.SetSelected(self, B.focus)
    B.cap:SetText(stepText(B, B.data[B.si], B.focus))
    placeUnits(B)
  end)
  B.foc:SetPoint("LEFT", B.again, "RIGHT", 8, 0)
  B.count = B.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  B.count:SetPoint("RIGHT", B.bar, "RIGHT", -4, 0)
  -- the band between the controls and the board: the step's spell icons and its title
  B.band = CreateFrame("Frame", nil, V)
  B.band:SetSize(B.w, 28)
  B.bandIcons, B.icons = {}, {}
  B.bandText = B.band:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  B.bandText:SetJustifyH("LEFT")
  B.bandText:SetWordWrap(false)
  B.cap = V:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  B.cap:SetWidth(B.w)
  B.cap:SetJustifyH("LEFT")
  B.cap:SetSpacing(3)
  B:SetScript("OnUpdate", function(self, el)
    if not self.data or not self.si then return end
    local s = self.data[self.si]
    if self.t < GLIDE then self.t = math.min(GLIDE, self.t + el)
    elseif s.kite then self.ang = self.ang + el * KITE_SPEED
    else return end
    placeUnits(self)
  end)
  V.stepBoard = B
  return B
end

-- draws the steps of boss b at y on the Map tab view V; returns the height used
function RS.Draw(V, b, y)
  local B = V.stepBoard or build(V)
  if B.key ~= b.key then
    B.key, B.data, B.boss = b.key, b.steps, b
    B.full = resolve(b.steps)
    for _, u in pairs(B.units) do u:Hide() end
    B.units, B.shown = {}, {}
    for k in pairs(B.full[1]) do B.units[k] = makeUnit(B, k) end
    -- room for the longest step text, so the page below never jumps
    B.capH = 0
    for _, s in ipairs(b.steps) do
      B.cap:SetText(stepText(B, s, false))
      B.capH = math.max(B.capH, B.cap:GetStringHeight())
    end
    show(B, 1, "now")
  end
  B.bar:ClearAllPoints()
  B.bar:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -y)
  B.bar:Show()
  B.band:ClearAllPoints()
  B.band:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -(y + 24 + 8))
  B.band:Show()
  local top = y + 24 + 8 + 28 + 6
  B:ClearAllPoints()
  B:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -top)
  B:Show()
  B.cap:ClearAllPoints()
  B.cap:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -(top + B.h + 10))
  B.cap:Show()
  return (top - y) + B.h + 10 + math.ceil(B.capH) + 8
end
function RS.Hide(V, all)
  local B = V.stepBoard
  if B then B:Hide(); B.bar:Hide(); B.band:Hide(); B.cap:Hide() end
  if all and V.stepModes then V.stepModes:Hide() end
end
