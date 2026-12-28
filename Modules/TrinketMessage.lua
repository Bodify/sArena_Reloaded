-- Copyright (c) 2026 Bodify. All rights reserved.
-- This file is part of the sArena Reloaded addon.
-- No portion of this file may be copied, modified, redistributed, or used
-- in other projects without explicit prior written permission from the author.

local anchor, container
local lines = {}

local function CreateAnchor()
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(1, 1)
    container = CreateFrame("Frame", nil, anchor)
    container:SetSize(1, 1)
    container:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    container:SetFrameStrata("HIGH")
end

local function CreateLine(index)
    local line = CreateFrame("Frame", nil, container)
    line:SetSize(1, 32)
    line:SetPoint("CENTER", container, "CENTER", 0, -(index - 1) * 32)
    line:Hide()

    line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    line.text:SetPoint("CENTER", line, "CENTER", 16, 0)

    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(26, 26)
    line.icon:SetPoint("RIGHT", line.text, "LEFT", -6, 0)

    line.fade = line:CreateAnimationGroup()
    line.alpha = line.fade:CreateAnimation("Alpha")
    line.alpha:SetFromAlpha(1)
    line.alpha:SetToAlpha(0)
    line.alpha:SetDuration(1)
    line.fade:SetScript("OnFinished", function()
        line:Hide()
    end)

    lines[index] = line
    return line
end

local function GetFreeLine()
    for _, line in ipairs(lines) do
        if not line:IsShown() then
            return line
        end
    end
    return CreateLine(#lines + 1)
end

function sArenaMixin:UpdateTrinketMessage()
    if not anchor then
        CreateAnchor()
    end
    local settings = self.db.profile.trinketMessage
    anchor:ClearAllPoints()
    anchor:SetPoint("CENTER", UIParent, "CENTER", settings.posX, settings.posY)
    container:SetScale(settings.scale)
end

function sArenaMixin:ShowTrinketMessage(name, color, icon)
    self:UpdateTrinketMessage()

    local line = GetFreeLine()
    local fontFile = self.arena1.Name:GetFont()
    self:SetNameFont(line.text, fontFile or self.pFont, 20, self:GetFontFlags("OUTLINE"))
    if color then
        name = C_ColorUtil.WrapTextInColor(name, color)
    end
    line.text:SetText(string.format(self.L["TrinketMessage_Text"], name))
    line.icon:SetTexture(icon)
    if self.db.profile.layoutSettings[self.db.profile.currentLayout].cropIcons then
        line.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        line.icon:SetTexCoord(0, 1, 0, 1)
    end
    line:Show()
    line.fade:Stop()
    line.alpha:SetStartDelay(self.db.profile.trinketMessage.showTime)
    line.fade:Play()
end

function sArenaMixin:HideTrinketMessages()
    for _, line in ipairs(lines) do
        line.fade:Stop()
        line:Hide()
    end
end

function sArenaMixin:PreviewTrinketMessage()
    self:HideTrinketMessages()
    if not self.db.profile.trinketMessage.enabled then return end
    self:ShowTrinketMessage(UnitName("player"), C_ClassColor.GetClassColor(self.playerClass), self.trinketTexture)
end

function sArenaFrameMixin:AnnounceTrinket()
    local profile = self.parent.db.profile
    if not profile.trinketMessage.enabled or self.updateRacialOnTrinketSlot then return end

    local name = UnitName(self.unit)
    local color = self:GetFrameClassColor(self.class or self.tempClass)
    local icon = self.parent.trinketTexture
    if not profile.colorTrinket or profile.colorTrinketKeepTexture then
        icon = self.Trinket.Texture:GetTexture() or icon
    end
    self.parent:ShowTrinketMessage(name, color, icon)
end
