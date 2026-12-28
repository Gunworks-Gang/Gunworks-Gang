local Ammo = require("WeaponSystems/Utils/Ammo")

local Magazine = {}

-------------------------------------------------
-- Table 1.a: Weapon -> Magazine Profile
-------------------------------------------------
Magazine.WeaponMagazineProfile = {}

-------------------------------------------------
-- Table 1.b: WeaponPart -> Magazine Profile
-------------------------------------------------
Magazine.WeaponPartMagazineProfile = {}

-------------------------------------------------
-- Table 2: Magazine Profiles
-------------------------------------------------
Magazine.MagazineProfiles = {}

-------------------------------------------------
-- Table 3: Magazine Profile Sets (reverse lookup)
-------------------------------------------------
Magazine.ProfileMagazineSet = {}

-------------------------------------------------
-- Registration API
-------------------------------------------------

---@param profileName string
---@param weaponTypes string | string[]
function Magazine.RegisterWeaponWithProfile(profileName, weaponTypes)
    if type(weaponTypes) == "string" then
        Magazine.WeaponMagazineProfile[weaponTypes] = profileName
    else
        for i = 1, #weaponTypes do
            Magazine.WeaponMagazineProfile[weaponTypes[i]] = profileName
        end
    end
end

function Magazine.RegisterMultipleWeaponsWithProfiles(entriesTable)
    if not entriesTable then return end

    for profileName, weaponTypes in pairs(entriesTable) do
        Magazine.RegisterWeaponWithProfile(profileName, weaponTypes)
    end
end

--- Replaces the profile of the gun while the part is installed.
---@param profileName    string
---@param weaponPartType string | string[]
function Magazine.RegisterWeaponPartWithProfile(profileName, weaponPartType)
    if type(weaponPartType) == "string" then
        Magazine.WeaponPartMagazineProfile[weaponPartType] = profileName
    else
        for i = 1, #weaponPartType do
            Magazine.WeaponPartMagazineProfile[weaponPartType[i]] = profileName
        end
    end
end

function Magazine.RegisterMultipleWeaponPartsWithProfiles(entriesTable)
    if not entriesTable then return end

    for profileName, weaponPartType in pairs(entriesTable) do
        Magazine.RegisterWeaponPartWithProfile(profileName, weaponPartType)
    end
end

