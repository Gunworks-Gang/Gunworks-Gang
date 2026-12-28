-- Has to load after AnimationsHooks and CustomSystemHooks (alphabetical order), to wrap their hooks.
--
-- No "already hooked" flag: joining a server resets the vanilla classes, but could keep the flag.

require("TimedActions/ISEjectMagazine")
require("TimedActions/ISInsertMagazine")
require("TimedActions/ISRackFirearm")
require("TimedActions/ISReloadWeaponAction")
require("TimedActions/ISUnloadBulletsFromFirearm")

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
require("WeaponSystems/ReloadAnim/HandlerFactory")
require("WeaponSystems/ReloadAnim/Timing")
require("WeaponSystems/ReloadAnim/Visuals")
require("WeaponSystems/ReloadAnim/Sync")
require("WeaponSystems/ReloadAnim/PartState")
require("WeaponSystems/ReloadAnim/PartSwap")
require("WeaponSystems/ReloadAnim/RackPhases")
local ReloadRules = require("WeaponSystems/ReloadAnim/Rules")
local SpeedLoader = require("WeaponSystems/Utils/SpeedLoader")

local prevEjectNew = ISEjectMagazine.new
--- The server only gets the constructor arguments.
function ISEjectMagazine:new(character, gun, gunworksReloadAiming)
    local action = prevEjectNew(self, character, gun)
    action.gunworksReloadAiming = gunworksReloadAiming
    return action
end

local prevInsertNew = ISInsertMagazine.new
function ISInsertMagazine:new(character, gun, magazine, gunworksReloadAiming)
    local action = prevInsertNew(self, character, gun, magazine)
    action.gunworksReloadAiming = gunworksReloadAiming
    return action
end

local prevReloadNew = ISReloadWeaponAction.new
function ISReloadWeaponAction:new(character, gun, ammoLimit, ammoTypeOverride, gunworksReloadAiming, gunworksReloadStep)
    local action = prevReloadNew(self, character, gun, ammoLimit, ammoTypeOverride)
    action.gunworksReloadAiming = gunworksReloadAiming
    action.gunworksReloadStep = gunworksReloadStep
    return action
end

local prevUnloadNew = ISUnloadBulletsFromFirearm.new
function ISUnloadBulletsFromFirearm:new(character, gun, gunworksReloadAiming)
    local action = prevUnloadNew(self, character, gun)
    action.gunworksReloadAiming = gunworksReloadAiming
    return action
end

--- setActionAnim copies the variables for the other players, so ours go before it.
local function wrapReloadActionAnim(actionClass, nonMagazine, customUnload)
    local previous = actionClass.setActionAnim
    function actionClass:setActionAnim(actionAnim, displayItemModels)
        local handler = ReloadAnim.getHandlerForAction(self)
        if handler and handler.animId and (not nonMagazine or ReloadAnim.isNonMagArchetype(handler.archetype))
            and (not customUnload or handler.customUnload) then
            self:setAnimVariable(ReloadAnim.AIM_VARIABLE, ReloadAnim.captureReloadAiming(self))
            self:setAnimVariable(ReloadAnim.ANIM_VARIABLE, handler.animId)
            self:setAnimVariable("WeaponReloadType", handler.animId)
            self:setAnimVariable(ReloadRules.STEP_VARIABLE, ReloadRules.stepOf(self))
        end
        return previous(self, actionAnim, displayItemModels)
    end
end

--- The queue calls begin for every action.
local function applyRulesOnBegin(actionClass)
    local previous = actionClass.begin
    function actionClass:begin()
        if ReloadRules.beginAction(self) then
            return
        end
        return previous(self)
    end
end

applyRulesOnBegin(ISEjectMagazine)
applyRulesOnBegin(ISInsertMagazine)
applyRulesOnBegin(ISRackFirearm)
applyRulesOnBegin(ISReloadWeaponAction)
applyRulesOnBegin(ISUnloadBulletsFromFirearm)

wrapReloadActionAnim(ISEjectMagazine, false, false)
wrapReloadActionAnim(ISInsertMagazine, false, false)
wrapReloadActionAnim(ISReloadWeaponAction, true, false)
wrapReloadActionAnim(ISUnloadBulletsFromFirearm, true, true)

