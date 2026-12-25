-- WoW Assistant: raid timers, cues and the fight display (split out of RaidGuide.lua, D-320). A fixed clock from the
-- pull (D-236 / D-263): bars, SAY calls, the fight card, the sync button, the tank defensive cues (D-286).
-- APIs as listed in RaidGuide.lua's header (C_EncounterTimeline H168, PlaySound H100 d, GetTime H35, InCombatLockdown B31,
-- SecureActionButtonTemplate H35, SetBinding H113, ...); ns.Loop (Core.lua, H214 c) runs the clock only during a fight.
local ADDON_NAME, ns = ...
local RG = ns.RG
local safe, plain, isSecret, clock = RG.safe, RG.plain, RG.isSecret, RG.clock
local uiScale, addScaled, lab = RG.uiScale, RG.addScaled, RG.lab
local LEAD, CALL_EARLY, ROLE_NAME, S = RG.LEAD, RG.CALL_EARLY, RG.ROLE_NAME, RG.S
local schedule, cdPlan, tankSlot, defPlan = RG.schedule, RG.cdPlan, RG.tankSlot, RG.defPlan
local clockLoop -- the 10-a-second clock (ns.Loop), defined at the end of this file

---------------------------------------------------------------------------
-- 2 + 3 timers, cues and the sync button (fixed clock from the pull, D-236 / D-263)
---------------------------------------------------------------------------
local fight -- { boss, t0, events, ids = {}, timeline, test, role, lead, synced }
local bars, alert, sayLine = {}, nil, nil
local barFrame, syncBtn, fcard, fightCard, nextBox, bossBar

local function useTimeline()
  if ns.db and ns.db.raidOwnBars then return false end
  local T = C_EncounterTimeline
  return T and safe(T.IsFeatureAvailable) == true and safe(T.IsFeatureEnabled) == true
end

local SEV_COLOR = { High = { 0.85, 0.2, 0.15 }, Medium = { 0.9, 0.55, 0.1 }, Low = { 0.3, 0.5, 0.9 } }
local URGENT = { { 0.25, 0.45, 0.8 }, { 0.95, 0.72, 0.1 }, { 0.9, 0.18, 0.12 } } -- time left: far, under 10 s, under 5 s

