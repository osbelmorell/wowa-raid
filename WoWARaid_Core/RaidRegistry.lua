-- WoW Assistant: raid registry (D-320, audit step 8). A raid data file (Data\BarrowDeeps.lua, Data\HyjalSummit.lua, the
-- next one) hands its raid over with ns.RegisterRaid(key, data, opts) instead of writing ns.RaidData / ns.RaidOrder itself.
-- The registry checks the fields the raid files rely on and keeps the journal order. Raid code asks the data, never a raid
-- or boss by name (verify check 27). Pure Lua, no game API.
--
-- A raid:  name, size (players), match = { instance names, lower case }, bosses = { ... }, and optional
--   testBoss = boss key for "Test timers" / /wraid bd test / move (default: the first boss with timers),
--   homeTips = { lines for the journal's home page }, gameJournal = true (look the raid up in the game's journal).
-- A boss:  key (unique over all raids), name, match = { names, lower case }; enrage (s) when the boss has one.
-- opts:    { first = true } puts the raid first in the journal; otherwise raids keep the order they were registered in.
local ADDON_NAME, ns = ...

ns.RaidData = ns.RaidData or {}
ns.RaidOrder = ns.RaidOrder or {}
ns.RaidRegistryProblems = {} -- text lines; RaidGuide.lua prints them once after login (never silent)

local bossOwner = {} -- boss key -> raid key

local function problem(key, text)
  ns.RaidRegistryProblems[#ns.RaidRegistryProblems + 1] = ("raid '%s': %s"):format(tostring(key), text)
end

local function lowerList(t)
  if type(t) ~= "table" or #t == 0 then return false end
  for _, m in ipairs(t) do if type(m) ~= "string" or m ~= m:lower() then return false end end
  return true
end

function ns.RegisterRaid(key, r, opts)
  if type(key) ~= "string" or type(r) ~= "table" then problem(key, "needs a key and a table"); return false end
  if ns.RaidData[key] then problem(key, "registered twice"); return false end
  if type(r.name) ~= "string" then problem(key, "no name") end
  if type(r.size) ~= "number" then problem(key, "no size (players)") end
  if not lowerList(r.match) then problem(key, "match must be a list of lower-case instance names") end
  if type(r.bosses) ~= "table" or #r.bosses == 0 then problem(key, "no bosses"); return false end
  local have = {}
  for i, b in ipairs(r.bosses) do
    if type(b.key) ~= "string" or type(b.name) ~= "string" then
      problem(key, ("boss %d needs a key and a name"):format(i))
    else
      if bossOwner[b.key] then problem(key, ("boss key '%s' is already used by raid '%s'"):format(b.key, bossOwner[b.key])) end
      bossOwner[b.key], have[b.key] = key, true
      if not lowerList(b.match) then problem(key, ("boss '%s': match must be a list of lower-case names"):format(b.key)) end
    end
  end
  if r.testBoss ~= nil and not have[r.testBoss] then problem(key, ("testBoss '%s' is not one of its bosses"):format(tostring(r.testBoss))) end
  ns.RaidData[key] = r
  if opts and opts.first then table.insert(ns.RaidOrder, 1, key) else ns.RaidOrder[#ns.RaidOrder + 1] = key end
  return true
end

-- the boss a test pull uses: the raid's testBoss, else its first boss with timers, else its first boss
function ns.RaidTestBoss(r)
  if not r then return nil end
  for _, b in ipairs(r.bosses or {}) do if b.key == r.testBoss then return b end end
  for _, b in ipairs(r.bosses or {}) do if b.timers or b.cycle then return b end end
  return r.bosses and r.bosses[1]
end

-- every registered raid's name, in journal order ("Barrow Deeps, Hyjal Summit"), for titles and help lines
function ns.RaidNames()
  local out = {}
  for _, k in ipairs(ns.RaidOrder) do local r = ns.RaidData[k]; if r then out[#out + 1] = r.name end end
  return table.concat(out, ", ")
end
