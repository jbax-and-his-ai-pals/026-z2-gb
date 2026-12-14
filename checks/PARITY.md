# Zelda II GB functional parity review

## Build results, 2026-12-14

The rebuilt ROM in `play/z2gb.gb` matches `build/z2gb.gb` (SHA-256 2BFBA3DAB0B7DB10A5E99520DB33F2EF54F776471AF2E06C394E51635A8699B3). Static verification, seven existing smoke cases and 220 assertions in [the palace suite](palace_regression.lua) passed. All nine Mesen checkpoints reloaded with the expected mode and XP threshold. Palace checkpoints 4, 7, 8 and 9 begin in room 0 of P1, P2, P3 and GP respectively.

Run `./build.ps1` followed by `./checks/run.ps1`. The suite uses a separate ROM name and writes `build/parity-review/audit.txt`. The original 11 assertions exposed 10 failures on the previous build. The earlier candidate patch was superseded by the changes in source. A longer combat test exposed an extra stack entry in that patch which corrupted Link's position after a beam hit. The final implementation balances both hit and miss paths.

## Fixed issues from the original audit

| Impact | Observation | Diagnosis in original source |
| --- | --- | --- |
| Likely Palace 4 blocker | A reflected beam at (80,96) crossed Carock at (80,96). HP stayed at 16. With the patch HP fell to 14 and the beam disappeared. | [CheckBeamHitsEnemies](../src/enemies.asm#L3893) replaces beam Y in C with ACT_FLASH (10), loses beam X in DE after a Y miss, overwrites the target pointer while reading the beam parameter and thereby directs damage at the wrong address. A broad type range also admits pickups. The sword path explicitly rejects Carock. |
| Palace progression | P1 room 1 door and key both appeared at 0 instead of 272 and 976. P4 rooms 3 and 6 placed both doors at 6 and 7 respectively, instead of 288 and 688. | [SpawnRoomActors](../src/enemies.asm#L376) passes X in DE. [AddPalaceRoomByteOfs](../src/enemies.asm#L972) replaces DE with the flag byte offset. Preserve DE across both queries. |
| Final fight | GP room 54 had Dark Link at X=0 after 30 frames. Patched X=453, near the authored spawn of 464. | [Music change](../src/enemies.asm#L399) saves only AF. [PlayMusic](../src/audio.asm#L72) uses B and the song loader changes HL and DE. Preserve the actor record and cursor. |
| Spell lifetime | A seeded Thunder flag survived the transition into P1 room 1. | [Room transition](../src/main.asm#L616) clears buffs but omits wThunderCast. Both sword and beam checks use it for Thunderbird. |
| Treasure | P1 room 3 adds a second Candle at X=880. Room 8 correctly has one at 144 but respawns it after collection. | [Manual addition](../src/enemies.asm#L427) duplicates the [imported treasure](../src/include/p1_rooms.inc#L101). Filter the imported actor by wHasCandle and remove the extra. |

The tests use seeded positions, forced transitions and WRAM setup. With Reflect already active, Carock now teleports, fires toward Link, takes repeated reflected hits, dies and drops the key. The test places Link at the key, door and shrine to verify the fourth crystal. It also checks all eight sword hits on Dark Link with alternating attack levels, the drop and transition to ending mode. The ending pickup now starts in state zero instead of inheriting the boss death marker. The projectile class survives spawning for bosses and other users of the same routine.

## Palace progression changes

- [Terrain and entry](../src/overworld.asm) now share the NES item-plus-crystal rule. The test steps onto each of six palace tiles with every combination of the two flags. The Great Palace still requires all six crystals.
- [Palace 4 rooms 3 and 6](../src/include/palaces_all.inc#L1299) use bits 184-187 in the existing 24-byte door array. Older room-wide unlocks remain valid. Tests exercise one key at a time, re-entry and a seeded legacy unlock. A battery save round trip after a single unlock still needs testing.
- [Build staging](../build.ps1) now follows static verification when the verifier is installed. The checkpoint generator sets the correct palace before forced entry and checks palace identity before writing the state.

## Palace hazards

All 16 formerly skipped entries are present in the linked ROM. The [hazard routines](../src/include/palace_hazards.inc) share two sprite pairs with boss art in mutually exclusive rooms. The [importer](../tools/import_z2_assets.py) rejects unmapped palace IDs and overfull actor lists. The [verifier](../tools/verify_rom.py) checks the compiled lists before staging.

| Rooms | Behavior and checks |
| --- | --- |
| P2 R7, P3 R3, P5 R8 | Three falling-block generators. The tests check aligned random spawns, then fix a column to verify landing, tile upload, standing on the ledge, crouching stabs with and without the glove, and reset on re-entry. |
| P2 R12 and R15, P5 R1, P6 R5 | Twelve directional energy-ball shooters. The tests count all mounts and isolate each direction in P2 R12 to check travel and reflection. The heights and projectile slopes are adapted for the shorter GB playfield. |
| GP R0 | Link can enter the foyer with missing crystals. The electric barrier stops passage and explains the requirement. With six crystals it retracts as Link approaches. Tests enter via the overworld tile with five and six crystals. |

The hazard graphics and animation timing are DMG adaptations. Falling blocks use the existing GB random source and damage system. A frame comparison with the NES is still pending.

## East Hyrule and combat

- The River Devil blocks (19, 44) until Link faces it and plays the Flute. The Hammer clears the boulder at (29, 39). Great Palace occupies (4, 43).
- Playing the Flute at (45, 70) reveals Palace 6 at (45, 72). Walking onto the forest at (61, 51) with the Hammer reveals New Kasuto. This uses the GB automatic Hammer convention. The passage at (57, 48) stays intact. The new reveal flags reuse unused bits in the existing save layout.
- Boss HP and projectile resistance follow the PRG0 data. Reflected magic still hits Carock. Thunder deals 50 damage to visible ordinary targets and breaks the active Thunderbird shield for 2 damage. The suite covers blocked projectiles, deflection timing, Thunder from the pause menu and the ending sequence.
- Barba now rises to Y 84 and dives to Y 128. Its 128-update cycle and fixed pit rotation are GB adaptations. The regression holds Link above the lava to isolate movement. NES attack cadence, a live fight and ordinary beam interactions with pickups still need comparison.

## Next milestones

- **Finish a deterministic critical path.** Start with P1 from North Castle, then P4 with Reflect and GP with and without Thunder. Record inventory, keys, doors, HP, MP, XP, room, entry side and exit after each step. Exercise boss death, re-entry, game over and reload. Extend to all six treasures and crystals, both P6 mini-bosses and the ending.
- **Check overworld and town dependencies.** Walk the route without coordinate writes from a clean slot through Hammer, Raft, Boots, Flute and hidden entrances. Test each spell and thrust before and after its prerequisite, alternate dialogue, intentional skipping and return visits. Compare NES and GB state at landmarks. Screen size differences make raw pixel equality a poor goal.
- **Measure combat and timing.** Compare jump apex and duration, sword reach and active frames, knockback, shield heights, damage, drop cycles and enemy update cadence. Stress busy rooms for dropped logical updates, OAM starvation and audio interruptions. The biome BG set uses all 128 tiles and ROMX bank 15 has 202 bytes free in this build.
- **Keep builds reproducible.** The palace importer, decoder, oracle and verifier are now included by the repository ignore rules. Other generators still live under the ignored tools directory. Check their dependencies before promoting those recipes as well.

No full playthrough, hardware timing pass, or audiovisual comparison was performed. The above ordering prioritizes progression failures over presentation.
