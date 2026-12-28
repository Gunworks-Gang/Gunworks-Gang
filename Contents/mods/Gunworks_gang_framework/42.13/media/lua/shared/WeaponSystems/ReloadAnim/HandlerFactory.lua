local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
local ReloadRules = require("WeaponSystems/ReloadAnim/Rules")

---@param options table | nil
---@param message string
function ReloadAnim.logInvalidOptions(options, message)
    local id = options and (options.id or options.fullType or options.animId) or "unknown"
    print("[Gunworks/ReloadAnim] Invalid handler options (" .. tostring(id) .. "): " .. message)
end

--- Profiles with whenParts are not indexed by weapon type, so they never hide the normal one.
---@param fullType string | nil
---@param options  table | nil
---@nodiscard
---@return table | nil
function ReloadAnim.normalizeWeaponReloadOptions(fullType, options)
    if not options then
        return nil
    end

    local normalized = {
        id = options.id or fullType or options.animId,
        fullType = fullType,
        animId = options.animId,
        archetype = options.archetype,
        style = options.style,
        magItem = options.magItem,
        shortRackAfterInsert = options.shortRackAfterInsert,
        autoRack = options.autoRack,
        customUnload = options.customUnload,
        partState = options.partState,
        matches = options.matches,
        consumes = options.consumes,
        rules = ReloadRules.profileRules(options),
    }

    if not normalized.magItem and type(options.prop) == "table" then
        normalized.magItem = options.prop.item
    end

    if type(options.durations) == "table" then
        local durations = options.durations
        normalized.loadDuration = durations.load
        normalized.loadAimDuration = durations.loadAim
        normalized.loadShortDuration = durations.loadShort
        normalized.unloadDuration = durations.unload
        normalized.unloadAimDuration = durations.unloadAim
        normalized.rackDuration = durations.rack
        normalized.rackAimDuration = durations.rackAim
        normalized.vehicleDurations = durations.vehicle
        normalized.rackOpenDuration = durations.rackOpen
        normalized.rackOpenAimDuration = durations.rackOpenAim
        normalized.rackCloseDuration = durations.rackClose
        normalized.rackCloseAimDuration = durations.rackCloseAim
        normalized.loadChamberDuration = durations.loadChamber
        normalized.loadChamberAimDuration = durations.loadChamberAim
        normalized.clipDuration = durations.clip
        normalized.clipAimDuration = durations.clipAim
    end

    if type(options.sprite) == "table" then
        normalized.loadedSprite = options.sprite.loaded
        normalized.unloadedSprite = options.sprite.unloaded
    end

    if type(options.attachments) == "table" then
        local attachments = options.attachments
        normalized.magPart = attachments.magPart
        normalized.parts = attachments.parts
        normalized.states = attachments.states
        normalized.loadedState = attachments.loadedState
        normalized.unloadedState = attachments.unloadedState
    end

    if not normalized.style then
        normalized.style = ReloadAnim.isNonMagArchetype(normalized.archetype) and "none" or "sprite"
    end
    if normalized.style == "attachment" then
        normalized.style = "attachments"
    end
    if normalized.style == "simple" then
        normalized.style = "none"
    end

    if options.whenParts and not normalized.matches then
        local condition = ReloadAnim.normalizePartCondition(options.whenParts)
        if not condition then
            ReloadAnim.logInvalidOptions(
                options, "whenParts must be an item/partType string, an array of them, or { all/any/none = {...} }"
            )
            return nil
        end

        local gunType = fullType
        normalized.matches = function (gun)
            if gunType and gun:getFullType() ~= gunType then
                return false
            end
            return ReloadAnim.gunMatchesPartCondition(gun, condition)
        end
        normalized.id = options.id
            or ((fullType or options.animId or "reloadAnim") .. "@" .. ReloadAnim.partConditionKey(condition))
        normalized.fullType = nil
    end

    return normalized
end

