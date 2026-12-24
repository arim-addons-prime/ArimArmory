local A = ArimArmory
-- Gear: a set of slot entries ({[slot] = entry}) and everything computed from it:
-- summed stats (items, enchants, gems, socket bonuses, active meta gems, set
-- bonuses), per-slot details for the paper doll, average item level and GearScore.
local D = A.data
local items = A.items
local gear = {}
A.gear = gear

local floor, max, pairs, ipairs, next, type = math.floor, math.max, pairs, ipairs, next, type
local band = bit.band

local function add(into, st, k)
    if not st then return end
    k = k or 1
    for key, v in pairs(st) do
        if type(v) == "number" and key:sub(1, 1) ~= "_" and key ~= "dps" then
            into[key] = (into[key] or 0) + v * k
        end
    end
end
gear.addStats = add

---------------------------------------------------------------- professions
-- base spell of each profession: knowing its name means the profession is learnt
local PROF_SPELL = {[333] = 7411, [202] = 4036, [165] = 2108, [197] = 3908, [164] = 2018, [773] = 45357,
    [755] = 25229, [776] = 53428, [129] = 3273}
local PROF_NAME = {[333] = "Наложение чар", [202] = "Инженерное дело", [165] = "Кожевничество",
    [197] = "Портняжное дело", [164] = "Кузнечное дело", [773] = "Начертание", [755] = "Ювелирное дело",
    [776] = "Рунная кузня", [129] = "Первая помощь"}
gear.PROF_NAME = PROF_NAME
local profCache, profAt = {}, 0
function gear.hasProfession(skill)
    if not skill or skill == 0 then return true end
    if GetTime() - profAt > 30 then profCache = {}; profAt = GetTime() end
    local v = profCache[skill]
    if v == nil then
        v = false
        local id = PROF_SPELL[skill]
        local name = id and GetSpellInfo(id)
        if name and GetSpellInfo(name) then v = true end
        profCache[skill] = v
    end
    return v
end

---------------------------------------------------------------- the gear worn now
-- An added socket (belt buckle, blacksmith sockets) is not in the link: it shows as a
-- gem past the item's own sockets, or as an extra empty socket in the tooltip.
local function lastGem(e)
    for i = 4, 1, -1 do if (e.gems[i] or 0) > 0 then return i end end
    return 0
end
gear.lastGem = lastGem

local function detectExtra(slot, e)
    local sock = items.sockets(e)
    if not sock then return lastGem(e) > 0 and nil end
    local native = #sock.colors
    if lastGem(e) > native then return true end
    local tip = items.scanTip
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip:SetInventoryItem("player", slot)
    local empty = 0
    local names = {}
    for _, k in ipairs({"EMPTY_SOCKET_RED", "EMPTY_SOCKET_YELLOW", "EMPTY_SOCKET_BLUE", "EMPTY_SOCKET_META",
        "EMPTY_SOCKET_PRISMATIC", "EMPTY_SOCKET_NO_COLOR"}) do
        local s = rawget(_G, k)
        if type(s) == "string" then names[A.lower(s)] = true end
    end
    for i = 2, tip:NumLines() do
        local fs = _G["ArimArmoryScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text and names[A.lower((A.plain(text):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")))] then empty = empty + 1 end
    end
    local filled = 0
    for i = 1, 4 do if (e.gems[i] or 0) > 0 then filled = filled + 1 end end
    return empty + filled > native or nil
end

-- which gem items sit in a linked item (the link only holds their enchants)
function gear.gemItemsOf(link)
    if not GetItemGem or not link then return nil end
    local out, any = {}, false
    for i = 1, 4 do
        local _, gemLink = GetItemGem(link, i)
        local id = gemLink and tonumber(gemLink:match("item:(%d+)"))
        if id then out[i] = id; any = true end
    end
    return any and out or nil
end

-- how well an enchant suits an item: 2 a spell of it takes this kind of item, 1 only the
-- item class matches (Sirus slot masks are not always right), nil made for other items.
-- Second: how many kinds of item that spell takes (fewer: made for this one, so the
-- staff version of "Сила заклинаний III" wins over the weapon one of the same name)
local lshift, tonumber = bit.lshift, tonumber
local function maskBits(m)
    if not m or m <= 0 then return 32 end
    local n = 0
    while m > 0 do n = n + m % 2; m = floor(m / 2) end
    return n
