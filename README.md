# WoWA Raid

A raid assistant addon for **World of Warcraft: Forever**, made for the guild **Tuanis**: Raid Journal with boss strategy for your role, fight timers, raid helper (buffs, Rebirth, taunt), raid lead calls, gear check and raid reports.

It only runs for members of the guilds listed in `WoWARaid/Data/Guilds.lua`. Anyone else can install it, but it stays off and says so in chat.

## Install (Windows)

1. Download **Install-WoWA-Raid.cmd** from the [latest release](../../releases/latest).
2. Double-click it. It finds your WoW: Forever folder (or asks once), downloads the newest version and puts two folders, `WoWARaid` and `WoWARaid_Core`, into `Interface\AddOns`. Windows may warn about a downloaded file: choose "More info" > "Run anyway". The file is plain text; open it in Notepad to read every step.
3. Start WoW (quit first if it was running), check **WoWA Raid** and **WoWA Raid - Core** are on in the AddOns list, log in and type `/wraid`.

**Update:** double-click the installer again. Your old version is kept in `%LOCALAPPDATA%\WoWA-Raid\backup`.

**By hand (or on a Mac):** download `WoWARaid-<version>.zip` from the release and unzip it into `World of Warcraft/_forever_/Interface/AddOns`.

## Use

| What | How |
|---|---|
| Raid Journal | `/wraid` or the minimap button |
| Settings (your role, raid lead mode, bars, lock windows) | `/wraid setup` or Ctrl-click the minimap button |
| Barrow Deeps / raid commands | `/wraid bd ...`, `/wraid raid ...` |
| Raid message test | `/wraid comms` |
| Who may use it | `/wraid guild` |
| All commands | `/wraid help` |

## Notes

- Free, no ads, all code readable here (Blizzard UI Add-On Development Policy). It only shows text, bars and sounds; it never plays the game for you.
- The addon cannot use the internet. Updates come only through the installer or a new zip.
