-- Arim minimap button: one button at the minimap for every Arim addon (Arim Armory, Arim Loot,
-- Arim Slack Counter). Each of them ships this same file; the newest copy wins and the button
-- is made once, after login, when all of them have registered. One addon: the button does
-- what that addon's own would. Several: a click opens a short list of them (left click opens
-- the addon, right click its settings or what it names). Keep the copies identical.
--   ArimMinimap.register{key, name, icon, order, hint, click = fn, rightClick = fn or nil,
--       shown = fn -> bool or nil, angle = fn -> degrees or nil, setAngle = fn(degrees) or nil}
--   ArimMinimap.refresh()   - after an addon's "button at the minimap" option changed
local VERSION = 1
local M = rawget(_G, "ArimMinimap")
if type(M) == "table" and (tonumber(M.version) or 0) >= VERSION then return end
M = type(M) == "table" and M or {}
M.entries = type(M.entries) == "table" and M.entries or {}
M.version = VERSION
_G.ArimMinimap = M

local cos, sin, rad, deg, atan2, floor = math.cos, math.sin, math.rad, math.deg, math.atan2, math.floor
local COMBINED_ICON = "Interface\\Icons\\INV_Misc_Gem_Diamond_07"

local function byOrder(a, b)
    if (a.order or 50) ~= (b.order or 50) then return (a.order or 50) < (b.order or 50) end
    return tostring(a.key) < tostring(b.key)
