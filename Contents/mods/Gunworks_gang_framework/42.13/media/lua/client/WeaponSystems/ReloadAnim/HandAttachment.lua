-- Adds a right-hand attachment point to the player models. Without it, reload props are drawn at the feet.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")

local HAND_ATTACH_ID = ReloadAnim.RELOAD_HAND_ATTACH_LOCATION
local HAND_BONE = "Bip01_R_Hand"

--- Only used on creation, so values tuned in the attachment editor are kept.
local OFFSET = { x = 0.0, y = 0.0, z = 0.0 }
local ROTATE = { x = 0.0, y = 0.0, z = 0.0 }

local BODY_MODELS = { "FemaleBody", "MaleBody" }

local RETRY_LIMIT = 600

---@param modelName string
---@return boolean
local function ensureOne(modelName)
    local sm = getScriptManager()
    if not sm then return false end
    local ms = sm:getModelScript(modelName)
    if not ms then return false end
    if ms:getAttachmentById(HAND_ATTACH_ID) then
        return true
    end

    local att = ModelAttachment.new(HAND_ATTACH_ID)
    if not att then return false end
    att:setBone(HAND_BONE)
    att:getOffset():set(OFFSET.x, OFFSET.y, OFFSET.z)
    att:getRotate():set(ROTATE.x, ROTATE.y, ROTATE.z)
    ms:addAttachment(att)
    return ms:getAttachmentById(HAND_ATTACH_ID) ~= nil
end

---@return boolean
local function ensureAll()
    local allPresent = true
    for i = 1, #BODY_MODELS do
        local present = false
        local ok = pcall(function () present = ensureOne(BODY_MODELS[i]) end)
        if not ok then
            present = false
        end
        if not present then
            allPresent = false
        end
    end
    return allPresent
end

local retrying = false
local retryTicks = 0

local function retryTick()
    retryTicks = retryTicks + 1
    if ensureAll() or retryTicks >= RETRY_LIMIT then
        Events.OnTick.Remove(retryTick)
        retrying = false
    end
end

--- Retries until the player models are loaded.
local function init()
    if ensureAll() then
        return
    end
    if not retrying then
        retrying = true
        retryTicks = 0
        Events.OnTick.Add(retryTick)
    end
end

Events.OnGameBoot.Add(init)
-- OnGameBoot does not fire again when joining a server.
Events.OnGameStart.Add(init)
init()

return ReloadAnim
