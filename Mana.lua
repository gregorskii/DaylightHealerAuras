local _, P = ...
if P.Plugin.off then return end

-- Mana (below the character): your mana as a curved bar of plates, with the five-second rule.
-- Spending mana stops your spirit regen for five seconds: the plates dim and the countdown shows
-- beside the percent, then they brighten once your mana comes back.

P.defaults.mana = { enabled = true, scale = 1, hideFull = true, fiveSecond = true, position = "below", order = 3,
    color = "aura", customColor = { .30, .55, 1 }, text = true, forecast = true, drinking = true, lowOOC = true, lowAt = .5, plateSize = 18 }

local Number, Read = P.Number, P.Read
P.Mana = {}
-- The forecast's state (below): the fight's casts as { time, cost }, the kept mana, its most, when the fight began.
local spent, estimate, keptMax, fightStart = {}, nil, nil, nil
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local RULE = 5
local holder, panel, active, events
local last, ruleUntil = nil, 0
local tick = 0

local function Fighting() return P.Fighting() end

-- Mana now and at most, plain or hidden; nil when you don't use mana.
local function Mana()
    local most = Read(UnitPowerMax, "player", MANA)
    if most == nil or (Number(most) and most <= 0) then return end
    return Read(UnitPower, "player", MANA), most
end

local function Remaining()
    return math.max(0, ruleUntil - GetTime())
end

local function Label(cur, most)
    local text
    local c, m = Number(cur), Number(most)
    if c and m and m > 0 then
        text = ("%d%%"):format(math.floor(100 * c / m + .5))
    elseif type(UnitPowerPercent) == "function" then
        -- In a fight the game hides your mana. Its percent comes back as a fraction (0.99) unless
        -- it's scaled to 0-100 by the game's own curve, as Daylight UI's power text does.
        local scale = CurveConstants and CurveConstants.ScaleTo100
        if not scale then return nil end
        local ok, pct = pcall(UnitPowerPercent, "player", MANA, false, scale)
        if ok and (Number(pct) or P.IsSecret(pct)) then
            local done, t = pcall(string.format, "%.0f%%", pct)
            if done then text = t end
        end
    end
    if text and not P.IsSecret(text) and P.Get("mana.fiveSecond") and Remaining() > 0 then
        text = ("%s   |cff9fb4c8%.0fs|r"):format(text, math.ceil(Remaining()))
    end
    return text
end

-- The bar's colors: Healer Auras' blue, Daylight UI's mana color, or one you pick.
local function ManaPalette()
    local choice = P.Get("mana.color") or "aura"
    if choice == "daylight" then
        local ok, c = pcall(DaylightUI.Get, DaylightUI, "UnitFrames", "colors.mana")
        if ok and type(c) == "table" and c[1] then return P.Panel.FromColor(c[1], c[2], c[3]) end
        return P.Panel.FromColor(.22, .42, .86)
    elseif choice == "custom" then
        local c = P.Get("mana.customColor")
        if type(c) == "table" and c[1] then return P.Panel.FromColor(c[1], c[2], c[3]) end
    end
    return P.ThemeColor("mana")
end

-- Drinking: how fast your mana comes back, from plain readings since you sat down.
local drinkStart, drinkMana

local function DrinkLine(c, m)
    if not (c and m) then return "Drinking" end
    local now = GetTime()
    if not drinkStart then drinkStart, drinkMana = now, c end
    local rate = now - drinkStart >= 1 and (c - drinkMana) / (now - drinkStart) or 0
    if c >= m then return "Drinking · full" end
    if rate > 0 then return ("Drinking · full in %ds"):format(math.ceil((m - c) / rate)) end
    return "Drinking"
end

-- ---------------------------------------------------------------------------------------------
-- Remind me to drink: out of a fight under half mana, the bar shows (whatever else says), shading
-- from blue at the threshold through orange to red as it runs out, with "Drink". In a dungeon the
-- game hides your mana, but turns its fraction into a color and a see-through amount itself
-- (through curves), so the bar still shows and shades without Lua reading the number.
-- ---------------------------------------------------------------------------------------------

local function LowAt() return math.max(.1, math.min(.9, P.Get("mana.lowAt") or .5)) end

