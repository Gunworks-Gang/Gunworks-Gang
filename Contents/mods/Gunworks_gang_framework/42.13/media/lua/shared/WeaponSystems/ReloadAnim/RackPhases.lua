-- Racks in two strokes, for the open and close reload steps. The closing one racks, unless the round was loaded
-- by hand.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
local Ammo = require("WeaponSystems/Utils/Ammo")
local Animations = require("WeaponSystems/Utils/Animations")

ReloadAnim.RACK_PHASE_VARIABLE = "GunworksRackPhase"
ReloadAnim.RACK_PHASE_OPEN = "open"
ReloadAnim.RACK_PHASE_CLOSE = "close"

local BOLT_OPEN_KEY = "gunworksBoltOpen"
local HAND_CHAMBERED_KEY = "gunworksHandChambered"

local ROUND_EVENTS = { rackBullet = true, ejectCasing = true, chamberRound = true }

---@param gun HandWeapon | nil
---@nodiscard
---@return boolean
function ReloadAnim.isBoltOpen(gun)
    local modData = gun and gun:getModData()
    return modData ~= nil and modData[BOLT_OPEN_KEY] == true
end

--- Without this, the next weapon sync closes the bolt in the middle of the reload.
---@param action ISRackFirearm
function ReloadAnim.recordStrokeOnServer(action)
    local open = action.gunworksRackPhase == ReloadAnim.RACK_PHASE_OPEN
    if open ~= ReloadAnim.isBoltOpen(action.gun) then
        Animations.SetBoltStateServer(action.gun, open, "reload", action.gunworksRackPhase)
    end
end

--- A normal rack would take a round out of revolvers.
---@param action ISRackFirearm
---@nodiscard
---@return boolean
function ReloadAnim.closesWithoutChamber(action)
    return action.gunworksRackPhase == ReloadAnim.RACK_PHASE_CLOSE and not action.gun:haveChamber()
end

--- Vanilla start, but it works on empty guns and does not eject.
---@param action ISRackFirearm
function ReloadAnim.startOpeningStroke(action)
    local character = action.character
    if isClient() then
        action.gun = character:getInventory():getItemById(action.gun:getID())
    end
    action:setAnimVariable("isRacking", true)
    action:setAnimVariable("RackAiming", character:isAiming())
    if character:isAiming() then
        character:setAimingDelay(
            character:getAimingDelay() + action.gun:getAimingTime()
                    * (0.15 - character:getPerkLevel(Perks.Reloading) * 0.01)
        )
    end
    action:setOverrideHandModels(action.gun, nil)
    action:setActionAnim(CharacterActionAnims.Reload)
    character:reportEvent("EventReloading")
    action:initVars()
end

--- Only known by the server and in singleplayer.
---@param gun HandWeapon | nil
---@nodiscard
---@return boolean
function ReloadAnim.isHandChambered(gun)
    local modData = gun and gun:getModData()
    return modData ~= nil and modData[HAND_CHAMBERED_KEY] == true
end

---@param gun   HandWeapon | nil
---@param value boolean
function ReloadAnim.setHandChambered(gun, value)
    if not gun then
        return
    end
    gun:getModData()[HAND_CHAMBERED_KEY] = value and true or nil
end

---@param action ISRackFirearm
---@nodiscard
---@return boolean
function ReloadAnim.closesOverHandRound(action)
    return not isClient() and action.gunworksRackPhase == ReloadAnim.RACK_PHASE_CLOSE
        and ReloadAnim.isHandChambered(action.gun)
end

---@param event string
---@nodiscard
---@return boolean
function ReloadAnim.isRoundEvent(event)
    return ROUND_EVENTS[event] == true
end

--- The chambered round is the last one in AmmoList.
---@param action ISReloadWeaponAction
---@return boolean
function ReloadAnim.loadRoundIntoChamber(action)
    if isClient() then
        return false
    end
    local gun = action.gun
    local bullets = action.bullets
    if not gun:haveChamber() or gun:isRoundChambered() or not bullets or bullets:isEmpty() then
        return false
    end

    local bullet = bullets:get(0)
    bullets:remove(bullet)
    local inventory = action.character:getInventory()
    inventory:Remove(bullet)

    local modData = gun:getModData()
    local ammoList = modData.AmmoList or {}
    modData.AmmoList = ammoList
    ammoList[#ammoList + 1] = bullet:getFullType()

    gun:setRoundChambered(true)
    ReloadAnim.setHandChambered(gun, true)
    sendRemoveItemFromContainer(inventory, bullet)
    syncHandWeaponFields(action.character, gun)
    Ammo.SyncAmmoListToClient(action.character, gun)
    return true
end

return ReloadAnim