-------------------------------------------------
-- ISEjectMagazine
-------------------------------------------------
local prevEjectStart = ISEjectMagazine.start
--- Vanilla start sets its own WeaponReloadType, so ours goes after it.
---@param self ISEjectMagazine
function ISEjectMagazine:start()
    local handler = ReloadAnim.getHandlerForAction(self)
    prevEjectStart(self)
    if handler and handler.animId then
        self:setAnimVariable("WeaponReloadType", handler.animId)
    end
    if handler and handler.onEjectStart then
        if handler.onEjectStart(self) then
            return
        end
    end
end

local prevEjectServerStart = ISEjectMagazine.serverStart
---@param self ISEjectMagazine
function ISEjectMagazine:serverStart()
    local handler = ReloadAnim.getHandlerForAction(self)
    if not handler then
        return prevEjectServerStart(self)
    end

    self:initVars()
    local durationMs = ReloadAnim.getActionDurationMs(
        self, ReloadAnim.getProfileDuration(self, handler, "unload"), 1200
    )
    emulateAnimEventOnce(self.netAction, durationMs, "unloadFinished", nil)
end

local prevEjectAnimEvent = ISEjectMagazine.animEvent
---@param self      ISEjectMagazine
---@param event     string
---@param parameter string
function ISEjectMagazine:animEvent(event, parameter)
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onEjectAnimEvent then
        if handler.onEjectAnimEvent(self, event, parameter) then
            return
        end
    end

    prevEjectAnimEvent(self, event, parameter)
end

local prevEjectStop = ISEjectMagazine.stop
---@param self ISEjectMagazine
function ISEjectMagazine:stop()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onEjectStop then
        if handler.onEjectStop(self) then
            return
        end
    end

    prevEjectStop(self)
    if handler then
        ReloadAnim.resetWeaponModel(self, handler)
    end
end

local prevEjectPerform = ISEjectMagazine.perform
--- The rules go before vanilla, which moves the queue to the next action.
---@param self ISEjectMagazine
function ISEjectMagazine:perform()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onEjectPerform then
        if handler.onEjectPerform(self) then
            return
        end
    end

    ReloadRules.afterAction(self)
    prevEjectPerform(self)
    if handler then
        ReloadAnim.resetWeaponModel(self, handler)
    end
end

-------------------------------------------------
-- ISInsertMagazine
-------------------------------------------------
local prevInsertStart = ISInsertMagazine.start
---@param self ISInsertMagazine
function ISInsertMagazine:start()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onInsertStart then
        handler.onInsertStart(self)
    end

    prevInsertStart(self)

    if handler and handler.animId then
        self:setAnimVariable("WeaponReloadType", handler.animId)
    end

    if handler then
        if self.shouldShortRackAfterInsert and ReloadAnim.shouldQueueShortRackAfterInsert(self) then
            self:setAnimVariable("isLoadingShort", true)
            if self.character then
                self.character:clearVariable("isLoading")
            end
        end
    end
end

local prevInsertServerStart = ISInsertMagazine.serverStart
--- Skips the previous hooks, so speedloaders eject the spent rounds here.
---@param self ISInsertMagazine
function ISInsertMagazine:serverStart()
    local handler = ReloadAnim.getHandlerForAction(self)
    if not handler then
        return prevInsertServerStart(self)
    end

    self:initVars()
    local isClip = self.magazine and SpeedLoader.IsCompatibleTypeForGun(self.magazine:getFullType(), self.gun)
    if isClip then
        ISReloadWeaponAction.ejectSpentRounds(self)
    end

    local loadSeconds = ReloadAnim.getProfileDuration(self, handler, "load")
    if isClip then
        loadSeconds = ReloadAnim.getProfileDuration(self, handler, "clip") or loadSeconds
    end
    if ReloadAnim.shouldUseShortLoad(self, handler) then
        loadSeconds = ReloadAnim.getProfileDuration(self, handler, "loadShort") or loadSeconds
    end
    local durationMs = ReloadAnim.getActionDurationMs(self, loadSeconds, 1500)
    emulateAnimEventOnce(self.netAction, durationMs, "loadFinished", nil)
end

