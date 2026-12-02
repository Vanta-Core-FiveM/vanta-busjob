# vanta-busjob

The bus job for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core). Forked from qb-busjob.

- **Buses:** on duty, take a bus at the depot (`E`, or target). The server spawns it, gives you the keys and takes
  a small deposit (`Config.Deposit`), which you get back when you bring it back to the depot and press `E`.
- **Route:** taking a bus starts the route. The next stop is marked on your GPS with a passenger waiting; pull
  up and press `E`. You're paid for each stop, the last passenger gets off, the waiting one gets on and the next
  stop is marked. The route loops (`Config.Stops`).

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core) with a `bus` job (it ships with one)
- [vanta-vehiclekeys](https://github.com/Vanta-Core-FiveM/vanta-vehiclekeys), for the bus's keys
- Optional: [vanta-target](https://github.com/Vanta-Core-FiveM/vanta-target) (an extra target point at the depot;
  `setr UseTarget false` to leave it out), a fuel resource (LegacyFuel, cdn-fuel, ps-fuel or qb-fuel)

## Installation

Put this folder in your `resources` directory and add, after `vanta-core`:

```cfg
ensure vanta-busjob
```

It also answers to the `qb-busjob` name. Settings are in `config.lua`.

## Security

Clients only ask. The server:

- checks the job and duty, and that you're driving **the bus it spawned for you**;
- keeps the route itself: only the next stop counts, and the bus must be at it (`Config.StopDistance`);
- refuses a stop reached faster than the straight-line distance at `Config.MaxAverageSpeed` (teleports), or
  sooner than `Config.MinStopSeconds` after the last one;
- pays each stop from `Config.Pay`, rolled on the server, at most `Config.MaxStopsPerHour` per hour.

### Changes from qb-busjob

- **Anyone could print money:** `qb-busjob:server:NpcPay` paid every 10 seconds to any client with the bus job
  standing within 20 m of any stop. There was no route, no bus and no duty check, so a cheater (or anyone parked
  at a stop with a macro) could fire it in a loop for thousands an hour. It's gone: the server runs the route.
- **Any vehicle:** buses came from `QBCore:Server:SpawnVehicle` with the model the client named, and the plate was
  set on the client. Buses are now spawned by the server from `Config.Vehicles` at the depot.
- **Keys** were claimed with the old client event `vehiclekeys:client:SetOwner`; they're now given by the server.
- Returning the bus deleted whatever vehicle you were in, on the client.
- Bug: "one bus at a time" never worked (`BusData.Active` was never set to true).
- Replaced: PolyZone (lib/zones.lua) and qb-menu (the Vanta UI page). No external scripts or CDNs.

## Testing

```sh
lua tools/test_server.lua
```

Runs the server code against fake natives (58 checks: the old pay event is gone, taking and returning buses and
the deposit, stops in order, distance and timing, teleports, other buses, the bonus roll, the route looping, the
per-hour limit, cleanup when you leave and every text key).

## Credits

Based on qb-busjob by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.

## License

GPL-3.0, like qb-busjob (see LICENSE).
