local A = ArimArmory
-- Stats: the character's own numbers and what a planned set would change.
-- The live values (with talents, buffs and form) are the anchor; a plan moves them
-- by the difference of its gear sums from the gear worn now, of its talents from the
-- character's talents and of the chosen buffs from the buffs on the character,
-- converted with the character's own multipliers and rating ratios.
local D = A.data
local stats = {}
A.stats = stats

local floor, max, min, abs, sqrt, pairs, ipairs, type, pcall = math.floor, math.max, math.min, math.abs, math.sqrt, pairs, ipairs, type, pcall
local band = bit.band

---------------------------------------------------------------- rating ratios
-- rating needed for 1% (or 1 point of defense / expertise); cr is the game's CR_* constant
function stats.per(cr)
    local ok, rating = pcall(GetCombatRating, cr)
    local ok2, bonus = pcall(GetCombatRatingBonus, cr)
    if ok and ok2 and rating and bonus and rating >= 10 and bonus > 0 then return rating / bonus end
    local base = D.rating[cr - 1]
    if not base then return 1e9 end
    local sc = D.ratingScalar[A.class()]
    return base / ((sc and sc[cr - 1]) or 1)
end

local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

---------------------------------------------------------------- the character now
local STAT_KEYS = {"str", "agi", "sta", "int", "spi"}
stats.STAT_KEYS = STAT_KEYS
local STAT_OF = {[0] = "str", [1] = "agi", [2] = "sta", [3] = "int", [4] = "spi"}
-- melee attack power per point of strength / agility, for a client without GetAttackPowerForStat
local AP_STR = {WARRIOR = 2, PALADIN = 2, DEATHKNIGHT = 2, DRUID = 2}
local AP_AGI = {ROGUE = 1, HUNTER = 1, SHAMAN = 1}
-- Dodge and parry diminish: of the part x that comes from ratings, defense rating and the
-- agility above the base, the character gets x * cap / (x + cap * k) (the 3.3.5 server).
-- Dodge per point of agility is the class's crit per agility times a class factor.
-- Sirus has its own k (changed in 2017, by its staff on the forum): 1.1 for the warrior,
-- the paladin and the death knight, 1.2 for the others (stock 3.3.5: .956 / .972 / .988);
-- the caps are the stock ones. An attacker's miss diminishes the same way with the cap 16.
local DR_K = {WARRIOR = 1.1, PALADIN = 1.1, DEATHKNIGHT = 1.1, DRUID = 1.2, HUNTER = 1.2, ROGUE = 1.2,
    SHAMAN = 1.2, MAGE = 1.2, PRIEST = 1.2, WARLOCK = 1.2}
stats.DR_K = DR_K
local MISS_CAP = 16
local DODGE_CAP = {WARRIOR = 88.129021, PALADIN = 88.129021, DEATHKNIGHT = 88.129021, DRUID = 116.890707,
    HUNTER = 145.560408, ROGUE = 145.560408, SHAMAN = 145.560408, MAGE = 150.375940, PRIEST = 150.375940,
    WARLOCK = 150.375940}
local PARRY_CAP = {WARRIOR = 47.003525, PALADIN = 47.003525, DEATHKNIGHT = 47.003525, HUNTER = 145.560408,
    ROGUE = 145.560408, SHAMAN = 145.560408}
local CRIT_TO_DODGE = {WARRIOR = .85 / 1.15, PALADIN = 1 / 1.15, HUNTER = 1.11 / 1.15, ROGUE = 2 / 1.15,
    PRIEST = 1 / 1.15, DEATHKNIGHT = .85 / 1.15, SHAMAN = 1 / 1.15, MAGE = 1 / 1.15, WARLOCK = .97 / 1.15,
    DRUID = 2 / 1.15}
-- the form the character is in, as the number the talents' form masks count from (cat 1,
-- tree 2, bear 5, dire bear 8, battle / defensive / berserker stance 17 / 18 / 19,
-- shadowform 28, stealth 30, moonkin 31); the forms are told by their spells' names
-- A death knight's presences are on that bar too, but no talent names them by a number: they
-- go by their spell ids.
local FORM_SPELL = {[768] = 1, [33891] = 2, [783] = 3, [1066] = 4, [5487] = 5, [9634] = 8, [2457] = 17, [71] = 18,
    [2458] = 19, [15473] = 28, [1784] = 30, [24858] = 31, [48263] = 48263, [48265] = 48265, [48266] = 48266}
-- What a form gives by itself (its passive spell: 1178, 9635, 24905, 48263 with 61261), as
-- talentFx tuples: the live numbers hold it, so what a plan adds is worth that much more -
-- the armor of a dire bear's leather counts 4.7 times, a frost knight's stamina 1.08 times.
local FORM_FX = {
    [5] = {{142, 1, 0, 180}, {137, 2, 0, 25}},
    [8] = {{142, 1, 0, 370}, {137, 2, 0, 25}},
    [31] = {{142, 1, 0, 370}},
    [48263] = {{142, 1, 0, 60}, {137, 2, 0, 8}},
}
-- What a talent gives in a form only and the server scripts (a dummy effect in the data):
-- [rank spell] = {[form] = tuple}. "Сердце дикой природы", "Естественный отбор", "Великая власть льда"
local TALENT_FORM = {}
for spell, v in pairs({[17003] = 2, [17004] = 4, [17005] = 6, [17006] = 8, [24894] = 10}) do
    TALENT_FORM[spell] = {[1] = {166, 0, 0, v}, [5] = {137, 2, 0, v}, [8] = {137, 2, 0, v}}
end
for spell, v in pairs({[33853] = 11, [33855] = 22, [33856] = 33}) do
    TALENT_FORM[spell] = {[5] = {142, 1, 0, v}, [8] = {142, 1, 0, v}}
end
for spell, v in pairs({[50384] = 4, [50385] = 8}) do
    TALENT_FORM[spell] = {[48265] = {137, 2, 0, v}, [48266] = {137, 2, 0, v}}
end
-- A druid in cat, bear and moonkin form fights with the attack power of the weapon's damage
-- per second (the server: dps x 14 - 767); "Удары хищника" adds a part of it in cat and bear.
local FERAL_AP = {[1] = true, [5] = true, [8] = true, [31] = true}
local PREDATOR = {[16972] = 7, [16974] = 14, [16975] = 20}
local function currentForm()
    local count, info = rawget(_G, "GetNumShapeshiftForms"), rawget(_G, "GetShapeshiftFormInfo")
    if type(count) ~= "function" or type(info) ~= "function" then return nil end
    for i = 1, count() or 0 do
        local _, name, active = info(i)
        if active and name then
            for spell, form in pairs(FORM_SPELL) do
                if GetSpellInfo(spell) == name then return form end
            end
        end
    end
end

