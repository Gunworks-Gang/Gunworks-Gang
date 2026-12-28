-- Mods cannot add their own WeaponReloadType, so each gun sets GunworksReloadAnim to its animId and the AnimSet
-- nodes check that.
--
-- The other ReloadAnim files require this one, so it must not require them.

local table_remove = table.remove

---@class GunworksReloadAnimHandler
---@field id                     string
---@field fullType               string | nil
---@field animId                 string
---@field archetype              string | nil
---@field style                  string | nil
---@field loadedSprite           string | nil
---@field unloadedSprite         string | nil
---@field magItem                string | nil
---@field magPart                GunworksReloadPartSpec | string | nil
---@field parts                  table<string,GunworksReloadPartSpec> | nil
---@field states                 table<string,GunworksReloadAttachmentState> | nil
---@field loadedState            string | nil
---@field unloadedState          string | nil
---@field shortRackAfterInsert   boolean | nil
---@field loadDuration           number | nil
---@field loadAimDuration        number | nil
---@field loadShortDuration      number | nil
---@field unloadDuration         number | nil
---@field unloadAimDuration      number | nil
---@field rackDuration           number | nil
---@field rackAimDuration        number | nil
---@field vehicleDurations       table | nil
---@field partState              GunworksReloadPartStateProfile | nil
---@field matches                fun(gun:HandWeapon):boolean | nil
---@field autoRack               boolean | nil
---@field consumes               string[] | nil
---@field rules                  (string | GunworksReloadRule)[] | nil
---@field rackOpenDuration       number | nil
---@field rackOpenAimDuration    number | nil
---@field rackCloseDuration      number | nil
---@field rackCloseAimDuration   number | nil
---@field loadChamberDuration    number | nil
---@field loadChamberAimDuration number | nil
---@field clipDuration           number | nil
---@field clipAimDuration        number | nil

---@class GunworksReloadPartSpec
---@field partType string | nil
---@field itemType string | nil
---@field doChange boolean | nil

---@class GunworksReloadAmmoPartSpec
---@field partType string
---@field loaded   string
---@field unloaded string

---@class GunworksReloadPartStateProfile
---@field ammoParts GunworksReloadAmmoPartSpec[] | nil changed by the ammo count
---@field ensure    string[] | nil always on
---@field props     string[] | nil can go in the hand

---@class GunworksReloadAttachmentState
---@field attach (GunworksReloadPartSpec | string)[] | nil
---@field detach (GunworksReloadPartSpec | string)[] | nil

local ReloadAnim = {}

ReloadAnim.ANIM_VARIABLE = "GunworksReloadAnim"

ReloadAnim.AIM_VARIABLE = "GunworksReloadAiming"

ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION = "GunworksReloadMag"

ReloadAnim.RELOAD_HAND_ATTACH_LOCATION = "GunworksReloadHand"

--- The item script still needs the matching WeaponReloadType.
ReloadAnim.NON_MAG_ARCHETYPES = {
    shotgun = true,
    revolver = true,
    boltactionnomag = true,
    doublebarrel = true,
    lever = true,
}

---@param archetype string | nil
---@nodiscard
---@return boolean
function ReloadAnim.isNonMagArchetype(archetype)
    if not archetype then
        return false
    end

    return ReloadAnim.NON_MAG_ARCHETYPES[archetype] == true
end

--- part is an item type or a slot.
---@param gun  HandWeapon | nil
---@param part string | nil
---@nodiscard
---@return boolean
function ReloadAnim.gunHasPart(gun, part)
    if not gun or not part or part == "" or not gun.getAllWeaponParts then
        return false
    end

    local parts = gun:getAllWeaponParts()
    if not parts then
        return false
    end

    for i = 0, parts:size() - 1 do
        local p = parts:get(i)
        if p and (p:getFullType() == part or p:getPartType() == part) then
            return true
        end
    end

    return false
end

--- Takes a part or slot, a list, or { all, any, none }. Nil if it is not valid.
---@param whenParts string | string[] | table | nil
---@nodiscard
---@return {all:string[] | nil, any:string[] | nil, none:string[] | nil} | nil
function ReloadAnim.normalizePartCondition(whenParts)
    if not whenParts then
        return nil
    end

    if type(whenParts) == "string" then
        return whenParts ~= "" and { all = { whenParts } } or nil
    end

    if type(whenParts) ~= "table" then
        return nil
    end

    if whenParts.all or whenParts.any or whenParts.none then
        return { all = whenParts.all, any = whenParts.any, none = whenParts.none }
    end

    return #whenParts > 0 and { all = whenParts } or nil
end

