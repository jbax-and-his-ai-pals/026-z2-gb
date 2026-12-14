# Zelda II GB: NES parity gap analysis (2026-12-14)

Written by claude-desktop. It reads the current working tree (uncommitted changes included), compared with the USA PRG0 ROM,
the 019 disassembly (`../019-z2-barba/.tools/z2disassembly`) and the importers in `tools/`. [PARITY.md](PARITY.md)
lists what has already been fixed. This file covers what remains. Lanes: **Gemma** (mechanical), **Codex**
(implementation and evidence), **Claude** (feel and design), **Producer** (playtest or decision).

## Status, 2026-12-14 evening (after the Antigravity round)

Antigravity's reports are in [ag/](ag/) (A stats, B regeneration, C clean-slot path, D enemy specs, E NES rules,
F review). Claude reviewed them, then fixed and tested the following:

- **Progression blockers (from AG-C, checked against NES data):**
  - **Pit drops:** falling out of a palace room with an NES down link (and no elevator) now enters that room
    instead of costing a life. NES data shows the Palace 4 Boots and Palace 6 Barba can only be reached this way.
    Flying off the top with an up link (Fairy) enters the upper room; spells carry across both.
  - **Saria river bridge:** the patch used a passable town-wall tile. It is now a solid Stone Slab.
  - **Unclimbable cave ledges:** the cave generator now carves headroom where row compression left a climbable NES
    ledge too low. Maze Island caves 24/25 (Child, Magic Container) had a 16px gap at cols 7/8. DM10 and EH0B
    change too.
- **Review findings (AG-F):**
  - XP digits 5/7 no longer overwrite Horsehead's frames in P1 R13.
  - A Thunder recast mid-flash no longer leaves the screen white.
  - Thunder's Bubble immunity is limited to the Great Palace (the palace id was stale outside palaces).
- **XP steal follows AG-E's full table:** Bago Bago everywhere, the weak orange Moblin, and the GP Ra stand-in
  (ENT_MOA param 1) at 10 XP.
- **Tooling:**
  - `gen_unique_areas.py` derives its root from its own path; it had hard-coded the main checkout.
  - `tools/verify_nes_stats.py` (AG-A) is kept as a report-only oracle.
  - `checks/run.ps1 -Script <name>` clears the test battery file first.
- **Checks:** all four pass with `Failures 0`:
  - `palace_regression.lua`
  - `xp_drain_thunder.lua`
  - `vertical_exits.lua` (new)
  - `critical_path.lua` (AG-C, expectations flipped to the fixed behaviour)

**Open, next round:**
1. **Great Palace reachability.** The NES model says rooms 53/54 need up links from rooms 11/41/45/49, but GP R11's
   NES ceiling is solid. The connection model or elevator detection is probably wrong for bank 5. Research how the
   NES reaches Thunderbird.
2. **Palace 1 keys.** P1 has 8 doors and 3 keys, the same as the NES. AG-C's route hit a locked door without a key.
   Drive the real NES route before calling it a bug.
3. **Sword-master roofs (AG-C).** The Mido and Darunia houses may need Fairy where the NES needs Jump. This is
   parity, not a blocker.
4. **AG-A stat mismatches.** They compare NES damage at life level 1, but the GB scales by life level. Re-run against
   damage codes before changing numbers.
5. **NG+ replay, P-bag bit split, Bubble drain, NES-style spell flash.** AG-E gives exact rules for each. Its flash
   covers Reflect, Spell and Thunder: backdrop colour cycling for 32 frames.
