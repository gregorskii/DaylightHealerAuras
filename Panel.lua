local _, P = ...
if P.Plugin.off then return end
local unpack = unpack or table.unpack -- luacheck: ignore 143 (plain Lua in the tests)

-- A curved column (left or right of the character) or arc (below it) of 20 glowing plates.
-- Adapted from HALO's Aegis display (MIT, see LICENSE-HALO.txt): the plate art, the curve and the
-- native clip that fills by a value the game hides from Lua. Added here: the arc below, a color
-- palette per panel (threat and mana have their own), and a text formatter.
local Panels = {}
P.Panel = Panels
local Panel = {}
Panel.__index = Panel

local LENGTH, WIDTH, BOW = 180, 30, 9
-- How many plates a piece this long gets: the same spacing on every piece, so a longer piece has
-- more plates, not wider gaps (an even count, so a number's gap sits centered).
-- (Style.lua sets the spacing for each Style.)
local MAX_PLATES = P.MAX_PLATES
local function PlateCount(length) return P.PlateCount(length) end
-- The arc: short plates laid end to end along a smile-shaped curve, each sheared to its slope.
local ARC_LENGTH, ARC_BOW, ARC_THICK = 300, 22, 6
local BODY_WIDTH, FILL_MARGIN, CLIP_MARGIN = 43, 16, 24

-- A lane's plate width in a bundle (Stacking: Bundle).
Panels.LANE = 11

-- core, rim, glow
Panels.COLORS = {
    white  = { { 1, 1, 1 }, { .72, .72, .72 }, { 1, 1, 1 } },
    yellow = { { 1, .972, .738 }, { 1, .912, .175 }, { 1, .936, .400 } },
    orange = { { 1, .843, .685 }, { 1, .505, .010 }, { 1, .640, .280 } },
    red    = { { 1, .62, .56 }, { .95, .18, .12 }, { 1, .30, .22 } },
    green  = { { .66, .96, .70 }, { .32, .86, .42 }, { .50, .95, .58 } },
    blue   = { { .58, .76, 1 }, { .18, .48, 1 }, { .36, .62, 1 } },
    grey   = { { .82, .82, .82 }, { .45, .45, .45 }, { .65, .65, .65 } },
}

local function layer(plate, name, file)
    local tex = plate:CreateTexture(nil, name)
    tex:SetTexture(P.MEDIA .. file)
    tex:SetPoint("CENTER")
    return tex
end

-- Sheared so each plate follows the slope of the curve (tilt: pixels its right end rises).
local function setLean(texture, lean)
    if not texture.SetVertexOffset or (texture.lean or 0) == lean then return end
    texture.lean = lean
    local d = lean / 2
    pcall(texture.SetVertexOffset, texture, 1, d, 0)    -- upper left
    pcall(texture.SetVertexOffset, texture, 3, d, 0)    -- upper right
    pcall(texture.SetVertexOffset, texture, 2, -d, 0)   -- lower left
    pcall(texture.SetVertexOffset, texture, 4, -d, 0)   -- lower right
end

-- An upright rung on an arc, like the columns' rungs: the plate art turned on its side, leaning
-- with the curve (lean: how far its top sits right of its bottom, in pixels).
-- A texture turned to any angle (the half ring and the stack): r in radians, counterclockwise.
local function placeTurned(texture, w, h, r)
    setLean(texture, 0)
    texture:SetSize(w, h)
    texture:SetTexCoord(0, 1, 0, 1)
    if texture.SetRotation then pcall(texture.SetRotation, texture, r) end
    texture.turned = r ~= 0 or nil
end
P.PlaceTurned = placeTurned
local function unturn(texture)
    if texture.turned then
        pcall(texture.SetRotation, texture, 0)
        texture.turned = nil
    end
end

local function placeRung(texture, len, thick, widthFactor, heightFactor, lean)
    unturn(texture)
    texture:SetSize(thick * heightFactor, len * widthFactor)
    texture:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0)
    setLean(texture, lean)
end

local function placeTexture(texture, w, h, widthFactor, heightFactor, tilt)
    unturn(texture)
    setLean(texture, 0)
    texture:SetSize(w * widthFactor, h * heightFactor)
    local d = tilt / (2 * h * heightFactor)
    texture:SetTexCoord(0, -d, 0, 1 - d, 1, d, 1, 1 + d)
end

