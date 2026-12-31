local _, P = ...
if P.Plugin.off then return end

-- Cleanse grid: a small square for each person in your group or raid. Left-click or right-click a
-- square to cast your cleanses on that person (a priest's Dispel Magic and Abolish Disease). A
-- square sits dim in the person's class color, and lights up with the debuff's icon and a border
-- in its color (blue magic, brown disease...) when they have something you can remove.
--
-- A bar of filters picks who shows: in a raid everyone, your group, the tanks, the healers, or any
-- mix of groups 1 to 8; in a party everyone, the tank or the healers. The bar works in a fight too.
--
-- How it's allowed to work in a fight:
--   * the squares are the game's secure cast buttons: who each one casts on is set between
--     fights, and stays put during one;
--   * the game hides debuff details from add-ons in a fight, so the lighting is the game's own
--     aura display (an AuraContainer), told only which debuff types to show; nothing here reads
--     a debuff;
--   * the filters and the layout run as secure snippets (the game's restricted Lua), the only
--     code that may show, hide and move secure buttons in a fight.
-- Someone joining, leaving or swapping groups mid-fight shows up once the fight ends.

P.defaults.cleanse = {
    enabled = true,
    solo = true,          -- your own square when not in a group
    size = 20,            -- each square, px
    gap = 3,              -- between squares, px
    perLine = 5,          -- squares per row (or per column)
    fill = "rows",        -- "rows": along a row first; "columns": down a column first
    growX = "right",      -- "right" | "left"
    growY = "down",       -- "down" | "up"
    groupBreak = true,    -- each raid group starts a new row (or column)
    groupGap = 6,         -- extra space between groups, px
    classColors = true,   -- the dim square in the person's class color
    idleOpacity = .35,    -- how strong the dim square is
    filters = true,       -- the filter bar in raids
}
P.defaults.offspec.cleanse = false

local api = P.API.For(P.ID)
local Read, Bool = P.Read, P.Bool
local MAX = 40

-- Each class's cleanses: the left-click spell and the right-click one, each the first of its
-- options you know (the stronger version first), and the debuff types it removes.
P.CLEANSE_SPELLS = {
    PRIEST = { { { 527, 988 }, { "Magic" } }, { { 552 }, { "Disease" }, { 528 } } },
    PALADIN = { { { 4987 }, { "Magic", "Poison", "Disease" }, { 1152 }, { "Poison", "Disease" } } },
    DRUID = { { { 2782 }, { "Curse" } }, { { 2893 }, { "Poison" }, { 8946 } } },
    SHAMAN = { { { 526 }, { "Poison" } }, { { 2870 }, { "Disease" } } },
    MAGE = { { { 475 }, { "Curse" } } },
}

local function Known(id)
    for _, fn in ipairs({ _G.IsPlayerSpell, _G.IsSpellKnown }) do
        if type(fn) == "function" and Bool(Read(fn, id)) then return true end
    end
    return false
end
local function SpellName(id)
    local name = C_Spell and C_Spell.GetSpellName and Read(C_Spell.GetSpellName, id)
    if type(name) ~= "string" and type(GetSpellInfo) == "function" then name = Read(GetSpellInfo, id) end
    if type(name) == "string" and not P.IsSecret(name) then return name end
end
local function First(ids)
    for _, id in ipairs(ids or {}) do
        if Known(id) then return id end
    end
end

-- What your clicks cast now: { [1] = { name, kinds }, [2] = ... }, and every debuff type you can
-- remove. Casting by name casts the best rank you know.
function P.CleansePlan(class)
    local out, kinds = {}, {}
    for button, entry in ipairs(P.CLEANSE_SPELLS[class or P.CLASS] or {}) do
        local id, types = First(entry[1]), entry[2]
        if not id and entry[3] then id, types = First(entry[3]), entry[4] or entry[2] end
        local name = id and SpellName(id)
        if name then
            out[button] = { name = name, id = id, kinds = types }
            for _, k in ipairs(types) do kinds[k] = button end
        end
    end
    return out, kinds
end

-- Debuff colors: the game's own, else these.
local KIND_COLORS = { Magic = { .2, .6, 1 }, Curse = { .6, 0, 1 }, Disease = { .6, .4, 0 }, Poison = { 0, .6, 0 } }
local function KindColor(kind)
    local c = _G.DebuffTypeColor and _G.DebuffTypeColor[kind]
    if type(c) == "table" and type(c.r) == "number" then return { c.r, c.g, c.b } end
    return KIND_COLORS[kind]
end
P.CleanseKindColor = KindColor

-- Who goes in which square, in the order Daylight UI's party or raid frames use (Unit Frames >
-- Party / Raid > Sort frames by): by group, group then role, role (tank, healer, damage), class,
-- or name; within those, roster order, as its frames do. Each entry: { unit, group, tank }.
-- mine: your raid group. grouped: whether the order keeps raid groups together (so a new row per
-- group makes sense).
local ROLE_RANK = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local CLASS_RANK = {}
for i, c in ipairs({ "WARRIOR", "PALADIN", "DEATHKNIGHT", "DRUID", "MONK", "DEMONHUNTER", "EVOKER", "SHAMAN",
    "ROGUE", "HUNTER", "MAGE", "WARLOCK", "PRIEST" }) do CLASS_RANK[c] = i end

function P.CleanseSortBy(raid)
    local ok, v = pcall(DaylightUI.Get, DaylightUI, "UnitFrames", raid and "raid.sortBy" or "party.sortBy")
    v = ok and type(v) == "string" and v or nil
    if v == "grouprole" and not raid then v = "role" end
    if v == "group" or v == "grouprole" or v == "role" or v == "class" or v == "name" then return v end
    return raid and "group" or "role"   -- Daylight UI's own defaults
end

function P.CleanseRoster()
    local list, mine = {}, 1
    local raid = Bool(Read(IsInRaid))
    local tank1, tank2 = P.TankUnit(), P.SecondTankUnit()
    local function isTank(unit)
        for _, t in ipairs({ tank1, tank2 }) do
            if t and (t == unit or Bool(Read(UnitIsUnit, t, unit))) then return true end
        end
        return false
    end
    local function add(unit, group, index)
        local ok, _, token = pcall(UnitClass, unit)
        local name = Read(UnitName, unit)
        local role = P.Role(unit)
        -- A healer: the healer role, or you while you heal (groups often set no roles).
        local healer = role == "HEALER" or (unit == "player" or Bool(Read(UnitIsUnit, unit, "player"))) and P.Healing() or false
        list[#list + 1] = { unit = unit, group = group, tank = isTank(unit), healer = healer and true or false, index = index,
            role = ROLE_RANK[role or ""] or 4,
            class = ok and type(token) == "string" and not P.IsSecret(token) and CLASS_RANK[token] or 99,
            name = type(name) == "string" and not P.IsSecret(name) and name or "" }
    end
    if raid then
        local n = P.Number(Read(GetNumGroupMembers)) or 0
        for i = 1, math.min(n, MAX) do
            local unit = "raid" .. i
            local ok, _, _, sub = pcall(GetRaidRosterInfo, i)
            sub = ok and P.Number(sub) or 1
            add(unit, sub, i)
            if Bool(Read(UnitIsUnit, unit, "player")) then mine = sub end
        end
    else
        add("player", 1, 0)
        local n = P.Number(Read(GetNumSubgroupMembers)) or math.max(0, (P.Number(Read(GetNumGroupMembers)) or 1) - 1)
        for i = 1, math.min(n, 4) do add("party" .. i, 1, i) end
    end
    local by = P.CleanseSortBy(raid)
    table.sort(list, function(a, b)
        if (by == "group" or by == "grouprole") and a.group ~= b.group then return a.group < b.group end
        if (by == "role" or by == "grouprole") and a.role ~= b.role then return a.role < b.role end
        if by == "class" and a.class ~= b.class then return a.class < b.class end
        if by == "name" and a.name ~= b.name then return a.name < b.name end
        return a.index < b.index
    end)
    return list, mine, (by == "group" or by == "grouprole")
end

-- The layout, in the game's restricted Lua: run by the grid itself (self) between fights and by
-- the filter buttons in one. It shows the squares the filter keeps, in roster order, and places
-- them: perLine to a row (or column), a new row for each group when groupBreak is on, growing
-- right or left and down or up from the grid's starting corner.
P.CLEANSE_LAYOUT = [[
    local size, gap = self:GetAttribute("size") or 20, self:GetAttribute("gap") or 3
    local per = self:GetAttribute("per") or 5
    local groupGap = self:GetAttribute("groupGap") or 0
    local brk = self:GetAttribute("groupBreak")
    local hd, vd = self:GetAttribute("hdir") or 1, self:GetAttribute("vdir") or 1
    local rows = self:GetAttribute("rows")
    local mode = self:GetAttribute("mode") or "all"
    local mine = self:GetAttribute("mine")
    local corner = (vd == 1 and "TOP" or "BOTTOM") .. (hd == 1 and "LEFT" or "RIGHT")
    local i, line, extra, last = 0, 0, 0, nil
    for n = 1, 40 do
        local b = self:GetFrameRef("sq" .. n)
        if not b then break end
        local g = b:GetAttribute("group")
        local keep = b:GetAttribute("has") and (mode == "all" or (mode == "mine" and g == mine)
            or (mode == "tanks" and b:GetAttribute("tank")) or (mode == "healers" and b:GetAttribute("healer"))
            or (mode == "pick" and self:GetAttribute("pick" .. tostring(g))))
        if keep then
            if brk and last and g ~= last and i > 0 then
                line, i, extra = line + 1, 0, extra + groupGap
            elseif i >= per then
                line, i = line + 1, 0
            end
            last = g
            local along, across = i * (size + gap), line * (size + gap) + extra
            local x, y
            if rows then x, y = along * hd, -across * vd else x, y = across * hd, -along * vd end
            b:ClearAllPoints()
            b:SetPoint(corner, self, corner, x, y)
            b:Show()
            i = i + 1
        else
            b:Hide()
        end
    end
]]

-- Run the layout outside the game's restricted Lua, on plain frames: the settings preview draws
-- the grid with the very same code. attrs: the grid's settings and filter; items: { frame, group,
-- has, tank } in order. Each frame is placed from the corner of host the grid starts at.
local function Compile(code)
    local chunk = "local self = ...\n" .. code
    local env = { tostring = tostring }
    if type(loadstring) == "function" then
        local fn = loadstring(chunk, "cleanse layout")
        if fn and type(setfenv) == "function" then setfenv(fn, env) end
        return fn
    end
    return load(chunk, "cleanse layout", "t", env)
