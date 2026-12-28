local Magazine = require("WeaponSystems/Utils/Magazine")
local Ammo = require("WeaponSystems/Utils/Ammo")

---@class GunworksStackedGroup
---@field name           string
---@field magazines      string[]     one per side, in order
---@field animation      string | nil WeaponReloadType of the flip
---@field unloadDuration number | nil seconds
---@field loadDuration   number | nil seconds
---@field capacity       number | nil

---@class GunworksStackedPack
---@field group  GunworksStackedGroup
---@field side   integer
---@field rounds integer[]
---@field lists  table<integer, string[]>

local StackedMagazines = {}

StackedMagazines.STATE_KEY = "GW_Stacked"

--- Side going in, because each one moves in a different direction.
StackedMagazines.SIDE_VARIABLE = "GunworksStackedSide"

--- While set, Sync.lua plays the flip instead of the reload.
StackedMagazines.ANIM_VARIABLE = "GunworksStackedReload"

StackedMagazines.Groups = {}

StackedMagazines.Sides = {}

local warned = {}

local function warnOnce(message)
    if warned[message] then
        return
    end
    warned[message] = true
    print("[Gunworks/StackedMagazines] " .. message)
end

---@param name       string
---@param definition { magazines: string[], animation: string | nil, unloadDuration: number | nil, loadDuration: number | nil }
function StackedMagazines.RegisterMagazines(name, definition)
    if type(name) ~= "string" or name == "" or type(definition) ~= "table" then
        warnOnce("RegisterMagazines needs a name and a definition table")
        return
    end
    local magazines = definition.magazines
    if type(magazines) ~= "table" or #magazines < 2 then
        warnOnce("'" .. name .. "' needs at least two magazines, one per side")
        return
    end

    local old = StackedMagazines.Groups[name]
    if old then
        for i = 1, #old.magazines do
            local entry = StackedMagazines.Sides[old.magazines[i]]
            if entry and entry.group == old then
                StackedMagazines.Sides[old.magazines[i]] = nil
            end
        end
    end

    local group = {
        name = name,
        magazines = {},
        animation = definition.animation,
        unloadDuration = definition.unloadDuration,
        loadDuration = definition.loadDuration,
    }
    for i = 1, #magazines do
        group.magazines[i] = magazines[i]
        StackedMagazines.Sides[magazines[i]] = { group = group, side = i }
    end
    StackedMagazines.Groups[name] = group
end

-------------------------------------------------
-- Lookups
-------------------------------------------------

---@param fullType string | nil
---@return GunworksStackedGroup | nil group
---@return integer | nil side
function StackedMagazines.GetGroupForType(fullType)
    local entry = fullType and StackedMagazines.Sides[fullType]
    if not entry then
        return nil
    end
    return entry.group, entry.side
end

---@param item InventoryItem | nil
---@return boolean
function StackedMagazines.IsStackedMagazine(item)
    return item ~= nil and StackedMagazines.Sides[item:getFullType()] ~= nil
end

