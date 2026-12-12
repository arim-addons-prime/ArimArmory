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
    {slot = 11, key = "Finger0Slot",       name = "Палец",           inv = {11},             side = "R", ench = "ring"},
    {slot = 12, key = "Finger1Slot",       name = "Палец",           inv = {11},             side = "R", ench = "ring"},
    {slot = 13, key = "Trinket0Slot",      name = "Аксессуар",       inv = {12},             side = "R"},
    {slot = 14, key = "Trinket1Slot",      name = "Аксессуар",       inv = {12},             side = "R"},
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
function items.usable(classID, subID, invType, slot, class, armor)
    class = class or A.class()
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
            if invType == 17 then return class == "WARRIOR" end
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
    IC = IC or rawget(_G, "ItemsCache")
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

local notify = A.debounce(0.25, function() A.fire("ITEMS_LOADED") end)

local scan = CreateFrame("GameTooltip", "ArimArmoryScanTip", UIParent, "GameTooltipTemplate")
scan:SetOwner(UIParent, "ANCHOR_NONE")
items.scanTip = scan

local function startPoll()
    if poll then return end
    poll = A.every(0.5, function(now)
        for id, at in pairs(pending) do
            if items.loaded(id) then
                pending[id] = nil
                notify()
            elseif now - at > 20 then
                pending[id] = nil
                failed[id] = GetTime()
                notify()
            end
        end
        pump()
        if not anyPending() then A.cancel(poll); poll = nil end
    end)
end

-- true when the data is already there; otherwise asks the server and fires
-- ITEMS_LOADED when it arrives
function items.request(id)
    id = tonumber(id)
    if not id or id <= 0 then return true end
    if items.loaded(id) then return true end
    if hasFailed(id) or pending[id] then return false end
    pending[id] = GetTime()
    if RequestLoadItemDataByID then
        pcall(RequestLoadItemDataByID, id)
    else
        scan:SetOwner(UIParent, "ANCHOR_NONE")
        scan:SetHyperlink("item:" .. id)
    end
    startPoll()
    return false
end
-- the next ones of the queue go out on the next frame, not from inside the answer: the
-- default item list now reads sets through the queue, so answers come in long runs
local pumpSoon
A.on("ITEM_DATA_LOAD_RESULT", function(_, id, ok)
    if not pending[id] then return end
    pending[id] = nil
    if not ok then failed[id] = GetTime() end
    notify()
    if not pumpSoon then pumpSoon = A.after(0, function() pumpSoon = nil; pump() end) end
end)

function items.pendingCount()
    local n = 0
    for _ in pairs(pending) do n = n + 1 end
    return n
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
        if not items.request(id) and pending[id] then n = n + 1 end
    end
    if qHead > qTail then queue, qHead, qTail = {}, 1, 0 end
