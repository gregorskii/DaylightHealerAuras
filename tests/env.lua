-- Offline stand-ins for the WoW client and Daylight UI's API, enough to load the add-on's files
-- and drive them. Tests set the knobs on Env (mana, threat readings, group, absorbs).
Env = {
    now = 100,
    settings = {},
    movers = {},
    commands = {},
    unlocked = false,
    mana = 100, manaMax = 100,
    combat = false,
    group = false, raid = false, members = 0, roles = {},
    units = { player = true },     -- unit -> exists
    hostile = {},                  -- unit -> true
    threat = {},                   -- unit -> { tanking, status, scaled }
    absorb = 0,
    auras = {},                    -- helpful auras on the player, as C_UnitAuras data
    timers = {},
    frames = {},
}

-- A secret value: any test or math on it is an error, as in the game.
local SECRET = setmetatable({}, {
    __index = function() error("touched a secret value") end,
    __eq = function() error("compared a secret value") end,
    __lt = function() error("compared a secret value") end,
    __le = function() error("compared a secret value") end,
    __add = function() error("math on a secret value") end,
    __sub = function() error("math on a secret value") end,
    __mul = function() error("math on a secret value") end,
    __div = function() error("math on a secret value") end,
    __concat = function() error("joined a secret value") end,
})
Env.SECRET = SECRET
issecretvalue = function(v) return rawequal(v, SECRET) end
local realFormat = string.format
string.format = function(fmt, ...)
    for i = 1, select("#", ...) do
        if rawequal(select(i, ...), SECRET) then return SECRET end
    end
    return realFormat(fmt, ...)
end

-- Any frame, texture, animation: unknown methods do nothing; the ones tests look at keep state.
local function region(kind)
    local r = { _kind = kind, _shown = true, _alpha = 1, _w = 0, _h = 0, _scripts = {}, _events = {} }
    local methods = {
        Show = function(self) self._shown = true end,
        Hide = function(self) self._shown = false end,
        SetShown = function(self, v) self._shown = v and true or false end,
        IsShown = function(self) return self._shown end,
        IsVisible = function(self) return self._shown end,
        SetAlpha = function(self, a) self._alpha = a end,
        GetAlpha = function(self) return self._alpha end,
        SetText = function(self, t)
            -- As the game: text, a number or nothing; anything else is an error.
            if t ~= nil and type(t) ~= "string" and type(t) ~= "number" and not rawequal(t, SECRET) then
                error("bad argument #1 to 'SetText' (Usage: self:SetText([text]))", 2)
            end
            if rawequal(t, SECRET) then self._text = "<secret>" else self._text = t end
        end,
        GetText = function(self) return self._text end,
        SetSize = function(self, w, h) self._w, self._h = w, h end,
        SetWidth = function(self, w) self._w = w end,
        SetHeight = function(self, h) self._h = h end,
        GetSize = function(self) return self._w, self._h end,
        GetWidth = function(self) return self._w end,
        GetHeight = function(self) return self._h end,
        SetScale = function(self, s) self._scale = s end,
        SetPoint = function(self, ...) self._point = { ... } end,
        SetRotation = function(self, r) self._rotation = r end,
        ClearAllPoints = function(self) self._point = nil end,
        SetScript = function(self, k, fn) self._scripts[k] = fn end,
        GetScript = function(self, k) return self._scripts[k] end,
        SetVertexColor = function(self, r, g, b) self._color = { r, g, b } end,
        SetMinMaxValues = function(self, a, b) self._min, self._max = a, b end,
        SetValue = function(self, v) self._value = v end,
        GetStatusBarTexture = function(self) self._fill = self._fill or region("Texture"); return self._fill end,
        CreateTexture = function() return region("Texture") end,
        CreateMaskTexture = function() return region("Texture") end,
        CreateFontString = function() return region("FontString") end,
        CreateAnimationGroup = function() return region("AnimationGroup") end,
        CreateAnimation = function() return region("Animation") end,
        RegisterEvent = function(self, e) self._events[e] = true end,
        RegisterUnitEvent = function(self, e) self._events[e] = true end,
        UnregisterAllEvents = function(self) self._events = {} end,
        UnregisterEvent = function(self, e) self._events[e] = nil end,
        SetAttribute = function(self, k, v) local a = rawget(self, "_attrs") or {}; rawset(self, "_attrs", a); a[k] = v end,
        GetAttribute = function(self, k) local a = rawget(self, "_attrs"); return a and a[k] end,
        SetFrameLevel = function(self, l) rawset(self, "_level", l) end,
        GetFrameLevel = function(self) return rawget(self, "_level") or 1 end,
        GetParent = function(self) return self._parent end,
        SetParent = function(self, p) self._parent = p end,
    }
    return setmetatable(r, { __index = function(_, k)
        return methods[k] or function() end
    end })