end
local layoutFn
function P.CleanseLayoutOn(host, attrs, items)
    layoutFn = layoutFn or Compile(P.CLEANSE_LAYOUT)
    if not layoutFn then return end
    local grid = { refs = {} }
    function grid.GetAttribute(_, k) return attrs[k] end
    function grid.GetFrameRef(_, k) return grid.refs[k] end
    for n, item in ipairs(items) do
        local h = {}
        function h.GetAttribute(_, k) return item[k] end
        function h.ClearAllPoints() item.frame:ClearAllPoints() end
        function h.SetPoint(_, point, _, rel, x, y) item.frame:SetPoint(point, host, rel, x, y) end
        function h.Show() item.frame:Show() end
        function h.Hide() item.frame:Hide() end
        grid.refs["sq" .. n] = h
    end
    layoutFn(grid)
end

-- A filter button's click, in restricted Lua. MODE is all, mine, tanks or healers; or a group number to
-- switch on or off (from everyone, a number shows just that group; the last one off goes back to
-- everyone).
function P.CleanseFilterSnippet(which)
    if type(which) == "number" then
        return ([[
            local h = self:GetFrameRef("grid")
            if h:GetAttribute("mode") ~= "pick" then
                for j = 1, 8 do h:SetAttribute("pick" .. j, nil) end
                h:SetAttribute("mode", "pick")
            end
            local k = "pick%d"
            if h:GetAttribute(k) then h:SetAttribute(k, nil) else h:SetAttribute(k, true) end
            local any = false
            for j = 1, 8 do if h:GetAttribute("pick" .. j) then any = true end end
            if not any then h:SetAttribute("mode", "all") end
            h:RunAttribute("layout")
        ]]):format(which)
    end
    return ([[
        local h = self:GetFrameRef("grid")
        h:SetAttribute("mode", "%s")
        h:RunAttribute("layout")
    ]]):format(which)
