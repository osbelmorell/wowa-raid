-- WoWA Raid: between pulls (raid plan step 4, D-361). Built on the fight review (RaidReview.lua reads Blizzard's damage
-- meter after every boss pull, out of combat; nothing here reads anything during a fight).
--   * Wipe card (raid lead only, after a wipe): pull number, time, boss health, the wipe point and the wipe-call rule, the
--     first 3 deaths with what killed them, the first thing to fix, how far off the timer bars were (from the sync press),
--     this pull's idea and a box for "one change for the next pull".
--   * Your death line (everyone): one chat line when you died: when, to what, how long you were dead, the boss's tip.
--   * Pull log: per boss, every pull with its idea, result and the change decided after it. The change you write on the
--     wipe card becomes the next pull's idea. Copy it for Discord.
-- APIs: CreateFrame / FontString / EditBox (used across the addon, OnEnterPressed as in WoWAssistant LabTab.lua),
--   PLAYER_REGEN_DISABLED (H15), InCombatLockdown (B31), time / date (B9), C_Timer.After (H14).
local ADDON_NAME, ns = ...

local P = {}
ns.PullLog = P
local KEEP = 40 -- pulls kept per boss
local NIGHT = 8 * 3600 -- pulls within 8 hours count as tonight

local function clock(s) return ns.RaidClock and ns.RaidClock(s) or tostring(s) end
local function pct(x) return ("%d%%"):format(math.floor((x or 0) + 0.5)) end
local function isOn(key) return not (ns.db and ns.db[key] == false) end

local function logFor(key)
  ns.db.pullLog = ns.db.pullLog or {} -- not-a-setting: the pull log per boss
  ns.db.pullLog[key] = ns.db.pullLog[key] or {}
  return ns.db.pullLog[key]
end

-- the change decided for the next pull on this boss (written on the wipe card)
local function nextIdea(key) return ns.db and ns.db.pullNext and ns.db.pullNext[key] end
local function setNextIdea(key, text)
  ns.db.pullNext = ns.db.pullNext or {} -- not-a-setting: the next pull's idea per boss
  text = text and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
  ns.db.pullNext[key] = text ~= "" and text or nil
end

local function tonight(key)
  local n = 0
  for _, e in ipairs(logFor(key)) do if e.at and e.at > time() - NIGHT then n = n + 1 end end
  return n
end

-- the line for one pull in the log
local function entryLine(e)
  local res = e.kill and ("KILL in " .. clock(e.dur)) or ("wipe at " .. clock(e.dur) .. (e.pct and (", boss " .. pct(e.pct)) or ""))
  local s = ("%s - #%d - %s, %d death(s)"):format(date("%a %H:%M", e.at), e.n or 0, res, e.deaths or 0)
  if e.idea then s = s .. "\n   idea: " .. e.idea end
  if e.change then s = s .. "\n   next: " .. e.change end
  return s
end

function P.LogText(key)
  local b = ns.RaidBossByKey and ns.RaidBossByKey(key)
  local L = { ("Pull log - %s"):format(b and b.name or key) }
  local list = logFor(key)
  for i = #list, math.max(1, #list - 19), -1 do L[#L + 1] = entryLine(list[i]) end
  if #list == 0 then L[#L + 1] = "No pulls yet." end
  return table.concat(L, "\n")
end

---------------------------------------------------------------------------
-- the wipe card
---------------------------------------------------------------------------
local card, cur -- cur = { rec, entry, b }

