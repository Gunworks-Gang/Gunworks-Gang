-- Animation events for the props held during a reload:
--
--   gwSetProp        item in the off-hand, empty to clear it
--   gwSetHandProp    item in the right hand, empty to clear it
--   gwPartToHand     moves a part from the gun to the off-hand
--   gwPartToGun      moves it back
--   attachToHand     magazine or round being loaded, in the off-hand
--   detachFromHand   clears the off-hand
--
-- Put detachFromHand on the InsertMag frame when loading, and attachToHand when unloading.
--
-- The props are real items, so in multiplayer the client asks the server for them.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
require("WeaponSystems/ReloadAnim/Visuals")
local Magazine = require("WeaponSystems/Utils/Magazine")
local Ammo = require("WeaponSystems/Utils/Ammo")

ReloadAnim.PROP_SET_EVENT = "gwSetProp"
ReloadAnim.PROP_SET_HAND_EVENT = "gwSetHandProp"
ReloadAnim.PART_TO_HAND_EVENT = "gwPartToHand"
ReloadAnim.PART_TO_GUN_EVENT = "gwPartToGun"
ReloadAnim.ATTACH_TO_HAND_EVENT = "attachToHand"
ReloadAnim.DETACH_FROM_HAND_EVENT = "detachFromHand"

local HAND_EVENTS = {
    [string.lower(ReloadAnim.ATTACH_TO_HAND_EVENT)] = "attach",
    [string.lower(ReloadAnim.DETACH_FROM_HAND_EVENT)] = "detach",
}

---@param event string | nil
---@nodiscard
---@return string | nil
function ReloadAnim.handEventKind(event)
    return event and HAND_EVENTS[string.lower(event)] or nil
end

local PROP_EVENTS = {
    [ReloadAnim.PROP_SET_EVENT] = true,
    [ReloadAnim.PROP_SET_HAND_EVENT] = true,
    [ReloadAnim.PART_TO_HAND_EVENT] = true,
    [ReloadAnim.PART_TO_GUN_EVENT] = true,
}

---@param event string
---@return string
local function slotForEvent(event)
    if event == ReloadAnim.PROP_SET_HAND_EVENT then
        return ReloadAnim.RELOAD_HAND_ATTACH_LOCATION
    end
    return ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION
end

---@param event string | nil
---@nodiscard
---@return boolean
function ReloadAnim.isPropEvent(event)
    return event ~= nil and PROP_EVENTS[event] == true
end

---@param gun      HandWeapon | nil
---@param itemType string
---@nodiscard
---@return boolean
local function isGunMagazineType(gun, itemType)
    if not gun or not instanceof(gun, "HandWeapon") then
        return false
    end
    if gun:getMagazineType() == itemType then
        return true
    end
    local list = Magazine.GetMagazineTypesForGun(gun)
    if list then
        for i = 1, #list do
            if list[i] == itemType then
                return true
            end
        end
    end
    return false
end

---@param gun      HandWeapon | nil
---@param itemType string
---@nodiscard
---@return boolean
local function isGunAmmoType(gun, itemType)
    if not gun or not instanceof(gun, "HandWeapon") then
        return false
    end
    local ammoType = gun:getAmmoType()
    if ammoType and ammoType:getItemKey() == itemType then
        return true
    end
    local family = Ammo.GetFamilyForItem(gun)
    local list = family and Ammo.GetBulletTypesForFamily(family)
    if list then
        for i = 1, #list do
            if list[i] == itemType then
                return true
            end
        end
    end
    return false
end

--- The ammo chosen for this reload, the next bullet or the default ammo.
---@param action  ISBaseTimedAction
---@param handler GunworksReloadAnimHandler | nil
---@nodiscard
---@return string | nil
function ReloadAnim.resolveReloadRoundItem(action, handler)
    local override = action.ammoTypeOverride
    if override and override ~= "" then
        return override
    end

    local bullets = action.bullets
    if bullets and not bullets:isEmpty() then
        local bullet = bullets:get(0)
        local bulletType = bullet and bullet:getFullType()
        if bulletType and bulletType ~= "" then
            return bulletType
        end
    end

    local gun = ReloadAnim.resolveActionGun(action, handler, true)
    local ammoType = gun and gun:getAmmoType()
    return ammoType and ammoType:getItemKey() or nil
