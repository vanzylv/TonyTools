# TonyTools

Vickus's personal World of Warcraft addon for WoW Forever (interface 16001).

![The data bar along the top of the screen](screenshots/databar.png)

![The same bar with a different background and border colour](screenshots/databar-teal.png)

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

- **Settings window:** shrinks to fit shorter screens.
- **Per character:** settings, the todo list and frame positions are saved separately for each character.
- **Scale (for smaller screens):** a *Scale* slider in `/tony` (50% to 150%) sizes the data bar, warnings, aspect icon and todo list. The mouse wheel works on the slider too, or use `/tony scale 80`. On a screen too narrow for the bar, the bar shrinks itself to fit, whatever the setting.
- **Look of the bar:** pick the bar's background colour and see-through-ness with the game's colour picker (the swatch under *Data bar* in `/tony`, or `/tony colour`); *Default* puts the original back. A thin border (green by default) runs round the bar and the XP / reputation bar. Its colour has its own swatch (or `/tony bordercolour`); turn it off with *Border round the bar* or `/tony border`.
- **Hunter module (hunters only):** warnings for no aspect, low ammo, no pet or dead pet; the aspect icon; the ammo field on the bar. None of it is built on other classes, and its settings and commands are hidden there.
  - **Cheetah / Pack in combat:** a blinking red warning at the top of the warning list while you're in combat with Aspect of the Cheetah or the Pack on (you get dazed when hit). Separate from the aspect icon's red flash; turn it off with *Warning: Cheetah/Pack in combat* or `/tony cheetahwarn`.
  - **Pet health low:** a blinking warning at the top ("PET AT 25% HEALTH!") while your pet is below a percentage you choose, 33% unless you change it. Set it in `/tony` under *Warn when pet health is low*, or `/tony pethealth 25`; `/tony pethealth` on its own shows the status; `/tony pethealth on` / `off` switches it. Works even with the *no pet* warning turned off. On WoW Forever's newer client the game can hide your pet's health from addons. TonyTools then asks for the health percentage instead. If that's hidden too, the game itself fades a "PET HEALTH LOW!" line in and out above the warnings (no sound or blink in that case, since the addon never learns the number). `/tony pethealth` shows which way it's working. It plays its own sound when the pet drops below (separate from the general *Play sounds* option): tick or untick *Play a sound*, click the sound button to step through Raid warning, Ready check, Alarm clock and Whisper (each plays so you can hear it), and tick *Repeat every few seconds while low* to keep it sounding every 4 seconds. Or `/tony petsound` (shows the status and the last sound played), `/tony petsound on` / `off`, `/tony petsound 3` (pick), `/tony petsound test`.
  - **Trueshot Aura missing:** once you've learned Trueshot Aura, a warning whenever it isn't on, in and out of combat (or only in combat if you tick *Only in combat*). A Trueshot Aura from another hunter counts. `/tony trueshot` turns it on or off.