end

local anchor, grid, bar
local squares, filterButtons = {}, {}
P.CleanseFilterButtons = filterButtons
local warned
local plan, kinds = {}, {}

local function Settings()
    local c = P.Get("cleanse")
    local d = P.defaults.cleanse
    local function get(k) local v = type(c) == "table" and c[k]; if v == nil then return d[k] end; return v end
    return {
        size = math.max(12, math.min(48, tonumber(get("size")) or 20)),
        gap = math.max(0, math.min(12, tonumber(get("gap")) or 3)),
        per = math.max(1, math.min(40, math.floor(tonumber(get("perLine")) or 5))),
        rows = get("fill") ~= "columns",
        hdir = get("growX") == "left" and -1 or 1,
        vdir = get("growY") == "up" and -1 or 1,
        groupBreak = get("groupBreak") and true or false,
        groupGap = math.max(0, math.min(30, tonumber(get("groupGap")) or 6)),
        classColors = get("classColors") and true or false,
        idleOpacity = math.max(.05, math.min(1, tonumber(get("idleOpacity")) or .35)),
        filters = get("filters") and true or false,
        -- (Not when the tank dispel alert shows your debuffs solo instead.)
        solo = get("solo") and not (P.TankDispelSolo and P.TankDispelSolo()) and true or false,
    }
