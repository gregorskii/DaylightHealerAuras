local _, P = ...
if P.Plugin.off then return end

-- The heal coach window, in the look of the rez list: folded, one line (your overheal and how many
-- heals) and the coach's suggestion; click its title to open it, a row per heal from the game's
-- meter (name and rank, casts, healing that landed, overheal, a bar and the percent). Mid-fight the
-- meter's numbers are hidden from addons, but the game's bars still draw them, so the bars fill as
-- you heal; the percents come once the fight is over. Last fight or the whole session.
-- The overheal is the meter's "overkill" on healing (see Coach.lua).

-- show: "after" (pops up folded when a fight ends) or "always" (on screen, the bars filling live).
P.defaults.coachWidget = { enabled = true, scope = "current", where = "instance", rows = 6, expanded = false,
    show = "after" }

local api = P.API.For(P.ID)
local Number, Read = P.Number, P.Read
local WIDTH, WIDE, ROW_H, MAX_ROWS = P.SMALL_WIDTH, 400, 20, 10
local frame, title, scopeText, summary, cleanseText, footer, rows = nil, nil, nil, nil, nil, nil, {}
local anchor   -- the fixed top-right corner the window hangs from
local manaText, manaBar, mixText, statsText, header, ratioText
local tick = 0
-- The pop-up after a fight: whether it's up, open (folded each time it pops up), and until when.
local popped, poppedOpen, popUntil = false, false, 0
local recordedFight, pendingRatio
-- The last fight's top lesson, by its wording without the numbers, to spot one that comes again.
local lastLessonKey
local function LessonKey(text) return type(text) == "string" and (text:gsub("[%d%.,%%]+", "#")) or nil end
local POP_SECONDS = 45

-- show: "after" (pops up, then goes), "collapse" (pops up, then shrinks to its title between fights)
-- or "always".
local function After() return P.Get("coachWidget.show") ~= "always" end
local function Shrinks() return P.Get("coachWidget.show") == "collapse" end
local mini = false   -- shrunk to its title (collapse)
local function IsOpen()
    if After() then return poppedOpen end
    return P.Get("coachWidget.expanded")
end

local function Session()
    local E = Enum and Enum.DamageMeterSessionType
    if not E then return nil end
    return P.Get("coachWidget.scope") == "overall" and E.Overall or E.Current
end

local function Data()
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.HealingDone
    local session = Session()
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return nil end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    if ok and type(data) == "table" and type(data.combatSpells) == "table" then return data end
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDE - 16, ROW_H)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -26 - (i - 1) * ROW_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 0, 0)
    row.name = P.API.Text(row, "small", "LEFT")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.name:SetWidth(104)
    row.name:SetWordWrap(false)
    row.casts = P.API.Text(row, "small", "RIGHT")
    row.casts:SetPoint("LEFT", row, "LEFT", 128, 0)
    row.casts:SetWidth(26)
    row.healed = P.API.Text(row, "small", "RIGHT")
    row.healed:SetPoint("LEFT", row, "LEFT", 156, 0)
    row.healed:SetWidth(40)
    row.overAmount = P.API.Text(row, "small", "RIGHT")
    row.overAmount:SetPoint("LEFT", row, "LEFT", 198, 0)
    row.overAmount:SetWidth(40)
    row.hpm = P.API.Text(row, "small", "RIGHT")
    row.hpm:SetPoint("LEFT", row, "LEFT", 240, 0)
    row.hpm:SetWidth(36)
    row.hpm:SetTextColor(.6, .9, .7)
    -- The overheal bar: the share of this heal that went to waste.
    row.track = row:CreateTexture(nil, "BACKGROUND")
    row.track:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.track:SetVertexColor(1, 1, 1, .08)
    row.track:SetPoint("LEFT", row, "LEFT", 284, 0)
    row.track:SetSize(64, 8)
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    row.bar:SetStatusBarColor(1, .55, .2, .9)
    row.bar:SetAllPoints(row.track)
    row.value = P.API.Text(row, "small", "RIGHT")
    row.value:SetPoint("RIGHT", 0, 0)
    rows[i] = row
    return row
end

