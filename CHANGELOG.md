# Changelog

## [0.2.0-alpha] - 2026-12-24

- **Settings in four tabs** (Ring, Pieces, Coach, Group), with rows that only matter for another choice
  hidden until they do. Each piece's card keeps what's its own; Order, Length, Distance, its number and
  Own plate size moved to one **Fine-tune** card with a piece picker. The heal coach is one choice:
  a window, a card, a chat line, or off. "When I'm not healing" is a switch on each piece.
- **Colors** (Look): six color themes for high, getting low and low on the tank's health, your threat
  and your mana, with the shield and the stunned tank to match: Daylight UI's, Classic, Colorblind,
  Ember, Frost, Quiet. Threat's own Colors setting is gone; a colorblind or classic choice carries over.
- **Opacity & fade** is now Daylight UI's own fade, with the same choices as its frames (Always, Fade
  out of combat, Fade in combat, Fade until mouseover; how far; the delay; on mouseover). Drinking,
  /dui unlock and the Test frame bring the aura back. Your Opacity and Out of a fight carry over.
- **Style** (Look): six looks for the ring's bars. Plates (as before), Ribbon (one solid band), Pips
  (big round dots), Hairline (a thin glowing line), Neon (white-hot rungs, empty plates as outlines)
  and Blocks (rounded segments), each with its own glow. A change shows at once, no reload.
- **Fade along the bar** (Look): Tail (the fill brightens toward its end, where the game shows the
  number), Soft ends (each piece feathers off at its tips), or both.
- **Hide when full out of a fight** now works in dungeons too, where the game hides your mana.
- The tank's "Heals on their way" and "HoT healing still to come" are one switch.

## [0.1.0-alpha] - 2026-12-24

First release.

- **One ring around your character** in Daylight UI's look: the **tank** above, your **shield** and
  **threat** to the sides, your **mana** below. Plates on a true circle, the same size and spacing on
  every piece; Ring size, Plate size, Roundness and Empty plates; each piece on any side, with its own
  length, size and distance; pieces sharing a side stacked as concentric rings or bundled into one shape.
  The numbers sit in the pieces, or at their ends.
- **Tank:** health with heals on their way and HoT healing still to come, a flash when it drops fast,
  and violet with "STUNNED 3s" when the tank is stunned, feared or polymorphed. Found by role, else by
  who's holding the mobs, else by class.
- **Shield:** your Power Word: Shield draining (from HALO's Aegis), tinted while Weakened Soul is on.
- **Threat:** how close you are to pulling, in Daylight UI's colors, green/orange/red or colorblind.
- **Mana:** the five-second rule, how long it lasts in a fight, a reminder to drink under half mana out
  of a fight (shading toward red), and the time until full while you drink.
- **When it shows:** always, in a fight, in a group, in dungeons and raids (the default) or never, for the
  whole aura or per piece; and what still shows when you're not healing (your role, else your talents).
- **HoT prediction** on Daylight UI's health bars (from HALO), in its own color and pattern.
- **Heal coach:** pops up when a fight ends (or stays up, or shrinks to a slim bar between fights):
  healing per mana for the fight against your usual and per heal rank, your healing mix, where your mana
  went, cleanses and how fast, casting and regen time, pushback, how low the tank got, and lessons from
  your own numbers.
- **Rez list** after a wipe, and opt-in **callouts** when you drink or run low on mana.
- **Test frame** (the settings page's switch) and a live preview on the settings page; line up with
  Daylight UI's proc alerts; `/dui aura`, `/dui aura debug`, `/dui aura coach debug`, `/aurahot`.
