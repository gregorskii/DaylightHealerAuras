local _, P = ...
if P.Plugin.off then return end

-- The heal coach window, in the look of the rez list, drawn more than written. Folded: one short
-- line and the coach's top tip. Click its title to open it:
--   * healing per mana, big, with a little graph of your last fights against your usual;
--   * a bar per heal from the game's meter: what landed, scaled to your biggest heal, with the
--     overheal past it when the game reports it, and the heal's per-mana and casts beside it;
--   * your healing mix and where your mana went, as stacked bars;
--   * casting and regen as small meters, pushbacks and stopped heals counted, the tank's lowest
--     point on a bar, and your cleanses;
--   * one tip, the rest when you point at it.
-- Anything the game didn't say takes no room. Mid-fight the meter's numbers are hidden from addons,
-- but the game's bars still draw them, so the heal bars fill as you heal; the rest comes once the
-- fight is over. Last fight or the whole session. The overheal is the meter's "overkill" on
-- healing (see Coach.lua).

-- show: "after" (pops up folded when a fight ends) or "always" (on screen, the bars filling live).
P.defaults.coachWidget = { enabled = true, scope = "current", where = "instance", rows = 6, expanded = false,
    show = "after" }

local api = P.API.For(P.ID)
local Number, Read = P.Number, P.Read
local WIDTH, WIDE, ROW_H, MAX_ROWS = P.SMALL_WIDTH, 400, 20, 10
local frame, title, scopeText, summary, cleanseText, footer, rows = nil, nil, nil, nil, nil, nil, {}
local anchor   -- the fixed top-right corner the window hangs from
local manaText, manaBar, mixText, statsText, header, ratioText
local big, bigUnit, spark, mixBar, manaStack, castMeter, regenMeter, pushText, tankMeter, tipIcon, tipHover
local statsHead, coachHead   -- opened, the two sections' headings: tap one to fold or open it
local rowKey                 -- the key over the heal rows
local tick = 0
-- The pop-up after a fight: whether it's up, open (folded each time it pops up), and until when.
local popped, poppedOpen, popUntil = false, false, 0
local dismissed = false   -- closed with its ×: hidden until the next fight starts or ends
local view = "fight"      -- "fight": the last fight; "run": the dungeon or raid so far (RunSummary.lua)
local runTab
local runPick = 0         -- on the run tab: 0 the whole run, else one fight of it
local recordedFight, pendingRatio
-- The last fight's top lesson, by its wording without the numbers, to spot one that comes again.
local lastLessonKey
local function LessonKey(text) return type(text) == "string" and (text:gsub("[%d%.,%%]+", "#")) or nil end
local POP_SECONDS = 45

-- show: "after" (pops up, then goes), "collapse" (pops up, then shrinks to its title between fights)
-- or "always".
local function After() return P.Get("coachWidget.show") ~= "always" end
local function Shrinks() return P.Get("coachWidget.show") == "collapse" end
local mini = false   -- shrunk to its title (collapse)
local function IsOpen()
    if After() then return poppedOpen end
    return P.Get("coachWidget.expanded")
end

local function Session()
    local E = Enum and Enum.DamageMeterSessionType
    if not E then return nil end
    return P.Get("coachWidget.scope") == "overall" and E.Overall or E.Current
end

local function Data()
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone
    local session = Session()
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return nil end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    if ok and type(data) == "table" and type(data.combatSpells) == "table" then return data end
end

local GREEN, OVER = { .45, .9, .5 }, { 1, .55, .2 }
local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDE - 16, ROW_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 0, 0)
    row.name = P.API.Text(row, "small", "LEFT")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.name:SetWidth(104)
    row.name:SetWordWrap(false)
    -- The bar: what landed (green), and behind it, out to the whole heal, the overheal (orange).
    row.track = row:CreateTexture(nil, "BACKGROUND")
    row.track:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.track:SetVertexColor(1, 1, 1, .06)
    row.track:SetPoint("LEFT", row, "LEFT", 130, 0)
    row.track:SetSize(WIDE - 16 - 130 - 74, 10)
    row.overBar = CreateFrame("StatusBar", nil, row)
    row.overBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    row.overBar:SetStatusBarColor(OVER[1], OVER[2], OVER[3], .55)
    row.overBar:SetAllPoints(row.track)
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    row.bar:SetStatusBarColor(GREEN[1], GREEN[2], GREEN[3], .9)
    row.bar:SetAllPoints(row.track)
    local lvl = row.overBar:GetFrameLevel()
    row.bar:SetFrameLevel((type(lvl) == "number" and lvl or 0) + 1)
    row.healed = P.API.Text(row, "small", "LEFT")   -- the amount, on the bar, outlined to read on green
    row.healed:SetPoint("LEFT", row.track, "LEFT", 3, 0)
    P.LabelSize(row.healed, false, true)
    -- Extra words at the bar's far end, for a heal that has them (Prayer of Mending's heals a cast).
    row.extra = P.API.Text(row, "small", "RIGHT")
    row.extra:SetPoint("RIGHT", row.track, "RIGHT", -3, 0)
    row.extra:SetTextColor(.8, .85, 1)
    P.LabelSize(row.extra, false, true)
    row.hpm = P.API.Text(row, "small", "RIGHT")
    row.hpm:SetPoint("RIGHT", row, "RIGHT", -34, 0)
    row.hpm:SetWidth(36)
    row.hpm:SetTextColor(.6, .9, .7)
    row.casts = P.API.Text(row, "small", "RIGHT")
    row.casts:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.casts:SetWidth(30)
    row.casts:SetTextColor(.55, .55, .6)
    -- Kept for the tests and the tooltip: the overheal amount and its share.
    row.overAmount = { SetText = function(t, v) t._text = v end }
    row.value = { SetText = function(t, v) t._text = v end }
    rows[i] = row
    return row
end

-- A bar of colored segments with a legend of dots under it: parts = { { label, value, color } }.
local function StackBar(parent)
    local b = CreateFrame("Frame", nil, parent)
    b.label = P.API.Text(b, "small", "LEFT")
    b.label:SetPoint("TOPLEFT", 0, 0)
    b.label:SetWidth(52)
    b.label:SetTextColor(.6, .6, .65)
    b.segs, b.keys = {}, {}
    for i = 1, 6 do
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        b.segs[i] = t
        local dot = b:CreateTexture(nil, "ARTWORK")
        dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        dot:SetSize(7, 7)
        local text = P.API.Text(b, "small", "LEFT")
        text:SetTextColor(.75, .75, .78)
        b.keys[i] = { dot = dot, text = text }
    end
    -- Returns the height it took, or 0 (hidden) with nothing to show.
    function b.Paint(label, parts, width, legend)
        local sum = 0
        for _, p in ipairs(parts) do sum = sum + p[2] end
        for i = 1, 6 do b.segs[i]:Hide(); b.keys[i].dot:Hide(); b.keys[i].text:Hide() end
        if sum <= 0 then b:Hide(); return 0 end
        b.label:SetText(label)
        b.label:SetShown(label ~= nil)
        local left = label and 54 or 0
        local w = width - left
        local x, lx, ly, lines = left, left, -16, 1
        for i, p in ipairs(parts) do
            if i > 6 then break end
            if p[2] > 0 then
                local seg = b.segs[i]
                local sw = math.max(1, w * p[2] / sum)
                seg:ClearAllPoints()
                seg:SetPoint("TOPLEFT", b, "TOPLEFT", x, -3)
                seg:SetSize(sw, 8)
                seg:SetVertexColor(p[3][1], p[3][2], p[3][3], .9)
                seg:Show()
                x = x + sw
                if legend then
                    local k = b.keys[i]
                    k.text:SetText(("%s %d%%"):format(p[1], math.floor(100 * p[2] / sum + .5)))
                    local tw = k.text.GetStringWidth and k.text:GetStringWidth()
                    local itemW = 10 + ((type(tw) == "number" and tw > 0) and tw or 50)
                    -- Too wide for what's left of the line: onto the next one.
                    if lx > left and lx + itemW > width then lx, ly, lines = left, ly - 14, lines + 1 end
                    k.dot:ClearAllPoints()
                    k.dot:SetPoint("TOPLEFT", b, "TOPLEFT", lx, ly)
                    k.dot:SetVertexColor(p[3][1], p[3][2], p[3][3])
                    k.dot:Show()
                    k.text:ClearAllPoints()
                    k.text:SetPoint("LEFT", k.dot, "RIGHT", 3, 0)
                    k.text:Show()
                    lx = lx + itemW + 10
                end
            end
        end
        local extra = (lines - 1) * 14
        b:SetSize(width, legend and (28 + extra) or 12)
        b:Show()
        return legend and (30 + extra) or 14
    end
    return b
end