end
local function enchantFit(eid, classID, subID, inv)
    local best, kinds
    for _, a in ipairs(D.apply[eid] or {}) do
        local cls, sub, invMask = a[3], a[4], a[5]
        if not classID or cls < 0 or cls == classID then
            local full = classID and (not subID or sub <= 0 or band(sub, lshift(1, subID)) ~= 0)
                and (not inv or invMask <= 0 or band(invMask, lshift(1, inv)) ~= 0)
            local tier, k = full and 2 or 1, maskBits(sub) + maskBits(invMask)
            if not best or tier > best or (tier == best and k < kinds) then best, kinds = tier, k end
        end
    end
    return best, kinds
end
gear.enchantFit = enchantFit

-- Sirus weapon illusions take the enchant field of the link; the real enchant is then
-- only in the tooltip of the worn item, as its own line. Only enchants players can apply
-- count: gems, random suffixes and socket bonuses share their texts with item lines.
local enchByText
local function enchantsByText(text)
    if not enchByText then
        enchByText = {}
        for id in pairs(D.apply) do
            local en = D.ench[id]
            local t = en and en[1]
            if t and not t:find("^Иллюзия") then
                local l = enchByText[t]
                if not l then l = {}; enchByText[t] = l end
                l[#l + 1] = id
            end
        end
    end
    return enchByText[text]
end
A.listen("UNLOAD", function() enchByText = nil end)

-- 2 a green line (enchants: Sirus codes them |c..1EFF00, the client paints them green),
-- 1 another colour, 0 white (the item's own stats and random suffixes)
local function lineColor(fs, text)
    local green, colored
    for r, g, b in text:gmatch("|c%x%x(%x%x)(%x%x)(%x%x)") do
        r, g, b = tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
        if g >= 192 and r < 128 and b < 128 then green = true
        elseif r < 240 or g < 240 or b < 240 then colored = true end
    end
    local fr, fg, fb
    if fs then fr, fg, fb = fs:GetTextColor() end
    if fr and fg and fb then
        if fg > .75 and fr < .5 and fb < .5 then green = true
        elseif not (fr > .95 and fg > .95 and fb > .95) then colored = true end
    end
    return green and 2 or colored and 1 or 0
end

local function statSum(st)
    local s = 0
    for _, v in pairs(st or {}) do if type(v) == "number" then s = s + v end end
    return s
end

-- the real enchant under an illusion, and whether the tooltip shows an illusion line
local function realEnchant(unit, slot, e)
    local _, _, _, classID, subID, inv = items.info(e.id)
    -- a gem's line reads like an enchant ("+35 к силе заклинаний" is a gem and a ring
    -- enchant): as many lines of a text as there are such gems are the gems
    local gemLines = {}
    for i = 1, 4 do
        local en = (e.gems[i] or 0) > 0 and D.ench[e.gems[i]]
        if en and en[1] then gemLines[en[1]] = (gemLines[en[1]] or 0) + 1 end
    end
    local tip = items.scanTip
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip:SetInventoryItem(unit, slot)
    local best, bestScore, bestKinds, bestSum, sawIllusion
    for i = 2, tip:NumLines() do
        local fs = _G["ArimArmoryScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        local plain = text and A.plain(text):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
        -- an illusion's line: "Иллюзия: ..." or a name in the illusions' pink (21456 "Возрождение")
        if plain and (plain:find("^Иллюзия") or text:find("|c%x%x[Ff][Ff]7[Ff][Ff][Ff]")) then
            sawIllusion = true
        elseif plain and (gemLines[plain] or 0) > 0 then
            gemLines[plain] = gemLines[plain] - 1
        elseif plain and plain ~= "" then
            local color = lineColor(fs, text)
            local ids = color > 0 and enchantsByText(plain)
            for _, id in ipairs(ids or {}) do
                -- only an enchant made for this kind of item: no ring enchant on a staff
                local tier, kinds = enchantFit(id, classID, subID, inv)
                if tier then
                    local score, sum = color * 4 + tier, statSum(D.ench[id][2])
                    if not best or score > bestScore or (score == bestScore and (kinds < bestKinds
                        or (kinds == bestKinds and sum > bestSum))) then
                        best, bestScore, bestKinds, bestSum = id, score, kinds, sum
                    end
                end
            end
        end
    end
    -- third: the tooltip was there. A worn item's tooltip has more than its name; an empty
    -- one (the client has not got the item yet) says nothing about the enchant
    return best, sawIllusion, tip:NumLines() >= 2
end

-- one slot of a unit: its entry, nil when there is no link (nothing, or still loading)
function gear.readSlot(unit, def)
    local link, via = GetInventoryItemLink(unit, def.slot), "link"
    local e = items.parse(link)
    if not e and unit ~= "player" and A.resolve then
        link, via = A.resolve.probe(unit, def)
        e = items.parse(link)
    end
    if not e then return nil end
    if unit ~= "player" and A.resolve then A.resolve.observed(unit, def.slot, e, via) end
    if def.extra and unit == "player" then e.extra = detectExtra(def.slot, e) end
    if def.extra and unit ~= "player" and lastGem(e) > 0 then
        local sock = items.sockets(e)
        if sock and lastGem(e) > #sock.colors then e.extra = true end
    end
    e.gemItems = gear.gemItemsOf(link)
    for i = 1, 4 do
        if (e.gems[i] or 0) > 0 and not (e.gemItems and e.gemItems[i]) then
            local id = items.uniqueGem(e.gems[i])
            if id then
                e.gemItems = e.gemItems or {}
                e.gemItems[i] = id
            end
        end
    end
    A.realm.link(link, "equipped", e)
    -- a worn gem tells which version of it this realm gives
    if e.gemItems then
        for i = 1, 4 do items.noteGemVersion(e.gemItems[i], e.gems[i]) end
    end
    local en = (e.ench or 0) > 0 and D.ench[e.ench]
    local illusion = en and en[1] and en[1]:find("^Иллюзия")
    -- a weapon enchant this data does not know may be a newer illusion: its tooltip tells
    local unknown = not en and (e.ench or 0) > 0 and (def.slot == 16 or def.slot == 17 or def.slot == 18)
    if illusion or unknown then
        local real, sawIllusion, ready = realEnchant(unit, def.slot, e)
        if illusion or sawIllusion then e.ench = real or 0 end
        -- No tooltip yet: what is under the illusion is not known, which is not "no enchant".
        -- The entry is marked and read again (UI.lua: the inspect queue, recompute).
        if not ready and not real then e.enchWait = true end
    end
    return e
end

-- An entry whose enchant could not be read (enchWait) is read again from the unit that
-- wears the same item. true when the enchant is known now.
function gear.retryEnchant(unit, def, e)
    if not (e and e.enchWait) then return false end
    local now = gear.readSlot(unit, def)
    if not now or now.id ~= e.id or now.enchWait then return false end
    e.ench, e.enchWait = now.ench or 0, nil
    return true
end

function gear.fromUnit(unit)
    local g = {}
    for _, def in ipairs(A.SLOTS) do
        g[def.slot] = gear.readSlot(unit, def)
    end
    return g
end

-- Slots where the game shows an item but gives no link yet: an item the client has not
-- loaded (on Sirus often a transmogrified one - the inspect data names the LOOK's item,
-- GetInventoryItemID, and the link comes once the real item is loaded).
-- {[slot] = the id the game names, or 0}
function gear.unreadSlots(unit, g)
    local out = {}
    local byId = type(GetInventoryItemID) == "function" and GetInventoryItemID
    local byTex = type(GetInventoryItemTexture) == "function" and GetInventoryItemTexture
    for _, def in ipairs(A.SLOTS) do
        if not g[def.slot] then
            local id = byId and byId(unit, def.slot)
            if id or (byTex and byTex(unit, def.slot)) then out[def.slot] = tonumber(id) or 0 end
        end
    end
    return out
end

function gear.equipped() return gear.fromUnit("player") end

-- a player with nothing on: no slot has an item id or icon (they come before the link,
-- so an item that is still loading is not mistaken for an empty slot)
function gear.wearsNothing(unit)
    local byId = type(GetInventoryItemID) == "function" and GetInventoryItemID
    local byTex = type(GetInventoryItemTexture) == "function" and GetInventoryItemTexture
    if not (byId or byTex) or not (unit == "player" or UnitIsPlayer(unit)) then return false end
    -- out of sight the client knows nothing of the items
    if unit ~= "player" and type(UnitIsVisible) == "function" and not UnitIsVisible(unit) then return false end
    for _, def in ipairs(A.SLOTS) do
        if GetInventoryItemLink(unit, def.slot) or (byId and byId(unit, def.slot)) or (byTex and byTex(unit, def.slot)) then
            return false
        end
    end
    return true
end

-- 1.2.0 could take the line of a gem in an illusioned weapon for its enchant: a ring
-- enchant "+35 к силе заклинаний" on a staff holding that gem. Such an enchant is made
-- for another class of item and reads like one of the item's gems.
local function misreadEnchant(e, slot, classID)
    if slot ~= 16 and slot ~= 17 and slot ~= 18 then return false end
    local en = classID and (e.ench or 0) > 0 and D.ench[e.ench]
    if not en then return false end
    local gems = e.gems or {}
    for i = 1, 4 do
        local g = (gems[i] or 0) > 0 and D.ench[gems[i]]
        -- D.apply only for such a twin: gear.compute asks this for every weapon
        if g and g[1] == en[1] then return D.apply[e.ench] ~= nil and not enchantFit(e.ench, classID) end
    end
    return false
end
gear.misreadEnchant = misreadEnchant

-- the worn copy of the same item gives the real enchant, otherwise there is none
local function wornEnchant(e, slot, eq, classID)
    local w = eq and eq[slot]
    if not (w and w.id == e.id and (w.ench or 0) > 0) then return 0 end
    if misreadEnchant(w, slot, classID) then return 0 end
    local en = D.ench[w.ench]
    return (en and en[1] and en[1]:find("^Иллюзия")) and 0 or w.ench
end

-- sets saved by 1.1.0 before illusions were read keep the illusion as their enchant,
-- sets saved by 1.2.0 may hold a misread one
function gear.fixIllusions(g, eq)
    for slot, e in pairs(g or {}) do
        local en = (e.ench or 0) > 0 and D.ench[e.ench]
        local _, _, _, classID = items.info(e.id)
        if (en and en[1] and en[1]:find("^Иллюзия")) or misreadEnchant(e, slot, classID) then
            e.ench = wornEnchant(e, slot, eq, classID)
        end
    end
end

-- The picker before 1.2 always stored the first version of a gem (D.gem); Sirus keeps
-- several (D.gemVar) and the realm gives one of them. A known realm version replaces
-- that first one; a version still being guessed is left until the gem's data is in (the
-- plan on screen is looked at again with every recount). Returns how many were put right.
function gear.fixGemVersions(g)
    local n = 0
    for _, e in pairs(g or {}) do
        for i = 1, 4 do
            local ench = e.gems and e.gems[i] or 0
            local item = ench > 0 and (e.gemItems and e.gemItems[i] or items.gemItemOf(ench))
            local v = item and D.gemVar[item] and D.gem[item]
            if v and v[1] == ench then
                local ver, guess = items.gemVersion(item)
                if ver and not guess and ver ~= ench then
                    e.gems[i] = ver
                    e.gemItems = e.gemItems or {}
                    e.gemItems[i] = item
                    n = n + 1
                end
            end
        end
    end
    return n
end

function gear.copy(g)
    local out = {}
    for slot, e in pairs(g or {}) do out[slot] = items.copy(e) end
    return out
end

-- A set that holds a misread enchant (gear.misreadEnchant) is put right once its item is
-- known: one's own set takes the enchant of the worn copy of the same item, another
-- player's set has none (this character's weapon tells nothing about his). The sum itself
-- (gear.compute) changes nothing in the set it is given. true when something changed.
function gear.fixMisread(g, eq, foreign)
    local changed = false
    for slot, e in pairs(g or {}) do
        if slot == 16 or slot == 17 or slot == 18 then
            local _, _, _, classID = items.info(e.id)
            if misreadEnchant(e, slot, classID) then
                e.ench = foreign and 0 or wornEnchant(e, slot, eq, classID)
                changed = true
            end
        end
    end
    return changed
