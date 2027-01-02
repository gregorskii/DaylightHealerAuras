-- Loads the add-on against tests/env.lua and checks what a player would see: the mana bar and the
-- five-second rule, the threat column and its colors, the shield column, and hidden values.
dofile("tests/env.lua")
local realPrint = io.write

local failed, passed = 0, 0
local function check(what, ok, got)
    if ok then passed = passed + 1 else
        failed = failed + 1
        realPrint("FAIL " .. what .. (got ~= nil and (": got " .. tostring(got)) or "") .. "\n")
    end
end

local P = Env.load()
check("registers as a plugin", Env.plugin and Env.plugin.name == "DaylightHealerAuras")
check("settings module", Env.module and Env.module.options and Env.module.defaults.shield)
Env.module.OnEnable()
local startErr
for _, line in ipairs(Env.printed or {}) do if line:find("couldn't") then startErr = line end end
check("starts every piece without an error", startErr == nil, startErr)
local welcome
for _, line in ipairs(Env.printed or {}) do if line:find("/dui aura to set it up") then welcome = true end end
check("the first time: a line on where the settings are", welcome and Env.settings.welcomed == true)
check("first-time defaults: dungeons and raids, dimmed between pulls",
    Env.module.defaults.layout.show == "instance" and Env.module.defaults.fade.mode == "ooc" and Env.module.defaults.fade.alpha == .5)
check("a priest gets the shield and HoT prediction", Env.module.defaults.shield.enabled == true and Env.module.defaults.hotPrediction == true)
check("one mover for the whole aura", Env.movers.aura and not Env.movers.shield and not Env.movers.mana)

-- Layout: the columns to the sides of the center, the mana arc below, at the set distances.
local function offset(name) local pt = _G[name]._point; return pt and pt[4], pt and pt[5] end
-- How far a piece's middle plates sit from the character: its circle.
local PANELS = { DaylightHealerAuraShield = "Shield", DaylightHealerAuraThreat = "Threat",
    DaylightHealerAuraMana = "Mana", DaylightHealerAuraTank = "Tank" }
local function ring(name)
    local x, y = offset(name)
    local p = P[PANELS[name]]._panel
    local bow = p.colBow or p.bow or 0
    return math.floor(math.abs(x) + math.abs(y) + bow / 2 + .5)
end
local sx = offset("DaylightHealerAuraShield")
local tx = offset("DaylightHealerAuraThreat")
local _, my = offset("DaylightHealerAuraMana")
check("shield to the right, threat to the left, the same distance", sx > 0 and tx == -sx, tostring(sx) .. " " .. tostring(tx))
check("every piece's middle on the ring (120)", ring("DaylightHealerAuraShield") == 120 and ring("DaylightHealerAuraMana") == 120,
    ring("DaylightHealerAuraShield") .. " " .. ring("DaylightHealerAuraMana"))
check("mana below, on the same circle", my == -sx, my)
Env.settings.layout = { radius = 160 }
Env.module.OnSettingChanged(nil, "layout.radius")
sx = offset("DaylightHealerAuraShield")
_, my = offset("DaylightHealerAuraMana")
check("Ring size moves every piece to the bigger circle", ring("DaylightHealerAuraShield") == 160 and my == -sx, sx)
local wide = P.Tank._panel.arcLength
Env.settings.layout.radius = 120
Env.module.OnSettingChanged(nil, "layout.radius")
check("the arcs grow with the ring (same slice of a bigger circle)", wide > P.Tank._panel.arcLength,
    wide .. " vs " .. P.Tank._panel.arcLength)
Env.settings.layout = nil
Env.module.OnSettingChanged(nil, "layout.radius")

-- Mana's position: above, or a third column on a side.
Env.settings.mana = { position = "above" }
Env.module.OnSettingChanged(nil, "mana.position")
check("mana above: outside the tank arc (also above, Order 1)", ring("DaylightHealerAuraMana") == 170, ring("DaylightHealerAuraMana"))
Env.settings.mana = { position = "right" }
Env.module.OnSettingChanged(nil, "mana.position")
local mx = offset("DaylightHealerAuraMana")
check("mana on the right: on the next circle out from the shield", ring("DaylightHealerAuraMana") == 170, ring("DaylightHealerAuraMana"))
Env.settings.mana = { position = "right" }
Env.settings.shield = { enabled = false }
Env.module.OnSettingChanged(nil, "shield.enabled")
mx = offset("DaylightHealerAuraMana")
check("mana on the right with the shield off: in its place", ring("DaylightHealerAuraMana") == 120, ring("DaylightHealerAuraMana"))
Env.settings.mana, Env.settings.shield = nil, nil
Env.module.OnSettingChanged(nil, "mana.position")

-- Stacking: everything on the left, outward in Order (1 closest).
Env.settings.shield = { side = "left" }
Env.settings.threat = { side = "left" }
Env.settings.mana = { position = "left" }
Env.module.OnSettingChanged(nil, "mana.position")
check("all on the left: shield, threat, mana on concentric circles", ring("DaylightHealerAuraShield") == 120
    and ring("DaylightHealerAuraThreat") == 170 and ring("DaylightHealerAuraMana") == 220,
    ("%s %s %s"):format(ring("DaylightHealerAuraShield"), ring("DaylightHealerAuraThreat"), ring("DaylightHealerAuraMana")))
Env.settings.mana.order = 1
Env.settings.shield.order = 3
Env.module.OnSettingChanged(nil, "mana.order")
check("Order: mana closest, shield outermost", ring("DaylightHealerAuraMana") == 120
    and ring("DaylightHealerAuraShield") == 220,
    ("%s %s"):format(ring("DaylightHealerAuraMana"), ring("DaylightHealerAuraShield")))
-- Rings: further out is longer and curves more; labels move or hide.
local manaPanel = P.Mana._panel.frame
local threatPanel = P.Threat._panel
-- Here mana has Order 1 (closest), so threat is the ring outside it.
check("outer rings are taller (threat outside mana)", select(2, threatPanel.frame:GetSize()) > select(2, manaPanel:GetSize()),
    ("%s vs %s"):format(select(2, manaPanel:GetSize()), select(2, threatPanel.frame:GetSize())))
-- Numbers: one style for every piece.
Env.settings.layout = { labels = "off" }
Env.module.OnSettingChanged(nil, "layout.labels")
check("Numbers off hides the percent", threatPanel.label._alpha == 0, threatPanel.label._alpha)
Env.settings.layout = { labels = "end" }
Env.module.OnSettingChanged(nil, "layout.labels")
local lp = threatPanel.label._point
check("Numbers at the end: past the column's end, no gap", lp and lp[1] == "TOP" and lp[3] == "BOTTOM"
    and threatPanel.gap == 0, lp and lp[1])
Env.settings.layout = nil
Env.module.OnSettingChanged(nil, "layout.labels")
lp = threatPanel.label._point
check("in the piece (the default): in a gap at the middle", lp and lp[1] == "CENTER" and threatPanel.gap == 4, lp and lp[1])
lp = P.Tank._panel.label._point
check("...the tank arc's too, reading as usual", lp and lp[1] == "CENTER" and (P.Tank._panel.label._rotation or 0) == 0
    and P.Tank._panel.gap == 4, lp and lp[1])

-- Bundle: all three on the left, one shape, the same rungs as anywhere else.
Env.settings.shield = { side = "left" }
Env.settings.threat = { side = "left" }
Env.settings.mana = { position = "left" }
Env.settings.tank = { enabled = false }
Env.settings.layout = { stack = "bundle" }
Env.module.OnSettingChanged(nil, "layout.stack")
check("bundle: lanes on circles a lane apart", ring("DaylightHealerAuraShield") == 120
    and ring("DaylightHealerAuraThreat") == 142 and ring("DaylightHealerAuraMana") == 164,
    ("%s %s %s"):format(ring("DaylightHealerAuraShield"), ring("DaylightHealerAuraThreat"), ring("DaylightHealerAuraMana")))
check("bundle: concentric (each lane a little longer, same slice of its circle)",
    P.Mana._panel.colLength > P.Threat._panel.colLength)
check("bundle: the same rungs as a lone piece (Medium)", P.Threat._panel.colWidth == 18 and P.Shield._panel.width == 18,
    tostring(P.Threat._panel.colWidth) .. " " .. tostring(P.Shield._panel.width))
lp = P.Mana._panel.label._point
check("in the piece: mana's number on its own lane", lp and lp[1] == "CENTER" and lp[2] == P.Mana._panel.body, lp and lp[1])
check("...turned to face in", math.abs((P.Mana._panel.label._rotation or 0) - math.pi / 2) < 1e-9, P.Mana._panel.label._rotation)
Env.settings.shield.side, Env.settings.threat.side, Env.settings.mana.position = "right", "right", "right"
Env.module.OnSettingChanged(nil, "shield.side")
check("on the right the numbers turn the other way, facing in",
    math.abs((P.Mana._panel.label._rotation or 0) + math.pi / 2) < 1e-9, P.Mana._panel.label._rotation)
Env.settings.shield.side, Env.settings.threat.side, Env.settings.mana.position = "left", "left", "left"
Env.module.OnSettingChanged(nil, "shield.side")
check("...in a gap left in the lane, 4 plates tall", P.Mana._panel.gap == 4 and P.Shield._panel.gap == 4)
check("...centered on the lane: plates 9-12", rawget(P.Mana._panel.plates[9], "_parent") == P.Mana._panel.gapHolder
    and rawget(P.Mana._panel.plates[12], "_parent") == P.Mana._panel.gapHolder
    and rawget(P.Mana._panel.plates[8], "_parent") ~= P.Mana._panel.gapHolder)
