local _, P = ...
if P.Plugin.off then return end

-- One center for the whole aura: the pieces sit to its sides, above and below it, at the distances
-- set in the options. /dui unlock moves the center, and everything with it; or the center lines up
-- with Daylight UI's proc alerts (Line up with), so both move together.

local api = P.API.For(P.ID)
-- First-time defaults: where a healer needs it (dungeons and raids), dimmed between pulls.
-- radius: the ring every piece sits on, around the character.
P.defaults.layout = { radius = 120, track = .15, labels = "inside", show = "instance", stack = "rings", round = 1, plateSize = 18,
    style = "plates", fade = "none", colors = "daylight",
    anchor = "own", laneGap = 22 }

local center = CreateFrame("Frame", "DaylightHealerAuraCenter", UIParent)
center:SetSize(300, 260)
P.Center = center
local okMover = pcall(api.RegisterMover, center, "aura", "Healer Auras", { "CENTER", UIParent, "CENTER", 0, -20 },
    { page = P.ID .. ".main", setting = "layout.radius" })
if not okMover then P.Say("couldn't give the aura a handle in /dui unlock.") end

-- Line up with Daylight UI's proc alerts: their spot is where the player put the middle of their
-- character, so the aura centers there too and its own handle steps aside.
function P.Anchor()
    local procs = P.Get("layout.anchor") == "procs" and P.Read(P.API.GetFrame, "procs")
    if procs then
        pcall(api.SuspendMover, "aura", true)
        center:ClearAllPoints()
        center:SetPoint("CENTER", procs, "CENTER", 0, 0)
    elseif P.anchoredToProcs then
        pcall(api.SuspendMover, "aura", false)
        pcall(api.ResetMover, "aura")
    end
    P.anchoredToProcs = procs and true or nil
end
api.On("UnlockChanged", function() pcall(P.Anchor) end)
-- A part of Daylight UI's test mode: the settings page's Test frame switch and /dui test show the
-- aura with sample amounts.
pcall(api.RegisterTestPart, P.TEST_PART, "Healer Auras")

-- One ring: how far every piece sits from the character.
local function Radius() return P.Get("layout.radius") or 120 end
-- Plate size: how long every rung is (see P.Rung).
local PLATE = { thin = 11, medium = 18, wide = 30 }
-- The plate size for everything (Layout), or a piece's own when it has Own plate size on.
local function Clamp(v) return math.max(8, math.min(36, tonumber(v) or 18)) end
local function PlateSize(piece)
    if piece and P.Get(piece .. ".plateOwn") then return Clamp(P.Get(piece .. ".plateSize")) end
    return Clamp(P.Get("layout.plateSize") or PLATE[P.Get("layout.plate")])
end

-- The ring. Every piece covers the same slice of a circle around the character (SPAN degrees,
-- times its Length): its length is that slice's chord and its curve the slice's sagitta, so a
-- bigger ring is the same circle, larger. Pieces stacked on a side sit on concentric circles, each
-- a step further out. Roundness flattens the curve toward a gentle bow.
local SPAN = 70
local function Round() return math.max(0, math.min(1, P.Get("layout.round") or 1)) end

local function Circle(radius, piece)
    local half = math.rad(math.min(160, SPAN * (P.Get(piece .. ".length") or 1))) / 2
    local length = 2 * radius * math.sin(half)
    local sag = radius * (1 - math.cos(half))
    local bow = sag * Round() + math.min(9, sag) * (1 - Round())
    return length, bow
end



-- The whole aura's opacity, lower out of a fight if "Out of a fight" is below 100%.
local function Fighting() return P.Fighting() end
-- When each piece shows (Show in the options): for the whole aura, or a piece's own choice.
local function InGroup()
    local ok, v = pcall(IsInGroup)
    return ok and not P.IsSecret(v) and v == true
end
local function InInstance()
    local ok, inside, kind = pcall(IsInInstance)
    return ok and not P.IsSecret(inside) and inside == true and (kind == "party" or kind == "raid")
end
P.InInstance = InInstance

local RULES = {
    always = function() return true end,
    combat = Fighting,
    group = InGroup,
    instance = InInstance,
    instanceCombat = function() return InInstance() and Fighting() end,
    never = function() return false end,
}
P.SHOW_VALUES = { always = "Always", combat = "In a fight", group = "In a group", instance = "In dungeons and raids",
    instanceCombat = "In dungeons and raids, in a fight", never = "Never" }
P.SHOW_ORDER = { "always", "combat", "group", "instance", "instanceCombat", "never" }

-- When you're not healing (a damage or tank build, or a class that doesn't heal), each piece shows
-- or not by its own choice: threat, mana and the shield yes, the tank no, to start.
P.defaults.offspec = { shield = true, threat = true, mana = true, tank = false }

