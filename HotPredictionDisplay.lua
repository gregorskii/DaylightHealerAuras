local _, P = ...
if P.Plugin.off then return end

-- HoT prediction on Daylight UI's health bars (unit frames, party and raid, nameplates, the
-- personal bar). Ported from HALO (MIT, see LICENSE-HALO.txt): only the texture paths changed.

local api = P.API
local views = setmetatable({}, { __mode = "k" })
local bars = setmetatable({}, { __mode = "k" })
function P.IsHotPredictionBar(bar) return bars[bar] ~= nil end
local WHITE = "Interface\\Buttons\\WHITE8x8"
local kinds = { unit = true, party = true, raid = true, partypet = true, nameplate = true }
local initialized, petSamplesInstalled

local function accessible(frame)
    if not frame then return false end
    if frame.IsForbidden then
        local ok, forbidden = pcall(frame.IsForbidden, frame)
        if not ok or DaylightUI.IsSecret(forbidden) or forbidden then return false end
    end
    -- A plate that was recycled onto a restricted nameplate can reject region
    -- methods even before IsForbidden reports it. Its children inherit this.
    return not frame.GetEffectiveScale or pcall(frame.GetEffectiveScale, frame)
end

local tiles = P.MEDIA .. "Pattern"
local patterns = { diagonal = tiles .. "Diagonal.png", cross = tiles .. "Cross.png", dots = tiles .. "Dots.png" }
local halos = { diagonal = tiles .. "GlowDiagonal.png", cross = tiles .. "GlowCross.png", dots = tiles .. "GlowDots.png" }

local function shape(texture, offsets)
    if texture.SetVertexOffset then
        for i = 1, 4 do
            DaylightUI.SafeCall(texture.SetVertexOffset, texture, i, offsets[i], 0)
        end
    end
end

