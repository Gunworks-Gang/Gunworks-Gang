local Server = {}

local Ammo = require("WeaponSystems/Utils/Ammo")
local Bayonet = require("WeaponSystems/Utils/Bayonet")
local RateOfFire = require("WeaponSystems/Utils/RateOfFire")
local Underbarrel = require("WeaponSystems/Utils/Underbarrel")
local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
require("WeaponSystems/ReloadAnim/Props")
require("WeaponSystems/ReloadAnim/PartSwap")

function Server.getWeaponById(player, itemId)
    if not player or not itemId then return nil end
    local item = player:getInventory():getItemById(itemId)
    if item and instanceof(item, "HandWeapon") then return item end
    return nil
end

function Server.getItemById(player, itemId)
    if not player or not itemId then return nil end
    return player:getInventory():getItemById(itemId)
end

function Server.getRecursiveWeaponById(player, itemId)
    if not player or not itemId then return nil end
    local item = player:getInventory():getItemWithIDRecursiv(itemId)
    if item and instanceof(item, "HandWeapon") then return item end
    return nil
end

local function BroadcastWeaponSync(player, weapon)
    if not player or not weapon then return end

    syncHandWeaponFields(player, weapon)

    local md = weapon:getModData()
    local syncArgs = {
        onlineID = player:getOnlineID(),
        itemId = weapon:getID(),
        ubMode = md.GW_UBMode == true or nil,
        ubModel = md.GW_UBModel,
        ubHostSprite = md.GW_UBHostSprite,
        ubHostType = md.GW_UBHostType,
    }
    local onlinePlayers = getOnlinePlayers()
    for i = 0, onlinePlayers:size() - 1 do
        sendServerCommand(onlinePlayers:get(i), "SWMG", "syncWeapon", syncArgs)
    end
end


