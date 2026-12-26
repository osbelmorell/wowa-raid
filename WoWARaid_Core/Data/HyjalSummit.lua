-- WoW Assistant: Hyjal Summit raid data, the 20-player raid (D-293, user 2026-12-18: "lets work on the 20man raid as well ...
-- research before implementing ... analyse and make sure it makes sense").
-- Sources: research H206 and docs/raid/hyjal-research.md. No Hyjal pulls in your logs yet, so WHAT a boss does comes from
-- the guides (SECONDARY) checked against each other, the 10-17 Dec hotfixes and the client's spell text (7 spells
-- VERIFIED-LOCAL). Where guides disagree the page says how it was settled (section 4 there).
-- Timers (D-368, replaces D-293's "no timers"): first cast + interval measured from 10-11 public kills per boss (wowforeverprogress.com,
-- H239, SECONDARY; its Chillhowl numbers match your logs, H183), at the bottom of this file (PUBLIC); bars are windows (est, sure,
-- jit). Abilities stay cards (`abilities`); the timers take their text, spell and who from them. Same fields as Data\BarrowDeeps.lua.
local ADDON_NAME, ns = ...

local TANK = { "tank" }
local HEAL = { "healer" }

-- raid prep: the same buff, flask and food lists as Barrow Deeps (the Natural flasks work in both raids, H190); own "bring" lines
local bd = ns.RaidData.barrow
local prep = {}
for k, v in pairs(bd and bd.prep or {}) do prep[k] = v end
local bdUse = (bd and bd.prep and bd.prep.use) or {}
prep.use = {
  all = { "A flask before the first pull: Flask of Natural Accuracy / Aggression / Swiftness give +30 Stamina and +2% hit / crit / haste only in Hyjal and Barrow Deeps, last 2 hours and stay through death (wowforeverprogress.com).",
    "Buff food before each pull (Well Fed).",
    "Nature Protection Potions: Bandalar, Ancient of Decay, Old Gloomlurker and The Wild King hit with Nature (guides). Arcane and Shadow Protection for Anara Chillwind." },
  tank = bdUse.tank, melee = bdUse.melee, ranged = bdUse.ranged, healer = bdUse.healer,
}

