-- WoW Assistant: fight review after every raid boss pull (D-263, user 2026-12-16: "i'd like to be able in each fight to see
-- what went wrong what is working and what needs to be improved, as well provide a report if I want to at the end of the
-- fight (if we wipe or something) so we know how to improve, specially for me").
-- When a boss pull ends (ENCOUNTER_END, H168) and you are out of combat, the addon reads Blizzard's own damage meter for
-- that fight (C_DamageMeter, readable once combat is over: SecretWhenInCombat, H20 / H184): damage, healing, damage
-- taken, the game's own "avoidable damage" list, deaths (and what dealt the killing blow), interrupts, dispels, and the
-- damage the boss took (boss health left = 1 - damage / its max health measured in your logs, Data\RaidLab.lua).
-- Then a window: result, what went wrong, what is working (against your last pull on the same boss), what to fix next
-- pull (tips from Data\BarrowDeeps.lua), your own part, every player, and a copy box with the report for chat / Discord.
-- Nothing is read during the fight; it is the after-fight debrief that C5 allows (as the PvP debrief, D-167).
-- APIs: ENCOUNTER_START / ENCOUNTER_END (H168), C_DamageMeter.GetCombatSessionFromType /
--   GetCombatSessionSourceFromType, Enum.DamageMeterSessionType / DamageMeterType (H20, H184: DamageDone 0, HealingDone 2,
--   Interrupts 5, Dispels 6, DamageTaken 7, AvoidableDamageTaken 8, Deaths 9, EnemyDamageTaken 10; source fields name,
--   classFilename, totalAmount, amountPerSecond, isLocalPlayer, deathTimeSeconds; spell fields spellID, totalAmount,
--   creatureName, isAvoidable, isDeadly), C_Spell.GetSpellName (H15), C_Spell.GetSpellTexture (H18), UnitGUID (H20), InCombatLockdown (B31),
--   C_Timer.After (H35), issecretvalue (H9), PLAYER_REGEN_DISABLED (H15).
local ADDON_NAME, ns = ...

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...) if type(fn) ~= "function" then return end; return passOn(pcall(fn, ...)) end
local function isSecret(v) return issecretvalue and issecretvalue(v) or false end
local function plain(v) if isSecret(v) then return nil end return v end
local function clock(s) return ns.RaidClock and ns.RaidClock(s) or tostring(s) end
local function k(n) n = n or 0; if n >= 10000 then return ("%.0fk"):format(n / 1000) elseif n >= 1000 then return ("%.1fk"):format(n / 1000) end return ("%d"):format(n) end

local function keep() return (ns.RaidSet and ns.RaidSet.Get("raidKeep")) or 100 end
local function mtype(name, fallback) return (Enum and Enum.DamageMeterType and Enum.DamageMeterType[name]) or fallback end

local pending -- the pull being read: { key, name, t0, at, size, dur, kill, tries }


function ns.RaidReviewCount(key)
  local n = 0
  for _, r in ipairs(ns.db and ns.db.raidPulls or {}) do if r.key == key then n = n + 1 end end
  return n
end

