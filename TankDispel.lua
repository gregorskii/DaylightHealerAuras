local _, P = ...
if P.Plugin.off then return end

-- Tank needs a dispel: when the tank is stunned, feared, asleep, polymorphed or charmed by
-- something you can remove, a big icon of it pops up beside the tank's arc, ringed and glowing in
-- its debuff color, with DISPEL under it (and a sound as it shows). The second tank gets its own.
--
-- How it's allowed to work in a fight: the game hides debuff details from add-ons then, so the
-- icon is the game's own aura display (an AuraContainer) on the tank, told to show only crowd
-- control (the game's CROWD_CONTROL filter) of the debuff types your cleanses remove. Nothing here
-- reads a debuff. Who the tank is is set between fights.
--
-- Settings: tank.dispel (on), tank.dispelSound (on). Needs the Tank piece on, and your being a
-- healer (or Show when I'm not healing, in the Cleanse card).

P.defaults.tank.dispel = true
P.defaults.tank.dispelSound = true

local Read, Bool = P.Read, P.Bool
local SIZE = 60
local KINDS = { "Disease", "Poison", "Curse", "Magic" }   -- the last drawn on top
local FILTER = "HARMFUL|CROWD_CONTROL"
local alerts = {}          -- [piece] = { frame, container, slots = { [kind] = key }, unit, sample }
local lastSound = 0
P.tankDispelLit = 0        -- icons the game made and we dressed, for /dui aura debug
P.tankDispelErr = nil

local function KindColor(kind)
    return (P.CleanseKindColor and P.CleanseKindColor(kind)) or { 1, 1, 1 }
end

-- Dress the game's aura button as it's made (after that it's off limits to add-ons).
local function Decorate(ab, frame, kind)
    P.tankDispelLit = P.tankDispelLit + 1
    ab:ClearAllPoints()
    ab:SetAllPoints(frame)
    pcall(ab.EnableMouse, ab, false)
    pcall(ab.SetCancelAuraButtons, ab, nil)
    local c = KindColor(kind)
    -- A glow behind, pulsing.
    local glow = ab:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("TOPLEFT", -10, 10)
    glow:SetPoint("BOTTOMRIGHT", 10, -10)
    glow:SetColorTexture(c[1], c[2], c[3], .45)
    if glow.CreateAnimationGroup then
        local ag = glow:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local a = ag:CreateAnimation("Alpha")
        a:SetFromAlpha(.15)
        a:SetToAlpha(.75)
        a:SetDuration(.35)
        pcall(ag.Play, ag)
    end
    local icon = ab:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", -3, 3)
    icon:SetTexCoord(.08, .92, .08, .92)
    pcall(ab.SetIcon, ab, icon)
    local colors
    if type(CreateColor) == "function" then colors = { [kind] = CreateColor(c[1], c[2], c[3], 1) } end
    local style = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset
    for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = ab:CreateTexture(nil, "OVERLAY")
        t:SetPoint(edge[1], ab, edge[1])
        t:SetPoint(edge[2], ab, edge[2])
        if edge[1]:sub(1, 3) == edge[2]:sub(1, 3) then t:SetHeight(3) else t:SetWidth(3) end
        t:SetColorTexture(1, 1, 1, 1)
        pcall(ab.AddDispelTypeTexture, ab, t, { showWhenHarmful = true, showWhenHelpful = false,
            showWithoutDispelType = false, style = style, customDispelColorMap = colors })
    end
    local word = ab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    word:SetPoint("TOP", ab, "BOTTOM", 0, -2)
    word:SetText("DISPEL")
    word:SetTextColor(c[1], c[2], c[3])
    local font, _, flags = word:GetFont()
    if font then word:SetFont(font, 14, flags or "OUTLINE") end
    -- A sound as it pops up (a hook set now, while the button is still ours).
    pcall(ab.HookScript, ab, "OnShow", function()
        if not P.Get("tank.dispelSound") then return end
        local now = GetTime()
        if now - lastSound < 3 then return end
        lastSound = now
        local kit = SOUNDKIT and SOUNDKIT.RAID_WARNING
        if kit then pcall(PlaySound, kit, "Master") end
    end)
end

-- Beside the tank's arc, on its outer side.
local OUT = { above = { 0, 1 }, below = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }
local function Place(a, piece)
    local host = _G[piece == "tank2" and "DaylightHealerAuraTank2" or "DaylightHealerAuraTank"] or P.Center
    local o = OUT[P.PositionOf and P.PositionOf(piece) or "above"] or OUT.above
    a.frame:ClearAllPoints()
    a.frame:SetPoint("CENTER", host, "CENTER", o[1] * (SIZE + 14), o[2] * (SIZE + 14))
end

local function Alert(piece)
    if alerts[piece] then return alerts[piece] end
    -- A secure button, so a click casts in a fight; the game's icon inside it lets clicks through.
    local f = CreateFrame("Button", piece == "tank2" and "DaylightHealerAuraTank2Dispel" or "DaylightHealerAuraTankDispel", UIParent, "SecureActionButtonTemplate")
    f:SetSize(SIZE, SIZE)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    for k, v in pairs({ useOnKeyDown = false, checkselfcast = false, checkfocuscast = false, checkmouseovercast = false }) do
        f:SetAttribute(k, v)
    end
    f:SetFrameStrata("MEDIUM")
    local a = { frame = f, slots = {} }
    -- The sample shown in /dui unlock and the Test frame.
    local s = f:CreateTexture(nil, "ARTWORK")
    s:SetAllPoints()
    s:SetTexture(136071)   -- a polymorph icon
    s:SetTexCoord(.08, .92, .08, .92)
    s:Hide()
    a.sample = s
    local ok, c = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate")
    if ok and type(c) == "table" and type(c.AddAuraSlot) == "function" then
        c:SetAllPoints(f)
        pcall(c.EnableMouse, c, false)
        a.container = c
    else
        a.container = false
    end
    alerts[piece] = a
    return a
end

-- What a click casts, on whom (nothing while it's only a sample).
local function Arm(a, unit, plan)
    for button = 1, 2 do
        local p = unit and plan[button]
        a.frame:SetAttribute("*type" .. button, p and "spell" or nil)
        a.frame:SetAttribute("*spell" .. button, p and p.name or nil)
    end
    a.frame:SetAttribute("unit", unit)
end

local function Off(a)
    if not a then return end
    Arm(a, nil, {})
    if a.container then pcall(a.container.SetEnabled, a.container, false) end
    a.sample:Hide()
    a.frame:Hide()
    a.unit = nil
end

-- Set up for who's tanking now. Only between fights (a fight waits for its end).
P.tankDispelWhy = "not set up yet"
function P.TankDispelUpdate()
    if type(IsLoggedIn) == "function" and not Bool(Read(IsLoggedIn)) then return end
    if P.Fighting() then P.tankDispelWhy = "waiting for the fight to end"; return end
    local plan, kinds = P.CleansePlan()
    local want = P.Get("tank.enabled") ~= false and P.Get("tank.dispel") ~= false
        and (P.Healing() or P.Get("offspec.cleanse")) and next(kinds) ~= nil
    for _, piece in ipairs({ "tank", "tank2" }) do
        local M = piece == "tank2" and P.Tank2 or P.Tank
        local unit = want and (piece == "tank" or P.Get("tank2.enabled") ~= false) and M and M.Unit and M.Unit() or nil
        local sample = want and P.Unlocked() and piece == "tank"
        if not (unit or sample) then
            Off(alerts[piece])
        else
            local a = Alert(piece)
            Place(a, piece)
            a.frame:Show()
            a.sample:SetShown(sample and true or false)
            Arm(a, not sample and unit or nil, plan)
            local c = a.container
            if c then
                for _, kind in ipairs(KINDS) do
                    local key = "HA_TANKCC_" .. piece .. "_" .. kind
                    local on = kinds[kind] ~= nil and not sample
                    if on and not a.slots[kind] then
                        local frame = a.frame
                        local ok, err = pcall(c.AddAuraSlot, c, key, FILTER, { sortMethod = 0, sortDirection = 0,
                            candidateFilters = { includeDispelTypes = { [kind] = true }, excludeSpellIDs = {} },
                            initializeFrame = function(ab) if not P.Fighting() then Decorate(ab, frame, kind) end end })
                        if ok then a.slots[kind] = key else P.tankDispelErr = tostring(err) end
                    end
                    if a.slots[kind] then pcall(c.SetAuraSlotEnabled, c, key, on) end
                end
                if unit and not sample then
                    if a.unit ~= unit then pcall(c.SetUnit, c, unit); a.unit = unit end
                    pcall(c.SetEnabled, c, true)
                    pcall(c.Show, c)
                else
                    pcall(c.SetEnabled, c, false)
                end
            end
        end
    end
    if not want then
        P.tankDispelWhy = "off (needs the Tank piece, Tank > Dispel alert, a cleanse spell, and healing or Show when I'm not healing)"
    elseif alerts.tank and alerts.tank.container == false then
        P.tankDispelWhy = "this game version has no aura display for add-ons"
    else
        P.tankDispelWhy = ("watching %s"):format(tostring((alerts.tank and alerts.tank.unit) or "no tank yet"))
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
    "PLAYER_ROLES_ASSIGNED", "PLAYER_FOCUS_CHANGED", "CHARACTER_POINTS_CHANGED" }) do
    pcall(events.RegisterEvent, events, e)
end
local function Update() pcall(P.TankDispelUpdate) end
events:SetScript("OnEvent", function(_, event)
    Update()
    if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then C_Timer.After(3, Update) end
end)
P.API.For(P.ID).On("UnlockChanged", Update)
