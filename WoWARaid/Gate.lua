-- WoWA Raid: the gate (D-351, user 2026-12-25: "mandatory for it to work if they are in the same guild or other guild that I
-- can share with"). This small addon is always on. After login it reads your guild; if it is on the list in Data\Guilds.lua
-- it loads the raid assistant itself (WoWARaid_Core, load on demand). Otherwise nothing of the raid code runs, and one
-- chat line says why. It owns /wraid and hands each line to the raid assistant once that is loaded.
-- Guild data comes in late after login (the game sends PLAYER_GUILD_UPDATE when it arrives), so the gate asks again on
-- that event and every few seconds for up to 30 s before it gives up.
-- APIs (docs/research.md H230): IsInGuild() -> bool (PlayerScriptDocumentation.lua); GetGuildInfo("player") -> guild name
-- first (Forever UI: InstanceDifficulty.lua:219, AlertFrameSystems.lua:355); PLAYER_GUILD_UPDATE (GuildInfoDocumentation.lua);
-- PLAYER_LOGIN, PLAYER_ENTERING_WORLD (B31); C_AddOns.LoadAddOn / IsAddOnLoaded (B19, B31); LoadOnDemand + Dependencies
-- (B17, B18); C_Timer.After (H14); SLASH_* / SlashCmdList, print (FrameXML globals).
local ADDON_NAME, ns = ...

ns.VERSION = "1.11.0"
local CORE = "WoWARaid_Core"
local TRIES, EVERY = 10, 3 -- ask for the guild up to 10 times, 3 s apart

local function out(msg) print("|cffffd161WoWA Raid|r: " .. tostring(msg)) end

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return passOn(pcall(fn, ...))
end
local function plain(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

local function norm(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()) end

-- the player's guild name, false = surely in no guild, nil = not known yet
local function myGuild()
  local name = plain(safe(GetGuildInfo, "player"))
  if type(name) == "string" and name ~= "" then return name end
  if plain(safe(IsInGuild)) == false then return false end
  return nil
end

local function allowed(name)
  if type(name) ~= "string" then return false end
  for _, g in ipairs(ns.GUILDS or {}) do
    if norm(g) == norm(name) then return true end
  end
  return false
end

local function listText()
  if not ns.GUILDS or #ns.GUILDS == 0 then return "no guild yet (Data\\Guilds.lua is empty)" end
  return table.concat(ns.GUILDS, ", ")
end

local state = "waiting" -- waiting | loaded | blocked | failed
local tries, said = 0, false

local function decide(final)
  if state == "loaded" then return end
  local g = myGuild()
  if g == nil and not final then return end -- ask again later
  if allowed(g) then
    if not safe(C_AddOns.IsAddOnLoaded, CORE) then
      local ok, reason = safe(C_AddOns.LoadAddOn, CORE)
      if not ok then
        state = "failed"
        out(("could not load the raid assistant (%s). In the AddOns list, turn on \"WoWA Raid - Core\"."):format(tostring(reason)))
        return
      end
    end
    state = "loaded"
    return
  end
  state = "blocked"
  if not said then
    said = true
    out(("works only for members of: %s. Your guild: %s. Ask the raid lead for a copy that lists your guild.")
      :format(listText(), g and g or "none"))
  end
end

local function poll()
  if state == "loaded" then return end
  tries = tries + 1
  decide(tries >= TRIES)
  if state == "waiting" then C_Timer.After(EVERY, poll) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_GUILD_UPDATE")
ev:SetScript("OnEvent", function(self, event, unit)
  if event == "PLAYER_ENTERING_WORLD" then
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    C_Timer.After(1, poll)
  elseif event == "PLAYER_GUILD_UPDATE" then
    -- you joined or left a guild, or the guild data arrived: a blocked player who joins a listed guild gets it at once
    if state ~= "loaded" and (unit == nil or unit == "player") then
      if state == "blocked" then state = "waiting"; said = false end
      decide(false)
    end
  end
end)

SLASH_WOWARAID1 = "/wraid"
SlashCmdList.WOWARAID = function(msg)
  local cmd = norm((msg or ""):match("^%s*(%S*)"))
  if cmd == "guild" then
    local g = myGuild()
    out(("guilds on the list: %s."):format(listText()))
    out(("your guild: %s (%s)."):format(g and g or (g == false and "none" or "not known yet"),
      allowed(g) and "on the list" or "not on the list"))
    return
  end
  if state == "loaded" and WoWARaid and WoWARaid.Slash then
    WoWARaid.Slash(msg)
  elseif state == "waiting" then
    out("still reading your guild; try again in a few seconds.")
  else
    out(("WoWA Raid is off: it works only for members of %s. /wraid guild shows yours."):format(listText()))
  end
end