-- A texture holds at most three masks (see DaylightUI's Style.Clip). Daylight's
-- clip and angled-edge masks come first; HALO's own extra masks only take a
-- free slot, so a fourth never reaches AddMaskTexture.
local MASK_LIMIT = 3
local function addMask(texture, mask)
    local ok, count = pcall(texture.GetNumMaskTextures, texture)
    if ok and type(count) == "number" and count >= MASK_LIMIT then return false end
    return (pcall(texture.AddMaskTexture, texture, mask))
end
local function removeMask(texture, mask)
    if mask then pcall(texture.RemoveMaskTexture, texture, mask) end
end

-- These masks complement the actual DUI edge pixels, including its soft
-- corners. One guard texel on either side makes the area outside the native
-- fill fully transparent/opaque instead of clamping a partly faded corner.
-- Returns true while the join mask is on the fill.
local function joinMask(part, health, side, cut, under)
    local native = side and DaylightUI.Style.GetFillMask(health)
    if not native then
        if part.joinAdded then
            removeMask(part.bar:GetStatusBarTexture(), part.join)
            part.joinAdded = nil
        end
        return false
    end
    local mask = part.join
    if not mask then mask = part.bar:CreateMaskTexture(); part.join = mask end
    local name = "HotJoin" .. (under and "Under" or "Slant") .. (side == "right" and "Right" or "Left")
    if part.joinName ~= name then
        mask:SetTexture(P.MEDIA .. name .. ".png", "CLAMP", "CLAMP")
        part.joinName = name
    end
    local pad = cut / 16 -- native 64 px mask is displayed at 4 * cut
    mask:ClearAllPoints()
    mask:SetPoint("TOPLEFT", native, "TOPLEFT", -pad, 0)
    mask:SetPoint("BOTTOMRIGHT", native, "BOTTOMRIGHT", pad, 0)
    if not part.joinAdded then
        part.joinAdded = addMask(part.bar:GetStatusBarTexture(), mask) or nil
    end
    return part.joinAdded == true
end

local function appearance(part, cfg, offsets)
    local c = cfg.color
    local opacity = c[4] or .65
    local path = patterns[cfg.pattern]
    -- Over filled HP, keep the health hue. In missing HP, show a translucent
    -- forecast-colored body so the extension has substance as well as a grid.
    if path and not part.extension then part.bar:SetStatusBarColor(0, 0, 0, opacity * .25)
    elseif path then part.bar:SetStatusBarColor(c[1], c[2], c[3], opacity * .45)
    else part.bar:SetStatusBarColor(c[1], c[2], c[3], opacity) end
    local fill = part.bar:GetStatusBarTexture()
    shape(fill, offsets)
    if path then
        if not part.hatch then
            part.hatch = part.bar:CreateTexture(nil, "ARTWORK", nil, 3)
            part.hatch:SetAllPoints(fill)
            part.hatch:SetHorizTile(true)
            part.hatch:SetVertTile(true)
        end
        if part.path ~= path then
            part.hatch:SetTexture(path, "REPEAT", "REPEAT")
            part.path = path
        end
        part.hatch:SetVertexColor(c[1], c[2], c[3], opacity)
        DaylightUI.Style.SameMasks(part.hatch, fill)
        shape(part.hatch, offsets)
        part.hatch:Show()
        if not part.halo then
            part.halo = part.bar:CreateTexture(nil, "ARTWORK", nil, 2)
            part.halo:SetAllPoints(fill)
            part.halo:SetHorizTile(true)
            part.halo:SetVertTile(true)
            part.halo:SetBlendMode("ADD")
        end
        local glowPath = halos[cfg.pattern]
        if part.glowPath ~= glowPath then
            part.halo:SetTexture(glowPath, "REPEAT", "REPEAT")
            part.glowPath = glowPath
        end
        -- Blurred stroke halos emit into neighboring pixels, rather than
        -- making the grid core brighter. Keep the glow inside the same edge.
        part.halo:SetVertexColor(c[1], c[2], c[3], opacity * .45)
        DaylightUI.Style.SameMasks(part.halo, fill)
        shape(part.halo, offsets)
        part.halo:Show()
    else
        if part.hatch then part.hatch:Hide() end
        if part.halo then part.halo:Hide() end
    end
    if part.extension or not path then
        if not part.shine then
            part.shine = part.bar:CreateTexture(nil, "ARTWORK", nil, 1)
            part.shine:SetAllPoints(fill)
            part.shine:SetTexture(WHITE)
            part.shine:SetBlendMode("ADD")
        end
        -- A soft specular highlight on the colored body, fading downward.
        part.shine:SetGradient("VERTICAL", CreateColor(c[1], c[2], c[3], 0),
            CreateColor(.35 + .65 * c[1], .35 + .65 * c[2], .35 + .65 * c[3], opacity * .16))
        DaylightUI.Style.SameMasks(part.shine, fill)
        shape(part.shine, offsets)
        part.shine:Show()
    elseif part.shine then part.shine:Hide() end
end

local function boundary(view)
    local window = CreateFrame("Frame", nil, view.overlay)
    window:SetClipsChildren(true)
    window:EnableMouse(false)
    local marker = { window = window }
    for i, key in ipairs({ "shadow", "line" }) do
        local texture = window:CreateTexture(nil, "OVERLAY", nil, i - 1)
        texture:SetTexture(WHITE)
        DaylightUI.Style.ClipLike(texture, view.health:GetStatusBarTexture())
        marker[key] = texture
    end
    return marker
end

local function boundaryMask(marker, mask)
    marker.masks = marker.masks or {}
    for _, key in ipairs({ "shadow", "line" }) do
        local had = marker.masks[key]
        if had ~= mask then
            removeMask(marker[key], had)
            marker.masks[key] = mask and addMask(marker[key], mask) and mask or nil
        end
    end
end

-- Clip a candidate to the side before a moving edge, in health-fill order.
-- The client resolves these anchors even when their positions are secret.
local function beforeEdge(marker, health, anchor, edge, vertical, reversed, shift)
    local window = marker.window
    window:ClearAllPoints()
    shift = shift or 0
    if vertical then
        if reversed then
            window:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
            window:SetPoint("BOTTOMRIGHT", anchor, edge .. "RIGHT", 0, shift)
        else
            window:SetPoint("BOTTOMLEFT", health, "BOTTOMLEFT", 0, 0)
            window:SetPoint("TOPRIGHT", anchor, edge .. "RIGHT", 0, shift)
        end
    elseif reversed then
        window:SetPoint("TOPLEFT", anchor, "TOP" .. edge, shift, 0)
        window:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
    else
        window:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
        window:SetPoint("BOTTOMRIGHT", anchor, "BOTTOM" .. edge, shift, 0)
    end
end

local function placeBoundary(marker, health, anchor, edge, offset, bend, vertical, reversed, color, centered)
    marker.window:SetFrameLevel(health:GetFrameLevel() + 4)
    local opacity = color[4] or .65
    marker.line:SetVertexColor(color[1], color[2], color[3], math.min(1, opacity * 1.5))
    marker.shadow:SetVertexColor(0, 0, 0, opacity * .8)
    for _, key in ipairs({ "shadow", "line" }) do
        local texture = marker[key]
        local thickness = DaylightUI.Pixel.Px(health, key == "line" and 2 or 4)
        local inset = centered and thickness / 2 * (reversed and -1 or 1) or 0
        texture:ClearAllPoints()
        if vertical then
            local end_ = reversed and "BOTTOM" or "TOP"
            texture:SetPoint(end_ .. "LEFT", anchor, edge .. "LEFT", 0, inset)
            texture:SetPoint(end_ .. "RIGHT", anchor, edge .. "RIGHT", 0, inset)
            texture:SetHeight(thickness)
            shape(texture, { 0, 0, 0, 0 })
        else
            local end_ = reversed and "LEFT" or "RIGHT"
            texture:SetPoint("TOP" .. end_, anchor, "TOP" .. edge, offset + inset, 0)
            texture:SetPoint("BOTTOM" .. end_, anchor, "BOTTOM" .. edge, offset + inset, 0)
            texture:SetWidth(thickness)
            shape(texture, { bend, 0, bend, 0 })
        end
    end
end

local function boundaries(view, side, cut, under, bend, offset, vertical, reversed, color)
    if not view.boundaries then
        view.boundaries = {}
        for i = 1, 4 do view.boundaries[i] = boundary(view) end
    end
    local first, backFirst, last, backLast = unpack(view.boundaries)
    local health, style = view.health, DaylightUI.Style
    local hp = health:GetStatusBarTexture()
    local forward, back = view.forward.bar:GetStatusBarTexture(), view.back.bar:GetStatusBarTexture()
    local lead = vertical and (reversed and "BOTTOM" or "TOP") or (reversed and "LEFT" or "RIGHT")
    local free = vertical and (reversed and "TOP" or "BOTTOM") or (reversed and "RIGHT" or "LEFT")
    local margin = DaylightUI.Pixel.Px(health, reversed and -1 or 1)
    -- The forward start vanishes once it lies inside the overflowing band.
    -- Its clip uses the same slant as the back start, avoiding an internal seam.
    beforeEdge(first, health, back, free, vertical, reversed,
        (reversed and math.min(0, bend) or math.max(0, bend)) + margin)
    local native = side and style.GetFillMask(health)
    if native then
        local mask = first.keeper
        if not mask then mask = first.window:CreateMaskTexture(); first.keeper = mask end
        mask:SetTexture(native:GetTexture(), "CLAMP", "CLAMP")
        mask:ClearAllPoints()
        mask:SetPoint("TOP" .. lead, back, "TOP" .. free, (under and 0 or bend) + margin, 0)
        mask:SetPoint("BOTTOM" .. lead, back, "BOTTOM" .. free, (under and 0 or bend) + margin, 0)
        mask:SetWidth(4 * cut)
        boundaryMask(first, mask)
    else boundaryMask(first, nil) end
    backFirst.window:ClearAllPoints()
    backFirst.window:SetAllPoints(view.back.clip)
    boundaryMask(backFirst, native)
    last.window:ClearAllPoints()
    last.window:SetAllPoints(health)
    beforeEdge(backLast, health, forward, lead, vertical, reversed)
    boundaryMask(backLast, side and style.GetFillMask(view.forward.bar) or nil)
    -- Paired clipped candidates follow min/max of the two visible pieces.
    -- Only the two outer borders survive; nothing tests or adds secret HP.
    placeBoundary(first, health, hp, lead, offset, bend, vertical, reversed, color, true)
    placeBoundary(backFirst, health, back, free, 0, bend, vertical, reversed, color, true)
    placeBoundary(last, health, forward, lead, offset, bend, vertical, reversed, color)
    placeBoundary(backLast, health, health, lead, offset, bend, vertical, reversed, color)
end

-- Forward healing extends the current fill. The back copy is visible only
-- before that fill's edge, so it contributes exactly the amount that would
-- otherwise overflow. Together they form one full-length band, even when HP
-- and max HP are secret; no health arithmetic or secret comparisons in Lua.
local function arrange(view)
    if not view.bound or (not view.own and not view.other) then return end
    local health = view.health
    if not accessible(health) then return end
    local ok, width, height = pcall(health.GetSize, health)
    if not ok or DaylightUI.IsSecret(width) or DaylightUI.IsSecret(height)
        or type(width) ~= "number" or type(height) ~= "number" or width <= 0 or height <= 0 then
        view.needsLayout = true
        view.overlay:Hide()
        return
    end
    local maximum = 100 -- Daylight's samples use a 0..100 health range.
    if not view.sample then
        local valid, value = pcall(UnitHealthMax, view.unit)
        if not valid or (not DaylightUI.IsSecret(value)
            and (type(value) ~= "number" or value <= 0)) then
            view.overlay:Hide()
            view.needsLayout = true
            return
        end
        maximum = value
    end
    local vertical = health:GetOrientation() == "VERTICAL"
    local reversed = health:GetReverseFill() == true
    local fill = health:GetStatusBarTexture()
    local style = DaylightUI.Style
    local side, cut, under = style.GetFillAngle(health)
    if vertical then side, cut, under = nil, nil, nil end
    local bend = not vertical and side and (side == "right" and cut or -cut) or 0
    if under then bend = -bend end
    -- Both slant variants stay inside the fill's rectangle: a normal cut
    -- leaves its top corner ahead, an under-cut leaves its bottom ahead.
    local offset = under and 0 or -bend
    local total = (view.own or 0) + (view.other or 0)
    local cfg = P.HotPredictionAppearance()
    view.overlay:SetFrameLevel(health:GetFrameLevel() + 1)
    local clip = view.back.clip
    clip:ClearAllPoints()
    if vertical then
        clip:SetPoint("TOPLEFT", reversed and health or fill, "TOPLEFT", 0, 0)
        clip:SetPoint("BOTTOMRIGHT", reversed and fill or health, "BOTTOMRIGHT", 0, 0)
    else
        clip:SetPoint("TOPLEFT", reversed and fill or health, "TOPLEFT", 0, 0)
        clip:SetPoint("BOTTOMRIGHT", reversed and health or fill, "BOTTOMRIGHT", 0, 0)
    end
    for i, part in ipairs(view.parts) do
        local bar = part.bar
        bar:ClearAllPoints()
        bar:SetFrameLevel(view.overlay:GetFrameLevel() + 1)
        bar:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
        if i == 1 then bar:SetReverseFill(reversed) else bar:SetReverseFill(not reversed) end
        if i == 2 then
            bar:SetPoint("TOPLEFT", health, "TOPLEFT", offset, 0)
            bar:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", offset, 0)
        elseif vertical then
            local near, far = reversed and "TOP" or "BOTTOM", reversed and "BOTTOM" or "TOP"
            bar:SetPoint(near .. "LEFT", fill, far .. "LEFT", 0, 0)
            bar:SetPoint(near .. "RIGHT", fill, far .. "RIGHT", 0, 0)
            bar:SetHeight(height)
        else
            local near, far = reversed and "RIGHT" or "LEFT", reversed and "LEFT" or "RIGHT"
            bar:SetPoint("TOP" .. near, fill, "TOP" .. far, 0, 0)
            bar:SetPoint("BOTTOM" .. near, fill, "BOTTOM" .. far, 0, 0)
            bar:SetWidth(width)
        end
        bar:SetMinMaxValues(0, maximum)
        bar:SetValue(total)
        local offsets
        if i == 1 then
            -- Keep the free edge on the same native curve as health. Extend
            -- the other two vertices behind the join and let its complementary
            -- mask select exactly the pixels the health fill does not cover.
            style.AngleFill(bar, side, cut, under)
            -- Without a free mask slot for the join, keep the vertices at the
            -- edge instead of reaching behind the health fill unmasked.
            local joined = joinMask(part, health, side, cut, under)
            local reach = joined and 4 * cut or 0
            offsets = side == "left" and { 0, 0, reach, reach } or { -reach, -reach, 0, 0 }
        else
            -- Clip the back copy against the health fill's slanted moving edge
            -- too, so the two translucent pieces meet without an overlap.
            local mask = not vertical and side and style.GetFillMask(health) or nil
            if part.healthMask ~= mask then
                local tex = bar:GetStatusBarTexture()
                removeMask(tex, part.healthMask)
                part.healthMask = mask and addMask(tex, mask) and mask or nil
            end
            offsets = { bend, 0, bend, 0 }
        end
        appearance(part, cfg, offsets)
    end
    boundaries(view, side, cut, under, bend, offset, vertical, reversed, cfg.color)
    view.needsLayout = nil
    view.overlay:Show()
end

-- A failed layout must not stick: paint() already stored the new amounts, so
-- without needsLayout its shortcut would skip every retry, while the health
-- bar's OnValueChanged hook kept raising the same error on each HP change.
-- Hide the half-built overlay, retry on the next paint and report only the
-- first failure of the session.
local reported
local function layout(view)
    local ok, err = pcall(arrange, view)
    if ok then return end
    view.needsLayout = true
    if view.overlay then pcall(view.overlay.Hide, view.overlay) end
    if not reported then
        reported = true
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) end
    end