end
P.CleanseSettings = Settings

-- How much room the whole raid takes, for the handle in /dui unlock.
function P.CleanseExtent(s)
    local lines = s.groupBreak and 8 * math.ceil(5 / s.per) or math.ceil(MAX / s.per)
    local along = math.min(s.per, s.groupBreak and 5 or MAX)
    local a = along * s.size + (along - 1) * s.gap
    local b = lines * s.size + (lines - 1) * s.gap + (s.groupBreak and 7 * s.groupGap or 0)
    if s.rows then return a, b end
    return b, a
end

local function ClassColor(unit)
    local ok, _, token = pcall(UnitClass, unit)
    local c = ok and type(token) == "string" and not P.IsSecret(token) and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[token]
    if type(c) == "table" then return c.r, c.g, c.b end
end

local function Tooltip(self)
    if not GameTooltip then return end
    local unit = self:GetAttribute("unit")
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local name = unit and Read(UnitName, unit)
    GameTooltip:SetText((type(name) == "string" and not P.IsSecret(name)) and name or tostring(unit or "?"))
    for button, p in pairs(plan) do
        GameTooltip:AddLine((button == 1 and "Left-click: " or "Right-click: ") .. p.name, .85, .85, .85)
    end
    GameTooltip:Show()
end

-- The lit look on one of the game's aura buttons: the debuff's icon, a border in its type's color,
-- and L or R for the click that removes it.
local function Decorate(ab, square, kind, size)
    P.cleanseLit = (P.cleanseLit or 0) + 1   -- buttons the game made and we dressed, for /dui aura debug
    ab:ClearAllPoints()
    ab:SetAllPoints(square)
    -- Above the square's own dim fill and its edges (BuffTap does the same).
    local lvl = square.GetFrameLevel and square:GetFrameLevel()
    if type(lvl) == "number" then pcall(ab.SetFrameLevel, ab, lvl + 3) end
    pcall(ab.EnableMouse, ab, false)
    pcall(ab.SetCancelAuraButtons, ab, nil)
    local icon = ab:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(.08, .92, .08, .92)
    pcall(ab.SetIcon, ab, icon)
    local colors
    if type(CreateColor) == "function" then
        colors = {}
        local c = KindColor(kind)
        colors[kind] = CreateColor(c[1], c[2], c[3], 1)
    end
    local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset
    for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = ab:CreateTexture(nil, "OVERLAY")
        t:SetPoint(edge[1], ab, edge[1])
        t:SetPoint(edge[2], ab, edge[2])
        if edge[1]:sub(1, 3) == edge[2]:sub(1, 3) then t:SetHeight(2) else t:SetWidth(2) end
        t:SetColorTexture(1, 1, 1, 1)
        pcall(ab.AddDispelTypeTexture, ab, t, { showWhenHarmful = true, showWhenHelpful = false,
            showWithoutDispelType = false, style = style, customDispelColorMap = colors })
    end
    local cue = ab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cue:SetPoint("BOTTOMRIGHT", -1, 1)
    cue:SetText(kinds[kind] == 2 and "R" or (kinds[kind] and "L" or "?"))   -- "?": test mode, nothing removes it
    local font, _, flags = cue:GetFont()
    if font then cue:SetFont(font, math.max(8, math.min(12, size * .4)), flags or "OUTLINE") end