local function Build()
    if frame then return end
    -- The window hangs from a fixed corner: the handle in /dui unlock is its top right, so folding,
    -- opening or shrinking it never moves that corner; it grows down and to the left.
    anchor = CreateFrame("Frame", "DaylightHealerAuraCoachAnchor", UIParent)
    anchor:SetSize(WIDTH, 28)
    frame = CreateFrame("Frame", "DaylightHealerAuraCoachWindow", UIParent)
    P.HangFrom(frame, anchor)
    frame:SetSize(WIDTH, 60)
    frame:SetFrameStrata("MEDIUM")
    pcall(P.API.Skin, frame, { window = true })
    -- The title folds and opens the window.
    local head = CreateFrame("Button", nil, frame)
    head:SetPoint("TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", 0, 0)
    head:SetHeight(24)
    head:SetScript("OnClick", function()
        if mini then
            -- Shrunk: back to the last fight's coach, for a while.
            mini, poppedOpen, popUntil = false, false, GetTime() + POP_SECONDS
        elseif After() then
            poppedOpen = not poppedOpen
        else
            P.Set("coachWidget.expanded", not P.Get("coachWidget.expanded"))
        end
        pcall(P.CoachWindowUpdate)
    end)
    title = P.API.Text(frame, "head", "LEFT")
    title:SetPoint("TOPLEFT", 8, -6)
    scopeText = P.API.Text(frame, "small", "RIGHT")
    scopeText:SetPoint("TOPRIGHT", -8, -8)
    summary = P.API.Text(frame, "body", "LEFT")
    summary:SetPoint("TOPLEFT", 8, -28)
    cleanseText = P.API.Text(frame, "small", "LEFT")
    cleanseText:SetTextColor(.7, .85, 1)
    ratioText = P.API.Text(frame, "small", "LEFT")
    ratioText:SetTextColor(.95, .9, .6)
    mixText = P.API.Text(frame, "small", "LEFT")
    mixText:SetTextColor(.7, .95, .75)
    mixText:SetWordWrap(true)
    statsText = P.API.Text(frame, "small", "LEFT")
    statsText:SetTextColor(.8, .8, .85)
    statsText:SetWordWrap(true)
    -- Column names over the rows, opened.
    header = P.API.Text(frame, "small", "LEFT")
    header:SetTextColor(.55, .55, .6)
    manaText = P.API.Text(frame, "small", "LEFT")
    manaText:SetTextColor(.75, .8, .9)
    manaText:SetWordWrap(true)
    -- The mana split as one bar of colored segments, a segment per kind.
    manaBar = CreateFrame("Frame", nil, frame)
    manaBar:SetHeight(6)
    manaBar.parts = {}
    for i = 1, 6 do
        local t = manaBar:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        manaBar.parts[i] = t
    end
    footer = P.API.Text(frame, "small", "LEFT")
    footer:SetWidth(WIDTH - 16)
    footer:SetWordWrap(true)
    footer:SetTextColor(.85, .85, .7)
    pcall(api.RegisterMover, anchor, "coachWindow", "Healer Auras: Heal coach window",
        { "TOPRIGHT", UIParent, "RIGHT", -60, 120 }, { page = P.ID .. ".main", setting = "coachWidget.enabled" })
    frame:Hide()
end

-- A name, and the rank when the game says it plainly.
local function SpellLabel(id)
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if not ok then return nil end
    if P.IsSecret(name) or P.IsSecret(id) then return name end
    local sub = Number(id) and Read(C_Spell.GetSpellSubtext, id)
    local rank = type(sub) == "string" and sub:match("(%d+)")
    if type(name) == "string" and rank then return ("%s %s"):format(name, rank) end
    return name
end

local SAMPLE = {   -- name, casts, healing per mana, landed, icon
    { "Greater Heal 4", 12, 2.3, 14800, "Interface\\Icons\\Spell_Holy_GreaterHeal" },
    { "Flash Heal 7", 9, 2.1, 7600, "Interface\\Icons\\Spell_Holy_FlashHeal" },
    { "Renew 10", 15, 3.4, 9200, "Interface\\Icons\\Spell_Holy_Renew" },
    { "Heal 2", 6, 4.1, 5100, "Interface\\Icons\\Spell_Holy_Heal" },
}

