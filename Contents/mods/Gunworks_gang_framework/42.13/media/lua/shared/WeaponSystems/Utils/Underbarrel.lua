local StatsFactory = require("WeaponSystems/Utils/StatsFactory")
local Ammo = require("WeaponSystems/Utils/Ammo")

local Underbarrel = {}

Underbarrel.UnderbarrelAttachments = {}
Underbarrel.WeaponRules = {}
Underbarrel.StatePreservers = {}

Underbarrel.MODE_SOURCE_ATTACHMENT = "attachment"
Underbarrel.MODEL_HOST = "host"
Underbarrel.MODEL_SELF = "self"

--- KEY_SELF_SNAPSHOT is saved on the main weapon, the rest on the underbarrel one.
local KEY_MODE = "GW_UBMode"
local KEY_WEAPON_TYPE = "GW_UBWeaponType"
local KEY_ATTACHMENT = "GW_UBAttachment"
local KEY_MODEL = "GW_UBModel"
local KEY_HOST_SNAPSHOT = "GW_UBHostSnapshot"
local KEY_HOST_SPRITE = "GW_UBHostSprite"
local KEY_HOST_TYPE = "GW_UBHostType"
local KEY_SELF_SNAPSHOT = "GW_UBSelfSnapshot"

--- Keys that are never copied between the weapons.
local function IsReservedModDataKey(key)
    if type(key) ~= "string" then return true end
    return key:sub(1, 5) == "GW_UB"
end

-------------------------------------------------
-- Registration
-------------------------------------------------

--- Register an underbarrel attachment and the weapon it swaps to.
--- config = {
---   attachment = string,          attachment (or integrated) part fullType
---   weapon     = string,          standalone underbarrel weapon fullType
---   model      = "host" | "self"  "host" (default) keeps the host weapon's model/sprite on
--- }
function Underbarrel.Register(config)
    if type(config) ~= "table" then return end
    if not config.attachment or not config.weapon then return end

    local model = config.model
    if model ~= Underbarrel.MODEL_SELF then model = Underbarrel.MODEL_HOST end

    Underbarrel.UnderbarrelAttachments[config.attachment] = {
        attachment = config.attachment,
        type       = config.weapon,
        model      = model,
    }
end

--- For a single main weapon. Wins over Register.
---
---   { attachments = { "<part>", ... }, weapon = "<weapon>", model = "host" or "self" }
function Underbarrel.RegisterWeaponRule(hostType, config)
    if type(hostType) ~= "string" or type(config) ~= "table" then return end
    if type(config.attachments) ~= "table" or not config.weapon then return end

    local model = config.model
    if model ~= Underbarrel.MODEL_SELF then model = Underbarrel.MODEL_HOST end

    local rules = Underbarrel.WeaponRules[hostType] or {}
    for i = 1, #config.attachments do
        local attachment = config.attachments[i]
        rules[attachment] = { attachment = attachment, type = config.weapon, model = model }
    end
    Underbarrel.WeaponRules[hostType] = rules
end

--- Old name, kept for other mods.
function Underbarrel.RegisterUnderbarrelAttachment(attachmentType, underbarrelType)
    Underbarrel.Register({ attachment = attachmentType, weapon = underbarrelType, model = Underbarrel.MODEL_HOST })
end

--- For state outside modData, with snapshot(weapon) and restore(weapon, data).
function Underbarrel.RegisterStatePreserver(id, handlers)
    if not id or type(handlers) ~= "table" then return end
    if type(handlers.snapshot) ~= "function" or type(handlers.restore) ~= "function" then return end

    for i = 1, #Underbarrel.StatePreservers do
        local preserver = Underbarrel.StatePreservers[i]
        if preserver.id == id then
            preserver.snapshot = handlers.snapshot
            preserver.restore = handlers.restore
            return
        end
    end

    Underbarrel.StatePreservers[#Underbarrel.StatePreservers + 1] = {
        id = id,
        snapshot = handlers.snapshot,
        restore = handlers.restore,
    }
end

local function DisplayMessage(character, messageKey)
    character:Say(getText(messageKey), 0.55, 0.55, 0.55, UIFont.Dialogue, 0, "default")
end

local function IsRangedWeapon(weapon)
    return weapon ~= nil and instanceof(weapon, "HandWeapon") and weapon:isRanged()
end

