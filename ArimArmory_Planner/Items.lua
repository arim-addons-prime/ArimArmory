local A = ArimArmory
-- Items: what the client knows about any item, links, sockets, base stats and the
-- searchable index. Sirus ships a table of every item (ItemsCache: names, quality,
-- level, class, slot, icon) - that is what lets any slot take any item, even one
-- the client has never seen. Full data (stats, sockets) is loaded from the server
-- on demand. Without ItemsCache (another server) the client's own cache is used.
local D = A.data
local items = {}
A.items = items

local format, floor, pairs, ipairs, next, type, tonumber, tostring = string.format, math.floor, pairs, ipairs, next, type, tonumber, tostring
local tinsert, sort = table.insert, table.sort
local max, min, abs = math.max, math.min, math.abs
local GetItemInfo, GetItemStats = GetItemInfo, GetItemStats

---------------------------------------------------------------- slots
-- Paper doll order. side: L / R column, B bottom row.
--   inv: accepted inventory types; ench: an enchant is expected (for warnings);
--   extra: may get an added socket (belt buckle, blacksmith wrist and hand sockets)
A.SLOTS = {
    {slot = 1,  key = "HeadSlot",          name = "Голова",          inv = {1},              side = "L", ench = true},
    {slot = 2,  key = "NeckSlot",          name = "Шея",             inv = {2},              side = "L"},
    {slot = 3,  key = "ShoulderSlot",      name = "Плечи",           inv = {3},              side = "L", ench = true},
    {slot = 15, key = "BackSlot",          name = "Спина",           inv = {16},             side = "L", ench = true},
    {slot = 5,  key = "ChestSlot",         name = "Грудь",           inv = {5, 20},          side = "L", ench = true},
    {slot = 4,  key = "ShirtSlot",         name = "Рубашка",         inv = {4},              side = "L", cosmetic = true},
    {slot = 19, key = "TabardSlot",        name = "Накидка",         inv = {19},             side = "L", cosmetic = true},
    {slot = 9,  key = "WristSlot",         name = "Запястья",        inv = {9},              side = "L", ench = true, extra = true},
    {slot = 10, key = "HandsSlot",         name = "Кисти рук",       inv = {10},             side = "R", ench = true, extra = true},
    {slot = 6,  key = "WaistSlot",         name = "Пояс",            inv = {6},              side = "R", extra = true, buckle = true},
    {slot = 7,  key = "LegsSlot",          name = "Ноги",            inv = {7},              side = "R", ench = true},
    {slot = 8,  key = "FeetSlot",          name = "Ступни",          inv = {8},              side = "R", ench = true},
    {slot = 11, key = "Finger0Slot",       name = "Палец 1",         inv = {11},             side = "R", ench = "ring"},
    {slot = 12, key = "Finger1Slot",       name = "Палец 2",         inv = {11},             side = "R", ench = "ring"},
    {slot = 13, key = "Trinket0Slot",      name = "Аксессуар 1",     inv = {12},             side = "R"},
    {slot = 14, key = "Trinket1Slot",      name = "Аксессуар 2",     inv = {12},             side = "R"},
    {slot = 16, key = "MainHandSlot",      name = "Правая рука",     inv = {13, 17, 21},     side = "B", ench = true},
    {slot = 17, key = "SecondaryHandSlot", name = "Левая рука",      inv = {13, 14, 17, 22, 23}, side = "B", ench = "offhand"},
    {slot = 18, key = "RangedSlot",        name = "Дальний бой",     inv = {15, 25, 26, 28}, side = "B", ench = "ranged"},
}
A.slotDef = {}
for _, s in ipairs(A.SLOTS) do
    A.slotDef[s.slot] = s
    s.accept = {}
    for _, t in ipairs(s.inv) do s.accept[t] = true end
    local id, tex = GetInventorySlotInfo(s.key)
    s.emptyIcon = tex
end
-- the slot an item goes to by its inventory type (the first of a pair; a one-handed weapon:
-- the main hand). nil: it is worn nowhere (bags, ammunition)
local HOME = {[1] = 1, [2] = 2, [3] = 3, [4] = 4, [5] = 5, [20] = 5, [6] = 6, [7] = 7, [8] = 8, [9] = 9, [10] = 10, [11] = 11,
    [12] = 13, [13] = 16, [17] = 16, [21] = 16, [14] = 17, [22] = 17, [23] = 17, [15] = 18, [25] = 18, [26] = 18, [28] = 18,
    [16] = 15, [19] = 19}
function items.homeSlot(inv) return HOME[inv] end
-- slots that count for item level and GearScore
A.GEAR_SLOTS = {1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18}

local INVTYPE = {INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5,
    INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
    INVTYPE_TRINKET = 12, INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15, INVTYPE_CLOAK = 16,
    INVTYPE_2HWEAPON = 17, INVTYPE_BAG = 18, INVTYPE_TABARD = 19, INVTYPE_ROBE = 20, INVTYPE_WEAPONMAINHAND = 21,
    INVTYPE_WEAPONOFFHAND = 22, INVTYPE_HOLDABLE = 23, INVTYPE_AMMO = 24, INVTYPE_THROWN = 25,
    INVTYPE_RANGEDRIGHT = 26, INVTYPE_QUIVER = 27, INVTYPE_RELIC = 28}
items.INVTYPE = INVTYPE

---------------------------------------------------------------- what a class can wear
local ARMOR = {WARRIOR = 4, PALADIN = 4, DEATHKNIGHT = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2,
    PRIEST = 1, MAGE = 1, WARLOCK = 1}
local function set(...) local t = {} for i = 1, select("#", ...) do t[select(i, ...)] = true end return t end
-- weapon subclasses: 0 axe, 1 2h axe, 2 bow, 3 gun, 4 mace, 5 2h mace, 6 polearm, 7 sword, 8 2h sword,
-- 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand
local WEAPONS = {
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
    PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    DEATHKNIGHT = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
    ROGUE = set(0, 2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST = set(4, 10, 15, 19),
    SHAMAN = set(0, 1, 4, 5, 10, 13, 15),
    MAGE = set(7, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19),
    DRUID = set(4, 5, 6, 10, 13, 15),
}
local SHIELD = set("WARRIOR", "PALADIN", "SHAMAN")
local DUAL = set("WARRIOR", "ROGUE", "DEATHKNIGHT", "HUNTER", "SHAMAN")
local RELIC = {PALADIN = 7, DRUID = 8, SHAMAN = 9, DEATHKNIGHT = 10}
local ARMOR_SLOT = set(1, 3, 5, 6, 7, 8, 9, 10, 20)
items.ARMOR = ARMOR

-- may the player's class put this item into that slot?
-- armor: {[subclass] = true} to choose the armor types; nil = the class's own type
-- any: whatever the class (armor nil: every type); a two-hander in the off hand still
-- takes the warrior's talent
function items.usable(classID, subID, invType, slot, class, armor, any)
    class = class or A.class()
    if any then
        if classID == 4 and ARMOR_SLOT[invType] then return armor == nil or armor[subID] == true end
        if classID == 2 and invType == 17 and slot == 17 then return class == "WARRIOR" and A.gear.twoInOne(subID) end
        return true
    end
    if classID == 4 then
        if ARMOR_SLOT[invType] then
            if armor then return armor[subID] == true end
            return subID == ARMOR[class]
        end
        if invType == 14 then return SHIELD[class] == true end
        if invType == 28 then return RELIC[class] == subID end
        return true
    elseif classID == 2 then
        local w = WEAPONS[class]
        if w and not w[subID] then return false end
        if slot == 17 then
            -- a two-hander there is the warrior's "Хватка титана" (the plan's talents tell)
            if invType == 17 then return class == "WARRIOR" and A.gear.twoInOne(subID) end
            if invType == 13 or invType == 22 then return DUAL[class] == true end
        end
        if invType == 25 or (invType == 15) or (invType == 26 and subID ~= 19) then
            return class == "WARRIOR" or class == "ROGUE" or class == "HUNTER"
        end
        if invType == 26 and subID == 19 then return class == "PRIEST" or class == "MAGE" or class == "WARLOCK" end
        return true
    end
    return true
end

---------------------------------------------------------------- item facts
local IC = rawget(_G, "ItemsCache")
-- the name field of this locale; in the game the client keeps each item's link in
-- the other one (Sirus C_Item), so that one is never a name
local RU = GetLocale() == "ruRU"
local NAME_FIELD = RU and 2 or 1
-- Sirus leaves the items nobody can get (tests, other expansions) untranslated: on a
-- Russian client a name without a Russian letter, or no name, keeps them out of the lists
function items.listedName(name)
    if type(name) ~= "string" or name == "" then return false end
    return not RU or name:find("[\208\209]") ~= nil
end
function items.hasDatabase()
    IC = rawget(_G, "ItemsCache")
    return type(IC) == "table"
end

-- name, quality, ilvl, classID, subclassID, invType, icon (any may be nil)
function items.info(id)
    id = tonumber(id)
    if not id or id <= 0 then return end
    local name, _, q, ilvl, _, _, _, _, equipLoc, icon = GetItemInfo(id)
    local c = items.hasDatabase() and IC[id]
    if c then
        local cname = c[NAME_FIELD]
        -- the Sirus GetItemInfo answers "" for an item without a name in this locale
        if name == "" then name = nil end
        if cname == "" then cname = nil end
        return name or cname, q or c[3], ilvl or c[4], c[6], c[7], c[9],
            icon or (c[10] and c[10] ~= "" and ("Interface\\Icons\\" .. c[10])) or nil
    end
    if name then
        local classID, subID
        if GetItemInfoInstant then
            local _, _, _, _, _, cid, sid = GetItemInfoInstant(id)
            classID, subID = cid, sid
        end
        return name, q, ilvl, classID, subID, INVTYPE[equipLoc or ""], icon
    end
end

function items.name(id)
    local name, q = items.info(id)
    return name, q
end

function items.icon(id)
    local _, _, _, _, _, _, icon = items.info(id)
    return icon or (GetItemIcon and GetItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

---------------------------------------------------------------- loading from the server
local pending, failed = {}, {}
local poll
-- An item the server did not give (no answer in 20 s, or a refusal) is not asked for again
-- at once - but not never: after a while it may be asked again (the server was slow, the
-- connection dropped). failed: id -> when it failed.
local FAIL_TTL = 60
local function hasFailed(id)
    local at = failed[id]
    if not at then return false end
    if GetTime() - at > FAIL_TTL then failed[id] = nil return false end
    return true
end
local function anyPending() return next(pending) ~= nil end
-- Lists that need the stats of many items (the stat filter) load them a few at a time,
-- so a slot's whole list is not asked of the server at once. One item asked for (a
-- tooltip, a pick) goes straight out, past the queue.
local BULK = 25
local queue, queued, qHead, qTail = {}, {}, 1, 0
local pump

function items.loaded(id)
    if not id or id <= 0 then return true end
    if IsItemDataCachedByID then
        local ok, cached = pcall(IsItemDataCachedByID, id)
        if ok then return cached and true or false end
    end
    return GetItemInfo(id) ~= nil
end

-- Two kinds of asking: for the window (a worn item, a gem, a pick: ITEMS_LOADED, the whole
-- window counts anew) and for a list only (the stats of a filter, the classes of the rows on
-- screen: LIST_LOADED, the picker alone, at most once in LIST_PAUSE). The second kind comes by
-- the hundred, and a window counted anew with every handful was the stutter of a list just opened.
local notify = A.debounce(0.25, function() A.fire("ITEMS_LOADED") end)
local LIST_PAUSE = 0.6
local listSoon
local function notifyList()
    if not listSoon then listSoon = A.after(LIST_PAUSE, function() listSoon = nil; A.fire("LIST_LOADED") end) end
end
local quiet = {}                 -- [id] = true: asked for by a list only
local asked = 0                  -- how many were asked for since nothing was on its way
local function came(id)
    local forList = quiet[id]
    pending[id], quiet[id] = nil, nil
    if forList then notifyList() else notify() end
end

local scan = CreateFrame("GameTooltip", "ArimArmoryScanTip", UIParent, "GameTooltipTemplate")
scan:SetOwner(UIParent, "ANCHOR_NONE")
items.scanTip = scan

local function startPoll()
    if poll then return end
    poll = A.every(0.5, function(now)
        for id, at in pairs(pending) do
            if items.loaded(id) then
                came(id)
            elseif now - at > 20 then
                failed[id] = GetTime()
                came(id)
            end
        end
        pump()
        if not anyPending() then A.cancel(poll); poll = nil end
    end)
end

-- true when the data is already there; otherwise asks the server and fires
-- ITEMS_LOADED when it arrives
local function send(id)
    pending[id] = GetTime()
    if RequestLoadItemDataByID then
        pcall(RequestLoadItemDataByID, id)
    else
        scan:SetOwner(UIParent, "ANCHOR_NONE")
        scan:SetHyperlink("item:" .. id)
    end
    startPoll()
end
-- forList: only a list needs it (LIST_LOADED)
function items.request(id, forList)
    id = tonumber(id)
    if not id or id <= 0 then return true end
    if items.loaded(id) then return true end
    if hasFailed(id) then return false end
    if not forList then quiet[id] = nil end
    if pending[id] then return false end
    if forList then quiet[id] = true end
    if not queued[id] then asked = asked + 1 end
    send(id)
    return false
end
-- the next ones of the queue go out on the next frame, not from inside the answer: the
-- default item list now reads sets through the queue, so answers come in long runs
local pumpSoon
A.on("ITEM_DATA_LOAD_RESULT", function(_, id, ok)
    if not pending[id] then return end
    if not ok then failed[id] = GetTime() end
    came(id)
    if not pumpSoon then pumpSoon = A.after(0, function() pumpSoon = nil; pump() end) end
end)

-- A background cache hint gets no special weight in the picker or the plan.
function items.warm(id)
    if not id or pending[id] or queued[id] or hasFailed(id) or items.loaded(id) then return false end
    items.request(id)
    return pending[id] ~= nil
end
function items.pendingCount()
    local n = 0
    for _ in pairs(pending) do n = n + 1 end
    return n
end
-- how many of the items asked for are here, of how many; nil when nothing is on its way
function items.loadState()
    local left = items.pendingCount()
    for i = qHead, qTail do if not pending[queue[i]] then left = left + 1 end end
    if left == 0 then asked = 0 return nil end
    asked = max(asked, left)
    return asked - left, asked
end

-- the queue goes out while fewer than BULK requests wait for the server
pump = function()
    if qHead > qTail then return end
    local n = items.pendingCount()
    while n < BULK and qHead <= qTail do
        local id = queue[qHead]
        queue[qHead] = nil
        qHead = qHead + 1
        queued[id] = nil
        if not pending[id] and not hasFailed(id) and not items.loaded(id) then
            quiet[id] = true
            send(id)
            if pending[id] then n = n + 1 end
        end
    end
    if qHead > qTail then queue, qHead, qTail = {}, 1, 0 end
end
-- ask for an item in its turn, for a list (true: the data is there already)
function items.requestLater(id)
    id = tonumber(id)
    if not id or id <= 0 or items.loaded(id) then return true end
    if hasFailed(id) or pending[id] or queued[id] then return false end
    queued[id] = true
    asked = asked + 1
    qTail = qTail + 1
    queue[qTail] = id
    pump()
    return false
end
-- the data of this item will not come (the server does not know it)
function items.failed(id) return hasFailed(id) end