--- A bad part list would draw the gun wrong without an error.
---@param options table
---@nodiscard
---@return boolean
function ReloadAnim.validatePartStateOptions(options)
    local partState = options.partState
    if not partState then
        return true
    end

    if type(partState) ~= "table" then
        ReloadAnim.logInvalidOptions(options, "partState must be a table")
        return false
    end

    local ammoParts = partState.ammoParts
    if ammoParts then
        if type(ammoParts) ~= "table" then
            ReloadAnim.logInvalidOptions(
                options, "partState.ammoParts must be an array of {partType, loaded, unloaded}"
            )
            return false
        end
        for i = 1, #ammoParts do
            local spec = ammoParts[i]
            if type(spec) ~= "table" or not spec.partType or not spec.loaded or not spec.unloaded then
                ReloadAnim.logInvalidOptions(
                    options,
                    "partState.ammoParts[" .. i
                        .. "] requires partType, loaded and unloaded"
                )
                return false
            end
        end
    end

    local lists = { ensure = partState.ensure, props = partState.props }
    for name, list in pairs(lists) do
        if type(list) ~= "table" then
            ReloadAnim.logInvalidOptions(options, "partState." .. name .. " must be an array of item fullTypes")
            return false
        end

        for i = 1, #list do
            if type(list[i]) ~= "string" or list[i] == "" then
                ReloadAnim.logInvalidOptions(
                    options,
                    "partState." .. name
                        .. "[" .. i
                        .. "] must be a non-empty item fullType"
                )
                return false
            end
        end
    end

    return true
end

---@param options table | nil
---@nodiscard
---@return boolean
function ReloadAnim.validateReloadOptions(options)
    if not options then
        return false
    end

    if not options.animId or options.animId == "" then
        ReloadAnim.logInvalidOptions(
            options, "animId is required (it must equal the AnimSet node's GunworksReloadAnim value)"
        )
        return false
    end

    if not options.fullType and not options.matches then
        ReloadAnim.logInvalidOptions(options, "a weapon fullType or a matches(gun) predicate is required")
        return false
    end

    return ReloadAnim.validatePartStateOptions(options)
end

---@param options table | nil
---@nodiscard
---@return boolean
function ReloadAnim.validateSpriteReloadOptions(options)
    if not ReloadAnim.validateReloadOptions(options) then
        return false
    end

    if not options.loadedSprite or options.loadedSprite == "" then
        ReloadAnim.logInvalidOptions(options, "sprite.loaded is required for style = sprite")
        return false
    end

    if not options.unloadedSprite or options.unloadedSprite == "" then
        ReloadAnim.logInvalidOptions(options, "sprite.unloaded is required for style = sprite")
        return false
    end

    if not options.magItem or options.magItem == "" then
        ReloadAnim.logInvalidOptions(options, "magItem is required for style = sprite")
        return false
    end

    return true
end

---@param options table | nil
---@nodiscard
---@return boolean
function ReloadAnim.validateAttachmentReloadOptions(options)
    if not ReloadAnim.validateReloadOptions(options) then
        return false
    end

    if not options.magItem or options.magItem == "" then
        ReloadAnim.logInvalidOptions(options, "magItem is required for style = attachments")
        return false
    end

    local magPart = options.magPart
    if not magPart then
        ReloadAnim.logInvalidOptions(options, "attachments.magPart is required for style = attachments")
        return false
    end

    if type(magPart) == "table" then
        if not magPart.itemType or magPart.itemType == "" then
            ReloadAnim.logInvalidOptions(options, "attachments.magPart.itemType is required")
            return false
        end
    elseif type(magPart) == "string" then
        if not options.parts or not options.parts[magPart] then
            ReloadAnim.logInvalidOptions(options, "attachments.magPart key must exist in attachments.parts")
            return false
        end
    end

    return true
end

---@param options table | nil
---@nodiscard
---@return boolean
function ReloadAnim.validateNonMagReloadOptions(options)
    if not ReloadAnim.validateReloadOptions(options) then
        return false
    end

    if options.style == "sprite" then
        return ReloadAnim.validateSpriteReloadOptions(options)
    end

    if options.style == "attachments" then
        return ReloadAnim.validateAttachmentReloadOptions(options)
    end

    return true
end

