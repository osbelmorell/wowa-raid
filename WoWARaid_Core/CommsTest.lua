-- WoWA Raid: raid message test (raid plan step 1a, D-352). Answers one question before the master / mini plan is built:
-- do addon messages reach the raid inside a raid instance, between pulls and during a boss? Every send and every message
-- received is logged with where it happened (instance type, boss on, in combat, chat lockdown) and the game's send result.
-- Auto: 3 s after a boss starts and 5 s after it ends it sends one test ping (Setup > Raid message test, on by default).
-- Others with WoWA Raid answer each ping (when the game lets them), so one raider can see who got it. Alone, it whispers your
-- own character (H232), so one player can run the whole test: solo an old boss in a raid or dungeon. /wraid comms shows it.
-- APIs (docs/research.md): C_ChatInfo.RegisterAddonMessagePrefix / SendAddonMessage / InChatMessagingLockdown,
--   CHAT_MSG_ADDON (H101), WHISPER to your own name + UnitName (H232, H51), ENCOUNTER_START / ENCOUNTER_END (H145), IsInInstance (B26),
--   InCombatLockdown (B31), UnitExists("raid1"/"party1") (H51), C_Timer.After (H14), time / date (B9), issecretvalue (H9).
local ADDON_NAME, ns = ...

local PREFIX = "WoWARaidT"
local KEEP = 60
local C = {}
ns.CommsTest = C

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...) if type(fn) ~= "function" then return end; return passOn(pcall(fn, ...)) end
local function plain(v) if v ~= nil and issecretvalue and issecretvalue(v) then return nil end return v end

local bossOn = false
local seq = 0

local function myName()
  local n = plain(safe(UnitName, "player"))
  return type(n) == "string" and n or nil
end

local function shortName(s)
  if type(s) ~= "string" then return nil end
  return s:match("^([^%-]+)") or s
end

-- RAID / PARTY in a group; alone it whispers your own character (solo test, H232), target = your name
local function channel()
  if safe(UnitExists, "raid1") then return "RAID" end
  if safe(UnitExists, "party1") then return "PARTY" end
  local me = myName()
  if me then return "WHISPER", me end
end

-- where we are right now, as a short code: "raid,boss,combat,lock" style flags
local function context()
  local _, kind = safe(IsInInstance)
  kind = plain(kind) or "?"
  return {
    where = kind,
    boss = bossOn,
    combat = InCombatLockdown() and true or false,
    lock = plain(safe(C_ChatInfo.InChatMessagingLockdown)) and true or false,
  }
end

local function ctxCode(c)
  return ("%s%s%s%s"):format(c.where, c.boss and "+boss" or "", c.combat and "+combat" or "", c.lock and "+lock" or "")
end