end
-- ask for an item in its turn (true: the data is there already)
function items.requestLater(id)
    id = tonumber(id)
    if not id or id <= 0 or items.loaded(id) then return true end
    if hasFailed(id) or pending[id] or queued[id] then return false end
    queued[id] = true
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
local askAgain = A.debounce(1.5, function() A.fire("ITEMS_LOADED") end)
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
    local low = A.lower((text:sub(#pre + 1):gsub("^%s+", "")))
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
-- {colors = {"red", "blue", ...}, bonusText = "+6 к силе" or nil, bonus = stats or nil,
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
    local lines, solo = {}, {}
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
            text = A.plain(text):gsub("^%s+", ""):gsub("%s+$", "")
            local color = names[A.lower(text)]
            if color then
                colors[#colors + 1] = color
            elseif text:sub(1, #pre) == pre then
                bonusText = text:sub(#pre + 1)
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
    c = {colors = colors, bonusText = bonusText, bonus = bonusText and items.statsForText(bonusText) or nil}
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
local gemByEnch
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

local function fillGem(g, ench, itemID)
    local en = D.ench[ench]
    local name, q, ilvl, _, subID, _, icon
    if itemID then name, q, ilvl, _, subID, _, icon = items.info(itemID) end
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
function items.noteGemVersion(itemID, ench)
    if itemID and ench and D.gem[itemID] then
        local g = items.gemItem(itemID, ench)
        -- the highest item level seen worn per kind (items.gemOut opens the kind up to it)
        if g and g.kind then wornKind[g.kind] = math.max(wornKind[g.kind] or 0, g.ilvl or 0) end
    end
    if itemID and ench and D.gemVar[itemID] and isVersion(itemID, ench) then realmVersion[itemID] = ench end
end
-- the enchant, and true when it is only a guess (the gem's data has not arrived yet)
local function versionOf(itemID)
    local v, vs = D.gem[itemID], D.gemVar[itemID]
    if not vs then return v and v[1] end
    local known = realmVersion[itemID]
    if known then return known end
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
        local e = text and byText[(A.plain(text):gsub("^%s+", ""):gsub("%s+$", ""))]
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
function items.gemItem(itemID, ench)
    local v = D.gem[itemID]
    if not v then return end
    -- no version asked (the picker): the one this realm gives
    local guess
    if not ench then ench, guess = versionOf(itemID) end
    local key = ench == v[1] and itemID or (itemID .. ":" .. ench)
    local g = not guess and gemItemCache[key]
    if g then return g end
    g = fillGem({}, ench, itemID)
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
    {key = "t30", label = "Камни +30", tip = "Лучшие обычные камни сейчас: сердолик, зефирит, алицит, гессонит, яшма, камень ночи."},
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
        for id in pairs(D.gem) do
            local g = items.gemItem(id)
            local l = g and g.kind and g.ilvl or 0
            if l >= GEAR_LEVEL and items.gemListed(g) and items.listedName(g.name)
                and (not kindLevel[g.kind] or l < kindLevel[g.kind]) then kindLevel[g.kind] = l end
        end
    end
    return kindLevel[key]
end
-- out on this realm: future content shown, a gem of its kind seen worn, or its level
-- (its own or its kind's) within the cap; a later kind waits for one of its gems worn
function items.gemOut(g, key)
    key = key or (g and g.kind)
    if A.opt("showFuture") == true then return true end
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
        elseif A.opt("showFuture") == true then
            note = "Показаны: включен будущий контент (Прочее)."
        elseif wornKind[k.key] then
            note = "Показаны: такой камень замечен на вас или на осмотренном игроке."
        else
            local level = not k.later and levelOfKind(k.key)
            if level and cap then
                note = (auto and "Скрыты, пока не выйдут" or "Показаны") .. ": ур. " .. level .. ", открыто до " .. cap .. "."
            elseif auto then
                note = "Скрыты, пока не выйдут. Появятся сами, когда такой камень будет на вас или на осмотренном игроке."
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
-- faction T9 copy, no Furious or Relentless PvP piece). So each item's own line is read
-- once its data is in (asked for in its turn) and kept for the session.
local CLASS_WORDS = {
    WARRIOR = {"Воин", "Warrior"}, PALADIN = {"Паладин", "Paladin"}, HUNTER = {"Охотник", "Охотница", "Hunter"},
    ROGUE = {"Разбойник", "Разбойница", "Rogue"}, PRIEST = {"Жрец", "Жрица", "Priest"},
    DEATHKNIGHT = {"Рыцарь смерти", "Death Knight"}, SHAMAN = {"Шаман", "Шаманка", "Shaman"},
    MAGE = {"Маг", "Mage"}, WARLOCK = {"Чернокнижник", "Чернокнижница", "Warlock"}, DRUID = {"Друид", "Druid"},
}
local classByName, classesPrefix
local itemClasses = {}               -- [id] = what readClasses found
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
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
-- Whom the item is for: "PALADIN ..." (some classes), "" (any class), nil while its data
-- is not in: it is asked for in its turn unless noAsk (second value true: it never comes,
-- the server does not know it).
function items.classesOf(id, noAsk)
    local who = itemClasses[id]
    if who then return who end
    if items.loaded(id) then
        who = readClasses(id)
        itemClasses[id] = who
        return who
    end
    if hasFailed(id) then return nil, true end
    if not noAsk then items.requestLater(id) end
    return nil, false
end
-- may this class put the item on as far as the tooltip's classes go: true, false (it is
-- for other classes only), nil while that is not known yet (second value: it never will be)
function items.classFits(id, class, noAsk)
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
-- D.mplus (Tools\mplus.py): which seasonal dungeon a family of items (one name and slot,
-- one id per item level) drops in, and which keystone level an item level comes from per
-- the journal (0: the weekly chest). In the game the server's reward table says it for
-- this realm: the end of a run at key L gives one item level, the weekly chest of key L
-- another (C_MythicPlus.GetRewardLevelForDifficultyLevel, weekly first). Above its last
-- level the table repeats that level: those count as "and higher".
local rewards                        -- {run = {[L] = ilvl}, week = {[L] = ilvl}, top = L}
local function rewardTable()
    if rewards then return rewards end
    local MP = rawget(_G, "C_MythicPlus")
    local get = type(MP) == "table" and MP.GetRewardLevelForDifficultyLevel
    if type(get) ~= "function" then return nil end
    local run, week, top, any = {}, {}, 2, false
    for L = 2, 40 do
        local ok, w, e = pcall(get, L)
        if not ok then break end
        w, e = tonumber(w) or 0, tonumber(e) or 0
        if w > 0 or e > 0 then any = true end
        run[L], week[L] = e, w
        if L > 2 and (run[L] ~= run[L - 1] or week[L] ~= week[L - 1]) then top = L end
    end
    -- nothing yet: the server sends it after login, ask again next time
    if not any then return nil end
    rewards = {run = run, week = week, top = top}
    return rewards
end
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
    local where = mp.fam[name .. "#" .. inv]
    if not where then return nil end
    local places = {}
    for i in tostring(where):gmatch("%d+") do
        local iid = tonumber(i)
        places[#places + 1] = (mp.inst and mp.inst[iid]) or ("#" .. i)
    end
    local dungeons = table.concat(places, ", ")
    local what
    -- the server's table speaks of the item levels the server gives (GetItemInfo)
    local r = ilvl and rewardTable()
    if r then
        local keys = keysText(r.run, ilvl, r.top)
        if keys then what = "ключ " .. keys
        else
            keys = keysText(r.week, ilvl, r.top)
            if keys then what = "недельный сундук (ключ " .. keys .. ")" end
        end
    end
    -- the journal speaks of the client's own item levels (ItemsCache): a realm may give
    -- another level than the client's table, the journal's key still holds for the id
    local c = items.hasDatabase() and IC[tonumber(id)]
    local own = c and tonumber(c[4]) or ilvl
    if not what and own and mp.lvl then
        local l = mp.lvl[own]
        if type(l) == "table" then
            if (l[2] or 0) == 0 then what = "недельный сундук"
            else what = "ключ " .. (l[1] == l[2] and tostring(l[1]) or (l[1] .. "-" .. l[2])) end
        end
    end
    -- above the last key of its realm: only the weekly chest gives that level
    if not what and own and type(mp.week) == "table" then
        for _, b in ipairs(mp.week) do
            if own >= (b[1] or 0) and own <= (b[2] or 0) then what = "недельный сундук" end
        end
    end
    return (what and (what .. " - ") or "") .. dungeons
end

-- the tooltip line itself: a keystone item says the key (or the weekly chest) and the
-- dungeon instead of the journal's pseudo-boss
function items.addSourceLine(tip, id)
    local mp = items.mplusText(id)
    if mp then
        tip:AddLine("Эпохальный+: " .. mp, 1, .6, .25, true)
        return true
    end
    local text = items.sourceText(id)
    if text then tip:AddLine("Добыча: " .. text, .6, .8, 1, true) end
    return text ~= nil
end

---------------------------------------------------------------- the searchable index
-- Built once in the background: item ids grouped by inventory type, and the gems.
-- Kept: epic and better, item level 200 to 303. What is not out yet on this realm
-- (closed raid difficulties, anything above its progress) is held back when the lists
-- are asked for, so a raid opening needs no new index. Shirts and tabards have no
-- stats: any of them is kept and shown.
items.MIN_QUALITY, items.MIN_ILVL, items.MAX_ILVL = 4, 200, 303
function items.worthListing(q, ilvl, inv)
    if inv == 4 or inv == 19 then return true end
    return (q or 0) >= items.MIN_QUALITY and (ilvl or 0) >= items.MIN_ILVL and (ilvl or 0) <= items.MAX_ILVL
end
local index, building, onBuilt = nil, false, {}
local srcEnc, srcDiff = {}, {}       -- item -> encounter, difficulty (journal loot only)
items.gemList = {}
items.instances = {}                 -- instanceID -> {id, name, raid, encounters = {encounterID -> name}, order}

function items.indexReady() return index ~= nil end

---------------------------------------------------------------- the world's progress
-- The best item level out on this realm now: the best of the raid difficulties the
-- journal lists as open here (Sirus keeps that list per realm: Neverest x3 has Ruby
-- Sanctum 25 at 271). The best loot of a difficulty may lie a step above its listed
-- level (the Lich King 25 heroic gives 284 in a 277 raid): its journal loot found by the
-- index counts up to that step. Everything above (a later phase's raids, weekly chests,
-- vendors) is future content, hidden unless the option showFuture is on.
local STEP, CAP_TTL = 7, 60
local entryLevels = {}               -- instance * 10 + difficulty -> {[item level] = true} of its loot
local capValue, capAt
local function journalCap()
    local EJ = C_EncounterJournal
    if not (EJ and EJ.GetInstanceInfoEx) then return nil end
    local ids, seen = {}, {}
    local function note(id) if type(id) == "number" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    -- every instance of the journal when the client keeps its table, else those with loot
    local all = rawget(_G, "JOURNALINSTANCE")
    if type(all) == "table" then for id in pairs(all) do note(id) end end
    for id in pairs(items.instances) do note(id) end
    local best
    for _, inst in ipairs(ids) do
        if isRaid(inst) then
            for diff = 1, 4 do
                local ok, isOpen, _, _, lvl = pcall(EJ.GetInstanceInfoEx, inst, diff)
                lvl = ok and tonumber(lvl) or 0
                -- level 0: the journal does not list this difficulty for the realm
                if isOpen and lvl > 0 then
                    local top = lvl
                    for l in pairs(entryLevels[inst * 10 + diff] or {}) do
                        if l > top and l <= lvl + STEP then top = l end
                    end
                    if not best or top > best then best = top end
                end
            end
        end
    end
    return best
end
-- the cap, or nil when nothing is held back (no such journal). Read again every minute
-- and when the journal reloads its realm data, so a raid opening shows without a restart.
function items.progressCap()
    local now = GetTime()
    if not capAt or now - capAt > CAP_TTL then
        capAt, openCache = now, {}
        local cap = journalCap()
        -- without the realm's list: the best open journal loot, as before (none: no cap)
        if not cap and index and (items.bestOpenIlvl or 0) < items.MAX_ILVL then cap = items.bestOpenIlvl end
        capValue = cap
    end
    return capValue
end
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
-- Keystone (Mythic+) loot the server gives now: the item is of a keystone family (D.mplus)
-- and its level is one the server's own reward table names for the end of a run or the
-- weekly chest of some key. The cap comes from the raids; such loot does not wait for them.
function items.keystoneOut(id, ilvl, name, inv)
    local mp = D.mplus
    if type(mp) ~= "table" or type(mp.fam) ~= "table" or not ilvl then return false end
    local r = rewardTable()
    if not r then return false end
    if not (name and inv) then
        local n, _, _, _, _, i = items.info(id)
        name, inv = n, i
    end
    if not (name and inv and mp.fam[name .. "#" .. inv]) then return false end
    for L = 2, r.top do
        if r.run[L] == ilvl or r.week[L] == ilvl then return true end
    end
    return false
end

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
local journalRefresh = A.debounce(0.5, function() if A.fillPicker then A.fillPicker(true) end end)
function items.journalChanged()
    srcMask = {}
    journalRefresh()
end

-- not out yet on this realm: above the cap, or loot of a closed difficulty (of every one it drops on)
local function isFuture(id, ilvl, cap, name, inv)
    if cap and (ilvl or 0) > cap and not items.keystoneOut(id, ilvl, name, inv) then return true end
    local enc = srcEnc[id]
    if enc == nil then return false end
    local inst = encInstance[enc]
    if items.instanceOpen(inst, srcDiff[id]) then return false end
    local m = diffMask(id)
    for d = 1, 4 do
        if d ~= srcDiff[id] and band(m, lshift(1, d - 1)) ~= 0 and items.instanceOpen(inst, d) then return false end
    end
    return true
end

local function noteSource(id, enc, inst, diff, ilvl)
    srcEnc[id], srcDiff[id] = enc, diff
    if not inst then return end
    local info = items.instances[inst]
    if not info then
        local ok, name = pcall(EJ_GetInstanceInfo, inst)
        info = {id = inst, name = ok and name or ("#" .. inst), raid = isRaid(inst), encounters = {}, order = {}, diffs = {}, low = {}}
        items.instances[inst] = info
    end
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

function items.buildIndex(callback)
    if index then if callback then callback() end return end
    if callback then onBuilt[#onBuilt + 1] = callback end
    if building then return end
    building = true
    local buckets, gems = {}, {}
    local bestOpen = 0               -- the best open journal loot: the cap when the realm list is missing
    local function add(inv, id)
        local b = buckets[inv]
        if not b then b = {}; buckets[inv] = b end
        b[#b + 1] = id
    end
    local finish = function()
        if bestOpen == 0 then bestOpen = items.MAX_ILVL end
        -- the journal loot found counts for the cap now
        capAt = nil
        index = buckets
        items.gemList = gems
        items.bestOpenIlvl = bestOpen
        building = false
        local list = onBuilt
        onBuilt = {}
        for _, fn in ipairs(list) do fn() end
        A.fire("INDEX_READY")
    end
    local function consider(id, classID, inv, q, ilvl, name)
        if (classID == 2 or classID == 4) and inv and inv > 0 and items.worthListing(q, ilvl, inv) then
            if not items.listedName(name) then return end
            local enc, inst, diff = items.drop(id)
            -- closed or later loot is kept too: the lists hold it back (showFuture shows it)
            if enc then
                noteSource(id, enc, inst, diff, ilvl or 0)
                if (ilvl or 0) > bestOpen and items.instanceOpen(inst, diff) then bestOpen = ilvl end
            end
            add(inv, id)
        elseif classID == 3 and D.gem[id] and items.listedName(name) then
            gems[#gems + 1] = id
        end
    end
    if items.hasDatabase() then
        local key
        A.job(function()
            for _ = 1, 800 do
                local id, c = next(IC, key)
                if id == nil then return true end
                key = id
                if type(id) == "number" and id > 0 and type(c) == "table" then
                    consider(id, c[6], c[9], c[3], c[4], c[NAME_FIELD])
                end
            end
        end, 6, finish)
    else
        -- no item table on this server: walk the client's own cache
        local id = 0
        A.job(function()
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
    local future = A.opt("showFuture") == true
    local cap = not future and items.progressCap() or nil
    local out = {}
    for _, info in pairs(items.instances) do
        local shown = future
        if not shown then
            for d, low in pairs(info.low or {}) do
                if items.instanceOpen(info.id, d ~= 0 and d or nil) and (not cap or low <= cap) then shown = true break end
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

local LEGEND_AHEAD = 13             -- legendaries are listed this many item levels above the cap

-- does an item give every stat ticked (stats: {[stat] = true})
local function givesAll(st, want)
    for k in pairs(want) do
        if (st[k] or 0) <= 0 then return false end
    end
    return true
end

-- Item ids for a slot, how many more would pass but are not out yet on this realm, how
-- many wait for their data (the stat filter, the classes not read yet), the wishes among
-- them ({[id] = exact}), and how many are left out as other classes' set pieces.
-- opt: {armor = {[subclass] = true} or nil, text, instance = id or "none", encounter = id,
--   diff = id, stats = {[stat] = true} or nil, wish = items.wishlist() or nil,
--   ownSets = true to leave out what the tooltip gives to other classes only (tier and
--   PvP set pieces), keep = {[id] = true} never left out}
-- The ArimLoot wishes come first; a wished item itself (not its other difficulty) is
-- listed even before it is out on this realm.
function items.candidates(slot, opt)
    local def = A.slotDef[slot]
    if not def or not index then return {}, 0, 0, {}, 0 end
    opt = opt or {}
    local words = opt.text and A.searchWords(opt.text)
    local textId = opt.text and tonumber(opt.text)
    local class = A.class()
    local found = {}
    local db = items.hasDatabase() and IC
    local wantInst, wantEnc, wantDiff = opt.instance, opt.encounter, opt.diff
    local want = opt.stats and next(opt.stats) and opt.stats or nil
    local wl = opt.wish
    local future = A.opt("showFuture") == true
    local cap = not future and items.progressCap() or nil
    local later, waiting, wished = 0, 0, {}
    local ownSets, keep, others, ask = opt.ownSets, opt.keep, 0, nil
    -- the difficulty is a raid's: loot from outside the journal has none, so with that source the filter is off
    if wantInst == "none" then wantDiff = nil end
    local wantBit = wantDiff and wantDiff >= 1 and wantDiff <= 4 and lshift(1, wantDiff - 1) or nil
    for _, inv in ipairs(def.inv) do
        local b = index[inv]
        if b then
            for i = 1, #b do
                local id = b[i]
                local name, q, ilvl, classID, subID
                local c = db and db[id]
                if c then
                    name, q, ilvl, classID, subID = c[NAME_FIELD], c[3], c[4], c[6], c[7]
                else
                    name, q, ilvl, classID, subID = items.info(id)
                end
                if name and name ~= "" then
                    local ok
                    if textId then
                        ok = id == textId
                    else
                        ok = items.usable(classID, subID, inv, slot, class, opt.armor)
                        if ok and wantInst then
                            local enc = srcEnc[id]
                            if wantInst == "none" then ok = enc == nil
                            else
                                ok = enc ~= nil and encInstance[enc] == wantInst
                                if ok and wantEnc then ok = enc == wantEnc end
                            end
                        end
                        -- every difficulty the item drops on counts, not only the one the journal files it under;
                        -- "10 об." and the like are raid modes: a dungeon's loot is not under them
                        if ok and wantDiff then
                            local enc = srcEnc[id]
                            local info = enc and items.instances[encInstance[enc]]
                            ok = info ~= nil and info.raid and (srcDiff[id] == wantDiff or (wantBit ~= nil and band(diffMask(id), wantBit) ~= 0)) or false
                        end
                        if ok and words then ok = A.searchHit(words, name) end
                        local wish, exact
                        if ok and wl then wish, exact = items.wishOf(id, name, wl) end
                        -- not out yet on this realm (an id typed in is shown anyway, a
                        -- wished item too); shirts and tabards have no level that matters.
                        -- Legendaries (Темная Скорбь 284) come from quests and crafting, not
                        -- from the raids that set the cap: they run a tier ahead of it (271:
                        -- up to 284); the later phases' ones (the 303 cloaks) wait.
                        local legend = (q or 0) == 5 and cap and (ilvl or 0) <= cap + LEGEND_AHEAD
                        if ok and not future and not exact and not legend
                            and isFuture(id, ilvl, inv ~= 4 and inv ~= 19 and cap or nil, name, inv) then
                            ok, later = false, later + 1
                        end
                        -- a piece of another class's set (tier, PvP) the class cannot put
                        -- on: left out unless asked for; a wish and the items kept stay.
                        -- One whose data is not in yet stays listed meanwhile and is asked
                        -- for below, in the list's order (with the stat filter it waits
                        -- for its data there anyway)
                        if ok and ownSets and not wish and not (keep and keep[id]) then
                            local fit, never = items.classFits(id, class, true)
                            if fit == false then ok, others = false, others + 1
                            elseif fit == nil and not never and not want then
                                waiting = waiting + 1
                                ask = ask or {}
                                ask[id] = true
                            end
                        end
                        -- the ticked stats, once the item's data is in (asked for in turns)
                        if ok and want then
                            local st, never = items.statsOf(id)
                            if st then ok = givesAll(st, want)
                            else
                                ok = false
                                if not never then waiting = waiting + 1 end
                            end
                        end
                        if ok and wish then wished[id] = exact and true or false end
                    end
                    if ok then found[#found + 1] = {id, ilvl or 0, q or 0, wished[id] ~= nil and 0 or 1} end
                end
            end
        end
    end
    sort(found, function(a, b)
        if a[4] ~= b[4] then return a[4] < b[4] end
        if a[2] ~= b[2] then return a[2] > b[2] end
        if a[3] ~= b[3] then return a[3] > b[3] end
        return a[1] > b[1]
    end)
    local out = {}
    for i = 1, #found do out[i] = found[i][1] end
    -- the classes of the items not read yet: the top of the list first
    if ask then for i = 1, #out do if ask[out[i]] then items.requestLater(out[i]) end end end
    -- An id typed in that the lists do not hold (they keep epics of item level 200-303 with
    -- a name in this language): the item itself is asked of the game. note says what came
    -- of it: {id, state = "outside" (listed now, with why), "slot" (it is for another slot),
    -- "loading", "unknown"}
    local note
    if textId and not out[1] and textId > 0 then
        local name, q, ilvl, classID, _, inv = items.info(textId)
        if name and inv and inv > 0 then
            if def.accept[inv] then
                out[1] = textId
                note = {id = textId, state = "outside", name = name, quality = q, ilvl = ilvl}
            else
                note = {id = textId, state = "slot", name = name}
            end
        elseif name then
            note = {id = textId, state = "slot", name = name}
        elseif hasFailed(textId) then
            note = {id = textId, state = "unknown"}
        else
            items.request(textId)
            note = {id = textId, state = hasFailed(textId) and "unknown" or "loading"}
        end
    end
    return out, later, waiting, wished, others, note
end

---------------------------------------------------------------- forgetting
A.listen("UNLOAD", function()
    index, building = nil, false
    items.gemList, items.instances = {}, {}
    srcEnc, srcDiff, encInstance, openCache, srcMask = {}, {}, {}, {}, {}
    entryLevels, capAt = {}, nil
    if items.clearCaches then items.clearCaches() end
end)

function items.clearCaches()
    queue, queued, qHead, qTail = {}, {}, 1, 0
    baseCache, socketCache, byText, textClash, gemByEnch = {}, {}, nil, nil, nil
    gemCache, gemItemCache, itemSet = {}, {}, nil
    realmVersion, kindLevel = {}, nil
    itemClasses = {}
    -- what failed to load may be asked for again
    failed, noStatsAt = {}, {}
end
