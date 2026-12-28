-- Copyright (c) 2026 Bodify. All rights reserved.
-- This file is part of the sArena Reloaded addon.
-- No portion of this file may be copied, modified, redistributed, or used
-- in other projects without explicit prior written permission from the author.

local interruptList = sArenaMixin.interruptList
local isMidnight = sArenaMixin.isMidnight

function sArenaMixin.IsSpellKnownAnyBook(spellID)
    if isMidnight then
        return C_SpellBook.IsSpellInSpellBook(spellID, Enum.SpellBookSpellBank.Player, true)
            or (UnitExists("pet") and C_SpellBook.IsSpellInSpellBook(spellID, Enum.SpellBookSpellBank.Pet, true))
            or C_SpellBook.IsSpellKnown(spellID, Enum.SpellBookSpellBank.Player)
    end
    return IsSpellKnownOrOverridesKnown(spellID)
        or (UnitExists("pet") and IsSpellKnownOrOverridesKnown(spellID, true))
        or IsPlayerSpell(spellID)
end

local function GetInterruptSpell()
    for spellID, _ in pairs(interruptList) do
        if sArenaMixin.IsSpellKnownAnyBook(spellID) then
            return spellID
        end
    end
    return nil
end

local playerKick = GetInterruptSpell()
local kickOnCooldown = false

function sArenaMixin:UpdateShadowWordDeathInterrupt()
    local enabled = self.db and self.db.profile.includeShadowWordDeath
    local isHealerPriest = self.healerSpecIDs[self.playerSpecID]
    local shadowWordDeathSpellId = 32379

    if enabled and isHealerPriest then
        interruptList[shadowWordDeathSpellId] = 0
    else
        interruptList[shadowWordDeathSpellId] = nil
    end

    playerKick = GetInterruptSpell()

    self:UpdateInterruptTracking()
    self:UpdateCastbarInterruptStatus()
end

-- Recheck interrupt spells when lock resummons/sacrifices pet
local petSummonSpells = {
    [30146]  = true, -- Summon Felguard (Demonology)
    [691]    = true, -- Summon Felhunter (for Spell Lock)
    [108503] = true, -- Grimoire of Sacrifice
}

function sArenaMixin:UpdateCastbarInterruptStatus()
    for i = 1, self.maxArenaOpponents do
        local frame = self["arena" .. i]
        local castBar = frame.CastBar
        if castBar:IsShown() then
            self:CastbarOnEvent(castBar)
        end
    end
end

function sArenaMixin:UpdateInterruptTracking()
    if not playerKick then
        playerKick = GetInterruptSpell()
    end
    if playerKick then
        if isMidnight then
            local isActive = C_Spell.GetSpellCooldown(playerKick).isActive
            if kickOnCooldown and not issecretvalue(isActive) and not isActive then
                kickOnCooldown = false
            end
            self.interruptIcon.cooldown:SetCooldownFromDurationObject(C_Spell.GetSpellCooldownDuration(playerKick, true))
            self.interruptReady = not kickOnCooldown
        else
            local cooldownInfo = C_Spell.GetSpellCooldown(playerKick)
            if cooldownInfo then
                self.interruptReady = cooldownInfo.duration == 0
            end
        end
    else
        self.interruptReady = nil
    end
end

function sArenaMixin:KickBackUp()
    kickOnCooldown = false
    self.interruptReady = true
    C_Timer.After(0.1, function()
        self:UpdateCastbarInterruptStatus()
    end)
end

function sArenaMixin:InterruptTracker()
    self.interruptIcon = CreateFrame("Frame")
    self.interruptIcon.cooldown = CreateFrame("Cooldown", nil, self.interruptIcon, "CooldownFrameTemplate")
    self.interruptIcon.cooldown:HookScript("OnCooldownDone", function()
        self:KickBackUp()
    end)

    local function OnPetEvent(frame, event, unit, _, spellID)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            if not petSummonSpells[spellID] then return end
        end
        C_Timer.After(0.1, function()
            self:UpdateInterruptTracking()
        end)
    end

    local cooldownFrame = CreateFrame("Frame")
    cooldownFrame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    cooldownFrame:RegisterEvent("SPELL_UPDATE_USABLE")
    cooldownFrame:SetScript("OnEvent", function(frame, event, spellID, baseSpellID)
        if event == "SPELL_UPDATE_COOLDOWN" and playerKick and (spellID == playerKick or baseSpellID == playerKick) then
            if isMidnight then
                local info = C_Spell.GetSpellCooldown(playerKick)
                if not issecretvalue(info.isActive) and not issecretvalue(info.isOnGCD) and info.isActive and not info.isOnGCD then
                    kickOnCooldown = true
                end
            end
            self:UpdateInterruptTracking()
            self:UpdateCastbarInterruptStatus()
        else
            local oldInterruptStatus = self.interruptReady
            self:UpdateInterruptTracking()
            if oldInterruptStatus ~= self.interruptReady then
                self:UpdateCastbarInterruptStatus()
            end
        end
    end)

    self.interruptSpellUpdate = CreateFrame("Frame")
    self.interruptSpellUpdate:SetScript("OnEvent", OnPetEvent)
