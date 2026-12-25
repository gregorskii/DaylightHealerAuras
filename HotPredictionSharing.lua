local _, P = ...
local H = P.HotPrediction
if not H then return end

-- Peer reports use TTLs, so the clients need no common clock.
local read, stringValue = H.Read, H.String
-- Shared with other Healer Auras users in the group (its own prefix, not HALO's).
local PREFIX = "DHAura_HOT1"
local pending, sessions, orders = {}, {}, {}
local registered, sequence, session, lastSend
local function newSession()
    session = ("%.0f-%.0f"):format(read(GetServerTime) or 0, GetTime() * 1000)
    sequence = 0
end
local function channel()
    if LE_PARTY_CATEGORY_INSTANCE and read(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) == true then return "INSTANCE_CHAT" end
    if read(IsInRaid) == true then return "RAID" end
    if read(IsInGroup) == true then return "PARTY" end
end
local function canSend()
    local api = C_ChatInfo
    -- Forever's realm-restriction flag can be set even when ordinary party traffic is
    -- allowed. Honor concrete lockdown and the send API's result.
    return not (api and api.InChatMessagingLockdown) or read(api.InChatMessagingLockdown) == false
end
local function accepted(fn, enum, duplicate, allowNil, ...)
    if type(fn) ~= "function" then return false end
    local ok, result = pcall(fn, ...)
    if not ok or DaylightUI.IsSecret(result) then return false end
    if result == true or (allowNil and result == nil) then return true end
    return type(result) == "number" and enum and (result == enum.Success or (duplicate and result == enum.DuplicatePrefix))
end
function H.StartSharing()
    if not session then newSession() end
    if registered then return end
    local fn = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    local enum = Enum and Enum.RegisterAddonMessagePrefixResult
    registered = accepted(fn, enum, true, false, PREFIX)
end

function H.QueueShare(target, entry, remove)
    if not H.HasMember(target) or not channel() then return end
    local key = target .. ":" .. entry.family
    local previous = pending[key]
    pending[key] = {target = target, entry = entry, remove = remove, at = previous and previous.at or GetTime()}
end
function H.FlushShares(now)
    local group = channel()
    if not group then
        wipe(pending)
        return
    end
    if not next(pending) then return end
    if not registered then H.StartSharing() end
    local selected, oldest
    for key, note in pairs(pending) do
        if now >= note.entry.expires or not H.HasMember(note.target) then pending[key] = nil
        elseif not oldest or note.at < oldest then selected, oldest = key, note.at end
    end
    if not selected then return end
    if not registered or not canSend() or (lastSend and now - lastSend < 0.4) then return true end
    local note = pending[selected]
    local e = note.entry
    local seq = sequence % 9999 + 1
    local words = {"2", note.remove and "D" or "H", seq, session, e.spell}
    if not note.remove then
        local function ms(value) return math.floor(value * 1000 + 0.5) end
        words[#words + 1] = math.max(1, ms(math.min(e.duration, e.expires - now)))
        words[#words + 1] = ms(e.duration)
        words[#words + 1] = ms(e.interval)
        words[#words + 1] = ms(e.tick)
    end
    words[#words + 1] = note.target
    lastSend = now
    local fn = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    local enum = Enum and Enum.SendAddonMessageResult
    if accepted(fn, enum, false, C_ChatInfo == nil, PREFIX, table.concat(words, ";"), group) then
        sequence = seq
        pending[selected] = nil
    end
    return next(pending) ~= nil
end

local function validAmount(ttl, duration, interval, tick)
    return ttl and ttl >= 1 and ttl <= 60000 and duration and duration >= 100 and duration <= 60000
        and ttl <= duration + 1500 and interval and interval >= 100 and interval <= 10000 and interval <= duration
        and tick and tick > 0 and tick <= 1e10 and tick / 1000 * math.ceil(duration / interval) <= 1e7
end
local function accept(caster, nonce, sequenceID, target, family, now)
    local s = sessions[caster]
    if not s then
        s = {current = nonce, retired = {}, at = now, window = now, received = 0}
        sessions[caster] = s
    end
    if now - s.window >= 30 then
        s.window, s.received = now, 0
        for oldNonce, at in pairs(s.retired) do if now - at > 90 then s.retired[oldNonce] = nil end end
        for key, e in pairs(orders[caster] or {}) do
            if now - e.at > 90 then orders[caster][key] = nil end
        end
    end
    if s.received >= 100 then return end
    s.received = s.received + 1
    if nonce ~= s.current then
        if s.retired[nonce] then return end
        s.retired[s.current], s.current = now, nonce
        orders[caster] = nil
        H.ForgetCaster(caster)
    end
    s.at = now
    local key = target .. ":" .. family
    local byCaster = orders[caster] or {}
    local old = byCaster[key]
    if old then
        local step = (sequenceID - old.id) % 9999
        if step == 0 or step >= 5000 then return end
    end
    byCaster[key] = {id = sequenceID, at = now, target = target}
    orders[caster] = byCaster
    return true
end
function H.Receive(prefix, message, sourceChannel, sender)
    prefix, message, sourceChannel, sender = stringValue(prefix), stringValue(message), stringValue(sourceChannel), stringValue(sender)
    local group = channel()
    if prefix ~= PREFIX or not group or sourceChannel ~= group or not message or #message > 240 then return end
    local caster = H.Resolve(sender)
    if not caster or caster == read(UnitGUID, "player") then return end
    local kind, seq, nonce, id, rest = message:match("^2;([HD]);(%d+);(%d+%-%d+);(%d+);(.+)$")
    seq, id = tonumber(seq), tonumber(id)
    if not seq or seq < 1 or seq > 9999 or #nonce > 32 or not id or id < 1 or id > 1e8 then return end
    local target, entry
    local now = GetTime()
    if kind == "H" then
        local ttl, duration, interval, tick, dest = rest:match("^(%d+);(%d+);(%d+);(%d+);([^;]+)$")
        ttl, duration, interval, tick = tonumber(ttl), tonumber(duration), tonumber(interval), tonumber(tick)
        if not validAmount(ttl, duration, interval, tick) then return end
        target = dest
        entry = {caster = caster, spell = id, expires = now + ttl / 1000,
            applied = now - math.max(0, (duration - ttl) / 1000),
            duration = duration / 1000, interval = interval / 1000, tick = tick / 1000}
    else target = rest end
    if not H.HasMember(target) then return end
    local family = H.Family(id)
    if family and accept(caster, nonce, seq, target, family, now) then H.Peer(target, caster, family, entry) end
end
function H.ShareRoster()
    local now = GetTime()
    for caster, s in pairs(sessions) do
        if not H.HasMember(caster) or now - s.at > 90 then
            sessions[caster], orders[caster] = nil, nil
        else
            for nonce, at in pairs(s.retired) do if now - at > 90 then s.retired[nonce] = nil end end
            for key, e in pairs(orders[caster] or {}) do
                if not H.HasMember(e.target) or now - e.at > 90 then orders[caster][key] = nil end
            end
        end
    end
    for key, note in pairs(pending) do if not H.HasMember(note.target) then pending[key] = nil end end
end
function H.ResetShares()
    wipe(sessions)
    wipe(orders)
    wipe(pending)
    lastSend = nil
end