---@param options table
---@nodiscard
---@return GunworksReloadAnimHandler
function ReloadAnim.createSpriteReloadHandler(options)
    return {
        id = options.id,
        fullType = options.fullType,
        animId = options.animId,
        style = "sprite",
        loadedSprite = options.loadedSprite,
        unloadedSprite = options.unloadedSprite,
        magItem = options.magItem,
        shortRackAfterInsert = options.shortRackAfterInsert,
        loadDuration = options.loadDuration,
        loadAimDuration = options.loadAimDuration,
        loadShortDuration = options.loadShortDuration,
        unloadDuration = options.unloadDuration,
        unloadAimDuration = options.unloadAimDuration,
        rackDuration = options.rackDuration,
        rackAimDuration = options.rackAimDuration,
        vehicleDurations = options.vehicleDurations,
        partState = options.partState,
        matches = options.matches,
        consumes = options.consumes,
        onEjectStart = function (action)
            return false
        end,
        onEjectAnimEvent = function (action, event, parameter)
            local handled = ReloadAnim.handleWeaponSpriteAnimEvent(action, event, parameter)
            if handled then
                local handler = ReloadAnim.getHandlerForAction(action)
                if handler and parameter == handler.unloadedSprite then
                    ReloadAnim.attachReloadMagazine(action, handler)
                end
            end
            return false
        end,
        onEjectStop = function (action)
            ReloadAnim.detachReloadMagazine(action)
        end,
        onEjectPerform = function (action)
            ReloadAnim.detachReloadMagazine(action)
        end,
        onInsertStart = function (action)
            ReloadAnim.setShortRackAfterInsert(action, options.shortRackAfterInsert)
            ReloadAnim.attachReloadMagazine(action, ReloadAnim.getHandlerForAction(action))
        end,
        onInsertAnimEvent = function (action, event, parameter)
            local handled = ReloadAnim.handleWeaponSpriteAnimEvent(action, event, parameter)
            if handled then
                ReloadAnim.detachReloadMagazine(action)
            end
            return false
        end,
        onInsertStop = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.setShortRackAfterInsert(action, false)
        end,
        onInsertLoadAmmo = function (action)
            if options.shortRackAfterInsert and not isServer() and not isClient() then
                if ReloadAnim.shouldQueueShortRackAfterInsert(action) then
                    ReloadAnim.setShortRackPending(action)
                end
            end
        end,
        onInsertPerform = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.setShortRackAfterInsert(action, false)

            if options.shortRackAfterInsert and isClient() then
                if ReloadAnim.shouldQueueShortRackAfterInsert(action) then
                    ReloadAnim.setShortRackPending(action)
                end
            end
        end,
        onRackStart = function (action)
            if not options.shortRackAfterInsert then
                return false
            end

            return ReloadAnim.handleShortRackStart(action, ReloadAnim.getHandlerForAction(action))
        end,
        onRackStop = function (action)
            if options.shortRackAfterInsert then
                ReloadAnim.handleShortRackStop(action)
            end
        end,
        onRackPerform = function (action)
            if options.shortRackAfterInsert then
                ReloadAnim.handleShortRackPerform(action)
            end
        end,
    }
end

--- For magazine guns without a sprite or part swap.
---@param options table
---@nodiscard
---@return GunworksReloadAnimHandler
function ReloadAnim.createSimpleReloadHandler(options)
    return {
        id = options.id,
        fullType = options.fullType,
        animId = options.animId,
        style = "none",
        magItem = options.magItem,
        shortRackAfterInsert = options.shortRackAfterInsert,
        loadDuration = options.loadDuration,
        loadAimDuration = options.loadAimDuration,
        loadShortDuration = options.loadShortDuration,
        unloadDuration = options.unloadDuration,
        unloadAimDuration = options.unloadAimDuration,
        rackDuration = options.rackDuration,
        rackAimDuration = options.rackAimDuration,
        vehicleDurations = options.vehicleDurations,
        partState = options.partState,
        matches = options.matches,
        consumes = options.consumes,
        onEjectStart = function (action)
            ReloadAnim.attachReloadMagazine(action, ReloadAnim.getHandlerForAction(action))
            return false
        end,
        onEjectAnimEvent = function (action, event, parameter)
            local handler = ReloadAnim.getHandlerForAction(action)
            if ReloadAnim.handleGwSetPartAnimEvent(action, handler, event, parameter) then
                return false
            end
            ReloadAnim.handlePropAnimEvent(action, handler, event, parameter)
            return false
        end,
        onEjectStop = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.clearActionHandProp(action)
        end,
        onEjectPerform = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.clearActionHandProp(action)
        end,
        onInsertStart = function (action)
            ReloadAnim.setShortRackAfterInsert(action, options.shortRackAfterInsert)
            ReloadAnim.attachReloadMagazine(action, ReloadAnim.getHandlerForAction(action))
        end,
        onInsertAnimEvent = function (action, event, parameter)
            local handler = ReloadAnim.getHandlerForAction(action)
            if ReloadAnim.handleGwSetPartAnimEvent(action, handler, event, parameter) then
                return false
            end
            ReloadAnim.handlePropAnimEvent(action, handler, event, parameter)
            return false
        end,
        onInsertStop = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.clearActionHandProp(action)
            ReloadAnim.setShortRackAfterInsert(action, false)
        end,
        onInsertLoadAmmo = function (action)
            if options.shortRackAfterInsert and not isServer() and not isClient() then
                if ReloadAnim.shouldQueueShortRackAfterInsert(action) then
                    ReloadAnim.setShortRackPending(action)
                end
            end
        end,
        onInsertPerform = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.clearActionHandProp(action)
            ReloadAnim.setShortRackAfterInsert(action, false)

            if options.shortRackAfterInsert and isClient() then
                if ReloadAnim.shouldQueueShortRackAfterInsert(action) then
                    ReloadAnim.setShortRackPending(action)
                end
            end
        end,
        onRackStart = function (action)
            if not options.shortRackAfterInsert then
                return false
            end

            return ReloadAnim.handleShortRackStart(action, ReloadAnim.getHandlerForAction(action))
        end,
        onRackStop = function (action)
            if options.shortRackAfterInsert then
                ReloadAnim.handleShortRackStop(action)
            end
        end,
        onRackPerform = function (action)
            if options.shortRackAfterInsert then
                ReloadAnim.handleShortRackPerform(action)
            end
        end,
    }