local prevInsertAnimEvent = ISInsertMagazine.animEvent
---@param self      ISInsertMagazine
---@param event     string
---@param parameter string
function ISInsertMagazine:animEvent(event, parameter)
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onInsertAnimEvent then
        if handler.onInsertAnimEvent(self, event, parameter) then
            return
        end
    end

    prevInsertAnimEvent(self, event, parameter)
end

local prevInsertLoadAmmo = ISInsertMagazine.loadAmmo
---@param self ISInsertMagazine
function ISInsertMagazine:loadAmmo()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onInsertLoadAmmo then
        if handler.onInsertLoadAmmo(self) then
            return
        end
    end

    prevInsertLoadAmmo(self)
end

local prevInsertStop = ISInsertMagazine.stop
---@param self ISInsertMagazine
function ISInsertMagazine:stop()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onInsertStop then
        if handler.onInsertStop(self) then
            return
        end
    end

    prevInsertStop(self)
    if handler then
        ReloadAnim.resetWeaponModel(self, handler)
    end
end

local prevInsertPerform = ISInsertMagazine.perform
---@param self ISInsertMagazine
function ISInsertMagazine:perform()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onInsertPerform then
        if handler.onInsertPerform(self) then
            return
        end
    end

    ReloadRules.afterAction(self)
    prevInsertPerform(self)
    if handler then
        ReloadAnim.resetWeaponModel(self, handler)
    end
end

-------------------------------------------------
-- ISRackFirearm
-------------------------------------------------
local prevRackSetActionAnim = ISRackFirearm.setActionAnim
function ISRackFirearm:setActionAnim(actionAnim, displayItemModels)
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.animId then
        self:setAnimVariable("WeaponReloadType", handler.animId)
    end
    if handler and self.gunworksRackPhase then
        self:setAnimVariable(ReloadAnim.RACK_PHASE_VARIABLE, self.gunworksRackPhase)
    end
    if handler then
        self:setAnimVariable(ReloadRules.STEP_VARIABLE, ReloadRules.stepOf(self))
    end
    return prevRackSetActionAnim(self, actionAnim, displayItemModels)
end

local prevRackNew = ISRackFirearm.new
function ISRackFirearm:new(character, gun, gunworksRackPhase)
    local action = prevRackNew(self, character, gun)
    action.gunworksRackPhase = gunworksRackPhase
    return action
end

local prevCanRack = ISReloadWeaponAction.canRack
--- An open bolt can always be closed.
ISReloadWeaponAction.canRack = function (weapon)
    if prevCanRack(weapon) then
        return true
    end
    return ReloadRules.isBoltOpen(weapon) and ReloadRules.hasRules(ReloadAnim.GetHandlerForGun(weapon))
end

local prevBeginAutomaticReload = ISReloadWeaponAction.BeginAutomaticReload
--- The rules go first, because a stripper clip can load without loose rounds.
ISReloadWeaponAction.BeginAutomaticReload = function (playerObj, gun)
    if ReloadRules.planReload(playerObj, gun) then
        return
    end
    return prevBeginAutomaticReload(playerObj, gun)
end

local prevRackStart = ISRackFirearm.start
---@param self ISRackFirearm
function ISRackFirearm:start()
    if self and self.gun then
        local modData = self.gun:getModData()
        if modData and modData.shortRackAfterInsert then
            self.useShortRack = true
            modData.shortRackAfterInsert = nil
        end
    end

    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and self.gunworksRackPhase == ReloadAnim.RACK_PHASE_OPEN then
        ReloadAnim.startOpeningStroke(self)
        return
    end
    if handler and ReloadAnim.closesWithoutChamber(self) then
        self.gunworksKeepChamber = true
        ReloadAnim.startOpeningStroke(self)
        return
    end
    if handler and ReloadAnim.closesOverHandRound(self) then
        self.gunworksKeepChamber = true
    end

    if handler and handler.onRackStart then
        if handler.onRackStart(self) then
            return
        end
    end

    prevRackStart(self)
    if handler and handler.animId then
        self:setAnimVariable("WeaponReloadType", handler.animId)
    end
end

