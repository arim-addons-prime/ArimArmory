local _, A = ...
-- Sharing a set in the chat, the way WeakAuras are shared. "Поделиться в чат" puts the plain
-- text "[Arim Armory: name]" into the chat (the server strips links it does not know), every
-- client with the addon shows that text as a purple link, and a click on it asks the sender's
-- addon for the set: its export string comes back in whispered addon messages and is saved
-- as "name (sender)". Only the sets shared in the last day are given out, never the others.
-- Sharing runs from the start (the chat links, the answers to other players), the sets and
-- the talents are the planner's: reading either loads it first.
local function lazy(key)
    return setmetatable({}, {__index = function(_, k)
        if not A[key] and A.loadPlanner then A.loadPlanner() end
        local t = A[key]
        return t and t[k]
    end})
end
local presets, talents = lazy("presets"), lazy("talents")
local share = {}
A.share = share

local format, tonumber, tostring, type, pairs, ipairs, floor, min = string.format, tonumber, tostring, type, pairs, ipairs, math.floor, math.min

local PREFIX = "ArimArmory"
local TAG = "Arim Armory: "
-- Sirus FrameXML opens nothing for a BNplayer link without a name, so a click on ours
-- reaches the hook below without an error or an empty tooltip (WeakAuras and DBM do the same)
local LINK = "BNplayer::arimarmory:"
local CHUNK = 200           -- data bytes per message: with the prefix and the header well under 255
local MAX_TEXT = 4000       -- a set string is 1-2 KB; the import box takes 4000
local MAX_PARTS = 24
local MAX_NAME = 60         -- longer text in brackets is not a set name
local KEEP = 24 * 3600      -- a shared set is given out for a day
local MAX_SHARED = 10
local GAP = 0.3             -- seconds between our messages when there is no ChatThrottleLib
local WAIT_FIRST, WAIT_NEXT, WAIT_ALL = 10, 15, 90
local MAX_SENDS = 3         -- transfers at once; more requesters hear "busy"
local MAX_ASKS = 3          -- our own requests at once
share.PREFIX, share.LINK, share.TAG = PREFIX, LINK, TAG

---------------------------------------------------------------- names
-- the text cut to n bytes without half a letter at the end
local function cut(s, n)
    s = tostring(s or ""):sub(1, n)
    local i = #s
    while i > 0 and s:byte(i) >= 128 and s:byte(i) < 192 do i = i - 1 end
    local lead = i > 0 and s:byte(i) or 0
    if lead >= 192 then
        local need = lead >= 240 and 4 or lead >= 224 and 3 or 2
        if #s - i + 1 < need then s = s:sub(1, i - 1) end
    end
    return s
end
share.cut = cut

-- the name as the chat carries it: no brackets, no pipes, no braces (the chat frame turns
-- {череп} into a texture, inside the link too, and the link breaks)
function share.nameOf(name)
    local n = cut((presets.cleanName(name):gsub("[%[%]{}]", "")), 48):gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
    return n ~= "" and n or "Набор"
end
function share.token(name) return "[" .. TAG .. share.nameOf(name) .. "]" end

local function low(s) return A.lower(s or "") end
local function isMe(name) return low(name) == low(UnitName("player")) end

---------------------------------------------------------------- what was shared
-- A.cdb.shared[lower name] = {name, text = export string, t = time()}; read with care,
-- it comes from the saved file
local function store()
    local c = A.cdb
    if not c then return nil end
    if type(c.shared) ~= "table" then c.shared = {} end
    local now = time()
    for k, e in pairs(c.shared) do
        -- a time stored as text would break the comparisons below
        local t = type(e) == "table" and tonumber(e.t)
        if not t or type(e.text) ~= "string" or type(e.name) ~= "string" or now - t > KEEP or t > now + 60 then
            c.shared[k] = nil
        else
            e.t = t
        end
    end
    return c.shared
end
share.store = store

