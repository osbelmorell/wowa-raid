-- WoW Assistant: gear check of the raid (character analysis, D-265).
-- User 2026-12-16: "can we do a character analysis as well, check if DPS is low, gear assessment as well?"
-- The combat log has no gear (no COMBATANT_INFO on Forever, H185), so the addon inspects each raid member the way
-- Blizzard's own inspect window does (H186): CanInspect(unit) -> NotifyInspect(unit) -> INSPECT_READY(guid) ->
-- C_PaperDollInfo.GetInspectItemLevel(unit) + GetInventoryItemLink(unit, slot) per slot -> item level per item
-- (C_Item.GetDetailedItemLevelInfo, H50) and enchant yes / no (link field 2, H174).
-- One player at a time, only out of combat and outside a boss encounter, never while Blizzard's inspect window is
-- open; a request with no answer in 4 s is dropped (the server may drop requests silently, H186). Result per player in
-- db.raidGear[name] = { at, cls, ilvl, slots = { { s = label, l = itemLevel, e = enchanted? } }, empty, noEnch, unknown }.
-- Reading other players' gear is what the game's own Inspect does; nothing is sent anywhere (C1).
-- APIs: CanInspect, NotifyInspect, INSPECT_READY, C_PaperDollInfo.GetInspectItemLevel, GetInventoryItemLink (H186, H31),
--   C_PaperDollInfo.GetInventorySlotInfo (H31), C_Item.GetDetailedItemLevelInfo (H50), UnitGUID / UnitName / UnitClass /
--   UnitIsConnected / UnitIsUnit (H20, roster), InCombatLockdown (B31), ENCOUNTER_START / END (H168), C_Timer.After (H35),
--   issecretvalue (H9), time (B9), IsInInstance (B26).
local ADDON_NAME, ns = ...

local G = {}
ns.RaidGear = G

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...) if type(fn) ~= "function" then return end; return passOn(pcall(fn, ...)) end
local function plain(v) if v ~= nil and issecretvalue and issecretvalue(v) then return nil end return v end

local SLOTS = {
  { "HeadSlot", "Head" }, { "NeckSlot", "Neck" }, { "ShoulderSlot", "Shoulders" }, { "BackSlot", "Back", true },
  { "ChestSlot", "Chest", true }, { "WristSlot", "Wrists", true }, { "HandsSlot", "Hands", true }, { "WaistSlot", "Waist" },
  { "LegsSlot", "Legs" }, { "FeetSlot", "Feet", true }, { "Finger0Slot", "Ring 1" }, { "Finger1Slot", "Ring 2" },
  { "Trinket0Slot", "Trinket 1" }, { "Trinket1Slot", "Trinket 2" }, { "MainHandSlot", "Main hand", true },
  { "SecondaryHandSlot", "Off hand" }, { "RangedSlot", "Ranged" },
} -- third field: a slot almost everyone enchants (back, chest, wrists, hands, feet, weapon); others are not judged

local STALE = 30 * 60   -- re-check a player after 30 minutes
local WAIT = 4          -- seconds to wait for INSPECT_READY
local GAP = 1.5         -- seconds between two players

local queue, pending, running = {}, nil, false
local inEncounter = false
local lastNote
local autoSoon = false

local function db() if not ns.db then return nil end; ns.db.raidGear = ns.db.raidGear or {}; return ns.db.raidGear end

