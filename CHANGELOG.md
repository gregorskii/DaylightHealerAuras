# Changelog

## [Unreleased]
- **Coach on Renew:** after a fight of 20 seconds or more, when Renew healed well under your best direct heal per mana (70% or less, 3 casts or more), the coach says so and names the cheaper heal for top-ups ("Renew healed 1.1 per mana, Heal 2 2.6…"). Renew's ranks also get the rank tip, when the smaller rank heals more per mana. The run summary counts it as one habit.

- **Click the tank's name to target them:** a click on the tank's name (or health number) on the ring targets the tank. The dispel alert now sits past the name instead of over it, so a click there no longer casts your cleanse. `/dui aura debug` shows the name's click area.

## [0.3.5-alpha] - 2026-12-31
- **Prayer of Mending on a pet:** pets have no frame of their own here, so when your Prayer of Mending jumps to one, its icon (with the jumps left) shows just above the top-left of your party or raid frames with whose pet it is ("on Gunpriest's pet"), in a fight too. Click it to target the pet; right-click casts a heal on it without changing your target. Group > Prayer of Mending: "Notice when it's on a pet" (on by default), "Pet notice: right-click casts" (Flash Heal (Rank 1) at first; also Flash Heal, Lesser Heal, Heal (Rank 1), Renew, Power Word: Shield, Prayer of Mending or nothing), and left/right and up/down sliders to nudge it. With more than one pet in the group, each gets its own row there, so the click always goes to the right one (a pet called mid-fight shares the first row until the fight ends). `/dui aura pom` says whether it's on and how many pets it's watching.

- **Healers filter on the cleanse squares:** the filter bar has Healers next to Tanks, in raids and parties, to show just the healers' squares. A healer is anyone with the healer role, and you while you heal (groups often set no roles).

