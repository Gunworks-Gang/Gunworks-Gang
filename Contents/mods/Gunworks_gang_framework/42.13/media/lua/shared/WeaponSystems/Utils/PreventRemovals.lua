local PreventRemoval = {}

-------------------------------------------------
-- Registry: fullType -> true
-------------------------------------------------
PreventRemoval.KnownParts = {}

--- Parts that cannot be taken off the gun.
---@param parts string | string[]
function PreventRemoval.Register(parts)
    if type(parts) == "string" then
        PreventRemoval.KnownParts[parts] = true
    elseif type(parts) == "table" then
        for _, fullType in ipairs(parts) do
            PreventRemoval.KnownParts[fullType] = true
        end
    end
end

---@param fullType string
---@return boolean
function PreventRemoval.IsPermanent(fullType)
    return PreventRemoval.KnownParts[fullType] == true
end

return PreventRemoval