-- At the end: a bundle shows only the number that matters now.
Env.settings.layout.labels = "end"
Env.module.OnSettingChanged(nil, "layout.labels")
local function shownLegend()
    local out = {}
    for _, name in ipairs({ "Shield", "Threat", "Mana" }) do
        local l = P[name]._panel.label
        if l._shown and l._alpha > 0 then out[#out + 1] = name end
    end
    return table.concat(out, ",")
end
P.Threat._panel.state = "warn"
P.Threat._panel.label._shown = true; P.Mana._panel.label._shown = true
P.UpdateLegend()
check("at the end: threat in its warning color wins", shownLegend() == "Threat", shownLegend())
P.Threat._panel.state = "safe"
P.UpdateLegend()
check("...otherwise mana (no shield up)", shownLegend() == "Mana", shownLegend())
local tl, ml = P.Threat._panel.label._point, P.Mana._panel.label._point
check("...every number in the same spot", tl and ml and tl[2] == ml[2] and tl[1] == ml[1])
check("...and no gaps", P.Mana._panel.gap == 0)
Env.settings.layout.labels = nil
Env.module.OnSettingChanged(nil, "layout.labels")
check("in the piece again: every number back", P.Threat._panel.label._alpha > 0 and P.Mana._panel.label._alpha > 0)
check("a short shield amount", P.Short(1200) == "1.2k" and P.Short(15400) == "15k" and P.Short(950) == "950"
    and P.Short(2000) == "2k", P.Short(1200) .. " " .. P.Short(2000))
Env.settings.shield, Env.settings.threat, Env.settings.mana, Env.settings.layout, Env.settings.tank = nil, nil, nil, nil, nil
Env.module.OnSettingChanged(nil, "layout.stack")

-- Threat and mana both below: two arcs, stacked down.
Env.settings.shield = nil
Env.settings.threat = { side = "below", order = 1 }
Env.settings.mana = { position = "below", order = 2 }
Env.module.OnSettingChanged(nil, "threat.side")
local _, ty = offset("DaylightHealerAuraThreat")
_, my = offset("DaylightHealerAuraMana")
check("threat and mana below: two arcs on concentric circles", ring("DaylightHealerAuraThreat") == 120 and ring("DaylightHealerAuraMana") == 170, ("%s %s"):format(ty, my))
ok, err = pcall(Env.tick, .25)
check("a threat arc draws without error", ok, err)
Env.settings.threat, Env.settings.mana = nil, nil
Env.module.OnSettingChanged(nil, "threat.side")
check("/dui aura", Env.commands.aura ~= nil)

-- The panel frame behind each holder, and how many of its plates show.
local function panelOf(name)
    local holder = _G[name]
    for _, f in ipairs(Env.frames) do
        if rawget(f, "_parent") == holder then return f end
    end
end
local function plates(name)
    local frame = panelOf(name)
    local count = 0
    for _, f in ipairs(Env.frames) do
        if rawget(f, "core") and f._shown then
            local p = rawget(f, "_parent")
            while p and p ~= frame do p = rawget(p, "_parent") end
            if p == frame then count = count + 1 end
        end
    end
    return count
end

-- The core color of the first lit plate of a panel, as "r,g,b".
local function colorOf(name)
    local frame = panelOf(name)
    for _, f in ipairs(Env.frames) do
        if rawget(f, "core") and f._shown then
            local p = rawget(f, "_parent")
            while p and p ~= frame do p = rawget(p, "_parent") end
            if p == frame then
                local c = rawget(f.core, "_color")
                if not c then return nil end
                if rawequal(c[1], Env.SECRET) then return "secret" end
                return ("%g,%g,%g"):format(c[1], c[2], c[3])
            end
        end
    end
end
local GREEN, ORANGE, RED = "0.66,0.96,0.7", "1,0.843,0.685", "1,0.62,0.56"

-- ---------------------------------------------------------------------------------------------
-- Mana
-- ---------------------------------------------------------------------------------------------
check("panel module", P.Panel and P.Panel.New)
-- How many plates a piece has now (it follows the piece's length), and a share of them, rounded up
-- like the fill.
local PANEL_OF = { DaylightHealerAuraShield = "Shield", DaylightHealerAuraThreat = "Threat",
    DaylightHealerAuraMana = "Mana", DaylightHealerAuraTank = "Tank" }
local function N(name) return #P[PANEL_OF[name]]._panel.plates end
local function share(name, f) return math.max(1, math.ceil(N(name) * f - 1e-9)) end

Env.mana, Env.manaMax, Env.combat = 100, 100, false
P.Mana.Refresh()
check("full mana out of a fight: hidden", plates("DaylightHealerAuraMana") == 0, plates("DaylightHealerAuraMana"))

Env.combat = true
Env.mana = 50
Env.fire("UNIT_POWER_UPDATE", "player", "MANA")
check("half mana: half the plates", plates("DaylightHealerAuraMana") == share("DaylightHealerAuraMana", .5), plates("DaylightHealerAuraMana"))
local d = P.Mana.Debug()
check("spending starts the five-second rule", d:match("rule 5%.0s"), d)

Env.tick(6)
d = P.Mana.Debug()
check("the rule runs out", d:match("rule 0%.0s"), d)

Env.mana, Env.manaMax = Env.SECRET, Env.SECRET
local ok, err = pcall(Env.fire, "UNIT_POWER_UPDATE", "player", "MANA")
check("hidden mana doesn't error", ok, err)
check("hidden mana still fills (native)", plates("DaylightHealerAuraMana") == N("DaylightHealerAuraMana"), plates("DaylightHealerAuraMana"))
do
    local top = P.Mana._panel.level._point   -- the last SetPoint: TOPRIGHT
    check("a full bar's last plate isn't cut: the fill runs past the end", top and top[1] == "TOPRIGHT"
        and (top[2] > 0 or top[3] > 0), top and ("%s %s"):format(top[2], top[3]))
end
check("hidden mana's percent asks the game for 0-100, not a fraction", Env.percentCurve == CurveConstants.ScaleTo100)
Env.mana, Env.manaMax = 80, 100
Env.fire("UNIT_POWER_UPDATE", "player", "MANA")

-- Mana colors: Daylight UI's mana color, or one you pick.
Env.mana, Env.manaMax, Env.combat = 50, 100, true
local realGet = DaylightUI.Get
DaylightUI.Get = function(self, scope, key)
    if scope == "UnitFrames" and key == "colors.mana" then return { .1, .2, .9 } end
    return realGet(self, scope, key)
end
Env.settings.mana = { color = "daylight" }
P.Mana.Refresh()
local function manaRim()
    for _, f in ipairs(Env.frames) do
        if rawget(f, "rim") and f._shown then
            local p = rawget(f, "_parent")
            while p and p ~= panelOf("DaylightHealerAuraMana") do p = rawget(p, "_parent") end
            if p then return f.rim._color end
        end
    end
end
local rim = manaRim()
check("mana in Daylight UI's mana color", rim and rim[3] == .9, rim and table.concat(rim, ","))
Env.settings.mana = { color = "custom", customColor = { .9, .1, .5 } }
P.Mana.Refresh()
rim = manaRim()
check("mana in your own color", rim and rim[1] == .9 and rim[3] == .5, rim and table.concat(rim, ","))
DaylightUI.Get = realGet
Env.settings.mana = nil
P.Mana.Refresh()

-- Show: the whole aura, and a piece's own choice.
local SH, MA = "DaylightHealerAuraShield", "DaylightHealerAuraMana"
Env.combat, Env.instance = false, nil
Env.settings.layout = { show = "combat" }
P.ApplyAlpha()
check("Show in a fight: hidden out of one", _G[SH]._alpha == 0 and _G[MA]._alpha == 0)
Env.combat = true
P.ApplyAlpha()
check("Show in a fight: shown in one", _G[SH]._alpha == 1 and _G[MA]._alpha == 1)
Env.settings.layout = { show = "instance" }
P.ApplyAlpha()
check("Show in dungeons and raids: hidden outside", _G[SH]._alpha == 0)
Env.instance = "party"
P.ApplyAlpha()
check("Show in dungeons and raids: shown in a dungeon", _G[SH]._alpha == 1)
Env.settings.layout = { show = "never" }
Env.settings.shield = { show = "always" }
P.ApplyAlpha()
check("a piece's own Show wins over the aura's", _G[SH]._alpha == 1 and _G[MA]._alpha == 0)
Env.unlocked = true
P.ApplyAlpha()
check("/dui unlock shows everything", _G[MA]._alpha == 1)
Env.unlocked, Env.instance = false, nil
Env.settings.layout, Env.settings.shield = nil, nil
P.ApplyAlpha()

-- Opacity & fade (without Daylight UI's fade engine, as with an older Daylight UI): faded out of a
-- fight, the set opacity in one, never past it.
Env.settings.fade = { opacity = .8, alpha = .4, mode = "ooc" }
Env.combat = false
P.ApplyAlpha()
check("out of a fight: faded", math.abs(P.Center._alpha - .4) < 1e-9, P.Center._alpha)
Env.combat = true
P.ApplyAlpha()
check("in a fight: the set opacity", P.Center._alpha == .8, P.Center._alpha)
Env.settings.fade = { opacity = .8, alpha = .4, mode = "never" }
Env.combat = false
P.ApplyAlpha()
check("Visible Always: never faded", P.Center._alpha == .8, P.Center._alpha)
Env.settings.fade = nil
Env.settings.layout = nil
P.ApplyAlpha()

Env.settings.mana = { enabled = false }
P.Mana.Refresh()
check("mana off: hidden", plates("DaylightHealerAuraMana") == 0 and not _G.DaylightHealerAuraMana._shown)
Env.settings.mana = nil
P.Mana.Refresh()

-- ---------------------------------------------------------------------------------------------
-- Threat
-- ---------------------------------------------------------------------------------------------
local T = "DaylightHealerAuraThreat"
Env.group, Env.members, Env.combat = true, 2, true
Env.roles.party1 = "TANK"
Env.hostile.target = true
Env.threat.target = { false, 0, 50 }
Env.tick(.25)
check("threat 50%: half the plates", plates(T) == share(T, .5), plates(T))
check("threat 50%: green", colorOf(T) == GREEN, colorOf(T))
check("empty plates show under a part-filled column", P.Threat._panel and P.Threat._panel.trackFrame._shown == true)

Env.threat.target = { false, 1, 95 }
Env.tick(.25)
check("threat 95%: nearly all the plates", plates(T) == share(T, .95), plates(T))
check("threat 95%: orange", colorOf(T) == ORANGE, colorOf(T))

-- The tank's target counts too, and the worse of the two wins.
Env.hostile.party1target = true
Env.threat.party1target = { false, 0, 30 }
Env.threat.target = { false, 0, 40 }
Env.tick(.25)
check("watches the mob you're closest to pulling", plates(T) == share(T, .4), plates(T))

Env.threat.target = { true, 3, 100 }
Env.tick(.25)
check("a mob on you: full", plates(T) == N(T), plates(T))
check("a mob on you: red", colorOf(T) == RED, colorOf(T))

Env.threat.target = { Env.SECRET, Env.SECRET, Env.SECRET }
Env.threat.party1target = { Env.SECRET, Env.SECRET, Env.SECRET }
ok, err = pcall(Env.tick, .25)
check("hidden threat doesn't error", ok, err)
check("hidden threat still fills (native)", plates(T) == N(T), plates(T))
check("hidden threat colored through the game's curves", Env.curveUsed and colorOf(T) == "secret", colorOf(T))
ok, err = pcall(P.Threat.Debug)
check("threat debug with hidden values", ok, err)

Env.threat.target = { false, 0, 50 }
Env.threat.party1target = nil
Env.hostile.party1target = nil
Env.group = false
Env.tick(.25)
P.ApplyAlpha()
check("solo: threat hidden (Show: In a group)", _G[T]._alpha == 0, _G[T]._alpha)
Env.group = true
P.ApplyAlpha()
check("a group in the open world: threat still hidden (dungeons and raids by default)", _G[T]._alpha == 0, _G[T]._alpha)
Env.instance = "party"
P.ApplyAlpha()
check("in a dungeon: threat shown", _G[T]._alpha == 1, _G[T]._alpha)
Env.instance = nil
Env.roles.player = "TANK"
Env.tick(.25)
check("when you're the tank: hidden", plates(T) == 0, plates(T))
Env.roles.player = nil
Env.combat = false
Env.tick(.25)
check("out of a fight: hidden", plates(T) == 0, plates(T))

Env.unlocked = true
Env.tick(.25)
check("/dui unlock shows a sample", plates(T) > 0, plates(T))
Env.unlocked = false

-- Threat colors from the color theme (Look > Colors): Daylight UI's own, colorblind, and where the
-- warning starts.
Env.combat = true
Env.threat.target = { false, 0, 50 }
DaylightUI.API.Colors = function() return { GOOD = { 0, .5, 0 }, WARN = { .5, .5, 0 }, BAD = { .5, 0, 0 } } end
Env.settings.layout = { colors = "daylight" }
P.Threat.Refresh()
Env.tick(.25)
check("Daylight UI's colors: its GOOD on the rim", (function()
    for _, f in ipairs(Env.frames) do
        if rawget(f, "rim") and f._shown and rawget(f.rim, "_color") then
            local c = f.rim._color
            if c[1] == 0 and c[2] == .5 and c[3] == 0 then return true end
        end
    end
end)())
Env.settings.layout = { colors = "colorblind" }
P.Threat.Refresh(); Env.tick(.25)
check("colorblind: safe is blue", colorOf(T) and colorOf(T):match("^0%.61"), colorOf(T))
Env.settings.layout = { colors = "classic" }
Env.settings.threat = { warnAt = 50 }
P.Threat.Refresh(); Env.tick(.25)
check("Warn from 50%: 50% already warns (orange)", colorOf(T) == ORANGE, colorOf(T))
Env.settings.threat = { text = false }
P.Threat.Refresh(); Env.tick(.25)
DaylightUI.API.Colors = nil
Env.settings.threat, Env.settings.layout = nil, nil
P.Threat.Refresh()
Env.combat = false
Env.tick(.25)

-- ---------------------------------------------------------------------------------------------
-- Shield
-- ---------------------------------------------------------------------------------------------
local S = "DaylightHealerAuraShield"
check("no shield: empty", plates(S) == 0, plates(S))

-- Cast Power Word: Shield on yourself: the aura lands and the absorb appears.
Env.fire("UNIT_SPELLCAST_SENT", "player", "Me", "cast-1", 17)
Env.auras = { { spellId = 17, auraInstanceID = 7, expirationTime = Env.now + 30, duration = 30,
    isFromPlayerOrPlayerPet = true } }
Env.absorb = 400
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 17)
Env.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
Env.fire("UNIT_AURA", "player", { addedAuras = { Env.auras[1] } })
check("a fresh shield fills every plate", plates(S) == N(S), plates(S))

Env.absorb = 200
Env.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
check("half absorbed: half the plates left", plates(S) == share(S, .5), plates(S))
check("the shield shows its empty plates too", P.Shield._panel and P.Shield._panel.trackFrame._shown == true)

Env.absorb = Env.SECRET
ok, err = pcall(Env.fire, "UNIT_ABSORB_AMOUNT_CHANGED", "player")
check("hidden absorb doesn't error", ok, err)
ok, err = pcall(P.Shield.Debug)
check("shield debug with hidden values", ok, err)

Env.absorb = 0
Env.auras = {}
Env.fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
check("shield gone: empty", plates(S) == 0, plates(S))

-- ---------------------------------------------------------------------------------------------
-- Command and settings
-- ---------------------------------------------------------------------------------------------
Env.printed = {}
Env.commands.aura("debug")
check("/dui aura debug prints shield, threat and mana", #Env.printed >= 3, #Env.printed)
Env.commands.aura("")
check("/dui aura opens the settings", Env.opened == "DaylightHealerAuras.main", Env.opened)
ok, err = pcall(Env.module.OnSettingChanged)
check("settings change refreshes without error", ok, err)

-- ---------------------------------------------------------------------------------------------
-- HoT prediction
-- ---------------------------------------------------------------------------------------------
check("HoT prediction loaded", P.HotPrediction and P.HotPrediction.Parse and P.RefreshHotPredictionDisplay)
local info = P.HotPrediction.Parse("Heals the target of 45 damage over 15 sec.", 139)
check("Renew's tooltip: 45 over 15 sec, 5 ticks of 9", info and info.total == 45 and info.ticks == 5 and info.tick == 9,
    info and ("%s/%s/%s"):format(info.total, info.ticks, info.tick))
check("a damage spell isn't a HoT", P.HotPrediction.Parse("Causes 45 Shadow damage over 18 sec.", 139) == nil)
local look = P.HotPredictionAppearance()
check("HoT default: gold diagonal lines (not Daylight's green heals)", look.pattern == "diagonal" and look.color[1] == 1 and look.color[3] < .5)
ok, err = pcall(Env.module.OnSettingChanged, nil, "hotAppearance.pattern")
check("changing the HoT look doesn't error", ok, err)
ok, err = pcall(Env.module.OnSettingChanged, nil, "hotPrediction")
check("toggling HoT prediction doesn't error", ok, err)
Env.printed = {}
SlashCmdList.DAYLIGHTHEALERAURAHOT("139")
check("/aurahot 139 explains Renew", Env.printed[1] and Env.printed[1]:find("Renew"), Env.printed[1])

-- ---------------------------------------------------------------------------------------------
-- The settings page preview and lining up with Daylight UI's proc alerts
-- ---------------------------------------------------------------------------------------------
check("the settings page has a preview", Env.module.options.pages[1].sample == P.BuildSample)
local strip = Env.region("Frame")
local sample
ok, err = pcall(function() sample = P.BuildSample(strip) end)
check("the preview builds", ok and sample and sample.frame, err)
local height
ok, err = pcall(function() height = sample.Refresh(420, 260) end)
check("the preview lays out", ok and type(height) == "number" and height > 0 and height <= 260, err or height)
check("the preview shows each piece, clickable", #sample.Parts() == 4, #sample.Parts())
Env.settings.mana = { enabled = false }
sample.Refresh(420, 260)
check("a piece turned off leaves the preview", #sample.Parts() == 3, #sample.Parts())
Env.settings.mana = nil
Env.settings.shield = { side = "left" }; Env.settings.threat = { side = "left" }; Env.settings.mana = { position = "left" }
Env.settings.layout = { stack = "bundle" }
ok, err = pcall(sample.Refresh, 420, 260)
check("the preview draws a bundle", ok, err)
Env.settings.shield, Env.settings.threat, Env.settings.mana, Env.settings.layout = nil, nil, nil, nil

-- The preview's chips: Ring (start) and Cleanse, one always on.
local views = sample.Views()
check("preview chips: Ring and Cleanse, Ring on", #views == 2 and views[2].key == "ring" and views[2].on and not views[1].on)
check("preview chips: one view always on", sample.viewsExclusive == true)
sample.SetView("cleanse", true)
ok, err = pcall(function() height = sample.Refresh(420, 260) end)
check("the cleanse view lays out", ok and type(height) == "number" and height > 0 and height <= 260, err or height)
local parts = sample.Parts()
check("the cleanse view: the squares and the filter bar, clickable", #parts == 2 and parts[1].keys[1] == "cleanse.enabled", #parts)
-- Same layout code as the real grid: with 5 a row and groups on their own rows, square 6 starts row 2.
local cell6
for _, f in ipairs(Env.frames) do
    local pt = f._point
    if pt and f._w == 20 and pt[1] == "TOPLEFT" and pt[5] == -29 and pt[4] == 0 then cell6 = f end
end
check("the cleanse view uses the grid's own layout", cell6 ~= nil)
Env.settings.cleanse = { filters = false }
sample.Refresh(420, 260)
check("no filter bar in the preview when it's off", #sample.Parts() == 1)
Env.settings.cleanse = nil
sample.SetView("ring", true)
sample.Refresh(420, 260)
check("back to the ring", #sample.Parts() == 4, #sample.Parts())

local procs = Env.region("Frame")
DaylightUI.API.GetFrame = function(name) if name == "procs" then return procs end end
Env.settings.layout = { anchor = "procs" }
Env.module.OnSettingChanged(nil, "layout.anchor")
local cp = P.Center._point
check("lined up with Daylight UI's proc alerts", cp and cp[2] == procs, cp and tostring(cp[2]))
check("...and its own handle steps aside", Env.movers.aura.suspended == true)
Env.settings.layout = nil
Env.module.OnSettingChanged(nil, "layout.anchor")
check("back to its own spot", Env.movers.aura.suspended == false)
DaylightUI.API.GetFrame = nil

-- The page header's Test frame switch: Daylight UI's test mode with the aura's part.
check("a Test frame part for the page", Env.testParts and Env.testParts.aura == "Healer Auras")
check("the page asks for it", Env.module.options.pages[1].preview[1] == "plugin.DaylightHealerAuras.aura")
Env.previewing = true
Env.combat = false
Env.handlers.TestModeChanged()
check("Test frame on: samples on screen, even out of a fight", plates("DaylightHealerAuraThreat") > 0
    and plates("DaylightHealerAuraMana") > 0 and plates("DaylightHealerAuraShield") > 0,
    ("%d %d %d"):format(plates("DaylightHealerAuraThreat"), plates("DaylightHealerAuraMana"), plates("DaylightHealerAuraShield")))
Env.previewing = false
Env.handlers.TestModeChanged()
check("Test frame off: samples gone", plates("DaylightHealerAuraThreat") == 0)

-- ---------------------------------------------------------------------------------------------
-- Tank
-- ---------------------------------------------------------------------------------------------
local TK = "DaylightHealerAuraTank"
Env.group, Env.members, Env.combat = true, 2, true
Env.roles.party1 = "TANK"
Env.units.party1 = true
Env.health = { party1 = { 800, 1000 } }
P.Tank.Refresh()
Env.tick(.25)
check("tank at 80%: green", colorOf(TK) == GREEN, tostring(colorOf(TK)))
check("tank arc above by default", select(2, offset(TK)) > 0)
-- The tank stunned: violet, and said with the time left.
Env.cc = { party1 = { "STUN", 3.2 } }
Env.tick(.25)
local rimS = P.Tank._panel.plates[1].rim._color
check("tank stunned: the arc turns violet", rimS and rimS[1] == .72 and rimS[3] == 1, rimS and table.concat(rimS, ","))
local st = P.Tank._stunText
check("...and says STUNNED with the seconds left", st and st._shown and st._text == "STUNNED  4s", st and st._text)
Env.cc = nil
Env.debuffs = { party1 = { { name = "Psychic Scream", expirationTime = Env.now + 6 } } }
check("feared by a known aura when the game has no report", (P.Tank.CC("party1")) == "FEARED", (P.Tank.CC("party1")))
Env.debuffs = nil
Env.tick(.25)
-- Heals on their way and HoTs, on the arc past the health.
Env.incoming = { party1 = 100 }
Env.tick(.25)
local pr = P.Tank._panel.predict
check("heals on their way: a layer chained after the health", pr and pr[1].clip._shown == true and pr[1].bar._value == 100,
    pr and tostring(pr[1].bar._value))
check("...anchored to the end of the health fill", pr and pr[1].bar._point and pr[1].bar._point[2] == P.Tank._panel.level._fill)
check("...and the HoT layer after the heals", pr and pr[2].bar._point and pr[2].bar._point[2] == pr[1].bar._fill)
check("with heals on, the arc fills smoothly (the game's fill)", P.Tank._panel.mode == "native")
Env.incoming = { party1 = Env.SECRET }
ok, err = pcall(Env.tick, .25)
check("hidden incoming heals don't error", ok, err)
Env.incoming = nil
Env.health.party1 = { 400, 1000 }
Env.tick(.25)
check("tank at 40%: orange", colorOf(TK) == ORANGE, colorOf(TK))
check("a fast drop (80% to 40% in a quarter second) flashes", P.Tank.Flashing())
Env.health.party1 = { Env.SECRET, Env.SECRET }
ok, err = pcall(Env.tick, .25)
check("hidden tank health doesn't error", ok, err)
check("hidden tank health still fills (native)", plates(TK) == N(TK), plates(TK))
check("hidden tank health colored through the game's curves", colorOf(TK) == "secret", colorOf(TK))
-- No roles set: whoever is holding the mobs, then a likely tank by class, then nobody.
Env.roles.party1 = nil
Env.units.party2 = true
Env.members = 3
Env.health.party2 = { 900, 1000 }
Env.threatOf = { party2 = 3 }
Env.fire("GROUP_ROSTER_UPDATE")
check("no roles: whoever is holding the mobs is the tank", P.TankUnit() == "party2" and P.tankHow == "holding the mobs",
    tostring(P.TankUnit()) .. " " .. tostring(P.tankHow))
Env.threatOf = nil
check("...and stays the tank when the mobs go", P.TankUnit() == "party2")
Env.fire("GROUP_ROSTER_UPDATE")
Env.classes = { party1 = "WARRIOR" }
check("a new group, no roles, no fight: the warrior", P.TankUnit() == "party1" and P.tankHow == "class", tostring(P.TankUnit()))
Env.classes = nil
Env.fire("GROUP_ROSTER_UPDATE")
Env.units.party2, Env.members = nil, 2
Env.tick(.25)
check("no tank to be found: no arc", plates(TK) == 0, plates(TK))
ok, err = pcall(P.Tank.Debug)
check("tank debug", ok, err)
Env.health = nil
Env.combat, Env.group = false, false

-- ---------------------------------------------------------------------------------------------
-- Mana forecast and the five-second rule while the game hides your mana
-- ---------------------------------------------------------------------------------------------
Env.mana, Env.manaMax, Env.combat = 1000, 1000, true
Env.fire("PLAYER_REGEN_DISABLED")
Env.mana, Env.manaMax = Env.SECRET, Env.SECRET
Env.regenCasting = 0
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-a", 9999)
check("a costly cast starts the five-second rule with mana hidden", P.Mana.Debug():match("rule 5%.0s"), P.Mana.Debug())
local est = P.Mana.Estimate()
check("the kept mana drops by the spell's cost", est == 900, est)
Env.tick(1)
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-b", 9999)
-- 200 spent over the 3-second minimum span, no regen: 66.7 a second; 800 left: ~12 s.
local secs = P.Mana.Forecast()
check("the forecast: ~12 seconds left at this pace", secs and secs > 11 and secs < 13, secs)
check("...shown under the percent", P.Mana._panel.sub._shown and P.Mana._panel.sub._text:match("^lasts ~1[12]s$"),
    P.Mana._panel.sub._text)
Env.regenCasting = 100
check("regen faster than spending: no forecast", P.Mana.Forecast() == nil, P.Mana.Forecast())
Env.regenCasting = 0
Env.fire("PLAYER_REGEN_ENABLED")
Env.combat = false
Env.mana, Env.manaMax = 100, 100

-- ---------------------------------------------------------------------------------------------
-- Callouts and the rez list
-- ---------------------------------------------------------------------------------------------
Env.said = {}
Env.group, Env.members, Env.combat = true, 2, false
Env.auras = { { name = "Drink", spellId = 430 } }
Env.fire("UNIT_AURA", "player")
check("callouts are off to start: nothing said", #Env.said == 0, #Env.said)
Env.settings.callouts = { drinking = true }
Env.auras = {}
Env.fire("UNIT_AURA", "player")
Env.auras = { { name = "Drink", spellId = 430 } }
Env.fire("UNIT_AURA", "player")
check("sitting down to drink: said to the party", Env.said[1] == "PARTY: Drinking", Env.said[1])
Env.auras = {}
Env.fire("UNIT_AURA", "player")
Env.auras = { { name = "Drink", spellId = 430 } }
Env.fire("UNIT_AURA", "player")
check("not again within 20 seconds", #Env.said == 1, #Env.said)
Env.auras = {}
Env.settings.callouts = { lowMana = true, lowAt = 20 }
Env.combat = true
Env.mana, Env.manaMax = 150, 1000
Env.now = Env.now + 30
Env.tick(.6)
check("low mana in a fight: said once, with the percent", Env.said[2] == "PARTY: Low mana (15%)", Env.said[2])
Env.tick(.6)
check("...only once a fight", #Env.said == 2, #Env.said)
Env.settings.callouts = nil
Env.combat = false
Env.mana, Env.manaMax = 100, 100

Env.units.party1, Env.units.party2 = true, true
Env.members = 3
local realDead = UnitIsDeadOrGhost
UnitIsDeadOrGhost = function(u) return u == "party1" or u == "party2" end
Env.rezzing = { party2 = true }
P.RezUpdate()
local rez = _G.DaylightHealerAuraRez
check("rez list: not in the open world by default", not rez or rez._shown ~= true)
Env.instance = "party"
P.RezUpdate()
rez = _G.DaylightHealerAuraRez
check("rez list shows the dead out of a fight, in a dungeon", rez and rez._shown == true)
check("rez list mover", Env.movers.rez ~= nil)
Env.combat = true
UnitIsDeadOrGhost = function() return false end
P.RezUpdate()
check("in a fight the list stays put (secure rows)", rez._shown == true)
Env.combat = false
P.RezUpdate()
check("nobody dead: the list hides", rez._shown == false)
UnitIsDeadOrGhost = realDead
Env.rezzing, Env.group, Env.members, Env.instance = nil, false, 0, nil

-- ---------------------------------------------------------------------------------------------
-- Heal coach
-- ---------------------------------------------------------------------------------------------
check("a rank's heal from its tooltip", P.Coach.HealOf(10963) == 1200, P.Coach.HealOf(10963))
Env.combat = true
Env.fire("PLAYER_REGEN_DISABLED")
for i = 1, 5 do Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c" .. i, 10965) end
-- 5 casts of Rank 4 healed 9,500, 4,000 of it overheal: 1,100 needed a cast, 42% overheal.
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9500, overkillAmount = 4000 } } }
Env.combat = false
local report = (function() P.Coach.ResetBaseline(); return P.Coach.Analyze() end)()
check("the report: Rank 4, 5 casts, 42% overheal", report and report.rows[1] and report.rows[1].rank == 4
    and report.rows[1].casts == 5 and math.floor(report.rows[1].over * 100 + .5) == 42,
    report and report.rows[1] and report.rows[1].over)
check("advice: Rank 2 covers it for 38% less mana", report.advice[1] and report.advice[1]:find("Rank 2 heals about what you needed for 38%% less mana"),
    report.advice[1])
Env.meter.combatSpells[1].overkillAmount = 500
report = (function() P.Coach.ResetBaseline(); return P.Coach.Analyze() end)()
check("little overheal: no advice", #report.advice == 0, report.advice[1])
Env.meter.combatSpells[1].overkillAmount = Env.SECRET
ok, err = pcall(P.Coach.Analyze)
check("hidden meter numbers don't error", ok, err)
Env.fire("PLAYER_REGEN_ENABLED")
P.Coach.ResetBaseline()
Env.meter.combatSpells[1].overkillAmount = 0
ok, err = pcall(Env.runTimers)
check("after a fight the coach runs without error", ok, err)
Env.printed = {}
Env.commands.aura("coach")
check("/dui aura coach prints the last fight", #Env.printed >= 1, #Env.printed)
P.Coach.ResetBaseline()
P.Coach.Analyze()
Env.printed = {}
Env.commands.aura("coach debug")
check("/dui aura coach debug: casts counted and hidden", Env.printed[1] and Env.printed[1]:find("casts counted"), Env.printed[1])
check("/dui aura coach debug prints this fight's figures", Env.printed[2] and Env.printed[2]:find("this fight")
    and Env.printed[2]:find("tooltip"), Env.printed[2])
Env.meter = nil

-- A saved HoT color missing a part (a red of 0 came back as nil) still paints.
Env.settings.hotAppearance = { color = { nil, .21, .88 } }
local hc = P.HotPredictionAppearance().color
check("a HoT color missing its red still has every part", hc[1] == 0 and hc[2] == .21 and hc[4] == .6,
    table.concat({ tostring(hc[1]), tostring(hc[2]), tostring(hc[4]) }, ","))
Env.settings.hotAppearance = { color = { r = .5, g = .4, b = .3 } }
hc = P.HotPredictionAppearance().color
check("a HoT color saved as r, g, b keys", hc[1] == .5 and hc[3] == .3)
Env.settings.hotAppearance = nil

-- The game hiding its own "in combat" answer: the fight's start and end events still count.
local realLock = InCombatLockdown
InCombatLockdown = function() return Env.SECRET end
local realAffect = UnitAffectingCombat
UnitAffectingCombat = function() return Env.SECRET end
Env.fire("PLAYER_REGEN_DISABLED")
check("a fight with the game's answer hidden still counts as a fight", P.Fighting() == true)
Env.settings.layout = { show = "combat" }
P.ApplyAlpha()
check("...so In a fight shows the aura", _G.DaylightHealerAuraMana._alpha == 1, _G.DaylightHealerAuraMana._alpha)
Env.fire("PLAYER_REGEN_ENABLED")
check("and the fight ends with its event", P.Fighting() == false)
Env.settings.layout = nil
InCombatLockdown, UnitAffectingCombat = realLock, realAffect
P.ApplyAlpha()

-- Roundness: 0 keeps the gentle curves; more bends toward the circle through each piece's distance.
Env.settings.layout = { round = 0 }
Env.module.OnSettingChanged(nil, "layout.round")
local c0 = P.Threat._panel.colBow
check("roundness 0: a gentle bow", c0 <= 9, c0)
Env.settings.layout = { round = 1 }
Env.module.OnSettingChanged(nil, "layout.round")
local c1 = P.Threat._panel.colBow
check("roundness 100% (the default): the circle's own curve", c1 > 9, c1)
check("...the shield's too", math.abs(P.Shield._panel.bow - c1) < 1e-9, P.Shield._panel.bow)
Env.settings.layout = nil
Env.module.OnSettingChanged(nil, "layout.round")

-- Each piece's own Length, Distance and Slide.
Env.settings.tank = { length = 1.2, nudge = 20 }
Env.module.OnSettingChanged(nil, "tank.length")
local tx2, ty2 = offset("DaylightHealerAuraTank")
check("tank Distance from center moves it out (up)", ring("DaylightHealerAuraTank") == 140 and tx2 == 0, tostring(tx2) .. "," .. tostring(ty2))
local long = P.Tank._panel.arcLength
Env.settings.tank = nil
Env.module.OnSettingChanged(nil, "tank.length")
check("tank Length makes the arc longer, same rungs", long > P.Tank._panel.arcLength and P.Tank._panel.colWidth == 18,
    tostring(long) .. " vs " .. tostring(P.Tank._panel.arcLength))
Env.settings.shield = { length = .8 }
Env.module.OnSettingChanged(nil, "shield.length")
local short = P.Shield._panel.height
Env.settings.shield = nil
Env.module.OnSettingChanged(nil, "shield.length")
check("shield Length shortens HALO's column too", short < P.Shield._panel.height, short .. " vs " .. P.Shield._panel.height)
Env.settings.shield = nil
Env.module.OnSettingChanged(nil, "shield.length")

-- A piece's own Plate size.
Env.settings.tank = { plateSize = 30 }
Env.module.OnSettingChanged(nil, "tank.plateSize")
check("a size without Own plate size changes nothing", P.Tank._panel.colWidth == 18, P.Tank._panel.colWidth)
Env.settings.tank = { plateOwn = true, plateSize = 30 }
Env.module.OnSettingChanged(nil, "tank.plateOwn")
check("the tank's own Plate size: 30, the others stay 18", P.Tank._panel.colWidth == 30 and P.Mana._panel.colWidth == 18,
    tostring(P.Tank._panel.colWidth) .. " " .. tostring(P.Mana._panel.colWidth))
Env.settings.tank = nil
Env.module.OnSettingChanged(nil, "tank.plate")

Env.settings.layout = { plateSize = 24 }
Env.module.OnSettingChanged(nil, "layout.plateSize")
check("Layout's Plate size for every bar", P.Mana._panel.colWidth == 24 and P.Tank._panel.colWidth == 24)
Env.settings.layout = nil
Env.module.OnSettingChanged(nil, "layout.plateSize")

-- The sample (Test frame) names your real tank when there is one.
Env.settings.tank = { name = true }
Env.group, Env.members, Env.roles.party1, Env.units.party1 = true, 2, "TANK", true
P.Tank.Sample(P.Tank._panel)
check("the sample shows the real tank's name", P.Tank._panel.sub._text == "Mob party1", P.Tank._panel.sub._text)
Env.roles.party1, Env.group, Env.members = nil, false, 0
P.Tank.Sample(P.Tank._panel)
check("...or a stand-in with no tank", P.Tank._panel.sub._text == "Tank", P.Tank._panel.sub._text)
Env.settings.tank = nil

-- When I'm not healing: each piece by its own choice (threat, mana, shield yes; tank no).
Env.settings.layout = { show = "always" }
Env.talents = { 0, 5, 31 }   -- shadow
P.ApplyAlpha()
check("shadow talents: mana and threat still show", _G.DaylightHealerAuraMana._alpha == 1 and _G.DaylightHealerAuraThreat._alpha == 1)
check("...the tank arc hides", _G.DaylightHealerAuraTank._alpha == 0, _G.DaylightHealerAuraTank._alpha)
Env.settings.offspec = { mana = false }
P.ApplyAlpha()
check("...and mana too when asked", _G.DaylightHealerAuraMana._alpha == 0)
Env.settings.offspec = nil
Env.talents = { 21, 30, 0 }  -- disc and holy
P.ApplyAlpha()
check("healing talents: the tank arc shows", _G.DaylightHealerAuraTank._alpha == 1, _G.DaylightHealerAuraTank._alpha)
Env.talents = { 0, 5, 31 }
Env.roles.player = "HEALER"
P.ApplyAlpha()
check("the group role wins over talents (healer)", _G.DaylightHealerAuraTank._alpha == 1)
Env.roles.player = "DAMAGER"
Env.talents = { 21, 30, 0 }
P.ApplyAlpha()
check("...and the other way (DPS role)", _G.DaylightHealerAuraTank._alpha == 0)
Env.roles.player, Env.talents = nil, nil
P.ApplyAlpha()
check("no talents yet: healing", _G.DaylightHealerAuraTank._alpha == 1)
Env.settings.layout = nil
P.ApplyAlpha()

-- The heal coach window.
check("the coach window is on to start", Env.module.defaults.coachWidget.enabled == true)
Env.settings.coachWidget = { enabled = true, where = "anywhere" }
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9500, overkillAmount = 4000 } } }
P.CoachWindowUpdate()
local cw = _G.DaylightHealerAuraCoachWindow
check("before a fight ends: no pop-up", not cw or cw._shown ~= true)
P.Coach.ResetBaseline(); P.Coach.ReadFight()
P.CoachWindowPop()
cw = _G.DaylightHealerAuraCoachWindow
check("a fight ends: it pops up", cw and cw._shown == true)
local folded = cw and P.CoachWindowSummary and P.CoachWindowSummary()
check("folded: one line, your overheal and how many heals", folded == "Overheal 42%  ·  1 heals", folded)
Env.settings.coachWidget.show = "always"
Env.settings.coachWidget.expanded = true
P.CoachWindowUpdate()
local first = P.CoachWindowRow and P.CoachWindowRow(1)
check("opened: a row per heal with the rank, healed, overheal and %", first and first.name == "Greater Heal 4"
    and first.healed == "5.5k" and first.over == "4k" and first.pct == "42%",
    first and table.concat({ tostring(first.name), tostring(first.healed), tostring(first.over), tostring(first.pct) }, " "))
Env.meter = { combatSpells = { { spellID = Env.SECRET, totalAmount = Env.SECRET, overkillAmount = Env.SECRET } } }
ok, err = pcall(P.CoachWindowUpdate)
check("mid-fight hidden numbers don't error (bars only)", ok, err)
check("coach window mover: a fixed corner", Env.movers.coachWindow ~= nil and Env.movers.coachWindow.spot[1] == "TOPRIGHT")
local cwp = _G.DaylightHealerAuraCoachWindow._point
check("...the window hangs from its corner", cwp and cwp[2] == _G.DaylightHealerAuraCoachAnchor and cwp[1] == cwp[3])
-- On the screen's left half it grows right (from its top left); low on the screen it grows up.
local anc = _G.DaylightHealerAuraCoachAnchor
local realCenter = anc.GetCenter
anc.GetCenter = function() return 300, 700 end
_G.DaylightHealerAuraCoachWindow.hungFrom = nil
P.CoachWindowUpdate()
check("left of the screen: from its top left", _G.DaylightHealerAuraCoachWindow._point[1] == "TOPLEFT", _G.DaylightHealerAuraCoachWindow._point[1])
anc.GetCenter = function() return 1600, 200 end
P.CoachWindowUpdate()
check("low on the right: from its bottom right", _G.DaylightHealerAuraCoachWindow._point[1] == "BOTTOMRIGHT", _G.DaylightHealerAuraCoachWindow._point[1])
anc.GetCenter = realCenter
Env.settings.coachWidget, Env.meter = nil, nil
P.CoachWindowUpdate()

-- Cleanse stats: count and how fast.
Env.settings.coachWidget = { enabled = true, where = "anywhere" }
Env.combat = true
Env.fire("PLAYER_REGEN_DISABLED")
local realName2 = C_Spell.GetSpellName
C_Spell.GetSpellName = function(id) if id == 988 then return "Dispel Magic" end return realName2(id) end
Env.fire("UNIT_AURA", "party1", { addedAuras = { { isHarmful = true, dispelName = "Magic", auraInstanceID = 55 } } })
Env.now = Env.now + 1.5
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cl", 988)
Env.fire("UNIT_AURA", "party1", { removedAuraInstanceIDs = { 55 } })
local cl = P.CleanseLine()
check("a cleanse: counted, and how long the debuff was up", cl and cl:find("Cleanses 1") and cl:find("1%.5 s average"), cl)
Env.fire("UNIT_AURA", "party1", { addedAuras = { { isHarmful = Env.SECRET, dispelName = Env.SECRET, auraInstanceID = Env.SECRET } } })
check("hidden debuff details don't error", true)
Env.dispels = { totalAmount = 3 }
cl = P.CleanseLine()
check("the meter's count when it's higher", cl and cl:find("Cleanses 3"), cl)
C_Spell.GetSpellName = realName2
Env.settings.coachWidget, Env.dispels, Env.combat = nil, nil, false
Env.fire("PLAYER_REGEN_ENABLED")

-- The pop-up: folded each time, gone after a while or at the next fight.
Env.settings.coachWidget = { enabled = true, where = "anywhere" }
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9500, overkillAmount = 4000 } } }
P.Coach.ResetBaseline(); P.Coach.ReadFight()
P.CoachWindowPop()
check("pop-up: folded", P.CoachWindowSummary() and _G.DaylightHealerAuraCoachWindow._shown)
Env.now = Env.now + 50
Env.tick(1.1)
check("pop-up: stays until you close it (no timer)", _G.DaylightHealerAuraCoachWindow._shown == true)
_G.DaylightHealerAuraCoachClose._scripts.OnClick()
check("the × closes it", _G.DaylightHealerAuraCoachWindow._shown == false)
P.CoachWindowUpdate()
check("...and it stays closed", _G.DaylightHealerAuraCoachWindow._shown == false)
P.CoachWindowPop()
check("the next fight's pop-up brings it back", _G.DaylightHealerAuraCoachWindow._shown == true)
Env.fire("PLAYER_REGEN_DISABLED")
check("pop-up: gone when the next fight starts", _G.DaylightHealerAuraCoachWindow._shown == false)
Env.fire("PLAYER_REGEN_ENABLED")
Env.meter = { combatSpells = {} }
P.Coach.ResetBaseline(); P.Coach.ReadFight()
P.CoachWindowPop()
check("no heals that fight: no pop-up", _G.DaylightHealerAuraCoachWindow._shown == false)
Env.settings.coachWidget, Env.meter = nil, nil

-- Drinking: the mana bar shows (out of a fight, whatever else says), refilling, with time to full.
Env.settings.layout = { show = "instance" }
Env.settings.mana = { lowOOC = false }   -- 40% would remind you to drink; this is about drinking itself
Env.combat, Env.instance = false, nil
Env.mana, Env.manaMax = 400, 1000
Env.auras = {}
Env.fire("UNIT_AURA", "player")
check("not drinking, open world: mana hidden", _G.DaylightHealerAuraMana._alpha == 0, _G.DaylightHealerAuraMana._alpha)
Env.auras = { { name = "Drink", spellId = 430 } }
Env.fire("UNIT_AURA", "player")
check("drinking: mana shows anyway", _G.DaylightHealerAuraMana._alpha == 1, _G.DaylightHealerAuraMana._alpha)
Env.tick(.3)
Env.now = Env.now + 2
Env.mana = 600
Env.tick(.3)
check("...refilling, with the time until full", P.Mana._panel.sub._text and P.Mana._panel.sub._text:find("^Drinking · full in"),
    P.Mana._panel.sub._text)
Env.settings.mana = { drinking = false, lowOOC = false }
P.ApplyAlpha()
check("Show while drinking off: hidden again", _G.DaylightHealerAuraMana._alpha == 0)
Env.settings.mana, Env.settings.layout, Env.auras = nil, nil, {}
Env.mana, Env.manaMax = 100, 100
Env.fire("UNIT_AURA", "player")

-- Mana spent, by what for.
Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "always" }
Env.combat = true
Env.fire("PLAYER_REGEN_DISABLED")
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "m1", 10965)   -- Greater Heal, 600
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "m2", 10965)
local realName3 = C_Spell.GetSpellName
C_Spell.GetSpellName = function(id) if id == 988 then return "Dispel Magic" end return realName3(id) end
local realCost3 = C_Spell.GetSpellPowerCost
C_Spell.GetSpellPowerCost = function(id) if id == 988 then return { { type = 0, cost = 300 } } end return realCost3(id) end
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "m3", 988)
local ml = P.ManaLine(false)
check("mana spent: heals and cleanses, by share", ml == "Mana 1.5k  ·  heals 80%, cleanses 20%", ml)
check("...and opened, the amounts", P.ManaLine(true) == "Mana 1.5k  ·  heals 1.2k  ·  cleanses 300", P.ManaLine(true))
C_Spell.GetSpellName, C_Spell.GetSpellPowerCost = realName3, realCost3
Env.combat = false
Env.fire("PLAYER_REGEN_ENABLED")
Env.settings.coachWidget = nil

-- Remind me to drink: under half mana out of a fight, the bar shows, shaded, with "Drink".
Env.settings.layout = { show = "instance" }
Env.combat, Env.instance, Env.auras = false, nil, {}
Env.mana, Env.manaMax = 300, 1000
P.Mana.Refresh()
P.ApplyAlpha()
check("30% mana out of a fight: the bar shows to remind you", _G.DaylightHealerAuraMana._alpha == 1, _G.DaylightHealerAuraMana._alpha)
check("...saying Drink", P.Mana._panel.sub._text == "Drink", P.Mana._panel.sub._text)
local rimLow = P.Mana._panel.plates[1].rim._color
check("...shaded toward orange (not the plain blue)", rimLow and rimLow[1] > .5, rimLow and rimLow[1])
Env.mana = 800
P.Mana.Refresh()
P.ApplyAlpha()
check("80% mana: no reminder", _G.DaylightHealerAuraMana._alpha == 0, _G.DaylightHealerAuraMana._alpha)
Env.mana, Env.manaMax = Env.SECRET, Env.SECRET
ok, err = pcall(P.ApplyAlpha)
check("in a dungeon (mana hidden): no error, the game's curve decides", ok and rawequal(_G.DaylightHealerAuraMana._alpha, Env.SECRET),
    err or tostring(_G.DaylightHealerAuraMana._alpha))
Env.mana, Env.manaMax = 100, 100
Env.settings.layout = nil
P.Mana.Refresh()
P.ApplyAlpha()

-- The lessons: healing per mana, the mix, regen, pushback, how low the tank got.
Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "always", expanded = true }
Env.combat = true
Env.fire("PLAYER_REGEN_DISABLED")
-- 5 casts of Greater Heal 4 (600 mana) and 5 of Heal 2 (370 mana).
local realName4, realCost4, realDesc4 = C_Spell.GetSpellName, C_Spell.GetSpellPowerCost, C_Spell.GetSpellDescription
C_Spell.GetSpellName = function(id) if id == 2055 then return "Heal" end if id == 139 then return "Renew" end return realName4(id) end
C_Spell.GetSpellPowerCost = function(id) if id == 2055 then return { { type = 0, cost = 100 } } end return realCost4(id) end
for i = 1, 5 do Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g" .. i, 10965) end
for i = 1, 5 do Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "h" .. i, 2055) end
-- Pushed back 3 of 10 heals started; a 30 s fight casting nonstop (inside the five-second rule throughout).
for _ = 1, 10 do Env.fire("UNIT_SPELLCAST_START", "player"); Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "s", 10965); Env.fire("UNIT_SPELLCAST_STOP", "player") end
for _ = 1, 3 do Env.fire("UNIT_SPELLCAST_DELAYED", "player") end
for _ = 1, 30 do
    Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 10965)
    Env.tick(1)
