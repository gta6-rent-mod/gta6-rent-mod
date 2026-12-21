-- Rent mod: the Properties phone app, drawn on the phone's own screen (Vodka\scripts\lib\rent_phone.luau).
-- rent_mod.luau loads this with require() and hands it a context table (ctx) with its data and actions.
--
-- Pages (Mike, 15:35):
--   1 Mine      properties you own and their rent; X opens one: rent collected so far, sell value (50%), sell.
--   2 Here      the property you are standing at: price, where it is, rent; X buys it (bank only, press twice).
--   3 For Sale  properties for sale, nearest first; X puts a map waypoint on it.
-- Left / Right: page. Up / Down: pick. Enter / X: open, buy, sell, waypoint. B / Backspace: back, or close.
--
-- Drawing: the same way as the disc golf app (discgolf_course.luau, "The phone's own screen"): our own surface
-- (GRAPHICS::_ALLOCATE_RENDER_TARGET) is put on the phone in your hand in place of its screen
-- (GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY), and the page is drawn into it as script sprites
-- (GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV with HUD::SET_TEXT_RENDER_ID), text with the game's own font picture
-- (vise.gameui.game_atlas). If the surface can't be made, M.live stays false and rent_mod draws its old flat card.
-- Messages: drawn big in the middle of the screen in the game's bold font with an outline (disc golf's bigDraw).

local M = {}

M.page, M.detail, M.ask = 1, nil, nil
M.sel = { 1, 1, 1 }
M.live = false
M.TABS = { "Mine", "Here", "For Sale" }

local WHITE, MUTED, DIM = { 1, 1, 1 }, { 0.62, 0.66, 0.74 }, { 0.35, 0.38, 0.45 }
local BG, PANEL, PANEL2, BORDER = { 0.02, 0.03, 0.06 }, { 0.07, 0.09, 0.13 }, { 0.11, 0.14, 0.20 }, { 0.20, 0.24, 0.32 }
local GOLD, GREEN, ORANGE, RED = { 1.0, 0.78, 0.25 }, { 0.45, 1.0, 0.55 }, { 0.98, 0.38, 0.10 }, { 1.0, 0.35, 0.32 }

---------------------------------------------------------------- the drawing kit (from the disc golf app)

local SW, SH = 690, 1206                  -- surface size in pixels
local CW = 496                            -- card width in card units
local CH = math.floor(CW * SH / SW)
local SK = SW / CW
local BOX_DICT, BOX_TEX = "0xFEE7DFDA875924C4", -2113433239
local atlas, faces = nil, nil
local atlasTex, atlasTries, atlasNext = 0, 0, 0
local rt, rtWas, rtEnt, phoneEnt = -1, -1, nil, nil
local findTries, screenFails, logged = 0, 0, {}
local clip = nil
local fpx, fface = 20, "plain"
local C -- ctx of this frame

local function i32(n)
    n = n % 4294967296
    if n >= 2147483648 then n -= 4294967296 end
    return n
end
local function once(key, s)
    if logged[key] then return end
    logged[key] = true
    C.log(s)
end

local function spr(dict, tex, px, py, pw, ph, c, a, u1, v1, u2, v2)
    C.call("GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV", "u64,i32,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->",
        dict, tex, (px + pw / 2) * SK / SW, (py + ph / 2) * SK / SH, pw * SK / SW, ph * SK / SH, 0,
        math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), math.floor((a or 1) * 255),
        u1 or 0, v1 or 0, u2 or 1, v2 or 1)
end

local function rect(x, y, w, h, c, a)
    if clip then
        local x2, y2 = math.min(x + w, clip[1] + clip[3]), math.min(y + h, clip[2] + clip[4])
        x, y = math.max(x, clip[1]), math.max(y, clip[2])
        w, h = x2 - x, y2 - y
        if w <= 0 or h <= 0 then return end
    end
    spr(BOX_DICT, BOX_TEX, x, y, w, h, c, a)
end

