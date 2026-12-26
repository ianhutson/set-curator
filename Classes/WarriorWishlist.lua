-- SetCurator: warrior pre-raid wishlists. No trinket lists yet (the sets do judge trinkets).
-- Each entry: { item name, where it comes from, source number, tag, faction ("Alliance"/"Horde") }
--   tag: "BiS" = that source's pick for the slot, "alt" = its alternative, "pick" = a one-per-slot list's pick
-- Sources (see sources[] below):
--   1 ConquestCapped, Forever Protection Warrior BiS (updated 13 Nov 2026)
--   2 ConquestCapped, Forever Fury Warrior BiS, shared with Arms (updated 15 Nov 2026)
--   3 wowtbc.gg, Forever Protection Warrior pre-raid list
--   4 wowtbc.gg, Forever Fury Warrior pre-raid list
local _, ns = ...
local W = ns.Classes.WARRIOR

W.wishSources = {
    { name = "ConquestCapped: Forever Prot BiS (13 Nov)", url = "https://conquestcapped.com/guides/wow-forever/wow-forever-protection-warrior-bis/" },
    { name = "ConquestCapped: Forever Fury & Arms BiS (15 Nov)", url = "https://conquestcapped.com/guides/wow-forever/wow-forever-fury-warrior-bis/" },
    { name = "wowtbc.gg: Forever Prot pre-raid", url = "https://wowtbc.gg/warcraftforever/bis-list/protection-warrior/" },
    { name = "wowtbc.gg: Forever Fury pre-raid", url = "https://wowtbc.gg/warcraftforever/bis-list/fury-warrior/" },
}

W.wishSlots = { "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET", "FINGER", "TRINKET", "MAINHAND", "OFFHAND", "RANGED" }

-- Armor, jewelry and ranged shared by Fury and Arms (source 2).
local damageArmor = {
    HEAD = { { "Mask of the Unforgiven", "The Unforgiven, Stratholme", 2, "BiS" },
             { "Helm of Valor", "Darkmaster Gandling, Scholomance", 2, "alt" },
             { "Lionheart Helm", "Blacksmithing (plans: no source yet)", 2, "alt" } },
    NECK = { { "Mark of Fordring", "Quest: In Dreams, Eastern Plaguelands", 2, "BiS" },
             { "Beads of Ogre Might", "Quest: Falrin's Vendetta, Dire Maul", 2, "alt" } },
    SHOULDER = { { "Truestrike Shoulders", "Pyroguard Emberseer, Upper Blackrock Spire", 2, "BiS" },
                 { "Spaulders of Valor", "Warchief Rend Blackhand, Upper Blackrock Spire", 2, "alt" } },
    BACK = { { "Howler's Furs", "Pix Xizzix, Booty Bay (75 Tarnished Undermine Real)", 2, "BiS" },
             { "Cloak of the Honor Guard", "Arathi Basin reward (better once hit is capped)", 2, "alt" },
             { "Deathguard's Cloak", "Arathi Basin reward (better once hit is capped)", 2, "alt" } },
    CHEST = { { "Timbermaw Tunic", "Leatherworking 300 (BoE)", 2, "BiS" },
              { "Breastplate of Heroism", "Tier 0.5 quest chain", 2, "alt" },
              { "Savage Gladiator Chain", "Gorosh the Dervish, Blackrock Depths", 2, "alt" } },
    WRIST = { { "Battleborn Armbraces", "Warchief Rend Blackhand, Upper Blackrock Spire", 2, "BiS" },
              { "Berserker Bracers", "Exalted: Silverwing Sentinels / Warsong Outriders", 2, "alt" },
              { "Vambraces of the Sadist", "Timmy the Cruel, Stratholme", 2, "alt" } },
    HANDS = { { "Theramore Gauntlets", "Exalted: Theramore Expeditionary Force", 2, "BiS", "Alliance" },
              { "Raider Gauntlets", "Exalted: Darkspear Raiders", 2, "BiS", "Horde" },
              { "Devilsaur Gauntlets", "Leatherworking (BoE)", 2, "alt" } },
    WAIST = { { "Brigam Girdle", "General Drakkisath, Upper Blackrock Spire", 2, "BiS" },
              { "Valiant's Waistguard", "Pix Xizzix, Booty Bay (100 Tarnished Undermine Real)", 2, "alt" } },
    LEGS = { { "Sentinel's Plate Legguards", "Exalted: Silverwing Sentinels", 2, "BiS", "Alliance" },
             { "Outrider's Plate Legguards", "Exalted: Warsong Outriders", 2, "BiS", "Horde" },
             { "Legplates of Reinforced Crystal", "Nanaya, The Shaper's Terrace", 2, "alt" },
             { "Devilsaur Leggings", "Leatherworking (BoE)", 2, "alt" } },
    FEET = { { "Boots of Heroism", "Quest: Anthion's Parting Words (end of Tier 0.5)", 2, "BiS" },
             { "Battlechaser's Greaves", "Trash, Blackrock Depths", 2, "alt" } },
    FINGER = { { "Don Julio's Band", "Exalted: Stormpike Guard / Frostwolf Clan", 2, "BiS" },
               { "Blackstone Ring", "Princess Theradras, Maraudon", 2, "BiS" },
               { "Cutthroat's Signet", "Pix Xizzix, Booty Bay (75 Tarnished Undermine Real)", 2, "alt" },
               { "Magni's Will", "Quest: The Princess's Surprise", 2, "alt", "Alliance" },
               { "Thrall's Resolve", "Quest: The Princess Saved?", 2, "alt", "Horde" } },
    RANGED = { { "Satyr's Bow", "Zevrim Thornhoof, Dire Maul", 2, "BiS" },
               { "Riphook", "Shadow Hunter Vosh'gajin, Lower Blackrock Spire", 2, "alt" },
               { "Bloodseeker", "Alterac Valley quests", 2, "alt" } },
}

