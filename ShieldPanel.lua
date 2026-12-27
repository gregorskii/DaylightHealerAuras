local _, P = ...
if P.Plugin.off then return end
local unpack = unpack or table.unpack -- luacheck: ignore 143 (plain Lua in the tests)

-- The shield's curved column, exactly as HALO's Aegis draws it (MIT, see LICENSE-HALO.txt), which
-- itself adapted the plate art and geometry from earlier MIT-licensed work. Kept apart from
-- Panel.lua (threat and mana) so the shield looks just as it did in HALO: the first plate for
-- any shield left, the full column for a fresh one even when the game hides its strength, and a
-- flash when a hidden amount changes. Only the texture paths changed (PNG copies in media).
local A = {}
P.Aegis = A
local Panel = {}
Panel.__index = Panel
local HEIGHT, WIDTH, BOW = 180, 30, 9
-- How many plates a piece this long gets: the same spacing on every piece, so a longer piece has
-- more plates, not wider gaps (an even count, so a number's gap sits centered).
-- (Style.lua sets the spacing for each Style.)
local MAX_PLATES = P.MAX_PLATES
local function PlateCount(length) return P.PlateCount(length) end
local HALF_SLOT = HEIGHT / 20 / 2
local BODY_WIDTH, FILL_MARGIN, CLIP_MARGIN = 43, 16, 24
local COLORS = {
    white  = { { 1, 1, 1 }, { .72, .72, .72 }, { 1, 1, 1 } },
    yellow = { { 1, .972, .738 }, { 1, .912, .175 }, { 1, .936, .400 } },
    orange = { { 1, .843, .685 }, { 1, .505, .010 }, { 1, .640, .280 } },
}
local PAIRS = {
    theme = { "themeShield", "themeWeak" },   -- Healer Auras: the color theme's (Look > Colors)
    ["white-yellow"] = { "white", "yellow" }, ["white-orange"] = { "white", "orange" },
    ["yellow-orange"] = { "yellow", "orange" }, ["accent-orange"] = { "accent", "orange" },
}

local function layer(plate, name, file)
    local tex = plate:CreateTexture(nil, name)
    tex:SetTexture(P.MEDIA .. file)
    tex:SetPoint("CENTER")
    return tex
end

local clipToLevel   -- below: anchors a clip to a fill

local function placeTexture(texture, w, h, widthFactor, heightFactor, tilt)
    if texture.turned then pcall(texture.SetRotation, texture, 0); texture.turned = nil end   -- Healer Auras: back from the half ring
    texture:SetSize(w * widthFactor, h * heightFactor)
    local d = tilt / (2 * h * heightFactor)
    texture:SetTexCoord(0, -d, 0, 1 - d, 1, d, 1, 1 + d)
end

function Panel:Style(side, colors)
    -- Added in Healer Auras: Daylight UI's accent color as a choice.
    local ok, r, g, b = pcall(P.API.Accent)
    if ok and type(r) == "number" then COLORS.accent = P.Panel.FromColor(r, g, b) else COLORS.accent = COLORS.white end
    COLORS.themeShield, COLORS.themeWeak = P.ThemeColor("shield"), P.ThemeColor("weak")
    self.colors = PAIRS[colors] or PAIRS.theme
    self.palette = nil
    if self.side == side then return end
    self.side = side
    -- Healer Auras: the half ring and the stack lay the plates where Layout.lua says.
    if side == "path" then return self:StylePath() end
    self.path = nil
    self:SetAxis(false)
    local dir = side == "left" and -1 or 1
    local bow = self.bow or BOW   -- Healer Auras: rounder with Roundness
    -- Healer Auras: the column's length (Length, and the outer rings) and its fill bands.
    local height = self.height or HEIGHT
    local style = P.Style()
    local art, emptyArt, glowArt, headArt = self:UseArt(style)
    local grow = style.rim and style.rim.grow or 1
    local gs = style.glowSize or 1
    local COUNT = PlateCount(height)
    self:UsePlates(COUNT)
    local slot = height / COUNT
    self.body:SetSize(BODY_WIDTH, height)
    self.frame:SetSize(68, height + 36)
    self.level:ClearAllPoints()
    self.level:SetPoint("BOTTOMLEFT", 0, slot / 2)
    self.level:SetPoint("TOPRIGHT", 0, slot / 2)
    for i, plate in ipairs(self.plates) do
        local u = 2 * (i - .5) / COUNT - 1
        local curve = 1 - u * u
        -- Healer Auras: a thin lane in a bundle, and the plate's shape from Style.
        local len, h = P.PlateSize(slot, self.width or WIDTH, style)
        if P.MajorTick(i, COUNT, style) then len = len * 2 end
        local w = style.dot and len or len * (.85 + .15 * curve)
        local tilt = dir * 4 * bow * u / height * w
        plate:SetSize(w, h)
        plate:ClearAllPoints()
        plate:SetPoint("CENTER", self.body, "CENTER", dir * bow * (curve - .5), (i - .5 - COUNT / 2) * slot)
        -- Healer Auras: the faint empty plate under it, as on the threat and mana pieces.
        local track = self.tracks[i]
        track:ClearAllPoints()
        track:SetPoint("CENTER", self.body, "CENTER", dir * bow * (curve - .5), (i - .5 - COUNT / 2) * slot)
        placeTexture(track, w, h, emptyArt.w, emptyArt.h, tilt)
        placeTexture(plate.core, w, h, art.w, art.h, tilt)
        placeTexture(plate.rim, w + grow, h + grow, art.w, art.h, tilt)
        placeTexture(plate.glow, w * gs, h * gs, glowArt.w, glowArt.h, tilt)
        -- Healer Auras: the glowing end (Comet, Dial), as in Panel.lua.
        if headArt then
            local hd = self.heads[i]
            hd:ClearAllPoints()
            hd:SetPoint("CENTER", self.body, "CENTER", dir * bow * (curve - .5), (i - .5 - COUNT / 2) * slot)
            local hl = P.PlateSize(slot, self.width or WIDTH, style)
            hd:SetSize(hl * headArt.len, (headArt.square and hl or h) * headArt.thick)
            hd:Show()
        end
    end
    if self.heads then
        for i = COUNT + 1, MAX_PLATES do self.heads[i]:Hide() end
        local c, fill = self.headClip, self.level:GetStatusBarTexture()
        c:ClearAllPoints()
        c:SetPoint("TOPRIGHT", fill, "TOPRIGHT", CLIP_MARGIN, 0)
        c:SetPoint("BOTTOMLEFT", fill, "TOPLEFT", -CLIP_MARGIN, -1.5 * slot)
    end
    self:ApplyFade()
    self.label:ClearAllPoints()
    self.label:SetPoint("TOP", self.body, "BOTTOM", -dir * bow / 2, 0)
    self:Relight()
end

function Panel:Tint(weakened)
    self.weakened = weakened
    local palette = COLORS[self.colors[weakened and 2 or 1]]
    -- Healer Auras: Gradient colors each plate by where it sits (weakened: the second color).
    if self.gradient and not weakened then
        if self.palette == self.gradient then return end
        self.palette = self.gradient
        local n = #self.plates
        for i, plate in ipairs(self.plates) do
            local pal = P.GradientAt(self.gradient, (i - .5) / n)
            plate.core:SetVertexColor(unpack(pal[1]))
            plate.rim:SetVertexColor(unpack(pal[2]))
            plate.glow:SetVertexColor(unpack(pal[3]))
        end
        return
    end
    if self.palette == palette then return end
    self.palette = palette
    if self.heads then
        local c = palette[3]
        for _, hd in ipairs(self.heads) do hd:SetVertexColor(c[1], c[2], c[3]) end
    end
    for _, plate in ipairs(self.plates) do
        plate.core:SetVertexColor(unpack(P.PaleCore(palette[1])))
        plate.rim:SetVertexColor(unpack(palette[2]))
        plate.glow:SetVertexColor(unpack(palette[3]))
    end
    local r, g, b = unpack(palette[2])
    for _, t in ipairs(self.tracks) do t:SetVertexColor(r + (1 - r) * .3, g + (1 - g) * .3, b + (1 - b) * .3) end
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

-- Healer Auras: which way the fill runs, up (a column) or to the right (a half ring or stack below
-- or above): the fill, the first plate's own fill and their clips follow.
function Panel:SetAxis(axisX)
    axisX = axisX and true or false
    if self.axisX == axisX then return end
    self.axisX = axisX
    local orient = axisX and "HORIZONTAL" or "VERTICAL"
    self.level:SetOrientation(orient)
    self.presence:SetOrientation(orient)
    self.presence:ClearAllPoints()
    if axisX then
        self.presence:SetPoint("TOPLEFT", self.body, "TOPLEFT", -FILL_MARGIN, 0)
        self.presence:SetPoint("BOTTOMRIGHT", self.body, "BOTTOMRIGHT", FILL_MARGIN, 0)
    else
        self.presence:SetPoint("BOTTOMLEFT", self.body, "BOTTOMLEFT", 0, -FILL_MARGIN)
        self.presence:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", 0, FILL_MARGIN)
    end
    self.firstClip:ClearAllPoints()
    clipToLevel(self.firstClip, self.body, self.presence, axisX)
    if self.clipped then
        local level = self.clipped
        self.clipped = nil
        self:Clip(level)
    end
end

function Panel:UsePath(path)
    self.path = path
    self.side = nil
end

-- The half ring and the stack: see Panel:ArrangePath in Panel.lua (path's fields are the same).
function Panel:StylePath()
    local path = self.path
    local axisX = path.axis == "x"
    self:SetAxis(axisX)
    local style = P.Style()
    local art, emptyArt, glowArt, headArt = self:UseArt(style)
    local grow = style.rim and style.rim.grow or 1
    local gs = style.glowSize or 1
    local n = path.count
    self:UsePlates(n)
    local slot = path.slot
    self.body:SetSize(path.w, path.h)
    self.frame:SetSize(path.w + 2 * CLIP_MARGIN, path.h + 2 * CLIP_MARGIN)
    self.level:ClearAllPoints()
    if axisX then
        self.level:SetPoint("TOPLEFT", self.body, "TOP", path.from, 0)
        self.level:SetPoint("BOTTOMRIGHT", self.body, "BOTTOM", path.to, 0)
    else
        self.level:SetPoint("BOTTOMLEFT", self.body, "LEFT", 0, path.from)
        self.level:SetPoint("TOPRIGHT", self.body, "RIGHT", 0, path.to)
    end
    local turn = P.PlaceTurned
    for i, plate in ipairs(self.plates) do
        local pt = path.points[i]
        local len, thick = P.PlateSize(slot, self.width or WIDTH, style)
        if P.MajorTick(i, n, style) then len = len * 2 end
        plate:ClearAllPoints()
        plate:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
        plate:SetSize(len, len)
        local track = self.tracks[i]
        track:ClearAllPoints()
        track:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
        turn(track, len * emptyArt.w, thick * emptyArt.h, pt.r)
        turn(plate.core, len * art.w, thick * art.h, pt.r)
        turn(plate.rim, (len + grow) * art.w, (thick + grow) * art.h, pt.r)
        turn(plate.glow, len * gs * glowArt.w, thick * gs * glowArt.h, pt.r)
        if headArt then
            local hd = self.heads[i]
            hd:ClearAllPoints()
            hd:SetPoint("CENTER", self.body, "CENTER", pt.x, pt.y)
            local hl = P.PlateSize(slot, self.width or WIDTH, style)
            turn(hd, hl * headArt.len, (headArt.square and hl or thick) * headArt.thick, pt.r)
            hd:Show()
        end
    end
    if self.heads then
        for i = n + 1, MAX_PLATES do self.heads[i]:Hide() end
        local c, fill = self.headClip, self.level:GetStatusBarTexture()
        c:ClearAllPoints()
        if axisX then
            c:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, CLIP_MARGIN)
            c:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT", -1.5 * slot, -CLIP_MARGIN)
        else
            c:SetPoint("TOPRIGHT", fill, "TOPRIGHT", CLIP_MARGIN, 0)
            c:SetPoint("BOTTOMLEFT", fill, "TOPLEFT", -CLIP_MARGIN, -1.5 * slot)
        end
    end
    self:ApplyFade()
    self.label:ClearAllPoints()
    self.label:SetPoint(path.label.anchor or "CENTER", self.body, "CENTER", path.label.x, path.label.y)
    self:Relight()
end

-- Healer Auras: how faint the empty plates are (0 hides them).
function Panel:TrackAlpha(alpha)
    self.trackA = alpha
    self.trackShown = alpha > 0
    self:ApplyFade(self.lit)
end

-- Healer Auras: the glow at strength a, times the Style's glow and the plate's fade.
local function setGlow(plate, a)
    plate.gbase = a
    plate.glow:SetAlpha(math.min(1, a * (plate.gk or 1) * (plate.f or 1)))
end

-- Healer Auras: the Style's textures (Style.lua), once per change of Style.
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
        if headArt and not self.heads then
            self.headClip = CreateFrame("Frame", nil, self.body)
            self.headClip:SetClipsChildren(true)
            local lv = self.clip:GetFrameLevel()
            if type(lv) == "number" then self.headClip:SetFrameLevel(lv + 2) end
            self.heads = {}
            for i = 1, MAX_PLATES do
                local hd = self.headClip:CreateTexture(nil, "OVERLAY")
                hd:SetBlendMode("ADD")
                self.heads[i] = hd
            end
            self.headClip:Hide()
        end
        if self.heads then
            for _, hd in ipairs(self.heads) do
                if headArt then hd:SetTexture(P.MEDIA .. headArt.file); hd:SetAlpha(headArt.alpha or 1) end
            end
            if not headArt then self.headClip:Hide() end
        end
        self.palette = nil
        if self.colors and self.tracks then self:Tint(self.weakened) end
    end
    return art, emptyArt, glowArt, headArt
end

-- Healer Auras: the glowing end rides the fill's end (Comet, Dial).
function Panel:ShowHead(amount, maximum)
    if not self.headClip then return end
    local on = self.artStyle and self.artStyle.head ~= nil and amount ~= nil and maximum ~= nil
    if on then
        on = pcall(self.level.SetMinMaxValues, self.level, 0, maximum) and pcall(self.level.SetValue, self.level, amount)
        if on and P.Number(amount) then on = amount > 0 end
    end
    self.headClip:SetShown(on and true or false)
end

-- Healer Auras: Fade (Layout), soft ends on every plate, the tail on lit plates of a plain amount.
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

-- Healer Auras: as many plates as the column's length takes (Panel.lua does the same).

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
    local rise = plate.lose:CreateAnimation("Translation")
    rise:SetOffset(0, 12)
    rise:SetDuration(.25)
    rise:SetStartDelay(.05)
    rise:SetSmoothing("OUT")
    local fade = plate.lose:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetDuration(.25)
    fade:SetStartDelay(.05)
    plate.lose:SetScript("OnFinished", function() plate.state = "off"; plate:Hide() end)
    setPlate(plate, "off")
    return plate
end

local function makeLevel(parent, bottom, top)
    local level = CreateFrame("StatusBar", nil, parent)
    level:SetPoint("BOTTOMLEFT", 0, bottom)
    level:SetPoint("TOPRIGHT", 0, top)
    level:SetOrientation("VERTICAL")
    level:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    level:SetStatusBarColor(0, 0, 0, 0)
    return level
end

-- axisX (Healer Auras): a piece that fills left to right (the half ring or stack, below or above).
clipToLevel = function(clip, body, level, axisX)
    -- Anchor to the fill before assigning a protected value. Lua never reads its height.
    if axisX then
        clip:SetPoint("TOPLEFT", body, "TOPLEFT", -FILL_MARGIN, CLIP_MARGIN)
        clip:SetPoint("BOTTOMRIGHT", level:GetStatusBarTexture(), "BOTTOMRIGHT", 0, -CLIP_MARGIN)
    else
        clip:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", -CLIP_MARGIN, -FILL_MARGIN)
        clip:SetPoint("TOPRIGHT", level:GetStatusBarTexture(), "TOPRIGHT", CLIP_MARGIN, 0)
    end
    clip:SetClipsChildren(true)
end

function A.NewPanel(parent)
    local panel = setmetatable({ plates = {}, count = 0 }, Panel)
    panel.frame = CreateFrame("Frame", nil, parent)
    panel.frame:SetSize(68, 216)  -- Room for the exterior glow, rising plates and the number.
    panel.body = CreateFrame("Frame", nil, panel.frame)
    panel.body:SetSize(BODY_WIDTH, HEIGHT)
    panel.body:SetPoint("CENTER", 0, 6)
    -- Equal height bands, with the cutoff advancing one plate per twentieth.
    panel.level = makeLevel(panel.body, HALF_SLOT, HALF_SLOT)
    -- Healer Auras: the empty plates, faint, under the lit ones (Empty plates in the options).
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
    local trackLevel = panel.trackFrame:GetFrameLevel()
    if type(trackLevel) == "number" then panel.clip:SetFrameLevel(trackLevel + 1) end
    panel.presence = makeLevel(panel.body, -FILL_MARGIN, FILL_MARGIN)
    panel.firstClip = CreateFrame("Frame", nil, panel.body)
    clipToLevel(panel.firstClip, panel.body, panel.presence)
    panel.presence:SetMinMaxValues(0, 1)
    panel.presence:SetValue(0)
    panel.allPlates = {}
    for i = 1, MAX_PLATES do panel.allPlates[i] = makePlate(panel.clip) end
    panel.label = P.API.Text(panel.frame, "body", "CENTER")  -- Healer Auras: the same size as the other labels
    panel.label:SetTextColor(1, .94, .72)
    panel.label:SetShadowColor(0, 0, 0, .9)
    panel.label:SetShadowOffset(1, -1)
    panel.label:SetWordWrap(false)
    panel.label:Hide()
    panel:Style("right", "white-yellow")
    return panel
end

function Panel:Clip(level)
    if self.clipped == level then return end
    self.clipped = nil
    self.clip:ClearAllPoints()
    if level then
        clipToLevel(self.clip, self.body, level, self.axisX)
    else
        self.clip:SetAllPoints(self.body)
        self.clip:SetClipsChildren(false)
    end
    self.clipped = level
end

function Panel:Clear()
    if self.headClip then self.headClip:Hide() end
    self.trackFrame:Hide()
    self.body:SetScript("OnUpdate", nil)
    self.body:SetAlpha(1)
    self:Clip(false)
    if self.mode == "native" then self.plates[1]:SetParent(self.clip) end
    self.count, self.mode = 0, nil
    for _, plate in ipairs(self.plates) do setPlate(plate, "off") end
    self.label:Hide()
end

local function showAmount(panel, amount)
    local label = panel.label
    local suffix = panel.mode == "unknown" and "  ?" or ""
    local shown = false
    if DaylightUI.IsSecret(amount) then
        -- The native formatter returns empty text for zero without exposing the value to Lua.
        if C_StringUtil and C_StringUtil.TruncateWhenZero then
            local ok, text = pcall(C_StringUtil.TruncateWhenZero, amount)
            if ok then
                if suffix ~= "" and C_StringUtil.WrapString then
                    -- Native wrapping keeps the indicator and the amount empty together at zero.
                    local wrapped, marked = pcall(C_StringUtil.WrapString, text, "", suffix)
                    if wrapped then text = marked end
                end
                shown = pcall(label.SetText, label, text)
            end
        end
    elseif type(amount) == "number" and amount > 0 then
        -- Healer Auras: short (1.2k) in a bundle's legend.
        label:SetText((panel.short and P.Short(amount) or DaylightUI.Thousands(amount)) .. suffix)
        shown = true
    elseif amount == nil and panel.mode == "unknown" then
        label:SetText("?")
        shown = true
    end
    label:SetShown(shown)
end

function Panel:SetFill(level, amount, maximum)
    return pcall(self.Clip, self, level)
        and pcall(level.SetMinMaxValues, level, 0, maximum)
        and pcall(level.SetValue, level, amount)
end

function Panel:Unknown(amount)
    if self.mode ~= "unknown" then
        self:Clear()
        self.mode = "unknown"
    end
    showAmount(self, amount)
end

-- instant (Healer Auras): no animation, for a relight after a new layout.
function Panel:Public(amount, maximum, weakened, estimated, instant)
    if self.mode ~= "public" then self:Clear(); self.mode = "public" end
    self.last = { amount, maximum, weakened, estimated }
    self.trackFrame:SetShown(self.trackShown ~= false)
    self:Tint(weakened)
    self.body:SetAlpha(estimated and .35 or 1)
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
    showAmount(self, count > 0 and amount or nil)
end

-- Healer Auras: after a new layout (Style, size, length), light the new set of plates for what's
-- showing now, so a change shows at once instead of at the shield's next change.
function Panel:Relight()
    if self.mode == "public" and self.last then
        for _, plate in ipairs(self.allPlates) do setPlate(plate, "off") end
        self.count = 0
        local l = self.last
        self:Public(l[1], l[2], l[3], l[4], true)
    elseif self.mode == "native" then
        for i, plate in ipairs(self.allPlates) do
            if i <= #self.plates then setPlate(plate, "on"); setGlow(plate, .165) else setPlate(plate, "off") end
        end
        self.count = #self.plates
    end
end

-- Let the native status bar compute the protected fraction and clip the artwork.
function Panel:Native(amount, maximum, weakened, changed, observedMaximum, initial)
    local alreadyShown = self.mode == "native"
    if not alreadyShown then
        self:Clear()
        self.mode = "native"
    end
    self:Tint(weakened)
    local exact = (DaylightUI.IsSecret(maximum) or maximum ~= nil) and self:SetFill(self.level, amount, maximum)
    -- The starting sample is 100%, even if the client refuses it as a maximum.
    if not exact and initial then exact = self:SetFill(self.presence, amount, 1) end
    local filled = exact or ((DaylightUI.IsSecret(observedMaximum) or observedMaximum ~= nil)
        and self:SetFill(self.level, amount, observedMaximum))
    if not filled then
        self:Unknown(amount)
        return
    end
    self.trackFrame:SetShown(self.trackShown ~= false)
    -- Show the whole first plate for any positive amount, including fractional fill.
    local firstClip = self.clipped ~= self.presence and pcall(self.presence.SetValue, self.presence, amount)
        and self.firstClip or self.clip
    if self.plates[1]:GetParent() ~= firstClip then self.plates[1]:SetParent(firstClip) end
    self.body:SetAlpha(exact and 1 or .35)
    for _, plate in ipairs(self.plates) do
        setPlate(plate, "on")
        setGlow(plate, .165)
    end
    self.count = #self.plates
    if self.lit then self:ApplyFade(nil) end
    if self.headClip then self.headClip:SetShown(self.artStyle and self.artStyle.head ~= nil and self.clipped == self.level) end
    -- With opaque amounts an update can be either a gain or a hit. Flash the
    -- remaining artwork briefly without guessing which plate was struck.
    if alreadyShown and changed and DaylightUI.Motion.On() then
        local elapsed = 0
        self.body:SetScript("OnUpdate", function(body, dt)
            elapsed = elapsed + dt
            local glow = .165 + .45 * math.max(0, 1 - elapsed / .3)
            for _, plate in ipairs(self.plates) do setGlow(plate, glow) end
            if elapsed >= .3 then body:SetScript("OnUpdate", nil) end
        end)
    end
    showAmount(self, amount)
end
