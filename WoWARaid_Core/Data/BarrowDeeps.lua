-- WoW Assistant: Barrow Deeps raid data (D-236, rewritten D-263, user 2026-12-16: "the description of what needs to happen
-- should be better, the times and what to do ... explain in simple terms", "if im tanking it should adjust my screen to
-- tanking but Im raid leader, I'd like to have a raid leader section").
-- Sources: WHAT a boss does and WHEN = your own combat logs (research H183, VERIFIED-LOCAL: 28 pulls of the 5 open bosses,
-- 14-15 Dec 2026, timings below are medians, ranges in brackets); WHAT TO DO about it = the raid guides (research H167,
-- SECONDARY, launch week). Where the two disagree the logs win (e.g. Amethrax: 2-3 Crystal Breakers per minute, Bitter
-- Cold stacks to 15-29, not "swap at 8-10").
-- Class-free content only; the class module adds its own per-form lines (WoWAssistant.RegisterRaidCues).
-- Fields per boss:
--   key, name, match (lower-case names: target name / ENCOUNTER_START name), encounterID (H183), wing, tanks, shard
--   short   = one line: what this fight is
--   plan    = numbered steps, the whole raid (plain words)
--   roles   = { tank = {..}, healer = {..}, melee = {..}, ranged = {..} } lines for one role
--   lead    = the raid-lead runbook (D-284, user 2026-12-17: "more dummy level, kind of a runbook"; rules in skill
--             wowa-raid-runbook and DESIGN.md section 8). Six blocks, always in this order:
--             win    = one sentence: how the fight is won
--             say    = { lines } a script read aloud before the pull (~30 s, at most 5 lines)
--             check  = { lines } boxes to tick before the pull (at most 6)
--             jobs   = { { who, job } } who = "Tank 1" / "Tank 2" / "Healer 1" / "Healer 2" (names filled from the roster) or a group
--             calls  = { { when, what you see, what you say (6 words or fewer, same words as the timer's call), why } }
--             deaths = { { cause (from your logs), what you say, fix for the next pull } } the top causes, at most 4
--   avoid   = { ["ability name, lower case"] = "what to do instead" } (also used by the fight review)
--   kills   = one line: what kills people (from your logs)
--   pots, targets, unconfirmed: as before (D-236)
--   timers  = fixed from the pull: { spell, name, at = { s, ... } | first, every, upto; who = roles list or nil (= all);
--             sev = "High" (centre text + sound when it lands) | "Medium" | "Low"; say = { all|tank|healer|melee|ranged = text };
--             call = what the raid lead says (shown 5 s early in lead mode); est = true when it moves around (+-2 s or more) }
--   cycle   = a repeating block: { len, start (s from the pull, a guess when min ~= max), min, max, sync = label of the
--             button that says "it started now", events = { timer entries with off = s from the cycle start } }
-- icon = a texture file ID for an event with no spell ID (D-271: Umbral Market's ability tables, SECONDARY, H192).
-- Tank cooldown plan (D-286, user 2026-12-17: "should calculate the most optimal spot to cd, example when debuff up and big
-- hit"): a timer entry with hit = { dmg, school, src } is a big hit on the tank; the core plans the class module's
-- defensives on them (RaidGuide.lua defPlan). Per boss: tankSwap = "hit" (tanks trade every hit: Tank 1 takes hits 1, 3, 5)
-- | "cycle" (they trade at each loop start: Tank 1 before the first loop and on odd loops) | nil (one tank takes them all);
-- tankDebuff = { name, spell, dur, mult } = a hit leaves it on the tank and the same tank's next hit inside dur does mult x.
-- dmg = the average taken by a tank after armour, school = the combat log's spell school (H202, your logs 14-17 Dec 2026).
local ADDON_NAME, ns = ...

local TANK = { "tank" }
local BREAKER = { dmg = 5030, school = "physical", src = "logs" } -- 53 tank hits without Jagged Wounds (H202)
local RIME = { dmg = 2446, school = "frost", src = "logs" }        -- 62 hits (H202)
local PIERCE = { dmg = 3934, school = "physical", src = "logs" }   -- 47 hits (H202)
local PRESS = { dmg = 2392, school = "frost", src = "logs" }       -- 51 hits (H202)
local STRIKE = { dmg = 1700, school = "physical", src = "guides" } -- guides (H167): ~1,700 + ~1,100 every 2 s, 95% less armour

-- D-320: handed to the raid registry (RaidRegistry.lua), first in the journal
ns.RegisterRaid("barrow", {
  testBoss = "amethrax", -- "Test timers", /wraid bd test and moving the fight display use this boss (D-320)
  gameJournal = true,    -- look Barrow Deeps up in the game's journal (its ID and button art; empty on Forever, H196)
  homeTips = { "Chillhowl: press \"Squall now\" (button above the bars, or its key) at the first pull-in." },
  name = "Barrow Deeps",
  size = 10, -- players, for the raid lead's comp check (D-293)
  match = { "barrow deeps", "the barrow deeps" }, -- instance name (GetInstanceInfo, H145)
  sub = "Level 60, weekly reset", -- the journal header line (D-279); the size is in the title, "(10 man)"
  -- boss list groups (D-279: the labels were written into RaidGuide.lua; now any raid brings its own)
  wings = { { key = "open", name = "Open wing", note = "any order" },
    { key = "locked", name = "Vord'anaar Prison", note = "Brooch door", locked = true } },
  status = "timings from your logs 14-15 Dec 2026 (H183); tactics from guides (H167)",
  source = "Your combat logs (tools\\raidlab, H183); talentsforever.com, umbralmarket.com, kami-labs.fr, bytetavern.com, warcrafttavern.com (H167)",
  -- npc = the boss's creature ID for its 3D headshot (D-296): field 6 of the boss GUID in your combat logs 16-17 Dec 2026
  -- (Khalith "Creature-0-6805-3052-39341-259902-..."). In the raid the game hides UnitGUID (H20), so the addon cannot learn it.
  intro = "10 players, 8 bosses. The 5 open bosses can be killed in any order; each drops one Brooch shard. "
    .. "The last 3 are behind the Vord'anaar Prison door (Brooch of the Wardens + Honored with The Watchers). "
    .. "Your kills used 2 tanks, 2 healers, 6 damage dealers (Raid Lab). World buffs drop on entry. Bring Frost and Nature protection potions.",
  brooch = "Shards: one character loots all 5 (bind on pickup) > Corrupted Gemstone > quest \"Secret of the Barrow Deeps\" "
    .. "(Thera Duskwhisper, Watchers camp, Winterspring 52.9, 40.4) > Honored with The Watchers (9,000: trash to Friendly, "
    .. "770 per open boss, Unsullied Owl Statuette 1,500) > Intricate Filigree (200g, Nelanna Keeneye) > reforge the Brooch.",
  shardNames = { "Corrupted Chillhowl Shard", "Corrupted Tangleclaw Shard", "Corrupted Dreadspinner Shard",
    "Corrupted Sorrowful Shard", "Corrupted Amethrax Shard" },
  bosses = {
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "chillhowl", name = "Chillhowl", match = { "chillhowl", "deepscar matriarch" }, encounterID = 3491, npc = 259867, wing = "open", tankSwap = "cycle", -- tanks trade at every pull-in (Bitter Cold)
      needs = { { job = "frostres", why = "Frost resistance (totem / aura) for the Blizzard and Rime Slam (H167)" } },
      tanks = 2, shard = "Corrupted Chillhowl Shard",
      short = "Frost beast. Two tanks. Everyone stands apart all fight and runs far away after every pull-in.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Spread 5 yd all fight. Every 51 s he pulls everyone in: run out of the snow and 20+ yd away before the Smash 10 s later.",
        tank = "Trade after every pull-in (Bitter Cold never falls off). Drag him back to the room edge. Frost Protection Potion.",
        healer = "Spikes: the pull-in + Blizzard, Furious Smash, spike and boulder hits. Keep the tank with high stacks high.",
        melee = "5 yd from other melee, around his back half. After the pull-in run 20+ yd; come back after the Smash.",
        ranged = "5-8 yd apart. Boulder on you: step away from others. After the pull-in run 20+ yd and keep casting." },
      kills = "Your logs: Stalagmite Upheaval (14 deaths in 4 pulls) - players standing close together; then Snowlder Toss and Rime Slam (tanks).",
      plan = {
        "Tank him at the edge of the room, facing away from the raid.",
        "Everyone stands 5 yards from everyone else, all fight. The ice spike (Stalagmite Upheaval) and the boulder (Snowlder Toss) hit the target and everyone within 5 yards of them.",
        "Frigid Squall: every 51 seconds (the first one comes 0:30-0:42) he pulls everyone to him and a Blizzard starts. Walk out of the snow at once.",
        "Furious Smash lands 10 seconds after each pull-in: be more than 20 yards from him by then.",
        "Never stand in snow on the floor (Blizzard, Snowdrift).",
        "Tanks swap when the tank's Bitter Cold stacks get high: they never fall off (your logs: tanks reached 15-29).",
      },
      roles = {
        tank = { "Rime Slam hits you every ~10 s (Frost; Barkskin-style physical defensives don't help). Bitter Cold stacks never fall off.",
          "Agree on the swap before the pull. For example, swap after each Frigid Squall, so each tank takes half the stacks.",
          "After each pull-in, drag him back to the room edge, away from the snow.",
          "Use your Frost Protection Potion and ask for a healer cooldown on your highest stacks." },
        healer = { "Hits are 1,400-3,400. Spikes: the pull-in + Blizzard, Furious Smash, and players hit by spikes / boulders.",
          "Keep the tanks high when their Bitter Cold stacks are high.",
          "Stand apart from other players like everyone else." },
        melee = { "Keep 5 yards from other melee: spread around his back half.",
          "On the pull-in: run out of the Blizzard and get 20+ yards away before Furious Smash (10 s).",
          "Come back only after the Smash." },
        ranged = { "Spread 5-8 yards apart; never stack.",
          "When a boulder targets you, step away from others.",
          "After the pull-in, run 20+ yards away; you can keep casting from there." },
      },
      lead = {
        win = "Spread out, run away after every pull-in, swap tanks. That's the whole fight.",
        say = { "Chillhowl. Three rules.", "One: stand 5 yards from everyone, the whole fight.",
          "Two: every 51 seconds he pulls us all in and drops snow. Run out of the snow and keep going, 20 yards away. He smashes 10 seconds later.",
          "Three: tanks swap after every pull-in.", "That's it. Spread out now." },
        check = { "Both tanks know who starts and that they swap after every pull-in", "Everyone spread out, nobody touching",
          "Frost Protection Potion in bags, Frost resistance aura or totem on", "One healer on the tanks, one on the raid",
          "You know where the \"Squall now\" button is: press it on the first pull-in and every timer lines up" },
        jobs = { { "Tank 1", "starts on the boss, keeps him at the room edge facing away" }, { "Tank 2", "taunts after every pull-in" },
          { "Healer 1", "heals the tanks, big cooldown on high Bitter Cold stacks" }, { "Healer 2", "heals the raid, cooldown on the pull-in" } },
        calls = {
          { "Whole fight", "people bunched up", "Spread, 5 yards", "spikes and boulders hit everyone near the target" },
          { "0:25, then 10 s before each pull-in", "the timer bar", "Pull-in soon, get ready", "so nobody is caught in the middle" },
          { "Pull-in (~0:36, then every 51 s)", "everyone yanked to the boss, snow on the floor", "Out of snow, run far", "the Blizzard ticks and the Smash comes next" },
          { "5 s after the pull-in", "the timer bar", "Smash, be far", "Furious Smash hits everyone within 20 yards" },
          { "After the Smash", "the raid out at 20 yards", "Back in", "melee can hit again" },
          { "Right after the pull-in", "Tank 2 taunt", "Taunted", "the tank says it: Bitter Cold never falls off, so the tanks share it" } },
        deaths = {
          { "Stalagmite Upheaval (14 deaths in 4 pulls)", "Spikes are killing us: wider spread", "put raid markers in a circle and give everyone a spot" },
          { "Snowlder Toss", "Boulder target, step away from people", "same spots, and the target moves out" },
          { "Rime Slam on a tank", "Tank died to stacks: swap earlier", "swap at every pull-in, no exceptions; healer cooldown on the high stack" },
          { "Furious Smash", "Not far enough after the pull-in", "pick a run-out spot before the pull" } },
      },
      avoid = {
        ["stalagmite upheaval"] = "Stand 5 yards from everyone: the spike hits the target and everyone within 5 yards.",
        ["snowlder toss"] = "When a boulder is thrown at someone, nobody else stands within 5 yards of them.",
        ["furious smash"] = "After the pull-in, be more than 20 yards away 10 s later.",
        ["blizzard"] = "Walk out of the snowstorm the moment it is under you.",
        ["snowdrift"] = "Never stand in the snow patches on the floor.",
      },
      pots = { { 13456, "Greater Frost Protection Potion (all Frost damage)" } },
      targets = { "Chillhowl" },
      -- before the first Squall (fixed from the pull, your logs)
      timers = {
        { spell = 1302623, name = "Rime Slam", who = TANK, hit = RIME, at = { 8.2, 18.2, 28.2 }, sev = "Low", say = { tank = "Rime Slam on you (+Bitter Cold)" } },
        { spell = 1302987, name = "Stalagmite Upheaval", at = { 11.4, 21.4 }, sev = "Medium", est = true, say = { all = "Ice spike: stay 5 yd apart" } },
        { spell = 1302770, name = "Snowlder Toss", at = { 15.5 }, sev = "Medium", say = { all = "Boulder: step away from its target" } },
      },
      cycle = {
        len = 51.0, start = 35.8, min = 30.6, max = 42.4, sync = "Squall now",
        syncTip = "Press when Chillhowl pulls everyone in (Frigid Squall). Every later timer then lines up to the second.",
        events = {
          { off = 0, spell = 1302882, name = "Frigid Squall", sev = "High", say = { all = "PULL-IN: get out of the snow, run 20+ yd" },
            call = "Out of snow, run far" },
          { off = 10, spell = 1304936, name = "Furious Smash", sev = "High", say = { all = "SMASH: be 20+ yd away" }, call = "Smash, be far" },
          { off = 12.5, spell = 1302623, name = "Rime Slam", who = TANK, hit = RIME, sev = "Low", say = { tank = "Rime Slam on you" } },
          { off = 22.5, spell = 1302623, name = "Rime Slam", who = TANK, hit = RIME, sev = "Low", say = { tank = "Rime Slam on you" } },
          { off = 33, spell = 1302623, name = "Rime Slam", who = TANK, hit = RIME, sev = "Low", say = { tank = "Rime Slam on you" } },
          { off = 43, spell = 1302623, name = "Rime Slam", who = TANK, hit = RIME, sev = "Low", est = true, say = { tank = "Rime Slam on you" } },
          { off = 18, spell = 1302770, name = "Snowlder Toss", sev = "Medium", say = { all = "Boulder: step away from its target" } },
          { off = 43, spell = 1302770, name = "Snowlder Toss", sev = "Medium", est = true, say = { all = "Boulder: step away from its target" } },
          { off = 46, spell = 1302882, name = "Squall in 5", sev = "Medium", lead = true, call = "Pull-in soon, get ready" },
        },
      },
      note = "Measured: Rime Slam every ~10 s, paused around each pull-in; Squall exactly every 51 s; Smash 10 s after it.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "tangleclaw", name = "Elder Tangleclaw", match = { "elder tangleclaw", "tangleclaw" }, encounterID = 3486, npc = 259904, wing = "open",
      marks = { { 30, "totems" } }, -- health marks on the boss bar (D-270): from the plan text below
      tanks = 1, shard = "Corrupted Tangleclaw Shard",
      short = "Shaman boss with totems. One tank. Kill every totem fast, stand apart for Chain Lightning, save cooldowns for the 30% phase.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Kill every totem as it lands: Fire, Wind, Water, Earth. Stand 12 yd apart (Chain Lightning). At 30% all four totems come back: cooldowns then.",
        tank = "Hold him still. Pick up the Rumblers when the Earth Totem lands. Defensive while the Wind Totem stands.",
        healer = "Chain Lightning and Flame Nova hit the raid. A player in a water bubble needs heals until freed. Big cooldown at 30%.",
        melee = "Swap to each totem as it lands, then break water bubbles, healer first. 12 yd apart around the boss.",
        ranged = "12 yd apart. Kill totems as they land, Fire first. Free a bubbled healer first." },
      kills = "Your logs: Raging Rumbler swings (7), Chain Lightning (4); Flame Nova did the most totem damage.",
      plan = {
        "He drops 2 random totems about every 45 s (first pair at ~0:14). Kill them before the boss: Fire > Wind > Water > Earth.",
        "Fire Totem: Flame Nova hits the raid and grows 20% every pulse while it lives - kill it first.",
        "Wind Totem: makes his swings faster every hit - tank uses a defensive while it lives.",
        "Water Totem: traps a player in a bubble (Crushing Waters) - break it, healer first.",
        "Earth Totem: brings Rumblers - the tank picks them up; they die with the totem.",
        "Chain Lightning every ~15 s, cast twice 3 s apart (3 s cast): everyone 12 yards apart so it can't jump (your logs, 3 pulls: it jumped to players up to 12 yards away; guides said 5).",
        "At ~30% health (about 2:20-2:30 in your kills) all four totems come back at once: save cooldowns and potions for it.",
      },
      roles = {
        tank = { "One tank. Pick up the Rumblers when the Earth Totem lands.", "Defensive while the Wind Totem stands (his swings speed up each hit).",
          "Keep him still so melee can reach the totems." },
        healer = { "Chain Lightning ~2,200 each jump; Flame Nova grows each pulse while the Fire Totem lives.",
          "A bubbled player keeps taking damage until freed - call for help.", "Save your big cooldown for the ~30% phase." },
        melee = { "Swap to each totem as it lands (single-target: area damage barely hurts them), then break bubbles.",
          "Spread around the boss: 12 yards from other melee for Chain Lightning." },
        ranged = { "Spread 12 yards; kill totems as they land, Fire first.", "Free a bubbled healer first." },
      },
      lead = {
        win = "Kill every totem the moment it lands, Fire first, and save cooldowns for 30%.",
        say = { "Elder Tangleclaw. Three rules.",
          "One: two totems land about every 45 seconds. Leave the boss and kill them: Fire, then Wind, then Water, then Earth.",
          "Two: stand 12 yards apart, so Chain Lightning can't jump. Melee, spread around the boss.",
          "Three: at 30% all four totems come back at once. That's when we use cooldowns and potions.",
          "Melee break water bubbles, healer first. Spread out now." },
        check = { "The tank knows to pick up the Rumblers when the Earth Totem lands", "Melee know they break water bubbles, healer first",
          "Everyone spread 12 yards apart", "Nature and Fire Protection Potions in bags", "Everyone keeps a cooldown and a potion for 30%" },
        jobs = { { "Tank 1", "holds the boss still and picks up the Rumblers" }, { "Melee", "kill totems in order, then break bubbles" },
          { "Ranged", "kill totems in order, Fire first" }, { "Healer 1", "heals the player in the water bubble" },
          { "Healer 2", "heals the raid through Chain Lightning and Flame Nova" } },
        calls = {
          { "0:14, 1:00, 1:44", "two totems land", "Totems - Fire first", "Flame Nova grows every pulse while the Fire Totem lives" },
          { "Every ~15 s", "lightning jumping between people", "Spread, 12 yards", "Chain Lightning jumps to anyone within 12 yards" },
          { "Any time", "a player in a water bubble", "Break <name> out", "the bubble keeps hurting them until it breaks" },
          { "While the Wind Totem stands", "the boss swinging faster", "Tank, defensive", "every hit makes his swings faster" },
          { "~30% (about 2:20)", "all four totems at once", "All four totems - cooldowns now", "most of the raid damage comes here" } },
        deaths = {
          { "Raging Rumbler swings (7 deaths)", "Tank, grab the Rumblers", "the tank picks them up the moment the Earth Totem lands; they die with the totem" },
          { "Chain Lightning (4 deaths)", "Spread, 12 yards", "give everyone a spot 12 yards apart; melee on different sides of the boss" },
          { "Flame Nova (the most totem damage)", "Totems - Fire first", "everyone switches to the Fire Totem the moment it lands" } },
      },
      avoid = {
        ["chain lightning"] = "Stand 12+ yards apart so the lightning cannot jump.",
        ["flame nova"] = "Kill the Fire Totem first: each pulse hits 20% harder while it lives.",
        ["crushing waters"] = "Break the water bubble fast, healer first.",
      },
      pots = { { 13458, "Greater Nature Protection Potion (Chain Lightning, bubble)" }, { 13457, "Greater Fire Protection Potion (30% phase)" } },
      targets = { "Fire Totem", "Wind Totem", "Water Totem", "Earth Totem", "Elder Tangleclaw" },
      timers = {
        { spell = 1302131, name = "Chain Lightning", first = 6.0, every = 14.6, upto = 330, sev = "Medium", est = true, say = { all = "Chain Lightning x2 (3 s apart): 12 yd apart" } },
        { spell = 1298801, name = "Totems", at = { 13.9, 59.6, 104.2 }, sev = "High", say = { all = "2 TOTEMS: kill them (Fire first)" }, call = "Totems - Fire first" },
      },
      note = "Measured in 2 pulls: totems at 0:14, 1:00, 1:44, then the 30% phase (2:23-2:30) and about every 60 s after. Which totems come is random.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "khalith", name = "Khalith the Dreadspinner", npc = 259902, match = { "khalith the dreadspinner", "khalith", "broodweaver arrax" },
      healthUnits = { "Broodweaver Arrax" }, -- D-320: the fight review counts its health as the boss's too (RaidReview.lua)
      needs = { { job = "poison", why = "cure the Ruinous Blight poison right after each Blight (H167)", min = 2 } },
      encounterID = 3489, wing = "open", tanks = 1, shard = "Corrupted Dreadspinner Shard",
      short = "Two spiders, two health bars: they must die together. If Khalith dies first, Arrax goes berserk. Tank Arrax, kite Khalith, heal through poison waves.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Two health bars: both die together. Damage on Arrax. From 20% down nobody hits Khalith while it is lower than Arrax (Arrax berserks if Khalith dies first).",
        tank = "Hold Arrax still, back to the room. Defensive on every Dreadful Pierce. Never pick up Khalith.",
        healer = "Raid full before Ruinous Blight (0:20, then every ~26 s), cure poison right after. One healer on the tank. Watch whoever Khalith chases.",
        melee = "Damage on Arrax. Chased by Khalith: run a circle on clean floor near Arrax, not through the raid.",
        ranged = "Damage on Arrax, slow Khalith. Chased: kite it near Arrax. Break webbed players out." },
      kills = "Your logs (13 pulls, last hit): Arrax's melee (51 deaths), Ruinous Blight (48), Dreadful Pierce on the tank (13); 17 Dec: one wipe to Arrax's Berserk after Khalith died first.",
      plan = {
        "Clear the Fungal mobs around the room first.",
        "One tank holds Broodweaver Arrax still. Khalith is never tanked: it chases (Fixates) one player for 21 s, then picks another. If the chased player dies, it picks a new one at once and the 21 s clock restarts (so the bar is a window after 0:42).",
        "Whoever Khalith chases runs it in circles near Arrax on clean floor, so cleave hits both. Keep a slow on Khalith.",
        "Two health bars, not one (your logs, 13 pulls: for example Arrax 52% while Khalith was at 82%). They must die together: on 17 Dec Khalith died with Arrax at 14%, Arrax went Berserk 9 s later and the raid wiped. In your kill both died within 2 s.",
        "Damage on Arrax; Khalith takes cleave while it is kited next to him. From 20% down, nobody hits Khalith while it is lower than Arrax.",
        "Ruinous Blight every ~26 s (first at 0:20): poison on everyone. Healers top up before it, cure the poison after.",
        "Dreadful Pierce every ~15 s (2 s cast): big hit on the tank - tank defensive + healer focus each time.",
        "Webs (Coiled Gallows): break webbed players out at once.",
      },
      roles = {
        tank = { "Hold Arrax still, back to the room.", "Dreadful Pierce (2 s cast, every ~15 s): a defensive on each one (your logs: ~3,900 average after armor; guides: up to ~9,400 before armor).",
          "Never pick up Khalith." },
        healer = { "Ruinous Blight at 0:20 then every ~26 s: raid full before it, cure poison right after.",
          "One healer stays on the tank for Dreadful Pierce.", "Watch the player Khalith is chasing." },
        melee = { "Damage on Arrax. From 20% down, stop hitting Khalith while it is lower than Arrax.", "If Khalith chases you, run on clean floor in a circle near Arrax; don't run through the raid." },
        ranged = { "Damage on Arrax; slow Khalith when you can. From 20% down, never hit Khalith while it is lower than Arrax.", "If chased, kite it near Arrax; break webbed players out." },
      },
      lead = {
        win = "Kill both spiders together (never Khalith first), with Khalith kited next to Arrax and poison cured after every Blight.",
        say = { "Khalith. Two spiders, two health bars, and they die together: if Khalith dies first, Arrax goes berserk and we wipe.",
          "Damage on the big one, Arrax. From 20%, nobody hits Khalith while it is lower than Arrax. I'll call it.",
          "The small one, Khalith, chases one player for 21 seconds. If it's you, run it in circles next to Arrax, never through the raid.",
          "Every 26 seconds poison hits everyone. Healers top up before it, curers cleanse right after. Tank: a defensive on every Pierce.",
          "Fungal mobs dead? Then we pull." },
        check = { "The Fungal mobs around the room are dead", "Curers named (your logs: Mr - Cure Poison, Haveadeath - Cleanse)",
          "Everyone knows: both spiders die together, never Khalith first",
          "Everyone knows: if Khalith chases you, run it next to Arrax on clean floor", "Slows ready for Khalith",
          "Nature Protection Potions in bags" },
        jobs = { { "Tank 1", "holds Arrax still, a defensive on every Pierce" }, { "Healer 1", "stays on the tank all fight" },
          { "Healer 2", "raid full before each Blight" }, { "Curers", "cure poison right after each Blight" },
          { "Ranged", "slow Khalith, break webbed players out" } },
        calls = {
          { "0:15, then every 26 s", "the timer bar", "Blight in 3 - top up", "the poison hits everyone; full health survives it" },
          { "Right after Blight", "poison on the raid", "Cure poison", "it keeps ticking until cured" },
          { "Every ~15 s", "Arrax casting Dreadful Pierce", "Tank, defensive", "a big hit on the tank" },
          { "Every 21 s", "Khalith chasing someone new", "<name>, kite near Arrax", "cleave then hits both spiders" },
          { "Any time", "a player wrapped in web", "Break <name> out", "webbed players are stuck" },
          { "Either spider under 20%", "Khalith's health lower than Arrax's", "Off Khalith, all on Arrax", "if Khalith dies first, Arrax goes berserk" },
          { "4:29 (Berserk seen once, 4:34)", "the timer bar", "Both spiders down together", "Arrax went berserk 9 s after Khalith died and the raid wiped" } },
        deaths = {
          { "Arrax's melee (51 deaths in 13 pulls)", "Heal the tank", "Healer 1 never leaves the tank; nobody but the tank stands in front of Arrax" },
          { "Ruinous Blight (48)", "Blight in 3 - top up", "raid full by 0:15 and every 26 s after; cure right after" },
          { "Dreadful Pierce on the tank (13)", "Tank, defensive", "the tank plans a defensive for every cast; Healer 1 heals ahead of it" },
          { "Arrax's Berserk after Khalith died first (wipe at 14%, 17 Dec)", "Off Khalith, all on Arrax", "from 20% down, keep Khalith at or above Arrax so both die together" } },
      },
      avoid = {
        ["ruinous blight"] = "Can't be dodged: be at full health before it and get cured after.",
        ["dreadful pierce"] = "Tank only: defensive on each cast.",
      },
      pots = { { 13458, "Greater Nature Protection Potion (Ruinous Blight)" } },
      targets = { "Broodweaver Arrax", "Khalith" },
      timers = {
        { spell = 1292327, name = "Dreadful Pierce", who = TANK, hit = PIERCE, first = 10.7, every = 14.6, upto = 330, sure = 70, jit = 1.8, sev = "High", est = true,
          say = { tank = "PIERCE: defensive now" } },
        { spell = 1292328, name = "Ruinous Blight", first = 20.4, every = 25.5, upto = 330, sev = "High",
          say = { all = "Poison wave on everyone", healer = "BLIGHT: raid full, then cure poison" }, call = "Blight in 3 - top up" },
        { spell = 1308207, name = "Khalith picks a new target", first = 21.0, every = 21.0, upto = 330, sure = 42, jit = 4, sev = "Low",
          say = { all = "Khalith chases someone new: kite it near Arrax" } },
        { spell = 26662, name = "Arrax Berserk", at = { 273.8 }, sev = "High", est = true,
          say = { all = "Both spiders down together (Arrax berserks)" }, call = "Both spiders down together" },
      },
      note = "Measured in 13 pulls: Blight 0:20 then every 25.5 s; Pierce 0:11 then every 13-17 s; Fixate every 21 s. Arrax's Berserk (26662) seen once, at 4:34, 9 s after Khalith died (17 Dec): it may follow Khalith's death or be a timer; either way both must die together before then. Re-checked 2026-12-16 (D-267): Pierce and the Well's Press / Flood drift a few seconds each cast, so their bars turn into windows (+-N s) later in the fight.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "well", name = "Well of Sorrow", match = { "well of sorrow", "the well of sorrow" }, encounterID = 3483, npc = 259866, wing = "open",
      marks = { { 30, "burn" } },
      enrage = 240, -- D-322 (audit R1): Berserk is not on every pull; enrageSeen makes every screen say so
      enrageSeen = "3 of 5 pulls; your 4:33 kill had none", -- D-332: Data\RaidLab.lua enrage replaces this when present
      tanks = 1, shard = "Corrupted Sorrowful Shard",
      short = "Damage race: Berserk came at 4:01 in 3 of the 5 pulls that lasted that long, all wipes (your 4:33 kill had none). Players with Power Overwhelming hurt everyone near them; tanks catch the Tears.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Damage race: Berserk can come at 4:00. Power Overwhelming on you: big damage, but stay 8 yd from others. Tanks catch the Tears.",
        tank = "Main tank takes Hydraulic Press. Tank 2 picks up every Corrupted Tear (0:30, then every 40 s) before it reaches a healer; kill them apart. Stay in melee range.",
        healer = "Raid full before Merciless Flood (every ~28 s). Players next to a Power Overwhelming carrier take damage. Call for a pool when stacks get high.",
        melee = "Power Overwhelming = damage window, step 8 yd away. Clear stacks in a green pool when told; below 30% don't.",
        ranged = "Stay 8 yd from any carrier; move off when it's you. Full damage from the pull." },
      kills = "Your logs: Power Overwhelming (900k damage, the most), Merciless Flood (12 deaths), Corrupted Tears' melee (8); Berserk at 4:01 in 3 wipes (Raid Lab, 9 pulls by 22 Dec; the 4:33 kill had none).",
      plan = {
        "Berserk at 4:01 in 3 of the 5 pulls that lasted that long (all wipes); your kill took 4:33 with no Berserk, so it may not be a fixed timer. Plan to kill before 4:00: push damage from the first second.",
        "Power Overwhelming every 30 s (first at 0:14) on a few players: it hurts everyone within 8 yards of them every 3 s, but gives free spells and haste. Carriers step away from the group.",
        "Clear high stacks by standing in a green pool left by a dead Corrupted Tear (one player per pool).",
        "Corrupted Tears every 40 s (3 at a time, first at 0:30) run at the healers: the tanks pick them up and kill them apart.",
        "Merciless Flood every ~28 s (first at 0:24, 2 s cast): whole raid damage - be topped up.",
        "Below 30%: stop clearing stacks, all-out damage.",
        "Someone must always stand in melee range, or Violent Swell hits the raid.",
      },
      roles = {
        tank = { "Hydraulic Press on you every ~18 s (Frost, ~2,400).", "Second tank: pick up every Corrupted Tear (0:30 then every 40 s) before it reaches a healer; kill them apart so pools don't overlap.",
          "Stay in melee range at all times (Violent Swell)." },
        healer = { "Merciless Flood every ~28 s: raid full before it.", "Players next to a Power Overwhelming carrier take damage every 3 s.",
          "Call for a pool when someone's stacks get high." },
        melee = { "Power Overwhelming on you = free abilities + haste: big damage window, but step 8 yd away from others.",
          "Clear stacks in a green pool when told; below 30% don't." },
        ranged = { "Stay 8 yd from any carrier; move off when it's you.", "Full damage from the pull: Berserk can come at 4:00." },
      },
      lead = {
        win = "Kill it before 4:00 (Berserk came then in 3 of 5 pulls that lasted that long). Carriers step out, Tank 2 grabs the Tears.",
        say = { "Well of Sorrow. It's a race: it can go Berserk at 4:00, so full damage from the pull.",
          "Every 30 seconds some players get Power Overwhelming. If it's you, walk 8 yards out of the group: it hurts people near you.",
          "Every 40 seconds three Tears run at the healers. Tank 2 grabs them.",
          "Someone always stays in melee range. Below 30%, just burn.", "Potions and cooldowns at the pull. Go." },
        check = { "Tank 1 on the Well, Tank 2 on the Tears", "Everyone knows: carriers walk 8 yards out",
          "Pools: one player per green pool", "Damage potions and cooldowns ready for the pull", "Frost Protection Potions in bags" },
        jobs = { { "Tank 1", "holds the Well, stays in melee range" }, { "Tank 2", "grabs every 3 Tears, kills them apart" },
          { "Healer 1", "heals the tanks" }, { "Healer 2", "raid full before each Flood, watches carriers" } },
        calls = {
          { "0:11, then every 30 s", "players getting Power Overwhelming", "Carriers out", "it hurts everyone within 8 yards of them" },
          { "0:30, then every 40 s", "three Tears appear", "Tears - tanks grab them", "they run at the healers" },
          { "Every ~28 s", "the timer bar", "Flood, top up", "whole-raid damage" },
          { "Stacks get high", "a green pool from a dead Tear", "<name>, take the pool", "one player per pool clears stacks" },
          { "30% health", "the mark on the boss bar", "Stop clearing, burn", "no time left for pools" },
          { "3:55", "the timer bar", "Enrage in 5 - everything now", "all 3 pulls that reached Berserk (4:01) wiped" } },
        deaths = {
          { "Power Overwhelming (the most damage)", "Carriers out", "carriers walk out the moment they get it; nobody follows them" },
          { "Merciless Flood (12 deaths)", "Flood, top up", "Healer 2 has the raid full by each Flood bar" },
          { "Corrupted Tears' melee (8)", "Tears - tanks grab them", "Tank 2 waits by the healers at 0:30 and every 40 s" },
          { "Berserk at 4:01 (3 wipes)", "More damage, everyone", "potions and cooldowns at the pull; stop clearing stacks below 30%" } },
      },
      avoid = {
        ["power overwhelming"] = "If you carry it, step 8 yards away from everyone; if someone near you carries it, move away.",
        ["violent swell"] = "Someone must always stand in melee range of the Well.",
        ["hydraulic press"] = "Tank only.",
      },
      pots = { { 13456, "Greater Frost Protection Potion (all Frost damage)" } },
      targets = { "Corrupted Tear", "Well of Sorrow" },
      timers = {
        { spell = 1311134, name = "Power Overwhelming", first = 10.9, every = 30.4, upto = 240, sev = "High",
          say = { all = "POWER OVERWHELMING: carriers step 8 yards out" }, call = "Carriers out" },
        { spell = 1293599, name = "Hydraulic Press", who = TANK, hit = PRESS, first = 18.1, every = 18.3, upto = 240, sure = 55, jit = 1.8, sev = "Medium", est = true, say = { tank = "Hydraulic Press on you" } },
        { spell = 1293569, name = "Merciless Flood", first = 24.2, every = 28.0, upto = 240, sure = 50, jit = 3.6, sev = "Medium", est = true,
          say = { all = "Raid damage", healer = "FLOOD: raid full" }, call = "Flood, top up" },
        { spell = 1293400, name = "Corrupted Tears (3)", first = 30.4, every = 40.2, upto = 240, sev = "High",
          say = { all = "Tears coming at healers", tank = "TEARS: pick them up" }, call = "Tears - tanks grab them" },
        { spell = 1335469, name = "ENRAGE", at = { 240.7 }, sev = "High", say = { all = "Enrage" }, call = "Enrage in 5 - everything now" },
      },
      note = "Measured in 6 pulls (Raid Lab): Power Overwhelming exactly every 30.4 s; Tears every 40.2 s; Flood 23-32 s apart (28 s median, 9 pulls by 22 Dec); Berserk at 4:01 in 3 of the 5 pulls that lasted that long by 22 Dec (9 pulls), all wipes; none in the 4:33 kill (why is not known: a hotfix or a condition).",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "amethrax", name = "Amethrax", match = { "amethrax" }, encounterID = 3484, npc = 259907, wing = "open", tanks = 2, shard = "Corrupted Amethrax Shard",
      tankSwap = "hit", -- H202: a Breaker with Jagged Wounds up took 6,214 on average (18 hits) against 5,030 without (53): x1.24
      tankDebuff = { name = "Jagged Wounds", spell = 1303673, dur = 20, mult = 1.24 },
      short = "Crystal giant on a 61-second loop. Two tanks trade Crystal Breakers; healers carry the raid through Geode Pulses.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "61 s loop. Two tanks trade Crystal Breakers; raid full before each Geode Pulse. Nobody in front of him.",
        tank = "Breakers at 0:40, 0:50 and 1:00 of each loop: the other tank taunts after each. Defensive on every Breaker. Back to a wall.",
        healer = "Raid full before each Geode Pulse (twice a loop). Big heals on the tank right after each Breaker.",
        melee = "Always behind him (Breaker cone). Healthstone or potion after a Geode Pulse if low.",
        ranged = "Full damage, spread out a little. Walk away from the big crystal." },
      kills = "Your logs (Strategy Lab, 18 pulls, 3 kills, by 22 Dec): his melee (49 deaths, only 6 of them tanks; a quarter of his melee hit non-tanks), Geode Pulse (45) and Crystal Breaker (41).",
      plan = {
        "Every 61 s the same loop: 2 Geode Pulses (raid damage + 5 s damage over time) > big crystal (Amethyst Attunement) > 2-3 Crystal Breakers on the tank > Amethyst Expulsion > again.",
        "Crystal Breaker (at 0:40, 0:50, 1:00 of each loop): a huge hit + knockback on the tank in front. Tanks swap after every Breaker: the one who just took it must not take the next.",
        "The tank keeps their back to a wall (knockback). Nobody else ever stands in front of him.",
        "Healers: raid to full before each Geode Pulse (0:06 and 0:18, then ~9 s and ~21 s after each Expulsion).",
        "Walk away from the big crystal when it appears (Unstable Amethyst, from the guides).",
        "Push damage: your kill took 3:30; long fights mean more loops and more tank deaths.",
      },
      roles = {
        tank = { "Breakers come at 0:40, 0:50 and 1:00 of every 61 s loop (bars). After each one, the other tank taunts.",
          "Defensive for every Breaker you take: they hit ~6,300 (up to 7,800) and the boss's melee keeps hitting after.",
          "Back to a wall so the knockback can't throw you." },
        healer = { "Geode Pulse twice per loop: the raid must be full before each (bars).",
          "Big heals on the tank right after each Breaker: your logs show tanks dying to his melee just after one." },
        melee = { "Always behind him: the Breaker cone hits anyone in front.", "Use healthstones / potions after Geode Pulses if low." },
        ranged = { "Full damage; spread out a little.", "Walk away from the big crystal." },
      },
      lead = {
        win = "The same 61-second loop: healers top up before every Pulse, tanks swap after every Crystal Breaker.",
        say = { "Amethrax. The same 61-second loop, over and over.", "Twice per loop a Geode Pulse hits everyone. Healers, top up before it.",
          "Then he hits the front tank with Crystal Breakers, 10 seconds apart. Tanks swap after every one. Everyone else stays behind him.",
          "When the big crystal appears, walk away from it.", "Tank 1, back to a wall. Go." },
        check = { "Tank order: Tank 1 takes Breaker 1, Tank 2 Breaker 2, and so on", "Tank 1's back to a wall",
          "Everyone else behind the boss", "One healer on the tanks, one on the raid", "Flask of Chromatic Resistance and healthstones" },
        jobs = { { "Tank 1", "odd Breakers, back to the wall" }, { "Tank 2", "even Breakers, taunts right after each one lands" },
          { "Healer 1", "big heals on the tank right after each Breaker" }, { "Healer 2", "raid full before each Geode Pulse" } },
        calls = {
          { "0:06 and 0:18, then 9 s and 21 s into each loop", "the timer bar", "Pulse - top up", "raid damage plus 5 s of damage over time" },
          { "0:30, then 30 s into each loop", "the big crystal appear", "Away from the crystal", "the guides say it hurts anyone near it" },
          { "0:40, 0:50, 1:00 of each loop", "the tank hit and knocked back", "Breaker - swap", "the tank who took it must not take the next" } },
        deaths = {
          { "His melee (44 deaths, only 6 of them tanks)", "Only the tank in front", "38 were not tanks, so it is not only a tank problem: a quarter of his melee hit non-tanks; everyone but the tank behind him" },
          { "Geode Pulse (40)", "Pulse - top up", "Healer 2 tops up at the bar, not after the hit; healthstones after" },
          { "Crystal Breaker (39)", "Only the tank in front", "the same tank took two in a row, or someone stood in front: check the swap order, everyone behind" } },
      },
      avoid = {
        ["crystal breaker"] = "Only the tank in front; everyone else behind the boss. Tanks swap after each one.",
        ["geode pulse"] = "Can't be dodged: be full before it.",
        ["unstable amethyst"] = "Walk away from the big crystal.",
      },
      pots = { { 13513, "Flask of Chromatic Resistance (Arcane pulses)" } },
      targets = { "Amethrax" },
      timers = { -- the first loop (measured)
        { spell = 1305867, name = "Geode Pulse", at = { 5.8, 18.0 }, sev = "Medium", say = { all = "Pulse: raid damage", healer = "PULSE: raid full" }, call = "Pulse - top up" },
        { spell = 1304518, name = "Big crystal", at = { 30.3 }, sev = "Medium", say = { all = "Crystal: walk away from it" }, call = "Away from the crystal" },
        { spell = 1322304, name = "Crystal Breaker", hit = BREAKER, at = { 40.1, 49.8, 59.5 }, sev = "High", say = { all = "Breaker on the tank: stay behind", tank = "BREAKER: swap after it" },
          call = "Breaker - swap" },
      },
      cycle = {
        len = 60.7, start = 60.6, min = 60.4, max = 61.1,
        events = {
          { off = 0, spell = 1305127, name = "Amethyst Expulsion", sev = "Low", say = { all = "New loop" } },
          { off = 9, spell = 1305867, name = "Geode Pulse", sev = "Medium", say = { all = "Pulse: raid damage", healer = "PULSE: raid full" }, call = "Pulse - top up" },
          { off = 21.5, spell = 1305867, name = "Geode Pulse", sev = "Medium", say = { all = "Pulse: raid damage", healer = "PULSE: raid full" }, call = "Pulse - top up" },
          { off = 30.3, spell = 1304518, name = "Big crystal", sev = "Medium", say = { all = "Crystal: walk away from it" }, call = "Away from the crystal" },
          { off = 40.1, spell = 1322304, name = "Crystal Breaker", hit = BREAKER, sev = "High", say = { all = "Breaker on the tank: stay behind", tank = "BREAKER: swap after it" }, call = "Breaker - swap" },
          { off = 49.8, spell = 1322304, name = "Crystal Breaker", hit = BREAKER, sev = "High", say = { all = "Breaker on the tank: stay behind", tank = "BREAKER: swap after it" }, call = "Breaker - swap" },
          { off = 59.5, spell = 1322304, name = "Crystal Breaker (sometimes)", hit = BREAKER, sev = "High", est = true, say = { all = "Breaker on the tank: stay behind", tank = "BREAKER: swap after it" } },
        },
      },
      note = "Measured in 11 pulls: the loop is 60.7 s; Breakers at +40 / +50 / +60 (the third in about 2 of 3 loops). Jagged Wounds shows in your logs (H202: 20 s, 2 stacks, the next Breaker +24%); Unstable Amethyst damage did not.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "songwood", name = "Del'lynar Songwood", match = { "del'lynar songwood", "songwood" }, wing = "locked", tanks = 1, timerSrc = "guide", -- D-333 (audit R9): timers from another guild's kill: text only until your logs have this boss
      marks = { { 10, "Time Stop" } },
      short = "Arcane caster with 4 untouchable images. Two soak groups take turns catching his Arcane Orb; stay 8 yd from the images; at 10% he stuns everyone 12 s, then it ends.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Two soak groups take turns on his Arcane Orb. Stay 8 yd from his images. At 10% he stuns everyone 12 s, then it ends.",
        tank = "Hold him still; cooldown for each orb that ends on you. Leave the 10 yd circle when he teleports.",
        healer = "Heal the soak group after each orb. Top the raid before 10%: Time Stop stuns healers too.",
        melee = "Max melee range, 8 yd from every image. Soak only with your group, never with Arcane Vulnerability on. Teleport: out of every 10 yd circle.",
        ranged = "Half circle behind the orb path, 8 yd from images. Rune on you: walk 5+ yd from everyone for 12 s. Soak only your group's orb." },
      kills = "Killed since 15 Dec (world first Eternal, 4:02). Most deaths in kills: Runic Tempest, then Arcane Orb and his teleport blast (H187).",
      plan = {
        "4 Arcane Images stand around him the whole fight. You can't hurt them - don't try. Stay 8+ yards from every image (Arcane Cascade hits ~1,250 every 2 s near them).",
        "Arcane Orb (~0:20, 0:40, then every 30 s): it flies at his target. Every player it touches takes ~780 and uses up 1 of its 4 charges; charges left over hit the whole raid. So a soak group of 3-4 stands in its path.",
        "Two soak groups (A and B) take turns: an orb leaves you with Arcane Vulnerability for 30 s (the next orb hits you 6x harder) - never soak twice in a row.",
        "Runic Tempest (~once a minute): a rune on one player hurts everyone within 5 yd for 12 s. That player walks out alone right away. This is the top killer in kills.",
        "Inexorable Advance (~once a minute, first ~0:40): he teleports; ~2,800 to everyone within 10 yd of him or any image, and it leaves pools (Overflowing Mana). Run to the far side, then move back together.",
        "Below 10% health: Time Stop stuns the whole raid 12 s, then he opens a portal and the fight ends (nothing has come through it in any kill). Top everyone up before 10%.",
      },
      roles = {
        tank = { "One tank is enough: hold him still, cooldown for each orb that ends on you (~7,000 per orb pair).",
          "Or two tanks who trade after each orb, each with a soak group.", "Leave the 10 yd circle when he teleports." },
        healer = { "Arcane Orb is ~42% of the damage: heal the soak group after each orb.",
          "Top the raid up as he nears 10% - Time Stop stuns healers too.", "A player with the rune (Runic Tempest) must leave; don't chase them into the raid." },
        melee = { "Max melee range; 8 yd from every image.", "Your soak group only: never with Arcane Vulnerability on you.",
          "Teleport: out of his and every image's 10 yd circle." },
        ranged = { "Loose half circle behind the orb path, 8 yd from images.", "Rune on you: walk 5+ yd away from everyone for 12 s.",
          "Soak only on your group's orb." },
      },
      lead = {
        win = "Two soak groups take turns on the orbs, the rune player walks out alone, and everyone stays 8 yards from the images.",
        say = { "Songwood. Don't touch the four images, and stay 8 yards from them.",
          "His Arcane Orb flies at the tank. Group A soaks orbs 1, 3, 5; group B soaks 2, 4, 6. Never soak twice in a row.",
          "Rune on you? Walk out alone for 12 seconds.",
          "When he teleports, get 10 yards from him and every image, then come back together.",
          "At 10% he stuns us all for 12 seconds. Be at full health before that." },
        check = { "Soak groups A and B named (3-4 each, no tank, no main healer if you can)", "Everyone knows: rune on you means walk out alone 12 s",
          "Nobody near the images (8 yards)", "Greater Arcane Protection Potions for the soakers" },
        jobs = { { "Tank 1", "holds him still, a cooldown on each orb" }, { "Soak group A", "orbs 1, 3, 5, 7" }, { "Soak group B", "orbs 2, 4, 6, 8" },
          { "Healer 1", "heals the soak group after each orb" }, { "Healer 2", "raid full before 10%" } },
        calls = {
          { "~0:20, 0:40, then every 30 s", "the timer bar", "Orb - next soak group", "say the group: leftover charges hit the whole raid" },
          { "About once a minute", "a rune on a player", "Rune - walk out", "it hits everyone within 5 yards for 12 s" },
          { "~0:40, then about once a minute", "him teleport", "Teleport - move together", "~2,800 to anyone within 10 yards of him or an image" },
          { "~12% health", "the boss bar near the mark", "Full health - stun coming", "Time Stop stuns the healers too" } },
        deaths = {
          { "Runic Tempest (the most deaths in kills)", "Rune - walk out", "the rune player leaves at once; others step away from them" },
          { "Arcane Orb", "Orb - next soak group", "check the group order before the pull; skip a soak with Arcane Vulnerability on you" },
          { "Teleport blast", "Teleport - move together", "pick a far-side spot before the pull" } },
      },
      avoid = {
        ["arcane orb"] = "Only your soak group stands in it, and never with Arcane Vulnerability on you.",
        ["runic tempest"] = "Rune on you: walk 5+ yards away from everyone for 12 s.",
        ["arcane cascade"] = "Stay 8+ yards from every Arcane Image.",
        ["inexorable advance"] = "When he teleports, get 10+ yards from him and every image.",
        ["overflowing mana"] = "Step out of the pools his teleport leaves.",
      },
      pots = { { 13461, "Greater Arcane Protection Potion (soakers)" } },
      targets = { "Del'lynar Songwood" },
      timers = {
        { spell = 1295764, name = "Arcane Orb", at = { 20, 40, 70, 100, 130, 160, 190, 220, 250 }, sev = "High", est = true,
          say = { all = "ORB: your soak group in its path", tank = "ORB: cooldown", healer = "Orb: heal the soakers" }, call = "Orb - next soak group" },
        { spell = 1295651, name = "Runic Tempest", first = 20, every = 60, upto = 300, sev = "High", est = true, say = { all = "Rune: carrier walks out 12 s" }, call = "Rune - walk out" },
        { spell = 1297898, name = "Teleport (Inexorable Advance)", first = 40, every = 60, upto = 300, sev = "High", est = true,
          say = { all = "Teleport: 10 yd from him + images" }, call = "Teleport - move together" },
      },
      note = "Timers from Umbral Market's kill timeline (Eternal, 15 Dec; secondary source, H187): orbs at 0:20, 0:40, then every ~30 s; rune + teleport about once a minute. Time Stop comes at 10% health (3:07-3:54 in kills), not on a timer.",
    },
    {
      key = "ravus", name = "Ravus and Darlissa", match = { "ravus and darlissa", "ravus", "darlissa", "torment of the sayaad" }, timerSrc = "guide", -- D-333 (audit R9)
      healers = 3,
      needs = { { job = "cc", why = "root / stun / slow charmed players before they reach a boss (H187)", min = 3 } },
      wing = "locked", tanks = 2,
      short = "Two demons, one shared health pool. Two tanks, bosses 30+ yd apart, raid on one. Out With a Bang: run to the edge. Charmed players walk to a boss - root or stun them first.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "One shared health bar: all damage on Darlissa. Bosses 30+ yd apart. Marked: run to the edge. Root or stun charmed players before they reach a boss.",
        tank = "One boss each, 30+ yd apart, back of the room. Defensive for Ravish (~10k). Don't be the farthest player from the other boss.",
        healer = "Passion Nova hits everyone near a boss: keep the raid topped. If a healer is charmed, the others cover the tanks.",
        melee = "Behind the boss, never in front (Ravish). Marked: edge before 6 s. Stun or slow a charmed player walking past.",
        ranged = "Root, trap or Polymorph a charmed player before they reach a boss. Marked: edge. Only the parker stands farthest from a boss." },
      kills = "Killed since 15 Dec (world first Disband, 5:26). Deaths in kills: Heartbreak (charmed player reached the boss), Out With a Bang, its pools (H187).",
      plan = {
        "Ravus and Darlissa share one health pool: damage on either counts for both and they die together. Put the raid's damage on one of them.",
        "Two tanks, one per boss, more than 30 yards apart (Passion Nova ~2,500 hits everyone within 30 yd of the boss casting it, ~every 20 s each).",
        "Ravish (~every 13 s per boss, 2 s cast): ~9,200-10,200 physical - only a tank survives it. Never be in front; taunts must not miss.",
        "Out With a Bang (first ~0:10, every 30 s per boss): a marked player blows up 6 s later (~2,800 within 15 yd) and leaves a Shadow pool. Marked = run to the room edge.",
        "Primal Attraction (first ~0:20, every 40 s per boss): the player farthest from that boss is charmed, walks to it and hits people on the way. Root / stun / slow / fear them; it breaks at half health. If they reach the boss they die (Heartbreak).",
        "Park the farthest spot: one player (3rd healer or warlock) stands farthest from each boss on purpose, so a tank or main healer is never charmed. Re-check after each new pool.",
        "Each boss grows stronger per charmed player and enrages at 7 (Subjects) - not seen in kills so far.",
      },
      roles = {
        tank = { "One boss each, 30+ yd apart, back of the room.", "Ravish ~10k every ~13 s: defensives ready, never let it hit anyone else.",
          "Don't be the farthest player from the other boss." },
        healer = { "Passion Nova ~2,500 to everyone near a boss ~every 20 s: keep the raid topped.", "3 healers recommended (one raid killed on the next pull after adding a 3rd).",
          "Charmed healer: others cover the tanks." },
        melee = { "Behind the raid's boss, never in front (Ravish).", "Marked (Out With a Bang): run to the edge before 6 s.",
          "Hamstring / Kidney Shot / Hammer of Justice a charmed player walking past." },
        ranged = { "Frost Nova / Frost Trap / Polymorph / Wing Clip a charmed player before they reach a boss.",
          "Marked: run to the edge.", "Don't stand farthest from a boss unless you're the assigned 'parker'." },
      },
      lead = {
        win = "All damage on one boss, the two bosses 30 yards apart, and every charmed player rooted before they reach a boss.",
        say = { "Ravus and Darlissa share one health bar. Everyone on Darlissa.",
          "Two tanks, one boss each, 30 yards apart. Never stand in front of a boss.",
          "Marked with Out With a Bang? Run to the edge within 6 seconds.",
          "Charmed players walk to a boss. Root, stun or slow them before they get there.",
          "Parkers, go to your far spots. Go." },
        check = { "Everyone knows which boss we kill, and which tank is on which", "A parker for each boss: the player who stands farthest",
          "Two or more players with roots, stuns or Polymorph for charmed players", "Shadow Protection Potions in bags, tank defensives ready" },
        jobs = { { "Tank 1", "Ravus, back of the room" }, { "Tank 2", "Darlissa, 30+ yards from Ravus" },
          { "Parkers", "stand farthest from each boss, so a tank or healer is never charmed" },
          { "CC", "root or stun charmed players" }, { "Healers", "raid topped for Passion Nova, tanks covered" } },
        calls = {
          { "~0:10, then every 30 s", "a player marked", "Bang - edge", "they blow up 6 s later, hitting everyone within 15 yards" },
          { "~0:20, then every 40 s", "a player walking to a boss", "Charm - root them", "if they reach the boss they die" },
          { "Any time", "a taunt missed on Ravish", "Taunt now", "Ravish hits ~10k: only a tank survives it" },
          { "Any time", "people in Shadow pools", "Out of the pools", "the pools keep hurting" } },
        deaths = {
          { "Heartbreak (a charmed player reached the boss)", "Charm - root them", "name 2 CC players; parkers stand farthest so a tank or healer isn't charmed" },
          { "Out With a Bang", "Bang - edge", "marked players run to the edge at once, away from the raid" },
          { "Its Shadow pools", "Out of the pools", "marked players drop their pool at the edge, not in the raid" } },
      },
      avoid = {
        ["out with a bang"] = "Marked: run to the edge of the room before it blows (6 s).",
        ["wicked discharge"] = "Step out of the Shadow pools at once.",
        ["heartbreak"] = "A charmed player must be rooted / stunned before they reach the boss.",
        ["ravish"] = "Never stand in front of either boss.",
        ["passion nova"] = "Raid on one boss; the other boss 30+ yards away.",
      },
      pots = { { 13459, "Greater Shadow Protection Potion (Nova, Bang, pools)" } },
      targets = { "Darlissa", "Ravus" },
      timers = {
        { icon = 1391776, name = "Out With a Bang", first = 10, every = 30, upto = 330, sev = "High", est = true, say = { all = "Marked? Run to the edge" }, call = "Bang - edge" },
        { spell = 1292375, name = "Primal Attraction (charm)", first = 20, every = 40, upto = 330, sev = "High", est = true,
          say = { all = "Charm: root / stun the walker", tank = "Charm: not you - stay close" }, call = "Charm - root them" },
      },
      note = "Timers from Umbral Market's kill logs (15-16 Dec; secondary source, H187): Bang at 0:10 then every 30 s, charm at 0:20 then every 40 s, per boss. Ravish ~13 s and Passion Nova ~20 s per boss have no first-cast time in any source, so they have no bar.",
    },
    {
      key = "sonya", name = "Sonya Darkhallow", match = { "sonya darkhallow", "the fallen warden" }, wing = "locked", tanks = 2, timerSrc = "guide", -- D-333 (audit R9)
      tankSwap = "hit", -- tanks trade when Shadow Strike falls off (guides, H167)
      marks = { { 20, "Avatar" } },
      needs = { { job = "shadowres", why = "Shadow Protection / Shadow Resistance Aura (H187)" }, { job = "burst", why = "burst for the Avatar at ~20% (H187)" } },
      short = "Last boss. Shadow rogue: tanks swap on Shadow Strike, bait Shadow Barrage to a wall, break line of sight on Mark of the Raven. At ~20% her Avatar comes: burn it with everything.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Tanks swap on Shadow Strike. Bait Barrages to the wall, leave the pools. Beam on you: break line of sight. At ~20% the Avatar: everything on it.",
        tank = "Tank 2 takes over when Shadow Strike falls off, then picks up the Avatar. Defensive on the Strike, back to a wall.",
        healer = "Strike tank and melee bleeds; the raid after Enveloping Shadows. Save mana and cooldowns for the Avatar.",
        melee = "After each Blink step out of Fan of Knives and heal the bleed. Out of pools. Avatar at ~20%: all cooldowns.",
        ranged = "Bait Barrages to the wall, leave the pools. Mark of the Raven: break line of sight. Avatar: everything you have." },
      kills = "Killed since 16 Dec (first logged: who, 5:01, 4th pull). Wipes ended at 19-23% (the Avatar) (H187).",
      plan = {
        "Shadow Strike on the tank (~0:15, every 20-25 s): ~1,700 + ~1,100 every 2 s, 95% less armor and slowed. Tanks swap when it falls off. It knocks the tank back (Forceful Kick).",
        "Blink (~0:20, ~every 70 s) then Fan of Knives: ~2,600 to people nearby, then a bleed ~1,400 every 3 s for 15 s. Healers watch the melee.",
        "Enveloping Shadows (~0:40, every 60-80 s, 3 s cast): everyone takes ~290 per second afterwards, then 3 Shadow Barrages 5-10 s apart (~2,900, knockback, leaves a pool). Bait them toward the wall and leave the pools.",
        "Mark of the Raven (from ~1:15, every 25-35 s): a beam for 15 s - break line of sight (stand behind a pillar or another obstacle). Trap of Night roots for 6 s.",
        "At ~20% health her Avatar of Vengeance comes (about 3:20 in the kill): she is stunned 5 s and takes 99% less damage. Everyone on the Avatar (~286,000 health), all cooldowns, Goblin Sapper Charges. Shadow Spheres grow over time (2 every 5 s) - it's a damage race.",
      },
      roles = {
        tank = { "Tank 1 on Sonya; tank 2 takes over when Shadow Strike falls off, then picks up the Avatar.",
          "Shadow Strike = 95% less armor: defensive, back to a wall for the kick." },
        healer = { "Shadow Strike tank + Fan of Knives bleed on melee.", "Raid-wide after Enveloping Shadows.",
          "Two healers carried the first kill; save mana and cooldowns for the Avatar phase." },
        melee = { "Fan of Knives after each Blink: step out, bandage / heal the bleed.", "Stack on the Avatar at ~20%: all cooldowns.",
          "Out of Shadow Pools." },
        ranged = { "Bait Barrages toward the wall, leave the pools.", "Mark of the Raven on you: break line of sight.",
          "Avatar: everything you have." },
      },
      lead = {
        win = "Tanks swap on Shadow Strike, Barrages go to the wall, and at 20% everything goes on the Avatar.",
        say = { "Sonya. Tanks swap when Shadow Strike falls off.", "Barrages: bait them to the wall, then step out of the pools.",
          "Beam on you, Mark of the Raven: get behind cover.",
          "At about 20% her Avatar comes. Everyone on the Avatar with every cooldown and Sapper Charge.",
          "Save your cooldowns for that. Go." },
        check = { "Tank swap rule: when Shadow Strike falls off", "Shadow Protection (Prayer or Aura) and Concentration Aura on",
          "Goblin Sapper Charges and cooldowns saved for ~20%", "Everyone knows where the wall and the cover are" },
        jobs = { { "Tank 1", "Sonya, back to a wall" }, { "Tank 2", "takes over at the swap, then the Avatar" },
          { "Healer 1", "the tank and the melee bleed" }, { "Healer 2", "the raid after Enveloping Shadows" },
          { "Damage dealers", "everything on the Avatar at ~20%" } },
        calls = {
          { "~0:15, then every ~22 s", "Shadow Strike fall off the tank", "Swap", "the Strike leaves 95% less armor" },
          { "~0:20, then every ~70 s", "her Blink", "Step out, heal bleeds", "Fan of Knives bleeds people near her" },
          { "~0:40, then every ~70 s", "her Enveloping Shadows cast", "Barrages - wall", "3 Barrages knock back and leave pools" },
          { "From ~1:15, every ~30 s", "a beam on a player", "<name>, break line of sight", "hide behind cover" },
          { "~22% health", "the boss bar near the mark", "Avatar next - cooldowns ready", "it's a damage race" } },
        deaths = {
          { "Wipes at 19-23% (the Avatar)", "Avatar next - cooldowns ready", "nobody uses cooldowns, potions or Sappers before 20%; all of them on the Avatar" } },
      },
      avoid = {
        ["shadow barrage"] = "Bait it toward the wall, then leave the pool.",
        ["shadow pool"] = "Step out of the pools.",
        ["fan of knives"] = "Step out after she Blinks; heal the bleed.",
        ["mark of the raven"] = "Break line of sight: get behind cover.",
        ["shadow strike"] = "Tanks swap when it falls off.",
      },
      pots = { { 13459, "Greater Shadow Protection Potion" } },
      targets = { "Avatar of Vengeance", "Sonya Darkhallow" },
      timers = {
        { icon = 1373912, name = "Shadow Strike", hit = STRIKE, first = 15, every = 22, upto = 300, sev = "High", est = true, say = { all = "Shadow Strike on the tank", tank = "STRIKE: swap when it falls off" } },
        { icon = 236273, name = "Blink + Fan of Knives", first = 20, every = 70, upto = 300, sev = "Medium", est = true, say = { all = "Fan of Knives: step out, heal bleeds" } },
        { spell = 1292989, name = "Enveloping Shadows + Barrages", first = 40, every = 70, upto = 300, sev = "High", est = true,
          say = { all = "Barrages: to the wall, out of pools" }, call = "Barrages - wall" },
        { icon = 1387709, name = "Mark of the Raven", first = 75, every = 30, upto = 300, sev = "Medium", est = true, say = { all = "Beam: break line of sight" } },
      },
      note = "Timers from Umbral Market's kill timeline (who, 16 Dec; secondary source, H187), ranges like 20-25 s shown as their middle. The Avatar comes at ~20% health, not on a timer. Blizzard changed her numbers on 16 Dec (not yet read).",
    },
  },
  flasks = {
    { 274273, "Flask of Natural Accuracy (+30 Sta, +2% hit here)" },
    { 274274, "Flask of Natural Aggression (+30 Sta, +2% crit here)" },
    { 274276, "Flask of Natural Swiftness (+30 Sta, +2% haste here)" },
    { 13510, "Flask of the Titans (tank)" },
  },
  -- raid prep (D-270). Aura names = what your raiders got in your combat logs 14-15 Dec (VERIFIED-LOCAL, H190), except Natural
  -- Swiftness (wowforeverprogress.com preparation page). "use" lists: wowforeverprogress.com/en/raids/preparation (Natural flasks,
  -- Reported) and umbralmarket.com/forever/raid-consumables (raid-night baskets per role, built from Classic guides: SECONDARY).
  prep = {
    flask = { "Flask of the Titans", "Supreme Power", "Distilled Wisdom", "Flask of Natural Accuracy", "Flask of Natural Aggression",
      "Flask of Natural Precision", "Flask of Natural Swiftness" },
    elixir = { "Elixir of the Mongoose", "Greater Arcane Elixir", "Greater Agility", "Shadow Power", "Fire Power", "Winterfall Firewater",
      "Greater Mageblood Elixir", "Greater Cleric's Elixir", "Elixir of Greater Fortitude", "Greater Intellect" },
    weak = { "Elixir of Minor Force", "Elixir of Minor Defense", "Minor Arcane Elixir", "Lesser Arcane Elixir", "Arcane Elixir",
      "Minor Mageblood Elixir", "Lesser Mageblood Elixir", "Minor Troll's Blood Elixir", "Lesser Troll's Blood Elixir",
      "Elixir of Strength", "Elixir of Fortitude", "Elixir of Minor Spirit", "Minor Cleric's Elixir", "Lesser Cleric's Elixir" },
    potion = { "Major Spellblasting Potion", "Frenzy Potion", "Major Frenzy Potion", "Stoneshield", "Frost Protection",
      "Squall-breakers Potion" },
    food = "Well Fed",
    -- raid buffs: the class that cast them in your logs (VERIFIED-LOCAL); a check asks for one only when that class is in the raid
    buffs = {
      { cls = "DRUID", name = "Mark of the Wild", any = { "Mark of the Wild", "Gift of the Wild" } },
      { cls = "PRIEST", name = "Fortitude", any = { "Power Word: Fortitude", "Prayer of Fortitude" } },
      { cls = "PRIEST", name = "Divine Spirit", any = { "Divine Spirit", "Prayer of Spirit" }, mana = true },
      { cls = "MAGE", name = "Arcane Intellect", any = { "Arcane Intellect", "Arcane Brilliance" }, mana = true },
      { cls = "PALADIN", name = "a Blessing", any = { "Blessing of Kings", "Greater Blessing of Kings", "Blessing of Might",
        "Greater Blessing of Might", "Blessing of Wisdom", "Greater Blessing of Wisdom" } },
    },
    use = {
      all = { "A flask, and drink it before the first pull: Flask of Natural Accuracy / Aggression / Swiftness give +30 Stamina and +2% hit / crit / haste only in Hyjal and Barrow Deeps, last 2 hours and stay through death (wowforeverprogress.com).",
        "Buff food before each pull (Well Fed).", "Health potions; the protection potion each boss asks for (Frost: Chillhowl, Well of Sorrow; Nature: Elder Tangleclaw)." },
      tank = { "Flask of the Titans or a Natural flask", "Elixir of Greater Defense", "Greater Stoneshield Potion", "Major Healing Potion" },
      melee = { "Elixir of the Mongoose", "Winterfall Firewater", "Dense Sharpening Stone (weapon)", "Mighty Rage Potion (warriors)", "Thistle Tea (rogues)" },
      ranged = { "Hunters: Elixir of the Mongoose", "Casters: Flask of Supreme Power or a Natural flask, Greater Arcane Elixir, Elixir of Shadow Power (shadow)", "Wizard Oil", "Major Mana Potion, Dark Rune" },
      healer = { "Flask of Distilled Wisdom or a Natural flask", "Greater Mageblood Elixir", "Lesser Mana Oil", "Major Mana Potion, Dark Rune, Sage's Tea" },
    },
    foodNames = "Bear Bruscitti, Lobster Stew, Clam Linguine, Flank au Poivre (Umbral Market's baskets)",
  },
}, { first = true })