function ns.RaidSync()
  if not fight then ns.print("bd: no boss pull is running. The sync button works only during a pull."); return end
  local c = fight.boss.cycle
  if not c then return end
  local now = GetTime() - fight.t0
  -- D-361: how far off the bars were, for the wipe card: the press against the nearest loop bar (+ = the boss was late)
  local near
  for _, e in ipairs(fight.events) do
    if e.cyc and e.at then local d = now - e.at; if not near or math.abs(d) < math.abs(near) then near = d end end
  end
  if near and ns.db and ns.db.raidLastPull then ns.db.raidLastPull.drift, ns.db.raidLastPull.syncName = near, c.sync end
  local keep, used = {}, {}
  for _, e in ipairs(fight.events) do
    if e.def and e.done and not e.skipped then used[e.def] = math.max(used[e.def] or 0, e.at) end
    if (not e.cyc and not e.def) or e.done then keep[#keep + 1] = e
    elseif e.added and e.tlid then safe(C_EncounterTimeline.CancelScriptEvent, e.tlid) end
  end
  for _, e in ipairs(schedule(fight.boss, fight.role, fight.lead, now - 0.0)) do
    if e.cyc and e.at > now + 0.3 then keep[#keep + 1] = e end
  end
  table.sort(keep, function(x, y) return x.at < y.at end)
  -- D-286: re-plan your defensives on the moved loop, after the ones already used
  if fight.slot then
    for _, c in ipairs((defPlan(fight.boss, keep, fight.slot, now + 0.3, used))) do keep[#keep + 1] = c end
    table.sort(keep, function(x, y) return x.at < y.at end)
  end
  fight.events = keep
  fight.synced = (fight.synced or 0) + 1
  if ns.db then ns.db.raidLastPull = ns.db.raidLastPull or {}; ns.db.raidLastPull.synced = fight.synced end
  if syncBtn then syncBtn.text:SetText(c.sync .. " |cff61e061(synced)|r") end
end

-- fight HUD (D-271, D-275: the user's mockup look): a dark panel with hairline edges and cut corners. The header is the drag
-- handle (Core's MakeMovable, position saved); its own LOCK / MOVE switch pins it (per window). Top to bottom: boss name +
-- role + clock, boss health (slim, name above), NEXT (diamond icon, big countdown), timer rows (diamond icon, name above a
-- slim glowing bar, seconds on the right), your role's lines. The panel grows with what is shown.
local HUD_W = 340
local HUD_IN = HUD_W - 20 -- inner width
local St = ns.Style
local function buildBars()
  if barFrame then return end
  barFrame = CreateFrame("Frame", "WoWAssistantRaidBars", UIParent)
  barFrame:SetSize(HUD_W, 46)
  barFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
  ns.MakeMovable(barFrame, "raidbars")
  ns.AddCloseButton(barFrame, { name = "Fight display", size = 16, x = -4, y = -4, reopenOn = { "ENCOUNTER_START" } }) -- D-274: X = until the next pull
  addScaled(barFrame)
  barFrame.box = CreateFrame("Frame", nil, barFrame)
  barFrame.box:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 0, 0)
  barFrame.box:SetSize(HUD_W, 46)
  barFrame.box:SetFrameLevel(math.max(0, barFrame:GetFrameLevel() - 1))
  St.Panel(barFrame.box, 12)
  St.Rule(barFrame.box, 46, 10)
  barFrame.cardRule = St.Rule(barFrame.box, 60, 10) -- moved above the role lines each frame
  barFrame.title = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  barFrame.title:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 12, -9)
  barFrame.title:SetPoint("RIGHT", barFrame, "RIGHT", -80, 0)
  barFrame.title:SetJustifyH("LEFT")
  barFrame.title:SetWordWrap(false)
  barFrame.sub = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  barFrame.sub:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 12, -27)
  barFrame.sub:SetPoint("RIGHT", barFrame, "RIGHT", -80, 0)
  barFrame.sub:SetJustifyH("LEFT")
  barFrame.sub:SetWordWrap(false)
  barFrame.sub:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  barFrame.clock = barFrame:CreateFontString(nil, "OVERLAY", "GameFontWhiteLarge")
  barFrame.clock:SetPoint("TOPRIGHT", barFrame, "TOPRIGHT", -12, -22)
  -- how to move it (D-339: the lock diamonds are gone; Setup > Lock windows and Edit layout remain)
  barFrame.hint = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  barFrame.hint:SetPoint("BOTTOM", barFrame, "TOP", 0, 4)
  barFrame.hint:SetText("Drag the top of this panel to move it. /wraid setup > Lock windows pins it.")
  barFrame.hint:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  barFrame.hint:Hide()
  alert = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  alert:SetPoint("CENTER", UIParent, "CENTER", 0, 300 / uiScale())
  addScaled(alert)
  alert:Hide()
  sayLine = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  sayLine:SetPoint("TOP", alert, "BOTTOM", 0, -6)
  sayLine:SetTextColor(1, 0.6, 0.2)
  addScaled(sayLine)
  sayLine:Hide()
  -- the sync button (Chillhowl: "Squall now"); also a key: Setup > Raid guide
  syncBtn = CreateFrame("Button", "WoWAssistantRaidSync", barFrame, "UIPanelButtonTemplate")
  ns.Style.SkinButton(syncBtn) -- D-276
  syncBtn:SetSize(150, 22)
  syncBtn:SetPoint("TOPLEFT", barFrame, "TOPRIGHT", 6, 0)
  syncBtn.text = syncBtn:GetFontString()
  -- its key fires in the key-down CVar direction (H224), a mouse click down then up: both registered, and a press that
  -- arrives twice within 0.3 s counts once
  syncBtn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
  local lastSync = 0
  syncBtn:SetScript("OnClick", function()
    if GetTime() - lastSync < 0.3 then return end
    lastSync = GetTime()
    ns.RaidSync()
  end)
  syncBtn:Hide()
  -- test-only buttons under the panel (D-272): stop, or go back to the boss page in the journal
  barFrame.stop = St.TextButton(barFrame, "Stop test", function() if ns.RaidStopFight then ns.RaidStopFight() end end)
  barFrame.stop:SetPoint("TOPLEFT", barFrame.box, "BOTTOMLEFT", 4, -4)
  barFrame.back = St.TextButton(barFrame, "Raid Journal", function()
    local key = fight and fight.boss and fight.boss.key
    if ns.RaidStopFight then ns.RaidStopFight() end
    if ns.RaidGuideOpen then ns.RaidGuideOpen(key) end
  end)
  barFrame.back:SetPoint("LEFT", barFrame.stop, "RIGHT", 10, 0)
  -- boss health bar (D-270, RaidBoss.lua): the game fills it, the addon never reads the number
  bossBar = ns.RaidBossBar and ns.RaidBossBar.Build(barFrame, HUD_IN)
  -- NEXT box (D-270): the next thing that matters to you, big, with its countdown
  nextBox = CreateFrame("Frame", nil, barFrame)
  nextBox:SetSize(HUD_IN, 46)
  nextBox.bg = nextBox:CreateTexture(nil, "BACKGROUND")
  nextBox.bg:SetAllPoints(nextBox)
  nextBox.bg:SetColorTexture(1, 1, 1, 0.045)
  nextBox.dia = St.Diamond(nextBox, 42)
  nextBox.dia:SetPoint("LEFT", nextBox, "LEFT", 2, 0)
  nextBox.dia.tip:Show()
  nextBox.icon = nextBox.dia.icon
  -- style v2 (D-341, mockup 3.1): corner brackets round the box ("look here"), tinted with the hit's severity, red under 5 s
  nextBox.brk = St.Brackets(nextBox, St.EDGE, 8, 3)
  -- under 5 s: a red "!" beside the countdown that pulses (the same Scale animation as PlateLook's "!" mark; still when
  -- Setup > Look > Motion is off)
  nextBox.warn = nextBox:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  nextBox.warn:SetPoint("RIGHT", nextBox, "RIGHT", -8, 0)
  nextBox.warn:SetText("!") -- text-ok: exclamation combat callout, the hit lands in under 5 s
  nextBox.warn:SetTextColor(1, 0.3, 0.25)
  nextBox.warn:Hide()
  local ag = nextBox.warn:CreateAnimationGroup()
  local sc = ag:CreateAnimation("Scale")
  sc:SetScaleFrom(1, 1); sc:SetScaleTo(1.35, 1.35); sc:SetDuration(0.35); sc:SetSmoothing("IN_OUT")
  ag:SetLooping("BOUNCE")
  nextBox.pulse = ag
  nextBox.time = nextBox:CreateFontString(nil, "OVERLAY", "GameFontWhiteLarge")
  nextBox.time:SetPoint("RIGHT", nextBox.warn, "LEFT", -4, 0)
  nextBox.time:SetJustifyH("RIGHT")
  nextBox.text = nextBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  nextBox.text:SetPoint("LEFT", nextBox.dia, "RIGHT", 8, 0)
  nextBox.text:SetPoint("RIGHT", nextBox, "RIGHT", -64, 0)
  nextBox.text:SetJustifyH("LEFT")
  nextBox:Hide()
  -- your role's lines (D-267): jobs, kill order, next call, who is dead, battle res, wipe call
  fcard = CreateFrame("Frame", nil, barFrame)
  fcard:SetSize(HUD_IN, 10)
  fcard.text = fcard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fcard.text:SetPoint("TOPLEFT", fcard, "TOPLEFT", 0, 0)
  fcard.text:SetWidth(HUD_IN)
  fcard.text:SetJustifyH("LEFT")
  fcard.text:SetSpacing(3)
  fcard:Hide()
  barFrame:Hide() -- shown only during a pull (or a test pull)
end
-- one timer row: a square icon (edge = how big the hit is) and a 5 px flat bar (style v2, D-341: dark track, light edge +
-- dark ring) with the name above it on the left, seconds above it on the right
local function bar(i)
  if bars[i] then return bars[i] end
  local s = St.FlatBar(barFrame, HUD_IN - 34, 5)
  s.name:ClearAllPoints()
  s.name:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 4)
  s.name:SetPoint("RIGHT", s, "RIGHT", -52, 0)
  s.text:ClearAllPoints()
  s.text:SetPoint("BOTTOMRIGHT", s, "TOPRIGHT", 0, 4)
  s.value = s.text -- tick() writes the seconds into s.value (the SlimBar name)
  s:SetMinMaxValues(0, LEAD)
  s.dia = St.Diamond(barFrame, 30)
  s.dia:SetPoint("CENTER", s, "LEFT", -18, 6)
  s:SetScript("OnShow", function(self) self.dia:Show() end)
  s:SetScript("OnHide", function(self) self.dia:Hide() end)
  bars[i] = s
  return s
end
-- icon for an event: its spell's icon, else the icon file from the data (D-271), else a plain severity square
local function iconFor(tex, e)
  local icon = e.spell and safe(C_Spell.GetSpellTexture, e.spell)
  if icon == nil or isSecret(icon) then icon = e.icon end
  if icon then tex:SetTexture(icon); tex:SetTexCoord(0.08, 0.92, 0.08, 0.92); return end
  local sc = SEV_COLOR[e.sev] or SEV_COLOR.Medium
  tex:SetColorTexture(sc[1], sc[2], sc[3], 1)
end
-- stack the parts top to bottom inside the panel (called every frame of a fight: cheap)
local function layoutHud(nBars)
  local y = 54
  if bossBar and bossBar:IsShown() then
    y = y + 16 -- the boss name sits above the bar
    bossBar:ClearAllPoints(); bossBar:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 10, -y)
    y = y + bossBar:GetHeight() + ((bossBar.nMarks or 0) > 0 and 24 or 12) -- the % mark labels sit under it
  end
  if nextBox:IsShown() then
    nextBox:ClearAllPoints(); nextBox:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 10, -y)
    y = y + 54
  end
  for i = 1, nBars do
    bars[i]:ClearAllPoints(); bars[i]:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 10 + 34, -(y + 18))
    y = y + 34
  end
  barFrame.cardRule:SetShown(fcard:IsShown())
  if fcard:IsShown() then
    barFrame.cardRule:SetStartPoint("TOPLEFT", barFrame.box, 10, -(y + 2))
    barFrame.cardRule:SetEndPoint("TOPRIGHT", barFrame.box, -10, -(y + 2))
    fcard:ClearAllPoints(); fcard:SetPoint("TOPLEFT", barFrame, "TOPLEFT", 10, -(y + 8))
    y = y + fcard:GetHeight() + 12
  end
  barFrame.box:SetHeight(y + 6)