6. **Missing enemies:** per AG-D, starting with Guma.
7. **Old saves.** Saves from before the 24-byte door/item arrays fail their checksum (AG-F #1). The checkpoint saves
   already match the current layout.

## Health check

- The current tree builds cleanly (built to a scratch folder, so `build/` was left alone). Space is fine overall: ROM0
  has 3,212 B free and ROMX 127 KB. Two banks are tight: bank 15 (caves) has 202 B and bank 17 (AI) has 924 B.
- The [palace regression](palace_regression.lua) passes on this tree with `Failures 0`.
- Progression gates traced on paper all have a real grant path. Each item, spell and technique below has a grant and a
  check:
  - Candle, Glove, Raft, Boots, Flute and Cross are palace pickups.
  - Hammer, Trophy, Medicine and Child are found in caves. `.pickKeyItem` sends params of 8 and above to
    `wKeyItems+1`, so Medicine (`$08`) and Child (`$0A`) set the bits that the Mido and Darunia quest doors test.
  - Water comes from the Nabooru fountain. The Mirror is in Saria. The Letter comes from Bagu.
  - The Magic Key comes from casting Spell in New Kasuto.
  - Wise men need `(town+1)` magic containers, so Fire needs 5, Reflect 6, Spell 7 and Thunder 8, as on the NES.
    Thunder is therefore **not** blocked. Old Kasuto has no quest door, so `IsQuestDoorConditionMet` never reaches
    town 7.
  - Downthrust is taught in Mido and Upthrust in Darunia.
- Persistent containers are complete: 4 heart containers, 4 magic containers (3 in caves, 1 in New Kasuto) and
  6 1-Up dolls.

## P0: repo hygiene (fix first; nothing else is safe until it is)

1. **About 5,000 lines of fixes are uncommitted.** The palace fixes, hazards and checks sit on top of the single
   initial commit. That covers 21 modified files plus untracked `checks/`, `src/include/palace_hazards.inc` and
   `tools/`. `enemies.asm` includes `palace_hazards.inc`, so a fresh clone of HEAD would not match the tested ROM.
   Commit once the sound side-chat lands. **Producer.**
2. **Generated sources can't be regenerated from the repo.** `.gitignore` excludes `tools/*` except six files. That
   leaves three generators untracked: `gen_towns.py` (towns_data/town_npcs), `gen_unique_areas.py` (unique_caves/biome)
   and `import_z2_audio.py` (audio_data). `gen_test_saves.py` and `dump_parity_sheets.py` are untracked too. Add them
   to the allow-list and check that each one reproduces its checked-in output byte for byte. **Gemma.**

## P1: missing NES content (enemies replaced by stand-ins)

The palace importer ([import_z2_assets.py](../tools/import_z2_assets.py) `ENEMY_MAP_*`) maps several NES enemy IDs to a
different existing GB enemy. Counts are NES spawn instances, decoded with `nes_z2.decode_enemy_list` over every
palace room:

| NES enemy | Where | Instances | GB stand-in | Notes |
| --- | --- | --: | --- | --- |
| Guma (mace-thrower) | P3/P4/P6 | 21 | Iron Knuckle (red/blue) | Biggest behaviour change: a lobbed-mace thrower becomes a shield duelist |
| Ra (flying head) | P1–6, GP | 6 + 16 | Moa | GP's 16 Ra are a large part of its feel |
| Mau + generator (wolf head) | P5/P6 | 10 | Moa | |
| Dripping Column | P1–6 | 18 | Bubble | A hazard becomes a roaming enemy |
| Rope (jumping/moving) | P1–6 | 15 | Bot | |
| Fokkeru | GP | 11 | Fokka | The fire-breathing bird variant is lost |
| Giant/King Bot | GP | 2 | Bot | |
| Big Bubble | GP | 5 | Bubble | |
| Hidden Red Jar | P1–6, GP | 23 + 10 | Visible Red Jar | Hidden on the NES (NES enemy `$05`, routine near `04:AF61`; how it is revealed isn't confirmed yet). The GB hands out 33 free MP refills in plain sight |

Mago→Wizrobe and Tinsuit→Wosu are just different names for the same enemy, not substitutes. The GB Wosu has its own respawn generator (`wPalaceWosuGen`), so the Tinsuit generator's job is kept. The cave and biome importer
([gen_unique_areas.py](../tools/gen_unique_areas.py)) maps all 482 NES spawns across its 118 areas, counting the
loop-generated DM, EH and MI caves. 19 of those areas have more than 6 enemies, and 38 imported rooms hit the 6-actor
cap, which counts items too. It drops unmapped IDs silently with `continue`, so it should `raise` the way the palace
importer does.
In random battles, the hand-built `BattleEncounterTable` ([enemies.asm](../src/enemies.asm) ~L9205) replaces Moby
(swooping birds) with an Ache generator.

**Cost driver is sprite VRAM, not ROM.** Boss and hazard overlays already share OBJ tile pairs (`SPR_HAZARD = $78`).
Each new enemy type needs overlay slots in the palace sets where it appears. Plan one enemy at a time and do a VRAM
budget check before writing any AI. Suggested order:
1. Guma (most instances, biggest behaviour gap)
2. Ra
3. Hidden statue jars (no new art needed)
4. Dripping Column
5. Fokkeru
6. Mau
7. Rope
8. Giant Bot

**Codex** writes the AI and the importer change. **Claude** owns feel and sprite design for the shorter GB screen.

## P2: behaviour fidelity

1. **There is no XP drain on contact.** On the NES, an enemy with attribute bit `$10` takes 10 XP when it touches Link
   (20 for the overworld Moa): `bank7_Link_Hit_Routine` reads `$6DD5,y` in `prg7.asm` ~L5414. The GB has no `wXp`
   subtraction in `enemies.asm`. Which enemies have the bit comes from the attribute tables (`4:$94D5`, plus the
   bank 1, 2 and 5 equivalents). The palace bank (`4:$94D5`) decodes to Moa, Ra, Tinsuit, Bago Bago and Mau (and its generator). The Moa 20-XP case is
   enemy code 6 in banks 1, 2 and 5, so it also applies in GP. Decode banks 1, 2 and 5 the same way. **Codex.** This is a small,
   self-contained change.
2. **The Bubble MP drain is approximate.** The GB takes 8 MP and 6 HP on one i-frame hit. The NES slow and fast
   bubbles take 1 MP per frame while the "steal" state bit is set (`prg4.asm` ~L2225). Decide whether to match it.
   **Claude** (feel call), then Codex.
3. **Combat numbers are hand-typed.** `BattleEnemyHpTable`, `BattleEnemyXpTable` and the palace equivalents are
   literals rather than imported. Add an oracle step to `verify_nes_oracle.py` that compares them with the NES HP, XP
   and damage-code tables (`$94D5`/`$94F9` and the related tables, per bank). **Codex.**
4. **Two 500-XP P-bags share one persistence bit.** EH caves `0x0A` and `0x0C` both use `pbag_param(3, 7)`
   ([gen_unique_areas.py](../tools/gen_unique_areas.py) L450/452), so collecting one hides the other. Check the NES
   behaviour first. If they are independent bags, give one of them a spare bit (bits 4–5 of `wDollsFound` are
   unused). **Gemma**, once Codex has confirmed the NES behaviour.
5. **Room geometry is compressed vertically.** NES side-view rooms are 13 rows tall. The GB keeps 9, chosen through a
   per-world `row_map` in both importers, and adapts heights, jump arcs and hazard slopes to suit. This is the root
   of most "feels different" reports. Restoring full height would need vertical scrolling in side view, which is a
   large redesign. **Producer decision:** accept the compression as the demake's look, or scope a vertical-scroll
   spike.
6. **Movement and combat timing are not measured.** Jump apex and duration, sword reach and active frames, knockback
   and enemy cadence have never been compared frame by frame. PARITY.md's milestone 3 still stands. **Codex**
   (Mesen trace scripts on both ROMs).

## P3: verification still missing (from PARITY.md, still open)

1. No deterministic clean-slot critical path has been run. The suite seeds WRAM and coordinates, so a progression bug
   that only shows up without seeding would get past it. Script a no-poke route from a fresh file: North Castle →
   P1 → … → GP, checking each gate in the table above. **Codex.**
2. No battery-save round trip has been tested after a single P4 key unlock. **Gemma** (a scaffold in
   `palace_regression.lua`).
3. No full human playthrough. **Producer** (a playtest following `PLAYTEST_TEMPLATE.md` once P1 lands).

## P4: presentation (low priority)

- Thunder has no full-screen flash: neither the cast path (`.castThunder` → `CastThunderDamageBanked`) nor the
  palette code writes a flash. This is a cheap BGP flash. **Gemma.**
- The hazard graphics and timing are DMG adaptations and haven't been compared with the NES frame by frame.
- Audio has 18 tracks, which covers the NES set. SFX are being handled in the separate sound chat.

## Not gaps (checked)

- All 8 spells, both techniques, the full quest chain, the hidden town and Palace 6 reveals, the River Devil, the
  boulders, Bagu's bridge and the King's Tomb are all present.
- Encounter waves follow the NES area lists for each region and terrain, apart from Moby. This rests on the table's
  own comments and hasn't been diffed against `decode_enemy_list`.

## Open question: replay after the ending

On the NES, starting a cleared file again begins a new run that keeps levels, spells and techniques but resets items
and palaces. The GB sets `KEYITEM_HI_CLEAR` and saves at the ending ([menu.asm](../src/menu.asm) L1905). Nothing ever
reads that flag, so the post-clear replay is probably missing and a cleared slot just reloads as it was. Confirm it on
a cleared save. If it's missing, adding it is small: reset items and palaces on load when the flag is set. **Codex.**

## For 019 upstream (AGENTS.md rule; not yet pushed because 019 is mid-release)

`Z2-NES-REFERENCE.md` doesn't have these yet:
- the XP-steal attribute bit (`$10` in `$6DD5,y`, `7:$E2F9`)
- the Moa 20-XP exception (enemy code 6)
- the palace (bank 4) and GP (bank 5) enemy-ID name tables used above

Add them when 019 is open for doc changes.
