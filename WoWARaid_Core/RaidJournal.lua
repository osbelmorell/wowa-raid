-- WoW Assistant: the Raid Journal window (split out of RaidGuide.lua, D-320): boss list, Overview / Abilities / Timeline /
-- Map / Lead & pulls pages, the minimap button. Blizzard's Adventure Guide look (H169); journal look: PortraitFrameTemplate
-- etc. (H22, H145, H169), Texture:SetAtlas (B43), EJ_* (H196), C_Map art layers (H197), ns.API.AddMinimapButton.
local ADDON_NAME, ns = ...
local RG = ns.RG
local safe, plain, isSecret, clock = RG.safe, RG.plain, RG.isSecret, RG.clock
local St = ns.Style
local uiScale, lab, S, ROLE_NAME = RG.uiScale, RG.lab, RG.S, RG.ROLE_NAME
local raid, setRaid, raidKeys, raidLabel, eachRaid, findBoss, inRaidZone = RG.raid, RG.setRaid, RG.raidKeys, RG.raidLabel,
  RG.eachRaid, RG.findBoss, RG.inRaidZone
local formRole, targetsFor, timesOf, schedule, cdPlan = RG.formRole, RG.targetsFor, RG.timesOf, RG.schedule, RG.cdPlan
local defPlanLines, timelineText, showCard = RG.defPlanLines, RG.timelineText, RG.showCard
local roster, names, compCheck, assignText, planText, JOB = RG.roster, RG.names, RG.compCheck, RG.assignText, RG.planText, RG.JOB

---------------------------------------------------------------------------
-- raid journal window (all bosses), Blizzard's Adventure Guide look (H169)
---------------------------------------------------------------------------
local EJTEX = "Interface\\EncounterJournal\\UI-EncounterJournalTextures"
-- colours for the reading pane (D-279, DESIGN.md: at most 3 per block): gold labels, white text, grey notes; red / green mean
-- danger / good only (the blue role and orange lead labels were two more colours)
local C_RED, C_ROLE, C_MUTED, C_OK, C_LEAD = "|cffff4d40", "|cffffd161", "|cff9e9ea8", "|cff61e061", "|cffffd161"
local WIN_W, WIN_H = 980, 640           -- journal window (D-279; drawn at the raid size / 1.35, so 1.0 by default)
local RAIL_W = 280                      -- boss list on the left
local PANE_X = RAIL_W + 28              -- left edge of the reading pane
local PANE_W = WIN_W - PANE_X - 40      -- text width (room for the wheel)
local win, listScroll, listChild, inner, scroll
local list = {}
local selected
local ej = { portraits = {} }

