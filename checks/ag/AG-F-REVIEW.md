# Task F: Second-Opinion Review of Uncommitted Palace Work

Reviewed `checks/PARITY.md` and audited all uncommitted changes in:
- `src/enemies.asm`
- `src/main.asm`
- `src/overworld.asm`
- `src/include/palace_hazards.inc` (full file, lines 1–336)
- `src/include/palaces_all.inc` (plus cross-checked `src/sram.asm`, `src/level.asm`, `src/hud.asm`, `src/menu.asm`, `src/player.asm`, `src/include/constants.inc`).

*(Audio files skipped per task scope.)*

---

## Findings

### 1. [HIGH — Save-Layout Break] `wUnlockedDoors` and `wCollectedItems` grew by +16 bytes inside `wSramStart..wSramEnd`, breaking existing `.sav` files
- **Location:** `src/sram.asm:36-38`, `src/sram.asm:583`, `src/sram.asm:618`, `src/sram.asm:681`, `src/enemies.asm:1020-1081`
- **Confidence:** High
- **Failure scenario:**
  - Relative to `HEAD` (`56b667c`), `wUnlockedDoors` and `wCollectedItems` each expanded from `ds 16` to `ds 24` (+16 bytes total), growing `wSramEnd - wSramStart` from **61 bytes** to **77 bytes** and moving the slot checksum from SRAM offset `63` to `79`.
  - `SRAM_MAGIC_0`/`SRAM_MAGIC_1` did not change, and `LoadFromSram` (`src/sram.asm:605-654`) / `PeekSramSlot` (`src/sram.asm:664-709`) have no 61-byte legacy fallback. Existing `.sav` files pass magic validation, fail the 77-byte checksum, and appear empty/corrupt.
  - Additionally, `AddPalaceRoomByteOfs` (`src/enemies.asm:1055-1081`) repacked door/item bits using `PalaceRoomBitBase` (`0, 14, 35, 50, 71, 99, 126, 181`), remapping Palace 2–GP room bits.
  - *(Note: the new East Hyrule flags in `wTownFlags + 1` bits 2–3 and `wBrokenBoulders` bit 7 cleanly reuse previously unused bits.)*

### 2. [HIGH — VRAM Tile Collision] `LoadXpPopupDigits` overwrites `HorseheadExtraSprites` in Palace 1 Room 13
- **Location:** `src/main.asm:893-910`, `src/hud.asm:137-147`, `src/hud.asm:369-377`, `src/include/constants.inc:352-353,435-436`
- **Confidence:** High
- **Failure scenario:**
  - `DoSideScrollTransition` (`src/main.asm:893,910`) calls `LoadPalaceOverlaySprites` and then unconditionally calls `LoadXpPopupDigits`.
  - In P1 Room 13, `LoadPalaceOverlaySprites` (`src/hud.asm:137-147`) loads `HorseheadExtraSprites` into `$8EC0..$8FDF` (`SPR_HORSEHEAD_LEGS1` `$EC/$EE`, `SPR_HORSEHEAD_ATK1` `$F0/$F2`).
  - `LoadXpPopupDigits` (`src/hud.asm:374-377`) then overwrites `$8EE0..$8F1F` (tiles `$EE..$F1`) with XP digits `5` and `7`, corrupting Horsehead's walk-frame-1 right leg and windup torso left half.

### 3. [MEDIUM — Logic Bug] Re-casting Thunder during an active white flash frame permanently turns the playfield white
- **Location:** `src/main.asm:1147-1169`, `src/menu.asm:968-969`
- **Confidence:** High
- **Failure scenario:**
  - `StartThunderFlash` (`src/main.asm:1147-1152`) unconditionally saves `hPlayfieldBgp` into `wThunderBaseBgp` and sets `wThunderFlash = 24`.
  - On white flash frames (`bit 2, b` set in `UpdateThunderFlash` `src/main.asm:1154-1169`), `hPlayfieldBgp` is `$00`. Opening the pause menu on a white frame and casting Thunder a second time captures `$00` into `wThunderBaseBgp`, leaving the playfield solid white after the flash ends until the next room transition.
  - Fix: guard `wThunderBaseBgp` capture with `ld a, [wThunderFlash]; and a; jr nz, .keepBase`.

