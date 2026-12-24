local A = ArimArmory
-- Racials: the passive racial spells of a character and their auras the planner counts
-- (Data.lua racials and racialFx, made by Tools\gen.py).
-- Sirus has no stock racials. A character's racials are its zodiac sign ("созвездие"): three
-- passive skills of which it activates ONE (the options of the sign's flyout spell), and for
-- an allied race's sign a fourth choice (+attack power, +spell power or +stamina). The sign is
-- the race's own unless the player picked or bought another. A few races also have a passive
-- spell of their own (the Naga's swimming, the Forsaken's water breathing).
-- The sign's passive that is on the character counts as it is, on both sides of a plan: it is
-- not offered as a choice. The allied races' gift is: a set can be counted with any of the
-- three or without (racials.allied).
-- An entry: {spell = id, name, icon, fx = D.racialFx[id] or nil, choice = the flyout spell when
-- the entry is one of the options of a sign (nil: always on), kind = "sp", "ap" or "sta" for an
-- option of the allied gift, active = the player: a choice counts while its aura is on him
-- (true / false); nil for another character}
local D = A.data
local racials = {}
A.racials = racials

local ipairs, pairs, type, tonumber, pcall, rawget = ipairs, pairs, type, tonumber, pcall, rawget
local band = bit.band

local CLASS_ID = {WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7,
    MAGE = 8, WARLOCK = 9, DRUID = 11}

local known      -- every racial passive of the data: [spell] = {classMask, choice}
local ids        -- the player's racials: {{spell, choice}, ...} (the spellbook, the sign, the race)
local cache      -- the player's entries (ids with the auras on him)
local gift, giftOf          -- the allied gift (racials.allied) and the list it was made of

local function knownSet()
    if known then return known end
    known = {}
    for _, list in pairs(D.racials or {}) do
        for _, r in ipairs(list) do
            if not known[r[1]] then known[r[1]] = {r[2] or 0, r[3] or 0} end
        end
    end
    -- the stock racials Sirus switched off: counted only if the spellbook has one
    for id in pairs(D.racialFx or {}) do
        if not known[id] then known[id] = {0, 0} end
    end
    return known
end

local function fitsClass(mask, class)
    local id = CLASS_ID[class or ""]
    return not mask or mask == 0 or not id or band(mask, 2 ^ (id - 1)) ~= 0
end

local function entry(id, choice, active)
    local name, _, icon = GetSpellInfo(id)
    local fxAll = D.racialFx
    return {spell = id, name = name or ("#" .. id), icon = icon, fx = fxAll and fxAll[id] or nil,
        choice = (choice and choice ~= 0) and choice or nil, active = active}
end

-- the options of a zodiac flyout, in the order of the data
local function optionsOf(flyout)
    for _, list in pairs(D.racials or {}) do
        local out
        for _, r in ipairs(list) do
            if r[3] == flyout then out = out or {}; out[#out + 1] = r[1] end
        end
        if out then return out end
    end
end

-- which of the allied races' three gifts a spell is: "sp", "ap", "sta" and its size, or nil.
-- They are the same for every allied race; its flyout is the one with attack power in it.
local function kindOf(id)
    local flyout = (knownSet()[id] or {})[2]
    if not flyout or flyout == 0 then return nil end
    local allied = false
    for _, o in ipairs(optionsOf(flyout) or {}) do
        for _, f in ipairs((D.racialFx and D.racialFx[o]) or {}) do if f[1] == 99 then allied = true end end
    end
    for _, f in ipairs(allied and D.racialFx[id] or {}) do
        if f[1] == 99 then return "ap", f[4] end
        if f[1] == 13 or f[1] == 135 then return "sp", f[4] end
        if f[1] == 29 and f[2] == 2 then return "sta", f[4] end
    end
end
racials.kindOf = kindOf

---------------------------------------------------------------- where the player's come from
-- the spellbook, every tab (the zodiac options are known spells the Sirus spellbook hides
-- behind their flyout). Not IsPassiveSpell: to the client the zodiac passives are spells
-- like any other, the server keeps the chosen one on as an aura.
local function fromSpellbook(set)
    if type(GetNumSpellTabs) ~= "function" or type(GetSpellTabInfo) ~= "function"
        or type(GetSpellLink) ~= "function" then return {} end
    local book = rawget(_G, "BOOKTYPE_SPELL") or "spell"
    local out, seen = {}, {}
    for tab = 1, tonumber(GetNumSpellTabs()) or 0 do
        local _, _, offset, num = GetSpellTabInfo(tab)
        offset, num = tonumber(offset) or 0, tonumber(num) or 0
        for i = offset + 1, offset + num do
            local link = GetSpellLink(i, book)
            local id = type(link) == "string" and tonumber(link:match("spell:(%d+)"))
            if id and set[id] and not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    return out
end

-- the sign the game shows on the player: C_Unit.GetZodiacByDebuff reads the sign's hidden
-- aura, C_ZodiacSign.GetZodiacSignSpells lists its passives (an allied sign's fourth is a
-- flyout: its options)
local function fromZodiac(set)
    local CU, CZ = rawget(_G, "C_Unit"), rawget(_G, "C_ZodiacSign")
    if type(CU) ~= "table" or type(CZ) ~= "table" or type(CU.GetZodiacByDebuff) ~= "function"
        or type(CZ.GetZodiacSignSpells) ~= "function" then return nil end
    local ok, raceID = pcall(CU.GetZodiacByDebuff, "player")
    if not ok or type(raceID) ~= "number" then return nil end
    local ok2, _, passive = pcall(CZ.GetZodiacSignSpells, raceID)
    if not ok2 or type(passive) ~= "table" then return nil end
    local out = {}
    for _, id in ipairs(passive) do
        id = tonumber(id)
        if id and set[id] then
            out[#out + 1] = id
        elseif id then
            for _, o in ipairs(optionsOf(id) or {}) do out[#out + 1] = o end
        end
    end
    return out[1] and out or nil
end

local function playerRace()
    if type(UnitRace) ~= "function" then return nil end
    local _, token = UnitRace("player")
    return token
end

-- the spellbook first; the sign's options, when the spellbook has none, from the game's
-- zodiac functions or else the race's own sign; the race's own spells when the spellbook
-- gives nothing at all (the mock client has no spellbook)
local function playerIds()
    local set = knownSet()
    local ok, book = pcall(fromSpellbook, set)
    if not ok or type(book) ~= "table" then book = {} end
    local out, seen, choices = {}, {}, false
    local function add(id, choice)
        if seen[id] then return end
        seen[id] = true
        out[#out + 1] = {id, choice or 0}
        if choice and choice ~= 0 then choices = true end
    end
    for _, id in ipairs(book) do add(id, set[id][2]) end
    local race, class = playerRace(), A.class()
    local own = (race and D.racials and D.racials[race]) or {}
    if not choices then
        local z = fromZodiac(set)
        if z then
            for _, id in ipairs(z) do add(id, set[id] and set[id][2] or 0) end
        else
            for _, r in ipairs(own) do
                if (r[3] or 0) ~= 0 and fitsClass(r[2], class) then add(r[1], r[3]) end
            end
        end
    end
    if not book[1] then
        for _, r in ipairs(own) do
            if (r[3] or 0) == 0 and fitsClass(r[2], class) then add(r[1], 0) end
        end
    end
    return out
end

-- the auras on the player by spell id
local function aurasOn()
    local on = {}
    if type(UnitBuff) ~= "function" then return on end
    for i = 1, 255 do
        local name, _, _, _, _, _, _, _, _, _, id = UnitBuff("player", i)
        if not name then break end
        if id then on[id] = true end
    end
    return on
end

---------------------------------------------------------------- the API
-- the player's racials: {{spell, name, icon, fx, choice, active}, ...}
function racials.list()
    if cache then return cache end
    ids = ids or playerIds()
    local on = aurasOn()
    local out = {}
    for _, r in ipairs(ids) do
        local e = entry(r[1], r[2], r[2] == 0 or on[r[1]] == true)
        e.kind, e.value = kindOf(r[1])
        out[#out + 1] = e
    end
    cache = out
    return out
end

-- the fx tuples (talentFx format) of the player's racials that are on
function racials.fx()
    local out = {}
    for _, e in ipairs(racials.list()) do
        if e.active ~= false and e.fx then
            for _, f in ipairs(e.fx) do out[#out + 1] = f end
        end
    end
    return out
end

-- the racials of a race from the data alone (another character: its own sign assumed, every
-- option of it listed, active unknown). race: the token UnitRace gives second ("Human")
function racials.forRace(race, class)
    local out = {}
    for _, r in ipairs((race and D.racials and D.racials[race]) or {}) do
        if fitsClass(r[2], class) then out[#out + 1] = entry(r[1], r[3], nil) end
    end
    return out
end

---------------------------------------------------------------- the allied races' gift
local ORDER = {"sp", "ap", "sta"}
-- {own = the character is of an allied race, actual = the gift on him now (nil: none seen),
--  guess = the one that suits his role when the game does not show it, options = {entries}}
-- For another race own is false: a set may still be counted with a gift ("what if").
function racials.allied()
    local list = racials.list()
    if gift and giftOf == list then return gift end
    local a = {own = false, options = {}}
    local by = {}
    for _, e in ipairs(list) do
        if e.kind then
            a.own, by[e.kind] = true, e
            if e.active then a.actual = e.kind end
        end
    end
    if not a.own then
        -- any of the data: the lowest number, so that it is always the same one
        local ids = {}
        for id, r in pairs(knownSet()) do if r[2] ~= 0 and kindOf(id) then ids[#ids + 1] = id end end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local kind, value = kindOf(id)
            if not by[kind] then
                local e = entry(id, knownSet()[id][2], false)
                e.kind, e.value = kind, value
                by[kind] = e
            end
        end
    end
    local best
    for _, k in ipairs(ORDER) do
        local e = by[k]
        if e then
            a.options[#a.options + 1] = e
            if a.own and not a.actual and A.stats and A.stats.value then
                local v = A.stats.value({[k] = e.value})
                if not best or v > best then best, a.guess = v, k end
            end
        end
    end
    gift, giftOf = a, list
    return a
end
-- the gift a set is counted with, and the one the character has: "sp", "ap", "sta" or nil.
-- pick (Buffs.lua cfg.racial): {allied = one of them, or false for none}; nil: as on the
-- character. A gift the game does not show on him is what the set says, on BOTH sides: the
-- pick then tells which one he has, and changes no number by itself.
function racials.gifts(pick)
    local a = racials.allied()
    local want
    if type(pick) == "table" then want = pick.allied end
    local mine = a.own and (a.actual or want or a.guess) or nil
    if want == nil then return mine, mine end
    return want or nil, mine
end

-- The racials in effect: live: on the character now, else under a set's choice (pick).
function racials.effective(pick, live)
    local out = {}
    for _, e in ipairs(racials.list()) do
        if not e.kind and e.active ~= false then out[#out + 1] = e end
    end
    local kind, mine = racials.gifts(pick)
    if live then kind = mine end
    for _, e in ipairs(racials.allied().options) do
        if e.kind == kind then out[#out + 1] = e end
    end
    return out
end

local function dropAll() ids = nil; cache = nil; gift = nil end
A.on("SPELLS_CHANGED", dropAll)
A.on("LEARNED_SPELL_IN_TAB", dropAll)
-- picking another zodiac option changes an aura, not the spellbook
A.on("UNIT_AURA", function(_, unit) if unit == "player" then cache = nil; gift = nil end end)
A.listen("UNLOAD", function() dropAll(); known = nil end)
