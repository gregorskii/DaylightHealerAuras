local _, P = ...
if P.Plugin.off then return end

-- The live preview at the top of the settings page (Daylight UI's sample strip): every piece
-- that's on, laid out, colored and stacked exactly as the settings say, around a stand-in for your
-- character, with sample amounts. It redraws as you change a setting, so the aura can be designed
-- out of a fight. Clicking a piece jumps to its settings.

local PIECES = {
    { name = "shield", module = "Shield", label = "Shield",
      keys = { "shield.enabled", "shield.side", "shield.order", "shield.colors", "shield.text", "shield.plateOwn", "shield.plateSize", "shield.length", "shield.nudge", "shield.show" } },
    { name = "threat", module = "Threat", label = "Threat",
      keys = { "threat.enabled", "threat.side", "threat.order", "threat.palette", "threat.warnAt", "threat.text", "threat.plateOwn", "threat.plateSize", "threat.length", "threat.nudge", "threat.show" } },
    { name = "mana", module = "Mana", label = "Mana",
      keys = { "mana.enabled", "mana.position", "mana.order", "mana.color", "mana.text", "mana.plateOwn", "mana.plateSize", "mana.length", "mana.nudge", "mana.show" } },
    { name = "tank", module = "Tank", label = "Tank",
      keys = { "tank.enabled", "tank.who", "tank.position", "tank.order", "tank.text", "tank.name", "tank.plateOwn", "tank.plateSize", "tank.length", "tank.nudge", "tank.show" } },
}
local TALLEST = 300   -- the most of the page the preview takes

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

    local sample = { frame = frame }
    function sample.Refresh(width, room)
        local w, h = P.Extent()
        stage:SetSize(w, h)
        for _, def in ipairs(PIECES) do
            local m = piece(def)
            if P.Get(def.name .. ".enabled") ~= false then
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
        local scale = 1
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
