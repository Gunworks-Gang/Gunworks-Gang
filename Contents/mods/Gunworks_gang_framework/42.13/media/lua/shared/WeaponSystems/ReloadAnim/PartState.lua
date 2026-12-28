-- Keeps the cosmetic parts of a gun (flint, hammer, ramrod) matching its ammo, except during a reload.
--
-- The server owns the parts but has no player tick, so each client asks it to update its own gun.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
require("WeaponSystems/ReloadAnim/Visuals")
require("WeaponSystems/ReloadAnim/Props")
local PartReconcile = require("WeaponSystems/Utils/PartReconcile")

---@param gun       HandWeapon
---@param character IsoGameCharacter
---@param spec      GunworksReloadAmmoPartSpec
---@return boolean
local function reconcileAmmoKeyedPart(gun, character, spec)
    local desired = spec.unloaded
    if gun:getCurrentAmmoCount() > 0 then
        desired = spec.loaded
    end

    local current = gun:getWeaponPart(spec.partType)
    if current and current:getFullType() == desired then
        return false
    end

    return ReloadAnim.attachVisualPart(character, gun, desired)
end

---@param gun       HandWeapon
---@param character IsoGameCharacter
---@param list      GunworksReloadAmmoPartSpec[]
---@return boolean
local function reconcileAmmoParts(gun, character, list)
    local changed = false
    for i = 1, #list do
        changed = reconcileAmmoKeyedPart(gun, character, list[i]) or changed
    end
    return changed
end

---@param gun       HandWeapon
---@param character IsoGameCharacter
---@param ensure    string[]
---@return boolean
local function reconcileEnsuredParts(gun, character, ensure)
    local changed = false
    for i = 1, #ensure do
        if ReloadAnim.attachVisualPart(character, gun, ensure[i]) then
            changed = true
        end
    end

    return changed
end

--- Clients do it too, so the ramrod does not stay in the hand until the server answers.
---@param character IsoGameCharacter | nil
---@param gun       HandWeapon | nil
function ReloadAnim.restoreWeaponParts(character, gun)
    if not character or not instanceof(gun, "HandWeapon") then
        return
    end

    local handler = ReloadAnim.GetHandlerForGun(gun)
    local profile = handler and handler.partState
    if not profile then
        return
    end

    local changed = false
    if profile.ensure then
        changed = reconcileEnsuredParts(gun, character, profile.ensure)
    end

    if profile.ammoParts then
        changed = reconcileAmmoParts(gun, character, profile.ammoParts) or changed
    end

    if not changed then
        return
    end

    character:resetEquippedHandsModels()
    if isClient() then
        return
    end
    syncHandWeaponFields(character, gun)
end

---@param action ISBaseTimedAction
function ReloadAnim.restoreReloadPartState(action)
    if not action or not action.character then
        return
    end

    local character = action.character

    if isClient() then
        local locations = { ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION, ReloadAnim.RELOAD_HAND_ATTACH_LOCATION }
        local dropped = false
        for i = 1, #locations do
            local held = character:getAttachedItem(locations[i])
            if held then
                character:removeAttachedItem(held)
                dropped = true
            end
        end
        if dropped then
            character:resetEquippedHandsModels()
        end
    end

    ReloadAnim.clearOffHandProp(character)

    local handler = ReloadAnim.getHandlerForAction(action)
    ReloadAnim.restoreWeaponParts(character, ReloadAnim.resolveActionGun(action, handler, true))
end

---@param gun  HandWeapon
---@param spec GunworksReloadAmmoPartSpec
---@nodiscard
---@return string
local function desiredAmmoKeyedPart(gun, spec)
    if gun:getCurrentAmmoCount() > 0 then
        return spec.loaded
    end
    return spec.unloaded
end

---@param gun  HandWeapon
---@param list GunworksReloadAmmoPartSpec[]
---@nodiscard
---@return string[]
local function desiredAmmoParts(gun, list)
    local desired = {}
    for i = 1, #list do
        desired[i] = desiredAmmoKeyedPart(gun, list[i])
    end
    return desired
end

---@param gun     HandWeapon
---@param profile GunworksReloadPartStateProfile
---@nodiscard
---@return boolean
local function needsReconcile(gun, profile)
    if profile.ammoParts then
        for i = 1, #profile.ammoParts do
            local spec = profile.ammoParts[i]
            local current = gun:getWeaponPart(spec.partType)
            if not current or current:getFullType() ~= desiredAmmoKeyedPart(gun, spec) then
                return true
            end
        end
    end

    if profile.ensure then
        for i = 1, #profile.ensure do
            if not ReloadAnim.getWeaponPartByItemType(gun, profile.ensure[i]) then
                return true
            end
        end
    end

    return false
end

--- Clients only ask the server. Changing the parts here too would stop the requests early.
---@param player IsoPlayer | nil
local function reconcilePartsForPlayer(player)
    if not player then
        return
    end

    local gun = player:getPrimaryHandItem()
    if not instanceof(gun, "HandWeapon") then
        return
    end

    local handler = ReloadAnim.GetHandlerForGun(gun)
    local profile = handler and handler.partState
    if not profile then
        return
    end

    if player:getVariableString("PerformingAction") == "Reload" then
        return
    end

    ReloadAnim.clearOffHandProp(player)

    if isClient() then
        if needsReconcile(gun, profile) then
            sendClientCommand(player, "SWMG", "reconcileParts", { gunId = gun:getID() })
        end
        return
    end

    local changed = false
    if profile.ammoParts then
        changed = reconcileAmmoParts(gun, player, profile.ammoParts)
    end

    if profile.ensure then
        changed = reconcileEnsuredParts(gun, player, profile.ensure) or changed
    end

    if not changed then
        return
    end

    player:resetEquippedHandsModels()
    syncHandWeaponFields(player, gun)
end

--- Returns the parts to send to the other players.
---@param player IsoPlayer
---@param gun    HandWeapon | nil
---@nodiscard
---@return { ammoParts: string[] | nil, ensure: string[] | nil } | nil
function ReloadAnim.reconcileServerParts(player, gun)
    if not instanceof(gun, "HandWeapon") then
        return nil
    end

    local handler = ReloadAnim.GetHandlerForGun(gun)
    local profile = handler and handler.partState
    if not profile then
        return nil
    end

    if profile.ammoParts then
        reconcileAmmoParts(gun, player, profile.ammoParts)
    end
    if profile.ensure then
        reconcileEnsuredParts(gun, player, profile.ensure)
    end

    player:resetEquippedHandsModels()

    return {
        ammoParts = profile.ammoParts and desiredAmmoParts(gun, profile.ammoParts) or nil,
        ensure = profile.ensure,
    }
end

---@param character IsoGameCharacter | nil
---@param gun       HandWeapon | nil
---@param ammoParts string[] | nil
---@param ensure    string[] | nil
function ReloadAnim.applyRemotePartState(character, gun, ammoParts, ensure)
    if not character or not instanceof(gun, "HandWeapon") then
        return
    end

    local changed = false
    if ammoParts then
        for i = 1, #ammoParts do
            if ammoParts[i] and ammoParts[i] ~= "" then
                changed = ReloadAnim.attachVisualPart(character, gun, ammoParts[i]) or changed
            end
        end
    end

    if ensure then
        for i = 1, #ensure do
            changed = ReloadAnim.attachVisualPart(character, gun, ensure[i]) or changed
        end
    end

    if changed then
        character:resetEquippedHandsModels()
    end
end

PartReconcile.register("reload-parts", 10, reconcilePartsForPlayer)

return ReloadAnim
