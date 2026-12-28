-- Sets GunworksGripAnim, which the AnimSet nodes check to hold and aim the gun.

local GripAnim = {}

GripAnim.ANIM_VARIABLE = "GunworksGripAnim"
GripAnim.FOREGRIP = "Foregrip"

---@class GunworksGripAnimHandler
---@field id       string
---@field fullType string | nil
---@field animId   string
---@field matches? fun(gun: HandWeapon): boolean
---@field variants table<string, GunworksGripAnimHandler> | nil

GripAnim.handlers = {}
GripAnim.byFullType = {}
GripAnim.matchers = {}
GripAnim.byPart = {}

--- Rebuilds the lookup tables.
function GripAnim.reindex()
    local byFullType = {}
    local matchers = {}
    local list = GripAnim.handlers
    for i = 1, #list do
        local handler = list[i]
        if handler.matches then
            matchers[#matchers + 1] = handler
        end
        if handler.fullType then
            byFullType[handler.fullType] = handler
        end
    end
    GripAnim.byFullType = byFullType
    GripAnim.matchers = matchers
end

---@param handler GunworksGripAnimHandler
function GripAnim.registerHandler(handler)
    if not handler or not handler.id then
        return
    end

    local list = GripAnim.handlers
    for i = 1, #list do
        if list[i].id == handler.id then
            list[i] = handler
            GripAnim.reindex()
            return
        end
    end

    list[#list + 1] = handler
    GripAnim.reindex()
end

---@nodiscard
---@return GunworksGripAnimHandler[]
function GripAnim.getHandlers()
    return GripAnim.handlers
end

---@param gun HandWeapon
---@nodiscard
---@return GunworksGripAnimHandler | nil
local function gripForParts(gun)
    local byPart = GripAnim.byPart
    local parts = gun:getAllWeaponParts()
    for i = 0, parts:size() - 1 do
        local handler = byPart[parts:get(i):getFullType()]
        if handler then
            return handler
        end
    end
    return nil
end

--- In order: matches, the gun, its installed parts.
---@param gun HandWeapon | nil
---@nodiscard
---@return GunworksGripAnimHandler | nil
function GripAnim.GetGripForGun(gun)
    if not instanceof(gun, "HandWeapon") then
        return nil
    end

    local handler = nil
    local matchers = GripAnim.matchers
    for i = 1, #matchers do
        if matchers[i].matches(gun) then
            handler = matchers[i]
            break
        end
    end
    handler = handler or GripAnim.byFullType[gun:getFullType()]

    if not handler then
        return gripForParts(gun)
    end
    if handler.variants then
        local part = gripForParts(gun)
        if part and handler.variants[part.animId] then
            return handler.variants[part.animId]
        end
    end
    return handler
end

--- The grip of the gun wins over this one.
---@param partFullType string
---@param profile      { animId: string }
function GripAnim.RegisterPart(partFullType, profile)
    if not partFullType or not profile or not profile.animId or profile.animId == "" then
        return
    end

    GripAnim.byPart[partFullType] = { id = "part:" .. partFullType, animId = profile.animId }
end

---@param entries table<string, { animId: string }>
function GripAnim.RegisterMultipleParts(entries)
    if not entries then
        return
    end
    for partFullType, profile in pairs(entries) do
        GripAnim.RegisterPart(partFullType, profile)
    end
end

---@param partFullType string
function GripAnim.RegisterForegrip(partFullType)
    GripAnim.RegisterPart(partFullType, { animId = GripAnim.FOREGRIP })
end

---@param partFullTypes string[]
function GripAnim.RegisterMultipleForegrips(partFullTypes)
    if not partFullTypes then
        return
    end
    for i = 1, #partFullTypes do
        GripAnim.RegisterForegrip(partFullTypes[i])
    end
end

--- variants = { Foregrip = "ForegripSMG" } changes the grip while a foregrip is installed.
---@param fullType string | nil
---@param profile  { animId: string, matches?: fun(gun: HandWeapon): boolean, id?: string, variants?: table<string, string> }
function GripAnim.RegisterWeapon(fullType, profile)
    if not profile or not profile.animId or profile.animId == "" then
        return
    end
    if not fullType and not profile.matches then
        return
    end

    local id = profile.id or fullType or profile.animId
    local variants = nil
    if profile.variants then
        variants = {}
        for partAnimId, animId in pairs(profile.variants) do
            variants[partAnimId] = { id = id .. "+" .. partAnimId, fullType = fullType, animId = animId }
        end
    end

    GripAnim.registerHandler({
        id = id,
        fullType = fullType,
        animId = profile.animId,
        matches = profile.matches,
        variants = variants,
    })
end

---@param entries table<string, { animId: string, variants: table<string, string> | nil }>
function GripAnim.RegisterMultipleWeapons(entries)
    if not entries then
        return
    end
    for fullType, profile in pairs(entries) do
        GripAnim.RegisterWeapon(fullType, profile)
    end
end

local lastGripByOnlineId = {}

---@param player IsoPlayer | nil
local function deriveGripForPlayer(player)
    if not player then
        return
    end

    local onlineId = player:getOnlineID()
    local desired = false

    local handler = GripAnim.GetGripForGun(player:getPrimaryHandItem())
    if handler then
        desired = handler.animId
    end

    if lastGripByOnlineId[onlineId] == desired then
        return
    end
    lastGripByOnlineId[onlineId] = desired

    if desired then
        player:setVariable(GripAnim.ANIM_VARIABLE, desired)
    else
        player:clearVariable(GripAnim.ANIM_VARIABLE)
    end
end

Events.OnPlayerUpdate.Add(deriveGripForPlayer)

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
            deriveGripForPlayer(players:get(i))
        end
    end)
end

return GripAnim
