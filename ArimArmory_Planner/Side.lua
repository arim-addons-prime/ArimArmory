local A = ArimArmory
-- The right panel: the stats of the plan against a chosen set (rows can be hidden with
-- the eye) and the comparison of any two sets (Compare.lua makes its rows, this list draws
-- them; what differs in the gear comes below them). The buffs as icons are a page of the
-- left side (beside the talents), made here too: the stats stay in sight next to them.
local ui, items, gear, stats, presets, talents, buffs = A.ui, A.items, A.gear, A.stats, A.presets, A.talents, A.buffs
local D = A.data
local S = A.state

local floor, max, min, abs, format, ipairs, pairs, type = math.floor, math.max, math.min, math.abs, string.format, ipairs, pairs, type

local SIDE_W = 296
local ROW_H = 17
local DELTA_W = 54       -- the change column: "+12.34%" fits in both styles
local MAX_ROWS = 40
local BADGE_H = 24      -- the guild badge under the list
local ICON, GAP = 26, 3
local BUFF_TOP = 72      -- the buffs page: the icons under its checks and buttons
-- the comparison tab: where its list starts (under a line of column captions) and the
-- widths of the two value columns and of the difference
local MODE_H = 24        -- the row of the counting switch under the tabs
local CMP = {top = 70 + MODE_H, a = 54, b = 54, d = 50, gap = 3, shift = MODE_H}
CMP.label = SIDE_W - 8 - 18 - CMP.a - CMP.b - CMP.d - 2 * CMP.gap - 4
A.CMP_COLS = CMP

local side = {}
local panel, list, cmpPicker, tabs, buffBox, eyeToggle, buffPage, pinBtn, modeSwitch

local function hex(s) return "|cff" .. s end

---------------------------------------------------------------- hidden groups, the change column
-- Account tables made on first use: hiddenGroups = {group key = true},
-- deltaMode = {stat key = "num" | "pct"}. Compare.lua uses the same.
local function acct(name)
    local t = A.db[name]
    if type(t) ~= "table" then t = {}; A.db[name] = t end
    return t
end
function A.hiddenGroups() return acct("hiddenGroups") end

-- what the eyes hide, rows and whole groups (the "show hidden" toggle shows the count)
function A.hiddenCount()
    local n = 0
    for _, v in pairs(A.db.hiddenStats) do if v then n = n + 1 end end
    for _, v in pairs(acct("hiddenGroups")) do if v then n = n + 1 end end
    return n
end

-- every row and group the eyes hid comes back (for the settings)
function A.resetHidden()
    wipe(A.db.hiddenStats); wipe(acct("hiddenGroups"))
    A.refresh()
end

-- A group's header carries the eye of the whole group.
function A.groupHeader(g, hidden)
    return {kind = "header", label = g.name, group = g.key, hidden = hidden or nil,
        tip = function(tip)
            tip:SetText(g.name)
            tip:AddLine(hidden and "Блок скрыт. Глаз слева - вернуть его." or "Глаз слева - скрыть весь блок.", .6, .6, .6, true)
        end}
end

-- Rows with a rating behind the value (crit, haste, hit, expertise, defense...) show their
-- change in rating ("+45") or in the value's own unit ("+1.15%"); a click switches it, per
-- stat. Hit starts in percent: its cap is counted in percent.
local function switches(row) return row.rating ~= nil and row.rating ~= "r_spen" end
A.deltaSwitches = switches
function A.deltaMode(row)
    local m = acct("deltaMode")[row[1]]
    if m == "num" or m == "pct" then return m end
    return (row.rating == "r_hit" or row.hit) and "pct" or "num"
end
function A.toggleDelta(row)
    acct("deltaMode")[row[1]] = A.deltaMode(row) == "num" and "pct" or "num"
    PlaySound("igMainMenuOptionCheckBoxOn")
    A.refresh()
end
-- the line for the tooltips of such rows
function A.deltaHint(row)
    return "Щелчок - разница в рейтинге или " .. (row.pct and "в процентах" or "в очках") .. "."
end
-- The change of a row as text and its sign, nil when nothing changed. d: the change of
-- the value, dr: of the rating behind it (nil when unknown). A change that is not in the
-- rating (intellect gives crit, talents give hit) shows in the value's unit.
-- A MIXED change - the rating tells only a part of it, or the wrong way: boots with more
-- crit rating and less agility may lower the crit, and "+40" in green beside a smaller
-- percent would lie - shows what the whole change is worth in rating, marked "~" ("~-48"),
-- with the sign of the value. Where a rating has no straight worth (haste, dodge, parry)
-- it shows in the value's unit. Third result: true for a mixed change (the tooltips say why).
function A.statDelta(row, d, dr)
    if not d then return nil end
    local digits = row.pct and 2 or row[3]
    local small = digits == 0 and .5 or (digits == 1 and .05 or .005)
    local mixed
    if dr and abs(dr) >= .5 and switches(row) and A.deltaMode(row) == "num" then
        local worth = A.stats.ofRating(row[1], dr)
        local agrees
        if worth then agrees = abs(d - worth) <= math.max(small, abs(worth) * .1)
        else agrees = d * dr > 0 end
        if agrees then return A.signed(dr), dr end
        mixed = true
        if worth and worth ~= 0 and abs(d) >= small then
            local same = d * dr / worth          -- the whole change in rating points
            if abs(same) >= .5 then return "~" .. A.signed(same), d, true end
        end
    end
    if abs(d) < small then return nil end
    return row.pct and format("%+.2f%%", d) or A.signed(d, digits), d, mixed
end
-- the tooltip line for a mixed change
function A.mixedHint(row)
    return "Меняется не только рейтинг (характеристики, таланты, баффы). Число со знаком «~» - сколько "
        .. "рейтинга стоит вся разница; цвет и знак - по самому значению."
end

