# Healer Auras (DaylightUI Plugin)

![Healer Auras](docs/media/icon-512.png)

![The ring](docs/media/screenshots/ring.png)

![The heal coach](docs/media/screenshots/coach.png)

A healer's HUD around your character, in Daylight UI's look, and a coach that teaches you to heal
better. For WoW Forever.

- **One ring:** the **tank** above (health, heals on their way, HoTs still to come, stunned), your
  **shield** and **threat** to the sides, your **mana** below (five-second rule, how long it lasts, drink
  reminder). Plates on a true circle; each piece movable, sizable and shown when you choose.
- **HoT prediction** on Daylight UI's health bars, apart from incoming heals.
- **Heal coach** after every fight: healing per mana against your usual, your healing mix, where your
  mana went, cleanses, regen and casting time, pushback, how low the tank got, and lessons.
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
