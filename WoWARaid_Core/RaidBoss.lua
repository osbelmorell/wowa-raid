local ADDON_NAME, ns = ...
-- Boss health bar on the raid fight card (D-270; the user chose "Yes, show boss health bar", a CLAUDE.md rule 6 exception
-- like the Kill HUD, D-094). The boss's health is hidden from addons in a raid (H9). UnitHealth / UnitHealthMax of "boss1"
-- (the unit Blizzard's own boss frames use, "boss"..id, H191) go untouched into StatusBar:SetMinMaxValues / SetValue, which
-- take hidden values (H64); the colour comes from UnitHealthPercent through a colour curve (H112). Addon code never reads,
-- compares or computes with the health (verify check 10b covers hp / hpMax in this file).
-- Marks: fixed white lines at the health points the boss guide names (e.g. Sonya's Avatar at 20%), placed by constants.
-- In a test pull (/wraid bd test) with no boss, it shows your target instead, so it can be checked at home.
-- APIs: UnitExists (H51), UnitHealth (H86), UnitHealthMax (H81), UnitHealthPercent + C_CurveUtil.CreateColorCurve (H112),
-- StatusBar methods (H64), Texture:SetColorTexture.

local B = {}
ns.RaidBossBar = B
local bar, curve

local function safe(f, ...)
  if not f then return nil end
  local ok, a = pcall(f, ...)
  if ok then return a end
end

-- green above 50%, yellow at 35%, red at 15% and below: the game evaluates the hidden percent through it (H112)
local function colourCurve()
  if curve ~= nil then return curve or nil end
  curve = false
  if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
  local ok, c = pcall(C_CurveUtil.CreateColorCurve)
  if not ok or not c then return nil end
  local red, yellow, green = CreateColor(0.9, 0.15, 0.12, 1), CreateColor(0.95, 0.75, 0.1, 1), CreateColor(0.2, 0.8, 0.25, 1)
  if pcall(function() c:AddPoint(0, red); c:AddPoint(0.15, red); c:AddPoint(0.35, yellow); c:AddPoint(0.5, green); c:AddPoint(1, green) end) then curve = c end
  return curve or nil
end

function B.Build(parent, width)
  if bar then return bar end
  -- style v2 (D-341, the nameplate bar): a 7 px flat fill on a dark track, light edge + dark ring, notches at 25 / 50 / 75%
  -- (fixed constants, never the health). The 7 px bar is too thin for text, so the boss name and "BOSS HEALTH" sit above it.
  bar = ns.Style.FlatBar(parent, width, 7, { 0.25, 0.5, 0.75 })
  bar:SetStatusBarColor(0.2, 0.8, 0.25)
  bar:SetMinMaxValues(0, 1)
  bar:SetValue(0)
  bar.name:ClearAllPoints()
  bar.name:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4)
  bar.name:SetPoint("RIGHT", bar, "RIGHT", -96, 0)
  bar.text:ClearAllPoints()
  bar.text:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 4)
  bar.label = bar.name
  bar.text:SetText("|cff9e9ea8BOSS HEALTH|r")
  bar.marks = {}
  bar:Hide()
  return bar
end

-- marks = { { percent, label } } from the boss data (constants, never the health)
function B.SetMarks(marks)
  if not bar then return end
  for _, m in ipairs(bar.marks) do m.line:Hide(); m.text:Hide() end
  for i, mk in ipairs(marks or {}) do
    local m = bar.marks[i]
    if not m then
      m = { line = bar:CreateTexture(nil, "OVERLAY"), text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") }
      m.line:SetColorTexture(1, 1, 1, 0.95)
      m.line:SetSize(2, 13)
      bar.marks[i] = m
    end
    local x = bar:GetWidth() * mk[1] / 100
    m.line:ClearAllPoints(); m.line:SetPoint("LEFT", bar, "LEFT", x, 0); m.line:Show()
    m.text:ClearAllPoints(); m.text:SetPoint("TOP", m.line, "BOTTOM", 0, -1); m.text:SetText(mk[1] .. "% " .. mk[2]); m.text:Show()
  end
  bar.nMarks = #(marks or {}) -- the fight display leaves room under the bar for the mark labels only when there are some
end

-- returns true when shown
function B.Update(label, test)
  if not bar then return false end
  local unit = safe(UnitExists, "boss1") and "boss1" or (test and safe(UnitExists, "target") and "target") or nil
  if not unit then bar:Hide(); return false end
  local hp, hpMax = safe(UnitHealth, unit), safe(UnitHealthMax, unit)
  local ok = hp ~= nil and hpMax ~= nil and pcall(bar.SetMinMaxValues, bar, 0, hpMax) and pcall(bar.SetValue, bar, hp)
  if not ok then bar:Hide(); return false end
  local c = colourCurve()
  local col = c and safe(UnitHealthPercent, unit, true, c)
  if col ~= nil then pcall(function() bar:SetStatusBarColor(col:GetRGB()) end) end
  bar.label:SetText((label or "Boss"):upper())
  bar:Show()
  return true
end

function B.Hide() if bar then bar:Hide() end end
