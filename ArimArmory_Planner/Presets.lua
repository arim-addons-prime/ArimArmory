local A = ArimArmory
-- Presets: the character's saved sets, a text form to share them, and putting a set
-- on from the bags.
-- buffs: the set's own buffs, professions and racial choice (Buffs.lua, buffs.cfg)
-- A preset: {id, name, gear = {[slot] = entry}, talents = snapshot or nil, note, t = time}; a set taken
-- from another player also keeps foreign = true, sameClass (its talents fit this character) and class
local items, gear, talents = A.items, A.gear, A.talents
local presets = {}
A.presets = presets

local ipairs, pairs, tonumber, tostring, type, format = ipairs, pairs, tonumber, tostring, type, string.format

function presets.list() return A.cdb and A.cdb.sets or {} end

function presets.get(id)
    for _, s in ipairs(presets.list()) do if s.id == id then return s end end
end

function presets.byName(name)
    local low = A.lower(name or "")
    for _, s in ipairs(presets.list()) do if A.lower(s.name) == low then return s end end
end

local function cleanName(name)
    name = tostring(name or ""):gsub("[|;\r\n]", " "):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    if name == "" then name = "Набор" end
    -- 48 bytes, without half a letter at the end
    name = name:sub(1, 48)
    local lead = name:find("[\192-\255][\128-\191]*$")
    if lead and #name - lead + 1 < (name:byte(lead) >= 240 and 4 or name:byte(lead) >= 224 and 3 or 2) then
        name = name:sub(1, lead - 1)
    end
    return name
end
presets.cleanName = cleanName

function presets.uniqueName(base)
    base = cleanName(base)
    if not presets.byName(base) then return base end
    for i = 2, 99 do
        local n = base .. " " .. i
        if not presets.byName(n) then return n end
    end
    return base
end

-- plan: {name, gear, talents}; returns the preset
function presets.create(plan, name)
    local cdb = A.cdb
    cdb.seq = cdb.seq + 1
    local s = {id = cdb.seq, name = presets.uniqueName(name or plan.name), gear = gear.copy(plan.gear),
        talents = talents.copy(plan.talents), t = time(), foreign = plan.foreign, sameClass = plan.sameClass, class = plan.class,
        guid = plan.foreign and plan.guid or nil,
        -- slots of an inspected player the game never showed (UI.lua, plan.unread)
        unread = plan.foreign and A.copyUnread and A.copyUnread(plan.unread) or nil,
        -- the choice the plan is shown with: its own, or (a draft, the worn gear) the character's
        buffs = A.buffs.copyCfg(plan.buffs or A.buffs.charCfg())}
    table.insert(cdb.sets, s)
    A.fire("PRESETS_CHANGED")
    return s
end

function presets.update(id, plan)
    local s = presets.get(id)
    if not s then return end
    s.gear = gear.copy(plan.gear)
    s.talents = talents.copy(plan.talents)
    if plan.buffs then s.buffs = A.buffs.copyCfg(plan.buffs) end
    s.foreign, s.sameClass, s.class = plan.foreign, plan.sameClass, plan.class
    s.guid = plan.foreign and plan.guid or nil
    s.unread = plan.foreign and A.copyUnread and A.copyUnread(plan.unread) or nil
    s.t = time()
    A.fire("PRESETS_CHANGED")
    return s
end

function presets.rename(id, name)
    local s = presets.get(id)
    if not s then return end
    name = cleanName(name)
    local other = presets.byName(name)
    if other and other.id ~= id then name = presets.uniqueName(name) end
    s.name = name
    A.fire("PRESETS_CHANGED")
    return s
end

function presets.delete(id)
    local list = presets.list()
    for i, s in ipairs(list) do
        if s.id == id then
            table.remove(list, i)
            A.fire("PRESETS_CHANGED")
            return true
        end
    end
end

function presets.duplicate(id)
    local s = presets.get(id)
    if not s then return end
    return presets.create({name = s.name, gear = s.gear, talents = s.talents, foreign = s.foreign, sameClass = s.sameClass,
        class = s.class, guid = s.guid, buffs = s.buffs, unread = s.unread}, s.name .. " (копия)")
end

---------------------------------------------------------------- text form
-- AA2;name;class;slot:id:ench:g1:g2:g3:g4:suffix:unique:extra:i1:i2:i3:i4,...;glyph1:...:glyph6;talents
-- i1-i4: the gem items in the sockets (a link holds only their enchants); zeros at the end
-- of a slot are left out. AA1 (older versions) has neither gem items nor glyphs.
-- Plain ASCII apart from the name, so it survives chat and forums.
local function noTrailingZeros(s)
    while s:sub(-2) == ":0" do s = s:sub(1, -3) end
    return s