-- ---------------------------------------------------------------------------------------------
-- Cleanses: how many (the game's meter, and your own cleanse casts) and how fast. When one of your
-- cleanses takes a debuff off someone, the time it had been on them counts. Debuff details can be
-- hidden from addons in a fight; then only the count shows.
-- ---------------------------------------------------------------------------------------------

local CLEANSES = {
    ["Dispel Magic"] = true, ["Cure Disease"] = true, ["Abolish Disease"] = true, ["Purify"] = true,
    ["Cleanse"] = true, ["Remove Curse"] = true, ["Remove Lesser Curse"] = true, ["Cure Poison"] = true,
    ["Abolish Poison"] = true, ["Cleanse Spirit"] = true, ["Cure Toxins"] = true,
}
local cleanse = { casts = 0, times = {} }
local debuffs = {}       -- [unit .. instance] = when a cleansable debuff landed
local lastCleanse = 0    -- when you last cast a cleanse

local function IsCleanse(id)
    local name = Read(C_Spell.GetSpellName, id)
    return type(name) == "string" and not P.IsSecret(name) and CLEANSES[name]
end

-- Debuffs landing on (and leaving) your group: plain ones only.
local function OnAura(unit, info)
    if type(info) ~= "table" or P.IsSecret(info) then return end
    local now = GetTime()
    if type(info.addedAuras) == "table" and not P.IsSecret(info.addedAuras) then
        for _, aura in ipairs(info.addedAuras) do
            if type(aura) == "table" and not P.IsSecret(aura) then
                local harmful, kind, inst = aura.isHarmful, aura.dispelName, Number(aura.auraInstanceID)
                if harmful == true and type(kind) == "string" and not P.IsSecret(kind) and kind ~= "" and inst then
                    debuffs[unit .. inst] = now
                end
            end
        end
    end
    if type(info.removedAuraInstanceIDs) == "table" and not P.IsSecret(info.removedAuraInstanceIDs) then
        for _, v in ipairs(info.removedAuraInstanceIDs) do
            local inst = Number(v)
            local since = inst and debuffs[unit .. inst]
            if since then
                debuffs[unit .. inst] = nil
                -- Taken off within a moment of your cleanse: yours, and this is how long it was up.
                if now - lastCleanse <= .6 then cleanse.times[#cleanse.times + 1] = now - since end
            end
        end
    end
end

local function MeterDispels()
    if P.Get("coachWidget.scope") ~= "overall" and not P.Fighting() then
        local fight = P.Coach and P.Coach.fight
        return fight and fight.dispels
    end
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.Dispels
    local session = Session()
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return nil end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    if ok and type(data) == "table" then return Number(data.totalAmount) end
end

-- "Cleanses 4  ·  1.6 s average (0.9 to 3.2)", or nil with none.
function P.CleanseLine()
    local n = MeterDispels() or 0
    if cleanse.casts > n then n = cleanse.casts end
    if n == 0 and #cleanse.times == 0 then return nil end
    local line = ("Cleanses %d"):format(n)
    if #cleanse.times > 0 then
        local sum, lo, hi = 0, math.huge, 0
        for _, t in ipairs(cleanse.times) do sum = sum + t; lo = math.min(lo, t); hi = math.max(hi, t) end
        line = line .. ("  ·  %.1f s average (%.1f to %.1f)"):format(sum / #cleanse.times, lo, hi)
    else
        line = line .. "  ·  time: —"
    end
    return line
end

-- ---------------------------------------------------------------------------------------------
-- Mana spent, by what for: each cast's cost (the game says it plainly), sorted by the spell's name.
-- ---------------------------------------------------------------------------------------------

local KINDS = {
    { key = "heals", label = "heals", color = { .45, .9, .5 } },
    { key = "shields", label = "shields", color = { 1, .95, .6 } },
    { key = "cleanses", label = "cleanses", color = { .45, .75, 1 } },
    { key = "buffs", label = "buffs", color = { .8, .6, 1 } },
    { key = "damage", label = "damage", color = { 1, .45, .35 } },
    { key = "other", label = "other", color = { .6, .6, .6 } },
}
local SHIELDS = { ["Power Word: Shield"] = true }
local BUFFS = {
    ["Power Word: Fortitude"] = true, ["Prayer of Fortitude"] = true, ["Divine Spirit"] = true, ["Prayer of Spirit"] = true,
    ["Shadow Protection"] = true, ["Prayer of Shadow Protection"] = true, ["Inner Fire"] = true, ["Fear Ward"] = true,
    ["Mark of the Wild"] = true, ["Gift of the Wild"] = true, ["Thorns"] = true, ["Arcane Intellect"] = true,
    ["Blessing of Might"] = true, ["Blessing of Wisdom"] = true, ["Blessing of Kings"] = true, ["Blessing of Salvation"] = true,
    ["Water Shield"] = true, ["Lightning Shield"] = true,
}
local DAMAGE = {
    ["Smite"] = true, ["Holy Fire"] = true, ["Shadow Word: Pain"] = true, ["Mind Blast"] = true, ["Mind Flay"] = true,
    ["Holy Shock"] = true, ["Exorcism"] = true, ["Wrath"] = true, ["Moonfire"] = true, ["Lightning Bolt"] = true,
    ["Earth Shock"] = true, ["Flame Shock"] = true, ["Frost Shock"] = true, ["Shoot"] = true,
}
local HEAL_WORDS = { "Heal", "Renew", "Rejuvenation", "Regrowth", "Holy Light", "Flash of Light", "Healing", "Holy Nova",
    "Lay on Hands", "Tranquility", "Swiftmend", "Mending", "Desperate Prayer", "Binding Heal", "Circle of Healing", "Lightwell" }

local function KindOf(id)
    local name = Read(C_Spell.GetSpellName, id)
    if type(name) ~= "string" or P.IsSecret(name) then return "other" end
    if CLEANSES[name] then return "cleanses" end
    if SHIELDS[name] then return "shields" end
    if BUFFS[name] then return "buffs" end
    if DAMAGE[name] then return "damage" end
    for _, w in ipairs(HEAL_WORDS) do if name:find(w, 1, true) then return "heals" end end
    return "other"
end

local spent = {}   -- mana by kind, this fight (or session)

local function ManaShares()
    local total = 0
    for _, v in pairs(spent) do total = total + v end
    if total <= 0 then return nil end
    local list = {}
    for _, k in ipairs(KINDS) do
        if (spent[k.key] or 0) > 0 then list[#list + 1] = { kind = k, amount = spent[k.key] } end
    end
    table.sort(list, function(a, b) return a.amount > b.amount end)
    return total, list
end

-- "Mana 4.2k  ·  heals 72%, cleanses 9%" (the two biggest), or with full, every kind's amount.
function P.ManaLine(full)
    local total, list = ManaShares()
    if not total then return nil end
    local parts = {}
    for i, e in ipairs(list) do
        if not full and i > 2 then break end
        parts[#parts + 1] = full and ("%s %s"):format(e.kind.label, P.Short(e.amount))
            or ("%s %d%%"):format(e.kind.label, math.floor(100 * e.amount / total + .5))
    end
    return ("Mana %s  ·  %s"):format(P.Short(total), table.concat(parts, full and "  ·  " or ", "))
end

local function PaintManaBar(width)
    local total, list = ManaShares()
    for _, t in ipairs(manaBar.parts) do t:Hide() end
    if not total then manaBar:Hide(); return false end
    manaBar:SetWidth(width)
    local x = 0
    for i, e in ipairs(list) do
        local t = manaBar.parts[i]
        local w = math.max(1, width * e.amount / total)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", manaBar, "TOPLEFT", x, 0)
        t:SetSize(w, 6)
        t:SetVertexColor(e.kind.color[1], e.kind.color[2], e.kind.color[3], .9)
        t:Show()
        x = x + w
    end
    manaBar:Show()
    return true
end

-- ---------------------------------------------------------------------------------------------
-- How the fight went: casting, regen and pushback (counted here as you play), the healing mix
-- (from the meter), how low the tank got (Tank.lua, where the game shows its health) and, from all
-- of it, the lessons: the few things to change, most useful first.
-- ---------------------------------------------------------------------------------------------

local stats = { fight = 0, regen = 0, casting = 0, pushed = 0, stopped = 0 }
local castStart, castDone

local HOTS = { ["Renew"] = true, ["Rejuvenation"] = true, ["Regrowth"] = true, ["Lifebloom"] = true }
local GROUP = { ["Prayer of Healing"] = true, ["Holy Nova"] = true, ["Chain Heal"] = true, ["Tranquility"] = true,
    ["Prayer of Mending"] = true, ["Circle of Healing"] = true }

local function BaseName(entry)
    local n = entry.name
    if type(n) ~= "string" or P.IsSecret(n) then return nil end
    return (n:gsub("%s+%d+$", ""))
end

local function Absorbed()
    if P.Get("coachWidget.scope") ~= "overall" and not P.Fighting() then
        local fight = P.Coach and P.Coach.fight
        return fight and fight.absorbs or 0
    end
    local DM = C_DamageMeter
    local kind = Enum and Enum.DamageMeterType and Enum.DamageMeterType.Absorbs
    local session = Session()
    if not (DM and DM.GetCombatSessionSourceFromType and kind and session) then return 0 end
    local ok, data = pcall(DM.GetCombatSessionSourceFromType, session, kind, Read(UnitGUID, "player"))
    return ok and type(data) == "table" and Number(data.totalAmount) or 0
end

-- "Healing  ·  direct 62%  ·  HoTs 25%  ·  shields 13%": where your healing that landed came from.
local function MixLine(list, full)
    local parts = { direct = 0, hots = 0, group = 0, shields = Absorbed() }
    for _, e in ipairs(list) do
        local t, o, base = Number(e.total), Number(e.over), BaseName(e)
        if t and o and base then
            local k = HOTS[base] and "hots" or GROUP[base] and "group" or "direct"
            parts[k] = parts[k] + (t - o)
        end
    end
    local sum = parts.direct + parts.hots + parts.group + parts.shields
    if sum <= 0 then return nil end
    local out = {}
    for _, k in ipairs({ { "direct", "direct" }, { "hots", "HoTs" }, { "group", "group heals" }, { "shields", "shields" } }) do
        local v = parts[k[1]]
        if v > 0 then out[#out + 1] = ("%s %d%%"):format(k[2], math.floor(100 * v / sum + .5)) end
        if not full and #out == 2 then break end
    end
    return "Healing  ·  " .. table.concat(out, "  ·  ")
end

local function Pct(a, b) return b > 0 and math.floor(100 * a / b + .5) or 0 end

local function StatsLine()
    if stats.fight < 1 then return nil end
    local parts = { ("casting %d%%"):format(Pct(stats.casting, stats.fight)), ("regen %d%%"):format(Pct(stats.regen, stats.fight)) }
    if stats.pushed > 0 then parts[#parts + 1] = ("pushed back %d"):format(stats.pushed) end
    if stats.stopped > 0 then parts[#parts + 1] = ("stopped %d"):format(stats.stopped) end
    local low = P.Tank and P.Tank.lowest
    parts[#parts + 1] = low and ("tank low %d%%"):format(math.floor(low + .5)) or "tank low: hidden"
    return ("%ds fight  ·  "):format(math.floor(stats.fight + .5)) .. table.concat(parts, "  ·  ")
end

-- Healing per mana for a row: what landed, over its casts' mana.
local function HPM(entry)
    if entry.hpm then return entry.hpm end   -- the sample's own
    local t, o, n = Number(entry.total), Number(entry.over), entry.casts
    local cost = entry.id and P.ManaCost and P.ManaCost(entry.id) or 0
    if not (t and o and n and n > 0 and cost > 0) then return nil end
    return (t - o) / (n * cost)
end

-- Healing per mana for the whole fight: what landed (and what your shields absorbed) over the mana
-- you spent, and your usual over this session's fights.
local ratios = {}   -- this session's fights
local function FightRatio(list)
    local landed = Absorbed() or 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t then landed = landed + t - (o or 0) end
    end
    local mana = 0
    for _, v in pairs(spent) do mana = mana + v end
    if mana <= 0 or landed <= 0 then return nil end
    return landed / mana
end
local function Usual()
    if #ratios < 2 then return nil end
    local sum = 0
    for _, r in ipairs(ratios) do sum = sum + r end
    return sum / #ratios
end
-- Remember a fight's ratio, once, as it ends.
function P.CoachRecordRatio(list)
    local r = FightRatio(list)
    if r then ratios[#ratios + 1] = r end
    if #ratios > 30 then table.remove(ratios, 1) end
end
local function RatioLine(list)
    local r = FightRatio(list)
    if not r then return nil end
    local usual = Usual()
    return ("Healing per mana %.1f"):format(r) .. (usual and ("  ·  your usual %.1f"):format(usual) or "")
end

-- The fight's lessons, most useful first.
function P.CoachLessons(list)
    local lessons = {}
    local report = P.Coach and P.Coach.last
    for _, line in ipairs(report and report.advice or {}) do lessons[#lessons + 1] = line end
    -- One rank healing far more per mana than another.
    local best, worst
    for _, e in ipairs(list) do
        local v = HPM(e)
        if v and (e.casts or 0) >= 3 and not HOTS[BaseName(e) or ""] then
            if not best or v > best.v then best = { e = e, v = v } end
            if not worst or v < worst.v then worst = { e = e, v = v } end
        end
    end
    if best and worst and best ~= worst and best.v >= worst.v * 1.5 then
        lessons[#lessons + 1] = ("%s heals %.1f per mana, %s only %.1f. Reach for %s when it covers the damage.")
            :format(best.e.name, best.v, worst.e.name, worst.v, best.e.name)
    end
    -- HoTs overhealing.
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if HOTS[BaseName(e) or ""] and t and o and t > 0 and o / t >= .4 then
            lessons[#lessons + 1] = ("%s overhealed %d%%. A HoT pays off on someone taking steady damage, like the tank, not on someone nearly full.")
                :format(BaseName(e), Pct(o, t))
            break
        end
    end
    -- Regen hardly running.
    if stats.fight >= 20 and stats.regen / stats.fight < .25 then
        local regen = P.Mana and P.Mana.BaseRegen and P.Mana.BaseRegen() or 0
        lessons[#lessons + 1] = ("Your regen ran only %d%% of the fight: you cast almost nonstop. Pausing a few seconds between heals lets spirit regen work%s.")
            :format(Pct(stats.regen, stats.fight), regen > 0 and (" (about %d mana every 10 seconds for you)"):format(math.floor(regen * 10 + .5)) or "")
    end
    if stats.pushed >= 3 then
        lessons[#lessons + 1] = ("Damage pushed your casts back %d times. Heal from out of melee and away from cleaves; a shield on yourself stops pushback too."):format(stats.pushed)
    end
    if stats.stopped >= 3 then
        lessons[#lessons + 1] = ("%d heals stopped before finishing. Cancelling a heal the target no longer needs saves mana; if mobs interrupted you, stay out of their reach."):format(stats.stopped)
    end
    -- Much less healing per mana than usual, and where the mana went.
    local r, usual = FightRatio(list), Usual()
    if r and usual and r <= usual * .75 then
        local top, topMana
        for _, e in ipairs(list) do
            local cost = e.id and P.ManaCost and P.ManaCost(e.id) or 0
            local m = (e.casts or 0) * cost
            if m > 0 and (not topMana or m > topMana) then top, topMana = e, m end
        end
        lessons[#lessons + 1] = ("This fight you got %.1f healing per mana, below your usual %.1f.%s"):format(r, usual,
            top and (" Most of your mana went to %s."):format(top.name) or "")
    end
    -- How low the tank got.
    local low = P.Tank and P.Tank.lowest
    if low then
        local total, over = 0, 0
        for _, e in ipairs(list) do
            local t, o = Number(e.total), Number(e.over)
            if t and o then total, over = total + t, over + o end
        end
        if low < 25 then
            lessons[#lessons + 1] = ("The tank dropped to %d%%. Start heals earlier, and keep a shield or Renew on them before big hits."):format(math.floor(low + .5))
        elseif low >= 70 and total > 0 and over / total >= .3 then
            lessons[#lessons + 1] = ("The tank never went below %d%% while you overhealed %d%%. Smaller ranks would have done."):format(math.floor(low + .5), Pct(over, total))
        end
    end
    return lessons
end

local function Short(v)
    local n = Number(v)
    if n then return P.Short(n) end
end

local function PaintMini(list)
    title:SetText("Heal coach  +")
    frame:SetWidth(WIDTH)
    local r = FightRatio(list)
    scopeText:SetText(r and ("%.1f per mana"):format(r) or "last fight")
    for _, region in ipairs({ summary, header, mixText, statsText, ratioText, manaText, manaBar, cleanseText, footer }) do
        region:Hide()
    end
    for _, row in ipairs(rows) do row:Hide() end
    frame:SetHeight(28)
end

local function Paint(list, advice)
    -- The sample (Test frame, /dui unlock) always shows the full pop-up, never the shrunk bar.
    if mini and not list.sample then PaintMini(list); return end
    local S = list.sample   -- canned lines for the sample, so it never mixes in your real numbers
    local open = IsOpen()
    local lessons = list.lessons or (advice and { advice } or {})
    title:SetText(open and "Heal coach  -" or "Heal coach  +")
    frame:SetWidth(open and WIDE or WIDTH)
    -- Folded: your overheal over every heal the meter has plain numbers for, and how many heals.
    local total, over = 0, 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t and o then total, over = total + t, over + o end
    end
    if total > 0 and list.overUnknown then
        summary:SetText(("%d heals  ·  overheal not reported"):format(#list))
    elseif total > 0 then
        summary:SetText(("Overheal %d%%  ·  %d heals"):format(math.floor(100 * over / total + .5), #list))
    elseif #list > 0 then
        summary:SetText(("%d heals  ·  numbers after the fight"):format(#list))
    else
        summary:SetText("No heals yet.")
    end
    summary:SetShown(not open)
    local shown = 0
    header:SetShown(open and #list > 0)
    if open and #list > 0 then
        header:Show()
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -26)
        header:SetText("heal                             casts   landed   over    per mana   overheal")
    end
    if open then
        for i, entry in ipairs(list) do
            if i > math.min(MAX_ROWS, P.Get("coachWidget.rows") or 6) then break end
            shown = i
            local row = Row(i)
            row.icon:SetTexture(entry.icon or 134400)   -- a question mark when the icon is hidden
            pcall(row.name.SetText, row.name, entry.name or "?")
            row.casts:SetText(entry.casts and (entry.casts .. "x") or "")
            local t, o = Number(entry.total), Number(entry.over)
            row.healed:SetText(t and o and Short(t - o) or "")
            row.overAmount:SetText(list.overUnknown and "—" or (o and Short(o) or ""))
            local hpm = HPM(entry)
            row.hpm:SetText(hpm and ("%.1f"):format(hpm) or "")
            local ok = pcall(row.bar.SetMinMaxValues, row.bar, 0, entry.total or 1)
                and pcall(row.bar.SetValue, row.bar, entry.over or 0)
            -- No overheal from the game: no empty bars.
            row.bar:SetShown(ok and not list.overUnknown)
            row.track:SetShown(not list.overUnknown)
            row.value:SetText(list.overUnknown and "—" or (t and t > 0 and o and ("%d%%"):format(math.floor(100 * o / t + .5)) or ""))
            row:Show()
        end
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    -- Opened, the rows sit under the column names.
    for i = 1, shown do
        rows[i]:ClearAllPoints()
        rows[i]:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -40 - (i - 1) * ROW_H)
    end
    local top = open and (44 + shown * ROW_H) or 48
    -- Where the healing came from, then (opened) how the fight went.
    local mix = S and (open and S.mixFull or S.mix) or MixLine(list, open)
    mixText:ClearAllPoints()
    mixText:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    mixText:SetWidth((open and WIDE or WIDTH) - 16)
    mixText:SetText(mix or "")
    mixText:SetShown(mix ~= nil)
    if mix then top = top + 16 end
    local st = open and (S and S.stats or StatsLine())
    statsText:ClearAllPoints()
    statsText:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    statsText:SetWidth(WIDE - 16)
    statsText:SetText(st or "")
    statsText:SetShown(st and true or false)
    if st then top = top + 16 end
    -- Mana spent: one short line folded; opened, the split as a bar with the amounts under it.
    local ml = S and (open and S.manaFull or S.mana) or P.ManaLine(open)
    manaText:ClearAllPoints()
    manaText:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    manaText:SetWidth((open and WIDE or WIDTH) - 16)
    manaText:SetText(ml or "")
    manaText:SetShown(ml ~= nil)
    manaBar:Hide()
    if ml then
        top = top + 16
        if open then
            manaBar:ClearAllPoints()
            manaBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
            if not S and PaintManaBar(WIDE - 16) then top = top + 12 end
        end
    end
    local rl = S and S.ratio or RatioLine(list)
    ratioText:ClearAllPoints()
    ratioText:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    ratioText:SetText(rl or "")
    ratioText:SetShown(rl ~= nil)
    if rl then top = top + 16 end
    local cl = S and S.cleanse or P.CleanseLine()
    cleanseText:ClearAllPoints()
    cleanseText:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    cleanseText:SetText(cl or "")
    cleanseText:SetShown(cl ~= nil)
    if cl then top = top + 16 end
    footer:ClearAllPoints()
    footer:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    footer:SetWidth((open and WIDE or WIDTH) - 16)
    -- The lessons: folded, the most useful one (and the next, when that one came again); opened, up to four.
    local shownLessons = {}
    for i, l in ipairs(lessons) do
        if i > (open and 4 or (list.again and 2 or 1)) then break end
        shownLessons[#shownLessons + 1] = (open and #lessons > 1) and ("•  " .. l) or l
    end
    local text = table.concat(shownLessons, "\n")
    footer:SetText(text)
    footer:Show()   -- the shrunk bar hides it
    local h = footer.GetStringHeight and footer:GetStringHeight()
    frame:SetHeight(top + 10 + ((text ~= "" and type(h) == "number" and h > 0) and h + 4 or 0))
end

local casts = {}   -- this fight's casts by spell id, for the counts (plain ids only)

function P.CoachWindowUpdate()
    if not P.Get("coachWidget.enabled") and not P.Unlocked() then
        if frame then frame:Hide() end
        return
    end
    Build()
    scopeText:SetText(P.Get("coachWidget.scope") == "overall" and "this session" or "last fight")
    if P.Unlocked() then
        local list = {}
        for _, s in ipairs(SAMPLE) do
            list[#list + 1] = { name = s[1], total = s[4], over = 0, casts = s[2], hpm = s[3], icon = s[5] }
        end
        -- Overheal isn't reported by the game (Coach.lua), so the sample doesn't pretend it is.
        list.overUnknown = true
        list.sample = {
            mix = "Healing  ·  direct 62%  ·  HoTs 25%",
            mixFull = "Healing  ·  direct 62%  ·  HoTs 25%  ·  shields 13%",
            mana = "Mana 4.2k  ·  heals 72%, cleanses 9%",
            manaFull = "Mana 4.2k  ·  heals 3k  ·  cleanses 380  ·  shields 340  ·  buffs 480",
            ratio = "Healing per mana 3.1  ·  your usual 2.8",
            cleanse = "Cleanses 3  ·  1.6 s average (0.9 to 3.2)",
            stats = "48s fight  ·  casting 62%  ·  regen 18%  ·  pushed back 4  ·  tank low 35%",
        }
        -- Lessons the coach can really give from the game's numbers (overheal isn't one of them).
        list.lessons = { "Heal 2 heals 4.1 per mana, Greater Heal 4 only 2.3. Reach for Heal 2 when it covers the damage.",
            "Your regen ran only 18% of the fight: you cast almost nonstop. Pausing a few seconds between heals lets spirit regen work (about 560 mana every 10 seconds for you).",
            "Damage pushed your casts back 4 times. Heal from out of melee and away from cleaves; a shield on yourself stops pushback too." }
        Paint(list)
        P.HangFrom(frame, anchor)
        frame:Show()
        return
    end
    local here = (P.Get("coachWidget.where") == "anywhere" or P.InInstance()) and P.Healing()
    if not here or (After() and not popped and not mini) then frame:Hide(); return end
    local list = {}
    -- The last fight, out of one: the coach's own per-fight numbers (the meter's current session adds up
    -- across fights). Mid-fight or for the session: the meter as it is.
    local spellsList
    local fight = P.Coach and P.Coach.fight
    if P.Get("coachWidget.scope") ~= "overall" and not P.Fighting() and fight then
        spellsList = {}
        for _, e in ipairs(fight.list) do
            spellsList[#spellsList + 1] = { spellID = e.id, totalAmount = e.total, overkillAmount = e.over }
        end
    else
        local data = Data()
        spellsList = data and data.combatSpells or {}
    end
    for _, s in ipairs(spellsList) do
        local id, total, over = s.spellID, s.totalAmount, s.overkillAmount
        local entry = { name = SpellLabel(id), total = total, over = over }
        local plainID = Number(id)
        entry.id = plainID
        if plainID then entry.icon = Read(C_Spell.GetSpellTexture, plainID) end
        entry.casts = plainID and casts[plainID]
        list[#list + 1] = entry
    end
    -- A pop-up with nothing to say stays away.
    if After() and #list == 0 and not mini then popped = false; frame:Hide(); return end
    -- The game's meter can leave the overheal out (every spell's at 0): then it's unknown, not none.
    local anyOver, plainTotals = false, 0
    for _, e in ipairs(list) do
        local t, o = Number(e.total), Number(e.over)
        if t and t > 0 then plainTotals = plainTotals + 1 end
        if o and o > 0 then anyOver = true end
    end
    list.overUnknown = plainTotals > 0 and not anyOver
    list.lessons = P.CoachLessons(list)
    -- The same top lesson as last fight: marked Again, with the next one shown under it, so there's
    -- something new while the habit stays in sight.
    local topKey = LessonKey(list.lessons[1])
    if topKey and topKey == lastLessonKey then
        list.lessons[1] = "Again: " .. list.lessons[1]
        list.again = true
    end
    Paint(list)
    P.HangFrom(frame, anchor)
    frame:Show()
    if pendingRatio then
        P.CoachRecordRatio(pendingRatio)
        pendingRatio = nil
        lastLessonKey = topKey
    end
end

-- Pop up, folded, once the fight's numbers are in.
function P.CoachWindowPop()
    popped, poppedOpen, popUntil, mini = true, false, GetTime() + POP_SECONDS, false
    -- This fight's healing per mana joins the session's, once, after it's shown against the ones before.
    if P.Coach and P.Coach.fight and P.Coach.fight ~= recordedFight then
        recordedFight = P.Coach.fight
        local list = {}
        for _, e in ipairs(P.Coach.fight.list) do list[#list + 1] = { total = e.total, over = e.over } end
        pendingRatio = list
    end
    pcall(P.CoachWindowUpdate)
end

-- For the offline tests: what the folded line and a row say.
function P.CoachWindowSummary() return summary and summary._text end
function P.CoachWindowFooter() return footer and footer._text end
function P.CoachWindowRow(i)
    local r = rows[i]
    if not r then return nil end
    return { name = r.name._text, healed = r.healed._text, over = r.overAmount._text, pct = r.value._text, hpm = r.hpm._text }
end

local events = CreateFrame("Frame")
pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_DELAYED",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
    pcall(events.RegisterUnitEvent, events, e, "player")
end
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
    events:RegisterEvent(e)
end
pcall(events.RegisterEvent, events, "UNIT_AURA")
events:SetScript("OnEvent", function(_, event, unit, info, spellID)
    if event == "UNIT_AURA" then
        if type(unit) == "string" and not P.IsSecret(unit) and (unit == "player" or unit:match("^party%d$") or unit:match("^raid%d+$")) then
            pcall(OnAura, unit, info)
        end
        return
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        if unit == "player" and P.Fighting() then castStart, castDone = GetTime(), event == "UNIT_SPELLCAST_CHANNEL_START" end
        return
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if unit == "player" and castStart then
            stats.casting = stats.casting + (GetTime() - castStart)
            if not castDone then stats.stopped = stats.stopped + 1 end
            castStart = nil
        end
        return
    elseif event == "UNIT_SPELLCAST_DELAYED" then
        if unit == "player" and P.Fighting() then stats.pushed = stats.pushed + 1 end
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit == "player" then castDone = true end
        local id = unit == "player" and Number(spellID)
        if id then
            casts[id] = (casts[id] or 0) + 1
            if IsCleanse(id) then cleanse.casts = cleanse.casts + 1; lastCleanse = GetTime() end
            local cost = P.ManaCost and P.ManaCost(id) or 0
            if cost > 0 then local k = KindOf(id); spent[k] = (spent[k] or 0) + cost end
        end
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- The pop-up goes when the next fight starts, or shrinks to its title.
        if Shrinks() and (popped or mini) then mini, poppedOpen = true, false end
        popped = false
        if P.Get("coachWidget.scope") ~= "overall" then
            casts, cleanse, debuffs, spent = {}, { casts = 0, times = {} }, {}, {}
            stats = { fight = 0, regen = 0, casting = 0, pushed = 0, stopped = 0 }
            if P.Tank then P.Tank.lowest = nil end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- The meter's numbers turn plain a moment after the fight (and the coach's advice is ready).
        C_Timer.After(1.7, function()
            if After() then P.CoachWindowPop() else pcall(P.CoachWindowUpdate) end
        end)
    end
    pcall(P.CoachWindowUpdate)
end)
-- Mid-fight, look again every second: the bars fill as you heal.
events:SetScript("OnUpdate", function(_, dt)
    -- The fight's clock, and how much of it your regen ran (outside the five-second rule).
    if P.Fighting() then
        stats.fight = stats.fight + dt
        if P.Mana and P.Mana.InRule and not P.Mana.InRule() then stats.regen = stats.regen + dt end
    end
    tick = tick + dt
    if tick < 1 then return end
    tick = 0
    if frame and frame:IsShown() and P.Fighting() then pcall(P.CoachWindowUpdate) end
    -- Folded and left alone, the pop-up goes after a while; opened (or pointed at), it stays.
    if popped and not poppedOpen and GetTime() >= popUntil and frame and not (frame.IsMouseOver and frame:IsMouseOver()) then
        popped = false
        if Shrinks() then
            mini = true
            pcall(P.CoachWindowUpdate)
        else
            frame:Hide()
        end
    end
end)
api.On("UnlockChanged", function() pcall(P.CoachWindowUpdate) end)
