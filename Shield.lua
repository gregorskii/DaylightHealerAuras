local _, P = ...
if P.Plugin.off then return end

-- Shield (right of the character): your Power Word: Shield (or Voidwalker Sacrifice) draining,
-- tinted while Weakened Soul is on you. The tracking below is HALO's Aegis (MIT, see
-- LICENSE-HALO.txt), kept as it is: it works out the shield's full strength from the cast, the
-- aura and combat text, including when the game hides the amounts in a fight. Only the settings
-- names and the display (Panel.lua) changed.

local ui = DaylightUI
local api = P.API.For(P.ID)
-- Only priests (Power Word: Shield) and warlocks (Voidwalker Sacrifice) get a shield to show.
P.defaults.shield = { enabled = P.CLASS == nil or P.CLASS == "PRIEST" or P.CLASS == "WARLOCK", side = "right", scale = 1, colors = "theme", ownOnly = true, text = true, order = 1, plateSize = 18 }

local views = {}
local active, side, eventFrame, playerCastFrame
local maximum, wasEmpty, application, fromEmpty, sentCast, lastPublic
local absorbSamples = {}
local observedProtected, uncertainCast
local recentGrant
local absorbRevision, initialRevision = 0, nil
local knownAuras = {}
local firstScan
local shield, weakened, scanDue, absorbChanged, dead
local weakenedUntil, weakenedInstance, expiryTimer, drawSoon
local WEAKENED_SOUL = 6788
local POWER_WORD = {
    [17]=true, [592]=true, [600]=true, [3747]=true, [6065]=true, [6066]=true,
    [10898]=true, [10899]=true, [10900]=true, [10901]=true, [25217]=true, [25218]=true,
}
local SACRIFICE = { [7812]=true, [19438]=true, [19440]=true, [19441]=true, [19442]=true, [19443]=true }
-- Player and pet casts, player aura changes and absorb changes can arrive in different frames.
local BEFORE_CAST, AFTER_CAST, SHIELD_DURATION = .25, 2, 30
local CAST_ABSORB_WINDOW = .35
local SAMPLE_LIMIT = 16

local function publicNumber(value)
    if not ui.IsSecret(value) and type(value) == "number" then return value end
end

local function publicText(value)
    if not ui.IsSecret(value) and type(value) == "string" and value ~= "" then return value end
end

local function read(fn)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, "player")
    if ok then return value end
end

local function selfTarget(target)
    if ui.IsSecret(target) then return end
    if target == nil or target == "" then
        local ok, selfCast = pcall(IsModifiedClick, "SELFCAST")
        if ok and not ui.IsSecret(selfCast) and selfCast == true then return true end
        return
    end
    if not publicText(target) then return false end
    local ok, name, suffix = pcall(UnitFullName or UnitName, "player")
    if not ok then return end
    name, suffix = publicText(name), publicText(suffix)
    if not name then return end
    if target == name then return true end
    -- Forever may return the character's surname separately.
    if suffix and (target == name .. " " .. suffix or target == name .. "-" .. suffix) then return true end
    local fullOK, fullName = pcall(GetUnitName, "player", true)
    return fullOK and publicText(fullName) == target
end

local function readableTable(t)
    return not ui.IsSecret(t) and type(t) == "table" and not (issecrettable and issecrettable(t))
        and not (canaccesstable and not canaccesstable(t))
end

local function auraFields(aura)
    if not readableTable(aura) then return end
    return publicNumber(aura.spellId), publicNumber(aura.expirationTime), publicNumber(aura.auraInstanceID),
        publicNumber(aura.duration)
end

local function readAuraFields(aura)
    local ok, id, expires, instance, duration = pcall(auraFields, aura)
    if ok then return id, expires, instance, duration end
end

-- With "own shields only", foreign shields never start a tracked application.
local function ownOnly()
    return P.Get("shield.ownOnly") ~= false
end

local function sameUnit(source, unit)
    local ok, same = pcall(UnitIsUnit, source, unit)
    return ok and not ui.IsSecret(same) and same == true
end