-- Cap (audit 2026-12-20 step 3, D-315): keep players checked in the last 14 days, at most the newest 60.
local KEEP_DAYS, KEEP_MAX = 14, 60
local function cap(t)
  local now, list = time(), {}
  for name, r in pairs(t) do
    if type(r) ~= "table" or now - (r.at or 0) > KEEP_DAYS * 86400 then t[name] = nil
    else list[#list + 1] = { name, r.at or 0 } end
  end
  if #list > KEEP_MAX then
    table.sort(list, function(x, y) return x[2] > y[2] end)
    for i = KEEP_MAX + 1, #list do t[list[i][1]] = nil end
  end
end
ns.SaveCap("raidGear", cap)
G.Cap = cap
local function short(n) return n and (n:match("^([^%-]+)") or n) end

local function blocked()
  if InCombatLockdown() or inEncounter then return "in a fight" end
  if InspectFrame and InspectFrame.IsShown and InspectFrame:IsShown() then return "the inspect window is open" end
  return nil
end

-- read the inspected (or your own) gear; returns the record, or nil when item data is not loaded yet
local function readUnit(unit)
  local rec = { at = time(), slots = {}, empty = {}, noEnch = {}, unknown = 0 }
  local _, cls = safe(UnitClass, unit)
  rec.cls = plain(cls)
  local isMe = safe(UnitIsUnit, unit, "player")
  if isMe then
    rec.ilvl = nil -- own average comes from the slots below (GetInspectItemLevel is for the inspected unit)
  else
    rec.ilvl = plain(safe(C_PaperDollInfo.GetInspectItemLevel, unit))
  end
  local sum, n, missing = 0, 0, 0
  for _, s in ipairs(SLOTS) do
    local id = safe(C_PaperDollInfo.GetInventorySlotInfo, s[1])
    local link = id and plain(safe(GetInventoryItemLink, unit, id))
    if type(link) == "string" then
      local lvl = plain(safe(C_Item.GetDetailedItemLevelInfo, link))
      local ench = link:match("|Hitem:%-?%d+:(%-?%d*)")
      local e
      if ench ~= nil then e = (tonumber(ench) or 0) > 0 end
      rec.slots[#rec.slots + 1] = { s = s[2], l = lvl, e = e }
      if lvl then
        sum = sum + lvl; n = n + 1
      else
        missing = missing + 1
      end
      if s[3] and e == false then rec.noEnch[#rec.noEnch + 1] = s[2] end
    elseif s[1] ~= "SecondaryHandSlot" and s[1] ~= "RangedSlot" then
      rec.empty[#rec.empty + 1] = s[2] -- an off hand / ranged slot can be empty on purpose (two-hander, no ranged)
    end
  end
  rec.unknown = missing
  if (not rec.ilvl or rec.ilvl <= 0) and n > 0 then rec.ilvl = sum / n end
  if #rec.slots == 0 then return nil end
  return rec, missing
end

local step
local function finishOne(name, rec)
  local t = db()
  if t and rec then
    if not t[name] then
      local n = 0
      for _ in pairs(t) do n = n + 1 end
      if n >= KEEP_MAX + 20 then cap(t) end -- a long session in many raids: trim now, not only at the next load
    end
    t[name] = rec
  end
  if ns.RaidGuideRefresh then ns.RaidGuideRefresh() end
  if ns.RaidReportsRefresh then ns.RaidReportsRefresh() end
end

local function tryRead(p, tries)
  if pending ~= p then return end
  p.ready = true
  local rec, missing = readUnit(p.unit)
  if rec and missing > 0 and tries < 3 then
    C_Timer.After(1, function() tryRead(p, tries + 1) end) -- item data still loading
    return
  end
  pending = nil
  finishOne(p.name, rec)
  C_Timer.After(GAP, step)
end

step = function()
  if pending then return end
  local why = blocked()
  if why then running = false; return end
  local nextOne = table.remove(queue, 1)
  if not nextOne then
    running = false
    if lastNote then ns.print(lastNote); lastNote = nil end
    return
  end
  running = true
  local unit, name = nextOne.unit, nextOne.name
  if safe(UnitName, unit) == nil or not safe(UnitIsConnected, unit) then C_Timer.After(0.1, step); return end
  if safe(UnitIsUnit, unit, "player") then
    finishOne(name, (readUnit("player")))
    C_Timer.After(0.1, step)
    return
  end
  if not safe(CanInspect, unit) then C_Timer.After(0.1, step); return end -- out of range or not inspectable now
  local p = { unit = unit, name = name, guid = plain(safe(UnitGUID, unit)), t = GetTime() }
  pending = p
  safe(NotifyInspect, unit)
  C_Timer.After(WAIT, function()
    if pending == p and not p.ready then pending = nil; C_Timer.After(0.1, step) end -- no answer: skip, try again on the next round
  end)
end

-- Queue the raid (force = everyone, else only players not checked in the last 30 minutes) and start.
function G.Check(force, quiet)
  local R = ns.RaidRoster and ns.RaidRoster()
  if not R or #R.list == 0 then if not quiet then ns.print("gear check: join a group or raid first.") end return 0 end
  local why = blocked()
  if why then if not quiet then ns.print("gear check: not now (" .. why .. "); it starts when the fight is over.") end return 0 end
  local t = db() or {}
  local now = time()
  queue = {}
  for _, p in ipairs(R.list) do
    local name = short(p.name)
    local old = t[name]
    if force or not old or now - (old.at or 0) > STALE then queue[#queue + 1] = { unit = p.unit, name = name } end
  end
  if #queue > 0 and not quiet then
    lastNote = ("gear check done: %d player(s) asked. Players out of range were skipped; run it again near them."):format(#queue)
    ns.print(("gear check: inspecting %d player(s), one every few seconds, never in a fight."):format(#queue))
  end
  if not running then step() end
  return #queue
end

function G.Get(name) local t = db(); return t and t[short(name)] end
function G.Busy() return running, #queue end

-- the raid's item level median and this player's place in it
function G.Median()
  local t, xs = db() or {}, {}
  local R = ns.RaidRoster and ns.RaidRoster()
  if R then
    for _, p in ipairs(R.list) do local r = t[short(p.name)]; if r and r.ilvl then xs[#xs + 1] = r.ilvl end end
  end
  if #xs == 0 then for _, r in pairs(t) do if r.ilvl then xs[#xs + 1] = r.ilvl end end end
  table.sort(xs)
  if #xs == 0 then return nil, 0 end
  local m = math.floor(#xs / 2)
  if #xs % 2 == 1 then return xs[m + 1], #xs end
  return (xs[m] + xs[m + 1]) / 2, #xs
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("INSPECT_READY")
ev:RegisterEvent("ENCOUNTER_START")
ev:RegisterEvent("ENCOUNTER_END")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:SetScript("OnEvent", function(_, event, a1)
  if event == "INSPECT_READY" then
    local guid = plain(a1)
    local p = pending
    if p and guid and guid == p.guid then tryRead(p, 0) end
  elseif event == "ENCOUNTER_START" then
    inEncounter = true
  elseif event == "ENCOUNTER_END" then
    inEncounter = false
  elseif event == "PLAYER_REGEN_ENABLED" then
    if #queue > 0 and not running then C_Timer.After(2, step) end
  elseif event == "GROUP_ROSTER_UPDATE" then
    -- automatic check (Setup > Raid guide > Gear check on its own): new raid members, out of combat, in a raid
    -- not in a battleground / arena (D-315: a battleground is a raid group too; 653 strangers were saved in 3 days)
    local _, kind = safe(IsInInstance)
    if ns.RaidSet and ns.RaidSet.Get("raidGearAuto") and safe(IsInRaid) and not running and kind ~= "pvp" and kind ~= "arena" then
      if not autoSoon then
        autoSoon = true
        C_Timer.After(5, function() autoSoon = false; if not running then G.Check(false, true) end end)
      end
    end
  end
end)