-- Drinking with Mana > Show while drinking on: the mana bar shows whatever else says.
local function DrinkShows(piece)
    return piece == "mana" and P.Get("mana.drinking") and P.Drinking()
end

function P.Visible(piece)
    if P.Unlocked() or DrinkShows(piece) then return true end
    if piece and not P.Healing() and not P.Get("offspec." .. piece) then return false end
    local rule = piece and P.Get(piece .. ".show")
    if rule == nil or rule == "inherit" or not RULES[rule] then rule = P.Get("layout.show") end
    return (RULES[rule] or RULES.always)()
end

-- Pieces placed so far, so their visibility can follow the fight, the group and the zone.
local placed = {}

-- Opacity & fade: Daylight UI's own fade (the same choices as its frames: always, out of combat, in
-- combat, until mouseover; how far, the delay). Drinking with the mana bar showing for it, /dui
-- unlock and the Test frame bring it back. With an older Daylight UI the plugin fades it itself.
P.defaults.fade = { mode = "ooc", alpha = .5, opacity = 1, mouseover = false, delay = 2 }
P.FADE_MODES = { never = "Always", ooc = "Fade out of combat", combat = "Fade in combat", always = "Fade until mouseover" }
P.FADE_MODE_ORDER = { "never", "ooc", "combat", "always" }
local function Wake() return P.Unlocked() or DrinkShows("mana") end
local okFade, fadeOn = pcall(api.RegisterFade, { key = "aura", frames = function() return { center } end,
    scope = P.ID, path = "fade", page = P.ID .. ".main", float = false, wake = function() return Wake() == true end })
P.DaylightFade = okFade and fadeOn == true

function P.ApplyAlpha()
    if not P.DaylightFade then
        local opacity = P.Get("fade.opacity") or 1
        local mode = P.Get("fade.mode") or "ooc"
        local faded = math.min(opacity, P.Get("fade.alpha") or .5)
        local fighting = Fighting()
        local away = (mode == "ooc" and not fighting) or (mode == "combat" and fighting) or mode == "always"
        center:SetAlpha((away and not Wake()) and faded or opacity)
    end
    -- A hidden piece goes see-through rather than hidden, so it keeps tracking (a shield cast
    -- before the fight, the five-second rule) and shows the moment it should.
    for piece, holder in pairs(placed) do
        if P.Visible(piece) then
            holder:SetAlpha(1)
        else
            -- Low mana out of a fight shows the mana bar anyway (see Mana.lua), maybe by a hidden amount.
            local low
            if piece == "mana" and P.Mana and P.Mana.LowAlpha then low = P.Mana.LowAlpha() end
            if low == nil or not pcall(holder.SetAlpha, holder, low) then holder:SetAlpha(0) end
        end
    end
end
local fade = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD",
    "GROUP_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA", "PLAYER_ROLES_ASSIGNED", "PLAYER_TALENT_UPDATE",
    "CHARACTER_POINTS_CHANGED" }) do
    pcall(fade.RegisterEvent, fade, e)
end
fade:SetScript("OnEvent", function() P.ApplyAlpha() end)
api.On("UnlockChanged", function() P.ApplyAlpha() end)

-- Pieces on the same side stack outward from the character, Order 1 closest: columns this many
-- pixels apart, arcs this many.
local COLUMN_STEP = 40
-- Bundled (Stacking: Bundle), the lanes sit this close: one shape. Lane spacing in the options
-- spreads them; arcs keep their own, tighter step.
local function LaneStep() return math.max(12, math.min(40, P.Get("layout.laneGap") or 22)) end

-- Plate size: how long every rung is, on columns and arcs alike. In a bundle a lane's rungs are kept
-- clear of the next lane's.
function P.Rung(pos, bundled, piece)
    local size = PlateSize(piece)
    if not bundled then return size end
    return math.min(size, LaneStep() - 4)
end

local PIECES = { "shield", "threat", "mana", "tank" }

-- Where each piece goes: "left", "right", "above" or "below". The shield is always a column.
local function PositionOf(piece)
    if piece == "shield" then return P.Get("shield.side") == "left" and "left" or "right" end
    local key = piece == "threat" and "threat.side" or (piece .. ".position")
    local pos = P.Get(key)
    if pos == "left" or pos == "right" or pos == "above" or pos == "below" then return pos end
    return piece == "threat" and "left" or piece == "tank" and "above" or "below"
end
P.PositionOf = PositionOf

