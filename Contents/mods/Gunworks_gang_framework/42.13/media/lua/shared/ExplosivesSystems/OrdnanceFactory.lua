local OrdnanceFactory = {}

--------------------------------------------------------------------
--- Default ordnance parameters – merged throw + explosive config
--------------------------------------------------------------------
OrdnanceFactory.Defaults = {
    throwForce          = 8,
    maxThrowDist        = 20,
    worldModel          = nil,
    forwardOffset       = 0.50,
    heightOffset        = 0.55,
    floorBounces        = 0,
    bounceEnergy        = 0.45,
    throwSpeed          = 12,
    arcFactor           = 0.12,
    maxArc              = 1.5,
    aimOffset           = 1.5,
    soundThrow          = nil,
    soundBounce         = nil,
    detonateOnImpact    = false,
    detonationDelay     = 0,
    soundDetonate       = nil,
    parentItem          = nil,
    explosionFXObject   = nil,
    explosionFXDuration = 5,
    frames              = nil,
    directProjectile    = false,
    spinForce           = { 10, 30 },
}

OrdnanceFactory.Registry = {}

OrdnanceFactory.AmmoRegistry = {}

--- Launched rounds follow the barrel, not the cursor.
OrdnanceFactory.AmmoDefaultOverrides = { aimOffset = 0 }

local function mergeDefaults(defaults, overrides)
    local result = {}
    for k, v in pairs(defaults) do
        result[k] = v
    end
    if overrides then
        for k, v in pairs(overrides) do
            result[k] = v
        end
    end
    return result
end

--------------------------------------------------------------------
--- Register a throwable / explosive item.
--- Pass a single table with any overrides; unspecified keys use defaults.
---
---   OrdnanceFactory.Register("MyMod.Grenade", {
---       throwForce = 10, maxThrowDist = 25, floorBounces = 3,
---       explosionPower = 80, explosionRange = 5,
---       detonateOnImpact = true,
---   })
---
---   OrdnanceFactory.Register("MyMod.Rock", {
---       throwForce = 12, floorBounces = 4,
---   })
--------------------------------------------------------------------
function OrdnanceFactory.Register(fullType, overrides)
    if not fullType then return end
    local params = mergeDefaults(OrdnanceFactory.Defaults, overrides)
    OrdnanceFactory.Registry[fullType] = params
end

--------------------------------------------------------------------
--- Getters
--------------------------------------------------------------------
function OrdnanceFactory.GetParams(fullType)
    return OrdnanceFactory.Registry[fullType]
end

--------------------------------------------------------------------
--- Checks
--------------------------------------------------------------------
function OrdnanceFactory.IsRegistered(fullType)
    return OrdnanceFactory.Registry[fullType] ~= nil
end

function OrdnanceFactory.IsExplosive(fullType)
    local p = OrdnanceFactory.Registry[fullType]
    return p ~= nil and (p.detonateOnImpact == true or (p.detonationDelay or 0) > 0)
end

--------------------------------------------------------------------
--- Register an ammunition type as explosive ordnance.
---
---   OrdnanceFactory.RegisterAmmo("MyMod.40mm_HE", {
---       throwSpeed = 25, maxThrowDist = 40, arcFactor = 0.03,
---       explosionPower = 180, explosionRange = 4,
---       detonateOnImpact = true,
---       worldModel = "MyMod.40mm_Projectile",
---   })
--------------------------------------------------------------------
function OrdnanceFactory.RegisterAmmo(bulletFullType, overrides)
    if not bulletFullType then return end
    local base = mergeDefaults(OrdnanceFactory.Defaults, OrdnanceFactory.AmmoDefaultOverrides)
    local params = mergeDefaults(base, overrides)
    OrdnanceFactory.AmmoRegistry[bulletFullType] = params
end

--------------------------------------------------------------------
--- Ammo registry getters
--------------------------------------------------------------------
function OrdnanceFactory.GetAmmoParams(bulletFullType)
    return OrdnanceFactory.AmmoRegistry[bulletFullType]
end

function OrdnanceFactory.IsAmmoRegistered(bulletFullType)
    return OrdnanceFactory.AmmoRegistry[bulletFullType] ~= nil
end

function OrdnanceFactory.IsAmmoExplosive(bulletFullType)
    local p = OrdnanceFactory.AmmoRegistry[bulletFullType]
    return p ~= nil and (p.detonateOnImpact == true or (p.detonationDelay or 0) > 0)
end

return OrdnanceFactory
