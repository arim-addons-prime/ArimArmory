local _, A = ...
-- Boot: what is there from the start, before the planner is loaded. The planner (the
-- window, its client tables, the stats, the talents, the settings: ArimArmory_Planner) is a
-- load-on-demand addon: after a /reload Arim Armory costs a few hundred KB until it is
-- opened. Here: loading it, the stubs that load it first (toggle, open, settings, an
-- inspected player), the minimap button, the buttons under the character and inspect
-- windows, and whose talents the inspect data holds (the planner reads it later).
local ui = A.ui

---------------------------------------------------------------- the planner
local PLANNER = "ArimArmory_Planner"
local failed
-- true once the planner is in; it loads the first time anything of the window is asked for
function A.loadPlanner()
    if A.plannerLoaded then return true end
    if failed then return false end
    local ok, why = LoadAddOn(PLANNER)
    if not ok or not A.plannerLoaded then
        failed = true
        A.print("Не загрузилась часть «" .. PLANNER .. "» (" .. tostring(why or "?") .. "): папка " .. PLANNER ..
            " должна лежать в Interface\\AddOns рядом с ArimArmory и быть включена в списке аддонов.")
        return false
    end
    return true
end
-- A function of the planner, called before it is loaded: load it, then call the real one
-- (the planner's files replace these stubs).
local function stub(name)
    local self
    self = function(...)
        if not A.loadPlanner() then return end
        local real = A[name]
        if real and real ~= self then return real(...) end
    end
    A[name] = self
end
for _, name in ipairs({"toggle", "open", "openCharacter", "toggleSettings", "loadUnit", "inspectUnit", "debugDump"}) do stub(name) end

---------------------------------------------------------------- whose talents the inspect data holds
-- The inspect API holds the talents of the last player the server answered about. Whose
-- they are: INSPECT_TALENT_READY carries the GUID on Sirus, NotifyInspect tells it elsewhere.
-- Kept from the start, so the planner loaded by the inspect window's button knows it.
local inspect = {}
A.inspectState = inspect
if hooksecurefunc and NotifyInspect then
    hooksecurefunc("NotifyInspect", function(unit)
        local g = unit and UnitGUID and UnitGUID(unit) or nil
        inspect.pending = g
        if g ~= inspect.guid then inspect.guid = nil end
    end)
end
if hooksecurefunc and ClearInspectPlayer then
    hooksecurefunc("ClearInspectPlayer", function() inspect.guid = nil end)
end
A.on("INSPECT_TALENT_READY", function(_, guid)
    inspect.guid = guid or inspect.pending or "?"
    A.fire("INSPECT_TALENTS", inspect.guid)
end)
---------------------------------------------------------------- the minimap button
-- One button for every Arim addon (ArimMinimap.lua): Arim Armory registers itself; its
-- place around the minimap and whether it is there are its options.
function A.updateMinimapButton()
    local M = rawget(_G, "ArimMinimap")
    if M and M.refresh then M.refresh() end
end
if ArimMinimap and ArimMinimap.register then
    ArimMinimap.register({key = "armory", name = "Arim Armory", order = 1, icon = "Interface\\Icons\\INV_Chest_Plate16",
        hint = "Щелчок - окно, правый щелчок - настройки.",
        click = function() A.toggle() end, rightClick = function() A.toggleSettings() end,
        shown = function() return A.opt("minimap") and true or false end,
        angle = function() return A.db and A.db.opt and A.db.opt.minimapAngle end,
        setAngle = function(v) A.setOpt("minimapAngle", math.floor(v + .5) % 360) end})
end
---------------------------------------------------------------- the buttons under the game's windows
-- In line with the window's tabs, right after the last one shown: wherever a skin puts
-- them (ElvUI too) and however many there are (the pet tab comes and goes), the button
-- never covers one. A window without such tabs: under it on the right.
local function placeAfterTabs(b, frame, prefix)
    local last
    for i = 1, 12 do
        local tab = rawget(_G, prefix .. i)
        if type(tab) ~= "table" then break end
        if tab.IsShown and tab:IsShown() then last = tab end
    end
    b:ClearAllPoints()
    if last then
        b:SetPoint("TOPLEFT", last, "TOPRIGHT", 4, 0)
    else
        b:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -6, 2)
    end
end
-- placed again when the window opens and when one of its tabs comes or goes
local function followTabs(b, frame, prefix)
    local function place() placeAfterTabs(b, frame, prefix) end
    place()
    if frame.HookScript then frame:HookScript("OnShow", place) end
    for i = 1, 12 do
        local tab = rawget(_G, prefix .. i)
        if type(tab) ~= "table" then break end
        if tab.HookScript then tab:HookScript("OnShow", place); tab:HookScript("OnHide", place) end
    end
end

function A.updateCharButton()
    if not CharacterFrame then return end
    if not A.charButton then
        -- the planner takes the character window's place: that one closes (A.open)
        local b = ui.button(CharacterFrame, "Arim Armory", function() A.openCharacter() end)
        b:SetWidth(104); b:SetHeight(22)
        -- in the row of the window's tabs: the title bar is full on Sirus
        followTabs(b, CharacterFrame, "CharacterFrameTab")
        b:SetFrameLevel(CharacterFrame:GetFrameLevel() + 20)
        ui.tip(b, "Arim Armory", "Открыть свою текущую экипировку и характеристики. Недавние осмотры доступны во вкладке «Сравнение».")
        A.charButton = b
    end
    ui.show(A.charButton, A.opt("charButton"))
end

---------------------------------------------------------------- the button under the inspect window
local function inspectButton()
    if A.inspectButton or not InspectFrame then return end
    local b = ui.button(InspectFrame, "Arim Armory", function()
        -- the same way as «Снять набор с цели» of the planner's menu: the player is pinned, the
        -- read is tried again while his items are on their way, unsaved changes are asked about
        A.inspectUnit(InspectFrame.unit or "target", true)
    end)
    b:SetWidth(104); b:SetHeight(22)
    followTabs(b, InspectFrame, "InspectFrameTab")
    b:SetFrameLevel(InspectFrame:GetFrameLevel() + 20)
    ui.tip(b, "Arim Armory", "Открыть набор этого игрока: вещи, чары, камни и таланты (другого класса - только посмотреть, характеристики считаются с вашими). Его можно сохранить себе.")
    A.inspectButton = b
end

A.listen("LOGIN", function()
    A.updateCharButton()
    A.updateMinimapButton()
    inspectButton()
end)
A.on("ADDON_LOADED", function(_, name)
    if name == "Blizzard_InspectUI" then inspectButton() end
end)
