-- vanta-busjob server. Hands out buses and runs the route. Clients only ask: the server spawns the bus, knows
-- which stop is next, checks the bus it spawned for you is at that stop (in order, not impossibly fast, not too
-- often) and pays each stop from config.

Core = exports['vanta-core']:GetCoreObject()
AddEventHandler('Vanta:Server:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

local buses = {}    -- [src] = { veh, plate, deposit = { kind, amount } }
local routes = {}   -- [src] = { stop = index of the next stop, at = ms of the last stop, from = coords of the last stop }
local paid = {}     -- [src] = { ms, ... } paid stops (for the per-hour limit)
local lastAction = {}

local function now() return GetGameTimer() end
local function notify(src, text, kind) Core.Functions.Notify(src, text, kind) end
local function started(res) return GetResourceState(res) == 'started' end

local function distance(a, b)
    if not a or not b then return math.huge end
    return #(vector3(a.x, a.y, a.z) - vector3(b.x, b.y, b.z))
end

local function coordsOf(src)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and GetEntityCoords(ped) or nil
end

local function onDuty(src)
    local Player = Core.Functions.GetPlayer(src)
    local job = Player and Player.PlayerData.job
    return job and job.name == Config.Job and job.onduty == true and Player or nil
end

local function rateLimit(src, kind, seconds)
    local t = lastAction[src] or {}
    if t[kind] and now() - t[kind] < seconds * 1000 then return false end
    t[kind] = now()
    lastAction[src] = t
    return true
end

--- The player's bus if it exists (and, with mustDrive, they're in its driver's seat).
local function ownBus(src, mustDrive)
    local bus = buses[src]
    if not bus or not DoesEntityExist(bus.veh) then return nil end
    if mustDrive then
        local ped = GetPlayerPed(src)
        if GetVehiclePedIsIn(ped, false) ~= bus.veh or GetPedInVehicleSeat(bus.veh, -1) ~= ped then return nil end
    end
    return bus.veh
end

local function paidThisHour(src)
    local kept = {}
    for _, t in ipairs(paid[src] or {}) do
        if now() - t < 3600000 then kept[#kept + 1] = t end
    end
    paid[src] = kept
    return #kept
end

-- ── Buses ──────────────────────────────────────────────────────────────────

local function takeDeposit(Player)
    local amount = Config.Deposit or 0
    if amount <= 0 then return { kind = 'cash', amount = 0 } end
    for _, kind in ipairs({ 'cash', 'bank' }) do
        if Player.Functions.RemoveMoney(kind, amount, 'bus-deposit') then return { kind = kind, amount = amount } end
    end
end

local function removeBus(src, refund)
    local bus = buses[src]
    if not bus then return end
    buses[src], routes[src] = nil, nil
    if DoesEntityExist(bus.veh) then DeleteEntity(bus.veh) end
    if started('vanta-vehiclekeys') then pcall(function() exports['vanta-vehiclekeys']:RemoveKeys(src, bus.plate) end) end
    local Player = refund and Core.Functions.GetPlayer(src)
    if Player and bus.deposit and bus.deposit.amount > 0 then
        Player.Functions.AddMoney(bus.deposit.kind, bus.deposit.amount, 'bus-deposit-back')
        notify(src, Lang:t('success.deposit_back', { value = bus.deposit.amount }), 'success')
    end
end

--- Spawns a bus at the depot and starts the route. Returns { net, stop } or nil.
Core.Functions.CreateCallback('vanta-busjob:server:TakeBus', function(source, cb, index)
    local src = source
    local Player = onDuty(src)
    if not Player then notify(src, Lang:t('error.not_on_duty'), 'error') return cb(nil) end
    if not rateLimit(src, 'bus', 5) then return cb(nil) end
    if distance(coordsOf(src), Config.Location) > Config.DepotDistance then notify(src, Lang:t('error.too_far'), 'error') return cb(nil) end
    local choice = Config.Vehicles[tonumber(index) or 0]
    if not choice then return cb(nil) end
    if ownBus(src) then notify(src, Lang:t('error.one_bus_active'), 'error') return cb(nil) end
    buses[src] = nil -- the old one is gone; its deposit is lost
    local deposit = takeDeposit(Player)
    if not deposit then notify(src, Lang:t('error.no_deposit', { value = Config.Deposit }), 'error') return cb(nil) end

    local veh = Core.Functions.SpawnVehicle(src, choice.model, Config.Location, true)
    if not veh or not DoesEntityExist(veh) then
        if deposit.amount > 0 then Player.Functions.AddMoney(deposit.kind, deposit.amount, 'bus-deposit-back') end
        return cb(nil)
    end
    local plate = Lang:t('info.bus_plate'):sub(1, 4) .. math.random(1000, 9999)
    SetVehicleNumberPlateText(veh, plate)
    buses[src] = { veh = veh, plate = plate, deposit = deposit }
    routes[src] = { stop = 1, at = now(), from = Config.Location }
    -- keys come from the server (vanta-vehiclekeys refuses keys a client asks for on its own)
    if started('vanta-vehiclekeys') then pcall(function() exports['vanta-vehiclekeys']:GiveKeys(src, plate) end) end
    if deposit.amount > 0 then notify(src, Lang:t('success.deposit_paid', { value = deposit.amount }), 'success') end
    cb({ net = NetworkGetNetworkIdFromEntity(veh), stop = 1 })
end)

RegisterNetEvent('vanta-busjob:server:ReturnBus', function()
    local src = source
    local veh = ownBus(src)
    if not veh then return notify(src, Lang:t('error.not_in_bus'), 'error') end
    if distance(coordsOf(src), Config.Location) > Config.DepotDistance * 2 or distance(GetEntityCoords(veh), Config.Location) > Config.DepotDistance * 2 then
        return notify(src, Lang:t('error.too_far'), 'error')
    end
    removeBus(src, true)
    notify(src, Lang:t('success.bus_returned'), 'success')
end)

-- ── Route ──────────────────────────────────────────────────────────────────

--- The bus reached the next stop. Returns { pay, next } or nil.
Core.Functions.CreateCallback('vanta-busjob:server:ArriveStop', function(source, cb)
    local src = source
    local route = routes[src]
    local Player = onDuty(src)
    if not route or not Player then return cb(nil) end
    local veh = ownBus(src, true)
    if not veh then notify(src, Lang:t('error.not_in_bus'), 'error') return cb(nil) end
    local stop = Config.Stops[route.stop]
    if distance(GetEntityCoords(veh), stop) > Config.StopDistance then notify(src, Lang:t('error.wrong_stop'), 'error') return cb(nil) end
    local elapsed = now() - route.at
    if elapsed < Config.MinStopSeconds * 1000 or elapsed < distance(route.from, stop) / Config.MaxAverageSpeed * 1000 then
        notify(src, Lang:t('error.too_fast'), 'error')
        return cb(nil)
    end
    if paidThisHour(src) >= Config.MaxStopsPerHour then notify(src, Lang:t('error.too_many'), 'error') return cb(nil) end

    local pay = math.random(Config.Pay.Min, Config.Pay.Max)
    if math.random(1, 100) <= Config.Pay.BonusChance then pay = pay + math.random(Config.Pay.BonusMin, Config.Pay.BonusMax) end
    Player.Functions.AddMoney('cash', pay, 'bus-job')
    paid[src] = paid[src] or {}
    table.insert(paid[src], now())
    route.from, route.at = stop, now()
    route.stop = route.stop % #Config.Stops + 1
    cb({ pay = pay, next = route.stop })
end)

-- ── Cleanup ────────────────────────────────────────────────────────────────

AddEventHandler('playerDropped', function()
    local src = source
    removeBus(src, false)
    paid[src], lastAction[src] = nil, nil
end)

AddEventHandler('Vanta:Server:OnPlayerUnload', function(src) removeBus(src, false) end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for src in pairs(buses) do removeBus(src, false) end
end)
