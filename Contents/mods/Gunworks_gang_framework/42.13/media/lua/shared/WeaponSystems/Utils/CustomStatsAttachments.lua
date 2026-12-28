local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local CustomStatsAttachments = {}

-------------------------------------------------
-- Registry: partFullType -> { modifiers = { ... } }
-------------------------------------------------
CustomStatsAttachments.RegisteredParts = {}

-------------------------------------------------
-- Restore Stats: union of all stat names that registered
-------------------------------------------------
CustomStatsAttachments.RestoreStats = {}

-------------------------------------------------
-- Registration API
-------------------------------------------------
--- Every stat that a part can change has to be here, to restore its base value.
---@param statNames string[]
function CustomStatsAttachments.RegisterRestoreStats(statNames)
    for _, name in ipairs(statNames) do
        CustomStatsAttachments.RestoreStats[name] = true
    end
end

--- StatsFactory modifiers used while the part is installed.
---@param partFullType string
---@param modifiers    table
function CustomStatsAttachments.RegisterPart(partFullType, modifiers)
    CustomStatsAttachments.RegisteredParts[partFullType] = { modifiers = modifiers }
end

function CustomStatsAttachments.RegisterMultipleParts(partsTable)
    if not partsTable then return end

    for partFullType, modifiers in pairs(partsTable) do
        CustomStatsAttachments.RegisterPart(partFullType, modifiers)
    end
end

-------------------------------------------------
-- Modifier layer callback
-------------------------------------------------
--- True if the weapon has any registered part.
local function hasRegisteredPartAttached(weapon)
    local parts = weapon:getAllWeaponParts()
    if not parts then return false end

    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part and CustomStatsAttachments.RegisteredParts[part:getFullType()] then
            return true
        end
    end
    return false
end

--- Nil without registered parts.
local function getModifiers(weapon)
    local parts = weapon:getAllWeaponParts()
    if not parts then return nil end

    local combined = nil
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part then
            local entry = CustomStatsAttachments.RegisteredParts[part:getFullType()]
            if entry and entry.modifiers then
                if not combined then
                    combined = {}
                end
                for _, mod in ipairs(entry.modifiers) do
                    combined[#combined + 1] = mod
                end
            end
        end
    end

    if combined then
        weapon:getModData().GW_CustomStatsAttachmentEverActive = true
    end

    return combined
end

local function isApplicable(weapon)
    if not weapon then return false end
    if weapon:getModData().GW_CustomStatsAttachmentEverActive then return true end
    return hasRegisteredPartAttached(weapon)
end

-------------------------------------------------
-- Register with StatsFactory
-------------------------------------------------
StatsFactory.RegisterModifierLayer(
    "CustomStatsAttachments", getModifiers, CustomStatsAttachments.RestoreStats, isApplicable
)

return CustomStatsAttachments