--- The rule of the main weapon wins over Register.
local function GetPartEntry(weapon, part)
    local fullType = part:getFullType()
    local rules = Underbarrel.WeaponRules[weapon:getFullType()]
    if rules and rules[fullType] then return rules[fullType] end
    return Underbarrel.UnderbarrelAttachments[fullType]
end

local function GetAttachmentEntry(weapon)
    if not weapon then return nil end

    local part = weapon:getWeaponPart("Underbarrel") or weapon:getWeaponPart("UnderbarrelIntegrated")
    local entry = part and GetPartEntry(weapon, part)
    if entry then return entry end

    local parts = weapon:getAllWeaponParts()
    if not parts then return nil end
    for i = 0, parts:size() - 1 do
        local candidate = parts:get(i)
        entry = candidate and GetPartEntry(weapon, candidate)
        if entry then return entry end
    end
    return nil
end

--- Nil for bullets that are not registered.
local function AmmoEnumFromKey(bulletKey)
    if not bulletKey then return nil end
    return Ammo.GetEnumForBullet(bulletKey)
end

--- Skips userdata and functions.
local function DeepCopyData(value)
    local valueType = type(value)
    if valueType == "number" or valueType == "string" or valueType == "boolean" then
        return value
    end
    if valueType ~= "table" then return nil end

    local copy = {}
    for key, item in pairs(value) do
        local keyType = type(key)
        if keyType == "string" or keyType == "number" then
            local copiedItem = DeepCopyData(item)
            if copiedItem ~= nil then copy[key] = copiedItem end
        end
    end
    return copy
end

--- Skips the reserved keys.
local function CopyModData(modData)
    local copy = {}
    for key, value in pairs(modData) do
        if not IsReservedModDataKey(key) then
            local copiedValue = DeepCopyData(value)
            if copiedValue ~= nil then copy[key] = copiedValue end
        end
    end
    return copy
end

