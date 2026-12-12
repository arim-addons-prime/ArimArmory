local A = ArimArmory
-- The main window: header (set picker, save, the set's icons, menu), the paper doll with
-- every slot, the 3D model, the notes, and the page/side switches. The right panel and the
-- buffs page, the pickers, the talent page and the extras (settings, minimap) live in
-- their own files.
local ui, items, gear, stats, presets, talents = A.ui, A.items, A.gear, A.stats, A.presets, A.talents
local D = A.data

local floor, max, min, format, ipairs, pairs, tonumber, type = math.floor, math.max, math.min, string.format, ipairs, pairs, tonumber, type

local SIDE_W = 296
local ICON, GEM, GAP = 38, 15, 6
local TEXT_W, SHORT_W = 192, 120   -- slot texts at the style's own font size: full, short
local MODEL_W = 196     -- the 3D model between the two columns
-- The model frame is at most this many times as wide as it is tall. The client draws the body
-- bigger the wider the frame is, so a wide frame cuts off the head and the feet. The page of
-- the short texts (536 x 366, 1.46) shows the whole body; a little less keeps a margin above
-- and below. The drawing depends only on this ratio, so any text mode and size look the same.
local MODEL_ASPECT = 1.3
local TALENT_W = 486    -- the talent page: three trees side by side
local BUFFS_W = 300     -- the buffs page: its three buttons in a row
local NOTE_H = 19       -- a line of notes under the weapons
-- the header row: the title, the set picker (as wide as the window lets it be), the set's
-- buttons (save, new, sync, equip, menu), the level when folded, the window icons
-- (the title is followed by "by Кдр", as in Arim Loot: the set picker starts after it)
local PICK_X, PICK_W, PICK_MIN, PICK_MIN_FOLDED = 146, 200, 126, 100
local SAVE_W, HEAD_ICON = 88, 22
local SET_W = 8 + SAVE_W + 5 * (4 + HEAD_ICON)
-- the folded bar has no delete button: one icon less
local SET_W_FOLDED = SET_W - (4 + HEAD_ICON)
local ICONS_W = 8 + 3 * 20 + 2 * 6 + 10      -- a gap, then fold, settings and close at the edge
local MINI_W = 84                            -- "ilvl 264.5" on the folded bar
local MIN_W = PICK_X + PICK_MIN + SET_W + ICONS_W
local FOLDED_W = PICK_X + PICK_MIN_FOLDED + SET_W_FOLDED + ICONS_W + MINI_W
-- the page tabs (gear, talents, buffs) share the page's width
local TAB_W, TAB_MIN, TAB_GAP = 96, 76, 4
local SOCKET_TEX = {red = "Red", yellow = "Yellow", blue = "Blue", meta = "Meta", prismatic = "Prismatic"}

-- the paper doll: the left and right columns, the weapons in a row under them
local COLUMNS = {L = {}, R = {}, B = {}}
for _, def in ipairs(A.SLOTS) do local c = COLUMNS[def.side] or COLUMNS.R; c[#c + 1] = def.slot end
local ROWS = max(#COLUMNS.L, #COLUMNS.R)

-- the slot rows follow the options: which texts show, their font sizes, the gem size
local function textMode(key)
    local v = A.opt(key)
    return (v == "short" or v == "off") and v or "full"
end
local function sizeOpt(key, lo, hi)
    local v = tonumber(A.opt(key))
    return v and max(lo, min(hi, floor(v + .5))) or nil
end
local function lineH(size) return max(14, size + 2) end

-- Every size of the gear page. Two layouts: with the model in the middle, or compact
-- (two columns, no model); the weapons in a row under both. Texts switched off or
-- shortened make the columns, and so the window, narrower; bigger fonts and gems wider
-- and taller, each only as much as it needs.
local function geometry(t)
    t = t or A.theme or A.styles[1]
    local base = t.fonts.small[2] or 10
    local g = {compact = A.opt("compact") and true or false, names = textMode("itemNames"), enchs = textMode("enchNames")}
    g.itemSize = sizeOpt("itemFont", 8, 16) or base
    g.enchSize = sizeOpt("enchFont", 8, 16) or base
    g.gem = sizeOpt("gemSize", 10, 24) or GEM
    g.step = g.gem + 2
    local function textW(mode, size)
        if mode == "off" then return 0 end
        return floor((mode == "short" and SHORT_W or TEXT_W) * size / base + .5)
    end
    g.nameH = g.names ~= "off" and lineH(g.itemSize) or 0
    g.enchH = g.enchs ~= "off" and lineH(g.enchSize) or 0
    g.rowH = max(ICON + 8, 3 + g.nameH + g.enchH + g.gem)
    -- a column holds its texts and four gems with the bonus sign
    g.colW = ICON + 6 + max(textW(g.names, g.itemSize), textW(g.enchs, g.enchSize), 4 * g.step + 16)
    g.nameShortW, g.enchShortW = textW("short", g.itemSize), textW("short", g.enchSize)
    local nW = #COLUMNS.B
    local cols = g.compact and (2 * g.colW + 14) or (2 * g.colW + 2 * GAP + MODEL_W)
    -- the page tabs and the header want their room too
    local least = max(3 * TAB_MIN + 2 * TAB_GAP, MIN_W - SIDE_W - 34)
    local function rowW(cell) return max(cols, least, nW * cell + (nW - 1) * GAP) end
    -- a weapon holds at least three gems with the bonus sign: beside its icon, or under the
    -- icon (and its texts) when that keeps the row from being much wider than the columns
    g.bare = g.nameH == 0 and g.enchH == 0
    local weaponMin = ICON + 6 + 3 * g.step + 16
    local stackMin = max(g.bare and ICON or (ICON + 6 + 40), 3 * g.step + 16)
    g.stack = rowW(weaponMin) - rowW(stackMin) >= 24
    if g.stack then weaponMin = stackMin end
    g.left = rowW(weaponMin)
    if A.state.page == "talents" then g.left = max(g.left, TALENT_W)
    elseif A.state.page == "buffs" then g.left = max(g.left, BUFFS_W) end
    g.width = g.left + SIDE_W + 34
    g.weaponW = max(weaponMin, min(g.colW, floor((g.left - (nW - 1) * GAP) / nW)))
    g.rows = ROWS
    g.weaponY = ROWS * g.rowH + 6
    g.weaponH = g.stack and (3 + max(ICON, g.nameH + g.enchH) + 3 + g.gem + 3) or g.rowH
    g.summaryY = g.weaponY + g.weaponH + 8
    -- a column's texts may run on over the model, never past the middle of the page
    g.textMax = max(g.colW - ICON - 6, floor(g.left / 2) - ICON - 6 - 4)
    return g
end

---------------------------------------------------------------- state
-- plan: the set on screen {name, gear, talents, presetId, source = "equipped" | "preset" | "draft", dirty}
local S = {page = "gear", side = "stats", compare = "equipped"}
A.state = S

local function planFromEquipped()
    return {name = "Надето сейчас", gear = gear.equipped(), talents = talents.capture(), source = "equipped"}
end
A.planFromEquipped = planFromEquipped

function A.setPlan(plan)
    S.plan = plan
    A.savePlan()
    A.refresh()
end

-- the plan on screen survives a reload, edited or not
function A.savePlan()
    if not A.cdb or not S.plan then return end
    local p = S.plan
    A.cdb.current = {name = p.name, gear = gear.copy(p.gear), talents = talents.copy(p.talents),
        presetId = p.presetId, source = p.source, dirty = p.dirty, foreign = p.foreign, sameClass = p.sameClass,
        class = p.class, guid = p.foreign and p.guid or nil,
        -- a saved set's own buffs and professions, edited or not (Buffs.lua)
        buffs = p.presetId and A.buffs.copyCfg(p.buffs) or nil}
end

local function restorePlan()
    -- reading the worn gear also learns which gem versions this realm gives
    local eq = A.cdb and gear.equipped()
    -- once per character: sets saved before illusions were read
    if A.cdb and not A.cdb.illusionsFixed then
        for _, set in ipairs(presets.list()) do gear.fixIllusions(set.gear, eq) end
        if type(A.cdb.current) == "table" then gear.fixIllusions(A.cdb.current.gear, eq) end
        A.cdb.illusionsFixed = true
    end
    -- gems the old picker stored as their first version (cheap: a few sets)
    if A.cdb then
        for _, set in ipairs(presets.list()) do gear.fixGemVersions(set.gear) end
        if type(A.cdb.current) == "table" then gear.fixGemVersions(A.cdb.current.gear) end
    end
    local c = A.cdb and A.cdb.current
    if type(c) == "table" and type(c.gear) == "table" and c.source ~= "equipped" then
        if c.presetId and not presets.get(c.presetId) then c.presetId = nil; c.dirty = true end
        -- another player's set may hold no talents (none were received): this character's do not stand in
        return {name = c.name or "Набор", gear = gear.copy(c.gear),
            talents = talents.copy(c.talents) or (not c.foreign and talents.capture() or nil),
            presetId = c.presetId, source = c.source or "draft", dirty = c.dirty, foreign = c.foreign,
            sameClass = c.foreign and c.sameClass == true or nil, class = c.foreign and c.class or nil,
            guid = c.foreign and c.guid or nil, buffs = c.presetId and A.buffs.copyCfg(c.buffs) or nil}
    end
    return planFromEquipped()
end

-- every edit of the plan goes through here
function A.edit(fn)
    if not S.plan then return end
    if S.plan.source == "equipped" then
        S.plan.source = "draft"
        S.plan.name = "Новый набор"
    end
    fn(S.plan)
    S.plan.dirty = true
    A.savePlan()
    A.refresh()
end

---------------------------------------------------------------- computing
local function recompute()
    local eq = gear.equipped()
    S.equipped = eq
    S.liveTalents = talents.capture()
    local p = S.plan
    if p.source == "equipped" and not p.dirty then
        p.gear = gear.copy(eq)
        p.talents = talents.copy(S.liveTalents)
    end
    -- an item picked while still loading: its gems go into its sockets once it is there
    local refit
    for _, e in pairs(p.gear) do if e.refit and gear.refitGems(e) then refit = true end end
    if refit then A.savePlan() end
    -- the buffs, professions and racial choice of the plan; the compared side has its own
    -- when it is a set saved with them, else the plan's buffs on the character as it is
    S.buffs = A.buffs.state(nil, {foreign = p.foreign and p.gear})
    local base = gear.compute(eq)
    -- the worn gear shown as it is: its sums are the worn ones, unless the set is counted
    -- with other professions or another racial choice than the character's
    local cfg = S.buffs.cfg or {}
    local worn = p.source == "equipped" and not p.dirty and cfg.prof == nil and cfg.racial == nil and cfg.alchemy == nil
    local res = worn and base or gear.compute(p.gear, S.buffs.profs)
    local cmpGear, cmpTalents, cmpName, cmpSet = eq, S.liveTalents, "Надето сейчас", nil
    if S.compare ~= "equipped" then
        local s = presets.get(S.compare)
        if s then
            cmpGear, cmpName, cmpSet = s.gear, s.name, s
            -- a set holding another class's talents is counted with this character's
            cmpTalents = talents.counted(s) or S.liveTalents
        else S.compare = "equipped" end
    end
    if cmpSet and type(cmpSet.buffs) == "table" then
        S.cmpBuffs = A.buffs.state(cmpSet.buffs, {foreign = cmpSet.foreign and cmpSet.gear})
    elseif worn and not cmpSet then
        S.cmpBuffs = S.buffs
    else
        S.cmpBuffs = A.buffs.state(nil, {real = true})
    end
    local cmp = (cmpGear == eq) and base or gear.compute(cmpGear, S.cmpBuffs.profs)
    local live = stats.live()
    S.base, S.res, S.cmpRes, S.cmpGear, S.cmpTalents, S.cmpName = base, res, cmp, cmpGear, cmpTalents, cmpName
    S.live = live
    -- another class's talents (or none received) do not fit this one's trees; talents left
    -- without the points or the talent they need do not work in the game, so they do not count
    local planTalents = talents.counted(p) or S.liveTalents
    S.planTalents = planTalents
    S.dPlan = stats.derive(res, base, live, S.buffs, {plan = planTalents, live = S.liveTalents})
    if cmp == res and cmpTalents == planTalents and S.cmpBuffs == S.buffs then
        S.dCmp = S.dPlan
    else
        S.dCmp = stats.derive(cmp, base, live, S.cmpBuffs, {plan = cmpTalents, live = S.liveTalents})
    end
    S.diff, S.diffCount = gear.diff(p.gear, cmpGear)
end

local views = {}
A.views = views     -- every view: {paint = function()}

local function paintAll()
    if not A.window or not A.window:IsShown() or not S.plan then return end
    recompute()
    for _, v in pairs(views) do if v.paint then v.paint() end end
end
A.refresh = A.debounce(0.05, paintAll)
A.refreshNow = paintAll

A.listen("UNLOAD", function()
    S.base, S.res, S.cmpRes, S.dPlan, S.dCmp, S.buffs, S.equipped, S.live = nil, nil, nil, nil, nil, nil, nil, nil
    S.cmpBuffs = nil
end)

---------------------------------------------------------------- colours
-- item level in the colours Sirus uses for it (ColorUtil's GetItemLevelColor)
local ILVL_STEPS = {{150, "9d9d9d"}, {185, "ffffff"}, {200, "1eff00"}, {277, "0070dd"}, {296, "a335ee"}, {9999, "ff8000"}}
function A.ilvlColor(ilvl)
    ilvl = ilvl or 0
    if type(GetItemLevelColor) == "function" then
        local ok, c = pcall(GetItemLevelColor, ilvl)
        if ok and c and c.GetRGB then return c:GetRGB() end
    end
    for _, s in ipairs(ILVL_STEPS) do
        if ilvl < s[1] then return A.rgb(s[2]) end
    end
    return 1, 1, 1
end
function A.ilvlHex(ilvl)
    local r, g, b = A.ilvlColor(ilvl)
    return format("%02x%02x%02x", floor(r * 255 + .5), floor(g * 255 + .5), floor(b * 255 + .5))
end

---------------------------------------------------------------- slot rows
local function socketTexture(color)
    return "Interface\\ItemSocketingFrame\\UI-EmptySocket-" .. (SOCKET_TEX[color or "prismatic"] or "Prismatic")
end
A.socketTexture = socketTexture

local SOCKET_NAME = {red = "Красное гнездо", yellow = "Желтое гнездо", blue = "Синее гнездо", meta = "Особое гнездо",
    prismatic = "Радужное гнездо"}
A.SOCKET_NAME = SOCKET_NAME
-- a gem's colours in words (the bit mask of the gem data), for the socket bonus tooltip
local GEM_COLOR_NAME = {[1] = "особый", [2] = "красный", [4] = "желтый", [8] = "синий", [6] = "оранжевый",
    [10] = "фиолетовый", [12] = "зеленый", [14] = "радужный"}

-- the item names and the enchant lines have their own font sizes (the options)
local itemFont, enchFont = CreateFont("ArimArmoryFont_item"), CreateFont("ArimArmoryFont_ench")
local function tuneFont(font, size, t)
    -- the face the style ended up with (Styles falls back to the game font), at our size
    local file, _, flags = A.fonts.small:GetFont()
    font:SetFont(file or t.fonts.small[1], size, flags or "")
    if not font:GetFont() then font:SetFont("Fonts\\FRIZQT__.TTF", size, "") end
    font:SetTextColor(A.rgb(t.c.ink))
    font:SetShadowColor(0, 0, 0, t.a.shadow)
    font:SetShadowOffset(1, -1)
end

---------------------------------------------------------------- short names
-- "Диадема вершителя правосудия" -> "Диадема вершит. правос." -> ... -> "Диадема в.п.":
-- the first word stays whole, the others lose their ends (an abbreviation ends on a
-- consonant, as Russian ones do) until the name fits; little words go last.
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"
local SOFT = {}     -- an abbreviation does not end on these
for c in ("аеёиоуыэюяйьъАЕЁИОУЫЭЮЯЙЬЪaeiouyAEIOUY"):gmatch(CHAR) do SOFT[c] = true end
local LITTLE = {}
for w in ("и в во с со к ко у о об от из за на по до для без под над при про of the and"):gmatch("%S+") do LITTLE[w] = true end

local function letters(s)
    local out = {}
    for c in s:gmatch(CHAR) do out[#out + 1] = c end
    return out
end
local function abbr(word, k)
    local ch = letters(word)
    if #ch <= k + 1 then return word end
    local cut = k
    while cut > 2 and SOFT[ch[cut]] do cut = cut - 1 end
    return table.concat(ch, "", 1, cut) .. "."
end

-- fits(text): whether a text fits; without it, 18 letters do
function A.shortName(name, fits)
    name = tostring(name or "")
    fits = fits or function(s) return #letters(s) <= 18 end
    if fits(name) then return name end
    -- "Аркус, большой посох Антонидаса": the own name before the comma says it all
    local own = name:match("^(.-),%s")
    if own and own ~= "" then return A.shortName(own, fits) end
    local words = {}
    for w in name:gmatch("%S+") do words[#words + 1] = w end
    if #words < 2 then return name end
    local function build(k, dropLittle)
        local out = {words[1]}
        for i = 2, #words do
            if not (dropLittle and LITTLE[A.lower(words[i])]) then out[#out + 1] = abbr(words[i], k) end
        end
        return table.concat(out, " ")
    end
    for k = 6, 3, -1 do
        local s = build(k)
        if fits(s) then return s end
    end
    local s = build(3, true)
    if fits(s) then return s end
    local init = {}
    for i = 2, #words do
        local c = not LITTLE[A.lower(words[i])] and words[i]:match("^" .. CHAR)
        if c and c:find("^[%a\192-\244]") then init[#init + 1] = c .. "." end
    end
    s = words[1] .. (init[1] and (" " .. table.concat(init)) or "")
    if fits(s) then return s end
    return words[1]
end

-- measured with the row's own font string; kept until the next layout
local shortCache = {}
local function fitText(fs, text, width, size)
    local key = size .. ":" .. width .. ":" .. text
    local s = shortCache[key]
    if s then return s end
    -- measured without the box: a fixed width must not clip what the string reports
    fs:SetWidth(0)
    s = A.shortName(text, function(x)
        fs:SetText(x)
        local w = fs:GetStringWidth()
        if not w or w <= 0 then w = #letters(x) * size * .55 end
        return w <= width
    end)
    fs:SetWidth(width)
    shortCache[key] = s
    return s
end
A.listen("UNLOAD", function() shortCache = {} end)

-- an enchant in a few signs: "+30 СПД, +20 Крит"; nil for one without stats
local MAIN5 = {"str", "agi", "sta", "int", "spi"}
local function enchShort(info)
    local st = info.enchStats
    if type(st) ~= "table" then return nil end
    local v = st.str
    local all = v ~= nil and v ~= 0
    for _, k in ipairs(MAIN5) do if st[k] ~= v then all = false end end
    if all then
        local rest = {}
        for k, x in pairs(st) do rest[k] = x end
        for _, k in ipairs(MAIN5) do rest[k] = nil end
        local tail = stats.short(rest)
        return A.signed(v) .. " ко всем хар." .. (tail ~= "" and (", " .. tail) or "")
    end
    local s = stats.short(st)
    return s ~= "" and s or nil
end

-- The game puts the worn items beside an item tooltip itself (Shift, or the option to
-- always compare), but only at the moment the item is set. Here the comparison follows
-- Shift while the mouse stays on the item, as in the bags; the item worn in that slot is
-- not compared with itself.
local cmpOwner, cmpSame
local function syncCompare()
    if not cmpOwner or not GameTooltip:IsShown() or GameTooltip:GetOwner() ~= cmpOwner then return end
    local _, link = GameTooltip:GetItem()
    local want = link and not cmpSame and (IsModifiedClick("COMPAREITEMS") or (GetCVarBool and GetCVarBool("alwaysCompareItems")))
    if want and GameTooltip_ShowCompareItem then
        GameTooltip_ShowCompareItem(GameTooltip, 1)
    elseif GameTooltip.shoppingTooltips then
        for _, t in ipairs(GameTooltip.shoppingTooltips) do t:Hide() end
    end
end
-- owner: the frame the item tooltip belongs to; same: it is the item worn there
function A.tipCompare(owner, same)
    cmpOwner, cmpSame = owner, same
    syncCompare()
end
A.onModifier = syncCompare

-- slot: where the item goes, to know the one worn there
local function tipItem(owner, entry, extra, slot)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(items.fullString(entry))
    if not items.loaded(entry.id) then items.request(entry.id) end
    items.addSourceLine(GameTooltip, entry.id)
    if extra then extra() end
    GameTooltip:Show()
    A.tipCompare(owner, slot and S.equipped and items.same(entry, S.equipped[slot]))
end
A.tipItem = tipItem

local slotRows = {}

local function slotMenu(row)
    local def = row.def
    local slot = def.slot
    local e = S.plan.gear[slot]
    local info = S.res and S.res.slots[slot]
    local list = {{label = def.name, header = true}}
    list[#list + 1] = {key = "pick", label = "Выбрать предмет..."}
    if e then
        list[#list + 1] = {key = "ench", label = "Чары..."}
        if info and info.sockets then
            for i, sk in ipairs(info.sockets) do
                list[#list + 1] = {key = "gem" .. i, label = "Камень: " .. (SOCKET_NAME[sk.color or "prismatic"] or "гнездо") .. "..."}
            end
        end
        if def.extra then
            list[#list + 1] = {key = "extra", label = def.buckle and "Пряжка (доп. гнездо)" or "Доп. гнездо (кузнечное дело)",
                checked = e.extra and true or false}
        end
        list[#list + 1] = {key = "nogems", label = "Убрать все камни"}
        list[#list + 1] = {key = "noench", label = "Убрать чары"}
    end
    local eq = S.equipped and S.equipped[slot]
    if eq and not items.same(eq, e) then list[#list + 1] = {key = "worn", label = "Вернуть надетый"} end
    local c = S.cmpGear and S.cmpGear[slot]
    if S.compare ~= "equipped" and c and not items.same(c, e) then
        list[#list + 1] = {key = "cmp", label = "Взять из «" .. (S.cmpName or "сравнения") .. "»"}
    end
    if e then
        list[#list + 1] = {key = "clear", label = "Снять предмет"}
        list[#list + 1] = {key = "wish", label = "В списке желаний", checked = A.wish.of(e.id) ~= nil,
            tip = "Звездочка у вещи: она идет первой в выборе предмета, Arim Loot сообщит, когда она выпадет."}
        list[#list + 1] = {key = "chat", label = "Ссылка в чат"}
        list[#list + 1] = {key = "dress", label = "Примерить"}
    end
    ui.menu(row.icon, list, function(key)
        if key == "pick" then A.openPicker("item", slot)
        elseif key == "ench" then A.openPicker("ench", slot)
        elseif key:find("^gem") then A.openPicker("gem", slot, tonumber(key:sub(4)))
        elseif key == "extra" then A.edit(function(p) p.gear[slot].extra = (not p.gear[slot].extra) or nil end)
        elseif key == "nogems" then A.edit(function(p) p.gear[slot].gems = {0, 0, 0, 0}; p.gear[slot].gemItems = nil end)
        elseif key == "noench" then A.edit(function(p) p.gear[slot].ench = 0 end)
        elseif key == "worn" then A.edit(function(p) gear.put(p.gear, slot, items.copy(eq)) end)
        elseif key == "cmp" then A.edit(function(p) gear.put(p.gear, slot, items.copy(c)) end)
        elseif key == "clear" then A.edit(function(p) p.gear[slot] = nil end)
        elseif key == "wish" then
            A.wish.toggle(e.id)
            if A.fillPicker then A.fillPicker(true) end
        elseif key == "chat" then
            local link = items.chatLink(e)
            if link then A.linkToChat(link) end
        elseif key == "dress" then
            local _, link = GetItemInfo(e.id)
            if link then DressUpItemLink(link) end
        end
    end, 230)
end

-- an item put into a slot from the cursor, a chat link or a bag
function A.putItem(slot, entry)
    local def = A.slotDef[slot]
    if not def or not entry then return false end
    local _, _, _, _, _, inv = items.info(entry.id)
    if inv and not def.accept[inv] then
        A.print("Этот предмет не надевается в слот «" .. def.name .. "».")
        return false
    end
    if not def.extra then
        entry.extra = nil
    elseif entry.extra == nil then
        -- a real link holds the gem of an added socket (buckle, blacksmith) past the item's own
        local sock = items.sockets(entry)
        if sock and gear.lastGem(entry) > #sock.colors then entry.extra = true end
    end
    A.edit(function(p) gear.put(p.gear, slot, entry) end)
    return true
end

local function receiveCursor(slot)
    local kind, _, link = GetCursorInfo()
    if kind ~= "item" or not link then return false end
    local e = items.parse(link)
    if e then e.gemItems = gear.gemItemsOf(link) end
    ClearCursor()
    if e then return A.putItem(slot, e) end
end

local function gemTip(self, def, i)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.ghost then
        GameTooltip:SetText(def.buckle and "Нет пряжки" or "Нет доп. гнезда")
        GameTooltip:AddLine("Щелчок - добавить радужное гнездо (вечная поясная пряжка" ..
            (def.buckle and ")." or " или кузнечное дело)."), .82, .86, .89, true)
        GameTooltip:Show()
        return
    end
    local info = S.res and S.res.slots[def.slot]
    local sk = info and info.sockets and info.sockets[i]
    local gem = sk and sk.gem
    if gem and gem.id then
        GameTooltip:SetHyperlink("item:" .. gem.id)
        if not items.loaded(gem.id) then items.request(gem.id) end
    elseif gem then
        GameTooltip:SetText(gem.name or "?")
        if gem.text then GameTooltip:AddLine(gem.text, .25, 1, .25, true) end
    else
        GameTooltip:SetText("Пустое гнездо")
    end
    if sk and sk.color then
        GameTooltip:AddLine(SOCKET_NAME[sk.color] .. (sk.extra and " (добавлено)" or ""), .82, .86, .89)
        if gem and sk.color ~= "prismatic" and not sk.extra then
            if sk.match then GameTooltip:AddLine("Цвет подходит для бонуса", .25, 1, .25)
            else GameTooltip:AddLine("Цвет не подходит для бонуса", 1, .35, .25) end
        end
    end
    if sk and sk.jc and S.res.warn.jc then
        GameTooltip:AddLine("Камней ювелира больше трех: столько не надеть", 1, .2, .2, true)
    end
    if sk and sk.noProf then
        GameTooltip:AddLine(sk.noProf == 164 and "Гнездо кузнеца: у набора выключено «Кузнечное дело» - в расчете не участвует."
            or ("Нужна профессия «" .. (A.buffs.profBySkill[sk.noProf] and A.buffs.profBySkill[sk.noProf].name or "?")
                .. "»: у набора она выключена - камень в расчете не участвует."), 1, .2, .2, true)
        GameTooltip:AddLine("Профессии набора - на вкладке «Баффы».", .6, .6, .6, true)
    end
    if gem and gem.meta then
        local m = info.metaActive
        GameTooltip:AddLine(m and "Особый камень активен" or "Особый камень НЕ активен", m and .25 or 1, m and 1 or .3, .25)
        local rule = gear.metaRule(gem)
        if rule then GameTooltip:AddLine("Нужно: " .. rule, .82, .86, .89, true) end
    end
    GameTooltip:AddLine("Щелчок - выбрать камень, правый щелчок - убрать.", .6, .6, .6, true)
    GameTooltip:Show()
end

local function makeSlot(parent, def)
    local r = CreateFrame("Frame", nil, parent)
    r:SetWidth(ICON + 6 + TEXT_W); r:SetHeight(ICON + 8)
    r.def = def
    local b = CreateFrame("Button", nil, r)
    b:SetWidth(ICON); b:SetHeight(ICON)
    b:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.tex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.tex:SetTexCoord(.07, .93, .07, .93)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b.tex); b.hl:SetTexture(A.white); b.hl:SetVertexColor(1, 1, 1, .15)
    b.ilvl = ui.text(b, "small")
    b.ilvl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    b.ilvl:SetJustifyH("RIGHT")
    b.mark = ui.icon(b, "dot", 12, "OVERLAY")
    -- an inactive meta gem: a red sign on the helm
    b.alert = ui.icon(b, "warn", 16, "OVERLAY")
    b.alert:SetPoint("TOPLEFT", b, "TOPLEFT", -4, 4)
    b.alert:Hide()
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(self, button)
        if CursorHasItem() then receiveCursor(def.slot) return end
        local e = S.plan.gear[def.slot]
        if button == "RightButton" then slotMenu(r) return end
        if e and IsModifiedClick("CHATLINK") then
            local link = items.chatLink(e)
            if link then A.linkToChat(link) end
            return
        end
        if e and IsModifiedClick("DRESSUP") then
            local _, link = GetItemInfo(e.id)
            if link then DressUpItemLink(link) end
            return
        end
        A.openPicker("item", def.slot)
    end)
    b:SetScript("OnReceiveDrag", function() receiveCursor(def.slot) end)
    b:SetScript("OnEnter", function(self)
        S.hoverSlot, S.hoverAt = def.slot, GetTime()
        local e = S.plan.gear[def.slot]
        if not e then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(def.name)
            GameTooltip:AddLine("Щелчок - выбрать предмет, правый щелчок - меню. Вещь можно перетащить из сумки или щелкнуть по ней с Shift.", .82, .86, .89, true)
            GameTooltip:Show()
            return
        end
        tipItem(self, e, function()
            local info = S.res and S.res.slots[def.slot]
            if info and info.loading then GameTooltip:AddLine("Загрузка данных с сервера...", 1, .8, .2) end
            -- with the enchant lines off the red sign on the icon says it
            if info and info.warn.ench and textMode("enchNames") == "off" then GameTooltip:AddLine("Нет чар", 1, .3, .25) end
            -- what the set's professions do not let it wear
            for skill, n in pairs(info and info.warn.prof or {}) do
                local pr = A.buffs.profBySkill[skill]
                GameTooltip:AddLine("Нет профессии «" .. (pr and pr.name or "?") .. "»: " .. (skill == 755 and "камень ювелира"
                    or skill == 164 and "гнездо кузнеца" or "чары") .. " в расчете не участву" .. (n > 1 and "ют" or "ет")
                    .. " (профессии набора - вкладка «Баффы»).", 1, .2, .2, true)
            end
            if def.slot == 1 and S.res and S.res.metaOff then
                GameTooltip:AddLine("Особый камень не активен!", 1, .2, .2)
                if S.res.metaOff.rule then GameTooltip:AddLine("Нужно: " .. S.res.metaOff.rule, 1, .6, .5, true) end
            end
        end, def.slot)
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.icon = b

    r.name = ui.line(r, "small", TEXT_W)
    r.name:SetFontObject(itemFont)
    -- the enchant line opens the enchant picker
    local en = CreateFrame("Button", nil, r)
    en:SetWidth(TEXT_W); en:SetHeight(14)
    en.text = ui.line(en, "small", TEXT_W)
    en.text:SetFontObject(enchFont)
    -- on: the line shows something (paintSlot). An empty line belongs to an item that
    -- cannot be enchanted (a belt, a trinket, a ring without enchanting): it has no tooltip
    -- and takes no clicks. The slot menu still offers «Чары...»
    en:SetScript("OnClick", function(self) if self.on and S.plan.gear[def.slot] then A.openPicker("ench", def.slot) end end)
    en:SetScript("OnEnter", function(self)
        local e = S.plan.gear[def.slot]
        if not e or not self.on then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local en2 = (e.ench or 0) > 0 and D.ench[e.ench]
        if en2 then
            GameTooltip:SetText(en2[1], .2, 1, .2, 1, true)
            local st = stats.short(en2[2])
            if st ~= "" then GameTooltip:AddLine(st, .82, .86, .89, true) end
            local info = S.res and S.res.slots[def.slot]
            if info and info.enchNoProf then
                local pr = A.buffs.profBySkill[info.enchNoProf]
                GameTooltip:AddLine("Нужна профессия «" .. (pr and pr.name or "?") .. "»: у набора она выключена - чары в расчете "
                    .. "не участвуют (профессии набора - вкладка «Баффы»).", 1, .2, .2, true)
            end
        else
            GameTooltip:SetText("Без чар")
        end
        GameTooltip:AddLine("Щелчок - выбрать чары.", .6, .6, .6)
        GameTooltip:Show()
    end)
    en:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.ench = en

    r.gems = {}
    for i = 1, 4 do
        local gb = CreateFrame("Button", nil, r)
        gb:SetWidth(GEM); gb:SetHeight(GEM)
        gb.socket = gb:CreateTexture(nil, "BACKGROUND")
        gb.socket:SetAllPoints(gb)
        gb.gem = gb:CreateTexture(nil, "ARTWORK")
        gb.gem:SetPoint("TOPLEFT", gb, "TOPLEFT", 2, -2); gb.gem:SetPoint("BOTTOMRIGHT", gb, "BOTTOMRIGHT", -2, 2)
        gb.gem:SetTexCoord(.08, .92, .08, .92)
        gb.bad = gb:CreateTexture(nil, "OVERLAY")
        gb.bad:SetAllPoints(gb); gb.bad:SetTexture(A.white); gb.bad:SetVertexColor(1, .15, .1, .45)
        gb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        gb:SetScript("OnClick", function(self, button)
            if self.ghost then
                A.edit(function(p) if p.gear[def.slot] then p.gear[def.slot].extra = true end end)
                return
            end
            if button == "RightButton" then
                A.edit(function(p)
                    local e = p.gear[def.slot]
                    if e then e.gems[i] = 0; if e.gemItems then e.gemItems[i] = nil end end
                end)
            else
                A.openPicker("gem", def.slot, i)
            end
        end)
        gb:SetScript("OnEnter", function(self) gemTip(self, def, i) end)
        gb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r.gems[i] = gb
    end
    r.bonus = CreateFrame("Button", nil, r)
    r.bonus:SetWidth(14); r.bonus:SetHeight(14)
    r.bonus.glyph = ui.icon(r.bonus, "check", 13, "ARTWORK")
    r.bonus.glyph:SetPoint("CENTER", r.bonus, "CENTER", 0, 0)
    r.bonus:SetScript("OnEnter", function(self)
        local info = S.res and S.res.slots[def.slot]
        if not info then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Бонус за цвет")
        local on = info.bonusActive
        GameTooltip:AddLine(info.bonusText or "?", on and .25 or .6, on and 1 or .6, on and .25 or .6, true)
        GameTooltip:AddLine(on and "Получен" or "Не получен: цвета камней не совпадают с гнездами", .82, .86, .89, true)
        -- what is wrong, socket by socket: an empty one, a gem of another colour
        if not on then
            for i = 1, info.native or 0 do
                local sk = info.sockets and info.sockets[i]
                if sk and sk.color then
                    local where = SOCKET_NAME[sk.color] or "Гнездо"
                    if not sk.gem then
                        GameTooltip:AddLine(where .. ": пусто", 1, .35, .25)
                    elseif not sk.match then
                        local word = GEM_COLOR_NAME[sk.gem.color or 0]
                        GameTooltip:AddLine(where .. ": " .. (sk.gem.name or "?") .. (word and (" (" .. word .. ")") or ""), 1, .35, .25, true)
                    else
                        GameTooltip:AddLine(where .. ": подходит", .25, 1, .25)
                    end
                end
            end
        end
        GameTooltip:Show()
    end)
    r.bonus:SetScript("OnLeave", function() GameTooltip:Hide() end)
    slotRows[def.slot] = r
    return r
end

-- mirrored rows (right column) keep the icon on the outside; g: the sizes (geometry),
-- w: the width of this row; weapon: a cell of the weapons row
local function arrangeSlot(r, mirror, g, w, weapon)
    r.mirror, r.g, r.w = mirror, g, w
    -- a weapon with its gems under the icon (geometry decides)
    r.stack = weapon and g.stack or nil
    r:SetWidth(w); r:SetHeight(weapon and g.weaponH or g.rowH)
    local tw = w - ICON - 6
    -- a weapon cell much narrower than a column shortens its texts rather than cut them;
    -- a column's texts may run on to the middle of the page (the other column's start there)
    r.squeezed = tw < (g.colW - ICON - 6) * .8
    r.textW = weapon and tw or max(tw, g.textMax)
    local b = r.icon
    b:ClearAllPoints()
    if r.stack and g.bare then b:SetPoint("TOP", r, "TOP", 0, -3)
    elseif mirror then b:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -3) else b:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -3) end
    b.mark:ClearAllPoints()
    if mirror then b.mark:SetPoint("TOPLEFT", b, "TOPLEFT", -3, 3) else b.mark:SetPoint("TOPRIGHT", b, "TOPRIGHT", 3, 3) end
    local function anchorText(region, y)
        region:ClearAllPoints()
        if mirror then region:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(ICON + 6), y)
        else region:SetPoint("TOPLEFT", r, "TOPLEFT", ICON + 6, y) end
    end
    -- the name, then the enchant line under it; a text switched off takes no room
    anchorText(r.name, -3)
    r.name:SetJustifyH(mirror and "RIGHT" or "LEFT")
    r.name:SetWidth(r.textW); r.name:SetHeight(max(1, g.nameH))
    ui.show(r.name, g.nameH > 0)
    anchorText(r.ench, -(3 + g.nameH))
    -- the line's clicks: its column, or as far as its text goes (set when painted)
    r.ench:SetWidth(tw); r.ench:SetHeight(max(1, g.enchH))
    ui.show(r.ench, g.enchH > 0)
    r.ench.text:SetWidth(r.textW); r.ench.text:SetHeight(max(1, g.enchH))
    r.ench.text:ClearAllPoints()
    r.ench.text:SetPoint(mirror and "RIGHT" or "LEFT", r.ench, mirror and "RIGHT" or "LEFT", 0, 0)
    r.ench.text:SetJustifyH(mirror and "RIGHT" or "LEFT")
    for _, gb in ipairs(r.gems) do gb:SetWidth(g.gem); gb:SetHeight(g.gem) end
    -- The gems and the bonus sign lie one level over the enchant line. Small gems put the sign
    -- partly over the line, and at one level the client may give the mouse to either frame.
    -- The higher level gives it to the gems and the sign.
    local lvl = r.ench:GetFrameLevel() + 1
    for _, gb in ipairs(r.gems) do gb:SetFrameLevel(lvl) end
    r.bonus:SetFrameLevel(lvl)
end

local function placeGems(r, n, y)
    local x0, step = ICON + 6, r.g.step
    -- under a weapon's icon: on its middle (from the left edge under texts), the bonus
    -- sign still inside the cell
    if r.stack then x0 = r.g.bare and max(0, min(floor((r.w - n * step + 2) / 2), r.w - n * step - 16)) or 0 end
    for i, gb in ipairs(r.gems) do
        gb:ClearAllPoints()
        if r.mirror then gb:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(x0 + (i - 1) * step), y)
        else gb:SetPoint("TOPLEFT", r, "TOPLEFT", x0 + (i - 1) * step, y) end
    end
    -- the bonus sign beside the last gem, on the middle of the gems
    local by = y - floor((r.g.gem - 14) / 2)
    r.bonus:ClearAllPoints()
    if r.mirror then r.bonus:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(x0 + n * step + 2), by)
    else r.bonus:SetPoint("TOPLEFT", r, "TOPLEFT", x0 + n * step + 2, by) end
end

local function paintSlot(r)
    local t = A.theme
    local def, g = r.def, r.g
    local e = S.plan.gear[def.slot]
    local info = S.res.slots[def.slot]
    local b = r.icon
    b:SetBackdropColor(0, 0, 0, t.flat and .9 or .6)
    ui.show(b.mark, S.diff and S.diff[def.slot])
    ui.tint(b.mark, t.c.gold, 1)
    -- the red sign: an inactive meta gem on the helm; a missing enchant when its line is off
    -- ... and whatever the set's professions do not let it wear (the tooltips say what)
    ui.show(b.alert, (def.slot == 1 and S.res.metaOff ~= nil) or (g.enchH == 0 and info and info.warn.ench)
        or (info and info.warn.prof ~= nil))
    ui.tint(b.alert, "ff2a1a", 1)
    if not e then
        b.tex:SetTexture(def.emptyIcon or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        b.tex:SetDesaturated(true); b.tex:SetAlpha(.5)
        b:SetBackdropBorderColor(A.rgb(t.c.line))
        b.ilvl:SetText("")
        r.name:SetText(def.name); r.name:SetTextColor(A.rgb(t.c.dim))
        r.ench.text:SetText("")
        -- the line of an empty slot says nothing and takes no mouse
        r.ench:SetWidth(r.w - ICON - 6)
        r.ench.on = false; r.ench:EnableMouse(false)
        for _, gb in ipairs(r.gems) do gb:Hide() end
        r.bonus:Hide()
        return
    end
    b.tex:SetTexture(items.icon(e.id)); b.tex:SetDesaturated(false); b.tex:SetAlpha(1)
    local q = info and info.quality or 1
    b:SetBackdropBorderColor(A.rgb(A.qualityHex(q)))
    local ilvl = info and info.ilvl
    b.ilvl:SetText(ilvl or "")
    if ilvl then b.ilvl:SetTextColor(A.ilvlColor(ilvl)) end
    local name = (info and info.name) or ("#" .. e.id)
    local nameW = g.names == "short" and min(r.textW, g.nameShortW) or r.textW
    -- a name longer than its room is shortened, not cut (the room of a column ends mid-page)
    r.name:SetText(fitText(r.name, name, nameW, g.itemSize))
    r.name:SetTextColor(A.rgb(A.qualityHex(q)))
    -- enchant: only what is there, or a short red note when one is missing
    local hasLine = false
    if g.enchH == 0 then
        r.ench.text:SetText("")
    elseif info and info.enchText then
        local text = info.enchText
        if g.enchs == "short" or r.squeezed then text = enchShort(info) or fitText(r.ench.text, text, g.enchs == "short" and min(r.textW, g.enchShortW) or r.textW, g.enchSize)
        else
            -- a whole line too long for its room: its stats in a few signs, or shortened
            local fit = fitText(r.ench.text, text, r.textW, g.enchSize)
            if fit ~= text then text = enchShort(info) or fit end
        end
        -- an enchant of a profession the set does not have: red, and not in the numbers
        r.ench.text:SetText(text); r.ench.text:SetTextColor(A.rgb(info.enchNoProf and "ff3b2b" or t.c.good)); hasLine = true
    elseif info and info.warn.ench then
        r.ench.text:SetText("нет чар"); r.ench.text:SetTextColor(A.rgb(t.c.warn)); hasLine = true
    elseif info and info.loading then
        r.ench.text:SetText("загрузка..."); r.ench.text:SetTextColor(A.rgb(t.c.dim)); hasLine = true
    else
        r.ench.text:SetText("")
    end
    -- the line takes clicks as far as its text goes: past that the model turns
    r.ench:SetWidth(max(r.w - ICON - 6, min(r.textW, (r.ench.text:GetStringWidth() or 0) + 4)))
    -- An empty line (nothing can be enchanted here) takes no mouse. The gems move up into its
    -- place, and before this the line took their tooltips and the bonus sign's: «Без чар»
    r.ench.on = hasLine; r.ench:EnableMouse(hasLine)
    -- sockets
    local sockets = info and info.sockets or {}
    local n = #sockets
    local ghost = def.buckle and not e.extra and info and not info.loading
    for i, gb in ipairs(r.gems) do
        local sk = sockets[i]
        gb.ghost = nil
        if sk then
            gb:Show(); gb:SetAlpha(1)
            gb.socket:SetTexture(socketTexture(sk.color))
            if sk.gem then
                gb.gem:SetTexture(sk.gem.icon or items.icon(sk.gem.id)); gb.gem:Show()
            else
                gb.gem:Hide()
            end
            local badMeta = sk.gem and sk.gem.meta and info.metaActive == false
            local badJc = sk.jc and S.res.warn.jc
            ui.show(gb.bad, (sk.gem and sk.fits == false) or badMeta or badJc or sk.noProf ~= nil)
        elseif ghost and i == n + 1 then
            gb:Show(); gb:SetAlpha(.35); gb.ghost = true
            gb.socket:SetTexture(socketTexture("prismatic")); gb.gem:Hide(); gb.bad:Hide()
            n = n + 1
        else
            gb:Hide()
        end
    end
    -- the gems under the texts: without an enchant line they move up, so the row stays
    -- light; beside a bare icon they sit on its middle
    local y = 3 + g.nameH + (hasLine and g.enchH or (g.nameH > 0 and 1 or 0))
    if g.nameH == 0 and not hasLine then y = 3 + floor((ICON - g.gem) / 2) end
    if r.stack then y = 3 + max(ICON, g.nameH + g.enchH) + 3 end
    placeGems(r, n, -y)
    -- a missed bonus can be a choice (a stronger gem of another colour): its sign can be turned off
    if info and (info.native or 0) > 0 and info.bonusText and (info.bonusActive or not A.opt("hideBonusWarn")) then
        r.bonus:Show()
        ui.setIcon(r.bonus.glyph, info.bonusActive and "check" or "warn")
        ui.tint(r.bonus.glyph, info.bonusActive and t.c.good or t.c.warn, info.bonusActive and .8 or .9)
    else
        r.bonus:Hide()
    end
end

---------------------------------------------------------------- the window
local f, gearPage, model, header = nil, nil, nil, {}
local summary = {}
local fitHeight     -- the window's height follows its content (set with the layout)

local function presetOptions(withEquipped)
    local opts = {}
    if withEquipped then opts[#opts + 1] = {key = "equipped", label = "Надето сейчас"} end
    local list = presets.list()
    if #list > 0 then opts[#opts + 1] = {header = true, label = "Сохраненные наборы"} end
    for _, s in ipairs(list) do opts[#opts + 1] = {key = s.id, label = s.name} end
    return opts
end
A.presetOptions = presetOptions

local function saveAs()
    A.askText("Название набора", S.plan.presetId and (S.plan.name .. " 2") or S.plan.name, function(name)
        local s = presets.create(S.plan, name)
        S.plan.presetId, S.plan.name, S.plan.source, S.plan.dirty = s.id, s.name, "preset", false
        -- from now on the set has its own buffs and professions (a copy of what it was saved with)
        S.plan.buffs = A.buffs.copyCfg(s.buffs)
        A.savePlan(); A.refresh()
        A.print("Набор «" .. s.name .. "» сохранен.")
    end)
end
A.saveAs = saveAs

local function save()
    local p = S.plan
    if p.presetId and presets.get(p.presetId) then
        presets.update(p.presetId, p)
        p.dirty = false
        A.savePlan(); A.refresh()
        A.print("Набор «" .. p.name .. "» сохранен.")
    else
        saveAs()
    end
end

local function loadPreset(key)
    if key == "equipped" then
        A.setPlan(planFromEquipped())
        return
    end
    local s = presets.get(key)
    if not s then return end
    A.setPlan({name = s.name, gear = gear.copy(s.gear), talents = talents.copy(s.talents) or (not s.foreign and talents.capture() or nil),
        presetId = s.id, source = "preset", foreign = s.foreign, sameClass = s.foreign and s.sameClass or nil,
        class = s.foreign and s.class or nil, guid = s.foreign and s.guid or nil, buffs = A.buffs.copyCfg(s.buffs)})
end
A.loadPreset = loadPreset

-- the server sends the talents a moment after the gear: they go into the plan made from it
local waiting
local function awaitTalents(plan, unit, g)
    if waiting then A.unlisten("INSPECT_TALENTS", waiting) end
    local guid, who, started = talents.guidOf(unit), UnitName(unit), GetTime()
    local _, class = UnitClass(unit)
    local function got()
        local snap = talents.captureInspect(unit, guid, class)
        if not snap and GetTime() - started < 60 then return end
        A.unlisten("INSPECT_TALENTS", got)
        waiting = nil
        if not snap or S.plan ~= plan or plan.talents then return end
        plan.talents = snap
        plan.sameClass = class == A.class() or nil
        if plan.presetId then plan.dirty = true end
        if A.compare and talents.guidOf(unit) == guid then A.compare.remember(unit, g, snap) end
        A.savePlan(); A.refresh()
        A.print("Таланты " .. tostring(who) .. " получены.")
    end
    waiting = got
    A.listen("INSPECT_TALENTS", got)
end

-- Slots the game showed without a link (an item the client had not loaded: on Sirus
-- often a transmogrified one) are read again until their links come. What never comes
-- gets the item the game names for the slot (under a transmog: the look), with a word
-- in the chat. unread: gear.unreadSlots().
local function awaitSlots(plan, unit, guid, unread)
    local started, who = GetTime(), UnitName(unit) or "?"
    for _, id in pairs(unread) do if id > 0 then items.request(id) end end
    local ticker
    ticker = A.every(.5, function()
        if S.plan ~= plan then A.cancel(ticker) return end
        local here = UnitExists(unit) and (not guid or UnitGUID(unit) == guid)
        local changed = false
        if here then
            for slot in pairs(unread) do
                local e = gear.readSlot(unit, A.slotDef[slot])
                if e then plan.gear[slot] = e; unread[slot] = nil; changed = true end
            end
        end
        if not next(unread) or not here or GetTime() - started > 15 then
            A.cancel(ticker)
            local left = {}
            for slot, id in pairs(unread) do
                if id > 0 then
                    plan.gear[slot] = {id = id, ench = 0, gems = {0, 0, 0, 0}, suffix = 0, unique = 0, lvl = 0}
                    changed = true
                end
                left[#left + 1] = A.slotDef[slot].name
            end
            if left[1] then
                A.print("Не все вещи " .. who .. " пришли с сервера (" .. table.concat(left, ", ") ..
                    "): там показано то, что видно на персонаже, без чар и камней. Осмотрите его еще раз.")
            end
        end
        if changed then
            if A.compare and here then A.compare.remember(unit, plan.gear, plan.talents) end
            A.savePlan(); A.refresh()
        end
    end)
end

-- The planner closes the inspect window, and the game drops the inspect data with it: what
-- is still on the way (talents, slots) is asked for again.
local function reinspect(unit)
    if not (NotifyInspect and UnitExists(unit) and UnitIsPlayer(unit)) then return end
    if CanInspect and not CanInspect(unit) then return end
    if CheckInteractDistance and not CheckInteractDistance(unit, 1) then return end
    NotifyInspect(unit)
end

-- the gear and talents of another player; another class's talents are shown, not counted
function A.loadUnit(unit)
    if not unit or not UnitExists(unit) then return false end
    local name = UnitName(unit) or "?"
    local g = gear.fromUnit(unit)
    local n = 0
    for _ in pairs(g) do n = n + 1 end
    -- no link at all: still loading, unless no slot holds even an unloaded item (naked)
    if n == 0 and not gear.wearsNothing(unit) then return false end
    local unread = gear.unreadSlots(unit, g)
    local _, class = UnitClass(unit)
    local same = class == A.class()
    local snap = talents.captureInspect(unit)
    local guid = UnitGUID and UnitGUID(unit) or nil
    -- the comparison keeps the players inspected this session
    if A.compare then A.compare.remember(unit, g, snap) end
    A.open()
    -- guid: the 3D model shows this player while the game sees him
    local plan = {name = name .. " (осмотр)", gear = g, talents = snap, source = "draft", dirty = true,
        foreign = true, sameClass = same and snap ~= nil or nil, class = class, guid = guid}
    A.setPlan(plan)
    if not snap then awaitTalents(plan, unit, g) end
    if next(unread) then awaitSlots(plan, unit, guid, unread) end
    if not snap or next(unread) then reinspect(unit) end
    A.print("Набор " .. name .. " открыт" .. (snap and " вместе с талантами" or "") ..
        ". Сохраните его, чтобы оставить у себя.")
    return true
end

local function inspectTarget()
    if not UnitExists("target") or not UnitIsPlayer("target") then A.print("Выберите игрока в цель.") return end
    if not CheckInteractDistance("target", 1) then A.print("Цель слишком далеко для осмотра.") return end
    NotifyInspect("target")
    local tries = 0
    local function grab()
        tries = tries + 1
        if A.loadUnit("target") then return end
        if tries < 6 then A.after(.5, grab) else A.print("Не удалось осмотреть цель.") end
    end
    A.after(.6, grab)
end

-- The set in the window goes: a saved one is deleted, an unsaved one dropped; the window
-- then shows what is worn now. false: nothing to delete (the worn gear as it is).
local function canDelete(p)
    return p.presetId ~= nil or p.source ~= "equipped" or p.dirty and true or false
end
local function deleteCurrent()
    local p = S.plan
    if not p or not canDelete(p) then return end
    if p.presetId then
        A.confirm("Удалить набор «" .. p.name .. "»?", function()
            if S.plan ~= p then return end
            presets.delete(p.presetId)
            if S.compare == p.presetId then S.compare = "equipped" end
            A.setPlan(planFromEquipped())
        end, "Удалить")
    else
        A.confirm("Удалить несохраненный «" .. p.name .. "»?", function()
            if S.plan == p then A.setPlan(planFromEquipped()) end
        end, "Удалить")
    end
end

local function planMenu(owner)
    local p = S.plan
    local list = {
        {key = "saveas", label = "Сохранить как..."},
        {key = "rename", label = "Переименовать...", disabled = not p.presetId},
        {key = "dup", label = "Дублировать", disabled = not p.presetId},
        {key = "delete", label = "Удалить набор", disabled = not canDelete(p)},
        {label = "Обмен", header = true},
        {key = "share", label = "Поделиться в чат", tip = "Ссылка на набор в чат: игроки с Arim Armory получат его щелчком по ней."},
        {key = "export", label = "Экспорт строкой..."},
        {key = "import", label = "Импорт строки..."},
        {key = "inspect", label = "Снять набор с цели"},
        {label = "Персонаж", header = true},
        {key = "equip", label = "Надеть этот набор"},
        {key = "reset", label = "Сбросить к надетому"},
        {key = "talents", label = "Таланты как сейчас в игре"},
    }
    ui.menu(owner, list, function(key)
        if key == "saveas" then saveAs()
        elseif key == "rename" then
            A.askText("Новое название", p.name, function(name)
                local s = presets.rename(p.presetId, name)
                if s then p.name = s.name; A.savePlan(); A.refresh() end
            end)
        elseif key == "dup" then
            local s = presets.duplicate(p.presetId)
            if s then loadPreset(s.id) end
        elseif key == "delete" then deleteCurrent()
        elseif key == "share" then if A.share then A.share.insertLink(p) end
        elseif key == "export" then
            A.askText("Строка набора: Ctrl+C, чтобы скопировать", presets.export(p), nil, {readonly = true})
        elseif key == "import" then
            A.askText("Вставьте строку набора (Ctrl+V)", "", function(text)
                local plan, err, warn = presets.import(text)
                if not plan then A.print(err) return end
                plan.source, plan.dirty = "draft", true
                plan.talents = plan.talents or talents.capture()
                A.setPlan(plan)
                if warn then A.print(warn) end
            end, {button = "Загрузить"})
        elseif key == "inspect" then inspectTarget()
        elseif key == "equip" then presets.equip(p.gear, p.name)
        elseif key == "reset" then A.setPlan(planFromEquipped())
        elseif key == "talents" then
            -- on another player's set they become the set's own: shown, editable and counted
            A.edit(function(pl) pl.talents = talents.capture(); if pl.foreign then pl.sameClass = true end end)
        end
    end, 220)
end

local function rotateModel(self)
    local x = GetCursorPosition()
    if self.lastX then
        self.facing = (self.facing or 0) + (x - self.lastX) * .015
        self:SetFacing(self.facing)
    end
    self.lastX = x
end

local function modelOn()
    return A.opt("model") and not A.opt("compact") and S.page == "gear" and not S.collapsed
end

-- a unit the game sees with this GUID (the inspected player: target, focus, group)
local function unitOf(guid)
    if not (guid and UnitGUID) then return nil end
    for _, u in ipairs({"target", "focus", "mouseover"}) do if UnitGUID(u) == guid then return u end end
    for i = 1, 4 do if UnitGUID("party" .. i) == guid then return "party" .. i end end
    for i = 1, 40 do if UnitGUID("raid" .. i) == guid then return "raid" .. i end end
end

local function paintModel()
    if not model then return end
    if not modelOn() then model:Hide() return end
    model:Show()
    -- whose body: another player's set shows him (race and sex) while the game sees him -
    -- the client draws other races only from a unit; else this character's own
    local p = S.plan
    local want = (p.foreign and p.guid) or "player"
    if model.who ~= want then
        local unit = want ~= "player" and unitOf(want) or nil
        if unit and UnitIsVisible and not UnitIsVisible(unit) then unit = nil end
        local who = unit and want or "player"
        if model.who ~= who then
            model:SetUnit(unit or "player")
            model.who, model.key = who, nil
        end
    end
    ui.show(model.note, p.foreign and model.who ~= want)
    if model.note:IsShown() then model.note:SetTextColor(A.rgb(A.theme.c.dim)) end
    local key = {model.who}
    for _, def in ipairs(A.SLOTS) do
        local e = S.plan.gear[def.slot]
        key[#key + 1] = e and e.id or 0
    end
    key[#key + 1] = items.pendingCount()
    key = table.concat(key, ":")
    if model.key == key then return end
    model.key = key
    model:Undress()
    for _, slot in ipairs({1, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 16, 17, 18}) do
        local e = S.plan.gear[slot]
        if e then model:TryOn(e.id) end
    end
end

local function line(parent, font)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(16)
    b.text = ui.line(b, font or "small", 400)
    b.text:SetPoint("LEFT", b, "LEFT", 0, 0)
    b:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        self.tip(GameTooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function hex(s) return "|cff" .. s end

-- one line for what is missing (only when something is), one for sets; the item level
-- is in the stats list
local function paintSummary()
    local t = A.theme
    local res = S.res
    local w = res.warn
    local parts = {}
    if res.metaOff then parts[#parts + 1] = "особый камень не активен" end
    if w.jc then parts[#parts + 1] = "камней ювелира " .. w.jc .. " (можно 3)" end
    for skill, n in pairs(res.noProf or {}) do
        local pr = A.buffs.profBySkill[skill]
        parts[#parts + 1] = "нет профессии «" .. (pr and pr.name or "?") .. "»: " .. n
    end
    if w.ench > 0 then parts[#parts + 1] = "нет чар: " .. w.ench end
    if w.gem > 0 then parts[#parts + 1] = "пустых гнезд: " .. w.gem end
    if w.bonus > 0 and not A.opt("hideBonusWarn") then parts[#parts + 1] = "без бонуса за цвет: " .. w.bonus end
    if w.socket > 0 then parts[#parts + 1] = "нет пряжки" end
    if #parts > 0 then
        summary.warn:Show()
        summary.warn.text:SetText(hex("ff3b2b") .. table.concat(parts, "  |  ") .. "|r")
        summary.warn.tip = res.metaOff and function(tip)
            tip:SetText("Особый камень не активен", 1, .25, .2)
            if res.metaOff.rule then tip:AddLine("Нужно: " .. res.metaOff.rule, .82, .86, .89, true) end
            local c = res.colorCounts
            tip:AddLine(format("Камней: красных %d, желтых %d, синих %d", c[2], c[3], c[4]), .6, .6, .6)
        end or nil
    else
        summary.warn:Hide()
    end
    if res.missing > 0 then
        summary.warn:Show()
        summary.warn.text:SetText((#parts > 0 and summary.warn.text:GetText() .. "   " or "") ..
            hex(t.c.dim) .. "загрузка предметов: " .. res.missing .. "|r")
    end
    -- sets: one line, details in the tooltip
    local setParts = {}
    for _, s in ipairs(res.sets) do
        if s.count >= 2 then
            local active = 0
            for _, bonus in ipairs(s.bonuses) do if bonus.active then active = active + 1 end end
            setParts[#setParts + 1] = hex(active > 0 and t.c.gold or t.c.ink) .. s.name .. "|r " .. s.count .. "/" .. s.top
        end
    end
    if #setParts > 0 then
        summary.sets:Show()
        summary.sets.text:SetText(hex(t.c.dim) .. "Комплекты|r  " .. table.concat(setParts, ",  "))
        summary.sets.tip = function(tip)
            tip:SetText("Комплекты")
            for _, s in ipairs(res.sets) do
                if s.count >= 2 then
                    tip:AddLine(s.name .. " (" .. s.count .. ")", 1, .82, 0)
                    for _, bonus in ipairs(s.bonuses) do
                        local c = bonus.active and {.25, 1, .25} or {.5, .5, .5}
                        tip:AddLine("(" .. bonus.pieces .. ") " .. bonus.text, c[1], c[2], c[3], true)
                    end
                end
            end
        end
    else
        summary.sets:Hide()
    end
    -- whatever is shown stacks from the top, under the weapons
    local y = summary.y0 or 0
    local lines = 0
    for _, b in ipairs({summary.warn, summary.sets}) do
        if b:IsShown() then
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", gearPage, "TOPLEFT", 0, -y)
            y = y + NOTE_H
            lines = lines + 1
        end
    end
    -- the window ends under the last line: it grows and shrinks with them
    if lines ~= (S.noteLines or 0) then
        S.noteLines = lines
        fitHeight()
    end
end

-- the set's buttons in the header can be dim: nothing to do
local SYNC_TIP = "Синхронизировать с текущей экипировкой: показать то, что надето на персонаже сейчас, и его таланты."
local EQUIP_TIP = "Надевает вещи набора из сумок (вне боя). Чего нет в сумках - будет перечислено в чате."
local function wearsPlan(p)
    local eq = S.equipped
    if not eq then return false end
    for _, def in ipairs(A.SLOTS) do
        local want = p.gear[def.slot]
        if want and not (eq[def.slot] and eq[def.slot].id == want.id) then return false end
    end
    return true
end

local function paintHeader()
    local p = S.plan
    header.picker:Set(p.presetId or (p.source == "equipped" and "equipped") or "draft")
    header.picker:SetLabel(p.name .. (p.dirty and " *" or ""))
    header.picker.labelled = nil
    header.save:SetOn(p.dirty or not p.presetId)
    local now = p.source == "equipped" and not p.dirty
    header.sync:SetOn(not now)
    header.sync.tipBody = now and "Уже показано то, что надето сейчас." or SYNC_TIP
    local worn = wearsPlan(p)
    header.equip:SetOn(not worn)
    header.equip.tipBody = worn and "Все вещи набора уже надеты." or EQUIP_TIP
    header.del:SetOn(canDelete(p))
    header.del.tipBody = (p.presetId and "Удалить сохраненный набор. Окно покажет то, что надето.")
        or (canDelete(p) and "Убрать несохраненный набор и показать то, что надето.")
        or "Показано то, что надето: удалять нечего."
    for _, b in ipairs(header.pages) do b:SetPrimary(b.key == S.page) end
    -- the folded bar shows the level beside the name
    if S.collapsed and S.res then
        header.mini:SetText(hex(A.theme.c.dim) .. "ilvl|r " .. hex(A.ilvlHex(S.res.ilvl)) .. A.num(S.res.ilvl, 1) .. "|r")
        header.mini:Show()
    else
        header.mini:Hide()
    end
end

-- slot rows: the left and right columns (the model between them, or not in the compact
-- layout) and the weapons in a row in the middle under both, as in the character window
local function layoutSlots(g)
    shortCache = {}     -- widths and fonts may have changed
    for i, slot in ipairs(COLUMNS.L) do
        local r = slotRows[slot]
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", gearPage, "TOPLEFT", 0, -(i - 1) * g.rowH)
        arrangeSlot(r, false, g, g.colW)
    end
    for i, slot in ipairs(COLUMNS.R) do
        local r = slotRows[slot]
        r:ClearAllPoints(); r:SetPoint("TOPRIGHT", gearPage, "TOPLEFT", g.left, -(i - 1) * g.rowH)
        arrangeSlot(r, true, g, g.colW)
    end
    local n = #COLUMNS.B
    local x0 = floor((g.left - n * g.weaponW - (n - 1) * GAP) / 2)
    for i, slot in ipairs(COLUMNS.B) do
        local r = slotRows[slot]
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", gearPage, "TOPLEFT", x0 + (i - 1) * (g.weaponW + GAP), -g.weaponY)
        arrangeSlot(r, false, g, g.weaponW, true)
    end
end

-- the last layout: the height follows the notes under the weapons without a new one
local lastG, lastTop, lastStrip

-- the height of the page area: the gear page is its rows, the weapons and the notes;
-- another page never makes the window shorter than that, only taller
local function pageHeight(g)
    local n = S.noteLines or 0
    local h = n > 0 and (g.summaryY + n * NOTE_H - 3) or (g.weaponY + g.weaponH)
    if S.page == "talents" and A.talentsHeight then h = max(h, A.talentsHeight())
    elseif S.page == "buffs" and A.buffsHeight then h = max(h, A.buffsHeight(g.left)) end
    return h
end

function fitHeight()
    local g, top = lastG, lastTop
    if not f or not g or S.collapsed then return end
    local h = pageHeight(g)
    f:SetHeight(top + 30 + h + 10)
    gearPage:SetHeight(h)
    if A.layoutSide then A.layoutSide(f, g.left + 20, top) end
    if A.layoutTalents then A.layoutTalents(f, 10, top + 30, g.left, h, lastStrip) end
    if A.layoutBuffs then A.layoutBuffs(f, 10, top + 30, g.left, h) end
end

local function layout(t)
    local g = geometry(t)
    lastG = g
    -- the folded bar keeps room for the level beside the set name
    local W = S.collapsed and max(g.width, FOLDED_W) or g.width
    f:SetWidth(W)
    tuneFont(itemFont, g.itemSize, t); tuneFont(enchFont, g.enchSize, t)
    local band = t.inset + (t.m.head - t.inset) / 2
    header.title:ClearAllPoints()
    header.title:SetPoint("LEFT", f, "TOPLEFT", 14, -band)
    -- the author, small and dim after the title, as in Arim Loot
    header.by:ClearAllPoints()
    header.by:SetPoint("BOTTOMLEFT", header.title, "BOTTOMRIGHT", 5, 1)
    local dr, dg, db = A.rgb(t.c.dim)
    header.by:SetTextColor(dr, dg, db, .65)
    -- the set picker takes what the buttons and icons leave of the row, after the title
    local pickX = max(PICK_X, floor(14 + (header.title:GetStringWidth() or 0) + 5 + (header.by:GetStringWidth() or 0) + 10))
    if S.collapsed then
        header.picker:SetWidth(max(PICK_MIN_FOLDED, min(PICK_W, W - pickX - SET_W_FOLDED - ICONS_W - MINI_W)))
    else
        header.picker:SetWidth(max(PICK_MIN, min(PICK_W, W - pickX - SET_W - ICONS_W)))
    end
    header.picker:ClearAllPoints()
    header.picker:SetPoint("LEFT", f, "TOPLEFT", pickX, -band)
    -- the folded bar: the level where the delete button was
    ui.show(header.del, not S.collapsed)
    header.mini:ClearAllPoints()
    header.mini:SetPoint("LEFT", S.collapsed and header.menu or header.del, "RIGHT", 12, 0)
    header.close:ClearAllPoints()
    header.close:SetPoint("RIGHT", f, "TOPRIGHT", -10, -band)
    if S.collapsed then
        f:SetHeight(t.m.head + t.inset)
        gearPage:Hide()
        model:Hide()
        header.split:Hide()
        for _, b in ipairs(header.pages) do b:Hide() end
        if A.showTalents then A.showTalents(false) end
        if A.showBuffs then A.showBuffs(false) end
        if A.showSide then A.showSide(false) end
        return
    end
    local top = t.m.head + 6
    lastTop = top
    -- a thin line between the page on the left and the stats on the right, from the tabs
    -- down: two areas, each with its own tabs
    header.split:ClearAllPoints()
    header.split:SetPoint("TOPLEFT", f, "TOPLEFT", g.left + 15, -top)
    header.split:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", g.left + 15, 10)
    header.split:SetWidth(1)
    ui.tint(header.split, t.c.line, t.native and .55 or 1)
    header.split:Show()
    local tabW = max(TAB_MIN, min(TAB_W, floor((g.left - 2 * TAB_GAP) / 3)))
    for i, b in ipairs(header.pages) do
        b:Show()
        b:SetWidth(tabW)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -top)
        if i > 1 then b:SetPoint("TOPLEFT", header.pages[i - 1], "TOPRIGHT", TAB_GAP, 0) end
    end
    -- the talent page's warning sits right of the tabs
    lastStrip = #header.pages * (tabW + TAB_GAP) + 4
    gearPage:ClearAllPoints()
    gearPage:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -(top + 30))
    gearPage:SetWidth(g.left)
    ui.show(gearPage, S.page == "gear")
    layoutSlots(g)
    -- the model lies behind the slot rows and is wider than the gap between them, so a
    -- weapon is not cut off when the model turns. It is centred on the page and at most
    -- MODEL_ASPECT times as wide as tall: the full texts' wide page cut off the head and the feet
    local modelH = g.rows * g.rowH - 2
    local modelW = min(g.left, floor(modelH * MODEL_ASPECT + .5))
    model:ClearAllPoints()
    model:SetPoint("TOP", gearPage, "TOPLEFT", g.left / 2, -2)
    model:SetWidth(modelW); model:SetHeight(modelH)
    -- the mouse turns it only between the columns, as before
    local inset = max(0, g.colW + GAP - (g.left - modelW) / 2)
    model:SetHitRectInsets(inset, inset, 0, 0)
    if not modelOn() then model:Hide() end
    -- the notes under the weapons (placed when painted: they come and go)
    summary.y0 = g.summaryY
    for _, b in ipairs({summary.warn, summary.sets}) do b:SetWidth(g.left); b.text:SetWidth(g.left) end
    if A.showSide then A.showSide(true) end
    -- taller rows (big fonts or gems) make the window taller, smaller ones shorter
    fitHeight()
    if A.showTalents then A.showTalents(S.page == "talents") end
    if A.showBuffs then A.showBuffs(S.page == "buffs") end
end
A.relayout = function() if f then layout(A.theme); A.refresh() end end

-- the pages may want another width (the talent trees) or height: the window follows
function A.selectPage(key)
    S.page = key
    A.relayout()
end
-- the slot options change the rows and the size of the window
local LAYOUT_OPTS = {itemNames = true, enchNames = true, itemFont = true, enchFont = true, gemSize = true}
A.listen("SETTINGS_CHANGED", function(key) if LAYOUT_OPTS[key] then A.relayout() end end)

function A.setCollapsed(v)
    S.collapsed = v and true or nil
    if A.cdb then A.cdb.collapsed = S.collapsed end
    if header.fold then header.fold:SetIcon(S.collapsed and "unfold" or "fold") end
    if A.closePicker and S.collapsed then A.closePicker() end
    A.relayout()
end

local function build()
    f = ui.panel("ArimArmoryFrame", UIParent, true)
    A.window = f
    local t0 = A.theme or A.styles[1]
    local g0 = geometry(t0)
    f:SetWidth(g0.width); f:SetHeight(g0.summaryY + 100)
    -- the slot texts get their face before any of them is made
    tuneFont(itemFont, g0.itemSize, t0); tuneFont(enchFont, g0.enchSize, t0)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    tinsert(UISpecialFrames, "ArimArmoryFrame")
    A.registerPanel(f)
    A.restorePos(f, "main", 0, 320)
    A.drag(f, f, "main")

    header.title = ui.text(f, "title")
    header.title:SetText("Arim Armory")
    header.by = ui.text(f, "small")
    header.by:SetText("by Кдр")
    header.picker = ui.listPicker(f, PICK_W, function()
        local opts = presetOptions(true)
        if S.plan and not S.plan.presetId and S.plan.source ~= "equipped" then
            table.insert(opts, 2, {key = "draft", label = S.plan.name .. " (не сохранен)"})
        end
        return opts
    end, function(key)
        if key == "draft" then return end
        if S.plan.dirty and S.plan.presetId ~= key then
            A.confirm("«" .. S.plan.name .. "» не сохранен", function() loadPreset(key) end, "Не сохранять", "Отмена")
        else
            loadPreset(key)
        end
    end, {search = "Поиск набора", rows = 14, listWidth = 260})
    header.save = ui.button(f, "Сохранить", save, true)
    header.save:SetWidth(SAVE_W); header.save:SetHeight(22)
    header.save:SetPoint("LEFT", header.picker, "RIGHT", 8, 0)
    -- the set's other buttons are icons: the header stays short enough for a narrow window
    header.new = ui.iconButton(f, "plus", HEAD_ICON, function()
        A.setPlan({name = "Новый набор", gear = gear.equipped(), talents = talents.capture(), source = "draft", dirty = true})
    end)
    header.new:SetPoint("LEFT", header.save, "RIGHT", 4, 0)
    ui.tip(header.new, "Новый набор", "Начать новый набор с того, что надето сейчас.")
    header.sync = ui.iconButton(f, "sync", HEAD_ICON, function() A.setPlan(planFromEquipped()) end)
    header.sync:SetPoint("LEFT", header.new, "RIGHT", 4, 0)
    ui.tip(header.sync, "Как сейчас", SYNC_TIP)
    header.equip = ui.iconButton(f, "equip", HEAD_ICON, function() presets.equip(S.plan.gear, S.plan.name) end)
    header.equip:SetPoint("LEFT", header.sync, "RIGHT", 4, 0)
    ui.tip(header.equip, "Надеть набор", EQUIP_TIP)
    header.menu = ui.iconButton(f, "list", HEAD_ICON, function(self) planMenu(self) end)
    header.menu:SetPoint("LEFT", header.equip, "RIGHT", 4, 0)
    ui.tip(header.menu, "Действия с набором", "Сохранить как, переименовать, удалить, экспорт и импорт, надеть.")
    header.del = ui.iconButton(f, "trash", HEAD_ICON, deleteCurrent)
    header.del:SetPoint("LEFT", header.menu, "RIGHT", 4, 0)
    ui.tip(header.del, "Удалить набор")
    header.mini = ui.text(f, "text")
    header.mini:SetPoint("LEFT", header.del, "RIGHT", 12, 0)
    header.close = ui.iconButton(f, "close", 20, function() f:Hide() end)
    header.gear = ui.iconButton(f, "gear", 20, function() if A.toggleSettings then A.toggleSettings() end end)
    header.gear:SetPoint("RIGHT", header.close, "LEFT", -6, 0)
    ui.tip(header.gear, "Настройки")
    header.fold = ui.iconButton(f, "fold", 20, function() A.setCollapsed(not S.collapsed) end)
    header.fold:SetPoint("RIGHT", header.gear, "LEFT", -6, 0)
    ui.tip(header.fold, "Свернуть", "Свернуть окно в плашку или развернуть обратно.")

    header.split = ui.solid(f, "ARTWORK")
    header.pages = {}
    -- the buffs are a page here too: the stats on the right show what they give
    for i, p in ipairs({{"gear", "Экипировка"}, {"talents", "Таланты"}, {"buffs", "Баффы"}}) do
        local b = ui.button(f, p[2], function() A.selectPage(p[1]) end)
        b:SetWidth(TAB_W); b:SetHeight(22); b.key = p[1]; b:SetChoice()
        header.pages[i] = b
    end

    -- paper doll
    gearPage = CreateFrame("Frame", nil, f)
    for _, def in ipairs(A.SLOTS) do makeSlot(gearPage, def) end

    -- a child of the window, not of the page: one level under the slot rows, which are
    -- drawn over it (and their texts with them)
    model = CreateFrame("DressUpModel", nil, f)
    model:EnableMouse(true)
    model:EnableMouseWheel(true)
    model.zoom = 0
    model:SetScript("OnMouseDown", function(self) self.lastX = GetCursorPosition(); self:SetScript("OnUpdate", rotateModel) end)
    model:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil); self.lastX = nil end)
    model:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil); self.lastX = nil end)
    model:SetScript("OnMouseWheel", function(self, delta)
        self.zoom = max(0, min(2.5, self.zoom + delta * .25))
        self:SetPosition(self.zoom, 0, 0)
    end)
    model:SetScript("OnShow", function(self) self.who = nil; self.key = nil; if S.plan then paintModel() end end)
    -- another player's set shown on this character's own model: why
    model.note = ui.text(model, "small")
    model.note:SetPoint("BOTTOM", model, "BOTTOM", 0, 4)
    model.note:SetText("Модель ваша: игрока нет рядом")
    model.note:Hide()

    summary.warn = line(gearPage)
    summary.sets = line(gearPage)

    f:SetScript("OnShow", function()
        A.markUsed()
        A.on("UNIT_INVENTORY_CHANGED", A.onUnitChange)
        A.on("PLAYER_EQUIPMENT_CHANGED", A.onAnyChange)
        A.on("UNIT_AURA", A.onUnitChange)
        A.on("UNIT_STATS", A.onUnitChange)
        A.on("BAG_UPDATE", A.onBagChange)
        A.on("MODIFIER_STATE_CHANGED", A.onModifier)
        PlaySound("igCharacterInfoOpen")
        A.refreshNow()
    end)
    f:SetScript("OnHide", function()
        A.off("UNIT_INVENTORY_CHANGED", A.onUnitChange)
        A.off("PLAYER_EQUIPMENT_CHANGED", A.onAnyChange)
        A.off("UNIT_AURA", A.onUnitChange)
        A.off("UNIT_STATS", A.onUnitChange)
        A.off("BAG_UPDATE", A.onBagChange)
        A.off("MODIFIER_STATE_CHANGED", A.onModifier)
        if A.closePicker then A.closePicker() end
        ui.closeDropdowns()
        PlaySound("igCharacterInfoClose")
        A.markIdle()
    end)

    if A.buildSide then A.buildSide(f) end
    if A.buildTalents then A.buildTalents(f) end
    S.collapsed = A.cdb and A.cdb.collapsed or nil
    header.fold:SetIcon(S.collapsed and "unfold" or "fold")
    layout(A.theme)
    A.listen("THEME_CHANGED", function(t) layout(t); A.refresh() end)
    views.header = {paint = paintHeader}
    views.slots = {paint = function()
        if S.page ~= "gear" or S.collapsed then return end
        for _, r in pairs(slotRows) do paintSlot(r) end
        paintSummary()
    end}
    views.model = {paint = paintModel}
end

local slowRefresh = A.debounce(0.3, function() A.refresh() end)
function A.onUnitChange(_, unit) if unit == "player" then slowRefresh() end end
function A.onAnyChange() slowRefresh() end
function A.onBagChange() if S.side == "compare" then slowRefresh() end end

A.listen("ITEMS_LOADED", function() if A.window and A.window:IsShown() then A.refresh() end end)
A.listen("TALENTS_CHANGED", function() if A.window and A.window:IsShown() then A.refresh() end end)
A.listen("PRESETS_CHANGED", function() if A.window and A.window:IsShown() then A.refresh() end end)
A.listen("BUFFS_CHANGED", function() if A.window and A.window:IsShown() then A.refresh() end end)

-- The planner takes the place of the game's character and inspect windows: they close
-- (the inspect window takes its data with it - A.loadUnit has read it by then).
local function hideGameFrames()
    for _, name in ipairs({"CharacterFrame", "InspectFrame"}) do
        local fr = rawget(_G, name)
        if type(fr) == "table" and fr.IsShown and fr:IsShown() then
            if HideUIPanel then HideUIPanel(fr) else fr:Hide() end
            -- a skin may keep its own panel open: the frame itself goes
            if fr:IsShown() then fr:Hide() end
        end
    end
end

function A.toggle()
    if not A.cdb then return end
    if not f then build() end
    if f:IsShown() then f:Hide() return end
    if not S.plan then S.plan = restorePlan() end
    hideGameFrames()
    f:Show()
    -- the item index is built in the background on the first opening
    items.buildIndex()
end
function A.open()
    if not f or not f:IsShown() then A.toggle() else hideGameFrames() end
end

---------------------------------------------------------------- links to the chat
-- our own links must not come back into the plan through the hook below
local selfLink
function A.linkToChat(link)
    selfLink = true
    if not ChatEdit_InsertLink(link) and ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
    selfLink = nil
end

---------------------------------------------------------------- shift-click from bags and chat
-- With the window open a shift-clicked item goes into the plan: into the picker's slot,
-- or the only slot it fits, or the slot under the mouse last.
hooksecurefunc("ChatEdit_InsertLink", function(link)
    if selfLink or not f or not f:IsShown() or type(link) ~= "string" then return end
    if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end
    local e = items.parse(link)
    if not e then return end
    e.gemItems = gear.gemItemsOf(link)
    local _, _, _, _, _, inv = items.info(e.id)
    if not inv then return end
    local target = A.pickerSlot and A.pickerSlot()
    if target and not A.slotDef[target].accept[inv] then target = nil end
    if not target then
        local fits = {}
        for _, def in ipairs(A.SLOTS) do if def.accept[inv] then fits[#fits + 1] = def.slot end end
        if S.hoverSlot and GetTime() - (S.hoverAt or 0) < 15 then
            for _, s in ipairs(fits) do if s == S.hoverSlot then target = s end end
        end
        target = target or fits[1]
    end
    if target then A.putItem(target, e) end
end)

---------------------------------------------------------------- small dialogs
local dlg
function A.askText(title, default, onAccept, opts)
    opts = opts or {}
    if not dlg then
        dlg = ui.panel("ArimArmoryDialog", UIParent, false)
        dlg:SetFrameStrata("FULLSCREEN_DIALOG")
        dlg:SetWidth(460); dlg:SetHeight(112)
        dlg:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        A.registerPanel(dlg)
        tinsert(UISpecialFrames, "ArimArmoryDialog")
        dlg.title = ui.text(dlg, "text")
        dlg.title:SetPoint("TOPLEFT", dlg, "TOPLEFT", 14, -14)
        dlg.title:SetWidth(430)
        local e = CreateFrame("EditBox", nil, dlg)
        e:SetWidth(432); e:SetHeight(22)
        e:SetPoint("TOPLEFT", dlg, "TOPLEFT", 14, -38)
        e:SetFontObject(A.fonts.text)
        e:SetAutoFocus(false)
        e:SetMaxLetters(4000)
        e:SetTextInsets(6, 6, 0, 0)
        e:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
        e:SetScript("OnEscapePressed", function() dlg:Hide() end)
        e:SetScript("OnEnterPressed", function() dlg.ok:Click() end)
        e:SetScript("OnTextChanged", function(self, user)
            if dlg.readonly and user then self:SetText(dlg.value or ""); self:HighlightText() end
        end)
        e:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        dlg.edit = e
        dlg.ok = ui.button(dlg, "Сохранить", function()
            local fn = dlg.fn
            local text = dlg.edit:GetText()
            dlg:Hide()
            if fn then fn(text) end
        end, true)
        dlg.ok:SetWidth(110); dlg.ok:SetHeight(22)
        dlg.cancel = ui.button(dlg, "Отмена", function() dlg:Hide() end)
        dlg.cancel:SetWidth(90); dlg.cancel:SetHeight(22)
        dlg:SetScript("OnHide", function() dlg.edit:ClearFocus(); dlg.edit:Show() end)
    end
    local t = A.theme
    dlg.edit:SetBackdropColor(A.rgb(t.c.edit)); dlg.edit:SetBackdropBorderColor(A.rgb(t.c.line))
    dlg.edit:SetTextColor(A.rgb(t.c.ink))
    dlg.title:SetText(title)
    dlg.fn = onAccept
    dlg.readonly = opts.readonly
    dlg.value = default or ""
    dlg.edit:SetText(default or "")
    dlg.ok:SetLabel(opts.readonly and "Закрыть" or (opts.button or "Сохранить"))
    dlg.cancel:SetLabel(opts.cancel or "Отмена")
    ui.show(dlg.cancel, not opts.readonly)
    -- the action on the left, "Отмена" on the right
    dlg:SetWidth(460); dlg:SetHeight(112)
    dlg.ok:SetWidth(110); dlg.cancel:SetWidth(90)
    dlg.title:SetWidth(430); dlg.title:SetJustifyH("LEFT")
    dlg.title:ClearAllPoints(); dlg.title:SetPoint("TOPLEFT", dlg, "TOPLEFT", 14, -14)
    dlg.ok:ClearAllPoints(); dlg.cancel:ClearAllPoints()
    dlg.cancel:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -14, 12)
    if opts.readonly then dlg.ok:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -14, 12)
    else dlg.ok:SetPoint("RIGHT", dlg.cancel, "LEFT", -6, 0) end
    dlg:paint(t)
    dlg:Show()
    dlg.edit:SetFocus()
    dlg.edit:HighlightText()
end

-- A question with two answers: a short line, the action on the left (yes: its caption,
-- "Да" by default), "Нет" on the right; Enter answers yes, Esc no.
function A.confirm(text, onYes, yes, no)
    A.askText(text, "", nil, {button = yes or "Да", cancel = no or "Нет"})
    dlg.edit:Hide()
    dlg.fn = function() onYes() end
    -- a narrow box: the line in the middle, the two buttons under it
    dlg:SetWidth(340)
    dlg.title:SetWidth(312); dlg.title:SetJustifyH("CENTER")
    dlg.title:ClearAllPoints(); dlg.title:SetPoint("TOP", dlg, "TOP", 0, -16)
    local h = dlg.title:GetStringHeight() or 14
    dlg:SetHeight(floor(16 + max(14, h) + 16 + 22 + 12))
    dlg.ok:SetWidth(120); dlg.cancel:SetWidth(120)
    dlg.ok:ClearAllPoints(); dlg.cancel:ClearAllPoints()
    dlg.ok:SetPoint("BOTTOMRIGHT", dlg, "BOTTOM", -3, 12)
    dlg.cancel:SetPoint("BOTTOMLEFT", dlg, "BOTTOM", 3, 12)
    -- no text to type: the keys stay with the game (Esc closes the box as a special window)
    dlg.edit:ClearFocus()
end

---------------------------------------------------------------- /armory debug [slot]
-- what the addon read from the item tooltips: sockets, gems, the bonus
function A.debugDump(only)
    if not S.res then A.print("Сначала откройте окно.") return end
    local log = {}
    A.cdb.debug = log
    local function out(msg) log[#log + 1] = msg; A.print(msg) end
    local tip = items.scanTip
    for _, def in ipairs(A.SLOTS) do
        local s = S.res.slots[def.slot]
        if s and (not only or only == def.slot) then
            local parts = {}
            for i, k in ipairs(s.sockets or {}) do
                parts[#parts + 1] = i .. ":" .. tostring(k.color) .. "/" .. (k.gem and (tostring(k.gem.ench) .. "=" .. tostring(k.gem.id) .. "c" .. tostring(k.gem.color)) or "-") ..
                    (k.match and "+" or "")
            end
            out(def.slot .. " " .. (s.name or "?") .. " native=" .. tostring(s.native) .. " " .. table.concat(parts, " ") ..
                " bonus=" .. tostring(s.bonusText) .. (s.bonusActive and " ok" or ""))
            if only then
                local link = GetInventoryItemLink("player", def.slot)
                out("  link: " .. tostring(link and link:gsub("|", "||")))
                -- the worn item's own tooltip, with line colors (illusions hide the enchant in the link)
                tip:SetOwner(UIParent, "ANCHOR_NONE"); tip:ClearLines()
                tip:SetInventoryItem("player", def.slot)
                for i = 1, tip:NumLines() do
                    local fs = _G["ArimArmoryScanTipTextLeft" .. i]
                    local r, g, b = fs:GetTextColor()
                    out(("  %d: %s  (%.2f %.2f %.2f)"):format(i, tostring(fs:GetText() and fs:GetText():gsub("|", "||")), r or -1, g or -1, b or -1))
                end
            end
        end
    end
    -- /armory debug 0: how the racial choice and the professions were told
    if only == 0 then
        local _, race = UnitRace("player")
        out("race " .. tostring(race))
        for _, e in ipairs((A.racials and A.racials.list()) or {}) do
            out(("racial %d %s choice=%s active=%s fx=%s"):format(e.spell, tostring(e.name), tostring(e.choice), tostring(e.active), tostring(e.fx ~= nil)))
        end
        for _, g in ipairs((A.racials and A.racials.choices()) or {}) do
            out(("choice %d %s own=%s actual=%s pick=%s"):format(g.flyout, g.title, tostring(g.own), tostring(g.actual), tostring(A.buffs.racialPick(g.flyout))))
        end
        local ids = {}
        for i = 1, 255 do
            local name, _, _, _, _, _, _, _, _, _, id = UnitBuff("player", i)
            if not name then break end
            ids[#ids + 1] = tostring(id) .. "=" .. name
        end
        out("auras " .. table.concat(ids, ", "))
        for _, pr in ipairs(A.buffs.PROFS) do
            out(("prof %d %s real=%s set=%s by hand=%s"):format(pr.skill, pr.name, tostring(A.buffs.realProf(pr.skill)), tostring(A.buffs.hasProf(pr.skill)),
                tostring(A.buffs.profOverride(pr.skill))))
        end
    end
end
