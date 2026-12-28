-- Reload rules add steps before, after or instead of another one. Weapon packs register them, and each gun
-- lists its own in its profile: rules = { "openToLoad", "stripperClips" }. The first rule that answers wins.
--
--   ReloadRules.Register("openWhenChamberEmpty", {
--       before = {
--           ejectMag = function(ctx)
--               if not ctx.chambered and not ctx.boltOpen then return { "open" } end
--           end,
--       },
--   })
--
-- Steps: open, close, rack, ejectMag, insertMag, insertClip, loadRounds, loadChamber, unloadRounds, flipMag.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")
require("WeaponSystems/ReloadAnim/RackPhases")
local SpeedLoader = require("WeaponSystems/Utils/SpeedLoader")
local Magazine = require("WeaponSystems/Utils/Magazine")

---@class GunworksReloadRuleContext
---@field step        string
---@field action      ISBaseTimedAction | nil
---@field character   IsoGameCharacter
---@field gun         HandWeapon
---@field handler     GunworksReloadAnimHandler | nil
---@field hasChamber  boolean
---@field chambered   boolean
---@field boltOpen    boolean
---@field jammed      boolean
---@field rounds      number without the chamber
---@field maxAmmo     number
---@field freeSpace   number
---@field magazineFed boolean
---@field hasMagazine boolean
---@field aiming      boolean
---@field bestClip    InventoryItem | nil
---@field clipRounds  number
---@field rackQueued  boolean only in after

---@alias GunworksReloadRuleAnswer string|string[]|nil
---@alias GunworksReloadRuleHook fun(ctx:GunworksReloadRuleContext):GunworksReloadRuleAnswer

---@class GunworksReloadRule
---@field before                table<string, GunworksReloadRuleHook | string | string[]> | nil
---@field after                 table<string, GunworksReloadRuleHook | string | string[]> | nil
---@field instead               table<string, GunworksReloadRuleHook | string | string[]> | nil
---@field keepActionWhenStopped boolean | nil when interrupted, the action stays as it is

---@class GunworksReloadStep
---@field create         fun(ctx: GunworksReloadRuleContext): (table | table[] | nil) nil skips the step
---@field dropsRackAfter boolean | nil drops the rack vanilla queues after it

local ReloadRules = {}
ReloadAnim.Rules = ReloadRules

--- Current step, for the AnimSet nodes.
ReloadRules.STEP_VARIABLE = "GunworksReloadStep"
ReloadRules.STEP_LOAD_CHAMBER = "loadChamber"
ReloadRules.STEP_FLIP_MAG = "flipMag"

--- Without rules for a flip, it counts as a magazine change.
local STANDS_FOR = {
    [ReloadRules.STEP_FLIP_MAG] = {
        before = { "ejectMag", "insertMag" },
        after = { "insertMag" },
    },
}

--- Stops rules that keep triggering each other.
ReloadRules.MAX_DEPTH = 6

ReloadRules.rules = {}
ReloadRules.presets = {}
ReloadRules.steps = {}

--- Bolts opened by this client. A late server sync can overwrite the flag on the gun.
ReloadRules.openedBolts = {}

--- Guns where the rack that vanilla is about to queue is not wanted.
ReloadRules.unwantedRacks = {}

local warned = {}

---@param message string
local function warnOnce(message)
    if warned[message] then
        return
    end
    warned[message] = true
    print("[Gunworks/ReloadRules] " .. message)
end

---@param name string
---@param rule GunworksReloadRule
function ReloadRules.Register(name, rule)
    if type(name) ~= "string" or name == "" or type(rule) ~= "table" then
        warnOnce("Register needs a name and a rule table")
        return
    end
    ReloadRules.rules[name] = rule
end

--- A list of rules with a name. It can have other presets.
---@param name    string
---@param entries (string | GunworksReloadRule)[]
function ReloadRules.RegisterPreset(name, entries)
    if type(name) ~= "string" or name == "" or type(entries) ~= "table" then
        warnOnce("RegisterPreset needs a name and a list of rules")
        return
    end
    ReloadRules.presets[name] = entries
end

---@param name string
---@param step GunworksReloadStep
function ReloadRules.RegisterStep(name, step)
    if type(name) ~= "string" or name == "" or type(step) ~= "table" or type(step.create) ~= "function" then
        warnOnce("RegisterStep needs a name and a table with a create(ctx) function")
        return
    end
    ReloadRules.steps[name] = step
end

---@param value any
---@return boolean
local function isRuleTable(value)
    return type(value) == "table"
        and (value.before ~= nil or value.after ~= nil or value.instead ~= nil or value.keepActionWhenStopped ~= nil)
end

