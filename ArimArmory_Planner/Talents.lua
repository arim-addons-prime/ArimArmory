local A = ArimArmory
-- Talents: snapshots of the character's talent groups and glyphs, the talents of an
-- inspected player (any class), and the rules of a planned build (tier requirements,
-- prerequisites, the point limit).
-- A snapshot: {group = n, ranks = {{r1, r2, ...}, {...}, {...}}, glyphs = {spellID x6}}
-- An inspected one also has class = token and, for another class, tree = its trees
-- ({{name, icon, bg, list = {{index, name, icon, tier, col, max, reqTier, reqCol}, ...}}, ...}),
-- so it is drawn later without the inspect data. The tree is never changed: copies share it.
local D = A.data
local talents = {}
A.talents = talents

local ipairs, pairs, max, min, tonumber, type, pcall, select = ipairs, pairs, math.max, math.min, tonumber, type, pcall, select

function talents.numGroups()
    local n = GetNumTalentGroups and GetNumTalentGroups() or 1
    return max(1, n or 1)
end
function talents.activeGroup()
    return (GetActiveTalentGroup and GetActiveTalentGroup()) or 1
end

---------------------------------------------------------------- the trees
-- lookups over a list of tabs: byIndex, at (tier * 10 + col), tiers (talents per row), rows,
-- and on each talent req = the index of the talent it needs
local function indexTabs(t)
    for _, tt in ipairs(t) do
        tt.byIndex, tt.at, tt.tiers, tt.rows = {}, {}, {}, 0
        for _, tl in ipairs(tt.list) do
            tt.byIndex[tl.index] = tl
            tt.at[tl.tier * 10 + tl.col] = tl
            local row = tt.tiers[tl.tier]
            if not row then row = {}; tt.tiers[tl.tier] = row end
            row[#row + 1] = tl
            if tl.tier > tt.rows then tt.rows = tl.tier end
        end
        for _, tl in ipairs(tt.list) do
            if tl.reqTier then
                local p = tt.at[tl.reqTier * 10 + (tl.reqCol or 0)]
                tl.req = p and p.index
            end
        end
    end
    return t
end

-- this character's trees (fixed per class)
local tree
function talents.tree()
    if tree then return tree end
    local numTabs = GetNumTalentTabs and GetNumTalentTabs() or 0
    if numTabs == 0 then return nil end
    local t = {}
    for tab = 1, numTabs do
        local name, icon, _, bg = GetTalentTabInfo(tab)
        local tt = {name = name or ("Ветка " .. tab), icon = icon, bg = bg, list = {}}
        for i = 1, GetNumTalents(tab) do
            local n, ic, tier, col, _, maxRank = GetTalentInfo(tab, i)
            if n then
                local rt, rc = GetTalentPrereqs(tab, i)
                tt.list[#tt.list + 1] = {index = i, name = n, icon = ic, tier = tier, col = col, max = maxRank or 1,
                    reqTier = rt, reqCol = rc}
            end
        end
        t[tab] = tt
    end
    tree = indexTabs(t)
    return t
end

-- the class of a snapshot; nil is this character's own
function talents.classOf(s) return s and s.class end
-- the snapshot is drawn on this character's trees and counts in its numbers
function talents.fits(s)
    return type(s) == "table" and type(s.ranks) == "table" and (s.class == nil or s.class == A.class())
end

-- the trees a snapshot is drawn on: this character's, or the stored ones of another class
local views = setmetatable({}, {__mode = "k"})
function talents.treeOf(s)
    if not s or talents.fits(s) then return talents.tree() end
    local raw = s.tree
    if type(raw) ~= "table" then return nil end
    local v = views[raw]
    if v then return v end
    v = {}
    for tab, tt in ipairs(raw) do
        local c = {name = tt.name or ("Ветка " .. tab), icon = tt.icon, bg = tt.bg, list = {}}
        for _, tl in ipairs(type(tt.list) == "table" and tt.list or {}) do
            -- saved data: only whole entries
            if tonumber(tl.index) and tonumber(tl.tier) and tonumber(tl.col) then
                c.list[#c.list + 1] = {index = tl.index, name = tl.name or "?", icon = tl.icon, tier = tl.tier, col = tl.col,
                    max = tonumber(tl.max) or 1, reqTier = tl.reqTier, reqCol = tl.reqCol}
            end
        end
        v[tab] = c
    end
    if #v == 0 then return nil end
    views[raw] = indexTabs(v)
    return v
end

---------------------------------------------------------------- snapshots
function talents.capture(group)
    group = group or talents.activeGroup()
    local t = talents.tree()
    if not t then return nil end
    local snap = {group = group, ranks = {}, glyphs = {}}
    for tab, tt in ipairs(t) do
        local r = {}
        for _, tl in ipairs(tt.list) do
            local _, _, _, _, rank = GetTalentInfo(tab, tl.index, false, false, group)
            r[tl.index] = rank or 0
        end
        snap.ranks[tab] = r
    end
    for i = 1, 6 do
        local ok, enabled, glyphType, spellID = pcall(GetGlyphSocketInfo, i, group)
        snap.glyphs[i] = ok and spellID or 0
        snap.glyphs["t" .. i] = ok and glyphType or nil
    end
    return snap
end

---------------------------------------------------------------- the inspected player
-- The inspect API holds the talents of the last player the server answered about. Whose
-- they are: INSPECT_TALENT_READY carries the GUID on Sirus, NotifyInspect tells it elsewhere.
-- The core (Boot.lua) follows NotifyInspect and INSPECT_TALENT_READY from the start:
-- A.inspectState.guid, so a planner loaded later still knows whose the data is.
local function guidOf(unit) return unit and UnitGUID and UnitGUID(unit) or nil end

-- the inspect data is this player's ("?": the client did not say whose, take it)
local function inspectIs(guid)
    local inspectGUID = A.inspectState and A.inspectState.guid
    if not inspectGUID then return false end
    return inspectGUID == "?" or (guid ~= nil and guid == inspectGUID)
end
function talents.inspectReady(unit) return inspectIs(guidOf(unit)) end
talents.guidOf = guidOf

local function readInspect(unit, guid, class)
    local numTabs = GetNumTalentTabs(true) or 0
    if numTabs == 0 then return nil end
    local group = GetActiveTalentGroup and GetActiveTalentGroup(true) or nil
    local snap = {ranks = {}, glyphs = {}, class = class}
    local raw, any = {}, false
    for tab = 1, numTabs do
        local name, icon, _, bg = GetTalentTabInfo(tab, true, false, group)
        local tt = {name = name, icon = icon, bg = bg, list = {}}
        local r = {}
        for i = 1, (GetNumTalents(tab, true) or 0) do
            local n, ic, tier, col, rank, maxRank = GetTalentInfo(tab, i, true, false, group)
            if n and tier and col then
                local rt, rc = GetTalentPrereqs(tab, i, true, false, group)
                tt.list[#tt.list + 1] = {index = i, name = n, icon = ic, tier = tier, col = col, max = maxRank or 1,
                    reqTier = rt, reqCol = rc}
                r[i] = rank or 0
                if (rank or 0) > 0 then any = true end
            end
        end
        raw[tab] = tt
        snap.ranks[tab] = r
    end
    if not any then return nil end
    -- the same class is drawn on this character's own trees
    if class ~= A.class() then snap.tree = raw end
    -- Sirus sends the glyphs of the player its inspect window asked about
    if guid and unit and guidOf(unit) == guid and C_Inspect and C_Inspect.GetGlyphSocketInfo
        and C_Inspect.GetLastInspectGUID and C_Inspect.GetLastInspectGUID() == guid then
        for i = 1, 6 do
            local ok, glyphType, spellID = pcall(C_Inspect.GetGlyphSocketInfo, unit, i)
            snap.glyphs[i] = ok and tonumber(spellID) or 0
            snap.glyphs["t" .. i] = ok and glyphType or nil
        end
    end
    return snap
end

-- the talents of the inspected unit, any class; nil until the server has sent them.
-- guid, class: whose they must be, when the unit token may point at someone else by now
function talents.captureInspect(unit, guid, class)
    guid = guid or guidOf(unit)
    if not class and unit then class = select(2, UnitClass(unit)) end
    if not class or not inspectIs(guid) then return nil end
    local ok, snap = pcall(readInspect, unit, guid, class)
    return ok and snap or nil
end

function talents.copy(s)
    if not s then return nil end
    local out = {group = s.group, ranks = {}, glyphs = {}, class = s.class, tree = s.tree}
    for tab, r in pairs(s.ranks or {}) do
        local c = {}
        for i, v in pairs(r) do c[i] = v end
        out.ranks[tab] = c
    end
    for k, v in pairs(s.glyphs or {}) do out.glyphs[k] = v end
    return out
end

function talents.points(s, tab)
    local n = 0
    for _, v in pairs(s.ranks[tab] or {}) do n = n + (tonumber(v) or 0) end
    return n
end
function talents.total(s)
    local n = 0
    for tab in pairs(s.ranks) do n = n + talents.points(s, tab) end
    return n
end
-- "0/53/18"
function talents.summary(s)
    if not s then return "" end
    local t = talents.treeOf(s)
    local parts = {}
    for tab = 1, (t and #t or 3) do parts[#parts + 1] = talents.points(s, tab) end
    return table.concat(parts, "/")
end
function talents.same(a, b)
    if not a or not b then return a == b end
    if a.class ~= b.class and not (talents.fits(a) and talents.fits(b)) then return false end
    local t = talents.treeOf(a)
    if not t then return true end
    for tab, tt in ipairs(t) do
        for _, tl in ipairs(tt.list) do
            if ((a.ranks[tab] or {})[tl.index] or 0) ~= ((b.ranks[tab] or {})[tl.index] or 0) then return false end
        end
    end
    return true
end

function talents.maxPoints()
    local lvl = UnitLevel("player") or 80
    local n = max(0, lvl - 9)
    -- some servers give more: never less than what the character has spent
    for g = 1, talents.numGroups() do
        local s = talents.capture(g)
        if s then n = max(n, talents.total(s)) end
    end
    return n
end

---------------------------------------------------------------- planning rules
-- Points come out of any talent, so a plan can hold talents the game would not let work:
-- a talent works when the working points on the rows above it reach (tier - 1) * 5 and the
-- talent it needs works at full rank. Talents that do not work stay red on the page and
-- do not count in the numbers: the numbers are those of a build the game would take.
local function rank(s, tab, i) return (s.ranks[tab] or {})[i] or 0 end
talents.rank = rank

-- points spent in the tab on tiers above the given one
local function pointsBelow(s, tab, tier)
    local t = talents.treeOf(s)
    local n = 0
    for _, tl in ipairs(t[tab].list) do
        if tl.tier < tier then n = n + rank(s, tab, tl.index) end
    end
    return n
end

-- {[tab] = {off = {[index] = "tier" | "req"}, n = talents with points that do not work,
--   need = points still to spend on the rows above for every row to open}}, all such talents
function talents.status(s)
    local out, total = {}, 0
    local t = s and talents.treeOf(s)
    if not t then return out, 0 end
    for tab, tt in ipairs(t) do
        local r = s.ranks[tab] or {}
        local st = {off = {}, n = 0, need = 0}
        local working, spent = 0, 0
        for tier = 1, tt.rows do
            local row = tt.tiers[tier]
            if row then
                local open = working >= (tier - 1) * 5
                local seen = {}
                -- a talent's prerequisite sits on its row or above: resolved before it
                local function works(tl)
                    local v = seen[tl.index]
                    if v ~= nil then return v end
                    seen[tl.index] = false
                    local why
                    if not open then why = "tier"
                    elseif tl.req then
                        local p = tt.byIndex[tl.req]
                        if p and (rank(s, tab, p.index) < p.max or st.off[p.index]
                            or (p.tier == tier and not works(p))) then why = "req" end
                    end
                    if why and (r[tl.index] or 0) > 0 then st.off[tl.index] = why end
                    seen[tl.index] = not why
                    return not why
                end
                local addW, addS = 0, 0
                for _, tl in ipairs(row) do
                    local rk = r[tl.index] or 0
                    if rk > 0 then
                        addS = addS + rk
                        if works(tl) then addW = addW + rk
                        elseif st.off[tl.index] == "tier" then st.need = max(st.need, (tier - 1) * 5 - spent) end
                    end
                end
                working, spent = working + addW, spent + addS
            end
        end
        for _ in pairs(st.off) do st.n = st.n + 1 end
        total = total + st.n
        out[tab] = st
    end
    return out, total
end

-- the snapshot as it counts: itself when every talent works, else a copy without the rest
function talents.active(s)
    if not s then return nil end
    local st, n = talents.status(s)
    if n == 0 then return s end
    local c = talents.copy(s)
    for tab, x in pairs(st) do
        for i in pairs(x.off) do c.ranks[tab][i] = 0 end
    end
    return c
end

-- the talents a plan or a saved set counts with; nil: the character's own instead (another
-- player's set without his talents, with another class's, or with these as a stand-in)
function talents.counted(set)
    local s = set and set.talents
    if not talents.fits(s) or (set.foreign and not set.sameClass) then return nil end
    return talents.active(s)
end

-- takes the points out of every talent that does not work
function talents.dropInactive(s)
    local st, n = talents.status(s)
    for tab, x in pairs(st) do
        for i in pairs(x.off) do s.ranks[tab][i] = 0 end
    end
    return n
end

-- working points spent in the tab on the rows above the given one
local function workingAbove(s, tab, tier, st)
    local t = talents.treeOf(s)
    local off = st and st[tab] and st[tab].off or {}
    local n = 0
    for _, tl in ipairs(t[tab].list) do
        if tl.tier < tier and not off[tl.index] then n = n + rank(s, tab, tl.index) end
    end
    return n
end
talents.workingAbove = workingAbove

-- adding keeps the rules: the row is open by working points, the talent it needs is full
-- and works, the limit is not reached. st: talents.status(s), when the caller has it.
function talents.canAdd(s, tab, i, limit, st)
    local t = talents.treeOf(s)
    local tl = t and t[tab] and t[tab].byIndex[i]
    if not tl then return false end
    if rank(s, tab, i) >= tl.max then return false end
    if limit and talents.total(s) >= limit then return false end
    st = st or talents.status(s)
    local off = st[tab] and st[tab].off or {}
    if off[i] then return false end
    if workingAbove(s, tab, tl.tier, st) < (tl.tier - 1) * 5 then return false end
    if tl.req then
        local p = t[tab].byIndex[tl.req]
        if p and (rank(s, tab, p.index) < p.max or off[p.index]) then return false end
    end
    return true
end

-- the game's rule: the build stays valid without one point from this talent (taking it
-- out is allowed anyway, see talents.remove)
function talents.canRemove(s, tab, i)
    local t = talents.treeOf(s)
    local tl = t and t[tab] and t[tab].byIndex[i]
    if not tl or rank(s, tab, i) <= 0 then return false end
    for _, other in ipairs(t[tab].list) do
        if other.req == i and rank(s, tab, other.index) > 0 then return false end
    end
    s.ranks[tab][i] = rank(s, tab, i) - 1
    local ok = true
    for _, other in ipairs(t[tab].list) do
        if rank(s, tab, other.index) > 0 and pointsBelow(s, tab, other.tier) < (other.tier - 1) * 5 then
            ok = false
            break
        end
    end
    s.ranks[tab][i] = s.ranks[tab][i] + 1
    return ok
