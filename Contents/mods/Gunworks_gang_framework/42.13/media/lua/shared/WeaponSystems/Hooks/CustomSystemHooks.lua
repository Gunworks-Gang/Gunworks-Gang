require("TimedActions/ISReloadWeaponAction")
require("TimedActions/ISLoadBulletsInMagazine")
require("TimedActions/ISUnloadBulletsFromMagazine")
require("TimedActions/ISInsertMagazine")
require("TimedActions/ISEjectMagazine")
require("TimedActions/ISRackFirearm")
require("TimedActions/ISChamberRound")

local Magazine = require("WeaponSystems/Utils/Magazine")
local SpeedLoader = require("WeaponSystems/Utils/SpeedLoader")
local Ammo = require("WeaponSystems/Utils/Ammo")
local Bayonet = require("WeaponSystems/Utils/Bayonet")
local OrdnanceFactory = require("ExplosivesSystems/OrdnanceFactory")
local RateOfFire = require("WeaponSystems/Utils/RateOfFire")
local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
local Animations = require("WeaponSystems/Utils/Animations")
local ReloadRules = require("WeaponSystems/ReloadAnim/Rules")

if getActivatedMods():contains("HBVCEFb42") then
    require("SpentCasingPhysics/TimedActionsHooks")
end
-------------------------------------------------
--- Extra items used per round, such as a powder charge or a percussion cap.
--- -------------------------------------------------
local function gwHasAllConsumeItems(character, consumes)
    local inv = character:getInventory()
    for i = 1, #consumes do
        local items = inv:getSomeTypeRecurse(consumes[i], 1)
        if not items or items:isEmpty() then
            return false
        end
    end
    return true
end

local function gwConsumeReloadItems(character, consumes)
    local inv = character:getInventory()
    for i = 1, #consumes do
        local items = inv:getSomeTypeRecurse(consumes[i], 1)
        if items and not items:isEmpty() then
            local item = items:get(0)
            if instanceof(item, "DrainableComboItem") then
                item:Use(false, false, isServer())
            else
                inv:Remove(item)
                sendRemoveItemFromContainer(inv, item)
            end
        end
    end
end

-------------------------------------------------
-- BeginAutomaticReload (MagazineProfile + SpeedLoader support)
-------------------------------------------------
local ISReloadWeaponAction_BeginAutomaticReload = ISReloadWeaponAction.BeginAutomaticReload
local function ReloadBestMagazineForGun(playerObj, gun)
    local magazine = gun:getBestMagazine(playerObj)
    local ammoCount = Magazine.reloadMagazine(playerObj, magazine)
    if not magazine or ammoCount == 0 then
        return
    end
    ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
end

local function BeginAutomaticSpeedLoaderReload(playerObj, gun)
    if gun:getCurrentAmmoCount() > 0 then
        return false
    end

    if gun:haveChamber() and gun:isRoundChambered() then
        return false
    end

    if gun:isJammed() then
        return false
    end

    local speedLoader = SpeedLoader.GetBestSpeedLoaderForGun(playerObj, gun)

    if not speedLoader then
        return false
    end

    ISInventoryPaneContextMenu.transferIfNeeded(playerObj, speedLoader)
    ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, speedLoader))
    return true
end

