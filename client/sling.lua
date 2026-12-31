local sling = Config.sling
local addon = Config.slingClothes or { clothes = {}, bulk = {} }
local carrying = Config.pullouts.hand
local poses = carrying.carry
local sidearm = Config.pullouts.sidearm
local sides = { 'back', 'front' }
local spots = { 'back', 'front', 'hand' }
local components = { 3, 4, 5, 7, 8, 9, 10, 11 }
local noOffset = vec3(0.0, 0.0, 0.0)
local upward = vec3(0.0, 0.0, 1.0)
local unarmed = `WEAPON_UNARMED`
local fullBodyAnim = `SCRIPT_TASK_PLAY_ANIM`
local checkInterval = 100
local checksPerScan = 10
local checksPerNap = 4
local checksWhileDrawn = 2
local hiddenInterval = 150
local scansPerReread = 10
local framesAfterChange = 20
local turnPatience = 600
local carryRetry = 1000
local zoomedFov = 35.0
local paces = {
    { within = 15.0, steady = 0, busy = 100, aim = 100 },
    { within = 25.0, steady = 0, busy = 200, aim = 200 },
    { within = 40.0, steady = 25, busy = 200, aim = 200 },
    { within = math.huge, steady = 45, busy = 300, aim = 300, far = true },
}
local carried = {}
local measured = { m = {}, f = {} }
local bodies = {}
local watchedBodies = {}
local watching = false
local lastUsed = {}
local oneHanded = {}
local previous = nil
local undo = nil
local handItem = nil
local turn = 0
local published = nil
local hasGuns = false
local frameAt, frameTime = nil, 0.0
local zoomAt, zoomed = nil, false
local nextHidden = 0
local sin, cos, sqrt, asin, atan, min, max, degrees = math.sin, math.cos, math.sqrt, math.asin, math.atan, math.min, math.max, 180.0 / math.pi

local leftClips = {
    poses.idle, poses.walk, poses.run, poses.crouch,
    carrying.holster.clip, carrying.holster.moving.clip,
    carrying.clip, carrying.moving.clip,
}

local poseClips = {}

for _, clip in pairs(poses) do
    poseClips[clip] = true
end