-- true: cast by the player or the pet; false: someone else; nil: unknown.
local function auraOwner(aura)
    local ok, own = pcall(function()
        if not readableTable(aura) then return end
        local mine = aura.isFromPlayerOrPlayerPet
        if not ui.IsSecret(mine) and type(mine) == "boolean" then return mine end
        local source = publicText(aura.sourceUnit)
        if not source then return end
        if source == "player" or source == "pet" then return true end
        return sameUnit(source, "player") or sameUnit(source, "pet")
    end)
    if ok then return own end
end

local function mayBegin(own)
    return own == true or not ownOnly()
end

local function priestAuraAmount(aura)
    local ok, amount = pcall(function()
        if readableTable(aura) and readableTable(aura.points) then return aura.points[1] end
    end)
    if ok and (ui.IsSecret(amount) or type(amount) == "number") then return amount end
end

local function readActiveAbsorb()
    local aura = application and application.pointsAura
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
    if aura and get then
        local ok, data = pcall(get, "player", aura.instance)
        if ok and readAuraFields(data) == aura.spell then
            local amount = priestAuraAmount(data)
            if ui.IsSecret(amount) or amount ~= nil then return amount, true end
        end
    end
    return read(UnitGetTotalAbsorbs)
end

-- A complete, readable search can confirm absence. Restricted or blocked
-- searches leave the state unknown even when the client returns an empty list.
local function findWeakenedSoul()
    if not C_UnitAuras then return end
    local complete, blocked
    local bySpell = C_UnitAuras.GetPlayerAuraBySpellID
    if bySpell then
        local ok, aura = pcall(bySpell, WEAKENED_SOUL)
        if ok then
            local id, expires, instance, duration = readAuraFields(aura)
            if id == WEAKENED_SOUL then return true, expires, instance, duration end
            complete = not ui.IsSecret(aura) and aura == nil
            blocked = not complete and not id
        end
    end
    local byIndex = C_UnitAuras.GetAuraDataByIndex
    if byIndex then
        local hidden = blocked
        complete = false
        for i = 1, 255 do
            local ok, aura = pcall(byIndex, "player", i, "HARMFUL")
            if not ok then break end
            if not ui.IsSecret(aura) and aura == nil then complete = not hidden; break end
            local id, expires, instance, duration = readAuraFields(aura)
            if id == WEAKENED_SOUL then return true, expires, instance, duration end
            if not id then hidden = true end
        end
    end
    if not complete then return end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, restricted = pcall(C_Secrets.ShouldAurasBeSecret)
        if not ok or ui.IsSecret(restricted) or restricted ~= false then return end
    end
    return false
end

local function setExpiry(at)
    if at == weakenedUntil then return end
    if expiryTimer then expiryTimer:Cancel(); expiryTimer = nil end
    weakenedUntil = at
    if at then
        expiryTimer = C_Timer.NewTimer(math.max(0, at - GetTime()), function()
            expiryTimer, weakenedUntil, weakened, scanDue = nil, nil, false, true
            drawSoon()
        end)
    end
end

local function sameShield(a, b)
    return a == b or (POWER_WORD[a] and POWER_WORD[b])
end

local function rememberProtectedEstimate(sample)
    -- The first protected observation is an estimate if the application could
    -- not be confirmed or the shield was already active when it was observed.
    if not ui.IsSecret(sample.amount) or observedProtected
        or ui.IsSecret(maximum) or maximum ~= nil then return end
    observedProtected = sample
    uncertainCast = nil
end

local function firstAbsorbSample(earliest, latest, afterRevision)
    for _, sample in ipairs(absorbSamples) do
        if sample.at >= earliest and sample.at <= latest
            and (not afterRevision or sample.revision > afterRevision) then return sample end
    end
end

local function matchesGrant(app, grant)
    return grant and math.abs(app.started - grant.at) <= CAST_ABSORB_WINDOW
end

local function receiveGrant(kind)
    if publicText(kind) ~= "ABSORB_ADDED" or not C_CombatText then return end
    local ok, unit = pcall(C_CombatText.GetActiveUnit)
    if not ok or publicText(unit) ~= "player" then return end
    local received, _, amount = pcall(C_CombatText.GetCurrentEventInfo)
    if not received or not (ui.IsSecret(amount) or (publicNumber(amount) and amount > 0)) then return end
    -- The synchronous payload is the amount applied, even if the player has
    -- taken damage before the next total is sampled. It carries no spell ID.
    local now = GetTime()
    local grant = { at = now, amount = amount, revision = absorbRevision,
        ambiguous = recentGrant and now - recentGrant.at <= CAST_ABSORB_WINDOW }
    recentGrant = grant
    if application and now < application.expires then
        if matchesGrant(application, grant) then
            if grant.ambiguous then application.grant = nil else application.grant = grant end
        else
            grant.duringPreviousShield = true
        end
    end
    return true