end

local function prepare(view)
    local health = view.health
    local overlay = CreateFrame("Frame", nil, health)
    overlay:SetAllPoints(health)
    overlay:SetClipsChildren(true)
    overlay:EnableMouse(false)
    view.overlay, view.parts = overlay, {}
    for i = 1, 2 do
        local clip = CreateFrame("Frame", nil, overlay)
        clip:SetClipsChildren(true)
        clip:EnableMouse(false)
        if i == 1 then clip:SetAllPoints(health) end
        local bar = CreateFrame("StatusBar", nil, clip)
        bar:SetStatusBarTexture(WHITE)
        bar:EnableMouse(false)
        local part = { bar = bar, clip = clip, extension = i == 1 }
        view.parts[i] = part
    end
    view.forward, view.back = view.parts[1], view.parts[2]
    local function update()
        if view.health == health and view.overlay == overlay then layout(view) end
    end
    health:HookScript("OnSizeChanged", update)
    health:HookScript("OnValueChanged", update)
end

local function example(frame, view)
    local unit = view.unit
    if view.kind == "nameplate" then
        -- The Friendly page and the enemy pages all report a nil preview unit.
        if frame.friendly == true then return 14, 6 end
    elseif view.kind == "party" or view.kind == "raid" then
        if unit == "party1" or unit == "raid1" or unit == "player" then return 14, 6 end
        if unit == "party2" or unit == "raid2" then return nil, 8 end
    elseif view.kind == "external" or view.kind == "partypet" then
        return 14, 6
    else
        -- The options window's sample: show the look there even on the hostile
        -- target sample, so color and pattern can be set from any frame page.
        if frame.layerPreview then return 14, 6 end
        local sample = frame.test
        if type(sample) == "table" then
            -- Daylight's target and enemy-PvP samples explicitly carry a hostile reaction.
            if sample.reaction then
                if sample.reaction >= 5 then return 14, 6 end
            elseif sample.class or sample.you then return 14, 6 end
        elseif unit == "player" or unit == "pet" then return 14, 6 end
    end