local function loadAtlas()
    if atlas or atlasTries > 40 or C.S.t < atlasNext then return end
    atlasNext = C.S.t + 1
    atlasTries += 1
    local g = vise.gameui
    if type(g) ~= "table" or type(g.game_atlas) ~= "function" then atlasTries = 99 return end
    local ok, a, why = pcall(g.game_atlas)
    if not ok or type(a) ~= "table" then
        if atlasTries == 1 or atlasTries == 40 then C.log("phone: font picture not ready: " .. tostring(why or a)) end
        return
    end
    faces = {}
    for _, f in ipairs(a.fonts) do
        local cur = faces[f.face]
        if cur == nil or f.size > cur.size then
            local bc = {}
            local fg = f.glyphs
            for i = 1, #fg, 7 do bc[fg[i]] = { fg[i + 1], fg[i + 2], fg[i + 3], fg[i + 4], fg[i + 5], fg[i + 6] } end
            faces[f.face] = { size = f.size, g = bc }
        end
    end
    if not faces.plain then
        for _, v in pairs(faces) do faces.plain = v break end
    end
    if not faces.plain then return end
    atlasTex = i32(a.hash or vise.joaat(a.name))
    atlas = a
    local names = {}
    for n in pairs(faces) do table.insert(names, n) end
    table.sort(names)
    C.log("phone: game font ready (" .. table.concat(names, ", ") .. ")")
end

local function font(px, face) fpx, fface = px, face or "plain" end
local function face() return (faces and (faces[fface] or faces.plain)) end

local function tw(t)
    local fg = face()
    if not fg then return #t * fpx * 0.55 end
    local k, w = fpx / fg.size, 0
    for i = 1, #t do
        local gl = fg.g[string.byte(t, i)]
        if gl then w += gl[6] * k end
    end
    return w
end

local function text(x, y, t, c, a)
    local fg = face()
    if not fg then return end
    if clip and (y + fpx < clip[2] or y > clip[2] + clip[4]) then return end
    local k = fpx / fg.size
    for i = 1, #t do
        local b = string.byte(t, i)
        local gl = fg.g[b]
        if gl then
            if b ~= 32 and gl[3] > 0 then
                spr(atlas.key, atlasTex, x + gl[5] * k, y - 4, gl[3] * k, gl[4] * k, c, a,
                    gl[1] / atlas.width, gl[2] / atlas.height, (gl[1] + gl[3]) / atlas.width, (gl[2] + gl[4]) / atlas.height)
            end
            x += gl[6] * k
        end
    end
end

-- text cut with "..." to fit maxW
local function fit(t, maxW)
    if tw(t) <= maxW then return t end
    while #t > 1 and tw(t .. "...") > maxW do t = string.sub(t, 1, #t - 1) end
    return t .. "..."
end
local function textR(xr, y, t, c, a) text(xr - tw(t), y, t, c, a) end
local function textC(x, w, y, t, c, a) text(x + (w - tw(t)) / 2, y, t, c, a) end
local function hline(x1, x2, y, c, a) rect(x1, y, x2 - x1, 2, c, a) end

---------------------------------------------------------------- the phone in your hand, and our surface on it

local function phoneFind(ped)
    phoneEnt = nil
    local model = C.call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u32", ped)
    for _, name in ipairs({ "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" }) do
        local e = C.call(name, "h->h", ped)
        if e and vise.native.handle_valid(e) then
            local m = C.call("ENTITY::GET_ENTITY_MODEL", "h->u32", e)
            if type(m) == "number" and m ~= 0 and m == model then
                phoneEnt = e
                return
            end
        end
    end
    findTries += 1
    if findTries == 20 then C.log("phone: could not find the phone in your hand; using the flat card") end
end

local function giveBack()
    if rt < 0 then return end
    if rtWas > 0 and rtEnt and vise.native.handle_valid(rtEnt) then
        C.call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", rtEnt, 0, rtWas)
    end
    C.call("GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", rt)
    C.log("phone: screen given back (ours " .. rt .. ", phone's " .. rtWas .. ")")
    rt, rtWas, rtEnt = -1, -1, nil
end
M.giveBack = function(ctx) C = ctx; pcall(giveBack) end

---------------------------------------------------------------- data for the pages

local function dist(p)
    local me = C.S.pos
    if not me then return nil end
    local dx, dy = p.x - me.x, p.y - me.y
    return math.sqrt(dx * dx + dy * dy)
end
local function distText(m)
    if m == nil then return "?" end
    if m < 1000 then return string.format("%.0f m", m) end
    return string.format("%.1f km", m / 1000)
end