local function remember(name, text)
    local s = store()
    if not s then return end
    s[low(name)] = {name = name, text = text, t = time()}
    while true do
        local n, oldK, oldT = 0, nil, nil
        for k, e in pairs(s) do
            n = n + 1
            if not oldT or e.t < oldT then oldK, oldT = k, e.t end
        end
        if n <= MAX_SHARED then break end
        s[oldK] = nil
    end
end

local hinted
-- the plan on screen goes into the chat as plain text
function share.insertLink(plan)
    plan = plan or (A.state and A.state.plan)
    if not plan or not A.cdb then return end
    local name = share.nameOf(plan.name)
    local text = presets.export(plan)
    if #text > MAX_TEXT then A.print("Набор слишком большой, чтобы передать его через чат.") return end
    remember(name, text)
    A.linkToChat("[" .. TAG .. name .. "]")
    if not hinted then
        hinted = true
        A.print("Ссылка на «" .. name .. "» вставлена в чат. Игроки с Arim Armory получат набор щелчком по ней, " ..
            "пока вы в игре (ссылка живет сутки).")
    end
end

---------------------------------------------------------------- sending
-- through ChatThrottleLib when another addon brought it (it shares the bandwidth with
-- them), else one message every GAP seconds
-- done: called once the message has left (or was dropped)
local queue, pumping = {}, false
local function pump()
    local m = table.remove(queue, 1)
    if not m then pumping = false return end
    pcall(SendAddonMessage, PREFIX, m[1], "WHISPER", m[2])
    if m[3] then m[3]() end
    A.after(GAP, pump)
