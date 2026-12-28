-- gwSetPart event: changes the part shown in a slot of the gun. The value is "<PartType>=<part item>", without
-- the item to remove the part.
--
-- Animation events only run for the player who reloads, so the server sends the change to everyone.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
require("WeaponSystems/ReloadAnim/Visuals")

ReloadAnim.PART_SWAP_EVENT = "gwSetPart"

---@param value string | nil
---@nodiscard
---@return string | nil partType, string fullType
function ReloadAnim.parsePartSwapValue(value)
    if not value or value == "" then
        return nil, ""
    end

    local eq = string.find(value, "=", 1, true)
    if not eq then
        return nil, ""
    end

    local partType = string.sub(value, 1, eq - 1)
    if partType == "" then
        return nil, ""
    end

    return partType, string.sub(value, eq + 1)
end

---@param event string | nil
---@nodiscard
---@return boolean
function ReloadAnim.isPartSwapEvent(event)
    return event == ReloadAnim.PART_SWAP_EVENT
end

--- The value comes from a client.
---@param gun      HandWeapon | nil
---@param partType string | nil
---@param fullType string | nil
---@nodiscard
---@return boolean
function ReloadAnim.isAllowedPartValue(gun, partType, fullType)
    if not instanceof(gun, "HandWeapon") or not partType or partType == "" then
        return false
    end

    if not fullType or fullType == "" then
        return true
    end

    local part = instanceItem(fullType)
    return part ~= nil and instanceof(part, "WeaponPart")
end

---@param character IsoGameCharacter | nil
---@param gun       HandWeapon | nil
---@param partType  string | nil
---@param fullType  string | nil
function ReloadAnim.applyPartSwapEvent(character, gun, partType, fullType)
    if not character or not instanceof(gun, "HandWeapon") or not partType or partType == "" then
        return
    end

    local changed = false
    if fullType and fullType ~= "" then
        changed = ReloadAnim.attachVisualPart(character, gun, fullType)
    else
        local current = gun:getWeaponPart(partType)
        if current then
            changed = ReloadAnim.detachVisualPart(character, gun, current:getFullType())
        end
    end

    if not changed then
        return
    end

    character:resetEquippedHandsModels()
    syncHandWeaponFields(character, gun)
end

---@param character IsoGameCharacter | nil
---@param gun       HandWeapon | nil
---@param partType  string | nil
---@param fullType  string | nil
function ReloadAnim.applyRemotePartSwapEvent(character, gun, partType, fullType)
    if not character or not instanceof(gun, "HandWeapon") or not partType or partType == "" then
        return
    end

    local changed = false
    if fullType and fullType ~= "" then
        changed = ReloadAnim.attachVisualPart(character, gun, fullType)
    else
        local current = gun:getWeaponPart(partType)
        if current then
            changed = ReloadAnim.detachVisualPart(character, gun, current:getFullType())
        end
    end

    if changed then
        character:resetEquippedHandsModels()
    end
end

---@param action    ISBaseTimedAction
---@param handler   GunworksReloadAnimHandler | nil
---@param event     string
---@param parameter string
---@nodiscard
---@return boolean
function ReloadAnim.handleGwSetPartAnimEvent(action, handler, event, parameter)
    if event ~= ReloadAnim.PART_SWAP_EVENT then
        return false
    end

    local character = action.character
    if not character then
        return false
    end

    local partType, fullType = ReloadAnim.parsePartSwapValue(parameter)
    if not partType then
        return true
    end

    local gun = ReloadAnim.resolveActionGun(action, handler, true)
    if isClient() then
        sendClientCommand(character, "SWMG", "gwSetPart", {
            gunId = gun and gun:getID(),
            partType = partType,
            value = fullType,
        })
        return true
    end

    ReloadAnim.applyPartSwapEvent(character, gun, partType, fullType)
    return true
end

return ReloadAnim
