local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local FoldingBipod = {}

FoldingBipod.WeaponsWithFoldableBipod = {}

FoldingBipod.RestoreStats = {}

--- Every stat that a bipod can change has to be here, to restore its base value.
---@param statNames string[]
function FoldingBipod.RegisterRestoreStats(statNames)
    for _, name in ipairs(statNames) do
        FoldingBipod.RestoreStats[name] = true
    end
end

--- The entry has one of the last three:
---
---   modifiers           = { folded, deployed }, lists of StatsFactory modifiers
---   initialState        = "folded" (default) or "deployed"
---   removable           = true if it can be taken off (not with models)
---   models              = { folded, deployed }
---   attachments         = { partType, folded, deployed }
---   multipleAttachments = a list of attachments, the first one is the default
---@param weaponType string
---@param entry      table
function FoldingBipod.RegisterWeapon(weaponType, entry)
    local sets = entry.multipleAttachments
    if sets and sets.partType then
        sets = { sets }
    end
    entry.attachmentSets = sets or (entry.attachments and { entry.attachments }) or nil
    FoldingBipod.WeaponsWithFoldableBipod[weaponType] = entry
end

function FoldingBipod.RegisterMultipleWeapons(entriesTable)
    if not entriesTable then return end

    for weaponType, entry in pairs(entriesTable) do
        FoldingBipod.RegisterWeapon(weaponType, entry)
    end
end

function FoldingBipod.HasFoldableBipod(weapon)
    if not weapon then return false end
    return FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()] ~= nil
end

--- The attachments with a part on the weapon, or nil.
function FoldingBipod.GetInstalledBipodAttachments(weapon)
    if not weapon then return nil end
    local entry = FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()]
    if not entry or not entry.attachmentSets then return nil end

    for _, att in ipairs(entry.attachmentSets) do
        local part = weapon:getWeaponPart(att.partType)
        if part then
            local partType = part:getFullType()
            if partType == att.folded or partType == att.deployed then return att end
        end
    end
    return nil
end

--- Always true if it is not removable.
function FoldingBipod.IsBipodInstalled(weapon)
    if not weapon then return false end
    local entry = FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()]
    if not entry then return false end
    if not entry.removable or not entry.attachmentSets then return true end
    return FoldingBipod.GetInstalledBipodAttachments(weapon) ~= nil
end

function FoldingBipod.IsBipodDeployed(weapon)
    if not weapon then return false end
    local entry = FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()]
    if entry and entry.removable then
        local att = FoldingBipod.GetInstalledBipodAttachments(weapon)
        if att then
            return weapon:getWeaponPart(att.partType):getFullType() == att.deployed
        end
    end
    return weapon:getModData().BipodDeployed
end

function FoldingBipod.DeployedBipodAdjustStats(weapon)
    if not weapon then return end
    StatsFactory.ReapplyAllModifiers(weapon)
end

function FoldingBipod.SwapBipodAttachment(weapon, partType, newItemType)
    if not weapon or not partType or not newItemType then return end

    local currentPart = weapon:getWeaponPart(partType)
    if currentPart then
        weapon:detachWeaponPart(currentPart)
    end

    local newPart = instanceItem(newItemType)
    if newPart and instanceof(newPart, "WeaponPart") then
        weapon:attachWeaponPart(newPart, true)
    end
end

function FoldingBipod.SwapBipodVisual(weapon, deployed)
    if not weapon then return end

    local entry = FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()]
    if not entry then return end

    if entry.attachmentSets then
        local att = FoldingBipod.GetInstalledBipodAttachments(weapon) or entry.attachmentSets[1]
        local itemType = deployed and att.deployed or att.folded
        FoldingBipod.SwapBipodAttachment(weapon, att.partType, itemType)
    elseif entry.models then
        local newSprite = deployed and entry.models.deployed or entry.models.folded
        weapon:setWeaponSprite(newSprite)
    end
end

function FoldingBipod.ToggleDeployBipod(weapon)
    if not weapon then return end
    if not FoldingBipod.HasFoldableBipod(weapon) then return end
    if not FoldingBipod.IsBipodInstalled(weapon) then return end

    local newDeployed = not FoldingBipod.IsBipodDeployed(weapon)
    weapon:getModData().BipodDeployed = newDeployed
    FoldingBipod.SwapBipodVisual(weapon, newDeployed)
    FoldingBipod.DeployedBipodAdjustStats(weapon)
end

function FoldingBipod.SetBipodDeployed(weapon, deployed)
    if not weapon then return end
    if not FoldingBipod.HasFoldableBipod(weapon) then return end
    if not FoldingBipod.IsBipodInstalled(weapon) then return end

    weapon:getModData().BipodDeployed = deployed
    FoldingBipod.SwapBipodVisual(weapon, deployed)
    FoldingBipod.DeployedBipodAdjustStats(weapon)
end

function FoldingBipod.RestoreDeployedBipodState(weapon)
    if not weapon then return end
    if not FoldingBipod.HasFoldableBipod(weapon) then return end

    local md = weapon:getModData()
    local entry = FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()]
    local firstUse = md.BipodDeployed == nil
    if firstUse then
        md.BipodDeployed = ((entry.initialState or "folded") == "deployed")
    end
    if not FoldingBipod.IsBipodInstalled(weapon) then
        local slotFree = weapon:getWeaponPart(entry.attachmentSets[1].partType) == nil
        if not (firstUse and slotFree) then
            FoldingBipod.DeployedBipodAdjustStats(weapon)
            return
        end
    end
    md.BipodDeployed = FoldingBipod.IsBipodDeployed(weapon)
    FoldingBipod.SwapBipodVisual(weapon, md.BipodDeployed)
    FoldingBipod.DeployedBipodAdjustStats(weapon)
end

-------------------------------------------------
-- Register modifier layer with StatsFactory
-------------------------------------------------
local function getModifiers(weapon)
    local entry = FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()]
    if not entry or not entry.modifiers then return nil end
    if not FoldingBipod.IsBipodInstalled(weapon) then return nil end
    local state = FoldingBipod.IsBipodDeployed(weapon) and "deployed" or "folded"
    return entry.modifiers[state]
end

StatsFactory.RegisterModifierLayer(
    "FoldingBipod", getModifiers, FoldingBipod.RestoreStats, FoldingBipod.HasFoldableBipod
)

return FoldingBipod