function Panel:Arrange(side)
    if self.side == side then return end
    self.side = side
    if side == "path" then return self:ArrangePath() end
    self.path = nil
    local arc = side == "bottom" or side == "top"
    local flip = side == "top" and -1 or 1   -- above the character the arc curves the other way
    local length = arc and (self.arcLength or ARC_LENGTH) or (self.colLength or LENGTH)
    local bow, arcBow = self.colBow or BOW, self.arcBow or ARC_BOW   -- outer rings curve more
    local style = P.Style()
    local art, emptyArt, glowArt, headArt = self:UseArt(style)
    local COUNT = PlateCount(length)
    self:UsePlates(COUNT)
    local slot = length / COUNT
    self.slot = slot
    local grow = style.rim and style.rim.grow or 1
    local gs = style.glowSize or 1
    -- Every piece is rungs crossing its curve, as long as Plate size says (thinner in a bundle).
    local rung = self.colWidth or WIDTH
    if arc then
        self.frame:SetSize(length + 2 * CLIP_MARGIN, arcBow + rung + 40)
        self.body:SetSize(length, arcBow + rung + 4)
    else
        self.frame:SetSize(68, length + 36)
        self.body:SetSize(BODY_WIDTH, length)
    end
    self.level:ClearAllPoints()
    self.level:SetOrientation(arc and "HORIZONTAL" or "VERTICAL")
    if arc then
        -- As in HALO: equal bands, the fill running half a plate past the far end, so the cut
        -- moves one whole plate per twentieth and a full bar shows its last plate whole.
        self.level:SetPoint("BOTTOMLEFT", slot / 2, 0)
        self.level:SetPoint("TOPRIGHT", slot / 2, 0)
    else
        self.level:SetPoint("BOTTOMLEFT", 0, slot / 2)
        self.level:SetPoint("TOPRIGHT", 0, slot / 2)
    end
    local dir = side == "left" and -1 or 1
    for i, plate in ipairs(self.plates) do
        local u = 2 * (i - .5) / COUNT - 1
        local curve = 1 - u * u
        local x, y
        local place
        plate:ClearAllPoints()
        if arc then
            -- Below: ends higher than the middle, curving under the character like a smile.
            -- Above: the same arc upside down, over the character's head. Each rung stands across
            -- the curve and leans with it.
            local len, thick = P.PlateSize(slot, rung, style)
            if P.MajorTick(i, COUNT, style) then len = len * 2 end
            local slope = flip * 4 * arcBow * u / length
            local lean = -slope * len
            x, y = (i - .5 - COUNT / 2) * slot, flip * arcBow * (u * u - .5)
            plate:SetSize(thick, len)
            place = function(tex, g, glow, a)
                a = a or art
                if glow then placeRung(tex, len * gs, thick * gs, glowArt.w, glowArt.h, lean)
                else placeRung(tex, len + g, thick + g, a.w, a.h, lean) end
            end
        else
            local len, h = P.PlateSize(slot, rung, style)
            if P.MajorTick(i, COUNT, style) then len = len * 2 end
            local w = style.dot and len or len * (.85 + .15 * curve)
            local tilt = dir * 4 * bow * u / length * w
            x, y = dir * bow * (curve - .5), (i - .5 - COUNT / 2) * slot
            plate:SetSize(w, h)
            place = function(tex, g, glow, a)
                a = a or art
                if glow then placeTexture(tex, w * gs, h * gs, glowArt.w, glowArt.h, tilt)
                else placeTexture(tex, w + g, h + g, a.w, a.h, tilt) end
            end
        end
        plate:SetPoint("CENTER", self.body, "CENTER", x, y)
        local track = self.tracks[i]
        track:ClearAllPoints()
        track:SetPoint("CENTER", self.body, "CENTER", x, y)
        place(track, 0, nil, emptyArt)
        if self.predict then
            for _, part in ipairs(self.predict) do
                local t = part.tex[i]
                t:ClearAllPoints()
                t:SetPoint("CENTER", self.body, "CENTER", x, y)
                place(t, 0)
            end
        end
        place(plate.core, 0)
        place(plate.rim, grow)
        place(plate.glow, 0, true)
        -- The glowing end (Comet, Dial): a copy of every plate, bigger and brighter, in a window
        -- that rides the fill's end, so only the last plate's shows.
        if headArt then
            local h = self.heads[i]
            h:ClearAllPoints()
            h:SetPoint("CENTER", self.body, "CENTER", x, y)
            h:Show()
            local hl, ht = P.PlateSize(slot, rung, style)
            hl, ht = hl * headArt.len, (headArt.square and hl or ht) * headArt.thick
            if arc then h:SetSize(ht, hl) else h:SetSize(hl, ht) end
            h:SetTexCoord(0, 1, 0, 1)
        end
    end
    if self.heads then
        for i = #self.plates + 1, MAX_PLATES do self.heads[i]:Hide() end
        self:AnchorHead(arc, slot)
    end
    self:ApplyFade()
    self.sub:ClearAllPoints()
    self.sub:SetPoint("TOP", self.label, "BOTTOM", 0, -1)
    -- The label at the piece's top or bottom end (Labels in the options), or hidden.
    self.label:ClearAllPoints()
    local atTop = self.labels == "top"
    if arc then
        if atTop then self.label:SetPoint("BOTTOM", self.body, "TOP", 0, 2)
        else self.label:SetPoint("TOP", self.body, "BOTTOM", 0, -2) end
    elseif atTop then
        self.label:SetPoint("BOTTOM", self.body, "TOP", -dir * bow / 2, 2)
    else
        self.label:SetPoint("TOP", self.body, "BOTTOM", -dir * bow / 2, 0)
    end
    self.label:SetAlpha(self.labels == "off" and 0 or 1)
    if self.predict then self:AnchorPredict(arc, length) end
    if self.clipped then
        local level = self.clipped
        self.clipped = nil
        self:Clip(level)
    end
    self:Relight()