--- splitRack and openToLoad are older options.
---@param options table
---@nodiscard
---@return (string | GunworksReloadRule)[] | nil
function ReloadRules.profileRules(options)
    local list = {}
    local seen = {}

    local function add(entry)
        if type(entry) == "string" and entry ~= "" then
            if seen[entry] then
                return
            end
            seen[entry] = true
        elseif not isRuleTable(entry) then
            warnOnce(
                "a reload profile's rules may hold rule names, preset names and rule tables, not " .. tostring(entry)
            )
            return
        end
        list[#list + 1] = entry
    end

    local rules = options.rules
    if type(rules) == "string" or isRuleTable(rules) then
        add(rules)
    elseif type(rules) == "table" then
        for i = 1, #rules do
            add(rules[i])
        end
    end

    if options.openToLoad then
        add("openToLoad")
        add("rackInTwoStrokes")
    elseif options.splitRack then
        add("openWhenChamberEmpty")
        add("rackInTwoStrokes")
    end

    if #list == 0 then
        return nil
    end
    return list
end

---@param entries (string | GunworksReloadRule)[]
---@param out     GunworksReloadRule[]
---@param seen    table<string, boolean>
---@param depth   number
---@return GunworksReloadRule[]
local function collectRules(entries, out, seen, depth)
    for i = 1, #entries do
        local entry = entries[i]
        if type(entry) == "table" then
            out[#out + 1] = entry
        elseif type(entry) == "string" then
            local rule = ReloadRules.rules[entry]
            local preset = ReloadRules.presets[entry]
            if rule then
                out[#out + 1] = rule
            elseif preset then
                if not seen[entry] and depth < ReloadRules.MAX_DEPTH then
                    seen[entry] = true
                    collectRules(preset, out, seen, depth + 1)
                end
            else
                warnOnce("no rule or preset named '" .. entry .. "'")
            end
        end
    end
    return out
end

---@param handler GunworksReloadAnimHandler | nil
---@nodiscard
---@return boolean
function ReloadRules.hasRules(handler)
    return handler ~= nil and type(handler.rules) == "table" and #handler.rules > 0
end

---@param gun HandWeapon
---@nodiscard
---@return boolean
function ReloadRules.gunHasRules(gun)
    return ReloadRules.hasRules(ReloadAnim.GetHandlerForGun(gun))
end

--- Looks up the names every time, so rules can be registered later.
---@param handler GunworksReloadAnimHandler | nil
---@nodiscard
---@return GunworksReloadRule[] | nil
function ReloadRules.getRules(handler)
    if not ReloadRules.hasRules(handler) then
        return nil
    end
    return collectRules(handler.rules, {}, {}, 0)
end

---@param gun HandWeapon
---@nodiscard
---@return boolean
function ReloadRules.keepsActionWhenStopped(gun)
    local rules = ReloadRules.getRules(ReloadAnim.GetHandlerForGun(gun))
    if not rules then
        return false
    end
    for i = 1, #rules do
        if rules[i].keepActionWhenStopped then
            return true
        end
    end
    return false
end

---@param handler GunworksReloadAnimHandler | nil
---@param moment  string
---@param step    string
---@param ctx     GunworksReloadRuleContext
---@nodiscard
---@return string[] | nil
function ReloadRules.evaluate(handler, moment, step, ctx)
    local rules = ReloadRules.getRules(handler)
    if not rules then
        return nil
    end

    local asked = { step }
    local standIns = STANDS_FOR[step] and STANDS_FOR[step][moment]
    if standIns then
        for i = 1, #standIns do
            asked[#asked + 1] = standIns[i]
        end
    end

    for s = 1, #asked do
        local name = asked[s]
        for i = 1, #rules do
            local hooks = rules[i][moment]
            local hook = type(hooks) == "table" and hooks[name] or nil
            local answer = nil
            if type(hook) == "function" then
                answer = hook(ctx)
            elseif type(hook) == "table" or type(hook) == "string" then
                answer = hook
            end

            if type(answer) == "string" then
                return { answer }
            end
            if type(answer) == "table" then
                return answer
            end
        end
    end
    return nil
end

---@param a HandWeapon | nil
---@param b HandWeapon | nil
---@return boolean
local function sameGun(a, b)
    if a == nil or b == nil then
        return false
    end
    return a == b or a:getID() == b:getID()
end

---@param gun HandWeapon | nil
---@nodiscard
---@return boolean
function ReloadRules.isBoltOpen(gun)
    if not gun then
        return false
    end
    return ReloadAnim.isBoltOpen(gun) or ReloadRules.openedBolts[gun:getID()] == true
end

---@param gun  HandWeapon
---@param step string
function ReloadRules.recordStroke(gun, step)
    if step == "open" then
        ReloadRules.openedBolts[gun:getID()] = true
    elseif step == "close" or step == "rack" then
        ReloadRules.openedBolts[gun:getID()] = nil
    end
end

---@param action table | nil
---@nodiscard
---@return string | nil
function ReloadRules.stepOf(action)
    if not action then
        return nil
    end
    if action.gunworksReloadStep then
        return action.gunworksReloadStep
    end

    local actionType = action.Type
    if actionType == "ISRackFirearm" then
        if action.gunworksRackPhase == ReloadAnim.RACK_PHASE_OPEN then
            return "open"
        end
        if action.gunworksRackPhase == ReloadAnim.RACK_PHASE_CLOSE then
            return "close"
        end
        return "rack"
    elseif actionType == "ISEjectMagazine" then
        return "ejectMag"
    elseif actionType == "ISInsertMagazine" then
        if action.magazine and action.gun
            and SpeedLoader.IsCompatibleTypeForGun(action.magazine:getFullType(), action.gun) then
            return "insertClip"
        end
        return "insertMag"
    elseif actionType == "ISReloadWeaponAction" then
        return "loadRounds"
    elseif actionType == "ISUnloadBulletsFromFirearm" then
        return "unloadRounds"
    elseif actionType == "ISStackedMagazine" then
        return ReloadRules.STEP_FLIP_MAG
    end
    return nil
end

---@param character IsoGameCharacter | nil
---@param gun       HandWeapon
---@param step      string
---@param action    table | nil
---@nodiscard
---@return GunworksReloadRuleContext
function ReloadRules.buildContext(character, gun, step, action)
    local hasChamber = gun:haveChamber()
    local rounds = gun:getCurrentAmmoCount()
    local maxAmmo = gun:getMaxAmmo()
    local ctx = {
        step = step,
        action = action,
        character = character,
        gun = gun,
        handler = ReloadAnim.GetHandlerForGun(gun),
        hasChamber = hasChamber,
        chambered = hasChamber and gun:isRoundChambered(),
        boltOpen = ReloadRules.isBoltOpen(gun),
        jammed = gun:isJammed(),
        rounds = rounds,
        maxAmmo = maxAmmo,
        freeSpace = math.max(0, maxAmmo - rounds),
        magazineFed = gun:getMagazineType() ~= nil,
        hasMagazine = gun:isContainsClip(),
        aiming = character ~= nil and character:isAiming(),
        clipRounds = 0,
        rackQueued = false,
    }
    if character and SpeedLoader.IsRegisteredGun(gun) then
        ctx.bestClip = SpeedLoader.GetBestSpeedLoaderForGun(character, gun)
        if ctx.bestClip then
            ctx.clipRounds = ctx.bestClip:getCurrentAmmoCount()
        end
    end
    return ctx
end

--- Only for clients. In singleplayer the rack is already in the queue.
---@param action table
---@nodiscard
---@return boolean
function ReloadRules.vanillaQueuesRack(action)
    if not isClient() then
        return false
    end
    local gun = action.gun
    if action.Type == "ISReloadWeaponAction" then
        return gun:haveChamber() and not gun:isRoundChambered()
    end
    if action.Type == "ISInsertMagazine" then
        return not gun:isRoundChambered() and gun:getCurrentAmmoCount() >= gun:getAmmoPerShoot()
    end
    return false
end

---@param names  string[]
---@param ctx    GunworksReloadRuleContext
---@param parent table | nil
---@nodiscard
---@return table[]
function ReloadRules.createSteps(names, ctx, parent)
    local actions = {}
    local depth = ((parent and parent.gunworksRuleDepth) or 0) + 1
    for i = 1, #names do
        local name = names[i]
        local step = ReloadRules.steps[name]
        if not step then
            warnOnce("no step named '" .. tostring(name) .. "'")
        else
            local made = step.create(ctx)
            if made then
                if made.Type then
                    made = { made }
                end
                for j = 1, #made do
                    made[j].gunworksRuleDepth = depth
                    actions[#actions + 1] = made[j]
                end
            end
        end
    end
    return actions
end

---@param character IsoGameCharacter | nil
---@return table | nil
local function getQueue(character)
    if not character or not ISTimedActionQueue or not ISTimedActionQueue.getTimedActionQueue then
        return nil
    end
    return ISTimedActionQueue.getTimedActionQueue(character)
end

--- Uses addAfter so Hot Brass can refuse the rack, and checks the queue because some mods lose its result.
---@param queue  table
---@param anchor table
---@param action table
---@return boolean
local function queueAfter(queue, anchor, action)
    ISTimedActionQueue.addAfter(anchor, action)
    return queue:indexOf(action) ~= -1
end

--- With keepAction the steps go before the action, otherwise they replace it.
---@param queue      table
---@param actions    table[]
---@param keepAction boolean
local function replaceHead(queue, actions, keepAction)
    if keepAction then
        for i = #actions, 1, -1 do
            table.insert(queue.queue, 1, actions[i])
        end
    else
        table.remove(queue.queue, 1)
        if actions[1] then
            table.insert(queue.queue, 1, actions[1])
            local anchor = actions[1]
            for i = 2, #actions do
                if queueAfter(queue, anchor, actions[i]) then
                    anchor = actions[i]
                end
            end
        end
    end
    local head = queue.queue[1]
    queue.current = head
    if head then
        head:begin()
    end
end

--- True when other actions took its place.
---@param action table
---@return boolean
function ReloadRules.beginAction(action)
    if action.gunworksRulesChecked then
        return false
    end
    action.gunworksRulesChecked = true

    local handler = ReloadAnim.getHandlerForAction(action)
    if not ReloadRules.hasRules(handler) then
        return false
    end
    local queue = getQueue(action.character)
    if not queue or queue.queue[1] ~= action then
        return false
    end
    local step = ReloadRules.stepOf(action)
    if not step then
        return false
    end
    local gun = action.gun

    local gunId = gun:getID()
    local unwanted = ReloadRules.unwantedRacks[gunId]
    ReloadRules.unwantedRacks[gunId] = nil
    if unwanted and step == "rack" then
        replaceHead(queue, {}, false)
        return true
    end

    if (action.gunworksRuleDepth or 0) >= ReloadRules.MAX_DEPTH then
        warnOnce("the rules of " .. tostring(gun:getFullType())
                .. " keep adding steps; stopped after " .. ReloadRules.MAX_DEPTH)
        return false
    end

    local ctx = ReloadRules.buildContext(action.character, gun, step, action)
    local instead = ReloadRules.evaluate(handler, "instead", step, ctx)
    if instead then
        replaceHead(queue, ReloadRules.createSteps(instead, ctx, action), false)
        return true
    end

    local before = ReloadRules.evaluate(handler, "before", step, ctx)
    if before and #before > 0 then
        local actions = ReloadRules.createSteps(before, ctx, action)
        if #actions > 0 then
            replaceHead(queue, actions, true)
            return true
        end
    end
    return false
end

--- Has to run before the vanilla perform, which moves the queue to the next action.
---@param action table
function ReloadRules.afterAction(action)
    local handler = ReloadAnim.getHandlerForAction(action)
    if not ReloadRules.hasRules(handler) then
        return
    end
    local step = ReloadRules.stepOf(action)
    if not step then
        return
    end
    local gun = action.gun
    ReloadRules.recordStroke(gun, step)

    local vanillaRack = ReloadRules.vanillaQueuesRack(action)
    local stepDef = ReloadRules.steps[step]
    if vanillaRack and stepDef and stepDef.dropsRackAfter then
        ReloadRules.unwantedRacks[gun:getID()] = true
        vanillaRack = false
    end

    local queue = getQueue(action.character)
    local index = queue and queue:indexOf(action) or -1
    if index == -1 then
        return
    end
    local behind = queue.queue[index + 1]
    local rackBehind = behind ~= nil and behind.Type == "ISRackFirearm" and sameGun(behind.gun, gun)

    local ctx = ReloadRules.buildContext(action.character, gun, step, action)
    ctx.rackQueued = rackBehind or vanillaRack
    local after = ReloadRules.evaluate(handler, "after", step, ctx)
    if not after or #after == 0 then
        return
    end

    local actions = ReloadRules.createSteps(after, ctx, action)
    local anchor = rackBehind and behind or action
    for i = 1, #actions do
        if queueAfter(queue, anchor, actions[i]) then
            anchor = actions[i]
        end
    end
end

--- True when the rules took care of the reload.
---@param playerObj IsoPlayer
---@param gun       HandWeapon
---@return boolean
function ReloadRules.planReload(playerObj, gun)
    if not instanceof(gun, "HandWeapon") or gun:getMagazineType() or gun:isJammed() then
        return false
    end
    local handler = ReloadAnim.GetHandlerForGun(gun)
    if not ReloadRules.hasRules(handler) then
        return false
    end
    local ctx = ReloadRules.buildContext(playerObj, gun, "loadRounds", nil)
    local instead = ReloadRules.evaluate(handler, "instead", "loadRounds", ctx)
    if not instead then
        return false
    end
    local actions = ReloadRules.createSteps(instead, ctx, nil)
    for i = 1, #actions do
        ISTimedActionQueue.add(actions[i])
    end
    return true
end

return ReloadRules
