local A = ArimArmory
-- Buffs: raid and personal buffs, totems, auras, the debuffs on the target, flasks,
-- oils and food that change the final numbers. The character's live stats already
-- hold whatever is on it now, so the buffs found on the character are taken out first
-- (their own tooltip gives the real size, improved by talents or not) and the chosen
-- ones are put in. Buffs of one kind do not stack: the strongest counts.
--
-- effect: {stat, value, ex, imp}
--   stat: str agi sta int spi all ap sp mp5 health armor (flat) ; pct_all pct_ap (percent of the total)
--         haste_melee haste_spell haste_all crit_phys crit_spell crit_all hit_all hit_spell replen (percent)
--         haste_r crit_r hit_r exp_r arp_r resil_r (rating)
--         crit_r_spi (crit rating as a percent of the spirit)
--   ex: buffs with the same ex and stat do not stack ; imp: factor with the improving talents
-- icon: a spell id, or item = an item id for consumables
local buffs = {}
A.buffs = buffs
local D = A.data

local ipairs, pairs, max, floor, type = ipairs, pairs, math.max, math.floor, type

local function e(stat, value, ex, imp) return {stat, value, ex, imp} end
-- food: name = the dish (two at most, " / "), dishes = their item ids (the first is the icon),
-- fed = the "Сытость" (Well Fed) buff spells it gives. Every such buff is named "Сытость",
-- so they are not ids: by name they would all be this one dish; scan() finds food as __food.
local function food(key, name, fx, dishes, spiced, fed)
    return {key = key, section = spiced and "spiced" or "food", name = name, fx = fx, one = "food", food = true,
        item = dishes and dishes[1], dishes = dishes, fed = fed, spell = dishes == nil and 19705 or nil}
end

