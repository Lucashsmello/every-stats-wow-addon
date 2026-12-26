local _, ESFN = ...

-- Pure-frame Mini Sparkline & Progress Bar renderer (zero external texture dependencies).
local SparklineRenderer = {}
ESFN.SparklineRenderer = SparklineRenderer

function SparklineRenderer.Normalize(values, numBars, out)
    numBars = numBars or 12
    out = out or {}
    if not values or #values == 0 then
        for i = 1, numBars do out[i] = 0 end
        return out
    end

    local total = #values
    local startIdx = math.max(1, total - numBars + 1)
    local count = total - startIdx + 1
    local maxV = 0
    for i = startIdx, total do
        local v = tonumber(values[i]) or 0
        if v > maxV then maxV = v end
    end

    local pad = numBars - count
    for i = 1, pad do out[i] = 0 end
    for i = 1, count do
        local v = tonumber(values[startIdx + i - 1]) or 0
        if v < 0 then v = 0 end
        out[pad + i] = (maxV > 0) and (v / maxV) or 0
    end
    return out
end

function SparklineRenderer.AttachSparkline(parentBtn, numBars)
    if parentBtn.sparkFrame then return parentBtn.sparkFrame end
    numBars = numBars or 12
    local sf = CreateFrame("Frame", nil, parentBtn)
    sf:SetSize(numBars * 3 + 2, 12)
    sf.bars = {}
    for i = 1, numBars do
        local tex = sf:CreateTexture(nil, "OVERLAY")
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetWidth(2)
        tex:SetHeight(2)
        tex:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", (i - 1) * 3 + 1, 0)
        tex:SetVertexColor(0.2, 0.85, 1.0, 0.85)
        sf.bars[i] = tex
    end
    sf:SetPoint("LEFT", parentBtn.fs, "RIGHT", 4, 0)
    sf:Hide()
    parentBtn.sparkFrame = sf
    return sf
end

local _normBuf = {}

function SparklineRenderer.UpdateSparkline(parentBtn, values, r, g, b)
    if not values then
        if parentBtn.sparkFrame and parentBtn._sparkShown then
            parentBtn._sparkShown = false
            parentBtn.sparkFrame:Hide()
        end
        return 0
    end
    local sf = SparklineRenderer.AttachSparkline(parentBtn, 12)
    local norm = SparklineRenderer.Normalize(values, 12, _normBuf)
    local cr, cg, cb = r or 0.2, g or 0.85, b or 1.0
    local heights = sf._heights
    if not heights then heights = {}; sf._heights = heights end
    local alphas = sf._alphas
    if not alphas then alphas = {}; sf._alphas = alphas end
    local colorChanged = (sf._lastR ~= cr or sf._lastG ~= cg or sf._lastB ~= cb)
    sf._lastR, sf._lastG, sf._lastB = cr, cg, cb
    for i = 1, #sf.bars do
        local nv = norm[i]
        local h = math.max(2, math.floor(nv * 11 + 0.5))
        local a = nv > 0 and 0.9 or 0.25
        if heights[i] ~= h then
            heights[i] = h
            sf.bars[i]:SetHeight(h)
        end
        if colorChanged or alphas[i] ~= a then
            alphas[i] = a
            sf.bars[i]:SetVertexColor(cr, cg, cb, a)
        end
    end
    if not parentBtn._sparkShown then
        parentBtn._sparkShown = true
        sf:Show()
    end
    return sf:GetWidth() + 4
end

function SparklineRenderer.UpdateBar(parentBtn, ratio, r, g, b)
    if ratio == nil then
        if parentBtn._barShown then
            parentBtn._barShown = false
            if parentBtn.barBg then parentBtn.barBg:Hide() end
            if parentBtn.barFill then parentBtn.barFill:Hide() end
        end
        return
    end
    if not parentBtn.barBg then
        local bg = parentBtn:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        bg:SetHeight(2)
        bg:SetPoint("BOTTOMLEFT", parentBtn, "BOTTOMLEFT", 0, -1)
        bg:SetPoint("BOTTOMRIGHT", parentBtn, "BOTTOMRIGHT", 0, -1)
        bg:SetVertexColor(0.15, 0.15, 0.2, 0.8)
        parentBtn.barBg = bg

        local fill = parentBtn:CreateTexture(nil, "ARTWORK")
        fill:SetTexture("Interface\\Buttons\\WHITE8X8")
        fill:SetHeight(2)
        fill:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
        parentBtn.barFill = fill
    end
    local clamped = math.max(0, math.min(1, ratio))
    if not parentBtn._barShown then
        parentBtn._barShown = true
        parentBtn.barBg:Show()
    end
    if clamped <= 0 then
        if parentBtn._barFillShown then
            parentBtn._barFillShown = false
            parentBtn.barFill:Hide()
        end
        return
    end
    local w = math.max(1, (parentBtn:GetWidth() or 40) * clamped)
    local cr, cg, cb = r or 0.2, g or 0.85, b or 1.0
    if parentBtn._barW ~= w then
        parentBtn._barW = w
        parentBtn.barFill:SetWidth(w)
    end
    if parentBtn._barR ~= cr or parentBtn._barG ~= cg or parentBtn._barB ~= cb then
        parentBtn._barR, parentBtn._barG, parentBtn._barB = cr, cg, cb
        parentBtn.barFill:SetVertexColor(cr, cg, cb, 0.95)
    end
    if not parentBtn._barFillShown then
        parentBtn._barFillShown = true
        parentBtn.barFill:Show()
    end
end
