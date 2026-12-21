-- Rent mod: gang takeovers (Vodka\scripts\lib\rent_gangs.luau). rent_mod.luau loads this with require() and calls
-- M.step(ctx, dt) every tick. Design (Mike, 15:35, 16:33-16:43):
--   * Rarely (5% a game day, one at a time) a gang takes over one of your shops or businesses (never a house).
--     It pays no rent and shows PAST DUE in the Properties app.
--   * Two armed gang members stand outside it. Coming close: "<gang> have taken over <shop>. Take them out."
--     Within 8 m they attack.
--   * When they're down (first time only): "The gang members are down. Loot them to find out who is taking over
--     your property." A LOOT prompt at a body reveals the gang's hideout (map pin + waypoint).
--   * The hideout is the nearest of the game's own gang hideouts (map pins "Gang Hideout", rent-pins-1.txt).
--     One boss (the gang's leader model) is added to the gang already living there; taking him out (dead or
--     incapacitated) brings the rent back. The game's own gang members there stay as they are (Mike 17:21).
-- Stages, kept in the story save by rent_mod ("gang=id:hideout:stage"):
--   1 taken (guards at the shop)   2 guards beaten, not looted yet   3 hideout revealed
-- Peds: VISE's npc_director (VISE::_CREATE_PED, LO_GANG_RIFLE loadout, TASK::TASK_COMBAT_PED); proven in rent test G1.
local NpcDirector = require("npc_director")

local M = {}

M.CHANCE = 0.05          -- chance a game day that a takeover starts (when none is going on)
M.GUARD_NEAR = 8         -- metres: guards attack
M.WARN_NEAR = 45         -- metres: the "taken over" message
M.SPAWN_NEAR = 150       -- metres: guards / members appear
M.DESPAWN_FAR = 280      -- metres: living ones are taken away (they come back next time)
M.HIDEOUT_FIGHT = 40     -- metres: hideout members attack
M.LOOT_NEAR = 2.5        -- metres: the LOOT prompt
M.LOADOUT = "LO_GANG_RIFLE"

M.HIDEOUTS = {
    { name = "Kingfishers", x = -1435.6, y = -1346.0, z = 15.0,
      guard = "g_m_m_kingfishers_grd_00", member = "g_m_m_kingfishers_00", leader = "g_m_m_kingfishers_ldr_00" },
    { name = "Polilla Negra", x = 107.8, y = 351.1, z = 7.5,
      guard = "g_m_m_polillanegra_grd_00", member = "g_m_m_polillanegra_00", leader = "g_m_m_polillanegra_ldr_00" },
    { name = "M7 Mara", x = -6336.4, y = 3281.0, z = 5.8,
      guard = "g_m_m_m7mara_grd_00", member = "g_m_m_m7mara_00", leader = "g_m_m_m7mara_ldr_00" },
}

M.taken = {} -- [property id] = { h = hideout index, stage = 1..3 }