end

-- the NEXT box's "!" (under 5 s): shown + pulsing, or hidden + stopped; no pulse when Setup > Look > Motion is off
local DANGER = { 1, 0.3, 0.25 } -- DESIGN.md danger
local function setWarn(on)
  if not (nextBox and nextBox.warn) then return end
  nextBox.warn:SetShown(on)
  local still = ns.Look and ns.Look.Setting and ns.Look.Setting("motion") == false
  if on and not still then
    if not nextBox.pulse:IsPlaying() then nextBox.pulse:Play() end
  else
    nextBox.pulse:Stop()
  end
end

local function showAlert(text, say)
  buildBars()
  if text then
    alert:SetText(text); alert:Show(); alert.hideAt = GetTime() + 4
    safe(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
  end
  if say then sayLine:SetText("SAY: " .. say); sayLine:Show(); sayLine.hideAt = GetTime() + 5 end
  clockLoop.Wake() -- D-320: the clock hides them again
end

-- the card's text, once a frame (cheap: a few lines and a roster walk)
fightCard = function(el)
  local b, role = fight.boss, fight.role
  -- the clock against your fastest kill (Raid Lab) and the enrage (D-270): how the fight is going
  local s0 = lab(b.key)
  local pace = {}
  if s0 and s0.killT then pace[#pace + 1] = "your kill " .. clock(s0.killT) end
  if b.enrage then pace[#pace + 1] = (b.enrage - el <= 30 and "|cffff4d40" or "") .. (b.enrageSeen and "Berserk? " or "enrage ") .. clock(b.enrage) .. "|r" end -- D-322: "?" = not every pull
  -- header (D-271): boss + your role on the title bar, the clock big on the right, pace underneath
  barFrame.title:SetText(b.name:upper())
  barFrame.clock:SetText(clock(el))
  barFrame.sub:SetText(("|cffffd161%s%s|r%s"):format(ROLE_NAME[role] or role, fight.lead and " + LEAD" or "",
    #pace > 0 and (" · " .. table.concat(pace, " · ")) or (fight.test and " · practice pull" or "")))
  local L = {}
  local jobs = (b.roles or {})[role] or {}
  for i = 1, math.min(2, #jobs) do L[#L + 1] = "- " .. jobs[i] end
  -- who is alive / dead, by role (UnitIsDeadOrGhost and UnitGroupRolesAssigned have no secret flag for raid members, H51 / H160)
  local n, dead, deadBy = 0, {}, { TANK = {}, HEALER = {}, DAMAGER = {}, NONE = {} }
  local count = { TANK = 0, HEALER = 0 }
  local units = {}
  if IsInRaid() then for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
  else units[1] = "player"; for i = 1, 4 do units[#units + 1] = "party" .. i end end
  for _, u in ipairs(units) do
    if UnitExists(u) then
      n = n + 1
      local r = UnitGroupRolesAssigned(u) or "NONE"
      if issecretvalue and issecretvalue(r) then r = "NONE" end
      if count[r] then count[r] = count[r] + 1 end
      if UnitIsDeadOrGhost(u) then
        local nm = UnitName(u)
        if issecretvalue and issecretvalue(nm) then nm = u end
        dead[#dead + 1] = nm or u
        local list = deadBy[r] or deadBy.NONE
        list[#list + 1] = nm or u
      end
    end
  end
  -- tank (D-286): a defensive you already used off-plan is cooling, so its next call stays quiet
  if fight.slot and ns.RaidDefOnCooldown then
    local cool = {}
    for _, e in ipairs(fight.events) do
      if e.def and not e.done and not cool[e.def] and ns.RaidDefOnCooldown(e.def) then cool[e.def] = true; cool[#cool + 1] = e.def end
    end
    if #cool > 0 then L[#L + 1] = "|cff9e9ea8" .. table.concat(cool, ", ") .. " on cooldown: its next call is skipped unless it's back in time.|r" end
  end
  -- role lines (D-268)
  if role == "healer" and count.TANK > 0 then
    L[#L + 1] = ("Tanks alive %d/%d · healers alive %d/%d"):format(count.TANK - #deadBy.TANK, count.TANK, count.HEALER - #deadBy.HEALER, count.HEALER)
  elseif (role == "melee" or role == "ranged") and b.targets and #b.targets > 0 then
    L[#L + 1] = "Kill order: " .. table.concat(b.targets, " > ")
    local av = {}
    for k in pairs(b.avoid or {}) do av[#av + 1] = k end
    table.sort(av)
    if #av > 0 then L[#L + 1] = "Don't get hit by: " .. table.concat(av, ", ", 1, math.min(3, #av)) end
  end
  if fight.lead then
    for _, e in ipairs(fight.events) do
      if e.call and e.at > el then
        L[#L + 1] = ("|cffffcc26Next call in %d s: %s%s|r"):format(math.floor(e.at - el + 0.5), e.call, e.cd and (" - cooldown: " .. e.cd) or "")
        break
      end
    end
  end
  if n > 1 then
    local s = ("Alive %d/%d"):format(n - #dead, n)
    if #dead > 0 then s = s .. " · dead: " .. table.concat(dead, ", ", 1, math.min(#dead, 4)) .. (#dead > 4 and " ..." or "") end
    local wipe = ns.RaidIsWipe(#dead, n) -- D-333: the shared wipe rule (RaidGuide.lua)
    L[#L + 1] = wipe and ("|cffff4d40WIPE POINT: " .. s .. "|r") or s
    if #deadBy.TANK > 0 then L[#L + 1] = ("|cffff4d40Tank %s is dead - other tank taunts|r"):format(deadBy.TANK[1]) end
    if fight.lead and #dead > 0 then
      -- battle res order: tank, then healer, then the rest; who can res = seen casting Rebirth / Soulstone in your logs (D-267 kit)
      local first = deadBy.TANK[1] or deadBy.HEALER[1] or dead[1]
      local kit, by = (ns.RaidLab and ns.RaidLab.kit) or {}, {}
      for _, u in ipairs(units) do
        if UnitExists(u) and not UnitIsDeadOrGhost(u) then
          local nm = UnitName(u)
          if nm and not (issecretvalue and issecretvalue(nm)) then
            for _, j in ipairs(kit[nm] or kit[nm:match("^[^-]+") or ""] or {}) do if j == "bres" then by[#by + 1] = nm end end
          end
        end
      end
      if wipe then
        L[#L + 1] = "|cffff4d40Call it: \"Wipe - run back\"|r unless the boss is nearly dead" .. (#by > 0 and (" (or res " .. first .. ": " .. by[1] .. ")") or "")
      else
        L[#L + 1] = ("|cffffcc26Battle res: %s first%s|r"):format(first, #by > 0 and (" - " .. table.concat(by, " / ")) or " - nobody alive was seen with a battle res")
      end
    end
  end
  fcard.text:SetText(table.concat(L, "\n"))
  fcard:SetHeight(fcard.text:GetStringHeight() + 2)
  fcard:SetShown(#L > 0)
end

local function stopFight()
  if not fight then return end
  if fcard then fcard:Hide() end
  if nextBox then setWarn(false); nextBox:Hide() end
  if barFrame then barFrame:Hide() end
  if ns.RaidBossBar then ns.RaidBossBar.Hide() end
  for _, id in ipairs(fight.ids) do safe(C_EncounterTimeline.CancelScriptEvent, id) end
  fight = nil
  for _, s in ipairs(bars) do s:Hide() end
  if syncBtn then syncBtn:Hide() end
end
ns.RaidStopFight = stopFight

-- D-286 step 2 (user 2026-12-17: "Yes, skip them"): a defensive call is skipped while that spell is really on cooldown
-- (you pressed it off-plan). C_Spell.GetSpellCooldown's isActive is NeverSecret (H182 a; plain in every boss sample of the
-- taunt probe, db.tauntProbe growlActive). The global cooldown also sets it, so "really" = on for more than 1.6 s in a row,
-- or a plain duration over 1.6 s (out of a fight). Unknown or hidden = never skip. Same method as the taunt button.
local DEF_GCD = 1.6
local defCd = {} -- [name] = { since = when isActive turned on, real = true while really cooling }
local function defCooldowns()
  local now = GetTime()
  for _, d in ipairs(RG.defs()) do
    local st = defCd[d.name] or {}
    defCd[d.name] = st
    local cd = safe(C_Spell.GetSpellCooldown, d.name)
    local active
    if type(cd) == "table" and not isSecret(cd) then active = cd.isActive end
    if isSecret(active) or type(active) ~= "boolean" or not active then
      st.since, st.real = nil, false
    else
      st.since = st.since or now
      local dur = plain(cd.duration)
      st.real = (now - st.since > DEF_GCD) or (type(dur) == "number" and dur > DEF_GCD)
    end
  end
end
local function defOff(e) local st = e.def and defCd[e.def]; return st and st.real or false end
ns.RaidDefOnCooldown = function(name) local st = defCd[name]; return st and st.real or false end

local function tick()
  if not fight then return end
  local el = GetTime() - fight.t0
  if fight.slot then defCooldowns() end
  if fcard and ns.RaidSet.Get("raidCard") ~= false then fightCard(el)
  elseif fcard then fcard:Hide(); barFrame.title:SetText(fight.boss.name); barFrame.clock:SetText(clock(el)); barFrame.sub:SetText("") end
  local tl = fight.timeline
  local shown = 0
  for _, e in ipairs(fight.events) do
    local left = e.at - el
    if e.call and not e.called and left <= CALL_EARLY then e.called = true; showAlert(nil, e.call) end
    local off = e.def and defOff(e)
    if off and e.tlid then -- on cooldown: take it off Blizzard's timeline; it comes back if the spell is ready in time
      safe(C_EncounterTimeline.CancelScriptEvent, e.tlid); e.tlid, e.added = nil, nil
    end
    if not e.done and left <= 0 then
      e.done = true
      if off then e.skipped = true; fight.skipped = (fight.skipped or 0) + 1
      elseif e.sev == "High" then showAlert(e.win and (e.text .. " (any moment)") or e.text) end
    end
    if not e.done and left <= LEAD and not off then
      if tl and not e.added and e.spell and not e.win then
        e.added = true
        local icon = safe(C_Spell.GetSpellTexture, e.spell)
        if type(icon) == "number" and not isSecret(icon) then
          local id = safe(C_EncounterTimeline.AddScriptEvent, { spellID = e.spell, iconFileID = icon,
            duration = math.max(0.5, left), overrideName = e.text })
          if id then fight.ids[#fight.ids + 1] = id; e.tlid = id else e.own = true end
        else
          e.own = true
        end
      end
      if not tl or e.own or not e.spell or e.win then
        shown = shown + 1
        if shown <= 5 then
          local s = bar(shown)
          s:SetValue(LEAD - left)
          -- the bar colour is the time left (D-270): blue far, yellow under 10 s, red under 5 s; a window is paler
          local col = left <= 5 and URGENT[3] or left <= 10 and URGENT[2] or URGENT[1]
          s:SetColor(col[1], col[2], col[3], (e.est or e.win) and 0.65 or 1)
          local sc = SEV_COLOR[e.sev] or SEV_COLOR.Medium
          s.dia:SetColor(sc[1], sc[2], sc[3], 1)
          s.value:SetTextColor(left <= 5 and 1 or left <= 10 and 1 or 0.95, left <= 5 and 0.3 or left <= 10 and 0.8 or 0.95, left <= 5 and 0.25 or left <= 10 and 0.15 or 0.95)
          s.name:SetText((e.mine and "|cffffd161> |r" or "") .. e.text)
          s.value:SetText(e.win and ("%d-%d s"):format(math.max(0, math.floor(left - e.win)), math.floor(left + e.win)) or ("%.0f s"):format(left))
          iconFor(s.dia.icon, e)
          s:Show()
        end
      end
    end
  end
  for i = shown + 1, #bars do bars[i]:Hide() end
  -- NEXT box: the next big hit or your own job in the coming minute
  local nx
  for _, e in ipairs(fight.events) do
    local left = e.at - el
    if left > 0 and left <= 60 and (e.sev == "High" or e.mine or (fight.lead and e.call)) and not (e.def and defOff(e)) then nx = e; break end
  end
  if nx and nextBox then
    local left = nx.at - el
    local col = left <= 5 and "|cffff4d40" or left <= 10 and "|cffffcc26" or "|cffebebeb"
    nextBox.time:SetText(col .. (nx.win and ("~%d"):format(math.floor(left + 0.5)) or ("%d"):format(math.floor(left + 0.5))) .. "|r")
    nextBox.text:SetText(("|cff9e9ea8NEXT|r  |cffebebeb%s|r\n%s"):format(nx.name, nx.text))
    iconFor(nextBox.icon, nx)
    local sc = SEV_COLOR[nx.sev] or SEV_COLOR.Medium
    nextBox.dia:SetColor(sc[1], sc[2], sc[3], 1)
    -- brackets: the severity colour, danger red under 5 s, with the pulsing "!" (colour is never the only signal)
    local urgent = left <= 5
    local bc = urgent and DANGER or sc
    St.Tint(nextBox.brk, bc[1], bc[2], bc[3], 1)
    setWarn(urgent)
    nextBox:Show()
  elseif nextBox then
    setWarn(false)
    nextBox:Hide()
  end
  -- boss health (D-270): RaidBoss.lua hands the hidden value to the bar
  if ns.RaidBossBar then ns.RaidBossBar.Update(fight.boss.name, fight.test) end
  barFrame.hint:SetShown(fight.test and not ns.IsFrameLocked("raidbars") or false)
  barFrame.stop:SetShown(fight.test and true or false)
  barFrame.back:SetShown(fight.test and true or false)
  layoutHud(math.min(shown, 5))
end

-- role / lead: only for a practice pull from the journal (D-272); a real pull uses your settings
local function startFight(b, test, roleArg, leadArg)
  stopFight()
  buildBars()
  barFrame:Show()
  local role = roleArg or ns.RaidRole()
  local lead = leadArg
  if lead == nil then lead = ns.RaidIsLead() end
  fight = { boss = b, t0 = GetTime(), events = schedule(b, role, lead), ids = {}, timeline = useTimeline(), test = test,
    role = role, lead = lead }
  clockLoop.Wake() -- D-320: the clock runs only while a pull is on
  -- raid lead: healer cooldown rotation (D-268): the big healing moments (High + a healer line) go to the healers in turn
  if lead and ns.RaidRoster then
    local R = ns.RaidRoster()
    local hs = {}
    for _, p in ipairs(R.healers or {}) do hs[#hs + 1] = p.name end
    if #hs > 0 then
      cdPlan(fight.events, hs, b.key) -- D-336: ranked by the measured raid damage when the logs have this boss
    end
  end
  -- tank: your class's defensives on your big hits (D-286); only a class module with defensives (the druid's, for Bear Form)
  if role == "tank" and #RG.defs() > 0 and S.Get("raidDefCues") then
    fight.slot = tankSlot()
    for k in pairs(defCd) do defCd[k] = nil end -- a new pull: forget the last fight's cooldown timing
    for _, c in ipairs((defPlan(b, fight.events, fight.slot))) do fight.events[#fight.events + 1] = c end
    table.sort(fight.events, function(x, y) return x.at < y.at end)
  end
  if ns.RaidBossBar then ns.RaidBossBar.SetMarks(b.marks) end
  local c = b.cycle
  if c and c.sync then
    syncBtn.text:SetText(c.sync)
    syncBtn:Show()
  end
  if ns.db then
    ns.db.raidLastPull = { boss = b.key, at = time(), timeline = fight.timeline, events = #fight.events, role = role,
      lead = lead or nil, test = test or nil }
  end
end
ns.RaidStartFight = startFight
-- practice pull from the journal's buttons (D-272)
function ns.RaidTestFight(b, role, lead)
  startFight(b, true, role, lead)
  ns.print(("bd: practice pull of %s as %s%s. Drag its title bar to move it. The buttons under it stop the test or go back to the Raid Journal."):format(
    b.name, ROLE_NAME[role] or role, lead and " + lead" or ""))
end
-- move the fight display (D-271): a test pull shows it with a hint; "reset" puts it back in the middle
local function moveHud(reset)
  buildBars()
  if reset then
    if ns.db and ns.db.positions then ns.db.positions.raidbars = nil end
    barFrame:ClearAllPoints()
    barFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
    ns.print("bd: fight display back in its default place.")
    return
  end
  if not fight then startFight(RG.cur() or RG.testBoss(), true) end
  ns.print("bd: drag the fight display by its title bar; it stays where you drop it. \"/wraid bd stop\" ends the test; \"/wraid bd move reset\" puts it back.")
end


-- the clock: 10 times a second while a pull runs or an alert / SAY line is up, then it stops (audit: it ran every frame
-- forever, D-320). The work below is the old OnUpdate body.
clockLoop = ns.Loop("Raid timers", 0.1,
  function() return fight ~= nil or (alert and alert:IsShown()) or (sayLine and sayLine:IsShown()) end,
  function()
    if fight then
      local ok, err = pcall(tick)
      if not ok then ns.print("Raid timers stopped after an error: " .. tostring(err)); stopFight() end -- never silent (lessons)
      if fight and GetTime() - fight.t0 > 600 then stopFight() end
    end
    local now = GetTime()
    if alert and alert:IsShown() and now > (alert.hideAt or 0) then alert:Hide() end
    if sayLine and sayLine:IsShown() and now > (sayLine.hideAt or 0) then sayLine:Hide() end
  end)

RG.startFight, RG.stopFight, RG.buildBars, RG.moveHud = startFight, stopFight, buildBars, moveHud
function RG.fight() return fight end