end

local function paint(frame, view, enabled, restyle)
    if not accessible(frame) or not accessible(view.health) then return end
    local own, other
    view.sample = view.preview or (view.kind == "unit" and type(frame.test) == "table")
    if enabled and view.bound then
        if view.sample then
            own, other = example(frame, view)
        elseif view.unit then
            -- Get resolves the current occupant and checks its friendliness before
            -- reading any forecast. Aliases can change even when the token stays put.
            own, other = P.HotPrediction.Get(view.unit)
        end
    end
    if not restyle and not view.needsLayout and view.own == own and view.other == other then return end
    if not own and not other then
        view.own, view.other = nil, nil
        if view.overlay then view.overlay:Hide() end
        return
    end
    if not view.overlay then prepare(view) end
    view.own, view.other = own, other
    -- Keep the native border masks through later Daylight layouts.
    if restyle or not view.clipped then
        -- Daylight's clips claim their mask slots first; layout() puts HALO's
        -- own masks back afterwards while a slot is free.
        for _, part in ipairs(view.parts) do
            local tex = part.bar:GetStatusBarTexture()
            if part.joinAdded then removeMask(tex, part.join); part.joinAdded = nil end
            if part.healthMask then removeMask(tex, part.healthMask); part.healthMask = nil end
            DaylightUI.Style.ClipLike(tex, view.health:GetStatusBarTexture())
        end
        for _, marker in ipairs(view.boundaries or {}) do
            boundaryMask(marker, nil)
            DaylightUI.Style.ClipLike(marker.line, view.health:GetStatusBarTexture())
            DaylightUI.Style.ClipLike(marker.shadow, view.health:GetStatusBarTexture())
        end
        view.clipped = true
    end
    layout(view)