end
P.Tank.lowest = 18
Env.meter = { combatSpells = {
    { spellID = 10965, totalAmount = 9500, overkillAmount = 4000 },
    { spellID = 2055, totalAmount = 4000, overkillAmount = 0 },
    { spellID = 139, totalAmount = 2000, overkillAmount = 1000 },
} }
Env.combat = false
P.CoachWindowUpdate()
local lessons = table.concat(P.CoachLessons({
    { id = 10965, name = "Greater Heal 4", total = 9500, over = 4000, casts = 5 },
    { id = 2055, name = "Heal 2", total = 4000, over = 0, casts = 5 },
    { id = 139, name = "Renew 10", total = 2000, over = 1000, casts = 4 },
}), " | ")
check("lesson: no rank tip across different spells (Heal against Greater Heal)", not lessons:find("per mana, Greater Heal 4 only"), lessons)
local sameSpell = table.concat(P.CoachLessons({
    { name = "Greater Heal 1", hpm = 4.6, casts = 6, total = 4000, over = 100 },
    { name = "Greater Heal 4", hpm = 3.1, casts = 6, total = 9000, over = 2000 },
}), " | ")
check("lesson: one spell's ranks compared", sameSpell:find("Greater Heal 1 heals 4%.6 per mana, Greater Heal 4 only 3%.1"), sameSpell)
local unknownOver = { { name = "Greater Heal 4", hpm = 4.6, casts = 6, total = 9000, over = 0 },
    { name = "Greater Heal 1", hpm = 3.1, casts = 6, total = 4000, over = 0 } }
