-- Copyright (c) 2026 Bodify. All rights reserved.
-- This file is part of the sArena Reloaded addon.
-- No portion of this file may be copied, modified, redistributed, or used
-- in other projects without explicit prior written permission from the author.

local LibDeflate = LibStub("LibDeflate")
local LibSerialize = LibStub("LibSerialize")
local L = sArenaMixin.L
local confirmDialog

--[[
    ImportOtherForkSettings: Migrates settings from other sArena versions to sArena Reloaded
    
    This function handles the import process when users have multiple sArena versions installed
    and want to migrate their existing settings to sArena Reloaded. It searches for saved
    variables from other sArena versions, copies the data, and handles the addon switching.
]]
function sArenaMixin:ImportOtherForkSettings()
    -- Try to find the saved variables database from other sArena versions
    local oldDB = sArena3DB or sArena2DB or sArenaDB or sArena_MoPDB

    -- Validate that we found a valid database with the required structure
    -- Both profileKeys and profiles are essential for AceDB addon profiles
    if not oldDB or not oldDB.profileKeys or not oldDB.profiles then
        -- Display error message to user if no valid sArena database found
        self.conversionStatusText = "|cffFF0000" .. L["Message_NoOtherSArenaFound"] .. "|r"
        -- Refresh the config UI to show the error message
        LibStub("AceConfigRegistry-3.0"):NotifyChange("sArena")
        return
    end

    -- Get reference to sArena Reloaded's database
    local newDB = sArena_ReloadedDB

    -- Initialize the database structure if it doesn't exist yet
    -- This ensures we have the proper AceDB structure before migration
    if not newDB.profileKeys then newDB.profileKeys = {} end
    if not newDB.profiles then newDB.profiles = {} end

    -- Migrate all character profile assignments from old database
    for character, profileName in pairs(oldDB.profileKeys) do
        -- Append "(Imported)" to distinguish imported profiles from new ones
        -- This prevents conflicts and makes it clear which profiles came from the other version
        local newProfileName = profileName .. "(Imported)"
        newDB.profileKeys[character] = newProfileName

        -- Copy the actual profile data if it exists and hasn't been imported already
        if oldDB.profiles[profileName] and not newDB.profiles[newProfileName] then
            newDB.profiles[newProfileName] = CopyTable(oldDB.profiles[profileName])
        end
    end

    -- Ensure comp
    self:CompatibilityEnsurer()

    -- Ensure sArena Reloaded is enabled (should already be, but being safe)
    C_AddOns.EnableAddOn("sArena_Reloaded")

    -- Set flag to reopen the options panel after UI reload
    -- This provides better UX by returning the user to the config screen
    sArena_ReloadedDB.reOpenOptions = true

    -- Reload the UI to finalize the addon changes and load the imported settings
    ReloadUI()
end

local function ShowImportConfirmDialog(message, onAccept, data)
    if confirmDialog and confirmDialog:IsShown() then
        return
    end

    if not confirmDialog then
        local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        frame:SetSize(320, 160)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("TOOLTIP")
        frame:SetFrameLevel(1000)

        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 }
        })

        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.title:SetPoint("TOP", 0, -15)
        frame.title:SetText(L["ImportExport_DialogTitle"])

        frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.text:SetPoint("TOP", 0, -45)
        frame.text:SetWidth(270)
        frame.text:SetJustifyH("CENTER")

        frame.yesButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.yesButton:SetSize(100, 22)
        frame.yesButton:SetPoint("BOTTOM", frame, "BOTTOM", -55, 20)
        frame.yesButton:SetText(L["Yes"])

        frame.noButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.noButton:SetSize(100, 22)
        frame.noButton:SetPoint("BOTTOM", frame, "BOTTOM", 55, 20)
        frame.noButton:SetText(L["No"])
        frame.noButton:SetScript("OnClick", function()
            frame:Hide()
        end)

        confirmDialog = frame
    end

    confirmDialog.text:SetText(message)
    confirmDialog.yesButton:SetScript("OnClick", function()
        confirmDialog:Hide()
        if onAccept then
            onAccept(data)
        end
    end)

    confirmDialog:Show()
end

local function WithoutDefaults(input, defaults)
    local out = {}
    for k, v in pairs(input) do
        local default = defaults and defaults[k]
        if type(v) == "table" and type(default) == "table" then
            local sub = WithoutDefaults(v, default)
            if next(sub) ~= nil then out[k] = sub end
        elseif v ~= default then
            out[k] = v
        end
    end
    return out
end

