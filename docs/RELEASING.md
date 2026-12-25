# Releasing

1. Update `CHANGELOG.md`: move *Unreleased* into a new `## [x.y.z] - YYYY-MM-DD` section.
2. Check: `tests/run.sh`, `luacheck .`, and a run in the game (`tools/install.sh`).
3. Commit, then tag and push: `git tag vX.Y.Z && git push origin main vX.Y.Z`.
4. The **Release** workflow tests, builds `DaylightHealerAuras-X.Y.Z-forever.zip` (version filled in)
   and makes the GitHub release with the changelog's notes.
5. **CurseForge** (by hand, as for Pull Range: Forever isn't a game version the packagers know):
   upload the zip from the GitHub release.
   - Project name: **Healer Auras (DaylightUI Plugin)**, the `.toc` Title (Daylight UI's naming rule)
   - Game version: **Forever** (the current client)
   - Release type: Release (CurseForge lists a project only once it has one)
   - Relations: **Required dependency** on Daylight UI
   - Changelog: the version's section from `CHANGELOG.md` (`tools/notes.sh X.Y.Z`)
   - Description: `docs/CURSEFORGE.md` (paste into CurseForge's markdown editor)
   - Images: `docs/media/icon-400.png` as the avatar, and `docs/media/screenshots/` for the gallery
     (ring, coach, coach-folded, rez). Take new ones with the settings page's Test frame switch: every piece with sample
     numbers, and no other players' names in shot

`tools/package.sh X.Y.Z` builds the same zip locally into `dist/`. `tools/make_icon.sh` renders the
icon from `docs/media/icon.svg`.

CurseForge project ID: **1901955** (in the `.toc` as `## X-Curse-Project-ID`).

## Third-party code

The curved plates (`ShieldPanel.lua`, `Panel.lua`), the shield tracking (`Shield.lua`) and the HoT
prediction (`HotPrediction*.lua`) are adapted from HALO by Broles, MIT: `LICENSE-HALO.txt` ships in
the zip.
