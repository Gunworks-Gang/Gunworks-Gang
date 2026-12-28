local RequiredAttachment = {}

-------------------------------------------------
-- Registry: childFullType -> { parentFullType = true, ... }
-------------------------------------------------
RequiredAttachment.Dependencies = {}

-------------------------------------------------
-- Registry: childFullType -> { parentFullType = true, ... }
-------------------------------------------------
RequiredAttachment.AnyDependencies = {}

-------------------------------------------------
-- Reverse lookup: parentFullType -> { childFullType = true, ... }
-------------------------------------------------
RequiredAttachment.Dependents = {}

local function hasEntries(tbl)
    if not tbl then return false end
    for _, _ in pairs(tbl) do
        return true
    end
    return false
end

-------------------------------------------------
-- Registration API
-------------------------------------------------

--- parentTypes is one parent, a list where any is enough, or { all = {...}, any = {...} }. A weapon can be a
--- parent, and then it takes the child alone.
---@param childType   string | string[]
---@param parentTypes string | string[] | table
function RequiredAttachment.RegisterRequired(childType, parentTypes)
    if not childType or not parentTypes then return end

    if type(childType) == "table" then
        for _, childTypeEntry in ipairs(childType) do
            if childTypeEntry then
                RequiredAttachment.RegisterRequired(childTypeEntry, parentTypes)
            end
        end
        return
    end

    if not RequiredAttachment.Dependencies[childType] then
        RequiredAttachment.Dependencies[childType] = {}
    end

    if not RequiredAttachment.AnyDependencies[childType] then
        RequiredAttachment.AnyDependencies[childType] = {}
    end

    local allParentsToAdd = {}
    local anyParentsToAdd = {}

    if type(parentTypes) == "string" then
        allParentsToAdd[#allParentsToAdd + 1] = parentTypes
    elseif type(parentTypes) == "table" then
        local hasExplicitGroups = parentTypes.all ~= nil or parentTypes.any ~= nil

        if hasExplicitGroups then
            if type(parentTypes.all) == "string" then
                allParentsToAdd[#allParentsToAdd + 1] = parentTypes.all
            elseif type(parentTypes.all) == "table" then
                for _, parentType in ipairs(parentTypes.all) do
                    allParentsToAdd[#allParentsToAdd + 1] = parentType
                end
            end

            if type(parentTypes.any) == "string" then
                anyParentsToAdd[#anyParentsToAdd + 1] = parentTypes.any
            elseif type(parentTypes.any) == "table" then
                for _, parentType in ipairs(parentTypes.any) do
                    anyParentsToAdd[#anyParentsToAdd + 1] = parentType
                end
            end
        else
            for _, parentType in ipairs(parentTypes) do
                anyParentsToAdd[#anyParentsToAdd + 1] = parentType
            end
        end
    end

    for _, parentType in ipairs(allParentsToAdd) do
        if parentType then
            RequiredAttachment.Dependencies[childType][parentType] = true

            if not RequiredAttachment.Dependents[parentType] then
                RequiredAttachment.Dependents[parentType] = {}
            end
            RequiredAttachment.Dependents[parentType][childType] = true
        end
    end

    for _, parentType in ipairs(anyParentsToAdd) do
        if parentType then
            RequiredAttachment.AnyDependencies[childType][parentType] = true

            if not RequiredAttachment.Dependents[parentType] then
                RequiredAttachment.Dependents[parentType] = {}
            end
            RequiredAttachment.Dependents[parentType][childType] = true
        end
    end

    if not hasEntries(RequiredAttachment.Dependencies[childType]) then
        RequiredAttachment.Dependencies[childType] = nil
    end
    if not hasEntries(RequiredAttachment.AnyDependencies[childType]) then
        RequiredAttachment.AnyDependencies[childType] = nil
    end
end

---@param entriesTable table
function RequiredAttachment.RegisterMultipleDependencies(entriesTable)
    if not entriesTable then return end

    for childType, parentTypes in pairs(entriesTable) do
        RequiredAttachment.RegisterRequired(childType, parentTypes)
    end
end

-------------------------------------------------
-- Functions to check for parents
-------------------------------------------------

---@param childType string
---@return table | nil
function RequiredAttachment.GetRequiredParents(childType)
    if not childType then return nil end
    local allParents = RequiredAttachment.Dependencies[childType]
    local anyParents = RequiredAttachment.AnyDependencies[childType]
    if not allParents and not anyParents then return nil end

    local parentsList = {}
    if allParents then
        for parentType, _ in pairs(allParents) do
            parentsList[#parentsList + 1] = parentType
        end
    end

    if anyParents then
        for parentType, _ in pairs(anyParents) do
            parentsList[#parentsList + 1] = parentType
        end
    end

    if #parentsList == 0 then
        return nil
    end

    local uniqueParents = {}
    local seen = {}
    for _, parentType in ipairs(parentsList) do
        if not seen[parentType] then
            uniqueParents[#uniqueParents + 1] = parentType
            seen[parentType] = true
        end
    end

    return uniqueParents
end

---@param childType  string
---@param parentType string
---@return boolean
function RequiredAttachment.RequiresParent(childType, parentType)
    if not childType or not parentType then return false end
    local inAll = RequiredAttachment.Dependencies[childType]
        and RequiredAttachment.Dependencies[childType][parentType] == true
    local inAny = RequiredAttachment.AnyDependencies[childType]
        and RequiredAttachment.AnyDependencies[childType][parentType] == true
    return inAll or inAny
end

---@param weapon    HandWeapon
---@param childType string
---@return boolean
function RequiredAttachment.HasAllRequiredParents(weapon, childType)
    if not weapon or not childType then return false end

    local requiredAll = RequiredAttachment.Dependencies[childType]
    local requiredAny = RequiredAttachment.AnyDependencies[childType]

    if not requiredAll and not requiredAny then return true end

    local weaponType = weapon:getFullType()

    if requiredAll then
        for parentType, _ in pairs(requiredAll) do
            if parentType ~= weaponType and not RequiredAttachment.IsPartInstalledOnWeapon(weapon, parentType) then
                return false
            end
        end
    end

    if requiredAny then
        local hasAnyParent = false
        for parentType, _ in pairs(requiredAny) do
            if parentType == weaponType or RequiredAttachment.IsPartInstalledOnWeapon(weapon, parentType) then
                hasAnyParent = true
                break
            end
        end

        if not hasAnyParent then
            return false
        end
    end

    return true
end

-------------------------------------------------
-- functions to check for children
-------------------------------------------------

---@param weapon     HandWeapon
---@param parentType string
---@return table | nil
function RequiredAttachment.GetInstalledChildren(weapon, parentType)
    if not weapon or not parentType then return nil end

    local children = RequiredAttachment.Dependents[parentType]
    if not children then return nil end

    local installedChildren = {}
    local parts = weapon:getAllWeaponParts()
    if not parts then return nil end

    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part then
            local partFullType = part:getFullType()
            if children[partFullType] then
                installedChildren[#installedChildren + 1] = {
                    fullType = partFullType,
                    partType = part:getPartType(),
                    part = part,
                }
            end
        end
    end

    return #installedChildren > 0 and installedChildren or nil
end

---@param weapon     HandWeapon
---@param parentType string
---@return boolean
function RequiredAttachment.HasInstalledChildren(weapon, parentType)
    return RequiredAttachment.GetInstalledChildren(weapon, parentType) ~= nil
end

---@param weapon     HandWeapon
---@param parentType string
---@return table | nil
function RequiredAttachment.GetInstalledChildrenTypes(weapon, parentType)
    local children = RequiredAttachment.GetInstalledChildren(weapon, parentType)
    if not children then return nil end

    local childTypes = {}
    for _, childData in ipairs(children) do
        childTypes[#childTypes + 1] = childData.fullType
    end
    return childTypes
end

---@param weapon       HandWeapon
---@param partFullType string
---@return boolean
function RequiredAttachment.IsPartInstalledOnWeapon(weapon, partFullType)
    if not weapon or not partFullType then return false end

    local parts = weapon:getAllWeaponParts()
    if not parts then return false end

    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part and part:getFullType() == partFullType then
            return true
        end
    end

    return false
end

---@param weapon    HandWeapon
---@param childType string
---@return boolean
function RequiredAttachment.CanInstallChild(weapon, childType)
    if not weapon or not childType then return true end
    return RequiredAttachment.HasAllRequiredParents(weapon, childType)
end

--- False while an installed part needs it.
---@param weapon     HandWeapon
---@param parentType string
---@return boolean
function RequiredAttachment.CanRemoveParent(weapon, parentType)
    if not weapon or not parentType then return true end

    local children = RequiredAttachment.GetInstalledChildren(weapon, parentType)
    if not children then return true end

    local weaponType = weapon:getFullType()
    for _, childData in ipairs(children) do
        local allParents = RequiredAttachment.Dependencies[childData.fullType]
        local anyParents = RequiredAttachment.AnyDependencies[childData.fullType]
        local neededByAll = allParents ~= nil and allParents[parentType] == true
        local anyMetByWeapon = anyParents ~= nil and anyParents[weaponType] == true
        if neededByAll or not anyMetByWeapon then
            return false
        end
    end

    return true
end

-------------------------------------------------
-- Valids
-------------------------------------------------
---@param weapon         HandWeapon
---@param attachmentType string
---@return boolean
function RequiredAttachment.IsInstallationBlocked(weapon, attachmentType)
    if not weapon or not attachmentType then return false end
    return not RequiredAttachment.CanInstallChild(weapon, attachmentType)
end

---@param weapon         HandWeapon
---@param attachmentType string
---@return boolean
function RequiredAttachment.IsRemovalBlocked(weapon, attachmentType)
    if not weapon or not attachmentType then return false end
    return not RequiredAttachment.CanRemoveParent(weapon, attachmentType)
end

return RequiredAttachment
