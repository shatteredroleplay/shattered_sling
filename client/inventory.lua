Inventory = {}

local mask = 0xFFFFFFFF
local items = {}
local loaded = false
local components = {}
local names = {}

for weapon, data in pairs(Config.weapons) do
    names[weapon] = {}

    for component in pairs(data.components or {}) do
        names[weapon][GetHashKey(component) & mask] = component
    end
end

local function isWeapon(item)
    return type(item) == 'table' and type(item.name) == 'string' and item.name:sub(1, 7) == 'WEAPON_'
end

local function readItems()
    local found = {}

    for _, item in pairs(exports.ox_inventory:GetPlayerItems() or {}) do
        if isWeapon(item) then
            found[item.slot] = { id = item.slot, name = item.name, metadata = item.metadata or {} }
        end
    end

    return found
end

local function isSame(a, b)
    return a ~= nil and b ~= nil and a.name == b.name and a.metadata.serial == b.metadata.serial
end

local function getMoved(old, new, id)
    local item = id and old[id]
    if not item or isSame(item, new[id]) then return id end

    for slot, other in pairs(new) do
        if isSame(item, other) and not isSame(item, old[slot]) then return slot end
    end

    return new[id] and new[id].name == item.name and id or nil
end

local function isTouched(changes)
    for slot, item in pairs(changes) do
        if items[slot] or isWeapon(item) then return true end
    end

    return false
end

local function getHashes(name)
    if not components[name] then
        local item = exports.ox_inventory:Items(name)

        components[name] = item and item.client and item.client.component or {}
    end

    return components[name]
end

GetWeaponItem = function (slot)
    return items[slot]
end

GetWeaponItems = function ()
    return items
end

GetComponents = function (item)
    local known, found = names[item.name], {}

    for _, name in ipairs(known and item.metadata.components or {}) do
        for _, hash in ipairs(getHashes(name)) do
            local component = known[hash & mask]

            if component then
                found[#found + 1] = component
            end
        end
    end

    table.sort(found)

    return found
end

RefreshItems = function ()
    local old = items

    items, loaded = readItems(), true

    if Inventory.weaponEquipped then
        Inventory.weaponEquipped = getMoved(old, items, Inventory.weaponEquipped) or Inventory.weaponEquipped
    end

    MoveSling(function (id)
        return getMoved(old, items, id)
    end)
end

AddEventHandler('ox_inventory:updateInventory', function (changes)
    if loaded and not isTouched(changes) then return end

    RefreshItems()
end)

RegisterNetEvent('ox_inventory:setPlayerInventory', function ()
    loaded = false
end)

AddStateBagChangeHandler('isLoggedIn', ('player:%s'):format(GetPlayerServerId(PlayerId())), function (_, _, value)
    if value then return end

    items, loaded = {}, false
    Inventory.weaponEquipped, Inventory.weaponName = nil, nil
    MoveSling(function () end)
end)
