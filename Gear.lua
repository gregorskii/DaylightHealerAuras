local _, P = ...
if P.Plugin.off then return end

-- Your gear as a healer, in the Heal Stats box beside the minimap:
--   * the best case: what your gear could heal a second casting your own mix of heals without a
--     pause and nothing overhealed, and how long your mana lasts doing it;
--   * your fights against it: the last one, your average and your best (kept across sessions);
--   * what a little more of each stat is worth to you.
-- What a heal does comes from its tooltip, which already counts your +healing and talents (its
-- green numbers), so gear isn't added again; crit isn't in the tooltip, so it's added here. Your
-- mix is the casts of your last fights. /dui aura gear says where each number comes from.

P.Gear = {}
local Number, Read = P.Number, P.Read
local KEEP = 60        -- fights kept for your average and best
local MIN_FIGHT = 15   -- seconds: shorter fights swing HPS too much to compare
local GCD = 1.5
local PRESSED = 50     -- tank health (%) under which a fight needed all the healing you had
local FIGHT_LEN = 60   -- seconds: the fight length for "sustained" before you have fights of your own
local TARGET_COVER = .8 -- of the damage your group took: the rest is self-heals, bandages, potions,
                        -- regen, and what a pull's end leaves to drink back
-- Raid medians for reference (not targets: they go stale), in the tooltip: Hyjal Summit, Warcraft
-- Logs, Kami's analysis of 2026-12-10 (kami-labs.fr). Only the healers it gave a number for.
local RAID_MEDIAN = { PRIEST = 596, DRUID = 679 }
local CRIT_BONUS = .5  -- a crit heals 150%

-- The school your heals crit in: holy for priests and paladins, nature for druids and shamans.
local SCHOOL = { PRIEST = 2, PALADIN = 2, DRUID = 4, SHAMAN = 4 }

-- A run summary's fight (RunSummary.lua) as a fight here, or nil when it's too short or healed
-- nothing.
local function FromReport(report, at, ratio)
    local dur = report and Number(report.duration)
    if not (dur and dur >= MIN_FIGHT) then return nil end
    local landed, casts, healed, total, over = 0, {}, {}, 0, 0
    for _, e in ipairs(report.list or {}) do
        local t, o = Number(e.total), Number(e.over)
        if t then landed = landed + t - (o or 0); total = total + t; over = over + (o or 0) end
        if e.id and (e.casts or 0) > 0 then
            casts[e.id] = e.casts
            healed[e.id] = t and (t - (o or 0)) or nil
        end
    end
    if landed <= 0 then return nil end
    local casting = Number(report.casting)
    return { at = at, hps = landed / dur, dur = dur, casting = casting, casts = casts, healed = healed,
        tankLow = Number(report.tankLow), group = report.group,
        -- What there was to heal: the group's damage taken; and what you healed of it (with your
        -- shields' absorbs, which the damage taken leaves out or counts, depending on the meter).
        need = Number(report.taken) and Number(report.taken) > 0 and Number(report.taken) / dur or nil,
        healedAll = landed + (Number(report.absorbed) or 0),
        ratio = Number(ratio or report.ratio),
        overShare = (not report.overUnknown and total > 0) and over / total or nil }
end