local function copy(t)
    local o = {}
    for k, list in pairs(t) do
        o[k] = {}
        for i, e in ipairs(list) do o[k][i] = e end
    end
    return o
end

local function add(list, slot, entry)
    list[slot] = list[slot] or {}
    for _, e in ipairs(list[slot]) do
        if e[1] == entry[1] then return end   -- already listed by another source
    end
    table.insert(list[slot], entry)
end

----------------------------------------------------------------------------------------------------
-- Prot PvE: ConquestCapped's list, plus wowtbc.gg's picks it doesn't already have.
----------------------------------------------------------------------------------------------------
local prot = {
    HEAD = { { "Enchanted Thorium Helm", "Blacksmithing 300 (Plans: Enchanted Thorium Helm)", 1, "BiS" },
             { "Helm of Heroism", "Tier 0.5 quest: Saving the Best for Last", 1, "alt" },
             { "Helm of Valor", "Darkmaster Gandling, Scholomance", 1, "alt" },
             { "Lionheart Helm", "Blacksmithing 300 (plans from raid/world bosses)", 1, "alt" } },
    NECK = { { "Horn of Ve'han", "Quest: Work Well Done, Mount Hyjal", 1, "BiS" },
             { "Medallion of Grand Marshal Morris", "World drop", 1, "alt" },
             { "Talisman of Evasion", "War Master Voone, Lower Blackrock Spire", 1, "alt" },
             { "Beads of Ogre Might", "Quest: Falrin's Vendetta, Dire Maul", 1, "alt" } },
    SHOULDER = { { "Stockade Pauldrons", "World drop", 1, "BiS" },
                 { "Theramore Spaulders", "Exalted: Theramore Expeditionary Force", 1, "alt", "Alliance" },
                 { "Darkspear Spaulders", "Exalted: Darkspear Raiders", 1, "alt", "Horde" },
                 { "Spaulders of Valor", "Warchief Rend Blackhand, Upper Blackrock Spire", 1, "alt" },
                 { "Spaulders of Heroism", "Tier 0.5 quest: Anthion's Parting Words", 1, "alt" } },
    BACK = { { "Redoubt Cloak", "Mizzle the Crafty, Dire Maul North", 1, "BiS" },
             { "Stalwart Cloak", "Pix Xizzix, Booty Bay (75 Tarnished Undermine Real)", 1, "alt" },
             { "Premier Sergeant's Cape", "PvP vendor, rank 3", 1, "alt" },
             { "Cloak of Warding", "Tailoring (BoE)", 1, "alt" } },
    CHEST = { { "Deathbone Chestplate", "Scholomance", 1, "BiS" },
              { "Ornate Adamantium Breastplate", "Quest: In Dreams, Western Plaguelands", 1, "alt" },
              { "Enchanted Thorium Breastplate", "Blacksmithing 300 (Plans: Enchanted Thorium Breastplate)", 1, "alt" },
              { "Breastplate of Heroism", "Tier 0.5 quest: Saving the Best for Last", 1, "alt" } },
    WRIST = { { "Bracers of Heroism", "Tier 0.5 quest: An Earnest Proposition", 1, "BiS" },
              { "Vigorsteel Vambraces", "Darkmaster Gandling, Scholomance", 1, "alt" },
              { "Sentinel's Wristguards", "Blacksmithing 225 (Honored: Azeroth Commerce Authority / Durotar Supply and Logistics)", 1, "alt" } },
    HANDS = { { "Deathbone Gauntlets", "Scholomance", 1, "BiS" },
              { "Sentinel's Gloves", "Blacksmithing 250 (plans from Zul'Farrak bosses)", 1, "alt" },
              { "Stronghold Gauntlets", "Blacksmithing 300 (plans from raid/world bosses)", 1, "alt" },
              { "Stonegrip Gauntlets", "World drop", 1, "alt" } },
    WAIST = { { "Deathbone Girdle", "Scholomance", 1, "BiS" },
              { "Belt of Heroism", "Tier 0.5 quest: Just Compensation", 1, "alt" },
              { "Brigam Girdle", "General Drakkisath, Upper Blackrock Spire", 1, "alt" } },
    LEGS = { { "Deathbone Legguards", "Scholomance", 1, "BiS" },
             { "Enchanted Thorium Leggings", "Blacksmithing 300 (Armorsmith)", 1, "alt" },
             { "Sentinel's Plate Legguards", "Exalted: Silverwing Sentinels", 1, "alt", "Alliance" },
             { "Outrider's Plate Legguards", "Exalted: Warsong Outriders", 1, "alt", "Horde" },
             { "Azerothium Legplates", "Blacksmithing 300 (Plans: Azerothium Legplates)", 1, "alt" } },
    FEET = { { "Deathbone Sabatons", "Scholomance", 1, "BiS" },
             { "Boots of Heroism", "Tier 0.5 quest: Anthion's Parting Words", 1, "alt" },
             { "Ribsteel Footguards", "Urok Doomhowl, Lower Blackrock Spire", 1, "alt" },
             { "Furbolg Berserker's Boots", "Blackmaw Hold (rare drop)", 1, "alt" } },
    FINGER = { { "Ring of Awareness", "Pix Xizzix, Booty Bay (75 Tarnished Undermine Real)", 1, "BiS" },
               { "Ring of Demonic Potency", "Alzzin the Wildshaper, Dire Maul East", 1, "BiS" },
               { "Naglering", "Golem Lord Argelmach, Blackrock Depths", 1, "alt" },
               { "Don Julio's Band", "Exalted: Stormpike Guard / Frostwolf Clan", 1, "alt" } },
    MAINHAND = { { "Thrash Blade", "Quest: Corruption of Earth and Seed, Maraudon", 1, "BiS" },
                 { "Ironfoe", "Emperor Dagran Thaurissan, Blackrock Depths", 1, "alt" },
                 { "Dal'Rend's Sacred Charge", "Warchief Rend Blackhand, Upper Blackrock Spire", 1, "alt" },
                 { "Ironwood Blade", "Blacksmithing 300 (plans not found yet)", 1, "alt" } },
    OFFHAND = { { "Draconian Deflector", "General Drakkisath, Upper Blackrock Spire", 1, "BiS" },
                { "Antique Bulwark", "Quest: Greater Friend of the Library (level 58)", 1, "alt" },
                { "Burrow Barricade", "Revered: Barkskin Burrow, Mount Hyjal", 1, "alt" },
                { "Force Reactive Disk", "Engineering 300", 1, "alt" },
                { "The Immovable Object", "Exalted: Stormpike Guard / Frostwolf Clan", 1, "alt" } },
    RANGED = { { "Gorewood Bow", "Quest: Order Must Be Restored / The Scarlet Oracle, Demetria (Eastern Plaguelands)", 1, "BiS" },
               { "Bloodseeker", "Alterac Valley quest: Hero of the Stormpike / Frostwolf", 1, "alt" } },
}
for slot, e in pairs({
    HEAD = { "Faceguard of Heroism", "Quest: Saving the Best for Last", 3, "pick" },
    SHOULDER = { "Pauldrons of Heroism", "Quest: Anthion's Parting Words", 3, "pick" },
    CHEST = { "Chestguard of Heroism", "Quest: Saving the Best for Last", 3, "pick" },
    WRIST = { "Wristguards of Heroism", "Quest: An Earnest Proposition", 3, "pick" },
    HANDS = { "Heavy Thorium Gauntlets", "Blacksmithing", 3, "pick" },
    WAIST = { "Waistguard of Heroism", "Quest: Just Compensation", 3, "pick" },
    FEET = { "Sabatons of Heroism", "Quest: Anthion's Parting Words", 3, "pick" },
    OFFHAND = { "Jagged Obsidian Shield", "Blacksmithing", 3, "pick" },
}) do add(prot, slot, e) end
add(prot, "FINGER", { "Warden's Signet of Vigilance", "Exalted: The Watchers", 3, "pick" })
add(prot, "LEGS", { "Azerothium Legplates", "Blacksmithing", 3, "pick" })
add(prot, "MAINHAND", { "Ironwood Blade", "Blacksmithing", 3, "pick" })