end
-- the addons the button stands for: those that want to be at the minimap
local function visible()
    local out = {}
    for _, e in pairs(M.entries) do
        local ok, on = true, true
        if e.shown then ok, on = pcall(e.shown) end
        if not ok or on then out[#out + 1] = e end
    end
    table.sort(out, byOrder)
    return out
end
local function all()
    local out = {}
    for _, e in pairs(M.entries) do out[#out + 1] = e end
    table.sort(out, byOrder)
    return out
end
local function run(fn)
    if type(fn) == "function" then
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

function M.register(e)
    if type(e) ~= "table" or not e.key then return end
    M.entries[e.key] = e
    if M.button then M.refresh() end
end

-- its place around the minimap: the first addon (by order) that keeps one
function M.angle()
    for _, e in ipairs(all()) do
        if e.angle then
            local ok, v = pcall(e.angle)
            v = ok and tonumber(v)
            if v then return v end
        end
    end
    return 200
end
function M.setAngle(v)
    for _, e in pairs(M.entries) do if e.setAngle then pcall(e.setAngle, v) end end
end
function M.place()
    local b = M.button
    if not b then return end
    local a = rad(M.angle())
    local r = (Minimap:GetWidth() or 140) / 2 + 6
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", cos(a) * r, sin(a) * r)
end

function M.refresh()
    local b = M.button
    if not b then return end
    local list = visible()
    if not list[1] then
        b:Hide()
        if M.menu then M.menu:Hide() end
        return
    end
    b.icon:SetTexture(#list == 1 and list[1].icon or COMBINED_ICON)
    M.place()
    b:Show()
    if M.menu and M.menu:IsShown() then M.fillMenu() end
end

---------------------------------------------------------------- the list of several addons
local ROW = 22
local function menuRow(i)
    local r = M.menu.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, M.menu)
    r:SetHeight(ROW)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints(r)
    r.hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    r.hl:SetBlendMode("ADD")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetWidth(18); r.icon:SetHeight(18)
    r.icon:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.icon:SetTexCoord(.08, .92, .08, .92)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.text:SetJustifyH("LEFT")
    r:SetScript("OnClick", function(self, button)
        local e = self.entry
        M.menu:Hide()
        if not e then return end
        if button == "RightButton" and e.rightClick then run(e.rightClick) else run(e.click) end
    end)
    r:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(e.name or e.key)
        if e.hint then GameTooltip:AddLine(e.hint, .82, .86, .89, true) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    M.menu.rows[i] = r
    return r
end
function M.fillMenu()
    local m = M.menu
    local list = visible()
    local w = 120
    for i, e in ipairs(list) do
        local r = menuRow(i)
        r.entry = e
        r.icon:SetTexture(e.icon or COMBINED_ICON)
        r.text:SetText(e.name or e.key)
        w = math.max(w, (r.text:GetStringWidth() or 80) + 40)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", m, "TOPLEFT", 6, -6 - (i - 1) * ROW)
        r:SetPoint("TOPRIGHT", m, "TOPRIGHT", -6, -6 - (i - 1) * ROW)
        r:Show()
    end
    for i = #list + 1, #m.rows do m.rows[i]:Hide(); m.rows[i].entry = nil end
    m:SetWidth(w + 12)
    m:SetHeight(#list * ROW + 12)
end
function M.toggleMenu()
    if M.menu and M.menu:IsShown() then M.menu:Hide() return end
    if not M.menu then
        local m = CreateFrame("Frame", "ArimMinimapMenu", UIParent)
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        m:SetBackdrop({bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16, insets = {left = 4, right = 4, top = 4, bottom = 4}})
        m:SetBackdropColor(0, 0, 0, .9)
        m.rows = {}
        -- a click anywhere else closes it
        local catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetFrameStrata("FULLSCREEN")
        catcher:SetAllPoints(UIParent)
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", function() m:Hide() end)
        catcher:Hide()
        m:SetScript("OnShow", function() catcher:Show() end)
        m:SetScript("OnHide", function() catcher:Hide() end)
        tinsert(UISpecialFrames, "ArimMinimapMenu")
        m:Hide()
        M.menu = m
    end
    M.fillMenu()
    local m, b = M.menu, M.button
    m:ClearAllPoints()
    -- towards the middle of the screen from the button
    local x = b:GetCenter() or 0
    if x > (UIParent:GetWidth() or 0) / 2 then m:SetPoint("TOPRIGHT", b, "BOTTOMLEFT", 8, 4)
    else m:SetPoint("TOPLEFT", b, "BOTTOMRIGHT", -8, 4) end
    GameTooltip:Hide()
    m:Show()
end

---------------------------------------------------------------- the button
function M.build()
    if M.button or not Minimap then return end
    local b = CreateFrame("Button", "ArimMinimapButton", Minimap)
    b:SetWidth(31); b:SetHeight(31)
    b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b.icon = b:CreateTexture(nil, "BACKGROUND")
    b.icon:SetWidth(20); b.icon:SetHeight(20)
    b.icon:SetPoint("CENTER", b, "CENTER", 0, 1)
    b.icon:SetTexCoord(.08, .92, .08, .92)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetWidth(53); border:SetHeight(53)
    border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(_, button)
        local list = visible()
        if #list == 1 then
            local e = list[1]
            if button == "RightButton" and e.rightClick then run(e.rightClick) else run(e.click) end
        elseif list[1] then
            M.toggleMenu()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        if M.menu then M.menu:Hide() end
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local x, y = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            M.setAngle(floor(deg(atan2(y / s - my, x / s - mx)) % 360 + .5) % 360)
            M.place()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        if M.menu and M.menu:IsShown() then return end
        local list = visible()
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if #list == 1 then
            GameTooltip:SetText(list[1].name or list[1].key)
            if list[1].hint then GameTooltip:AddLine(list[1].hint, .82, .86, .89, true) end
        else
            GameTooltip:SetText("Аддоны Arim")
            for _, e in ipairs(list) do GameTooltip:AddLine(e.name or e.key, 1, 1, 1) end
            GameTooltip:AddLine("Щелчок - выбрать аддон", .82, .86, .89)
        end
        GameTooltip:AddLine("Тяните, чтобы передвинуть", .6, .6, .6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    M.button = b
    M.refresh()
end

-- made after login, when every Arim addon has registered (the newest copy's build runs)
if not M.loginFrame then
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function()
        local m = rawget(_G, "ArimMinimap")
        if m and m.build then m.build() end
    end)
    M.loginFrame = f
end
