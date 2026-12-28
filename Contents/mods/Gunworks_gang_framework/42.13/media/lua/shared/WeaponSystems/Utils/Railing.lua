local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local Railing = {}

Railing.AcceptedAccessories = {}

Railing.KnownAccessories = {}

Railing.Exclusives = {}

Railing.WeaponExclusions = {}

local function normalizeWeaponType(weaponOrWeaponType)
    if not weaponOrWeaponType then return nil end
    if type(weaponOrWeaponType) == "string" then
        return weaponOrWeaponType
    end
    return weaponOrWeaponType:getFullType()
end

-------------------------------------------------
-- Registration API
-------------------------------------------------
---@param railingType string | string[]
---@param accessories string[]
function Railing.RegisterRailing(railingType, accessories)
    if not railingType or not accessories then return end

    if type(railingType) == "table" then
        for _, currentRailingType in ipairs(railingType) do
            if currentRailingType then
                Railing.RegisterRailing(currentRailingType, accessories)
            end
        end
        return
    end

    Railing.AcceptedAccessories[railingType] = accessories
    for _, acc in ipairs(accessories) do
        Railing.KnownAccessories[acc] = true
    end
end

--- Blocks accessories even if the rail takes them.
---@param weaponType  string | HandWeapon | string[]
---@param accessories string | string[]
function Railing.RegisterWeaponExclusions(weaponType, accessories)
    if not weaponType or not accessories then return end

    if type(weaponType) == "table" then
        for _, currentWeaponType in ipairs(weaponType) do
            if currentWeaponType then
                Railing.RegisterWeaponExclusions(currentWeaponType, accessories)
            end
        end
        return
    end

    local normalizedWeaponType = normalizeWeaponType(weaponType)
    if not normalizedWeaponType then return end

    if not Railing.WeaponExclusions[normalizedWeaponType] then
        Railing.WeaponExclusions[normalizedWeaponType] = {}
    end

    local blockedAccessories = accessories
    if type(blockedAccessories) ~= "table" then
        blockedAccessories = { blockedAccessories }
    end

    for _, accessoryType in ipairs(blockedAccessories) do
        if accessoryType then
            Railing.WeaponExclusions[normalizedWeaponType][accessoryType] = true
        end
    end
end