end

---@param action  ISBaseTimedAction
---@param handler GunworksReloadAnimHandler
---@nodiscard
---@return string | nil
local function resolveHandItem(action, handler)
    if ReloadAnim.isNonMagArchetype(handler.archetype) then
        return ReloadAnim.resolveReloadRoundItem(action, handler) or handler.magItem
    end
    return ReloadAnim.resolveReloadMagItem(action, handler)
end

--- Stops clients from creating any item they want.
---@param handler  GunworksReloadAnimHandler | nil
---@param itemType string | nil
---@param gun      HandWeapon | nil
---@nodiscard
---@return boolean
function ReloadAnim.isAllowedPropValue(handler, itemType, gun)
    if not itemType or itemType == "" then
        return true
    end

    if handler and handler.magItem == itemType then
        return true
    end
    if isGunMagazineType(gun, itemType) then
        return true
    end
    if handler and ReloadAnim.isNonMagArchetype(handler.archetype) and isGunAmmoType(gun, itemType) then
        return true
    end

    local profile = handler and handler.partState
    if not profile then
        return false
    end

    if profile.ammoParts then
        for i = 1, #profile.ammoParts do
            local spec = profile.ammoParts[i]
            if itemType == spec.loaded or itemType == spec.unloaded then
                return true
            end
        end
    end

    if profile.ensure then
        for i = 1, #profile.ensure do
            if profile.ensure[i] == itemType then
                return true
            end
        end
    end

    if profile.props then
        for i = 1, #profile.props do
            if profile.props[i] == itemType then
                return true
            end
        end
    end

    return false
end

--- getAttachedItem can lose the prop in multiplayer, and one left in the inventory is a free round.
local trackedProps = {}

---@param character IsoGameCharacter
---@param location  string
---@return boolean
local function removeProp(character, location)
    local attached = character:getAttachedItem(location)
    local byChar = trackedProps[character]
    local item = attached or (byChar and byChar[location])
    if not item then
        return false
    end

    if attached then
        character:removeAttachedItem(attached)
    end
    sendAttachedItem(character, location, nil)

    local inventory = character:getInventory()
    inventory:Remove(item)
    sendRemoveItemFromContainer(inventory, item)

    if byChar then
        byChar[location] = nil
    end
    return true
end

--- Never on a multiplayer client, because the prop is a real item.
---@param character IsoGameCharacter
---@param location  string
---@param itemType  string | nil
---@return boolean
local function applyProp(character, location, itemType)
    if not ReloadAnim.hasAttachLocation(character, location) then
        return false
    end

    local changed = removeProp(character, location)
    if not itemType or itemType == "" then
        if changed then
            character:resetEquippedHandsModels()
        end
        return changed
    end

    local inventory = character:getInventory()
    local item = inventory:AddItem(itemType)
    if not item then
        return changed
    end

    local byChar = trackedProps[character]
    if not byChar then
        byChar = {}
        trackedProps[character] = byChar
    end
    byChar[location] = item

    sendAddItemToContainer(inventory, item)
    character:setAttachedItem(location, item)
    sendAttachedItem(character, location, item)
    character:resetEquippedHandsModels()
    return true
end

--- Clears the right hand too.
---@param character IsoGameCharacter | nil
function ReloadAnim.clearOffHandProp(character)
    if not character then
        return
    end

    if isClient() then
        sendClientCommand(character, "SWMG", "reloadProp", { event = ReloadAnim.PROP_SET_EVENT, value = "" })
        sendClientCommand(character, "SWMG", "reloadProp", { event = ReloadAnim.PROP_SET_HAND_EVENT, value = "" })
        return
    end

    applyProp(character, ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION, "")
    applyProp(character, ReloadAnim.RELOAD_HAND_ATTACH_LOCATION, "")
end