---@param gun       HandWeapon | nil
---@param condition {all:string[] | nil, any:string[] | nil, none:string[] | nil}
---@nodiscard
---@return boolean
function ReloadAnim.gunMatchesPartCondition(gun, condition)
    if not gun or not condition then
        return false
    end

    local all = condition.all
    if all then
        for i = 1, #all do
            if not ReloadAnim.gunHasPart(gun, all[i]) then
                return false
            end
        end
    end

    local none = condition.none
    if none then
        for i = 1, #none do
            if ReloadAnim.gunHasPart(gun, none[i]) then
                return false
            end
        end
    end

    local any = condition.any
    if any and #any > 0 then
        for i = 1, #any do
            if ReloadAnim.gunHasPart(gun, any[i]) then
                return true
            end
        end
        return false
    end

    return true
end

--- Part of the handler id, so registering a variant again replaces it.
---@param condition {all:string[] | nil, any:string[] | nil, none:string[] | nil}
---@nodiscard
---@return string
function ReloadAnim.partConditionKey(condition)
    local tokens = {}
    local prefixes = { all = "+", any = "?", none = "!" }
    for key, prefix in pairs(prefixes) do
        local list = condition[key]
        if list then
            for i = 1, #list do
                tokens[#tokens + 1] = prefix .. tostring(list[i])
            end
        end
    end
    table.sort(tokens)
    return table.concat(tokens, ",")
end

ReloadAnim.handlers = {}

ReloadAnim.byFullType = {}

ReloadAnim.matchers = {}

--- Rebuilds the lookup tables.
function ReloadAnim.reindex()
    local byFullType = {}
    local matchers = {}
    local list = ReloadAnim.handlers
    for i = 1, #list do
        local handler = list[i]
        if handler.matches then
            matchers[#matchers + 1] = handler
        end
        if handler.fullType then
            byFullType[handler.fullType] = handler
        end
    end
    ReloadAnim.byFullType = byFullType
    ReloadAnim.matchers = matchers
end

---@param handler GunworksReloadAnimHandler
function ReloadAnim.registerHandler(handler)
    if not handler or not handler.id then
        return
    end

    local list = ReloadAnim.handlers
    for i = 1, #list do
        if list[i].id == handler.id then
            list[i] = handler
            ReloadAnim.reindex()
            return
        end
    end

    list[#list + 1] = handler
    ReloadAnim.reindex()
end

---@param handlerId string | nil
function ReloadAnim.unregisterHandler(handlerId)
    if not handlerId then
        return
    end

    local list = ReloadAnim.handlers
    for i = #list, 1, -1 do
        if list[i].id == handlerId then
            table_remove(list, i)
        end
    end
    ReloadAnim.reindex()
end

---@nodiscard
---@return GunworksReloadAnimHandler[]
function ReloadAnim.getHandlers()
    return ReloadAnim.handlers
end

--- Profiles with matches win over the one of the gun.
---@param gun HandWeapon | nil
---@nodiscard
---@return GunworksReloadAnimHandler | nil
function ReloadAnim.GetHandlerForGun(gun)
    if not instanceof(gun, "HandWeapon") then
        return nil
    end

    local matchers = ReloadAnim.matchers
    for i = 1, #matchers do
        local handler = matchers[i]
        if handler.matches(gun) then
            return handler
        end
    end

    return ReloadAnim.byFullType[gun:getFullType()]
end

---@param gun HandWeapon | nil
---@nodiscard
---@return GunworksReloadAnimHandler | nil
function ReloadAnim.GetProfileForGun(gun)
    return ReloadAnim.GetHandlerForGun(gun)
end

ReloadAnim.consumesByFullType = ReloadAnim.consumesByFullType or {}

--- Extra items per round, for guns without a reload profile.
---@param fullType string
---@param items    string[]
function ReloadAnim.RegisterConsumes(fullType, items)
    ReloadAnim.consumesByFullType[fullType] = items
end

---@param gun HandWeapon | nil
---@nodiscard
---@return string[] | nil
function ReloadAnim.GetConsumeItemsForGun(gun)
    if not instanceof(gun, "HandWeapon") then
        return nil
    end
    local handler = ReloadAnim.GetHandlerForGun(gun)
    local consumes = handler and handler.consumes
    if not consumes then
        consumes = ReloadAnim.consumesByFullType[gun:getFullType()]
    end
    if type(consumes) ~= "table" or #consumes == 0 then
        return nil
    end
    return consumes
end

---@param action ISBaseTimedAction | nil
---@nodiscard
---@return GunworksReloadAnimHandler | nil
function ReloadAnim.getHandlerForAction(action)
    if not action or not action.gun then
        return nil
    end

    return ReloadAnim.GetHandlerForGun(action.gun)
end

return ReloadAnim