buffs.LIST = {
    -- raid buffs
    {key = "motw", section = "raid", name = "Знак дикой природы", ids = {48469, 48470, 72588, 315219},
        fx = {e("all", 37, "motw", 1.4), e("armor", 750, "motw", 1.4)}},
    {key = "kings", section = "raid", name = "Благословение королей", ids = {20217, 25898, 56525, 58054, 43223},
        fx = {e("pct_all", 10, "kings")}, pct = true},
    {key = "fort", section = "raid", name = "Слово силы: Стойкость", ids = {48161, 48162, 315252, 373155, 58921},
        fx = {e("sta", 165, "sta", 1.3)}},
    {key = "ai", section = "raid", name = "Чародейский интеллект", ids = {42995, 43002, 61024, 61316, 315271, 45525},
        fx = {e("int", 60, "int")}},
    {key = "spirit", section = "raid", name = "Божественный дух", ids = {48073, 48074, 315251},
        fx = {e("spi", 80, "spi")}},
    {key = "felint", section = "raid", name = "Интеллект Скверны", ids = {57567},
        fx = {e("int", 48, "int"), e("spi", 64, "spi")}},
    {key = "might", section = "raid", name = "Благословение могущества", ids = {48932, 48934, 56520, 373284},
        fx = {e("ap", 550, "ap", 1.25)}},
    {key = "bshout", section = "raid", name = "Боевой крик", ids = {47436},
        fx = {e("ap", 548, "ap", 1.25)}},
    {key = "wisdom", section = "raid", name = "Благословение мудрости", ids = {48936, 48938, 56521},
        fx = {e("mp5", 92, "mp5", 1.2)}},
    {key = "horn", section = "raid", name = "Зимний горн", ids = {57623, 57330},
        fx = {e("str", 155, "stragi"), e("agi", 155, "stragi")}},
    {key = "cshout", section = "raid", name = "Командирский крик", ids = {47440},
        fx = {e("health", 2255, "health", 1.25)}},
    {key = "bloodpact", section = "raid", name = "Кровавый союз", ids = {47982},
        fx = {e("health", 1330, "health", 1.3)}},
    {key = "devotion", section = "raid", name = "Аура благочестия", ids = {48942},
        fx = {e("armor", 1205, "armor", 1.5)}},
    {key = "appct", section = "raid", name = "Аура меткого выстрела / Высвобожденная ярость / Сила поганища",
        ids = {19506, 30811, 30809, 53138, 55972}, fx = {e("pct_ap", 10, "appct")}, pct = true},
    {key = "icy", section = "raid", name = "Цепкие ледяные когти", ids = {55610},
        fx = {e("haste_melee", 20, "mhaste")}, pct = true},
    {key = "haste3", section = "raid", name = "Улучшенный облик лунного совуха / Скорое возмездие",
        ids = {50170, 50172, 53648}, fx = {e("haste_all", 3, "haste3")}, pct = true},
    {key = "lotp", section = "raid", name = "Вожак стаи / Буйство", ids = {24932, 29801},
        fx = {e("crit_phys", 5, "critphys")}, pct = true},
    {key = "moonkin", section = "raid", name = "Аура лунного совуха / Клятва стихий",
        ids = {24907, 51470, 373072}, fx = {e("crit_spell", 5, "critspell")}, pct = true},
    {key = "focus", section = "raid", name = "Магическая концентрация", ids = {54646, 54648},
        fx = {e("crit_spell", 3, "focus")}, pct = true},
    {key = "replen", section = "raid", name = "Восполнение", ids = {57669},
        fx = {e("replen", 1, "replen")}, pct = true},
    {key = "lust", section = "raid", name = "Героизм / Жажда крови", ids = {32182, 2825},
        fx = {e("haste_all", 30, "lust")}, pct = true, short = true},
    {key = "draenei", section = "raid", name = "Боевой дух дренея", ids = {28878, 6562},
        fx = {e("hit_all", 1, "draenei")}, pct = true},
    -- the character's own buffs (class = whose): cast on itself, so with the buffs counted
    -- they are in the numbers only when ticked, whether they are on the character or not.
    -- pctOf: the size is a percent of a stat, read from the buff's own tooltip (the word after
    -- the percent); glyph = {glyph spell, what it adds}
    {key = "molten", section = "self", name = "Раскаленный доспех", ids = {43046, 43045, 30482, 373115, 315276},
        fx = {e("crit_r_spi", 35, "magearmor")}, pct = true, pctOf = "дух", glyph = {56382, 20}, class = "MAGE"},
    -- totems (the buff name differs from the totem: "Сила земли", "Источник маны", "Каменная кожа")
    {key = "soe", section = "totem", name = "Тотем силы земли", ids = {58646}, spell = 58643,
        fx = {e("str", 155, "stragi", 1.15), e("agi", 155, "stragi", 1.15)}},
    {key = "manaspring", section = "totem", name = "Тотем источника маны", ids = {58777}, spell = 58774,
        fx = {e("mp5", 91, "mp5", 1.2)}},
    {key = "wf", section = "totem", name = "Тотем неистовства ветра", ids = {8515, 8516}, spell = 8512,
        names = {"Тотем неистовства ветра"}, fx = {e("haste_melee", 20, "mhaste")}, pct = true},
    {key = "woa", section = "totem", name = "Тотем гнева воздуха", ids = {2895}, spell = 3738,
        fx = {e("haste_spell", 5, "shaste")}, pct = true},
    {key = "tow", section = "totem", name = "Тотем гнева", ids = {57663}, spell = 57722,
        fx = {e("sp", 280, "firetotem")}},
    {key = "ft", section = "totem", name = "Тотем языка пламени", ids = {58655}, spell = 58656,
        fx = {e("sp", 144, "firetotem")}},
    {key = "stoneskin", section = "totem", name = "Тотем каменной кожи", ids = {58754}, spell = 58753,
        fx = {e("armor", 1150, "armor", 1.2)}},
    -- on the target (never found on the character)
    {key = "critdebuff", section = "target", name = "Сердце рыцаря / Мастер ядоварения / Тотем гнева", spell = 20337,
        fx = {e("crit_all", 3, "crittarget")}, pct = true, target = true},
    {key = "spellcritdebuff", section = "target", name = "Зимняя стужа / Улучшенный ожог", spell = 12579,
        fx = {e("crit_spell", 5, "spellcrittarget")}, pct = true, target = true},
    {key = "spellhitdebuff", section = "target", name = "Страдание / Улучшенный волшебный огонь", spell = 33198,
        fx = {e("hit_spell", 3, "spellhittarget")}, pct = true, target = true},
    -- flasks: one at a time; the Sirus ones first. mix: the alchemist's bonus (Mixology),
    -- a fixed size per flask in Sirus' own tooltips ("Бонус миксологии"), not a factor
    {key = "flask_sp2", section = "flask", name = "Настой драконьего разума", ids = {270007}, item = 270001,
        fx = {e("sp", 188, "flask")}, one = "flask", mix = {sp = 70}},
    {key = "flask_ap2", section = "flask", name = "Настой силы титана", ids = {270008}, item = 270002,
        fx = {e("ap", 270, "flask")}, one = "flask", mix = {ap = 120}},
    {key = "flask_mp52", section = "flask", name = "Настой текущей воды", ids = {270009}, item = 270003,
        fx = {e("mp5", 68, "flask")}, one = "flask", mix = {mp5 = 30}},
    {key = "flask_hp2", section = "flask", name = "Настой стальной кожи", ids = {270010}, item = 270004,
        fx = {e("health", 1950, "flask")}, one = "flask", mix = {health = 900}},
    {key = "flask_resil", section = "flask", name = "Настой крепости", ids = {270011}, item = 270005,
        fx = {e("resil_r", 135, "flask")}, one = "flask", mix = {resil_r = 60}},
    {key = "flask_sp", section = "flask", name = "Настой ледяного змея", ids = {53755}, item = 46376,
        fx = {e("sp", 125, "flask")}, one = "flask", mix = {sp = 70}},
    {key = "flask_ap", section = "flask", name = "Настой бесконечной ярости", ids = {53760}, item = 46377,
        fx = {e("ap", 180, "flask")}, one = "flask", mix = {ap = 120}},
    {key = "flask_mp5", section = "flask", name = "Настой чистого колдунства", ids = {54212}, item = 46378,
        fx = {e("mp5", 45, "flask")}, one = "flask", mix = {mp5 = 30}},
    {key = "flask_hp", section = "flask", name = "Настой каменной крови", ids = {53758}, item = 46379,
        fx = {e("health", 1300, "flask")}, one = "flask", mix = {health = 900}},
    -- oils on the chest (a temporary enchant): one at a time
    {key = "oil_sp", section = "oil", name = "Иллюзорное масло маны", item = 154169, oil = "Иллюзорное масло маны",
        fx = {e("sp", 52, "oil")}, one = "oil"},
    {key = "oil_ap", section = "oil", name = "Иллюзорное волшебное масло", item = 154170, oil = "Иллюзорное волшебное масло",
        fx = {e("ap", 90, "oil")}, one = "oil"},
    -- food with spices (Sirus): the dish's item, its "Сытость" from Spell.dbc
    food("sfood_haste", "Стейк из королевского ската со специями",
        {e("haste_r", 60, "food"), e("sta", 60, "food_sta")}, {290022}, true, {300091}),
    food("sfood_crit", "Медуза с приправами",
        {e("crit_r", 60, "food"), e("sta", 60, "food_sta")}, {50483}, true, {316198}),
    food("sfood_hit", "Луциан особого приготовления с приправами",
        {e("hit_r", 60, "food"), e("sta", 60, "food_sta")}, {290016}, true, {300071}),
    food("sfood_sp", "Подкопченный лосось со специями",
        {e("sp", 69, "food"), e("sta", 60, "food_sta")}, {290014}, true, {300069}),
    food("sfood_ap", "Сытное кушанье из мамонта с приправами",
        {e("ap", 120, "food"), e("sta", 60, "food_sta")}, {290011}, true, {300066}),
    food("sfood_agi", "Подкопченная дракоперая рыба-ангел с приправами",
        {e("agi", 60, "food"), e("sta", 60, "food_sta")}, {290013}, true, {300068}),
    food("sfood_str", "Филе дракоперой рыбы-ангела с приправами",
        {e("str", 60, "food"), e("sta", 60, "food_sta")}, {290010}, true, {300065}),
    food("sfood_exp", "Люторожий змеестейк с приправами",
        {e("exp_r", 60, "food"), e("sta", 60, "food_sta")}, {290015}, true, {300070}),
    food("sfood_arp", "Сочное мясо люторога со специями",
        {e("arp_r", 60, "food"), e("sta", 60, "food_sta")}, {290018}, true, {300072}),
    food("sfood_mp5", "Сочные сосиски из люторога с приправами",
        {e("mp5", 30, "food"), e("sta", 60, "food_sta")}, {290012}, true, {300067}),
    food("sfood_spi", "Стейк из каракатицы с приправами",
        {e("spi", 60, "food"), e("sta", 60, "food_sta")}, {50482}, true, {316199}),
    food("sfood_feast", "Рыбный пир со специями / Даларанская похлебка из моллюсков со специями",
        {e("ap", 120, "food"), e("sp", 69, "food_sp2"), e("sta", 60, "food_sta")}, {290019, 290023}, true, {300094}),
    -- ordinary food (Wrath)
    food("food_haste", "Стейк из королевского ската / Пережаренное мясо ворга",
        {e("haste_r", 40, "food"), e("sta", 40, "food_sta")}, {34769, 34757}, false, {57332}),
    food("food_crit", "Котлета из змея с пряностями / Синяя медуза с пряностями",
        {e("crit_r", 40, "food"), e("sta", 40, "food_sta")}, {34756, 34768}, false, {57329}),
    food("food_hit", "Луциан особого приготовления",
        {e("hit_r", 40, "food"), e("sta", 40, "food_sta")}, {42996}, false, {57360}),
    food("food_sp", "Лосось с дымком / Нежный стейк из черпорога",
        {e("sp", 46, "food"), e("sta", 40, "food_sta")}, {34767, 34755}, false, {57327}),
    food("food_ap", "Сытное кушанье из мамонта / Вареный северный подкаменщик",
        {e("ap", 80, "food"), e("sta", 40, "food_sta")}, {34754, 34766}, false, {57325}),
    food("food_agi", "Подкопченная дракоперая рыба-ангел",
        {e("agi", 40, "food"), e("sta", 40, "food_sta")}, {42999}, false, {57367}),
    food("food_str", "Филе дракоперой рыбы-ангела",
        {e("str", 40, "food"), e("sta", 40, "food_sta")}, {43000}, false, {57371}),
    food("food_exp", "Люторожий змеестейк",
        {e("exp_r", 40, "food"), e("sta", 40, "food_sta")}, {42994}, false, {57356}),
    food("food_arp", "Сочное мясо люторога",
        {e("arp_r", 40, "food"), e("sta", 40, "food_sta")}, {42995}, false, {57358}),
    food("food_mp5", "Сочные сосиски из люторога / Острая жареная сельдь",
        {e("mp5", 20, "food"), e("sta", 40, "food_sta")}, {34758, 42993}, false, {57334}),
    food("food_spi", "Стейк из каракатицы",
        {e("spi", 40, "food"), e("sta", 40, "food_sta")}, {42998}, false, {57365}),
    food("food_feast", "Рыбный пир",
        {e("ap", 80, "food"), e("sp", 46, "food_sp2"), e("sta", 40, "food_sta")}, {43015}, false, {57399}),
}
buffs.SECTIONS = {
    {key = "raid", name = "Рейдовые баффы"},
    {key = "self", name = "Свои баффы"},
    {key = "totem", name = "Тотемы"},
    {key = "target", name = "Дебаффы на цели"},
    {key = "flask", name = "Настои"},
    {key = "oil", name = "Масла"},
    {key = "spiced", name = "Еда со специями"},
    {key = "food", name = "Еда"},
}
buffs.byKey = {}
for _, b in ipairs(buffs.LIST) do buffs.byKey[b.key] = b end
-- a class's own buff is listed for that class only
function buffs.shown(b) return not b.class or b.class == A.class() end

