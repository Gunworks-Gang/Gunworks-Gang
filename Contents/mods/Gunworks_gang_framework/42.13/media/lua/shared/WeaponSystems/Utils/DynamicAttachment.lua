local StatsFactory = require("WeaponSystems/Utils/StatsFactory")

local DynamicAttachment = {}

-------------------------------------------------
-- Registry: attachmentFullType -> partnerFullType
-- Bidirectional – registering a pair adds both directions.
-------------------------------------------------
DynamicAttachment.AttachmentPairs = {}

--- Parts that swap with each other, such as an open and a folded bipod.
---@param attachmentA string
---@param attachmentB string
function DynamicAttachment.RegisterPair(attachmentA, attachmentB)
    DynamicAttachment.AttachmentPairs[attachmentA] = attachmentB
    DynamicAttachment.AttachmentPairs[attachmentB] = attachmentA
end

-------------------------------------------------
-- Query helpers
-------------------------------------------------
---@param weapon HandWeapon
---@return string | nil partnerType, string | nil partType, WeaponPart | nil currentPart
function DynamicAttachment.GetSwappableAttachment(weapon)
    if not weapon then return nil end

    local parts = weapon:getAllWeaponParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part then
            local fullType = part:getFullType()
            local partner = DynamicAttachment.AttachmentPairs[fullType]
            if partner then
                return partner, part:getPartType(), part
            end
        end
    end
    return nil
end

---@param weapon HandWeapon
---@return boolean
function DynamicAttachment.HasSwappableAttachment(weapon)
    return DynamicAttachment.GetSwappableAttachment(weapon) ~= nil
end

function DynamicAttachment.DeployedBipodAdjustStats(weapon)
    if not weapon then return end
    StatsFactory.ReapplyAllModifiers(weapon)
end

---@param weapon HandWeapon
function DynamicAttachment.SwapAttachment(weapon)
    if not weapon then return end

    local partnerType, partType, currentPart = DynamicAttachment.GetSwappableAttachment(weapon)
    if not partnerType or not partType then return end

    if currentPart then
        weapon:detachWeaponPart(currentPart)
    end

    local newPart = instanceItem(partnerType)
    if newPart and instanceof(newPart, "WeaponPart") then
        weapon:attachWeaponPart(newPart, true)
    end
    DynamicAttachment.DeployedBipodAdjustStats(weapon)
end

return DynamicAttachment
