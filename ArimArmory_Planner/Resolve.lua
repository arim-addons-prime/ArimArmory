local A = ArimArmory
local items = A.items
local R = {}
A.resolve = R
local slotTips, lastItems, hints = {}, {}, {}
local lastAsk, nextBatch = -100, -100
local BATCH, MAX_WARM, SLOT_LIMIT = 4, 96, 64
local localeField = GetLocale() == "ruRU" and 2 or 1
-- GetInventoryItemID can be the *appearance*. Query the inventory tooltip,
-- never a tooltip made from that ID. Each slot has its own scanner. A stale
-- hyperlink, a bare item template or a link to the look is not a resolution.
function R.probe(unit, def)
    local slot = def.slot
    local look = GetInventoryItemID and GetInventoryItemID(unit, slot)
    if not look and not (GetInventoryItemTexture and GetInventoryItemTexture(unit, slot)) then return end
    local tip = slotTips[slot]
    if not tip then
        tip = CreateFrame("GameTooltip", "ArimArmoryResolve" .. slot, UIParent, "GameTooltipTemplate")
        slotTips[slot] = tip
    end
    if not tip.GetItem or not tip.SetInventoryItem then return end
    local guid = UnitGUID(unit)
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    local _, previous = tip:GetItem()
    local ok, present = pcall(tip.SetInventoryItem, tip, unit, slot)
    if not ok or present == false or not guid or UnitGUID(unit) ~= guid then tip:Hide(); return end
    local direct = GetInventoryItemLink(unit, slot)
    if direct and items.parse(direct) then tip:Hide(); return direct, "link" end
    local name, link = tip:GetItem()
    local fs = _G["ArimArmoryResolve" .. slot .. "TextLeft1"]
    local title = fs and fs:GetText()
    local ready = tip:NumLines() > 0
    -- The slot may already have a title while GetItem() has no hyperlink.
    -- Even an exact name is only a priority hint (multiple item levels).
    if ready and title then hints[slot] = {guid = guid, title = A.plain(title)} end
    tip:Hide()
    if not ready or not link or previous == link or not name or not title or A.plain(title) ~= A.plain(name) then return end
    local entry = items.parse(link)
    if not entry or entry.id == tonumber(look) then return end
    local _, _, _, _, _, inv = items.info(entry.id)
    if not inv then items.request(entry.id); return end
    if not def.accept[inv] or not link:match("item:%d+:%d+:%d+:%d+:%d+:%d+:") then return end
    return link, "tooltip"
end
-- Only use previously confirmed IDs for cache priority. They are never placed
-- in the plan, even when the GUID and the visible appearance both match.
function R.observed(unit, slot, entry, source)
    local guid = UnitGUID(unit)
    if not guid then return end
    local record = lastItems[guid]
    if not record then record = {}; lastItems[guid] = record end
    record[slot] = entry.id
    entry.readVia = source or "link"
end
function R.ask(unit, guid)
    if not (guid and NotifyInspect and UnitExists(unit) and UnitGUID(unit) == guid and UnitIsPlayer(unit)) then return false end
    if (CanInspect and not CanInspect(unit)) or (CheckInteractDistance and not CheckInteractDistance(unit, 1)) then return false end
    if (InCombatLockdown and InCombatLockdown()) or GetTime() - lastAsk < 1.5 then return false end
    local frame = rawget(_G, "InspectFrame")
    if frame and frame:IsShown() and frame.unit and UnitGUID(frame.unit) ~= guid then return false end
    lastAsk = GetTime()
    NotifyInspect(unit)
    return true
end
function R.new(plan, unit, pristine)
    local self = {lists = {}, sent = 0, attempts = 0, cursor = 0, used = {}, active = true}
    local cache = rawget(_G, "ItemsCache")
    local sum, count = 0, 0
    if cache then
        for _, slot in ipairs(A.GEAR_SLOTS) do
            local c = pristine[slot] and cache[pristine[slot].id]
            if c and c[4] and c[4] >= 200 then sum = sum + c[4]; count = count + 1 end
        end
    end
    self.level = count > 0 and math.floor(sum / count + .5) or nil
    if not self.level and C_Inspect and C_Inspect.GetAvgItemLevel then
        local ok, avg = pcall(C_Inspect.GetAvgItemLevel, unit)
        if ok and tonumber(avg) and tonumber(avg) > 0 then self.level = tonumber(avg) end
    end
    self.history = lastItems[plan.guid] or {}
    -- Other pieces in the same journal set are good cache candidates,
    -- including sets from a new patch which are not in the addon database.
    local sets = plan.unread and rawget(_G, "EJ_ITEMSET_DATA")
    if type(sets) == "table" then
        local worn = {}
        for _, entry in pairs(pristine) do worn[entry.id] = true end
        self.sets = {}
        for _, set in pairs(sets) do
            local ids = type(set) == "table" and set[8]
            if type(ids) == "table" then
                for _, id in ipairs(ids) do
                    if worn[id] then
                        for _, peer in ipairs(ids) do self.sets[peer] = true end
                        break
                    end
                end
            end
        end
    end
    return self