end
local function send(msg, to, done)
    local ctl = _G.ChatThrottleLib
    if type(ctl) == "table" and type(ctl.SendAddonMessage) == "function" then
        if not pcall(ctl.SendAddonMessage, ctl, "NORMAL", PREFIX, msg, "WHISPER", to, PREFIX .. to, done) and done then done() end
        return
    end
    if not SendAddonMessage or #queue >= 200 then if done then done() end return end
    queue[#queue + 1] = {msg, to, done}
    if not pumping then pumping = true; pump() end
end
share.send = send

-- pieces of at most size bytes, never cut inside a letter
local function split(text, size)
    local out, i = {}, 1
    while i <= #text do
        local j = min(#text, i + size - 1)
        while j > i and j < #text do
            local b = text:byte(j + 1)
            if b < 128 or b >= 192 then break end
            j = j - 1
        end
        out[#out + 1] = text:sub(i, j)
        i = j + 1
    end
    return out
end
share.split = split

-- requester (lower case) -> when his transfer is over; and when he last asked
local sending, asked = {}, {}
local function answer(msg, sender)
    local id, name = msg:match("^Q;(%d+);(.+)$")
    if not id or #id > 6 or #name > MAX_NAME then return end
    local who, now = low(sender), GetTime()
    -- a flood of questions is not answered message for message
    if asked[who] and now - asked[who] < 0.2 then return end
    asked[who] = now
    local busy = 0
    for k, t in pairs(sending) do if t > now then busy = busy + 1 else sending[k] = nil end end
    for k, t in pairs(asked) do if now - t > 60 then asked[k] = nil end end
    local s = store()
    local e = s and s[low(name)]
    if not e then send("N;" .. id, sender) return end
    -- one transfer per requester, a few at once
    if busy >= MAX_SENDS or (sending[who] and sending[who] > now) then send("B;" .. id, sender) return end
    local parts = split(e.text, CHUNK)
    -- his transfer is over when the last part has left; a minute at most
    local mark = now + 60
    sending[who] = mark
    local function done() if sending[who] == mark then sending[who] = nil end end
    send("A;" .. id .. ";" .. #parts, sender)
    for i, p in ipairs(parts) do send(format("D;%s;%d;%d;%s", id, i, #parts, p), sender, i == #parts and done or nil) end
    if not isMe(sender) then A.print("«" .. e.name .. "» отправлен игроку " .. sender .. ".") end
end

---------------------------------------------------------------- receiving
-- every number in the place it may take: a stranger's string is not trusted
local function num(v, signed)
    v = tonumber(v) or 0
    if v ~= v or v > 2147483647 or v < (signed and -2147483648 or 0) then return 0 end
    return floor(v)
end
-- The one check of a set that came as text - a chat link or a string pasted into the import
-- box: every number in its place, only slots there are, and no item in a slot the game
-- would not put it in (where the item is known already: a string made by hand or damaged).
-- Returns how many items are left and how many were dropped for the wrong slot.
local function sanitize(plan)
    local n, dropped = 0, 0
    local defs, items = A.slotDef, A.items
    if type(plan.gear) ~= "table" then plan.gear = {} end
    for slot, e in pairs(plan.gear) do
        local id = type(e) == "table" and num(e.id) or 0
        local def = defs and defs[slot]
        if id <= 0 or (defs and not def) then
            plan.gear[slot] = nil
        else
            e.id, e.ench, e.suffix, e.unique = id, num(e.ench), num(e.suffix, true), num(e.unique, true)
            e.lvl = num(e.lvl)
            if type(e.gems) ~= "table" then e.gems = {} end
            for i = 1, 4 do e.gems[i] = num(e.gems[i]) end
            if e.gemItems ~= nil and type(e.gemItems) ~= "table" then e.gemItems = nil end
            if e.gemItems then
                for i = 1, 4 do local v = num(e.gemItems[i]); e.gemItems[i] = v > 0 and v or nil end
            end
            -- the added socket only where there is one to add
            if e.extra ~= nil then e.extra = (e.extra == true and (not def or def.extra)) and true or nil end
            local inv
            if def and items and items.info then inv = select(6, items.info(id)) end
            if def and inv and inv > 0 and not def.accept[inv] then
                plan.gear[slot] = nil
                dropped = dropped + 1
            else
                n = n + 1
            end
        end
    end
    local g = plan.talents and plan.talents.glyphs
    if g then for i = 1, 6 do g[i] = num(g[i]) end end
    return n, dropped
end
share.sanitize = sanitize

local function same(s, plan)
    return presets.export({name = "x", gear = s.gear, talents = s.talents, class = s.class})
        == presets.export({name = "x", gear = plan.gear, talents = plan.talents})
end

-- opens the window with fn, after asking when the plan on screen holds unsaved changes
local function show(fn, name)
    A.open()
    -- the planner's own guard: the same question as everywhere a plan is replaced
    if A.guard then A.guard(fn) return end
    local p = A.state and A.state.plan
    if p and p.dirty then
        A.confirm("«" .. p.name .. "» не сохранен", fn, "Не сохранять", "Отмена")
    else
        fn()
    end
end

-- from: who sent it; nil for one's own link (the set as it was shared, opened unsaved)
local function deliver(text, name, from)
    if #text > MAX_TEXT or not text:find("^AA%d;") then A.print("«" .. name .. "»: это не набор Arim Armory.") return end
    local plan, err, warn = presets.import(text)
    if not plan then A.print("«" .. name .. "»: " .. tostring(err)) return end
    local left, dropped = sanitize(plan)
    if left == 0 and not plan.talents then A.print("«" .. name .. "»: набор пуст.") return end
    if dropped > 0 then
        warn = (warn and (warn .. " ") or "") .. "Пропущено вещей не для своего слота: " .. dropped .. "."
    end
    -- as with an imported string: another class's set counts with this character's talents
    plan.talents = plan.talents or talents.capture()
    if not from then
        plan.name, plan.source, plan.dirty = name, "draft", true
        show(function()
            A.setPlan(plan, "открыт набор по ссылке")
            A.print("Ваш набор «" .. name .. "» открыт таким, каким вы им поделились." .. (warn and (" " .. warn) or ""))
        end, name)
        return
    end
    local suffix = " (" .. cut(from, 24) .. ")"
    local full = cut(name, 48 - #suffix) .. suffix
    -- the same set clicked again opens the saved copy instead of making another, also the
    -- "name (sender) 2" saved when the sender changed the set and shared it again
    local base, s = low(full), nil
    for _, p in ipairs(presets.list()) do
        local n = low(p.name)
        if (n == base or (n:sub(1, #base + 1) == base .. " " and n:sub(#base + 2):find("^%d+$"))) and same(p, plan) then
            s = p
            break
        end
    end
    s = s or presets.create(plan, full)
    A.print("Набор «" .. s.name .. "» от " .. from .. " сохранен." .. (warn and (" " .. warn) or "")
        .. " Баффы, профессии и расовая способность при расчете - ваши: ссылка их не передает.")
    if InCombatLockdown() then A.print("Он в списке наборов: откройте окно после боя.") return end
    show(function() A.loadPreset(s.id) end, s.name)
end

-- our requests: id -> {id, from, name, key, parts, got, n, size, started, timer}
local pending, seq = {}, time() % 50000
share.pending = pending
local function finish(r, msg)
    pending[r.id] = nil
    if r.timer then A.cancel(r.timer); r.timer = nil end
    if msg then A.print("«" .. r.name .. "»: " .. msg) end
end
local function wait(r, secs)
    if r.timer then A.cancel(r.timer) end
    r.timer = A.after(secs, function()
        r.timer = nil
        if pending[r.id] == r then finish(r, r.from .. " не отвечает: не в сети, нет Arim Armory или другая фракция.") end
    end)
end

function share.request(sender, name)
    if not A.cdb or type(sender) ~= "string" or type(name) ~= "string" or #name > MAX_NAME then return end
    -- one's own link opens at once; with Ctrl it goes through the server (to check the way)
    if isMe(sender) and not (IsControlKeyDown and IsControlKeyDown()) then
        local s = store()
        local e = s and s[low(name)]
        if not e then A.print("Ссылка на «" .. name .. "» устарела: поделитесь набором еще раз.") return end
        deliver(e.text, e.name, nil)
        return
    end
    local key = low(sender) .. "\n" .. low(name)
    local n = 0
    for _, r in pairs(pending) do
        n = n + 1
        if r.key == key then A.print("«" .. name .. "» уже запрошен у " .. sender .. ", ждите.") return end
    end
    if n >= MAX_ASKS then A.print("Уже идет " .. n .. " " .. A.plural(n, "запрос", "запроса", "запросов") .. ", подождите.") return end
    seq = seq % 99999 + 1
    local r = {id = seq, from = sender, name = name, key = key, parts = {}, got = 0, size = 0, started = GetTime()}
    pending[seq] = r
    wait(r, WAIT_FIRST)
    send("Q;" .. seq .. ";" .. name, sender)
    A.print("Запрашиваю «" .. name .. "» у " .. sender .. "...")
end

function share.onMessage(prefix, msg, channel, sender)
    if prefix ~= PREFIX or type(msg) ~= "string" or type(sender) ~= "string" or channel ~= "WHISPER" then return end
    local kind = msg:sub(1, 2)
    if kind == "Q;" then answer(msg, sender) return end
    -- only answers to a request of ours, from the one it was sent to
    local r = pending[tonumber(msg:match("^%u;(%d+)") or "")]
    if not r or low(r.from) ~= low(sender) then return end
    -- the whole transfer has a limit: a sender that only keeps saying "A" does not hold a request
    if GetTime() - r.started > WAIT_ALL then finish(r, "передача заняла слишком много времени.") return end
    if kind == "N;" then finish(r, "у " .. r.from .. " нет такого набора: ссылка устарела.") return end
    if kind == "B;" then finish(r, r.from .. " сейчас занят отправкой наборов, попробуйте через минуту.") return end
    if kind == "A;" then wait(r, WAIT_NEXT) return end
    if kind ~= "D;" then return end
    local i, n, data = msg:match("^D;%d+;(%d+);(%d+);(.*)$")
    i, n = tonumber(i), tonumber(n)
    if not i or not n or n < 1 or n > MAX_PARTS or i < 1 or i > n or (r.n and r.n ~= n) then
        finish(r, "набор пришел поврежденным.") return
    end
    r.n = n
    if not r.parts[i] then r.parts[i], r.got, r.size = data, r.got + 1, r.size + #data end
    if r.size > MAX_TEXT then finish(r, "набор слишком большой.") return end
    if r.got < n then wait(r, WAIT_NEXT) return end
    finish(r)
    deliver(table.concat(r.parts, "", 1, n), r.name, r.from)
end
A.on("CHAT_MSG_ADDON", function(_, ...) share.onMessage(...) end)

-- the server says at once when the player is not online
A.on("CHAT_MSG_SYSTEM", function(_, msg)
    if type(msg) ~= "string" or type(ERR_CHAT_PLAYER_NOT_FOUND_S) ~= "string" then return end
    for _, r in pairs(pending) do
        if GetTime() - r.started < WAIT_FIRST and msg == format(ERR_CHAT_PLAYER_NOT_FOUND_S, r.from) then
            finish(r, r.from .. " не в сети.")
        end
    end
end)

---------------------------------------------------------------- the link in the chat
local function linkOf(sender, name)
    return "|cffa335ee|H" .. LINK .. sender .. ":" .. name .. "|h[" .. TAG .. name .. "]|h|r"
end

-- chat filter: the plain text becomes our link; every other argument passes unchanged
function share.filter(_, event, msg, author, ...)
    if type(msg) ~= "string" or not msg:find(TAG, 1, true) or msg:find(LINK, 1, true) then return false end
    -- a whisper we sent is shown with the name of whom it went to
    local sender = event == "CHAT_MSG_WHISPER_INFORM" and UnitName("player") or author
    if type(sender) ~= "string" or sender == "" or sender:find("[:|]") then return false end
    -- a hand-typed name with braces stays text: its icon tag would land inside the link
    local out = msg:gsub("%[" .. TAG .. "([^%[%]|{}]+)%]", function(name)
        name = name:gsub("^[ \t\r\n]+", ""):gsub("[ \t\r\n]+$", "")
        if name ~= "" and #name <= MAX_NAME then return linkOf(sender, name) end
    end)
    if out == msg then return false end
    return false, out, author, ...
end

function share.onLink(link)
    if type(link) ~= "string" or link:sub(1, #LINK) ~= LINK then return end
    local sender, name = link:sub(#LINK + 1):match("^([^:]+):(.+)$")
    if not sender then return end
    if IsModifiedClick and IsModifiedClick("CHATLINK") then
        -- Shift: one's own link goes into the chat again; another's is his to give
        local s = isMe(sender) and store()
        local e = s and s[low(name)]
        if e then
            e.t = time()
            A.linkToChat("[" .. TAG .. e.name .. "]")
        elseif isMe(sender) then
            A.print("Ссылка на «" .. name .. "» устарела: поделитесь набором еще раз из меню набора.")
        else
            A.print("Это набор игрока " .. sender .. ". Получите его щелчком и поделитесь им сами из меню набора.")
        end
        return
    end
    share.request(sender, name)
end

if ChatFrame_AddMessageEventFilter then
    for _, e in ipairs({"SAY", "YELL", "PARTY", "PARTY_LEADER", "RAID", "RAID_LEADER", "RAID_WARNING", "GUILD", "OFFICER",
        "WHISPER", "WHISPER_INFORM", "CHANNEL", "BATTLEGROUND", "BATTLEGROUND_LEADER"}) do
        ChatFrame_AddMessageEventFilter("CHAT_MSG_" .. e, share.filter)
    end
end
if hooksecurefunc and SetItemRef then
    hooksecurefunc("SetItemRef", function(link) share.onLink(link) end)
end