---------------------------------------------------------------------------
-- read the damage meter (after combat)
---------------------------------------------------------------------------
-- D-320: a boss-side unit whose health also counts, from the boss data (healthUnits, e.g. Khalith's Broodweaver Arrax)
local function isBossName(b, nm)
  for _, m in ipairs(b.healthUnits or {}) do if m == nm then return true end end
  return false
end

local function sessionSources(t)
  local cur = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
  local s = safe(C_DamageMeter.GetCombatSessionFromType, cur, t)
  if type(s) ~= "table" or isSecret(s.combatSources) then return nil end
  return s.combatSources
end
local function sourceSpells(t, guid)
  if not guid then return {} end
  local cur = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current or 1
  local s = safe(C_DamageMeter.GetCombatSessionSourceFromType, cur, t, guid)
  if type(s) ~= "table" then return {} end
  local out = {}
  for _, sp in ipairs(s.combatSpells or {}) do
    local id, amt = plain(sp.spellID), plain(sp.totalAmount)
    if id and amt then
      local nm = plain(safe(C_Spell.GetSpellName, id)) or ("spell " .. id)
      out[#out + 1] = { id = id, name = nm, amount = amt, mob = plain(sp.creatureName), deadly = plain(sp.isDeadly), avoidable = plain(sp.isAvoidable) }
    end
  end
  table.sort(out, function(a, b) return a.amount > b.amount end)
  return out
end

local function gather(p)
  local myGuid = plain(safe(UnitGUID, "player"))
  local players, hidden = {}, 0
  local function P(src)
    local name = plain(src.name)
    if not name then hidden = hidden + 1; return nil end
    name = name:match("^([^%-]+)") or name
    local x = players[name]
    if not x then
      x = { n = name, cls = plain(src.classFilename), me = plain(src.isLocalPlayer) == true,
        guid = plain(src.sourceGUID), dps = 0, dmg = 0, hps = 0, avoid = 0, taken = 0, int = 0, disp = 0 }
      if x.me and not x.guid then x.guid = myGuid end
      players[name] = x
    end
    return x
  end
  local function each(t, fn)
    local list = sessionSources(t)
    if not list then return false end
    for _, src in ipairs(list) do local x = P(src); if x then fn(x, src) end end
    return true
  end
  local got = {}
  got.dmg = each(mtype("DamageDone", 0), function(x, s) x.dmg = plain(s.totalAmount) or 0; x.dps = plain(s.amountPerSecond) or 0 end)
  got.heal = each(mtype("HealingDone", 2), function(x, s) x.heal = plain(s.totalAmount) or 0; x.hps = plain(s.amountPerSecond) or 0 end)
  got.taken = each(mtype("DamageTaken", 7), function(x, s) x.taken = plain(s.totalAmount) or 0 end)
  got.avoid = each(mtype("AvoidableDamageTaken", 8), function(x, s) x.avoid = plain(s.totalAmount) or 0 end)
  got.int = each(mtype("Interrupts", 5), function(x, s) x.int = plain(s.totalAmount) or 0 end)
  got.disp = each(mtype("Dispels", 6), function(x, s) x.disp = plain(s.totalAmount) or 0 end)
  -- deaths: who, when, and the killing blow
  local deaths = {}
  got.deaths = each(mtype("Deaths", 9), function(x, s)
    local t = plain(s.deathTimeSeconds)
    local d = { n = x.n, t = t }
    local sp = sourceSpells(mtype("Deaths", 9), x.guid)
    local kill = sp[1]
    for _, e in ipairs(sp) do if e.deadly then kill = e; break end end
    if kill then d.by = kill.name; d.mob = kill.mob; d.id = kill.id end -- id: the killing ability's icon on the death rows
    x.died = d.by or "?"
    x.diedAt = t
    deaths[#deaths + 1] = d
  end)
  table.sort(deaths, function(a, b) return (a.t or 9999) < (b.t or 9999) end)
  -- avoidable damage per ability: drill into the 8 players with the most, and you
  local abil = {}
  local order = {}
  for _, x in pairs(players) do if x.avoid > 0 then order[#order + 1] = x end end
  table.sort(order, function(a, b) return a.avoid > b.avoid end)
  for i, x in ipairs(order) do
    if i <= 8 or x.me then
      for _, sp in ipairs(sourceSpells(mtype("AvoidableDamageTaken", 8), x.guid)) do
        local a = abil[sp.name] or { name = sp.name, amount = 0, who = {} }
        abil[sp.name] = a
        a.amount = a.amount + sp.amount
        a.who[#a.who + 1] = { n = x.n, amt = sp.amount }
      end
    end
  end
  local avoid = {}
  for _, a in pairs(abil) do table.sort(a.who, function(x, y) return x.amt > y.amt end); avoid[#avoid + 1] = a end
  table.sort(avoid, function(a, b) return a.amount > b.amount end)
  -- what hit you
  local meHits = {}
  for _, x in pairs(players) do
    if x.me then for i, sp in ipairs(sourceSpells(mtype("DamageTaken", 7), x.guid)) do if i <= 4 then meHits[#meHits + 1] = sp end end end
  end
  -- boss health left: damage the boss-side units took against their max health from your logs (Raid Lab)
  local bossPct
  local unitPct = {} -- D-374: every boss-side unit's health left, by name (Khalith and Arrax die together)
  local labB = ns.RaidLab and ns.RaidLab.bosses and ns.RaidLab.bosses[p.key]
  local maxHp = labB and labB.maxHp
  local enemies = sessionSources(mtype("EnemyDamageTaken", 10))
  if maxHp and enemies then
    local b = ns.RaidBossByKey and ns.RaidBossByKey(p.key)
    for _, src in ipairs(enemies) do
      local nm, amt = plain(src.name), plain(src.totalAmount)
      if nm and amt and maxHp[nm] then unitPct[nm] = math.max(0, 100 * (1 - amt / maxHp[nm])) end
      if nm and amt and maxHp[nm] and b and (nm == b.name or isBossName(b, nm)) then -- D-320: or one of its healthUnits
        bossPct = math.max(0, 100 * (1 - amt / maxHp[nm]))
      end
    end
  end
  if p.kill then bossPct = 0 end
  local list = {}
  for _, x in pairs(players) do list[#list + 1] = x end
  table.sort(list, function(a, b) return a.dps > b.dps end)
  return { players = list, deaths = deaths, avoid = avoid, meHits = meHits, bossPct = bossPct, unitPct = unitPct, hidden = hidden, got = got }
end

---------------------------------------------------------------------------
-- turn the numbers into plain lines
---------------------------------------------------------------------------
local function tipFor(b, ability)
  if not b or not ability then return nil end
  local t = b.avoid and b.avoid[ability:lower()]
  return t
end

local function previous(key, before)
  local list = ns.db and ns.db.raidPulls or {}
  for i = #list, 1, -1 do
    local r = list[i]
    if r.key == key and r.at < before then return r end
  end
end

local function analyse(p, g)
  local b = ns.RaidBossByKey and ns.RaidBossByKey(p.key)
  local wrong, worked, improve, you = {}, {}, {}, {}
  local diedFirst -- D-374: the together unit that died first, for your own check
  local function addOnce(t, s) for _, x in ipairs(t) do if x == s then return end end; t[#t + 1] = s end
  if p.kill then
    worked[#worked + 1] = ("KILL in %s."):format(clock(p.dur))
  else
    wrong[#wrong + 1] = ("Wipe at %s%s."):format(clock(p.dur), g.bossPct and (" with the boss on ~" .. math.floor(g.bossPct + 0.5) .. "%") or "")
  end
  -- D-374 (novice sim: "why was the boss still at 26%?"): units that must die together. One at ~0% while another still has
  -- health left = the wrong one died first; say which and what that costs (the boss data's together.tip).
  local tg = b and b.together
  if tg and g.unitPct and not p.kill then
    local hp, dead, alive = {}, nil, nil
    for _, nm in ipairs(tg) do
      local v = g.unitPct[nm]
      if v then
        hp[#hp + 1] = ("%s ~%d%%"):format(nm, math.floor(v + 0.5))
        if v < 0.5 then dead = dead or nm elseif v >= 3 then alive = alive or nm end
      end
    end
    if #hp >= 2 then wrong[#wrong + 1] = "Health left: " .. table.concat(hp, ", ") .. "." end
    if dead and alive then
      wrong[#wrong + 1] = ("%s died while %s still had health."):format(dead, alive)
      diedFirst = dead
      if tg.tip then addOnce(improve, tg.tip) end
    end
  end
  if b and b.enrage and p.dur >= b.enrage - 1 and not p.kill then -- D-320: any boss whose data has an enrage
    -- D-322 (audit R1): the in-game review cannot see whether Berserk was cast; when the data says it is not on every
    -- pull (enrageSeen), say "may have", never "reached the enrage"
    wrong[#wrong + 1] = b.enrageSeen
      and ("Lasted past %s, where Berserk came in %s: if it came, not enough damage (the log review shows it)."):format(clock(b.enrage), b.enrageSeen)
      or ("Reached the %s enrage: not enough damage."):format(clock(b.enrage))
    addOnce(improve, "Damage race: every damage dealer uses cooldowns and potions from the pull; fewer deaths = more damage.")
  end
  -- wipe point (D-266): the first moment half the raid is dead; deaths after it are not blamed on anyone. Only when the
  -- death times fit inside the pull (the damage meter's deathTimeSeconds read as seconds into the fight, H184).
  local D = g.deaths
  local size = #g.players
  local fits = #g.deaths > 0
  for _, d in ipairs(g.deaths) do if not d.t or d.t < 0 or d.t > (p.dur or 0) + 5 then fits = false end end
  -- D-333 (audit R7): the shared rule (RaidGuide.lua ns.RaidWipePoint): dead at the same time, not deaths so far
  if fits and ns.RaidWipePoint then
    local wAt, wDead = ns.RaidWipePoint(g.deaths, size, p.kill)
    if wAt then
      g.wipeAt, g.wipeDead = wAt, wDead
      D = {}
      for _, d in ipairs(g.deaths) do if d.t <= g.wipeAt then D[#D + 1] = d end end
      wrong[#wrong + 1] = ("Wipe point %s: %d of %d dead (the pull was lost there; %d death(s) after it are not counted)."):format(clock(g.wipeAt), wDead, size, #g.deaths - #D)
    end
  end
  -- deaths
  local nd = #D
  if nd == 0 then
    worked[#worked + 1] = "Nobody died."
  else
    local d0 = D[1]
    wrong[#wrong + 1] = ("%d death(s). First: %s%s%s."):format(nd, d0.n, d0.t and (" at " .. clock(d0.t)) or "", d0.by and (", killed by " .. d0.by) or "")
    -- D-374 (novice sim: "who were the other deaths?"): every death in order, with what killed them (and whose melee)
    if nd > 1 then
      local all = {}
      for i, d in ipairs(D) do
        if i > 8 then all[#all + 1] = ("+%d more"):format(nd - 8); break end
        local by = d.by and (d.mob and (d.by .. " from " .. d.mob) or d.by)
        all[#all + 1] = ("%s %s%s"):format(d.n, d.t and clock(d.t) or "", by and (" (" .. by .. ")") or "")
      end
      wrong[#wrong + 1] = "Deaths: " .. table.concat(all, ", ") .. "."
    end
    local by = {}
    for _, d in ipairs(D) do if d.by then by[d.by] = (by[d.by] or 0) + 1 end end
    for ab, n in pairs(by) do
      if n >= 2 then wrong[#wrong + 1] = ("%s killed %d players."):format(ab, n) end
      local t = tipFor(b, ab)
      if t and n >= 1 then addOnce(improve, ab .. ": " .. t) end
    end
    local early = 0
    for _, d in ipairs(D) do if d.t and d.t < 60 then early = early + 1 end end
    if early > 0 and not p.kill then addOnce(improve, ("%d death(s) in the first minute: fix those first; an early death costs that player for the whole fight."):format(early)) end
  end
  -- avoidable damage (Blizzard's own list)
  for i, a in ipairs(g.avoid) do
    if i > 4 then break end
    local who = {}
    for j, w in ipairs(a.who) do if j <= 3 then who[#who + 1] = ("%s %s"):format(w.n, k(w.amt)) end end
    wrong[#wrong + 1] = ("Avoidable: %s %s damage (%s)."):format(a.name, k(a.amount), table.concat(who, ", "))
    local t = tipFor(b, a.name)
    addOnce(improve, a.name .. " - " .. (t or "this damage can be avoided: find where it comes from and stay out."))
  end
  if #g.avoid == 0 and g.got.avoid then worked[#worked + 1] = "No avoidable damage taken." end
  -- against the last pull on this boss
  local prev = previous(p.key, p.at)
  if prev then
    if g.bossPct and prev.bossPct and not p.kill then
      if g.bossPct < prev.bossPct - 1 then worked[#worked + 1] = ("Further than last pull: boss %d%% -> %d%%."):format(math.floor(prev.bossPct + 0.5), math.floor(g.bossPct + 0.5))
      elseif g.bossPct > prev.bossPct + 1 then wrong[#wrong + 1] = ("Not as far as last pull (%d%% then, %d%% now)."):format(math.floor(prev.bossPct + 0.5), math.floor(g.bossPct + 0.5)) end
    end
    if nd < (prev.nd or 0) then worked[#worked + 1] = ("Fewer deaths than last pull (%d -> %d)."):format(prev.nd, nd) end
    local tot, ptot = 0, prev.avoidTotal or 0
    for _, a in ipairs(g.avoid) do tot = tot + a.amount end
    if ptot > 0 and tot < 0.7 * ptot then worked[#worked + 1] = ("Less avoidable damage than last pull (%s -> %s)."):format(k(ptot), k(tot)) end
    if ptot > 0 and tot > 1.3 * ptot then wrong[#wrong + 1] = ("More avoidable damage than last pull (%s -> %s)."):format(k(ptot), k(tot)) end
    local dps, pdps = 0, prev.raidDps or 0
    for _, x in ipairs(g.players) do dps = dps + x.dps end
    if pdps > 0 and dps > 1.05 * pdps then worked[#worked + 1] = ("Raid damage up: %s -> %s per second."):format(k(pdps), k(dps)) end
    if pdps > 0 and dps < 0.9 * pdps then wrong[#wrong + 1] = ("Raid damage down: %s -> %s per second."):format(k(pdps), k(dps)) end
  end
  -- the Raid Lab's top fix for this boss, when this pull didn't already say it
  local labB = ns.RaidLab and ns.RaidLab.bosses and ns.RaidLab.bosses[p.key]
  if labB and labB.improve and labB.improve[1] and #improve < 4 then addOnce(improve, labB.improve[1] .. " (your logs)") end
  -- you
  local role = ns.RaidRole and ns.RaidRole() or "melee"
  for i, x in ipairs(g.players) do
    if x.me then
      you[#you + 1] = ("Damage: %s per second (#%d of %d)%s."):format(k(x.dps), i, #g.players, x.hps > 100 and (", healing " .. k(x.hps) .. " per second") or "")
      if x.died then
        local mob
        for _, d in ipairs(g.deaths) do if d.n == x.n then mob = d.mob end end
        you[#you + 1] = ("You died%s to %s%s."):format(x.diedAt and (" at " .. clock(x.diedAt)) or "", x.died, mob and (" from " .. mob) or "")
        local t = tipFor(b, x.died)
        if t then you[#you + 1] = "Next time: " .. t end
      else
        you[#you + 1] = "You stayed alive."
      end
      if x.avoid > 0 then
        local mine = {}
        for _, a in ipairs(g.avoid) do for _, w in ipairs(a.who) do if w.n == x.n then mine[#mine + 1] = ("%s %s"):format(a.name, k(w.amt)) end end end
        you[#you + 1] = ("Avoidable damage you took: %s%s."):format(k(x.avoid), #mine > 0 and (" (" .. table.concat(mine, ", ") .. ")") or "")
      end
      if #g.meHits > 0 then
        local h = {}
        for _, sp in ipairs(g.meHits) do h[#h + 1] = ("%s %s"):format(sp.name, k(sp.amount)) end
        you[#you + 1] = "What hit you most: " .. table.concat(h, ", ") .. "."
      end
      -- D-374 (novice sim: Stormkeel's review left out his cure job): your own lines from the assignment you hold, if it
      -- is for this boss; else the role's first line
      local mine = ns.Assign and ns.Assign.HeldFor and ns.Assign.HeldFor(b and b.name)
      if mine and #mine > 0 then
        for _, e in ipairs(mine) do you[#you + 1] = ("Your job (%s): %s"):format(e.label, e.text) end
      else
        local rl = b and b.roles and b.roles[role]
        if rl and rl[1] then you[#you + 1] = ("Your job (%s): %s"):format(role, rl[1]) end
      end
      -- D-374 (novice sim: "You stayed alive" ended the story for the players who caused the wipe): what the game can't
      -- see, asked as a question to yourself
      local sc = b and b.selfCheck and b.selfCheck[role]
      if sc then you[#you + 1] = "Check yourself: " .. sc end
      -- D-374 round 3 (novice sim: "the review does not say who hit Khalith"): the game does not tell who hit which unit,
      -- so ask every player about the things they forget: their pet, spells that keep hurting, slows that do damage
      if diedFirst then
        you[#you + 1] = ("Did anything of yours hit %s after \"Off\" was called: your pet, a spell that keeps hurting, a slow that does damage? Any of these kills it first."):format(diedFirst)
      end
    end
  end
  return wrong, worked, improve, you
end

---------------------------------------------------------------------------
-- Raid Reports (user 2026-12-16: "can this come from the in-game as well so I do not have to search for it, it should be
-- by raid as broken per bosses ... sort it by newer to latest, make that UI more user friendly").
-- One window: raid nights (newest first) > bosses (last pulled first) > pulls (newest first). Two sources, merged:
--   * your in-game reviews (db.raidPulls, read from the damage meter after each pull, above);
--   * the Raid Lab (Data\RaidLab.lua "nights", from your combat logs via tools\raidlab\raid-review.ps1).
-- A pull found in both (same boss, starts within 2 minutes) is one row with both reviews.
-- APIs: date / time (B9), CreateFrame, FontString, ScrollFrame, Texture:SetColorTexture (used across the addon),
-- PortraitFrameTemplate + SetTitle (H22).
---------------------------------------------------------------------------
local NIGHT_SHIFT = 6 * 3600 -- a pull after midnight belongs to the evening before (same rule as raid-review.ps1)
local function nightKey(at) return date("%Y-%m-%d", at - NIGHT_SHIFT) end
local function nightLabel(at) return date("%a %d %b %Y", at - NIGHT_SHIFT) end
local function bossName(key)
  local b = ns.RaidBossByKey and ns.RaidBossByKey(key)
  if b then return b.name end
  return key
end
local function pct(x) return ("%d%%"):format(math.floor((x or 0) + 0.5)) end
local function hhmm(at) return date("%H:%M", at) end

local function buildModel()
  local nights, byKey = {}, {}
  local function night(key, label)
    local n = byKey[key]
    if not n then n = { key = key, label = label, bosses = {}, byBoss = {} }; byKey[key] = n; nights[#nights + 1] = n end
    return n
  end
  local function boss(n, key)
    local b = n.byBoss[key]
    if not b then b = { key = key, name = bossName(key), list = {} }; n.byBoss[key] = b; n.bosses[#n.bosses + 1] = b end
    return b
  end
  for _, ln in ipairs(ns.RaidLab and ns.RaidLab.nights or {}) do
    local n = night(ln.key, ln.label)
    n.labPlayers = ln.players
    for _, lb in ipairs(ln.bosses or {}) do
      local b = boss(n, lb.key)
      b.lab = lb
      for _, lp in ipairs(lb.list or {}) do b.list[#b.list + 1] = { at = lp.at, lab = lp } end
    end
  end
  for i, r in ipairs(ns.db and ns.db.raidPulls or {}) do
    local n = night(nightKey(r.at), nightLabel(r.at))
    local b = boss(n, r.key)
    if b.name == r.key and r.name then b.name = r.name end
    local match
    for _, p in ipairs(b.list) do
      if p.lab and not p.game and math.abs(p.at - r.at) <= 120 then match = p; break end
    end
    if match then match.game = r; match.gi = i else b.list[#b.list + 1] = { at = r.at, game = r, gi = i } end
  end
  for _, n in ipairs(nights) do
    n.pulls, n.kills = 0, 0
    for _, b in ipairs(n.bosses) do
      table.sort(b.list, function(x, y) return x.at > y.at end)
      b.kills = 0
      for idx, p in ipairs(b.list) do
        local g, l = p.game or {}, p.lab or {}
        p.kill = (g.kill or l.kill) and true or false
        p.pct = g.bossPct
        if p.pct == nil then p.pct = l.pct end
        p.dur = g.dur or l.dur or 0
        p.nd = g.nd or l.deaths or 0
        p.num = #b.list - idx + 1 -- pull number that night, counted from the first
        if p.kill then b.kills = b.kills + 1 elseif p.pct and (not b.best or p.pct < b.best) then b.best = p.pct end
        if not n.from or p.at < n.from then n.from = p.at end
        if not n.to or p.at + p.dur > n.to then n.to = p.at + p.dur end
      end
      b.last = b.list[1] and b.list[1].at or 0
      n.pulls = n.pulls + #b.list
      n.kills = n.kills + b.kills
    end
    table.sort(n.bosses, function(x, y) return x.last > y.last end)
  end
  table.sort(nights, function(x, y) return x.key > y.key end)
  return nights
end

-- rough size of what is saved, for the "how much data" line
local function approxBytes(v, depth)
  local t = type(v)
  if t == "string" then return #v + 4 elseif t == "number" then return 8 elseif t == "boolean" then return 6 end
  if t ~= "table" or depth > 8 then return 0 end
  local s = 4
  for k2, x in pairs(v) do s = s + approxBytes(k2, depth + 1) + approxBytes(x, depth + 1) + 4 end
  return s
end

---------------------------------------------------------------------------
-- players of a night (character analysis, D-265): the Raid Lab's analysis from the combat log when there is one
-- (damage per second while alive, class, buffed health / attack power / spell power, H185), else a simple one from
-- the game's own reviews (average damage per second, time dead included). Gear = the in-game gear check (RaidGear.lua).
-- Rule of thumb (D-265): under 75% of the damage dealers' median = LOW, under 90% = a bit low, 115%+ = top.
---------------------------------------------------------------------------
local function className(c) if not c or c == "" then return "?" end return c:sub(1, 1) .. c:sub(2):lower() end
local function verdictOf(ratio)
  if not ratio then return "ok" end
  if ratio < 0.75 then return "low" elseif ratio < 0.9 then return "bit low" elseif ratio >= 1.15 then return "top" end
  return "ok"
end
local ROLE_ORDER = { tank = 1, healer = 2, dps = 3 }
local function nightPlayers(n)
  if n.players then return n.players end
  local list = {}
  if n.labPlayers then
    for _, x in ipairs(n.labPlayers) do
      list[#list + 1] = { name = x.name, cls = x.cls, role = x.role, verdict = x.verdict, ratio = x.ratio and x.ratio / 100,
        rank = x.rank, of = x.of, dps = x.dps, hps = x.hps, deaths = x.deaths, pulls = x.pulls, me = x.me, lab = x,
        spec = (x.spec ~= "" and x.spec) or nil, bench = x.bench and x.bench / 100, cause = (x.cause ~= "" and x.cause) or nil,
        benchLo = x.benchLo and x.benchLo / 100, benchHi = x.benchHi and x.benchHi / 100, benchN = x.benchN, benchKillT = x.benchKillT, specGuess = x.specGuess } -- D-333
    end
  else
    local acc, order = {}, {}
    for _, b in ipairs(n.bosses) do
      for _, p in ipairs(b.list) do
        for _, x in ipairs(p.game and p.game.players or {}) do
          local a = acc[x.n]
          if not a then a = { name = x.n, cls = x.cls, dps = 0, hps = 0, pulls = 0, deaths = 0, me = x.me }; acc[x.n] = a; order[#order + 1] = a end
          a.dps = a.dps + (x.dps or 0); a.hps = a.hps + (x.hps or 0); a.pulls = a.pulls + 1
          if x.died then a.deaths = a.deaths + 1 end
        end
      end
    end
    local R = ns.RaidRoster and ns.RaidRoster()
    local roleOf = {}
    for _, p in ipairs(R and R.list or {}) do roleOf[p.name and (p.name:match("^([^%-]+)") or p.name) or "?"] = p.role end
    local dpsList = {}
    for _, a in ipairs(order) do
      a.dps = a.dps / a.pulls; a.hps = a.hps / a.pulls
      a.role = roleOf[a.name] or (a.hps > a.dps and "healer" or "dps")
      if a.me and ns.RaidRole then local r = ns.RaidRole(); a.role = (r == "tank" or r == "healer") and r or "dps" end
      list[#list + 1] = a
      if a.role == "dps" then dpsList[#dpsList + 1] = a end
    end
    table.sort(dpsList, function(x, y) return x.dps > y.dps end)
    local med
    if #dpsList > 0 then
      local asc = {}
      for i = #dpsList, 1, -1 do asc[#asc + 1] = dpsList[i].dps end
      local m = math.floor(#asc / 2)
      if #asc % 2 == 1 then med = asc[m + 1] else med = (asc[m] + asc[m + 1]) / 2 end
    end
    for i, a in ipairs(dpsList) do
      if med and med > 0 then a.ratio = a.dps / med end
      a.rank, a.of = i, #dpsList
      a.verdict = verdictOf(a.ratio)
    end
    for _, a in ipairs(list) do a.verdict = a.verdict or "ok" end
  end
  table.sort(list, function(x, y)
    if x.role ~= y.role then return (ROLE_ORDER[x.role] or 9) < (ROLE_ORDER[y.role] or 9) end
    return (x.dps + x.hps) > (y.dps + y.hps)
  end)
  n.players = list
  return list
end

---------------------------------------------------------------------------
-- the detail text (right side)
---------------------------------------------------------------------------
-- colours = docs/DESIGN.md tokens (D-278): gold St.GOLD (titles, you), danger, good, info, St.MUTED; body white 0.92
local C_HEAD, C_BAD, C_GOOD, C_FIX, C_YOU, C_MUTED = "|cffffd161", "|cffff4d40", "|cff61e061", "|cff4d99ff", "|cffffd161", "|cff9e9ea8"
-- section title lines, so the page on the right can draw them as folding headers (St.Header); the text itself (Copy) is unchanged
local HEADS = {}
-- the deaths section of a pull is drawn as rows (killing ability's icon in a square, name, cause, time); pullText fills
-- deathRows for the page it builds, the text lines stay for Copy
local DEATH_TITLE = "DEATHS (in order)"
local deathRows
local function headLine(color, title)
  local s = color .. title .. "|r"
  HEADS[s] = true
  return s
end
local function section(L, title, color, lines, max)
  if not lines or #lines == 0 then return end
  L[#L + 1] = headLine(color, title)
  for i, s in ipairs(lines) do
    if max and i > max then L[#L + 1] = C_MUTED .. ("  ... and %d more"):format(#lines - max) .. "|r"; break end
    L[#L + 1] = "  - " .. s
  end
  L[#L + 1] = " "
end
local function result(p)
  if p.kill then return "|cff61e061KILL|r" end
  return "|cffff4d40WIPE|r" .. (p.pct and (" (boss on " .. pct(p.pct) .. ")") or "")
end
local function chips(list)
  local t = {}
  for _, p in ipairs(list) do t[#t + 1] = p.kill and "|cff61e061kill|r" or (p.pct and ("|cffff4d40" .. pct(p.pct) .. "|r") or "?") end
  return table.concat(t, " · ")
end
local function sourceLine(p)
  if p.game and p.lab then return "From the game (right after the pull) and your combat log." end
  if p.game then return "From the game, right after the pull. Run Raid Report after the raid to add your combat log." end
  return "From your combat log (Raid Report)."
end

local function pullText(n, b, p)
  local L = {}
  L[#L + 1] = ("%s%s|r - pull %d of %d on %s, %s"):format(C_HEAD, b.name, p.num, #b.list, n.label, hhmm(p.at))
  L[#L + 1] = ("%s · lasted %s · %d death(s)"):format(result(p), clock(p.dur), p.nd)
  local g, l = p.game, p.lab
  -- wipe point (D-266): from the combat log, else from the game's death times
  local wAt, wDead, wSize = l and l.wipeAt, l and l.wipeDead, l and l.size
  if not wAt and g then wAt, wDead, wSize = g.wipeAt, g.wipeDead, g.size end
  if wAt then
    L[#L + 1] = ("|cffff4d40Wipe point %s|r: %d of %d dead. From there the pull was lost: later deaths and damage are not counted."):format(clock(wAt), wDead or 0, wSize or 0)
  end
  L[#L + 1] = C_MUTED .. sourceLine(p) .. "|r"
  L[#L + 1] = " "
  if l and l.notes then section(L, "TIMELINE: WHAT HAPPENED", C_FIX, l.notes) end
  section(L, "WHAT WENT WRONG", C_BAD, (g and g.wrong) or (l and l.wrong))
  section(L, "WHAT IS WORKING", C_GOOD, (g and g.worked) or (l and l.worked))
  section(L, "NEXT PULL: DO THIS", C_FIX, (g and g.improve) or (l and l.improve))
  if g then section(L, "YOU", C_YOU, g.you) end
  if g and l then
    -- the log sees things the damage meter does not (tank swaps, standing in front, stacks): add its lines once
    local seen, extra = {}, {}
    for _, s in ipairs(g.wrong or {}) do seen[s] = true end
    for _, s in ipairs(l.wrong or {}) do if not seen[s] then extra[#extra + 1] = s end end
    section(L, "ALSO IN YOUR COMBAT LOG", C_BAD, extra)
  end
  local d = {}
  deathRows = {}
  if g and g.deaths and #g.deaths > 0 then
    for _, x in ipairs(g.deaths) do
      d[#d + 1] = ("%s %s - %s"):format(x.t and clock(x.t) or "?", x.n, x.by or "?")
      deathRows[#deathRows + 1] = { t = x.t, n = x.n, by = x.by, id = x.id, late = (wAt and x.t and x.t > wAt) and true or nil }
    end
  elseif l and l.died then
    for _, x in ipairs(l.died) do
      d[#d + 1] = ("%s %s - %s"):format(clock(x.t), x.name, x.by or "?")
      deathRows[#deathRows + 1] = { t = x.t, n = x.name, by = x.by, late = (wAt and x.t and x.t > wAt) and true or nil }
    end
  end
  if l and l.tl and #l.tl > 0 then
    -- the whole pull in order: boss casts, deaths, battle res, boss health, missed swaps, wipe point
    local TLC = { cast = "|cffebebeb", death = "|cffff4d40", late = "|cff9e9ea8", res = "|cff61e061", hp = "|cff9e9ea8", swap = "|cffff4d40", wipe = "|cffff4d40", ["end"] = "|cffffd161" }
    local t = {}
    for _, e in ipairs(l.tl) do t[#t + 1] = ("%s %s%s|r"):format(clock(e.t), TLC[e.k] or "|cffebebeb", e.s) end
    section(L, "TIMELINE (grey = after the wipe point)", "|cffebebeb", t)
  else
    section(L, DEATH_TITLE, "|cffffcc26", d)
  end
  local pl = {}
  if g and g.players and #g.players > 0 then
    for _, x in ipairs(g.players) do
      pl[#pl + 1] = ("%s%s|r · DPS %s%s%s%s"):format(x.me and C_YOU or "|cffebebeb", x.n, k(x.dps),
        (x.hps or 0) > 100 and (" · HPS " .. k(x.hps)) or "", (x.avoid or 0) > 0 and (" · |cffff4d40avoidable " .. k(x.avoid) .. "|r") or "",
        x.died and (" · |cffff4d40died: " .. x.died .. "|r") or "")
    end
  elseif l and l.players then
    for _, x in ipairs(l.players) do
      pl[#pl + 1] = ("%s%s|r · DPS %s%s%s"):format(x.me and C_YOU or "|cffebebeb", x.name, k(x.dps),
        (x.hps or 0) > 100 and (" · HPS " .. k(x.hps)) or "", (x.deaths or 0) > 0 and (" · |cffff4d40died|r") or "")
    end
  end
  section(L, "EVERYONE (damage order)", "|cffebebeb", pl)
  if g and (g.hidden or 0) > 0 then L[#L + 1] = C_MUTED .. ("%d entries had hidden names (the game hides some units).|r"):format(g.hidden) end
  if g and g.note then L[#L + 1] = C_MUTED .. g.note .. "|r" end
  return table.concat(L, "\n")
end

-- a boss on one night: the lab's summary when there is one, else built from the in-game pulls
local function bossText(n, b)
  local L = {}
  L[#L + 1] = ("%s%s|r - %s"):format(C_HEAD, b.name, n.label)
  L[#L + 1] = ("%d pull(s), %d kill(s)%s"):format(#b.list, b.kills, b.best and (", best wipe: boss on " .. pct(b.best)) or "")
  L[#L + 1] = "Pulls, newest first: " .. chips(b.list)
  L[#L + 1] = " "
  if b.lab then
    section(L, "WHAT WENT WRONG TONIGHT", C_BAD, b.lab.wrong)
    section(L, "WHAT IS WORKING", C_GOOD, b.lab.worked)
    section(L, "FIX NEXT TIME", C_FIX, b.lab.improve)
    local c = {}
    for _, x in ipairs(b.lab.coach or {}) do
      c[#c + 1] = ("%s: %d death(s), %d avoidable hit(s)%s"):format(x.name, x.deaths, x.hits, (x.by and x.by ~= "") and (", died most to " .. x.by) or "")
    end
    section(L, "PLAYERS TO TALK TO", C_YOU, c)
  else
    local by, who, fixes, seenFix = {}, {}, {}, {}
    for _, p in ipairs(b.list) do
      local g = p.game
      if g then
        for _, d in ipairs(g.deaths or {}) do
          if d.by then by[d.by] = (by[d.by] or 0) + 1 end
          who[d.n] = (who[d.n] or 0) + 1
        end
        for _, s in ipairs(g.improve or {}) do if not seenFix[s] then seenFix[s] = true; fixes[#fixes + 1] = s end end
      end
    end
    local wrong, ord = {}, {}
    for ab, c in pairs(by) do ord[#ord + 1] = { ab = ab, c = c } end
    table.sort(ord, function(x, y) return x.c > y.c end)
    for i, x in ipairs(ord) do if i <= 4 then wrong[#wrong + 1] = ("%s caused %d death(s)."):format(x.ab, x.c) end end
    section(L, "WHAT WENT WRONG TONIGHT", C_BAD, wrong)
    section(L, "FIX NEXT TIME", C_FIX, fixes, 5)
    local c, po = {}, {}
    for nm, x in pairs(who) do po[#po + 1] = { n = nm, c = x } end
    table.sort(po, function(x, y) return x.c > y.c end)
    for i, x in ipairs(po) do if i <= 6 then c[#c + 1] = ("%s: %d death(s)"):format(x.n, x.c) end end
    section(L, "PLAYERS TO TALK TO", C_YOU, c)
  end
  L[#L + 1] = C_MUTED .. "Click a pull on the left for its full review.|r"
  return table.concat(L, "\n")
end

local function nightText(n)
  local L = {}
  L[#L + 1] = ("%sRaid night %s|r"):format(C_HEAD, n.label)
  L[#L + 1] = ("%d pull(s), %d kill(s)%s"):format(n.pulls, n.kills, n.from and (" - " .. hhmm(n.from) .. " to " .. hhmm(n.to)) or "")
  L[#L + 1] = " "
  L[#L + 1] = headLine(C_HEAD, "BOSSES (last pulled first)")
  for _, b in ipairs(n.bosses) do
    L[#L + 1] = ("  %s%s|r: %d pull(s), %s"):format("|cffebebeb", b.name, #b.list,
      b.kills > 0 and ("|cff61e061killed|r" .. (b.kills > 1 and (" x" .. b.kills) or "")) or ("best wipe " .. (b.best and pct(b.best) or "?")))
    L[#L + 1] = "      " .. chips(b.list)
  end
  L[#L + 1] = " "
  local top = {}
  for _, b in ipairs(n.bosses) do
    local w = b.lab and b.lab.wrong
    if w and w[1] then top[#top + 1] = b.name .. ": " .. w[1] end
    local f = b.lab and b.lab.improve
    if f and f[1] then top[#top + 1] = "|cff4d99ff" .. b.name .. " fix:|r " .. f[1] end
  end
  section(L, "BIGGEST PROBLEMS", C_BAD, top)
  L[#L + 1] = C_MUTED .. "Click a boss on the left for that boss tonight, or a pull for its full review.|r"
  return table.concat(L, "\n")
end

-- character analysis pages (D-265)
local VERDICT = { low = "|cffff4d40LOW|r", ["bit low"] = "|cffffcc26a bit low|r", top = "|cff61e061top|r", ok = "|cff9e9ea8ok|r", unsure = "|cff9e9ea8not judged|r" } -- D-333: unsure = too few kills, guessed spec, or a range that reaches normal
local function gearLine(name)
  local g = ns.RaidGear and ns.RaidGear.Get(name)
  if not g or not g.ilvl then return nil end
  local med = ns.RaidGear.Median()
  return ("item level %.1f%s"):format(g.ilvl, med and (" (raid %.1f)"):format(med) or "") .. " - all level-60 characters average 59.5, the best 64.4 (wowforeverprogress.com, 16 Dec)", g, med
end
local function mainNumber(x)
  if x.role == "healer" then return ("heal %s/s"):format(k(x.hps or 0)) end
  return ("dmg %s/s"):format(k(x.dps or 0))
end

local function playersText(n)
  local L = {}
  local list = nightPlayers(n)
  L[#L + 1] = ("%sPlayers - %s|r"):format(C_HEAD, n.label)
  if n.labPlayers then
    L[#L + 1] = C_MUTED .. "From your combat log: damage / healing per second while alive (dying is not counted as low damage), against the other damage dealers / healers that night. LOW = under 75% of the median, a bit low = under 90% (rule of thumb).|r"
  else
    L[#L + 1] = C_MUTED .. "From the game's own reviews (average per pull, time dead included). Run Raid Report after the raid for the fair version (time alive, class, gear numbers).|r"
  end
  local running, left = false, 0
  if ns.RaidGear then running, left = ns.RaidGear.Busy() end
  if running then L[#L + 1] = ("|cff4d99ffGear check running: %d player(s) left.|r"):format(left) end
  L[#L + 1] = " "
  local lastRole
  for _, x in ipairs(list) do
    if x.role ~= lastRole then
      lastRole = x.role
      L[#L + 1] = headLine(C_HEAD, (x.role == "tank" and "TANKS") or (x.role == "healer" and "HEALERS") or "DAMAGE DEALERS")
    end
    local gl = gearLine(x.name)
    L[#L + 1] = ("  %s%s|r (%s) · %s · %s%s%s"):format(x.me and C_YOU or "|cffebebeb", x.name, className(x.cls), VERDICT[x.verdict or "ok"] or "",
      mainNumber(x), x.ratio and x.role ~= "tank" and (" · " .. pct(100 * x.ratio) .. " of median") or "",
      gl and (" · " .. C_MUTED .. gl .. "|r") or "")
  end
  L[#L + 1] = " "
  L[#L + 1] = C_MUTED .. "Click a player for why and what to fix. Gear check (bottom) inspects everyone in range for item level, empty slots and enchants.|r"
  return table.concat(L, "\n")
end

local function playerText(n, x, nights)
  local L = {}
  L[#L + 1] = ("%s%s|r - %s · %s"):format(C_HEAD, x.name, x.spec or (className(x.cls) .. " " .. (x.role or "?")), n.label)
  if x.role == "tank" then
    L[#L + 1] = ("Tank: %s, %d death(s) in %d pull(s). Damage is not judged for tanks."):format(mainNumber(x), x.deaths or 0, x.pulls or 0)
  else
    if x.bench and x.spec then
      -- what this spec SHOULD do: the same spec in public kills of the same bosses (H188)
      L[#L + 1] = ("%s %s of what other %ss do in public kills of these bosses (median = 100%%)"):format(VERDICT[x.verdict or "ok"] or "", pct(100 * x.bench), x.spec)
      -- D-333 (audit R3): how sure: the 90% range over the pulls, how many pulls, how much kill time, and a guessed spec
      if x.benchLo and x.benchHi then
        L[#L + 1] = ("90%% range %s-%s over %d pull(s)%s%s"):format(pct(100 * x.benchLo), pct(100 * x.benchHi), x.benchN or 0,
          (x.benchKillT and x.benchKillT > 0) and (", %s of kills"):format(clock(x.benchKillT)) or ", wipes only",
          x.specGuess and " Â· spec guessed (no signature spell seen)" or "")
      end
      L[#L + 1] = C_MUTED .. "Source: wowforeverprogress.com, Warcraft Logs kills of many guilds, read 16 Dec. In your raid: " .. mainNumber(x) ..
        ((x.rank and x.of and x.of > 0) and (" (#%d of %d)"):format(x.rank, x.of) or "") .. "|r"
    else
      L[#L + 1] = ("%s %s%s%s"):format(VERDICT[x.verdict or "ok"] or "", mainNumber(x), x.ratio and (" = " .. pct(100 * x.ratio) .. " of your raid's median") or "",
        (x.rank and x.of and x.of > 0) and (" (#%d of %d)"):format(x.rank, x.of) or "")
      L[#L + 1] = C_MUTED .. "No public benchmark for this spec here: compared with your own raid only.|r"
    end
  -- gear first, then play (D-269): public numbers are not split by gear, so a low player whose gear is behind is a gear problem
  if x.verdict == "low" or x.verdict == "bit low" then
    local gl0, g0, med0 = gearLine(x.name)
    local cause = x.cause
    if g0 and g0.ilvl then cause = ((med0 and g0.ilvl < med0 - 2) or g0.ilvl < 59.5) and "gear" or "play" end -- a fresh gear check wins
    if cause == "gear" then L[#L + 1] = "|cffffcc26WHY: gear behind|r - being under the spec's public median is expected with this gear: upgrade first, then judge the play."
    elseif cause == "play" then L[#L + 1] = "|cffffcc26WHY: play|r - gear is in line with your raid, so the gap is rotation, time on the boss or target choice."
    elseif cause == "deaths" then L[#L + 1] = "|cffffcc26WHY: deaths|r - dead for a big part of the fight." end
  end
  end
  L[#L + 1] = " "
  local l = x.lab
  local fix = {}
  if l then
    section(L, "WHAT TO LOOK AT", C_BAD, l.bad)
    section(L, "GOOD", C_GOOD, l.good)
    for _, s in ipairs(l.fix or {}) do fix[#fix + 1] = s end
    local nums = { ("Health %s, attack power %s, spell power %s, armor %s, level %d (highest the log saw, buffed)."):format(k(l.hp or 0), k(l.ap or 0), k(l.sp or 0), k(l.armor or 0), l.level or 0),
      ("%s casts per minute while alive; dead for %d%% of the fight time."):format(tostring(l.cpm or 0), math.floor((l.deadPct or 0) + 0.5)) }
    local per = {}
    for _, bb in ipairs(l.bosses or {}) do
      per[#per + 1] = ("%s %s%s"):format(bossName(bb.key), k((bb.med and bb.mine) or (x.role == "healer" and (bb.hps or 0) or (bb.dps or 0))),
        bb.med and (" (spec median " .. k(bb.med) .. ", top quarter " .. k(bb.p75) .. (bb.kill and "" or ", wipes only") .. ")") or "")
    end
    if #per > 0 then nums[#nums + 1] = (x.role == "healer" and "Healing" or "Damage") .. " per boss: " .. table.concat(per, ", ") .. "." end
    section(L, "NUMBERS", "|cffebebeb", nums)
  else
    section(L, "NUMBERS", "|cffebebeb", { ("%d pull(s), %d death(s). Run Raid Report after the raid for the full analysis."):format(x.pulls or 0, x.deaths or 0) })
  end
  -- gear (in-game gear check)
  local gl, g, med = gearLine(x.name)
  local gear = {}
  if g then
    gear[#gear + 1] = ("%s, checked %s."):format(gl, date("%d %b %H:%M", g.at))
    local sl = {}
    for _, s in ipairs(g.slots or {}) do if s.l then sl[#sl + 1] = s end end
    table.sort(sl, function(a, b2) return a.l < b2.l end)
    local low = {}
    for i, s in ipairs(sl) do if i <= 3 then low[#low + 1] = ("%s %d"):format(s.s, s.l) end end
    if #low > 0 then gear[#gear + 1] = "Lowest items: " .. table.concat(low, ", ") .. "." end
    if g.empty and #g.empty > 0 then gear[#gear + 1] = "|cffff4d40Empty: " .. table.concat(g.empty, ", ") .. ".|r"; fix[#fix + 1] = "Fill the empty slot(s): " .. table.concat(g.empty, ", ") .. "." end
    if g.noEnch and #g.noEnch > 0 then gear[#gear + 1] = "|cffffcc26No enchant: " .. table.concat(g.noEnch, ", ") .. ".|r"; fix[#fix + 1] = "Enchant " .. table.concat(g.noEnch, ", ") .. "." end
    if (g.unknown or 0) > 0 then gear[#gear + 1] = C_MUTED .. g.unknown .. " item(s) were still loading: check again for the full list.|r" end
    if x.verdict == "low" or x.verdict == "bit low" then
      if med and g.ilvl < med - 3 then
        fix[#fix + 1] = ("Gear is a big part of it: item level %.1f below the raid. Upgrade the lowest items first (%s)."):format(med - g.ilvl, table.concat(low, ", "))
      elseif med then
        fix[#fix + 1] = "Gear is in line with the raid: the gap is play (rotation, time on the boss, deaths). Compare with the top player of the class."
      end
    end
  else
    gear[#gear + 1] = C_MUTED .. "No gear check yet. Press Gear check between pulls, with this player in range.|r"
  end
  section(L, "GEAR", "|cffebebeb", gear)
  section(L, "FIX", C_FIX, fix)
  -- other nights
  local other = {}
  for _, on in ipairs(nights or {}) do
    if on.key ~= n.key then
      for _, y in ipairs(nightPlayers(on)) do
        if y.name == x.name then
          other[#other + 1] = ("%s: %s %s%s"):format(on.label, VERDICT[y.verdict or "ok"] or "", mainNumber(y), y.ratio and y.role ~= "tank" and (" (" .. pct(100 * y.ratio) .. (y.bench and " of the spec's public median)" or " of your raid's median)")) or "")
        end
      end
    end
  end
  section(L, "OTHER NIGHTS (newest first)", "|cffebebeb", other)
  if x.me then L[#L + 1] = C_MUTED .. "For your own rotation and stats: WoW Assistant's Stats tab and Performance Lab, if you use it.|r" end
  return table.concat(L, "\n")
end

-- a short message to send one raider (D-268): verdict vs their spec, what to fix, what went well
local function strip(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function first(list, n, cut)
  local out = {}
  for i = 1, math.min(n, #(list or {})) do
    local s = strip(list[i]):gsub("^LOW for the spec%. ", ""):gsub("^A bit low for the spec%. ", ""):gsub("^Top quarter of the spec%. ", ""):gsub("^Normal for the spec%. ", "")
    s = s:match("^(.-%.)%s") or s -- the first sentence only
    if #s > (cut or 160) then s = s:sub(1, (cut or 160) - 3) .. "..." end
    out[#out + 1] = s
  end
  return out
end
local VERDICT_WORD = { low = "low", ["bit low"] = "a bit low", ok = "normal", top = "top quarter", unsure = "not judged (too little data)" }
local function shareOne(n, x)
  local l = x.lab or {}
  local L = { ("%s - raid review %s"):format(x.name, n.label) }
  if x.role == "tank" then L[#L + 1] = ("Tank: %d death(s) in %d pulls."):format(x.deaths or 0, x.pulls or 0)
  elseif x.bench and x.spec then L[#L + 1] = ("Your %s: %d%% of what other %ss do in public kills of these bosses (%s)."):format(x.role == "healer" and "healing" or "damage",
    math.floor(100 * x.bench + 0.5), x.spec, VERDICT_WORD[x.verdict or "ok"] or "normal")
  else L[#L + 1] = ("Verdict: %s."):format(VERDICT_WORD[x.verdict or "ok"] or "normal") end
  local fix = first(l.fix, 2)
  local bad = first(l.bad, 2)
  for i = (x.bench and 2 or 1), #bad do L[#L + 1] = "To look at: " .. bad[i] end
  for _, s in ipairs(fix) do L[#L + 1] = "Fix: " .. s end
  local good = first(l.good, 1)
  if good[1] and not good[1]:find("^Damage against") and not good[1]:find("^Healing against") then L[#L + 1] = "Good: " .. good[1] end
  return table.concat(L, "\n")
end
local function shareAll(n)
  local L = { "Raid review " .. n.label .. " (vs your spec in public kills; tanks by deaths):" }
  for _, x in ipairs(nightPlayers(n)) do
    local s = x.role == "tank" and ("%s: tank, %d death(s)"):format(x.name, x.deaths or 0)
      or ("%s: %s%s"):format(x.name, VERDICT_WORD[x.verdict or "ok"] or "normal", x.bench and (" (" .. math.floor(100 * x.bench + 0.5) .. "%)") or "")
    local fx = first((x.lab or {}).fix, 1, 110)[1]
    if fx and (x.verdict == "low" or x.verdict == "bit low") then s = s .. " - " .. fx end
    L[#L + 1] = s
  end
  return table.concat(L, "\n")
end

local function plainText(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local out = {}
  for line in s:gmatch("[^\n]+") do
    if line ~= " " then
      if #line > 250 then line = line:sub(1, 247) .. "..." end
      out[#out + 1] = line
    end
  end
  return table.concat(out, "\n")
end

---------------------------------------------------------------------------
-- the window
---------------------------------------------------------------------------
local win
local model = {}
local sel = {}         -- { night = key, boss = key, at = pull start } (boss / at nil = that level)
local open = {}        -- [nightKey] / [nightKey .. "|" .. bossKey] = true / false (expanded)
local ROW_H = 28 -- DESIGN.md row height (26-34)
local NIGHT_GAP = 8 -- s: a little air above each raid night after the first (groups by space)
local PANE_W = 560 -- the page on the right: DESIGN.md body width (~90 characters)

local function isOpen(id, default)
  if open[id] == nil then return default end
  return open[id]
end

local function findSel()
  for _, n in ipairs(model) do
    if n.key == sel.night then
      if not sel.boss then return n end
      for _, b in ipairs(n.bosses) do
        if b.key == sel.boss then
          if not sel.at then return n, b end
          for _, p in ipairs(b.list) do if p.at == sel.at then return n, b, p end end
          return n, b
        end
      end
      return n
    end
  end
end

local render

local function rowButton(i)
  local r = win.rows[i]
  if r then return r end
  -- list row (D-278, docs/DESIGN.md "list row", as the Raid Journal's rows): faint plate, gold on hover, 3 px gold stripe
  -- when chosen; a diamond (gold = open) on rows that fold; name white, note muted (KILL green / WIPE red). Placed by render.
  local St = ns.Style
  r = CreateFrame("Button", nil, win.tree)
  r:SetHeight(ROW_H)
  r.plate = r:CreateTexture(nil, "BACKGROUND")
  r.plate:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -1)
  r.plate:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 1)
  r.plate:SetColorTexture(1, 1, 1, 0.035)
  r.sel = r:CreateTexture(nil, "ARTWORK")
  r.sel:SetPoint("TOPLEFT", r.plate, "TOPLEFT", 0, 0)
  r.sel:SetPoint("BOTTOMLEFT", r.plate, "BOTTOMLEFT", 0, 0)
  r.sel:SetWidth(3)
  r.sel:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 1)
  r.sel:Hide()
  r.dia = St.Diamond(r, 12)
  r.dia.fill:SetSize(6, 6)
  r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.left:SetJustifyH("LEFT")
  r.left:SetWordWrap(false)
  r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.right:SetPoint("RIGHT", r, "RIGHT", -8, 0)
  r.right:SetJustifyH("RIGHT")
  r.right:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  r.left:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
  r:SetScript("OnEnter", function(self) self.plate:SetColorTexture(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.09) end)
  r:SetScript("OnLeave", function(self) self.plate:SetColorTexture(1, 1, 1, self.sel:IsShown() and 0.07 or 0.035) end)
  r:SetScript("OnClick", function(self)
    local d = self.data
    if not d then return end
    if d.kind == "night" then
      local same = sel.night == d.n.key and not sel.boss
      sel = { night = d.n.key }
      if same then open[d.n.key] = not isOpen(d.n.key, d.defaultOpen) else open[d.n.key] = true end
    elseif d.kind == "boss" then
      local id = d.n.key .. "|" .. d.b.key
      local same = sel.night == d.n.key and sel.boss == d.b.key and not sel.at
      sel = { night = d.n.key, boss = d.b.key }
      if same then open[id] = not isOpen(id, d.defaultOpen) else open[id] = true end
    elseif d.kind == "players" then
      local id = d.n.key .. "|players"
      local same = sel.night == d.n.key and sel.pl and not sel.who
      sel = { night = d.n.key, pl = true }
      if same then open[id] = not isOpen(id, false) else open[id] = true end
    elseif d.kind == "player" then
      sel = { night = d.n.key, pl = true, who = d.x.name }
    else
      sel = { night = d.n.key, boss = d.b.key, at = d.p.at }
    end
    render()
  end)
  win.rows[i] = r
  return r
end

local function treeRows()
  local rows = {}
  for ni, n in ipairs(model) do
    local nOpen = isOpen(n.key, ni == 1)
    rows[#rows + 1] = { kind = "night", n = n, defaultOpen = ni == 1, isOpen = nOpen }
    if nOpen then
      for _, b in ipairs(n.bosses) do
        local id = n.key .. "|" .. b.key
        local def = ni == 1 and sel.night == n.key and sel.boss == b.key
        local bOpen = isOpen(id, def)
        rows[#rows + 1] = { kind = "boss", n = n, b = b, defaultOpen = def, isOpen = bOpen }
        if bOpen then for _, p in ipairs(b.list) do rows[#rows + 1] = { kind = "pull", n = n, b = b, p = p } end end
      end
      local list = nightPlayers(n)
      if #list > 0 then
        local pOpen = isOpen(n.key .. "|players", false)
        rows[#rows + 1] = { kind = "players", n = n, isOpen = pOpen, count = #list }
        if pOpen then for _, x in ipairs(list) do rows[#rows + 1] = { kind = "player", n = n, x = x } end end
      end
    end
  end
  return rows
end

local function dataLine()
  local saved = ns.db and ns.db.raidPulls or {}
  local keep = ns.RaidSet and ns.RaidSet.Get("raidKeep") or 100
  local kb = math.ceil(approxBytes(saved, 0) / 1024)
  local s = ("In game: %d fight(s) saved, keeps the newest %d (about %d KB)."):format(#saved, keep, kb)
  local lab = ns.RaidLab
  if lab and lab.nights then
    s = s .. (" From your combat logs: %d pull(s) over %d night(s), %d log file(s) (%d MB, last %d days), made %s (%d KB)."):format(
      lab.pulls or 0, lab.nightCount or #lab.nights, lab.files or 0, lab.logMB or 0, lab.days or 0, lab.generated or "?", lab.kb or 0)
  else
    s = s .. " No combat-log report yet: run tools\\raidlab\\Raid Report.cmd after a raid, then /reload."
  end
  return s
end

-- the page on the right (D-278, docs/DESIGN.md "page"): title (gold) -> summary (body) -> xl -> sections. Each section of
-- the report text becomes a folding St.Header + its body (white 0.92, spacing 3, inset m); open / closed is remembered per
-- title in ns.db.folds.reports (open the first time). The text itself is not changed: Copy still takes all of it.
local heads, bodies = {}, {}
-- a death row (DESIGN.md "list row" + "an ability": 20 px square with the killing ability's icon, red edge; no spell known
-- = an empty red square): name white, cause muted, time muted on the right. A death after the wipe point steps back
-- (half opacity, and says so in words).
local deathPool = {}
local GOOD, BAD = { 0.38, 0.88, 0.38 }, { 1, 0.3, 0.25 } -- DESIGN.md good / danger
local function deathRow(i)
  local r = deathPool[i]
  if r then return r end
  local St = ns.Style
  r = CreateFrame("Frame", nil, win.inner)
  r:SetSize(PANE_W - 12, ROW_H)
  r.sq = St.Diamond(r, 20)
  r.sq:SetPoint("LEFT", r, "LEFT", 0, 0)
  r.sq:SetColor(BAD[1], BAD[2], BAD[3])
  r.time = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.time:SetPoint("RIGHT", r, "RIGHT", -8, 0)
  r.time:SetJustifyH("RIGHT")
  r.time:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  r.text:SetPoint("LEFT", r.sq, "RIGHT", 8, 0)
  r.text:SetPoint("RIGHT", r.time, "LEFT", -8, 0)
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(false)
  deathPool[i] = r
  return r
end
local function foldStore()
  if not ns.db then return {} end
  ns.db.folds = ns.db.folds or {}
  ns.db.folds.reports = ns.db.folds.reports or {}
  return ns.db.folds.reports
end
local function plainTitle(s) return ((s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))) end
-- split the report into blocks: { head = <title line> or nil, lines = { ... } }; a section ends at its " " line
local function blocks(text)
  local cur = { lines = {} }
  local out = { cur }
  for line in (text .. "\n"):gmatch("(.-)\n") do
    if HEADS[line] then
      cur = { head = line, lines = {} }; out[#out + 1] = cur
    elseif line == " " and cur.head then
      cur = { lines = {} }; out[#out + 1] = cur
    else
      cur.lines[#cur.lines + 1] = line
    end
  end
  for _, b in ipairs(out) do
    local L = b.lines
    while L[1] == " " or L[1] == "" do table.remove(L, 1) end
    while #L > 0 and (L[#L] == " " or L[#L] == "") do table.remove(L) end
  end
  return out
end
local function layoutPage(text)
  local inner = win.inner
  local bl = blocks(text)
  local intro = bl[1].lines
  win.pageTitle:SetText(table.remove(intro, 1) or "")
  local y = win.pageTitle:GetStringHeight()
  local nh, nb, nd = 0, 0, 0
  local function deathList(x)
    for _, d in ipairs(deathRows) do
      nd = nd + 1
      local r = deathRow(nd)
      local icon = d.id and safe(C_Spell.GetSpellTexture, d.id) -- H18
      if isSecret(icon) then icon = nil end
      r.sq.icon:SetTexture(icon)
      r.text:SetText(("%s%s%s|r"):format(d.n or "?", C_MUTED, (d.by and (" · killed by " .. d.by) or " · cause unknown") .. (d.late and " (after the wipe point)" or "")))
      r.time:SetText(d.t and clock(d.t) or "")
      r:SetAlpha(d.late and 0.5 or 1)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", inner, "TOPLEFT", x, -y)
      r:Show()
      y = y + ROW_H
    end
  end
  local function body(lines, x, w)
    nb = nb + 1
    local fs = bodies[nb]
    if not fs then
      fs = inner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      fs:SetJustifyH("LEFT")
      fs:SetSpacing(3)
      fs:SetTextColor(0.92, 0.92, 0.92)
      bodies[nb] = fs
    end
    fs:SetWidth(w)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", inner, "TOPLEFT", x, -y)
    fs:SetText(table.concat(lines, "\n"))
    fs:Show()
    return fs:GetStringHeight()
  end
  if #intro > 0 then y = y + 8 + body(intro, 0, PANE_W) end -- s: title to its summary
  y = y + 24 -- xl: summary to the first section
  for i = 2, #bl do
    local s = bl[i]
    if s.head then
      nh = nh + 1
      local h = heads[nh]
      if not h then
        h = ns.Style.Header(inner, PANE_W)
        h:SetScript("OnMouseUp", function(self)
          local f = foldStore()
          f[self.key] = (f[self.key] == false) and true or false
          render(true)
        end)
        heads[nh] = h
      end
      local t = plainTitle(s.head)
      h.key = (t:gsub("%d+", "#"))
      local isOpenSec = foldStore()[h.key] ~= false
      h:SetOpen(isOpenSec)
      h.title:SetText(t)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, -y)
      h:Show()
      y = y + 26 + 8 -- header bar, then s to its body (or to the next closed header)
      if isOpenSec and #s.lines > 0 then
        if t == DEATH_TITLE and deathRows and #deathRows > 0 then deathList(12); y = y + 24 -- rows, xl to the next section
        else y = y + body(s.lines, 12, PANE_W - 24) + 24 end -- m inset, xl to the next section
      end
    elseif #s.lines > 0 then
      y = y + body(s.lines, 0, PANE_W) + 24 -- a loose note (source, hint) between or after sections
    end
  end
  for i = nh + 1, #heads do heads[i]:Hide() end
  for i = nb + 1, #bodies do bodies[i]:Hide() end
  for i = nd + 1, #deathPool do deathPool[i]:Hide() end
  inner:SetHeight(math.max(1, y))
end

render = function(keepScroll)
  if not win then return end
  local St = ns.Style
  local rows = treeRows()
  local y = 0
  for i, d in ipairs(rows) do
    local r = rowButton(i)
    r.data = d
    if d.kind == "night" and i > 1 then y = y + NIGHT_GAP end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", win.tree, "TOPLEFT", 0, -y)
    r:SetPoint("RIGHT", win.tree, "RIGHT", 0, 0)
    y = y + ROW_H
    local isSel
    local level = (d.kind == "night" and 0) or ((d.kind == "boss" or d.kind == "players") and 1) or 2
    local folds = level < 2
    -- a pull gets a small square too: green = kill, red = wipe (the row also says KILL / WIPE)
    local isPull = d.kind == "pull"
    r.dia:SetShown(folds or isPull)
    if folds or isPull then
      r.dia:ClearAllPoints()
      r.dia:SetPoint("LEFT", r, "LEFT", 8 + 12 * level, 0)
    end
    if isPull then
      local c = d.p.kill and GOOD or BAD
      r.dia.fill:SetSize(8, 8)
      r.dia.fill:SetColorTexture(c[1], c[2], c[3], 0.95)
      r.dia:SetColor(c[1], c[2], c[3], 1)
    elseif folds then
      r.dia.fill:SetSize(6, 6)
      r.dia.fill:SetColorTexture(d.isOpen and St.GOLD[1] or 0, d.isOpen and St.GOLD[2] or 0, d.isOpen and St.GOLD[3] or 0, d.isOpen and 0.95 or 0.5)
      r.dia:SetColor(St.GOLD[1], St.GOLD[2], St.GOLD[3], d.isOpen and 1 or 0.6)
    end
    r.left:SetPoint("LEFT", r, "LEFT", 24 + 12 * level, 0)
    if d.kind == "night" then
      r.left:SetText(d.n.label)
      r.right:SetText(("%d pulls, %s"):format(d.n.pulls, d.n.kills > 0 and (C_GOOD .. d.n.kills .. " kill(s)|r") or "no kill"))
      isSel = sel.night == d.n.key and not sel.boss and not sel.pl
    elseif d.kind == "boss" then
      r.left:SetText(d.b.name)
      r.right:SetText(d.b.kills > 0 and (C_GOOD .. "killed|r, " .. #d.b.list .. " pulls") or (#d.b.list .. " pulls, best " .. (d.b.best and pct(d.b.best) or "?")))
      isSel = sel.night == d.n.key and sel.boss == d.b.key and not sel.at
    elseif d.kind == "players" then
      r.left:SetText("Players")
      local lowN = 0
      for _, x in ipairs(nightPlayers(d.n)) do if x.verdict == "low" or x.verdict == "bit low" then lowN = lowN + 1 end end
      r.right:SetText(d.count .. " players" .. (lowN > 0 and (", " .. C_BAD .. lowN .. " low|r") or ""))
      isSel = sel.night == d.n.key and sel.pl and not sel.who
    elseif d.kind == "player" then
      local x = d.x
      r.left:SetText((x.me and (C_YOU .. x.name .. "|r") or x.name) .. " " .. C_MUTED .. className(x.cls) .. "|r")
      r.right:SetText((VERDICT[x.verdict or "ok"] or "") .. " · " .. (x.role == "tank" and "tank" or (x.ratio and pct(100 * x.ratio) or mainNumber(x))))
      isSel = sel.night == d.n.key and sel.who == x.name
    else
      local p = d.p
      r.left:SetText(("Pull %d · %s"):format(p.num, hhmm(p.at)))
      r.right:SetText((p.kill and (C_GOOD .. "KILL|r") or (C_BAD .. "WIPE " .. (p.pct and pct(p.pct) or "") .. "|r")) .. (" · " .. clock(p.dur)))
      isSel = sel.night == d.n.key and sel.boss == d.b.key and sel.at == p.at
    end
    isSel = isSel and true or false
    -- night = gold (its group title); other rows white, brighter when chosen
    if d.kind == "night" then r.left:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
    else local c = isSel and 1 or 0.92; r.left:SetTextColor(c, c, c) end
    r.sel:SetShown(isSel)
    r.plate:SetColorTexture(1, 1, 1, isSel and 0.07 or 0.035)
    r:Show()
  end
  for i = #rows + 1, #win.rows do win.rows[i]:Hide(); win.rows[i].data = nil end
  win.tree:SetHeight(math.max(1, y))
  -- right side
  local n, b, p = findSel()
  local text, who
  deathRows = nil -- only a pull page draws death rows (pullText fills them)
  if n and sel.pl then
    b, p = nil, nil
    for _, x in ipairs(nightPlayers(n)) do if x.name == sel.who then who = x end end
    if who then text = playerText(n, who, model) else text = playersText(n) end
  elseif p then text = pullText(n, b, p)
  elseif b then text = bossText(n, b)
  elseif n then text = nightText(n)
  else
    text = C_HEAD .. "No raid reports yet.|r\n\nAfter each boss pull (kill or wipe) the game's review appears here by itself.\n\n" ..
      "For the full picture (every hit, tank swaps, who stood where), type /combatlog before the first pull, and after the raid " ..
      "double-click tools\\raidlab\\Raid Report.cmd in the wow-assistant project folder (raid lead), then /reload."
  end
  win.text = text
  -- headline (answer first, DESIGN.md section 3): the first fix the page itself lists; hidden when the page has none
  local head
  if who then
    local fx = who.lab and who.lab.fix and who.lab.fix[1]
    head = fx and ("Fix: " .. strip(fx))
  elseif p then
    local imp = (p.game and p.game.improve) or (p.lab and p.lab.improve)
    head = imp and imp[1] and ("Next pull: " .. strip(imp[1]))
  elseif b and not sel.pl then
    local imp = b.lab and b.lab.improve
    if not (imp and imp[1]) then
      for _, q in ipairs(b.list) do if q.game and q.game.improve and q.game.improve[1] then imp = q.game.improve; break end end
    end
    head = imp and imp[1] and ("Fix next time: " .. strip(imp[1]))
  end
  win.headline:SetText(head)
  win.data:ClearAllPoints()
  if win.headline:IsShown() then win.data:SetPoint("TOPLEFT", win.headline, "BOTTOMLEFT", 0, -8) -- s under the headline
  else win.data:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -40) end -- right under the 40 px title bar
  win.data:SetPoint("RIGHT", win, "RIGHT", -12, 0)
  layoutPage(text)
  if not keepScroll then win.sf:SetVerticalScroll(0) end
  win.data:SetText(dataLine())
  win.guide:SetEnabled(b ~= nil)
  win.copy:SetEnabled(n ~= nil)
end

local function build()
  if win then return end
  -- style v2 (step 5): the same title bar as every window (Blizzard portrait window skinned by the kit, as the Raid
  -- Journal: gold title, thin X top-right that hides the window), instead of a hand-made one
  win = CreateFrame("Frame", "WoWAssistantRaidReview", UIParent, "PortraitFrameTemplate")
  ns.Style.SkinWindow(win) -- D-276
  win:SetSize(900, 590)
  win:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
  win:SetFrameStrata("HIGH")
  if win.SetTitle then win:SetTitle("Raid Reports") end
  if ns.RaidAddScaled then ns.RaidAddScaled(win) end
  ns.MakeMovable(win, "raidreview")
  table.insert(UISpecialFrames, "WoWAssistantRaidReview")
  local St = ns.Style
  -- under the 40 px title bar (DESIGN.md "window"): the headline (answer first), then the muted data line (render
  -- places it under the headline, or under the title bar when there is no headline)
  win.headline = St.Headline(win, 900 - 24)
  win.headline:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -40)
  win.headline:SetText(nil)
  win.data = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.data:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -40)
  win.data:SetPoint("RIGHT", win, "RIGHT", -12, 0)
  win.data:SetJustifyH("LEFT")
  win.data:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  -- left: the list (label muted, then rows; no box around it: space groups it, DESIGN.md principle 2). The list follows
  -- the data line down when that line wraps, so nothing overlaps.
  local head = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  head:SetPoint("TOPLEFT", win.data, "BOTTOMLEFT", 0, -24) -- xl: title bar to content
  head:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  head:SetText("Raid nights, newest first")
  local lbg = win:CreateTexture(nil, "BACKGROUND", nil, 1) -- the list's area (an anchor only, drawn clear)
  lbg:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
  lbg:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 12, 46)
  lbg:SetWidth(300)
  lbg:SetColorTexture(0, 0, 0, 0)
  local ts = CreateFrame("ScrollFrame", nil, win)
  ts:SetPoint("TOPLEFT", lbg, "TOPLEFT", 0, 0)
  ts:SetPoint("BOTTOMRIGHT", lbg, "BOTTOMRIGHT", 0, 0)
  ts:EnableMouseWheel(true)
  ts:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * ROW_H * 3)))
  end)
  win.tree = CreateFrame("Frame", nil, ts)
  win.tree:SetSize(300, 1)
  ts:SetScrollChild(win.tree)
  ns.Style.ScrollBar(ts, win) -- slim scroll bar (D-350)
  win.rows = {}
  -- right: the page, l (16) right of the list, m (12) from the window edge: 900 - 12 - 300 - 16 - 12 = PANE_W
  local sf = CreateFrame("ScrollFrame", nil, win)
  sf:SetPoint("TOPLEFT", head, "TOPLEFT", 300 + 16, 0)
  sf:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 46)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 40)))
  end)
  win.sf = sf
  local inner = CreateFrame("Frame", nil, sf)
  inner:SetSize(PANE_W, 1)
  sf:SetScrollChild(inner)
  ns.Style.ScrollBar(sf, win, 3) -- slim scroll bar (D-350)
  win.inner = inner
  win.pageTitle = inner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge") -- Title role
  win.pageTitle:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, 0)
  win.pageTitle:SetWidth(PANE_W)
  win.pageTitle:SetJustifyH("LEFT")
  win.pageTitle:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  -- buttons: footer row, m (12) from the edges, s (8) apart, DESIGN.md button height 22
  local function btn(label, w, x, fn, tip)
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    ns.Style.SkinButton(b) -- D-276
    b:SetSize(w, 22)
    b:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", x, 12)
    b:SetText(label)
    b:SetScript("OnClick", fn)
    if tip then
      -- HookScript (as the kit does) so the skin's gold hover stays; SetScript here used to replace it
      b:HookScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tip, 1, 1, 1, 1, true); GameTooltip:Show() end)
      b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return b
  end
  btn("Newest fight", 110, 12, function() ns.RaidReviewOpen() end, "Jump to the last pull.")
  win.copy = btn("Copy for chat", 180, 238, function()
    if not ns.RaidCopyBox then return end
    local n = findSel()
    if n and sel.pl then
      local who
      for _, x in ipairs(nightPlayers(n)) do if x.name == sel.who then who = x end end
      if who then ns.RaidCopyBox("Message for " .. who.name, plainText(shareOne(n, who))) else ns.RaidCopyBox("All players", plainText(shareAll(n))) end
    elseif win.text then ns.RaidCopyBox("Raid report", plainText(win.text)) end
  end, "Puts what is shown on the right in a box you can copy (Ctrl+C) for chat or Discord. Addons can't post in raid chat.")
  btn("Gear check", 100, 130, function()
    if not ns.RaidGear then return end
    local nQ = ns.RaidGear.Check(true)
    if nQ > 0 and model[1] then sel = { night = model[1].key, pl = true }; open[model[1].key] = true; open[model[1].key .. "|players"] = true; render() end
  end, "Inspects everyone in the raid who is in range, one at a time, never in a fight: item level, lowest items, empty slots, missing enchants. Shown on the player pages.")
  win.guide = btn("Boss guide", 110, 426, function()
    if ns.RaidGuideOpen and sel.boss then ns.RaidGuideOpen(sel.boss) end
  end, "Opens this boss in the Raid Journal: plan, your job, timers.")
  local hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- Muted role
  hint:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 17)
  hint:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  hint:SetText("Closes itself when a fight starts.")
end

-- Open the reports. gi = index in db.raidPulls to select (nil = the newest pull of all).
function ns.RaidReviewOpen(gi)
  build()
  model = buildModel()
  local pick
  for _, n in ipairs(model) do
    for _, b in ipairs(n.bosses) do
      for _, p in ipairs(b.list) do
        if (gi and p.gi == gi) or (not gi and (not pick or p.at > pick.p.at)) then pick = { n = n, b = b, p = p } end
      end
    end
  end
  if pick then
    sel = { night = pick.n.key, boss = pick.b.key, at = pick.p.at }
    open[pick.n.key] = true
    open[pick.n.key .. "|" .. pick.b.key] = true
  end
  render()
  win:Show()
end
ns.RaidReportsOpen = ns.RaidReviewOpen

-- the gear check finished a player: redraw a players page in place
function ns.RaidReportsRefresh()
  if not (win and win:IsShown() and sel.pl) then return end
  model = buildModel()
  render(true)
end

function ns.RaidReportsToggle()
  if win and win:IsShown() then win:Hide() else ns.RaidReviewOpen() end
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------
local function finish()
  local p = pending
  if not p then return end
  if InCombatLockdown() then
    p.tries = (p.tries or 0) + 1
    if p.tries < 180 then C_Timer.After(1, finish) end -- up to 3 min (released, run back, combat ends)
    return
  end
  pending = nil
  if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return end
  local ok, g = pcall(gather, p)
  if not ok then ns.print("Fight review couldn't be built: " .. tostring(g)); return end
  local wrong, worked, improve, you = analyse(p, g)
  local tot, dps = 0, 0
  for _, a in ipairs(g.avoid) do tot = tot + a.amount end
  for _, x in ipairs(g.players) do dps = dps + x.dps end
  local rec = { key = p.key, name = p.name, at = p.at, dur = p.dur, kill = p.kill, bossPct = g.bossPct, nd = #g.deaths,
    deaths = g.deaths, players = g.players, wipeAt = g.wipeAt, wipeDead = g.wipeDead, size = #g.players, avoidTotal = tot, raidDps = dps, hidden = g.hidden,
    wrong = wrong, worked = worked, improve = improve, you = you,
    note = (not g.got.dmg) and "The damage meter gave no data for this fight (is it switched on in the game's options?)." or nil }
  for _, x in ipairs(rec.players) do x.guid = nil end -- not needed after the read
  ns.db.raidPulls = ns.db.raidPulls or {}
  table.insert(ns.db.raidPulls, rec)
  while #ns.db.raidPulls > keep() do table.remove(ns.db.raidPulls, 1) end
  if ns.PullLog then -- D-361: pull log, your death line, the wipe card
    local okP, errP = pcall(ns.PullLog.OnPull, rec)
    if not okP then ns.print("pull log error: " .. tostring(errP)) end
  end
  if ns.RaidGuideRefresh then ns.RaidGuideRefresh() end
  if not ns.RaidSet or ns.RaidSet.Get("raidReview") then ns.RaidReviewOpen(#ns.db.raidPulls) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ENCOUNTER_START")
ev:RegisterEvent("ENCOUNTER_END")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event, a1, a2, _, a4, a5)
  if event == "ENCOUNTER_START" then
    local name = plain(a2)
    local b = ns.RaidFindBoss and ns.RaidFindBoss(name)
    local size = plain(a4) or 0
    if b or size >= 10 then
      pending = { key = b and b.key or ("enc" .. tostring(plain(a1))), name = b and b.name or name or "Boss", t0 = GetTime(), at = time(), size = size }
    else
      pending = nil
    end
  elseif event == "ENCOUNTER_END" then
    if not pending then return end
    pending.dur = GetTime() - pending.t0
    pending.kill = plain(a5) == 1
    if pending.dur < 10 and not pending.kill then pending = nil; return end -- a reset in the first seconds
    C_Timer.After(1, finish)
  elseif event == "PLAYER_REGEN_DISABLED" then
    if win and win:IsShown() then win:Hide() end -- never in the way of the next pull
  end
end)
