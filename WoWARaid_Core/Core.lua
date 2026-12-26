-- WoWA Raid: core of the stand-alone raid assistant (D-351, user 2026-12-25: "make it its own addon, detached from the main
-- one, we want to share it with other team members"). Loaded on demand by WoWARaid (Gate.lua) once your guild is on its
-- list. It gives the raid files the same small helpers WoW Assistant's core gave them (ns.db, ns.print, ns.Loop,
-- ns.Debounce, ns.SaveCap, windows that move and close, slash commands), so the raid code itself did not change.
-- WoW Assistant is NOT needed. With both installed, each keeps its own saved data; the first load here copies the raid
-- data WoW Assistant had saved (WoWAssistantDB) so your raid history and picks come along.
-- APIs (docs/research.md): CreateFrame / RegisterEvent, ADDON_LOADED (B11); PLAYER_ENTERING_WORLD (B31);
--   InCombatLockdown (B31); C_Timer.After (H14); frame:GetScript("OnEvent") (H214 d); GetTime (SystemTimeDocumentation.lua:57);
--   UIPanelCloseButton (B35); Button:RegisterForClicks, GameTooltip (B41); Frame:HookScript (H98);
--   Frame:SetMovable / RegisterForDrag / StartMoving / StopMovingOrSizing / SetClampedToScreen / SetToplevel (B34);
--   GetPoint secret only when anchored to a secret frame (H18); issecretvalue (H9).

local ADDON_NAME, ns = ...