local lowCurves, lowAlpha, lowAt, lowFor
local function LowCurves()
    local key = P.ThemeKey() .. ":" .. tostring(P.Get("mana.color"))
    if lowAt == LowAt() and lowFor == key and lowCurves ~= nil then return lowCurves or nil, lowAlpha end
    lowAt, lowFor, lowCurves, lowAlpha = LowAt(), key, false, nil
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
    local blue, orange, red = ManaPalette(), P.ThemeColor("warn"), P.ThemeColor("bad")
    local stops = { { 0, red }, { lowAt * .5, orange }, { lowAt, blue }, { 1, blue } }
    local made = {}
    for layer = 1, 3 do
        local ok, c = pcall(C_CurveUtil.CreateColorCurve)
        if not ok or not c then return nil end
        if Enum and Enum.LuaCurveType and c.SetType then pcall(c.SetType, c, Enum.LuaCurveType.Linear) end
        for _, stop in ipairs(stops) do
            local rgb = stop[2][layer]
            pcall(c.AddPoint, c, stop[1], CreateColor(rgb[1], rgb[2], rgb[3], 1))
        end
        made[layer] = c
    end
    lowCurves = made
    -- Seen below the threshold, see-through above it.
    if C_CurveUtil.CreateCurve then
        local ok, a = pcall(C_CurveUtil.CreateCurve)
        if ok and a then
            if Enum and Enum.LuaCurveType and a.SetType and Enum.LuaCurveType.Step then pcall(a.SetType, a, Enum.LuaCurveType.Step) end
            pcall(a.AddPoint, a, 0, 1)
            pcall(a.AddPoint, a, lowAt - .001, 1)
            pcall(a.AddPoint, a, lowAt, 0)
            lowAlpha = a
        end
    end
    return made, lowAlpha
end

-- Seen below 100%, see-through at full (Hide when full, for a hidden number).
local fullCurve
local function FullCurve()
    if fullCurve ~= nil then return fullCurve or nil end
    fullCurve = false
    if not (C_CurveUtil and C_CurveUtil.CreateCurve) then return nil end
    local ok, a = pcall(C_CurveUtil.CreateCurve)
    if not ok or not a then return nil end
    if Enum and Enum.LuaCurveType and a.SetType and Enum.LuaCurveType.Step then pcall(a.SetType, a, Enum.LuaCurveType.Step) end
    pcall(a.AddPoint, a, 0, 1)
    pcall(a.AddPoint, a, .999, 1)
    pcall(a.AddPoint, a, 1, 0)
    fullCurve = a
    return a
end

-- How seen the bar should be for low mana out of a fight: 1 or 0, plain or from the game's curve.
function P.Mana.LowAlpha()
    if not P.Get("mana.lowOOC") or P.Fighting() then return nil end
    local cur, most = Number(Read(UnitPower, "player", MANA)), Number(Read(UnitPowerMax, "player", MANA))
    if cur and most and most > 0 then return (cur / most < LowAt()) and 1 or 0 end
    local _, a = LowCurves()
    if a and UnitPowerPercent then
        local ok, v = pcall(UnitPowerPercent, "player", MANA, false, a)
        if ok and (P.IsSecret(v) or type(v) == "number") then return v end
    end
end

-- Shade the bar by how much mana is left, from blue at the threshold to red.
local function PaintLow(c, m)
    if c and m and m > 0 then
        local f = c / m
        local at = LowAt()
        local function mix(a, b, t) return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t } end
        local blue, orange, red = ManaPalette(), P.ThemeColor("warn"), P.ThemeColor("bad")
        local pal = {}
        for layer = 1, 3 do
            if f >= at then pal[layer] = blue[layer]
            elseif f >= at / 2 then pal[layer] = mix(orange[layer], blue[layer], (f - at / 2) / (at / 2))
            else pal[layer] = mix(red[layer], orange[layer], f / (at / 2)) end
        end
        panel:Paint(pal)
        return true
    end
    local curves = LowCurves()
    if not (curves and UnitPowerPercent) then return false end
    local colors = {}
    for layer = 1, 3 do
        local ok, col = pcall(UnitPowerPercent, "player", MANA, false, curves[layer])
        if not ok or type(col) ~= "table" then return false end
        colors[layer] = col
    end
    panel.palette = nil
    for _, plate in ipairs(panel.plates) do
        for layer, tex in ipairs({ plate.core, plate.rim, plate.glow }) do
            pcall(function() tex:SetVertexColor(colors[layer]:GetRGB()) end)
        end
    end
    return true
end

