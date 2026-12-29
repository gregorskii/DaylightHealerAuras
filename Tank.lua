local _, P = ...
if P.Plugin.off then return end

-- Tank (above the character by default): the group's tank's health, so you can watch it without
-- looking down at the party frames. Green, orange under 50%, red under 25%, and a red flash when
-- it drops fast. The tank is whoever the group gave the tank role, else your focus.
--
-- In a fight the game may hide health numbers. The game's own status bar still fills the arc and
-- its color curves still color it; only the fast-drop flash needs plain numbers, so it rests then.

P.defaults.tank = { enabled = true, position = "above", order = 1, scale = 1, show = "inherit", text = true,
    name = false, flash = true, who = "auto", heals = true, hots = true, stun = true, plateSize = 18 }
-- A raid's second tank: the next one with the tank role or the main tank mark, or holding mobs the
-- first isn't. Nothing shows without one, so it's on to start; it sits just outside the first.
P.defaults.tank2 = { enabled = true, position = "above", order = 2, scale = 1, show = "inherit", text = true, plateSize = 18 }

local Number, Read, Bool = P.Number, P.Read, P.Bool
P.Tank = P.Tank or {}
-- One tank piece: the tank ("tank"), or a raid's second tank ("tank2"). Their switches are shared
-- (heals, stunned, flash, name: the Tank card); where each sits is its own.
local function Make(piece, frameName, M)
    local holder, panel, active, events
    local ORANGE_AT, RED_AT = 50, 25
    local SPIKE, WINDOW = 25, 1.5          -- a drop of this many percent within this many seconds flashes
    local history, flashUntil, tick = {}, 0, 0

    local function Unit()
        if piece == "tank2" then return P.SecondTankUnit() end
        local who = P.Get("tank.who")
        if who ~= "focus" then
            local tank = P.TankUnit()
            if tank then return tank end
        end
        if Bool(Read(UnitExists, "focus")) and not Bool(Read(UnitCanAttack, "player", "focus")) then return "focus" end
    end

    M.Unit = Unit   -- who this piece shows (TankDispel.lua watches the same one)

    local function Level(pct)
        if pct <= RED_AT then return "red" end
        if pct <= ORANGE_AT then return "orange" end
        return "green"
    end

    -- The level's palette in the color theme (Look > Colors): high, getting low, low.
    local ROLE = { green = "good", orange = "warn", red = "bad" }
    local function LevelPalette(level)
        return ROLE[level] and P.ThemeColor(ROLE[level]) or P.Panel.COLORS.grey
    end

    -- The same colors as curves over the health fraction, for hidden health (nil if the game can't).
    local curves, curvesFor
    local function Curves()
        if curves ~= nil and curvesFor == P.ThemeKey() then return curves or nil end
        curves, curvesFor = false, P.ThemeKey()
        if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return end
        local stops = { { 0, "red" }, { RED_AT / 100, "red" }, { RED_AT / 100 + .001, "orange" },
            { ORANGE_AT / 100, "orange" }, { ORANGE_AT / 100 + .001, "green" }, { 1, "green" } }
        local made = {}
        for layer = 1, 3 do
            local ok, c = pcall(C_CurveUtil.CreateColorCurve)
            if not ok or not c then return end
            if Enum and Enum.LuaCurveType and c.SetType then pcall(c.SetType, c, Enum.LuaCurveType.Linear) end
            for _, stop in ipairs(stops) do
                local rgb = LevelPalette(stop[2])[layer]
                pcall(c.AddPoint, c, stop[1], CreateColor(rgb[1], rgb[2], rgb[3], 1))
            end
            made[layer] = c
        end
        curves = made
        return made
    end

    -- Paint by hidden health: each layer's color comes from the game, through its curve.
    local function PaintHidden(unit)
        local c = Curves()
        if not (c and UnitHealthPercent) then return false end
        local colors = {}
        for layer = 1, 3 do
            local ok, col = pcall(UnitHealthPercent, unit, true, c[layer])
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

    local function PercentText(unit, cur, most)
        if not P.Get(piece .. ".text") then return nil end
        local c, m = Number(cur), Number(most)
        if c and m and m > 0 then return ("%d%%"):format(math.floor(100 * c / m + .5)) end
        local scale = CurveConstants and CurveConstants.ScaleTo100
        if scale and UnitHealthPercent then
            local ok, pct = pcall(UnitHealthPercent, unit, true, scale)
            if ok then
                local done, text = pcall(string.format, "%.0f%%", pct)
                if done then return text end
            end
        end
    end

    local function NameText(unit)
        if not P.Get("tank.name") then return nil end
        local name = Read(UnitName, unit)
        if type(name) == "string" and not P.IsSecret(name) then return name end
    end

    -- A fast drop: the plain percent fell by SPIKE within WINDOW seconds.
    local function Spiked(pct)
        local now = GetTime()
        history[#history + 1] = { now, pct }
        while history[1] and now - history[1][1] > WINDOW do table.remove(history, 1) end
        local top = pct
        for _, h in ipairs(history) do if h[2] > top then top = h[2] end end
        return top - pct >= SPIKE
    end

    -- Heals on their way to the tank, in Daylight UI's incoming-heal color, then your HoT healing still
    -- to come (HoT prediction) in its color: plates past the health, on the arc.
    local function HealColor()
        local ok, c = pcall(DaylightUI.Get, DaylightUI, "UnitFrames", "colors.healColor")
        if ok and type(c) == "table" then
            local r, g, b = c[1] or c.r, c[2] or c.g, c[3] or c.b
            if type(r) == "number" and type(g) == "number" and type(b) == "number" then return { r, g, b, .8 } end
        end
        return { .55, .95, .6, .8 }
    end

    local function Heals(unit, most)
        local incoming = P.Get("tank.heals") and Read(UnitGetIncomingHeals, unit) or nil
        local hot
        if P.Get("tank.hots") and P.HotPrediction and P.HotPrediction.Get then
            local own, other = P.HotPrediction.Get(unit)
            local sum = (Number(own) or 0) + (Number(other) or 0)
            if sum > 0 then hot = sum end
        end
        if incoming == nil and hot == nil then panel:Predict(nil, nil, nil); return end
        panel:Predict(incoming or 0, hot or 0, most, HealColor(), P.HotPredictionAppearance().color)
    end

    -- ---------------------------------------------------------------------------------------------
    -- The tank stunned (or feared, asleep, polymorphed...): nobody's holding the mobs and the damage is
    -- coming, so the arc turns violet and says so, with the time left. The game's loss-of-control
    -- report for the unit first; else a harmful aura known for it, by name (where the game shows them).
    -- ---------------------------------------------------------------------------------------------

    local CC_TYPES = { STUN = "STUNNED", STUN_MECHANIC = "STUNNED", FEAR = "FEARED", FEAR_MECHANIC = "FEARED",
        CHARM = "CHARMED", CONFUSE = "DISORIENTED", POSSESS = "CHARMED", SLEEP = "ASLEEP", ROOT = nil }
    local CC_NAMES = {
        ["Hammer of Justice"] = "STUNNED", ["Kidney Shot"] = "STUNNED", ["Cheap Shot"] = "STUNNED", ["Bash"] = "STUNNED",
        ["War Stomp"] = "STUNNED", ["Knockdown"] = "STUNNED", ["Charge Stun"] = "STUNNED", ["Intercept Stun"] = "STUNNED",
        ["Mace Stun Effect"] = "STUNNED", ["Stun"] = "STUNNED", ["Thunderclap"] = nil, ["Pummel"] = nil,
        ["Intimidating Shout"] = "FEARED", ["Psychic Scream"] = "FEARED", ["Fear"] = "FEARED", ["Howl of Terror"] = "FEARED",
        ["Terrify"] = "FEARED", ["Polymorph"] = "POLYMORPHED", ["Sleep"] = "ASLEEP", ["Hibernate"] = "ASLEEP",
        ["Gouge"] = "STUNNED", ["Sap"] = "STUNNED", ["Mind Control"] = "CHARMED", ["Dominate Mind"] = "CHARMED",
    }

    -- What's holding the tank and for how long (seconds, or nil when unknown); nil when nothing is.
    function P.Tank.CC(unit)
        local LOC = C_LossOfControl
        if LOC and LOC.GetActiveLossOfControlDataCountByUnit and LOC.GetActiveLossOfControlDataByUnit then
            local n = Number(Read(LOC.GetActiveLossOfControlDataCountByUnit, unit)) or 0
            for i = 1, n do
                local d = Read(LOC.GetActiveLossOfControlDataByUnit, unit, i)
                if type(d) == "table" and not P.IsSecret(d) then
                    local word = type(d.locType) == "string" and not P.IsSecret(d.locType) and CC_TYPES[d.locType]
                    if word then return word, Number(d.timeRemaining) end
                end
            end
        end
        local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
        if not get then return nil end
        for i = 1, 40 do
            local aura = Read(get, unit, i, "HARMFUL")
            if aura == nil or P.IsSecret(aura) then break end
            local name = aura.name
            local word = type(name) == "string" and not P.IsSecret(name) and CC_NAMES[name]
            if word then
                local expires = Number(aura.expirationTime)
                return word, expires and expires > 0 and math.max(0, expires - GetTime()) or nil
            end
        end
    end


    local stunText

    local function ShowCC(word, left)
        if not stunText then return end
        if not word then stunText:Hide(); return end
        stunText:SetText(left and ("%s  %.0fs"):format(word, math.ceil(left)) or word)
        local c = P.ThemeColor("stun")[3]
        stunText:SetTextColor(c[1], c[2], c[3])
        stunText:Show()
    end

    local function Draw()
        if not active then return end
        if P.Unlocked() then
            M.Sample(panel)
            return
        end
        local unit = Unit()
        if not unit then panel:Clear(); ShowCC(nil); return end
        if Bool(Read(UnitIsDeadOrGhost, unit)) then
            ShowCC(nil)
            panel.state = "dead"
            panel:Paint("grey", true)
            panel:Show(0, 1, "Dead")
            panel:SubText(NameText(unit))
            return
        end
        local cur, most = Read(UnitHealth, unit), Read(UnitHealthMax, unit)
        local c, m = Number(cur), Number(most)
        local pct = c and m and m > 0 and 100 * c / m
        if pct then
            panel.state = Level(pct)   -- for the bundle legend's most urgent number
            -- The lowest the tank got this fight, for the heal coach.
            if piece == "tank" and P.Fighting() then P.Tank.lowest = math.min(P.Tank.lowest or 100, pct) end
            panel:Paint(LevelPalette(panel.state))
            if P.Get("tank.flash") and Spiked(pct) then flashUntil = GetTime() + 1 end
        else
            panel.state = nil
        end
        if not pct and not PaintHidden(unit) then
            panel:Paint("grey", true)
        end
        if not panel:Show(cur, most, PercentText(unit, cur, most)) then return end
        panel:SubText(NameText(unit))
        Heals(unit, most)
        -- Stunned (or the like): violet, pulsing, and said in words over the arc.
        local word, left
        if P.Get("tank.stun") then word, left = P.Tank.CC(unit) end
        if word then
            panel:Paint(P.ThemeColor("stun"), true)
            panel.ccPulse = true
        else
            panel.ccPulse = nil
        end
        ShowCC(word, left)
    end

    local function OnUpdate(_, dt)
        tick = tick + dt
        local now = GetTime()
        if flashUntil > now and DaylightUI.Motion.On() then
            panel:Glow(.2 + .5 * (.5 + .5 * math.sin(now * 14)))
        elseif panel.ccPulse and DaylightUI.Motion.On() then
            panel:Glow(.25 + .4 * (.5 + .5 * math.sin(now * 8)))
        end
        if tick >= .2 then tick = 0; Draw() end
    end

    local function build()
        if holder then return end
        holder = CreateFrame("Frame", frameName, P.Center)
        holder:SetFrameStrata("LOW")
        panel = P.Panel.New(holder, "top")
        panel.frame:SetPoint("CENTER")
        M._panel = panel   -- for the offline tests
        P.RegisterLabel(piece, panel)
        -- "STUNNED 3s", big and violet, just past the arc's outer side.
        stunText = P.API.Text(panel.frame, "head", "CENTER")
        stunText:SetTextColor(.85, .6, 1)
        stunText:SetShadowColor(0, 0, 0, 1)
        stunText:SetShadowOffset(1, -1)
        stunText:SetPoint("BOTTOM", panel.body, "TOP", 0, 4)
        stunText:Hide()
        M._stunText = stunText   -- for the offline tests
        holder:SetSize(panel.frame:GetSize())
        events = CreateFrame("Frame")
        events:SetScript("OnEvent", function(_, event, unit)
            if event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
                local mine = Unit()
                if not (mine and type(unit) == "string" and not P.IsSecret(unit) and Bool(Read(UnitIsUnit, unit, mine))) then return end
            end
            Draw()
        end)
    end

    local EVENTS = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED",
        "PLAYER_FOCUS_CHANGED", "PLAYER_ENTERING_WORLD" }

    function M.Refresh()
        if not P.Get(piece .. ".enabled") or (piece == "tank2" and not P.Get("tank.enabled")) then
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
            holder:SetScript("OnUpdate", OnUpdate)
        end
        holder:Show()
        M.Fit(holder, panel)
        Draw()
    end

    -- Lay a tank panel out where the settings say: the live one, or the options preview's (ctx).
    function M.Fit(h, p, ctx)
        p.gradient = P.GradientFor(piece)
        local position, _, bundled, length, bow, path = P.Place(h, piece, ctx)
        P.FitPanel(p, piece, position, bundled, length, bow, path)
        p.palette = nil
        -- With heals on the arc it fills smoothly (the game's fill), so they start where the health ends.
        local predict = P.Get("tank.heals") or P.Get("tank.hots")
        if predict then p:EnablePredict() end
        p.forceNative = predict and true or nil
        local size = P.Get(piece .. ".scale") or 1
        p.frame:SetScale(size)
        p:TrackAlpha(P.Get("layout.track") or .15)
        h:SetSize(p.frame:GetWidth() * size, p.frame:GetHeight() * size)
    end

    -- A sample for the options preview and Test frame: a tank at 70%.
    function M.Sample(p)
        local second = piece == "tank2"
        p:Paint(LevelPalette(second and "orange" or "green"))
        p:Show(second and 45 or 70, 100, P.Get(piece .. ".text") and (second and "45%" or "70%") or nil)
        p:Predict(P.Get("tank.heals") and 12 or nil, P.Get("tank.hots") and 8 or nil, 100, HealColor(),
            P.HotPredictionAppearance().color)
        -- Your real tank's name when there is one, else a stand-in.
        local unit = Unit()
        p:SubText(P.Get("tank.name") and (unit and NameText(unit) or (second and "Tank 2" or "Tank")) or nil)
    end

    function M.Flashing() return flashUntil > GetTime() end

    function M.Debug()
        local unit = Unit()
        if not unit then return piece .. ": none (no group tank role, no friendly focus)" end
        local function d(v) if P.IsSecret(v) then return "secret" end return tostring(v) end
        return ("%s: %s (%s, found by %s), health %s / %s"):format(piece, unit, d(Read(UnitName, unit)),
            unit == "focus" and "focus" or tostring(P.tankHow),
            d(Read(UnitHealth, unit)), d(Read(UnitHealthMax, unit)))
    end
end

P.Tank2 = P.Tank2 or {}
Make("tank", "DaylightHealerAuraTank", P.Tank)
Make("tank2", "DaylightHealerAuraTank2", P.Tank2)