end

---@param options table
---@nodiscard
---@return GunworksReloadAnimHandler
function ReloadAnim.createAttachmentReloadHandler(options)
    local loadedState = options.loadedState or "loaded"
    local unloadedState = options.unloadedState or "unloaded"
    local parts = options.parts or {}

    if type(options.magPart) == "table" then
        parts.mag = options.magPart
    elseif type(options.magPart) == "string" and parts[options.magPart] then
        parts.mag = parts[options.magPart]
    end

    local states = options.states
    if not states then
        states = { loaded = { attach = { "mag" } }, unloaded = { detach = { "mag" } } }
    end

    return {
        id = options.id,
        fullType = options.fullType,
        animId = options.animId,
        style = "attachments",
        magItem = options.magItem,
        magPart = options.magPart,
        parts = parts,
        states = states,
        loadedState = loadedState,
        unloadedState = unloadedState,
        shortRackAfterInsert = options.shortRackAfterInsert,
        loadDuration = options.loadDuration,
        loadAimDuration = options.loadAimDuration,
        loadShortDuration = options.loadShortDuration,
        unloadDuration = options.unloadDuration,
        unloadAimDuration = options.unloadAimDuration,
        rackDuration = options.rackDuration,
        rackAimDuration = options.rackAimDuration,
        vehicleDurations = options.vehicleDurations,
        partState = options.partState,
        matches = options.matches,
        consumes = options.consumes,
        onEjectStart = function (action)
            return false
        end,
        onEjectAnimEvent = function (action, event, parameter)
            local handler = ReloadAnim.getHandlerForAction(action)
            if ReloadAnim.handleWeaponPartAnimEvent(action, handler, event, parameter) then
                return false
            end

            return ReloadAnim.handleWeaponAttachmentStateAnimEvent(action, handler, event, parameter)
        end,
        onEjectStop = function (action)
            local handler = ReloadAnim.getHandlerForAction(action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.setWeaponAttachmentState(action, handler, unloadedState)
        end,
        onEjectPerform = function (action)
            local handler = ReloadAnim.getHandlerForAction(action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.setWeaponAttachmentState(action, handler, unloadedState)
        end,
        onInsertStart = function (action)
            ReloadAnim.setShortRackAfterInsert(action, options.shortRackAfterInsert)
            ReloadAnim.attachReloadMagazine(action, ReloadAnim.getHandlerForAction(action))
        end,
        onInsertAnimEvent = function (action, event, parameter)
            local handler = ReloadAnim.getHandlerForAction(action)
            if ReloadAnim.handleWeaponPartAnimEvent(action, handler, event, parameter) then
                return false
            end

            local handled = ReloadAnim.handleWeaponAttachmentStateAnimEvent(action, handler, event, parameter)
            if handled then
                ReloadAnim.detachReloadMagazine(action)
            end
            return false
        end,
        onInsertStop = function (action)
            local handler = ReloadAnim.getHandlerForAction(action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.setShortRackAfterInsert(action, false)
            ReloadAnim.setWeaponAttachmentState(action, handler, loadedState)
        end,
        onInsertLoadAmmo = function (action)
            local handler = ReloadAnim.getHandlerForAction(action)
            ReloadAnim.setWeaponAttachmentState(action, handler, loadedState)
            if options.shortRackAfterInsert and not isServer() and not isClient() then
                if ReloadAnim.shouldQueueShortRackAfterInsert(action) then
                    ReloadAnim.setShortRackPending(action)
                end
            end
        end,
        onInsertPerform = function (action)
            local handler = ReloadAnim.getHandlerForAction(action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.setShortRackAfterInsert(action, false)
            ReloadAnim.setWeaponAttachmentState(action, handler, loadedState)

            if options.shortRackAfterInsert and isClient() then
                if ReloadAnim.shouldQueueShortRackAfterInsert(action) then
                    ReloadAnim.setShortRackPending(action)
                end
            end
        end,
        onRackStart = function (action)
            if not options.shortRackAfterInsert then
                return false
            end

            return ReloadAnim.handleShortRackStart(action, ReloadAnim.getHandlerForAction(action))
        end,
        onRackStop = function (action)
            if options.shortRackAfterInsert then
                ReloadAnim.handleShortRackStop(action)
            end
        end,
        onRackPerform = function (action)
            if options.shortRackAfterInsert then
                ReloadAnim.handleShortRackPerform(action)
            end
        end,
    }
end

--- Only adds the hand prop and the model changes, vanilla does the reload.
---@param options table
---@nodiscard
---@return GunworksReloadAnimHandler
function ReloadAnim.createNonMagReloadHandler(options)
    local loadedState = options.loadedState or "loaded"
    local unloadedState = options.unloadedState or "unloaded"
    local parts = options.parts or {}

    if type(options.magPart) == "table" then
        parts.mag = options.magPart
    elseif type(options.magPart) == "string" and parts[options.magPart] then
        parts.mag = parts[options.magPart]
    end

    return {
        id = options.id,
        fullType = options.fullType,
        animId = options.animId,
        archetype = options.archetype,
        style = options.style,
        loadedSprite = options.loadedSprite,
        unloadedSprite = options.unloadedSprite,
        magItem = options.magItem,
        magPart = options.magPart,
        parts = parts,
        states = options.states,
        loadedState = loadedState,
        unloadedState = unloadedState,
        loadDuration = options.loadDuration,
        loadAimDuration = options.loadAimDuration,
        loadShortDuration = options.loadShortDuration,
        unloadDuration = options.unloadDuration,
        unloadAimDuration = options.unloadAimDuration,
        rackDuration = options.rackDuration,
        rackAimDuration = options.rackAimDuration,
        vehicleDurations = options.vehicleDurations,
        partState = options.partState,
        autoRack = options.autoRack,
        customUnload = options.customUnload,
        matches = options.matches,
        consumes = options.consumes,
        onReloadStart = function (action)
            ReloadAnim.attachReloadMagazine(action, ReloadAnim.getHandlerForAction(action))
        end,
        onReloadAnimEvent = function (action, event, parameter)
            local handler = ReloadAnim.getHandlerForAction(action)
            if ReloadAnim.handleGwSetPartAnimEvent(action, handler, event, parameter) then
                return false
            end
            if ReloadAnim.handlePropAnimEvent(action, handler, event, parameter) then
                return false
            end
            if ReloadAnim.handleWeaponSpriteAnimEvent(action, event, parameter) then
                return false
            end
            if ReloadAnim.handleWeaponPartAnimEvent(action, handler, event, parameter) then
                return false
            end
            ReloadAnim.handleWeaponAttachmentStateAnimEvent(action, handler, event, parameter)
            return false
        end,
        onReloadStop = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.restoreReloadPartState(action)
            ReloadAnim.clearActionHandProp(action)
        end,
        onReloadPerform = function (action)
            ReloadAnim.detachReloadMagazine(action)
            ReloadAnim.restoreReloadPartState(action)
            ReloadAnim.clearActionHandProp(action)
        end,
    }
end

--- True for a list of { weaponPart, reloadAnimation }.
---@param whenParts any
---@nodiscard
---@return boolean
function ReloadAnim.isPartVariantList(whenParts)
    return type(whenParts) == "table" and type(whenParts[1]) == "table"
end

--- The profile is the default. The first entry of whenParts with its parts installed replaces it:
---
---   whenParts = { { weaponPart = "<part>", reloadAnimation = { animId = "...", ... } }, ... }
---@param fullType string | nil
---@param profile  table
function ReloadAnim.registerPartVariants(fullType, profile)
    local entries = profile.whenParts
    for i = 1, #entries do
        local entry = entries[i]
        local variant = type(entry) == "table" and entry.reloadAnimation
        if type(variant) ~= "table" or entry.weaponPart == nil or variant.whenParts ~= nil then
            ReloadAnim.logInvalidOptions(
                profile,
                "whenParts[" .. i .. "] needs a weaponPart and a reloadAnimation profile without its own whenParts"
            )
        else
            local options = {}
            for key, value in pairs(variant) do
                options[key] = value
            end
            options.whenParts = entry.weaponPart
            ReloadAnim.RegisterWeapon(fullType, options)
        end
    end

    if profile.animId then
        local base = {}
        for key, value in pairs(profile) do
            if key ~= "whenParts" then
                base[key] = value
            end
        end
        ReloadAnim.RegisterWeapon(fullType, base)
    end
end

--- fullType can be nil with matches or whenParts. Register the most specific whenParts first.
---
---   archetype      "shotgun", "revolver", "boltactionnomag", "doublebarrel" or "lever"; not set for magazine guns
---   style          "sprite", "attachments" or "none"
---   durations      seconds for load, loadShort, unload, rack, rackOpen, rackClose, loadChamber and clip;
---                  loadAim, unloadAim... while aiming, vehicle = {...} while seated
---   whenParts      a part or slot, a list, or { all = {...}, any = {...}, none = {...} }
---   autoRack       false skips the closing animation
---   customUnload   true uses animId when unloading too
---   consumes       extra items per round
---@param fullType string | nil
---@param profile  table | table[]
function ReloadAnim.RegisterWeapon(fullType, profile)
    if type(profile) == "table" and not profile.animId and profile[1] then
        for i = 1, #profile do
            ReloadAnim.RegisterWeapon(fullType, profile[i])
        end
        return
    end

    if type(profile) == "table" and ReloadAnim.isPartVariantList(profile.whenParts) then
        ReloadAnim.registerPartVariants(fullType, profile)
        return
    end

    local normalized = ReloadAnim.normalizeWeaponReloadOptions(fullType, profile)
    if not normalized then
        return
    end

    local handler = nil
    if ReloadAnim.isNonMagArchetype(normalized.archetype) then
        if not ReloadAnim.validateNonMagReloadOptions(normalized) then
            return
        end
        handler = ReloadAnim.createNonMagReloadHandler(normalized)
    elseif normalized.style == "attachments" then
        if not ReloadAnim.validateAttachmentReloadOptions(normalized) then
            return
        end
        handler = ReloadAnim.createAttachmentReloadHandler(normalized)
    elseif normalized.style == "none" then
        if not ReloadAnim.validateReloadOptions(normalized) then
            return
        end
        handler = ReloadAnim.createSimpleReloadHandler(normalized)
    else
        if not ReloadAnim.validateSpriteReloadOptions(normalized) then
            return
        end
        handler = ReloadAnim.createSpriteReloadHandler(normalized)
    end

    if not handler then
        return
    end

    handler.rules = normalized.rules
    handler.rackOpenDuration = normalized.rackOpenDuration
    handler.rackOpenAimDuration = normalized.rackOpenAimDuration
    handler.rackCloseDuration = normalized.rackCloseDuration
    handler.rackCloseAimDuration = normalized.rackCloseAimDuration
    handler.loadChamberDuration = normalized.loadChamberDuration
    handler.loadChamberAimDuration = normalized.loadChamberAimDuration
    handler.clipDuration = normalized.clipDuration
    handler.clipAimDuration = normalized.clipAimDuration
    ReloadAnim.registerHandler(handler)
end

---@param entries table<string, table | table[]>
function ReloadAnim.RegisterMultipleWeapons(entries)
    if not entries then
        return
    end

    for fullType, profile in pairs(entries) do
        ReloadAnim.RegisterWeapon(fullType, profile)
    end
end

return ReloadAnim
