-- Tests for vanta-busjob's server, run with stock Lua 5.4 against fake natives and a fake Vanta Core.
-- Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function loadFile(path)
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    assert(load(src, '@' .. path, 't', _G))()
end

-- ── natives ──
local V = {}
V.__index = function(v, k) if k == 'xyz' then return vector3(v.x, v.y, v.z) end end
V.__sub = function(a, b) return vector3(a.x - b.x, a.y - b.y, a.z - b.z) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function vector4(x, y, z, w) return setmetatable({ x = x, y = y, z = z, w = w }, V) end
function joaat(s) local h = 0 for i = 1, #s do h = (h * 31 + s:lower():byte(i)) % 4294967296 end return h end
local now = 0
function GetGameTimer() return now end
function CreateThread() end
function Wait() end
function GetConvar(_, d) return d end
function GetCurrentResourceName() return 'vanta-busjob' end
local rolls = {}
math.random = function(a, b)
    local r = table.remove(rolls, 1)
    if a and b then return r or a end -- ranges: the lowest unless told otherwise
    return r or 0.0
end

local ents, nextEnt = {}, 500
function DoesEntityExist(e) return ents[e] ~= nil end
function DeleteEntity(e) ents[e] = nil end
function GetEntityCoords(e) return ents[e] and ents[e].coords end
function GetAllVehicles() local l = {} for id, e in pairs(ents) do if e.type == 2 then l[#l + 1] = id end end return l end
function SetVehicleNumberPlateText(e, p) ents[e].plate = p end
function NetworkGetNetworkIdFromEntity(e) return e end
function GetVehicleBodyHealth(e) return ents[e].health end
function GetPedInVehicleSeat(e, seat) return ents[e].seats[seat] or 0 end
function GetVehiclePedIsIn(ped) for id, e in pairs(ents) do if e.type == 2 then for _, p in pairs(e.seats) do if p == ped then return id end end end end return 0 end

local online = {}
function GetPlayers() local l = {} for id in pairs(online) do l[#l + 1] = tostring(id) end return l end
function GetPlayerPed(id) id = tonumber(id) return online[id] and (1000 + id) or 0 end

local sent = {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
local net, localH = {}, {}
function RegisterNetEvent(name, fn) net[name] = fn end
function AddEventHandler(name, fn) localH[name] = localH[name] or {} table.insert(localH[name], fn) end
local resources = { ['vanta-vehiclekeys'] = 'started', ['vanta-banking'] = 'started', ['vanta-inventory'] = 'started' }
function GetResourceState(name) return resources[name] or 'missing' end

-- ── fake core, keys, bank, inventory ──
local players, callbacks, notes = {}, {}, {}
local keys, invoices, society, given = {}, {}, {}, {}
local Core = {
    Functions = {}, Commands = {},
    Shared = { Items = setmetatable({}, { __index = function(_, k) return { name = k } end }) },
}
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.GetPlayerByCitizenId(cid) for _, p in pairs(players) do if p.PlayerData.citizenid == cid then return p end end end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end
function Core.Functions.SpawnVehicle(src, model, spot, warp)
    nextEnt = nextEnt + 1
    ents[nextEnt] = { type = 2, model = model, coords = vector3(spot.x, spot.y, spot.z), seats = {}, health = 1000 }
    if warp then ents[nextEnt].seats[-1] = GetPlayerPed(src) end
    return nextEnt
end
local banking = {
    CreateInvoice = function(_, opts) invoices[#invoices + 1] = opts return #invoices end,
    AddMoney = function(_, account, amount) society[account] = (society[account] or 0) + amount return true end,
}
local vehiclekeys = {
    GiveKeys = function(_, src, plate) keys[src] = keys[src] or {} keys[src][plate] = true end,
    RemoveKeys = function(_, src, plate) if keys[src] then keys[src][plate] = nil end end,
}
local inventory = { AddItem = function(_, src, item) given[#given + 1] = { src = src, item = item } return true end }
exports = setmetatable({}, {
    __call = function() end,
    __index = function(_, name)
        if name == 'vanta-core' then return { GetCoreObject = function() return Core end } end
        if name == 'vanta-banking' then return banking end
        if name == 'vanta-vehiclekeys' then return vehiclekeys end
        if name == 'vanta-inventory' then return inventory end
    end,
})

local function join(id, pos, job, duty)
    online[id] = true
    local p = { PlayerData = { source = id, citizenid = 'C' .. id, job = { name = job or 'unemployed', onduty = duty ~= false }, money = { cash = 500, bank = 1000 } }, Functions = {} }
    function p.Functions.AddMoney(kind, n) p.PlayerData.money[kind] = p.PlayerData.money[kind] + n return true end
    function p.Functions.RemoveMoney(kind, n)
        if p.PlayerData.money[kind] < n then return false end
        p.PlayerData.money[kind] = p.PlayerData.money[kind] - n
        return true
    end
    players[id] = p
    ents[1000 + id] = { type = 1, coords = pos }
    return p
end
local function cb(src, name, ...)
    local result
    callbacks[name](src, function(r) result = r end, ...)
    return result
end
local function from(src, name, ...) _G.source = src net[name](...) _G.source = nil end
local function fire(name, src, ...) for _, fn in ipairs(localH[name] or {}) do _G.source = src fn(...) end _G.source = nil end
local function lastNote(id) for i = #notes, 1, -1 do if notes[i].id == id then return notes[i] end end end
local function lastSent(name, target) for i = #sent, 1, -1 do if sent[i].name == name and sent[i].target == target then return sent[i] end end end
local function v3(c) return vector3(c.x, c.y, c.z) end
local function place(e, pos) ents[e].coords = v3(pos) end
local function walk(id, pos) ents[1000 + id].coords = v3(pos) end

--- Drives a vehicle in a straight line in `steps` server samples, `ms` apart.
local function drive(veh, to, steps, ms)
    local a = ents[veh].coords
    for i = 1, steps do
        now = now + ms
        ents[veh].coords = vector3(a.x + (to.x - a.x) * i / steps, a.y + (to.y - a.y) * i / steps, a.z + (to.z - a.z) * i / steps)
        -- (no server tick)
    end
end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('server/main.lua')

local DEPOT = v3(Config.Location)
local A = join(1, DEPOT, 'bus')
join(2, DEPOT)
join(3, DEPOT, 'bus', false)

-- ── the old hole ──
check('there is no client event that pays (qb-busjob:server:NpcPay paid anyone near any stop every 10 s)', net['qb-busjob:server:NpcPay'] == nil)

-- ── taking a bus ──
check('off duty: no bus', cb(3, 'vanta-busjob:server:TakeBus', 1) == nil)
check('not a bus driver: no bus', cb(2, 'vanta-busjob:server:TakeBus', 1) == nil)
walk(1, vector3(0, 0, 0))
check('away from the depot: no bus', cb(1, 'vanta-busjob:server:TakeBus', 1) == nil)
walk(1, DEPOT)
now = now + 10000
check('a model the config doesn\'t list: no bus', cb(1, 'vanta-busjob:server:TakeBus', 4) == nil)
now = now + 10000
local r = cb(1, 'vanta-busjob:server:TakeBus', 1)
local bus = r and r.net
check('a bus spawned by the server, with the route starting at stop 1', bus and ents[bus].model == 'bus' and r.stop == 1)
check('with a BUS plate and keys from the server', ents[bus].plate == 'BUS1000' and keys[1].BUS1000)
check('the deposit is taken', A.PlayerData.money.cash == 500 - Config.Deposit)
-- ── stops ──
local S = Config.Stops
local cash = A.PlayerData.money.cash
check('nobody else can serve your route', cb(2, 'vanta-busjob:server:ArriveStop') == nil)
place(bus, S[1])
check('teleporting to the stop is refused (too fast)', cb(1, 'vanta-busjob:server:ArriveStop') == nil and lastNote(1).text == Lang:t('error.too_fast'))
place(bus, DEPOT)
now = now + 10000
check('one bus at a time', cb(1, 'vanta-busjob:server:TakeBus', 1) == nil)
drive(bus, S[2], 30, 2000)
check('the stops must be served in order', cb(1, 'vanta-busjob:server:ArriveStop') == nil and lastNote(1).text == Lang:t('error.wrong_stop'))
drive(bus, vector3(S[1].x + 30, S[1].y, S[1].z), 30, 2000)
check('stopping short of the stop is refused', cb(1, 'vanta-busjob:server:ArriveStop') == nil)
drive(bus, S[1], 1, 2000)
local seat = ents[bus].seats[-1]
ents[bus].seats[-1] = nil
check('you must be driving the bus', cb(1, 'vanta-busjob:server:ArriveStop') == nil)
ents[bus].seats[-1] = seat
local other = Core.Functions.SpawnVehicle(1, 'bus', S[1], false)
ents[bus].seats[-1] = nil
ents[other].seats[-1] = seat
check('another bus (not the one the server gave you) doesn\'t count', cb(1, 'vanta-busjob:server:ArriveStop') == nil)
ents[other] = nil
ents[bus].seats[-1] = seat
rolls = { 15, 100 }
local stop = cb(1, 'vanta-busjob:server:ArriveStop')
check('the right stop in your bus pays from config', stop and stop.pay == 15 and A.PlayerData.money.cash == cash + 15)
check('and gives the next stop', stop.next == 2)
check('the same stop twice pays nothing', cb(1, 'vanta-busjob:server:ArriveStop') == nil and A.PlayerData.money.cash == cash + 15)
now = now + 5000
drive(bus, S[2], 1, 1000)
check('a short hop needs at least MinStopSeconds and a believable speed', cb(1, 'vanta-busjob:server:ArriveStop') == nil)
now = now + 120000
rolls = { 20, 1, 10 }
local s2 = cb(1, 'vanta-busjob:server:ArriveStop')
check('the server rolls the bonus fare', s2 and s2.pay == 30)

-- the route loops
for i = 3, #S do
    drive(bus, S[i], 40, 3000)
    cb(1, 'vanta-busjob:server:ArriveStop')
end
drive(bus, S[1], 40, 3000)
local loop = cb(1, 'vanta-busjob:server:ArriveStop')
check('after the last stop the route starts again', loop and loop.next == 2)

-- ── per-hour limit ──
local served = 2 + (#S - 2) + 1
local i = 2
while served < Config.MaxStopsPerHour do
    drive(bus, S[i], 10, 2000)
    if cb(1, 'vanta-busjob:server:ArriveStop') then served = served + 1 end
    i = i % #S + 1
end
drive(bus, S[i], 10, 2000)
check('paid stops per hour are limited', cb(1, 'vanta-busjob:server:ArriveStop') == nil and lastNote(1).text == Lang:t('error.too_many'))
now = now + 3600000
check('and open up again an hour later', cb(1, 'vanta-busjob:server:ArriveStop') ~= nil)

-- ── returning the bus ──
from(1, 'vanta-busjob:server:ReturnBus')
check('a bus far from the depot can\'t be returned', ents[bus] ~= nil)
place(bus, DEPOT)
walk(1, DEPOT)
local before = A.PlayerData.money.cash
from(1, 'vanta-busjob:server:ReturnBus')
check('returning it removes it (on the server) and gives the deposit back', ents[bus] == nil and A.PlayerData.money.cash == before + Config.Deposit)
check('and takes the keys back', not keys[1].BUS1000)
check('no route without a bus', cb(1, 'vanta-busjob:server:ArriveStop') == nil)
from(1, 'vanta-busjob:server:ReturnBus')
check('returning twice gives nothing more', A.PlayerData.money.cash == before + Config.Deposit)

-- ── leaving ──
now = now + 10000
local r2 = cb(1, 'vanta-busjob:server:TakeBus', 1)
fire('playerDropped', 1)
check('leaving the server removes the bus', r2 and ents[r2.net] == nil)

-- ── every text key exists ──
for _, file in ipairs({ 'server/main.lua', 'client/main.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a')
    f:close()
    for key in src:gmatch("Lang:t%('([%w_%.]+)'") do check('English has ' .. key, Lang:t(key) ~= key) end
    for key in src:gmatch("'(info%.[%w_]+)'") do check('English has ' .. key, Lang:t(key) ~= key) end
end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
