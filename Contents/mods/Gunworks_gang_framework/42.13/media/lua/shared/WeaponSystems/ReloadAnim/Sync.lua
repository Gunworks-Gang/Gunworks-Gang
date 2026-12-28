-- The reload hooks do not run for other players, so each client sets everyone's reload animation here.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
local StackedMagazines = require("WeaponSystems/Utils/StackedMagazines")
-- Loaded first so our key events run after the vanilla ones.
require("TimedActions/ISReloadWeaponAction")

---@param character IsoGameCharacter | nil
---@param animId    string | nil
function ReloadAnim.setReloadAnimVar(character, animId)
    if not character or not animId then
        return
    end

    character:setVariable(ReloadAnim.ANIM_VARIABLE, animId)
end

---@param character IsoGameCharacter | nil
function ReloadAnim.clearReloadAnimVar(character)
    if not character then
        return
    end

    character:clearVariable(ReloadAnim.ANIM_VARIABLE)
end

--- Guns without a magazine need customUnload to change the unload animation.
---@param player IsoPlayer | nil
local function deriveReloadAnimForPlayer(player)
    if not player then
        return
    end

    local handler = nil

    if player:getVariableString("PerformingAction") == "Reload" then
        local item = player:getPrimaryHandItem()
        handler = ReloadAnim.GetHandlerForGun(item)
    end

    local current = player:getVariableString(ReloadAnim.ANIM_VARIABLE)
    if handler then
        local desired = handler.animId
        if current ~= desired then
            player:setVariable(ReloadAnim.ANIM_VARIABLE, desired)
        end

        local useCustomType = player:getVariableBoolean("isLoading") or player:getVariableBoolean("isLoadingShort")
            or player:getVariableBoolean("isRacking") or (player:getVariableBoolean("isUnloading")
                and (not ReloadAnim.isNonMagArchetype(handler.archetype) or handler.customUnload))
        local reloadType = desired
        local stacked = player:getVariableString(StackedMagazines.ANIM_VARIABLE)
        if stacked and stacked ~= "" then
            reloadType = stacked
        end
        if useCustomType and player:getVariableString("WeaponReloadType") ~= reloadType then
            player:setVariable("WeaponReloadType", reloadType)
        end
    elseif current and current ~= "" then
        player:clearVariable(ReloadAnim.ANIM_VARIABLE)
    end
end

Events.OnPlayerUpdate.Add(deriveReloadAnimForPlayer)

-- These keys reset WeaponReloadType after OnPlayerUpdate.
Events.OnPressRackButton.Add(deriveReloadAnimForPlayer)
Events.OnPressReloadButton.Add(deriveReloadAnimForPlayer)

-- OnPlayerUpdate does not fire for remote players.
if isClient() then
    local ticksSincePass = 0
    Events.OnTick.Add(function ()
        ticksSincePass = ticksSincePass + 1
        if ticksSincePass < 3 then
            return
        end
        ticksSincePass = 0

        local players = getOnlinePlayers()
        if not players then
            return
        end

        for i = 0, players:size() - 1 do
            deriveReloadAnimForPlayer(players:get(i))
        end
    end)
end

return ReloadAnim