function buffs.icon(b)
    if b.item then return A.items.icon(b.item) end
    local id = b.spell or (b.ids and b.ids[1])
    local _, _, icon = GetSpellInfo(id or 0)
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

---------------------------------------------------------------- saved choice
-- The buffs, the professions and the racial choice belong to a SET: a saved set carries
-- its own (plan.buffs, kept with the preset), so two sets may differ in them and be
-- compared - the same gear with alchemy and without. A plan that is not a saved set (what
-- is worn, a draft) uses the character's (A.cdb.buffs).
-- {enabled, imp, sel = {buff key = true}, alchemy, own, prof = {[skill line] = true / false},
--  racial = {allied = the allied race's gift: "sp", "ap", "sta", or false for none}}
local function fix(c)
    if type(c.sel) ~= "table" then c.sel = {} end
    -- alchemy: nil = by the profession, true / false = set by hand
    if c.alchemy ~= nil and type(c.alchemy) ~= "boolean" then c.alchemy = nil end
    -- own: false = the own auras are not counted by themselves (nil: they are, the default)
    if c.own ~= nil and c.own ~= false then c.own = nil end
    -- prof: the other professions set by hand; racial: the allied race's gift
    if c.prof ~= nil and type(c.prof) ~= "table" then c.prof = nil end
    if c.racial ~= nil and type(c.racial) ~= "table" then c.racial = nil end
    -- until 1.10 it was {[flyout spell] = option}, the sign's passives among them
    for k, v in pairs(c.racial or {}) do
        if k ~= "allied" then
            local gift = c.racial.allied
            for _, id in pairs(c.racial) do if gift == nil then gift = A.racials and A.racials.kindOf(id) end end
            c.racial = gift ~= nil and {allied = gift} or nil
            break
        end
    end
    return c
end
function buffs.charCfg()
    local c = A.cdb.buffs
    if type(c) ~= "table" then
        c = {enabled = false, imp = true, sel = {}}
        A.cdb.buffs = c
    end
    return fix(c)
end
function buffs.copyCfg(c)
    if type(c) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(c) do
        if type(v) == "table" then
            local t = {}
            for k2, v2 in pairs(v) do t[k2] = v2 end
            out[k] = t
        else
            out[k] = v
        end
    end
    return out
end
-- the choice of the plan on screen
function buffs.cfg()
    local p = A.state and A.state.plan
    if p and p.presetId then
        -- a set saved before sets had their own starts from the character's
        if type(p.buffs) ~= "table" then p.buffs = buffs.copyCfg(buffs.charCfg()) end
        return fix(p.buffs)
    end
    return buffs.charCfg()
end
function buffs.enabled() return A.cdb and buffs.cfg().enabled end

---------------------------------------------------------------- the alchemist's flasks
-- the profession is learnt when its spell is in the spell book (as gear.hasProfession
-- checks the others): Alchemy or Mixology itself
local function knows(id)
    local n = GetSpellInfo(id)
    return n and GetSpellInfo(n) ~= nil
end
function buffs.hasAlchemy() return (knows(2259) or knows(53042)) and true or false end
-- what the "Алхимия" box shows: set by hand, or the profession
function buffs.alchemy()
    local v = buffs.cfg().alchemy
    if v == nil then return buffs.hasAlchemy() end
    return v
end
-- a click: the profession's own answer goes back to automatic
function buffs.setAlchemy(v)
    v = v and true or false
    if v == buffs.hasAlchemy() then v = nil end
    buffs.cfg().alchemy = v
    A.fire("BUFFS_CHANGED")
end
-- the bonus a flask gets: false, true (the listed size) or {stat = size} read from its tooltip.
-- mix: buffs.scan()'s second result (key = what the flask on the character shows).
-- live: the flask as it is on the character (its own tooltip), not as chosen.
---------------------------------------------------------------- professions
-- What a profession gives the planner: a passive (mining, skinning), the alchemist's flask
-- bonus, or the right to wear what only its master can - the jeweler's gems, ring enchants,
-- the smith's sockets, the "for yourself only" enchants. A set has the character's
-- professions unless one is switched by hand (cfg.prof; the alchemy in cfg.alchemy): then
-- the set is counted as that craftsman's, and what he could not wear is marked and left
-- out of the numbers (Gear.lua). passive: {stat of the totals, {{rank spell, value}, ...}
-- from the highest} - the Sirus values of Spell.dbc.
local PROFS = {
    {skill = 171, name = "Алхимия", spell = 2259, gives = "Бонус миксологии к настоям."},
    {skill = 755, name = "Ювелирное дело", spell = 25229, gives = "Камни ювелира (до трех в наборе)."},
    {skill = 164, name = "Кузнечное дело", spell = 2018, gives = "Дополнительные гнезда в наручах и перчатках."},
    {skill = 333, name = "Наложение чар", spell = 7411, gives = "Чары на кольца."},
    {skill = 202, name = "Инженерное дело", spell = 4036, gives = "Инженерные улучшения вещей (перчатки, плащ, пояс, обувь)."},
    {skill = 773, name = "Начертание", spell = 45357, gives = "Начертания мастера на плечи."},
    {skill = 165, name = "Кожевничество", spell = 2108, gives = "Меховая подкладка на наручи."},
    {skill = 197, name = "Портняжное дело", spell = 3908, gives = "Вышивка на плащ и нити для себя."},
    {skill = 186, name = "Горное дело", spell = 2575, gives = "«Крепость»: +90 к выносливости.",
        passive = {"sta", {{53040, 90}, {53124, 30}, {53123, 10}, {53122, 7}, {53121, 5}, {53120, 3}}}},
    {skill = 393, name = "Снятие шкур", spell = 8613, gives = "«Знаток анатомии»: +60 к рейтингу критического удара.",
        passive = {"crit_r", {{53666, 60}, {53665, 20}, {53664, 12}, {53663, 9}, {53662, 6}, {53125, 3}}}},
}
buffs.PROFS = PROFS
local profBySkill = {}
for _, p in ipairs(PROFS) do profBySkill[p.skill] = p end
buffs.profBySkill = profBySkill

-- what the worn gear proves: a jeweler's gem, a ring enchant or a smith's socket is worn by
-- its master only, so the character has that profession even if its spell is not found
-- {[skill] = true} of a gear table
local function proves(g)
    local out = {}
    if type(g) ~= "table" then return out end
    for slot, e in pairs(g) do
        if type(e) == "table" then
            local en = (e.ench or 0) > 0 and D.ench[e.ench]
            if en and (en[5] or 0) > 0 then out[en[5]] = true end
            if e.extra and (slot == 9 or slot == 10) then out[164] = true end
            for i = 1, 4 do
                if e.gems and (e.gems[i] or 0) > 0 then
                    local okg, gem = pcall(A.items.socketGem, e, i)
                    if okg and gem and (gem.skill or 0) > 0 then out[gem.skill] = true end
                end
            end
        end
    end
    return out
end
buffs.proves = proves
local evid, evidAt
local function evidence()
    if evid and GetTime() - evidAt < 5 then return evid end
    evidAt = GetTime()
    local ok, g = pcall(function() return (A.state and A.state.equipped) or A.gear.equipped() end)
    evid = proves(ok and g or nil)
    return evid
end
-- the character itself has the profession
function buffs.realProf(skill)
    if evidence()[skill] then return true end
    if skill == 171 then return buffs.hasAlchemy() end
    if A.gear.PROF_NAME[skill] then return A.gear.hasProfession(skill) and true or false end
    local p = profBySkill[skill]
    return (p and knows(p.spell)) and true or false
end
-- set by hand for the set: true / false, or nil (as the character's)
function buffs.profOverride(skill, cfg)
    cfg = cfg or buffs.cfg()
    if skill == 171 then return cfg.alchemy end
    return cfg.prof and cfg.prof[skill]
end
-- The profession of a set when nothing is set by hand: true / false, or nil - it cannot
-- be told. foreign: the gear of another player's set (nil: of the plan on screen, false:
-- this character). Of another player only what his gear proves is known - a jeweler's
-- gem, a ring enchant, a smith's socket, a "for yourself" enchant; the rest stays in
-- question: nothing is held back for it and no passive is counted. The alchemy is always
-- this character's own: the flask is his.
function buffs.autoProf(skill, foreign)
    if foreign == nil then
        local p = A.state and A.state.plan
        foreign = p and p.foreign and (p.gear or true)
    end
    if foreign and skill ~= 171 then
        if type(foreign) == "table" and proves(foreign)[skill] then return true end
        return nil
    end
    return buffs.realProf(skill)
end
-- the set counts as having the profession (nil: in question)
function buffs.hasProf(skill, cfg, foreign)
    if not skill or skill == 0 then return true end
    local v = buffs.profOverride(skill, cfg)
    if v ~= nil then return v end
    return buffs.autoProf(skill, foreign)
end
-- set by hand exactly: true / false, nil = automatic again
function buffs.setProfRaw(skill, v)
    local c = buffs.cfg()
    if skill == 171 then
        c.alchemy = v
    else
        c.prof = c.prof or {}
        c.prof[skill] = v
        if not next(c.prof) then c.prof = nil end
    end
    A.fire("BUFFS_CHANGED")
end
-- a click: the profession's own answer goes back to automatic
function buffs.setProf(skill, v)
    local c = buffs.cfg()
    v = v and true or false
    if v == buffs.autoProf(skill) then v = nil end
    if skill == 171 then
        c.alchemy = v
    else
        c.prof = c.prof or {}
        c.prof[skill] = v
        if not next(c.prof) then c.prof = nil end
    end
    A.fire("BUFFS_CHANGED")
end
-- every profession of a set: {[skill] = true / false}; one in question is left out (nil)
function buffs.profs(cfg, foreign)
    local out = {}
    for _, p in ipairs(PROFS) do
        local v = buffs.hasProf(p.skill, cfg, foreign)
        if v ~= nil then out[p.skill] = v and true or false end
    end
    return out
end
-- the passives of a set of professions as totals. A profession the character really has
-- gives what its known rank gives; one only supposed gives the highest rank.
local function profTotals(map, realMap)
    local t = {}
    for _, p in ipairs(PROFS) do
        if p.passive and map[p.skill] then
            local ranks, v = p.passive[2], nil
            local known = rawget(_G, "IsSpellKnown")
            if realMap[p.skill] and type(known) == "function" then
                for _, r in ipairs(ranks) do
                    local ok, has = pcall(known, r[1])
                    if ok and has then v = r[2]; break end
                end
            end
            t[p.passive[1]] = (t[p.passive[1]] or 0) + (v or ranks[1][2])
        end
    end
    return t
end

---------------------------------------------------------------- the allied race's gift of a set
-- the one the set is counted with, the one the character has (racials.gifts)
function buffs.gift() return A.racials.gifts(buffs.cfg().racial) end
-- "sp", "ap", "sta", false: without it; nil: as on the character
function buffs.setGift(kind)
    buffs.cfg().racial = kind ~= nil and {allied = kind} or nil
    A.fire("BUFFS_CHANGED")
end

function buffs.mixFor(key, mix, live, cfg)
    local b = buffs.byKey[key]
    if not (b and b.mix) then return false end
    local m = mix and mix[key]
    if not live then
        local v = (cfg or buffs.cfg()).alchemy
        if v == false then return false end
        if v == true then return type(m) == "table" and m or true end
    end
    if m ~= nil then return m end
    return buffs.hasAlchemy()
end

function buffs.toggle(key)
    local c = buffs.cfg()
    local b = buffs.byKey[key]
    if not b then return end
    if c.sel[key] then
        c.sel[key] = nil
    else
        if b.one then for k in pairs(c.sel) do if buffs.byKey[k] and buffs.byKey[k].one == b.one then c.sel[k] = nil end end end
        c.sel[key] = true
    end
    A.fire("BUFFS_CHANGED")
end

---------------------------------------------------------------- what is on the character now
local names, ids
local function indexes()
    if names then return names, ids end
    names, ids = {}, {}
    for _, b in ipairs(buffs.LIST) do
        for _, id in ipairs(b.ids or {}) do
            ids[id] = ids[id] or b.key
            local n = GetSpellInfo(id)
            if n then names[n] = names[n] or b.key end
        end
        for _, n in ipairs(b.names or {}) do names[n] = names[n] or b.key end
    end
    names.__food = GetSpellInfo(57399) or "Сытость"
    return names, ids
end

local function tooltipLines(setter, ...)
    local tip = A.items.scanTip
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip[setter](tip, ...)
    local parts = {}
    for i = 1, tip:NumLines() do
        local fs = _G["ArimArmoryScanTipTextLeft" .. i]
        local t = fs and fs:GetText()
        if t then parts[#parts + 1] = t end
    end
    return parts
end

-- the real size of a flat buff from its tooltip: {stat = value}
local function measured(b, text)
    local st = A.parseStats(text)
    local out, any = {}, false
    for _, fx in ipairs(b.fx) do
        local stat = fx[1]
        local v
        if stat == "all" then v = st.str else v = st[stat] end
        if v and v > 0 then out[stat] = v; any = true end
    end
    return any and out or nil
end

-- the size of a buff that is a percent of a stat: the number before a "%" that is followed
-- by the stat's word ("... на 35% от показателя духа, ... на 5%" -> 35)
local function measuredPct(b, text)
    local low = A.lower(A.plain(text or ""))
    for n, tail in low:gmatch("(%d+)%%([^%d]*)") do
        if tail:find(b.pctOf, 1, true) then return {[b.fx[1][1]] = tonumber(n)} end
    end
end

-- the character has this glyph in a socket
local function hasGlyph(spell)
    local info = rawget(_G, "GetGlyphSocketInfo")
    if type(info) ~= "function" then return false end
    for i = 1, 6 do
        local ok, _, _, id = pcall(info, i)
        if ok and id == spell then return true end
    end
    return false
end

-- A flask's tooltip shows its own size ($s1 of the spell, without the bonus) and, when the
-- drinker knows Mixology and the recipe, "Бонус миксологии: ... на 70 ед." on its own line;
-- with Mixology but not the recipe, "Вам нужно изучить рецепт...". Returns the flask's own
-- text and true / {stat = bonus} (the bonus is there), false (no recipe) or nil (no word of it).
local function mixology(b, text)
    local low = A.lower(A.plain(text))
    local at = low:find("бонус миксолог", 1, true)
    local need = low:find("изучить рецепт", 1, true)
    local own = low:sub(1, math.min(at or #low + 1, need or #low + 1) - 1)
    if at then
        local stop = math.min(low:find("|n", at, true) or #low + 1, low:find("\n", at, true) or #low + 1)
        return own, measured(b, low:sub(at, stop - 1)) or true
    end
    if need then return own, false end
    return own, nil
end

-- {key = true or {stat = value}} of the modelled buffs on the character, and the food stats;
-- second: {flask key = what its tooltip says of the alchemist's bonus} (see mixology)
function buffs.scan()
    local found, mix = {}, {}
    local byName, byId = indexes()
    for i = 1, 40 do
        local name, _, _, _, _, _, _, _, _, _, spellId = UnitBuff("player", i)
        if not name then break end
        local key = (spellId and byId[spellId]) or byName[name]
        if key and not found[key] then
            local b = buffs.byKey[key]
            if b.pctOf then
                found[key] = measuredPct(b, table.concat(tooltipLines("SetUnitBuff", "player", i), " ", 2)) or true
            elseif b.pct then
                found[key] = true
            else
                local text = table.concat(tooltipLines("SetUnitBuff", "player", i), " ", 2)
                if b.mix then text, mix[key] = mixology(b, text) end
                found[key] = measured(b, text) or true
            end
        elseif name == byName.__food and not found.__food then
            found.__food = A.parseStats(table.concat(tooltipLines("SetUnitBuff", "player", i), " ", 2))
        end
    end
    -- an oil shows only on the chest's tooltip
    for _, line in ipairs(tooltipLines("SetInventoryItem", "player", 5)) do
        for _, b in ipairs(buffs.LIST) do
            if b.oil and line:find(b.oil, 1, true) then found[b.key] = true end
        end
    end
    return found, mix
end

---------------------------------------------------------------- totals
-- mixed: buffs.mixFor() of the buff (false / true / {stat = bonus})
local function value(b, fx, sizes, imp, mixed)
    local v
    if sizes and type(sizes) == "table" and sizes[fx[1]] then
        v = sizes[fx[1]]
    else
        v = fx[2]
        if imp and fx[4] then v = floor(v * fx[4] + .5) end
    end
    -- a glyph of the character's adds to the listed size; a tooltip may or may not hold it
    if b.glyph and hasGlyph(b.glyph[1]) then v = max(v, fx[2] + b.glyph[2]) end
    if mixed and b.mix then v = v + ((type(mixed) == "table" and mixed[fx[1]]) or b.mix[fx[1]] or 0) end
    return v
end

local function newTotals()
    return {str = 0, agi = 0, sta = 0, int = 0, spi = 0, ap = 0, sp = 0, mp5 = 0, health = 0, armor = 0,
        pct_all = 0, pct_ap = 0, crit_phys = 0, crit_spell = 0, crit_all = 0, hit_all = 0, hit_spell = 0, replen = 0,
        mhaste = 1, shaste = 1, rhaste = 1, haste_r = 0, crit_r = 0, hit_r = 0, exp_r = 0, arp_r = 0, resil_r = 0,
        -- crit_r_spi: crit rating as a percent of the spirit; t_...: the part of the crit that
        -- is a debuff on the target (the character window does not show it, Stats.lua)
        crit_r_spi = 0, t_crit_all = 0, t_crit_spell = 0, list = {}}
end

-- mix, live: for the flasks' alchemist bonus (buffs.mixFor); without mix nothing is added
function buffs.totals(keys, found, imp, mix, live, cfg)
    local best = {}
    for key in pairs(keys) do
        local b = buffs.byKey[key]
        if b then
            local mixed = mix and b.mix and buffs.mixFor(key, mix, live, cfg)
            for _, fx in ipairs(b.fx) do
                local id = fx[3] .. ":" .. fx[1]
                local v = value(b, fx, found and found[key], imp, mixed)
                if not best[id] or v > best[id].v then best[id] = {v = v, stat = fx[1], key = key, target = b.target} end
            end
        end
    end
    local t = newTotals()
    for _, x in pairs(best) do
        local s, v = x.stat, x.v
        t.list[x.key] = true
        if s == "all" then
            for _, k in ipairs({"str", "agi", "sta", "int", "spi"}) do t[k] = t[k] + v end
        elseif s == "haste_melee" then t.mhaste = t.mhaste * (1 + v / 100)
        elseif s == "haste_spell" then t.shaste = t.shaste * (1 + v / 100)
        elseif s == "haste_all" then
            t.mhaste = t.mhaste * (1 + v / 100); t.shaste = t.shaste * (1 + v / 100); t.rhaste = t.rhaste * (1 + v / 100)
        elseif t[s] then t[s] = t[s] + v end
        if x.target and t["t_" .. s] then t["t_" .. s] = t["t_" .. s] + v end
    end
    return t
end

-- food on the character that is not one of the listed dishes: its own tooltip numbers
local RATING_KEY = {haste = "haste_r", crit = "crit_r", hit = "hit_r", exp = "exp_r", arp = "arp_r", resil = "resil_r"}
function buffs.foodTotals(st)
    local t = newTotals()
    if type(st) ~= "table" then return t end
    for k, v in pairs(st) do
        local key = RATING_KEY[k] or k
        if type(t[key]) == "number" then t[key] = t[key] + v end
    end
    return t
end

local function merge(a, b)
    for k, v in pairs(b) do
        if k == "mhaste" or k == "shaste" or k == "rhaste" then a[k] = a[k] * v
        elseif type(v) == "number" then a[k] = (a[k] or 0) + v end
    end
    return a
end

-- the totals of a set of buffs, with the food on the character unless a dish is chosen
local function selTotals(keys, found, mix, c, live)
    local t = buffs.totals(keys, found, c.imp, mix, live, c)
    local dish = false
    for k in pairs(keys) do if buffs.byKey[k] and buffs.byKey[k].food then dish = true end end
    -- (c.noFood: «Снять все» took the food off too - it stays off until «Как сейчас»)
    if found.__food and not dish and not c.noFood then merge(t, buffs.foodTotals(found.__food)) end
    return t
end

-- {now, sel, found, mix, enabled, selKeys, selLive}: what is on the character and what is
-- chosen. With the buffs off the chosen set is the present one, so nothing changes. A
-- flask on the character comes off with the bonus it really has (its tooltip); the chosen
-- one gets the bonus the "Алхимия" box says.
-- cfg: the choice of a set (nil: of the plan on screen). opts.real: the buffs of cfg on
-- the character as it is - its own professions and racial choice (a side of a comparison
-- that has no choice of its own: what is worn, a set saved before sets kept theirs);
-- opts.foreign: the gear of another player's set (false: this character's).
-- Also profs = {[skill] = true / false} of the set (nil with real: nothing is held back),
-- racial = the allied race's gift picked, cfg.
function buffs.state(cfg, opts)
    local found, mix = buffs.scan()
    local present = {}
    for k in pairs(found) do if k ~= "__food" then present[k] = true end end
    local c = cfg or buffs.cfg()
    local real = opts and opts.real
    if real then c = {enabled = c.enabled, imp = c.imp, sel = c.sel, own = c.own, noFood = c.noFood} end
    local now = buffs.totals(present, found, c.imp, mix, true, c)
    if found.__food then merge(now, buffs.foodTotals(found.__food)) end
    local sel, selKeys
    if c.enabled then
        sel, selKeys = selTotals(c.sel, found, mix, c, false), c.sel
    else
        sel, selKeys = now, present
    end
    -- professions: the character's passives are in its numbers already; the set's may differ
    local realMap = buffs.profs({}, false)
    local map = real and realMap or buffs.profs(c, opts and opts.foreign or false)
    local pn, ps = profTotals(realMap, realMap), profTotals(map, realMap)
    local differ = false
    for k, v in pairs(pn) do if ps[k] ~= v then differ = true end end
    for k, v in pairs(ps) do if pn[k] ~= v then differ = true end end
    if differ and sel == now then
        sel = {}
        for k, v in pairs(now) do sel[k] = v end
    end
    merge(now, pn)
    if sel ~= now then merge(sel, ps) end
    return {now = now, sel = sel, found = found, mix = mix, enabled = c.enabled, selKeys = selKeys,
        selLive = not c.enabled, cfg = c, profs = (not real) and map or nil, profSel = ps,
        racial = (not real) and c.racial or nil}
end

---------------------------------------------------------------- the character's own auras
-- Auras the character's own talents give it (and its group): they are there whatever the
-- raid brings, so with the box "Свои ауры" (on by default) they always count - and they
-- come and go with the talents of the plan: a druid who drops "Вожак стаи" in the planner
-- loses its crit. Blessings, totems and flasks are not such: they are chosen by hand.
-- [buff key] = {[class] = {talent rank spells}}
local OWN = {
    lotp = {DRUID = {17007}, WARRIOR = {29801}},
    moonkin = {DRUID = {24858}, SHAMAN = {51466, 51470}},
    appct = {HUNTER = {19506}, SHAMAN = {30802, 30808, 30809}, DEATHKNIGHT = {53137, 53138}},
    icy = {DEATHKNIGHT = {55610}},
    haste3 = {DRUID = {48384, 48395, 48396}, PALADIN = {53379, 53484, 53648}},
    devotion = {PALADIN = {20138, 20139, 20140}},
}
buffs.OWN = OWN
function buffs.ownOn(c)
    c = c or (A.cdb and buffs.cfg()) or nil
    return not (type(c) == "table" and c.own == false)
end
-- the own auras are put in by themselves: the box is on and the way of counting is the
-- full one (the character window's way has an aura only while it is up)
function buffs.ownCounted() return buffs.ownOn() and not (A.stats and A.stats.sheetMode()) end
function buffs.setOwn(v)
    local c = buffs.cfg()
    if v then c.own = nil else c.own = false end
    A.fire("BUFFS_CHANGED")
end
-- {buff key = true} of the auras a talent snapshot of this character gives
function buffs.ownKeys(snap)
    local out = {}
    if type(snap) ~= "table" or type(snap.ranks) ~= "table" or not A.talents then return out end
    local tree = A.talents.tree()
    if not tree then return out end
    local learned = {}
    for tab, tt in ipairs(tree) do
        local ranks = snap.ranks[tab] or {}
        for _, tl in ipairs(tt.list) do
            local r = ranks[tl.index] or 0
            if r > 0 then
                local spell = A.talents.spell(tab, tl.index, r)
                if spell then learned[spell] = true end
            end
        end
    end
    local class = A.class()
    for key, byClass in pairs(OWN) do
        for _, spell in ipairs(byClass[class] or {}) do
            if learned[spell] then out[key] = true end
        end
    end
    return out
end
-- buffs.state() with the own auras of the plan's talents (tal = {plan, live}); also
-- ownOnly: those auras alone (their haste counts with the buffs off too).
-- add = false (the character window's way of counting, Stats.lua): an aura that is not on
-- the character is not put in - the window has it only while it is up; one that is on
-- still goes with a talent the plan drops.
function buffs.withOwn(B, tal, add)
    if not B or not buffs.ownOn(B.cfg) then return B end
    local planOwn = buffs.ownKeys(tal and (tal.plan or tal.live))
    local liveOwn = buffs.ownKeys(tal and tal.live)
    if not next(planOwn) and not next(liveOwn) then return B end
    local keys, changed = {}, false
    for k in pairs(B.selKeys or {}) do keys[k] = true end
    -- the buffs as they are on the character: an aura of its own talents goes with them
    if B.selLive then
        for k in pairs(liveOwn) do
            if keys[k] and not planOwn[k] then keys[k] = nil; changed = true end
        end
    end
    if add ~= false then
        for k in pairs(planOwn) do
            if not keys[k] then keys[k] = true; changed = true end
        end
    end
    local c = B.cfg or (A.cdb and buffs.cfg()) or {imp = true, sel = {}}
    local out = {}
    for k, v in pairs(B) do out[k] = v end
    out.own = planOwn
    out.ownOnly = buffs.totals(planOwn, B.found, c.imp)
    if changed then
        out.sel = selTotals(keys, B.found or {}, B.mix, c, B.selLive)
        -- the totals are made anew: the set's profession passives go back in
        merge(out.sel, B.profSel or {})
        out.selKeys = keys
    end
    return out
end

function buffs.selectPresent()
    local found = buffs.scan()
    local c = buffs.cfg()
    c.sel = {}
    c.noFood = nil
    for k in pairs(found) do if k ~= "__food" then c.sel[k] = true end end
    A.fire("BUFFS_CHANGED")
end

-- a full raid: the best of each kind (flask, oil and food stay as chosen)
local RAID = {"motw", "kings", "fort", "ai", "spirit", "might", "wisdom", "soe", "cshout", "devotion", "appct",
    "wf", "woa", "haste3", "lotp", "moonkin", "tow", "replen", "critdebuff", "spellcritdebuff", "spellhitdebuff"}
function buffs.selectRaid()
    local c = buffs.cfg()
    local keep = {}
    for k in pairs(c.sel) do local b = buffs.byKey[k]; if b and b.one then keep[k] = true end end
    c.sel = keep
    for _, k in ipairs(RAID) do c.sel[k] = true end
    A.fire("BUFFS_CHANGED")
end
-- nothing at all: the food on the character goes too (it used to stay in the numbers,
-- since no dish was ticked) - until «Как сейчас» or a dish ticked by hand
function buffs.clear()
    local c = buffs.cfg()
    c.sel = {}
    c.noFood = true
    A.fire("BUFFS_CHANGED")
end

-- effect text for the tooltip; mixed: with the alchemist's bonus (buffs.mixFor), bonusOnly:
-- the bonus alone
function buffs.describe(b, found, mixed, bonusOnly)
    local c = buffs.cfg()
    local parts = {}
    local short = {str = "к силе", agi = "к ловкости", sta = "к выносливости", int = "к интеллекту", spi = "к духу",
        all = "ко всем характеристикам", ap = "к силе атаки", sp = "к силе заклинаний", mp5 = "маны за 5 с",
        health = "к здоровью", armor = "к броне", pct_all = "% ко всем характеристикам", pct_ap = "% к силе атаки",
        haste_melee = "% к скорости ближнего боя", haste_spell = "% к скорости заклинаний", haste_all = "% к скорости",
        crit_phys = "% к физическому криту", crit_spell = "% к криту заклинаний", crit_all = "% к криту",
        hit_all = "% к меткости", hit_spell = "% к меткости заклинаний", replen = "% маны за 5 с",
        haste_r = "к рейтингу скорости", crit_r = "к рейтингу крита", hit_r = "к рейтингу меткости",
        exp_r = "к рейтингу мастерства", arp_r = "к рейтингу пробивания брони", resil_r = "к рейтингу устойчивости",
        crit_r_spi = "% духа в рейтинг крита"}
    for _, fx in ipairs(b.fx) do
        local v = value(b, fx, found and found[b.key], c.imp, mixed)
        if bonusOnly then v = v - value(b, fx, found and found[b.key], c.imp) end
        local s = short[fx[1]] or fx[1]
        local txt = s:sub(1, 1) == "%" and ("+" .. v .. s) or ("+" .. v .. " " .. s)
        if not (bonusOnly and v == 0) then parts[#parts + 1] = txt end
    end
    return table.concat(parts, ", ")
end

A.on("UNIT_AURA", function(_, unit)
    if unit == "player" then A.fire("PLAYER_BUFFS_CHANGED") end
end)

-- a change of a saved set's own choice is an edit of the set: it waits for "save" like a
-- change of its gear, and survives a reload with the plan
A.listen("BUFFS_CHANGED", function()
    local p = A.state and A.state.plan
    if p and p.presetId then p.dirty = true end
    if A.savePlan then A.savePlan() end
end)