end
function presets.export(plan)
    local parts = {}
    for _, def in ipairs(A.SLOTS) do
        local e = plan.gear[def.slot]
        if e then
            local g, gi = e.gems or {}, e.gemItems or {}
            parts[#parts + 1] = noTrailingZeros(format("%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d", def.slot, e.id,
                e.ench or 0, g[1] or 0, g[2] or 0, g[3] or 0, g[4] or 0, e.suffix or 0, e.unique or 0, e.extra and 1 or 0,
                tonumber(gi[1]) or 0, tonumber(gi[2]) or 0, tonumber(gi[3]) or 0, tonumber(gi[4]) or 0))
        end
    end
    -- the class the talents are of: another class's talents land only on that class
    local class = plan.talents and (talents.classOf(plan.talents) or A.class()) or plan.class or A.class()
    local gl = plan.talents and plan.talents.glyphs or {}
    local glyphs = {}
    for i = 1, 6 do glyphs[i] = tonumber(gl[i]) or 0 end
    return format("AA2;%s;%s;%s;%s;%s", cleanName(plan.name), class, table.concat(parts, ","),
        noTrailingZeros(table.concat(glyphs, ":")), plan.talents and talents.encode(plan.talents) or "")
end

-- returns plan or nil, error text
function presets.import(text)
    text = tostring(text or ""):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    local ver, name, class, gearText, talentText = text:match("^(AA%d);([^;]*);([^;]*);([^;]*);?(.*)$")
    if ver and ver ~= "AA1" and ver ~= "AA2" then return nil, "Строка из более новой версии Arim Armory: обновите аддон." end
    if not ver then return nil, "Это не строка набора Arim Armory." end
    -- AA2: the glyphs before the talents
    local glyphText = ""
    if ver == "AA2" then glyphText, talentText = talentText:match("^([^;]*);?(.*)$") end
    local g = {}
    for chunk in (gearText .. ","):gmatch("([^,]*),") do
        local v = {}
        for n in chunk:gmatch("(%-?%d+)") do v[#v + 1] = tonumber(n) end
        local slot = v[1]
        if slot and A.slotDef[slot] and (v[2] or 0) > 0 then
            local gi = {}
            for i = 1, 4 do gi[i] = (v[10 + i] or 0) > 0 and v[10 + i] or nil end
            g[slot] = {id = v[2], ench = v[3] or 0, gems = {v[4] or 0, v[5] or 0, v[6] or 0, v[7] or 0},
                suffix = v[8] or 0, unique = v[9] or 0, lvl = 0, extra = (v[10] == 1) or nil, gemItems = next(gi) and gi or nil}
        end
    end
    local plan = {name = cleanName(name), gear = g}
    if class == A.class() and talentText and talentText ~= "" then
        plan.talents = talents.decode(talentText)
        local i = 0
        for n in (plan.talents and glyphText or ""):gmatch("(%d+)") do
            i = i + 1
            if i <= 6 then plan.talents.glyphs[i] = tonumber(n) end
        end
    end
    local warn
    if class ~= A.class() then warn = "Набор другого класса: таланты не перенесены." end
    return plan, nil, warn
end

---------------------------------------------------------------- putting a set on
local function bagItems()
    local list = {}
    for bag = 0, 4 do
        for slot = 1, GetContainerNumSlots(bag) do
            local link = GetContainerItemLink(bag, slot)
            local e = items.parse(link)
            if e then list[#list + 1] = {bag = bag, slot = slot, entry = e} end
        end
    end
    return list
end
presets.bagItems = bagItems

-- where the planned entry sits now: "bag", bag, slot / "worn", slot / nil
function presets.locate(want, exceptSlot)
    local best
    for _, b in ipairs(bagItems()) do
        if b.entry.id == want.id then
            if items.same(b.entry, want) then return "bag", b.bag, b.slot end
            best = best or b
        end
    end
    for _, def in ipairs(A.SLOTS) do
        if def.slot ~= exceptSlot then
            local e = items.parse(GetInventoryItemLink("player", def.slot))
            if e and e.id == want.id then return "worn", def.slot end
        end
    end
    if best then return "bag", best.bag, best.slot end
end

-- Putting a set on. The plan is taken as it is at the click (a copy: edits made while the
-- items go on change nothing). For each of its slots, in turn and on the bags and the
-- character as they are at that moment:
--   the very item (enchant and gems too) is on already - nothing to do;
--   such a copy lies in the bags - it goes on;
--   the same item is on with another enchant or other gems and there is no such copy - it
--     stays, and the report says so (the addon sets no gems and applies no enchants);
--   another copy of the item lies in the bags - it goes on, the report says it differs;
--   the item is worn in another slot the plan does not want it in - it is moved;
--   else it is missing (also the second ring when both slots want it and there is one).
-- A step counts once the slot really holds the item (read again after the game answers).
-- Slots the plan leaves empty are not touched.
local running
local STEP, TRIES = 0.4, 4
function presets.equip(g, label)
    if running then return end
    if InCombatLockdown() or UnitAffectingCombat("player") then
        A.print("В бою вещи не меняются.")
        return
    end
    local plan = A.gear.copy(g)
    local queue = {}
    for _, def in ipairs(A.SLOTS) do if plan[def.slot] then queue[#queue + 1] = def.slot end end
    local function worn(slot) return items.parse(GetInventoryItemLink("player", slot)) end
    local function nameOf(slot)
        local e = plan[slot]
        return A.slotDef[slot].name .. ": " .. (items.name(e.id) or ("#" .. e.id))
    end
    local done, already, differ, missing, failed = 0, 0, {}, {}, {}
    local function report(stopped)
        running = nil
        local parts = {}
        if stopped then parts[#parts + 1] = "Начался бой: смена вещей прервана." end
        if done > 0 or #differ + #missing + #failed > 0 or stopped then
            parts[#parts + 1] = format("Надето: %d%s.", done, already > 0 and (", уже было: " .. already) or "")
        else
            parts[#parts + 1] = "Всё из набора уже надето."
        end
        if #differ > 0 then
            parts[#parts + 1] = "С другими чарами или камнями (аддон их не ставит): " .. table.concat(differ, "; ") .. "."
        end
        if #missing > 0 then parts[#parts + 1] = "Нет в сумках: " .. table.concat(missing, "; ") .. "." end
        if #failed > 0 then parts[#parts + 1] = "Не наделось: " .. table.concat(failed, "; ") .. "." end
        A.print((label and ("«" .. label .. "»: ") or "") .. table.concat(parts, " "))
        A.fire("EQUIP_DONE")
    end
    running = true
    local step
    -- the game has answered (or not): does the slot hold the item now
    local function verify(slot, tries)
        local have = worn(slot)
        if have and have.id == plan[slot].id then
            done = done + 1
            A.after(0.05, step)
        elseif tries >= TRIES then
            failed[#failed + 1] = nameOf(slot)
            A.after(0.05, step)
        else
            A.after(STEP, function() verify(slot, tries + 1) end)
        end
    end
    step = function()
        local slot = table.remove(queue, 1)
        if not slot then report() return end
        if InCombatLockdown() then report(true) return end
        local want = plan[slot]
        local have = worn(slot)
        if have and items.same(have, want) then
            already = already + 1
            return step()
        end
        -- the bags as they are now: the very copy first, then any copy of the item
        local exact, other
        for _, x in ipairs(bagItems()) do
            if x.entry.id == want.id then
                if items.same(x.entry, want) then exact = exact or x else other = other or x end
            end
        end
        local from = exact
        if not from and have and have.id == want.id then
            -- the item is on, only its enchant or gems differ, and no better copy is at hand
            already = already + 1
            differ[#differ + 1] = nameOf(slot)
            return step()
        end
        from = from or other
        ClearCursor()
        if from then
            if not exact then differ[#differ + 1] = nameOf(slot) end
            PickupContainerItem(from.bag, from.slot)
            EquipCursorItem(slot)
        else
            -- worn in another slot: moved only when the plan does not want it there as well
            local src
            for _, def in ipairs(A.SLOTS) do
                local e = def.slot ~= slot and worn(def.slot)
                if e and e.id == want.id and not (plan[def.slot] and plan[def.slot].id == want.id) then src = def.slot break end
            end
            if not src then
                missing[#missing + 1] = nameOf(slot)
                return step()
            end
            PickupInventoryItem(src)
            EquipCursorItem(slot)
        end
        ClearCursor()
        A.after(STEP, function() verify(slot, 1) end)
    end
    step()
end
function presets.equipByName(name)
    local s = presets.byName(name)
    if not s then A.print("Нет набора «" .. tostring(name) .. "».") return end
    presets.equip(s.gear, s.name)
end
