local _, P = ...
if P.Plugin.off then return end

-- Tank needs a dispel: when the tank is stunned, feared, asleep, polymorphed or charmed by
-- something you can remove, a big icon of it pops up beside the tank's arc, ringed and glowing in
-- its debuff color, with its type (MAGIC, DISEASE...) and the click that removes it under it (and a sound as it shows). The second tank gets its own.
--
-- How it's allowed to work in a fight: the game hides debuff details from add-ons then, so the
-- icon is the game's own aura display (an AuraContainer) on the tank, told to show only crowd
-- control (the game's CROWD_CONTROL filter) of the debuff types your cleanses remove. Nothing here
-- reads a debuff. Who the tank is is set between fights.
--
-- Solo, the same spot shows any debuff on you that you can remove (not only crowd control: you
-- can't dispel yourself out of a stun), and a click casts it on you.
--
-- Settings: tank.dispel (on), tank.dispelSolo (on), tank.dispelSound (on). Needs the Tank piece on, and your being a
-- healer (or Show when I'm not healing, in the Cleanse card).

P.defaults.tank.dispel = true
P.defaults.tank.dispelSound = true
P.defaults.tank.dispelSolo = true

local Read, Bool = P.Read, P.Bool
local SIZE = 60
local KINDS = { "Disease", "Poison", "Curse", "Magic" }   -- the last drawn on top
local FILTER = "HARMFUL|CROWD_CONTROL"
local SOLO_FILTER = "HARMFUL"
local alerts = {}          -- [piece] = { frame, container, slots = { [key] = true }, unit, sample }
local lastSound = 0
P.tankDispelLit = 0        -- icons the game made and we dressed, for /dui aura debug
P.tankDispelErr = nil

local function KindColor(kind)
    return (P.CleanseKindColor and P.CleanseKindColor(kind)) or { 1, 1, 1 }
end

-- Dress the game's aura button as it's made (after that it's off limits to add-ons).
local KIND_WORD = { Magic = "MAGIC", Disease = "DISEASE", Poison = "POISON", Curse = "CURSE" }
local function Decorate(ab, frame, kind, button)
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
        local fade = ag:CreateAnimation("Alpha")
        fade:SetFromAlpha(.15)
        fade:SetToAlpha(.75)
        fade:SetDuration(.35)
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
    -- What it is, in its color (so magic and disease read apart at a glance), and which click
    -- removes it: left and right click cast different cleanses.
    word:SetText(KIND_WORD[kind] or "DISPEL")
    word:SetTextColor(c[1], c[2], c[3])
    local font, _, flags = word:GetFont()
    if font then word:SetFont(font, 14, flags or "OUTLINE") end
    local how = ab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    how:SetPoint("TOP", word, "BOTTOM", 0, -1)
    how:SetText(button == 2 and "right-click" or "click")
    how:SetTextColor(.85, .85, .85)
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

-- The tank's number and name on the ring, as a box in UIParent's units ({ left, right, top,
-- bottom }), or nil when neither shows.
local function Scale(f)
    local ui = P.Number(Read(UIParent.GetEffectiveScale, UIParent)) or 1
    return (P.Number(Read(f.GetEffectiveScale, f)) or ui) / ui
end
local function TextBox(piece)
    local M = piece == "tank2" and P.Tank2 or P.Tank
    local p = M and M._panel
    if not p then return nil end
    local box
    for _, fs in ipairs({ p.label, p.sub }) do
        local text = fs and Read(fs.GetText, fs)
        local shown = fs and Bool(Read(fs.IsVisible, fs)) and (P.Number(Read(fs.GetAlpha, fs)) or 1) > 0
        if shown and text ~= nil and (P.IsSecret(text) or text ~= "") then
            local s = Scale(fs)
            local l, r = P.Number(Read(fs.GetLeft, fs)), P.Number(Read(fs.GetRight, fs))
            local t, b = P.Number(Read(fs.GetTop, fs)), P.Number(Read(fs.GetBottom, fs))
            if l and r and t and b then
                l, r, t, b = l * s, r * s, t * s, b * s
                box = box and { math.min(box[1], l), math.max(box[2], r), math.max(box[3], t), math.min(box[4], b) }
                    or { l, r, t, b }
            end
        end
    end
    return box
end
P.TankTextBox = TextBox

local function Host(piece)
    return _G[piece == "tank2" and "DaylightHealerAuraTank2" or "DaylightHealerAuraTank"] or P.Center
end
-- The host's middle in UIParent's units.
local function HostCenter(host)
    local ok, x, y = pcall(host.GetCenter, host)
    x, y = ok and P.Number(x), ok and P.Number(y)
    if not (x and y) then return nil end
    local s = Scale(host)
    return x * s, y * s
end

-- Beside the tank's arc, on its outer side, and past the tank's number and name, so a click on
-- the name targets the tank (the name button) rather than dispelling them.
local OUT = { above = { 0, 1 }, below = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }
local PAD = 6
local function Place(a, piece)
    local host = Host(piece)
    local side = P.PositionOf and P.PositionOf(piece) or "above"
    local o = OUT[side] or OUT.above
    local dx, dy = o[1] * (SIZE + 14), o[2] * (SIZE + 14)
    local box, hx, hy = TextBox(piece), HostCenter(host)
    if box and hx then
        local half = SIZE / 2 + PAD
        if o[2] > 0 then dy = math.max(dy, box[3] + half - hy)
        elseif o[2] < 0 then dy = math.min(dy, box[4] - half - hy)
        elseif o[1] > 0 then dx = math.max(dx, box[2] + half - hx)
        else dx = math.min(dx, box[1] - half - hx) end
    end
    a.frame:ClearAllPoints()
    a.frame:SetPoint("CENTER", host, "CENTER", dx, dy)
    a.offset = { dx, dy }
end

-- The tank's name (and number) on the ring: a click targets the tank. Our own secure button over
-- the text, set between fights. It takes the mouse while the text shows, and for a whole fight as
-- it starts (a piece shown only in fights appears then).
local names = {}   -- [piece] = { frame, unit, box }
P.tankNames = names
local function NameButton(piece)
    if names[piece] then return names[piece] end
    local f = CreateFrame("Button", piece == "tank2" and "DaylightHealerAuraTank2Name" or "DaylightHealerAuraTankName", UIParent, "SecureActionButtonTemplate")
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetAttribute("useOnKeyDown", false)
    f:SetAttribute("*type1", "target")
    f:SetAttribute("*type2", "target")
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(5)   -- under the dispel alert, should the two ever meet
    names[piece] = { frame = f }
    return names[piece]
end
local function NameGate(n, fight)
    if not n or (InCombatLockdown and InCombatLockdown()) then return end
    local f = n.frame
    local seen = P.Number(Read(f.GetEffectiveAlpha, n.text or f))
    local on = n.unit ~= nil and n.box ~= nil and (fight or seen == nil or seen > 0)
    pcall(f.EnableMouse, f, on and true or false)
    n.mouse = on and true or false
end
local function NameUpdate(piece, unit)
    local box = unit and TextBox(piece)
    local n = names[piece]
    if not (unit and box) and not n then return end
    n = n or NameButton(piece)
    local host = Host(piece)
    local hx, hy = HostCenter(host)
    n.unit, n.box = unit, (box and hx) and box or nil
    n.frame:SetAttribute("unit", unit)
    if n.box then
        n.frame:ClearAllPoints()
        n.frame:SetPoint("CENTER", host, "CENTER", (box[1] + box[2]) / 2 - hx, (box[3] + box[4]) / 2 - hy)
        n.frame:SetSize(box[2] - box[1] + 8, box[3] - box[4] + 6)
        n.frame:Show()
    end
    local M = piece == "tank2" and P.Tank2 or P.Tank
    n.text = M and M._panel and M._panel.sub
    NameGate(n, false)
end

local function Alert(piece)
    if alerts[piece] then return alerts[piece] end
    -- A secure button, so a click casts in a fight; the game's icon inside it lets clicks through.
    -- (A secure button inside the game's icon instead, there only with the icon, didn't cast.)
    local f = CreateFrame("Button", piece == "tank2" and "DaylightHealerAuraTank2Dispel" or "DaylightHealerAuraTankDispel", UIParent, "SecureActionButtonTemplate")
    f:SetSize(SIZE, SIZE)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    for k, v in pairs({ useOnKeyDown = false, checkselfcast = false, checkfocuscast = false, checkmouseovercast = false }) do
        f:SetAttribute(k, v)
    end
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(20)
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

-- Whether the button takes the mouse. The game won't let an add-on change that in a fight, so: in
-- one, always (a debuff can land any moment); between fights, only while the unit has a debuff
-- you can remove (readable then), so with nothing to dispel nothing's in the way of the mouse.
local function Removable(unit, kinds)
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if type(get) ~= "function" then return true end
    for i = 1, 40 do
        local ok, aura = pcall(get, unit, i, "HARMFUL")
        if not ok then return true end           -- unreadable: keep it clickable
        if type(aura) ~= "table" then return false end
        local kind = aura.dispelName
        if P.IsSecret(kind) then return true end
        if kind and kinds[kind] then return true end
    end
    return false
end
local function Gate(a, kinds, fight)
    if not a or (InCombatLockdown and InCombatLockdown()) then return end
    local on = a.unit ~= nil and (fight or Removable(a.unit, kinds or {}))
    pcall(a.frame.EnableMouse, a.frame, on and true or false)
    a.mouse = on and true or false
end

local function Off(a)
    if not a then return end
    Arm(a, nil, {})
    if a.container then pcall(a.container.SetEnabled, a.container, false) end
    a.sample:Hide()
    a.frame:Hide()
    a.unit = nil
end

-- Whether the alert shows your own debuffs solo (the cleanse squares then leave out their solo one).
function P.TankDispelSolo()
    return P.Get("tank.enabled") ~= false and P.Get("tank.dispel") ~= false and P.Get("tank.dispelSolo") ~= false
end

-- Set up for who's tanking now. Only between fights (a fight waits for its end).
P.tankDispelWhy = "not set up yet"
function P.TankDispelUpdate()
    if type(IsLoggedIn) == "function" and not Bool(Read(IsLoggedIn)) then return end
    if P.Fighting() then P.tankDispelWhy = "waiting for the fight to end"; return end
    -- The name buttons, whatever the dispel alert's settings.
    for _, piece in ipairs({ "tank", "tank2" }) do
        local M = piece == "tank2" and P.Tank2 or P.Tank
        local on = P.Get("tank.enabled") ~= false and (piece == "tank" or P.Get("tank2.enabled") ~= false)
        local unit = on and M and M.Unit and M.Unit() or nil
        pcall(NameUpdate, piece, unit)
    end
    local plan, kinds = P.CleansePlan()
    local solo = not Bool(Read(IsInGroup))
    local want = P.Get("tank.enabled") ~= false and P.Get("tank.dispel") ~= false
        and (P.Healing() or P.Get("offspec.cleanse")) and next(kinds) ~= nil
    for _, piece in ipairs({ "tank", "tank2" }) do
        local M = piece == "tank2" and P.Tank2 or P.Tank
        local unit = want and (piece == "tank" or P.Get("tank2.enabled") ~= false) and M and M.Unit and M.Unit() or nil
        if want and solo then unit = (piece == "tank" and P.Get("tank.dispelSolo") ~= false) and "player" or nil end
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
                -- One slot per kind and filter: crowd control on the tank, anything removable on you solo.
                for _, mode in ipairs({ { "HA_TANKCC_", FILTER, not solo }, { "HA_SELF_", SOLO_FILTER, solo } }) do
                    for _, kind in ipairs(KINDS) do
                        local key = mode[1] .. piece .. "_" .. kind
                        local on = kinds[kind] ~= nil and not sample and mode[3]
                        if on and not a.slots[key] then
                            local ok, err = pcall(c.AddAuraSlot, c, key, mode[2], { sortMethod = 0, sortDirection = 0,
                                candidateFilters = { includeDispelTypes = { [kind] = true }, excludeSpellIDs = {} },
                                initializeFrame = function(ab) if not P.Fighting() then Decorate(ab, a.frame, kind, kinds[kind]) end end })
                            if ok then a.slots[key] = true else P.tankDispelErr = tostring(err) end
                        end
                        if a.slots[key] then pcall(c.SetAuraSlotEnabled, c, key, on and true or false) end
                    end
                end
                if unit and not sample then
                    if a.unit ~= unit then pcall(c.SetUnit, c, unit); a.unit = unit end
                    pcall(c.SetEnabled, c, true)
                    pcall(c.Show, c)
                else
                    pcall(c.SetEnabled, c, false)
                end
            end
            if sample then a.unit = nil end
            Gate(a, kinds)
        end
    end
    if not want then
        P.tankDispelWhy = "off (needs the Tank piece, Tank > Dispel alert, a cleanse spell, and healing or Show when I'm not healing)"
    elseif alerts.tank and alerts.tank.container == false then
        P.tankDispelWhy = "this game version has no aura display for add-ons"
    else
        local u = alerts.tank and alerts.tank.unit
        P.tankDispelWhy = (u == "player" and "watching you (solo: any debuff you can remove)")
            or ("watching %s"):format(tostring(u or "no tank yet"))
    end
end

-- The mouse: on for a fight as it starts (the last moment it can change), and between fights with
-- each change to the watched units' debuffs.
local function GateAll(fight)
    local _, kinds = P.CleansePlan()
    for _, a in pairs(alerts) do Gate(a, kinds, fight) end
end
local gates = CreateFrame("Frame")
pcall(gates.RegisterEvent, gates, "PLAYER_REGEN_DISABLED")
pcall(gates.RegisterEvent, gates, "UNIT_AURA")
gates:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then
        pcall(GateAll, true)
        for _, n in pairs(names) do pcall(NameGate, n, true) end
        return
    end
    if P.Fighting() then return end
    for _, a in pairs(alerts) do
        if a.unit and a.unit == unit then local _, kinds = P.CleansePlan(); pcall(Gate, a, kinds) end
    end
end)
P.TankDispelGate = GateAll

local events = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
    "PLAYER_ROLES_ASSIGNED", "PLAYER_FOCUS_CHANGED", "CHARACTER_POINTS_CHANGED" }) do
    pcall(events.RegisterEvent, events, e)
end
local function Update() pcall(P.TankDispelUpdate) end
events:SetScript("OnEvent", function(_, event)
    Update()
    if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then C_Timer.After(3, Update)
    -- Again once the ring has drawn the new tank's name, for where the name and icon go.
    elseif C_Timer and C_Timer.After then C_Timer.After(.3, Update) end
end)
P.API.For(P.ID).On("UnlockChanged", Update)