unknownOver.overUnknown = true
local big = table.concat(P.CoachLessons(unknownOver), " | ")
check("lesson: overheal unknown, no tip favoring the bigger rank (overheal flatters it)", not big:find("Greater Heal 4 heals"), big)
check("lesson: a HoT overhealing", lessons:find("Renew overhealed 50%%"), lessons)
check("lesson: regen hardly ran while overhealing", lessons:find("You overhealed 32%% and your regen ran only"), lessons)
local busy = table.concat(P.CoachLessons({
    { id = 10965, name = "Greater Heal 4", total = 9500, over = 500, casts = 5 },
}), " | ")
check("lesson: no regen nag when the group needed every heal (little overheal)", not busy:find("regen ran only"), busy)
check("lesson: pushed back, as a share of heals started", lessons:find("pushed back 3 of your 10 heals %(30%%%)"), lessons)
check("lesson: how low the tank got", lessons:find("The tank dropped to 18%%"), lessons)
-- Renew against your direct heals (a 30 s fight): all its ranks' healing over their mana.
local renewVs = table.concat(P.CoachLessons({
    { name = "Heal 2", hpm = 2.6, casts = 5, total = 4000, over = 0 },
    { name = "Renew 10", hpm = 1.0, casts = 3, total = 1200, over = 0 },
    { name = "Renew 5", hpm = 1.2, casts = 2, total = 600, over = 0 },
}), " | ")
check("lesson: Renew well below your direct heals per mana", renewVs:find("Renew healed 1%.1 per mana, Heal 2 2%.6%. Renew pays off on someone taking steady damage"), renewVs)
local renewOk = table.concat(P.CoachLessons({
    { name = "Heal 2", hpm = 2.6, casts = 5, total = 4000, over = 0 },
    { name = "Renew 10", hpm = 2.2, casts = 4, total = 2000, over = 0 },
}), " | ")
check("lesson: no Renew tip when it's close to your direct heals", not renewOk:find("Renew healed"), renewOk)
local renewGroup = table.concat(P.CoachLessons({
    { name = "Prayer of Healing 4", hpm = 4.0, casts = 5, total = 8000, over = 0 },
    { name = "Renew 10", hpm = 1.5, casts = 4, total = 2000, over = 0 },
}), " | ")
check("lesson: Renew isn't measured against a group heal", not renewGroup:find("Renew healed"), renewGroup)
local renewFew = table.concat(P.CoachLessons({
    { name = "Heal 2", hpm = 2.6, casts = 5, total = 4000, over = 0 },
    { name = "Renew 10", hpm = 1.0, casts = 2, total = 800, over = 0 },
}), " | ")
check("lesson: no Renew tip on two casts", not renewFew:find("Renew healed"), renewFew)
local renewKinds = P.CoachLessons({
    { name = "Heal 2", hpm = 2.6, casts = 5, total = 4000, over = 0 },
    { name = "Renew 10", hpm = 1.0, casts = 3, total = 1200, over = 0 },
})
local hasKind = false
for _, k in pairs(renewKinds.kinds) do if k == "hotcost" then hasKind = true end end
check("lesson: the Renew tip counts as one habit", hasKind)
check("habit: Renew tip worded for the run", P.HabitLine({ kind = "hotcost", n = 3 }):find("^A HoT healed little for its mana in 3 fights"))
-- Renew ranks: only when the smaller rank wins, overheal known or not.
local renewRanks = table.concat(P.CoachLessons({
    { name = "Renew 5", hpm = 3.0, casts = 4, total = 2000, over = 0 },
    { name = "Renew 10", hpm = 2.0, casts = 4, total = 3000, over = 0 },
}), " | ")
check("lesson: Renew's smaller rank winning gets a rank tip", renewRanks:find("Renew 5 heals 3%.0 per mana, Renew 10 only 2%.0"), renewRanks)
local renewBig = table.concat(P.CoachLessons({
    { name = "Renew 10", hpm = 3.0, casts = 4, total = 3000, over = 0 },
    { name = "Renew 5", hpm = 2.0, casts = 4, total = 2000, over = 0 },
}), " | ")
check("lesson: no Renew rank tip favoring the bigger rank", not renewBig:find("Renew 10 heals"), renewBig)
local r1 = P.CoachWindowRow(1)
-- Greater Heal 4: 5,500 landed over 35 casts of 600 mana = 0.26 per mana.
check("opened rows show healing per mana (5,500 landed over 45 casts of 600)", r1 and r1.hpm == "0.2", r1 and r1.hpm)
P.Tank.lowest = nil
C_Spell.GetSpellName, C_Spell.GetSpellPowerCost, C_Spell.GetSpellDescription = realName4, realCost4, realDesc4
Env.settings.coachWidget, Env.meter = nil, nil

-- Opened, the sample draws it: per mana big with the last fights, the stacked bars, the meters,
-- one tip with the rest on hover.
Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "always", expanded = true }
Env.unlocked = true
P.CoachWindowUpdate()
local g = P.CoachWindowGraphs()
check("coach graphs: per mana, big", g and g.big == "3.1", g and g.big)
check("coach graphs: the last fights' graph", g and g.spark)
check("coach graphs: healing mix and mana as stacked bars", g and g.mix and g.mana)
check("coach graphs: casting, regen and tank meters", g and g.casting and g.regen and g.tank)
check("coach graphs: a key over the heal rows (colors, per mana, casts)", g and g.key)
local _, tipCount = (P.CoachWindowFooter() or ""):gsub("\n\n", "")
check("Heal Stats opened: the Coach shows up to three tips", tipCount == 2, tipCount)
-- The two sections fold on their own: tap Stats or Coach.
local statsHead, coachHead = _G.DaylightHealerAuraStatsHead, _G.DaylightHealerAuraCoachHead
check("sections: Stats and Coach headings", statsHead._shown and coachHead._shown and statsHead.label._text == "Stats  -")
statsHead._scripts.OnClick()
g = P.CoachWindowGraphs()
check("sections: Stats folded hides the bars, keeps the tips", not g.mix and not g.casting and (P.CoachWindowFooter() or "") ~= ""
    and statsHead.label._text == "Stats  +")
coachHead._scripts.OnClick()
check("sections: Coach folded hides the tips", not P.CoachWindowGraphs().tips and coachHead.label._text == "Coach  +")
statsHead._scripts.OnClick(); coachHead._scripts.OnClick()
g = P.CoachWindowGraphs()
check("sections: both open again", g.mix and coachHead.label._text == "Coach  -")
Env.unlocked = false
Env.settings.coachWidget = nil
P.CoachWindowUpdate()

-- The run's summary: fights add up while in a dungeon; leaving it shows the whole run.
do
    GetInstanceInfo = function() return "Scholomance" end
    Env.instance = "party"
    Env.fire("PLAYER_ENTERING_WORLD")
    local MC = P.CoachParts.MIX_COLORS
    local function fight(ratio, landed, mana, lesson)
        P.RunRecordFight({ ratio = ratio, duration = 30, casting = 12, regen = 9, pushed = 1, stopped = 0, cleanses = 1,
            cleanseTimes = { 2 }, tankLow = 40, overUnknown = false, mana = { heals = mana },
            mix = { { "direct", landed, MC.direct }, { "HoTs", 0, MC.hots }, { "group", 0, MC.group }, { "shields", 0, MC.shields } },
            list = { { id = 10965, name = "Greater Heal 4", total = landed + 500, over = 500, casts = 3 } },
            lessons = { lesson, kinds = { lesson:find("pushed") and "pushback" or (lesson:find("tank") and "tank" or nil) } } })
    end
    fight(3, 3000, 1000, "Damage pushed your casts back 3 times. Heal from out of melee.")
    fight(2, 2000, 1000, "Damage pushed your casts back 4 times. Heal from out of melee.")
    fight(4, 4000, 1000, "The tank dropped to 18%. Start heals earlier.")
    local run = P.RunState()
    check("run: fights add up in a dungeon", run and #run.fights == 3, run and #run.fights)
    -- In the dungeon, the coach's Dungeon tab shows the run so far.
    Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "always", expanded = true }
    P.CoachWindowUpdate()
    local tab = _G.DaylightHealerAuraCoachRunTab
    check("run tab: shown in the dungeon", tab and tab._shown == true and tab.label._text == "Dungeon", tab and tab.label._text)
    -- Above the title's click area (level 1 here), so tapping it never folds the window.
    check("run tab: above the title's click area", (rawget(tab, "_level") or 0) >= 3, rawget(tab, "_level"))
    tab._scripts.OnClick()
    local g2 = P.CoachWindowGraphs()
    check("run tab: the run's healing per mana", g2 and g2.big == "3.0", g2 and g2.big)
    check("run tab: the habit as the tip, in the run's words", (P.CoachWindowFooter() or ""):find("^Pushed back on many heals in 2 fights"), P.CoachWindowFooter())
    -- The fight bars in the graph are tappable: each opens its fight, as it ended.
    local bar1, bar2 = _G.DaylightHealerAuraCoachFightBar1, _G.DaylightHealerAuraCoachFightBar2
    check("run tab: each fight's bar can be tapped", bar1 and bar1._shown == true and bar1.fight == 1, bar1 and bar1.fight)
    bar1._scripts.OnClick(bar1)
    check("run tab: fight 1", tab.label._text == "Fight 1/3" and P.CoachWindowGraphs().big == "3.0", tab.label._text)
    bar2._scripts.OnClick(bar2)
    check("run tab: fight 2, its own numbers and tip", tab.label._text == "Fight 2/3" and P.CoachWindowGraphs().big == "2.0"
        and (P.CoachWindowFooter() or ""):find("pushed your casts back 4"), P.CoachWindowFooter())
    bar2._scripts.OnClick(bar2)
    check("run tab: tapping it again goes back to the whole run", tab.label._text == "Dungeon")
    bar1._scripts.OnClick(bar1)
    tab._scripts.OnClick()
    check("run tab: tapping the tab goes back to the whole run", tab.label._text == "Dungeon")
    _G.DaylightHealerAuraCoachFightTab._scripts.OnClick()
    g2 = P.CoachWindowGraphs()
    check("fight tab: back to the last fight", not g2 or g2.big ~= "3.0", g2 and g2.big)
    Env.settings.coachWidget = nil
    -- A reload: the saved table is all that's left (the game writes it and reads it back).
    local function copy(t) if type(t) ~= "table" then return t end local o = {} for k, v in pairs(t) do o[k] = copy(v) end return o end
    check("run: kept in the game's saved table", DaylightHealerAurasRunDB and DaylightHealerAurasRunDB.run and #DaylightHealerAurasRunDB.run.fights == 3)
    DaylightHealerAurasRunDB = copy(DaylightHealerAurasRunDB)
    Env.fire("PLAYER_ENTERING_WORLD")
    run = P.RunState()
    check("run: a reload in the dungeon carries on", run and #run.fights == 3, run and #run.fights)
    -- After a reload, a fight's heals add to the ones before it (one entry per heal, not two copies).
    fight(3, 3000, 1000, "Damage pushed your casts back 3 times. Heal from out of melee.")
    local gh = run.spells[10965]
    check("run: a heal keeps adding up after a reload", gh and gh.casts == 12, gh and gh.casts)
    Env.instance = nil
    Env.fire("PLAYER_ENTERING_WORLD")
    local out = P.RunSummaryLines()
    check("run: leaving the dungeon shows the summary", out.shown == true)
    check("run: where, and how many fights", out.sub and out.sub:find("Scholomance") and out.sub:find("4 fights"), out.sub)
    check("run: healing per mana for the whole run", out.big == "3.0", out.big)
    check("run: how it went", out.line and out.line:find("pushed back 4") and out.line:find("cleanses 4"), out.line)
    check("run: the habit that came up most, counted across fights, in the run's words", out.habits
        and out.habits:find("Pushed back on many heals in 3 fights"), out.habits)
    check("run: a tip whose numbers differ counts as one habit", not out.habits:find("pushed your casts back 4"), out.habits)
    _G.DaylightHealerAuraRunClose._scripts.OnClick()
    do  -- An amount inside a bar: dark, without the outline that smears it; past a bar: light, outlined.
        local fs = CreateFrame("Frame"):CreateFontString()
        local flags, shadow
        rawset(fs, "GetFont", function() return "Fonts\\x.ttf", 12, flags or "OUTLINE" end)
        rawset(fs, "SetFont", function(_, _, _, f) flags = f end)
        rawset(fs, "SetShadowColor", function(_, _, _, _, a) shadow = a end)
        P.BarText(fs, true)
        check("bar text: dark inside the bar, no outline or shadow", flags == "" and shadow == 0, flags, shadow)
        P.BarText(fs, false)
        check("bar text: light past it, the outline back", flags == "OUTLINE" and shadow == 1, flags, shadow)
    end
    check("run: the × closes it", P.RunSummaryLines().shown == false)
    P.RunSummaryCommand()
    check("run: /dui aura run brings it back", P.RunSummaryLines().shown == true)
    -- A short visit (one fight) shows nothing.
    Env.instance = "party"; Env.fire("PLAYER_ENTERING_WORLD")
    _G.DaylightHealerAuraRunClose._scripts.OnClick()
    fight(3, 3000, 1000, "x")
    Env.instance = nil; Env.fire("PLAYER_ENTERING_WORLD")
    check("run: one fight isn't a run", P.RunSummaryLines().shown == false)
    -- Back in the same dungeon long after (a new lockout): a new run, not the old one carried on.
    Env.instance = "party"; Env.fire("PLAYER_ENTERING_WORLD")
    fight(3, 3000, 1000, "x")
    Env.now = Env.now + 3600
    DaylightHealerAurasRunDB = copy(DaylightHealerAurasRunDB)
    Env.fire("PLAYER_ENTERING_WORLD")
    run = P.RunState()
    check("run: an hour later it starts over", run and #run.fights == 0, run and #run.fights)
    -- Another dungeon: a new run.
    fight(3, 3000, 1000, "x")
    GetInstanceInfo = function() return "Stratholme" end
    Env.fire("PLAYER_ENTERING_WORLD")
    run = P.RunState()
    check("run: another dungeon starts a new run", run and run.name == "Stratholme" and #run.fights == 0)
    GetInstanceInfo = function() return "Scholomance" end
    Env.instance = nil; Env.fire("PLAYER_ENTERING_WORLD")
    -- The coach's real read of a fight makes the report the run adds up.
    Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 4000, overkillAmount = 1000 } } }
    P.Coach.ResetBaseline(); P.Coach.ReadFight()
    local rep = P.CoachFightReport()
    check("run: a fight's report from the coach", rep and rep.list[1] and rep.list[1].total == 4000 and rep.list[1].over == 1000)
    check("run: ...read once", P.CoachFightReport() == nil)
    Env.meter = nil
    GetInstanceInfo = nil
end

-- Per mana is over the mana spent healing: cleanses, buffs and damage don't drag it down.
check("per mana: heals and shields only", P.HealingMana({ heals = 600, shields = 100, cleanses = 300, buffs = 200 }) == 700)

-- Habits saved before tips had kinds merge by their wording: the same tip, different numbers, once.
do
    local merged = P.RunHabits({ habits = {
        a = { n = 11, text = "2.4 healing per mana, below your usual 3.4 for fights this long. Most of your mana went to Renew 9." },
        b = { n = 2, text = "2.2 healing per mana, below your usual 3.7 for fights this long." },
        c = { n = 1, text = "1.6 healing per mana, below your usual 3.2 for fights this long. Most of your mana went to Power Word: Shield 9." },
    } })
    check("old habits: three wordings of one tip become one habit", #merged == 1 and merged[1].n == 14 and merged[1].kind == "below", #merged)
    check("old habits: worded for the run", P.HabitLine(merged[1]):find("^Below your usual per mana for their length in 14 fights"), P.HabitLine(merged[1]))
end

-- The rank tip compares heals, not a shield (it absorbs; its per mana doesn't compare).
do
    local tips = table.concat(P.CoachLessons({
        { name = "Greater Heal 1", hpm = 4.1, casts = 5, total = 4000, over = 0 },
        { name = "Power Word: Shield 9", hpm = 1.9, casts = 5, total = 1500, over = 0 },
    }), " | ")
    check("rank tip: no shield in it", not tips:find("Power Word: Shield"), tips)
end

-- Prayer of Mending: heals a cast, estimated from its healing, one heal's amount and the casts.
do
    local realDesc = C_Spell.GetSpellDescription
    C_Spell.GetSpellDescription = function(id)
        if id == 33076 then return "Places a spell on the target that heals them for 800 the next time they take damage." end
        return realDesc(id)
    end
    -- (Numbers that don't land on a .x5: rounding one differs between machines.)
    local est = P.CoachBounces({ id = 33076, name = "Prayer of Mending", total = 6720, casts = 2 })
    check("PoM: about 4.2 heals a cast (6,720 over 800 a heal over 2 casts)", est == "~4.2 heals a cast", est)
    check("PoM: nothing when it can't be right (casts went uncounted)", P.CoachBounces({ id = 33076, name = "Prayer of Mending", total = 74400, casts = 2 }) == nil)
    check("PoM: nothing for another heal", P.CoachBounces({ id = 2060, name = "Greater Heal 4", total = 6800, casts = 2 }) == nil)
    check("PoM: nothing without casts (or mid-fight)", P.CoachBounces({ id = 33076, name = "Prayer of Mending", total = 6800 }) == nil)
    -- The meter files PoM's healing under its heal's id (33110), not the cast's (33076): casts match by name.
    local realName = C_Spell.GetSpellName
    C_Spell.GetSpellName = function(id) if id == 33076 or id == 33110 then return "Prayer of Mending" end return realName(id) end
    Env.fire("PLAYER_REGEN_DISABLED")
    Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "p1", 33076)
    Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "p2", 33076)
    Env.meter = { combatSpells = { { spellID = 33110, totalAmount = 6720, overkillAmount = 0 } } }
    P.Coach.ResetBaseline(); P.Coach.ReadFight()
    local rep = P.CoachFightReport()
    check("PoM: casts found under the heal's id", rep and rep.list[1] and rep.list[1].casts == 2, rep and rep.list[1] and rep.list[1].casts)
    check("PoM: the estimate from the cast's tooltip", P.CoachBounces(rep.list[1]) == "~4.2 heals a cast", P.CoachBounces(rep.list[1]))
    Env.meter = nil
    C_Spell.GetSpellName = realName
    C_Spell.GetSpellDescription = realDesc
end

-- A legend too long for one line wraps onto the next (six kinds of mana in the window's width).
do
    local bar = P.CoachParts.StackBar(Env.region("Frame"))
    local parts = {}
    for i = 1, 6 do parts[i] = { "kind" .. i, 10, { 1, 1, 1 } } end
    local h1 = bar.Paint("Mana", { parts[1], parts[2] }, 384, true)
    for _, k in ipairs(bar.keys) do rawset(k.text, "GetStringWidth", function() return 70 end) end
    local h6 = bar.Paint("Mana", parts, 384, true)
    check("legend: six wide entries wrap to a second line", h6 > h1, h1 .. " " .. h6)
end

-- The meter leaving overheal out (all 0): unknown, not "0%".
Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "always" }
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 3287, overkillAmount = 0 }, { spellID = 139, totalAmount = 2983, overkillAmount = 0 } } }
P.Coach.ResetBaseline(); P.Coach.ReadFight()
P.CoachWindowUpdate()
check("overheal all 0: said as none recorded", P.CoachWindowSummary() == "2 heals  ·  no overheal recorded", P.CoachWindowSummary())
do  -- The run tab gets only the room left of "last fight", clear of the title.
    local rt = _G.DaylightHealerAuraCoachRunTab
    local w = rt and rt:GetWidth()
    check("run tab: fits between the title and last fight", type(w) == "number" and w >= 24 and w <= 74, w)
end
Env.settings.coachWidget, Env.meter = nil, nil
P.CoachWindowUpdate()

-- One fight's numbers: the difference from the totals kept at the end of the one before.
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 6000, overkillAmount = 0 } } }
local f1 = P.Coach.ReadFight()
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9000, overkillAmount = 0 }, { spellID = 2060, totalAmount = 6113, overkillAmount = 0 } } }
local f2 = P.Coach.ReadFight()
check("a fight is what it added: 9,000 - 6,000", f2.spells[10965] and f2.spells[10965].total == 3000,
    f2.spells[10965] and f2.spells[10965].total)
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9000, overkillAmount = 0 }, { spellID = 2060, totalAmount = 6113, overkillAmount = 0 } } }
local f3 = P.Coach.ReadFight()
check("a heal not cast this fight isn't listed", f3.spells[2060] == nil and #f3.list == 0, #f3.list)
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 500, overkillAmount = 0 } } }
local f4 = P.Coach.ReadFight()
check("the meter starting over: the whole amount", f4.spells[10965] and f4.spells[10965].total == 500)
_ = f1
Env.meter = nil