end

function P.RefreshHotPredictionDisplay(restyle)
    local enabled = P.Get("hotPrediction") ~= false
    for frame, view in pairs(views) do
        if view.bound then paint(frame, view, enabled, restyle) end
    end
end

function P.RelayoutHotPrediction(frame)
    local view = views[frame]
    if view and view.bound then paint(frame, view, P.Get("hotPrediction") ~= false, true) end
end

local function release(frame)
    local view = views[frame]
    if not view then return end
    view.bound, view.unit, view.preview, view.own, view.other = false, nil, false, nil, nil
    if view.health then bars[view.health] = nil end
    if view.overlay and accessible(frame) and accessible(view.overlay) then view.overlay:Hide() end
end

local function bind(kind, frame, health, unit, preview)
    if not accessible(frame) or not accessible(health) or (not unit and not preview) then
        release(frame)
        return
    end
    local view = views[frame] or {}
    if view.health and view.health ~= health then
        release(frame)
        view.overlay, view.parts, view.forward, view.back, view.boundaries, view.clipped = nil, nil, nil, nil, nil, nil
    end
    views[frame], bars[health] = view, view
    view.kind, view.health, view.unit, view.preview, view.bound = kind, health, unit, preview, true
    paint(frame, view, P.Get("hotPrediction") ~= false, true)
