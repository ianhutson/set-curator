-- SetCurator: priest sets (0.11.0, 21 Dec 2026; PvP weights from ForeverDB in 0.11.1). Four sets, asked for by the user: Shadow PvE,
-- Shadow PvP, Healing PvE and Healing PvP. Kept simple on purpose: no stat conversions, the
-- weights below are per point of what the tooltip says.
--
-- Stats read from tooltips (Logic.ParseCaster):
--   heal   "Increases healing done by up to X ..." (and the healing half of a combined line)
--   spd    spell damage of every school (the damage half of a combined line)
--   shadow Shadow spell damage only
--   mp5    mana per 5 sec; int, spi, sta, crit, hit, armor as for warriors
--   spellCrit / spellHit: old "with spells" lines, counted as crit and hit (Forever merged them)
--   rangedDps: the wand's damage per second
--
-- Sources:
--   Shadow PvE and Healing PvE weights: timesaver.gg Forever Shadow and Holy Priest stat pages,
--   level 60 weights dated 1 Dec 2026. Shadow: 1% hit (to 17%) 12, 1% crit 10, wand DPS 3,
--   spell power 1, mp5 1, shadow damage 1, Int 0.45, Spi 0.40, Sta 0.25, armor 0.002.
--   Holy: 1% crit 6, mp5 1.2, healing 1, wand DPS 1, Int 0.60, Spi 0.40, Sta 0.25, armor 0.002.
--   Shadow hit cap 17% vs raid bosses, 5% of it from Shadow Focus 5/5 (same timesaver page).
--   PvP weights (0.11.1, 22 Dec 2026): ForeverDB's own PvP weights, foreverdb.net/class/Priest/pvp.
--   Shadow PvP: Stamina 1, spell power 1, spell damage 1, Shadow damage 1, hit 0.8, crit 0.6,
--   haste 0.6, Intellect 0.5, Spell Penetration 0.4, Spirit 0.2, armor 0.03 (no mp5 or wand).
--   Holy PvP: mp5 1.2, Stamina 1, healing 1, spell power 1, Intellect 0.7, haste 0.5, crit 0.4,
--   Spirit 0.35, spell damage 0.2, armor 0.03 (no wand).
--   ForeverDB doesn't say whether its hit and crit numbers are per 1% or per rating point, and
--   per 1% they would be far too low, so hit and crit per 1% stay mine (Shadow crit 8, hit 12
--   to the 4% cap; Holy crit 5). "Spell power" items (damage and healing) are read as both heal
--   and spd, so Holy PvP leaves spd at 0 to count them once, at 1.
local _, ns = ...
ns.Classes = ns.Classes or {}

-- item class 4 = armor (0 misc: rings, necks, trinkets, off-hand items; 1 cloth),
-- item class 2 = weapons (4 one-hand mace, 10 staff, 15 dagger, 19 wand, 20 fishing pole)
local USABLE = {
    [4] = { [0] = true, [1] = true },
    [2] = { [4] = true, [10] = true, [15] = true, [19] = true, [20] = true },
}


