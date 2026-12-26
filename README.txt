SetCurator 1.0.0 for WoW Forever (Classic+)
============================================

SetCurator builds your best gear set for each spec from the gear you own (equipped, bags and bank).
It marks what to sell, picks quest rewards, gives you one-click set buttons and moves set gear between
your bags and bank.

Every class has sets:
  Warrior  Fury, Fury Tank, Protection, Arms PvE, Arms PvP, Farming
  Priest   Shadow Raid, Shadow Dungeon, Shadow PvP, Healing PvE, Healing PvP
  Mage     Arcane, Fire, Frost (PvE and PvP each)
  Warlock  Affliction, Demonology, Destruction (PvE and PvP each)
  Rogue    Combat, Assassination, Subtlety (PvE and PvP each)
  Hunter   Beast Mastery, Marksmanship, Survival (PvE and PvP each)
  Druid    Balance, Feral Cat, Feral Bear, Restoration, Balance PvP, Feral PvP, Restoration PvP
  Shaman   Elemental, Enhancement, Restoration (PvE and PvP each)
  Paladin  Holy, Protection, Retribution (PvE and PvP each)

Weight sources (pick one per set in the editor):
  Timesaver      timesaver.gg Forever stat pages, level 60 (PvE default)
  Naowh sims     naowh.gg/forever/stat-weights, simulated per spec
  ForeverDB PvP  foreverdb.net PvP weights (PvP default)
  Method         method.gg (Feral Bear)
Percent stats (hit, crit, haste, expertise, dodge, parry, block) are weighted per 1%.
Hit targets: 17% spell hit and 8% melee/ranged hit for raid bosses, 4% spell and 5% melee for PvP.

Trinkets mode (on by default, /sc trinkets off to turn it off): in DPS and tank sets, a trinket that
MythicSim has simulated counts as its simulated DPS gain, turned into attack power, ranged attack
power or spell damage. Trinkets without a sim, and every trinket in healer and PvP sets, count for
their tooltip stats.

The editor (/sc edit, or "Edit weights" in the window):
  - switch the set's weight source; hover the button for the source links
  - change any weight; your edits are shown in orange and "Undo my edits" removes them
  - hit target, hit from talents, expertise target
  - "New set from this" makes your own set (any name), copied from the one shown; your sets can be
    renamed, deleted and given their own weapon choice

Commands
  /sc                 open the window
  /sc edit [set]      the weights editor
  /sc source <set> [id]   show or switch a set's weight source
  /sc newset <name> [from <set>]   your own set;  /sc delset <set>
  /sc trinkets on|off trinkets mode
  /sc equip <set>     put a set on
  /sc bar             set buttons (lock, unlock, reset, hide <set>, show <set>)
  /sc bank            at the bank: move set gear where each set is kept
  /sc why [item]      how an item was read and valued
  /sc keep / unkeep [item]   never mark it SELL
  /sc pin <set> [item] / unpin
  /sc weights <set> [stat value]  /sc target <set> <hit|expertise> <value>
  /sc base hit <value> | base reset
  /sc off <set> / on <set>
  /sc help            everything else

The banking window opens on the right side of the screen when you open your bank. Drag it anywhere
and it stays there.