-- A small labeled meter: "Casting ▇▇▇▇░░ 82%".
local function Meter(parent, label, color)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(170, 14)
    m.label = P.API.Text(m, "small", "LEFT")
    m.label:SetPoint("LEFT", 0, 0)
    m.label:SetWidth(52)
    m.label:SetText(label)
    m.label:SetTextColor(.6, .6, .65)
    m.track = m:CreateTexture(nil, "BACKGROUND")
    m.track:SetTexture("Interface\\Buttons\\WHITE8X8")
    m.track:SetVertexColor(1, 1, 1, .06)
    m.track:SetPoint("LEFT", m, "LEFT", 54, 0)
    m.track:SetSize(80, 8)
    m.fill = m:CreateTexture(nil, "ARTWORK")
    m.fill:SetTexture("Interface\\Buttons\\WHITE8X8")
    m.fill:SetPoint("LEFT", m.track, "LEFT", 0, 0)
    m.fill:SetHeight(8)
    m.color = color
    m.value = P.API.Text(m, "small", "LEFT")
    m.value:SetPoint("LEFT", m.track, "RIGHT", 5, 0)
    -- share 0..1; color overrides the meter's own (the tank going red).
    function m.Paint(share, text, c)
        share = math.max(0, math.min(1, share))
        c = c or m.color
        m.fill:SetWidth(math.max(1, 80 * share))
        m.fill:SetVertexColor(c[1], c[2], c[3], .9)
        m.value:SetText(text)
        m:Show()
    end
    return m
end