-- Trinkets in Shadow Raid and Shadow Dungeon (0.11.2, 22 Dec 2026): MythicSim's Forever Shadow Priest trinket ranking
-- (mythicsim.com/wow-forever/best-trinkets/shadow-priest, single target, level 63 boss, each
-- trinket alone, 10,000 iterations). Its % DPS gain becomes spell damage through Eye of the Beast,
-- which is 1% spell crit and nothing else: 0.82% DPS there, and 1% crit is 10 spell damage in this
-- set, so 1% DPS = 12.2 spell damage. Zone and creature-type bonuses ("boosted") are left out.
-- A trinket on this list counts as this value in Shadow PvE instead of its tooltip; every other
-- set still reads the tooltip. Highborne Research Tablet isn't simmed, so it isn't here.
local SHADOW_TRINKETS = {
        ["talisman of ephemeral power"] = 22.9,   -- 1.88%
        ["weakness analyzer"] = 13.5,   -- 1.11%
        ["bolt's charged eyeball"] = 12.7,   -- 1.04%
        ["briarwood reed"] = 11.3,   -- 0.93%
        ["cleansed vilebranch icon"] = 11.1,   -- 0.91%
        ["jewel of the guard captain"] = 11.1,   -- 0.91%
        ["eye of the beast"] = 10.0,   -- 0.82%
        ["draconic infused emblem"] = 9.8,   -- 0.80%
        ["frozen heart of the mountain"] = 9.3,   -- 0.76%
        ["smolderweb's eye"] = 9.1,   -- 0.75%
        ["cannonball runner"] = 8.9,   -- 0.73%
        ["infernal lasso"] = 8.7,   -- 0.71%
        ["zarla's snack pouch"] = 8.3,   -- 0.68%
        ["cleansed vilebranch medallion"] = 6.2,   -- 0.51%
        ["rune of the guard captain"] = 6.2,   -- 0.51%
        ["rune of perfection"] = 6.0,   -- 0.49%
        ["serenity field"] = 5.2,   -- 0.43%
        ["royal seal of eldre'thalas"] = 5.2,   -- 0.43%
        ["uther's strength"] = 4.5,   -- 0.37%
        ["blackhand's breadth"] = 4.0,   -- 0.33%
        ["smokey's lighter"] = 3.9,   -- 0.32%
        ["second wind"] = 3.5,   -- 0.29%
        ["blessed prayer beads"] = 3.0,   -- 0.25%
        ["ragged john's neverending cup"] = 1.0,   -- 0.08%
        ["scalding flamehoof"] = 1.0,   -- 0.08%
        ["darkspear voodoo seal"] = 0.6,   -- 0.05%
        ["enriched seal"] = 0.6,   -- 0.05%
        ["darkmoon card: blue dragon"] = 0.6,   -- 0.05%
        ["defiler's talisman"] = 0.5,   -- 0.04%
        ["talisman of arathor"] = 0.5,   -- 0.04%
        ["relentless raider's seal"] = 0.5,   -- 0.04%
        ["volunteer's lucky seal"] = 0.5,   -- 0.04%
        ["guardian talisman"] = 0.4,   -- 0.03%
        ["shen'dralar relic"] = 0.4,   -- 0.03%
        ["rune of duty"] = 0.4,   -- 0.03%
        ["golden banana"] = 0.2,   -- 0.02%
        ["shard of the splithooves"] = 0.1,   -- 0.01%
        ["theka's last breath"] = 0.1,   -- 0.01%
        ["ankh of life"] = 0.1,   -- 0.01%
        ["burst of knowledge"] = 0.0,   -- 0.00%
        ["shard of the scale"] = 0.0,   -- 0.00%
        ["rune of the dawn"] = 0.0,   -- 0.00%
}