function stats.live()
    local L = {}
    -- UnitStat: the whole stat (gear and buffs in it), the effective one, the green part,
    -- the red part. There is no bare base in it: the white number of the character sheet
    -- is the first minus the two parts, and it holds the talents' percents already.
    for i, k in ipairs(STAT_KEYS) do
        local whole, eff, pos, neg = UnitStat("player", i)
        L[k] = eff or whole or 0
        L[k .. "White"] = max(0, (whole or 0) - (pos or 0) - (neg or 0))
    end
    L.form = currentForm()
    L.health = UnitHealthMax("player") or 0
    L.hpMod = safe(GetUnitMaxHealthModifier, "player") or 1
    local powerType = UnitPowerType("player")
    L.mana = (UnitPowerMax and UnitPowerMax("player", 0)) or (powerType == 0 and UnitManaMax("player")) or 0
    L.usesMana = L.mana > 0
    local _, armor = UnitArmor("player")
    L.armor = armor or 0
    local ab, ap, an = UnitAttackPower("player")
    L.ap = (ab or 0) + (ap or 0) + (an or 0)
    local rb, rp, rn = UnitRangedAttackPower("player")
    L.rap = (rb or 0) + (rp or 0) + (rn or 0)
    -- spell power and crit of every school (2 holy .. 7 arcane): talents and items may
    -- favour one ("Критическая масса": fire). The character window shows the LOWEST of
    -- them, the planner's full mode the best (stats.sheetMode)
    local sp, sc, school = 0, 0, 2
    local spLow, scLow
    L.spBy, L.critBy = {}, {}
    for s = 2, 7 do
        local d, c = GetSpellBonusDamage(s) or 0, GetSpellCritChance(s) or 0
        L.spBy[s], L.critBy[s] = d, c
        if d > sp then sp = d end
        if c > sc then sc, school = c, s end
        if not spLow or d < spLow then spLow = d end
        if not scLow or c < scLow then scLow = c end
    end
    L.spDmg, L.spHeal = sp, GetSpellBonusHealing() or 0
    L.spDmgLow, L.spellCritLow = spLow or 0, scLow or 0
    L.school = school
    L.meleeCrit = GetCritChance() or 0
    L.rangedCrit = GetRangedCritChance() or 0
    L.spellCrit = sc
    -- hit: the character sheet shows the rating alone, talents and auras are not in it;
    -- the client's hit modifier (when it has one) is kept apart for derive
    L.meleeHitR = GetCombatRatingBonus(CR_HIT_MELEE) or 0
    L.rangedHitR = GetCombatRatingBonus(CR_HIT_RANGED) or 0
    L.spellHitR = GetCombatRatingBonus(CR_HIT_SPELL) or 0
    L.hitMod, L.spellHitMod = safe(GetHitModifier) or 0, safe(GetSpellHitModifier) or 0
    L.meleeHit = L.meleeHitR + L.hitMod
    L.rangedHit = L.rangedHitR + L.hitMod
    L.spellHit = L.spellHitR + L.spellHitMod
    L.meleeHaste = GetCombatRatingBonus(CR_HASTE_MELEE) or 0
    L.rangedHaste = GetCombatRatingBonus(CR_HASTE_RANGED) or 0
    L.spellHaste = GetCombatRatingBonus(CR_HASTE_SPELL) or 0
    L.expertise = safe(GetExpertise) or 0
    L.arp = safe(GetArmorPenetration) or 0
    local db, dm = UnitDefense("player")
    L.defense = (db or 0) + (dm or 0)
    L.dodge = GetDodgeChance() or 0
    L.parry = GetParryChance() or 0
    -- what the ratings give before they diminish
    L.dodgeR = GetCombatRatingBonus(CR_DODGE) or 0
    L.parryR = GetCombatRatingBonus(CR_PARRY) or 0
    L.defR = GetCombatRatingBonus(CR_DEFENSE_SKILL) or 0
    L.block = GetBlockChance() or 0
    L.bv = safe(GetShieldBlock) or 0
    L.resil = GetCombatRatingBonus(CR_CRIT_TAKEN_MELEE) or 0
    L.spen = safe(GetSpellPenetration) or 0
    local regenBase, regenCast = safe(GetManaRegen)
    L.regenBase, L.regenCast = (regenBase or 0) * 5, (regenCast or 0) * 5
    -- attack power per point of strength and agility in the current form.
    -- GetAttackPowerForStat answers for a whole stat value and takes a constant off
    -- (a paladin: 2 x strength - 20), so the worth of one point is the slope between two values
    local class = A.class()
    local function apPer(i, fallback)
        local lo, hi = safe(GetAttackPowerForStat, i, 200), safe(GetAttackPowerForStat, i, 1200)
        if lo and hi then return (hi - lo) / 1000 end
        return fallback
    end
    L.apStr = apPer(1, AP_STR[class] or 1)
    L.apAgi = apPer(2, AP_AGI[class] or 0)
    L.rapAgi = (class == "HUNTER" or class == "ROGUE" or class == "WARRIOR") and 1 or 0
    L.agiCrit = D.agiCrit[class] or 0
    L.intCrit = D.intCrit[class] or 0
    L.hasShield = false
    local oh = GetInventoryItemLink("player", 17)
    if oh then
        local id = tonumber(oh:match("item:(%d+)"))
        local _, _, _, _, _, inv = A.items.info(id)
        L.hasShield = inv == 14
    end
    return L
end

---------------------------------------------------------------- what talents do to the numbers
-- Passive talent auras (Data.lua talentFx). weapons: {main = {classID, subID}, off = {...}}
local CR_KEY = {[1] = "def", [2] = "dodge", [3] = "parry", [4] = "block", [5] = "hit", [6] = "hit", [7] = "hit",
    [8] = "crit", [9] = "crit", [10] = "crit", [14] = "resil", [15] = "resil", [16] = "resil", [17] = "haste",
    [18] = "haste", [19] = "haste", [23] = "exp", [24] = "arp"}

local function newTalentTotals()
    return {pct = {}, flat = {}, hit = 0, spellHit = 0, crit = 0, spellCrit = 0, school = {}, schoolHit = {},
        dodge = 0, parry = 0, block = 0, exp = 0, apPct = 0, rapPct = 0, spOf = {}, healOf = {}, apOf = {}, rapOf = {},
        hpPct = 0, manaPct = 0, armorPct = 0, meleeHaste = 0, spellHaste = 0, ap = 0, rap = 0, sp = 0, heal = 0,
        spOfAp = 0, healOfAp = 0, apArmor = {}, armorOf = {}, armorBasePct = 0, bvPct = 0, rangedHaste = 0,
        health = 0, mp5 = 0, mp5Of = {}, regenCast = 0, rating = {}, spen = 0, bestPct = 0, healPct = 0, feralPct = 0}
end
-- percents of one number multiply each other on the server: 20% and 6% are 27.2%, not 26%
local function also(old, v) return ((1 + (old or 0) / 100) * (1 + v / 100) - 1) * 100 end

local function weaponFits(icls, isub, weapons)
    if not icls or icls < 0 then return true end
    local w = icls == 2 and weapons.main or weapons.off
    if icls == 4 then w = weapons.off end
    if not w or w[1] ~= icls then return false end
    if isub and isub > 0 then return band(isub, 2 ^ (w[2] or 0)) ~= 0 end
    return true
end

local function addPct(t, key, misc, v)
    if misc == -1 then for _, k in ipairs(STAT_KEYS) do t[k] = (t[k] or 0) + v end
    elseif STAT_OF[misc] then t[STAT_OF[misc]] = (t[STAT_OF[misc]] or 0) + v end
end

-- form: the form the character is in (stats.live().form); a talent bound to forms
-- counts in them only
local function formFits(mask, form)
    if not mask or mask == 0 then return true end
    return form ~= nil and form <= 32 and band(mask, 2 ^ (form - 1)) ~= 0
end
local function addStatPct(t, misc, v)
    if misc == -1 then for _, k in ipairs(STAT_KEYS) do t[k] = also(t[k], v) end
    elseif STAT_OF[misc] then t[STAT_OF[misc]] = also(t[STAT_OF[misc]], v) end
end

