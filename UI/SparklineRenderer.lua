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
        if parentBtn.sparkFrame then parentBtn.sparkFrame:Hide() end
        return 0
    end
    local sf = SparklineRenderer.AttachSparkline(parentBtn, 12)
    local norm = SparklineRenderer.Normalize(values, 12, _normBuf)
    for i = 1, #sf.bars do
        local h = math.max(2, math.floor(norm[i] * 11 + 0.5))
        sf.bars[i]:SetHeight(h)
        sf.bars[i]:SetVertexColor(r or 0.2, g or 0.85, b or 1.0, norm[i] > 0 and 0.9 or 0.25)
    end
    sf:Show()
    return sf:GetWidth() + 4
end

function SparklineRenderer.UpdateBar(parentBtn, ratio, r, g, b)
    if ratio == nil then
        if parentBtn.barBg then parentBtn.barBg:Hide() end
        if parentBtn.barFill then parentBtn.barFill:Hide() end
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
    parentBtn.barBg:Show()
    if clamped <= 0 then
        parentBtn.barFill:Hide()
        return
    end
    local w = math.max(1, (parentBtn:GetWidth() or 40) * clamped)
    parentBtn.barFill:SetWidth(w)
    parentBtn.barFill:SetVertexColor(r or 0.2, g or 0.85, b or 1.0, 0.95)
    parentBtn.barFill:Show()
end