--- Guns with extra items per round always use our reload, because loadAmmo takes those items.
ISReloadWeaponAction.BeginAutomaticReload = function (playerObj, gun)
    if Magazine.GetProfileForGun(gun) then
        local magazine = Magazine.getBestMagazineForGun(playerObj, gun)
        local hasMagazine = gun:isContainsClip()
        if hasMagazine then
            ISTimedActionQueue.add(ISEjectMagazine:new(playerObj, gun))
            if magazine and magazine:getCurrentAmmoCount() > 0 then
                ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
                ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
                return
            end
            ISTimedActionQueue.queueActions(playerObj, Magazine.ReloadBestMagazineFromList, gun)
            return
        end
        if not magazine then return end
        if magazine:getCurrentAmmoCount() > 0 then
            ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
            ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
            return
        end
        local ammoCount = Magazine.reloadMagazine(playerObj, magazine)
        if ammoCount > 0 or not hasMagazine then
            if ammoCount == 0 then
                ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
            end
            ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
        end
        return
    end

    if SpeedLoader.IsRegisteredGun(gun) and BeginAutomaticSpeedLoaderReload(playerObj, gun) then
        return
    end

    if gun:getMagazineType() then
        local magazine = gun:getBestMagazine(playerObj)
        local hasMagazine = gun:isContainsClip()
        if hasMagazine then
            ISTimedActionQueue.add(ISEjectMagazine:new(playerObj, gun))
            if magazine and magazine:getCurrentAmmoCount() > 0 then
                ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
                ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
                return
            end
            ISTimedActionQueue.queueActions(playerObj, ReloadBestMagazineForGun, gun)
            return
        end
        if not magazine then return end
        if magazine:getCurrentAmmoCount() > 0 then
            ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
            ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
            return
        end
        local ammoCount = Magazine.reloadMagazine(playerObj, magazine)
        if ammoCount > 0 or not hasMagazine then
            if ammoCount == 0 then
                ISInventoryPaneContextMenu.transferIfNeeded(playerObj, magazine)
            end
            ISTimedActionQueue.add(ISInsertMagazine:new(playerObj, gun, magazine))
        end
        return
    end

    local gwConsume = ReloadAnim.GetConsumeItemsForGun(gun)
    if gwConsume then
        if gun:getCurrentAmmoCount() >= gun:getMaxAmmo() or gun:isJammed() then
            return
        end
        if not gwHasAllConsumeItems(playerObj, gwConsume) then
            return
        end
        local reloadAmmoType = Ammo.GetAutomaticReloadAmmoType(playerObj, gun)
        if not reloadAmmoType then
            local at = gun:getAmmoType()
            reloadAmmoType = at and at:getItemKey()
        end
        if not reloadAmmoType then
            return
        end
        local ammoCount = ISInventoryPaneContextMenu.transferBullets(
            playerObj, reloadAmmoType, gun:getCurrentAmmoCount(), gun:getMaxAmmo()
        )
        if ammoCount == 0 then
            return
        end
        ISTimedActionQueue.add(ISReloadWeaponAction:new(playerObj, gun, nil, reloadAmmoType))
        return
    end

    local currentAmmoType = gun and gun:getAmmoType()
    local currentItemKey = currentAmmoType and currentAmmoType:getItemKey()
    local reloadAmmoType = Ammo.GetAutomaticReloadAmmoType(playerObj, gun)

    if not reloadAmmoType or reloadAmmoType == currentItemKey then
        ISReloadWeaponAction_BeginAutomaticReload(playerObj, gun)
        return
    end

    if gun:getCurrentAmmoCount() >= gun:getMaxAmmo() then
        return
    end
    if gun:isJammed() then
        return
    end

    local ammoCount = ISInventoryPaneContextMenu.transferBullets(
        playerObj, reloadAmmoType, gun:getCurrentAmmoCount(), gun:getMaxAmmo()
    )
    if ammoCount == 0 then
        return
    end

    ISTimedActionQueue.add(ISReloadWeaponAction:new(playerObj, gun, nil, reloadAmmoType))
end

