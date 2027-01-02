local _, P = ...
if P.Plugin.off then return end

-- The run's summary: when you leave a dungeon or raid after a few fights you healed, a window of
-- the whole run, drawn like the heal coach:
--   * healing per mana for the run, big, and a bar per fight so the dips show;
--   * your heals across the run: what landed, the overheal past it, per mana and casts;
--   * the healing mix and where your mana went, as stacked bars;
--   * casting and regen across the run, as meters; pushbacks, stopped heals, cleanses and the
--     tank's lowest point;
--   * your habits: the tips that came up most, with how many fights each came up in.
-- /dui aura run shows the last one again. Each fight joins as the coach reads it (CoachWidget.lua);
-- the run starts when you enter an instance and ends when you leave it.
--
-- Kept like Details keeps its fights: in the game's saved variables (DaylightHealerAurasRunDB, per
-- character), written on every reload or logout and read back on load. So a run survives reloads,
-- disconnects and restarts: coming back into the same dungeon within RESUME seconds carries on.
-- Times are the clock's (time()), not the game's uptime, so they hold across restarts.

P.defaults.runSummary = { enabled = true }

local api = P.API.For(P.ID)
local MIN_FIGHTS = 2
local ROWS = 6

local RESUME = 30 * 60   -- back in the same instance within this: the same run

-- The saved table: run (under way) and last (the last one finished). The game fills the global
-- after this file runs, so it's always read through DB().
local function DB()
    if type(DaylightHealerAurasRunDB) ~= "table" then DaylightHealerAurasRunDB = {} end
    return DaylightHealerAurasRunDB
end
local function Now() return (type(time) == "function" and time()) or math.floor(GetTime()) end
local frame, anchor, title, sub, big, bigUnit, spark, mixBar, manaStack, castMeter, regenMeter, line, habitText
local rows = {}

local function InstanceName()
    if type(GetInstanceInfo) ~= "function" then return nil end
    local ok, name = pcall(GetInstanceInfo)
    if ok and type(name) == "string" and not P.IsSecret(name) then return name end
end

local function NewRun(name)
    return { name = name or "this run", start = Now(), seen = Now(), fights = {}, spells = {},
        mix = { 0, 0, 0, 0 }, mana = {}, landed = 0, manaSpent = 0, duration = 0, casting = 0, regen = 0,
        pushed = 0, stopped = 0, cleanses = 0, cleanseTimes = {}, habits = {}, overKnown = false }
end

