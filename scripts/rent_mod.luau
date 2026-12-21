-- rent_mod.luau  (Rent Mod v0.3)  -- GTA VI story mode, VISE
--
-- v0.3 (Dec 16): the game's own shops and businesses are for sale. 511 of them, with their names, kinds and places
-- read from the game's map pins on Mike's PC (pin list test 1, rent-pins.txt): the name is the text label at +0x0C8
-- of each pin record, the kind at +0x100. Banks, races, missions, gang spots and the like are left out.
-- Price and rent depend on the kind and the area: each shop takes its area from its own name ("Xero Gas - Capri")
-- or from the nearest shop that names one; areas are Prime (x2), City (x1.4), Town (x0.9) or Countryside (x0.6),
-- and a shop over 1.5 km from any named area counts as Countryside. Rent a game day = price / 25.
-- Game shops get no for-sale pin (the game already shows its own); once yours, our blue pin marks them.
-- Buying (Mike, Dec 16: no prompt popping up whenever you walk into a shop): only in the Properties phone app,
-- and only within 25 m (across the ground) of the property. The app lists what's for sale there; Up / Down picks
-- one, Enter or X buys it (press twice). The game's walk-up prompt is no longer used.
-- v0.2 (Dec 16): pins now also show on the pause map (v0.1's styles had only our own filter row, and the pins
-- never showed on Mike's pause map); Ctrl+F8 in the editor scans 120 m around you for buildings you can go into
-- and marks each one for sale (Shop or Business by size); Ctrl+Backspace twice takes back what the last scan added.
-- Tested on Mike's PC in v0.1 (Dec 16): buying at the prompt, pins in the world and on the radar, the phone tile
-- and card, rent paid at midnight ($2,000 for one house).
--
-- Buy buildings and collect rent.
--   * Property editor: Shift+F8 opens / closes it. In the editor, F8 marks a property where you stand (stand at the
--     building's front door), or, at one you already marked, changes its type (House, Apartments, Shop, Business).
--     Backspace twice within 4 s removes the one you are at (not Delete: the disc golf mod deletes a hole with it).
--     Ctrl+F8 scans for buildings you can go into and marks them for sale; Ctrl+Backspace twice takes that back.
--   * Marked properties show on the map and radar: green house = for sale, blue house = yours.
--   * Buy in the Properties phone app, standing within 25 m of the property; press Enter / X twice.
--     Money comes from the bank only (Mike, Dec 14: app/mod purchases never use cash).
--   * Every new game day (midnight) the rent of everything you own goes into your bank.
--   * "Properties" tile on the phone: what you own, rent a day, what's for sale.
--
-- Where things are kept:
--   * The marked spots (and their types) are in Vodka\scripts\.data\rent_mod.json (vise.storage), so they are the
--     same in every playthrough.
--   * What you own and the last rent day are in your story save (vise.gameui.save_get / save_set, name "Rent Mod"),
--     so loading an older save gives back what you owned then. A copy is in rent_mod.json ("own_backup"), used only
--     when the story save can't be read.
--
-- Proven on Mike's PC by rent test 1 (Dec 16): VISE::_ADD_CASH adds to the bank (bucket 0x545AA73A), the story
-- save keeps a "Rent Mod" blob across a restart, GET_CLOCK_DAY_OF_MONTH ->i32 reads the day (11), a game minute is
-- 5000 ms (a game day = about 2 real hours).
-- Not tried on his PC yet: map pins in our own colours and filter row (vise.gameui.map.row_add / style_add,
-- docs/ui/map.md), the game's prompt with our words (PLAYER::_REGISTER_STANDALONE_INTERACTION and friends, as
-- VISE's scripts/lib/prompt_helpers.luau does it, MIT, copied in below), the phone tile (vise.gameui.phone.app_add,
-- docs/ui/phone.md), the card drawn over the phone at the spot the disc golf mod lined up on his screen.
-- Every log line starts with "Rent:".

---------------------------------------------------------------- settings

local BANK = 0x545AA73A          -- PATHSET_PLAYER_CURRENCY_BANK (luau-cookbook.md "Money")
local SAVE_NAME = "Rent Mod"     -- name of our data in the story save
local START_DELAY = 15           -- seconds after the script starts before anything happens
local EDIT_NEAR = 15             -- metres: the editor works on a property this close
local PROMPT_NEAR = 30           -- metres: the buy prompt is made when a property for sale is this close
local INFO_NEAR = 12             -- metres: "this one is yours" line
local CONFIRM_SECONDS = 6        -- second press of the buy prompt must come within this
local BUY_NEAR = 25              -- metres across the ground: the phone app sells a property only this close
local GAME_ID_BASE = 10000       -- game shop n has id GAME_ID_BASE + n (kept in the story save when owned)

-- Price and rent a game day. Payback is 25 game days (about 50 real hours). First guesses: change freely.
local TYPES = {
    { name = "House", price = 50000, rent = 2000 },
    { name = "Apartments", price = 120000, rent = 5000 },
    { name = "Shop", price = 200000, rent = 8000 },
    { name = "Business", price = 400000, rent = 16000 },
}


-- The game's shops and businesses: name, kind, area, x, y, z, price, rent a game day.
-- From Mike's rent-pins.txt (Dec 16). Keep this list in this order: a shop's id is its place in it, and the story
-- save keeps owned shops by id. New shops go at the end.
local SHOPS = {
    { "Volcano Coffee Co. - Capri", "Restaurant", "Capri", -6959.8, 467.8, 7.4, 180000, 7200 },
    { "Callus - Capri", "Shoe Store", "Capri", -6938.0, 326.8, 12.5, 135000, 5400 },
    { "Hair By Clair", "Barbershop", "Capri", -6936.1, 178.6, 14.3, 135000, 5400 },
    { "Ferruccio Tucci - Capri", "Formal Clothes Store", "Capri", -6935.1, 368.0, 10.7, 270000, 10800 },
    { "Nola - Capri", "Formal Clothes Store", "Capri", -6891.8, 273.3, 14.6, 270000, 10800 },
    { "VIVI'S Vegan Deli & Bakery", "Restaurant", "Capri", -6883.5, 180.5, 14.4, 180000, 7200 },
    { "LTD Gas - Capri", "Gas Station", "Capri", -6860.2, 543.3, 4.0, 270000, 10800 },
    { "LTD Food Mart - Capri", "Convenience Store", "Capri", -6849.0, 542.2, 3.0, 135000, 5400 },
    { "Jewelry Store - Capri", "Jewelry Store", "Capri", -6848.7, 227.7, 15.4, 360000, 14400 },
    { "Brewtiful Coffee Co. - Capri", "Restaurant", "Capri", -6806.7, 197.9, 12.6, 180000, 7200 },
    { "Mezzasega Espresso - Capri", "Restaurant", "Capri", -6794.7, 376.8, 10.1, 180000, 7200 },
    { "Woodhatch", "Gun Store", "Capri", -6763.8, -103.7, 8.2, 270000, 10800 },
    { "Gellhorn Outfitters", "Gun Store", "Port Gellhorn", -6746.1, 4040.3, 4.1, 270000, 10800 },
    { "Chang Thai & Sushi", "Restaurant", "Capri", -6701.5, -120.2, 8.0, 180000, 7200 },
    { "Capri Classic", "Muscle Mod Shop", "Capri", -6622.4, -127.7, 8.7, 360000, 14400 },
    { "Pay 'n' Spray - Port Gellhorn", "Pay 'n' Spray", "Port Gellhorn", -6582.1, 3905.5, 8.5, 360000, 14400 },
    { "Oyster Point Gas Stop", "Gas Station", "Port Gellhorn", -6547.9, 3122.2, 4.9, 270000, 10800 },
    { "Sarena's Bargain Store", "Convenience Store", "Port Gellhorn", -6538.5, 3603.2, 4.8, 135000, 5400 },
    { "Xero Food Mart - Capri", "Convenience Store", "Capri", -6534.1, -189.0, 9.7, 135000, 5400 },
    { "Xero Gas - Capri", "Gas Station", "Capri", -6529.5, -199.0, 9.9, 270000, 10800 },
    { "Pawn Shop - Port Gellhorn", "Pawn Shop", "Port Gellhorn", -6436.5, 3059.5, 11.5, 180000, 7200 },
    { "Pay 'n' Spray - Southwind", "Pay 'n' Spray", "Southwind", -6427.5, -6280.6, 3.5, 360000, 14400 },
    { "Barrage Gun Supply", "Gun Store", "Southwind", -6420.9, -6345.5, 3.0, 270000, 10800 },
    { "Loans", "Payday Loans Store", "Port Gellhorn", -6412.4, 3913.3, 21.4, 180000, 7200 },
    { "Dirt Merchants", "Dirt Bike Mod Shop", "Port Gellhorn", -6406.5, 2787.9, 11.0, 360000, 14400 },
    { "Freedom Tattoo", "Tattoo Parlor", "Port Gellhorn", -6396.4, 3627.5, 8.9, 135000, 5400 },
    { "Xero Gas - Southwind", "Gas Station", "Southwind", -6393.9, -6403.4, 3.9, 270000, 10800 },
    { "Xero Food Mart - Southwind", "Convenience Store", "Southwind", -6383.3, -6400.2, 2.9, 135000, 5400 },
    { "Pawn Shop - Port Gellhorn", "Pawn Shop", "Port Gellhorn", -6375.0, 3844.6, 20.5, 180000, 7200 },
    { "Uncle Jack's Liquor - Port Gellhorn", "Liquor Store", "Port Gellhorn", -6362.9, 3860.8, 17.8, 135000, 5400 },
    { "Game Horde", "Electronics Store", "Port Gellhorn", -6362.9, 3878.6, 17.9, 180000, 7200 },
    { "WHS - Port Gellhorn", "Shoe Store", "Port Gellhorn", -6362.9, 3890.2, 17.9, 135000, 5400 },
    { "Delights Cabaret", "Club", "Port Gellhorn", -6361.5, 3588.9, 8.0, 540000, 21600 },
    { "247 - Port Gellhorn", "Convenience Store", "Port Gellhorn", -6357.2, 3531.6, 7.1, 135000, 5400 },
    { "Bargain World", "Thrift Clothes Store", "Port Gellhorn", -6355.8, 2777.3, 13.1, 135000, 5400 },
    { "Arrow Gas - Port Gellhorn", "Gas Station", "Port Gellhorn", -6343.1, 3517.2, 7.9, 270000, 10800 },
    { "Pawn & Gun - Port Gellhorn", "Gun Store", "Port Gellhorn", -6341.5, 3365.3, 6.1, 270000, 10800 },
    { "Eager Beaver Express", "Convenience Store", "Port Gellhorn", -6333.3, 2750.4, 12.7, 135000, 5400 },
    { "Eager Beaver Gas", "Gas Station", "Port Gellhorn", -6331.1, 2774.9, 13.2, 270000, 10800 },
    { "Dale's Shopwell", "Convenience Store", "Port Gellhorn", -6326.0, 3305.5, 5.6, 135000, 5400 },
    { "Asian Fusion", "Restaurant", "Port Gellhorn", -6325.1, 3294.9, 5.7, 180000, 7200 },
    { "Pearl House Hair Salon", "Barbershop", "Port Gellhorn", -6324.2, 3284.6, 5.7, 135000, 5400 },
    { "Wasteland Off-Road", "Off-Road Mod Shop", "Port Gellhorn", -6305.4, 4225.6, 24.6, 360000, 14400 },
    { "Pay 'n' Spray - Grassrivers", "Pay 'n' Spray", "Grassrivers", -6303.1, -666.2, 8.5, 240000, 9600 },
    { "Lost Mines Souvenirs", "Souvenir Clothes Store", "Grassrivers", -6252.1, -692.6, 8.1, 90000, 3600 },
    { "Xero Gas - Grassrivers", "Gas Station", "Grassrivers", -6229.5, -761.2, 8.5, 180000, 7200 },
    { "Xero Food Mart - Grassrivers", "Convenience Store", "Grassrivers", -6228.5, -780.0, 8.1, 90000, 3600 },
    { "Hank's Waffles", "Takeout", "Port Gellhorn", -6186.0, 4518.2, 15.1, 110000, 4400 },
    { "Rodgers Ranch & Shooting Range", "Gun Range", "Port Gellhorn", -5922.0, 4551.7, 9.7, 270000, 10800 },
    { "Richardson Hunting Supplies", "Gun Store", "Grassrivers", -5564.1, -1443.6, 40.7, 180000, 7200 },
    { "Gator Shack", "Restaurant", "Grassrivers", -5555.3, -1448.1, 40.5, 120000, 4800 },
    { "Xero Gas - South Kelly County", "Gas Station", "South Kelly County", -5319.5, 1114.4, 58.3, 270000, 10800 },
    { "Xero Food Mart - South Kelly County", "Convenience Store", "South Kelly County", -5308.3, 1096.5, 57.8, 135000, 5400 },
    { "Alpha Gas - Gellhorn", "Gas Station", "Gellhorn", -5294.7, 3565.4, 65.9, 270000, 10800 },
    { "Alpha Convenience Store - Gellhorn", "Convenience Store", "Gellhorn", -5281.3, 3580.4, 65.5, 135000, 5400 },
    { "Taco Bomb - Gellhorn", "Takeout", "Gellhorn", -5249.6, 3516.4, 65.5, 110000, 4400 },
    { "Jim's Mini Mart", "Convenience Store", "Watson Bay", -5139.1, -3183.8, 3.7, 135000, 5400 },
    { "Nate's Bar", "Bar", "Watson Bay", -4989.0, -3596.2, 3.7, 180000, 7200 },
    { "Pay 'n' Spray - Watson Bay", "Pay 'n' Spray", "Watson Bay", -4980.0, -3442.7, 3.9, 360000, 14400 },
    { "Lori Scott Hair & Beauty", "Barbershop", "Watson Bay", -4952.9, -3355.3, 4.0, 135000, 5400 },
    { "Poppers Convenience Store", "Convenience Store", "Watson Bay", -4925.6, -3425.0, 3.4, 135000, 5400 },
    { "Pawn Shop - Watson Bay", "Pawn Shop", "Watson Bay", -4874.1, -3420.8, 11.5, 180000, 7200 },
    { "Carla's Pantry", "Restaurant", "Watson Bay", -4871.5, -3430.5, 7.4, 180000, 7200 },
    { "Randy's Big Gas Mart", "Convenience Store", "Watson Bay", -4846.3, -3380.9, 3.5, 135000, 5400 },
    { "Guns Aplenty!", "Gun Store", "Watson Bay", -4833.9, -3371.4, 3.4, 270000, 10800 },
    { "Globe Oil Gas - Watson Bay", "Gas Station", "Watson Bay", -4827.4, -3392.6, 3.4, 270000, 10800 },
    { "247 Gas - West Vice-Dale County", "Gas Station", "West Vice-Dale County", -4486.1, 241.5, 10.5, 270000, 10800 },
    { "247 - West Vice-Dale County", "Convenience Store", "West Vice-Dale County", -4484.5, 229.2, 10.7, 135000, 5400 },
    { "Marbles - West Vice-Dale County", "Takeout", "West Vice-Dale County", -4418.5, 246.9, 11.3, 110000, 4400 },
    { "Black Bear Cafe", "Restaurant", "Emerald Springs", -4101.7, 2802.3, 9.7, 180000, 7200 },
    { "Xero Food Mart - Grassrivers", "Convenience Store", "Grassrivers", -4098.7, -2370.6, 27.0, 90000, 3600 },
    { "Xero Gas - Grassrivers", "Gas Station", "Grassrivers", -4085.0, -2374.8, 27.7, 180000, 7200 },
    { "Thrillbilly Mud Club Rentals", "Car Rental", "Ambrosia", -3988.2, 4844.4, 21.2, 270000, 10800 },
    { "King Gator Adventure Golf", "Mini Golf", "Buckskin Swamp", -3880.6, 705.8, 5.1, 360000, 14400 },
    { "Adventure Golf Desk Deli", "Restaurant", "Buckskin Swamp", -3877.4, 705.3, 5.7, 120000, 4800 },
    { "Tucker's Citrus Farms", "Convenience Store", "Emerald Springs", -3757.2, 2945.8, 30.3, 135000, 5400 },
    { "Xero Gas - Buckskin Swamp", "Gas Station", "Buckskin Swamp", -3634.8, 750.0, 5.1, 180000, 7200 },
    { "Xero Food Mart - Buckskin Swamp", "Convenience Store", "Buckskin Swamp", -3627.4, 737.1, 4.4, 90000, 3600 },
    { "Xero Food Mart - Buckskin Swamp", "Convenience Store", "Buckskin Swamp", -3559.9, 831.3, 3.9, 90000, 3600 },
    { "Xero Gas - Buckskin Swamp", "Gas Station", "Buckskin Swamp", -3558.3, 818.6, 5.0, 180000, 7200 },
    { "247 - Emerald Springs", "Convenience Store", "Emerald Springs", -3371.4, 2815.5, 12.8, 135000, 5400 },
    { "247 Gas - Emerald Springs", "Gas Station", "Emerald Springs", -3358.7, 2797.6, 13.6, 270000, 10800 },
    { "La Medusa", "Bar", "Key Lento", -3311.7, -6593.4, 4.1, 180000, 7200 },
    { "Biff's Gun Supply", "Gun Store", "Ambrosia", -3298.3, 4247.3, 32.0, 270000, 10800 },
    { "Leonida Truck Stop", "Convenience Store", "Hamlet", -3275.2, -2962.2, 9.2, 135000, 5400 },
    { "Vortex & Percy's General Store", "Gas Station", "Ambrosia", -3266.9, 4252.0, 30.9, 270000, 10800 },
    { "Xero Gas - Hamlet", "Gas Station", "Hamlet", -3254.9, -2954.4, 9.8, 270000, 10800 },
    { "Ambrosia Liquors", "Liquor Store", "Ambrosia", -3224.0, 4260.0, 28.7, 135000, 5400 },
    { "Barnacle Beauties", "Barbershop", "Key Lento", -3205.1, -6681.6, 3.5, 135000, 5400 },
    { "Lola's Cantina", "Restaurant", "Ambrosia", -3198.3, 4273.4, 28.7, 180000, 7200 },
    { "Jewelry Store - Key Lento", "Jewelry Store", "Key Lento", -3174.5, -6666.0, 4.9, 270000, 10800 },
    { "Leroy's", "Souvenir Clothes Store", "Key Lento", -3170.4, -6656.0, 3.4, 135000, 5400 },
    { "Rusty Willis Jr. Hunting Supplies", "Gun Store", "Millport", -3158.1, 6956.8, 140.0, 180000, 7200 },
    { "Redshaw's General Store", "Convenience Store", "Millport", -3157.2, 6972.5, 140.1, 90000, 3600 },
    { "Redshaw's Gasoline", "Gas Station", "Millport", -3145.2, 6981.0, 140.6, 180000, 7200 },
    { "One Stop Liquor - Key Lento", "Liquor Store", "Key Lento", -3094.8, -6520.0, 4.7, 135000, 5400 },
    { "Coastal Auto Care", "Vintage Mod Shop", "Key Lento", -3089.2, -6606.4, 4.0, 360000, 14400 },
    { "Marbles - Ambrosia", "Takeout", "Ambrosia", -3086.7, 4316.3, 25.4, 110000, 4400 },
    { "Pay 'n' Spray - Hamlet", "Pay 'n' Spray", "Hamlet", -2962.3, -3442.2, 9.9, 360000, 14400 },
    { "The Wonder Whale", "Souvenir Clothes Store", "Key Lento", -2937.9, -6406.2, 4.7, 135000, 5400 },
    { "Zotico's", "Bar", "Balsero", -2843.7, 840.5, 4.3, 280000, 11200 },
    { "Aletha's Panaderia Y Cafeteria", "Restaurant", "Balsero", -2839.2, 763.3, 4.4, 280000, 11200 },
    { "Jewelry Store - Balsero", "Jewelry Store", "Balsero", -2820.4, 719.5, 5.1, 420000, 16800 },
    { "Jackson's Tire Co.", "Gas Station", "Ambrosia", -2818.0, 4487.0, 24.8, 270000, 10800 },
    { "Globe Oil Food Center - Hamlet", "Convenience Store", "Hamlet", -2817.8, -3421.8, 4.9, 135000, 5400 },
    { "Shrimp & Save", "Restaurant", "Key Lento", -2812.4, -6320.6, 4.7, 180000, 7200 },
    { "Bellissima Hair Salon", "Barbershop", "Balsero", -2810.4, 753.7, 3.7, 210000, 8400 },
    { "Globe Oil Gas - Hamlet", "Gas Station", "Hamlet", -2807.0, -3423.4, 5.6, 270000, 10800 },
    { "Leonida Key Lento Mini Mart", "Convenience Store", "Key Lento", -2798.7, -6295.1, 5.7, 135000, 5400 },
    { "Cane Grocery", "Convenience Store", "Ambrosia", -2796.1, 4372.0, 23.5, 135000, 5400 },
    { "Cuban Food Counter", "Restaurant", "Balsero", -2792.1, 730.6, 4.7, 280000, 11200 },
    { "Jewelry Store - Balsero", "Jewelry Store", "Balsero", -2784.2, 759.1, 5.8, 420000, 16800 },
    { "Jewelry Store - Ambrosia", "Pawn Shop", "Ambrosia", -2781.3, 4566.2, 25.1, 180000, 7200 },
    { "Captain Starlings Barber Shop", "Barbershop", "Ambrosia", -2775.7, 4334.5, 23.5, 135000, 5400 },
    { "Righto Cash & Carry", "Convenience Store", "Hamlet", -2758.8, -3347.8, 4.7, 135000, 5400 },
    { "RON Stop'N'Snack - Balsero", "Convenience Store", "Balsero", -2755.8, 917.2, 4.5, 210000, 8400 },
    { "RON Gas - Balsero", "Gas Station", "Balsero", -2746.1, 917.3, 5.0, 420000, 16800 },
    { "Blood Sugar Tattoo", "Tattoo Parlor", "Ambrosia", -2743.9, 4363.4, 23.8, 135000, 5400 },
    { "The Sweetie Pie Cafe", "Restaurant", "Ambrosia", -2735.4, 4389.3, 23.9, 180000, 7200 },
    { "Pay 'n' Spray - Ambrosia", "Pay 'n' Spray", "Ambrosia", -2704.5, 4012.1, 25.1, 360000, 14400 },
    { "Nifty Threads Island Wear", "Thrift Clothes Store", "Key Lento", -2675.1, -6113.7, 4.9, 135000, 5400 },
    { "Xero Gas - Ambrosia", "Gas Station", "Ambrosia", -2671.6, 4151.4, 25.2, 270000, 10800 },
    { "Grassrivers Cafe & Deli", "Restaurant", "Key Lento", -2667.2, -4724.9, 3.0, 180000, 7200 },
    { "Xero Food Mart - Ambrosia", "Convenience Store", "Ambrosia", -2661.6, 4155.6, 24.1, 135000, 5400 },
    { "Hamlet Thrift", "Thrift Clothes Store", "Hamlet", -2605.2, -3592.1, 9.5, 135000, 5400 },
    { "Skeeter's", "Bar", "Hamlet", -2601.8, -3889.0, 3.0, 180000, 7200 },
    { "Zekes Gadgets", "Electronics Store", "Hamlet", -2592.5, -3168.4, 9.5, 180000, 7200 },
    { "Mariana's Caféteria", "Restaurant", "Hamlet", -2592.3, -3178.8, 9.3, 180000, 7200 },
    { "LTD Gas - Hamlet", "Gas Station", "Hamlet", -2584.1, -3037.6, 11.7, 270000, 10800 },
    { "Ramon's Groceries", "Convenience Store", "Hamlet", -2583.8, -3293.1, 9.8, 135000, 5400 },
    { "LTD Food Mart - Hamlet", "Convenience Store", "Hamlet", -2583.8, -3047.1, 11.6, 135000, 5400 },
    { "Kurt's Barber Shop", "Barbershop", "Hamlet", -2577.4, -3552.1, 9.5, 135000, 5400 },
    { "Hamlet Traders", "Gun Store", "Hamlet", -2573.4, -3047.6, 11.3, 270000, 10800 },
    { "Black Eagle", "Gun Store", "Balsero", -2567.9, 1373.6, 9.3, 420000, 16800 },
    { "Maximo Grill", "Bar", "Hamlet", -2559.4, -3367.5, 9.4, 180000, 7200 },
    { "Layin' Ink", "Tattoo Parlor", "Hamlet", -2555.5, -3448.0, 9.7, 135000, 5400 },
    { "Loans", "Payday Loans Store", "Hamlet", -2543.8, -3642.2, 11.7, 180000, 7200 },
    { "Valentín's Cuban Cuisine", "Restaurant", "Hamlet", -2543.4, -3449.1, 9.8, 180000, 7200 },
    { "Pawn Shop - Hamlet", "Pawn Shop", "Hamlet", -2541.4, -3623.8, 11.7, 180000, 7200 },
    { "The Cheeky Mutineer", "Bar", "Key Lento", -2530.1, -5715.6, 3.5, 180000, 7200 },
    { "Pay 'n' Spray - Key Lento", "Pay 'n' Spray", "Key Lento", -2484.5, -6042.4, 5.9, 360000, 14400 },
    { "Three Sheets Liquor", "Liquor Store", "Key Lento", -2479.2, -5968.0, 4.5, 135000, 5400 },
    { "Tiki Touchdown", "Bar", "Key Lento", -2471.9, -5650.6, 3.0, 180000, 7200 },
    { "Anakala Sam's", "Bar", "Ambrosia", -2453.5, 4218.2, 24.0, 180000, 7200 },
    { "Flip Flop House", "Shoe Store", "Key Lento", -2425.3, -5887.2, 3.4, 135000, 5400 },
    { "Griffin Shooting Range", "Gun Range", "Balsero", -2396.7, 1395.9, 12.5, 420000, 16800 },
    { "Billie's Key Lento Gift Shop", "Souvenir Clothes Store", "Key Lento", -2387.6, -5858.5, 4.1, 135000, 5400 },
    { "Pollo Diablo - Hamlet", "Takeout", "Hamlet", -2353.9, -3256.8, 10.9, 110000, 4400 },
    { "Arrow Gas - Hamlet", "Gas Station", "Hamlet", -2348.3, -3481.9, 10.1, 270000, 10800 },
    { "Chacey's - Salton", "Takeout", "Salton", -2318.3, 168.9, 3.6, 170000, 6800 },
    { "Big Shots", "Gun Store", "Hamlet", -2315.4, -3403.4, 9.5, 270000, 10800 },
    { "Lowballers Customs", "Lowrider Mod Shop", "Salton", -2248.0, 296.7, 5.0, 560000, 22400 },
    { "The Rusty Anchor - Key Lento", "Bar", "Key Lento", -2246.5, -5273.8, 4.2, 540000, 21600 },
    { "247 - Hamlet", "Convenience Store", "Hamlet", -2232.3, -3185.7, 10.2, 135000, 5400 },
    { "Loans", "Payday Loans Store", "Hamlet", -2228.8, -3261.6, 13.0, 180000, 7200 },
    { "Key Lento Kahuna", "Souvenir Clothes Store", "Key Lento", -2173.8, -5766.8, 5.1, 135000, 5400 },
    { "Chuck's Tackle & Shot", "Gun Store", "Key Lento", -2138.3, -5535.2, 5.3, 270000, 10800 },
    { "The Inked Mermaid", "Tattoo Parlor", "Key Lento", -2116.0, -5481.1, 5.4, 135000, 5400 },
    { "RON Stop'N'Snack - Balsero", "Convenience Store", "Balsero", -2068.2, 1145.4, 6.9, 210000, 8400 },
    { "Two Wheel Fury Motorsports", "Sports Bike Mod Shop", "Southside", -2062.4, -2107.2, 6.0, 560000, 22400 },
    { "RON Gas - Balsero", "Gas Station", "Balsero", -2058.8, 1133.7, 8.0, 420000, 16800 },
    { "RON Car Wash - Balsero", "Car Wash", "Balsero", -2034.5, 1146.5, 7.5, 280000, 11200 },
    { "The Thirsty Wolf", "Bar", "Ambrosia", -2022.7, 3900.1, 26.3, 180000, 7200 },
    { "Tactical Outlet Guns", "Gun Store", "Belville", -2015.8, 2811.2, 23.5, 420000, 16800 },
    { "247 Gas - Key Lento", "Gas Station", "Key Lento", -2015.0, -5346.8, 6.1, 270000, 10800 },
    { "Marbles - Key Lento", "Takeout", "Key Lento", -2005.0, -5333.0, 6.4, 110000, 4400 },
    { "247 - Key Lento", "Convenience Store", "Key Lento", -2003.6, -5353.0, 6.5, 135000, 5400 },
    { "RON Gas - Salton", "Gas Station", "Salton", -1997.7, 175.5, 5.1, 420000, 16800 },
    { "RON Car Wash - Salton", "Car Wash", "Salton", -1986.8, 196.8, 4.4, 280000, 11200 },
    { "Discount Liquors", "Liquor Store", "Southside", -1984.3, -2157.7, 5.1, 210000, 8400 },
    { "Reggie's Family Soul Food", "Restaurant", "Southside", -1977.6, -2001.5, 5.5, 280000, 11200 },
    { "RON Stop'N'Snack - Salton", "Convenience Store", "Salton", -1977.5, 177.5, 3.8, 210000, 8400 },
    { "Delgado & Sons", "Convenience Store", "Balsero", -1832.3, 379.4, 3.5, 210000, 8400 },
    { "Pay 'n' Spray - Balsero", "Pay 'n' Spray", "Balsero", -1828.3, 358.4, 4.0, 560000, 22400 },
    { "247 Gas - Belville", "Gas Station", "Belville", -1825.8, 2707.3, 20.5, 420000, 16800 },
    { "247 - Belville", "Convenience Store", "Belville", -1798.1, 2702.0, 19.0, 210000, 8400 },
    { "Phil's Ammu-Nation", "Gun Store", "Southside", -1789.3, -2473.2, 5.7, 420000, 16800 },
    { "Park N Glow", "Car Wash", "Salton", -1778.9, -84.7, 4.3, 280000, 11200 },
    { "Chacey's - Southside", "Takeout", "Southside", -1768.3, -2494.2, 5.1, 170000, 6800 },
    { "Pawn Shop - Southside", "Pawn Shop", "Southside", -1764.1, -2217.3, 8.5, 280000, 11200 },
    { "Slinger - Southside", "Clothes Store", "Southside", -1757.4, -2421.9, 10.5, 280000, 11200 },
    { "Podium Sports - Southside", "Shoe Store", "Southside", -1736.4, -2416.2, 10.6, 210000, 8400 },
    { "Jackson Firearms", "Gun Store", "Balsero", -1712.3, 420.1, 4.8, 420000, 16800 },
    { "RON Stop'N'Snack - Southside", "Convenience Store", "Southside", -1709.6, -1772.5, 6.9, 210000, 8400 },
    { "RON Gas - Southside", "Gas Station", "Southside", -1702.7, -1756.5, 8.2, 420000, 16800 },
    { "Xero Car Wash - Southside", "Car Wash", "Southside", -1697.5, -2164.3, 6.9, 280000, 11200 },
    { "Xero Gas - Southside", "Gas Station", "Southside", -1678.5, -2191.1, 6.1, 420000, 16800 },
    { "Xero Food Mart - Southside", "Convenience Store", "Southside", -1670.7, -2184.2, 5.6, 210000, 8400 },
    { "Pawn Shop - Southside", "Pawn Shop", "Southside", -1660.3, -2077.7, 7.9, 280000, 11200 },
    { "Loans", "Payday Loans Store", "Southside", -1658.3, -2041.7, 6.6, 280000, 11200 },
    { "Peewees - Southside", "Takeout", "Southside", -1649.4, -2362.0, 5.1, 170000, 6800 },
    { "Pollo Diablo - VCIA", "Takeout", "VCIA", -1620.1, -483.1, 3.2, 170000, 6800 },
    { "Vice Auto Customs", "Tuner Mod Shop", "Balsero", -1610.9, 385.4, 4.1, 560000, 22400 },
    { "Arrow Gas - VCIA", "Gas Station", "VCIA", -1595.5, -667.4, 3.9, 420000, 16800 },
    { "Pay 'n' Spray - Salton", "Pay 'n' Spray", "Salton", -1572.0, -1631.7, 4.5, 560000, 22400 },
    { "Xero Food Mart - Salton", "Convenience Store", "Salton", -1570.6, -89.3, 3.6, 210000, 8400 },
    { "Xero Gas - Salton", "Gas Station", "Salton", -1559.2, -61.9, 5.0, 420000, 16800 },
    { "Pawn Shop - VCIA", "Pawn Shop", "VCIA", -1450.0, -584.6, 6.0, 280000, 11200 },
    { "Xero Gas - Belville", "Gas Station", "Belville", -1426.9, 2496.7, 15.9, 420000, 16800 },
    { "247 - Millport", "Convenience Store", "Millport", -1426.6, 6360.0, 41.3, 210000, 8400 },
    { "Xero Food Mart - Belville", "Convenience Store", "Belville", -1423.8, 2517.7, 14.9, 210000, 8400 },
    { "247 Gas - Millport", "Gas Station", "Millport", -1403.1, 6347.5, 43.0, 420000, 16800 },
    { "Peewees - Belville", "Takeout", "Belville", -1388.3, 2872.6, 11.4, 170000, 6800 },
    { "Pollo Diablo - Millport", "Takeout", "Millport", -1388.1, 6437.8, 39.7, 170000, 6800 },
    { "Bump & Grind Coffee", "Restaurant", "Rockridge", -1378.4, 799.3, 4.9, 280000, 11200 },
    { "Hyper Ink", "Tattoo Parlor", "Rockridge", -1368.8, 403.6, 2.6, 210000, 8400 },
    { "Vice City Firearms", "Gun Store", "Salton", -1359.3, -598.4, 4.2, 420000, 16800 },
    { "Peewees - Rockridge", "Takeout", "Rockridge", -1339.4, 538.6, 3.0, 170000, 6800 },
    { "Health, Self & Happiness", "Restaurant", "Belville", -1320.5, 2896.5, 11.8, 280000, 11200 },
    { "Empowered Electronics", "Electronics Store", "Belville", -1311.4, 2896.5, 11.5, 280000, 11200 },
    { "Nola - Peacock Bay", "Formal Clothes Store", "Peacock Bay", -1306.7, -1635.4, 8.3, 420000, 16800 },
    { "Xero Gas - Rockridge", "Gas Station", "Rockridge", -1306.0, 995.9, 5.6, 420000, 16800 },
    { "Salon Belle", "Barbershop", "Rockridge", -1305.6, 814.1, 6.8, 210000, 8400 },
    { "Liquor Store - VCIA", "Liquor Store", "VCIA", -1298.1, -400.5, 3.6, 210000, 8400 },
    { "Taco Bomb - Belville", "Takeout", "Belville", -1296.8, 2525.8, 11.5, 170000, 6800 },
    { "Xero Gas - Millport", "Gas Station", "Millport", -1295.6, 6358.1, 42.0, 420000, 16800 },
    { "Loans", "Payday Loans Store", "Rockridge", -1295.2, 447.6, 7.2, 280000, 11200 },
    { "Slinger - Peacock Bay", "Clothes Store", "Peacock Bay", -1294.8, -1640.7, 4.5, 280000, 11200 },
    { "Xero Food Mart - Rockridge", "Convenience Store", "Rockridge", -1293.4, 1004.8, 5.0, 210000, 8400 },
    { "Marbles - Salton", "Takeout", "Salton", -1291.4, -807.5, 3.7, 170000, 6800 },
    { "Rosita's Cuban Cafe", "Restaurant", "Rockridge", -1289.6, 401.3, 2.5, 280000, 11200 },
    { "Rico's Convenience Store", "Convenience Store", "Rockridge", -1287.0, 805.8, 6.7, 210000, 8400 },
    { "Xero Food Mart - Millport", "Convenience Store", "Millport", -1275.2, 6351.3, 40.3, 210000, 8400 },
    { "Voodoo Tiki", "Bar", "Peacock Bay", -1273.1, -1630.6, 8.8, 280000, 11200 },
    { "Wells Rosa", "Convenience Store", "Peacock Bay", -1271.1, -1769.0, 4.1, 210000, 8400 },
    { "Milk King - Peacock Bay", "Dessert Shop", "Peacock Bay", -1265.7, -1654.4, 8.4, 170000, 6800 },
    { "Vice City Gun & Pawn", "Gun Store", "Rockridge", -1251.9, 647.5, 3.9, 420000, 16800 },
    { "Chez Lovelie Restaurant", "Restaurant", "La Perle", -1250.4, 1187.0, 5.1, 280000, 11200 },
    { "Blend Coffee House", "Restaurant", "Peacock Bay", -1250.1, -1620.8, 8.4, 280000, 11200 },
    { "Super Friki Inc.", "Electronics Store", "Little Cuba", -1241.5, 286.7, 1.3, 280000, 11200 },
    { "A Better You", "Barbershop", "Belville", -1235.9, 2896.5, 11.7, 210000, 8400 },
    { "Aleja's Cafe", "Restaurant", "Little Cuba", -1229.2, 218.2, 1.4, 280000, 11200 },
    { "Jewelry Store - Belville", "Jewelry Store", "Belville", -1224.5, 2902.9, 15.2, 560000, 22400 },
    { "Los Bollos - Peacock Bay", "Restaurant", "Peacock Bay", -1219.4, -1813.0, 4.3, 280000, 11200 },
    { "Riverbank Waterside Bar", "Bar", "Little Cuba", -1215.8, -124.3, 3.5, 280000, 11200 },
    { "Fabiola's Unisex Salon", "Barbershop", "La Perle", -1214.1, 1129.7, 5.4, 210000, 8400 },
    { "Little Cuba Souvenir Store", "Souvenir Clothes Store", "Little Cuba", -1212.9, 17.6, 1.3, 210000, 8400 },
    { "La Vaca Sabrosa", "Bar", "Little Cuba", -1212.7, 26.2, 1.4, 280000, 11200 },
    { "Martez Empeños", "Gun Store", "Little Cuba", -1212.5, 132.3, 1.4, 420000, 16800 },
    { "Frank's Waffles", "Takeout", "Tequesta", -1211.1, -1227.1, 3.2, 170000, 6800 },
    { "La Madre Cafeteria", "Restaurant", "Rockridge", -1210.3, 692.1, 4.7, 280000, 11200 },
    { "Jewelry Store - Peacock Bay", "Jewelry Store", "Peacock Bay", -1205.6, -1712.8, 9.7, 560000, 22400 },
    { "Au Courant", "Barbershop", "Peacock Bay", -1203.1, -1749.3, 4.4, 210000, 8400 },
    { "Pawn Shop - Rockridge", "Pawn Shop", "Rockridge", -1186.4, 696.8, 9.0, 280000, 11200 },
    { "Inkomplete Tattoo Co.", "Tattoo Parlor", "La Perle", -1184.7, 1127.9, 5.6, 210000, 8400 },
    { "WHS - Little Cuba", "Shoe Store", "Little Cuba", -1184.1, 57.6, 1.4, 210000, 8400 },
    { "Pawn Shop - Little Cuba", "Pawn Shop", "Little Cuba", -1180.5, 228.1, 4.1, 280000, 11200 },
    { "El Rincon Notorio Restaurant", "Bar", "Little Cuba", -1179.8, 15.5, 2.0, 280000, 11200 },
    { "Tequesta Guns & Ammo", "Gun Store", "Tequesta", -1177.2, -1198.4, 3.8, 420000, 16800 },
    { "Pawn Shop - La Perle", "Pawn Shop", "La Perle", -1170.4, 1109.5, 7.7, 280000, 11200 },
    { "Los Bollos - Tequesta", "Restaurant", "Tequesta", -1162.2, -1191.6, 3.3, 280000, 11200 },
    { "Loans", "Payday Loans Store", "Rockridge", -1159.8, 1007.5, 9.3, 280000, 11200 },
    { "Euroform Automotive", "Luxury Mod Shop", "Little Cuba", -1157.9, -134.5, 2.5, 560000, 22400 },
    { "Pay 'n' Spray - La Perle", "Pay 'n' Spray", "La Perle", -1134.4, 1209.2, 6.0, 560000, 22400 },
    { "Trotman's Supermarket", "Convenience Store", "Millport", -1125.7, 6470.5, 31.6, 210000, 8400 },
    { "Zenon's Pawn Shop", "Gun Store", "La Perle", -1125.1, 1318.7, 6.5, 420000, 16800 },
    { "Xero Food Mart - Tequesta", "Convenience Store", "Tequesta", -1107.8, -887.4, 2.9, 210000, 8400 },
    { "Jacob's Tavern", "Bar", "Millport", -1106.4, 6478.6, 30.8, 280000, 11200 },
    { "Emilio's Auto Center Food Store", "Convenience Store", "Rockridge", -1095.7, 732.8, 4.7, 210000, 8400 },
    { "Blessed Food Market", "Convenience Store", "La Perle", -1094.0, 1205.8, 5.5, 210000, 8400 },
    { "Full Plate Brasserie Bar", "Bar", "Tequesta", -1091.3, -1385.4, 4.5, 280000, 11200 },
    { "Emilio's Auto Center Gas", "Gas Station", "Rockridge", -1090.5, 721.2, 6.7, 420000, 16800 },
    { "Pay 'n' Spray - Millport", "Pay 'n' Spray", "Millport", -1086.0, 6522.2, 29.7, 560000, 22400 },
    { "Xero Gas - Tequesta", "Gas Station", "Tequesta", -1081.1, -896.5, 3.8, 420000, 16800 },
    { "Palmis Liquor", "Liquor Store", "La Perle", -1071.3, 1270.1, 5.9, 210000, 8400 },
    { "Spin-Itch! - Tequesta", "Restaurant", "Tequesta", -1065.8, -1241.1, 3.4, 280000, 11200 },
    { "Salon Pérez", "Barbershop", "Little Cuba", -1058.5, 150.7, 3.4, 210000, 8400 },
    { "Safia Restaurant", "Restaurant", "Little Cuba", -1058.4, 144.7, 3.5, 280000, 11200 },
    { "RON Gas - Little Cuba", "Gas Station", "Little Cuba", -1056.3, 203.9, 4.6, 420000, 16800 },
    { "Twa Ponya Tattoo", "Tattoo Parlor", "La Perle", -1055.0, 1394.0, 4.7, 210000, 8400 },
    { "RON Stop'N'Snack - Little Cuba", "Convenience Store", "Little Cuba", -1053.2, 213.5, 3.4, 210000, 8400 },
    { "Calypso's Crab House", "Restaurant", "La Perle", -1042.4, 1591.9, 4.8, 280000, 11200 },
    { "Grand Majestic Gym", "Gym", "Tequesta", -1039.1, -1260.2, 41.6, 420000, 16800 },
    { "Vice Seven Condominiums Gym", "Gym", "Tequesta", -1018.2, -996.2, 36.8, 420000, 16800 },
    { "Aline's Thrift Store", "Thrift Clothes Store", "La Perle", -1017.6, 1428.8, 5.0, 210000, 8400 },
    { "Vetiver Minimarket", "Convenience Store", "La Perle", -1013.6, 1536.5, 5.4, 210000, 8400 },
    { "Drip Drops", "Clothes Store", "La Perle", -1013.3, 1492.0, 4.7, 280000, 11200 },
    { "Gino's Nitrogen Ice Cream", "Dessert Shop", "Tequesta", -989.7, -1018.7, 2.8, 170000, 6800 },
    { "Arrow Gas - La Perle", "Gas Station", "La Perle", -985.0, 1598.7, 3.7, 420000, 16800 },
    { "Aunt Zola's Soul Food", "Restaurant", "La Perle", -941.2, 1309.2, 4.1, 280000, 11200 },
    { "Mamma Cita's Cafe - Tequesta", "Restaurant", "Tequesta", -937.5, -988.8, 2.8, 280000, 11200 },
    { "Best Priced Electrical Supplies", "Electronics Store", "La Perle", -937.2, 1646.0, 5.5, 280000, 11200 },
    { "Jewelry Store - Tequesta", "Jewelry Store", "Tequesta", -918.1, -1041.1, 12.8, 560000, 22400 },
    { "Podium Sports - Tequesta", "Shoe Store", "Tequesta", -912.6, -997.7, 2.9, 210000, 8400 },
    { "Tasty Temaki - Tequesta", "Restaurant", "Tequesta", -911.2, -1073.6, 2.9, 280000, 11200 },
    { "Mezzasega Espresso - Tequesta", "Restaurant", "Tequesta", -899.7, -1088.4, 8.0, 280000, 11200 },
    { "Torreri Bread - Downtown", "Restaurant", "Downtown", -897.0, 99.3, 3.3, 400000, 16000 },
    { "247 - Downtown", "Convenience Store", "Downtown", -896.9, 101.6, 12.0, 300000, 12000 },
    { "Slinger - Tequesta", "Clothes Store", "Tequesta", -891.2, -1032.5, 7.8, 280000, 11200 },
    { "Hugo's Quick-Mart", "Convenience Store", "Crosstown", -883.7, 891.1, 3.7, 210000, 8400 },
    { "Vargo's Gas", "Gas Station", "Crosstown", -881.9, 884.4, 3.3, 420000, 16800 },
    { "Simply Sound", "Electronics Store", "Downtown", -857.4, 99.4, 3.3, 400000, 16000 },
    { "Uncle Jack's Liquor - Tequesta", "Liquor Store", "Tequesta", -821.3, -972.0, 3.0, 210000, 8400 },
    { "Zenith", "Gym", "Downtown", -818.0, -566.0, 3.2, 600000, 24000 },
    { "Down Time Café", "Restaurant", "Downtown", -813.9, -243.8, 3.4, 400000, 16000 },
    { "Dominion Ink", "Tattoo Parlor", "Downtown", -799.3, -297.0, 3.3, 300000, 12000 },
    { "Quick Picks Mini Mart", "Convenience Store", "Downtown", -797.8, -277.3, 3.2, 300000, 12000 },
    { "Alpha Convenience Store - Belville", "Convenience Store", "Belville", -793.9, 2938.0, 8.6, 210000, 8400 },
    { "Pawn Shop - Crosstown", "Pawn Shop", "Crosstown", -791.2, 899.3, 5.3, 280000, 11200 },
    { "The Vault - Crosstown", "Club", "Crosstown", -785.2, 487.6, 3.4, 840000, 33600 },
    { "Arrow Gas - Belville", "Gas Station", "Belville", -784.4, 2831.3, 10.0, 420000, 16800 },
    { "Alpha Gas - Belville", "Gas Station", "Belville", -778.7, 2926.9, 10.4, 420000, 16800 },
    { "XYZ Market", "Convenience Store", "Crosstown", -777.3, 992.4, 3.0, 210000, 8400 },
    { "Bimyou", "Restaurant", "Downtown", -773.3, -568.4, 3.3, 400000, 16000 },
    { "Electronick", "Electronics Store", "Downtown", -771.5, -281.9, 3.3, 400000, 16000 },
    { "Slinger - Downtown", "Clothes Store", "Downtown", -765.4, -283.0, 3.4, 400000, 16000 },
    { "Globe Oil Food Center - Crosstown", "Convenience Store", "Crosstown", -763.1, 663.2, 3.3, 210000, 8400 },
    { "Zak's Liquor", "Liquor Store", "La Perle", -757.5, 1785.2, 4.5, 210000, 8400 },
    { "Pawn & Gun - Crosstown", "Gun Store", "Crosstown", -755.8, 654.9, 3.9, 420000, 16800 },
    { "Globe Oil Gas - Crosstown", "Gas Station", "Crosstown", -755.6, 669.5, 2.0, 420000, 16800 },
    { "Cross My Heart Tattoos", "Tattoo Parlor", "Crosstown", -747.3, 939.1, 3.4, 210000, 8400 },
    { "Cell Phone Zone", "Electronics Store", "Crosstown", -735.4, 888.6, 3.8, 280000, 11200 },
    { "Mamma Cita's Cafe - Downtown", "Restaurant", "Downtown", -719.7, -206.8, 3.3, 400000, 16000 },
    { "Xero Gas - Crosstown", "Gas Station", "Crosstown", -712.6, 1146.7, 5.0, 420000, 16800 },
    { "Xero Food Mart - Crosstown", "Convenience Store", "Crosstown", -705.4, 1152.6, 3.3, 210000, 8400 },
    { "Jewelry Store - Downtown", "Jewelry Store", "Downtown", -694.7, -99.5, 6.7, 600000, 24000 },
    { "Tech Point - Tequesta", "Electronics Store", "Tequesta", -686.5, -837.3, 3.5, 280000, 11200 },
    { "Pink Deck Bar", "Bar", "Crosstown", -679.5, 470.7, 8.0, 280000, 11200 },
    { "Pawn Shop - Crosstown", "Pawn Shop", "Crosstown", -671.8, 1176.2, 5.4, 280000, 11200 },
    { "NINE1NINE - Crosstown", "Club", "Crosstown", -671.1, 472.6, 4.5, 840000, 33600 },
    { "Alpha Sports - Downtown", "Sports Clothes Store", "Downtown", -665.6, -281.6, 3.1, 400000, 16000 },
    { "Quickscope", "Gun Store", "Downtown", -660.1, 216.7, 3.7, 600000, 24000 },
    { "Dutch Courage", "Liquor Store", "Crosstown", -654.4, 1214.1, 3.7, 210000, 8400 },
    { "Xero Gas - La Perle", "Gas Station", "La Perle", -647.6, 1913.8, 3.3, 420000, 16800 },
    { "Urban Legendz", "Clothes Store", "Crosstown", -645.3, 1175.2, 3.4, 280000, 11200 },
    { "Pay 'n' Spray - Downtown", "Pay 'n' Spray", "Downtown", -632.0, -253.6, 3.7, 800000, 32000 },
    { "Crosstown Cutz", "Barbershop", "Crosstown", -630.6, 1191.1, 3.2, 210000, 8400 },
    { "Pawn Shop - Bayside", "Pawn Shop", "Bayside", -624.7, 1661.7, 8.4, 280000, 11200 },
    { "Xero Food Mart - La Perle", "Convenience Store", "La Perle", -624.1, 1915.8, 3.3, 210000, 8400 },
    { "Loans", "Payday Loans Store", "Bayside", -624.0, 1639.5, 8.1, 280000, 11200 },
    { "Jewelry Store - Downtown", "Jewelry Store", "Downtown", -621.7, -164.4, 10.1, 600000, 24000 },
    { "Pollo Diablo - Waning Sands", "Takeout", "Waning Sands", -620.0, 4848.7, 24.4, 170000, 6800 },
    { "Pizza Pete", "Restaurant", "Crosstown", -601.3, 677.4, 3.4, 280000, 11200 },
    { "Xero Car Wash - La Perle", "Car Wash", "La Perle", -597.4, 1887.2, 4.2, 280000, 11200 },
    { "Rico Huxley Hotels Rooftop Bar", "Bar", "Downtown", -578.2, -594.0, 183.6, 400000, 16000 },
    { "WHS - Downtown", "Shoe Store", "Downtown", -563.8, -68.9, 3.3, 300000, 12000 },
    { "Suburban", "Clothes Store", "Downtown", -548.9, -43.3, 3.3, 400000, 16000 },
    { "The Baker's Rack", "Restaurant", "Downtown", -546.5, 50.2, 3.3, 400000, 16000 },
    { "Mamma Cita's Cafe - Downtown", "Restaurant", "Downtown", -531.6, -447.1, 4.6, 400000, 16000 },
    { "Flavors Bar", "Bar", "Downtown", -516.4, -142.4, 3.0, 400000, 16000 },
    { "Volcano Coffee Co. - Downtown", "Restaurant", "Downtown", -500.6, -209.1, 3.4, 400000, 16000 },
    { "Galina Ballet Opera House Deli", "Restaurant", "Bayside", -496.9, 689.3, 3.4, 280000, 11200 },
    { "Lot6", "Bar", "Stockyard", -480.6, 1789.6, 3.2, 280000, 11200 },
    { "Spicy Mermaid Outdoor Bar", "Bar", "Downtown", -475.1, -208.8, 3.4, 400000, 16000 },
    { "Pay 'n' Spray - Stockyard", "Pay 'n' Spray", "Stockyard", -443.8, 1744.8, 3.9, 560000, 22400 },
    { "247 - Bayside", "Convenience Store", "Bayside", -431.4, 1628.9, 3.9, 210000, 8400 },
    { "Alderney Joe's - Bayside", "Restaurant", "Bayside", -425.1, 865.1, 3.7, 280000, 11200 },
    { "Stockyard Speedshop Rentals", "Car Rental", "Stockyard", -423.8, 1779.5, 3.4, 420000, 16800 },
    { "Uncle Jack's Liquor - Bayside", "Liquor Store", "Bayside", -397.9, 1257.0, 3.0, 210000, 8400 },
    { "Vice Vinyl", "Vinyl Mod Shop", "Stockyard", -391.0, 1693.1, 4.1, 560000, 22400 },
    { "Perkins Deli", "Restaurant", "Bayside", -388.2, 1538.5, 3.2, 280000, 11200 },
    { "Dr Froogal", "Thrift Clothes Store", "Stockyard", -382.9, 1809.5, 3.6, 210000, 8400 },
    { "Electric Boulevard", "Electronics Store", "Bayside", -377.4, 1560.6, 3.3, 280000, 11200 },
    { "Dynamix Fitness", "Gym", "Bayside", -366.5, 1509.7, 3.4, 420000, 16800 },
    { "Courtyard Bar", "Bar", "Stockyard", -363.5, 1736.9, 3.9, 280000, 11200 },
    { "Slinger - Decor District", "Clothes Store", "Decor District", -343.5, 2096.5, 3.5, 400000, 16000 },
    { "Mezzasega Espresso - Decor District", "Restaurant", "Decor District", -340.4, 2085.1, 3.5, 400000, 16000 },
    { "Torreri Bread - Downtown", "Restaurant", "Downtown", -337.1, 231.2, 3.5, 400000, 16000 },
    { "Fresco", "Restaurant", "Stockyard", -337.0, 1727.9, 3.3, 280000, 11200 },
    { "Jewelry Store - Decor District", "Jewelry Store", "Decor District", -333.9, 2265.1, 14.2, 800000, 32000 },
    { "Sipster", "Restaurant", "Decor District", -331.7, 2312.9, 3.3, 400000, 16000 },
    { "Telegraphe", "Souvenir Clothes Store", "Downtown", -318.5, 156.0, 8.7, 300000, 12000 },
    { "Podium Sports - Downtown", "Shoe Store", "Downtown", -318.4, 117.3, 8.7, 300000, 12000 },
    { "WHS - Downtown", "Shoe Store", "Downtown", -318.4, 243.9, 8.7, 300000, 12000 },
    { "Jewelry Store - Decor District", "Jewelry Store", "Decor District", -311.7, 2307.1, 7.0, 800000, 32000 },
    { "Spin-Itch! - Downtown", "Restaurant", "Downtown", -300.3, 117.2, 8.6, 400000, 16000 },
    { "Alderney Joe's - Downtown", "Restaurant", "Downtown", -300.3, 163.6, 8.6, 400000, 16000 },
    { "Brewtiful Coffee Co. - Downtown", "Restaurant", "Downtown", -300.1, 156.1, 8.6, 400000, 16000 },
    { "Jewelry Store - Downtown", "Jewelry Store", "Downtown", -300.0, 171.1, 12.4, 600000, 24000 },
    { "Jewelry Store - Downtown", "Jewelry Store", "Downtown", -299.8, 94.0, 13.0, 600000, 24000 },
    { "Robinsons Bakery", "Restaurant", "Decor District", -298.8, 2299.4, 3.7, 400000, 16000 },
    { "Clip & Fade", "Barbershop", "Stockyard", -297.9, 1805.6, 3.8, 210000, 8400 },
    { "Jewelry Store - Decor District", "Jewelry Store", "Decor District", -286.4, 2220.2, 12.1, 800000, 32000 },
    { "Podium Sports - Waning Sands", "Shoe Store", "Waning Sands", -279.9, 3963.1, 7.0, 210000, 8400 },
    { "El Jardin", "Bar", "Downtown", -267.0, -528.9, 23.3, 400000, 16000 },
    { "Iron & Oak", "Gun Store", "Stockyard", -265.5, 1846.0, 4.0, 420000, 16800 },
    { "Chido! - Stockyard", "Restaurant", "Stockyard", -255.7, 1787.7, 3.5, 280000, 11200 },
    { "Stockyard Speedshop", "Hot Rod Mod Shop", "Stockyard", -252.9, 1947.7, 4.0, 560000, 22400 },
    { "Ferruccio Tucci - Decor District", "Formal Clothes Store", "Decor District", -251.3, 2211.2, 3.3, 600000, 24000 },
    { "Pith Heads", "Restaurant", "Stockyard", -247.9, 1801.2, 3.5, 280000, 11200 },
    { "Nola - Decor District", "Formal Clothes Store", "Decor District", -244.6, 2175.4, 3.1, 600000, 24000 },
    { "This / That - Waning Sands", "Clothes Store", "Waning Sands", -240.1, 3953.3, 6.8, 280000, 11200 },
    { "Callus - Waning Sands", "Shoe Store", "Waning Sands", -234.2, 4037.4, 6.8, 210000, 8400 },
    { "This / That - Decor District", "Clothes Store", "Decor District", -233.7, 2322.7, 3.4, 400000, 16000 },
    { "Lovemunch", "Restaurant", "Downtown", -223.6, -73.5, 3.6, 400000, 16000 },
    { "Eris", "Sports Clothes Store", "Downtown", -214.6, 397.0, 11.8, 400000, 16000 },
    { "Washed Ashore Souvenirs", "Souvenir Clothes Store", "Downtown", -212.4, -67.8, 3.6, 300000, 12000 },
    { "Callus - Decor District", "Shoe Store", "Decor District", -211.3, 2240.4, 3.2, 300000, 12000 },
    { "Jagua Club Lounge", "Bar", "Downtown", -209.4, 449.1, 15.0, 400000, 16000 },
    { "Dunk's Bar", "Bar", "Downtown", -208.3, 425.4, 11.9, 400000, 16000 },
    { "Mezzasega Espresso - Waning Sands", "Restaurant", "Waning Sands", -205.7, 3975.6, 6.7, 280000, 11200 },
    { "Alderney Joe's - Waning Sands", "Restaurant", "Waning Sands", -205.6, 4015.2, 7.0, 280000, 11200 },
    { "Tasty Temaki - Waning Sands", "Restaurant", "Waning Sands", -205.4, 3999.0, 6.8, 280000, 11200 },
    { "Milk King - Downtown", "Dessert Shop", "Downtown", -204.0, -87.5, 8.5, 240000, 9600 },
    { "Jewelry Store - Waning Sands", "Jewelry Store", "Waning Sands", -201.5, 4074.9, 13.9, 560000, 22400 },
    { "Milk King - Waning Sands", "Dessert Shop", "Waning Sands", -180.4, 4007.2, 6.7, 170000, 6800 },
    { "Ferruccio Tucci - Waning Sands", "Formal Clothes Store", "Waning Sands", -180.2, 4047.4, 6.8, 420000, 16800 },
    { "Future Leonida Art Museum Bar", "Bar", "Bayside", -169.5, 615.0, 3.8, 280000, 11200 },
    { "Endzone - Downtown", "Sports Clothes Store", "Downtown", -167.5, -99.6, 3.6, 400000, 16000 },
    { "Onyx Salon", "Barbershop", "Decor District", -165.7, 2188.0, 3.5, 300000, 12000 },
    { "Alpha Sports - Waning Sands", "Sports Clothes Store", "Waning Sands", -154.3, 3953.3, 6.7, 280000, 11200 },
    { "MID - Waning Sands", "Clothes Store", "Waning Sands", -154.2, 4027.2, 6.8, 280000, 11200 },
    { "Jewelry Store - Waning Sands", "Jewelry Store", "Waning Sands", -132.1, 3976.7, 9.8, 420000, 16800 },
    { "RON Gas - Bayside", "Gas Station", "Bayside", -93.3, 1925.9, 4.2, 420000, 16800 },
    { "RON Stop'N'Snack - Bayside", "Convenience Store", "Bayside", -74.0, 1936.0, 4.1, 210000, 8400 },
    { "RON Car Wash - Bayside", "Car Wash", "Bayside", -54.6, 1935.2, 4.2, 280000, 11200 },
    { "Arrow Gas - Decor District", "Gas Station", "Decor District", -24.2, 2219.7, 4.3, 600000, 24000 },
    { "Taco Bomb - Waning Sands", "Takeout", "Waning Sands", -20.2, 4206.1, 5.3, 170000, 6800 },
    { "Wildland Zoo Beach Bar", "Bar", "Waxman Island", 110.8, 576.2, 3.8, 400000, 16000 },
    { "Pay 'n' Spray - Waxman Island", "Pay 'n' Spray", "Waxman Island", 129.9, 290.6, 3.7, 800000, 32000 },
    { "Xero Food Mart - Waning Sands", "Convenience Store", "Waning Sands", 160.1, 4035.2, 4.7, 210000, 8400 },
    { "Xero Gas - Waning Sands", "Gas Station", "Waning Sands", 162.5, 4024.5, 6.5, 420000, 16800 },
    { "Pay 'n' Spray - Waning Sands", "Pay 'n' Spray", "Waning Sands", 312.3, 3756.9, 3.4, 560000, 22400 },
    { "The Savannah Restaurant & Bar", "Bar", "Waxman Island", 466.3, 219.5, 3.1, 400000, 16000 },
    { "Xero Gas - Washington Beach", "Gas Station", "Washington Beach", 935.9, 2898.4, 7.4, 600000, 24000 },
    { "247 - Washington Beach", "Convenience Store", "Washington Beach", 936.4, 2907.2, 7.3, 300000, 12000 },
    { "Ajax Gym / Lawton Theater", "Gym", "Washington Beach", 1408.4, 1764.7, 7.8, 600000, 24000 },
    { "Torreri Bread - Ocean Beach", "Restaurant", "Ocean Beach", 1415.8, 1272.6, 3.2, 400000, 16000 },
    { "Homeslice - Ocean Beach", "Restaurant", "Ocean Beach", 1417.3, 1259.1, 3.3, 400000, 16000 },
    { "Callus - Ocean Beach", "Shoe Store", "Ocean Beach", 1438.1, 1290.5, 3.4, 300000, 12000 },
    { "Tech Point - Ocean Beach", "Electronics Store", "Ocean Beach", 1446.6, 1316.4, 3.2, 400000, 16000 },
    { "Podium Sports - Ocean Beach", "Shoe Store", "Ocean Beach", 1454.2, 1292.5, 3.4, 300000, 12000 },
    { "Effluvia", "Bar", "Ocean Beach", 1466.9, 1338.8, 44.1, 400000, 16000 },
    { "Aichi Condominiums Outdoor Gym", "Gym", "Washington Beach", 1479.0, 2641.4, 23.3, 600000, 24000 },
    { "Pay 'n' Spray - Washington Beach", "Pay 'n' Spray", "Washington Beach", 1483.7, 2146.7, 6.5, 800000, 32000 },
    { "Urban Edge Food Counter", "Restaurant", "Ocean Beach", 1499.5, 1346.3, 4.2, 400000, 16000 },
    { "Lucciano's", "Bar", "Ocean Beach", 1549.8, -184.8, 4.2, 400000, 16000 },
    { "Lickety Split", "Dessert Shop", "Ocean Beach", 1551.5, 1263.6, 3.9, 240000, 9600 },
    { "Jewelry Store - Ocean Beach", "Jewelry Store", "Ocean Beach", 1561.4, 229.8, 10.7, 800000, 32000 },
    { "Beach Please", "Souvenir Clothes Store", "Ocean Beach", 1569.9, 1307.1, 3.4, 300000, 12000 },
    { "WHS - Ocean Beach", "Shoe Store", "Ocean Beach", 1572.8, 1226.2, 3.6, 300000, 12000 },
    { "Aural Expert", "Electronics Store", "Ocean Beach", 1575.4, 514.4, 3.8, 400000, 16000 },
    { "Endzone - Ocean Beach", "Sports Clothes Store", "Ocean Beach", 1580.1, 218.3, 15.4, 400000, 16000 },
    { "Ferruccio Tucci - Ocean Beach", "Formal Clothes Store", "Ocean Beach", 1585.2, 1309.0, 3.4, 600000, 24000 },
    { "Alpha Sports - Ocean Beach", "Sports Clothes Store", "Ocean Beach", 1588.3, 241.1, 15.5, 400000, 16000 },
    { "Mezzasega Espresso - Ocean Beach", "Restaurant", "Ocean Beach", 1592.8, 1313.2, 3.1, 400000, 16000 },
    { "Venus Fitness", "Gym", "Ocean Beach", 1600.3, 367.7, 5.2, 600000, 24000 },
    { "LTD Food Mart - Ocean Beach", "Convenience Store", "Ocean Beach", 1611.4, 122.6, 3.7, 300000, 12000 },
    { "Podium Sports - Ocean Beach", "Shoe Store", "Ocean Beach", 1619.4, 212.6, 9.7, 300000, 12000 },
    { "LTD Gas - Ocean Beach", "Gas Station", "Ocean Beach", 1626.3, 132.7, 2.2, 600000, 24000 },
    { "MID - Ocean Beach", "Clothes Store", "Ocean Beach", 1628.9, 225.3, 15.6, 400000, 16000 },
    { "Milk King - Ocean Beach", "Dessert Shop", "Ocean Beach", 1630.6, 303.6, 3.3, 240000, 9600 },
    { "Tasty Temaki - Ocean Beach", "Restaurant", "Ocean Beach", 1638.2, 301.6, 3.2, 400000, 16000 },
    { "Pollo Diablo - Ocean Beach", "Takeout", "Ocean Beach", 1640.8, 286.3, 3.5, 240000, 9600 },
    { "RON Stop'N'Snack - Washington Beach", "Convenience Store", "Washington Beach", 1645.0, 1731.1, 4.1, 300000, 12000 },
    { "RON Gas - Washington Beach", "Gas Station", "Washington Beach", 1647.0, 1745.5, 4.8, 600000, 24000 },
    { "Chido! - Ocean Beach", "Restaurant", "Ocean Beach", 1649.0, 1341.2, 3.2, 400000, 16000 },
    { "Jewelry Store - Ocean Beach", "Jewelry Store", "Ocean Beach", 1659.7, 1354.1, 7.8, 800000, 32000 },
    { "Nola - Ocean Beach", "Formal Clothes Store", "Ocean Beach", 1668.3, 1318.9, 3.3, 600000, 24000 },
    { "Slinger - Ocean Beach", "Clothes Store", "Ocean Beach", 1672.7, 1344.1, 3.4, 400000, 16000 },
    { "Prestige Firearms", "Gun Store", "Ocean Beach", 1673.7, 1379.2, 3.7, 600000, 24000 },
    { "Marzoli Italian Cafe", "Restaurant", "Ocean Beach", 1675.4, 1319.6, 3.4, 400000, 16000 },
    { "Mamma Cita's Cafe - Ocean Beach", "Restaurant", "Ocean Beach", 1682.8, 1345.3, 3.5, 400000, 16000 },
    { "Ocean Beach Liquor", "Liquor Store", "Ocean Beach", 1685.2, 390.6, 4.1, 300000, 12000 },
    { "Gifts A GoGo", "Souvenir Clothes Store", "Ocean Beach", 1686.9, 1244.9, 4.2, 300000, 12000 },
    { "This / That - Ocean Beach", "Clothes Store", "Ocean Beach", 1702.6, -148.9, 3.8, 400000, 16000 },
    { "Craw Mama!", "Restaurant", "Ocean Beach", 1704.5, 1246.0, 4.9, 400000, 16000 },
    { "Cafe Orquídea", "Restaurant", "Ocean Beach", 1708.4, 1122.0, 4.6, 400000, 16000 },
    { "Burger Shot - Ocean Beach", "Takeout", "Ocean Beach", 1714.8, 179.2, 3.2, 240000, 9600 },
    { "Alpha Sports - Ocean Beach", "Sports Clothes Store", "Ocean Beach", 1719.6, -148.1, 4.3, 400000, 16000 },
    { "Alpha Sports - Ocean Beach", "Sports Clothes Store", "Ocean Beach", 1725.4, 1182.0, 5.2, 400000, 16000 },
    { "Fate's Brew", "Restaurant", "Ocean Beach", 1730.1, -146.3, 4.4, 400000, 16000 },
    { "Homeslice - Ocean Beach", "Restaurant", "Ocean Beach", 1732.0, 1049.7, 5.0, 400000, 16000 },
    { "Taco Jonudo", "Restaurant", "Ocean Beach", 1732.0, 1054.8, 5.0, 400000, 16000 },
    { "Corked Wine Bank", "Liquor Store", "Ocean Beach", 1732.1, 1013.4, 5.3, 300000, 12000 },
    { "Endzone - Ocean Beach", "Sports Clothes Store", "Ocean Beach", 1732.7, 434.1, 3.9, 400000, 16000 },
    { "This / That - Ocean Beach", "Clothes Store", "Ocean Beach", 1734.7, 580.4, 3.5, 400000, 16000 },
    { "Promenade Bistro", "Restaurant", "Ocean Beach", 1739.3, 548.6, 4.5, 400000, 16000 },
    { "Grubbies", "Restaurant", "Ocean Beach", 1743.2, -146.3, 4.4, 400000, 16000 },
    { "Nola - Ocean Beach", "Formal Clothes Store", "Ocean Beach", 1754.1, -147.1, 4.2, 600000, 24000 },
    { "Yuma Taco", "Restaurant", "Ocean Beach", 1755.7, 749.5, 3.5, 400000, 16000 },
    { "Callus - Ocean Beach", "Shoe Store", "Ocean Beach", 1764.6, 633.7, 4.4, 300000, 12000 },
    { "ACPC", "Electronics Store", "Ocean Beach", 1767.4, 906.3, 4.5, 400000, 16000 },
    { "Jewelry Store - Ocean Beach", "Jewelry Store", "Ocean Beach", 1769.0, 667.2, 7.6, 600000, 24000 },
    { "One Stop Liquor - Ocean Beach", "Liquor Store", "Ocean Beach", 1776.4, 1394.0, 4.1, 300000, 12000 },
    { "Pawn Shop - Ocean Beach", "Pawn Shop", "Ocean Beach", 1778.6, 1018.8, 7.1, 400000, 16000 },
    { "MID - Ocean Beach", "Clothes Store", "Ocean Beach", 1780.7, 1351.9, 4.1, 400000, 16000 },
    { "Robusta Coffee House", "Restaurant", "Ocean Beach", 1787.5, 476.1, 3.3, 400000, 16000 },
    { "Beta Audio and Electronics", "Electronics Store", "Ocean Beach", 1788.9, 1314.1, 4.0, 400000, 16000 },
    { "¡Superprecios! Market", "Convenience Store", "Ocean Beach", 1793.8, 46.2, 3.8, 300000, 12000 },
    { "Fin & Farm Bar", "Bar", "Ocean Beach", 1795.5, -488.8, 3.8, 400000, 16000 },
    { "Black Spot Tattoo", "Tattoo Parlor", "Ocean Beach", 1797.5, 969.2, 4.2, 300000, 12000 },
    { "247 - Ocean Beach", "Convenience Store", "Ocean Beach", 1806.4, 313.7, 4.6, 300000, 12000 },
    { "Coastal Souvenirs", "Souvenir Clothes Store", "Ocean Beach", 1806.8, 508.7, 3.8, 300000, 12000 },
    { "Alpha Sports - Ocean Beach", "Sports Clothes Store", "Ocean Beach", 1815.8, 1314.0, 4.3, 400000, 16000 },
    { "Milk King - Ocean Beach", "Dessert Shop", "Ocean Beach", 1822.4, 1349.7, 4.4, 240000, 9600 },
    { "Pay 'n' Spray - Ocean Beach", "Pay 'n' Spray", "Ocean Beach", 1826.7, 917.1, 4.8, 800000, 32000 },
    { "Easy Electronics", "Electronics Store", "Ocean Beach", 1840.5, 1201.4, 5.1, 400000, 16000 },
    { "Waves", "Souvenir Clothes Store", "Ocean Beach", 1843.4, 1350.9, 4.3, 300000, 12000 },
    { "Gabriel Wexler", "Barbershop", "Ocean Beach", 1843.6, 600.2, 4.2, 300000, 12000 },
    { "Larry's Lagoon", "Souvenir Clothes Store", "Ocean Beach", 1843.7, 1310.0, 4.3, 300000, 12000 },
    { "Ferruccio Tucci - Ocean Beach", "Formal Clothes Store", "Ocean Beach", 1856.0, 689.3, 5.0, 600000, 24000 },
    { "De'Luge Swimwear", "Souvenir Clothes Store", "Ocean Beach", 1875.5, 853.5, 4.7, 300000, 12000 },
    { "Endzone - Washington Beach", "Sports Clothes Store", "Washington Beach", 1880.5, 1369.9, 4.4, 400000, 16000 },
    { "Y Hotel Fitness Club", "Gym", "Washington Beach", 1892.4, 1600.5, 5.7, 600000, 24000 },
    { "Oomph!", "Barbershop", "Washington Beach", 1899.6, 1619.9, 5.9, 300000, 12000 },
    { "Milk King - Ocean Beach", "Dessert Shop", "Ocean Beach", 1924.1, -175.6, 2.8, 240000, 9600 },
    { "Calique Rooftop Pool Bar", "Bar", "Ocean Beach", 1932.4, 832.0, 16.2, 400000, 16000 },
    { "The Banana Hole Main Bar", "Bar", "Ocean Beach", 1939.7, 489.9, 6.2, 400000, 16000 },
    { "A&L Surf Mart", "Convenience Store", "Washington Beach", 1942.3, 1310.6, 4.6, 300000, 12000 },
    { "Ocean View Poolside Bar", "Bar", "Ocean Beach", 1942.5, 642.2, 4.7, 400000, 16000 },
    { "Y Hotel Rentals", "Car Rental", "Washington Beach", 1945.7, 1554.3, 4.7, 600000, 24000 },
    { "Ocean View Rooftop Bar", "Bar", "Ocean Beach", 1958.2, 667.7, 21.4, 400000, 16000 },
    { "Jewelry Store - Washington Beach", "Jewelry Store", "Washington Beach", 1958.4, 1348.2, 10.2, 800000, 32000 },
    { "High Tide Hotel Restaurant", "Bar", "Washington Beach", 1965.3, 1858.0, 6.8, 400000, 16000 },
    { "Acai Dreams Rooftop Bar", "Bar", "Ocean Beach", 1976.9, -330.8, 132.8, 400000, 16000 },
    { "Cirque de Cuisine", "Bar", "Ocean Beach", 1978.8, 807.5, 5.8, 400000, 16000 },
    { "High Tide Hotel Poolside Bar", "Bar", "Washington Beach", 2001.2, 1886.2, 8.4, 400000, 16000 },
    { "Romeo Cole Restaurant Bar", "Bar", "Ocean Beach", 2012.4, -86.2, 3.5, 400000, 16000 },
    { "Muscle Sands", "Gym", "Ocean Beach", 2016.3, 403.8, 4.8, 600000, 24000 },
    { "The Atoll", "Bar", "Washington Beach", 2089.1, 1151.6, 7.0, 400000, 16000 },
}

-- Where the phone's screen is on Mike's screen (fractions), from the disc golf mod (DEFAULT_PHONE_RECT).
local PHONE_RECT = { x = 0.462, y = 0.255, w = 0.145, h = 0.585 }

local SALE_COLOUR = 0x3CC85A     -- green
local OWNED_COLOUR = 0x3A8CFF    -- blue
local SAFEHOUSE_STYLE = 0xFA79D23F -- BLIP_STYLE_SAFEHOUSE (docs/ui/map.md), used if our own styles can't be made

---------------------------------------------------------------- state

local S = {
    t = 0, ready = false, bank = nil, ped = nil, pos = nil,
    msg = nil, msgUntil = 0, editor = false, delAsk = nil,
    dayCand = nil, dayCandN = 0, nextSecond = 0, view = { w = 2560, h = 1440 },
    near = nil, nearDist = nil, faded = false, card = nil, editorLines = nil, infoLine = nil,
}
local props = {}                 -- { id, t, x, y, z }
local nextId = 1
local own = {}                   -- [id] = true
local ownDay = nil               -- day of month rent was last paid (or first seen)
local got = {}                   -- v0.4: [id] = rent this property has paid you so far (story save "got=")
local story = { gen = nil, ok = nil, why = nil, settled = false, dirty = false }
local blips = { list = {}, texts = {}, dirty = true, styles = nil }
local pr = { id = nil, forId = nil, confirmUntil = 0, checkAt = 0, wasPressed = false, failLogged = false }
local phone = { id = nil, tried = false, open = false }
local RP, ctx                    -- v0.4: the phone pages library and its context (set up near the end)
local GG                         -- v0.6: gang takeovers (lib\rent_gangs.luau)
-- building scan (Ctrl+F8 in the editor)
local SCAN_RADIUS = 120          -- metres around you
local SCAN_STEP = 6              -- metres between test points
local SCAN_PER_TICK = 120        -- test points asked per tick
local SCAN_SKIP_NEAR = 20        -- metres: a building this close to a marked property is left alone
local SCAN_SHOP_AREA = 400       -- square metres: up to this a Shop, above it a Business
local scan = { active = false, k = 0, m = 0, cx = 0, cy = 0, z = 0, hits = nil, last = nil, undoAsk = 0 }

---------------------------------------------------------------- helpers

local function log(s) vise.log("Rent: " .. s) end

local function call(name, sig, ...)
    local r = table.pack(pcall(vise.native.call, name, sig, ...))
    if not r[1] then return nil, tostring(r[2]) end
    return table.unpack(r, 2, r.n)
end

local function money(n)
    local s = tostring(math.floor(n))
    local neg = string.sub(s, 1, 1) == "-"
    if neg then s = string.sub(s, 2) end
    while true do
        local k
        s, k = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return (neg and "-$" or "$") .. s
end

local function tell(text, seconds)
    S.msg, S.msgUntil = text, S.t + (seconds or 6)
    log(text)
end

-- v0.5: street addresses (Mike, 15:50). lib\rent_streets.luau holds the game's streets (road points + names, from the
-- game's files). A property's street is the nearest named road point within 300 m; its number grows along the street's
-- long axis (north / east), 2 per 10 m from 100, odd on one side and even on the other. Worked out once per property.
local ST = { data = nil, grid = nil, si = 0, pi = 0, state = "idle", failed = false }
-- The work is spread over ticks (Mike's log 16:52: doing it all at once broke VISE's 120000-step budget):
-- "decode" unpacks 15 streets a tick into a grid, "addr" works out 20 addresses a tick, then the grid is let go.
local function addrCompute(p)
    local gx, gy = math.floor(p.x / 128), math.floor(p.y / 128)
    local best, bd = nil, 300 * 300
    for _, reach in ipairs({ 1, 3 }) do -- the 9 nearest cells first; 49 only when nothing is that close
        for dx = -reach, reach do
            for dy = -reach, reach do
                local cell = ST.grid[(gx + dx) * 100000 + (gy + dy)]
                if cell then
                    for _, q in ipairs(cell) do
                        local d = (q[1] - p.x) ^ 2 + (q[2] - p.y) ^ 2
                        if d < bd then best, bd = q, d end
                    end
                end
            end
        end
        if best then break end
    end
    if not best then p.addr = false return end
    local st = ST.data[best[3]]
    local cx, cy, ux, uy, mn = st[2], st[3], st[4], st[5], st[6]
    local along = math.max(0, (p.x - cx) * ux + (p.y - cy) * uy - mn)
    local num = 100 + 2 * math.floor(along / 10)
    if ux * (p.y - best[2]) - uy * (p.x - best[1]) > 0 then num += 1 end
    p.addr = string.format("%d %s", num, st[1])
    p.street = st[1]
end
local B64VAL = nil
local function streetsStep()
    if ST.state == "idle" or ST.failed then return end
    if ST.state == "start" then
        local ok, data = pcall(require, "rent_streets")
        if not ok or type(data) ~= "table" then
            ST.failed, ST.state = true, "idle"
            vise.log("Rent: streets (lib\\rent_streets.luau): FAILED " .. tostring(data))
            return
        end
        if not B64VAL then
            B64VAL = {}
            local A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
            for i = 1, 64 do B64VAL[string.byte(A, i)] = i - 1 end
        end
        ST.data, ST.grid, ST.si, ST.pi, ST.state = data, {}, 1, 0, "decode"
        ST.ci, ST.acc, ST.nb, ST.bytes = 1, 0, 0, {}
        return
    end
    if ST.state == "decode" then
        -- 2500 characters a tick, a street may be split over ticks
        local budget = 2500
        while budget > 0 do
            local st = ST.data[ST.si]
            if not st then ST.state = "addr" return end
            local src = st[7]
            local last = math.min(#src, ST.ci + budget - 1)
            local acc, nb, bytes = ST.acc, ST.nb, ST.bytes
            for i = ST.ci, last do
                local v = B64VAL[string.byte(src, i)]
                if v then
                    acc = bit32.bor(bit32.lshift(acc, 6), v)
                    nb += 6
                    if nb >= 8 then
                        nb -= 8
                        bytes[#bytes + 1] = bit32.band(bit32.rshift(acc, nb), 255)
                        acc = bit32.band(acc, bit32.lshift(1, nb) - 1)
                    end
                end
            end
            budget -= (last - ST.ci + 1)
            ST.acc, ST.nb, ST.ci = acc, nb, last + 1
            if ST.ci > #src then
                for i = 1, #bytes - 3, 4 do
                    local x = (bytes[i] + bytes[i + 1] * 256) / 2 - 16384
                    local y = (bytes[i + 2] + bytes[i + 3] * 256) / 2 - 16384
                    local key = math.floor(x / 128) * 100000 + math.floor(y / 128)
                    local cell = ST.grid[key]
                    if not cell then cell = {} ST.grid[key] = cell end
                    cell[#cell + 1] = { x, y, ST.si }
                end
                ST.si, ST.ci, ST.acc, ST.nb, ST.bytes = ST.si + 1, 1, 0, 0, {}
                return -- the points of one street are enough for this tick
            end
        end
        return
    end
    if ST.state == "addr" then
        local done = 0
        while done < 10 do
            ST.pi += 1
            local p = props[ST.pi]
            if not p then
                local n = 0
                for _, q in ipairs(props) do if q.addr then n += 1 end end
                ST.grid, ST.state = nil, "idle"
                blips.dirty = true
                vise.log(string.format("Rent: streets: addresses for %d of %d properties; street map let go", n, #props))
                return
            end
            if p.addr == nil then addrCompute(p) done += 1 end
        end
    end
end
local function addrOf(p)
    if p.addr ~= nil then return p.addr or nil end
    if ST.state == "idle" and not ST.failed then ST.state = "start" end -- a new property: work it out over the next ticks
    return nil
end

local function pname(p) return p.name or addrOf(p) or (TYPES[p.t].name .. " " .. p.id) end
local function priceOf(p) return p.price or TYPES[p.t].price end
local function rentOf(p) return p.rent or TYPES[p.t].rent end
local function about(p)
    if p.game then return string.format("%s, %s", p.kind, p.area) end
    return TYPES[p.t].name
end

local function bankAdd(delta)
    local okR, has = pcall(vise.native.resolve, "VISE::_ADD_CASH")
    if okR and not has then return nil, "VISE::_ADD_CASH isn't there" end
    local bal, err = call("VISE::_ADD_CASH", "u32,i64->i64", BANK, delta)
    if err then return nil, err end
    if type(bal) ~= "number" or bal < 0 then return nil, "bank not ready (" .. tostring(bal) .. ")" end
    return bal
end

local function phoneOpen()
    local g = vise.gameui
    if type(g) ~= "table" or type(g.phone) ~= "table" then return false end
    local ok, open = pcall(g.phone.is_open)
    return ok and open == true
end

---------------------------------------------------------------- marked properties (vise.storage)

local function loadProps()
    props = {}
    local raw = vise.storage.get("properties")
    if type(raw) == "table" then
        for _, p in ipairs(raw) do
            if type(p) == "table" and tonumber(p.id) and tonumber(p.x) and tonumber(p.y) and tonumber(p.z) then
                table.insert(props, { id = tonumber(p.id), t = math.clamp(tonumber(p.t) or 1, 1, #TYPES),
                    x = tonumber(p.x), y = tonumber(p.y), z = tonumber(p.z) })
            end
        end
    end
    nextId = tonumber(vise.storage.get("next_id")) or 1
    for _, p in ipairs(props) do
        if p.id >= nextId then nextId = p.id + 1 end
    end
    for i, sh in ipairs(SHOPS) do
        table.insert(props, { id = GAME_ID_BASE + i, game = true, t = 3, name = sh[1], kind = sh[2], area = sh[3],
            x = sh[4], y = sh[5], z = sh[6], price = sh[7], rent = sh[8] })
    end
end

local function saveProps()
    local mine = {}
    for _, p in ipairs(props) do
        if not p.game then table.insert(mine, { id = p.id, t = p.t, x = p.x, y = p.y, z = p.z }) end
    end
    vise.storage.set("properties", mine)
    vise.storage.set("next_id", nextId)
end

local function findProp(id)
    for i, p in ipairs(props) do
        if p.id == id then return p, i end
    end
    return nil, nil
end

---------------------------------------------------------------- what you own (story save)

local function encodeOwn()
    local ids = {}
    for id in pairs(own) do table.insert(ids, id) end
    table.sort(ids)
    local parts = {}
    for i, id in ipairs(ids) do parts[i] = tostring(id) end
    local g = {}
    for _, id in ipairs(ids) do
        if (got[id] or 0) > 0 then table.insert(g, id .. ":" .. math.floor(got[id])) end
    end
    return "v=2;own=" .. table.concat(parts, ",") .. ";day=" .. tostring(ownDay or "") .. ";got=" .. table.concat(g, ",")
        .. ";gang=" .. (GG and GG.encode() or "")
end

local function decodeOwn(s)
    own, ownDay, got = {}, nil, {}
    if ctx then ctx.own = own end
    if GG then GG.decode(type(s) == "string" and string.match(s, "gang=([%d:,]*)") or nil) end
    if type(s) ~= "string" then return end
    local gl = string.match(s, "got=([%d:,]*)")
    if gl then
        for id, amt in string.gmatch(gl, "(%d+):(%d+)") do got[tonumber(id)] = tonumber(amt) end
    end
    local list = string.match(s, "own=([%d,]*)")
    if list then
        for id in string.gmatch(list, "%d+") do own[tonumber(id)] = true end
    end
    ownDay = tonumber(string.match(s, "day=(%d+)"))
end

local function storyWrite()
    local s = encodeOwn()
    if not (story.ok and story.gen) then return false, "story save not available (" .. tostring(story.why) .. ")" end
    local ok, done, why = pcall(vise.gameui.save_set, SAVE_NAME, story.gen, s)
    if ok and done then return true, nil end
    return false, tostring(ok and why or done)
end

local function saveOwn(reason)
    local s = encodeOwn()
    vise.storage.set("own_backup", s)
    local ok, why = storyWrite()
    story.dirty = not ok and story.ok == true
    log(string.format("kept (%s): %s; story save %s", reason, s, ok and "set" or ("NOT set: " .. tostring(why))))
end

local function storySync()
    local g = vise.gameui
    if type(g) ~= "table" or type(g.save_get) ~= "function" then
        if story.ok == nil then
            story.ok, story.why, story.settled = false, "vise.gameui.save_get missing", true
            decodeOwn(vise.storage.get("own_backup"))
            log("story save not available (" .. story.why .. "); using the script's own copy: " .. encodeOwn())
        end
        return
    end
    local ok, gen, payload, why = pcall(g.save_get, SAVE_NAME)
    if not ok or type(gen) ~= "number" then
        if story.ok == nil then
            story.ok, story.why, story.settled = false, tostring(ok and payload or gen), true
            decodeOwn(vise.storage.get("own_backup"))
            log("story save not available (" .. story.why .. "); using the script's own copy: " .. encodeOwn())
        end
        return
    end
    if gen ~= story.gen then
        story.gen, story.why, story.settled, story.dirty = gen, why, true, false
        story.ok = why ~= "not_read"
        if why == "not_read" then
            decodeOwn(vise.storage.get("own_backup"))
        else
            decodeOwn(payload)
        end
        S.dayCand, S.dayCandN = nil, 0
        blips.dirty = true
        pr.forId = nil
        log(string.format("story save %d read: %s (%s) -> you own %s", gen, tostring(payload),
            tostring(why or (payload == nil and "this save has no Rent Mod data yet" or "ok")), encodeOwn()))
    end
end

---------------------------------------------------------------- map pins

local function blipsClear()
    for _, id in ipairs(blips.list) do
        local b = buffer.create(4)
        buffer.writei32(b, 0, id)
        pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
    end
    blips.list = {}
    local g = vise.gameui
    for _, h in ipairs(blips.texts) do
        if type(g) == "table" and type(g.text_key_release) == "function" then pcall(g.text_key_release, h) end
    end
    blips.texts = {}
end

local function try(f, ...)
    if type(f) ~= "function" then return nil, "missing" end
    local ok, v, e = pcall(f, ...)
    if ok and type(v) == "number" and v ~= 0 then return v, nil end
    return nil, tostring(ok and e or v)
end

local function makeStyles()
    local gm = vise.gameui and vise.gameui.map
    local row, e1 = try(gm and gm.row_add, "rent_props", { label = "Properties" })
    -- parent set on purpose: with a custom category and no parent, a pin shows only under our own filter row
    -- (docs/ui/map.md), and in v0.1 that kept the pins off Mike's pause map. With the safehouse parent they show
    -- wherever safehouses show, and under "Properties" too if that row is there.
    local sale, e2 = try(gm and gm.style_add, "rent_forsale", { parent = SAFEHOUSE_STYLE, category = row, sprite_color = SALE_COLOUR })
    local mine, e3 = try(gm and gm.style_add, "rent_owned", { parent = SAFEHOUSE_STYLE, category = row, sprite_color = OWNED_COLOUR })
    blips.styles = { sale = sale or SAFEHOUSE_STYLE, own = mine or SAFEHOUSE_STYLE }
    log(string.format("map pins: filter row %s, for-sale style %s, owned style %s", tostring(row or e1),
        sale and string.format("0x%08X", sale) or ("not made (" .. tostring(e2) .. "), stock safehouse pin used"),
        mine and string.format("0x%08X", mine) or ("not made (" .. tostring(e3) .. "), stock safehouse pin used")))
end

local function blipsBuild()
    blipsClear()
    if blips.styles == nil then makeStyles() end
    local g = vise.gameui
    local made, wanted, failed = 0, 0, nil
    for _, p in ipairs(props) do
      local mine = own[p.id] == true
      if mine or not p.game then
        wanted += 1
        local id, err = call("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", mine and blips.styles.own or blips.styles.sale,
            p.x, p.y, p.z)
        if type(id) == "number" then
            table.insert(blips.list, id)
            made += 1
            local text = mine and string.format("Yours: %s, rent %s a day", pname(p), money(rentOf(p)))
                or string.format("For sale: %s, %s", pname(p), money(priceOf(p)))
            local h = try(type(g) == "table" and g.text_key or nil, text)
            if h then
                table.insert(blips.texts, h)
                call("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, h)
            end
        else
            failed = failed or tostring(err or id)
        end
      end
    end
    log(string.format("map pins: %d of %d made%s", made, wanted, failed and (" (failed: " .. failed .. ")") or ""))
end

---------------------------------------------------------------- the game's prompt (from VISE prompt_helpers.luau, MIT)

local PROMPT_DEF = 0x86466347 -- plain press prompt definition in 1.0.2.1
local NO_ENTITY = string.rep("\0", 16)

local function signed(h) return h >= 0x80000000 and h - 0x100000000 or h end

local function promptText(id, text)
    local b = buffer.create(#text + 1)
    buffer.writestring(b, 0, text)
    local ok, err = pcall(vise.native.call, "VISE::_SET_INTERACTION_PROMPT_TEXT", "i32,buf->", id, b)
    return ok, err
end

local function promptRemove()
    if pr.id ~= nil then
        pcall(vise.native.call, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", pr.id)
    end
    pr.id, pr.forId, pr.confirmUntil, pr.wasPressed = nil, nil, 0, false
end

local function promptMake(p, text, at)
    local was = pr.forId
    promptRemove()
    at = at or p
    local ok, id = pcall(vise.native.call, "PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32,v3,h,v3,b,b,i32,b->i32",
        signed(PROMPT_DEF), at.x, at.y, at.z, NO_ENTITY, 0, 0, 0, false, false, 0, false)
    if not ok or type(id) ~= "number" or id == 0 then
        if not pr.failLogged then
            pr.failLogged = true
            log("buy prompt could not be made: " .. tostring(id))
        end
        return false
    end
    local tOk, tErr = promptText(id, text)
    local gOk, gErr = pcall(vise.native.call, "PLAYER::_GRANT_INTERACTION", "i32->", id)
    if not gOk then
        pcall(vise.native.call, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", id)
        if not pr.failLogged then
            pr.failLogged = true
            log("buy prompt could not be shown: " .. tostring(gErr))
        end
        return false
    end
    pr.id, pr.forId, pr.wasPressed = id, p.id, false
    pr.at = { x = at.x, y = at.y, z = at.z }
    pr.checkAt = S.t + 2
    if was ~= p.id then log(string.format("buy prompt for %s made (id %d, words %s)", pname(p), id, tOk and "set" or ("NOT set: " .. tostring(tErr)))) end
    return true
end

local function promptPressed()
    if pr.id == nil then return false end
    local ok, done = pcall(vise.native.call, "PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", pr.id)
    local now = ok and done == true
    local before = pr.wasPressed
    pr.wasPressed = now
    return now and not before
end

local function promptExists()
    if pr.id == nil then return false end
    local ok, valid = pcall(vise.native.call, "PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", pr.id)
    return ok and valid == true
end

---------------------------------------------------------------- buying

local function buyText(p)
    return string.format("BUY %s (%s)", string.upper(pname(p)), money(priceOf(p)))
end

local function buy(p)
    local ty = { price = priceOf(p), rent = rentOf(p) }
    local bal, why = bankAdd(0)
    if not bal then
        tell("Not bought: couldn't read your bank (" .. tostring(why) .. "). Send me vise.log.", 8)
        return
    end
    if bal < ty.price then
        tell(string.format("Not bought: %s costs %s and your bank has %s.", pname(p), money(ty.price), money(bal)), 8)
        return
    end
    local after, why2 = bankAdd(-ty.price)
    log(string.format("buying %s: bank %s -> %s %s", pname(p), money(bal), tostring(after), tostring(why2 or "")))
    if not after or after ~= bal - ty.price then
        if after and after < bal then
            log("money did go down, so it counts as bought")
        else
            tell("Not bought: paying didn't work (" .. tostring(why2 or after) .. "). Send me vise.log.", 8)
            return
        end
    end
    S.bank = after
    own[p.id] = true
    saveOwn("bought " .. pname(p))
    blips.dirty = true
    tell(string.format("You bought %s for %s. Rent of %s goes into your bank every game day at midnight.",
        pname(p), money(ty.price), money(ty.rent)), 10)
end

---------------------------------------------------------------- rent

local function rentTotal()
    local total, n = 0, 0
    for _, p in ipairs(props) do
        if own[p.id] and not (GG and GG.taken[p.id]) then
            total += rentOf(p)
            n += 1
        end
    end
    return total, n
end

-- v0.4: selling (Mike, 15:35: "50% is fine to start with")
local SELL_SHARE = 0.5
local function sellValue(p) return math.floor(priceOf(p) * SELL_SHARE) end
local function sell(p)
    if not own[p.id] then return false end
    local v = sellValue(p)
    local bal = bankAdd(0)
    local after, why = bankAdd(v)
    if not after then
        tell("Not sold: paying you didn't work (" .. tostring(why) .. "). Send me vise.log.", 8)
        return false
    end
    log(string.format("sold %s for %s: bank %s -> %s (it had paid %s in rent)", pname(p), money(v),
        bal and money(bal) or "?", money(after), money(got[p.id] or 0)))
    S.bank = after
    own[p.id], got[p.id] = nil, nil
    saveOwn("sold " .. pname(p))
    blips.dirty = true
    tell(string.format("You sold %s for %s.", pname(p), money(v)), 8)
    return true
end
-- Map waypoint: HUD::_SET_NEW_WAYPOINT_AT_COORD "f32,f32,f32,i32->" as VISE's lib\vise_helpers.luau
-- set_new_waypoint_at_coord does it (unpacked floats, flags 0); checked with MAP::IS_WAYPOINT_ACTIVE (verified ->b).
local function waypoint(p)
    local _, e = call("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", p.x, p.y, p.z or 0, 0)
    local on = call("MAP::IS_WAYPOINT_ACTIVE", "->b")
    log(string.format("waypoint for %s: %s (waypoint on: %s)", pname(p), e and ("FAILED " .. tostring(e)) or "set", tostring(on)))
    if e then tell("Couldn't set the waypoint. Send me vise.log.", 6) return false end
    tell("Waypoint set: " .. pname(p) .. ".", 4)
    return true
end

local function payRent(d)
    local total, n = rentTotal()
    local old = ownDay
    ownDay = d
    S.dayCand, S.dayCandN = nil, 0
    if total > 0 then
        local before = bankAdd(0)
        local after, why = bankAdd(total)
        if not after then
            ownDay = old -- try again next second
            tell("Rent day: paying the rent failed (" .. tostring(why) .. "). Send me vise.log.", 8)
            return
        end
        S.bank = after
        for _, p in ipairs(props) do
            if own[p.id] and not (GG and GG.taken[p.id]) then got[p.id] = (got[p.id] or 0) + rentOf(p) end
        end
        log(string.format("rent day %d: %s from %d properties, bank %s -> %s", d, money(total), n,
            before and money(before) or "?", money(after)))
        tell(string.format("Rent day: %s from %d %s went into your bank.", money(total), n,
            n == 1 and "property" or "properties"), 10)
    else
        log(string.format("new game day %d, nothing owned, no rent", d))
    end
    saveOwn("rent day " .. d)
    if GG then
        local okG, eG = pcall(GG.rentDay)
        if not okG then log("gangs: rent day error: " .. tostring(eG)) end
    end
end

local function rentStep()
    if not story.settled then return end
    local d = call("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32")
    if type(d) ~= "number" or d < 1 or d > 31 then return end
    if ownDay == nil then
        ownDay = d
        saveOwn("first look at the game day")
    elseif d ~= ownDay then
        -- the same new day 3 checks (3 s) in a row, so a save that is still loading can't trigger it
        if S.dayCand == d then S.dayCandN += 1 else S.dayCand, S.dayCandN = d, 1 end
        if S.dayCandN >= 3 then payRent(d) end
    else
        S.dayCand, S.dayCandN = nil, 0
    end
end

---------------------------------------------------------------- building scan
-- INTERIOR::GET_INTERIOR_AT_COORDS "v3->i32" (0xA3B96F8F322C9361, VISE docs/re-deep/interiors-props-timecycles-1.0.2.1.md:
-- "live", takes a packed Vector3, answers an interior id, 0 for none). Not tried on Mike's PC before v0.2.
-- A grid of points around you is asked one by one; points inside the same building answer the same id. Each
-- building found becomes one property at the middle of its points. Buildings the game lets you go into are found;
-- ones you can't go into (most houses) are not.

local function scanStart()
    if scan.active then tell("Scan already running.", 3) return end
    if S.pos == nil then return end
    scan.active, scan.k = true, 0
    scan.m = math.floor(2 * SCAN_RADIUS / SCAN_STEP) + 1
    scan.cx, scan.cy, scan.z = S.pos.x, S.pos.y, S.pos.z
    scan.hits = {}
    scan.err = nil
    tell("Scanning " .. SCAN_RADIUS .. " m around you for buildings you can go into...", 4)
    log(string.format("scan started at %.1f, %.1f, %.1f (%d m, every %d m)", scan.cx, scan.cy, scan.z, SCAN_RADIUS, SCAN_STEP))
end

local function scanFinish()
    scan.active = false
    if scan.err then
        tell("Scan failed: the game didn't answer the building check. Send me vise.log.", 8)
        log("scan failed: " .. tostring(scan.err))
        return
    end
    local found, added, skipped = 0, {}, 0
    local list = {}
    for iid, h in pairs(scan.hits) do table.insert(list, { iid = iid, h = h }) end
    table.sort(list, function(a, b) return a.h.n > b.h.n end)
    for _, e in ipairs(list) do
        local h = e.h
        found += 1
        local x, y = h.sx / h.n, h.sy / h.n
        local area = h.n * SCAN_STEP * SCAN_STEP
        local close = false
        for _, q in ipairs(props) do
            local dx, dy = q.x - x, q.y - y
            if math.sqrt(dx * dx + dy * dy) <= SCAN_SKIP_NEAR then close = true break end
        end
        if close then
            skipped += 1
            log(string.format("scan: building %d (%.0f m2) at %.1f, %.1f already has a property near it", e.iid, area, x, y))
        else
            local t = area <= SCAN_SHOP_AREA and 3 or 4
            local np = { id = nextId, t = t, x = x, y = y, z = scan.z }
            nextId += 1
            table.insert(props, np)
            table.insert(added, np.id)
            log(string.format("scan: building %d (%.0f m2) -> %s at %.1f, %.1f, %.1f", e.iid, area, pname(np), x, y, scan.z))
        end
    end
    if #added > 0 then
        saveProps()
        blips.dirty = true
        pr.forId = nil
        scan.last = added
    end
    log(string.format("scan done: %d buildings found, %d added, %d already marked", found, #added, skipped))
    if found == 0 then
        tell("Scan found no buildings you can go into around here.", 6)
    else
        tell(string.format("Scan found %d %s: %d added for sale, %d already marked. Ctrl+Backspace twice takes them back.",
            found, found == 1 and "building" or "buildings", #added, skipped), 8)
    end
end

local function scanStep()
    if not scan.active then return end
    local m = scan.m
    local total = m * m
    local done = 0
    while done < SCAN_PER_TICK and scan.k < total do
        local k = scan.k
        scan.k += 1
        local ox = (k % m) * SCAN_STEP - SCAN_RADIUS
        local oy = (k // m) * SCAN_STEP - SCAN_RADIUS
        if ox * ox + oy * oy <= SCAN_RADIUS * SCAN_RADIUS then
            done += 1
            local x, y = scan.cx + ox, scan.cy + oy
            local iid, err = call("INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, scan.z + 1.5)
            if iid == nil and err ~= nil then
                scan.err = err
                scan.k = total
                break
            end
            if type(iid) == "number" and iid ~= 0 then
                local h = scan.hits[iid]
                if h == nil then h = { n = 0, sx = 0, sy = 0 } scan.hits[iid] = h end
                h.n += 1
                h.sx += x
                h.sy += y
            end
        end
    end
    if scan.k >= total then scanFinish() end
end

local function scanUndo()
    if scan.last == nil or #scan.last == 0 then
        tell("Nothing to take back: no scan added anything since the game started.", 4)
        return
    end
    if S.t >= scan.undoAsk then
        scan.undoAsk = S.t + 4
        tell(string.format("Take back the %d places the last scan added? Ctrl+Backspace again to confirm.", #scan.last), 4)
        return
    end
    scan.undoAsk = 0
    local gone, kept = 0, 0
    for _, id in ipairs(scan.last) do
        local _, i = findProp(id)
        if i then
            if own[id] then
                kept += 1
            else
                table.remove(props, i)
                gone += 1
            end
        end
    end
    scan.last = nil
    saveProps()
    blips.dirty = true
    pr.forId = nil
    tell(string.format("Took back %d places from the last scan%s.", gone, kept > 0 and (" (kept " .. kept .. " you own)") or ""), 5)
    log(string.format("scan undo: removed %d, kept %d owned", gone, kept))
end

---------------------------------------------------------------- editor

local function nearest()
    if S.pos == nil then return nil, nil end
    local best, bd = nil, nil
    for _, p in ipairs(props) do
        local dx, dy, dz = p.x - S.pos.x, p.y - S.pos.y, p.z - S.pos.z
        -- game shops: across the ground only, so a rooftop bar can be bought from the street below
        local d = p.game and math.sqrt(dx * dx + dy * dy) or math.sqrt(dx * dx + dy * dy + dz * dz)
        if bd == nil or d < bd then best, bd = p, d end
    end
    return best, bd
end

local function editorStep()
    if not S.editor or S.out then return end
    local p, d = S.near, S.nearDist
    local here = p ~= nil and d ~= nil and d <= EDIT_NEAR
    local ctrl = vise.input.is_down("CTRL")
    if vise.input.just_pressed("F8") and not vise.input.is_down("SHIFT") and not ctrl then
        if here and p.game then
            tell(string.format("%s is one of the game's shops (%s). Its price comes from its area.", pname(p), about(p)), 5)
        elseif here then
            p.t = p.t % #TYPES + 1
            saveProps()
            blips.dirty = true
            pr.forId = nil
            tell(string.format("Now %s: %s, rent %s a day. F8 again for the next type.", pname(p),
                money(TYPES[p.t].price), money(TYPES[p.t].rent)), 6)
            log(string.format("editor: property %d type -> %s", p.id, TYPES[p.t].name))
        else
            local np = { id = nextId, t = 1, x = S.pos.x, y = S.pos.y, z = S.pos.z }
            nextId += 1
            table.insert(props, np)
            saveProps()
            blips.dirty = true
            tell(string.format("Marked %s here (%s, rent %s a day). F8 again changes its type.", pname(np),
                money(TYPES[1].price), money(TYPES[1].rent)), 6)
            log(string.format("editor: marked property %d at %.2f, %.2f, %.2f", np.id, np.x, np.y, np.z))
        end
    end
    if vise.input.just_pressed("F8") and ctrl and not vise.input.is_down("SHIFT") then scanStart() end
    if vise.input.just_pressed("BACKSPACE") and ctrl then scanUndo() end
    if vise.input.just_pressed("BACKSPACE") and not ctrl then
        if not here then
            tell("No property within " .. EDIT_NEAR .. " m to remove.", 4)
        elseif p.game then
            tell(pname(p) .. " is one of the game's shops and stays on the list.", 4)
        elseif S.delAsk == p.id and S.t - (S.delAskAt or 0) < 4 then
            local _, i = findProp(p.id)
            if i then table.remove(props, i) end
            local wasOwned = own[p.id]
            own[p.id] = nil
            saveProps()
            if wasOwned then saveOwn("removed " .. pname(p)) end
            blips.dirty = true
            pr.forId = nil
            S.delAsk = nil
            tell("Removed " .. pname(p) .. ".", 4)
            log(string.format("editor: removed property %d", p.id))
        else
            S.delAsk, S.delAskAt = p.id, S.t
            tell("Remove " .. pname(p) .. "? Press Backspace again to confirm.", 4)
        end
    end
end

---------------------------------------------------------------- phone tile and card

local function phoneStep()
    local g = vise.gameui
    if type(g) ~= "table" or type(g.phone) ~= "table" then return end
    if not phone.tried then
        phone.tried = true
        local okK, key, kerr = pcall(g.picture_load, "rent/icon.png", "rent_icon")
        log("phone icon load " .. tostring(okK) .. " " .. tostring(key) .. " " .. tostring(kerr))
        if okK and type(key) == "string" then
            local okT, id, terr = pcall(g.phone.app_add, "rentmod", "Properties", key)
            log("phone tile add " .. tostring(okT) .. " " .. tostring(id) .. " " .. tostring(terr))
            if okT and type(id) == "number" then phone.id = id end
        end
    end
    local out = phoneOpen()
    if phone.id ~= nil and out then
        local ok, opened = pcall(g.phone.app_poll, phone.id)
        if ok and opened == phone.id then
            phone.open = true
            log("Properties app opened")
        end
    end
    if not out then phone.open = false end
    if phone.open and not (RP and RP.detail) and (vise.input.just_pressed("BACKSPACE") or vise.input.pad_just_pressed("B")) then
        phone.open = false
    end
end

-- What the app can sell right now: properties for sale within BUY_NEAR across the ground, nearest first.
local function buyList()
    local list = {}
    if S.pos == nil then return list end
    for _, p in ipairs(props) do
        if not own[p.id] then
            local dx, dy = p.x - S.pos.x, p.y - S.pos.y
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist <= BUY_NEAR then table.insert(list, { p = p, d = dist }) end
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    while #list > 6 do table.remove(list) end
    return list
end

-- v0.3c/d: while the Properties card is open, the phone's own up / down / left / right / select / X are switched off every tick, so Up / Down
-- only move our list (the disc golf app does the same: PAD::DISABLE_CONTROL_ACTION 0xF863094301664992 i32,u32,b->,
-- groups 0 and 2). The first few presses log which of these names the game saw (PAD::IS_CONTROL_JUST_PRESSED
-- 0xE224B6D0A7FBE8EF i32,u32->b), checked before switching off. Back (B / Backspace) stays on, so the phone still closes.
phone.CTL_NAMES = { "INPUT_CELLPHONE_UP", "INPUT_CELLPHONE_DOWN", "INPUT_CELLPHONE_SELECT",
    "INPUT_CELLPHONE_SCROLL_FORWARD", "INPUT_CELLPHONE_SCROLL_BACKWARD", "INPUT_FRONTEND_UP", "INPUT_FRONTEND_DOWN",
    "INPUT_FRONTEND_ACCEPT", "INPUT_GAME_MENU_UP", "INPUT_GAME_MENU_DOWN", "INPUT_GAME_MENU_ACCEPT",
    -- v0.3d: left / right moved the phone, and pad X opened its notifications (Mike, 15:28)
    "INPUT_CELLPHONE_LEFT", "INPUT_CELLPHONE_RIGHT", "INPUT_FRONTEND_LEFT", "INPUT_FRONTEND_RIGHT",
    "INPUT_GAME_MENU_LEFT", "INPUT_GAME_MENU_RIGHT", "INPUT_CELLPHONE_OPTION", "INPUT_CELLPHONE_EXTRA_OPTION",
    "INPUT_FRONTEND_X", "INPUT_FRONTEND_Y", "INPUT_GAME_MENU_OPTION", "INPUT_GAME_MENU_EXTRA_OPTION",
    "INPUT_GAME_MENU_TAB_LEFT", "INPUT_GAME_MENU_TAB_RIGHT", "INPUT_CELLPHONE_SCROLL_LEFT",
    "INPUT_CELLPHONE_SCROLL_RIGHT" }
local function appControlsOff()
    if not phone.open then return end
    if not phone.ctl then
        phone.ctl = {}
        for _, n in ipairs(phone.CTL_NAMES) do table.insert(phone.ctl, { n, vise.joaat(n) }) end
    end
    local pressed = vise.input.just_pressed("UP") or vise.input.just_pressed("DOWN") or vise.input.just_pressed("RETURN")
        or vise.input.pad_just_pressed("DPAD_UP") or vise.input.pad_just_pressed("DPAD_DOWN") or vise.input.pad_just_pressed("X")
    if pressed and (phone.ctlLogs or 0) < 8 then
        phone.ctlLogs = (phone.ctlLogs or 0) + 1
        local seen = {}
        for _, c in ipairs(phone.ctl) do
            for _, gp in ipairs({ 0, 2 }) do
                if call("0xE224B6D0A7FBE8EF", "i32,u32->b", gp, c[2]) == true then
                    table.insert(seen, c[1] .. " (group " .. gp .. ")"); break
                end
            end
        end
        log("app key press; the game saw: " .. (#seen > 0 and table.concat(seen, ", ") or "none of the known names"))
    end
    if RP and RP.detail and not phone.backCtl then
        phone.backCtl = {}
        for _, n in ipairs({ "INPUT_CELLPHONE_CANCEL", "INPUT_FRONTEND_CANCEL", "INPUT_GAME_MENU_CANCEL" }) do
            table.insert(phone.backCtl, { n, vise.joaat(n) })
        end
    end
    local lists = { phone.ctl }
    if RP and RP.detail then table.insert(lists, phone.backCtl) end
    for _, cl in ipairs(lists) do
    for _, c in ipairs(cl) do
        for _, gp in ipairs({ 0, 2 }) do
            local _, e = call("0xF863094301664992", "i32,u32,b->", gp, c[2], true)
            if e and not phone.ctlErr then
                phone.ctlErr = true
                log("switching off the phone's own keys FAILED: " .. tostring(e))
            end
        end
    end
    end
end

local function appBuyStep()
    if not phone.open then
        S.buyList, S.sel, S.buyAsk = nil, 1, nil
        return
    end
    local list = buyList()
    S.buyList = list
    S.sel = math.clamp(S.sel or 1, 1, math.max(1, #list))
    if #list == 0 then S.buyAsk = nil return end
    local ud = (vise.input.just_pressed("DOWN") or vise.input.pad_just_pressed("DPAD_DOWN")) and 1
        or ((vise.input.just_pressed("UP") or vise.input.pad_just_pressed("DPAD_UP")) and -1 or 0)
    if ud ~= 0 then
        S.sel = (S.sel - 1 + ud) % #list + 1
        S.buyAsk = nil
    end
    local p = list[S.sel].p
    if vise.input.just_pressed("RETURN") or vise.input.pad_just_pressed("X") then
        if S.buyAsk and S.buyAsk.id == p.id and S.t < S.buyAsk.untilT then
            S.buyAsk = nil
            buy(p)
        else
            S.buyAsk = { id = p.id, untilT = S.t + CONFIRM_SECONDS }
            tell(string.format("%s (%s): %s, rent %s a day. Press Enter / X again to buy (bank only).", pname(p),
                about(p), money(priceOf(p)), money(rentOf(p))), CONFIRM_SECONDS)
        end
    end
    if S.buyAsk and S.t >= S.buyAsk.untilT then S.buyAsk = nil end
end

local function cardLines()
    local total, n = rentTotal()
    local lines = {
        { "PROPERTIES", 1, 0.85, 0.2 },
        { string.format("Bank: %s", S.bank and money(S.bank) or "?"), 1, 1, 1 },
        { string.format("You own %d. Rent: %s a game day.", n, money(total)), 1, 1, 1 },
        { "Rent is paid at midnight, game time.", 0.7, 0.75, 0.8 },
        { "", 1, 1, 1 },
    }
    local shown = 0
    for _, p in ipairs(props) do
        if own[p.id] then
            if shown >= 8 then
                table.insert(lines, { string.format("... and %d more of yours", n - shown), 0.7, 0.75, 0.8 })
                break
            end
            table.insert(lines, { string.format("%s: %s a day", pname(p), money(rentOf(p))), 0.45, 0.7, 1 })
            shown += 1
        end
    end
    table.insert(lines, { "", 1, 1, 1 })
    local list = S.buyList or {}
    if #list > 0 then
        table.insert(lines, { "For sale here:", 1, 0.85, 0.2 })
        for k, e in ipairs(list) do
            local p = e.p
            local picked = k == (S.sel or 1)
            local asked = picked and S.buyAsk ~= nil and S.buyAsk.id == p.id
            table.insert(lines, { string.format("%s%s, %s", picked and "> " or "   ", pname(p), money(priceOf(p))),
                picked and 1 or 0.45, 1, picked and 0.4 or 0.55 })
            if picked then
                table.insert(lines, { string.format("   %s, rent %s a day", about(p), money(rentOf(p))), 0.7, 0.75, 0.8 })
            end
            if asked then table.insert(lines, { "   Press Enter / X again to buy", 1, 0.85, 0.2 }) end
        end
        table.insert(lines, { "Up / Down: pick   Enter / X: buy (twice)", 0.7, 0.75, 0.8 })
    elseif S.pos then
        local near = {}
        for _, p in ipairs(props) do
            if not own[p.id] then
                local dx, dy = p.x - S.pos.x, p.y - S.pos.y
                table.insert(near, { p = p, d = math.sqrt(dx * dx + dy * dy) })
            end
        end
        table.sort(near, function(a, b) return a.d < b.d end)
        table.insert(lines, { string.format("Nothing for sale within %d m. Nearest:", BUY_NEAR), 1, 0.85, 0.2 })
        for k = 1, math.min(4, #near) do
            local p, dist = near[k].p, near[k].d
            table.insert(lines, { string.format("%s, %s", pname(p), money(priceOf(p))), 0.45, 1, 0.55 })
            table.insert(lines, { string.format("   %s, %s", about(p),
                dist < 1000 and string.format("%.0f m", dist) or string.format("%.1f km", dist / 1000)), 0.7, 0.75, 0.8 })
        end
        table.insert(lines, { "Go there and open this app to buy.", 0.7, 0.75, 0.8 })
    end
    table.insert(lines, { "B / Backspace: close", 0.7, 0.75, 0.8 })
    return lines
end

---------------------------------------------------------------- main

loadProps()
-- v0.4: the Properties app on the phone's own screen (lib\rent_phone.luau)
do
    local okR, mod = pcall(require, "rent_phone")
    RP = (okR and type(mod) == "table") and mod or nil
    log("phone pages (lib\\rent_phone.luau): " .. (RP and "loaded" or ("FAILED " .. tostring(mod))))
end
ctx = { call = call, log = log, S = S, props = props, own = own, money = money, pname = pname, about = about,
    priceOf = priceOf, rentOf = rentOf, rentTotal = rentTotal, sellValue = sellValue, sell = sell, buy = buy,
    waypoint = waypoint, findProp = findProp, BUY_NEAR = BUY_NEAR, CONFIRM = CONFIRM_SECONDS, addr = addrOf,
    got = function(id) return got[id] or 0 end,
    ownCount = function() local n = 0 for _ in pairs(own) do n += 1 end return n end }
-- TEST ONLY (Mike, 16:40: "make it so I own whatever is closest to me for this test"): rent_test.luau sends
-- "rent:test_give" (nearest shop or business you don't own becomes yours, free) or "rent:test_take" (nearest one
-- you own goes back, no money either way). Handled in the tick, which saves it like a real purchase.
vise.events.on("rent:test_give", function() S.testReq = "give" end)
vise.events.on("rent:test_take", function() S.testReq = "take" end)
vise.events.on("rent:test_takeover", function() S.testReq = "takeover" end)
vise.events.on("rent:test_clear", function() S.testReq = "clear" end)
local function testGiftStep()
    local what = S.testReq
    if not what or not S.pos then return end
    S.testReq = nil
    if what == "takeover" or what == "clear" then
        if not GG then tell("Test: gangs library not loaded.", 4) return end
        local best, bd = nil, math.huge
        for _, p in ipairs(props) do
            local ok = p.game and own[p.id] and ((what == "takeover") == (GG.taken[p.id] == nil))
            if ok then
                local d = (p.x - S.pos.x) ^ 2 + (p.y - S.pos.y) ^ 2
                if d < bd then best, bd = p, d end
            end
        end
        if not best then tell("Test: no owned shop to " .. (what == "takeover" and "take over" or "clear") .. ".", 5) return end
        if what == "takeover" then
            GG.start(best, "TEST")
            tell("Test: a gang has taken over " .. pname(best) .. ".", 5)
        else
            GG.clear(best.id, "TEST")
            tell("Test: takeover of " .. pname(best) .. " cleared.", 5)
        end
        return
    end
    local best, bd = nil, math.huge
    for _, p in ipairs(props) do
        local mine = own[p.id] == true
        if p.game and ((what == "give" and not mine) or (what == "take" and mine)) then
            local d = (p.x - S.pos.x) ^ 2 + (p.y - S.pos.y) ^ 2
            if d < bd then best, bd = p, d end
        end
    end
    if not best then tell("Test: nothing to " .. what .. ".", 4) return end
    if what == "give" then own[best.id] = true else own[best.id], got[best.id] = nil, nil end
    saveOwn("TEST " .. what .. " " .. pname(best))
    blips.dirty = true
    tell(string.format("Test: %s %s (free).", what == "give" and "you now own" or "gave back", pname(best)), 6)
end

-- v0.6: gang takeovers
local hideoutStyle = nil
local function blipAdd(x, y, z, text, quiet)
    if hideoutStyle == nil then
        local gm = vise.gameui and vise.gameui.map
        hideoutStyle = try(gm and gm.style_add, "rent_hideout", { parent = SAFEHOUSE_STYLE, sprite_color = 0xE03C3C }) or SAFEHOUSE_STYLE
    end
    local id = call("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", hideoutStyle, x, y, z)
    if type(id) ~= "number" then log("gangs: hideout pin not made") return nil end
    if not quiet then -- member pins are remade every 2 s: no text, so no game text labels pile up
        local h = try(vise.gameui and vise.gameui.text_key or nil, text)
        if h then call("MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, h) end
    end
    if not quiet then log("gangs: hideout pin made: " .. text) end
    return id
end
local function blipRemove(id)
    local b = buffer.create(4)
    buffer.writei32(b, 0, id)
    pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
end
do
    local okG, mod = pcall(require, "rent_gangs")
    GG = (okG and type(mod) == "table") and mod or nil
    log("gangs (lib\\rent_gangs.luau): " .. (GG and "loaded" or ("FAILED " .. tostring(mod))))
end
ctx.tell, ctx.save, ctx.blipAdd, ctx.blipRemove = tell, saveOwn, blipAdd, blipRemove
ctx.pastDue = function(p) return GG ~= nil and GG.taken[p.id] ~= nil end
-- addresses for every property now, then the street map is let go (it is big; Mike's log showed the Luau heap
-- near its 8 MB budget, 16:43). A house marked later loads it again for a moment.
ST.state = "start" -- addresses are worked out over the first ticks (streetsStep)

log(string.format("v1.0 loaded: %d properties (%d of them the game's own shops)", #props, #SHOPS))

vise.on_tick(function(dt)
    S.t += (dt or 0)
    storySync()
    if S.t < START_DELAY then return end
    local fadedIn = call("CAMERA::IS_SCREEN_FADED_IN", "->b")
    S.faded = fadedIn == false
    if S.faded then return end

    if not S.ready then
        local b, why = bankAdd(0)
        if not b then
            if not S.notReadyLogged and S.t > START_DELAY + 30 then
                S.notReadyLogged = true
                log("bank not readable yet: " .. tostring(why))
            end
            return
        end
        S.ready, S.bank = true, b
        log(string.format("ready: bank %s, %d properties marked, you own %s", money(b), #props, encodeOwn()))
    end

    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ped then
        local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
        if type(x) == "number" then S.pos = { x = x, y = y, z = z } end
    end
    S.near, S.nearDist = nearest()
    local out = phoneOpen()
    S.out = out

    -- editor on / off
    if vise.input.just_pressed("F8") and vise.input.is_down("SHIFT") and not out then
        S.editor = not S.editor
        tell(S.editor and "Property editor open. F8: mark / change type. Ctrl+F8: scan for shops. Shift+F8: close."
            or "Property editor closed.", 5)
    end
    local okE, errE = pcall(editorStep)
    if not okE then log("editor error: " .. tostring(errE)) end
    local okS, errS = pcall(scanStep)
    if not okS then
        scan.active = false
        log("scan error: " .. tostring(errS))
        tell("Scan stopped by an error. Send me vise.log.", 6)
    end

    local p, d = S.near, S.nearDist
    if pr.id ~= nil then promptRemove() end
    -- once a second: rent, story save retry, bank for the card
    if S.t >= S.nextSecond then
        S.nextSecond = S.t + 1
        local okR, errR = pcall(rentStep)
        if not okR then log("rent error: " .. tostring(errR)) end
        if story.dirty then
            local ok = storyWrite()
            if ok then
                story.dirty = false
                log("story save set (retry): " .. encodeOwn())
            end
        end
        if phone.open then S.bank = bankAdd(0) or S.bank end
    end

    if blips.dirty then
        blips.dirty = false
        local okB, errB = pcall(blipsBuild)
        if not okB then log("map pins error: " .. tostring(errB)) end
    end

    local okP, errP = pcall(phoneStep)
    if not okP and not S.phoneErr then
        S.phoneErr = true
        log("phone error: " .. tostring(errP))
    end
    local okC, errC = pcall(appControlsOff)
    if not okC and not S.ctlErr then
        S.ctlErr = true
        log("app keys error: " .. tostring(errC))
    end
    local okSt, eSt = pcall(streetsStep)
    if not okSt and not S.stErr then S.stErr = true log("streets error: " .. tostring(eSt)) end
    pcall(testGiftStep)
    if GG then
        local okG, eG = pcall(GG.step, ctx, dt)
        if not okG and not S.gangErr then S.gangErr = true log("gangs error: " .. tostring(eG)) end
    end
    if RP then
        if phone.open then
            local okI, errI = pcall(RP.input, ctx)
            if not okI and not S.inErr then S.inErr = true log("app input error: " .. tostring(errI)) end
        end
        if not phone.open then RP.detail, RP.ask = nil, nil end
        local okD, errD = pcall(RP.screenStep, ctx, ped, phone.open)
        if not okD and not S.drawErr then S.drawErr = true log("app drawing error: " .. tostring(errD)) end
    else
        local okB, errB = pcall(appBuyStep)
        if not okB and not S.buyErr then
            S.buyErr = true
            log("app buy error: " .. tostring(errB))
        end
    end

    -- what the HUD shows (the HUD callback can't call natives)
    S.card = (phone.open and not (RP and RP.live)) and cardLines() or nil
    -- messages in the game's bold font, big in the middle; the "is yours" line smaller, lower down
    S.bigShown = false
    if RP then
        local items, y = {}, 0.40
        if S.msg and S.t < S.msgUntil then table.insert(items, { S.msg, 0.032, { 1, 1, 1 } }) end
        local okT, shown = true, false
        if #items > 0 then okT, shown = pcall(RP.bigText, ctx, items, y) end
        local shown2 = false
        if S.infoLine and not (S.msg and S.t < S.msgUntil) then
            local okI2, s2 = pcall(RP.bigText, ctx, { { S.infoLine, 0.022, { 1, 0.85, 0.2 } } }, 0.80)
            shown2 = okI2 and s2 == true
        end
        S.bigShown = (okT and shown == true) or shown2
    end
    S.infoLine = nil
    if not S.editor and p ~= nil and d ~= nil and d <= INFO_NEAR and own[p.id] then
        S.infoLine = string.format("%s is yours. Rent: %s every game day.", pname(p), money(rentOf(p)))
    end
    if S.editor then
        local lines = {
            "PROPERTY EDITOR   (Shift+F8: close)",
            "F8: mark a property where you stand (at the front door)",
            "F8 at a marked one: change its type      Backspace twice: remove it",
            "Ctrl+F8: scan " .. SCAN_RADIUS .. " m around you for shops and businesses",
            "Ctrl+Backspace twice: take back what the last scan added",
        }
        if scan.active then
            table.insert(lines, string.format("Scanning... %d%%", math.floor(100 * scan.k / math.max(1, scan.m * scan.m))))
        end
        if p ~= nil and d ~= nil and d <= EDIT_NEAR then
            table.insert(lines, string.format("Here: %s (%s), %.0f m away", pname(p), own[p.id] and "yours" or "for sale", d))
        else
            table.insert(lines, "Nothing marked within " .. EDIT_NEAR .. " m")
        end
        for _, ty in ipairs(TYPES) do
            table.insert(lines, string.format("  %s: %s, rent %s a day", ty.name, money(ty.price), money(ty.rent)))
        end
        S.editorLines = lines
    else
        S.editorLines = nil
    end
end)

vise.ui.on_hud(function()
    local ok, w, h = pcall(vise.ui.viewport_size)
    if ok and type(w) == "number" then S.view.w, S.view.h = w, h end
    local W, H = S.view.w, S.view.h
    pcall(function()
        if S.editorLines then
            local x, y = 40, 180
            vise.ui.draw_rect(x, y, 620, 20 + #S.editorLines * 26, 0, 0, 0, 0.7, 8)
            for i, s in ipairs(S.editorLines) do
                local r, g, b = 1, 1, 1
                if i == 1 then r, g, b = 1, 0.85, 0.2 end
                vise.ui.draw_text(x + 16, y + 10 + (i - 1) * 26, s, r, g, b, 1)
            end
        end
        if S.card then
            local x, y = PHONE_RECT.x * W, PHONE_RECT.y * H
            local cw, ch = PHONE_RECT.w * W, PHONE_RECT.h * H
            vise.ui.draw_rect(x, y, cw, ch, 0.04, 0.07, 0.14, 0.96, 12)
            vise.ui.push_clip_rect(x, y, cw, ch)
            for i, l in ipairs(S.card) do
                vise.ui.draw_text(x + 18, y + 18 + (i - 1) * 26, l[1], l[2], l[3], l[4], 1)
            end
            vise.ui.pop_clip_rect()
        end
        local line = nil
        if not S.bigShown then
            if S.msg and S.t < S.msgUntil then line = S.msg elseif S.infoLine then line = S.infoLine end
        end
        if line then
            local tw = #line * 9 + 40
            vise.ui.draw_rect(W / 2 - tw / 2, H - 140, tw, 44, 0, 0, 0, 0.7, 8)
            vise.ui.draw_text(W / 2 - tw / 2 + 20, H - 128, line, 1, 0.85, 0.2, 1)
        end
    end)
end)

vise.on_unload(function(reason)
    if reason == "shutdown" then return end
    pcall(promptRemove)
    pcall(blipsClear)
    if RP then pcall(RP.giveBack, ctx) end
    if GG then pcall(GG.unload) end
    if phone.id ~= nil then
        pcall(vise.gameui.phone.app_remove, phone.id)
    end
end)
