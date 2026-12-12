local _, A = ...
-- The wishlist: the items a player hunts. Kept here, account-wide, in ArimArmoryDB.wish
-- ({items = {{id, name, added, where, got, seen, seenN, alt}}, serial}); the star of an
-- item in the item picker adds or removes it. Arim Loot shows the list, tells when such an
-- item drops or goes up for a lot, and marks what was got (it writes got/seen/where into
-- the entries itself, and reads `serial` to know the list changed).
-- An item counts as wished by its id only: the heroic and the normal version of an item are
-- two wishes. An entry without an id (added by name in Arim Loot 2.6/2.7) matches by name.
local W = {}
A.wish = W

local type, tonumber, ipairs, time = type, tonumber, ipairs, time
local WISH_HEX = {gold = "ffd100", green = "3ee86a", blue = "3aa8ff", violet = "b46bff", red = "ff4a3a", orange = "ff8a1e"}

local function goodId(v)
    v = tonumber(v)
    return v and v >= 1 and v % 1 == 0 and v <= 2000000 and v or nil
end
local function store()
    local db = A.db
    if not db then return nil end
    local w = db.wish
    if type(w) ~= "table" then w = {}; db.wish = w end
    if type(w.items) ~= "table" then w.items = {} end
    return w
end
-- one entry as it may be kept (anything a damaged or hand-edited file holds is dropped)
local function clean(e)
    if type(e) ~= "table" then return nil end
    local id = goodId(e.id)
    local name = type(e.name) == "string" and e.name:sub(1, 120) or nil
    if not id and not (name and name ~= "") then return nil end
    local alt
    if type(e.alt) == "table" then
        alt = {}
        for _, v in ipairs(e.alt) do if goodId(v) and #alt < 8 then alt[#alt + 1] = goodId(v) end end
    end
    return {id = id, name = name, added = tonumber(e.added) or time(), got = tonumber(e.got), seen = tonumber(e.seen),
        seenN = tonumber(e.seenN), alt = alt, where = type(e.where) == "string" and e.where:sub(1, 120) or nil}
end

local function changed()
    local w = store()
    if w then w.serial = (tonumber(w.serial) or 0) + 1 end
    A.fire("WISH_CHANGED")
    local hook = rawget(_G, "ArimLoot_WishChanged")
    if type(hook) == "function" then pcall(hook) end
end

A.listen("DB_READY", function()
    local w = store()
    local keep = {}
    for _, e in ipairs(w.items) do
        local c = clean(e)
        if c then keep[#keep + 1] = c end
    end
    w.items = keep
end)
-- Arim Loot 2.7 kept the list itself: it moves here once (both files are loaded by now)
A.listen("LOGIN", function()
    local old = rawget(_G, "ArimLootDB")
    local list = type(old) == "table" and type(old.wish) == "table" and old.wish.items
    if type(list) ~= "table" or not list[1] then return end
    local w = store()
    local have = {}
    for _, e in ipairs(w.items) do
        if e.id then have[e.id] = true end
        if e.name then have[A.lower(e.name)] = true end
    end
    for _, e in ipairs(list) do
        local c = clean(e)
        if c and not (c.id and have[c.id]) and not (not c.id and c.name and have[A.lower(c.name)]) then
            w.items[#w.items + 1] = c
            if c.id then have[c.id] = true end
        end
    end
    old.wish.items = nil
    old.wish.movedToArmory = time()
    changed()
end)

function W.items()
    local w = store()
    return w and w.items or {}
end

-- {byId = {[item] = entry}, byName = {[lower name] = entry}, n} of the wishes not got yet, or nil
function W.index()
    local w = store()
    if not w then return nil end
    local byId, byName, n = {}, {}, 0
    for _, e in ipairs(w.items) do
        if type(e) == "table" and not e.got then
            local id = tonumber(e.id)
            if id and not byId[id] then byId[id] = e end
            if type(e.alt) == "table" then
                for _, a in ipairs(e.alt) do
                    a = tonumber(a)
                    if a and not byId[a] then byId[a] = e end
                end
            end
            if not id and type(e.name) == "string" and e.name ~= "" then
                local k = A.lower(e.name)
                if not byName[k] then byName[k] = e end
            end
            n = n + 1
        end
    end
    if n == 0 then return nil end
    return {byId = byId, byName = byName, n = n}
end

-- the wish an item belongs to, and whether it is that very item (false: an old entry by name)
function W.of(id, name, wl)
    wl = wl or W.index()
    id = tonumber(id)
    if not wl or not id then return nil end
    local e = wl.byId[id]
    if e then return e, true end
    if not next(wl.byName) then return nil end
    if name == nil and A.items then name = A.items.info(id) end
    e = type(name) == "string" and name ~= "" and wl.byName[A.lower(name)] or nil
    if e then return e, false end
end

-- the colour Arim Loot marks the wishes with (its setting), gold without it
function W.hex()
    local db = rawget(_G, "ArimLootDB")
    local o = type(db) == "table" and type(db.wishOpt) == "table" and db.wishOpt
    return WISH_HEX[o and o.color] or WISH_HEX.gold
end

function W.add(id)
    id = goodId(id)
    local w = store()
    if not id or not w then return nil end
    local e = W.of(id)
    if e then
        if e.got then e.got = nil; changed() end
        return e
    end
    -- an item got before comes back instead of a second entry
    for _, x in ipairs(w.items) do
        if x.id == id then x.got = nil; changed(); return x end
    end
    local name = A.items and A.items.info(id)
    e = {id = id, name = name, added = time()}
    if A.items and A.items.sourceText then e.where = A.items.sourceText(id) end
    w.items[#w.items + 1] = e
    changed()
    return e
end

function W.remove(e)
    local w = store()
    if not w or not e then return end
    for i = #w.items, 1, -1 do if w.items[i] == e then table.remove(w.items, i) end end
    changed()
end

-- an entry taken off (Arim Loot's star) put back where it was
function W.restore(e, at)
    local w = store()
    if not w or type(e) ~= "table" then return end
    for _, x in ipairs(w.items) do if x == e then return end end
    table.insert(w.items, math.min(tonumber(at) or (#w.items + 1), #w.items + 1), e)
    changed()
end

-- the star: on the list - off, else on. Returns true when added.
function W.toggle(id)
    local e = W.of(id)
    if e then W.remove(e); return false end
    return W.add(id) ~= nil
end