end

-- The game's aura display on a square, one slot per debuff type you can remove. False where the
-- client has none (the squares still cast, but can't light up).
local function Lights(square, size)
    -- Our own fields, read raw: a frame's methods share its namespace.
    local have = rawget(square, "container")
    if have == false then return false end
    if not have then
        local ok, c = pcall(CreateFrame, "AuraContainer", nil, square, "CustomAuraContainerTemplate")
        if not ok or type(c) ~= "table" or type(c.AddAuraSlot) ~= "function" then
            square.container = false
            return false
        end
        c:SetAllPoints(square)
        pcall(c.EnableMouse, c, false)
        square.container, square.slots = c, {}
    end
    local c = square.container
    for _, kind in ipairs({ "Disease", "Poison", "Curse", "Magic" }) do   -- the last drawn on top
        local key = "HA_CLEANSE_" .. kind
        -- Test mode (/dui aura cleanse test): every type lights, to check the lighting where only
        -- curses or poisons are about. Otherwise only the types your cleanses remove.
        local want = kinds[kind] ~= nil or P.cleanseTest == true
        if want and not square.slots[kind] then
            -- The filter as BuffTap gives it: the dispel type, and a (here empty) list of spells to
            -- leave out, which the game may want there.
            local ok, err = pcall(c.AddAuraSlot, c, key, "HARMFUL", { sortMethod = 0, sortDirection = 0,
                candidateFilters = { includeDispelTypes = { [kind] = true }, excludeSpellIDs = {} },
                initializeFrame = function(ab) if not P.Fighting() then Decorate(ab, square, kind, size) end end })
            if ok then square.slots[kind] = key else P.cleanseLightErr = tostring(err) end
        end
        -- The L or R is set once, as the game makes the slot's button (Decorate): after that the
        -- button is the game's own and off limits to add-ons, so it's never touched again.
        if square.slots[kind] then pcall(c.SetAuraSlotEnabled, c, key, want) end
    end
    return true
end

local function Square(n)
    if squares[n] then return squares[n] end
    local b = CreateFrame("Button", "DaylightHealerAuraCleanse" .. n, grid, "SecureActionButtonTemplate")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("checkselfcast", false)
    b:SetAttribute("checkfocuscast", false)
    b:SetAttribute("checkmouseovercast", false)
    b.idle = b:CreateTexture(nil, "BACKGROUND")
    b.idle:SetAllPoints()
    b.edges = {}
    for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = b:CreateTexture(nil, "BORDER")
        t:SetPoint(edge[1], b, edge[1])
        t:SetPoint(edge[2], b, edge[2])
        if edge[1]:sub(1, 3) == edge[2]:sub(1, 3) then t:SetHeight(1) else t:SetWidth(1) end
        t:SetColorTexture(.1, .1, .1, .65)
    end
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    local hl = b:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, .15) end
    b:SetScript("OnEnter", Tooltip)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    pcall(grid.SetFrameRef, grid, "sq" .. n, b)
    squares[n] = b
    return b
end

local SAMPLE_COLORS = { { .78, .61, .43 }, { .96, .55, .73 }, { 1, 1, 1 }, { .41, .8, .94 }, { 1, .49, .04 } }