end

-- how many more talents stop working without one point from this one
function talents.breaks(s, tab, i)
    local r = rank(s, tab, i)
    if r <= 0 then return 0 end
    local before = talents.status(s)
    s.ranks[tab][i] = r - 1
    local after = talents.status(s)
    s.ranks[tab][i] = r
    local n = 0
    for t2, x in pairs(after) do
        for idx in pairs(x.off) do
            if not (t2 == tab and idx == i) and not (before[t2] and before[t2].off[idx]) then n = n + 1 end
        end
    end
    return n
end

function talents.add(s, tab, i, limit)
    if not talents.canAdd(s, tab, i, limit) then return false end
    s.ranks[tab] = s.ranks[tab] or {}
    s.ranks[tab][i] = rank(s, tab, i) + 1
    return true
end
-- a point comes out of any talent; what stops working shows on the page
function talents.remove(s, tab, i)
    if rank(s, tab, i) <= 0 then return false end
    s.ranks[tab][i] = rank(s, tab, i) - 1
    return true
end
function talents.clear(s, tab)
    for t2, r in pairs(s.ranks) do
        if not tab or t2 == tab then for i in pairs(r) do r[i] = 0 end end
    end
end
function talents.empty()
    local t = talents.tree()
    local s = {ranks = {}, glyphs = {}}
    if t then for tab, tt in ipairs(t) do
        s.ranks[tab] = {}
        for _, tl in ipairs(tt.list) do s.ranks[tab][tl.index] = 0 end
    end end
    return s
