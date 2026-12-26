-- SetCurator: pure logic. Tooltip parsing, the set model (weights, targets, soft caps), the set
-- optimizer and the confidence check. No game API calls, so it can be tested outside the client.
local _, ns = ...
ns = ns or {}
local L = {}
ns.Logic = L
ns.Classes = ns.Classes or {}

local max, min, floor = math.max, math.min, math.floor

----------------------------------------------------------------------------------------------------
-- Slots
----------------------------------------------------------------------------------------------------
L.SLOTS = {
    { key = "HEAD",     inv = 1,  name = "Head" },
    { key = "NECK",     inv = 2,  name = "Neck" },
    { key = "SHOULDER", inv = 3,  name = "Shoulder" },
    { key = "BACK",     inv = 15, name = "Back" },
    { key = "CHEST",    inv = 5,  name = "Chest" },
    { key = "WRIST",    inv = 9,  name = "Wrist" },
    { key = "HANDS",    inv = 10, name = "Hands" },
    { key = "WAIST",    inv = 6,  name = "Waist" },
    { key = "LEGS",     inv = 7,  name = "Legs" },
    { key = "FEET",     inv = 8,  name = "Feet" },
    { key = "FINGER1",  inv = 11, name = "Ring" },
    { key = "FINGER2",  inv = 12, name = "Ring" },
    { key = "TRINKET1", inv = 13, name = "Trinket" },
    { key = "TRINKET2", inv = 14, name = "Trinket" },
    { key = "MAINHAND", inv = 16, name = "Main hand" },
    { key = "OFFHAND",  inv = 17, name = "Off hand" },
    { key = "RANGED",   inv = 18, name = "Ranged" },
}
L.SLOT_BY_KEY = {}
for _, s in ipairs(L.SLOTS) do L.SLOT_BY_KEY[s.key] = s end

local SINGLE = {
    HEAD = { INVTYPE_HEAD = true }, NECK = { INVTYPE_NECK = true }, SHOULDER = { INVTYPE_SHOULDER = true },
    BACK = { INVTYPE_CLOAK = true }, CHEST = { INVTYPE_CHEST = true, INVTYPE_ROBE = true },
    WRIST = { INVTYPE_WRIST = true }, HANDS = { INVTYPE_HAND = true }, WAIST = { INVTYPE_WAIST = true },
    LEGS = { INVTYPE_LEGS = true }, FEET = { INVTYPE_FEET = true },
    RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true },
}
local SINGLE_ORDER = { "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET", "RANGED" }
local ONE_HAND_MH = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local ONE_HAND_OH = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }

-- Equip locations SetCurator judges. Trinkets count for their plain stats, plus "Use:" effects
-- averaged over their cooldown (see ParseUse). Procs and zone or creature-type bonuses are not
-- counted. Shirts, tabards, bags and ammo are left out.
L.GEAR_LOCS = {
    INVTYPE_HEAD = true, INVTYPE_NECK = true, INVTYPE_SHOULDER = true, INVTYPE_CLOAK = true, INVTYPE_CHEST = true,
    INVTYPE_ROBE = true, INVTYPE_WRIST = true, INVTYPE_HAND = true, INVTYPE_WAIST = true, INVTYPE_LEGS = true,
    INVTYPE_FEET = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_WEAPON = true,
    INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_2HWEAPON = true, INVTYPE_SHIELD = true,
    INVTYPE_HOLDABLE = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true,
}