local function Draw()
    if not active then return end
    local drinking = P.Get("mana.drinking") and P.Drinking()
    if not drinking then drinkStart = nil end
    if P.Unlocked() then
        panel.frame:SetAlpha(1)
        panel:Paint(ManaPalette())
        panel:Show(64, 100, P.Get("mana.text") and "64%" or nil)
        return
    end
    local cur, most = Mana()
    if not cur then panel:Clear(); return end
    local c, m = Number(cur), Number(most)
    if not drinking and P.Get("mana.hideFull") and not Fighting() and c and m and c >= m then panel:Clear(); return end
    local low = P.Get("mana.lowOOC") and not Fighting() and not drinking
    if not (low and PaintLow(c, m)) then panel:Paint(ManaPalette()) end
    if not panel:Show(cur, most, P.Get("mana.text") and Label(cur, most) or nil) then return end
    -- Hide when full, for a number the game hides: its own curve fades the bar out at 100%.
    local fade = 1
    if not drinking and P.Get("mana.hideFull") and not Fighting() and not (c and m) then
        local a = FullCurve()
        if a and UnitPowerPercent then
            local ok, v = pcall(UnitPowerPercent, "player", MANA, false, a)
            if ok and (P.IsSecret(v) or type(v) == "number") then fade = v end
        end
    end
    if not pcall(panel.frame.SetAlpha, panel.frame, fade) then panel.frame:SetAlpha(1) end
    if low then
        panel:SubText("Drink", 1, .75, .45)
        return
    end
    if drinking then
        -- Refilling: a slow, soft pulse, and how long until you're full.
        panel:Glow(.2 + .25 * (.5 + .5 * math.sin(GetTime() * 3)))
        panel:SubText(DrinkLine(c, m), .6, .85, 1)
        return
    end
    -- Dim inside the five-second rule, brighter while spirit regen runs.
    local regen = Remaining() <= 0 and not (c and m and c >= m)
    panel:Glow(P.Get("mana.fiveSecond") and (regen and .3 or .1) or .165)
    -- The forecast under the percent, in a fight.
    local secs = P.Get("mana.forecast") and fightStart and P.Mana.Forecast()
    if secs and secs < 600 then
        local short = secs < 20
        panel:SubText(("lasts ~%ds"):format(math.floor(secs + .5)), short and 1 or .75, short and .45 or .78, short and .4 or .82)
    else
        panel:SubText(nil)
    end
end

-- ---------------------------------------------------------------------------------------------
-- The forecast: how long your mana lasts at the pace you're spending it. In a fight the game hides
-- your mana, so it's kept here: the last plain amount, less what each spell cost (the game tells
-- spell costs plainly), plus your regen (the game's own figures, the casting one inside the
-- five-second rule). Whenever the game does show a plain amount, that's taken instead.
-- ---------------------------------------------------------------------------------------------

local WINDOW = 20             -- seconds of spending the pace is taken from

local function ManaCost(id)
    local get = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
    local costs = Read(get, id)
    if type(costs) ~= "table" or P.IsSecret(costs) then return 0 end
    for _, c in ipairs(costs) do
        local kind, cost = c.type, Number(c.cost)
        if cost and (kind == MANA or c.name == "MANA") then return cost end
    end
    return 0
end

P.ManaCost = ManaCost   -- the rank coach compares ranks' costs

local function Regen()
    if type(GetManaRegen) ~= "function" then return 0 end
    local ok, base, casting = pcall(GetManaRegen)
    if not ok then return 0 end
    base, casting = Number(base) or 0, Number(casting) or 0
    return (ruleUntil > GetTime()) and casting or base
end

-- Inside the five-second rule (your spirit regen paused), and your regen per second outside it.
function P.Mana.InRule() return ruleUntil > GetTime() end
function P.Mana.BaseRegen()
    if type(GetManaRegen) ~= "function" then return 0 end
    local ok, base = pcall(GetManaRegen)
    return ok and Number(base) or 0
end

-- Mana now, plain or kept here, and the most you have; nil before anything is known.
function P.Mana.Estimate()
    local cur, m = Number(Read(UnitPower, "player", MANA)), Number(Read(UnitPowerMax, "player", MANA))
    if cur and m then estimate, keptMax = cur, m end
    return estimate, keptMax
end

-- Seconds until you run dry at the recent pace, or nil when you're not spending.
function P.Mana.Forecast()
    local est = P.Mana.Estimate()
    if not est or not fightStart then return nil end
    local now = GetTime()
    while spent[1] and now - spent[1][1] > WINDOW do table.remove(spent, 1) end
    local sum = 0
    for _, s in ipairs(spent) do sum = sum + s[2] end
    local span = math.max(3, math.min(WINDOW, now - fightStart))
    local drain = sum / span - Regen()
    if drain <= 1 then return nil end
    return est / drain
