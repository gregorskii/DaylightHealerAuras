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
    for _, part in ipairs({ P.Shield, P.Threat, P.Mana, P.Tank }) do
        local ok, err = pcall(part.Refresh)
        if not ok then P.Say("couldn't refresh: " .. tostring(err)) end
    end
    pcall(P.Anchor)
    pcall(P.ApplyAlpha)
    pcall(P.RezUpdate)
    pcall(P.CoachWindowUpdate)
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

local function ORDER(piece)
    return { type = "slider", key = piece .. ".order", label = "Order", min = 1, max = 4, step = 1,
        desc = "When pieces share a side they stack outward from your character: 1 is closest.",
        disabled = off(piece .. ".enabled") }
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
          desc = "A healer's HUD around your character. Move it with /dui unlock.",
          groups = {
            { label = "Layout", items = {
                { type = "dropdown", key = "layout.show", label = "When the aura shows", values = P.SHOW_VALUES, order = P.SHOW_ORDER,
                  desc = "When the aura is on screen. Each piece can follow this or have its own (When it shows, in each piece's card). /dui unlock always shows it." },
                { type = "slider", key = "layout.radius", label = "Ring size", min = 60, max = 300, step = 5, unit = "px",
                  desc = "How far from your character the pieces sit: the ring they're all on. Raise it if the bottom arc covers your target or party frames." },
                { type = "slider", key = "layout.alpha", label = "Opacity", min = .2, max = 1, step = .05, unit = "%",
                  desc = "How see-through the whole aura is." },
                { type = "slider", key = "layout.idleAlpha", label = "Out of a fight", min = 0, max = 1, step = .05, unit = "%",
                  desc = "Fades the aura while you're not fighting, to this share of its opacity. 100% keeps it as it is; 0% hides it until a fight starts." },
                { type = "slider", key = "layout.plateSize", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  desc = "How thick every bar is, unless a piece has its own (Own plate size, in its card). In a bundle, a lane stays within Lane spacing." },
                { type = "slider", key = "layout.round", label = "Roundness", min = 0, max = 1, step = .05, unit = "%",
                  desc = "How far the pieces bend toward a circle around your character. 0% keeps gentle curves; 100% bends each to the circle through its distance from you." },
                { type = "dropdown", key = "layout.anchor", label = "Line up with",
                  values = { own = "Its own spot (move it with /dui unlock)", procs = "Daylight UI's proc alerts" },
                  order = { "own", "procs" },
                  desc = "Daylight UI's proc alerts sit where you put the middle of your character. Lined up with them, the aura centers there too, and moving the proc alerts in /dui unlock moves it with them.",
                  disabled = function() return not P.Read(P.API.GetFrame, "procs") end },
                { type = "dropdown", key = "layout.stack", label = "Stacking",
                  values = { rings = "Rings: each piece its own column, nested", bundle = "Bundle: one shape, a thin lane each" },
                  order = { "rings", "bundle" },
                  desc = "How pieces sharing a side sit together. Bundle makes them one column (or arc) of thin lanes with their numbers in a row: cleanest with all three on one side." },
                { type = "slider", key = "layout.laneGap", label = "Lane spacing", min = 12, max = 40, step = 1, unit = "px",
                  desc = "In a bundle, how far apart the lanes sit.",
                  disabled = function(get) return get("layout.stack") ~= "bundle" end },
                { type = "dropdown", key = "layout.labels", label = "Numbers",
                  values = { inside = "In the piece", ["end"] = "At the end", off = "Off" }, order = { "inside", "end", "off" },
                  desc = "In the piece: small, in a gap at each piece's middle, the same on every piece. At the end: past each piece's outer end, full size; a bundle shows only its most urgent number there." },
                { type = "slider", key = "layout.track", label = "Empty plates", min = 0, max = .5, step = .05, unit = "%",
                  desc = "The empty part of the threat and mana pieces, drawn faintly so each reads as a whole arc or column. 0% hides it." },
                { type = "text", label = "/dui unlock moves the whole aura." },
            } },
            { label = "When I'm not healing", items = {
                { type = "text", label = "WoW Forever has no specs: you're healing when your group role is Healer, or, with no role set, when most of your talents are in a healing tree (Holy for paladins, Discipline and Holy for priests, Restoration for druids and shamans; no talents yet counts too). The rest of the time, these pieces show or hide. Classes that don't heal always use these." },
                { type = "toggle", key = "offspec.threat", label = "Threat", desc = "Pulling aggro matters for damage too." },
                { type = "toggle", key = "offspec.mana", label = "Mana" },
                { type = "toggle", key = "offspec.shield", label = "Shield", desc = "Shadow priests shield themselves too; warlocks have Voidwalker Sacrifice." },
                { type = "toggle", key = "offspec.tank", label = "Tank", desc = "Keeping the tank up is the healer's job." },
            } },
            { label = "Shield", switch = "shield.enabled", items = {
                { type = "toggle", key = "shield.enabled", label = "Show your shield",
                  desc = "Your Power Word: Shield as a curved column of 20 plates that drain as it absorbs. A fresh shield fills them all." },
                { type = "dropdown", key = "shield.side", label = "Position", values = { left = "Left", right = "Right" },
                  desc = "The shield is a column, so left or right.", disabled = off("shield.enabled") },
                { type = "slider", key = "shield.order", label = "Order", min = 1, max = 4, step = 1,
                  desc = "When pieces share a side they stack outward from your character: 1 is closest. Ties go shield, threat, mana, tank.",
                  disabled = off("shield.enabled") },
                { type = "dropdown", key = "shield.colors", label = "Colors",
                  values = { ["white-yellow"] = "White, yellow with Weakened Soul", ["white-orange"] = "White, orange with Weakened Soul",
                      ["yellow-orange"] = "Yellow, orange with Weakened Soul", ["accent-orange"] = "Daylight UI's accent, orange with Weakened Soul" },
                  order = { "white-yellow", "white-orange", "yellow-orange", "accent-orange" },
                  desc = "The second color shows while Weakened Soul keeps you from shielding yourself again.",
                  disabled = off("shield.enabled") },
                { type = "dropdown", key = "shield.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("shield.enabled") },
                { type = "toggle", key = "shield.text", label = "Show the amount left",
                  desc = "The shield's remaining absorb under the column.", disabled = off("shield.enabled") },
                { type = "toggle", key = "shield.ownOnly", label = "Only your own shields",
                  desc = "Shields other priests put on you are left out: the game often hides how strong they started.",
                  disabled = off("shield.enabled") },
                { type = "toggle", key = "shield.plateOwn", label = "Own plate size",
                  desc = "Off: this bar is as thick as the others (Layout > Plate size). On: its own size below.", disabled = off("shield.enabled") },
                { type = "slider", key = "shield.plateSize", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  disabled = function(get) return not get("shield.enabled") or not get("shield.plateOwn") end },
                { type = "slider", key = "shield.length", label = "Length", min = .6, max = 1.4, step = .05, unit = "%",
                  desc = "How long the piece is. Its plates stay the Plate size.", disabled = off("shield.enabled") },
                { type = "slider", key = "shield.nudge", label = "Distance from center", min = -80, max = 80, step = 2, unit = "px",
                  desc = "Closer to your character than the ring, or further out.", disabled = off("shield.enabled") },
            } },
            { label = "Threat", switch = "threat.enabled", items = {
                { type = "toggle", key = "threat.enabled", label = "Show your threat",
                  desc = "How close you are to pulling a mob off the tank, on the mob you're closest to pulling. Full means it comes for you: safe, a warning from 80% (pulsing), then danger at 100% or once a mob is on you." },
                { type = "dropdown", key = "threat.side", label = "Position",
                  values = { left = "Left (column)", right = "Right (column)", above = "Above (arc)", below = "Below (arc)" },
                  order = { "left", "right", "above", "below" }, disabled = off("threat.enabled") },
                { type = "slider", key = "threat.order", label = "Order", min = 1, max = 4, step = 1,
                  desc = "When pieces share a side they stack outward from your character: 1 is closest. Ties go shield, threat, mana, tank.",
                  disabled = off("threat.enabled") },
                { type = "dropdown", key = "threat.palette", label = "Colors",
                  values = { daylight = "Daylight UI's (good, warning, bad)", classic = "Green, orange, red", colorblind = "Colorblind (blue, gold, magenta)" },
                  order = { "daylight", "classic", "colorblind" }, disabled = off("threat.enabled") },
                { type = "slider", key = "threat.warnAt", label = "Warn from", min = 50, max = 95, step = 5, unit = "%",
                  desc = "The column turns to the warning color (and pulses) from this much of the tank's threat. 100% pulls the mob.",
                  disabled = off("threat.enabled") },
                { type = "toggle", key = "threat.pulse", label = "Pulse when close", disabled = off("threat.enabled") },
                { type = "toggle", key = "threat.text", label = "Show the percent", disabled = off("threat.enabled") },
                { type = "dropdown", key = "threat.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, desc = "Threat only shows in a fight, when it has something to show.", disabled = off("threat.enabled") },
                { type = "toggle", key = "threat.hideTank", label = "Hide when I'm the tank",
                  desc = "When your group role is tank, holding threat is the job.", disabled = off("threat.enabled") },
                { type = "toggle", key = "threat.plateOwn", label = "Own plate size",
                  desc = "Off: this bar is as thick as the others (Layout > Plate size). On: its own size below.", disabled = off("threat.enabled") },
                { type = "slider", key = "threat.plateSize", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  disabled = function(get) return not get("threat.enabled") or not get("threat.plateOwn") end },
                { type = "slider", key = "threat.length", label = "Length", min = .6, max = 1.4, step = .05, unit = "%",
                  desc = "How long the piece is. Its plates stay the Plate size.", disabled = off("threat.enabled") },
                { type = "slider", key = "threat.nudge", label = "Distance from center", min = -80, max = 80, step = 2, unit = "px",
                  desc = "Closer to your character than the ring, or further out.", disabled = off("threat.enabled") },
            } },
            { label = "Mana", switch = "mana.enabled", items = {
                { type = "toggle", key = "mana.enabled", label = "Show your mana",
                  desc = "Your mana as a curved bar of plates around your character, with the percent." },
                { type = "dropdown", key = "mana.position", label = "Position",
                  values = { below = "Below (arc)", above = "Above (arc)", left = "Left side (column)", right = "Right side (column)" },
                  order = { "below", "above", "left", "right" },
                  desc = "Pieces on the same side stack outward from your character in their Order.",
                  disabled = off("mana.enabled") },
                { type = "slider", key = "mana.order", label = "Order", min = 1, max = 4, step = 1,
                  desc = "When pieces share a side they stack outward from your character: 1 is closest. Ties go shield, threat, mana, tank.",
                  disabled = off("mana.enabled") },
                { type = "dropdown", key = "mana.color", label = "Color",
                  values = { aura = "Healer Auras' blue", daylight = "Daylight UI's mana color", custom = "One you pick" },
                  order = { "aura", "daylight", "custom" }, disabled = off("mana.enabled") },
                { type = "color", key = "mana.customColor", label = "Your color",
                  disabled = function(get) return not get("mana.enabled") or get("mana.color") ~= "custom" end },
                { type = "dropdown", key = "mana.show", label = "When it shows",
                  values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.text", label = "Show the percent", disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.forecast", label = "How long it lasts",
                  desc = "In a fight, how long your mana lasts at the pace you've spent it over the last 20 seconds, under the percent: lasts ~45s. Red under 20 seconds. The game hides your mana in a fight, so it's worked out from your spells' costs and your regen.",
                  disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.fiveSecond", label = "Five-second rule",
                  desc = "Spending mana stops your spirit regen for five seconds: the plates dim and the seconds left show beside the percent.",
                  disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.lowOOC", label = "Remind me to drink",
                  desc = "Out of a fight with your mana under the level below, the mana bar shows (whatever When it shows says), shading from blue to orange to red as it runs out, with Drink. Works in dungeons too, where the game hides your mana.",
                  disabled = off("mana.enabled") },
                { type = "slider", key = "mana.lowAt", label = "Remind under", min = .2, max = .8, step = .05, unit = "%",
                  disabled = function(get) return not get("mana.enabled") or not get("mana.lowOOC") end },
                { type = "toggle", key = "mana.drinking", label = "Show while drinking",
                  desc = "While you drink, the mana bar shows (out of a fight too, whatever When it shows says), pulsing softly as it refills, with the time until you're full where the game shows your mana.",
                  disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.hideFull", label = "Hide when full out of a fight",
                  disabled = off("mana.enabled") },
                { type = "toggle", key = "mana.plateOwn", label = "Own plate size",
                  desc = "Off: this bar is as thick as the others (Layout > Plate size). On: its own size below.", disabled = off("mana.enabled") },
                { type = "slider", key = "mana.plateSize", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  disabled = function(get) return not get("mana.enabled") or not get("mana.plateOwn") end },
                { type = "slider", key = "mana.length", label = "Length", min = .6, max = 1.4, step = .05, unit = "%",
                  desc = "How long the piece is. Its plates stay the Plate size.", disabled = off("mana.enabled") },
                { type = "slider", key = "mana.nudge", label = "Distance from center", min = -80, max = 80, step = 2, unit = "px",
                  desc = "Closer to your character than the ring, or further out.", disabled = off("mana.enabled") },
            } },
            { label = "Tank", switch = "tank.enabled", items = {
                { type = "toggle", key = "tank.enabled", label = "Show the tank's health",
                  desc = "The group's tank's health as an arc, so you watch it without looking down at the party frames. Green, orange under 50%, red under 25%, with a red flash when it drops fast." },
                { type = "dropdown", key = "tank.who", label = "Tank",
                  values = { auto = "Found for me", focus = "Your focus" }, order = { "auto", "focus" },
                  desc = "Found for me: whoever has the tank role; with no roles set, whoever is holding the mobs in a fight, else a warrior, paladin or druid in the group (and they stay the tank until the group changes); else your focus.",
                  disabled = off("tank.enabled") },
                { type = "dropdown", key = "tank.position", label = "Position",
                  values = { above = "Above (arc)", below = "Below (arc)", left = "Left (column)", right = "Right (column)" },
                  order = { "above", "below", "left", "right" }, disabled = off("tank.enabled") },
                ORDER("tank"),
                { type = "dropdown", key = "tank.show", label = "When it shows", values = SHOW_PIECE, order = SHOW_PIECE_ORDER, disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.stun", label = "Show when the tank is stunned",
                  desc = "When the tank is stunned, feared, asleep or polymorphed, the arc turns violet and pulses, with STUNNED (or what it is) and the seconds left over it: nobody's holding the mobs.",
                  disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.flash", label = "Flash when it drops fast",
                  desc = "A red flash when the tank loses a quarter of their health within a second and a half.", disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.heals", label = "Heals on their way",
                  desc = "Heals being cast on the tank, as plates past their health in Daylight UI's incoming-heal color (Unit Frames > Look > Heals and shields).",
                  disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.hots", label = "HoT healing still to come",
                  desc = "The healing your Renew (and group members' HoTs) still has to do on the tank, past the heals on their way, in the HoT prediction color.",
                  disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.text", label = "Show the percent", disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.name", label = "Show the tank's name", disabled = off("tank.enabled") },
                { type = "toggle", key = "tank.plateOwn", label = "Own plate size",
                  desc = "Off: this bar is as thick as the others (Layout > Plate size). On: its own size below.", disabled = off("tank.enabled") },
                { type = "slider", key = "tank.plateSize", label = "Plate size", min = 8, max = 36, step = 1, unit = "px",
                  disabled = function(get) return not get("tank.enabled") or not get("tank.plateOwn") end },
                { type = "slider", key = "tank.length", label = "Length", min = .6, max = 1.4, step = .05, unit = "%",
                  desc = "How long the piece is. Its plates stay the Plate size.", disabled = off("tank.enabled") },
                { type = "slider", key = "tank.nudge", label = "Distance from center", min = -80, max = 80, step = 2, unit = "px",
                  desc = "Closer to your character than the ring, or further out.", disabled = off("tank.enabled") },
            } },
            { label = "Heal coach", switch = "coach.enabled", items = {
                { type = "toggle", key = "coach.enabled", label = "Coach my heal ranks",
                  desc = "After a fight, when a heal rank you cast overhealed a lot and a cheaper rank you know would still have healed what you needed per cast, it says so. The numbers come from the game's own meter; /dui aura coach shows the whole last fight." },
                { type = "dropdown", key = "coach.show", label = "Where", values = { card = "A card on screen", chat = "In chat" },
                  order = { "card", "chat" }, disabled = off("coach.enabled") },
                { type = "dropdown", key = "coach.where", label = "After fights",
                  values = { instance = "In dungeons and raids", anywhere = "Anywhere" }, order = { "instance", "anywhere" },
                  disabled = off("coach.enabled") },
                { type = "slider", key = "coach.minOver", label = "Speak up from", min = 10, max = 60, step = 5, unit = "%",
                  desc = "How much a rank has to overheal before the coach suggests a cheaper one.", disabled = off("coach.enabled") },
            } },
            { label = "Heal coach window", switch = "coachWidget.enabled", items = {
                { type = "toggle", key = "coachWidget.enabled", label = "Show the heal coach window",
                  desc = "Your heals from the game's meter, one row each: name and rank, casts, and a bar of how much went to overheal. The bars fill live in a fight; the percents and the coach's suggestion come once it's over. Move it with /dui unlock." },
                { type = "dropdown", key = "coachWidget.show", label = "When",
                  values = { after = "Pops up when a fight ends", collapse = "Pops up, then shrinks to its title", always = "Always on screen" },
                  order = { "after", "collapse", "always" },
                  desc = "Pops up when a fight ends: folded, click its title for the details; it goes after 45 seconds (opened, at the next fight). Pops up, then shrinks: the same, but instead of going it shrinks to a slim title with the fight's healing per mana, and stays between fights; click it to see the fight again. Always on screen: the bars fill live in a fight.",
                  disabled = off("coachWidget.enabled") },
                { type = "dropdown", key = "coachWidget.scope", label = "Numbers for",
                  values = { current = "The last fight", overall = "This session" }, order = { "current", "overall" },
                  disabled = off("coachWidget.enabled") },
                { type = "dropdown", key = "coachWidget.where", label = "Where",
                  values = { instance = "In dungeons and raids", anywhere = "Anywhere" }, order = { "instance", "anywhere" },
                  disabled = off("coachWidget.enabled") },
                { type = "slider", key = "coachWidget.rows", label = "Heals listed", min = 3, max = 10, step = 1,
                  disabled = off("coachWidget.enabled") },
            } },
            { label = "Group", items = {
                { type = "toggle", key = "rez.enabled", label = "Rez list after a wipe",
                  desc = "Out of a fight, a small list of your group's dead: who's already being brought back (so two healers don't rez the same player), who has released, and who's waiting. Click a name to target them. Move it with /dui unlock." },
                { type = "dropdown", key = "rez.where", label = "Rez list where",
                  values = { instance = "In dungeons and raids", anywhere = "Anywhere" }, order = { "instance", "anywhere" },
                  disabled = function(get) return not get("rez.enabled") end },
                { type = "toggle", key = "callouts.drinking", label = "Say when I drink",
                  desc = "A line to your party or raid when you sit down to drink. Never solo, never more than once in 20 seconds." },
                { type = "dropdown", key = "callouts.drinkText", label = "What to say",
                  values = { ["Drinking"] = "Drinking", ["Drinking, one moment"] = "Drinking, one moment",
                      ["Drinking, wait for me"] = "Drinking, wait for me" },
                  order = { "Drinking", "Drinking, one moment", "Drinking, wait for me" },
                  disabled = function(get) return not get("callouts.drinking") end },
                { type = "toggle", key = "callouts.lowMana", label = "Say when my mana runs low",
                  desc = "Once a fight, to your party or raid, with your mana left. The game hides your mana in a fight, so it goes by the mana forecast's kept amount." },
                { type = "slider", key = "callouts.lowAt", label = "Low mana at", min = 5, max = 50, step = 5, unit = "%",
                  disabled = function(get) return not get("callouts.lowMana") end },
                { type = "dropdown", key = "callouts.lowText", label = "What to say",
                  values = { ["Low mana"] = "Low mana (18%)", ["OOM soon"] = "OOM soon (18%)", ["Need mana"] = "Need mana (18%)" },
                  order = { "Low mana", "OOM soon", "Need mana" },
                  disabled = function(get) return not get("callouts.lowMana") end },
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
            { label = "Help", items = {
                { type = "text", label = "/dui unlock shows a sample of each piece and moves the whole aura. /dui aura debug prints what the game tells the plugin about your shield, threat and mana, for bug reports." },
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
    elseif word == "debug" then
        P.Say(P.Shield.Debug())
        for _, line in ipairs(P.Threat.Debug()) do P.Say(line) end
        P.Say(P.Mana.Debug())
        P.Say(P.Tank.Debug())
    elseif word == "" or word == "options" or word == "config" then
        pcall(P.API.OpenOptions, P.ID .. ".main")
    else
        P.Say("/dui aura: open the settings. Also: debug (what the game tells the plugin), coach (the last fight's heal ranks), coach debug.")
    end
end, "Healer Auras: settings (options, debug)")
if not okCmd or cmd == false then P.Say("/dui aura is taken by another plugin; use the settings instead.") end