-- The game's own gang members (every g_m_m_* ped model in the game files, vicerpf find, 16:36). While a hideout is
-- active, the game may not spawn any of them within BLOCK_NEAR of it (Mike 17:11: "about 15 gang members"), so only
-- ours are there. VISE spawn filter (vise.spawn.on_ped): requests from the game ("game_hook") are checked; our own
-- (VISE::_CREATE_PED, "vise_native") always pass.
M.BLOCK_NEAR = 200
M.BLOCK_GAME_GANGS = false -- off since Mike 17:21 (the hideout keeps its own gang; we add one boss); code kept
M.GANG_MODELS = {
    "g_m_m_cashcity_00", "g_m_m_cmp_ccart_00", "g_m_m_cmp_ccart_grd_00", "g_m_m_cmp_chop_00",
    "g_m_m_cmp_chop_grd_00", "g_m_m_cmp_cmush_00", "g_m_m_cmp_cmush_grd_00", "g_m_m_cmp_drgkp_grd_00",
    "g_m_m_cmp_ectsy_00", "g_m_m_cmp_grlab_00", "g_m_m_cmp_indwg_00", "g_m_m_cmp_indwg_grd_00",
    "g_m_m_cmp_narbr_00", "g_m_m_cmp_wpnex_00", "g_m_m_cmp_wpnex_grd_00", "g_m_m_coa_cartel_00",
    "g_m_m_fap_00", "g_m_m_fap_01", "g_m_m_fap_02", "g_m_m_finalchapter_00",
    "g_m_m_finalchapter_grd_00", "g_m_m_finalchapter_ldr_00", "g_m_m_fro_barbw_00", "g_m_m_fro_cigar_00",
    "g_m_m_fro_exotc_00", "g_m_m_fro_gasme_00", "g_m_m_guardia_00", "g_m_m_guardia_grd_00",
    "g_m_m_guardia_ldr_00", "g_m_m_italian_mafia_00", "g_m_m_italian_mafia_01", "g_m_m_italian_mafia_02",
    "g_m_m_kingfishers_00", "g_m_m_kingfishers_grd_00", "g_m_m_kingfishers_ldr_00", "g_m_m_koltandassoc_00",
    "g_m_m_koltandassoc_grd_00", "g_m_m_koltandassoc_ldr_00", "g_m_m_m7mara_00", "g_m_m_m7mara_01",
    "g_m_m_m7mara_grd_00", "g_m_m_m7mara_ldr_00", "g_m_m_penthouse_security_00", "g_m_m_penthouse_security_01",
    "g_m_m_polillanegra_00", "g_m_m_polillanegra_01", "g_m_m_polillanegra_02", "g_m_m_polillanegra_grd_00",
    "g_m_m_polillanegra_ldr_00", "g_m_m_san4san_00", "g_m_m_san4san_cooks_00", "g_m_m_san4san_grd_00",
    "g_m_m_san4san_ldr_00",
}

local C
local gangSet, blockAt, filterLog, filterToken = nil, {}, {}, nil
local playerAt = nil      -- set each tick; the filter can't call natives
local seenLogged = 0      -- the first few game spawn requests near an active hideout are logged as they are
local function gangModelSet()
    if gangSet then return gangSet end
    gangSet = {}
    for _, n in ipairs(M.GANG_MODELS) do
        local h = NpcDirector.resolve_model_hash(n)
        if h then gangSet[string.lower(h)] = n end
    end
    return gangSet
end
local function spawnFilter(req)
    if type(req) ~= "table" or req.source ~= "game_hook" or #blockAt == 0 then return nil end
    local rx, ry = tonumber(req.x) or 0, tonumber(req.y) or 0
    local noPos = rx == 0 and ry == 0
    if seenLogged < 8 and playerAt then
        seenLogged += 1
        table.insert(filterLog, string.format("gangs: game spawn request: model %s (was %s) at %.0f, %.0f, %.0f",
            tostring(req.model), tostring(req.original_model), rx, ry, tonumber(req.z) or 0))
    end
    for _, b in ipairs(blockAt) do
        -- the request's own spot; if it carries none, the player's (the game spawns peds around the player)
        local x, y = rx, ry
        if noPos and playerAt then x, y = playerAt.x, playerAt.y end
        if (x - b.x) ^ 2 + (y - b.y) ^ 2 < M.BLOCK_NEAR * M.BLOCK_NEAR then
            local m = string.lower(tostring(req.model))
            local name = gangSet and gangSet[m]
            if name then
                b.blocked = (b.blocked or 0) + 1
                if b.blocked <= 5 then table.insert(filterLog, "gangs: kept the game's own " .. name .. " away from the hideout") end
                return "block"
            end
            b.other = (b.other or 0) + 1
            if b.other <= 3 then table.insert(filterLog, "gangs: near the hideout the game spawned model " .. m .. " (not a gang member, allowed)") end
            return nil
        end
    end
    return nil
end
local function filterOn()
    if filterToken ~= nil then return end
    filterToken = false
    gangModelSet()
    local sp = vise.spawn
    if type(sp) ~= "table" or type(sp.on_ped) ~= "function" then
        C.log("gangs: vise.spawn not available; the game's own gang members can't be kept away")
        return
    end
    local tok, err = sp.on_ped(spawnFilter, 50)
    filterToken = tok or false
    C.log("gangs: spawn filter " .. (tok and ("on (token " .. tostring(tok) .. ")") or ("NOT on: " .. tostring(err))))