if sidearm then
    for _, anim in ipairs({ sidearm, sidearm.holster }) do
        for _, played in pairs({ anim, anim.moving, anim.running }) do
            leftClips[#leftClips + 1], poseClips[played.clip] = played.clip, true
        end
    end
end

local directions = {}

for i = 1, sling.free.directions do
    local height = 1.0 - (2.0 * i - 1.0) / sling.free.directions
    local width, angle = math.sqrt(1.0 - height * height), i * math.pi * (3.0 - math.sqrt(5.0))

    directions[i] = vec3(width * math.cos(angle), width * math.sin(angle), height)
end

local function getMoves(names)
    local moves = {}

    for _, name in ipairs(names) do
        local pullout = Config.pullouts[name]

        for _, anim in ipairs({ pullout, pullout.moving }) do
            local places = anim.places or pullout.places

            if places then
                moves[#moves + 1] = { dict = pullout.dict, clip = anim.clip, length = pullout.time, draw = pullout.draw, places = places, swing = pullout.swing }
            end
        end
    end

    return moves
end

for _, group in ipairs(sling.oneHanded or {}) do
    oneHanded[group & 0xFFFFFFFF] = true
end

local draws = getMoves({ 'back' })
local turns = getMoves({ 'swap', 'switch' })

local function deleteAll(objects)
    for i = #objects, 1, -1 do
        DeleteEntity(objects[i])
    end
end

local function stopCarry(body)
    if not body.carry then return end

    StopAnimTask(body.ped, carrying.dict, body.carry, 4.0)
    body.carry = nil
end

local function dropSlot(body, spot)
    local slot = body.slots[spot]
    if not slot then return end

    body.slots[spot] = nil

    if spot == 'hand' then
        stopCarry(body)
    end

    deleteAll(slot.gun)
    deleteAll(slot.strap)
end

local function dropBody(serverId)
    local body = bodies[serverId]
    if not body then return end

    bodies[serverId] = nil
    watchedBodies[body] = nil

    for _, spot in ipairs(spots) do
        dropSlot(body, spot)
    end
end

local function readDigit(collections, collection, index)
    local digits = collections and collections[collection]
    if not digits or index < 0 or index >= #digits then return nil end

    return tonumber(digits:sub(index + 1, index + 1), 36)
end

local function readAddon(tables, sex, component, collection, index)
    local pieces = tables and tables[sex]

    return readDigit(pieces and pieces[component], collection, index)
end

local function measurePiece(ped, sex, component, drawable)
    local pieces = measured[sex][component]

    if not pieces then
        pieces = {}
        measured[sex][component] = pieces
    end

    if pieces[drawable] then return pieces[drawable] end

    local name = GetPedDrawableVariationCollectionName(ped, component)
    local collection = (name or ''):lower()
    local index = GetPedDrawableVariationCollectionLocalIndex(ped, component) or -1
    local clothes = sling.clothes[sex][component]
    local piece = { size = readAddon(addon.clothes, sex, component, collection, index) }

    if not piece.size then
        piece.size = clothes and (readDigit(clothes, collection, index) or sling.unknown.size[component]) or 1
    end

    for _, side in ipairs(sides) do
        local bulky = sling.bulk[side][sex][component]
        local extra = readAddon(addon.bulk[side], sex, component, collection, index)

        if extra then
            piece[side] = extra
        elseif drawable > 0 and not (bulky and bulky[collection]) then
            piece[side] = sling.unknown.bulk[side][component] or 0
        else
            piece[side] = readDigit(bulky, collection, index) or 0
        end
    end

    if name and drawable >= 0 then
        pieces[drawable] = piece
    end

    return piece
end

local function measure(ped)
    local sex = sling.peds[GetEntityModel(ped)]

    if not sex then
        return sling.customPed.sex, sling.customPed.size, 0, 0, false
    end

    local size, back, front = 1, 0, 0

    for _, component in ipairs(components) do
        local piece = measurePiece(ped, sex, component, GetPedDrawableVariation(ped, component))

        size = math.max(size, piece.size)
        back = math.max(back, piece.back)
        front = math.max(front, piece.front)
    end

    return sex, math.min(size, #sling.frames[sex].back), back, front, true
end

local function getAxes(rot)
    local x, y, z = math.rad(rot.x), math.rad(rot.y), math.rad(rot.z)
    local sx, cx = math.sin(x), math.cos(x)
    local sy, cy = math.sin(y), math.cos(y)
    local sz, cz = math.sin(z), math.cos(z)

    return vec3(cz * cy - sz * sx * sy, sz * cy + cz * sx * sy, -cx * sy),
        vec3(-sz * cx, cz * cx, sx),
        vec3(cz * sy + sz * sx * cy, sz * sy - cz * sx * cy, cx * cy)
end

local function dot(a, b)
    return a.x * b.x + a.y * b.y + a.z * b.z
end

local function cross(a, b)
    return vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
end

local function unit(v, fallback)
    local length = #v

    return length > 0.001 and v / length or fallback
end

local function ease(amount)
    return amount * amount * (3.0 - 2.0 * amount)
end

local function getGrip(left, pivot)
    local along, side, up = getAxes(left.rot)

    return { bone = left.bone, pivot = pivot, rot = left.rot, along = along, side = side, up = up }
end

local grips = { move = getGrip(sling.left, noOffset), palm = getGrip(sling.left.palm, sling.left.palm.pos) }
local leftAxes = grips.move
local leftPos = vec3(dot(sling.left.pos, leftAxes.along), dot(sling.left.pos, leftAxes.side), dot(sling.left.pos, leftAxes.up))

local tuck = nil

if sling.tuck then
    local along, side, up = getAxes(sling.tuck.rot)

    tuck = { time = sling.tuck.time, pos = sling.tuck.pos, rot = sling.tuck.rot, along = along, side = side, up = up }
end

local function getPosition(frame, offset, bulk)
    local along, inward, up = getAxes(frame.rot)
    local push = math.max(0.0, bulk / 100 - math.abs(frame.pos.y))

    return frame.pos + along * offset.x + inward * (offset.y - push) + up * offset.z
end

local function readGun(guns, spot)
    local gun = type(guns) == 'table' and guns[spot]
    local side = spot == 'hand' and 'back' or spot
    local name = type(gun) == 'table' and gun.name
    local weapon = type(name) == 'string' and Config.weapons[name]

    if not weapon or weapon.side ~= side then return nil end

    local parts, key, model = {}, { name }, nil

    for bone, component in pairs(weapon.parts or {}) do
        parts[bone] = GetHashKey(component)
    end

    for _, component in ipairs(type(gun.components) == 'table' and gun.components or {}) do
        local bone = type(component) == 'string' and weapon.components and weapon.components[component]

        if bone then
            if component:find('_VARMOD_', 1, true) then
                model = GetWeaponComponentTypeModel(GetHashKey(component))
            else
                parts[bone] = GetHashKey(component)
            end

            key[#key + 1] = component
        end
    end

    return { weapon = weapon, model = model, hash = GetHashKey(name), parts = parts, key = table.concat(key, '.') }
end

local function getCarried(serverId)
    local guns = carried[serverId]
    if guns ~= nil then return guns end

    local state = Player(serverId).state
    local data = not state.slingHidden and state.sling

    guns = {}

    if data then
        for _, spot in ipairs(spots) do
            guns[spot] = readGun(data, spot)
        end
    end

    local found = next(guns) ~= nil

    if found and guns.hand and type(data.turn) == 'number' then
        guns.turn = data.turn
    end

    carried[serverId] = found and guns or false

    return carried[serverId]
end

local function isUsable(model)
    return model and model ~= 0 and IsModelInCdimage(model)
end

local function wantGun(gun)
    local model = isUsable(gun.model) and gun.model or gun.weapon.model or GetWeapontypeModel(gun.hash)
    if not isUsable(model) then return nil end

    local wanted = { models = { model }, parts = {}, deadline = GetGameTimer() + 5000 }

    for bone, component in pairs(gun.parts) do
        local part = GetWeaponComponentTypeModel(component)

        if isUsable(part) then
            wanted.models[#wanted.models + 1] = part
            wanted.parts[#wanted.parts + 1] = { bone = bone, model = part }
        end
    end

    return wanted
end

local function wantStrap(model)
    if not isUsable(model) then return nil end

    return { models = { model }, deadline = GetGameTimer() + 5000 }
end

local function isLoaded(wanted)
    local loaded = true

    for _, model in ipairs(wanted.models) do
        if not HasModelLoaded(model) then
            RequestModel(model)
            loaded = false
        end
    end

    return loaded or GetGameTimer() > wanted.deadline
end

local function attach(object, parent, bone, pos, rot)
    AttachEntityToEntity(object, parent, bone, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, false, false, false, false, 2, true)
end

local function getHold(body, slot)
    return leftPos + slot.left + (slot.carry - slot.left) * ease(body.hold)
end

local function getInHand(body, slot)
    local ped, grip, offset = body.ped, grips[body.grip], getHold(body, slot)
    local hx, hy, hz = getAxes(GetEntityBoneRotation(ped, body.left[body.grip]))
    local tx, ty, tz = getAxes(GetEntityBoneRotation(ped, body.bone))
    local pivot = grip.pivot + grip.along * offset.x + grip.side * offset.y + grip.up * offset.z
    local apart = GetPedBoneCoords(ped, grip.bone, 0.0, 0.0, 0.0) - GetPedBoneCoords(ped, sling.bone, 0.0, 0.0, 0.0)

    local function toTorso(v, from)
        local world = hx * v.x + hy * v.y + hz * v.z + from

        return vec3(dot(world, tx), dot(world, ty), dot(world, tz))
    end

    return { pos = toTorso(pivot, apart), along = toTorso(grip.along, noOffset), up = toTorso(grip.up, noOffset) }
end

local function placeTucked(body, slot)
    if body.tuck == 1.0 then
        attach(slot.gun[1], body.ped, body.bone, tuck.pos, tuck.rot)
        return
    end

    local from = body.tuckFrom or getInHand(body, slot)

    body.tuckFrom = body.reloading and from or nil

    local done = ease(body.tuck)
    local along = unit(from.along + (tuck.along - from.along) * done, tuck.along)
    local side = unit(cross(from.up + (tuck.up - from.up) * done, along), tuck.side)
    local up = cross(along, side)

    attach(
        slot.gun[1], body.ped, body.bone, from.pos + (tuck.pos - from.pos) * done,
        vec3(asin(max(-1.0, min(side.z, 1.0))) * degrees, atan(-along.z, up.z) * degrees, atan(-side.x, side.y) * degrees)
    )
end

local function place(body, slot, since)
    local object = slot.gun[1]
    if not object then return end

    local spot = slot.place

    body.nextSteady = 0

    if spot == 'right' then
        attach(object, body.ped, body.hand, slot.hand, sling.hand.rot)
    elseif spot == 'left' and body.tuck > 0.0 then
        placeTucked(body, slot)
    elseif spot == 'left' then
        local grip = grips[body.grip]

        local offset = getHold(body, slot)

        attach(object, body.ped, body.left[body.grip], grip.pivot + grip.along * offset.x + grip.side * offset.y + grip.up * offset.z, grip.rot)
    elseif since then
        local swing = body.move.clip.swing
        local along, side, up = getAxes(swing.rot)
        local from = swing.pos + along * slot.left.x + side * slot.left.y + up * slot.left.z
        local done = math.max(0.0, math.min(1.0, (body.move.time - since) / swing.time))

        done = done * done * (3.0 - 2.0 * done)
        attach(object, body.ped, body.bone, from + (slot.pos - from) * done, swing.rot + (slot.rot - swing.rot) * done)
    else
        attach(object, body.ped, body.bone, slot.pos, slot.rot)
    end
end

local function create(objects, model, parent, bone, pos, rot)
    if bone == -1 or not HasModelLoaded(model) then return nil end

    local object = CreateObject(model, 0.0, 0.0, 0.0, false, false, false)
    if object == 0 then return nil end

    objects[#objects + 1] = object
    SetEntityCollision(object, false, false)
    attach(object, parent, bone, pos, rot)

    return object
end

local function release(wanted)
    for _, model in ipairs(wanted.models) do
        SetModelAsNoLongerNeeded(model)
    end
end

local function paintStrap(slot)
    local strap = slot.strap[1]
    if not strap then return end

    SetEntityVisible(strap, slot.alpha > 0, false)

    if slot.alpha >= 255 then
        ResetEntityAlpha(strap)
    else
        SetEntityAlpha(strap, math.floor(slot.alpha), false)
    end
end

local function build(body, slot)
    local gun, strap = slot.wantedGun, slot.wantedStrap

    if gun and isLoaded(gun) then
        local old = slot.gun
        local objects = {}
        local object = create(objects, gun.models[1], body.ped, body.bone, slot.pos, slot.rot)

        for _, part in ipairs(object and gun.parts or {}) do
            create(objects, part.model, object, GetEntityBoneIndexByName(object, part.bone), noOffset, noOffset)
        end

        slot.gun, slot.wantedGun, slot.hidden = objects, nil, nil
        slot.gunKey = object and slot.gunKey or nil

        if slot.place ~= 'rest' then
            place(body, slot)
        end

        release(gun)
        deleteAll(old)
    end

    if strap and isLoaded(strap) then
        local old = slot.strap
        local objects = {}
        local object = create(objects, strap.models[1], body.ped, body.bone, noOffset, noOffset)

        slot.strap, slot.wantedStrap = objects, nil
        slot.strapModel = object and slot.strapModel or nil
        paintStrap(slot)
        release(strap)
        deleteAll(old)
    end
end

local function show(slot, hidden)
    if slot.hidden == hidden then return end

    slot.hidden = hidden

    for _, object in ipairs(slot.gun) do
        SetEntityVisible(object, not hidden, false)
    end
end

local function fade(slot, hangs)
    local target = hangs and 255 or 0
    if slot.alpha == target then return false end

    local step = GetFrameTime() * 1000 / sling.fade * 255

    slot.alpha = target == 0 and math.max(target, slot.alpha - step) or math.min(target, slot.alpha + step)
    paintStrap(slot)

    return true
end

local function getSlot(body, spot)
    if not body.slots[spot] then
        body.slots[spot] = { gun = {}, strap = {}, alpha = 0, place = 'rest' }
    end

    return body.slots[spot]
end

local function exchange(body)
    local back, hand = getSlot(body, 'back'), getSlot(body, 'hand')

    for _, key in ipairs({ 'gun', 'wantedGun', 'gunKey', 'hidden', 'place' }) do
        back[key], hand[key] = hand[key], back[key]
    end

    back.fitGun, hand.fitGun = nil, nil
end

local function fit(body, spot, gun, frame, bulk, strapped, moved)
    local slot = getSlot(body, spot)

    slot.hash = gun.hash
    slot.hand = gun.weapon.hand
    slot.left = gun.weapon.left or noOffset
    slot.carry = gun.weapon.carry or slot.left
    slot.offsetHold = nil

    if slot.gunKey ~= gun.key or (slot.gun[1] and not DoesEntityExist(slot.gun[1])) then
        slot.gunKey = gun.key
        slot.wantedGun = wantGun(gun)

        if not slot.wantedGun then
            deleteAll(slot.gun)
            slot.gun = {}
        end
    end

    local model = strapped and frame.model or nil

    if not model then
        deleteAll(slot.strap)
        slot.strap, slot.strapModel, slot.wantedStrap = {}, nil, nil
    elseif slot.strapModel ~= model or (slot.strap[1] and not DoesEntityExist(slot.strap[1])) then
        slot.strapModel = model
        slot.wantedStrap = wantStrap(model)
    end

    if slot.fitGun == gun.key and slot.frame == frame and slot.bulk == bulk and not moved then return false end

    slot.fitGun, slot.frame, slot.bulk = gun.key, frame, bulk
    slot.pos, slot.rot = getPosition(frame, gun.weapon.offset, bulk), frame.rot

    if slot.gun[1] and (moved or not slot.wantedGun) then
        place(body, slot)
    end

    if slot.strap[1] then
        attach(slot.strap[1], body.ped, body.bone, noOffset, noOffset)
    end

    return true
end

local function getDistance(ped, scan)
    local origin = scan and scan.origin

    if not origin then
        origin = GetEntityCoords(PlayerPedId())
        if scan then scan.origin = origin end
    end

    return #(GetEntityCoords(ped) - origin)
end

local function isDrawn()
    local id = Inventory.weaponEquipped

    return id ~= nil and (id == lastUsed.back or id == lastUsed.front)
end

local function track(body, held, now)
    local ped, move = body.ped, body.move

    if move then
        local clip = move.clip

        if IsEntityPlayingAnim(ped, clip.dict, clip.clip, 3) then
            local time = GetEntityAnimCurrentTime(ped, clip.dict, clip.clip) * clip.length

            if time < move.time then
                move.held = nil
            end

            move.time, move.finish = time, now + sling.hand.keep

            return move
        end

        if now < move.finish and not move.held and not (body.own and Inventory.weaponEquipped ~= lastUsed.back) then return move end

        body.move = nil
    end

    local clips = draws

    if body.slots.hand then
        if not body.turnUntil then return nil end

        clips = turns
    elseif held or not body.slots.back then
        body.wasHeld = held
        return nil
    end

    for _, clip in ipairs(clips) do
        if IsEntityPlayingAnim(ped, clip.dict, clip.clip, 3) then
            local time = GetEntityAnimCurrentTime(ped, clip.dict, clip.clip) * clip.length

            body.move = { clip = clip, time = time, finish = now + sling.hand.keep, held = body.wasHeld and time >= clip.draw }
            body.turnUntil, body.wasHeld = nil, nil

            return body.move
        end
    end

    body.wasHeld = nil

    if body.turnUntil and now >= body.turnUntil then
        body.turnUntil = nil
    end

    return nil
end

local function getPlace(body, spot, slot)
    local move = body.move
    local rest = spot == 'hand' and 'left' or 'rest'

    if body.turnUntil then
        return spot == 'back' and 'left' or 'rest'
    end

    if not move or (move.held and (spot == 'hand' or not move.clip.swing)) then return rest end

    local found = nil

    for _, step in ipairs(move.clip.places[spot] or {}) do
        if move.time >= step.at then
            found = step
        end
    end

    if not found or (found.place == 'right' and not slot.hand) then return rest end

    if found.place == 'swing' then
        return 'rest', found.at
    end

    return found.place
end

local function isHeld(slots, spot, selected, early)
    if slots[spot].hash ~= selected then return false end

    local other = (spot == 'hand' and slots.back) or (spot == 'back' and slots.hand)

    return not other or other.hash ~= selected or spot == (early and 'back' or 'hand')
end

local function isBusy(ped)
    if IsPedInAnyVehicle(ped, true) or IsEntityDead(ped) or IsPedRagdoll(ped) or IsPedGettingUp(ped) then return true end
    if IsPedSwimming(ped) or IsPedClimbing(ped) or IsPedVaulting(ped) or IsPedInCover(ped, false) then return true end
    if IsPedInMeleeCombat(ped) or IsPedInParachuteFreeFall(ped) or GetPedParachuteState(ped) > 0 then return true end
    if IsPedCuffed(ped) or IsEntityAttached(ped) then return true end

    for _, task in ipairs(sling.busy.tasks) do
        if GetIsTaskActive(ped, task) then return true end
    end

    return false
end

local function isOneHanded(weapon)
    return oneHanded[GetWeapontypeGroup(weapon) & 0xFFFFFFFF] == true
end

local function isSidearmDrawn()
    return Inventory.weaponName ~= nil and not Config.weapons[Inventory.weaponName] and isOneHanded(GetHashKey(Inventory.weaponName))
end

local function isCarried(body, selected)
    local back = body.slots.back

    if body.busy then return false end
    if body.own and Inventory.weaponEquipped and Inventory.weaponEquipped ~= handItem then return isSidearmDrawn() end

    return selected == unarmed or selected == body.slots.hand.hash or (back ~= nil and selected == back.hash) or isOneHanded(selected)
end

local function findClip(body, now)
    if now < body.look then return end

    local ped = body.ped
    local seen = body.clip and IsEntityPlayingAnim(ped, carrying.dict, body.clip, 3) and body.clip or nil

    for _, clip in ipairs(seen and {} or leftClips) do
        if clip ~= body.clip and IsEntityPlayingAnim(ped, carrying.dict, clip, 3) then
            seen = clip
            break
        end
    end

    if seen then
        body.seen = now
    end

    body.clip, body.look = seen, now - body.seen < checkInterval and 0 or now + checkInterval
end

local function isPerforming(ped)
    if GetScriptTaskStatus(ped, fullBodyAnim) < 2 then return true end

    for _, task in ipairs(sling.busy.scenes) do
        if GetIsTaskActive(ped, task) then return true end
    end

    return false
end

local function isAnimated(ped)
    for _, task in ipairs(sling.busy.animations) do
        if GetIsTaskActive(ped, task) then return true end
    end

    return IsTaskMoveNetworkActive(ped)
end

local function getPose(ped)
    if GetPedMovementClipset(ped) & 0xFFFFFFFF == sling.crouched & 0xFFFFFFFF then return poses.crouch end
    if IsPedStill(ped) then return poses.idle end
    if IsPedWalking(ped) then return poses.walk end

    return (IsPedRunning(ped) or IsPedSprinting(ped)) and poses.run or poses.idle
end

local function toPed(forward, v)
    return vec3(v.x * forward.y - v.y * forward.x, v.x * forward.x + v.y * forward.y, v.z)
end

local function toWorld(forward, v)
    return vec3(forward.x * v.y + forward.y * v.x, forward.y * v.y - forward.x * v.x, v.z)
end

local function getGap(start, line, a, part)
    local apart, other = start - part.start, part.line
    local b, c = dot(line, other), part.length
    local d, e = dot(line, apart), dot(other, apart)
    local spread = a * c - b * b
    local s = spread > 0.000001 and math.max(0.0, math.min((b * e - c * d) / spread, 1.0)) or 0.5
    local t = (b * s + e) / c

    if t < 0.0 or t > 1.0 then
        t = math.max(0.0, math.min(t, 1.0))
        s = math.max(0.0, math.min((b * t - d) / a, 1.0))
    end

    return #(apart + line * s - other * t)
end

local function getClash(space, barrel, clash, limit)
    local free, offset = sling.free, space.offset
    local side = unit(cross(space.up, barrel), noOffset)
    local up = cross(barrel, side)
    local start = space.hand + barrel * (offset.x - free.stock) + side * offset.y + up * offset.z
    local line = barrel * (free.stock + free.muzzle) + up * free.rise

    clash = clash + math.max(0.0, space.floor - start.z) + math.max(0.0, space.floor - start.z - line.z)

    local length = dot(line, line)
    local middle, reach = start + line * 0.5, math.sqrt(length) * 0.5

    for i = 1, #space.parts do
        if clash >= limit then return clash end

        local part = space.parts[i]

        if #(middle - part.middle) < reach + part.reach then
            clash = clash + math.max(0.0, part.radius - getGap(start, line, length, part))
        end
    end

    return clash
end

local space = { coords = {}, parts = {}, floor = sling.free.floor }

for i = 1, #sling.free.parts do
    space.parts[i] = {}
end

local function getSpace(body, slot, origin, x, y, z, forward)
    local ped, free, grip = body.ped, sling.free, grips.palm
    local pivot, up = grip.pivot, grip.up
    local centre = GetEntityCoords(ped)
    local hand = toPed(forward, origin + x * pivot.x + y * pivot.y + z * pivot.z - centre)
    local coords, parts = space.coords, space.parts

    up = toPed(forward, x * up.x + y * up.y + z * up.z)

    for name, bone in pairs(free.bones) do
        coords[name] = toPed(forward, GetPedBoneCoords(ped, bone, name == 'head' and free.crown or 0.0, 0.0, 0.0) - centre)
    end

    for i, part in ipairs(free.parts) do
        local start = coords[part.from]
        local line = coords[part.to] - start
        local length = math.max(dot(line, line), 0.000001)
        local near = start + line * math.max(0.0, math.min(dot(hand - start, line) / length, 1.0))

        local known = parts[i]

        known.start, known.line, known.length = start, line, length
        known.radius = math.min(part.radius, #(hand - near))
        known.middle, known.reach = start + line * 0.5, math.sqrt(length) * 0.5 + known.radius
    end

    space.hand, space.offset = hand, getHold(body, slot)
    space.up = up + (upward - up) * sling.walk.steady
end

local function getNatural(body, along)
    local hand, coords, aim = space.hand, space.coords, sling.walk.aim[body.sex]
    local spine = unit(coords.chest - coords.pelvis, upward)
    local out = hand - coords.pelvis
    local hangs = (coords.elbow - hand).z / math.max(#(coords.elbow - hand), 0.001)

    hangs = ease(math.max(0.0, math.min((hangs - sling.free.hang.from) / sling.free.hang.over, 1.0)))
    out = out - spine * dot(out, spine)
    out = out / math.max(#out, 0.1)

    local natural = along + (aim / #aim - along) * (sling.walk.steady * hangs)

    return unit(natural - out * dot(natural, out), along)
end

local function chooseAim(body, slot, origin, x, y, z, forward)
    local free, along, turned = sling.free, grips.palm.along, body.turned

    getSpace(body, slot, origin, x, y, z, forward)

    local natural = getNatural(body, toPed(forward, x * along.x + y * along.y + z * along.z))
    local lowest = getClash(space, natural, 0.0, math.huge)

    body.turned = nil

    if lowest >= free.allowed * (turned and 0.4 or 1.0) then
        lowest = lowest + (turned and free.stay or 0.0)

        for _, direction in ipairs(directions) do
            local clash = free.turn * math.acos(math.max(-1.0, math.min(dot(direction, natural), 1.0))) + (direction == turned and 0.0 or free.stay)

            if clash < lowest then
                clash = getClash(space, direction, clash, lowest)
            end

            if clash < lowest then
                lowest, body.turned = clash, direction
            end
        end
    end

    body.aim = body.turned or natural
end

local function approach(amount, wanted, passed, time)
    if amount == (wanted and 1.0 or 0.0) then return amount end

    local step = passed / (time or sling.walk.blend)

    return wanted and math.min(amount + step, 1.0) or math.max(amount - step, 0.0)
end

local function getFrameTime(now)
    if frameAt ~= now then
        frameAt, frameTime = now, GetFrameTime()
    end

    return frameTime
end

local function isZoomed(now)
    if zoomAt ~= now then
        zoomAt, zoomed = now, GetFinalRenderedCamFov() < zoomedFov
    end

    return zoomed
end

local function steady(body, now)
    local hand, back = body.slots.hand, body.slots.back
    local slot = (hand and hand.place == 'left' and hand) or (back and back.place == 'left' and back)

    if not slot or not slot.gun[1] then
        body.loose, body.hold, body.tuck = 0.0, body.rests and 1.0 or 0.0, body.reloading and 1.0 or 0.0
        return
    end

    local pace, passed = body.pace.steady, nil

    if pace > 0 then
        passed = (body.passed or 0.0) + getFrameTime(now)

        if now < body.nextSteady and not isZoomed(now) then
            body.passed = passed
            return
        end

        body.passed, body.nextSteady = 0.0, now + pace
    end

    if body.loose == 0.0 then
        body.barrel, body.turned, body.nextAim = nil, nil, 0
    end

    if body.free or body.loose ~= 0.0 or body.hold ~= (body.rests and 1.0 or 0.0) then
        passed = passed or getFrameTime(now)
        body.loose = approach(body.loose, body.free, passed)
        body.hold = approach(body.hold, body.rests, passed)
    end

    if body.tuck ~= (body.reloading and 1.0 or 0.0) then
        body.tuck = approach(body.tuck, body.reloading, passed or getFrameTime(now), tuck.time)
    end

    if body.loose == 0.0 or body.tuck > 0.0 then
        place(body, slot)
        return
    end

    local ped = body.ped

    if not body.own and not IsEntityOnScreen(ped) then return end

    local grip = grips[body.grip]
    local bone, gripAlong, gripUp, pivot = grip.bone, grip.along, grip.up, grip.pivot
    local rot, forward = GetEntityBoneRotation(ped, body.left[body.grip]), GetEntityForwardVector(ped)
    local pitch, roll, yaw = rot.x / degrees, rot.y / degrees, rot.z / degrees
    local ps, pc, rs, rc, ys, yc = sin(pitch), cos(pitch), sin(roll), cos(roll), sin(yaw), cos(yaw)
    local xz, zz = -pc * rs, pc * rc
    local ax, ay, az = gripAlong.x, gripAlong.y, gripAlong.z
    local amount = 0.0

    if body.free and now >= body.nextAim then
        local x, y, z = getAxes(rot)

        body.nextAim = now + body.pace.aim + body.serverId % 5 * 4
        chooseAim(body, slot, GetPedBoneCoords(ped, bone, 0.0, 0.0, 0.0), x, y, z, forward)
        body.barrel = body.barrel or body.aim
    end

    if body.barrel then
        local loose = ease(body.loose)
        local along = gripAlong

        body.barrel = unit(body.barrel + (body.aim - body.barrel) * (1.0 - math.exp(-passed / sling.free.smooth)), body.aim)

        local barrel = toWorld(forward, body.barrel)

        local across, ahead = barrel.x * yc + barrel.y * ys, barrel.y * yc - barrel.x * ys
        local rise = barrel.z * pc - ahead * ps
        along = unit(along + (vec3(across * rc - rise * rs, ahead * pc + barrel.z * ps, across * rs + rise * rc) - along) * loose, along)
        ax, ay, az = along.x, along.y, along.z
        amount = sling.walk.steady * loose
    end

    local keep = 1.0 - amount
    local ux, uy, uz = gripUp.x * keep + xz * amount, gripUp.y * keep + ps * amount, gripUp.z * keep + zz * amount
    local sx, sy, sz = uy * az - uz * ay, uz * ax - ux * az, ux * ay - uy * ax

    local length = sqrt(sx * sx + sy * sy + sz * sz)

    if length > 0.001 then
        sx, sy, sz = sx / length, sy / length, sz / length
    else
        sx, sy, sz = grip.side.x, grip.side.y, grip.side.z
    end

    ux, uy, uz = ay * sz - az * sy, az * sx - ax * sz, ax * sy - ay * sx

    if slot.offsetHold ~= body.hold then
        slot.offsetHold, slot.offset = body.hold, getHold(body, slot)
    end

    local offset = slot.offset
    local ox, oy, oz = offset.x, offset.y, offset.z

    AttachEntityToEntity(
        slot.gun[1], ped, body.left[body.grip],
        pivot.x + ax * ox + sx * oy + ux * oz, pivot.y + ay * ox + sy * oy + uy * oz, pivot.z + az * ox + sz * oy + uz * oz,
        asin(max(-1.0, min(sz, 1.0))) * degrees, atan(-az, uz) * degrees, atan(-sx, sy) * degrees,
        false, false, false, false, 2, true
    )
end

local function carry(body, now)
    if now < body.nextCarry then return end

    local ped, dict = body.ped, carrying.dict

    body.nextCarry = now + checkInterval

    if body.busy or body.reloading or (Inventory.weaponEquipped and not isSidearmDrawn()) or isPerforming(ped) then
        stopCarry(body)
        return
    end

    local playing = body.carry and IsEntityPlayingAnim(ped, dict, body.carry, 3)

    if not playing then
        local lowering = IsEntityPlayingAnim(ped, dict, carrying.holster.clip, 3) or IsEntityPlayingAnim(ped, dict, carrying.holster.moving.clip, 3)
        local interrupted = body.carry and now - body.carryStart < carryRetry

        body.carry = nil

        if interrupted then
            body.nextCarry = now + carryRetry
            return
        end

        if not lowering and isAnimated(ped) then return end
    end

    local clip = getPose(ped)
    if body.carry == clip then return end

    if not HasAnimDictLoaded(dict) then
        RequestAnimDict(dict)
        return
    end

    TaskPlayAnim(ped, dict, clip, 3.0, 1.0, -1, 33, 0.0, false, 2, false)
    body.carry, body.carryStart = clip, now
end

local watch, wake

local function isMoving(body)
    return body.free or body.loose > 0.0 or body.tuck ~= (body.reloading and 1.0 or 0.0) or body.hold ~= (body.rests and 1.0 or 0.0)
end

local function getPace(distance)
    for _, pace in ipairs(paces) do
        if distance < pace.within then return pace end
    end
end

local function refresh(player, serverId, scan)
    local guns = getCarried(serverId)

    if not guns then
        dropBody(serverId)
        return
    end

    local ped = GetPlayerPed(player)
    local own = player == PlayerId()
    local distance = (ped == 0 and sling.distance) or (own and 0.0) or getDistance(ped, scan)

    if distance >= sling.distance then
        dropBody(serverId)
        return
    end

    local body = bodies[serverId]

    if not body then
        body = { serverId = serverId, slots = {}, frames = 0, look = 0, seen = 0, nextBusy = 0, nextCarry = 0, nextAim = 0, nextSteady = 0, loose = 0.0, hold = 0.0, tuck = 0.0, reloading = false, turn = guns.turn, grip = 'move' }
        bodies[serverId] = body
    end

    local moved = body.ped ~= ped
    local slots = body.slots
    local sex, size, back, front, strapped = measure(ped)
    local frames = sling.frames[sex]

    if moved then
        body.ped, body.bone, body.hand = ped, GetPedBoneIndex(ped, sling.bone), GetPedBoneIndex(ped, sling.hand.bone)
        body.left = { move = GetPedBoneIndex(ped, grips.move.bone), palm = GetPedBoneIndex(ped, grips.palm.bone) }
        body.carry, body.clip = nil, nil
    end

    local near = not own and distance < sling.near
    local enteredNear = near and not body.near

    body.player, body.own, body.sex = player, own, sex
    body.near = near
    body.level = distance < sling.walk.distance
    body.pace = getPace(distance)
    body.far = body.pace.far

    local changed = moved or enteredNear
    local key = guns.hand and guns.back and guns.hand.key .. '|' .. guns.back.key or nil

    if body.key ~= key then
        body.key, body.move, body.turnUntil = key, nil, nil
    end

    if key and body.turn and guns.turn ~= body.turn then
        body.move, body.turnUntil = nil, GetGameTimer() + turnPatience
        changed = true
    end

    body.turn = guns.turn or body.turn

    if (slots.hand and guns.back and slots.hand.gunKey == guns.back.key and not (slots.back and slots.back.gunKey == guns.back.key))
        or (slots.back and guns.hand and slots.back.gunKey == guns.hand.key and not (slots.hand and slots.hand.gunKey == guns.hand.key)) then
        exchange(body)
    end

    for _, spot in ipairs(spots) do
        local gun = guns[spot]
        local side = spot == 'hand' and 'back' or spot

        if gun then
            changed = fit(body, spot, gun, frames[side][size], side == 'back' and back or front, strapped and spot == side, moved) or changed
        else
            dropSlot(body, spot)
        end
    end

    if changed then
        watch(body)
    end
end

local function check(serverId, body, now)
    local ped = body.ped
    local selected = GetSelectedPedWeapon(ped)

    if selected == 0 and GetPlayerPed(body.player) ~= ped then
        if GetPlayerServerId(body.player) == serverId then
            refresh(body.player, serverId)
        else
            dropBody(serverId)
        end

        return
    end

    local slots = body.slots
    local back, front, hand = slots.back, slots.front, slots.hand
    local carries = (back and back.hash == selected) or (front and front.hash == selected) or (hand and hand.hash == selected)
    local held = carries and GetCurrentPedWeaponEntityIndex(ped) ~= 0

    body.held = held

    if hand then
        if now >= body.nextBusy and not (held and (not body.own or Inventory.weaponEquipped)) then
            body.busy, body.nextBusy = isBusy(ped), now + body.pace.busy
        end

        local reloading = tuck ~= nil and not body.busy and hand.place == 'left' and hand.gun[1] ~= nil and isOneHanded(selected) and IsPedReloading(ped)

        if body.reloading ~= reloading then
            body.reloading, body.tuckFrom, body.nextCarry = reloading, nil, 0
        end

        if body.own then
            carry(body, now)
        end
    else
        body.reloading, body.tuck = false, 0.0
    end

    if body.turnUntil and held and hand.hash == selected and back.hash ~= selected then
        body.turnUntil = nil
    end

    local move = track(body, held, now)
    local turning = body.turnUntil ~= nil
    local swapping = move and move.clip.swing ~= nil
    local early = turning or (swapping and move.time < move.clip.draw)
    local carriedNow = false
    local busy = move ~= nil or turning

    if hand and not held then
        carriedNow = isCarried(body, selected)
    end

    if not carriedNow or busy or body.reloading or body.tuck > 0.0 then
        body.seen = now
    end

    if carriedNow and body.own and body.carry and body.clip == body.carry then
        body.seen, body.look = now, 0
    elseif carriedNow then
        findClip(body, now)
    end

    local clip = body.own and body.carry or body.clip
    local resting = carriedNow and not busy

    body.grip = resting and (not body.clip or poseClips[body.clip]) and 'palm' or 'move'
    body.rests = resting and body.grip == 'palm'
    body.free = resting and body.level and not clip and now - body.seen >= checkInterval

    for _, spot in ipairs(spots) do
        local slot = slots[spot]

        if slot then
            local drawn = held and isHeld(slots, spot, selected, early) or false

            if drawn and move and spot ~= 'front' and not early then
                move.held = true
            end

            local where, since = getPlace(body, spot, slot)

            build(body, slot)
            busy = busy or (body.own and (slot.wantedGun or slot.wantedStrap) ~= nil)

            if slot.place ~= where or since or slot.swinging or (where == 'left' and slot.grip ~= body.grip) then
                slot.place, slot.grip, slot.swinging = where, body.grip, since ~= nil
                place(body, slot, since)
            end

            local waits = where == 'left' and not carriedNow and not (swapping and spot == 'back')

            slot.hangs = where == 'rest' and not drawn
            show(slot, drawn or waits)
        end
    end

    for _, side in ipairs(sides) do
        local slot = slots[side]

        if slot then
            busy = fade(slot, slot.hangs or (side == 'back' and hand ~= nil and hand.hangs)) or busy
        end
    end

    -- Idle remote bodies use the background check interval. Once a transition
    -- is detected, keep updating it every frame until it settles.
    if held and not busy then
        body.frames = math.max(body.frames - 1, 0)
    elseif busy or (body.own and isDrawn()) then
        watch(body)
    elseif body.frames > 0 then
        body.frames = body.frames - 1
    end

    if isMoving(body) and not watchedBodies[body] then
        wake(body)
    end
end

wake = function(body)
    watchedBodies[body] = true
    if watching then return end

    watching = true

    CreateThread(function()
        while true do
            local now = GetGameTimer()
            local busy = false

            for watched in pairs(watchedBodies) do
                if watched.frames > 0 then
                    busy = true
                    check(watched.serverId, watched, now)
                end

                if watchedBodies[watched] and isMoving(watched) then
                    busy = true
                    steady(watched, now)
                elseif watched.frames == 0 then
                    watchedBodies[watched] = nil
                end
            end

            if not busy then break end
            Wait(0)
        end

        watching = false
    end)
end

watch = function(body)
    body.frames = framesAfterChange
    if not watchedBodies[body] then wake(body) end
end

local function getOrder(item, side)
    local rank = (item.id == lastUsed[side] and '0') or (item.id == previous and '1') or '2'

    return rank .. item.name .. ':' .. tostring(item.id)
end

local function getOwnBody()
    local serverId = GetPlayerServerId(PlayerId())

    return bodies[serverId], serverId
end

local function publish()
    local found, items = { back = {}, front = {} }, {}
    local guns, keys = {}, {}

    for _, item in pairs(GetWeaponItems()) do
        local weapon = Config.weapons[item.name]
        local list = weapon and found[weapon.side]

        if list then
            list[#list + 1] = item
        end
    end

    for side, list in pairs(found) do
        table.sort(list, function(a, b)
            return getOrder(a, side) < getOrder(b, side)
        end)

        items[side] = list[1]
    end

    if sling.carry and found.back[2] then
        items.hand, items.back = found.back[1], found.back[2]
    end

    for _, spot in ipairs(spots) do
        local item = items[spot]

        if item then
            guns[spot] = { name = item.name, components = GetComponents(item) }
        end

        keys[#keys + 1] = item and item.name .. ':' .. table.concat(guns[spot].components, '.') or ''
    end

    local carriedBefore = handItem ~= nil

    handItem = items.hand and items.hand.id or nil

    if handItem then
        guns.turn = turn
        keys[#keys + 1] = tostring(turn)
    end

    local key = table.concat(keys, ',')
    if key == published then return end

    published, hasGuns = key, next(guns) ~= nil
    UpdateSlingHidden()
    LocalPlayer.state:set('sling', hasGuns and guns or nil, true)

    for spot in pairs(items) do
        RequestAnimDict(Config.pullouts[spot].dict)
    end

    if handItem or carriedBefore then
        local _, serverId = getOwnBody()

        carried[serverId] = nil
        refresh(PlayerId(), serverId)
    end
end

IsSlingCarried = function (itemId)
    return handItem ~= nil and handItem == itemId
end

IsSidearmOneHanded = function ()
    local body = getOwnBody()

    return sidearm ~= nil and handItem ~= nil and body ~= nil and not body.busy and isSidearmDrawn()
end

UpdateSling = function (settle)
    local body, serverId = getOwnBody()
    if not body then return end

    local now = GetGameTimer()

    if settle then
        body.carry = nil
    end

    body.nextCarry = settle and now + settle or 0
    check(serverId, body, now)

    if bodies[serverId] == body then
        watch(body)
    end
end

CancelSlingWeapon = function ()
    if not undo then return end

    lastUsed.back, previous, undo = undo.last, undo.previous, nil
    publish()
end

SetSlingWeapon = function (itemName, itemId, heldId)
    local weapon = Config.weapons[itemName]
    local side = weapon and weapon.side
    local action = nil

    undo = nil

    if not side then
        UpdateSling()
        return nil
    end

    if side == 'back' and handItem then
        action = 'hand'

        if handItem ~= itemId then
            action = heldId == handItem and 'switch' or 'swap'
            undo = { last = lastUsed.back, previous = previous }
            previous = handItem

            if not IsPedInAnyVehicle(PlayerPedId(), false) then
                turn = turn + 1
            end
        end
    end

    lastUsed[side] = itemId
    publish()

    local body = getOwnBody()

    if body then
        body.nextCarry = GetGameTimer() + checkInterval
        watch(body)
    end

    return action and handItem == itemId and action or nil
end

MoveSling = function (getMoved)
    lastUsed.back, lastUsed.front = getMoved(lastUsed.back), getMoved(lastUsed.front)
    previous, handItem = getMoved(previous), getMoved(handItem)

    if undo then
        undo.last, undo.previous = getMoved(undo.last), getMoved(undo.previous)
    end

    publish()
end

ClearSling = function ()
    for serverId in pairs(bodies) do
        dropBody(serverId)
    end

    LocalPlayer.state:set('sling', nil, true)
end

for _, name in ipairs({ 'sling', 'slingHidden' }) do
    AddStateBagChangeHandler(name, nil, function(bagName)
        local serverId = tonumber(bagName:match('^player:(%d+)$'))
        if not serverId then return end

        Wait(0)
        carried[serverId] = nil

        local player = GetPlayerFromServerId(serverId)

        if player ~= -1 then
            refresh(player, serverId)
        else
            dropBody(serverId)
        end
    end)
end

local function getChecks(body)
    if not body.own then return 1 end
    if Inventory.weaponEquipped then return body.held and checksWhileDrawn or 1 end

    return body.slots.hand and 1 or checksPerNap
end

local function rest(checks)
    local step = hasGuns and checksWhileDrawn or checks

    while checks > 0 do
        Wait(min(step, checks) * checkInterval)
        checks = checks - step

        local now = GetGameTimer()

        if hasGuns and now >= nextHidden then
            nextHidden = now + hiddenInterval
            UpdateSlingHidden()
        end
    end
end

CreateThread(function()
    local scan = 0

    while true do
        local players = GetActivePlayers()
        local active = {}

        local step = 1

        scan = scan + 1

        while step <= checksPerScan do
            local batch = {}

            for i = step, #players, checksPerScan do
                local serverId = GetPlayerServerId(players[i])

                if serverId > 0 then
                    active[serverId] = true

                    if (scan + serverId) % scansPerReread == 0 then
                        carried[serverId] = nil
                    end

                    refresh(players[i], serverId, batch)
                end
            end

            local now = GetGameTimer()
            local left = checksPerScan - step + 1
            local checks = step >= #players and left or 1

            for serverId, body in pairs(bodies) do
                if body.frames == 0 and now >= (body.nextCheck or 0) and (not body.far or (step + serverId) % 2 == 0) then
                    check(serverId, body, now)

                    if body.own then
                        body.nextCheck = now + getChecks(body) * checkInterval - checkInterval / 2
                    end
                end

                checks = min(checks, getChecks(body))
            end

            rest(checks)
            step = step + checks
        end

        for serverId in pairs(carried) do
            if not active[serverId] and GetPlayerFromServerId(serverId) == -1 then
                carried[serverId] = nil
                dropBody(serverId)
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then return end

    for serverId in pairs(bodies) do
        dropBody(serverId)
    end
end)
