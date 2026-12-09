local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local FoldingStock = {}

-------------------------------------------------
-- weaponType -> { modifiers, models?, attachments?, initialState? }
-- modifiers:    { folded = { ... }, deployed = { ... } }  (each key is optional)
--              StatsFactory modifier functions applied in the matching state.
-- initialState: "folded" (default) | "deployed"  — state on first use (no saved ModData)
-- removable:    false (default) | true — the stock part can be taken off the weapon; the stock
--              only folds/unfolds while its folded or deployed part sits in attachments.partType,
--              and the installed part decides the state. Attachments mode only.
--
-- Visual mode (pick ONE):
--   models:      { deployed = "SPRITE_NAME", folded = "SPRITE_NAME" }
--   attachments: { partType = "stock", deployed = "MyMod.StockOpen", folded = "MyMod.StockClosed" }
-------------------------------------------------
FoldingStock.WeaponsWithFoldableStock = {}

-------------------------------------------------
-- Restore Stats: set of stat names stock modifiers may modify.
-- Content mods populate this via FoldingStock.RegisterRestoreStats.
-------------------------------------------------
FoldingStock.RestoreStats = {}

--- Declare which stats stock profiles may modify.
---@param statNames string[] e.g. { "ReloadTime", ... }
function FoldingStock.RegisterRestoreStats(statNames)
    for _, name in ipairs(statNames) do
        FoldingStock.RestoreStats[name] = true
    end
end

-------------------------------------------------
-- Registration API for modders
-------------------------------------------------

--- Register a weapon as having a foldable stock
---@param weaponType string e.g. "MyMod.MyAK"
---@param entry      table  { modifiers = { folded = { ... }?, deployed = { ... }? }, models = { ... }?, attachments = { ... }?, initialState = "folded"|"deployed"?, removable = boolean? }
function FoldingStock.RegisterWeapon(weaponType, entry)
    FoldingStock.WeaponsWithFoldableStock[weaponType] = entry
end

function FoldingStock.RegisterMultipleWeapons(entriesTable)
    if not entriesTable then return end

    for weaponType, entry in pairs(entriesTable) do
        FoldingStock.RegisterWeapon(weaponType, entry)
    end
end

-------------------------------------------------
-- Core functions
-------------------------------------------------

function FoldingStock.HasFoldableStock(weapon)
    if not weapon then return false end
    return FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()] ~= nil
end

--- True when the weapon's folding stock is on the gun. Stocks not registered as
--- removable are always installed.
function FoldingStock.IsStockInstalled(weapon)
    if not weapon then return false end
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    if not entry then return false end
    if not entry.removable or not entry.attachments then return true end

    local part = weapon:getWeaponPart(entry.attachments.partType)
    if not part then return false end
    local partType = part:getFullType()
    return partType == entry.attachments.folded or partType == entry.attachments.deployed
end

function FoldingStock.IsStockFolded(weapon)
    if not weapon then return false end
    local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
    if entry and entry.removable and entry.attachments and FoldingStock.IsStockInstalled(weapon) then
        return weapon:getWeaponPart(entry.attachments.partType):getFullType() == entry.attachments.folded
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

    if entry.attachments then
        local att = entry.attachments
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
    if md.StockFolded == nil then
        local entry = FoldingStock.WeaponsWithFoldableStock[weapon:getFullType()]
        local initial = entry and entry.initialState or "folded"
        md.StockFolded = (initial == "folded")
    elseif not FoldingStock.IsStockInstalled(weapon) then
        FoldingStock.FoldedStockAdjustStats(weapon)
        return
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