end
local cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete", prune_dead_on_tick = false })
local rt = {} -- runtime only: [property id] = { guards = {}, members = {}, warned, lootAt, blip, ... }

local function R(id)
    local r = rt[id]
    if not r then r = { guards = {}, members = {} } rt[id] = r end
    return r
end

---------------------------------------------------------------- save text

function M.encode()
    local parts = {}
    for id, t in pairs(M.taken) do table.insert(parts, string.format("%d:%d:%d", id, t.h, t.stage)) end
    table.sort(parts)
    return table.concat(parts, ",")
end

function M.decode(s)
    local new = {}
    if type(s) == "string" then
        for id, h, st in string.gmatch(s, "(%d+):(%d+):(%d+)") do
            id, h, st = tonumber(id), tonumber(h), tonumber(st)
            if M.HIDEOUTS[h] and st >= 1 and st <= 3 then new[id] = { h = h, stage = st } end
        end
    end
    -- runtime (guards, bodies, pins) is kept for a takeover that is still there at the same hideout; a save read back
    -- right after our own write must not wipe it
    for id in pairs(rt) do
        local old = M.taken[id]
        if not new[id] or not old or old.h ~= new[id].h then M.forget(id) end
    end
    M.taken = new
end

---------------------------------------------------------------- helpers

local function dist(a, x, y)
    if not a then return math.huge end
    return math.sqrt((a.x - x) ^ 2 + (a.y - y) ^ 2)
end

local function pedPos(ped)
    local x, y, z = C.call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if type(x) ~= "number" then return nil end
    return { x = x, y = y, z = z }
end

