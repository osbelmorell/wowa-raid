-- WoWA Raid: the assignments board (D-362, user 2026-12-25: "break it by type, add avatars of players, roles, have an
-- option to override ... switch MT from OT, and when auto assigning give why that person is assigned"). The text stays
-- the plan that is sent (Assign.lua); the board is a second view of the same text, grouped by type: Tanks, Healers,
-- Melee, Ranged, Damage, Extra jobs, then Everyone, Backups and the lead-only notes. Each player row: avatar (portrait when
-- they are in your group, else their class icon), role icon, spot, name in class colour, the job (edit it in place) and
-- why they got the spot (from Example from logs). The ... menu moves a player to another type, swaps them with someone of
-- the same type (main tank <-> off-tank), or removes them. "+ Add" puts any player from your log or group in a type.
-- APIs: SetPortraitTexture (H20 / H22), UI-Classes-Circles + CLASS_ICON_TCOORDS (H24), C_ClassColor.GetClassColor (H102),
--   Texture:SetAtlas (B43) with the role atlases (H234), UnitClass (B22), UnitName / UnitExists (H51),
--   MenuUtil.CreateContextMenu + CreateTitle / CreateButton (H58), EditBox scripts as in Assign.lua.
local ADDON_NAME, ns = ...
local A = ns.Assign
if not A then return end

local CLASS_CIRCLES = "Interface/TargetingFrame/UI-Classes-Circles"
local GROUPS = {
  { k = "tank", t = "Tanks", atlas = "roleicon-tiny-tank", pre = "T" },
  { k = "healer", t = "Healers", atlas = "roleicon-tiny-healer", pre = "H" },
  { k = "melee", t = "Melee", atlas = "roleicon-tiny-dps", pre = "M" },
  { k = "ranged", t = "Ranged", atlas = "roleicon-tiny-dps", pre = "R" },
  { k = "damage", t = "Damage", atlas = "roleicon-tiny-dps", pre = "DPS" },
  { k = "util", t = "Extra jobs", atlas = nil, pre = "Job" },
}
local BYK = {}
for i, g in ipairs(GROUPS) do g.i = i; BYK[g.k] = g end

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...) if type(fn) ~= "function" then return end; return passOn(pcall(fn, ...)) end
local function plain(v) if v ~= nil and issecretvalue and issecretvalue(v) then return nil end return v end
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function lower(s) return s and s:lower() or nil end
local function short(n) if type(n) ~= "string" then return nil end return n:match("^([^%-]+)") or n end

local function groupOf(spot)
  if spot:match("^T%d+$") then return "tank" end
  if spot:match("^H%d+$") then return "healer" end
  if spot:match("^M%d+$") then return "melee" end
  if spot:match("^R%d+$") then return "ranged" end
  if spot:match("^DPS%d+$") then return "damage" end
  return "util"
end
local function numOf(spot) return tonumber(spot:match("(%d+)$") or "") or 99 end

