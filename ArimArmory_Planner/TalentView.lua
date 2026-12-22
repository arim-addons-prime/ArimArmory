local A = ArimArmory
-- The talent page: the three trees of the plan, editable point by point, the
-- talent groups of the character to start from, and the glyphs. Another class's
-- talents (an inspected player) are drawn from their snapshot, only to look at.
local ui, talents = A.ui, A.talents
local S = A.state

local floor, max, min, format, ipairs, pairs, concat = math.floor, math.max, math.min, string.format, ipairs, pairs, table.concat

local CELL, ICON = 38, 30
local page, bottom = nil, {}
-- tree frames per layout ("own", or class and talent counts of another class); the one on screen
local sets, current = {}, nil
local geo     -- the last layout: {w, h}

-- the talents on the page: a plan of this character always has some; another player's
-- has none until the server sent them (a set saved by an older version holds this
-- character's as a stand-in: not shown as his)
local function planTalents()
    local p = S.plan
    if not p.talents and not p.foreign then p.talents = talents.capture() or talents.empty() end
    if p.foreign and not p.sameClass and talents.fits(p.talents) then return nil end
    return p.talents
end

local function limit()
    if not S.maxPoints or GetTime() - (S.maxAt or 0) > 10 then
        S.maxPoints, S.maxAt = talents.maxPoints(), GetTime()
    end
    return S.maxPoints
end

local function className(token)
    local names = LOCALIZED_CLASS_NAMES_MALE
    return (names and token and names[token]) or tostring(token or "?")
end

-- the comparison marks: only when both builds sit on this character's trees
local function cmpTalents(s)
    return talents.fits(s) and talents.fits(S.cmpTalents) and S.cmpTalents or nil
end

local function talentTip(btn)
    local tab, tl = btn.tab, btn.tl
    local s = planTalents()
    if not s then return end
    local r = talents.rank(s, tab, tl.index)
    local spell = talents.spell(tab, tl.index, max(1, r), s)
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    if spell then GameTooltip:SetHyperlink("spell:" .. spell) else GameTooltip:SetText(tl.name) end
    GameTooltip:AddLine(r > 0 and format("Ранг %d из %d", r, tl.max) or format("Не изучено (ранг 1 из %d)", tl.max), 1, .82, 0)
    if btn.readonly then
        GameTooltip:AddLine("Таланты другого класса: только просмотр.", .6, .6, .6, true)
        GameTooltip:Show()
        return
    end
    local st = talents.status(s)
    local why = st[tab] and st[tab].off[tl.index]
    -- a talent left without what it needs: it stays, red, and does not count
    if why == "tier" then
        local need, have = (tl.tier - 1) * 5, talents.workingAbove(s, tab, tl.tier, st)
        GameTooltip:AddLine(format("Не работает: в рядах выше нужно %d %s, а работает %d. В характеристиках не учтен.",
            need, A.plural(need, "очко", "очка", "очков"), have), 1, .3, .25, true)
    elseif why == "req" then
        local p = btn.tt.byIndex[tl.req]
        GameTooltip:AddLine(format("Не работает: нужен «%s» в полном ранге. В характеристиках не учтен.", p and p.name or "?"),
            1, .3, .25, true)
    end
    local other = cmpTalents(s)
    local cmp = other and talents.rank(other, tab, tl.index)
    if cmp and cmp ~= r then GameTooltip:AddLine(format("В «%s»: %d", S.cmpName or "сравнении", cmp), .6, .8, 1) end
    if r < tl.max and r > 0 then
        local nextSpell = talents.spell(tab, tl.index, r + 1, s)
        if nextSpell then GameTooltip:AddLine("Следующий ранг - наведите на ранг выше после добавления.", .6, .6, .6, true) end
    end
    if talents.canAdd(s, tab, tl.index, limit(), st) then GameTooltip:AddLine("Щелчок - добавить очко", .25, 1, .25)
    elseif r < tl.max and not why then GameTooltip:AddLine("Нельзя добавить: нужны очки в ветке или предыдущий талант", 1, .4, .3, true) end
    if r > 0 then
        local n = talents.breaks(s, tab, tl.index)
        GameTooltip:AddLine(n > 0 and format("Правый щелчок - убрать очко (перестанут работать: %d)", n)
            or "Правый щелчок - убрать очко", .82, .86, .89, true)
    end
    GameTooltip:Show()
end

local function buildTree(parent, tab, tt, readonly)
    local tr = CreateFrame("Frame", nil, parent)
    tr:SetWidth(4 * CELL); tr:SetHeight(tt.rows * CELL + 26)
    tr.tab, tr.tt = tab, tt
    tr.head = CreateFrame("Button", nil, tr)
    tr.head:SetHeight(20)
    tr.head:SetPoint("TOPLEFT", tr, "TOPLEFT", 0, 0); tr.head:SetPoint("TOPRIGHT", tr, "TOPRIGHT", 0, 0)
    tr.head.icon = tr.head:CreateTexture(nil, "ARTWORK")
    tr.head.icon:SetWidth(18); tr.head.icon:SetHeight(18)
    tr.head.icon:SetPoint("LEFT", tr.head, "LEFT", 0, 0)
    tr.head.icon:SetTexture(tt.icon)
    tr.head.text = ui.line(tr.head, "text", 4 * CELL - 24)
    tr.head.text:SetPoint("LEFT", tr.head, "LEFT", 22, 0)
    if not readonly then
        tr.head:RegisterForClicks("RightButtonUp")
        tr.head:SetScript("OnClick", function()
            if talents.points(planTalents(), tab) == 0 then return end
            A.edit(function() talents.clear(planTalents(), tab) end, "таланты: сброс ветки «" .. tt.name .. "»")
        end)
    end
    ui.tip(tr.head, tt.name, not readonly and "Правый щелчок - сбросить ветку." or nil)
    tr.buttons = {}
    tr.lines = {}
    local function pos(tier, col) return (col - 1) * CELL + (CELL - ICON) / 2, -(26 + (tier - 1) * CELL + (CELL - ICON) / 2) end
    -- prerequisite arrows first, under the icons
    for _, tl in ipairs(tt.list) do
        local p = tl.req and tt.byIndex[tl.req]
        if p then
            local x1, y1 = pos(p.tier, p.col)
            local x2, y2 = pos(tl.tier, tl.col)
            local segs = {}
            local function seg(ax, ay, bx, by)
                local l = ui.solid(tr, "BORDER")
                if ax == bx then
                    l:SetWidth(3); l:SetHeight(math.abs(ay - by))
                    l:SetPoint("TOPLEFT", tr, "TOPLEFT", ax - 1, max(ay, by))
                else
                    l:SetHeight(3); l:SetWidth(math.abs(ax - bx))
                    l:SetPoint("TOPLEFT", tr, "TOPLEFT", min(ax, bx), ay + 1)
                end
                segs[#segs + 1] = l
            end
            local cx1, cy1 = x1 + ICON / 2, y1 - ICON / 2
            local cx2, cy2 = x2 + ICON / 2, y2 - ICON / 2
            if p.col == tl.col then seg(cx1, cy1 - ICON / 2, cx2, cy2 + ICON / 2)
            elseif p.tier == tl.tier then seg(cx1 + (cx2 > cx1 and ICON / 2 or -ICON / 2), cy1, cx2, cy2)
            else seg(cx1, cy1, cx2, cy1); seg(cx2, cy1, cx2, cy2 + ICON / 2) end
            tr.lines[#tr.lines + 1] = {segs = segs, req = p, tl = tl}
        end
    end
    for _, tl in ipairs(tt.list) do
        local b = CreateFrame("Button", nil, tr)
        b:SetWidth(ICON); b:SetHeight(ICON)
        local x, y = pos(tl.tier, tl.col)
        b:SetPoint("TOPLEFT", tr, "TOPLEFT", x, y)
        b:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1); b.tex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
        b.tex:SetTexture(tl.icon); b.tex:SetTexCoord(.07, .93, .07, .93)
        b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(b.tex); b.hl:SetTexture(A.white); b.hl:SetVertexColor(1, 1, 1, .15)
        b.rankBg = ui.solid(b, "OVERLAY")
        b.rankBg:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 4, -4); b.rankBg:SetWidth(24); b.rankBg:SetHeight(13)
        b.rank = ui.text(b, "small")
        b.rank:SetPoint("CENTER", b.rankBg, "CENTER", 0, 0)
        b.rank:SetDrawLayer("OVERLAY", 7)
        b.mark = ui.icon(b, "dot", 10, "OVERLAY")
        b.mark:SetPoint("TOPLEFT", b, "TOPLEFT", -3, 3)
        b.tab, b.tl, b.tt, b.readonly = tab, tl, tt, readonly
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(self, button)
            if self.readonly then talentTip(self) return end
            -- a click that changes nothing (the last rank, a talent out of reach) is no edit:
            -- the worn set does not turn into an unsaved one and the undo gets no empty step
            local s, ok = planTalents(), nil
            if button == "RightButton" then
                if talents.rank(s, tab, tl.index) > 0 then
                    A.edit(function() ok = talents.remove(planTalents(), tab, tl.index) end, "таланты: «" .. tl.name .. "»")
                end
            elseif talents.canAdd(s, tab, tl.index, limit()) then
                local all = IsShiftKeyDown()
                A.edit(function()
                    local now = planTalents()
                    repeat
                        local added = talents.add(now, tab, tl.index, limit())
                        ok = ok or added
                    until not (all and added)
                end, "таланты: «" .. tl.name .. "»")
            end
            if ok then PlaySound("igMainMenuOptionCheckBoxOn") end
            talentTip(self)
        end)
        b:SetScript("OnEnter", talentTip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        tr.buttons[#tr.buttons + 1] = b
    end
    return tr
end

-- st: talents.status of the plan (empty for a tree only shown), cmp: the build to mark against
local function paintTree(tr, s, st, cmp, edit)
    local t = A.theme
    local x = st[tr.tab]
    local bad = x and x.n > 0
    tr.head.text:SetText(format("%s  |cff%s%d|r", tr.tt.name, bad and t.c.warn or t.c.gold, talents.points(s, tr.tab)))
    tr.head.text:SetTextColor(A.rgb(t.c.ink))
    local lim = edit and limit()
    for _, b in ipairs(tr.buttons) do
        local tl = b.tl
        local r = talents.rank(s, tr.tab, tl.index)
        local off = x and x.off[tl.index]
        local can = edit and talents.canAdd(s, tr.tab, tl.index, lim, st)
        b:SetBackdropColor(0, 0, 0, .8)
        local edge
        if off then edge = t.c.warn
        elseif r >= tl.max then edge = t.c.gold
        elseif r > 0 then edge = t.c.good
        elseif can then edge = "b0b0b0"
        else edge = "404040" end
        b:SetBackdropBorderColor(A.rgb(edge))
        local dim = (r == 0 and not can) or off
        b.tex:SetDesaturated(dim and true or false)
        b.tex:SetAlpha(off and .8 or (dim and .45 or 1))
        local show = r > 0 or can
        ui.show(b.rank, show); ui.show(b.rankBg, show)
        b.rank:SetText(r .. "/" .. tl.max)
        b.rank:SetTextColor(A.rgb(off and t.c.warn or (r >= tl.max and t.c.gold or (r > 0 and t.c.good or t.c.ink))))
        ui.tint(b.rankBg, "000000", .85)
        local c = cmp and talents.rank(cmp, tr.tab, tl.index) or r
        ui.show(b.mark, c ~= r)
        ui.tint(b.mark, t.c.gold, 1)
    end
    for _, ln in ipairs(tr.lines) do
        local met = talents.rank(s, tr.tab, ln.req.index) >= ln.req.max and not (x and x.off[ln.req.index])
        local broken = not met and talents.rank(s, tr.tab, ln.tl.index) > 0
        for _, seg in ipairs(ln.segs) do
            if met then ui.tint(seg, t.c.gold, .9) elseif broken then ui.tint(seg, t.c.warn, .9) else ui.tint(seg, "505050", .8) end
        end
    end
end

local function glyphTip(self)
    if not self.spell or self.spell == 0 then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("spell:" .. self.spell)
    GameTooltip:Show()
end

-- the line above the trees when talents do not work: what is missing (the branches only
-- where there is room, the tooltip has them all), a click takes them out
local function warnText(s, st, n)
    local tree = talents.treeOf(s)
    local parts = {}
    for tab, x in ipairs(st) do
        if x.need > 0 then parts[#parts + 1] = format("%s +%d", tree[tab].name, x.need) end
    end
    -- the strip right of the page buttons: the more room, the more is said
    local room = geo and (geo.w - (geo.strip or 220) - 24) or 242
    if room < 236 then return format("Таланты не работают: %d", n) end
    local head = "Нет нужного таланта"
    if #parts > 0 then
        head = room >= 316 and ("Не хватает очков (" .. concat(parts, ", ") .. ")") or "Не хватает очков"
    end
    return format("%s: %d %s", head, n, A.plural(n, "талант не работает", "таланта не работают", "талантов не работают"))
end

local function warnTip(self)
    local s = planTalents()
    if not s then return end
    local st, n = talents.status(s)
    if n == 0 then return end
    local tree = talents.treeOf(s)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Неактивные таланты")
    for tab, x in ipairs(st) do
        if x.n > 0 then
            local names = {}
            for _, tl in ipairs(tree[tab].list) do if x.off[tl.index] then names[#names + 1] = tl.name end end
            local need = x.need > 0 and format(", не хватает %d %s", x.need, A.plural(x.need, "очка", "очков", "очков")) or ""
            GameTooltip:AddLine(format("%s%s: %s", tree[tab].name, need, concat(names, ", ")), 1, .45, .35, true)
        end
    end
    GameTooltip:AddLine("Красные таланты не работают и не учтены в характеристиках: добавьте очки выше или уберите их.",
        .82, .86, .89, true)
    GameTooltip:AddLine("Щелчок - убрать очки из неактивных талантов", .25, 1, .25)
    GameTooltip:Show()
end

local function paintBottom(s, set)
    local t = A.theme
    local p = S.plan
    local edit = set and not set.readonly
    local foreign = p.foreign and true or false
    ui.show(bottom.msg, not set)
    if not set then
        bottom.msg:SetText(foreign and not s and "Таланты игрока не получены. Откройте его в окне осмотра и нажмите «Arim Armory» еще раз."
            or "Таланты пока недоступны")
    end
    ui.show(bottom.points, set ~= nil)
    if set then
        if edit then
            bottom.points:SetText(format("Распределено: |cff%s%s|r  (%d из %d)", t.c.gold, talents.summary(s), talents.total(s), limit()))
        else
            local cls = talents.classOf(s)
            bottom.points:SetText(format("|cff%s%s|r: таланты |cff%s%s|r  (%d)", A.classHex(cls), className(cls), t.c.gold,
                talents.summary(s), talents.total(s)))
        end
    end
    -- the character's own talent groups only for its own sets
    local n = foreign and 0 or talents.numGroups()
    for i, b in ipairs(bottom.groups) do
        ui.show(b, i <= n)
        if i <= n then
            local snap = talents.capture(i)
            b:SetLabel("Спек " .. i .. (snap and (" " .. talents.summary(snap)) or ""))
            b:SetLit(i == talents.activeGroup())
        end
    end
    ui.show(bottom.note, foreign and set ~= nil)
    if foreign and set then
        bottom.note:SetText(edit and "Набор игрока из осмотра: таланты можно менять."
            or "Только просмотр. Характеристики набора посчитаны с вашими талантами.")
    end
    ui.show(bottom.clear, edit and true or false)
    -- glyphs: the character's; another player's only when the server sent them
    local g = s and s.glyphs or {}
    local any = false
    for i = 1, 6 do if (g[i] or 0) > 0 then any = true end end
    local glyphs = set ~= nil and (not foreign or any)
    ui.show(bottom.glyphLabel, glyphs)
    for i, gb in ipairs(bottom.glyphs) do
        ui.show(gb, glyphs)
        local id = g[i] or 0
        gb.spell = id
        local _, _, icon = GetSpellInfo(id)
        gb.tex:SetTexture(id > 0 and icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        gb.tex:SetDesaturated(id == 0)
        gb.tex:SetAlpha(id == 0 and .35 or 1)
        gb:SetBackdropBorderColor(A.rgb(id > 0 and t.c.line or "303030"))
    end
    ui.show(bottom.hint, edit and bottom.hintRoom or false)
    -- talents that do not work
    local st, bad = {}, 0
    if edit then st, bad = talents.status(s) end
    ui.show(bottom.warn, bad > 0)
    if bad > 0 then
        bottom.warn.text:SetText(warnText(s, st, bad))
        bottom.warn.text:SetTextColor(A.rgb(t.c.warn))
        ui.tint(bottom.warn.glyph, t.c.warn, .9)
    end
end

-- places the trees on screen and the rows under them
local function arrange()
    if not page or not geo then return end
    local w, h = geo.w, geo.h
    local trees = current and current.trees or {}
    local n = #trees
    local slot = n > 0 and w / n or w
    local tallest = 0
    for i, tr in ipairs(trees) do
        tr:ClearAllPoints()
        tr:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * slot + (slot - tr:GetWidth()) / 2, 0)
        tallest = max(tallest, tr:GetHeight())
    end
    local by = -(tallest + 10)
    bottom.points:ClearAllPoints()
    bottom.points:SetPoint("TOPLEFT", page, "TOPLEFT", 4, by)
    for i, b in ipairs(bottom.groups) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", page, "TOPLEFT", 4 + (i - 1) * 112, by - 22)
    end
    bottom.note:ClearAllPoints()
    bottom.note:SetPoint("TOPLEFT", page, "TOPLEFT", 4, by - 26)
    bottom.note:SetWidth(w - 8)
    bottom.clear:ClearAllPoints()
    bottom.clear:SetPoint("TOPRIGHT", page, "TOPRIGHT", -4, by)
    bottom.glyphLabel:ClearAllPoints()
    bottom.glyphLabel:SetPoint("TOPLEFT", page, "TOPLEFT", 4, by - 54)
    for i, gb in ipairs(bottom.glyphs) do
        gb:ClearAllPoints()
        gb:SetPoint("LEFT", bottom.glyphLabel, "RIGHT", 8 + (i - 1) * 30 + (i > 3 and 10 or 0), 0)
    end
    bottom.hint:ClearAllPoints()
    bottom.hint:SetPoint("TOPLEFT", page, "TOPLEFT", 4, by - 80)
    bottom.hint:SetWidth(w - 8)
    -- the compact window is shorter: the hint goes rather than spill out of it
    bottom.hintRoom = -by + 80 + 14 <= h
    bottom.msg:ClearAllPoints()
    bottom.msg:SetPoint("TOP", page, "TOP", 0, -120)
    bottom.msg:SetWidth(w - 40)
    -- the warning sits in the free strip right of the page buttons, above the trees
    local strip = geo.strip or 220
    bottom.warn:ClearAllPoints()
    bottom.warn:SetPoint("BOTTOMLEFT", page, "TOPLEFT", strip, 8)
    bottom.warn:SetWidth(max(60, w - strip - 4)); bottom.warn:SetHeight(22)
    bottom.warn.text:SetWidth(max(40, w - strip - 24))
end

-- the tree frames for a snapshot, made on first use
local function setFor(s)
    if not s then return nil end
    local key, t
    if talents.fits(s) then
        key, t = "own", talents.tree()
    else
        t = talents.treeOf(s)
        if not t then return nil end
        local sizes = {}
        for tab, tt in ipairs(t) do sizes[tab] = #tt.list end
        key = tostring(talents.classOf(s)) .. ":" .. concat(sizes, ".")
    end
    if not t then return nil end
    local set = sets[key]
    if not set then
        set = {key = key, trees = {}, readonly = key ~= "own"}
        for tab, tt in ipairs(t) do
            set.trees[tab] = buildTree(page, tab, tt, set.readonly)
            set.trees[tab]:Hide()
        end
        sets[key] = set
    end
    return set
end

local function paint()
    if not page or S.page ~= "talents" or not S.plan then return end
    local s = planTalents()
    local set = setFor(s)
    if set ~= current then
        if current then for _, tr in ipairs(current.trees) do tr:Hide() end end
        current = set
        if set then for _, tr in ipairs(set.trees) do tr:Show() end end
        arrange()
        -- another class's trees can be taller or shorter: the window follows
        if geo and geo.need ~= A.talentsHeight() and A.relayout then A.relayout() end
    end
    if set then
        local edit = not set.readonly
        local st = edit and talents.status(s) or {}
        local cmp = edit and cmpTalents(s) or nil
        for _, tr in ipairs(set.trees) do paintTree(tr, s, st, cmp, edit) end
    end
    paintBottom(s, set)
end

function A.buildTalents(f)
    page = CreateFrame("Frame", nil, f)
    page:Hide()
    bottom.msg = ui.text(page, "text")
    bottom.msg:SetJustifyH("CENTER")
    bottom.msg:Hide()
    bottom.points = ui.text(page, "text")
    bottom.groups = {}
    for i = 1, 6 do
        local b = ui.button(page, "Спек " .. i, function()
            A.edit(function(p)
                local snap = talents.capture(i)
                if snap then p.talents = snap end
            end)
        end)
        b:SetWidth(108); b:SetHeight(20)
        ui.tip(b, "Таланты из игры", "Взять распределение и символы этого набора талантов персонажа.")
        bottom.groups[i] = b
    end
    bottom.note = ui.line(page, "small", 300)
    bottom.clear = ui.button(page, "Сбросить все", function()
        if talents.total(planTalents()) > 0 then A.edit(function() talents.clear(planTalents()) end, "таланты: сброс всех") end
    end)
    bottom.clear:SetWidth(108); bottom.clear:SetHeight(20)
    bottom.glyphLabel = ui.text(page, "small")
    bottom.glyphLabel:SetText("Символы:")
    bottom.glyphs = {}
    for i = 1, 6 do
        local gb = CreateFrame("Button", nil, page)
        gb:SetWidth(26); gb:SetHeight(26)
        gb:SetBackdrop({bgFile = A.white, edgeFile = A.white, edgeSize = 1})
        gb:SetBackdropColor(0, 0, 0, .8)
        gb.tex = gb:CreateTexture(nil, "ARTWORK")
        gb.tex:SetPoint("TOPLEFT", gb, "TOPLEFT", 1, -1); gb.tex:SetPoint("BOTTOMRIGHT", gb, "BOTTOMRIGHT", -1, 1)
        gb.tex:SetTexCoord(.07, .93, .07, .93)
        gb:SetScript("OnEnter", glyphTip)
        gb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bottom.glyphs[i] = gb
    end
    bottom.hint = ui.text(page, "small")
    bottom.hint:SetText("Щелчок: +1, Shift+щелчок: до максимума, правый щелчок: -1")
    local warn = CreateFrame("Button", nil, page)
    warn.glyph = ui.icon(warn, "warn", 14, "ARTWORK")
    warn.glyph:SetPoint("LEFT", warn, "LEFT", 0, 0)
    warn.text = ui.line(warn, "small", 200)
    warn.text:SetPoint("LEFT", warn, "LEFT", 18, 0)
    warn:SetScript("OnEnter", warnTip)
    warn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    warn:SetScript("OnClick", function(self)
        if planTalents() then A.edit(function() talents.dropInactive(planTalents()) end, "таланты: убраны неактивные") end
        GameTooltip:Hide()
    end)
    warn:Hide()
    bottom.warn = warn
    A.views.talents = {paint = paint}
    A.listen("THEME_CHANGED", function(t)
        bottom.hint:SetTextColor(A.rgb(t.c.dim)); bottom.glyphLabel:SetTextColor(A.rgb(t.c.dim))
        bottom.note:SetTextColor(A.rgb(t.c.dim)); bottom.msg:SetTextColor(A.rgb(t.c.dim))
    end)
    -- this character's trees right away, as before
    setFor(talents.empty())
end

-- the height the page needs: the tallest tree, then its rows down to the hint
function A.talentsHeight()
    local set = current or sets.own
    local tallest = 0
    for _, tr in ipairs(set and set.trees or {}) do tallest = max(tallest, tr:GetHeight()) end
    return tallest + 10 + 80 + 14
end

-- strip: where the free room right of the page buttons starts
function A.layoutTalents(f, x, y, w, h, strip)
    if not page then return end
    page:ClearAllPoints()
    page:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    page:SetWidth(w); page:SetHeight(h)
    geo = {w = w, h = h, strip = strip, need = A.talentsHeight()}
    arrange()
end

function A.showTalents(on)
    if page then ui.show(page, on) end
end