----------------------------------------------------------------------------------------------------
-- Fury PvE: ConquestCapped's damage armor + dual-wield weapons, plus wowtbc.gg's picks.
----------------------------------------------------------------------------------------------------
local fury = copy(damageArmor)
fury.MAINHAND = { { "Dal'Rend's Sacred Charge", "Warchief Rend Blackhand, Upper Blackrock Spire (sword 2.80)", 2, "BiS" },
                  { "Ironfoe", "Emperor Dagran Thaurissan, Blackrock Depths (mace 2.40)", 2, "alt" },
                  { "Annihilator", "Blacksmithing (plans: Quartermaster Zigris, Lower Blackrock Spire) (axe 2.40)", 2, "alt" },
                  { "Stormstrike Hammer", "Revered: Stormpike Guard (mace 2.70)", 2, "alt" },
                  { "Felstriker", "Warchief Rend Blackhand, Upper Blackrock Spire (dagger 1.70)", 2, "alt" } }
fury.OFFHAND = { { "Dal'Rend's Tribal Guardian", "Warchief Rend Blackhand, Upper Blackrock Spire (sword 1.80)", 2, "BiS" },
                 { "Hedgecutter", "Guard Slip'kik / Guard Mol'dar, Dire Maul (axe 1.90)", 2, "alt" } }