function sArenaMixin:ExportProfile(profileKeySupplied)
    local name, realm = UnitName("player")
    realm = realm or GetRealmName()
    local fullKey = name .. " - " .. realm

    local profileKey = profileKeySupplied or sArena_ReloadedDB.profileKeys[fullKey]
    if not profileKey then
        return nil, L["Message_NoProfileFound"]
    end

    local profileTable = sArena_ReloadedDB.profiles[profileKey]
    if not profileTable then
        return nil, L["Message_ProfileDataNotFound"]
    end

    local exportTable = {
        dataType = "sArenaProfile",
        profileName = profileKey,
        data = WithoutDefaults(profileTable, sArenaMixin.defaultSettings.profile),
    }

    local wowVersion = GetBuildInfo()
    exportTable.data.exportVersion = "sArena: " .. C_AddOns.GetAddOnMetadata("sArena_Reloaded", "Version") .. " WoW: " .. wowVersion

    local serialized = LibSerialize:Serialize(exportTable)
    local compressed = LibDeflate:CompressDeflate(serialized)
    local encoded = LibDeflate:EncodeForPrint(compressed)
    return "!sArena:" .. encoded .. ":sArena!"
end

function sArenaMixin:ImportProfile(encodedString, customProfileName, externalSource)
    -- Trim leading and trailing whitespace
    encodedString = encodedString:match("^%s*(.-)%s*$")

    if not encodedString:match("^!sArena:.+:sArena!$") then
        return nil, L["Message_InvalidFormat"]
    end

    local encoded = encodedString:match("^!sArena:(.+):sArena!$")
    if not encoded or encoded:find("!") then
        return nil, L["Message_ImportCodePastedTwice"]
    end
    local compressed = LibDeflate:DecodeForPrint(encoded)
    local serialized, decompressErr = LibDeflate:DecompressDeflate(compressed)

    if not serialized then
        return nil, string.format(L["Message_DecompressionError"], decompressErr or L["Unknown"])
    end

    local success, importTable = LibSerialize:Deserialize(serialized)
    if not success or type(importTable) ~= "table" then
        return nil, L["Message_DeserializationError"]
    end

    if importTable.dataType ~= "sArenaProfile" or type(importTable.data) ~= "table" then
        return nil, L["Message_IncorrectDataType"]
    end

    local newName
    if customProfileName then
        -- Use the provided custom profile name
        newName = customProfileName
    else
        local baseName = importTable.profileName or "Imported"

        -- If profile already exists, strip off old time suffix like "MyProfile 13:37"
        if sArena_ReloadedDB.profiles[baseName] then
            -- Strip " HH:MM" if present at the end of the profile name
            baseName = baseName:gsub(" %d%d:%d%d$", "")
        end

        newName = baseName
        if sArena_ReloadedDB.profiles[newName] then
            local timeString = date("%H:%M")
            newName = baseName .. " " .. timeString
        end
    end

    -- Insert the imported profile
    sArena_ReloadedDB.profiles[newName] = importTable.data

    -- Apply profile to current character
    for nameRealm in pairs(sArena_ReloadedDB.profileKeys) do
        sArena_ReloadedDB.profileKeys[nameRealm] = newName
    end

    if not externalSource then
        sArena_ReloadedDB.reOpenOptions = true
        ReloadUI()
    end
    return true
end

local PREVIEW_PROFILE_NAME = "PreviewProfile..."
local profileDecodeCache = {}

local function decodeProfileString(encodedString)
    if not encodedString then return nil end
    local cached = profileDecodeCache[encodedString]
    if cached ~= nil then
        if cached == false then return nil end
        return cached
    end

    local trimmed = encodedString:match("^%s*(.-)%s*$")
    if not trimmed or not trimmed:match("^!sArena:.+:sArena!$") then
        profileDecodeCache[encodedString] = false
        return nil
    end

    local encoded = trimmed:match("^!sArena:(.+):sArena!$")
    if not encoded or encoded:find("!") then
        profileDecodeCache[encodedString] = false
        return nil
    end

    local compressed = LibDeflate:DecodeForPrint(encoded)
    if not compressed then
        profileDecodeCache[encodedString] = false
        return nil
    end

    local serialized = LibDeflate:DecompressDeflate(compressed)
    if not serialized then
        profileDecodeCache[encodedString] = false
        return nil
    end

    local ok, importTable = LibSerialize:Deserialize(serialized)
    if not ok or type(importTable) ~= "table"
        or importTable.dataType ~= "sArenaProfile"
        or type(importTable.data) ~= "table"
    then
        profileDecodeCache[encodedString] = false
        return nil
    end

    profileDecodeCache[encodedString] = importTable.data
    return importTable.data
end

function sArenaMixin:GetProfileLayoutName(encodedString)
    local data = decodeProfileString(encodedString)
    return data and (data.currentLayout or sArenaMixin.defaultSettings.profile.currentLayout) or nil
end