end

-- Daylight's personal health bar and attached party targets have no public frame reports.
function P.BindHotPredictionSurface(frame, health, unit, preview)
    if not frame then return end
    if not unit then release(frame); return end
    bind("external", frame, health, unit, preview)
end

local function bindReported(kind, frame, unit, preview)
    if not kinds[kind] then return end
    local health = accessible(frame) and api.GetPart(frame, "health")
    bind(kind, frame, health, unit, preview)
end

local function samplePet(owner)
    local pet = owner.pet
    if pet then
        P.BindHotPredictionSurface(pet, pet.health, pet.test and "pet" or nil, true)
    end
end

local function installPetSamples(events)
    if petSamplesInstalled then return end
    local module = DaylightUI:GetModule("UnitFrames")
    local pets = module and module.ns and module.ns.PartyPets
    if not (pets and pets.ShowSample and pets.HideSample) then return end
    petSamplesInstalled = true
    events.Hook(pets, "ShowSample", samplePet)
    events.Hook(pets, "HideSample", samplePet)
    for frame, view in pairs(views) do
        if view.preview and (view.kind == "party" or view.kind == "raid") then samplePet(frame) end
    end
end

function P.InitHotPredictionDisplay()
    local events = api.For(P.ID)
    if initialized then installPetSamples(events); return end
    initialized = true
    local healthEvents = CreateFrame("Frame")
    healthEvents:RegisterEvent("UNIT_MAXHEALTH")
    healthEvents:SetScript("OnEvent", function(_, _, unit)
        if DaylightUI.IsSecret(unit) then return end
        for _, view in pairs(views) do
            if view.bound and view.unit == unit then layout(view) end
        end
    end)
    events.On("FrameUnitChanged", bindReported)
    events.On("FrameStyled", bindReported)
    events.On("FrameRemoved", function(kind, frame) if kinds[kind] then release(frame) end end)
    P.HotPrediction.OnChanged = P.RefreshHotPredictionDisplay
    events.On("FrameMade", bindReported) -- late registration replays live and preview frames
    local function painted(frame)
        local view = views[frame]
        if view and view.bound then paint(frame, view, P.Get("hotPrediction") ~= false) end
    end
    -- A sample's reaction is assigned after FrameMade. Live plates also repaint on faction changes.
    events.Paint("nameplate", painted)
    events.Paint("unit", painted)
    installPetSamples(events)