-- D-320: handed to the raid registry (RaidRegistry.lua), after Barrow Deeps
ns.RegisterRaid("hyjal", {
  name = "Hyjal Summit",
  match = { "hyjal summit" }, -- instance name (GetInstanceInfo, H145); the name every source uses, confirmed at your first visit (#335)
  size = 20,
  sub = "Level 60, weekly reset", -- the size is in the title, "(20 man)"
  wings = { { key = "start", name = "First boss", note = "opens the wings" },
    { key = "verdant", name = "Verdant Labyrinth", note = "east, any order" },
    { key = "undergrove", name = "The Undergrove", note = "north, any order" },
    { key = "peaks", name = "Southern Peaks", note = "south, any order" },
    { key = "final", name = "Final three", note = "after the wings" } },
  status = "tactics from guides checked against each other (H206); no pulls in your logs yet, so no timers",
  source = "Guides (H206, read 18 Dec): endgametools.com, kovarel.com, talentsforever.com, skycoach.gg; spell text: metammo.com, wowforeverraid.com, "
    .. "and 7 spells in your client's cache. Analysis: docs\\raid\\hyjal-research.md.",
  intro = "20 players, 13 bosses, no attunement, weekly reset. Bandalar first. Then three wings in any order: Verdant Labyrinth (east), "
    .. "The Undergrove (north), Southern Peaks (south). Then Council of Thorns, Nythus the Dreambound and The Wild King. "
    .. "Entrance: top of Mount Hyjal near Nordrassil (about 85, 33); flight point Summit of Eternity. "
    .. "Most bosses want 2 tanks and 4-5 healers. Nothing here is from your logs yet: type /combatlog before the first pull",
  flasks = bd and bd.flasks or {},
  prep = prep,
  bosses = {
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "bandalar", name = "Bandalar", match = { "bandalar", "summit guardian" }, wing = "start", tanks = 2, healers = 4,
      needs = { { job = "magic", why = "dispel Entangling Roots fast, marked players first (H206)", min = 2 } },
      short = "Ancient guardian at the door. Two tanks: one on him facing away, one on the Treants. Dispel roots, marked players run 10 yards out.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Nobody in front of him but the tank. Treants: area damage. Marked (Heaven's Wrath): run 10+ yd from everyone.",
        tank = "Tank 1 faces him away from the raid. Tank 2 picks up every Treant wave.",
        healer = "Dispel Entangling Roots at once, marked players first. Keep melee topped (Thorns Aura).",
        melee = "Stay behind him, cleave the Treants. Marked: run 10+ yd out.",
        ranged = "Area damage on Treants. Marked: run 10+ yd out, then come back." },
      kills = "No pulls in your logs yet. Guides: the frontal Wild Slash on non-tanks, Heaven's Wrath on a rooted player, Treants loose in the raid.",
      plan = {
        "Tank 1 turns him away from the raid: Wild Slash is a 15-yard cone in front of him.",
        "Force of Nature: a seed blooms into Treants. Tank 2 gathers them; everyone kills them with area damage.",
        "Entangling Roots on several players: healers dispel it at once (magic). Roots land about 3.6 s before Heaven's Wrath (guide), so dispel marked players first.",
        "Heaven's Wrath marks 3 players: it can't be dispelled. Marked players run 10+ yards from everyone; lightning hits within 10 yards when it ends.",
        "Thorns Aura hurts anyone who hits him in melee: healers keep melee topped.",
      },
      roles = {
        tank = { "Tank 1: face him away from the raid, all fight (Wild Slash cone).", "Tank 2: pick up every Treant wave and hold it where melee can hit it." },
        healer = { "Dispel Entangling Roots at once, marked players first.", "Melee take Thorns damage every hit: keep them topped." },
        melee = { "Stay behind him. Cleave the Treants when they come.", "Marked? Run 10+ yards from everyone." },
        ranged = { "Area damage on the Treants.", "Marked? Run 10+ yards from everyone, then come back." },
      },
      lead = {
        win = "Tank faces him away, Treants die to area damage, roots get dispelled and marked players run out.",
        say = { "Bandalar. Three rules.", "One: never stand in front of him. Only the tank.",
          "Two: Treants come out of a seed. Tank 2 grabs them, we kill them with area damage.",
          "Three: marked with Heaven's Wrath? Run 10 yards from everyone. Healers dispel roots, marked players first.",
          "Melee behind him. Go." },
        check = { "Tank 1 on the boss, Tank 2 on the Treants", "Two healers know they dispel roots, marked players first",
          "Everyone knows: marked = run 10 yards out", "Nature Protection Potions in bags" },
        jobs = { { "Tank 1", "the boss, facing away from the raid" }, { "Tank 2", "every Treant wave" },
          { "Healer 1", "dispels roots, marked players first" }, { "Healer 2", "melee and Thorns damage" },
          { "Damage dealers", "area damage on Treants, then the boss" } },
        calls = {
          { "Any time", "three players marked", "Marked, run out ten yards", "lightning hits everyone within 10 yards of them" },
          { "Any time", "players rooted", "Dispel roots, marked first", "a rooted marked player can't run" },
          { "Any time", "a seed blooming", "Treants, area damage", "Tank 2 holds them; loose Treants hit the healers" } },
        deaths = {
          { "Wild Slash (guides)", "Nobody in front", "only the tank stands in front; everyone else behind him" },
          { "Heaven's Wrath (guides)", "Marked, run out ten yards", "dispel roots on marked players first so they can run" } },
      },
      avoid = {
        ["wild slash"] = "Never stand in front of Bandalar: a 15-yard cone.",
        ["heaven's wrath"] = "Marked: run 10+ yards from everyone before it ends.",
        ["thorns aura"] = "Melee: healers keep you topped; it can't be avoided.",
        ["entangling roots"] = "Healers dispel it at once (magic), marked players first.",
      },
      abilities = {
        { spell = 1250494, name = "Wild Slash", who = TANK, sev = "High", say = { all = "15-yard cone in front: only the tank" } },
        { spell = 1250316, name = "Force of Nature", sev = "Medium", say = { all = "Treants: Tank 2 grabs them, area damage" } },
        { spell = 1250381, name = "Entangling Roots", sev = "Medium", say = { all = "Rooted: wait for the dispel", healer = "Dispel roots, marked players first" } },
        { spell = 1250387, name = "Heaven's Wrath", sev = "High", say = { all = "Marked: run 10+ yd from everyone" } },
        { spell = 1330887, name = "Thorns Aura", who = { "melee", "tank", "healer" }, sev = "Low", say = { all = "Melee take Nature damage per hit", healer = "Keep melee topped" } },
      },
      pots = { { 13458, "Greater Nature Protection Potion" } },
      targets = { "Bandalar" },
      note = "Guides only (H206). The Treants were cut 20% (10 Dec) and hit 20% softer (16 Dec): kill them. Timers come from your first logged pulls.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "decay", name = "Ancient of Decay", match = { "ancient of decay" }, wing = "verdant", tanks = 2, healers = 5, tankSwap = "hit",
      needs = { { job = "disease", why = "remove Mycosis, but only at the room edge (H206)" } },
      short = "Rotting treant. Two tanks swap every breath. Carry Mycosis to the edge before it is removed; walk clockwise through the mushrooms.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Tanks swap every breath. Mycosis on you: walk to the edge before it's cleansed. Mushrooms: walk clockwise with the boss.",
        tank = "Swap after every Rotting Breath (25% less healing for 30 s). Move him clockwise with the raid.",
        healer = "Cleanse Mycosis only at the edge. The breathed tank heals 25% less.",
        melee = "Never in front (breath cone). Out of the mushroom cluster before Spore Explosion.",
        ranged = "Mycosis: walk to the edge, counterclockwise, then get cleansed. Move clockwise when mushrooms grow." },
      kills = "No pulls in your logs yet. Guides: Spore Explosion in the mushroom cluster, Mycosis patches inside the raid, a tank with too many breaths.",
      plan = {
        "Rotting Breath: a 15-yard cone on the tank that cuts healing taken by 25% for 30 s. Tanks swap after every breath.",
        "Mycosis: a disease that leaves a patch when it is removed, and makes you take 20% more Nature damage. Walk to the edge first, then remove it. Drop patches going counterclockwise.",
        "Putrefaction: mushrooms grow under players and explode. The raid and the boss move together, clockwise, out of them.",
        "Spore Explosion (5 s cast): walk out of the mushroom cluster before it ends.",
      },
      roles = {
        tank = { "Swap after every Rotting Breath: each one cuts your healing by 25% for 30 s.", "Move him clockwise with the raid during Putrefaction." },
        healer = { "Remove Mycosis only when the player is at the edge.", "The breathed tank heals 25% less: watch them." },
        melee = { "Never in front of him (breath cone).", "Out of the mushroom cluster before Spore Explosion lands." },
        ranged = { "Mycosis on you: walk to the edge, counterclockwise, then ask for the cleanse.", "Move clockwise with the raid when mushrooms grow." },
      },
      lead = {
        win = "Tanks swap every breath, Mycosis is removed only at the edge, and the raid walks clockwise out of the mushrooms.",
        say = { "Ancient of Decay. Three rules.", "One: tanks swap after every breath.",
          "Two: Mycosis on you? Walk to the edge, counterclockwise, then healers cleanse you. Never cleanse in the raid.",
          "Three: mushrooms under us? Everyone walks clockwise with the boss.", "Five healers. Go." },
        check = { "Tanks agree: swap after every breath", "Healers know: cleanse Mycosis only at the edge",
          "Everyone knows clockwise for mushrooms, counterclockwise for patches", "Nature Protection Potions in bags" },
        jobs = { { "Tank 1", "starts on the boss" }, { "Tank 2", "taunts after every breath" },
          { "Healer 1", "the tanks: the breathed one heals 25% less" }, { "Healer 2", "cleanses Mycosis at the edge" } },
        calls = {
          { "After every breath", "the breath on the tank", "Swap", "each breath cuts healing on that tank by 25%" },
          { "Any time", "Mycosis on a player", "Mycosis, go to the edge", "the patch it leaves must not be under the raid" },
          { "Putrefaction", "mushrooms under players", "Mushrooms, walk clockwise", "they explode, then Spore Explosion" } },
        deaths = {
          { "Spore Explosion (guides)", "Mushrooms, walk clockwise", "the whole raid walks the same way with the boss, never through the cluster" },
          { "Mycosis patches (guides)", "Mycosis, go to the edge", "no cleanse until the player stands at the edge" } },
      },
      avoid = {
        ["rotting breath"] = "Never stand in front of the Ancient (15-yard cone).",
        ["spore explosion"] = "Walk out of the mushroom cluster before the 5 s cast ends.",
        ["mycosis"] = "Walk to the edge before it is removed: the removal leaves a patch.",
        ["putrefaction"] = "Walk clockwise with the raid out of the mushrooms.",
      },
      abilities = {
        { spell = 1258572, name = "Rotting Breath", who = TANK, sev = "High", say = { all = "Cone on the tank", tank = "Breath: swap after each one" } },
        { spell = 1258971, name = "Mycosis", sev = "Medium", say = { all = "Walk to the edge, then get cleansed", healer = "Cleanse only at the edge" } },
        { spell = 1258974, name = "Putrefaction", sev = "High", say = { all = "Mushrooms: walk clockwise with the raid" } },
        { name = "Spore Explosion", sev = "High", say = { all = "Out of the mushroom cluster (5 s cast)" } },
      },
      pots = { { 13458, "Greater Nature Protection Potion" } },
      targets = { "Ancient of Decay" },
      note = "Guides only (H206). 16 Dec hotfix: 35% less health, mushrooms half as often, Spore Explosion 60% weaker.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "battalion", name = "Time-Lost Battalion", match = { "time-lost battalion", "vaelorian", "basaltus", "astraea" },
      wing = "verdant", tanks = 2, healers = 5,
      needs = { { job = "magic", why = "dispel Arcane Bloom and Fel Kindling at once (H206)", min = 2 }, { job = "curse", why = "Curse of the Mountain: 5 s to remove it (H206)" } },
      short = "Three bosses in turn: Vaelorian (fel), Basaltus (rock), Astraea (arcane), twice round. Kill the add archers first, burn Astraea's shield, dispel at once.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Three bosses in turn, twice. Add wave: archers first. Shield on Astraea: burn it. Back to a wall for the rock boss.",
        tank = "Out of Chaos Brand's fire. Swap at 2 Phasic Rend. Back to a wall.",
        healer = "Dispel Arcane Bloom and Fel Kindling at once. Decurse Curse of the Mountain within 5 s.",
        melee = "Archers when a wave comes. Burn Prismatic Aegis the moment it's up.",
        ranged = "Archers first, then the active boss. Burn Prismatic Aegis at once." },
      kills = "No pulls in your logs yet. Guides: Arcane Bloom not dispelled, Astraea's shield left up, the archer adds alive.",
      plan = {
        "The three come in turn, two laps; around 50-35% health two are up at once (guides). Damage on the one that is active.",
        "Add waves about every 60 s (guide): kill the archers first, they poison and slow.",
        "Vaelorian: Chaos Brand on the tank leaves fire pools: tank moves out. Fel Kindling: dispel. Metamorphosis: missiles at random players.",
        "Basaltus: Boulder Toss and Avalanche Wave knock back: stand with a wall behind you. Curse of the Mountain: remove it within 5 s.",
        "Astraea: Phasic Rend stacks on the tank: swap at 2. Prismatic Aegis is a shield: burn it at once (arcane missiles hit the raid while it holds). Arcane Bloom: dispel at once.",
      },
      roles = {
        tank = { "Vaelorian's Chaos Brand: move out of the fire it leaves.", "Astraea's Phasic Rend: swap at 2 stacks.", "Keep your back to a wall for Basaltus' knockbacks." },
        healer = { "Dispel Arcane Bloom and Fel Kindling at once.", "Remove Curse of the Mountain within 5 s or the player is rooted.", "Raid damage while Prismatic Aegis holds." },
        melee = { "Switch to the archers when a wave comes.", "Burn Prismatic Aegis the moment it goes up." },
        ranged = { "Archers first, then the active boss.", "Burn Prismatic Aegis at once." },
      },
      lead = {
        win = "Archers die first, Astraea's shield breaks at once, and every Arcane Bloom and curse is removed fast.",
        say = { "Time-Lost Battalion. Three bosses in turn, twice round.", "One: add wave, archers first.",
          "Two: shield on Astraea, burn it now.", "Three: healers dispel Arcane Bloom and decurse within 5 seconds. Tanks swap at 2 Phasic Rend.",
          "Back to the wall for the rock boss. Go." },
        check = { "Two dispellers for magic, one for curses", "Tanks agree: swap at 2 Phasic Rend",
          "Damage dealers know: archers first, then the shield", "Everyone has a wall behind them for knockbacks" },
        jobs = { { "Tank 1", "the active boss" }, { "Tank 2", "the adds, then takes Astraea at 2 stacks" },
          { "Healer 1", "dispels Arcane Bloom and Fel Kindling" }, { "Healer 2", "decurses within 5 s" },
          { "Damage dealers", "archers, then the shield, then the boss" } },
        calls = {
          { "About every 60 s (guide)", "an add wave", "Archers first", "they poison and slow the raid" },
          { "Astraea", "a shield on Astraea", "Shield, burn it now", "missiles hit the raid until it breaks" },
          { "Astraea", "Phasic Rend at 2 on the tank", "Swap", "each stack makes the next one hit harder" },
          { "Any time", "Arcane Bloom on a player", "Dispel the Bloom", "it knocks back and leaves a pool when it ends" } },
        deaths = {
          { "Prismatic Aegis missiles (guides)", "Shield, burn it now", "everyone off the boss onto the shield the moment it shows" },
          { "Arcane Bloom (guides)", "Dispel the Bloom", "two named dispellers, one each side" } },
      },
      avoid = {
        ["arcane bloom"] = "Healers dispel it at once.",
        ["chaos brand"] = "Tank: move out of the fire pools it leaves.",
        ["boulder toss"] = "Stand with a wall behind you.",
        ["avalanche wave"] = "Stand with a wall behind you.",
        ["chaotic attack"] = "Missiles at random players: keep apart.",
      },
      abilities = {
        { spell = 1291149, name = "Prismatic Aegis", sev = "High", say = { all = "Shield on Astraea: burn it now" } },
        { spell = 1313330, name = "Arcane Bloom", sev = "High", say = { all = "Bloom: wait for the dispel", healer = "Dispel Arcane Bloom now" } },
        { spell = 1291147, name = "Phasic Rend", who = TANK, sev = "High", say = { tank = "Swap at 2 stacks" } },
        { spell = 1290793, name = "Chaos Brand", who = TANK, sev = "Medium", say = { tank = "Move out of the fire pools" } },
        { spell = 1290729, name = "Fel Kindling", sev = "Medium", say = { healer = "Dispel Fel Kindling" } },
        { spell = 1291080, name = "Boulder Toss", sev = "Medium", say = { all = "Knockback: back to a wall" } },
        { spell = 1291107, name = "Avalanche Wave", sev = "Medium", say = { all = "Knockback on everyone: back to a wall" } },
        { spell = 1313152, name = "Curse of the Mountain", sev = "Medium", say = { healer = "Decurse within 5 s" } },
      },
      targets = { "Astraea", "Vaelorian", "Basaltus" },
      note = "Guides only (H206). 16 Dec hotfix: each boss 40% less health. instant-carry's \"no named adds\" is rejected: three other guides and Blizzard's hotfix name all three bosses.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "sylvestris", name = "Sylvestris Dusksong", match = { "sylvestris dusksong", "sylvestris", "stormwraith" },
      wing = "verdant", tanks = 2, healers = 4, marks = { { 80, "shield swaps" }, { 60, "both active" } },
      needs = { { job = "curse", why = "remove Ruination within 15 s (H206)", min = 2 } },
      short = "Huntress and her storm bird, one shared health bar. Stand 11 yards apart all fight. Hit whoever has no Elune's Grace.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "One health bar. Stand 11 yd apart all fight. Hit only the one without Elune's Grace: bird to 80%, her to 60%, then both.",
        tank = "Swap during Charged Shot, wall behind you. Below 60% one tank each.",
        healer = "Decurse Ruination within 15 s. Stay 11 yd from everyone.",
        melee = "11 yd apart around the target. Stop on a shielded target.",
        ranged = "11 yd apart. Out of Rain of Arrows at once." },
      kills = "No pulls in your logs yet. Guides: Ricochet bouncing through stacked players, Ruination not removed in time, damage into Elune's Grace.",
      plan = {
        "Sylvestris and Stormwraith share one health bar (Everlasting Bond).",
        "Elune's Grace cuts damage taken by 99%: from 100% to 80% it is on Stormwraith, from 80% to 60% on Sylvestris, below 60% on neither (two guides; one says 75 / 50). Hit the one without it.",
        "Ricochet bounces to up to 20 players: everyone 11 yards apart, all fight.",
        "Rain of Arrows: step out of it. Charged Shot (4 s cast) knocks the tank back: tanks swap during the cast, tank with a wall behind.",
        "Ruination is a curse that hurts a lot after 15 s: remove it before then.",
        "Below 60% both are active: one tank each. Storm Leap slows everyone within 10 yards of where it lands.",
      },
      roles = {
        tank = { "Swap during Charged Shot (4 s cast); keep a wall or pillar behind you.", "Below 60%: one tank each. Rupture is a bleed you can't remove." },
        healer = { "Remove Ruination within 15 s.", "Stay 11 yards from everyone (Ricochet)." },
        melee = { "Spread around the active target, 11 yards apart.", "Stop hitting a target with Elune's Grace." },
        ranged = { "11 yards apart, all fight.", "Out of Rain of Arrows at once." },
      },
      lead = {
        win = "Spread 11 yards, hit only the one without Elune's Grace, remove every Ruination in time.",
        say = { "Sylvestris and the storm bird share one health bar.", "One: stand 11 yards apart, all fight.",
          "Two: only hit the one without the shield. Bird first, her from 80, both from 60.",
          "Three: healers remove Ruination within 15 seconds. Tanks swap on Charged Shot.", "Spread out now." },
        check = { "Everyone spread 11 yards apart", "Two decursers named", "Tanks: swap on Charged Shot, wall behind you",
          "Damage dealers know the order: bird to 80%, Sylvestris to 60%, then both" },
        jobs = { { "Tank 1", "Sylvestris, wall behind" }, { "Tank 2", "takes over on Charged Shot, the bird below 60%" },
          { "Healer 1", "removes Ruination" }, { "Healer 2", "the tanks" } },
        calls = {
          { "Whole fight", "people bunched up", "Spread, eleven yards", "Ricochet bounces to up to 20 players" },
          { "80% health", "the shield moving to Sylvestris", "Swap to the bird", "she takes 99% less damage now" },
          { "60% health", "both without a shield", "Both now, one tank each", "both are active and both hit hard" },
          { "Charged Shot cast", "the 4 s cast bar", "Swap", "it knocks the tank back" } },
        deaths = {
          { "Ricochet (guides)", "Spread, eleven yards", "give everyone a spot; melee on different sides" },
          { "Ruination (guides)", "Decurse Ruination", "two decursers, each watching half the raid" } },
      },
      avoid = {
        ["ricochet"] = "Stand 11+ yards from everyone so the arrow can't bounce.",
        ["rain of arrows"] = "Step out of the arrow rain at once.",
        ["storm leap"] = "Move away from where the bird lands (10 yards).",
        ["ruination"] = "Ask for the decurse before 15 s.",
      },
      abilities = {
        { spell = 1272794, name = "Elune's Grace", sev = "High", say = { all = "99% less damage: hit the other one" } },
        { spell = 1272758, name = "Ricochet", sev = "High", say = { all = "Spread 11 yd: it bounces" } },
        { spell = 1272973, name = "Ruination", sev = "High", say = { all = "Curse: decurse before 15 s", healer = "Decurse Ruination" } },
        { spell = 1272771, name = "Charged Shot", who = TANK, sev = "Medium", say = { tank = "Swap during the cast, wall behind" } },
        { spell = 1272606, name = "Rain of Arrows", sev = "Medium", say = { all = "Step out of the arrows" } },
        { spell = 1272962, name = "Storm Leap", sev = "Medium", say = { all = "10 yd slow where the bird lands" } },
        { spell = 1272982, name = "Rupture", who = TANK, sev = "Low", say = { tank = "Bleed you can't remove" } },
      },
      targets = { "Stormwraith", "Sylvestris Dusksong" },
      note = "Guides only (H206). Stage marks 80 / 60 from kovarel + talentsforever (skycoach says 75 / 50). Spread: 10 yd (two guides) or 11 yd (one): the larger is used.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "gloomlurker", name = "Old Gloomlurker", match = { "old gloomlurker", "gloomlurker", "foglurker" }, wing = "undergrove",
      tanks = 2, healers = 5,
      short = "Fog beast in a lake. Fight in the water. Each Mist-Forgotten Horror dies within 20 s, pulled 30 yards from the boss. Off-tank taunts after Mournful Blow.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Stay in the water. Horror spawns: everyone on it, kill it in 20 s, 30+ yd from the boss. Ranged beyond 30 yd when you can.",
        tank = "Mournful Blow resets threat: the other tank taunts at once. Drag the boss away from each Horror. Tank 2 holds the Foglurker.",
        healer = "One healer on the Foglurker tank. Writhing Agony hits the raid until the Horror dies.",
        melee = "Swap to each Horror the moment it shows.",
        ranged = "Find the Horror in the fog and kill it first. Beyond 30 yd for Gruesome Wail when you can." },
      kills = "No pulls in your logs yet. Guides: Writhing Agony while a Horror lives, Gruesome Wail on players inside 30 yards.",
      plan = {
        "The tank goes into the water first; stay in the water all fight: leaving it resets the boss.",
        "Fog hides anything more than about 24 yards away. Ranged and healers stay close enough to see.",
        "Beseech the Mists brings a Mist-Forgotten Horror; while it lives the raid takes Writhing Agony. Pull it 30+ yards from the boss (Renewing Fog heals it 10% a second near him) and kill it within 20 s.",
        "Mournful Blow knocks the tank back and sets threat to zero: the other tank taunts at once.",
        "Gruesome Wail hits everyone within 30 yards about every 15 s (guide): ranged and healers stand beyond 30 yards when they can.",
        "Tank 2 also holds the Foglurker away from the raid; one healer on that tank.",
      },
      roles = {
        tank = { "Mournful Blow resets threat to zero: the other tank taunts at once.", "Drag the boss away from each Horror (Renewing Fog heals it)." },
        healer = { "Five healers; one on the Foglurker tank.", "Writhing Agony hits the raid until the Horror dies." },
        melee = { "Swap to each Horror the moment it shows; it dies within 20 s." },
        ranged = { "Find the Horror in the fog and kill it first.", "Stand beyond 30 yards for Gruesome Wail when you can." },
      },
      lead = {
        win = "Every Horror dies within 20 seconds, far from the boss, and the tanks taunt after every Mournful Blow.",
        say = { "Old Gloomlurker. Stay in the water, all fight.", "One: a Horror spawns. Everyone on it, kill it in 20 seconds.",
          "Two: tanks pull the boss 30 yards away from the Horror, or it heals.",
          "Three: Mournful Blow resets threat. Other tank taunts at once.", "Ranged beyond 30 yards when you can. Go." },
        check = { "Tank 1 goes into the water first", "Tank 2 knows: taunt after Mournful Blow, hold the Foglurker",
          "Five healers, one on the Foglurker tank", "Nature Protection Potions in bags" },
        jobs = { { "Tank 1", "the boss, away from each Horror" }, { "Tank 2", "the Foglurker, and taunts after Mournful Blow" },
          { "Healer 1", "the Foglurker tank" }, { "Damage dealers", "every Horror first" } },
        calls = {
          { "Any time", "a Horror in the fog", "Horror, all on it", "the raid takes Writhing Agony until it dies" },
          { "Any time", "the Horror near the boss", "Pull the boss away", "Renewing Fog heals the Horror 10% a second" },
          { "Any time", "the tank knocked back", "Taunt", "Mournful Blow sets threat to zero" } },
        deaths = {
          { "Writhing Agony (guides)", "Horror, all on it", "name two ranged who call where the Horror is" },
          { "Gruesome Wail (guides)", "Ranged out of thirty", "ranged and healers stand beyond 30 yards when they can" } },
      },
      avoid = {
        ["gruesome wail"] = "Stand more than 30 yards from the boss when you can.",
        ["writhing agony"] = "Kill the Horror: it stops when the Horror dies.",
        ["mournful blow"] = "Other tank: taunt at once.",
      },
      abilities = {
        { spell = 1315307, name = "Beseech the Mists", sev = "High", say = { all = "Horror: kill it within 20 s" } },
        { spell = 1289927, name = "Renewing Fog", sev = "Medium", say = { all = "Horror heals near the boss", tank = "Drag the boss 30+ yd away" } },
        { spell = 1306438, name = "Mournful Blow", who = TANK, sev = "High", say = { tank = "Threat reset: other tank taunts" } },
        { spell = 1271848, name = "Gruesome Wail", sev = "Medium", say = { all = "30 yd blast: ranged stay out" } },
        { spell = 1271816, name = "Unnerving Mist", sev = "Low", say = { all = "Fog: about 24 yd sight" } },
      },
      pots = { { 13458, "Greater Nature Protection Potion" } },
      targets = { "Mist-Forgotten Horror", "Old Gloomlurker" },
      note = "Guides only (H206). Mournful Blow's threat reset is in your client's spell text (VERIFIED-LOCAL). 16 Dec hotfix: Horrors 30% less health, Writhing Agony every 3 s (was 2).",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "gharalis", name = "Gharalis the Abyssal", match = { "gharalis the abyssal", "gharalis" }, wing = "undergrove",
      tanks = 2, healers = 4, tankSwap = "hit",
      short = "Lake beast possessed by Kathris. Spread for Rotting Spit, tanks swap on Vicious Bite. At 0% Kathris comes out for about 30 s: push her below 40%.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Spread, out of green pools. Tanks swap every bite. At 0% Kathris comes out for ~30 s: all cooldowns, push her below 40%.",
        tank = "Swap after each Vicious Bite (20 s bleed).",
        healer = "Raid damage from Boiling Scream. Top everyone before the 8 s stun after Kathris.",
        melee = "Spread around her, out of pools. Cooldowns when Kathris comes out.",
        ranged = "Spread, out of pools. Cooldowns on Kathris: push her below 40%." },
      kills = "No pulls in your logs yet. Guides: Rotting Spit on stacked players, Vicious Bite bleeds, the stun at the end of stage 2.",
      plan = {
        "Everyone spreads: Rotting Spit hits everyone near where it lands and leaves pools for 40 s. Step out of pools.",
        "Vicious Bite: a big hit and a 20 s bleed you can't remove. Tanks swap after each bite.",
        "Boiling Scream hurts the whole raid and adds a bleed. Reeking Miasma slows: jump into the water that isn't bubbling to clear it (guide).",
        "At 0% Kathris comes out for about 30 s and Gharalis takes 20% more damage (Unstable Possession). All cooldowns: push Kathris below 40%, three guides say that health carries into her own fight.",
        "Piercing Wail stuns the raid for 8 s at the end of that window: healers top everyone before it.",
      },
      roles = {
        tank = { "Swap after each Vicious Bite: the bleed lasts 20 s and can't be removed." },
        healer = { "Raid damage from Boiling Scream and its bleed.", "Top the raid before Piercing Wail (8 s stun)." },
        melee = { "Spread around her; out of the Rotting Spit pools.", "Cooldowns when Kathris comes out." },
        ranged = { "Spread. Step out of pools.", "Cooldowns when Kathris comes out: push her below 40%." },
      },
      lead = {
        win = "Spread, tanks swap on the bite, and every cooldown on Kathris when she comes out.",
        say = { "Gharalis. Spread out all fight, step out of the green pools.", "Tanks swap after every bite.",
          "At zero percent Kathris comes out for about 30 seconds. Every cooldown, push her below 40.",
          "Healers, top everyone before the stun at the end.", "Spread out now." },
        check = { "Tanks agree: swap after every bite", "Everyone spread", "Cooldowns and potions saved for Kathris", "Healers know the 8 s stun comes after Kathris" },
        jobs = { { "Tank 1", "starts on Gharalis" }, { "Tank 2", "taunts after each bite, then Kathris" },
          { "Healer 1", "the bleeding tank" }, { "Healer 2", "raid damage, top-up before the stun" } },
        calls = {
          { "Any time", "people bunched up", "Spread", "Rotting Spit hits everyone where it lands" },
          { "After every bite", "the bite on the tank", "Swap", "the 20 s bleed can't be removed" },
          { "0% health", "Kathris coming out", "Kathris, all cooldowns now", "her health carries into her fight" } },
        deaths = {
          { "Rotting Spit (guides)", "Spread", "give everyone a spot before the pull" },
          { "Piercing Wail stun (guides)", "Top everyone, stun coming", "healers top the raid as the Kathris window ends" } },
      },
      avoid = {
        ["rotting spit"] = "Spread out and step out of the pools it leaves.",
        ["vicious bite"] = "Tanks swap after each bite.",
        ["reeking miasma"] = "Jump into water that isn't bubbling to clear it.",
      },
      abilities = {
        { spell = 1263726, name = "Rotting Spit", sev = "High", say = { all = "Spread; out of the pools" } },
        { spell = 1263129, name = "Vicious Bite", who = TANK, sev = "High", say = { tank = "Bite: swap after each one" } },
        { spell = 1263086, name = "Boiling Scream", sev = "Medium", say = { all = "Raid damage + bleed", healer = "Raid heal" } },
        { spell = 1298627, name = "Reeking Miasma", sev = "Low", say = { all = "Slowed: jump into calm water" } },
        { spell = 1287664, name = "Unstable Possession", sev = "High", say = { all = "Kathris out: all cooldowns" } },
        { spell = 1287735, name = "Piercing Wail", sev = "High", say = { all = "8 s raid stun", healer = "Top everyone before it" } },
      },
      targets = { "Kathris the Haunted", "Gharalis the Abyssal" },
      note = "Guides only (H206). Rotting Spit's school is Nature in two sources and Shadow in two: the tactic (spread) is the same, so it isn't stated.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "kathris", name = "Kathris the Haunted", match = { "kathris the haunted", "kathris" }, wing = "undergrove",
      tanks = 2, healers = 5, tankSwap = "hit", marks = { { 30, "souls" }, { 20, "souls" }, { 10, "souls" } },
      needs = { { job = "curse", why = "decurse Tortured Mind at once or the player is mind-controlled (H206)", min = 2 },
        { job = "interrupt", why = "kick every Shriek (H206)", min = 3 } },
      short = "The spirit from Gharalis. Swap on every Shrouding Bolt, kick every Shriek, decurse Tortured Mind, don't dispel Soul Rip. At 30, 20 and 10% kill the souls before they reach her.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Tanks swap every bolt. Kick every Shriek. Decurse Tortured Mind at once; never dispel Soul Rip. At 30, 20 and 10% kill the souls flying to her.",
        tank = "Swap after every Shrouding Bolt. Fear protection on you.",
        healer = "Decurse Tortured Mind at once. Leave Soul Rip alone. Group heal ready at 30, 20 and 10%.",
        melee = "Kick every Shriek in order. Kill souls at 30, 20 and 10%.",
        ranged = "Kill the souls before they reach her; area damage when they bunch up." },
      kills = "No pulls in your logs yet. Guides: Malady when souls reach her, a mind-controlled raider (Tortured Mind), reflex dispels of Soul Rip.",
      plan = {
        "Shrouding Bolt on the tank: each stack makes the next hit harder. Tanks swap after each bolt.",
        "Shriek: interrupt every cast (kick rotation).",
        "Tortured Mind (curse) on several players: decurse at once. If it runs out the player is mind-controlled.",
        "Soul Rip: never dispel it. Dispelling hurts the dispeller and sends a Phantasm to her; left alone it stuns briefly and leaves a Fragmented Soul.",
        "At 30%, 20% and 10% she channels Soul Tether: every Fragmented Soul flies to her. Each one that arrives hits the whole raid (Malady). Kill souls on the way.",
        "Aura of Fear around her: tanks and healers keep fear protection; melee stand at max range.",
      },
      roles = {
        tank = { "Swap after every Shrouding Bolt.", "Fear protection on you (Aura of Fear)." },
        healer = { "Decurse Tortured Mind at once.", "Leave Soul Rip alone.", "Group heal ready at 30, 20 and 10% (Malady)." },
        melee = { "Kick every Shriek (rotation).", "Kill souls flying to her at 30, 20 and 10%." },
        ranged = { "Kill the souls before they reach her.", "Area damage on souls when they bunch up." },
      },
      lead = {
        win = "Tanks swap on every bolt, every Shriek is kicked, curses go fast, Soul Rip is left alone and souls die before they reach her.",
        say = { "Kathris. Four rules.", "One: tanks swap after every Shrouding Bolt. Two: kick every Shriek, in order.",
          "Three: decurse Tortured Mind at once. Never dispel Soul Rip.",
          "Four: at 30, 20 and 10 percent, souls fly to her. Kill them on the way.", "Kick order is in chat. Go." },
        check = { "Kick order for Shriek posted (3 kickers)", "Two decursers named", "Healers know: never dispel Soul Rip",
          "Fear protection on tanks and healers", "Shadow Protection Potions in bags" },
        jobs = { { "Tank 1", "starts on Kathris" }, { "Tank 2", "taunts after each bolt" },
          { "Kickers", "every Shriek, in order" }, { "Healer 1", "decurses Tortured Mind" }, { "Ranged", "souls at 30, 20 and 10%" } },
        calls = {
          { "After every bolt", "the bolt on the tank", "Swap", "each stack makes the next bolt hit harder" },
          { "Any time", "a Shriek cast", "Kick", "it hits everyone and locks casting" },
          { "Any time", "Tortured Mind on players", "Decurse now", "when it ends the player is mind-controlled" },
          { "30, 20, 10% health", "souls flying to her", "Souls, kill them now", "each soul that arrives hits the whole raid" } },
        deaths = {
          { "Malady (guides)", "Souls, kill them now", "ranged switch to souls the moment the tether starts; area damage when they bunch up" },
          { "A mind-controlled raider (guides)", "Decurse now", "two decursers, each watching half the raid" },
          { "Soul Rip dispels (guides)", "Leave Soul Rip", "healers turn off any auto-dispel on Soul Rip" } },
      },
      avoid = {
        ["malady"] = "Kill the souls before they reach Kathris.",
        ["shriek"] = "Kick it: every cast.",
        ["tortured mind"] = "Get decursed at once.",
        ["soul rip"] = "Don't dispel it.",
        ["fractured soul"] = "Hits for 15% of health: stay topped.",
      },
      abilities = {
        { spell = 1269404, name = "Shrouding Bolt", who = TANK, sev = "High", say = { tank = "Bolt: swap after each one" } },
        { spell = 1269546, name = "Shriek", sev = "High", say = { all = "Kick it", healer = "Raid damage if missed" } },
        { spell = 1289435, name = "Tortured Mind", sev = "High", say = { all = "Curse: get decursed", healer = "Decurse now" } },
        { spell = 1269555, name = "Soul Rip", sev = "Medium", say = { all = "Leave it: don't dispel" } },
        { spell = 1270498, name = "Soul Tether", sev = "High", say = { all = "Souls fly to her: kill them" } },
        { spell = 1294620, name = "Aura of Fear", sev = "Medium", say = { all = "Fear near her: max range" } },
      },
      pots = { { 13459, "Greater Shadow Protection Potion" } },
      targets = { "Fragmented Soul", "Kathris the Haunted" },
      note = "Guides only (H206). 16 Dec hotfix: 20% less health, souls 80% less health, Tortured Mind on 5 players (was 7).",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "anara", name = "Anara Chillwind", match = { "anara chillwind", "anara", "priestess of the eclipse" }, wing = "peaks",
      tanks = 2, healers = 5, tankSwap = "hit",
      needs = { { job = "magic", why = "dispel Lunar / Umbral Fire and the marks, only away from the raid (H206)", min = 2 } },
      short = "Moon priestess, Arcane then Shadow. Tanks swap on each Fire and walk 20 yards out. Carry marks to the edge. Stop on her shield. Never fall into a void or the Singularity.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Fire tank and marked players walk out before dispels. Never touch a black void or the Singularity. Shield on her: stop damage.",
        tank = "Swap on every Fire and walk 20 yd from everyone with it.",
        healer = "Dispel Fire and marks only away from the raid. Top up before Starfall and Cascade.",
        melee = "Marked: edge first. Stop on the Bulwark shield.",
        ranged = "Marked: carry it to the far edge. Run against the Singularity's pull." },
      kills = "No pulls in your logs yet. Guides: falling into an Umbral void or the Singularity (instant death), Fire dispelled inside the raid.",
      plan = {
        "Two phases take turns: Lunar (Arcane) and Umbral (Shadow).",
        "Lunar / Umbral Fire on the tank: tanks swap; the debuffed tank walks 20 yards from everyone before it ends or is dispelled.",
        "Lunar Mark and Umbral Mark on 3 players: walk to the outer edge before it is removed. Lunar leaves a slowing star; Umbral leaves a void that kills on touch.",
        "Starfall: stars land on random players. Stay apart.",
        "Lunar Cascade and Singularity: she goes to the middle. Cascade knocks everyone back; the Singularity pulls and kills anyone who falls in. Run against the pull; hide behind the ramp behind her (guide).",
        "Astral / Umbral Bulwark: a shield before the phase change. Stop hitting her while it holds.",
      },
      roles = {
        tank = { "Swap on every Fire; walk 20 yards from everyone with it.", "Swap back when it ends." },
        healer = { "Dispel Fire and marks only when the player is away from the raid.", "Top the raid before Starfall and Cascade." },
        melee = { "Marked: walk to the edge first.", "Stop on the Bulwark shield." },
        ranged = { "Marked: carry it to the far edge.", "Run against the Singularity's pull." },
      },
      lead = {
        win = "Fire and marks go to the edge before they come off, nobody touches a void or the Singularity, and nobody hits the shield.",
        say = { "Anara. Moon, then shadow, again and again.", "One: tanks swap on every Fire and walk 20 yards out with it.",
          "Two: marked? Walk to the edge before you get dispelled. Never touch a black void.",
          "Three: Singularity in the middle, run away from it. Shield on her, stop hitting.", "Spread out now." },
        check = { "Tanks agree: swap on every Fire", "Two dispellers: only away from the raid", "Everyone knows: black voids and the Singularity kill",
          "Arcane and Shadow Protection Potions in bags", "Five healers" },
        jobs = { { "Tank 1", "starts on Anara" }, { "Tank 2", "taunts on each Fire" },
          { "Healer 1", "dispels Fire when the tank is 20 yards out" }, { "Healer 2", "dispels marks at the edge" },
          { "Damage dealers", "stop on the Bulwark" } },
        calls = {
          { "Any time", "Fire on the tank", "Swap, Fire tank out", "it blows up on everyone within range when it ends" },
          { "Any time", "marks on players", "Marks to the edge", "the void left by an Umbral Mark kills on touch" },
          { "Any time", "her moving to the middle", "Singularity, run out", "falling in kills" },
          { "Phase change", "a shield on her", "Stop damage", "the shield drains mana and wastes damage" } },
        deaths = {
          { "Singularity / Umbral void (guides)", "Singularity, run out", "everyone runs against the pull; marks go to the edge first" },
          { "Lunar / Umbral Expulsion (guides)", "Swap, Fire tank out", "no dispel of Fire until the tank is 20 yards out" } },
      },
      avoid = {
        ["singularity"] = "Run against the pull; never fall in.",
        ["umbral collapse"] = "Never touch the black void.",
        ["lunar expulsion"] = "Fire tank: 20 yards from everyone.",
        ["umbral expulsion"] = "Fire tank: 20 yards from everyone.",
        ["starfall"] = "Stay apart: stars hit 3 yards around.",
        ["collapsing star"] = "Move out of the slowing star.",
      },
      abilities = {
        { spell = 1293989, name = "Singularity", sev = "High", say = { all = "Run against the pull: falling in kills" } },
        { spell = 1271352, name = "Umbral Mark", sev = "High", say = { all = "Marked: edge first; its void kills" } },
        { spell = 1271351, name = "Lunar Mark", sev = "Medium", say = { all = "Marked: edge first", healer = "Dispel at the edge" } },
        { spell = 1270650, name = "Lunar Fire", who = TANK, sev = "High", say = { tank = "Fire: swap, walk 20 yd out" } },
        { spell = 1270651, name = "Umbral Fire", who = TANK, sev = "High", say = { tank = "Fire: swap, walk 20 yd out" } },
        { spell = 1288388, name = "Lunar Cascade", sev = "Medium", say = { all = "Knockback from the middle" } },
        { spell = 1286114, name = "Starfall", sev = "Medium", say = { all = "Stay apart" } },
        { spell = 1271632, name = "Astral Bulwark", sev = "Medium", say = { all = "Shield: stop damage" } },
      },
      pots = { { 13461, "Greater Arcane Protection Potion" }, { 13459, "Greater Shadow Protection Potion" } },
      targets = { "Anara Chillwind" },
      note = "Guides only (H206). Lunar Mark: 3 players since 16 Dec (was 6). Fire range 10 yd after 16 Dec (two guides still say 20): 20 is safe for both. Singularity and Lunar Cascade text: VERIFIED-LOCAL.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "minderel", name = "Elder Minderel", match = { "elder minderel", "minderel" }, wing = "peaks", tanks = 2, healers = 5,
      needs = { { job = "tranq", why = "Tranquilizing Shot strips Berserk from the druids (H206)" }, { job = "magic", why = "dispel Lucent Beam (H206)" } },
      short = "Two stages. Stage 1: healers heal the friendly Ala'ro to full while the raid holds the adds. Stage 2: fight Minderel; Fire damage while he is frozen.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Stage 1: healers heal Ala'ro to full, everyone else keeps the adds off them. Lunar Rage: 12 yd apart. Stage 2: Fire cooldowns while he's frozen.",
        tank = "Hold the two Huntresses 30 yd apart. Stage 2: one tank on Minderel.",
        healer = "Stage 1 is yours: heal Ala'ro to full. Dispel Lucent Beam.",
        melee = "Switch to a Huntress on each Lunar Rage, 12 yd from others.",
        ranged = "Druid adds first. Hunter: Tranquilizing Shot on Berserk. Fire casters: cooldowns in the freeze." },
      kills = "No pulls in your logs yet. Guides: Berserk druids not stripped, Lunar Rage on stacked players, Ala'ro not healed fast enough.",
      plan = {
        "Stage 1: heal Ala'ro (friendly) to full health. That starts stage 2. Healers own this; damage dealers hold the adds off them.",
        "Huntresses give nearby allies +15% damage: switch to a Huntress on each Lunar Rage (guide); keep the two Huntresses 30 yards apart.",
        "Berserk Druids about every 60 s (guide): +500% damage for 10 s. A hunter strips it with Tranquilizing Shot.",
        "Lunar Rage hits everyone within 12 yards: stand apart. Lucent Beam: dispel (magic).",
        "Stage 2: Crystallize freezes Minderel for 10 s and he takes 25% more Fire damage: Fire cooldowns then. Cyclone and Moonfire on random players.",
      },
      roles = {
        tank = { "Hold the Huntresses 30 yards apart.", "Stage 2: one tank on Minderel." },
        healer = { "Stage 1 is yours: heal Ala'ro to full.", "Dispel Lucent Beam." },
        melee = { "Switch to a Huntress on each Lunar Rage.", "Stand 12 yards from others during Lunar Rage." },
        ranged = { "Kill the druid adds first (Druids of the Talon).", "Fire casters: cooldowns while he is frozen." },
      },
      lead = {
        win = "Healers fill Ala'ro, the raid holds the adds, Berserk gets stripped, and Fire cooldowns go in the freeze.",
        say = { "Elder Minderel. Two stages.", "Stage one: healers heal Ala'ro to full. Everyone else keeps the adds off the healers.",
          "Berserk on a druid: hunter, Tranquilizing Shot. Lunar Rage: stand 12 yards apart.",
          "Stage two: when he freezes, Fire cooldowns.", "Healers on Ala'ro. Go." },
        check = { "A hunter with Tranquilizing Shot", "Healers know stage 1 is theirs", "Tanks: Huntresses 30 yards apart",
          "Fire casters keep cooldowns for the freeze" },
        jobs = { { "Healers", "heal Ala'ro to full in stage 1" }, { "Tank 1", "Huntress 1" }, { "Tank 2", "Huntress 2, 30 yards away" },
          { "Hunter", "Tranquilizing Shot on Berserk" }, { "Damage dealers", "druids first, then Huntresses" } },
        calls = {
          { "About every 60 s (guide)", "Berserk on a druid", "Tranq the druid", "Berserk is +500% damage for 10 s" },
          { "Any time", "Lunar Rage cast", "Spread, twelve yards", "it hits everyone within 12 yards" },
          { "Stage 2", "Minderel frozen", "Fire cooldowns now", "he takes 25% more Fire damage for 10 s" } },
        deaths = {
          { "Berserk druids (guides)", "Tranq the druid", "name the hunter; a second one as backup" },
          { "Lunar Rage (guides)", "Spread, twelve yards", "give everyone a spot before the pull" } },
      },
      avoid = {
        ["lunar rage"] = "Stand 12+ yards from everyone.",
        ["cyclone"] = "Stay out of its path.",
        ["moonfire"] = "Can't be removed: healers keep you up.",
      },
      abilities = {
        { spell = 1331089, name = "Berserk (druids)", sev = "High", say = { all = "Tranquilizing Shot on the druid" } },
        { spell = 1306794, name = "Lunar Rage", sev = "High", say = { all = "Spread 12 yd" } },
        { spell = 1288490, name = "Lucent Beam", sev = "Medium", say = { healer = "Dispel Lucent Beam" } },
        { spell = 1293889, name = "Crystallize", sev = "Medium", say = { all = "Frozen: Fire cooldowns now" } },
        { spell = 1289916, name = "Cyclone", sev = "Medium", say = { all = "Stunned and 75% less healing taken" } },
        { spell = 1286043, name = "Prismatic Affliction", sev = "Medium", say = { all = "Hits when it ends: get topped" } },
      },
      targets = { "Druid of the Talon", "Elder Minderel" },
      note = "Guides only (H206). Ala'ro first is from a Blizzard post on 17 Dec (via endgametools). Tranquilizing Shot: the Tome drops from Tracker Stillwind (skycoach).",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "stillwind", name = "Tracker Stillwind", match = { "tracker stillwind", "stillwind" }, wing = "peaks",
      tanks = 2, healers = 4, tankSwap = "hit",
      short = "Hunter on a cliff. Sidestep Multi-Shot, keep off the traps, swap on Pierce Armor. In Howling Wind stay on the middle ice: the fall kills.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Fight in the middle. Howling Wind: walk into it, stay on the middle ice (the fall kills). Off traps within 3 s.",
        tank = "Swap on Pierce Armor. Keep him in the middle.",
        healer = "Five players bleed after each Serrated Barb. Stand near the middle.",
        melee = "Sidestep Multi-Shot. Walk into Howling Wind.",
        ranged = "Off traps within 3 s. Stay near the middle ice." },
      kills = "No pulls in your logs yet. Guides: blown off the edge by Howling Wind, Serrated Barb bleeds, frozen in traps.",
      plan = {
        "Fire and frost take turns about every 46 s (one guide): Burning Blade, then Chilling Blade.",
        "Serrated Barb on 5 players: a hit and a 15 s bleed. Healers watch them.",
        "Multi-Shot: sidestep it. Freezing Arrow and Freezing Trap: the traps arm after 3 s, walk off them.",
        "Pierce Armor on the tank (75% less armor for 15 s): tanks swap.",
        "Howling Wind pushes everyone: walk into it and stay on the middle ice. Falling off the cliff kills.",
      },
      roles = {
        tank = { "Swap on Pierce Armor (75% less armor for 15 s).", "Keep him in the middle, away from the edge." },
        healer = { "Five players bleed after each Serrated Barb.", "Stand near the middle for Howling Wind." },
        melee = { "Sidestep Multi-Shot.", "Walk into Howling Wind." },
        ranged = { "Off the traps within 3 s.", "Stay near the middle ice." },
      },
      lead = {
        win = "Nobody falls off in Howling Wind, nobody stands in a trap, tanks swap on Pierce Armor.",
        say = { "Tracker Stillwind. We fight in the middle.", "One: Howling Wind, walk into it, stay on the middle ice. The fall kills.",
          "Two: traps arm after 3 seconds. Walk off them.", "Three: tanks swap on Pierce Armor. Healers watch the five bleeds.",
          "Middle. Go." },
        check = { "Everyone knows where the middle ice is", "Tanks agree: swap on Pierce Armor", "Frost and Fire Protection Potions in bags" },
        jobs = { { "Tank 1", "the boss in the middle" }, { "Tank 2", "taunts on Pierce Armor" },
          { "Healer 1", "the five Serrated Barb bleeds" }, { "Healer 2", "the tanks" } },
        calls = {
          { "Any time", "the wind starting", "Wind, walk to the middle", "falling off the cliff kills" },
          { "Any time", "arrows or traps landing", "Off the traps", "they arm after 3 s and freeze you" },
          { "Any time", "Pierce Armor on the tank", "Swap", "75% less armor for 15 s" } },
        deaths = {
          { "Falls in Howling Wind (guides)", "Wind, walk to the middle", "fight in the middle; nobody stands near the edge" },
          { "Serrated Barb (guides)", "Heal the barbs", "one healer owns the five bleeds" } },
      },
      avoid = {
        ["howling wind"] = "Walk into the wind and stay on the middle ice.",
        ["multi-shot"] = "Sidestep it.",
        ["freezing trap"] = "Walk off the trap within 3 s.",
        ["freezing arrow"] = "Walk off the trap within 3 s.",
        ["pierce armor"] = "Tanks swap.",
      },
      abilities = {
        { name = "Howling Wind", sev = "High", say = { all = "Walk into it: the fall kills" } },
        { name = "Serrated Barb", sev = "Medium", say = { all = "Bleed on 5 players", healer = "Heal the barbs" } },
        { name = "Freezing Trap", sev = "Medium", say = { all = "Off the trap within 3 s" } },
        { name = "Multi-Shot", sev = "Medium", say = { all = "Sidestep it" } },
        { name = "Pierce Armor", who = TANK, sev = "High", say = { tank = "Swap: 75% less armor" } },
      },
      targets = { "Tracker Stillwind" },
      note = "Guides only (H206). The 46 s fire / frost swap is from one guide. 16 Dec hotfix: 30% less health, no more Thrash or Biting Chill, Serrated Barb on 5 (was 6).",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "council", name = "Council of Thorns", match = { "council of thorns", "mave whisperwind", "baelin ashleaf", "lady starsong", "elder sendariel" },
      wing = "final", tanks = 2, healers = 5,
      needs = { { job = "interrupt", why = "kick every Tranquility (H206)", min = 3 }, { job = "tranq", why = "Tranquilizing Shot on Baelin's enrage (H206)" },
        { job = "magic", why = "dispel Lady Starsong's Moonfire (H206)" } },
      short = "Four druids. Kick every Tranquility, strip Baelin's enrage, dispel Moonfire. Hold Sendariel and her Treants away from the raid.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Kick every Tranquility. Hunter strips Baelin's enrage. Dispel Moonfire. Sendariel and her Treants stay away from the raid. Out of Hurricane.",
        tank = "Tank 1: Sendariel and the Treants, away from the raid. Tank 2: Baelin.",
        healer = "Dispel Lady Starsong's Moonfire. Hurricane and Insect Swarm hit the raid.",
        melee = "Kick every Tranquility in order. Out of Hurricane.",
        ranged = "Hunter: Tranquilizing Shot on Baelin's enrage. Out of Hurricane." },
      kills = "No pulls in your logs yet. Guides: a Tranquility that went through, Baelin enraged, Hurricane on the raid.",
      plan = {
        "Four bosses: Mave Whisperwind, Baelin Ashleaf, Lady Starsong, Elder Sendariel.",
        "Tranquility heals them: kick every cast (rotation of 3).",
        "Baelin enrages: a hunter removes it with Tranquilizing Shot.",
        "Lady Starsong's Moonfire: dispel it. Mass Insect Swarm hits 5 players.",
        "Sendariel: Force of Nature (Treants), Hurricane, Barkskin. One guide holds her and the Treants on the west platform with the raid 60 yards east; another kills the Treants. Decide before the pull; holding them away works either way.",
        "Starsurge and Arcane Wrath can't be dodged by line of sight any more (16 Dec).",
      },
      roles = {
        tank = { "Tank 1: Sendariel and the Treants, away from the raid.", "Tank 2: Baelin (Maul hits hard)." },
        healer = { "Dispel Lady Starsong's Moonfire.", "Hurricane and Insect Swarm hit the raid." },
        melee = { "Kick every Tranquility (rotation).", "Stay out of Hurricane." },
        ranged = { "Hunter: Tranquilizing Shot on Baelin's enrage.", "Out of Hurricane." },
      },
      lead = {
        win = "Every Tranquility kicked, Baelin's enrage stripped, Moonfire dispelled, Sendariel's Treants held away from the raid.",
        say = { "Council of Thorns. Four druids.", "One: kick every Tranquility, in order.",
          "Two: hunter, Tranquilizing Shot on Baelin's enrage. Healers dispel Moonfire.",
          "Three: Sendariel and her Treants stay away from us. Out of Hurricane.", "Kick order in chat. Go." },
        check = { "Kick order for Tranquility posted (3 kickers)", "A hunter with Tranquilizing Shot", "Treants: hold or kill, decided",
          "Tank 1 on Sendariel and Treants, Tank 2 on Baelin" },
        jobs = { { "Tank 1", "Sendariel and the Treants, away from the raid" }, { "Tank 2", "Baelin" },
          { "Kickers", "every Tranquility, in order" }, { "Hunter", "Tranquilizing Shot on Baelin" },
          { "Healer 1", "dispels Moonfire" } },
        calls = {
          { "Any time", "a Tranquility cast", "Kick Tranquility", "it heals all four" },
          { "Any time", "Baelin enraged", "Tranq Baelin", "the enrage hits the tank much harder" },
          { "Any time", "a Hurricane", "Out of Hurricane", "it slows and keeps hurting" } },
        deaths = {
          { "Tranquility healed them (guides)", "Kick Tranquility", "three kickers in a fixed order, a backup named" },
          { "Baelin's enrage (guides)", "Tranq Baelin", "name the hunter and a backup" } },
      },
      avoid = {
        ["hurricane"] = "Walk out of the storm.",
        ["mass insect swarm"] = "Healers keep the 5 targets up.",
        ["tranquility"] = "Kick it.",
      },
      abilities = {
        { name = "Tranquility", sev = "High", say = { all = "Kick it" } },
        { name = "Hurricane", sev = "Medium", say = { all = "Walk out" } },
        { name = "Mass Insect Swarm", sev = "Medium", say = { healer = "Heal the 5 targets" } },
        { name = "Maul", who = TANK, sev = "Medium", say = { tank = "Baelin's big hit" } },
        { name = "Starsurge", sev = "Medium", say = { all = "Can't be dodged: healers cover it" } },
      },
      targets = { "Baelin Ashleaf", "Lady Starsong", "Mave Whisperwind", "Elder Sendariel" },
      note = "Guides only (H206). Treants: talentsforever says hold and freeze, never kill; skycoach says kill. The 16 Dec hotfix halved their health. Open until your first pull.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "nythus", name = "Nythus the Dreambound", match = { "nythus the dreambound", "nythus" }, wing = "final", tanks = 2, healers = 4,
      short = "Dream dragon. One player uses Emerald Stasis to stun him: 10 s of double damage, all cooldowns. Break Crushing Brambles before they crush someone.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Break brambles at once. Emerald Stasis stuns him 10 s at double damage: every cooldown and potion then.",
        tank = "Keep him still so the brambles can be reached.",
        healer = "Unstable Dream: spend mana freely for 30 s. Heal the player in the brambles.",
        melee = "Break brambles first. All cooldowns in the 10 s stun.",
        ranged = "Brambles first. All cooldowns in the 10 s stun." },
      kills = "No pulls in your logs yet. Guides: a player crushed by Crushing Embrace, cooldowns used outside the 10 s window.",
      plan = {
        "Crushing Brambles grab a player (Crushing Embrace): destroy the brambles before it ends. They can't be stunned since 16 Dec.",
        "When he reaches full mana he casts Unstable Dream: for 30 s players get much faster mana and +15% haste.",
        "Emerald Stasis: the assigned player communes with the Dream to subdue him. Then Dreamless Waking: he is stunned 10 s and takes double damage. Every cooldown and potion goes in those 10 s.",
        "Breath of Decay, Emerald Lightning and Rootbound Agony hurt the raid: healers spend freely in Unstable Dream.",
      },
      roles = {
        tank = { "Keep him still so the brambles can be reached." },
        healer = { "Unstable Dream: spend mana freely for 30 s.", "Heal the player in Crushing Embrace." },
        melee = { "Break the brambles at once.", "All cooldowns in the 10 s stun." },
        ranged = { "Brambles first.", "All cooldowns in the 10 s stun." },
      },
      lead = {
        win = "Brambles die fast, Emerald Stasis goes on time, and every cooldown lands in the 10 second stun.",
        say = { "Nythus. Two rules.", "One: brambles grab someone? Break them at once.",
          "Two: our Stasis player stuns him for 10 seconds and he takes double damage. Every cooldown and potion goes in then.",
          "Healers, in Unstable Dream spend your mana.", "Save cooldowns for the stun. Go." },
        check = { "One player named for Emerald Stasis, with a backup", "Everyone saves cooldowns and potions for the 10 s stun",
          "Two damage dealers named for brambles" },
        jobs = { { "Stasis player", "communes with the Dream to stun him" }, { "Tank 1", "the boss, still" },
          { "Bramble team", "break brambles at once" }, { "Healers", "spend freely in Unstable Dream" } },
        calls = {
          { "Any time", "brambles on a player", "Brambles, break them", "Crushing Embrace crushes the player" },
          { "Stasis", "him stunned", "Cooldowns now, ten seconds", "he takes double damage for 10 s" },
          { "Full mana", "Unstable Dream on the raid", "Healers, spend mana", "mana comes back fast for 30 s" } },
        deaths = {
          { "Crushing Embrace (guides)", "Brambles, break them", "a named bramble team of two" } },
      },
      avoid = {
        ["crushing embrace"] = "Break the brambles before it ends.",
        ["breath of decay"] = "Healers cover it.",
      },
      abilities = {
        { spell = 1270648, name = "Dreamless Waking", sev = "High", say = { all = "Stunned 10 s: all cooldowns now" } },
        { spell = 1319611, name = "Emerald Stasis", sev = "High", say = { all = "Stasis player: commune now" } },
        { spell = 1270810, name = "Unstable Dream", sev = "Medium", say = { all = "30 s of fast mana and haste", healer = "Spend mana freely" } },
        { name = "Crushing Brambles", sev = "High", say = { all = "Break the brambles" } },
        { name = "Breath of Decay", sev = "Medium", say = { healer = "Raid damage" } },
      },
      targets = { "Crushing Brambles", "Nythus the Dreambound" },
      note = "Guides only (H206). 16 Dec hotfix: 20% less health; brambles 30% less health and can't be stunned.",
    },
    ---------------------------------------------------------------------------------------------------------------------
    {
      key = "wildking", name = "The Wild King", match = { "the wild king", "wild king", "valdrus blackthorne" }, wing = "final",
      tanks = 2, healers = 5, tankSwap = "hit", marks = { { 85, "Dreamfall" }, { 65, "spirits" }, { 45, "Wild Form" } },
      short = "Last boss. He changes form every 30-40 s. Never stand in Assimilation pools. From ~65% spirits come every 8 s: kill or spread. Burn Wild Form at ~45%.",
      -- raid chat (user 2026-12-22: "a small description with basic what to do base on roles so I can paste in raid chat"): one line each, from the plan / roles above
      chat = { all = "Never stand in a pool: it heals him. From 65% spirits every 8 s: kill them, spread. From 45%: burn, all cooldowns.",
        tank = "Swap on Dire Laceration (halves healing). Fear protection for raven form.",
        healer = "Dreamfall hits everyone; Dire Laceration halves the tank's healing. Out of pools.",
        melee = "Spread in lizard form. Break Silken Tombs in spider form.",
        ranged = "Kill Wild Spirits before they reach the raid. 30+ yd away in raven form." },
      kills = "No pulls in your logs yet. Guides: Assimilation pools healing him, Wild Spirits detonating in the raid, Dire Laceration stacks on a tank.",
      plan = {
        "He changes form every 30-40 s (guides say 30 or 40). Spider: Silken Tomb, break people out. Raven: Dreadful Screech fears everyone within 30 yards. Thunder Lizard: Savage Slam and Chain Lightning, spread.",
        "Dire Laceration on the tank: a bleed that halves healing taken. Tanks swap on it.",
        "From ~85%: Dreamfall hits the whole raid now and then.",
        "From ~65%: Convoke the Spirits sends a Wild Spirit every 8 s that closes in and detonates. Ranged kill them; everyone spread.",
        "Assimilation pools hurt you and heal him: never stand in one.",
        "At ~45% Wild Form (15 s cast). Then Crown of the Heavens turns Convoke, Assimilation and Dreamfall on together until the end: it's a burn.",
      },
      roles = {
        tank = { "Swap on Dire Laceration: it halves your healing.", "Raven form: you're in fear range, keep fear protection." },
        healer = { "Dreamfall hits everyone; Dire Laceration halves healing on the tank.", "Out of Assimilation pools." },
        melee = { "Spread in lizard form (Chain Lightning).", "Break Silken Tombs in spider form." },
        ranged = { "Kill Wild Spirits before they reach the raid.", "Stay more than 30 yards away in raven form." },
      },
      lead = {
        win = "Nobody stands in a pool, spirits die before they detonate, tanks swap on Laceration, and the raid burns from 45%.",
        say = { "The Wild King. He changes form every half minute.", "One: never stand in a pool. It heals him.",
          "Two: from 65 percent spirits fly in every 8 seconds. Ranged kill them, everyone spread.",
          "Three: tanks swap on Dire Laceration. At 45 percent it's a burn: every cooldown.", "Spread out now." },
        check = { "Tanks agree: swap on Dire Laceration", "Two ranged named for Wild Spirits", "Fear protection for raven form",
          "Cooldowns and potions saved for 45%", "Nature Protection Potions in bags" },
        jobs = { { "Tank 1", "starts on the king" }, { "Tank 2", "taunts on Laceration" },
          { "Spirit team", "kill Wild Spirits before they detonate" }, { "Healers", "Dreamfall, the tank's halved healing" },
          { "Damage dealers", "all cooldowns from 45%" } },
        calls = {
          { "Any time", "a pool under people", "Out of the pool", "it heals him" },
          { "65% health", "spirits flying in", "Spirits, kill them, spread", "they detonate on the raid" },
          { "Raven form", "him turning into a raven", "Ranged out of thirty", "Dreadful Screech fears everyone within 30 yards" },
          { "45% health", "Wild Form cast", "Burn, all cooldowns now", "after this everything runs at once until he dies" } },
        deaths = {
          { "Assimilation (guides)", "Out of the pool", "everyone moves out the moment a pool forms under them" },
          { "Wild Spirit detonations (guides)", "Spirits, kill them, spread", "two ranged on spirits only, from 65%" } },
      },
      avoid = {
        ["assimilation"] = "Never stand in the pools: they heal him.",
        ["detonate"] = "Kill the spirit or spread before it reaches you.",
        ["dreadful screech"] = "Stay more than 30 yards from him in raven form.",
        ["chain lightning"] = "Spread in lizard form.",
        ["dire laceration"] = "Tanks swap.",
      },
      abilities = {
        { spell = 1269532, name = "Assimilation", sev = "High", say = { all = "Out of the pool: it heals him" } },
        { spell = 1269047, name = "Convoke the Spirits", sev = "High", say = { all = "Spirits every 8 s: kill them, spread" } },
        { spell = 1269603, name = "Dire Laceration", who = TANK, sev = "High", say = { tank = "Halves your healing: swap" } },
        { spell = 1269585, name = "Dreadful Screech", sev = "Medium", say = { all = "Fear within 30 yd" } },
        { spell = 1269150, name = "Wild Form", sev = "High", say = { all = "Burn from here, all cooldowns" } },
        { name = "Dreamfall", sev = "Medium", say = { healer = "Raid damage" } },
      },
      pots = { { 13458, "Greater Nature Protection Potion" } },
      targets = { "Wild Spirit", "The Wild King" },
      note = "Guides only (H206). Convoke and Dire Laceration text: VERIFIED-LOCAL. 16 Dec hotfix: 40% less health (corrected 17 Dec), Dreamfall 60% weaker. Form timing 30 s (skycoach) or 40 s (talentsforever).",
    },
  },
})

