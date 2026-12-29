local _, P = ...
if P.Plugin.off then return end

-- Heal coach: after a fight, how much of each heal rank you cast overhealed, and, when a cheaper
-- rank you know would still have covered what you actually healed per cast, a suggestion:
--   Greater Heal (Rank 4) overhealed 41%. Rank 2 heals about what you needed for 38% less mana.
--
-- The combat log is closed to addons in WoW Forever. The numbers come from the game's own damage
-- meter (C_DamageMeter, its healing per spell; the meter's "overkill" on healing is the overheal),
-- read after the fight when they're plain. Casts are counted here as you cast. What each rank
-- heals comes from its tooltip, its cost from the game.

P.defaults.coach = { enabled = true, show = "card", minOver = 25, where = "instance" }   -- not in the open world unless asked

local api = P.API.For(P.ID)
local Number, Read = P.Number, P.Read
local MIN_CASTS = 3
local casts, hiddenCasts = {}, 0   -- casts by spell; casts whose spell the game hid
P.Coach = { last = nil }

-- Single-target heals with a fixed amount, by name in English (the client's spell names).
local DIRECT = {
    ["Lesser Heal"] = true, ["Heal"] = true, ["Greater Heal"] = true, ["Flash Heal"] = true,
    ["Healing Touch"] = true, ["Healing Wave"] = true, ["Lesser Healing Wave"] = true,
    ["Holy Light"] = true, ["Flash of Light"] = true,
}

local function SpellName(id)
    local name = Read(C_Spell and C_Spell.GetSpellName, id) or Read(GetSpellInfo, id)
    if type(name) == "string" and not P.IsSecret(name) then return name end
end

-- What a rank heals on average, from its tooltip: "for 307 to 353" (or a single amount).
function P.Coach.HealOf(id)
    local text = Read(C_Spell and C_Spell.GetSpellDescription, id) or Read(GetSpellDescription, id)
    if type(text) ~= "string" or P.IsSecret(text) then return nil end
    text = text:gsub(",", "")
    local lo, hi = text:match("(%d+) to (%d+)")
    if lo then return (tonumber(lo) + tonumber(hi)) / 2 end
    local one = text:match("[Hh]eal[s]? [^%d]-for (%d+)")
    return one and tonumber(one) or nil
end

-- Every rank of a spell you know, cheapest first: { id, rank, heal, cost }.
local function RanksOf(name)
    local found = {}
    local tabs = Number(Read(GetNumSpellTabs)) or 0
    for tab = 1, tabs do
        local ok, _, _, offset, count = pcall(GetSpellTabInfo, tab)
        if ok and Number(offset) and Number(count) then
            for index = offset + 1, offset + count do
                local okName, spellName, sub, id = pcall(GetSpellBookItemName, index, "spell")
                if okName and spellName == name then
                    id = Number(id)
                    if not id and GetSpellBookItemInfo then
                        local okInfo, _, infoID = pcall(GetSpellBookItemInfo, index, "spell")
                        id = okInfo and Number(infoID) or nil
                    end
                    if id then
                        local rank = type(sub) == "string" and tonumber(sub:match("(%d+)")) or 1
                        found[#found + 1] = { id = id, rank = rank, heal = P.Coach.HealOf(id), cost = P.ManaCost(id) }
                    end
                end
            end
        end
    end
    table.sort(found, function(a, b) return (a.cost or 0) < (b.cost or 0) end)
    return found
end

-- The meter's healing per spell for you in the fight just ended: { [id] = { total, over } }.
local function MeterSpells()
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone
    local session = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return nil, "no meter" end
    local guid = Read(UnitGUID, "player")
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, guid)
    if not ok or type(data) ~= "table" or type(data.combatSpells) ~= "table" then return nil, "no data" end
    local out = {}
    for _, s in ipairs(data.combatSpells) do
        local id, total = Number(s.spellID), Number(s.totalAmount)
        if id and total then
            local e = out[id] or { total = 0, over = 0, overKnown = true }
            e.total = e.total + total
            local over = Number(s.overkillAmount)
            if over then e.over = e.over + over else e.overKnown = false end
            out[id] = e
        end
    end
    return out, data
end

-- ---------------------------------------------------------------------------------------------
-- One fight's numbers. The meter's "current" session keeps adding up across fights (a fight's total
-- came out above three casts' worth, with heals listed that weren't cast), so each fight is the
-- difference from the totals kept at the end of the one before. A total that went down means the
-- meter started over: then it's the whole amount.
-- ---------------------------------------------------------------------------------------------

local function MeterTotal(kindName)
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType[kindName]
    local session = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return nil end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    if ok and type(data) == "table" then return Number(data.totalAmount) end
end

-- The damage everyone in the meter took (your group: players and pets), added up: what there was
-- to heal. nil when the meter doesn't say, or says it only as hidden values.
local function GroupTaken()
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageTaken
    local session = Enum and Enum.DamageMeterSessionType and Enum.DamageMeterSessionType.Current
    if not (DM and DM.GetCombatSessionFromType and kind and session) then return nil end
    local ok, data = pcall(DM.GetCombatSessionFromType, session, kind)
    if not ok or type(data) ~= "table" or type(data.combatSources) ~= "table" then return nil end
    local sum, any = 0, false
    for _, src in ipairs(data.combatSources) do
        local v = Number(src.totalAmount)
        if v then sum, any = sum + v, true end
    end
    return any and sum or nil
end

local baseline = { spells = {}, absorbs = 0, dispels = 0 }
local function Since(now, before)
    if not now then return nil end
    if before and before <= now then return now - before end
    return now
end

-- Forget the kept totals (the next read counts the meter's whole amount).
function P.Coach.ResetBaseline() baseline = { spells = {}, absorbs = 0, dispels = 0 } end

-- Read once as a fight ends (its numbers plain by then): this fight's heals by spell, its absorbs
-- and its dispels. Kept as P.Coach.fight for the coach window.
function P.Coach.ReadFight()
    local spells, data = MeterSpells()
    if not spells then return nil, data end
    local fight = { spells = {}, list = {} }
    for id, e in pairs(spells) do
        local b = baseline.spells[id]
        local total = Since(e.total, b and b.total)
        local over = e.overKnown and Since(e.over, b and b.over) or nil
        if total and total > 0 then
            fight.spells[id] = { total = total, over = over or 0, overKnown = e.overKnown }
            fight.list[#fight.list + 1] = { id = id, total = total, over = over or 0 }
        end
    end
    table.sort(fight.list, function(a, b) return a.total > b.total end)
    local absorbs, dispels, taken = MeterTotal("Absorbs"), MeterTotal("Dispels"), GroupTaken()
    fight.absorbs, fight.dispels = Since(absorbs, baseline.absorbs) or 0, Since(dispels, baseline.dispels)
    fight.taken = Since(taken, baseline.taken)
    baseline = { spells = spells, absorbs = absorbs or 0, dispels = dispels or 0, taken = taken }
    P.Coach.fight = fight
    return fight, data
end

-- The fight's report: a row per heal rank cast, and advice where a cheaper rank would do.
function P.Coach.Analyze()
    local fight, why = P.Coach.ReadFight()
    if not fight then return nil, why end
    local spells = fight.spells
    -- Kept for /dui aura coach debug: this fight's figures.
    local raw = {}
    for _, e in ipairs(fight.list) do raw[#raw + 1] = { id = e.id, total = e.total, over = e.over } end
    P.Coach.raw = raw
    local rows, advice = {}, {}
    local minOver = (P.Get("coach.minOver") or 25) / 100
    for id, e in pairs(spells) do
        local name, n = SpellName(id), casts[id] or 0
        if name and DIRECT[name] and n >= MIN_CASTS and e.total > 0 then
            local overPct = e.overKnown and e.over / e.total or nil
            local need = (e.total - (e.overKnown and e.over or 0)) / n
            local ranks = RanksOf(name)
            local mine
            for _, r in ipairs(ranks) do if r.id == id then mine = r end end
            local row = { id = id, name = name, rank = mine and mine.rank, casts = n, over = overPct, need = need }
            rows[#rows + 1] = row
            if mine and overPct and overPct >= minOver and (mine.cost or 0) > 0 then
                -- The cheapest rank that still heals what you needed per cast.
                for _, r in ipairs(ranks) do
                    if r.heal and r.heal >= need and (r.cost or 0) < mine.cost then
                        row.better = r
                        advice[#advice + 1] = ("%s (Rank %d) overhealed %d%%. Rank %d heals about what you needed for %d%% less mana.")
                            :format(name, mine.rank, math.floor(overPct * 100 + .5), r.rank,
                                math.floor((1 - r.cost / mine.cost) * 100 + .5))
                        break
                    end
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.casts > b.casts end)
    return { rows = rows, advice = advice }
end

-- ---------------------------------------------------------------------------------------------
-- The card
-- ---------------------------------------------------------------------------------------------

local card, cardTitle, cardText, hideAt
local WIDTH = 320

local function BuildCard()
    if card then return end
    card = CreateFrame("Button", "DaylightHealerAuraCoach", UIParent)
    card:SetSize(WIDTH, 60)
    card:SetFrameStrata("MEDIUM")
    pcall(P.API.Skin, card, { window = true })
    cardTitle = P.API.Text(card, "head", "LEFT")
    cardTitle:SetPoint("TOPLEFT", 10, -8)
    cardTitle:SetText("Heal coach")
    cardText = P.API.Text(card, "body", "LEFT")
    cardText:SetPoint("TOPLEFT", 10, -28)
    cardText:SetWidth(WIDTH - 20)
    cardText:SetWordWrap(true)
    card:SetScript("OnClick", function(self) self:Hide() end)
    card:SetScript("OnUpdate", function(self) if hideAt and GetTime() >= hideAt then hideAt = nil; self:Hide() end end)
    pcall(api.RegisterMover, card, "coach", "Healer Auras: Heal coach", { "TOP", UIParent, "TOP", 0, -160 },
        { page = P.ID .. ".main", setting = "coach.enabled" })
    card:Hide()
end

local function ShowCard(lines)
    BuildCard()
    cardText:SetText(table.concat(lines, "\n"))
    local h = cardText.GetStringHeight and cardText:GetStringHeight()
    card:SetHeight(40 + ((type(h) == "number" and h > 0) and h or 16 * #lines))
    hideAt = GetTime() + 25
    card:Show()
end

local SAMPLE = { "Heal 2 heals 4.1 per mana, Greater Heal 4 only 2.3. Reach for Heal 2 when it covers the damage." }

local function Report(report)
    P.Coach.last = report
    if not report or #report.advice == 0 then return end
    local show = P.Get("coach.show")
    -- The coach window shows the suggestion itself; the card is for when it's off.
    if show ~= "chat" and P.Get("coachWidget.enabled") then return end
    if show == "chat" then
        for _, line in ipairs(report.advice) do P.Say(line) end
    elseif show ~= "off" then
        ShowCard(report.advice)
    end
end

local events = CreateFrame("Frame")
pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit ~= "player" then return end
        local id = Number(spellID)
        if id then casts[id] = (casts[id] or 0) + 1
        elseif P.IsSecret(spellID) then hiddenCasts = hiddenCasts + 1 end
    elseif event == "PLAYER_REGEN_DISABLED" then
        casts, hiddenCasts = {}, 0
    elseif event == "PLAYER_REGEN_ENABLED" and P.Get("coach.enabled")
        and (P.Get("coach.where") == "anywhere" or P.InInstance())
        and P.Healing() then
        -- The meter's numbers turn plain once the fight is over; give it a moment.
        C_Timer.After(1.5, function()
            local ok, report = pcall(P.Coach.Analyze)
            if ok then Report(report) end
        end)
    end
end)

-- The card's sample shows only when it's the one in use (the coach window off, not in chat).
api.On("UnlockChanged", function()
    local inUse = P.Get("coach.enabled") and P.Get("coach.show") ~= "chat" and not P.Get("coachWidget.enabled")
    if P.Unlocked() and inUse then ShowCard(SAMPLE); hideAt = nil elseif card and not hideAt then card:Hide() end
end)

-- /dui aura coach: the last fight's report in chat. /dui aura coach debug: the meter's raw fields.
function P.Coach.Command(rest)
    if rest == "debug" then
        local counted = 0
        for _, n in pairs(casts) do counted = counted + n end
        P.Say(("coach: last fight, %d casts counted, %d with the spell hidden by the game"):format(counted, hiddenCasts))
        local raw = P.Coach.raw
        if not raw then P.Say("coach: no fight's meter figures kept yet (they're read 1.5 s after a fight ends)."); return end
        if #raw == 0 then P.Say("coach: the meter listed no heals for the last fight."); return end
        for i, e in ipairs(raw) do
            if i > 8 then break end
            local heal = e.id and P.Coach.HealOf(e.id)
            local n = e.id and casts[e.id]
            P.Say(("coach: %s (%s): this fight %s, overkill %s, casts %s x tooltip ~%s = %s"):format(
                tostring(e.id), tostring(e.id and SpellName(e.id)), tostring(e.total), tostring(e.over), tostring(n),
                heal and tostring(math.floor(heal + .5)) or "?", (heal and n) and tostring(math.floor(heal * n + .5)) or "?"))
        end
        return
    end
    local report = P.Coach.last
    if not report then P.Say("coach: no fight read yet."); return end
    if #report.rows == 0 then P.Say("coach: no heal rank cast " .. MIN_CASTS .. " times or more last fight.") end
    for _, row in ipairs(report.rows) do
        P.Say(("coach: %s%s: %d casts, %s overheal"):format(row.name, row.rank and (" (Rank " .. row.rank .. ")") or "",
            row.casts, row.over and (math.floor(row.over * 100 + .5) .. "%") or "unknown"))
    end
    for _, line in ipairs(report.advice) do P.Say(line) end
end