---------------------------------------------------------------------------
-- the model: the text as header + spot rows + the other lines, kept in order
---------------------------------------------------------------------------
local function parse(text)
  local m = { spots = {}, rest = {} }
  for raw in (tostring(text or "") .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    local line = trim(raw)
    if line == "" then
      -- blank lines are dropped; the text is rebuilt tidy
    elseif line:find("^#") then
      m.rest[#m.rest + 1] = { kind = "note", raw = line }
    elseif not m.header then
      m.header = line
    else
      local head, rest = line:match("^(.-):%s*(.*)$")
      local spot, name
      if head then spot, name = trim(head):match("^(%S+)%s+(%S+)$") end
      if head and lower(trim(head)) == "all" then m.rest[#m.rest + 1] = { kind = "all", text = rest }
      elseif head and head:lower():find("^if%s") then m.rest[#m.rest + 1] = { kind = "if", cond = trim(head), text = rest }
      elseif spot then m.spots[#m.spots + 1] = { spot = spot, name = name, job = rest, g = groupOf(spot) }
      else m.rest[#m.rest + 1] = { kind = "other", raw = line } end
    end
  end
  return m
end

local function sortSpots(m)
  table.sort(m.spots, function(x, y)
    local gx, gy = BYK[x.g].i, BYK[y.g].i
    if gx ~= gy then return gx < gy end
    local nx, ny = numOf(x.spot), numOf(y.spot)
    if nx ~= ny then return nx < ny end
    return x.spot < y.spot
  end)
end

local function build(m)
  sortSpots(m)
  local L = { m.header or "Assignments: Boss v1" }
  for _, s in ipairs(m.spots) do L[#L + 1] = ("%s %s: %s"):format(s.spot, s.name, s.job or "") end
  for _, r in ipairs(m.rest) do
    if r.kind == "all" then L[#L + 1] = "all: " .. (r.text or "")
    elseif r.kind == "if" then L[#L + 1] = r.cond .. ": " .. (r.text or "")
    else L[#L + 1] = r.raw end
  end
  return table.concat(L, "\n")
end

local function bossOf(m) return m.header and (m.header:match("^%s*[Aa]ssignments:%s*(.-)%s+[vV]%d+%s*$")) end

-- the default job for a type and number, from the boss's Lead tab
local function jobFor(m, g, n)
  local key = A.KeyFor(bossOf(m))
  local b = key and ns.RaidBossByKey(key)
  local job = {}
  for _, j in ipairs(b and b.lead and b.lead.jobs or {}) do job[j[1]] = j[2] end
  local target = b and ((b.targets and b.targets[1]) or b.name) or "the boss"
  if g == "tank" then return job["Tank " .. n] or (n == 1 and "tank the boss" or "off-tank: stay ready to taunt if T1 dies") end
  if g == "healer" then return job["Healer " .. n] or (n == 1 and "heal the tanks" or "heal the raid") end
  if g == "melee" then return job["Melee " .. n] or job.Melee or ("full damage on " .. target) end
  if g == "ranged" then return job["Ranged " .. n] or job.Ranged or ("full damage on " .. target) end -- D-374: R1 / R2 own jobs
  if g == "damage" then return "full damage on " .. target end
  return "what to do"
end

local function inGroup(m, g)
  local out = {}
  for _, s in ipairs(m.spots) do if s.g == g then out[#out + 1] = s end end
  table.sort(out, function(x, y) return numOf(x.spot) < numOf(y.spot) end)
  return out
end

local function setWhy(m, name, spot, text)
  local boss = bossOf(m)
  if not boss then return end
  local meta = A.Meta(boss) or {}
  meta[name] = meta[name] or { why = {} }
  meta[name].why = meta[name].why or {}
  meta[name].why[spot] = text
  A.SetMeta(boss, meta)
end

-- number a type 1..n again after a move or removal; a job that was the default for its old number follows the new one
local function renumber(m, g)
  if g == "util" then return end
  local pre = BYK[g].pre
  local boss = bossOf(m)
  local meta = A.Meta(boss) or {}
  for i, s in ipairs(inGroup(m, g)) do
    local old = numOf(s.spot)
    if old ~= i then
      if s.job == jobFor(m, g, old) then s.job = jobFor(m, g, i) end
      local mm = meta[s.name]
      if mm and mm.why then mm.why[pre .. i] = mm.why[s.spot]; mm.why[s.spot] = nil end
      s.spot = pre .. i
    end
  end
  if boss then A.SetMeta(boss, meta) end
end

---------------------------------------------------------------------------
-- who a name is: class, unit in your group
---------------------------------------------------------------------------
local function unitFor(name)
  local n = lower(short(name))
  if not n then return nil end
  local function is(u) return safe(UnitExists, u) and lower(short(plain(safe(UnitName, u)))) == n end
  if is("player") then return "player" end
  if safe(UnitExists, "raid1") then
    for i = 1, 40 do local u = "raid" .. i; if is(u) then return u end end
  else
    for i = 1, 4 do local u = "party" .. i; if is(u) then return u end end
  end
end

local function classOfBoss(boss, name)
  local meta = A.Meta(boss)
  if meta and meta[name] and meta[name].cls and meta[name].cls ~= "" then return meta[name].cls end
  for _, pl in ipairs(A.LogRoster() or {}) do if lower(pl.name) == lower(name) and pl.cls ~= "" then return pl.cls end end
  local u = unitFor(name)
  if u then local _, cls = safe(UnitClass, u); return plain(cls) end
end

local function classColor(cls)
  local c = cls and C_ClassColor and safe(C_ClassColor.GetClassColor, cls)
  if c and c.r then return c.r, c.g, c.b end
  return 0.92, 0.92, 0.92
end

local function setAvatar(tex, name, cls)
  local u = unitFor(name)
  if u and SetPortraitTexture then
    tex:SetTexCoord(0, 1, 0, 1)
    SetPortraitTexture(tex, u)
    return
  end
  local tc = cls and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cls]
  if tc then
    tex:SetTexture(CLASS_CIRCLES)
    tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
  else
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetColorTexture(0.25, 0.25, 0.28, 1)
  end
end

-- every name the lead may add: your log's raid and your group
local function knownNames()
  local out, seen = {}, {}
  local function add(n) n = short(n); if n and not seen[lower(n)] then seen[lower(n)] = true; out[#out + 1] = n end end
  for _, pl in ipairs(A.LogRoster() or {}) do add(pl.name) end
  add(plain(safe(UnitName, "player")))
  if safe(UnitExists, "raid1") then
    for i = 1, 40 do if safe(UnitExists, "raid" .. i) then add(plain(safe(UnitName, "raid" .. i))) end end
  else
    for i = 1, 4 do if safe(UnitExists, "party" .. i) then add(plain(safe(UnitName, "party" .. i))) end end
  end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- the board UI
---------------------------------------------------------------------------
local board, win, sf, child, model
local pool, used = { heads = {}, rows = {}, lines = {} }, { heads = 0, rows = 0, lines = 0 }
local W

local function commit()
  if not (win and model) then return end
  win.setText(build(model)) -- saveDraft -> A.OnText -> redraw
end

local function tip(owner, title, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:AddLine(title)
  for _, l in ipairs(lines) do GameTooltip:AddLine(l, 1, 1, 1, true) end
  GameTooltip:Show()
end

local function smallButton(parent, text, w, fn, tipText)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  ns.Style.SkinButton(b)
  b:SetSize(w, 20)
  b:SetText(text)
  b:SetScript("OnClick", fn)
  if tipText then
    b:SetScript("OnEnter", function(self) tip(self, self:GetText(), { tipText }) end)
    b:SetScript("OnLeave", function() GameTooltip_Hide() end)
  end
  return b
end

local function jobBox(parent)
  local St = ns.Style
  local e = CreateFrame("EditBox", nil, parent)
  e:SetHeight(20)
  e:SetFontObject("GameFontHighlight")
  e:SetAutoFocus(false)
  St.SkinEditBox(e)
  e:SetScript("OnEscapePressed", function(self) self:SetText(self.orig or ""); self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEditFocusLost", function(self)
    if self.onSave and self:GetText() ~= (self.orig or "") then self.onSave(self:GetText()) end
  end)
  return e
end

local function getHead()
  used.heads = used.heads + 1
  local h = pool.heads[used.heads]
  if not h then
    local St = ns.Style
    h = CreateFrame("Frame", nil, child)
    h:SetHeight(28)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetSize(16, 16)
    h.icon:SetPoint("LEFT", h, "LEFT", 4, 0)
    h.title = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.title:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
    h.count = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    h.count:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
    h.count:SetPoint("LEFT", h.title, "RIGHT", 8, 0)
    h.rule = h:CreateTexture(nil, "BACKGROUND")
    h.rule:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.25)
    h.rule:SetHeight(1)
    h.rule:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 0, 0)
    h.rule:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", 0, 0)
    h.add = smallButton(h, "+ Add", 70, function(self) if self.fn then self.fn(self) end end)
    h.add:SetPoint("RIGHT", h, "RIGHT", -4, 0)
    h.extra = smallButton(h, "Swap", 110, function(self) if self.fn then self.fn(self) end end)
    h.extra:SetPoint("RIGHT", h.add, "LEFT", -6, 0)
    pool.heads[used.heads] = h
  end
  h:SetWidth(W)
  h:Show()
  return h
end

-- one player row (D-363, user screenshot 2026-12-25: "hard to identify player from player"): each player is its own
-- striped block with a class-colour bar on the left, a bigger name in class colour, the spot as a gold chip, the class
-- beside it, the job on the right, and the reason under the job only when there is one
local function getRow()
  used.rows = used.rows + 1
  local r = pool.rows[used.rows]
  if not r then
    local St = ns.Style
    r = CreateFrame("Frame", nil, child)
    r:SetHeight(48)
    r:EnableMouse(true)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints(r)
    r.hl = r:CreateTexture(nil, "BORDER")
    r.hl:SetAllPoints(r)
    r.hl:SetColorTexture(1, 1, 1, 0.06)
    r.hl:Hide()
    r.bar = r:CreateTexture(nil, "ARTWORK")
    r.bar:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.bar:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    r.bar:SetWidth(4)
    r.av = r:CreateTexture(nil, "ARTWORK")
    r.av:SetSize(36, 36)
    r.av:SetPoint("LEFT", r, "LEFT", 12, 0)
    r.role = r:CreateTexture(nil, "OVERLAY")
    r.role:SetSize(16, 16)
    r.role:SetPoint("BOTTOMRIGHT", r.av, "BOTTOMRIGHT", 4, -4)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 58, -6)
    r.name:SetWidth(148)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.chip = r:CreateTexture(nil, "ARTWORK")
    r.chip:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.9)
    r.chip:SetSize(38, 16)
    r.chip:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
    r.spot = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.spot:SetPoint("CENTER", r.chip, "CENTER", 0, 0)
    r.spot:SetTextColor(0.08, 0.08, 0.08)
    r.cls = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.cls:SetPoint("LEFT", r.chip, "RIGHT", 6, 0)
    r.cls:SetWidth(100)
    r.cls:SetJustifyH("LEFT")
    r.cls:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
    r.job = jobBox(r)
    r.job:SetPoint("LEFT", r, "LEFT", 214, 0)
    r.job:SetPoint("RIGHT", r, "RIGHT", -42, 0)
    r.why = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.why:SetPoint("TOPLEFT", r.job, "BOTTOMLEFT", 0, -3)
    r.why:SetPoint("RIGHT", r, "RIGHT", -42, 0)
    r.why:SetJustifyH("LEFT")
    r.why:SetWordWrap(false)
    r.why:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
    r.menu = smallButton(r, "...", 28, function(self) if self.fn then self.fn(self) end end)
    r.menu:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r:SetScript("OnEnter", function(self)
      self.hl:Show()
      if self.tipTitle then tip(self, self.tipTitle, self.tipLines or {}) end
    end)
    r:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip_Hide() end)
    pool.rows[used.rows] = r
  end
  r.bg:SetColorTexture(1, 1, 1, used.rows % 2 == 1 and 0.05 or 0.025)
  r:SetWidth(W)
  r:Show()
  return r
end

local function getLine()
  used.lines = used.lines + 1
  local l = pool.lines[used.lines]
  if not l then
    local St = ns.Style
    l = CreateFrame("Frame", nil, child)
    l:SetHeight(28)
    l.label = l:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    l.label:SetPoint("LEFT", l, "LEFT", 6, 0)
    l.label:SetWidth(200)
    l.label:SetJustifyH("LEFT")
    l.label:SetWordWrap(false)
    l.label:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
    l.text = jobBox(l)
    l.text:SetPoint("LEFT", l, "LEFT", 214, 0)
    l.text:SetPoint("RIGHT", l, "RIGHT", -40, 0)
    l.note = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l.note:SetPoint("LEFT", l, "LEFT", 6, 0)
    l.note:SetPoint("RIGHT", l, "RIGHT", -6, 0)
    l.note:SetJustifyH("LEFT")
    l.note:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
    l.menu = smallButton(l, "x", 28, function(self) if self.fn then self.fn(self) end end, "Remove this line.")
    l.menu:SetPoint("RIGHT", l, "RIGHT", -6, 0)
    pool.lines[used.lines] = l
  end
  l:SetWidth(W)
  l:Show()
  return l
end

-- the ... menu of one player
local function rowMenu(owner, s)
  local mine = inGroup(model, s.g)
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle(("%s (%s)"):format(s.name, s.spot))
    for _, o in ipairs(mine) do
      if o ~= s then
        local label = (s.g == "tank" and o.spot == "T1") and ("Make main tank: swap with %s (T1)"):format(o.name)
          or ("Swap with %s (%s)"):format(o.name, o.spot)
        root:CreateButton(label, function()
          o.name, s.name = s.name, o.name
          setWhy(model, s.name, s.spot, ("Swapped by you (was %s)."):format(o.spot))
          setWhy(model, o.name, o.spot, ("Swapped by you (was %s)."):format(s.spot))
          commit()
        end)
      end
    end
    root:CreateTitle("Move to")
    for _, g in ipairs(GROUPS) do
      if g.k ~= s.g then
        root:CreateButton(g.t, function()
          local old = s.g
          local n = #inGroup(model, g.k) + 1
          s.g, s.spot = g.k, g.pre .. n
          s.job = jobFor(model, g.k, n)
          setWhy(model, s.name, s.spot, "Moved here by you.")
          renumber(model, old)
          commit()
        end)
      end
    end
    root:CreateTitle("")
    root:CreateButton("Remove from the plan", function()
      for i, x in ipairs(model.spots) do if x == s then table.remove(model.spots, i); break end end
      renumber(model, s.g)
      commit()
    end)
  end)
end

local function addMenu(owner, g)
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("Add to " .. BYK[g].t)
    local inThis = {}
    for _, s in ipairs(inGroup(model, g)) do inThis[lower(s.name)] = true end
    local spotOf = {}
    for _, s in ipairs(model.spots) do spotOf[lower(s.name)] = s.spot end
    for _, n in ipairs(knownNames()) do
      if not inThis[lower(n)] then
        root:CreateButton(n .. (spotOf[lower(n)] and (" (now " .. spotOf[lower(n)] .. ")") or ""), function()
          local k = #inGroup(model, g) + 1
          local spot = BYK[g].pre .. k
          model.spots[#model.spots + 1] = { spot = spot, name = n, job = jobFor(model, g, k), g = g }
          setWhy(model, n, spot, "Added by you.")
          commit()
        end)
      end
    end
  end)
end

local function render(text)
  if not (board and board:IsShown()) then return end
  for _, k in ipairs({ "heads", "rows", "lines" }) do
    for _, f in ipairs(pool[k]) do f:Hide() end
    used[k] = 0
  end
  W = math.max(300, sf:GetWidth() - 14)
  child:SetWidth(W + 4)
  model = parse(text)
  local y = 0
  local function place(f, h) f:ClearAllPoints(); f:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y); y = y + h end
  if not model.header or not bossOf(model) then
    local l = getLine()
    l.label:SetText(""); l.text:Hide(); l.menu:Hide(); l.note:Show()
    l.note:SetText("Pick a boss in the menu above, or press Text view to write the first line (\"Assignments: Amethrax v1\").")
    place(l, 28)
    child:SetHeight(y + 8)
    return
  end
  local boss = bossOf(model)
  local meta = A.Meta(boss) or {}
  if not next(meta) then
    local l = getLine()
    l.label:SetText(""); l.text:Hide(); l.menu:Hide(); l.note:Show()
    l.note:SetText("No reasons saved for this text. Press Example from logs to rebuild it with the reason for every spot.")
    place(l, 26)
  end
  for _, g in ipairs(GROUPS) do
    local list = inGroup(model, g.k)
    if #list > 0 or g.k == "tank" or g.k == "healer" then
      local h = getHead()
      if g.atlas then h.icon:SetAtlas(g.atlas); h.icon:Show() else h.icon:Hide() end
      h.title:ClearAllPoints()
      h.title:SetPoint("LEFT", h, "LEFT", g.atlas and 26 or 6, 0)
      h.title:SetText(g.t)
      h.count:SetText(#list == 0 and "nobody yet" or ("%d"):format(#list))
      h.add:Show()
      h.add.fn = function(self) addMenu(self, g.k) end
      h.extra:SetShown(g.k == "tank" and #list >= 2)
      h.extra:SetText("Swap T1 / T2")
      h.extra.fn = function()
        local t1, t2 = list[1], list[2]
        t1.name, t2.name = t2.name, t1.name
        setWhy(model, t1.name, t1.spot, "Made main tank by you.")
        setWhy(model, t2.name, t2.spot, "Moved to off-tank by you.")
        commit()
      end
      place(h, 32)
      for _, s in ipairs(list) do
        local r = getRow()
        local cls = classOfBoss(bossOf(model), s.name)
        setAvatar(r.av, s.name, cls)
        if g.atlas then r.role:SetAtlas(g.atlas); r.role:Show() else r.role:Hide() end
        r.spot:SetText(s.spot)
        r.chip:SetWidth(math.max(30, (r.spot:GetStringWidth() or 20) + 12))
        r.name:SetText(s.name)
        local cr, cg, cb = classColor(cls)
        r.name:SetTextColor(cr, cg, cb)
        r.bar:SetColorTexture(cr, cg, cb, 0.9)
        r.cls:SetText(A.ClassName(cls))
        r.job.orig = s.job or ""
        r.job:SetText(s.job or "")
        r.job:SetCursorPosition(0)
        r.job.onSave = function(v) s.job = trim(v); commit() end
        local why = meta[s.name] and meta[s.name].why and meta[s.name].why[s.spot]
        r.job:ClearAllPoints()
        if why then
          r.job:SetPoint("TOPLEFT", r, "TOPLEFT", 214, -6)
          r.why:SetText("Why: " .. why)
          r.why:Show()
        else
          r.job:SetPoint("LEFT", r, "LEFT", 214, 0)
          r.why:Hide()
        end
        r.job:SetPoint("RIGHT", r, "RIGHT", -42, 0)
        r.tipTitle = ("%s - %s (%s)"):format(s.name, s.spot, A.ClassName(cls))
        r.tipLines = { why and ("Why: " .. why) or "No reason saved: press Example from logs to get the reasons.",
          "Job: " .. (s.job or ""), "Click the job to change it; ... to move or swap." }
        r.menu.fn = function(self) rowMenu(self, s) end
        place(r, 52)
      end
      y = y + 6
    end
  end
  -- everyone, backups, notes
  local function section(title, kind, addText, addLabel)
    local list = {}
    for _, x in ipairs(model.rest) do if x.kind == kind then list[#list + 1] = x end end
    if #list == 0 and not addText then return end
    local h = getHead()
    h.icon:Hide()
    h.title:ClearAllPoints()
    h.title:SetPoint("LEFT", h, "LEFT", 6, 0)
    h.title:SetText(title)
    h.count:SetText(#list > 0 and ("%d"):format(#list) or "none")
    h.extra:Hide()
    h.add:SetShown(addText ~= nil)
    h.add.fn = function()
      model.rest[#model.rest + 1] = addText()
      commit()
    end
    place(h, 32)
    for _, x in ipairs(list) do
      local l = getLine()
      if kind == "note" then
        l.label:SetText(""); l.text:Hide(); l.note:Show(); l.note:SetText(x.raw)
      else
        l.note:Hide(); l.text:Show()
        l.label:SetText(kind == "all" and "Everyone" or (kind == "if" and x.cond or ""))
        local val = (kind == "other") and x.raw or (x.text or "")
        l.text.orig = val
        l.text:SetText(val)
        l.text:SetCursorPosition(0)
        l.text.onSave = function(v) if kind == "other" then x.raw = trim(v) else x.text = trim(v) end; commit() end
      end
      l.menu:Show()
      l.menu.fn = function()
        for i, z in ipairs(model.rest) do if z == x then table.remove(model.rest, i); break end end
        commit()
      end
      place(l, 30)
    end
    y = y + 6
  end
  section("Everyone", "all", function() return { kind = "all", text = "what everyone does" } end)
  section("Backups (if someone dies)", "if", function() return { kind = "if", cond = "if T1 dies", text = "who takes over" } end)
  section("Other lines", "other")
  section("Notes (stay with you, never sent)", "note")
  child:SetHeight(y + 8)
end

function A.OnText(text) render(text) end

local textSf -- the text view's scroll frame (Assign.lua win.sf)
local function showView(view)
  if ns.db then ns.db.assignView = view end -- not-a-setting: board or text view
  local isBoard = view ~= "text"
  board:SetShown(isBoard)
  textSf:SetShown(not isBoard)
  if textSf.stBar then textSf.stBar:SetShown(not isBoard) end
  win.viewBtn:SetText(isBoard and "Text view" or "Board view")
  if isBoard then render(win.eb:GetText()) end
end

function A.BuildBoard(w)
  win = w
  textSf = win.sf
  local St = ns.Style
  board = CreateFrame("Frame", nil, win)
  board:SetPoint("TOPLEFT", win.well, "TOPLEFT", 6, -6)
  board:SetPoint("BOTTOMRIGHT", win.well, "BOTTOMRIGHT", -6, 6)
  sf = CreateFrame("ScrollFrame", nil, board)
  sf:SetAllPoints(board)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 44)))
  end)
  child = CreateFrame("Frame", nil, sf)
  child:SetSize(860, 1)
  sf:SetScrollChild(child)
  St.ScrollBar(sf, board, 1)
  win.viewBtn = smallButton(win, "Text view", 110, function()
    showView((ns.db and ns.db.assignView == "text") and "board" or "text")
  end, "Board: the plan grouped by type, with avatars and why each player has their spot. Text: the same plan as text, to paste from Discord or edit by hand.")
  win.viewBtn:SetHeight(24)
  win.viewBtn:SetPoint("LEFT", win.exBtn, "RIGHT", 8, 0)
  showView((ns.db and ns.db.assignView) or "board")
end

-- for the card (Assign.lua): class, avatar and role icon
A.ClassOf = function(name, boss) return name and classOfBoss(boss, name) end
A.Avatar = setAvatar
A.RoleAtlas = function(spot) local g = BYK[groupOf(spot)]; return g and g.atlas end