-- "down" = dead or out of the fight (Mike 17:18: "incapacitating them should be enough"). Each check is the game's own
-- (all in VISE's natives list); a check whose call fails just counts as "no". Returns the reason, for the log.
local DOWN_CHECKS = {
    { "ENTITY::IS_ENTITY_DEAD", "dead" },
    { "PED::IS_PED_DEAD_OR_DYING", "dying" },
    { "PED::IS_PED_FATALLY_INJURED", "fatally injured" },
    { "PED::IS_PED_INCAPACITATED", "incapacitated" },
    { "TASK::IS_PED_IN_WRITHE", "writhing on the ground" },
    { "PED::WAS_PED_KNOCKED_OUT", "knocked out" },
}
local function isDead(ped)
    if not vise.native.handle_valid(ped) then return "gone" end
    for _, c in ipairs(DOWN_CHECKS) do
        if C.call(c[1], "h->b", ped) == true then return c[2] end
    end
    return false
end

local function nearestHideout(p)
    local best, bd = 1, math.huge
    for i, h in ipairs(M.HIDEOUTS) do
        local d = (h.x - p.x) ^ 2 + (h.y - p.y) ^ 2
        if d < bd then best, bd = i, d end
    end
    return best
end

-- our own LOOT prompt (same natives as rent_mod's buy prompt: VISE prompt_helpers.luau)
local PROMPT_DEF = 0x86466347
local NO_ENTITY = string.rep("\0", 16)
local function signed(h) return h >= 0x80000000 and h - 0x100000000 or h end
local prompt = { id = nil, was = false }
local function promptOff()
    if prompt.id then pcall(vise.native.call, "PLAYER::_UNREGISTER_STANDALONE_INTERACTION", "i32->", prompt.id) end
    prompt.id, prompt.was = nil, false
end
local function promptOn(at, text)
    if prompt.id then return true end
    local ok, id = pcall(vise.native.call, "PLAYER::_REGISTER_STANDALONE_INTERACTION", "i32,v3,h,v3,b,b,i32,b->i32",
        signed(PROMPT_DEF), at.x, at.y, at.z, NO_ENTITY, 0, 0, 0, false, false, 0, false)
    if not ok or type(id) ~= "number" or id == 0 then return false end
    local b = buffer.create(#text + 1)
    buffer.writestring(b, 0, text)
    pcall(vise.native.call, "VISE::_SET_INTERACTION_PROMPT_TEXT", "i32,buf->", id, b)
    pcall(vise.native.call, "PLAYER::_GRANT_INTERACTION", "i32->", id)
    prompt.id, prompt.was = id, false
    C.log("gangs: LOOT prompt made (id " .. id .. ")")
    return true
end
local function promptPressed()
    if not prompt.id then return false end
    local ok, done = pcall(vise.native.call, "PLAYER::_GET_HAS_INTERACTION_BEEN_COMPLETED", "i32->b", prompt.id)
    local now = ok and done == true
    local before = prompt.was
    prompt.was = now
    return now and not before
end

local function spawn(list, model, x, y, z, tag, snap)
    cast:spawn_async({
        model = model, x = x, y = y, z = z, heading = math.random(0, 359),
        snap_ground = snap ~= false, mission_entity = true, block_non_temp_events = false,
        behavior = "none", loadout = M.LOADOUT, tag = tag, timeout_ms = 6000,
    }, function(ped, err)
        if ped then
            table.insert(list, { ped = ped, angry = false, dead = false, want = { x = x, y = y }, born = C and C.S.t or 0 })
        else
            C.log("gangs: " .. tag .. " not spawned: " .. tostring(err))
        end
    end)
end

local function deleteAll(list)
    for _, g in ipairs(list) do
        if not g.dead and vise.native.handle_valid(g.ped) then pcall(cast.delete, cast, g.ped) end
    end
end

-- counts living ones, notes the dead, and (once) orders the ones within `near` to attack
local function watch(list, me, mePos, near, what)
    local alive = 0
    for i, g in ipairs(list) do
        if not g.dead then
            local why = isDead(g.ped)
            if why then
                g.dead = true
                g.at = pedPos(g.ped) or g.at
                C.log(string.format("gangs: %s %d is down (%s)", what, i, why))
            else
                alive += 1
                local pos = pedPos(g.ped)
                if pos then g.at = pos end
                if not g.angry and pos and dist(mePos, pos.x, pos.y) <= near then
                    g.angry = true
                    local ok = NpcDirector.set_combat_target(g.ped, me)
                    C.log(string.format("gangs: %s %d attacks (order %s)", what, i, ok and "given" or "FAILED"))
                end
            end
        end
    end
    return alive
end

local memberPinsOff -- defined further down; forget needs it (Mike 17:17: clearing crashed here)
function M.forget(id)
    local r = rt[id]
    if not r then return end
    deleteAll(r.guards)
    deleteAll(r.members)
    if r.blip and C then C.blipRemove(r.blip) end
    if C then memberPinsOff(r) end
    rt[id] = nil
    promptOff()
end

-- No police for gang fights (Mike, 17:06). PLAYER::SET_POLICE_IGNORE_PLAYER (0x3CDC5451252F7504, h,b->) and
-- PLAYER::CLEAR_PLAYER_WANTED_LEVEL (0x6D738559B1B46693, h->), both verified in VISE's natives list; in 1.0.2.1 they
-- take the player's 16-byte ped handle (VISE lib\vise_helpers.luau set_wanted_level / clear_wanted_level).
local police = { off = false }
local function policeOff(me, on)
    if on then
        if not police.off then
            police.off = true
            C.call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, true)
            C.log("gangs: gang fight nearby, police told to ignore you")
        end
        local lvl = C.call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
        if type(lvl) == "number" and lvl > 0 then C.call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me) end
    elseif police.off then
        police.off = false
        C.call("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", me, false)
        C.log("gangs: gang fight over, police back to normal")
    end
end

-- red pins on our living hideout members, moved every 2 s (MAP::BLIP_ADD_FOR_COORDS, as rent_mod's pins)
local function memberPins(r, hd, now)
    if now < (r.pinAt or 0) then return end
    r.pinAt = now + 2
    for _, id in ipairs(r.pins or {}) do C.blipRemove(id) end
    r.pins = {}
    for _, g in ipairs(r.members) do
        if not g.dead and g.at then
            local id = C.blipAdd(g.at.x, g.at.y, g.at.z, hd.name .. " member", true)
            if id then table.insert(r.pins, id) end
        end
    end
end
memberPinsOff = function(r)
    for _, id in ipairs(r.pins or {}) do C.blipRemove(id) end
    r.pins = {}
end

---------------------------------------------------------------- starting and ending takeovers

function M.start(p, why)
    if M.taken[p.id] then return false end
    local h = nearestHideout(p)
    M.taken[p.id] = { h = h, stage = 1 }
    C.log(string.format("gangs: %s taken over by the %s (%s)", C.pname(p), M.HIDEOUTS[h].name, why))
    C.save("gang took over " .. C.pname(p))
    return true
end

function M.clear(id, why)
    M.forget(id)
    M.taken[id] = nil
    C.log("gangs: takeover of " .. tostring(id) .. " ended (" .. why .. ")")
    C.save("gang gone from " .. tostring(id))
end

-- called by rent_mod after rent day: maybe a new takeover
function M.rentDay()
    if not C or next(M.taken) ~= nil then return end
    if math.random() >= M.CHANCE then return end
    local shops = {}
    for _, p in ipairs(C.props) do
        if p.game and C.own[p.id] then table.insert(shops, p) end
    end
    if #shops == 0 then return end
    local p = shops[math.random(1, #shops)]
    if M.start(p, "rent day roll") then
        C.tell(string.format("%s didn't pay its rent today. Something's wrong there.", C.pname(p)), 10)
    end
end

function M.pastDue(p) return M.taken[p.id] ~= nil end

---------------------------------------------------------------- every tick

function M.step(ctx, dt)
    C = ctx
    cast:tick(dt)
    if next(M.taken) == nil then
        blockAt = {}
        promptOff()
        if police.off then
            local me0 = C.call("PLAYER::PLAYER_PED_ID", "->h")
            if me0 then policeOff(me0, false) end
        end
        return
    end
    local me = C.call("PLAYER::PLAYER_PED_ID", "->h")
    local mePos = C.S.pos
    if not me or not mePos then return end
    local wantPrompt = false
    local fight = false
    blockAt = {}
    for _, t in pairs(M.taken) do
        if t.stage == 3 then table.insert(blockAt, M.HIDEOUTS[t.h]) end
    end
    playerAt = C.S.pos
    if not M.BLOCK_GAME_GANGS then blockAt = {} end
    if #blockAt > 0 then
        filterOn()
        if C.S.t >= (M.statsAt or 0) and vise.spawn and vise.spawn.stats then
            M.statsAt = C.S.t + 10
            local ok, st = pcall(vise.spawn.stats)
            if ok and type(st) == "table" then
                C.log(string.format("gangs: spawn hook: peds seen %s, blocked %s, filter faults %s, hook %s",
                    tostring(st.ped_seen), tostring(st.ped_blocked), tostring(st.filter_faults), tostring(st.game_ped_hook_active)))
            end
        end
    else
        seenLogged = 0
    end
    while #filterLog > 0 do C.log(table.remove(filterLog, 1)) end
    for id, t in pairs(M.taken) do
        local p = C.findProp(id)
        if not p or not C.own[id] then
            M.clear(id, "not yours any more")
            break
        end
        local hd = M.HIDEOUTS[t.h]
        local r = R(id)
        local d = dist(mePos, p.x, p.y)
        if t.stage == 3 and dist(mePos, hd.x, hd.y) < 220 then fight = true end
        if t.stage == 1 then
            if #r.guards == 0 and not r.asked and d < M.SPAWN_NEAR then
                r.asked = true
                -- right at the shop's pin, 0.8 m apart, at the pin's own height (Mike 17:08: one guard spawned
                -- round the side of the building with ground snapping on)
                for k = 1, 2 do spawn(r.guards, hd.guard, p.x + (k == 1 and -0.8 or 0.8), p.y, p.z + 0.3, "guard", false) end
                C.log(string.format("gangs: 2 %s guards asked for at %s", hd.name, C.pname(p)))
            end
            if d > M.DESPAWN_FAR and #r.guards > 0 then
                deleteAll(r.guards)
                r.guards, r.asked, r.warned = {}, false, false
            end
            if d < M.WARN_NEAR and d > M.GUARD_NEAR and not r.warned then
                r.warned = true
                C.tell(string.format("The %s have taken over %s. Take them out.", hd.name, C.pname(p)), 7)
            elseif d > M.WARN_NEAR * 2 then
                r.warned = false
            end
            for i, g in ipairs(r.guards) do
                if not g.placeLogged and g.at and C.S.t - (g.born or 0) > 3 then
                    g.placeLogged = true
                    C.log(string.format("gangs: guard %d stands %.1f m from the shop's pin (at %.1f, %.1f, z %.1f)", i,
                        dist(g.at, p.x, p.y), g.at.x, g.at.y, g.at.z))
                end
            end
            if #r.guards > 0 then
                local alive = watch(r.guards, me, mePos, M.GUARD_NEAR, "guard")
                -- every guard that did spawn is down and none is still on its way (one can fail to spawn)
                if alive == 0 and cast:pending_count() == 0 then
                    t.stage = 2
                    C.save("gang guards beaten at " .. C.pname(p))
                    if not vise.storage.get("loot_tip_seen") then
                        vise.storage.set("loot_tip_seen", true)
                        C.tell("The gang members are down. Loot them to find out who is taking over your property.", 9)
                    end
                end
            end
        elseif t.stage == 2 then
            -- the LOOT prompt goes on the nearest body (Mike 17:11: "on either or both of the bodies"); only if the
            -- bodies are gone (a reload or you went far away) is it at the shop door
            local spot = nil
            for _, g in ipairs(r.guards) do
                if g.at and (not spot or dist(mePos, g.at.x, g.at.y) < dist(mePos, spot.x, spot.y)) then spot = g.at end
            end
            spot = spot or { x = p.x, y = p.y, z = p.z }
            if dist(mePos, spot.x, spot.y) <= M.LOOT_NEAR then
                wantPrompt = true
                if not prompt.id then promptOn(spot, "LOOT") end
                if promptPressed() then
                    promptOff()
                    t.stage = 3
                    C.save("hideout found for " .. C.pname(p))
                    C.waypoint({ x = hd.x, y = hd.y, z = hd.z, name = hd.name .. " hideout" })
                    C.tell(string.format("The %s sent them. Their hideout is marked on your map. Take out their boss.", hd.name), 9)
                end
            end
        elseif t.stage == 3 then
            if not r.blip then
                r.blip = C.blipAdd(hd.x, hd.y, hd.z, hd.name .. " hideout: clear it to get " .. C.pname(p) .. "'s rent back")
            end
            local dh = dist(mePos, hd.x, hd.y)
            if #r.members == 0 and not r.mAsked and dh < M.SPAWN_NEAR then
                r.mAsked = true
                spawn(r.members, hd.leader, hd.x, hd.y, hd.z, "hideout boss")
                C.log(string.format("gangs: %s boss asked for at their hideout", hd.name))
            end
            if dh > M.DESPAWN_FAR and #r.members > 0 then
                deleteAll(r.members)
                r.members, r.mAsked = {}, false
            end
            if #r.members > 0 then
                local alive = watch(r.members, me, mePos, M.HIDEOUT_FIGHT, "hideout boss")
                memberPins(r, hd, C.S.t)
                if not r.bossTold and dh < 60 and alive > 0 then
                    r.bossTold = true
                    C.tell(string.format("The %s boss is marked on your map. Take him out.", hd.name), 6)
                end
                if C.S.t >= (r.logAt or 0) then
                    r.logAt = C.S.t + 10
                    local where = {}
                    for i, g in ipairs(r.members) do
                        if not g.dead and g.at then
                            table.insert(where, string.format("%d at %.0f, %.0f, z %.1f (%.0f m from you)", i, g.at.x, g.at.y, g.at.z,
                                dist(mePos, g.at.x, g.at.y)))
                        end
                    end
                    C.log(string.format("gangs: hideout: %d of %d alive%s", alive, #r.members,
                        #where > 0 and ("; " .. table.concat(where, "; ")) or ""))
                end
                if alive == 0 and cast:pending_count() == 0 then
                    memberPinsOff(r)
                    C.call("MAP::SET_WAYPOINT_OFF", "->")
                    C.tell(string.format("The %s boss is down. %s pays rent again.", hd.name, C.pname(p)), 9)
                    M.clear(id, "hideout cleared")
                    break
                end
            end
        end
    end
    if not wantPrompt then promptOff() end
    policeOff(me, fight)
end

function M.unload()
    blockAt = {}
    if filterToken and vise.spawn and vise.spawn.remove then pcall(vise.spawn.remove, filterToken) end
    filterToken = nil
    promptOff()
    for id in pairs(rt) do M.forget(id) end
    pcall(cast.cleanup, cast, "delete")
end

return M