function sArenaMixin:PreviewProfile(encodedString)
    if InCombatLockdown() then return false end
    if not (self.db and sArena_ReloadedDB and sArena_ReloadedDB.profiles) then
        return false
    end

    local data = decodeProfileString(encodedString)
    if not data then return false end

    local currentKey = self.db:GetCurrentProfile()

    if currentKey == PREVIEW_PROFILE_NAME
        and sArena_ReloadedDB.previewProfileBackup
        and sArena_ReloadedDB.previewProfileEncoded == encodedString
    then
        return true
    end

    if currentKey ~= PREVIEW_PROFILE_NAME then
        sArena_ReloadedDB.previewProfileBackup = currentKey
    end
    sArena_ReloadedDB.previewProfileEncoded = encodedString

    sArena_ReloadedDB.profiles[PREVIEW_PROFILE_NAME] = CopyTable(data)

    if currentKey == PREVIEW_PROFILE_NAME then
        local bounce = sArena_ReloadedDB.previewProfileBackup
        if bounce and sArena_ReloadedDB.profiles
            and sArena_ReloadedDB.profiles[bounce]
        then
            self.db:SetProfile(bounce)
        else
            self.db:SetProfile("Default")
        end
    end

    self.db:SetProfile(PREVIEW_PROFILE_NAME)
    return true
end

function sArenaMixin:RevertProfilePreview()
    if not (self.db and sArena_ReloadedDB) then return end

    local backup = sArena_ReloadedDB.previewProfileBackup
    if not backup then return end

    sArena_ReloadedDB.previewProfileBackup = nil
    sArena_ReloadedDB.previewProfileEncoded = nil

    if InCombatLockdown() then
        return
    end

    if self.db:GetCurrentProfile() == PREVIEW_PROFILE_NAME then
        if sArena_ReloadedDB.profiles and sArena_ReloadedDB.profiles[backup] then
            self.db:SetProfile(backup)
        else
            self.db:SetProfile("Default")
        end
    end

    if sArena_ReloadedDB.profiles then
        sArena_ReloadedDB.profiles[PREVIEW_PROFILE_NAME] = nil
    end
    if sArena_ReloadedDB.profileKeys then
        for char, key in pairs(sArena_ReloadedDB.profileKeys) do
            if key == PREVIEW_PROFILE_NAME then
                sArena_ReloadedDB.profileKeys[char] = backup
            end
        end
    end
end

function sArenaMixin:CleanupStaleProfilePreview()
    if not (self.db and sArena_ReloadedDB) then return end

    local backup = sArena_ReloadedDB.previewProfileBackup
    local current = self.db:GetCurrentProfile()

    if current == PREVIEW_PROFILE_NAME then
        local target = (backup and sArena_ReloadedDB.profiles
            and sArena_ReloadedDB.profiles[backup]) and backup or "Default"
        self.db:SetProfile(target)
    end

    if sArena_ReloadedDB.profiles then
        sArena_ReloadedDB.profiles[PREVIEW_PROFILE_NAME] = nil
    end
    sArena_ReloadedDB.previewProfileBackup = nil
    sArena_ReloadedDB.previewProfileEncoded = nil
end

function sArenaMixin:ImportStreamerProfile(streamerName, profileString, displayName, classColor, profileClass)
    self:RevertProfilePreview()

    local profileName = (profileClass == "SKILLCAPPED") and streamerName or (streamerName .. " StreamProfile")
    local profileExists = sArena_ReloadedDB.profiles[profileName] ~= nil

    -- Get current profile name
    local name, realm = UnitName("player")
    realm = realm or GetRealmName()
    local fullKey = name .. " - " .. realm
    local currentProfileKey = sArena_ReloadedDB.profileKeys[fullKey]

    local data = {
        profileString = profileString,
        profileName = profileName,
        currentProfileName = currentProfileKey or "Default"
    }

    local function ApplyMidnightDRFix(profileName)
        if not sArenaMixin.isMidnight then return end
        local profileData = sArena_ReloadedDB.profiles[profileName]
        if profileData and profileData.drResetTimeFixMidnightPointOne == nil then
            profileData.drResetTime = 20.1
            profileData.drResetTimeFixMidnightPointOne = true
        end
    end

    -- If profile doesn't exist, import directly without asking
    if not profileExists then
        local success, err = sArenaMixin:ImportProfile(data.profileString, data.profileName, true)
        if not success then
            sArenaMixin:Print(L["Message_ImportFailed"] .. " " .. err)
            return
        end
        ApplyMidnightDRFix(data.profileName)
        sArena_ReloadedDB.reOpenOptions = true
        ReloadUI()
        return
    end

    -- Profile exists, ask for confirmation to overwrite
    -- Format the name with class color like the button does
    local coloredName = (classColor or "|cffffffff") .. (displayName or streamerName) .. "|r"
    local message = string.format(L["Message_ProfileOverwrite"], coloredName)
    ShowImportConfirmDialog(message, function(d)
        local success, err = sArenaMixin:ImportProfile(d.profileString, d.profileName, true)
        if not success then
            sArenaMixin:Print(L["Message_ImportFailed"] .. " " .. err)
            return
        end
        ApplyMidnightDRFix(d.profileName)
        sArena_ReloadedDB.reOpenOptions = true
        ReloadUI()
    end, data)
end