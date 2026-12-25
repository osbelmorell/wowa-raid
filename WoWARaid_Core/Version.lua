-- WoWA Raid: "is there a newer version?" (D-358). The addon has no internet (CLAUDE.md rule 4), so it asks the guild: once
-- per login it tells your guild (and your group when it forms) which version you run. Anyone on an older version gets one
-- whisper back with the newer number. When a newer one is seen, the Raid Journal and chat say so once, with how to update
-- (double-click Install-WoWA-Raid.cmd again). Only members of the allowed guilds run WoWA Raid, so only they answer.
-- APIs (docs/research.md): C_ChatInfo.RegisterAddonMessagePrefix / SendAddonMessage / InChatMessagingLockdown, CHAT_MSG_ADDON
--   (H101), chat types GUILD / WHISPER (H233, H232), IsInGuild (H230), UnitExists("raid1"/"party1") (H51),
--   GROUP_ROSTER_UPDATE (H51), InCombatLockdown (B31), C_Timer.After (H14), time (B9), issecretvalue (H9).
local ADDON_NAME, ns = ...

local V = {}
ns.Version = V
local PREFIX = "WoWARaidV"
V.HOME = "github.com/osbelmorell/wowa-raid/releases/latest" -- where the installer lives (D-353)

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...) if type(fn) ~= "function" then return end; return passOn(pcall(fn, ...)) end
local function plain(v) if v ~= nil and issecretvalue and issecretvalue(v) then return nil end return v end
local function short(n) if type(n) ~= "string" then return nil end return n:match("^([^%-]+)") or n end

-- "1.10.2" > "1.9.9": compare number by number; anything that is not a version counts as older
local function parts(v)
  local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)$")
  if not a then return nil end
  return { tonumber(a), tonumber(b), tonumber(c) }
end
function V.Newer(x, y) -- true when x is newer than y
  local p, q = parts(x), parts(y)
  if not p then return false end
  if not q then return true end
  for i = 1, 3 do
    if p[i] ~= q[i] then return p[i] > q[i] end
  end
  return false
end

local told, answered, sentGroup = false, {}, 0

-- the newest version seen from others (kept between sessions; dropped once you have caught up)
function V.Newest()
  local n = ns.db and ns.db.newestSeen
  if n and not V.Newer(n.ver, ns.VERSION) then ns.db.newestSeen = nil; n = nil end -- not-a-setting: caught up
  return n
end

-- one line for the journal: "v1.2.0 · up to date as far as your guild knows" or the update hint
function V.Status()
  local n = V.Newest()
  if n then
    return ("v%s · %s is out (%s has it). Update: double-click Install-WoWA-Raid.cmd again."):format(ns.VERSION, n.ver, n.from or "a guildmate"), true
  end
  return ("v%s · no newer version seen in your guild"):format(ns.VERSION), false
end

local function send(chType, target)
  if InCombatLockdown() or plain(safe(C_ChatInfo.InChatMessagingLockdown)) then return end
  safe(C_ChatInfo.SendAddonMessage, PREFIX, "V|" .. ns.VERSION, chType, target)
end

local function myName() return short(plain(safe(UnitName, "player"))) end

local function onMessage(text, chType, sender)
  text, sender = plain(text), plain(sender)
  if type(text) ~= "string" then return end
  local ver = text:match("^V|(%d+%.%d+%.%d+)$")
  local who = short(sender)
  if not ver or not who or who == myName() then return end
  if V.Newer(ver, ns.VERSION) then
    local n = V.Newest()
    if not n or V.Newer(ver, n.ver) then
      ns.db.newestSeen = { ver = ver, from = who, t = time() } -- not-a-setting: newest version seen in the guild
    end
    if not told then
      told = true
      ns.print(("WoWA Raid %s is out (%s has it). Update: double-click Install-WoWA-Raid.cmd again (%s)."):format(ver, who, V.HOME))
    end
    if ns.RaidJournalRefresh then pcall(ns.RaidJournalRefresh) end
  elseif V.Newer(ns.VERSION, ver) and not answered[who] then
    answered[who] = true -- one whisper per player per session
    send("WHISPER", sender)
  end
end

safe(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:SetScript("OnEvent", function(_, event, prefix, text, chType, sender)
  local ok, err = pcall(function()
    if event == "CHAT_MSG_ADDON" then
      if prefix == PREFIX then onMessage(text, chType, sender) end
    elseif event == "GROUP_ROSTER_UPDATE" then
      -- tell the group once when it forms, then at most every 10 minutes
      if time() - sentGroup < 600 then return end
      local ch = safe(UnitExists, "raid1") and "RAID" or (safe(UnitExists, "party1") and "PARTY") or nil
      if ch then sentGroup = time(); ns.Debounce("versionGroup", 5, function() send(ch) end) end
    end
  end)
  if not ok then ns.print("version check error: " .. tostring(err)) end
end)

-- once per login: tell the guild, 15 s after loading (the chat channels are up by then)
C_Timer.After(15, function()
  if safe(IsInGuild) then send("GUILD") end
end)

ns.API.RegisterCommand("version", function()
  local s = V.Status()
  ns.print(s)
  ns.print("Installer: " .. V.HOME)
end, "your version, and whether a guildmate runs a newer one")

ns.RegisterSettings({
  title = "About WoWA Raid",
  items = {
    { kind = "info", lines = 2, get = function() return (V.Status()) end },
    { kind = "button", label = "Open Help", tip = "Read me, commands, settings and how to update, in the Raid Journal.",
      run = function() if ns.RaidGuideOpen then ns.RaidGuideOpen("help") end end },
  },
})
