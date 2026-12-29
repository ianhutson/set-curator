<div align="center">

# ⚔️ SetCurator

**Your best gear for every spec, picked from what's already in your bags and bank.**

A gear-set optimizer for **WoW Forever** (Classic+) · Interface 16001 · v1.0.0

[GitHub](https://github.com/ianhutson/set-curator) · [Report a bug](https://github.com/ianhutson/set-curator/issues) · [Releases](https://github.com/ianhutson/set-curator/releases)

</div>

---

## ✨ What it does

SetCurator reads every piece of gear you own (equipped, bags and bank) and works out the best set for each of your specs, using published stat weights from the Forever theorycrafting sites.

| | |
|---|---|
| 🛡️ **Best-in-bag sets** | One optimized set per spec, with hit and expertise caps handled properly |
| ⚖️ **Real stat weights** | Timesaver, Naowh sims, ForeverDB and Method, switchable per set |
| ✏️ **Weights editor** | Change any weight, target or source, or make your own named sets |
| 💎 **Trinkets mode** | Ranks trinkets by MythicSim's simulated DPS gain (toggle on/off) |
| 💰 **Sell list** | Marks gear that's in no set as SELL, and never marks set pieces, pins or wishlist items |
| 🎁 **Quest rewards** | Highlights the reward that upgrades a set |
| 🔘 **Set bar** | One-click buttons to put each set on |
| 🏦 **Banking** | Choose which sets you carry; at the bank, one click moves everything where it belongs |

---

## 🧙 Classes and sets

| Class | Sets |
|---|---|
| **Warrior** | Fury · Fury Tank · Protection · Arms PvE · Arms PvP · Farming |
| **Priest** | Shadow Raid · Shadow Dungeon · Shadow PvP · Healing PvE · Healing PvP |
| **Mage** | Arcane · Fire · Frost, in PvE and PvP |
| **Warlock** | Affliction · Demonology · Destruction, in PvE and PvP |
| **Rogue** | Combat · Assassination · Subtlety, in PvE and PvP |
| **Hunter** | Beast Mastery · Marksmanship · Survival, in PvE and PvP |
| **Druid** | Balance · Feral Cat · Feral Bear · Restoration · Balance PvP · Feral PvP · Restoration PvP |
| **Shaman** | Elemental · Enhancement · Restoration, in PvE and PvP |
| **Paladin** | Holy · Protection · Retribution, in PvE and PvP |

**Hit targets:** 17% spell and 8% melee/ranged against raid bosses, 6% spell in Shadow Dungeon, and 4% spell and 5% melee in PvP.

---

## ✏️ The editor

Open it with **`/sc edit`** or the **Edit weights** button in the main window.

- **Source:** switch between the weight sources for the set (hover to see the links)
- **Weights:** every stat is editable; your edits show in orange, and **Undo my edits** resets them
- **Targets:** hit target, hit from talents and expertise target
- **Your own sets:** **New set from this** copies the set you're viewing under any name you like. You can rename it, delete it or give it its own weapon setup.

> Percent stats (hit, crit, haste, expertise, dodge, parry and block) are weighted **per 1%**. Everything else is weighted per point.

---

## 💎 Trinkets mode

Toggle it with the **Trinket sims** checkbox or **`/sc trinkets on|off`**.

When it's on, every trinket that MythicSim has simulated for your spec counts as its simulated DPS gain instead of its tooltip stats, so proc and on-use trinkets are ranked properly. Trinkets without a sim, and all trinkets in healer and PvP sets, use their tooltip stats.

---

## 📦 Install

**CurseForge app:** search for *SetCurator* and install the Forever version.

**Manual:** download the latest zip from [Releases](https://github.com/ianhutson/set-curator/releases) and extract the `SetCurator` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

Then restart the game, or type `/reload` if it was already running.

---

## ⌨️ Commands

| Command | What it does |
|---|---|
| `/sc` | Open the window |
| `/sc edit [set]` | Weights editor |
| `/sc source <set> [id]` | Show or switch a set's weight source |
| `/sc newset <name> [from <set>]` | Make your own set |
| `/sc delset <set>` | Delete one of your sets |
| `/sc trinkets on\|off` | Trinkets mode |
| `/sc remind on\|off` | Dungeon reminders; also `dawn on\|off`, `ony on\|off`, `test strat\|ony\|other` |
| `/sc equip <set>` | Put a set on from your bags |
| `/sc bar` | Set buttons: `lock` · `unlock` · `reset` · `hide <set>` · `show <set>` |
| `/sc bank` | At the bank, move set gear where it belongs |
| `/sc why [item]` | How an item was read and what it lost to |
| `/sc keep [item]` / `unkeep` | Never mark it SELL |
| `/sc pin <set> [item]` / `unpin` | Force an item into a set |
| `/sc weights <set> [stat value]` | Show or change weights from chat |
| `/sc target <set> <hit\|expertise> <value>` | Move a target |
| `/sc base hit <value>` / `base reset` | Override your base hit |
| `/sc off <set>` / `on <set>` | Turn a set off or on |
| `/sc help` | Everything else |

---

## 📚 Sources

| Source | Used for |
|---|---|
| [Timesaver](https://timesaver.gg) | PvE stat weights at level 60 (default) |
| [Naowh](https://naowh.gg/forever/stat-weights) | Simulated stat weights (alternative) |
| [ForeverDB](https://foreverdb.net) | PvP stat weights |
| [Method](https://www.method.gg) | Feral Bear weights |
| [MythicSim](https://mythicsim.com/wow-forever/best-trinkets) | Trinket rankings |
| [SwingTimer](https://swingtimer.com) | DPS-per-stat values for the trinket conversion |

SetCurator isn't affiliated with any of these sites. The numbers are their December 2026 Forever data.

---

## 📝 Changelog

### 1.1.0
- Dungeon reminders: entering Stratholme, Scholomance or Naxxramas without your Argent Dawn trinket, or Onyxia's Lair without the Drakefire Amulet, brings up a one-click button to put it on. Entering any other instance with one still equipped offers your set's own trinket or neck back. `/sc remind off` turns it off.
- The Drakefire Amulet is never marked SELL

### 1.0.1
- Right-click the set bar's handle for a new **Settings** button that opens the sets and weights editor
- Fixed: a number typed in the editor could be saved to the wrong set if you switched sets without pressing Enter

### 1.0.0
- All nine classes, with 54 default sets
- Weight sources per set: Timesaver, Naowh sims, ForeverDB PvP, Method
- Weights editor window, and your own sets with custom names
- Trinkets mode, using MythicSim sims (toggle)
- Tooltips now read spell school damage, ranged attack power and haste
- The banking window opens on the right side of the screen
- Window tabs wrap when a class has many sets

---

<div align="center">

Made by **Yan Hut** · Found a bug or a wrong pick? [Open an issue](https://github.com/ianhutson/set-curator/issues) and include the output of `/sc why [item]`.

</div>