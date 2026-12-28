local Animations = {}

-------------------------------------------------
-- Registry tables for weapons with custom moving parts
-------------------------------------------------
Animations.WeaponsWithAnimatedParts = {}

-------------------------------------------------
-- Cycle timing
-------------------------------------------------
local TICKS_PER_SECOND = 60
Animations.DEFAULT_CYCLE_TICKS = 10

local function GetCycleSeconds(fullType)
    local entry = Animations.WeaponsWithAnimatedParts[fullType]
    local ticks = (entry and entry.cycleTicks) or Animations.DEFAULT_CYCLE_TICKS
    return ticks / TICKS_PER_SECOND
end

--- The entry has one of these:
---
---   SingleAttachment = { open = "Part.Open", locked = "Part.Locked" }
---   MultipleAttachment = { Slide = { open = "Part.Open", locked = "Part.Locked" }, ... }
---   MultipleAttachmentsVariant = { Slide = { partType = "Slide", variants = { ["Part.A"] = { open, locked }, ... } } }
---   Models = { open = "Sprite_Open", locked = "Sprite_Locked" }, or functions(weapon)
---
--- And optionally:
---
---   cycleTicks   how long it stays open after a shot, 60 per second
---   force        always plays when firing, for revolvers
---   reload       another entry for reloads, which can have its own open and close entries
---@param fullType string
---@param entry    table
function Animations.RegisterWeaponWithAnimatedParts(fullType, entry)
    Animations.WeaponsWithAnimatedParts[fullType] = entry
end

function Animations.RegisterMultipleWeaponsWithAnimatedParts(entriesTables)
    if not entriesTables then return end

    for fullType, entry in pairs(entriesTables) do
        Animations.WeaponsWithAnimatedParts[fullType] = entry
    end
end

-- We gonna use this silly function to force animation without breaking the current logic
local function getIsForcedAnimate(weapon)
    local entry = Animations.WeaponsWithAnimatedParts[weapon:getFullType()]
    if entry and entry.force then
        return true
    end
    return false
end

local firingRefresh = false

function Animations.IsFiringRefresh()
    return firingRefresh
end

local function setBoltFlag(weapon, open)
    if not Animations.WeaponsWithAnimatedParts[weapon:getFullType()] then return end
    weapon:getModData().gunworksBoltOpen = open and true or nil
end

function Animations.CallSyncHandWeaponFields(player, weapon)
    syncHandWeaponFields(player, weapon)
    player:setPrimaryHandItem(nil)
    if weapon:isTwoHandWeapon() then
        player:setSecondaryHandItem(nil)
    end
    player:setPrimaryHandItem(weapon)
    if weapon:isTwoHandWeapon() then
        player:setSecondaryHandItem(weapon)
    end
    player:resetEquippedHandsModels()
end

function Animations.SetBoltStateServer(weapon, open, route, rackPhase)
    Animations.CallAnimationFunction(weapon, open, route, rackPhase)
    setBoltFlag(weapon, open)
end

local function ApplyAttachmentState(weapon, attachmentState, key)
    if not weapon or not attachmentState then return end
    local stateValue = attachmentState[key]
    if not stateValue then return end
    weapon:attachWeaponPart(instanceItem(stateValue), true)
end

local function ApplyMultipleAttachmentState(weapon, attachmentState, key)
    if not weapon or not attachmentState then return end

    local partType = attachmentState.partType
    local currentPart = partType and weapon:getWeaponPart(partType)
    if not currentPart then return end

    local variants = attachmentState.variants
    if not variants then
        ApplyAttachmentState(weapon, attachmentState, key)
        return
    end

    local currentFullType = currentPart:getFullType()
    local selectedVariant = variants[currentFullType]
    if not selectedVariant then return end

    ApplyAttachmentState(weapon, selectedVariant, key)
end

---@param route     string | nil "reload" to use the entry's `reload` parts when it has them
---@param rackPhase string | nil "open" / "close" to select a complete phase override inside `reload`
function Animations.CallAnimationFunction(weapon, open, route, rackPhase)
    local entry = Animations.WeaponsWithAnimatedParts[weapon:getFullType()]
    if not entry then return end
    if route and entry.reload then
        entry = entry.reload
        if rackPhase and entry[rackPhase] then
            entry = entry[rackPhase]
        end
    end

    local key = open and "open" or "locked"

    if entry.Models then
        local sprite = entry.Models[key]
        if type(sprite) == "function" then
            sprite = sprite(weapon)
        end
        if sprite then
            weapon:setWeaponSprite(sprite)
        end
    end

    if entry.SingleAttachment then
        ApplyAttachmentState(weapon, entry.SingleAttachment, key)
    end

    if entry.MultipleAttachment then
        for _, attachment in pairs(entry.MultipleAttachment) do
            ApplyAttachmentState(weapon, attachment, key)
        end
    end

    if entry.MultipleAttachmentsVariant then
        for _, attachmentState in pairs(entry.MultipleAttachmentsVariant) do
            ApplyMultipleAttachmentState(weapon, attachmentState, key)
        end
    end
