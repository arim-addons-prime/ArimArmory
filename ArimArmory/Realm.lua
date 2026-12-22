local A = ArimArmory
-- Only links obtained from the client in a real inventory, loot or trade window
-- are evidence. A query, a tooltip on a hyperlink and a plan are never evidence.
local R = {}
A.realm = R
local records, key, size, bySession, queued = nil, nil, 0, {}, {}
local LIMIT, AGE = 4096, 60 * 86400
local stage
local function readStage()
    local svc = rawget(_G, "C_Service")
    local value = svc and svc.GetRealmStage and tonumber(svc.GetRealmStage())
    return value and value > 0 and value or nil
end
local function realmKey()
    local svc = rawget(_G, "C_Service")
    local id = svc and svc.GetRealmID and svc.GetRealmID()
    if not svc and GetServerID then id = GetServerID() end
    if tonumber(id) and tonumber(id) > 0 then return "id:" .. tonumber(id) end
    local name = GetRealmName and GetRealmName()
    if name and name ~= "" then return "name:" .. name end
end
function R.current()
    if records then return records, key end
    if not A.db then return end
    key = realmKey()
    if not key then return end
    if type(A.db.realmDrops) ~= "table" then A.db.realmDrops = {} end
    local all = A.db.realmDrops
    if type(all[key]) ~= "table" then all[key] = {} end
    records, size, stage = all[key], 0, readStage()
    local t = time()
    for id, v in pairs(records) do
        if type(id) ~= "number" or type(v) ~= "table" or type(v.t) ~= "number"
            or v.t < t - AGE or v.t > t + 86400 or size >= LIMIT then records[id] = nil
        else
            if stage and v.stage and v.stage ~= stage then v.e = nil end
            size = size + 1
        end
    end
    return records, key
end
function R.has(id)
    local r = R.current()
    return r and r[id] ~= nil or false
end
local notify = A.debounce(.2, function()
    local changes = queued
    queued = {}
    A.fire("REALM_ITEMS", changes)
end)
local function remember(id, source, ench)
    if not id then return end
    local c = rawget(_G, "ItemsCache")
    c = c and c[id]
    if not c then return end
    local gem = c[6] == 3
    if not gem and not ((c[6] == 2 or c[6] == 4) and (c[9] or 0) > 0
        and (c[4] or 0) >= 200 and (c[3] or 0) >= 4) then return end
    if gem and (c[3] or 0) < 3 then return end
    local r = R.current()
    if not r then return end
    local old = r[id]
    if old and bySession[id] and (not ench or old.e == ench) then return end
    if not old then
        if size >= LIMIT then
            local oldest
            for k, v in pairs(r) do if not oldest or v.t < r[oldest].t then oldest = k end end
            if oldest then r[oldest], bySession[oldest] = nil, nil end
        else size = size + 1 end
    end
    local changed = not old or (ench and old.e ~= ench)
    r[id] = {t = time(), e = ench or (old and old.e), src = source, stage = stage}
    bySession[id] = true
    if changed then queued[id] = true; notify() end
end
-- Sirus can send its numeric realm ID and content stage after PLAYER_LOGIN.
-- Move only this session's links from the temporary name key. Never carry a
-- gem's numerical version from an earlier known content stage.
function R.sync()
    if not records then R.current(); return end
    local newKey, newStage = realmKey(), readStage()
    if not newKey or (newKey == key and (not newStage or stage == newStage)) then return end
    if key:match("^id:") and not newKey:match("^id:") then return end
    local old, previous, used = records, key, bySession
    records, bySession, queued = nil, {}, {}
    R.current()
    if previous:match("^name:") and newKey:match("^id:") then
        for id in pairs(used) do
            local v = old[id]
            if v then remember(id, v.src, v.e) end
        end
    end
    A.fire("REALM_STAGE")
end
function R.stage() return stage end
function R.link(link, source, entry)
    if type(link) ~= "string" then return end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    remember(id, source)
    if entry and entry.gemItems then
        for i = 1, 4 do
            if entry.gemItems[i] and (entry.gems[i] or 0) > 0 then
                remember(entry.gemItems[i], "socket", entry.gems[i])
            end
        end
    end
end
-- Read ordinary character / inspect windows even if the heavy planner has
-- never been opened. Never start an inspection or use an appearance as a link.
local function capture(unit)
    if not GetInventoryItemLink or not UnitExists(unit) then return end
    for slot = 1, 19 do
        local link = GetInventoryItemLink(unit, slot)
        if link then
            R.link(link, "equipped")
            if GetItemGem then
                local gems = {link:match("item:%d+:%d*:(%d+):(%d+):(%d+):(%d+)")}
                for i = 1, #gems do
                    local e = tonumber(gems[i])
                    if e and e > 0 then
                        local _, gem = GetItemGem(link, i)
                        if gem then remember(tonumber(gem:match("item:(%d+)")), "socket", e) end
                    end
                end
            end
        end
    end
end
local stock = A.debounce(.15, function()
    local f = rawget(_G, "InspectFrame")
    if f and f:IsShown() and f.unit and A.inspectState and A.inspectState.guid
        and UnitGUID(f.unit) == A.inspectState.guid then capture(f.unit) end
end)
A.listen("INSPECT_TALENTS", stock)
A.on("PLAYER_EQUIPMENT_CHANGED", A.debounce(.35, function() capture("player") end))
A.on("UNIT_INVENTORY_CHANGED", function(_, unit)
    if unit and unit ~= "player" and A.inspectState and A.inspectState.guid
        and UnitGUID(unit) == A.inspectState.guid then stock() end
end)
-- No market queries, whispers or inventory actions. Read only the current page.
local function visible(getCount, getLink, source, arg)
    if not getCount or not getLink then return end
    local n
    if arg then n = getCount(arg) else n = getCount() end
    for i = 1, math.min(tonumber(n) or 0, 500) do
        local link
        if arg then link = getLink(arg, i) else link = getLink(i) end
        R.link(link, source)
    end
end
function R.bags()
    for bag = 0, 4 do visible(GetContainerNumSlots, GetContainerItemLink, "bag", bag) end
end
local function merchant() visible(GetMerchantNumItems, GetMerchantItemLink, "merchant") end
local function loot() visible(GetNumLootItems, GetLootSlotLink, "loot") end
local function market() visible(GetNumAuctionItems, GetAuctionItemLink, "auction", "list") end
local function recipes()
    if not GetNumTradeSkills or not GetTradeSkillItemLink then return end
    for i = 1, math.min(GetNumTradeSkills() or 0, 500) do
        local _, kind
        if GetTradeSkillInfo then _, kind = GetTradeSkillInfo(i) end
        if kind ~= "header" and kind ~= "subheader" then R.link(GetTradeSkillItemLink(i), "recipe") end
    end
end
local service = CreateFrame("Frame")
if service.RegisterCustomEvent and pcall(service.RegisterCustomEvent, service, "SERVICE_DATA_UPDATE") then
    service:SetScript("OnEvent", function() R.sync() end)
end
A.listen("LOGIN", function()
    R.current()
    A.after(1, function() R.sync(); R.bags(); capture("player") end)
end)
A.on("BAG_UPDATE", A.debounce(.6, R.bags))
A.on("MERCHANT_SHOW", merchant)
A.on("MERCHANT_UPDATE", A.debounce(.2, merchant))
A.on("LOOT_OPENED", loot)
A.on("AUCTION_ITEM_LIST_UPDATE", market)
A.on("TRADE_SKILL_UPDATE", A.debounce(.25, recipes))
