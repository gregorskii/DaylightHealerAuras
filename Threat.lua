local _, P = ...
if P.Plugin.off then return end

-- Threat (left of the character): how close you are to pulling a mob off the tank. It watches the
-- mob in the fight you're closest to pulling: your target if it's an enemy, the tank's target, and
-- the enemies with nameplates. Full = 100% = you take aggro. Green, orange from 80% (pulsing),
-- red at 100% or once a mob is on you.
--
-- In a fight the game may hide threat numbers from addons. A hidden percentage still fills the
-- column (the game's own status bar draws it) and is still colored (through the game's color
-- curves), but can't be compared, so it then watches the first enemy of that list.

P.defaults.threat = { enabled = true, side = "left", scale = 1, show = "inherit", hideTank = true,
    palette = "daylight", warnAt = 80, pulse = true, text = true, order = 2, plateSize = 18 }

local Number, Read = P.Number, P.Read
local holder, panel, active
local elapsedSince, pulse = 0, 0

local function Bool(v) return not P.IsSecret(v) and v == true end

local Role, TankUnit = P.Role, P.TankUnit

local function Hostile(unit)
    return Bool(Read(UnitExists, unit)) and Bool(Read(UnitCanAttack, "player", unit))
        and not Bool(Read(UnitIsDeadOrGhost, unit))
end