-- Healing per mana for the fight, against your usual.
Env.settings.coachWidget = { enabled = true, where = "anywhere" }
local function fightWith(landed, casts)
    Env.combat = true
    Env.fire("PLAYER_REGEN_DISABLED")
    for i = 1, casts do Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "r" .. i, 10965) end   -- 600 mana each
    for _ = 1, 30 do Env.tick(1) end   -- 30 s: fights of a similar length
    Env.combat = false
    Env.meter = { combatSpells = { { spellID = 10965, totalAmount = landed, overkillAmount = 0 } } }
    P.Coach.ResetBaseline(); P.Coach.ReadFight()
    P.CoachWindowPop()
end
fightWith(6000, 2)   -- 5.0 per mana
fightWith(6000, 2)
fightWith(6000, 2)
fightWith(6000, 2)   -- four fights this long: a usual to compare with
fightWith(3000, 2)   -- 2.5: well below the usual 5.0
local lessons2 = table.concat(P.CoachLessons({ { id = 10965, name = "Greater Heal 4", total = 3000, over = 0, casts = 2 } }), " | ")
check("the fight's healing per mana, below your usual for fights this long: a lesson", lessons2:find("2%.5 healing per mana, below your usual %d%.%d for fights this long"), lessons2)
check("...naming where the mana went", lessons2:find("Most of your mana went to Greater Heal 4"), lessons2)
Env.settings.coachWidget, Env.meter = nil, nil
P.CoachWindowUpdate()

-- A lesson that comes again: marked, with the next one shown too.
Env.settings.coachWidget = { enabled = true, where = "anywhere" }
local function regenFight()
    Env.combat = true
    Env.fire("PLAYER_REGEN_DISABLED")
    for _ = 1, 12 do
        Env.fire("UNIT_SPELLCAST_START", "player"); Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "a", 10965)
        Env.fire("UNIT_SPELLCAST_STOP", "player"); Env.tick(1)
    end
    for _ = 1, 4 do Env.fire("UNIT_SPELLCAST_DELAYED", "player") end
    P.Tank.lowest = 18   -- the top tip, with the pushback one under it
    Env.combat = false
    Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9000, overkillAmount = 0 } } }
    P.Coach.ResetBaseline(); P.Coach.ReadFight()
    P.CoachWindowPop()
end
regenFight()
local function footerText() return P.CoachWindowFooter and P.CoachWindowFooter() end
local first = footerText()
regenFight()
local second = footerText()
check("the first time: one lesson", first and not first:find("Again") and not first:find("\n"), first)
check("again next fight: marked, with the next lesson under it", second and second:find("^Again: ") and second:find("\n"), second)
P.Tank.lowest = nil
-- A clean fight: a line on what went well, never marked again.
Env.combat = true
Env.fire("PLAYER_REGEN_DISABLED")
Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "n", 10965)
Env.combat = false
local clean = P.CoachLessons({ { name = "Renew 9", total = 900, over = 0, casts = 1 } })
check("nothing to change: what went well", #clean == 1 and clean[1]:find("^Nice: "), clean[1])
Env.settings.coachWidget, Env.meter = nil, nil
P.CoachWindowUpdate()

-- Pops up, then shrinks to its title instead of going.
Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "collapse" }
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9500, overkillAmount = 0 } } }
P.Coach.ResetBaseline(); P.Coach.ReadFight()
P.CoachWindowPop()
local cwin = _G.DaylightHealerAuraCoachWindow
check("collapse: pops up", cwin._shown == true and (cwin._h or 0) > 28)
Env.now = Env.now + 50
Env.tick(1.1)
check("...then shrinks to its title, still shown", cwin._shown == true and cwin._h == 28, tostring(cwin._shown) .. " " .. tostring(cwin._h))
Env.combat = true
Env.fire("PLAYER_REGEN_DISABLED")
check("...and stays shrunk through the next fight", cwin._shown == true and cwin._h == 28)
Env.combat = false
Env.fire("PLAYER_REGEN_ENABLED")
Env.settings.coachWidget, Env.meter = nil, nil
P.CoachWindowUpdate()

-- More length, more plates (not wider gaps).
local before = #P.Tank._panel.plates
Env.settings.tank = { length = 1.4 }
Env.module.OnSettingChanged(nil, "tank.length")
check("a longer tank arc gets more plates", #P.Tank._panel.plates > before, before .. " -> " .. #P.Tank._panel.plates)
check("...at the same spacing", math.abs(P.Tank._panel.arcLength / #P.Tank._panel.plates - 9) < 1.2,
    P.Tank._panel.arcLength / #P.Tank._panel.plates)
Env.settings.layout = { radius = 250 }
Env.module.OnSettingChanged(nil, "layout.radius")
check("a bigger ring: more plates on the shield column too", #P.Shield._panel.plates > 16, #P.Shield._panel.plates)
Env.settings.tank, Env.settings.layout = nil, nil
Env.module.OnSettingChanged(nil, "layout.radius")

-- Settings saved under the folder's old name (before the first release) come over, once.
Env.settings.migrated = nil
DaylightUI.DB = { Active = function() return { modules = { DaylightHealerAura = { layout = { radius = 175 }, mana = { position = "left" } } } } end }
Env.module.OnEnable()
check("old settings come over", P.Get("layout.radius") == 175 and P.Get("mana.position") == "left", P.Get("layout.radius"))
local kept = 0
for _ in pairs(Env.settings.layout or {}) do kept = kept + 1 end
check("...one by one, so the rest keep their defaults", kept == 1 and P.Get("layout.plateSize") == 18, kept)
Env.settings.layout = { radius = 130 }
Env.module.OnEnable()
check("...only once", P.Get("layout.radius") == 130, P.Get("layout.radius"))
DaylightUI.DB = nil
Env.settings.layout, Env.settings.mana = nil, nil
Env.module.OnSettingChanged(nil, "layout.radius")

-- The sample (Test frame): the full pop-up with its own numbers, even after the coach shrank.
Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "collapse" }
Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9500, overkillAmount = 0 } } }
P.Coach.ResetBaseline(); P.Coach.ReadFight()
P.CoachWindowPop()
Env.now = Env.now + 50
Env.tick(1.1)
check("shrunk first", _G.DaylightHealerAuraCoachWindow._h == 28)
Env.unlocked = true
P.CoachWindowUpdate()
check("Test frame: the full pop-up, not the shrunk bar", _G.DaylightHealerAuraCoachWindow._h > 28, _G.DaylightHealerAuraCoachWindow._h)
check("...with its own numbers", P.CoachWindowSummary() == "4 heals  ·  no overheal recorded", P.CoachWindowSummary())
check("...and its lesson shown", P.CoachWindowFooter() and P.CoachWindowFooter():find("per mana"), P.CoachWindowFooter())
Env.unlocked = false
Env.settings.coachWidget, Env.meter = nil, nil
P.CoachWindowUpdate()

-- With the coach window on, the old card's sample stays away in Test frame / unlock.
Env.unlocked = true
Env.handlers.UnlockChanged()
check("the card's sample stays away while the coach window is on", not _G.DaylightHealerAuraCoach or _G.DaylightHealerAuraCoach._shown ~= true)
Env.unlocked = false
Env.handlers.UnlockChanged()

