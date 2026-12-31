# Healer Auras (DaylightUI Plugin)

**A healer's HUD around your character, in Daylight UI's look, and a coach that teaches you to heal better.** For WoW Forever.

Everything a healer watches sits on one ring around your character: your shield, your threat, your mana and the tank's health. Click a square to cleanse anyone in your group or raid, or the big alert when the tank needs it. See where your Prayer of Mending is at a glance. After every fight, Heal Stats shows how it went and the coach tells you what to do better next time.

## The ring

- **Tank** (above): the tank's health in your color theme's high, getting low and low, with **heals on their way** and your **HoT healing still to come** drawn past it. It **flashes** when they drop fast and changes color with **"STUNNED 3s"** when they're stunned, feared or polymorphed. The tank is found for you: their role, else whoever is holding the mobs, else a warrior, paladin or druid.
- **Shield** (right): your Power Word: Shield draining as it absorbs, tinted while Weakened Soul is on you.
- **Threat** (left): how close you are to pulling a mob off the tank, on the mob you're closest to pulling. Safe, a warning (pulsing), then danger.
- **Mana** (below): your mana, the **five-second rule** (dim while your regen is paused), and in a fight how long it lasts at your pace. Out of a fight under half mana it shows anyway, shading toward red with **Drink**; while you drink it refills with the time until full.

- **Second tank** in raids: on its own piece, found by role, the raid's main tank mark, or who else is holding mobs.

Every piece is plates on a true circle: the same size and spacing everywhere, as big as you like (**Ring size**), pieces sharing a side stacked as concentric rings or bundled into one shape. Each piece can sit on any side, have its own size, and show always, in a fight, in a group, or in dungeons and raids (the default). When you're not healing (your role, else your talents), you choose which pieces still show.

**Not a ring?** A **Half ring** puts every piece side by side on one arc, and a **Stack** gives each a straight bar with its name and number, below, above or beside you. **In raids** can switch to another one, like a half ring above you so raid frames fit under you.

## Cleanse squares

A small square for each person in your group or raid, like a mini raid frame made for cleansing:

- **Left-click or right-click** casts your cleanses on them (a priest's Dispel Magic and Abolish Disease; druids, paladins, shamans and mages get theirs). Nothing to set up.
- Each square sits dim in the person's class color and **lights up** with the debuff's icon, a border in its color and **L** or **R** for the click that removes it. The game's own aura display does it, so it works mid-fight.
- **Laid out like Daylight UI's raid frames:** squares per row, rows or columns first, growing any way, each raid group on its own row, in the same order as your party and raid frames.
- **Filter bar:** cleanse just who matters: All, Mine (your group), **Tanks**, **Healers**, or any mix of groups 1 to 8 (All, Tanks or Healers in a party). It works mid-fight, and stays hidden until you point at the squares.

**Tank dispel alert:** when the tank is stunned, feared, asleep, polymorphed or charmed by something you can remove, a big icon pops up beside the tank's arc, glowing in the debuff's color, with its type (MAGIC, DISEASE...) and which click removes it. Click it to dispel the tank, without targeting them. Solo, it shows your own removable debuffs in the same spot. Between fights it only takes clicks while there's something to remove.

## Prayer of Mending tracker

- **Where it is:** a big yellow-orange icon on the party or raid frame of whoever holds your Prayer of Mending, with the **jumps left** in big numbers and its time as a swipe. It follows the buff as it jumps, mid-fight too. Put it anywhere on the health bar (a 3 x 3 grid), floating over the edge or inside, at the size you like.
- **On a pet:** pets don't get a frame, so when it jumps to one a notice shows just above your party or raid frames: **"on Gunpriest's pet"**. Click it to target the pet; right-click casts a heal of your choice on it (Flash Heal rank 1 to start) without changing your target.

## Make it yours

- **Twelve styles:** Plates (short glowing rungs), Ribbon (one solid band), Pips (big round dots), Hairline (a thin glowing line), Neon (white-hot rungs in a halo), Blocks (rounded segments), Daylight bar (your bar texture, bent round), Comet (a glowing head riding the fill), Gradient, Gauge outline, Dial (ticks and a needle) and Shards (slanted segments).
- **Six color themes** for high, getting low and low on the tank's health, your threat and your mana: Daylight UI's own, Classic, Colorblind, Ember, Frost and Quiet.
- **Fade along the bar:** a tail that brightens toward the fill's end, soft ends that feather off, or both.
- **Daylight UI's own fade:** fade out of combat, in combat or until mouseover, as far and as late as you like, like the rest of your UI.

## HoT prediction

The healing your Renew (and group members' HoTs) still has to do, drawn on Daylight UI's health bars in its own color and pattern, apart from incoming heals.

## Heal Stats and the coach

After every fight, a small window, drawn more than written. Fold its two sections on their own:

- **Stats:** **healing per mana** big, against **your usual**, with a graph of your last fights; a
  bar per heal (what landed, the overheal past it) with its per mana and casts; your **healing mix**
  and **where your mana went** as stacked bars; **casting**, **regen** and how low the tank got.
- **Coach:** the tips that would have saved you the most mana, from your own numbers: a smaller rank
  of the same heal that would have done, a HoT overhealing, pushback on a lot of your heals, a fight
  below your usual for its length, a tank that dropped too low. A clean fight says what went well.
- **Dungeon tab:** in a dungeon or raid, the run so far; tap any fight's bar to see it as it ended.
- **Run summary** when you leave: the whole run and your habits (the tips that came up most). Runs
  survive reloads.

It can pop up after fights, shrink to a slim bar between them, or stay on screen.

## And

- **Rez list** after a wipe: who's waiting, released or already being rezzed. Click to target.
- **Callouts** (off to start): tell your group when you drink, or run low on mana.
- **Test frame:** the settings page's switch shows everything on screen with sample numbers, so you can design it out of a fight. The page has a live preview too, with chips to switch between the ring and the cleanse squares.

## Settings

`/dui` → **Plugins → Healer Auras**, or `/dui aura`: four tabs (Ring, Pieces, Heal Stats + Coach, Group), with a Fine-tune card for each piece's size and place. Move it with `/dui unlock`, or line it up with Daylight UI's proc alerts. `/dui aura debug` and `/dui aura coach debug` print what the game tells the plugin, for bug reports.

## Notes

WoW Forever hides some numbers from addons in dungeons (your mana, the tank's health) and closes the combat log. The bars still draw those numbers through the game's own status bars and color curves; a few extras (the mana countdown, the tank's fast-drop flash and lowest point) work only where the game shows them. The coach reads the game's own meter after each fight; overheal isn't reported by the game, so it isn't shown.

This is an **alpha**: please report anything odd on [GitHub](https://github.com/gregorskii/DaylightHealerAuras/issues).

## Credits

The curved plates, the shield tracking and the HoT prediction are adapted from **HALO** by Broles (MIT). Licensed GPL-3.0.
