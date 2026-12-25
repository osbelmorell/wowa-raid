-- WoWA Raid: small game readers the raid files use (D-351). Copies of WoW Assistant's Sheet.lua / BuffBar.lua helpers
-- (same code, same research), so the raid assistant runs without WoW Assistant.
-- APIs (docs/research.md): GetShapeshiftForm / GetShapeshiftFormInfo, C_Spell.GetSpellName (H115); IsInInstance (B26);
--   C_UnitAuras.GetAuraDataBySpellName (H35), C_UnitAuras.GetAuraDataByIndex (H106 c); C_SpellBook.IsSpellKnown,
--   C_Spell.IsSpellUsable -> isUsable, insufficientPower (H204); InCombatLockdown (B31); issecretvalue (H9).
local ADDON_NAME, ns = ...

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return passOn(pcall(fn, ...))
end
local function isSecret(v) return issecretvalue and issecretvalue(v) end
local function plain(v)
  if isSecret(v) then return nil end
  if type(v) == "number" or type(v) == "string" or type(v) == "boolean" then return v end
end

-- the name of your shapeshift form ("Bear Form", "Cat Form", ...), "none" without one (H115)
function ns.ActiveFormName()
  local index = plain(safe(GetShapeshiftForm)) or 0
  if index == 0 then return "none" end
  local _, _, _, spellID = safe(GetShapeshiftFormInfo, index)
  local name = spellID and plain(safe(C_Spell.GetSpellName, spellID))
  return name or ("form " .. index)
end

-- D-303: in a battleground or arena the game gives addons no aura data at all, which looks like "no buff" (H35)
function ns.AurasHidden()
  local _, kind = safe(IsInInstance)
  return kind == "pvp" or kind == "arena"
end

-- D-288: a buff under any of its names, from any caster. The aura table, false = surely not there, nil = can't tell.
function ns.FindBuff(unit, names)
  if InCombatLockdown() or ns.AurasHidden() then return nil end
  for _, n in ipairs(names) do
    local a = safe(C_UnitAuras.GetAuraDataBySpellName, unit, n, "HELPFUL")
    if a ~= nil and not isSecret(a) then return a end
  end
  local want, hidden = {}, false
  for _, n in ipairs(names) do want[n] = true end
  for i = 1, 40 do
    local a = safe(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if a == nil then break end
    if isSecret(a) or isSecret(a.name) then hidden = true
    elseif type(a) == "table" and want[a.name] then return a end
  end
  if hidden then return nil end
  return false
end

-- D-288: group buff castable now? "group", "noreagent", "nomana", "unknown" (not trained)
function ns.GroupBuffMode(spell, ids)
  if not spell then return "unknown" end
  local known = false
  for _, id in ipairs(ids or {}) do
    if safe(C_SpellBook.IsSpellKnown, id) then known = true; break end
  end
  if not known then return "unknown" end
  local usable, noPower = safe(C_Spell.IsSpellUsable, spell)
  if usable == nil or isSecret(usable) then return "noreagent" end
  if usable then return "group" end
  if noPower and not isSecret(noPower) then return "nomana" end
  return "noreagent"
end
