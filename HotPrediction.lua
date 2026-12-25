local _, P = ...
if P.Plugin.off then return end

-- HoT prediction: the healing your Renew (and group members' Rejuvenation and Regrowth) still has
-- to do, read from the spell text and the ticks left. Ported from HALO (MIT, see LICENSE-HALO.txt),
-- unchanged apart from the namespace, the chat tag and the /aurahot command name.

-- The Forever model uses the caster's spell text. Rank IDs identify spells only.
-- Periodic text parsing and the remaining-tick model are adapted from Vitality Forecast (MIT).
local H = {}
P.HotPrediction = H
local secret = DaylightUI.IsSecret
local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max
local GRACE = 1.5
-- Existing timing assumptions, not measured Forever tick rates. Explicit tooltip
-- intervals take precedence; adding a family requires its own timing decision.
local defaultIntervals = { [139] = 3, [774] = 3, [8936] = 3 }
local ranks = {
    [139] = {139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315,
        425268, 425269, 425270, 425271, 425272, 425273, 425274, 425275, 425276, 425277},
    [774] = {774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299},
    [8936] = {8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858},
}
local families, unrelated, descriptions = {}, {}, {}
for base, ids in pairs(ranks) do
    for _, id in ipairs(ids) do families[id] = base end
end

local function read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok and not secret(value) then return value end
end
local function stringValue(value)
    if not secret(value) and type(value) == "string" and value ~= "" then return value end
end
local function number(value)
    if not secret(value) and type(value) == "number" and value > 0 and value < math.huge then return value end
end
H.Read, H.String = read, stringValue
local function guidOf(unit) return stringValue(read(UnitGUID, unit)) end
local function spellName(id)
    return stringValue(read(C_Spell and C_Spell.GetSpellName, id)) or stringValue(read(GetSpellInfo, id))
end
function H.Family(id)
    if not number(id) then return end
    if families[id] then return families[id] end
    if unrelated[id] then return end
    local name = spellName(id)
    if name then
        local complete = true
        for base in pairs(ranks) do
            local baseName = spellName(base)
            if not baseName then complete = false end
            if baseName == name then
                families[id] = base
                return base
            end
        end
        if complete then unrelated[id] = true end
    end
end

local function parseClause(text, family)
    local healing
    for _, word in ipairs({"heal", "heals", "healing", "restore", "restores", "restoring", "heilt", "heilung"}) do
        if text:find("%f[%a]" .. word .. "%f[%A]") then healing = true; break end
    end
    if not healing then return end
    text = text:gsub("um insgesamt%s+", "um "):gsub("um weitere%s+", "um "):gsub("um zusätzlich%s+", "um ")
    local n, d = "(%d[%d%., ]*)", "(%d+[%.%,]?%d*)"
    local amount, duration = text:match(n .. "%s+over%s+" .. d .. "%s+sec")
    if not amount then amount, duration = text:match(n .. "%s+health%s+over%s+" .. d .. "%s+sec") end
    if not amount then
        amount, duration = text:match("^%s*heals?%s+[^%d]-" .. n .. "%s+damage%s+over%s+" .. d .. "%s+sec")
    end
    local interval = text:match("every%s+" .. d .. "%s+sec")
    local perTick, german
    if not amount then
        amount, interval, duration = text:match(n .. "%s+health%s+every%s+" .. d .. "%s+sec%s+for%s+" .. d .. "%s+sec")
        if not amount then amount, interval, duration = text:match(n .. "%s+every%s+" .. d .. "%s+sec%s+for%s+" .. d .. "%s+sec") end
        perTick = amount ~= nil
    end
    if not amount then
        german = true
        duration, amount = text:match("im verlauf von%s+" .. d .. "%s+sek%.?%s+um%s+" .. n)
        if not amount then duration, amount = text:match("über%s+" .. d .. "%s+sek%.?%s+um%s+" .. n) end
        if not amount then
            local clause = text:gsub("punkte gesundheit", ""):gsub("gesundheitspunkte", ""):gsub("trefferpunkte", ""):gsub("gesundheit", "")
            amount, duration = clause:match(n .. "%s+über%s+" .. d .. "%s+sek")
            if not amount then amount, duration = clause:match(n .. "%s+im verlauf von%s+" .. d .. "%s+sek") end
        end
        interval = text:match("alle%s+" .. d .. "%s+sek")
        if not amount then
            duration, interval, amount = text:match("im verlauf von%s+" .. d .. "%s+sek%.?%s+alle%s+" .. d .. "%s+sek%.?%s+um%s+" .. n)
            perTick = amount ~= nil
        end
    end
    if not amount then return end
    amount = amount:gsub("%s", "")
    amount = german and amount:gsub("%.", ""):gsub(",", ".") or amount:gsub(",", "")
    amount = tonumber(amount)
    duration = tonumber((duration:gsub(",", ".")))
    local intervalSource = interval and "tooltip" or "family"
    interval = interval and tonumber((interval:gsub(",", "."))) or defaultIntervals[family]
    if not amount or amount <= 0 or amount > 1e7 or not duration or duration <= 0 or duration > 60
        or not interval or interval < 0.1 or interval > 10 or interval > duration then return end
    local count = max(1, floor(duration / interval + 0.5))
    return { tick = perTick and amount or amount / count, duration = duration, interval = interval,
        total = perTick and amount * count or amount, ticks = count, intervalSource = intervalSource }
end
local function parse(text, family)
    if not stringValue(text) or not defaultIntervals[family] then return end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\194\160", " "):gsub("\226\128\175", " ")
    text = text:gsub("Über", "über"):gsub("[A-Z]", string.lower)
    text = text:gsub("%f[%a]seconds?%f[%A]", "sec")
    -- Join only an immediately adjacent duration belonging to a periodic clause.
    local d = "(%d+[%.%,]?%d*)"
    text = text:gsub("every%s+" .. d .. "%s+sec%.%s+lasts%s+" .. d .. "%s+sec", "every %1 sec for %2 sec")
    -- Preserve German abbreviations inside a clause, but keep sentence boundaries.
    text = text:gsub("sek%.%s+um%s+", "sek um "):gsub("sek%.%s+alle%s+", "sek alle ")
    text = text:gsub("%.%s+", "\n")
    -- A direct heal must not authorize a later damage clause, including one in
    -- the same sentence. Renew's 'heals ... damage over' remains a healing clause.
    for _, verb in ipairs({"deals", "deal", "causes", "cause", "inflicts", "inflict", "dealing", "causing", "inflicting",
        "verursacht", "verursachen", "fügt", "richtet", "heals", "heal", "restores", "restore", "heilt"}) do
        text = text:gsub("%f[%a]" .. verb .. "%f[%A]", "\n" .. verb)
    end
    local result
    for clause in text:gmatch("[^\n\r;!?]+") do
        local info = parseClause(clause, family)
        if info then
            if result then return end -- Multiple periodic effects are ambiguous.
            result = info
        end
    end
    return result
end
H.Parse = parse
local function spellText(id)
    return stringValue(read(C_Spell and C_Spell.GetSpellDescription, id)) or stringValue(read(GetSpellDescription, id))
end
local function description(id)
    local text = spellText(id)
    if text then
        descriptions[id] = parse(text, H.Family(id))
    elseif not descriptions[id] then
        read(C_Spell and C_Spell.RequestLoadSpellData, id)
    end
    return descriptions[id]
end
-- Diagnostics deliberately inspect fresh text without mutating active forecasts
-- or falling back to a cached description from earlier equipment.
function H.Inspect(id)
    local family = H.Family(id)
    if not family then return {status = "unsupported"} end
    local text = spellText(id)
    local info = text and parse(text, family)
    return {family = family, text = text, info = info,
        status = info and "parsed" or (text and "unrecognized" or "unavailable")}
end
SLASH_DAYLIGHTHEALERAURAHOT1 = "/aurahot"
SlashCmdList.DAYLIGHTHEALERAURAHOT = function(message)
    local id = tonumber((message or ""):match("^%s*(%d+)%s*$"))
    local function say(text) P.Say(text) end
    local words = P.Words
    if not id then
        say(words("Use /aurahot <spell ID>, e.g. /aurahot 6074. Prints the current tooltip and estimated HoT values.",
            "Mit /halohot <Zauber-ID>, z. B. /halohot 6074, siehst du den aktuellen Tooltip und die geschätzten HoT-Werte."))
        return
    end
    local report = H.Inspect(id)
    say(("HoT %d (%s)"):format(id, spellName(id) or "?"))
    if report.text then say(report.text) end
    local info = report.info
    if info then
        local source = info.intervalSource == "tooltip" and words("tooltip", "Tooltip")
            or words("assumed for this spell family", "für diese Zauberfamilie angenommen")
        say(words("Estimated total: %g; duration: %g sec; ticks: %d x %g; interval: %g sec (%s).",
            "Geschätzte Gesamtheilung: %g; Dauer: %g Sek.; Ticks: %d x %g; Abstand: %g Sek. (%s).")
            :format(info.total, info.duration, info.ticks, info.tick, info.interval, source))
    elseif report.status == "unsupported" then
        say(words("Unsupported HoT family.", "Nicht unterstützte HoT-Zauberfamilie."))
    elseif report.status == "unavailable" then
        say(words("Spell description unavailable; try again once it is readable.", "Zauberbeschreibung nicht verfügbar; erneut versuchen, sobald sie lesbar ist."))
    else
        say(words("No unambiguous supported healing-over-time clause found.", "Keine eindeutig unterstützte Formulierung für Heilung über Zeit gefunden."))
    end
end
local function prime()
    if read(InCombatLockdown) then return end
    for id in pairs(families) do
        if read(C_SpellBook and C_SpellBook.IsSpellKnown, id) == true
            or read(IsPlayerSpell, id) == true or read(IsSpellKnown, id) == true then description(id) end
    end
end

local units, names, own, peers = {}, {}, {}, {}
local frame, lastCast, ticker, dirty = CreateFrame("Frame"), nil, nil, {}
-- Membership controls peer messages; visible friendly units also support local forecasts.
-- A unit token can change between SENT and SUCCEEDED, and several tokens can name one GUID.
local watched, visible = {}, {}
local fixed = {"target", "targettarget", "focus", "focustarget", "pet", "mouseover", "vehicle"}
local watchable = {}
for _, unit in ipairs(fixed) do watchable[unit] = true end
for i = 1, 40 do
    watchable["nameplate" .. i] = true
    watchable["raidpet" .. i] = true
    watchable["raid" .. i .. "pet"] = true
    if i <= 4 then
        watchable["partypet" .. i], watchable["party" .. i .. "pet"], watchable["party" .. i .. "target"] = true, true, true
    end
    if i <= 5 then watchable["arena" .. i] = true end
    if i <= 8 then watchable["boss" .. i] = true end
end
local function alias(index, name, guid)
    if not stringValue(name) then return end
    local key = name:lower():gsub("%s+", "-")
    local previous = index[key]
    if previous == nil or previous == guid then index[key] = guid else index[key] = false end
end
function H.Resolve(name)
    name = stringValue(name)
    if name then
        local guid = names[name:lower():gsub("%s+", "-")]
        if guid and guidOf(units[guid]) == guid then return guid end
    end
end
function H.HasMember(guid)
    return guid and units[guid] and guidOf(units[guid]) == guid
end
local function recordNames(index, unit, guid)
    alias(index, read(GetUnitName, unit, true), guid)
    if UnitFullName then
        local ok, first, last = pcall(UnitFullName, unit)
        if ok and stringValue(first) and stringValue(last) then alias(index, first .. "-" .. last, guid) end
    end
    local ok, name, realm = pcall(UnitName, unit)
    if ok and stringValue(name) then
        alias(index, name, guid)
        realm = stringValue(realm) or stringValue(read(GetNormalizedRealmName))
        if realm then alias(index, name .. "-" .. realm, guid) end
    end
end
local function member(unit)
    local guid = guidOf(unit)
    if not guid or units[guid] then return end
    units[guid] = unit
    recordNames(names, unit, guid)
end
local function friendly(unit, guid)
    local value = read(UnitCanAssist, "player", unit)
    if type(value) ~= "boolean" then value = read(UnitIsFriend, "player", unit) end
    if type(value) == "boolean" then return value end
    return H.HasMember(guid)
end
local pendingPaint
local function changed()
    if pendingPaint then return end
    pendingPaint = true
    C_Timer.After(0, function()
        pendingPaint = nil
        if H.OnChanged then H.OnChanged() end
    end)
end
local function unwatch(unit)
    local old = watched[unit]
    if old then
        watched[unit] = nil
        local view = visible[old]
        view.tokens[unit] = nil
        if not next(view.tokens) then visible[old] = nil end
        changed()
    end
end
local function bind(unit, guid)
    if not watchable[unit] then return end
    if watched[unit] == guid then return end
    unwatch(unit)
    if not guid then return end
    local view = visible[guid]
    if not view then
        view = {tokens = {}, names = {}}
        visible[guid] = view
        recordNames(view.names, unit, guid)
    end
    view.tokens[unit], watched[unit], dirty[guid] = true, guid, true
    H.Wake()
    changed()
end
local function observe(unit)
    local guid = guidOf(unit)
    if guid and not friendly(unit, guid) then guid = nil end
    bind(unit, guid)
    return guid
end
local function liveUnit(guid)
    if H.HasMember(guid) and friendly(units[guid], guid) then return units[guid] end
    local view = visible[guid]
    if view then
        for unit in pairs(view.tokens) do
            if guidOf(unit) == guid and friendly(unit, guid) then return unit end
        end
    end
end
local function roster()
    wipe(units)
    wipe(names)
    member("player")
    local raid = read(IsInRaid)
    for i = 1, raid and 40 or 4 do member((raid and "raid" or "party") .. i) end
    for dest, list in pairs(peers) do
        for key, e in pairs(list) do
            if not units[dest] or not units[e.caster] then list[key] = nil end
        end
        if not next(list) then peers[dest] = nil end
    end
    if H.ShareRoster then H.ShareRoster() end
    for guid in pairs(units) do dirty[guid] = true end
    for _, unit in ipairs(fixed) do observe(unit) end
    changed()
end

local function count(e, now)
    if not e.tick or now >= e.expires then return 0 end
    return min(max(1, ceil((e.expires-now) / e.interval - 0.02)), max(1, floor(e.duration / e.interval + 0.5)))
end
local function total(list, now)
    local sum = 0
    if list then
        for _, e in pairs(list) do
            if e.tick then sum = sum + e.tick * count(e, now) end
        end
    end
    if sum > 0 then return sum end
end
-- Binding a new display token schedules one aura scan. Repaints only read cached entries.
function H.Get(unit)
    if not H.enabled or not stringValue(unit) then return end
    local guid = observe(unit)
    if not guid or read(UnitIsDeadOrGhost, unit) == true then return end
    local now = GetTime()
    local peerAmount = H.HasMember(guid) and total(peers[guid], now) or nil
    return total(own[guid], now), peerAmount
end

local update
function H.Wake()
    if not ticker and H.enabled then ticker = C_Timer.NewTicker(0.25, function() update() end) end
end
local function track(dest, id, expires, fromCast)
    local family, now = H.Family(id), GetTime()
    if not family or (expires and expires > now + 60 + GRACE) then return end
    local list = own[dest] or {}
    local e = list[family]
    if e and not fromCast and expires then
        if e.castAt and now - e.castAt < GRACE and (e.spell ~= id or expires < e.expires - 0.25) then return end
        if e.spell == id and math.abs(expires - e.expires) < 0.25 then return end
    end
    local info = description(id)
    if e and e.tick and not info then H.QueueShare(dest, e, true) end
    e = {spell = id, family = family, applied = now, expires = expires or (now + (info and info.duration or 60)),
        castAt = fromCast and now or nil, checkAt = fromCast and now + GRACE or nil}
    if info then e.tick, e.interval, e.duration = info.tick, info.interval, info.duration end
    list[family], own[dest] = e, list
    if e.tick then H.QueueShare(dest, e) end
    H.Wake()
    changed()
end

local function getAura(unit, i, filter)
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, filter)
        if secret(aura) then return false end
        if aura == nil then return end
        return number(aura.spellId) or false, number(aura.expirationTime), stringValue(aura.sourceUnit), secret(aura.sourceUnit)
    end
    local name, _, _, _, _, expires, source, _, _, id = UnitAura(unit, i, filter)
    if secret(name) then return false end
    if name then return number(id) or false, number(expires), stringValue(source), secret(source) end