local function cardText(rec, entry, b)
  local L = {}
  -- the wipe point and the call rule (one rule, RaidGuide.lua ns.RaidWipePoint: half the raid dead at the same time)
  local need = ns.RaidWipeNeed and ns.RaidWipeNeed(rec.size or 0)
  if rec.wipeAt then
    L[#L + 1] = ("|cffff4d40Lost at %s|r: %d of %d dead at once."):format(clock(rec.wipeAt), rec.wipeDead or 0, rec.size or 0)
  end
  if need and (rec.size or 0) >= 4 then
    L[#L + 1] = ("Wipe call: when %d of %d are dead at once, call it and run back."):format(need, rec.size)
  end
  -- first deaths
  local d = rec.deaths or {}
  if #d > 0 then
    L[#L + 1] = "|cffffd161First deaths|r"
    for i = 1, math.min(3, #d) do
      L[#L + 1] = ("%s %s - %s"):format(d[i].t and clock(d[i].t) or "?", d[i].n or "?", d[i].by or "unknown")
    end
  else
    L[#L + 1] = "Nobody died before the wipe."
  end
  if rec.improve and rec.improve[1] then L[#L + 1] = "|cffffd161Fix first|r: " .. rec.improve[1] end
  -- how far off the bars were: from the sync press (RaidTimers.lua, D-361)
  local lp = ns.db and ns.db.raidLastPull
  if lp and lp.boss == rec.key and lp.at and math.abs(lp.at - rec.at) < 30 and lp.drift then
    local s = math.floor(math.abs(lp.drift) + 0.5)
    L[#L + 1] = s < 2 and ("Timers: on time (%s pressed %d time(s))."):format(lp.syncName or "sync", lp.synced or 1)
      or ("Timers: the boss came %d s %s than the bars (%s pressed %d time(s))."):format(s, lp.drift > 0 and "later" or "earlier",
        lp.syncName or "sync", lp.synced or 1)
  end
  if entry.idea then L[#L + 1] = "|cffffd161This pull's idea|r: " .. entry.idea end
  return table.concat(L, "\n")
end

local function compare(rec)
  local prev
  for _, r in ipairs(ns.db.raidPulls or {}) do if r.key == rec.key and r.at < rec.at then prev = r end end
  if not prev then return "First pull on this boss here." end
  local s = {}
  if prev.bossPct and rec.bossPct then s[#s + 1] = ("boss %s -> %s"):format(pct(prev.bossPct), pct(rec.bossPct)) end
  s[#s + 1] = ("deaths %d -> %d"):format(prev.nd or 0, rec.nd or 0)
  return "Against the last pull: " .. table.concat(s, ", ")
end

local function shareText()
  if not cur then return "" end
  local rec, entry = cur.rec, cur.entry
  local t = ("%s wipe #%d at %s%s. %s"):format(rec.name or "Boss", entry.n or 0, clock(rec.dur),
    rec.bossPct and (", boss " .. pct(rec.bossPct)) or "", compare(rec))
  local body = cardText(rec, entry, cur.b):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local change = card and card.edit:GetText() or ""
  return t .. "\n" .. body .. (change ~= "" and ("\nNext pull: " .. change) or "")
end

local function layout()
  local h = 12 + card.title:GetStringHeight() + 4 + card.sub:GetStringHeight() + 10 + card.body:GetStringHeight()
    + 12 + card.label:GetStringHeight() + 4 + 24 + 10 + 22 + 12
  card:SetHeight(h)
end

local function buildCard()
  if card then return end
  local St = ns.Style
  card = CreateFrame("Frame", "WoWAssistantRaidWipeCard", UIParent, "BackdropTemplate")
  ns.Style.SkinBackdrop(card)
  card:SetSize(380, 260)
  card:SetPoint("LEFT", UIParent, "LEFT", 80, 80)
  card:SetFrameStrata("MEDIUM")
  ns.MakeMovable(card, "raidwipecard")
  ns.AddCloseButton(card, { name = "Wipe card", onClose = function() card:Hide() end })
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -12)
  card.title:SetPoint("RIGHT", card, "RIGHT", -28, 0)
  card.title:SetJustifyH("LEFT")
  card.title:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  card.sub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.sub:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
  card.sub:SetPoint("RIGHT", card, "RIGHT", -12, 0)
  card.sub:SetJustifyH("LEFT")
  card.sub:SetTextColor(St.MUTED[1], St.MUTED[2], St.MUTED[3])
  card.body = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  card.body:SetPoint("TOPLEFT", card.sub, "BOTTOMLEFT", 0, -10)
  card.body:SetPoint("RIGHT", card, "RIGHT", -12, 0)
  card.body:SetJustifyH("LEFT")
  card.body:SetSpacing(3)
  card.label = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  card.label:SetPoint("TOPLEFT", card.body, "BOTTOMLEFT", 0, -12)
  card.label:SetText("One change for the next pull (Enter saves):")
  card.label:SetTextColor(St.GOLD[1], St.GOLD[2], St.GOLD[3])
  local e = CreateFrame("EditBox", nil, card)
  e:SetPoint("TOPLEFT", card.label, "BOTTOMLEFT", 4, -6)
  e:SetPoint("RIGHT", card, "RIGHT", -14, 0)
  e:SetHeight(22)
  e:SetFontObject("GameFontHighlight")
  e:SetAutoFocus(false)
  e:SetMaxLetters(120)
  St.SkinEditBox(e)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    P.SaveChange(self:GetText())
  end)
  card.edit = e
  local function btn(text, w, x, tip, fn)
    local b = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
    ns.Style.SkinButton(b)
    b:SetSize(w, 22)
    b:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", x, 12)
    b:SetText(text)
    b:SetScript("OnClick", fn)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(text)
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip_Hide() end)
  end
  btn("Copy for Discord", 124, 12, "This card as plain text, to paste in Discord or say on voice.", function()
    P.SaveChange(card.edit:GetText())
    if ns.RaidCopyBox then ns.RaidCopyBox("Wipe card", shareText()) end
  end)
  btn("Pull log", 90, 142, "Every pull on this boss: the idea, the result and the change decided after it.", function()
    if cur and ns.RaidCopyBox then ns.RaidCopyBox("Pull log", P.LogText(cur.rec.key)) end
  end)
  btn("Full review", 100, 238, "The whole fight review: every player, avoidable damage, what worked.", function()
    if ns.RaidReviewOpen then ns.RaidReviewOpen() end
  end)
end

-- an example card from a real wipe in your logs (Raid Lab's newest night), to see the card without wiping
function P.Example()
  local night = ns.RaidLab and ns.RaidLab.nights and ns.RaidLab.nights[1]
  for _, bo in ipairs(night and night.bosses or {}) do
    for _, e in ipairs(bo.list or {}) do
      if not e.kill and e.died and #e.died > 0 then
        local b = ns.RaidBossByKey and ns.RaidBossByKey(bo.key)
        local deaths = {}
        for _, d in ipairs(e.died) do deaths[#deaths + 1] = { t = d.t, n = d.name, by = d.by } end
        local labB = ns.RaidLab.bosses and ns.RaidLab.bosses[bo.key]
        local rec = { key = bo.key, name = b and b.name or bo.key, at = e.at or time(), dur = e.dur, kill = false,
          bossPct = e.pct, nd = e.deaths or #deaths, deaths = deaths, wipeAt = e.wipeAt, wipeDead = e.wipeDead,
          size = e.size or 10, improve = labB and labB.improve, example = true }
        P.ShowCard(rec, { n = e.n or 1, idea = "(example from your logs, " .. (night.label or "") .. ")" })
        return
      end
    end
  end
  ns.print("no wipe in your logs to show as an example.")
end

function P.SaveChange(text)
  if cur and cur.rec.example then return end -- the example card saves nothing
  if not cur then return end
  text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  cur.entry.change = text ~= "" and text or nil
  setNextIdea(cur.rec.key, text)
  if text ~= "" then ns.print(("next pull on %s: %s"):format(cur.rec.name or "the boss", text)) end
end

function P.ShowCard(rec, entry)
  if not rec then
    local list = ns.db and ns.db.raidPulls
    rec = list and list[#list]
    if not rec then ns.print("no boss pull reviewed yet: the wipe card shows after a wipe.") return end
    local lg = logFor(rec.key)
    entry = lg[#lg] or { n = 0 }
  end
  buildCard()
  cur = { rec = rec, entry = entry, b = ns.RaidBossByKey and ns.RaidBossByKey(rec.key) }
  card.title:SetText(rec.kill and ("Kill #%d - %s in %s"):format(entry.n or 0, rec.name or "Boss", clock(rec.dur))
    or ("Wipe #%d - %s at %s%s"):format(entry.n or 0, rec.name or "Boss", clock(rec.dur), rec.bossPct and (", boss " .. pct(rec.bossPct)) or ""))
  card.sub:SetText(compare(rec))
  card.body:SetText(cardText(rec, entry, cur.b))
  card.edit:SetText(entry.change or "")
  layout()
  card:Show()
end

---------------------------------------------------------------------------
-- after every reviewed pull (called by RaidReview.lua)
---------------------------------------------------------------------------
function P.OnPull(rec)
  if not (rec and rec.key and ns.db) then return end
  local list = logFor(rec.key)
  local entry = { at = rec.at, n = tonight(rec.key) + 1, kill = rec.kill or nil, dur = rec.dur, pct = rec.bossPct,
    deaths = rec.nd, idea = nextIdea(rec.key) }
  list[#list + 1] = entry
  while #list > KEEP do table.remove(list, 1) end
  setNextIdea(rec.key, nil) -- the idea was tried; the card asks for the next one
  -- your death line (everyone)
  if isOn("pullDeathLine") then
    for _, x in ipairs(rec.players or {}) do
      if x.me and x.died then
        local b = ns.RaidBossByKey and ns.RaidBossByKey(rec.key)
        local tip = b and b.avoid and x.died and b.avoid[x.died:lower()]
        local dead = x.diedAt and rec.dur and (rec.dur - x.diedAt) or nil
        ns.print(("You died at %s to %s%s.%s"):format(x.diedAt and clock(x.diedAt) or "?", x.died,
          dead and dead > 5 and (", dead for " .. clock(dead) .. " of " .. clock(rec.dur)) or "",
          tip and (" Next time: " .. tip) or ""))
      end
    end
  end
  -- the wipe card (raid lead, after a wipe)
  if not rec.kill and isOn("pullWipeCard") and ns.RaidIsLead and ns.RaidIsLead() then P.ShowCard(rec, entry) end
end

-- never in the way of the next pull
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function()
  if card and card:IsShown() then
    if card.edit:GetText() ~= "" then P.SaveChange(card.edit:GetText()) end
    card:Hide()
  end
end)

ns.API.RegisterCommand("pulls", function(arg)
  if arg == "card" then P.ShowCard() return end
  if arg == "example" then P.Example() return end
  local list = ns.db and ns.db.raidPulls
  local rec = list and list[#list]
  if not rec then ns.print("no boss pull reviewed yet.") return end
  if ns.RaidCopyBox then ns.RaidCopyBox("Pull log", P.LogText(rec.key)) end
end, "the pull log of the last boss (add card: the last wipe card; example: a wipe from your logs)")

ns.RegisterSettings({
  title = "Between pulls",
  items = {
    { kind = "toggle", key = "pullWipeCard", label = "Wipe card after a wipe (raid lead)",
      get = function() return isOn("pullWipeCard") end,
      set = function(v) if ns.db then ns.db.pullWipeCard = v and true or false end end,
      tip = "Raid lead mode only: after a wipe, a card with the wipe point, the first 3 deaths, what to fix first, how far off the timers were, and a box for the next pull's change." },
    { kind = "toggle", key = "pullDeathLine", label = "Tell me how I died (chat line)",
      get = function() return isOn("pullDeathLine") end,
      set = function(v) if ns.db then ns.db.pullDeathLine = v and true or false end end,
      tip = "After a pull where you died: when, to what, how long you were dead, and the boss's tip for it." },
    { kind = "button", label = "Show the last wipe card", tip = "The card for the last reviewed pull.", run = function() P.ShowCard() end },
    { kind = "button", label = "Example wipe card", tip = "A wipe card built from a real wipe in your logs, to see it without wiping.", run = function() P.Example() end },
    { kind = "button", label = "Pull log of the last boss", tip = "Every pull: idea, result, next change. Copy it for Discord.",
      run = function()
        local list = ns.db and ns.db.raidPulls
        local rec = list and list[#list]
        if rec and ns.RaidCopyBox then ns.RaidCopyBox("Pull log", P.LogText(rec.key)) else ns.print("no boss pull reviewed yet.") end
      end },
  },
})
