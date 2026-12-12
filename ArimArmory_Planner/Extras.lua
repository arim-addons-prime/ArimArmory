local A = ArimArmory
-- Extras: the settings window (it stays open while options change). The minimap
-- button and the buttons under the character and inspect windows are in the core
-- (ArimArmory\Boot.lua): they are there before the planner is loaded.
local ui = A.ui

local cos, sin, rad, deg, atan2 = math.cos, math.sin, math.rad, math.deg, math.atan2

---------------------------------------------------------------- settings
-- Four short tabs instead of one long column; what an option does is told in its
-- tooltip, not on the panel. Every row: a dim caption, then the control in one column.
local floor, ceil = math.floor, math.ceil
local panel
local PAD, LABEL_W, CTRL_W, ROW = 14, 76, 270, 26
local CTRL_X = PAD + LABEL_W
local W = CTRL_X + CTRL_W + PAD          -- the scale slider keeps its 270 px
local TAB_Y, PAGE_Y = 42, 74             -- under the 34 px title band
local COL = CTRL_W / 2                   -- two checks side by side
-- the gem sets: a heading row, then two columns across the whole panel (long names)
local HEAD, GROW, GRID_X = 18, 22, PAD + 6
local GCOL = floor((W - GRID_X - PAD) / 2)
local SEG_W = 198                        -- every pick-one row is as wide, so they line up
local TABS = {{"look", "Вид"}, {"slots", "Слоты"}, {"gems", "Камни"}, {"misc", "Прочее"}}
local tab = "look"                       -- the last tab seen comes back on opening
-- the options the panel shows: a change of any other (the minimap button's angle while
-- it is dragged) does not touch the controls
local WATCHED = {style = true, model = true, compact = true, itemNames = true, enchNames = true, itemFont = true,
    enchFont = true, gemSize = true, hideBonusWarn = true, showFuture = true, charButton = true, minimap = true}
local SIZE_TIP = "Серое число - размер стиля, щелчок по числу вернет его. Колесо мыши тоже меняет."

local function relayout()
    if A.relayout then A.relayout() else A.refresh() end
end

-- the item level the realm's progress has reached, when the items know it
local function progressCap()
    local f = A.items and A.items.progressCap
    local cap = f and f()
    if type(cap) == "table" then cap = cap.ilvl or cap[1] end
    return tonumber(cap)
end