-- A piece's position and its place in that side's stack (1 = closest), among the pieces turned on.
function P.Slot(piece)
    local pos = PositionOf(piece)
    local here = {}
    for i, other in ipairs(PIECES) do
        if other == piece or (P.Get(other .. ".enabled") ~= false and PositionOf(other) == pos) then
            here[#here + 1] = { name = other, order = P.Get(other .. ".order") or i, i = i }
        end
    end
    table.sort(here, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.i < b.i
    end)
    for rank, entry in ipairs(here) do
        if entry.name == piece then return pos, rank end
    end
    return pos, 1
end

-- Bundle: the pieces sharing a side become one shape, when the setting says so and there are two
-- or more of them there.
function P.Bundled(pos)
    if P.Get("layout.stack") ~= "bundle" then return false end
    local n = 0
    for _, other in ipairs(PIECES) do
        if P.Get(other .. ".enabled") ~= false and PositionOf(other) == pos then n = n + 1 end
    end
    return n >= 2
end

-- Each piece's label and where it sits, so a bundle's labels can line up in one row. A context is
-- the live aura, or the options preview with its own center and labels.
local LIVE = { center = center, labels = {} }
P.LIVE = LIVE
function P.RegisterLabel(piece, panel, ctx)
    (ctx or LIVE).labels[piece] = { label = panel.label, body = panel.body, panel = panel }
end

-- The size of the whole aura, for the /dui unlock handle and the options preview.
function P.Extent()
    local r = Radius() + 2 * COLUMN_STEP + 40
    return 2 * r, 2 * r
end

-- Put a piece's holder in its spot around the center. Returns its position (for the panel's
-- shape), its rank in that side's stack, and whether that side is bundled.
function P.Place(holder, piece, ctx)
    ctx = ctx or LIVE
    local pos, rank = P.Slot(piece)
    if ctx == LIVE then
        placed[piece] = holder
        holder:SetAlpha(P.Visible(piece) and 1 or 0)
    end
    holder:ClearAllPoints()
    local bundled = P.Bundled(pos)
    local entry = ctx.labels[piece]
    if entry then entry.pos, entry.rank, entry.bundled = pos, rank, bundled end
    -- Its circle: the ring, a step further out per piece before it on this side, and its own
    -- Distance from center. The body's middle sits half its curve inside that circle, so its middle
    -- plates touch the circle and its ends curve in along it.
    local step = bundled and LaneStep() or COLUMN_STEP
    local radius = math.max(40, Radius() + (rank - 1) * step + (P.Get(piece .. ".nudge") or 0))
    local length, bow = Circle(radius, piece)
    local d = radius - bow / 2
    if pos == "below" or pos == "above" then
        holder:SetPoint("CENTER", ctx.center, "CENTER", 0, pos == "below" and -d or d)
    else
        holder:SetPoint("CENTER", ctx.center, "CENTER", pos == "left" and -d or d, 0)
    end
    if ctx == LIVE then center:SetSize(P.Extent()) end
    return pos, rank, bundled, length, bow
end

