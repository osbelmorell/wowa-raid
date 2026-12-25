-- WoWA Raid: the minimap button (D-351). Same look and drag as WoW Assistant's buttons (MinimapButton.lua, D-339): the
-- kit's square icon frame, drag around the minimap edge unless windows are locked, angle remembered. The Raid Journal
-- (RaidJournal.lua) asks for its button with ns.API.AddMinimapButton; Setup > Windows > Minimap button hides it.
-- No OnUpdate except while dragging.
-- APIs (docs/research.md): Minimap, GetCursorPosition, Frame:GetEffectiveScale / GetCenter / GetWidth, GameTooltip:SetOwner /
--   SetText, GameTooltip_AddNormalLine, GameTooltip_Hide (H24); SetTexCoord, CreateFrame + widgets (B33, B34, B43);
--   C_Spell.GetSpellTexture (B41); C_Timer.After (H14).
local ADDON_NAME, ns = ...

local DEFAULT_ANGLE = 200
local buttons, pending = {}, {}

local function getAngle(key, default)
  return ns.db.minimapAngles and ns.db.minimapAngles[key] or default
end
local function setAngle(key, angle)
  ns.db.minimapAngles = ns.db.minimapAngles or {}
  ns.db.minimapAngles[key] = angle
end

local function place(button, angle)
  local r = (Minimap:GetWidth() / 2) + 8
  local rad = math.rad(angle)
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

local function setIconFn(o)
  return function(tex)
    local ok, t = pcall(o.icon or function() return nil end)
    if not (ok and t) then ok, t = pcall(C_Spell.GetSpellTexture, o.spell or 6603) end
    if ok and t then
      tex:SetTexture(t)
      tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
      tex:SetColorTexture(0.2, 0.2, 0.2, 1)
    end
  end
end

local function makeButton(o)
  if buttons[o.key] or not Minimap then return end
  local button = CreateFrame("Button", nil, Minimap)
  buttons[o.key] = button
  button:SetSize(32, 32)
  button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  local St = ns.Style
  local frame = St.Diamond(button, 26)
  frame:SetPoint("CENTER", button, "CENTER", 0, 0)
  frame:SetColor(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.85)
  local setIcon = setIconFn(o)
  setIcon(frame.icon)
  local hl = frame:CreateTexture(nil, "OVERLAY")
  hl:SetAllPoints(frame.icon)
  hl:SetBlendMode("ADD")
  hl:SetAlpha(0.35)
  setIcon(hl)
  hl:Hide()

  button:SetScript("OnClick", function(_, mouse) o.onClick(mouse) end)
  button:SetScript("OnEnter", function(self)
    hl:Show()
    frame:SetColor(St.GOLD[1], St.GOLD[2], St.GOLD[3], 1)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(o.title)
    for _, l in ipairs(o.lines or {}) do GameTooltip_AddNormalLine(GameTooltip, l) end
    GameTooltip_AddNormalLine(GameTooltip, ns.IsLocked() and "Windows are locked: unlock them to move this button" or "Drag: move around the minimap")
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function()
    hl:Hide()
    frame:SetColor(St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.85)
    GameTooltip_Hide()
  end)
  button:SetScript("OnDragStart", function(self)
    if ns.IsLocked() then return end
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
      setAngle(o.key, angle)
      place(self, angle)
    end)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  place(button, getAngle(o.key, o.angle or DEFAULT_ANGLE))
  button:SetShown(not ns.db.minimapHidden)
end

local function build()
  if not ns.db then C_Timer.After(0.5, build); return end
  for i = #pending, 1, -1 do makeButton(table.remove(pending, i)) end
end

-- o = { key, title, lines, icon = function() -> texture, spell, angle, onClick = function(mouseButton) }
function ns.API.AddMinimapButton(o)
  if type(o) ~= "table" or type(o.key) ~= "string" or type(o.onClick) ~= "function" then return end
  pending[#pending + 1] = o
  build()
end

function ns.MinimapRefresh()
  for _, b in pairs(buttons) do b:SetShown(not (ns.db and ns.db.minimapHidden)) end
end
