local _, P = ...
if P.Plugin.off then return end

-- Callouts (both off to start): a line to your party or raid when you sit down to drink, and once
-- a fight when your mana runs low. Never solo, never more than once in 20 seconds. Low mana goes by
-- the mana forecast's kept amount, since the game hides your mana in a fight.

P.defaults.callouts = { drinking = false, drinkText = "Drinking", lowMana = false, lowAt = 20, lowText = "Low mana" }

local Read, Bool = P.Read, P.Bool
local THROTTLE = 20
local lastSent, drinking, warned = 0, false, false
local tick = 0

local function Channel()
    if Bool(Read(IsInRaid)) then return "RAID" end
    if Bool(Read(IsInGroup)) then return "PARTY" end
end

-- Says text to the group, when the game lets addons speak and it's been a while.
function P.Callout(text)
    local channel = Channel()
    if not channel or type(text) ~= "string" or text == "" then return false end
    local now = GetTime()
    if now - lastSent < THROTTLE then return false end
    local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if lock and P.Bool(Read(lock)) then return false end
    if not pcall(SendChatMessage, text, channel) then return false end
    lastSent = now
    return true
end

local Drinking = function() return P.Drinking() end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then return end
    if event == "PLAYER_REGEN_ENABLED" then warned = false end
    if not P.Get("callouts.drinking") or P.Fighting() then return end
    local now = Drinking()
    if now and not drinking then P.Callout(P.Get("callouts.drinkText") or "Drinking") end
    drinking = now
end)
pcall(events.RegisterUnitEvent, events, "UNIT_AURA", "player")
events:RegisterEvent("PLAYER_REGEN_ENABLED")

-- Low mana, once a fight, from the kept amount.
events:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick < .5 then return end
    tick = 0
    if not P.Get("callouts.lowMana") or warned or not P.Fighting() or not P.Mana.Estimate then return end
    local est, top = P.Mana.Estimate()
    if not (est and top and top > 0) then return end
    local pct = 100 * est / top
    if pct < (P.Get("callouts.lowAt") or 20) then
        local said = P.Callout(("%s (%d%%)"):format(P.Get("callouts.lowText") or "Low mana", math.floor(pct + .5)))
        if said then warned = true end
    end
end)