local FILTERS = { { "all", "All" }, { "mine", "Mine" }, { "tanks", "Tanks" }, { "healers", "Healers" } }
for g = 1, 8 do FILTERS[#FILTERS + 1] = { g, tostring(g) } end

-- Light the filter buttons that match the grid's filter (plain code may recolor text in a fight).
local function PaintFilters()
    if not grid then return end
    local mode = grid:GetAttribute("mode") or "all"
    for _, fb in ipairs(filterButtons) do
        local on
        if type(fb.which) == "number" then on = mode == "pick" and grid:GetAttribute("pick" .. fb.which) and true
        else on = mode == fb.which end
        local a = P.API.Colors and P.Read(P.API.Colors)
        local accent = type(a) == "table" and a.ACCENT
        if on then
            if type(accent) == "table" then fb.label:SetTextColor(accent[1], accent[2], accent[3]) else fb.label:SetTextColor(1, .82, 0) end
            fb.back:SetColorTexture(1, 1, 1, .12)
        else
            fb.label:SetTextColor(.7, .7, .7)
            fb.back:SetColorTexture(0, 0, 0, .35)
        end
    end
end
P.CleansePaintFilters = PaintFilters

local function Build()
    if grid then return true end
    if type(RegisterStateDriver) ~= "function" then return false end
    anchor = CreateFrame("Frame", "DaylightHealerAuraCleanseAnchor", UIParent)
    anchor:SetSize(112, 20)
    pcall(api.RegisterMover, anchor, "cleanse", "Healer Auras: Cleanse", { "TOP", UIParent, "CENTER", 0, -80 },
        { page = P.ID .. ".main", setting = "cleanse.enabled" })
    grid = CreateFrame("Frame", "DaylightHealerAuraCleanseGrid", UIParent, "SecureHandlerStateTemplate")
    grid:SetAllPoints(anchor)
    grid:SetFrameStrata("MEDIUM")
    grid:SetAttribute("layout", P.CLEANSE_LAYOUT)
    grid:SetAttribute("mode", "all")
    for n = 1, MAX do Square(n) end
    bar = CreateFrame("Frame", "DaylightHealerAuraCleanseFilters", UIParent, "SecureHandlerStateTemplate")
    bar:SetFrameStrata("MEDIUM")
    local x = 0
    for i, f in ipairs(FILTERS) do
        local fb = CreateFrame("Button", nil, bar, "SecureHandlerClickTemplate")
        local w = type(f[1]) == "number" and 16 or f[1] == "healers" and 46 or 38
        fb:SetSize(w, 16)
        fb:SetPoint("LEFT", bar, "LEFT", x, 0)
        x = x + w + 2
        fb.which, fb.w = f[1], w
        fb.raidOnly = f[1] == "mine" or type(f[1]) == "number"   -- a party is one group: All, Tanks, Healers
        fb.back = fb:CreateTexture(nil, "BACKGROUND")
        fb.back:SetAllPoints()
        fb.label = fb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fb.label:SetPoint("CENTER")
        fb.label:SetText(f[2])
        pcall(fb.SetFrameRef, fb, "grid", grid)
        fb:SetAttribute("_onclick", P.CleanseFilterSnippet(f[1]))
        fb:RegisterForClicks("LeftButtonUp")
        fb:HookScript("PostClick", PaintFilters)
        filterButtons[i] = fb
    end
    bar:SetSize(x - 2, 16)
    -- The bar stays out of the way: hidden until the mouse is over the squares or the bar, faint
    -- while a filter is on (so a filtered grid says so), full in /dui unlock. Only its opacity
    -- changes, which plain code may do in a fight; it stays clickable throughout.
    local function Hovered(f, pad)
        local ok, v = pcall(f.IsMouseOver, f, pad, -pad, -pad, pad)
        return ok and v == true
    end
    local shown, clock, restedFor = 0, 0, 0
    local HOVER_DELAY = .8   -- seconds resting on the squares before the bar shows
    bar:SetAlpha(0)
    local fader = CreateFrame("Frame", nil, UIParent)
    fader:SetScript("OnUpdate", function(_, dt)
        clock = clock + dt
        if clock < .05 then return end
        local step = clock * 6   -- a full fade in about a sixth of a second
        clock = 0
        if not bar:IsShown() then return end
        -- Pointing at the bar's own spot brings it up at once. Resting on the squares does too, but
        -- only after HOVER_DELAY: pointing at a square is how you cleanse, and the bar popping up
        -- for every quick click is noise. (The squares' frame, not the handle: Daylight UI hides
        -- the handle when not unlocked, and a hidden frame is never under the mouse.) A little
        -- slack around both, so moving from the squares to the bar doesn't fade it on the way.
        local onSquares = grid:IsVisible() and Hovered(grid, 10)
        if onSquares then restedFor = restedFor + step / 6 else restedFor = 0 end
        local over = Hovered(bar, 6) or (onSquares and restedFor >= HOVER_DELAY)
        local want = (over or P.Unlocked()) and 1 or ((grid:GetAttribute("mode") or "all") ~= "all" and .35 or 0)
        if shown == want then return end
        shown = shown < want and math.min(want, shown + step) or math.max(want, shown - step)
        bar:SetAlpha(shown)
    end)
    return true
end

local function Retire()
    if not grid then return end
    pcall(UnregisterStateDriver, grid, "visibility")
    pcall(UnregisterStateDriver, bar, "visibility")
    grid:Hide()
    bar:Hide()
end

-- /dui aura cleanse test: light for every debuff type, or back to yours.
function P.CleanseTestToggle()
    P.cleanseTest = not P.cleanseTest or nil
    if P.Fighting() then
        P.Say("cleanse test: changes once this fight ends.")
    end
    pcall(P.CleanseUpdate)
    P.Say(P.cleanseTest and "cleanse test on: the squares light for every debuff type (curses and poisons too, marked ?). /dui aura cleanse test again to stop."
        or "cleanse test off: the squares light for the debuffs you can remove.")
end

-- Set everything up for who's in the group now. Only between fights: a fight queues it for after.
-- P.cleanseWhy: what the last setup did, for /dui aura debug.
function P.CleanseUpdate()
    -- Not before the login finishes: during a reload the game sends SPELLS_CHANGED first, before
    -- Daylight UI has the settings and handles ready.
    if type(IsLoggedIn) == "function" and not Bool(Read(IsLoggedIn)) then P.cleanseWhy = "waiting for the login"; return end
    if P.Fighting() then P.cleanseWhy = "waiting for the fight to end"; return end   -- PLAYER_REGEN_ENABLED comes back for it
    plan, kinds = P.CleansePlan()
    if P.Get("cleanse.enabled") == false then P.cleanseWhy = "off in the settings"; Retire(); return end
    if not (P.Healing() or P.Get("offspec.cleanse")) then P.cleanseWhy = "you're not healing (Show when I'm not healing is off)"; Retire(); return end
    if not next(plan) then P.cleanseWhy = "no cleanse spell found among your spells"; Retire(); return end
    if not Build() then P.cleanseWhy = "the game's secure state drivers are missing"; return end
    P.cleanseWhy = (Settings().solo and "set up: shows in a group, and your own square solo" or "set up: shows in a group")
    local s = Settings()
    local w, h = P.CleanseExtent(s)
    anchor:SetSize(w, h)
    for k, v in pairs({ size = s.size, gap = s.gap, per = s.per, groupGap = s.groupGap, hdir = s.hdir, vdir = s.vdir }) do
        grid:SetAttribute(k, v)
    end
    grid:SetAttribute("rows", s.rows or nil)
    -- In /dui unlock (and the Test frame): two groups of samples to place it by, casting nothing.
    local sample = P.Unlocked()
    local list, mine, grouped
    if sample then
        list, mine, grouped = {}, 1, true
        for n = 1, 10 do list[n] = { unit = nil, group = n <= 5 and 1 or 2, tank = n == 1, sample = true } end
    else
        list, mine, grouped = P.CleanseRoster()
    end
    -- One order for everyone (role, class, name) wraps by squares per row, as Daylight UI's do.
    grid:SetAttribute("groupBreak", (s.groupBreak and grouped) or nil)
    grid:SetAttribute("mine", mine)
    local lit = true
    for n = 1, MAX do
        local b, e = squares[n], list[n]
        b:SetSize(s.size, s.size)
        for button = 1, 2 do
            local p = not sample and plan[button]
            b:SetAttribute("*type" .. button, p and "spell" or nil)
            b:SetAttribute("*spell" .. button, p and p.name or nil)
        end
        b:SetAttribute("unit", e and e.unit or nil)
        b:SetAttribute("group", e and e.group or nil)
        b:SetAttribute("tank", e and e.tank or nil)
        b:SetAttribute("healer", e and e.healer or nil)
        b:SetAttribute("has", e and true or nil)
        if e and e.sample then
            local c = SAMPLE_COLORS[(n - 1) % #SAMPLE_COLORS + 1]
            b.idle:SetColorTexture(c[1], c[2], c[3], s.idleOpacity)
        elseif e then
            local r, g, bl = .25, .27, .29
            if s.classColors then
                local cr, cg, cb = ClassColor(e.unit)
                if cr then r, g, bl = cr, cg, cb end
            end
            b.idle:SetColorTexture(r, g, bl, s.idleOpacity)
            if Lights(b, s.size) then
                pcall(b.container.SetUnit, b.container, e.unit)
                pcall(b.container.SetEnabled, b.container, true)
                pcall(b.container.Show, b.container)
            else
                lit = false
            end
        elseif b.container then
            local c = rawget(b, "container")
            if c then pcall(c.SetEnabled, c, false) end
        end
    end
    if not lit and not warned then
        warned = true
        P.Say("cleanse squares: this game version has no aura display for add-ons, so they cast but can't light up.")
    end
    -- A filter left on Mine or groups from a raid makes no sense in a party.
    local raid = Bool(Read(IsInRaid))
    local mode = grid:GetAttribute("mode")
    if not raid and mode ~= "all" and mode ~= "tanks" and mode ~= "healers" then grid:SetAttribute("mode", "all") end
    -- Group buttons only up to the highest group anyone is in: a 10-man shows 1 and 2, not 1-8.
    -- A picked group that has emptied out is dropped; with none left, back to everyone.
    local top = 1
    for _, e in ipairs(list) do if type(e.group) == "number" and e.group > top then top = e.group end end
    if grid:GetAttribute("mode") == "pick" then
        local any = false
        for g = 1, 8 do
            if g > top then grid:SetAttribute("pick" .. g, nil)
            elseif grid:GetAttribute("pick" .. g) then any = true end
        end
        if not any then grid:SetAttribute("mode", "all") end
    end
    -- The bar's buttons: in a raid, All, Mine, Tanks, Healers and its groups; in a party, All, Tanks, Healers.
    local bx = 0
    for _, fb in ipairs(filterButtons) do
        local keep = (raid or sample or not fb.raidOnly) and not (type(fb.which) == "number" and fb.which > top)
        fb:SetShown(keep)
        if keep then
            fb:ClearAllPoints()
            fb:SetPoint("LEFT", bar, "LEFT", bx, 0)
            bx = bx + fb.w + 2
        end
    end
    bar:SetSize(math.max(1, bx - 2), 16)
    pcall(grid.Execute, grid, [[ self:RunAttribute("layout") ]])
    -- Solo, just your own square (the roster is only you then), unless that's switched off.
    RegisterStateDriver(grid, "visibility", (sample or s.solo) and "show" or "[group] show; hide")
    -- The filter bar on the side the grid starts from, in raids.
    bar:ClearAllPoints()
    if s.vdir == 1 then bar:SetPoint("BOTTOM", anchor, "TOP", 0, 4) else bar:SetPoint("TOP", anchor, "BOTTOM", 0, -4) end
    if s.filters then RegisterStateDriver(bar, "visibility", sample and "show" or "[group] show; hide")
    else pcall(UnregisterStateDriver, bar, "visibility"); bar:Hide() end
    PaintFilters()
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
    "PLAYER_ROLES_ASSIGNED", "CHARACTER_POINTS_CHANGED" }) do
    pcall(events.RegisterEvent, events, e)
end
-- Between fights, every change gets a fresh setup; in a fight it waits for the end (which also
-- takes a fresh look at the tanks, found by who held the mobs).
local function Update()
    local ok, err = pcall(P.CleanseUpdate)
    if not ok then P.cleanseWhy = "error: " .. tostring(err); P.Say("cleanse squares: " .. tostring(err)) end
end
events:SetScript("OnEvent", function(_, event)
    Update()
    -- Once more a moment after arriving: spells, talents and the group can still be settling.
    if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then C_Timer.After(3, Update) end
end)
api.On("UnlockChanged", function() pcall(P.CleanseUpdate) end)