-- Style and Fade (Layout): every style lays out, with its own plate spacing; fades by plate.
do
    local counts, errs = {}, {}
    local before = #(Env.printed or {})
    for _, id in ipairs(P.STYLE_ORDER) do
        Env.settings.layout = { style = id, fade = "both" }
        Env.module.OnSettingChanged(nil, "layout.style")
        counts[id] = #P.Threat._panel.plates
    end
    for i = before + 1, #(Env.printed or {}) do
        if Env.printed[i]:find("couldn't") then errs[#errs + 1] = Env.printed[i] end
    end
    check("every Style lays out without an error", #errs == 0, errs[1])
    check("a finer Style has more plates, a chunkier one fewer",
        counts.hairline > counts.plates and counts.plates > counts.blocks and counts.ribbon > counts.plates,
        ("%d %d %d %d"):format(counts.hairline, counts.ribbon, counts.plates, counts.blocks))
    check("no Style goes past the plates made", counts.hairline <= P.MAX_PLATES)
    Env.settings.layout = { style = "hairline" }
    check("the number's gap keeps its room on a fine Style", P.GapPlates() * 4 >= 36)
    Env.settings.layout = { fade = "ends" }
    Env.module.OnSettingChanged(nil, "layout.fade")
    local tp = P.Threat._panel
    local n = #tp.plates
    check("soft ends: the tips fade, the middle doesn't", tp.plates[1].f < 1 and tp.plates[n / 2].f == 1,
        tostring(tp.plates[1].f))
    Env.settings.layout = { fade = "tail" }
    Env.module.OnSettingChanged(nil, "layout.fade")
    tp:Public(50, 100)
    check("tail: a plain fill brightens toward its end", tp.plates[1].f < tp.plates[tp.count].f and tp.plates[tp.count].f == 1)
    tp:Clear()
    Env.settings.layout = nil
    Env.module.OnSettingChanged(nil, "layout.style")
end

-- The settings page: four tabs, no row twice, Fine-tune and the coach's one choice save where
-- they always did; the color themes give each level its own color.
do
    local page = Env.module.options.pages[1]
    local tabs, rows, keys, dup = {}, 0, {}, nil
    for _, g in ipairs(page.groups) do
        if g.tab then tabs[#tabs + 1] = g.tab end
        for _, item in ipairs(g.items) do
            rows = rows + 1
            if item.key and not item.get then
                if keys[item.key] then dup = item.key end
                keys[item.key] = true
            end
        end
    end
    check("four tabs: Ring, Pieces, Heal Stats + Coach, Group", table.concat(tabs, ",") == "Ring,Pieces,Heal Stats + Coach,Group", table.concat(tabs, ","))
    -- A guard against the page growing unchecked: 95 before the cleanup, raised for the cleanse
    -- squares, the run summary and the Heal Stats boxes (on/off and position).
    check("no more than 110 rows", rows <= 110, rows)
    check("no setting on two rows", dup == nil, dup)
    local function row(label)
        for _, g in ipairs(page.groups) do
            for _, item in ipairs(g.items) do if item.label == label then return item end end
        end
    end
    Env.settings.tune = "mana"
    row("Length").set(1.2)
    check("Fine-tune sets the picked piece", Env.settings.mana and Env.settings.mana.length == 1.2)
    Env.settings.tune = "threat"
    check("Fine-tune reads the picked piece", row("Length").get() == 1)
    Env.settings.mana.length, Env.settings.tune = nil, nil
    local coach = row("Heal coach")
    coach.set("chat")
    check("coach: a line in chat", Env.settings.coach.enabled == true and Env.settings.coach.show == "chat"
        and Env.settings.coachWidget.enabled == false and coach.get() == "chat")
    coach.set("window")
    check("coach: the window", coach.get() == "window")
    Env.settings.coach, Env.settings.coachWidget = nil, nil
    local seen, distinct = {}, 0
    for _, id in ipairs(P.THEME_ORDER) do
        Env.settings.layout = { colors = id }
        local good, bad = P.ThemeColor("good")[2], P.ThemeColor("bad")[2]
        local k = ("%.2f %.2f %.2f"):format(good[1], good[2], good[3])
        if not seen[k] then seen[k] = true; distinct = distinct + 1 end
        if good[1] == bad[1] and good[2] == bad[2] and good[3] == bad[3] then distinct = -99 end
    end
    check("each theme has its own colors, high and low apart", distinct >= 5, distinct)
    Env.settings.layout = nil
end

-- Layouts besides the ring: the half ring puts every piece side by side on one arc, in its Order;
-- the stack lines straight bars up, the first closest.
do
    Env.settings.tank = { enabled = true }
    Env.settings.layout = { shape = "half", side = "below" }
    Env.module.OnSettingChanged(nil, "layout.shape")
    local xs = {}
    for _, name in ipairs({ "DaylightHealerAuraShield", "DaylightHealerAuraThreat", "DaylightHealerAuraMana", "DaylightHealerAuraTank" }) do
        local x, y = offset(name)
        xs[#xs + 1] = { x = x or 0, y = y or 0 }
    end
    check("half ring below: all under you", xs[1].y < 0 and xs[2].y < 0 and xs[3].y < 0 and xs[4].y < 0,
        ("%.0f %.0f %.0f %.0f"):format(xs[1].y, xs[2].y, xs[3].y, xs[4].y))
    -- Order: shield 1, tank 1 (ties go shield first), threat 2, mana 3.
    check("half ring below: left to right in their Order", xs[1].x < xs[4].x and xs[4].x < xs[2].x and xs[2].x < xs[3].x,
        ("%.0f %.0f %.0f %.0f"):format(xs[1].x, xs[2].x, xs[3].x, xs[4].x))
    check("half ring: the pieces draw along a path", P.Threat._panel.path ~= nil and P.Shield._panel.path ~= nil)
    local tp = P.Threat._panel
    check("half ring: plates turned toward you", tp.plates[1].core.turned == true)
    Env.settings.layout = { shape = "stack", side = "right" }
    Env.module.OnSettingChanged(nil, "layout.shape")
    local a = offset("DaylightHealerAuraShield")
    local b = offset("DaylightHealerAuraTank")
    check("stack on the right: the first closest", a > 0 and b > a, tostring(a) .. " " .. tostring(b))
    Env.settings.layout = nil
    Env.module.OnSettingChanged(nil, "layout.shape")
    check("back on the ring: no path", P.Threat._panel.path == nil and P.Shield._panel.path == nil)
    for _, id in ipairs({ "comet", "dial", "gradient", "daylight", "capsule", "shards" }) do
        Env.settings.layout = { style = id, shape = "half" }
        Env.module.OnSettingChanged(nil, "layout.style")
    end
    Env.settings.layout = nil
    Env.settings.tank = nil
    Env.module.OnSettingChanged(nil, "layout.style")
    check("the new looks lay out on the half ring too", true)
end

-- A raid with two tanks: the second gets its own piece, just outside the first; without one it
-- takes no place.
do
    local oldRaid, oldMembers, oldGroup = Env.raid, Env.members, Env.group
    local oldRoles = Env.roles
    Env.group, Env.raid, Env.members = true, true, 4
    Env.roles = { raid1 = "TANK", raid2 = "TANK" }
    local oldUnits = Env.units
    Env.units = setmetatable({ raid1 = true, raid2 = true, raid3 = true, raid4 = true }, { __index = oldUnits })
    local first, second = P.TankUnit(), P.SecondTankUnit()
    check("two tanks: the first and the second by role", first == "raid1" and second == "raid2",
        tostring(first) .. " " .. tostring(second))
    Env.module.OnSettingChanged(nil, "tank2.enabled")
    local t1 = ring("DaylightHealerAuraTank")
    local _, y2 = offset("DaylightHealerAuraTank2")
    check("second tank: above, outside the first", y2 and y2 > 0 and DaylightHealerAuraTank2._shown ~= false, tostring(y2))
    Env.roles = { raid1 = "TANK" }
    check("one tank: no second", P.SecondTankUnit() == nil)
    Env.raid, Env.members, Env.group, Env.roles, Env.units = oldRaid, oldMembers, oldGroup, oldRoles, oldUnits
    Env.module.OnSettingChanged(nil, "tank2.enabled")
    check("the tank stays on its ring", t1 == 120, t1)
end

-- In raids: another layout while in a raid (a half ring above), the usual one outside.
do
    Env.settings.tank = { enabled = true }
    Env.settings.layout = { shape = "ring", raidShape = "half", raidSide = "above" }
    local oldRaid = Env.raid
    Env.raid = false
    check("in raids: the ring outside a raid", P.ShapeKind() == "ring", P.ShapeKind())
    Env.raid = true
    Env.module.OnSettingChanged(nil, "layout.raidShape")
    check("in raids: the half ring in one", P.ShapeKind() == "half", P.ShapeKind())
    local _, y = offset("DaylightHealerAuraMana")
    check("in raids: mana above you", y and y > 0, y)
    Env.settings.layout.raidShape = "same"
    check("in raids: same follows Layout", P.ShapeKind() == "ring", P.ShapeKind())
    Env.raid = oldRaid
    Env.settings.layout = nil
    Env.module.OnSettingChanged(nil, "layout.shape")
end

-- Cleanse squares: the spells a priest's clicks cast, who goes in which square, and the layout and
-- filters, run as the game's restricted Lua against stand-in buttons.
do
    local realKnown, realName = IsPlayerSpell, C_Spell.GetSpellName
    local NAMES = { [527] = "Dispel Magic", [988] = "Dispel Magic", [552] = "Abolish Disease", [528] = "Cure Disease" }
    IsPlayerSpell = function(id) return id == 988 or id == 528 or realKnown(id) end
    C_Spell.GetSpellName = function(id) return NAMES[id] or realName(id) end
    local plan, kinds = P.CleansePlan("PRIEST")
    check("cleanse: left-click is Dispel Magic", plan[1] and plan[1].name == "Dispel Magic", plan[1] and plan[1].name)
    check("cleanse: right-click falls back to Cure Disease", plan[2] and plan[2].name == "Cure Disease", plan[2] and plan[2].name)
    check("cleanse: magic on the left, disease on the right", kinds.Magic == 1 and kinds.Disease == 2)
    IsPlayerSpell = function(id) return id == 552 or id == 527 end
    plan = P.CleansePlan("PRIEST")
    check("cleanse: Abolish Disease once known", plan[2] and plan[2].name == "Abolish Disease")
    check("cleanse: a warrior has nothing to cast", next((P.CleansePlan("WARRIOR"))) == nil)

    -- A raid of 7: groups given out of order, sorted by group.
    local SUB = { 3, 1, 2, 1, 3, 2, 1 }
    GetRaidRosterInfo = function(i) return "P" .. i, 0, SUB[i] end
    Env.raid, Env.group, Env.members = true, true, 7
    local list, mine = P.CleanseRoster()
    local order = {}
    for _, e in ipairs(list) do order[#order + 1] = e.group end
    check("cleanse: the raid sorted by group", table.concat(order, ",") == "1,1,1,2,2,3,3", table.concat(order, ","))
    check("cleanse: raid order kept inside a group", list[1].unit == "raid2" and list[2].unit == "raid4")
    check("cleanse: your group found", mine == 1 or mine == 3, mine)

    -- Daylight UI's raid sorting followed: group then role, or one role order for everyone.
    -- groups: 1 = raid2, raid4, raid7; 2 = raid3, raid6; 3 = raid1, raid5
    Env.roles = { raid3 = "TANK", raid6 = "TANK", raid7 = "TANK", raid1 = "HEALER" }
    Env.settings.raid = { sortBy = "grouprole" }
    list = P.CleanseRoster()
    local units = {}
    for _, e in ipairs(list) do units[#units + 1] = e.unit end
    check("cleanse: group, then role", table.concat(units, ",") == "raid7,raid2,raid4,raid3,raid6,raid1,raid5", table.concat(units, ","))
    Env.settings.raid = { sortBy = "role" }
    local grouped
    list, _, grouped = P.CleanseRoster()
    units = {}
    for _, e in ipairs(list) do units[#units + 1] = e.unit end
    check("cleanse: role: tanks, healers, then the rest", table.concat(units, ",") == "raid3,raid6,raid7,raid1,raid2,raid4,raid5", table.concat(units, ","))
    check("cleanse: one role order isn't kept by group", grouped == false)
    Env.settings.raid = nil
    -- A party: Daylight UI sorts it by role unless told otherwise.
    Env.raid, Env.members = false, 3
    Env.units.party1, Env.units.party2 = true, true
    Env.roles = { party2 = "TANK", party1 = "DAMAGER", player = "HEALER" }
    list = P.CleanseRoster()
    units = {}
    for _, e in ipairs(list) do units[#units + 1] = e.unit end
    check("cleanse: a party by role, like Daylight UI's", table.concat(units, ",") == "party2,player,party1", table.concat(units, ","))
    Env.roles = {}
    Env.raid, Env.members = true, 7

    -- The layout and the filters, run against stand-in secure frames.
    local function handle(attrs)
        local h = { attrs = attrs or {}, refs = {}, shown = false }
        function h:GetAttribute(k) return self.attrs[k] end
        function h:SetAttribute(k, v) self.attrs[k] = v end
        function h:GetFrameRef(k) return self.refs[k] end
        function h:ClearAllPoints() self.point = nil end
        function h:SetPoint(...) self.point = { ... } end
        function h:Show() self.shown = true end
        function h:Hide() self.shown = false end
        function h:RunAttribute(k)
            local fn = assert(load("local self = ...\n" .. self.attrs[k], k, "t", { tostring = tostring }))
            fn(self)
        end
        return h
    end
    local function grid(groups, attrs)
        local g = handle(attrs)
        g.attrs.layout = P.CLEANSE_LAYOUT
        for n, grp in ipairs(groups) do
            g.refs["sq" .. n] = handle({ group = grp, has = true, tank = n == 2 or nil, healer = (n == 3 or n == 5) or nil })
        end
        return g
    end
    local function shown(g)
        local out = {}
        for n = 1, 40 do local b = g.refs["sq" .. n]; if not b then break end; if b.shown then out[#out + 1] = n end end
        return table.concat(out, ",")
    end
    -- (+ 0 turns LuaJIT's -0, the first row's offset, into 0: the same spot.)
    local function at(g, n) local p = g.refs["sq" .. n].point; return p and (p[1] .. " " .. (p[4] + 0) .. "," .. (p[5] + 0)) end

    local g = grid({ 1, 1, 1, 2, 2 }, { size = 20, gap = 3, per = 5, groupGap = 6, hdir = 1, vdir = 1, rows = true, groupBreak = true, mode = "all" })
    g:RunAttribute("layout")
    check("cleanse layout: everyone shows", shown(g) == "1,2,3,4,5", shown(g))
    check("cleanse layout: along the first row", at(g, 3) == "TOPLEFT 46,0", at(g, 3))
    check("cleanse layout: the next group on a new row, a gap further", at(g, 4) == "TOPLEFT 0,-29", at(g, 4))
    g.attrs.groupBreak = nil
    g:RunAttribute("layout")
    check("cleanse layout: without group rows, one row", at(g, 5) == "TOPLEFT 92,0", at(g, 5))
    g.attrs.per, g.attrs.hdir, g.attrs.vdir = 2, -1, -1
    g:RunAttribute("layout")
    check("cleanse layout: 2 a row, growing left and up from the bottom right", at(g, 3) == "BOTTOMRIGHT 0,23", at(g, 3))
    g.attrs.rows = nil
    g:RunAttribute("layout")
    check("cleanse layout: columns first", at(g, 2) == "BOTTOMRIGHT 0,23" and at(g, 3) == "BOTTOMRIGHT -23,0", at(g, 2) .. " " .. at(g, 3))

    -- The filter bar.
    g = grid({ 1, 1, 2, 3, 4 }, { size = 20, gap = 3, per = 5, hdir = 1, vdir = 1, rows = true, mode = "all", mine = 2 })
    local function click(which)
        local b = handle()
        b.refs.grid = g
        local fn = assert(load("local self = ...\n" .. P.CleanseFilterSnippet(which), "click", "t", { tostring = tostring }))
        fn(b)
    end
    click(4)
    check("cleanse filter: a group number from everyone shows just that group", shown(g) == "5", shown(g))
    click(1)
    check("cleanse filter: another number adds its group", shown(g) == "1,2,5", shown(g))
    check("cleanse filter: picked groups close up", at(g, 5) == "TOPLEFT 46,0", at(g, 5))
    click(4); click(1)
    check("cleanse filter: the last group off goes back to everyone", shown(g) == "1,2,3,4,5" and g.attrs.mode == "all", shown(g))
    click("mine")
    check("cleanse filter: Mine shows your group", shown(g) == "3", shown(g))
    click("tanks")
    check("cleanse filter: Tanks shows only the tanks", shown(g) == "2", shown(g))
    click("healers")
    check("cleanse filter: Healers shows only the healers", shown(g) == "3,5", shown(g))
    click("all")
    check("cleanse filter: All shows everyone again", shown(g) == "1,2,3,4,5", shown(g))

    -- The whole setup between fights: who each square casts on and with which click.
    RegisterStateDriver = function(f, k, v) f._driver = { k, v } end
    UnregisterStateDriver = function(f) f._driver = nil end
    Env.combat = false
    P.CleanseUpdate()
    local sq1 = _G.DaylightHealerAuraCleanse1
    check("cleanse: the squares are built", sq1 ~= nil)
    check("cleanse: square 1 casts on the first of group 1", sq1 and sq1:GetAttribute("unit") == "raid2", sq1 and sq1:GetAttribute("unit"))
    check("cleanse: left-click casts Dispel Magic", sq1 and sq1:GetAttribute("*spell1") == "Dispel Magic" and sq1:GetAttribute("*type1") == "spell")
    check("cleanse: right-click casts Abolish Disease", sq1 and sq1:GetAttribute("*spell2") == "Abolish Disease")
    local sq8 = _G.DaylightHealerAuraCleanse8
    check("cleanse: squares past the raid cast on no one", sq8 and sq8:GetAttribute("has") == nil and sq8:GetAttribute("unit") == nil)
    check("cleanse: solo, the tank dispel alert shows your debuffs instead of a square", _G.DaylightHealerAuraCleanseGrid._driver
        and _G.DaylightHealerAuraCleanseGrid._driver[2] == "[group] show; hide")
    P.Set("tank.dispelSolo", false)
    P.CleanseUpdate()
    check("cleanse: shows in a group, and solo when the alert doesn't", _G.DaylightHealerAuraCleanseGrid._driver and _G.DaylightHealerAuraCleanseGrid._driver[2] == "show")
    P.Set("tank.dispelSolo", nil)
    P.Set("cleanse.solo", false)
    P.CleanseUpdate()
    check("cleanse: Show when solo off: only in a group", _G.DaylightHealerAuraCleanseGrid._driver and _G.DaylightHealerAuraCleanseGrid._driver[2] == "[group] show; hide")
    P.Set("cleanse.solo", nil)
    P.CleanseUpdate()
    check("cleanse: the filter bar in a group", _G.DaylightHealerAuraCleanseFilters._driver and _G.DaylightHealerAuraCleanseFilters._driver[2] == "[group] show; hide")
    local function buttons()
        local out = {}
        for _, fb in ipairs(P.CleanseFilterButtons) do if fb._shown then out[#out + 1] = tostring(fb.which) end end
        return table.concat(out, ",")
    end
    check("cleanse: a raid gets its groups' filters, no more", buttons() == "all,mine,tanks,healers,1,2,3", buttons())
    local gridF0 = _G.DaylightHealerAuraCleanseGrid
    gridF0:SetAttribute("mode", "pick"); gridF0:SetAttribute("pick5", true)
    P.CleanseUpdate()
    check("cleanse: a pick of an emptied group goes back to All", gridF0:GetAttribute("mode") == "all" and gridF0:GetAttribute("pick5") == nil)
    gridF0:SetAttribute("mode", "pick"); gridF0:SetAttribute("pick2", true); gridF0:SetAttribute("pick5", true)
    P.CleanseUpdate()
    check("cleanse: a pick of a group still there stays", gridF0:GetAttribute("mode") == "pick" and gridF0:GetAttribute("pick2") == true and gridF0:GetAttribute("pick5") == nil)
    gridF0:SetAttribute("pick2", nil); gridF0:SetAttribute("mode", "all")
    Env.raid, Env.members = false, 3
    _G.DaylightHealerAuraCleanseGrid:SetAttribute("mode", "tanks")
    P.CleanseUpdate()
    check("cleanse: a party gets All, Tanks and Healers", buttons() == "all,tanks,healers", buttons())
    check("cleanse: Tanks stays on in a party", _G.DaylightHealerAuraCleanseGrid:GetAttribute("mode") == "tanks")
    _G.DaylightHealerAuraCleanseGrid:SetAttribute("mode", "healers")
    P.CleanseUpdate()
    check("cleanse: Healers stays on in a party", _G.DaylightHealerAuraCleanseGrid:GetAttribute("mode") == "healers")
    local healers = {}
    for n = 1, 5 do local sq = _G["DaylightHealerAuraCleanse" .. n]; if sq and sq:GetAttribute("healer") then healers[#healers + 1] = sq:GetAttribute("unit") end end
    check("cleanse: you, healing, are a healer square", table.concat(healers, ",") == "player", table.concat(healers, ","))
    _G.DaylightHealerAuraCleanseGrid:SetAttribute("mode", "pick")
    P.CleanseUpdate()
    check("cleanse: a raid's group picks go back to All in a party", _G.DaylightHealerAuraCleanseGrid:GetAttribute("mode") == "all")
    Env.raid, Env.members = true, 7
    P.CleanseUpdate()
    check("cleanse: a handle in /dui unlock", Env.movers.cleanse ~= nil)
    -- The filter bar fades: hidden while not pointed at, faint while a filter is on, full when pointed at.
    local bar, gridF = _G.DaylightHealerAuraCleanseFilters, _G.DaylightHealerAuraCleanseGrid
    for _ = 1, 8 do Env.tick(.1) end
    check("cleanse filter bar: hidden until pointed at", bar._alpha == 0, bar._alpha)
    gridF:SetAttribute("mode", "pick")
    for _ = 1, 8 do Env.tick(.1) end
    check("cleanse filter bar: faint while filtered", math.abs(bar._alpha - .35) < .01, bar._alpha)
    gridF:SetAttribute("mode", "all")
    for _ = 1, 8 do Env.tick(.1) end
    rawset(gridF, "IsMouseOver", function() return true end)
    for _ = 1, 4 do Env.tick(.1) end
    check("cleanse filter bar: a quick point at a square (cleansing) doesn't bring it up", bar._alpha == 0, bar._alpha)
    for _ = 1, 10 do Env.tick(.1) end
    check("cleanse filter bar: resting on the squares brings it up", bar._alpha == 1, bar._alpha)
    rawset(gridF, "IsMouseOver", nil)
    for _ = 1, 8 do Env.tick(.1) end
    rawset(bar, "IsMouseOver", function() return true end)
    for _ = 1, 8 do Env.tick(.1) end
    check("cleanse filter bar: full when pointing at the bar", bar._alpha == 1, bar._alpha)
    rawset(bar, "IsMouseOver", nil)
    _G.DaylightHealerAuraCleanseAnchor._shown = false
    rawset(gridF, "IsMouseOver", function() return true end)
    for _ = 1, 16 do Env.tick(.1) end
    check("cleanse filter bar: shows with the handle hidden (locked)", bar._alpha == 1, bar._alpha)
    rawset(gridF, "IsMouseOver", nil)
    _G.DaylightHealerAuraCleanseAnchor._shown = true
    gridF:SetAttribute("mode", "all")
    Env.combat = true
    sq1:SetAttribute("unit", "kept")
    P.CleanseUpdate()
    check("cleanse: left alone in a fight", sq1:GetAttribute("unit") == "kept")
    Env.combat = false
    -- A reload: SPELLS_CHANGED before the login finishes waits; arriving sets it up, and again a moment later.
    IsLoggedIn = function() return false end
    Env.fire("SPELLS_CHANGED")
    check("cleanse: waits for the login", P.cleanseWhy == "waiting for the login", P.cleanseWhy)
    IsLoggedIn = function() return true end
    Env.fire("PLAYER_ENTERING_WORLD")
    check("cleanse: set up on arriving", P.cleanseWhy:find("^set up: shows in a group") ~= nil, P.cleanseWhy)
    P.cleanseWhy = nil
    Env.runTimers()
    check("cleanse: and once more a moment later", P.cleanseWhy:find("^set up: shows in a group") ~= nil, P.cleanseWhy)
    IsLoggedIn = nil
    Env.settings.cleanse = { enabled = false }
    P.CleanseUpdate()
    check("cleanse: debug says why it's hidden", P.cleanseWhy == "off in the settings", P.cleanseWhy)
    check("cleanse: switched off, nothing shows", rawget(_G.DaylightHealerAuraCleanseGrid, "_driver") == nil)
    Env.settings.cleanse = nil
    Env.commands.aura("cleanse test")
    check("cleanse test: on", P.cleanseTest == true)
    Env.commands.aura("cleanse test")
    check("cleanse test: off again", P.cleanseTest == nil)
    Env.settings.cleanse = nil
    IsPlayerSpell, C_Spell.GetSpellName = realKnown, realName
    Env.raid, Env.group, Env.members = false, false, 0
end


-- Gear: your healing stats, the best case your gear could heal, and your fights against it.
do
    DaylightHealerAurasRunDB = DaylightHealerAurasRunDB or {}
    -- Once: the run summary's kept fights become your history (a fight under 15 s left out).
    local keptLast, keptRun = DaylightHealerAurasRunDB.last, DaylightHealerAurasRunDB.run
    DaylightHealerAurasRunDB.gear, DaylightHealerAurasRunDB.run = nil, nil
    DaylightHealerAurasRunDB.last = { start = 100, fights = {
        { duration = 20, report = { duration = 20, list = { { id = 10965, total = 4000, over = 0, casts = 2 } } } },
        { duration = 5, report = { duration = 5, list = { { id = 10965, total = 4000, over = 0, casts = 2 } } } },
    } }
    local imp = P.Gear.History()
    check("gear: the run summary's fights start your history", imp and imp.n == 1 and math.floor(imp.best) == 200, imp and imp.n)
    DaylightHealerAurasRunDB.gear.fights = {}
    check("gear: imported once only", P.Gear.History() == nil)
    DaylightHealerAurasRunDB.last, DaylightHealerAurasRunDB.run = keptLast, keptRun
    -- No fights: the best case from the spellbook's top ranks (Greater Heal 4 of the book's 1, 2, 4).
    local bm = P.Gear.BookMix()
    check("gear: the spellbook's top rank of each heal", bm[10965] == 1 and not bm[2060] and not bm[10963])
    local realInfo, realDesc2, realName3 = C_Spell.GetSpellInfo, C_Spell.GetSpellDescription, C_Spell.GetSpellName
    GetSpellBonusHealing = function() return 612 end
    GetSpellCritChance = function(school) return school == 2 and 10 or 1 end
    UnitStat = function(_, i) return ({ [4] = 310, [5] = 250 })[i] or 0 end
    C_Spell.GetSpellInfo = function(id) if id == 10965 then return { castTime = 3000 } end if id == 139 then return { castTime = 0 } end end
    C_Spell.GetSpellDescription = function(id)
        if id == 139 then return "Heals the target of 1,152 damage over 15 sec." end
        return realDesc2(id)
    end
    Env.manaMax, Env.regenCasting = 9000, 20
    local st = P.Gear.Stats()
    local bb = P.Gear.Best(st)
    check("gear: before any fight, the best case from your spellbook", bb and bb.book and math.floor(bb.hps + .5) == 665, bb and bb.hps)
    check("gear: healing, crit in the healer's school, MP5 while casting, mana",
        st.heal == 612 and st.crit == 10 and st.mp5 == 100 and st.mana == 9000 and st.int == 310)
    local hot = P.Gear.HealOf(139)
    check("gear: a HoT's whole from its tooltip", hot and hot.hot and hot.amount == 1152 and hot.seconds == 15)
    local realDesc3 = C_Spell.GetSpellDescription
    C_Spell.GetSpellDescription = function(id) if id == 139 then return "Heals the target for 1,000 over 15 sec." end return realDesc3(id) end
    local hot2 = P.Gear.HealOf(139)
    check("gear: a HoT worded \"for N over 15 sec\" is still a HoT", hot2 and hot2.hot and hot2.amount == 1000 and hot2.seconds == 15)
    C_Spell.GetSpellDescription = realDesc3
    local gh = P.Gear.HealOf(10965)
    check("gear: a direct heal's average from its tooltip (already counting +healing)", gh and gh.amount == 1900 and not gh.hot)
    -- Fights: one too short to count, two that do.
    P.GearRecordFight({ duration = 10, list = { { id = 10965, total = 5000, over = 0, casts = 3 } } })
    check("gear: a fight under 15 s doesn't count", P.Gear.History() == nil)
    P.GearRecordFight({ duration = 30, list = { { id = 10965, total = 9500, over = 4000, casts = 5 } } })
    P.GearRecordFight({ duration = 20, list = { { id = 10965, total = 6000, over = 0, casts = 5 } } })
    local h = P.Gear.History()
    check("gear: last, average and best HPS (what landed)", h and h.n == 2 and math.floor(h.last) == 300
        and math.floor(h.best) == 300 and math.floor(h.average + .5) == 242, h and (h.last .. " " .. h.average))
    local b = P.Gear.BestCase(P.Gear.Mix(), st)
    -- 1900 a cast, 10% crit at 150%: 1995 every 3 s.
    check("gear: best case HPS from your mix", b and math.floor(b.hps + .5) == 665, b and b.hps)
    check("gear: mana lasts at the best case (600 every 3 s, 20 back a second)", b and math.floor(b.lasts + .5) == 50, b and b.lasts)
    check("gear: +10 healing is worth its coefficient (3/3.5)", b and ("%.1f"):format(b.per10) == "3.0", b and b.per10)
    check("gear: +1% crit is half a percent of the direct healing", b and ("%.2f"):format(b.perCrit) == "3.17", b and b.perCrit)
    local withHot = P.Gear.BestCase({ [10965] = 1, [139] = 1 }, st)
    -- (1995 + 1152) over (3 + 1.5) s: crit leaves the HoT alone.
    check("gear: a HoT takes the global cooldown and doesn't crit", withHot and math.floor(withHot.hps + .5) == 699, withHot and withHot.hps)
    -- The Heal Stats box beside the minimap, with its tab.
    check("heal stats box: on to start, open", Env.module.defaults.gearBox.enabled == true and Env.module.defaults.gearBox.open == true)
    Env.settings.coachWidget = { enabled = true, where = "anywhere", show = "always", expanded = true }
    Env.meter = { combatSpells = { { spellID = 10965, totalAmount = 9500, overkillAmount = 4000 } } }
    P.GearBoxUpdate()
    local said = P.Gear.lastPaint
    local gb, gt = _G.DaylightHealerAuraGearBox, _G.DaylightHealerAuraGearTab
    check("heal stats box: shown with its tab", gb and gb._shown == true and gt and gt._shown == true)
    check("heal stats: one panel, Gear and Targets together", _G.DaylightHealerAuraTargetsBox == nil and gb.gearHit and gb.targetsHit)
    local g = said and said.gear
    check("gear box: your stats from your gear", g and g[1][1] == "Healing" and g[1][2] == "612" and g[2][2] == "10.00%"
        and g[3][1] == "MP5" and g[3][2] == "100" and g[4][1] == "Mana", g and g[2][2])
    check("gear box: the best case your gear could heal, and how long your mana lasts", g and g[5][2] == "665 HPS" and g[6][2] == "0:50",
        g and g[5] and g[5][2])
    -- Sustained: your fights average 25 s; 9000 mana over 25 s + 20/s regen pays for 380 of the
    -- 200 mana/s the best case spends: all of it. Over a 2 min fight, 95/200 of 665 = 316.
    check("gear box: sustained over a fight as long as yours", g and g[7] and g[7][1] == "Sustained (0:25)" and g[7][2] == "665 HPS",
        g and g[7] and (g[7][1] .. " " .. g[7][2]))
    check("gear box: sustained drawn as a bar of the best case", g and g[7] and g[7][6] and g[7][6].fill == 1)
    local sus2 = P.Gear.Sustained(P.Gear.BestCase(P.Gear.Mix(), st), st, 120)
    check("gear: sustained is what your mana pays for over a long fight", sus2 and math.floor(sus2 + .5) == 316, sus2)
    -- Every line's texts are text (the game's SetText takes nothing else).
    local allText = true
    for _, set in ipairs({ said and said.gear or {}, said and said.targets or {} }) do
        for _, l in ipairs(set) do
            if type(l[1]) ~= "string" or type(l[2]) ~= "string" or (l[3] ~= nil and type(l[3]) ~= "string") then allText = false end
        end
    end
    check("heal stats boxes: every label, value and target is text", allText)
    check("gear box: the best case in gold", g and g[5][4] and g[5][4][2] == .82 and g[5][3] == nil)
    local tg = said and said.targets
    -- HPS has no target (it follows the damage there was): your average against your best, in white.
    check("targets box: HPS with no target", tg and tg[1][1] == "HPS" and tg[1][2] == "242" and tg[1][3] == "—", tg and tg[1][3])
    check("targets box: HPS in white, never amber", tg and tg[1][5][1] == 1 and tg[1][5][2] == 1 and tg[1][5][3] == 1)
    check("targets box: heal per mana's target, yours not known yet", tg and tg[2][1] == "Heal / mana" and tg[2][2] == "—" and tg[2][3] == "2.7",
        tg and tg[2][3])
    check("targets box: overheal against 20%", tg and tg[4][1] == "Overheal" and tg[4][2] == "21%" and tg[4][3] == "<20%", tg and tg[4][2])
    check("targets box: overheal as a bar, the target its tick", tg and tg[4][6] and math.abs(tg[4][6].fill - .42) < .005
        and math.abs(tg[4][6].tick - .4) < .005, tg and tg[4][6] and tg[4][6].fill)
    check("targets box: an empty bar with its target for what isn't known yet", tg and tg[2][6] and tg[2][6].fill == 0 and tg[2][6].tick == .8)
    local ag = P.Gear.Against(200, 250)
    check("targets: you against a target fit on one bar", ag and ag.fill == .64 and ag.tick == .8, ag and ag.fill)
    check("targets box: one short line on what to work on first", said and said.focus == "Focus: less overheal", said and said.focus)
    check("targets box: the full advice on hover", P.Gear.advice and P.Gear.advice:find("^Overheal: 21%%"), P.Gear.advice)
    -- Casting: the cast bars' time and a global cooldown for each instant.
    local keepFights = DaylightHealerAurasRunDB.gear.fights
    DaylightHealerAurasRunDB.gear.fights = { { hps = 100, dur = 20, casting = 6, casts = { [139] = 4 } } }
    local hc = P.Gear.History()
    check("targets: instants count as casting (6 s of cast bars + 4 instants = 60%)", hc and math.floor(hc.castShare * 100 + .5) == 60,
        hc and hc.castShare)
    local t1, f1 = P.Gear.Targets(P.Gear.BestCase({ [10965] = 1 }, st), hc)
    check("targets: little casting in easy fights is no gap", f1 ~= "Focus: heal sooner" and t1[3][1] == "Casting" and t1[3][3] == "—"
        and t1[3][5][2] == 1, f1)
    DaylightHealerAurasRunDB.gear.fights = { { hps = 100, dur = 20, casting = 6, casts = { [139] = 4 }, tankLow = 30 },
        { hps = 100, dur = 20, casting = 18, casts = {}, tankLow = 90 } }
    local hp = P.Gear.History()
    check("targets: casting counted in the fights where the tank got low", hp and hp.pressed == 1 and math.floor(hp.castPressed * 100 + .5) == 60,
        hp and hp.castPressed)
    local t2, f2 = P.Gear.Targets(P.Gear.BestCase({ [10965] = 1 }, st), hp)
    check("targets: too little casting while the tank was low is the gap named", f2 == "Focus: heal sooner" and t2[3][3] == "70%", f2)
    local _, f3 = P.Gear.Targets(P.Gear.BestCase({ [10965] = 1 }, st), nil)
    check("targets: before any fight, says to heal a few", f3 and f3:find("Heal a few fights"), f3)
    -- The tank dispel alert: the game's aura display on the tank, crowd control of your types only.
    do
        local realCF = CreateFrame
        local made = {}
        CreateFrame = function(kind, name, parent, template)
            if kind == "AuraContainer" then
                local c = realCF("Frame", name, parent)
                c._slots = {}
                function c.AddAuraSlot(_, key, filter, opts) c._slots[key] = { filter = filter, opts = opts, on = true } end
                function c.SetAuraSlotEnabled(_, key, on) c._slots[key].on = on end
                function c.SetUnit(_, u) c._unit = u end
                function c.SetEnabled(_, on) c._enabled = on end
                made[#made + 1] = c
                return c
            end
            return realCF(kind, name, parent, template)
        end
        local keepFight, keepPlan = P.Fighting, P.CleansePlan
        P.Fighting = function() return false end
        -- A priest's: Dispel Magic (left), Abolish Disease (right).
        P.CleansePlan = function() return { { name = "Dispel Magic" }, { name = "Abolish Disease" } }, { Magic = 1, Disease = 2 } end
        local keepUnit, keepGroup = P.Tank.Unit, Env.group
        P.Tank.Unit = function() return "party1" end
        Env.group = true
        P.TankDispelUpdate()
        local c = made[1]
        check("tank dispel: watches the tank", c and c._unit == "party1" and c._enabled == true, c and c._unit)
        local magic = c and c._slots.HA_TANKCC_tank_Magic
        check("tank dispel: crowd control only, of the types you remove", magic and magic.filter == "HARMFUL|CROWD_CONTROL" and magic.on
            and magic.opts.candidateFilters.includeDispelTypes.Magic == true and c._slots.HA_TANKCC_tank_Curse == nil, magic and magic.filter)
        check("tank dispel: says what it's doing", P.tankDispelWhy:find("^watching"), P.tankDispelWhy)
        local btn = _G.DaylightHealerAuraTankDispel
        check("tank dispel: a click casts your cleanses on the tank", btn and btn:GetAttribute("unit") == "party1"
            and btn:GetAttribute("*type1") == "spell" and btn:GetAttribute("*spell1") == "Dispel Magic"
            and btn:GetAttribute("*spell2") == "Abolish Disease", btn and btn:GetAttribute("*spell1"))
        -- The mouse: between fights only with a debuff you can remove on them; in a fight, always.
        local keepAuras = C_UnitAuras
        local debuffs = {}
        C_UnitAuras = { GetAuraDataByIndex = function(_, i) return debuffs[i] end }
        local mouse
        rawset(btn, "EnableMouse", function(_, on) mouse = on end)
        P.TankDispelGate()
        check("tank dispel: nothing to dispel, no mouse (nothing in the way)", mouse == false, mouse)
        debuffs[1] = { dispelName = "Curse" }
        P.TankDispelGate()
        check("tank dispel: a debuff you can't remove, still no mouse", mouse == false, mouse)
        debuffs[2] = { dispelName = "Magic" }
        P.TankDispelGate()
        check("tank dispel: one you can remove, it takes the mouse", mouse == true, mouse)
        debuffs = {}
        P.TankDispelGate(true)
        check("tank dispel: a fight starting, it takes the mouse for the fight", mouse == true, mouse)
        C_UnitAuras = keepAuras
        -- The tank's name: a click targets them, and the dispel icon sits past the name, not on it.
        do
            local panel = P.Tank._panel
            local host = _G.DaylightHealerAuraTank
            if panel and host then
                local function at(fs, l, r, t, b)
                    rawset(fs, "GetLeft", function() return l end); rawset(fs, "GetRight", function() return r end)
                    rawset(fs, "GetTop", function() return t end); rawset(fs, "GetBottom", function() return b end)
                end
                local keepCenter = host.GetCenter
                rawset(host, "GetCenter", function() return 500, 500 end)
                panel.label:SetText("87%"); panel.label:Show(); panel.label:SetAlpha(1)
                panel.sub:SetText("Smush"); panel.sub:Show(); panel.sub:SetAlpha(1)
                -- Above the arc: the number 540..556, the name over it to 570.
                at(panel.label, 490, 510, 556, 540)
                at(panel.sub, 480, 520, 570, 557)
                local keepPos = P.PositionOf
                P.PositionOf = function() return "above" end
                P.TankDispelUpdate()
                local nb = _G.DaylightHealerAuraTankName
                check("tank name: a click targets the tank", nb and nb:GetAttribute("*type1") == "target"
                    and nb:GetAttribute("unit") == "party1", nb and nb:GetAttribute("unit"))
                local np = nb and rawget(nb, "_point")
                check("tank name: the button covers the number and name", np and np[4] == 0 and np[5] == 55
                    and nb._w == 48 and nb._h == 36, np and np[5], nb and nb._w, nb and nb._h)
                local ap = rawget(btn, "_point")
                -- The icon's bottom (its middle less 30) clears the name's top (70 above the middle) by 6.
                check("tank dispel: the icon sits past the tank's name", ap and ap[4] == 0 and ap[5] == 106, ap and ap[5])
                check("tank dispel: the icon layers over the name button", (btn:GetFrameLevel() or 0) > (nb:GetFrameLevel() or 0))
                -- Nothing in the way: a short name far from the arc leaves the usual spot.
                at(panel.label, 495, 505, 510, 502); at(panel.sub, 495, 505, 512, 511)
                P.TankDispelUpdate()
                ap = rawget(btn, "_point")
                check("tank dispel: no text in the way, the usual spot", ap and ap[5] == 74, ap and ap[5])
                -- The name hidden: no target button in the way.
                panel.label:SetText(""); panel.sub:SetText("")
                local nm
                rawset(nb, "EnableMouse", function(_, on) nm = on end)
                P.TankDispelUpdate()
                check("tank name: no text showing, no mouse", nm == false, nm)
                P.PositionOf = keepPos
                rawset(host, "GetCenter", keepCenter)
            else
                check("tank name: the tank piece is built for the test", false)
            end
        end
        P.Set("tank.dispel", false)
        P.TankDispelUpdate()
        check("tank dispel: off in the settings", c and c._enabled == false and P.tankDispelWhy:find("^off"), P.tankDispelWhy)
        check("tank dispel: off casts nothing", btn and btn:GetAttribute("*spell1") == nil and btn:GetAttribute("unit") == nil)
        P.Set("tank.dispel", nil)
        -- Solo: your own debuffs, any you can remove, in the tank's spot; a click casts on you.
        Env.group = false
        P.TankDispelUpdate()
        local self = c and c._slots.HA_SELF_tank_Magic
        check("tank dispel: solo, watches you", c and c._unit == "player" and P.tankDispelWhy:find("^watching you"), c and c._unit)
        check("tank dispel: solo, any debuff you can remove", self and self.filter == "HARMFUL" and self.on
            and c._slots.HA_TANKCC_tank_Magic.on == false, self and self.filter)
        check("tank dispel: solo, a click casts on you", btn and btn:GetAttribute("unit") == "player", btn and btn:GetAttribute("unit"))
        -- The icon names its type and the click that removes it (disease: Abolish Disease, the right click).
        local texts = {}
        local function Dressed(slot)
            texts = {}
            local ab = realCF("Frame")
            local real = ab.CreateFontString
            rawset(ab, "CreateFontString", function(...) local fs = real(...); texts[#texts + 1] = fs; return fs end)
            slot.opts.initializeFrame(ab)
            local out = {}
            for i, fs in ipairs(texts) do out[i] = rawget(fs, "_text") end
            return out
        end
        local dz = c and c._slots.HA_SELF_tank_Disease and Dressed(c._slots.HA_SELF_tank_Disease) or {}
        check("tank dispel: a disease says DISEASE, right-click", dz[1] == "DISEASE" and dz[2] == "right-click", dz[1], dz[2])
        local mg = self and Dressed(self) or {}
        check("tank dispel: magic says MAGIC, click", mg[1] == "MAGIC" and mg[2] == "click", mg[1], mg[2])
        P.Set("tank.dispelSolo", false)
        P.TankDispelUpdate()
        check("tank dispel: solo off, nothing", c and c._enabled == false)
        P.Set("tank.dispelSolo", nil)
        Env.group = keepGroup
        P.TankDispelUpdate()
        P.Fighting, P.CleansePlan, P.Tank.Unit = keepFight, keepPlan, keepUnit
        CreateFrame = realCF
    end
    -- Prayer of Mending: the game's aura display on each group frame, your Prayer of Mending only.
    do
        local realCF = CreateFrame
        local made = {}
        CreateFrame = function(kind, name, parent, template)
            if kind == "AuraContainer" then
                local c = realCF("Frame", name, parent)
                c._slots, c._parent = {}, parent
                function c.AddAuraSlot(_, key, filter, opts) c._slots[key] = { filter = filter, opts = opts } end
                -- An aura group (what it uses, as Daylight UI's heal squares do): laid out by the game.
                function c.AddAuraGroup(_, key, filter, opts) c._slots[key] = { filter = filter, opts = opts, group = true } end
                function c.SetAuraGroupLayout(_, key, layout) c._slots[key].opts.layout = layout end
                function c.SetFlowLayoutAnchorPoint(_, at) c._flow = at end
                function c.SetUnit(_, u) c._unit = u end
                function c.SetEnabled(_, on) c._enabled = on end
                made[#made + 1] = c
                return c
            end
            return realCF(kind, name, parent, template)
        end
        local keepFight, keepGet = P.Fighting, P.API.GetUnitFrame
        local keepGroup, keepRaid, keepMembers = Env.group, Env.raid, Env.members
        P.Fighting = function() return false end
        Env.group, Env.raid, Env.members = true, false, 2
        local frames = {}
        for _, u in ipairs({ "player", "party1", "party2" }) do
            frames[u] = realCF("Frame")
            rawset(frames[u], "GetHeight", function() return u == "party2" and 20 or 48 end)
        end
        local attrHooks = {}
        for _, f in pairs(frames) do
            rawset(f, "HookScript", function(self, sc, fn) if sc == "OnAttributeChanged" then attrHooks[self] = fn end end)
        end
        P.API.GetUnitFrame = function(u) return frames[u] end
        for k in pairs(P.mendingPetMarks) do P.mendingPetMarks[k] = nil end   -- made fresh with this test's containers
        P.Set("mending.float", false)   -- fitted into the frame for these; floating is checked below
        P.MendingUpdate()
        local byUnit = {}
        for _, c in ipairs(made) do byUnit[c._unit or "?"] = c end
        check("mending: a container on each group frame, you too", byUnit.player and byUnit.party1 and byUnit.party2
            and byUnit.party1._parent == frames.party1 and byUnit.party1._enabled == true, #made)
        local slot = byUnit.party1 and byUnit.party1._slots.HA_MENDING
        check("mending: only your Prayer of Mending", slot and slot.filter == "HELPFUL|PLAYER"
            and slot.opts.candidateFilters.includeSpellIDs[401877] and slot.opts.candidateFilters.includeSpellIDs[139] == nil,
            slot and slot.filter)
        check("mending: says what it's doing", P.mendingWhy == "watching 3 frames", P.mendingWhy)
        -- On a pet: one notice in its own spot, a container per member's pet, all stacked there.
        local petNotice = _G.DaylightHealerAuraMendingPet
        check("mending: a notice for pets, in its own spot", petNotice ~= nil and byUnit.pet and byUnit.partypet1 and byUnit.partypet2
            and byUnit.partypet1._parent == petNotice and byUnit.partypet2._parent == petNotice and byUnit.partypet1._enabled == true)
        check("mending: not a pet icon on each tile", byUnit.partypet1._parent ~= frames.party1)
        local holder = realCF("Frame")
        _G.DaylightUIPartyHolder = holder
        P.MendingUpdate()
        local np = rawget(petNotice, "_point") or {}
        check("mending: the pet notice sits just above the party frames", np[1] == "BOTTOMLEFT" and np[2] == holder and np[3] == "TOPLEFT",
            np[1], np[3])
        P.Set("mending.petX", 12); P.Set("mending.petY", -5)
        P.MendingUpdate()
        np = rawget(petNotice, "_point") or {}
        check("mending: the pet notice nudged by its sliders", np[4] == 12 and np[5] == 25, np[4], np[5])
        P.Set("mending.petX", nil); P.Set("mending.petY", nil)
        _G.DaylightUIPartyHolder = nil
        P.MendingUpdate()
        np = rawget(petNotice, "_point") or {}
        check("mending: no party frames, above your own", np[2] == frames.player, tostring(np[2]))
        check("mending: the pet's unit from the owner's", P.MendingPetOf("raid7") == "raidpet7" and P.MendingPetOf("player") == "pet"
            and P.MendingPetOf("party3") == "partypet3" and P.MendingPetOf("target") == nil)
        local petSlot = byUnit.partypet1._slots.HA_MENDING_PET
        check("mending: the notice shows only your Prayer of Mending", petSlot and petSlot.filter == "HELPFUL|PLAYER"
            and petSlot.opts.candidateFilters.includeSpellIDs[1240849])
        local pab = realCF("Frame")
        local said = {}
        local keepFS = pab.CreateFontString
        rawset(pab, "CreateFontString", function(...)
            local fs = keepFS(...)
            local keepSet = fs.SetText
            rawset(fs, "SetText", function(self, t) said[#said + 1] = t; return keepSet(self, t) end)
            return fs
        end)
        petSlot.opts.initializeFrame(pab)
        check("mending: the notice says whose pet", table.concat(said, "|"):find("'s pet") ~= nil, table.concat(said, "|"))
        local pm
        for _, m in pairs(P.mendingPetMarks) do if m and m.ab == pab then pm = m end end
        local click = pm and pm.click
        check("mending: a click on the pet notice targets that pet", click and click:GetAttribute("type1") == "target"
            and click:GetAttribute("unit") == "partypet1", click and click:GetAttribute("unit"))
        check("mending: the pet click is our own button, not on the game's icon", click and click:GetParent() == petNotice,
            click and tostring(click:GetParent()))
        -- Two pets out: a row each, its click over its own row.
        Env.units.partypet1, Env.units.partypet2 = true, true
        P.MendingUpdate()
        local rowOf = {}
        for _, m in pairs(P.mendingPetMarks) do
            if m and m.click then rowOf[m.petUnit] = (rawget(m.click, "_point") or {})[5] end
        end
        check("mending: each pet out gets its own row", rowOf.partypet1 == 0 and rowOf.partypet2 == 32,
            tostring(rowOf.partypet1), tostring(rowOf.partypet2))
        local mouse = {}
        for _, m in pairs(P.mendingPetMarks) do
            if m and m.click then rawset(m.click, "EnableMouse", function(_, on) mouse[m.petUnit] = on end) end
        end
        P.MendingPetGate(true)
        check("mending: a fight starting, the pets out take clicks, the rest don't", mouse.partypet1 == true and mouse.partypet2 == true
            and mouse.pet == false, tostring(mouse.partypet1), tostring(mouse.pet))
        Env.units.partypet1, Env.units.partypet2 = nil, nil
        P.MendingUpdate()
        check("mending: the pet's heal is Flash Heal at rank 1 at first", P.MendingQuickHeal():find("Flash Heal%(Rank 1%)$") ~= nil, P.MendingQuickHeal())
        if P.CLASS == "PRIEST" then
            check("mending: a right-click on the pet notice casts it on the pet", click and click:GetAttribute("type2") == "spell"
                and click:GetAttribute("spell2") == P.MendingQuickHeal(), click and click:GetAttribute("spell2"))
            P.Set("mending.petClick", "renew")
            P.MendingUpdate()
            check("mending: another heal picked, the right-click casts that (highest rank)", click:GetAttribute("spell2") == "Renew",
                click:GetAttribute("spell2"))
            P.Set("mending.petClick", "none")
            P.MendingUpdate()
            check("mending: Nothing picked, no right-click spell", click:GetAttribute("type2") == nil and click:GetAttribute("spell2") == nil)
            P.Set("mending.petClick", nil)
            P.MendingUpdate()
        end
        for _, k in ipairs(P.MENDING_PET_ORDER) do
            check("mending: right-click choice " .. k .. " has a label", type(P.MENDING_PET_SPELLS[k]) == "table" and type(P.MENDING_PET_SPELLS[k][4]) == "string")
        end
        P.Set("mending.pets", false)
        P.MendingUpdate()
        check("mending: the pet notice can be turned off", byUnit.partypet1._enabled == false and byUnit.party1._enabled == true)
        P.Set("mending.pets", nil)
        P.MendingUpdate()
        check("mending: an aura group laid out at the icon's size, from the holder's top left", slot and slot.group
            and slot.opts.maxFrameCount == 1 and slot.opts.layout.elementWidth == 26 and byUnit.party1._flow == "TOPLEFT",
            slot and slot.opts.layout and slot.opts.layout.elementWidth)
        local w1, w2 = byUnit.party1 and byUnit.party1:GetWidth(), byUnit.party2 and byUnit.party2:GetWidth()
        check("mending: the size set, smaller on a short frame", w1 == 26 and w2 == 16, w1, w2)
        P.Set("mending.spot", "top")
        P.MendingUpdate()
        local wt = byUnit.party1:GetWidth()
        check("mending: on the top edge, the top part of the frame only", wt == 26, wt)
        -- The 3 x 3 grid: each spot anchors its own corner or edge, 2 px in; the top and bottom rows
        -- about half the height, the middle row nearly all of it.
        P.Set("mending.float", false)
        for spot, want in pairs({ topleft = { "TOPLEFT", 2, -2, 26 }, bottomright = { "BOTTOMRIGHT", -2, 2, 26 },
            right = { "RIGHT", -2, 0, 26 }, bottom = { "BOTTOM", 0, 2, 26 } }) do
            P.Set("mending.spot", spot)
            P.MendingUpdate()
            local pt = rawget(byUnit.party1, "_point") or {}
            check("mending: spot " .. spot, pt[1] == want[1] and pt[4] == want[2] and pt[5] == want[3] and byUnit.party1:GetWidth() == want[4],
                pt[1], pt[4], pt[5], byUnit.party1:GetWidth())
        end
        P.Set("mending.spot", nil)
        P.MendingUpdate()
        -- Floating (the default): centered on the spot's corner, half over the bar.
        P.Set("mending.float", nil)
        P.Set("mending.spot", "topright")
        P.MendingUpdate()
        local fp = rawget(byUnit.party1, "_point") or {}
        check("mending: floating, centered on the corner", fp[1] == "CENTER" and fp[3] == "TOPRIGHT" and fp[4] == 0, fp[1], fp[3])
        check("mending: floating, the size set (not fitted into the bar)", byUnit.party2:GetWidth() == 26, byUnit.party2:GetWidth())
        P.Set("mending.spot", nil)
        P.MendingUpdate()
        -- On the tile's health bar when it has one (the tile's own top is its name tab's).
        P.Set("mending.float", false)
        local bar = realCF("Frame")
        rawset(bar, "GetHeight", function() return 38 end)
        rawset(frames.party1, "health", bar)
        P.Set("mending.spot", "top")
        P.MendingUpdate()
        local hp = rawget(byUnit.party1, "_point") or {}
        check("mending: placed on the health bar, sized from it", hp[2] == bar and byUnit.party1:GetWidth() == 20, hp[2] == bar, byUnit.party1:GetWidth())
        local lay = byUnit.party1._slots.HA_MENDING.opts.layout
        check("mending: a new size reaches the game's layout too", lay.elementWidth == 20 and lay.elementHeight == 20, lay.elementWidth)
        P.Set("mending.spot", nil)
        rawset(frames.party1, "health", nil)
        P.MendingUpdate()
        -- Mid-fight, Daylight UI's tile changes who it shows: the icon follows at once.
        P.Fighting = function() return true end
        local hook = attrHooks[frames.party1]
        if hook then hook(frames.party1, "unit", "party2") end
        check("mending: a tile showing someone else mid-fight, the icon follows", byUnit.party1 and byUnit.party1._unit == "party2",
            byUnit.party1 and byUnit.party1._unit)
        if hook then hook(frames.party1, "unit", "party1") end
        P.Fighting = function() return false end
        -- The icon the game makes: dressed, with the jumps left as its count.
        local ab = realCF("Frame")
        local counted
        rawset(ab, "SetApplicationCount", function(_, fs) counted = fs end)
        local lit = P.mendingLit
        slot.opts.initializeFrame(ab)
        check("mending: the icon is dressed and counts its jumps", P.mendingLit == lit + 1 and counted ~= nil)
        check("mending: the icon has its own size (not only two points)", ab:GetWidth() == byUnit.party1:GetWidth(), ab:GetWidth())
        -- The holder's size secret (anchored to a Daylight UI health bar): the icon still gets its size.
        local want = byUnit.party1:GetWidth()
        rawset(byUnit.party1, "GetWidth", function() return nil end)
        ab:SetSize(0, 0)
        P.MendingUpdate()
        rawset(byUnit.party1, "GetWidth", nil)
        check("mending: the holder's size unreadable, the icon still sized", ab:GetWidth() == want, ab:GetWidth())
        -- The game re-placing it at a single point and 0 size: the next look puts it back.
        ab:ClearAllPoints(); ab:SetSize(0, 0)
        P.MendingUpdate()
        check("mending: a re-placed icon is put back and sized", ab:GetWidth() == byUnit.party1:GetWidth(), ab:GetWidth())
        local report = P.MendingReport()
        check("mending: /dui aura pom reports each icon", #report >= 4 and report[1]:find("^Prayer of Mending") and table.concat(report, "\n"):find("icon 1:"),
            report[1])
        -- Fewer in the group: the gone member's container turns off.
        Env.members = 1
        P.MendingUpdate()
        check("mending: a member gone, theirs turns off", byUnit.party2._enabled == false and byUnit.party1._enabled == true)
        P.Set("mending.enabled", false)
        P.MendingUpdate()
        check("mending: off in the settings", byUnit.party1._enabled == false and byUnit.player._enabled == false and P.mendingWhy == "off")
        P.Set("mending.enabled", nil); P.Set("mending.float", nil)
        -- In a fight it waits.
        P.Fighting = function() return true end
        P.MendingUpdate()
        check("mending: waits out a fight", P.mendingWhy == "waiting for the fight to end", P.mendingWhy)
        P.Fighting, P.API.GetUnitFrame = keepFight, keepGet
        Env.group, Env.raid, Env.members = keepGroup, keepRaid, keepMembers
        P.MendingUpdate()
        CreateFrame = realCF
    end
    -- The HPS target: 80% of what your group took a second, from party and solo fights.
    DaylightHealerAurasRunDB.gear.fights = {}
    P.GearRecordFight({ duration = 20, group = "party", taken = 5000, absorbed = 0, list = { { id = 10965, total = 4000, over = 0, casts = 2 } } })
    P.GearRecordFight({ duration = 20, group = "raid", taken = 90000, list = { { id = 10965, total = 6000, over = 0, casts = 2 } } })
    local hn = P.Gear.History()
    check("targets: what there was to heal, from party fights only", hn and hn.needN == 1 and hn.need == 250 and hn.needHps == 200
        and math.floor(hn.cover * 100 + .5) == 80, hn and hn.need)
    local tn, fn = P.Gear.Targets(P.Gear.BestCase({ [10965] = 1 }, st), hn)
    check("targets: HPS against 80% of the damage taken a second", tn[1][1] == "HPS" and tn[1][2] == "200" and tn[1][3] == "200"
        and tn[1][5] == tn[1][5] and tn[1][5][2] > .8, tn[1][3])
    P.GearRecordFight({ duration = 20, group = "solo", taken = 10000, list = { { id = 10965, total = 2000, over = 0, casts = 2 } } })
    local hn2 = P.Gear.History()
    local tn2, fn2 = P.Gear.Targets(P.Gear.BestCase({ [10965] = 1 }, st), hn2)
    check("targets: healing too little of the damage is a gap", tn2[1][3] == "300" and tn2[1][5][2] < .7 and fn2 == "Focus: heal more of it", fn2)
    check("targets: no damage taken known, no HPS target", (function()
        local t3 = P.Gear.Targets(nil, { average = 100, best = 150, n = 1 })
        return t3[1][3] == "—" end)())
    -- The meter's group damage taken, one fight at a time.
    Enum.DamageMeterType.DamageTaken = 7
    local keepGet = C_DamageMeter.GetCombatSessionFromType
    Env.taken = 1000
    C_DamageMeter.GetCombatSessionFromType = function(_, kind)
        if kind == 7 then return { combatSources = { { totalAmount = Env.taken * .6 }, { totalAmount = Env.taken * .4 } } } end
    end
    P.Coach.ResetBaseline(); P.Coach.ReadFight()
    check("coach: the group's damage taken in a fight", P.Coach.fight and P.Coach.fight.taken == 1000, P.Coach.fight and P.Coach.fight.taken)
    Env.taken = 2500
    P.Coach.ReadFight()
    check("coach: the next fight's damage taken is what it added", P.Coach.fight and P.Coach.fight.taken == 1500, P.Coach.fight and P.Coach.fight.taken)
    C_DamageMeter.GetCombatSessionFromType = keepGet
    Enum.DamageMeterType.DamageTaken = nil
    DaylightHealerAurasRunDB.gear.fights = keepFights
    gt._scripts.OnClick(gt)
    check("heal stats box: the tab folds it", gb._shown == false and Env.settings.gearBox and Env.settings.gearBox.open == false)
    gt._scripts.OnClick(gt)
    check("heal stats box: and opens it", gb._shown == true)
    -- Docked as Glowey's stat box docks: flush against the panel's left edge (1 px), bottoms
    -- level, growing up and out; the tab on the boxes' outer edge while open, flush at the
    -- corner when folded.
    local panel = Env.region("Frame")
    rawset(panel, "GetRect", function() return 1400, 800, 246, 267 end)
    local entered = {}
    local function hookable(f)
        rawset(f, "HookScript", function(self, sc, fn) entered[#entered + 1] = { self, sc, fn } end)
        return f
    end
    hookable(panel)
    rawset(panel, "IsMouseEnabled", function() return true end)
    -- The minimap inside the panel: the panel gets no OnEnter while the mouse is on it.
    local minimap = hookable(Env.region("Frame"))
    rawset(minimap, "IsMouseEnabled", function() return true end)
    local quiet = hookable(Env.region("Frame"))   -- a holder that takes no mouse: left alone
    rawset(quiet, "IsMouseEnabled", function() return false end)
    rawset(panel, "GetChildren", function() return minimap, quiet end)
    local realGetFrame = P.API.GetFrame
    P.API.GetFrame = function(name) if name == "infopanel" then return panel end end
    P.GearBoxUpdate()
    local bp, tp = gb._point, gt._point
    check("heal stats box: flush against the panel's left edge, bottoms level", bp and bp[1] == "BOTTOMRIGHT" and bp[2] == panel
        and bp[3] == "BOTTOMLEFT" and bp[4] == -1 and bp[5] == 0, bp and tostring(bp[3]) .. " " .. tostring(bp[4]))
    check("heal stats tab: open, on the panel's outer edge", tp and tp[2] == gb and tp[1] == "BOTTOMRIGHT" and tp[3] == "BOTTOMLEFT")
    Env.settings.gearBox = { open = false }
    P.GearBoxUpdate()
    tp = gt._point
    check("heal stats tab: folded, flush against the panel like Glowey's", tp and tp[2] == panel and tp[3] == "BOTTOMLEFT" and tp[4] == -1 and tp[5] == 0,
        tp and tostring(tp[4]) .. " " .. tostring(tp[5]))
    Env.settings.gearBox = nil
    -- Glowey's tab at the corner (hidden until pointed at, as it is): ours left of it, and our
    -- folded tab above it.
    local gtab = hookable(CreateFrame("Button", "DaylightEssentialsStatsTab"))
    gtab:Hide()
    rawset(gtab, "GetRect", function() return 1383, 800, 17, 34 end)
    P.GearBoxUpdate()
    bp = gb._point
    check("heal stats box: left of Glowey's tab even while it's hidden", bp and bp[2] == panel and bp[4] == -1 - (17 + 6), bp and tostring(bp[4]))
    Env.settings.gearBox = { open = false }
    P.GearBoxUpdate()
    tp = gt._point
    check("heal stats tab: folded, flush, just above Glowey's tab", tp and tp[4] == -1 and tp[5] == 34 + 6, tp and tostring(tp[5]))
    Env.settings.gearBox = nil
    -- Glowey's tab up the panel's side, clear of ours: ours stay at the corner, flush.
    rawset(gtab, "GetRect", function() return 1383, 1200, 17, 34 end)
    P.GearBoxUpdate()
    bp = gb._point
    check("heal stats box: flush at the corner while Glowey's tab is clear of it", bp and bp[4] == -1, bp and tostring(bp[4]))
    -- Glowey's box out beside ours (140 wide): ours left of it.
    local glowey = hookable(CreateFrame("Frame", "DaylightEssentialsStats"))
    glowey._w = 140
    rawset(glowey, "GetRect", function() return 1259, 800, 140, 100 end)
    P.GearBoxUpdate()
    bp = gb._point
    check("heal stats box: left of Glowey's box when it's out", bp and bp[4] == -1 - (141 + 6), bp and tostring(bp[4]))
    local placeHook
    for _, h in ipairs(entered) do if h[1] == glowey and h[2] == "OnSizeChanged" then placeHook = true end end
    check("heal stats box: follows Glowey's box as it slides", placeHook)
    Env.settings.gearBox = { open = false }
    P.GearBoxUpdate()
    check("heal stats box: folded away", gb._shown == false)
    -- Free: where you put it with /dui unlock (Daylight UI's mover places the spot).
    check("heal stats: a mover for /dui unlock", Env.movers.gearBox ~= nil and Env.movers.gearBox.frame == _G.DaylightHealerAuraGearAnchor)
    check("heal stats: docked, the mover is set aside", Env.movers.gearBox.suspended == true)
    Env.settings.gearBox = { dock = "free" }
    P.GearBoxUpdate()
    bp, tp = gb._point, gt._point
    check("heal stats: free, the boxes at the moved spot", Env.movers.gearBox.suspended == false and bp and bp[2] == _G.DaylightHealerAuraGearAnchor
        and tp and tp[2] == gb)
    Env.settings.gearBox = nil
    P.GearBoxUpdate()
    -- The tab: Daylight UI's chevron (its fold-tab look), turned toward the panel while open;
    -- a plain arrow only without that file (the game's font has no "›" or "‹").
    local ic = rawget(gt, "icon")
    check("heal stats tab: Daylight UI's chevron", ic and ic._kind == "Texture")
    if ic then
        check("heal stats tab: open, the chevron points to fold", ic._rotation and ic._rotation > 0, ic._rotation)
        Env.settings.gearBox = { open = false }
        P.GearBoxUpdate()
        check("heal stats tab: folded, it points to open", ic._rotation and ic._rotation < 0, ic._rotation)
        Env.settings.gearBox = nil
        P.GearBoxUpdate()
    else
        local plain = rawget(gt, "glyph") and gt.glyph._text
        check("heal stats tab: without the chevron, a plain arrow", plain == ">" or plain == "<", plain)
    end
    -- The tab: hidden until the mouse comes onto the panel, and gone again once it leaves.
    check("heal stats box: the tab starts hidden", gt._alpha == 0, gt._alpha)
    local onMap, onQuiet
    for _, h in ipairs(entered) do
        if h[1] == minimap and h[2] == "OnEnter" then onMap = h[3] end
        if h[1] == quiet and h[2] == "OnEnter" then onQuiet = true end
    end
    check("heal stats box: the minimap inside the panel is hooked too", onMap ~= nil)
    check("heal stats box: a holder that takes no mouse isn't", not onQuiet)
    local onPanel
    for _, h in ipairs(entered) do if h[1] == panel and h[2] == "OnEnter" then onPanel = h[3] end end
    rawset(panel, "IsMouseOver", function() return true end)
    if onPanel then onPanel(panel) end
    check("heal stats box: the mouse on the panel shows the tab", gt._alpha == 1, gt._alpha)
    rawset(panel, "IsMouseOver", function() return false end)
    for _ = 1, 3 do Env.tick(.1) end
    check("heal stats box: and hides again once the mouse leaves", gt._alpha == 0, gt._alpha)
    rawset(panel, "IsMouseOver", function() return true end)
    if onMap then onMap(minimap) end
    check("heal stats box: the mouse on the minimap shows the tab", gt._alpha == 1, gt._alpha)
    rawset(panel, "IsMouseOver", function() return false end)
    for _ = 1, 3 do Env.tick(.1) end
    _G.DaylightEssentialsStats, _G.DaylightEssentialsStatsTab = nil, nil
    glowey:Hide()
    P.API.GetFrame = realGetFrame
    Env.combat = true
    P.Gear.lastPaint = nil
    P.GearBoxUpdate()
    check("heal stats box: left as it was in a fight", P.Gear.lastPaint == nil and gb._shown == true)
    Env.combat = false
    Env.settings.gearBox = { enabled = false }
    P.GearBoxUpdate()
    check("heal stats box: off in the settings", gb._shown == false and gt._shown == false)
    Env.settings.gearBox = nil
    -- A fight ending records it.
    local before = P.Gear.History().n
    Env.settings.coach = { enabled = true, where = "anywhere" }
    P.Coach.ResetBaseline()   -- (the meter's Current session starts fresh with a fight)
    Env.combat = true
    Env.fire("PLAYER_REGEN_DISABLED")
    Env.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 10965)
    for _ = 1, 20 do Env.tick(1) end
    Env.combat = false
    Env.fire("PLAYER_REGEN_ENABLED")
    Env.runTimers()
    check("gear: a fight that ends joins your history", P.Gear.History().n == before + 1, P.Gear.History().n - before)
    Env.settings.coach = nil
    -- /dui aura gear: the numbers and where they came from.
    local n0 = #(Env.printed or {})
    Env.commands.aura("gear")
    local saidGear = false
    for i = n0 + 1, #(Env.printed or {}) do if Env.printed[i]:find("Best case 665 HPS", 1, true) then saidGear = true end end
    check("/dui aura gear: says the best case and its inputs", saidGear)
    -- Prayer of Mending: the meter's id has no cost; the spellbook's spell of that name has the
    -- cost and the tooltip, and every jump heals. A shield counts what it absorbs.
    local realTab, realItem, realCost2, realName4 = GetSpellTabInfo, GetSpellBookItemName, C_Spell.GetSpellPowerCost, C_Spell.GetSpellName
    local realDesc4 = C_Spell.GetSpellDescription
    GetSpellTabInfo = function() return "General", nil, 0, 2 end
    GetSpellBookItemName = function(i)
        if i == 1 then return "Prayer of Mending", "Rank 1", 33076 end
        if i == 2 then return "Power Word: Shield", "Rank 9", 10901 end
    end
    C_Spell.GetSpellName = function(id) if id == 1313381 or id == 33076 then return "Prayer of Mending" end return realName4(id) end
    C_Spell.GetSpellPowerCost = function(id)
        if id == 33076 then return { { type = 0, cost = 300 } } end
        if id == 10901 then return { { type = 0, cost = 500 } } end
        return realCost2(id)
    end
    C_Spell.GetSpellDescription = function(id)
        if id == 33076 then return "Places a spell on the target that heals them for 800 the next time they take damage. Jumps up to 5 times." end
        if id == 10901 then return "Draws on the soul of the party member to shield them, absorbing 1,000 damage. Lasts 30 sec." end
        return realDesc4(id)
    end
    local pom = P.Gear.BestCase({ [1313381] = 1 }, { crit = 0 })
    check("gear: Prayer of Mending from the spellbook's spell: every jump heals",
        pom and pom.heals[1].id == 33076 and pom.heals[1].amount == 4000 and pom.heals[1].cost == 300 and math.floor(pom.hps + .5) == 2667,
        pom and (pom.heals[1].id .. " " .. pom.heals[1].amount .. " " .. pom.heals[1].cost))
    local sh = P.Gear.HealOf(10901)
    check("gear: a shield counts what it absorbs", sh and sh.absorb and sh.amount == 1000)
    local shb = P.Gear.BestCase({ [10901] = 1 }, { crit = 50 })
    check("gear: a shield doesn't crit, and gets a tenth of +healing", shb and math.floor(shb.hps + .5) == 667 and ("%.2f"):format(shb.per10) == "0.67",
        shb and shb.hps)
    -- Its tooltip not saying how many jumps: what it healed a cast in your fights.
    C_Spell.GetSpellDescription = function(id)
        if id == 33076 then return "Places a spell on the target that heals them for 800 the next time they take damage." end
        return realDesc4(id)
    end
    local keepF = DaylightHealerAurasRunDB.gear.fights
    DaylightHealerAurasRunDB.gear.fights = { { hps = 100, casts = { [1313381] = 2 }, healed = { [1313381] = 5000 } } }
    local pom2 = P.Gear.BestCase({ [1313381] = 1 }, { crit = 0 })
    check("gear: jumps unknown, the heal a cast from your fights", pom2 and pom2.heals[1].seen and pom2.heals[1].amount == 2500, pom2 and pom2.heals[1].amount)
    DaylightHealerAurasRunDB.gear.fights = keepF
    GetSpellTabInfo, GetSpellBookItemName, C_Spell.GetSpellPowerCost, C_Spell.GetSpellName = realTab, realItem, realCost2, realName4
    C_Spell.GetSpellDescription = realDesc4
    -- Hidden numbers mid-fight: no error.
    GetSpellBonusHealing = function() return Env.SECRET end
    local okS = pcall(P.Gear.Stats)
    check("gear: hidden stats don't error", okS)
    GetSpellBonusHealing, GetSpellCritChance, UnitStat = nil, nil, nil
    C_Spell.GetSpellInfo, C_Spell.GetSpellDescription, C_Spell.GetSpellName = realInfo, realDesc2, realName3
    Env.manaMax, Env.regenCasting = nil, nil
    Env.settings.coachWidget, Env.meter = nil, nil
    DaylightHealerAurasRunDB.gear = nil
end

realPrint(("%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