end

local function OnEvent(_, event, unit, kind, spellID)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_POWER_FREQUENT" then
        if unit ~= "player" or (kind ~= nil and kind ~= "MANA") then return end
        local cur = Number(Read(UnitPower, "player", MANA))
        if cur and last and cur < last then ruleUntil = GetTime() + RULE end
        last = cur
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit ~= "player" then return end
        local cost = ManaCost(Number(spellID))
        if cost > 0 then
            -- Spending mana starts the five-second rule, even while the game hides the amount.
            ruleUntil = GetTime() + RULE
            spent[#spent + 1] = { GetTime(), cost }
            if estimate and not Number(Read(UnitPower, "player", MANA)) then estimate = math.max(0, estimate - cost) end
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        fightStart, spent = GetTime(), {}
        P.Mana.Estimate()
    elseif event == "PLAYER_REGEN_ENABLED" then
        fightStart = nil
    end
    Draw()
end

local function OnUpdate(_, dt)
    -- The kept amount regenerates while the game hides the real one.
    if estimate and keptMax and not Number(Read(UnitPower, "player", MANA)) then
        estimate = math.min(keptMax, estimate + Regen() * dt)
    end
    tick = tick + dt
    if tick >= .25 and (fightStart or drinkStart or P.Drinking()) then Draw() end
    if tick >= .25 then tick = 0; if Remaining() > 0 or ruleUntil > 0 then Draw() end end
    if ruleUntil > 0 and Remaining() <= 0 then ruleUntil = 0; Draw() end
end

local function build()
    if holder then return end
    holder = CreateFrame("Frame", "DaylightHealerAuraMana", P.Center)
    holder:SetFrameStrata("LOW")
    panel = P.Panel.New(holder, "bottom")
    P.Mana._panel = panel   -- for the offline tests
    P.RegisterLabel("mana", panel)
    panel.frame:SetPoint("CENTER")
    holder:SetSize(panel.frame:GetSize())
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", OnEvent)
end

local EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "UNIT_MAXPOWER" }
-- Sitting down to drink, or getting up: show or hide the bar for it.
local drinkWatch = CreateFrame("Frame")
pcall(drinkWatch.RegisterUnitEvent, drinkWatch, "UNIT_AURA", "player")
drinkWatch:SetScript("OnEvent", function() pcall(P.ApplyAlpha); Draw() end)

function P.Mana.Refresh()
    if not P.Get("mana.enabled") then
        if active then
            active = false
            events:UnregisterAllEvents()
            holder:SetScript("OnUpdate", nil)
            panel:Clear()
            holder:Hide()
        end
        return
    end
    build()
    if not active then
        active = true
        for _, e in ipairs(EVENTS) do pcall(events.RegisterEvent, events, e) end
        pcall(events.RegisterUnitEvent, events, "UNIT_POWER_FREQUENT", "player")
        pcall(events.RegisterUnitEvent, events, "UNIT_POWER_UPDATE", "player")
        pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
        last = Number(Read(UnitPower, "player", MANA))
        holder:SetScript("OnUpdate", OnUpdate)
    end
    holder:Show()
    P.Mana.Fit(holder, panel)
    Draw()
end

-- Lay a mana panel out where the settings say: the live one, or the options preview's (ctx).
function P.Mana.Fit(h, p, ctx)
    local position, _, bundled, length, bow = P.Place(h, "mana", ctx)
    p:Arrange(P.Shape(position))
    p:Geometry(length, bow, P.PanelLabels(position), P.Rung(position, bundled, "mana"))
    local size = P.Get("mana.scale") or 1
    p.frame:SetScale(size)
    p:TrackAlpha(P.Get("layout.track") or .15)
    h:SetSize(p.frame:GetWidth() * size, p.frame:GetHeight() * size)
end

-- A sample for the options preview: 60% mana.
function P.Mana.Sample(p)
    p:Paint(ManaPalette())
    p:Show(60, 100, P.Get("mana.text") and "60%" or nil)
end

function P.Mana.Debug()
    local cur, top = Read(UnitPower, "player", MANA), Read(UnitPowerMax, "player", MANA)
    local function d(v) if P.IsSecret(v) then return "secret" end return tostring(v) end
    return ("mana: %s / %s, five-second rule %.1fs left"):format(d(cur), d(top), Remaining())
end