ns.VERSION = "1.12.0"
ns.SCHEMA_VERSION = 1
ns.CAPPED_KEYS = { "raidGear" } -- CAPPED_KEYS: each registers ns.SaveCap(key, fn) in its own file (verify check 22)
local saveCaps = {}
function ns.SaveCap(key, fn) saveCaps[#saveCaps + 1] = { key = key, fn = fn } end

local function out(msg)
  print("|cffffd161WoWA Raid|r: " .. tostring(msg))
end
ns.print = out

-- Public API: the global table WoWARaid. Gate.lua (the always-loaded part) hands /wraid to API.Slash; WoW Assistant may
-- call API.OpenJournal / API.InZone / API.BagNames when both addons are on.
local API = {}
WoWARaid = API
ns.API = API
API.version = ns.VERSION
API.Print = out

-- A repeating job that runs only while active() is true (same as WoW Assistant's ns.Loop, D-316).
function ns.Loop(name, interval, active, work, onStop)
  local L, running, warned = {}, false, false
  local function isActive() local ok, v = pcall(active); return ok and v and true or false end
  local function tick()
    if not isActive() then
      running = false
      if onStop then pcall(onStop) end
      return
    end
    local ok, err = pcall(work)
    if not ok and not warned then
      warned = true
      out(name .. " error: " .. tostring(err) .. ". If it stops, /reload.")
    end
    C_Timer.After(interval, tick)
  end
  function L.Wake()
    if running or not isActive() then return end
    running = true
    C_Timer.After(interval, tick)
  end
  function L.Running() return running end
  return L
end

-- ns.Debounce(key, delay, fn): run fn once, delay seconds after the LAST call with this key (D-317).
local debounceGen = {}
function ns.Debounce(key, delay, fn)
  local gen = (debounceGen[key] or 0) + 1
  debounceGen[key] = gen
  C_Timer.After(delay, function()
    if debounceGen[key] ~= gen then return end
    local ok, err = pcall(fn)
    if not ok then out("error in " .. tostring(key) .. ": " .. tostring(err)) end
  end)
end

---------------------------------------------------------------------------
-- Late start: this addon loads after the login screen (the gate waits for your guild), so PLAYER_ENTERING_WORLD has
-- already gone by. A raid file that needs it calls ns.LateWorld(frame); its own handler then gets that event once,
-- a moment after loading (GetScript, H214 d). A second real PLAYER_ENTERING_WORLD later (a loading screen) is normal.
---------------------------------------------------------------------------
local lateFrames = {}
function ns.LateWorld(frame) lateFrames[#lateFrames + 1] = frame end
local function replayWorld()
  for _, f in ipairs(lateFrames) do
    local h = f:GetScript("OnEvent")
    if h then
      local ok, err = pcall(h, f, "PLAYER_ENTERING_WORLD", false, false)
      if not ok then out("start error: " .. tostring(err)) end
    end
  end
end

---------------------------------------------------------------------------
-- Windows: saved positions, drag to move, close button (same rules as WoW Assistant, D-014, D-019, D-274)
---------------------------------------------------------------------------
function ns.SavePosition(frame, key)
  local r = { pcall(frame.GetPoint, frame, 1) }
  local ok, point, relPoint, x, y = r[1], r[2], r[4], r[5], r[6]
  if not ok or not point then return end
  if issecretvalue and (issecretvalue(x) or issecretvalue(y)) then return end
  ns.db.positions = ns.db.positions or {}
  ns.db.positions[key] = { point = point, relPoint = relPoint, x = x, y = y }
end

function ns.RestorePosition(frame, key)
  local p = ns.db and ns.db.positions and ns.db.positions[key]
  if type(p) ~= "table" or not p.point then return end
  frame:ClearAllPoints()
  frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
end

function ns.IsLocked() return ns.db and ns.db.locked and true or false end
function ns.IsFrameLocked(key)
  return ns.db and ns.db.lockedFrames and ns.db.lockedFrames[key] and true or false
end
function ns.SetFrameLocked(key, on)
  if not ns.db then return end
  ns.db.lockedFrames = ns.db.lockedFrames or {}
  ns.db.lockedFrames[key] = on and true or nil
end
function ns.SetLocked(on)
  if ns.db then
    if on then ns.db.locked = true else ns.db.locked = nil end
  end
end

function ns.MakeMovable(frame, key)
  frame:SetToplevel(true)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self)
    if ns.db and (ns.db.locked or ns.IsFrameLocked(key)) then return end
    self:StartMoving()
  end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    ns.SavePosition(self, key)
  end)
  ns.RestorePosition(frame, key)
end

local closedWindows = {}
local function closeTip(self)
  local o = self.wowaOpts
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(o.name or "Close")
  GameTooltip:AddLine(o.onClose and "Click: close." or "Click: close. It comes back after /reload, or with /wraid setup > Show closed windows again.", 1, 1, 1, true)
  if o.turnOff then
    GameTooltip:AddLine("Right-click: turn " .. (o.name or "it") .. " off. Turn it back on in /wraid setup.", 1, 0.82, 0, true)
  end
  GameTooltip:Show()
end

function ns.AddCloseButton(frame, opts)
  opts = opts or {}
  local b = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  ns.Style.SkinClose(b)
  local s = opts.size or 20
  b:SetSize(s, s)
  b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", opts.x or 2, opts.y or 2)
  b:SetFrameLevel(frame:GetFrameLevel() + 20)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.wowaOpts = opts
  if not opts.onClose then
    frame:HookScript("OnShow", function(self)
      if self.wowaClosed and not (opts.protected and InCombatLockdown()) then
        self.wowaBlockedAt = GetTime()
        self:Hide()
      end
    end)
    if opts.reopenOn then
      local ev = CreateFrame("Frame")
      for _, e in ipairs(opts.reopenOn) do ev:RegisterEvent(e) end
      ev:SetScript("OnEvent", function()
        if not frame.wowaClosed then return end
        frame.wowaClosed = nil
        if frame.wowaBlockedAt == GetTime() and not (opts.protected and InCombatLockdown()) then frame:Show() end
      end)
    end
    closedWindows[#closedWindows + 1] = frame
  end
  b:SetScript("OnClick", function(_, button)
    if opts.protected and InCombatLockdown() then out("can't close that in a fight (it has action buttons). Try again when the fight ends."); return end
    GameTooltip_Hide()
    if button == "RightButton" and opts.turnOff then
      opts.turnOff()
      frame:Hide()
      out((opts.name or "That window") .. " turned off. Turn it back on in /wraid setup.")
    elseif opts.onClose then
      opts.onClose()
    else
      frame.wowaClosed = true
      frame:Hide()
    end
  end)
  b:SetScript("OnEnter", closeTip)
  b:SetScript("OnLeave", function() GameTooltip_Hide() end)
  frame.wowaClose = b
  return b
end

function ns.ReopenClosedWindows()
  local n = 0
  for _, f in ipairs(closedWindows) do
    if f.wowaClosed then n = n + 1; f.wowaClosed = nil end
  end
  return n
end

---------------------------------------------------------------------------
-- Saved data. Migration 0 -> 1: copy the raid keys WoW Assistant saved (it is loaded first when it is on: this addon
-- loads after login). Copy only: WoW Assistant's own file is left as it was.
---------------------------------------------------------------------------
local FROM_WOWA = { -- FROM_WOWA begin (every saved key the raid files use)
  "bdButtonImage", "bdJournalID", "bossNpc", "bossSpot", "raidCardOff", "raidEncounters", "raidGear", "raidHelperOff",
  "raidHelperPos", "raidHelperSeen", "raidKills", "raidLastPull", "raidMapProbe", "raidMaps", "raidMark", "raidOwnBars",
  "raidPick", "raidPulls", "raidRoles", "raidScale", "raidSet", "raidTargets", "taunt", "tauntCD", "walkMode",
} -- FROM_WOWA end
local FROM_WOWA_POS = { "raidcard", "raidbars", "raidcopy", "raidguide", "raidreview" }
local FROM_WOWA_FOLDS = { "journal", "reports" }

local function copyFromWoWA(db)
  local old = WoWAssistantDB
  if type(old) ~= "table" then return 0 end
  local n = 0
  for _, k in ipairs(FROM_WOWA) do
    if old[k] ~= nil and db[k] == nil then db[k] = old[k]; n = n + 1 end
  end
  if type(old.positions) == "table" then
    db.positions = db.positions or {}
    for _, k in ipairs(FROM_WOWA_POS) do db.positions[k] = db.positions[k] or old.positions[k] end
  end
  if type(old.folds) == "table" then
    db.folds = db.folds or {}
    for _, k in ipairs(FROM_WOWA_FOLDS) do db.folds[k] = db.folds[k] or old.folds[k] end
  end
  if type(old.lockedFrames) == "table" and old.lockedFrames.raidbars then ns.SetFrameLocked("raidbars", true) end
  return n
end

local function initDB()
  if type(WoWARaidDB) ~= "table" then WoWARaidDB = {} end
  local db = WoWARaidDB
  ns.db = db
  db.schemaVersion = db.schemaVersion or 0
  if db.schemaVersion < 1 then
    local n = copyFromWoWA(db)
    if n > 0 then out(("copied your raid data from WoW Assistant (%d saved items)."):format(n)) end
    db.schemaVersion = 1
  end
  for _, c in ipairs(saveCaps) do
    if type(db[c.key]) == "table" then
      local ok, err = pcall(c.fn, db[c.key], db)
      if not ok then db.lastCapError = c.key .. ": " .. tostring(err) end
    end
  end
  db.loadCount = (db.loadCount or 0) + 1
  db.lastLoadedVersion = ns.VERSION
end

---------------------------------------------------------------------------
-- Slash commands: /wraid (Gate.lua owns the slash and hands every line here once this addon is loaded)
---------------------------------------------------------------------------
local commands, helpLines = {}, {}
function API.RegisterCommand(name, fn, help)
  commands[name] = fn
  if help then helpLines[#helpLines + 1] = ("  /wraid %s - %s"):format(name, help) end
end

local function cmdHelp()
  out("commands:")
  out("  /wraid - the Raid Journal")
  out("  /wraid setup - every WoWA Raid setting")
  for _, line in ipairs(helpLines) do out(line) end
  out("  /wraid guild - which guilds may use WoWA Raid, and yours")
  out("  /wraid help - this list")
end
API.RegisterCommand("help", cmdHelp)
API.RegisterCommand("lock", function()
  ns.SetLocked(not ns.IsLocked())
  out(ns.IsLocked() and "windows locked (they can't be dragged)." or "windows unlocked (drag to move).")
end, "lock / unlock all WoWA Raid windows in place")

function ns.RunCommand(name, arg)
  local handler = commands[name]
  if not handler then out("'" .. tostring(name) .. "' is not a WoWA Raid command. /wraid help") return end
  local ok, err = pcall(handler, arg or "")
  if not ok then out(name .. " failed: " .. tostring(err)) end
end

function API.Slash(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    if ns.RaidGuideToggle then ns.RaidGuideToggle() end
    return
  end
  if commands[cmd] then ns.RunCommand(cmd, rest) else cmdHelp() end
end

-- For WoW Assistant (it calls these when both addons are on; each is nil-safe on its side)
function API.OpenJournal(boss) if ns.RaidGuideOpen then ns.RaidGuideOpen(boss) end end
function API.InZone() return ns.RaidInZone and ns.RaidInZone() or false end
function API.BagNames(names) return ns.RaidBagNames and ns.RaidBagNames(names) or {} end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
    self:UnregisterEvent("ADDON_LOADED")
    initDB()
    out(("v%s loaded. /wraid opens the Raid Journal, /wraid help lists the rest."):format(ns.VERSION))
    C_Timer.After(1, replayWorld)
  end
end)
