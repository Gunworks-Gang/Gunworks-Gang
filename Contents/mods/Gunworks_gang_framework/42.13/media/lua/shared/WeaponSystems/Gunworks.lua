local ReloadAnim = require("WeaponSystems/ReloadAnim/HandlerFactory")
local Animations = require("WeaponSystems/Utils/Animations")
local GripAnim = require("WeaponSystems/Utils/GripAnim")

local Gunworks = {}

--- attach is an item type or a slot.
---@param gun    HandWeapon
---@param attach string
---@nodiscard
---@return boolean
function Gunworks.gunHasPart(gun, attach)
    local parts = gun:getAllWeaponParts()
    if not parts then
        return false
    end
    for i = 0, parts:size() - 1 do
        local p = parts:get(i)
        if p and (p:getFullType() == attach or p:getPartType() == attach) then
            return true
        end
    end
    return false
end

---@param fullType string
---@param when     { attach: string | nil, present: boolean | nil }
---@nodiscard
---@return fun(gun: HandWeapon): boolean
function Gunworks.buildMatches(fullType, when)
    local attach = when.attach
    local present = when.present ~= false
    return function (gun)
        if gun:getFullType() ~= fullType then
            return false
        end
        if not attach then
            return true
        end
        local has = Gunworks.gunHasPart(gun, attach)
        if present then
            return has
        end
        return not has
    end
end

local function variantId(animId, when)
    return animId .. "@" .. (when.attach or "any") .. (when.present == false and "!" or "")
end

local function asList(block)
    if not block then
        return nil
    end
    if block.animId then
        return { block }
    end
    return block
end

local function profileWithoutWhen(profile)
    local p = {}
    for k, v in pairs(profile) do
        if k ~= "when" then
            p[k] = v
        end
    end
    return p
end

--- Registers all the animations of a gun. reload and grip can be a list of variants, each with a when = {
--- attach = "<part or slot>", present = true }.
---@param fullType string
---@param spec     { reload: table | table[] | nil, grip: table | table[] | nil, animatedParts: table | nil, customStates: table | nil }
function Gunworks.RegisterWeapon(fullType, spec)
    if not fullType or not spec then
        return
    end

    local reloads = asList(spec.reload)
    if reloads then
        for i = 1, #reloads do
            local profile = reloads[i]
            if profile.when then
                local p = profileWithoutWhen(profile)
                p.matches = Gunworks.buildMatches(fullType, profile.when)
                p.id = variantId(profile.animId, profile.when)
                ReloadAnim.RegisterWeapon(nil, p)
            else
                ReloadAnim.RegisterWeapon(fullType, profile)
            end
        end
    end

    local grips = asList(spec.grip)
    if grips then
        for i = 1, #grips do
            local profile = grips[i]
            if profile.when then
                GripAnim.RegisterWeapon(nil, {
                    animId = profile.animId,
                    matches = Gunworks.buildMatches(fullType, profile.when),
                    id = variantId(profile.animId, profile.when),
                    variants = profile.variants,
                })
            else
                GripAnim.RegisterWeapon(fullType, { animId = profile.animId, variants = profile.variants })
            end
        end
    end

    if spec.animatedParts then
        Animations.RegisterWeaponWithAnimatedParts(fullType, spec.animatedParts)
    end

    if spec.customStates then
        Animations.RegisterWeaponsWithCustomStates(fullType, spec.customStates)
    end
end

--- Public API: register many guns at once. Keys are weapon fullTypes.
---@param entries table<string, table>
function Gunworks.RegisterMultipleWeapons(entries)
    if not entries then
        return
    end
    for fullType, spec in pairs(entries) do
        Gunworks.RegisterWeapon(fullType, spec)
    end
end

return Gunworks