---------------------------------------------------------------- links
-- An entry is what a slot holds: {id, ench, gems = {g1, g2, g3, g4}, suffix, unique, lvl, extra}
function items.parse(link)
    if type(link) ~= "string" then return end
    local id, ench, g1, g2, g3, g4, suf, uniq, lvl = link:match("item:(%-?%d+):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*):?(%-?%d*)")
    id = tonumber(id)
    if not id or id <= 0 then return end
    return {id = id, ench = tonumber(ench) or 0,
        gems = {tonumber(g1) or 0, tonumber(g2) or 0, tonumber(g3) or 0, tonumber(g4) or 0},
        suffix = tonumber(suf) or 0, unique = tonumber(uniq) or 0, lvl = tonumber(lvl) or 0}
end

function items.copy(e)
    if not e then return end
    local g, gi = e.gems or {}, e.gemItems
    -- extra: true an added socket, false switched off by hand (a gem left past the item's own
    -- sockets is then not in the set), nil not decided; enchWait: the enchant is not read yet
    return {id = e.id, ench = e.ench or 0, gems = {g[1] or 0, g[2] or 0, g[3] or 0, g[4] or 0},
        suffix = e.suffix or 0, unique = e.unique or 0, lvl = e.lvl or 0, extra = e.extra, refit = e.refit,
        enchWait = e.enchWait or nil,
        -- which gem item sits in each socket, when known (links only hold the gem's enchant)
        gemItems = gi and {gi[1], gi[2], gi[3], gi[4]} or nil}
end

function items.same(a, b)
    if not a or not b then return a == b end
    if a.id ~= b.id or (a.ench or 0) ~= (b.ench or 0) or (a.suffix or 0) ~= (b.suffix or 0) then return false end
    if (a.extra and true or false) ~= (b.extra and true or false) then return false end
    local ga, gb = a.gems or {}, b.gems or {}
    for i = 1, 4 do if (ga[i] or 0) ~= (gb[i] or 0) then return false end end
    return true
end

-- the item itself, without enchant and gems (random suffix kept)
function items.baseString(e)
    return format("item:%d:0:0:0:0:0:%d:%d:%d", e.id, e.suffix or 0, e.unique or 0, e.lvl or 0)
end
-- everything the slot holds, for tooltips and the model. Gems past the item's sockets
-- (left from the item the slot held before) stay out: the game would show them.
function items.fullString(e, slot)
    local g, n = e.gems or {}, items.socketSpan(e, slot)
    local function gem(i) return i <= n and g[i] or 0 end
    return format("item:%d:%d:%d:%d:%d:%d:%d:%d:%d", e.id, e.ench or 0, gem(1), gem(2), gem(3), gem(4),
        e.suffix or 0, e.unique or 0, e.lvl or 0)
end
-- a chat link the server accepts: only the real item, as the game itself builds it
function items.chatLink(e)
    local _, link = GetItemInfo(items.baseString(e))
    if not link then _, link = GetItemInfo(e.id) end
    return link
end

---------------------------------------------------------------- base stats
local STATKEY = {
    ITEM_MOD_MANA_SHORT = "mana", ITEM_MOD_HEALTH_SHORT = "health", ITEM_MOD_AGILITY_SHORT = "agi",
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi",
    ITEM_MOD_STAMINA_SHORT = "sta", ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def", ITEM_MOD_DODGE_RATING_SHORT = "dodge",
    ITEM_MOD_PARRY_RATING_SHORT = "parry", ITEM_MOD_BLOCK_RATING_SHORT = "block",
    ITEM_MOD_HIT_MELEE_RATING_SHORT = "hit", ITEM_MOD_HIT_RANGED_RATING_SHORT = "hit",
    ITEM_MOD_HIT_SPELL_RATING_SHORT = "hit", ITEM_MOD_HIT_RATING_SHORT = "hit",
    ITEM_MOD_CRIT_MELEE_RATING_SHORT = "crit", ITEM_MOD_CRIT_RANGED_RATING_SHORT = "crit",
    ITEM_MOD_CRIT_SPELL_RATING_SHORT = "crit", ITEM_MOD_CRIT_RATING_SHORT = "crit",
    ITEM_MOD_HASTE_MELEE_RATING_SHORT = "haste", ITEM_MOD_HASTE_RANGED_RATING_SHORT = "haste",
    ITEM_MOD_HASTE_SPELL_RATING_SHORT = "haste", ITEM_MOD_HASTE_RATING_SHORT = "haste",
    ITEM_MOD_RESILIENCE_RATING_SHORT = "resil", ITEM_MOD_EXPERTISE_RATING_SHORT = "exp",
    ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "fap", ITEM_MOD_SPELL_POWER_SHORT = "sp",
    ITEM_MOD_POWER_REGEN0_SHORT = "mp5", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5",
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "arp", ITEM_MOD_HEALTH_REGEN_SHORT = "hp5",
    ITEM_MOD_HEALTH_REGENERATION_SHORT = "hp5", ITEM_MOD_SPELL_PENETRATION_SHORT = "spen",
    ITEM_MOD_BLOCK_VALUE_SHORT = "bv", RESISTANCE0_NAME = "armor",
}
local SOCKETKEY = {EMPTY_SOCKET_RED = "red", EMPTY_SOCKET_YELLOW = "yellow", EMPTY_SOCKET_BLUE = "blue",
    EMPTY_SOCKET_META = "meta", EMPTY_SOCKET_PRISMATIC = "prismatic", EMPTY_SOCKET_NO_COLOR = "prismatic"}

local baseCache = {}
-- stats of the bare item (no gems, no enchant), plus .dps/.speed for weapons and
-- .sockets = {"red", ...} counted by GetItemStats. nil while not loaded.
function items.baseStats(e)
    local key = items.baseString(e)
    local c = baseCache[key]
    if c then return c end
    if not items.request(e.id) then return nil end
    local raw = GetItemStats(key)
    if not raw then return nil end
    local st, counts = {}, {}
    local oldSpell
    for k, v in pairs(raw) do
        local s = STATKEY[k]
        if s then
            st[s] = (st[s] or 0) + v
        elseif SOCKETKEY[k] then
            counts[SOCKETKEY[k]] = (counts[SOCKETKEY[k]] or 0) + v
        elseif k == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then
            st.dps = v
        elseif k == "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" then
            oldSpell = v
        end
    end
    -- items from before 3.0 list spell damage and healing apart: the damage part is the spell power
    if oldSpell and not st.sp then st.sp = oldSpell end
    st._sockets = counts
    baseCache[key] = st
    return st
end

-- The stats of an item for a list filter: its own stats once its data is in (asked for in
-- its turn, items.requestLater), nil while it loads; nil and true when it never will.
local NO_STATS = {_sockets = {}}
-- An item just loaded may give no stats for a moment (GetItemStats answers nil): that is
-- "still loading", asked again shortly. Only an item that gives none after a while has none.
local noStatsAt = {}
local askAgain = A.debounce(1.5, function() A.fire("LIST_LOADED") end)
function items.statsOf(id)
    if not id then return nil, true end
    if not items.loaded(id) then
        if hasFailed(id) then return nil, true end
        items.requestLater(id)
        return nil
    end
    local st = items.baseStats({id = id})
    if st then noStatsAt[id] = nil return st end
    local at = noStatsAt[id]
    if not at then at = GetTime(); noStatsAt[id] = at end
    if GetTime() - at < 5 then askAgain() return nil end
    return NO_STATS
end

---------------------------------------------------------------- sockets and socket bonus
-- The order of the sockets and the bonus text are read from the item's tooltip.
local socketText
local function socketNames()
    if socketText then return socketText end
    socketText = {}
    for key, color in pairs(SOCKETKEY) do
        local s = rawget(_G, key)
        if type(s) == "string" and s ~= "" then socketText[A.lower(s)] = color end
    end
    return socketText
end
local bonusPrefix
local function prefix()
    if bonusPrefix then return bonusPrefix end
    local s = rawget(_G, "ITEM_SOCKET_BONUS") or "При соответствии цвета: %s"
    bonusPrefix = s:gsub("%%s", "")
    return bonusPrefix
end

-- Sirus items may carry a passive "Если на персонаже:" effect that is a SPELL, not a part
-- of the item's own stats ("ТГ - Скорость": +30 haste rating on a wrist): GetItemStats
-- does not have it. The item's own ratings are written as such lines too, so every plain
-- line is read - one stat raised by a number, with no chance and no time in it - and what
-- the lines give beyond the item's own stats is the spells' (items.sockets: equip).
-- Returns the stats of the line and true when it says it does not stack with itself.
local EQUIP_NOT = {"шанс", "вероятн", "может", "могут", " сек", "мин.", "минут", "когда", "после", " при ", "течение",
    "заряд", "урон", "раз в", "облик", "("}      -- "(": "рейтинг крит. удара (заклинания)": the item's own, and not one stat's words
-- what such a line may give: ratings and powers (an item's primary stats are never written so)
local EQUIP_KEY = {haste = true, crit = true, hit = true, exp = true, arp = true, def = true, dodge = true, parry = true,
    block = true, bv = true, resil = true, sp = true, ap = true, rap = true, spen = true}
function items.equipLine(text)
    local pre = rawget(_G, "ITEM_SPELL_TRIGGER_ONEQUIP") or "Если на персонаже:"
    text = A.plain(text or "")
    if text:sub(1, #pre) ~= pre or not A.parseStats then return nil end
    local low = A.lower((text:sub(#pre + 1):gsub("^[ \t\r\n]+", "")))
    local first = low:match("^([^%.\n]*)") or low
    for _, w in ipairs(EQUIP_NOT) do
        if first:find(w, 1, true) then return nil end
    end
    local st = A.parseStats(first)
    local n = 0
    for k in pairs(st) do
        if not EQUIP_KEY[k] then return nil end
        n = n + 1
    end
    if n ~= 1 then return nil end
    return st, low:find("не суммируется", 1, true) ~= nil
end

local socketCache = {}
-- "Уникальный использующийся" (the item itself: its id) or "Уникальный использующийся
-- предмет: Кольца союза (1)" (one of a kind: the kind's name); nil for other lines. Only
-- what allows a single piece counts here: two of a kind of two may be worn.
local uniqueWords
local function uniqueKey(text, id)
    if not uniqueWords then
        local function word(key, default) local s = rawget(_G, key); return type(s) == "string" and s ~= "" and s or default end
        local function pattern(s)
            s = s:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0")
            return "^" .. s:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
        end
        uniqueWords = {[word("ITEM_UNIQUE", "Уникальный")] = true, [word("ITEM_UNIQUE_EQUIPPABLE", "Уникальный использующийся")] = true,
            kinds = {pattern(word("ITEM_LIMIT_CATEGORY_MULTIPLE", "Уникальный использующийся предмет: %s (%d)")),
                pattern(word("ITEM_LIMIT_CATEGORY", "Уникальный: %s (%d)"))}}
    end
    if uniqueWords[text] then return id end
    for _, p in ipairs(uniqueWords.kinds) do
        local kind, n = text:match(p)
        if kind then return tonumber(n) == 1 and kind or nil end
    end
end
-- {colors = {"red", "blue", ...}, bonusText = "+6 к силе" or nil, bonus = stats or nil,
--  unique = what only one piece of may be worn (uniqueKey) or nil,
--  equip = stats of the item's passive spells or nil, equipSolo = {stat = true} of those
--  that do not stack with the same effect of another item}
-- nil while the item is not loaded
function items.sockets(e)
    local key = items.baseString(e)
    local c = socketCache[key]
    if c then return c end
    local base = items.baseStats(e)
    if not base then return nil end
    local names, pre = socketNames(), prefix()
    local colors, bonusText = {}, nil
    local lines, solo, unique = {}, {}, nil
    scan:SetOwner(UIParent, "ANCHOR_NONE")
    scan:ClearLines()
    scan:SetHyperlink(key)
    for i = 2, scan:NumLines() do
        local fs = _G["ArimArmoryScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text then
            local est, one = items.equipLine(text)
            for k, v in pairs(est or {}) do
                lines[k] = (lines[k] or 0) + v
                if one then solo[k] = true end
            end
            -- some clients colour the socket lines with codes: compare the bare words
            text = A.plain(text):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
            local color = names[A.lower(text)]
            if color then
                colors[#colors + 1] = color
            elseif text:sub(1, #pre) == pre then
                bonusText = text:sub(#pre + 1)
            elseif not unique then
                unique = uniqueKey(text, e.id)
            end
        end
    end
    -- the tooltip may hide sockets on some clients: fall back to the counts
    local total = 0
    for _, n in pairs(base._sockets) do total = total + n end
    if #colors ~= total then
        colors = {}
        for _, color in ipairs({"meta", "red", "yellow", "blue", "prismatic"}) do
            for _ = 1, base._sockets[color] or 0 do colors[#colors + 1] = color end
        end
    end
    c = {colors = colors, bonusText = bonusText, bonus = bonusText and items.statsForText(bonusText) or nil, unique = unique}
    -- what the "Если на персонаже" lines give beyond the item's own stats
    for k, v in pairs(lines) do
        local extra = v - (base[k] or 0)
        if extra > 0 then
            c.equip = c.equip or {}
            c.equip[k] = extra
            if solo[k] then c.equipSolo = c.equipSolo or {}; c.equipSolo[k] = true end
        end
    end
    socketCache[key] = c
    return c
end

-- how many gems the entry can hold: the item's own sockets and the added one (belt
-- buckle, blacksmith socket); nil while the item is not loaded
function items.socketCount(e)
    local sock = items.sockets(e)
    return sock and #sock.colors + (e.extra and 1 or 0) or nil
end
-- How many of an entry's gem places count: the one rule of the sums (gear.compute), the
-- tooltip, the list of differences. The item's own sockets, the added one (the belt's
-- buckle, the smith's), and - on an item as it was read from the game - the gems past them:
-- those sit in sockets the server added (a ring may have one on Sirus). Not counted: gems
-- carried over from another item (refit), and a gem left past the item's sockets where the
-- added socket was switched off by hand (extra == false).
-- slot: where the entry sits (nil: the added socket goes by the entry's flag alone)
function items.socketSpan(e, slot)
    local def = slot and A.slotDef and A.slotDef[slot] or nil
    if def and def.cosmetic then return 0 end
    local canExtra = not def or def.extra
    local last, g = 0, e.gems or {}
    for i = 4, 1, -1 do if (g[i] or 0) > 0 then last = i break end end
    local sock = items.sockets(e)
    local own = (sock and #sock.colors or 0) + ((e.extra and canExtra) and 1 or 0)
    if not sock then return e.refit and 0 or math.max(own, last) end
    if not e.refit and last > own and not (canExtra and e.extra == false) then return last end
    return own
end

-- stats of an enchant text such as "+8 к силе": the client's own enchants first,
-- the text parser for anything else
local byText, textClash
local function sameStats(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k, v in pairs(b) do if a[k] ~= v then return false end end
    return true
end
function items.statsForText(text)
    if not byText then
        byText, textClash = {}, {}
        -- several enchants may share a text: the lowest id answers, whatever the order the
        -- table is walked in (the same numbers every session)
        local ids = {}
        for id in pairs(D.ench) do ids[#ids + 1] = id end
        sort(ids)
        for _, id in ipairs(ids) do
            local e = D.ench[id]
            local t, st = e[1], e[2]
            if t and st and next(st) then
                if not byText[t] then byText[t] = st
                elseif not sameStats(byText[t], st) then textClash[t] = true end
            end
        end
    end
    text = A.plain(text)
    -- One text, enchants with other numbers behind it («+10 к рейтингу меткости» is 20 in one
    -- and 10 in another): the text's own numbers are what the player reads - they are taken.
    if textClash[text] and A.parseStats then
        local st = A.parseStats(text)
        if next(st) then return st end
    end
    return byText[text] or (A.parseStats and A.parseStats(text)) or {}
end

---------------------------------------------------------------- gems
-- colour masks: 1 meta, 2 red, 4 yellow, 8 blue (a purple gem is 10, prismatic 14)
local SUBCLASS_COLOR = {[0] = 2, [1] = 8, [2] = 4, [3] = 10, [4] = 12, [5] = 6, [6] = 1, [7] = 0, [8] = 14}
items.SOCKET_MASK = {meta = 1, red = 2, yellow = 4, blue = 8, prismatic = 14}

-- Item links of 3.3.5 keep the ENCHANT of each gem, not the gem item: a slot entry
-- holds those enchant ids, and the gem item is found through the client's data.
local gemByEnch, uniqueByEnch
-- Learning a gem from its enchant is safe only if there is exactly one
-- corresponding item in the data. Never persist a best-quality guess.
function items.uniqueGem(ench)
    if not ench or ench <= 0 then return end
    if not uniqueByEnch then
        uniqueByEnch = {}
        local function put(effect, id)
            local prev = uniqueByEnch[effect]
            if prev ~= nil and prev ~= id then uniqueByEnch[effect] = false
            else uniqueByEnch[effect] = id end
        end
        for id, v in pairs(D.gem) do put(v[1], id) end
        for id, versions in pairs(D.gemVar) do for _, effect in ipairs(versions) do put(effect, id) end end
    end
    return uniqueByEnch[ench] or nil
end
local function gemIndex()
    if gemByEnch then return gemByEnch end
    gemByEnch = {}
    local db = items.hasDatabase() and IC
    for gid, v in pairs(D.gem) do
        local cur = gemByEnch[v[1]]
        -- prefer a gem the server knows, then the better quality
        local better = not cur
        if cur and db then
            local a, b = db[gid], db[cur]
            if a and not b then better = true
            elseif a and b and (a[3] or 0) > (b[3] or 0) then better = true end
        end
        if better then gemByEnch[v[1]] = gid end
    end
    -- the other versions of a gem (Sirus keeps several enchants, other values, per gem),
    -- when the data lists them
    for gid, vs in pairs(D.gemVar or {}) do
        for _, ench in ipairs(vs) do
            if not gemByEnch[ench] then gemByEnch[ench] = gid end
        end
    end
    return gemByEnch
end
function items.gemItemOf(ench) return gemIndex()[ench] end

-- A gem's tier: what it gives in units of a primary stat. +30 haste, +35 spell power,
-- +45 stamina, +60 attack power and a 15 + 15 mixed gem are one tier (Sirus raises
-- every stat of a tier together). only: count just these stats (the picker's ticks).
local TIER_MUL = {sta = 2 / 3, ap = .5, rap = .5, fap = 0, sp = 6 / 7, spen = .8, mp5 = 2, bv = 1 / 3,
    armor = 0, health = 0, mana = 0, hp5 = 0, wdmg = 0}
function items.gemTier(st, only)
    local n = 0
    for k, v in pairs(st or {}) do
        if not only or only[k] then n = n + v * (TIER_MUL[k] or 1) end
    end
    return n
end
-- the kind a gem is listed under (items.GEM_KINDS)
local JEWELCRAFTING = 755
local function kindOf(g)
    local q, ilvl = g.quality or 0, g.ilvl or 0
    -- special gems: the epic and legendary ones of 80, the rare (blue) ones of 80 apart
    if g.meta then
        if q < 3 or ilvl < 80 then return "old" end
        return q >= 4 and "meta" or "meta3"
    end
    -- black diamonds are of item level 264, the charged ones of 277 and up
    if g.black then return ilvl >= 270 and "charged" or "black" end
    local st = g.stats or {}
    local tier = items.gemTier(st)
    -- all-stats gems (the tears): +15 to all is a gem of the +30 tier
    if (st.str or 0) > 0 and st.str == st.agi and st.str == st.int and st.str == st.spi then tier = st.str * 2 end
    -- Dragon's Eye (+40..+56, the realm keeps one) and the stronger Chimera's Eye
    if g.skill == JEWELCRAFTING then return tier >= 58 and "jc2" or "jc" end
    if tier < 1 then return "old" end              -- resistances, procs only
    -- the rounding of mixed gems blurs +36 and +40; Sirus gives those tiers their own
    -- item levels (90 and 303; +25 and +30 are 88). The +44 tier above them (newer
    -- clients: item level 250, under the cap, though not out) is a kind of its own.
    if tier >= 42.5 then return "t44" end
    if ilvl >= 300 or tier >= 39 then return "t40"
    elseif ilvl >= 90 or tier >= 33 then return "t36"
    elseif tier >= 27.5 then return "t30" elseif tier >= 22.5 then return "t25" end
    return "old"
end

local function fillGem(g, ench, itemID, cacheOnly)
    local en = D.ench[ench]
    local name, q, ilvl, _, subID, _, icon
    local row = cacheOnly and IC and IC[itemID]
    if row then
        name, q, ilvl, subID = row[NAME_FIELD], row[3], row[4], row[7]
        if row[10] and row[10] ~= "" then icon = "Interface\\Icons\\" .. row[10] end
    elseif itemID then name, q, ilvl, _, subID, _, icon = items.info(itemID) end
    g.id, g.ench = itemID, ench
    g.name = name or (en and en[1]) or ("#" .. ench)
    g.quality, g.ilvl = q, ilvl
    g.icon = icon or [[Interface\Icons\INV_Misc_Gem_01]]
    local color = D.gemColor[ench] or (itemID and D.gem[itemID] and D.gem[itemID][2]) or SUBCLASS_COLOR[subID or -1]
    -- a gem enchant the data does not know: prismatic is only a stand-in, so such a gem
    -- counts for no colour (meta gem conditions) and is not held against its socket
    g.color = color or 14
    g.colorGuess = color == nil or nil
    if en then
        g.text, g.stats = en[1], en[2]
        g.proc = en[3] and en[3]:find("p") and true or nil
        g.cond = (en[4] or 0) > 0 and en[4] or nil
        g.skill, g.rank = en[5], en[6]
    end
    g.stats = g.stats or {}
    g.meta = g.color == 1
    -- Sirus black diamonds: legendary prismatic gems ("ЧБ")
    g.black = (q == 5 and g.color == 14) or (name and A.lower(name):find("черный бриллиант", 1, true) ~= nil) or false
    g.kind = kindOf(g)
    return g
end

-- Which version of a gem this realm gives (D.gemVar: one gem item, several enchants with
-- other values, e.g. a black diamond from +40 to +64): the one seen worn, else the one
-- the gem's own tooltip names (its bonus line), else the first one.
local realmVersion = {}
local function isVersion(itemID, ench)
    local v = D.gem[itemID]
    if v and v[1] == ench then return true end
    for _, e in ipairs(D.gemVar[itemID] or {}) do if e == ench then return true end end
    return false
end
-- kinds of gems seen worn (by you or a player you inspected): out on this realm,
-- whatever their item level says (items.gemOut)
local wornKind = {}
-- Reconstruct tiers on first use from this realm's real items. DBC is only a
-- dictionary of possible effects. A guessed version is not saved as observed.
local function learnGem(id, ench)
    local v = D.gem[id]
    if not v then return end
    if ench and isVersion(id, ench) then realmVersion[id] = ench else ench = v[1] end
    local g = fillGem({}, ench, id, true)
    if g.kind then wornKind[g.kind] = math.max(wornKind[g.kind] or 0, g.ilvl or 0) end
end
local loadedKinds
local function restoreKinds()
    if loadedKinds then return end
    local records = A.realm.current()
    if not records or not items.hasDatabase() then return end
    loadedKinds = true
    for id, v in pairs(records) do
        if IC[id] and IC[id][6] == 3 then learnGem(id, v.e) end
    end
end
function items.noteGemVersion(itemID, ench)
    if itemID and ench and D.gem[itemID] then
        local g = items.gemItem(itemID, ench)
        -- the highest item level seen worn per kind (items.gemOut opens the kind up to it)
        if g and g.kind then wornKind[g.kind] = math.max(wornKind[g.kind] or 0, g.ilvl or 0) end
    end
    if itemID and ench and D.gemVar[itemID] and isVersion(itemID, ench) then realmVersion[itemID] = ench end
end
-- the enchant, and true when it is only a guess (the gem's data has not arrived yet)
local function versionOf(itemID, preview)
    restoreKinds()
    local v, vs = D.gem[itemID], D.gemVar[itemID]
    if not vs then return v and v[1] end
    local known = realmVersion[itemID]
    if known then return known end
    if preview and IsItemDataCachedByID and not items.loaded(itemID) then return v and v[1] or vs[1], true end
    local byText = {}
    for _, e in ipairs(vs) do
        local en = D.ench[e]
        if en and en[1] and not byText[en[1]] then byText[en[1]] = e end
    end
    local tip = items.scanTip
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip:SetHyperlink("item:" .. itemID)
    for i = 2, tip:NumLines() do
        local fs = _G["ArimArmoryScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        local e = text and byText[(A.plain(text):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", ""))]
        if e then realmVersion[itemID] = e; return e end
    end
    if not items.loaded(itemID) then items.request(itemID) end
    return v and v[1] or vs[1], true
end
items.gemVersion = versionOf

local gemCache, gemItemCache = {}, {}
-- the gem behind a gem enchant id (as it sits in an item link)
-- {id = gem item or nil, ench, name, quality, icon, color, stats, text, cond, skill, rank, meta, black}
function items.gem(ench)
    ench = tonumber(ench)
    if not ench or ench <= 0 then return end
    local g = gemCache[ench]
    if g then return g end
    g = fillGem({}, ench, gemIndex()[ench])
    gemCache[ench] = g
    return g
end
-- the same for one gem item of the picker (several items may share one enchant); with
-- ench, that version of it: Sirus keeps several enchants (other values) for one gem
function items.gemItem(itemID, ench, preview)
    local v = D.gem[itemID]
    if not v then return end
    -- no version asked (the picker): the one this realm gives
    local guess
    if not ench then ench, guess = versionOf(itemID, preview) end
    local key = ench == v[1] and itemID or (itemID .. ":" .. ench)
    local g = not guess and gemItemCache[key]
    if g then return g end
    g = fillGem({}, ench, itemID, preview)
    g.guess = guess
    if g.name and g.id and not guess then gemItemCache[key] = g end
    return g
end

-- the gem in socket i of a slot entry. The link's enchant may be a version of the gem
-- the data does not know; the gem item the client named (e.gemItems) then gives the
-- icon and the name. A hint left over from another gem is not trusted.
function items.socketGem(e, i)
    local ench = e and e.gems and e.gems[i] or 0
    if ench <= 0 then return end
    local hint = e.gemItems and e.gemItems[i]
    local v = hint and D.gem[hint]
    if v then
        local known = gemIndex()[ench]
        -- the same item, or a version the data does not list (it has the item's colour)
        if v[1] == ench or known == hint or (known == nil and D.gemColor[ench] == v[2]) then
            return items.gemItem(hint, ench)
        end
    end
    return items.gem(ench)
end

-- can the gem go into a socket of that colour at all (the game allows any gem in
-- any coloured socket, meta gems only into meta sockets)
function items.gemFits(g, color)
    if not g then return false end
    if color == "meta" then return g.meta end
    return not g.meta
end
-- does the gem count for the socket bonus
function items.gemMatches(g, color)
    if not g then return false end
    local m = items.SOCKET_MASK[color] or 0
    if color == "prismatic" then return not g.meta end
    return bit.band(g.color or 0, m) ~= 0
end

-- Worth listing at all: epic and better; uncommon gems are of no use at 80. The rare
-- special gems of 80 have a kind of their own (meta3, hidden unless the settings show it).
function items.gemListed(g)
    return g ~= nil and (g.quality or 0) >= (g.meta and 3 or 4)
end

-- The kinds of the picker, in the order of the settings. What a kind shows follows the
-- realm's progress by itself (items.gemOut); lock: weaker than today's gems, hidden
-- until ticked; later: a tier after today's ones whose item level tells nothing (none,
-- or the +44 tier's 250). A tick in the settings overrides all that. Favourites and the
-- gem in the socket always show.
items.GEM_KINDS = {
    {key = "t30", label = "Камни +30", tip = "Обычные камни +30, например сердолик, зефирит, алицит, гессонит, яшма, камень ночи."},
    {key = "t25", label = "Камни +25", tip = "Треснутые: на ступень ниже +30."},
    {key = "jc", label = "Око дракона", tip = "Камни ювелиров."},
    {key = "black", label = "Черные бриллианты", tip = "ЧБ: легендарные камни для любого цветного гнезда."},
    {key = "charged", label = "Заряженные ЧБ", tip = "ЗЧБ: заряженные черные бриллианты."},
    {key = "meta", label = "Особые камни", tip = "Эпические и легендарные камни для особого гнезда."},
    {key = "t36", label = "Камни +36", tip = "Совершенные: ступень после +30.", later = true},
    {key = "t40", label = "Камни +40", tip = "Зачарованные."},
    {key = "t44", label = "Камни +44", tip = "Ступень после +40.", later = true},
    {key = "jc2", label = "Глаз химеры", tip = "Камни ювелиров ступени +36.", later = true},
    {key = "meta3", label = "Особые синие", tip = "Редкие особые камни 80 уровня: алмазы небесного сияния, землеправителя.", lock = true},
    {key = "old", label = "Старые камни", tip = "+20 и слабее: камни прошлых дополнений и ранних этапов.", lock = true},
}
local kindByKey = {}
for _, k in ipairs(items.GEM_KINDS) do kindByKey[k.key] = k end
function items.gemKindInfo(key) return kindByKey[key] end

-- Sirus gives the gems of its later phases a gear item level (black diamonds 264, the
-- charged ones 277 and 303, the +40 tier 303): those are out up to the realm's cap like
-- loot. A gem of such a kind without one (the +40 tear) takes its kind's lowest level.
local GEAR_LEVEL = 200
local kindLevel                      -- kind -> lowest gear level of its listed gems (once per data load)
local function levelOfKind(key)
    if not kindLevel then
        kindLevel = {}
        for id, spec in pairs(D.gem) do
            local g = (not IC or IC[id]) and fillGem({}, spec[1], id, true)
            local l = g and g.kind and g.ilvl or 0
            if l >= GEAR_LEVEL and items.gemListed(g) and items.listedName(g.name)
                and (not kindLevel[g.kind] or l < kindLevel[g.kind]) then kindLevel[g.kind] = l end
        end
    end
    return kindLevel[key]
end
-- out on this realm: a gem of its kind seen worn, or its level
-- (its own or its kind's) within the cap; a later kind waits for one of its gems worn
function items.gemOut(g, key)
    restoreKinds()
    if g and g.id and A.realm.has(g.id) then return true end
    key = key or (g and g.kind)
    -- a worn gem opens its kind up to its gear level (one without stands for the kind's
    -- lowest): a worn 277 charged diamond says nothing of the 303 ones
    local worn = wornKind[key]
    if worn then
        local upTo = worn >= GEAR_LEVEL and worn or levelOfKind(key)
        local own = g and (g.ilvl or 0) >= GEAR_LEVEL and g.ilvl
        if not (upTo and own and own > upTo) then return true end
    end
    local k = kindByKey[key]
    if k and k.later then return false end
    local level = g and (g.ilvl or 0) >= GEAR_LEVEL and g.ilvl or levelOfKind(key)
    if level then
        local cap = items.progressCap()
        return not cap or level <= cap
    end
    return true
end

-- the player's choice for a kind: true hidden, false shown, nil none
local function choice(key)
    local t = A.db and A.db.gemLock
    if type(t) ~= "table" then return nil end
    local v = t[key]
    if type(v) == "boolean" then return v end
end
-- hidden without a choice: a weaker kind, or one not out yet (a whole kind: none of its gems)
local function autoLocked(key)
    local k = kindByKey[key]
    if k and k.lock then return true end
    return not items.gemOut(nil, key)
end
-- hidden from the picker? The player's choice (A.db.gemLock), else as the progress says
function items.gemLocked(key)
    local v = choice(key)
    if v ~= nil then return v end
    return autoLocked(key)
end
-- one gem: shown, and why not ("choice" in the settings, "lock" weaker, "later" not out)
function items.gemShown(g)
    local v = choice(g.kind)
    if v ~= nil then return not v, v and "choice" or nil end
    local k = kindByKey[g.kind]
    if k and k.lock then return false, "lock" end
    if items.gemOut(g) then return true end
    return false, "later"
end
-- for the settings: every kind in order, {key, label, tip, locked, override, note}
function items.gemCategories()
    local out = {}
    local cap = items.progressCap()
    for i, k in ipairs(items.GEM_KINDS) do
        local auto, v = autoLocked(k.key), choice(k.key)
        local locked = auto
        if v ~= nil then locked = v end
        local note
        if v ~= nil and v ~= auto then
            note = (v and "Скрыты" or "Показаны") .. ": ваш выбор (*). Щелчок вернет как по прогрессу мира."
        elseif k.lock then
            note = "Скрыты, пока не отмечены."
        elseif wornKind[k.key] then
            note = "Этот тип камней встречался на вашем мире. Уровни проверяются отдельно."
        else
            local level = not k.later and levelOfKind(k.key)
            if level and cap then
                note = (auto and "Скрыты, пока не выйдут" or "Показаны") .. ": ур. " .. level .. ", открыто до " .. cap .. "."
            elseif auto then
                note = "Пока нет подтверждения. Учитываются экипировка, сумки, добыча, торговцы, аукцион и рецепты."
            else
                note = "Показаны: уже вышли."
            end
        end
        out[i] = {key = k.key, label = k.label, tip = k.tip, locked = locked, override = v ~= nil and v ~= auto, note = note}
    end
    return out
end
-- a choice equal to what the progress says is no choice: two clicks give the automatic state back
function items.setGemLock(key, locked)
    if not kindByKey[key] or not A.db then return end
    if type(A.db.gemLock) ~= "table" then A.db.gemLock = {} end
    locked = locked and true or false
    if locked == autoLocked(key) then A.db.gemLock[key] = nil else A.db.gemLock[key] = locked end
    A.fire("GEM_LOCK_CHANGED", key, locked)
end

-- favourite gems (account-wide, by gem item): first in the picker, never hidden
function items.favGem(id)
    local t = A.db and A.db.favGems
    return id ~= nil and type(t) == "table" and t[id] == true
end
function items.setFavGem(id, on)
    if not id or not A.db then return end
    if type(A.db.favGems) ~= "table" then A.db.favGems = {} end
    A.db.favGems[id] = on and true or nil
end

---------------------------------------------------------------- item sets
local itemSet
function items.setOf(id)
    if not itemSet then
        itemSet = {}
        for sid, s in pairs(D.sets) do
            for _, iid in ipairs(s[2]) do itemSet[iid] = sid end
        end
    end
    return itemSet[id]
end

---------------------------------------------------------------- the classes an item is for
-- Tier and PvP set pieces are for one class: the tooltip names it ("Классы: Паладин"), and
-- the game lets no other class put them on; crafted sets and the ring or trinket ones name
-- none. No client table holds it: ItemsCache has no such field, and D.sets lists only some
-- versions of the sets (of 579 plate helms in a list 60 are in it - no Sanctified T10, no
-- faction T9 copy, no Furious or Relentless PvP piece). So it is told, in this order, by the
-- tier (items.tierOf), by the name and the slot (every version of a piece is named alike, of
-- the PvP sets only the season's word differs: D.itemClass and what this account has read),
-- and by the item's own line, once its data is in. The server is asked for that only for the
-- rows on screen (items.learnClasses): to ask for a whole slot meant hundreds of answers.
local CLASS_WORDS = {
    WARRIOR = {"Воин", "Warrior"}, PALADIN = {"Паладин", "Paladin"}, HUNTER = {"Охотник", "Охотница", "Hunter"},
    ROGUE = {"Разбойник", "Разбойница", "Rogue"}, PRIEST = {"Жрец", "Жрица", "Priest"},
    DEATHKNIGHT = {"Рыцарь смерти", "Death Knight"}, SHAMAN = {"Шаман", "Шаманка", "Shaman"},
    MAGE = {"Маг", "Mage"}, WARLOCK = {"Чернокнижник", "Чернокнижница", "Warlock"}, DRUID = {"Друид", "Druid"},
}
local classByName, classesPrefix
local itemClasses = {}               -- [id] = what readClasses found
local function trim(s) return (s:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")) end
local function classWords()
    if classByName then return classByName end
    classByName = {}
    local function add(name, token)
        if type(name) == "string" and name ~= "" and type(token) == "string" then classByName[A.lower(name)] = token end
    end
    for token, names in pairs(CLASS_WORDS) do for _, n in ipairs(names) do add(n, token) end end
    -- the client's own names (both forms) and the player's: the line may use either
    for _, key in ipairs({"LOCALIZED_CLASS_NAMES_MALE", "LOCALIZED_CLASS_NAMES_FEMALE"}) do
        local t = rawget(_G, key)
        if type(t) == "table" then for token, n in pairs(t) do add(n, token) end end
    end
    local name, token = UnitClass("player")
    add(name, token)
    local s = rawget(_G, "ITEM_CLASSES_ALLOWED")
    classesPrefix = (type(s) == "string" and s:find("%s", 1, true) and s or "Классы: %s"):gsub("%%s.*$", "")
    return classByName
end
-- the classes a loaded item's tooltip names ("PALADIN", "WARRIOR DEATHKNIGHT"), "" for
-- none; a name this list does not know counts as "?" (some class, never the player's)
local function readClasses(id)
    local byName = classWords()
    scan:SetOwner(UIParent, "ANCHOR_NONE")
    scan:ClearLines()
    scan:SetHyperlink("item:" .. id)
    for i = 2, scan:NumLines() do
        local fs = _G["ArimArmoryScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text then
            text = trim(A.plain(text))
            if text:sub(1, #classesPrefix) == classesPrefix then
                local out = {}
                for n in text:sub(#classesPrefix + 1):gmatch("[^,]+") do
                    out[#out + 1] = byName[A.lower(trim(n))] or "?"
                end
                return out[1] and table.concat(out, " ") or "?"
            end
        end
    end
    return ""
end
-- "name#type" -> classes: what the client had read when the addon was made, and what this
-- account has read since (kept: only the pieces of some class, A.db.setClass)
local classNames
local freeNames = {}                 -- read in this session: for every class
local function classKey(id)
    local c = IC and IC[id]
    local name, inv
    if c then name, inv = c[NAME_FIELD], c[9]
    else
        local n, _, _, _, _, i = items.info(id)
        name, inv = n, i
    end
    if name and name ~= "" and inv then return name .. "#" .. inv end
end
local function namedClasses(id)
    local key = classKey(id)
    if not key then return nil end
    local who = A.db and A.db.setClass[key]
    if who then return who end
    if freeNames[key] then return "" end
    if not classNames then
        classNames = {}
        for classes, list in pairs(D.itemClass or {}) do
            for k in list:gmatch("[^|]+") do classNames[k] = classes == "-" and "" or classes end
        end
    end
    who = classNames[key]
    if who == nil and key:find("гладиатор", 1, true) then
        local head, tail = key:match("^(.-)[^ ]+ (гладиатор.*)$")
        if head then who = classNames[head .. "* " .. tail] end
    end
    return who
end
local function learn(id)
    local who = readClasses(id)
    itemClasses[id] = who
    local key = classKey(id)
    if key and not who:find("?", 1, true) then
        if who == "" then freeNames[key] = true
        elseif A.db and namedClasses(id) ~= who then A.db.setClass[key] = who end
    end
    return who
end
---------------------------------------------------------------- the tier sets
-- D.tiers (generated from the client's tables): players say "Т4.3" for the third step of the
-- fourth tier, but neither the item's name nor its level says so (T5.1 and T10.3 are both 277).
local tierIndex                      -- {order = {step, ...}, step = {[key] = step}, item = {[id] = step}, class = {[id] = "PALADIN"}}
local function tierData()
    if tierIndex then return tierIndex end
    local t = {order = {}, step = {}, item = {}, class = {}}
    for i, s in ipairs(D.tiers or {}) do
        local step = {key = s.key, tier = s.key:match("^%d+"), label = "Т" .. s.key, level = s.level, from = s.from or {}, n = i}
        t.order[i], t.step[s.key] = step, step
        for class in pairs(ARMOR) do
            for a, b in (s[class] or ""):gmatch("(%d+)%-?(%d*)") do
                a = tonumber(a)
                step.first = step.first or a
                for id = a, tonumber(b) or a do t.item[id], t.class[id] = step, class end
            end
        end
    end
    tierIndex = t
    return t
end
-- the step an item belongs to ({key = "4.3", label = "Т4.3", level = 271, ...}) and its class
function items.tierOf(id)
    local t = tierData()
    return t.item[id], t.class[id]
end
-- The steps a search names, {[key] = true}, and the rest of its words: "т4.3", "Т4,3", "т 4.3",
-- "тир 4", "t10.2", "4.3". A tier alone means all its steps. nil and the text when none is named.
local TIER_WORD = {["т"] = true, ["тир"] = true, ["тира"] = true, ["t"] = true, ["tier"] = true}
function items.tierQuery(text)
    local t, found, rest, words = tierData(), nil, {}, {}
    for w in A.lower(A.fixTyped(text)):gmatch("[^ \t\r\n]+") do words[#words + 1] = w end
    -- "n4/3" is "т4.3" typed with the Latin layout on
    local function tierWord(w) return TIER_WORD[w] or TIER_WORD[A.otherLayout(w) or ""] end
    local function name(v, bare)
        v = v:gsub("[,/%?]", "."):gsub("%.+$", "")
        if t.step[v] and not (bare and not v:find(".", 1, true)) then
            found = found or {}
            found[v] = true
            return true
        end
        local any
        if not bare then
            for _, step in ipairs(t.order) do
                if step.tier == v then found = found or {}; found[step.key], any = true, true end
            end
        end
        return any
    end
    local i = 1
    while i <= #words do
        local w = words[i]
        local head, num = w:match("^([^0-9]*)(%d+[%.,/%?]?%d*[%.,/%?]*)$")
        if num and (head == "" and name(num, true) or tierWord(head) and name(num)) then i = i + 1
        elseif tierWord(w) and words[i + 1] and words[i + 1]:find("^%d+[%.,/%?]?%d*[%.,/%?]*$") and name(words[i + 1]) then i = i + 2
        else rest[#rest + 1] = w; i = i + 1 end
    end
    if not found then return nil, text end
    return found, table.concat(rest, " ")
end
-- Whom the item is for: "PALADIN ..." (some classes), "" (any class), nil while that is not
-- known: its tooltip is read then, or its data asked for in its turn, unless noAsk (second
-- value true: it never comes, the server does not know it).
function items.classesOf(id, noAsk)
    local who = itemClasses[id]
    if who then return who end
    who = namedClasses(id)
    if who then itemClasses[id] = who return who end
    if hasFailed(id) then return nil, true end
    if noAsk then return nil, false end
    if items.loaded(id) then return learn(id) end
    items.requestLater(id)
    return nil, false
end
-- The items of a list whose classes are not known (ask: {[id] = true}, emptied as they are
-- read). Those on screen (shown: ids) are read or asked for at once; of the rest only the
-- ones the client has already are read, a few in a frame. LIST_LOADED when one of them turns
-- out to be another class's: it leaves the list.
local reader
function items.learnClasses(ask, shown)
    if reader then reader:SetScript("OnUpdate", nil); reader = nil end
    if not ask or not next(ask) then return end
    local class, gone = A.class(), false
    local function read(id)
        ask[id] = nil
        if items.classFits(id, class) == false then gone = true end
    end
    for _, id in ipairs(shown or {}) do
        if ask[id] then
            if items.loaded(id) then read(id)
            elseif hasFailed(id) then ask[id] = nil
            else items.requestLater(id) end
        end
    end
    local key
    reader = A.job(function()
        for _ = 1, 10 do
            local id = next(ask, key)
            if not id then return true end
            key = id
            if items.loaded(id) then
                -- the next key is taken from this one: it is cleared, not lost
                read(id)
                return false
            end
        end
    end, 2, function() reader = nil; if gone then notifyList() end end)
end
-- may this class put the item on as far as the tooltip's classes go: true, false (it is
-- for other classes only), nil while that is not known yet (second value: it never will be)
function items.classFits(id, class, noAsk)
    -- a tier piece: the addon's own table knows, nothing is asked of the server
    local _, own = items.tierOf(id)
    if own then return own == (class or A.class()) end
    local who, never = items.classesOf(id, noAsk)
    if who == nil then return nil, never end
    if who == "" then return true end
    return (" " .. who .. " "):find(" " .. (class or A.class()) .. " ", 1, true) ~= nil
end

---------------------------------------------------------------- the wishlist
-- Kept by Wish.lua (A.wish); the picker and the tooltips ask through these.
function items.wishlist() return A.wish.index() end
function items.wishOf(id, name, wl) return A.wish.of(id, name, wl) end
function items.wishHex() return A.wish.hex() end

---------------------------------------------------------------- where an item drops
-- The Sirus journal knows the boss, the instance and the difficulty of raid loot, and
-- which instance difficulties are open on this realm (the world's progress).
local encInstance = {}           -- encounterID -> instanceID
local function instanceOf(encounterID)
    local v = encInstance[encounterID]
    if v == nil then
        local ok, _, _, _, _, _, instanceID = pcall(EJ_GetEncounterInfo, encounterID)
        v = ok and instanceID or false
        encInstance[encounterID] = v
    end
    return v or nil
end

-- encounterID, instanceID, difficultyID (nil when the journal does not list the item)
function items.drop(id)
    if type(EJ_GetLootInfo) ~= "function" then return end
    local ok, _, encounterID, _, _, _, _, _, _, difficultyID = pcall(EJ_GetLootInfo, id)
    if not ok or not encounterID then return end
    return encounterID, instanceOf(encounterID), difficultyID
end

local openCache = {}
-- Loot filed under a difficulty the realm's list does not name (all of Hyjal's is under
-- the first, the list has its 25 only) follows the instance: open if any of it is.
function items.instanceOpen(instanceID, difficultyID)
    if not instanceID then return true end
    local key = instanceID * 10 + (difficultyID or 0)
    local v = openCache[key]
    if v == nil then
        v = true
        local EJ = C_EncounterJournal
        if EJ and EJ.GetInstanceInfoEx then
            local ok, isOpen, _, _, lvl = pcall(EJ.GetInstanceInfoEx, instanceID, difficultyID)
            -- what the journal answers for a difficulty it does not list: open, level 0
            if ok and isOpen and difficultyID and (tonumber(lvl) or 0) == 0 then
                ok, isOpen = pcall(EJ.GetInstanceInfoEx, instanceID)
            end
            if ok and isOpen == false then v = false end
        end
        openCache[key] = v
    end
    return v
end

local DIFF_NAME = {[1] = "10 об.", [2] = "25 об.", [3] = "10 гер.", [4] = "25 гер."}
items.DIFF_NAME = DIFF_NAME
local function isRaid(instanceID)
    if not EJ_InstanceIsRaidByID then return false end
    local ok, raid = pcall(EJ_InstanceIsRaidByID, instanceID)
    return ok and raid and true or false
end

function items.source(id)
    local encounterID, instanceID, difficultyID = items.drop(id)
    if not encounterID then return end
    local ok, boss = pcall(EJ_GetEncounterInfo, encounterID)
    if not ok or not boss then return end
    local where
    if instanceID then
        local ok3, name = pcall(EJ_GetInstanceInfo, instanceID)
        if ok3 then where = name end
        if where and isRaid(instanceID) and DIFF_NAME[difficultyID or 0] then where = where .. ", " .. DIFF_NAME[difficultyID] end
    end
    return boss, where
end

-- The journal's other answer (Sirus C_EncounterJournal, the one ArimLoot asks): the raid,
-- the boss and the difficulties by their game names.
local function journalDrops(id)
    local CE = rawget(_G, "C_EncounterJournal")
    if type(CE) ~= "table" or type(CE.GetItemSourceDrops) ~= "function" then return end
    local ok, raid, boss, modes = pcall(CE.GetItemSourceDrops, id)
    if not ok or type(boss) ~= "string" or boss == "" then return end
    local out = {}
    for _, text in ipairs(type(modes) == "table" and modes or {}) do
        local short
        for d = 1, 4 do
            if text == rawget(_G, "RAID_DIFFICULTY" .. d) then short = DIFF_NAME[d] end
        end
        if type(text) == "string" and text ~= "" then out[#out + 1] = short or text end
    end
    local where = type(raid) == "string" and raid ~= "" and raid or nil
    if where and out[1] then where = where .. ", " .. table.concat(out, "/") end
    return boss, where
end

-- "Лорд Ребрад (Цитадель Ледяной Короны, 25 об.)": who drops the item, for its tooltip.
-- The journal first, its other answer next, then what ArimLoot noted with a wish.
function items.sourceText(id)
    id = tonumber(id)
    if not id then return end
    local boss, where = items.source(id)
    if not boss then boss, where = journalDrops(id) end
    if boss then return boss .. (where and (" (" .. where .. ")") or "") end
    local wish = items.wishOf and items.wishOf(id)
    if wish and type(wish.where) == "string" and wish.where ~= "" then return wish.where end
end
---------------------------------------------------------------- Mythic+ (keystone) loot
-- D.mplus (tools/ArimArmory-Tools/update_release.py): which seasonal dungeon a family of
-- items (one name and slot, one id per item level) drops in, and per realm which keystone
-- gives which item level by the client's journal. The client has every level from 200 to
-- 303 for every realm: which of them this realm gives now, only the server's reward table
-- says (C_MythicPlus.GetRewardLevelForDifficultyLevel, weekly first): the end of a run at
-- key L gives one item level, the weekly chest of key L another. Above its last level the
-- table repeats that level: those count as "and higher". The table comes after login: until
-- then the one kept from the last session counts, and without it the journal's levels.
local srcEnc, srcDiff = {}, {}       -- item -> encounter, difficulty (journal loot only)
local newFamilies = {}
items.keyWarning = "Вещи из ключей и недельного сундука. В списке только те уровни, которые сейчас дают ключи на вашем мире: по таблице наград сервера, а пока она не пришла - по журналу игры."
-- the marks of the journal's rows by realm id (C_RealmInfo): 9 Scourge, 33 Algalon,
-- 57 Sirus x5, 42 Soulseeker, 22 Neverest x3
local REALM_MARK = {[9] = 4, [33] = 8, [57] = 16, [42] = 32, [22] = 64}
local function realmMark()
    local svc = rawget(_G, "C_Service")
    if type(svc) ~= "table" or type(svc.GetRealmID) ~= "function" then return nil end
    return REALM_MARK[tonumber(svc.GetRealmID()) or 0]
end
-- Presentation filter only. It must never affect equipment, inspection, imports
-- or the resolver. Explicit raid sources take precedence over a name collision.
-- Returns the dungeons of a keystone item (nil for any other) and its family's key.
local function keyFamily(id, name, inv)
    if not (name and inv) then
        local c = IC and IC[id]
        if c then name, inv = c[NAME_FIELD], c[9] end
    end
    if not (name and inv) then return nil end
    local k = name .. "#" .. inv
    local enc = srcEnc[id]
    local info = enc and items.instances[encInstance[enc]]
    if info and info.raid then return nil, k end
    local mp = D.mplus
    return (mp and mp.fam and mp.fam[k]) or newFamilies[k], k
end
function items.isKeystone(id, name, inv)
    return keyFamily(id, name, inv) ~= nil
end
local rewards                        -- {run = {[L] = ilvl}, week = {[L] = ilvl}, top = L}
local function season()
    local MP = rawget(_G, "C_MythicPlus")
    if type(MP) ~= "table" or type(MP.GetCurrentSeason) ~= "function" then return nil end
    local ok, s = pcall(MP.GetCurrentSeason)
    s = ok and tonumber(s) or nil
    return s and s > 0 and s or nil
end
-- the table kept from an earlier session on this realm (the same season, if both know it)
local function keptRewards()
    local _, key = A.realm.current()
    local all = A.db and A.db.keyRewards
    local r = key and type(all) == "table" and all[key]
    if type(r) ~= "table" or type(r.run) ~= "table" or type(r.week) ~= "table" then return nil end
    local now = season()
    if now and r.season and now ~= r.season then return nil end
    r.top = tonumber(r.top) or 40
    return r
end
-- the reward table, and whether the server gave it in this session
local function rewardTable()
    if rewards then return rewards, true end
    local MP = rawget(_G, "C_MythicPlus")
    local get = type(MP) == "table" and MP.GetRewardLevelForDifficultyLevel
    if type(get) ~= "function" then return nil end
    local run, week, top, any = {}, {}, 2, false
    for L = 2, 40 do
        local ok, w, e = pcall(get, L)
        if not ok then w, e = 0, 0 end
        w, e = tonumber(w) or 0, tonumber(e) or 0
        if w > 0 or e > 0 then any = true end
        run[L], week[L] = e, w
        if L > 2 and (run[L] ~= run[L - 1] or week[L] ~= week[L - 1]) then top = L end
    end
    -- nothing yet: the server sends it after login, ask again next time
    if not any then return keptRewards(), false end
    rewards = {run = run, week = week, top = top}
    local _, key = A.realm.current()
    if key and A.db then
        if type(A.db.keyRewards) ~= "table" then A.db.keyRewards = {} end
        A.db.keyRewards[key] = {run = run, week = week, top = top, season = season(), t = time()}
    end
    return rewards, true
end
-- what the journal says of this realm's keystones: {run = {[ilvl] = {first, last key}},
-- week = {[ilvl] = true}, seen = {[ilvl] = true}}, nil for a realm without them
local function keyLadder()
    local mark, mp = realmMark(), D.mplus
    return mark and type(mp) == "table" and type(mp.realm) == "table" and mp.realm[mark] or nil
end
-- true while the levels come from the client's journal, not from the server
function items.keyGuess() return rewardTable() == nil end
-- "13", "13-14", "15 и выше" for the keys of a table that give this item level
local function keysText(t, ilvl, top)
    local lo, hi
    for L = 2, 40 do
        if t[L] == ilvl then lo = lo or L; hi = L end
    end
    if not lo then return nil end
    if hi >= top and lo >= top then return lo .. " и выше" end
    if hi >= top then return lo .. "-" .. top .. " и выше" end
    return lo == hi and tostring(lo) or (lo .. "-" .. hi)
end
-- "ключ 13 - Крепость Драк'Тарон", "недельный сундук - ...": nil for an item that is no keystone loot
function items.mplusText(id)
    local mp = D.mplus
    if type(mp) ~= "table" or type(mp.fam) ~= "table" then return nil end
    local name, _, ilvl, _, _, inv = items.info(id)
    if not name or not inv then return nil end
    local where = keyFamily(id, name, inv)
    if not where then return nil end
    local places = {}
    for i in tostring(where):gmatch("%d+") do
        local iid = tonumber(i)
        places[#places + 1] = (mp.inst and mp.inst[iid]) or ("#" .. i)
    end
    local dungeons = table.concat(places, ", ")
    local what
    local r = ilvl and rewardTable()
    if r then
        local keys = keysText(r.run, ilvl, r.top)
        if keys then what = "ключ " .. keys
        else
            keys = keysText(r.week, ilvl, r.top)
            if keys then what = "недельный сундук (ключ " .. keys .. ")" end
        end
    else
        local ladder = keyLadder()
        local l = ladder and ladder.run and ladder.run[ilvl]
        if l then what = "ключ " .. (l[1] == l[2] and tostring(l[1]) or (l[1] .. "-" .. l[2]))
        elseif ladder and ladder.week and ladder.week[ilvl] then what = "недельный сундук" end
    end
    return (what and (what .. " - ") or "") .. dungeons
end

-- the tooltip line itself: a keystone item says the key (or the weekly chest) and the
-- dungeon instead of the journal's pseudo-boss; what is not out says why
function items.addSourceLine(tip, id)
    local mp = items.mplusText(id)
    local text = not mp and items.sourceText(id) or nil
    if mp then
        tip:AddLine("Эпохальный+: " .. mp, 1, .6, .25, true)
        if items.keyGuess() then tip:AddLine("Таблица наград сервера еще не пришла, ключ указан по журналу игры.", 1, .8, .4, true) end
    elseif text then tip:AddLine("Добыча: " .. text, .6, .8, 1, true) end
    local why = items.releaseText(id)
    if why then tip:AddLine(why, 1, .5, .3, true) end
    return mp ~= nil or text ~= nil
end

---------------------------------------------------------------- the searchable index
-- Built once in the background: item ids grouped by inventory type, and the gems.
-- Kept: epic and better, item level 200 and above. What is not out yet on this realm
-- (closed raid difficulties, anything above its progress) is held back when the lists
-- are asked for, so a raid opening needs no new index. Shirts and tabards have no
-- stats: any of them is kept and shown.
-- 303 is a conservative fallback for unknown sources when no journal is present.
-- It never limits indexing, new raid levels or confirmed items.
items.MIN_QUALITY, items.MIN_ILVL, items.MAX_ILVL = 4, 200, 303
function items.worthListing(q, ilvl, inv)
    if inv == 4 or inv == 19 then return true end
    return (q or 0) >= items.MIN_QUALITY and (ilvl or 0) >= items.MIN_ILVL
end
local index, building, onBuilt = nil, false, {}
local indexedTable, revision, countItems, countGems, unmapped = nil, 0, 0, 0, 0
items.gemList = {}
items.instances = {}                 -- instanceID -> {id, name, raid, encounters = {encounterID -> name}, order}

function items.indexReady() return index ~= nil end

---------------------------------------------------------------- the world's progress
-- The best item level out on this realm now: the best of the raid difficulties the
-- journal lists as open here (Sirus keeps that list per realm: Neverest x3 has Ruby
-- Sanctum 25 at 271). The best loot of a difficulty may lie a step above its listed
-- level (the Lich King 25 heroic gives 284 in a 277 raid): its journal loot found by the
-- index counts up to that step. Everything above (a later phase's raids, weekly chests,
-- vendors) is held back until the realm or a confirmed item says otherwise.
local STEP, CAP_TTL = 7, 60
local entryLevels = {}               -- instance * 10 + difficulty -> {[item level] = true} of its loot
local capValue, capAt, plainValue
-- the cap, and the best open difficulty that is not heroic: the level of the realm's vendors
local function journalCap()
    local EJ = C_EncounterJournal
    if not (EJ and EJ.GetInstanceInfoEx) then return nil end
    local ids, seen = {}, {}
    local function note(id) if type(id) == "number" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    -- every instance of the journal when the client keeps its table, else those with loot
    local all = rawget(_G, "JOURNALINSTANCE")
    if type(all) == "table" then for id in pairs(all) do note(id) end end
    for id in pairs(items.instances) do note(id) end
    local best, normal
    for _, inst in ipairs(ids) do
        if isRaid(inst) then
            for diff = 1, 4 do
                local ok, isOpen, _, _, lvl = pcall(EJ.GetInstanceInfoEx, inst, diff)
                lvl = ok and tonumber(lvl) or 0
                -- level 0: the journal does not list this difficulty for the realm
                if isOpen and lvl > 0 then
                    local top = lvl
                    if diff <= 2 and (not normal or lvl > normal) then normal = lvl end
                    for l in pairs(entryLevels[inst * 10 + diff] or {}) do
                        if l > top and l <= lvl + STEP then top = l end
                    end
                    if not best or top > best then best = top end
                end
            end
        end
    end
    return best, normal
end
-- the cap, or nil when nothing is held back (no such journal). Read again every minute
-- and when the journal reloads its realm data, so a raid opening shows without a restart.
function items.progressCap()
    local now = GetTime()
    if not capAt or now - capAt > CAP_TTL then
        capAt, openCache = now, {}
        local cap, normal = journalCap()
        -- without the realm's list: the best open journal loot, as before (none: no cap)
        if not cap and index and (items.bestOpenIlvl or 0) < items.MAX_ILVL then cap = items.bestOpenIlvl end
        capValue = cap
        -- Gear without a known source (vendors, crafting, PvP) goes up to the level of the
        -- realm's plain raids and of its weekly keystone chest, whichever is lower: heroic
        -- raids run ahead of the vendors. The client also has the later seasons' gear.
        local r, ladder, week = rewardTable(), keyLadder(), nil
        if r then for L = 2, 40 do week = max(week or 0, r.week[L] or 0) end
        elseif ladder then for l in pairs(ladder.week or {}) do week = max(week or 0, l) end end
        if week and week > 0 then normal = min(normal or week, week) end
        plainValue = cap and normal and min(cap, normal) or nil
    end
    return capValue
end
function items.vendorLevel() items.progressCap(); return plainValue end
do
    local f = CreateFrame("Frame")
    if f.RegisterCustomEvent and pcall(f.RegisterCustomEvent, f, "EJ_DUNGEON_INFO_EX_UPDATE") then
        -- the journal got its realm data anew: the cap, the open difficulties and the
        -- difficulties of each item are read again, an open list follows
        f:SetScript("OnEvent", function()
            capAt = nil
            if items.journalChanged then items.journalChanged() end
        end)
    end
end
local band, lshift = bit.band, bit.lshift
---------------------------------------------------------------- the proof from the realm itself
-- What A.realm has met, read once per change: the keystone levels, the versions of loot that
-- differs per realm, and the item ids by level (the client adds a series in one run of ids).
local evidence
local SERIES = 60                    -- ids of one series lie no further apart
local function realmEvidence()
    if evidence then return evidence end
    evidence = {keys = {}, version = {}, ids = {}, tiers = {}}
    if not items.hasDatabase() then return evidence end
    for id in pairs(A.realm.current() or {}) do
        local c = IC[id]
        if c and (c[6] == 2 or c[6] == 4) and c[4] then
            local where, fam = keyFamily(id)
            local step = items.tierOf(id)
            if step then evidence.tiers[step.key] = true end
            if where then evidence.keys[c[4]] = true
            else
                local t = evidence.ids[c[4]]
                if not t then t = {}; evidence.ids[c[4]] = t end
                t[#t + 1] = id
                for inst, v in pairs(D.versions or {}) do
                    if type(v.fam) == "table" and v.fam[fam] then
                        local k = inst .. ":" .. c[4]
                        evidence.version[k] = (evidence.version[k] or 0) + 1
                    end
                end
            end
        end
    end
    return evidence
end
-- does the realm give keystone loot of this item level now
local function keyLevelOut(level)
    local r = rewardTable()
    if r then
        for L = 2, 40 do if r.run[L] == level or r.week[L] == level then return true end end
    else
        local l = keyLadder()
        if l and ((l.run and l.run[level]) or (l.week and l.week[level]) or (l.seen and l.seen[level])) then return true end
    end
    return realmEvidence().keys[level] == true
end
-- Loot that has a version per realm (D.versions: Tol'Garod and the world's caches). The
-- journal answers for every realm's version alike. true / false, nil: no such loot.
local function versionOut(fam, level)
    local mark = realmMark()
    if not mark or not fam then return nil end
    for inst, v in pairs(D.versions or {}) do
        if type(v.fam) == "table" and v.fam[fam] then
            local own = v.realm and v.realm[mark]
            if not own then return nil end
            for d, set in pairs(own) do
                if set[level] and (d == 0 or items.instanceOpen(inst, d)) then return true end
            end
            return (realmEvidence().version[inst .. ":" .. level] or 0) >= 2
        end
    end
    return nil
end
-- an item without a source above the vendors' level: two of its series met on the realm, or
-- a series known to be sold there
local function seriesOut(id, level)
    local n = 0
    for _, other in ipairs(realmEvidence().ids[level] or {}) do
        if other ~= id and abs(other - id) <= SERIES then n = n + 1 end
    end
    if n >= 2 then return true end
    local mark = realmMark()
    for _, s in ipairs(D.versions and D.versions.series or {}) do
        if s[1] == mark and s[2] == level and id >= s[3] and id <= s[4] then return true end
    end
    return false
end
-- the original game's late gear (Ulduar to Ruby Sanctum), before anything Sirus added
local function original(id) return id >= 36000 and id <= 56806 end

-- The difficulties an item drops on, as bits (difficulty d: 2^(d-1)). The journal files an
-- item under one difficulty (EJ_GetLootInfo); its other answer names every mode (Sirus
-- C_EncounterJournal.GetItemSourceDrops: Karazhan loot drops on both). Read when first asked.
local srcMask = {}
local function diffMask(id)
    local m = srcMask[id]
    if m then return m end
    m = 0
    local d = srcDiff[id]
    if d and d >= 1 and d <= 4 then m = lshift(1, d - 1) end
    local CE = rawget(_G, "C_EncounterJournal")
    if type(CE) == "table" and type(CE.GetItemSourceDrops) == "function" then
        local ok, _, _, modes = pcall(CE.GetItemSourceDrops, id)
        if ok and type(modes) == "table" then
            for _, text in ipairs(modes) do
                for k = 1, 4 do
                    if text == rawget(_G, "RAID_DIFFICULTY" .. k) and band(m, lshift(1, k - 1)) == 0 then m = m + lshift(1, k - 1) end
                end
            end
        end
    end
    srcMask[id] = m
    return m
end
items.diffMask = diffMask
-- changes with everything the lists are made of (the index, what is out, the keystone levels):
-- a list made before is not good any more
local stamp = 0
function items.listStamp() return stamp .. "/" .. tostring(items.progressCap()) .. "/" .. tostring(plainValue) end
local journalRefresh = A.debounce(0.5, function() stamp = stamp + 1; if A.fillPicker then A.fillPicker(true) end end)
function items.journalChanged()
    srcMask, openCache, capAt, rewards, evidence = {}, {}, nil, nil, nil
    journalRefresh()
end

-- is any of these difficulties (bits) of a raid named by the realm's own list and open
local function raidOpen(inst, bits)
    local ej = rawget(_G, "C_EncounterJournal")
    if not (inst and ej and ej.GetInstanceInfoEx) then return false end
    for d = 1, 4 do
        if band(bits, lshift(1, d - 1)) ~= 0 then
            local ok, opened, _, _, l = pcall(ej.GetInstanceInfoEx, inst, d)
            if ok and opened and (tonumber(l) or 0) > 0 then return true end
        end
    end
    return false
end
-- A step of a tier is out as a whole: its pieces are all made of the same tokens. One piece
-- met on the realm proves it, or an open raid the tokens drop in. The pieces themselves
-- have no source in the journal, so by their level alone T4.3 (271) would wait for ever.
local function tierOut(step)
    if realmEvidence().tiers[step.key] then return true end
    local key = "tier" .. step.key
    local v = openCache[key]
    if v == nil then
        v = false
        for inst, bits in pairs(step.from) do if raidOpen(inst, bits) then v = true break end end
        openCache[key] = v
    end
    return v
end
-- every step, in order: {key, label, level, tier, out = does the realm give it now}
function items.tierSteps()
    local cap, out = items.progressCap(), {}
    for i, step in ipairs(tierData().order) do
        out[i] = {key = step.key, label = step.label, level = step.level, tier = step.tier, out = tierOut(step)
            or (step.level <= (cap or items.MAX_ILVL) and (not (cap and plainValue) or step.level <= plainValue or original(step.first or 0)))}
    end
    return out
end
-- has a slot pieces of any of these steps
function items.slotHasTier(slot, steps)
    local def = A.slotDef[slot]
    if not (def and index and steps) then return false end
    for _, inv in ipairs(def.inv) do
        for _, id in ipairs(index[inv] or {}) do
            local step = items.tierOf(id)
            if step and steps[step.key] then return true end
        end
    end
    return false
end

-- Is the item out on this realm: true or false, and why ("seen", "tier", "key", "version",
-- "raid", "plain"; "nokey", "noversion", "closed", "level", "unproven", "notier"). A proof
-- from the realm itself comes first, then the source the item has, its level last.
local function release(id, ilvl, cap, name, inv)
    if A.realm.has(id) then return true, "seen" end
    local level = tonumber(ilvl) or 0
    local step = items.tierOf(id)
    if step and tierOut(step) then return true, "tier" end
    local where, fam = keyFamily(id, name, inv)
    if where then
        if keyLevelOut(level) then return true, "key" end
        return false, "nokey"
    end
    local version = versionOut(fam, level)
    if version ~= nil then return version, version and "version" or "noversion" end
    local enc = srcEnc[id]
    local inst = enc and encInstance[enc]
    if level > (cap or items.MAX_ILVL) then
        -- A named open raid difficulty is stronger evidence than the guessed ilvl step.
        local ej = rawget(_G, "C_EncounterJournal")
        if not (inst and items.instances[inst] and items.instances[inst].raid and ej and ej.GetInstanceInfoEx) then
            return false, step and "notier" or "level"
        end
        if raidOpen(inst, diffMask(id)) then return true, "raid" end
        return false, "closed"
    end
    if enc == nil then
        if cap and plainValue and level > plainValue and not original(id) and not seriesOut(id, level) then
            return false, step and "notier" or "unproven"
        end
        return true, "plain"
    end
    if items.instanceOpen(inst, srcDiff[id]) then return true, "raid" end
    local m = diffMask(id)
    for d = 1, 4 do
        if d ~= srcDiff[id] and band(m, lshift(1, d - 1)) ~= 0 and items.instanceOpen(inst, d) then return true, "raid" end
    end
    return false, "closed"
end
local function isFuture(id, ilvl, cap, name, inv)
    return not release(id, ilvl, cap, name, inv)
end

function items.inProgress(id, ilvl, name, inv)
    return not isFuture(id, ilvl, items.progressCap(), name, inv)
end
-- the same for one item by its id (nil while its data is not in)
-- Legendaries (Темная Скорбь 284) come from quests and crafting, not from the raids that
-- set the cap: they run a tier ahead of it (271: up to 284); the later phases' ones (the
-- 303 cloaks) wait.
local LEGEND_AHEAD = 13
local function legendOut(id, q, ilvl, cap)
    return (q or 0) == 5 and cap ~= nil and (ilvl or 0) <= cap + LEGEND_AHEAD and original(id) and true or false
end
function items.release(id)
    id = tonumber(id)
    local c = id and IC and IC[id]
    local name, q, ilvl, inv, class
    if c then name, q, ilvl, inv, class = c[NAME_FIELD], c[3], c[4], c[9], c[6]
    elseif id then
        local n, quality, l, cl, _, i = items.info(id)
        name, q, ilvl, inv, class = n, quality, l, i, cl
    end
    if not name or not ilvl or not inv or inv == 0 or (class ~= 2 and class ~= 4) then return nil end
    if ilvl < items.MIN_ILVL or inv == 4 or inv == 19 or legendOut(id, q, ilvl, items.progressCap()) then return true, "plain" end
    return release(id, ilvl, items.progressCap(), name, inv)
end
local WHY = {
    nokey = "Еще не вышла: ключи и недельный сундук на вашем мире такой уровень сейчас не дают.",
    noversion = "Еще не вышла: это версия для другого мира или следующего этапа.",
    closed = "Еще не вышла: эта сложность на вашем мире закрыта.",
    level = "Еще не вышла: уровень выше всего, что открыто на вашем мире.",
    unproven = "Не подтверждена: источник неизвестен, а таких вещей на вашем мире еще не встречали.",
    notier = "Еще не вышла: открытые рейды вашего мира жетонов этого тира не дают, и ни одной такой вещи на нем не встречено.",
}
items.WHY_NOT_OUT = WHY
-- why an item is not out here, nil for one that is (or is not known yet)
function items.releaseText(id)
    if not index then return nil end
    local out, why = items.release(id)
    if out == false then return WHY[why] end
end
local function noteSource(id, enc, inst, diff, ilvl)
    srcEnc[id], srcDiff[id] = enc, diff
    if not inst then return end
    local info = items.instances[inst]
    if not info then
        local ok, name = pcall(EJ_GetInstanceInfo, inst)
        info = {id = inst, name = ok and name or ("#" .. inst), raid = isRaid(inst), encounters = {}, order = {}, diffs = {}, low = {}, ids = {}}
        items.instances[inst] = info
    end
    info.ids[#info.ids + 1] = id
    if diff then info.diffs[diff] = true end
    -- the lowest level per difficulty: does the instance have anything out yet
    local d = diff or 0
    if not info.low[d] or ilvl < info.low[d] then info.low[d] = ilvl end
    if diff then
        local key = inst * 10 + diff
        local levels = entryLevels[key]
        if not levels then levels = {}; entryLevels[key] = levels end
        levels[ilvl] = true
    end
    if not info.encounters[enc] then
        local ok, boss = pcall(EJ_GetEncounterInfo, enc)
        info.encounters[enc] = ok and boss or ("#" .. enc)
        info.order[#info.order + 1] = enc
    end
end

local seenItems = 0
local function invalidateIndex()
    revision, stamp = revision + 1, stamp + 1
    index, building, indexedTable = nil, false, nil
    items.gemList, items.instances = {}, {}
    srcEnc, srcDiff, encInstance, openCache, srcMask = {}, {}, {}, {}, {}
    entryLevels, capAt, rewards, newFamilies, evidence = {}, nil, nil, {}, nil
    countItems, countGems, unmapped = 0, 0, 0
    loadedKinds, wornKind, kindLevel = nil, {}, nil
    realmVersion, gemCache, gemItemCache = {}, {}, {}
end
-- the part of the item table read so far, 0 to 1; nil when the lists are ready
function items.indexState()
    if index or not building then return nil end
    return min(.99, seenItems / max(1, A.db and tonumber(A.db.indexSize) or 140000))
end
function items.buildIndex(callback)
    local db = rawget(_G, "ItemsCache")
    if (index or building) and db ~= indexedTable then invalidateIndex() end
    if index then if callback then callback() end return end
    if callback then onBuilt[#onBuilt + 1] = callback end
    if building then return end
    building = true
    indexedTable, IC = db, db
    local gen = revision
    local buckets, gems = {}, {}
    seenItems = 0
    local bestOpen = 0               -- the best open journal loot: the cap when the realm list is missing
    local function add(inv, id)
        local b = buckets[inv]
        if not b then b = {}; buckets[inv] = b end
        b[#b + 1] = id
    end
    local finish = function()
        if gen ~= revision then return end
        if indexedTable ~= rawget(_G, "ItemsCache") then
            invalidateIndex()
            items.buildIndex()
            return
        end
        if bestOpen == 0 then bestOpen = items.MAX_ILVL end
        -- the journal loot found counts for the cap now
        capAt = nil
        index = buckets
        items.gemList = gems
        items.bestOpenIlvl = bestOpen
        building = false
        if A.db and seenItems > 0 then A.db.indexSize = seenItems end
        local list = onBuilt
        onBuilt = {}
        for _, fn in ipairs(list) do fn() end
        A.fire("INDEX_READY")
    end
    local function consider(id, classID, inv, q, ilvl, name)
        if (classID == 2 or classID == 4) and inv and inv > 0 and items.worthListing(q, ilvl, inv) then
            if not items.listedName(name) and not A.realm.has(id) then return end
            local enc, inst, diff = items.drop(id)
            if inst and diff == 3 and EJ_InstanceIsRaidByID and not isRaid(inst) and name then
                newFamilies[name .. "#" .. inv] = inst
            end
            -- closed or later loot is kept too: apply availability when listing
            if enc then
                noteSource(id, enc, inst, diff, ilvl or 0)
                if (ilvl or 0) > bestOpen and items.instanceOpen(inst, diff) then bestOpen = ilvl end
            end
            add(inv, id)
            countItems = countItems + 1
        elseif classID == 3 and (items.listedName(name) or A.realm.has(id)) then
            if D.gem[id] then
                gems[#gems + 1] = id
                countGems = countGems + 1
            elseif A.realm.has(id) then unmapped = unmapped + 1 end
        end
    end
    if items.hasDatabase() then
        local key
        A.job(function()
            if gen ~= revision then return true end
            for _ = 1, 100 do
                local id, c = next(db, key)
                if id == nil then return true end
                key = id
                seenItems = seenItems + 1
                if type(id) == "number" and id > 0 and type(c) == "table" then
                    consider(id, c[6], c[9], c[3], c[4], c[NAME_FIELD])
                end
            end
        end, 6, finish)
    else
        -- no item table on this server: walk the client's own cache
        local id = 0
        A.job(function()
            if gen ~= revision then return true end
            for _ = 1, 3000 do
                id = id + 1
                if id > 70000 then return true end
                local name, _, q, ilvl, _, _, _, _, equipLoc = GetItemInfo(id)
                if name then
                    local classID
                    if GetItemInfoInstant then classID = select(6, GetItemInfoInstant(id)) end
                    consider(id, classID or 4, INVTYPE[equipLoc or ""], q, ilvl, name)
                end
            end
        end, 6, finish)
    end
end

-- instances with listed loot, raids first; while the future is hidden, only those with
-- some loot out (an open difficulty, not all of it above the cap)
function items.instanceList()
    local cap, keys = items.progressCap(), A.opt("showKeys")
    local out = {}
    for _, info in pairs(items.instances) do
        local shown = false
        for _, id in ipairs(info.ids or {}) do
            local c = IC and IC[id]
            local name, ilvl, inv
            if c then name, ilvl, inv = c[NAME_FIELD], c[4], c[9]
            else
                local n, _, level, _, _, slot = items.info(id)
                name, ilvl, inv = n, level, slot
            end
            if (keys or not items.isKeystone(id, name, inv)) and not isFuture(id, ilvl, cap, name, inv) then
                shown = true
                break
            end
        end
        if shown then out[#out + 1] = info end
    end
    sort(out, function(a, b)
        if a.raid ~= b.raid then return a.raid end
        return a.name < b.name
    end)
    return out
end

-- does an item give every stat ticked (stats: {[stat] = true})
local function givesAll(st, want)
    for k in pairs(want) do
        if (st[k] or 0) <= 0 then return false end
    end
    return true
end

---------------------------------------------------------------- the words of a search
-- A word finds an item by its name, by the boss, the raid or the dungeon it drops from, by
-- the difficulty, the slot, the kind of armor or weapon, the item level or a stat it gives.
-- Several words must all be found ("цлк 25 гер плащ").
-- raids as players shorten them, beside their own first letters: word -> a part of the name,
-- with "=" all of it
local SHORT_RAID = {icc = "ледяной короны", ["икк"] = "ледяной короны", toc = "испытание крестоносца", togc = "испытание крестоносца",
    ["ивк"] = "испытание крестоносца", bt = "черный храм", ["бт"] = "черный храм", ssc = "змеиное", ["ссц"] = "змеиное",
    hyjal = "хиджал", ["бзх"] = "хиджал", ["хидж"] = "хиджал", kara = "каражан", uld = "ульдуар", ulduar = "ульдуар", naxx = "наксрамас",
    ony = "ониксии", ["оня"] = "ониксии", rs = "рубиновое", ["халик"] = "рубиновое", ["вог"] = "аркавона", voa = "аркавона",
    ["грул"] = "груула", za = "зул'аман", ["за"] = "зул'аман", os = "обсидиановое", eoe = "око вечности",
    tk = "=око", ["тк"] = "=око", ["буря"] = "=око"}
-- difficulty bits: 1 = 10 об., 2 = 25 об., 4 = 10 гер., 8 = 25 гер.
local MODE_WORD = {["10"] = 5, ["25"] = 10, ["об"] = 3, ["об."] = 3, ["обыч"] = 3, ["нормал"] = 3, ["гер"] = 12, ["гер."] = 12, ["хм"] = 12, hm = 12,
    ["героик"] = 12, heroic = 12}
local MODE_START = {["обычн"] = 3, ["героич"] = 12}
local KEY_WORD = set("ключ", "ключи", "ключа", "ключей", "м+", "m+", "мифик", "эпохальный", "эпохалка", "мплюс")
-- the beginning of a word -> inventory types
local SLOT_START = {{"голов", 1}, {"шлем", 1}, {"шея", 2}, {"шею", 2}, {"шеи", 2}, {"амулет", 2}, {"ожерел", 2}, {"плеч", 3}, {"наплеч", 3},
    {"спин", 16}, {"плащ", 16}, {"груд", 5, 20}, {"нагруд", 5, 20}, {"запяст", 9}, {"наруч", 9}, {"кисти", 10}, {"перчат", 10}, {"пояс", 6},
    {"ремен", 6}, {"ноги", 7}, {"штан", 7}, {"понож", 7}, {"ступн", 8}, {"сапог", 8}, {"ботин", 8}, {"обув", 8}, {"палец", 11}, {"пальц", 11},
    {"кольц", 11}, {"аксессуар", 12}, {"тринк", 12}, {"триня", 12}, {"трини", 12}, {"щит", 14}, {"оруж", 13, 17, 21, 22, 15, 25, 26},
    {"двуруч", 17}, {"одноруч", 13, 21, 22}, {"левая", 14, 22, 23}, {"реликв", 28}, {"либрам", 28}, {"манускрипт", 28}, {"идол", 28},
    {"тотем", 28}, {"накидк", 19}, {"рубаш", 4}}
-- the beginning of a word -> class of the item and its subclasses
local KIND_START = {{"ткан", 4, 1}, {"кожа", 4, 2}, {"кожу", 4, 2}, {"кожан", 4, 2}, {"кольчу", 4, 3}, {"латы", 4, 4}, {"латн", 4, 4},
    {"кинжал", 2, 15}, {"посох", 2, 10}, {"топор", 2, 0, 1}, {"булав", 2, 4, 5}, {"дробящ", 2, 4, 5}, {"молот", 2, 4, 5}, {"древков", 2, 6},
    {"арбалет", 2, 18}, {"ружь", 2, 3}, {"жезл", 2, 19}, {"кистев", 2, 13}, {"метател", 2, 16}}
local KIND_WORD = {["меч"] = {2, 7, 8}, ["мечи"] = {2, 7, 8}, ["меча"] = {2, 7, 8}, ["лук"] = {2, 2}, ["луки"] = {2, 2}}
local STAT_WORD = {}
for stat, list in pairs({haste = "скорость хаст хаста haste", crit = "крит crit критический", hit = "меткость хит hit", exp = "мастерство экспа exp",
    arp = "рпб арп arp пробивание", resil = "устойчивость устой resil", sp = "спд сп spd sp", ap = "ап ap", str = "сила str", agi = "ловкость ловка agi",
    sta = "выносливость стамина sta", int = "интеллект инта int", spi = "дух spi", mp5 = "мп5 mp5", def = "защита def", dodge = "уклонение dodge",
    parry = "парирование parry", block = "блок block"}) do
    for w in list:gmatch("[^ ]+") do STAT_WORD[w] = stat end
end
local function starts(w, list)
    for _, e in ipairs(list) do if w:sub(1, #e[1]) == e[1] then return e end end
end
-- "264", "264+", "258-271", ">264", "<264" -> from, to
local function levelWord(w)
    local a, b = w:match("^(%d%d%d)%-(%d%d%d)$")
    if a then a, b = tonumber(a), tonumber(b) return min(a, b), max(a, b) end
    a = w:match("^(%d%d%d)%+$") or w:match("^>=?(%d%d%d)$")
    if a then return tonumber(a), 999 end
    a = w:match("^(%d%d%d)%-$") or w:match("^<=?(%d%d%d)$")
    if a then return 0, tonumber(a) end
    a = w:match("^(%d%d%d)$") and tonumber(w)
    if a and a >= 150 and a < 400 then return a, a end
end
local function acronym(name)
    local out = ""
    for w in name:gmatch("[^ %-]+") do out = out .. (w:match("^[\208\209][\128-\191]") or "") end
    return out
end
-- the words of A.searchWords -> what each may be found by
local function compile(words)
    if not words then return nil end
    local out, skip = {}, nil
    for i, w in ipairs(words) do
        local forms = {words.whole[i]}
        if words.alt[i] then forms[2] = w end
        local c = {w, words.alt[i]}
        if skip == i then c = nil end
        for _, f in ipairs(c and forms or {}) do
            local lo, hi = levelWord(f)
            if lo then c.lo, c.hi = lo, hi end
            local size, rest = f:match("^([12][05])(.*)$")
            local mode = MODE_WORD[f] or (size and MODE_WORD[size] and MODE_WORD[rest] and band(MODE_WORD[size], MODE_WORD[rest]))
            for head, m in pairs(MODE_START) do if f:sub(1, #head) == head then mode = m end end
            c.mask = c.mask or mode
            c.key = c.key or KEY_WORD[f]
            -- "сила атаки", "сила заклинаний": two words of one stat
            local nextWord = f == "сила" and words.whole[i + 1] or ""
            if nextWord:sub(1, 8) == "атак" then c.stat, skip = "ap", i + 1
            elseif nextWord:sub(1, 8) == "закл" then c.stat, skip = "sp", i + 1
            else c.stat = c.stat or STAT_WORD[f] end
            local s = starts(f, SLOT_START)
            if s then c.inv = c.inv or {}; for k = 2, #s do c.inv[s[k]] = true end end
            local kind = KIND_WORD[f]
            local k = not kind and starts(f, KIND_START)
            if k then kind = {k[2], k[3], k[4]} end
            if kind then c.sub = c.sub or {}; for n = 2, #kind do c.sub[kind[1] * 100 + kind[n]] = true end end
            -- raids, dungeons and bosses (three letters at least; the short names exactly)
            local part, stem = SHORT_RAID[f], f == forms[1] and (words.alt[i] or w) or nil
            if stem and #stem < 6 then stem = nil end
            for id, info in pairs(items.instances) do
                local name = A.lower(info.name)
                local short = (part and (part == "=" .. name or name:find(part, 1, true))) or (#f >= 4 and acronym(name) == f)
                if short or (stem and name:find(stem, 1, true)) then
                    -- two or three letters that mean a raid are not looked for inside names
                    c.short = c.short or (short and #f <= 6) or nil
                    c.inst = c.inst or {}
                    c.inst[id] = true
                end
                if stem then
                    for enc, boss in pairs(info.encounters) do
                        if A.lower(boss):find(stem, 1, true) then c.enc = c.enc or {}; c.enc[enc] = true end
                    end
                end
            end
        end
        if c then out[#out + 1] = c end
    end
    return out
end
local function inName(low, w, from)
    if not from then return low:find(w, 1, true) end
    return low:sub(1, #w) == w or low:find(" " .. w, 1, true)
end
-- Is the item found by every word; the second value: {[stat] = true} it has to give for that;
-- the third: are all of them (but a level) in its name - those come first.
local function found(list, id, name, ilvl, classID, subID, inv)
    local low, enc, want, modes
    local named = true
    for i = 1, #list do
        local c = list[i]
        if c.lo then
            if (ilvl or 0) < c.lo or (ilvl or 0) > c.hi then return false end
        else
            enc = enc == nil and (srcEnc[id] or false) or enc
            low = low or A.lower(name)
            -- a word for a slot or a kind counts in a name only from the start of a word
            local from = (c.inv or c.sub) and true or false
            local said = not c.short and (inName(low, c[1], from) or (c[2] and inName(low, c[2], from)))
            named = named and said
            local hit = said or (c.inv and c.inv[inv]) or (c.sub and c.sub[(classID or 0) * 100 + (subID or 0)] and (classID ~= 4 or ARMOR_SLOT[inv]))
                or (enc and ((c.enc and c.enc[enc]) or (c.inst and c.inst[encInstance[enc]])))
                or (c.key and items.isKeystone(id, name, inv))
            if not hit and c.mask and enc then
                local info = items.instances[encInstance[enc]]
                local d = srcDiff[id]
                if info and info.raid then
                    -- "10 гер": both words mean one and the same difficulty
                    modes = band(modes or diffMask(id), c.mask)
                    hit = modes ~= 0
                else hit = info and ((d == 1 and c.mask == 3) or (d == 2 and c.mask == 12)) end
            end
            if not hit then
                if not c.stat then return false end
                want = want or {}
                want[c.stat] = true
            end
        end
    end
    return true, want, named and true or false
end

---------------------------------------------------------------- the lists
-- The filters, made ready once for a whole list.
-- opt: {armor = {[subclass] = true} or nil, any = true for the gear of every class, text,
--   tiers = {["4.3"] = true} or nil, instance = id or "none", encounter = id, diff = id,
--   stats = {[stat] = true} or nil, wish = items.wishlist() or nil, lo, hi = the item levels from and to (nil: any),
--   ownSets = true to leave out what is for other classes only (tier and PvP set pieces),
--   keep = {[id] = true} never left out, held = true to name what is not out, heldOther = the
--   same for the other slots (a search alone does not: there would be every keystone level)}
-- A tier named in the search ("т4.3 шлем") counts instead of the ones ticked.
local function prepare(opt)
    local named, rest = items.tierQuery(opt.text)
    local inst, diff = opt.instance, opt.diff
    -- a number of three digits is an item level, a longer one an item's id
    local textId = not named and opt.text and tonumber(opt.text) or nil
    if textId and textId < 1000 then textId = nil end
    -- the difficulty is a raid's: loot from outside the journal has none, so with that source the filter is off
    if inst == "none" then diff = nil end
    return {class = A.class(), armor = opt.armor, any = opt.any, tiers = named or opt.tiers,
        words = opt.text and compile(A.searchWords(rest or "")) or nil, textId = textId, lo = opt.lo, hi = opt.hi,
        inst = inst, enc = opt.encounter, diff = diff, bit = diff and diff >= 1 and diff <= 4 and lshift(1, diff - 1) or nil,
        want = opt.stats and next(opt.stats) and opt.stats or nil, wl = opt.wish, ownSets = opt.ownSets, keep = opt.keep,
        held = opt.held or named ~= nil or opt.tiers ~= nil, heldOther = opt.heldOther or named ~= nil or opt.tiers ~= nil, keys = A.opt("showKeys"), cap = items.progressCap(),
        db = items.hasDatabase() and IC or nil}
end
-- One item under the filters (x) for the slot it would go to. nil: it is not for this list;
-- else a word, its level and quality:
--   "ok" - and: is it wished, by its id, are its classes still to be asked for, is it found
--     by its name alone
--   "later" - not out on this realm yet - and: is it to be listed all the same
--   "key" - a keystone item, and those are switched off
--   "other" - another class's set piece
--   "wait" - its stats have to come first
-- ask: false - the server is not asked for the stats
local function judge(x, id, inv, slot, ask)
    local name, q, ilvl, classID, subID
    local c = x.db and x.db[id]
    if c then name, q, ilvl, classID, subID = c[NAME_FIELD], c[3], c[4], c[6], c[7]
    else name, q, ilvl, classID, subID = items.info(id) end
    if not name or name == "" then return nil end
    if x.textId then
        -- an id typed in is shown whatever the filters say
        if id ~= x.textId or (not x.keys and items.isKeystone(id, name, inv)) then return nil end
        return "ok", ilvl, q
    end
    if not items.usable(classID, subID, inv, slot, x.class, x.armor, x.any) then return nil end
    if (x.lo and (ilvl or 0) < x.lo) or (x.hi and (ilvl or 0) > x.hi) then return nil end
    if x.tiers then
        local step = items.tierOf(id)
        if not step or not x.tiers[step.key] then return nil end
    end
    if x.inst then
        local enc = srcEnc[id]
        if x.inst == "none" then
            if enc ~= nil then return nil end
        elseif enc == nil or encInstance[enc] ~= x.inst or (x.enc and enc ~= x.enc) then return nil end
    end
    -- every difficulty the item drops on counts, not only the one the journal files it under;
    -- "10 об." and the like are raid modes: a dungeon's loot is not under them
    if x.diff then
        local enc = srcEnc[id]
        local info = enc and items.instances[encInstance[enc]]
        if not (info and info.raid and (srcDiff[id] == x.diff or (x.bit and band(diffMask(id), x.bit) ~= 0))) then return nil end
    end
    local want, named = x.want, nil
    if x.words then
        local ok, need, said = found(x.words, id, name, ilvl, classID, subID, inv)
        if not ok then return nil end
        named = said
        if need then
            for k in pairs(want or {}) do need[k] = true end
            want = need
        end
    end
    local wish, exact
    if x.wl then wish, exact = items.wishOf(id, name, x.wl) end
    -- switched off: only counted, so that a list can say what it leaves out
    local off = not x.keys and items.isKeystone(id, name, inv)
    -- not out yet on this realm (a wished item is shown anyway); shirts and tabards have no
    -- level that matters
    if not exact and not legendOut(id, q, ilvl, x.cap) and isFuture(id, ilvl, inv ~= 4 and inv ~= 19 and x.cap or nil, name, inv) then
        if off then return nil end
        local show = x.held and not (x.ownSets and items.classFits(id, x.class, true) == false)
        if show and want then
            -- a stat filter goes by the stats known by now: nothing is asked for
            local st = items.loaded(id) and items.statsOf(id)
            show = st and givesAll(st, want)
        end
        return "later", ilvl, q, show and true or false
    end
    if off then return "key", ilvl, q end
    -- A piece of another class's set (tier, PvP) the class cannot put on: left out unless
    -- asked for; a wish and the items kept stay. One whose data is not in yet stays listed
    -- meanwhile.
    local unread
    if x.ownSets and not wish and not (x.keep and x.keep[id]) then
        local fit, never = items.classFits(id, x.class, true)
        if fit == false then return "other", ilvl, q end
        unread = fit == nil and not never
    end
    if want then
        local st, never
        if ask == false and not items.loaded(id) then st, never = nil, hasFailed(id)
        else st, never = items.statsOf(id) end
        if not st then
            if never then return nil end
            return "wait", ilvl, q
        end
        if not givesAll(st, want) then return nil end
    end
    return "ok", ilvl, q, wish and true or false, exact and true or false, unread, named
end
-- wished first, then what the search finds by the name, the level, the quality, the newest:
-- {id, level, quality, 0 = wished or 1, true = by the name}
local function byWorth(a, b)
    if a[4] ~= b[4] then return a[4] < b[4] end
    if a[5] ~= b[5] then return a[5] == true end
    if a[2] ~= b[2] then return a[2] > b[2] end
    if a[3] ~= b[3] then return a[3] > b[3] end
    return a[1] > b[1]
end

-- An id typed in that the lists do not hold (they keep epics of item level 200+ with a name
-- in this language): the item itself is asked of the game. def: the slot it is looked up for,
-- nil for any. {id, state = "outside" (it can be listed, with why), "slot" (it is for another
-- slot: inv says which, nil: it is not worn at all), "keys", "loading", "unknown"}
function items.lookup(id, def)
    local name, q, ilvl, _, _, inv = items.info(id)
    if name then
        if not (inv and HOME[inv]) then return {id = id, state = "slot", name = name} end
        if not A.opt("showKeys") and items.isKeystone(id, name, inv) then return {id = id, state = "keys", name = name} end
        if def and not def.accept[inv] then return {id = id, state = "slot", name = name, inv = inv} end
        return {id = id, state = "outside", name = name, quality = q, ilvl = ilvl}
    end
    if not hasFailed(id) then items.request(id, true) end
    return {id = id, state = hasFailed(id) and "unknown" or "loading"}
end

-- Item ids for a slot, how many more would pass but are not out yet on this realm, how
-- many wait for their data (the stat filter), the wishes among
-- them ({[id] = exact}), and how many are left out as other classes' set pieces.
-- (the note: items.lookup.) After it: the ids not out yet that pass the other filters (when asked for), and how
-- many keystone items the lists hold back only because they are switched off, and
-- {[id] = true} of those whose classes are not known (items.learnClasses), nil for none.
-- The ArimLoot wishes come first; a wished item itself (not its other difficulty) is
-- listed even before it is out on this realm.
function items.candidates(slot, opt)
    local def = A.slotDef[slot]
    if (index or building) and rawget(_G, "ItemsCache") ~= indexedTable then items.buildIndex() end
    if not def or not index then return {}, 0, 0, {}, 0, nil, {}, 0 end
    local x = prepare(opt or {})
    local found, held, wished, ask = {}, {}, {}, nil
    local later, waiting, others, keyed = 0, 0, 0, 0
    for _, inv in ipairs(def.inv) do
        for _, id in ipairs(index[inv] or {}) do
            local what, ilvl, q, a, b, c, d = judge(x, id, inv, slot)
            if what == "ok" then
                if a then wished[id] = b end
                found[#found + 1] = {id, ilvl or 0, q or 0, a and 0 or 1, d or false}
                if c then
                    ask = ask or {}
                    ask[id] = true
                end
            elseif what == "later" then
                later = later + 1
                if a then held[#held + 1] = {id, ilvl or 0, q or 0, 0, false} end
            elseif what == "key" then keyed = keyed + 1
            elseif what == "other" then others = others + 1
            elseif what == "wait" then waiting = waiting + 1 end
        end
    end
    sort(found, byWorth)
    sort(held, byWorth)
    local out = {}
    for i = 1, #found do out[i] = found[i][1] end
    for i = 1, #held do held[i] = held[i][1] end
    local note
    if x.textId and not out[1] then
        note = items.lookup(x.textId, def)
        if note.state == "outside" then out[1] = x.textId end
    end
    return out, later, waiting, wished, others, note, held, keyed, ask
end

-- The same filters over all the other slots: what the list shows after the slot's own items.
-- slot nil: over every slot (the search of all gear); opt.only: over that one slot.
-- It reads the whole index, so it goes in steps. Returns the result, filled as it goes, and
-- the step: call it until it says true.
--   {groups = {{slot = the slot they go to, ids = {...}}, ...} in the order of the doll,
--    n = how many items, held = {[id] = true} the ones not out yet (at the end of their
--    group), later = how many of them are only counted, keyed = how many are left out as
--    keystone items, ask = {[id] = true} those whose classes are not read, unread = {ids}
--    those left out because the stat filter does not know their stats: the server is not
--    asked for them}
local LAST_SLOTS = {[4] = true, [19] = true}
function items.otherSlots(slot, opt)
    local res = {groups = {}, n = 0, later = 0, keyed = 0, held = {}, ask = {}, unread = {}}
    local def, from, only = A.slotDef[slot or 0], index, opt and opt.only
    if (slot and not def) or not from then return res, function() return true end end
    local x = prepare(opt or {})
    -- (asked to name them always, so that only what passes every filter is counted)
    local show = x.heldOther
    x.held = true
    -- the types of the other slots; a weapon type of this slot too: what its hand cannot
    -- hold may go to the other one
    local types, bySlot = {}, {}
    for inv in pairs(from) do
        local home = HOME[inv]
        if home and home ~= slot and (not only or home == only)
            and not (def and def.accept[inv] and inv ~= 13 and inv ~= 17) then types[#types + 1] = inv end
    end
    local waiting, at, i, sorting = {}, 1, 0, nil
    local function step()
        if index ~= from then return true end
        if sorting then
            local g = res.groups[sorting]
            if g then
                sort(g.list, byWorth)
                sort(g.late, byWorth)
                g.ids = {}
                for _, e in ipairs(g.list) do g.ids[#g.ids + 1] = e[1] end
                for _, e in ipairs(g.late) do g.ids[#g.ids + 1] = e[1]; res.held[e[1]] = true end
                res.n = res.n + #g.ids
                g.list, g.late = nil, nil
                sorting = sorting + 1
                return false
            end
            -- the best level first; by level only: there may be thousands of them
            local levels = {}
            for lvl in pairs(waiting) do levels[#levels + 1] = lvl end
            sort(levels, function(a, b) return a > b end)
            for _, lvl in ipairs(levels) do
                for _, id in ipairs(waiting[lvl]) do res.unread[#res.unread + 1] = id end
            end
            return true
        end
        for _ = 1, 40 do
            local inv = types[at]
            if not inv then
                -- the doll's order; the slots the search names first, shirts and tabards last
                local named = {}
                for _, c in ipairs(x.words or {}) do for v in pairs(c.inv or {}) do if HOME[v] then named[HOME[v]] = true end end end
                for pass = 1, 3 do
                    for _, d in ipairs(A.SLOTS) do
                        local g = bySlot[d.slot]
                        if g and (named[d.slot] and 1 or LAST_SLOTS[d.slot] and 3 or 2) == pass then res.groups[#res.groups + 1] = g end
                    end
                end
                sorting = 1
                return false
            end
            i = i + 1
            local id = from[inv][i]
            if not id then at, i = at + 1, 0
            else
                local home = HOME[inv]
                local mine = false
                if def and def.accept[inv] then
                    local _, _, _, classID, subID = items.info(id)
                    mine = items.usable(classID, subID, inv, slot, x.class, x.armor, x.any)
                end
                if not mine then
                    local what, ilvl, q, a, _, c, d = judge(x, id, inv, home, false)
                    if what == "later" and a and not show then res.later = res.later + 1
                    elseif what == "ok" or (what == "later" and a) then
                        local g = bySlot[home]
                        if not g then g = {slot = home, list = {}, late = {}}; bySlot[home] = g end
                        local t = what == "ok" and g.list or g.late
                        t[#t + 1] = {id, ilvl or 0, q or 0, what == "ok" and a and 0 or 1, what == "ok" and d or false}
                        if what == "ok" and c then res.ask[id] = true end
                    elseif what == "key" then res.keyed = res.keyed + 1
                    elseif what == "wait" then
                        local t = waiting[ilvl or 0]
                        if not t then t = {}; waiting[ilvl or 0] = t end
                        t[#t + 1] = id
                    end
                end
            end
        end
        return false
    end
    -- an id typed in that the lists do not hold, of an item for another slot
    if x.textId then
        local name, q, ilvl, _, _, inv = items.info(x.textId)
        local home = name and HOME[inv or 0]
        if home and not (def and def.accept[inv]) and (x.keys or not items.isKeystone(x.textId, name, inv)) then
            res.groups[1] = {slot = home, ids = {x.textId}}
            res.n = 1
            if items.releaseText(x.textId) then res.held[x.textId] = true end
        end
        return res, function() return true end
    end
    return res, step
end

---------------------------------------------------------------- forgetting
A.listen("UNLOAD", function()
    invalidateIndex()
    onBuilt = {}
    if items.clearCaches then items.clearCaches() end
end)

function items.clearCaches()
    queue, queued, qHead, qTail = {}, {}, 1, 0
    baseCache, socketCache, byText, textClash, gemByEnch = {}, {}, nil, nil, nil
    gemCache, gemItemCache, itemSet = {}, {}, nil
    uniqueByEnch = nil
    realmVersion, kindLevel, loadedKinds, wornKind = {}, nil, nil, {}
    itemClasses, tierIndex, classNames, freeNames = {}, nil, nil, {}
    -- what failed to load may be asked for again
    failed, noStatsAt = {}, {}
end

-- These operations never scan the network for content. ItemsCache comes from
-- the client's generated Lua. A loot/recipe/market link only unlocks its own ID.
function items.summary(id)
    local c = IC and IC[id]
    if c and c[NAME_FIELD] and c[NAME_FIELD] ~= "" then return c[NAME_FIELD], c[3], c[4] end
    return items.info(id)
end
function items.indexBucket(inv)
    return index and index[inv]
end
local function rebuild(done)
    invalidateIndex()
    items.buildIndex(done)
end
A.listen("REALM_STAGE", function()
    if index or building then rebuild(journalRefresh) else items.journalChanged() end
end)
A.listen("REALM_ITEMS", function(changes)
    evidence = nil
    if not index then return end
    local seen = A.realm.current()
    if not seen then return end
    for id in pairs(changes) do
        local c = IC and IC[id]
        if c and seen[id] and c[NAME_FIELD] and c[NAME_FIELD] ~= "" and not items.listedName(c[NAME_FIELD]) then
            rebuild(journalRefresh)
            return
        end
        if c and c[6] == 3 and seen[id] then
            learnGem(id, seen[id].e)
        end
    end
    journalRefresh()
end)
-- The client may send the M+ rewards after the window is open without an event.
-- Keep a small independent signature and only repaint on actual changes.
local timer
local function signature()
    local r = rewardTable()
    if not r then return "" end
    return table.concat(r.run, ",", 2, 40) .. "/" .. table.concat(r.week, ",", 2, 40)
end
function items.watch(open)
    if timer then A.cancel(timer); timer = nil end
    if not open then return end
    A.realm.sync()
    capAt, rewards = nil, nil
    local last, lastCap = signature(), nil
    timer = A.every(5, function()
        if not A.window or not A.window:IsShown() then items.watch(false) return end
        A.realm.sync()
        if indexedTable ~= rawget(_G, "ItemsCache") then items.buildIndex() end
        rewards = nil
        local now, cap = signature(), items.progressCap()
        if last ~= now or lastCap ~= cap then
            last, lastCap = now, cap
            journalRefresh()
        end
    end)
end
A.listen("UNLOAD", function() items.watch(false) end)
-- what the realm gives now, in words: for /aa content and the count under the item list
function items.releaseSummary()
    local cap = items.progressCap()
    local r, live = rewardTable()
    local ladder, levels, have, from = keyLadder(), {}, {}, nil
    local function note(l) if l > 0 and not have[l] then have[l] = true; levels[#levels + 1] = l end end
    if r then
        for L = 2, 40 do note(r.run[L] or 0); note(r.week[L] or 0) end
        from = live and "от сервера" or "от сервера, прошлый вход"
    elseif ladder then
        for _, t in ipairs({ladder.run or {}, ladder.week or {}, ladder.seen or {}}) do for l in pairs(t) do note(l) end end
        from = "по журналу игры, сервер еще не ответил"
    end
    sort(levels)
    return {"Рейды открыты до уровня " .. tostring(cap or "?") .. ", вещи без источника - до " .. tostring(plainValue or cap or "?") .. ".",
        "Уровни вещей из ключей: " .. (levels[1] and (table.concat(levels, ", ") .. " (" .. from .. ")") or "на этом мире нет данных") .. "."}
end
function items.contentStatus()
    A.realm.sync()
    A.realm.bags()
    rebuild(function()
        local seen, world = A.realm.current()
        local gear, gems, unknown = 0, 0, 0
        local samples = {}
        for id, record in pairs(seen or {}) do
            local c = IC and IC[id]
            if c and c[6] == 3 then
                gems = gems + 1
                if not D.gem[id] or (record.e and not isVersion(id, record.e)) then
                    unknown = unknown + 1
                    if #samples < 6 then samples[#samples + 1] = "#" .. id .. (record.e and ("/" .. record.e) or "") end
                end
            elseif c then gear = gear + 1 end
        end
        A.print("Мир " .. tostring(world or "?") .. ", этап " .. tostring(A.realm.stage() or "?") .. ". Каталог " .. countItems .. " предметов и " .. countGems .. " камней.")
        for _, line in ipairs(items.releaseSummary()) do A.print(line) end
        A.print("Встречено на мире " .. gear .. " вещей, камней " .. gems .. ". Без описания эффекта " .. unknown
            .. ". Вещи из ключей в списках " .. (A.opt("showKeys") and "показаны." or "скрыты (галочка «Ключи М+»)."))
        if #samples > 0 then A.print("Камни для проверки " .. table.concat(samples, ", ") .. ". Проверьте обновления базы камней.") end
        journalRefresh()
        if not A.window or not A.window:IsShown() then A.markIdle() end
    end)
end
