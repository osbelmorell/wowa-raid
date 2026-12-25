-- WoW Assistant: raid helper (D-230, user 2026-12-04: "a raid helper for buffing and to use Rebirth ... should be smart
-- to pick priority based on roles, to follow best practices on raiding").
-- A small movable panel, shown while you are in a raid (or `/wraid raid test` in a party), with three click buttons.
-- Every cast is your click on a SecureActionButtonTemplate macro, like a spell on your bar (rule 6: nothing casts by
-- itself); the addon only writes the macro text out of combat, ordered by role.
--   1 Group buff: Gift of the Wild on the whole raid (Forever: "Gives the Gift of the Wild to all party and raid
--     members", your spell export 2026-12-02); without it, Mark of the Wild on the first member who lacks it. Text: how
--     many lack it, and the shortest time left (rebuff under 5 min before a pull: raid practice).
--     D-288: Gift only when usable now (reagent, ns.GroupBuffMode, H204) and 2+ in range lack it; else Mark one by one on
--     the next one in range (C_Spell.IsSpellInRange). Mark / Gift from any druid counts (ns.FindBuff).
--   2 Tank buff: Thorns on the next tank (Main Tank, then Tank role) who lacks it or has under 2 min.
--   3 Rebirth by priority: mouse over a raid frame = that one; else the first dead in Blizzard's own role order
--     (MAINTANK > MAINASSIST > TANK > HEALER > [another druid] > NONE > DAMAGER, CompactRaidFrameContainer.lua:512), you
--     left out. Built as macro lines "/cast [@raidN,dead]... Rebirth" + "/stopmacro [same]" (macro conditions H106 d),
--     so it works in combat without the addon changing anything. In combat the text says who the click will raise
--     (UnitIsDeadOrGhost has no secret flag, UnitDocumentation.lua:1931) and the cooldown.
--   4 Taunt (D-262, user 2026-12-14: "a taunt CD helper" for Amethrax): shown out of combat when you are a tank (role) or
--     in Bear Form. Click = Growl (mouseover enemy > boss1 > your target), Shift-click = Challenging Roar; your click,
--     like a spell on your bar. Text = Growl READY / seconds left. In a fight the game hides the cooldown's times but
--     never `isActive` (H182 a), so the addon times it itself from the moment isActive turns on (1.6 s rule: shorter =
--     the global cooldown), with the full length learned out of combat. No swipe (Cooldown:SetCooldown refuses hidden
--     values, H182 b); the other tank's cooldown is unknowable (H182 d).
--     The boss probe (step 1 of 2) ran 2026-12-15..20 and was removed in v1.119.0: Jagged Wounds and the boss's target
--     never came back (H182 f), so step 2 (a swap alert) cannot be built.
-- Roles: your manual pick (`/wraid raid tank|healer|dps <name>`), else raid Main Tank / Main Assist
-- (GetRaidRosterInfo 10th return), else UnitGroupRolesAssigned (secret only for units NOT in your group:
-- SecretPredicatesDocumentation.lua:130). Unknown = after healers.
-- Limits: a dead member who released (ghost) or is out of range (30 yd) still takes the press (the cast fails; mouse over
-- someone else); roster changes in a fight apply after it. Out of combat only: auras (H35).
-- APIs: IsInRaid, GetNumGroupMembers, GetRaidRosterInfo (Blizzard's use: CompactRaidFrameContainer.lua:396, 519),
--   UnitGroupRolesAssigned (H106 b), UnitIsDeadOrGhost, UnitIsGhost, UnitIsConnected, UnitName, UnitClass (B22),
--   C_UnitAuras.GetAuraDataBySpellName (H35), C_SpellBook.IsSpellKnown + C_Spell.GetSpellCooldown (as Leveling.lua),
--   C_Spell.IsSpellInRange (H106 a), SecureActionButtonTemplate macrotext (H35; SecureTemplates.lua:459), widget methods.
--   Taunt (D-262): C_Spell.GetSpellCooldown isActive NeverSecret (H182 a), ENCOUNTER_START / ENCOUNTER_END (H168),
--   C_UnitAuras.GetAuraDataBySpellName (H35, H182 c), UnitName("boss1target") (B23, H100 b), issecretvalue (H9),
--   ns.ActiveFormName (H115), PlaySound + SOUNDKIT.MAP_PING (H130), macro [mod:shift] / [@unit,harm,nodead] (H28, H106 d).
local ADDON_NAME, ns = ...

local def            -- from the class module: { groupBuff, groupIDs, single, tankBuff, tankWarn, rez, rezIDs }
local panel, buttons = nil, {}
local test = false   -- /wraid raid test: show in a party too
local pendingBuild = false
local order = {}     -- rez priority: { { unit, name, role, rank } }
local REZ_BIND = "CLICK WoWAssistantRaidRebirth:LeftButton" -- D-230: key binding command (H113)
-- style v2 layout (D-339, mockup 4.1)
local PAD, ROW, ICON = 12, 38, 30         -- DESIGN.md m padding; 30 px icon + 8 px gap
local PANEL_W = 220
local CHIP_MAX = PANEL_W - PAD - ICON - 8 - PAD - 16
local function panelHeight(rows) return 30 + rows * ROW - 8 + PAD end
local function fitChip(b) -- chip plate sized to its text (text is capped at CHIP_MAX, so the plate never outgrows the panel)
  if b and b.chip then b.chip:SetWidth(math.min(CHIP_MAX, b.text:GetStringWidth()) + 16) end
end
local function fitChips() for i = 1, 4 do fitChip(buttons[i]) end end

local function passOn(ok, ...)
  if ok then return ... end
end
local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return passOn(pcall(fn, ...))
end
local function isSecret(v) return issecretvalue and issecretvalue(v) end
local function plain(v) if isSecret(v) then return nil end return v end

function ns.RaidHelperIsOn() return ns.db and not ns.db.raidHelperOff or false end

-- taunt helper settings (D-262; Setup > Raid helper, D-249)
local T = {}
ns.Taunt = T
T.DEFAULTS = {
  tauntOn = true,     -- show the Growl button when you tank
  tauntSound = false, -- soft ping when Growl comes back in a fight
}
function T.Setting(k)
  local s = ns.db and ns.db.taunt
  if s and s[k] ~= nil then return s[k] end
  return T.DEFAULTS[k]
end
function T.SetSetting(k, v)
  if not ns.db then return end
  ns.db.taunt = ns.db.taunt or {}
  ns.db.taunt[k] = v
end
local GCD_RULE = 1.6           -- isActive for longer than this = a real cooldown, not the global cooldown (H182 a)

local function knownAny(ids)
  for _, id in ipairs(ids or {}) do
    if safe(C_SpellBook.IsSpellKnown, id) then return true end
  end
  return false
end

-- group units: raid1..N in a raid, else player + party1-4 (test)
local function units()
  local out = {}
  if IsInRaid() then
    for i = 1, (GetNumGroupMembers() or 0) do out[#out + 1] = { unit = "raid" .. i, index = i } end
  else
    out[1] = { unit = "player" }
    for i = 1, 4 do if UnitExists("party" .. i) then out[#out + 1] = { unit = "party" .. i } end end
  end
  return out
end

local ROLE_RANK = { MAINTANK = 1, MAINASSIST = 2, TANK = 3, HEALER = 4, NONE = 5, DAMAGER = 6 }
local ROLE_LABEL = { MAINTANK = "main tank", MAINASSIST = "main assist", TANK = "tank", HEALER = "healer",
  DAMAGER = "dps", NONE = "?" }

-- one member's role: manual > Main Tank / Main Assist > assigned role > NONE
local function roleOf(u)
  local name = plain(safe(UnitName, u.unit))
  local manual = name and ns.db and ns.db.raidRoles and ns.db.raidRoles[name]
  if manual then return manual, name end
  if u.index then
    local r = plain(select(10, safe(GetRaidRosterInfo, u.index)))
    if r == "MAINTANK" or r == "MAINASSIST" then return r, name end
  end
  local a = plain(safe(UnitGroupRolesAssigned, u.unit))
  if a == "TANK" or a == "HEALER" or a == "DAMAGER" then return a, name end
  return "NONE", name
end

local function isTank(role) return role == "MAINTANK" or role == "TANK" end

---------------------------------------------------------------------------
-- macro texts (out of combat only)
---------------------------------------------------------------------------
local function rezMacro()
  order = {}
  for k, u in ipairs(units()) do
    if u.unit ~= "player" then
      local role, name = roleOf(u)
      local rank = (ROLE_RANK[role] or 5) * 100 + k
      -- D-230: among dps / unknown, another druid goes first (just after healers): raising them gives the raid back
      -- their own Rebirth. Class of a group member is plain (UnitClass, B22; H160 a).
      local cls = plain(select(2, safe(UnitClass, u.unit)))
      if cls == "DRUID" and (role == "DAMAGER" or role == "NONE") then rank = 450 + k end
      order[#order + 1] = { unit = u.unit, name = name or u.unit, role = role, rank = rank, druid = cls == "DRUID" }
    end
  end
  table.sort(order, function(a, b) return a.rank < b.rank end)
  local spell = def.rez
  -- line 1: whoever your mouse is over (a raid frame), if dead
  local lines = { "/cast [@mouseover,help,dead] " .. spell, "/stopmacro [@mouseover,help,dead]" }
  -- then chunks of 12 units in priority order: each "/cast" line stays under 255 letters
  local chunk = {}
  local function flush()
    if #chunk == 0 then return end
    local cond = table.concat(chunk)
    lines[#lines + 1] = "/cast " .. cond .. " " .. spell
    lines[#lines + 1] = "/stopmacro " .. cond
    chunk = {}
  end
  for _, o in ipairs(order) do
    chunk[#chunk + 1] = "[@" .. o.unit .. ",dead]"
    if #chunk == 12 then flush() end
  end
  flush()
  return table.concat(lines, "\n")
end

-- group buff: who lacks it, how many of those are in range, the first one in range, the shortest time left.
-- D-288: Mark or Gift from any caster counts (ns.FindBuff walks every aura by name when the by-name lookup misses).
local function groupBuffState()
  local missing, near, low, first = 0, 0, nil, nil
  local names = { def.groupBuff, def.single }
  for _, u in ipairs(units()) do
    local unit = u.unit
    if UnitExists(unit) and safe(UnitIsConnected, unit) and not safe(UnitIsDeadOrGhost, unit) then
      local a = ns.FindBuff and ns.FindBuff(unit, names)
      if a == false then
        missing = missing + 1
        local r = unit == "player" or safe(C_Spell.IsSpellInRange, def.single, unit)
        if isSecret(r) then r = nil end
        if r ~= false then
          near = near + 1
          first = first or unit
        end
      elseif type(a) == "table" then
        local exp = a.expirationTime
        if not isSecret(exp) and type(exp) == "number" and exp > 0 then
          local left = exp - GetTime()
          if not low or left < low then low = left end
        end
      end
    end
  end
  return missing, low, first, near
end

-- tank buff: the first tank (priority order) who lacks it / has under tankWarn seconds, in range
local function tankBuffTarget()
  local need, firstName, count = nil, nil, 0
  for _, u in ipairs(units()) do
    local role, name = roleOf(u)
    if isTank(role) and UnitExists(u.unit) and not safe(UnitIsDeadOrGhost, u.unit) then
      local a = safe(C_UnitAuras.GetAuraDataBySpellName, u.unit, def.tankBuff, "HELPFUL")
      local lacks = a == nil
      if a and not isSecret(a) then
        local exp = a.expirationTime
        lacks = not isSecret(exp) and type(exp) == "number" and exp > 0 and exp - GetTime() <= (def.tankWarn or 120)
      end
      if lacks then
        count = count + 1
        local r = safe(C_Spell.IsSpellInRange, def.tankBuff, u.unit)
        if not need and r ~= false then need, firstName = u.unit, name or u.unit end
      end
    end
  end
  return need, firstName, count
end

local function fmt(s)
  if s >= 60 then return ("%dm"):format(math.floor(s / 60)) end
  return ("%ds"):format(math.floor(s))
end

---------------------------------------------------------------------------
-- taunt (D-262)
---------------------------------------------------------------------------
-- your own role: the group entry whose name is yours (names of group members are plain, H160 a)
local function myRole()
  local me = plain(safe(UnitName, "player"))
  for _, u in ipairs(units()) do
    local role, name = roleOf(u)
    if u.unit == "player" or (me and name == me) then return role end
  end
  return "NONE"
end

local function iTank()
  if not def or not def.taunt then return false end
  if isTank(myRole()) then return true end
  local form = ns.ActiveFormName and safe(ns.ActiveFormName)
  return type(form) == "string" and form:find("Bear") ~= nil
end

local function tauntMacro()
  local t, aoe = def.taunt, def.aoeTaunt
  local first = aoe and ("[mod:shift] " .. aoe .. "; ") or ""
  return "/cast " .. first .. "[@mouseover,harm,nodead] " .. t .. "; [@boss1,harm,nodead] " .. t .. "; " .. t
end

-- full cooldown length, read out of combat when Growl is cooling (plain then, H182 a)
local tst = { active = false, since = 0 }
function T.learn()
  if not def or not def.taunt then return end
  local cd = safe(C_Spell.GetSpellCooldown, def.taunt)
  if type(cd) ~= "table" or isSecret(cd) then return end
  local d = plain(cd.duration)
  if cd.isActive == true and type(d) == "number" and d > 2 and ns.db then
    ns.db.tauntCD = ns.db.tauntCD or {}
    ns.db.tauntCD[def.taunt] = d
  end
end
local function learnedCD() return ns.db and ns.db.tauntCD and def and ns.db.tauntCD[def.taunt] end

-- one tick: READY / seconds left; never compares a hidden value (only isActive, NeverSecret)
local function tauntTick()
  local b4 = buttons[4]
  if not b4 or not b4:IsShown() then return end
  local now = GetTime()
  local cd = safe(C_Spell.GetSpellCooldown, def.taunt)
  local active = nil
  if type(cd) == "table" and not isSecret(cd) then active = cd.isActive end
  if active == nil or isSecret(active) or type(active) ~= "boolean" then
    b4.text:SetText("|cff9e9ea8" .. def.taunt .. " ?|r")
    return
  end
  local start, dur = plain(cd.startTime), plain(cd.duration)
  local real, left = false, nil
  if active then
    if type(start) == "number" and type(dur) == "number" and dur > 0 then -- plain (out of combat)
      tst.since = start
      real = dur > 2
      if real then left = start + dur - now; T.learn() end
    else
      if not tst.active then tst.since = now end
      real = now - tst.since > GCD_RULE
      local full = learnedCD()
      if real and full then left = full - (now - tst.since) end
    end
  end
  if not active and tst.wasReal and T.Setting("tauntSound") and InCombatLockdown() then
    safe(PlaySound, SOUNDKIT and SOUNDKIT.MAP_PING or 3175)
  end
  tst.active, tst.wasReal = active, active and real
  if active and real then
    b4.text:SetText(left and left > 0 and ("|cff9e9ea8%s %.0fs|r"):format(def.taunt, left)
      or ("|cff9e9ea8" .. def.taunt .. " cooling|r"))
    b4.icon:SetDesaturated(true)
  elseif active then
    b4.text:SetText("|cffffd161" .. def.taunt .. " ...|r") -- the first 1.6 s: global cooldown or Growl, not known yet
    b4.icon:SetDesaturated(false)
  else
    b4.text:SetText("|cff61e061" .. def.taunt .. " READY|r")
    b4.icon:SetDesaturated(false)
  end
end

function T.CooldownText()
  local cdLen = learnedCD()
  return "Growl cooldown learned: " .. (cdLen and (cdLen .. " s") or "not yet (use Growl once outside a fight)")
end

---------------------------------------------------------------------------
-- refresh
---------------------------------------------------------------------------
local function shouldShow()
  return ns.RaidHelperIsOn() and (IsInRaid() or (test and UnitExists("party1")))
end

local function refreshSetup() -- out of combat: macro texts, visibility, buff texts
  if not panel or InCombatLockdown() then return end
  panel:SetShown(shouldShow())
  if not panel:IsShown() then return end
  local b1, b2, b3 = buttons[1], buttons[2], buttons[3]
  -- 1 group buff
  local missing, low, first, near = groupBuffState()
  -- D-288 (user: "buff everyone in range, with and without reagent; if not reagent cast 1 by 1"): Gift of the Wild
  -- when it is usable now (known + Wild Berries + mana) and 2+ in range lack it; else Mark of the Wild on the next one in
  -- range, one per click (the button moves on to the next after each cast, within a second).
  local mode = ns.GroupBuffMode and ns.GroupBuffMode(def.groupBuff, def.groupIDs) or "unknown"
  b1.mode, b1.near, b1.missing = mode, near, missing
  b1.first = nil
  if mode == "group" and near >= 2 then
    b1:SetAttribute("macrotext", "/cancelform [form]\n/cast " .. def.groupBuff)
    b1.label = def.groupBuff
  else
    b1:SetAttribute("macrotext", first and ("/cancelform [form]\n/cast [@" .. first .. ",help,nodead] " .. def.single) or "")
    b1.label = def.single
    b1.first = first and plain(safe(UnitName, first)) or first
  end
  local how = (b1.label == def.groupBuff) and "Gift" or (near > 0 and "1 by 1" or "far")
  b1.text:SetText(missing > 0 and ("|cffff4d40%d lack|r |cff9e9ea8%s|r"):format(missing, how)
    or (low and low < 300 and ("|cffffcc26%s left|r"):format(fmt(low))) or (low and ("|cff61e061%s|r"):format(fmt(low))) or "|cff61e061All have it|r")
  b1.icon:SetDesaturated(missing == 0 and not (low and low < 300))
  -- D-303: battleground / arena: the game shows addons no buffs, so nobody can be counted. The click still works: Gift
  -- of the Wild if usable (everyone in range), else Mark on the player under your mouse / your friendly target / you.
  b1.hidden = ns.AurasHidden and ns.AurasHidden() or false
  if b1.hidden then
    if mode == "group" then
      b1:SetAttribute("macrotext", "/cancelform [form]\n/cast " .. def.groupBuff)
      b1.label = def.groupBuff
    else
      b1:SetAttribute("macrotext", "/cancelform [form]\n/cast [@mouseover,help,nodead][help,nodead][@player] " .. def.single)
      b1.label = def.single
    end
    b1.text:SetText("|cff9e9ea8PvP: buffs hidden|r")
    b1.icon:SetDesaturated(false)
  end
  b1.name:SetText(b1.label or def.groupBuff) -- the row name: the spell the click casts now (Gift or Mark)
  -- 2 tank buff
  local unit, name, count = nil, nil, 0
  if not b1.hidden then unit, name, count = tankBuffTarget() end
  b2:SetAttribute("macrotext", unit and ("/cancelform [form]\n/cast [@" .. unit .. ",help,nodead] " .. def.tankBuff) or "")
  b2.target = name
  b2.text:SetText(b1.hidden and "|cff9e9ea8?|r" or unit and ("|cff4d99ff%s|r"):format(name) or (count > 0 and "|cff9e9ea8far|r") or "|cff61e061Tanks have it|r")
  b2.icon:SetDesaturated(unit == nil)
  b2.count = count
  -- 4 taunt (D-262): shown for a tank, sized out of combat only (secure button)
  local b4 = buttons[4]
  if b4 then
    local on = T.Setting("tauntOn") and iTank() or false
    b4:SetShown(on)
    b4:SetAttribute("macrotext", on and tauntMacro() or "")
    panel:SetHeight(panelHeight(on and 4 or 3)) -- out of combat (refreshSetup returns in a fight)
    T.learn()
  end
  -- 3 rebirth
  b3:SetAttribute("macrotext", knownAny(def.rezIDs) and rezMacro() or "")
  if ns.db then
    ns.db.raidHelperSeen = { at = time(), members = #order + 1, macroLen = #(b3:GetAttribute("macrotext") or ""),
      first = order[1] and (order[1].name .. " (" .. order[1].role .. ")") or nil }
  end
end

local function refreshLive() -- any time: who the Rebirth click raises, its cooldown
  if not panel or not panel:IsShown() then return end
  local b3 = buttons[3]
  local cd = C_Spell and safe(C_Spell.GetSpellCooldown, def.rez)
  local left = 0
  if type(cd) == "table" and cd.isActive and not isSecret(cd.startTime) and not isSecret(cd.duration) and (cd.duration or 0) > 2 then
    left = math.max(0, cd.startTime + cd.duration - GetTime())
  end
  local who
  for _, o in ipairs(order) do
    local dead = safe(UnitIsDeadOrGhost, o.unit)
    if not isSecret(dead) and dead then
      local ghost = plain(safe(UnitIsGhost, o.unit))
      who = o.name .. " (" .. (ROLE_LABEL[o.role] or "?") .. ")" .. (ghost and " |cffff4d40released|r" or "")
      break
    end
  end
  b3.who = who
  if left > 0 then
    b3.text:SetText(("|cff9e9ea8%s|r"):format(fmt(left)))
  else
    b3.text:SetText(who and ("|cffff4d40%s|r"):format(who) or "|cff61e061Ready|r")
  end
  b3.icon:SetDesaturated(left > 0 or not who)
end

---------------------------------------------------------------------------
-- frame
---------------------------------------------------------------------------
local function tip(self, lines)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(lines[1])
  for k = 2, #lines do GameTooltip_AddNormalLine(GameTooltip, lines[k]) end
  GameTooltip:Show()
end

-- style v2 (D-339, mockup 4.1): rows of a 30 px square icon (dark ring, icon 1 px in, light outline) with the spell name
-- (white) and a state chip under it. Built in build(), out of combat; only textures, lines and a chip frame are added:
-- the secure button's template, attributes and clicks are as before.

local function mkButton(i, spell, name)
  local St = ns.Style
  local b = CreateFrame("Button", name, panel, "SecureActionButtonTemplate")
  b:SetSize(ICON, ICON)
  b:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -30 - (i - 1) * ROW)
  b:RegisterForClicks("AnyUp", "AnyDown") -- a bound key (Rebirth, D-230) fires in the key-down CVar direction (H224);
                                          -- the secure handler acts on one of the two, a mouse click on up
  b:SetAttribute("type", "macro")
  b:SetAttribute("macrotext", "")
  b.ring = b:CreateTexture(nil, "BACKGROUND")
  b.ring:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1)
  b.ring:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
  b.ring:SetColorTexture(0, 0, 0, 0.85)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local tex = safe(C_Spell.GetSpellTexture, spell)
  if tex then b.icon:SetTexture(tex) else b.icon:SetColorTexture(0.3, 0.3, 0.3, 1) end
  b.outline = St.Outline(b, St.EDGE_BTN, "OVERLAY")
  b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.name:SetPoint("TOPLEFT", b, "TOPRIGHT", 8, 0)
  b.name:SetWidth(PANEL_W - PAD - ICON - 8 - PAD)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.name:SetText(spell or "")
  -- state chip (St.Chip): the old status text now sits on a chip plate under the name
  b.chip = St.Chip(b)
  b.chip:SetHeight(16)
  b.chip:SetPoint("BOTTOMLEFT", b, "BOTTOMRIGHT", 8, 0)
  b.text = b.chip.text
  b.text:ClearAllPoints()
  b.text:SetPoint("LEFT", b.chip, "LEFT", 8, 0)
  b.text:SetWidth(CHIP_MAX)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  b:SetScript("OnLeave", function() GameTooltip_Hide() end)
  buttons[i] = b
  return b
end

local function build()
  if panel or not def then return end
  if InCombatLockdown() then pendingBuild = true; return end
  panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  ns.Style.SkinBackdrop(panel) -- D-276
  panel:SetSize(PANEL_W, panelHeight(3))
  local p = ns.db and ns.db.raidHelperPos
  if p then panel:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else panel:SetPoint("LEFT", UIParent, "LEFT", 40, 80) end
  if panel.SetBackdrop then
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  end
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetClampedToScreen(true)
  panel:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local a, _, r, x, y = self:GetPoint()
    if ns.db then ns.db.raidHelperPos = { a, r, x, y } end
  end)
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal") -- HUD title (gold)
  title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -8)
  title:SetText("Raid helper")
  ns.AddCloseButton(panel, { name = "Raid helper panel", size = 18, x = 0, y = 0, protected = true,
    turnOff = function() ns.db.raidHelperOff = true end }) -- D-274 (holds secure buttons: not in combat)
  local b1 = mkButton(1, def.groupBuff)
  b1:SetScript("OnEnter", function(self)
    local why = ({ noreagent = "no reagent for " .. def.groupBuff .. " (Wild Berries)",
      nomana = "not enough mana for " .. def.groupBuff, unknown = def.groupBuff .. " not trained" })[self.mode]
    local lines = { (self.label or def.groupBuff) .. " - the raid" }
    if self.hidden then
      lines[#lines + 1] = "Battleground / arena: the game shows addons nobody's buffs here, so nobody can be counted."
      lines[#lines + 1] = self.label == def.groupBuff and "Click: Gift of the Wild on everyone in range (1 reagent)."
        or ("Click: " .. def.single .. " on the player under your mouse, else your friendly target, else you.")
    elseif (self.missing or 0) == 0 then
      lines[#lines + 1] = "Everyone online and alive has " .. def.single .. " or " .. def.groupBuff .. " (from any druid)."
    elseif self.label == def.groupBuff then
      lines[#lines + 1] = ("Click: one cast buffs all %d in range who lack it (1 reagent, leaves your form)."):format(self.near or 0)
    elseif self.first then
      lines[#lines + 1] = ("Click: %s on %s; click again for the next one in range (%d near, %d lack it)."):format(
        def.single, self.first, self.near or 0, self.missing or 0)
      lines[#lines + 1] = why and ("One by one: " .. why .. ".") or "One by one: only one in range lacks it (saves your reagent)."
    else
      lines[#lines + 1] = "Nobody who lacks it is in range: walk closer. A click casts nothing."
    end
    lines[#lines + 1] = "Best practice: keep it up on the whole raid; buff before the pull, not during it; rebuff under 5 min left;"
    lines[#lines + 1] = "with other druids in the raid, agree who buffs (one cast covers everyone in range)."
    lines[#lines + 1] = "Counts only members who are online and alive. Works only out of a fight."
    tip(self, lines)
  end)
  local b2 = mkButton(2, def.tankBuff)
  b2:SetScript("OnEnter", function(self)
    tip(self, { def.tankBuff .. " - your tanks",
      self.target and ("Click: " .. def.tankBuff .. " on " .. self.target .. ((self.count or 0) > 1 and (" (" .. self.count .. " tanks need it)") or "") .. ".")
        or "No tank needs it now (or none in range).",
      "Tanks = Main Tank (raid menu) or Tank role; set one by hand: /wraid raid tank <name>.",
      "Best practice: Thorns on tanks only, before the pull (10 min); its damage adds threat, so not on damage dealers or healers." })
  end)
  -- named, so a key can click it (binding "CLICK WoWAssistantRaidRebirth:LeftButton", as Blizzard's ActionButton.lua:499):
  -- with a key, "the raid frame under your mouse" works (a mouse click on this button has the mouse over the button)
  local b3 = mkButton(3, def.rez, "WoWAssistantRaidRebirth")
  b3:SetScript("OnEnter", function(self)
    local lines = { def.rez .. " - battle res by priority",
      "Click: the first dead in this order (with its key: the dead player under your mouse first):" }
    local shown = 0
    for _, o in ipairs(order) do
      if (o.druid or (o.role ~= "DAMAGER" and o.role ~= "NONE")) and shown < 8 then
        lines[#lines + 1] = ("  %s (%s%s)"):format(o.name, ROLE_LABEL[o.role] or "?", o.druid and ", druid" or "")
        shown = shown + 1
      end
    end
    lines[#lines + 1] = "  then everyone else (damage / unknown role)."
    lines[#lines + 1] = "Best practice: tank, healer, resurrector (another druid: their Rebirth comes back), then damage dealers (Ten Ton Hammer);"
    lines[#lines + 1] = "don't drop your tank healing to res, and say it in raid chat so nobody doubles up (raid etiquette)."
    lines[#lines + 1] = "30 min cooldown on Forever (Warcraft Tavern): save it for a player the fight needs; after a wipe use Revive."
    lines[#lines + 1] = "Released (ghost) or out of 30 yd = the cast fails: use the key over someone else's raid frame."
    local key = safe(GetBindingKey, REZ_BIND)
    lines[#lines + 1] = key and ("Key: " .. key .. " (mouse over a raid frame + key = that player).")
      or "Bind a key with /wraid raid key <key>, for example /wraid raid key F6. Then key over a raid frame = that player."
    tip(self, lines)
  end)
  -- 4 taunt (D-262): unnamed, so no new global; your bar's Growl works too, this one adds the order + the timer
  if def.taunt then
    local b4 = mkButton(4, def.taunt)
    b4.name:SetText("Taunt swap") -- the chip already names the spell (Growl READY / seconds)
    b4:SetScript("OnEnter", function(self)
      local full = learnedCD()
      tip(self, { def.taunt .. " - taunt swap",
        "Click: " .. def.taunt .. " on the enemy under your mouse, else the boss (boss1), else your target."
          .. (def.aoeTaunt and (" Shift-click: " .. def.aoeTaunt .. " (all nearby enemies, 6 s) if " .. def.taunt .. " missed.") or ""),
        "Text: READY, or the seconds left (timed by the addon: the game hides the times in a fight; "
          .. (full and ("full cooldown " .. full .. " s).") or "use it once outside a fight so it learns the length)."),
        "Amethrax: 3 Crystal Breakers per cycle; each leaves Jagged Wounds (next Breaker +50% for 20 s) on the tank,",
        "so the other tank taunts right after every Breaker. Active tank's back to a wall (knockback); nobody else in front.",
        "The other tank's taunt cooldown can't be seen by any addon: agree in voice who taunts first.",
        "A cooldown swipe on the icon: Blizzard's Cooldown Manager (Advanced Options) can show Growl with its sweep.",
        "Shown when you tank (role / Main Tank) or are in Bear Form, outside a fight. Setup > Raid helper." })
    end)
    b4:Hide()
  end
  panel:Hide()
  local acc, acc2 = 0, 0
  panel:SetScript("OnUpdate", function(_, elapsed)
    acc2 = acc2 + elapsed
    if acc2 >= 0.1 then acc2 = 0; if def.taunt then tauntTick() end; fitChips() end -- chips follow their text
    acc = acc + elapsed
    if acc < 0.5 then return end
    acc = 0
    refreshLive()
  end)
  refreshSetup()
end

function ns.API.RegisterRaid(d)
  if type(d) ~= "table" or not d.rez or def then return end
  def = d
  build()
end

local events = CreateFrame("Frame")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ROLES_ASSIGNED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("BAG_UPDATE_DELAYED") -- D-288: reagent bought / used (H53)
events:RegisterUnitEvent("UNIT_AURA", "player")
ns.LateWorld(events) -- D-351: loaded after login, so PLAYER_ENTERING_WORLD comes once from the core
local auraFrame = CreateFrame("Frame") -- raid members' buffs change: refresh at most every 2 s
local dirty, wait = false, 0
auraFrame:SetScript("OnUpdate", function(_, elapsed)
  wait = wait + elapsed
  if wait < 1 then return end -- D-288: 1 s, so a one-by-one Mark moves on to the next quickly
  wait = 0
  if dirty then dirty = false; refreshSetup() end
end)
auraFrame:RegisterEvent("UNIT_AURA")
auraFrame:SetScript("OnEvent", function() if panel and panel:IsShown() then dirty = true end end)
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_REGEN_ENABLED" and pendingBuild then pendingBuild = false; build() end
  refreshSetup()
end)

ns.API.RegisterCommand("raid", function(arg)
  arg = arg or ""
  local cmd, rest = arg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "on" or cmd == "off" then
    ns.db.raidHelperOff = (cmd == "off") or nil
  elseif cmd == "test" then
    test = not test
  elseif cmd == "tank" or cmd == "healer" or cmd == "dps" then
    if rest == "" then rest = plain(safe(UnitName, "target")) or "" end
    if rest ~= "" then
      ns.db.raidRoles = ns.db.raidRoles or {}
      ns.db.raidRoles[rest] = (cmd == "tank" and "TANK") or (cmd == "healer" and "HEALER") or "DAMAGER"
      ns.print(("raid: %s = %s (your pick, kept until /wraid raid clear)."):format(rest, cmd))
    end
  elseif cmd == "key" then
    -- D-230: bind a key to the Rebirth button (SetBinding + SaveBindings, H113; not in combat)
    if InCombatLockdown() then ns.print("raid: can't set keys in a fight; try again after it."); return end
    local key = rest:upper()
    if key ~= "" then
      local set = safe(GetCurrentBindingSet)
      if set ~= 1 and set ~= 2 then set = 2 end
      if safe(SetBinding, key, REZ_BIND) then
        safe(SaveBindings, set)
        ns.print(("raid: %s = Rebirth by priority (mouse over a raid frame + %s = that player)."):format(key, key))
      else
        ns.print("raid: couldn't set " .. key .. "; try another key.")
      end
    end
  elseif cmd == "clear" then
    ns.db.raidRoles = nil
    ns.print("raid: your role picks cleared.")
  end
  if InCombatLockdown() then ns.print("raid: changes apply after the fight."); return end
  refreshSetup()
  local tops = {}
  for k, o in ipairs(order) do
    if k > 6 then break end
    tops[#tops + 1] = o.name .. " (" .. (ROLE_LABEL[o.role] or "?") .. ")"
  end
  ns.print(("raid helper %s%s; in a raid: %s. Rebirth order: %s. /wraid raid tank|healer|dps <name> (or your target), clear, test, on|off"):format(
    ns.RaidHelperIsOn() and "on" or "off", test and " (test: shows in a party)" or "", tostring(IsInRaid()),
    #tops > 0 and table.concat(tops, ", ") or "-"))
end, "raid helper: Gift of the Wild, Thorns on tanks, Rebirth by role priority (tank > healer > damage); 'tank|healer|dps <name>', 'key <key>' (Rebirth key), 'clear', 'test', 'on|off'")

-- Setup > Raid helper (D-249, D-262)
local function setAndRefresh(fn) return function(v) fn(v); if not InCombatLockdown() then refreshSetup() end end end
ns.RegisterSettings({
  title = "Raid helper",
  items = {
    { kind = "toggle", key = "raidHelperOff", label = "Raid helper panel", get = function() return ns.RaidHelperIsOn() end,
      set = setAndRefresh(function(v) if ns.db then ns.db.raidHelperOff = (not v) or nil end end),
      tip = "The small raid panel: group buff, Thorns on tanks, Rebirth by priority (and the taunt button when you tank)." },
    { kind = "toggle", key = "tauntOn", label = "Taunt button (tanks)", get = function() return T.Setting("tauntOn") end,
      set = setAndRefresh(function(v) T.SetSetting("tauntOn", v) end),
      tip = "Growl button with READY / seconds left, shown when you tank or are in Bear Form. Shift-click = Challenging Roar." },
    { kind = "toggle", key = "tauntSound", label = "Ping when Growl is back", get = function() return T.Setting("tauntSound") end,
      set = function(v) T.SetSetting("tauntSound", v) end,
      tip = "A soft map ping in a fight when your Growl cooldown ends." },
    { kind = "toggle", label = "Test in a party", get = function() return test end,
      set = setAndRefresh(function(v) test = v and true or false end),
      tip = "Shows the raid panel in a 5-player party too, to try it out. Until /reload. Same as \"/wraid raid test\"." },
    { kind = "button", key = "raidRoles", label = "Clear my role picks", run = function()
        if ns.db then ns.db.raidRoles = nil end
        if not InCombatLockdown() then refreshSetup() end
        return "Raid helper: your role picks are cleared; the game's raid roles count again."
      end,
      tip = "Forgets the roles you set with \"/wraid raid tank|healer|dps <name>\" (names can only be typed there). Same as \"/wraid raid clear\"." },
    { kind = "info", lines = 1, get = function() return T.CooldownText() end },
  },
})