end

-- The personal display and the small targets attached to party members are
-- built by Unit Frames without the public frame reports used above.
local unitFramesInstalled
function P.InstallHotPredictionUnitFrames()
    local mod = DaylightUI:GetModule("UnitFrames")
    local ns = mod and mod.ns
    if unitFramesInstalled or not ns then return end
    unitFramesInstalled = true
    local hooks = P.API.For(P.ID)
    local personal = ns.Personal
    if personal then
        local function bindPersonal(frame)
            if not frame or not frame.healthBar then return end
            local unit = frame.healthBar:IsShown() and "player" or nil
            local preview = frame ~= personal.frame or frame.test == true
            P.BindHotPredictionSurface(frame, frame.healthBar, unit, preview)
        end
        hooks.Hook(personal, "Shape", bindPersonal)
        hooks.Hook(personal, "FillSample", bindPersonal)
        hooks.Hook(personal, "HideSample", function() bindPersonal(personal.frame) end)
        bindPersonal(personal.frame)
    end
    local targets = ns.PartyTargets
    if targets then
        local function bindTarget(frame)
            if not frame or not frame.health then return end
            local unit = frame.unitToken
            local preview = frame.preview or frame.test ~= nil
            if preview then
                local sample = frame.test
                unit = type(sample) == "table" and type(sample.reaction) == "number"
                    and sample.reaction >= 5 and "player" or nil
            end
            P.BindHotPredictionSurface(frame, frame.health, unit, preview)
        end
        hooks.Hook(targets, "Refresh", bindTarget)
        hooks.Hook(targets, "ShowSample", function(member) bindTarget(member.ptarget) end)
        for _, frame in ipairs(targets.buttons) do bindTarget(frame) end
    end
end