end
Env.region = region

CreateFrame = function(kind, name, parent)
    local f = region(kind)
    f._parent = parent
    Env.frames[#Env.frames + 1] = f
    if name then _G[name] = f end
    return f
end
UIParent = region("Frame")
UIParent._w, UIParent._h = 1920, 1080

-- Fire a game event at every frame listening for it.
function Env.fire(event, ...)
    for _, f in ipairs(Env.frames) do
        local fn = f._events[event] and f._scripts.OnEvent
        if fn then fn(f, event, ...) end
    end
end
-- Run every frame's OnUpdate once, as a frame of the game would.
function Env.tick(dt)
    Env.now = Env.now + (dt or .25)
    for _, f in ipairs(Env.frames) do
        local fn = f._scripts.OnUpdate
        if fn then fn(f, dt or .25) end
    end
end
-- Run timers that are due.
function Env.runTimers()
    local due = Env.timers
    Env.timers = {}
    for _, t in ipairs(due) do if not t.cancelled then t.fn() end end
end

GetTime = function() return Env.now end
C_Timer = {
    After = function(_, fn) Env.timers[#Env.timers + 1] = { fn = fn } end,
    NewTimer = function(_, fn)
        local t = { fn = fn }
        function t:Cancel() self.cancelled = true end
        Env.timers[#Env.timers + 1] = t
        return t
    end,
}
Enum = { PowerType = { Mana = 0 } }

local function maybe(v) return v end
UnitPower = function(unit) if unit == "player" then return maybe(Env.mana) end return 0 end
UnitPowerMax = function(unit) if unit == "player" then return maybe(Env.manaMax) end return 0 end
InCombatLockdown = function() return Env.combat end
UnitAffectingCombat = function(unit) return Env.combat and (unit == "player" or Env.hostile[unit] or false) end
IsInGroup = function() return Env.group end
IsInRaid = function() return Env.raid end
GetNumGroupMembers = function() return Env.members end
UnitGroupRolesAssigned = function(unit) return Env.roles[unit] or "NONE" end
UnitExists = function(unit) return Env.units[unit] or Env.hostile[unit] or false end
UnitCanAttack = function(_, unit) return Env.hostile[unit] or false end
UnitIsDeadOrGhost = function() return false end
UnitIsUnit = function(a, b) return a == b end
UnitName = function(unit) if unit == "player" then return "Me" end return "Mob " .. unit end
UnitFullName = function(unit) if unit == "player" then return "Me" end return "Mob " .. unit end
GetUnitName = function(unit) return UnitName(unit) end
UnitDetailedThreatSituation = function(_, unit)
    local t = Env.threat[unit]
    if not t then return nil end
    return t[1], t[2], t[3]
end
UnitGetTotalAbsorbs = function() return Env.absorb end
IsModifiedClick = function() return false end
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        for _, a in ipairs(Env.auras) do if a.spellId == id then return a end end
    end,
    GetAuraDataByIndex = function(unit, i, filter)
        if filter == "HARMFUL" then return Env.debuffs and Env.debuffs[unit] and Env.debuffs[unit][i] or nil end
        return Env.auras[i]
    end,
    GetAuraDataByAuraInstanceID = function(_, id)
        for _, a in ipairs(Env.auras) do if a.auraInstanceID == id then return a end end
    end,
}
C_Secrets = { ShouldAurasBeSecret = function() return false end }

-- Daylight UI's API.
local function lookup(t, key)
    local v = t
    for part in key:gmatch("[^.]+") do
        if type(v) ~= "table" then return nil end
        v = v[part]
    end
    return v
end
local view = {
    RegisterMover = function(frame, key, label, spot, opts)
        Env.movers[key] = { frame = frame, label = label, spot = spot, opts = opts }
        return true
    end,
    SuspendMover = function(key, suspended) if Env.movers[key] then Env.movers[key].suspended = suspended end end,
    -- Like Daylight UI: every handler for an event runs, in order.
    On = function(ev, fn)
        Env.handlers, Env.handlerLists = Env.handlers or {}, Env.handlerLists or {}
        local list = Env.handlerLists[ev] or {}
        Env.handlerLists[ev] = list
        list[#list + 1] = fn
        Env.handlers[ev] = function(...) for _, f in ipairs(list) do f(...) end end
    end,
    RegisterCommand = function(name, fn) Env.commands[name] = fn; return true end,
    RegisterTestPart = function(key, label) Env.testParts = Env.testParts or {}; Env.testParts[key] = label; return true end,
    IsPreviewing = function() return Env.previewing == true end,
}
DaylightUI = {
    API = {
        major = 1, minor = 32,
        For = function() return view end,
        Text = function(parent) return parent:CreateFontString() end,
        Media = function(file) return "Interface\\AddOns\\DaylightUI\\Media\\" .. file end,
        IsUnlocked = function() return Env.unlocked end,
        OpenOptions = function(page) Env.opened = page end,
    },
    Motion = { On = function() return false end },
    IsSecret = function(v) return rawequal(v, SECRET) end,
    Soon = function(fn) return function() fn() end end,
    Thousands = function(n) return tostring(n) end,
    RegisterPlugin = function(_, name, spec) Env.plugin = { name = name, spec = spec }; return {} end,
    RegisterModule = function(_, name, spec) Env.module = spec; return spec end,
    Get = function(_, _, key)
        local v = lookup(Env.settings, key)
        if v ~= nil then return v end
        return Env.module and lookup(Env.module.defaults, key)
    end,
    -- Like Daylight UI: a dotted path sets one value inside its group, leaving the rest.
    Set = function(_, _, key, value)
        local t, parts = Env.settings, {}
        for part in key:gmatch("[^.]+") do parts[#parts + 1] = part end
        for i = 1, #parts - 1 do
            if type(t[parts[i]]) ~= "table" then t[parts[i]] = {} end
            t = t[parts[i]]
        end
        t[parts[#parts]] = value
    end,
}

print = function(...) Env.printed = Env.printed or {}; Env.printed[#Env.printed + 1] = table.concat({ ... }, " ") end

-- Load the add-on's files in TOC order with one shared private table.
function Env.load()
    local P = {}
    for line in io.lines("DaylightHealerAuras.toc") do
        if line:match("%.lua$") then assert(loadfile(line))("DaylightHealerAuras", P) end
    end
    return P
end

-- The game's color curves: Evaluate on a hidden value hands back a color Lua can pass on, not read.
CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a, GetRGB = function(self) return self.r, self.g, self.b end } end
C_CurveUtil = { CreateColorCurve = function()
    local c = { points = {} }
    function c:SetType() end
    function c:AddPoint(x, col) self.points[#self.points + 1] = { x, col } end
    function c:Evaluate(v)
        Env.curveUsed = true
        if rawequal(v, SECRET) then
            return { GetRGB = function() return SECRET, SECRET, SECRET end }
        end
        local pick = self.points[1][2]
        for _, p in ipairs(self.points) do if v >= p[1] then pick = p[2] end end
        return pick
    end
    return c
end }

-- What HoT prediction needs to load and parse.
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
SlashCmdList = {}
C_Timer.NewTicker = function(_, fn)
    local t = { fn = fn }
    function t:Cancel() self.cancelled = true end
    return t
end
EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }
UnitGUID = function(unit) return "GUID-" .. unit end
UnitCanAssist = function(_, unit) return not Env.hostile[unit] end
UnitHealthMax = function() return 1000 end
IsPlayerSpell = function(id) return id == 139 end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() return true end }
C_Spell = {
    GetSpellName = function(id) if id == 139 then return "Renew" end end,
    GetSpellDescription = function(id)
        if id == 139 then return "Heals the target of 45 damage over 15 sec." end
    end,
}
local hooks = {}
local forView = DaylightUI.API.For()
forView.Paint = function(kind, fn) hooks["paint:" .. kind] = fn end
forView.Hook = function(t, name, fn) hooks[name] = fn end
DaylightUI.GetModule = function() return nil end
DaylightUI.Print = function(text) print(text) end
DaylightUI.SafeCall = function(fn, ...) return pcall(fn, ...) end

-- The game's mana percent: a fraction, or 0-100 with the ScaleTo100 curve.
CurveConstants = { ScaleTo100 = { scale = 100 } }
UnitPowerPercent = function(_, _, _, curve)
    Env.percentCurve = curve
    if rawequal(Env.mana, SECRET) then return SECRET end
    local f = Env.mana / Env.manaMax
    if curve == CurveConstants.ScaleTo100 then return f * 100 end
    if type(curve) == "table" and curve.Evaluate then return curve:Evaluate(f) end
    return f
end

IsInInstance = function() if Env.instance then return true, Env.instance end return false, "none" end

-- Health for the tank arc: Env.health[unit] = { cur, max }.
UnitHealth = function(unit) local h = Env.health and Env.health[unit]; return h and h[1] or 0 end
UnitHealthMax = function(unit) local h = Env.health and Env.health[unit]; return h and h[2] or 0 end
UnitHealthPercent = function(unit, _, curve)
    local h = Env.health and Env.health[unit]
    if not h then return nil end
    if rawequal(h[1], SECRET) then
        if type(curve) == "table" and curve.Evaluate then return { GetRGB = function() return SECRET, SECRET, SECRET end } end
        return SECRET
    end
    local f = h[1] / h[2]
    if type(curve) == "table" and curve.Evaluate then return curve:Evaluate(f) end
    if curve == CurveConstants.ScaleTo100 then return f * 100 end
    return f
end

-- Spell costs and regen for the mana forecast.
C_Spell.GetSpellPowerCost = function(id) if id == 9999 then return { { type = 0, cost = 100 } } end return {} end
GetManaRegen = function() return Env.regenBase or 0, Env.regenCasting or 0 end

-- Chat and the rez list.
SendChatMessage = function(text, channel) Env.said = Env.said or {}; Env.said[#Env.said + 1] = channel .. ": " .. text end
UnitClass = function(unit) local c = Env.classes and Env.classes[unit] or "PRIEST"; return c, c end
UnitHasIncomingResurrection = function(unit) return Env.rezzing and Env.rezzing[unit] or false end
UnitIsGhost = function(unit) return Env.ghost and Env.ghost[unit] or false end

-- The game's meter and the spellbook, for the heal coach.
Enum.DamageMeterType = { HealingDone = 3 }
Enum.DamageMeterSessionType = { Current = 1 }
C_DamageMeter = { GetCombatSessionSourceFromType = function(_, kind) if kind == 9 then return Env.dispels end return Env.meter end }
local BOOK = { { "Greater Heal", "Rank 1", 2060 }, { "Greater Heal", "Rank 2", 10963 }, { "Greater Heal", "Rank 4", 10965 } }
GetNumSpellTabs = function() return 1 end
GetSpellTabInfo = function() return "General", nil, 0, #BOOK end
GetSpellBookItemName = function(i) local b = BOOK[i]; if b then return b[1], b[2], b[3] end end
local HEALS = { [2060] = { "Heals for 900 to 1000.", 300 }, [10963] = { "Heals for 1100 to 1300.", 370 },
    [10965] = { "Heals for 1800 to 2000.", 600 } }
local realName, realDesc, realCost = C_Spell.GetSpellName, C_Spell.GetSpellDescription, C_Spell.GetSpellPowerCost
C_Spell.GetSpellName = function(id) if HEALS[id] then return "Greater Heal" end return realName(id) end
C_Spell.GetSpellDescription = function(id) if HEALS[id] then return HEALS[id][1] end return realDesc(id) end
C_Spell.GetSpellPowerCost = function(id) if HEALS[id] then return { { type = 0, cost = HEALS[id][2] } } end return realCost(id) end

UnitGetIncomingHeals = function(unit) return Env.incoming and Env.incoming[unit] or nil end

UnitThreatSituation = function(unit) return Env.threatOf and Env.threatOf[unit] or nil end

-- Talents: Env.talents = { points per tab }.
GetNumTalentTabs = function() return Env.talents and #Env.talents or 0 end
GetTalentTabInfo = function(tab) return "Tab" .. tab, "icon", Env.talents and Env.talents[tab] or 0 end

C_Spell.GetSpellSubtext = function(id) if id == 10965 then return "Rank 4" end end
C_Spell.GetSpellTexture = function() return 135913 end
Enum.DamageMeterSessionType.Overall = 2

Enum.DamageMeterType.Dispels = 9

-- A number curve (C_CurveUtil.CreateCurve): step through its points.
C_CurveUtil.CreateCurve = function()
    local c = { points = {} }
    function c:SetType() end
    function c:AddPoint(x, y) self.points[#self.points + 1] = { x, y } end
    function c:Evaluate(v)
        if rawequal(v, SECRET) then return SECRET end
        local pick = self.points[1][2]
        for _, p in ipairs(self.points) do if v >= p[1] then pick = p[2] end end
        return pick
    end
    return c
end

-- Loss of control on a unit: Env.cc[unit] = { locType, timeRemaining }.
C_LossOfControl = {
    GetActiveLossOfControlDataCountByUnit = function(unit) return Env.cc and Env.cc[unit] and 1 or 0 end,
    GetActiveLossOfControlDataByUnit = function(unit) local c = Env.cc and Env.cc[unit]; return c and { locType = c[1], timeRemaining = c[2] } end,
}
