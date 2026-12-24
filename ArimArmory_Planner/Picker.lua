local A = ArimArmory
-- The picker beside the main window: an item for a slot, an enchant for the item in
-- it, a gem for one of its sockets. It stays open, so options can be tried one after
-- another while the stats follow.
local ui, items, gear, stats = A.ui, A.items, A.gear, A.stats
local D = A.data
local S = A.state

local floor, max, min, format, ipairs, pairs, type, tonumber = math.floor, math.max, math.min, string.format, ipairs, pairs, type, tonumber
local band, lshift = bit.band, bit.lshift

local PW, PH = 380, 624
local ROW_H, ROWS = 24, 19
local LIST_TOP = 124
-- the item list has one more row of filters, the tiers
local ITEM_TOP, ITEM_ROWS = 148, 18
-- the gem chooser is narrower and denser: short names, stat ticks above the list
local GEM_W, GEM_ROW_H, GEM_ROWS, GEM_TOP = 350, 20, 21, 164
local GEM_COLS = 4
local GEM_LABEL_W, GEM_FILTER_W = 134, 128

-- mode, slot, socket, data, offset, text; find: the search of all gear (mode "item", no slot)
local P = {}
local f, list, search, filters, title, countText
local statPop          -- the item list's stat filter (opened from its button)
-- the button right of the search that puts the search and the filters back to their
-- defaults, and its painter (made below, called on every fill)
local resetBtn, paintReset
local RESET_W = 22     -- its room beside the search (the box gives it up)
local FAV_TIP ="Избранные камни стоят первыми и видны всегда, даже из скрытых групп."

-- The item list's stat filter: only items that give every ticked stat (their own stats,
-- not gems or effects). {stat, caption in the popup, short caption on the button};
-- the popup shows them in two columns of ten.
local ITEM_STATS = {
    {"str", "Сила", "Сила"}, {"agi", "Ловкость", "Ловк."}, {"int", "Интеллект", "Инт."}, {"spi", "Дух", "Дух"},
    {"sta", "Выносливость", "Вын."}, {"ap", "Сила атаки", "АП"}, {"sp", "Сила заклинаний", "СПД"},
    {"mp5", "Мана за 5 сек.", "МП5"}, {"spen", "Проникающая сп.", "Прон."}, {"resil", "Устойчивость", "Уст."},
    {"crit", "Крит", "Крит"}, {"hit", "Меткость", "Метк."}, {"haste", "Скорость", "Скор."},
    {"exp", "Мастерство", "Маст."}, {"arp", "Пробивание брони", "РПБ"}, {"def", "Защита", "Защ."},
    {"dodge", "Уклонение", "Укл."}, {"parry", "Парирование", "Пар."}, {"block", "Блок", "Блок"},
    {"bv", "Показатель блока", "Щит"},
}
local ITEM_STAT_W = 140          -- its button, right of the search
local POP_COL, POP_ROWS = 132, 10
-- the stats ticked for this character ({[stat] = true}), or nil when none is
-- The two trinket slots and the search of all gear start unfiltered whenever they are opened.
-- They get scratch state, so no reset action can wipe the main gear filter.
local function itemStatStore()
    if P.find or P.slot == 13 or P.slot == 14 then return P end
    return A.cdb
end
local function itemPick()
    local store = itemStatStore()
    local c = store and store.itemStats
    if type(c) ~= "table" then return nil end
    local out
    for _, s in ipairs(ITEM_STATS) do
        if c[s[1]] == true then out = out or {}; out[s[1]] = true end
    end
    return out
