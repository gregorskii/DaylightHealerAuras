local _, P = ...
if P.Plugin.off then return end

-- One center for the whole aura: the pieces sit to its sides, above and below it, at the distances
-- set in the options. /dui unlock moves the center, and everything with it; or the center lines up
-- with Daylight UI's proc alerts (Line up with), so both move together.

local api = P.API.For(P.ID)
-- First-time defaults: where a healer needs it (dungeons and raids), dimmed between pulls.
-- radius: the ring every piece sits on, around the character.
P.defaults.layout = { radius = 120, track = .15, labels = "inside", show = "instance", stack = "rings", round = 1, plateSize = 18,
    style = "plates", fade = "none", colors = "daylight", shape = "ring", side = "below", raidShape = "same", raidSide = "above", ringGap = 50,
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
P.defaults.offspec = { shield = true, threat = true, mana = true, tank = false, tank2 = false }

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
-- (Space between rings in the options.)
local function RingStep() return math.max(30, math.min(80, tonumber(P.Get("layout.ringGap")) or 50)) end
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

local PIECES = { "shield", "threat", "mana", "tank", "tank2" }

-- Where each piece goes: "left", "right", "above" or "below". The shield is always a column.
local function PositionOf(piece)
    if piece == "shield" then return P.Get("shield.side") == "left" and "left" or "right" end
    local key = piece == "threat" and "threat.side" or (piece .. ".position")
    local pos = P.Get(key)
    if pos == "left" or pos == "right" or pos == "above" or pos == "below" then return pos end
    return piece == "threat" and "left" or (piece == "tank" or piece == "tank2") and "above" or "below"
end
P.PositionOf = PositionOf

-- A piece's position and its place in that side's stack (1 = closest), among the pieces turned on.
function P.Slot(piece)
    local pos = PositionOf(piece)
    local here = {}
    for i, other in ipairs(PIECES) do
        if other == piece or (P.Get(other .. ".enabled") ~= false and PositionOf(other) == pos and P.PieceOn(other)) then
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
        if P.Get(other .. ".enabled") ~= false and PositionOf(other) == pos and P.PieceOn(other) then n = n + 1 end
    end
    return n >= 2
end

-- Each piece's label and where it sits, so a bundle's labels can line up in one row. A context is
-- the live aura, or the options preview with its own center and labels.
local LIVE = { center = center, labels = {} }
P.LIVE = LIVE
function P.RegisterLabel(piece, panel, ctx)
    (ctx or LIVE).labels[piece] = { label = panel.label, body = panel.body, panel = panel, piece = piece }
end

-- The size of the whole aura, for the /dui unlock handle and the options preview.
function P.Extent()
    local r = Radius() + 2 * RingStep() + 40
    return 2 * r, 2 * r
end

-- ---------------------------------------------------------------------------------------------
-- Layouts besides the ring (Layout > Shape): every piece that's on, in its Order, on one side.
--   * Half ring: side by side on one arc around you, each a slice of the same circle.
--   * Stack: straight bars, one per piece, the first closest to you, name and number at the ends.
-- ---------------------------------------------------------------------------------------------
P.SHAPE_VALUES = { ring = "Ring around you", half = "Half ring on one side", stack = "Stack of bars on one side" }
P.SHAPE_ORDER = { "ring", "half", "stack" }
P.SHAPE_SIDES = { below = "Below", above = "Above", left = "Left", right = "Right" }
P.SHAPE_SIDE_ORDER = { "below", "above", "left", "right" }
P.PIECE_NAMES = { shield = "Shield", threat = "Threat", mana = "Mana", tank = "Tank", tank2 = "Tank 2" }

-- In a raid, Layout > In raids can pick another shape and side (a half ring above,
-- say, leaving the space under you for raid frames). "same" follows the usual one.
P.RAID_SHAPE_VALUES = { same = "Same as Layout", ring = "Ring around you", half = "Half ring on one side",
    stack = "Stack of bars on one side" }
P.RAID_SHAPE_ORDER = { "same", "ring", "half", "stack" }
local function InRaid() return P.Bool(P.Read(IsInRaid)) == true end
local function RaidShape()
    local s = P.Get("layout.raidShape")
    if s == "ring" or s == "half" or s == "stack" then return s end
end
function P.ShapeKind()
    local s = InRaid() and RaidShape() or P.Get("layout.shape")
    return (s == "half" or s == "stack") and s or "ring"
end
local function ShapeSide()
    local s = (InRaid() and RaidShape()) and P.Get("layout.raidSide") or P.Get("layout.side")
    return P.SHAPE_SIDES[s] and s or "below"
end

-- A raid's second tank takes a place in the half ring or stack only while there is one.
function P.PieceOn(piece)
    if piece ~= "tank2" then return true end
    return P.Unlocked() or P.SecondTankUnit() ~= nil
end
local hadSecond
local rosterWatch = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_REGEN_DISABLED" }) do
    pcall(rosterWatch.RegisterEvent, rosterWatch, e)
end
local wasRaid
rosterWatch:SetScript("OnEvent", function()
    local has, raid = P.SecondTankUnit() ~= nil, InRaid()
    if has ~= hadSecond or raid ~= wasRaid then
        hadSecond, wasRaid = has, raid
        if P.RefreshAll then pcall(P.RefreshAll) end
    end
end)

-- The pieces that are on, in their Order (ties: shield, threat, mana, tank).
local function Ordered()
    local list = {}
    for i, piece in ipairs(P.PIECE_LIST or PIECES) do
        if P.Get(piece .. ".enabled") ~= false and (not P.PieceOn or P.PieceOn(piece)) then
            list[#list + 1] = { name = piece, order = P.Get(piece .. ".order") or i, i = i }
        end
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.i < b.i
    end)
    return list
end

local DIR = { below = -90, above = 90, left = 180, right = 0 }
-- Along the side: left to right below and above, bottom to top at the sides (the way they fill).
local SIGN = { below = 1, right = 1, above = -1, left = -1 }
local HALF_SLICE, HALF_GAP = 30, 4   -- degrees per piece (times its Length), and between them
-- The whole half ring stays within this many degrees, so its end slices never stand on end (and
-- the game's fill, which runs straight across, stays close to the plates).
local HALF_MOST = 140

-- Box the plates (and their rungs) and center them in the body; from/to bound the fill so it
-- moves one plate per share, as on the ring.
local function Finish(path, raw, rung, axisX)
    local n = #raw
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for _, p in ipairs(raw) do
        x0, x1 = math.min(x0, p.x), math.max(x1, p.x)
        y0, y1 = math.min(y0, p.y), math.max(y1, p.y)
    end
    local a0, a1 = axisX and x0 or y0, axisX and x1 or y1
    local step = n > 1 and (a1 - a0) / (n - 1) or path.slot
    local pad = rung / 2 + 4
    local cx, cy = (x0 + x1 + (axisX and step or 0)) / 2, (y0 + y1 + (axisX and 0 or step)) / 2
    path.cx, path.cy = cx, cy
    path.w = (x1 - x0) + (axisX and step or 0) + 2 * pad
    path.h = (y1 - y0) + (axisX and 0 or step) + 2 * pad
    path.from, path.to = a0 - (axisX and cx or cy), a1 + step - (axisX and cx or cy)
    path.points = {}
    for i, p in ipairs(raw) do path.points[i] = { x = p.x - cx, y = p.y - cy, r = p.r } end
    path.count = n
    return path
end

local function HalfPath(list, k, side, rung)
    local piece = list[k].name
    local widths, total = {}, -HALF_GAP
    for j, e in ipairs(list) do
        widths[j] = HALF_SLICE * math.max(.6, math.min(1.4, P.Get(e.name .. ".length") or 1))
        total = total + widths[j] + HALF_GAP
    end
    if total > HALF_MOST then
        local fit = (HALF_MOST - HALF_GAP * (#list - 1)) / (total - HALF_GAP * (#list - 1))
        total = HALF_MOST
        for j in ipairs(widths) do widths[j] = widths[j] * fit end
    end
    local before = 0
    for j = 1, k - 1 do before = before + widths[j] + HALF_GAP end
    local s, w = SIGN[side], widths[k]
    local start = DIR[side] - s * total / 2 + s * before
    local radius = math.max(40, Radius() + (P.Get(piece .. ".nudge") or 0))
    local arcLength = radius * math.rad(w)
    local n = P.PlateCount(arcLength)
    local raw = {}
    for i = 1, n do
        local a = math.rad(start + s * w * (i - .5) / n)
        raw[i] = { x = radius * math.cos(a), y = radius * math.sin(a), r = a }
    end
    local axisX = side == "below" or side == "above"
    local path = Finish({ axis = axisX and "x" or "y", slot = arcLength / n }, raw, rung, axisX)
    -- The number just outside the slice's middle, away from you: the circle's wider there, so
    -- neighbors' numbers don't crowd, and the line under it (the tank's name) points away too.
    local mid = math.rad(start + s * w / 2)
    local r = radius + rung / 2 + 12
    path.label = { x = r * math.cos(mid) - path.cx, y = r * math.sin(mid) - path.cy }
    path.subAbove = side == "above"
    return path
end

local function StackPath(list, k, side, rung)
    local piece = list[k].name
    local axisX = side == "below" or side == "above"
    -- Every bar the same length, and evenly spaced by the thickest, so the stack reads as one block.
    local length = Radius() * 1.3
    local thickest = rung
    for _, e in ipairs(list) do thickest = math.max(thickest, PlateSize(e.name)) end
    -- Side by side (left or right), the columns leave room for the names and numbers between them.
    local step = axisX and (thickest + 14) or math.max(thickest + 14, 50)
    local offset = math.max(30, Radius() * .55 + (P.Get(piece .. ".nudge") or 0)) + (k - 1) * step
    local n = P.PlateCount(length)
    local slot = length / n
    local bx = side == "left" and -offset or side == "right" and offset or 0
    local by = side == "below" and -offset or side == "above" and offset or 0
    local raw = {}
    for i = 1, n do
        local along = -length / 2 + (i - .5) * slot
        raw[i] = { x = bx + (axisX and along or 0), y = by + (axisX and 0 or along), r = axisX and math.pi / 2 or 0 }
    end
    local path = Finish({ axis = axisX and "x" or "y", slot = slot }, raw, rung, axisX)
    -- The number past the far end, the name before the near one.
    local ex, ey = bx - path.cx, by - path.cy
    if axisX then
        path.label = { x = ex + length / 2 + 8, y = ey, anchor = "LEFT" }
        path.name = { x = ex - length / 2 - 8, y = ey, anchor = "RIGHT" }
    else
        path.label = { x = ex, y = ey + length / 2 + 8, anchor = "BOTTOM" }
        path.name = { x = ex, y = ey - length / 2 - 8, anchor = "TOP" }
    end
    return path
end

-- The stack's names, one per holder.
local stackNames = setmetatable({}, { __mode = "k" })
local function StackName(holder, piece, path)
    local fs = stackNames[holder]
    if not path or not path.name then
        if fs then fs:Hide() end
        return
    end
    if not fs then
        fs = P.API.Text(holder, "small", "CENTER")
        fs:SetShadowColor(0, 0, 0, .9)
        fs:SetShadowOffset(1, -1)
        stackNames[holder] = fs
    end
    fs:ClearAllPoints()
    -- The body sits 6 px above its frame's middle (Panel.lua, ShieldPanel.lua).
    fs:SetPoint(path.name.anchor, holder, "CENTER", path.name.x, path.name.y + 6)
    fs:SetText(P.PIECE_NAMES[piece] or piece)
    fs:SetTextColor(.78, .74, .70)
    fs:SetShown(P.Labels() ~= "off")
end

-- Lay a panel out from P.Place's answer: the ring's column or arc, or the half ring's or stack's path.
function P.FitPanel(p, piece, position, bundled, length, bow, path)
    if path then
        p:UsePath(path, PlateSize(piece), P.Labels())
    else
        p:Arrange(P.Shape(position))
        p:Geometry(length, bow, P.PanelLabels(position), P.Rung(position, bundled, piece))
    end
end

-- Put a piece's holder in its spot around the center. Returns its position (for the panel's
-- shape), its rank in that side's stack, and whether that side is bundled.
function P.Place(holder, piece, ctx)
    ctx = ctx or LIVE
    local kind = P.ShapeKind()
    if kind ~= "ring" then
        local list, k = Ordered(), nil
        for j, e in ipairs(list) do if e.name == piece then k = j end end
        if not k then list[#list + 1] = { name = piece }; k = #list end
        local side = ShapeSide()
        local rung = PlateSize(piece)
        local path = (kind == "half" and HalfPath or StackPath)(list, k, side, rung)
        if ctx == LIVE then
            placed[piece] = holder
            holder:SetAlpha(P.Visible(piece) and 1 or 0)
        end
        local entry = ctx.labels[piece]
        if entry then entry.pos, entry.rank, entry.bundled, entry.path = nil, k, false, path end
        holder:ClearAllPoints()
        holder:SetPoint("CENTER", ctx.center, "CENTER", path.cx, path.cy - 6)
        StackName(holder, piece, kind == "stack" and path or nil)
        if ctx == LIVE then center:SetSize(P.Extent()) end
        return side, k, false, path.to - path.from, 0, path
    end
    StackName(holder, piece, nil)
    local entry0 = ctx.labels[piece]
    if entry0 then entry0.path = nil end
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
    local step = bundled and LaneStep() or RingStep()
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
-- An even number of plates covering px pixels, for a number's gap.
local function GapFor(px)
    return math.max(2, 2 * math.ceil(px / P.Style().spacing / 2))
end

local function Inside(entry)
    local panel, label = entry.panel, entry.label
    -- A tank with its name on: the name beside the number, on one line in a wider gap, so it
    -- never drops into a ring inside it (two tanks stacked above you).
    local named = panel.sub and (entry.piece == "tank" or entry.piece == "tank2") and P.Get("tank.name")
    local arc = entry.pos == "above" or entry.pos == "below"
    panel:SetGap((named and arc) and GapFor(100) or P.GapPlates())   -- the same room on every Style
    P.LabelSize(label, true, true)
    label:ClearAllPoints()
    if arc then
        -- The arc's middle plates sit half its curve off its body's middle.
        local flip = entry.pos == "above" and -1 or 1
        local bow = panel.arcBow or 22
        P.LabelTurn(label, 0)
        label:SetPoint("CENTER", entry.body, "CENTER", named and -22 or 0, -flip * bow / 2)
        if panel.sub then
            panel.sub:ClearAllPoints()
            if named then panel.sub:SetPoint("LEFT", label, "RIGHT", 5, 0)
            -- Any other second line (Drink) on the arc's outer side, away from a ring inside it.
            elseif flip < 0 then panel.sub:SetPoint("BOTTOM", label, "TOP", 0, 1)
            else panel.sub:SetPoint("TOP", label, "BOTTOM", 0, -1) end
        end
    else
        -- The tops of the letters face the character: a quarter turn clockwise on the left (the
        -- game turns clockwise for a positive angle), counterclockwise on the right. Turned text
        -- draws off its box's middle toward the letters' tops: measured in game, 4.5 px at an 11 px
        -- font, so it's taken back in proportion to the size. The game turns it about the bottom of
        -- its box, not the middle, so it also rises by the same amount on either side (seen in game:
        -- the number hugging the plates above its gap); that's taken back too.
        local dir = entry.pos == "left" and -1 or 1
        local bow = panel.colBow or panel.bow or 9
        local ok, _, size = pcall(label.GetFont, label)
        local shift = (ok and type(size) == "number" and size or 11) * 4.5 / 11
        label:SetPoint("CENTER", entry.body, "CENTER", dir * (bow / 2 + shift), -shift)
        P.LabelTurn(label, dir < 0 and math.pi / 2 or -math.pi / 2)
    end
end

function P.ArrangeLabels(ctx)
    ctx = ctx or LIVE
    local mode = P.Labels()
    for _, entry in pairs(ctx.labels) do
        if entry.path then
            -- The half ring and the stack place their own numbers (Panel:ArrangePath).
            entry.panel:SetGap(0)
            P.LabelSize(entry.label, mode == "inside", mode == "inside")
            P.LabelTurn(entry.label, 0)
            entry.label:SetAlpha(mode == "off" and 0 or 1)
        elseif mode == "inside" and entry.pos then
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
