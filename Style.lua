local _, P = ...
if P.Plugin.off then return end

-- How the ring's plates look (Layout > Style) and how they fade (Layout > Fade). Every piece reads
-- these: Panel.lua (threat, mana, tank) and ShieldPanel.lua (the shield).
--
-- spacing: pixels per plate along the piece (so a longer piece gets more plates, not wider gaps).
-- thick:   a plate's thickness as a share of that spacing (over 1 overlaps them into one bar).
-- rung:    its length as a share of Plate size; dot: a round plate this share of Plate size.
-- art:     its texture; empty: the empty plates' texture when it isn't the same.
-- glow:    the glow's strength against Plates', glowSize its spread; pale: whiter centers;
--          rim: the colored edge's extra size and strength (none on the flat styles).
P.MAX_PLATES = 80

local ART = {
    plate = { file = "plate.png", w = 128 / 124, h = 32 / 10 },
    square = { file = "square.png", w = 1, h = 1 },
    dot = { file = "dot.png", w = 1, h = 1 },
    outlineSquare = { file = "outline-square.png", w = 1, h = 1 },
    outlinePlate = { file = "outline-plate.png", w = 1, h = 1 },
    segment = { file = "segment.png", w = 1, h = 1 },
    outlineSegment = { file = "outline-segment.png", w = 1, h = 1 },
}
-- Glows, sized against the plate: the bar glow (Plates), a round halo (Pips) and a soft one that
-- hugs a thin plate (Neon, Hairline).
local GLOW = {
    bar = { file = "glow.png", w = 128 / 96, h = 64 / 12 },
    dot = { file = "glow-dot.png", w = 2.6, h = 2.6 },
    soft = { file = "glow-soft.png", w = 2, h = 4 },
}

-- Each one reads differently at a glance: shape (rung, bar, dot, segment), thickness, and light.
local FLAT = { grow = 0, alpha = 0 }
local STYLES = {
    -- Short glowing rungs with gaps (from HALO).
    plates   = { spacing = 9,  thick = .5,   rung = 1,   art = "plate",  glow = 1,   cap = 6 },
    -- One solid band as wide as Plate size, no gaps, no glow: a plain bar bent round.
    ribbon   = { spacing = 6,  thick = 1.15, rung = 1,   art = "square", glow = 0,   rim = FLAT },
    -- Big round dots, well apart.
    pips     = { spacing = 15, dot = .7,     art = "dot", glow = 1.4, glowArt = "dot", rim = FLAT },
    -- A thin glowing line, a fifth of Plate size.
    hairline = { spacing = 4,  thick = 1.15, rung = .18, min = 2, art = "square", glow = 2.2, glowArt = "soft", rim = FLAT },
    -- Thin white-hot rungs in a wide halo of their color; empty plates as outlines.
    neon     = { spacing = 10, thick = .3,   rung = 1,   art = "plate",  glow = 4, glowArt = "soft", glowSize = 1.4, pale = true,
                 rim = { grow = 2, alpha = 1 }, empty = "outlinePlate" },
    -- Flat chunky segments with rounded corners, almost touching; empty ones as outlines.
    blocks   = { spacing = 16, thick = .82,  rung = 1,   art = "segment", glow = 0,  rim = FLAT, empty = "outlineSegment" },
}
for id, s in pairs(STYLES) do s.id = id end

P.STYLE_VALUES = { plates = "Plates", ribbon = "Ribbon", pips = "Pips", hairline = "Hairline", neon = "Neon", blocks = "Blocks" }
P.STYLE_ORDER = { "plates", "ribbon", "pips", "hairline", "neon", "blocks" }
P.FADE_VALUES = { none = "None", tail = "Tail", ends = "Soft ends", both = "Tail and soft ends" }
P.FADE_ORDER = { "none", "tail", "ends", "both" }

function P.Style()
    return STYLES[P.Get("layout.style")] or STYLES.plates
end

function P.StyleArt(style)
    local art = ART[style.art] or ART.plate
    return art, ART[style.empty] or art, GLOW[style.glowArt] or GLOW.bar
end

-- A key that changes whenever the plates must be laid out again.
function P.StyleKey()
    return P.Style().id .. ":" .. (P.Get("layout.fade") or "none")
end