end

-- ---------------------------------------------------------------------------------------------
-- Heals on their way and HoT healing still to come (the tank arc): plates past the health fill in
-- their own colors. Each is a game status bar chained off the end of the one before (the health
-- fill, then the incoming heals), as long as the whole piece, so the game works out where each
-- ends even when it hides the amounts. A clip from one end to the next shows that part's plates.
-- ---------------------------------------------------------------------------------------------

local function makeLayer(parent)
    local part = { bar = CreateFrame("StatusBar", nil, parent), clip = CreateFrame("Frame", nil, parent), tex = {} }
    part.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    part.bar:SetStatusBarColor(0, 0, 0, 0)
    part.clip:SetClipsChildren(true)
    for i = 1, MAX_PLATES do
        local t = part.clip:CreateTexture(nil, "ARTWORK")
        t:SetTexture(P.MEDIA .. "plate.png")
        part.tex[i] = t
    end
    part.clip:Hide()
    return part
end

function Panel:EnablePredict()
    if self.predict then return end
    self.predict = { makeLayer(self.body), makeLayer(self.body) }   -- incoming heals, then HoTs
    local level = self.clip:GetFrameLevel()
    if type(level) == "number" then
        for _, part in ipairs(self.predict) do part.clip:SetFrameLevel(level) end
    end
    local side = self.side
    self.side, self.artStyle = nil, nil
    self:Arrange(side or "top")
end

function Panel:AnchorPredict(arc, length)
    local from = self.level:GetStatusBarTexture()
    for _, part in ipairs(self.predict) do
        local bar, clip = part.bar, part.clip
        bar:ClearAllPoints()
        clip:ClearAllPoints()
        bar:SetOrientation(arc and "HORIZONTAL" or "VERTICAL")
        if arc then
            bar:SetPoint("TOPLEFT", from, "TOPRIGHT")
            bar:SetPoint("BOTTOMLEFT", from, "BOTTOMRIGHT")
            bar:SetWidth(length)
            clip:SetPoint("TOPLEFT", from, "TOPRIGHT", 0, CLIP_MARGIN)
            clip:SetPoint("BOTTOMRIGHT", bar:GetStatusBarTexture(), "BOTTOMRIGHT", 0, -CLIP_MARGIN)
        else
            bar:SetPoint("BOTTOMLEFT", from, "TOPLEFT")
            bar:SetPoint("BOTTOMRIGHT", from, "TOPRIGHT")
            bar:SetHeight(length)
            clip:SetPoint("BOTTOMLEFT", from, "TOPLEFT", -CLIP_MARGIN, 0)
            clip:SetPoint("TOPRIGHT", bar:GetStatusBarTexture(), "TOPRIGHT", CLIP_MARGIN, 0)
        end
        from = bar:GetStatusBarTexture()
    end
end