---@param group GunworksStackedGroup
---@return integer
function StackedMagazines.GetSideCapacity(group)
    if not group.capacity then
        local maxAmmo = instanceItem(group.magazines[1]):getMaxAmmo()
        group.capacity = math.max(1, math.floor(maxAmmo / #group.magazines))
    end
    return group.capacity
end

---@param gun HandWeapon
---@return boolean
function StackedMagazines.IsInGun(gun)
    return gun:isContainsClip() and StackedMagazines.Sides[gun:getMagazineType()] ~= nil
end

--- Nil without a pack, or if it was never split.
---@param gun HandWeapon
---@return table | nil state
---@return GunworksStackedGroup | nil group
function StackedMagazines.GetGunState(gun)
    if not StackedMagazines.IsInGun(gun) then
        return nil
    end
    local state = gun:getModData()[StackedMagazines.STATE_KEY]
    if type(state) ~= "table" then
        return nil
    end
    local group = StackedMagazines.Groups[state.group]
    if not group or StackedMagazines.Sides[gun:getMagazineType()].group ~= group then
        return nil
    end
    return state, group
end

--- getMagazineType() only updates on the client after the next equip.
---@param gun HandWeapon
---@return string | nil
function StackedMagazines.GetWellType(gun)
    local state, group = StackedMagazines.GetGunState(gun)
    if state then
        return group.magazines[state.side]
    end
    return gun:getMagazineType()
end

---@param state table
---@param group GunworksStackedGroup
---@return integer | nil
function StackedMagazines.GetNextSide(state, group)
    local count = #group.magazines
    for offset = 1, count - 1 do
        local side = ((state.side - 1 + offset) % count) + 1
        if (tonumber(state.rounds[side]) or 0) > 0 then
            return side
        end
    end
    return nil
end

---@param gun HandWeapon
---@return integer | nil side
---@return integer rounds
---@return string | nil magazineType
function StackedMagazines.PeekNextSide(gun)
    local state, group = StackedMagazines.GetGunState(gun)
    if not state then
        return nil, 0, nil
    end
    local side = StackedMagazines.GetNextSide(state, group)
    if not side then
        return nil, 0, nil
    end
    return side, tonumber(state.rounds[side]) or 0, group.magazines[side]
end

---@param gun HandWeapon
---@return integer
function StackedMagazines.GetReserveRounds(gun)
    local state = StackedMagazines.GetGunState(gun)
    if not state then
        return 0
    end
    local total = 0
    for side, rounds in pairs(state.rounds) do
        if side ~= state.side then
            total = total + (tonumber(rounds) or 0)
        end
    end
    return total
end

---@param gun HandWeapon
---@return string | nil
function StackedMagazines.GetAnimation(gun)
    local _, group = StackedMagazines.GetGunState(gun)
    return group and group.animation or nil
end

-------------------------------------------------
-- Round lists
-------------------------------------------------

---@param list table | nil
---@return string[] | nil
local function copyList(list)
    if type(list) ~= "table" or #list == 0 then
        return nil
    end
    local copy = {}
    for i = 1, #list do
        copy[i] = list[i]
    end
    return copy
end

---@param item InventoryItem
---@return string | nil
local function defaultRound(item)
    local ammoType = item:getAmmoType()
    return ammoType and ammoType:getItemKey() or nil
end

--- The missing rounds go at the bottom.
---@param list   string[] | nil
---@param count  integer
---@param filler string | nil
---@return string[] | nil
local function fitList(list, count, filler)
    if not list or count <= 0 then
        return nil
    end
    local fitted = {}
    local missing = count - #list
    if missing > 0 then
        if not filler then
            return nil
        end
        for i = 1, missing do
            fitted[i] = filler
        end
        for i = 1, #list do
            fitted[missing + i] = list[i]
        end
    else
        for i = 1, count do
            fitted[i] = list[#list - count + i]
        end
    end
    return fitted
end

-------------------------------------------------
-- Packs in the bag
-------------------------------------------------

---@param rounds   integer[]
---@param capacity integer
---@return integer | nil
local function lastSideWithRoom(rounds, capacity)
    for side = #rounds, 1, -1 do
        if rounds[side] < capacity then
            return side
        end
    end
    return nil
end

---@param rounds integer[]
---@return integer | nil
local function firstLoadedSide(rounds)
    for side = 1, #rounds do
        if rounds[side] > 0 then
            return side
        end
    end
    return nil
end

--- Nil for normal magazines.
---@param magazine InventoryItem
---@return GunworksStackedPack | nil
function StackedMagazines.ReadPack(magazine)
    local group = StackedMagazines.GetGroupForType(magazine:getFullType())
    if not group then
        return nil
    end
    local sides = #group.magazines
    local capacity = StackedMagazines.GetSideCapacity(group)
    local total = magazine:getCurrentAmmoCount()
    local modData = magazine:getModData()
    local list = fitList(copyList(modData.AmmoList), total, defaultRound(magazine))

    local rounds = {}
    for side = 1, sides do
        rounds[side] = 0
    end

    local kept = 0
    local saved = modData[StackedMagazines.STATE_KEY]
    if type(saved) == "table" and type(saved.rounds) == "table" then
        for side = 1, sides do
            rounds[side] = math.max(0, math.min(capacity, math.floor(tonumber(saved.rounds[side]) or 0)))
            kept = kept + rounds[side]
        end
        local unloaded = kept - total
        local side = sides
        while unloaded > 0 and side >= 1 do
            local taken = math.min(unloaded, rounds[side])
            rounds[side] = rounds[side] - taken
            unloaded = unloaded - taken
            side = side - 1
        end
        kept = math.min(kept, total)
    end

    local lists = {}
    local index = 0
    if list then
        for side = 1, sides do
            if rounds[side] > 0 then
                local sideList = {}
                for i = 1, rounds[side] do
                    sideList[i] = list[index + i]
                end
                lists[side] = sideList
            end
            index = index + rounds[side]
        end
    end

    for i = kept + 1, total do
        local side = lastSideWithRoom(rounds, capacity) or 1
        rounds[side] = rounds[side] + 1
        if list then
            lists[side] = lists[side] or {}
            lists[side][#lists[side] + 1] = list[i]
        end
    end

    return { group = group, side = firstLoadedSide(rounds) or 1, rounds = rounds, lists = lists }
end

---@param magazine InventoryItem
---@return string | nil
function StackedMagazines.GetSeatedType(magazine)
    local pack = StackedMagazines.ReadPack(magazine)
    return pack and pack.group.magazines[pack.side] or nil
end

---@param magazine InventoryItem
---@param group    GunworksStackedGroup
---@param rounds   integer[]
---@param lists    table<integer, string[]>
function StackedMagazines.WritePack(magazine, group, rounds, lists)
    local total = 0
    local named = false
    for side = 1, #group.magazines do
        total = total + (rounds[side] or 0)
        named = named or lists[side] ~= nil
    end

    local list = nil
    if named then
        local filler = defaultRound(magazine)
        list = {}
        for side = 1, #group.magazines do
            local count = rounds[side] or 0
            if count > 0 then
                local sideList = fitList(lists[side], count, filler)
                if not sideList then
                    list = nil
                    break
                end
                for i = 1, #sideList do
                    list[#list + 1] = sideList[i]
                end
            end
        end
    end

    local stored = {}
    for side = 1, #group.magazines do
        stored[side] = rounds[side] or 0
    end
    local modData = magazine:getModData()
    modData[StackedMagazines.STATE_KEY] = { group = group.name, rounds = stored }
    modData.AmmoList = copyList(list)
    magazine:setCurrentAmmoCount(total)
end

-------------------------------------------------
-- Packs in the gun (server / singleplayer)
-------------------------------------------------

---@param gun   HandWeapon
---@param group GunworksStackedGroup
---@param side  integer
local function setWellSide(gun, group, side)
    local magazineType = group.magazines[side]
    gun:setMagazineType(magazineType)
    Magazine.SaveMagazineType(gun, magazineType)
    gun:setMaxAmmo(StackedMagazines.GetSideCapacity(group))
end

--- Leaves one side on the item and the rest on the gun.
---@param gun      HandWeapon
---@param magazine InventoryItem
---@param pack     GunworksStackedPack
---@return table undo
function StackedMagazines.PresentSide(gun, magazine, pack)
    local modData = magazine:getModData()
    local undo = {
        count = magazine:getCurrentAmmoCount(),
        list = modData.AmmoList,
        gunState = gun:getModData()[StackedMagazines.STATE_KEY],
    }

    local rounds, lists = {}, {}
    for side = 1, #pack.group.magazines do
        rounds[side] = pack.rounds[side]
        lists[side] = copyList(pack.lists[side])
    end
    magazine:setCurrentAmmoCount(rounds[pack.side])
    modData.AmmoList = lists[pack.side]
    rounds[pack.side] = 0
    lists[pack.side] = nil

    gun:getModData()[StackedMagazines.STATE_KEY] = {
        group = pack.group.name,
        side = pack.side,
        rounds = rounds,
        lists = lists,
    }
    return undo
end

---@param gun      HandWeapon
---@param magazine InventoryItem
---@param undo     table
function StackedMagazines.UndoPresentSide(gun, magazine, undo)
    magazine:setCurrentAmmoCount(undo.count)
    magazine:getModData().AmmoList = undo.list
    gun:getModData()[StackedMagazines.STATE_KEY] = undo.gunState
end

---@param gun  HandWeapon
---@param pack GunworksStackedPack
function StackedMagazines.SeatPack(gun, pack)
    setWellSide(gun, pack.group, pack.side)
end

---@param gun HandWeapon
function StackedMagazines.ForgetGunState(gun)
    local modData = gun:getModData()
    if modData[StackedMagazines.STATE_KEY] ~= nil and not StackedMagazines.IsInGun(gun) then
        modData[StackedMagazines.STATE_KEY] = nil
    end
end

---@param gun HandWeapon
---@return string[] | nil list
---@return string | nil chambered
local function splitChamber(gun)
    local list = copyList(gun:getModData().AmmoList)
    local chambered = nil
    if list and gun:isRoundChambered() then
        chambered = table.remove(list)
    end
    return copyList(list), chambered
end

--- The chambered round stays in the gun.
---@param character IsoGameCharacter
---@param gun       HandWeapon
---@return boolean flipped
function StackedMagazines.FlipSides(character, gun)
    local state, group = StackedMagazines.GetGunState(gun)
    if not state then
        return false
    end
    local nextSide = StackedMagazines.GetNextSide(state, group)
    if not nextSide then
        return false
    end

    local rounds, lists = {}, {}
    for side = 1, #group.magazines do
        rounds[side] = tonumber(state.rounds[side]) or 0
        lists[side] = copyList(state.lists and state.lists[side])
    end
    local wellList, chambered = splitChamber(gun)
    rounds[state.side] = gun:getCurrentAmmoCount()
    lists[state.side] = wellList

    local seatedList = lists[nextSide] or {}
    if chambered then
        seatedList[#seatedList + 1] = chambered
    end
    gun:setCurrentAmmoCount(rounds[nextSide])
    rounds[nextSide] = 0
    lists[nextSide] = nil

    local modData = gun:getModData()
    modData.AmmoList = copyList(seatedList)
    modData[StackedMagazines.STATE_KEY] = { group = group.name, side = nextSide, rounds = rounds, lists = lists }
    setWellSide(gun, group, nextSide)

    syncHandWeaponFields(character, gun)
    Ammo.SyncAmmoListToClient(character, gun)
    return true
end

--- The new item is not in any inventory yet.
---@param gun HandWeapon
---@return InventoryItem | nil
function StackedMagazines.TakePack(gun)
    if not StackedMagazines.IsInGun(gun) then
        return nil
    end
    local group = StackedMagazines.GetGroupForType(gun:getMagazineType())
    local state = StackedMagazines.GetGunState(gun)
    local wellList, chambered = splitChamber(gun)
    local pack = instanceItem(group.magazines[1])

    if state then
        local rounds, lists = {}, {}
        for side = 1, #group.magazines do
            rounds[side] = tonumber(state.rounds[side]) or 0
            lists[side] = copyList(state.lists and state.lists[side])
        end
        rounds[state.side] = gun:getCurrentAmmoCount()
        lists[state.side] = wellList
        StackedMagazines.WritePack(pack, group, rounds, lists)
    else
        pack:setCurrentAmmoCount(gun:getCurrentAmmoCount())
        pack:getModData().AmmoList = wellList
    end

    local modData = gun:getModData()
    modData[StackedMagazines.STATE_KEY] = nil
    modData.AmmoList = chambered and { chambered } or nil
    gun:setContainsClip(false)
    gun:setCurrentAmmoCount(0)
    gun:setMagazineType(group.magazines[1])
    gun:setMaxAmmo(pack:getMaxAmmo())
    Magazine.ClearMagazineType(gun)
    return pack
end

---@param character IsoGameCharacter
---@param gun       HandWeapon
---@return InventoryItem | nil
function StackedMagazines.EjectPack(character, gun)
    local pack = StackedMagazines.TakePack(gun)
    if not pack then
        return nil
    end
    local inventory = character:getInventory()
    inventory:AddItem(pack)
    sendAddItemToContainer(inventory, pack)
    syncHandWeaponFields(character, gun)
    Ammo.SyncAmmoListToClient(character, gun)
    return pack
end

--- RestoreMagazineType sets the capacity of the whole pack.
---@param gun HandWeapon
function StackedMagazines.ApplySideCapacity(gun)
    local state, group = StackedMagazines.GetGunState(gun)
    if state then
        gun:setMaxAmmo(StackedMagazines.GetSideCapacity(group))
    end
end

-------------------------------------------------
-- Reload key (client / singleplayer)
-------------------------------------------------

---@param playerObj IsoPlayer
---@param gun       HandWeapon
---@return boolean
local function isFlipQueued(playerObj, gun)
    local actions = ISTimedActionQueue.getTimedActionQueue(playerObj).queue
    for i = 1, #actions do
        local action = actions[i]
        if action.Type == "ISStackedMagazine" and action.gun:getID() == gun:getID() then
            return true
        end
    end
    return false
end

--- False when a normal reload should happen.
---@param playerObj IsoPlayer
---@param gun       HandWeapon
---@return boolean handled
function StackedMagazines.BeginReload(playerObj, gun)
    local state, group = StackedMagazines.GetGunState(gun)
    if not state then
        return false
    end
    if isFlipQueued(playerObj, gun) then
        return true
    end
    if not StackedMagazines.GetNextSide(state, group) then
        return false
    end
    ISTimedActionQueue.add(ISStackedMagazine:new(playerObj, gun))
    return true
end

return StackedMagazines
