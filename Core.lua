-- SetCurator: scanning, building sets, confidence, tooltips, loot and quest picks, equipping,
-- slash commands.
local ADDON, ns = ...
local L = ns.Logic
local SC = {}
ns.SC = SC
_G.SetCurator = SC

local C_Item, C_Container, C_TooltipInfo = C_Item, C_Container, C_TooltipInfo

local BAG_FIRST, BAG_LAST = 0, 4
local BANK_FIRST, ACCT_FIRST, ACCT_LAST = 6, 15, 23   -- Enum.BagIndex.CharacterBankTab_1, AccountBankTab_1.._9
local PRI = { equip = 0, bag = 1, bank = 2, acct = 3 }

SC.owned, SC.byLoc, SC.best, SC.samples = {}, {}, {}, {}
local statCache, evalCache = {}, {}
-- The fullest reading of each item seen this session. The game sometimes hands out a tooltip with
-- lines missing (seen on new items, and suspected after talent or skill changes). A shorter
-- reading never replaces a fuller one, so a bad moment can't strip the stats off your gear.
local goodCache = {}

local function Print(msg) print("|cff7fd4c1SetCurator|r: " .. msg) end
SC.Print = Print
local function SetColor(set, text) return "|cff" .. set.color .. (text or set.name) .. "|r" end
SC.SetColor = SetColor

----------------------------------------------------------------------------------------------------
-- Class data and saved settings
----------------------------------------------------------------------------------------------------
local function InitDB()
    SetCuratorDB = SetCuratorDB or {}
    local db = SetCuratorDB
    db.weights = db.weights or {}   -- [setKey][stat] = value
    db.targets = db.targets or {}   -- [setKey][stat] = first cap/target
    db.disabled = db.disabled or {}
    db.base = db.base or {}         -- manual base hit/def
    db.wish = db.wish or {}         -- [setKey][itemID] = { name, slot } added with /sc wish add
    db.source = db.source or {}     -- 1.0.0: [setKey] = id of the weight source in use
    db.custom = db.custom or {}     -- 1.0.0: [CLASS] = { { key, name, from, weapons, ... }, ... } your own sets
    db.baseMinOver = db.baseMinOver or {}   -- 1.0.0: [setKey][stat] = hit from talents, set in the editor
    if db.trinketSims == nil then db.trinketSims = true end   -- 1.0.0: trinkets mode
    db.remind = db.remind or {}     -- 1.1.0: dungeon item reminders: off, dawn = false, ony = false
    if db.alerts == nil then db.alerts = true end
    if db.badges == nil then db.badges = true end
    SetCuratorCharDB = SetCuratorCharDB or {}
    local c = SetCuratorCharDB
    c.bank = c.bank or {}
    for bag, data in pairs(c.bank) do   -- 0.1.0 stored plain slot tables
        if type(data) ~= "table" or not data.slots then c.bank[bag] = nil end
    end
    c.keep = c.keep or {}
    c.pins = c.pins or {}
    -- [itemID] = time it was last the pick or the backup for a set. Anything used in the last
    -- week is never marked SELL, so a bad moment in the sets can't tell you to vendor good gear.
    if not c.used then c.used = {}; c.seedUsed = true end
    -- [setKey] = false: that set's gear lives in the bank. Missing or true: keep it in your bags.
    c.carry = c.carry or {}
    c.proc = c.proc or {}           -- [itemID] = { dmg, t, n, spell, ppm }: proc damage seen, seconds swinging, procs
    c.bar = c.bar or { shown = true }   -- the set buttons: shown, locked, point, rel, x, y
    SC.db, SC.char = db, c
end

function SC.Weights(set)
    local w = {}
    for k, v in pairs(set.weights) do w[k] = v end
    for k, v in pairs(SC.db.weights[set.key] or {}) do w[k] = v end
    return w
end

-- The set with any target changes from /sc target applied (the first segment's end moves; the
-- later segments keep their distance from it).
function SC.SetModel(set)
    local over = SC.db.targets[set.key]
    if not over then return set end
    local m = {}
    for k, v in pairs(set) do m[k] = v end
    m.caps = {}
    for stat, segs in pairs(set.caps or {}) do
        local t = over[stat]
        if t and segs[1] and segs[1].to then
            local shift = t - segs[1].to
            local n = {}
            for i, sg in ipairs(segs) do n[i] = { to = sg.to and sg.to + shift, m = sg.m } end
            m.caps[stat] = n
        else
            m.caps[stat] = segs
        end
    end
    -- 1.0.0: a target set in the editor for a stat the set had no target for: full value up to it,
    -- nothing after
    for stat, t in pairs(over) do
        if not m.caps[stat] and tonumber(t) then m.caps[stat] = { { to = t, m = 1 }, { m = 0 } } end
    end
    return m
end

function SC.Enabled(set) return not SC.db.disabled[set.key] end

----------------------------------------------------------------------------------------------------
-- Sets (1.0.0): the class's built-in sets plus your own, each with the weight source you picked.
-- SC.class.sets is rebuilt from SC.class.defaultSets; a set keeps the same table between builds,
-- so windows and results that point at it stay valid when you only change a source.
----------------------------------------------------------------------------------------------------
local SET_COLORS = { "ff9a5a", "69ccf0", "a0ff60", "ffd100", "ff70c0", "c0c0c0", "40c0c0", "c080ff", "ff5a5a" }
local built = {}

