local _, P = ...
if P.Plugin.off then return end

-- The settings page in Daylight UI's options, and /dui aura.

local DUI = DaylightUI
local api = P.API.For(P.ID)

-- HoT prediction's look. Gold with diagonal lines by default, so it can't be mistaken for Daylight
-- UI's own incoming-heal shading (green) or absorbs (light blue) on the same bars.
local HOT = { color = { 1, .78, .25, .6 }, pattern = "diagonal" }
-- On for the classes with HoTs to show (priests' Renew, druids' Rejuvenation and Regrowth).
P.defaults.hotPrediction = P.CLASS == nil or P.CLASS == "PRIEST" or P.CLASS == "DRUID"
P.defaults.welcomed = false
P.defaults.migrated = false
P.defaults.migrated2 = false
P.defaults.hotAppearance = HOT

-- A saved color as { r, g, b, a } with every part a number: a color picker can save { r = ... }
-- or leave a part out (a red of 0 came back missing), and a missing part must not break the paint.
local function CleanColor(c)
    if type(c) ~= "table" then return HOT.color end
    local function part(i, key) local v = c[i] or c[key]; return type(v) == "number" and v or nil end
    local r, g, b, alpha = part(1, "r"), part(2, "g"), part(3, "b"), part(4, "a")
    if not (r or g or b) then return HOT.color end
    return { r or 0, g or 0, b or 0, alpha or HOT.color[4] }
end
P.CleanColor = CleanColor

function P.HotPredictionAppearance()
    local cfg = P.Get("hotAppearance")
    if type(cfg) ~= "table" then return HOT end
    return { color = CleanColor(cfg.color), pattern = cfg.pattern or HOT.pattern }
end

local function RefreshAll()
    for _, part in ipairs({ P.Shield, P.Threat, P.Mana, P.Tank, P.Tank2 }) do
        local ok, err = pcall(part.Refresh)
        if not ok then P.Say("couldn't refresh: " .. tostring(err)) end
    end
    pcall(P.Anchor)
    pcall(P.ApplyAlpha)
    pcall(P.RezUpdate)
    pcall(P.CleanseUpdate)
    if P.TankDispelUpdate then pcall(P.TankDispelUpdate) end
    pcall(P.CoachWindowUpdate)
    pcall(P.GearBoxUpdate)
    pcall(P.ArrangeLabels)
    pcall(P.UpdateLegend)
end
P.RefreshAll = RefreshAll

local function RefreshHot(restyle)
    pcall(P.HotPrediction.Refresh)
    pcall(P.RefreshHotPredictionDisplay, restyle)
end

local hotStarted
local function StartHot()
    if hotStarted then return end
    hotStarted = true
    P.InitHotPredictionDisplay()
    P.HotPrediction.Refresh()
    -- The personal bar and the small party targets are built by Unit Frames without the public
    -- frame reports the rest of the display listens to.
    EventUtil.ContinueOnAddOnLoaded("DaylightUI_UnitFrames", function()
        P.InitHotPredictionDisplay()
        P.InstallHotPredictionUnitFrames()
    end)
end

local function OnSettingChanged(_, key)
    if type(key) == "string" and (key == "hotAppearance" or key:match("^hotAppearance%.")) then
        RefreshHot(true)
    elseif key == "hotPrediction" then
        RefreshHot(false)
    else
        RefreshAll()
    end
end

local function hotColor() return P.HotPredictionAppearance().color end
local function hotOpacity() return hotColor()[4] or HOT.color[4] end
local function hotOff() return P.Get("hotPrediction") == false end

local function off(key) return function(get) return not get(key) end end

-- A piece's position: a column at either side, or an arc above or below.
-- Rows that only mean something on the ring (Layout: Ring around you).
local function notRing(get) return (get("layout.shape") or "ring") ~= "ring" end

local SIDES = { left = "Left (column)", right = "Right (column)", above = "Above (arc)", below = "Below (arc)" }
local SIDE_ORDER = { "left", "right", "above", "below" }

-- Fine-tune: one card for the size and place of whichever piece is picked, instead of the same rows
-- on every piece's card.
P.defaults.tune = "shield"
local TUNE_VALUES = { shield = "Shield", threat = "Threat", mana = "Mana", tank = "Tank", tank2 = "Second tank" }
local TUNE_ORDER = { "shield", "threat", "mana", "tank", "tank2" }
local function Tune(row, field, fallback)
    local function piece() return TUNE_VALUES[P.Get("tune")] and P.Get("tune") or "shield" end
    row.key = "tuneRow." .. field
    row.get = function()
        local v = P.Get(piece() .. "." .. field)
        if v == nil then return fallback end
        return v
    end
    row.set = function(v) return P.Set(piece() .. "." .. field, v) end
    row.default = function()
        local d = P.defaults[piece()]
        local v = type(d) == "table" and d[field]
        if v == nil then return fallback end
        return v
    end
    row.disabled = function() return not P.Get(piece() .. ".enabled") end
    return row