---------------------------------------------------------------- the virtual list
local function makeList(parent)
    local l = CreateFrame("Frame", nil, parent)
    l:SetWidth(SIDE_W)
    l:EnableMouseWheel(true)
    l.rows, l.data, l.offset, l.visible = {}, {}, 0, 20
    -- comparison rows: the two sides left of the difference, made on the first such row
    local function columns(r)
        r.ca = ui.text(r, "small"); r.ca:SetJustifyH("RIGHT"); r.ca:SetWidth(CMP.a)
        r.ca:SetPoint("RIGHT", r, "RIGHT", -(CMP.d + CMP.b + 2 * CMP.gap), 0)
        r.cb = ui.text(r, "small"); r.cb:SetJustifyH("RIGHT"); r.cb:SetWidth(CMP.b)
        r.cb:SetPoint("RIGHT", r, "RIGHT", -(CMP.d + CMP.gap), 0)
    end
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Button", nil, l)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", l, "TOPLEFT", 0, -(i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", l, "TOPRIGHT", -8, -(i - 1) * ROW_H)
        r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(r); r.hl:SetTexture(A.white)
        -- the eye: hide or show this stat, or on a group's header the whole group
        r.eye = ui.iconButton(r, "eye", 14, function(self)
            local e = self:GetParent().entry
            if e and e.group then
                local g = A.hiddenGroups()
                g[e.group] = (not g[e.group]) or nil
                A.refresh()
            elseif e and e.key then
                A.db.hiddenStats[e.key] = (not A.db.hiddenStats[e.key]) or nil
                A.refresh()
            end
        end)
        r.eye:SetPoint("LEFT", r, "LEFT", 0, 0)
        ui.tip(r.eye, "Скрыть строку")
        r.label = ui.line(r, "small", SIDE_W - 150)
        r.value = ui.text(r, "small"); r.value:SetJustifyH("RIGHT"); r.value:SetWidth(100)
        r.value:SetPoint("RIGHT", r, "RIGHT", -DELTA_W, 0)
        r.delta = ui.text(r, "small"); r.delta:SetJustifyH("RIGHT"); r.delta:SetWidth(DELTA_W)
        r.delta:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnClick", function(self, button)
            -- a drag of the list is not a click on the row it started on
            if l.dragged then l.dragged = nil; return end
            local e = self.entry; if e and e.onClick then e.onClick(button) end
        end)
        r:SetScript("OnMouseDown", function(_, button) if button == "LeftButton" then l:BeginDrag() end end)
        r:SetScript("OnMouseUp", function() l:EndDrag() end)
        r:SetScript("OnEnter", function(self)
            local e = self.entry
            if not e or not e.tip then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            e.tip(GameTooltip)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", function(_, delta) l:Scroll(delta) end)
        l.rows[i] = r
    end
    -- the bar in the 8 px right of the rows, its strip 6 px out past the list's edge.
    -- A frame of its own: a press on it scrolls by the bar and never starts the sheet drag.
    l.bar = ui.scrollbar(l, {onScroll = function(n) l.offset = n; l:Fill() end, onWheel = function(d) l:Scroll(d) end})
    l.bar:SetPoint("TOPRIGHT", l, "TOPRIGHT", 6, 0)
    l:SetScript("OnMouseWheel", function(self, delta) self:Scroll(delta) end)
    function l:Scroll(delta)
        local n = max(0, min(#self.data - self.visible, self.offset - delta * 3))
        if n ~= self.offset then self.offset = n; self:Fill() end
    end
    -- The list can be dragged like a sheet: held with the left button and pulled up or
    -- down it moves with the mouse, a row for every row's height. A drag of a few pixels
    -- is still a click.
    local DRAG_START = 4
    local function dragUpdate(self)
        local _, y = GetCursorPosition()
        y = y / (self:GetEffectiveScale() or 1)
        local dy = y - self.dragY
        if not self.dragged and abs(dy) < DRAG_START then return end
        if not self.dragged then self.dragged = true; GameTooltip:Hide() end
        -- the sheet follows the mouse: pulled up, the rows below come into view
        local n = max(0, min(#self.data - self.visible, self.dragOffset + floor(dy / ROW_H + .5)))
        if n ~= self.offset then self.offset = n; self:Fill() end
    end
    function l:BeginDrag()
        self.dragged = nil
        if #self.data <= self.visible then return end
        local _, y = GetCursorPosition()
        self.dragY, self.dragOffset, self.dragged = y / (self:GetEffectiveScale() or 1), self.offset, nil
        self:SetScript("OnUpdate", dragUpdate)
    end
    function l:EndDrag()
        self:SetScript("OnUpdate", nil)
    end
    l:EnableMouse(true)
    l:SetScript("OnMouseDown", function(self, button) if button == "LeftButton" then self:BeginDrag() end end)
    l:SetScript("OnMouseUp", function(self) self:EndDrag(); self.dragged = nil end)
    l:SetScript("OnHide", function(self) self:EndDrag(); self.dragged = nil end)
    function l:SetData(data, keep)
        self.data = data
        if not keep then self.offset = 0 end
        self.offset = max(0, min(self.offset, #data - self.visible))
        self:Fill()
    end
    function l:Fill()
        local t = A.theme
        for i, r in ipairs(self.rows) do
            local e = i <= self.visible and self.data[i + self.offset]
            r.entry = e or nil
            if not e then
                r:Hide()
            else
                r:Show()
                local header = e.kind == "header"
                local stat = e.kind == "stat"
                local cmp = e.kind == "cmp"
                local eyed = ((stat or cmp) and e.key ~= nil) or (header and e.group ~= nil)
                ui.show(r.eye, eyed)
                if eyed then
                    r.eye:SetIcon(e.hidden and "eyeoff" or "eye")
                    r.eye.hex = e.hidden and t.c.warn or t.c.btnOff
                    r.eye:refresh()
                    r.eye.tipTitle = (e.hidden and "Вернуть " or "Скрыть ") .. (header and "весь блок" or "строку")
                end
                -- dim: hidden itself or in a hidden group (both shown only with "show hidden")
                local off = e.hidden or e.muted
                r.label:SetFontObject(header and A.fonts.text or A.fonts.small)
                r.label:ClearAllPoints()
                local x = (header and e.group and 18) or (header and 2) or ((stat or cmp) and 18 or 8)
                r.label:SetPoint("LEFT", r, "LEFT", x, 0)
                r.label:SetWidth(cmp and CMP.label or (stat and (SIDE_W - 172) or (SIDE_W - x - 14 - (e.right and 60 or 0))))
                r.label:SetText(e.label or "")
                local hex2 = header and t.c.accent or (e.color or t.c.ink)
                if off then hex2 = t.c.btnOff end
                r.label:SetTextColor(A.rgb(hex2))
                r.value:SetText(e.value or "")
                r.value:SetTextColor(A.rgb(off and t.c.btnOff or (e.valueColor or t.c.ink)))
                if cmp and not r.ca then columns(r) end
                if r.ca then ui.show(r.ca, cmp); ui.show(r.cb, cmp) end
                if cmp then
                    r.ca:SetText(e.a or ""); r.ca:SetTextColor(A.rgb(off and t.c.btnOff or (e.aColor or t.c.ink)))
                    r.cb:SetText(e.b or ""); r.cb:SetTextColor(A.rgb(off and t.c.btnOff or (e.bColor or t.c.ink)))
                end
                r.delta:SetText(e.right or e.delta or "")
                r.delta:SetWidth(e.right and 80 or (cmp and CMP.d or DELTA_W))
                r.delta:SetTextColor(A.rgb(e.deltaColor or t.c.dim))
                r.hl:SetVertexColor(1, 1, 1, (header or not (e.onClick or e.tip)) and 0 or .06)
            end
        end
        self.bar:SetHeight(self.visible * ROW_H)
        self.bar:Update(self.offset, self.visible, #self.data)
    end
    return l
end

---------------------------------------------------------------- stats
local function fmtNumber(row, v)
    if row.pct then return format("%.2f%%", v or 0) end
    return A.num(v or 0, row[3])
end

local CR_NAMES = {CR_HIT_MELEE = CR_HIT_MELEE, CR_HIT_RANGED = CR_HIT_RANGED, CR_HIT_SPELL = CR_HIT_SPELL,
    CR_EXPERTISE = CR_EXPERTISE, CR_ARMOR_PENETRATION = CR_ARMOR_PENETRATION}

-- the magic schools as the character window names and draws them (2 holy .. 7 arcane)
local SCHOOL_NAME = {[2] = "Свет", [3] = "Огонь", [4] = "Природа", [5] = "Лед", [6] = "Тьма", [7] = "Тайная магия"}
local function schoolName(s) return rawget(_G, "DAMAGE_SCHOOL" .. s) or SCHOOL_NAME[s] or "?" end
local function schoolIcon(s, size)
    size = size or 12
    return "|TInterface\\PaperDollInfoFrame\\SpellSchoolIcon" .. s .. ":" .. size .. ":" .. size .. ":0:0|t"
end
A.schoolIcon, A.schoolName = schoolIcon, schoolName

-- a value of every school, like the character window's own tooltip; mark: the school the row shows
local function schoolLines(tip, by, pct, mark)
    if type(by) ~= "table" then return end
    for s = 2, 7 do
        if by[s] then
            local r, g, b = .82, .86, .89
            if s == mark then r, g, b = 1, .82, 0 end
            tip:AddDoubleLine(schoolIcon(s, 14) .. " " .. schoolName(s), pct and format("%.2f%%", by[s]) or A.num(by[s]),
                r, g, b, 1, 1, 1)
        end
    end
end

-- The pinned numbers: the plan's stats as they were when the lock was pressed; the change
-- column counts from them until the lock is opened. Per character, kept over a reload:
-- A.cdb.pin = {t = time, s = {key = number}, alt = the other mode's values, sheet = the mode}
local function pinData()
    local p = A.cdb and A.cdb.pin
    if type(p) ~= "table" or type(p.s) ~= "table" then return nil end
    return p
end
local function pinView()
    local p = pinData()
    if not p then return nil end
    local d = {}
    for k, v in pairs(p.s) do if type(v) == "number" then d[k] = v end end
    d._sheet, d._alt = p.sheet and true or false, type(p.alt) == "table" and p.alt or {}
    return stats.view(d, stats.sheetMode()), "Фиксация " .. date("%H:%M", tonumber(p.t) or 0)
end
function A.pinStats(on)
    if not A.cdb then return end
    local P = S.dPlan
    if not on or not P then
        A.cdb.pin = nil
    else
        local s, alt = {}, {}
        for k, v in pairs(P) do if type(v) == "number" then s[k] = v end end
        for k, v in pairs(P._alt or {}) do if type(v) == "number" then alt[k] = v end end
        A.cdb.pin = {t = time(), s = s, alt = alt, sheet = P._sheet and true or false}
    end
    A.refresh()
end
function A.statsPinned() return pinData() ~= nil end

-- Where the hit of the plan comes from (the three hit rows): the rating with what of it the
-- food gives, every talent (icon, name, rank, percent), what else the client counts (race),
-- every buff. kind: "spell", "melee" or "ranged".
local function hitBreakdown(tip, kind)
    local P = S.dPlan
    local h = P and P._hit
    if type(h) ~= "table" then return end
    local w, d = .82, .6
    tip:AddLine(" ")
    -- in the game's way the row is the rating alone: the rest is told as what comes on top
    tip:AddLine(stats.sheetMode() and "Откуда меткость (окно персонажа показывает только рейтинг, остальное сервер добавляет сверх):"
        or "Откуда меткость:", .6, .8, 1, true)
    tip:AddDoubleLine("Рейтинг " .. A.num(h.rating or 0) .. ((h.food or 0) > 0 and (" (еда " .. A.num(h.food) .. ")") or ""),
        format("+%.2f%%", P[kind .. "HitGear"] or 0), w, .86, .89, 1, 1, 1)
    local tal = 0
    for _, x in ipairs(h.talents or {}) do
        local v = kind == "spell" and x.spell or x.melee
        if v and v ~= 0 then
            tal = tal + v
            tip:AddDoubleLine((x.icon and ("|T" .. x.icon .. ":14:14:0:0|t ") or "") .. (x.name or "?")
                .. ((x.max or 1) > 1 and (" (" .. x.rank .. "/" .. x.max .. ")") or ""),
                format("+%g%%", v), w, .86, .89, 1, 1, 1)
        end
    end
    local other = kind == "spell" and h.otherSpell or h.other
    if (other or 0) > .005 then tip:AddDoubleLine("Прочее (раса, ауры)", format("+%.2f%%", other), w, .86, .89, 1, 1, 1) end
    if tal == 0 and (other or 0) <= .005 then tip:AddLine("Таланты меткости не дают", d, d, d) end
    local any = false
    for key in pairs(h.buffs or {}) do
        local b = buffs.byKey[key]
        for _, fx in ipairs(b and b.fx or {}) do
            if fx[1] == "hit_all" or (kind == "spell" and fx[1] == "hit_spell") then
                any = true
                local icon = buffs.icon(b)
                tip:AddDoubleLine((icon and ("|T" .. icon .. ":14:14:0:0|t ") or "") .. b.name, format("+%g%%", fx[2]),
                    w, .86, .89, 1, 1, 1)
            end
        end
    end
    if not any then tip:AddLine("Баффы меткости не выбраны (вкладка «Баффы»)", d, d, d) end
end

local function statEntries()
    local t = A.theme
    local out = {}
    local P, C, L = S.dPlan, S.dCmp, S.live
    local same = S.cmpRes == S.res
    local cmpName = S.cmpName
    -- pinned numbers take the place of the compared set
    local pin, pinName = pinView()
    if pin then C, same, cmpName = pin, false, pinName end
    local sheet = stats.sheetMode()
    local hidden = A.db.hiddenStats
    local showHidden = A.opt("showHidden")
    local hiddenGroups = A.hiddenGroups()
    -- numbers that are not whole yet say so: slots of an inspected player the game did not
    -- show, items whose data is still on the way
    local unread = 0
    for _ in pairs(S.plan.unread or {}) do unread = unread + 1 end
    if unread > 0 then
        out[#out + 1] = {kind = "text", label = "Без " .. unread .. " " .. A.plural(unread, "слота", "слотов", "слотов") .. ": вещи не прочитаны", color = t.c.gold,
            tip = function(tip)
                tip:SetText("Числа неполные", 1, .82, 0)
                tip:AddLine("Сервер не прислал часть вещей этого игрока, их характеристик в сумме нет. Какие слоты - строка под экипировкой.", .82, .86, .89, true)
            end}
    end
    if (S.res.missing or 0) > 0 then
        out[#out + 1] = {kind = "text", label = "Загружаются вещи: " .. S.res.missing .. ", числа еще изменятся", color = t.c.dim}
    end
    for _, g in ipairs(stats.orderedGroups()) do
        local rows = {}
        local groupHidden = hiddenGroups[g.key] and true or nil
        -- a hidden group shows nothing, unless the hidden ones are shown
        local list = (groupHidden and not showHidden) and {} or g.rows
        for _, row in ipairs(list) do
            local key = row[1]
            local v, c = P[key] or 0, C[key] or 0
            local keep = not (row.mana and not L.usesMana) and stats.rowShown(row)
            if keep and (key == "parry" or key == "block" or key == "bv" or key == "avoidBlock") and abs(v) < .005 and abs(c) < .005 then keep = false end
            local isHidden = hidden[key]
            if keep and isHidden and not showHidden then keep = false end
            if keep then
                local d = v - c
                local value = fmtNumber(row, v)
                -- the rating behind the percent, dim, beside it
                if row.rating then
                    value = value .. "  " .. hex(t.c.dim) .. A.num(P[row.rating] or 0) .. "|r"
                end
                local e = {kind = "stat", key = key, label = row[2], value = value, hidden = isHidden}
                e.muted = groupHidden
                -- a value of one school of magic carries the school's sign
                local school = (key == "spellCrit" and P._school) or (key == "sp" and P._spSchool) or nil
                if school then e.label = row[2] .. " " .. schoolIcon(school) end
                -- a percent moves in percent points ("+0.59%"), a rating in points ("+45")
                local text, sign, mixed = A.statDelta(row, d, row.rating and ((P[row.rating] or 0) - (C[row.rating] or 0)))
                if text then
                    e.delta = text
                    e.deltaColor = sign > 0 and t.c.good or t.c.warn
                end
                if switches(row) then
                    e.onClick = function(button) if button ~= "RightButton" then A.toggleDelta(row) end end
                end
                e.tip = function(tip)
                    tip:SetText(row[2])
                    tip:AddDoubleLine("Набор:", fmtNumber(row, v), .82, .86, .89, 1, 1, 1)
                    if row.rating then
                        tip:AddDoubleLine("Рейтинг:", A.num(P[row.rating] or 0) ..
                            ((C[row.rating] or 0) ~= (P[row.rating] or 0) and ("  (было " .. A.num(C[row.rating] or 0) .. ")") or ""),
                            .82, .86, .89, 1, 1, 1)
                    end
                    if not same then tip:AddDoubleLine("«" .. (cmpName or "") .. "»:", fmtNumber(row, c), .82, .86, .89, 1, 1, 1) end
                    if key == "ilvl" and P.ilvlAll then
                        tip:AddDoubleLine("Простое среднее 17 вещей:", A.num(P.ilvlAll, 1), .82, .86, .89, 1, 1, 1)
                        tip:AddLine("В строке - число, которое показывает сама игра: сервер считает его по-своему и округляет до целого. "
                            .. "Формула подобрана по нескольким персонажам, для ваших вещей она сверяется с окном персонажа.", .6, .6, .6, true)
                    end
                    -- spell crit and power by school, and which of them the row shows
                    if key == "spellCrit" then
                        if P._critDiffer then
                            tip:AddLine(" ")
                            tip:AddLine(sheet and "По школам (в строке - наименьшее, как в окне персонажа):"
                                or ("По школам (в строке - лучшая: " .. schoolName(school or 2) .. "):"), .6, .8, 1, true)
                            schoolLines(tip, P._critBy, true, school)
                        end
                        if (P._critTarget or 0) > 0 then
                            tip:AddLine(format(sheet and "Дебаффы на цели (+%g%%) игра в окне персонажа не показывает: здесь не учтены."
                                or "С дебаффами на цели: +%g%%.", P._critTarget), .6, .6, .6, true)
                        end
                    elseif (key == "meleeCrit" or key == "rangedCrit") and (P._critTarget or 0) > 0 and sheet then
                        tip:AddLine("Дебаффы на цели игра в окне персонажа не показывает: здесь не учтены.", .6, .6, .6, true)
                    elseif key == "sp" then
                        if abs((P.spDmg or 0) - (P.spHeal or 0)) >= .5 then
                            tip:AddDoubleLine("Урон:", A.num(P.spDmg or 0), .82, .86, .89, 1, 1, 1)
                            tip:AddDoubleLine("Исцеление:", A.num(P.spHeal or 0), .82, .86, .89, 1, 1, 1)
                        end
                        if P._spDiffer then
                            tip:AddLine(" ")
                            tip:AddLine(sheet and "Урон по школам (в расчете - наименьший, как в окне персонажа):"
                                or "Урон по школам (в расчете - лучшая):", .6, .8, 1, true)
                            schoolLines(tip, P._spBy, false, school)
                        end
                    end
                    -- avoidance: its parts, and the same against a raid boss
                    if row.avoid then
                        local withBlock = key == "avoidBlock"
                        tip:AddLine(" ")
                        tip:AddDoubleLine("Промах по вам:", format("%.2f%%", P.missed or 0), .82, .86, .89, 1, 1, 1)
                        tip:AddDoubleLine("Уклонение:", format("%.2f%%", P.dodge or 0), .82, .86, .89, 1, 1, 1)
                        tip:AddDoubleLine("Парирование:", format("%.2f%%", P.parry or 0), .82, .86, .89, 1, 1, 1)
                        if withBlock then tip:AddDoubleLine("Блок:", format("%.2f%%", P.block or 0), .82, .86, .89, 1, 1, 1) end
                        tip:AddDoubleLine("Против босса 83 ур.:", format("%.2f%%", max(0, v - (withBlock and 2.4 or 1.8))), .82, .86, .89, 1, .82, 0)
                        tip:AddLine(withBlock and "Покрытие таблицы атаки: промах, уклонение, парирование и блок. Против рейдового босса каждое на 0.6% "
                            .. "меньше, поэтому кап 102.4%: тогда обычный удар по вам невозможен (только блок или мимо)."
                            or "Доля атак ближнего боя, которые не попадут вовсе. Промах: 5% и защита, с убывающей отдачей, как у уклонения "
                            .. "и парирования (коэффициенты Sirus). Против рейдового босса каждое из трех на 0.6% меньше.", .6, .6, .6, true)
                    end
                    -- haste: the rating's part, and what the game's window leaves out
                    local hp = P._haste and P._haste[key]
                    if hp then
                        tip:AddLine(" ")
                        tip:AddDoubleLine("От рейтинга:", format("%.2f%%", hp.rating), .82, .86, .89, 1, 1, 1)
                        if abs(hp.talents) > .005 then tip:AddDoubleLine("Таланты:", format("x %+g%%", A.round(hp.talents, 2)), .82, .86, .89, 1, 1, 1) end
                        if abs(hp.buffs) > .005 then tip:AddDoubleLine("Ауры и баффы:", format("x %+g%%", A.round(hp.buffs, 2)), .82, .86, .89, 1, 1, 1) end
                        if abs(hp.real - hp.rating) > .005 then
                            tip:AddDoubleLine("Всего:", format("%.2f%%", hp.real), .82, .86, .89, 1, 1, 1)
                            tip:AddLine(sheet and "Окно персонажа показывает только скорость от рейтинга - как и эта строка. «Настоящие статы» покажут всю."
                                or "Окно персонажа покажет только скорость от рейтинга.", .6, .6, .6, true)
                        end
                    end
                    if row.cap then
                        local cr = row.cr and CR_NAMES[row.cr]
                        if v < row.cap then
                            local need = cr and floor((row.cap - v) * stats.per(cr) + .99) or nil
                            tip:AddLine(format("До капа %s не хватает %s%s", row.pct and (row.cap .. "%") or row.cap,
                                row.pct and format("%.2f%%", row.cap - v) or A.num(row.cap - v, 1),
                                need and (" (" .. need .. " рейтинга)") or ""), 1, .8, .3, true)
                        else
                            local over = cr and floor((v - row.cap) * stats.per(cr)) or nil
                            tip:AddLine("Кап достигнут" .. (over and over > 0 and (", лишний рейтинг: " .. over) or ""), .25, 1, .25, true)
                        end
                    end
                    if row.hit then hitBreakdown(tip, row.hit) end
                    if mixed then tip:AddLine(A.mixedHint(row), 1, .8, .3, true) end
                    if switches(row) then tip:AddLine(A.deltaHint(row), .6, .6, .6, true) end
                    tip:AddLine("Глаз слева - скрыть или вернуть строку.", .6, .6, .6, true)
                end
                -- the item level in the colours Sirus gives it
                if key == "ilvl" then e.valueColor = A.ilvlHex(v) end
                rows[#rows + 1] = e
            end
        end
        if #rows > 0 then
            out[#out + 1] = A.groupHeader(g, groupHidden)
            for _, e in ipairs(rows) do out[#out + 1] = e end
        end
    end
    -- notes, only when there is something to say
    local notes = {}
    local B = S.buffs
    -- in the game's way of counting: what of this plan the character window does not show
    local hid = sheet and P._hidden
    if hid then
        local parts = {}
        if (hid.hit or 0) > .005 then parts[#parts + 1] = format("метк. +%.2f%%", hid.hit) end
        if (hid.haste or 0) > .005 then parts[#parts + 1] = format("скор. +%.2f%%", hid.haste) end
        if (hid.crit or 0) > .005 then parts[#parts + 1] = format("крит +%.2f%%", hid.crit) end
        if (hid.ap or 0) > .5 then parts[#parts + 1] = "АП +" .. A.num(hid.ap) end
        if #parts > 0 then
            notes[#notes + 1] = {kind = "text", label = "Скрыто игрой: " .. table.concat(parts, ", "), color = t.c.gold,
                onClick = function() A.setOpt("sheet", false); A.refresh() end,
                tip = function(tip)
                    tip:SetText("Чего не показывает окно персонажа")
                    tip:AddLine("Меткость от талантов, аур и дебаффов, скорость от талантов, аур и баффов, крит лучшей школы магии "
                        .. "и дебаффы на цели сервер добавляет в момент удара - в окне персонажа их нет. Свои ауры от талантов "
                        .. "(проки, облики) окно показывает, только пока они висят. Строки выше совпадают с окном персонажа, "
                        .. "поэтому этих прибавок в них тоже нет.", .82, .86, .89, true)
                    tip:AddLine("Щелчок - показать с ними («Настоящие статы»).", .6, .6, .6, true)
                end}
        end
    end
    for skill, n in pairs(S.res.noProf or {}) do
        local pr = buffs.profBySkill[skill]
        notes[#notes + 1] = {kind = "text", label = "Нет профессии «" .. (pr and pr.name or "?") .. "»: " .. n .. " не в расчете", color = "ff3b2b",
            onClick = function() if A.selectPage then A.selectPage("buffs") end end,
            tip = function(tip)
                tip:SetText("Профессия выключена у набора")
                tip:AddLine("Камни ювелира, чары «только для себя», чары колец или гнезда кузнеца, для которых у набора нет "
                    .. "профессии, отмечены красным и в характеристики не идут. Профессии набора - внизу вкладки «Баффы».", .82, .86, .89, true)
                tip:AddLine("Щелчок - открыть «Баффы».", .6, .6, .6, true)
            end}
    end
    if B and B.enabled then
        local n = 0
        for _ in pairs(buffs.cfg().sel) do n = n + 1 end
        notes[#notes + 1] = {kind = "text", label = "Баффы учтены: выбрано " .. n, color = t.c.good,
            onClick = function() if A.selectPage then A.selectPage("buffs") end end}
    end
    if S.plan.foreign then
        notes[#notes + 1] = {kind = "text", color = t.c.dim,
            label = S.plan.sameClass and "Чужой набор: расчет на вашем персонаже" or "Чужой набор: расчет на вашем персонаже, таланты ваши",
            tip = function(tip)
                tip:SetText("Чужой набор на вашем персонаже")
                tip:AddLine("Числа показывают, что дали бы эти вещи вам: раса, базовые характеристики, баффы и профессии взяты "
                    .. "у вашего персонажа" .. (S.plan.sameClass and "" or ", таланты тоже ваши") .. ". У владельца набора цифры в окне "
                    .. "персонажа будут другими. Сравнивать с ним напрямую можно уровень предметов, вещи, камни и чары.", .82, .86, .89, true)
            end}
    end
    if P._blockGuess then
        notes[#notes + 1] = {kind = "text", label = "Блок: оценка (щит сейчас не надет)", color = t.c.gold,
            tip = function(tip)
                tip:SetText("Блок посчитан по формуле")
                tip:AddLine("В наборе есть щит, а на персонаже его нет, поэтому шанс и величина блока взяты не из игры, а по общей "
                    .. "формуле: 5% и защита сверх уровня, половина силы без 10 и то, что дают вещи. Наденьте щит - цифры станут точными.",
                    .82, .86, .89, true)
            end}
    end
    if S.res.missing > 0 then
        notes[#notes + 1] = {kind = "text", label = "Загрузка предметов с сервера: " .. S.res.missing, color = t.c.dim}
    end
    if #notes > 0 then
        out[#out + 1] = {kind = "header", label = "Примечания"}
        for _, e in ipairs(notes) do out[#out + 1] = e end
    end
    return out
end

---------------------------------------------------------------- what differs
-- What gear a has beyond gear b: items to get, gems to cut, enchants to apply.
-- tp, tc: the talents of both, given only when they fit this character's trees.
local function owned(e)
    local where = presets.locate(e)
    if where == "bag" then return "в сумках" end
    if where == "worn" then return "надето" end
end

local function diffEntries(plan, cmp, cmpName, tp, tc)
    local t = A.theme
    local out = {}
    local itemRows, enchRows, socketRows, otherRows = {}, {}, {}, {}
    -- an item the character has just as the plan wants it (enchant and gems too): nothing to do with it
    local had
    local function exact(e)
        if not had then
            had = {}
            for _, x in ipairs(presets.bagItems()) do had[#had + 1] = x.entry end
            for _, def in ipairs(A.SLOTS) do
                local w = S.equipped and S.equipped[def.slot]
                if w then had[#had + 1] = w end
            end
        end
        for _, x in ipairs(had) do if items.same(x, e) then return true end end
        return false
    end
    local function enchText(id)
        local en = D.ench[id]
        return en and en[1] or ("#" .. id), en
    end
    local function gemOf(e, i)
        local id = e.gems and e.gems[i] or 0
        if id <= 0 then return nil end
        local g = items.socketGem(e, i)
        return (g and g.name) or ("#" .. id), g
    end
    -- gems to cut: a gem cannot be taken out of an item, so one counts as had only where the
    -- very item the plan keeps holds it in the very socket
    local need, hint = {}, {}
    for _, def in ipairs(A.SLOTS) do
        local a, b = plan[def.slot], cmp[def.slot]
        local kept = a and b and a.id == b.id
        local ready = a and not kept and exact(a)
        if not items.same(a, b) then
            local before = #itemRows + #enchRows + #socketRows + #otherRows
            if a and not kept then
                local name, q = items.name(a.id)
                local status = owned(a)
                itemRows[#itemRows + 1] = {kind = "text", label = def.name .. ": " .. hex(A.qualityHex(q)) .. (name or ("#" .. a.id)) .. "|r",
                    right = status or "нет", deltaColor = status and t.c.good or t.c.warn,
                    tip = function() A.tipItem(GameTooltip:GetOwner() or panel, a, nil, def.slot) end}
            elseif not a and b then
                local name = items.name(b.id)
                itemRows[#itemRows + 1] = {kind = "text", label = def.name .. ": снять", color = t.c.dim,
                    tip = name and function(tip) tip:SetText("Снять: " .. name, 1, 1, 1, 1, true) end or nil}
            elseif kept and (a.suffix or 0) ~= (b.suffix or 0) then
                otherRows[#otherRows + 1] = {kind = "text", label = def.name .. ": другие случайные свойства", color = t.c.warn}
            end
            -- enchants: a new one to apply (a new item has to be enchanted anew, even with the
            -- same enchant, unless the character has it ready), one to take off
            local ea, eb = a and (a.ench or 0) or 0, b and (b.ench or 0) or 0
            if a and ea > 0 and not ready and (not kept or ea ~= eb) then
                local text, en = enchText(ea)
                local skill = en and en[5] or 0
                local note = skill > 0 and gear.PROF_NAME[skill] or nil
                local old = kept and eb > 0 and enchText(eb) or nil
                enchRows[#enchRows + 1] = {kind = "text", label = def.name .. ": " .. text, color = t.c.good,
                    right = note and (buffs.hasProf(skill) and "есть" or "нужна проф.") or nil,
                    deltaColor = note and (buffs.hasProf(skill) and t.c.good or t.c.warn) or nil,
                    tip = function(tip)
                        tip:SetText(text, .25, 1, .25, 1, true)
                        local apply = D.apply[ea]
                        if apply and apply[1] then tip:AddLine(apply[1][2], 1, 1, 1, true) end
                        if note then tip:AddLine("Требуется: " .. note .. (en[6] and en[6] > 0 and (" (" .. en[6] .. ")") or ""), 1, .8, .3) end
                        if old then tip:AddLine("Вместо: " .. old, .6, .6, .6, true) end
                    end}
            elseif kept and ea == 0 and eb > 0 then
                local old = enchText(eb)
                enchRows[#enchRows + 1] = {kind = "text", label = def.name .. ": без чар", color = t.c.dim, right = "снять",
                    tip = function(tip)
                        tip:SetText("Чары убраны", 1, 1, 1)
                        tip:AddLine("Было: " .. old, .6, .6, .6, true)
                    end}
            end
            -- the added socket of the same item (the belt's buckle, the smith's)
            if kept and (a.extra and true or false) ~= (b.extra and true or false) then
                local what = def.buckle and "пряжку" or "гнездо кузнеца"
                otherRows[#otherRows + 1] = {kind = "text", label = def.name .. ": " .. (a.extra and "добавить " or "убрать ") .. what,
                    color = a.extra and t.c.good or t.c.dim}
            end
            -- the same item, socket by socket: a gem set, changed, moved or taken out
            if kept then
                local n = math.max(items.socketSpan(a, def.slot), items.socketSpan(b, def.slot))
                for i = 1, n do
                    local ga, gb = a.gems and a.gems[i] or 0, b.gems and b.gems[i] or 0
                    if ga ~= gb then
                        local newName, g = gemOf(a, i)
                        local oldName = gemOf(b, i)
                        socketRows[#socketRows + 1] = {kind = "text",
                            label = def.name .. ", гн. " .. i .. ": " .. (newName and (hex(A.qualityHex(g and g.quality)) .. newName .. "|r") or "убрать камень"),
                            color = newName and t.c.ink or t.c.dim,
                            tip = function(tip)
                                tip:SetText(def.name .. ", гнездо " .. i, 1, 1, 1)
                                tip:AddLine("Стало: " .. (newName or "пусто"), .25, 1, .25, true)
                                tip:AddLine("Было: " .. (oldName or "пусто"), .6, .6, .6, true)
                            end}
                    end
                end
            end
            -- nothing above says how the slot differs: say that it does (never a false "no difference")
            if before == #itemRows + #enchRows + #socketRows + #otherRows then
                otherRows[#otherRows + 1] = {kind = "text", label = def.name .. ": отличается", color = t.c.dim}
            end
        end
        if a and not ready then
            for i = 1, items.socketSpan(a, def.slot) do
                local id = a.gems and a.gems[i] or 0
                if id > 0 and not (kept and (b.gems and b.gems[i] or 0) == id) then
                    need[id] = (need[id] or 0) + 1
                    if a.gemItems and a.gemItems[i] then hint[id] = a.gemItems[i] end
                end
            end
        end
    end
    local gemRows = {}
    for id, n in pairs(need) do
        local g = hint[id] and items.gemItem(hint[id]) or items.gem(id)
        gemRows[#gemRows + 1] = {kind = "text", label = n .. " x " .. hex(A.qualityHex(g and g.quality)) .. (g and g.name or ("#" .. id)) .. "|r",
            sortKey = (g and g.name) or "",
            tip = function(tip)
                if g and g.id then tip:SetHyperlink("item:" .. g.id) else tip:SetText(g and g.name or ("#" .. id)) end
            end}
    end
    table.sort(gemRows, function(x, y) return x.sortKey < y.sortKey end)
    local function section(name, rows)
        if #rows == 0 then return end
        out[#out + 1] = {kind = "header", label = name .. " (" .. #rows .. ")"}
        for _, r in ipairs(rows) do out[#out + 1] = r end
    end
    section("Предметы", itemRows)
    section("Камни: достать", gemRows)
    section("Гнезда", socketRows)
    section("Чары", enchRows)
    section("Прочее", otherRows)
    if tp and tc and not talents.same(tp, tc) then
        out[#out + 1] = {kind = "header", label = "Таланты"}
        out[#out + 1] = {kind = "text", label = talents.summary(tp) .. "  вместо  " .. talents.summary(tc)}
    end
    if #out == 0 then
        out[1] = {kind = "text", label = "В вещах, камнях и чарах отличий с «" .. (cmpName or "") .. "» нет.", color = t.c.dim}
    end
    return out
end
-- the comparison tab lists the same for any two sets of gear
A.diffEntries = diffEntries

---------------------------------------------------------------- buffs as icons
local buffArea, buffIcons, buffHeads = nil, {}, {}

local function buffTip(self)
    local b = self.buff
    if not b then return end
    local B = S.buffs
    local found = B and B.found or {}
    local c = buffs.cfg()
    local mixed = b.mix and buffs.mixFor(b.key, B and B.mix or {})
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(b.name)
    GameTooltip:AddLine(buffs.describe(b, found, mixed), .25, 1, .25, true)
    if b.mix then
        local bonus = buffs.describe(b, found, mixed or true, true)
        if mixed then GameTooltip:AddLine("С бонусом миксологии: " .. bonus, .88, .5, .09, true)
        -- the box is on, but the worn flask's own tooltip says its recipe is not learnt
        elseif B and B.mix and B.mix[b.key] == false and buffs.alchemy() then
            GameTooltip:AddLine("Рецепт этого настоя не изучен: бонус миксологии " .. bonus .. " не действует.", .6, .6, .6, true)
        else GameTooltip:AddLine("Алхимику с рецептом еще " .. bonus .. " (профессия «Алхимия» внизу страницы).", .6, .6, .6, true) end
    end
    if found[b.key] then
        GameTooltip:AddLine("Сейчас на вас" .. (type(found[b.key]) == "table" and " (размер взят из баффа)" or ""), .6, .8, 1)
    end
    if buffs.ownKeys(S.planTalents)[b.key] then
        if buffs.ownCounted() then
            GameTooltip:AddLine("Своя аура: дают таланты набора, учитывается всегда (галочка «Свои ауры»).", .4, .8, 1, true)
        elseif buffs.ownOn() then
            GameTooltip:AddLine("Своя аура от талантов набора. В режиме «Тултип WoW» считается, только пока висит на персонаже (или выбрана здесь).", .4, .8, 1, true)
        end
    end
    if b.target then GameTooltip:AddLine("Дебафф на цели: действует против цели.", .82, .86, .89, true) end
    if b.short then GameTooltip:AddLine("Действует 40 секунд: для пиковых значений.", 1, .8, .3, true) end
    if c.enabled and c.sel[b.key] and B and B.sel and B.sel.list and not B.sel.list[b.key] then
        GameTooltip:AddLine("Не складывается с более сильным баффом того же вида.", 1, .6, .3, true)
    end
    if not c.enabled then GameTooltip:AddLine("Щелчок включит учет баффов.", 1, .8, .3, true) end
    GameTooltip:AddLine("Щелчок - выбрать или убрать.", .6, .6, .6)
    GameTooltip:Show()
end

-- Under the buffs: the allied race's gift, the professions of the set and what the race gives
-- by itself. Sections of icons like the buffs': a click switches a profession of the set or
-- the gift it is counted with (Buffs.lua: cfg.prof, cfg.racial). The zodiac sign's passive is
-- no choice of a set: the one on the character counts as it is.
local extraHeads, extraIcons = {}, {}
local function racialList()
    local ok, list = pcall(function() return A.racials and A.racials.list and A.racials.list() end)
    return (ok and type(list) == "table") and list or {}
end
local GIFT_NAME = {sp = "сила заклинаний", ap = "сила атаки", sta = "выносливость"}
-- {{title, items = {{prof = profession} or {racial = entry}}}, ...}
local function extraSections()
    local out = {}
    local ok, gift = pcall(A.racials.allied)
    if ok and gift.options[1] then
        local kind = buffs.gift()
        local sg = {title = "Союзная раса: выключена", items = {}}
        for i, e in ipairs(gift.options) do
            sg.items[i] = {racial = e}
            if e.kind == kind then sg.title = "Союзная раса: " .. GIFT_NAME[kind] .. " +" .. e.value end
        end
        out[1] = sg
    end
    local sec, on, unknown = {items = {}}, 0, 0
    for _, p in ipairs(buffs.PROFS) do
        sec.items[#sec.items + 1] = {prof = p}
        local v = buffs.hasProf(p.skill)
        if v then on = on + 1 elseif v == nil then unknown = unknown + 1 end
    end
    sec.title = "Профессии набора (есть " .. on .. (unknown > 0 and (", под вопросом " .. unknown) or "") .. ")"
    out[#out + 1] = sec
    -- (one that changes no number here is not worth an icon)
    local always = {}
    for _, e in ipairs(racialList()) do
        if not e.choice and stats.racialCounts(e) then always[#always + 1] = {racial = e} end
    end
    if #always > 0 then out[#out + 1] = {title = "Расовые", items = always} end
    return out
end
-- is the set counted with this gift, is it seen on the character, is it set by hand (true),
-- switched off by hand (false) or neither (nil)
local function racialState(it)
    local e = it.racial
    if not e.kind then return true, true, nil end
    local a, kind, mine = A.racials.allied(), buffs.gift()
    local hand
    if buffs.cfg().racial then
        if kind == e.kind then hand = true elseif not kind and mine == e.kind then hand = false end
    end
    return kind == e.kind, a.actual == e.kind, hand
end
local function extraTip(self)
    local it = self.item
    if not it then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if it.prof then
        local p = it.prof
        local on, real, over = buffs.hasProf(p.skill), buffs.realProf(p.skill), buffs.profOverride(p.skill)
        GameTooltip:SetText(p.name)
        GameTooltip:AddLine(p.gives, .25, 1, .25, true)
        if p.skill == 171 then
            GameTooltip:AddLine("По подсказкам Sirus это прибавка, а не x2: +70 СПД, +120 АП, +30 маны за 5 с, +900 здоровья, "
                .. "+60 устойчивости. Нужен рецепт настоя.", .82, .86, .89, true)
        end
        local foreign = S.plan and S.plan.foreign and p.skill ~= 171
        if on == nil then
            GameTooltip:AddLine("Под вопросом: по вещам этого игрока не видно, есть ли у него профессия. Ничего не запрещается, "
                .. "бонус профессии не считается.", 1, .8, .3, true)
        else
            GameTooltip:AddLine((on and "Есть" or "Нет") .. (over ~= nil and ": задано вручную для этого набора"
                or (foreign and ": видно по вещам игрока (камень, чары или гнездо мастера)" or ": как у персонажа"))
                .. ((over ~= nil and not foreign) and (real and " (у персонажа она есть)." or " (у персонажа ее нет).") or "."),
                on and .4 or 1, on and .8 or .5, on and 1 or .3, true)
        end
        local n = S.res and S.res.noProf and S.res.noProf[p.skill]
        if n then
            GameTooltip:AddLine("В наборе " .. n .. " шт. требуют эту профессию: они отмечены красным и в расчете не участвуют.", 1, .3, .25, true)
        end
        if foreign and buffs.autoProf(p.skill) == nil then
            GameTooltip:AddLine("Щелчок по кругу: есть - нет - под вопросом. У каждого сохраненного набора профессии свои.", .6, .6, .6, true)
        else
            GameTooltip:AddLine("Щелчок - " .. (on and "выключить" or "включить") .. ". Набор считается так, будто профессия "
                .. (on and "исчезла" or "есть") .. "; у каждого сохраненного набора профессии свои.", .6, .6, .6, true)
        end
    else
        local e = it.racial
        -- the game's own words for the spell; a client that cannot link it gets the name
        if not pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. e.spell) or GameTooltip:NumLines() == 0 then
            GameTooltip:SetText(e.name or ("#" .. e.spell))
        end
        GameTooltip:AddLine(" ")
        if not e.kind then
            GameTooltip:AddLine("Расовая способность: действует всегда и участвует в расчете.", .25, 1, .25, true)
        else
            local a = A.racials.allied()
            local on, actual = racialState(it)
            GameTooltip:AddLine("Союзная раса: +" .. e.value .. " (" .. GIFT_NAME[e.kind] .. "). Из трех прибавок действует одна.", .25, 1, .25, true)
            if actual then GameTooltip:AddLine("Сейчас на персонаже.", .4, .8, 1, true) end
            if on then GameTooltip:AddLine("Набор считается с ней.", .4, .8, 1, true) end
            if not a.own then
                GameTooltip:AddLine("Ваша раса не союзная: можно посмотреть, что было бы с этой прибавкой.", 1, .8, .3, true)
            elseif not a.actual then
                GameTooltip:AddLine("Игра не показала, какую прибавку вы выбрали. Отметьте свою: цифры от этого не изменятся, "
                    .. "она уже есть в характеристиках персонажа.", 1, .8, .3, true)
            end
            GameTooltip:AddLine((on and "Щелчок - выключить." or "Щелчок - посчитать набор с этой прибавкой.")
                .. " У каждого сохраненного набора выбор свой.", .6, .6, .6, true)
        end
    end
    GameTooltip:Show()
end
local function extraClick(self)
    local it = self.item
    if not it then return end
    if it.prof then
        local skill = it.prof.skill
        if buffs.autoProf(skill) == nil then
            -- in question by itself: yes, no, and back to the question
            local over = buffs.profOverride(skill)
            local nextV = nil
            if over == nil then nextV = true elseif over == true then nextV = false end
            buffs.setProfRaw(skill, nextV)
        else
            buffs.setProf(skill, not buffs.hasProf(skill))
        end
    elseif it.racial.kind then
        local a, kind = A.racials.allied(), it.racial.kind
        -- the one in effect: off; the character's own: back to it as it is
        if racialState(it) then
            if a.own then buffs.setGift(false) else buffs.setGift(nil) end
        elseif a.actual == kind then buffs.setGift(nil)
        else buffs.setGift(kind) end
    else
        return
    end
    PlaySound("igMainMenuOptionCheckBoxOn")
    extraTip(self)
end
local function extraIcon(i)
    local btn = extraIcons[i]
    if btn then return btn end
    btn = CreateFrame("Button", nil, buffArea)
    btn:SetWidth(ICON); btn:SetHeight(ICON)
    btn:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
    btn.tex = btn:CreateTexture(nil, "ARTWORK")
    btn.tex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1); btn.tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    btn.tex:SetTexCoord(.08, .92, .08, .92)
    btn.hl = btn:CreateTexture(nil, "HIGHLIGHT"); btn.hl:SetAllPoints(btn.tex); btn.hl:SetTexture(A.white); btn.hl:SetVertexColor(1, 1, 1, .2)
    btn.dot = ui.solid(btn, "OVERLAY")
    btn.dot:SetWidth(6); btn.dot:SetHeight(6)
    btn.dot:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
    -- "?": a profession that cannot be told from the other player's gear
    btn.ask = ui.text(btn, "text", "OVERLAY")
    btn.ask:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn.ask:SetText("?")
    btn.ask:Hide()
    btn:SetScript("OnClick", extraClick)
    btn:SetScript("OnEnter", extraTip)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    extraIcons[i] = btn
    return btn
end
local function extraHead(i)
    local h = extraHeads[i]
    if not h then h = ui.text(buffArea, "small"); extraHeads[i] = h end
    return h
end
-- bright: the set has it; the dot: the character has it; the border: gold as it is on the
-- character, the accent colour set by hand, red switched off by hand
local function paintExtras()
    local t = A.theme
    for _, h in ipairs(extraHeads) do h:SetTextColor(A.rgb(t.c.accent)) end
    -- the captions say what is on
    for i, sec in ipairs(extraSections()) do if extraHeads[i] then extraHeads[i]:SetText(sec.title) end end
    for _, btn in ipairs(extraIcons) do
        local it = btn.item
        if it and btn:IsShown() then
            local icon, on, dot, edge, ask
            if it.prof then
                local p = it.prof
                local _, _, tex = GetSpellInfo(p.spell)
                local over = buffs.profOverride(p.skill)
                local foreign = S.plan and S.plan.foreign and p.skill ~= 171
                icon, on = tex, buffs.hasProf(p.skill)
                ask = on == nil
                -- the dot: this character has it; on another player's set: his gear proves it
                dot = (foreign and buffs.autoProf(p.skill) == true) or (not foreign and buffs.realProf(p.skill))
                edge = (over == true and t.c.accent) or (over == false and "ff3b2b") or (on and t.c.gold) or "202020"
            else
                local e = it.racial
                local inEffect, actual, hand = racialState(it)
                icon, on, dot = e.icon, inEffect, actual and e.kind ~= nil
                edge = (hand and t.c.accent) or (hand == false and "ff3b2b") or (on and t.c.gold) or "202020"
            end
            btn.tex:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            btn.tex:SetDesaturated(not on)
            btn.tex:SetAlpha(on and 1 or .35)
            btn:SetBackdropColor(0, 0, 0, .8)
            btn:SetBackdropBorderColor(A.rgb(edge))
            ui.show(btn.dot, dot and true or false)
            ui.tint(btn.dot, t.c.good, 1)
            ui.show(btn.ask, ask and true or false)
            btn.ask:SetTextColor(A.rgb(t.c.gold))
        end
    end
end

-- the icons in rows as long as the page is wide: a caption, then the icons of each
-- section; returns their height (place: false only measures)
local function flowBuffs(w, place)
    local perRow = max(1, floor((w + GAP) / (ICON + GAP)))
    local y = 0
    for _, sec in ipairs(buffs.SECTIONS) do
        -- a section with nothing for this class (the own buffs of another) takes no room
        local count = 0
        for _, btn in ipairs(buffIcons) do if btn.buff.section == sec.key then count = count + 1 end end
        if place then
            local h = buffHeads[sec.key]
            ui.show(h, count > 0)
            h:ClearAllPoints(); h:SetPoint("TOPLEFT", buffArea, "TOPLEFT", 2, -y)
        end
        if count > 0 then
            y = y + 15
            local n = 0
            for _, btn in ipairs(buffIcons) do
                if btn.buff.section == sec.key then
                    if place then
                        local col, row = n % perRow, floor(n / perRow)
                        btn:ClearAllPoints()
                        btn:SetPoint("TOPLEFT", buffArea, "TOPLEFT", col * (ICON + GAP), -(y + row * (ICON + GAP)))
                    end
                    n = n + 1
                end
            end
            y = y + max(1, math.ceil(n / perRow)) * (ICON + GAP) + 4
        end
    end
    -- the professions of the set and the race's passives under the buffs
    local n = 0
    for si, sec in ipairs(extraSections()) do
        if place then
            local h = extraHead(si)
            h:SetText(sec.title); h:Show()
            h:ClearAllPoints(); h:SetPoint("TOPLEFT", buffArea, "TOPLEFT", 2, -y)
        end
        y = y + 15
        for i, it in ipairs(sec.items) do
            n = n + 1
            if place then
                local btn = extraIcon(n)
                btn.item = it
                local col, row = (i - 1) % perRow, floor((i - 1) / perRow)
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", buffArea, "TOPLEFT", col * (ICON + GAP), -(y + row * (ICON + GAP)))
                btn:Show()
            end
        end
        y = y + math.ceil(#sec.items / perRow) * (ICON + GAP) + 4
        if place then extraHeads.used = si end
    end
    if place then
        for i = n + 1, #extraIcons do extraIcons[i]:Hide() end
        for i = (extraHeads.used or 0) + 1, #extraHeads do extraHeads[i]:Hide() end
    end
    if place then buffArea:SetWidth(w); buffArea:SetHeight(y) end
    return y
end

local function buildBuffIcons()
    buffArea = CreateFrame("Frame", nil, buffPage)
    for _, sec in ipairs(buffs.SECTIONS) do
        local h = ui.text(buffArea, "small")
        h:SetText(sec.name)
        buffHeads[sec.key] = h
    end
    for _, b in ipairs(buffs.LIST) do if buffs.shown(b) then
        local btn = CreateFrame("Button", nil, buffArea)
        btn:SetWidth(ICON); btn:SetHeight(ICON)
        btn:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
        btn.tex = btn:CreateTexture(nil, "ARTWORK")
        btn.tex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1); btn.tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        btn.tex:SetTexCoord(.08, .92, .08, .92)
        btn.hl = btn:CreateTexture(nil, "HIGHLIGHT"); btn.hl:SetAllPoints(btn.tex); btn.hl:SetTexture(A.white); btn.hl:SetVertexColor(1, 1, 1, .2)
        btn.dot = ui.solid(btn, "OVERLAY")
        btn.dot:SetWidth(6); btn.dot:SetHeight(6)
        btn.dot:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
        btn.buff = b
        btn:SetScript("OnClick", function(self)
            PlaySound("igMainMenuOptionCheckBoxOn")
            local c = buffs.cfg()
            if not c.enabled then c.enabled = true end
            buffs.toggle(self.buff.key)
            buffTip(self)
        end)
        btn:SetScript("OnEnter", buffTip)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        buffIcons[#buffIcons + 1] = btn
    end end
    flowBuffs(SIDE_W, true)
end

local function paintBuffIcons()
    local t = A.theme
    local c = buffs.cfg()
    local B = S.buffs
    local found = B and B.found or {}
    local counted = B and B.sel and B.sel.list or {}
    -- the own auras of the plan's talents: counted whatever is ticked
    local own = buffs.ownCounted() and buffs.ownKeys(S.planTalents) or {}
    for _, h in pairs(buffHeads) do h:SetTextColor(A.rgb(t.c.accent)) end
    for _, btn in ipairs(buffIcons) do
        local b = btn.buff
        btn.tex:SetTexture(buffs.icon(b))
        local mine = own[b.key] and true or false
        local on = (c.sel[b.key] or mine) and true or false
        local shadowed = c.enabled and on and not mine and not counted[b.key]
        btn.tex:SetDesaturated(not on)
        btn.tex:SetAlpha(on and ((c.enabled or mine) and 1 or .55) or .35)
        btn:SetBackdropColor(0, 0, 0, .8)
        local edge = (mine and t.c.accent) or (on and (shadowed and "ff8a2a" or t.c.gold)) or "202020"
        btn:SetBackdropBorderColor(A.rgb(edge))
        ui.show(btn.dot, found[b.key] ~= nil)
        ui.tint(btn.dot, t.c.good, 1)
    end
end

-- the buffs page: its checks and the icons
local function paintBuffPage()
    if not buffPage or S.page ~= "buffs" then return end
    local c = buffs.cfg()
    buffBox.enabled:Set(c.enabled)
    buffBox.own:Set(buffs.ownOn())
    buffBox.imp:Set(c.imp)
    paintBuffIcons()
    -- the chosen option of the sign may have changed: the icons follow
    flowBuffs(buffArea:GetWidth() > 0 and buffArea:GetWidth() or SIDE_W, true)
    paintExtras()
end

---------------------------------------------------------------- panel
-- the list starts under the tab's own controls: the comparison has a line of captions more
local function placeList()
    if not side.height then return end
    local y = S.side == "compare" and CMP.top or (60 + MODE_H)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -y)
    -- the guild badge keeps the bottom corner
    list.visible = min(MAX_ROWS, floor((side.height - y - 4 - BADGE_H) / ROW_H))
    list:SetHeight(list.visible * ROW_H)
end

local function paint()
    if not panel then return end
    local t = A.theme
    -- "Отличия" became a part of the comparison; the buffs a page of the left side
    if S.side == "diff" then S.side = "compare" end
    if S.side == "buffs" then
        S.side = "stats"
        if A.selectPage then A.selectPage("buffs") end
        paintBuffPage()
    end
    if S.side ~= "compare" then S.side = "stats" end
    for _, b in ipairs(tabs) do b:SetPrimary(b.key == S.side) end
    local isStats, isCmp = S.side == "stats", S.side == "compare"
    ui.show(cmpPicker, isStats); ui.show(cmpPicker.caption, isStats)
    ui.show(eyeToggle, isStats); ui.show(pinBtn, isStats)
    modeSwitch:Set(stats.sheetMode() and "sheet" or "real")
    A.compare.show(isCmp)
    placeList()
    if isCmp then
        list:SetData(A.compare.paint(), side.keepScroll)
        side.keepScroll = true
    elseif isStats then
        cmpPicker:Set(S.compare)
        local _, pinName = pinView()
        cmpPicker:SetLabel(pinName or S.cmpName or "Надето сейчас")
        cmpPicker.labelled = nil
        pinBtn:SetIcon(pinName and "lock" or "unlock")
        pinBtn.hex = pinName and t.c.accent or t.c.btnOff
        pinBtn:refresh()
        pinBtn.tipTitle = pinName and "Снять фиксацию" or "Зафиксировать статы"
        pinBtn.tipBody = pinName and (pinName .. ": разница считается от чисел, запомненных в этот момент. Щелчок - снова сравнивать с выбранным набором.")
            or "Запомнить числа набора как они есть сейчас: дальше столбец разницы считается от них, что бы вы ни меняли - вещи, чары, таланты, баффы. Замок закрыт, пока фиксация действует."
        local hiddenN = A.hiddenCount()
        eyeToggle:SetIcon(A.opt("showHidden") and "eye" or "eyeoff")
        eyeToggle.hex = hiddenN > 0 and t.c.accent or t.c.btnOff
        eyeToggle:refresh()
        eyeToggle.tipTitle = A.opt("showHidden") and "Спрятать отмеченные" or ("Показать скрытые (" .. hiddenN .. ")")
        list:SetData(statEntries(), side.keepScroll)
        side.keepScroll = true
    end
end

function side.select(key)
    S.side = key
    side.keepScroll = false
    A.refresh()
end
A.selectSide = side.select

-- One hit area. The position of the thumb and the selected label both
-- indicate the current mode, including when the theme or tab changes.
local function makeModeSwitch(parent)
    local b = CreateFrame("Button", "ArimArmoryStatMode", parent)
    b:SetWidth(SIDE_W - 8); b:SetHeight(22)
    b:RegisterForClicks("LeftButtonUp")
    local border = ui.solid(b, "BACKGROUND")
    border:SetWidth(38); border:SetHeight(16); border:SetPoint("CENTER", b, "CENTER", -13, 0)
    local track = ui.solid(b, "BORDER")
    track:SetPoint("TOPLEFT", border, "TOPLEFT", 1, -1)
    track:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -1, 1)
    local thumb = ui.solid(b, "ARTWORK")
    thumb:SetWidth(14); thumb:SetHeight(10)
    local left = ui.line(b, "small", 103)
    left:SetPoint("RIGHT", border, "LEFT", -8, 0); left:SetJustifyH("RIGHT")
    left:SetText("Тултип WoW")
    local right = ui.line(b, "small", 129)
    right:SetPoint("LEFT", border, "RIGHT", 8, 0); right:SetJustifyH("LEFT")
    right:SetText("Настоящие статы")
    function b:Set(value)
        self.value = value
        local t = A.theme
        if not t then return end
        local real = value == "real"
        local point = real and "RIGHT" or "LEFT"
        thumb:ClearAllPoints()
        thumb:SetPoint(point, track, point, real and -2 or 2, 0)
        ui.tint(border, self.over and t.c.ink or (real and t.c.accent or t.c.dim))
        ui.tint(track, real and "72531b" or "292d35")
        ui.tint(thumb, real and t.c.accent or t.c.ink)
        left:SetTextColor(A.rgb(real and t.c.dim or t.c.accent))
        right:SetTextColor(A.rgb(real and t.c.accent or t.c.dim))
        self.tipTitle = real and "Настоящие статы" or "Тултип WoW"
        self.tipBody = (real and "Боевые значения с талантами, баффами и эффектами на цели. Меткость разделена по источникам. Крит заклинаний берётся по лучшей школе."
            or "Значения для сверки с окном персонажа. Меткость и скорость от рейтинга. Для заклинаний берётся наименьшее значение по школам.")
            .. (real and "\nНажмите для сверки с окном WoW." or "\nНажмите для расчёта боевых значений.")
    end
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then return end
        local sheet = not stats.sheetMode()
        A.setOpt("sheet", sheet)
        self:Set(sheet and "sheet" or "real")
        GameTooltip:Hide()
        PlaySound(sheet and "igMainMenuOptionCheckBoxOff" or "igMainMenuOptionCheckBoxOn")
        A.refresh()
    end)
    b:SetScript("OnEnter", function(self) self.over = true; self:Set(self.value) end)
    b:SetScript("OnLeave", function(self) self.over = nil; self:Set(self.value) end)
    ui.tip(b, "Режим расчёта")
    b:Set(stats.sheetMode() and "sheet" or "real")
    return b
end

function A.buildSide(f)
    panel = CreateFrame("Frame", nil, f)
    panel:SetWidth(SIDE_W)
    tabs = {}
    -- at the right edge, away from the page tabs on the left (Экипировка | Таланты | Баффы):
    -- in the compact window the two rows would read as one
    local sideTabs = {{"stats", "Статы"}, {"compare", "Сравнение"}}
    for i, p in ipairs(sideTabs) do
        local b = ui.button(panel, p[2], function() side.select(p[1]) end)
        b:SetWidth(96); b:SetHeight(22); b.key = p[1]; b:SetChoice()
        b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(#sideTabs - i) * 100, 0)
        tabs[i] = b
    end
    cmpPicker = ui.listPicker(panel, 156, function() return A.presetOptions(true) end, function(key)
        S.compare = key
        -- a set chosen to compare with ends the pin
        if A.cdb then A.cdb.pin = nil end
        side.keepScroll = false
        A.refresh()
    end, {search = "Поиск набора", rows = 14, listWidth = 240})
    cmpPicker:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -48, -(30 + MODE_H))
    cmpPicker.caption = ui.text(panel, "small")
    cmpPicker.caption:SetPoint("RIGHT", cmpPicker, "LEFT", -6, 0)
    cmpPicker.caption:SetText("Сравнить с:")
    eyeToggle = ui.iconButton(panel, "eyeoff", 18, function()
        A.setOpt("showHidden", not A.opt("showHidden"))
        A.refresh()
    end)
    eyeToggle:SetPoint("LEFT", cmpPicker, "RIGHT", 6, 0)
    ui.tip(eyeToggle, "Показать скрытые", "Строки и блоки, скрытые глазом, видны или нет.")
    -- the lock: the change column counts from the numbers as they are now
    pinBtn = ui.iconButton(panel, "unlock", 18, function() A.pinStats(not A.statsPinned()) end)
    pinBtn:SetPoint("LEFT", eyeToggle, "RIGHT", 4, 0)
    ui.tip(pinBtn, "Зафиксировать статы")
    modeSwitch = makeModeSwitch(panel)
    modeSwitch:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -26)
    -- the comparison: two pickers, a swap and the column captions (made on its first visit)
    A.compare.build(panel)
    -- the guild's badge, small and dimmed in the bottom corner; full under the mouse
    A.primeBadge(panel, BADGE_H - 4):SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -2, 0)

    -- the buffs page (Экипировка | Таланты | Баффы): its controls, then the icons
    buffPage = CreateFrame("Frame", nil, f)
    buffPage:Hide()
    buffBox = CreateFrame("Frame", nil, buffPage)
    buffBox:SetPoint("TOPLEFT", buffPage, "TOPLEFT", 0, 0)
    buffBox:SetWidth(SIDE_W); buffBox:SetHeight(70)
    buffBox.enabled = ui.check(buffBox, "Учитывать баффы в итоге", function(v)
        buffs.cfg().enabled = v
        if v and not next(buffs.cfg().sel) then buffs.selectPresent() end
        A.fire("BUFFS_CHANGED")
    end)
    buffBox.enabled:SetPoint("TOPLEFT", buffBox, "TOPLEFT", 2, -2); buffBox.enabled:SetWidth(180)
    ui.tip(buffBox.enabled, "Баффы в итоговых характеристиках",
        "Выключено: итог как сейчас на персонаже. Включено: баффы, которые висят на вас, убираются, а выбранные - добавляются.")
    buffBox.own = ui.check(buffBox, "Свои ауры", function(v) buffs.setOwn(v) end)
    buffBox.own:SetPoint("TOPLEFT", buffBox, "TOPLEFT", 190, -2); buffBox.own:SetWidth(100)
    ui.tip(buffBox.own, "Свои ауры",
        "Ауры, которые дают таланты персонажа: «Вожак стаи», «Аура меткого выстрела», «Сила поганища», «Цепкие ледяные когти», "
        .. "облик лунного совуха, «Скорое возмездие», «Улучшенная аура благочестия». Учитываются всегда, даже без учета баффов, "
        .. "и по талантам набора: снимете талант в планировщике - уйдет и аура. Благословения, тотемы и настои выбираются вручную.")
    buffBox.imp = ui.check(buffBox, "С улучшающими талантами", function(v) buffs.cfg().imp = v; A.fire("BUFFS_CHANGED") end)
    buffBox.imp:SetPoint("TOPLEFT", buffBox.enabled, "BOTTOMLEFT", 0, -2); buffBox.imp:SetWidth(200)
    ui.tip(buffBox.imp, "Улучшенные баффы",
        "Значения с талантами (улучшенная стойкость, знак, благословения, тотемы). Для баффов, которые сейчас на вас, размер берется из самого баффа.")
    buffBox.buttons = {}
    for i, p in ipairs({{"Как сейчас", buffs.selectPresent, "Выбрать то, что висит на персонаже."},
        {"Полный рейд", buffs.selectRaid, "Лучший бафф каждого вида и дебаффы на цели."},
        {"Снять все", buffs.clear, "Без баффов и без еды: голые характеристики набора. Еда, которая сейчас на персонаже, "
            .. "тоже снимается; вернуть ее - «Как сейчас» или отметить блюдо. Свои ауры от талантов считаются отдельно (отметка «Свои ауры»)."}}) do
        local b = ui.button(buffBox, p[1], function()
            buffs.cfg().enabled = true
            p[2]()
        end)
        b:SetWidth(94); b:SetHeight(20)
        b:SetPoint("TOPLEFT", buffBox, "TOPLEFT", (i - 1) * 98, -44)
        ui.tip(b, p[1], p[3])
        buffBox.buttons[i] = b
    end
    buildBuffIcons()
    buffArea:SetPoint("TOPLEFT", buffPage, "TOPLEFT", 0, -BUFF_TOP)

    list = makeList(panel)
    A.views.side = {paint = paint}
    A.views.buffs = {paint = paintBuffPage}
end

function A.showSide(on) if panel then ui.show(panel, on) end end

function A.layoutSide(f, x, top)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", f, "TOPLEFT", x, -top)
    side.height = f:GetHeight() - top - 10
    panel:SetHeight(side.height)
    placeList()
    -- the window's height follows the gear page: as many rows as fit now
    list:SetData(list.data, true)
end

function A.showBuffs(on) if buffPage then ui.show(buffPage, on) end end
-- the height the buffs page needs at a width
function A.buffsHeight(w) return buffArea and (BUFF_TOP + flowBuffs(w)) or 0 end
function A.layoutBuffs(f, x, y, w, h)
    if not buffPage then return end
    buffPage:ClearAllPoints()
    buffPage:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    buffPage:SetWidth(w); buffPage:SetHeight(h)
    flowBuffs(w, true)
end

A.listen("PLAYER_BUFFS_CHANGED", function() if S.page == "buffs" and A.window and A.window:IsShown() then A.refresh() end end)
