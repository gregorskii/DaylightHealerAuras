local _, P = ...
if P.Plugin.off then return end

-- Prayer of Mending, where it is: a big icon in its yellow-orange, glowing, on the party or raid frame of
-- whoever holds your Prayer of Mending, with the jumps it has left in big numbers and its time as a
-- swipe. It follows the buff as it jumps. (Daylight UI's heal indicator square for it is small and
-- shares one size with Renew and Shield; this one is its own.)
--
-- How it's allowed to work in a fight: the game hides buff details from add-ons then, so the icon
-- is the game's own aura display (an AuraContainer) on each frame, told to show only your Prayer
-- of Mending by its spell ids, as Daylight UI's heal indicators do. Nothing here reads an aura.
-- The containers are made between fights, and follow their tile's unit whenever it changes.
--
-- Settings: mending.enabled (priests), mending.size, mending.float (centered on the spot's corner or
-- edge, half over the bar; off: inside it), mending.spot (a 3 x 3 grid on the health bar:
-- topleft, top, topright, left, center, right, bottomleft, bottom, bottomright), mending.pets (a
-- notice when it's on a pet: one icon above the party or raid frames, saying whose pet).

-- The center: the right side is where Daylight UI's party frames write the health number.
P.defaults.mending = { enabled = P.CLASS == nil or P.CLASS == "PRIEST", size = 26, spot = "center", float = true, pets = true, petX = 0, petY = 0,
    petClick = "flash1" }

local Read, Bool = P.Read, P.Bool
local GOLD = { 1, .72, .2 }   -- the spell icon's yellow-orange
-- The cast's ids, then the buff's (it lands under different ids on Forever), and the retail buff.
local SPELLS = { [401859] = true, [1240826] = true, [1240827] = true, [401877] = true,
    [1240848] = true, [1240849] = true, [41635] = true, [33076] = true }
local marks = {}   -- [unit frame] = { container, unit, size }
-- The pet notice (further down): its spot and one container per group member's pet.
local petAnchor, petMarks = nil, {}   -- petMarks[i] = { container, buttons, size, label, text }
P.mendingPetMarks = petMarks   -- for tests and /dui aura pom
P.mendingLit = 0   -- icons the game made and we dressed, for tests and /dui aura debug

-- Dress the game's aura button as it's made (after that it's off limits to add-ons).
-- On the holder, and its own size too: the game can re-place its button with a single point, and a
-- button sized only by two points would then be 0 by 0 (only the jump count showing).
-- The size is the one worked out here (m.size), never read back from the holder: anchored to a
-- Daylight UI health bar, the game keeps the holder's size secret from add-ons.
-- In an aura group (as Daylight UI's heal squares are) the game lays the icon out itself, at the
-- holder's top left at the layout's size: only its size is set here. In a single slot (older games)
-- it's put on the holder too.
local function Fit(ab, holder, size, grouped)
    if not grouped then
        pcall(ab.ClearAllPoints, ab)
        pcall(ab.SetAllPoints, ab, holder)
    end
    if type(size) == "number" and size > 0 then pcall(ab.SetSize, ab, size, size) end
end
local function Layout(size)
    return { layoutIndex = 1, elementWidth = size, elementHeight = size, elementSpacing = 0, lineSpacing = 0 }
end

local function Decorate(ab, holder, m)
    P.mendingLit = P.mendingLit + 1
    Fit(ab, holder, m and m.size or P.Number(P.Get("mending.size")) or 26, m and m.grouped)
    if m then m.buttons[#m.buttons + 1] = ab end
    pcall(ab.EnableMouse, ab, false)
    pcall(ab.SetCancelAuraButtons, ab, nil)
    local glow = ab:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("TOPLEFT", -4, 4)
    glow:SetPoint("BOTTOMRIGHT", 4, -4)
    glow:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], .5)
    if glow.CreateAnimationGroup then
        local ag = glow:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(.25)
        a:SetToAlpha(.8)
        a:SetDuration(.6)
        pcall(ag.Play, ag)
    end
    local edge = ab:CreateTexture(nil, "BORDER")
    edge:SetAllPoints(ab)
    edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
    local icon = ab:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(.08, .92, .08, .92)
    pcall(ab.SetIcon, ab, icon)
    if type(CreateFrame) == "function" then
        local ok, cd = pcall(CreateFrame, "Cooldown", nil, ab, "CooldownFrameTemplate")
        if ok and cd then
            cd:SetAllPoints(icon)
            pcall(cd.SetDrawEdge, cd, false)
            pcall(cd.SetHideCountdownNumbers, cd, true)
            pcall(cd.SetReverse, cd, true)
            pcall(cd.EnableMouse, cd, false)
            pcall(ab.SetDurationCooldown, ab, cd)
        end
    end
    -- The jumps left, big and outlined in the corner, sized with the icon so it reads.
    local count = ab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    count:SetPoint("BOTTOMRIGHT", ab, "BOTTOMRIGHT", 3, -3)
    local px = math.max(14, math.min(24, math.floor(((m and m.size) or 26) * .62 + .5)))
    local font = count:GetFont()
    if font then count:SetFont(font, px, "THICKOUTLINE") end
    pcall(count.SetShadowOffset, count, 1, -1)
    count:SetTextColor(1, 1, 1)
    pcall(ab.SetApplicationCount, ab, count)
end

-- Where on the health bar: a 3 x 3 grid, 2 px in from its edges. ("beside", an older choice, is
-- the top a little left of the middle.)
local INSET = 2
local SPOTS = {
    topleft = { "TOPLEFT", INSET, -INSET }, top = { "TOP", 0, -INSET }, topright = { "TOPRIGHT", -INSET, -INSET },
    left = { "LEFT", INSET, 0 }, center = { "CENTER", 0, 0 }, right = { "RIGHT", -INSET, 0 },
    bottomleft = { "BOTTOMLEFT", INSET, INSET }, bottom = { "BOTTOM", 0, INSET }, bottomright = { "BOTTOMRIGHT", -INSET, INSET },
    beside = { "TOP", -12, -INSET },
}
-- The middle row may use the bar's height; the top and bottom rows about half of it, so the icon
-- stays in its row.
local MIDDLE_ROW = { left = true, center = true, right = true }

-- What to place it on: the tile's health bar when it has one (as Daylight UI places its own heal
-- squares). The tile itself can be taller, with the name tab on top, so its top is the tab's.
local function Host(frame)
    local bar = rawget(frame, "health")
    if type(bar) == "table" and type(bar.GetHeight) == "function" then return bar end
    return frame
end

-- The size on this frame: the setting, but never taller than the frame (raid tiles are small).
-- In the top or bottom row, about half the health bar, so it stays in its row.
local function SizeOn(frame)
    local size = P.Number(P.Get("mending.size")) or 26
    local h = P.Number(Read(Host(frame).GetHeight, Host(frame)))
    -- Floating over the edge it isn't fitted into the bar: the size set.
    if P.Get("mending.float") ~= false then return size end
    if h and h > 0 then
        local spot = P.Get("mending.spot")
        local room = MIDDLE_ROW[spot or "center"] and math.floor(h - 4) or math.floor(h * .55)
        size = math.min(size, math.max(10, room))
    end
    return size
end

-- Point a container at a unit. The game only re-reads a container's auras when they change or it's
-- shown, so the same unit again gets a re-read instead (as Daylight UI's do).
local function Point(m, unit)
    local c = m.container
    if not c then return end
    if unit == nil then
        pcall(c.SetEnabled, c, false)
        m.unit = nil
        return
    end
    if m.unit == unit then pcall(c.UpdateAllAuras, c) else pcall(c.SetUnit, c, unit) end
    m.unit = unit
    if m.live then pcall(c.SetEnabled, c, true) end
end

local function Mark(frame)
    if marks[frame] then return marks[frame] end
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    if not (ok and type(c) == "table" and (type(c.AddAuraGroup) == "function" or type(c.AddAuraSlot) == "function")) then
        marks[frame] = { container = false }
        return marks[frame]
    end
    pcall(c.EnableMouse, c, false)
    pcall(c.SetFrameLevel, c, (P.Number(Read(frame.GetFrameLevel, frame)) or 0) + 12)
    local m = { container = c, buttons = {}, size = SizeOn(frame) }
    m.grouped = type(c.AddAuraGroup) == "function"
    local add, opts = c.AddAuraSlot, { sortMethod = 0, sortDirection = 0 }
    if m.grouped then
        add, opts = c.AddAuraGroup, { maxFrameCount = 1, layout = Layout(m.size) }
        pcall(c.SetFlowLayoutAnchorPoint, c, "TOPLEFT")
    end
    opts.candidateFilters = { includeSpellIDs = SPELLS }
    -- Dressed whenever the game makes it, in a fight too (as Daylight UI's heal indicators are):
    -- an icon left undressed has no texture and shows nothing.
    opts.initializeFrame = function(ab)
        local okD, errD = pcall(Decorate, ab, c, m)
        if not okD then P.mendingErr = tostring(errD) end
    end
    local okSlot, err = pcall(add, c, "HA_MENDING", "HELPFUL|PLAYER", opts)
    if not okSlot then P.mendingErr = tostring(err) end
    -- Daylight UI's party and raid tiles change who they show on a roster update, in a fight too:
    -- follow the tile's unit the moment it changes, as Daylight UI's own heal squares do.
    pcall(frame.HookScript, frame, "OnAttributeChanged", function(_, name, value)
        if name == "unit" and (type(value) == "string" or value == nil) then pcall(Point, m, value) end
    end)
    marks[frame] = m
    return m
end

local function Off(m)
    if m and m.container then pcall(m.container.SetEnabled, m.container, false); pcall(m.container.Hide, m.container) end
    if m then m.unit, m.live = nil, false end
end

-- Your group's units, you included.
local function Units()
    local list = { "player" }
    local raid = Bool(Read(IsInRaid))
    local n = P.Number(Read(GetNumGroupMembers)) or 0
    for i = 1, raid and n or math.min(n, 4) do list[#list + 1] = (raid and "raid" or "party") .. i end
    return list
end

-- Put a container on each group member's frame, pointed at them. Only between fights.
P.mendingWhy = "not set up yet"
function P.MendingUpdate()
    if type(IsLoggedIn) == "function" and not Bool(Read(IsLoggedIn)) then return end
    if P.Fighting() then P.mendingWhy = "waiting for the fight to end"; return end
    local want = P.Get("mending.enabled") ~= false
    local seen = {}
    if want then
        local spot = SPOTS[P.Get("mending.spot")] or SPOTS.center
        for _, unit in ipairs(Units()) do
            local frame = P.API.GetUnitFrame and Read(P.API.GetUnitFrame, unit)
            if type(frame) == "table" and not seen[frame] then
                seen[frame] = true
                local m = Mark(frame)
                local c = m.container
                if c then
                    local size = SizeOn(frame)
                    c:ClearAllPoints()
                    if P.Get("mending.float") ~= false then
                        -- Floating: centered on that corner or edge of the bar, half over it.
                        c:SetPoint("CENTER", Host(frame), spot[1], 0, 0)
                    else
                        c:SetPoint(spot[1], Host(frame), spot[1], spot[2], spot[3])
                    end
                    c:SetSize(size, size)
                    -- Above the health bar it sits on: the bar can be drawn higher than its tile.
                    local lvl = math.max(P.Number(Read(frame.GetFrameLevel, frame)) or 0,
                        P.Number(Read(Host(frame).GetFrameLevel, Host(frame))) or 0) + 10
                    pcall(c.SetFrameLevel, c, lvl)
                    if m.size ~= size and m.grouped then pcall(c.SetAuraGroupLayout, c, "HA_MENDING", Layout(size)) end
                    m.size = size
                    for _, ab in ipairs(m.buttons) do Fit(ab, c, size, m.grouped) end
                    -- The tile's own unit when it says (it may be sorted differently from the roster).
                    local own = rawget(frame, "unitToken")
                    m.live = true
                    Point(m, type(own) == "string" and own or unit)
                    pcall(c.SetEnabled, c, true)
                    pcall(c.Show, c)
                end
            end
        end
    end
    local n = 0
    for frame, m in pairs(marks) do
        if seen[frame] then n = n + 1 else Off(m) end
    end
    local okPet, errPet = pcall(P.MendingPetUpdate, want)
    if not okPet then P.mendingErr = tostring(errPet) end
    if not want then
        P.mendingWhy = "off"
    elseif next(marks) and select(2, next(marks)).container == false then
        P.mendingWhy = "this game version has no aura display for add-ons"
    else
        P.mendingWhy = ("watching %d frame%s"):format(n, n == 1 and "" or "s")
    end
end

-- /dui aura pom: each icon's frame, unit, spot, size and whether it shows, to see why one doesn't.
local function Describe(f)
    if type(f) ~= "table" then return "none" end
    local function val(fn, ...)
        if type(f[fn]) ~= "function" then return "?" end
        local ok, v = pcall(f[fn], f, ...)
        if not ok or v == nil then return "?" end
        if P.IsSecret(v) then return "secret" end
        return type(v) == "number" and ("%.0f"):format(v) or tostring(v)
    end
    local point = "no point"
    if type(f.GetPoint) == "function" then
        local ok, p1, rel, p2, x, y = pcall(f.GetPoint, f, 1)
        if ok and p1 then
            local relName = "?"
            if type(rel) == "table" then
                local okN, n = pcall(rel.GetName, rel)
                relName = (okN and type(n) == "string" and n) or "a frame"
            end
            point = ("%s of %s %s %s,%s"):format(tostring(p1), relName, tostring(p2), tostring(x), tostring(y))
        end
    end
    return ("%sx%s at %s; shown %s, visible %s, alpha %s, level %s %s"):format(val("GetWidth"), val("GetHeight"), point,
        val("IsShown"), val("IsVisible"), val("GetAlpha"), val("GetFrameLevel"), val("GetFrameStrata"))
end
function P.MendingReport()
    local out = { ("Prayer of Mending: %s, spot %s, size %s"):format(tostring(P.mendingWhy), tostring(P.Get("mending.spot")),
        tostring(P.Get("mending.size"))) }
    for frame, m in pairs(marks) do
        if m.container then
            local bar = rawget(frame, "health")
            local okN, name = pcall(frame.GetName, frame)
            out[#out + 1] = ("- %s (tile %s): on %s; holder %s"):format(tostring(m.unit), (okN and type(name) == "string") and name or "?",
                type(bar) == "table" and "its health bar" or "the tile", Describe(m.container))
            for i, ab in ipairs(m.buttons or {}) do out[#out + 1] = ("    icon %d: %s"):format(i, Describe(ab)) end
        end
    end
    local pets = 0
    for _, m in pairs(petMarks) do if m and m.live then pets = pets + 1 end end
    out[#out + 1] = ("On a pet: %s, watching %d pet%s"):format(P.Get("mending.pets") == false and "off" or "a notice above the party or raid frames",
        pets, pets == 1 and "" or "s")
    -- Each pet notice that has had its icon made: whether its click button is there and where.
    for i, m in pairs(petMarks) do
        if m and m.ab then
            local b = m.click
            local okP, prot = pcall(m.ab.IsProtected, m.ab)
            out[#out + 1] = ("    pet %d (%s): icon %s; click button %s%s; unit %s, right-click %s"):format(i, tostring(m.petUnit),
                Describe(m.ab), b and "made" or "not made", b and (": " .. Describe(b) .. ", mouse " ..
                (function(ok, v) return ok and tostring(v) or "?" end)(pcall(b.IsMouseEnabled, b))) or "", tostring(b and b:GetAttribute("unit")),
                tostring(b and b:GetAttribute("spell2"))) .. (okP and (", icon protected " .. tostring(prot)) or "")
            if P.mendingClickErr then out[#out + 1] = "    click error: " .. P.mendingClickErr end
        end
    end
    return out
end

-- On a pet: one notice, not a pet on every tile. Each group member's pet gets a container, all in
-- the same spot (your Prayer of Mending is on one of them at most, so only one ever shows), its
-- icon with "on <owner>'s pet" beside it, just above the party or raid frames. The game's own aura
-- display again, so it works in a fight; the owners' names are set between fights. A click on it
-- targets that pet; a right-click casts the heal picked in the settings on it.

local function PetOf(unit)
    if type(unit) ~= "string" then return nil end
    if unit == "player" then return "pet" end
    local kind, n = unit:match("^(%a+)(%d+)$")
    if kind == "party" or kind == "raid" then return kind .. "pet" .. n end
end
P.MendingPetOf = PetOf

local function PetLabel(owner)
    if owner == "player" then return "on your pet" end
    local name = Read(UnitName, owner)
    if type(name) == "string" and not P.IsSecret(name) and name ~= "" then return ("on %s's pet"):format(name) end
    return "on a pet"
end

-- The right-click heal, picked in the settings (mending.petClick): each spell's id (for its name in
-- the game's language), its English name if the game has no name for it, and a rank (nil: the
-- highest you know).
P.MENDING_PET_SPELLS = {
    flash1 = { 2061, "Flash Heal", 1, "Flash Heal (Rank 1)" },
    flash = { 2061, "Flash Heal", nil, "Flash Heal (highest rank)" },
    lesser = { 2050, "Lesser Heal", nil, "Lesser Heal (highest rank)" },
    heal1 = { 2054, "Heal", 1, "Heal (Rank 1)" },
    renew = { 139, "Renew", nil, "Renew (highest rank)" },
    shield = { 17, "Power Word: Shield", nil, "Power Word: Shield" },
    mending = { 1240827, "Prayer of Mending", nil, "Prayer of Mending (cast it again there)" },
    none = { nil, nil, nil, "Nothing (left-click targets it)" },
}
P.MENDING_PET_ORDER = { "flash1", "flash", "lesser", "heal1", "renew", "shield", "mending", "none" }

-- The spell the right-click casts, as the button wants it ("Flash Heal(Rank 1)"), or nil for none.
local function QuickHeal()
    local pick = P.MENDING_PET_SPELLS[P.Get("mending.petClick")] or P.MENDING_PET_SPELLS.flash1
    local id, english, rank = pick[1], pick[2], pick[3]
    if not id then return nil end
    local name = C_Spell and C_Spell.GetSpellName and Read(C_Spell.GetSpellName, id)
    if type(name) ~= "string" and type(GetSpellInfo) == "function" then name = Read(GetSpellInfo, id) end
    if type(name) ~= "string" or P.IsSecret(name) or name == "" then name = english end
    return rank and ("%s(Rank %d)"):format(name, rank) or name
end
P.MendingQuickHeal = QuickHeal

-- A click on the notice targets that pet (to heal it, or recast on it when it's far away); a
-- right-click casts the heal picked in the settings on it (Flash Heal (Rank 1) at first) without
-- changing your target. The game doesn't pass clicks to anything on its own aura icons, so each pet
-- has its own row and its own (invisible) click button over that row; the icon shows in the row of
-- the pet that has it. With one pet in the group that's one row. Buttons can only be made, placed
-- and pointed between fights; each takes the mouse while its pet is out.
local ROW_W = 190   -- the icon and "on <name>'s pet"
local function PetClick(m, row, size)
    if P.Fighting() then return end
    local b = m.click
    if not b then
        local ok, made = pcall(CreateFrame, "Button", nil, petAnchor, "SecureActionButtonTemplate")
        if not ok or type(made) ~= "table" then P.mendingClickErr = tostring(made); return end
        b = made
        pcall(b.RegisterForClicks, b, "LeftButtonUp", "RightButtonUp")
        b:SetAttribute("useOnKeyDown", false)
        b:SetAttribute("type1", "target")
        m.click = b
    end
    local w = m.label and P.Number(Read(m.label.GetStringWidth, m.label))
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", petAnchor, "BOTTOMLEFT", 0, (row - 1) * (size + 6))
    b:SetSize(size + 10 + (w or (ROW_W - size)), size)
    pcall(b.SetFrameLevel, b, (P.Number(Read(petAnchor.GetFrameLevel, petAnchor)) or 0) + 20)
    b:SetAttribute("unit", m.petUnit)
    local spell = P.CLASS == "PRIEST" and QuickHeal() or nil
    b:SetAttribute("type2", spell and "spell" or nil)
    b:SetAttribute("spell2", spell)
    b:Show()
end

-- Which click buttons take the mouse: each pet that's out (whether its icon shows is hidden from
-- add-ons, so it can't go by that). Only between fights, or as one starts (the last moment).
local function PetGate(fight)
    if P.Fighting() and not fight then return end
    for _, m in pairs(petMarks) do
        local b = m and m.click
        if b then pcall(b.EnableMouse, b, (m.live and m.hasPet) and true or false) end
    end
end
P.MendingPetGate = PetGate

local function PetMark(i)
    if petMarks[i] then return petMarks[i] end
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, petAnchor, "CustomAuraContainerTemplate")
    if not (ok and type(c) == "table" and (type(c.AddAuraGroup) == "function" or type(c.AddAuraSlot) == "function")) then
        return false
    end
    pcall(c.EnableMouse, c, false)
    local m = { container = c, buttons = {}, size = P.Number(P.Get("mending.size")) or 26 }
    m.grouped = type(c.AddAuraGroup) == "function"
    local add, opts = c.AddAuraSlot, { sortMethod = 0, sortDirection = 0 }
    if m.grouped then
        add, opts = c.AddAuraGroup, { maxFrameCount = 1, layout = Layout(m.size) }
        pcall(c.SetFlowLayoutAnchorPoint, c, "TOPLEFT")
    end
    opts.candidateFilters = { includeSpellIDs = SPELLS }
    opts.initializeFrame = function(ab)
        local okD, errD = pcall(function()
            Decorate(ab, c, m)
            -- Whose pet, beside the icon; on the icon, so it shows and hides with it.
            local label = ab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            label:SetPoint("LEFT", ab, "RIGHT", 8, 0)
            local font = label:GetFont()
            if font then label:SetFont(font, 14, "OUTLINE") end
            label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
            label:SetText(m.text or "on a pet")
            m.label = label
            m.ab = ab
            PetGate(false)
        end)
        if not okD then P.mendingErr = tostring(errD) end
    end
    local okSlot, err = pcall(add, c, "HA_MENDING_PET", "HELPFUL|PLAYER", opts)
    if not okSlot then P.mendingErr = tostring(err) end
    petMarks[i] = m
    return m
end

function P.MendingPetUpdate(want)
    if not petAnchor then
        petAnchor = CreateFrame("Frame", "DaylightHealerAuraMendingPet", UIParent)
        petAnchor:SetSize(150, 30)
    end
    -- Just above your party or raid frames, at their left (Daylight UI's holder for them, the
    -- corner their tiles start from); solo, above your own frame.
    local raid = Bool(Read(IsInRaid))
    local over = _G[raid and "DaylightUIRaidHolder" or "DaylightUIPartyHolder"]
    if not (type(over) == "table" and Bool(Read(over.IsShown, over))) then
        over = P.API.GetUnitFrame and Read(P.API.GetUnitFrame, "player")
    end
    petAnchor:ClearAllPoints()
    if type(over) == "table" then
        -- Clear of the first tile's name tab, then nudged by the settings.
        petAnchor:SetPoint("BOTTOMLEFT", over, "TOPLEFT", P.Number(P.Get("mending.petX")) or 0, 30 + (P.Number(P.Get("mending.petY")) or 0))
    else
        petAnchor:SetPoint("BOTTOM", UIParent, "CENTER", 0, 110)
    end
    local owners = {}
    if want and P.Get("mending.pets") ~= false then owners = Units() end
    local size = P.Number(P.Get("mending.size")) or 26
    local made = 0
    for i in pairs(petMarks) do made = math.max(made, i) end
    -- Rows: the pets out now first, one row each; the rest share the first row (a pet called
    -- mid-fight shows there).
    local rows, nextRow = {}, 0
    for i, owner in ipairs(owners) do
        local pet = PetOf(owner)
        if Bool(Read(UnitExists, pet)) then nextRow = nextRow + 1; rows[i] = nextRow end
    end
    for i = 1, math.max(#owners, made) do
        local owner = owners[i]
        local m
        if owner then m = PetMark(i) else m = petMarks[i] end
        if m then
            local c = m.container
            if owner then
                local row = rows[i] or 1
                m.hasPet = rows[i] ~= nil
                c:ClearAllPoints()
                c:SetPoint("BOTTOMLEFT", petAnchor, "BOTTOMLEFT", 0, (row - 1) * (size + 6))
                c:SetSize(size, size)
                if m.size ~= size and m.grouped then pcall(c.SetAuraGroupLayout, c, "HA_MENDING_PET", Layout(size)) end
                m.size = size
                for _, ab in ipairs(m.buttons) do Fit(ab, c, size, m.grouped) end
                m.text = PetLabel(owner)
                if m.label then pcall(m.label.SetText, m.label, m.text) end
                m.petUnit = PetOf(owner)
                m.live = true
                PetClick(m, row, size)
                Point(m, PetOf(owner))
                pcall(c.SetEnabled, c, true)
                pcall(c.Show, c)
            else
                Off(m)
                if m.click then pcall(m.click.EnableMouse, m.click, false) end
            end
        end
    end
    PetGate(false)
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do
    pcall(events.RegisterEvent, events, e)
end
local function Update() pcall(P.MendingUpdate) end
-- And every few seconds between fights: Daylight UI makes, shows and re-sorts its frames on its own
-- schedule, and a frame it made after the last look would have no icon all fight.
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(3, function() if not P.Fighting() then Update() end end) end
pcall(events.RegisterEvent, events, "UNIT_PET")
pcall(events.RegisterEvent, events, "PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function(_, event)
    -- A fight starting: the last moment the pet clicks may change.
    if event == "PLAYER_REGEN_DISABLED" then PetGate(true); return end
    -- A pet called or sent away: the pet notices re-read (allowed in a fight).
    if event == "UNIT_PET" then
        for _, m in pairs(petMarks) do
            if m and m.live then pcall(m.container.UpdateAllAuras, m.container) end
        end
        if P.Fighting() then return end
    end
    Update()
    -- Daylight UI builds and sorts its frames a moment after these: look again.
    if C_Timer and C_Timer.After then C_Timer.After(event == "PLAYER_ENTERING_WORLD" and 3 or 1, Update) end
end)
