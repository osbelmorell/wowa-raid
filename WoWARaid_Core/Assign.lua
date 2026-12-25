-- WoWA Raid: raid assignments, master and mini (raid plan step 2, D-357). The raid lead writes who does what for one boss,
-- with a version ("Amethrax v4"), and sends it to the group (addon messages, H101) or copies it for Discord. Every raider
-- with WoWA Raid gets a small card with only their own lines (plus "all" lines and backups for their spot) and accepts it;
-- the lead sees who accepted which version. The same text pasted into the window works when messages can't be sent
-- (in a fight, chat lockdown, a raider who wasn't in the group).
-- Text format (one assignment per line; the first line names the boss and version):
--   Assignments: Amethrax v4
--   T1 Grimhoof: Barkskin on Breaker 1, 4, 7
--   H1 Lebso: heal T1 - dispel group 2
--   all: stack behind the boss
--   if H2 dies: H1 heals T2
--   # a line starting with # is a note for the lead only
-- APIs (docs/research.md): C_ChatInfo.RegisterAddonMessagePrefix / SendAddonMessage / InChatMessagingLockdown, CHAT_MSG_ADDON
--   (H101), UnitName / UnitExists("raidN"/"partyN") (H51), GetNumGroupMembers (H160), InCombatLockdown (B31), C_Timer.After
--   (H14), time (B9), issecretvalue (H9), EditBox SetMultiLine / HighlightText / SetFocus (H184, H121, row 195),
--   ScrollFrame (B34), PortraitFrameTemplate / BackdropTemplate / UIPanelButtonTemplate (H22), UISpecialFrames (H22).
local ADDON_NAME, ns = ...

local A = {}
ns.Assign = A
local PREFIX = "WoWARaidP"
local CHUNK = 230          -- text per message (limit 255 with the header)
local MAX_CHUNKS = 9       -- 10 messages per burst (H101): keep one for the reply
local HEADER = "^%s*[Aa]ssignments:%s*(.-)%s+[vV](%d+)%s*$"

local function passOn(ok, ...) if ok then return ... end end
local function safe(fn, ...) if type(fn) ~= "function" then return end; return passOn(pcall(fn, ...)) end
local function plain(v) if v ~= nil and issecretvalue and issecretvalue(v) then return nil end return v end
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function short(n) if type(n) ~= "string" then return nil end return n:match("^([^%-]+)") or n end
local function lower(s) return s and s:lower() or nil end

local function myName() return short(plain(safe(UnitName, "player"))) end

local function channel()
  if safe(UnitExists, "raid1") then return "RAID" end
  if safe(UnitExists, "party1") then return "PARTY" end
end

---------------------------------------------------------------------------
-- Parse: text -> { boss, ver, lines = { { kind = "spot"|"all"|"if"|"text", spot, name, text, raw } }, err }
---------------------------------------------------------------------------
function A.Parse(text)
  local p = { lines = {} }
  local first = true
  for raw in (tostring(text or "") .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    local line = trim(raw)
    if line ~= "" and not line:find("^#") then
      if first then
        local boss, ver = line:match(HEADER)
        if not boss then
          p.err = 'The first line must look like "Assignments: Amethrax v1".'
          return p
        end
        p.boss, p.ver = trim(boss), tonumber(ver)
        first = false
      else
        local head, rest = line:match("^(.-):%s*(.*)$")
        local e = { raw = line }
        if head and lower(trim(head)) == "all" then
          e.kind, e.text = "all", rest
        elseif head and head:lower():find("^if%s") then
          e.kind, e.cond, e.text = "if", trim(head), rest
        elseif head then
          local spot, name = trim(head):match("^(%S+)%s+(%S+)$")
          if spot then e.kind, e.spot, e.name, e.text = "spot", spot, name, rest
          else e.kind, e.text = "text", line end
        else
          e.kind, e.text = "text", line
        end
        p.lines[#p.lines + 1] = e
      end
    end
  end
  if first then p.err = "Empty. Write the assignments first, or press Fill from group." end
  return p
end

-- the lines for one player: their own spot lines, every "all" line, and "if" lines that name their spot
function A.Mine(p, name)
  local out, spots = {}, {}
  name = lower(short(name))
  for _, e in ipairs(p.lines or {}) do
    if e.kind == "spot" and lower(short(e.name)) == name then
      spots[#spots + 1] = e.spot
      out[#out + 1] = { label = e.spot, text = e.text }
    end
  end
  for _, e in ipairs(p.lines or {}) do
    if e.kind == "all" then
      out[#out + 1] = { label = "All", text = e.text }
    elseif e.kind == "if" then
      for _, s in ipairs(spots) do
        local hay = " " .. e.cond:lower() .. " " .. e.text:lower() .. " "
        if hay:find("[^%w]" .. s:lower():gsub("%p", "%%%0") .. "[^%w]") then
          out[#out + 1] = { label = e.cond, text = e.text }
          break
        end
      end
    end
  end
  return out, spots
end

-- raise the version number in the first line (used when a changed text is sent again with the same version)
local function withVersion(text, ver)
  return (tostring(text):gsub("([Aa]ssignments:[^\r\n]-[vV])%d+", "%1" .. ver, 1))
end

-- newlines travel as "~/" and a real "~" as "~~", so a message is one line of plain text
local function encode(s) return (s:gsub("~", "~~"):gsub("\r?\n", "~/")) end
local function decode(s) return (s:gsub("~(.)", function(c) if c == "/" then return "\n" end return c end)) end

---------------------------------------------------------------------------
-- State: the plan you hold (sent to you, pasted, or your own) and, for the lead, who accepted which version
---------------------------------------------------------------------------
local acks = {}       -- lead side: name -> version accepted (this session)
local lastSent        -- lead side: { boss, ver, text }
local incoming = {}   -- sender .. id -> { n, got = {}, count }
local sendSeq = 0

local function held() return ns.db and ns.db.assignHeld end

local function setHeld(text, from)
  local p = A.Parse(text)
  if p.err then return nil, p.err end
  ns.db.assignHeld = { text = text, boss = p.boss, ver = p.ver, from = from, t = time(), accepted = false } -- not-a-setting: the plan you hold
  return p
end

---------------------------------------------------------------------------
-- Sending (lead) and receiving (everyone)
---------------------------------------------------------------------------
local function canSend()
  local ch = channel()
  if not ch then return nil, "You are not in a group. Copy the text for Discord instead." end
  if InCombatLockdown() then return nil, "Not in a fight. Send it when the fight ends, or copy it for Discord." end
  if plain(safe(C_ChatInfo.InChatMessagingLockdown)) then return nil, "The game blocks addon messages here right now. Copy the text for Discord." end
  return ch
end

function A.Send(text)
  local p = A.Parse(text)
  if p.err then return nil, p.err end
  local prev = lastSent or held()
  if prev and prev.boss == p.boss and prev.ver == p.ver and prev.text ~= text then
    p.ver = p.ver + 1
    text = withVersion(text, p.ver)
  end
  local ch, why = canSend()
  if not ch then return nil, why end
  local wire = encode(text)
  local n = math.ceil(#wire / CHUNK)
  if n > MAX_CHUNKS then return nil, ("Too long to send (%d characters, %d fit). Shorten it, or copy it for Discord."):format(#text, CHUNK * MAX_CHUNKS) end
  sendSeq = sendSeq + 1
  local worst = 0
  for i = 1, n do
    local part = wire:sub((i - 1) * CHUNK + 1, i * CHUNK)
    local res = plain(safe(C_ChatInfo.SendAddonMessage, PREFIX, ("S|%d|%d|%d|%s"):format(sendSeq, i, n, part), ch))
    if type(res) == "number" and res ~= 0 then worst = res end
  end
  if worst ~= 0 then return nil, ("The game refused the message (code %d). Copy the text for Discord instead."):format(worst) end
  lastSent = { boss = p.boss, ver = p.ver, text = text }
  for k in pairs(acks) do acks[k] = nil end
  setHeld(text, myName())
  ns.db.assignHeld.accepted = true
  return text, ("Sent %s v%d to the %s."):format(p.boss, p.ver, ch == "RAID" and "raid" or "group")
end

function A.Accept()
  local h = held()
  if not h then return "No assignments yet." end
  h.accepted = true
  local ch = canSend()
  if ch then safe(C_ChatInfo.SendAddonMessage, PREFIX, ("A|%d|%s"):format(h.ver or 0, h.boss or "?"), ch) end
  if A.Refresh then A.Refresh() end
  return ("Accepted %s v%d."):format(h.boss or "?", h.ver or 0)
end

local function onMessage(text, chType, sender)
  text, sender = plain(text), plain(sender)
  if type(text) ~= "string" then return end
  local who = short(sender) or "?"
  local kind = text:sub(1, 2)
  if kind == "S|" then
    local id, i, n, part = text:match("^S|(%d+)|(%d+)|(%d+)|(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not id or not i or not n or n < 1 or n > MAX_CHUNKS or i > n then return end
    local key = who .. ":" .. id
    local box = incoming[key] or { n = n, got = {}, count = 0 }
    incoming[key] = box
    if not box.got[i] then box.got[i] = part; box.count = box.count + 1 end
    if box.count < box.n then return end
    incoming[key] = nil
    local full = decode(table.concat(box.got, "", 1, box.n))
    if who == myName() then return end -- our own send echoed back
    local p = setHeld(full, who)
    if not p then return end
    ns.print(("assignments for %s v%d from %s. Your card shows your part."):format(p.boss, p.ver, who))
    if not (ns.db and ns.db.assignPopup == false) and A.ShowCard then A.ShowCard() end
    if A.Refresh then A.Refresh() end
  elseif kind == "A|" then
    local ver = tonumber(text:match("^A|(%d+)|"))
    if ver and who ~= myName() then
      acks[who] = ver
      if A.Refresh then A.Refresh() end
    end
  end
end

-- the group names (for the lead's "who accepted" line and Fill from group); names the game hides are skipped
local function groupNames()
  local out, seen = {}, {}
  local function add(n) n = short(plain(n)); if n and not seen[n] then seen[n] = true; out[#out + 1] = n end end
  add(safe(UnitName, "player"))
  local raid = safe(UnitExists, "raid1")
  local total = plain(safe(GetNumGroupMembers)) or 0
  for i = 1, (raid and math.max(total, 1) or 4) do
    add(safe(UnitName, (raid and "raid" or "party") .. i))
  end
  return out
end

function A.AckLine()
  if not lastSent then return "" end
  local yes, wait = {}, {}
  for _, n in ipairs(groupNames()) do
    if n ~= myName() then
      if acks[n] == lastSent.ver then yes[#yes + 1] = n else wait[#wait + 1] = n end
    end
  end
  return ("v%d accepted: %s · waiting: %s"):format(lastSent.ver, #yes > 0 and table.concat(yes, ", ") or "nobody yet",
    #wait > 0 and table.concat(wait, ", ") or "nobody")
end

-- a starting text: one line per group member with SPOT for the spot
function A.Template(boss)
  local lines = { ("Assignments: %s v1"):format(boss or "Boss") }
  for _, n in ipairs(groupNames()) do lines[#lines + 1] = ("SPOT %s: "):format(n) end
  lines[#lines + 1] = "all: "
  lines[#lines + 1] = "# Replace SPOT with a spot: T1, T2, H1, H2, Soak-A. Lines with # are notes for you only."
  return table.concat(lines, "\n")
end

safe(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(_, _, prefix, text, chType, sender)
  if prefix ~= PREFIX then return end
  local ok, err = pcall(onMessage, text, chType, sender)
  if not ok then ns.print("assignments error: " .. tostring(err)) end
end)

---------------------------------------------------------------------------
-- UI: the assignments window (write / paste, send, copy, use) and your card
---------------------------------------------------------------------------
local win, card

local function setStatus(msg, bad)
  if not win then return end
  win.status:SetText(msg or "")
  if bad then win.status:SetTextColor(1, 0.3, 0.25) else win.status:SetTextColor(0.92, 0.92, 0.92) end
end

local function buildWindow()
  if win then return end
  local St = ns.Style
  win = CreateFrame("Frame", "WoWAssistantRaidAssign", UIParent, "PortraitFrameTemplate")
  ns.Style.SkinWindow(win)
  win:SetSize(560, 460)
  win:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  win:SetFrameStrata("HIGH")
  if win.SetTitle then win:SetTitle("Raid assignments") end
  ns.MakeMovable(win, "raidassign")
  table.insert(UISpecialFrames, "WoWAssistantRaidAssign")

  win.head = St.Headline(win, 560 - 24)
  win.head:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -36)
  win.head:SetText("Write who does what, send it to the group, and see who accepted.")

  local well = CreateFrame("Frame", nil, win)
  well:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -68)
  well:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 108)
  well.tex = well:CreateTexture(nil, "BACKGROUND")
  well.tex:SetAllPoints(well)
  well.tex:SetColorTexture(0, 0, 0, 0.45)
  well.edges = St.Outline(well, St.EDGE_BTN, "BORDER")
  local sf = CreateFrame("ScrollFrame", nil, win)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 40)))
  end)
  sf:SetPoint("TOPLEFT", well, "TOPLEFT", 8, -8)
  sf:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -8, 8)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetFontObject("GameFontHighlight")
  eb:SetWidth(560 - 28 - 16)
  eb:SetAutoFocus(false)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnTextChanged", function(self, user) if user and ns.db then ns.db.assignDraft = self:GetText() end end) -- not-a-setting: your draft
  eb:HookScript("OnEditFocusGained", function() St.Tint(well.edges, St.GOLD[1], St.GOLD[2], St.GOLD[3], 0.9) end)
  eb:HookScript("OnEditFocusLost", function() St.Tint(well.edges, St.EDGE_BTN[1], St.EDGE_BTN[2], St.EDGE_BTN[3], St.EDGE_BTN[4]) end)
  sf:SetScrollChild(eb)
  ns.Style.ScrollBar(sf, win, 1)
  win.eb = eb

  win.acks = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.acks:SetPoint("TOPLEFT", well, "BOTTOMLEFT", 0, -8)
  win.acks:SetPoint("RIGHT", win, "RIGHT", -16, 0)
  win.acks:SetJustifyH("LEFT")
  win.status = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  win.status:SetPoint("TOPLEFT", win.acks, "BOTTOMLEFT", 0, -8)
  win.status:SetPoint("RIGHT", win, "RIGHT", -16, 0)
  win.status:SetJustifyH("LEFT")

  local function button(text, w, x, tip, fn)
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    ns.Style.SkinButton(b)
    b:SetSize(w, 22)
    b:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", x, 16)
    b:SetText(text)
    b:SetScript("OnClick", fn)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(text)
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip_Hide() end)
    return b
  end
  button("Fill from group", 120, 12, "Starts a text with one line per group member. Replace each SPOT with their spot.", function()
    local cur = A.Parse(eb:GetText())
    eb:SetText(A.Template(cur.boss))
    ns.db.assignDraft = eb:GetText() -- not-a-setting: your draft
    setStatus("Filled from your group. Replace each SPOT with a spot.")
  end)
  button("Send to group", 120, 140, "Sends the text to everyone in your group with WoWA Raid. A changed text sent again gets the next version.", function()
    local text, msg = A.Send(eb:GetText())
    if text then eb:SetText(text); ns.db.assignDraft = text end -- not-a-setting: your draft
    setStatus(msg, not text)
    A.Refresh()
  end)
  button("Copy for Discord", 130, 268, "Selects the text: press Ctrl+C, then paste it in Discord. Raiders paste it here and press Use these.", function()
    eb:SetFocus()
    eb:HighlightText()
    setStatus("Selected. Press Ctrl+C, then paste it in Discord.")
  end)
  button("Use these", 120, 406, "Takes the text in the box as your assignments (for example pasted from Discord) and shows your card.", function()
    local p, err = setHeld(eb:GetText(), "pasted")
    if not p then setStatus(err, true) return end
    ns.db.assignHeld.accepted = true
    setStatus(("Using %s v%d. Your card shows your part."):format(p.boss, p.ver))
    if A.ShowCard then A.ShowCard() end
  end)
end

local function fillCard()
  local St = ns.Style
  local h = held()
  local p = h and A.Parse(h.text)
  local body
  if not p or p.err then
    card.title:SetText("Your assignments")
    body = "None yet. They show here when your raid lead sends them, or paste them in /wraid assign."
  else
    card.title:SetText(("Your assignments - %s v%d"):format(p.boss, p.ver))
    local mine = A.Mine(p, myName())
    local lines = {}
    for _, m in ipairs(mine) do lines[#lines + 1] = ("%s%s|r: %s"):format(St.HEX.gold, m.label, m.text) end
    if #lines == 0 then lines[1] = "Nothing for you by name. Ask your raid lead for a spot." end
    body = table.concat(lines, "\n")
    local from = h.from and h.from ~= "pasted" and (" from " .. h.from) or ""
    card.sub:SetText(h.accepted and ("Accepted" .. from) or ("New" .. from .. ": press Accept"))
  end
  card.body:SetText(body)
  card.accept:SetShown(h and not h.accepted and true or false)
  local hgt = 12 + card.title:GetStringHeight() + 4 + card.sub:GetStringHeight() + 8 + card.body:GetStringHeight() + 12
  if card.accept:IsShown() then hgt = hgt + 30 end
  card:SetHeight(math.max(80, hgt))
end

local function buildCard()
  if card then return end
  local St = ns.Style
  card = CreateFrame("Frame", "WoWAssistantRaidAssignCard", UIParent, "BackdropTemplate")
  ns.Style.SkinBackdrop(card)
  card:SetSize(300, 100)
  card:SetPoint("RIGHT", UIParent, "RIGHT", -260, 120)
  card:SetFrameStrata("MEDIUM")
  ns.MakeMovable(card, "raidassigncard")
  ns.AddCloseButton(card, { name = "Your assignments", onClose = function() card:Hide() end })
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -12)
  card.title:SetPoint("RIGHT", card, "RIGHT", -28, 0)
  card.title:SetJustifyH("LEFT")
  card.title:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  card.sub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.sub:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
  card.sub:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  card.body = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  card.body:SetPoint("TOPLEFT", card.sub, "BOTTOMLEFT", 0, -8)
  card.body:SetPoint("RIGHT", card, "RIGHT", -12, 0)
  card.body:SetJustifyH("LEFT")
  card.body:SetSpacing(3)
  card.accept = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
  ns.Style.SkinButton(card.accept)
  card.accept:SetSize(90, 22)
  card.accept:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 12)
  card.accept:SetText("Accept")
  card.accept:SetScript("OnClick", function() ns.print(A.Accept()) end)
end

function A.ShowCard()
  buildCard()
  fillCard()
  card:Show()
end

function A.Refresh()
  if card and card:IsShown() then fillCard() end
  if win and win:IsShown() then win.acks:SetText(lastSent and A.AckLine() or "Nothing sent yet this session.") end
end

function A.Open()
  buildWindow()
  local h = held()
  win.eb:SetText((ns.db and ns.db.assignDraft) or (h and h.text) or A.Template())
  setStatus("")
  win:Show()
  A.Refresh()
end

ns.API.RegisterCommand("assign", function(arg)
  if arg == "card" then A.ShowCard() return end
  if arg == "accept" then ns.print(A.Accept()) return end
  A.Open()
end, "raid assignments: write, send and accept who does what (add card or accept)")

ns.RegisterSettings({
  title = "Raid assignments",
  items = {
    { kind = "button", label = "Open raid assignments", tip = "Write who does what for a boss, send it to your group, or paste it from Discord.",
      run = function() A.Open() end },
    { kind = "button", label = "Show my card", tip = "Your own lines from the assignments you hold.", run = function() A.ShowCard() end },
    { kind = "toggle", key = "assignPopup", label = "Show my card when assignments arrive",
      get = function() return not (ns.db and ns.db.assignPopup == false) end,
      set = function(v) if ns.db then ns.db.assignPopup = v and true or false end end,
      tip = "When your raid lead sends assignments, your card opens with your part and an Accept button." },
  },
})