end

local function captureAuraAmount(current, spell, instance, amount)
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
    if not get or not instance or not (ui.IsSecret(amount) or (amount and amount > 0)) then return end
    current.pointsAura = { spell = spell, instance = instance }
    maximum, current.captured, initialRevision = amount, true, absorbRevision
    return true
end

local function beginApplication(spell, started, expires, auraID, instance, cast, sent, auraAmount)
    if auraID and sentCast and (SACRIFICE[sentCast.spell] or sentCast.selfTarget)
        and sameShield(sentCast.spell, spell) and GetTime() - sentCast.at <= AFTER_CAST then
        sent = sentCast
    end
    if application then
        if started < application.started - BEFORE_CAST then return end
        local priorInstance = auraID and application.instances[auraID]
        local replaced = priorInstance and instance and priorInstance ~= instance
        local recast = cast and application.cast and cast ~= application.cast
        if sameShield(application.spell, spell) and math.abs(started - application.started) <= AFTER_CAST
            and not replaced and not recast then
            if auraID and instance then application.instances[auraID] = instance end
            application.cast = cast or application.cast
            if not application.pointsAura and (not application.captured or initialRevision == absorbRevision) then
                captureAuraAmount(application, spell, instance, auraAmount)
            end
            return
        end
    end
    local new = { spell = spell, started = started, expires = expires, before = lastPublic, cast = cast, instances = {} }
    if matchesGrant(new, recentGrant) and not recentGrant.ambiguous then new.grant = recentGrant end
    if auraID and instance then new.instances[auraID] = instance end
    application = new
    maximum, initialRevision = nil, nil
    observedProtected, uncertainCast = nil, nil
    local earliest = sent and sent.at or started - BEFORE_CAST
    local latest = started + CAST_ABSORB_WINDOW
    local afterRevision = sent and sent.revision
    local sample = sent and sent.sample or fromEmpty
    if not sample or sample.at < earliest or sample.at > latest or (afterRevision and sample.revision <= afterRevision) then
        sample = firstAbsorbSample(earliest, latest, afterRevision)
    end
    -- A newly added Power Word: Shield aura can report its own value.
    if (not sample or sample.revision == absorbRevision) and captureAuraAmount(new, spell, instance, auraAmount) then
        absorbSamples, fromEmpty = {}, nil
        return true
    end
    if sample then
        maximum, new.captured, initialRevision = sample.amount, true, sample.revision
    else
        -- The aura/cast may arrive before the getter exposes the new absorb.
        -- Only retry a confirmed application whose event has yet to supply a sample.
        local function settle(final)
            if application ~= new or new.captured then return end
            local amount = publicNumber(read(UnitGetTotalAbsorbs))
            if amount and amount > 0 and amount ~= new.before then
                maximum, new.captured, wasEmpty, initialRevision = amount, true, false, absorbRevision
                drawSoon()
            elseif not final then
                -- A protected or unchanged total could belong to the previous
                -- shield. A timer alone does not establish a new maximum.
                C_Timer.After(.13, function() settle(true) end)
            end
        end
        C_Timer.After(.12, function() settle(false) end)
    end
    absorbSamples, fromEmpty = {}, nil
    return true
end

local function correlateCast(sample)
    local cast = uncertainCast
    if not cast or sample.at < cast.at - BEFORE_CAST or sample.at > cast.at + CAST_ABSORB_WINDOW then return end
    -- An absorb update for the player can identify a fresh self-shield even when
    -- the cast target is hidden. Opaque changes alone cannot replace a known shield.
    local fresh = sample.gained or sample.fromEmpty or (ui.IsSecret(sample.amount)
        and not application and not ui.IsSecret(maximum) and maximum == nil)
    if POWER_WORD[cast.spell] and fresh then
        return beginApplication(cast.spell, cast.at, cast.at + SHIELD_DURATION, nil, nil, cast.guid,
            { at = sample.at, sample = sample })
    end
    rememberProtectedEstimate(sample)
