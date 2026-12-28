-- Updates the gun parts in one pass per tick, in a fixed order.

local PartReconcile = {}

local providers = {}

local function sortByOrder()
    table.sort(providers, function(a, b) return a.order < b.order end)
end

--- Lowest order first. partTypes is only used to warn about conflicts.
---@param id        string
---@param order     number
---@param fn        fun(player: IsoPlayer)
---@param partTypes string[] | nil
function PartReconcile.register(id, order, fn, partTypes)
    if type(id) ~= "string" or type(fn) ~= "function" then
        return
    end
    order = tonumber(order) or 0
    for i = 1, #providers do
        if providers[i].id == id then
            providers[i] = { id = id, order = order, fn = fn, partTypes = partTypes }
            sortByOrder()
            return
        end
    end
    providers[#providers + 1] = { id = id, order = order, fn = fn, partTypes = partTypes }
    sortByOrder()
end

---@return { id: string, order: number }[]
function PartReconcile.list()
    local out = {}
    for i = 1, #providers do
        out[i] = { id = providers[i].id, order = providers[i].order }
    end
    return out
end

--- An error in one does not stop the rest.
---@param player IsoPlayer | nil
local function runProviders(player)
    if not player then
        return
    end
    for i = 1, #providers do
        pcall(providers[i].fn, player)
    end
end

--- Warns when two providers use the same part type.
local function checkConflicts()
    local owner = {}
    for i = 1, #providers do
        local p = providers[i]
        if p.partTypes then
            for j = 1, #p.partTypes do
                local pt = p.partTypes[j]
                if owner[pt] and owner[pt] ~= p.id then
                    print(string.format(
                        "[Gunworks/PartReconcile] WARNING: PartType '%s' is claimed by both '%s' and '%s' "
                        .. "-- they will fight over it every tick. Assign it to exactly one provider.",
                        tostring(pt), tostring(owner[pt]), tostring(p.id)))
                else
                    owner[pt] = p.id
                end
            end
        end
    end
end

-- The dedicated server has no player tick.
if not isServer() then
    Events.OnPlayerUpdate.Add(runProviders)
end
Events.OnGameBoot.Add(checkConflicts)

return PartReconcile
