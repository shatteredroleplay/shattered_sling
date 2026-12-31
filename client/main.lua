local forced = {}
local hidden = false

local function isHidden(ped)
    if next(forced) or GetEntityAlpha(ped) == 0 then return true end
    if not IsEntityVisible(ped) and not IsFirstPersonAimCamActive() then return true end

    return IsNuiFocused() and GetRenderingCam() ~= -1
end

exports('setHidden', function (state)
    forced[GetInvokingResource() or 'self'] = state and true or nil
end)

AddEventHandler('onResourceStop', function (resource)
    forced[resource] = nil

    if resource ~= GetCurrentResourceName() then return end

    ClearSling()
    LocalPlayer.state:set('slingHidden', nil, true)
end)

UpdateSlingHidden = function ()
    local state = isHidden(PlayerPedId())
    if state == hidden then return end

    hidden = state
    LocalPlayer.state:set('slingHidden', state or nil, true)
end

CreateThread(function ()
    if LocalPlayer.state.isLoggedIn then
        RefreshItems()

        local weapon = exports.ox_inventory:getCurrentWeapon()

        if weapon then
            TriggerEvent('ox_inventory:currentWeapon', weapon)
        end
    end

    while true do
        UpdateSlingHidden()
        Wait(HasSling() and 100 or 500)
    end
end)