local function ejLoad()
  if ej.done or InCombatLockdown() or not ns.db then return end
  if not (raid() and raid().gameJournal) then return end -- D-320: only a raid whose data asks for it (bdJournalID is that raid's); the journal is empty on Forever anyway (H196)
  if EncounterJournal and EncounterJournal.IsShown and EncounterJournal:IsShown() then return end
  local id = ns.db.bdJournalID
  if not id and inRaidZone() and C_EncounterJournal then
    local mapID = plain(select(8, safe(GetInstanceInfo)))
    id = mapID and plain(safe(C_EncounterJournal.GetInstanceForGameMap, mapID))
    if id then ns.db.bdJournalID = id end
  end
  -- D-278 (user: "the Journal is missing bosses headshots"): outside the raid, find it in the journal's raid list the way
  -- Blizzard's Adventure Guide does (H196: EJ_SelectTier + EJ_GetInstanceByIndex(i, true) per tier), then put the tier back
  if not id and not ej.searched and EJ_GetNumTiers and EJ_SelectTier and EJ_GetInstanceByIndex then
    ej.searched = true
    local want = raid().name
    local cur = plain(safe(EJ_GetCurrentTier))
    for t = 1, plain(safe(EJ_GetNumTiers)) or 0 do
      safe(EJ_SelectTier, t)
      ej.tiers = t
      for i = 1, 60 do
        local iid, iname = safe(EJ_GetInstanceByIndex, i, true)
        iid, iname = plain(iid), plain(iname)
        if not iid then break end
        if iname == want then id = iid; break end
      end
      if id then break end
    end
    if cur then safe(EJ_SelectTier, cur) end
    if id then ns.db.bdJournalID = id end
  end
  if not id or not EJ_SelectInstance then return end
  ej.done = true
  safe(EJ_SelectInstance, id)
  local _, _, bg, _, _, btnImg = safe(EJ_GetInstanceInfo, id)
  ej.bg, ej.button = plain(bg), plain(btnImg)
  ns.db.bdButtonImage = ej.button
  for i = 1, 20 do
    local name, _, encID = safe(EJ_GetEncounterInfoByIndex, i)
    if not encID then break end
    local b = findBoss(plain(name))
    if b then ej.portraits[b.key] = plain(select(5, safe(EJ_GetCreatureInfo, 1, encID))) end
  end
end

local function paperPots(b)
  local parts = {}
  for _, p in ipairs(b.pots or {}) do
    local n = safe(C_Item.GetItemCount, p[1]) or 0
    parts[#parts + 1] = ("  %s%d|r x %s"):format(n > 0 and C_OK or C_RED, n, p[2])
  end
  return #parts > 0 and table.concat(parts, "\n") or nil
end

local SEC = "\001"
local SHUT = "\003" -- after SEC: a section that starts folded (D-279)
local function head(s) return SEC .. s end
local function bullets(text, sep, keep)
  local parts = {}
  local pat = "(.-)" .. sep:gsub("%p", "%%%0")
  for part in (text .. sep):gmatch(pat) do
    part = part:match("^%s*(.-)%s*$")
    if part ~= "" then parts[#parts + 1] = part end
  end
  for i, part in ipairs(parts) do
    if keep and i < #parts then part = part .. keep end
    parts[i] = "- " .. (part:gsub("^%l", string.upper))
  end
  return table.concat(parts, "\n")
end
local function dash(t) local o = {}; for _, s in ipairs(t or {}) do o[#o + 1] = "- " .. s end; return table.concat(o, "\n") end
local heads, bodies = {}, {}
local function foldStore()
  ns.db.folds = ns.db.folds or {}
  ns.db.folds.journal = ns.db.folds.journal or {}
  return ns.db.folds.journal
end
-- ability cards (D-279, user: "pages are walls of text"): one card per ability from the timers + the loop, merged by name:
-- diamond icon, a severity edge (red / yellow / blue), who it hits, when, and what YOU do. Yours first, most dangerous first.
local SEVN = { High = 3, Medium = 2, Low = 1 }
local SEVC = { High = { 1, 0.3, 0.25 }, Medium = { 1, 0.8, 0.15 }, Low = { 0.3, 0.6, 1 } }
-- style v2 (mockup 2.1): the severity also as a word, so the edge colour is never the only signal (DESIGN.md 7.12)
local SEVW = { High = "Deadly", Medium = "Hurts", Low = "Light" }
local cardPool = {}
-- D-364 (user: "it does not say for how much each ability hits"): hit sizes measured by the Raid Lab from your logs
-- (ns.RaidLab.bosses[key].hits): median hit, biggest, school, how much armor took off (hit vs baseAmount, H122 d), on the
-- tanks vs on everyone else, and per tank with their armor, so the raid can work out who takes it best and which cooldown fits.
local function big(n)
  local s = tostring(math.floor((n or 0) + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end
local function armorCut(h)
  if not h.base or h.base <= 0 then return nil end
  return 1 - h.avg / h.base
end
local function cutText(cut)
  if not cut then return "" end
  local p = math.floor(cut * 100 + 0.5)
  if p >= 5 then return ("armor / resist took off %d%%"):format(p) end
  if p <= -5 then return ("lands %d%% over its base (stacks or a debuff make it grow)"):format(-p) end
  return "armor did not reduce it"
end
local function hitLine(h, tick)
  local t = { ("Hits %s (biggest %s)"):format(big(h.med), big(h.max)) }
  if h.school and h.school ~= "" then t[#t + 1] = h.school end
  local ct = cutText(armorCut(h)); if ct ~= "" then t[#t + 1] = ct end
  local s = table.concat(t, " · ")
  if h.tank and h.tank.n > 0 and h.other and h.other.n > 0 then
    s = s .. ("\nOn tanks %s (biggest %s), on others %s (biggest %s)"):format(big(h.tank.med), big(h.tank.max), big(h.other.med), big(h.other.max))
  end
  if h.byTank and #h.byTank > 0 then
    local p = {}
    for _, bt in ipairs(h.byTank) do
      p[#p + 1] = ("%s %s avg, biggest %s%s"):format(bt.name, big(bt.avg), big(bt.max), bt.cut and (", armor took " .. math.floor(bt.cut * 100 + 0.5) .. "%") or "")
    end
    s = s .. "\nPer tank: " .. table.concat(p, " · ")
  end
  if tick then s = s .. ("\nPlus ticks of %s (biggest %s)"):format(big(tick.med), big(tick.max)) end
  return s
end
local function hitsFor(key)
  local s = lab(key)
  return s and s.hits or {}
end
local function hitFind(key, name)
  local hit, tick
  local k = name:lower()
  for _, h in ipairs(hitsFor(key)) do
    if h.name:lower() == k then
      if h.dot then tick = tick or h else hit = hit or h end
    end
  end
  return hit, tick
end
local function abilitiesOf(b, role)
  local by, order = {}, {}
  local function add(e, t, inLoop)
    if e.lead or not e.name then return end -- lead-only calls ("Squall in 5") are not abilities
    local k = e.name:lower()
    local a = by[k]
    if not a then
      a = { name = e.name, key = k, spell = e.spell, icon = e.icon, sev = e.sev or "Medium", who = {}, pre = 0, loop = 0, ev = e }
      by[k] = a; order[#order + 1] = a
    end
    if (SEVN[e.sev or "Medium"] or 2) > (SEVN[a.sev] or 2) then a.sev = e.sev end
    if e.who then for _, w in ipairs(e.who) do a.who[w] = true end else a.all = true end
    if t and (not a.first or t < a.first) then a.first = t end
    if inLoop then a.loop = a.loop + 1 else a.pre = a.pre + 1 end
    if e.every then a.every = e.every end
    if e.est and not RG.labTimes(b.key, e) then a.est = true end -- D-332: a backtested lab timer is not a guess
    if not a.labT and e.spell then a.labT = RG.labTimer(b.key, e.spell) end
    if not a.ev.say and e.say then a.ev = e end
    a.spell, a.icon = a.spell or e.spell, a.icon or e.icon
  end
  for _, e in ipairs(b.timers or {}) do add(e, timesOf(e, 600)[1], false) end
  for _, e in ipairs(b.abilities or {}) do add(e, nil, false) end -- D-293: known from guides, time not measured yet
  local c = b.cycle
  if c then for _, e in ipairs(c.events or {}) do add(e, (c.start or 0) + (e.off or 0), true) end end
  for _, a in ipairs(order) do
    a.mine = a.all or a.who[role] or false
    local w = {}
    if a.all then w[1] = "Everyone" else
      for _, r in ipairs({ "tank", "healer", "melee", "ranged" }) do if a.who[r] then w[#w + 1] = ROLE_NAME[r] end end
    end
    a.whoText = table.concat(w, ", ")
    local when = a.first and ("first " .. clock(a.first)) or ""
    if a.every then when = when .. (", every %d s"):format(math.floor(a.every + 0.5))
    elseif a.loop > 0 and c then
      when = when .. (a.loop == 1 and (", then every %d s"):format(math.floor(c.len + 0.5))
        or (", then %d times every %d s"):format(a.loop, math.floor(c.len + 0.5)))
    end
    if when == "" then when = "time not measured yet" end
    a.when = when:gsub("^first ", RG.guideOnly(b) and "about " or "first "):gsub(", every ", RG.guideOnly(b) and ", about every " or ", every ")
      .. (RG.guideOnly(b) and " (guides)" or (b.timerSrc == "public" and not a.labT and " (public kills)") or (a.est and " (moves a little)" or "")) -- D-333 (audit R9); D-368
    if RG.guideOnly(b) and a.first then a.labLine = "Times from guides / another guild's kill, not your logs: no bars until your own pulls are measured." end
    if b.timerSrc == "public" and a.first and not a.labT then a.labLine = "Times from 10-11 public kills (wowforeverprogress.com, 17-24 Dec), not your logs: bars show a window, your own pulls replace them." end -- D-368
    -- D-332 (audit R12): how sure the time is: pulls measured and the first cast's earliest..latest in your logs
    local lt = a.labT
    if lt and lt.firstMin and lt.firstMax then
      a.labLine = ("Your logs: %d pulls, first cast %s-%s%s"):format(lt.pulls or 0, clock(lt.firstMin), clock(lt.firstMax),
        lt.trusted and "; bars checked on pulls they were not fitted on" or "")
    end
    local say = a.ev.say or {}
    a.todo = say[role] or (b.avoid and b.avoid[a.key]) or say.all or ""
    local hh, ht = hitFind(b.key, a.name) -- D-364
    if hh or ht then a.hitLine = hitLine(hh or ht, hh and ht or nil) end
  end
  table.sort(order, function(x, y)
    if x.mine ~= y.mine then return x.mine end
    if x.sev ~= y.sev then return (SEVN[x.sev] or 0) > (SEVN[y.sev] or 0) end
    return (x.first or 999) < (y.first or 999)
  end)
  return order
end

local function makeCard()
  local St = ns.Style
  local c = CreateFrame("Frame", nil, inner)
  c:SetWidth(PANE_W)
  c.plate = c:CreateTexture(nil, "BACKGROUND")
  c.plate:SetAllPoints(c)
  c.plate:SetColorTexture(1, 1, 1, 0.035)
  c.edge = St.Edge(c, SEVC.Medium) -- style v2: the kit's 3 px left edge in the severity colour (fillCard recolours it)
  c.dia = St.Diamond(c, 40)
  c.dia:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -8)
  c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  c.name:SetPoint("TOPLEFT", c, "TOPLEFT", 64, -10)
  c.name:SetJustifyH("LEFT")
  c.when = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.when:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -12)
  c.when:SetJustifyH("RIGHT")
  c.when:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  c.text:SetPoint("TOPLEFT", c, "TOPLEFT", 64, -30)
  c.text:SetWidth(PANE_W - 64 - 12)
  c.text:SetJustifyH("LEFT")
  c.text:SetSpacing(3)
  c.text:SetTextColor(0.92, 0.92, 0.92)
  return c
end

local function fillCard(c, a)
  local col = SEVC[a.sev] or SEVC.Medium
  St.Edge(c, col) -- left edge and square frame edge share the severity colour; the word says it too
  c.dia:SetColor(col[1], col[2], col[3], 1)
  local icon = a.spell and safe(C_Spell.GetSpellTexture, a.spell)
  if icon == nil or isSecret(icon) then icon = a.icon end
  c.dia.icon:SetShown(icon ~= nil)
  if icon then c.dia.icon:SetTexture(icon) end
  c.name:SetText(a.name .. " " .. C_MUTED .. "· " .. (SEVW[a.sev] or SEVW.Medium)
    .. (a.whoText ~= "" and (" · " .. a.whoText) or "") .. "|r")
  c.when:SetText(a.when)
  local body = a.todo .. (a.labLine and ((a.todo ~= "" and "\n" or "") .. C_MUTED .. a.labLine .. "|r") or "")
  if a.hitLine then body = body .. (body ~= "" and "\n" or "") .. C_ROLE .. a.hitLine .. "|r" end -- D-364
  c.text:SetText(body)
  c:SetHeight(math.max(56, 30 + (body ~= "" and c.text:GetStringHeight() or 0) + 12))
  c:SetAlpha(a.mine and 1 or 0.5)
end

-- Map tab (D-281, H198): the learnt floors as buttons, the floor drawn from the game's map tiles (as Blizzard's map does:
-- Blizzard_MapCanvasDetailLayer.lua), each boss pulled on it as a numbered diamond; the page's boss in gold.
local mapView, mapFloor
local function mapFloors()
  local r = raid()
  local store = ns.db and ns.db.raidMaps and r and ns.db.raidMaps[r.name]
  local fl = {}
  for id, v in pairs(store or {}) do fl[#fl + 1] = { id = id, name = v.name ~= "" and v.name or ("Floor " .. id), h = v.h or 0 } end
  table.sort(fl, function(a, b) if a.h ~= b.h then return a.h < b.h end return a.id < b.id end)
  return fl
end
ns.RaidMapFloors = mapFloors
-- D-365: room plan from your logs (ns.RaidLab.plans[key], tools\raidlab): the game has no map picture for Barrow Deeps (map id
-- 0 in the logs), so the room is drawn from where your raid stood: lighter = stood there more. North is up (H235). The usual
-- spot of each role (role icon + name), the boss's start (gold diamond), the latest deaths (red), a 10-yard scale.
local PLAN_ROLE = {
  { k = "tank", t = "Tanks", atlas = "roleicon-tiny-tank" }, { k = "melee", t = "Melee", atlas = "roleicon-tiny-dps" },
  { k = "ranged", t = "Ranged", atlas = "roleicon-tiny-dps" }, { k = "healer", t = "Healers", atlas = "roleicon-tiny-healer" },
}
local PLAN_A = { ["1"] = 0.10, ["2"] = 0.22, ["3"] = 0.38 }
local function planFor(key) return ns.RaidLab and ns.RaidLab.plans and ns.RaidLab.plans[key] end
local function drawPlan(V, plan, h)
  local St = ns.Style
  V.cells, V.marks, V.dots = V.cells or {}, V.marks or {}, V.dots or {}
  local maxH = 440
  local aw = PANE_W
  local ah = math.floor(aw * plan.h / plan.w + 0.5)
  if ah > maxH then aw = math.floor(aw * maxH / ah + 0.5); ah = maxH end
  V.art:ClearAllPoints()
  V.art:SetPoint("TOPLEFT", V, "TOPLEFT", math.floor((PANE_W - aw) / 2), -h)
  V.art:SetSize(aw, ah)
  V.art:Show()
  V.none:Hide()
  local cw, chh = aw / plan.cols, ah / plan.rows
  local nc = 0
  for r, row in ipairs(plan.grid or {}) do
    local c = 1
    while c <= #row do
      local ch = row:sub(c, c)
      local e = c
      while e < #row and row:sub(e + 1, e + 1) == ch do e = e + 1 end
      if ch ~= "0" then
        nc = nc + 1
        local t = V.cells[nc]
        if not t then t = V.art:CreateTexture(nil, "BORDER"); V.cells[nc] = t end
        t:SetColorTexture(0.95, 0.88, 0.70, PLAN_A[ch] or 0.1)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", V.art, "TOPLEFT", (c - 1) * cw, -(r - 1) * chh)
        t:SetSize((e - c + 1) * cw, chh)
        t:Show()
      end
      c = e + 1
    end
  end
  for i = nc + 1, #V.cells do V.cells[i]:Hide() end
  local function clamp(x) return math.max(0.02, math.min(0.98, x)) end
  -- deaths: small red squares
  local nd = 0
  for _, d in ipairs(plan.deaths or {}) do
    nd = nd + 1
    local t = V.dots[nd]
    if not t then t = V.art:CreateTexture(nil, "ARTWORK"); V.dots[nd] = t end
    t:SetColorTexture(1, 0.3, 0.25, 0.9)
    t:SetSize(6, 6)
    t:ClearAllPoints()
    t:SetPoint("CENTER", V.art, "TOPLEFT", clamp(d.u) * aw, -clamp(d.v) * ah)
    t:Show()
  end
  for i = nd + 1, #V.dots do V.dots[i]:Hide() end
  -- role spots and the boss
  local nm = 0
  local function mark()
    nm = nm + 1
    local m = V.marks[nm]
    if not m then
      m = CreateFrame("Frame", nil, V.art)
      m:SetSize(24, 24)
      m.bg = m:CreateTexture(nil, "BACKGROUND")
      m.bg:SetAllPoints(m)
      m.bg:SetColorTexture(0, 0, 0, 0.75)
      m.icon = m:CreateTexture(nil, "ARTWORK")
      m.icon:SetPoint("CENTER")
      m.icon:SetSize(18, 18)
      m.txt = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      m.txt:SetPoint("TOP", m, "BOTTOM", 0, -2)
      V.marks[nm] = m
    end
    m:SetFrameLevel(V.art:GetFrameLevel() + 2)
    return m
  end
  for _, rr in ipairs(PLAN_ROLE) do
    local s = plan.spots and plan.spots[rr.k]
    if s then
      local m = mark()
      m.icon:SetAtlas(rr.atlas)
      m.icon:Show()
      m.bg:SetColorTexture(0, 0, 0, 0.75)
      m.txt:SetText(rr.t)
      m.txt:SetTextColor(1, 1, 1)
      m:ClearAllPoints()
      m:SetPoint("CENTER", V.art, "TOPLEFT", clamp(s.u) * aw, -clamp(s.v) * ah)
      m:Show()
    end
  end
  if plan.boss then
    local m = mark()
    m.icon:Hide()
    m.bg:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.9)
    m.txt:SetText("Boss")
    m.txt:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
    m:ClearAllPoints()
    m:SetPoint("CENTER", V.art, "TOPLEFT", clamp(plan.boss.u) * aw, -clamp(plan.boss.v) * ah)
    m:Show()
  end
  for i = nm + 1, #V.marks do V.marks[i]:Hide() end
  -- north + 10-yard scale
  V.north = V.north or V.art:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  V.north:SetText("North")
  V.north:ClearAllPoints()
  V.north:SetPoint("TOP", V.art, "TOP", 0, -4)
  V.north:Show()
  V.scale = V.scale or V.art:CreateTexture(nil, "OVERLAY")
  V.scale:SetColorTexture(1, 1, 1, 0.8)
  V.scale:SetSize(math.max(4, 10 / plan.w * aw), 2)
  V.scale:ClearAllPoints()
  V.scale:SetPoint("BOTTOMLEFT", V.art, "BOTTOMLEFT", 8, 10)
  V.scale:Show()
  V.scaleT = V.scaleT or V.art:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  V.scaleT:SetText("10 yd")
  V.scaleT:ClearAllPoints()
  V.scaleT:SetPoint("BOTTOMLEFT", V.scale, "TOPLEFT", 0, 2)
  V.scaleT:Show()
  return h + ah
end
local function hidePlan(V)
  for _, t in ipairs(V.cells or {}) do t:Hide() end
  for _, t in ipairs(V.dots or {}) do t:Hide() end
  for _, t in ipairs(V.marks or {}) do t:Hide() end
  if V.north then V.north:Hide(); V.scale:Hide(); V.scaleT:Hide() end
end
-- D-366: walkthrough = your fastest kill replayed on the room plan (plan.replay from tools\raidlab, every 2 s): each raider as
-- their class icon moving where they really stood (you with a gold frame), the boss as a gold square, a red mark where someone
-- died; the boss's casts as captions with what your role does. Play / Pause, Restart, -10 s / +10 s, speed, "My role only".
-- OnUpdate drives it and stops by itself while the journal is hidden (H214); class circles + CLASS_ICON_TCOORDS (H24).
local WALK_CIRCLES = "Interface/TargetingFrame/UI-Classes-Circles"
local WALK_SPEEDS = { 1, 2, 4 }
local function walkParse(rp)
  if rp.parsed then return rp.parsed end
  local function track(p)
    local t = {}
    if type(p) ~= "string" then return t end
    for i = 0, math.floor(#p / 6) - 1 do
      t[#t + 1] = { tonumber(p:sub(i * 6 + 1, i * 6 + 3)) / 999, tonumber(p:sub(i * 6 + 4, i * 6 + 6)) / 999 }
    end
    return t
  end
  local P = { units = {}, boss = track(rp.boss) }
  for _, un in ipairs(rp.units or {}) do P.units[#P.units + 1] = { n = un.n, c = un.c, r = un.r, d = un.d, tr = track(un.p) } end
  rp.parsed = P
  return P
end
local function walkAt(tr, t, dt)
  if #tr == 0 then return nil end
  local f = t / dt
  local i = math.floor(f)
  local a, b = tr[math.min(#tr, i + 1)], tr[math.min(#tr, i + 2)]
  local k = f - i
  return a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k
end
local function walkButton(V, txt, w, fn)
  local b = CreateFrame("Button", nil, V, "UIPanelButtonTemplate")
  ns.Style.SkinButton(b)
  b:SetSize(w, 24)
  b:SetText(txt)
  b:SetScript("OnClick", fn)
  return b
end
local function walkTips(bossKey)
  local tips = {}
  for _, b in ipairs(raid().bosses or {}) do
    if b.key == bossKey then
      for _, a in ipairs(abilitiesOf(b, (ns.RaidRole()))) do tips[a.key] = a.todo end
    end
  end
  return tips
end
local function walkDraw(V)
  local W = V.walk
  local rp = W.rp
  if not rp then return end
  local P = walkParse(rp)
  local aw, ah = V.art:GetWidth(), V.art:GetHeight()
  local t = W.t
  local myRole = ns.RaidRole()
  local me = UnitName and UnitName("player")
  for i, un in ipairs(P.units) do
    local f = W.units[i]
    if not f then
      f = CreateFrame("Frame", nil, V.art)
      f:SetSize(18, 18)
      f.ring = f:CreateTexture(nil, "BACKGROUND")
      f.ring:SetPoint("CENTER")
      f.ring:SetSize(22, 22)
      f.icon = f:CreateTexture(nil, "ARTWORK")
      f.icon:SetAllPoints(f)
      f.name = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      f.name:SetPoint("TOP", f, "BOTTOM", 0, -1)
      f.dead = V.art:CreateTexture(nil, "ARTWORK")
      f.dead:SetSize(8, 8)
      f.dead:SetColorTexture(1, 0.3, 0.25, 0.9)
      W.units[i] = f
    end
    local tc = un.c and un.c ~= "" and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[un.c]
    if tc then f.icon:SetTexture(WALK_CIRCLES); f.icon:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    else f.icon:SetTexCoord(0, 1, 0, 1); f.icon:SetColorTexture(0.55, 0.55, 0.6, 1) end
    local mine = un.n == me
    f.ring:SetColorTexture(ns.Style.GOLD[1], ns.Style.GOLD[2], ns.Style.GOLD[3], 1)
    f.ring:SetShown(mine)
    f.name:SetText(un.n)
    f:SetFrameLevel(V.art:GetFrameLevel() + (mine and 5 or 4))
    local u, v = walkAt(un.tr, math.min(t, un.d or t), rp.dt)
    local dim = W.focus and un.r ~= myRole and not mine
    if W.mode == "steps" then dim = W.stepFocus and not W.stepFocus[un.r] or false end -- D-369: the step's roles stay bright
    if u then
      local x, y = u * aw, -v * ah
      if un.d and t >= un.d then
        f:Hide()
        f.dead:ClearAllPoints(); f.dead:SetPoint("CENTER", V.art, "TOPLEFT", x, y); f.dead:Show()
      else
        f.dead:Hide()
        f:ClearAllPoints(); f:SetPoint("CENTER", V.art, "TOPLEFT", x, y)
        f:SetAlpha(dim and 0.3 or 1)
        f:Show()
      end
    else f:Hide(); f.dead:Hide() end
  end
  for i = #P.units + 1, #W.units do W.units[i]:Hide(); W.units[i].dead:Hide() end
  local bu, bv = walkAt(P.boss, t, rp.dt)
  if bu then
    W.boss:ClearAllPoints(); W.boss:SetPoint("CENTER", V.art, "TOPLEFT", bu * aw, -bv * ah); W.boss:Show()
  else W.boss:Hide() end
  if W.mode == "steps" then return end -- D-369: the slide text stays
  -- caption: the boss's latest cast (shown 6 s) and what your role does
  local cap
  for _, c in ipairs(rp.casts or {}) do
    if c.t <= t and t - c.t <= 6 then cap = c end
    if c.t > t then break end
  end
  W.clock:SetText(("%s / %s"):format(clock(t), clock(rp.dur)))
  if cap then
    local tip = W.tips[cap.n:lower()]
    W.cap:SetText(("%s%s|r at %s%s"):format(C_ROLE, cap.n, clock(cap.t), tip and tip ~= "" and (": " .. tip) or ""))
  else W.cap:SetText(C_MUTED .. "Watch where each class goes; the boss's casts show here.|r") end
end
local function walkSetPlay(V, on)
  local W = V.walk
  W.playing = on
  W.play:SetText(on and "Pause" or "Play")
end
-- D-369 (user: "keep it as a replay, and create a step by step like slides ... tank pulls, other tank behind, dps range"):
-- Steps = slides over the same kill: 1 the pull (who tanks, the lead's checklist, how far each role stood), then the first
-- cast of each dangerous ability (its line for every role; the roles it hits stay bright, the rest dim), then the kill.
-- Next / Previous glide the raid to the moment; "Play this step" runs the real movement from the step before.
local STEP_ROLE = { tank = "Tanks", healer = "Healers", melee = "Melee", ranged = "Ranged" }
local function stepSpread(P, plan, rp, t)
  local bu, bv = walkAt(P.boss, t, rp.dt)
  if not bu then return nil end
  local by = {}
  for _, un in ipairs(P.units) do
    if not (un.d and t >= un.d) then
      local u, v = walkAt(un.tr, t, rp.dt)
      if u then
        local d = math.sqrt(((u - bu) * plan.w) ^ 2 + ((v - bv) * plan.h) ^ 2)
        by[un.r] = by[un.r] or {}
        table.insert(by[un.r], d)
      end
    end
  end
  local out = {}
  for _, r in ipairs({ "tank", "melee", "ranged", "healer" }) do
    local l = by[r]
    if l and #l > 0 then table.sort(l); out[#out + 1] = ("%s %d yd"):format(STEP_ROLE[r], math.floor(l[math.floor((#l + 1) / 2)] + 0.5)) end
  end
  return #out > 0 and table.concat(out, " · ") or nil
end
local function stepSay(say)
  local o = {}
  for _, r in ipairs({ "all", "tank", "healer", "melee", "ranged" }) do
    local s = say and say[r]
    if s and s ~= "" then o[#o + 1] = (r == "all" and "Everyone" or STEP_ROLE[r]) .. ": " .. s end
  end
  return table.concat(o, "\n")
end
local function buildSteps(plan, bossKey)
  local rp = plan.replay
  local P = walkParse(rp)
  local b
  for _, x in ipairs(raid().bosses or {}) do if x.key == bossKey then b = x end end
  if not b then return {} end
  local lead = b.lead or {}
  local steps = {}
  local tanks = {}
  for _, un in ipairs(P.units) do if un.r == "tank" then tanks[#tanks + 1] = un.n end end
  local t0 = math.min(8, rp.dur)
  local first = {}
  if #tanks > 0 then
    first[#first + 1] = ("Tank 1 (%s) pulls and holds the boss%s."):format(tanks[1], tanks[2] and ("; Tank 2 (" .. tanks[2] .. ") stands ready to taunt") or "")
  end
  for _, c in ipairs(lead.check or {}) do first[#first + 1] = "- " .. c end
  local sp = stepSpread(P, plan, rp, t0)
  if sp then first[#first + 1] = C_MUTED .. "In your kill, distance from the boss: " .. sp .. "|r" end
  steps[1] = { t = t0, title = "Step 1: the pull, everyone to their spot", text = table.concat(first, "\n") }
  local abil = {}
  for _, a in ipairs(abilitiesOf(b, (ns.RaidRole()))) do abil[a.key] = a end
  local seen, n = {}, 0
  for _, c in ipairs(rp.casts or {}) do
    local a = abil[c.n:lower()]
    if a and not seen[a.key] and (a.sev == "High" or a.sev == "Medium") and n < 7 then
      seen[a.key], n = true, n + 1
      local focus
      if not a.all then focus = {}; for r in pairs(a.who) do focus[r] = true end end
      local st = math.min(rp.dur, c.t + 2)
      local txt = stepSay(a.ev and a.ev.say)
      if txt == "" then txt = a.todo or "" end
      local sp2 = stepSpread(P, plan, rp, st)
      if sp2 then txt = txt .. (txt ~= "" and "\n" or "") .. C_MUTED .. "Here, distance from the boss: " .. sp2 .. "|r" end
      steps[#steps + 1] = { t = st, title = ("Step %d: %s at %s"):format(#steps + 1, a.name, clock(c.t)), text = txt, focus = focus }
    end
  end
  local dead = 0
  for _, un in ipairs(P.units) do if un.d then dead = dead + 1 end end
  steps[#steps + 1] = { t = rp.dur, title = ("Step %d: the kill at %s"):format(#steps + 1, clock(rp.dur)),
    text = (lead.win and (lead.win .. "\n") or "") .. C_MUTED .. ("%d death%s in this kill.|r"):format(dead, dead == 1 and "" or "s") }
  return steps
end
local function showStep(V, i, how) -- how: "jump" = glide there fast; "play" = the real movement from the step before
  local W = V.walk
  local st = W.steps and W.steps[i]
  if not st then return end
  W.si = i
  W.stepFocus = st.focus
  walkSetPlay(V, false)
  if how == "play" then
    local prev = W.steps[i - 1]
    W.t = prev and prev.t or 0
    W.target, W.trate = st.t, W.speed
  else
    W.target, W.trate = st.t, math.max(8, math.abs(st.t - W.t) / 1.2)
  end
  W.clock:SetText(("Step %d of %d"):format(i, #W.steps))
  W.cap:SetText(C_ROLE .. st.title .. "|r\n" .. st.text)
  W.prev:SetEnabled(i > 1)
  W.next:SetEnabled(i < #W.steps)
  walkDraw(V)
end
local function walkMode(V, m)
  local W = V.walk
  W.mode = m
  if ns.db then ns.db.walkMode = m end
  ns.Style.SetSelected(W.mR, m == "replay")
  ns.Style.SetSelected(W.mS, m == "steps")
  for _, b in ipairs(W.replayBtns) do b:SetShown(m == "replay") end
  for _, b in ipairs(W.stepBtns) do b:SetShown(m == "steps") end
  W.target = nil
  walkSetPlay(V, false)
  if m == "steps" and W.steps and #W.steps > 0 then showStep(V, W.si or 1, "jump")
  else W.stepFocus = nil; walkDraw(V) end
end
local function drawWalk(V, plan, bossKey, y)
  local St = ns.Style
  local rp = plan.replay
  local W = V.walk
  if not W then
    W = { units = {}, t = 0, speed = 1 }
    V.walk = W
    W.modes = CreateFrame("Frame", nil, V)
    W.modes:SetSize(PANE_W, 24)
    W.mR = walkButton(W.modes, "Replay", 90, function() walkMode(V, "replay") end)
    W.mR:SetPoint("LEFT", W.modes, "LEFT", 0, 0)
    W.mS = walkButton(W.modes, "Steps", 90, function() walkMode(V, "steps") end)
    W.mS:SetPoint("LEFT", W.mR, "RIGHT", 8, 0)
    W.bar = CreateFrame("Frame", nil, V)
    W.bar:SetSize(PANE_W, 24)
    W.play = walkButton(W.bar, "Play", 70, function()
      if W.t >= (W.rp and W.rp.dur or 0) then W.t = 0 end
      W.target = nil
      walkSetPlay(V, not W.playing)
    end)
    W.play:SetPoint("LEFT", W.bar, "LEFT", 0, 0)
    W.back = walkButton(W.bar, "-10 s", 56, function() W.t = math.max(0, W.t - 10); walkDraw(V) end)
    W.back:SetPoint("LEFT", W.play, "RIGHT", 8, 0)
    W.fwd = walkButton(W.bar, "+10 s", 56, function() W.t = math.min(W.rp.dur, W.t + 10); walkDraw(V) end)
    W.fwd:SetPoint("LEFT", W.back, "RIGHT", 8, 0)
    W.restart = walkButton(W.bar, "Restart", 70, function() W.t = 0; walkDraw(V) end)
    W.restart:SetPoint("LEFT", W.fwd, "RIGHT", 8, 0)
    W.spd = walkButton(W.bar, "Speed 1x", 80, function(self)
      local n = 1
      for i, s in ipairs(WALK_SPEEDS) do if s == W.speed then n = i % #WALK_SPEEDS + 1 end end
      W.speed = WALK_SPEEDS[n]
      self:SetText(("Speed %dx"):format(W.speed))
    end)
    W.spd:SetPoint("LEFT", W.restart, "RIGHT", 8, 0)
    W.foc = walkButton(W.bar, "My role only", 104, function(self)
      W.focus = not W.focus
      St.SetSelected(self, W.focus)
      walkDraw(V)
    end)
    W.foc:SetPoint("LEFT", W.spd, "RIGHT", 8, 0)
    W.prev = walkButton(W.bar, "Previous", 84, function() showStep(V, (W.si or 1) - 1, "jump") end)
    W.prev:SetPoint("LEFT", W.bar, "LEFT", 0, 0)
    W.next = walkButton(W.bar, "Next", 84, function() showStep(V, (W.si or 1) + 1, "jump") end)
    W.next:SetPoint("LEFT", W.prev, "RIGHT", 8, 0)
    W.again = walkButton(W.bar, "Play this step", 116, function() showStep(V, W.si or 1, "play") end)
    W.again:SetPoint("LEFT", W.next, "RIGHT", 8, 0)
    W.replayBtns = { W.play, W.back, W.fwd, W.restart, W.spd, W.foc }
    W.stepBtns = { W.prev, W.next, W.again }
    W.clock = W.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    W.clock:SetPoint("RIGHT", W.bar, "RIGHT", -4, 0)
    W.cap = V:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    W.cap:SetWidth(PANE_W)
    W.cap:SetJustifyH("LEFT")
    W.cap:SetSpacing(3)
    W.boss = CreateFrame("Frame", nil, V.art)
    W.boss:SetSize(20, 20)
    W.boss.bg = W.boss:CreateTexture(nil, "ARTWORK")
    W.boss.bg:SetAllPoints(W.boss)
    W.boss.bg:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.95)
    W.boss.txt = W.boss:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    W.boss.txt:SetPoint("TOP", W.boss, "BOTTOM", 0, -1)
    W.boss.txt:SetText("Boss")
    W.driver = CreateFrame("Frame", nil, V)
    W.driver:SetScript("OnUpdate", function(_, el)
      if not W.rp then return end
      if W.target then -- a step: glide (or play) to its moment, then stop
        local d, s = W.target - W.t, el * (W.trate or 8)
        if math.abs(d) <= s then W.t, W.target = W.target, nil else W.t = W.t + (d > 0 and s or -s) end
        walkDraw(V)
        return
      end
      if not W.playing then return end
      W.t = W.t + el * W.speed
      if W.t >= W.rp.dur then W.t = W.rp.dur; walkSetPlay(V, false) end
      walkDraw(V)
    end)
  end
  if W.key ~= bossKey then
    W.key, W.rp, W.t, W.target = bossKey, rp, 0, nil
    W.tips = walkTips(bossKey)
    W.steps, W.si = buildSteps(plan, bossKey), 1
    walkMode(V, W.mode or (ns.db and ns.db.walkMode) or "replay")
  end
  W.boss:SetFrameLevel(V.art:GetFrameLevel() + 6)
  W.modes:ClearAllPoints()
  W.modes:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -(y + 8))
  W.modes:Show()
  W.bar:ClearAllPoints()
  W.bar:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -(y + 8 + 24 + 8))
  W.bar:Show()
  W.cap:ClearAllPoints()
  W.cap:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -(y + 8 + 24 + 8 + 24 + 8))
  W.cap:Show()
  W.driver:Show()
  walkDraw(V)
  return 8 + 24 + 8 + 24 + 8 + 130
end
local function hideWalk(V)
  local W = V.walk
  if not W then return end
  walkSetPlay(V, false)
  W.bar:Hide(); W.modes:Hide(); W.cap:Hide(); W.boss:Hide(); W.driver:Hide()
  for _, f in ipairs(W.units) do f:Hide(); f.dead:Hide() end
  W.key = nil
end
local function drawMap(bossKey, y)
  local St = ns.Style
  local V = mapView
  if not V then
    V = CreateFrame("Frame", nil, inner)
    V.btns, V.tiles, V.pins = {}, {}, {}
    V.art = CreateFrame("Frame", nil, V)
    V.bg = V.art:CreateTexture(nil, "BACKGROUND")
    V.bg:SetAllPoints(V.art)
    V.bg:SetColorTexture(0, 0, 0, 0.55)
    V.none = V:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    V.none:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
    mapView = V
  end
  if V.boss ~= bossKey then V.boss = bossKey; mapFloor = nil end
  V:ClearAllPoints()
  V:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, -y)
  V:SetWidth(PANE_W)
  V:Show()
  local floors = mapFloors()
  local plan = planFor(bossKey) -- D-365: no game map -> the room plan from your logs
  if #floors == 0 and plan then
    for _, b in ipairs(V.btns) do b:Hide() end
    for _, t in ipairs(V.tiles) do t:Hide() end
    for _, p in ipairs(V.pins) do p:Hide() end
    local ph = drawPlan(V, plan, 0)
    if plan.replay then -- D-366: the walkthrough under the plan; the static marks give way to the moving raid
      for _, t in ipairs(V.marks or {}) do t:Hide() end
      for _, t in ipairs(V.dots or {}) do t:Hide() end
      ph = ph + drawWalk(V, plan, bossKey, ph)
    else hideWalk(V) end
    V:SetHeight(ph)
    return ph
  end
  hidePlan(V); hideWalk(V)
  local spots = ns.db and ns.db.bossSpot or {}
  local spot = spots[bossKey]
  local cur
  for _, f in ipairs(floors) do if f.id == mapFloor then cur = f.id end end
  if not cur then
    for _, f in ipairs(floors) do if spot and f.id == spot.m then cur = f.id end end
  end
  cur = cur or (floors[1] and floors[1].id)
  -- floor buttons (only when the raid has more than one)
  local h, x = 0, 0
  for i, f in ipairs(floors) do
    local b = V.btns[i]
    if not b then
      b = CreateFrame("Button", nil, V, "UIPanelButtonTemplate")
      ns.Style.SkinButton(b) -- D-276
      b:SetHeight(24)
      b:SetScript("OnClick", function(self) mapFloor = self.id; ns.RaidGuideRefresh(true) end)
      V.btns[i] = b
    end
    b.id = f.id
    b:SetText(f.name)
    b:SetWidth(math.max(80, #f.name * 7 + 30))
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", V, "TOPLEFT", x, 0)
    St.SetSelected(b, f.id == cur)
    b:SetShown(#floors > 1)
    x = x + b:GetWidth() + 8
  end
  for i = #floors + 1, #V.btns do V.btns[i]:Hide() end
  if #floors > 1 then h = 24 + 8 end
  -- the floor picture
  local layers = cur and safe(C_Map.GetMapArtLayers, cur)
  local li = type(layers) == "table" and layers[1]
  local tex = li and safe(C_Map.GetMapArtLayerTextures, cur, 1)
  local nt, np = 0, 0
  V.art:ClearAllPoints()
  V.art:SetPoint("TOPLEFT", V, "TOPLEFT", 0, -h)
  if li and type(tex) == "table" and #tex > 0 and (li.layerWidth or 0) > 0 and (li.tileWidth or 0) > 0 then
    local W, H = li.layerWidth, li.layerHeight
    local sc = PANE_W / W
    local artH = math.floor(H * sc + 0.5)
    V.art:SetSize(PANE_W, artH)
    V.art:Show()
    V.none:Hide()
    local cols, rows = math.ceil(W / li.tileWidth), math.ceil(H / li.tileHeight)
    for row = 1, rows do
      for col = 1, cols do
        local fid = tex[(row - 1) * cols + col]
        if fid then
          nt = nt + 1
          local t = V.tiles[nt]
          if not t then t = V.art:CreateTexture(nil, "ARTWORK"); V.tiles[nt] = t end
          -- the last row / column is cut to the layer's edge (the tile itself is full size)
          local vw = math.min(li.tileWidth, W - (col - 1) * li.tileWidth)
          local vh = math.min(li.tileHeight, H - (row - 1) * li.tileHeight)
          t:SetTexture(fid, nil, nil, "TRILINEAR")
          t:SetTexCoord(0, vw / li.tileWidth, 0, vh / li.tileHeight)
          t:SetSize(vw * sc, vh * sc)
          t:ClearAllPoints()
          t:SetPoint("TOPLEFT", V.art, "TOPLEFT", (col - 1) * li.tileWidth * sc, -(row - 1) * li.tileHeight * sc)
          t:Show()
        end
      end
    end
    -- bosses pulled on this floor: numbered diamonds; this page's boss bigger and gold
    for i, b in ipairs(raid().bosses) do
      local s = spots[b.key]
      if s and s.m == cur then
        np = np + 1
        local p = V.pins[np]
        if not p then
          p = St.Diamond(V.art, 30)
          p.num = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
          p.num:SetPoint("CENTER")
          V.pins[np] = p
        end
        local me = b.key == bossKey
        p:SetSize(me and 34 or 26, me and 34 or 26)
        p.fill:SetColorTexture(0, 0, 0, me and 0.85 or 0.7)
        if me then p:SetColor(St.GOLD[1], St.GOLD[2], St.GOLD[3], 1) else p:SetColor(1, 1, 1, 0.5) end
        p.num:SetText(i)
        p.num:SetTextColor(me and St.GOLD[1] or 0.85, me and St.GOLD[2] or 0.85, me and St.GOLD[3] or 0.85)
        p:SetFrameLevel(V.art:GetFrameLevel() + (me and 3 or 2))
        p:ClearAllPoints()
        p:SetPoint("CENTER", V.art, "TOPLEFT", s.x * PANE_W, -s.y * artH)
        p:Show()
      end
    end
    h = h + artH
  else
    V.art:Hide()
    V.none:ClearAllPoints()
    V.none:SetPoint("TOPLEFT", V, "TOPLEFT", 12, -h)
    V.none:SetText(cur and "The game gives no map picture for this floor." or "")
    V.none:SetShown(cur ~= nil)
    if cur then h = h + 20 end
  end
  for i = nt + 1, #V.tiles do V.tiles[i]:Hide() end
  for i = np + 1, #V.pins do V.pins[i]:Hide() end
  V:SetHeight(math.max(h, 1))
  return h
end

local function layout(L)
  -- L: strings (text), head() strings (a folding section bar), or { cards = {...} } (ability cards, D-279)
  local curSec = { body = {} }
  local secs = { curSec }
  for _, e in ipairs(L) do
    if type(e) == "string" and e:sub(1, 1) == SEC then
      curSec = { title = e:sub(2), body = {} }
      secs[#secs + 1] = curSec
    else
      curSec.body[#curSec.body + 1] = e
    end
  end
  local y, nh, nb, nc = 0, 0, 0, 0
  local usedMap = false
  local function text(buf)
    if #buf == 0 then return end
    nb = nb + 1
    local fs = bodies[nb]
    if not fs then
      fs = inner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      fs:SetWidth(PANE_W - 24)
      fs:SetJustifyH("LEFT")
      fs:SetSpacing(3)
      fs:SetTextColor(0.92, 0.92, 0.92)
      bodies[nb] = fs
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", inner, "TOPLEFT", 12, -y)
    fs:SetText(table.concat(buf, "\n"))
    fs:Show()
    y = y + fs:GetStringHeight() + 12
  end
  for _, s in ipairs(secs) do
    if s.title then
      nh = nh + 1
      local h = heads[nh]
      if not h then
        h = ns.Style.Header(inner, PANE_W)
        h:SetScript("OnMouseUp", function(self)
          foldStore()[self.key] = self.closed and true or false -- remember what you see now (open = true)
          ns.RaidGuideRefresh(true) -- defined below (renderGuide is a later local); keeps the scroll
        end)
        heads[nh] = h
      end
      local title, shut = s.title, false
      if title:sub(1, 1) == SHUT then title, shut = title:sub(2), true end
      h.key = title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%d+", "#")
      local f = foldStore()[h.key]
      s.closed = (f == false) or (f == nil and shut)
      h.closed = s.closed
      h:SetOpen(not s.closed)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, -y)
      h.title:SetText(title)
      h:Show()
      y = y + 26 + 8
    end
    if not s.closed then
      local buf = {}
      for _, e in ipairs(s.body) do
        if type(e) == "table" and e.map then
          text(buf); buf = {}
          usedMap = true
          y = y + drawMap(e.map, y) + 12
        elseif type(e) == "table" and e.cards then
          text(buf); buf = {}
          for _, a in ipairs(e.cards) do
            nc = nc + 1
            local c = cardPool[nc] or makeCard()
            cardPool[nc] = c
            fillCard(c, a)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, -y)
            c:Show()
            y = y + c:GetHeight() + 8
          end
          y = y + 4
        elseif type(e) == "string" then
          buf[#buf + 1] = e
        end
      end
      text(buf)
      y = y + 12 -- 24 between sections with the 12 after the text (DESIGN.md xl)
    end
  end
  for i = nh + 1, #heads do heads[i]:Hide() end
  for i = nb + 1, #bodies do bodies[i]:Hide() end
  for i = nc + 1, #cardPool do cardPool[i]:Hide() end
  if mapView and not usedMap then mapView:Hide() end
  inner:SetHeight(y + 10)
end

-- "Your pulls" from the Raid Lab (combat logs) + the in-game reviews (RaidReview.lua)
local function pullsSection(L, b)
  local s = lab(b.key)
  local inGame = ns.RaidReviewCount and ns.RaidReviewCount(b.key) or 0
  if not s and inGame == 0 then return end
  L[#L + 1] = head("Your pulls: what to fix")
  if s then
    L[#L + 1] = C_MUTED .. ("From your combat logs (Raid Lab %s): %d pulls, %d kill(s)%s.\nProgress: %s|r"):format(ns.RaidLab.generated or "?",
      s.pulls, s.kills, s.best and (", best wipe " .. math.floor(s.best + 0.5) .. "%") or "", table.concat(s.trend or {}, " > "))
    if #(s.wrong or {}) > 0 then L[#L + 1] = C_RED .. "Went wrong:|r\n" .. dash(s.wrong) end
    if #(s.worked or {}) > 0 then L[#L + 1] = C_OK .. "Working:|r\n" .. dash(s.worked) end
    if #(s.improve or {}) > 0 then L[#L + 1] = C_ROLE .. "Improve:|r\n" .. dash(s.improve) end
    if s.coach and #s.coach > 0 then
      local c = {}
      for _, p in ipairs(s.coach) do c[#c + 1] = ("- %s: %d deaths, %d avoidable hits%s"):format(p.name, p.deaths, p.hits, p.by ~= "" and (", most to " .. p.by) or "") end
      L[#L + 1] = C_LEAD .. "Players to talk to:|r\n" .. table.concat(c, "\n")
    end
  end
  if inGame > 0 then L[#L + 1] = C_MUTED .. ("%d fight review(s) from the game: press Reports at the top or type \"/wraid bd review\".|r"):format(inGame) end
end

-- boss pages (D-279): 5 tabs. Overview = your job + what kills + how to kill; Abilities = cards; Timeline; Map (D-281); Lead & pulls
local TABS = { { "overview", "Overview" }, { "abilities", "Abilities" }, { "timeline", "Timeline" }, { "map", "Map" }, { "lead", "Lead & pulls" } }
local tab = "overview"
local ROLE_USE = { tank = "tank", healer = "healer", melee = "melee", ranged = "ranged" }

-- raid buff check (D-270): out of combat only (auras are hidden in combat / encounters, H35), raid buffs asked only when the class
-- that gives them is in the raid (who gives what: your logs, H190); flask + Well Fed (H51) for everyone
local buffResult
local function hasAny(unit, names)
  for _, n in ipairs(names) do
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, unit, n, "HELPFUL")
    if a then return n end
  end
end
local MANA = { PRIEST = true, MAGE = true, WARLOCK = true, DRUID = true, PALADIN = true, SHAMAN = true, HUNTER = true }
local function buffCheck()
  local P = raid().prep
  if not P then return nil end
  if InCombatLockdown() then return { err = "Buffs can't be checked in a fight. Press Buff check after it." } end
  local R = roster()
  local res = { at = time(), missing = {}, ok = {}, n = #R.list }
  local function miss(what, who) res.missing[what] = res.missing[what] or {}; table.insert(res.missing[what], who) end
  for _, p in ipairs(R.list) do
    if safe(UnitExists, p.unit) and not safe(UnitIsDeadOrGhost, p.unit) then
      if not hasAny(p.unit, P.flask) then miss("Flask", p.name) end
      if not hasAny(p.unit, { P.food }) then miss("Food (Well Fed)", p.name) end
      for _, bf in ipairs(P.buffs) do
        if R.classes[bf.cls] and (not bf.mana or MANA[p.class]) and not hasAny(p.unit, bf.any) then miss(bf.name, p.name) end
      end
    end
  end
  buffResult = res
  return res
end
ns.RaidBuffCheck = buffCheck
local function buffLines(res)
  if not res then return { C_MUTED .. "Not checked yet. Press Buff check between pulls, with everyone close.|r" } end
  if res.err then return { C_RED .. res.err .. "|r" } end
  local out, keys = {}, {}
  for k in pairs(res.missing) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local w = res.missing[k]
    out[#out + 1] = ("%sMissing %s|r on %d: %s"):format(C_RED, k, #w, table.concat(w, ", "))
  end
  if #out == 0 then out[1] = C_OK .. ("All %d players have a flask, food and the raid buffs your classes give."):format(res.n) .. "|r" end
  out[#out + 1] = C_MUTED .. ("Checked %s. Players far away may show as missing.|r"):format(date("%H:%M", res.at))
  return out
end
ns.RaidBuffText = function()
  local res = buffResult or buffCheck()
  local o = { "Buff check:" }
  for _, s in ipairs(buffLines(res)) do o[#o + 1] = (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  return table.concat(o, "\n")
end

local function prepLines(L, role, b)
  local r = raid()
  local P = r.prep
  if not P then return end
  L[#L + 1] = head(("What to bring: %s"):format(ROLE_NAME[role] or role))
  L[#L + 1] = dash(P.use.all)
  L[#L + 1] = C_ROLE .. (ROLE_NAME[role] or role) .. ":|r\n" .. dash(P.use[ROLE_USE[role] or "melee"] or {})
  L[#L + 1] = "Food: " .. P.foodNames .. "."
  local fl = {}
  for _, f in ipairs(r.flasks) do
    local c = safe(C_Item.GetItemCount, f[1]) or 0
    fl[#fl + 1] = ("%s%d|r x %s"):format(c > 0 and C_OK or C_RED, c, f[2])
  end
  L[#L + 1] = head("In your bags")
  L[#L + 1] = table.concat(fl, "\n")
  local pots = b and paperPots(b)
  if pots then L[#L + 1] = pots end
  L[#L + 1] = C_MUTED .. "Sources: wowforeverprogress.com raid preparation (Natural flasks); umbralmarket.com raid-night baskets (built from Classic guides); your combat logs (what your raiders used).|r"
end

-- raid strength (D-270): what your comp brings and what it lacks, from the roster + your logs + gear checks
local function strengthLines(L, R)
  local P = raid().prep
  L[#L + 1] = head("Raid strength")
  local o = {}
  o[#o + 1] = ("%sTanks %d, healers %d, damage %d|r (your kills used 2 / 2 / 6)."):format((#R.tanks >= 2 and #R.healers >= 2) and C_OK or C_RED, #R.tanks, #R.healers, #R.dps)
  if P then
    local have, lack = {}, {}
    for _, bf in ipairs(P.buffs) do if R.classes[bf.cls] then have[#have + 1] = bf.name else lack[#lack + 1] = ("%s (no %s)"):format(bf.name, bf.cls:sub(1, 1) .. bf.cls:sub(2):lower()) end end
    o[#o + 1] = C_OK .. "Raid buffs you bring:|r " .. (#have > 0 and table.concat(have, ", ") or "none")
    if #lack > 0 then o[#o + 1] = C_RED .. "Missing:|r " .. table.concat(lack, ", ") end
  end
  local kit = (ns.RaidLab and ns.RaidLab.kit) or {}
  local jobs = {}
  for _, p in ipairs(R.list) do
    for _, j in ipairs(kit[p.name] or kit[p.name:match("^[^-]+") or ""] or {}) do jobs[j] = (jobs[j] or 0) + 1 end
  end
  local js = {}
  for _, j in ipairs({ "poison", "disease", "curse", "magic", "cc", "interrupt", "bres", "burst" }) do
    js[#js + 1] = ("%s%s %d|r"):format((jobs[j] or 0) > 0 and C_OK or C_RED, JOB[j], jobs[j] or 0)
  end
  o[#o + 1] = "Utility (seen in your logs): " .. table.concat(js, ", ")
  local med, n = ns.RaidGear and ns.RaidGear.Median(), 0
  for _, p in ipairs(R.list) do if ns.RaidGear and ns.RaidGear.Get(p.name) then n = n + 1 end end
  o[#o + 1] = med and ("Gear: item level %.1f (median of %d checked; all level-60 characters average 59.5)."):format(med, n)
    or C_MUTED .. "Gear: no gear check yet (Raid Reports > Gear check, in the raid).|r"
  -- last raid night: flasks and the damage dealers against their spec's public median (Raid Lab, D-268 / D-270)
  local night = ns.RaidLab and ns.RaidLab.nights and ns.RaidLab.nights[1]
  if night and night.players then
    local fl, cnt, sum, nb = 0, 0, 0, 0
    for _, x in ipairs(night.players) do
      cnt = cnt + 1
      if x.flask then fl = fl + 1 end
      if x.role == "dps" and x.bench then sum = sum + x.bench; nb = nb + 1 end
    end
    o[#o + 1] = ("%s: %s%d of %d had a flask|r%s."):format(night.label, fl * 2 >= cnt and C_OK or C_RED, fl, cnt,
      nb > 0 and ("; damage dealers at %d%% of their spec's public median"):format(math.floor(sum / nb + 0.5)) or "")
  end
  L[#L + 1] = table.concat(o, "\n")
end

local function leadBoss(L, b, R, noJobs)
  local out = {}
  for _, x in ipairs(compCheck(b, R)) do out[#out + 1] = (x.ok == nil and "|cff9e9ea8?|r " or x.ok and C_OK .. "OK|r " or C_RED .. "Fix|r ") .. x.text end -- nil = no verdict (D-336)
  L[#L + 1] = table.concat(out, "\n")
  if not noJobs then L[#L + 1] = C_LEAD .. "Who does what:|r\n" .. dash(assignText(b, R)) end
  local hs = {}
  for _, p in ipairs(R.healers) do hs[#hs + 1] = p.name end
  if #hs > 0 then
    local cds = {}
    local plan, ranked = cdPlan(schedule(b, "healer", true), hs, b.key)
    for _, e in ipairs(plan) do
      if #cds < 5 then cds[#cds + 1] = ("%s %s: %s%s"):format(clock(e.at), e.name, e.cd, e.dmg10 and (" (your pulls: %d raid damage a second there)"):format(e.dmg10) or "") end
    end
    if #cds > 0 then L[#L + 1] = C_LEAD .. "Healer cooldowns (also on the fight card)" .. (ranked and ", on the hardest measured moments" or "") .. "; each healer at most every 2 min (assumed):|r\n" .. dash(cds) end
  end
end

local function renderBoss(L, b)
  local role, why = ns.RaidRole()
  local lead = ns.RaidIsLead()
  local c = RG.cues()[b.key] or {}
  local s = lab(b.key)
  if tab == "overview" then
    if b.short then L[#L + 1] = b.short end
    local rl = (b.roles or {})[role]
    if rl and #rl > 0 then
      L[#L + 1] = head(("Your job: %s (%s)"):format(ROLE_NAME[role], why))
      L[#L + 1] = dash(rl)
      local f = formRole()
      local extra = f == "bear" and c.bear or f == "cat" and c.cat or (role == "tank" and c.bear) or (role == "melee" and c.cat)
      if extra and #extra > 0 then L[#L + 1] = dash(extra) end
    end
    if role == "tank" and S.Get("raidDefCues") then -- D-286
      local dl, swap = defPlanLines(b, 8)
      if dl then
        L[#L + 1] = head("Your defensives: when to press them")
        L[#L + 1] = C_MUTED .. "Planned on the hits that hurt most, each a full cooldown apart" .. swap .. ". The timer bars call each one.|r"
        L[#L + 1] = dash(dl)
      end
    end
    if b.kills then L[#L + 1] = head("What kills people"); L[#L + 1] = C_RED .. b.kills .. "|r" end
    if b.plan and #b.plan > 0 then
      L[#L + 1] = head("How to kill it (whole raid)")
      local steps = {}
      for i, st in ipairs(b.plan) do steps[#steps + 1] = ("%d. %s"):format(i, st) end
      L[#L + 1] = table.concat(steps, "\n")
    end
    local pots = paperPots(b)
    if pots then L[#L + 1] = head("Bring for this boss"); L[#L + 1] = pots end
    if s then
      L[#L + 1] = head("Your progress")
      L[#L + 1] = ("%d pulls, %d kill(s)%s%s.\n%s"):format(s.pulls, s.kills, s.best and (", best wipe " .. math.floor(s.best + 0.5) .. "%") or "",
        s.killT and (", fastest kill " .. clock(s.killT)) or "", table.concat(s.trend or {}, " > "))
      if s.improve and s.improve[1] then L[#L + 1] = C_ROLE .. "Fix first:|r " .. s.improve[1] end
    end
  elseif tab == "abilities" then
    local list = abilitiesOf(b, role)
    if #list == 0 then
      L[#L + 1] = C_MUTED .. "No measured abilities yet: your logs have no pulls of this boss. Type /combatlog before the next pull.|r"
    else
      L[#L + 1] = C_MUTED .. ("Yours first (%s), most dangerous first; greyed = not your role. Edge: red = deadly, yellow = hurts, blue = light.|r"):format(ROLE_NAME[role])
      L[#L + 1] = { cards = list }
      if b.abilities and not b.timers and not b.cycle then
        L[#L + 1] = C_MUTED .. "From the raid guides (checked against each other); your logs have no pulls yet, so no times. Type /combatlog before the first pull.|r"
      end
      if b.cycle and b.cycle.syncTip then L[#L + 1] = C_MUTED .. b.cycle.syncTip .. "|r" end
      local hl = hitsFor(b.key) -- D-364: every measured hit, melee and adds included, biggest on the tanks first
      if #hl > 0 then
        L[#L + 1] = head("How hard it hits: the tank math")
        L[#L + 1] = C_MUTED .. "From your logs, every pull of this boss. A hit is what landed after armor, absorbs and resists. Compare tanks on the same hit; physical hits shrink with armor, magic ones need a magic defensive or a heal ahead.|r"
        local tk, ot = {}, {}
        for _, h in ipairs(hl) do
          if h.tank and h.tank.n > 0 and h.tank.n * 2 >= h.n then tk[#tk + 1] = h else ot[#ot + 1] = h end
        end
        table.sort(tk, function(x, y) return (x.tank.max or 0) > (y.tank.max or 0) end)
        local function block(list)
          local o = {}
          for _, h in ipairs(list) do
            o[#o + 1] = ("%s%s|r (%s%s, %d hits)\n%s"):format(C_ROLE, h.name, h.src, h.dot and ", ticks" or "", h.n, hitLine(h))
          end
          return table.concat(o, "\n\n")
        end
        if #tk > 0 then L[#L + 1] = C_LEAD .. "Mostly on the tanks|r\n" .. block(tk) end
        if #ot > 0 then L[#L + 1] = C_LEAD .. "On the raid|r\n" .. block(ot) end
      end
    end
  elseif tab == "timeline" then
    local tl = timelineText(b, role, lead)
    L[#L + 1] = head(("Timeline for you (%s)"):format(ROLE_NAME[role]))
    L[#L + 1] = #tl > 0 and table.concat(tl, "\n") or "No timed abilities for your role."
    L[#L + 1] = C_MUTED .. "Times are from the pull. \"estimated\" = it moves a few seconds; \"it drifts\" = after that time the bar shows a window, not an exact second.|r"
  elseif tab == "map" then
    local r = raid()
    local plan = planFor(b.key) -- D-365
    if #mapFloors() == 0 and plan then
      L[#L + 1] = { map = b.key }
      local rp = plan.replay
      if rp then -- D-366
        L[#L + 1] = ("Walkthrough: your fastest kill (%s, %s) replayed on the room, every raider as their class icon where they really stood (you in a gold frame). "
          .. "Replay: press Play, captions show each boss cast and what your role does; \"My role only\" dims the rest; red = someone died there. "
          .. "Steps: the fight as slides (the pull, each dangerous ability, the kill); Next glides the raid there, \"Play this step\" shows the real movement."):format(clock(rp.dur), (rp.when or ""):match("^(%d+/%d+)") or "")
      else
        L[#L + 1] = ("Room plan from your combat logs: where your raid stood in %d pulls (lighter = stood there more). North is up. "
          .. "Icons = where each role usually stood; gold = where the boss starts; red dots = the latest deaths."):format(plan.pulls)
      end
      local sp = {}
      for _, rr in ipairs(PLAN_ROLE) do local s = plan.spots and plan.spots[rr.k]; if s then sp[#sp + 1] = ("%s spread about %d yd"):format(rr.t, s.yd) end end
      if #sp > 0 then L[#L + 1] = C_MUTED .. table.concat(sp, " · ") .. ". The game has no map picture for this raid (map id 0 in the logs), so the room is drawn from positions.|r" end
    elseif #mapFloors() == 0 then
      L[#L + 1] = ("No map yet. Go into %s once: the addon saves its floor maps when you get there (or when you target anything inside). "
        .. "After that the map shows here from anywhere."):format(r.name)
    else
      local spots = ns.db and ns.db.bossSpot or {}
      local probe = ns.db and ns.db.raidMapProbe
      L[#L + 1] = { map = b.key }
      if spots[b.key] then
        L[#L + 1] = C_ROLE .. "Gold diamond|r = where you pulled " .. b.name .. ". Numbers = the boss order on the left."
      elseif probe and probe.pos == false then
        L[#L + 1] = C_MUTED .. "The game gives no position inside this raid, so bosses can't be marked. The map itself still shows.|r"
      else
        L[#L + 1] = C_MUTED .. b.name .. " gets its mark on the map at your next pull.|r"
      end
      local miss = {}
      for _, o in ipairs(r.bosses) do if not spots[o.key] then miss[#miss + 1] = o.name end end
      if #miss > 0 and #miss < #r.bosses then L[#L + 1] = C_MUTED .. "Not marked yet: " .. table.concat(miss, ", ") .. "|r" end
    end

  elseif tab == "lead" then
    -- D-284 (user 2026-12-17: "more dummy level, kind of a runbook"): six blocks, always in this order (DESIGN.md section 8)
    local k = b.lead
    local R = roster()
    if not lead then L[#L + 1] = C_MUTED .. "You are not the raid leader: this is what the leader says and checks.|r" end
    if k and k.win then
      L[#L + 1] = head("Win in one line")
      L[#L + 1] = "|cffebebeb" .. k.win .. "|r"
    end
    if k and k.say then
      L[#L + 1] = head("Say before the pull")
      L[#L + 1] = C_MUTED .. "Read this aloud, word for word. About 30 seconds.|r\n\"" .. table.concat(k.say, "\n") .. "\""
    end
    if k and k.check then
      local o = {}
      for _, s in ipairs(k.check) do o[#o + 1] = "[ ] " .. s end
      L[#L + 1] = head("Check before the pull")
      L[#L + 1] = table.concat(o, "\n")
    end
    if k and k.jobs then
      L[#L + 1] = head("Hand out jobs")
      L[#L + 1] = dash(assignText(b, R))
    end
    if k and k.calls then
      local o = {}
      for _, c in ipairs(k.calls) do
        o[#o + 1] = ("%s%s:|r say \"%s\"\n%sYou see %s. Why: %s.|r"):format(C_ROLE, c[1], c[3], C_MUTED, c[2], c[4])
      end
      L[#L + 1] = head("During the fight")
      L[#L + 1] = table.concat(o, "\n")
    end
    if k and k.deaths then
      local o = {}
      for _, d in ipairs(k.deaths) do
        o[#o + 1] = ("%s%s|r\nSay \"%s\". Fix next pull: %s."):format(C_RED, d[1], d[2], d[3])
      end
      L[#L + 1] = head("If people die")
      L[#L + 1] = table.concat(o, "\n")
    end
    L[#L + 1] = head(SHUT .. "Comp check for " .. b.name)
    leadBoss(L, b, R, true)
    local any = false
    for _, r in ipairs({ "tank", "healer", "melee", "ranged" }) do
      if r ~= role and b.roles and b.roles[r] and #b.roles[r] > 0 then
        if not any then L[#L + 1] = head(SHUT .. "Other roles' jobs"); any = true end
        L[#L + 1] = ("%s%s:|r\n%s"):format(C_ROLE, ROLE_NAME[r], dash(b.roles[r]))
      end
    end
    L[#L + 1] = head(SHUT .. "Target key order")
    L[#L + 1] = table.concat((targetsFor(b)), " > ")
      .. (b.unconfirmed and ("\n" .. C_MUTED .. "Real names unconfirmed. Fix them with \"/wraid bd targets " .. b.key .. " name1, name2\"|r") or "")
    if b.note then L[#L + 1] = C_MUTED .. b.note .. "|r" end
    pullsSection(L, b)
    if not s and (ns.RaidReviewCount and ns.RaidReviewCount(b.key) or 0) == 0 then
      L[#L + 1] = head("Your pulls"); L[#L + 1] = "No pulls of this boss in your logs yet. Type /combatlog before the next pull."
    end
  end
end

local function renderLead(L)
  local r = raid()
  local R = roster()
  L[#L + 1] = head("Roster")
  L[#L + 1] = ("Tanks (%d): %s\nHealers (%d): %s\nDamage (%d): %s"):format(#R.tanks, names(R.tanks), #R.healers, names(R.healers), #R.dps, names(R.dps))
  strengthLines(L, R)
  L[#L + 1] = head("Buff check")
  L[#L + 1] = table.concat(buffLines(buffResult), "\n")
  L[#L + 1] = head("Strategy for tonight (from your logs)")
  local order = {}
  for _, b in ipairs(r.bosses) do
    local s = lab(b.key)
    if s then order[#order + 1] = { b = b, s = s, rate = s.kills / math.max(1, s.pulls) } end
  end
  table.sort(order, function(x, y) return x.rate > y.rate end)
  local o = {}
  for _, x in ipairs(order) do
    o[#o + 1] = ("- %s: %d kill(s) in %d pulls%s. Fix first: %s"):format(x.b.name, x.s.kills, x.s.pulls,
      x.s.best and (", best wipe " .. math.floor(x.s.best + 0.5) .. "%") or "", (x.s.improve or {})[1] or "-")
  end
  L[#L + 1] = #o > 0 and ("Easiest first (kills per pull in your logs):\n" .. table.concat(o, "\n"))
    or "No Raid Lab results yet: after a raid with /combatlog on, run tools\\raidlab\\raid-review.ps1."
  for _, b in ipairs(r.bosses) do
    L[#L + 1] = head(SHUT .. b.name .. ": comp check" .. (b.wing == "locked" and " (prison wing)" or ""))
    leadBoss(L, b, R)
  end
end

local function renderPrep(L)
  L[#L + 1] = head("Buff check (your raid now)")
  L[#L + 1] = table.concat(buffLines(buffResult), "\n")
  local role = ns.RaidRole()
  prepLines(L, role, nil)
  local P = raid().prep
  if P then
    for _, r in ipairs({ "tank", "healer", "melee", "ranged" }) do
      if r ~= role then L[#L + 1] = C_ROLE .. ROLE_NAME[r] .. ":|r\n" .. dash(P.use[r] or {}) end
    end
  end
end

-- page header (D-279): avatar, title, a grey line, and chips (short facts in small plates) instead of one grey meta line
local function initials(name)
  local w = {}
  for word in tostring(name or "?"):gmatch("[%a']+") do
    local l = word:lower()
    if l ~= "the" and l ~= "of" then w[#w + 1] = word end
  end
  if #w >= 2 then return (w[1]:sub(1, 1) .. w[2]:sub(1, 1)):upper() end
  return (w[1] or "?"):sub(1, 2)
end
local function bossIndex(key)
  for i, b in ipairs(raid().bosses) do if b.key == key then return i end end
end
local function wingOf(r, key)
  for _, w in ipairs(r.wings or {}) do if w.key == key then return w end end
end
local function killedThisWeek(key)
  local k = key and ns.db and ns.db.raidKills and ns.db.raidKills[key]
  return k and (time() - k) < 7 * 86400 and k or nil
end
local function setAvatar(av, pic, ini, npc) return ns.Style.SetAvatar(av, pic, ini, npc) end
-- a boss's creature ID for its 3D headshot (D-280): the data's `npc`, else what the game learnt when you targeted it
local function npcOf(key)
  if ej.testNpc then return ej.testNpc end -- /wraid bd headtest
  local b = key and ns.RaidBossByKey(key)
  return (b and b.npc) or (key and ns.db and ns.db.bossNpc and ns.db.bossNpc[key]) or nil
end
local function setHeader(title, sub, chips, pic, ini, npc)
  local h = win.head
  local w = setAvatar(h.av, pic, ini, npc)
  h.title:ClearAllPoints()
  h.title:SetPoint("TOPLEFT", h, "TOPLEFT", w + 16, -6)
  h.title:SetText(title)
  h.sub:SetText(sub or "")
  local x = w + 16
  for i, c in ipairs(chips or {}) do
    local ch = h.chips[i]
    if not ch then ch = ns.Style.Chip(h); h.chips[i] = ch end
    ns.Style.SetChip(ch, c[1], c[2])
    ch:ClearAllPoints()
    ch:SetPoint("TOPLEFT", h, "TOPLEFT", x, -46)
    ch:Show()
    x = x + ch:GetWidth() + 6
  end
  for i = #(chips or {}) + 1, #h.chips do h.chips[i]:Hide() end
end

local GOOD, BAD = { 0.38, 0.88, 0.38 }, { 1, 0.42, 0.36 }
-- the reading pane starts under the tabs on a boss page, lower again while the practice-pull row is open (style v2: the
-- row sits under the tabs instead of floating in its own box)
local function placeScroll()
  if not (win and scroll) then return end
  local isBoss = selected and ns.RaidBossByKey(selected) ~= nil
  local top = -168
  if isBoss then top = (win.test and win.test:IsShown()) and -256 or -200 end
  scroll:ClearAllPoints()
  scroll:SetPoint("TOPLEFT", win, "TOPLEFT", PANE_X, top)
  scroll:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -28, 14)
end
-- Help page (D-358): read me, commands, settings, version and updates, all in one place
local function renderHelp(L)
  local status, behind = "v" .. ns.VERSION, false
  if ns.Version then status, behind = ns.Version.Status() end
  L[#L + 1] = head("Version")
  L[#L + 1] = (behind and C_RED or C_OK) .. status .. "|r\n"
    .. "- Update or reinstall: double-click Install-WoWA-Raid.cmd again, then restart WoW.\n"
    .. "- Get the installer: " .. (ns.Version and ns.Version.HOME or "the WoWA Raid release page") .. "\n"
    .. C_MUTED .. "WoWA Raid has no internet. It learns about a newer version from guildmates who run it.|r"
  L[#L + 1] = head("What WoWA Raid does")
  L[#L + 1] = "- Raid Journal: every boss, with what your role does, abilities, timeline, map and lead calls.\n"
    .. "- Fight display: timer bars and the NEXT box in a boss fight; a card with the boss and your job.\n"
    .. "- Raid helper: group buffs, Rebirth by priority, taunt.\n"
    .. "- Raid assignments: the raid lead sends who does what; you get a card with your part.\n"
    .. "- Raid Reports and the fight review after each pull."
  L[#L + 1] = head("Commands")
  L[#L + 1] = "- /wraid: this Raid Journal (also the minimap button)\n"
    .. "- /wraid setup: every setting (also Ctrl-click the minimap button, or Setup at the top)\n"
    .. "- /wraid assign: raid assignments (Assignments at the top)\n"
    .. "- /wraid assign card: your own assignments card\n"
    .. "- /wraid bd and /wraid raid: boss cards, sync, keys, practice pulls\n"
    .. "- /wraid comms: the raid message test\n"
    .. "- /wraid guild: which guilds may use WoWA Raid\n"
    .. "- /wraid help: every command in chat"
  L[#L + 1] = head("Settings")
  L[#L + 1] = "- Open Setup at the top of this window. Your role, raid lead mode, bars, scale, windows and the minimap button live there.\n"
    .. "- Lock windows in Setup > Windows so nothing moves by accident."
  L[#L + 1] = head(SHUT .. "Raid assignments: how they work")
  L[#L + 1] = "- Assignments are per boss: one text for each. The raid lead opens Assignments, picks the boss, presses Example from logs (or Fill from group), checks the spots and presses Send to group.\n"
    .. "- Try it alone first: Test mode (top right of Raid assignments) sends only to you.\n"
    .. "- You get a card with your lines and an Accept button. The lead sees who accepted.\n"
    .. "- In a fight, or when the game blocks addon messages, the lead copies the text to Discord: paste it in Assignments and press Use these."
  L[#L + 1] = head(SHUT .. "Who can use it")
  L[#L + 1] = "- Only members of the guilds the raid lead listed. Anyone else sees one line in chat and nothing else. Type /wraid guild to see the list."
end

local function renderGuide(keepScroll)
  local r = raid()
  if not win or not r then return end
  win:SetScale(uiScale() / 1.35) -- D-279: follows the raid size slider; 1.0 by default
  if win.ver then
    local n = ns.Version and ns.Version.Newest()
    win.ver.text:SetText(n and ("v%s · update %s available"):format(ns.VERSION, n.ver) or ("v" .. ns.VERSION))
    if n then win.ver.text:SetTextColor(1, 0.3, 0.25) else win.ver.text:SetTextColor(0.62, 0.62, 0.66) end
  end
  local L = {}
  local isBoss = selected and ns.RaidBossByKey(selected) ~= nil
  if selected == "lead" then
    renderLead(L)
    local R = roster()
    setHeader("Raid lead", raidLabel(r) .. (R.inRaid and "" or " - not in a raid: showing your party"),
      { { ("%d players"):format(#R.list) }, { ("%d tanks"):format(#R.tanks) }, { ("%d healers"):format(#R.healers) }, { ("%d damage"):format(#R.dps) } },
      nil, "RL")
  elseif selected == "help" then
    renderHelp(L)
    local behind = ns.Version and ns.Version.Newest()
    setHeader("Help", "WoWA Raid - read me, commands, settings and updates",
      { { "v" .. ns.VERSION }, behind and { "Update: " .. behind.ver, BAD } or { "No newer version seen", GOOD } }, nil, "HE")
  elseif selected == "prep" then
    renderPrep(L)
    setHeader("Raid prep", raidLabel(r) .. " - buff check and what to bring", nil, nil, "RP")
  elseif isBoss then
    local b = ns.RaidBossByKey(selected)
    renderBoss(L, b)
    local s = lab(b.key)
    local chips = { { ("%d tank%s"):format(b.tanks or 1, (b.tanks or 1) > 1 and "s" or "") } }
    if b.enrage then chips[#chips + 1] = { (b.enrageSeen and "Berserk " .. clock(b.enrage) .. " in " .. b.enrageSeen) or ("Enrage " .. clock(b.enrage)) } end -- D-322
    if b.shard then chips[#chips + 1] = { "Drops a Brooch shard" } end
    local k = killedThisWeek(b.key)
    if k then chips[#chips + 1] = { "Killed " .. date("%a %H:%M", k), GOOD }
    elseif s and s.best then chips[#chips + 1] = { ("Best wipe %d%%"):format(math.floor(s.best + 0.5)), BAD } end
    if s and s.killT then chips[#chips + 1] = { "Fastest kill " .. clock(s.killT) } end
    local wg = wingOf(r, b.wing)
    setHeader(b.name, ("Boss %d - %s"):format(bossIndex(b.key) or 0, wg and wg.name or b.wing or ""), chips, ej.portraits[b.key], initials(b.name), npcOf(b.key))
  else
    L[#L + 1] = r.intro and bullets(r.intro, ". ") or nil
    local role, why = ns.RaidRole()
    L[#L + 1] = head("You")
    L[#L + 1] = ("Role: %s (%s)%s. Change it in Setup > Raid guide."):format(ROLE_NAME[role], why, ns.RaidIsLead() and " + raid lead" or "")
    local have, n = {}, 0
    if r.brooch then
      L[#L + 1] = head("Brooch of the Wardens (opens the prison wing)")
      L[#L + 1] = bullets(r.brooch, " > ")
      have = ns.RaidBagNames(r.shardNames)
      for _, sn in ipairs(r.shardNames) do if have[sn] then n = n + 1 end end
      L[#L + 1] = ("Shards in your bags: %s%d / %d|r"):format(n == #r.shardNames and C_OK or C_RED, n, #r.shardNames)
    end
    L[#L + 1] = head(SHUT .. "Tips: the journal and the fight display")
    L[#L + 1] = "- Pick a boss on the left. Its page has 5 tabs: Overview, Abilities, Timeline, Map, Lead & pulls.\n"
      .. "- Practice pull (top right of a boss page) shows the fight display as in a real pull.\n"
      .. "- In a fight, the NEXT box says what comes next; bars count down (red = under 5 s).\n"
      .. (r.homeTips and ("- " .. table.concat(r.homeTips, "\n- ") .. "\n") -- D-320: the raid data's own tips
        or "- No timer bars here until your logs measure the fights: the boss card and the Lead tab still work.\n")
      .. "- After the raid: Raid Report.cmd reads your combat log (type /combatlog before the first pull)."
    L[#L + 1] = head(SHUT .. "Sources")
    L[#L + 1] = C_MUTED .. r.source .. (ns.RaidLab and ("\nRaid Lab: " .. ns.RaidLab.generated .. ", " .. ns.RaidLab.pulls .. " pulls") or "") .. "|r"
    local kills = 0
    for _, b in ipairs(r.bosses) do if killedThisWeek(b.key) then kills = kills + 1 end end
    local chips = { { ("%d bosses"):format(#r.bosses) }, { ("%d / %d killed this week"):format(kills, #r.bosses), kills > 0 and GOOD or nil } }
    if r.shardNames then chips[#chips + 1] = { ("Shards %d / %d"):format(n, #r.shardNames), n == #r.shardNames and GOOD or nil } end
    setHeader(raidLabel(r), r.sub or "", chips, r.gameJournal and ej.button or nil, initials(r.name))
  end
  -- top bar: the raid's own pages; tabs only on boss pages, so the page starts higher elsewhere
  for _, p in ipairs(win.pages) do ns.Style.SetSelected(p, (p.key == "home" and selected == nil) or p.key == selected) end
  local ti = 1
  for i, t in ipairs(win.tabs) do
    t:SetShown(isBoss)
    if t.key == tab then ti = i end
  end
  PanelTemplates_SetTab(win, ti) -- H22: the chosen tab gets the white text
  ns.Style.SelectTab(win.tabs, ti) -- style v2: gold line under the chosen tab, as on the main panel
  win.practiceBtn:SetShown(isBoss)
  if not isBoss then win.test:Hide() end
  placeScroll()
  local keep = keepScroll and scroll:GetVerticalScroll() or 0
  layout(L)
  scroll:SetVerticalScroll(math.min(keep, scroll:GetVerticalScrollRange() or 0))
  -- the boss list
  local kills = 0
  for _, btn in ipairs(list) do
    local on = btn.key == selected
    btn.sel:SetShown(on)
    btn.plate:SetColorTexture(1, 1, 1, on and 0.08 or 0.035)
    btn.name:SetTextColor(1, 1, 1, btn.grey and 0.75 or 1)
    local k = killedThisWeek(btn.key)
    if k then kills = kills + 1 end
    local s = lab(btn.key)
    if k then btn.status:SetText(C_OK .. "Killed this week|r")
    elseif s and s.kills and s.kills > 0 then btn.status:SetText(("%d kill(s) in %d pulls"):format(s.kills, s.pulls))
    elseif s and s.best then btn.status:SetText(("Best wipe %d%% · %d pulls"):format(math.floor(s.best + 0.5), s.pulls))
    else btn.status:SetText("Not pulled yet") end
    local w = setAvatar(btn.av, ej.portraits[btn.key], initials(btn.label), npcOf(btn.key))
    btn.name:ClearAllPoints()
    btn.name:SetPoint("TOPLEFT", btn.av, "TOPLEFT", w + 10, -4)
  end
  win.count:SetText(("%d / %d killed this week"):format(kills, #list))
  if win.copy then win.copy:SetShown(isBoss or selected == "prep" or selected == "lead") end
  if win.chat then local cb = isBoss and ns.RaidBossByKey(selected); win.chat:SetShown(cb and cb.chat ~= nil or false) end
  if win.check then win.check:SetShown(selected == "prep" or selected == "lead") end
end
-- D-320: redraw once 0.1 s after the last call of a burst (a 20-player gear check called it 20 times), and say it when a
-- page breaks (it was a silent pcall). The scroll position stays only when every call of the burst asked for it.
local keepAll
ns.RaidGuideRefresh = function(keep)
  if not (win and win:IsShown()) then return end
  if keepAll == nil then keepAll = keep and true or false else keepAll = keepAll and (keep and true or false) end
  ns.Debounce("Raid Journal redraw", 0.1, function()
    local k = keepAll
    keepAll = nil
    if win and win:IsShown() then renderGuide(k) end -- ns.Debounce prints an error
  end)
end

local function makeAvatar(parent, size, picW, picH, font) return ns.Style.Avatar(parent, size, picW, picH, font) end

-- boss list row (D-279, user: "hard to identify what is a boss"): number, avatar, name, status (killed / best wipe / not pulled)
local ROW_H = 52
local function bossRow(parent, y, b, idx, grey)
  local St = ns.Style
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(RAIL_W - 6, ROW_H)
  btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
  btn.plate = btn:CreateTexture(nil, "BACKGROUND")
  btn.plate:SetAllPoints(btn)
  btn.plate:SetColorTexture(1, 1, 1, 0.035)
  -- style v2 (mockup 2.1): the chosen boss sits in gold corner brackets (was a 3 px stripe); 2 px inside the row so the
  -- list's scroll frame does not cut them
  btn.sel = CreateFrame("Frame", nil, btn)
  btn.sel:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
  btn.sel:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
  St.Brackets(btn.sel, St.GOLD, 10, 0)
  btn.sel:Hide()
  btn:SetScript("OnEnter", function(self) self.plate:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.1) end)
  btn:SetScript("OnLeave", function(self) self.plate:SetColorTexture(1, 1, 1, self.sel:IsShown() and 0.08 or 0.035) end)
  btn.num = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  btn.num:SetPoint("LEFT", btn, "LEFT", 10, 0)
  btn.num:SetText(idx)
  btn.num:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  btn.av = makeAvatar(btn, 40, 64, 32, "GameFontNormal")
  btn.av:SetPoint("LEFT", btn, "LEFT", 26, 0)
  btn.name = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  btn.name:SetJustifyH("LEFT")
  btn.name:SetText(b.name)
  btn.status = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  btn.status:SetPoint("TOPLEFT", btn.name, "BOTTOMLEFT", 0, -5)
  btn.status:SetJustifyH("LEFT")
  btn.status:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  btn.key, btn.label, btn.grey = b.key, b.name, grey
  btn:SetScript("OnClick", function() selected = b.key; tab = "overview"; win.test:Hide(); renderGuide() end)
  list[#list + 1] = btn
  return btn
end

-- the boss list for the active raid, grouped by wing (labels from the raid's data); D-293: rebuilt when the raid changes
local listLabels = {}
local function buildList()
  local St = ns.Style
  local r = raid()
  for _, btn in ipairs(list) do btn:Hide() end
  for _, fs in ipairs(listLabels) do fs:Hide() end
  for i = #list, 1, -1 do list[i] = nil end
  for i = #listLabels, 1, -1 do listLabels[i] = nil end
  local y = 0
  local groups = r.wings or { { key = nil, name = "" } }
  for _, g in ipairs(groups) do
    local first = true
    for i, b in ipairs(r.bosses) do
      if g.key == nil or b.wing == g.key then
        if first and g.name ~= "" then
          first = false
          local fs = listChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
          fs:SetPoint("TOPLEFT", listChild, "TOPLEFT", 4, -(y + (y > 0 and 12 or 0)))
          fs:SetText(g.name:upper() .. (g.note and ("  " .. C_MUTED .. g.note .. "|r") or ""))
          fs:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
          listLabels[#listLabels + 1] = fs
          y = y + (y > 0 and 12 or 0) + 20
        end
        bossRow(listChild, y, b, i, g.locked)
        y = y + ROW_H + 4
      end
    end
  end
  listChild:SetHeight(y)
  listScroll:SetVerticalScroll(0)
  if win.SetTitle then win:SetTitle("Raid Journal - " .. raidLabel(r)) end
  if win.raidBtn then win.raidBtn:SetValue(raidLabel(r)) end
end
-- called by setRaid: a new raid means a new list, and a page of the old raid can't stay open
ns.RaidGuideRaidChanged = function()
  if not win then return end
  if selected and not (ns.RaidBossByKey(selected) and bossIndex(selected)) and selected ~= "lead" and selected ~= "prep" then selected = nil end
  buildList()
  if win:IsShown() then
    local ok, err = pcall(renderGuide)
    if not ok then ns.print("Raid Journal couldn't draw this page: " .. tostring(err)) end -- D-320: never silent
  end
end
-- show raid k in the journal, kept as your pick (D-293); the dropdown and /wraid bd raid use it
local function pickRaid(k)
  if win and win.test then win.test:Hide() end
  selected = nil
  setRaid(k, true)
end
-- /wraid bd raid: the next raid in order
local function nextRaid()
  local keys, cur0, at = raidKeys(), raid(), 1
  for i, k in ipairs(keys) do if ns.RaidData[k] == cur0 then at = i end end
  pickRaid(keys[at % #keys + 1])
end
-- the raid dropdown's list: every raid with its size, the shown one marked
local function raidItems()
  local out, cur0 = {}, raid()
  for _, k in ipairs(raidKeys()) do
    local r = ns.RaidData[k]
    if r then out[#out + 1] = { text = raidLabel(r), on = r == cur0, pick = function() pickRaid(k) end } end
  end
  return out
end

local function buildGuide()
  if win then return end
  local St = ns.Style
  local r = raid()
  win = CreateFrame("Frame", "WoWAssistantRaidGuide", UIParent, "PortraitFrameTemplate")
  ns.Style.SkinWindow(win) -- D-276
  win:SetSize(WIN_W, WIN_H)
  win:SetPoint("CENTER")
  win:SetFrameStrata("HIGH")
  if win.SetTitle then win:SetTitle("Raid Journal - " .. raidLabel(r)) end
  ns.MakeMovable(win, "raidguide")
  table.insert(UISpecialFrames, "WoWAssistantRaidGuide")
  -- the version, top right of the title bar (D-358): grey when no newer one is seen, red with the new number when it is;
  -- click = the Help page
  win.ver = CreateFrame("Button", nil, win)
  win.ver:SetPoint("TOPRIGHT", win, "TOPRIGHT", -32, -4)
  win.ver:SetSize(260, 18)
  win.ver:SetFrameLevel(win:GetFrameLevel() + 10)
  win.ver.text = win.ver:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.ver.text:SetAllPoints(win.ver)
  win.ver.text:SetJustifyH("RIGHT")
  win.ver:SetScript("OnClick", function() selected = "help"; win.test:Hide(); renderGuide() end)
  win.ver:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("WoWA Raid version")
    GameTooltip:AddLine(ns.Version and (ns.Version.Status()) or ("v" .. ns.VERSION), 1, 1, 1, true)
    GameTooltip:AddLine("Click: Help, commands and how to update.", 1, 0.82, 0, true)
    GameTooltip:Show()
  end)
  win.ver:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- top bar: the raid's own pages (D-279: they were rows in the boss list)
  win.pages = {}
  local px = 16
  for _, p in ipairs({ { "home", "Overview" }, { "prep", "Prep" }, { "lead", "Raid lead" }, { "review", "Reports" },
      { "assign", "Assignments" }, { "help", "Help" }, { "setup", "Setup" } }) do
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    ns.Style.SkinButton(b) -- D-276
    b:SetSize(#p[2] * 7 + 30, 24)
    b:SetPoint("TOPLEFT", win, "TOPLEFT", px, -40)
    b:SetText(p[2])
    b.key = p[1]
    b:SetScript("OnClick", function()
      if p[1] == "review" then if ns.RaidReviewOpen then ns.RaidReviewOpen() end return end
      if p[1] == "assign" then if ns.Assign then ns.Assign.Open() end return end
      if p[1] == "setup" then if ns.SettingsToggle then ns.SettingsToggle() end return end
      selected = p[1] ~= "home" and p[1] or nil
      win.test:Hide()
      renderGuide()
    end)
    px = px + b:GetWidth() + 6
    win.pages[#win.pages + 1] = b
  end
  -- which raid the journal shows: a dropdown of every raid with its size (user 2026-12-18; was a toggle, D-293)
  win.raidBtn = St.Dropdown(win, 240, "Raid", raidItems)
  win.raidBtn:SetPoint("TOPRIGHT", win, "TOPRIGHT", -24, -40)
  win.raidBtn:SetValue(raidLabel(r))
  win.raidBtn:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText("Choose a raid")
    GameTooltip:AddLine("Inside a raid the journal opens on that raid by itself.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  win.raidBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
  win.raidBtn:SetShown(#raidKeys() > 1)
  -- the reading pane: a faint lift on the charcoal window
  local pane = win:CreateTexture(nil, "BACKGROUND")
  pane:SetColorTexture(1, 1, 1, 0.03)
  pane:SetPoint("TOPLEFT", win, "TOPLEFT", PANE_X - 12, -76)
  pane:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 8)
  -- boss list: a header with the count, then the bosses grouped by wing (labels from the raid's data)
  local railHead = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  railHead:SetPoint("TOPLEFT", win, "TOPLEFT", 16, -84)
  railHead:SetText("BOSSES")
  railHead:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  win.count = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.count:SetPoint("TOPRIGHT", win, "TOPLEFT", RAIL_W + 8, -86)
  win.count:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  listScroll = CreateFrame("ScrollFrame", nil, win)
  listScroll:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -108)
  listScroll:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 14, 12)
  listScroll:SetWidth(RAIL_W)
  listScroll:EnableMouseWheel(true)
  listScroll:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * (ROW_H + 4))))
  end)
  listChild = CreateFrame("Frame", nil, listScroll)
  listChild:SetSize(RAIL_W, 1)
  listScroll:SetScrollChild(listChild)
  ns.Style.ScrollBar(listScroll, win) -- slim scroll bar (D-350)
  buildList()
  -- page header: avatar, title, grey line, chips; buttons on the right
  win.head = CreateFrame("Frame", nil, win)
  win.head:SetPoint("TOPLEFT", win, "TOPLEFT", PANE_X, -84)
  win.head:SetSize(PANE_W, 70)
  win.head.chips = {}
  win.head.av = makeAvatar(win.head, 64, 112, 56, "GameFontNormalLarge")
  win.head.av:SetPoint("TOPLEFT", win.head, "TOPLEFT", 0, 0)
  win.head.title = win.head:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  win.head.title:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  win.head.sub = win.head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.head.sub:SetPoint("TOPLEFT", win.head.title, "BOTTOMLEFT", 0, -5)
  win.head.sub:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  -- style v2 (mockup 2.1): the boss page tabs are real kit tabs (PanelTabButtonTemplate + SkinTab, H22 / H194), the
  -- chosen one with the gold line (St.SelectTab), as on the main panel; they were skinned buttons. The template collects
  -- them in win.Tabs; PanelTemplates_SetNumTabs lines each up after the one before.
  win.tabs = {}
  for i, t in ipairs(TABS) do
    local b = CreateFrame("Button", nil, win, "PanelTabButtonTemplate")
    ns.Style.SkinTab(b) -- D-276
    b:SetText(t[2])
    PanelTemplates_TabResize(b, 0)
    b:SetHeight(32) -- the plate inside it is 24 tall (SkinTab insets 4 top and bottom)
    if i == 1 then b:SetPoint("TOPLEFT", win, "TOPLEFT", PANE_X - 2, -162) end
    b.key = t[1]
    b:SetScript("OnClick", function() tab = t[1]; renderGuide() end)
    b:Hide()
    win.tabs[#win.tabs + 1] = b
  end
  PanelTemplates_SetNumTabs(win, #win.tabs)
  win.copy = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  ns.Style.SkinButton(win.copy) -- D-276
  win.copy:SetSize(120, 22)
  win.copy:SetPoint("TOPRIGHT", win, "TOPRIGHT", -24, -84)
  win.copy:SetText("Full plan")
  win.copy:SetScript("OnClick", function()
    local b = selected and ns.RaidBossByKey(selected)
    if b then ns.RaidCopyBox(b.name .. ": plan + who does what", planText(b, roster()))
    elseif selected == "prep" or selected == "lead" then ns.RaidCopyBox("Buff check", ns.RaidBuffText()) end
  end)
  win.copy:Hide()
  -- short raid chat text: one line for everyone, one per role (user 2026-12-22)
  win.chat = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  ns.Style.SkinButton(win.chat) -- D-276
  win.chat:SetSize(100, 22)
  win.chat:SetPoint("TOPRIGHT", win.copy, "TOPLEFT", -6, 0)
  win.chat:SetText("Raid chat")
  win.chat:SetScript("OnClick", function()
    local b = selected and ns.RaidBossByKey(selected)
    local t = b and RG.chatText(b)
    if t then ns.RaidCopyBox(b.name .. ": raid chat (one line each)", t) end
  end)
  win.chat:Hide()
  win.check = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  ns.Style.SkinButton(win.check) -- D-276
  win.check:SetSize(100, 22)
  win.check:SetPoint("TOPRIGHT", win.copy, "BOTTOMRIGHT", 0, -6)
  win.check:SetText("Buff check")
  win.check:SetScript("OnClick", function() buffCheck(); renderGuide(true) end)
  win.check:Hide()
  -- practice pull (D-272) behind one button on a boss page: a small panel with the role buttons opens under it
  win.practiceBtn = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  ns.Style.SkinButton(win.practiceBtn) -- D-276
  win.practiceBtn:SetSize(120, 22)
  win.practiceBtn:SetPoint("TOPRIGHT", win.copy, "BOTTOMRIGHT", 0, -6)
  win.practiceBtn:SetText("Practice pull")
  -- style v2 (mockup 2.1): the practice choices are a plain row of buttons under the tabs (no box of their own); the
  -- reading pane moves down while the row is open (placeScroll)
  win.test = CreateFrame("Frame", nil, win)
  win.test:SetSize(PANE_W, 40)
  win.test:SetPoint("TOPLEFT", win, "TOPLEFT", PANE_X, -200)
  win.test:SetScript("OnShow", placeScroll)
  win.test:SetScript("OnHide", placeScroll)
  win.practiceBtn:SetScript("OnClick", function() win.test:SetShown(not win.test:IsShown()) end)
  win.test.label = win.test:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  win.test.label:SetPoint("LEFT", win.test, "TOPLEFT", 0, -11)
  win.test.label:SetText("Practice pull as:")
  local prev = win.test.label
  win.test.lead = ns.RaidIsLead()
  local function go(role)
    local b = selected and ns.RaidBossByKey(selected)
    if not b then return end
    win.test:Hide()
    win:Hide()
    ns.RaidTestFight(b, role, win.test.lead)
  end
  for _, rr in ipairs({ "tank", "healer", "melee", "ranged" }) do
    local btn = CreateFrame("Button", nil, win.test, "UIPanelButtonTemplate")
    ns.Style.SkinButton(btn) -- D-276
    btn:SetSize(64, 22)
    btn:SetPoint("LEFT", prev, "RIGHT", 8, 0)
    btn:SetText(ROLE_NAME[rr])
    btn:SetScript("OnClick", function() go(rr) end)
    prev = btn
  end
  local lb = CreateFrame("Button", nil, win.test, "UIPanelButtonTemplate")
  ns.Style.SkinButton(lb) -- D-276
  lb:SetSize(70, 22)
  lb:SetPoint("LEFT", prev, "RIGHT", 16, 0)
  local function leadText() lb:SetText(win.test.lead and "Lead: on" or "Lead: off") end
  leadText()
  lb:SetScript("OnClick", function() win.test.lead = not win.test.lead; leadText() end)
  win.test.hint = win.test:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.test.hint:SetPoint("TOPLEFT", win.test, "TOPLEFT", 0, -26)
  win.test.hint:SetWidth(PANE_W)
  win.test.hint:SetJustifyH("LEFT")
  win.test.hint:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  win.test.hint:SetText("Shows the fight display as in a real pull. Target any mob to see the health bar.")
  win.test:Hide()
  scroll = CreateFrame("ScrollFrame", nil, win)
  scroll:SetPoint("TOPLEFT", win, "TOPLEFT", PANE_X, -168)
  scroll:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -28, 14)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 40)))
  end)
  inner = CreateFrame("Frame", nil, scroll)
  inner:SetSize(PANE_W, 1)
  scroll:SetScrollChild(inner)
  ns.Style.ScrollBar(scroll, win, 6) -- slim scroll bar (D-350)
end

function ns.RaidGuideOpen(key)
  if not raid() then return end
  if key then -- D-293: a boss of another raid opens that raid
    for _, kr in ipairs(eachRaid()) do
      for _, b in ipairs(kr[2].bosses) do if b.key == key then setRaid(kr[1]) end end
    end
  elseif not win then
    inRaidZone() -- first open inside a raid: that raid
  end
  buildGuide()
  local ok0, err0 = pcall(ejLoad)
  if not ok0 then ns.print("Raid Journal: couldn't read the game's journal: " .. tostring(err0)) end
  win:SetScale(uiScale() / 1.35) -- D-279: the journal is 1.0 at the default raid size (was 1.35)
  if key ~= selected then tab = "overview" end
  selected = key
  win:Show()
  local ok, err = pcall(renderGuide)
  if not ok then ns.print("Raid Journal couldn't draw this page: " .. tostring(err)) end
end
function ns.RaidGuideToggle()
  if win and win:IsShown() then win:Hide() else ns.RaidGuideOpen() end
end

if ns.API.AddMinimapButton then
  ns.API.AddMinimapButton({
    key = "raidjournal", title = "WoWA Raid: Raid Journal", angle = 200,
    icon = function()
      local img = ns.db and ns.db.bdButtonImage
      if img then return img end
      return safe(C_Spell.GetSpellTexture, 1302623)
    end,
    lines = { "Left-click: Raid Journal (your job, raid lead, timeline, your pulls)",
      "Right-click: the boss card (target a boss first)", "Shift-click: Raid Reports (every raid night, per boss)",
      "Ctrl-click: WoWA Raid setup" },
    onClick = function(mouse)
      if IsShiftKeyDown() and ns.RaidReportsToggle then ns.RaidReportsToggle(); return end
      if IsControlKeyDown() and ns.SettingsToggle then ns.SettingsToggle(); return end -- D-351 (IsControlKeyDown: H231)
      if mouse == "RightButton" then
        local b = findBoss(plain(safe(UnitName, "target"))) or RG.cur()
        if b and not InCombatLockdown() then showCard(b, true) else ns.RaidGuideOpen(b and b.key) end
        return
      end
      ns.RaidGuideToggle()
    end,
  })
end


RG.buffCheck, RG.ejLoad, RG.nextRaid, RG.ej = buffCheck, ejLoad, nextRaid, ej
function RG.selected() return selected end

-- redraw the open journal (the version check calls this when a newer version is seen, D-358)
function ns.RaidJournalRefresh()
  if win and win:IsShown() then renderGuide(true) end
end