-------------------------------------------------
-- Rack: remove AmmoList[#], set ammo type from new last
-------------------------------------------------
local ISRackFirearm_removeBullet = ISRackFirearm.removeBullet
--- The last round in AmmoList is the next to fire. Without an ammo type, vanilla crashes and the character gets
--- stuck.
function ISRackFirearm:removeBullet()
    local ammoList = self.gun:getModData().AmmoList
    if ammoList and #ammoList > 0 then
        local bulletType = ammoList[#ammoList]
        local newBullet = instanceItem(bulletType)
        self.character:getInventory():AddItem(newBullet)
        sendAddItemToContainer(self.character:getInventory(), newBullet)
        ammoList[#ammoList] = nil
        if #ammoList == 0 then
            self.gun:getModData().AmmoList = nil
        end
        Ammo.SyncAmmoListToClient(self.character, self.gun)
    elseif self.gun:getAmmoType() then
        ISRackFirearm_removeBullet(self)
    end
end

-------------------------------------------------
-- Insert Magazine: Transfer AmmoList mag -> gun
-------------------------------------------------
local ISInsertMagazine_start = ISInsertMagazine.start
function ISInsertMagazine:start()
    ISInsertMagazine_start(self)

    if self.magazine and SpeedLoader.IsCompatibleTypeForGun(self.magazine:getFullType(), self.gun) then
        ISReloadWeaponAction.ejectSpentRounds(self)
    end
end

local ISInsertMagazine_serverStart = ISInsertMagazine.serverStart
function ISInsertMagazine:serverStart()
    ISInsertMagazine_serverStart(self)

    if self.magazine and SpeedLoader.IsCompatibleTypeForGun(self.magazine:getFullType(), self.gun) then
        ISReloadWeaponAction.ejectSpentRounds(self)
    end
end

local ISInsertMagazine_loadAmmo = ISInsertMagazine.loadAmmo
function ISInsertMagazine:loadAmmo()
    if self.magazine and SpeedLoader.IsCompatibleTypeForGun(self.magazine:getFullType(), self.gun) then
        local transferredCount = SpeedLoader.TransferAmmoToGun(self.gun, self.magazine)
        self.character:clearVariable("isLoading")

        if transferredCount > 0 then
            syncItemFields(self.character, self.magazine)
            syncHandWeaponFields(self.character, self.gun)
            Ammo.SyncAmmoListToClient(self.character, self.magazine)
            Ammo.SyncAmmoListToClient(self.character, self.gun)

            if not isServer() and not isClient() and self.gun:isRackAfterShoot() and not self.gun:isRoundChambered()
                and self.gun:getCurrentAmmoCount() >= self.gun:getAmmoPerShoot() then
                ISTimedActionQueue.addAfter(self, ISRackFirearm:new(self.character, self.gun))
            end
        end

        return
    end

    local magazineInstance = instanceItem(self.magazine:getFullType())
    if self.magazine then
        if self.gun.setMagazineType then
            self.gun:setMagazineType(self.magazine:getFullType())
            self.gun:setMaxAmmo(magazineInstance:getMaxAmmo())
        end
        Magazine.SaveMagazineType(self.gun, self.magazine:getFullType())

        local magList = self.magazine:getModData().AmmoList
        if magList and #magList > 0 then
            local gunModData = self.gun:getModData()

            if self.gun:isRoundChambered() and gunModData.AmmoList and #gunModData.AmmoList > 0 then
                local chamberedType = gunModData.AmmoList[#gunModData.AmmoList]
                local merged = Ammo.CopyAmmoList(magList)
                merged[#merged + 1] = chamberedType
                gunModData.AmmoList = merged
            else
                gunModData.AmmoList = Ammo.CopyAmmoList(magList)
            end

            self.magazine:getModData().AmmoList = nil
        end
        Ammo.SyncAmmoListToClient(self.character, self.gun)
    end
    return ISInsertMagazine_loadAmmo(self)
end

-------------------------------------------------
-- Eject Magazine: Transfer AmmoList gun -> mag
-------------------------------------------------
local function getInventoryItemIdsByType(inventory, itemType)
    local ids = {}
    if not inventory or not itemType then
        return ids
    end

    local items = inventory:getAllTypeRecurse(itemType)
    if not items then
        return ids
    end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            ids[item:getID()] = true
        end
    end

    return ids
end

local function getNewInventoryItemByType(inventory, itemType, knownIds)
    if not inventory or not itemType then
        return nil
    end

    local items = inventory:getAllTypeRecurse(itemType)
    if not items then
        return nil
    end

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and not knownIds[item:getID()] then
            return item
        end
    end

    return nil
end

local ISEjectMagazine_unloadAmmo = ISEjectMagazine.unloadAmmo
function ISEjectMagazine:unloadAmmo()
    local savedMagType = self._actualMagType or Magazine.GetMagazineType(self.gun)
    if not savedMagType then
        return ISEjectMagazine_unloadAmmo(self)
    end
    local magazineInstance = instanceItem(savedMagType)
    if not magazineInstance then
        return ISEjectMagazine_unloadAmmo(self)
    end
    local inventory = self.character and self.character:getInventory()
    local ammoListForMag = Ammo.SplitAmmoListOnEject(self.gun)

    if self.gun:isContainsClip() and savedMagType then
        self.gun:setMagazineType(savedMagType)
        self.gun:setMaxAmmo(magazineInstance:getMaxAmmo())
    end

    local knownMagazineIds = nil
    if ammoListForMag and inventory then
        knownMagazineIds = getInventoryItemIdsByType(inventory, savedMagType)
    end

    ISEjectMagazine_unloadAmmo(self)

    if ammoListForMag and knownMagazineIds and inventory then
        local ejectedMag = getNewInventoryItemByType(inventory, savedMagType, knownMagazineIds)
        if ejectedMag then
            ejectedMag:getModData().AmmoList = ammoListForMag
            Ammo.SyncAmmoListToClient(self.character, ejectedMag)
        end
    end

    Ammo.SyncAmmoListToClient(self.character, self.gun)

    Magazine.ClearMagazineType(self.gun)
end

-------------------------------------------------
-- Load and Unload Bullets from Magazine update AmmoList
-------------------------------------------------

local ISLoadBulletsInMagazine_start = ISLoadBulletsInMagazine.start
function ISLoadBulletsInMagazine:start()
    if not self.ammoTypeOverride then
        return ISLoadBulletsInMagazine_start(self)
    end

    if not self.character:getInventory():containsWithModule(self.ammoTypeOverride) then
        self:forceStop()
        return
    end

    self.ammoCountStart = self.magazine:getCurrentAmmoCount()
    self.magazine:setJobDelta(0.0)
    self:setOverrideHandModels(nil, "GunMagazine")
    self:setActionAnim(CharacterActionAnims.InsertBullets)
    self:initVars()
    self.loadedThisLoop = false
    self.updateLoadBulletsTime = 0.0
    self.character:setVariable("UpdateLoadBulletsTime", 0.0)
end

local ISLoadBulletsInMagazine_animEvent = ISLoadBulletsInMagazine.animEvent
function ISLoadBulletsInMagazine:animEvent(event, parameter)
    if event == "InsertBullet" then
        if self.ammoTypeOverride then
            if self:isLoadFinished() then
                return
            end
            if self:isLocal() and self.loadedThisLoop then
                return
            end

            self.loadedThisLoop = true

            if not isClient() then
                local chance = 5
                local xp = 1
                if self.character:getPerkLevel(Perks.Reloading) < 5 then
                    chance = 2
                    xp = 4
                end
                if ZombRand(chance) == 0 then
                    addXp(self.character, Perks.Reloading, xp)
                end

                local removedBullet = self.character:getInventory():RemoveOneOf(self.ammoTypeOverride, true)
                if not removedBullet then
                    return
                end

                self.magazine:setCurrentAmmoCount(self.magazine:getCurrentAmmoCount() + 1)
                sendRemoveItemFromContainer(self.character:getInventory(), removedBullet)
                syncItemFields(self.character, self.magazine)

                local modData = self.magazine:getModData()
                modData.AmmoList = modData.AmmoList or {}
                modData.AmmoList[#modData.AmmoList + 1] = self.ammoTypeOverride
                Ammo.SyncAmmoListToClient(self.character, self.magazine)
            end

            return
        end

        if self:isLoadFinished() then
            return ISLoadBulletsInMagazine_animEvent(self, event, parameter)
        end
        if self:isLocal() and self.loadedThisLoop then
            return ISLoadBulletsInMagazine_animEvent(self, event, parameter)
        end

        if not isClient() then
            local modData = self.magazine:getModData()
            modData.AmmoList = modData.AmmoList or {}

            local bulletType = (self.ammo and self.ammo.getFullType and self.ammo:getFullType())
                or (self.magazine:getAmmoType() and self.magazine:getAmmoType():getItemKey())

            modData.AmmoList[#modData.AmmoList + 1] = bulletType
            Ammo.SyncAmmoListToClient(self.character, self.magazine)
        end
    end
    ISLoadBulletsInMagazine_animEvent(self, event, parameter)
end

local ISUnloadBulletsFromMagazine_animEvent = ISUnloadBulletsFromMagazine.animEvent
function ISUnloadBulletsFromMagazine:animEvent(event, parameter)
    if event == "RemoveBullet" or event == "removeBullet" then
        local mag = self.magazine
        if mag and not isClient() then
            local ammoList = mag:getModData().AmmoList
            if ammoList and #ammoList > 0 and mag:getCurrentAmmoCount() > 0 then
                local bulletType = ammoList[#ammoList]
                ammoList[#ammoList] = nil

                if not bulletType then
                    bulletType = mag:getAmmoType() and mag:getAmmoType():getItemKey()
                end

                local newBullet = instanceItem(bulletType)
                self.character:getInventory():AddItem(newBullet)
                mag:setCurrentAmmoCount(mag:getCurrentAmmoCount() - 1)
                sendAddItemToContainer(self.character:getInventory(), newBullet)
                syncItemFields(self.character, mag)

                if #ammoList == 0 then
                    mag:getModData().AmmoList = nil
                end
                Ammo.SyncAmmoListToClient(self.character, mag)
                return
            end
        end
    end

    ISUnloadBulletsFromMagazine_animEvent(self, event, parameter)
end

local ISLoadBulletsInMagazine_isLoadFinished = ISLoadBulletsInMagazine.isLoadFinished
function ISLoadBulletsInMagazine:isLoadFinished()
    local loadedThisSession = self.magazine:getCurrentAmmoCount() - (self.ammoCountStart or 0)

    if self.ammoLimit and loadedThisSession >= self.ammoLimit then
        return true
    end

    if self.ammoTypeOverride then
        return self.magazine:getCurrentAmmoCount() >= self.magazine:getMaxAmmo()
            or not self.character:getInventory():containsWithModule(self.ammoTypeOverride)
    end

    return ISLoadBulletsInMagazine_isLoadFinished(self)
end

local ISLoadBulletsInMagazine_new = ISLoadBulletsInMagazine.new
function ISLoadBulletsInMagazine:new(character, magazine, ammoCount, ammoLimit, ammoTypeOverride)
    local o = ISLoadBulletsInMagazine_new(self, character, magazine, ammoCount)
    o.ammoLimit = ammoLimit
    o.ammoTypeOverride = ammoTypeOverride
    if ammoTypeOverride then
        o.ammo = instanceItem(ammoTypeOverride)
    end
    return o
end

local ISReloadWeaponAction_initVars = ISReloadWeaponAction.initVars
function ISReloadWeaponAction:initVars()
    if not self.ammoTypeOverride then
        return ISReloadWeaponAction_initVars(self)
    end

    ISReloadWeaponAction.setReloadSpeed(self.character, false)

    local ammoCount = self.character:getInventory():getItemCountRecurse(self.ammoTypeOverride)
    ammoCount = math.min(ammoCount, self.gun:getMaxAmmo() - self.gun:getCurrentAmmoCount())
    if ammoCount <= 0 then
        return
    end

    local bullets = self.character:getInventory():getSomeTypeRecurse(self.ammoTypeOverride, ammoCount)
    if bullets and not bullets:isEmpty() then
        self.bullets = bullets
        self.ammoCount = ammoCount
    end
end

-------------------------------------------------
-- Bullet reload with no magazine: add to AmmoList
-------------------------------------------------
local ISReloadWeaponAction_loadAmmo = ISReloadWeaponAction.loadAmmo
function ISReloadWeaponAction:loadAmmo()
    if not self.bullets then
        return ISReloadWeaponAction_loadAmmo(self)
    end

    local loadedThisSession = self.gun:getCurrentAmmoCount() - (self.ammoCountStart or 0)

    if self.ammoLimit and loadedThisSession >= self.ammoLimit then
        self.character:clearVariable("isLoading")
        if not isServer() then
            if self.gun:haveChamber() and not self.gun:isRoundChambered() then
                ISTimedActionQueue.addAfter(self, ISRackFirearm:new(self.character, self.gun))
            end
            if self.gun:needToBeClosedOnceReload() then
                self:setAnimVariable("isLoading", false)
                self:setAnimVariable("isRacking", true)
                return
            end
        end
        if isServer() then
            self.netAction:forceComplete()
        else
            self:forceComplete()
        end
        return
    end

    local gwConsume = ReloadAnim.GetConsumeItemsForGun(self.gun)
    if gwConsume and (not isClient()) and not gwHasAllConsumeItems(self.character, gwConsume) then
        self.bullets:clear()
    end

    if not self.bullets:isEmpty() and self.gun:getCurrentAmmoCount() < self.gun:getMaxAmmo() then
        local bullet = self.bullets:get(0)
        self.bullets:remove(bullet)
        self.character:getInventory():Remove(bullet)

        local gunModData = self.gun:getModData()
        gunModData.AmmoList = gunModData.AmmoList or {}
        local ammoList = gunModData.AmmoList

        local bulletType = (bullet and bullet.getFullType and bullet:getFullType())
            or (self.gun:getAmmoType() and self.gun:getAmmoType():getItemKey())

        if self.gun:isRoundChambered() and #ammoList > 0 then
            local chamberedType = ammoList[#ammoList]
            ammoList[#ammoList] = bulletType
            ammoList[#ammoList + 1] = chamberedType
        else
            ammoList[#ammoList + 1] = bulletType
        end

        self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() + 1)
        if gwConsume and (not isClient()) then
            gwConsumeReloadItems(self.character, gwConsume)
        end
        sendRemoveItemFromContainer(self.character:getInventory(), bullet)
        syncHandWeaponFields(self.character, self.gun)
        Ammo.SyncAmmoListToClient(self.character, self.gun)
    end

    if self.bullets:isEmpty() or self.gun:getCurrentAmmoCount() >= self.gun:getMaxAmmo() then
        self.character:clearVariable("isLoading")
        if not isServer() then
            if self.gun:haveChamber() and not self.gun:isRoundChambered() then
                if self.character:getPerkLevel(Perks.Reloading) >= 5 and self.gun:isRackAfterShoot()
                    and self.gun:canChamberRound() and self.character:getInventory():containsWithModule(self.gun:getAmmoType():getItemKey()) then
                    ISTimedActionQueue.addAfter(self, ISChamberRound:new(self.character, self.gun))
                else
                    ISTimedActionQueue.addAfter(self, ISRackFirearm:new(self.character, self.gun))
                end
            end
            if self.gun:needToBeClosedOnceReload() then
                self:setAnimVariable("isLoading", false)
                self:setAnimVariable("isRacking", true)
                return
            end
        end
        if isServer() then
            self.netAction:forceComplete()
        else
            self:forceComplete()
        end
    elseif self.gun:isInsertAllBulletsReload() then
        self:loadAmmo()
    end
end

local ISReloadWeaponAction_new = ISReloadWeaponAction.new
function ISReloadWeaponAction:new(character, gun, ammoLimit, ammoTypeOverride)
    local o = ISReloadWeaponAction_new(self, character, gun)
    o.ammoLimit = ammoLimit
    o.ammoCountStart = gun:getCurrentAmmoCount()
    o.ammoTypeOverride = ammoTypeOverride
    return o
end

-------------------------------------------------
-- Unload Bullets from Gun: Remove from AmmoList
-------------------------------------------------
local ISUnloadBulletsFromFirearm_animEvent = ISUnloadBulletsFromFirearm.animEvent
function ISUnloadBulletsFromFirearm:animEvent(event, parameter)
    if event == "playReloadSound" then
        if parameter == "ejectAmmoStart" then
            return ISUnloadBulletsFromFirearm_animEvent(self, event, parameter)
        end

        local gun = self.gun
        local gunModData = gun:getModData()
        local ammoList = gunModData.AmmoList

        if ammoList and #ammoList > 0 and gun:getCurrentAmmoCount() > 0 then
            if gun:getEjectAmmoSound() then
                self.character:playSound(gun:getEjectAmmoSound())
            end

            local count = 1
            if gun:isInsertAllBulletsReload() then
                count = gun:getCurrentAmmoCount()
            end

            if not isClient() then
                while gun:getCurrentAmmoCount() > 0 and count > 0 and #ammoList > 0 do
                    local bulletType
                    if #ammoList > 1 then
                        local index = #ammoList - 1
                        bulletType = ammoList[index]
                        ammoList[index] = ammoList[#ammoList]
                        ammoList[#ammoList] = nil
                    else
                        bulletType = ammoList[#ammoList]
                        ammoList[#ammoList] = nil
                    end
                    local newBullet = instanceItem(bulletType)
                    self.character:getInventory():AddItem(newBullet)
                    gun:setCurrentAmmoCount(gun:getCurrentAmmoCount() - 1)
                    sendAddItemToContainer(self.character:getInventory(), newBullet)
                    syncHandWeaponFields(self.character, gun)
                    count = count - 1
                end

                if #ammoList == 0 then
                    gunModData.AmmoList = nil
                end
                Ammo.SyncAmmoListToClient(self.character, gun)
            end

            self.unloadFinished = false
            return
        end
    end

    ISUnloadBulletsFromFirearm_animEvent(self, event, parameter)
end

-------------------------------------------------
-- Chamber Round in Gun
-------------------------------------------------
local ISChamberRound_new = ISChamberRound.new
function ISChamberRound:new(character, gun, ammoKey)
    local o = ISChamberRound_new(self, character, gun)
    if not ammoKey then
        ammoKey = Ammo.GetAutomaticReloadAmmoType(character, gun)
        if not ammoKey or not character:getInventory():containsWithModule(ammoKey) then
            ammoKey = o.ammoKey
        end
    end
    o.ammoKey = ammoKey
    return o
end

local ISChamberRound_chamberRound = ISChamberRound.chamberRound
function ISChamberRound:chamberRound()
    if self.gun:isRoundChambered() then return end
    if not self.character:getInventory():containsWithModule(self.ammoKey) then return end

    ISChamberRound_chamberRound(self)
    if not self.gun:isRoundChambered() then return end

    local gunModData = self.gun:getModData()
    gunModData.AmmoList = gunModData.AmmoList or {}
    gunModData.AmmoList[#gunModData.AmmoList + 1] = self.ammoKey

    if isServer() then
        Animations.SetBoltStateServer(self.gun, false, "reload")
        syncHandWeaponFields(self.character, self.gun)
        Ammo.SyncAmmoListToClient(self.character, self.gun)
    else
        Animations.CallAnimate(self.character, self.gun, false, nil, "reload")
    end
end

local ISChamberRound_perform = ISChamberRound.perform
function ISChamberRound:perform()
    ReloadRules.recordStroke(self.gun, "close")
    ISChamberRound_perform(self)
end

local ISChamberRound_onKeyStartPressed = ISChamberRound.onKeyStartPressed
Events.OnKeyStartPressed.Remove(ISChamberRound.onKeyStartPressed)
ISChamberRound.onKeyStartPressed = function (key)
    local player = getSpecificPlayer(0)
    local gun = player and player:getPrimaryHandItem()
    if not getCore():isKey(KeybindId.CHAMBER_ROUND, key) or not instanceof(gun, "HandWeapon")
        or not Ammo.GetFamilyForItem(gun) then
        return ISChamberRound_onKeyStartPressed(key)
    end

    local ammoKey = Ammo.GetAutomaticReloadAmmoType(player, gun)
    if not ammoKey or not gun:canChamberRound() then return end

    if player:getVariableBoolean("isLoading") then
        ISTimedActionQueue.clear(player)
    end
    ISInventoryPaneContextMenu.transferBullets(player, ammoKey, 0, 1)
    ISTimedActionQueue.add(ISChamberRound:new(player, gun, ammoKey))
end
Events.OnKeyStartPressed.Add(ISChamberRound.onKeyStartPressed)

------------------------------------------------
-- Attack_Hook: set ammo type BEFORE original, then remove from AmmoList array and handle bayonet attack case
-------------------------------------------------
local ISReloadWeaponAction_attackHook = ISReloadWeaponAction.attackHook
Hook.Attack.Remove(ISReloadWeaponAction.attackHook)
ISReloadWeaponAction.attackHook = function (character, chargeDelta, weapon)
    if weapon:isRanged() and not character:isDoShove() then
        if ISReloadWeaponAction.canShoot(character, weapon) then
            local ammoList = weapon:getModData().AmmoList
            if ammoList and #ammoList > 0 then
                local bulletType = ammoList[#ammoList]
                Ammo.AmmoProfileSetter(weapon, bulletType)

                if OrdnanceFactory.IsAmmoRegistered(bulletType) then
                    weapon:getModData().GWG_FiringExplosiveAmmo = bulletType
                else
                    weapon:getModData().GWG_FiringExplosiveAmmo = nil
                end
            end

            if ammoList and #ammoList > 0 then
                ammoList[#ammoList] = nil

                if #ammoList == 0 then
                    weapon:getModData().AmmoList = nil
                end

                if isClient() then
                    sendClientCommand(character, "SWMG", "consumeRound", {
                        itemId = weapon:getID(),
                    })
                end
            end
        else
            if weapon:getCurrentAmmoCount() <= 0 then
                weapon:getModData().AmmoList = nil
                if isClient() then
                    sendClientCommand(character, "SWMG", "clearAmmoList", {
                        itemId = weapon:getID(),
                    })
                end
            end
        end
        ISReloadWeaponAction_attackHook(character, chargeDelta, weapon)
    elseif (not character:getVehicle() or character:isDoShove()) then
        local isBayonetDeployed = Bayonet.IsBayonetDeployed(weapon)
        if isBayonetDeployed then
            Bayonet.BayonetAttack(character, chargeDelta, weapon, ISReloadWeaponAction_attackHook)
        else
            ISReloadWeaponAction_attackHook(character, chargeDelta, weapon)
        end
    end
end

Hook.Attack.Add(ISReloadWeaponAction.attackHook)

------------------------------------------------
-- RAF_Hook: Right on game start ensure the hook takes over after picking all attack hooks
-------------------------------------------------
Events.OnInitGlobalModData.Add(function ()
    local ISReloadWeaponAction_attackHook_wrapped = ISReloadWeaponAction.attackHook

    ISReloadWeaponAction.RAFattackHook = function (character, chargeDelta, weapon)
        if weapon:isRanged() and not character:isDoShove() and RateOfFire.IsWeaponRegistered(weapon) then
            local singleFire = weapon:getFireMode() == "RealSingle"
            if singleFire and (character:isAttackStarted() or RateOfFire.isTriggerLatched(character)) then return end

            local canFire, intervalMs = RateOfFire.canFire(character, weapon)
            if not canFire then return end

            if singleFire then RateOfFire.latchTrigger(character) end

            RateOfFire.applySpreadOnShot(character, weapon, intervalMs)

            if weapon:getFireMode() == "RealBurst" then
                if RateOfFire.burstState[character:getPlayerNum()] then return end
                if not RateOfFire.canStartBurst(character) then return end

                local result = ISReloadWeaponAction_attackHook_wrapped(character, chargeDelta, weapon)
                RateOfFire.startBurst(
                    character, weapon, intervalMs, ISReloadWeaponAction_attackHook_wrapped, chargeDelta
                )
                return result
            end
        end

        return ISReloadWeaponAction_attackHook_wrapped(character, chargeDelta, weapon)
    end

    Hook.Attack.Remove(ISReloadWeaponAction.attackHook)
    Hook.Attack.Add(ISReloadWeaponAction.RAFattackHook)
    Events.OnTick.Add(RateOfFire.burstTickHandler)
    Events.OnTick.Add(RateOfFire.decaySpreadTick)
    Events.OnTick.Add(RateOfFire.triggerReleaseTick)
end)
