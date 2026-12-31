# Healer Auras (DaylightUI Plugin)

![Healer Auras](docs/media/icon-512.png)

![The ring](docs/media/screenshots/ring.png)

![Heal Stats](docs/media/screenshots/coach.png)

A healer's HUD around your character, in Daylight UI's look, and a coach that teaches you to heal
better. For WoW Forever.

- **One ring:** the **tank** above (health, heals on their way, HoTs still to come, stunned), your
  **shield** and **threat** to the sides, your **mana** below (five-second rule, how long it lasts, drink
  reminder). Plates on a true circle; each piece movable, sizable and shown when you choose.
- **Other shapes:** a half ring or a stack of bars, and another layout for raids.
- **Cleanse squares:** a square per group or raid member; left- or right-click to cleanse them. Lit
  with the debuff by the game's own aura display, laid out like Daylight UI's raid frames, with a
  filter bar (All, Mine, Tanks, Healers, groups 1 to 8).
- **Tank dispel alert:** a big icon when the tank has something you can remove, with its type and
  which click removes it; click to dispel them. Solo, your own debuffs.
- **Prayer of Mending tracker:** a big icon with the jumps left on the frame of whoever holds it,
  following it as it jumps; on a pet, a notice above the party frames (click to target the pet,
  right-click to heal it).
- **HoT prediction** on Daylight UI's health bars, apart from incoming heals.
- **Heal Stats** after every fight, drawn: healing per mana against your usual, a bar per heal, your
  healing mix and mana, casting and regen, and the coach's tips ranked by the mana they'd save. A
  Dungeon tab for the run so far, and a run summary when you leave.
- **Rez list** after a wipe, and opt-in **callouts**.

Settings: `/dui` → Plugins → Healer Auras, or `/dui aura`; the page's **Test frame** switch shows it on
screen. Move it with `/dui unlock`. `/dui aura debug` and `/dui aura coach debug` print what the game
tells the plugin, for bug reports.

Releases: see `docs/RELEASING.md`. The full feature list is in `docs/CURSEFORGE.md`.

## Development

```sh
tests/run.sh          # offline tests (LuaJIT)
luacheck .            # lint
tools/install.sh      # copy into the WoW Forever AddOns folder
tools/package.sh X.Y.Z  # build dist/DaylightHealerAuras-X.Y.Z-forever.zip
```

## Credits

The curved plates, the shield tracking and the HoT prediction are adapted from
[HALO](https://www.curseforge.com/wow/addons/halo) by Broles, MIT (see `LICENSE-HALO.txt`).
Licensed GPL-3.0.