local function DB()
    if type(DaylightHealerAurasRunDB) ~= "table" then DaylightHealerAurasRunDB = {} end
    local db = DaylightHealerAurasRunDB
    if type(db.gear) ~= "table" then db.gear = { fights = {} } end
    -- Once: the fights the run summary already kept (the last run and one under way), so your
    -- history starts with them rather than empty.
    -- (3: again, keeping each heal's healing, casting, per mana and overheal; fights recorded
    -- since stay.)
    if (tonumber(db.gear.imported) or 0) < 3 then
        db.gear.imported = 3
        local fights = {}
        for _, which in ipairs({ "last", "run" }) do
            local r = db[which]
            for _, f in ipairs(type(r) == "table" and r.fights or {}) do
                local g = FromReport(f.report, r.start, f.ratio)
                if g then fights[#fights + 1] = g end
            end
        end
        local from = 0
        for _, which in ipairs({ "last", "run" }) do
            local r = db[which]
            if type(r) == "table" and r.start then from = math.max(from, r.start) end
        end
        for _, f in ipairs(db.gear.fights) do
            if (f.at or 0) > from then fights[#fights + 1] = f end   -- (older ones were imported)
        end
        while #fights > KEEP do table.remove(fights, 1) end
        db.gear.fights = fights
    end
    return db.gear
end
local function Now() return (type(time) == "function" and time()) or math.floor(GetTime()) end

-- Your stats now: { heal, crit (percent), regen (mana a second while casting), mp5, int, spirit,
-- mana }. Anything the game doesn't say is nil.
function P.Gear.Stats()
    local _, class = Read(UnitClass, "player")
    local school = SCHOOL[class] or 2
    local s = {}
    s.heal = Number(Read(GetSpellBonusHealing))
    s.crit = Number(Read(GetSpellCritChance, school))
    if type(GetManaRegen) == "function" then
        local ok, base, casting = pcall(GetManaRegen)
        s.regenBase = ok and Number(base) or nil
        s.regen = ok and Number(casting) or nil
        s.mp5 = s.regen and s.regen * 5 or nil
    end
    s.int = Number(Read(UnitStat, "player", 4))
    s.spirit = Number(Read(UnitStat, "player", 5))
    s.mana = Number(Read(UnitPowerMax, "player", 0))
    return s
end

local function Description(id)
    local text = Read(C_Spell and C_Spell.GetSpellDescription, id) or Read(GetSpellDescription, id)
    if type(text) == "string" and not P.IsSecret(text) then return (text:gsub(",", "")) end
end

-- What one cast of a heal does, from its tooltip: { amount, hot, seconds (a HoT's length) }.
-- A direct heal's average ("for 1219 to 1369"), or a HoT's whole ("152 damage over 15 sec").
function P.Gear.HealOf(id)
    local text = id and Description(id)
    if not text then return nil end
    -- A HoT first: "for 1000 over 15 sec" reads as a direct heal's "for 1000" otherwise.
    local over, secs = text:match("(%d+) damage over (%d+) sec")
    if not over then over, secs = text:match("(%d+) over (%d+) sec") end
    if over then return { amount = tonumber(over), hot = true, seconds = tonumber(secs) } end
    -- A shield: what it absorbs (the meter counts it with your healing).
    local absorb = text:match("[Aa]bsorb%a* (%d+) damage")
    if absorb then return { amount = tonumber(absorb), absorb = true } end
    local direct = P.Coach and P.Coach.HealOf and P.Coach.HealOf(id)
    -- A heal that jumps (Prayer of Mending): every jump heals, so a cast is its heal that many times.
    local jumps = text:match("[Jj]umps up to (%d+) times") or text:match("(%d+) charges")
    if direct and jumps then return { amount = direct * tonumber(jumps), jumps = tonumber(jumps), each = direct } end
    if direct then return { amount = direct } end
end

-- The spellbook's top rank of a spell by name, or nil.
local function BookID(name)
    if type(name) ~= "string" then return nil end
    local best, bestRank
    local tabs = Number(Read(GetNumSpellTabs)) or 0
    for t = 1, tabs do
        local ok, _, _, offset, count = pcall(GetSpellTabInfo, t)
        if ok and Number(offset) and Number(count) then
            for i = offset + 1, offset + count do
                local okN, n, sub, sid = pcall(GetSpellBookItemName, i, "spell")
                sid = okN and Number(sid) or nil
                if sid and n == name then
                    local rank = type(sub) == "string" and tonumber(sub:match("(%d+)")) or 1
                    if not bestRank or rank > bestRank then best, bestRank = sid, rank end
                end
            end
        end
    end
    return best
end
P.Gear.BookID = BookID

-- The spell you cast for a meter id: the meter files some heals under their effect's id (Prayer
-- of Mending's heal), which has no cost and not the spell's tooltip; the spellbook's spell of the
-- same name has both.
local function CastSpell(id)
    if P.ManaCost and P.ManaCost(id) > 0 then return id end
    local name = Read(C_Spell and C_Spell.GetSpellName, id) or Read(GetSpellInfo, id)
    if type(name) == "string" and not P.IsSecret(name) then return BookID(name) or id end
    return id
end

-- What a cast healed on average in your fights (what landed over its casts), or nil.
local function Observed(id)
    local t, n = 0, 0
    for _, f in ipairs(DB().fights) do
        local h, c = f.healed and f.healed[id], f.casts and f.casts[id]
        if h and c and c > 0 then t, n = t + h, n + c end
    end
    return n > 0 and t / n or nil
end

-- A spell's cast time in seconds (an instant takes the global cooldown).
local function CastTime(id)
    local ms
    if C_Spell and C_Spell.GetSpellInfo then
        local info = Read(C_Spell.GetSpellInfo, id)
        ms = type(info) == "table" and Number(info.castTime) or nil
    end
    if not ms and type(GetSpellInfo) == "function" then
        local ok, _, _, _, castTime = pcall(GetSpellInfo, id)
        ms = ok and Number(castTime) or nil
    end
    return math.max(GCD, (ms or 0) / 1000), (ms or 0) / 1000
end

-- Before any fight: your heals' top ranks from the spellbook, one cast each. { [id] = 1 }
local BOOK_HEALS = {
    ["Heal"] = true, ["Greater Heal"] = true, ["Flash Heal"] = true, ["Renew"] = true,
    ["Healing Touch"] = true, ["Regrowth"] = true, ["Rejuvenation"] = true,
    ["Healing Wave"] = true, ["Lesser Healing Wave"] = true, ["Holy Light"] = true, ["Flash of Light"] = true,
}
function P.Gear.BookMix()
    local top = {}
    local tabs = Number(Read(GetNumSpellTabs)) or 0
    for t = 1, tabs do
        local ok, _, _, offset, count = pcall(GetSpellTabInfo, t)
        if ok and Number(offset) and Number(count) then
            for i = offset + 1, offset + count do
                local okN, name, sub, id = pcall(GetSpellBookItemName, i, "spell")
                id = okN and Number(id) or nil
                if id and BOOK_HEALS[name] then
                    local rank = type(sub) == "string" and tonumber(sub:match("(%d+)")) or 1
                    if not top[name] or rank > top[name].rank then top[name] = { id = id, rank = rank } end
                end
            end
        end
    end
    local mix = {}
    for _, v in pairs(top) do mix[v.id] = 1 end
    return mix
end

-- Your mix: casts by spell over the fights kept. { [id] = casts }
function P.Gear.Mix()
    local mix = {}
    for _, f in ipairs(DB().fights) do
        for key, n in pairs(f.casts or {}) do
            local id = tonumber(key)
            if id then mix[id] = (mix[id] or 0) + n end
        end
    end
    return mix
end

-- The best case for a mix with stats: { hps, mps (mana a second), lasts (seconds of mana, nil
-- when your regen keeps up), per10 (HPS from +10 healing), perCrit (HPS from +1% crit),
-- perMp5 (seconds more from +5 MP5), heals = { { id, amount, cast, casts, cost } } }, or nil
-- when no heal in it has a tooltip amount.
function P.Gear.BestCase(mix, s)
    s = s or P.Gear.Stats()
    local crit = (s.crit or 0) / 100
    local heal, time, mana, coef, direct = 0, 0, 0, 0, 0
    local heals = {}
    for id, n in pairs(mix or {}) do
        local cid = n > 0 and CastSpell(id) or id
        local h = n > 0 and (P.Gear.HealOf(cid) or (cid ~= id and P.Gear.HealOf(id)))
        if h and h.amount and h.amount <= 0 then h = nil end
        -- A heal whose tooltip reads as one heal though the meter shows more a cast (Prayer of
        -- Mending's jumps, when its tooltip doesn't say how many): what it healed a cast in your
        -- fights, when that's more.
        if h and not h.hot and not h.absorb and not h.jumps then
            local seen = Observed(id)
            if seen and seen > h.amount * 1.5 then h = { amount = seen, seen = true } end
        end
        if h and h.amount and h.amount > 0 then
            local t, cast = CastTime(cid)
            local cost = P.ManaCost and P.ManaCost(cid) or 0
            local mult = (h.hot or h.absorb or h.seen) and 1 or (1 + CRIT_BONUS * crit)
            heal = heal + n * h.amount * mult
            time = time + n * t
            mana = mana + n * cost
            -- How much of +healing the spell gets: its cast time over 3.5 s (a HoT, its length
            -- over 15 s), the usual rule; talents that add to it aren't counted, so it's "about".
            -- (A shield gets a tenth; a jumping heal, a 1.5 s cast's share on each jump.)
            local c = h.hot and math.min(1, (h.seconds or 15) / 15) or h.absorb and .1
                or math.min(1, math.max(cast, GCD) / 3.5) * (h.jumps or 1)
            coef = coef + n * c * mult
            if not (h.hot or h.absorb or h.seen) then direct = direct + n * h.amount end
            heals[#heals + 1] = { id = cid, amount = h.amount, hot = h.hot, absorb = h.absorb, jumps = h.jumps, seen = h.seen,
                cast = t, casts = n, cost = cost }
        end
    end
    if time <= 0 then return nil end
    table.sort(heals, function(a, b) return a.casts > b.casts end)
    local out = { hps = heal / time, mps = mana / time, hpm = mana > 0 and heal / mana or nil, per10 = 10 * coef / time,
        perCrit = CRIT_BONUS * .01 * direct / time, heals = heals }
    local regen = s.regen or 0
    if s.mana and s.mana > 0 and out.mps > regen then
        out.lasts = s.mana / (out.mps - regen)
        -- +5 MP5 is a mana a second more.
        out.perMp5 = out.mps > regen + 1 and (s.mana / (out.mps - regen - 1) - out.lasts) or nil
    end
    return out
end

-- What the best case comes to over a fight of `secs` on your mana: all of it when your mana and
-- regen cover that long, else the share they pay for (you drink between pulls, so a fight starts
-- full).
function P.Gear.Sustained(best, s, secs)
    if not best then return nil end
    s = s or P.Gear.Stats()
    if not best.lasts or best.mps <= 0 then return best.hps end
    local afford = (s.mana or 0) / secs + (s.regen or 0)
    return best.hps * math.min(1, afford / best.mps)
end

-- The best case: from your fights' mix, else your spellbook's top ranks (best.book = true).
function P.Gear.Best(s)
    local best = P.Gear.BestCase(P.Gear.Mix(), s)
    if best then return best end
    best = P.Gear.BestCase(P.Gear.BookMix(), s)
    if best then best.book = true end
    return best
end

-- A fight the coach read (P.CoachFightReport): its HPS, and your casts for the mix. Fights under
-- MIN_FIGHT seconds don't count.
function P.GearRecordFight(report)
    local f = FromReport(report, Now())
    if not f then return end
    local fights = DB().fights
    fights[#fights + 1] = f
    while #fights > KEEP do table.remove(fights, 1) end
end

-- Your fights: { last, average, best, n } in HPS, or nil before the first.
function P.Gear.History()
    local fights = DB().fights
    if #fights == 0 then return nil end
    local sum, best = 0, 0
    local function avg(key)
        local t, n = 0, 0
        for _, f in ipairs(fights) do if f[key] then t, n = t + f[key], n + 1 end end
        return n > 0 and t / n or nil
    end
    -- How much of a fight you spent casting: the cast bars' time, and a global cooldown for each
    -- instant (Renew, Prayer of Mending, a shield: the fight's clock only counts cast bars).
    local instant = {}
    for _, f in ipairs(fights) do
        sum = sum + f.hps
        if f.hps > best then best = f.hps end
        if f.casting and f.dur and f.dur > 0 then
            local busy = f.casting
            for key, n in pairs(f.casts or {}) do
                local id = tonumber(key)
                if id then
                    if instant[id] == nil then
                        local _, cast = CastTime(CastSpell(id))
                        instant[id] = cast <= 0
                    end
                    if instant[id] then busy = busy + n * GCD end
                end
            end
            f.castShare = math.min(1, busy / f.dur)
        end
    end
    -- Casting only means something when there was healing to do: the fights where the tank fell
    -- under half (where the game showed it). An easy pull needs little casting, and casting more
    -- in one only overheals.
    local pt, pn = 0, 0
    for _, f in ipairs(fights) do
        if f.castShare and f.tankLow and f.tankLow < PRESSED then pt, pn = pt + f.castShare, pn + 1 end
    end
    -- What there was to heal, from fights in a party or alone where the meter said (in a raid the
    -- other healers share it): the damage taken a second, your HPS over the same fights, and the
    -- share of it you healed.
    local needSum, hpsSum, nn, healedT, takenT = 0, 0, 0, 0, 0
    for _, f in ipairs(fights) do
        if f.need and f.group ~= "raid" then
            needSum, hpsSum, nn = needSum + f.need, hpsSum + f.hps, nn + 1
            healedT, takenT = healedT + (f.healedAll or f.hps * f.dur), takenT + f.need * f.dur
        end
    end
    return { last = fights[#fights].hps, average = sum / #fights, best = best, n = #fights,
        need = nn > 0 and needSum / nn or nil, needHps = nn > 0 and hpsSum / nn or nil, needN = nn,
        cover = takenT > 0 and math.min(1, healedT / takenT) or nil,
        castShare = avg("castShare"), castPressed = pn > 0 and pt / pn or nil, pressed = pn,
        dur = avg("dur"), ratio = avg("ratio"), overShare = avg("overShare") }
end

local function Clock(secs)
    secs = math.floor(secs + .5)
    if secs >= 3600 then return ("%dh %02dm"):format(math.floor(secs / 3600), math.floor(secs % 3600 / 60)) end
    return ("%d:%02d"):format(math.floor(secs / 60), secs % 60)
end
P.Gear.Clock = Clock

-- ---------------------------------------------------------------------------------------------
-- Heal Stats: two small boxes docked beside the minimap (Daylight UI's info panel), folded away
-- together with their tab (> on their outer edge folds them away; < on the spot brings them back):
--   * Gear: your stats from your gear (healing, crit, MP5 while casting, mana), what that gear
--     could heal at best and how long your mana lasts doing it;
--   * Targets: you against the ideal, on each thing you control: HPS, healing per mana, how much
--     of a fight you spend casting and overheal, each with its target, and one line on what to
--     work on first.
-- They dock the way Glowey's Essentials stat box does (against the minimap panel's left edge,
-- bottoms level with it, growing up and out), just left of that box or its tab; their own opener
-- sits just above Glowey's tab, and rides the boxes' outer edge while they're out. The tab shows only while the mouse is on the panel, the boxes
-- or the tab, as that box's does.
--
-- The targets, from the ideal (the best case: your mix of heals cast without a pause, nothing
-- overhealed), allowing for what a fight is: casting 70% of it and overhealing 20%.
-- dock: "minimap" (beside it, as Glowey's stat box docks) or "free" (moved with /dui unlock).
P.defaults.gearBox = { enabled = true, open = true, dock = "minimap" }
local api = P.API.For(P.ID)
local anchor   -- the free spot: Daylight UI's mover places it (/dui unlock)

local TARGET_CAST, TARGET_OVER = .7, .2
P.Gear.TARGET_CAST, P.Gear.TARGET_OVER = TARGET_CAST, TARGET_OVER
local box, tab   -- box: Gear on top, Targets under it, in one panel
local ROW_H, BOX_W, PAD, TITLE_H, GAP = 18, 230, 9, 16, 6
local COL_T, CELL_GAP = 52, 14   -- the target column's width; the gap between the stat grid's two columns
local LABEL_W, VALUE_W, BAR_H = 74, 44, 6   -- a bar line: its label, its value, and the bar between
local AMBER = { 1, .65, .25 }
local GOLD, GREEN, DIM = { 1, .82, .35 }, { .45, .85, .55 }, { .7, .7, .75 }
P.Gear.lastPaint = nil   -- what the boxes say, for the tests: { gear = { { label, value } }, targets = { { label, you, target } }, focus }

local function Shown(f) return type(f) == "table" and f.IsShown and f:IsShown() and f or nil end
local function Host()
    return Shown(Read(P.API.GetFrame, "infopanel")) or Read(P.API.GetFrame, "minimap") or _G.Minimap
end
local function Edge(f, fn)
    local ok, v = pcall(f[fn], f)
    return ok and Number(v) or nil
end

-- Docks the boxes the way Glowey's Essentials stat box docks: flush against the minimap panel's
-- left edge, bottoms level with the panel's bottom, growing up and out to the left; the tab
-- riding the boxes' outer edge, level with that bottom, while they're out. Two differences: our
-- opener (folded) sits on the panel's edge just above Glowey's tab, and the boxes start just
-- left of whatever Glowey shows at the corner (its tab folded, its box out), never over it.
local DOCK_GAP = 1   -- against the panel, as Glowey's box and tab sit
local TAB_H = 34

-- A frame's left, bottom, top (shown or not: Glowey's tab hides until pointed at, but keeps its
-- place), or nil.
local function Span(f)
    if type(f) ~= "table" or not f.GetRect then return nil end
    local ok, l, b, w, h = pcall(f.GetRect, f)
    l, b, w, h = ok and Number(l), ok and Number(b), ok and Number(w), ok and Number(h)
    if not (l and b and w and h) or w <= 0 then return nil end
    return l, b, b + h
end

function P.GearBoxPlace()
    if not box then return end
    local host = Host()
    tab:ClearAllPoints()
    box:ClearAllPoints()
    -- Free: where you put it with /dui unlock (the boxes out from the spot's right side, the tab
    -- on their outer edge, or alone on the spot when folded).
    local free = P.Get("gearBox.dock") == "free"
    pcall(api.SuspendMover, "gearBox", not free)
    if free then
        box:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, 0)
        if P.Get("gearBox.open") then tab:SetPoint("TOPRIGHT", box, "TOPLEFT", -2, 0)
        else tab:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, 0) end
        return
    end
    if not host then
        tab:SetPoint("RIGHT", UIParent, "RIGHT", -4, 120)
        box:SetPoint("BOTTOMRIGHT", tab, "BOTTOMLEFT", -2, 0)
        return
    end
    local hl, hb = Span(host)
    local gTab = _G.DaylightEssentialsStatsTab
    local body = Shown(_G.DaylightEssentialsStats)
    if body and (Edge(body, "GetWidth") or 0) < 20 then body = nil end
    -- How far Glowey's tab or box reaches out left of the panel, of whichever of them shares the
    -- height from `from` to `to` above the panel's bottom; 0 when none does.
    local function far(from, to)
        local out = 0
        if not (hl and hb) then return out end
        for _, f in ipairs({ gTab or false, body or false }) do
            local l, b, t = Span(f)
            if l and b < hb + to and t > hb + from and hl - l > out then out = hl - l end
        end
        return out
    end
    local open = P.Get("gearBox.open")
    -- The tab, folded: flush against the panel at its bottom corner; above Glowey's tab when
    -- that one's there.
    local ty = 0
    local _, gb, gt = Span(gTab)
    if gb and hb and gb < hb + TAB_H and gt > hb then ty = gt - hb + GAP end
    -- The boxes: flush against the panel, bottoms level with its, growing up; just left of
    -- Glowey's tab or box where they'd meet.
    local tall = math.max(Edge(box, "GetHeight") or 0, TAB_H)
    local out = far(0, tall)
    box:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", -DOCK_GAP - (out > 0 and out + GAP or 0), 0)
    if open then
        tab:SetPoint("BOTTOMRIGHT", box, "BOTTOMLEFT", -2, 0)          -- open: on the outer edge
    else
        tab:SetPoint("BOTTOMRIGHT", host, "BOTTOMLEFT", -DOCK_GAP, ty) -- folded: flush, at the corner
    end
end

-- Where everything is, for /dui aura gear: { "name left,bottom wxh" }.
function P.Gear.Where()
    local out = {}
    local function at(name, f)
        if type(f) ~= "table" or not f.GetRect then out[#out + 1] = name .. ": none"; return end
        local ok, l, b, w, h = pcall(f.GetRect, f)
        l, b, w, h = Number(l), Number(b), Number(w), Number(h)
        out[#out + 1] = (ok and l and b and w and h) and ("%s: %d,%d %dx%d%s"):format(name, l, b, w, h, Shown(f) and "" or " (hidden)")
            or (name .. ": ?")
    end
    at("panel", Host())
    at("minimap", Read(P.API.GetFrame, "minimap"))
    at("buffs", Read(P.API.GetFrame, "buffs"))
    at("Glowey box", _G.DaylightEssentialsStats)
    at("Glowey tab", _G.DaylightEssentialsStatsTab)
    at("Heal Stats", box)
    at("tab", tab)
    return out
end

-- The tab shows while the mouse is on the panel, the box or the tab, and fades once it leaves.
local watching = false
local function Near()
    for _, f in ipairs({ tab, box, Host() }) do
        if Shown(f) and f.IsMouseOver then
            local ok, over = pcall(f.IsMouseOver, f)
            if ok and over == true then return true end
        end
    end
    return false
end
local TAB_REST = 0   -- the tab at rest: hidden; it shows while you point at the panel, as Glowey's does
local function FadeTab(alpha)
    if not tab then return end
    if alpha == 0 then alpha = TAB_REST end
    if not pcall(P.API.Fade, tab, alpha, "FAST") then tab:SetAlpha(alpha) end
end
local watcher = CreateFrame("Frame")
local since = 0
local function Watch(_, dt)
    since = since + dt
    if since < .1 then return end
    since = 0
    if not Near() then
        FadeTab(0)
        watching = false
        watcher:SetScript("OnUpdate", nil)
    end
end
local function HoverStart()
    FadeTab(1)
    if not watching then
        watching, since = true, 0
        watcher:SetScript("OnUpdate", Watch)
    end
end
P.GearTabHover = HoverStart
local hooked, placeHooked = {}, {}
-- The frame and what's in it (the minimap, its data texts), a few levels down: a parent takes no
-- OnEnter while the mouse is on a child, so the children too, as Glowey's tab does. Only frames
-- that already take the mouse (hooking one that doesn't can turn its mouse on and steal clicks),
-- and none that's protected in a fight (it waits for the next pass).
local function TakesMouse(f)
    local ok, on = pcall(f.IsMouseMotionEnabled or f.IsMouseEnabled, f)
    if ok and on == true then return true end
    ok, on = pcall(f.IsMouseEnabled, f)
    return ok and on == true
end
local function HookHover(f, depth)
    depth = depth or 0
    if type(f) ~= "table" or hooked[f] or type(f.HookScript) ~= "function" then return end
    if P.Fighting() then return end
    hooked[f] = true
    if TakesMouse(f) then pcall(f.HookScript, f, "OnEnter", HoverStart) end
    if depth < 3 and type(f.GetChildren) == "function" then
        local kids = { pcall(f.GetChildren, f) }
        if kids[1] then
            for i = 2, #kids do HookHover(kids[i], depth + 1) end
        end
    end
end

-- A line: its label on the left, a value on the right, and (Targets) the target beside it.
local lineSets = {}   -- [panel] = { [set] = { lines } }
local function Lines(b, set)
    lineSets[b] = lineSets[b] or {}
    lineSets[b][set] = lineSets[b][set] or {}
    return lineSets[b][set]
end
local function Line(b, set, i)
    local list = Lines(b, set)
    if list[i] then return list[i] end
    local r = CreateFrame("Frame", nil, b)
    r:SetHeight(ROW_H)
    r.label = P.API.Text(r, "body", "LEFT")
    r.label:SetPoint("LEFT", 0, 0)
    r.target = P.API.Text(r, "body", "RIGHT")
    r.target:SetPoint("RIGHT", 0, 0)
    r.target:SetWidth(COL_T)
    r.value = P.API.Text(r, "body", "RIGHT")
    r.value:SetPoint("RIGHT", 0, 0)
    -- The bar: a track, the fill, and a tick at the target.
    r.track = r:CreateTexture(nil, "BACKGROUND")
    r.track:SetPoint("LEFT", r, "LEFT", LABEL_W, 0)
    r.track:SetPoint("RIGHT", r, "RIGHT", -VALUE_W - 6, 0)
    r.track:SetHeight(BAR_H)
    r.track:SetColorTexture(1, 1, 1, .08)
    r.fill = r:CreateTexture(nil, "ARTWORK")
    r.fill:SetPoint("LEFT", r.track, "LEFT", 0, 0)
    r.fill:SetHeight(BAR_H)
    r.tick = r:CreateTexture(nil, "OVERLAY")
    r.tick:SetSize(2, BAR_H + 6)
    r.tick:SetColorTexture(1, 1, 1, .85)
    list[i] = r
    return r
end

local function HPS(v) return tostring(math.floor(v + .5)) end
local function PctText(v) return ("%d%%"):format(math.floor(v * 100 + .5)) end

local function GearTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -4, 0)
    GameTooltip:SetText("Gear", 1, 1, 1)
    GameTooltip:AddLine("Your stats from your gear, and what that gear could heal at best.", .8, .8, .8, true)
    local best = P.Gear.Best()
    if best then
        GameTooltip:AddLine(best.book
            and "Best case: your heals' top ranks, one cast each, without a pause and nothing overhealed. After a few fights it's your own mix of heals."
            or "Best case: your own mix of heals, cast without a pause, nothing overhealed.", .8, .8, .8, true)
        GameTooltip:AddLine("Heal amounts are your spells' tooltips, which count your +healing and talents.", .8, .8, .8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("What more of each is worth to you:", 1, .82, 0)
        GameTooltip:AddDoubleLine("+10 healing", ("+%.1f HPS"):format(best.per10), .8, .8, .8, 1, 1, 1)
        if best.perCrit > 0 then GameTooltip:AddDoubleLine("+1% crit", ("+%.1f HPS"):format(best.perCrit), .8, .8, .8, 1, 1, 1) end
        if best.perMp5 then GameTooltip:AddDoubleLine("+5 MP5", ("+%d s of mana"):format(math.floor(best.perMp5 + .5)), .8, .8, .8, 1, 1, 1) end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("/dui aura gear: every number and where it comes from.", .5, .5, .5, true)
    GameTooltip:Show()
end

local function TargetsTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("TOPRIGHT", self, "TOPLEFT", -4, 0)
    GameTooltip:SetText("Targets", 1, 1, 1)
    GameTooltip:AddLine("You (your average fight) against targets for what you control. HPS's target is "
        .. math.floor(TARGET_COVER * 100) .. "% of the damage your group took (party and solo fights; a raid shares it among its healers). Heal per mana's is your gear's best case less "
        .. math.floor(TARGET_OVER * 100) .. "% overheal. Casting mostly follows how much damage there was, so it has a target ("
        .. math.floor(TARGET_CAST * 100) .. "%) only in fights where the tank fell under " .. PRESSED .. "%.", .8, .8, .8, true)
    if P.Gear.advice then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(P.Gear.advice, 1, .65, .25, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("HPS", ("target: %d%% of the damage your group took a second"):format(math.floor(TARGET_COVER * 100)), .8, .8, .8, .6, .6, .65)
    local hist = P.Gear.History()
    if hist and hist.need then
        GameTooltip:AddDoubleLine("  damage taken a second", HPS(hist.need), .6, .6, .65, .6, .6, .65)
        if hist.cover then GameTooltip:AddDoubleLine("  you healed", PctText(hist.cover), .6, .6, .65, .6, .6, .65) end
        GameTooltip:AddDoubleLine("  from", ("%d party or solo fights"):format(hist.needN), .6, .6, .65, .6, .6, .65)
    elseif hist then
        GameTooltip:AddLine("  No damage taken from the meter yet: no HPS target.", .6, .6, .65, true)
    end
    if hist then GameTooltip:AddDoubleLine("  your best fight", ("%d HPS"):format(math.floor(hist.best + .5)), .6, .6, .65, .6, .6, .65) end
    local _, class = Read(UnitClass, "player")
    local median = RAID_MEDIAN[class]
    if median then
        GameTooltip:AddDoubleLine("  raid median (Hyjal, Dec 2026)", ("%d HPS"):format(median), .6, .6, .65, .6, .6, .65)
    end
    GameTooltip:AddDoubleLine("Heal / mana", "what lands for each mana: overheal and big ranks cost it", .8, .8, .8, .6, .6, .65)
    GameTooltip:AddDoubleLine("Casting", "how much of a fight you cast; a target only when the tank got low", .8, .8, .8, .6, .6, .65)
    GameTooltip:AddDoubleLine("Overheal", "healing past full health, when the game reports it", .8, .8, .8, .6, .6, .65)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Green: on target. Amber: the gap to work on. White: yours, no target.", .5, .5, .5, true)
    GameTooltip:Show()
end

-- A part of the panel that shows its own tooltip while pointed at.
local function Hit(b, tip)
    local h = CreateFrame("Frame", nil, b)
    h:EnableMouse(true)
    h:SetScript("OnEnter", function(self) HoverStart(); tip(self) end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return h
end

local function Head(b, text, justify)
    local t = P.API.Text(b, "small", justify or "LEFT")
    t:SetText(text)
    t:SetTextColor(.55, .55, .6)
    return t
end

-- One panel: GEAR (your stats in a grid, then what they could heal), a rule, then TARGETS
-- (you against each target) and the line on what to work on first.
local function MakeBox(name)
    local b = CreateFrame("Frame", name, UIParent)
    b:SetWidth(BOX_W)
    pcall(P.API.Skin, b, { window = true })
    b:EnableMouse(true)
    b:SetScript("OnEnter", HoverStart)
    b.gearHit = Hit(b, GearTip)
    b.targetsHit = Hit(b, TargetsTip)
    b.title = Head(b, "GEAR")
    b.title:SetPoint("TOPLEFT", b, "TOPLEFT", PAD, -PAD + 2)
    b.rule = b:CreateTexture(nil, "ARTWORK")
    b.rule:SetHeight(1)
    b.rule:SetColorTexture(1, 1, 1, .1)
    b.section = Head(b, "TARGETS")
    b.headYou = Head(b, "you", "RIGHT")
    b.headTarget = Head(b, "target", "RIGHT")
    b.focus = P.API.Text(b, "small", "LEFT")
    b.focus:SetWidth(BOX_W - 2 * PAD)
    b.focus:SetTextColor(1, .65, .25)
    b.focus:SetWordWrap(false)
    b.measure = P.API.Text(b, "body", "LEFT")   -- measures labels, never shown
    b.measure:Hide()
    return b
end

local TAB_W, TAB_GREY = 17, { .55, .55, .58 }
local chevron, arrow   -- the tab's chevron texture, or its plain arrow text
local function PaintTab(hover)
    local r, g, b = TAB_GREY[1], TAB_GREY[2], TAB_GREY[3]
    if hover then
        local ok, ar, ag, ab = pcall(P.API.Accent)
        if ok and ar then r, g, b = ar, ag, ab end
    end
    if chevron then chevron:SetVertexColor(r, g, b) elseif arrow then arrow:SetTextColor(r, g, b) end
end
-- Open: the chevron points right (toward the panel: folds them away); folded, left (opens them).
local function TurnTab(open)
    if chevron then chevron:SetRotation(open and math.pi / 2 or -math.pi / 2)
    elseif arrow then arrow:SetText(open and ">" or "<") end
end
P.Gear.TurnTab = TurnTab

local function Build()
    -- The tab in Daylight UI's fold-tab look: its border, and its chevron (Daylight UI's own
    -- ui-chevron.png, drawn pointing down: turned toward the panel to fold, away to open), grey
    -- at rest and the accent on hover. (A plain arrow when that file isn't there.)
    tab = CreateFrame("Button", "DaylightHealerAuraGearTab", UIParent)
    tab:SetSize(TAB_W, TAB_H)
    pcall(P.API.Skin, tab, { borderPx = function(px)
        if type(px) ~= "number" then return 3 end
        return math.min(px, math.max(3, math.floor(px * .5 + .5)))
    end })
    local okM, file = pcall(P.API.Media, "ui-chevron.png")
    if okM and type(file) == "string" then
        chevron = tab:CreateTexture(nil, "OVERLAY")
        chevron:SetTexture(file)
        chevron:SetSize(12, 12)
        chevron:SetPoint("CENTER", 0, 0)
        tab.icon = chevron
    else
        arrow = P.API.Text(tab, "body", "CENTER")
        arrow:SetPoint("CENTER", 0, 0)
        tab.glyph = arrow
    end
    PaintTab(false)
    tab:SetScript("OnClick", function()
        P.Set("gearBox.open", not P.Get("gearBox.open"))
        P.GearBoxUpdate()
        if tab:IsMouseOver() then tab:GetScript("OnEnter")(tab) end
    end)
    tab:SetScript("OnEnter", function(self)
        HoverStart()
        PaintTab(true)
        -- Beside the tab, centered on it, as Glowey's tab shows its tip.
        GameTooltip:SetOwner(self, "ANCHOR_NONE")
        GameTooltip:ClearAllPoints()
        GameTooltip:SetPoint("RIGHT", self, "LEFT", -4, 0)
        GameTooltip:SetText(P.Get("gearBox.open") and "Fold Heal Stats Away" or "Show Heal Stats", 1, 1, 1)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() GameTooltip:Hide(); PaintTab(false) end)
    tab:SetAlpha(TAB_REST)
    -- Shown with the mouse already near (after a fold or a /reload): show it now.
    tab:HookScript("OnShow", function() if Near() then HoverStart() end end)
    anchor = CreateFrame("Frame", "DaylightHealerAuraGearAnchor", UIParent)
    anchor:SetSize(BOX_W, 260)
    anchor:SetPoint("TOPRIGHT", UIParent, "RIGHT", -300, 200)
    pcall(api.RegisterMover, anchor, "gearBox", "Healer Auras: Heal Stats", { "TOPRIGHT", UIParent, "RIGHT", -300, 200 },
        { page = P.ID .. ".main", setting = "gearBox.enabled" })
    box = MakeBox("DaylightHealerAuraGearBox")
end


-- Paints a line from { label, value, target, labelColor, valueColor }.
local function Paint(r, l, labelW)
    labelW = labelW or LABEL_W
    r.label:SetText(l[1])
    local lc = l[4] or DIM
    r.label:SetTextColor(lc[1], lc[2], lc[3])
    r.value:ClearAllPoints()
    r.value:SetPoint("RIGHT", r, "RIGHT", type(l[3]) == "string" and -(COL_T + 4) or 0, 0)
    r.value:SetText(l[2])
    local vc = l[5] or { 1, 1, 1 }
    r.value:SetTextColor(vc[1], vc[2], vc[3])
    local m = l[6]
    r.track:SetShown(m and true or false)
    r.fill:SetShown(m and (m.fill or 0) > 0 or false)
    r.tick:SetShown(m and m.tick and true or false)
    if m then
        -- A bar in place of the numbers: the value stays at the end, the target is the tick.
        r.target:SetText("")
        r.value:ClearAllPoints()
        r.value:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.track:ClearAllPoints()
        r.track:SetPoint("LEFT", r, "LEFT", labelW, 0)
        r.track:SetPoint("RIGHT", r, "RIGHT", -VALUE_W - 6, 0)
        local w = (r:GetWidth() or 0) - labelW - VALUE_W - 6
        local function at(f) return math.max(0, math.min(1, f or 0)) * math.max(w, 0) end
        local fc = m.color or vc
        r.fill:SetColorTexture(fc[1], fc[2], fc[3], .9)
        r.fill:SetWidth(math.max(1, at(m.fill)))
        if m.tick then
            r.tick:ClearAllPoints()
            r.tick:SetPoint("CENTER", r.track, "LEFT", at(m.tick), 0)
        end
    else
        r.target:SetText(type(l[3]) == "string" and l[3] or "")
        r.target:SetTextColor(.6, .6, .65)
    end
    r:Show()
end

-- Fills the panel: the first four gear lines (your stats) as a two-column grid, the rest of them
-- as lines, a rule, the targets with their headings, and the focus line; sizes it.
local GRID = 4
local function Fill(b, gear, targets, focus)
    local inner = BOX_W - 2 * PAD
    -- The bars start past the longest label of a line that has one, the same for every bar.
    local labelW = LABEL_W
    for _, set in ipairs({ gear, targets }) do
        for _, l in ipairs(set) do
            if l[6] then
                b.measure:SetText(l[1])
                local ok, w = pcall(b.measure.GetStringWidth, b.measure)
                w = ok and Number(w) or 0
                if w + 10 > labelW then labelW = math.ceil(w + 10) end
            end
        end
    end
    local cw = (inner - CELL_GAP) / 2
    local y = PAD + TITLE_H
    local n = math.min(GRID, #gear)
    for i = 1, n do
        local r = Line(b, "haCells", i)
        r:SetWidth(cw)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", b, "TOPLEFT", PAD + ((i - 1) % 2) * (cw + CELL_GAP), -y - math.floor((i - 1) / 2) * ROW_H)
        Paint(r, gear[i])
    end
    for i = n + 1, #Lines(b, "haCells") do Lines(b, "haCells")[i]:Hide() end
    y = y + math.ceil(n / 2) * ROW_H + 4
    local rest = 0
    for i = GRID + 1, #gear do
        rest = rest + 1
        local r = Line(b, "haRows", rest)
        r:SetWidth(inner)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", b, "TOPLEFT", PAD, -y - (rest - 1) * ROW_H)
        Paint(r, gear[i], labelW)
    end
    for i = rest + 1, #Lines(b, "haRows") do Lines(b, "haRows")[i]:Hide() end
    y = y + rest * ROW_H + 6
    b.gearHit:ClearAllPoints()
    b.gearHit:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.gearHit:SetSize(BOX_W, y)
    local split = y
    b.rule:ClearAllPoints()
    b.rule:SetPoint("TOPLEFT", b, "TOPLEFT", PAD, -y)
    b.rule:SetPoint("TOPRIGHT", b, "TOPRIGHT", -PAD, -y)
    y = y + 7
    -- Bars carry the target as their tick; a target column only when some line has none.
    local column = false
    for _, l in ipairs(targets) do if not l[6] and type(l[3]) == "string" and l[3] ~= "—" then column = true end end
    b.headTarget:SetText(column and "target" or "| target")
    b.headYou:SetShown(column)
    for _, t in ipairs({ { b.section, "TOPLEFT", PAD }, { b.headYou, "TOPRIGHT", -PAD - COL_T - 4 }, { b.headTarget, "TOPRIGHT", -PAD } }) do
        t[1]:ClearAllPoints()
        t[1]:SetPoint(t[2], b, t[2], t[3], -y)
    end
    y = y + TITLE_H
    for i, l in ipairs(targets) do
        local r = Line(b, "haTargets", i)
        r:SetWidth(inner)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", b, "TOPLEFT", PAD, -y - (i - 1) * ROW_H)
        Paint(r, l, labelW)
    end
    for i = #targets + 1, #Lines(b, "haTargets") do Lines(b, "haTargets")[i]:Hide() end
    y = y + #targets * ROW_H
    b.focus:ClearAllPoints()
    if focus then
        b.focus:SetPoint("TOPLEFT", b, "TOPLEFT", PAD, -y - 4)
        b.focus:SetText(focus)
        b.focus:Show()
        y = y + ROW_H + 2
    else
        b.focus:Hide()
    end
    b:SetHeight(y + PAD)
    b.targetsHit:ClearAllPoints()
    b.targetsHit:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -split)
    b.targetsHit:SetSize(BOX_W, y + PAD - split)
end

-- A bar for you against a target, scaled so both fit with room past the larger.
local function Against(you, target)
    local top = math.max(you or 0, target or 0) * 1.25
    if top <= 0 then return nil end
    return { fill = (you or 0) / top, tick = target and target / top }
end
P.Gear.Against = Against

-- Targets: { lines, focus } from the best case and your fights. Each line: you against its target,
-- green when on it, amber when not. Only what you control gets a target:
--   * HPS has none: it's mostly how much damage there was to heal (an easy pull can't be healed
--     for more than it hurt). It shows your average, in white; your best is in the tooltip, as a
--     record and not a goal.
--   * Casting has one only in the fights where the tank fell under half: then there was healing
--     to do. In easy fights it shows yours, without a target.
--   * Heal / mana and overheal are your choices (ranks, timing), so they keep theirs.
local WHITE = { 1, 1, 1 }
function P.Gear.Targets(best, hist)
    local lines, gaps = {}, {}
    -- meter: { fill, tick } from 0 to 1 along the bar, or nil for no bar.
    local function line(label, you, target, good, youText, targetText, gap, meter)
        local c = (you == nil) and DIM or (good == nil and WHITE) or (good and GREEN or AMBER)
        lines[#lines + 1] = { label, you and youText or "—", targetText, DIM, c, meter }
        if you ~= nil and good == false and gap then gaps[#gaps + 1] = gap end
    end
    local eff = 1 - TARGET_OVER
    if hist and hist.need then
        -- Against what there was to heal: 80% of your group's damage taken a second.
        local you, need = hist.needHps, hist.need
        local tHps = need * TARGET_COVER
        line("HPS", you, tHps, you >= tHps, HPS(you), HPS(tHps),
            { size = 1 - (hist.cover or you / need) / TARGET_COVER, short = "Focus: heal more of it",
                advice = ("Healing: you healed %s of the damage your group took (%s a second); aim for %s. Keep a HoT or shield on whoever's taking damage, and start heals as it lands."):format(
                    PctText(hist.cover or you / need), HPS(need), PctText(TARGET_COVER)) }, Against(you, tHps))
    elseif best or hist then
        local you = hist and hist.average
        line("HPS", you, nil, nil, you and HPS(you), "—")
    end
    local tHpm = best and best.hpm and best.hpm * eff
    if tHpm then
        local you = hist and hist.ratio
        line("Heal / mana", you, tHpm, you and you >= tHpm, you and ("%.1f"):format(you), ("%.1f"):format(tHpm),
            you and { size = 1 - you / tHpm, short = "Focus: heal per mana",
                advice = ("Healing per mana: %.1f for a target of %.1f. When a big rank overheals, the next rank down does the job for less."):format(you, tHpm) },
            Against(you, tHpm))
    end
    local pressed = hist and hist.castPressed
    if pressed then
        line("Casting", pressed, TARGET_CAST, pressed >= TARGET_CAST, PctText(pressed), PctText(TARGET_CAST),
            { size = 1 - pressed / TARGET_CAST, short = "Focus: heal sooner",
                advice = ("Casting: in fights where the tank fell under %d%%, you cast %s of the fight; aim for %s. Start the next heal as the tank takes damage, and keep a HoT or shield on them."):format(PRESSED, PctText(pressed), PctText(TARGET_CAST)) },
            { fill = pressed, tick = TARGET_CAST })
    else
        local castYou = hist and hist.castShare
        line("Casting", castYou, nil, nil, castYou and PctText(castYou), "—", nil, castYou and { fill = castYou })
    end
    local overYou = hist and hist.overShare
    line("Overheal", overYou, TARGET_OVER, overYou and overYou <= TARGET_OVER, overYou and PctText(overYou), "<" .. PctText(TARGET_OVER),
        overYou and { size = (overYou - TARGET_OVER) / TARGET_OVER / 2, short = "Focus: less overheal",
            advice = ("Overheal: %s for a target under %s. Let a heal land before casting the next, and use smaller ranks for topping off."):format(PctText(overYou), PctText(TARGET_OVER)) },
        { fill = (overYou or 0) / math.max(.5, overYou or 0), tick = TARGET_OVER / math.max(.5, overYou or 0) })
    table.sort(gaps, function(a, b) return a.size > b.size end)
    local focus, advice
    if not hist then focus = "Heal a few fights to see yours."
    elseif gaps[1] then focus, advice = gaps[1].short, gaps[1].advice
    else focus = "On target. Nice healing." end
    P.Gear.advice = advice
    return lines, focus, advice
end

-- Redraw the boxes (out of a fight: the numbers they're made from don't change in one).
function P.GearBoxUpdate()
    if not P.Get("gearBox.enabled") then
        if box then box:Hide(); tab:Hide() end
        return
    end
    if not box then Build() end
    -- The panel and Glowey's box: the mouse on them shows the tab; that box moving moves ours.
    HookHover(Host())
    for _, name in ipairs({ "DaylightEssentialsStats", "DaylightEssentialsStatsTab" }) do
        local f = _G[name]
        HookHover(f)
        if type(f) == "table" and not placeHooked[f] and f.HookScript then
            placeHooked[f] = true
            for _, sc in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
                pcall(f.HookScript, f, sc, function() pcall(P.GearBoxPlace) end)
            end
        end
    end
    tab:Show()
    local open = P.Get("gearBox.open") and true or false
    TurnTab(open)
    box:SetShown(open)
    P.GearBoxPlace()
    if not open or P.Fighting() then return end
    local s = P.Gear.Stats()
    local best = P.Gear.Best(s)
    local hist = P.Gear.History()
    -- Gear: your stats, then the best case they make.
    local gear = {
        { "Healing", s.heal and HPS(s.heal) or "—" },
        { "Crit", s.crit and ("%.2f%%"):format(s.crit) or "—" },
        { "MP5", s.mp5 and HPS(s.mp5) or "—" },
        { "Mana", s.mana and P.Short(s.mana) or "—" },
        { "Best case", best and (HPS(best.hps) .. " HPS") or "no heals yet", nil, GOLD, GOLD },
    }
    if best then
        gear[#gear + 1] = { "Mana lasts", best.lasts and Clock(best.lasts) or "regen keeps up" }
        -- What your mana pays for over a fight as long as yours (a minute before any).
        local secs = math.max(MIN_FIGHT, (hist and hist.dur) or FIGHT_LEN)
        local sus = P.Gear.Sustained(best, s, secs)
        -- A bar: how much of the best case your mana keeps up.
        if sus then gear[#gear + 1] = { ("Sustained (%s)"):format(Clock(secs)), HPS(sus) .. " HPS", nil, nil, nil,
            best.hps > 0 and { fill = sus / best.hps, color = GOLD } or nil } end
    end
    local targets, focus = P.Gear.Targets(best, hist)
    Fill(box, gear, targets, focus)
    P.Gear.lastPaint = { gear = gear, targets = targets, focus = focus }
    P.GearBoxPlace()   -- (again, now their heights are known)
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "UNIT_STATS" }) do
    pcall(events.RegisterEvent, events, e)
end
local soon = false
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_STATS" and unit ~= "player" then return end
    if soon then return end
    soon = true
    C_Timer.After(.5, function() soon = false; pcall(P.GearBoxUpdate) end)
end)

-- /dui aura gear: every number and where it came from, to check them against the game.
function P.GearCommand()
    local s = P.Gear.Stats()
    local function v(x, fmt) return x and (fmt or "%s"):format(x) or "?" end
    P.Say(("Gear: healing %s, crit %s%%, regen %s/s casting (%s/s out of the rule), int %s, spirit %s, mana %s")
        :format(v(s.heal), v(s.crit, "%.2f"), v(s.regen, "%.1f"), v(s.regenBase, "%.1f"), v(s.int), v(s.spirit), v(s.mana)))
    local best = P.Gear.Best(s)
    if not best then
        P.Say("No heals found: not in your fights, not in your spellbook.")
    else
        if best.book then P.Say("(No fights recorded yet: your spellbook's top ranks, one cast each.)") end
        for _, h in ipairs(best.heals) do
            local name = Read(C_Spell and C_Spell.GetSpellName, h.id) or tostring(h.id)
            local kind = h.hot and "HoT" or h.absorb and "absorbs" or h.jumps and ("heals x" .. h.jumps .. " jumps")
                or h.seen and "healed a cast in your fights" or "heals"
            P.Say(("  %s (%d): %s %d, %.1f s, %d mana, %d casts"):format(tostring(name), h.id, kind,
                math.floor(h.amount + .5), h.cast, h.cost, h.casts))
        end
        P.Say(("Best case %d HPS, %.1f mana/s, mana lasts %s. +10 healing +%.1f HPS, +1%% crit +%.1f HPS.")
            :format(math.floor(best.hps + .5), best.mps, best.lasts and Clock(best.lasts) or "forever", best.per10, best.perCrit))
        local h0 = P.Gear.History()
        local secs = math.max(MIN_FIGHT, (h0 and h0.dur) or FIGHT_LEN)
        P.Say(("Sustained over a %s fight on your mana: %d HPS."):format(Clock(secs), math.floor(P.Gear.Sustained(best, s, secs) + .5)))
    end
    for _, line in ipairs(P.Gear.Where()) do P.Say("  " .. line) end
    local hist = P.Gear.History()
    if hist then
        P.Say(("Your fights (%d): last %d, average %d, best %d HPS"):format(hist.n, math.floor(hist.last + .5),
            math.floor(hist.average + .5), math.floor(hist.best + .5)))
        P.Say(hist.castPressed and ("Casting: %d%% in the %d fights where the tank fell under %d%%; %d%% over all."):format(
            math.floor(hist.castPressed * 100 + .5), hist.pressed, PRESSED, math.floor((hist.castShare or 0) * 100 + .5))
            or "Casting: no fight yet where the tank fell under half, so no casting target.")
    end
end
