# TonyTools

Vickus's personal World of Warcraft addon for WoW Forever (interface 16001).

![The data bar along the top of the screen, with the XP bar under it](screenshots/databar.png)

![The settings window (/tony)](screenshots/settings.png)

## Install

1. Download `TonyTools-x.y.z.zip` from the latest release:
   https://github.com/vanzylv/TonyTools/releases/latest
2. Unzip it into your AddOns folder, so you end up with `Interface\AddOns\TonyTools\TonyTools.toc`.
   For WoW Forever that's usually:

```
C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\
```

3. Restart the game (or `/reload` if you're updating). Type `/tony` in game for settings.

Settings are saved per character. Hunter features (aspect, ammo and pet warnings, aspect icon,
ammo on the bar) only load on hunters.

## Features

- **Per character:** settings, the todo list and frame positions are saved separately for each character.
- **Hunter module (hunters only):** warnings for no aspect, low ammo, no pet or dead pet; the aspect icon; the ammo field on the bar. None of it is built on other classes, and its settings and commands are hidden there.
- **Any class:** fishing pole equipped in combat, not Well Fed, not Well Rested or under 3 stacks (the Cozy Sleeping Bag's XP buff, shown as e.g. "WELL RESTED 1/3"; only shown out of combat, below max level, when the bag is in your bags).
- **Aspect icon (hunters):** movable and lockable. Flashes red in combat with Aspect of the Cheetah or Pack.
- **Data bar:** centred at the top of the screen; it sizes itself to fit its fields.
  - **Guild:** members online. Click opens the guild window.
  - **Bags:** free bag slots. Click opens bags.
  - **Gold:** money carried. The tooltip shows the exact amount and the change this session.
  - **Ammo (hunters):** total of your equipped ammo across all bags (orange/red near your low-ammo threshold), plus `+N` for other ammo you carry.
  - **Quests:** quest count out of the cap, plus how many are complete (the tooltip lists them with their XP).
  - **Professions:** one stacked field. Hover it to drop down the list, and click a profession to open its window.
  - **Durability:** overall and the most damaged item.
  - **Todo:** item count.
  - **Ping:** home (local) and world latency in ms, with a signal-bar icon.
  - **Hearthstone:** icon only, lit when ready; greyed with a countdown while on cooldown. Click uses it.
  - **Right-click:** right-click anywhere on the bar for settings.
- **XP bar:** thin bar under the data bar showing XP, rested XP, completed-quest XP and 20 ticks. At max level it shows the reputation you're watching instead (tick *Show as Experience Bar* on a faction in the Reputation tab), coloured by standing. Untick *XP bar under it* to hide it completely.
- **Todo list:** opened from the minimap button.
- **Masque support (optional):** if you have [Masque](https://www.curseforge.com/wow/addons/masque) installed, the bar icons and aspect icon can be skinned in Masque under *TonyTools*. Without it, TonyTools uses its own simple icon style. Masque isn't included in the zip; install it separately if you want it.

## Commands

```
/tony                 open settings
/tony bar             toggle the data bar
/tony xp              toggle the XP bar
/tony rep             toggle showing reputation at max level
/tony blizzxp         hide Blizzard's XP bar (showing it again needs /reload)
/tony todo [text]     open the todo list, or add an item
/tony fed             toggle the Well Fed warning
/tony rested          toggle the Well Rested (sleeping bag) warning
/tony cheetah         toggle the Cheetah/Pack combat flash (hunters)
/tony aspecticon [n]  toggle the aspect icon, or set its size (hunters)
/tony buffs           list your buffs (debugging)
/tony debug           profession/data bar diagnostics
/tony resetpos        reset frame positions
/tony lock | unlock
```

## Saved settings

Settings live in `TonyToolsCharDB` (per character). Up to 0.9.15 they were shared by the whole
account in `TonyToolsDB`; the first hunter to log in after updating takes those over, and the old
table is kept as a backup.