local prevRackServerStart = ISRackFirearm.serverStart
--- The hand-loaded mark is cleared here because the server can stop the action before complete.
---@param self ISRackFirearm
function ISRackFirearm:serverStart()
    local handler = ReloadAnim.getHandlerForAction(self)
    if not handler then
        return prevRackServerStart(self)
    end

    ReloadAnim.recordStrokeOnServer(self)

    local keepsRounds = ReloadAnim.closesOverHandRound(self) or ReloadAnim.closesWithoutChamber(self)
    ReloadAnim.setHandChambered(self.gun, false)

    if self.gunworksRackPhase == ReloadAnim.RACK_PHASE_OPEN then
        self:initVars()
        local openSeconds = ReloadAnim.getProfileDuration(self, handler, "rackOpen")
            or ReloadAnim.getProfileDuration(self, handler, "rack")
        emulateAnimEventOnce(
            self.netAction, ReloadAnim.getActionDurationMs(self, openSeconds, 1200), "rackingFinished", nil
        )
        return
    end

    local rackSeconds = ReloadAnim.getProfileDuration(self, handler, "rack")
    if self.gunworksRackPhase == ReloadAnim.RACK_PHASE_CLOSE then
        rackSeconds = ReloadAnim.getProfileDuration(self, handler, "rackClose") or rackSeconds
    end
    local durationMs = ReloadAnim.getActionDurationMs(self, rackSeconds, 1200)

    if keepsRounds then
        self.gunworksKeepChamber = true
        self:initVars()
        emulateAnimEventOnce(self.netAction, durationMs, "rackingFinished", nil)
        return
    end

    self:ejectSpentRounds()
    self:initVars()
    emulateAnimEventOnce(self.netAction, math.min(100, durationMs), "rackBullet", nil)
    emulateAnimEventOnce(self.netAction, durationMs, "rackingFinished", nil)
end

local prevRackAnimEvent = ISRackFirearm.animEvent
function ISRackFirearm:animEvent(event, parameter)
    if self.gunworksKeepChamber and ReloadAnim.isRoundEvent(event) then
        return
    end
    return prevRackAnimEvent(self, event, parameter)
end

local prevRackComplete = ISRackFirearm.complete
function ISRackFirearm:complete()
    if not isClient() and ReloadAnim.getHandlerForAction(self) then
        ReloadAnim.setHandChambered(self.gun, false)
    end
    return prevRackComplete(self)
end

local prevRackStop = ISRackFirearm.stop
---@param self ISRackFirearm
function ISRackFirearm:stop()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onRackStop then
        handler.onRackStop(self)
    end

    prevRackStop(self)
end

local prevRackPerform = ISRackFirearm.perform
---@param self ISRackFirearm
function ISRackFirearm:perform()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onRackPerform then
        handler.onRackPerform(self)
    end

    ReloadRules.afterAction(self)
    prevRackPerform(self)
end

-------------------------------------------------
-- ISReloadWeaponAction (non-magazine reloads: shotgun / revolver / bolt / dbl-barrel / lever)
-------------------------------------------------

local prevReloadStart = ISReloadWeaponAction.start
---@param self ISReloadWeaponAction
function ISReloadWeaponAction:start()
    local handler = ReloadAnim.getHandlerForAction(self)
    prevReloadStart(self)
    if handler and handler.animId and ReloadAnim.isNonMagArchetype(handler.archetype) then
        self:setAnimVariable("WeaponReloadType", handler.animId)
    end
    if handler and handler.onReloadStart then
        handler.onReloadStart(self)
    end
end

local prevReloadServerStart = ISReloadWeaponAction.serverStart
---@param self ISReloadWeaponAction
function ISReloadWeaponAction:serverStart()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and self.gunworksReloadStep == ReloadRules.STEP_LOAD_CHAMBER then
        self:initVars()
        self:ejectSpentRounds()
        if not self.bullets then
            self.netAction:forceComplete()
            return
        end
        local chamberSeconds = ReloadAnim.getProfileDuration(self, handler, "loadChamber")
            or ReloadAnim.getProfileDuration(self, handler, "load")
        emulateAnimEventOnce(
            self.netAction, ReloadAnim.getActionDurationMs(self, chamberSeconds, 1000), "loadFinished", nil
        )
        return
    end

    local loadSeconds = handler and ReloadAnim.getProfileDuration(self, handler, "load")
    if not handler or not ReloadAnim.isNonMagArchetype(handler.archetype) or loadSeconds == nil then
        return prevReloadServerStart(self)
    end

    self:initVars()
    if isServer() then
        self:ejectSpentRounds()
        if not self.bullets then
            self.netAction:forceComplete()
        end
    end

    emulateAnimEvent(self.netAction, ReloadAnim.getActionDurationMs(self, loadSeconds, 0), "loadFinished", nil)