-- The enemies worth watching, best first.
local function Candidates()
    -- Nameplates are one mob each; only the named units can repeat one of them.
    local list, named = {}, {}
    local function add(unit, isNamed)
        if not Hostile(unit) then return end
        for _, other in ipairs(named) do
            if Bool(Read(UnitIsUnit, unit, other)) then return end
        end
        if isNamed then named[#named + 1] = unit end
        list[#list + 1] = unit
    end
    add("target", true)
    local tank = TankUnit()
    if tank then add(tank .. "target", true) end
    add("focus", true)
    for i = 1, 40 do add("nameplate" .. i) end
    return list
end

-- One mob's reading: status (0-3) and scaled percent (100 = you pull it), plain or hidden.
local function Reading(unit)
    local ok, tanking, status, scaled = pcall(UnitDetailedThreatSituation, "player", unit)
    if not ok then return end
    return { unit = unit, tanking = tanking, status = status, scaled = scaled }
end

-- The mob you're closest to pulling. Plain readings are compared; hidden ones can't be, so the
-- first hidden reading stands in when nothing plain is on a threat list.
local function Worst()
    local best, fallback
    for _, unit in ipairs(Candidates()) do
        local r = Reading(unit)
        if r then
            local status, scaled = Number(r.status), Number(r.scaled)
            if status or scaled then
                local rank = (status or 0) * 1000 + (scaled or 0)
                if not best or rank > best.rank then r.rank = rank; best = r end
            elseif not fallback and (P.IsSecret(r.status) or P.IsSecret(r.scaled)) then
                fallback = r
            end
        end
    end
    return best or fallback
end

local RED_AT = 100
local function WarnAt() return math.min(99, math.max(1, P.Get("threat.warnAt") or 80)) end

-- safe / warn / danger, in the chosen colors.
local PALETTES = {
    classic = { safe = "green", warn = "orange", danger = "red" },
    colorblind = { safe = { .30, .60, 1 }, warn = { 1, .80, .10 }, danger = { .95, .25, .85 } },
}
local function Palette(level)
    if level == "unknown" then return P.Panel.COLORS.grey end
    local choice = P.Get("threat.palette") or "daylight"
    if choice == "daylight" then
        local ok, ink = pcall(P.API.Colors)
        local key = level == "safe" and "GOOD" or level == "warn" and "WARN" or "BAD"
        local c = ok and type(ink) == "table" and ink[key]
        if c then return P.Panel.FromColor(c[1], c[2], c[3]) end
        choice = "classic"
    end
    local pick = (PALETTES[choice] or PALETTES.classic)[level]
    if type(pick) == "string" then return P.Panel.COLORS[pick] end
    return P.Panel.FromColor(pick[1], pick[2], pick[3])
end

local function Level(status, scaled)
    if status and status >= 2 then return "danger" end
    if scaled then
        if scaled >= RED_AT then return "danger" end
        if scaled >= WarnAt() then return "warn" end
        return "safe"
    end
    if status == 1 then return "warn" end
    if status == 0 then return "safe" end
    return "unknown"
end

-- The same colors as curves over the percent, for when the game hides it (nil if it can't).
local curves
local function Curves()
    if curves ~= nil then return curves or nil end
    curves = false
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return end
    local warn = WarnAt()
    local stops = { { 0, "safe" }, { warn - .01, "safe" }, { warn, "warn" },
        { RED_AT - .01, "warn" }, { RED_AT, "danger" } }
    local made = {}
    for layer = 1, 3 do
        local ok, c = pcall(C_CurveUtil.CreateColorCurve)
        if not ok or not c then return end
        if Enum and Enum.LuaCurveType and c.SetType then pcall(c.SetType, c, Enum.LuaCurveType.Linear) end
        for _, stop in ipairs(stops) do
            local rgb = Palette(stop[2])[layer]
            pcall(c.AddPoint, c, stop[1], CreateColor(rgb[1], rgb[2], rgb[3], 1))
        end
        made[layer] = c
    end
    curves = made
    return made
end

local function PercentText(scaled)
    local plain = Number(scaled)
    if plain then return ("%d%%"):format(math.floor(plain + .5)) end
    if P.IsSecret(scaled) then
        local ok, text = pcall(string.format, "%.0f%%", scaled)
        if ok then return text end
    end
end

-- Threat only means something in a fight; when else it shows is its Show setting (Layout.lua).
local function ShouldShow()
    if P.Get("threat.hideTank") and Role("player") == "TANK" then return false end
    return P.Fighting()
end

local function Draw()
    if not active then return end
    if P.Unlocked() then
        panel:Paint(Palette("warn"))
        panel.state = "warn"
        panel:Show(85, 100, P.Get("threat.text") and "85%" or nil)
        pulse = 0
        return
    end
    local r = ShouldShow() and Worst()
    if not r then panel:Clear(); pulse = 0; return end
    local status, scaled = Number(r.status), Number(r.scaled)
    local level = Level(status, scaled)
    panel.state = level   -- for the bundle legend's most urgent number
    local c = level == "unknown" and P.IsSecret(r.scaled) and Curves()
    if not (c and panel:PaintValue(c, r.scaled)) then panel:Paint(Palette(level)) end
    local amount = r.scaled
    if amount == nil and status then amount = status * 33 end
    if not panel:Show(amount, 100, P.Get("threat.text") and PercentText(r.scaled) or nil) then pulse = 0; return end
    pulse = P.Get("threat.pulse") and (level == "warn" or level == "danger") and 1 or 0
end

local function OnUpdate(_, dt)
    elapsedSince = elapsedSince + dt
    if pulse > 0 and DaylightUI.Motion.On() then
        panel:Glow(.2 + .25 * (.5 + .5 * math.sin(GetTime() * 6)))
    end
    -- Threat changes on every hit; a light poll catches what the events don't report.
    if elapsedSince >= .2 then elapsedSince = 0; Draw() end
end

local events
local function build()
    if holder then return end
    holder = CreateFrame("Frame", "DaylightHealerAuraThreat", P.Center)
    holder:SetFrameStrata("LOW")
    panel = P.Panel.New(holder, "left")
    P.Threat._panel = panel   -- for the offline tests
    P.RegisterLabel("threat", panel)
    panel.frame:SetPoint("CENTER")
    holder:SetSize(panel.frame:GetSize())
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function() Draw() end)
end

local EVENTS = { "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "PLAYER_TARGET_CHANGED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "NAME_PLATE_UNIT_REMOVED" }

P.Threat = {}
function P.Threat.Refresh()
    if not P.Get("threat.enabled") then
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
    curves = nil   -- colors or the warning point may have changed
    P.Threat.Fit(holder, panel)
    Draw()
end

-- Lay a threat panel out where the settings say: the live one, or the options preview's (ctx).
function P.Threat.Fit(h, p, ctx)
    local position, _, bundled, length, bow = P.Place(h, "threat", ctx)
    p:Arrange(P.Shape(position))
    p:Geometry(length, bow, P.PanelLabels(position), P.Rung(position, bundled, "threat"))
    p.palette = nil
    local size = P.Get("threat.scale") or 1
    p.frame:SetScale(size)
    p:TrackAlpha(P.Get("layout.track") or .15)
    h:SetSize(p.frame:GetWidth() * size, p.frame:GetHeight() * size)
end

-- A sample for the options preview: close to pulling, in the warning color.
function P.Threat.Sample(p)
    local warn = math.min(95, WarnAt() + 5)
    p.state = "warn"
    p:Paint(Palette("warn"))
    p:Show(warn, 100, P.Get("threat.text") and (warn .. "%") or nil)
end

local function Describe(v)
    if P.IsSecret(v) then return "secret" end
    return tostring(v)
end

-- What the game answers about threat right now, for /dui aura debug.
function P.Threat.Debug()
    local lines = {}
    local tank = TankUnit()
    lines[#lines + 1] = ("threat: in group %s, tank %s, your role %s, in combat %s, showing %s"):format(
        tostring(Bool(Read(IsInGroup))), tostring(tank), tostring(Role("player")),
        tostring(P.Fighting()) .. " (the game says " .. (P.IsSecret(Read(InCombatLockdown)) and "secret" or tostring(Read(InCombatLockdown))) .. ")",
        tostring(ShouldShow()))
    local list = Candidates()
    if #list == 0 then lines[#lines + 1] = "threat: no enemies to watch (target one, or turn on enemy nameplates)" end
    for i, unit in ipairs(list) do
        if i > 6 then break end
        local r = Reading(unit) or {}
        lines[#lines + 1] = ("threat: %s (%s): status %s, %s%%, tanking %s"):format(unit,
            Describe(Read(UnitName, unit)), Describe(r.status), Describe(r.scaled), Describe(r.tanking))
    end
    return lines
end
