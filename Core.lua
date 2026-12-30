-- Healer Auras (DaylightUI Plugin)
--
-- A healer's HUD around your character, in the Daylight UI look:
--   * Shield (right): your Power Word: Shield draining, Weakened Soul tinted;
--   * Threat (left): how close you are to pulling a mob off the tank;
--   * Mana (below): your mana as a curved bar, with the five-second rule.
--
-- The curved plates, the shield tracking and the HoT prediction are adapted from HALO
-- (MIT, see LICENSE-HALO.txt). Every file shares this one's private table, P.

local ADDON, P = ...

local TAG = "|cff7fd4c1Healer Auras:|r "
function P.Say(text) print(TAG .. text) end

local DUI = _G.DaylightUI
local API = type(DUI) == "table" and DUI.API
if type(API) ~= "table" or API.major ~= 1 then
    P.Say("needs Daylight UI's API 1.x, so this plugin stays off.")
    P.Plugin = { off = true }
    return
end

P.ID = ADDON
P.API = API
P.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"
P.defaults = {}

-- Called directly, not through pcall: Daylight UI works out which addon is registering from the
-- call stack, and a pcall in between would hide it.
P.Plugin = DUI:RegisterPlugin(ADDON, {
    needs = { 1, 26 },
    color = "7fd4c1",
    icon = P.MEDIA .. "icon.png",
    short = "Aura",
    blurb = "A healer's HUD around your character: shield, threat, mana and the tank on one ring, and a heal coach.",
    formerly = "DaylightHealerAura",   -- its folder before the first release: window spots carry over
}) or { off = true, why = "Daylight UI didn't take the plugin" }
if P.Plugin.off then P.Say("Daylight UI switched the plugin off: " .. tostring(P.Plugin.why)) end

function P.Get(key)
    local ok, v = pcall(DUI.Get, DUI, ADDON, key)
    if ok then return v end
end

function P.Set(key, value)
    pcall(DUI.Set, DUI, ADDON, key, value)
end

-- HALO's files ask for English and German; this plugin is English only.
function P.Words(english) return english end

P.IsSecret = DUI.IsSecret

-- A plain number from the game, or nil for a secret or missing one.
function P.Number(v)
    if type(v) == "number" and not P.IsSecret(v) then return v end
end

-- Call fn(...) safely: its first result, or nil if it errors.
function P.Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, v = pcall(fn, ...)
    if ok then return v end
end

-- The player's class token ("PRIEST"), for defaults that depend on it.
do
    local ok, _, token = pcall(UnitClass, "player")
    P.CLASS = ok and type(token) == "string" and token or nil
end

-- Healing right now. WoW Forever has no specs, so: the group role, when you set one (Healer yes,
-- Tank or DPS no); else your talents, when most of your points sit in a healing tree; else (no
-- talents yet) yes, for a class that can heal.
local HEAL_TABS = { PRIEST = { [1] = true, [2] = true }, PALADIN = { [1] = true }, DRUID = { [3] = true }, SHAMAN = { [3] = true } }
P.HEALERS = HEAL_TABS

local function TabPoints(tab)
    local ok, a, _, c, _, e = pcall(GetTalentTabInfo, tab)
    if not ok then return 0 end
    -- Older clients: name, icon, points; newer ones: id, name, description, icon, points.
    local points = type(a) == "number" and e or c
    return (type(points) == "number" and not P.IsSecret(points)) and points or 0
end

function P.Healing()
    local tabs = P.CLASS and HEAL_TABS[P.CLASS]
    if not tabs then return false end
    local role = P.Role("player")
    if role == "HEALER" then return true end
    if role == "TANK" or role == "DAMAGER" then return false end
    local n = P.Number(P.Read(GetNumTalentTabs)) or 0
    local heal, other = 0, 0
    for tab = 1, n do
        local points = TabPoints(tab)
        if tabs[tab] then heal = heal + points else other = math.max(other, points) end
    end
    return heal >= other
end

-- Sitting down with a drink: a helpful aura named like one (plain out of a fight, when you drink).
local DRINKS = { "Drink", "Refreshment", "Food & Drink" }
function P.Drinking()
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not get then return false end
    for i = 1, 40 do
        local ok, aura = pcall(get, "player", i, "HELPFUL")
        if not ok or aura == nil or P.IsSecret(aura) then break end
        local name = aura.name
        if type(name) == "string" and not P.IsSecret(name) then
            for _, d in ipairs(DRINKS) do
                if name == d or name:find(d, 1, true) then return true end
            end
        end
    end
    return false