---@param character IsoGameCharacter
---@param gun       HandWeapon | nil
---@param event     string
---@param value     string | nil
function ReloadAnim.applyPropEvent(character, gun, event, value)
    if event == ReloadAnim.PROP_SET_EVENT or event == ReloadAnim.PROP_SET_HAND_EVENT then
        applyProp(character, slotForEvent(event), value)
        return
    end

    if not instanceof(gun, "HandWeapon") or not value or value == "" then
        return
    end

    local offHand = ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION
    local changed = false
    if event == ReloadAnim.PART_TO_HAND_EVENT then
        changed = ReloadAnim.detachVisualPart(character, gun, value)
        applyProp(character, offHand, value)
    elseif event == ReloadAnim.PART_TO_GUN_EVENT then
        applyProp(character, offHand, "")
        changed = ReloadAnim.attachVisualPart(character, gun, value)
    else
        return
    end

    if not changed then
        return
    end

    character:resetEquippedHandsModels()
    syncHandWeaponFields(character, gun)
end

--- The game already sends the prop. Attaching a local copy makes it invisible.
---@param character IsoGameCharacter | nil
---@param gun       HandWeapon | nil
---@param event     string
---@param value     string | nil
function ReloadAnim.applyRemotePropEvent(character, gun, event, value)
    if not character then
        return
    end

    if event == ReloadAnim.PROP_SET_EVENT or event == ReloadAnim.PROP_SET_HAND_EVENT then
        if value and value ~= "" then
            return
        end

        local location = (event == ReloadAnim.PROP_SET_HAND_EVENT) and ReloadAnim.RELOAD_HAND_ATTACH_LOCATION
            or ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION

        local current = character:getAttachedItem(location)
        if current then
            character:removeAttachedItem(current)
            character:resetEquippedHandsModels()
        end
        return
    end

    if not instanceof(gun, "HandWeapon") or not value or value == "" then
        return
    end

    local changed = false
    if event == ReloadAnim.PART_TO_HAND_EVENT then
        changed = ReloadAnim.detachVisualPart(character, gun, value)
    elseif event == ReloadAnim.PART_TO_GUN_EVENT then
        changed = ReloadAnim.attachVisualPart(character, gun, value)
    end

    if changed then
        character:resetEquippedHandsModels()
    end
end

--- The game does not send attached items to their own player.
---@param character IsoGameCharacter | nil
---@param itemId    number | nil
---@param location  string | nil
function ReloadAnim.applyOwnerProp(character, itemId, location)
    if not character then
        return
    end

    location = location or ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION

    if not itemId then
        local current = character:getAttachedItem(location)
        if current then
            character:removeAttachedItem(current)
            character:resetEquippedHandsModels()
        end
        return
    end

    local item = character:getInventory():getItemWithIDRecursiv(itemId)
    if not item then
        return
    end

    character:setAttachedItem(location, item)
    character:resetEquippedHandsModels()
end

--- For reloads that end before detachFromHand.
---@param action ISBaseTimedAction | nil
function ReloadAnim.clearActionHandProp(action)
    if not action or not action._gwHandProp then
        return
    end
    action._gwHandProp = nil

    local character = action.character
    if not character then
        return
    end

    if isClient() then
        local held = character:getAttachedItem(ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION)
        if held then
            character:removeAttachedItem(held)
            character:resetEquippedHandsModels()
        end
    end
    ReloadAnim.clearOffHandProp(character)
end

---@param action    ISBaseTimedAction
---@param handler   GunworksReloadAnimHandler | nil
---@param event     string
---@param parameter string
---@return boolean
function ReloadAnim.handlePropAnimEvent(action, handler, event, parameter)
    local handKind = ReloadAnim.handEventKind(event)
    if handKind == "attach" then
        local value = parameter
        if (not value or value == "") and handler then
            value = resolveHandItem(action, handler)
        end
        if not value or value == "" then
            return true
        end
        event, parameter = ReloadAnim.PROP_SET_EVENT, value
        action._gwHandProp = true
    elseif handKind == "detach" then
        event, parameter = ReloadAnim.PROP_SET_EVENT, ""
        action._gwHandProp = nil
    end

    if not PROP_EVENTS[event] then
        return false
    end

    local character = action.character
    if not character then
        return false
    end

    local gun = ReloadAnim.resolveActionGun(action, handler, true)
    if isClient() then
        sendClientCommand(character, "SWMG", "reloadProp", {
            gunId = gun and gun:getID(),
            event = event,
            value = parameter or "",
        })
        return true
    end

    ReloadAnim.applyPropEvent(character, gun, event, parameter)
    return true
end

return ReloadAnim