local function CopyTable(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = CopyTable(v) end
    return c
end
SC.CopyTable = CopyTable

local function ClassToken()
    local _, cls = UnitClass("player")
    return cls
end

function SC.CustomList()
    local cls = ClassToken()
    SC.db.custom[cls] = SC.db.custom[cls] or {}
    return SC.db.custom[cls]
end

-- The weight sources a built-in set offers: its own list, else its built-in weights as one source,
-- plus any extra sources added for that class (ns.ExtraSources).
local function SourcesFor(def)
    if def.sources then return def.sources end
    local list = { { id = "default", name = def.sourceName or SC.class.defaultSourceName or "Built in", url = def.sourceUrl,
                     weights = def.weights, caps = def.caps, baseMin = def.baseMin } }
    local extra = ns.ExtraSources and ns.ExtraSources[ClassToken()]
    for _, src in ipairs(extra and extra[def.key] or {}) do
        local c = CopyTable(src)
        c.caps = c.caps or def.caps
        c.baseMin = c.baseMin or def.baseMin
        if SC.class.conv and not SC.class.conv.rawPrimary then c.conv = c.conv or { rawPrimary = true } end
        list[#list + 1] = c
    end
    return list
end

local function SimFor(def)
    if def.sim then return def.sim end
    local cls = ClassToken()
    local ex = ns.ExtraSims and ns.ExtraSims[cls] and ns.ExtraSims[cls][def.key]
    if ex then return ex end
    local sv = SC.class.simValues and SC.class.simValues[def.key]
    if sv then return { points = sv, stat = sv.stat or "spd", source = SC.class.simSource } end
end

function SC.ActiveSource(set)
    local list = set.sources or {}
    local id = SC.db.source[set.key]
    for _, src in ipairs(list) do if src.id == id then return src end end
    return list[1]
end

local function Resolve(set, def, key)
    for k in pairs(set) do set[k] = nil end
    for k, v in pairs(def) do set[k] = v end
    set.key, set.from = key, def.key
    set.sources = SourcesFor(def)
    local src = SC.ActiveSource(set)
    set.source = src
    set.weights = src and src.weights or def.weights or {}
    set.caps = (src and src.caps) or def.caps
    local bm = CopyTable((src and src.baseMin) or def.baseMin) or {}
    for k, v in pairs(SC.db.baseMinOver[key] or {}) do bm[k] = v end
    set.baseMin = next(bm) and bm or nil
    set.conv = (src and src.conv) or def.conv
    set.sim = SimFor(def)
    return set
end

function SC.BuildSets()
    local cls = SC.class
    cls.defaultSets = cls.defaultSets or cls.sets
    local out, byKey = {}, {}
    for _, def in ipairs(cls.defaultSets) do
        local set = Resolve(built[def.key] or {}, def, def.key)
        built[def.key] = set
        out[#out + 1], byKey[def.key] = set, def
    end
    for i, cu in ipairs(SC.CustomList()) do
        local def = byKey[cu.from] or cls.defaultSets[1]
        local set = Resolve(built[cu.key] or {}, def, cu.key)
        built[cu.key] = set
        set.custom = cu
        set.name, set.short = cu.name, cu.short or cu.name
        set.tag = cu.tag or cu.name:sub(1, 2):upper()
        set.color = cu.color or SET_COLORS[(i - 1) % #SET_COLORS + 1]
        set.aliases, set.pinNames, set.wishlist = nil, nil, nil
        set.notes = ("your set, based on %s"):format(def.name) .. (def.notes and (": " .. def.notes) or "")
        if cu.weapons then set.weapons = cu.weapons end
        if cu.offhand then set.offhand = cu.offhand end
        out[#out + 1] = set
    end
    cls.sets = out
    -- trinket sims, looked up by lower-case item name (Logic.StatsFor)
    for k in pairs(L.simTables) do L.simTables[k] = nil end
    for _, set in ipairs(out) do
        local sm = set.sim
        if sm and sm.points then
            local t = {}
            for name, pts in pairs(sm.points) do
                if type(pts) == "number" then t[name] = { [sm.stat or "spd"] = pts } end
            end
            L.simTables[set.key] = t
        end
    end
    L.simOn = SC.db.trinketSims ~= false
end

-- Called after a change that adds, removes or renames a set, or changes its source.
function SC.Rebuild(structural)
    SC.BuildSets()
    if structural and SC.RebuildUI then SC.RebuildUI() end
    SC.ComputeSoon()
    if SC.OnUpdate then SC.OnUpdate() end
end

-- Picking a source starts from its weights: your edits to that set's weights are cleared.
function SC.SetSource(set, id)
    SC.db.source[set.key] = id
    SC.db.weights[set.key] = nil
    SC.Rebuild(false)
end

function SC.SetTrinketSims(on)
    SC.db.trinketSims = on and true or false
    L.simOn = SC.db.trinketSims
    SC.ComputeSoon()
    if SC.OnUpdate then SC.OnUpdate() end
end

-- Saved weights are kept by set key for the whole account, so a key names one class's set only:
-- your own sets are named after the class (rogue1, rogue2...).
local function NewKey()
    local used = {}
    for _, s in ipairs(SC.class.sets) do used[s.key] = true end
    local base = (ClassToken() or "my"):lower()
    local i = 1
    while used[base .. i] or SC.db.weights[base .. i] do i = i + 1 end
    return base .. i
end

-- A new set of your own, starting as a copy of `from` (weights, source and targets included).
function SC.NewSet(name, from)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil, "give it a name" end
    for _, s in ipairs(SC.class.sets) do
        if s.name:lower() == name:lower() then return nil, "a set with that name exists" end
    end
    from = from or SC.class.sets[1]
    local key = NewKey()
    local list = SC.CustomList()
    list[#list + 1] = { key = key, name = name, from = from.from or from.key, weapons = from.custom and from.custom.weapons or nil }
    SC.db.source[key] = SC.db.source[from.key]
    SC.db.weights[key] = CopyTable(SC.db.weights[from.key])
    SC.db.targets[key] = CopyTable(SC.db.targets[from.key])
    SC.db.baseMinOver[key] = CopyTable(SC.db.baseMinOver[from.key])
    SC.Rebuild(true)
    return key
end

function SC.RenameSet(set, name)
    if not set or not set.custom then return nil, "only your own sets can be renamed" end
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil, "give it a name" end
    set.custom.name, set.custom.short, set.custom.tag = name, nil, nil
    SC.Rebuild(true)
    return true
end

function SC.DeleteSet(set)
    if not set or not set.custom then return nil, "only your own sets can be deleted" end
    local list = SC.CustomList()
    for i, cu in ipairs(list) do if cu.key == set.key then table.remove(list, i); break end end
    SC.db.weights[set.key], SC.db.targets[set.key], SC.db.source[set.key], SC.db.baseMinOver[set.key] = nil, nil, nil, nil
    built[set.key] = nil
    SC.best[set.key] = nil
    SC.Rebuild(true)
    return true
end

----------------------------------------------------------------------------------------------------
-- Item data
----------------------------------------------------------------------------------------------------
local function IsRed(c) return c and c.r and c.r > 0.9 and c.g < 0.3 and c.b < 0.3 end

-- Mining Pick, Blacksmith Hammer, Skinning Knife, Arclight Spanner, Gyromatic Micro-Adjustor,
-- Finkle's Skinner, Zulian Slicer (Classic item IDs; Forever keeps Classic's IDs for old items)
local TOOL_IDS = { [2901] = true, [5956] = true, [7005] = true, [6219] = true, [10498] = true, [12709] = true, [19901] = true }

-- Never marked SELL whatever their stats: Skull of Impending Doom (run-speed off-hand)
local KEEP_IDS = { [4984] = true }

-- Damage procs ("Chance on hit: ... 150 Shadow damage"). One proc's damage comes from the tooltip.
-- How often it fires is not in the tooltip, so, in order of trust:
--   1. a rate you set with /sc proc <per minute>,
--   2. what the combat log showed while you used the weapon (after 10 minutes of swinging and
--      5 procs), as damage per second of swinging,
--   3. a guess of 1 proc per minute.
-- The damage per second is turned into attack power at 14 AP per 1 DPS and added to the item.
local PROC_GUESS_PPM, AP_PER_DPS, PROC_MIN_TIME, PROC_MIN_COUNT = 1, 14, 600, 5
SC.PROC_MIN_TIME = PROC_MIN_TIME
function SC.ProcDps(id, proc)
    local p = SC.char and SC.char.proc and SC.char.proc[id]
    if p and p.ppm then return proc.dmg * p.ppm / 60, "set" end
    if p and (p.t or 0) >= PROC_MIN_TIME and (p.n or 0) >= PROC_MIN_COUNT then return p.dmg / p.t, "measured" end
    return proc.dmg * PROC_GUESS_PPM / 60, "guess"
end

local function ItemData(link)
    if not link then return nil end
    local c = statCache[link]
    if c then return c end
    local id, _, _, equipLoc, icon, classID, subID = C_Item.GetItemInfoInstant(link)
    if not id then return nil end
    if not ((classID == 2 or classID == 4) and L.GEAR_LOCS[equipLoc]) then
        c = { id = id, gear = false, equipLoc = equipLoc }
        statCache[link] = c
        return c
    end
    if not C_Item.IsItemDataCachedByID(id) then
        C_Item.RequestLoadItemDataByID(id)
        SC.pending = true
        return nil
    end
    local data = C_TooltipInfo.GetHyperlink(link)
    if not data or not data.lines or #data.lines < 2 then SC.pending = true; return nil end
    local lines = {}
    for i, ln in ipairs(data.lines) do
        lines[i] = { left = ln.leftText, right = ln.rightText, leftRed = IsRed(ln.leftColor), rightRed = IsRed(ln.rightColor) }
    end
    local prev = goodCache[link]
    if prev and prev.nl > #lines then
        SC.shortReads = (SC.shortReads or 0) + 1
        statCache[link] = prev
        return prev
    end
    local stats, info = L.ParseLines(lines)
    local ok, st = pcall(C_Item.GetItemStats, link)
    if ok and type(st) == "table" then L.MergeItemStats(stats, st) end
    -- Set bonuses. The piece count of each bonus is remembered account-wide, because a bonus you
    -- already have active can be shown without its count. A bonus that is an effect, not stats,
    -- is worth what you set with /sc setvalue (nothing until then).
    local iset = info.set
    if iset and iset.bonuses[1] then
        SC.db.setLib = SC.db.setLib or {}
        SC.db.setValue = SC.db.setValue or {}
        local lib = SC.db.setLib[iset.name] or {}
        SC.db.setLib[iset.name] = lib
        local unnumbered = 0
        for _, b in ipairs(iset.bonuses) do
            if b.n then lib[b.text] = b.n
            else
                unnumbered = unnumbered + 1
                b.n = lib[b.text]
                if not b.n then b.n, b.guess = unnumbered * 2, true end   -- bonuses usually come at 2, 4, 6, 8
            end
            b.ap = SC.db.setValue[iset.name .. "|" .. b.text]
        end
    else
        iset = nil
    end
    local procAp, procHow
    if info.proc then
        local dps
        dps, procHow = SC.ProcDps(id, info.proc)
        procAp = dps * AP_PER_DPS
        stats.ap = (stats.ap or 0) + procAp
    end
    local name, _, quality, _, _, _, _, _, _, _, sellPrice = C_Item.GetItemInfo(link)
    -- Profession tools: fishing poles, the known tool items, and anything whose tooltip gives
    -- fishing / mining / herbalism / skinning skill. Never in a set, never marked SELL.
    local tool = (classID == 2 and subID == 20) or TOOL_IDS[id] or false
    if not tool then
        for i = 2, #lines do
            local t = (lines[i].left or ""):lower()
            if t:find("%d") and (t:find("fishing") or t:find("mining") or t:find("herbalism") or t:find("skinning")) then
                tool = true
                break
            end
        end
    end
    -- Gear with a "Use:" effect is usually kept for what it does (a speed burst, a summon, a
    -- teleport), which the stat model can't see. Such pieces are never marked SELL.
    local hasUse = KEEP_IDS[id] or false
    if not hasUse then
        for i = 2, #lines do
            local t = (lines[i].left or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("^%s+", ""):lower()
            if t:find("^use:") then hasUse = true; break end
        end
    end
    c = {
        id = id, gear = true, link = link, name = name, equipLoc = equipLoc, classID = classID, subID = subID,
        hasUse = hasUse, proc = info.proc, procAp = procAp, procHow = procHow, set = iset,
        lname = name and name:lower(),   -- trinket sims are looked up by name (Logic.StatsFor)
        stats = stats, info = info, quality = quality, sellPrice = sellPrice, icon = icon,
        fishing = classID == 2 and subID == 20, tool = tool, nl = #lines, lines = lines,
        never = info.classBlocked or not SC.CanUse(classID, subID),   -- class-locked, or a kind this class can't use
    }
    statCache[link] = c
    goodCache[link] = c
    return c
end
SC.ItemData = ItemData

-- Read every item again, a few seconds after a moment when readings may have been incomplete
-- (login, talent or skill changes). Sets are only rebuilt if a reading actually changed.
function SC.RereadSoon()
    for _, delay in ipairs({ 6, 25 }) do
        C_Timer.After(delay, function()
            if not SC.active then return end
            wipe(statCache)
            SC.Scan()
        end)
    end
end

-- Wishlists: the published pre-raid lists for each set (Classes/<Class>Wishlist.lua) plus items
-- you add yourself (/sc wish add). Owned wishlist items are never marked SELL.
local WISH_SLOT = {
    INVTYPE_HEAD = "HEAD", INVTYPE_NECK = "NECK", INVTYPE_SHOULDER = "SHOULDER", INVTYPE_CLOAK = "BACK",
    INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST", INVTYPE_WRIST = "WRIST", INVTYPE_HAND = "HANDS",
    INVTYPE_WAIST = "WAIST", INVTYPE_LEGS = "LEGS", INVTYPE_FEET = "FEET", INVTYPE_FINGER = "FINGER", INVTYPE_TRINKET = "TRINKET",
    INVTYPE_WEAPON = "MAINHAND", INVTYPE_WEAPONMAINHAND = "MAINHAND", INVTYPE_2HWEAPON = "MAINHAND",
    INVTYPE_WEAPONOFFHAND = "OFFHAND", INVTYPE_SHIELD = "OFFHAND", INVTYPE_HOLDABLE = "OFFHAND",
    INVTYPE_RANGED = "RANGED", INVTYPE_RANGEDRIGHT = "RANGED", INVTYPE_THROWN = "RANGED",
}
SC.WISH_SLOT = WISH_SLOT

-- Entries for one set, per slot: { name, from, src, tag, mine }. Other faction's items left out.
function SC.Wishlist(setKey)
    local out = {}
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local set
    for _, s in ipairs(SC.class.sets) do if s.key == setKey then set = s end end
    if not set then return out end
    for slot, list in pairs(set.wishlist and set.wishlist.slots or {}) do
        out[slot] = {}
        for _, e in ipairs(list) do
            if not e[5] or not faction or e[5] == faction then
                table.insert(out[slot], { name = e[1], from = e[2], src = e[3], tag = e[4] })
            end
        end
    end
    for id, m in pairs(SC.db.wish[setKey] or {}) do
        local slot = m.slot or "OTHER"
        out[slot] = out[slot] or {}
        table.insert(out[slot], { name = m.name, from = "added by you", tag = "mine", mine = true, id = id })
    end
    return out
end

-- Which sets list this item: { { set, entry }, ... } or nil.
function SC.WishFor(name)
    if not name or not SC.class then return nil end
    local hits
    for _, set in ipairs(SC.class.sets) do
        for _, list in pairs(SC.Wishlist(set.key)) do
            for _, e in ipairs(list) do
                if e.name == name then hits = hits or {}; table.insert(hits, { set = set, entry = e }) end
            end
        end
    end
    return hits
end

-- Owned copies by name, best location first.
function SC.OwnedByName(name)
    local best
    for _, r in ipairs(SC.owned) do
        if r.d and r.d.name == name and (not best or (r.pri or 9) < (best.pri or 9)) then best = r end
    end
    return best
end

----------------------------------------------------------------------------------------------------
-- Scanning
----------------------------------------------------------------------------------------------------
-- Open bank: from the banker events, so it works when a bag addon (Baganator etc.) hides
-- Blizzard's bank window.
SC.bankOpen = false
local BANKER = { [8] = true, [67] = true, [68] = true }   -- Banker, CharacterBanker, AccountBanker
local function BankOpen() return SC.bankOpen or (BankFrame and BankFrame:IsShown()) end
SC.BankOpen = BankOpen

local bankTicker, lastBank
local function StartBankWatch()
    lastBank = nil
    if bankTicker then bankTicker:Cancel() end
    bankTicker = C_Timer.NewTicker(1, function()
        if not BankOpen() then bankTicker:Cancel(); bankTicker = nil; return end
        local sig = SC.BankSignature()
        if sig ~= lastBank then lastBank = sig; SC.QueueScan(0.1) end
        if SC.DecorateBank then SC.DecorateBank() end
        if SC.UpdateBankButton and not SC.bankWinClosed then SC.UpdateBankButton() end
    end)
end

-- The bank's containers, as the bank frame itself finds them, plus the standard tab range.
local function BankBags()
    local list, seen = {}, {}
    local function addType(bankType, acct)
        if C_Bank and C_Bank.FetchPurchasedBankTabIDs and bankType then
            local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, bankType)
            if ok and type(ids) == "table" then
                for _, id in ipairs(ids) do
                    if not seen[id] then seen[id] = true; list[#list + 1] = { id = id, acct = acct } end
                end
            end
        end
    end
    addType(Enum.BankType and Enum.BankType.Character, false)
    addType(Enum.BankType and Enum.BankType.Account, true)
    for id = BANK_FIRST, ACCT_LAST do
        if not seen[id] then seen[id] = true; list[#list + 1] = { id = id, acct = id >= ACCT_FIRST } end
    end
    return list
end
SC.BankBags = BankBags

local function ReadBank()
    local bank = {}
    for _, b in ipairs(BankBags()) do
        local n = C_Container.GetContainerNumSlots(b.id) or 0
        if n > 0 then
            local slots = {}
            for slot = 1, n do
                local info = C_Container.GetContainerItemInfo(b.id, slot)
                if info and info.hyperlink then slots[slot] = info.hyperlink end
            end
            bank[b.id] = { acct = b.acct, slots = slots, n = n }
        end
    end
    for bag, data in pairs(SC.char.bank) do   -- keep tabs that can't be read right now
        if bank[bag] == nil and (C_Container.GetContainerNumSlots(bag) or 0) == 0 then bank[bag] = data end
    end
    SC.char.bank = bank
    SC.char.bankTime = time()
end

----------------------------------------------------------------------------------------------------
-- Banking: each set is marked "keep in my bags" or "keep in the bank" (a checkbox on its tab).
-- At the bank, SetCurator works out which pieces are in the wrong place and moves them when you
-- ask. A piece goes to the bank only if every set it belongs to is a bank set; it comes out if
-- any set it belongs to is a bags set. Equipped gear, gear in no set, and the account bank are
-- never touched.
----------------------------------------------------------------------------------------------------
function SC.Carried(setKey) return SC.char.carry[setKey] ~= false end

-- Trinkets are left alone unless you untick "Ignore trinkets" (SC.char.bankTrinkets = true):
-- which trinket you want on hand depends on the fight, not on the set.
function SC.BankPlan()
    local deposit, withdraw = {}, {}
    for _, r in ipairs(SC.owned) do
        local skip = r.d and r.d.equipLoc == "INVTYPE_TRINKET" and SC.char.bankTrinkets ~= true
        if not skip and r.sets and r.d and r.d.gear and (r.where == "bag" or r.where == "bank") then
            local carried = false
            for key in pairs(r.sets) do if SC.Carried(key) then carried = true break end end
            if r.where == "bag" and not carried then deposit[#deposit + 1] = r
            elseif r.where == "bank" and carried then withdraw[#withdraw + 1] = r end
        end
    end
    return deposit, withdraw
end

local function FreeSlots(bags)
    local free = {}
    for _, bag in ipairs(bags) do
        local ok = true
        if bag >= 1 and bag <= 4 and C_Container.GetContainerNumFreeSlots then
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            if family and family ~= 0 then ok = false end   -- quivers, ammo pouches, profession bags
        end
        if ok then
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                if not C_Container.GetContainerItemInfo(bag, slot) then free[#free + 1] = { bag = bag, slot = slot } end
            end
        end
    end
    return free
end

local moveTicker
function SC.BankMove()
    if moveTicker then return end
    if not BankOpen() then Print("open your bank first."); return end
    if InCombatLockdown() then Print("not in combat."); return end
    local deposit, withdraw = SC.BankPlan()
    if #deposit + #withdraw == 0 then Print("nothing to move: your set gear is already where you want it."); return end
    local bankBags, playerBags = {}, { 0, 1, 2, 3, 4 }
    for _, b in ipairs(BankBags()) do
        if not b.acct and (C_Container.GetContainerNumSlots(b.id) or 0) > 0 then bankBags[#bankBags + 1] = b.id end
    end
    -- withdrawals first: they free bank slots for the deposits
    local queue = {}
    for _, r in ipairs(withdraw) do queue[#queue + 1] = { r = r, to = playerBags, what = "out" } end
    for _, r in ipairs(deposit) do queue[#queue + 1] = { r = r, to = bankBags, what = "in" } end
    local moved, skipped, i = { ["in"] = 0, out = 0 }, 0, 0
    local function finish(why)
        if moveTicker then moveTicker:Cancel(); moveTicker = nil end
        Print(("moved %d to the bank and %d to your bags%s%s"):format(moved["in"], moved.out,
            skipped > 0 and (", " .. skipped .. " left where they were (no free slot, or the item was busy)") or "",
            why and (". Stopped: " .. why) or "."))
        SC.QueueScan(0.5, true)
        if SC.UpdateBankButton then SC.UpdateBankButton() end
    end
    moveTicker = C_Timer.NewTicker(0.4, function()
        if not BankOpen() then return finish("the bank was closed") end
        if InCombatLockdown() then return finish("you entered combat") end
        if CursorHasItem and CursorHasItem() then return end   -- the last move hasn't landed yet
        i = i + 1
        local m = queue[i]
        if not m then return finish() end
        local r = m.r
        local info = C_Container.GetContainerItemInfo(r.bag, r.slot)
        local free = FreeSlots(m.to)[1]
        if not info or info.hyperlink ~= r.link or info.isLocked or not free then skipped = skipped + 1; return end
        ClearCursor()
        C_Container.PickupContainerItem(r.bag, r.slot)
        C_Container.PickupContainerItem(free.bag, free.slot)
        if CursorHasItem and CursorHasItem() then ClearCursor(); skipped = skipped + 1 else moved[m.what] = moved[m.what] + 1 end
    end)
end

-- Quick fingerprint of what the open bank holds, to notice changes without a full rebuild.
function SC.BankSignature()
    local parts = {}
    for _, b in ipairs(BankBags()) do
        for slot = 1, C_Container.GetContainerNumSlots(b.id) or 0 do
            local link = C_Container.GetContainerItemLink(b.id, slot)
            if link then parts[#parts + 1] = b.id .. ":" .. slot .. "=" .. link end
        end
    end
    return table.concat(parts, ";")
end

local lastSig
local ScanInner
function SC.Scan(force)
    local t0 = debugprofilestop and debugprofilestop()
    ScanInner(force)
    if t0 then SC.Timed("scan", debugprofilestop() - t0) end
end
function ScanInner(force)
    local owned, byLoc, sig = {}, {}, {}
    SC.pending = false
    -- A record keeps its identity when its item moves: the same Lua table is reused, so the set
    -- results on it (and every reference to it from the built sets) stay valid. Only the location
    -- is updated. Results are recalculated only when the gear you own changes.
    local oldByLink = {}
    for _, r in ipairs(SC.owned) do
        local t = oldByLink[r.link]
        if not t then t = {}; oldByLink[r.link] = t end
        t[#t + 1] = r
    end
    local incoming = {}
    local function addRec(n) incoming[#incoming + 1] = n end
    for inv = 1, 18 do
        if inv ~= 4 then
            local link = GetInventoryItemLink("player", inv)
            if link then addRec({ where = "equip", inv = inv, link = link, key = "e:" .. inv }) end
        end
    end
    for bag = BAG_FIRST, BAG_LAST do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.hyperlink then
                addRec({ where = "bag", bag = bag, slot = slot, link = info.hyperlink, key = "b:" .. bag .. ":" .. slot })
            end
        end
    end
    if BankOpen() then ReadBank() end
    for bag, data in pairs(SC.char.bank) do
        if type(data) == "table" and data.slots then
            for slot, link in pairs(data.slots) do
                addRec({ where = data.acct and "acct" or "bank", bag = bag, slot = slot, link = link,
                         key = "b:" .. bag .. ":" .. slot })
            end
        end
    end
    -- Match each item found to its old record: same place first, then same kind of place
    -- (equipped / bags / bank), then any copy of that item. Whatever is left is new.
    local match = {}
    local function take(n, test)
        local t = oldByLink[n.link]
        if not t then return end
        for i, o in ipairs(t) do
            if test(o, n) then return table.remove(t, i) end
        end
    end
    local tests = {
        function(o, n) return o.key == n.key end,
        function(o, n) return o.where == n.where end,
        function() return true end,
    }
    for _, test in ipairs(tests) do
        for i, n in ipairs(incoming) do
            if not match[i] then match[i] = take(n, test) end
        end
    end
    local now, fresh = GetTime(), false
    for i, n in ipairs(incoming) do
        local r = match[i]
        if r then
            r.where, r.bag, r.slot, r.inv, r.key = n.where, n.bag, n.slot, n.inv, n.key
        else
            r = n
            r.seen = now
        end
        -- The game can hand out an incomplete tooltip for an item it has only just seen. So for the
        -- first 20 seconds a record exists, its item is read again on every pass instead of trusting
        -- the first reading; if the reading changes, the signature changes and the sets are redone.
        if r.seen and now - r.seen < 20 then
            statCache[r.link] = nil
            fresh = true
        end
        r.d = ItemData(r.link) or r.d   -- keep what we knew if the game can't answer right now
        r.pri = PRI[r.where]
        owned[#owned + 1] = r
        byLoc[r.key] = r
        if not r.d or r.d.gear then sig[#sig + 1] = r.link .. ":" .. (r.d and (r.d.nl or 0) or "?") end
    end
    if fresh and not SC.recheck then   -- look once more after the game has had time to load the item
        SC.recheck = true
        C_Timer.After(4, function() SC.recheck = false; if SC.active then SC.Scan() end end)
    end
    SC.owned, SC.byLoc = owned, byLoc
    table.sort(sig)
    local s = table.concat(sig, "\n")
    SC.scans = (SC.scans or 0) + 1
    if force or s ~= lastSig then
        lastSig = s
        SC.ComputeSoon()
    else
        -- Same gear, possibly in different places: nothing to recalculate. SELL depends on where
        -- an item is (equipped, bags, account bank), so refresh just that and redraw.
        SC.MarkSell()
        if SC.OnUpdate then SC.OnUpdate() end
    end
end

-- Can this class ever use this kind of item? A class file can list what it may use (priests:
-- cloth, staves, maces, daggers, wands). Without a list (warriors), everything but wands counts,
-- as before.
function SC.CanUse(classID, subID)
    local u = SC.class and SC.class.usable
    if u then
        local list = u[classID]
        if list == nil then return true end
        return list[subID] == true
    end
    return not (classID == 2 and subID == 19)
end

local function CanDW()
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, 674)   -- Dual Wield
        if ok then return known end
    end
    return true
end

-- Hit and defense you have without gear (talents, race, trinkets), so caps are judged on real totals.
-- The game can refuse these readings, or hand back values an addon may not do sums with, while
-- you are in a battleground or a dungeon. A reading like that is thrown away and the last good
-- one (saved per character) is used instead.
local function SafeNumber(f, ...)
    if not f then return nil end
    local ok, a, b = pcall(f, ...)
    if not ok or type(a) ~= "number" then return nil end
    if issecretvalue and (issecretvalue(a) or (b ~= nil and issecretvalue(b))) then return nil end
    if b ~= nil and type(b) ~= "number" then b = nil end
    return a, b
end
-- /sc base values. Warriors keep the account-wide table they always used; other classes get their
-- own, so a warrior's manual hit never lands on a priest.
function SC.ManualBase()
    if SC.class and ClassToken() ~= "WARRIOR" then
        SC.db.baseByClass = SC.db.baseByClass or {}
        local _, cls = UnitClass("player")
        SC.db.baseByClass[cls] = SC.db.baseByClass[cls] or {}
        return SC.db.baseByClass[cls]
    end
    return SC.db.base
end

function SC.Base()
    local gearHit, gearDef = 0, 0
    for _, r in ipairs(SC.owned) do
        if r.where == "equip" and r.d and r.d.gear then
            gearHit = gearHit + (r.d.stats.hit or 0) + (SC.class.caster and (r.d.stats.spellHit or 0) or 0)
            gearDef = gearDef + (r.d.stats.def or 0)
        end
    end
    local last = SC.char.lastBase
    local hitMod = GetHitModifier and SafeNumber(GetHitModifier)
    if SC.class.caster and GetSpellHitModifier then
        -- casters: the spell hit reading if it is higher (talents like Shadow Focus may show there)
        local sp = SafeNumber(GetSpellHitModifier)
        if sp and (not hitMod or sp > hitMod) then hitMod = sp end
    end
    local hitRating = (GetCombatRatingBonus and CR_HIT_MELEE) and SafeNumber(GetCombatRatingBonus, CR_HIT_MELEE)
    local level = SafeNumber(UnitLevel, "player")
    local defBase, defMod
    if UnitDefenseSkill then defBase, defMod = SafeNumber(UnitDefenseSkill, "player") end
    local readable = level ~= nil and (not GetHitModifier or hitMod ~= nil)
        and (not (GetCombatRatingBonus and CR_HIT_MELEE) or hitRating ~= nil)
        and (not UnitDefenseSkill or defBase ~= nil)
    local base
    if readable then
        local hit = (hitMod or 0) + (hitRating or 0)
        local def = defBase and (defBase + (defMod or 0)) or level * 5
        base = { hit = math.max(0, hit - gearHit), def = def - gearDef }
        SC.char.lastBase = { hit = base.hit, def = base.def }
    elseif last then
        base = { hit = last.hit, def = last.def }
        SC.baseFallbacks = (SC.baseFallbacks or 0) + 1
    else
        error("character sheet not readable right now, and no earlier reading saved")
    end
    local man = SC.ManualBase()
    return { hit = man.hit or base.hit, def = man.def or base.def,
             manual = { hit = man.hit ~= nil, def = man.def ~= nil } }
end

function SC.Ctx()
    return { conv = SC.class.conv, base = SC.Base(), canDW = CanDW() }
end

function SC.Opts()
    local pins = SC.char.pins
    -- a set can come with items pinned by name; /sc unpin stores false, which overrides that
    local byName = {}
    for _, set in ipairs(SC.class.sets) do
        if set.pinNames then
            byName[set.key] = {}
            for _, n in ipairs(set.pinNames) do byName[set.key][n:lower()] = true end
        end
    end
    return {
        bonus = function(r, setKey)
            local mine = pins[setKey] and pins[setKey][r.d.id]
            if mine then return 1e6 end
            if mine == nil and byName[setKey] and r.d.name and byName[setKey][r.d.name:lower()] then return 1e6 end
            return 0
        end,
    }
end

----------------------------------------------------------------------------------------------------
-- Building the sets
--   rec.sets[key]   = "solid" (best under every weight variation) or "close" (best, but not always)
--   rec.backup[key] = not the pick, but wins under some variations; kept, never marked SELL
--   rec.later[key]  = would be in the set once you can use it
----------------------------------------------------------------------------------------------------
-- Everything is worked out first and only then written onto the items. If anything fails part
-- way (it has: the game refusing a character-sheet reading inside a battleground or dungeon), the
-- previous results stay exactly as they were, and it is tried again a little later.
local function ComputeInner(pause)
    local pool, future, isFuture = {}, {}, {}
    for _, r in ipairs(SC.owned) do
        local d = r.d
        if d and d.gear and not d.never and not d.tool then
            if d.info.level or d.info.skill then
                isFuture[r] = true
                future[#future + 1] = r
            else
                pool[#pool + 1] = r
            end
        end
    end
    local ctx, opts = SC.Ctx(), SC.Opts()
    opts.pause = pause
    local best, samples = {}, {}
    local sets, backup, later = {}, {}, {}
    for _, raw in ipairs(SC.class.sets) do
        if SC.Enabled(raw) then
            local set, w = SC.SetModel(raw), SC.Weights(raw)
            local res = L.Optimize(set, w, pool, ctx, opts)
            best[set.key] = res
            local count = {}
            local sres = {}
            local o = { bonus = opts.bonus, start = res.slots, onlySets = res.nearSets or {}, altStarts = res.altSlots, pause = pause }
            for i, sw in ipairs(L.SampleWeights(set, w)) do
                local r2 = L.Optimize(set, sw, pool, ctx, o)
                sres[i] = { w = sw, res = r2 }
                for _, r in pairs(r2.slots) do count[r] = (count[r] or 0) + 1 end
            end
            samples[set.key] = sres
            for _, r in pairs(res.slots) do
                sets[r] = sets[r] or {}
                sets[r][set.key] = (count[r] or 0) >= #sres and "solid" or "close"
            end
            for r, n in pairs(count) do
                if not (sets[r] and sets[r][set.key]) and n >= 2 then
                    backup[r] = backup[r] or {}
                    backup[r][set.key] = true
                end
            end
            if #future > 0 then
                local all = {}
                for _, r in ipairs(pool) do all[#all + 1] = r end
                for _, r in ipairs(future) do all[#all + 1] = r end
                local res2 = L.Optimize(set, w, all, ctx, { bonus = opts.bonus, start = res.slots, onlySets = res.nearSets or {}, altStarts = res.altSlots, pause = pause })
                for _, r in pairs(res2.slots) do
                    if isFuture[r] then later[r] = later[r] or {}; later[r][set.key] = true end
                end
            end
        end
    end
    -- nothing failed: hand back the step that writes the results
    return function()
        for _, r in ipairs(SC.owned) do
            r.sets, r.backup, r.later, r.future = sets[r], backup[r], later[r], isFuture[r] or nil
            r.sell = nil
            r.done = true
        end
        SC.pool, SC.ctx, SC.best, SC.samples = pool, ctx, best, samples
    end
end

local retryQueued = false
local gen, syncGen, running = 0, 0, false
local function Finish(ok, res)
    if not ok then
        SC.computeErr = tostring(res)
        SC.computeFails = (SC.computeFails or 0) + 1
        SC.computeStale = true   -- until it succeeds, nothing new gets a SELL mark
        if not retryQueued then
            retryQueued = true
            C_Timer.After(20, function()
                retryQueued = false
                if SC.active then SC.ComputeSoon() end
            end)
        end
        if SC.OnUpdate then SC.OnUpdate() end
        return
    end
    res()
    SC.computeStale = nil
    SC.computes = (SC.computes or 0) + 1
    local used, now = SC.char.used, time()
    for _, r in ipairs(SC.owned) do
        local d = r.d
        if d and d.gear then
            -- first run of this version: every blue or better piece you own counts as used now
            if r.sets or r.backup or (SC.char.seedUsed and (d.quality or 0) >= 3) then used[d.id] = now end
        end
    end
    SC.char.seedUsed = nil
    SC.MarkSell()
    wipe(evalCache)
    if SC.OnUpdate then SC.OnUpdate() end
end

-- All at once. For commands, where the answer is printed straight after.
function SC.Compute()
    gen = gen + 1
    syncGen = gen
    local t0 = debugprofilestop and debugprofilestop()
    local ok, res = pcall(ComputeInner)
    if t0 then SC.Timed("recalculate", debugprofilestop() - t0) end
    Finish(ok, res)
end

-- A little each frame. Working out every set takes long enough to freeze the game when done in
-- one go, so after a gear change it runs in slices of a few milliseconds. Until it finishes the
-- previous results stay exactly as they were; if your gear changes again meanwhile, it starts over.
SC.SLICE_MS = 6
function SC.ComputeSoon()
    if not (debugprofilestop and coroutine and coroutine.create) then return SC.Compute() end
    gen = gen + 1
    SC.computing = true
    if running then return end
    running = true
    local co, g, spent, frameStart
    local function pause()
        if debugprofilestop() - frameStart > SC.SLICE_MS then coroutine.yield() end
    end
    local function step()
        if not SC.active or gen == syncGen then   -- a command already recalculated everything
            running, SC.computing = false, nil
            return
        end
        if not co or g ~= gen then g, spent, co = gen, 0, coroutine.create(ComputeInner) end
        frameStart = debugprofilestop()
        local ok, res = coroutine.resume(co, pause)
        local took = debugprofilestop() - frameStart
        spent = spent + took
        SC.Timed("recalculate slice", took)
        if coroutine.status(co) ~= "dead" then C_Timer.After(0, step); return end
        co = nil
        if g ~= gen then C_Timer.After(0, step); return end   -- gear changed meanwhile: again
        running, SC.computing = false, nil
        SC.Timed("recalculate", spent)
        Finish(ok, res)
    end
    C_Timer.After(0, step)
end

-- r.sell: "vendor" (sells to a vendor), "junk" (no vendor price), "acct" (account bank: unused by
-- this warrior, but it may be another character's)
SC.USED_KEEP = 7 * 86400
function SC.MarkSell()
    local keep = SC.char.keep
    for _, r in ipairs(SC.owned) do
        local d = r.d
        r.sell = nil
        -- Trinkets are never marked: many are kept for what they do, which stats can't show.
        -- An enchant on the piece means you chose to invest in it: never mark it.
        local enchant = tonumber((r.link or ""):match("item:%d+:(%d+)")) or 0
        r.enchanted = enchant > 0 or nil
        local last = d and SC.char.used[d.id]
        r.recent = (last and time() - last < SC.USED_KEEP) and last or nil
        if d and d.gear and not d.tool and not d.hasUse and not r.enchanted and not r.recent
            and not SC.computeStale
            and (r.done or not SC.computing)   -- not judged yet: the sets are still being worked out
            and d.equipLoc ~= "INVTYPE_TRINKET" and r.where ~= "equip"
            and not r.sets and not r.backup
            and not r.later and not keep[d.id] and d.id ~= 16309   -- Drakefire Amulet: the key to Onyxia's Lair
            and not SC.WishFor(d.name) then
            if r.where == "acct" then r.sell = "acct"
            elseif (d.sellPrice or 0) > 0 then r.sell = "vendor"
            else r.sell = "junk" end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- An item you don't own (loot, quest reward, link, AH).
-- Returns { { set, pct, slot, pushed, later, solid, samplePct = { ... } }, ... } or nil if not loaded.
----------------------------------------------------------------------------------------------------
-- full = also work out every weight variation for items that are not an upgrade (quest reward
-- picks compare rewards with each other and need that). Tooltips and loot alerts don't: an item
-- that isn't an upgrade is done after one run per set instead of nine.
SC.timing = {}
function SC.Timed(what, ms)
    local t = SC.timing[what]
    if not t then t = { n = 0, total = 0, worst = 0 }; SC.timing[what] = t end
    t.n, t.total, t.last = t.n + 1, t.total + ms, ms
    if ms > t.worst then t.worst = ms end
end

function SC.Evaluate(link, full)
    local cacheKey = full and (link .. "\1full") or link
    local cached = evalCache[cacheKey] or evalCache[link .. "\1full"]
    if cached then return cached end
    local t0 = debugprofilestop and debugprofilestop()
    local d = ItemData(link)
    if not d then return nil end
    local out = {}
    if not d.gear or d.never or d.tool or not SC.pool then evalCache[cacheKey] = out; return out end
    local rec = { d = d, pri = 4, hypothetical = true }
    local opts = SC.Opts()
    for _, raw in ipairs(SC.class.sets) do
        local base = SC.best[raw.key]
        if base then
            local set, w = SC.SetModel(raw), SC.Weights(raw)
            local gain, pct, slot, pushed = L.Gain(set, w, SC.pool, rec, SC.ctx, opts, base)
            local samplePct, wins = {}, 0
            local isUp = slot and gain > 0.01
            for i, s in ipairs((full or isUp) and SC.samples[raw.key] or {}) do
                local _, p = L.Gain(set, s.w, SC.pool, rec, SC.ctx, opts, s.res)
                samplePct[i] = p
                if p > 0.05 then wins = wins + 1 end
            end
            if slot and gain > 0.01 then
                out[#out + 1] = { set = raw, pct = pct, slot = slot, pushed = pushed,
                                  later = d.info.level or d.info.skill, solid = wins == #samplePct,
                                  samplePct = samplePct }
            else
                out[#out + 1] = { set = raw, pct = 0, samplePct = samplePct, none = true }
            end
        end
    end
    evalCache[cacheKey] = out
    if t0 then SC.Timed("evaluate", debugprofilestop() - t0) end
    return out
end

-- Upgrades only.
local function Upgrades(ev)
    local u = {}
    for _, e in ipairs(ev) do if not e.none then u[#u + 1] = e end end
    table.sort(u, function(a, b) return a.pct > b.pct end)
    return u
end
SC.Upgrades = Upgrades

----------------------------------------------------------------------------------------------------
-- Quest reward choice: the biggest gain in any set, as a share of that set. If nothing is an
-- upgrade, the one that sells for the most.
-- Returns index, reason, solid (or nil if item data isn't loaded yet).
----------------------------------------------------------------------------------------------------
function SC.QuestPick(links)
    local evs, n = {}, 0
    for i, link in pairs(links) do
        n = math.max(n, i)
        local ev = SC.Evaluate(link, true)
        if not ev then return nil end
        evs[i] = ev
    end
    local function bestOf(ev, sample)
        local b, bs = 0, nil
        for _, e in ipairs(ev) do
            local p = sample and (e.samplePct[sample] or 0) or e.pct
            if p > b then b, bs = p, e.set end
        end
        return b, bs
    end
    local pick, pickPct, pickSet
    for i = 1, n do
        if evs[i] then
            local p, s = bestOf(evs[i])
            if p > 0.05 and (not pickPct or p > pickPct) then pick, pickPct, pickSet = i, p, s end
        end
    end
    if pick then
        local agree, total = 0, L.SAMPLES
        for j = 1, total do
            local bi, bp = nil, 0
            for i = 1, n do
                if evs[i] then
                    local p = bestOf(evs[i], j)
                    if p > bp then bi, bp = i, p end
                end
            end
            if bi == pick then agree = agree + 1 end
        end
        local solid = agree == total
        return pick, ("%s +%.1f%%%s"):format(SetColor(pickSet), pickPct, solid and "" or ", close call"), solid
    end
    local best, bestPrice = nil, -1
    for i = 1, n do
        local link = links[i]
        if link then
            local _, _, _, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(link)
            if (price or 0) > bestPrice then best, bestPrice = i, price or 0 end
        end
    end
    if best and bestPrice > 0 then return best, "no upgrades, sells for the most", true end
    return nil, "no upgrades", true
end

----------------------------------------------------------------------------------------------------
-- Tooltip
----------------------------------------------------------------------------------------------------
local function RecFromOwner(tt, link)
    local owner = tt:GetOwner()
    if owner then
        local key
        if owner.GetBankTabID and owner.GetContainerSlotID then
            local ok, bag, slot = pcall(function() return owner:GetBankTabID(), owner:GetContainerSlotID() end)
            if ok and bag and slot then key = "b:" .. bag .. ":" .. slot end
        elseif owner.GetBagID then
            local ok, bag = pcall(owner.GetBagID, owner)
            if ok and bag then key = "b:" .. bag .. ":" .. owner:GetID() end
        else
            local name = owner.GetName and owner:GetName()
            if name and name:find("^Character.+Slot$") then key = "e:" .. owner:GetID() end
        end
        local r = key and SC.byLoc[key]
        if r and r.link == link then return r end
    end
    local found
    for _, r in ipairs(SC.owned) do
        if r.link == link then
            if r.sets then return r end
            found = found or r
        end
    end
    if found then return found end
    -- The same item can carry a slightly different link in a tooltip than in the bag. Fall back to
    -- the item ID so an owned item is never treated as a stranger.
    local id = C_Item.GetItemInfoInstant(link)
    if id then
        for _, r in ipairs(SC.owned) do
            if r.d and r.d.id == id then
                if r.sets then return r end
                found = found or r
            end
        end
    end
    return found
end

local function SetList(map, withConfidence)
    local parts = {}
    for _, set in ipairs(SC.class.sets) do
        local v = map[set.key]
        if v then
            parts[#parts + 1] = SetColor(set) .. ((withConfidence and v == "close") and " |cffaaaaaa(close call)|r" or "")
        end
    end
    return table.concat(parts, ", ")
end

local function Money(c)
    if not c or c <= 0 then return nil end
    return GetCoinTextureString and GetCoinTextureString(c) or (math.floor(c / 10000) .. "g")
end

local function GuideLine(tt, d)
    local hits = SC.WishFor(d.name)
    if not hits then return end
    local parts = {}
    for _, h in ipairs(hits) do
        local e = h.entry
        local src = e.src and SC.class.wishSources[e.src]
        local who = e.mine and "yours" or (e.tag == "BiS" and "BiS" or e.tag == "alt" and "alt" or "pick")
            .. (src and (", " .. src.name:match("^([^:]+)")) or "")
        parts[#parts + 1] = SetColor(h.set) .. " (" .. who .. ")"
    end
    tt:AddLine("SetCurator: on your wishlist for " .. table.concat(parts, ", "), 0.6, 0.8, 1, true)
end

-- For a piece that isn't the pick anywhere: how it was read, and what each set uses in its slot.
-- This is what to screenshot when a result looks wrong.
function SC.InsteadLines(tt, d)
    local parts = {}
    for k, v in pairs(d.stats or {}) do
        if type(v) == "number" and v ~= 0 then parts[#parts + 1] = k .. " " .. (v % 1 == 0 and v or ("%.1f"):format(v)) end
    end
    table.sort(parts)
    tt:AddLine("  read as: " .. (#parts > 0 and table.concat(parts, ", ") or "no stats"), 0.6, 0.6, 0.6, true)
    local slot = SC.WISH_SLOT[d.equipLoc]
    local by, order = {}, {}
    for _, raw in ipairs(SC.class.sets) do
        local res = SC.best[raw.key]
        if res then
            local found = false
            for _, pick in pairs(res.slots) do
                if SC.WISH_SLOT[pick.d.equipLoc] == slot and pick.d.id ~= d.id then
                    found = true
                    local name = pick.d.name or "?"
                    if not by[name] then by[name] = {}; order[#order + 1] = name end
                    table.insert(by[name], raw.short or raw.name)
                end
            end
            if not found then
                if not by["nothing"] then by["nothing"] = {}; order[#order + 1] = "nothing" end
                table.insert(by["nothing"], raw.short or raw.name)
            end
        end
    end
    for i, name in ipairs(order) do
        if i > 4 then break end
        tt:AddLine(("  %s use%s %s"):format(table.concat(by[name], ", "), #by[name] == 1 and "s" or "", name), 0.6, 0.6, 0.6, true)
    end
end

local function AddEvalLines(tt, link)
    local d = ItemData(link)
    if not d or not d.gear then return end
    if d.never then tt:AddLine("SetCurator: warriors can't use this", 0.6, 0.6, 0.6); return end
    if d.tool then tt:AddLine("SetCurator: profession tool, not judged", 0.6, 0.6, 0.6); return end
    local ev = SC.Evaluate(link)
    if not ev then return end
    local up = Upgrades(ev)
    if #up == 0 then
        tt:AddLine("SetCurator: not an upgrade for any set", 0.6, 0.6, 0.6)
    else
        for _, e in ipairs(up) do
            local was = e.pushed and e.pushed.d and e.pushed.d.name or "empty slot"
            tt:AddLine(("SetCurator: %s |cff40ff40+%.1f%%|r over %s%s%s"):format(
                SetColor(e.set), e.pct, was, e.solid and "" or " |cffaaaaaa(close call)|r",
                e.later and " |cffaaaaaa(once you can use it)|r" or ""), 1, 1, 1, true)
        end
    end
    GuideLine(tt, d)
end

SC.tipStats = { calls = 0, shown = 0 }
local function OnItemTooltipInner(tt, data)
    if not SC.active or not tt or not tt.AddLine then return end
    -- Skip the side-by-side "Equipped" comparison tooltips; take any other tooltip, including ones
    -- that bag and tooltip addons create themselves.
    local name = tt.GetName and tt:GetName()
    if name and name:find("^ShoppingTooltip") then return end
    if tt.IsEmbedded or (tt.GetParent and tt:GetParent() and tt:GetParent().IsEmbedded) then return end
    local link
    if tt.GetItem then
        local ok, _, l = pcall(tt.GetItem, tt)
        if ok then link = l end
    end
    if not link and data then
        link = data.hyperlink
        if not link and data.id then
            local _, l = C_Item.GetItemInfo(data.id)
            link = l
        end
    end
    if not link then SC.tipStats.noLink = (SC.tipStats.noLink or 0) + 1; return end
    SC.tipStats.shown = SC.tipStats.shown + 1
    local r = RecFromOwner(tt, link)
    if not r then AddEvalLines(tt, link); return end
    local d = r.d
    if not d then tt:AddLine("SetCurator: reading this item...", 0.6, 0.6, 0.6); return end
    if not d.gear then return end
    if not r.done then tt:AddLine("SetCurator: working out your sets...", 0.6, 0.6, 0.6); return end
    if r.sets then tt:AddLine("SetCurator: best for " .. SetList(r.sets, true), 1, 1, 1, true) end
    if r.backup then tt:AddLine("SetCurator: backup for " .. SetList(r.backup) .. " (close to the pick)", 0.8, 0.8, 0.8, true) end
    if r.later then tt:AddLine("SetCurator: upgrade once you can use it for " .. SetList(r.later), 0.8, 0.8, 0.8, true) end
    if not r.sets then SC.InsteadLines(tt, d) end
    if r.sell == "acct" then
        local price = Money(d.sellPrice)
        tt:AddLine("SetCurator: no warrior set uses this. Sell it unless another character wants it"
            .. (price and (" (vendor " .. price .. ")") or ""), 1, 0.6, 0.2, true)
    elseif r.sell == "vendor" then
        tt:AddLine("SetCurator: not in any set, sell it (vendor " .. Money(d.sellPrice) .. ")", 1, 0.3, 0.3, true)
    elseif r.sell == "junk" then
        tt:AddLine("SetCurator: not in any set, and no vendor price. Disenchant or destroy it", 0.7, 0.7, 0.7, true)
    elseif d.tool then
        tt:AddLine("SetCurator: profession tool, never marked for sale", 0.6, 0.6, 0.6)
    elseif SC.char.keep[d.id] and not r.sets then
        tt:AddLine("SetCurator: kept (/sc keep)", 0.6, 0.6, 0.6)
    elseif r.recent and not r.sets and not r.backup and not r.later and r.where ~= "equip" then
        local days = math.floor((time() - r.recent) / 86400)
        tt:AddLine(("SetCurator: not in a set right now, but it was %s. Not marked for sale for a week after its last use."):format(
            days < 1 and "earlier today" or (days .. (days == 1 and " day ago" or " days ago"))), 0.6, 0.8, 1, true)
    elseif r.where == "equip" and not r.sets then
        tt:AddLine("SetCurator: equipped, but not the pick for any set", 1, 0.6, 0.2, true)
    elseif r.enchanted and not r.sets and not r.backup and not r.later then
        tt:AddLine("SetCurator: not the pick for a set, kept because it's enchanted. /sc why shows what was picked over it; /sc pin <set> forces it in.", 0.6, 0.8, 1, true)
    elseif d.hasUse and not r.sets and not r.backup and not r.later then
        tt:AddLine("SetCurator: not in a set, kept for its Use effect (never marked for sale)", 0.6, 0.6, 0.6, true)
    elseif d.equipLoc == "INVTYPE_TRINKET" and not r.sets and not r.backup and not r.later then
        tt:AddLine("SetCurator: not in a set (trinkets are never marked for sale)", 0.6, 0.6, 0.6)
    elseif not r.sets and not r.backup and not r.later then
        tt:AddLine("SetCurator: not in a set, kept (wishlist)", 0.6, 0.6, 0.6)
    end
    GuideLine(tt, d)
end

local function OnItemTooltip(tt, data)
    SC.tipStats.calls = SC.tipStats.calls + 1
    local t0 = debugprofilestop and debugprofilestop()
    local ok, err = pcall(OnItemTooltipInner, tt, data)
    if t0 then SC.Timed("tooltip", debugprofilestop() - t0) end
    if not ok then SC.tipStats.err = tostring(err) end
end

----------------------------------------------------------------------------------------------------
-- Loot alerts and quest reward picks
----------------------------------------------------------------------------------------------------
local lastAlert = {}
local function Alert(link, prefix, retries)
    if not SC.db.alerts or not link then return end
    local ev = SC.Evaluate(link)
    if not ev then
        if (retries or 0) < 3 then C_Timer.After(1, function() Alert(link, prefix, (retries or 0) + 1) end) end
        return
    end
    local up = Upgrades(ev)
    if #up == 0 then return end
    local now = GetTime()
    if lastAlert[link] and now - lastAlert[link] < 30 then return end
    lastAlert[link] = now
    local parts = {}
    for _, e in ipairs(up) do
        parts[#parts + 1] = ("%s +%.1f%%%s"):format(SetColor(e.set), e.pct, e.solid and "" or " (close)")
    end
    Print((prefix or "") .. link .. " is an upgrade: " .. table.concat(parts, ", ")
        .. (up[1].later and " |cffaaaaaa(once you can use it)|r" or ""))
end

local function LootAlerts()
    for i = 1, GetNumLootItems() do Alert(GetLootSlotLink(i)) end
end

-- Quest window: find the choice buttons, work out the pick, mark it.
local function QuestChoiceButtons()
    local rf = QuestInfoFrame and QuestInfoFrame.rewardsFrame
    if not rf or not rf.RewardButtons or not rf:IsShown() then return nil end
    local list, links = {}, {}
    local fromLog = QuestInfoFrame.questLog
    for _, b in ipairs(rf.RewardButtons) do
        if b:IsShown() and b.type == "choice" and b.objectType == "item" then
            local i = b:GetID()
            local link = fromLog and GetQuestLogItemLink and GetQuestLogItemLink("choice", i) or GetQuestItemLink("choice", i)
            if link then list[i], links[i] = b, link end
        end
    end
    return list, links
end

function SC.MarkQuestChoices(retries)
    if SC.QuestUI then SC.QuestUI.Clear() end
    if not SC.active then return end
    local buttons, links = QuestChoiceButtons()
    if not buttons or not next(links) then return end
    local pick, reason = SC.QuestPick(links)
    if pick == nil and reason == nil then
        if (retries or 0) < 4 then C_Timer.After(0.5, function() SC.MarkQuestChoices((retries or 0) + 1) end) end
        return
    end
    if pick and buttons[pick] and SC.QuestUI then SC.QuestUI.Mark(buttons[pick], reason) end
    if pick and not QuestInfoFrame.questLog and SC.db.alerts then
        -- The quest window announces itself more than once (the event, then the frame drawing), so
        -- say each pick only once.
        local msg = ("pick reward %d: %s (%s)"):format(pick, links[pick], reason)
        local now = GetTime()
        if msg ~= SC.lastPickMsg or now - (SC.lastPickTime or 0) > 10 then
            SC.lastPickMsg, SC.lastPickTime = msg, now
            Print(msg)
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Equip a set from what you're carrying
----------------------------------------------------------------------------------------------------
function SC.EquipSet(key)
    local raw
    for _, s in ipairs(SC.class.sets) do if s.key == key then raw = s end end
    local full = SC.best[key]
    if not raw or not full then Print("unknown or switched-off set: " .. tostring(key)); return end
    if InCombatLockdown() then Print("can't change gear in combat."); return end
    if CursorHasItem() then ClearCursor() end
    local set = SC.SetModel(raw)

    local carried = {}
    for _, r in ipairs(SC.pool) do
        if r.where == "equip" or r.where == "bag" then carried[#carried + 1] = r end
    end
    local res = L.Optimize(set, SC.Weights(raw), carried, SC.ctx, SC.Opts())
    local banked = {}
    for _, r in pairs(full.slots) do
        if r.where == "bank" or r.where == "acct" then banked[#banked + 1] = r.link end
    end

    local target = {}
    for _, s in ipairs(L.SLOTS) do target[s.key] = res.slots[s.key] end
    local a, b = target.FINGER1, target.FINGER2   -- leave a ring in whichever ring slot it's already in
    if (a and a.where == "equip" and a.inv == 12) or (b and b.where == "equip" and b.inv == 11) then
        target.FINGER1, target.FINGER2 = b, a
    end
    a, b = target.TRINKET1, target.TRINKET2       -- same for trinkets
    if (a and a.where == "equip" and a.inv == 14) or (b and b.where == "equip" and b.inv == 13) then
        target.TRINKET1, target.TRINKET2 = b, a
    end

    local moves, missing, placed = {}, {}, {}
    local order = { "MAINHAND", "OFFHAND" }
    for _, s in ipairs(L.SLOTS) do
        if s.key ~= "MAINHAND" and s.key ~= "OFFHAND" then order[#order + 1] = s.key end
    end
    for _, slotKey in ipairs(order) do
        local r, inv = target[slotKey], L.SLOT_BY_KEY[slotKey].inv
        if r and r.where == "equip" and r.inv == inv then
            placed[inv] = true
        elseif r then
            moves[#moves + 1] = { r = r, inv = inv }
        end
    end
    if set.weapons == "2H" and GetInventoryItemLink("player", 17) and not target.OFFHAND then
        moves[#moves + 1] = { unequip = 17 }
    end

    local i = 0
    local function step()
        i = i + 1
        local m = moves[i]
        if not m then
            if #missing > 0 then Print("couldn't find in your bags: " .. table.concat(missing, " ")) end
            if #banked > 0 then Print("better pieces in your bank: " .. table.concat(banked, " ")) end
            Print(SetColor(set) .. " equipped.")
            SC.char.lastSet = key
            if SC.UpdateBar then SC.UpdateBar() end
            return
        end
        if InCombatLockdown() then Print("stopped: entered combat."); return end
        if m.unequip then
            PickupInventoryItem(m.unequip)
            if CursorHasItem() then
                local put = false
                for bag = BAG_FIRST, BAG_LAST do
                    if (C_Container.GetContainerNumFreeSlots(bag) or 0) > 0 then
                        if bag == 0 then PutItemInBackpack() else PutItemInBag(C_Container.ContainerIDToInventoryID(bag)) end
                        put = true
                        break
                    end
                end
                if not put then ClearCursor(); Print("no bag space to take off the off hand.") end
            end
        else
            -- Find the item where it is now: earlier swaps may have moved it.
            local link, done = m.r.link, false
            if GetInventoryItemLink("player", m.inv) == link then done = true end
            for inv = 1, 18 do
                if not done and inv ~= m.inv and not placed[inv] and GetInventoryItemLink("player", inv) == link then
                    PickupInventoryItem(inv); PickupInventoryItem(m.inv); done = true
                end
            end
            for bag = BAG_FIRST, BAG_LAST do
                for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                    if not done and C_Container.GetContainerItemLink(bag, slot) == link then
                        C_Container.PickupContainerItem(bag, slot); PickupInventoryItem(m.inv); done = true
                    end
                end
            end
            if not done then missing[#missing + 1] = link end
            placed[m.inv] = true
        end
        if CursorHasItem() then ClearCursor() end
        C_Timer.After(0.25, step)
    end
    step()
end

----------------------------------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------------------------------
----------------------------------------------------------------------------------------------------
-- Proc measuring: counts the damage your equipped weapons' procs do, and the time you spend
-- swinging with them, so a proc can be valued by what it really does. Nothing here changes a set
-- while you play; the measured value is used from your next login (or /sc proc apply).
----------------------------------------------------------------------------------------------------
local SCHOOL_BIT = { physical = 1, holy = 2, fire = 4, nature = 8, frost = 16, shadow = 32, arcane = 64 }
local lastSwing
local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function KnownSpell(id)
    if type(id) ~= "number" then return false end
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, id)
        if ok and known then return true end
    end
    return false
end
local function ProcRec(id)
    local p = SC.char.proc[id]
    if not p then p = { dmg = 0, t = 0, n = 0 }; SC.char.proc[id] = p end
    p.dmg, p.t, p.n = p.dmg or 0, p.t or 0, p.n or 0
    return p
end
local function ProcWeapons()
    local out
    for inv = 16, 17 do
        local link = GetInventoryItemLink("player", inv)
        local d = link and statCache[link]
        if d and d.proc then out = out or {}; out[#out + 1] = d end
    end
    return out
end
function SC.OnCombatLog(...)
    local _, sub, _, src, _, _, _, _, _, _, _, a12, a13, a14, a15 = ...
    if Secret(sub) or Secret(src) or src ~= SC.guid then return end
    if sub == "SWING_DAMAGE" or sub == "SWING_MISSED" then
        local now, items = GetTime(), ProcWeapons()
        if items and lastSwing and now - lastSwing < 8 then
            for _, d in ipairs(items) do
                local p = ProcRec(d.id)
                p.t = p.t + (now - lastSwing)
            end
        end
        lastSwing = now
    elseif sub == "SPELL_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE" then
        if Secret(a13) or Secret(a14) or Secret(a15) or type(a15) ~= "number" then return end
        local items = ProcWeapons()
        if not items then return end
        for _, d in ipairs(items) do
            local p, pr, match = ProcRec(d.id), d.proc, false
            if p.spell then
                match = (p.spell == a13)
            elseif sub == "SPELL_DAMAGE" and pr.school and type(a14) == "number"
                and bit.band(a14, SCHOOL_BIT[pr.school] or 0) ~= 0 and not KnownSpell(a12)
                and (pr.direct <= 0 or (a15 >= pr.direct * 0.25 and a15 <= pr.direct * 2.5)) then
                -- first sighting: a spell that isn't one of yours, of the proc's school, about the
                -- size the tooltip says. Its name is remembered and used from now on.
                match, p.spell = true, a13
            end
            if match then
                p.dmg = p.dmg + a15
                if sub == "SPELL_DAMAGE" then p.n = p.n + 1 end
                break
            end
        end
    end
end

-- /sc sets: every item set you own a piece of, its bonuses, and how each one is counted.
function SC.SetBonusList()
    local list, seen = {}, {}
    for _, r in ipairs(SC.owned) do
        local st = r.d and r.d.set
        if st then
            local e = seen[st.name]
            if not e then e = { set = st, ids = {}, n = 0 }; seen[st.name] = e; list[#list + 1] = e end
            if not e.ids[r.d.id] then e.ids[r.d.id] = true; e.n = e.n + 1 end
        end
    end
    table.sort(list, function(a, b) return a.set.name < b.set.name end)
    local flat = {}
    for _, e in ipairs(list) do
        for _, b in ipairs(e.set.bonuses) do flat[#flat + 1] = { e = e, b = b } end
    end
    return list, flat
end
function SC.SetBonusReport()
    local list, flat = SC.SetBonusList()
    if #list == 0 then Print("none of your gear belongs to an item set."); return end
    local i = 0
    for _, e in ipairs(list) do
        Print(("%s: you own %d of %s pieces."):format(e.set.name, e.n, e.set.total or "?"))
        for _, b in ipairs(e.set.bonuses) do
            i = i + 1
            local how
            if b.stats then
                local parts = {}
                for k, v in pairs(b.stats) do parts[#parts + 1] = k .. " " .. v end
                table.sort(parts)
                how = "counted as " .. table.concat(parts, ", ")
            elseif b.ap then how = ("counted as %d attack power (set by you)"):format(b.ap)
            else how = "|cffff9933an effect, not counted|r; give it a value with /sc setvalue " .. i .. " <attack power>" end
            Print(("   %d. (%d%s) %s: %s"):format(i, b.n or 0, b.guess and "?, piece count is a guess" or "", b.text, how))
        end
    end
end

function SC.ProcReport()
    local seen, any = {}, false
    for _, r in ipairs(SC.owned) do
        local d = r.d
        if d and d.proc and not seen[d.id] then
            seen[d.id], any = true, true
            local p = SC.char.proc[d.id] or {}
            local dps, how = SC.ProcDps(d.id, d.proc)
            Print(("%s: one proc is %d damage. Counted as %.1f DPS = %d attack power (%s)."):format(
                r.link, d.proc.dmg, dps, dps * AP_PER_DPS + 0.5,
                how == "set" and ("you set " .. p.ppm .. " a minute") or how == "measured" and "measured"
                    or "a guess of " .. PROC_GUESS_PPM .. " a minute"))
            local t, n = p.t or 0, p.n or 0
            if t > 0 then
                Print(("   seen so far: %d procs in %.1f minutes of swinging = %.2f a minute, %.1f DPS%s"):format(
                    n, t / 60, n / (t / 60), (p.dmg or 0) / t,
                    (t >= PROC_MIN_TIME and n >= PROC_MIN_COUNT) and "" or
                        (" (used after %d minutes and %d procs)"):format(PROC_MIN_TIME / 60, PROC_MIN_COUNT)))
            else
                Print("   not seen in combat yet. Fight with it equipped and it is counted.")
            end
        end
    end
    if not any then Print("none of your gear has a damage proc SetCurator can read.") end
end

local f = CreateFrame("Frame")
local scanQueued, forceNext = false, false
function SC.QueueScan(delay, force)
    forceNext = forceNext or force
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(delay or 0.5, function()
        scanQueued = false
        local fo = forceNext
        forceNext = false
        if SC.active then SC.Scan(fo) end
    end)
end

f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == ADDON then InitDB() end
        return
    elseif event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        SC.class = ns.Classes[class]
        if not SC.class then
            Print("no sets for this class yet, so SetCurator is off on this character.")
            return
        end
        SC.active = true
        SC.BuildSets()
        SC.guid = UnitGUID("player")
        if CombatLogGetCurrentEventInfo then
            local cl = CreateFrame("Frame")
            if pcall(cl.RegisterEvent, cl, "COMBAT_LOG_EVENT_UNFILTERED") then
                cl:SetScript("OnEvent", function()
                    local ok, err = pcall(function() SC.OnCombatLog(CombatLogGetCurrentEventInfo()) end)
                    if not ok then SC.procErr = tostring(err) end
                end)
                SC.procWatch = true
            end
        end
        for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
                             "PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
                             "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
                             "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED",
                             "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_SKILL_LINE",
                             "CHARACTER_POINTS_CHANGED", "LOOT_OPENED", "START_LOOT_ROLL",
                             "QUEST_COMPLETE", "QUEST_DETAIL" }) do
            pcall(self.RegisterEvent, self, e)
        end
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
        if QuestInfo_Display then
            hooksecurefunc("QuestInfo_Display", function() C_Timer.After(0.05, SC.MarkQuestChoices) end)
        end
        if SC.SetupUI then SC.SetupUI() end
        SC.QueueScan(2, true)
        SC.RereadSoon()
        return
    end
    if not SC.active then return end
    if event == "BANKFRAME_OPENED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and BANKER[(...)]) then
        if not SC.bankOpen then
            SC.bankOpen = true
            SC.QueueScan(0.3, true)
            StartBankWatch()
            SC.bankWinClosed = nil
            if SC.UpdateBankButton then SC.UpdateBankButton() end   -- open the banking window now
            C_Timer.After(1.5, function()                            -- and fill it once the bank is read
                if BankOpen() and SC.UpdateBankButton then SC.UpdateBankButton() end
            end)
        end
        return
    elseif event == "BANKFRAME_CLOSED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and BANKER[(...)]) then
        SC.bankOpen = false
        if SC.UpdateBankButton then SC.UpdateBankButton() end
        return
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        return
    end
    if event == "LOOT_OPENED" then
        LootAlerts()
    elseif event == "START_LOOT_ROLL" then
        Alert(GetLootRollItemLink((...)), "Roll: ")
    elseif event == "QUEST_COMPLETE" or event == "QUEST_DETAIL" then
        C_Timer.After(0.1, SC.MarkQuestChoices)
    elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
        if SC.pending then SC.QueueScan(0.5) end
    elseif event == "PLAYER_LEVEL_UP" or event == "LEARNED_SPELL_IN_SKILL_LINE"
        or event == "CHARACTER_POINTS_CHANGED" then
        wipe(statCache)   -- "can't use yet" lines and talent hit/defense change
        SC.QueueScan(1, true)
        SC.RereadSoon()
    else
        SC.QueueScan()
    end
end)

----------------------------------------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------------------------------------
local function SetFromArg(arg)
    arg = (arg or ""):lower()
    if arg == "" then return nil end
    for _, s in ipairs(SC.class.sets) do if s.key == arg then return s end end
    for _, s in ipairs(SC.class.sets) do
        for _, a in ipairs(s.aliases or {}) do if a == arg then return s end end
    end
    for _, s in ipairs(SC.class.sets) do
        if s.name:lower():find(arg, 1, true) then return s end
    end
end

local function LinkFromArg(rest)
    local link = rest and rest:match("|H(item:[^|]+)|h")
    if link then
        local _, full = C_Item.GetItemInfo(link)
        return full or link
    end
    if GameTooltip:IsShown() then
        local _, hovered = GameTooltip:GetItem()
        return hovered
    end
end

local function SetKeys()
    local k = {}
    for _, s in ipairs(SC.class.sets) do k[#k + 1] = s.key end
    return table.concat(k, ", ")
end

local HELP = {
    "/sc  open the window",
    "/sc equip <set>  put that set on from your bags",
    "/sc bar  show/hide the set buttons;  /sc bar lock | unlock | reset;  /sc bar hide <set> | show <set>",
    "/sc bank  at the bank: move set gear to where each set is kept;  /sc bank keep <set> | store <set>",
    "/sc sets  item sets you own pieces of and how each set bonus is counted;  /sc setvalue <number> <attack power>",
    "/sc proc  how weapon procs are valued and measured;  /sc proc <per minute> [item] | auto [item] | clear [item] | apply",
    "/sc why [item]  how SetCurator reads an item and what it picked over it (shift-click it in, or hover it)",
    "/sc keep [item] / unkeep [item]  never mark it SELL (shift-click it in, or hover it)",
    "/sc pin <set> [item] / unpin  force an item into a set",
    "/sc remind on|off | dawn on|off | ony on|off  dungeon reminders;  /sc remind test strat|ony|other  try them",
    "/sc edit [set]  the weights editor: source, every weight, hit targets, your own sets",
    "/sc source <set> [id]  which weight source a set uses (Timesaver, Naowh sims, ForeverDB PvP...)",
    "/sc newset <name> [from <set>]  a set of your own, copied from a set;  /sc delset <set>",
    "/sc trinkets [on|off]  trinkets mode: trinkets count as their simulated DPS where a sim exists",
    "/sc weights <set>  show weights;  /sc weights <set> <stat> <value>  change one;  /sc weights reset",
    "/sc target <set> <hit|expertise> <value>  move a target, e.g. /sc target prot hit 9;  /sc target reset",
    "/sc base hit <value> | base def <value> | base reset  override your base hit/defense",
    "/sc wish add <set> [item] / wish remove <set> [item]  your own wishlist entries",
    "/sc off <set> / on <set>",
    "/sc alerts on|off,  /sc badges on|off",
    "/sc debug  what SetCurator can see (bank containers, item counts)",
}

SLASH_SETCURATOR1 = "/sc"
SLASH_SETCURATOR2 = "/setcurator"
SlashCmdList.SETCURATOR = function(msg)
    if not SC.active then Print("no sets for this class yet."); return end
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" then
        if SC.ToggleWindow then SC.ToggleWindow() end
    elseif cmd == "equip" then
        local set = SetFromArg(rest)
        if set then SC.EquipSet(set.key) else Print("which set? " .. SetKeys()) end
    elseif cmd == "keep" or cmd == "unkeep" then
        local link = LinkFromArg(rest)
        local id = link and C_Item.GetItemInfoInstant(link)
        if not id then Print("shift-click an item after the command, or hover it and run the command from a macro."); return end
        SC.char.keep[id] = (cmd == "keep") or nil
        Print((cmd == "keep" and "keeping " or "no longer keeping ") .. link)
        SC.Compute()
    elseif cmd == "pin" or cmd == "unpin" then
        local setArg, itemPart = rest:match("^(%S+)%s*(.*)$")
        local set = SetFromArg(setArg)
        if not set then Print("which set? " .. SetKeys()); return end
        local link = LinkFromArg(itemPart)
        local id = link and C_Item.GetItemInfoInstant(link)
        if not id then Print("shift-click an item after the set name, or hover it."); return end
        SC.char.pins[set.key] = SC.char.pins[set.key] or {}
        SC.char.pins[set.key][id] = (cmd == "pin")   -- false is kept: it also releases a built-in pin
        Print(("%s %s %s"):format(link, cmd == "pin" and "pinned to" or "unpinned from", SetColor(set)))
        SC.Compute()
    elseif cmd == "weights" then
        local a, b, c = rest:match("^(%S*)%s*(%S*)%s*(%S*)$")
        if a == "reset" then for _, s in ipairs(SC.class.sets) do SC.db.weights[s.key] = nil end; Print("weights back to defaults."); SC.Compute(); return end
        local set = SetFromArg(a)
        if not set then Print("which set? " .. SetKeys()); return end
        if b ~= "" and c ~= "" then
            if not tonumber(c) then Print("value must be a number"); return end
            SC.db.weights[set.key] = SC.db.weights[set.key] or {}
            SC.db.weights[set.key][b] = tonumber(c)
            SC.Compute()
        end
        local w, parts = SC.Weights(set), {}
        local keys = {}
        for k in pairs(w) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do parts[#parts + 1] = k .. " " .. w[k] end
        Print(SetColor(set) .. ": " .. table.concat(parts, ", "))
    elseif cmd == "target" then
        local a, b, c = rest:match("^(%S*)%s*(%S*)%s*(%S*)$")
        if a == "reset" then for _, s in ipairs(SC.class.sets) do SC.db.targets[s.key] = nil end; Print("targets back to defaults."); SC.Compute(); return end
        local set = SetFromArg(a)
        if not set or not (set.caps or {})[b] or not tonumber(c) then
            Print("usage: /sc target <set> <stat> <value>, stats with a target: hit, expertise (not every set has each)"); return
        end
        SC.db.targets[set.key] = SC.db.targets[set.key] or {}
        SC.db.targets[set.key][b] = tonumber(c)
        Print(("%s %s target: %s"):format(SetColor(set), b, c))
        SC.Compute()
    elseif cmd == "base" then
        local a, b = rest:match("^(%S*)%s*(%S*)$")
        local man = SC.ManualBase()
        if a == "reset" then for k in pairs(man) do man[k] = nil end
        elseif (a == "hit" or a == "def") and tonumber(b) then man[a] = tonumber(b)
        else Print("usage: /sc base hit 3 | base def 310 | base reset"); return end
        local base = SC.Base()
        Print(("base without gear: hit %.1f%%, defense %d"):format(base.hit, base.def))
        SC.Compute()
    elseif cmd == "off" or cmd == "on" then
        local set = SetFromArg(rest)
        if not set then Print("which set? " .. SetKeys()); return end
        SC.db.disabled[set.key] = (cmd == "off") or nil
        Print(SetColor(set) .. (cmd == "off" and " off." or " on."))
        SC.Compute()
    elseif cmd == "alerts" or cmd == "badges" then
        SC.db[cmd] = rest ~= "off"
        Print(cmd .. (SC.db[cmd] and " on." or " off."))
        SC.Compute()
    elseif cmd == "wish" then
        local sub, setArg, itemPart = rest:match("^(%S*)%s*(%S*)%s*(.*)$")
        local set = SetFromArg(setArg)
        if (sub ~= "add" and sub ~= "remove") or not set then
            Print("usage: /sc wish add <set> [item] or /sc wish remove <set> [item] (shift-click the item in)"); return
        end
        local link = LinkFromArg(itemPart)
        local id, equipLoc
        if link then id, _, _, equipLoc = C_Item.GetItemInfoInstant(link) end
        if not id then Print("shift-click an item after the set name, or hover it."); return end
        SC.db.wish[set.key] = SC.db.wish[set.key] or {}
        if sub == "add" then
            local name = C_Item.GetItemInfo(link) or link:match("%[(.-)%]") or ("item " .. id)
            SC.db.wish[set.key][id] = { name = name, slot = WISH_SLOT[equipLoc] or "OTHER" }
            Print(("%s added to your %s wishlist."):format(link, SetColor(set)))
        else
            SC.db.wish[set.key][id] = nil
            Print(("%s removed from your %s wishlist."):format(link, SetColor(set)))
        end
        SC.Compute()
    elseif cmd == "why" then
        SC.Why(LinkFromArg(rest))
    elseif cmd == "bank" then
        local arg, key = rest:lower():match("^(%S*)%s*(%S*)")
        if arg == "keep" or arg == "store" then
            local set = SetFromArg(key)
            if not set then Print("/sc bank keep <set> keeps that set in your bags; /sc bank store <set> keeps it in the bank."); return end
            SC.char.carry[set.key] = (arg == "keep") and true or false
            Print(("%s: kept in %s."):format(set.name, arg == "keep" and "your bags" or "the bank"))
            if SC.OnUpdate then SC.OnUpdate() end
            return
        end
        if arg == "" and not BankOpen() then
            local d, w = SC.BankPlan()
            local bags, bank = {}, {}
            for _, set in ipairs(SC.class.sets) do
                table.insert(SC.Carried(set.key) and bags or bank, set.name)
            end
            Print("in your bags: " .. (#bags > 0 and table.concat(bags, ", ") or "none") .. ".  In the bank: " .. (#bank > 0 and table.concat(bank, ", ") or "none") .. ".")
            Print(("%d pieces should go to the bank and %d should come out. Open your bank and type /sc bank to move them."):format(#d, #w))
            return
        end
        if arg == "window" or arg == "show" then
            SC.bankWinClosed = nil
            if not BankOpen() then Print("the banking window opens when you open your bank.") end
            if SC.UpdateBankButton then SC.UpdateBankButton() end
            return
        end
        SC.BankMove()
    elseif cmd == "sets" then
        SC.SetBonusReport()
    elseif cmd == "setvalue" then
        local idx, val = rest:match("^(%d+)%s+(%-?[%d%.]+)")
        local _, flat = SC.SetBonusList()
        local it = idx and flat[tonumber(idx)]
        if not it then Print("/sc sets lists the bonuses with a number each; then /sc setvalue <number> <attack power> (0 clears it)."); return end
        SC.db.setValue = SC.db.setValue or {}
        local v = tonumber(val)
        SC.db.setValue[it.e.set.name .. "|" .. it.b.text] = (v ~= 0) and v or nil
        Print(("%s (%d): %s"):format(it.e.set.name, it.b.n or 0, v ~= 0 and ("counted as " .. v .. " attack power.") or "no longer counted."))
        wipe(statCache); wipe(goodCache)
        SC.QueueScan(0.1, true)
    elseif cmd == "proc" then
        local arg = rest:lower():match("^(%S+)") or ""
        local n = tonumber(arg)
        if arg == "" then
            SC.ProcReport()
            if not SC.procWatch then Print("the combat log isn't readable in this client, so procs can't be measured; set a rate with /sc proc <per minute> [item].") end
            if SC.procErr then Print("proc reading error: " .. SC.procErr) end
            return
        end
        if arg ~= "apply" then
            local link = LinkFromArg(rest)
            local d = link and ItemData(link)
            if not d or not d.proc then Print("shift-click or hover an item with a damage proc: /sc proc <procs per minute> [item], /sc proc auto [item], /sc proc clear [item]."); return end
            SC.char.proc[d.id] = SC.char.proc[d.id] or { dmg = 0, t = 0, n = 0 }
            local p = SC.char.proc[d.id]
            if n then p.ppm = n; Print(("%s: counted at %s procs a minute."):format(link, n))
            elseif arg == "auto" then p.ppm = nil; Print(link .. ": back to the measured rate (or the guess until there is enough).")
            elseif arg == "clear" then SC.char.proc[d.id] = nil; Print(link .. ": proc measurements cleared.")
            else Print("/sc proc <procs per minute> [item], /sc proc auto [item], /sc proc clear [item], /sc proc apply"); return end
        end
        wipe(statCache)
        wipe(goodCache)
        SC.QueueScan(0.1, true)
    elseif cmd == "bar" and (rest:lower():match("^show%s+%S") or rest:lower():match("^hide%s+%S")) then
        local which, setArg = rest:lower():match("^(%a+)%s+(.+)$")
        local set = SetFromArg(setArg)
        if not set then Print("which set? " .. SetKeys()); return end
        SC.char.bar.hide = SC.char.bar.hide or {}
        SC.char.bar.hide[set.key] = (which == "hide") or nil
        if SC.UpdateBar then SC.UpdateBar() end
        Print(SetColor(set) .. (which == "hide" and " taken off the bar." or " shown on the bar."))
    elseif cmd == "bar" and rest:lower():match("^menu") then
        if SC.ToggleBarMenu then SC.ToggleBarMenu() end
    elseif cmd == "bar" then
        local cfg = SC.BarCommand(rest:lower())
        Print("set buttons " .. (cfg.shown and "shown" or "hidden") .. (cfg.locked and ", locked." or ". Drag the grey grip to move them; /sc bar lock when placed."))
    elseif cmd == "remind" then
        SC.RemindCommand(rest)
    elseif cmd == "edit" then
        local set = rest ~= "" and SetFromArg(rest) or nil
        if rest ~= "" and not set then Print("which set? " .. SetKeys()); return end
        if SC.OpenEditor then SC.OpenEditor(set and set.key) end
    elseif cmd == "trinkets" then
        local a = rest:lower()
        local on = (a == "on") or (a == "" and not SC.db.trinketSims)
        if a == "off" then on = false end
        SC.SetTrinketSims(on)
        Print("trinkets mode " .. (on and "on: trinkets with a sim count as their simulated value." or "off: trinkets count for their tooltip stats."))
    elseif cmd == "source" then
        local a, b = rest:match("^(%S*)%s*(%S*)$")
        local set = SetFromArg(a)
        if not set then Print("which set? " .. SetKeys()); return end
        if b == "" then
            local ids = {}
            for _, src in ipairs(set.sources or {}) do ids[#ids + 1] = src.id .. " (" .. src.name .. ")" end
            Print(SetColor(set) .. " uses " .. (set.source and set.source.name or "?") .. ". Sources: " .. table.concat(ids, ", "))
            return
        end
        for _, src in ipairs(set.sources or {}) do
            if src.id == b:lower() then SC.SetSource(set, src.id); Print(SetColor(set) .. " now uses " .. src.name .. "."); return end
        end
        Print("no source " .. b .. " for that set; /sc source " .. set.key .. " lists them.")
    elseif cmd == "newset" then
        local name, fromArg = rest:match("^(.-)%s+from%s+(%S+)$")
        name = name or rest
        local from = fromArg and SetFromArg(fromArg) or nil
        local key, err = SC.NewSet(name, from)
        if key then Print(("new set %s. /sc edit %s changes its weights."):format(name, key)) else Print(err) end
    elseif cmd == "delset" then
        local set = SetFromArg(rest)
        local ok, err = SC.DeleteSet(set)
        Print(ok and "set deleted." or (err or "which set?"))
    elseif cmd == "debug" then
        SC.Debug()
    else
        for _, l in ipairs(HELP) do print(l) end
    end
end

-- /sc why: what SetCurator read from an item's tooltip, and what each set uses in that slot.
local function StatText(st)
    local parts = {}
    for k, v in pairs(st or {}) do parts[#parts + 1] = k .. " " .. (v % 1 == 0 and v or ("%.1f"):format(v)) end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, ", ") or "nothing"
end

function SC.Why(link)
    if not link then Print("shift-click an item after /sc why, or hover it and run /sc why from a macro."); return end
    statCache[link] = nil
    local d = ItemData(link)
    if not d then Print("the game hasn't loaded " .. link .. " yet. Try again in a moment."); return end
    if not d.gear then Print(link .. " isn't gear SetCurator judges."); return end
    Print(link .. " read as: " .. StatText(d.stats)
        .. (d.tool and "  [profession tool]" or "") .. (d.never and "  [can't use]" or "")
        .. ((d.info.level or d.info.skill) and "  [can't use yet]" or ""))
    if d.lname then
        local STATNAME = { spd = "spell damage", ap = "attack power", rap = "ranged attack power" }
        for _, set in ipairs(SC.class.sets) do
            local tbl = L.simTables[set.key]
            local v = tbl and tbl[d.lname]
            if v then
                local k, pts = next(v)
                Print(("  in %s it counts as %.1f %s instead (%s)%s"):format(set.name, pts, STATNAME[k] or k,
                    set.sim and set.sim.source or "simulated", L.simOn and "" or ", but trinkets mode is off"))
            end
        end
    end
    if d.procAp then
        Print(("  of that, %d attack power is its proc (%d damage a time; rate: %s). /sc proc shows the detail."):format(
            d.procAp + 0.5, d.proc.dmg, d.procHow == "set" and "set by you" or d.procHow))
    end
    for i = 2, #d.lines do
        local t = d.lines[i].left or ""
        if t:lower():find("equip") or t:find("|c") then Print("  tooltip line " .. i .. ": " .. t:gsub("|", "||")) end
    end
    local mine
    for _, r in ipairs(SC.owned) do if r.d and r.d.id == d.id then mine = mine or r end end
    if not mine then Print("  you don't own it (or it hasn't been read yet).") end
    local slotOf = WISH_SLOT[d.equipLoc]
    for _, raw in ipairs(SC.class.sets) do
        local res = SC.best[raw.key]
        if res then
            local same, others = false, {}
            for slotKey, r in pairs(res.slots) do
                if r.d.id == d.id then same = true
                elseif WISH_SLOT[r.d.equipLoc] == slotOf then others[#others + 1] = r.link .. " (" .. StatText(r.d.stats) .. ")" end
            end
            if same then
                Print("  " .. SetColor(raw) .. ": this is the pick" .. (mine and mine.sets and mine.sets[raw.key] == "close" and " (close call)" or ""))
            else
                Print("  " .. SetColor(raw) .. ": uses " .. (#others > 0 and table.concat(others, " and ") or "nothing in that slot")
                    .. (mine and mine.backup and mine.backup[raw.key] and "; this is the backup" or ""))
            end
        end
    end
end

-- What SetCurator can see right now, to paste back when something looks wrong.
function SC.Debug()
    local open = BankFrame and BankFrame:IsShown()
    Print(("at the bank: %s (Blizzard bank window shown: %s)"):format(tostring(SC.bankOpen), tostring(open)))
    local parts = {}
    for _, b in ipairs(BankBags()) do
        local n = C_Container.GetContainerNumSlots(b.id) or 0
        if n > 0 then
            local items = 0
            for slot = 1, n do if C_Container.GetContainerItemLink(b.id, slot) then items = items + 1 end end
            parts[#parts + 1] = ("%d%s:%d/%d"):format(b.id, b.acct and "a" or "", items, n)
        end
    end
    Print("bank containers (id:items/slots): " .. (#parts > 0 and table.concat(parts, " ") or "none readable"))
    local saved = 0
    for _, data in pairs(SC.char.bank) do for _ in pairs(data.slots or {}) do saved = saved + 1 end end
    Print(("remembered bank items: %d, last read: %s"):format(saved, SC.char.bankTime and date("%H:%M", SC.char.bankTime) or "never"))
    local by, gear, unloaded, inSet, sell = {}, 0, 0, 0, 0
    for _, r in ipairs(SC.owned) do
        by[r.where] = (by[r.where] or 0) + 1
        if not r.d then unloaded = unloaded + 1
        elseif r.d.gear then gear = gear + 1 end
        if r.sets then inSet = inSet + 1 end
        if r.sell then sell = sell + 1 end
    end
    Print(("items: equipped %d, bags %d, bank %d, account bank %d; gear %d, not loaded yet %d, in a set %d, marked sell %d")
        :format(by.equip or 0, by.bag or 0, by.bank or 0, by.acct or 0, gear, unloaded, inSet, sell))
    Print(("bag reads this session: %d, full recalculations: %d, incomplete item readings ignored: %d"):format(
        SC.scans or 0, SC.computes or 0, SC.shortReads or 0))
    local tot = {}
    for _, raw in ipairs(SC.class.sets) do
        local res = SC.best[raw.key]
        if res then
            local n = 0
            for _ in pairs(res.slots) do n = n + 1 end
            tot[#tot + 1] = ("%s %d pieces, score %d"):format(raw.short or raw.key, n, res.total or 0)
        end
    end
    Print("sets: " .. table.concat(tot, "; "))
    for _, what in ipairs({ "scan", "recalculate", "recalculate slice", "evaluate", "tooltip", "redraw" }) do
        local t = SC.timing[what]
        if t then
            Print(("time in %s: %d times, worst %.0f ms, last %.0f ms, average %.1f ms"):format(what, t.n, t.worst, t.last, t.total / t.n))
        end
    end
    Print(("failed recalculations: %d%s; character sheet unreadable (last good reading used): %d"):format(
        SC.computeFails or 0, SC.computeErr and (", last error: " .. SC.computeErr) or "", SC.baseFallbacks or 0))
    local ts = SC.tipStats
    Print(("tooltips: hook called %d, lines added %d, no item link %d%s"):format(ts.calls, ts.shown, ts.noLink or 0,
        ts.err and (", last error: " .. ts.err) or ""))
    if SC.ScanForeign then
        pcall(SC.ScanForeign, true)
        Print(("item buttons from another bag addon on screen and matched: %d (open your bags first)"):format(SC.foreignSeen or 0))
    end
    if BankPanel and BankPanel.EnumerateValidItems then
        local nb, matched = 0, 0
        for button in BankPanel:EnumerateValidItems() do
            nb = nb + 1
            local ok, bag, slot = pcall(function() return button:GetBankTabID(), button:GetContainerSlotID() end)
            if ok and bag and SC.byLoc["b:" .. bag .. ":" .. slot] then matched = matched + 1 end
        end
        Print(("bank buttons on screen: %d, matched to items: %d"):format(nb, matched))
    end
end