end

--- keepBoltState leaves the bolt flag as it is, so the gun can still fire.
---@param keepBoltState boolean | nil
---@param route         string | nil
---@param rackPhase     string | nil
function Animations.CallAnimate(player, weapon, open, keepBoltState, route, rackPhase)
    firingRefresh = true
    Animations.CallAnimationFunction(weapon, open, route, rackPhase)
    if not keepBoltState then
        setBoltFlag(weapon, open)
    end
    Animations.CallSyncHandWeaponFields(player, weapon)
    firingRefresh = false
end

function Animations.scheduleActionClose(seconds, callback, ...)
    local elapsed = 0
    local gameTime = GameTime.getInstance()
    local parameters = { ... }

    local function tick()
        elapsed = elapsed + gameTime:getRealworldSecondsSinceLastUpdate()
        if elapsed < seconds then return end

        Events.OnTick.Remove(tick)
        callback(unpack(parameters))
    end

    Events.OnTick.Add(tick)

    return function ()
        Events.OnTick.Remove(tick)
    end
end

function Animations.releaseActionLock(player, weapon)
    if not weapon or not player then return end
    if weapon:isJammed() or not weapon:haveChamber() then return end
    local open = not weapon:isRoundChambered()
    Animations.CallAnimate(player, weapon, open, true)
end

function Animations.releaseActionLockForce(player, weapon)
    if not weapon or not player then return end
    Animations.CallAnimate(player, weapon, false, true)
end

function Animations.lockActionOpen(player, weapon)
    if isServer() then return end
    if not weapon or not player or not weapon:isRanged() then return end
    if not Animations.WeaponsWithAnimatedParts[weapon:getFullType()] then return end

    local forced = getIsForcedAnimate(weapon)

    if not forced then
        if weapon:isRackAfterShoot() or weapon:isJammed() or not weapon:haveChamber() or not weapon:isRoundChambered() then
            return
        end
    end

    Animations.CallAnimate(player, weapon, true, true)

    local seconds = GetCycleSeconds(weapon:getFullType())
    local releaseFunc = forced and Animations.releaseActionLockForce or Animations.releaseActionLock

    Animations.scheduleActionClose(seconds, releaseFunc, player, weapon)
end

function Animations.dryFireAction(player, weapon)
    if not getIsForcedAnimate(weapon) then return end
    Animations.lockActionOpen(player, weapon)
end

function Animations.rackAction(player, weapon, starting, rackPhase)
    if not weapon or not player then return end
    if starting then
        Animations.CallAnimate(player, weapon, true, nil, "reload", rackPhase)
    else
        Animations.CallAnimate(player, weapon, false, nil, "reload", rackPhase)
    end
end

-------------------------------------------------
-- Registry tables for weapons with custom states at certain ammoPlaces
-------------------------------------------------
Animations.WeaponsWithCustomStates = {}

--- Parts shown from a number of rounds up:
---
---   { { threshold = 1, part = "MWA.Bullet_1", slot = "Animated1" }, ... }
---@param fullType    string
---@param paramsTable table
function Animations.RegisterWeaponsWithCustomStates(fullType, paramsTable)
    Animations.WeaponsWithCustomStates[fullType] = paramsTable
end

function Animations.GetStatesTable(fullType)
    return Animations.WeaponsWithCustomStates[fullType]
end

function Animations.IsWeaponWithCustomStates(fullType)
    return Animations.WeaponsWithCustomStates[fullType] ~= nil
end

function Animations.CheckStates(weapon)
    if not weapon then return false end
    local ammoCount = weapon:getCurrentAmmoCount()

    local stages = Animations.GetStatesTable(weapon:getFullType())
    if not stages then return end

    for _, stage in ipairs(stages) do
        if ammoCount >= stage.threshold then
            weapon:attachWeaponPart(instanceItem(stage.part), true)
        else
            local ammoItem = weapon:getWeaponPart(stage.slot)
            if ammoItem then
                weapon:detachWeaponPart(ammoItem)
            end
        end
    end
end

return Animations