-- A fight the coach read (P.CoachFightReport): added to the run under way.
function P.RunRecordFight(report)
    local run = DB().run
    if not (report and run) then return end
    run.seen = Now()
    local fights = run.fights
    -- The fight itself too, slimmed to plain numbers, so the coach can step back through the run.
    local slim = { list = {}, mix = {}, mana = {}, lessons = {}, cleanseTimes = {}, overUnknown = report.overUnknown,
        duration = report.duration, casting = report.casting, regen = report.regen, pushed = report.pushed,
        stopped = report.stopped, cleanses = report.cleanses, tankLow = report.tankLow,
        taken = report.taken, absorbed = report.absorbed, group = report.group }
    for _, e in ipairs(report.list) do
        slim.list[#slim.list + 1] = { id = e.id, name = e.name, icon = e.icon, total = e.total, over = e.over, casts = e.casts }
    end
    for i, part in ipairs(report.mix or {}) do slim.mix[i] = part[2] or 0 end
    for k, v in pairs(report.mana or {}) do slim.mana[k] = v end
    for i, l in ipairs(report.lessons or {}) do if i <= 4 then slim.lessons[i] = l end end
    for _, t in ipairs(report.cleanseTimes or {}) do slim.cleanseTimes[#slim.cleanseTimes + 1] = t end
    fights[#fights + 1] = { ratio = report.ratio, duration = report.duration, report = slim }
    for _, e in ipairs(report.list) do
        local key = e.id or e.name
        if key then
            local s = run.spells[key]
            if not s then
                s = { name = e.name or "?", icon = e.icon, total = 0, over = 0, casts = 0, id = e.id }
                run.spells[key] = s
            end
            s.total, s.over, s.casts = s.total + e.total, s.over + e.over, s.casts + (e.casts or 0)
        end
    end
    if not report.overUnknown then run.overKnown = true end
    for i, part in ipairs(report.mix or {}) do run.mix[i] = run.mix[i] + (part[2] or 0) end
    for k, v in pairs(report.mana or {}) do run.mana[k] = (run.mana[k] or 0) + v end
    local spentHere = P.HealingMana(report.mana)   -- per mana counts the mana spent healing, as a fight's does
    local landedHere = 0
    for _, part in ipairs(report.mix or {}) do landedHere = landedHere + (part[2] or 0) end
    run.landed, run.manaSpent = run.landed + landedHere, run.manaSpent + spentHere
    run.duration = run.duration + (report.duration or 0)
    run.casting, run.regen = run.casting + (report.casting or 0), run.regen + (report.regen or 0)
    run.pushed, run.stopped = run.pushed + (report.pushed or 0), run.stopped + (report.stopped or 0)
    run.cleanses = run.cleanses + (report.cleanses or 0)
    for _, t in ipairs(report.cleanseTimes or {}) do run.cleanseTimes[#run.cleanseTimes + 1] = t end
    if report.tankLow and (not run.tankLow or report.tankLow < run.tankLow) then run.tankLow = report.tankLow end
    -- The fight's top two tips count toward the run's habits (the same tip, by its wording without
    -- the numbers, counts once a fight).
    -- Counted by the tip's kind (the coach gives each one), so the same habit counts once however
    -- its numbers or spells differ; rank tips by the two ranks they compare.
    local seen = {}
    local kinds = report.lessons and report.lessons.kinds or {}
    for i, l in ipairs(report.lessons or {}) do
        if i > 2 then break end
        local key = kinds[i] or P.CoachParts.LessonKey(l)
        if key and not seen[key] and l:sub(1, #P.NICE) ~= P.NICE then
            seen[key] = true
            local h = run.habits[key] or { n = 0 }
            h.n, h.text, h.kind = h.n + 1, (l:gsub("^Again: ", "")), key
            run.habits[key] = h
        end
    end
end

local function Pct(a, b) return b > 0 and math.floor(100 * a / b + .5) or 0 end

-- A habit in the run's words: how many fights, and what to do, without one fight's numbers.
local HABITS = {
    below = "Below your usual per mana for their length in %d fights. Tap those fights' bars to see where the mana went.",
    pushback = "Pushed back on many heals in %d fights. Heal from out of melee and away from cleaves; a shield on yourself stops pushback.",
    stopped = "Many heals stopped in %d fights. If mobs interrupted you, heal from out of their reach.",
    tank = "The tank dropped below 25%% in %d fights. Start heals earlier, and keep a shield or Renew on them before big hits.",
    tankhigh = "The tank stayed high while you overhealed in %d fights. Smaller ranks would have done.",
    regen = "Overhealed with little regen in %d fights. Pause a few seconds when everyone's topped off.",
    hot = "A HoT overhealed a lot in %d fights. Save it for someone taking steady damage, like the tank.",
    hotcost = "A HoT healed little for its mana in %d fights. Save it for someone taking steady damage, like the tank; top others up with a small direct heal.",
}
-- A run's habits, merged by kind and most frequent first. Habits saved before tips had kinds get
-- theirs from their wording, so the same tip with different numbers still counts once.
local GUESS = { { "below your usual", "below" }, { "pushed back", "pushback" }, { "pushed your casts back", "pushback" },
    { "stopped before finishing", "stopped" }, { "tank dropped", "tank" }, { "tank never went below", "tankhigh" },
    { "regen ran only", "regen" }, { "overhealed %d+%%%. A HoT", "hot" },
    { "pays off on someone taking steady damage, like the tank; for a top%-up", "hotcost" } }
function P.RunHabits(r)
    local merged, order = {}, {}
    for _, h in pairs(r.habits or {}) do
        local kind = h.kind
        if not kind or not HABITS[kind] then
            local text = (h.text or ""):lower()
            for _, g in ipairs(GUESS) do
                if text:find(g[1]) then kind = g[2]; break end
            end
        end
        kind = kind or h.text
        local m = merged[kind]
        if not m then
            m = { n = 0, kind = kind, text = h.text }
            merged[kind] = m
            order[#order + 1] = m
        end
        m.n = m.n + h.n
    end
    table.sort(order, function(a, b) return a.n > b.n end)
    return order
end

function P.HabitLine(h)
    local fmt = h.kind and HABITS[h.kind]
    if fmt then return fmt:format(h.n) end
    local fights = h.n == 1 and "1 fight" or (h.n .. " fights")
    return ("In %s: %s"):format(fights, h.text or "")
end

local function Build()
    if frame then return end
    local C = P.CoachParts
    anchor = CreateFrame("Frame", "DaylightHealerAuraRunAnchor", UIParent)
    anchor:SetSize(C.WIDE, 28)
    frame = CreateFrame("Frame", "DaylightHealerAuraRunSummary", UIParent)
    frame:SetSize(C.WIDE, 200)
    frame:SetPoint("TOP", anchor, "TOP", 0, 0)
    frame:SetFrameStrata("MEDIUM")
    pcall(P.API.Skin, frame, { window = true })
    title = P.API.Text(frame, "head", "LEFT")
    title:SetPoint("TOPLEFT", 8, -6)
    sub = P.API.Text(frame, "small", "RIGHT")
    sub:SetPoint("TOPRIGHT", -28, -8)
    sub:SetTextColor(.6, .6, .65)
    local close = CreateFrame("Button", "DaylightHealerAuraRunClose", frame)
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -3)
    close.label = P.API.Text(close, "head", "CENTER")
    close.label:SetPoint("CENTER", 0, 1)
    close.label:SetText("×")
    close.label:SetTextColor(.6, .6, .65)
    close:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1) end)
    close:SetScript("OnLeave", function(self) self.label:SetTextColor(.6, .6, .65) end)
    close:SetScript("OnClick", function() frame:Hide() end)
    big = P.API.Text(frame, "title", "LEFT")
    bigUnit = P.API.Text(frame, "small", "LEFT")
    bigUnit:SetTextColor(.6, .6, .65)
    spark = CreateFrame("Frame", nil, frame)
    spark:SetSize(200, 24)
    spark.bars = {}
    for i = 1, 40 do
        local t = spark:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        spark.bars[i] = t
    end
    spark.text = P.API.Text(frame, "small", "LEFT")
    spark.text:SetTextColor(.6, .6, .65)
    mixBar = C.StackBar(frame)
    manaStack = C.StackBar(frame)
    castMeter = C.Meter(frame, "Casting", { .55, .75, 1 })
    regenMeter = C.Meter(frame, "Regen", { .4, .6, 1 })
    line = P.API.Text(frame, "small", "LEFT")
    line:SetTextColor(.8, .8, .85)
    habitText = P.API.Text(frame, "small", "LEFT")
    habitText:SetWordWrap(true)
    habitText:SetTextColor(.9, .88, .75)
    pcall(api.RegisterMover, anchor, "runSummary", "Healer Auras: Run summary", { "TOP", UIParent, "TOP", 0, -160 },
        { page = P.ID .. ".main", setting = "runSummary.enabled" })
    frame:Hide()
end

local function Row(i)
    if rows[i] then return rows[i] end
    local C = P.CoachParts
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(C.WIDE - 16, C.ROW_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 0, 0)
    row.name = P.API.Text(row, "small", "LEFT")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.name:SetWidth(104)
    row.name:SetWordWrap(false)
    row.track = row:CreateTexture(nil, "BACKGROUND")
    row.track:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.track:SetVertexColor(1, 1, 1, .06)
    row.track:SetPoint("LEFT", row, "LEFT", 130, 0)
    row.track:SetSize(C.WIDE - 16 - 130 - 74, 10)
    row.over = row:CreateTexture(nil, "ARTWORK")
    row.over:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.over:SetPoint("LEFT", row.track, "LEFT", 0, 0)
    row.over:SetHeight(10)
    row.over:SetVertexColor(C.OVER[1], C.OVER[2], C.OVER[3], .55)
    row.landed = row:CreateTexture(nil, "OVERLAY")
    row.landed:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.landed:SetPoint("LEFT", row.track, "LEFT", 0, 0)
    row.landed:SetHeight(10)
    row.landed:SetVertexColor(C.GREEN[1], C.GREEN[2], C.GREEN[3], .9)
    row.amount = P.API.Text(row, "small", "LEFT")
    row.amount:SetPoint("LEFT", row.track, "LEFT", 3, 0)
    row.hpm = P.API.Text(row, "small", "RIGHT")
    row.hpm:SetPoint("RIGHT", row, "RIGHT", -34, 0)
    row.hpm:SetWidth(36)
    row.hpm:SetTextColor(.6, .9, .7)
    row.casts = P.API.Text(row, "small", "RIGHT")
    row.casts:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.casts:SetWidth(30)
    row.casts:SetTextColor(.55, .55, .6)
    rows[i] = row
    return row
end

-- Draw a finished run. Returns false when there's too little to show.
function P.RunSummaryShow(r)
    r = r or DB().last
    if not r or #r.fights < 1 then return false end
    Build()
    local C = P.CoachParts
    local width = C.WIDE
    local minutes = math.max(1, math.floor(((r.ended or Now()) - r.start) / 60 + .5))
    title:SetText("Run summary")
    sub:SetText(("%s  ·  %d min  ·  %d fights"):format(r.name, minutes, #r.fights))
    local top = 28
    -- Healing per mana for the run, and a bar per fight.
    local ratio = r.manaSpent > 0 and r.landed > 0 and r.landed / r.manaSpent or nil
    big:SetShown(ratio ~= nil); bigUnit:SetShown(ratio ~= nil)
    spark:Hide(); spark.text:Hide()
    if ratio then
        big:ClearAllPoints()
        big:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        big:SetText(("%.1f"):format(ratio))
        bigUnit:ClearAllPoints()
        bigUnit:SetPoint("BOTTOMLEFT", big, "BOTTOMRIGHT", 4, 2)
        bigUnit:SetText("per mana")
        local vals, hi = {}, 0
        for _, f in ipairs(r.fights) do
            if f.ratio then vals[#vals + 1] = f.ratio; hi = math.max(hi, f.ratio) end
        end
        if #vals >= 2 and hi > 0 then
            local n = math.min(#vals, 40)
            local bw = math.max(2, math.floor((200 - (n - 1)) / n))
            for i = 1, 40 do spark.bars[i]:Hide() end
            for i = 1, n do
                local v = vals[#vals - n + i]
                local t = spark.bars[i]
                t:ClearAllPoints()
                t:SetPoint("BOTTOMLEFT", spark, "BOTTOMLEFT", (i - 1) * (bw + 1), 0)
                t:SetSize(bw, math.max(2, 24 * v / hi))
                local c = v >= ratio and C.GREEN or (v >= ratio * .75 and { 1, .82, 0 } or { 1, .45, .35 })
                t:SetVertexColor(c[1], c[2], c[3], .8)
                t:Show()
            end
            spark:ClearAllPoints()
            spark:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -60, -top - 2)
            spark:Show()
            spark.text:ClearAllPoints()
            spark.text:SetPoint("LEFT", spark, "RIGHT", 6, 0)
            spark.text:SetText("by fight")
            spark.text:Show()
        end
        top = top + 30
    end
    -- The heals across the run.
    local list = {}
    for _, s in pairs(r.spells) do list[#list + 1] = s end
    table.sort(list, function(a, b) return a.total > b.total end)
    local biggest = list[1] and list[1].total or 0
    local shown = 0
    for i, s in ipairs(list) do
        if i > ROWS or biggest <= 0 then break end
        shown = i
        local row = Row(i)
        row.icon:SetTexture(s.icon or 134400)
        row.name:SetText(s.name)
        local tw = C.WIDE - 16 - 130 - 74
        local landed = r.overKnown and (s.total - s.over) or s.total
        row.landed:SetWidth(math.max(1, tw * landed / biggest))
        row.over:SetWidth(math.max(1, tw * s.total / biggest))
        row.over:SetShown(r.overKnown and s.over > 0)
        -- Where it reads: inside a long bar's end in dark text, past a short one's in light text.
        row.amount:SetText(P.Short(landed))
        row.amount:ClearAllPoints()
        local fill = tw * landed / biggest
        local textW = row.amount.GetStringWidth and row.amount:GetStringWidth()
        textW = type(textW) == "number" and textW or 40
        local dark = fill >= textW + 8
        P.BarText(row.amount, dark)
        if dark then
            row.amount:SetPoint("RIGHT", row.track, "LEFT", fill - 4, 0)
        else
            row.amount:SetPoint("LEFT", row.track, "LEFT", fill + 4, 0)
        end
        local cost = s.id and P.ManaCost and P.ManaCost(s.id) or 0
        row.hpm:SetText((s.casts > 0 and cost > 0) and ("%.1f"):format(landed / (s.casts * cost)) or "")
        row.casts:SetText(s.casts > 0 and (s.casts .. "x") or "")
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top - (i - 1) * C.ROW_H)
        row:Show()
    end
    for i = shown + 1, #rows do rows[i]:Hide() end
    if shown > 0 then top = top + shown * C.ROW_H + 6 end
    -- The mix and the mana.
    local MC = C.MIX_COLORS
    local mixParts = { { "direct", r.mix[1], MC.direct }, { "HoTs", r.mix[2], MC.hots }, { "group", r.mix[3], MC.group },
        { "shields", r.mix[4], MC.shields } }
    mixBar:ClearAllPoints()
    mixBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    top = top + mixBar.Paint("Healing", mixParts, width - 16, true)
    local manaParts = {}
    for _, k in ipairs(C.KINDS) do
        if (r.mana[k.key] or 0) > 0 then manaParts[#manaParts + 1] = { k.label, r.mana[k.key], k.color } end
    end
    table.sort(manaParts, function(a, b) return a[2] > b[2] end)
    manaStack:ClearAllPoints()
    manaStack:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
    top = top + manaStack.Paint("Mana", manaParts, width - 16, true)
    -- How it went.
    castMeter:Hide(); regenMeter:Hide()
    if r.duration >= 1 then
        castMeter:ClearAllPoints()
        castMeter:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        castMeter.Paint(r.casting / r.duration, ("%d%%"):format(Pct(r.casting, r.duration)))
        regenMeter:ClearAllPoints()
        regenMeter:SetPoint("TOPLEFT", frame, "TOPLEFT", 8 + 192, -top)
        regenMeter.Paint(r.regen / r.duration, ("%d%%"):format(Pct(r.regen, r.duration)))
        top = top + 18
    end
    local bits = {}
    if r.pushed > 0 then bits[#bits + 1] = ("pushed back %d"):format(r.pushed) end
    if r.stopped > 0 then bits[#bits + 1] = ("stopped %d"):format(r.stopped) end
    if r.cleanses > 0 then
        local avg
        if #r.cleanseTimes > 0 then
            local sum = 0
            for _, t in ipairs(r.cleanseTimes) do sum = sum + t end
            avg = sum / #r.cleanseTimes
        end
        bits[#bits + 1] = avg and ("cleanses %d · %.1f s"):format(r.cleanses, avg) or ("cleanses %d"):format(r.cleanses)
    end
    if r.tankLow then bits[#bits + 1] = ("tank lowest %d%%"):format(math.floor(r.tankLow + .5)) end
    line:SetShown(#bits > 0)
    if #bits > 0 then
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top)
        line:SetText(table.concat(bits, "  ·  "))
        top = top + 16
    end
    -- Habits: the tips that came up most.
    local habits = P.RunHabits(r)
    local lines = {}
    for i, h in ipairs(habits) do
        if i > 3 then break end
        lines[#lines + 1] = P.HabitLine(h)
    end
    habitText:SetShown(#lines > 0)
    local hh = 0
    if #lines > 0 then
        habitText:ClearAllPoints()
        habitText:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -top - 4)
        habitText:SetWidth(width - 16)
        habitText:SetText("Habits\n" .. table.concat(lines, "\n"))
        local h = habitText.GetStringHeight and habitText:GetStringHeight()
        hh = (type(h) == "number" and h > 0) and h + 8 or 16 * (#lines + 1)
    end
    frame:SetHeight(top + 10 + hh)
    frame:Show()
    return true
end

-- In and out of instances: a run starts going in (or carries on, back in the same one soon
-- after a reload or a disconnect), and its summary shows coming out.
local function Where()
    local db = DB()
    local inside = P.InInstance()
    local name = inside and InstanceName() or nil
    local run = db.run
    if inside then
        local fresh = run and (not name or run.name == name) and Now() - (run.seen or run.start or 0) < RESUME
        if not fresh then db.run = NewRun(name) else run.seen = Now() end
        return
    end
    if run then
        run.ended = Now()
        if #run.fights >= MIN_FIGHTS then
            db.last = run
            if P.Get("runSummary.enabled") ~= false then pcall(P.RunSummaryShow, run) end
        end
        db.run = nil
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do pcall(events.RegisterEvent, events, e) end
events:SetScript("OnEvent", function() pcall(Where) end)

-- The run so far, for the coach window's Dungeon (or Raid) tab: its heals as the coach's rows, and
-- the rest in the shape the coach draws from (its sample's fields), the habits as its tips.
local function ManaParts(mana)
    local parts = {}
    for _, k in ipairs(P.CoachParts.KINDS) do
        if (mana[k.key] or 0) > 0 then parts[#parts + 1] = { k.label, mana[k.key], k.color } end
    end
    table.sort(parts, function(a, b) return a[2] > b[2] end)
    return parts
end
local function MixParts(mix)
    local MC = P.CoachParts.MIX_COLORS
    return { { "direct", mix[1] or 0, MC.direct }, { "HoTs", mix[2] or 0, MC.hots }, { "group", mix[3] or 0, MC.group },
        { "shields", mix[4] or 0, MC.shields } }
end
local function Avg(times)
    if #times == 0 then return nil end
    local sum = 0
    for _, t in ipairs(times) do sum = sum + t end
    return sum / #times
end

-- The run so far, for the coach window's Dungeon (or Raid) tab, in the shape the coach draws from
-- (its rows, and its sample's fields). pick: 0 (or nil) for the whole run, else one fight of it,
-- shown as it was when it ended, its bar lit in the run's graph.
function P.RunAsCoach(pick)
    local r = DB().run
    if not (r and #r.fights > 0 and P.InInstance()) then return nil end
    pick = (pick and pick >= 1 and pick <= #r.fights) and pick or 0
    -- The graph's bars, and which fight each one is (for tapping one).
    local history, fightOf, highlight = {}, {}, nil
    for i, f in ipairs(r.fights) do
        if f.ratio then
            history[#history + 1] = f.ratio
            fightOf[#history] = f.report and i or nil   -- fights saved before they kept their numbers can't open
            if i == pick then highlight = #history end
        end
    end
    local okI, _, kind = pcall(IsInInstance)
    local list = {}
    local f = pick > 0 and r.fights[pick]
    local src = f and f.report
    if pick > 0 and not src then pick = 0 end   -- a fight saved before fights kept their numbers
    if pick > 0 then
        for _, e in ipairs(src.list) do
            list[#list + 1] = { id = e.id, name = e.name, icon = e.icon, total = e.total, over = e.over, casts = e.casts }
        end
        list.overUnknown = src.overUnknown
        list.sample = { ratio = f.ratio, history = history, byFight = true, highlight = highlight, fightOf = fightOf,
            mixParts = MixParts(src.mix), manaParts = ManaParts(src.mana),
            stats = { fight = src.duration or 0, casting = src.casting or 0, regen = src.regen or 0,
                pushed = src.pushed or 0, stopped = src.stopped or 0 },
            tankLow = src.tankLow, cleanses = (src.cleanses or 0) > 0 and src.cleanses or nil, cleanseAvg = Avg(src.cleanseTimes or {}) }
        list.lessons = {}
        for i, l in ipairs(src.lessons or {}) do list.lessons[i] = l end
    else
        for _, s in pairs(r.spells) do
            list[#list + 1] = { id = s.id, name = s.name, icon = s.icon, total = s.total, over = s.over, casts = s.casts }
        end
        list.overUnknown = not r.overKnown
        list.sample = {
            ratio = (r.manaSpent > 0 and r.landed > 0) and r.landed / r.manaSpent or nil, history = history, byFight = true,
            fightOf = fightOf,
            mixParts = MixParts(r.mix), manaParts = ManaParts(r.mana),
            stats = { fight = r.duration, casting = r.casting, regen = r.regen, pushed = r.pushed, stopped = r.stopped },
            tankLow = r.tankLow, cleanses = r.cleanses > 0 and r.cleanses or nil, cleanseAvg = Avg(r.cleanseTimes),
        }
        list.lessons = {}
        for _, h in ipairs(P.RunHabits(r)) do list.lessons[#list.lessons + 1] = P.HabitLine(h) end
    end
    table.sort(list, function(a, b) return a.total > b.total end)
    list.kind = (okI and kind == "raid") and "Raid" or "Dungeon"
    list.count, list.pick = #r.fights, pick
    return list
end

-- For /dui aura run and the tests.
function P.RunSummaryCommand()
    local db = DB()
    if not P.RunSummaryShow(db.last or (db.run and #db.run.fights > 0 and db.run)) then
        P.Say("no run to sum up yet: it shows when you leave a dungeon or raid after a few fights you healed.")
    end
end
function P.RunState() local db = DB(); return db.run, db.last end
function P.RunSummaryLines()
    return { sub = sub and sub._text, big = big and big._shown and big._text, line = line and line._text,
        habits = habitText and habitText._text, shown = frame and frame._shown }
end