-- The numbers (Labels), one style for every piece:
--   * In the piece (the default): small and outlined, in a gap left at the piece's middle. On a
--     column it runs along the lane, the letters' tops toward the character; on an arc it reads
--     as usual, centered on the arc.
--   * At the end: past the piece's outer end, at its full size. A bundle shows only its most urgent
--     number there (threat in its warning or danger color, a tank under half health, your shield
--     while it's up, else your mana), so nothing overlaps.
--   * Off.
local function Bundles(ctx)
    local out = {}
    for _, pos in ipairs({ "left", "right", "above", "below" }) do
        local row = {}
        for piece, entry in pairs(ctx.labels) do
            entry.piece = piece
            if entry.bundled and entry.pos == pos and P.Get(piece .. ".enabled") ~= false then row[#row + 1] = entry end
        end
        -- Left to right on screen: on the left side the outermost lane comes first.
        table.sort(row, function(a, b)
            if pos == "left" then return a.rank > b.rank end
            return a.rank < b.rank
        end)
        if #row >= 2 then out[#out + 1] = row end
    end
    return out
end

local function Middle(row)
    local n = #row
    local a, b = math.floor((n + 1) / 2), math.floor(n / 2) + 1
    return row[a].body, a == b and 0 or LaneStep() / 2   -- the next lane is to the right on screen
end

-- A number in the middle of its piece, in a gap.
local function Inside(entry)
    local panel, label = entry.panel, entry.label
    panel:SetGap(P.GapPlates())   -- the same room on every Style
    P.LabelSize(label, true, true)
    label:ClearAllPoints()
    if entry.pos == "above" or entry.pos == "below" then
        -- The arc's middle plates sit half its curve off its body's middle.
        local flip = entry.pos == "above" and -1 or 1
        local bow = panel.arcBow or 22
        P.LabelTurn(label, 0)
        label:SetPoint("CENTER", entry.body, "CENTER", 0, -flip * bow / 2)
    else
        -- The tops of the letters face the character: a quarter turn clockwise on the left (the
        -- game turns clockwise for a positive angle), counterclockwise on the right. Turned text
        -- draws off its box's middle toward the letters' tops: measured in game, 4.5 px at an 11 px
        -- font, so it's taken back in proportion to the size.
        local dir = entry.pos == "left" and -1 or 1
        local bow = panel.colBow or panel.bow or 9
        local ok, _, size = pcall(label.GetFont, label)
        local shift = (ok and type(size) == "number" and size or 11) * 4.5 / 11
        label:SetPoint("CENTER", entry.body, "CENTER", dir * (bow / 2 + shift), 0)
        P.LabelTurn(label, dir < 0 and math.pi / 2 or -math.pi / 2)
    end
end

function P.ArrangeLabels(ctx)
    ctx = ctx or LIVE
    local mode = P.Labels()
    for _, entry in pairs(ctx.labels) do
        if mode == "inside" and entry.pos then
            Inside(entry)
        else
            entry.panel:SetGap(0)
            P.LabelSize(entry.label, false)
            P.LabelTurn(entry.label, 0)
        end
    end
    if mode ~= "end" then return end
    -- At the end, a bundle's numbers share one spot past its middle; P.UpdateLegend shows one.
    for _, row in ipairs(Bundles(ctx)) do
        local body, nudge = Middle(row)
        local above = row[1].pos == "above"
        for _, entry in ipairs(row) do
            entry.label:ClearAllPoints()
            if above then entry.label:SetPoint("BOTTOM", body, "TOP", nudge, 2)
            else entry.label:SetPoint("TOP", body, "BOTTOM", nudge, -2) end
        end
    end
end

-- How much a piece's number matters right now, for a bundle's one number.
local function Urgency(piece, panel)
    if piece == "threat" then
        return panel.state == "danger" and 100 or panel.state == "warn" and 90 or 10
    elseif piece == "tank" then
        return panel.state == "red" and 95 or panel.state == "dead" and 85 or panel.state == "orange" and 80 or 20
    elseif piece == "shield" then
        return (panel.mode and (panel.count or 0) > 0) and 50 or 0
    end
    return 40   -- mana
end

-- The legend's own see-through switch, kept apart from a label's alpha (Labels off, the shield's
-- amount off), so either can hide a number without the other bringing it back.
local function LegendShow(label, on)
    if label.legendOff == not on then return end
    label.legendOff = not on
    if on then label:SetAlpha(label.ownAlpha or 1) else label.ownAlpha = label:GetAlpha(); label:SetAlpha(0) end
end

-- At the end: in each bundle, show only the number that matters now.
function P.UpdateLegend(ctx)
    ctx = ctx or LIVE
    local chosen = {}
    if P.Labels() == "end" then
        for _, row in ipairs(Bundles(ctx)) do
            local best, score
            for _, entry in ipairs(row) do
                chosen[entry] = false
                local label = entry.label
                local visible = label:IsShown() and (label.legendOff and (label.ownAlpha or 1) or label:GetAlpha()) > 0
                local s = Urgency(entry.piece, entry.panel)
                if visible and (not score or s > score) then best, score = entry, s end
            end
            if best then chosen[best] = true end
        end
    end
    for _, entry in pairs(ctx.labels) do LegendShow(entry.label, chosen[entry] ~= false) end
end

-- Things change mid-fight (a shield breaks, threat climbs): check the most urgent number often.
local legendTick = 0
CreateFrame("Frame"):SetScript("OnUpdate", function(_, dt)
    legendTick = legendTick + dt
    if legendTick < .25 then return end
    legendTick = 0
    if P.Get("layout.stack") == "bundle" and P.Labels() == "end" then P.UpdateLegend(LIVE) end
end)

-- "inside" (the default), "end" or "off". Older saves said "bottom" or "top": both mean the end.
function P.Labels()
    local v = P.Get("layout.labels")
    if v == "off" then return "off" end
    if v == "bottom" or v == "top" or v == "end" then return "end" end
    return "inside"
end

-- What a panel's own label anchor should be (Panel.lua): past its outer end, or hidden. Inside, the
-- numbers are placed by P.ArrangeLabels.
function P.PanelLabels(pos)
    local mode = P.Labels()
    if mode == "off" then return "off" end
    return pos == "above" and "top" or "bottom"
end

-- The panel shape for a position (Panel.lua's sides).
function P.Shape(pos)
    if pos == "above" then return "top" elseif pos == "below" then return "bottom" end
    return pos
end