local cache = { at = -1 }
local function lists()
    if C.S.t - cache.at < 0.5 and cache.ownN == C.ownCount() then return cache end
    cache.at, cache.ownN = C.S.t, C.ownCount()
    local mine, sale, here = {}, {}, {}
    for _, p in ipairs(C.props) do
        local d = dist(p) or 1e9
        if C.own[p.id] then
            table.insert(mine, { p = p, d = d })
        else
            table.insert(sale, { p = p, d = d })
        end
        if d <= C.BUY_NEAR then table.insert(here, { p = p, d = d }) end
    end
    table.sort(mine, function(a, b) return C.rentOf(a.p) > C.rentOf(b.p) end)
    table.sort(sale, function(a, b) return a.d < b.d end)
    table.sort(here, function(a, b) return a.d < b.d end)
    while #sale > 40 do table.remove(sale) end
    cache.mine, cache.sale, cache.here = mine, sale, here
    return cache
end

---------------------------------------------------------------- input (called every tick while the app is open)

local function pressed(key, pad)
    return vise.input.just_pressed(key) or (pad and vise.input.pad_just_pressed(pad))
end

-- true when B / Backspace was used to go back inside the app (so rent_mod must not close it)
function M.input(ctx)
    C = ctx
    local L = lists()
    local back = pressed("BACKSPACE", "B")
    if M.detail then
        if back then M.detail, M.ask = nil, nil return true end
    end
    if not M.detail then
        local lr = (pressed("RIGHT", "DPAD_RIGHT") and 1) or (pressed("LEFT", "DPAD_LEFT") and -1) or 0
        if lr ~= 0 then
            M.page = (M.page - 1 + lr) % 3 + 1
            M.ask = nil
        end
    end
    local list = (M.page == 1 and L.mine) or (M.page == 2 and L.here) or L.sale
    local n = #list
    local ud = (pressed("DOWN", "DPAD_DOWN") and 1) or (pressed("UP", "DPAD_UP") and -1) or 0
    if ud ~= 0 and n > 0 and not M.detail then
        M.sel[M.page] = (math.clamp(M.sel[M.page], 1, n) - 1 + ud) % n + 1
        M.ask = nil
    end
    if n > 0 then M.sel[M.page] = math.clamp(M.sel[M.page], 1, n) end
    local ok = pressed("RETURN", "X")
    if M.ask and C.S.t >= M.ask.untilT then M.ask = nil end
    if not ok then return false end
    if M.page == 1 then
        if M.detail then
            local p = C.findProp(M.detail)
            if not p or not C.own[p.id] then M.detail = nil return false end
            if M.ask and M.ask.what == "sell" and M.ask.id == p.id then
                M.ask = nil
                if C.sell(p) then M.detail = nil end
            else
                M.ask = { what = "sell", id = p.id, untilT = C.S.t + C.CONFIRM }
            end
        elseif n > 0 then
            M.detail, M.ask = list[M.sel[1]].p.id, nil
        end
    elseif M.page == 2 and n > 0 then
        local p = list[M.sel[2]].p
        if C.own[p.id] then return false end
        if M.ask and M.ask.what == "buy" and M.ask.id == p.id then
            M.ask = nil
            C.buy(p)
        else
            M.ask = { what = "buy", id = p.id, untilT = C.S.t + C.CONFIRM }
        end
    elseif M.page == 3 and n > 0 then
        local p = list[M.sel[3]].p
        if C.waypoint(p) then M.wp = p.id end
    end
    return false
end

---------------------------------------------------------------- pages

local function header()
    rect(0, 0, CW, 96, PANEL, 1)
    font(30, "bold")
    text(24, 22, "Properties", WHITE)
    font(18)
    textR(CW - 24, 30, C.S.bank and ("Bank " .. C.money(C.S.bank)) or "", GREEN)
    local tabW = CW / 3
    for i, name in ipairs(M.TABS) do
        local x = (i - 1) * tabW
        font(20, i == M.page and "bold" or "plain")
        textC(x, tabW, 66, name, i == M.page and WHITE or MUTED)
        if i == M.page then rect(x + 24, 90, tabW - 48, 4, GOLD, 1) end
    end
    hline(0, CW, 96, BORDER, 1)
end

