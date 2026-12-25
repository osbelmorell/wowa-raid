-- WoW Assistant: raid lead tools (split out of RaidGuide.lua, D-320): your raid's roster against each boss's needs and
-- your kill comp, assignments with names, and the copy box. APIs: UnitGroupRolesAssigned, GetRaidRosterInfo, IsInRaid,
-- GetNumGroupMembers (H160), UnitClass (B22), EditBox SetMultiLine / HighlightText (H184, H121).
local ADDON_NAME, ns = ...
local RG = ns.RG
local safe, plain, isSecret, clock = RG.safe, RG.plain, RG.isSecret, RG.clock
local raid, lab, addScaled = RG.raid, RG.lab, RG.addScaled

---------------------------------------------------------------------------
-- 6 raid lead: roster, comp against each boss, assignments with names, copy box
---------------------------------------------------------------------------
local rosterCache
local function roster()
  if InCombatLockdown() and rosterCache then return rosterCache end
  local R = { list = {}, tanks = {}, healers = {}, dps = {}, classes = {}, inRaid = safe(IsInRaid) == true }
  local function addOne(unit, name, cls, rosterRole)
    name = plain(name); cls = plain(cls)
    if not name then return end
    local r = plain(safe(UnitGroupRolesAssigned, unit)) or "NONE"
    local role = (rosterRole == "MAINTANK" or r == "TANK") and "tank" or r == "HEALER" and "healer" or "dps"
    local p = { unit = unit, name = name, class = cls or "?", role = role, assigned = r, main = rosterRole }
    R.list[#R.list + 1] = p
    if role == "tank" then R.tanks[#R.tanks + 1] = p elseif role == "healer" then R.healers[#R.healers + 1] = p else R.dps[#R.dps + 1] = p end
    if cls then R.classes[cls] = (R.classes[cls] or 0) + 1 end
  end
  if R.inRaid then
    for i = 1, (safe(GetNumGroupMembers) or 0) do
      local name, _, _, _, _, fileName, _, _, _, rrole = safe(GetRaidRosterInfo, i)
      addOne("raid" .. i, name, fileName, plain(rrole))
    end
  else
    local _, cls = safe(UnitClass, "player")
    addOne("player", safe(UnitName, "player"), cls)
    for i = 1, 4 do
      if safe(UnitExists, "party" .. i) then local _, c2 = safe(UnitClass, "party" .. i); addOne("party" .. i, safe(UnitName, "party" .. i), c2) end
    end
  end
  rosterCache = R
  return R
end
ns.RaidRoster = roster

local function names(list, n)
  local out = {}
  for i = 1, math.min(n or #list, #list) do out[#out + 1] = list[i].name end
  return #out > 0 and table.concat(out, ", ") or "nobody"
end

local JOB = { poison = "Poison cure", disease = "Disease cure", curse = "Curse removal", magic = "Magic dispel", cc = "Crowd control",
  interrupt = "Interrupts", frostres = "Frost resistance", shadowres = "Shadow resistance", fireres = "Fire resistance", bres = "Battle res",
  burst = "Burst / cooldowns", tranq = "Tranquilizing Shot" }

-- D-336 (audit R5): the chance tonight's roster beats the enrage. Same draws as tools\raidlab\fight-sim.ps1 (Get-EnrageChance):
-- Park-Miller x = x * 16807 mod (2^31 - 1) from ns.FightSim.seed, players in byte order of their short names (Lua's own string
-- order follows the locale, so the bytes are compared here), one draw per player per round from their own pulls or their role's
-- pool. All whole numbers stay under 2^53, so the doubles are exact and the tool's number for a roster is this one.
local function byteLess(a, b)
  for i = 1, math.min(#a, #b) do
    local x, y = a:byte(i), b:byte(i)
    if x ~= y then return x < y end
  end
  return #a < #b
end
local function enrageChance(fs, R, en, list)
  local FS = ns.FightSim or {}
  local draws, x = FS.draws or 2000, FS.seed or 12345
  local names, role, own = {}, {}, 0
  for _, p in ipairs(list or R.list) do
    local n = p.name:match("^[^-]+") or p.name
    if not role[n] then names[#names + 1] = n; role[n] = p.role end
  end
  table.sort(names, byteLess)
  for _, n in ipairs(names) do if fs.players and fs.players[n] then own = own + 1 end end
  local hits = 0
  for _ = 1, draws do
    local sum = 0
    for _, n in ipairs(names) do
      local s = fs.players and fs.players[n]
      if not s or #s == 0 then s = fs.pool and fs.pool[role[n]] end
      if s and #s > 0 then
        x = (x * 16807) % 2147483647
        sum = sum + s[math.floor(x / 2147483647 * #s) + 1]
      end
    end
    if sum * en >= fs.work then hits = hits + 1 end
  end
  return hits / draws, own, #names
end
-- in-game self-check (/wraid bd enragecheck): the Lua draws on the roster the tool used must give the tool's own chance
local function enrageSelfCheck()
  local out = {}
  for key, fs in pairs((ns.FightSim and ns.FightSim.bosses) or {}) do
    if fs.check and fs.check.chance and fs.enrage then
      local list = {}
      for _, r in ipairs(fs.check.roster or {}) do list[#list + 1] = { name = r[1], role = r[2] } end
      local c = enrageChance(fs, nil, fs.enrage, list)
      out[#out + 1] = ("%s: addon %.4f, tool %.4f - %s"):format(fs.name or key, c, fs.check.chance, math.abs(c - fs.check.chance) < 0.00005 and "MATCH" or "DIFFERENT")
    end
  end
  if #out == 0 then out[1] = "no boss with an enrage and a tool check in Data\\FightSim.lua" end
  return out
end

-- comp check lines for a boss: { ok = true / false / nil (no verdict), text }
local function compCheck(b, R)
  local L = {}
  local need = b.tanks or 1
  local comp = (lab(b.key) or {}).comp
  L[#L + 1] = { ok = #R.tanks >= need, text = ("Tanks: %d needed, %d set (%s)."):format(need, #R.tanks, names(R.tanks)) }
  local wantH = b.healers or (comp and comp.healers) or 2
  L[#L + 1] = { ok = #R.healers >= wantH, text = ("Healers: %d set (%s); %s %d."):format(#R.healers, names(R.healers),
    b.healers and "the kill guides advise" or ("your " .. (comp and comp.from or "guides") .. " had"), wantH) }
  local size = (raid() or {}).size or 10 -- D-293: 10 in Barrow Deeps, 20 in Hyjal Summit
  L[#L + 1] = { ok = #R.list >= size, text = ("Players: %d of %d."):format(#R.list, size) }
  if comp and comp.raidDps and comp.raidDps > 0 then
    L[#L + 1] = { ok = true, text = ("Your %s: %d tanks, %d healers, %d damage dealers, raid damage %d per second, %s long."):format(comp.from,
      comp.tanks, comp.healers, comp.dps, comp.raidDps, clock(comp.dur)) }
  end
  local unset = 0
  for _, p in ipairs(R.list) do if p.assigned == "NONE" and p.main ~= "MAINTANK" then unset = unset + 1 end end
  if unset > 0 then L[#L + 1] = { ok = false, text = ("%d player(s) have no raid role. Set their roles so the helper and the Rebirth order know them."):format(unset) } end
  -- jobs this boss needs (D-267): who in the raid tonight was seen doing it in your logs (ns.RaidLab.kit)
  local kit = (ns.RaidLab and ns.RaidLab.kit) or {}
  local function who(job)
    local out = {}
    for _, p in ipairs(R.list) do
      for _, j in ipairs(kit[p.name] or kit[p.name:match("^[^-]+") or ""] or {}) do if j == job then out[#out + 1] = p.name end end
    end
    return out
  end
  for _, nd in ipairs(b.needs or {}) do
    local w = who(nd.job)
    L[#L + 1] = { ok = #w >= (nd.min or 1), text = ("%s: %s - %s."):format(JOB[nd.job] or nd.job, nd.why,
      #w > 0 and (table.concat(w, ", ") .. (#w < (nd.min or 1) and (" (want " .. nd.min .. ")") or "")) or "nobody here did it in your logs - ask who can") }
  end
  local br = who("bres")
  L[#L + 1] = { ok = #br > 0, text = "Battle res tonight: " .. (#br > 0 and table.concat(br, ", ") or "none seen (Rebirth / Soulstone)") }
  -- damage check against an enrage (D-336, audit R5: it used boss health with 100 % uptime against your LAST kill's damage, adds
  -- included, and showed OK with no data): a roster Monte Carlo on Data\FightSim.lua. The work to kill (all damage of a kill,
  -- adds included) against tonight's players, each drawing their damage a second over a whole pull (deaths included) from
  -- their own pulls; OK = the raid makes it in at least half the draws. No measured pulls = no verdict.
  local fs = ns.FightSim and ns.FightSim.bosses and ns.FightSim.bosses[b.key]
  local en = (fs and fs.enrage) or b.enrage
  if en then
    if fs and (fs.work or 0) > 0 then
      local chance, own, n = enrageChance(fs, R, en)
      L[#L + 1] = { ok = chance >= 0.5, text = ("Damage check: %dk damage to do (adds included) before Berserk at %s = %d a second. Tonight's %d players make it in %d%% of %d draws from your %d pulls (%d have pulls of their own, the rest drawn from their role)%s."):format(
        math.floor(fs.work / 1000 + 0.5), clock(en), math.floor(fs.work / en + 0.5), n, math.floor(chance * 100 + 0.5), ns.FightSim.draws or 2000, fs.pulls or 0, own,
        b.enrageSeen and ("; Berserk came in " .. b.enrageSeen) or "") }
    else
      L[#L + 1] = { ok = nil, text = ("Damage check: Berserk at %s, but no measured pulls of this boss yet (tools\\raidlab\\fight-sim.ps1): no verdict."):format(clock(en)) }
    end
  end
  return L
end

-- runbook jobs with names filled in (D-284): "Tank 1" / "Tank 2" / "Healer 1..3" from the roster order, groups stay as written
local function assignText(b, R)
  local fill = { ["Tank 1"] = R and R.tanks[1], ["Tank 2"] = R and R.tanks[2],
    ["Healer 1"] = R and R.healers[1], ["Healer 2"] = R and R.healers[2], ["Healer 3"] = R and R.healers[3] }
  local out = {}
  for _, j in ipairs((b.lead or {}).jobs or {}) do
    local p = fill[j[1]]
    out[#out + 1] = (p and ("%s (%s)"):format(p.name, j[1]) or j[1]) .. ": " .. j[2]
  end
  return out
end

-- text to paste into raid chat / Discord (one line each, under 255 characters)
local function planText(b, R)
  local L = { ("[%s] %s"):format(b.name, b.short or "") }
  for i, s in ipairs(b.plan or {}) do L[#L + 1] = ("%d) %s"):format(i, s) end
  for _, s in ipairs(assignText(b, R)) do L[#L + 1] = "- " .. s end
  for i, s in ipairs(L) do if #s > 250 then L[i] = s:sub(1, 247) .. "..." end end
  return table.concat(L, "\n")
end

-- short raid chat text (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid
-- chat"): the boss's chat = { all, tank, healer, melee, ranged }, one chat line each (under 255 characters, verify check 40)
local CHAT_ROLES = { { "tank", "TANKS" }, { "healer", "HEALERS" }, { "melee", "MELEE" }, { "ranged", "RANGED" } }
local function chatText(b)
  local c = b and b.chat
  if not c then return nil end
  local L = { ("[%s] %s"):format(b.name, c.all or b.short or "") }
  for _, r in ipairs(CHAT_ROLES) do if c[r[1]] then L[#L + 1] = r[2] .. ": " .. c[r[1]] end end
  for i, s in ipairs(L) do if #s > 250 then L[i] = s:sub(1, 247) .. "..." end end
  return table.concat(L, "\n")
end

local copyWin
function ns.RaidCopyBox(title, text)
  if not copyWin then
    copyWin = CreateFrame("Frame", "WoWAssistantRaidCopy", UIParent, "BackdropTemplate")
    ns.Style.SkinBackdrop(copyWin) -- D-276
    copyWin:SetSize(560, 320)
    copyWin:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    copyWin:SetFrameStrata("DIALOG")
    addScaled(copyWin)
    if copyWin.SetBackdrop then
      copyWin:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    end
    ns.MakeMovable(copyWin, "raidcopy")
    table.insert(UISpecialFrames, "WoWAssistantRaidCopy")
    -- style v2 (D-339, mockup 4.2): slab window, title, a dark text well, footer = copy hint (muted) + Close
    local St = ns.Style
    copyWin.title = copyWin:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    copyWin.title:SetPoint("TOPLEFT", copyWin, "TOPLEFT", 12, -12)
    copyWin.title:SetPoint("RIGHT", copyWin, "RIGHT", -36, 0)
    copyWin.title:SetJustifyH("LEFT")
    copyWin.title:SetWordWrap(false)
    copyWin.title:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
    local close = CreateFrame("Button", nil, copyWin, "UIPanelCloseButton")
    St.SkinClose(close) -- D-276: thin X instead of the red button (same click: hides the window)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", copyWin, "TOPRIGHT", -4, -4)
    local done = CreateFrame("Button", nil, copyWin, "UIPanelButtonTemplate")
    ns.Style.SkinButton(done)
    done:SetSize(70, 22)
    done:SetPoint("BOTTOMRIGHT", copyWin, "BOTTOMRIGHT", -12, 12)
    done:SetText("Close")
    done:SetScript("OnClick", function() copyWin:Hide() end)
    copyWin.hint = copyWin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    copyWin.hint:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
    copyWin.hint:SetPoint("LEFT", copyWin, "BOTTOMLEFT", 12, 23)
    copyWin.hint:SetPoint("RIGHT", done, "LEFT", -12, 0)
    copyWin.hint:SetJustifyH("LEFT")
    copyWin.hint:SetText("Press Ctrl+C to copy, then paste into chat (one line at a time) or Discord. Addons can't post in raid chat.")
    -- the text well (as St.SkinEditBox draws it: dark fill, light hairline, gold while you are in the box). Drawn on a
    -- frame round the scroll area, because the edit box itself is a scroll child whose height follows the text.
    local well = CreateFrame("Frame", nil, copyWin)
    well:SetPoint("TOPLEFT", copyWin, "TOPLEFT", 12, -40)
    well:SetPoint("BOTTOMRIGHT", copyWin, "BOTTOMRIGHT", -12, 42)
    well.tex = well:CreateTexture(nil, "BACKGROUND")
    well.tex:SetAllPoints(well)
    well.tex:SetColorTexture(0, 0, 0, 0.45)
    well.edges = St.Outline(well, St.EDGE_BTN, "BORDER")
    local sf = CreateFrame("ScrollFrame", nil, copyWin)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
      self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 40)))
    end)
    sf:SetPoint("TOPLEFT", well, "TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -8, 8)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject("GameFontHighlight")
    eb:SetWidth(560 - 24 - 16)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() copyWin:Hide() end)
    eb:SetScript("OnTextChanged", function(self, user) if user then self:SetText(copyWin.text or ""); self:HighlightText() end end)
    -- HookScript (H98): the well's edge turns gold while the box has focus, as St.SkinEditBox does
    eb:HookScript("OnEditFocusGained", function() St.Tint(well.edges, St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.9) end)
    eb:HookScript("OnEditFocusLost", function() St.Tint(well.edges, St.EDGE_BTN[1], St.EDGE_BTN[2], St.EDGE_BTN[3], St.EDGE_BTN[4]) end)
    sf:SetScrollChild(eb)
    ns.Style.ScrollBar(sf, copyWin, 1) -- slim scroll bar (D-350)
    copyWin.eb = eb
  end
  copyWin.text = text
  copyWin.title:SetText(title)
  copyWin.eb:SetText(text)
  copyWin:Show()
  copyWin.eb:SetFocus()
  copyWin.eb:HighlightText()
end


RG.roster, RG.names, RG.compCheck, RG.assignText, RG.planText, RG.JOB = roster, names, compCheck, assignText, planText, JOB
RG.chatText = chatText
RG.enrageChance, RG.enrageSelfCheck = enrageChance, enrageSelfCheck
function RG.clearRoster() rosterCache = nil end
