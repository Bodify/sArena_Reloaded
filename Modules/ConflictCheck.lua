-- Copyright (c) 2026 Bodify. All rights reserved.
-- This file is part of the sArena Reloaded addon.
-- No portion of this file may be copied, modified, redistributed, or used
-- in other projects without explicit prior written permission from the author.

function sArenaMixin:CompatibilityEnsurer()
    -- Disable any other active sArena versions due to compatibility issues, two sArenas cannot coexist
    -- This is only done with the user's specific consent by choosing to import as thoroughly explained in the GUI
    -- List of known sArena addon variants that needs to be disabled for compatibility's sake
    local otherSArenaVersions = {
        "sArena", -- Original
        "sArena Updated",
        "sArena_MoP",
        "sArena_Pinaclonada",
        "sArena_Updated2_by_sammers",
    }

    -- Ensure compatibility
    for _, addonName in ipairs(otherSArenaVersions) do
        if C_AddOns.IsAddOnLoaded(addonName) then
            C_AddOns.DisableAddOn(addonName)
        end
    end

    -- Also disable any other conflicting addons
    -- Once again only with the user's consent.
    local conflictType, conflictNames = self:ConflictCheck()
    if conflictType == "other" and conflictNames then
        for _, addonName in ipairs(conflictNames) do
            C_AddOns.DisableAddOn(addonName)
        end
    end
end

function sArenaMixin:ConflictCheck()
    -- List of known sArena addon variants that will conflict
    local otherSArenaVersions = {
        "sArena", -- Original
        "sArena Updated",
        "sArena_MoP",
        "sArena_Pinaclonada",
        "sArena_Updated2_by_sammers",
    }

    for _, addonName in ipairs(otherSArenaVersions) do
        if C_AddOns.IsAddOnLoaded(addonName) then
            return "sarena"
        end
    end

    -- List of non-sArena addons that conflict with sArena Reloaded
    local otherConflicts = {
        "ArenaCore",
    }

    local found = {}
    for _, addonName in ipairs(otherConflicts) do
        if C_AddOns.IsAddOnLoaded(addonName) then
            found[#found + 1] = addonName
        end
    end

    if #found > 0 then
        return "other", found
    end

    return nil
end

function sArenaMixin:IsElvUIActive()
    -- Check if ElvUI is loaded and if it hides default arena frames which causes issues.
    -- Clean this up in a future release and maybe also add a check/warning about ElvUI's own Arena Frames once tested.
    if C_AddOns.IsAddOnLoaded("ElvUI") and ElvUI[1].private.unitframe.disabledBlizzardFrames.arena then
        ElvUI[1].private.unitframe.disabledBlizzardFrames.arena = false
        return true
    end
    return false
end

function sArenaMixin:PrintConflictMessage(conflictType)
    local L = sArenaMixin.L
    conflictType = conflictType or self:ConflictCheck()
    if conflictType == "sarena" then
        C_Timer.After(5, function()
            self:Print(L["Print_MultipleVersionsLoaded"])
        end)
    elseif conflictType == "other" then
        C_Timer.After(5, function()
            self:Print(L["Print_OtherConflictsLoaded"])
        end)
    end
end

local blockingScripts = { OnShow = true, OnHide = true }
local reportedBlockers = {}

local function GetCallingAddon()
    local stack = debugstack()
    if issecretvalue(stack) then return end
    for addonName in stack:gmatch("AddOns[/\\]([^/\\]+)[/\\]") do
        if addonName ~= "sArena_Reloaded" then
            return addonName
        end
    end
end

function sArenaMixin:ShowTrinketBlockedPopup(addonName)
    if InCombatLockdown() then
        C_Timer.After(5, function() self:ShowTrinketBlockedPopup(addonName) end)
        return
    end
    StaticPopupDialogs["SARENA_TRINKET_BLOCKED"] = {
        text = self.popupHeader .. self.L["Popup_TrinketCooldownBlocked"],
        button1 = self.L["Yes"],
        button2 = self.L["No"],
        OnAccept = function(_, blocker)
            C_AddOns.DisableAddOn(blocker)
            ReloadUI()
        end,
        OnCancel = function(_, blocker, reason)
            if reason ~= "clicked" then return end
            sArena_ReloadedDB.ignoredTrinketBlockers = sArena_ReloadedDB.ignoredTrinketBlockers or {}
            sArena_ReloadedDB.ignoredTrinketBlockers[blocker] = true
        end,
        timeout = 0,
        whileDead = true,
        multiple = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("SARENA_TRINKET_BLOCKED", addonName, nil, addonName)
end

-- Watches the sArena trinket cooldown frame for blocking scripts and
-- reports them to avoid users having bugs from other addons hooking this.
function sArenaMixin:WatchTrinketCooldown(cooldown)
    local function OnScriptAdded(_, script, handler)
        if not handler or not blockingScripts[script] then return end
        local addonName = GetCallingAddon()
        if not addonName or reportedBlockers[addonName] then return end
        reportedBlockers[addonName] = true
        C_Timer.After(5, function()
            local ignored = sArena_ReloadedDB.ignoredTrinketBlockers
            if ignored and ignored[addonName] then return end
            self:ShowTrinketBlockedPopup(addonName)
        end)
    end
    hooksecurefunc(cooldown, "HookScript", OnScriptAdded)
    hooksecurefunc(cooldown, "SetScript", OnScriptAdded)
end