end
-- A partial protected list cannot prove absence. The native player filter can identify
-- a player's aura with a public but omitted source field.
local function scan(unit, dest, mine)
    local seen, now = {}, GetTime()
    local complete = true
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        complete = read(C_Secrets.ShouldAurasBeSecret) == false
    end
    for i = 1, 80 do
        local ok, id, expires, source, hiddenSource = pcall(getAura, unit, i, mine and "HELPFUL|PLAYER" or "HELPFUL")
        if not ok then complete = false; break end
        if id == nil then break end
        if i == 80 or id == false then complete = false end
        local family = id and H.Family(id)
        if family then
            local caster = source and guidOf(source)
            if mine then
                local self = guidOf("player")
                if self and ((caster and caster == self) or (source == nil and not hiddenSource)) then
                    seen[family] = true
                    if expires and expires > now then track(dest, id, expires) end
                elseif not caster then complete = false end
            elseif not caster then complete = false
            else
                local key = caster .. ":" .. family
                seen[key] = true
                local e = peers[dest] and peers[dest][key]
                if e and expires and expires > now then e.expires = min(expires, e.expires) end
            end
        end
    end
    local records = mine and own or peers
    local list = records[dest]
    if complete and list then
        for key, e in pairs(list) do
            if not seen[key] and now - e.applied >= GRACE then
                list[key] = nil
                if mine and e.tick then H.QueueShare(dest, e, true) end
                changed()
            end
        end
        if not next(list) then records[dest] = nil end
    end