### 4. [LOW — Logic Edge Case] `CastThunderDamageBanked` skips `ENT_BUBBLE` in biome scenes after visiting Great Palace
- **Location:** `src/enemies.asm:1224-1229`
- **Confidence:** High
- **Failure scenario:**
  - `CastThunderDamageBanked` checks `wCurPalace == 6` without checking `wSceneKind == SCENE_PALACE1`. After exiting Great Palace, `wCurPalace` remains `6`, so casting Thunder in East Hyrule `SCENE_BATTLE` biomes (`src/include/unique_biome.inc:403-532`) skips `ENT_BUBBLE`.

### 5. [LOW / Note — Behavioral Change] 6th-kill drops in `DamageCurActorByB` discard base kill XP
- **Location:** `src/enemies.asm:4569-4623`
- **Confidence:** High
- **Details:** `.largeDrop` (`:4593`) and `.smallDrop` (`:4611`) `pop de` and discard enemy kill XP without calling `AddXp` (whereas `ENT_GELDARM` at `:8222-8231` still awards XP). This actually matches vanilla NES behavior (6th-kill drops overwrite the enemy slot without awarding base XP); noted for confirmation.

---

## Clean-Audit Summary

- **Register Clobbers Across Calls:** Audited all 16 callees of `src/include/palace_hazards.inc:1-336` (`GetCollisionAtPixel` `src/level.asm:1105-1191` preserves `BC`/`DE`; `GetBattleRngByte` `src/enemies.asm:8515-8524` preserves `C`; `PushOamSprite` `src/enemies.asm:91-154` preserves `BC`/`DE`/`HL`), plus `SpawnRoomActors` (`src/enemies.asm:370-496`), `QueueContactXpSteal` (`:4337-4375`), `SpawnEnemyBoltWithParam` (`:4736-4765`), `.drawMoblin` (`:6920-6931`), `.drawXpPopup` (`:6785-6855`), `DivHlByDeSub`/`MapXpDigitToTile` (`:7708-7747`), `GetBattleEnemyXpBanked` (`:7940-7959`), `SpawnBattleRowHL` (`:9091-9206`), `SpawnGenEnemyAtDE` (`:9489-9517`), `src/overworld.asm` (`:268-324, 940-1190, 1724-1977`), and `src/main.asm` (`:465-500`). All clean.
- **Stack (`push`/`pop`) Balance:** Audited `CheckBeamHitsEnemies` (`src/enemies.asm:4050-4204`, incl. `ld hl, sp+5` at `:4155`), `CastThunderDamageBanked` (`:1174-1260`), `DamageCurActorByB` (`:4570-4623`), `SetupDeathPoofCommon` (`:4708-4732`), `FlushDeathPoofXp` (`:5335-5364`), `.doBossDeathSequence` (`:2523-2607`), `RenderBossExplosion` (`:1308-1402`), `palace_hazards.inc`, `LandPalaceBlock` (`src/level.asm:930-969`), `overworld.asm`, and `main.asm`. All paths balanced.
- **Bank-Switch Safety:** Static scan of all `call`/`jp`/data refs in `enemies.asm`, `main.asm`, `overworld.asm`, and `palace_hazards.inc` found **zero** `ROMX -> different ROMX` direct calls/jumps. `palace_hazards.inc` and `RenderBossExplosion`/`ClampBossToArena` are in `BANK_CODE_AI`; `BarrierTiles`/`ShooterTiles` are in `ROM0` (`src/enemies.asm:251-275`).
- **`src/include/palaces_all.inc` Data Integrity:** All 167 rooms across Palaces 2–6 and GP verified: RoomTable/ConnTable/EnemyPtrs counts match `PalaceRoomBitBase`, all enemy counts <= 12, all `ConnTable` targets valid, GP rooms 28..54 in `BANK 18` matching `src/level.asm:224`, and all `ENT_KEY_ITEM` params match `constants.inc:557-561`.
