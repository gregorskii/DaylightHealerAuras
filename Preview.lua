local _, P = ...
if P.Plugin.off then return end

-- The live preview at the top of the settings page (Daylight UI's sample strip). Chips at its top
-- right switch what it shows, so each part can be designed without moving the settings window off
-- the real one:
--   * Ring: every piece that's on, laid out, colored and stacked exactly as the settings say,
--     around a stand-in for your character, with sample amounts;
--   * Cleanse: the cleanse squares for a full raid, laid out by the same code as the real ones,
--     at their real size, a few lit with sample debuffs, and the filter bar.
-- It redraws as you change a setting. Clicking a piece jumps to its settings.

local PIECES = {
    { name = "shield", module = "Shield", label = "Shield",
      keys = { "shield.enabled", "shield.side", "shield.order", "shield.colors", "shield.text", "shield.plateOwn", "shield.plateSize", "shield.length", "shield.nudge", "shield.show" } },
    { name = "threat", module = "Threat", label = "Threat",
      keys = { "threat.enabled", "threat.side", "threat.order", "threat.warnAt", "threat.text", "threat.plateOwn", "threat.plateSize", "threat.length", "threat.nudge", "threat.show" } },
    { name = "mana", module = "Mana", label = "Mana",
      keys = { "mana.enabled", "mana.position", "mana.order", "mana.color", "mana.text", "mana.plateOwn", "mana.plateSize", "mana.length", "mana.nudge", "mana.show" } },
    { name = "tank2", module = "Tank2", label = "Second tank",
      keys = { "tank2.enabled", "tank2.position", "tank2.order", "tank2.length", "tank2.nudge" } },
    { name = "tank", module = "Tank", label = "Tank",
      keys = { "tank.enabled", "tank.who", "tank.position", "tank.order", "tank.text", "tank.name", "tank.plateOwn", "tank.plateSize", "tank.length", "tank.nudge", "tank.show" } },
}
local TALLEST = 460   -- the most of the page the preview takes

function P.BuildSample(strip)
    local frame = CreateFrame("Frame", nil, strip)
    local stage = CreateFrame("Frame", nil, frame)
    local center = CreateFrame("Frame", nil, stage)
    center:SetSize(1, 1)
    center:SetPoint("CENTER")
    -- A stand-in for the character the aura goes around.
    local you = stage:CreateTexture(nil, "BACKGROUND")
    you:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    you:SetSize(56, 56)
    you:SetPoint("CENTER", center, "CENTER")
    you:SetVertexColor(1, 1, 1, .1)
    local youText = P.API.Text(stage, "small", "CENTER")
    youText:SetPoint("CENTER", center, "CENTER")
    youText:SetText("You")
    youText:SetAlpha(.55)

    local ctx = { center = center, labels = {} }
    local made = {}
    local function piece(def)
        if made[def.name] then return made[def.name] end
        local holder = CreateFrame("Frame", nil, stage)
        local panel = def.name == "shield" and P.Aegis.NewPanel(holder) or P.Panel.New(holder, "left")
        panel.frame:SetPoint("CENTER")
        P.RegisterLabel(def.name, panel, ctx)
        made[def.name] = { holder = holder, panel = panel }
        return made[def.name]
    end

    -- The cleanse view: 40 squares and the filter bar, drawn (they cast nothing).
    local view = "ring"
    local cbox = CreateFrame("Frame", nil, frame)
    local cgrid = CreateFrame("Frame", nil, cbox)
    local cells = {}
    local SAMPLE_CLASS = { { .78, .61, .43 }, { .96, .55, .73 }, { .67, .83, .45 }, { 1, .96, .41 }, { 1, 1, 1 },
        { 0, .44, .87 }, { .41, .8, .94 }, { .58, .51, .79 }, { 1, .49, .04 } }
    local LIT = { [4] = "Magic", [12] = "Disease", [18] = "Magic", [29] = "Disease", [33] = "Curse", [37] = "Poison" }
    local ICONS = { Magic = "Interface\\Icons\\Spell_Frost_FrostNova", Disease = "Interface\\Icons\\Spell_Shadow_AbominationExplosion",
        Curse = "Interface\\Icons\\Spell_Shadow_CurseOfTounges", Poison = "Interface\\Icons\\Ability_Poisons" }
    local function Cell(n)
        if cells[n] then return cells[n] end
        local c = CreateFrame("Frame", nil, cgrid)
        c.fill = c:CreateTexture(nil, "BACKGROUND")
        c.fill:SetAllPoints()
        c.icon = c:CreateTexture(nil, "ARTWORK")
        c.icon:SetPoint("TOPLEFT", 2, -2)
        c.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        c.icon:SetTexCoord(.08, .92, .08, .92)
        c.edges = {}
        for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local t = c:CreateTexture(nil, "OVERLAY")
            t:SetPoint(e[1], c, e[1])
            t:SetPoint(e[2], c, e[2])
            t.horizontal = e[1]:sub(1, 3) == e[2]:sub(1, 3)
            c.edges[#c.edges + 1] = t
        end
        c.number = P.API.Text(c, "small", "CENTER")
        c.number:SetPoint("CENTER")
        c.number:SetText(tostring(n))
        c.cue = P.API.Text(c, "small", "RIGHT")
        c.cue:SetPoint("BOTTOMRIGHT", -1, 1)
        cells[n] = c
        return c
    end
    local cbar = CreateFrame("Frame", nil, cbox)
    local chips = {}
    for i, label in ipairs({ "All", "Mine", "Tanks", "1", "2", "3", "4", "5", "6", "7", "8" }) do
        local w = i <= 3 and 38 or 16
        local back = cbar:CreateTexture(nil, "BACKGROUND")
        back:SetSize(w, 16)
        back:SetColorTexture(i == 1 and 1 or 0, i == 1 and 1 or 0, i == 1 and 1 or 0, i == 1 and .12 or .35)
        local text = P.API.Text(cbar, "small", "CENTER")
        text:SetPoint("CENTER", back, "CENTER")
        text:SetText(label)
        text:SetTextColor(i == 1 and 1 or .7, i == 1 and .82 or .7, i == 1 and 0 or .7)
        chips[i] = { back = back, w = w }
    end
    local cx = 0
    for _, c in ipairs(chips) do
        c.back:SetPoint("LEFT", cbar, "LEFT", cx, 0)
        cx = cx + c.w + 2
    end
    cbar:SetSize(cx - 2, 16)

    local function DrawCleanse(width, room)
        local s = P.CleanseSettings()
        local _, kinds = P.CleansePlan()
        if not next(kinds) then kinds = { Magic = 1, Curse = 1, Disease = 2, Poison = 2 } end
        local w, h = P.CleanseExtent(s)
        cgrid:SetSize(w, h)
        local items = {}
        for n = 1, 40 do
            local c = Cell(n)
            c:SetSize(s.size, s.size)
            local kind = LIT[n]
            if kind and not kinds[kind] then kind = nil end
            local col = s.classColors and SAMPLE_CLASS[(n - 1) % #SAMPLE_CLASS + 1] or { .25, .27, .29 }
            local kc = kind and P.CleanseKindColor(kind)
            c.fill:SetColorTexture(col[1], col[2], col[3], kind and 0 or s.idleOpacity)
            c.icon:SetShown(kind ~= nil)
            if kind then c.icon:SetTexture(ICONS[kind]) end
            for _, t in ipairs(c.edges) do
                if kind then
                    t:SetColorTexture(kc[1], kc[2], kc[3], 1)
                    if t.horizontal then t:SetHeight(2) else t:SetWidth(2) end
                else
                    t:SetColorTexture(.1, .1, .1, .65)
                    if t.horizontal then t:SetHeight(1) else t:SetWidth(1) end
                end
            end
            c.number:SetShown(not kind and s.size >= 16)
            c.number:SetAlpha(.5)
            c.cue:SetShown(kind ~= nil)
            c.cue:SetText(kind and (kinds[kind] == 2 and "R" or "L") or "")
            items[n] = { frame = c, group = math.ceil(n / 5), has = true }
        end
        P.CleanseLayoutOn(cgrid, { size = s.size, gap = s.gap, per = s.per, groupGap = s.groupGap,
            groupBreak = s.groupBreak or nil, hdir = s.hdir, vdir = s.vdir, rows = s.rows or nil, mode = "all" }, items)
        -- The filter bar on the side the grid starts from, as in the game.
        cbar:ClearAllPoints()
        cgrid:ClearAllPoints()
        local barH = s.filters and 20 or 0
        cbar:SetShown(s.filters)
        local totalW, totalH = math.max(w, s.filters and cbar:GetWidth() or 0), h + barH
        if s.vdir == 1 then
            cbar:SetPoint("TOP", cbox, "TOP", 0, 0)
            cgrid:SetPoint("TOP", cbox, "TOP", 0, -barH)
        else
            cgrid:SetPoint("TOP", cbox, "TOP", 0, 0)
            cbar:SetPoint("TOP", cgrid, "BOTTOM", 0, -4)
        end
        cbox:SetSize(totalW, totalH)
        local scale = 1.5
        if type(width) == "number" and width > 0 then scale = math.min(scale, (width - 20) / totalW) end
        local tallest = (type(room) == "number" and room > 0) and math.min(room, TALLEST) or TALLEST
        scale = math.min(scale, tallest / totalH)
        cbox:SetScale(scale)
        cbox:ClearAllPoints()
        cbox:SetPoint("TOP", frame, "TOP", 0, 0)
        frame:SetSize((type(width) == "number" and width > 0) and width or totalW * scale, totalH * scale)
        return totalH * scale
    end

    local sample = { frame = frame, viewsExclusive = true }
    -- The chips run right to left: Cleanse is drawn first, so they read Ring, Cleanse.
    function sample.Views()
        return { { key = "cleanse", label = "Cleanse", on = view == "cleanse" }, { key = "ring", label = "Ring", on = view == "ring" } }
    end
    function sample.SetView(key, on)
        if on and (key == "ring" or key == "cleanse") then view = key end
    end
    function sample.View() return view end
    -- The box around what's drawn (each piece's holder, and you in the middle), from the center.
    local function Bounds()
        local x0, x1, y0, y1 = -40, 40, -40, 40
        for _, def in ipairs(PIECES) do
            local m = made[def.name]
            if m and m.holder:IsShown() then
                local ok, _, _, _, x, y = pcall(m.holder.GetPoint, m.holder, 1)
                local okS, hw, hh = pcall(m.holder.GetSize, m.holder)
                if ok and okS and type(x) == "number" and type(y) == "number" and type(hw) == "number" and type(hh) == "number" then
                    x0, x1 = math.min(x0, x - hw / 2), math.max(x1, x + hw / 2)
                    y0, y1 = math.min(y0, y - hh / 2), math.max(y1, y + hh / 2)
                end
            end
        end
        return x0, x1, y0, y1
    end

    function sample.Refresh(width, room)
        stage:SetShown(view == "ring")
        cbox:SetShown(view == "cleanse")
        if view == "cleanse" then return DrawCleanse(width, room) end
        local w, h = P.Extent()
        stage:SetSize(w, h)
        for _, def in ipairs(PIECES) do
            local m = piece(def)
            -- The second tank only with one to show (a raid with two, or /dui unlock).
            local on = P.Get(def.name .. ".enabled") ~= false
            if def.name == "tank2" then on = on and P.Get("tank.enabled") ~= false and P.PieceOn("tank2") end
            if on then
                m.holder:Show()
                P[def.module].Fit(m.holder, m.panel, ctx)
                P[def.module].Sample(m.panel)
            else
                m.panel:Clear()
                m.holder:Hide()
            end
        end
        P.ArrangeLabels(ctx)
        P.UpdateLegend(ctx)
        -- Fill the strip with what's drawn, not the room every layout could need: cropped to the
        -- pieces and up to twice their size.
        local x0, x1, y0, y1 = Bounds()
        w, h = (x1 - x0) + 40, (y1 - y0) + 40
        stage:SetSize(w, h)
        center:ClearAllPoints()
        center:SetPoint("CENTER", stage, "CENTER", -(x0 + x1) / 2, -(y0 + y1) / 2)
        local scale = 2
        if type(width) == "number" and width > 0 then scale = math.min(scale, width / w) end
        local tallest = (type(room) == "number" and room > 0) and math.min(room, TALLEST) or TALLEST
        scale = math.min(scale, tallest / h)
        stage:SetScale(scale)
        stage:ClearAllPoints()
        stage:SetPoint("TOP", frame, "TOP", 0, 0)
        frame:SetSize((type(width) == "number" and width > 0) and width or w * scale, h * scale)
        return h * scale
    end
    function sample.Parts()
        if view == "cleanse" then
            local parts = { { region = cgrid, label = "Cleanse squares", keys = { "cleanse.enabled", "cleanse.size",
                "cleanse.perLine", "cleanse.fill", "cleanse.growX", "cleanse.growY", "cleanse.groupBreak", "cleanse.classColors" } } }
            if cbar:IsShown() then parts[2] = { region = cbar, label = "Filter bar", keys = { "cleanse.filters" } } end
            return parts
        end
        local parts = {}
        for _, def in ipairs(PIECES) do
            local m = made[def.name]
            if m and m.holder:IsShown() then
                parts[#parts + 1] = { region = m.holder, label = def.label, keys = def.keys }
            end
        end
        return parts
    end
    return sample
end
