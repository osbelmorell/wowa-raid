-- WoWA Raid: class facts for the raid helper, the raid card's per-form lines and the tank cooldown plan (D-351). Until
-- v1.151 the druid module of WoW Assistant handed these over (D-230, D-236, D-286); the raid assistant now carries them
-- itself, so a druid in your guild gets them without WoW Assistant. Keyed by the game's class file name (UnitClass, B23).
-- Druid: spell names + rank IDs from your spell export (2026-12-02, H146): Gift of the Wild 21849 / 21850 ("to all party
-- and raid members" on Forever), Rebirth ranks 1-5 20484 / 20739 / 20742 / 20747 / 20748 (2 s cast, 30 yd), Thorns on
-- tanks (refresh under 2 min), Growl / Challenging Roar (D-262). Bear defensives H152 (your export + logs): Barkskin 22812 =
-- 20% less PHYSICAL damage for 15 s, shortest gap 59 s; Frenzied Regeneration 22842 = Rage into health for 10 s, shortest
-- gap 179 s. Raid cues: Barrow Deeps lines per form (D-236); boss facts H167; status SECONDARY (guides 2026-12-10) + your
-- spell export; untested in the raid (#279).
local ADDON_NAME, ns = ...

local CLASSES = {}
CLASSES.DRUID = {
  raid = { groupBuff = "Gift of the Wild", groupIDs = { 21849, 21850 }, single = "Mark of the Wild",
    tankBuff = "Thorns", tankWarn = 120, rez = "Rebirth", rezIDs = { 20484, 20739, 20742, 20747, 20748 },
    taunt = "Growl", aoeTaunt = "Challenging Roar" },
  defensives = {
    { name = "Barkskin", short = "BARKSKIN", spell = 22812, cd = 59, dur = 15, school = "physical", when = "before", lead = 2,
      why = "20% less physical damage for 15 s" },
    { name = "Frenzied Regeneration", short = "FRENZIED REGEN", spell = 22842, cd = 179, dur = 10, when = "after",
      why = "Rage into health for 10 s" },
  },
  raidCues = {
    chillhowl = {
      bear = { "Rime Slam is Frost: Barkskin does nothing against it (physical only). Use Frenzied Regeneration, a Greater Frost Protection Potion and healer cooldowns on your last stacks.",
        "Tank him at the room edge; after each pull-in move him onto clean floor.",
        "Swap tanks at an agreed point, for example after every Frigid Squall. Bitter Cold never falls off (your logs: tanks reached 15-29 stacks)." },
      cat = { "Stay 5 yd from other melee (Stalagmite and boulders hit 5 yd around a player).",
        "Frigid Squall pulls you in: run out and be more than 20 yd away when Furious Smash lands 10 s later (bars).",
        "Cat Form Dash gets you out of the Smash range fast if you are pulled in." },
    },
    tangleclaw = {
      bear = { "Pick up the Earthen Rumblers (Swipe) while the earth totem stands.",
        "His swings are physical: Barkskin while the Wind totem speeds him up." },
      cat = { "Target key: the next totem in order (Fire > Wind > Water > Earth). Single-target only. Skip Rip on a ~24k totem (too slow): Shred / Claw + Ferocious Bite.",
        "Break a bubbled healer out first; spread 5 yd for Chain Lightning; save your cooldowns for the ~30% phase." },
    },
    khalith = {
      bear = { "Tank Broodweaver Arrax and hold it still; Dreadful Pierce is physical: Barkskin on its 2 s cast bar.",
        "Never pick up Khalith (it fixates players)." },
      cat = { "Damage on Arrax. From 20% down, never hit Khalith while it is lower than Arrax: if Khalith dies first, Arrax goes berserk.",
        "Ruinous Blight is a Poison: Abolish Poison on yourself or the lowest player after each one.",
        "If Khalith fixates you, run on clean floor near Arrax; Dash if it catches up." },
    },
    well = {
      bear = { "One tank: pick up the Corrupted Tears before they reach the healers and kill them apart (one pool each).",
        "Hydraulic Press is Frost: Barkskin won't help; use Frenzied Regeneration / Frost Protection Potion." },
      cat = { "Power Overwhelming = free abilities + haste: spend it (Shred / Ferocious Bite), but step 8 yd away from others.",
        "Clear stacks in a green pool when healers call; below 30% stop clearing and burn (watch the boss health; enrage at 4:00)." },
    },
    amethrax = {
      bear = { "Two tanks swap after EVERY Crystal Breaker (they come at 0:40, 0:50, 1:00 of each 61 s loop; the taunt button on the raid panel shows Growl READY).",
        "Crystal Breaker is physical (~6,300 in your logs): Barkskin before the Breaker you take. His melee right after one killed tanks most: keep Frenzied Regeneration ready and your back to a wall." },
      cat = { "Stay behind him: the front cone hits ~7,800 with knockback.",
        "Walk away from the big crystal at once; push damage (slow kills = more Unstable Amethyst)." },
    },
  },
}

-- hand this class's facts to the raid files (they are loaded before this file, see the TOC)
local _, classFile = UnitClass("player")
local mine = classFile and CLASSES[classFile]
if mine then
  if mine.raid and ns.API.RegisterRaid then ns.API.RegisterRaid(mine.raid) end
  if mine.raidCues and ns.API.RegisterRaidCues then ns.API.RegisterRaidCues(mine.raidCues) end
  if mine.defensives and ns.API.RegisterRaidDefensives then ns.API.RegisterRaidDefensives(mine.defensives) end
end
