local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local FoldingStock = {}

FoldingStock.WeaponsWithFoldableStock = {}

FoldingStock.RestoreStats = {}

--- Every stat that a stock can change has to be here, to restore its base value.
---@param statNames string[]
function FoldingStock.RegisterRestoreStats(statNames)
    for _, name in ipairs(statNames) do
        FoldingStock.RestoreStats[name] = true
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
function FoldingStock.RegisterWeapon(weaponType, entry)
    local sets = entry.multipleAttachments
    if sets and sets.partType then
        sets = { sets }
    end
    entry.attachmentSets = sets or (entry.attachments and { entry.attachments }) or nil
    FoldingStock.WeaponsWithFoldableStock[weaponType] = entry
end

function FoldingStock.RegisterMultipleWeapons(entriesTable)
    if not entriesTable then return end

    for weaponType, entry in pairs(entriesTable) do
        FoldingStock.RegisterWeapon(weaponType, entry)
    end
end

function FoldingStock.HasFoldableStock(weapon)
    if not weapon then return false end
    return FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()] ~= nil
end

--- The attachments with a part on the weapon, or nil.
function FoldingStock.GetInstalledStockAttachments(weapon)
    if not weapon then return nil end
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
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
function FoldingStock.IsStockInstalled(weapon)
    if not weapon then return false end
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    if not entry then return false end
    if not entry.removable or not entry.attachmentSets then return true end
    return FoldingStock.GetInstalledStockAttachments(weapon) ~= nil
end

function FoldingStock.IsStockFolded(weapon)
    if not weapon then return false end
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    if entry and entry.removable then
        local att = FoldingStock.GetInstalledStockAttachments(weapon)
        if att then
            return weapon:getWeaponPart(att.partType):getFullType() == att.folded
        end
    end
    return weapon:getModData().StockFolded
end

function FoldingStock.FoldedStockAdjustStats(weapon)
    if not weapon then return end
    StatsFactory.ReapplyAllModifiers(weapon)
end

function FoldingStock.SwapStockAttachment(weapon, partType, newItemType)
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

function FoldingStock.SwapStockVisual(weapon, folded)
    if not weapon then return end

    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    if not entry then return end

    if entry.attachmentSets then
        local att = FoldingStock.GetInstalledStockAttachments(weapon) or entry.attachmentSets[1]
        local itemType = folded and att.folded or att.deployed
        FoldingStock.SwapStockAttachment(weapon, att.partType, itemType)
    elseif entry.models then
        local newSprite = folded and entry.models.folded or entry.models.deployed
        weapon:setWeaponSprite(newSprite)
    end
end

function FoldingStock.ToggleFoldStock(weapon)
    if not weapon then return end
    if not FoldingStock.HasFoldableStock(weapon) then return end
    if not FoldingStock.IsStockInstalled(weapon) then return end

    local newFolded = not FoldingStock.IsStockFolded(weapon)
    weapon:getModData().StockFolded = newFolded
    FoldingStock.SwapStockVisual(weapon, newFolded)
    FoldingStock.FoldedStockAdjustStats(weapon)
end

function FoldingStock.SetStockFolded(weapon, folded)
    if not weapon then return end
    if not FoldingStock.HasFoldableStock(weapon) then return end
    if not FoldingStock.IsStockInstalled(weapon) then return end

    weapon:getModData().StockFolded = folded
    FoldingStock.SwapStockVisual(weapon, folded)
    FoldingStock.FoldedStockAdjustStats(weapon)
end

function FoldingStock.RestoreFoldedStockState(weapon)
    if not weapon then return end
    if not FoldingStock.HasFoldableStock(weapon) then return end

    local md = weapon:getModData()
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    local firstUse = md.StockFolded == nil
    if firstUse then
        md.StockFolded = ((entry.initialState or "folded") == "folded")
    end
    if not FoldingStock.IsStockInstalled(weapon) then
        local slotFree = weapon:getWeaponPart(entry.attachmentSets[1].partType) == nil
        if not (firstUse and slotFree) then
            FoldingStock.FoldedStockAdjustStats(weapon)
            return
        end
    end
    md.StockFolded = FoldingStock.IsStockFolded(weapon)
    FoldingStock.SwapStockVisual(weapon, md.StockFolded)
    FoldingStock.FoldedStockAdjustStats(weapon)
end

-------------------------------------------------
-- Register modifier layer with StatsFactory
-------------------------------------------------
local function getModifiers(weapon)
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    if not entry or not entry.modifiers then return nil end
    if not FoldingStock.IsStockInstalled(weapon) then return nil end
    local state = FoldingStock.IsStockFolded(weapon) and "folded" or "deployed"
    return entry.modifiers[state]
end

StatsFactory.RegisterModifierLayer(
    "FoldingStock", getModifiers, FoldingStock.RestoreStats, FoldingStock.HasFoldableStock
)

return FoldingStock