end
local function died(dest)
    for _, e in pairs(own[dest] or {}) do if e.tick then H.QueueShare(dest, e, true) end end
    own[dest], peers[dest] = nil, nil
    changed()
    H.Wake()
end
local function scanDirty()
    for dest in pairs(dirty) do
        dirty[dest] = nil
        local unit = liveUnit(dest)
        if unit then
            if read(UnitIsDeadOrGhost, unit) == true then
                if own[dest] or peers[dest] then died(dest) end
            else
                scan(unit, dest, true)
                if peers[dest] and H.HasMember(dest) then scan(unit, dest, false) end
            end
        end
    end
end

function H.Peer(dest, caster, family, entry)
    local key = caster .. ":" .. family
    local list = peers[dest] or {}
    if entry then
        local old = list[key]
        if old and old.spell == entry.spell and math.abs(old.expires - entry.expires) < 0.75 then
            entry.applied = old.applied
        end
        entry.checkAt = entry.applied + GRACE
        list[key], peers[dest], dirty[dest] = entry, list, true
        H.Wake()
    else
        list[key] = nil
        if not next(list) then peers[dest] = nil end
    end
    changed()
end
function H.ForgetCaster(caster)
    for dest, list in pairs(peers) do
        for key, e in pairs(list) do if e.caster == caster then list[key] = nil end end
        if not next(list) then peers[dest] = nil end
    end
    changed()
