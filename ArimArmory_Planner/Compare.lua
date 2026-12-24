local A = ArimArmory
-- Comparison: two sets side by side, stat by stat, with the difference. A side is the
-- plan on screen, the gear worn now, a saved set, a player inspected this session or
-- another character of the account. Another character cannot be computed from here
-- (its base stats and talents are unknown), so every character leaves a snapshot of
-- its own numbers in the account data: a few seconds after its window showed new gear
-- or talents, and on logout. The rows are drawn by the list of Side.lua.
local ui, gear, stats, presets, talents, buffs = A.ui, A.gear, A.stats, A.presets, A.talents, A.buffs
local S = A.state

local abs, format, ipairs, pairs, tostring, tonumber, type = math.abs, string.format, ipairs, pairs, tostring, tonumber, type

local SIDE_W = 296
local MAX_INSPECTED = 6
-- 2: the hit holds the talents (snapshots of version 1 have the rating alone)
-- 3: the hit in three steps (rating, + talents, + buffs)
-- 4: primary stats counted anew (1.7.1); 5: own auras (1.7.3); 6: the two ways of counting
-- (1.7.4: s as the character window shows it, alt = the full mode's values where they differ)
local SNAP_VERSION = 7     -- 7: avoidance rows, Sirus' own diminishing (1.7.5)

local compare = {}
A.compare = compare

local box, pickL, pickR, swap, eye, capA, capB, capD

local function hex(s) return "|cff" .. s end

-- labels that fit the narrow column; the tooltip has the full one
local SHORT = {ilvl = "Ур. предметов", mp5 = "МП5 (вещи)", regenCast = "Восполн. в бою", avoidBlock = "Избег. + блок",
    regenOoc = "Восполн. вне каста", spen = "Проникающая", arp = "Пробив. брони", bv = "Показ. блока",
    spellHitTal = "Метк. + тал.", meleeHitTal = "Метк. + тал.", rangedHitTal = "Метк. + тал.",
    spellHit = "Метк. + тал. + баффы", meleeHit = "Метк. + тал. + баффы", rangedHit = "Метк. + тал. + баффы"}

local function className(token)
    local names = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
    return (names and token and names[token]) or token or "?"
end

---------------------------------------------------------------- numbers of a side
-- The values of the shown rows and the rating behind each percent. Rows that do not
-- apply (mana without a mana bar, parry, block at zero) stay out and show as "-".
local ZERO_OUT = {parry = true, block = true, bv = true, avoidBlock = true}
local function pack(d, usesMana, round)
    local out = {}
    for _, g in ipairs(stats.GROUPS) do
        for _, row in ipairs(g.rows) do
            local k, v = row[1], d[row[1]]
            if type(v) == "number" and not (row.mana and not usesMana) and not (ZERO_OUT[k] and abs(v) < .005) then
                out[k] = round and A.round(v, 2) or v
                if row.rating then
                    local r = d[row.rating] or 0
                    out[row.rating] = round and A.round(r) or r
                end
            end
        end
    end
    return out
end

-- Snapshots are taken without the buffs (they come and go), so whatever is compared
-- with one is computed without them too: the buffs on the character are taken off.
local noBuffs
local function bare(B)
    if not B then return nil end
    noBuffs = noBuffs or buffs.totals({}, nil, false)
    -- without the buffs, but with the set's professions and racial choice
    local sel = noBuffs
    if B.profSel and next(B.profSel) then
        sel = {}
        for k, v in pairs(noBuffs) do sel[k] = v end
        for k, v in pairs(B.profSel) do sel[k] = (sel[k] or 0) + v end
    end
    return {now = B.now, sel = sel, found = B.found, enabled = true, cfg = B.cfg, racial = B.racial, profSel = B.profSel}
end

---------------------------------------------------------------- the snapshots of the characters
-- ArimArmoryDB.chars["Realm-Name"] = {v, name, realm, class, level, t, sig, spec, tree,
--   mana = uses mana or nil, s = {stat key = value, r_crit = rating, ...}}
local function realm() return (GetRealmName and GetRealmName()) or "?" end
local function myKey() return realm() .. "-" .. (UnitName("player") or "?") end
compare.myKey = myKey

-- what the numbers depend on: the worn links, the talents and the level
local function signature()
    local parts = {}
    for slot = 1, 19 do parts[slot] = GetInventoryItemLink("player", slot) or "" end
    local tal = talents.capture()
    parts[20] = tal and talents.encode(tal) or ""
    parts[21] = tostring(UnitLevel("player") or 0)
    local s, h = table.concat(parts, ";"), 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end

-- force: even when nothing changed since the last snapshot. Returns true when taken.
function compare.capture(force)
    if not A.db or not A.cdb or type(A.db.chars) ~= "table" then return false end
    -- procs and combat buffs would stay in the numbers
    if InCombatLockdown() or UnitAffectingCombat("player") then return false end
    -- at PLAYER_LOGOUT (and /reload) the client has already dropped the worn items and the
    -- unit's numbers: no link, UnitHealthMax 0. Such a snapshot would be all zeros.
    if (UnitHealthMax("player") or 0) <= 0 then return false end
    local key, sig = myKey(), signature()
    local old = A.db.chars[key]
    -- a snapshot of an older version is taken again, even when nothing changed
    if old and old.sig == sig and old.v == SNAP_VERSION and not force then return false end
    local base = gear.compute(gear.equipped())
    if base.missing > 0 then return false end
    gear.matchLevel(base)
    gear.ownLevel(base)
    local L = stats.live()
    local tal = talents.capture()
    -- always in the character window's way; the full mode's values go beside them
    local d = stats.derive(base, base, L, bare(buffs.state(nil, {real = true})), {plan = tal, live = tal}, "sheet")
    local alt = {}
    for k, v in pairs(d._alt or {}) do if type(v) == "number" then alt[k] = A.round(v, 2) end end
    A.db.chars[key] = {v = SNAP_VERSION, name = UnitName("player") or "?", realm = realm(), class = A.class(),
        level = UnitLevel("player") or 0, t = time(), sig = sig, spec = tal and talents.summary(tal) or nil,
        tree = tal and (GetTalentTabInfo(stats.mainTree())) or nil, mana = L.usesMana or nil,
        s = pack(d, L.usesMana, true), alt = alt}
    return true
end

function compare.forget(key)
    local c = A.db.chars[key]
    if not c then return end
    -- the snapshot comes back when that character opens the window or logs out
    A.confirm("Забыть снимок «" .. c.name .. "»?", function()
        A.db.chars[key] = nil
        A.refresh()
    end)
end

-- With the window open the data is loaded anyway: a snapshot a few seconds after the
-- last redraw, when something changed. Login takes none: it would load the client
-- tables for a closed window; the logout catches what changed without the window.
local later = A.debounce(5, function() compare.capture() end)
A.views.compareSnap = {paint = function() later() end}
A.on("PLAYER_LOGOUT", function() pcall(compare.capture) end)

A.listen("DB_READY", function()
    if type(A.db.chars) ~= "table" then A.db.chars = {} end
    local chars = A.db.chars
    for k, c in pairs(chars) do
        if type(c) ~= "table" or type(c.s) ~= "table" or type(c.name) ~= "string" then
            chars[k] = nil
        else
            -- the rows do arithmetic and date() on these: a damaged field must not break the tab
            for sk, v in pairs(c.s) do if type(v) ~= "number" then c.s[sk] = nil end end
            c.t = tonumber(c.t) or 0
            if type(c.class) ~= "string" then c.class = nil end
            if type(c.spec) ~= "string" then c.spec = nil end
            if type(c.tree) ~= "string" then c.tree = nil end
            -- version 1 kept the hit rating alone: next to the talent hit counted now it would show a false difference
            if (tonumber(c.v) or 1) < 2 then c.s.meleeHit, c.s.rangedHit, c.s.spellHit = nil, nil, nil end
            -- taken at a logout by an older version: every number 0
            if c.s.health and c.s.health <= 0 then chars[k] = nil end
        end
    end
end)

---------------------------------------------------------------- players inspected this session
local inspected = {}
-- A.loadUnit hands over what it read; the plan made from it may be edited, so a copy stays here
function compare.remember(unit, g, snap, unread)
    local name = UnitName(unit)
    if not name or not g then return end
    local _, class = UnitClass(unit)
    for i = #inspected, 1, -1 do if inspected[i].name == name then table.remove(inspected, i) end end
    table.insert(inspected, 1, {name = name, class = class, gear = gear.copy(g), talents = talents.copy(snap),
        guid = UnitGUID(unit), unread = A.copyUnread(unread),
        sameClass = class == A.class() and snap ~= nil})
    inspected[MAX_INSPECTED + 1] = nil
end

local function inspectedByName(name)
    for _, i in ipairs(inspected) do if i.name == name then return i end end
end

-- Reopen a copy of the same six session snapshots used by the Compare tab.
-- Do not create a saved preset or initiate a new inspection.
function compare.appendRecent(opts, active)
    local added = false
    for _, entry in ipairs(inspected) do
        -- The unedited current inspection already has its own row.
        if not (active and active.foreign and not active.presetId and not active.edited
            and active.guid and active.guid == entry.guid) then
            if not added then
                opts[#opts + 1] = {header = true, label = "Недавние персонажи"}
                added = true
            end
            opts[#opts + 1] = {key = "insp:" .. entry.name, label = entry.name .. " (не сохранён)"}
        end
    end
end
function compare.recentPlan(name)
    local e = inspectedByName(name)
    if not e then return end
    return {name = e.name, guid = e.guid, class = e.class, gear = gear.copy(e.gear),
        talents = talents.copy(e.talents), sameClass = e.sameClass, unread = A.copyUnread(e.unread),
        foreign = true, source = "draft", dirty = true}
end

---------------------------------------------------------------- sources
local function others()
    local mine, here = myKey(), realm()
    local list = {}
    for key, c in pairs(A.db.chars) do
        if key ~= mine then list[#list + 1] = {key = key, c = c} end
    end
    table.sort(list, function(x, y)
        local hx, hy = x.c.realm == here, y.c.realm == here
        if hx ~= hy then return hx end
        return x.c.name < y.c.name
    end)
    return list, here
end

local function state()
    local c = A.cdb.cmpTab
    if type(c) ~= "table" then
        -- the first visit: the plan against another character or a saved set, if any
        local chars, set = others(), presets.list()[1]
        c = {l = "plan", r = (chars[1] and ("char:" .. chars[1].key)) or (set and ("set:" .. set.id)) or "equipped"}
        A.cdb.cmpTab = c
    end
    return c
end

local function options()
    local opts = {{key = "plan", label = "На экране: " .. (S.plan and S.plan.name or "")},
        {key = "equipped", label = "Надето сейчас"}}
    local sets = presets.list()
    if #sets > 0 then
        opts[#opts + 1] = {header = true, label = "Мои наборы"}
        for _, s in ipairs(sets) do opts[#opts + 1] = {key = "set:" .. s.id, label = s.name} end
    end
    local list, here = others()
    if #list > 0 then
        opts[#opts + 1] = {header = true, label = "Другие персонажи"}
        for _, x in ipairs(list) do
            local c = x.c
            opts[#opts + 1] = {key = "char:" .. x.key, label = c.name .. " - " .. className(c.class) .. " " .. tostring(c.level or "") ..
                (c.realm ~= here and (" (" .. tostring(c.realm) .. ")") or "")}
        end
    end
    if #inspected > 0 then
        opts[#opts + 1] = {header = true, label = "Осмотренные"}
        for _, i in ipairs(inspected) do opts[#opts + 1] = {key = "insp:" .. i.name, label = i.name .. " - " .. className(i.class)} end
    end
    return opts
end

-- a side: {key, kind, name, short (column caption), class (someone else's), gear, res,
--   tal (talents to compute with), treeOk (tal fits this character's trees), foreign, snap}
local function resolve(key)
    local p = S.plan
    if key == "plan" then
        -- the plan's talents count when they are its own on this character's trees (as in UI.lua recompute)
        local own = talents.counted(p)
        local worn = p.source == "equipped" and not p.dirty
        return {key = key, kind = "plan", name = p.name, short = worn and "Надето" or (p.name:gsub(" %(осмотр%)$", "")), gear = p.gear, res = S.res,
            tal = own or S.liveTalents, treeOk = own ~= nil, foreign = p.foreign}
    elseif key == "equipped" then
        return {key = key, kind = "equipped", name = "Надето сейчас", short = "Надето", gear = S.equipped, res = S.base,
            tal = S.liveTalents, treeOk = true}
    end
    local kind, id = tostring(key or ""):match("^(%a+):(.+)$")
    if kind == "set" then
        local s = presets.get(tonumber(id))
        if s then
            -- a set taken from a player of another class: his talents are not this character's
            local own = talents.counted(s)
            return {key = key, kind = "set", name = s.name, short = s.name, gear = s.gear, tal = own or S.liveTalents,
                treeOk = own ~= nil or not s.foreign, foreign = s.foreign, cfg = s.buffs}
        end
    elseif kind == "char" then
        local c = A.db.chars[id]
        if c and id ~= myKey() then
            return {key = key, kind = "char", name = c.name, short = c.name, class = c.class, snap = c, id = id}
        end
    elseif kind == "insp" then
        local i = inspectedByName(id)
        if i then
            return {key = key, kind = "insp", name = i.name, short = i.name, class = i.class, gear = i.gear,
                tal = i.sameClass and i.talents or S.liveTalents, treeOk = i.sameClass, foreign = true}
        end
    end
end

-- gear sums of the saved sets and the inspected players, kept while nothing is loading
local resCache = setmetatable({}, {__mode = "k"})
-- the buffs, professions and racial choice of a side: its own when it is a set saved with
-- them, else the buffs of the plan on screen on the character as it is (UI.lua recompute)
local realBuffs, realAt
local function buffsOf(src)
    if src.kind == "plan" then return S.buffs end
    if type(src.cfg) == "table" then
        src.B = src.B or buffs.state(src.cfg, {foreign = src.foreign and src.gear})
        return src.B
    end
    if not realBuffs or realAt ~= S.buffs then realBuffs, realAt = buffs.state(nil, {real = true}), S.buffs end
    return realBuffs
end
-- what a set's professions hold back is a part of its sums: they are kept by the professions too
local function profKey(profs)
    if not profs then return "" end
    local off = {}
    for skill, on in pairs(profs) do if not on then off[#off + 1] = skill end end
    table.sort(off)
    return table.concat(off, ",")
end
local function resOf(g, profs, foreign)
    if g == S.plan.gear then return S.res end
    if g == S.equipped then return S.base end
    local key = profKey(profs)
    local r = resCache[g]
    if not r or r.profKey ~= key then
        r = gear.compute(g, profs)
        r.profKey = key
        if r.missing == 0 then resCache[g] = r end
    end
    if not foreign then gear.ownLevel(r) end
    return r
end
A.listen("UNLOAD", function()
    for k in pairs(resCache) do resCache[k] = nil end
    noBuffs = nil
end)

-- {s = packed numbers, missing = items still loading}
local function values(src, bareMode)
    if src.kind == "char" then
        -- a snapshot holds the character window's numbers; the full mode takes its own
        -- where the snapshot has them (older ones do not)
        local s = src.snap.s
        if not stats.sheetMode() and type(src.snap.alt) == "table" then
            local full = {}
            for k, v in pairs(s) do full[k] = v end
            for k, v in pairs(src.snap.alt) do if type(v) == "number" and full[k] ~= nil then full[k] = v end end
            s = full
        end
        return {s = s, missing = 0}
    end
    local d
    if src.kind == "plan" and not bareMode then
        d = S.dPlan
    else
        local B = buffsOf(src)
        src.res = src.res or resOf(src.gear, B.profs, src.foreign)
        d = stats.derive(src.res, S.base, S.live, bareMode and bare(B) or B, {plan = src.tal, live = S.liveTalents})
    end
    return {s = pack(d, S.live.usesMana), missing = src.res.missing}
end

local function specOf(src)
    if src.kind == "char" then return src.snap.spec end
    return src.treeOk and src.tal and talents.summary(src.tal) or nil
end

---------------------------------------------------------------- rows
local function fmt(row, v)
    if row.pct then return format("%.2f%%", v) end
    return A.num(v, row[3])
end
local function fmtDiff(row, d)
    if row.pct then return format("%+.2f%%", d) end
    return A.signed(d, row[3])
end

local function statRow(row, va, vb, L, R)
    local t = A.theme
    local key = row[1]
    -- rows the character window does not have: in the full mode only
    if not stats.rowShown(row) then return nil end
    local a, b = va.s[key], vb.s[key]
    if a == nil and b == nil then return nil end
    local isHidden = A.db.hiddenStats[key]
    if isHidden and not A.opt("showHidden") then return nil end
    local e = {kind = "cmp", key = key, label = SHORT[key] or row[2], hidden = isHidden,
        a = a and fmt(row, a) or "-", b = b and fmt(row, b) or "-",
        aColor = a == nil and t.c.dim or nil, bColor = b == nil and t.c.dim or nil}
    local d = a and b and (a - b)
    local digits = row.pct and 2 or row[3]
    local small = digits == 0 and .5 or (digits == 1 and .05 or .005)
    local differs = d and abs(d) >= small
    -- the rating behind the value, when both sides have it (old snapshots may not)
    local ra, rb = row.rating and va.s[row.rating], row.rating and vb.s[row.rating]
    local dr = ra and rb and (ra - rb)
    -- the higher of the two is green, the difference keeps the sign of left minus right;
    -- rows with a rating show it in rating or in percent, a click switches (Side.lua)
    local text, sign, mixed = A.statDelta(row, d, dr)
    if text then
        e.delta = text
        e.deltaColor = sign > 0 and t.c.good or t.c.warn
    end
    if differs then
        if d > 0 then e.aColor = t.c.good else e.bColor = t.c.good end
    end
    if A.deltaSwitches(row) then
        e.onClick = function(button) if button ~= "RightButton" then A.toggleDelta(row) end end
    end
    e.tip = function(tip)
        tip:SetText(row[2])
        local function line(src, v, s)
            if v == nil then
                tip:AddDoubleLine("«" .. src.name .. "»:", "нет", .82, .86, .89, .6, .6, .6)
                return
            end
            local text = fmt(row, v)
            if row.rating and s[row.rating] then text = text .. "  (рейтинг " .. A.num(s[row.rating]) .. ")" end
            tip:AddDoubleLine("«" .. src.name .. "»:", text, .82, .86, .89, 1, 1, 1)
            if row.cap then
                if v < row.cap then
                    tip:AddLine("   до капа " .. (row.pct and format("%.2f%%", row.cap - v) or A.num(row.cap - v, 1)), 1, .8, .3)
                else
                    tip:AddLine("   кап достигнут", .25, 1, .25)
                end
            end
        end
        line(L, a, va.s)
        line(R, b, vb.s)
        if d then
            local diff = differs and fmtDiff(row, d) or "нет"
            if dr and abs(dr) >= .5 and A.deltaSwitches(row) then diff = diff .. "  (рейтинг " .. A.signed(dr) .. ")" end
            tip:AddDoubleLine("Разница:", diff, .82, .86, .89, 1, 1, 1)
        end
        if mixed then tip:AddLine(A.mixedHint(row), 1, .8, .3, true) end
        if A.deltaSwitches(row) then tip:AddLine(A.deltaHint(row), .6, .6, .6, true) end
        tip:AddLine("Глаз слева - скрыть или вернуть строку.", .6, .6, .6, true)
    end
    -- the item level keeps the colours Sirus gives it (the difference still says who has more)
    if key == "ilvl" then
        if a then e.aColor = A.ilvlHex(a) end
        if b then e.bColor = A.ilvlHex(b) end
    end
    return e
end

local function notesOf(src, v, notes)
    local t = A.theme
    if src.kind == "char" then
        local c = src.snap
        notes[#notes + 1] = {kind = "text", label = hex(A.classHex(c.class)) .. c.name .. "|r " .. tostring(c.level or "") ..
            ", снимок " .. date("%d.%m %H:%M", c.t or 0), right = "забыть", deltaColor = t.c.warn,
            onClick = function() compare.forget(src.id) end,
            tip = function(tip)
                tip:SetText(c.name .. " (" .. tostring(c.realm) .. ")")
                tip:AddLine(className(c.class) .. " " .. tostring(c.level or "") .. ", снимок " .. date("%d.%m.%Y %H:%M", c.t or 0), .82, .86, .89)
                if c.spec then tip:AddLine("Таланты: " .. c.spec .. (c.tree and (" (" .. c.tree .. ")") or ""), .82, .86, .89) end
                tip:AddLine("Снимок обновляется сам, когда этот персонаж открывает окно аддона или выходит из игры.", .82, .86, .89, true)
                tip:AddLine("Щелчок - забыть персонажа.", .6, .6, .6)
            end}
    elseif src.foreign then
        notes[#notes + 1] = {kind = "text", label = "«" .. src.short .. "»: на ваших базовых характеристиках", color = t.c.dim,
            tip = function(tip)
                tip:SetText(src.name)
                tip:AddLine("Вещи этого игрока посчитаны на вашем персонаже: раса, уровень и базовые характеристики" ..
                    (src.treeOk and "" or ", а также таланты") .. " - ваши.", .82, .86, .89, true)
            end}
    end
    if v.missing > 0 then
        notes[#notes + 1] = {kind = "text", label = "«" .. src.short .. "»: загрузка предметов с сервера: " .. v.missing, color = t.c.dim}
    end
end

-- Draws the controls over the list and returns the rows for it.
function compare.paint()
    local t = A.theme
    local st = state()
    local L = resolve(st.l) or resolve("plan")
    local R = resolve(st.r) or resolve("equipped")
    pickL:Set(L.key); pickL:SetLabel(L.name); pickL.labelled = nil; pickL.tipTitle = L.name
    pickR:Set(R.key); pickR:SetLabel(R.name); pickR.labelled = nil; pickR.tipTitle = R.name
    capA:SetText(L.short); capA:SetTextColor(A.rgb(L.class and A.classHex(L.class) or t.c.accent))
    capB:SetText(R.short); capB:SetTextColor(A.rgb(R.class and A.classHex(R.class) or t.c.accent))
    capD:SetTextColor(A.rgb(t.c.dim))
    local hiddenN = A.hiddenCount()
    eye:SetIcon(A.opt("showHidden") and "eye" or "eyeoff")
    eye.hex = hiddenN > 0 and t.c.accent or t.c.btnOff
    eye:refresh()
    eye.tipTitle = A.opt("showHidden") and "Спрятать отмеченные" or ("Показать скрытые (" .. hiddenN .. ")")

    local out = {}
    local worn = S.plan.source == "equipped" and not S.plan.dirty
    local same = L.key == R.key or (worn and ((L.kind == "plan" and R.kind == "equipped") or (L.kind == "equipped" and R.kind == "plan")))
    if same then
        out[#out + 1] = {kind = "text", label = "Слева и справа одно и то же: выберите, с чем сравнить.", color = t.c.warn}
    end
    local bareMode = L.kind == "char" or R.kind == "char"
    local va, vb = values(L, bareMode), values(R, bareMode)
    local hiddenGroups, showHidden = A.hiddenGroups(), A.opt("showHidden")
    for _, g in ipairs(stats.orderedGroups()) do
        local rows = {}
        -- a group hidden with the eye of its header: left out, or dim with "show hidden"
        local groupHidden = hiddenGroups[g.key] and true or nil
        local open = not groupHidden or showHidden
        for _, row in ipairs(open and g.rows or {}) do
            local e = statRow(row, va, vb, L, R)
            if e then e.muted = groupHidden; rows[#rows + 1] = e end
        end
        if g.key == "info" and open then
            local sa, sb = specOf(L), specOf(R)
            if sa or sb then
                rows[#rows + 1] = {kind = "cmp", label = "Таланты", a = sa or "-", b = sb or "-", muted = groupHidden,
                    aColor = not sa and t.c.dim or nil, bColor = not sb and t.c.dim or nil}
            end
        end
        if #rows > 0 then
            out[#out + 1] = A.groupHeader(g, groupHidden)
            for _, e in ipairs(rows) do out[#out + 1] = e end
        end
    end
    -- what differs in the gear: the old "Отличия" tab, now for any two sets with gear
    if L.gear and R.gear and not same then
        out[#out + 1] = {kind = "header", label = "Отличия «" .. L.short .. "» от «" .. R.short .. "»"}
        local both = L.treeOk and R.treeOk
        for _, e in ipairs(A.diffEntries(L.gear, R.gear, R.name, both and L.tal or nil, both and R.tal or nil)) do
            out[#out + 1] = e
        end
    end
    local notes = {}
    if bareMode then
        notes[#notes + 1] = {kind = "text", label = "Значения без баффов, как в снимках персонажей", color = t.c.dim,
            tip = function(tip)
                tip:SetText("Без баффов")
                tip:AddLine("Снимки других персонажей сделаны без баффов: баффы приходят и уходят. Поэтому и вторая сторона посчитана без них, " ..
                    "даже если на вкладке «Статы» баффы учитываются.", .82, .86, .89, true)
            end}
    end
    notesOf(L, va, notes)
    if R.key ~= L.key then notesOf(R, vb, notes) end
    if #notes > 0 then
        out[#out + 1] = {kind = "header", label = "Примечания"}
        for _, e in ipairs(notes) do out[#out + 1] = e end
    end
    return out
end

---------------------------------------------------------------- controls
local function pick(sideKey, key)
    state()[sideKey] = key
    A.selectSide("compare")
end

-- Side.lua hands over its panel; the controls are made on the first visit of the tab
local host
function compare.build(panel) host = panel end

local function make()
    local C = A.CMP_COLS
    local shift = C.shift or 0      -- the row of the counting switch above (Side.lua)
    box = CreateFrame("Frame", nil, host)
    box:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -(28 + shift))
    box:SetWidth(SIDE_W); box:SetHeight(C.top - 28 - shift)
    pickL = ui.listPicker(box, 122, options, function(key) pick("l", key) end, {search = "Поиск", rows = 14, listWidth = 220})
    pickL:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -2)
    ui.tip(pickL, "Левая сторона", "Что сравнивать: набор на экране, надетое, сохраненный набор, другой персонаж или осмотренный игрок.")
    swap = ui.iconButton(box, "sync", 18, function()
        local st = state()
        st.l, st.r = st.r, st.l
        A.selectSide("compare")
    end)
    swap:SetPoint("LEFT", pickL, "RIGHT", 3, 0)
    ui.tip(swap, "Поменять местами", "Левая и правая стороны меняются местами.")
    pickR = ui.listPicker(box, 122, options, function(key) pick("r", key) end, {search = "Поиск", rows = 14, listWidth = 200})
    pickR:SetPoint("LEFT", swap, "RIGHT", 3, 0)
    ui.tip(pickR, "Правая сторона", "С чем сравнивать. Разница - левая сторона минус правая; у кого больше, тот зеленый.")
    eye = ui.iconButton(box, "eyeoff", 18, function()
        A.setOpt("showHidden", not A.opt("showHidden"))
        A.refresh()
    end)
    eye:SetPoint("LEFT", pickR, "RIGHT", 6, 0)
    ui.tip(eye, "Показать скрытые", "Строки и блоки, скрытые глазом, видны или нет.")
    -- captions over the columns of the list (its rows stop 8 px short of the right edge)
    local function caption(width, right)
        local c = ui.line(box, "small", width)
        c:SetJustifyH("RIGHT")
        c:SetPoint("TOPRIGHT", box, "TOPRIGHT", -(8 + right), -26)
        return c
    end
    capD = caption(C.d, 0)
    capD:SetText("Разница")
    capB = caption(C.b, C.d + C.gap)
    capA = caption(C.a, C.d + C.b + 2 * C.gap)
end

function compare.show(on)
    if on and not box then make() end
    if box then ui.show(box, on) end
end