end

-- rank spell of a talent (for the tooltip of a planned rank); s: the snapshot, for another class
function talents.spell(tab, i, r, s)
    local t = talents.treeOf(s)
    local tl = t and t[tab] and t[tab].byIndex[i]
    local cls = D.talents[(s and not talents.fits(s) and s.class) or A.class()]
    local list = tl and cls and cls[tab] and cls[tab][tl.tier * 10 + tl.col]
    if not list then return nil end
    return list[max(1, min(#list, r))]
end

-- for the export string: "0532..." per tab, ranks above 9 are clamped
function talents.encode(s)
    local t = talents.treeOf(s)
    if not s or not t then return "" end
    local parts = {}
    for tab, tt in ipairs(t) do
        local digits = {}
        for _, tl in ipairs(tt.list) do digits[#digits + 1] = tostring(min(9, rank(s, tab, tl.index))) end
        parts[#parts + 1] = table.concat(digits)
    end
    return table.concat(parts, "-")
end
function talents.decode(str)
    local t = talents.tree()
    if not t or type(str) ~= "string" or str == "" then return nil end
    local s = talents.empty()
    local tab = 0
    for part in (str .. "-"):gmatch("([^%-]*)%-") do
        tab = tab + 1
        local tt = t[tab]
        if not tt then break end
        local k = 0
        for _, tl in ipairs(tt.list) do
            k = k + 1
            local v = tonumber(part:sub(k, k)) or 0
            s.ranks[tab][tl.index] = min(v, tl.max)
        end
    end
    return s
end

A.on("PLAYER_TALENT_UPDATE", function() A.fire("TALENTS_CHANGED") end)
A.on("CHARACTER_POINTS_CHANGED", function() A.fire("TALENTS_CHANGED") end)
A.on("ACTIVE_TALENT_GROUP_CHANGED", function() A.fire("TALENTS_CHANGED") end)
A.on("GLYPH_ADDED", function() A.fire("TALENTS_CHANGED") end)
A.on("GLYPH_REMOVED", function() A.fire("TALENTS_CHANGED") end)
A.on("GLYPH_UPDATED", function() A.fire("TALENTS_CHANGED") end)