local function Build()
    if frame then return end
    -- The window hangs from a fixed corner: the handle in /dui unlock is its top right, so folding,
    -- opening or shrinking it never moves that corner; it grows down and to the left.
    anchor = CreateFrame("Frame", "DaylightHealerAuraCoachAnchor", UIParent)
    anchor:SetSize(WIDTH, 28)
    frame = CreateFrame("Frame", "DaylightHealerAuraCoachWindow", UIParent)
    P.HangFrom(frame, anchor)
    frame:SetSize(WIDTH, 60)
    frame:SetFrameStrata("MEDIUM")
    pcall(P.API.Skin, frame, { window = true })
    -- The title folds and opens the window.
    local head = CreateFrame("Button", nil, frame)
    head:SetPoint("TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", -26, 0)   -- short of the close button; the tabs sit above it
    head:SetHeight(24)
    head:SetScript("OnClick", function()
        if mini then
            -- Shrunk: back to the last fight's coach, for a while.
            mini, poppedOpen, popUntil = false, false, GetTime() + POP_SECONDS
        elseif After() then
            poppedOpen = not poppedOpen
        else
            P.Set("coachWidget.expanded", not P.Get("coachWidget.expanded"))
        end
        pcall(P.CoachWindowUpdate)
    end)
    title = P.API.Text(frame, "head", "LEFT")
    title:SetPoint("TOPLEFT", 8, -6)
    -- Closing it is its own button in the corner, so a click on the title only folds or opens it.
    local close = CreateFrame("Button", "DaylightHealerAuraCoachClose", frame)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -3)
    close.label = P.API.Text(close, "head", "CENTER")
    close.label:SetPoint("CENTER", 0, 1)
    close.label:SetText("×")
    close.label:SetTextColor(.6, .6, .65)
    close:SetScript("OnEnter", function(self)
        self.label:SetTextColor(1, 1, 1)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Close")
            GameTooltip:AddLine("Comes back after your next fight.", .8, .8, .8)
            GameTooltip:Show()
        end
    end)
    close:SetScript("OnLeave", function(self)
        self.label:SetTextColor(.6, .6, .65)
        if GameTooltip then GameTooltip:Hide() end
    end)
    close:SetScript("OnClick", function() P.CoachWindowClose() end)
    -- Tabs in the corner: the last fight, and (in a dungeon or raid) the run so far.
    local fightTab = CreateFrame("Button", "DaylightHealerAuraCoachFightTab", frame)
    fightTab:SetPoint("TOPRIGHT", -28, -5)
    fightTab:SetSize(70, 16)
    scopeText = P.API.Text(fightTab, "small", "RIGHT")
    scopeText:SetPoint("RIGHT", 0, 0)
    fightTab:SetScript("OnClick", function() view = "fight"; pcall(P.CoachWindowUpdate) end)
    runTab = CreateFrame("Button", "DaylightHealerAuraCoachRunTab", frame)
    runTab:SetPoint("RIGHT", fightTab, "LEFT", -10, 0)
    runTab:SetSize(74, 16)
    runTab.label = P.API.Text(runTab, "small", "RIGHT")
    runTab.label:SetPoint("RIGHT", 0, 0)
    runTab:SetScript("OnClick", function() view, runPick = "run", 0; pcall(P.CoachWindowUpdate) end)
    -- No tooltip: the tab says what it is, and lights up when pointed at.
    runTab:SetScript("OnEnter", function(self) if view ~= "run" then self.label:SetTextColor(.85, .85, .9) end end)
    runTab:SetScript("OnLeave", function(self) if view ~= "run" then self.label:SetTextColor(.5, .5, .55) end end)
    runTab:Hide()
    -- Above the title's click area, so a tap on a tab never folds the window.
    local lvl = head:GetFrameLevel()
    lvl = (type(lvl) == "number" and lvl or 1) + 2
    fightTab:SetFrameLevel(lvl)
    runTab:SetFrameLevel(lvl)
    close:SetFrameLevel(lvl)
    summary = P.API.Text(frame, "body", "LEFT")
    summary:SetPoint("TOPLEFT", 8, -28)
    cleanseText = P.API.Text(frame, "small", "LEFT")
    cleanseText:SetTextColor(.7, .85, 1)
    ratioText = P.API.Text(frame, "small", "LEFT")
    ratioText:SetTextColor(.95, .9, .6)
    mixText = P.API.Text(frame, "small", "LEFT")
    mixText:SetTextColor(.7, .95, .75)
    mixText:SetWordWrap(true)
    statsText = P.API.Text(frame, "small", "LEFT")
    statsText:SetTextColor(.8, .8, .85)
    statsText:SetWordWrap(true)
    -- Column names over the rows, opened.
    header = P.API.Text(frame, "small", "LEFT")
    header:SetTextColor(.55, .55, .6)
    manaText = P.API.Text(frame, "small", "LEFT")
    manaText:SetTextColor(.75, .8, .9)
    manaText:SetWordWrap(true)
    -- The mana split as one bar of colored segments, a segment per kind.
    manaBar = CreateFrame("Frame", nil, frame)
    manaBar:SetHeight(6)
    manaBar.parts = {}
    for i = 1, 6 do
        local t = manaBar:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        manaBar.parts[i] = t
    end
    -- Healing per mana, big, and the graph of the last fights.
    big = P.API.Text(frame, "title", "LEFT")
    bigUnit = P.API.Text(frame, "small", "LEFT")
    bigUnit:SetTextColor(.6, .6, .65)
    spark = CreateFrame("Frame", nil, frame)
    spark:SetSize(120, 22)
    spark.bars, spark.hits = {}, {}
    for i = 1, 40 do
        local t = spark:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        spark.bars[i] = t
        -- On the run tab, each fight's bar is a button: tap it for that fight, again for the run.
        local hit = CreateFrame("Button", "DaylightHealerAuraCoachFightBar" .. i, spark)
        hit:SetScript("OnClick", function(self)
            if not self.fight then return end
            view = "run"
            runPick = runPick == self.fight and 0 or self.fight
            pcall(P.CoachWindowUpdate)
        end)
        hit:SetScript("OnEnter", function(self) if self.fight then spark.bars[self.bar]:SetAlpha(.75) end end)
        hit:SetScript("OnLeave", function(self) spark.bars[self.bar]:SetAlpha(1) end)
        hit:Hide()
        spark.hits[i] = hit
    end
    spark.usual = spark:CreateTexture(nil, "OVERLAY")
    spark.usual:SetTexture("Interface\\Buttons\\WHITE8X8")
    spark.usual:SetHeight(1)
    spark.text = P.API.Text(frame, "small", "LEFT")
    spark.text:SetTextColor(.6, .6, .65)
    mixBar = StackBar(frame)
    manaStack = StackBar(frame)
    castMeter = Meter(frame, "Casting", { .55, .75, 1 })
    regenMeter = Meter(frame, "Regen", { .4, .6, 1 })
    tankMeter = Meter(frame, "Tank low", GREEN)
    pushText = P.API.Text(frame, "small", "LEFT")
    pushText:SetTextColor(.8, .8, .85)
    -- The sections, opened: Stats (the heals, mix, mana, meters) and Coach (the tips). Each heading
    -- folds or opens its section, remembered; the window can show either or both.
    local function Head(name, key)
        local b = CreateFrame("Button", "DaylightHealerAura" .. name .. "Head", frame)
        b:SetSize(WIDE - 16, 16)
        b.label = P.API.Text(b, "small", "LEFT")
        b.label:SetPoint("LEFT", 0, 0)
        b.label:SetTextColor(.55, .55, .6)
        b.rule = b:CreateTexture(nil, "BACKGROUND")
        b.rule:SetTexture("Interface\\Buttons\\WHITE8X8")
        b.rule:SetVertexColor(1, 1, 1, .08)
        b.rule:SetHeight(1)
        b.rule:SetPoint("LEFT", b.label, "RIGHT", 6, 0)
        b.rule:SetPoint("RIGHT", b, "RIGHT", 0, 0)
        b.name, b.key = name, key
        b:SetScript("OnClick", function()
            P.Set("coachWidget." .. key, P.Get("coachWidget." .. key) == false)
            pcall(P.CoachWindowUpdate)
        end)
        b:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1) end)
        b:SetScript("OnLeave", function(self) self.label:SetTextColor(.55, .55, .6) end)
        b:Hide()
        return b
    end
    statsHead = Head("Stats", "statsOpen")
    coachHead = Head("Coach", "tipsOpen")
    -- The key over the heal rows: what the bar's colors are, and the two numbers' columns.
    rowKey = CreateFrame("Frame", nil, frame)
    rowKey:SetSize(WIDE - 16, 12)
    local function KeyDot(color, text, x)
        local dot = rowKey:CreateTexture(nil, "ARTWORK")
        dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        dot:SetSize(7, 7)
        dot:SetPoint("LEFT", rowKey, "LEFT", x, 0)
        dot:SetVertexColor(color[1], color[2], color[3])
        local label = P.API.Text(rowKey, "small", "LEFT")
        label:SetPoint("LEFT", dot, "RIGHT", 3, 0)
        label:SetText(text)
        label:SetTextColor(.55, .55, .6)
        return dot, label
    end
    KeyDot(GREEN, "landed", 130)
    rowKey.overDot, rowKey.overLabel = KeyDot(OVER, "overheal", 190)
    rowKey.hpm = P.API.Text(rowKey, "small", "RIGHT")
    rowKey.hpm:SetPoint("RIGHT", rowKey, "RIGHT", -34, 0)
    rowKey.hpm:SetText("per mana")
    rowKey.hpm:SetTextColor(.55, .55, .6)
    rowKey.casts = P.API.Text(rowKey, "small", "RIGHT")
    rowKey.casts:SetPoint("RIGHT", rowKey, "RIGHT", 0, 0)
    rowKey.casts:SetText("casts")
    rowKey.casts:SetTextColor(.55, .55, .6)
    rowKey:Hide()
    -- The tip: one, with a mark; the rest when you point at it.
    tipIcon = P.API.Text(frame, "body", "LEFT")
    tipIcon:SetText("|cffffd100!|r")
    tipHover = CreateFrame("Frame", nil, frame)
    tipHover:SetScript("OnEnter", function(self)
        local all = self.lessons
        if not (GameTooltip and type(all) == "table" and #all > 1) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("More from this fight")
        for i = 2, math.min(#all, 5) do GameTooltip:AddLine(all[i], .9, .9, .8, true) end
        GameTooltip:Show()
    end)
    tipHover:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    footer = P.API.Text(frame, "small", "LEFT")
    footer:SetWidth(WIDTH - 16)
    footer:SetWordWrap(true)
    footer:SetTextColor(.85, .85, .7)
    pcall(api.RegisterMover, anchor, "coachWindow", "Healer Auras: Heal Stats window",
        { "TOPRIGHT", UIParent, "RIGHT", -60, 120 }, { page = P.ID .. ".main", setting = "coachWidget.enabled" })
    frame:Hide()
end

-- A name, and the rank when the game says it plainly.
local function SpellLabel(id)
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if not ok then return nil end
    if P.IsSecret(name) or P.IsSecret(id) then return name end
    local sub = Number(id) and Read(C_Spell.GetSpellSubtext, id)
    local rank = type(sub) == "string" and sub:match("(%d+)")
    if type(name) == "string" and rank then return ("%s %s"):format(name, rank) end
    return name
end

local SAMPLE = {   -- name, casts, healing per mana, landed, icon
    { "Greater Heal 4", 12, 2.3, 14800, "Interface\\Icons\\Spell_Holy_GreaterHeal" },
    { "Flash Heal 7", 9, 2.1, 7600, "Interface\\Icons\\Spell_Holy_FlashHeal" },
    { "Renew 10", 15, 3.4, 9200, "Interface\\Icons\\Spell_Holy_Renew" },
    { "Heal 2", 6, 4.1, 5100, "Interface\\Icons\\Spell_Holy_Heal" },
}

-- ---------------------------------------------------------------------------------------------
-- Cleanses: how many (the game's meter, and your own cleanse casts) and how fast. When one of your
-- cleanses takes a debuff off someone, the time it had been on them counts. Debuff details can be
-- hidden from addons in a fight; then only the count shows.
-- ---------------------------------------------------------------------------------------------

local CLEANSES = {
    ["Dispel Magic"] = true, ["Cure Disease"] = true, ["Abolish Disease"] = true, ["Purify"] = true,
    ["Cleanse"] = true, ["Remove Curse"] = true, ["Remove Lesser Curse"] = true, ["Cure Poison"] = true,
    ["Abolish Poison"] = true, ["Cleanse Spirit"] = true, ["Cure Toxins"] = true,
}
local cleanse = { casts = 0, times = {} }
local debuffs = {}       -- [unit .. instance] = when a cleansable debuff landed
local lastCleanse = 0    -- when you last cast a cleanse

local function IsCleanse(id)
    local name = Read(C_Spell.GetSpellName, id)
    return type(name) == "string" and not P.IsSecret(name) and CLEANSES[name]
end

-- Debuffs landing on (and leaving) your group: plain ones only.
local function OnAura(unit, info)
    if type(info) ~= "table" or P.IsSecret(info) then return end
    local now = GetTime()
    if type(info.addedAuras) == "table" and not P.IsSecret(info.addedAuras) then
        for _, aura in ipairs(info.addedAuras) do
            if type(aura) == "table" and not P.IsSecret(aura) then
                local harmful, kind, inst = aura.isHarmful, aura.dispelName, Number(aura.auraInstanceID)
                if harmful == true and type(kind) == "string" and not P.IsSecret(kind) and kind ~= "" and inst then
                    debuffs[unit .. inst] = now
                end
            end
        end
    end
    if type(info.removedAuraInstanceIDs) == "table" and not P.IsSecret(info.removedAuraInstanceIDs) then
        for _, v in ipairs(info.removedAuraInstanceIDs) do
            local inst = Number(v)
            local since = inst and debuffs[unit .. inst]
            if since then
                debuffs[unit .. inst] = nil
                -- Taken off within a moment of your cleanse: yours, and this is how long it was up.
                if now - lastCleanse <= .6 then cleanse.times[#cleanse.times + 1] = now - since end
            end
        end
    end
end

local function MeterDispels()
    if P.Get("coachWidget.scope") ~= "overall" and not P.Fighting() then
        local fight = P.Coach and P.Coach.fight
        return fight and fight.dispels
    end
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.Dispels
    local session = Session()
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return nil end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    if ok and type(data) == "table" then return Number(data.totalAmount) end
end

-- "Cleanses 4  ·  1.6 s average (0.9 to 3.2)", or nil with none.
-- The cleanses as numbers: how many, and the average time the debuff was up (nil when unknown).
local function CleanseNumbers()
    local n = MeterDispels() or 0
    if cleanse.casts > n then n = cleanse.casts end
    if n == 0 and #cleanse.times == 0 then return nil end
    local avg
    if #cleanse.times > 0 then
        local sum = 0
        for _, t in ipairs(cleanse.times) do sum = sum + t end
        avg = sum / #cleanse.times
    end
    return n, avg
end

function P.CleanseLine()
    local n = MeterDispels() or 0
    if cleanse.casts > n then n = cleanse.casts end
    if n == 0 and #cleanse.times == 0 then return nil end
    local line = ("Cleanses %d"):format(n)
    if #cleanse.times > 0 then
        local sum, lo, hi = 0, math.huge, 0
        for _, t in ipairs(cleanse.times) do sum = sum + t; lo = math.min(lo, t); hi = math.max(hi, t) end
        line = line .. ("  ·  %.1f s average (%.1f to %.1f)"):format(sum / #cleanse.times, lo, hi)
    else
        line = line .. "  ·  time: —"
    end
    return line
end

-- ---------------------------------------------------------------------------------------------
-- Mana spent, by what for: each cast's cost (the game says it plainly), sorted by the spell's name.
-- ---------------------------------------------------------------------------------------------

local KINDS = {
    { key = "heals", label = "heals", color = { .45, .9, .5 } },
    { key = "shields", label = "shields", color = { 1, .95, .6 } },
    { key = "cleanses", label = "cleanses", color = { .45, .75, 1 } },
    { key = "buffs", label = "buffs", color = { .8, .6, 1 } },
    { key = "damage", label = "damage", color = { 1, .45, .35 } },
    { key = "other", label = "other", color = { .6, .6, .6 } },
}
local SHIELDS = { ["Power Word: Shield"] = true }
local BUFFS = {
    ["Power Word: Fortitude"] = true, ["Prayer of Fortitude"] = true, ["Divine Spirit"] = true, ["Prayer of Spirit"] = true,
    ["Shadow Protection"] = true, ["Prayer of Shadow Protection"] = true, ["Inner Fire"] = true, ["Fear Ward"] = true,
    ["Mark of the Wild"] = true, ["Gift of the Wild"] = true, ["Thorns"] = true, ["Arcane Intellect"] = true,
    ["Blessing of Might"] = true, ["Blessing of Wisdom"] = true, ["Blessing of Kings"] = true, ["Blessing of Salvation"] = true,
    ["Water Shield"] = true, ["Lightning Shield"] = true,
}
local DAMAGE = {
    ["Smite"] = true, ["Holy Fire"] = true, ["Shadow Word: Pain"] = true, ["Mind Blast"] = true, ["Mind Flay"] = true,
    ["Holy Shock"] = true, ["Exorcism"] = true, ["Wrath"] = true, ["Moonfire"] = true, ["Lightning Bolt"] = true,
    ["Earth Shock"] = true, ["Flame Shock"] = true, ["Frost Shock"] = true, ["Shoot"] = true,
}
local HEAL_WORDS = { "Heal", "Renew", "Rejuvenation", "Regrowth", "Holy Light", "Flash of Light", "Healing", "Holy Nova",
    "Lay on Hands", "Tranquility", "Swiftmend", "Mending", "Desperate Prayer", "Binding Heal", "Circle of Healing", "Lightwell" }

local function KindOf(id)
    local name = Read(C_Spell.GetSpellName, id)
    if type(name) ~= "string" or P.IsSecret(name) then return "other" end
    if CLEANSES[name] then return "cleanses" end
    if SHIELDS[name] then return "shields" end
    if BUFFS[name] then return "buffs" end
    if DAMAGE[name] then return "damage" end
    for _, w in ipairs(HEAL_WORDS) do if name:find(w, 1, true) then return "heals" end end
    return "other"
end

local spent = {}   -- mana by kind, this fight (or session)

local function ManaShares()
    local total = 0
    for _, v in pairs(spent) do total = total + v end
    if total <= 0 then return nil end
    local list = {}
    for _, k in ipairs(KINDS) do
        if (spent[k.key] or 0) > 0 then list[#list + 1] = { kind = k, amount = spent[k.key] } end
    end
    table.sort(list, function(a, b) return a.amount > b.amount end)
    return total, list
end

-- "Mana 4.2k  ·  heals 72%, cleanses 9%" (the two biggest), or with full, every kind's amount.
function P.ManaLine(full)
    local total, list = ManaShares()
    if not total then return nil end
    local parts = {}
    for i, e in ipairs(list) do
        if not full and i > 2 then break end
        parts[#parts + 1] = full and ("%s %s"):format(e.kind.label, P.Short(e.amount))
            or ("%s %d%%"):format(e.kind.label, math.floor(100 * e.amount / total + .5))
    end
    return ("Mana %s  ·  %s"):format(P.Short(total), table.concat(parts, full and "  ·  " or ", "))
end


-- ---------------------------------------------------------------------------------------------
-- How the fight went: casting, regen and pushback (counted here as you play), the healing mix
-- (from the meter), how low the tank got (Tank.lua, where the game shows its health) and, from all
-- of it, the lessons: the few things to change, most useful first.
-- ---------------------------------------------------------------------------------------------

local stats = { fight = 0, regen = 0, casting = 0, pushed = 0, stopped = 0, started = 0 }
local castStart, castDone

local HOTS = { ["Renew"] = true, ["Rejuvenation"] = true, ["Regrowth"] = true, ["Lifebloom"] = true }
local GROUP = { ["Prayer of Healing"] = true, ["Holy Nova"] = true, ["Chain Heal"] = true, ["Tranquility"] = true,
    ["Prayer of Mending"] = true, ["Circle of Healing"] = true }

local function BaseName(entry)
    local n = entry.name
    if type(n) ~= "string" or P.IsSecret(n) then return nil end
    return (n:gsub("%s+%d+$", ""))
end

local function Absorbed()
    if P.Get("coachWidget.scope") ~= "overall" and not P.Fighting() then
        local fight = P.Coach and P.Coach.fight
        return fight and fight.absorbs or 0
    end
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.Absorbs
    local session = Session()
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return 0 end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    return ok and type(data) == "table" and Number(data.totalAmount) or 0
end

-- Where the healing that landed came from, as numbers, for the stacked bar.
local MIX_COLORS = { direct = { .45, .9, .5 }, hots = { .35, .8, .8 }, group = { .7, .9, .35 }, shields = { 1, .95, .6 } }
local function MixParts(list)
    local parts = { direct = 0, hots = 0, group = 0, shields = Absorbed() }
    for _, e in ipairs(list) do
        local t, o, base = Number(e.total), Number(e.over), BaseName(e)
        if t and o and base then
            local k = HOTS[base] and "hots" or GROUP[base] and "group" or "direct"
            parts[k] = parts[k] + (t - o)
        end
    end
    return { { "direct", parts.direct, MIX_COLORS.direct }, { "HoTs", parts.hots, MIX_COLORS.hots },
        { "group", parts.group, MIX_COLORS.group }, { "shields", parts.shields, MIX_COLORS.shields } }
end


local function Pct(a, b) return b > 0 and math.floor(100 * a / b + .5) or 0 end


-- Healing per mana for a row: what landed, over its casts' mana.
local function HPM(entry)
    if entry.hpm then return entry.hpm end   -- the sample's own
    local t, o, n = Number(entry.total), Number(entry.over), entry.casts
    local cost = entry.id and P.ManaCost and P.ManaCost(entry.id) or 0
    if not (t and o and n and n > 0 and cost > 0) then return nil end
    return (t - o) / (n * cost)
end

-- Healing per mana for the whole fight: what landed (and what your shields absorbed) over the mana
-- you spent, and your usual over this session's fights.
local ratios = {}   -- this session's fights
local ratioDur = {} -- and how long each lasted, to compare like with like
-- The mana a fight spent healing: on heals and shields.
function P.HealingMana(byKind)
    return ((byKind or {}).heals or 0) + ((byKind or {}).shields or 0)
end
local function FightRatio(list)
    local landed = Absorbed() or 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t then landed = landed + t - (o or 0) end
    end
    -- Over the mana spent healing (heals and shields): cleanses, buffs and damage are the job too,
    -- not inefficiency, and the Mana bar shows their share.
    local mana = P.HealingMana(spent)
    if mana <= 0 or landed <= 0 then return nil end
    return landed / mana
end
local function Usual()
    if #ratios < 2 then return nil end
    local sum = 0
    for _, r in ipairs(ratios) do sum = sum + r end
    return sum / #ratios
end
-- Remember a fight's ratio, once, as it ends.
function P.CoachRecordRatio(list)
    local r = FightRatio(list)
    if r then ratios[#ratios + 1], ratioDur[#ratios + 1] = r, stats.fight end
    if #ratios > 30 then table.remove(ratios, 1); table.remove(ratioDur, 1) end
end

-- The fight's lessons, most useful first: each tip gets a score, roughly the mana it would have
-- saved (or what it's worth when it isn't about mana), and they're sorted by it. When nothing is
-- worth saying, a line on what went well. Rules:
--   * ranks are compared only within one spell (Greater Heal 1 against Greater Heal 4): different
--     spells do different jobs (Flash Heal is for speed), and a shield absorbs rather than heals;
--   * where the game doesn't report overheal, per mana counts it as healing, which flatters big
--     ranks: a rank tip then only speaks when the smaller rank wins anyway;
--   * pushback and stopped heals are a share of the heals you started, not a count;
--   * "below your usual" is against fights of a similar length, once there are a few.
local function RankOf(entry)
    local n = type(entry.name) == "string" and not P.IsSecret(entry.name) and entry.name:match("(%d+)$")
    return tonumber(n) or 0
end
local function ManaOf(entry)
    local cost = entry.id and P.ManaCost and P.ManaCost(entry.id) or 0
    return (entry.casts or 0) * cost
end
P.NICE = "Nice: "   -- a tip about what went well starts so, and never counts as a habit

function P.CoachLessons(list)
    local tips = {}
    -- kind: what sort of tip it is, so a run counts the same habit once however its numbers differ.
    local function add(score, text, kind) tips[#tips + 1] = { score = score, text = text, kind = kind } end
    local report = P.Coach and P.Coach.last
    for _, line in ipairs(report and report.advice or {}) do add(150, line, "advice:" .. (LessonKey(line) or "")) end
    local overKnown = not list.overUnknown
    -- One spell's ranks: the best per mana against the worst, with real casts on both.
    local bySpell = {}
    for _, e in ipairs(list) do
        local base, v = BaseName(e), HPM(e)
        if base and v and (e.casts or 0) >= 3 and not SHIELDS[base] then
            bySpell[base] = bySpell[base] or {}
            table.insert(bySpell[base], { e = e, v = v })
        end
    end
    for _, ranks in pairs(bySpell) do
        local best, worst
        for _, r in ipairs(ranks) do
            if not best or r.v > best.v then best = r end
            if not worst or r.v < worst.v then worst = r end
        end
        -- A HoT's last ticks can land after the fight's numbers are taken, so its ranks only speak
        -- when the smaller one wins, like any heal where overheal is unknown.
        local hot = HOTS[BaseName(best.e) or ""]
        local trusted = (overKnown and not hot) or RankOf(best.e) < RankOf(worst.e)
        if best ~= worst and best.v >= worst.v * 1.3 and trusted then
            local saved = ManaOf(worst.e) * (1 - worst.v / best.v)
            add(math.max(saved, 30), ("%s heals %.1f per mana, %s only %.1f. When %s covers the damage, it saves mana.")
                :format(best.e.name, best.v, worst.e.name, worst.v, best.e.name), "rank:" .. best.e.name .. "|" .. worst.e.name)
        end
    end
    -- HoTs overhealing (only where the game reports overheal).
    local hotOver
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if overKnown and HOTS[BaseName(e) or ""] and t and o and t > 0 and o / t >= .4 then
            hotOver = BaseName(e)
            add(math.max(ManaOf(e) * o / t, 40), ("%s overhealed %d%%. A HoT pays off on someone taking steady damage, like the tank, not on someone nearly full.")
                :format(BaseName(e), Pct(o, t)), "hot")
            break
        end
    end
    -- A HoT against your direct heals: all its ranks' healing over all their mana, against the best
    -- direct heal per mana (3 casts or more). Only well below (70%), in a real fight (20 s or more,
    -- as its last ticks can land after the numbers are taken), and not when it already has the
    -- overheal tip. Where the meter counts only what landed, this is the overheal tip without
    -- overheal; where it counts the whole heal, a HoT looks fine and the tip stays quiet.
    if stats.fight >= 20 then
        local direct
        for _, e in ipairs(list) do
            local base, v = BaseName(e), HPM(e)
            if base and v and (e.casts or 0) >= 3 and not HOTS[base] and not SHIELDS[base] and not GROUP[base]
                and (not direct or v > direct.v) then
                direct = { e = e, v = v }
            end
        end
        local hots, order = {}, {}
        for _, e in ipairs(list) do
            local base, t, o = BaseName(e), Number(e.total), Number(e.over) or 0
            if base and HOTS[base] and base ~= hotOver and t then
                local landed, mana = t - o, ManaOf(e)
                if mana <= 0 and e.hpm and e.hpm > 0 then mana = landed / e.hpm end
                if mana > 0 then
                    local h = hots[base]
                    if not h then h = { landed = 0, mana = 0, casts = 0 }; hots[base] = h; order[#order + 1] = base end
                    h.landed, h.mana, h.casts = h.landed + landed, h.mana + mana, h.casts + (e.casts or 0)
                end
            end
        end
        for _, base in ipairs(order) do
            local h = hots[base]
            local v = h.landed / h.mana
            if direct and h.casts >= 3 and v <= direct.v * .7 then
                add(math.max(h.mana * (1 - v / direct.v), 30), ("%s healed %.1f per mana, %s %.1f. %s pays off on someone taking steady damage, like the tank; for a top-up, %s does it for less.")
                    :format(base, v, direct.e.name, direct.v, base, direct.e.name), "hotcost")
            end
        end
    end
    -- Regen hardly running, while overhealing: heals to spare, so pausing would have cost nothing.
    local healed, overhealed = 0, 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t and o then healed, overhealed = healed + t, overhealed + o end
    end
    local regenRate = P.Mana and P.Mana.BaseRegen and P.Mana.BaseRegen() or 0
    if overKnown and stats.fight >= 20 and stats.regen / stats.fight < .25 and healed > 0 and overhealed / healed >= .3 then
        local missed = regenRate * math.max(0, stats.fight * .25 - stats.regen)
        add(math.max(60, missed), ("You overhealed %d%% and your regen ran only %d%% of the fight. With heals to spare, a few seconds' pause when everyone's topped off lets spirit regen work%s.")
            :format(Pct(overhealed, healed), Pct(stats.regen, stats.fight), regenRate > 0 and (" (about %d mana every 10 seconds for you)"):format(math.floor(regenRate * 10 + .5)) or ""), "regen")
    end
    -- Pushback and stopped heals, as a share of the heals you started.
    local started = stats.started or 0
    if started >= 4 and stats.pushed >= 3 and stats.pushed / started >= .25 then
        add(40 * stats.pushed, ("Damage pushed back %d of your %d heals (%d%%). Heal from out of melee and away from cleaves; a shield on yourself stops pushback too.")
            :format(stats.pushed, started, Pct(stats.pushed, started)), "pushback")
    end
    if started >= 5 and stats.stopped >= 5 and stats.stopped / started >= .3 then
        add(30 * stats.stopped, ("%d of your %d heals stopped before finishing (%d%%). Cancelling one the target no longer needs is fine; if mobs interrupted you, heal from out of their reach.")
            :format(stats.stopped, started, Pct(stats.stopped, started)), "stopped")
    end
    -- Below your usual per mana, against fights of a similar length.
    local r = FightRatio(list)
    local similar, sum = 0, 0
    for k, v in ipairs(ratios) do
        local d = ratioDur[k]
        if d and stats.fight > 0 and d >= stats.fight / 2 and d <= stats.fight * 2 then similar, sum = similar + 1, sum + v end
    end
    local usualLike = similar >= 4 and sum / similar or nil
    -- Well below (70%), in a real fight (20 s or more): short pulls swing too much to mean anything.
    if r and usualLike and stats.fight >= 20 and r <= usualLike * .7 then
        local mana = P.HealingMana(spent)
        local top, topMana
        for _, e in ipairs(list) do
            local m = ManaOf(e)
            if m > 0 and (not topMana or m > topMana) then top, topMana = e, m end
        end
        add(mana * (1 - r / usualLike), ("%.1f healing per mana, below your usual %.1f for fights this long.%s"):format(r, usualLike,
            top and (" Most of your mana went to %s."):format(top.name) or ""), "below")
    end
    -- How low the tank got (where the game shows it).
    local low = P.Tank and P.Tank.lowest
    if low and low < 25 then
        add(300, ("The tank dropped to %d%%. Start heals earlier, and keep a shield or Renew on them before big hits."):format(math.floor(low + .5)), "tank")
    elseif low and low >= 70 and overKnown and healed > 0 and overhealed / healed >= .3 then
        add(overhealed > 0 and 80 or 0, ("The tank never went below %d%% while you overhealed %d%%. Smaller ranks would have done."):format(math.floor(low + .5), Pct(overhealed, healed)), "tankhigh")
    end
    table.sort(tips, function(a, b) return a.score > b.score end)
    local lessons = {}
    lessons.kinds = {}
    for _, t in ipairs(tips) do
        -- Not worth a line: a few mana either way.
        if t.score >= 25 then
            lessons[#lessons + 1] = t.text
            lessons.kinds[#lessons] = t.kind
        end
    end
    -- Nothing worth changing: say what went well.
    if #lessons == 0 and r then
        local usual = usualLike or Usual()
        if usual and r >= usual then
            lessons[1] = P.NICE .. ("%.1f healing per mana, above your usual %.1f."):format(r, usual)
        elseif low and low >= 50 then
            lessons[1] = P.NICE .. ("the tank stayed above %d%% at %.1f healing per mana."):format(math.floor(low + .5), r)
        else
            lessons[1] = P.NICE .. ("nothing to change: %.1f healing per mana."):format(r)
        end
    end
    return lessons
end

local function Short(v)
    local n = Number(v)
    if n then return P.Short(n) end
end

local function PaintMini(list)
    title:SetText("Heal Stats  +")
    frame:SetWidth(WIDTH)
    local r = FightRatio(list)
    scopeText:SetText(r and ("%.1f per mana"):format(r) or "last fight")
    for _, region in ipairs({ summary, header, mixText, statsText, ratioText, manaText, manaBar, cleanseText, footer,
        big, bigUnit, spark, spark.text, mixBar, manaStack, castMeter, regenMeter, tankMeter, pushText, tipIcon, tipHover,
        statsHead, coachHead, rowKey }) do
        region:Hide()
    end
    for _, row in ipairs(rows) do row:Hide() end
    frame:SetHeight(28)
end

local function Paint(list, advice)
    -- The sample (Test frame, /dui unlock) always shows the full pop-up, never the shrunk bar.
    if mini and not list.sample then PaintMini(list); return end
    local S = list.sample   -- canned numbers for the sample, so it never mixes in your real ones
    local open = IsOpen()
    local lessons = list.lessons or (advice and { advice } or {})
    local width = open and WIDE or WIDTH
    title:SetText(open and "Heal Stats  -" or "Heal Stats  +")
    frame:SetWidth(width)
    -- The run tab ("Dungeon", "Fight 2/5") gets the room between the title and "last fight", and
    -- is cut short before it runs into the title's fold sign.
    local tw = Number(Read(title.GetStringWidth, title)) or 80
    local room = math.max(24, math.min(74, math.floor(width - 28 - 70 - 10 - 8 - tw - 10)))
    runTab:SetWidth(room)
    runTab.label:SetWidth(room)
    pcall(runTab.label.SetWordWrap, runTab.label, false)
    for _, region in ipairs({ header, mixText, statsText, ratioText, manaText, manaBar, cleanseText }) do region:Hide() end
    -- Your overheal over every heal the meter has plain numbers for, and how many heals.
    local total, over = 0, 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t and o then total, over = total + t, over + o end
    end
    if total > 0 and list.overUnknown then
        summary:SetText(("%d heals  ·  no overheal recorded"):format(#list))
    elseif total > 0 then
        summary:SetText(("Overheal %d%%  ·  %d heals"):format(math.floor(100 * over / total + .5), #list))
    elseif #list > 0 then
        summary:SetText(("%d heals  ·  numbers after the fight"):format(#list))
    else
        summary:SetText("No heals yet.")
    end
    local top = 28

    -- Healing per mana, big, with the last fights as a little graph and your usual as a line.
    local ratio, usual, history
    if S then ratio, usual, history = S.ratio, S.usual, S.history or {} else ratio, usual, history = FightRatio(list), Usual(), ratios end
    big:SetShown(ratio ~= nil); bigUnit:SetShown(ratio ~= nil)
    spark:Hide(); spark.text:Hide()
    if ratio then
        big:ClearAllPoints()
        big:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        big:SetText(("%.1f"):format(ratio))
        if usual then
            local c = ratio >= usual and GREEN or (ratio >= usual * .75 and { 1, .82, 0 } or { 1, .45, .35 })
            big:SetTextColor(c[1], c[2], c[3])
        else
            big:SetTextColor(1, 1, 1)
        end
        bigUnit:ClearAllPoints()
        bigUnit:SetPoint("BOTTOMLEFT", big, "BOTTOMRIGHT", 4, 2)
        bigUnit:SetText("per mana")
        if open and #history >= 2 then
            -- The run's graph holds the whole run (up to 40 fights); your recent fights, the last 12.
            -- The run's graph: its last 24 fights, a little wider; your recent fights: the last 12.
            local byFight = S and S.fightOf
            local n = math.min(#history, byFight and 24 or 12)
            local sparkW = byFight and 180 or 120
            spark:SetWidth(sparkW)
            -- Scaled to the fights shown, but one far above the rest (a short fight that was all
            -- shield) is capped at twice the middle one, so it doesn't flatten the others.
            local shownVals = {}
            for k = #history - n + 1, #history do shownVals[#shownVals + 1] = history[k] end
            table.sort(shownVals)
            local mid = shownVals[math.max(1, math.ceil(#shownVals / 2))] or 1
            local hi = math.max(usual or 0, math.min(shownVals[#shownVals] or 1, mid * 2))
            hi = hi > 0 and hi or 1
            local gap = 2
            local bw = math.max(3, math.floor((sparkW - (n - 1) * gap) / n))
            for b = 1, 40 do spark.bars[b]:Hide(); spark.hits[b]:Hide() end
            local lit = S and S.highlight and (S.highlight - (#history - n)) or (not byFight and n) or nil
            for b = 1, n do
                local v = history[#history - n + b]
                local t = spark.bars[b]
                t:ClearAllPoints()
                t:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", (b - 1) * (bw + gap), 0)
                t:SetSize(bw, math.max(2, 22 * math.min(v, hi) / hi))
                local on = b == lit
                t:SetVertexColor(on and 1 or .6, on and 1 or .7, on and 1 or .75, on and .95 or .55)
                t:Show()
                local hit = spark.hits[b]
                hit.fight, hit.bar = byFight and byFight[#history - n + b] or nil, b
                if hit.fight then
                    hit:ClearAllPoints()
                    hit:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", (b - 1) * (bw + gap), 0)
                    hit:SetSize(bw + gap, 22)
                    hit:Show()
                end
            end
            spark.usual:SetShown(usual ~= nil)
            if usual then
                spark.usual:ClearAllPoints()
                spark.usual:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", 0, 22 * usual / hi)
                spark.usual:SetWidth(n * (bw + 2) - 2)
                spark.usual:SetVertexColor(1, .82, 0, .8)
            end
            spark:ClearAllPoints()
            spark:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -70, -top - 2)
            spark:Show()
            spark.text:ClearAllPoints()
            spark.text:SetPoint("LEFT", spark, "RIGHT", 6, 0)
            spark.text:SetText(usual and ("usual %.1f"):format(usual) or (S and S.byFight and "tap a fight" or ""))
            -- The usual's label in the usual line's color: the graph's key.
            if usual then spark.text:SetTextColor(1, .82, 0, .9) else spark.text:SetTextColor(.6, .6, .65) end
            spark.text:Show()
        end
        top = top + 28
    end
    -- Folded, without a per-mana number: the short line instead.
    summary:ClearAllPoints()
    summary:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    summary:SetShown(not open and not ratio)
    if not open and not ratio then top = top + 18 end

    -- Opened: the Stats heading, and its section only while it's open.
    local statsOn = open and P.Get("coachWidget.statsOpen") ~= false
    local tipsOn = not open or P.Get("coachWidget.tipsOpen") ~= false
    local function Heading(head, on)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        head.label:SetText(head.name .. (on and "  -" or "  +"))
        head:Show()
        top = top + 18
    end
    statsHead:Hide(); coachHead:Hide()
    if open then Heading(statsHead, statsOn) end
    -- A bar per heal: what landed, scaled to the biggest heal (the game scales hidden numbers
    -- itself), with the overheal past it once it's known.
    local shown = 0
    rowKey:Hide()
    if statsOn and #list > 0 then
        rowKey:ClearAllPoints()
        rowKey:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        local overShown = not list.overUnknown
        rowKey.overDot:SetShown(overShown)
        rowKey.overLabel:SetShown(overShown)
        rowKey:Show()
        top = top + 14
    end
    if statsOn then
        local biggest = list[1] and list[1].total or 1
        for _, e in ipairs(list) do
            local t = Number(e.total)
            local b = Number(biggest)
            if t and b and t > b then biggest = e.total end
        end
        for k, entry in ipairs(list) do
            if k > math.min(MAX_ROWS, P.Get("coachWidget.rows") or 6) then break end
            shown = k
            local row = Row(k)
            -- A hidden icon still draws; a question mark only when there's none at all.
            if not (entry.icon and pcall(row.icon.SetTexture, row.icon, entry.icon)) then row.icon:SetTexture(134400) end
            pcall(row.name.SetText, row.name, entry.name or "?")
            local t, o = Number(entry.total), Number(entry.over)
            local landed = (t and o and not list.overUnknown) and (t - o) or entry.total
            pcall(row.bar.SetMinMaxValues, row.bar, 0, biggest or 1)
            pcall(row.bar.SetValue, row.bar, landed or 0)
            local overOK = not list.overUnknown and o and o > 0
            row.overBar:SetShown(overOK and true or false)
            if overOK then
                pcall(row.overBar.SetMinMaxValues, row.overBar, 0, biggest or 1)
                pcall(row.overBar.SetValue, row.overBar, entry.total or 0)
            end
            -- The amount (and any extra, Prayer of Mending's heals a cast) where it reads: inside a
            -- long bar's end in dark text, just past a short one's in light text.
            local amount = t and Short(landed) or ""
            local extra = P.CoachBounces(entry)
            if extra and amount ~= "" then amount = amount .. "  ·  " .. extra end
            row.healed:SetText(amount)
            row.healed:ClearAllPoints()
            local b, l = Number(biggest), Number(landed)
            local trackW = WIDE - 16 - 130 - 74
            if b and l and b > 0 then
                local fill = trackW * l / b
                local textW = row.healed.GetStringWidth and row.healed:GetStringWidth()
                textW = type(textW) == "number" and textW or 40
                if fill >= textW + 8 then
                    row.healed:SetPoint("RIGHT", row.track, "LEFT", fill - 4, 0)
                    P.BarText(row.healed, true)
                else
                    row.healed:SetPoint("LEFT", row.track, "LEFT", fill + 4, 0)
                    P.BarText(row.healed, false)
                end
            else
                row.healed:SetPoint("LEFT", row.track, "LEFT", 3, 0)
            end
            row.overAmount:SetText(list.overUnknown and "—" or (o and Short(o) or ""))
            row.value:SetText(list.overUnknown and "—" or (t and t > 0 and o and ("%d%%"):format(math.floor(100 * o / t + .5)) or ""))
            local hpm = HPM(entry)
            row.hpm:SetText(hpm and ("%.1f"):format(hpm) or "")
            row.casts:SetText((entry.casts or 0) > 0 and (entry.casts .. "x") or "")
            row.extra:SetText("")   -- the extra rides with the amount now
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top - (k - 1) * ROW_H)
            row:Show()
        end
        if shown > 0 then top = top + shown * ROW_H + 6 end
    end
    for k = shown + 1, #rows do rows[k]:Hide() end

    -- The healing mix and where the mana went: stacked bars (folded, the mix alone, thin).
    local mixParts = S and S.mixParts or MixParts(list)
    mixBar:Hide()
    if statsOn or not open then
        mixBar:ClearAllPoints()
        mixBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        top = top + mixBar.Paint(open and "Healing" or nil, mixParts, width - 16, open)
    end
    manaStack:Hide()
    if statsOn then
        local manaParts = S and S.manaParts
        if not manaParts then
            manaParts = {}
            local _, shares = ManaShares()
            for _, e in ipairs(shares or {}) do manaParts[#manaParts + 1] = { e.kind.label, e.amount, e.kind.color } end
        end
        manaStack:ClearAllPoints()
        manaStack:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        top = top + manaStack.Paint("Mana", manaParts, width - 16, true)
    end

    -- How the fight went (opened): casting and regen meters, pushbacks and stopped heals, the
    -- tank's lowest point, the cleanses.
    castMeter:Hide(); regenMeter:Hide(); tankMeter:Hide(); pushText:Hide()
    if statsOn then
        local st = S and S.stats or stats
        if (st.fight or 0) >= 1 then
            castMeter:ClearAllPoints()
            castMeter:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
            castMeter.Paint(st.casting / st.fight, ("%d%%"):format(Pct(st.casting, st.fight)))
            regenMeter:ClearAllPoints()
            regenMeter:SetPoint("TOPLEFT", frame, "TOPLEFT", 8 + 192, -top)
            regenMeter.Paint(st.regen / st.fight, ("%d%%"):format(Pct(st.regen, st.fight)))
            top = top + 18
        end
        local low
        if S then low = S.tankLow else low = P.Tank and P.Tank.lowest end
        local bits = {}
        if (st.pushed or 0) > 0 then bits[#bits + 1] = ("pushed back %d"):format(st.pushed) end
        if (st.stopped or 0) > 0 then bits[#bits + 1] = ("stopped %d"):format(st.stopped) end
        local n, avg
        if S then n, avg = S.cleanses, S.cleanseAvg else n, avg = CleanseNumbers() end
        if n then bits[#bits + 1] = avg and ("cleanses %d · %.1f s"):format(n, avg) or ("cleanses %d"):format(n) end
        if low then
            tankMeter:ClearAllPoints()
            tankMeter:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
            local c = low < 25 and { 1, .35, .3 } or (low < 50 and { 1, .82, 0 } or GREEN)
            tankMeter.Paint(low / 100, ("%d%%"):format(math.floor(low + .5)), c)
        end
        if #bits > 0 then
            pushText:ClearAllPoints()
            pushText:SetPoint("TOPLEFT", frame, "TOPLEFT", low and (8 + 192) or 8, -top - 1)
            pushText:SetText(table.concat(bits, "  ·  "))
            pushText:Show()
        end
        if low or #bits > 0 then top = top + 18 end
    end

    -- The Coach: opened, its heading and up to three tips (folded, the top one, and the next when
    -- that one came again); the rest on hover.
    if open then Heading(coachHead, tipsOn) end
    if not tipsOn then
        footer:Hide(); tipIcon:Hide(); tipHover:Hide()
        frame:SetHeight(top + 6)
        return
    end
    local shownLessons = {}
    local most = open and 3 or (list.again and 2 or 1)
    for k, l in ipairs(lessons) do
        if k > most then break end
        shownLessons[#shownLessons + 1] = l
    end
    local text = table.concat(shownLessons, open and "\n\n" or "\n")
    footer:ClearAllPoints()
    footer:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -top - 2)
    footer:SetWidth(width - 28)
    footer:SetText(text)
    footer:Show()   -- the shrunk bar hides it
    tipIcon:ClearAllPoints()
    tipIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    tipIcon:SetShown(text ~= "")
    local h = footer.GetStringHeight and footer:GetStringHeight()
    local th = (text ~= "" and type(h) == "number" and h > 0) and h + 4 or 0
    tipHover.lessons = lessons
    tipHover:ClearAllPoints()
    tipHover:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    tipHover:SetSize(width - 16, math.max(th, 1))
    tipHover:SetShown(#lessons > #shownLessons)
    if #lessons > #shownLessons and text ~= "" then
        footer:SetText(text .. ("  |cff888888(+%d)|r"):format(#lessons - #shownLessons))
    end
    frame:SetHeight(top + 10 + th)
end

local casts = {}   -- this fight's casts by spell id, for the counts (plain ids only)
-- Heals the meter files under another id than the one you cast (the heal its effect does): their
-- casts are matched by name, and their tooltip read from the cast's id.
local BY_NAME = { ["Prayer of Mending"] = true, ["Holy Nova"] = true }
local castsByName, castIDByName = {}, {}
local function CastsOf(id)
    if not id then return nil end
    if casts[id] then return casts[id] end
    local name = Read(C_Spell.GetSpellName, id)
    if type(name) == "string" and not P.IsSecret(name) and BY_NAME[name] then return castsByName[name] end
end
P.CoachCastID = function(name) return castIDByName[name] end

function P.CoachWindowUpdate()
    if not P.Get("coachWidget.enabled") and not P.Unlocked() then
        if frame then frame:Hide() end
        return
    end
    Build()
    scopeText:SetText(P.Get("coachWidget.scope") == "overall" and "this session" or "last fight")
    if P.Unlocked() then
        runTab:Hide()
        scopeText:SetTextColor(1, 1, 1)
        local list = {}
        for _, s in ipairs(SAMPLE) do
            list[#list + 1] = { name = s[1], total = s[4], over = 0, casts = s[2], hpm = s[3], icon = s[5] }
        end
        -- Overheal isn't reported by the game (Coach.lua), so the sample doesn't pretend it is.
        list.overUnknown = true
        list.sample = {
            ratio = 3.1, usual = 2.8, history = { 2.4, 2.9, 3.3, 2.6, 2.7, 3.0, 2.5, 3.1 },
            mixParts = { { "direct", 62, MIX_COLORS.direct }, { "HoTs", 25, MIX_COLORS.hots },
                { "group", 0, MIX_COLORS.group }, { "shields", 13, MIX_COLORS.shields } },
            manaParts = { { "heals", 3000, { .45, .9, .5 } }, { "buffs", 480, { .8, .6, 1 } },
                { "cleanses", 380, { .45, .75, 1 } }, { "shields", 340, { 1, .95, .6 } } },
            stats = { fight = 48, casting = 30, regen = 9, pushed = 4, stopped = 0 },
            tankLow = 35, cleanses = 3, cleanseAvg = 1.6,
        }
        -- Lessons the coach can really give from the game's numbers (overheal isn't one of them).
        list.lessons = { "Heal 2 heals 4.1 per mana, Greater Heal 4 only 2.3. Reach for Heal 2 when it covers the damage.",
            "You overhealed 34% and your regen ran only 18% of the fight. With heals to spare, a few seconds' pause when everyone's topped off lets spirit regen work (about 560 mana every 10 seconds for you).",
            "Damage pushed your casts back 4 times. Heal from out of melee and away from cleaves; a shield on yourself stops pushback too." }
        Paint(list)
        P.HangFrom(frame, anchor)
        frame:Show()
        return
    end
    local here = (P.Get("coachWidget.where") == "anywhere" or P.InInstance()) and P.Healing()
    if not here or dismissed or (After() and not popped and not mini) then frame:Hide(); return end
    -- The run tab: shown in a dungeon or raid once a fight there is in; tapped, the run so far.
    local runList = P.RunAsCoach and P.RunAsCoach(view == "run" and runPick or 0)
    runTab:SetShown(runList ~= nil and not mini)
    if not runList then view, runPick = "fight", 0 end
    if runList then
        runPick = runList.pick
        runTab.label:SetText(runPick > 0 and ("Fight %d/%d"):format(runPick, runList.count) or runList.kind)
    end
    local function Tabs()
        local on, offc = { 1, 1, 1 }, { .5, .5, .55 }
        local a = view == "run" and on or offc
        local b = view == "run" and offc or on
        runTab.label:SetTextColor(a[1], a[2], a[3])
        scopeText:SetTextColor(b[1], b[2], b[3])
    end
    Tabs()
    if view == "run" and runList and not mini then
        Paint(runList)
        P.HangFrom(frame, anchor)
        frame:Show()
        return
    end
    local list = {}
    -- The last fight, out of one: the coach's own per-fight numbers (the meter's current session adds up
    -- across fights). Mid-fight or for the session: the meter as it is.
    local spellsList
    local fight = P.Coach and P.Coach.fight
    if P.Get("coachWidget.scope") ~= "overall" and not P.Fighting() and fight then
        spellsList = {}
        for _, e in ipairs(fight.list) do
            spellsList[#spellsList + 1] = { spellID = e.id, totalAmount = e.total, overkillAmount = e.over }
        end
    else
        local data = Data()
        spellsList = data and data.combatSpells or {}
    end
    for _, s in ipairs(spellsList) do
        local id, total, over = s.spellID, s.totalAmount, s.overkillAmount
        local entry = { name = SpellLabel(id), total = total, over = over }
        local plainID = Number(id)
        entry.id = plainID
        -- Mid-fight the spell's id is hidden from addons, but the game still hands over its icon
        -- (hidden too) and draws it: only the add-on can't read it, like the name.
        entry.icon = Read(C_Spell.GetSpellTexture, plainID or id)
        entry.casts = CastsOf(plainID)
        list[#list + 1] = entry
    end
    -- A pop-up with nothing to say stays away.
    if After() and #list == 0 and not mini then popped = false; frame:Hide(); return end
    -- The game's meter can leave the overheal out (every spell's at 0): then it's unknown, not none.
    local anyOver, plainTotals = false, 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t and t > 0 then plainTotals = plainTotals + 1 end
        if o and o > 0 then anyOver = true end
    end
    list.overUnknown = plainTotals > 0 and not anyOver
    list.lessons = P.CoachLessons(list)
    -- The same top lesson as last fight: marked Again, with the next one shown under it, so there's
    -- something new while the habit stays in sight.
    -- (A line on what went well is never "again".)
    local nice = type(list.lessons[1]) == "string" and list.lessons[1]:sub(1, #P.NICE) == P.NICE
    local topKey = not nice and ((list.lessons.kinds and list.lessons.kinds[1]) or LessonKey(list.lessons[1])) or nil
    if topKey and topKey == lastLessonKey then
        list.lessons[1] = "Again: " .. list.lessons[1]
        list.again = true
    end
    Paint(list)
    P.HangFrom(frame, anchor)
    frame:Show()
    if pendingRatio then
        P.CoachRecordRatio(pendingRatio)
        pendingRatio = nil
        lastLessonKey = topKey
    end
end

-- Pop up, folded, once the fight's numbers are in.
function P.CoachWindowPop()
    popped, poppedOpen, popUntil, mini, dismissed = true, false, GetTime() + POP_SECONDS, false, false
    -- This fight's healing per mana joins the session's, once, after it's shown against the ones before.
    if P.Coach and P.Coach.fight and P.Coach.fight ~= recordedFight then
        recordedFight = P.Coach.fight
        local list = {}
        for _, e in ipairs(P.Coach.fight.list) do list[#list + 1] = { total = e.total, over = e.over } end
        pendingRatio = list
    end
    pcall(P.CoachWindowUpdate)
end

-- Prayer of Mending's heals a cast, estimated: the game counts no bounces (the meter has totals
-- only, the combat log is closed), so it's the spell's healing over what one heal of it does (its
-- tooltip) over your casts. Crits nudge it up; "~" says it's a guide. nil for any other heal, or
-- without the numbers (mid-fight they're hidden).
function P.CoachBounces(entry)
    if BaseName(entry) ~= "Prayer of Mending" then return nil end
    local t, n = Number(entry.total), entry.casts
    local id = castIDByName["Prayer of Mending"] or entry.id   -- the cast's tooltip says what a heal does
    local per = id and P.Coach and P.Coach.HealOf and P.Coach.HealOf(id)
    if not (t and t > 0 and n and n > 0 and per and per > 0) then return nil end
    local est = t / per / n
    -- More than it can (5 heals, a few more with crits): casts went uncounted, so say nothing.
    if est > 8 then return nil end
    return ("~%.1f heals a cast"):format(est)
end

-- The fight that just ended, for the run's summary: its heals, mix, mana, how it went, its tips.
-- Read once, between fights, when the numbers are plain.
local reportedFight
function P.CoachFightReport()
    local fight = P.Coach and P.Coach.fight
    if not fight or fight == reportedFight or #fight.list == 0 then return nil end
    reportedFight = fight
    local list, anyOver = {}, false
    for _, e in ipairs(fight.list) do
        local id = Number(e.id)
        list[#list + 1] = { id = id, name = id and SpellLabel(id), icon = id and Read(C_Spell.GetSpellTexture, id),
            total = Number(e.total) or 0, over = Number(e.over) or 0, casts = CastsOf(id) or 0 }
        if (Number(e.over) or 0) > 0 then anyOver = true end
    end
    list.overUnknown = not anyOver
    local mana = {}
    for k, v in pairs(spent) do mana[k] = v end
    local times = {}
    for _, t in ipairs(cleanse.times) do times[#times + 1] = t end
    local n = CleanseNumbers()
    return { list = list, mix = MixParts(list), mana = mana, ratio = FightRatio(list),
        duration = stats.fight, casting = stats.casting, regen = stats.regen, pushed = stats.pushed,
        stopped = stats.stopped, cleanses = n or 0, cleanseTimes = times, tankLow = P.Tank and P.Tank.lowest,
        lessons = P.CoachLessons(list), overUnknown = list.overUnknown,
        -- What there was to heal (the group's damage taken) and where: a raid has other healers.
        taken = Number(fight.taken), absorbed = Number(fight.absorbs),
        group = P.Bool(P.Read(IsInRaid)) and "raid" or (P.Bool(P.Read(IsInGroup)) and "party" or "solo") }
end
-- The window's pieces, for the run's summary to draw with.
P.CoachParts = { StackBar = function(parent) return StackBar(parent) end, Meter = function(...) return Meter(...) end,
    KINDS = KINDS, MIX_COLORS = MIX_COLORS, LessonKey = LessonKey, GREEN = GREEN, OVER = OVER, WIDE = WIDE, ROW_H = ROW_H }

-- The × in the corner: gone until the next fight (a pop-up comes back when it ends; "always"
-- comes back as it starts).
function P.CoachWindowClose()
    popped, poppedOpen, mini, dismissed = false, false, false, true
    if frame then frame:Hide() end
end

-- For the offline tests: what the folded line and a row say.
function P.CoachWindowSummary() return summary and summary._text end
function P.CoachWindowFooter() return footer and footer._text end
function P.CoachWindowGraphs()
    if not frame then return nil end
    return { big = big._shown and big._text or nil, spark = spark._shown, mix = mixBar._shown, mana = manaStack._shown,
        casting = castMeter._shown, regen = regenMeter._shown, tank = tankMeter._shown, more = tipHover._shown,
        tips = footer._shown, key = rowKey._shown }
end
function P.CoachWindowRow(i)
    local r = rows[i]
    if not r then return nil end
    return { name = r.name._text, healed = r.healed._text, over = r.overAmount._text, pct = r.value._text, hpm = r.hpm._text }
end

local events = CreateFrame("Frame")
pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_DELAYED",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
    pcall(events.RegisterUnitEvent, events, e, "player")
end
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
    events:RegisterEvent(e)
end
pcall(events.RegisterEvent, events, "UNIT_AURA")
events:SetScript("OnEvent", function(_, event, unit, info, spellID)
    if event == "UNIT_AURA" then
        if type(unit) == "string" and not P.IsSecret(unit) and (unit == "player" or unit:match("^party%d$") or unit:match("^raid%d+$")) then
            pcall(OnAura, unit, info)
        end
        return
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        if unit == "player" and P.Fighting() then
            castStart, castDone = GetTime(), event == "UNIT_SPELLCAST_CHANNEL_START"
            if event == "UNIT_SPELLCAST_START" then stats.started = (stats.started or 0) + 1 end
        end
        return
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if unit == "player" and castStart then
            stats.casting = stats.casting + (GetTime() - castStart)
            if not castDone then stats.stopped = stats.stopped + 1 end
            castStart = nil
        end
        return
    elseif event == "UNIT_SPELLCAST_DELAYED" then
        if unit == "player" and P.Fighting() then stats.pushed = stats.pushed + 1 end
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit == "player" then castDone = true end
        local id = unit == "player" and Number(spellID)
        if id then
            casts[id] = (casts[id] or 0) + 1
            local name = Read(C_Spell.GetSpellName, id)
            if type(name) == "string" and not P.IsSecret(name) and BY_NAME[name] then
                castsByName[name] = (castsByName[name] or 0) + 1
                castIDByName[name] = id
            end
            if IsCleanse(id) then cleanse.casts = cleanse.casts + 1; lastCleanse = GetTime() end
            local cost = P.ManaCost and P.ManaCost(id) or 0
            if cost > 0 then local k = KindOf(id); spent[k] = (spent[k] or 0) + cost end
        end
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- The pop-up goes when the next fight starts, or shrinks to its title.
        if Shrinks() and (popped or mini) then mini, poppedOpen = true, false end
        popped = false
        if not After() then dismissed = false end
        if P.Get("coachWidget.scope") ~= "overall" then
            casts, cleanse, debuffs, spent = {}, { casts = 0, times = {} }, {}, {}
            castsByName = {}
            stats = { fight = 0, regen = 0, casting = 0, pushed = 0, stopped = 0, started = 0 }
            if P.Tank then P.Tank.lowest = nil end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- The meter's numbers turn plain a moment after the fight (and the coach's advice is ready).
        C_Timer.After(1.7, function()
            -- The fight joins the run's summary (RunSummary.lua), whatever the window shows.
            if P.RunRecordFight then
                local ok, report = pcall(P.CoachFightReport)
                if ok and report then
                    pcall(P.RunRecordFight, report)
                    if P.GearRecordFight then pcall(P.GearRecordFight, report) end
                    if P.GearBoxUpdate then pcall(P.GearBoxUpdate) end
                end
            end
            if After() then
                P.CoachWindowPop()
            else
                -- Always on screen: the fight's healing per mana still joins your usual.
                local fight = P.Coach and P.Coach.fight
                if fight and fight ~= recordedFight then
                    recordedFight = fight
                    local list = {}
                    for _, e in ipairs(fight.list) do list[#list + 1] = { total = e.total, over = e.over } end
                    pendingRatio = list
                end
                pcall(P.CoachWindowUpdate)
            end
        end)
    end
    pcall(P.CoachWindowUpdate)
end)
-- Mid-fight, look again every second: the bars fill as you heal.
events:SetScript("OnUpdate", function(_, dt)
    -- The fight's clock, and how much of it your regen ran (outside the five-second rule).
    if P.Fighting() then
        stats.fight = stats.fight + dt
        if P.Mana and P.Mana.InRule and not P.Mana.InRule() then stats.regen = stats.regen + dt end
    end
    tick = tick + dt
    if tick < 1 then return end
    tick = 0
    if frame and frame:IsShown() and P.Fighting() then pcall(P.CoachWindowUpdate) end
    -- It stays until you close it (the × in its corner) or the next fight starts. With "pop up, then
    -- shrink", folded and left alone, it shrinks to its title after a while.
    if Shrinks() and popped and not poppedOpen and GetTime() >= popUntil and frame
        and not (frame.IsMouseOver and frame:IsMouseOver()) then
        popped, mini = false, true
        pcall(P.CoachWindowUpdate)
    end
end)
api.On("UnlockChanged", function() pcall(P.CoachWindowUpdate) end)