local function applyFx(T, f, weapons, form)
    local a, misc, miscB, v, icls, isub = f[1], f[2], f[3], f[4], f[5], f[6]
    if not weaponFits(icls, isub, weapons) or not formFits(f[7], form) then return end
    if a == 29 then addPct(T.flat, nil, misc, v)
    elseif a == 137 then addStatPct(T.pct, misc, v)
    elseif a == 54 then T.hit = T.hit + v
    -- the server adds spell hit auras to every spell, whatever school they name
    -- (Enlightened Judgements names none)
    elseif a == 55 then T.spellHit = T.spellHit + v; T.schoolHit[#T.schoolHit + 1] = {misc, v}
    -- spell hit for some schools (Balance of Power, Elemental Precision, Suppression): each
    -- names every school its class deals damage with, so it counts as spell hit
    elseif a == 199 then T.spellHit = T.spellHit + v
    elseif a == 52 then T.crit = T.crit + v
    elseif a == 57 then T.spellCrit = T.spellCrit + v
    elseif a == 71 then T.school[#T.school + 1] = {misc, v}
    elseif a == 290 then T.crit = T.crit + v; T.spellCrit = T.spellCrit + v
    elseif a == 49 then T.dodge = T.dodge + v
    elseif a == 47 then T.parry = T.parry + v
    elseif a == 51 then T.block = T.block + v
    elseif a == 240 then T.exp = T.exp + v
    elseif a == 166 then T.apPct = also(T.apPct, v)
    elseif a == 167 then T.rapPct = also(T.rapPct, v)
    elseif a == 174 then addPct(T.spOf, nil, miscB, v)
    -- healing of a stat names the stat in the first misc value (spell power: in the second)
    elseif a == 175 then addPct(T.healOf, nil, misc, v)
    -- spell power and healing of the attack power ("Острота ума", "Покров Света")
    elseif a == 237 then T.spOfAp = T.spOfAp + v
    elseif a == 238 then T.healOfAp = T.healOfAp + v
    elseif a == 268 then addPct(T.apOf, nil, misc, v)
    elseif a == 212 then addPct(T.rapOf, nil, misc, v)
    elseif a == 133 then T.hpPct = also(T.hpPct, v)
    elseif a == 132 then if misc == 0 then T.manaPct = also(T.manaPct, v) end
    -- armor: 142 is a percent of the items' armor ("Крепость"), 101 of the whole armor
    elseif a == 142 then if band(misc, 1) ~= 0 then T.armorBasePct = also(T.armorBasePct, v) end
    elseif a == 101 then if band(misc, 1) ~= 0 then T.armorPct = also(T.armorPct, v) end
    -- armor of a stat ("Чародейская стойкость": 150% of the intellect)
    elseif a == 182 then if band(misc, 1) ~= 0 then addPct(T.armorOf, nil, miscB, v) end
    -- attack power of the armor: 1 for every v points ("Во всеоружии", "Клинковая броня")
    elseif a == 285 then if v > 0 then T.apArmor[#T.apArmor + 1] = v end
    elseif a == 150 then T.bvPct = also(T.bvPct, v)
    elseif a == 138 then T.meleeHaste = also(T.meleeHaste, v)
    elseif a == 140 then T.rangedHaste = also(T.rangedHaste, v)
    elseif a == 192 then T.meleeHaste = also(T.meleeHaste, v); T.rangedHaste = also(T.rangedHaste, v)
    elseif a == 216 or a == 65 then T.spellHaste = also(T.spellHaste, v)
    elseif a == 193 then
        T.meleeHaste = also(T.meleeHaste, v); T.rangedHaste = also(T.rangedHaste, v); T.spellHaste = also(T.spellHaste, v)
    elseif a == 99 then T.ap = T.ap + v
    elseif a == 124 then T.rap = T.rap + v
    elseif a == 13 then if band(misc, 126) ~= 0 then T.sp = T.sp + v end
    elseif a == 135 then T.heal = T.heal + v
    elseif a == 34 then T.health = T.health + v
    elseif a == 85 then if misc == 0 then T.mp5 = T.mp5 + v end
    elseif a == 219 then addPct(T.mp5Of, nil, misc, v)
    elseif a == 134 then T.regenCast = T.regenCast + v
    elseif a == 123 then T.spen = T.spen - v
    elseif a == 189 then
        local done = {}
        for cr, key in pairs(CR_KEY) do
            if band(misc, 2 ^ cr) ~= 0 and not done[key] then done[key] = true; T.rating[key] = (T.rating[key] or 0) + v end
        end
    end
end

-- totals of a talent snapshot; cached per snapshot table and weapons
-- Racial passives the server scripts (their aura is a dummy, the description tells the
-- size): best = percent of the attack power or the spell power, whichever is higher
-- ("Вулканический гнев", "Пытливый ум"); heal = percent of the healing ("Техно-лекарь").
-- The ones that cycle or act in combat only are left out.
local RACIAL_SCRIPTED = {[374908] = {best = 3}, [374875] = {best = 1}, [374881] = {heal = 3}}
stats.RACIAL_SCRIPTED = RACIAL_SCRIPTED
-- a racial that is also in the buffs list (a stock Draenei's aura) is counted there
local buffSpell
local function isBuff(spell)
    if not buffSpell then
        buffSpell = {}
        for _, b in ipairs((A.buffs and A.buffs.LIST) or {}) do
            for _, id in ipairs(b.ids or {}) do buffSpell[id] = true end
        end
    end
    return buffSpell[spell]
end
-- The race's passives (Racials.lua: on Sirus the active one of the zodiac sign) count
-- like talents that are always there, on both sides of a plan: they do not change by
-- themselves, but a percent of theirs is worth more with more gear, and one bound to a
-- weapon follows the plan's weapon. True when the racial changes the numbers.
function stats.racialCounts(e)
    return e and not isBuff(e.spell) and (e.fx ~= nil or RACIAL_SCRIPTED[e.spell] ~= nil) or false
end
-- pick: the allied race's gift a set is counted with; live: the character as it is
local function addRacials(T, weapons, form, pick, live)
    local list = A.racials and A.racials.effective and A.racials.effective(pick, live)
    if not list then return end
    for _, e in ipairs(list) do
        if stats.racialCounts(e) then
            for _, f in ipairs(e.fx or {}) do applyFx(T, f, weapons, form) end
            local s = RACIAL_SCRIPTED[e.spell]
            if s then T.bestPct = T.bestPct + (s.best or 0); T.healPct = T.healPct + (s.heal or 0) end
        end
    end
end

function stats.talentTotals(snap, weapons, form, pick, live)
    local T = newTalentTotals()
    addRacials(T, weapons or {}, form, pick, live)
    for _, f in ipairs(FORM_FX[form or 0] or {}) do applyFx(T, f, weapons or {}, form) end
    local tree = snap and A.talents.tree()
    if not tree then return T end
    local fxAll = D.talentFx
    for tab, tt in ipairs(tree) do
        local ranks = snap.ranks[tab] or {}
        for _, tl in ipairs(tt.list) do
            local r = ranks[tl.index] or 0
            if r > 0 then
                local spell = A.talents.spell(tab, tl.index, r)
                local fx = spell and fxAll[spell]
                if fx then for _, f in ipairs(fx) do applyFx(T, f, weapons, form) end end
                local own = spell and TALENT_FORM[spell] and TALENT_FORM[spell][form or 0]
                if own then applyFx(T, own, weapons, form) end
                if spell and PREDATOR[spell] and form ~= 31 then T.feralPct = PREDATOR[spell] end
            end
        end
    end
    return T
end

-- the talents of a snapshot that give hit: {{name, icon, rank, melee = %, spell = %}, ...}
function stats.hitTalents(snap, weapons, form)
    local out = {}
    local tree = snap and A.talents.tree()
    if not tree then return out end
    local fxAll = D.talentFx
    for tab, tt in ipairs(tree) do
        local ranks = snap.ranks and snap.ranks[tab] or {}
        for _, tl in ipairs(tt.list) do
            local r = ranks[tl.index] or 0
            if r > 0 then
                local spell = A.talents.spell(tab, tl.index, r)
                local fx = spell and fxAll[spell]
                if fx then
                    local melee, spellHit = 0, 0
                    for _, f in ipairs(fx) do
                        if weaponFits(f[5], f[6], weapons) and formFits(f[7], form) then
                            if f[1] == 54 then melee = melee + f[4]
                            elseif f[1] == 55 or f[1] == 199 then spellHit = spellHit + f[4] end
                        end
                    end
                    if melee ~= 0 or spellHit ~= 0 then
                        out[#out + 1] = {name = tl.name, icon = tl.icon, rank = r, max = tl.max, melee = melee, spell = spellHit}
                    end
                end
            end
        end
    end
    return out
end

local function weaponsOf(res)
    local w = {}
    local m, o = res.slots[16], res.slots[17]
    if m then w.main = {m.classID, m.subID} end
    if o then w.off = {o.classID, o.subID} end
    return w
end

local function schoolSum(list, school)
    local bitv = 2 ^ ((school or 2) - 1)
    local n = 0
    for _, x in ipairs(list) do if band(x[1], bitv) ~= 0 then n = n + x[2] end end
    return n
end

---------------------------------------------------------------- a plan in the character's numbers
-- res: gear.compute() of the plan, base: of the gear worn now, L: stats.live(),
-- B: buffs.state() or nil, talents: {plan = snapshot, live = snapshot}
local NO_BUFFS = {str = 0, agi = 0, sta = 0, int = 0, spi = 0, ap = 0, sp = 0, mp5 = 0, health = 0, armor = 0,
    pct_all = 0, pct_ap = 0, crit_phys = 0, crit_spell = 0, crit_all = 0, hit_all = 0, hit_spell = 0, replen = 0,
    mhaste = 1, shaste = 1, rhaste = 1, haste_r = 0, crit_r = 0, hit_r = 0, exp_r = 0, arp_r = 0, resil_r = 0,
    crit_r_spi = 0, t_crit_all = 0, t_crit_spell = 0}

-- Two ways to count a plan. "Sheet" (the default, option "sheet"): every number is what
-- the game's character window would show for the plan. That window leaves out what the
-- server adds at the moment of a hit or a cast: hit from talents and auras, haste from
-- talents, auras and buffs (it shows the rating's alone), the debuffs on the target; and
-- of the schools' spell crit and damage it shows the lowest. "Real": with all of that,
-- spell crit and damage of the plan's best school. Talents the window does show (crit,
-- stats, attack and spell power, expertise, dodge...) count in both. The character's own
-- auras (Buffs.lua, "Свои ауры": a talent's aura that may not be up - a proc, a form, a
-- cast) are added by the full way only: the window has them just while they are on.
function stats.sheetMode() return A.opt("sheet") and true or false end
-- the rows whose value depends on the mode (derive keeps the other mode's in d._alt)
local MODE_KEYS = {"meleeHaste", "rangedHaste", "spellHaste", "meleeCrit", "rangedCrit", "spellCrit", "spDmg", "sp"}
stats.MODE_KEYS = MODE_KEYS
-- a derive result as the given mode shows it (sheet: true / false); the same table when
-- it was counted in that mode, else a copy with the other mode's values
function stats.view(d, sheet)
    if type(d) ~= "table" then return d end
    sheet = sheet and true or false
    if (d._sheet and true or false) == sheet or type(d._alt) ~= "table" then return d end
    local out = {}
    for k, v in pairs(d) do out[k] = v end
    for k, v in pairs(d._alt) do out[k] = v end
    out._alt = {}
    for k in pairs(d._alt) do out._alt[k] = d[k] end
    out._sheet = sheet
    out._school, out._spSchool = d._schoolAlt, d._spSchoolAlt
    out._schoolAlt, out._spSchoolAlt = d._school, d._spSchool
    return out
end

-- one way of counting (sheet: true / false); stats.derive below counts both
local function derive1(res, base, L, B, tal, sheet)
    local d = {}
    -- the character's own auras follow the plan's talents (Buffs.lua, box "Свои ауры")
    if B and A.buffs and A.buffs.withOwn then B = A.buffs.withOwn(B, tal, not sheet) end
    local now, sel = (B and B.now) or NO_BUFFS, (B and B.sel) or NO_BUFFS
    -- the racial choice of the set against what is on the character
    local racial = B and B.racial
    local TL = stats.talentTotals(tal and tal.live, weaponsOf(base), L.form, racial, true)
    local TP = stats.talentTotals(tal and tal.plan or (tal and tal.live), weaponsOf(res), L.form, racial, false)
    -- rating from buffs (food) and talents counts like rating from the gear
    local rbuff = {haste = "haste_r", crit = "crit_r", hit = "hit_r", exp = "exp_r", arp = "arp_r", resil = "resil_r"}
    -- spi: the spirit a buff's crit rating is counted from ("Раскаленный доспех": 35% of it)
    local function rating(k, from, B2, T2, spi)
        local v = (from.stats[k] or 0) + ((B2 and rbuff[k] and B2[rbuff[k]]) or 0) + (T2.rating[k] or 0)
        if k == "crit" and B2 and (B2.crit_r_spi or 0) ~= 0 then v = v + B2.crit_r_spi * (spi or 0) / 100 end
        return v
    end
    local spiNow, spiSel = L.spi or 0, L.spi or 0     -- spiSel: the plan's, known after the primary stats
    local function dg(k) return rating(k, res, sel, TP, spiSel) - rating(k, base, now, TL, spiNow) end
    local function db(k) return (sel[k] or 0) - (now[k] or 0) end
    -- primary stats. The server counts (race base + gear + flat buffs) x percents (talents,
    -- Kings), and the live value is that for the gear worn now. So the plan is the live
    -- value under the plan's percents plus the change of the flat part times those percents:
    -- a point of an item is worth a point (times the percents), whatever else is on the
    -- character (a trinket's proc, a buff this addon does not know).
    local eff, mult = {}, {}
    for _, k in ipairs(STAT_KEYS) do
        local mNow = (1 + now.pct_all / 100) * (1 + (TL.pct[k] or 0) / 100)
        local mSel = (1 + sel.pct_all / 100) * (1 + (TP.pct[k] or 0) / 100)
        mult[k] = mSel / mNow
        local flatNow = (base.stats[k] or 0) + now[k] + (TL.flat[k] or 0)
        local flatSel = (res.stats[k] or 0) + sel[k] + (TP.flat[k] or 0)
        eff[k] = max(0, L[k] * mSel / mNow + (flatSel - flatNow) * mSel)
        d[k] = eff[k]
    end
    spiSel = eff.spi
    local function de(k) return eff[k] - L[k] end
    local function ofStat(Tp, Tl, key)
        local n = 0
        for _, k in ipairs(STAT_KEYS) do
            n = n + ((Tp[key][k] or 0) * eff[k] - (Tl[key][k] or 0) * L[k]) / 100
        end
        return n
    end
    local per = stats.per
    -- health and mana: (base + stamina's + flat) x percents (talents, a racial: the orcs'
    -- "Стойкость варвара"). The live value holds the percents of now, so what the plan adds
    -- gets them too, and the whole moves by the ratio of the plan's percents to them.
    local hpNow = 1 + TL.hpPct / 100
    local hpK = (1 + TP.hpPct / 100) / hpNow
    d.health = (L.health + (de("sta") * 10 * L.hpMod + dg("health") + db("health") + TP.health - TL.health) * hpNow) * hpK
    local manaNow = 1 + TL.manaPct / 100
    local manaK = (1 + TP.manaPct / 100) / manaNow
    d.mana = L.usesMana and ((L.mana + (de("int") * 15 + dg("mana")) * manaNow) * manaK) or 0
    -- armor: (the items' armor x the talents' percent of it + 2 per agility + flat buffs +
    -- a stat's share) x the percent of the whole
    local baseNow, baseSel = 1 + TL.armorBasePct / 100, 1 + TP.armorBasePct / 100
    d.armor = max(0, (L.armor / (1 + TL.armorPct / 100) + (res.stats.armor or 0) * baseSel
        - (base.stats.armor or 0) * baseNow + de("agi") * 2 + db("armor") + ofStat(TP, TL, "armorOf"))
        * (1 + TP.armorPct / 100))
    -- attack power of the armor: each such talent gives whole points
    local function ofArmor(T2, armor)
        local n = 0
        for _, v in ipairs(T2.apArmor) do n = n + floor(armor / v) end
        return n
    end
    -- attack power: the percent buffs and talents act on the whole sum
    -- a racial's percent of "the attack power or the spell power, whichever is higher"
    local apLeads = max(L.ap, L.rap) >= L.spDmg
    local bestNow, bestSel = 1 + (apLeads and TL.bestPct or 0) / 100, 1 + (apLeads and TP.bestPct or 0) / 100
    local apNow = (1 + now.pct_ap / 100) * (1 + TL.apPct / 100) * bestNow
    local apSel = (1 + sel.pct_ap / 100) * (1 + TP.apPct / 100) * bestSel
    -- the weapon's part of a druid's attack power in a form: the client may name it among the
    -- item's stats (fap), else it is counted from the damage per second as the server does
    local function feral(set, T2)
        local w = FERAL_AP[L.form or 0] and A.class() == "DRUID" and set.slots[16]
        if not (w and w.classID == 2) then return 0 end
        local v = (set.stats.fap or 0) > 0 and set.stats.fap or max(0, floor((w.dps or 0) * 14) - 767)
        return v * (1 + T2.feralPct / 100)
    end
    d.ap = (L.ap / apNow - now.ap + sel.ap + dg("ap") + feral(res, TP) - feral(base, TL) + de("str") * L.apStr + de("agi") * L.apAgi
        + TP.ap - TL.ap + ofStat(TP, TL, "apOf") + ofArmor(TP, d.armor) - ofArmor(TL, L.armor)) * apSel
    local rapNow = (1 + now.pct_ap / 100) * (1 + TL.rapPct / 100) * bestNow
    local rapSel = (1 + sel.pct_ap / 100) * (1 + TP.rapPct / 100) * bestSel
    d.rap = (L.rap / rapNow - now.ap + sel.ap + dg("rap") + dg("ap") + de("agi") * L.rapAgi
        + TP.rap - TL.rap + ofStat(TP, TL, "rapOf")) * rapSel
    -- a row the two ways count differently
    local function both(key, sheetV, realV) d[key] = sheet and sheetV or realV end
    -- spell power: the same change for every school; the window shows the lowest school,
    -- the full mode the best. _spBy: the plan's damage bonus by school (for the tooltip)
    -- the racials' percents (the same on both sides) make every point the plan adds worth more
    local spK = 1 + (apLeads and 0 or TP.bestPct) / 100
    local dSp = (dg("sp") + db("sp") + TP.sp - TL.sp + ofStat(TP, TL, "spOf") + (TP.spOfAp * d.ap - TL.spOfAp * L.ap) / 100) * spK
    local spBest, spLow, spSchool = L.spDmg + dSp, (L.spDmgLow or L.spDmg) + dSp, nil
    if L.spBy then
        d._spBy = {}
        for s = 2, 7 do
            d._spBy[s] = (L.spBy[s] or 0) + dSp
            if (L.spBy[s] or 0) == L.spDmg and not spSchool then spSchool = s end
        end
    end
    -- (a passive's damage aura, T.sp, does not heal: spell power comes as two auras, 13 and 135)
    d.spHeal = L.spHeal + (dg("sp") + db("sp") + TP.heal - TL.heal + ofStat(TP, TL, "healOf")
        + (TP.healOfAp * d.ap - TL.healOfAp * L.ap) / 100) * spK * (1 + TP.healPct / 100)
    both("spDmg", spLow, spBest)
    both("sp", max(spLow, d.spHeal), max(spBest, d.spHeal))
    -- the school whose damage the row shows, when the schools differ and damage leads
    local spDiffer = spBest - spLow > .5
    d._spDiffer = spDiffer
    d._spSchool = (not sheet and spDiffer and spBest >= d.spHeal) and spSchool or nil
    -- crit. The debuffs on the target (crit_all and a part of crit_spell) are not in the
    -- window's numbers: the server adds them when the spell lands
    local tgtAll, tgtSpell = sel.t_crit_all or 0, sel.t_crit_spell or 0
    local physCrit = de("agi") * L.agiCrit + db("crit_phys") + sel.crit_all + TP.crit - TL.crit
    local mc = L.meleeCrit + dg("crit") / per(CR_CRIT_MELEE) + physCrit
    local rc = L.rangedCrit + dg("crit") / per(CR_CRIT_RANGED) + physCrit
    both("meleeCrit", mc - tgtAll, mc)
    both("rangedCrit", rc - tgtAll, rc)
    -- spell crit by school: the talents that name schools ("Критическая масса", "Пироман")
    local dCrit = dg("crit") / per(CR_CRIT_SPELL) + de("int") * L.intCrit + db("crit_spell") + sel.crit_all
        + TP.spellCrit - TL.spellCrit
    local critBy, best, bestS, low = {}, nil, nil, nil
    for s = 2, 7 do
        local v = ((L.critBy and L.critBy[s]) or L.spellCrit) + dCrit + schoolSum(TP.school, s) - schoolSum(TL.school, s)
        critBy[s] = v
        if not best or v > best + 1e-6 then best, bestS = v, s end
        if not low or v < low then low = v end
    end
    -- _critBy: as the mode counts it (the window: without the target's debuffs)
    d._critBy, d._critTarget = {}, tgtAll + tgtSpell
    for s = 2, 7 do d._critBy[s] = critBy[s] - (sheet and (tgtAll + tgtSpell) or 0) end
    both("spellCrit", low - tgtAll - tgtSpell, best)
    -- the school of the row's value, when the schools differ (the full mode: the best one)
    local critDiffer = best - low > .005
    d._school = (not sheet and critDiffer) and bestS or nil
    d._critDiffer = critDiffer
    -- hit: the live value is the rating alone, so the plan's talents and buffs (with the
    -- buffs off: the ones on the character) come on top of it; nothing is taken off for
    -- the character's own talents. What the client's modifier holds beyond them stays.
    local otherHit = max(0, (L.hitMod or 0) - TL.hit - now.hit_all)
    local otherSpellHit = max(0, (L.spellHitMod or 0) - TL.spellHit - now.hit_all - now.hit_spell)
    -- three steps of each: the rating alone (as the character sheet), with the talents (and
    -- what else the client counts), with the buffs too (the total, the one with the cap)
    d.meleeHitGear = max(0, (L.meleeHitR or 0) + dg("hit") / per(CR_HIT_MELEE))
    d.rangedHitGear = max(0, (L.rangedHitR or 0) + dg("hit") / per(CR_HIT_RANGED))
    d.spellHitGear = max(0, (L.spellHitR or 0) + dg("hit") / per(CR_HIT_SPELL))
    d.meleeHitTal = d.meleeHitGear + TP.hit + otherHit
    d.rangedHitTal = d.rangedHitGear + TP.hit + otherHit
    d.spellHitTal = d.spellHitGear + TP.spellHit + otherSpellHit
    d.meleeHit = max(0, d.meleeHitTal + sel.hit_all)
    d.rangedHit = max(0, d.rangedHitTal + sel.hit_all)
    d.spellHit = max(0, d.spellHitTal + sel.hit_all + sel.hit_spell)
    -- where the hit comes from, for the rows' tooltip (stats.hitSources)
    d._hit = {talents = stats.hitTalents(tal and tal.plan or (tal and tal.live), weaponsOf(res), L.form),
        buffs = sel.list, other = otherHit, otherSpell = otherSpellHit,
        rating = rating("hit", res, sel, TP), food = sel.hit_r or 0}
    -- haste: rating, then talents and (when chosen) buffs multiply on top
    local function haste(rating, mul) return ((1 + rating / 100) * mul - 1) * 100 end
    local useBuffs = B and B.enabled
    -- with the buffs off the haste is the rating's (the character sheet's): only the own
    -- auras multiply it
    -- The full way counts the haste auras of the chosen set - and with the buffs off that
    -- set is what is on the character, so the same buffs give the same haste whether they
    -- are ticked by hand or just on (the live haste is the rating's alone: nothing is
    -- counted twice). The window's way shows the rating's haste alone either way.
    local hb = B and (((useBuffs or not sheet) and sel) or B.ownOnly) or nil
    local mt, st2, rt = 1 + TP.meleeHaste / 100, 1 + TP.spellHaste / 100, 1 + TP.rangedHaste / 100
    -- the window shows the rating's haste alone; _haste: the parts, for the rows' tooltip
    d._haste = {}
    local function hasteRow(key, liveR, cr, talMul, buffMul)
        local r = liveR + dg("haste") / per(cr)
        local real = haste(r, talMul * buffMul)
        both(key, r, real)
        d._haste[key] = {rating = r, talents = (talMul - 1) * 100, buffs = (buffMul - 1) * 100, real = real}
    end
    hasteRow("meleeHaste", L.meleeHaste, CR_HASTE_MELEE, mt, hb and hb.mhaste or 1)
    hasteRow("rangedHaste", L.rangedHaste, CR_HASTE_RANGED, rt, hb and hb.rhaste or 1)
    hasteRow("spellHaste", L.spellHaste, CR_HASTE_SPELL, st2, hb and hb.shaste or 1)
    d.expertise = L.expertise + dg("exp") / per(CR_EXPERTISE) + TP.exp - TL.exp
    d.arp = L.arp + dg("arp") / per(CR_ARMOR_PENETRATION)
    local ddef = dg("def") / per(CR_DEFENSE_SKILL)
    d.defense = L.defense + ddef
    -- dodge and parry: the part from ratings, defense rating and the agility above the base
    -- diminishes; the base agility's dodge and the talents' percents come whole
    local class = A.class()
    local function dim(x, cap)
        local k = DR_K[class]
        if x <= 0 then return 0 end
        if not (k and cap) then return x end
        return x * cap / (x + cap * k)
    end
    local dodgeAgi = (L.agiCrit or 0) * (CRIT_TO_DODGE[class] or 0)
    local defNow, defSel = floor((L.defR or 0) + 1e-6) * .04, floor(max(0, (L.defR or 0) + ddef) + 1e-6) * .04
    local whiteNow = L.agiWhite or 0
    local whiteSel = whiteNow * mult.agi
    local xNow = (L.dodgeR or 0) + defNow + max(0, L.agi - whiteNow) * dodgeAgi
    local xSel = max(0, (L.dodgeR or 0) + dg("dodge") / per(CR_DODGE)) + defSel + max(0, eff.agi - whiteSel) * dodgeAgi
    d.dodge = max(0, L.dodge - dim(xNow, DODGE_CAP[class]) + dim(xSel, DODGE_CAP[class])
        + (whiteSel - whiteNow) * dodgeAgi + TP.dodge - TL.dodge)
    -- a death knight's strength gives parry rating: a quarter of it ("Мощное отражение")
    local parryStr = class == "DEATHKNIGHT" and de("str") * .25 or 0
    local pNow = (L.parryR or 0) + defNow
    local pSel = max(0, (L.parryR or 0) + (dg("parry") + parryStr) / per(CR_PARRY)) + defSel
    d.parry = L.parry > 0 and max(0, L.parry - dim(pNow, PARRY_CAP[class]) + dim(pSel, PARRY_CAP[class])
        + TP.parry - TL.parry) or 0
    -- Block is the PLAN's shield: with none in its off hand nothing is blocked, whatever is
    -- on the character now; with one, the character's numbers move by what the plan changes.
    -- A shield put on in the plan while none is worn and the client gives no block without
    -- one: the base by the game's own formula (5% and .04% per point of defense above the
    -- level's; half the strength less 10) - an estimate, marked so (_blockGuess).
    local off = res.slots[17]
    local planShield = off and off.inv == 14 and (class == "WARRIOR" or class == "PALADIN" or class == "SHAMAN")
    if not planShield then
        d.block, d.bv = 0, 0
    else
        if L.block > 0 then
            d.block = max(0, L.block + dg("block") / per(CR_BLOCK) + ddef * .04 + TP.block - TL.block)
        else
            d.block = max(0, 5 + (d.defense - (UnitLevel("player") or 80) * 5) * .04
                + rating("block", res, sel, TP) / per(CR_BLOCK) + TP.block)
            d._blockGuess = true
        end
        if L.bv > 0 then
            d.bv = max(0, (L.bv / (1 + TL.bvPct / 100) + dg("bv") + de("str") / 2) * (1 + TP.bvPct / 100))
        else
            d.bv = max(0, (max(0, eff.str / 2 - 10) + rating("bv", res, sel, TP)) * (1 + TP.bvPct / 100))
            d._blockGuess = true
        end
        if not L.hasShield then d._blockGuess = true end
    end
    -- an attacker's miss: 5% and the defense's part, diminished like dodge and parry
    d.missed = 5 + dim(defSel, MISS_CAP)
    -- avoidance: the attacks that never land - missed, dodged, parried; with the block it is
    -- the cover of the attack table (102.4% against a raid boss leaves him no plain hit)
    d.avoid = d.missed + d.dodge + d.parry
    d.avoidBlock = d.block > 0 and (d.avoid + d.block) or 0
    d.resil = L.resil + dg("resil") / per(CR_CRIT_TAKEN_MELEE)
    d.spen = L.spen + dg("spen") + TP.spen - TL.spen
    d.mp5 = (res.stats.mp5 or 0)
    -- The client's two numbers (GetManaRegen) both hold what items, buffs and talents give per
    -- 5 seconds, M; the spirit's part S is whole in the first and only its share in the second:
    -- base = M + S, casting = M + S x share. S alone grows with the spirit and the square root of
    -- the intellect, M goes by its own change. Replenishment is mana given from time to time:
    -- the client's numbers never have it, so it is counted when it is chosen, not by difference.
    if L.usesMana and L.spi > 0 and L.int > 0 then
        local k = (eff.spi / L.spi) * sqrt(max(1, eff.int) / L.int)
        local share = max(0, min(1, TL.regenCast / 100))
        if A.class() == "MAGE" then
            -- "Магический доспех" lets the regeneration go on too: told by what is left once the
            -- known part of M is off
            local m = (base.stats.mp5 or 0) + (now.mp5 or 0)
            if L.regenBase > m then share = max(share, min(1, (L.regenCast - m) / (L.regenBase - m))) end
        end
        local spirit
        if share < .99 then spirit = (L.regenBase - L.regenCast) / (1 - share)
        else spirit = L.regenBase - (base.stats.mp5 or 0) - (now.mp5 or 0) - TL.mp5 end
        spirit = max(0, min(L.regenBase, spirit))
        local shareNew = max(0, min(1, share + (TP.regenCast - TL.regenCast) / 100))
        local flat = dg("mp5") + db("mp5") + TP.mp5 - TL.mp5 + ofStat(TP, TL, "mp5Of")
            + ((B and B.enabled) and sel.replen * d.mana / 100 or 0)
        d.regenOoc = L.regenBase + spirit * (k - 1) + flat
        d.regenCast = L.regenCast + spirit * (shareNew * k - share) + flat
    else
        d.regenOoc, d.regenCast = 0, 0
    end
    -- the rating behind each percent
    for _, k in ipairs({"crit", "hit", "haste", "exp", "arp", "def", "dodge", "parry", "block", "resil", "spen", "fap"}) do
        d["r_" .. k] = rating(k, res, sel, TP, spiSel)
    end
    d.ilvl, d.ilvlAll = res.ilvl or 0, res.ilvlAll
    d._sheet = sheet
    return d
end

-- mode: "sheet" / "real" to force one, nil: the option. The result is counted in that way
-- and carries the other way's numbers where they differ (_alt, for stats.view: a pinned or
-- saved result stays true when the way is switched) and what the window hides (_hidden).
function stats.derive(res, base, L, B, tal, mode)
    local sheet = mode == "sheet" or (mode == nil and stats.sheetMode())
    local d = derive1(res, base, L, B, tal, sheet)
    local o = derive1(res, base, L, B, tal, not sheet)
    local alt = {}
    for k, v in pairs(o) do
        if type(v) == "number" and type(d[k]) == "number" and abs(v - d[k]) > 1e-9 then alt[k] = v end
    end
    d._alt, d._schoolAlt, d._spSchoolAlt = alt, o._school, o._spSchool
    local w, f = sheet and d or o, sheet and o or d      -- the window's way and the full one
    -- the parts of the haste are the full way's (the rows' tooltip tells them in both)
    d._haste = f._haste
    -- what the character window does not show of this plan (the note under the rows)
    d._hidden = {
        hit = max(f.meleeHit - w.meleeHitGear, f.spellHit - w.spellHitGear, f.rangedHit - w.rangedHitGear),
        haste = max(f.meleeHaste - w.meleeHaste, f.spellHaste - w.spellHaste, f.rangedHaste - w.rangedHaste),
        crit = max(f.spellCrit - w.spellCrit, f.meleeCrit - w.meleeCrit),
        ap = f.ap - w.ap,
    }
    return d
end

-- What a change of the rating alone does to a row's value (percent or points); nil for a
-- row whose value does not follow its rating in a straight line (haste is multiplied by
-- talents and buffs, dodge and parry diminish).
local ROW_CR = {meleeCrit = "CR_CRIT_MELEE", rangedCrit = "CR_CRIT_RANGED", spellCrit = "CR_CRIT_SPELL",
    meleeHitGear = "CR_HIT_MELEE", rangedHitGear = "CR_HIT_RANGED", spellHitGear = "CR_HIT_SPELL",
    expertise = "CR_EXPERTISE", arp = "CR_ARMOR_PENETRATION", defense = "CR_DEFENSE_SKILL", block = "CR_BLOCK",
    resil = "CR_CRIT_TAKEN_MELEE"}
function stats.ofRating(key, dr)
    local cr = ROW_CR[key] and rawget(_G, ROW_CR[key])
    if not cr then return nil end
    return dr / stats.per(cr)
end

---------------------------------------------------------------- what is shown
-- {key, label, digits, pct = percent, rating = the rating key shown beside it,
--  cap = cap value, cr = rating constant for "rating to the cap", mana = only with a mana bar,
--  real = a row the character window does not have: shown in the full mode only (stats.sheetMode)}
function stats.rowShown(row) return not (row.real and stats.sheetMode()) end
stats.GROUPS = {
    {key = "info", name = "Набор", rows = {
        {"ilvl", "Уровень предметов", 1}}},
    {key = "base", name = "Основные", rows = {
        {"health", "Здоровье", 0}, {"mana", "Мана", 0, mana = true}, {"armor", "Броня", 0},
        {"str", "Сила", 0}, {"agi", "Ловкость", 0}, {"sta", "Выносливость", 0}, {"int", "Интеллект", 0},
        {"spi", "Дух", 0}}},
    {key = "spell", name = "Заклинания", rows = {
        {"sp", "Сила заклинаний", 0}, {"spellCrit", "Крит", 2, pct = true, rating = "r_crit"},
        -- hit in three steps: the rating, + talents, + buffs (the total: the cap is counted on it)
        {"spellHitGear", "Меткость", 2, pct = true, rating = "r_hit", hit = "spell"},
        {"spellHitTal", "Меткость + таланты", 2, pct = true, hit = "spell", real = true},
        {"spellHit", "Метк. + таланты + баффы", 2, pct = true, cap = 17, cr = "CR_HIT_SPELL", hit = "spell", real = true},
        {"spellHaste", "Скорость", 2, pct = true, rating = "r_haste"},
        {"mp5", "Мана за 5 с (предметы)", 0, mana = true}, {"regenCast", "Восполнение в бою за 5 с", 0, mana = true},
        {"regenOoc", "Восполнение вне каста за 5 с", 0, mana = true}, {"spen", "Проникающая способность", 0, rating = "r_spen"}}},
    {key = "melee", name = "Ближний бой", rows = {
        {"ap", "Сила атаки", 0}, {"meleeCrit", "Крит", 2, pct = true, rating = "r_crit"},
        {"meleeHitGear", "Меткость", 2, pct = true, rating = "r_hit", hit = "melee"},
        {"meleeHitTal", "Меткость + таланты", 2, pct = true, hit = "melee", real = true},
        {"meleeHit", "Метк. + таланты + баффы", 2, pct = true, cap = 8, cr = "CR_HIT_MELEE", hit = "melee", real = true},
        {"meleeHaste", "Скорость", 2, pct = true, rating = "r_haste"},
        {"expertise", "Мастерство", 1, rating = "r_exp", cap = 26, cr = "CR_EXPERTISE"},
        {"arp", "Пробивание брони", 2, pct = true, rating = "r_arp", cap = 100, cr = "CR_ARMOR_PENETRATION"}}},
    {key = "ranged", name = "Дальний бой", rows = {
        {"rap", "Сила атаки", 0}, {"rangedCrit", "Крит", 2, pct = true, rating = "r_crit"},
        {"rangedHitGear", "Меткость", 2, pct = true, rating = "r_hit", hit = "ranged"},
        {"rangedHitTal", "Меткость + таланты", 2, pct = true, hit = "ranged", real = true},
        {"rangedHit", "Метк. + таланты + баффы", 2, pct = true, cap = 8, cr = "CR_HIT_RANGED", hit = "ranged", real = true},
        {"rangedHaste", "Скорость", 2, pct = true, rating = "r_haste"}}},
    {key = "defense", name = "Защита", rows = {
        {"defense", "Защита", 0, rating = "r_def", cap = 540}, {"dodge", "Уклонение", 2, pct = true, rating = "r_dodge"},
        {"parry", "Парирование", 2, pct = true, rating = "r_parry"}, {"block", "Блок", 2, pct = true, rating = "r_block"},
        {"bv", "Показатель блока", 0},
        -- avoid: the sum of the misses, dodges and parries (and blocks): the rows' tooltip tells the parts
        {"avoid", "Избегание", 2, pct = true, avoid = true},
        {"avoidBlock", "Избегание + блок", 2, pct = true, cap = 102.4, avoid = true},
        {"resil", "Устойчивость", 2, pct = true, rating = "r_resil"}}},
}

-- the role's groups come first; every group is shown (rows can be hidden with the eye)
local ROLE = {
    WARRIOR = {"melee", "melee", "defense"}, PALADIN = {"spell", "defense", "melee"}, HUNTER = {"ranged", "ranged", "ranged"},
    ROGUE = {"melee", "melee", "melee"}, PRIEST = {"spell", "spell", "spell"}, DEATHKNIGHT = {"melee", "melee", "melee"},
    SHAMAN = {"spell", "melee", "spell"}, MAGE = {"spell", "spell", "spell"}, WARLOCK = {"spell", "spell", "spell"},
    DRUID = {"spell", "melee", "spell"},
}
function stats.mainTree()
    local best, bestPts = 1, -1
    for tab = 1, (GetNumTalentTabs and GetNumTalentTabs() or 3) do
        local _, _, pts = GetTalentTabInfo(tab)
        if (pts or 0) > bestPts then best, bestPts = tab, pts or 0 end
    end
    return best
end
function stats.role()
    local r = ROLE[A.class()]
    return r and r[stats.mainTree()] or "melee"
end
function stats.orderedGroups()
    local role = stats.role()
    local out = {}
    local first = {info = 1, base = 2}
    first[role] = 3
    for i, g in ipairs(stats.GROUPS) do out[i] = g end
    table.sort(out, function(a, b)
        local fa, fb = first[a.key] or 9, first[b.key] or 9
        if fa ~= fb then return fa < fb end
        return a.key < b.key
    end)
    return out
end

---------------------------------------------------------------- reading enchant and bonus texts
-- Fallback for texts that are not among the client's enchants (some custom bonuses):
-- "+6 к силе и +4 к рейтингу критического удара" -> {str = 6, crit = 4}
local WORDS = {
    {"всем характеристикам", "all"}, {"все характеристики", "all"}, {"всех характеристик", "all"},
    {"сопротивлени", "skip"}, {"проникающ", "spen"}, {"атаки в облике", "fap"},
    {"атаки дальн", "rap"}, {"силе атаки", "ap"}, {"силы атаки", "ap"}, {"сила атаки", "ap"}, {"силу атаки", "ap"},
    {"заклинани", "sp"}, {"исцелени", "sp"}, {"критическ", "crit"}, {"меткост", "hit"}, {"скорост", "haste"},
    {"мастерств", "exp"}, {"пробивани", "arp"}, {"устойчивост", "resil"}, {"рейтингу защиты", "def"},
    {"защиты", "def"}, {"уклонени", "dodge"}, {"парир", "parry"}, {"показател", "bv"}, {"блок", "block"},
    {"выносливост", "sta"}, {"ловкост", "agi"}, {"интеллект", "int"}, {"дух", "spi"}, {"брон", "armor"},
    {"здоровь", "health"}, {"ман", "mana"}, {"сил", "str"},
}
-- A part without a number ("сила и ловкость увеличены на 155") takes the next number.
function A.parseStats(text)
    local out = {}
    text = A.lower(A.plain(text or ""))
    text = text:gsub(" и ", ","):gsub(";", ","):gsub(" а ", ",")
    local pending = {}
    local function put(key, n)
        if key == "skip" then return end
        if key == "all" then
            for _, k in ipairs(STAT_KEYS) do out[k] = (out[k] or 0) + n end
        else
            out[key] = (out[key] or 0) + n
        end
    end
    for part in text:gmatch("[^,]+") do
        local n = tonumber(part:match("(%d+)"))
        local key
        for _, w in ipairs(WORDS) do
            if part:find(w[1], 1, true) then key = w[2]; break end
        end
        if key then
            local per5 = part:find("5 сек", 1, true) or part:find("5 с", 1, true)
            if key == "mana" and per5 then key = "mp5" end
            if key == "health" and per5 then key = "hp5" end
        end
        if n then
            if key then put(key, n) end
            for _, k in ipairs(pending) do
                local p5 = part:find("5 сек", 1, true)
                if k == "mana" and p5 then k = "mp5" end
                put(k, n)
            end
            pending = {}
        elseif key then
            pending[#pending + 1] = key
        end
    end
    return out
end

---------------------------------------------------------------- short stat names
stats.SHORT = {str = "Сила", agi = "Ловк.", sta = "Выносл.", int = "Инт.", spi = "Дух", ap = "АП", rap = "РАП",
    fap = "АП в облике", sp = "СПД", crit = "Крит", hit = "Метк.", haste = "Скор.", exp = "Маст.", arp = "РПБ",
    mp5 = "МП5", def = "Защ.", dodge = "Укл.", parry = "Пар.", block = "Блок", bv = "Пок. блока",
    resil = "Уст.", spen = "Прон.", armor = "Броня", health = "Здор.", mana = "Мана", hp5 = "Здор./5", wdmg = "Урон"}
local ORDER = {"str", "agi", "sta", "int", "spi", "ap", "rap", "fap", "sp", "crit", "hit", "haste", "exp", "arp",
    "mp5", "def", "dodge", "parry", "block", "bv", "resil", "spen", "armor", "health", "mana", "hp5", "wdmg"}
function stats.short(st, labels)
    if not st then return "" end
    local parts = {}
    for _, k in ipairs(ORDER) do
        local v = st[k]
        if v and v ~= 0 then parts[#parts + 1] = A.signed(v) .. " " .. ((labels and labels[k]) or stats.SHORT[k] or k) end
    end
    return table.concat(parts, ", ")
end

-- how much a stat table suits the character's role (main talent tree), for sorting pickers
local WEIGHTS = {
    spell = {sp = 1, int = .9, spi = .7, haste = 1, crit = .8, hit = .5, mp5 = 1.4, sta = .25, spen = .2},
    melee = {str = 1.2, agi = 1.1, ap = .5, crit = .9, hit = .9, haste = .8, exp = .9, arp = .9, sta = .25, fap = .2},
    ranged = {agi = 1.2, rap = .5, ap = .5, crit = .9, hit = .9, haste = .8, arp = .9, sta = .25},
    defense = {sta = 1.2, def = 1, dodge = 1, parry = 1, block = .6, bv = .25, exp = .6, agi = .6, armor = .05, hit = .4, health = .1},
}
local weightCache, weightAt
function stats.weights()
    if weightCache and GetTime() - weightAt < 20 then return weightCache end
    local w = {}
    for k, v in pairs(WEIGHTS[stats.role()] or {}) do w[k] = v end
    weightCache, weightAt = w, GetTime()
    return w
end
function stats.value(st)
    if not st then return 0 end
    local w = stats.weights()
    local s = 0
    for k, v in pairs(st) do s = s + v * (w[k] or 0) end
    return s + stats.score(st) * .001
end

-- how good a stat table is, roughly
function stats.score(st)
    if not st then return 0 end
    local s = 0
    for k, v in pairs(st) do
        if k == "str" or k == "agi" or k == "int" or k == "spi" or k == "sta" then s = s + v * 1.5
        elseif k == "ap" or k == "rap" then s = s + v * .5
        elseif k == "health" or k == "mana" or k == "armor" then s = s + v * .1
        elseif k ~= "fap" then s = s + v end
    end
    return s
end
