local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local FoldingBipod = {}

-------------------------------------------------
-- Single source of truth: weaponType -> { modifiers, models?, attachments?, initialState? }
-- modifiers:    { folded = { ... }, deployed = { ... } }  (each key is optional)
--              StatsFactory modifier functions applied in the matching state.
-- initialState: "folded" (default) | "deployed"  — state on first use (no saved ModData)
-- removable:    false (default) | true — the bipod part can be taken off the weapon; the bipod
--              only folds/deploys while one of its folded or deployed parts sits in its partType,
--              and the installed part decides the state. Attachments modes only.
--
-- Visual mode (pick ONE):
--   models:              { folded = "SPRITE_NAME", deployed = "SPRITE_NAME" }
--   attachments:         { partType = "bipod", folded = "MyMod.BipodFolded", deployed = "MyMod.BipodDeployed" }
--   multipleAttachments: { { partType, folded, deployed }, { partType, folded, deployed }, ... }
--                        every compatible bipod; the installed one folds/deploys within its own
--                        set, the first set is the default when none is installed.
-------------------------------------------------
FoldingBipod.WeaponsWithFoldableBipod = {}

-------------------------------------------------
-- Restore Stats: set of stat names bipod modifiers may modify.
-- Content mods populate this via FoldingBipod.RegisterRestoreStats.
-------------------------------------------------
FoldingBipod.RestoreStats = {}

--- Declare which stats bipod profiles may modify.
---@param statNames string[] e.g. { "RecoilDelay", "SwingTime", ... }
function FoldingBipod.RegisterRestoreStats(statNames)
    for _, name in ipairs(statNames) do
        FoldingBipod.RestoreStats[name] = true
    end
end

-------------------------------------------------
-- Registration API for modders
-------------------------------------------------

--- Register a weapon as having a foldable bipod
---@param weaponType string e.g. "MyMod.MyLMG"
---@param entry      table  { modifiers = { folded = { ... }?, deployed = { ... }? }, models = { ... }?, attachments = { ... }?, multipleAttachments = { { ... }, ... }?, initialState = "folded"|"deployed"?, removable = boolean? }
function FoldingBipod.RegisterWeapon(weaponType, entry)
    local sets = entry.multipleAttachments
    if sets and sets.partType then sets = { sets } end
    entry.attachmentSets = sets or (entry.attachments and { entry.attachments }) or nil
    FoldingBipod.WeaponsWithFoldableBipod[weaponType] = entry
end

function FoldingBipod.RegisterMultipleWeapons(entriesTable)
    if not entriesTable then return end

    for weaponType, entry in pairs(entriesTable) do
        FoldingBipod.RegisterWeapon(weaponType, entry)
    end
end

-------------------------------------------------
-- Core functions
-------------------------------------------------

function FoldingBipod.HasFoldableBipod(weapon)
    if not weapon then return false end
    return FoldingBipod.WeaponsWithFoldableBipod[weapon:getFullType()] ~= nil
end

--- The attachments set whose folded or deployed part is on the weapon, or nil.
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

--- True when the weapon's folding bipod is on the gun. Bipods not registered as
--- removable are always installed.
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