end

local prevReloadAnimEvent = ISReloadWeaponAction.animEvent
--- Vanilla loads the rounds, except for loadChamber. autoRack = false skips its closing animation.
---@param self      ISReloadWeaponAction
---@param event     string
---@param parameter string
function ISReloadWeaponAction:animEvent(event, parameter)
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onReloadAnimEvent then
        handler.onReloadAnimEvent(self, event, parameter)
    end

    if event == "loadFinished" and handler and self.gunworksReloadStep == ReloadRules.STEP_LOAD_CHAMBER then
        if not isClient() then
            ReloadAnim.loadRoundIntoChamber(self)
            self.character:clearVariable("isLoading")
            if isServer() then
                self.netAction:forceComplete()
            else
                self:forceComplete()
            end
        end
        return
    end

    prevReloadAnimEvent(self, event, parameter)

    if event == "loadFinished" and handler and handler.autoRack == false then
        self:forceComplete()
    end
end

local prevReloadStop = ISReloadWeaponAction.stop
---@param self ISReloadWeaponAction
function ISReloadWeaponAction:stop()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onReloadStop then
        handler.onReloadStop(self)
    end

    prevReloadStop(self)
    if handler then
        ReloadAnim.resetWeaponModel(self, handler)
    end
end

local prevReloadPerform = ISReloadWeaponAction.perform
---@param self ISReloadWeaponAction
function ISReloadWeaponAction:perform()
    local handler = ReloadAnim.getHandlerForAction(self)
    if handler and handler.onReloadPerform then
        handler.onReloadPerform(self)
    end

    ReloadRules.afterAction(self)
    prevReloadPerform(self)
    if handler then
        ReloadAnim.resetWeaponModel(self, handler)
    end
end

-------------------------------------------------
-- ISUnloadBulletsFromFirearm (non-magazine unload: shotgun / revolver / bolt / dbl-barrel / lever)
-------------------------------------------------
local prevUnloadStart = ISUnloadBulletsFromFirearm.start
function ISUnloadBulletsFromFirearm:start()
    local handler = ReloadAnim.getHandlerForAction(self)
    prevUnloadStart(self)
    if handler and handler.animId and handler.customUnload and ReloadAnim.isNonMagArchetype(handler.archetype) then
        self:setAnimVariable("WeaponReloadType", handler.animId)
    end
end

local prevUnloadServerStart = ISUnloadBulletsFromFirearm.serverStart
function ISUnloadBulletsFromFirearm:serverStart()
    local handler = ReloadAnim.getHandlerForAction(self)
    local unloadSeconds = handler and ReloadAnim.getProfileDuration(self, handler, "unload")
    if not handler or not ReloadAnim.isNonMagArchetype(handler.archetype) or unloadSeconds == nil then
        return prevUnloadServerStart(self)
    end

    self:initVars()
    self.gunworksTimedUnload = true
    emulateAnimEvent(self.netAction, ReloadAnim.getActionDurationMs(self, unloadSeconds, 0), "unloadFinished", nil)
end

local prevUnloadAnimEvent = ISUnloadBulletsFromFirearm.animEvent
function ISUnloadBulletsFromFirearm:animEvent(event, parameter)
    if event == "unloadFinished" and self.gunworksTimedUnload and isServer() then
        prevUnloadAnimEvent(self, "playReloadSound", "unload")
    end
    return prevUnloadAnimEvent(self, event, parameter)
end

local prevUnloadPerform = ISUnloadBulletsFromFirearm.perform
function ISUnloadBulletsFromFirearm:perform()
    ReloadRules.afterAction(self)
    return prevUnloadPerform(self)
end

return ReloadAnim
