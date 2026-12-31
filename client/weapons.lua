local token = 0
local inHand = false
local switching = nil
local prepared = nil
local settle = nil

local function loadAnim(dict)
    if not DoesAnimDictExist(dict) then return false end

    local timeout = GetGameTimer() + 3000

    RequestAnimDict(dict)
    while not HasAnimDictLoaded(dict) do
        if GetGameTimer() > timeout then return false end
        Wait(0)
    end

    return true
end

local function playAnim(ped, dict, anim)
    local moved = not IsPedStill(ped) and (not IsPedWalking(ped) and anim.running or anim.moving)
    local played = moved or anim

    TaskPlayAnim(ped, dict, played.clip, anim.blend or 4.0, anim.fade or 2.5, played.time, anim.flag or 48, 0.0, false, 2, false)

    return played
end

local function blockFiring(time)
    local started, finish = token, GetGameTimer() + time

    CreateThread(function ()
        while started == token and GetGameTimer() < finish do
            DisableControlAction(0, 24, true)
            DisableControlAction(0, 142, true)
            DisablePlayerFiring(PlayerId(), true)

            if not inHand then
                DisableControlAction(0, 25, true)
                DisableControlAction(0, 140, true)
                DisableControlAction(0, 141, true)
            end

            Wait(0)
        end
    end)
end

local function selectWeapon(slot, name, heldId)
    Inventory.weaponEquipped, Inventory.weaponName = slot, name

    return SetSlingWeapon(name, slot, heldId)
end

local function prepare(change)
    local pending = { slot = change.slot, action = selectWeapon(change.slot, change.name, change.held) }

    prepared = pending

    SetTimeout(1500, function ()
        if prepared ~= pending then return end

        prepared = nil
        Inventory.weaponEquipped, Inventory.weaponName = nil, nil
        CancelSlingWeapon()
        UpdateSling()
    end)
end

exports('switch', function (from, to)
    local item = GetWeaponItem(to)
    if not item or not Config.weapons[item.name] or not Config.weapons[Inventory.weaponName] then return false end

    switching = { slot = to, name = item.name, held = from }

    return true
end)

exports('draw', function (slot)
    local item = GetWeaponItem(slot)
    if not item then return nil end

    local pending = prepared

    prepared = nil
    token = token + 1
    inHand = false

    local action

    if pending and pending.slot == slot then
        action = pending.action
    else
        action = selectWeapon(slot, item.name)
    end

    local ped = PlayerPedId()
    local weapon = Config.weapons[item.name]
    local sidearm = not weapon and not IsPedInAnyVehicle(ped, false) and IsSidearmOneHanded()
    if not weapon and not sidearm then return nil end

    local pullout = Config.pullouts[sidearm and 'sidearm' or action or weapon.side]

    if IsPedInAnyVehicle(ped, false) or not loadAnim(pullout.dict) then return 0 end

    local played = playAnim(ped, pullout.dict, pullout)
    local draw = weapon and weapon.hand and played.draw or pullout.draw

    if sidearm then
        UpdateSling(played.time)
    end

    blockFiring(pullout.ready)
    Wait(draw)

    return pullout.ready - draw
end)

exports('holster', function ()
    local slot, weapon = Inventory.weaponEquipped, Config.weapons[Inventory.weaponName]
    local ped = PlayerPedId()
    local sidearm = slot and not weapon and not IsPedInAnyVehicle(ped, false) and IsSidearmOneHanded()
    if not slot or not (weapon or sidearm) then return false end

    if IsPedInAnyVehicle(ped, false) or IsEntityDead(ped) or IsPedRagdoll(ped) then return true end

    local pullout = Config.pullouts[sidearm and 'sidearm' or IsSlingCarried(slot) and 'hand' or weapon.side]
    local holster = pullout.holster

    if not loadAnim(pullout.dict) then return true end

    playAnim(ped, pullout.dict, holster)
    settle = holster.settle

    if sidearm then
        UpdateSling(holster.time)
    end

    if holster.stow > 0 then
        blockFiring(holster.stow)
        Wait(holster.stow)
    end

    return true
end)

AddEventHandler('ox_inventory:currentWeapon', function (item)
    if item then
        inHand, prepared = true, nil

        if not Inventory.weaponEquipped then
            selectWeapon(item.slot, item.name)
        end

        return
    end

    local change, rest = switching, settle

    if Config.weapons[Inventory.weaponName] then
        RemoveAllPedWeapons(PlayerPedId(), true)
    end

    token = token + 1
    inHand, switching, settle, prepared = false, nil, nil, nil
    Inventory.weaponEquipped, Inventory.weaponName = nil, nil
    UpdateSling(rest)

    if change then
        prepare(change)
    end
end)