----------------------------------------------------------------------------------------------------
-- Tooltip parsing
-- lines = { { left, right, leftRed, rightRed }, ... } with line 1 = item name.
-- stats: str agi sta int spi ap hit crit def armor dodge parry block blockValue expertise dps
-- info: level / skill (can't use yet), classBlocked (never), unique
----------------------------------------------------------------------------------------------------
local STAT_WORDS = {
    strength = "str", agility = "agi", stamina = "sta", intellect = "int", spirit = "spi",
    ["attack power"] = "ap", defense = "def", armor = "armor", expertise = "expertise",
}
local function add(s, k, v) s[k] = (s[k] or 0) + v end

-- Caster lines (0.11.0, for priests). They land in their own keys (heal, spd, shadow, mp5,
-- spellCrit, spellHit), which warrior weights don't use, so warrior sets are unchanged.
--   "Increases healing done by up to 22 and damage done by up to 7 for all magical spells and effects."
--   "Increases damage and healing done by magical spells and effects by up to 19."
--   "Increases damage done by Shadow spells and effects by up to 20."
--   "Restores 10 mana per 5 sec."
local OTHER_SCHOOLS = { "fire", "frost", "arcane", "nature", "holy" }
function L.ParseCaster(lt, s)
    local mp = lt:match("(%d+) mana per 5") or lt:match("(%d+) mana every 5")
    if mp then add(s, "mp5", tonumber(mp)); return true end
    if lt:find("health per 5") or lt:find("health every 5") then return true end
    local pct = lt:match("by (%d+%.?%d*)%%")
    if pct and lt:find("critical strike") and lt:find("spell") then add(s, "spellCrit", tonumber(pct)); return true end
    if pct and lt:find("hit") and lt:find("spell") then add(s, "spellHit", tonumber(pct)); return true end
    local h, d = lt:match("healing done by up to (%d+) and damage done by up to (%d+)")
    if h then add(s, "heal", tonumber(h)); add(s, "spd", tonumber(d)); return true end
    local n = tonumber(lt:match("up to (%d+)") or lt:match("by (%d+)"))
    if not n then return false end
    if lt:find("damage and healing") or lt:find("healing and damage") then
        add(s, "heal", n); add(s, "spd", n); return true
    end
    if lt:find("damage") and lt:find("shadow spell") then add(s, "shadow", n); return true end
    -- 1.0.0: the other schools get keys of their own (fire, frost, arcane, nature, holy). A set
    -- that gives a school no weight still counts it as nothing, as before.
    for _, sch in ipairs(OTHER_SCHOOLS) do
        if lt:find(sch .. " spell") or lt:find(sch .. " damage") then add(s, sch, n); return true end
    end
    if lt:find("healing") then add(s, "heal", n); return true end
    if lt:find("damage") then add(s, "spd", n); return true end
    return false
end

function L.ParseEquip(lt, s)
    -- Procs and conditional or other-school bonuses are not counted.
    if lt:find("chance on") or lt:find("when struck") or lt:find("undead")
        or lt:find("demon") or lt:find("beast") or lt:find(" form")
        or lt:find("while ") or lt:find("stealth") then
        return
    end
    -- 1.0.0: ranged attack power (hunters) and haste have keys of their own
    if lt:find("ranged attack power") then
        local r = tonumber(lt:match("(%d+)"))
        if r then add(s, "rap", r) end
        return
    end
    if lt:find("%%") and (lt:find("haste") or lt:find("attack speed") or lt:find("casting speed")) then
        local h = tonumber(lt:match("(%d+%.?%d*)"))
        if h then add(s, "haste", h) end
        return
    end
    if lt:find("spell") or lt:find("magical") or lt:find("healing") or lt:find("mana per 5") or lt:find("mana every 5") then
        L.ParseCaster(lt, s)
        return
    end
    local n = tonumber(lt:match("(%d+%.?%d*)"))
    if not n then return end
    local pct = lt:find("%%") ~= nil
    -- "Reduces chance to be Dodged or Parried by 1.0%" is expertise, not dodge or parry.
    if lt:find("expertise") or lt:find("dodged") or lt:find("parried") then add(s, "expertise", n)
    elseif lt:find("block") and lt:find("value") then add(s, "blockValue", n)
    elseif lt:find("block") and pct then add(s, "block", n)
    elseif lt:find("dodge") and pct then add(s, "dodge", n)
    elseif lt:find("parry") and pct then add(s, "parry", n)
    elseif lt:find("critical") and pct then add(s, "crit", n)
    elseif lt:find("hit") and pct then add(s, "hit", n)
    elseif lt:find("attack power") then add(s, "ap", n)
    elseif lt:find("defense") then add(s, "def", n)
    elseif lt:find("armor") and not pct then add(s, "armor", n)
    else
        for word, k in pairs(STAT_WORDS) do
            if lt:find(word) and not pct then add(s, k, n); break end
        end
    end
end

-- "Use: ... by 5% for 20 sec. (5 min cooldown)": the stat counts for the share of time it is up
-- (20 / 300 here). That undervalues a trinket you line up with a burst and overvalues one you
-- forget to press; it is an estimate so that on-use trinkets aren't worth nothing.
function L.ParseUse(lt, s)
    local dur = tonumber(lt:match("for (%d+) sec"))
    local cd = tonumber(lt:match("(%d+) min cooldown")) or tonumber(lt:match("(%d+) min%.? cooldown"))
    if cd then cd = cd * 60 else cd = tonumber(lt:match("(%d+) sec cooldown")) end
    if not dur or not cd or cd <= 0 or dur >= cd then return end
    local tmp = {}
    L.ParseEquip(lt, tmp)
    for k, v in pairs(tmp) do add(s, k, v * dur / cd) end
end

-- "Chance on hit: Sends a shadowy bolt at the enemy causing 150 Shadow damage and dealing 36 damage
-- every 2 sec for 6 sec." -> { dmg = 258, direct = 150, school = "shadow" }: the damage of one proc.
-- Only damage procs are read. Extra attacks, heals, stuns and stat buffs are not valued.
local SCHOOLS = { shadow = true, fire = true, frost = true, nature = true, arcane = true, holy = true, physical = true }
function L.ParseProc(lt)
    local direct, school = 0, nil
    local lo, hi, sch = lt:match("(%d+) to (%d+) (%a+) damage")
    if lo and SCHOOLS[sch] then direct, school = (tonumber(lo) + tonumber(hi)) / 2, sch
    else
        local n, sc2 = lt:match("(%d+) (%a+) damage")
        if n and SCHOOLS[sc2] then direct, school = tonumber(n), sc2 end
    end
    local dot = 0
    local tick, every, dur = lt:match("(%d+) damage every (%d+) sec for (%d+) sec")
    if tick then dot = tonumber(tick) * math.floor(tonumber(dur) / math.max(1, tonumber(every)))
    else
        local total = lt:match("(%d+) %a* ?damage over %d+ sec")
        if total then dot = tonumber(total) end
    end
    if direct + dot <= 0 then return nil end
    return { dmg = direct + dot, direct = direct, school = school }
end

function L.ParseLines(lines)
    local s, info = {}, {}
    for i = 2, #lines do
        local ln = lines[i]
        -- strip color codes and stray spaces so "Equip:" is found however the line is dressed
        local t = (ln.left or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")
        local lt = t:lower()
        if ln.leftRed or ln.rightRed then
            if lt:find("^requires level") then info.level = true
            elseif lt:find("^classes:") or lt:find("^races:") then info.classBlocked = true
            elseif lt:find("^durability") then -- broken, still yours
            else info.skill = true end
        end
        if lt:find("^unique") then info.unique = true end
        local setName, _, setTotal = t:match("^(.-) %((%d+)/(%d+)%)$")
        local bn, btxt = lt:match("^%((%d+)%) set ?: ?(.+)")
        if not bn then btxt = lt:match("^set: ?(.+)") end
        if setName and setName ~= "" then
            -- "Battlegear of Valor (3/8)": the item belongs to a set
            info.set = info.set or { bonuses = {} }
            info.set.name, info.set.total = setName, tonumber(setTotal)
        elseif btxt then
            -- "(4) Set: +40 Attack Power." A bonus you already have active may be shown without its
            -- piece count ("Set: ..."); the count is then filled in from what was seen before.
            info.set = info.set or { name = "?", bonuses = {} }
            local bs = {}
            local num, word = btxt:match("^%+(%d+) (.-)%.?$")
            local k = word and STAT_WORDS[word]
            if k then bs[k] = tonumber(num) else L.ParseEquip(btxt, bs) end
            table.insert(info.set.bonuses, { n = tonumber(bn), text = btxt, stats = next(bs) and bs or nil })
        elseif lt:find("^chance on hit:") then
            info.proc = L.ParseProc(lt) or info.proc
        elseif lt:find("^equip:") then
            L.ParseEquip(lt, s)
        elseif lt:find("^use:") then
            L.ParseUse(lt .. " " .. (ln.right or ""):lower(), s)
        else
            local sign, n, word = t:match("^([%+%-])(%d+) (.-)%.?$")
            if n then
                local k = STAT_WORDS[word:lower()]
                if k then add(s, k, (sign == "-" and -1 or 1) * tonumber(n)) end
            end
            local a = t:match("^(%d+) Armor$")
            if a then add(s, "armor", tonumber(a)) end
            local b = t:match("^(%d+) Block$")
            if b then add(s, "blockValue", tonumber(b)) end
            local d = lt:match("%(([%d%.]+) damage per second%)")
            if d then s.dps = tonumber(d) end
        end
    end
    return s, info
end

local KEYMAP = {
    ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    RESISTANCE0_NAME = "armor", ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps",
    ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "def",
    ITEM_MOD_BLOCK_VALUE_SHORT = "blockValue",
    -- Expertise is deliberately not taken from here: the game reports it as a rating (10 for an
    -- item whose tooltip says 1.0%), which read as 10% and badly overvalued the item. The tooltip
    -- text is the source for expertise.
}
local BASE = { str = true, agi = true, sta = true, armor = true, dps = true }
function L.MergeItemStats(s, st)
    for key, v in pairs(st) do
        local k = KEYMAP[key]
        if k and type(v) == "number" then
            if BASE[k] then s[k] = max(s[k] or 0, v)
            elseif s[k] == nil then s[k] = v end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- The set model
--
-- set = {
--   key, name, tag, color, weapons = "2H" | "SHIELD" | "DW",
--   weights = { ap = 1, crit = 25, ... }    -- value per point of the *derived* stat (see Derive)
--   caps = { hit = { { to = 9, m = 1 }, { to = 15, m = 0.5 }, { m = 0.05 } }, ... }
--          -- a capped stat is valued on your real total (base + gear), segment by segment:
--          -- full weight up to 9%, half weight to 15%, almost nothing after.
--   vary = 0.2,                             -- each weight may really be +-20%
-- }
-- ctx = { conv = class stat conversions, base = { hit = 2, def = 310 }, canDW = true }
----------------------------------------------------------------------------------------------------
local STATS = { "str", "agi", "sta", "ap", "hit", "crit", "def", "armor", "dodge", "parry", "block", "blockValue", "expertise",
                "int", "spi", "heal", "spd", "shadow", "mp5", "spellCrit", "spellHit",
                "rap", "haste", "fire", "frost", "arcane", "nature", "holy" }
L.STAT_LIST = STATS

-- Primary stats into what they actually do for this class.
function L.Derive(t, conv)
    local d = {}
    for k, v in pairs(t) do d[k] = v end
    local str, agi = t.str or 0, t.agi or 0
    d.ap = (d.ap or 0) + str * (conv.strAP or 0) + agi * (conv.agiAP or 0)
    d.blockValue = (d.blockValue or 0) + (conv.strPerBlockValue and str / conv.strPerBlockValue or 0)
    d.crit = (d.crit or 0) + (conv.agiPerCrit and agi / conv.agiPerCrit or 0)
    d.dodge = (d.dodge or 0) + (conv.agiPerDodge and agi / conv.agiPerDodge or 0)
    d.armor = (d.armor or 0) + agi * (conv.agiArmor or 0)
    -- casters: spell-only hit and crit lines count toward the one hit and crit stat Forever uses
    d.hit = (d.hit or 0) + (t.spellHit or 0) * (conv.spellHit or 0)
    d.crit = (d.crit or 0) + (t.spellCrit or 0) * (conv.spellCrit or 0)
    -- hunters: "Attack Power" on gear raises ranged attack power too
    if conv.apToRap then d.rap = (d.rap or 0) + (t.ap or 0) * conv.apToRap end
    -- rawPrimary (1.0.0): the weights are per point of Strength and Agility as they appear on the
    -- tooltip (guides and sims publish them that way), so they are kept and not converted.
    if not conv.rawPrimary then d.str, d.agi = nil, nil end
    return d
end

-- What a set may assume you have of a capped stat before gear: the character sheet's reading, or
-- the set's own floor (set.baseMin), whichever is higher. Shadow sets use it for Shadow Focus,
-- which the character sheet may not show.
function L.BaseFor(set, base, k)
    local b = base and base[k] or 0
    if base and base.manual and base.manual[k] then return b end   -- set with /sc base: used as given
    local m = set.baseMin and set.baseMin[k]
    if m and m > b then return m end
    return b
end

-- Value of `gear` points of a capped stat, when you already have `base` from talents and race.
function L.CapValue(segs, base, gear, w)
    local v, lo, hi, from = 0, base, base + gear, -math.huge
    for _, seg in ipairs(segs) do
        local to = seg.to or math.huge
        local a, b = max(lo, from), min(hi, to)
        if b > a then v = v + (b - a) * seg.m end
        from = to
    end
    if gear < 0 then v = -L.CapValue(segs, base + gear, -gear, 1) end
    return v * w
end

-- Totals and score for a chosen set of items. state = { SLOTKEY = rec }.
-- Set bonuses: every piece of a set carries the same list of bonuses. A bonus counts when the
-- chosen items include at least that many pieces. A bonus with plain stats adds them; one that is
-- an effect adds the attack-power value you gave it (b.ap), or nothing.
-- An item may carry a simulated value for one set (d.sim[setKey], from a class's simValues): then
-- that value is used in that set instead of what its tooltip says, so nothing is counted twice.
-- 1.0.0: sim values live in L.simTables[setKey][lower-case item name] = stats, built from the
-- sets' trinket sims, and count only while trinkets mode is on (L.simOn).
L.simTables = {}
L.simOn = true
local function StatsFor(d, setKey)
    if L.simOn and setKey and d.lname then
        local tbl = L.simTables[setKey]
        local sim = tbl and tbl[d.lname]
        if sim then return sim end
    end
    return d.stats
end
L.StatsFor = StatsFor

function L.Totals(state, setKey)
    local t, mhDps, ohDps, rDps = {}, 0, 0, 0
    local count, sets, extra
    for slot, r in pairs(state) do
        local s = StatsFor(r.d, setKey)
        local st = r.d.set
        if st and st.bonuses[1] then
            count, sets = count or {}, sets or {}
            count[st.name] = (count[st.name] or 0) + 1
            sets[st.name] = st
        end
        for _, k in ipairs(STATS) do
            if s[k] then t[k] = (t[k] or 0) + s[k] end
        end
        if s.dps then
            if slot == "MAINHAND" then mhDps = s.dps elseif slot == "OFFHAND" then ohDps = s.dps
            elseif slot == "RANGED" then rDps = s.dps end
        end
    end
    if count then
        for name, n in pairs(count) do
            for _, b in ipairs(sets[name].bonuses) do
                if b.n and n >= b.n then
                    if b.stats then
                        for k, val in pairs(b.stats) do t[k] = (t[k] or 0) + val end
                    end
                    if b.ap then extra = (extra or 0) + b.ap end
                end
            end
        end
    end
    return t, mhDps, ohDps, extra or 0, rDps
end

-- Score from totals that are already added up (set bonuses included).
-- An effect bonus valued with /sc setvalue counts in the set's main unit: attack power for
-- warriors, healing or spell power for priests (w.ap is missing there, so it counts as 1).
local function ScoreTotals(set, w, t, mhDps, ohDps, extra, ctx, rDps)
    local d = L.Derive(t, set.conv or ctx.conv)
    local caps, base = set.caps or {}, ctx.base or {}
    local v = mhDps * (w.mhDps or 0) + ohDps * (w.ohDps or 0) + (rDps or 0) * (w.rangedDps or 0) + extra * (w.ap or 1)
    for k, val in pairs(d) do
        local wt = w[k]
        if wt and wt ~= 0 then
            if caps[k] then v = v + L.CapValue(caps[k], L.BaseFor(set, base, k), val, wt)
            else v = v + val * wt end
        end
    end
    return v, d
end

function L.Score(set, w, state, ctx)
    local t, mhDps, ohDps, extra, rDps = L.Totals(state, set.key)
    return ScoreTotals(set, w, t, mhDps, ohDps, extra, ctx, rDps)
end

----------------------------------------------------------------------------------------------------
-- Optimizer: pick the set with the highest score. Because of caps the value of an item depends on
-- the rest of the set, so it starts from a greedy pick and then keeps swapping single slots, ring
-- pairs and weapon combinations until nothing improves.
-- pool = { rec, ... }; rec = { d = { id, equipLoc, stats, info, fishing }, pri = 0..4 }
-- opts = { bonus = function(rec, setKey) }, start = optional state to begin from
----------------------------------------------------------------------------------------------------
local function Candidates(set, pool, ctx)
    local c = { single = {}, ring = {}, trinket = {}, mh = {}, oh = {}, twoh = {} }
    for slot in pairs(SINGLE) do c.single[slot] = {} end
    local mode = set.weapons
    if mode == "DW" and ctx.canDW == false then mode = "1H" end
    c.mode = mode
    for _, r in ipairs(pool) do
        local loc = r.d.equipLoc
        for slot, locs in pairs(SINGLE) do
            if locs[loc] then table.insert(c.single[slot], r) end
        end
        if loc == "INVTYPE_FINGER" then c.ring[#c.ring + 1] = r end
        if loc == "INVTYPE_TRINKET" then c.trinket[#c.trinket + 1] = r end
        if mode == "2H" then
            if loc == "INVTYPE_2HWEAPON" and not r.d.fishing then c.twoh[#c.twoh + 1] = r end
        elseif mode == "CASTER" or mode == "ANY" then
            -- a two-hander, or a one-hander with an off hand. CASTER: the off hand is a "Held In
            -- Off-hand" item. ANY (1.0.0): the set says which off hands it takes (set.offhand =
            -- { holdable, shield, weapon }), e.g. a shaman healer's shield or a hunter's second weapon.
            local oh = set.offhand or { holdable = true }
            if loc == "INVTYPE_2HWEAPON" and not r.d.fishing then c.twoh[#c.twoh + 1] = r end
            if ONE_HAND_MH[loc] then c.mh[#c.mh + 1] = r end
            if (oh.holdable and loc == "INVTYPE_HOLDABLE") or (oh.shield and loc == "INVTYPE_SHIELD")
                or (oh.weapon and ctx.canDW ~= false and ONE_HAND_OH[loc]) then
                c.oh[#c.oh + 1] = r
            end
        else
            if ONE_HAND_MH[loc] then c.mh[#c.mh + 1] = r end
            if (mode == "SHIELD" and loc == "INVTYPE_SHIELD") or (mode == "DW" and ONE_HAND_OH[loc]) then
                c.oh[#c.oh + 1] = r
            end
        end
    end
    return c
end

local function clash(a, b)   -- the same item, or two copies of a unique one
    return a == b or (a and b and a.d.info.unique and a.d.id == b.d.id)
end

local function OptimizeOnce(set, w, pool, ctx, opts)
    opts = opts or {}
    local bonus = opts.bonus
    local c = Candidates(set, pool, ctx)
    local state = {}
    if opts.start then
        for k, r in pairs(opts.start) do state[k] = r end
    end

    local function value(st)
        local v = L.Score(set, w, st, ctx)
        for _, r in pairs(st) do
            v = v - (r.pri or 0) * 1e-6          -- ties: keep what's equipped, then bags, then bank
            if bonus then v = v + bonus(r, set.key) end
        end
        return v
    end

    -- Greedy start for empty slots: each item on its own.
    local function solo(r, slot) return value({ [slot] = r }) end
    for slot, list in pairs(c.single) do
        if not state[slot] then
            local best, bv
            for _, r in ipairs(list) do
                local v = solo(r, slot)
                if not bv or v > bv then best, bv = r, v end
            end
            state[slot] = best
        end
    end
    local PAIRS = { { "FINGER1", "FINGER2", c.ring }, { "TRINKET1", "TRINKET2", c.trinket } }
    for _, p in ipairs(PAIRS) do
        local a, b, list = p[1], p[2], p[3]
        if not state[a] and not state[b] then
            table.sort(list, function(x, y) return solo(x, a) > solo(y, a) end)
            state[a] = list[1]
            for k = 2, #list do
                if not clash(list[k], list[1]) then state[b] = list[k]; break end
            end
        end
    end

    -- Trying a swap used to add up all 16 pieces again, tens of thousands of times per run. Now
    -- the totals are kept and only the pieces that change are taken out and put in.
    local tot, cnt, setOf, aux, nsets
    local function piece(r, sign)
        local d = r.d
        local s = StatsFor(d, set.key)
        for i = 1, #STATS do
            local k = STATS[i]
            local x = s[k]
            if x then tot[k] = (tot[k] or 0) + sign * x end
        end
        local st = d.set
        if st and st.bonuses[1] then
            local n = (cnt[st.name] or 0) + sign
            cnt[st.name] = n
            setOf[st.name] = st
            nsets = nsets + sign
        end
        aux = aux + sign * (bonus and bonus(r, set.key) or 0) - sign * (r.pri or 0) * 1e-6
    end
    local function resync()
        tot, cnt, setOf, aux, nsets = {}, {}, {}, 0, 0
        for _, r in pairs(state) do piece(r, 1) end
    end
    -- the same sum L.Score makes (Derive, then weights and caps), without building tables
    local conv, caps, base = set.conv or ctx.conv, set.caps or {}, ctx.base or {}
    local raw = conv.rawPrimary
    local wkeys = {}
    for k, wt in pairs(w) do
        if wt ~= 0 and (raw or (k ~= "str" and k ~= "agi")) and k ~= "mhDps" and k ~= "ohDps" and k ~= "rangedDps" then wkeys[#wkeys + 1] = k end
    end
    local apRap = conv.apToRap or 0
    local strAP, agiAP, agiArmor = conv.strAP or 0, conv.agiAP or 0, conv.agiArmor or 0
    local strBV, agiCrit, agiDodge = conv.strPerBlockValue, conv.agiPerCrit, conv.agiPerDodge
    local spHit, spCrit = conv.spellHit or 0, conv.spellCrit or 0
    local wAp, wMh, wOh, wR = w.ap or 1, w.mhDps or 0, w.ohDps or 0, w.rangedDps or 0
    local baseOf = {}
    for k in pairs(caps) do baseOf[k] = L.BaseFor(set, base, k) end
    local scratch = {}
    local function fast()
        local t, extra = tot, 0
        if nsets > 0 then
            local copied = false
            for name, n in pairs(cnt) do
                if n > 0 then
                    local bs = setOf[name].bonuses
                    for i = 1, #bs do
                        local b = bs[i]
                        if b.n and n >= b.n then
                            if b.stats then
                                if not copied then
                                    copied = true
                                    for k in pairs(scratch) do scratch[k] = nil end
                                    for k, x in pairs(tot) do scratch[k] = x end
                                    t = scratch
                                end
                                for k, val in pairs(b.stats) do t[k] = (t[k] or 0) + val end
                            end
                            if b.ap then extra = extra + b.ap end
                        end
                    end
                end
            end
        end
        local mh, oh, rg = state.MAINHAND, state.OFFHAND, state.RANGED
        local v = (mh and mh.d.stats.dps or 0) * wMh + (oh and oh.d.stats.dps or 0) * wOh
            + (rg and rg.d.stats.dps or 0) * wR + extra * wAp
        local str, agi = t.str or 0, t.agi or 0
        for i = 1, #wkeys do
            local k = wkeys[i]
            local val = t[k] or 0
            if k == "ap" then val = val + str * strAP + agi * agiAP
            elseif k == "armor" then val = val + agi * agiArmor
            elseif k == "crit" then
                if agiCrit then val = val + agi / agiCrit end
                val = val + (t.spellCrit or 0) * spCrit
            elseif k == "hit" then val = val + (t.spellHit or 0) * spHit
            elseif k == "dodge" then if agiDodge then val = val + agi / agiDodge end
            elseif k == "blockValue" then if strBV then val = val + str / strBV end
            elseif k == "rap" then val = val + (t.ap or 0) * apRap
            end
            local cp = caps[k]
            if cp then v = v + L.CapValue(cp, baseOf[k], val, w[k])
            else v = v + val * w[k] end
        end
        return v + aux
    end
    resync()
    local cur = fast()
    local old = {}
    local function try(changes)
        for k in pairs(old) do old[k] = nil end
        for k, r in pairs(changes) do
            local was = state[k]
            old[k] = was or false
            if was then piece(was, -1) end
            if r then piece(r, 1) end
            state[k] = r or nil
        end
        local v = fast()
        if v > cur + 1e-9 then cur = v; return true end
        for k, r in pairs(old) do
            local now = state[k]
            if now then piece(now, -1) end
            if r then piece(r, 1) end
            state[k] = r or nil
        end
        return false
    end

    local pause = opts.pause   -- lets a long recalculation hand the frame back (see SC.ComputeSoon)
    for _ = 1, 8 do
        local improved = false
        if pause then pause() end
        resync()   -- fresh sums each pass, so rounding can't build up
        cur = fast()
        -- weapons
        if c.mode == "2H" then
            for _, r in ipairs(c.twoh) do
                if r ~= state.MAINHAND and try({ MAINHAND = r, OFFHAND = false }) then improved = true end
            end
        elseif c.mode == "CASTER" or c.mode == "ANY" then
            -- a staff fills both hands; otherwise a main hand and an off-hand item
            local function staff() return state.MAINHAND and state.MAINHAND.d.equipLoc == "INVTYPE_2HWEAPON" end
            for _, r in ipairs(c.twoh) do
                if r ~= state.MAINHAND and try({ MAINHAND = r, OFFHAND = false }) then improved = true end
            end
            for _, m in ipairs(c.mh) do
                if m ~= state.MAINHAND and not clash(m, state.OFFHAND) and try({ MAINHAND = m }) then improved = true end
            end
            for _, o in ipairs(c.oh) do
                if o ~= state.OFFHAND and not staff() and not clash(o, state.MAINHAND) and try({ OFFHAND = o }) then improved = true end
            end
            for _, m in ipairs(c.mh) do   -- from a staff to a main hand and off hand: both change at once
                for _, o in ipairs(c.oh) do
                    if not clash(m, o) and (m ~= state.MAINHAND or o ~= state.OFFHAND) then
                        if try({ MAINHAND = m, OFFHAND = o }) then improved = true end
                    end
                end
            end
        else
            for _, m in ipairs(c.mh) do
                if m ~= state.MAINHAND and not clash(m, state.OFFHAND) and try({ MAINHAND = m }) then improved = true end
            end
            for _, o in ipairs(c.oh) do
                if o ~= state.OFFHAND and not clash(o, state.MAINHAND) and try({ OFFHAND = o }) then improved = true end
            end
            if c.mode == "DW" then   -- swaps can need both hands to change at once
                for _, m in ipairs(c.mh) do
                    for _, o in ipairs(c.oh) do
                        if not clash(m, o) and (m ~= state.MAINHAND or o ~= state.OFFHAND) then
                            if try({ MAINHAND = m, OFFHAND = o }) then improved = true end
                        end
                    end
                end
            end
        end
        -- single slots
        if pause then pause(); resync(); cur = fast() end
        for _, slot in ipairs(SINGLE_ORDER) do
            for _, r in ipairs(c.single[slot]) do
                if r ~= state[slot] and try({ [slot] = r }) then improved = true end
            end
        end
        -- rings and trinkets
        if pause then pause(); resync(); cur = fast() end
        for _, p in ipairs(PAIRS) do
            local a, b = p[1], p[2]
            for _, r in ipairs(p[3]) do
                if r ~= state[a] and r ~= state[b] then
                    if not clash(r, state[b]) and try({ [a] = r }) then improved = true
                    elseif not clash(r, state[a]) and try({ [b] = r }) then improved = true end
                end
            end
        end
        if not improved then break end
    end

    local score, derived = L.Score(set, w, state, ctx)
    return { slots = state, total = score, derived = derived, value = value(state) }
end

-- Swapping one slot at a time can't discover a set bonus that needs two or more pieces to change
-- together, so after the normal run each item set you own pieces of gets a second run that starts
-- with all its pieces in, and the better result is kept.
function L.Optimize(set, w, pool, ctx, opts)
    local res = OptimizeOnce(set, w, pool, ctx, opts)
    if opts and opts.noSets then return res end
    -- An item set can only pay off with at least one bonus that is worth something (stats, or a
    -- value you gave it) and enough pieces here to reach it. Every extra run costs as much as the
    -- first, and one per set name on every run froze the game.
    local have, need, order = {}, {}, {}
    for _, r in ipairs(pool) do
        local st = r.d.set
        if st and st.bonuses[1] then
            if have[st.name] == nil then
                have[st.name] = 0
                for _, b in ipairs(st.bonuses) do
                    if b.n and (b.ap or (b.stats and next(b.stats))) and (not need[st.name] or b.n < need[st.name]) then
                        need[st.name] = b.n
                    end
                end
            end
            have[st.name] = have[st.name] + 1
        end
    end
    -- The main run for a set (no onlySet / onlySets) still tries every item set you own a piece
    -- of, as before, so its picks are the same as they were. The cut-down list is for the many
    -- follow-up runs: weight variations, and checking one more item.
    local lean = opts and (opts.onlySet or opts.onlySets)
    for name, n in pairs(have) do
        if not lean then
            order[#order + 1] = name
        elseif need[name] and n >= need[name] and (not opts.onlySet or opts.onlySet == name)
            and (not opts.onlySets or opts.onlySets[name]) then
            order[#order + 1] = name
        end
    end
    if #order == 0 then return res end
    table.sort(order)
    local alts, altSlots = {}, {}
    for _, name in ipairs(order) do
        local start, placed = {}, 0
        local given = opts and opts.altStarts and opts.altStarts[name]
        if given then   -- where this item set's run ended last time: a far shorter climb from there
            for k, r in pairs(given) do start[k] = r end
            placed = 1
        else
            for k, r in pairs(res.slots) do start[k] = r end
        end
        for _, r in ipairs(given and {} or pool) do
            if r.d.set and r.d.set.name == name then
                for slot, locs in pairs(SINGLE) do
                    if locs[r.d.equipLoc] and not (start[slot] and start[slot].d.set and start[slot].d.set.name == name) then
                        start[slot] = r
                        placed = placed + 1
                    end
                end
            end
        end
        if placed > 0 then
            local o = {}
            for k, v in pairs(opts or {}) do o[k] = v end
            o.start = start
            local alt = OptimizeOnce(set, w, pool, ctx, o)
            alts[name] = alt.total
            altSlots[name] = alt.slots
            if alt.value > res.value + 1e-9 then res = alt end
        end
    end
    -- item sets whose forced run came within 5% of the winner: the only ones worth trying again
    -- when the weights are nudged (opts.onlySets)
    local near = {}
    for name, total in pairs(alts) do
        if total >= res.total - math.abs(res.total) * 0.05 then near[name] = true end
    end
    res.nearSets, res.altSlots = near, altSlots
    return res
end

----------------------------------------------------------------------------------------------------
-- Variability: the same set scored with each weight nudged within +-vary. Deterministic, so the
-- answer doesn't flicker between scans.
----------------------------------------------------------------------------------------------------
L.SAMPLES = 8

local function lcg(seed)
    local s = seed
    return function()
        s = (s * 1103515245 + 12345) % 2147483648
        return s / 2147483648
    end
end

function L.SampleWeights(set, w, n)
    local out = {}
    local seed = 0
    for i = 1, #set.key do seed = seed * 31 + set.key:byte(i) end
    local rnd = lcg(seed % 2147483647 + 1)
    local vary = set.vary or 0.2
    local keys = {}
    for k in pairs(w) do keys[#keys + 1] = k end
    table.sort(keys)
    for i = 1, n or L.SAMPLES do
        local s = {}
        for _, k in ipairs(keys) do s[k] = w[k] * (1 + (rnd() * 2 - 1) * vary) end
        out[i] = s
    end
    return out
end

-- Gain from adding one item: returns gain, % of the set, the slot it takes, what it pushes out.
function L.Gain(set, w, pool, rec, ctx, opts, base)
    base = base or L.Optimize(set, w, pool, ctx, opts)
    local with = {}
    for i, r in ipairs(pool) do with[i] = r end
    with[#with + 1] = rec
    local o = {}
    for k, v in pairs(opts or {}) do o[k] = v end
    o.start = base.slots
    -- the sets you own are already worked out with their bonuses; one more item can only bring a
    -- new bonus into play through its own item set
    local st = rec.d.set
    if st and st.bonuses[1] then o.onlySet = st.name else o.noSets = true end
    local res = L.Optimize(set, w, with, ctx, o)
    local taken
    for slot, r in pairs(res.slots) do if r == rec then taken = slot end end
    if not taken then return 0, 0 end
    local gain = res.total - base.total
    local kept, pushed = {}, nil
    for _, r in pairs(res.slots) do kept[r] = true end
    for _, r in pairs(base.slots) do if not kept[r] then pushed = r; break end end
    local pct = base.total > 0 and gain / base.total * 100 or 100
    return gain, pct, taken, pushed
end

return ns