local function buildSettings()
    panel = ui.panel("ArimArmorySettings", UIParent, true)
    panel:SetWidth(W); panel:SetHeight(PAGE_Y + 4 * ROW + 8)
    panel:SetFrameStrata("DIALOG")
    panel.bandHeight = 34
    panel.solid = true
    -- the settings keep their size while open: the scale slider must not move under the hand
    panel.fixedScale = true
    A.registerPanel(panel)
    tinsert(UISpecialFrames, "ArimArmorySettings")
    A.restorePos(panel, "settings", 0, 260)
    A.drag(panel, panel, "settings")
    local title = ui.text(panel, "text")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -12)
    title:SetText("Arim Armory: настройки")
    local close = ui.iconButton(panel, "close", 18, function() panel:Hide() end)
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -9)
    A.primeBadge(panel, 20):SetPoint("RIGHT", close, "LEFT", -8, 0)

    local dims, syncs, pages, tabs = {}, {}, {}, {}
    panel.pages, panel.tabs = pages, tabs
    -- every control shows its option again (on opening, and when an option changes)
    local function sync() for _, f in ipairs(syncs) do f() end end
    panel.sync = sync
    local function showTab(key)
        tab = key
        for _, b in ipairs(tabs) do b:SetPrimary(b.key == key) end
        for k, pg in pairs(pages) do ui.show(pg, k == key) end
        local pg = pages[key]
        if pg.fill then pg.fill() end
        -- the panel is as tall as the tab: the top stays, the bottom edge follows
        panel:SetHeight(PAGE_Y + pg.height + 8)
    end
    panel.showTab = showTab
    local tw = floor((W - 2 * PAD - 4 * (#TABS - 1)) / #TABS)
    for i, t in ipairs(TABS) do
        local b = ui.button(panel, t[2], function() showTab(t[1]) end)
        b:SetWidth(tw); b:SetHeight(22); b.key = t[1]; b:SetChoice()
        b:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + (i - 1) * (tw + 4), -TAB_Y)
        tabs[i] = b
        local pg = CreateFrame("Frame", nil, panel)
        pg:SetWidth(W); pg:SetHeight(ROW)
        pg:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -PAGE_Y)
        pg.height = 0
        pages[t[1]] = pg
    end

    -- a row of a page: the caption's tooltip says what the row is for; the row
    -- drags the panel like the rest of it
    local function row(pg, caption, tipBody, height)
        height = height or ROW
        local r = CreateFrame("Frame", nil, pg)
        r:SetWidth(W); r:SetHeight(height)
        r:SetPoint("TOPLEFT", pg, "TOPLEFT", 0, -pg.height)
        pg.height = pg.height + height
        A.drag(r, panel, "settings")
        if caption then
            r.label = ui.line(r, "text", LABEL_W - 4)
            r.label:SetPoint("LEFT", r, "LEFT", PAD, 0)
            r.label:SetText(caption)
            dims[#dims + 1] = r.label
            if tipBody then ui.tip(r, caption, tipBody) end
        end
        return r
    end
    local function at(widget, r, x)
        widget:SetPoint("LEFT", r, "LEFT", x or CTRL_X, 0)
        return widget
    end
    local function check(r, x, caption, key, after, tipBody, width)
        local c = ui.check(r, caption, function(v)
            A.setOpt(key, v)
            after(v)
        end)
        c:SetWidth(width or COL - 6)
        at(c, r, x)
        if tipBody then ui.tip(c, caption, tipBody) end
        panel[key] = c
        syncs[#syncs + 1] = function() c:Set(A.opt(key)) end
        return c
    end
    local function stepper(r, low, high, key, auto, tipTitle)
        local s = ui.stepper(r, low, high, 1, function(v)
            -- the main window relayouts itself on SETTINGS_CHANGED for these keys
            A.setOpt(key, v)
        end, auto)
        ui.tip(s.read, tipTitle, SIZE_TIP)
        panel[key] = s
        return s
    end

    ---------------------------------------- Вид
    local look = pages.look
    local r = row(look, "Стиль", "Вид всех окон аддона.")
    panel.styleRadio = at(ui.segmented(r, SEG_W, {
        {"blizzard", "Классика", "Классика Blizzard: родные рамки и кнопки игры."},
        {"strict", "Строгий", "Под ElvUI: плоские панели, тонкие рамки."},
    }, function(v)
        A.setOpt("style", v)
        A.applyAppearance()
    end), r)
    syncs[#syncs + 1] = function() panel.styleRadio:Set(A.opt("style")) end
    r = row(look, "Масштаб", "Размер окон аддона. Ползунок применяется, когда его отпустят; колесо мыши - сразу.")
    -- applied when the slider is let go, not at every notch of the drag
    panel.scaleSlider = at(ui.slider(r, CTRL_W, 70, 140, 5, function(v) return v .. "%" end, function(v)
        A.setOpt("scale", v)
        A.applyScale()
    end, true), r)
    r = row(look, "Фон", "Прозрачность фона окон. Это окно всегда плотное.")
    panel.alphaSlider = at(ui.slider(r, CTRL_W, 20, 100, 5, function(v) return v .. "%" end, function(v)
        A.setOpt("opacity", v)
        A.applyAppearance(true)
    end), r)
    r = row(look, "Окно")
    check(r, CTRL_X, "3D-модель", "model", function() A.refresh() end,
        "Модель персонажа посередине окна. В компактном виде ее нет.")
    check(r, CTRL_X + COL, "Компактно", "compact", relayout, "Две колонки слотов без модели: окно уже.")
    syncs[#syncs + 1] = function() panel.model:SetOn(not A.opt("compact")) end

    ---------------------------------------- Слоты
    local slots = pages.slots
    local function smallFont() return A.theme.fonts.small[2] end
    local function texts(caption, key, fontKey, tipBody, options, fontTitle)
        local line = row(slots, caption, tipBody)
        local seg = at(ui.segmented(line, SEG_W, options, function(v)
            A.setOpt(key, v)
        end), line)
        local size = stepper(line, 8, 16, fontKey, smallFont, fontTitle)
        size:SetPoint("RIGHT", line, "LEFT", CTRL_X + CTRL_W, 0)
        local aa = ui.text(line, "small")
        aa:SetPoint("RIGHT", size, "LEFT", -1, 0)
        aa:SetText("Aa")
        dims[#dims + 1] = aa
        panel[key] = seg
        syncs[#syncs + 1] = function()
            local mode = A.opt(key) or "full"
            seg:Set(mode)
            size:Set(A.opt(fontKey))
            -- no text, no size to choose
            size:SetOn(mode ~= "off")
        end
    end
    texts("Вещи", "itemNames", "itemFont", "Названия вещей в слотах.", {
        {"full", "Полностью", "Название вещи целиком."},
        {"short", "Кратко", "Сокращенное название. Колонки станут уже, если и чары показаны кратко или скрыты."},
        {"off", "Скрыть", "Без названий. Окно станет уже, если и чары показаны кратко или скрыты."},
    }, "Шрифт названий")
    texts("Чары", "enchNames", "enchFont", "Строка чар под названием вещи.", {
        {"full", "Полностью", "Чары целиком."},
        {"short", "Кратко", "Сокращенная строка чар."},
        {"off", "Скрыть", "Без строки чар. Окно станет уже, если и названия показаны кратко или скрыты."},
    }, "Шрифт чар")
    r = row(slots, "Гнезда", "Значки камней в слотах.")
    local gemSize = at(stepper(r, 10, 24, "gemSize", function() return 15 end, "Размер значков камней"), r)
    syncs[#syncs + 1] = function() gemSize:Set(A.opt("gemSize")) end

    ---------------------------------------- Камни
    local gems = pages.gems
    r = row(gems, "Цвет")
    check(r, CTRL_X, "Скрыть знак несовпадения", "hideBonusWarn", function() A.refresh() end,
        "Не показывать красный знак у камней, когда их цвета не дают бонус за цвет гнезд, и счетчик \"без бонуса за цвет\" внизу окна. Подсказка камня по-прежнему пишет, подходит ли цвет.",
        CTRL_W)
    -- the gem sets of the picker under a heading, two per row; the list comes from the
    -- items each time
    local catRow = row(gems, "В выборе камня",
        "Наборы камней в выборе камня. Сами следуют прогрессу мира: что еще не вышло, скрыто. Щелчок ставит ваш выбор (*), второй возвращает как по прогрессу. Избранные камни и поиск показывают и скрытые.",
        HEAD)
    catRow.label:SetWidth(W - 2 * PAD)
    local catTop = gems.height
    local boxes = {}
    panel.gemBoxes = boxes
    local function box(i)
        if boxes[i] then return boxes[i] end
        local c
        c = ui.check(gems, "", function(v)
            local set = A.items and A.items.setGemLock
            if set then set(c.key, not v) end
            -- the mark of a choice and the tooltips follow
            if gems.fill then gems.fill() end
            A.refresh()
        end)
        c:SetWidth(GCOL - 6)
        -- a size smaller than the other checks: many sets in little room
        c.label:SetFontObject(A.fonts.small)
        c.label:SetWidth(GCOL - 28); c.label:SetHeight(18)
        if c.label.SetWordWrap then c.label:SetWordWrap(false) end
        -- below the heading, over no row: a row takes the mouse (it drags the panel)
        c:SetPoint("TOPLEFT", gems, "TOPLEFT", GRID_X + (i - 1) % 2 * GCOL, -catTop - floor((i - 1) / 2) * GROW - 2)
        boxes[i] = c
        return c
    end
    gems.fill = function()
        local get = A.items and A.items.gemCategories
        local list = get and get()
        local n = 0
        for _, cat in ipairs(type(list) == "table" and list or {}) do
            -- {key, label, locked} or {key=, label=, locked=}
            local key = cat.key
            if key == nil then key = cat[1] end
            if key ~= nil then
                n = n + 1
                local c = box(n)
                local label = tostring(cat.label or cat[2] or key)
                local locked = cat.locked
                if locked == nil then locked = cat[3] end
                local tip = cat.tip
                c.key = key
                -- a choice over the progress gets a star
                c.label:SetText(label .. (cat.override and ("  |cff" .. A.theme.c.gold .. "*|r") or ""))
                ui.tip(c, label, (type(tip) == "string" and tip ~= "" and (tip .. "\n") or "")
                    .. (type(cat.note) == "string" and cat.note or "Без галочки этих камней нет в выборе камня."))
                c:Set(not locked)
                c:Show()
            end
        end
        for i = n + 1, #boxes do boxes[i]:Hide() end
        ui.show(catRow, n > 0)
        gems.height = n > 0 and catTop + ceil(n / 2) * GROW or catTop - HEAD
    end

    ---------------------------------------- Прочее
    local misc = pages.misc
    r = row(misc, "Контент")
    local future = check(r, CTRL_X, "Показывать будущий контент", "showFuture", function() A.refresh() end, nil, CTRL_W)
    syncs[#syncs + 1] = function()
        local cap = progressCap()
        future.label:SetText(cap and ("Показывать вещи выше " .. cap .. " уровня") or "Показывать будущий контент")
        ui.tip(future, "Будущий контент", cap
            and ("Сейчас открыты вещи до " .. cap .. " уровня. Галочка покажет и вещи из рейдов, которые еще не открыты.")
            or "Показывать и вещи из рейдов, которые еще не открыты.")
    end
    r = row(misc, "Кнопки")
    check(r, CTRL_X, "У персонажа", "charButton", function() A.updateCharButton() end, "Кнопка под окном персонажа.")
    check(r, CTRL_X + COL, "У миникарты", "minimap", function() A.updateMinimapButton() end,
        "Щелчок - открыть или закрыть окно, правый щелчок - настройки. Кнопку можно тянуть по кругу.")
    r = row(misc, "Окно")
    local reset = at(ui.button(r, "Вернуть на место", function()
        A.resetPos("main")
        if A.window then A.restorePos(A.window, "main", 0, 320) end
    end), r)
    reset:SetWidth(150); reset:SetHeight(20)
    ui.tip(reset, "Вернуть окно на место", "Основное окно снова посередине экрана.")
    r = row(misc)
    local note = ui.text(r, "small")
    note:SetPoint("LEFT", r, "LEFT", PAD, 0)
    note:SetText("Команды: /armory, /armory reset, /armory equip <набор>")
    dims[#dims + 1] = note
    panel.note = note

    local function paintText(t)
        for _, s in ipairs(dims) do s:SetTextColor(A.rgb(t.c.dim)) end
    end
    A.listen("THEME_CHANGED", paintText)
    -- an option changed anywhere (here or by the window's own buttons): the controls follow;
    -- the sliders are not watched, one of them may be under the hand
    A.listen("SETTINGS_CHANGED", function(key)
        if not panel:IsShown() or not WATCHED[key] then return end
        sync()
        -- an untouched opacity is the style's own (no slider is held while the style changes)
        if key == "style" then panel.alphaSlider:Set(A.opt("opacity")) end
    end)
    panel:SetScript("OnShow", function()
        panel.scaleSlider:Set(A.opt("scale"))
        panel.alphaSlider:Set(A.opt("opacity"))
        sync()
        showTab(tab)
        paintText(A.theme)
    end)
    -- the gems tab reads the client tables (the kinds' item levels): with the window
    -- closed they are dropped again after a while, as after closing the window
    panel:SetScript("OnHide", function()
        if not (A.window and A.window:IsShown()) and A.markIdle then A.markIdle() end
    end)
end

function A.toggleSettings()
    if not panel then buildSettings() end
    if panel:IsShown() then panel:Hide() return end
    -- the window scale is taken on opening, in place: the panel is hidden, nothing jumps
    A.rescale(panel, A.opt("scale") / 100)
    panel.opacity = 1
    panel:paint(A.theme)
    panel:Show()
end

-- the last file of the planner: the core's stubs (Boot.lua) now find the real functions
A.plannerLoaded = true
A.fire("PLANNER_LOADED")