local function log(entry)
  if not ns.db then return end
  ns.db.commsTest = ns.db.commsTest or {} -- not-a-setting: test log (evidence for D-352)
  local l = ns.db.commsTest
  entry.t = time()
  l[#l + 1] = entry
  while #l > KEEP do table.remove(l, 1) end
end

-- why: "auto-start", "auto-end", "manual"
function C.Send(why)
  local ch, target = channel()
  local c = context()
  if not ch then
    log({ kind = "send", why = why, ctx = ctxCode(c), res = "no name" })
    return "could not read your character name: nothing sent"
  end
  seq = seq + 1
  local res = plain(safe(C_ChatInfo.SendAddonMessage, PREFIX, ("P|%d|%s"):format(seq, ctxCode(c)), ch, target))
  log({ kind = "send", why = why, ch = ch, id = seq, ctx = ctxCode(c), res = res == nil and "nil" or tostring(res) })
  return ("test ping %d sent to %s (%s): result %s"):format(seq, ch == "WHISPER" and "yourself" or ch, ctxCode(c), tostring(res))
end

local function onMessage(text, chType, sender)
  text, sender = plain(text), plain(sender)
  if type(text) ~= "string" then return end
  local kind, id, theirCtx = text:match("^([PA])|(%d+)|(.*)$")
  if not kind then return end
  local c = context()
  local fromMe = shortName(sender) ~= nil and shortName(sender) == myName()
  log({ kind = fromMe and "recv-self" or (kind == "P" and "recv-ping" or "recv-answer"), from = sender or "?", ch = chType,
    id = tonumber(id), theirs = theirCtx, ctx = ctxCode(c) })
  if kind == "P" and not fromMe then
    -- answer the ping (one message) so the sender sees who got it; the result is logged too
    local res = plain(safe(C_ChatInfo.SendAddonMessage, PREFIX, ("A|%s|%s"):format(id, ctxCode(c)), chType,
      chType == "WHISPER" and sender or nil))
    log({ kind = "answer", to = sender or "?", ch = chType, id = tonumber(id), ctx = ctxCode(c),
      res = res == nil and "nil" or tostring(res) })
  end
end

-- one line per log entry, newest last
function C.Lines(max)
  local l = ns.db and ns.db.commsTest or {}
  local out = {}
  for i = math.max(1, #l - (max or 12) + 1), #l do
    local e = l[i]
    local when = date("%H:%M:%S", e.t or 0)
    if e.kind == "send" then
      out[#out + 1] = ("%s sent #%s (%s) in %s: result %s"):format(when, tostring(e.id or "-"), e.why or "?", e.ctx or "?", e.res or "?")
    elseif e.kind == "answer" then
      out[#out + 1] = ("%s answered #%s to %s in %s: result %s"):format(when, tostring(e.id), e.to or "?", e.ctx or "?", e.res or "?")
    else
      local what = e.kind == "recv-self" and "your own message back" or (e.kind == "recv-ping" and "ping" or "answer")
      out[#out + 1] = ("%s got %s #%s from %s (sent in %s, got in %s)"):format(when,
        what, tostring(e.id), e.from or "?", e.theirs or "?", e.ctx or "?")
    end
  end
  return out
end

-- short summary for the Setup row: sends that worked or were refused, during a boss and outside, and what came back
function C.Summary()
  local l = ns.db and ns.db.commsTest or {}
  if #l == 0 then return "No test yet. It runs by itself at the next boss pull (alone too), or press Send test now." end
  local okBoss, badBoss, okOut, badOut, answers, selfBoss, selfOut = 0, 0, 0, 0, 0, 0, 0
  for _, e in ipairs(l) do
    local boss = e.ctx and e.ctx:find("+boss", 1, true)
    if e.kind == "send" and e.ch then
      local good = e.res == "0"
      if boss then if good then okBoss = okBoss + 1 else badBoss = badBoss + 1 end
      else if good then okOut = okOut + 1 else badOut = badOut + 1 end end
    elseif e.kind == "recv-answer" then
      answers = answers + 1
    elseif e.kind == "recv-self" then
      if e.theirs and e.theirs:find("+boss", 1, true) then selfBoss = selfBoss + 1 else selfOut = selfOut + 1 end
    end
  end
  return ("Sends during a boss: %d worked, %d refused. Outside a boss: %d worked, %d refused. Came back to you: %d sent in a boss, %d outside. Answers from others: %d.")
    :format(okBoss, badBoss, okOut, badOut, selfBoss, selfOut, answers)
end

local function auto(why, delay)
  if not ns.db or ns.db.commsAuto == false then return end
  C_Timer.After(delay, function() C.Send(why) end)
end

safe(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("ENCOUNTER_START")
f:RegisterEvent("ENCOUNTER_END")
f:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  local ok, err = pcall(function()
    if event == "CHAT_MSG_ADDON" then
      if a1 == PREFIX then onMessage(a2, a3, a4) end
    elseif event == "ENCOUNTER_START" then
      bossOn = true
      auto("auto-start", 3)
    elseif event == "ENCOUNTER_END" then
      bossOn = false
      auto("auto-end", 5)
    end
  end)
  if not ok then ns.print("raid message test error: " .. tostring(err)) end
end)

ns.API.RegisterCommand("comms", function(arg)
  if arg == "send" then ns.print(C.Send("manual")) return end
  if arg == "clear" then if ns.db then ns.db.commsTest = {} end; -- not-a-setting: clears the test log (an action)
   ns.print("raid message test log cleared.") return end
  ns.print(C.Summary())
  for _, line in ipairs(C.Lines(12)) do ns.print("  " .. line) end
end, "raid message test: what reached whom, between pulls and during a boss (add send or clear)")

ns.RegisterSettings({
  title = "Raid message test",
  items = {
    { kind = "toggle", key = "commsAuto", label = "Test at each boss pull",
      get = function() return not (ns.db and ns.db.commsAuto == false) end,
      set = function(v) if ns.db then ns.db.commsAuto = v and true or false end end,
      tip = "Sends one test message 3 s after a boss starts and 5 s after it ends, and logs whether the game let it through. Raiders with WoWA Raid answer. This decides how raid plans can be sent." },
    { kind = "button", label = "Send test now", tip = "Sends one test message now: to your group, or to yourself when alone.",
      run = function() return C.Send("manual") end },
    { kind = "info", lines = 3, get = function() return C.Summary() end },
  },
})