ns.Classes.PRIEST = {
    caster = true,
    simValues = { shpve = SHADOW_TRINKETS, shdung = SHADOW_TRINKETS },
    simSource = "MythicSim Shadow trinket sim",
    usable = USABLE,
    conv = { spellHit = 1, spellCrit = 1 },
    sources = {
        { name = "timesaver.gg: Forever Shadow Priest stats", url = "https://timesaver.gg/guides/wow-forever/priest/shadow/stats" },
        { name = "timesaver.gg: Forever Holy Priest stats", url = "https://timesaver.gg/guides/wow-forever/priest/holy/stats" },
        { name = "ForeverDB: Priest PvP stat weights", url = "https://foreverdb.net/class/Priest/pvp" },
        { name = "MythicSim: Forever Shadow Priest trinket ranking", url = "https://mythicsim.com/wow-forever/best-trinkets/shadow-priest" },
    },
    guesses = { "PvP hit and crit per 1% set by me (ForeverDB's units for those two are unclear)",
                "Shadow Focus assumed taken (5% hit PvE, 4% PvP) when the character sheet shows less" },
    wishSources = {},
    wishSlots = { "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET", "FINGER", "TRINKET", "MAINHAND", "OFFHAND", "RANGED" },
    sets = {
        {
            key = "shpve", sourceName = "Timesaver", sourceUrl = "https://timesaver.gg/guides/wow-forever/priest/shadow/stats", name = "Shadow Raid", short = "Sh-Raid", tag = "SR", color = "a335ee", weapons = "CASTER", vary = 0.2,
            aliases = { "shadow", "raid", "shadowraid", "pve", "dps" },
            notes = "raid bosses: hit to 17% (5% from Shadow Focus), then crit, then shadow damage",
            weights = { shadow = 1, spd = 1, hit = 12, crit = 10, mp5 = 1, int = 0.45, spi = 0.40,
                        sta = 0.25, armor = 0.002, rangedDps = 3 },
            caps = { hit = { { to = 17, m = 1 }, { m = 0 } } },
            baseMin = { hit = 5 },
        },
        {
            -- 0.12.0 (22 Dec 2026): dungeon mobs and bosses are mostly level 62, and Icy Veins' Forever
            -- Shadow stat page says 6% hit covers them (17% is for level 63 raid bosses). Same timesaver
            -- weights as Shadow Raid otherwise. ConquestCapped says Spirit is worth more in dungeons
            -- (Spirit Tap) but gives no number, so Spirit is left at 0.40.
            key = "shdung", sourceName = "Timesaver", sourceUrl = "https://timesaver.gg/guides/wow-forever/priest/shadow/stats", name = "Shadow Dungeon", short = "Sh-Dung", tag = "SD", color = "8788ee", weapons = "CASTER", vary = 0.2,
            aliases = { "dungeon", "shadowdungeon", "dung", "5man" },
            notes = "dungeons (level 62 mobs): hit to 6% (5% from Shadow Focus), then crit, then shadow damage",
            weights = { shadow = 1, spd = 1, hit = 12, crit = 10, mp5 = 1, int = 0.45, spi = 0.40,
                        sta = 0.25, armor = 0.002, rangedDps = 3 },
            caps = { hit = { { to = 6, m = 1 }, { m = 0 } } },
            baseMin = { hit = 5 },
        },
        {
            key = "shpvp", sourceName = "ForeverDB PvP + SetCurator hit/crit", sourceUrl = "https://foreverdb.net/class/Priest/pvp", name = "Shadow PvP", short = "Sh-PvP", tag = "SP", color = "ff5ad2", weapons = "CASTER", vary = 0.2,
            aliases = { "pvp", "shadowpvp" },
            notes = "vs. players: ForeverDB weights, stamina = spell damage; Shadow Focus 4/5 covers the 4% hit",
            weights = { sta = 1, shadow = 1, spd = 1, crit = 8, hit = 12, int = 0.5, spi = 0.2, armor = 0.03 },
            caps = { hit = { { to = 4, m = 1 }, { m = 0.05 } } },
            baseMin = { hit = 4 },
        },
        {
            key = "healpve", sourceName = "Timesaver", sourceUrl = "https://timesaver.gg/guides/wow-forever/priest/holy/stats", name = "Healing PvE", short = "Heal", tag = "H", color = "ffffff", weapons = "CASTER", vary = 0.2,
            aliases = { "heal", "holy", "healer" },
            notes = "raids and dungeons: healing first, then crit, mp5, Intellect and Spirit",
            weights = { heal = 1, crit = 6, mp5 = 1.2, int = 0.6, spi = 0.4, sta = 0.25, armor = 0.002, rangedDps = 1 },
        },
        {
            key = "healpvp", sourceName = "ForeverDB PvP + SetCurator crit", sourceUrl = "https://foreverdb.net/class/Priest/pvp", name = "Healing PvP", short = "H-PvP", tag = "HP", color = "ffd100", weapons = "CASTER", vary = 0.2,
            aliases = { "healpvp", "holypvp" },
            notes = "vs. players: ForeverDB weights, mp5 1.2, stamina and healing 1, Intellect 0.7",
            weights = { mp5 = 1.2, sta = 1, heal = 1, int = 0.7, spi = 0.35, crit = 5, armor = 0.03 },
        },
    },
}