## [0.3.4-alpha] - 2026-12-30
- **Where your Prayer of Mending is:** a big yellow-orange icon (the spell's own color) on the party or raid frame of whoever holds it, with the jumps it has left and its time as a swipe. It follows the buff as it jumps, in a fight too, and follows each party or raid tile when it changes who it shows (Daylight UI re-sorts them on roster updates, mid-fight included). Group > Prayer of Mending sets its size, where on the health bar it sits (a 3 x 3 grid: top, middle or bottom row, left, middle or right) and whether it floats over that corner or edge (on) or sits inside the bar; priests only, on by default. The jump count is big and outlined so it reads at a glance. `/dui aura debug` says what it's watching, and `/dui aura pom` where each icon is and why one might not show.

- **Heal Stats window:** when the meter gives no overheal for any heal it now says "no overheal recorded" (the game often leaves overheal out, so it isn't "none"), and the Dungeon / Fight tab no longer runs into the title's fold sign.

- **Heal Stats tab on hover:** hidden until you point at the minimap panel, as Glowey's is, and it now shows with the mouse on the minimap itself, not only the panel's edge.

- **The dispel alert says what it is, bigger:** the icon is 60 px (was 40), and under it the debuff type in its color (MAGIC, DISEASE, POISON, CURSE) and which click removes it (click or right-click).

- **The dispel alert stays out of the mouse's way:** between fights its button only takes clicks while there's a debuff you can remove. In a fight it takes them throughout, since the game won't let it change then.

- **Your own debuffs solo, in the tank's spot:** out of a group, the tank dispel alert shows any debuff on you that you can remove, where the tank's would be, and a click casts your cleanse on you. It replaces the solo cleanse square. Tank > "Your own debuffs there when solo" turns it off (the solo square comes back).

- **Heal Stats is one panel:** Gear and Targets sit together beside the minimap, Gear on top (your stats in a two-column grid, then the best case, how long your mana lasts and what it sustains) and Targets under a rule. Targets are bars now: each fills to yours, a tick marks the target, and the bar is green on target or amber off it, with your number at the end. Sustained is a gold bar of the best case your mana keeps up. Point at either half for its tooltip; the tooltips sit beside the panel and the tab, as Glowey's do. "MP5 casting" is just "MP5" now.

- **Readable amounts on bars:** in the run summary and the Heal Stats window, the dark numbers inside a bar no longer have an outline that smeared them.

## [0.3.3-alpha] - 2026-12-28

- **Tank dispel alert:** when the tank is stunned, feared, asleep, polymorphed or charmed by something you can remove, a big icon of it pops up beside the tank's arc, glowing in its debuff color with DISPEL under it, and a sound plays (the second tank gets its own). Click it to remove it: left click casts your first cleanse on the tank, right click your second, as on the cleanse squares. It uses the game's own aura display with its crowd-control filter, so it works in a fight. Tank > Dispel alert and Dispel alert sound turn it off; `/dui aura debug` says what it's watching.

- **Heal Stats beside the minimap: Gear and Targets.** Two small boxes beside the minimap, docked the way Glowey's Essentials stat box docks (against the minimap panel's left edge, bottoms level, growing up and out) and just left of that box or its tab; their own opener sits just above Glowey's tab and rides the boxes' outer edge while they're out, showing only while you point at the panel or the boxes. Or set Position to Free and put them anywhere with /dui unlock. **Gear:** your healing, crit, MP5 while casting and mana, the best case that gear could heal (your own mix of heals cast without a pause, nothing overhealed) how long your mana lasts doing it, and what your mana sustains over a fight as long as yours; point at it for what +10 healing, +1% crit and +5 MP5 are worth to you. **Targets:** targets only for what you control: healing per mana (the best case less 20% overheal) and overheal under 20%, green on target and amber off it, with one line on what to work on first. HPS is measured against what there was to heal: its target is 80% of the damage your group took a second (from party and solo fights; a raid shares it among its healers), and the tooltip has that damage, the share you healed, your best fight and, for priests and druids, the raid median for reference (Hyjal Summit, Dec 2026). Before the meter has given any damage taken, HPS shows no target. Casting (instants count a global cooldown each) gets a 70% target only in fights where the tank fell under half; in easy fights it just shows yours, since casting more there only overheals. Heal amounts come from the spell tooltips, which already count your +healing and talents; Prayer of Mending counts every jump and shields what they absorb. Your history starts with the fights your last run summary kept. `/dui aura gear` lists every number and where it came from; the boxes can be turned off in Heal Stats + Coach settings.

- **Side numbers centered in their gaps:** the turned numbers on the left and right of the ring sat high, against the plates above; they're now in the middle of the gap.

- **Cleanse squares solo:** out of a group you get a single square for yourself, so you can clear your own debuffs without BuffTap. "Show when solo" in the Cleanse settings turns it off.

## [0.3.2-alpha] - 2026-12-27

- **Cleanse group filter fits the raid:** the group buttons stop at the raid's highest group (a 10-man shows 1 and 2, not 1–8). A picked group that empties out is dropped.
- **Run habits count the habit, not the wording:** the same tip with different numbers or spells
  counts once (the three "below your usual" lines become one), and habits on the Dungeon tab and the
  run summary are worded for the run ("Below your usual per mana for their length in 14 fights. Tap
  those fights' bars to see where the mana went.") instead of showing one fight's numbers. Runs saved
  before this merge the same way.
- **"Below your usual" is stricter:** 70% of your usual for fights that long, and only in fights of 20
  seconds or more, so trash pulls don't set it off.
- **`/dui aura cleanse test`:** the cleanse squares light for every debuff type (curses and poisons
  too, marked ?), to check them where only those are about; again to stop. `/dui aura debug` also
  says how many lit buttons the game made and any error setting them up.
- **Cleanse squares light more reliably:** their slot filter and layering now match BuffTap's.
- `/dui aura debug`'s threat percent is rounded.
## [0.3.1-alpha] - 2026-12-26

- **Heal Stats** (was the heal coach window), drawn instead of written: healing per mana big, with a
  graph of your last fights against your usual; a bar per heal (what landed, scaled to your
  biggest, the overheal past it when the game reports it) with its per mana and casts, and a key
  saying which is which; your healing mix and where your mana went as stacked bars; casting, regen
  and the tank's lowest point as meters. Two sections fold on their own, **Stats** and **Coach** (the
  tips, up to three opened), so it shows either or both. Anything the game didn't report takes no
  room. A **×** closes it until the next fight; its title only folds and opens it, and the pop-up
  stays until you close it.
- **Better tips:** ranked by how much mana each would have saved, so the top one matters most. Rank
  tips compare only one spell's ranks (Greater Heal 1 against Greater Heal 4), never different
  spells or a shield, and where the game doesn't report overheal (which flatters big ranks) only
  when the smaller rank wins anyway. Pushback and stopped heals count as a share of the heals you
  started; "below your usual" is against fights of a similar length; the regen tip speaks only when
  you overhealed; and a fight with nothing to change says what went well.
- **Healing per mana counts the mana you spent healing** (heals and shields): cleansing, buffing and
  damage are the job too, and the Mana bar still shows their share.
- **Dungeon tab:** in a dungeon or raid, tap **Dungeon** (or **Raid**) next to "last fight" for the run
  so far, with your habits as the tips; tap a fight's bar in its graph for that fight as it ended.
- **Run summary:** when you leave a dungeon or raid after a few fights you healed, the whole run, with
  a bar per fight and your habits (the tips that came up most, and in how many fights). `/dui aura
  run` shows the last one again. Runs are saved like Details saves its fights, so they survive
  reloads, disconnects and restarts (back in the same dungeon within 30 minutes, it carries on).
- **Prayer of Mending, heals a cast:** about how many times each cast healed, from its healing, what
  one heal does and your casts (the game counts no bounces). Its casts now count (the meter files
  its healing under another id than the cast's); the same for Holy Nova.
- **Heal icons mid-fight** instead of question marks: the game still draws them while it hides
  which heal is which.
- **Fixed: "cleanse squares: calling 'SetText' on bad self"** after the first setup.
- **Fixed:** with Heal Stats always on screen, fights didn't count toward your usual per mana.

## [0.3.0-alpha] - 2026-12-26

- **Cleanse squares** (Group tab): a small square for each person in your group or raid. Left-click or
  right-click one to cast your cleanses on that person (a priest's Dispel Magic and Abolish Disease;
  druids, paladins, shamans and mages get theirs). A square sits dim in the person's class color and
  lights up with the debuff's icon, a border in its color and an L or R for the click that removes
  it. The game's own aura display does the lighting, so it works in a fight. Lay it out like
  Daylight UI's raid frames: squares per row, rows or columns first, growing right or left and down
  or up, each raid group on its own row. The squares come in the same order as Daylight UI's party
  and raid frames (Sort frames by: group, group then role, role, class or name). A **filter bar**
  picks who shows (in a raid All, Mine, Tanks, or any mix of groups 1 to 8; in a party All or
  Tanks), and works mid-fight. It stays hidden until you point at its spot or rest on the squares
  for a moment (quick clicks to cleanse don't bring it up), and shows faintly while a filter is on.
  Move it with `/dui unlock`, where samples show.
- **Layout** (Ring tab): besides the ring, a **Half ring** (every piece side by side on one arc) or a
  **Stack** (a straight bar per piece, with its name and number), below, above, left or right of you.
  Order (Fine-tune) sets which piece comes first.
- **In raids** (Ring tab): another layout while you're in a raid, like a half ring above you so raid
  frames can sit under you. It switches when you join or leave one; "Same as Layout" to start.
- **Six more styles**, after Daylight UI's own bars: **Daylight bar** (your bar texture, bent round),
  **Comet** (a fine line with a glowing head riding the fill's end), **Gradient** (each plate in the
  color for where it sits, low to high), **Gauge outline** (the outline always drawn, the fill
  inside), **Dial** (ticks, a long one each quarter, and a needle at the fill's end) and **Shards**
  (slanted segments). The glowing ends follow the game's own bar, so they work where the number is
  hidden too.
- **Second tank in raids** (on to start): a raid's second tank on its own piece, found by the tank
  role, the raid's main tank mark, or who else is holding mobs. It takes no place without one. The
  first tank is now also found by the main tank mark.
- **Space between rings** (Look): how far apart pieces sharing a side sit; a little wider to start (50 px, was 40).
- **Preview by piece:** chips at the top right of the settings preview switch between the **Ring**
  and the **Cleanse** squares (a full raid at real size, a few lit with sample debuffs, and the
  filter bar), so each can be set up without moving the settings window to see the real one.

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