end

-- The heal coach in one choice: the window (with everything), a card or a chat line with the top
-- lesson, or off. Saved as the two switches it always was.
local COACH_VALUES = { window = "The Heal Stats window", card = "A card with the top lesson", chat = "A line in chat", off = "Off" }
local COACH_ORDER = { "window", "card", "chat", "off" }
local function CoachMode()
    if P.Get("coachWidget.enabled") then return "window" end
    if P.Get("coach.enabled") then return P.Get("coach.show") == "chat" and "chat" or "card" end
    return "off"
end
local function SetCoachMode(v)
    P.Set("coachWidget.enabled", v == "window")
    P.Set("coach.enabled", v ~= "off")
    if v == "card" or v == "chat" then P.Set("coach.show", v) end
end

-- Show: when the aura, or one piece, is on screen.
local SHOW_PIECE, SHOW_PIECE_ORDER = { inherit = "Same as the whole aura" }, { "inherit" }
for _, k in ipairs(P.SHOW_ORDER) do SHOW_PIECE[k] = P.SHOW_VALUES[k]; SHOW_PIECE_ORDER[#SHOW_PIECE_ORDER + 1] = k end

DUI:RegisterModule(P.ID, {
    plugin = P.ID,
    label = "Healer Auras",
    defaults = P.defaults,
    OnEnable = function()
        -- Settings saved under the folder's name before the first release (DaylightHealerAura), once.
        if not P.Get("migrated") then
            local ok, mods = pcall(function() return DaylightUI.DB.Active().modules end)
            local old = ok and type(mods) == "table" and mods.DaylightHealerAura
            -- Value by value, so the settings you never changed keep their defaults (a whole group
            -- copied over would drop them).
            local function copy(prefix, t)
                for key, value in pairs(t) do
                    local path = prefix and (prefix .. "." .. key) or key
                    local isColor = type(value) == "table" and (value[1] ~= nil or value.r ~= nil)
                    if type(value) == "table" and not isColor then
                        copy(path, value)
                    elseif type(value) ~= "function" then
                        P.Set(path, value)
                    end
                end
            end
            if type(old) == "table" then copy(nil, old) end
            P.Set("migrated", true)
        end
        -- 0.2: Opacity and Out of a fight became Daylight UI's fade (Opacity & fade), and threat's own
        -- colors the color theme (Look > Colors). Only what you'd changed is carried over.
        if not P.Get("migrated2") then
            local ok, mine = pcall(function() return DaylightUI.DB.Active().modules[P.ID] end)
            local layout = ok and type(mine) == "table" and type(mine.layout) == "table" and mine.layout or {}
            local alpha, idle = tonumber(layout.alpha), tonumber(layout.idleAlpha)
            if alpha then P.Set("fade.opacity", alpha) end
            if idle then
                if idle >= 1 then P.Set("fade.mode", "never")
                else P.Set("fade.alpha", (alpha or 1) * idle) end
            end
            local threat = ok and type(mine) == "table" and type(mine.threat) == "table" and mine.threat or {}
            if threat.palette == "colorblind" or threat.palette == "classic" then P.Set("layout.colors", threat.palette) end
            P.Set("migrated2", true)
        end
        RefreshAll()
        -- The first time: where the settings are, and how to see the aura out of a fight.
        if not P.Get("welcomed") then
            P.Say("/dui aura to set it up. The Test frame switch at the top of its page shows it on screen.")
            P.Set("welcomed", true)
        end
        local ok, err = pcall(StartHot)
        if not ok then P.Say("HoT prediction couldn't start: " .. tostring(err)) end
    end,
    OnSettingChanged = OnSettingChanged,
    options = { pages = {
        { id = "main", label = "Healer Auras", sample = P.BuildSample,
          -- The page header's Test frame switch: the aura on screen with sample amounts.
          preview = { "plugin." .. P.ID .. "." .. P.TEST_PART },
          desc = "A healer's HUD around your character. /dui unlock moves it; /dui aura debug prints what the game tells it, for bug reports.",
          groups = {
            -- Ring ---------------------------------------------------------------------------
            { label = "Ring", tab = "Ring", items = {
                { type = "dropdown", key = "layout.show", label = "When it shows", values = P.SHOW_VALUES, order = P.SHOW_ORDER,
                  desc = "When the aura is on screen. Each piece can follow this or have its own (Pieces tab). /dui unlock always shows it." },
                { type = "dropdown", key = "layout.shape", label = "Layout", values = P.SHAPE_VALUES, order = P.SHAPE_ORDER,
                  desc = "Ring around you: each piece on its own side. Half ring: every piece side by side on one arc. Stack: a straight bar per piece, with its name and number. Order (Fine-tune) sets which comes first." },
                { type = "dropdown", key = "layout.side", label = "Side", values = P.SHAPE_SIDES, order = P.SHAPE_SIDE_ORDER,
                  desc = "Where the half ring or the stack sits around you.",
                  hidden = function(get) return not notRing(get) end },
                { type = "dropdown", key = "layout.raidShape", label = "In raids", values = P.RAID_SHAPE_VALUES, order = P.RAID_SHAPE_ORDER,
                  desc = "A different layout while you're in a raid, like a half ring above you so raid frames can sit under you. It switches when you join or leave one." },
                { type = "dropdown", key = "layout.raidSide", label = "Side in raids", values = P.SHAPE_SIDES, order = P.SHAPE_SIDE_ORDER,
                  desc = "Where the half ring or the stack sits in a raid.",
                  hidden = function(get) local r = get("layout.raidShape") return r ~= "half" and r ~= "stack" end },
                { type = "slider", key = "layout.radius", label = "Ring size", min = 60, max = 300, step = 5, unit = "px",
                  desc = "How far from your character the pieces sit (and, for a stack, how long its bars are)." },
                { type = "dropdown", key = "layout.anchor", label = "Line up with",
                  values = { own = "Its own spot (/dui unlock)", procs = "Daylight UI's proc alerts" }, order = { "own", "procs" },
                  desc = "Lined up with Daylight UI's proc alerts, the aura centers where they sit and moves with them.",
                  disabled = function() return not P.Read(P.API.GetFrame, "procs") end },
            } },
            { label = "Look", items = {
                { type = "dropdown", key = "layout.style", label = "Style", values = P.STYLE_VALUES, order = P.STYLE_ORDER,
                  desc = "Plates: short glowing rungs (from HALO). Ribbon: one solid band. Pips: big round dots. Hairline: a thin glowing line. Neon: white-hot rungs in a halo. Blocks: chunky rounded segments." },
                { type = "dropdown", key = "layout.colors", label = "Colors", values = P.THEME_VALUES, order = P.THEME_ORDER,
                  desc = "The colors for high, getting low and low: the tank's health, your threat and your mana, with the shield's and the stunned tank's to match." },
                { type = "dropdown", key = "layout.fade", label = "Fade along the bar", values = P.FADE_VALUES, order = P.FADE_ORDER,
                  desc = "Tail: the fill brightens toward where it ends (where the game shows the number). Soft ends: each piece feathers off at both tips." },
                { type = "slider", key = "layout.plateSize", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  desc = "How thick every bar is, unless a piece has its own (Fine-tune)." },
                { type = "slider", key = "layout.round", label = "Roundness", min = 0, max = 1, step = .05, unit = "%",
                  desc = "0% keeps gentle curves; 100% bends each piece to the circle around your character." , hidden = notRing },
                { type = "slider", key = "layout.track", label = "Empty plates", min = 0, max = .5, step = .05, unit = "%",
                  desc = "The empty part of each piece, drawn faintly so it reads as a whole. 0% hides it." },
                { type = "dropdown", key = "layout.labels", label = "Numbers",
                  values = { inside = "In the piece", ["end"] = "At the end", off = "Off" }, order = { "inside", "end", "off" } },
                { type = "dropdown", key = "layout.stack", label = "Pieces on one side",
                  values = { rings = "Rings, nested", bundle = "Bundled into one shape" }, order = { "rings", "bundle" } , hidden = notRing },
                { type = "slider", key = "layout.ringGap", label = "Space between rings", min = 30, max = 80, step = 2, unit = "px",
                  desc = "How far apart pieces sharing a side sit, each ring further out (two tanks above you, shield and threat on one side).",
                  hidden = function(get) return notRing(get) or get("layout.stack") == "bundle" end },
                { type = "slider", key = "layout.laneGap", label = "Lane spacing", min = 12, max = 40, step = 1, unit = "px",
                  hidden = function(get) return notRing(get) or get("layout.stack") ~= "bundle" end },
            } },
            { label = "Opacity & fade", items = {
                { type = "slider", key = "fade.opacity", label = "Opacity", min = .2, max = 1, step = .05, unit = "%",
                  desc = "How solid the aura is while shown." },
                { type = "dropdown", key = "fade.mode", label = "Visible", values = P.FADE_MODES, order = P.FADE_MODE_ORDER,
                  desc = "Fade out of combat: fades a while after a fight and comes back in one. Fade in combat: the other way round. Fade until mouseover: faded until your mouse is over it. Drinking, /dui unlock and the Test frame always bring it back." },
                { type = "slider", key = "fade.alpha", label = "Faded opacity", min = 0, max = .9, step = .05, unit = "%",
                  hidden = function(get) return get("fade.mode") == "never" end },
                { type = "slider", key = "fade.delay", label = "Delay", min = 0, max = 30, step = .5,
                  desc = "Seconds before it fades.", hidden = function(get) return get("fade.mode") == "never" end },
                { type = "toggle", key = "fade.mouseover", label = "Show on mouseover",
                  hidden = function(get) return get("fade.mode") == "never" end },
            } },
            -- Pieces -------------------------------------------------------------------------
            { label = "Shield", tab = "Pieces", switch = "shield.enabled", items = {
                { type = "toggle", key = "shield.enabled", label = "Show your shield",
                  desc = "Your Power Word: Shield draining as it absorbs." },
                { type = "dropdown", key = "shield.side", label = "Position", values = { left = "Left", right = "Right" , hidden = notRing },
                  order = { "left", "right" }, disabled = off("shield.enabled") },
                { type = "dropdown", key = "shield.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("shield.enabled") },
                { type = "toggle", key = "offspec.shield", label = "Show when I'm not healing", disabled = off("shield.enabled") },
                { type = "dropdown", key = "shield.colors", label = "Colors",
                  values = { theme = "The color theme's", ["white-yellow"] = "White, yellow with Weakened Soul",
                      ["white-orange"] = "White, orange with Weakened Soul", ["accent-orange"] = "Daylight UI's accent, orange with Weakened Soul" },
                  order = { "theme", "white-yellow", "white-orange", "accent-orange" },
                  desc = "The second color shows while Weakened Soul is on you.", disabled = off("shield.enabled") },
                { type = "toggle", key = "shield.ownOnly", label = "Only your own shields",
                  desc = "Other priests' shields are left out: the game often hides how strong they started.",
                  disabled = off("shield.enabled") },
            } },
            { label = "Threat", switch = "threat.enabled", items = {
                { type = "toggle", key = "threat.enabled", label = "Show your threat",
                  desc = "How close you are to pulling a mob off the tank: safe, a warning, then danger." },
                { type = "dropdown", key = "threat.side", label = "Position", values = SIDES, order = SIDE_ORDER, disabled = off("threat.enabled") , hidden = notRing },
                { type = "dropdown", key = "threat.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("threat.enabled") },
                { type = "toggle", key = "offspec.threat", label = "Show when I'm not healing", disabled = off("threat.enabled") },
                { type = "slider", key = "threat.warnAt", label = "Warn from", min = 50, max = 95, step = 5, unit = "%",
                  desc = "The warning color (and the pulse) from this much of the tank's threat.", disabled = off("threat.enabled") },
                { type = "toggle", key = "threat.pulse", label = "Pulse when close", disabled = off("threat.enabled") },
                { type = "toggle", key = "threat.hideTank", label = "Hide when I'm the tank", disabled = off("threat.enabled") },
            } },
            { label = "Mana", switch = "mana.enabled", items = {
                { type = "toggle", key = "mana.enabled", label = "Show your mana",
                  desc = "Your mana, the five-second rule, and in a fight how long it lasts." },
                { type = "dropdown", key = "mana.position", label = "Position", values = SIDES, order = SIDE_ORDER, disabled = off("mana.enabled") , hidden = notRing },
                { type = "dropdown", key = "mana.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("mana.enabled") },
                { type = "toggle", key = "offspec.mana", label = "Show when I'm not healing", disabled = off("mana.enabled") },
                { type = "dropdown", key = "mana.color", label = "Color",
                  values = { aura = "The color theme's", daylight = "Daylight UI's mana color", custom = "One you pick" },
                  order = { "aura", "daylight", "custom" }, disabled = off("mana.enabled") },
                { type = "color", key = "mana.customColor", label = "Your color",
                  hidden = function(get) return get("mana.color") ~= "custom" end, disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.forecast", label = "How long it lasts",
                  desc = "In a fight: lasts ~45s at your pace, red under 20 seconds.", disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.fiveSecond", label = "Five-second rule",
                  desc = "The plates dim while your spirit regen is paused.", disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.lowOOC", label = "Remind me to drink",
                  desc = "Out of a fight under the level below, the bar shows anyway, shading toward red, with Drink.",
                  disabled = off("mana.enabled") },
                { type = "slider", key = "mana.lowAt", label = "Remind under", min = .2, max = .8, step = .05, unit = "%",
                  hidden = function(get) return not get("mana.lowOOC") end, disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.drinking", label = "Show while drinking",
                  desc = "The bar refills with the time until you're full.", disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.hideFull", label = "Hide when full out of a fight", disabled = off("mana.enabled") },
            } },
            { label = "Tank", switch = "tank.enabled", items = {
                { type = "toggle", key = "tank.enabled", label = "Show the tank's health",
                  desc = "The tank's health on the ring: high, getting low under 50%, low under 25%." },
                { type = "dropdown", key = "tank.position", label = "Position", values = SIDES, order = SIDE_ORDER, disabled = off("tank.enabled") , hidden = notRing },
                { type = "dropdown", key = "tank.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("tank.enabled") },
                { type = "toggle", key = "offspec.tank", label = "Show when I'm not healing", disabled = off("tank.enabled") },
                { type = "dropdown", key = "tank.who", label = "Tank", values = { auto = "Found for me", focus = "Your focus" },
                  order = { "auto", "focus" },
                  desc = "Found for me: the tank role; else whoever holds the mobs, else a warrior, paladin or druid; else your focus.",
                  disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.heals", label = "Heals coming, on the bar",
                  desc = "Heals being cast on the tank, then the HoT healing still to come, as plates past their health.",
                  get = function() return P.Get("tank.heals") ~= false or P.Get("tank.hots") ~= false end,
                  set = function(v) P.Set("tank.hots", v); return P.Set("tank.heals", v) end,
                  default = function() return true end, disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.stun", label = "Show when stunned",
                  desc = "The arc changes color and says STUNNED (or feared, asleep...) with the seconds left.", disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.dispel", label = "Dispel alert",
                  desc = "When the tank is stunned, feared, asleep, polymorphed or charmed by something you can remove, a big icon of it pops up beside the tank's arc, glowing in its debuff color, with DISPEL under it.",
                  disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.dispelSound", label = "Dispel alert sound", disabled = function() return P.Get("tank.enabled") == false or P.Get("tank.dispel") == false end },
                { type = "toggle", key = "tank.dispelSolo", label = "Your own debuffs there when solo",
                  desc = "Out of a group, the dispel alert shows any debuff on you that you can remove, in the tank's spot, and a click casts it on you. It takes the place of the solo cleanse square.",
                  disabled = function() return P.Get("tank.enabled") == false or P.Get("tank.dispel") == false end },
                { type = "toggle", key = "tank.flash", label = "Flash when it drops fast", disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.name", label = "Show the tank's name", disabled = off("tank.enabled") },
                { type = "toggle", key = "tank2.enabled", label = "Second tank in raids",
                  desc = "A raid's second tank on its own piece, just outside the first (or next to it in a half ring or stack): the next with the tank role or the raid's main tank mark, else whoever else is holding mobs. Nothing shows without one. Place it with Fine-tune > Second tank.",
                  disabled = off("tank.enabled") },
            } },
            { label = "Fine-tune", items = {
                { type = "dropdown", key = "tune", label = "Piece", values = TUNE_VALUES, order = TUNE_ORDER,
                  desc = "Which piece the rows below set." },
                Tune({ type = "slider", label = "Order", min = 1, max = 4, step = 1,
                  desc = "When pieces share a side they stack outward: 1 is closest." }, "order", 1),
                Tune({ type = "slider", label = "Length", min = .6, max = 1.4, step = .05, unit = "%" }, "length", 1),
                Tune({ type = "slider", label = "Distance from center", min = -80, max = 80, step = 2, unit = "px" }, "nudge", 0),
                Tune({ type = "toggle", label = "Show its number" }, "text", true),
                Tune({ type = "toggle", label = "Own plate size" }, "plateOwn", false),
                Tune({ type = "slider", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  hidden = function() return not P.Get(P.Get("tune") .. ".plateOwn") end }, "plateSize", 18),
            } },
            -- Coach --------------------------------------------------------------------------
            { label = "Heal Stats + Coach", tab = "Heal Stats + Coach", items = {
                { type = "dropdown", key = "coachMode", label = "Heal coach", values = COACH_VALUES, order = COACH_ORDER,
                  desc = "After each fight: healing per mana against your usual, your healing mix, where your mana went, cleanses, and lessons from your own numbers. The window shows it all; a card or a chat line gives the top lesson.",
                  get = CoachMode, set = SetCoachMode, default = function() return "window" end },
                { type = "dropdown", key = "coachWidget.show", label = "After fights",
                  values = { after = "Pops up after a fight (close it with its ×)", collapse = "Pops up, then shrinks to a bar", always = "Always on screen" },
                  order = { "after", "collapse", "always" }, hidden = function() return CoachMode() ~= "window" end },
                { type = "dropdown", key = "coachWidget.where", label = "Where",
                  values = { instance = "In dungeons and raids", anywhere = "Anywhere" }, order = { "instance", "anywhere" },
                  get = function() return P.Get("coachWidget.where") end,
                  set = function(v) P.Set("coach.where", v); return P.Set("coachWidget.where", v) end,
                  default = function() return "instance" end, hidden = function() return CoachMode() == "off" end },
                { type = "dropdown", key = "coachWidget.scope", label = "Numbers for",
                  values = { current = "The last fight", overall = "This session" }, order = { "current", "overall" },
                  hidden = function() return CoachMode() ~= "window" end },
                { type = "slider", key = "coachWidget.rows", label = "Heals listed", min = 3, max = 10, step = 1,
                  hidden = function() return CoachMode() ~= "window" end },
                { type = "slider", key = "coach.minOver", label = "Speak up from", min = 10, max = 60, step = 5, unit = "%",
                  desc = "How much a rank has to overheal before the coach suggests a cheaper one.",
                  hidden = function() return CoachMode() == "off" end },
                { type = "toggle", key = "runSummary.enabled", label = "Run summary",
                  desc = "When you leave a dungeon or raid after a few fights you healed: the whole run, drawn like the coach, with the tips that came up most. /dui aura run shows the last one again." },
                { type = "toggle", key = "gearBox.enabled", label = "Heal Stats panel (Gear and Targets)",
                  desc = "Beside the minimap, folded with their tab. Gear: your stats and what that gear could heal at best. Targets: your average fight against targets set from it (HPS, healing per mana, casting, overheal), and what to work on first. /dui aura gear lists every number." },
                { type = "dropdown", key = "gearBox.dock", label = "Heal Stats position",
                  values = { minimap = "Beside the minimap (as Glowey's stat box docks)", free = "Free: move it with /dui unlock" },
                  order = { "minimap", "free" },
                  set = function(v) P.Set("gearBox.dock", v); pcall(P.GearBoxUpdate) end,
                  hidden = function() return not P.Get("gearBox.enabled") end },
                { type = "text", label = "/dui aura coach prints the whole last fight." },
            } },
            -- Group --------------------------------------------------------------------------
            { label = "Rez list", tab = "Group", switch = "rez.enabled", items = {
                { type = "toggle", key = "rez.enabled", label = "Rez list after a wipe",
                  desc = "Your group's dead: who's being rezzed, who released, who's waiting. Click a name to target them." },
                { type = "dropdown", key = "rez.where", label = "Where",
                  values = { instance = "In dungeons and raids", anywhere = "Anywhere" }, order = { "instance", "anywhere" },
                  disabled = off("rez.enabled") },
            } },
            { label = "Prayer of Mending", switch = "mending.enabled", items = {
                { type = "toggle", key = "mending.enabled", label = "Show where it is",
                  set = function(v) P.Set("mending.enabled", v); pcall(P.MendingUpdate) end,
                  desc = "A big yellow-orange icon on the party or raid frame of whoever holds your Prayer of Mending, with the jumps it has left. It follows the buff as it jumps, in a fight too." },
                { type = "slider", key = "mending.size", label = "Icon size", min = 14, max = 40, step = 1, unit = "px",
                  desc = "Never taller than the frame it's on, so it fits small raid tiles.",
                  set = function(v) P.Set("mending.size", v); pcall(P.MendingUpdate) end, disabled = off("mending.enabled") },
                { type = "dropdown", key = "mending.spot", label = "Where on the frame",
                  desc = "Where on the health bar, in a 3 x 3 grid. In the top or bottom row it's about half the bar's height, so it stays in its row.",
                  values = { topleft = "Top left", top = "Top middle", topright = "Top right",
                      left = "Middle left", center = "Middle", right = "Middle right",
                      bottomleft = "Bottom left", bottom = "Bottom middle", bottomright = "Bottom right" },
                  order = { "topleft", "top", "topright", "left", "center", "right", "bottomleft", "bottom", "bottomright" },
                  set = function(v) P.Set("mending.spot", v); pcall(P.MendingUpdate) end, disabled = off("mending.enabled") },
                { type = "toggle", key = "mending.float", label = "Float over the edge",
                  desc = "Centered on that corner or edge of the health bar, half over it, so it stands out and covers less. Off: inside the bar.",
                  set = function(v) P.Set("mending.float", v); pcall(P.MendingUpdate) end, disabled = off("mending.enabled") },
                { type = "toggle", key = "mending.pets", label = "Notice when it's on a pet",
                  desc = "Pets have no frame here, so when it jumps to one its icon shows just above your party or raid frames with whose pet it is (\"on Mira's pet\"). Click it to target the pet; right-click casts the spell picked below on it.",
                  set = function(v) P.Set("mending.pets", v); pcall(P.MendingUpdate) end, disabled = off("mending.enabled") },
                { type = "dropdown", key = "mending.petClick", label = "Pet notice: right-click casts",
                  values = (function() local v = {} for k, e in pairs(P.MENDING_PET_SPELLS) do v[k] = e[4] end return v end)(),
                  order = P.MENDING_PET_ORDER,
                  desc = "On the pet, without changing your target. Changes take effect between fights.",
                  set = function(v) P.Set("mending.petClick", v); pcall(P.MendingUpdate) end,
                  disabled = function() return P.Get("mending.enabled") == false or P.Get("mending.pets") == false end },
                { type = "slider", key = "mending.petX", label = "Pet notice: left / right", min = -150, max = 150, step = 1, unit = "px",
                  set = function(v) P.Set("mending.petX", v); pcall(P.MendingUpdate) end, disabled = function() return P.Get("mending.enabled") == false or P.Get("mending.pets") == false end },
                { type = "slider", key = "mending.petY", label = "Pet notice: up / down", min = -150, max = 150, step = 1, unit = "px",
                  desc = "From just above the top-left of your party or raid frames.",
                  set = function(v) P.Set("mending.petY", v); pcall(P.MendingUpdate) end, disabled = function() return P.Get("mending.enabled") == false or P.Get("mending.pets") == false end },
            } },
            { label = "Cleanse", switch = "cleanse.enabled", items = {
                { type = "toggle", key = "cleanse.enabled", label = "Cleanse squares",
                  desc = "A square for each person in your group or raid. Left-click or right-click one to cast your cleanses on them (a priest's Dispel Magic and Abolish Disease). It lights up with the debuff and its color when they have something you can remove. Move it with /dui unlock." },
                { type = "toggle", key = "offspec.cleanse", label = "Show when I'm not healing", disabled = off("cleanse.enabled") },
                { type = "toggle", key = "cleanse.solo", label = "Show when solo",
                  desc = "Out of a group, a single square for yourself, to clear your own debuffs.", disabled = off("cleanse.enabled") },
                { type = "slider", key = "cleanse.size", label = "Square size", min = 12, max = 48, step = 1, unit = "px",
                  disabled = off("cleanse.enabled") },
                { type = "slider", key = "cleanse.perLine", label = "Squares per row", min = 1, max = 40, step = 1,
                  desc = "How many squares in a row (or a column, when filling columns) before the next one starts.",
                  disabled = off("cleanse.enabled") },
                { type = "dropdown", key = "cleanse.fill", label = "Fill", values = { rows = "Rows first", columns = "Columns first" },
                  order = { "rows", "columns" }, disabled = off("cleanse.enabled") },
                { type = "dropdown", key = "cleanse.growX", label = "Grow sideways", values = { right = "To the right", left = "To the left" },
                  order = { "right", "left" }, disabled = off("cleanse.enabled") },
                { type = "dropdown", key = "cleanse.growY", label = "Grow up or down", values = { down = "Down", up = "Up" },
                  order = { "down", "up" }, disabled = off("cleanse.enabled") },
                { type = "toggle", key = "cleanse.groupBreak", label = "Each raid group on its own row",
                  desc = "A new row (or column) for each group, with a little extra space between groups.",
                  disabled = off("cleanse.enabled") },
                { type = "toggle", key = "cleanse.classColors", label = "Class colors", desc = "The dim square in each person's class color.",
                  disabled = off("cleanse.enabled") },
                { type = "toggle", key = "cleanse.filters", label = "Filter bar",
                  desc = "In a raid: All, Mine (your group), Tanks, Healers (the healer role, and you while you heal), or click group numbers to show just those groups. In a party: All, Tanks or Healers. Works in a fight. It stays hidden until you point at its spot, or rest on the squares for a moment (quick clicks to cleanse don't bring it up), and shows faintly while a filter is on.",
                  disabled = off("cleanse.enabled") },
                { type = "text", label = "Changes take effect between fights: the game keeps the squares as they are during one." },
            } },
            { label = "Callouts", items = {
                { type = "toggle", key = "callouts.drinking", label = "Say when I drink",
                  desc = "A line to your party or raid. Never solo, never more than once in 20 seconds." },
                { type = "dropdown", key = "callouts.drinkText", label = "What to say",
                  values = { ["Drinking"] = "Drinking", ["Drinking, one moment"] = "Drinking, one moment",
                      ["Drinking, wait for me"] = "Drinking, wait for me" },
                  order = { "Drinking", "Drinking, one moment", "Drinking, wait for me" },
                  hidden = function(get) return not get("callouts.drinking") end },
                { type = "toggle", key = "callouts.lowMana", label = "Say when my mana runs low",
                  desc = "Once a fight, with your mana left." },
                { type = "slider", key = "callouts.lowAt", label = "Low mana at", min = 5, max = 50, step = 5, unit = "%",
                  hidden = function(get) return not get("callouts.lowMana") end },
                { type = "dropdown", key = "callouts.lowText", label = "What to say",
                  values = { ["Low mana"] = "Low mana (18%)", ["OOM soon"] = "OOM soon (18%)", ["Need mana"] = "Need mana (18%)" },
                  order = { "Low mana", "OOM soon", "Need mana" },
                  hidden = function(get) return not get("callouts.lowMana") end },
            } },
            { label = "HoT prediction", items = {
                { type = "toggle", key = "hotPrediction", label = "Show healing still to come from HoTs",
                  desc = "Extends each health bar by the healing your Renew (and group members' Rejuvenation and Regrowth, from other Healer Auras users) still has to do. If it would overheal, the marked area slides back into the bar. Works on Daylight UI's unit frames, party and raid frames, nameplates and personal bar.",
                  get = function() return P.Get("hotPrediction") ~= false end,
                  set = function(value) return P.Set("hotPrediction", value) end,
                  default = function() return true end },
                { type = "color", key = "hotAppearance.color", label = "Color", get = hotColor,
                  desc = "Pick one that stands apart from Daylight UI's incoming-heal color (Unit Frames > Colors).",
                  default = function() return HOT.color end,
                  set = function(c)
                      local clean = CleanColor(c)
                      return P.Set("hotAppearance.color", { clean[1], clean[2], clean[3], hotOpacity() })
                  end,
                  disabled = hotOff },
                { type = "slider", key = "hotAppearance.opacity", label = "Opacity", min = 0, max = 1, step = .05, unit = "%",
                  get = hotOpacity, default = function() return HOT.color[4] end,
                  set = function(alpha) local c = hotColor(); return P.Set("hotAppearance.color", { c[1], c[2], c[3], alpha }) end,
                  disabled = hotOff },
                { type = "dropdown", key = "hotAppearance.pattern", label = "Pattern",
                  order = { "solid", "diagonal", "cross", "dots" },
                  values = { solid = "Solid", diagonal = "Diagonal lines", cross = "Crosshatch", dots = "Dots" },
                  desc = "Lines and dots also set it apart from incoming heals, which are flat.",
                  get = function() return P.HotPredictionAppearance().pattern end,
                  default = function() return HOT.pattern end,
                  set = function(value) return P.Set("hotAppearance.pattern", value) end,
                  disabled = hotOff },
                { type = "text", label = "/aurahot <spell ID> shows how a HoT's healing is worked out from its tooltip." },
            } },
          } },
    } },
})

-- Test mode on or off (the Test frame switch, /dui test, or a fight ending it): redraw with or
-- without the samples.
pcall(api.On, "TestModeChanged", function() RefreshAll() end)

-- /dui aura [options|debug]
local okCmd, cmd = pcall(api.RegisterCommand, "aura", function(rest)
    local word = (type(rest) == "string" and rest or ""):lower():match("^%s*(%S*)")
    if word == "coach" then
        P.Coach.Command((type(rest) == "string" and rest or ""):lower():match("^%s*%S+%s+(%S+)"))
    elseif word == "cleanse" then
        P.CleanseTestToggle()
    elseif word == "run" then
        P.RunSummaryCommand()
    elseif word == "gear" then
        P.GearCommand()
    elseif word == "pom" then
        for _, line in ipairs(P.MendingReport()) do P.Say(line) end
    elseif word == "debug" then
        P.Say(P.Shield.Debug())
        for _, line in ipairs(P.Threat.Debug()) do P.Say(line) end
        P.Say(P.Mana.Debug())
        P.Say(P.Tank.Debug())
        P.Say("Cleanse squares: " .. tostring(P.cleanseWhy or "not set up yet"))
        P.Say(("Cleanse lights: %d buttons made by the game%s"):format(P.cleanseLit or 0,
            P.cleanseLightErr and (", error adding a slot: " .. P.cleanseLightErr) or ", no errors"))
        P.Say(("Tank dispel alert: %s; %d icons made by the game%s"):format(tostring(P.tankDispelWhy), P.tankDispelLit or 0,
            P.tankDispelErr and (", error adding a slot: " .. P.tankDispelErr) or ", no errors"))
        for _, piece in ipairs({ "tank", "tank2" }) do
            local n = P.tankNames and P.tankNames[piece]
            if n then
                local b = n.box
                P.Say(("Click %s's name to target: %s, %s, mouse %s"):format(piece, tostring(n.unit or "no tank"),
                    b and ("%dx%d"):format(math.floor(b[2] - b[1] + .5), math.floor(b[3] - b[4] + .5)) or "no text showing",
                    n.mouse and "on" or "off"))
            end
        end
        P.Say(("Prayer of Mending: %s; %d icons made by the game%s"):format(tostring(P.mendingWhy), P.mendingLit or 0,
            P.mendingErr and (", error adding a slot: " .. P.mendingErr) or ", no errors"))
    elseif word == "" or word == "options" or word == "config" then
        pcall(P.API.OpenOptions, P.ID .. ".main")
    else
        P.Say("/dui aura: open the settings. Also: run (the last dungeon or raid's summary), gear (your healing stats and where each number comes from), cleanse test (squares light for every debuff type), debug (what the game tells the plugin), coach (the last fight's heal ranks), coach debug.")
    end
end, "Healer Auras: settings (options, debug)")
if not okCmd or cmd == false then P.Say("/dui aura is taken by another plugin; use the settings instead.") end