--- Items that cannot be mounted together.
---@param itemA string | string[]
---@param itemB string | string[]
function Railing.SetExclusives(itemA, itemB)
    if not itemA or not itemB then return end

    if type(itemA) == "table" then
        for _, primaryItem in ipairs(itemA) do
            if primaryItem then
                Railing.SetExclusives(primaryItem, itemB)
            end
        end
        return
    end

    if not Railing.Exclusives[itemA] then
        Railing.Exclusives[itemA] = {}
    end

    local itemsB = {}
    if type(itemB) == "table" then
        for _, exclusiveItem in ipairs(itemB) do
            itemsB[#itemsB + 1] = exclusiveItem
        end
    else
        itemsB[#itemsB + 1] = itemB
    end

    for _, exclusiveItem in ipairs(itemsB) do
        if exclusiveItem then
            if not Railing.Exclusives[exclusiveItem] then
                Railing.Exclusives[exclusiveItem] = {}
            end
            Railing.Exclusives[itemA][exclusiveItem] = true
            Railing.Exclusives[exclusiveItem][itemA] = true
        end
    end
end

-------------------------------------------------

---@param weapon        HandWeapon
---@param accessoryType string
---@return boolean
function Railing.IsBlockedByExclusive(weapon, accessoryType)
    local exclusives = Railing.Exclusives[accessoryType]
    if not exclusives then return false end

    local parts = weapon:getAllWeaponParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part and exclusives[part:getFullType()] then
            return true
        end
    end
    return false
end

---@param weapon        HandWeapon | string
---@param accessoryType string
---@return boolean
function Railing.IsBlockedByWeapon(weapon, accessoryType)
    local weaponType = normalizeWeaponType(weapon)
    if not weaponType or not accessoryType then return false end

    local blockedAccessories = Railing.WeaponExclusions[weaponType]
    return blockedAccessories ~= nil and blockedAccessories[accessoryType] == true
end

-------------------------------------------------
-- Query helpers
-------------------------------------------------

---@param weapon HandWeapon
---@return table[]
function Railing.GetInstalledRailings(weapon)
    local railings = {}
    if not weapon then return railings end

    local parts = weapon:getAllWeaponParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part then
            local fullType = part:getFullType()
            if Railing.AcceptedAccessories[fullType] then
                railings[#railings + 1] = { railingType = fullType, part = part }
            end
        end
    end
    return railings
end

---@param weapon HandWeapon
---@return boolean
function Railing.HasRailing(weapon)
    return #Railing.GetInstalledRailings(weapon) > 0
end

---@param weapon HandWeapon
---@return string[] | nil
function Railing.GetAcceptedAccessories(weapon)
    local railings = Railing.GetInstalledRailings(weapon)
    if #railings == 0 then return nil end

    local combined = {}
    local seen = {}
    for _, r in ipairs(railings) do
        local accList = Railing.AcceptedAccessories[r.railingType]
        if accList then
            for _, acc in ipairs(accList) do
                if not seen[acc] then
                    seen[acc] = true
                    combined[#combined + 1] = acc
                end
            end
        end
    end
    if #combined == 0 then return nil end
    return combined
end

---@param weapon HandWeapon
---@return WeaponPart[]
function Railing.GetMountedAccessories(weapon)
    local mounted = {}
    if not weapon then return mounted end

    local accepted = Railing.GetAcceptedAccessories(weapon)
    if not accepted then return mounted end

    local acceptedSet = {}
    for _, acc in ipairs(accepted) do
        acceptedSet[acc] = true
    end

    local parts = weapon:getAllWeaponParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part and acceptedSet[part:getFullType()] then
            mounted[#mounted + 1] = part
        end
    end
    return mounted
end

---@param weapon      HandWeapon
---@param railingPart WeaponPart | string
---@return boolean
function Railing.HasMountedAccessoryOnRailing(weapon, railingPart)
    if not weapon or not railingPart then return false end

    local railingType = railingPart
    if type(railingPart) ~= "string" then
        railingType = railingPart:getFullType()
    end

    local accepted = Railing.AcceptedAccessories[railingType]
    if not accepted then return false end

    local acceptedSet = {}
    for _, acc in ipairs(accepted) do
        acceptedSet[acc] = true
    end

    local parts = weapon:getAllWeaponParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part and acceptedSet[part:getFullType()] then
            return true
        end
    end

    return false
end

---@param weapon        HandWeapon
---@param accessoryType string
---@return boolean
function Railing.CanMountAccessory(weapon, accessoryType)
    if not weapon or not accessoryType then return false end

    local accepted = Railing.GetAcceptedAccessories(weapon)
    if not accepted then return false end

    local found = false
    for _, acc in ipairs(accepted) do
        if acc == accessoryType then
            found = true
            break
        end
    end
    if not found then return false end

    if Railing.IsBlockedByWeapon(weapon, accessoryType) then return false end

    local tempPart = instanceItem(accessoryType)
    if not tempPart then return false end
    local partType = tempPart:getPartType()
    if not partType then return true end

    local existingPart = weapon:getWeaponPart(partType)
    if existingPart then return false end

    if Railing.IsBlockedByExclusive(weapon, accessoryType) then return false end

    return true
end

-------------------------------------------------
-- Mount / Unmount
-------------------------------------------------

---@param weapon        HandWeapon
---@param accessoryItem InventoryItem
---@param player        IsoPlayer
---@return boolean success
function Railing.MountAccessory(weapon, accessoryItem, player)
    if not weapon or not accessoryItem or not player then return false end

    local accessoryType = accessoryItem:getFullType()
    if not Railing.CanMountAccessory(weapon, accessoryType) then return false end

    player:getInventory():Remove(accessoryItem)
    local newPart = instanceItem(accessoryType)
    if newPart and instanceof(newPart, "WeaponPart") then
        weapon:attachWeaponPart(newPart, true)
        StatsFactory.ReapplyAllModifiers(weapon)
        return true
    end
    return false
end

---@param weapon        HandWeapon
---@param accessoryPart WeaponPart
---@param player        IsoPlayer
---@return boolean success
function Railing.UnmountAccessory(weapon, accessoryPart, player)
    if not weapon or not accessoryPart or not player then return false end

    local accessoryType = accessoryPart:getFullType()
    if not Railing.KnownAccessories[accessoryType] then return false end

    weapon:detachWeaponPart(accessoryPart)
    StatsFactory.ReapplyAllModifiers(weapon)

    local returnedItem = instanceItem(accessoryType)
    if returnedItem then
        player:getInventory():AddItem(returnedItem)
    end
    return true, returnedItem
end

return Railing
