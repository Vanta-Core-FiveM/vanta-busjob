local Translations = {
    error = {
        not_in_bus = 'You need to be driving your bus',
        one_bus_active = 'You can only have one bus out at a time',
        not_on_duty = 'You need to be an on-duty bus driver',
        too_far = 'You are too far away',
        too_fast = 'That was impossibly fast',
        too_many = 'There are no more paid stops for you this hour',
        wrong_stop = 'This is not the next stop on your route',
        no_deposit = '$%{value} deposit required',
    },
    success = {
        dropped_off = 'Stop served: $%{value}',
        deposit_paid = '$%{value} deposit paid',
        deposit_back = 'Your $%{value} deposit was returned',
        bus_returned = 'Bus returned',
    },
    info = {
        bus = 'Standard Bus',
        goto_busstop = 'Go to the next bus stop (marked on your GPS)',
        busstop_text = '[E] Bus stop',
        bus_plate = 'BUS', -- Can be 3 or 4 characters long (uses random 4 digits)
        bus_depot = 'Bus Depot',
        bus_stop_work = '[E] Return the bus',
        bus_job_vehicles = '[E] Job vehicles',
    },
    menu = {
        bus_header = 'Bus Vehicles',
        deposit = '$%{value} deposit',
    },
}

Lang = Lang or Locale:new({
    phrases = Translations,
    warnOnMissing = true
})