--- Ignores canDetach.
local function DetachAllParts(weapon)
    local attached = weapon:getAllWeaponParts()
    if not attached or attached:size() == 0 then return end

    local parts = {}
    for i = 0, attached:size() - 1 do
        parts[#parts + 1] = attached:get(i)
    end
    for i = 1, #parts do
        weapon:detachWeaponPart(parts[i])
    end
end

--- Replaces the parts of target with copies of the ones on host.
local function CloneHostParts(target, host)
    if not target or not host then return end

    DetachAllParts(target)

    local hostParts = host:getAllWeaponParts()
    if not hostParts then return end
    for i = 0, hostParts:size() - 1 do
        local part = hostParts:get(i)
        if part then
            local clone = instanceItem(part:getFullType())
            if clone and instanceof(clone, "WeaponPart") then
                target:attachWeaponPart(clone, true)
            end
        end
    end
end

--- Makes target look like host.
local function ApplyHostModelMask(target, host)
    if not target or not host then return end

    target:setWeaponSprite(host:getWeaponSprite())

    local icon = host:getIcon()
    if icon then target:setIcon(icon) end

    local modelParts = host:getModelWeaponPart()
    if modelParts then target:setModelWeaponPart(modelParts) end
end

--- The model is not saved with the game.
local function ReassertHostAppearance(weapon)
    local modData = weapon:getModData()
    if modData[KEY_MODE] ~= true or modData[KEY_MODEL] ~= Underbarrel.MODEL_HOST then return end

    local hostSprite = modData[KEY_HOST_SPRITE]
    if hostSprite and weapon:getWeaponSprite() ~= hostSprite then
        weapon:setWeaponSprite(hostSprite)
    end

    local hostType = modData[KEY_HOST_TYPE]
    if not hostType then return end
    local template = instanceItem(hostType)
    if not template then return end

    local modelParts = template:getModelWeaponPart()
    if modelParts then weapon:setModelWeaponPart(modelParts) end

    local icon = template:getIcon()
    if icon then weapon:setIcon(icon) end
end

local function SnapshotAmmo(weapon)
    local ammoType = weapon:getAmmoType()
    return {
        currentAmmoCount    = weapon:getCurrentAmmoCount(),
        roundChambered      = weapon:isRoundChambered(),
        spentRoundChambered = weapon:isSpentRoundChambered(),
        spentRoundCount     = weapon:getSpentRoundCount(),
        jammed              = weapon:isJammed(),
        containsClip        = weapon:isContainsClip(),
        magazineType        = weapon:getMagazineType(),
        maxAmmo             = weapon:getMaxAmmo(),
        ammoType            = ammoType and ammoType:getItemKey() or nil,
        fireMode            = weapon:getFireMode(),
        ammoList            = Ammo.CopyAmmoList(weapon:getModData().AmmoList),
    }
end

local function SnapshotParts(weapon)
    local snapshot = {}
    local parts = weapon:getAllWeaponParts()
    if not parts then return snapshot end

    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part then
            snapshot[#snapshot + 1] = {
                type      = part:getFullType(),
                partType  = part:getPartType(),
                condition = part:getCondition(),
                modData   = DeepCopyData(part:getModData()),
            }
        end
    end
    return snapshot
end

--- Everything needed to rebuild the weapon.
local function BuildSnapshot(weapon)
    local modData = weapon:getModData()
    local hasCustomName = weapon:isCustomName() and modData.customName ~= nil

    local snapshot = {
        type             = weapon:getFullType(),
        condition        = weapon:getCondition(),
        conditionMax     = weapon:getConditionMax(),
        haveBeenRepaired = weapon:getHaveBeenRepaired(),
        weaponSprite     = weapon:getWeaponSprite(),
        customName       = hasCustomName and tostring(modData.customName) or nil,
        ammo             = SnapshotAmmo(weapon),
        parts            = SnapshotParts(weapon),
        modData          = CopyModData(modData),
        preservers       = {},
    }

    for i = 1, #Underbarrel.StatePreservers do
        local preserver = Underbarrel.StatePreservers[i]
        local data = preserver.snapshot(weapon)
        if data ~= nil then
            snapshot.preservers[preserver.id] = DeepCopyData(data)
        end
    end
    return snapshot
end

--- A new weapon can spawn with random parts.
local function RestoreParts(weapon, parts)
    DetachAllParts(weapon)
    if not parts then return end

    for i = 1, #parts do
        local saved = parts[i]
        local partItem = instanceItem(saved.type)
        if partItem and instanceof(partItem, "WeaponPart") then
            weapon:attachWeaponPart(partItem)

            local attached = saved.partType and weapon:getWeaponPart(saved.partType) or nil
            if attached and attached:getFullType() == saved.type then
                if saved.condition ~= nil then attached:setCondition(saved.condition) end
                if saved.modData then
                    local partModData = attached:getModData()
                    for key, value in pairs(saved.modData) do
                        partModData[key] = value
                    end
                end
            end
        end
    end
end

--- The magazine type goes before setContainsClip, or the game ignores it.
local function RestoreAmmo(weapon, ammo)
    if not ammo then return end

    if ammo.magazineType then
        weapon:setMagazineType(ammo.magazineType)
        local magazine = instanceItem(ammo.magazineType)
        if magazine then weapon:setMaxAmmo(magazine:getMaxAmmo()) end
    elseif ammo.maxAmmo then
        weapon:setMaxAmmo(ammo.maxAmmo)
    end

    local ammoEnum = AmmoEnumFromKey(ammo.ammoType)
    if ammoEnum then weapon:setAmmoType(ammoEnum) end

    weapon:setCurrentAmmoCount(ammo.currentAmmoCount or 0)
    weapon:setRoundChambered(ammo.roundChambered == true)
    weapon:setSpentRoundChambered(ammo.spentRoundChambered == true)
    weapon:setSpentRoundCount(ammo.spentRoundCount or 0)
    weapon:setJammed(ammo.jammed == true)
    if ammo.containsClip ~= nil then weapon:setContainsClip(ammo.containsClip == true) end

    weapon:getModData().AmmoList = Ammo.CopyAmmoList(ammo.ammoList)
end

--- New weapon from a snapshot.
local function RebuildFromSnapshot(snapshot)
    if not snapshot or not snapshot.type then return nil end

    local weapon = instanceItem(snapshot.type)
    if not weapon or not instanceof(weapon, "HandWeapon") then return nil end

    RestoreParts(weapon, snapshot.parts)

    if snapshot.modData then
        local modData = weapon:getModData()
        for key, value in pairs(snapshot.modData) do
            if not IsReservedModDataKey(key) then modData[key] = value end
        end
    end

    if snapshot.conditionMax and snapshot.conditionMax > 0 then
        weapon:setConditionMax(snapshot.conditionMax)
    end
    if snapshot.condition ~= nil then weapon:setCondition(snapshot.condition) end
    if snapshot.haveBeenRepaired then weapon:setHaveBeenRepaired(snapshot.haveBeenRepaired) end
    if snapshot.weaponSprite and snapshot.weaponSprite ~= "" and weapon:getWeaponSprite() ~= snapshot.weaponSprite then
        weapon:setWeaponSprite(snapshot.weaponSprite)
    end
    if snapshot.customName and snapshot.customName ~= "" then
        weapon:setName(snapshot.customName)
        weapon:setCustomName(true)
    end

    RestoreAmmo(weapon, snapshot.ammo)

    if snapshot.preservers then
        for i = 1, #Underbarrel.StatePreservers do
            local preserver = Underbarrel.StatePreservers[i]
            local data = snapshot.preservers[preserver.id]
            if data ~= nil then preserver.restore(weapon, data) end
        end
    end

    StatsFactory.ReapplyAllModifiers(weapon)

    if snapshot.ammo and snapshot.ammo.fireMode then
        weapon:setFireMode(snapshot.ammo.fireMode)
    end

    return weapon
end

local function CaptureHotbarSlot(player, weapon)
    if not getPlayerHotbar then return nil end
    local hotBar = getPlayerHotbar(player:getPlayerNum())
    if not hotBar or not hotBar:isInHotbar(weapon) then return nil end

    local slotIndex = weapon:getAttachedSlot()
    local available = hotBar.availableSlot[slotIndex]
    if not available or not available.def then return nil end

    return {
        slotIndex  = slotIndex,
        slotDef    = available.def,
        attachment = available.def.attachments[weapon:getAttachmentType()],
    }
end

local function RestoreHotbarSlot(player, weapon, slot)
    if not slot or not weapon or not getPlayerHotbar then return end
    local hotBar = getPlayerHotbar(player:getPlayerNum())
    if not hotBar then return end

    local attachment = slot.slotDef.attachments[weapon:getAttachmentType()] or slot.attachment
    hotBar:attachItem(weapon, attachment, slot.slotIndex, slot.slotDef, false)
    hotBar.needsRefresh = true
    hotBar:update()
end

local function ReplaceEquipped(player, oldWeapon, newWeapon)
    local inventory = player:getInventory()
    local sourceContainer = oldWeapon:getContainer() or inventory

    player:removeFromHands(oldWeapon)
    sourceContainer:Remove(oldWeapon)
    sendRemoveItemFromContainer(sourceContainer, oldWeapon)

    local equipped = inventory:AddItem(newWeapon) or newWeapon
    sendAddItemToContainer(inventory, equipped)
    if isServer() then sendItemStats(equipped) end

    player:setPrimaryHandItem(equipped)
    if equipped:isTwoHandWeapon() then
        player:setSecondaryHandItem(equipped)
    else
        player:setSecondaryHandItem(nil)
    end
    player:resetEquippedHandsModels()

    syncHandWeaponFields(player, equipped)
    if isServer() then
        sendEquip(player)
    else
        local playerInv = getPlayerInventory(player:getPlayerNum())
        if playerInv then playerInv:refreshBackpacks() end
    end

    return equipped
end

local function RefundAmmo(player, underbarrelType, ammo)
    if not ammo then return end
    local inventory = player:getInventory()

    local function give(bulletKey)
        local bullet = instanceItem(bulletKey)
        if bullet then
            inventory:AddItem(bullet)
            sendAddItemToContainer(inventory, bullet)
        end
    end

    local bulletKeys = ammo.ammoList
    if bulletKeys and #bulletKeys > 0 then
        for i = 1, #bulletKeys do
            give(bulletKeys[i])
        end
        return
    end

    local count = ammo.currentAmmoCount or 0
    if count <= 0 then return end

    local bulletKey = ammo.ammoType
    if not bulletKey then
        local template = instanceItem(underbarrelType)
        local ammoType = template and template:getAmmoType()
        bulletKey = ammoType and ammoType:getItemKey() or nil
    end
    if not bulletKey then return end

    for _ = 1, count do
        give(bulletKey)
    end
end

--- The main weapon is also saved on the player, see RecoverLostHost.
---@param oldWeapon HandWeapon
---@param player    IsoPlayer
---@param entering  boolean
---@param silent    boolean | nil
---@return HandWeapon | nil equipped
function Underbarrel.PerformSwap(oldWeapon, player, entering, silent)
    if not IsRangedWeapon(oldWeapon) or not player then return nil end
    if player:getPrimaryHandItem() ~= oldWeapon then return nil end

    local newWeapon

    if entering then
        if Underbarrel.IsWeaponInUnderbarrelMode(oldWeapon) then return nil end

        local entry = GetAttachmentEntry(oldWeapon)
        if not entry then return nil end

        local hostSnapshot = BuildSnapshot(oldWeapon)
        local selfSnapshot = oldWeapon:getModData()[KEY_SELF_SNAPSHOT]

        if type(selfSnapshot) == "table" and selfSnapshot.type == entry.type then
            newWeapon = RebuildFromSnapshot(selfSnapshot)
        end
        newWeapon = newWeapon or instanceItem(entry.type)
        if not newWeapon then return nil end

        local newModData = newWeapon:getModData()
        newModData[KEY_MODE] = true
        newModData[KEY_WEAPON_TYPE] = entry.type
        newModData[KEY_ATTACHMENT] = entry.attachment
        newModData[KEY_MODEL] = entry.model
        newModData[KEY_HOST_SNAPSHOT] = hostSnapshot
        newModData[KEY_HOST_SPRITE] = oldWeapon:getWeaponSprite()
        newModData[KEY_HOST_TYPE] = oldWeapon:getFullType()

        CloneHostParts(newWeapon, oldWeapon)
        if entry.model == Underbarrel.MODEL_HOST then
            ApplyHostModelMask(newWeapon, oldWeapon)
        end
    else
        if not Underbarrel.IsWeaponInUnderbarrelMode(oldWeapon) then return nil end

        local hostSnapshot = oldWeapon:getModData()[KEY_HOST_SNAPSHOT]
        local selfSnapshot = BuildSnapshot(oldWeapon)

        if type(hostSnapshot) == "table" then
            newWeapon = RebuildFromSnapshot(hostSnapshot)
            if not newWeapon and hostSnapshot.type then
                newWeapon = instanceItem(hostSnapshot.type)
            end
        end
        if not newWeapon then return nil end

        newWeapon:getModData()[KEY_SELF_SNAPSHOT] = selfSnapshot
    end

    local hotbarSlot = CaptureHotbarSlot(player, oldWeapon)
    local equipped = ReplaceEquipped(player, oldWeapon, newWeapon)
    RestoreHotbarSlot(player, equipped, hotbarSlot)

    local playerModData = player:getModData()
    if entering then
        playerModData[KEY_HOST_SNAPSHOT] = equipped:getModData()[KEY_HOST_SNAPSHOT]
    else
        playerModData[KEY_HOST_SNAPSHOT] = nil
    end

    if not silent then
        DisplayMessage(player, entering and "Using underbarrel weapon" or "Using main weapon")
    end

    return equipped
end

function Underbarrel.IsWeaponInUnderbarrelMode(weapon)
    return weapon ~= nil and weapon:getModData()[KEY_MODE] == true
end

function Underbarrel.CanSwapToUnderbarrel(weapon)
    if not IsRangedWeapon(weapon) then return false end
    if Underbarrel.IsWeaponInUnderbarrelMode(weapon) then return false end
    return GetAttachmentEntry(weapon) ~= nil
end

function Underbarrel.CanToggleUnderbarrel(weapon)
    if not IsRangedWeapon(weapon) then return false end
    if Underbarrel.IsWeaponInUnderbarrelMode(weapon) then return true end
    return Underbarrel.CanSwapToUnderbarrel(weapon)
end

function Underbarrel.IsUsingUnderbarrel(player)
    if not player then return false end
    return Underbarrel.IsWeaponInUnderbarrelMode(player:getPrimaryHandItem())
end

function Underbarrel.GetModeUnderbarrelType(weapon)
    if not weapon then return nil end
    return weapon:getModData()[KEY_WEAPON_TYPE]
end

function Underbarrel.IsUnderbarrelModeWeaponType(weapon, underbarrelType)
    if not weapon or not underbarrelType then return false end
    return Underbarrel.GetModeUnderbarrelType(weapon) == underbarrelType
end

function Underbarrel.GetAttachmentEntry(weapon)
    return GetAttachmentEntry(weapon)
end

function Underbarrel.GetModeState(weapon)
    if not weapon then
        return { isUnderbarrelMode = false, underbarrelType = nil, modeSource = nil }
    end

    local inMode = Underbarrel.IsWeaponInUnderbarrelMode(weapon)
    return {
        isUnderbarrelMode = inMode,
        underbarrelType   = weapon:getModData()[KEY_WEAPON_TYPE],
        modeSource        = inMode and Underbarrel.MODE_SOURCE_ATTACHMENT or nil,
    }
end

--- In multiplayer the client asks the server.
function Underbarrel.ToggleUnderbarrel(weapon, player)
    if not weapon or not player then return false end
    if not Underbarrel.CanToggleUnderbarrel(weapon) then return false end
    if player:getPrimaryHandItem() ~= weapon then return false end

    local entering = not Underbarrel.IsWeaponInUnderbarrelMode(weapon)

    if isClient() then
        DisplayMessage(player, entering and "Using underbarrel weapon" or "Using main weapon")
        sendClientCommand(player, "SWMG", "underbarrelMode", {
            itemId = weapon:getID(),
            action = entering and "enter" or "exit",
        })
    else
        Underbarrel.PerformSwap(weapon, player, entering, false)
    end

    return true
end

--- Removes a part from a saved weapon.
local function PruneSnapshotPart(snapshot, removedPart)
    if type(snapshot) ~= "table" or type(snapshot.parts) ~= "table" then return end

    local fullType = removedPart:getFullType()
    local partType = removedPart:getPartType()

    local kept = {}
    for i = 1, #snapshot.parts do
        local saved = snapshot.parts[i]
        local removed = saved and (saved.type == fullType or (partType and saved.partType == partType))
        if not removed then kept[#kept + 1] = saved end
    end
    snapshot.parts = kept
end

--- Also removes the part from the saved main weapon, or switching back would duplicate it.
function Underbarrel.HandleAttachmentRemoval(weapon, removedPart, player)
    if not weapon or not removedPart then return end

    local modData = weapon:getModData()

    if modData[KEY_MODE] == true then
        PruneSnapshotPart(modData[KEY_HOST_SNAPSHOT], removedPart)
        if player then
            PruneSnapshotPart(player:getModData()[KEY_HOST_SNAPSHOT], removedPart)
        end
        return
    end

    local entry = GetPartEntry(weapon, removedPart)
    if not entry then return end

    local selfSnapshot = modData[KEY_SELF_SNAPSHOT]
    modData[KEY_SELF_SNAPSHOT] = nil

    if player and type(selfSnapshot) == "table" then
        RefundAmmo(player, entry.type, selfSnapshot.ammo)
    end
end

--- The weapon can be saved while switched, but not its model.
function Underbarrel.RestoreOnLoad(weapon)
    if not weapon then return end
    if not Underbarrel.IsWeaponInUnderbarrelMode(weapon) then return end
    ReassertHostAppearance(weapon)
end

--- The game does not send the model to other players.
function Underbarrel.ApplyRemoteModelMask(weapon, model, hostSprite, hostType)
    if not weapon or model ~= Underbarrel.MODEL_HOST then return end

    local modData = weapon:getModData()
    modData[KEY_MODE] = true
    modData[KEY_MODEL] = model
    modData[KEY_HOST_SPRITE] = hostSprite
    modData[KEY_HOST_TYPE] = hostType
    ReassertHostAppearance(weapon)
end

local function ContainerHasUnderbarrelWeapon(container)
    if not container then return false end

    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if instanceof(item, "HandWeapon") and item:getModData()[KEY_MODE] == true then
                return true
            end
            if item.getInventory and item:getInventory() and ContainerHasUnderbarrelWeapon(item:getInventory()) then
                return true
            end
        end
    end
    return false
end

--- Gives the main weapon back if the underbarrel one was lost.
function Underbarrel.RecoverLostHost(player)
    if not player then return end
    if isClient() then return end

    local playerModData = player:getModData()
    local snapshot = playerModData[KEY_HOST_SNAPSHOT]
    if type(snapshot) ~= "table" then
        playerModData[KEY_HOST_SNAPSHOT] = nil
        return
    end

    if ContainerHasUnderbarrelWeapon(player:getInventory()) then return end

    local host = RebuildFromSnapshot(snapshot) or (snapshot.type and instanceItem(snapshot.type))
    if host then
        local inventory = player:getInventory()
        inventory:AddItem(host)
        sendAddItemToContainer(inventory, host)
    end
    playerModData[KEY_HOST_SNAPSHOT] = nil
end

-- Restoring the stats also resets the model.
StatsFactory.RegisterRestoreHandler("Underbarrel", function (weapon)
    if not weapon then return end

    local modData = weapon:getModData()
    if modData[KEY_MODE] == true and modData[KEY_MODEL] == Underbarrel.MODEL_HOST
        and modData[KEY_HOST_SPRITE] and weapon:getWeaponSprite() ~= modData[KEY_HOST_SPRITE] then
        weapon:setWeaponSprite(modData[KEY_HOST_SPRITE])
    end
end)

return Underbarrel
