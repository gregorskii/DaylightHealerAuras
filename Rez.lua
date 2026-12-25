local _, P = ...
if P.Plugin.off then return end

-- Rez list: after a wipe, out of a fight, a small Daylight UI window of your group's dead: who's
-- already being brought back (so two healers don't rez the same player), who has released, and
-- who's waiting. Click a name to target them. Move it with /dui unlock.
--
-- The rows target through the game's secure buttons, which can't change in a fight; the list
-- only updates out of one, which is when you rez anyway.

P.defaults.rez = { enabled = true, where = "instance" }   -- not in the open world unless asked

local api = P.API.For(P.ID)
local Read, Bool = P.Read, P.Bool
local ROW_H, WIDTH, MAX_ROWS = 18, P.SMALL_WIDTH, 10   -- as wide as the heal coach, folded
local frame, title, rows = nil, nil, {}
local anchor
local tick = 0

local function ClassColor(unit)
    local ok, _, token = pcall(UnitClass, unit)
    if ok and type(token) == "string" and not P.IsSecret(token) then
        local c = P.API.ClassColor and P.Read(P.API.ClassColor, token)
        if type(c) == "table" then return c.r or c[1] or 1, c.g or c[2] or 1, c.b or c[3] or 1 end
    end
    return .9, .9, .9
end

-- The group's dead (not you), each with what's happening to them.
local function Dead()
    local list = {}
    local raid = Bool(Read(IsInRaid))
    local n = P.Number(Read(GetNumGroupMembers)) or 0
    for i = 1, raid and n or math.min(n, 4) do
        local unit = (raid and "raid" or "party") .. i
        if Bool(Read(UnitExists, unit)) and not Bool(Read(UnitIsUnit, unit, "player"))
            and Bool(Read(UnitIsDeadOrGhost, unit)) then
            local status = "dead"
            if Bool(Read(UnitHasIncomingResurrection, unit)) then status = "rezzing"
            elseif Bool(Read(UnitIsGhost, unit)) then status = "released" end
            list[#list + 1] = { unit = unit, name = Read(UnitName, unit), status = status }
        end
    end
    -- Waiting first, then released, then the ones already being rezzed.
    local order = { dead = 1, released = 2, rezzing = 3 }
    table.sort(list, function(a, b) return order[a.status] < order[b.status] end)
    return list
end

local STATUS = {
    dead = { "waiting", .95, .55, .5 },
    released = { "released", .7, .7, .75 },
    rezzing = { "being rezzed", .5, .9, .55 },
}

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
    row:SetSize(WIDTH - 16, ROW_H)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -24 - (i - 1) * ROW_H)
    row:RegisterForClicks("AnyUp", "AnyDown")
    row:SetAttribute("type", "target")
    row.name = P.API.Text(row, "body", "LEFT")
    row.name:SetPoint("LEFT", 0, 0)
    row.status = P.API.Text(row, "small", "RIGHT")
    row.status:SetPoint("RIGHT", 0, 0)
    row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    local hl = row:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, .08) end
    rows[i] = row
    return row
end

local function Build()
    if frame then return end
    -- Hangs from a fixed top-right corner (the handle in /dui unlock), like the heal coach, so rows
    -- coming and going never move it.
    anchor = CreateFrame("Frame", "DaylightHealerAuraRezAnchor", UIParent)
    anchor:SetSize(WIDTH, 28)
    frame = CreateFrame("Frame", "DaylightHealerAuraRez", UIParent)
    frame:SetSize(WIDTH, 40)
    P.HangFrom(frame, anchor)
    frame:SetFrameStrata("MEDIUM")
    pcall(P.API.Skin, frame, { window = true })
    title = P.API.Text(frame, "head", "LEFT")
    title:SetPoint("TOPLEFT", 8, -6)
    pcall(api.RegisterMover, anchor, "rez", "Healer Auras: Rez list", { "TOPRIGHT", UIParent, "RIGHT", -60, 260 },
        { page = P.ID .. ".main", setting = "rez.enabled" })
    frame:Hide()
end

local SAMPLE = {
    { unit = "player", name = "Waiting Wally", status = "dead" },
    { unit = "player", name = "Ghostly Gail", status = "released" },
    { unit = "player", name = "Rezzed Rita", status = "rezzing" },
}

function P.RezUpdate()
    if P.Fighting() and not P.Unlocked() then return end   -- secure rows stay put in a fight
    if not frame then
        if not P.Get("rez.enabled") then return end
        Build()
    end
    local here = P.Get("rez.where") == "anywhere" or P.InInstance()
    local list = P.Unlocked() and SAMPLE or (P.Get("rez.enabled") and here and Bool(Read(IsInGroup)) and Dead() or {})
    if #list == 0 then frame:Hide(); return end
    local shown = math.min(#list, MAX_ROWS)
    for i = 1, shown do
        local d, row = list[i], Row(i)
        row:SetAttribute("unit", d.unit)
        local name = type(d.name) == "string" and not P.IsSecret(d.name) and d.name or "?"
        row.name:SetText(name)
        row.name:SetTextColor(ClassColor(d.unit))
        local s = STATUS[d.status]
        row.status:SetText(s[1])
        row.status:SetTextColor(s[2], s[3], s[4])
        row:Show()
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    title:SetText(("Dead: %d"):format(#list))
    frame:SetHeight(30 + shown * ROW_H)
    P.HangFrom(frame, anchor)
    frame:Show()
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "UNIT_FLAGS",
    "UNIT_HEALTH", "INCOMING_RESURRECT_CHANGED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function() pcall(P.RezUpdate) end)
-- A rez can land without an event this client sends: look again every second while it shows.
events:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick < 1 then return end
    tick = 0
    if frame and frame:IsShown() then pcall(P.RezUpdate) end
end)
api.On("UnlockChanged", function() pcall(P.RezUpdate) end)