--- syncHandWeaponFields only reaches the owner of the weapon, so other players get a command.
function Server.OnClientCommand(module, command, player, args)
    if module ~= "SWMG" then return end
    if not player or not args then return end

    if command == "ammoProfile" then
        local weapon = Server.getWeaponById(player, args.itemId)
        if not weapon then return end

        local bulletType = args.bulletType
        local ammoEnum = Ammo.GetEnumForBullet(bulletType)
        if not ammoEnum then return end

        if weapon:getAmmoType() == ammoEnum then return end

        Ammo.AmmoAdjustWeaponStats(weapon, bulletType, ammoEnum)

        sendServerCommand(player, "SWMG", "applyAmmoProfile", {
            itemId = weapon:getID(),
            bulletType = bulletType
        })
    elseif command == "consumeRound" then
        local weapon = Server.getWeaponById(player, args.itemId)
        if not weapon then return end

        local ammoList = weapon:getModData().AmmoList
        if ammoList and #ammoList > 0 then
            ammoList[#ammoList] = nil
            if #ammoList == 0 then
                weapon:getModData().AmmoList = nil
            end
            sendServerCommand(player, "SWMG", "syncAmmoList", {
                itemId = weapon:getID(),
                ammoList = weapon:getModData().AmmoList
            })
        end
    elseif command == "clearAmmoList" then
        local weapon = Server.getWeaponById(player, args.itemId)
        if not weapon then return end
        weapon:getModData().AmmoList = nil
        sendServerCommand(player, "SWMG", "syncAmmoList", {
            itemId = weapon:getID(),
            ammoList = nil
        })
    elseif command == "syncWeapon" then
        local weapon = player:getInventory():getItemWithIDRecursiv(args.itemId)
        if not weapon or not instanceof(weapon, "HandWeapon") then return end
        local modData = weapon:getModData()
        if args.StockFolded ~= nil then modData.StockFolded = args.StockFolded end
        if args.BipodDeployed ~= nil then modData.BipodDeployed = args.BipodDeployed end
        if args.GW_BayonetDeployed ~= nil then modData.GW_BayonetDeployed = args.GW_BayonetDeployed end
        syncHandWeaponFields(player, weapon)
        local onlinePlayers = getOnlinePlayers()
        for i = 0, onlinePlayers:size() - 1 do
            sendServerCommand(onlinePlayers:get(i), "SWMG", "syncWeapon", args)
        end
    elseif command == "reloadSprite" then
        local weapon = player:getInventory():getItemWithIDRecursiv(args.itemId)
        if not weapon or not instanceof(weapon, "HandWeapon") then return end
        if not args.sprite or args.sprite == "" then return end
        weapon:setWeaponSprite(args.sprite)
        player:resetEquippedHandsModels()
        syncHandWeaponFields(player, weapon)
        local onlinePlayers = getOnlinePlayers()
        for i = 0, onlinePlayers:size() - 1 do
            sendServerCommand(onlinePlayers:get(i), "SWMG", "reloadSprite", {
                onlineID = player:getOnlineID(),
                itemId = weapon:getID(),
                sprite = args.sprite,
            })
        end
    elseif command == "reloadProp" then
        if not ReloadAnim.isPropEvent(args.event) then return end

        if args.event == ReloadAnim.PROP_SET_EVENT and (not args.value or args.value == "") then
            ReloadAnim.applyPropEvent(player, nil, args.event, "")
            sendServerCommand(player, "SWMG", "attachOwnerProp", {})
            local onlinePlayers = getOnlinePlayers()
            for i = 0, onlinePlayers:size() - 1 do
                sendServerCommand(onlinePlayers:get(i), "SWMG", "reloadProp", {
                    onlineID = player:getOnlineID(),
                    itemId = 0,
                    event = args.event,
                    value = "",
                })
            end
            return
        end

        local gun = player:getPrimaryHandItem()
        if not instanceof(gun, "HandWeapon") then return end
        if args.gunId and gun:getID() ~= args.gunId then return end

        local handler = ReloadAnim.GetHandlerForGun(gun)
        if not handler then return end
        if not ReloadAnim.isAllowedPropValue(handler, args.value, gun) then return end

        ReloadAnim.applyPropEvent(player, gun, args.event, args.value)

        local propLocation = (args.event == ReloadAnim.PROP_SET_HAND_EVENT)
            and ReloadAnim.RELOAD_HAND_ATTACH_LOCATION
            or ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION
        local propItem = player:getAttachedItem(propLocation)
        sendServerCommand(player, "SWMG", "attachOwnerProp",
            { itemId = propItem and propItem:getID() or nil, location = propLocation })

        local onlinePlayers = getOnlinePlayers()
        for i = 0, onlinePlayers:size() - 1 do
            sendServerCommand(onlinePlayers:get(i), "SWMG", "reloadProp", {
                onlineID = player:getOnlineID(),
                itemId = gun:getID(),
                event = args.event,
                value = args.value,
            })
        end
    elseif command == "gwSetPart" then
        local gun = player:getPrimaryHandItem()
        if not instanceof(gun, "HandWeapon") then return end
        if args.gunId and gun:getID() ~= args.gunId then return end
        if not ReloadAnim.isAllowedPartValue(gun, args.partType, args.value) then return end

        ReloadAnim.applyPartSwapEvent(player, gun, args.partType, args.value)

        local onlinePlayers = getOnlinePlayers()
        for i = 0, onlinePlayers:size() - 1 do
            sendServerCommand(onlinePlayers:get(i), "SWMG", "gwSetPart", {
                onlineID = player:getOnlineID(),
                itemId = gun:getID(),
                partType = args.partType,
                value = args.value,
            })
        end
    elseif command == "reconcileParts" then
        if player:getVariableString("PerformingAction") == "Reload" then return end

        local gun = player:getPrimaryHandItem()
        if not instanceof(gun, "HandWeapon") then return end
        if args.gunId and gun:getID() ~= args.gunId then return end

        local applied = ReloadAnim.reconcileServerParts(player, gun)
        if not applied then return end

        syncHandWeaponFields(player, gun)

        local onlinePlayers = getOnlinePlayers()
        for i = 0, onlinePlayers:size() - 1 do
            sendServerCommand(onlinePlayers:get(i), "SWMG", "syncParts", {
                onlineID = player:getOnlineID(),
                itemId = gun:getID(),
                ammoParts = applied.ammoParts,
                ensure = applied.ensure,
            })
        end
    elseif command == "bayonetHit" then
        local weapon = Server.getRecursiveWeaponById(player, args.itemId)
        if not weapon then return end
        if player:getPrimaryHandItem() ~= weapon and player:getSecondaryHandItem() ~= weapon then return end
        if not Bayonet.IsBayonetDeployed(weapon) then return end

        Bayonet.ProcessMultiplayerHit(player, weapon)
    elseif command == "underbarrelMode" then
        local weapon = Server.getRecursiveWeaponById(player, args.itemId)
        if not weapon then return end
        if player:getPrimaryHandItem() ~= weapon then return end

        local entering = args.action == "enter"
        if entering and not Underbarrel.CanSwapToUnderbarrel(weapon) then return end
        if not entering and not Underbarrel.IsWeaponInUnderbarrelMode(weapon) then return end

        local newWeapon = Underbarrel.PerformSwap(weapon, player, entering, true)
        if newWeapon then
            BroadcastWeaponSync(player, newWeapon)
        end
    elseif command == "magazineAmmoProfile" then
        local item = Server.getItemById(player, args.itemId)
        if not item then return end

        local bulletType = args.bulletType
        local ammoEnum = Ammo.GetEnumForBullet(bulletType)
        if not ammoEnum then return end

        if item:getAmmoType() == ammoEnum then return end

        item:setAmmoType(ammoEnum)

        sendServerCommand(player, "SWMG", "applyMagazineAmmoProfile", {
            itemId = item:getID(),
            bulletType = bulletType
        })
    elseif command == "firemode" then
        local weapon = RateOfFire.GetWeaponById(player, args.itemId)
        if not weapon then return end

        if args.firemode then weapon:setFireMode(args.firemode) end
        if args.rpmStage then RateOfFire.SetRpmStageIndex(weapon, args.rpmStage) end
        RateOfFire.RecoilDelayAdjuster(player, weapon)

        sendServerCommand(player, "SWMG", "applyWeapon", {
            itemId = weapon:getID(),
            firemode = weapon:getFireMode(),
            recoilDelay = weapon:getRecoilDelay(),
            rpmStage = RateOfFire.GetRpmStageIndex(weapon)
        })
    end
end

Events.OnClientCommand.Add(Server.OnClientCommand)