-- How many plates a piece this long gets: an even count (so a number's gap sits centered).
function P.PlateCount(length, style)
    style = style or P.Style()
    return math.max(8, math.min(P.MAX_PLATES, 2 * math.floor(length / style.spacing / 2 + .5)))
end

-- The gap at a piece's middle for its number (Numbers: In the piece): the same room on every style.
function P.GapPlates()
    return math.max(2, 2 * math.ceil(36 / P.Style().spacing / 2))
end

-- A plate's size from its slot along the piece and Plate size: its length across the piece (rung)
-- and its thickness along it.
function P.PlateSize(slot, rung, style)
    style = style or P.Style()
    if style.dot then
        local side = math.min(rung * style.dot, slot * .85)
        return side, side
    end
    local thick = slot * style.thick
    if style.cap then thick = math.min(thick, style.cap) end
    return math.max(style.min or 0, rung * (style.rung or 1)), thick
end

local function Fade() return P.Get("layout.fade") or "none" end

-- Soft ends: plate i of n fades toward each tip of its piece, the way Daylight UI's bars feather off.
function P.EndFade(i, n)
    local mode = Fade()
    if mode ~= "ends" and mode ~= "both" then return 1 end
    local t = (i - .5) / n
    return math.max(.25, math.min(1, math.min(t, 1 - t) / .18))
end

-- Tail: the lit plates brighten toward where the fill ends (plate i of count lit). Only for amounts
-- the plugin can read: a hidden one (mana, the tank's health in dungeons) has no known end.
function P.TailFade(i, count)
    local mode = Fade()
    if (mode ~= "tail" and mode ~= "both") or not count or count < 1 then return 1 end
    return .3 + .7 * math.min(1, i / count)
end

-- Neon's whiter centers: a palette's core mixed toward white.
function P.PaleCore(c, style)
    if not (style or P.Style()).pale then return c end
    return { c[1] + (1 - c[1]) * .5, c[2] + (1 - c[2]) * .5, c[3] + (1 - c[3]) * .5 }
end

-- ---------------------------------------------------------------------------------------------
-- Color themes (Look > Colors): the colors every piece's levels take. good, warn and bad are the
-- tank's health and your threat (safe, close, pulled); mana is the mana bar (shading to warn and
-- bad when you're low); shield and weak are the shield, and with Weakened Soul on you; stun is the
-- tank arc while the tank is stunned. A name is one of Healer Auras' own palettes (Panel.lua),
-- else a color the palette is made from.
-- ---------------------------------------------------------------------------------------------
local THEMES = {
    daylight = { good = "green", warn = "orange", bad = "red", mana = "blue", shield = "white", weak = "yellow",
                 stun = { .72, .35, 1 } },
    classic = { good = "green", warn = "orange", bad = "red", mana = "blue", shield = "white", weak = "yellow",
                stun = { .72, .35, 1 } },
    colorblind = { good = { .30, .60, 1 }, warn = { 1, .80, .10 }, bad = { .95, .25, .85 }, mana = { .25, .85, .85 },
                   shield = "white", weak = { 1, .80, .10 }, stun = { .60, .40, 1 } },
    ember = { good = { 1, .78, .25 }, warn = { 1, .45, .10 }, bad = { .85, .10, .15 }, mana = { .62, .40, 1 },
              shield = { 1, .93, .80 }, weak = { 1, .55, .20 }, stun = { .85, .50, 1 } },
    frost = { good = { .35, .90, .95 }, warn = { .75, .60, 1 }, bad = { 1, .35, .55 }, mana = { .25, .45, 1 },
              shield = { .85, .95, 1 }, weak = { .55, .80, 1 }, stun = { .80, .55, 1 } },
    quiet = { good = { .85, .85, .85 }, warn = { 1, .85, .55 }, bad = { 1, .30, .25 }, mana = { .60, .70, .85 },
              shield = { .95, .95, .95 }, weak = { .70, .70, .70 }, stun = { .75, .60, .95 } },
}
P.THEME_VALUES = { daylight = "Daylight UI's colors", classic = "Classic: green, orange, red", colorblind = "Colorblind: blue, gold, magenta",
    ember = "Ember: gold, orange, crimson", frost = "Frost: ice, lavender, rose", quiet = "Quiet: greys, red only for danger" }
P.THEME_ORDER = { "daylight", "classic", "colorblind", "ember", "frost", "quiet" }

local function ThemeId()
    local id = P.Get("layout.colors")
    return THEMES[id] and id or "daylight"
end
P.ThemeKey = ThemeId

-- Daylight UI's own colors where it has them: its good, warning and bad, and Unit Frames' mana.
local function DaylightColor(role)
    if role == "good" or role == "warn" or role == "bad" then
        local ok, ink = pcall(P.API.Colors)
        local c = ok and type(ink) == "table" and ink[role == "good" and "GOOD" or role == "warn" and "WARN" or "BAD"]
        if type(c) == "table" and type(c[1]) == "number" then return c end
    elseif role == "mana" then
        local ok, c = pcall(DaylightUI.Get, DaylightUI, "UnitFrames", "colors.mana")
        if ok and type(c) == "table" and type(c[1]) == "number" then return c end
    end
end

-- The palette (core, rim, glow) for a role in the chosen theme.
function P.ThemeColor(role)
    local id = ThemeId()
    local pick = id == "daylight" and DaylightColor(role) or THEMES[id][role] or THEMES.classic[role] or "white"
    if type(pick) == "string" then return P.Panel.COLORS[pick] or P.Panel.COLORS.white end
    return P.Panel.FromColor(pick[1], pick[2], pick[3])
end
