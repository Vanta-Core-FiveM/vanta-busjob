-- The bus job: take a bus at the depot and drive the route. The server knows which stop is next, checks you're
-- there in your bus and pays; this side draws the route, the stop prompt and the passengers.

local PlayerJob = {}
local onDuty = false
local depotBlip = nil

local function isDriver() return PlayerJob and PlayerJob.name == Config.Job end

local function updateBlip()
    if isDriver() and not depotBlip then
        depotBlip = Util.MapBlip(Config.Location, 513, 49, Lang:t('info.bus_depot'))
    elseif not isDriver() and depotBlip then
        Util.RemoveBlip(depotBlip)
        depotBlip = nil
    end
end

local function setJob(job)
    PlayerJob = job or {}
    onDuty = PlayerJob.onduty == true
    updateBlip()
end

RegisterNetEvent('Vanta:Client:OnPlayerLoaded', function() SetTimeout(1000, function() setJob((Core.Functions.GetPlayerData() or {}).job) end) end)
RegisterNetEvent('Vanta:Client:OnJobUpdate', setJob)
RegisterNetEvent('Vanta:Client:SetDuty', function(duty) onDuty = duty == true end)
RegisterNetEvent('Vanta:Client:OnPlayerUpdated', function(key, val)
    if key == 'job' then setJob(val) elseif key == 'all' and val then setJob(val.job) end
end)
AddEventHandler('onClientResourceStart', function(resource)
    if resource == GetCurrentResourceName() and LocalPlayer.state.isLoggedIn then setJob((Core.Functions.GetPlayerData() or {}).job) end
end)

local function inBus()
    local ped = PlayerPedId()
    local veh = GetVehiclePedIsIn(ped, false)
    if veh == 0 or GetPedInVehicleSeat(veh, -1) ~= ped then return nil end
    local model = GetEntityModel(veh)
    for _, v in ipairs(Config.Vehicles) do
        if model == joaat(v.model) then return veh end
    end
end

-- ── Route ──────────────────────────────────────────────────────────────────

local route = nil -- { stop, blip, waiting = ped at the stop, riding = ped on the bus }

local function deletePed(ped, later)
    if not ped or not DoesEntityExist(ped) then return end
    if later then
        SetEntityAsNoLongerNeeded(ped)
        SetTimeout(60000, function() if DoesEntityExist(ped) then DeleteEntity(ped) end end)
    else
        DeleteEntity(ped)
    end
end

