-- Slots for the props held during a reload. Runs on file load, because OnGameBoot does not fire again when
-- joining a server.

local ReloadAnim = require("WeaponSystems/Utils/ReloadAnim")

if AttachedLocations then
    local humanGroup = AttachedLocations.getGroup("Human")
    if humanGroup then
        humanGroup:getOrCreateLocation(ReloadAnim.RELOAD_MAGAZINE_ATTACH_LOCATION):setAttachmentName("Bip01_Prop2")
        humanGroup:getOrCreateLocation(ReloadAnim.RELOAD_HAND_ATTACH_LOCATION):setAttachmentName("GunworksReloadHand")
    end
end

return ReloadAnim