end
local function age(records, mine, now)
    for dest, list in pairs(records) do
        for key, e in pairs(list) do
            if not e.tick and mine and (not e.retry or now >= e.retry) then
                e.retry = now + 1
                local info = description(e.spell)
                if info then
                    e.tick, e.interval, e.duration = info.tick, info.interval, info.duration
                    if e.castAt then e.expires = e.applied + info.duration end
                end
            end
            if now >= e.expires then
                list[key] = nil
                changed()
            else
                if e.checkAt and now >= e.checkAt then dirty[dest], e.checkAt = true, nil end
                if e.tick then
                    local left = count(e, now)
                    if e.left ~= left then e.left = left; changed() end
                    if mine and (not e.sharedAt or now - e.sharedAt >= 5) then
                        e.sharedAt = now
                        H.QueueShare(dest, e)
                    end
                end
            end
        end
        if not next(list) then records[dest] = nil end
    end
end
update = function()
    local now = GetTime()
    age(own, true, now)
    age(peers, false, now)
    scanDirty()
    local pending = H.FlushShares(now)
    if not (next(own) or next(peers) or next(dirty) or pending) and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function sent(target, cast, spell)
    local id = number(spell)
    lastCast = nil
    if secret(target) or (id and not H.Family(id)) then return end
    local guid
    if stringValue(target) then
        local key = target:lower():gsub("%s+", "-")
        if names[key] == false then return end
        guid = H.Resolve(target)
        -- Re-read rapidly changing target and mouseover tokens at cast time. Plate
        -- names are already indexed at binding; their GUID is rechecked on a name match.
        for _, unit in ipairs(fixed) do observe(unit) end
        for other, view in pairs(visible) do
            if view.names[key] and liveUnit(other) then
                if guid and guid ~= other then return end
                guid = other
            end
        end
        if guid and not liveUnit(guid) then return end
    end
    -- The default self-cast modifier is conclusive even if this build omits the target name.
    if not guid and (target == nil or target == "") and read(IsModifiedClick, "SELFCAST") == true then guid = guidOf("player") end
    if guid then lastCast = {dest = guid, id = id, cast = stringValue(cast), at = GetTime()} end