for slot, e in pairs({
    HEAD = { "Lionheart Helm", "Blacksmithing", 4, "pick" },
    SHOULDER = { "Theramore Epaulets", "Exalted: Theramore Expeditionary Force", 4, "pick", "Alliance" },
    CHEST = { "Savage Gladiator Chain", "Gorosh the Dervish, Blackrock Depths", 4, "pick" },
    HANDS = { "Theramore Gloves", "Exalted: Theramore Expeditionary Force", 4, "pick", "Alliance" },
    WAIST = { "Radiant Girdle of the Dawn", "Vendors", 4, "pick" },
    LEGS = { "Titanic Leggings", "Blacksmithing", 4, "pick" },
    FEET = { "Savage Gladiator Greaves", "Anub'shiah, Blackrock Depths", 4, "pick" },
    MAINHAND = { "Annihilator", "Blacksmithing", 4, "pick" },
    OFFHAND = { "Bashguuder", "Ghok Bashguud, Lower Blackrock Spire", 4, "pick" },
}) do add(fury, slot, e) end
add(fury, "FINGER", { "Warden's Signet of Ferocity", "Exalted: The Watchers", 4, "pick" })

----------------------------------------------------------------------------------------------------
-- Arms PvP: no PvP list is published yet. ConquestCapped's Arms PvE list stands in.
----------------------------------------------------------------------------------------------------
local arms = copy(damageArmor)
arms.MAINHAND = { { "Nightfall", "Blacksmithing 300 (plans: Lokhtos Darkbargainer, Blackrock Depths) (3.50, 67 DPS)", 2, "BiS" },
                  { "Blackblade of Shahram", "General Drakkisath, Upper Blackrock Spire (very rare)", 2, "alt" },
                  { "Treant's Bane", "Gordok tribute chest, Dire Maul", 2, "alt" },
                  { "Hammer of Thundering Hooves", "Thunderhoof, The Shaper's Terrace", 2, "alt" },
                  { "Arcanite Reaper", "Blacksmithing (plans: Bannok Grimaxe, Lower Blackrock Spire)", 2, "alt" },
                  { "Flameslash Crescent", "Impaan the Imprisoner, Blackmaw Hold", 2, "alt" } }

for _, set in ipairs(W.sets) do
    if set.key == "prot" then set.wishlist = { slots = prot }
    elseif set.key == "fury" then set.wishlist = { slots = fury }
    elseif set.key == "armspve" then
        set.wishlist = { slots = arms }
    elseif set.key == "arms" then
        set.wishlist = { slots = arms, note = "No Arms PvP list is published yet; this is ConquestCapped's Arms PvE list." }
    elseif set.key == "fp" then
        set.wishlist = { slots = {}, note = "No Fury Tank list is published yet. Add your own: /sc wish add fp, then shift-click an item." }
    end
end