end
-- Build from local ItemsCache only. Never send a request to discover whether
-- something is available. Pressure is bounded across all missing slots.
local function candidates(self, plan, unit, slot, cache)
    local def = A.slotDef[slot]
    local quality = GetInventoryItemQuality and GetInventoryItemQuality(unit, slot)
    local level = self.level or items.progressCap() or 264
    local rows, look = {}, plan.unread[slot]
    local hint = hints[slot]
    local title = hint and hint.guid == plan.guid and hint.title
    local function consider(id, priority)
        local c = cache[id]
        if not c or not def.accept[c[9]] or not (c[6] == 2 or c[6] == 4) or (c[4] or 0) < 200 then return end
        if IsItemDataCachedByID(id) or self.used[id] then return end
        if not priority then
            local seen = A.realm.has(id)
            local sameName = title and title ~= "" and title == c[localeField]
            local sameSet = self.sets and self.sets[id]
            if not seen and not sameName and not sameSet and not items.inProgress(id, c[4], c[localeField], c[9]) then return end
            priority = math.abs(c[4] - level)
            if sameName then priority = priority - 900 end
            if sameSet then priority = priority - 250 end
            if quality and quality > 0 and quality ~= c[3] then priority = priority + 40 end
            if seen then priority = priority - 24 end
            if not items.usable(c[6], c[7], c[9], slot, plan.class) then priority = priority + 65 end
        end
        rows[#rows + 1] = {id, priority}
    end
    if self.history[slot] then consider(self.history[slot], -2000) end
    if look and look > 0 then consider(look, -100) end
    for _, inv in ipairs(def.inv) do
        for _, id in ipairs(items.indexBucket(inv) or {}) do consider(id) end
    end
    table.sort(rows, function(a, b) return a[2] < b[2] or a[2] == b[2] and a[1] > b[1] end)
    return {rows = rows, at = 0, count = 0}
end
local function take(self, list)
    if list.count >= SLOT_LIMIT then return end
    while list.at < #list.rows do
        list.at = list.at + 1
        local id = list.rows[list.at][1]
        if not self.used[id] and not IsItemDataCachedByID(id) and not items.failed(id) then
            self.used[id] = true
            if items.warm(id) then
                list.count = list.count + 1
                self.sent = self.sent + 1
                return true
            end
        end
    end
end
function R.warm(self, plan, unit)
    if not plan.unread or not plan.guid or UnitGUID(unit) ~= plan.guid or GetTime() < nextBatch then return end
    if not IsItemDataCachedByID or not RequestLoadItemDataByID or not items.indexReady() then return end
    if (InCombatLockdown and InCombatLockdown()) or (CheckInteractDistance and not CheckInteractDistance(unit, 1)) then return end
    local db = rawget(_G, "ItemsCache")
    local limit = math.min(MAX_WARM - self.sent, BATCH, 12 - items.pendingCount())
    if not db or limit <= 0 then return end
    nextBatch = GetTime() + .35
    local pass = 0
    while limit > 0 and pass < #A.GEAR_SLOTS do
        self.cursor = self.cursor % #A.GEAR_SLOTS + 1
        local slot = A.GEAR_SLOTS[self.cursor]
        pass = pass + 1
        if plan.unread[slot] and not plan.gear[slot] then
            local list = self.lists[slot]
            if not list or list.hint ~= (hints[slot] and hints[slot].title) then
                local previous = list
                list = candidates(self, plan, unit, slot, db)
                list.hint = hints[slot] and hints[slot].title
                list.count = previous and previous.count or 0
                self.lists[slot] = list
                -- Only one potentially large new sort per frame.
                if take(self, list) then limit = limit - 1 end
                return
            end
            if take(self, list) then limit = limit - 1; pass = 0 end
        end
    end
end
A.listen("UNLOAD", function() lastItems, hints = {}, {} end)
