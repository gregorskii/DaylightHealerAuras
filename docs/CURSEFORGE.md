# Healer Auras (DaylightUI Plugin)

**A healer's HUD around your character, in Daylight UI's look, and a coach that teaches you to heal better.** For WoW Forever.

Everything a healer watches sits on one ring around your character: your shield, your threat, your mana and the tank's health. After every fight, a small coach tells you what to do better next time.

## The ring

- **Tank** (above): the tank's health in your color theme's high, getting low and low, with **heals on their way** and your **HoT healing still to come** drawn past it. It **flashes** when they drop fast and changes color with **"STUNNED 3s"** when they're stunned, feared or polymorphed. The tank is found for you: their role, else whoever is holding the mobs, else a warrior, paladin or druid.
- **Shield** (right): your Power Word: Shield draining as it absorbs, tinted while Weakened Soul is on you.
- **Threat** (left): how close you are to pulling a mob off the tank, on the mob you're closest to pulling. Safe, a warning (pulsing), then danger.
- **Mana** (below): your mana, the **five-second rule** (dim while your regen is paused), and in a fight how long it lasts at your pace. Out of a fight under half mana it shows anyway, shading toward red with **Drink**; while you drink it refills with the time until full.

Every piece is plates on a true circle: the same size and spacing everywhere, as big as you like (**Ring size**), pieces sharing a side stacked as concentric rings or bundled into one shape. Each piece can sit on any side, have its own size, and show always, in a fight, in a group, or in dungeons and raids (the default). When you're not healing (your role, else your talents), you choose which pieces still show.

## Make it yours

- **Six styles:** Plates (short glowing rungs), Ribbon (one solid band), Pips (big round dots), Hairline (a thin glowing line), Neon (white-hot rungs in a halo) and Blocks (rounded segments).
- **Six color themes** for high, getting low and low on the tank's health, your threat and your mana: Daylight UI's own, Classic, Colorblind, Ember, Frost and Quiet.
- **Fade along the bar:** a tail that brightens toward the fill's end, soft ends that feather off, or both.
- **Daylight UI's own fade:** fade out of combat, in combat or until mouseover, as far and as late as you like, like the rest of your UI.

## HoT prediction

The healing your Renew (and group members' HoTs) still has to do, drawn on Daylight UI's health bars in its own color and pattern, apart from incoming heals.

## The heal coach

When a fight ends it pops up, folded; click it for the details:

- **Healing per mana** for the fight, against **your usual**, and for every heal rank.
- **Your healing mix:** direct, HoTs, group heals and shields.
- **Where your mana went:** heals, shields, cleanses, buffs, damage.
- **Cleanses:** how many, and how fast.
- **How the fight went:** time casting, time your regen ran, casts pushed back, heals stopped, how low the tank got.
- **Lessons**, most useful first, from your own numbers: a rank that heals far more per mana than another, a fight far less efficient than your usual (and where the mana went), regen that never got to run, casts pushed back, heals stopped, a tank that dropped too low. A lesson that comes back is marked *Again*, with the next one under it.

It can stay up, pop up then go, or pop up then shrink to a slim bar between fights.

## And

- **Rez list** after a wipe: who's waiting, released or already being rezzed. Click to target.
- **Callouts** (off to start): tell your group when you drink, or run low on mana.
- **Test frame:** the settings page's switch shows everything on screen with sample numbers, so you can design it out of a fight. The page has a live preview too.

## Settings

`/dui` → **Plugins → Healer Auras**, or `/dui aura`: four tabs (Ring, Pieces, Coach, Group), with a Fine-tune card for each piece's size and place. Move it with `/dui unlock`, or line it up with Daylight UI's proc alerts. `/dui aura debug` and `/dui aura coach debug` print what the game tells the plugin, for bug reports.

## Notes

WoW Forever hides some numbers from addons in dungeons (your mana, the tank's health) and closes the combat log. The bars still draw those numbers through the game's own status bars and color curves; a few extras (the mana countdown, the tank's fast-drop flash and lowest point) work only where the game shows them. The coach reads the game's own meter after each fight; overheal isn't reported by the game, so it isn't shown.

This is an **alpha**: please report anything odd on [GitHub](https://github.com/gregorskii/DaylightHealerAuras/issues).

## Credits

The curved plates, the shield tracking and the HoT prediction are adapted from **HALO** by Broles (MIT). Licensed GPL-3.0.