end
local function succeeded(cast, spell)
    local e = lastCast
    if not e or GetTime() - e.at > 15 then return end
    cast, spell = stringValue(cast), number(spell)
    local exact = cast and cast == e.cast
    local id = spell or (exact and e.id)
    local family = H.Family(id)
    if not family and exact then id, family = e.id, H.Family(e.id) end
    local instant = (family == 139 or family == 774) and (not cast or not e.cast) and id == e.id and GetTime() - e.at <= 1
    if family and (exact or instant) then
        lastCast = nil
        track(e.dest, id, nil, true)
    end
end

local events = {"PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "UNIT_AURA", "UNIT_FLAGS", "UNIT_HEALTH",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "CHAT_MSG_ADDON", "PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED", "UNIT_PET", "UNIT_TARGET", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
    "UNIT_FACTION", "UNIT_NAME_UPDATE"}
frame:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "CHAT_MSG_ADDON" then H.Receive(unit, ...); return end
    if event == "UNIT_SPELLCAST_SENT" then sent(...); return end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then succeeded(...); return end
    if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        if stringValue(unit) and watchable[unit] then
            if event == "NAME_PLATE_UNIT_ADDED" then observe(unit) else unwatch(unit) end
        end
        return
    elseif event == "PLAYER_TARGET_CHANGED" then observe("target"); observe("targettarget"); return
    elseif event == "PLAYER_FOCUS_CHANGED" then observe("focus"); observe("focustarget"); return
    elseif event == "UNIT_TARGET" then
        if stringValue(unit) and watchable[unit .. "target"] then observe(unit .. "target") end
        return
    elseif event == "UNIT_PET" then
        if stringValue(unit) then
            local pet = unit == "player" and "pet" or unit:gsub("^(%a+)(%d+)$", "%1pet%2")
            if watchable[pet] then observe(pet) end
        end
        return
    elseif event == "UNIT_AURA" or event == "UNIT_FLAGS" or event == "UNIT_HEALTH"
        or event == "UNIT_FACTION" or event == "UNIT_NAME_UPDATE" then
        if not stringValue(unit) then return end
        local guid = guidOf(unit)
        -- A deceased friendly unit can already have lost CanAssist by the time of the event.
        if guid and (own[guid] or peers[guid]) and read(UnitIsDeadOrGhost, unit) == true then
            died(guid)
            return
        end
        if event == "UNIT_HEALTH" then return end
        if watchable[unit] then
            if guid and not friendly(unit, guid) then guid = nil end
            bind(unit, guid)
        end
        if not guid or not (units[guid] or visible[guid]) then return end
        if event == "UNIT_NAME_UPDATE" and visible[guid] then
            wipe(visible[guid].names)
            recordNames(visible[guid].names, unit, guid)
        end
        dirty[guid] = true
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(own); wipe(peers); wipe(dirty); wipe(visible); wipe(watched)
        lastCast = nil
        H.ResetShares()
        roster()
        prime()
    elseif event == "GROUP_ROSTER_UPDATE" then roster()
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        if event == "PLAYER_REGEN_ENABLED" then prime() end
        for guid in pairs(units) do dirty[guid] = true end
        for guid in pairs(visible) do dirty[guid] = true end
    else
        -- Keep the last parsed descriptions: description() re-reads and
        -- replaces them whenever the text is readable, and prime() does so for
        -- every known rank out of combat. Dropping them here left a Renew cast
        -- in combat, while the text was unreadable, without any estimate.
        if event == "SPELLS_CHANGED" then wipe(unrelated) end
        prime()
    end
    H.Wake()
end)
function H.Refresh()
    local enabled = P.Get("hotPrediction") ~= false
    if H.enabled == enabled then return end
    H.enabled = enabled
    if enabled then
        for _, event in ipairs(events) do pcall(frame.RegisterEvent, frame, event) end
        frame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
        frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        H.StartSharing()
        roster()
        prime()
        H.Wake()
    else
        frame:UnregisterAllEvents()
        if ticker then ticker:Cancel(); ticker = nil end
        wipe(own); wipe(peers); wipe(dirty); wipe(units); wipe(names); wipe(visible); wipe(watched)
        lastCast = nil
        H.ResetShares()
        changed()
    end
end