end
-- "Инт.+СПД+Крит+Скор." on the button, the full names in its tooltip
local function itemPickText(pick, long)
    local out = {}
    for _, s in ipairs(ITEM_STATS) do if pick[s[1]] then out[#out + 1] = long and s[2] or s[3] end end
    return table.concat(out, long and ", " or "+")
end

---------------------------------------------------------------- the tiers and the class
-- The tiers ticked under the source ({["4.3"] = true}) stay from slot to slot: a set is put
-- together piece by piece. A slot no piece of them goes to (a ring) opens without them, and
-- what is ticked there is for that slot alone.
local function tierPick()
    if P.find then return P.tiers end
    if P.tierSlot ~= P.slot and items.indexReady() then
        P.tierSlot, P.tiersHere = P.slot, nil
        P.tiersOff = P.tiers ~= nil and not items.slotHasTier(P.slot, P.tiers)
    end
    if P.tiersOff then return P.tiersHere end
    return P.tiers
end
local function setTiers(pick)
    if pick and not next(pick) then pick = nil end
    if P.tiersOff and not P.find then P.tiersHere = pick else P.tiers = pick end
end
local function toggleTier(key)
    local pick = {}
    for k in pairs(tierPick() or pick) do pick[k] = true end
    pick[key] = not pick[key] or nil
    setTiers(pick)
end
local function tierNames(pick)
    local out = {}
    for _, step in ipairs(items.tierSteps()) do if pick[step.key] then out[#out + 1] = step.label end end
    return table.concat(out, ", ")
end

local ARMOR_NAMES = {{1, "Ткань"}, {2, "Кожа"}, {3, "Кольчуга"}, {4, "Латы"}}
-- The ticks of the armor types: {[type] = true}. With the class's gear only, its own type at
-- first; for the gear of every class (A.cdb.anyClass) they are kept apart, all of them on.
-- The search of all gear has its own: whatever the class can wear.
local function armorTicks()
    local any = A.cdb.anyClass
    if P.find then
        if type(P.findArmor) ~= "table" or not next(P.findArmor) then
            P.findArmor = {}
            for i = 1, any and 4 or items.ARMOR[A.class()] or 4 do P.findArmor[i] = true end
        end
        return P.findArmor
    end
    local c = A.cdb[any and "armorAny" or "armor"]
    if type(c) ~= "table" or not next(c) then
        c = any and {[1] = true, [2] = true, [3] = true, [4] = true} or {[items.ARMOR[A.class()] or 4] = true}
        A.cdb[any and "armorAny" or "armor"] = c
    end
    return c
end
-- the armor types listed; nil: all of them, and the pieces without a type
function A.armorChoice()
    local c, own = armorTicks(), items.ARMOR[A.class()] or 4
    if A.cdb.anyClass then
        for _, a in ipairs(ARMOR_NAMES) do if not c[a[1]] then return c end end
        return nil
    end
    -- the class cannot wear the heavier ones: a tick left there does not count
    local out = {}
    for k, v in pairs(c) do if v and k <= own then out[k] = true end end
    if not next(out) then out[own] = true end
    return out
end

---------------------------------------------------------------- which enchants fit an item
local function fits(a, classID, subID, inv)
    local cls, sub, invMask = a[3], a[4], a[5]
    if cls and cls >= 0 and classID and cls ~= classID then return false end
    if sub and sub > 0 and subID and band(sub, lshift(1, subID)) == 0 then return false end
    if invMask and invMask > 0 and inv and band(invMask, lshift(1, inv)) == 0 then return false end
    return true
end
A.enchantFits = fits

-- Content not out yet: D.enchLater lists the spells of a later patch, with the stage:
-- 1 the next patch (the data tool: reagents above item level 80, Wrath's last ones are 80,
-- the Fel'yard materials are newer; or the item that puts the enchant on is a craft of
-- that patch: its leg armors and spellthreads), 2 further away (that item is only a
-- placeholder in the client, or missing). An enchant is later when every spell that puts
-- it on the item is (its stage: the nearest of them); one worn now means that stage is out.
local function enchLater(eid, later)
    local applies = D.apply[eid]
    if not (later and applies and applies[1]) then return nil end
    local stage
    for _, a in ipairs(applies) do
        local s = later[a[1]]
        if not s then return nil end
        if not stage or s < stage then stage = s end
    end
    return stage
end
-- the furthest stage among the enchants worn now (0: none of them is later)
local function laterWorn(later)
    local worn = 0
    if not later then return worn end
    for _, w in pairs(S.equipped or {}) do
        local s = (w.ench or 0) > 0 and enchLater(w.ench, later)
        if s and s > worn then worn = s end
    end
    return worn
end

local function enchantList(entry)
    local _, _, _, classID, subID, inv = items.info(entry.id)
    local class = A.class()
    local later = D.enchLater
    local out, seen = {}, {}
    for eid, applies in pairs(D.apply) do
        local en = D.ench[eid]
        if en then
            -- the spell that puts it on this item: one of content out now first
            local fit, fitLater, stage
            for _, a in ipairs(applies) do
                if fits(a, classID, subID, inv) then
                    local s = later and later[a[1]]
                    if not s then fit = a; break end
                    if not fitLater or s < stage then fitLater, stage = a, s end
                end
            end
            local isLater = fit == nil and fitLater ~= nil
            fit = fit or fitLater
            if fit and not (fit[6] == 776 and class ~= "DEATHKNIGHT") then
                -- the same text with other stats is another enchant: the staff "Сила заклинаний III"
                -- (+121) is named like the weapon one (+63)
                local key = en[1] .. "|" .. stats.short(en[2])
                local prev = seen[key]
                local item = {id = eid, name = fit[2], text = en[1], stats = en[2], skill = en[5] or 0, rank = en[6] or 0,
                    proc = en[3] and en[3]:find("p") ~= nil, spell = fit[1], recipe = fit[6], score = stats.value(en[2]),
                    later = isLater, stage = isLater and stage or nil}
                -- one line per effect: one out now wins over a later one, the recipe of a
                -- profession over a test or item copy
                if not prev or (prev.later and not isLater)
                    or (prev.later == isLater and prev.recipe == 0 and fit[6] ~= 0) then
                    if prev then
                        for i, x in ipairs(out) do if x == prev then table.remove(out, i) break end end
                    end
                    out[#out + 1] = item
                    seen[key] = item
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.id > b.id
    end)
    return out
end

---------------------------------------------------------------- gems
local GEM_FILTERS = {
    {"fit", "Подходят в гнездо"}, {"match", "Под цвет гнезда"}, {"red", "Красные"}, {"yellow", "Желтые"},
    {"blue", "Синие"}, {"purple", "Фиолетовые"}, {"orange", "Оранжевые"}, {"green", "Зеленые"},
    {"prismatic", "Радужные"}, {"black", "ЧБ и ЗЧБ"}, {"meta", "Особые"},
}
local COLOR_MASK = {red = 2, yellow = 4, blue = 8, purple = 10, orange = 6, green = 12, prismatic = 14, meta = 1}
-- Four columns, five rows. The labels here are specific to the gem picker.
local GEM_STATS = {
    {"str", "Сила", "Сила"}, {"agi", "Ловк.", "Ловкость"}, {"int", "Интел.", "Интеллект"}, {"spi", "Дух", "Дух"},
    {"sta", "Выносл.", "Выносливость"}, {"ap", "АП", "Сила атаки"}, {"sp", "СПД", "Сила заклинаний"}, {"mp5", "МП5", "Мана каждые 5 секунд"},
    {"crit", "Крит", "Рейтинг критического удара"}, {"haste", "Хаст", "Рейтинг скорости"},
    {"hit", "Метк.", "Рейтинг меткости"}, {"exp", "Маст.", "Рейтинг мастерства"},
    {"arp", "РПБ", "Рейтинг пробивания брони"}, {"spen", "Проник.", "Проникающая способность заклинаний"},
    {"resil", "Рес", "Рейтинг устойчивости"}, {"def", "Защита", "Рейтинг защиты"},
    {"dodge", "Уклон.", "Рейтинг уклонения"}, {"parry", "Парир.", "Рейтинг парирования"},
    {"block", "Р. блок", "Рейтинг блокирования"}, {"bv", "П. щит", "Показатель блокирования щитом"},
}
local GEM_LABELS = {}
for _, s in ipairs(GEM_STATS) do GEM_LABELS[s[1]] = s[2] end
-- normal gems first, the black diamonds after them, the charged ones last
local GEM_GROUP = {black = 2, charged = 3}
-- words a search also finds a gem by
local KIND_WORDS = {black = "чб", charged = "зчб", meta = "мета особый", meta3 = "мета особый", jc = "ювелир", jc2 = "ювелир"}

local function socketColor()
    local info = S.res and S.res.slots[P.slot]
    local sk = info and info.sockets and info.sockets[P.socket]
    return sk and sk.color
end

-- the stats ticked for this character, or nil when none is
local function statPick()
    local c = A.cdb and A.cdb.gemStats
    if type(c) ~= "table" then return nil end
    for _, s in ipairs(GEM_STATS) do if c[s[1]] == true then return c end end
    return nil
end
-- every ticked stat (a stat no tick shows any more does not count)
local function givesAll(st, pick)
    for _, s in ipairs(GEM_STATS) do
        if pick[s[1]] == true and (st[s[1]] or 0) <= 0 then return false end
    end
    return true
end
-- the ticked stats as their captions: "Метк. + Маст."
local function pickText(pick)
    local out = {}
    for _, s in ipairs(GEM_STATS) do if pick[s[1]] == true then out[#out + 1] = s[2] end end
    return table.concat(out, " + ")
end

-- Short names for the narrow list: the first word whole, the others cut to a few
-- letters ("Мягкое Око драк."); a black diamond keeps its own word, a tag says ЧБ.
local LETTER = "[%z\1-\127\192-\255][\128-\191]*"
local VOWEL, UPPER = {}, {}
for ch in ("аеёиоуыэюяАЕЁИОУЫЭЮЯ"):gmatch(LETTER) do VOWEL[ch] = true end
do
    local up = {}
    for ch in ("АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"):gmatch(LETTER) do up[#up + 1] = ch end
    local i = 0
    for ch in ("абвгдеёжзийклмнопрстуфхцчшщъыьэюя"):gmatch(LETTER) do i = i + 1; UPPER[ch] = up[i] end
end
-- "сверкающий" -> "свер.", "зефирит" -> "зеф.": four letters at most, cut after a consonant
local function cutWord(w)
    local l = {}
    for ch in w:gmatch(LETTER) do l[#l + 1] = ch end
    if #l <= 5 then return w end
    local n = 4
    while n > 2 and VOWEL[l[n]] do n = n - 1 end
    return table.concat(l, "", 1, n) .. "."
end
local function gemShortName(g)
    local words = {}
    for w in (g.name or ""):gmatch("[^ \t\r\n]+") do words[#words + 1] = w end
    if g.black then
        local keep = {}
        for i, w in ipairs(words) do
            local lw = A.lower(w)
            local drop = lw:find("^черн") or lw:find("^бриллиант")
                -- "Заряженный мягкий черный бриллиант": the tag says ЗЧБ
                or (i == 1 and g.kind == "charged" and #words > 3 and lw:find("^заряженн"))
            if not drop then keep[#keep + 1] = w end
        end
        if keep[1] then
            local first = keep[1]:match("^" .. LETTER) or ""
            keep[1] = (UPPER[first] or first) .. keep[1]:sub(#first + 1)
            words = keep
        end
    end
    for i = 2, #words do words[i] = cutWord(words[i]) end
    return table.concat(words, " ")
end

-- what a search looks through besides the name: the bonus text, the short stats, the kind
local function gemHay(g)
    if not g.hay then g.hay = (g.text or "") .. " " .. stats.short(g.stats, GEM_LABELS) .. " " .. stats.short(g.stats) .. " " .. (KIND_WORDS[g.kind] or "") end
    return g.hay
end

-- normal gems, then the black diamonds, then the charged ones; favourites before all.
-- Within a group the most of the ticked stats first, then what suits the role.
local function sortGems(list, pick)
    local value, first, group, part = {}, {}, {}, {}
    for _, g in ipairs(list) do
        value[g] = stats.value(g.stats)
        first[g] = items.favGem(g.id) and 0 or 1
        group[g] = GEM_GROUP[g.kind] or 1
        part[g] = pick and items.gemTier(g.stats, pick) or 0
    end
    table.sort(list, function(a, b)
        if first[a] ~= first[b] then return first[a] < first[b] end
        if group[a] ~= group[b] then return group[a] < group[b] end
        if part[a] ~= part[b] then return part[a] > part[b] end
        if value[a] ~= value[b] then return value[a] > value[b] end
        local qa, qb = a.quality or 0, b.quality or 0
        if qa ~= qb then return qa > qb end
        if a.name ~= b.name then return (a.name or "") < (b.name or "") end
        return (a.id or 0) < (b.id or 0)
    end)
end

-- What the socket can take: epic and better, the kinds the settings show and the realm
-- has out, the ticked stats (all of them) and the search. Favourites and the gem in the
-- socket are never hidden. With a search, the matches of hidden kinds come second (they
-- are listed under a caption). Also: how many matches are held back as not out yet, how
-- many are hidden at all, and whether any gem (of any colour or kind) gives all the ticks.
local function gemList()
    local color = socketColor()
    local filter = P.gemFilter or "fit"
    local text = (P.text or ""):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    -- a number is the gem's item or enchant id, or a value of its bonus ("30")
    local textId = tonumber(text)
    local words = A.searchWords(text)
    local pick = statPick()
    local inSocket = items.socketGem(S.plan and S.plan.gear[P.slot], P.socket)
    local out, hidden, avail, later, closed, combo = {}, {}, {}, 0, 0, false
    for _, id in ipairs(items.gemList) do
        local g = items.gemItem(id, nil, true)
        -- the gem in the socket is listed (and marked) whatever its quality or kind
        local mine = inSocket ~= nil and inSocket.id == id
        if g and g.name and (mine or items.gemListed(g)) then
            if pick and not combo then combo = givesAll(g.stats, pick) end
            local ok
            if filter == "fit" then ok = color == nil and true or items.gemFits(g, color)
            elseif filter == "match" then ok = color ~= nil and items.gemMatches(g, color) and items.gemFits(g, color)
            elseif filter == "black" then ok = g.black
            else ok = (g.color or 0) == COLOR_MASK[filter] end
            local open, why = true, nil
            if ok and not (mine or items.favGem(id)) then open, why = items.gemShown(g) end
            open = ok and open
            -- the ticks of stats no shown gem gives are dimmed
            if open then for k in pairs(g.stats) do avail[k] = true end end
            if ok and pick then ok = givesAll(g.stats, pick) end
            if ok and words then
                ok = (textId ~= nil and (id == textId or g.ench == textId)) or A.searchHit(words, g.name, gemHay(g))
            end
            if ok then
                if open then out[#out + 1] = g elseif words then hidden[#hidden + 1] = g
                else
                    closed = closed + 1
                    if why == "later" then later = later + 1 end
                end
            end
        end
    end
    P.gemAvail = avail
    sortGems(out, pick)
    sortGems(hidden, pick)
    return out, hidden, later, closed, combo
end

---------------------------------------------------------------- data for the list
local function current() return S.plan and S.plan.gear[P.slot] end

---------------------------------------------------------------- the gear of the other slots
-- After the slot's own list comes everything else, by slot, every slot folded to one line.
-- With a search or a filter set it is all gone through in the background (items.otherSlots
-- reads the whole index) and the lines say how much each slot has; without one a slot is read
-- when its line is opened. In the search of all gear it is the whole list, the slots open.
-- The rows are made when they are painted, as there may be thousands.
--   tail: {filters = what it was made for, key = that and the state of the data, opt, find,
--     counted = all of it is gone through (done = the key it was done for, busy = not once yet),
--     groups = {{slot, ids or nil while not read, n, key, later}, ...}, n = items,
--     list = {a group (its line), an item id, "wait" or "none", ...}, home = {[i] = its slot},
--     foot = {names of the lines after them}, later, keyed, held, ask, unread as items.otherSlots}
local tail, tailJob, tailWorker
local filterState, resetFilters      -- what is set in the list shown, back to the defaults (below)
local paintRows
local wishRev, statRev = 0, 0
A.listen("WISH_CHANGED", function() wishRev = wishRev + 1 end)
local GROUP_NAME = {[11] = "Кольца", [13] = "Аксессуары"}
local FOOT = {"empty", "later", "keyed", "unread", "reset"}
local LOAD_STATS = 200               -- how many items' stats one click asks the server for

local function setKey(t)
    if not t then return "-" end
    local k = {}
    for x, v in pairs(t) do if v then k[#k + 1] = tostring(x) end end
    table.sort(k)
    return table.concat(k, ",")
end
local function isOpen(slot)
    -- an item asked for by its number is shown at once
    if tail and tail.opt and (tonumber(tail.opt.text or "") or 0) >= 1000 then return true end
    if P.find then return not (P.shut and P.shut[slot]) end
    return P.open ~= nil and P.open[slot] == true
end
-- the lines of the other slots, before anything of them is read; shirts and tabards last
local function restSlots()
    local out = {}
    local own = P.slot == 12 and 11 or P.slot == 14 and 13 or P.slot
    for pass = 1, 2 do
        for _, d in ipairs(A.SLOTS) do
            local s = d.slot
            if s ~= own and s ~= 12 and s ~= 14 and (s == 4 or s == 19) == (pass == 2) then out[#out + 1] = {slot = s} end
        end
    end
    return out
end
-- the groups as rows, and what is said after them
local function flatten()
    local t = tail
    t.list, t.home, t.foot = {}, {}, {}
    local list, home = t.list, t.home
    if not t.counted then t.n, t.later, t.keyed = 0, 0, 0 end
    for _, g in ipairs(t.groups) do
        list[#list + 1] = g
        if isOpen(g.slot) then
            if not t.counted then t.n, t.later = t.n + (g.n or 0), t.later + (g.later or 0) end
            for _, id in ipairs(g.ids or {}) do
                list[#list + 1] = id
                home[#list] = g.slot
            end
            if not g.ids or not g.ids[1] then list[#list + 1] = g.ids and "none" or "wait" end
        end
    end
    local say = {empty = t.counted and not t.busy and not t.groups[1] and not t.unread[1], later = t.later > 0, unread = t.unread[1] ~= nil}
    say.keyed = P.find and t.keyed > 0
    say.reset = P.find and say.empty
    if t.busy and P.find and not list[1] then list[1] = "wait" end
    if not t.busy then for _, k in ipairs(FOOT) do if say[k] then t.foot[#t.foot + 1] = k end end end
end
local runTail
local function finishTail()
    local job, t = tailJob, tail
    tailJob = nil
    local res, g = job.res, job.group
    if g then
        local r = res.groups[1]
        g.ids, g.key, g.later = r and r.ids or {}, job.key, res.later
        g.n = #g.ids
    else
        t.groups, t.held, t.ask = {}, {}, {}
        for i, r in ipairs(res.groups) do t.groups[i] = {slot = r.slot, ids = r.ids, n = #r.ids} end
        t.done, t.busy, t.n, t.later, t.keyed, t.unread = job.key, nil, res.n, res.later, res.keyed, res.unread
    end
    for id in pairs(res.held) do t.held[id] = true end
    for id in pairs(res.ask) do t.ask[id] = true end
    flatten()
    runTail()
    if f and f:IsShown() and P.tailOn then paintRows() end
end
local function stopTail()
    tail, tailJob = nil, nil
    if tailWorker then tailWorker:SetScript("OnUpdate", nil) end
end
-- what is still to be read goes on in the background: all of it, or the slots that are open
runTail = function()
    local t = tail
    if tailJob and tailJob.of == t and tailJob.key == t.key and (not tailJob.group or isOpen(tailJob.group.slot)) then return end
    tailJob = nil
    local group
    local opt = t.opt
    if t.counted then
        if t.done == t.key then return end
    else
        for _, g in ipairs(t.groups) do if not group and isOpen(g.slot) and g.key ~= t.key then group = g end end
        if not group then return end
        opt = {}
        for k, v in pairs(t.opt) do opt[k] = v end
        opt.only = group.slot
    end
    local res, step = items.otherSlots(P.slot, opt)
    tailJob = {of = t, key = t.key, group = group, res = res, step = step}
    if not tailWorker then tailWorker = CreateFrame("Frame") end
    tailWorker:SetScript("OnUpdate", function(self)
        local clock = type(debugprofilestop) == "function" and debugprofilestop
        local t0, n = clock and clock() or 0, 0
        repeat
            if not tailJob then self:SetScript("OnUpdate", nil) return end
            if tailJob.step() then
                self:SetScript("OnUpdate", nil)
                finishTail()
                return
            end
            n = n + 1
        until (clock and clock() - t0 > 4) or (not clock and n >= 20)
    end)
end
-- counted: a search or a filter is set
local function startTail(opt, counted)
    P.tailOn = true
    local filters = table.concat({P.find and "find" or P.slot, tostring(opt.any), setKey(opt.armor), A.lower(opt.text or ""), setKey(opt.tiers),
        tostring(opt.instance), tostring(opt.encounter), tostring(opt.diff), setKey(opt.stats), tostring(opt.lo), tostring(opt.hi),
        tostring(P.showHeld), A.class()}, "|")
    local key = table.concat({filters, items.listStamp(), wishRev, statRev, tostring(A.opt("showKeys")), tostring(A.class() == "WARRIOR" and gear.twoInOne())}, "|")
    -- the same list with newer data: the old rows stay until the new ones are ready; so they
    -- do in the search of all gear, or every letter typed would empty it
    if not tail or tail.filters ~= filters then
        local old = P.find and tail and tail.find and tail or nil
        tail = {filters = filters, find = P.find, counted = counted, busy = counted or nil, n = 0, later = 0, keyed = 0,
            groups = old and old.groups or not counted and restSlots() or {}, held = old and old.held or {}, ask = {}, unread = {}}
    end
    tail.key, tail.opt = key, opt
    flatten()
    runTail()
end
-- a click on a slot's line
local function toggleGroup(slot)
    local open = not isOpen(slot)
    if P.find then P.shut = P.shut or {}; P.shut[slot] = not open or nil
    else P.open = P.open or {}; P.open[slot] = open or nil end
    flatten()
    runTail()
    -- opened at the lower edge: a part of its items comes into sight
    if open then
        local first = #(P.data or {}) + (P.find and 0 or 2)
        for i, g in ipairs(tail.list) do
            if type(g) == "table" and g.slot == slot and first + i - (P.offset or 0) > (P.rows or ROWS) - 4 then
                P.offset = first + i - floor((P.rows or ROWS) / 2)
            end
        end
    end
    paintRows()
end

-- the stats of the items the filter could not judge: the best of them are asked for, the
-- list is made again as they come
local function loadStats()
    local n = 0
    P.statAsked = {}
    for _, id in ipairs(tail and tail.unread or {}) do
        if n >= LOAD_STATS then break end
        n = n + 1
        P.statAsked[n] = id
        items.requestLater(id)
    end
    paintRows()
end
local function statsLeft()
    local n = 0
    for _, id in ipairs(P.statAsked or {}) do if not items.loaded(id) and not items.failed(id) then n = n + 1 end end
    return n
end
local statsCame = A.debounce(1, function()
    if not (f and f:IsShown() and P.mode == "item" and P.statAsked) then return end
    statRev = statRev + 1
    if statsLeft() == 0 then P.statAsked = nil end
    A.fillPicker(true)
end)

-- the slots an item may go to: both of a pair for a ring, a trinket, a weapon either hand holds
local function slotsFor(id, home)
    local _, _, _, classID, subID, inv = items.info(id)
    if inv == 11 or inv == 12 then return {home, gear.PAIR[home]} end
    if (inv == 13 or inv == 17) and items.usable(classID, subID, inv, 17, nil, nil, A.cdb.anyClass) then return {16, 17} end
    return {home}
end
local function inSlots(id, slots)
    for _, slot in ipairs(slots) do
        local e = S.plan and S.plan.gear[slot]
        if e and e.id == id then return true end
    end
    return false
end

-- the rows after the slot's own: an empty one, the banner (not in the search of all gear:
-- there is nothing before them), the slots with their items, what there is to say
local function tailCount()
    if not P.tailOn or not tail then return 0 end
    return (P.find and 0 or 2) + #tail.list + #tail.foot
end
local function rowCount() return #(P.data or {}) + tailCount() end
local EMPTY_ROW = {blank = true}
local function groupRow(g)
    local def, open = A.slotDef[g.slot], isOpen(g.slot)
    return {group = g.slot, open = open, label = GROUP_NAME[g.slot] or def.name, color = A.theme.c.accent, icon = def.emptyIcon,
        right = g.n and A.num(g.n) or "", tip = open and "Щелчок - свернуть." or "Щелчок - развернуть список.",
        act = function() toggleGroup(g.slot) end}
end
local function footRow(what)
    local t = A.theme
    if what == "empty" then
        return {label = P.find and "Ничего не найдено" or "Под эти фильтры для других слотов ничего нет", color = t.c.dim}
    elseif what == "later" then
        return {label = "Еще не вышли: " .. A.num(tail.later) .. ". Показать", color = t.c.accent,
            tip = "Вещи, которых на вашем мире пока неоткуда получить. Они появятся серыми, в конце каждого слота.",
            act = function() P.showHeld = true; A.fillPicker(true) end}
    elseif what == "keyed" then
        return {label = "Еще в ключах: " .. A.num(tail.keyed) .. ". Показать вещи из ключей", color = t.c.accent,
            tip = items.keyWarning, act = function() A.setOpt("showKeys", true) end}
    elseif what == "reset" then
        if not A.cdb.anyClass then
            return {label = "Искать и среди вещей других классов", color = t.c.accent,
                tip = "Снимет отметку «Мой класс»: в списках будет снаряжение всех классов.",
                act = function() A.cdb.anyClass = true; P.findArmor = nil; A.refreshPicker() end}
        end
        return {label = "Сбросить поиск и фильтры", color = t.c.accent, tip = "Сейчас:\n- " .. table.concat(filterState(), "\n- "), act = resetFilters}
    end
    local left = P.statAsked and statsLeft() or 0
    if left > 0 then return {label = "Загружаю характеристики, осталось: " .. A.num(left), color = t.c.dim,
        tip = "Данные вещей приходят с сервера понемногу, список дополнится сам."} end
    return {label = "Статы не проверены у вещей: " .. A.num(#tail.unread) .. ". Загрузить", color = t.c.accent, act = loadStats,
        tip = "Характеристики этих вещей игра еще не получала с сервера, поэтому под отметки они не попали. "
            .. "Щелчок запросит " .. LOAD_STATS .. " лучших по уровню."}
end
local function rowAt(i)
    local data = P.data or {}
    if i <= #data then return data[i] end
    i = i - #data
    if i > tailCount() then return nil end
    local t = A.theme
    if not P.find then
        if i == 1 then return EMPTY_ROW end
        if i == 2 then
            return {banner = true, label = "Вещи для других слотов", right = tail.busy and "считаю..." or tail.counted and A.num(tail.n) or "",
                tip = "Щелкните по слоту ниже, и список его вещей развернется. Щелчок по вещи надевает ее туда, где ей место. "
                    .. "Для колец, аксессуаров и оружия, которое берут в любую руку, аддон спросит, в какой слот."}
        end
        i = i - 2
    end
    local x = tail.list[i]
    if type(x) == "table" then return groupRow(x)
    elseif x == "wait" then return {label = P.find and tail.busy and "Ищу..." or "Загружаю список...", color = t.c.dim}
    elseif x == "none" then return {label = "Здесь ничего нет", color = t.c.dim, tip = tail.later > 0 and "Есть только вещи, которых на вашем мире еще нет." or nil}
    elseif x then
        local name, q, ilvl = items.summary(x)
        local keyItem = items.isKeystone(x, name)
        local held = tail.held[x]
        local wl = P.wishes
        local _, exact
        if wl then _, exact = items.wishOf(x, name, wl) end
        return {id = x, other = tail.home[i], label = name, color = held and t.c.dim or A.qualityHex(q), keyItem = keyItem,
            right = keyItem and ("М+ " .. tostring(ilvl or "?")) or (ilvl and tostring(ilvl) or ""), tier = items.tierOf(x),
            chosen = inSlots(x, slotsFor(x, tail.home[i])), wish = exact, held = held}
    end
    return footRow(tail.foot[i - #tail.list])
end

-- Which classes an item is for is read from its tooltip, and the server gives that only when
-- asked: the rows on screen are asked for, the rest is read as far as the client has it.
local learnVisible = A.debounce(.15, function()
    if not (f and f:IsShown() and P.mode == "item") then return end
    local ask, shown = {}, {}
    for id in pairs(P.ask or {}) do ask[id] = true end
    if P.tailOn and tail then
        for _, id in ipairs(tail.list) do if tail.ask[id] then ask[id] = true end end
    end
    if not next(ask) then return end
    for i = 1, P.rows or ROWS do
        local row = rowAt(i + (P.offset or 0))
        if row and row.id then shown[#shown + 1] = row.id end
    end
    items.learnClasses(ask, shown)
end)
-- The classes read meanwhile: another class's piece leaves the other slots' gear. True when
-- the slot's own list has one and is to be made again.
local function settle()
    local class, own, gone = A.class(), false, nil
    local function known(ask, id)
        local fit, never = items.classFits(id, class, true)
        if fit ~= nil or never then ask[id] = nil end
        return fit == false
    end
    for id in pairs(P.ask or {}) do if known(P.ask, id) then own = true end end
    if tail and tail.list then
        for id in pairs(tail.ask) do if known(tail.ask, id) then gone = gone or {}; gone[id] = true end end
    end
    if gone then
        local groups = {}
        for _, g in ipairs(tail.groups) do
            if g.ids then
                local ids = {}
                for _, id in ipairs(g.ids) do if not gone[id] then ids[#ids + 1] = id end end
                tail.n = tail.n - (#g.ids - #ids)
                g.ids, g.n = ids, #ids
            end
            if not tail.counted or g.n > 0 then groups[#groups + 1] = g end
        end
        tail.groups = groups
        flatten()
    end
    return own
end

-- the filters of an item list as they are set now
local function listOpt(words)
    local lo, hi = P.lo, P.hi
    if lo and hi and lo > hi then lo, hi = hi, lo end
    local pick, tiers = itemPick(), tierPick()
    return {armor = A.armorChoice(), any = A.cdb.anyClass, text = P.text, tiers = tiers, lo = lo, hi = hi,
        instance = P.inst, encounter = P.enc, diff = P.diff, stats = pick, wish = P.wishes, ownSets = not A.cdb.anyClass,
        held = words ~= nil or P.showHeld, heldOther = P.showHeld},
        words ~= nil or pick ~= nil or tiers ~= nil or (P.inst or P.diff or lo or hi) ~= nil
end
-- what an id typed in turned out to be (items.lookup)
local function noteRow(note)
    local t = A.theme
    local text, tip
    if note.state == "outside" then
        return {header = true, label = "Вне списков аддона (найдено по номеру):", color = t.c.dim,
            tip = "В списке эпические вещи от уровня " .. items.MIN_ILVL
                .. " с русским названием. Эта вещь туда не входит, но по номеру ее можно выбрать."}
    elseif note.state == "keys" then
        text = "Вещь из ключей: они скрыты. Показать"
        tip = items.keyWarning
    elseif note.state == "slot" then
        text = "#" .. note.id .. " «" .. note.name .. "» никуда не надевается"
        tip = "Предмет с таким номером есть, но это не снаряжение."
    elseif note.state == "loading" then
        text = "#" .. note.id .. ": загружаю с сервера..."
        tip = "В списках аддона такой вещи нет, спрашиваю сервер. Строка обновится сама."
    else
        text = "#" .. note.id .. ": сервер не знает такого предмета"
        tip = "Сервер не ответил на запрос этой вещи. Через минуту можно попробовать еще раз."
    end
    return {label = text, color = note.state == "keys" and t.c.accent or t.c.dim, tip = tip,
        act = note.state == "keys" and function() A.setOpt("showKeys", true) end or nil}
end
-- the letters came as question marks: say so instead of «ничего не найдено»
local function lostRow()
    return {label = "Игра прислала «?» вместо русских букв", color = A.theme.c.warn,
        tip = "Клиент потерял кириллицу при вводе. Наберите то же слово при английской раскладке, как будто она русская: «rjkmwj» аддон прочтет как «кольцо»."}
end
local EXAMPLES = {"цлк 25 гер", "лана'тель", "т4.3 плечи", "кольцо 264+", "меч скорость", "258-271 латы"}
-- the search of all gear: nothing until something is typed or a filter is set
local function buildFind()
    local t = A.theme
    local data = {}
    local text = P.text or ""
    local words = A.searchWords(text)
    if not items.indexReady() then
        data[1] = {label = "Готовлю список предметов...", color = t.c.dim}
        items.buildIndex(function() if f and f:IsShown() then A.fillPicker() end end)
        return data
    end
    P.wishes = items.wishlist()
    local opt, set = listOpt(words)
    if not set then
        stopTail()
        data[1] = {header = true, label = "Введите, что ищете, или задайте фильтр.", color = t.c.ink}
        data[2] = {header = true, label = "Поиск понимает название, босса, рейд, слот, тир,", color = t.c.dim}
        data[3] = {header = true, label = "уровень, сложность, вид вещи и характеристики.", color = t.c.dim}
        data[4] = EMPTY_ROW
        data[5] = {header = true, label = "Например:", color = t.c.dim}
        for _, x in ipairs(EXAMPLES) do
            data[#data + 1] = {label = x, color = t.c.accent, tip = "Щелчок - искать это.",
                act = function() P.text = x; search:SetText(x); A.fillPicker() end}
        end
        return data
    end
    if A.lostLetters(text) then data[1] = lostRow() end
    startTail(opt, true)
    local id = tonumber(text)
    if id and id >= 1000 then
        local note = items.lookup(id)
        P.waitNote = note.state == "loading" or nil
        if note.state ~= "outside" then data[#data + 1] = noteRow(note) end
    end
    return data
end
local function build()
    local t = A.theme
    local data = {}
    P.tailOn, P.ask, P.waitNote = nil, nil, nil
    if P.find then return buildFind() end
    local def = A.slotDef[P.slot]
    local e = current()
    if P.mode == "item" then
        if e then data[#data + 1] = {special = "clear", label = "Снять предмет", color = t.c.dim} end
        local worn = S.equipped and S.equipped[P.slot]
        if worn and not items.same(worn, e) then
            local name, q = items.name(worn.id)
            -- worn: the entry itself (enchant, gems) for its tooltip; no id, so it is no
            -- list item (no wishlist star, no link of the bare item)
            data[#data + 1] = {special = "worn", label = "Надетый: " .. (name or "?"), color = A.qualityHex(q), icon = items.icon(worn.id),
                worn = worn}
        end
        if not items.indexReady() then
            data[#data + 1] = {label = "Готовлю список предметов...", color = t.c.dim}
            items.buildIndex(function() if f and f:IsShown() then A.fillPicker() end end)
        else
            -- the ticked stats and the ArimLoot wishes (listed first, with a star); other
            -- classes' set pieces left out with the class's gear only, but never the worn or
            -- planned item
            local pick, wl = itemPick(), items.wishlist()
            local keep = {}
            if worn then keep[worn.id] = true end
            if e then keep[e.id] = true end
            -- what is not out yet is listed, under a caption, when a search asks for it (as for
            -- enchants and gems) or after a click on its count under the list
            local words = A.searchWords(P.text or "")
            P.wishes = wl
            local opt, set = listOpt(words)
            opt.keep = keep
            local ids, later, waiting, wished, others, note, held, keyed, ask = items.candidates(P.slot, opt)
            P.total, P.later, P.waiting, P.others, P.ask = #ids, later, waiting, others, ask
            startTail(opt, set)
            if A.lostLetters(P.text) then data[#data + 1] = lostRow() end
            -- found by its number, but worn elsewhere: it is below, among the other slots
            if note and note.state == "slot" and note.inv then note = nil end
            if note then
                data[#data + 1] = noteRow(note)
                P.waitNote = note.state == "loading" or nil
            end
            local hex = wl and items.wishHex() or nil
            -- the item of the other slot of a pair (rings, trinkets, weapons) says where it is
            local pair = gear.PAIR[P.slot]
            local beside = pair and S.plan.gear[pair]
            local function add(id, isHeld)
                local name, q, ilvl = items.summary(id)
                local keyItem = items.isKeystone(id, name)
                local label = name
                if beside and beside.id == id then label = (name or "?") .. "  |cff" .. t.c.dim .. "(" .. A.slotDef[pair].name .. ")|r" end
                data[#data + 1] = {id = id, label = label, color = isHeld and t.c.dim or A.qualityHex(q), keyItem = keyItem,
                    right = keyItem and ("М+ " .. tostring(ilvl or "?")) or (ilvl and tostring(ilvl) or ""), tier = items.tierOf(id),
                    chosen = e and e.id == id, wish = wished[id], wishHex = hex, held = isHeld or nil}
            end
            -- found by its number or wished: listed though not out yet, and marked so
            for _, id in ipairs(ids) do add(id, (tonumber(P.text or "") == id or wished[id] ~= nil) and items.releaseText(id) ~= nil) end
            local keyRow = keyed > 0 and {label = "Еще в ключах: " .. A.num(keyed) .. ". Показать вещи из ключей", color = t.c.accent,
                tip = items.keyWarning, act = function() A.setOpt("showKeys", true) end} or nil
            if not ids[1] and pick and not note then
                if waiting > 0 then
                    data[#data + 1] = {label = "Загружаю характеристики вещей...", color = t.c.dim,
                        tip = "Данные вещей приходят с сервера понемногу, список дополнится сам."}
                else
                    data[#data + 1] = {label = "Нет вещей со всеми: " .. itemPickText(pick), color = t.c.dim,
                        tip = "Ни одна вещь под эти фильтры не дает сразу все отмеченные характеристики. Снимите лишние отметки."}
                end
            elseif not ids[1] and not held[1] and not note then
                data[#data + 1] = {label = "Ничего не найдено для этого слота", color = t.c.dim,
                    tip = later > 0 and "Под эти фильтры есть только вещи, которых на вашем мире еще нет." or nil}
            end
            -- an empty list names what empties it and undoes that with one click
            if not ids[1] and not note then
                if later > 0 and not held[1] then
                    data[#data + 1] = {label = "Еще не вышли: " .. A.num(later) .. ". Показать", color = t.c.accent,
                        act = function() P.showHeld = true; A.fillPicker() end}
                end
                if keyRow then data[#data + 1] = keyRow end
                local set = filterState()
                if set[1] then
                    data[#data + 1] = {label = "Сбросить поиск и фильтры", color = t.c.accent, tip = "Сейчас:\n- " .. table.concat(set, "\n- "),
                        act = resetFilters}
                end
            elseif keyRow and words and not note then
                data[#data + 1] = keyRow
            end
            if held[1] then
                data[#data + 1] = {header = true, label = "Еще не вышли или не подтверждены:", color = t.c.dim,
                    tip = "Их пока неоткуда получить: рейд закрыт, ключи и торговцы таких вещей не дают. Почему скрыта вещь, сказано в ее подсказке."}
                for _, id in ipairs(held) do add(id, true) end
            end
        end
    elseif P.mode == "ench" then
        if not e then return data end
        data[#data + 1] = {special = "noench", label = "Без чар", color = t.c.dim, chosen = (e.ench or 0) == 0}
        local onlyMine = A.cdb.onlyMine
        local text = (P.text or ""):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
        local words = A.searchWords(text)
        -- four digits and more are also the enchant's or its spell's id; shorter ones are
        -- values ("46" finds +46, not the armor kit #46)
        local textId = text:find("^%d%d%d%d+$") and tonumber(text)
        local laterSet = D.enchLater
        local wornStage = laterWorn(laterSet)
        local n, held, later = 0, {}, 0
        for _, x in ipairs(enchantList(e)) do
            local mine = x.skill == 0 or A.buffs.hasProf(x.skill)
            local prof = x.skill > 0 and (gear.PROF_NAME[x.skill] or "проф.") or nil
            local ok = (not onlyMine or mine)
            -- the search reads what the row shows: the name, the stats on the right (as
            -- short as there: "СПД", "Метк."), the bonus text and the profession
            if ok and words then
                ok = (textId and (x.id == textId or x.spell == textId))
                    or A.searchHit(words, x.name, x.text .. " " .. stats.short(x.stats) .. " " .. (prof or "") .. (A.isEmbroidery(x.id) and " прок" or ""))
            end
            if ok then
                local label = x.name
                if prof then label = label .. "  |cff" .. (mine and t.c.dim or t.c.warn) .. "(" .. prof .. ")|r" end
                local row = {ench = x, label = label, color = mine and t.c.ink or t.c.dim, right = A.isEmbroidery(x.id) and "Прок" or stats.short(x.stats),
                    chosen = e.ench == x.id, icon = x.spell and select(3, GetSpellInfo(x.spell)) or nil}
                -- not out yet: held back (the one on the item stays); a search lists it under a caption
                if x.later and (x.stage or 1) > wornStage and not row.chosen then
                    if words then held[#held + 1] = row else later = later + 1 end
                else
                    n = n + 1
                    data[#data + 1] = row
                end
            end
        end
        if held[1] then
            data[#data + 1] = {header = true, label = "Еще не вышли:", color = t.c.dim,
                tip = "Чары следующих обновлений: их материалов или предметов на вашем мире еще нет. Поиск находит их и здесь."}
            for _, row in ipairs(held) do data[#data + 1] = row end
        end
        if n == 0 and not held[1] and words then
            data[#data + 1] = {label = "Ничего не найдено", color = t.c.dim}
        end
        P.total, P.later = n + #held, later
    elseif P.mode == "gem" then
        if not e then return data end
        data[#data + 1] = {special = "nogem", label = "Убрать камень", color = t.c.dim, chosen = (e.gems[P.socket] or 0) == 0}
        if not items.indexReady() then
            data[#data + 1] = {label = "Готовлю список камней...", color = t.c.dim}
            items.buildIndex(function() if f and f:IsShown() then A.fillPicker() end end)
        else
            local shown, hidden, later, closed, combo = gemList()
            P.total, P.later = #shown + #hidden, later
            -- the gem in the socket now, whichever version of it the link holds
            local inSocket = items.socketGem(e, P.socket)
            -- label: the full name (tooltips, chat); short: what the narrow row shows
            local function add(g)
                local tag = ""
                if g.kind == "charged" then tag = "  |cff" .. t.c.gold .. "ЗЧБ|r"
                elseif g.black then tag = "  |cff" .. t.c.gold .. "ЧБ|r" end
                local label, short = g.name .. tag, gemShortName(g) .. tag
                -- the narrow row has no room for the profession: the gem's tooltip names it
                if g.skill and gear.PROF_NAME[g.skill] then label = label .. "  |cff" .. t.c.dim .. "(" .. gear.PROF_NAME[g.skill] .. ")|r" end
                local st = stats.short(g.stats, GEM_LABELS)
                data[#data + 1] = {gem = g, label = label, short = short, color = A.qualityHex(g.quality), icon = g.icon,
                    right = (g.guess and "~" or "") .. (st ~= "" and st or (g.text or "")), chosen = inSocket ~= nil and inSocket.id == g.id,
                    fav = items.favGem(g.id)}
            end
            for _, g in ipairs(shown) do add(g) end
            if hidden[1] then
                data[#data + 1] = {header = true, label = "Скрытые:", color = t.c.dim,
                    tip = "Скрыты в настройках или еще не вышли на вашем мире. Поиск находит их и здесь."}
                for _, g in ipairs(hidden) do add(g) end
            end
            -- nothing at all: say why. No gem gives all the ticked stats, the ones that do
            -- are hidden, or the colour or the search leave none
            if not shown[1] and not hidden[1] then
                local pick = statPick()
                if pick and not combo then
                    data[#data + 1] = {label = "Такого камня нет: " .. pickText(pick), color = t.c.dim,
                        tip = "Ни один камень не дает сразу все отмеченные характеристики. Снимите лишние отметки."}
                elseif closed > 0 then
                    data[#data + 1] = {label = "Только среди скрытых" .. (pick and (": " .. pickText(pick)) or ""), color = t.c.dim,
                        tip = "Такие камни есть, но они скрыты в настройках или еще не вышли на вашем мире. Поиск по названию найдет их."}
                else
                    data[#data + 1] = {label = "Ничего не найдено", color = t.c.dim,
                        tip = pick and "Камни со всеми отмеченными характеристиками есть, но другого цвета или не под этот поиск." or nil}
                end
            end
        end
    end
    return data
end

---------------------------------------------------------------- applying a choice
-- the other hand emptied by a two-hander (gear.put): the chat says what went
function A.tellGone(slot, gone)
    if not gone then return end
    A.print("Снято: " .. (items.name(gone.id) or ("#" .. gone.id)) .. ". С двуручным оружием вторая рука занята"
        .. (A.class() == "WARRIOR" and " (в талантах набора нет «Хватки титана»)" or "") .. ".")
end
-- A list item goes into a slot: the enchant and the gems of the one it takes the place of
-- stay when they fit it.
local function wear(slot, id)
    local slotName = A.slotDef[slot].name
    local old = S.plan and S.plan.gear[slot]
    -- the item the slot holds already: nothing to do. A new entry would lose what a
    -- link gave it and the list does not know (random suffix, unique id, level)
    if not S.plan or (old and old.id == id) then return end
    -- a unique item worn in the other slot of the pair changes places with this one's,
    -- as in the game: a second one could not be worn
    local pair = gear.PAIR[slot]
    local beside = pair and S.plan.gear[pair]
    if beside and beside.id == id and gear.clash(beside, {id = id, gems = {0, 0, 0, 0}}) then
        A.edit(function(p) p.gear[slot], p.gear[pair] = p.gear[pair], p.gear[slot] end, "обмен: " .. slotName .. " и " .. A.slotDef[pair].name)
        return
    end
    local new = {id = id, ench = 0, gems = {0, 0, 0, 0}, suffix = 0, unique = 0, lvl = 0}
    if old then
        -- keep what still fits: the enchant if the new item takes it, the gems in its sockets
        if (old.ench or 0) > 0 then
            local applies = D.apply[old.ench]
            local _, _, _, classID, subID, inv = items.info(id)
            if applies then
                for _, a in ipairs(applies) do if fits(a, classID, subID, inv) then new.ench = old.ench break end end
            end
        end
        -- the gems go into the new item's sockets, now or once it has loaded; gems still
        -- waiting for the item before (picked while loading) keep that one's layout
        local sock, gi = items.sockets(old), old.gemItems
        for i = 1, 4 do new.gems[i] = old.gems[i] or 0 end
        new.gemItems = gi and {gi[1], gi[2], gi[3], gi[4]} or nil
        new.extra = old.extra
        new.refit = old.refit or (sock and #sock.colors) or true
        gear.refitGems(new)
    end
    items.request(id)
    local gone
    A.edit(function(p) gone = gear.put(p.gear, slot, new) end, slotName .. ": новый предмет")
    A.tellGone(slot, gone)
end

-- Which slot of a pair: a small window at the row, a line for each slot with what it holds.
local chooser
local CHOOSER_W, CHOOSER_ROW = 270, 42
local function buildChooser()
    local c = ui.panel("ArimArmorySlotChooser", UIParent, true)
    c:SetFrameStrata("FULLSCREEN_DIALOG"); c:SetFrameLevel(60)
    c.bandHeight = 26
    c:SetWidth(CHOOSER_W); c:SetHeight(52 + 2 * CHOOSER_ROW + 6)
    c.title = ui.line(c, "text", CHOOSER_W - 20)
    c.title:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
    c.title:SetText("Куда надеть?")
    c.name = ui.line(c, "small", CHOOSER_W - 20)
    c.name:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -31)
    c.rows = {}
    for i = 1, 2 do
        local b = CreateFrame("Button", nil, c)
        b:SetWidth(CHOOSER_W - 16); b:SetHeight(CHOOSER_ROW - 4)
        b:SetPoint("TOPLEFT", c, "TOPLEFT", 8, -50 - (i - 1) * CHOOSER_ROW)
        b:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
        b.over = ui.solid(b, "HIGHLIGHT"); b.over:SetAllPoints(b)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetWidth(30); b.icon:SetHeight(30)
        b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
        b.icon:SetTexCoord(.07, .93, .07, .93)
        b.slot = ui.line(b, "text", CHOOSER_W - 66)
        b.slot:SetPoint("TOPLEFT", b, "TOPLEFT", 42, -4)
        b.now = ui.line(b, "small", CHOOSER_W - 66)
        b.now:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 42, 4)
        b:SetScript("OnClick", function(self)
            local id, slot = c.id, self.key
            PlaySound("igMainMenuOptionCheckBoxOn")
            ui.closeDropdowns()
            wear(slot, id)
            A.flashSlot(slot)
        end)
        -- the item worn there now, whole
        b:SetScript("OnEnter", function(self)
            local e = S.plan and S.plan.gear[self.key]
            if e then A.tipItem(self, e, nil, self.key) end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        c.rows[i] = b
    end
    chooser = c
end
local function choose(owner, id, slots)
    if not chooser then buildChooser() end
    local t, c = A.theme, chooser
    ui.closeDropdowns()
    c.id = id
    local name, q, ilvl = items.summary(id)
    c.name:SetText((name or "?") .. (ilvl and ("  " .. ilvl) or ""))
    c.name:SetTextColor(A.rgb(A.qualityHex(q)))
    c.title:SetTextColor(A.rgb(t.c.accent))
    for i, b in ipairs(c.rows) do
        local slot = slots[i]
        local def, e = A.slotDef[slot], S.plan.gear[slot]
        b.key = slot
        b:SetBackdropColor(0, 0, 0, t.flat and .9 or .5)
        b:SetBackdropBorderColor(A.rgb(t.c.line))
        ui.tint(b.over, t.c.accent, .18)
        b.icon:SetTexture(e and items.icon(e.id) or def.emptyIcon or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        b.icon:SetDesaturated(not e)
        b.slot:SetText(def.name)
        b.slot:SetTextColor(A.rgb(t.c.ink))
        if e then
            local now, nowQ, nowLvl = items.summary(e.id)
            b.now:SetText(e.id == id and "эта вещь уже здесь" or ((now or "?") .. (nowLvl and ("  " .. nowLvl) or "")))
            b.now:SetTextColor(A.rgb(e.id == id and t.c.dim or A.qualityHex(nowQ)))
        else
            b.now:SetText("пусто")
            b.now:SetTextColor(A.rgb(t.c.dim))
        end
    end
    c:paint(t)
    -- under the row, or over it when the screen ends there: the row itself stays in sight
    c:ClearAllPoints()
    local low = owner:GetBottom()
    if low and low * owner:GetEffectiveScale() / UIParent:GetEffectiveScale() < c:GetHeight() + 12 then
        c:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 28, 2)
    else
        c:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 28, -2)
    end
    ui.popup(c)
end

local function apply(row, owner)
    local slot = P.slot
    if row.act then row.act() return end
    -- an item of the section «Вещи для других слотов»
    if row.other then
        local slots = slotsFor(row.id, row.other)
        if slots[2] and owner then choose(owner, row.id, slots) return end
        wear(slots[1], row.id)
        A.flashSlot(slots[1])
        return
    end
    if P.find then return end
    if P.mode == "item" then
        local slotName = A.slotDef[slot].name
        if row.special == "clear" then A.edit(function(p) p.gear[slot] = nil end, slotName .. ": снят предмет") return end
        if row.special == "worn" then
            local worn, gone = S.equipped[slot], nil
            A.edit(function(p) gone = gear.put(p.gear, slot, items.copy(worn)) end, slotName .. ": возврат надетого")
            A.tellGone(slot, gone)
            return
        end
        if not row.id then return end
        wear(slot, row.id)
    elseif P.mode == "ench" then
        local id = row.special == "noench" and 0 or (row.ench and row.ench.id)
        if not id then return end
        local now = current()
        -- the enchant it has already (or none, and none chosen): nothing to do
        if not now or ((now.ench or 0) == id and not now.enchWait) then return end
        A.edit(function(p)
            local e = p.gear[slot]
            -- chosen by hand: no longer "not read"
            if e then e.ench = id; e.enchWait = nil end
        end, A.slotDef[slot].name .. (id == 0 and ": убраны чары" or ": чары"))
    elseif P.mode == "gem" then
        local id = row.special == "nogem" and 0 or (row.gem and row.gem.ench)
        if not id then return end
        -- The socket must be there: the list may have been opened for the item the slot held
        -- before. A gem written past the item's sockets would count as a socket the server
        -- added (gear.compute) - stats out of nothing.
        local info = S.res and S.res.slots[slot]
        if not current() or not info or info.entry.id ~= current().id or not (info.sockets and info.sockets[P.socket]) then
            A.print("У предмета в этом слоте нет такого гнезда.")
            A.closePicker()
            return
        end
        local itemID = row.gem and row.gem.id
        -- the version this realm gives, as known now (the row may be older than the data)
        local ver, guess
        if itemID then ver, guess = items.gemVersion(itemID) end
        if ver and not guess then id = ver end
        -- the gem item the socket holds already: its version stays unless the realm's
        -- one is known and differs (Sirus keeps several per gem)
        local cur = itemID and items.socketGem(current(), P.socket)
        if cur and cur.id == itemID and (guess or cur.ench == id or not D.gemVar[itemID]) then return end
        local socket = P.socket
        if id == 0 and (current().gems[socket] or 0) == 0 then return end
        A.edit(function(p)
            local e = p.gear[slot]
            if not e then return end
            e.gems[socket] = id
            -- which gem item it is, for its icon (the link keeps only the enchant)
            e.gemItems = e.gemItems or {}
            e.gemItems[socket] = itemID
        end, A.slotDef[slot].name .. (id == 0 and ": убран камень" or ": камень"))
    end
end

---------------------------------------------------------------- the frame
local function rowTip(self)
    local r = self.row
    if not r then return end
    -- the item worn now, as it is (its enchant and gems), as the slot of the window shows
    -- an item; not compared with itself
    if r.worn then
        A.tipItem(self, r.worn, function()
            GameTooltip:AddLine("Надет сейчас. Щелчок - вернуть его в этот слот.", .82, .86, .89, true)
        end, P.slot)
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if r.id then
        GameTooltip:SetHyperlink("item:" .. r.id)
        items.request(r.id, true)
        items.addSourceLine(GameTooltip, r.id)
        -- a wish: ArimLoot names it in every item tooltip itself
        if r.other then
            local slots = slotsFor(r.id, r.other)
            GameTooltip:AddLine(slots[2] and ("Щелчок - выбрать слот: " .. A.slotDef[slots[1]].name .. " или " .. A.slotDef[slots[2]].name)
                or ("Щелчок - надеть в слот «" .. A.slotDef[slots[1]].name .. "»"), 1, .82, .2, true)
        end
    elseif r.gem then
        GameTooltip:SetHyperlink("item:" .. r.gem.id)
        items.request(r.gem.id, true)
        if r.gem.guess then GameTooltip:AddLine("~ Версия камня пока не подтверждена. Значения предварительные.", 1, .78, .35, true) end
        if r.gem.meta then
            local rule = gear.metaRule(r.gem)
            if rule then GameTooltip:AddLine("Нужно: " .. rule, .82, .86, .89, true) end
        end
        local kind = items.gemKindInfo(r.gem.kind)
        if kind then
            local shown, why = items.gemShown(r.gem)
            local note = not shown and (why == "later" and " (еще не вышли)" or " (скрыта в настройках)") or ""
            GameTooltip:AddLine("Группа: " .. kind.label .. note, .6, .8, 1, true)
        end
    elseif r.ench then
        local x = r.ench
        if x.spell then GameTooltip:SetHyperlink("spell:" .. x.spell) else GameTooltip:SetText(x.name) end
        GameTooltip:AddLine(x.text, .25, 1, .25, true)
        if A.isEmbroidery(x.id) then GameTooltip:AddLine("Прок. Постоянного бонуса к духу нет.", 1, .8, .35, true) end
        if x.later then
            GameTooltip:AddLine(x.stage == 2 and "Еще не вышли: предмета с этими чарами в игре пока нет."
                or "Еще не вышли: материалы или предмет следующего обновления.", 1, .5, .3, true)
        end
        if x.skill > 0 then
            GameTooltip:AddLine("Только для себя: " .. (gear.PROF_NAME[x.skill] or "профессия") ..
                (x.rank > 0 and (" (" .. x.rank .. ")") or ""), 1, .8, .3, true)
        end
    else
        GameTooltip:SetText(r.label or "")
        if r.tip then GameTooltip:AddLine(r.tip, .82, .86, .89, true) end
    end
    GameTooltip:Show()
    -- Shift compares the item with the worn ones, but not the very item worn in the slot
    local worn = S.equipped and S.equipped[r.other or P.slot]
    A.tipCompare(self, not r.id or (worn ~= nil and worn.id == r.id))
end

-- The caption of the other slots' gear: a gold plate over its row, a little higher than it
-- (the row above is empty), so nobody takes what follows for this slot's items.
local function buildBanner(wheel)
    local b = CreateFrame("Button", nil, list)
    b:SetFrameLevel(list:GetFrameLevel() + 6)
    b.bg = ui.solid(b, "BACKGROUND"); b.bg:SetAllPoints(b)
    b.top = ui.solid(b, "BORDER"); b.top:SetHeight(1)
    b.top:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0); b.top:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
    b.low = ui.solid(b, "BORDER"); b.low:SetHeight(1)
    b.low:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0); b.low:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    b.icon = ui.icon(b, "equip", 18, "ARTWORK")
    b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.label = ui.text(b, "title")
    b.label:SetPoint("LEFT", b, "LEFT", 30, 0)
    b.count = ui.text(b, "text")
    b.count:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    b.count:SetJustifyH("RIGHT")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label:GetText() or "")
        GameTooltip:AddLine(self.tip or "", .82, .86, .89, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", wheel)
    b:Hide()
    list.banner = b
end
local function paintBanner(r, row)
    local b = list.banner
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 4)
    b:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
    -- the same gold in both styles: from the light top to the dark bottom
    b.bg:SetGradientAlpha("VERTICAL", .80, .50, .06, 1, 1, .84, .30, 1)
    ui.tint(b.top, "fff3b0", 1); ui.tint(b.low, "6b4300", 1)
    ui.tint(b.icon, "2a1700", 1)
    b.label:SetText(row.label); b.count:SetText(row.right)
    for _, text in ipairs({b.label, b.count}) do
        text:SetTextColor(A.rgb("2a1700"))
        text:SetShadowColor(1, .95, .7, .55)
    end
    b.tip = row.tip
    b:Show()
end

-- what the line under the list says: how much was found and what is still on its way
local function footText()
    local part = P.mode ~= "ench" and items.indexState()
    if part then return "Готовлю список предметов: " .. floor(part * 100) .. "%" end
    local total, later = P.total, P.later
    if P.find then
        if not (P.tailOn and tail) then return "" end
        if tail.busy then return "Ищу..." end
        total, later = tail.n, tail.later
    end
    if not total then return "" end
    local text, notes = "Найдено: " .. A.num(total), {}
    -- what is held back as not out yet on this realm: a click lists it (items)
    if (later or 0) > 0 then
        notes[1] = (P.mode == "item" and ("|cff" .. A.theme.c.accent) or "") .. "еще не вышли: " .. A.num(later) .. (P.mode == "item" and "|r" or "")
    end
    local got, all = items.loadState()
    if got and P.mode ~= "ench" then notes[#notes + 1] = "загрузка: " .. A.num(got) .. " из " .. A.num(all) end
    return text .. (notes[1] and "  (" .. table.concat(notes, "; ") .. ")" or "")
end
local function paintFoot()
    countText:SetText(footText())
    f.count:SetWidth(max(1, countText:GetStringWidth() or 1))
    -- the way down to the other slots' gear and back up, as short as the count leaves room for
    local j, on = f.jump, P.tailOn and tail ~= nil and not P.find
    ui.show(j, on)
    if not on then return end
    local down = P.offset < min(#P.data + 1, rowCount() - (P.rows or ROWS))
    j.down = down
    local room = PW - 24 - (countText:GetStringWidth() or 0) - 12
    local n = tail.busy and ": ..." or tail.counted and ": " .. A.num(tail.n) or ""
    for _, s in ipairs(down and {"Другие слоты" .. n, "Другие слоты", "Ниже"} or {"К началу списка", "К началу", "Выше"}) do
        j.text:SetText(s)
        if (j.text:GetStringWidth() or 0) <= room then break end
    end
    j.text:SetTextColor(A.rgb(j.over and A.theme.c.ink or A.theme.c.accent))
    j:SetWidth(max(1, j.text:GetStringWidth() or 1))
end
-- The loading strip between the filters and the list: the item table being read, then what is
-- asked of the server. Looked at ten times a second while the window is open; it comes up only
-- when the wait is one a person notices.
local METER_AFTER = .4
local function buildMeter()
    local m = CreateFrame("Frame", nil, f)
    m:SetHeight(3)
    m:SetPoint("BOTTOMLEFT", list, "TOPLEFT", 4, 2)
    m:SetPoint("BOTTOMRIGHT", list, "TOPRIGHT", -4, 2)
    m.bg = ui.solid(m, "BACKGROUND"); m.bg:SetAllPoints(m)
    m.bar = ui.solid(m, "ARTWORK")
    m.bar:SetPoint("TOPLEFT", m, "TOPLEFT", 0, 0); m.bar:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 0, 0)
    m.bg:Hide(); m.bar:Hide()
    local wait, since, said = 0, nil, nil
    m:SetScript("OnUpdate", function(self, elapsed)
        wait = wait + (elapsed or 0)
        if wait < .1 then return end
        wait = 0
        local part = P.mode ~= "ench" and items.indexState() or nil
        if not part and P.mode ~= "ench" then
            local got, all = items.loadState()
            if got then part = got / max(1, all) end
        end
        since = part and (since or GetTime()) or nil
        local on = part ~= nil and GetTime() - since >= METER_AFTER
        ui.show(self.bg, on); ui.show(self.bar, on)
        if on then
            local t = A.theme
            ui.tint(self.bg, t.c.line, .5); ui.tint(self.bar, t.c.accent, .9)
            self.bar:SetWidth(max(1, (self:GetWidth() or 1) * min(1, part)))
        end
        local text = footText()
        if text ~= said then said = text; paintFoot() end
    end)
    f.meter = m
end

paintRows = function()
    local t = A.theme
    local rows, rh = P.rows or ROWS, P.rowH or ROW_H
    local gemMode = P.mode == "gem"
    local total = rowCount()
    P.offset = max(0, min(P.offset or 0, total - rows))
    list.banner:Hide()
    for i, r in ipairs(list.rows) do
        local row = i <= rows and rowAt(i + P.offset) or nil
        r.row = row
        if row and row.banner then paintBanner(r, row) end
        if not row then r:Hide() else
            r:Show()
            r.icon:SetTexture(row.icon or (row.id and items.icon(row.id)) or nil)
            ui.show(r.icon, row.icon or row.id)
            -- an empty row and the one under the banner take no mouse
            r:EnableMouse(not row.blank and not row.banner)
            -- the line of a slot: an arrow, its picture, its name
            ui.show(r.head, row.group ~= nil)
            ui.show(r.fold, row.group ~= nil)
            r.icon:SetPoint("LEFT", r, "LEFT", row.group and 19 or 3, 0)
            if row.group then
                ui.tint(r.head, t.c.gold, row.open and .2 or .13)
                ui.setIcon(r.fold, row.open and "caret" or "right")
                ui.tint(r.fold, t.c.accent, 1)
            end
            local pad = row.group and 45 or (row.icon or row.id) and (gemMode and 22 or 28) or 6
            r.label:ClearAllPoints()
            r.label:SetPoint("LEFT", r, "LEFT", pad, 0)
            r.right:ClearAllPoints()
            if gemMode then
                -- the short name, its stats, the favourite star at the end
                local rowW = GEM_W - 24
                r.right:SetPoint("RIGHT", r, "RIGHT", -18, 0)
                r.right:SetWidth(row.gem and (rowW - pad - GEM_LABEL_W - 22) or 0)
                r.label:SetWidth(row.gem and GEM_LABEL_W or (rowW - pad - 4))
                if row.gem then
                    r.star:SetIcon(row.fav and "star" or "staroff")
                    r.star.hex = row.fav and t.c.gold or t.c.dim
                    r.star.tipTitle, r.star.tipBody = "Избранное", FAV_TIP
                    r.star:refresh()
                end
            else
                -- items: the level, then the wishlist star at the end of the row
                local itemRow = P.mode == "item" and row.id ~= nil
                r.right:SetPoint("RIGHT", r, "RIGHT", itemRow and -18 or row.group and -5 or -2, 0)
                local rightW = (row.right and row.right ~= "") and (P.mode == "item" and (row.tier and 72 or row.keyItem and 65 or 36) or 150) or 0
                r.right:SetWidth(rightW)
                r.label:SetWidth(PW - 40 - rightW - pad - (itemRow and 16 or 0))
                if itemRow then
                    -- outline: not on the list; full in the wish colour: on it (by its id); pale:
                    -- an old entry by name only
                    local hex = row.wishHex or items.wishHex()
                    r.star:SetIcon(row.wish ~= nil and "star" or "staroff")
                    r.star.hex = row.wish ~= nil and hex or t.c.dim
                    r.star.glyph:SetAlpha(row.wish == false and .55 or 1)
                    r.star:refresh()
                    if row.wish == nil then
                        r.star.tipTitle, r.star.tipBody = "Добавить в список желаний",
                            "Вещь пойдет первой в списке выбора" .. (rawget(_G, "ArimLootDB") and ", Arim Loot сообщит, когда она выпадет." or ".")
                    elseif row.wish then
                        r.star.tipTitle, r.star.tipBody = "В списке желаний", "Щелчок - убрать из списка."
                    else
                        r.star.tipTitle, r.star.tipBody = "В списке желаний по названию",
                            "Старая запись без ID: подходит любая вещь с таким названием. Щелчок - убрать из списка."
                    end
                    ui.tint(r.wishBg, hex, .09)
                end
            end
            ui.show(r.wishBg, not gemMode and P.mode == "item" and row.wish ~= nil)
            ui.show(r.star, (gemMode and row.gem ~= nil) or (not gemMode and P.mode == "item" and row.id ~= nil))
            if gemMode then r.star.glyph:SetAlpha(1) end
            r.label:SetText(row.banner and "" or row.short or row.label or "")
            r.label:SetTextColor(A.rgb(row.color or t.c.ink))
            r.right:SetText(row.banner and "" or (row.tier and ("|cff" .. t.c.gold .. row.tier.label .. "|r " .. (row.right or "")) or row.right) or "")
            r.right:SetTextColor(A.rgb(t.c.dim))
            ui.show(r.sel, row.chosen)
            ui.tint(r.sel, t.c.accent, .16)
        end
    end
    list.bar:SetHeight(rows * rh)
    list.bar:Update(P.offset, rows, total)
    paintFoot()
    if P.mode == "item" and (P.ask or (P.tailOn and tail and next(tail.ask))) then learnVisible() end
end

-- The tiers: one drop-down, any number of them ticked; it stays open while ticking.
local function paintTiers()
    local b = filters.tiers
    local pick = tierPick()
    b:SetLabel("Тиры: " .. (pick and tierNames(pick) or "любые"))
    b.tipBody = (pick and "Отмечено: " .. tierNames(pick) .. ".\n" or "")
        .. "Только вещи отмеченных тиров, можно несколько. Отметки остаются при переходе к другому слоту. "
        .. "Поиск понимает то же самое: «т4.3», «т10». Правый щелчок - снять отметки."
end
local function tierMenu()
    local pick = tierPick() or {}
    local menu = {{key = "clear", label = "Снять все отметки", disabled = not next(pick)}}
    for pass = 1, 2 do
        local head
        for _, s in ipairs(items.tierSteps()) do
            if (s.out and 1 or 2) == pass then
                if not head then
                    head = true
                    menu[#menu + 1] = {header = true, label = pass == 1 and "Вышли на вашем мире" or "Еще не вышли"}
                end
                menu[#menu + 1] = {key = s.key, label = s.label, right = "ур. " .. s.level, checked = pick[s.key] == true}
            end
        end
    end
    return menu
end
local function buildTiers()
    local b = ui.dropdown(f, 178, {}, function() end)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -122)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if tierPick() then PlaySound("igMainMenuOptionCheckBoxOff"); setTiers(nil); A.fillPicker() end
            return
        end
        PlaySound("igMainMenuOptionCheckBoxOn")
        local open = ui.menuOpenFor(self)
        ui.closeDropdowns()
        if open then return end
        ui.menu(self, tierMenu, function(key)
            if key == "clear" then setTiers(nil) else toggleTier(key) end
            A.fillPicker()
        end, 178)
    end)
    ui.tip(b, "Тиры", "")
    filters.tiers = b
end

-- The item level, from and to: either may stay empty. What is typed counts after a moment,
-- three digits at least.
local function levelBox(key, hint)
    local box, typed
    local function set(v)
        if typed then A.cancel(typed); typed = nil end
        v = v and v >= 100 and v or nil
        if P[key] == v then return end
        P[key] = v
        A.fillPicker()
    end
    box = ui.edit(f, 44, 3, function(v)
        set(v)
        box.saved = P[key]
        return P[key]
    end, hint, function(v)
        if typed then A.cancel(typed) end
        typed = A.after(.35, function() typed = nil; set(v) end)
    end)
    ui.tip(box, "Уровень предмета", "Только вещи с уровнем от и до указанного. Можно заполнить одно поле. "
        .. "Поиск понимает то же самое: «264», «264+», «258-271».")
    filters[key] = box
    return box
end
local function buildLevels()
    levelBox("hi", "до"):SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -122)
    filters.dash = ui.text(f, "small")
    filters.dash:SetPoint("RIGHT", filters.hi, "LEFT", -4, 0)
    filters.dash:SetText("-")
    levelBox("lo", "от"):SetPoint("RIGHT", filters.dash, "LEFT", -4, 0)
    filters.level = ui.text(f, "small")
    filters.level:SetPoint("RIGHT", filters.lo, "LEFT", -7, 0)
    filters.level:SetText("Уровень")
end

-- the stat ticks: dimmed when no shown gem gives the stat (a ticked one stays usable)
local function paintTicks()
    local pick, avail = statPick(), P.gemAvail
    for i, s in ipairs(GEM_STATS) do
        local c = filters["stat" .. i]
        c:Set(pick ~= nil and pick[s[1]] == true)
        c:SetOn(c.value or avail == nil or avail[s[1]] ~= nil)
    end
    ui.show(filters.statClear, pick ~= nil)
end

function A.fillPicker(keep)
    if not f or not f:IsShown() then return end
    P.total, P.later, P.waiting, P.others = nil, nil, nil, nil
    P.data = build()
    if P.mode == "item" then paintTiers() end
    if not keep then P.offset = 0 end
    paintRows()
    if P.mode == "gem" then paintTicks() end
    if paintReset then paintReset() end
end

local function titleText()
    if P.find then return "Поиск по всем вещам" end
    local def = A.slotDef[P.slot]
    if P.mode == "item" then return def.name .. ": предмет" end
    if P.mode == "ench" then return def.name .. ": чары" end
    local color = socketColor()
    return def.name .. ": камень - " .. (A.SOCKET_NAME[color or "prismatic"] or "гнездо")
end

local ARMOR_SLOT = {[1] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true}

local DIFFS = {{0, "Любая сложность"}, {1, "10 об."}, {2, "25 об."}, {3, "10 гер."}, {4, "25 гер."}}

local function setDiff(v)
    filters.diff:Set(v or 0)
    -- the button names the filter while it is off, as the others do
    if (v or 0) == 0 then filters.diff:SetLabel("Сложность") end
end

local function instanceOptions()
    local opts = {{key = "all", label = "Все источники"}, {key = "none", label = "Не из рейдов и подземелий"}}
    local raids, dungeons = {}, {}
    for _, info in ipairs(items.instanceList()) do
        if info.raid then raids[#raids + 1] = info else dungeons[#dungeons + 1] = info end
    end
    if #raids > 0 then opts[#opts + 1] = {header = true, label = "Рейды"} end
    for _, info in ipairs(raids) do opts[#opts + 1] = {key = info.id, label = info.name, indent = true} end
    if #dungeons > 0 then opts[#opts + 1] = {header = true, label = "Подземелья"} end
    for _, info in ipairs(dungeons) do opts[#opts + 1] = {key = info.id, label = info.name, indent = true} end
    return opts
end

local function bossOptions()
    local opts = {{key = "all", label = "Все боссы"}}
    local info = P.inst and P.inst ~= "none" and items.instances[P.inst]
    if info then
        for _, enc in ipairs(info.order) do opts[#opts + 1] = {key = enc, label = info.encounters[enc]} end
    end
    return opts
end

-- the stat filter's button: what is ticked, in short; the full names in its tooltip
local function paintStatButton()
    local b = filters and filters.stats
    if not b then return end
    local pick = itemPick()
    b:SetLabel(pick and itemPickText(pick) or "Статы: любые")
    b.tipBody = (pick and ("Отмечено: " .. itemPickText(pick, true) .. ".\n") or "")
        .. "Только вещи, где есть все отмеченные характеристики (свои, без камней, чар и эффектов). "
        .. (itemStatStore() == P and (P.find and "Здесь фильтр временный" or "Для аксессуаров фильтр временный") .. ". Выбор для остальных вещей сохранен. " or "")
        .. "Правый щелчок - снять отметки."
    if statPop and statPop:IsShown() then statPop:Refresh() end
end

local function setItemStat(key, on)
    local store = itemStatStore()
    local pick = store.itemStats
    if type(pick) ~= "table" then pick = {}; store.itemStats = pick end
    pick[key] = on and true or nil
    if not next(pick) then store.itemStats = nil end
    paintStatButton()
    A.fillPicker()
end
local function clearItemStats()
    itemStatStore().itemStats = nil
    paintStatButton()
    A.fillPicker()
end

-- The popup under the button: the stat ticks in two columns, "Снять все". It stays open
-- while ticking (the list follows at once); the button, its cross, another list opening
-- or the picker closing put it away.
local function buildStatPop()
    local p = ui.panel("ArimArmoryStatFilter", UIParent, false)
    p:SetFrameStrata("FULLSCREEN_DIALOG"); p:SetFrameLevel(50)
    p:SetWidth(2 * POP_COL + 16); p:SetHeight(28 + POP_ROWS * 18 + 34)
    p.head = ui.text(p, "small")
    p.head:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -10)
    p.head:SetText("Вещь дает все отмеченные:")
    p.close = ui.iconButton(p, "close", 14, function() p:Hide() end)
    p.close:SetPoint("TOPRIGHT", p, "TOPRIGHT", -7, -7)
    p.checks = {}
    for i, s in ipairs(ITEM_STATS) do
        local c = ui.check(p, s[2], function(v) setItemStat(s[1], v) end)
        if A.fonts then c.label:SetFontObject(A.fonts.small) end
        c:SetWidth(POP_COL - 4)
        local col, row = floor((i - 1) / POP_ROWS), (i - 1) % POP_ROWS
        c:SetPoint("TOPLEFT", p, "TOPLEFT", 10 + col * POP_COL, -28 - row * 18)
        p.checks[i] = c
    end
    p.clear = ui.button(p, "Снять все", clearItemStats)
    p.clear:SetWidth(96); p.clear:SetHeight(20)
    p.clear:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, 9)
    p.note = ui.text(p, "small")
    p.note:SetPoint("LEFT", p.clear, "RIGHT", 8, 0)
    p.note:SetPoint("RIGHT", p, "RIGHT", -8, 0)
    p.note:SetText("Свои статы вещи")
    function p:Refresh()
        local t = A.theme
        local pick = itemPick() or {}
        for i, s in ipairs(ITEM_STATS) do self.checks[i]:Set(pick[s[1]] == true) end
        self.clear:SetOn(next(pick) ~= nil)
        if t then self.head:SetTextColor(A.rgb(t.c.dim)); self.note:SetTextColor(A.rgb(t.c.dim)) end
    end
    statPop = p
end
-- any other list opening closes it, as the lists close each other
do
    local closeLists = ui.closeDropdowns
    function ui.closeDropdowns()
        closeLists()
        if statPop then statPop:Hide() end
    end
end

-- does the armor filter apply here
local function armorSlot()
    if P.find then return true end
    local def = A.slotDef[P.slot]
    for _, inv in ipairs(def and def.inv or {}) do if ARMOR_SLOT[inv] then return true end end
    return false
end
local function showFilters()
    for _, w in pairs(filters) do w:Hide() end
    if P.mode ~= "item" and statPop then statPop:Hide() end
    if P.mode == "item" then
        filters.keys:Set(A.opt("showKeys")); filters.keys:Show()
        filters.stats:Show()
        paintStatButton()
        local armorSlot = armorSlot()
        local choice, own, any = armorTicks(), items.ARMOR[A.class()] or 4, A.cdb.anyClass
        for i, a in ipairs(ARMOR_NAMES) do
            local c = filters["armor" .. i]
            local can = any or a[1] <= own
            ui.show(c, armorSlot)
            c:SetOn(can)
            c:Set(can and (any and choice or A.armorChoice())[a[1]] or false)
            c.tipTitle = not can and a[2] or nil
            c.tipBody = not can and "Ваш класс это не наденет. Чтобы увидеть и такие вещи, снимите отметку «Мой класс»." or nil
        end
        filters.inst:Show(); filters.inst:Set(P.inst or "all")
        filters.boss:Show(); filters.boss:Set(P.enc or "all")
        filters.boss:SetOn(P.inst ~= nil and P.inst ~= "none")
        filters.diff:Show(); setDiff(P.diff)
        local src = P.inst and P.inst ~= "none" and items.instances[P.inst]
        filters.diff:SetOn(P.inst ~= "none" and not (src and not src.raid))
        -- beside the armor types there is room for two words only
        local mine = filters.myClass
        mine.label:SetText(armorSlot and "Мой класс" or "Только то, что может надеть ваш класс")
        mine:Fit()
        mine:ClearAllPoints()
        if armorSlot then mine:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -70) else mine:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -70) end
        mine:Set(not any); mine:Show()
        paintTiers()
        for _, k in ipairs({"tiers", "level", "lo", "dash", "hi"}) do filters[k]:Show() end
        for _, k in ipairs({"level", "dash"}) do filters[k]:SetTextColor(A.rgb(A.theme.c.dim)) end
        filters.lo:Set(P.lo); filters.hi:Set(P.hi)
    elseif P.mode == "ench" then
        filters.mine:Show(); filters.mine:Set(A.cdb.onlyMine and true or false)
    else
        filters.color:Show(); filters.color:Set(P.gemFilter or "fit")
        for i = 1, #GEM_STATS do filters["stat" .. i]:Show() end
        paintTicks()
    end
end

---------------------------------------------------------------- back to the defaults
-- is the armor filter other than at first (the class's own type alone; every type for the gear
-- of every class; in the search of all gear whatever the class wears)
local function armorChanged()
    local c, own = A.armorChoice(), items.ARMOR[A.class()] or 4
    if A.cdb.anyClass then return c ~= nil end
    if P.find then
        for i = 1, own do if not c[i] then return true end end
        return false
    end
    for k, v in pairs(c) do if v and k ~= own then return true end end
    return not c[own]
end

-- What is set now in the list shown, in words (none: all as by default). Only what
-- narrows this list counts: the armor types in an armor slot, the source for items.
filterState = function()
    local out = {}
    local text = (P.text or ""):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    if text ~= "" then out[#out + 1] = "поиск «" .. text .. "»" end
    if P.mode == "item" then
        local pick = itemPick()
        if pick then out[#out + 1] = "статы: " .. itemPickText(pick, true) end
        if armorSlot() and armorChanged() then
            local c, names = A.armorChoice(), {}
            for _, a in ipairs(ARMOR_NAMES) do if c[a[1]] then names[#names + 1] = a[2] end end
            out[#out + 1] = "броня: " .. table.concat(names, ", ")
        end
        if P.inst then
            local info = P.inst ~= "none" and items.instances[P.inst]
            out[#out + 1] = "источник: " .. (P.inst == "none" and "не из рейдов и подземелий" or (info and info.name or "?"))
            if P.enc and info then out[#out + 1] = "босс: " .. (info.encounters[P.enc] or "?") end
        end
        if P.diff then
            for _, d in ipairs(DIFFS) do if d[1] == P.diff then out[#out + 1] = "сложность: " .. d[2] end end
        end
        local tiers = tierPick()
        if tiers then out[#out + 1] = "тиры: " .. tierNames(tiers) end
        if P.lo or P.hi then out[#out + 1] = "уровень:" .. (P.lo and " от " .. P.lo or "") .. (P.hi and " до " .. P.hi or "") end
        if A.cdb.anyClass then out[#out + 1] = "вещи любого класса" end
        if P.showHeld then out[#out + 1] = "еще не вышедшие показаны" end
    elseif P.mode == "ench" then
        if A.cdb.onlyMine then out[#out + 1] = "скрыты чары чужих профессий" end
    elseif P.mode == "gem" then
        if (P.gemFilter or "fit") ~= "fit" then
            for _, g in ipairs(GEM_FILTERS) do if g[1] == P.gemFilter then out[#out + 1] = "цвет: " .. g[2] end end
        end
        local pick = statPick()
        if pick then out[#out + 1] = "статы: " .. pickText(pick) end
    end
    return out
end

-- The search and every filter of the list shown back to the defaults: items - no stats,
-- the class's gear and its own armor type, any source, boss, difficulty and tier; enchants - every profession; gems - those that fit the socket.
resetFilters = function()
    if P.timer then A.cancel(P.timer); P.timer = nil end
    P.text = ""
    search:SetText("")
    search:ClearFocus()
    if P.mode == "item" then
        itemStatStore().itemStats = nil
        if P.find then P.findArmor = nil elseif armorSlot() then A.cdb.armor = nil end
        A.cdb.anyClass, A.cdb.armorAny = nil, nil
        P.inst, P.enc, P.diff, P.showHeld, P.lo, P.hi = nil, nil, nil, nil, nil, nil
        P.tiers, P.tiersHere, P.tiersOff = nil, nil, nil
    elseif P.mode == "ench" then
        A.cdb.onlyMine = nil
    elseif P.mode == "gem" then
        P.gemFilter = "fit"
        A.cdb.gemStats = nil
    end
    showFilters()
    A.fillPicker()
end

function A.refreshPicker() if f and f:IsShown() then showFilters(); A.fillPicker() end end

-- lit in the accent colour while anything is set, its tooltip says what; dim otherwise
paintReset = function()
    local b = resetBtn
    if not b then return end
    local set = filterState()
    b.hex = A.theme and A.theme.c.accent or nil
    b:SetOn(set[1] ~= nil)
    b.tipBody = set[1] and ("Поиск и фильтры станут как по умолчанию. Сейчас:\n- " .. table.concat(set, "\n- "))
        or "Поиск и фильтры как по умолчанию, сбрасывать нечего."
end

-- The frame's shape for a mode: the gem chooser is narrower, its rows lower and more.
local function layout(mode)
    local gem = mode == "gem"
    P.rows, P.rowH = gem and GEM_ROWS or mode == "item" and ITEM_ROWS or ROWS, gem and GEM_ROW_H or ROW_H
    -- enchants are found by their stats too, items by their id
    search.hint:SetText(mode == "item" and "Название, босс, рейд" or "Название или стат")
    search.tipTitle = mode == "item" and "Поиск" or nil
    -- items: the stat filter's button beside the search
    local shape = gem and "gem" or (mode == "item" and "item" or "wide")
    if P.shape == shape then return end
    P.shape = shape
    local w = gem and GEM_W or PW
    f:SetWidth(w)
    title:SetWidth(w - (mode == "item" and 153 or 50))
    -- the reset button sits right of the search in every mode
    search:SetWidth((gem and (w - 28 - GEM_FILTER_W) or mode == "item" and (w - 28 - ITEM_STAT_W) or (w - 24)) - RESET_W)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -(gem and GEM_TOP or mode == "item" and ITEM_TOP or LIST_TOP))
    list:SetWidth(w - 16); list:SetHeight(P.rows * P.rowH)
    local iconSize = gem and 16 or 20
    for i, r in ipairs(list.rows) do
        r:SetHeight(P.rowH)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * P.rowH)
        r:SetPoint("TOPRIGHT", list, "TOPRIGHT", -8, -(i - 1) * P.rowH)
        r.icon:SetWidth(iconSize); r.icon:SetHeight(iconSize)
        if i > P.rows then r:Hide() end
    end
    list.bar:SetHeight(P.rows * P.rowH)
end

-- Beside the main window, on the side with room; placed again when the scale changes.
local function place()
    local w = A.window
    -- a window slid aside for the picker goes home first: the room is measured from there
    if w.slid then w.slid = nil; A.restorePos(w, "main", 0, 320) end
    f:ClearAllPoints()
    local ws = w:GetEffectiveScale()
    local left, right = (w:GetLeft() or 0) * ws, (w:GetRight() or 0) * ws
    local screen = UIParent:GetRight() * UIParent:GetEffectiveScale()
    local pw = (f:GetWidth() or PW) * f:GetEffectiveScale() + 8
    if right + pw <= screen then
        f:SetPoint("TOPLEFT", w, "TOPRIGHT", 4, 0)
    elseif left - pw >= 0 then
        f:SetPoint("TOPRIGHT", w, "TOPLEFT", -4, 0)
    elseif left - (right + pw - screen) >= 0 then
        -- no room on either side: the window slides left while the picker is open
        local shift = right + pw - screen
        local top = w:GetTop()
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (left - shift) / ws, top)
        w.slid = true
        f:SetPoint("TOPLEFT", w, "TOPRIGHT", 4, 0)
    else
        f:SetPoint("TOPRIGHT", w, "TOPRIGHT", 0, 0)
    end
end

local function create()
    f = ui.panel("ArimArmoryPicker", UIParent, true)
    f:SetWidth(PW); f:SetHeight(PH)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f.bandHeight = 34
    A.registerPanel(f)
    tinsert(UISpecialFrames, "ArimArmoryPicker")
    title = ui.line(f, "text", PW - 50)
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -12)
    local close = ui.iconButton(f, "close", 18, function() f:Hide() end)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -9)
    search = ui.search(f, PW - 24, "Название или ID", function(text)
        if P.text == text then return end
        P.text = text
        if P.timer then A.cancel(P.timer) end
        P.timer = A.after(.15, function() P.timer = nil; A.fillPicker() end)
    end)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -42)
    search:SetMaxLetters(60)
    ui.tip(search, nil, "Ищет по названию, боссу, рейду или подземелью, сложности, слоту, виду вещи, тиру, уровню, характеристике и ID. "
        .. "Слова можно сочетать: «цлк 25 гер плечи», «кольцо 264+ скорость», «т4.3». Русские слова можно набирать и при английской раскладке.")
    -- one click: the search and every filter back to the defaults (the same in all modes)
    resetBtn = ui.iconButton(f, "sync", 18, function() resetFilters() end)
    resetBtn:SetPoint("LEFT", search, "RIGHT", 3, 0)
    ui.tip(resetBtn, "Сбросить фильтры", "")

    filters = {}
    -- (until 1.9.2 a tick «Чужие сеты»: the one of the class took its place)
    A.cdb.otherSets = nil
    filters.keys = ui.check(f, "Ключи М+", function(v) A.setOpt("showKeys", v) end)
    filters.keys:SetPoint("TOPRIGHT", f, "TOPRIGHT", -37, -9)
    filters.keys:SetWidth(99)
    ui.tip(filters.keys, "Вещи из ключей", items.keyWarning)
    -- the armor types side by side, close together: the row keeps room on the right
    -- for the tick of the class
    for i, a in ipairs(ARMOR_NAMES) do
        local c = ui.check(f, a[2], function(v)
            -- at least one of them stays
            local choice = {}
            for k in pairs(A.armorChoice() or armorTicks()) do choice[k] = true end
            choice[a[1]] = v or nil
            if not next(choice) then choice[a[1]] = true; filters["armor" .. i]:Set(true) end
            if P.find then P.findArmor = choice else A.cdb[A.cdb.anyClass and "armorAny" or "armor"] = choice end
            A.fillPicker()
        end)
        ui.tip(c, nil, nil)
        if i == 1 then c:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -70)
        else c:SetPoint("LEFT", filters["armor" .. (i - 1)], "RIGHT", 8, 0) end
        c:Fit()
        filters["armor" .. i] = c
    end
    -- on at first (per character); off: the gear of every class, and it can be put on
    filters.myClass = ui.check(f, "Мой класс", function(v)
        A.cdb.anyClass = not v or nil
        P.findArmor = nil
        showFilters()
        A.fillPicker()
    end)
    ui.tip(filters.myClass, "Только то, что может надеть ваш класс",
        "Снимите отметку, и в списках будет любое снаряжение: чужая броня и оружие, щиты, реликвии, комплекты других классов. "
        .. "Его можно надеть в набор и посмотреть, что получится.\n"
        .. "Вещи из списка желаний и уже надетые видны всегда. Классы части вещей приходят с сервера: пока их нет, вещь видна.")
    filters.inst = ui.listPicker(f, 140, instanceOptions, function(key)
        P.inst = key ~= "all" and key or nil
        P.enc = nil
        -- the difficulties are raid modes: a dungeon and "not from the journal" have none
        local info = P.inst and P.inst ~= "none" and items.instances[P.inst]
        if P.inst == "none" or (info and not info.raid) then P.diff = nil end
        A.fillPicker()
        showFilters()
    end, {rows = 16, listWidth = 260})
    filters.inst:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -96)
    ui.tip(filters.inst, "Источник", "Только добыча этого рейда или подземелья. В списках только то, что открыто на вашем мире.")
    filters.boss = ui.listPicker(f, 118, bossOptions, function(key)
        P.enc = key ~= "all" and key or nil
        A.fillPicker()
    end, {rows = 16, listWidth = 220})
    filters.boss:SetPoint("LEFT", filters.inst, "RIGHT", 4, 0)
    filters.diff = ui.dropdown(f, 90, DIFFS, function(v) P.diff = v ~= 0 and v or nil; setDiff(v); A.fillPicker() end)
    filters.diff:SetPoint("LEFT", filters.boss, "RIGHT", 4, 0)
    ui.tip(filters.diff, "Сложность", "Только добыча с этой сложности рейда.")
    buildTiers()
    buildLevels()
    -- the items' stat filter: a button beside the search, the ticks in a popup under it
    filters.stats = ui.dropdown(f, ITEM_STAT_W, {}, function() end)
    filters.stats:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -42)
    filters.stats:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    filters.stats:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if itemPick() then PlaySound("igMainMenuOptionCheckBoxOff"); clearItemStats() end
            return
        end
        PlaySound("igMainMenuOptionCheckBoxOn")
        local open = statPop and statPop:IsShown()
        ui.closeDropdowns()
        if open then return end
        if not statPop then buildStatPop() end
        statPop:ClearAllPoints()
        statPop:SetPoint("TOPRIGHT", self, "BOTTOMRIGHT", 0, -2)
        statPop:Refresh()
        statPop:Show()
    end)
    ui.tip(filters.stats, "Характеристики вещи", "")
    filters.mine = ui.check(f, "Скрыть чары чужих профессий", function(v) A.cdb.onlyMine = v or nil; A.fillPicker() end)
    filters.mine:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -70); filters.mine:Fit()
    -- the gem chooser: colours beside the search, the stat ticks under it
    filters.color = ui.dropdown(f, GEM_FILTER_W, GEM_FILTERS, function(v) P.gemFilter = v; A.fillPicker() end)
    filters.color:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -42)
    local cellW = floor((GEM_W - 40) / GEM_COLS)
    for i, s in ipairs(GEM_STATS) do
        local c = ui.check(f, s[2], function(v)
            local pick = A.cdb.gemStats
            if type(pick) ~= "table" then pick = {}; A.cdb.gemStats = pick end
            pick[s[1]] = v or nil
            A.fillPicker()
        end)
        -- 77 pixels per checkbox including the label.
        if A.fonts then c.label:SetFontObject(A.fonts.small) end
        c:SetWidth(cellW)
        c:SetPoint("TOPLEFT", f, "TOPLEFT", 12 + ((i - 1) % GEM_COLS) * cellW, -68 - floor((i - 1) / GEM_COLS) * 18)
        ui.tip(c, s[3], "Камни с этой характеристикой, и смешанные с ней тоже. Несколько отметок: только камни со всеми отмеченными.")
        filters["stat" .. i] = c
    end
    filters.statClear = ui.iconButton(f, "close", 14, function()
        A.cdb.gemStats = nil
        A.fillPicker()
    end)
    filters.statClear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -70)
    ui.tip(filters.statClear, "Снять отметки", "Показать камни со всеми характеристиками.")

    list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -LIST_TOP)
    list:SetWidth(PW - 16); list:SetHeight(ROWS * ROW_H)
    list:EnableMouseWheel(true)
    list.rows = {}
    local function wheel(_, delta)
        local n = max(0, min(rowCount() - (P.rows or ROWS), (P.offset or 0) - delta * 3))
        if n ~= P.offset then P.offset = n; paintRows() end
    end
    list:SetScript("OnMouseWheel", wheel)
    for i = 1, max(ROWS, GEM_ROWS) do
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", list, "TOPRIGHT", -8, -(i - 1) * ROW_H)
        r.sel = ui.solid(r, "BACKGROUND"); r.sel:SetAllPoints(r)
        -- a wished item: a light tint of the row in the wish colour
        r.wishBg = ui.solid(r, "BORDER"); r.wishBg:SetAllPoints(r); r.wishBg:Hide()
        -- the caption of a slot among the other slots' gear
        r.head = ui.solid(r, "BORDER"); r.head:SetAllPoints(r); r.head:Hide()
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(r); r.hl:SetTexture(A.white); r.hl:SetVertexColor(1, 1, 1, .08)
        r.fold = ui.icon(r, "right", 12, "ARTWORK")
        r.fold:SetPoint("LEFT", r, "LEFT", 4, 0); r.fold:Hide()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetWidth(20); r.icon:SetHeight(20)
        r.icon:SetPoint("LEFT", r, "LEFT", 3, 0)
        r.icon:SetTexCoord(.07, .93, .07, .93)
        r.label = ui.line(r, "small", 200)
        r.right = ui.line(r, "small", 60)
        r.right:SetJustifyH("RIGHT")
        r.right:SetPoint("RIGHT", r, "RIGHT", -2, 0)
        -- the star at the end of a row: a gem's favourite mark, an item's wishlist mark
        r.star = ui.iconButton(r, "staroff", 14, function(self)
            local row = self:GetParent().row
            if row and row.gem and row.gem.id then
                items.setFavGem(row.gem.id, not items.favGem(row.gem.id))
                A.fillPicker(true)
            elseif row and row.id and P.mode == "item" then
                A.wish.toggle(row.id)
                A.fillPicker(true)
                GameTooltip:Hide()
            end
        end)
        r.star:SetPoint("RIGHT", r, "RIGHT", -1, 0)
        ui.tip(r.star, "Избранное", FAV_TIP)
        r.star:Hide()
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnClick", function(self, button)
            if not self.row then return end
            -- Shift and a click (either button) on an item links it to the chat, as everywhere
            -- in the game. The right button alone does nothing on any row: only the left one
            -- applies (before, it fell through and applied enchants, gems and «Снять предмет»).
            if IsModifiedClick("CHATLINK") and self.row.id then
                local _, link = GetItemInfo(self.row.id)
                if link then A.linkToChat(link) end
                return
            end
            if button == "RightButton" then return end
            if IsModifiedClick("DRESSUP") and self.row.id then
                local _, link = GetItemInfo(self.row.id)
                if link then DressUpItemLink(link) end
                return
            end
            PlaySound("igMainMenuOptionCheckBoxOn")
            apply(self.row, self)
        end)
        r:SetScript("OnEnter", rowTip)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", wheel)
        list.rows[i] = r
    end
    buildBanner(wheel)
    buildMeter()
    -- the bar in the 8 px right of the rows (they end 8 px short of the list), its strip
    -- 6 px out over the frame's margin: the stars at the rows' ends stay clear
    list.bar = ui.scrollbar(list, {onScroll = function(n) P.offset = n; paintRows() end, onWheel = function(d) wheel(nil, d) end})
    list.bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 6, 0)
    list.bar:SetHeight(ROWS * ROW_H)

    -- the count: its tooltip says what the realm gives now, a click lists what it does not yet
    f.count = CreateFrame("Button", nil, f)
    f.count:SetHeight(16); f.count:SetWidth(1)
    f.count:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 9)
    countText = ui.text(f.count, "small")
    countText:SetPoint("LEFT", f.count, "LEFT", 0, 0)
    f.count.text = countText
    f.count:SetScript("OnClick", function()
        if P.mode ~= "item" or not (P.showHeld or (P.find and tail and tail.later or P.later or 0) > 0) then return end
        P.showHeld = not P.showHeld or nil
        PlaySound(P.showHeld and "igMainMenuOptionCheckBoxOn" or "igMainMenuOptionCheckBoxOff")
        A.fillPicker()
        -- down to them: they come after everything that is out
        if P.showHeld then
            for i, row in ipairs(P.data) do if row.held then P.offset = max(0, i - 2); paintRows() break end end
        end
    end)
    f.count:SetScript("OnEnter", function(self)
        if P.mode ~= "item" or not items.indexReady() then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText("Что вышло на вашем мире")
        for _, line in ipairs(items.releaseSummary()) do GameTooltip:AddLine(line, .82, .86, .89, true) end
        if (P.others or 0) > 0 then
            GameTooltip:AddLine("Комплекты других классов скрыты: " .. A.num(P.others) .. ". Их показывает снятая отметка «"
                .. (armorSlot() and "Мой класс" or "Только то, что может надеть ваш класс") .. "».", .82, .86, .89, true)
        end
        if P.showHeld or (P.find and tail and tail.later or P.later or 0) > 0 then
            GameTooltip:AddLine(P.showHeld and "Щелчок - снова скрыть то, что не вышло." or "Щелчок - показать в конце списка то, что еще не вышло.", .6, .6, .6, true)
        end
        GameTooltip:Show()
    end)
    f.count:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- down to the gear of the other slots, and back to the top
    local jump = CreateFrame("Button", nil, f)
    jump:SetHeight(16); jump:SetWidth(1)
    jump:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 9)
    jump.text = ui.text(jump, "small")
    jump.text:SetPoint("RIGHT", jump, "RIGHT", 0, 0)
    jump.text:SetJustifyH("RIGHT")
    jump:SetScript("OnClick", function(self)
        PlaySound("igMainMenuOptionCheckBoxOn")
        -- the banner first in the list
        P.offset = self.down and #P.data + 1 or 0
        paintRows()
    end)
    jump:SetScript("OnEnter", function(self) self.over = true; self.text:SetTextColor(A.rgb(A.theme.c.ink)) end)
    jump:SetScript("OnLeave", function(self) self.over = nil; self.text:SetTextColor(A.rgb(A.theme.c.accent)) end)
    ui.tip(jump, "Вещи для других слотов", "Они идут в конце списка, после вещей для этого слота.")
    jump:Hide()
    f.jump = jump
    A.listen("THEME_CHANGED", function(t)
        countText:SetTextColor(A.rgb(t.c.dim))
        if f:IsShown() then A.fillPicker(true) end
    end)
    f:SetScript("OnHide", function()
        P.mode, P.tailOn, P.statAsked, P.wishes, P.ask = nil, nil, nil, nil, nil
        stopTail()
        ui.closeDropdowns()
        local w = A.window
        if w and w.slid then w.slid = nil; A.restorePos(w, "main", 0, 320) end
    end)
    -- gems and enchants show what the item data says; the item list is made again only when
    -- something in it waits for the data that came
    local function came()
        if not f:IsShown() then return end
        if P.mode ~= "item" then A.fillPicker(true) return end
        if P.statAsked then statsCame() end
        if settle() or (P.waiting or 0) > 0 or P.waitNote then A.fillPicker(true) else paintRows() end
    end
    A.listen("LIST_LOADED", came)
    A.listen("ITEMS_LOADED", came)
    -- a kind of gems hidden or shown in the settings
    A.listen("GEM_LOCK_CHANGED", function() if f:IsShown() and P.mode == "gem" then A.fillPicker(true) end end)
    -- the main window changed size: the side with room may have changed too
    A.listen("SCALE_CHANGED", function() if f:IsShown() then place() end end)
    -- the plan changed: chosen marks and socket colours follow
    A.views.picker = {paint = function()
        if not f:IsShown() then return end
        -- the item the list was opened for went, or the socket did (another item was put in)
        if P.mode ~= "item" then
            if not (S.plan and S.plan.gear[P.slot]) then A.closePicker() return end
            local info = S.res and S.res.slots[P.slot]
            if P.mode == "gem" and info and not info.loading and info.sockets and not info.sockets[P.socket] then
                A.closePicker()
                return
            end
        end
        A.fillPicker(true)
    end}
    A.listen("SETTINGS_CHANGED", function(key)
        if key ~= "showKeys" then return end
        if P.inst and P.inst ~= "none" and not A.opt(key) then
            local present
            for _, instance in ipairs(items.instanceList()) do if instance.id == P.inst then present = true end end
            if not present then P.inst, P.enc, P.diff = nil, nil, nil end
        end
        if f:IsShown() and P.mode == "item" then showFilters(); A.fillPicker() end
    end)
end

-- mode: "item", "ench", "gem", or "find": the search of all gear, no slot
local KEPT = {"inst", "enc", "diff", "tiers", "lo", "hi"}
function A.openPicker(mode, slot, socket)
    if not A.window then return end
    if not f then create() end
    local find = mode == "find" or nil
    if find then mode, slot, socket = "item", nil, nil end
    if (mode == "ench" or mode == "gem") and not (S.plan and S.plan.gear[slot]) then
        mode = "item"
    end
    -- (the socket is kept as a number: nil is socket 1 on both sides of the comparison)
    local same = f:IsShown() and P.mode == mode and P.find == find and P.slot == slot and (P.socket or 1) == (socket or 1)
    -- the search of all gear starts with nothing set; the filters of the slots' lists wait
    if not same and find and not P.find then
        P.bank = {}
        for _, k in ipairs(KEPT) do P.bank[k] = P[k] end
    end
    if not same and (find or P.find) then
        for _, k in ipairs(KEPT) do P[k] = not find and P.bank and P.bank[k] or nil end
        P.findArmor, P.tiersOff, P.tiersHere = nil, nil, nil
    end
    P.mode, P.slot, P.socket, P.find = mode, slot, socket or 1, find
    if not same and mode == "item" and (find or slot == 13 or slot == 14) then P.itemStats = nil end
    if not same then
        P.tierSlot, P.statAsked, P.open, P.shut = nil, nil, nil, nil
        P.text, P.showHeld = "", nil
        search:SetText("")
        P.offset = 0
        stopTail()
    end
    if mode == "gem" and not same then P.gemFilter = "fit" end
    title:SetText(titleText())
    layout(mode)
    showFilters()
    place()
    f:paint(A.theme)
    f:Show()
    countText:SetTextColor(A.rgb(A.theme.c.dim))
    A.fillPicker(same)
end
-- the magnifier of the window: opens the search of all gear ready to type, closes it again
function A.toggleFind()
    if f and f:IsShown() and P.find then A.closePicker() return end
    if S.collapsed then A.setCollapsed(false) end
    if S.page ~= "gear" and A.selectPage then A.selectPage("gear") end
    A.openPicker("find")
    search:SetFocus()
end

function A.closePicker() if f then f:Hide() end end
function A.pickerSlot() return f and f:IsShown() and P.mode == "item" and P.slot or nil end