end

local function empty()
    -- A grant can precede the getter. Keep it briefly through a stale zero,
    -- then clear it at depletion along with the rest of this shield's state.
    if recentGrant and (recentGrant.seenPositive or GetTime() - recentGrant.at > CAST_ABSORB_WINDOW) then recentGrant = nil end
    maximum, fromEmpty, lastPublic, wasEmpty = nil, nil, 0, true
    absorbSamples = {}
    observedProtected, initialRevision = nil, nil
    if application and (application.captured or (application.grant and
        (application.grant.seenPositive or GetTime() - application.grant.at > CAST_ABSORB_WINDOW))) then
        application = nil
    end
    if sentCast then sentCast.sample = nil end
end

local function absorbUpdate(amount, sampled)
    local now = GetTime()
    if not sampled then amount = read(UnitGetTotalAbsorbs) end
    local pending = application and not application.captured and now - application.started <= AFTER_CAST
    local sending = sentCast and sentCast.selfTarget ~= false and now - sentCast.at <= AFTER_CAST
    local decreasing, gained, unchanged
    if ui.IsSecret(amount) then
        lastPublic = nil
    else
        if not publicNumber(amount) then return end
        if amount <= 0 then
            -- An early total update can still be zero while the newly added
            -- aura already reports its individual amount.
            if application and application.pointsAura then
                local current, fromAura = readActiveAbsorb()
                if fromAura and (ui.IsSecret(current) or current > 0) then return end
            end
            empty()
            return
        end
        if recentGrant then recentGrant.seenPositive = true end
        -- An early event can still return the previous shield's total.
        if pending and amount == application.before then return end
        decreasing = lastPublic and amount < lastPublic
        gained = lastPublic and amount > lastPublic
        unchanged = lastPublic == amount
        lastPublic = amount
    end
    -- Snapshot the first change in the event handler. A hit can already have
    -- reduced the total by the time both events are drawn on the next frame.
    -- A weaker shield can replace a stronger one. A confirmed application
    -- accepts that decrease; a decrease before any cast is just damage.
    if not unchanged and (not decreasing or pending or sending) then
        local sample = { amount = amount, at = now, revision = absorbRevision, gained = gained, fromEmpty = wasEmpty }
        if #absorbSamples == SAMPLE_LIMIT then table.remove(absorbSamples, 1) end
        absorbSamples[#absorbSamples + 1] = sample
        if wasEmpty then fromEmpty = sample end
        if sending and not sentCast.sample then sentCast.sample = sample end
        if correlateCast(sample) then wasEmpty = false; return end
    end
    if pending then
        maximum, application.captured, initialRevision = amount, true, absorbRevision
        absorbSamples = {}
    elseif wasEmpty then
        maximum, initialRevision = amount, absorbRevision
    elseif gained and not application then
        -- A net gain is a useful reference when no spell application is tracked.
        maximum, initialRevision = amount, absorbRevision
    end
    wasEmpty = false
end

local function observeShield(id, expires, instance, duration, added, auraAmount, own)
    local now = GetTime()
    local previous = knownAuras[id]
    if previous and not previous.absent and (not expires or expires == previous.expires)
        and (not instance or instance == previous.instance) then
        -- A full scan can see the instance before the added-aura payload
        -- brings its points. Only promote those points during the application.
        if added and instance and application and application.instances[id] == instance
            and not application.pointsAura and now - application.started <= CAST_ABSORB_WINDOW
            and (not application.captured or initialRevision == absorbRevision) then
            captureAuraAmount(application, id, instance, auraAmount)
        end
        return
    end
    knownAuras[id] = { expires = expires, instance = instance }
    -- A foreign priest's cast is not a player/pet cast. A newly applied
    -- Weakened Soul identifies the shield even if its helpful aura is hidden.
    -- Its own timer is shorter than the shield and must not expire the shield.
    local soul = id == WEAKENED_SOUL
    local spell = soul and 17 or id
    if expires and expires > now then
        local started = expires - (duration and duration > 0 and duration or (soul and 15 or SHIELD_DURATION))
        if (added or not firstScan) and started >= now - AFTER_CAST and started <= now + BEFORE_CAST then
            if not added and now - started > CAST_ABSORB_WINDOW
                and not firstAbsorbSample(started - BEFORE_CAST, started + CAST_ABSORB_WINDOW) then return end
            if not mayBegin(own) then return end
            beginApplication(spell, started, soul and started + SHIELD_DURATION or expires, id, instance,
                nil, nil, auraAmount)
            return
        end
        if duration and duration > 0 then return end
    end
    if added or (not firstScan and instance and previous and previous.instance ~= instance) then
        -- A new instance can also arrive in a full scan with its timer hidden.
        -- A late disclosure of the same application must preserve its capacity.
        if application and sameShield(application.spell, spell) and now < application.expires
            and not (previous and previous.instance and instance and previous.instance ~= instance) then
            if instance then application.instances[id] = instance end
            return
        end
        -- With no start timestamp, a hit before this replacement can still
        -- belong to the previous shield. Wait for its own absorb update.
        if not mayBegin(own) then return end
        local boundary = application and { at = now, revision = absorbRevision } or nil
        beginApplication(spell, now, now + SHIELD_DURATION, id, instance, nil, boundary, auraAmount)
    end
end

local function observeAura(aura, added)
    local id, expires, instance, duration = readAuraFields(aura)
    if id and (POWER_WORD[id] or SACRIFICE[id] or id == WEAKENED_SOUL) then
        local amount
        if added and POWER_WORD[id] then amount = priestAuraAmount(aura) end
        observeShield(id, expires, instance, duration, added, amount, auraOwner(aura))
    end
end

local function changedShields(update)
    if not readableTable(update) then return end
    if readableTable(update.addedAuras) then
        for _, aura in ipairs(update.addedAuras) do observeAura(aura, true) end
    end
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
    if get and readableTable(update.updatedAuraInstanceIDs) then
        for _, value in ipairs(update.updatedAuraInstanceIDs) do
            local instance = publicNumber(value)
            if instance then
                local ok, aura = pcall(get, "player", instance)
                if ok then observeAura(aura, false) end
            end
        end
    end
end

local function scanAuras(checkPriest)
    shield = false
    local seen, expires, instance, duration = findWeakenedSoul()
    local now = GetTime()
    if seen and expires and expires > 0 and expires <= now then seen = false end
    if seen ~= nil then
        if seen and instance and weakenedInstance ~= instance then setExpiry(nil) end
        weakenedInstance = seen and instance or nil
    end
    if seen == false or (weakenedUntil and weakenedUntil <= now) then setExpiry(nil) end
    if seen == false then knownAuras[WEAKENED_SOUL] = { absent = true } end
    if seen and expires and expires > now then setExpiry(expires) end
    weakened = seen == true or (seen == nil and weakenedUntil ~= nil)
    if seen then observeShield(WEAKENED_SOUL, expires, instance, duration) end
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if get then
        for i = 1, 255 do
            local ok, aura = pcall(get, "player", i, "HELPFUL")
            if not ok or (not ui.IsSecret(aura) and aura == nil) then break end
            local id, expires, instance, duration = readAuraFields(aura)
            if id and (POWER_WORD[id] or SACRIFICE[id]) then
                shield = true
                observeShield(id, expires, instance, duration, nil, nil, auraOwner(aura))
            end
        end
    end
    local bySpell = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not shield and checkPriest and bySpell then
        -- A shield can be missing from the indexed aura scan. Query the known
        -- public ranks separately when the player gains or loses absorption.
        for spell in pairs(POWER_WORD) do
            local ok, aura = pcall(bySpell, spell)
            if ok then
                local id, expires, instance, duration = readAuraFields(aura)
                if id == spell then
                    shield = true
                    observeShield(id, expires, instance, duration, nil, nil, auraOwner(aura))
                    break
                end
            end
        end
    end
end

local function reset()
    setExpiry(nil)
    weakenedInstance = nil
    recentGrant = nil
    maximum, application, fromEmpty, sentCast, lastPublic = nil, nil, nil, nil, nil
    absorbSamples = {}
    observedProtected, uncertainCast, initialRevision = nil, nil, nil
    wasEmpty, firstScan = false, true
    knownAuras = {}
    shield, weakened, scanDue, absorbChanged = false, false, true, false
end

local function draw()
    if not active then return end
    local panel = views[side]
    local changed = absorbChanged
    absorbChanged = false
    if P.Unlocked() then
        panel:Public(1200, 1200, false)
        return
    end
    local deceased = read(UnitIsDeadOrGhost)
    if dead or (not ui.IsSecret(deceased) and deceased == true) then panel:Clear(); reset(); return end
    local now = GetTime()
    if application and now >= application.expires then application, maximum, initialRevision = nil, nil, nil end
    if scanDue or (changed and not application) then
        scanDue = false
        scanAuras(changed or firstAbsorbSample(now - AFTER_CAST, now) ~= nil)
        firstScan = false
    end
    local amount, auraAmount = readActiveAbsorb()
    -- An absorb event can precede the getter's new value. Recover its first
    -- deferred sample, including protected totals, before drawing the dimmed shield.
    -- Never replace an already captured capacity with a later damage sample.
    if not ui.IsSecret(maximum) and maximum == nil
        and (wasEmpty or (changed and application and not application.captured
            and GetTime() - application.started <= AFTER_CAST)) then
        absorbUpdate(amount, true)
    end
    if ownOnly() and not application then
        -- Hide absorption that no own cast or own aura accounts for. A shield
        -- that just depleted still plays its fade-out.
        if publicNumber(amount) and amount <= 0 then empty() end
        if panel.mode == "public" then panel:Public(0, 0, false) else panel:Clear() end
        return
    end
    if not ui.IsSecret(amount) then
        if not publicNumber(amount) then
            if shield then panel:Unknown(nil, weakened) else panel:Clear() end
            return
        end
        if amount <= 0 then
            empty()
            panel:Public(0, 0, weakened)
            return
        end
        if wasEmpty then maximum, wasEmpty = amount, false end
        if recentGrant then recentGrant.seenPositive = true end
        if application and application.grant then application.grant.seenPositive = true end
        if not auraAmount then lastPublic = amount end
    end
    if recentGrant and now - recentGrant.at >= SHIELD_DURATION then recentGrant = nil end
    if observedProtected and GetTime() - observedProtected.at >= SHIELD_DURATION then observedProtected = nil end
    local estimate = observedProtected and observedProtected.amount
    local scale, initial = maximum, initialRevision == absorbRevision
    local grant = recentGrant
    if application then grant = application.grant end
    -- Combat text names no caster. Only a grant matched to an own cast counts.
    if ownOnly() and not application then grant = nil end
    if grant and not grant.ambiguous and (application or not grant.duringPreviousShield) then
        local total, added = publicNumber(amount), publicNumber(grant.amount)
        local exceedsGrant = not auraAmount and total and added and total > added
        if exceedsGrant and absorbRevision > grant.revision then grant.overlap = true end
        if not exceedsGrant and not grant.overlap then
            if application and not application.pointsAura then
                scale, initial = grant.amount, false
            else
                estimate = grant.amount
                -- Without an identified spell the total can include other shields.
                if not application then scale, initial = nil, false end
            end
        end
    end
    local protectedMaximum = ui.IsSecret(scale)
    local hasEstimate = ui.IsSecret(estimate) or estimate ~= nil
    if not protectedMaximum and scale == nil and not hasEstimate then
        panel:Unknown(amount, weakened)
    elseif protectedMaximum or ui.IsSecret(amount) or ui.IsSecret(estimate) then
        panel:Native(amount, scale, weakened, changed, estimate, initial)
    elseif scale == nil then
        panel:Public(amount, estimate, weakened, true)
    else
        if not application then
            scale = math.max(scale, amount)
            maximum = scale
        end
        panel:Public(amount, scale, weakened)
    end
end
drawSoon = ui.Soon(draw)

local function soulRemoved(update)
    if not readableTable(update) then return end
    local removed = update.removedAuraInstanceIDs
    if not readableTable(removed) then return end
    for i = 1, #removed do
        if publicNumber(removed[i]) == weakenedInstance then return true end
    end
end

local function sameActiveShield()
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID
    local now = GetTime()
    if not get or not application or not application.captured or application.expires <= now then return false end
    for spell, instance in pairs(application.instances) do
        local previous = knownAuras[spell]
        if spell ~= WEAKENED_SOUL and previous and previous.instance == instance and previous.expires then
            local ok, aura = pcall(get, "player", instance)
            if ok then
                local id, expires, current = readAuraFields(aura)
                -- A refresh can keep its instance ID but starts a new timer.
                if id == spell and current == instance and expires == previous.expires and expires > now then
                    return true
                end
            end
        end
    end
    return false
end

local function onEvent(_, event, unit, update, castOrSpell, sentSpell)
    if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        -- PLAYER_ENTERING_WORLD supplies isInitialLogin and isReloadingUi.
        local zoning = event == "PLAYER_ENTERING_WORLD" and unit == false and update == false
        local continues = not dead and (zoning or event == "PLAYER_ALIVE") and sameActiveShield()
        dead = false
        if continues then scanDue = true else reset() end
    elseif event == "PLAYER_DEAD" then
        dead = true
    elseif event == "COMBAT_TEXT_UPDATE" then
        if not receiveGrant(unit) then return end
    elseif event == "UNIT_ABSORB_AMOUNT_CHANGED" then
        absorbRevision = absorbRevision + 1
        absorbChanged = true
        absorbUpdate()
    elseif event == "UNIT_SPELLCAST_SENT" then
        local spell, guid = publicNumber(sentSpell), publicText(castOrSpell)
        if spell and (SACRIFICE[spell] or (unit == "player" and POWER_WORD[spell])) then
            sentCast = { guid = guid, spell = spell, at = GetTime(), unit = unit, revision = absorbRevision }
            if POWER_WORD[spell] then sentCast.selfTarget = selfTarget(update) end
        elseif sentCast and sentCast.unit == unit then
            sentCast = nil
        end
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Sacrifice shields the owner. For Power Word: Shield, match the self
        -- target from SENT or look for the player's own absorb update.
        local now = GetTime()
        local guid = publicText(update)
        local sent = sentCast
        local matched = sent and guid and guid == sent.guid
        if sent and (now - sent.at > AFTER_CAST or (sent.guid and guid and not matched)
            or (sent.unit ~= unit and not matched)) then sent = nil end
        local reportedSpell = publicNumber(castOrSpell)
        local spell = reportedSpell or (sent and sent.spell)
        if not spell then return end
        if not (sent and sameShield(sent.spell, spell)) then sent = nil end
        if (SACRIFICE[spell] and (reportedSpell or (sent and matched)))
            or (POWER_WORD[spell] and sent and sent.selfTarget
                and (matched or (reportedSpell and now - sent.at <= CAST_ABSORB_WINDOW))) then
            beginApplication(spell, now, now + SHIELD_DURATION, nil, nil, guid or true, sent)
        elseif SACRIFICE[spell] or (unit == "player" and POWER_WORD[spell] and (not sent or sent.selfTarget ~= false)) then
            uncertainCast = { spell = spell, at = now, guid = guid or true }
            local sample = (sent and sent.sample) or firstAbsorbSample(now - BEFORE_CAST, now)
            if sample then correlateCast(sample) end
        else
            return
        end
        if sent then sentCast = nil end
    elseif event == "UNIT_AURA" or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        if event == "UNIT_AURA" then pcall(changedShields, update) end
        if event == "UNIT_AURA" and weakenedInstance then
            local ok, removed = pcall(soulRemoved, update)
            if ok and removed then
                setExpiry(nil)
                weakenedInstance, weakened = nil, false
            end
        end
        scanDue = true
    end
    drawSoon()
end

local function enableEvents()
    eventFrame = eventFrame or CreateFrame("Frame")
    eventFrame:SetScript("OnEvent", function(frame, event, unit, ...)
        if event == "UNIT_SPELLCAST_SENT" or event == "UNIT_SPELLCAST_SUCCEEDED" then
            if ui.IsSecret(unit) or unit ~= "pet" then return end
        end
        onEvent(frame, event, unit, ...)
    end)
    playerCastFrame = playerCastFrame or CreateFrame("Frame")
    playerCastFrame:SetScript("OnEvent", function(frame, event, _, ...) onEvent(frame, event, "player", ...) end)
    for _, name in ipairs({ "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_AURA", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED" }) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(name) then
            if name == "UNIT_SPELLCAST_SUCCEEDED" or name == "UNIT_SPELLCAST_SENT" then
                -- The player's subscription identifies the source even if the
                -- payload hides it. Sacrifice also needs an unfiltered listener
                -- because it can remove the pet before the success event.
                playerCastFrame:RegisterUnitEvent(name, "player")
                eventFrame:RegisterEvent(name)
            else
                eventFrame:RegisterUnitEvent(name, "player")
            end
        end
    end
    for _, name in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_DEAD",
        "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
        eventFrame:RegisterEvent(name)
    end
    if C_CombatText and C_CombatText.GetCurrentEventInfo and C_CombatText.GetActiveUnit then
        eventFrame:RegisterEvent("COMBAT_TEXT_UPDATE")
    end
    reset()
end


-- ---------------------------------------------------------------------------------------------
-- Display: HALO's own panel (ShieldPanel.lua), placed and moved like the other pieces.
-- ---------------------------------------------------------------------------------------------

local holder, panel

local function build()
    if holder then return end
    holder = CreateFrame("Frame", "DaylightHealerAuraShield", P.Center)
    holder:SetFrameStrata("LOW")
    panel = P.Aegis.NewPanel(holder)
    panel.frame:SetPoint("CENTER")
    P.RegisterLabel("shield", panel)
    P.Shield._panel = panel   -- for the offline tests
    views.left, views.right = panel, panel
    holder:SetSize(panel.frame:GetSize())
end

P.Shield = {}
function P.Shield.Refresh()
    if not P.Get("shield.enabled") then
        if active then
            active = false
            reset()
            eventFrame:UnregisterAllEvents()
            playerCastFrame:UnregisterAllEvents()
            panel:Clear()
            holder:Hide()
        end
        return
    end
    build()
    if not active then active = true; dead = false; enableEvents() end
    side = P.Get("shield.side") == "left" and "left" or "right"
    holder:Show()
    P.Shield.Fit(holder, panel)
    draw()
end

-- Lay a shield panel out where the settings say: the live one, or the options preview's (ctx).
function P.Shield.Fit(holder, panel, ctx)
    local side = P.Get("shield.side") == "left" and "left" or "right"
    local _, _, bundled, length, bow, path = P.Place(holder, "shield", ctx)
    -- The same rungs, length and curve on the ring as any piece (HALO's column, sized to fit).
    local width = P.Rung(P.PositionOf("shield"), bundled, "shield")
    local key = P.StyleKey()
    panel.short = bundled   -- 1.2k in a bundle's legend
    panel.gradient = P.GradientFor("shield")
    local labels = P.Labels()
    panel.label:SetAlpha((P.Get("shield.text") and labels ~= "off") and 1 or 0)
    if path then
        -- The half ring or the stack: the plates where Layout.lua says (ShieldPanel:StylePath).
        panel.width, panel.styleKey = width, key
        panel:UsePath(path)
        panel:Style("path", P.Get("shield.colors"))
    else
        if panel.width ~= width or panel.bow ~= bow or panel.height ~= length or panel.styleKey ~= key or panel.side == "path" then
            panel.width, panel.bow, panel.height, panel.side, panel.styleKey = width, bow, length, nil, key
        end
        panel:Style(side, P.Get("shield.colors"))
        panel.label:ClearAllPoints()
        local dir = side == "left" and -1 or 1
        panel.label:SetPoint("TOP", panel.body, "BOTTOM", -dir * (panel.bow or 9) / 2, 0)
    end
    local size = P.Get("shield.scale") or 1
    panel.frame:SetScale(size)
    panel:TrackAlpha(P.Get("layout.track") or .15)
    holder:SetSize(panel.frame:GetWidth() * size, panel.frame:GetHeight() * size)
end

-- A sample shield for the options preview: three quarters left.
function P.Shield.Sample(panel)
    panel:Public(900, 1200, false)
end

-- What the game tells the plugin about your shield, for /dui aura debug.
function P.Shield.Debug()
    local amount = read(UnitGetTotalAbsorbs)
    return ("shield: absorb %s (%s), maximum %s, Weakened Soul %s"):format(
        ui.IsSecret(amount) and "secret" or tostring(amount), application and "tracked cast" or "no tracked cast",
        ui.IsSecret(maximum) and "secret" or tostring(maximum), tostring(weakened))
end

api.On("UnlockChanged", function() if active then scanDue = true; draw() end end)
