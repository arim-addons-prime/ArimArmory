local addon, A = ...
-- Arim Armory: a gear planner. Shows the character with every item, gem, enchant
-- and the talents, lets any slot take any item, enchant or gem (black diamonds too),
-- keeps the sets as presets and compares their stats with the gear worn now.
-- Core: namespace, event bus, messages, scheduler, options, saved data,
-- formatting and window positions. Every other file builds on these.
_G.ArimArmory = A
A.addon = addon
A.title = "Arim Armory"
A.version = (GetAddOnMetadata and GetAddOnMetadata(addon, "Version")) or "1.0.0"
A.media = "Interface\\AddOns\\" .. addon .. "\\Media\\"
A.white = "Interface\\Buttons\\WHITE8X8"

local floor, format, max, min, abs = math.floor, string.format, math.max, math.min, math.abs
local tremove, type, pairs, ipairs, tonumber, tostring = table.remove, type, pairs, ipairs, tonumber, tostring
local GetTime = GetTime

---------------------------------------------------------------- event bus
-- One frame for all game events. Lists are copied on change, so a handler may add
-- or remove handlers while an event is being delivered.
local bus = CreateFrame("Frame")
local handlers = {}
local function copyWithout(list, fn)
    local out = {}
    for i = 1, #list do if list[i] ~= fn then out[#out + 1] = list[i] end end
    return out
end
-- returns false if the client does not know the event
function A.on(event, fn)
    local list = handlers[event]
    if list then
        for i = 1, #list do if list[i] == fn then return true end end
    else
        if not pcall(bus.RegisterEvent, bus, event) then return false end
        list = {}
    end
    local copy = copyWithout(list, nil)
    copy[#copy + 1] = fn
    handlers[event] = copy
    return true
end
function A.off(event, fn)
    local list = handlers[event]
    if not list then return end
    list = copyWithout(list, fn)
    if #list == 0 then
        handlers[event] = nil
        bus:UnregisterEvent(event)
    else
        handlers[event] = list
    end
end
bus:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do list[i](event, ...) end
end)

