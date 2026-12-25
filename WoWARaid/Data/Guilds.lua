-- WoWA Raid: the guilds whose members may use the raid assistant (D-351, user 2026-12-25: "mandatory for it to work if they
-- are in the same guild or other guild that I can share with").
-- One guild name per line, spelled as the game shows it (capitals and spaces count; the realm is not checked).
-- tools\raid-share.ps1 -Guilds "Name 1","Name 2" rewrites this list and packs the zip to share.
-- The check is a lock on the door, not a safe: the code is open (Blizzard's add-on policy, research C1), so anyone can
-- edit this file on their own PC. It keeps the addon to your guilds for normal players.
local ADDON_NAME, ns = ...

ns.GUILDS = {
  "Tuanis",
} -- GUILDS end (raid-share.ps1 writes the lines above)