-- incoming, hot: amounts (plain or hidden) on the health's scale; colors as { r, g, b, a }.
function Panel:Predict(incoming, hot, maximum, incomingColor, hotColor)
    local p = self.predict
    if not p then return end
    local function set(part, value, color)
        if value == nil or maximum == nil or self.mode ~= "native" then part.clip:Hide(); return end
        local ok = pcall(part.bar.SetMinMaxValues, part.bar, 0, maximum) and pcall(part.bar.SetValue, part.bar, value)
        if not ok then part.clip:Hide(); return end
        for i, t in ipairs(part.tex) do
            if i > #self.plates then
                t:Hide()
            else
                t:SetVertexColor(color[1], color[2], color[3])
                t:SetAlpha((color[4] or .75) * P.EndFade(i, #self.plates))
                t:SetShown(not (self.gap and self.gap > 0 and self.tracks[i] and not self.tracks[i]:IsShown()))
            end
        end
        part.clip:Show()
    end
    set(p[1], incoming, incomingColor)
    set(p[2], hot, hotColor)
end

-- A palette (core, rim, glow) from one color: a pale core, the color itself on the rim, a soft glow.
local made = {}
function Panels.FromColor(r, g, b)
    local key = ("%.3f,%.3f,%.3f"):format(r, g, b)
    if not made[key] then
        local function mix(t) return { r + (1 - r) * t, g + (1 - g) * t, b + (1 - b) * t } end
        made[key] = { mix(.45), { r, g, b }, mix(.25) }
    end
    return made[key]
end

-- The half ring and the stack (Layout.lua): the plates where path says, each turned to its angle.
-- path = { axis = "x" | "y", count, slot, w, h (the body), from, to (where the fill runs along the
-- axis, from the body's middle), points = { { x, y, r } } (from the body's middle; r: the rung's
-- angle), label = { x, y, anchor } }.
function Panel:UsePath(path, rung, labels)
    self.path, self.colWidth, self.labels = path, rung, labels
    self.side = nil
    self:Arrange("path")
end

function Panel:ArrangePath()
    local path = self.path
    local style = P.Style()
    local art, emptyArt, glowArt, headArt = self:UseArt(style)
    local n = path.count
    self:UsePlates(n)
    local slot = path.slot
    self.slot = slot
    local axisX = path.axis == "x"
    local grow = style.rim and style.rim.grow or 1
    local gs = style.glowSize or 1
    local rung = self.colWidth or WIDTH
    self.frame:SetSize(path.w + 2 * CLIP_MARGIN, path.h + 2 * CLIP_MARGIN)
    self.body:SetSize(path.w, path.h)
    self.level:ClearAllPoints()
    self.level:SetOrientation(axisX and "HORIZONTAL" or "VERTICAL")
    if axisX then
        self.level:SetPoint("TOPLEFT", self.body, "TOP", path.from, 0)
        self.level:SetPoint("BOTTOMRIGHT", self.body, "BOTTOM", path.to, 0)
    else
        self.level:SetPoint("BOTTOMLEFT", self.body, "LEFT", 0, path.from)
        self.level:SetPoint("TOPRIGHT", self.body, "RIGHT", 0, path.to)
    end
    for i, plate in ipairs(self.plates) do
        local pt = path.points[i]
        local len, thick = P.PlateSize(slot, rung, style)
        if P.MajorTick(i, n, style) then len = len * 2 end
        plate:ClearAllPoints()
        plate:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
        plate:SetSize(len, len)
        local function place(tex, g, glow, a)
            a = a or art
            if glow then placeTurned(tex, len * gs * glowArt.w, thick * gs * glowArt.h, pt.r)
            else placeTurned(tex, (len + g) * a.w, (thick + g) * a.h, pt.r) end
        end
        local track = self.tracks[i]
        track:ClearAllPoints()
        track:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
        place(track, 0, nil, emptyArt)
        if self.predict then
            for _, part in ipairs(self.predict) do
                local t = part.tex[i]
                t:ClearAllPoints()
                t:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
                place(t, 0)
            end
        end
        place(plate.core, 0)
        place(plate.rim, grow)
        place(plate.glow, 0, true)
        if headArt then
            local h = self.heads[i]
            h:ClearAllPoints()
            h:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
            local hl, ht = P.PlateSize(slot, rung, style)
            placeTurned(h, hl * headArt.len, (headArt.square and hl or ht) * headArt.thick, pt.r)
            h:Show()
        end
    end
    if self.heads then
        for i = n + 1, MAX_PLATES do self.heads[i]:Hide() end
        self:AnchorHead(axisX, slot)
    end
    self:ApplyFade()
    self.label:ClearAllPoints()
    local at = path.label
    self.label:SetPoint(at.anchor or "CENTER", self.body, "CENTER", at.x, at.y)
    -- The second line (the tank's name, Drink): beside the number in a stack, where under it would
    -- run into the next bar.
    self.sub:ClearAllPoints()
    if path.name and axisX then self.sub:SetPoint("LEFT", self.label, "RIGHT", 6, 0)
    elseif path.name or path.subAbove then self.sub:SetPoint("BOTTOM", self.label, "TOP", 0, 1)
    else self.sub:SetPoint("TOP", self.label, "BOTTOM", 0, -1) end
    self.label:SetAlpha(self.labels == "off" and 0 or 1)
    if self.predict then self:AnchorPredict(axisX, path.to - path.from) end
    if self.clipped then
        local level = self.clipped
        self.clipped = nil
        self:Clip(level)
    end
    self:Relight()
end

-- Its shape on the ring (Layout.lua works it out): length along the curve, how far it bows, where
-- the label goes ("bottom", "top", "off") and how long its rungs are.
function Panel:Geometry(length, bow, labels, rung)
    local key = P.StyleKey()
    if self.colLength == length and self.colBow == bow and self.labels == labels and self.colWidth == rung
        and self.styleKey == key then return end
    self.styleKey = key
    self.colLength, self.arcLength, self.colBow, self.arcBow = length, length, bow, bow
    self.labels, self.colWidth = labels, rung
    local side = self.side
    self.side = nil
    self:Arrange(side)
end

-- Its place in a stack: each ring further out (rank 2, 3) is a little longer and curves a little
-- more, so stacked pieces nest around the character instead of standing side by side. arcLength
-- follows the gap between the columns; labels is "bottom", "top" or "off".
-- bundled: the pieces on this side form one shape instead (Stacking: Bundle), each a thin lane
-- of the same length and curve.
function Panel:Ring(rank, arcLength, labels, bundled, colBowBase, arcBowBase, rung, lengthScale)
    local step = bundled and 0 or (rank or 1) - 1
    local k = lengthScale or 1
    local colLength, colBow = LENGTH * k + 26 * step, (colBowBase or BOW) + 4 * step
    local arcL, arcBow = (arcLength or ARC_LENGTH) * k + 40 * step, (arcBowBase or ARC_BOW) + 6 * step
    local colWidth, arcThick = rung or (bundled and Panels.LANE or WIDTH), ARC_THICK
    if self.colLength == colLength and self.colBow == colBow and self.arcLength == arcL
        and self.arcBow == arcBow and self.labels == labels and self.colWidth == colWidth
        and self.arcThick == arcThick then return end
    self.colLength, self.colBow, self.arcLength, self.arcBow, self.labels = colLength, colBow, arcL, arcBow, labels
    self.colWidth, self.arcThick = colWidth, arcThick
    local side = self.side
    self.side = nil
    self:Arrange(side)
end

-- palette: one of Panels.COLORS, or a name of one.
-- force: this palette even on a Gradient (grey for unknown, the stunned tank's color).
function Panel:Paint(palette, force)
    if type(palette) == "string" then palette = Panels.COLORS[palette] end
    palette = palette or Panels.COLORS.white
    self.lastPalette, self.lastForce = palette, force
    if self.gradient and not force then return self:PaintGradient() end
    if self.palette == palette then return end
    self.palette = palette
    if self.heads then
        local c = palette[3]
        for _, h in ipairs(self.heads) do h:SetVertexColor(c[1], c[2], c[3]) end
    end
    for _, plate in ipairs(self.plates) do
        plate.core:SetVertexColor(unpack(P.PaleCore(palette[1])))
        plate.rim:SetVertexColor(unpack(palette[2]))
        plate.glow:SetVertexColor(unpack(palette[3]))
    end
    -- A faint tint of the piece's own color: darkening it turned muddy on bright ground.
    local r, g, b = unpack(palette[2])
    for _, t in ipairs(self.tracks) do t:SetVertexColor(r + (1 - r) * .3, g + (1 - g) * .3, b + (1 - b) * .3) end
    -- The label in a pale tint of the piece's color.
    local c = palette[1]
    self.label:SetTextColor(.55 + .45 * c[1], .55 + .45 * c[2], .55 + .45 * c[3])
end

-- Gradient: each plate in the color for where it sits, low to high (self.gradient, from the piece).
-- It needs no amount, so it shows the same where the game hides the number.
function Panel:PaintGradient()
    if self.palette == self.gradient then return end
    self.palette = self.gradient
    local n = #self.plates
    for i, plate in ipairs(self.plates) do
        local pal = P.GradientAt(self.gradient, (i - .5) / n)
        plate.core:SetVertexColor(unpack(pal[1]))
        plate.rim:SetVertexColor(unpack(pal[2]))
        plate.glow:SetVertexColor(unpack(pal[3]))
        local r, g, b = unpack(pal[2])
        if self.tracks[i] then self.tracks[i]:SetVertexColor(r + (1 - r) * .3, g + (1 - g) * .3, b + (1 - b) * .3) end
    end
    local c = self.gradient[3][1]
    self.label:SetTextColor(.55 + .45 * c[1], .55 + .45 * c[2], .55 + .45 * c[3])
end

-- A gap in the lane, n plates tall at its middle, for its number (Numbers in a bundle: Along each
-- lane), like a label set into a chart's bar. The plates there go to a hidden holder and their
-- empty plates hide; the fill still counts them. 0 closes it.
function Panel:SetGap(n)
    n = n or 0
    if (self.gap or 0) == n then return end
    self.gap = n
    if not self.gapHolder then
        self.gapHolder = CreateFrame("Frame", nil, self.body)
        self.gapHolder:Hide()
    end
    local count = #self.plates
    local from, to = count / 2 - n / 2 + 1, count / 2 + n / 2
    for i, plate in ipairs(self.plates) do
        local inGap = n > 0 and i >= from and i <= to
        if inGap then
            plate:SetParent(self.gapHolder)
        elseif plate:GetParent() == self.gapHolder then
            plate:SetParent(self.clip)
        end
        self.tracks[i]:SetShown(not inGap)
    end
end

-- How faint the empty plates are (0 hides them).
function Panel:TrackAlpha(alpha)
    self.trackA = alpha
    self.trackShown = alpha > 0
    self:ApplyFade(self.lit)
end

-- Color by a value the game hides: each part's color curve turns it into a color without Lua
-- reading it. curves = { core, rim, glow }. Returns false when the game can't.
function Panel:PaintValue(curves, value)
    if self.gradient then self:PaintGradient(); return true end
    local colors = {}
    for i = 1, 3 do
        local ok, c = pcall(curves[i].Evaluate, curves[i], value)
        if not ok or not c then return false end
        colors[i] = c
    end
    self.palette = nil
    for _, plate in ipairs(self.plates) do
        for i, tex in ipairs({ plate.core, plate.rim, plate.glow }) do
            pcall(function() tex:SetVertexColor(colors[i]:GetRGB()) end)
        end
    end
    return true
end

-- The glow at strength a, times the Style's glow and the plate's fade.
local function setGlow(plate, a)
    plate.gbase = a
    plate.glow:SetAlpha(math.min(1, a * (plate.gk or 1) * (plate.f or 1)))
end

local function setPlate(plate, state)
    if state == plate.state then return end
    plate.state = state
    plate.appear:Stop()
    plate.lose:Stop()
    plate:SetAlpha(1)
    if state == "off" then
        plate:Hide()
    elseif state == "losing" then
        setGlow(plate, .58)
        plate:Show()
        plate.lose:Play()
    else
        plate:Show()
        if state == "appearing" then plate:SetAlpha(0); plate.appear:Play() end
    end
end


-- The Style's textures on every plate, empty plate and heal layer (once per change of Style).
function Panel:UseArt(style)
    local art, emptyArt, glowArt, headArt = P.StyleArt(style)
    if self.artStyle ~= style then
        self.artStyle = style
        local rimAlpha = style.rim and style.rim.alpha or .55
        local file = P.ArtFile(art)
        for _, plate in ipairs(self.allPlates) do
            plate.core:SetTexture(file)
            plate.rim:SetTexture(file)
            plate.glow:SetTexture(P.MEDIA .. glowArt.file)
            plate.rimA, plate.gk = rimAlpha, style.glow
        end
        for _, t in ipairs(self.allTracks) do t:SetTexture(P.ArtFile(emptyArt)) end
        if self.predict then
            for _, part in ipairs(self.predict) do
                for _, t in ipairs(part.tex) do t:SetTexture(file) end
            end
        end
        if headArt then
            self:MakeHead()
            for _, h in ipairs(self.heads) do
                h:SetTexture(P.MEDIA .. headArt.file)
                h:SetAlpha(headArt.alpha or 1)
            end
        end
        if self.headClip then self.headClip:SetShown(headArt ~= nil and self.mode ~= nil) end
        self.palette = nil
        if self.lastPalette then self:Paint(self.lastPalette, self.lastForce) end
    end
    return art, emptyArt, glowArt, headArt
end

-- The glowing end's window and its textures, made the first time a style has one.
function Panel:MakeHead()
    if self.heads then return end
    self.headClip = CreateFrame("Frame", nil, self.body)
    self.headClip:SetClipsChildren(true)
    local level = self.clip:GetFrameLevel()
    if type(level) == "number" then self.headClip:SetFrameLevel(level + 2) end
    self.heads = {}
    for i = 1, MAX_PLATES do
        local h = self.headClip:CreateTexture(nil, "OVERLAY")
        h:SetBlendMode("ADD")
        self.heads[i] = h
    end
    self.headClip:Hide()
end

-- The window rides the fill's end: the game's own bar, so it follows a hidden amount too.
function Panel:AnchorHead(arc, slot)
    local c, fill = self.headClip, self.level:GetStatusBarTexture()
    c:ClearAllPoints()
    if arc then
        c:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, CLIP_MARGIN)
        c:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT", -1.5 * slot, -CLIP_MARGIN)
    else
        c:SetPoint("TOPRIGHT", fill, "TOPRIGHT", CLIP_MARGIN, 0)
        c:SetPoint("BOTTOMLEFT", fill, "TOPLEFT", -CLIP_MARGIN, -1.5 * slot)
    end
end

-- Show the glowing end for an amount (plain: on the same bar the plates' hidden amounts use).
function Panel:ShowHead(amount, maximum)
    if not self.headClip then return end
    local on = self.artStyle and self.artStyle.head ~= nil
    if on and amount ~= nil and maximum ~= nil then
        on = pcall(self.level.SetMinMaxValues, self.level, 0, maximum) and pcall(self.level.SetValue, self.level, amount)
        if on and P.Number(amount) then on = amount > 0 end
    else
        on = false
    end
    self.headClip:SetShown(on and true or false)
end

-- Fade (Layout): soft ends on every plate and empty plate; the tail on lit plates when the amount
-- is plain (lit: how many are lit, or nil).
function Panel:ApplyFade(lit)
    self.lit = lit
    local n = #self.plates
    for i, plate in ipairs(self.plates) do
        local e = P.EndFade(i, n)
        local f = e * ((lit and i <= lit) and P.TailFade(i, lit) or 1)
        plate.f = f
        plate.core:SetAlpha(f)
        plate.rim:SetAlpha((plate.rimA or .55) * f)
        setGlow(plate, plate.gbase or .165)
        local t = self.tracks[i]
        if t then t:SetAlpha((self.trackA or .15) * e) end
    end
end

-- Use the first n of the panel's plates (and their empty plates); the rest go out of sight.
function Panel:UsePlates(n)
    if self.plates and #self.plates == n then return end
    local gap = self.gap or 0
    if gap > 0 then self:SetGap(0) end
    self.plates, self.tracks = {}, {}
    for i, plate in ipairs(self.allPlates) do
        if i <= n then
            self.plates[i], self.tracks[i] = plate, self.allTracks[i]
            self.allTracks[i]:Show()
        else
            setPlate(plate, "off")
            self.allTracks[i]:Hide()
        end
    end
    if self.predict then
        for _, part in ipairs(self.predict) do
            for i, t in ipairs(part.tex) do if i > n then t:Hide() end end
        end
    end
    self.count = math.min(self.count or 0, n)
    if gap > 0 then self:SetGap(gap) end
end

local function makePlate(parent)
    local plate = CreateFrame("Frame", nil, parent)
    plate.glow = layer(plate, "BACKGROUND", "glow.png")
    plate.glow:SetBlendMode("ADD")
    plate.rim = layer(plate, "BORDER", "plate.png")
    plate.core = layer(plate, "ARTWORK", "plate.png")
    plate.rim:SetAlpha(.55)
    plate.glow:SetAlpha(.165)
    -- Style and Fade (Style.lua): the rim's strength, the glow's, the fade, the glow before them.
    plate.rimA, plate.gk, plate.f, plate.gbase = .55, 1, 1, .165
    plate.appear = plate:CreateAnimationGroup()
    plate.reveal = plate.appear:CreateAnimation("Alpha")
    plate.reveal:SetDuration(.12)
    plate.reveal:SetFromAlpha(0)
    plate.reveal:SetToAlpha(1)
    plate.appear:SetScript("OnFinished", function() plate:SetAlpha(1); plate.state = "on" end)
    plate.lose = plate:CreateAnimationGroup()
    plate.rise = plate.lose:CreateAnimation("Translation")
    plate.rise:SetOffset(0, 12)
    plate.rise:SetDuration(.25)
    plate.rise:SetStartDelay(.05)
    plate.rise:SetSmoothing("OUT")
    local fade = plate.lose:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetDuration(.25)
    fade:SetStartDelay(.05)
    plate.lose:SetScript("OnFinished", function() plate.state = "off"; plate:Hide() end)
    setPlate(plate, "off")
    return plate
end

local function makeLevel(parent)
    local level = CreateFrame("StatusBar", nil, parent)
    level:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    level:SetStatusBarColor(0, 0, 0, 0)
    return level
end

-- Anchor the clip to the fill before handing it a hidden value: Lua never reads its size.
local function clipToLevel(clip, body, level, arc)
    if arc then
        clip:SetPoint("TOPLEFT", body, "TOPLEFT", -FILL_MARGIN, CLIP_MARGIN)
        clip:SetPoint("BOTTOMRIGHT", level:GetStatusBarTexture(), "BOTTOMRIGHT", 0, -CLIP_MARGIN)
    else
        clip:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", -CLIP_MARGIN, -FILL_MARGIN)
        clip:SetPoint("TOPRIGHT", level:GetStatusBarTexture(), "TOPRIGHT", CLIP_MARGIN, 0)
    end
    clip:SetClipsChildren(true)
end

-- side: "left", "right" or "bottom". format(amount, maximum) gives the label text for plain values.
function Panels.New(parent, side, format)
    local panel = setmetatable({ plates = {}, count = 0, format = format }, Panel)
    panel.frame = CreateFrame("Frame", nil, parent)
    panel.body = CreateFrame("Frame", nil, panel.frame)
    panel.body:SetPoint("CENTER", 0, 6)
    panel.level = makeLevel(panel.body)
    -- The empty plates: the whole shape, faint, under the lit ones, so a column or arc always
    -- reads as one piece however little of it is filled.
    panel.trackFrame = CreateFrame("Frame", nil, panel.body)
    panel.trackFrame:SetAllPoints()
    panel.allTracks = {}
    for i = 1, MAX_PLATES do
        local t = panel.trackFrame:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(P.MEDIA .. "plate.png")
        panel.allTracks[i] = t
    end
    panel.trackFrame:Hide()
    panel.clip = CreateFrame("Frame", nil, panel.body)
    panel.clip:SetAllPoints()
    local level = panel.trackFrame:GetFrameLevel()
    if type(level) == "number" then panel.clip:SetFrameLevel(level + 1) end
    panel.allPlates = {}
    for i = 1, MAX_PLATES do panel.allPlates[i] = makePlate(panel.clip) end
    panel.label = P.API.Text(panel.frame, "body", "CENTER")
    panel.label:SetTextColor(1, .94, .72)
    panel.label:SetShadowColor(0, 0, 0, .9)
    panel.label:SetShadowOffset(1, -1)
    panel.label:SetWordWrap(false)
    panel.label:Hide()
    -- A second, smaller line under the label: the tank's name, the mana forecast.
    panel.sub = P.API.Text(panel.frame, "small", "CENTER")
    panel.sub:SetPoint("TOP", panel.label, "BOTTOM", 0, -1)
    panel.sub:SetShadowColor(0, 0, 0, .9)
    panel.sub:SetShadowOffset(1, -1)
    panel.sub:SetWordWrap(false)
    panel.sub:Hide()
    panel:Arrange(side or "right")
    panel:Paint("white")
    return panel
end

function Panel:Clip(level)
    if self.clipped == level then return end
    self.clipped = nil
    self.clip:ClearAllPoints()
    if level then
        local axisX = self.side == "bottom" or self.side == "top" or (self.side == "path" and self.path and self.path.axis == "x")
        clipToLevel(self.clip, self.body, level, axisX)
    else
        self.clip:SetAllPoints(self.body)
        self.clip:SetClipsChildren(false)
    end
    self.clipped = level
end

function Panel:Clear()
    if self.headClip then self.headClip:Hide() end
    if self.predict then for _, part in ipairs(self.predict) do part.clip:Hide() end end
    self.trackFrame:Hide()
    self.sub:Hide()
    self.body:SetScript("OnUpdate", nil)
    self.body:SetAlpha(1)
    self:Clip(false)
    self.count, self.mode = 0, nil
    for _, plate in ipairs(self.plates) do setPlate(plate, "off") end
    self.label:Hide()
end

function Panel:Text(text)
    if P.IsSecret(text) then
        -- A hidden string from the game's formatter: it can be shown, never tested.
        self.label:SetShown(pcall(self.label.SetText, self.label, text))
    elseif type(text) == "string" and text ~= "" then
        self.label:SetText(text)
        self.label:Show()
    else
        self.label:Hide()
    end
end

-- The second line (plain text only), or nil to hide it.
function Panel:SubText(text, r, g, b)
    if type(text) == "string" and text ~= "" and not P.IsSecret(text) then
        self.sub:SetText(text)
        if r then self.sub:SetTextColor(r, g, b) else self.sub:SetTextColor(.75, .78, .82) end
        self.sub:Show()
    else
        self.sub:Hide()
    end
end

-- A plain amount: whole plates, lit or lost one by one (fading upward, as in HALO).
-- instant: no animation (a relight after a new layout).
function Panel:Public(amount, maximum, instant)
    if self.mode ~= "public" then self:Clear(); self.mode = "public" end
    self.lastAmount, self.lastMax = amount, maximum
    self.trackFrame:SetShown(self.trackShown ~= false)
    local count = 0
    if amount > 0 and maximum > 0 then
        local n = #self.plates
        count = math.max(1, math.min(n, math.ceil(n * amount / maximum - 1e-9)))
    end
    local motion = not instant and DaylightUI.Motion.On()
    local glow = count <= #self.plates / 2 and .124 or .165
    for i, plate in ipairs(self.plates) do
        if plate.state ~= "losing" then setGlow(plate, glow) end
        if i > self.count and i <= count then
            plate.reveal:SetStartDelay((i - self.count - 1) * .3 / #self.plates)
            setPlate(plate, motion and i > 1 and "appearing" or "on")
        elseif i <= self.count and i > count then
            setPlate(plate, motion and "losing" or "off")
        end
    end
    self.count = count
    self:ApplyFade(count)
    self:ShowHead(amount, maximum)
    self:Text(count > 0 and self.format and self.format(amount, maximum) or nil)
end

-- A hidden amount: the game's own status bar works out the fraction, and the plates are clipped
-- at its edge. Returns false when the game refuses the value.
function Panel:Native(amount, maximum, text)
    if self.mode ~= "native" then self:Clear(); self.mode = "native" end
    local ok = pcall(self.Clip, self, self.level)
        and pcall(self.level.SetMinMaxValues, self.level, 0, maximum)
        and pcall(self.level.SetValue, self.level, amount)
    if not ok then self:Clear(); return false end
    self.trackFrame:SetShown(self.trackShown ~= false)
    for _, plate in ipairs(self.plates) do
        setPlate(plate, "on")
        setGlow(plate, .165)
    end
    self.count = #self.plates
    if self.lit then self:ApplyFade(nil) end
    self:ShowHead(amount, maximum)
    self:Text(text)
    return true
end

-- After a new layout (Style, size, length): light the new set of plates for what's showing now, so
-- a change shows at once instead of at the next change of the amount.
function Panel:Relight()
    if self.mode == "public" and self.lastAmount then
        for _, plate in ipairs(self.allPlates) do setPlate(plate, "off") end
        self.count = 0
        self:Public(self.lastAmount, self.lastMax, true)
    elseif self.mode == "native" then
        for i, plate in ipairs(self.allPlates) do
            setPlate(plate, i <= #self.plates and "on" or "off")
            if i <= #self.plates then setGlow(plate, .165) end
        end
        self.count = #self.plates
    end
end

-- Glow strength on top of the usual: a pulse for danger, or brighter while mana regenerates.
function Panel:Glow(alpha)
    for _, plate in ipairs(self.plates) do
        if plate.state == "on" or plate.state == "appearing" then setGlow(plate, alpha) end
    end
end

-- Show either amount: plain numbers by plates, hidden ones through the native clip.
function Panel:Show(amount, maximum, text)
    -- forceNative: always the game's fill (the tank arc with heals on it), so the heal layers start
    -- exactly where the health ends, not at a whole plate.
    local plain = not self.forceNative and P.Number(amount) and P.Number(maximum)
    if plain then
        self:Public(amount, maximum)
        if text then self:Text(text) end
        return true
    end
    if amount == nil or maximum == nil then self:Clear(); return false end
    return self:Native(amount, maximum, text)
end