end

function sArenaMixin:RegisterInterruptEvents()
    if not self.interruptSpellUpdate then return end
    self.interruptSpellUpdate:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    self.interruptSpellUpdate:RegisterEvent("TRAIT_CONFIG_UPDATED")
    self.interruptSpellUpdate:RegisterEvent("PLAYER_TALENT_UPDATE")

    self:UpdateInterruptTracking()
end

function sArenaMixin:UnregisterInterruptEvents()
    if not self.interruptSpellUpdate then return end
    self.interruptSpellUpdate:UnregisterAllEvents()
end

function sArenaMixin:UpdateKickRed(castBar, stoppedCast, notInterruptible)
    local red = castBar.kickRed
    if not self.interruptStatusColorOn or not playerKick or not castBar.unit or stoppedCast then
        if red then
            red:Hide()
        end
        return
    end
    local cd = C_Spell.GetSpellCooldownDuration(playerKick, true)
    if not cd then
        if red then
            red:Hide()
        end
        return
    end
    if not red then
        red = castBar:CreateTexture(nil, "ARTWORK", nil, 6)
        red:SetAllPoints(castBar)
        local mask = castBar:CreateMaskTexture()
        mask:SetTexture("Interface\\Buttons\\WHITE8X8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(castBar:GetStatusBarTexture())
        red:AddMaskTexture(mask)
        castBar.kickRed = red
    end
    local fill = castBar:GetStatusBarTexture()
    local atlas = fill:GetAtlas()
    if atlas then
        red:SetAtlas(atlas)
    else
        red:SetTexture(fill:GetTexture())
    end
    red:SetDesaturated(true)
    red:SetVertexColor(unpack(self.castbarColors.interruptNotReady))
    local alpha = C_CurveUtil.EvaluateColorValueFromBoolean(cd:IsZero(), 0, 1)
    if notInterruptible ~= nil then
        alpha = C_CurveUtil.EvaluateColorValueFromBoolean(notInterruptible, 0, alpha)
    end
    red:SetAlpha(alpha)
    red:Show()
end

local REACH = 10000
local WHITE = "Interface\\Buttons\\WHITE8X8"
local CLAMP = "CLAMPTOBLACKADDITIVE"

local function GetTick(castBar)
    local tick = castBar.kickSoonTick
    if not tick then
        tick = castBar:CreateTexture(nil, "ARTWORK", nil, 7)
        tick:SetColorTexture(0, 1, 0)
        tick:SetWidth(2)
        tick:Hide()
        castBar.kickSoonTick = tick
    end
    return tick
end

local function Hide(castBar)
    if castBar.kickSoonPurple then
        castBar.kickSoonPurple:Hide()
    end
    if castBar.kickSoonTick then
        castBar.kickSoonTick:Hide()
    end
end

local function InvisibleBar(parent)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(WHITE)
    bar:GetStatusBarTexture():SetAlpha(0)
    return bar
end

local function NewMask(castBar)
    local mask = castBar:CreateMaskTexture()
    mask:SetTexture(WHITE, CLAMP, CLAMP)
    return mask
end

local function Build(self, castBar)
    local fill = castBar:GetStatusBarTexture()

    local purple = castBar:CreateTexture(nil, "ARTWORK", nil, 7)
    purple:SetAllPoints(castBar)
    purple:Hide()
    castBar.kickSoonPurple = purple

    local fillMask = NewMask(castBar)
    fillMask:SetAllPoints(fill)
    purple:AddMaskTexture(fillMask)

    castBar.kickSoonMagnifier = InvisibleBar(castBar)
    castBar.kickSoonMagnifier:SetPoint("TOPLEFT", castBar, "TOPLEFT", -REACH, 0)
    castBar.kickSoonMagnifier:SetPoint("BOTTOMRIGHT", castBar, "BOTTOMRIGHT")

    local windowMask = NewMask(castBar)
    windowMask:SetPoint("TOPLEFT", castBar.kickSoonMagnifier:GetStatusBarTexture(), "TOPRIGHT")
    windowMask:SetPoint("BOTTOMRIGHT", castBar, "BOTTOMRIGHT", REACH, 0)
    purple:AddMaskTexture(windowMask)

    castBar.kickSoonElapsed = InvisibleBar(castBar)
    castBar.kickSoonElapsed:SetAllPoints(castBar)
    castBar.kickSoonChain = InvisibleBar(castBar)

    local tick = GetTick(castBar)
    local barMask = NewMask(castBar)
    barMask:SetAllPoints(castBar)
    tick:AddMaskTexture(barMask)
end

local function UpdateMidnight(self, castBar, notInterruptible)
    local unit = castBar.unit
    local castDuration = UnitCastingDuration(unit)
    local isChannel = false
    if castDuration == nil then
        castDuration = UnitChannelDuration(unit)
        isChannel = true
    end
    local cd = C_Spell.GetSpellCooldownDuration(playerKick, true)
    if castDuration == nil or cd == nil then
        Hide(castBar)
        return
    end
    if Enum.SecretCapability and (castDuration:HasSecretValues() or cd:HasSecretValues()) then
        Hide(castBar)
        return
    end

    if not castBar.kickSoonPurple then
        Build(self, castBar)
    end
    local purple = castBar.kickSoonPurple
    local tick = castBar.kickSoonTick
    local total = castDuration:GetTotalDuration()
    local remaining = castDuration:GetRemainingDuration()
    local cdRemaining = cd:GetRemainingDuration()

    local fill = castBar:GetStatusBarTexture()
    local atlas = fill:GetAtlas()
    if atlas then
        purple:SetAtlas(atlas)
    else
        purple:SetTexture(fill:GetTexture())
    end
    purple:SetDesaturated(true)
    purple:SetVertexColor(unpack(self.castbarColors.interruptSoon))

    castBar.kickSoonMagnifier:SetMinMaxValues(0, remaining)
    castBar.kickSoonMagnifier:SetValue(cdRemaining)

    local elapsedBar = castBar.kickSoonElapsed
    local elapsedFill = elapsedBar:GetStatusBarTexture()
    local chainBar = castBar.kickSoonChain
    elapsedBar:SetMinMaxValues(0, total)
    chainBar:SetMinMaxValues(0, remaining)
    chainBar:SetValue(cdRemaining)
    chainBar:ClearAllPoints()
    tick:ClearAllPoints()

    local chainFill = chainBar:GetStatusBarTexture()
    if isChannel then
        elapsedBar:SetValue(remaining)
        chainBar:SetReverseFill(true)
        chainBar:SetPoint("TOPLEFT", castBar, "TOPLEFT")
        chainBar:SetPoint("BOTTOMRIGHT", elapsedFill, "BOTTOMRIGHT")
        tick:SetPoint("TOPRIGHT", chainFill, "TOPLEFT")
        tick:SetPoint("BOTTOMRIGHT", chainFill, "BOTTOMLEFT")
    else
        elapsedBar:SetValue(castDuration:GetElapsedDuration())
        chainBar:SetReverseFill(false)
        chainBar:SetPoint("TOPLEFT", elapsedFill, "TOPRIGHT")
        chainBar:SetPoint("BOTTOMRIGHT", castBar, "BOTTOMRIGHT")
        tick:SetPoint("TOPLEFT", chainFill, "TOPRIGHT")
        tick:SetPoint("BOTTOMLEFT", chainFill, "BOTTOMRIGHT")
    end

    purple:SetAlphaFromBoolean(notInterruptible, 0, 1)
    tick:SetAlphaFromBoolean(notInterruptible, 0, 1)
    purple:Show()
    tick:Show()
end

local function UpdateClassic(self, castBar)
    if castBar.barType == "uninterruptable" then
        Hide(castBar)
        return
    end
    local unit = castBar.unit
    local channeling = false
    local _, _, _, startTime, endTime = UnitCastingInfo(unit)
    if not startTime then
        _, _, _, startTime, endTime = UnitChannelInfo(unit)
        channeling = true
    end
    local cooldown = C_Spell.GetSpellCooldown(playerKick)
    if not startTime or not cooldown then
        Hide(castBar)
        return
    end

    local now = GetTime()
    local startSeconds, endSeconds = startTime / 1000, endTime / 1000
    local cdRemaining = cooldown.startTime + cooldown.duration - now
    if cdRemaining <= 0 or cdRemaining > endSeconds - now then
        Hide(castBar)
        return
    end

    castBar:GetStatusBarTexture():SetDesaturated(true)
    castBar:SetStatusBarColor(unpack(self.castbarColors.interruptSoon))

    local readyAt = channeling and (endSeconds - now - cdRemaining) or (now + cdRemaining - startSeconds)
    local tick = GetTick(castBar)
    tick:ClearAllPoints()
    tick:SetHeight(castBar:GetHeight())
    local width = self.db.profile.layoutSettings[self.db.profile.currentLayout].castBar.width
    tick:SetPoint("CENTER", castBar, "LEFT", width * readyAt / (endSeconds - startSeconds), 0)
    tick:Show()

    if self.kickSoonTimer then
        self.kickSoonTimer:Cancel()
    end
    self.kickSoonTimer = C_Timer.NewTimer(cdRemaining + 0.05, function()
        self.kickSoonTimer = nil
        self:UpdateInterruptTracking()
        self:UpdateCastbarInterruptStatus()
    end)
end

function sArenaMixin:UpdateKickSoon(castBar, kickNotReady, notInterruptible)
    if not kickNotReady or not playerKick or not castBar.unit or castBar.reverseChanneling then
        Hide(castBar)
        return
    end
    if isMidnight then
        if notInterruptible == nil then
            Hide(castBar)
            return
        end
        UpdateMidnight(self, castBar, notInterruptible)
    else
        UpdateClassic(self, castBar)
    end
end