end

-- An inspected player's slot older versions filled with what the game named for it: under a
-- transmogrification that is the LOOK, not the item. It cannot be told from a real item
-- for sure; a bare entry (no enchant, gems, suffix, level) of an item far below the rest
-- of a level 80 set is most likely one ("Невидимая броня", item level 1).
function gear.looksLikeLook(e)
    if not e or (e.ench or 0) ~= 0 or (e.lvl or 0) ~= 0 or (e.suffix or 0) ~= 0 or (e.unique or 0) ~= 0 then return false end
    for i = 1, 4 do if (e.gems and e.gems[i] or 0) ~= 0 then return false end end
    local _, _, ilvl = items.info(e.id)
    return ilvl ~= nil and ilvl > 0 and ilvl < 150
end

function gear.sameSlot(a, b, slot)
    return items.same(a and a[slot], b and b[slot])
end

---------------------------------------------------------------- planning rules
-- puts an item into a slot; a two-hander empties the off hand (Titan's Grip aside)
-- Returns the entry of the other hand when it had to go.
function gear.put(g, slot, e)
    g[slot] = e
    if not e or (slot ~= 16 and slot ~= 17) then return end
    local main = g[16]
    if not main or not g[17] then return end
    local _, _, _, _, mainSub, mainInv = items.info(main.id)
    if mainInv ~= 17 or (A.class() == "WARRIOR" and gear.twoInOne(mainSub)) then return end
    local other = slot == 16 and 17 or 16
    local gone = g[other]
    g[other] = nil
    return gone
end
-- "Хватка титана" (46917) holds a two-handed axe, mace, sword or, on Sirus, polearm in one
-- hand. By the talents of the plan; true while they are not known.
local GRIP, GRIP_SUB = 46917, {[1] = true, [5] = true, [6] = true, [8] = true}
function gear.twoInOne(subID)
    if subID and not GRIP_SUB[subID] then return false end
    local T = A.talents
    local tree, snap = T.tree(), T.counted(A.state.plan)
    if not tree or not snap then return true end
    for tab, tt in ipairs(tree) do
        for _, tl in ipairs(tt.list) do
            if ((snap.ranks[tab] or {})[tl.index] or 0) > 0 and T.spell(tab, tl.index, 1) == GRIP then return true end
        end
    end
    return false
end
-- The slot of a pair whose item the game would not let be worn beside the other one: the same
-- unique item, or two of a kind only one of which may be worn (items.sockets reads it)
local PAIR = {[11] = 12, [12] = 11, [13] = 14, [14] = 13, [16] = 17, [17] = 16}
gear.PAIR = PAIR
function gear.clash(a, b)
    if not (a and b and a.id and b.id) or a.id == 0 or b.id == 0 then return false end
    local x, y = items.sockets(a), items.sockets(b)
    return x ~= nil and y ~= nil and x.unique ~= nil and x.unique == y.unique
end

-- A new item in a slot keeps the gems of the one before, laid out for that one's
-- sockets (e.refit: how many it had of its own, true if not known). Once the new item's
-- sockets are known the gems move into them: its own sockets in place, the gem of the
-- added socket into the added socket. The rest goes: in a link the game shows every gem,
-- socket or not. false while the item is still loading.
function gear.refitGems(e)
    local sock = e.refit and items.sockets(e)
    if not sock then return false end
    local n = #sock.colors
    local old = e.refit == true and n or e.refit
    local g, gi = e.gems, e.gemItems or {}
    local og, ogi = {g[1], g[2], g[3], g[4]}, {gi[1], gi[2], gi[3], gi[4]}
    for i = 1, 4 do
        local from = (i <= n and i <= old and i) or (e.extra and i == n + 1 and old + 1) or nil
        g[i], gi[i] = from and og[from] or 0, from and ogi[from] or nil
    end
    e.gemItems, e.refit = gi, nil
    return true
end

---------------------------------------------------------------- meta gems
-- condition rules: {color, comparator, compareColor, value}; colours 1 meta 2 red 3 yellow 4 blue
function gear.metaActive(gem, counts)
    local rules = gem and gem.cond and D.cond[gem.cond]
    if not rules then return true end
    for _, r in ipairs(rules) do
        local cur = counts[r[1]] or 0
        local cmp = (r[3] and r[3] > 0) and (counts[r[3]] or 0) or r[4]
        local op = r[2]
        if op == 2 and not (cur < cmp) then return false end
        if op == 3 and not (cur > cmp) then return false end
        if op == 5 and not (cur >= cmp) then return false end
    end
    return true
end

-- "2 синих, больше красных чем желтых" style text for a meta gem's requirement
local COLOR_NAME = {[1] = "особых", [2] = "красных", [3] = "желтых", [4] = "синих"}
function gear.metaRule(gem)
    local rules = gem and gem.cond and D.cond[gem.cond]
    if not rules then return nil end
    local parts = {}
    for _, r in ipairs(rules) do
        local c = COLOR_NAME[r[1]] or "?"
        if r[3] and r[3] > 0 then
            local c2 = COLOR_NAME[r[3]] or "?"
            if r[2] == 3 then parts[#parts + 1] = "больше " .. c .. ", чем " .. c2
            elseif r[2] == 2 then parts[#parts + 1] = "меньше " .. c .. ", чем " .. c2
            else parts[#parts + 1] = c .. " не меньше, чем " .. c2 end
        else
            if r[2] == 5 then parts[#parts + 1] = "не меньше " .. r[4] .. " " .. c
            elseif r[2] == 3 then parts[#parts + 1] = "больше " .. r[4] .. " " .. c
            else parts[#parts + 1] = "меньше " .. r[4] .. " " .. c end
        end
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------- the big sum
-- result:
--   stats    summed stats
--   slots    [slot] = {entry, loading, enchText, enchStats, sockets = {{color, gem, fits, match}}, native,
--                      bonusText, bonusActive, warn = {...}}
--   metas    {{slot, gem, active, rule}}
--   sets     {{id, name, count, bonuses = {{pieces, text, active}}}}
--   ilvl, missing (items still loading), warnings (counts), jcGems, metaOff
-- profs: {[skill line] = true / false}, the professions the set is counted with (Buffs.lua;
-- nil: nothing is held back). What only a master of a profession the set lacks could wear -
-- a jeweler's gem, a ring enchant, the smith's socket, a "for yourself" enchant - is marked
-- (slot.warn.prof, noProf on the enchant / socket) and left out of the sums.
function gear.compute(g, profs)
    -- a second piece of a unique item: shown and marked, nothing of it is in the sums
    for _, slot in ipairs({12, 14, 17}) do
        if gear.clash(g[PAIR[slot]], g[slot]) then
            local rest = {}
            for k, v in pairs(g) do if k ~= slot then rest[k] = v end end
            local r = gear.compute(rest, profs)
            local s = gear.compute({[slot] = g[slot]}, profs).slots[slot]
            s.warn = {dup = true}
            r.slots[slot] = s
            r.warn.dup = (r.warn.dup or 0) + 1
            return r
        end
    end
    local r = {stats = {}, slots = {}, metas = {}, sets = {}, missing = 0,
        warn = {ench = 0, gem = 0, socket = 0, bonus = 0, prof = 0}}
    local function lacks(skill) return profs ~= nil and (skill or 0) > 0 and profs[skill] == false end
    -- passive effects of items that do not stack with themselves: the strongest counts
    local soloEquip = {}
    local function noProf(s, skill)
        s.warn.prof = s.warn.prof or {}
        s.warn.prof[skill] = (s.warn.prof[skill] or 0) + 1
        r.warn.prof = r.warn.prof + 1
        r.noProf = r.noProf or {}
        r.noProf[skill] = (r.noProf[skill] or 0) + 1
    end
    local st = r.stats
    local counts = {0, 0, 0, 0}
    local setCount, setSlots = {}, {}
    local class = A.class()
    local ilvlSum = 0
    local jcGems = 0
    local mainInv, offInv
    for _, def in ipairs(A.SLOTS) do
        local slot = def.slot
        local e = g[slot]
        if e and e.id and e.id > 0 then
            -- a set stored while its new item was still loading finishes moving its gems
            if e.refit then gear.refitGems(e) end
            local s = {entry = e, warn = {}}
            r.slots[slot] = s
            local name, q, ilvl, classID, subID, inv = items.info(e.id)
            s.name, s.quality, s.ilvl, s.inv, s.classID, s.subID = name, q, ilvl, inv, classID, subID
            if slot == 16 then mainInv = inv elseif slot == 17 then offInv = inv end
            -- a misread enchant (gear.misreadEnchant) does not count; the set itself is put right
            -- by gear.fixMisread, where it is known whose set it is - the sum changes nothing in it
            local ench = e.ench or 0
            if ench > 0 and misreadEnchant(e, slot, classID) then ench = 0; s.enchMisread = true end
            if not def.cosmetic then
                local base = items.baseStats(e)
                if base then
                    add(st, base)
                    s.dps = base.dps
                else
                    r.missing = r.missing + 1
                    s.loading = true
                end
            end
            -- enchant
            local en = ench > 0 and D.ench[ench]
            if en then
                s.enchText, s.enchStats = en[1], en[2]
                if lacks(en[5]) then
                    s.enchNoProf = en[5]
                    noProf(s, en[5])
                else
                    add(st, en[2])
                end
            elseif ench > 0 then
                -- an enchant this data does not know: nothing of it is in the sums, and that is told
                s.enchText = "Чары #" .. ench
                s.enchUnknown = true
                r.warn.unknown = (r.warn.unknown or 0) + 1
            end
            -- the enchant could not be read yet (gear.readSlot): not "no enchant"
            if e.enchWait then
                s.enchWait = true
                r.warn.wait = (r.warn.wait or 0) + 1
            end
            -- sockets: the item's own, then the added one
            local sock = not def.cosmetic and items.sockets(e)
            local colors = {}
            if sock then for i, c in ipairs(sock.colors) do colors[i] = c end end
            local native = #colors
            -- the smith's socket in bracers and gloves (the belt's buckle is anyone's)
            local smithOff = e.extra and def.extra and not def.buckle and lacks(164)
            if e.extra and def.extra then colors[#colors + 1] = "prismatic" end
            s.native = native
            s.sockets = {}
            local matched = true
            -- once the sockets are known, gems left over from another item do not count;
            -- gems brought from the item before wait for the new one (gear.refitGems)
            local n = sock and #colors or (e.refit and 0 or max(#colors, lastGem(e)))
            -- gems of the entry past the item's own sockets sit in sockets the server added
            -- (on Sirus a ring may have one): a worn or inspected item really has them. Gems
            -- carried from another item are fitted before (gear.refitGems), so none are left over.
            -- Where the added socket is the player's own choice (belt, bracers, gloves) and it was
            -- switched off (extra == false), a gem left past the item's sockets is not in the set.
            if sock and not e.refit and lastGem(e) > n and not (def.extra and e.extra == false) then
                for i = n + 1, lastGem(e) do colors[i] = "prismatic" end
                n = lastGem(e)
            end
            -- the item's passive spells ("Если на персонаже": Items.lua, items.equipLine)
            if sock and sock.equip then
                s.equip = sock.equip
                for k, v in pairs(sock.equip) do
                    if sock.equipSolo and sock.equipSolo[k] then soloEquip[k] = max(soloEquip[k] or 0, v)
                    else st[k] = (st[k] or 0) + v end
                end
            end
            for i = 1, n do
                local color = colors[i]
                local gid = e.gems[i] or 0
                local gem = gid > 0 and items.socketGem(e, i) or nil
                local info = {color = color, gem = gem, extra = (i > native and color == "prismatic")}
                s.sockets[i] = info
                -- a gem the set's professions cannot wear, or the socket of a smith the set
                -- is not: shown, marked, not counted
                local off = (smithOff and i > native and 164) or (gem and lacks(gem.skill) and gem.skill) or nil
                if off then
                    info.noProf = off
                    info.fits = true
                    noProf(s, off)
                    if i <= native then matched = false end
                    gem = nil
                end
                if gem then
                    info.fits = color == nil or gem.colorGuess or items.gemFits(gem, color)
                    info.match = color ~= nil and items.gemMatches(gem, color)
                    -- a gem this data does not know: nothing of it is in the sums
                    if gem.colorGuess and not next(gem.stats or {}) then
                        s.warn.unknownGem = true
                        r.warn.unknown = (r.warn.unknown or 0) + 1
                    end
                end
                -- a gem the socket does not take (a plain gem in a meta socket, a meta gem in a
                -- plain one: left there by the item the slot held before) cannot be put in
                -- the game either: shown, marked, not counted
                if gem and not info.fits then
                    s.warn.fit = true
                    r.warn.fit = (r.warn.fit or 0) + 1
                    if i <= native then matched = false end
                    gem = nil
                end
                if gem then
                    if gem.skill == 755 then
                        jcGems = jcGems + 1
                        info.jc = true
                    end
                    if gem.meta then
                        r.metas[#r.metas + 1] = {slot = slot, gem = gem}
                        counts[1] = counts[1] + 1
                    else
                        add(st, gem.stats)
                        local m = gem.colorGuess and 0 or (gem.color or 0)
                        if band(m, 2) ~= 0 then counts[2] = counts[2] + 1 end
                        if band(m, 4) ~= 0 then counts[3] = counts[3] + 1 end
                        if band(m, 8) ~= 0 then counts[4] = counts[4] + 1 end
                    end
                elseif color and not info.noProf and info.fits ~= false then
                    r.warn.gem = r.warn.gem + 1
                    s.warn.gem = true
                end
                if i <= native and (not gem or not info.match) then matched = false end
            end
            if sock and native > 0 then
                s.bonusText = sock.bonusText
                s.bonusActive = matched
                if matched then add(st, sock.bonus) elseif sock.bonusText then r.warn.bonus = r.warn.bonus + 1 end
            end
            -- what is still missing on this slot
            if not def.cosmetic and not s.loading then
                local wantEnch = def.ench == true
                if def.ench == "ring" then
                    if profs then wantEnch = profs[333] == true else wantEnch = gear.hasProfession(333) end
                end
                if def.ench == "offhand" then wantEnch = classID == 2 or inv == 14 end
                if def.ench == "ranged" then wantEnch = class == "HUNTER" and inv ~= 28 and inv ~= 25 end
                if slot == 16 or slot == 17 then wantEnch = wantEnch and (classID == 2 or inv == 14) end
                if wantEnch and ench == 0 and not e.enchWait and not s.enchMisread then
                    s.warn.ench = true
                    r.warn.ench = r.warn.ench + 1
                end
                if def.buckle and not e.extra then
                    s.warn.socket = true
                    r.warn.socket = r.warn.socket + 1
                end
            end
            -- set pieces
            local sid = items.setOf(e.id)
            if sid then
                setCount[sid] = (setCount[sid] or 0) + 1
                setSlots[sid] = setSlots[sid] or {}
                setSlots[sid][slot] = true
            end
            -- item level
            if not def.cosmetic and slot ~= 4 and slot ~= 19 then
                ilvlSum = ilvlSum + (ilvl or 0)
            end
        end
    end
    for k, v in pairs(soloEquip) do st[k] = (st[k] or 0) + v end
    -- one two-hander counts for both hands' level
    if mainInv == 17 and not r.slots[17] then
        ilvlSum = ilvlSum + (r.slots[16].ilvl or 0)
    end
    -- The number of the character window comes from the server, whole. By the characters it
    -- was compared on, it is the sum of the 17 slots without the head, over 16, rounded down;
    -- gear.ownLevel puts the character's own sets on the server's number exactly.
    r.ilvlAll = ilvlSum / 17
    r.ilvlRaw = (ilvlSum - (r.slots[1] and r.slots[1].ilvl or 0)) / 16
    r.ilvl = floor(r.ilvlRaw + 1e-6)
    -- jewelcrafter gems (Dragon's Eye) are unique: three at most
    r.jcGems = jcGems
    if jcGems > 3 then r.warn.jc = jcGems end
    -- meta gems: active only when the gem colours meet the condition
    for _, m in ipairs(r.metas) do
        m.active = gear.metaActive(m.gem, counts)
        m.rule = gear.metaRule(m.gem)
        if m.active then add(st, m.gem.stats) else r.metaOff = m end
        local s = r.slots[m.slot]
        if s then s.metaActive = m.active end
    end
    r.colorCounts = counts
    -- set bonuses
    for sid, n in pairs(setCount) do
        local s = D.sets[sid]
        local entry = {id = sid, name = s[1], count = n, bonuses = {}, slots = setSlots[sid]}
        local top = 0
        for _, b in ipairs(s[3]) do
            local active = n >= b[1]
            entry.bonuses[#entry.bonuses + 1] = {pieces = b[1], text = b[3], active = active, stats = b[4]}
            if active then add(st, b[4]) end
            if b[1] > top then top = b[1] end
        end
        entry.top = top
        r.sets[#r.sets + 1] = entry
    end
    table.sort(r.sets, function(a, b) return a.count > b.count end)
    return r
end

-- The server's own item level of what is worn: base is gear.compute of it. Where the formula
-- gives another whole number, the sets of this character are moved by the difference.
-- After a change of gear the server's answer comes a moment later: till then the old one is
-- not taken for the new gear.
local levelFix, fixRaw, fixValue, staleAt = 0, nil, nil, nil
function gear.matchLevel(base)
    local get = rawget(_G, "GetAverageItemLevel")
    if type(get) ~= "function" or base.missing > 0 or base.ilvlRaw <= 0 then return end
    for _, s in pairs(base.slots) do if not s.ilvl then return end end
    local ok, v = pcall(get)
    v = ok and tonumber(v) or nil
    if not v or v <= 0 then return end
    if fixRaw and v == fixValue and base.ilvlRaw ~= fixRaw then
        staleAt = staleAt or GetTime()
        if GetTime() - staleAt < 3 then return end
    end
    staleAt, fixRaw, fixValue = nil, base.ilvlRaw, v
    local mine = floor(base.ilvlRaw + 1e-6)
    v = floor(v + 1e-6)
    levelFix = (v > mine and v - base.ilvlRaw) or (v < mine and v + .999 - base.ilvlRaw) or 0
end
-- the item level of a set of this character, as the game would show it
function gear.ownLevel(r)
    if r.ilvlRaw > 0 then r.ilvl = max(0, floor(r.ilvlRaw + levelFix + 1e-6)) end
    return r
end

-- {slot = true} for slots that differ between two gear sets
function gear.diff(a, b)
    local out, n = {}, 0
    for _, def in ipairs(A.SLOTS) do
        if not gear.sameSlot(a, b, def.slot) then out[def.slot] = true; n = n + 1 end
    end
    return out, n
end