---------------------------------------------------------------- internal messages
local listeners = {}
-- The start messages are remembered: the planner is loaded later (on demand), and its files
-- that listen for them are called at once, with what the message carried.
local STICKY = {DB_READY = true, LOGIN = true}
local fired = {}
function A.listen(msg, fn)
    local list = listeners[msg] or {}
    for i = 1, #list do if list[i] == fn then return end end
    local copy = copyWithout(list, nil)
    copy[#copy + 1] = fn
    listeners[msg] = copy
    if fired[msg] then fn(unpack(fired[msg])) end
end
function A.unlisten(msg, fn)
    local list = listeners[msg]
    if list then listeners[msg] = copyWithout(list, fn) end
end
function A.fire(msg, ...)
    if STICKY[msg] then fired[msg] = {...} end
    local list = listeners[msg]
    if not list then return end
    for i = 1, #list do list[i](...) end
end

---------------------------------------------------------------- scheduler
-- A.after(seconds, fn) and A.every(seconds, fn) return a handle for A.cancel.
-- The driving frame is shown only while something is scheduled.
local clock = CreateFrame("Frame")
clock:Hide()
local timers = {}
local function schedule(h)
    timers[#timers + 1] = h
    clock:Show()
    return h
end
function A.after(delay, fn)
    return schedule({at = GetTime() + (delay or 0), fn = fn})
end
function A.every(interval, fn)
    return schedule({at = GetTime() + interval, fn = fn, every = interval})
end
function A.cancel(h)
    if h then h.dead = true end
end
-- calls fn once, delay seconds after the last request: many triggers, one refresh
function A.debounce(delay, fn)
    local handle
    return function()
        if handle then handle.dead = true end
        handle = A.after(delay, function() handle = nil; fn() end)
    end
end
clock:SetScript("OnUpdate", function(self)
    local now = GetTime()
    local i = 1
    while i <= #timers do
        local h = timers[i]
        if h.dead then
            tremove(timers, i)
        elseif now >= h.at then
            if h.every then
                h.at = h.at + h.every
                if h.at <= now then h.at = now + h.every end
                i = i + 1
                h.fn(now)
            else
                tremove(timers, i)
                h.dead = true
                h.fn(now)
            end
        else
            i = i + 1
        end
    end
    if #timers == 0 then self:Hide() end
end)

-- Long loops are split over frames: work(step) is called until it returns true.
-- Each frame spends at most budgetMs milliseconds.
function A.job(work, budgetMs, onDone)
    local f = CreateFrame("Frame")
    local budget = budgetMs or 8
    local clockOk = type(debugprofilestop) == "function"
    f:SetScript("OnUpdate", function(self)
        -- GetTime only changes between frames, so the profiler clock bounds the slice
        local t0 = clockOk and debugprofilestop() or 0
        local n = 0
        repeat
            if work() then
                self:SetScript("OnUpdate", nil)
                if onDone then onDone() end
                return
            end
            n = n + 1
        until (clockOk and debugprofilestop() - t0 > budget) or (not clockOk and n >= 20)
    end)
    return f
end

---------------------------------------------------------------- options
-- Account-wide options in ArimArmoryDB.opt. Only explicit choices are stored and
-- every read is validated, so a damaged file can never break a window.
A.defaults = {
    style = "strict",       -- blizzard | strict
    scale = 100,            -- window scale, percent
    opacity = 85,           -- default background opacity, percent
    charButton = true,      -- button under the character window
    minimap = true,         -- button on the minimap
    minimapAngle = 200,     -- its place around the minimap, degrees
    compact = false,        -- narrow window: no 3D model
    gemQuality = 3,         -- gem picker: lowest quality shown
    model = true,           -- the 3D model in the middle of the window
    showHidden = false,     -- stats marked with the eye are shown anyway
    hideBonusWarn = false,  -- no warning sign (and no summary count) for a missed socket bonus
    itemNames = "full",     -- item names in the slot rows: full | short | off
    enchNames = "full",     -- enchant lines in the slot rows: full | short | off
    itemFont = nil,         -- item name font size; nil = the style's own
    enchFont = nil,         -- enchant line font size; nil = the style's own
    gemSize = nil,          -- gem icons in the slot rows, pixels; nil = default
    showKeys = true,        -- keystone gear in the item lists (only the levels the realm gives)
    sheet = true,           -- stats as the game's character window counts them (no hidden talent bonuses)
}
local enums = {
    style = {blizzard = true, strict = true},
    itemNames = {full = true, short = true, off = true},
    enchNames = {full = true, short = true, off = true},
}
local ranges = {
    scale = {70, 140, true}, opacity = {20, 100, true}, gemQuality = {0, 7, true}, minimapAngle = {0, 360},
    itemFont = {8, 16, true}, enchFont = {8, 16, true}, gemSize = {10, 24, true},
}
local bools = {charButton = true, minimap = true, compact = true, model = true, showHidden = true, hideBonusWarn = true,
    showKeys = true, sheet = true}

local function valid(key, v)
    if v == nil then return false end
    if enums[key] then return enums[key][v] == true end
    local r = ranges[key]
    if r then
        v = tonumber(v)
        return v ~= nil and v >= r[1] and v <= r[2] and (not r[3] or v % 1 == 0)
    end
    if bools[key] then return type(v) == "boolean" end
    return true
end

function A.opt(key)
    local stored = A.db and A.db.opt and A.db.opt[key]
    if stored ~= nil and valid(key, stored) then
        if ranges[key] then return tonumber(stored) end
        return stored
    end
    return A.defaults[key]
end

function A.setOpt(key, value)
    if not A.db then return end
    A.db.opt[key] = value
    A.fire("SETTINGS_CHANGED", key, value)
end

---------------------------------------------------------------- data on demand
-- The client tables (the planner's Data.lua) are built when first read and dropped again
-- when the addon has not been used for a while, so a closed window costs little memory.
-- A part is the source of its table (a string costs less than the compiled builder).
-- Local Sirus data corrections applied on each lazy load, including after idle.
-- Tailoring cloak embroidery procs have a +1 Spirit placeholder in the DBC.
-- Do not strip real static bonuses from other enchants that also proc.
local embroidery = {[3722]=true, [3728]=true, [3730]=true, [4116]=true, [4117]=true, [4118]=true}
function A.isEmbroidery(id) return embroidery[id] == true end
local built = {}
A.data = setmetatable({}, {__index = function(_, k)
    local v = built[k]
    if v == nil then
        local make = A.dataParts and A.dataParts[k]
        if not make then return nil end
        if type(make) == "string" then
            v = assert(loadstring(make, "=ArimArmory data " .. tostring(k)))()
        else
            v = make()
        end
        -- The spells behind a bonus "+40 к силе атаки" name the melee and the ranged part apart
        -- (auras 99 and 124), so the data holds both. In this addon ap is for both weapons, as
        -- on an item, and rap is what the ranged one gets besides: the same 40 must not be there twice.
        local function once(s)
            if s and s.ap and s.rap then
                local rest = s.rap - s.ap
                s.rap = rest ~= 0 and rest or nil
            end
        end
        if k == "ench" then for _, e in pairs(v) do once(e[2]) end end
        if k == "sets" then for _, s in pairs(v) do for _, b in ipairs(s[3]) do once(b[4]) end end end
        local delta = A.gemPatch and A.gemPatch[k]
        if delta then for id, value in pairs(delta) do v[id] = value end end
        if k == "ench" then
            for id in pairs(embroidery) do
                local e = v[id]
                if e and e[3] == "p" and e[2] and e[2].spi == 1 then e[2].spi = nil end
            end
        end
        built[k] = v
    end
    return v
end})

local IDLE = 120
local idleTimer
-- everything big goes: the client tables, the item index, every cache
function A.unload()
    if A.window and A.window:IsShown() then return end
    if InCombatLockdown() then A.on("PLAYER_REGEN_ENABLED", A.unloadAfterCombat) return end
    A.fire("UNLOAD")
    for k in pairs(built) do built[k] = nil end
    collectgarbage("collect")
    A.unloaded = true
end
function A.unloadAfterCombat()
    A.off("PLAYER_REGEN_ENABLED", A.unloadAfterCombat)
    A.unload()
end
function A.markUsed()
    A.unloaded = nil
    if idleTimer then A.cancel(idleTimer); idleTimer = nil end
end
function A.markIdle()
    if idleTimer then A.cancel(idleTimer) end
    idleTimer = A.after(IDLE, function() idleTimer = nil; A.unload() end)
end

---------------------------------------------------------------- saved data
-- ArimArmoryDB (account): options, window positions, hidden stats and the snapshots of
-- the characters for the comparison (chars, kept by Compare.lua).
-- ArimArmoryCharDB (character): presets, the draft that was open, last choices.
local function initDB()
    local db = type(ArimArmoryDB) == "table" and ArimArmoryDB or {}
    ArimArmoryDB = db
    if type(db.opt) ~= "table" then db.opt = {} end
    if type(db.pos) ~= "table" then db.pos = {} end
    if type(db.hiddenStats) ~= "table" then db.hiddenStats = {} end
    for _, k in ipairs({"favGems", "gemLock", "deltaMode", "hiddenGroups", "setClass"}) do
        if type(db[k]) ~= "table" then db[k] = {} end
    end
    -- 1.3.0 kept every click: a kind it hid by default (+25, +36, +40, Глаз химеры, ...) clicked
    -- back to hidden is no choice, or it would stay hidden against the progress for good (once)
    if not db.gemLockV2 then
        for _, k in ipairs({"t25", "t36", "t40", "jc2", "meta3", "old"}) do
            if db.gemLock[k] == true then db.gemLock[k] = nil end
        end
        db.gemLockV2 = true
    end
    A.db = db

    local cdb = type(ArimArmoryCharDB) == "table" and ArimArmoryCharDB or {}
    ArimArmoryCharDB = cdb
    if type(cdb.sets) ~= "table" then cdb.sets = {} end
    -- drop anything that is not a well-formed preset
    local clean = {}
    for _, s in ipairs(cdb.sets) do
        if type(s) == "table" and type(s.gear) == "table" and type(s.name) == "string" then
            clean[#clean + 1] = s
        end
    end
    cdb.sets = clean
    cdb.seq = tonumber(cdb.seq) or 0
    if type(cdb.current) == "table" and type(cdb.current.name) == "string" then cdb.current.name = A.fixTyped(cdb.current.name) end
    for _, s in ipairs(cdb.sets) do
        -- a name typed while the game took Russian letters for Latin ones
        s.name = A.fixTyped(s.name)
        s.id = tonumber(s.id) or 0
        if s.id <= 0 or s.id > cdb.seq then cdb.seq = cdb.seq + 1; s.id = cdb.seq end
    end
    A.cdb = cdb
end

---------------------------------------------------------------- formatting
-- Visible text uses only ASCII and Cyrillic: custom font packs remap other symbols
-- (dots, arrows, the approx sign) to wrong letters.
function A.round(x, digits)
    local m = 10 ^ (digits or 0)
    return floor((x or 0) * m + 0.5) / m
end

-- 1234 -> "1 234" ; 12.345 with digits 2 -> "12.35"
function A.num(x, digits)
    x = x or 0
    if digits and digits > 0 then
        local s = format("%." .. digits .. "f", x)
        s = s:gsub("(%..-)0+$", "%1"):gsub("%.$", "")
        return s
    end
    local n = floor(abs(x) + 0.5)
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
    return (x < 0 and n > 0 and "-" or "") .. out
end

-- signed: +12, -3.5 ; zero gives ""
function A.signed(x, digits)
    if not x or abs(x) < (digits and digits > 0 and 0.5 / 10 ^ digits or 0.5) then return "" end
    return (x > 0 and "+" or "-") .. A.num(abs(x), digits)
end

-- A.plural(3, "камень", "камня", "камней") -> "камня"
function A.plural(n, one, few, many)
    n = floor(abs(n or 0))
    local n10, n100 = n % 10, n % 100
    if n10 == 1 and n100 ~= 11 then return one end
    if n10 >= 2 and n10 <= 4 and (n100 < 12 or n100 > 14) then return few end
    return many
end

-- Cyrillic-aware lower case; ё counts as е. The client's own string.lower is left out: what it
-- does with Cyrillic depends on the system's code page.
local cyrLower = {["\208\129"] = "\208\181", ["\209\145"] = "\208\181"}
for b = 144, 159 do cyrLower["\208" .. string.char(b)] = "\208" .. string.char(b + 32) end
for b = 160, 175 do cyrLower["\208" .. string.char(b)] = "\209" .. string.char(b - 32) end
local latLower = {}
for b = 65, 90 do latLower[string.char(b)] = string.char(b + 32) end
function A.lower(s)
    return (tostring(s or ""):gsub("[A-Z]", latLower):gsub("[\208\209][\128-\191]", cyrLower))
end

-- Text typed into the game's boxes. On some systems (Wine on a Mac, a Windows without the
-- Russian code page) a Russian letter comes as the Latin one of the same byte: "Òåñò" for
-- "Тест". Such letters are put back; a text with real Cyrillic is left as it is.
function A.fixTyped(s)
    s = tostring(s or "")
    if not s:find("\195[\128-\191]") or s:find("[\208\209][\128-\191]") then return s end
    s = s:gsub("\195([\128-\191])", function(c)
        local b = c:byte()
        return b < 176 and "\208" .. string.char(b + 16) or "\209" .. string.char(b - 48)
    end)
    return (s:gsub("\194\168", "\208\129"):gsub("\194\184", "\209\145"))
end
-- The same keys on the Russian layout: "ikzgf" is "шляпа" typed with the Latin one on. Used by
-- the searches only, beside the word as it is. nil: no Latin letter in it.
local ruKey = {}
do
    local lat = "qwertyuiop[]asdfghjkl;'zxcvbnm,.`{}:\"<>~"
    local rus = "йцукенгшщзхъфывапролджэячсмитьбюехъжэбюе"
    local i = 0
    for ch in rus:gmatch("[\208\209][\128-\191]") do i = i + 1; ruKey[lat:sub(i, i)] = ch end
end
function A.otherLayout(w)
    if not w:find("[a-z]") or w:find("[\208\209]") then return nil end
    return (w:gsub(".", ruKey))
end
-- what the game gave instead of the letters: question marks only
function A.lostLetters(s) return s ~= nil and s:find("%?%?") ~= nil and s:find("^[%? ]+$") ~= nil end

-- Search words of a text box, lower case and without the Russian word ending, so
-- "мягкий" also finds "Мягкое Око дракона" and "черные" finds "черный". Longer
-- endings first; at least three letters stay (a Cyrillic letter is two bytes).
local ENDINGS = {"ыми", "ими", "ого", "его", "ому", "ему", "ий", "ый", "ой", "ая", "яя", "ое", "ее", "ие", "ые",
    "ую", "юю", "ых", "их", "ым", "им", "ом", "ем", "ам", "ям", "ах", "ях", "а", "я", "ы", "и", "о", "е", "у", "ю", "ь", "й"}
local function stem(w)
    for _, e in ipairs(ENDINGS) do
        if #w - #e >= 6 and w:sub(-#e) == e then return w:sub(1, -#e - 1) end
    end
    return w
end
-- alt[i]: the i-th word as if it was typed on the Russian layout; whole[i]: the words with
-- their endings (what is compared with the names of slots, difficulties and the like)
function A.searchWords(text)
    local out = {alt = {}, whole = {}}
    for w in A.lower(A.fixTyped(text)):gmatch("[^ \t\r\n]+") do
        local n, other = #out + 1, A.otherLayout(w)
        out[n], out.whole[n] = stem(w), other or w
        out.alt[n] = other and stem(other) or nil
    end
    return out[1] and out or nil
end
-- every search word is found in one of the texts
function A.searchHit(words, a, b)
    a, b = A.lower(a), b and A.lower(b) or ""
    for i, w in ipairs(words) do
        if not a:find(w, 1, true) and not b:find(w, 1, true) then
            local other = words.alt and words.alt[i]
            if not other or not (a:find(other, 1, true) or b:find(other, 1, true)) then return false end
        end
    end
    return true
end

-- the text without colour codes and textures
function A.plain(s)
    s = tostring(s or "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1")
    return s
end

function A.classHex(token)
    local colors = CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS
    local c = token and colors and colors[token]
    if not c then return "ffffff" end
    return format("%02x%02x%02x", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5))
end

-- item quality colour as "rrggbb"
local qualityHex = {[0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "e6cc80"}
function A.qualityHex(q)
    return qualityHex[tonumber(q) or 1] or "ffffff"
end

function A.print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd36bArim Armory|r  " .. tostring(msg))
end

function A.class()
    local _, token = UnitClass("player")
    return token or "WARRIOR"
end

---------------------------------------------------------------- window positions
-- Positions are kept as the frame's top centre relative to the screen centre,
-- in UIParent units, so they survive scale changes.
function A.anchor(f, x, top)
    f:ClearAllPoints()
    local scale = f:GetScale()
    f:SetPoint("TOP", UIParent, "CENTER", x / scale, top / scale)
end
function A.savePos(f, key)
    local scale = f:GetScale()
    local x = f:GetCenter() * scale - UIParent:GetWidth() / 2
    local top = f:GetTop() * scale - UIParent:GetHeight() / 2
    if A.db then A.db.pos[key] = {A.round(x, 1), A.round(top, 1)} end
    A.anchor(f, x, top)
end
function A.restorePos(f, key, x, top)
    local p = A.db and A.db.pos[key]
    if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) then
        A.anchor(f, p[1], p[2])
        return true
    end
    A.anchor(f, x or 0, top or 0)
    return false
end
function A.resetPos(key)
    if A.db then A.db.pos[key] = nil end
end
function A.drag(handle, f, key)
    f:SetMovable(true)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        f.dragging = true
        f:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        if not f.dragging then return end
        f.dragging = nil
        f:StopMovingOrSizing()
        A.savePos(f, key)
    end)
end

---------------------------------------------------------------- appearance
-- SetScale alone moves a frame: its anchor offsets count in its own units. The
-- offsets are converted, so the anchored point (the top centre of a window) keeps
-- its place on screen and the saved position stays true.
function A.rescale(f, scale)
    local old = f:GetScale()
    if abs(old - scale) < .001 then return end
    local points = {}
    for i = 1, f:GetNumPoints() do points[i] = {f:GetPoint(i)} end
    f:SetScale(scale)
    if not points[1] then return end
    f:ClearAllPoints()
    local k = old / scale
    for _, p in ipairs(points) do f:SetPoint(p[1], p[2] or UIParent, p[3], (p[4] or 0) * k, (p[5] or 0) * k) end
end

A.panels = {}
-- f.fixedScale: only the panel's owner rescales it (the settings must not change
-- size under the cursor while the scale slider is held)
function A.registerPanel(f)
    A.panels[#A.panels + 1] = f
    -- windows are built on first use, after login: they take the scale before being placed
    if not f.fixedScale then A.rescale(f, A.opt("scale") / 100) end
    return f
end
-- onlyAlpha: the background opacity changed and nothing else (the slider sends a
-- step per notch, the whole addon is not re-skinned for each)
local lastStyle
function A.applyAppearance(onlyAlpha)
    if not A.setTheme then return end
    local style = A.opt("style")
    local alpha, scale = A.opt("opacity") / 100, A.opt("scale") / 100
    if onlyAlpha and A.theme and style == lastStyle then
        local t = A.theme
        local r, g, b = 1, 1, 1
        if t.bgColor then r, g, b = A.rgb(t.bgColor) end
        for _, f in ipairs(A.panels) do
            -- small panels on top of the window (settings) stay solid to stay readable
            f.opacity = f.solid and 1 or alpha
            if f.SetBackdropColor then f:SetBackdropColor(r, g, b, f.opacity) end
        end
        return
    end
    local t = A.setTheme(style)
    lastStyle = style
    for _, f in ipairs(A.panels) do
        f.opacity = f.solid and 1 or alpha
        if not f.fixedScale then A.rescale(f, scale) end
        f:paint(t)
    end
    A.fire("THEME_CHANGED", t)
end
-- the scale changed and nothing else: the windows are resized in place, not re-skinned
function A.applyScale()
    local scale = A.opt("scale") / 100
    for _, f in ipairs(A.panels) do
        if not f.fixedScale then A.rescale(f, scale) end
    end
    A.fire("SCALE_CHANGED", scale)
end

---------------------------------------------------------------- start
A.on("ADDON_LOADED", function(_, name)
    if name ~= addon then return end
    initDB()
    A.fire("DB_READY")
end)
A.on("PLAYER_LOGIN", function()
    A.applyAppearance()
    A.fire("LOGIN")
end)

-- key binding labels (Bindings.xml)
BINDING_HEADER_ARIMARMORY = "Arim Armory"
BINDING_NAME_ARIMARMORY_TOGGLE = "Открыть или закрыть окно"

SLASH_ARIMARMORY1 = "/armory"
SLASH_ARIMARMORY2 = "/aa"
SLASH_ARIMARMORY3 = "/арсенал"
SlashCmdList["ARIMARMORY"] = function(msg)
    msg = A.lower(msg or ""):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    if msg == "reset" then
        A.resetPos("main"); A.resetPos("picker")
        if A.window then A.restorePos(A.window, "main", 0, 300) end
        A.print("Положение окон сброшено.")
    elseif msg == "help" or msg == "?" then
        A.print("/armory - окно, /armory reset - вернуть окно на место, /armory equip <имя> - надеть набор")
        A.print("/aa content обновляет каталог мира. /aa retry повторяет осмотр открытого набора.")
    elseif msg == "content" or msg == "контент" then
        if A.loadPlanner and A.loadPlanner() and A.items then A.items.contentStatus() end
    elseif msg == "retry" then
        if A.loadPlanner and A.loadPlanner() and A.inspectAgain then A.inspectAgain() end
    elseif msg:find("^debug") then
        if A.debugDump then A.debugDump(tonumber(msg:match("(%d+)"))) end
    elseif msg:find("^equip ") then
        local name = msg:sub(7)
        -- the sets live in the planner: it is loaded for this
        if A.loadPlanner and A.loadPlanner() and A.presets then A.presets.equipByName(name) end
    else
        if A.toggle then A.toggle() end
    end
end
