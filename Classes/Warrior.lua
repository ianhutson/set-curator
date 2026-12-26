-- SetCurator: warrior sets. Weights are per point of the derived stat (Strength and Agility are
-- first turned into attack power, crit, dodge, armor and block value; see conv). Damage sets are
-- in attack-power-worth; the tank sets are in rough threat-and-survival value.
--
-- Tank priority (22-23 Nov 2026, at the user's direction, following the Fight Club warrior Discord):
-- Wowhead's Forever "Offensive Priority" for Protection. Threat stats first (expertise, hit, crit,
-- strength), stamina next, and armor, defense and avoidance near the bottom. There is no 440
-- defense goal. One tank set for everything, not one per kind of fight.
--
-- Mechanics used (Forever):
--   * Melee hit cap 8% vs. raid bosses (Wowhead, Method and ConquestCapped Forever prot guides).
--     The client's character sheet code lists 9.0 instead; the guides' number is used.
--   * Expertise: 6.5% removes boss dodges (soft cap), 14% hard cap (same guides). Read from the
--     tooltip text only; the game's stat table reports it as a rating.
--   * Str 2 AP; 20 Str = 1 block value; 20 Agi = 1% crit and 1% dodge; 1 Agi = 2 armor; 14 AP = 1 DPS
--     (Warcraft Tavern, Forever Stats & Attributes guide)
-- Guesses, flagged in the window: the dual-wield white-hit band (8-15%), and that expertise on
-- items is a percentage.
local _, ns = ...
ns.Classes = ns.Classes or {}

ns.Classes.WARRIOR = {
    defaultSourceName = "SetCurator (guides)",
    conv = { strAP = 2, strPerBlockValue = 20, agiPerCrit = 20, agiPerDodge = 20, agiArmor = 2 },
    sources = {
        { name = "Warcraft Tavern: Forever stats guide", url = "https://www.warcrafttavern.com/forever/guides/stats/" },
    },
    guesses = { "hit between 8% and 15% for dual wield (Forever's dual-wield penalty isn't published)",
                "expertise on items counted as a percentage" },
    sets = {
        {
            key = "fury", name = "Fury DPS", short = "Fury", tag = "F", color = "c080ff", weapons = "DW", vary = 0.2,
            notes = "dual wield vs. bosses; 8% hit, then half value to 15%",
            weights = { ap = 1, crit = 25, hit = 22, sta = 0.1, expertise = 10, mhDps = 14, ohDps = 7 },
            caps = { hit = { { to = 8, m = 1 }, { to = 15, m = 0.5 }, { m = 0.05 } },
                     expertise = { { to = 6.5, m = 1 }, { to = 14, m = 0.4 }, { m = 0 } } },
        },
        {
            key = "fp", name = "Fury Tank", short = "F-Tank", tag = "FT", color = "ffb040", weapons = "DW", vary = 0.2,
            aliases = { "ftank", "furytank", "furyprot" },
            notes = "dual-wield tanking: threat first (8% hit, then half value to 15%), then stamina and armor",
            weights = { ap = 1, crit = 18, hit = 22, sta = 0.9, armor = 0.05, def = 0.3,
                        dodge = 4, parry = 4, expertise = 12, mhDps = 10, ohDps = 6 },
            caps = { hit = { { to = 8, m = 1 }, { to = 15, m = 0.5 }, { m = 0.05 } },
                     expertise = { { to = 6.5, m = 1 }, { to = 14, m = 0.4 }, { m = 0 } } },
        },
        {
            key = "prot", name = "Prot Tank", short = "Prot", tag = "P", color = "4da6ff", weapons = "SHIELD", vary = 0.2,
            aliases = { "tank", "raid", "dungeon", "trash" },
            notes = "one-hander and shield, threat first: expertise to 6.5% and hit to 8%, then crit and strength, then stamina",
            -- Wowhead's Forever "Offensive Priority" for Protection, which the Fight Club Discord points
            -- tanks to (the user's screenshot, 23 Nov 2026): expertise to 6.5% > hit to 8% > expertise
            -- to 14% > crit > attack power / strength > stamina > agility > block value > defense >
            -- armor > parry > dodge > block chance. The same Wowhead page gives the top of the list in
            -- attack-power terms, used here directly: 1% expertise 115 AP (46 past the soft cap),
            -- 1% hit 60 AP, 1% crit 34 AP. Everything below crit is placed to keep the list's order.
            weights = { ap = 1, expertise = 115, hit = 60, crit = 34, sta = 1.9, armor = 0.02, def = 0.6,
                        parry = 3, dodge = 2, block = 1, blockValue = 0.8, mhDps = 10 },
            caps = { hit = { { to = 8, m = 1 }, { m = 0.05 } },
                     expertise = { { to = 6.5, m = 1 }, { to = 14, m = 0.4 }, { m = 0 } } },
        },
        {
            key = "armspve", name = "Arms PvE", short = "A-PvE", tag = "AE", color = "ff9a5a", weapons = "2H", vary = 0.2,
            aliases = { "pve", "armsdps" },
            notes = "two-hander vs. bosses: hit to 8% comes first, then crit and attack power",
            weights = { ap = 1, crit = 22, hit = 30, sta = 0.1, expertise = 12, mhDps = 14 },
            caps = { hit = { { to = 8, m = 1 }, { m = 0.05 } },
                     expertise = { { to = 6.5, m = 1 }, { to = 14, m = 0.4 }, { m = 0 } } },
        },
        {
            key = "arms", name = "Arms PvP", short = "A-PvP", tag = "A", color = "ff5a5a", weapons = "2H", vary = 0.2,
            aliases = { "pvp" },
            notes = "vs. level 60 players: 5% hit is the target",
            weights = { ap = 1, crit = 22, hit = 18, sta = 1.5, armor = 0.05, def = 0.5,
                        dodge = 8, parry = 8, expertise = 4, mhDps = 14 },
            caps = { hit = { { to = 5, m = 1 }, { m = 0.1 } } },
        },
        {
            key = "farm", name = "Farming", short = "Farm", tag = "FM", color = "9be06a", weapons = "SHIELD", vary = 0.2,
            aliases = { "farming", "solo", "gold" },
            notes = "soloing packs of low-level elites with a shield: stamina, armor and block first, hit barely counts",
            -- Asked for on 2 Dec 2026 for solo dungeon gold farms (Krol'dok Stronghold, Zul'Farrak):
            -- "minimizing hit% and prioritizing stam and armor", built around Julie's Dagger and
            -- Crest of Retribution. Those two are pinned by name; /sc unpin farm <item> releases one.
            -- The weights are a judgment call, not from a guide: the mobs are far below level 60, so
            -- they rarely dodge or get missed, and what kills a run is taking five mobs' damage at
            -- once. Stamina also feeds the self-healing talent, which heals a share of max health.
            -- Hit is worth nothing here and there is no hit target (0.8.1): the first version valued
            -- hit a little up to 8%, and the window showed that as "Hit x / 8%", which read as a goal.
            weights = { ap = 1, crit = 14, hit = 0, expertise = 6, sta = 3, armor = 0.08, def = 1,
                        parry = 6, dodge = 6, block = 4, blockValue = 2.5, mhDps = 3 },
            pinNames = { "Julie's Dagger", "Crest of Retribution" },
        },
    },
}