end

-- A plain true (a secret or anything else is false).
function P.Bool(v) return not P.IsSecret(v) and v == true end

-- A unit's group role ("TANK", "HEALER", "DAMAGER", "NONE"), or nil if unknown.
function P.Role(unit)
    if type(UnitGroupRolesAssigned) ~= "function" then return end
    local role = P.Read(UnitGroupRolesAssigned, unit)
    if not P.IsSecret(role) then return role end
end

-- The group's tank. Groups often set no roles, so, in order:
--   1. whoever has the tank role (the group finder or the leader gave it);
--   2. in a fight, whoever is holding the mobs (their threat reading says they're tanking);
--   3. a likely tank by class: a warrior, then a paladin, then a druid.
-- Once found without a role, the same player stays the tank until the group changes, so the
-- tank arc doesn't jump about. P.tankHow says which way it was found, for /dui aura debug.
local TANK_CLASSES = { WARRIOR = 1, PALADIN = 2, DRUID = 3 }
local stickyGUID

local function Members()
    local list = {}
    local raid = P.Bool(P.Read(IsInRaid))
    local n = P.Number(P.Read(GetNumGroupMembers)) or 0
    for i = 1, raid and n or math.min(n, 4) do
        local unit = (raid and "raid" or "party") .. i
        if P.Bool(P.Read(UnitExists, unit)) and not P.Bool(P.Read(UnitIsUnit, unit, "player")) then list[#list + 1] = unit end
    end
    return list
end

local function GUID(unit)
    local g = P.Read(UnitGUID, unit)
    if type(g) == "string" and not P.IsSecret(g) then return g end
end

-- A raid's main tank mark (the raid leader's Main Tank assignment).
local function MainTank(unit)
    if type(GetPartyAssignment) ~= "function" then return false end
    return P.Bool(P.Read(GetPartyAssignment, "MAINTANK", unit)) == true
end

function P.TankUnit()
    local members = Members()
    for _, unit in ipairs(members) do
        if P.Role(unit) == "TANK" then P.tankHow = "role"; return unit end
    end
    for _, unit in ipairs(members) do
        if MainTank(unit) then P.tankHow = "main tank mark"; return unit end
    end
    if stickyGUID then
        for _, unit in ipairs(members) do
            if GUID(unit) == stickyGUID then return unit end
        end
        stickyGUID = nil
    end
    -- Holding the mobs: a plain threat reading of 3 (tanking securely), else 2.
    local best, bestStatus
    for _, unit in ipairs(members) do
        local status = P.Number(P.Read(UnitThreatSituation, unit))
        if status and status >= 2 and (not bestStatus or status > bestStatus) then best, bestStatus = unit, status end
    end
    if best then stickyGUID = GUID(best); P.tankHow = "holding the mobs"; return best end
    local byClass, rank
    for _, unit in ipairs(members) do
        local ok, _, token = pcall(UnitClass, unit)
        local r = ok and type(token) == "string" and not P.IsSecret(token) and TANK_CLASSES[token]
        if r and (not rank or r < rank) then byClass, rank = unit, r end
    end
    if byClass then P.tankHow = "class" end
    return byClass
end

-- A raid's second tank: the next with the tank role or the main tank mark; in a raid, else whoever
-- else is holding mobs (kept until the group changes). No class guess: raids have many warriors.
local stickyGUID2
function P.SecondTankUnit()
    local first = P.TankUnit()
    if not first then return nil end
    local firstGUID = GUID(first)
    local members = Members()
    local function other(unit) local g = GUID(unit) return g ~= nil and g ~= firstGUID end
    for _, unit in ipairs(members) do
        if other(unit) and P.Role(unit) == "TANK" then P.tank2How = "role"; return unit end
    end
    for _, unit in ipairs(members) do
        if other(unit) and MainTank(unit) then P.tank2How = "main tank mark"; return unit end
    end
    if not P.Bool(P.Read(IsInRaid)) then return nil end
    if stickyGUID2 and stickyGUID2 ~= firstGUID then
        for _, unit in ipairs(members) do
            if GUID(unit) == stickyGUID2 then return unit end
        end
    end
    stickyGUID2 = nil
    for _, unit in ipairs(members) do
        local status = other(unit) and P.Number(P.Read(UnitThreatSituation, unit))
        if status and status >= 3 then stickyGUID2 = GUID(unit); P.tank2How = "holding the mobs"; return unit end
    end
end

local roster = CreateFrame("Frame")
roster:RegisterEvent("GROUP_ROSTER_UPDATE")
roster:SetScript("OnEvent", function() stickyGUID, stickyGUID2 = nil, nil end)

-- In a fight. The game can hide its own answer (InCombatLockdown came back secret in a dungeon
-- fight), so the fight is followed by its start and end events, which always arrive; the direct
-- questions only count when they answer plainly.
local fighting = P.Bool(P.Read(InCombatLockdown))
local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_DISABLED")
combat:RegisterEvent("PLAYER_REGEN_ENABLED")
combat:SetScript("OnEvent", function(_, event) fighting = event == "PLAYER_REGEN_DISABLED" end)

function P.Fighting()
    return fighting or P.Bool(P.Read(InCombatLockdown)) or P.Bool(P.Read(UnitAffectingCombat, "player"))
end

-- Hang a window from its fixed corner, growing toward the middle of the screen: from the top left on
-- the screen's left half (it grows right), the top right on its right half (it grows left), and from
-- the bottom when it's low on the screen (it grows up), so it never runs off an edge.
function P.HangFrom(frame, anchor)
    local x, y = anchor:GetCenter()
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if type(x) ~= "number" or type(w) ~= "number" or type(y) ~= "number" or type(h) ~= "number" then
        x, y, w, h = 1, 1, 0, 0   -- not placed yet: the top right
    end
    local side = x < w / 2 and "LEFT" or "RIGHT"
    local edge = y < h * .35 and "BOTTOM" or "TOP"
    local point = edge .. side
    if frame.hungFrom == point then return end
    frame.hungFrom = point
    frame:ClearAllPoints()
    frame:SetPoint(point, anchor, point, 0, 0)
end

-- The small windows (the rez list, the heal coach folded or shrunk) share one width.
P.SMALL_WIDTH = 240

-- A short amount for a bundle's legend: 1.2k, 15k, 950.
function P.Short(n)
    if n >= 10000 then return ("%dk"):format(math.floor(n / 1000 + .5)) end
    if n >= 1000 then return (("%.1fk"):format(n / 1000)):gsub("%.0k", "k") end
    return tostring(math.floor(n + .5))
end

-- A label a size smaller (a bundle's legend) or back to its own size.
-- outline: a thin outline, for a number drawn over the plates.
function P.LabelSize(label, small, outline)
    local ok, font, size, flags = pcall(label.GetFont, label)
    if not ok or type(font) ~= "string" or type(size) ~= "number" then return end
    label.fullSize = label.fullSize or size
    if label.fullFlags == nil then label.fullFlags = flags or "" end
    local want = small and math.max(9, label.fullSize - 2) or label.fullSize
    local wantFlags = outline and "OUTLINE" or label.fullFlags
    if want ~= size or wantFlags ~= (flags or "") then pcall(label.SetFont, label, font, want, wantFlags) end
end

-- An amount on a bar: dark inside the fill (no outline or shadow: a black outline round dark
-- letters on a light bar smears them), or light past it with the font's own outline and shadow.
function P.BarText(label, dark)
    local ok, font, size, flags = pcall(label.GetFont, label)
    if ok and type(font) == "string" and type(size) == "number" then
        if rawget(label, "barFlags") == nil then rawset(label, "barFlags", flags or "") end
        pcall(label.SetFont, label, font, size, dark and "" or rawget(label, "barFlags"))
    end
    pcall(label.SetShadowColor, label, 0, 0, 0, dark and 0 or 1)
    if dark then label:SetTextColor(.05, .08, .05, 1) else label:SetTextColor(.9, .9, .9) end
end

-- Turn a label on its side (radians) where the client can; false where it can't.
function P.LabelTurn(label, angle)
    if type(label.SetRotation) ~= "function" then return false end
    if (label.turned or 0) == angle then return true end
    local ok = pcall(label.SetRotation, label, angle)
    if ok then label.turned = angle end
    return ok
end

-- Sample amounts show while /dui unlock is on, or while Daylight UI's test mode shows the aura
-- (the settings page's Test frame switch, or /dui test), so it can be placed and designed.
P.TEST_PART = "aura"
function P.Unlocked()
    if API.IsUnlocked() == true then return true end
    local view = API.For(ADDON)
    local ok, on = pcall(view.IsPreviewing, P.TEST_PART)
    return ok and on == true
end
