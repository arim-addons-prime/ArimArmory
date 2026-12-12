local A = ArimArmory
-- Racials: the passive racial spells of a character and their auras the planner counts
-- (Data.lua racials and racialFx, made by Tools\gen.py).
-- Sirus has no stock racials. A character's racials are its zodiac sign ("созвездие"): three
-- passive skills of which it activates ONE (the options of the sign's flyout spell), and for
-- an allied race's sign a fourth choice (+attack power, +spell power or +stamina). The sign is
-- the race's own unless the player picked or bought another. A few races also have a passive
-- spell of their own (the Naga's swimming, the Forsaken's water breathing).
-- An entry: {spell = id, name, icon, fx = D.racialFx[id] or nil, choice = the flyout spell when
-- the entry is one of the options of a sign (nil: always on), active = the player: a choice
-- counts while its aura is on him (true / false); nil for another character}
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
local groups, groupsOf      -- the player's choices (racials.choices) and the list they were made of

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
        out[#out + 1] = entry(r[1], r[2], r[2] == 0 or on[r[1]] == true)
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

---------------------------------------------------------------- the choices
-- the allied races' second choice: one of its options gives attack power
local function isAllied(spells)
    for _, id in ipairs(spells) do
        for _, f in ipairs((D.racialFx and D.racialFx[id]) or {}) do
            if f[1] == 99 then return true end
        end
    end
    return false
end
-- a flyout of the data with the three allied options, for a character that has none
local function anyAllied()
    local best
    for _, list in pairs(D.racials or {}) do
        for _, r in ipairs(list) do
            local f = r[3] or 0
            if f ~= 0 and (not best or f < best) and isAllied({r[1]}) then best = f end
        end
    end
    return best
end

-- The choices of the player: {{flyout = id, title, own = the character has this choice,
-- allied, actual = the option on him now (nil: none seen), options = {entries}}, ...}.
-- A character without an allied race's sign still gets the allied choice (own = false):
-- a set may be counted with it ("what if").
function racials.choices()
    local list = racials.list()
    if groups and groupsOf == list then return groups end
    local out, by = {}, {}
    for _, e in ipairs(list) do
        if e.choice then
            local g = by[e.choice]
            if not g then
                g = {flyout = e.choice, own = true, options = {}}
                by[e.choice] = g
                out[#out + 1] = g
            end
            g.options[#g.options + 1] = e
            if e.active then g.actual = e.spell end
        end
    end
    local hasAllied = false
    for _, g in ipairs(out) do
        local spells = {}
        for _, e in ipairs(g.options) do spells[#spells + 1] = e.spell end
        g.allied = isAllied(spells)
        hasAllied = hasAllied or g.allied
        g.title = g.allied and "Союзная способность" or "Навык созвездия"
    end
    if not hasAllied then
        local f = anyAllied()
        local g = f and {flyout = f, own = false, allied = true, title = "Союзная способность", options = {}}
        for _, id in ipairs((f and optionsOf(f)) or {}) do g.options[#g.options + 1] = entry(id, f, false) end
        if g and g.options[1] then out[#out + 1] = g end
    end
    groups, groupsOf = out, list
    return out
end

-- The racials in effect. live: on the character now. Else under a set's choice (pick =
-- {[flyout] = spell}, Buffs.lua cfg.racial). A choice of the character's own whose option
-- could not be told on him (no aura seen) takes the set's pick on BOTH sides: the pick then
-- says which one he has, and changes no number by itself.
function racials.effective(pick, live)
    local out = {}
    for _, e in ipairs(racials.list()) do
        if not e.choice then out[#out + 1] = e end
    end
    for _, g in ipairs(racials.choices()) do
        local want = type(pick) == "table" and pick[g.flyout] or nil
        local chosen
        if live then chosen = g.actual or (g.own and want) or nil
        else chosen = want or g.actual end
        for _, e in ipairs(g.options) do
            if e.spell == chosen then out[#out + 1] = e end
        end
    end
    return out
end

local function dropAll() ids = nil; cache = nil; groups = nil end
A.on("SPELLS_CHANGED", dropAll)
A.on("LEARNED_SPELL_IN_TAB", dropAll)
-- picking another zodiac option changes an aura, not the spellbook
A.on("UNIT_AURA", function(_, unit) if unit == "player" then cache = nil; groups = nil end end)
A.listen("UNLOAD", function() dropAll(); known = nil end)