-- D-368 (user: "Build both", after research H239): timers for all 13 bosses from wowforeverprogress.com "tactics" pages, measured
-- from 10-11 public Warcraft Logs kills each (17-24 Dec, after the 16 Dec nerfs; read 2026-12-26). SECONDARY, but the same pages'
-- Chillhowl numbers match your own logs (H183), so they replace D-293's "no timers" until your own Hyjal pulls are measured.
-- { name, first cast (s), every (s) or nil = once, severity, who, say }. Casts every 6 s or less are left out (alert budget, raid
-- plan step 2), except the start of one that matters ("starts" lines). Card text / spell / who come from the abilities above.
local T = TANK
local PUBLIC = {
  bandalar = { { "Wild Slash", 14, 20, "High", T }, { "Force of Nature", 21, 51, "Medium" }, { "Lunar Guidance", 44, 63, "Low", nil, { all = "Baelin Ashleaf buffs Bandalar" } },
    { "Entangling Roots", 49, 61, "Medium" }, { "Heaven's Wrath", 52, 61, "High" } },
  decay = { { "Putrid Strike", 8, 13, "Medium", T, { tank = "Tank hit" } }, { "Mycosis", 11, 12, "High" }, { "Rotting Breath", 16, 19, "High", T },
    { "Spore Explosion", 33, 44, "High" } },
  battalion = { { "Chaos Brand", 7, 23, "Low" }, { "Fel Kindling", 15, 204, "Medium" }, { "Curse of the Mountain", 59, 16, "Low" },
    { "Boulder Toss", 66, nil, "High", nil, { all = "Basaltus starts Boulder Toss (every ~3 s)" } }, { "Avalanche Wave", 81, 30, "Medium" },
    { "Phasic Rend", 132, 9, "Medium", T }, { "Arcane Bloom", 137, 6, "Low" }, { "Prismatic Aegis", 155, 92, "High" } },
  sylvestris = { { "Ricochet", 13, 11, "High" }, { "Charged Shot", 16, 18, "Medium", T }, { "Rain of Arrows", 25, 23, "Medium" },
    { "Storm Leap", 70, 16, "High" }, { "Rupture", 70, 11, "Medium", T }, { "Ruination", 72, 24, "Medium" },
    { "Lightning Aura", 119, nil, "Medium", nil, { all = "Stormwraith's aura: stay 10+ yd from it" } } },
  gloomlurker = { { "Gruesome Wail", 19, 18, "High" }, { "Beseech the Mists", 33, 44, "Medium" },
    { "Writhing Agony", 33, 44, "High", nil, { all = "Whole raid hurts for ~19 s", healer = "Raid damage ~19 s: healing cooldowns" } },
    { "Renewing Fog", 34, 44, "Low" }, { "Mournful Blow", 35, 35, "Low", T } },
  gharalis = { { "Rotting Spit", 11, 6, "Medium" }, { "Boiling Scream", 14, 33, "High" }, { "Reeking Miasma", 14, 19, "Medium" },
    { "Vicious Bite", 21, 22, "Medium", T }, { "Unstable Possession", 105, nil, "Medium" } },
  kathris = { { "Shrouding Bolt", 6, 35, "Medium", T }, { "Tortured Mind", 16, 70, "Medium" },
    { "Haunt", 23, 50, "High", nil, { all = "Haunt on ~10 players for 5 s", healer = "Haunt: ~10 players, 5 s" } }, { "Soul Tether", 47, 70, "Medium" },
    { "Soul Vigor", 54, 70, "Low", nil, { all = "Kathris gains a stacking buff" } },
    { "Shadow Vent", 55, nil, "Medium", nil, { all = "Shadow Vent starts (every ~3 s)" } },
    { "Malady", 213, nil, "High", nil, { all = "Fragmented Souls: kill them now" } } },
  anara = { { "Lunar Fire", 10, 33, "Low" }, { "Lunar Mark", 14, 23, "High" }, { "Starfall", 21, 18, "Low" }, { "Lunar Cascade", 65, nil, "High" },
    { "Umbral Mark", 83, 32, "Low" }, { "Singularity", 142, nil, "High", nil, { all = "Singularity starts: raid damage every ~3 s from here" } } },
  minderel = { { "Lucent Beam", 17, 6, "Low" }, { "Lunar Rage", 32, 29, "Low" }, { "Faerie Fire", 169, 31, "Low", T, { tank = "Faerie Fire on you" } },
    { "Moonfire", 173, 23, "High", nil, { all = "Moonfire waves (7 players) once Minderel joins" } }, { "Cyclone", 176, 23, "Medium" },
    { "Prismatic Affliction", 273, 47, "Medium" } },
  stillwind = { { "Multi-Shot", 11, 20, "Medium" }, { "Serrated Barb", 16, 32, "High" },
    { "Frosted Armaments", 46, 92, "Medium", nil, { all = "Frost blades for ~46 s" } }, { "Freezing Arrow", 56, 19, "Low" }, { "Howling Wind", 60, 29, "Medium" },
    { "Freezing Trap", 62, nil, "Medium" }, { "Fiery Armaments", 92, 92, "Medium", nil, { all = "Fire blades for ~46 s" } },
    { "Enrage", 221, nil, "High", nil, { all = "Enrage: burn him now" } } },
  council = { { "Moonfire", 7, 17, "Low" }, { "Barkskin", 11, 21, "Low", nil, { all = "Elder Sendariel Barkskin (~9 s)" } },
    { "Rejuvenation", 11, 21, "Low", nil, { all = "Mave Whisperwind heals over time" } }, { "Starsurge", 21, 23, "Medium" }, { "Hurricane", 33, 34, "Medium" },
    { "Mass Insect Swarm", 47, 46, "High" } },
  nythus = { { "Emerald Lightning", 12, 16, "Low" }, { "Breath of Decay", 16, 18, "Medium" }, { "Unstable Dream", 58, nil, "Medium" },
    { "Dreamless Waking", 88, nil, "Medium" } },
  wildking = { { "Spider Form", 24, 118, "Medium", nil, { all = "Spider Form (~22 s)" } }, { "Malignancy", 36, 21, "Medium" },
    { "Dreamfall", 53, nil, "High", nil, { all = "Dreamfall starts: raid damage every ~3 s", healer = "Dreamfall starts: raid healing" } },
    { "Thunder Lizard Form", 59, 83, "Medium", nil, { all = "Lizard form (~30 s): spread for Chain Lightning" } }, { "Chain Lightning", 67, 12, "Medium" },
    { "Savage Slam", 74, 11, "Low" }, { "Dread Raven Form", 104, 99, "Medium", nil, { all = "Raven form (~30 s): 30+ yd from him" } },
    { "Dire Laceration", 118, 18, "High", T }, { "Dreadful Screech", 120, 81, "Medium" } },
}
local HYJAL = ns.RaidData.hyjal -- registered above (by reference): add the timers to it
for _, b in ipairs(HYJAL and HYJAL.bosses or {}) do
  local list = PUBLIC[b.key]
  if list then
    local byName = {}
    for _, a in ipairs(b.abilities or {}) do byName[a.name:lower()] = a end
    b.timers, b.timerSrc = {}, "public"
    for _, r in ipairs(list) do
      local a = byName[r[1]:lower()] or {}
      local e = { name = r[1], spell = a.spell, icon = a.icon, sev = r[4] or a.sev, who = r[5] or a.who, say = r[6] or a.say, est = true }
      if r[3] then e.first, e.every, e.upto, e.sure, e.jit = r[2], r[3], 480, r[2] + r[3], math.max(2, r[3] * 0.1)
      else e.at = { r[2] } end
      b.timers[#b.timers + 1] = e
    end
  end
end
if HYJAL then HYJAL.status = "timers from 10-11 public kills per boss (wowforeverprogress.com, 17-24 Dec); tactics from guides (H206); no pulls in your logs yet" end