local function randomSkin()
    local group = Config.NpcSkins[math.random(1, #Config.NpcSkins)]
    return group[math.random(1, #group)]
end

local function endRoute()
    if not route then return end
    Util.RemoveBlip(route.blip)
    deletePed(route.waiting)
    deletePed(route.riding)
    route = nil
    exports['vanta-core']:HideText()
end

--- Shows the next stop with someone waiting at it.
local function setStop(index)
    Util.RemoveBlip(route.blip)
    route.stop = index
    local s = Config.Stops[index]
    route.blip = Util.RouteBlip(s)
    local model = Util.LoadModel(randomSkin())
    if model then
        route.waiting = CreatePed(3, model, s.x, s.y, s.z - 0.98, s.w, false, true)
        PlaceObjectOnGroundProperly(route.waiting)
        FreezeEntityPosition(route.waiting, true)
        SetBlockingOfNonTemporaryEvents(route.waiting, true)
        SetModelAsNoLongerNeeded(model)
    end
    Util.Notify(Lang:t('info.goto_busstop'), 'primary')
end

local function arrive(veh)
    local result = Core.Functions.TriggerCallback('vanta-busjob:server:ArriveStop')
    if not result or not route then return end
    -- the last passenger gets off, the one waiting gets on
    if route.riding and DoesEntityExist(route.riding) then
        TaskLeaveVehicle(route.riding, veh, 0)
        deletePed(route.riding, true)
    end
    route.riding = nil
    if route.waiting and DoesEntityExist(route.waiting) then
        local seat = -1
        for i = GetVehicleMaxNumberOfPassengers(veh) - 1, 0, -1 do
            if IsVehicleSeatFree(veh, i) then seat = i break end
        end
        FreezeEntityPosition(route.waiting, false)
        if seat >= 0 then TaskEnterVehicle(route.waiting, veh, -1, seat, 1.0, 1, 0) end
        route.riding = route.waiting
    end
    route.waiting = nil
    Util.Notify(Lang:t('success.dropped_off', { value = result.pay }), 'success')
    setStop(result.next)
end

local function routeLoop()
    local shown = false
    while route do
        local s = Config.Stops[route.stop]
        local dist = #(GetEntityCoords(PlayerPedId()) - vector3(s.x, s.y, s.z))
        if dist < 40.0 then
            local veh = inBus()
            local near = veh ~= nil and dist < Config.StopDistance - 2.0
            if near ~= shown then
                shown = near
                if near then exports['vanta-core']:DrawText(Lang:t('info.busstop_text'), 'left') else exports['vanta-core']:HideText() end
            end
            if near and IsControlJustPressed(0, 38) then
                exports['vanta-core']:HideText()
                shown = false
                arrive(veh)
            end
            Wait(0)
        else
            if shown then exports['vanta-core']:HideText() shown = false end
            Wait(500)
        end
    end
end

local function startRoute(stop)
    endRoute()
    route = {}
    setStop(stop)
    CreateThread(routeLoop)
end

-- ── Depot ──────────────────────────────────────────────────────────────────

local function openGarage()
    if not isDriver() or not onDuty then return Util.Notify(Lang:t('error.not_on_duty'), 'error') end
    local items = {}
    for _, v in ipairs(Config.Vehicles) do items[#items + 1] = { label = v.label, sub = Lang:t('menu.deposit', { value = Config.Deposit }) } end
    Util.OpenMenu(Lang:t('menu.bus_header'), items, function(index)
        local result = Core.Functions.TriggerCallback('vanta-busjob:server:TakeBus', index)
        if not result then return end
        Util.SetupVehicle(result.net)
        startRoute(result.stop)
    end)
end

local function depotAction()
    if inBus() then
        TriggerServerEvent('vanta-busjob:server:ReturnBus')
        endRoute()
    else
        openGarage()
    end
end

-- Old name (the route now starts when you take a bus)
RegisterNetEvent('qb-busjob:client:DoBusNpc', function()
    if not route then Util.Notify(Lang:t('error.not_in_bus'), 'error') end
end)

local prompt = nil

CreateThread(function()
    while true do
        if prompt then
            if IsControlJustPressed(0, 38) then CreateThread(prompt) end
            Wait(0)
        else
            Wait(250)
        end
    end
end)

CreateThread(function()
    local c = Config.Location
    -- the depot works from the driver's seat too (to return the bus), so it's always an [E] prompt;
    -- the text follows whether you're in a bus (you're warped into a new one right here)
    local inside = false
    Zones.AddBox(c, 10.0, 10.0, { heading = c.w, minZ = c.z - 3, maxZ = c.z + 4 }, function()
        if not isDriver() then return end
        inside = true
        prompt = depotAction
        CreateThread(function()
            local shown
            while inside do
                local bus = inBus() ~= nil
                if bus ~= shown then
                    shown = bus
                    exports['vanta-core']:DrawText(Lang:t(bus and 'info.bus_stop_work' or 'info.bus_job_vehicles'), 'left')
                end
                Wait(500)
            end
        end)
    end, function()
        inside = false
        prompt = nil
        exports['vanta-core']:HideText()
    end)

    if Config.UseTarget then
        while GetResourceState('vanta-target') ~= 'started' do Wait(100) end
        exports['vanta-target']:AddBoxZone('vanta_bus_depot', vector3(c.x, c.y, c.z), 3.0, 3.0, { name = 'vanta_bus_depot', heading = c.w, minZ = c.z - 2, maxZ = c.z + 2 }, {
            options = { { icon = 'fas fa-bus', label = Lang:t('menu.bus_header'), action = openGarage, canInteract = function() return isDriver() and onDuty end } },
            distance = 3.0,
        })
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    endRoute()
    if Config.UseTarget and GetResourceState('vanta-target') == 'started' then exports['vanta-target']:RemoveZone('vanta_bus_depot') end
end)