- **Any class:** fishing pole equipped in combat, not Well Fed, not Well Rested or under 3 stacks (the Cozy Sleeping Bag's XP buff, shown as e.g. "WELL RESTED 1/3"; only shown out of combat, below max level, when the bag is in your bags; the buff only adds XP, so it stops at max level).
- **Sleeping bag countdown (any class):** while you lie on a Cozy Sleeping Bag (yours or a party member's), three small bars count down each Well Rested stack (a minute each), with the total under them. With 3 stacks already up it counts down the minute that refreshes them. It sits under the warnings, moves with them, and hides when you get up. The game doesn't say when a minute started, so the first stack is worked out from when you settle on the bag; after that it's exact. Turn it off with *Countdown while on the bag* or `/tony bagtimer off`; `/tony bagtimer test` shows a sped-up preview, and `/tony bagtimer` on its own says what the countdown can see. Below max level and out of combat only.
- **Well Rested reminder (any class):** "WELL RESTED ENDS IN 4:59", with a sound, 5 minutes before the buff runs out. Change the minutes (1 to 119) in `/tony` under *Remind me before it runs out*, or `/tony bagremind 10`. Out of combat, below max level, when the bag is in your bags.
- **Herb / mineral tracking (any class):** once you've learned Find Herbs (Herbalism) or Find Minerals (Mining), a reminder when it isn't on. Out of combat only, and it still shows while mounted. If you have both, either one counts (only one tracking can be on at a time). Turn it off with *Warn when not tracking herbs/minerals* or `/tony tracking`.
- **Shaman weapon imbue:** shamans who know an imbue (Rockbiter, Flametongue, Frostbrand or Windfury Weapon) get "NO WEAPON IMBUE" when their main-hand weapon has none, in and out of combat (or only in combat if you tick *Only in combat*). Not while mounted or dead. Any temporary enchant, such as a sharpening stone or oil, counts as covered, because the game can't tell them apart. Settings are in the *Shaman* section of `/tony` (shamans only), or `/tony imbue`.
- **Aspect icon (hunters):** movable and lockable. Flashes red in combat with Aspect of the Cheetah or Pack.
- **Data bar:** centred at the top of the screen; it sizes itself to fit its fields.
  - **Guild:** members online. Click opens the guild window.
  - **Bags:** free bag slots. Click opens bags.
  - **Gold:** money carried. The tooltip shows the exact amount and the change this session.
  - **Ammo (hunters):** total of your equipped ammo across all bags (orange/red near your low-ammo threshold), plus `+N` for other ammo of the same kind you carry. Checks the ammo fits the weapon: bows and crossbows need arrows, guns need bullets, so arrows left in the ammo slot after switching to a gun show *Wrong ammo*. Hidden with a thrown weapon or wand.
  - **Quests:** quest count out of the cap, plus how many are complete (the tooltip lists them with their XP).
  - **Professions:** one stacked field. Hover it to drop down the list, and click a profession to open its window. Once every profession (First Aid, Cooking and Fishing included) is at 300, the field leaves the bar.
  - **Durability:** overall and the most damaged item.
  - **Todo:** item count.
  - **Ping:** home (local) and world latency in ms, with a signal-bar icon.
  - **Hearthstone:** icon only, lit when ready; greyed with a countdown while on cooldown. Click uses it.
  - **Right-click:** right-click anywhere on the bar for settings.
- **XP bar:** thin bar under the data bar with 20 ticks. Left to right: your XP (purple), XP from completed quests waiting to be handed in (gold), then your rested XP (blue), each with a light line where it ends. At max level it shows the reputation you're watching instead (tick *Show as Experience Bar* on a faction in the Reputation tab), coloured by standing. Untick *XP / reputation bar under it* (or `/tony xp`) to turn it off completely; the bar and its border then end at the data bar.
- **Todo list:** opened from the minimap button. Tick an item to clear it. Use the up and down arrows on each item to put the list in priority order; shift-click an arrow to send an item straight to the top or bottom.
- **Masque support (optional):** skin the bar and aspect icons to match the rest of your UI. See [Masque support](#masque-support) below.

## Masque support

TonyTools works with [Masque](https://www.curseforge.com/wow/addons/masque), the addon that reskins action buttons and icons. Masque is optional, and it isn't included in the TonyTools zip. Install it separately (plus any skin packs you like) if you want it.

The data bar with a round Masque skin:

![Data bar with a round Masque skin](screenshots/databar.png)

**How to change the look**

1. Install Masque and, if you want more than its built-in skins, a skin pack from CurseForge.
2. In game, type `/masque` (or open *Options > AddOns > Masque*).
3. Open **TonyTools**. It has two groups you can skin separately:
   - **Data Bar**: every icon on the top bar, the Hearthstone included.
   - **Aspect Icon** (hunters): the movable aspect icon.
4. Pick a skin for each group. Masque also lets you change the backdrop, gloss and colours.

**Without Masque**, TonyTools gives the icons its own plain look: cropped icons with a thin black border. Everything else works the same.

The settings window (`/tony`) shows a line at the bottom saying whether Masque was found.

## Commands

```
/tony                 open settings
/tony bar             toggle the data bar
/tony xp              turn the XP / reputation bar on or off
/tony colour [reset]  pick the bar's background colour, or reset it to the default
/tony border          turn the border round the bar on or off
/tony bordercolour [reset]  pick the border colour, or reset it to the default
/tony rep             toggle showing reputation at max level
/tony scale [n]       show or set the scale, e.g. /tony scale 80 (50 to 150)
/tony blizzxp         hide Blizzard's XP bar (showing it again needs /reload)
/tony todo [text]     open the todo list, or add an item
/tony fed             toggle the Well Fed warning
/tony rested          toggle the Well Rested (sleeping bag) warning; also shows your level and the max level the addon sees
/tony bagtimer [on|off|test]  show the sleeping bag countdown's status, switch it, or preview it
/tony bagremind [on|off|n]  show the Well Rested reminder's status, switch it, or set the minutes, e.g. /tony bagremind 10
/tony errors [clear]   list warning checks that failed (e.g. in a raid), or clear the list
/tony tracking        toggle the herb / mineral tracking reminder
/tony imbue           toggle the weapon imbue warning (shamans)
/tony cheetah         toggle the Cheetah/Pack combat flash (hunters)
/tony cheetahwarn     toggle the blinking Cheetah/Pack-in-combat warning (hunters)
/tony pethealth [on|off|n]  show the pet health warning's status, switch it, or set its percentage, e.g. /tony pethealth 25 (hunters)
/tony petsound [on|off|n|test]  show the pet health sound's status, switch it, pick one (1-4), or hear it (hunters)
/tony trueshot        toggle the Trueshot Aura missing warning (hunters)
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

## If a warning looks wrong

Each warning check runs on its own: if one fails, the others keep updating and nothing gets stuck on screen. Inside raids and dungeons the game can hide some combat information from addons (such as your pet's health or your buffs). A check that can't get what it needs stays quiet rather than guessing. The first time a check fails, TonyTools says so once in chat. `/tony errors` lists what failed, where and whether you were in combat, and the list survives a `/reload`. Please include it when you report a problem.