local function footer(hint)
    rect(0, CH - 52, CW, 52, PANEL, 1)
    hline(0, CW, CH - 52, BORDER, 1)
    font(16)
    textC(0, CW, CH - 34, hint, MUTED)
end

local function scrollList(list, sel, y0, y1, rowH, draw)
    local fitN = math.max(1, math.floor((y1 - y0) / rowH))
    local first = math.clamp(sel - math.floor(fitN / 2), 1, math.max(1, #list - fitN + 1))
    clip = { 0, y0, CW, y1 - y0 }
    for i = first, math.min(#list, first + fitN - 1) do
        draw(list[i], i == sel, y0 + (i - first) * rowH)
    end
    clip = nil
    if #list > fitN then
        font(14)
        textR(CW - 16, y1 + 4, string.format("%d of %d", sel, #list), DIM)
    end
end

local function kv(y, k, v, vc)
    font(20)
    text(32, y, k, MUTED)
    font(20, "bold")
    textR(CW - 32, y, v, vc or WHITE)
    hline(32, CW - 32, y + 34, PANEL2, 1)
end

local function mine(L)
    local total, n = C.rentTotal()
    local gotAll = 0
    for _, e in ipairs(L.mine) do gotAll += C.got(e.p.id) end
    rect(16, 112, CW - 32, 104, PANEL2, 1)
    font(18)
    text(32, 124, string.format("You own %d %s", n, n == 1 and "property" or "properties"), MUTED)
    font(28, "bold")
    text(32, 150, C.money(total), GREEN)
    font(18)
    textR(CW - 32, 158, "a game day", MUTED)
    textR(CW - 32, 184, "Paid you so far: " .. C.money(gotAll), MUTED)
    if n == 0 then
        font(20)
        textC(0, CW, 300, "You don't own any property yet.", WHITE)
        font(18)
        textC(0, CW, 336, "Find one on the For Sale page,", MUTED)
        textC(0, CW, 362, "then buy it on the Here page.", MUTED)
        footer("Left / Right: pages    B: close")
        return
    end
    scrollList(L.mine, M.sel[1], 232, CH - 80, 76, function(e, on, y)
        local p = e.p
        rect(16, y, CW - 32, 68, on and PANEL2 or PANEL, 1)
        if on then rect(16, y, 5, 68, GOLD, 1) end
        font(20, "bold")
        text(34, y + 12, fit(C.pname(p), CW - 210), WHITE)
        font(16)
        text(34, y + 42, fit(C.about(p), CW - 210), MUTED)
        local due = C.pastDue and C.pastDue(p)
        font(20, "bold")
        textR(CW - 34, y + 12, C.money(C.rentOf(p)), due and RED or GREEN)
        font(16)
        textR(CW - 34, y + 42, due and "PAST DUE" or "a day", due and RED or MUTED)
    end)
    footer("Up / Down: pick    X: open    B: close")
end

local function mineDetail()
    local p = C.findProp(M.detail)
    if not p then M.detail = nil return end
    font(18)
    text(24, 116, "< Back (B)", MUTED)
    font(28, "bold")
    text(24, 150, fit(C.pname(p), CW - 48), WHITE)
    font(18)
    text(24, 190, fit(C.about(p), CW - 48), MUTED)
    local due = C.pastDue and C.pastDue(p)
    local y = 240
    kv(y, "Address", fit(C.addr(p) or "No street nearby", CW - 260)); y += 48
    kv(y, "Bought for", C.money(C.priceOf(p))); y += 48
    kv(y, "Rent a game day", C.money(C.rentOf(p)), due and RED or GREEN); y += 48
    kv(y, "Rent collected", C.money(C.got(p.id)), GREEN); y += 48
    kv(y, "Sell value (50%)", C.money(C.sellValue(p)), GOLD); y += 48
    kv(y, "Distance", distText(dist(p))); y += 48
    if due then
        font(18, "bold")
        textC(0, CW, y + 8, "PAST DUE: a gang has taken it over", RED)
        y += 40
    end
    local asking = M.ask and M.ask.what == "sell" and M.ask.id == p.id
    rect(32, CH - 140, CW - 64, 64, asking and ORANGE or PANEL2, 1)
    font(22, "bold")
    textC(32, CW - 64, CH - 122, asking and "Press X again to sell" or ("X: Sell for " .. C.money(C.sellValue(p))), WHITE)
    footer("X: sell (twice)    B: back")
end

local function here(L)
    if #L.here == 0 then
        font(22, "bold")
        textC(0, CW, 150, "No property here", WHITE)
        font(18)
        textC(0, CW, 186, string.format("Stand within %d m of one to see it.", C.BUY_NEAR), MUTED)
        local s = L.sale[1]
        if s then
            rect(16, 240, CW - 32, 120, PANEL2, 1)
            font(16)
            text(32, 252, "Nearest for sale", MUTED)
            font(20, "bold")
            text(32, 280, fit(C.pname(s.p), CW - 64), WHITE)
            font(18)
            text(32, 314, distText(s.d) .. "   " .. C.money(C.priceOf(s.p)), GOLD)
        end
        footer("Left / Right: pages    B: close")
        return
    end
    local e = L.here[M.sel[2]] or L.here[1]
    local p = e.p
    local yours = C.own[p.id]
    font(16)
    if #L.here > 1 then textR(CW - 24, 116, string.format("%d of %d here (Up / Down)", M.sel[2], #L.here), DIM) end
    font(28, "bold")
    text(24, 140, fit(C.pname(p), CW - 48), WHITE)
    font(18)
    text(24, 180, fit(C.about(p), CW - 48), MUTED)
    local y = 230
    kv(y, "Purchase price", C.money(C.priceOf(p)), GOLD); y += 48
    kv(y, "Rent a game day", C.money(C.rentOf(p)), GREEN); y += 48
    kv(y, "Pays for itself in", string.format("%d game days", math.ceil(C.priceOf(p) / math.max(1, C.rentOf(p))))); y += 48
    kv(y, "Address", fit(C.addr(p) or "No street nearby", CW - 260)); y += 48
    kv(y, "Distance", distText(e.d)); y += 48
    if yours then
        rect(32, CH - 140, CW - 64, 64, PANEL2, 1)
        font(22, "bold")
        textC(32, CW - 64, CH - 122, "You own this one", GREEN)
        footer("Left / Right: pages    B: close")
    else
        local asking = M.ask and M.ask.what == "buy" and M.ask.id == p.id
        rect(32, CH - 140, CW - 64, 64, asking and ORANGE or PANEL2, 1)
        font(22, "bold")
        textC(32, CW - 64, CH - 122, asking and "Press X again to buy" or ("X: Buy for " .. C.money(C.priceOf(p))), WHITE)
        footer("X: buy (twice, bank only)    B: close")
    end
end

local function forSale(L)
    if #L.sale == 0 then
        font(20)
        textC(0, CW, 200, "Everything is yours!", WHITE)
        footer("Left / Right: pages    B: close")
        return
    end
    font(16)
    text(24, 112, "Nearest first. X puts a waypoint on your map.", MUTED)
    scrollList(L.sale, M.sel[3], 140, CH - 80, 76, function(e, on, y)
        local p = e.p
        rect(16, y, CW - 32, 68, on and PANEL2 or PANEL, 1)
        if on then rect(16, y, 5, 68, GOLD, 1) end
        font(20, "bold")
        text(34, y + 12, fit(C.pname(p), CW - 200), WHITE)
        font(16)
        text(34, y + 42, fit(C.about(p), CW - 200), MUTED)
        font(20, "bold")
        textR(CW - 34, y + 12, C.money(C.priceOf(p)), GOLD)
        font(16)
        textR(CW - 34, y + 42, (M.wp == p.id and "WAYPOINT  " or "") .. distText(e.d), M.wp == p.id and GREEN or MUTED)
    end)
    footer("Up / Down: pick    X: waypoint    B: close")
end

---------------------------------------------------------------- every tick: put the page on the phone

function M.screenStep(ctx, ped, open)
    C = ctx
    loadAtlas()
    if not (open and atlas and screenFails < 3 and ped) then
        M.live = false
        giveBack()
        if not open then M.detail, M.ask = nil, nil end
        return
    end
    if phoneEnt == nil or not vise.native.handle_valid(phoneEnt) then
        if findTries >= 20 then M.live = false return end
        phoneFind(ped)
        if phoneEnt == nil then M.live = false return end
    end
    if rt < 0 then
        local id = C.call("GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", SW, SH, 28, false)
        if type(id) ~= "number" or id < 0 then
            screenFails += 1
            C.log("phone: no surface for the phone screen (" .. tostring(id) .. "); flat card instead")
            M.live = false
            return
        end
        rt = id
        C.log("phone: surface " .. id .. " made for the phone screen")
    end
    local now = C.call("HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", phoneEnt, 0)
    if rtEnt ~= phoneEnt and type(now) == "number" and now < 0 then
        phoneEnt = nil -- not the phone in your hand; look again next tick
        findTries += 1
        M.live = false
        return
    end
    if rtEnt ~= phoneEnt or (type(now) == "number" and now ~= rt) then
        if type(now) == "number" and now ~= rt and now > 0 then rtWas = now
        elseif rtEnt ~= phoneEnt then rtWas = -1 end
        C.call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", phoneEnt, 0, rt)
        if rtEnt ~= phoneEnt then C.log("phone: surface " .. rt .. " put on the phone (it had " .. tostring(now) .. ")") end
        rtEnt = phoneEnt
    end
    C.call("TXD::REQUEST_STREAMED_TXD", "u64->", BOX_DICT)
    C.call("HUD::SET_TEXT_RENDER_ID", "i32->", rt)
    local ok, err = pcall(function()
        rect(0, 0, CW, CH, BG, 1)
        local L = lists()
        header()
        if M.page == 1 then
            if M.detail then mineDetail() else mine(L) end
        elseif M.page == 2 then here(L)
        else forSale(L) end
    end)
    clip = nil
    C.call("HUD::SET_TEXT_RENDER_ID", "i32->", 1)
    if not ok then
        screenFails += 1
        C.log("phone: drawing the page failed: " .. tostring(err))
        M.live = false
        giveBack()
        return
    end
    M.live = true
    once("drawn", "phone: Properties app drawn on the phone's own screen")
end

---------------------------------------------------------------- messages: big, in the middle, game font

-- lines: { text, size (fraction of screen height), colour }; drawn from on_tick on the screen (render id 1).
function M.bigText(ctx, list, yFrac)
    C = ctx
    loadAtlas()
    if not atlas then return false end
    local vw, vh = C.S.view.w, C.S.view.h
    local fg = faces.bold or faces.plain
    local function sp(t, x, y, w, h, c, a, u1, v1, u2, v2)
        C.call("GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV", "u64,i32,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->",
            atlas.key, t, (x + w / 2) / vw, (y + h / 2) / vh, w / vw, h / vh, 0,
            math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), a, u1, v1, u2, v2)
    end
    local y = vh * yFrac
    for _, item in ipairs(list) do
        local px = vh * item[2]
        local k = px / fg.size
        local function wOf(t)
            local w = 0
            for i = 1, #t do local gl = fg.g[string.byte(t, i)]; if gl then w += gl[6] * k end end
            return w
        end
        local rows, cur = {}, ""
        for word in string.gmatch(item[1], "%S+") do
            local t = cur == "" and word or cur .. " " .. word
            if cur ~= "" and wOf(t) > vw * 0.6 then table.insert(rows, cur); cur = word else cur = t end
        end
        table.insert(rows, cur)
        local lh = px * 1.3
        local o = px * 0.06
        for pass = 1, 5 do
            local ox = pass < 5 and (pass % 2 * 2 - 1) * o or 0
            local oy = pass < 5 and (pass > 2 and o or -o) or 0
            local col = pass < 5 and { 0, 0, 0 } or item[3]
            for i, l in ipairs(rows) do
                local x, yy = vw / 2 - wOf(l) / 2 + ox, y + (i - 1) * lh + oy
                for j = 1, #l do
                    local gl = fg.g[string.byte(l, j)]
                    if gl then
                        if gl[3] > 0 then
                            sp(atlasTex, x + gl[5] * k, yy, gl[3] * k, gl[4] * k, col, pass < 5 and 220 or 255,
                                gl[1] / atlas.width, gl[2] / atlas.height, (gl[1] + gl[3]) / atlas.width, (gl[2] + gl[4]) / atlas.height)
                        end
                        x += gl[6] * k
                    end
                end
            end
        end
        y += #rows * lh + px * 0.4
    end
    once("big", "messages now drawn in the game's bold font in the middle of the screen")
    return true
end

return M