--- Adds to the profile if it already exists.
---@param profileName   string
---@param magazineTypes string[]
function Magazine.RegisterMagazineProfile(profileName, magazineTypes)
    local list = Magazine.MagazineProfiles[profileName]
    if not list then
        list = {}
        Magazine.MagazineProfiles[profileName] = list
    end
    local set = Magazine.ProfileMagazineSet[profileName]
    if not set then
        set = {}
        Magazine.ProfileMagazineSet[profileName] = set
    end
    for i = 1, #magazineTypes do
        local magType = magazineTypes[i]
        if not set[magType] then
            set[magType] = true
            list[#list + 1] = magType
        end
    end
end

function Magazine.RegisterMultipleMagazineProfiles(entriesTable)
    if not entriesTable then return end

    for profileName, magazineTypes in pairs(entriesTable) do
        Magazine.RegisterMagazineProfile(profileName, magazineTypes)
    end
end

-------------------------------------------------
-- Query helpers
-------------------------------------------------
---@param weaponPart WeaponPart
---@return string | nil
function Magazine.GetProfileForWeaponPart(weaponPart)
    return Magazine.WeaponPartMagazineProfile[weaponPart:getFullType()]
end

---@param gun HandWeapon
---@return string | nil profileName
---@return WeaponPart | nil part
function Magazine.GetPartProfileForGun(gun)
    if not gun or not gun.getAllWeaponParts then return nil end

    local parts = gun:getAllWeaponParts()
    if not parts then return nil end

    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part then
            local profile = Magazine.WeaponPartMagazineProfile[part:getFullType()]
            if profile then return profile, part end
        end
    end
    return nil
end

---@param gun HandWeapon
---@return string | nil
function Magazine.GetProfileForGun(gun)
    if not gun then return nil end
    return Magazine.GetPartProfileForGun(gun) or Magazine.WeaponMagazineProfile[gun:getFullType()]
end

---@param gun HandWeapon
---@return string[] | nil
function Magazine.GetMagazineTypesForGun(gun)
    local profile = Magazine.GetProfileForGun(gun)
    return profile and Magazine.MagazineProfiles[profile]
end

---@param magType     string
---@param profileName string
---@return boolean
function Magazine.IsMagazineInProfile(magType, profileName)
    local set = Magazine.ProfileMagazineSet[profileName]
    return set and set[magType] or false
end

---@param item       InventoryItem
---@param profileSet table<string, boolean>
---@return boolean
function Magazine.predicateInProfile(item, profileSet)
    return profileSet and profileSet[item:getFullType()] or false
end

---@param a InventoryItem
---@param b InventoryItem
---@return number
function Magazine.compareAmmoCount(a, b)
    return a:getCurrentAmmoCount() - b:getCurrentAmmoCount()
end
-------------------------------------------------
-- Magazine ops
-------------------------------------------------

function Magazine.reloadMagazine(playerObj, magazine)
    if not magazine then
        return 0
    end
    local itemKey = Ammo.GetAutomaticReloadAmmoType(playerObj, magazine)
    if not itemKey then
        return 0
    end
    local ammoCount = magazine:getCurrentAmmoCount()
        + ISInventoryPaneContextMenu.transferBullets(
            playerObj, itemKey, magazine:getCurrentAmmoCount(), magazine:getMaxAmmo()
        )
    if ammoCount > 0 then
        ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
        ISTimedActionQueue.add(ISLoadBulletsInMagazine:new(playerObj, magazine, ammoCount, nil, itemKey))
    end
    return ammoCount
end

function Magazine.getBestMagazineFromList(playerObj, gun, typeList)
    local inv = playerObj:getInventory()
    local modData = gun:getModData()
    local listSize = #typeList

    local lastIndex = modData.MagazineTypeLastIndex or 0

    for offset = 1, listSize do
        local idx = ((lastIndex + offset - 1) % listSize) + 1
        local typeName = typeList[idx]
        local items = inv:getAllTypeRecurse(typeName)
        if items then
            for i = 0, items:size() - 1 do
                local mag = items:get(i)
                if mag and mag:getCurrentAmmoCount() > 0 then
                    modData.MagazineTypeLastIndex = idx
                    return mag
                end
            end
        end
    end

    for offset = 1, listSize do
        local idx = ((lastIndex + offset - 1) % listSize) + 1
        local typeName = typeList[idx]
        local mag = inv:getFirstTypeRecurse(typeName)
        if mag then
            modData.MagazineTypeLastIndex = idx
            return mag
        end
    end
end

function Magazine.getBestMagazineForGun(playerObj, gun)
    local profile = Magazine.GetProfileForGun(gun)
    local profileSet = profile and Magazine.ProfileMagazineSet[profile]
    if not profileSet then return nil end
    return playerObj
        :getInventory()
        :getBestEvalArgRecurse(Magazine.predicateInProfile, Magazine.compareAmmoCount, profileSet)
end

function Magazine.ReloadBestMagazineFromList(playerObj, gun)
    local magazine = Magazine.getBestMagazineForGun(playerObj, gun)
    if not magazine then return end
    local ammoCount = Magazine.reloadMagazine(playerObj, magazine)
    if ammoCount == 0 then return end
    ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
    ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
end

function Magazine.SaveMagazineType(gun, magType)
    if not gun or not magType then return end
    local modData = gun:getModData()
    modData.MagazineType = magType

    local typeList = Magazine.GetMagazineTypesForGun(gun)
    if typeList then
        for i, t in ipairs(typeList) do
            if t == magType then
                modData.MagazineTypeLastIndex = i
                break
            end
        end
    end
end

function Magazine.GetMagazineType(gun)
    if not gun then return nil end
    local modData = gun:getModData()
    return modData and modData.MagazineType
end

function Magazine.ClearMagazineType(gun)
    if not gun then return end
    local modData = gun:getModData()
    modData.MagazineType = nil
end

---@param weapon HandWeapon
function Magazine.RestoreMagazineType(weapon)
    if not weapon then return end
    local magType = Magazine.GetMagazineType(weapon)
    if not magType or magType == "" then return end
    if weapon:getMagazineType() ~= magType then
        local mag = instanceItem(magType)
        weapon:setMagazineType(magType)
        weapon:setMaxAmmo(mag:getMaxAmmo())
    end
    require("WeaponSystems/Utils/StackedMagazines").ApplySideCapacity(weapon)
end

---------------------------------------------------------------
-- Visual Magazine System
-- ensure model of mag matches loaded mag
---------------------------------------------------------------
function Magazine.manageMagazineAttachment(weapon, magTypeOverride)
    if not weapon then return end
    local magType = magTypeOverride or weapon:getMagazineType()
    if not magType or magType == "" then return end

    if weapon:isContainsClip() then
        local currentClip = weapon:getWeaponPart("Clip") or weapon:getWeaponPart("Magazine")
        if currentClip and currentClip:getFullType() ~= magType then
            weapon:detachWeaponPart(currentClip)
            currentClip = nil
        end
        if not currentClip then
            local magPart = instanceItem(magType)
            if magPart and instanceof(magPart, "WeaponPart") then
                weapon:attachWeaponPart(magPart, true)
            end
        end
    else
        local clipPart = weapon:getWeaponPart("Clip") or weapon:getWeaponPart("Magazine")
        if clipPart then
            weapon:detachWeaponPart(clipPart)
        end
    end
end

--- Called by the InsertMag animation event.
function Magazine.attachMagazineVisual(weapon, magTypeOverride)
    if not weapon then return end
    local magType = magTypeOverride or weapon:getMagazineType()
    if not magType or magType == "" then return end
    local currentClip = weapon:getWeaponPart("Clip") or weapon:getWeaponPart("Magazine")
    if currentClip and currentClip:getFullType() ~= magType then
        weapon:detachWeaponPart(currentClip)
        currentClip = nil
    end
    if currentClip then return end
    local magPart = instanceItem(magType)
    if magPart and instanceof(magPart, "WeaponPart") then
        weapon:attachWeaponPart(magPart, true)
    end
end

--- Only the model, the magazine stays loaded.
function Magazine.detachMagazineVisual(weapon)
    if not weapon then return end
    local clipPart = weapon:getWeaponPart("Clip") or weapon:getWeaponPart("Magazine")
    if clipPart then
        weapon:detachWeaponPart(clipPart)
    end
end

return Magazine
