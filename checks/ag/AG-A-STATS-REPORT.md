# Task A: NES Combat-Number Oracle Report

**Snapshot Script:** `.claude/worktrees/antigravity/tools/verify_nes_stats.py` (uses `tools/nes_z2.py` to read `roms/z2.nes` directly)
**Run Command:** `python tools/verify_nes_stats.py --markdown` (from snapshot root)

## Verified Sources & Scale Analysis

### NES Sources (`roms/z2.nes` & `019-z2-barba/.tools/z2disassembly/src/`)
- **Attack Power (`7:$E66D`, ROM `0x1E67D`, `prg7.asm:5953-5957`):** `[2, 3, 4, 6, 9, 12, 18, 24]` (index 9 = `50` for Thunder).
- **XP-Code -> Points (`7:$DDC0` lo / `7:$DDDC` hi, ROM `0x1DDD0` / `0x1DDEC`, `prg7.asm:4622-4642`):** `[0, 2, 3, 5, 10, 20, 30, 50, 70, 100, 150, 200, 301, 500, 700, 1000]`. *(USA PRG0 quirk: code `$C` is `301`, not `300`.)*
- **Damage-Code -> HP (`7:$E2AF`, ROM `0x1E2BF`, `prg7.asm:5401-5446`):** 8x8 matrix (Damage Codes `0..7` x Life Levels `1..8`), halved by Shield (`$070F != 0`).
- **Per-Bank 36-Byte Enemy Tables (`$6D21` HP, `$6DD5` Attr/XP, `$6DF9` Vuln/Dmg, `$6E41` Other):**
  - Bank 1 (WH/DM): `$9421` / `$94D5` / `$94F9` / `$9541` (`prg1.asm:1680-1921`, ROM `0x05431..`)
  - Bank 2 (EH/MI): `$9421` / `$94D5` / `$94F9` / `$9541` (`prg2.asm:1589-1750`, ROM `0x09431..`)
  - Bank 4A (P1/2/5): `$9421` / `$94D5` / `$94F9` / `$9541` (`prg4.asm:1398-1555`, ROM `0x11431..`)
  - Bank 4B (P3/4/6): `$A921` / `$A9D5` / `$A9F9` / `$AA41` (`prg4.asm:3507-3629`, ROM `0x12931..`)
  - Bank 5 (GP): `$9421` / `$94D5` / `$94F9` / `$9541` (`prg5.asm:2102-2225`, ROM `0x15431..`)
- **Runtime Overrides:** Helmethead/Gooma (`4:$BC76`, `prg4.asm:6267-6291`), Rebonack dismount (`4:$B00B`/`4:$B031` = 48 HP, `prg4.asm:4408-4428`), Dark Link (`5:$979A` = 8 hits, `prg5.asm:2496-2500`), Bago Bago (`7:$D7CF` = 3 HP, `prg7.asm:3729-3730`).

### GB Sources (`src/`)
- **Link Stats & Scaling:** `InitNewSaveSlot` (`src/sram.asm:55-64`: 64 HP = 4 containers x 16), Heart Container (`src/enemies.asm:3345-3352`: +16, cap 128), `AtkPowerTable` & `LifeDefenseTable` (`src/world_data.asm:410-413`), `ScaleDamageByLifeLvlROM0` (`src/sram.asm:208-248`).
- **Enemy HP:** `SetActorInitialStats` (`src/enemies.asm:828-975`), `BattleEnemyHpTable` (`src/enemies.asm:7863-7880`).
- **Enemy XP:** `.bossDeathDone` (`src/enemies.asm:2523-2552`), `DamageCurActorByB.notBossKill` (`src/enemies.asm:4472-4569`), `BattleEnemyXpTable` (`src/enemies.asm:7916-7933`).
- **Contact & Projectile Damage:** `CheckEnemyHitsLink` (`src/enemies.asm:4267-4308`: Bubble/Bot/Lowder = `6`, Horsehead = `16`, all others = `10`), `CheckBoltHitsLinkShieldOrBody` (`src/enemies.asm:4263`: `10`), `CheckHorseheadMaceHitsLink` (`src/enemies.asm:5301`: `16`).

### Scale Summary
1. **Enemy HP & Sword Attack Power:** **1:1** (`AtkPowerTable` is byte-identical `[2,3,4,6,9,12,18,24]`).
2. **Enemy XP:** **1:1** (XP level-up thresholds in `src/world_data.asm:405-407` match NES).
3. **Link HP & Enemy Damage to Link:** **1:2 (`GB = NES // 2`)** because NES gives 32 (`$20`) units/container (`127..255`, `7:$CB18`) whereas GB gives 16 units/container (`64..128`). **0/108** entries match L1 contact damage because GB uses flat `6`/`10`/`16` instead of `NES_DMG[dc][life_lvl] / 2`.

## Scale & Global Constants
- **NES Attack Power (Lv 1–8, `7:$E66D`):** `[2, 3, 4, 6, 9, 12, 18, 24]`
- **GB Attack Power (`AtkPowerTable`):** `[2, 3, 4, 6, 9, 12, 18, 24]` -> **Match: YES**
- **HP & XP Scale:** `1:1`
- **Link Max HP & Contact Damage Scale:** `1:2` (`GB = NES // 2`; NES = 32/container, GB = 16/container)

**Summary:** 0/108 exact matches across all 5 worlds (108 mismatches).

### Bank 1: West Hyrule / Death Mountain
| NES ID | Enemy | GB Entity | NES HP | GB HP | NES XP | GB XP | NES Dmg (L1 / GB) | GB Dmg | Match |
| --- | --- | --- | --: | --: | --: | --: | --: | --: | :---: |
| `$03` | Myu | `ENT_MYU(0)` | 3 | 8 | 3 | 10 | 32 / 16 | 10 | NO |
| `$04` | Bot | `ENT_BOT(0)` | 3 | 4 | 2 | 2 | 16 / 8 | 6 | NO |
| `$05` | Bit | `ENT_BOT(1)` (direct (Bit->Red Bot)) | 3 | 8 | 2 | 3 | 16 / 8 | 6 | NO |
| `$06` | Moa | `ENT_MOA(0)` | 8 | 8 | 10 | 10 | 48 / 24 | 10 | NO |
| `$07` | Ache | `ENT_ACHE(0)` | 3 | 4 | 3 | 3 | 16 / 8 | 10 | NO |
| `$0A` | Acheman | `ENT_ACHE(1)` | 8 | 8 | 10 | 10 | 48 / 24 | 10 | NO |
| `$0D` | Red Deeler | `ENT_DEELER(0)` | 3 | 8 | 2 | 2 | 16 / 8 | 10 | NO |
| `$0E` | Blue Deeler | `ENT_DEELER(1)` | 4 | 12 | 3 | 3 | 16 / 8 | 10 | NO |
| `$10` | Bago Bago | `ENT_BAGOBAGO(0)` | 3 | 12 | 3 | 10 | 32 / 16 | 10 | NO |
| `$11` | Red Octorok (Jump) | `ENT_OCTOROK(0)` | 4 | 6 | 10 | 10 | 32 / 16 | 10 | NO |
| `$12` | Red Octorok (Move) | `ENT_OCTOROK(1)` (stand-in (Move->Blue Octorok)) | 4 | 12 | 10 | 20 | 32 / 16 | 10 | NO |
| `$14` | Moblin (Orange) | `ENT_MOBLIN(0)` | 4 | 4 | 10 | 10 | 32 / 16 | 10 | NO |
| `$15` | Moblin (Red) | `ENT_MOBLIN(1)` | 12 | 12 | 20 | 20 | 32 / 16 | 10 | NO |
| `$16` | Moblin (Blue) | `ENT_MOBLIN(2)` | 18 | 18 | 20 | 20 | 32 / 16 | 10 | NO |
| `$17` | Daira (Orange) | `ENT_DAIRA(0)` | 18 | 24 | 70 | 70 | 48 / 24 | 10 | NO |
| `$18` | Daira (Red) | `ENT_DAIRA(1)` | 24 | 32 | 100 | 100 | 48 / 24 | 10 | NO |
| `$19` | Goriya (Orange) | `ENT_GORIYA(0)` | 12 | 20 | 20 | 20 | 32 / 16 | 10 | NO |
| `$1A` | Goriya (Red) | `ENT_GORIYA(1)` | 14 | 28 | 20 | 30 | 32 / 16 | 10 | NO |
| `$1B` | Goriya (Blue) | `ENT_GORIYA(1)` (shared Red/Blue Goriya) | 18 | 28 | 30 | 30 | 32 / 16 | 10 | NO |
| `$1C` | Lowder | `ENT_LOWDER(0)` | 4 | 4 | 3 | 3 | 16 / 8 | 6 | NO |
| `$1E` | Moby | `ENT_ACHE(0)` (stand-in (Moby->Ache)) | 3 | 4 | 2 | 3 | 16 / 8 | 10 | NO |
| `$1F` | Megmat | `ENT_MEGMAT(0)` | 4 | 10 | 5 | 5 | 32 / 16 | 10 | NO |
| `$20` | Geldarm | `ENT_GELDARM(0)` | 8 | 8 | 5 | 5 | 32 / 16 | 10 | NO |
| `$22` | Dumb Moblin | `ENT_MOBLIN(3)` (direct (gen_unique_areas maps 0x22->param 1)) | 2 | 2 | 0 | 0 | 16 / 8 | 10 | NO |

### Bank 2: East Hyrule / Maze Island
| NES ID | Enemy | GB Entity | NES HP | GB HP | NES XP | GB XP | NES Dmg (L1 / GB) | GB Dmg | Match |
| --- | --- | --- | --: | --: | --: | --: | --: | --: | :---: |
| `$03` | Myu | `ENT_MYU(0)` | 3 | 8 | 5 | 10 | 32 / 16 | 10 | NO |
| `$04` | Bot | `ENT_BOT(0)` | 4 | 4 | 2 | 2 | 32 / 16 | 6 | NO |
| `$05` | Bit | `ENT_BOT(1)` (direct (Bit->Red Bot)) | 4 | 8 | 2 | 3 | 16 / 8 | 6 | NO |
| `$06` | Moa (Blue) | `ENT_MOA(1)` (direct (Blue Moa)) | 48 | 10 | 50 | 50 | 96 / 48 | 10 | NO |
| `$07` | Ache | `ENT_ACHE(0)` | 8 | 4 | 10 | 3 | 48 / 24 | 10 | NO |
| `$0A` | Acheman | `ENT_ACHE(1)` | 8 | 8 | 10 | 10 | 48 / 24 | 10 | NO |
| `$0D` | Red Deeler | `ENT_DEELER(0)` | 12 | 8 | 5 | 2 | 48 / 24 | 10 | NO |
| `$0E` | Blue Deeler | `ENT_DEELER(1)` | 12 | 12 | 10 | 3 | 48 / 24 | 10 | NO |
| `$10` | Bago Bago | `ENT_BAGOBAGO(1)` (direct (B2 Bago Bago)) | 3 | 16 | 5 | 20 | 48 / 24 | 10 | NO |
| `$11` | Blue Octorok (Jump) | `ENT_OCTOROK(1)` (direct (Blue Octorok)) | 12 | 12 | 20 | 20 | 32 / 16 | 10 | NO |
| `$12` | Blue Octorok (Move) | `ENT_OCTOROK(1)` (direct (Blue Octorok)) | 12 | 12 | 20 | 20 | 32 / 16 | 10 | NO |
| `$14` | Tektite | `ENT_TEKTITE(0)` | 24 | 24 | 50 | 50 | 48 / 24 | 10 | NO |
| `$15` | Girobokku | `ENT_GIROBOKKU(0)` | 16 | 16 | 20 | 50 | 144 / 72 | 10 | NO |
| `$16` | Leever | `ENT_LEEVER(0)` | 16 | 16 | 10 | 30 | 144 / 72 | 10 | NO |
| `$17` | Boon | `ENT_BOON(0)` | 8 | 16 | 50 | 30 | 32 / 16 | 10 | NO |
| `$18` | Zora | `ENT_ZORA(0)` | 48 | 20 | 50 | 30 | 96 / 48 | 10 | NO |
| `$19` | Aru Lowder | `ENT_ARULOWDER(0)` | 32 | 16 | 150 | 20 | 144 / 72 | 10 | NO |
| `$1A` | Lizalfos (Red) | `ENT_LIZALFOS(1)` (direct (Red)) | 48 | 40 | 100 | 200 | 144 / 72 | 10 | NO |
| `$1B` | Lizalfos (Orange) | `ENT_LIZALFOS(0)` (direct (Orange)) | 32 | 32 | 150 | 150 | 96 / 48 | 10 | NO |
| `$1C` | Lizalfos (Blue) | `ENT_LIZALFOS(2)` (direct (Blue)) | 56 | 48 | 200 | 200 | 144 / 72 | 10 | NO |
| `$1D` | Lizalfos (Rock) | `ENT_LIZALFOS(1)` (stand-in (Rock->Red)) | 1 | 40 | 50 | 200 | 48 / 24 | 10 | NO |

### Bank 4A: Palaces 1, 2, 5
| NES ID | Enemy | GB Entity | NES HP | GB HP | NES XP | GB XP | NES Dmg (L1 / GB) | GB Dmg | Match |
| --- | --- | --- | --: | --: | --: | --: | --: | --: | :---: |
| `$03` | Myu | `ENT_MYU(0)` | 3 | 8 | 3 | 10 | 32 / 16 | 10 | NO |
| `$04` | Bot | `ENT_BOT(0)` | 4 | 4 | 2 | 2 | 32 / 16 | 6 | NO |
| `$06` | Bubble (Slow) | `ENT_BUBBLE(0)` | 250 | 250 | 50 | 50 | 16 / 8 | 6 | NO |
| `$07` | Moa | `ENT_MOA(0)` | 16 | 8 | 50 | 10 | 96 / 48 | 10 | NO |
| `$0A` | Ra | `ENT_MOA(1)` (stand-in (Ra->Moa)) | 56 | 10 | 20 | 50 | 16 / 8 | 10 | NO |
| `$0C` | Wosu / Tinsuit | `ENT_WOSU(0)` | 2 | 6 | 0 | 0 | 16 / 8 | 10 | NO |
| `$0D` | Dripping Column | `ENT_BUBBLE(0)` (stand-in (DripCol->Bubble)) | 250 | 250 | 0 | 50 | 16 / 8 | 6 | NO |
| `$0E` | Bubble (Fast) | `ENT_BUBBLE(1)` | 250 | 250 | 50 | 50 | 16 / 8 | 6 | NO |
| `$10` | Bago Bago | `ENT_BAGOBAGO(0)` | 3 | 12 | 5 | 10 | 48 / 24 | 10 | NO |
| `$11` | Rope (Jumping) | `ENT_BOT(1)` (stand-in (Rope->Red Bot)) | 12 | 8 | 20 | 3 | 32 / 16 | 6 | NO |
| `$12` | Rope (Moving) | `ENT_BOT(1)` (stand-in (Rope->Red Bot)) | 12 | 8 | 20 | 3 | 32 / 16 | 6 | NO |
| `$18` | Iron Knuckle (Orange) | `ENT_KNUCKLE_ORG(0)` | 16 | 16 | 50 | 50 | 48 / 24 | 10 | NO |
| `$19` | Iron Knuckle (Red) | `ENT_KNUCKLE_RED(0)` | 24 | 24 | 100 | 100 | 96 / 48 | 10 | NO |
| `$1A` | Iron Knuckle (Blue) | `ENT_KNUCKLE_BLU(0)` | 56 | 40 | 150 | 150 | 96 / 48 | 10 | NO |
| `$1C` | Mau | `ENT_MOA(1)` (stand-in (Mau->Moa)) | 2 | 10 | 5 | 50 | 32 / 16 | 10 | NO |
| `$1D` | Mago / Wizrobe | `ENT_WIZROBE(0)` | 32 | 14 | 200 | 100 | 96 / 48 | 10 | NO |
| `$1E` | Guma | `ENT_KNUCKLE_RED(0)` (stand-in (Guma->Red Knuckle)) | 16 | 24 | 50 | 100 | 48 / 24 | 10 | NO |
| `$1F` | Stalfos (Red) | `ENT_STALFOS(0)` | 8 | 8 | 30 | 30 | 32 / 16 | 10 | NO |
| `$20` | Horsehead (P1 Boss) | `ENT_HORSEHEAD(0)` | 32 | 32 | 50 | 50 | 48 / 24 | 16 | NO |
| `$21` | Helmethead (P2 Boss) | `ENT_HELMETHEAD(0)` (boss (P2)) | 48 | 48 | 200 | 200 | 48 / 24 | 10 | NO |
| `$21` | Gooma (P5 Boss) | `ENT_GOOMA(0)` (boss (P5)) | 144 | 144 | 500 | 500 | 224 / 112 | 10 | NO |
| `$23` | Stalfos (Blue) | `ENT_STALFOS(1)` | 12 | 14 | 50 | 50 | 32 / 16 | 10 | NO |

### Bank 4B: Palaces 3, 4, 6
| NES ID | Enemy | GB Entity | NES HP | GB HP | NES XP | GB XP | NES Dmg (L1 / GB) | GB Dmg | Match |
| --- | --- | --- | --: | --: | --: | --: | --: | --: | :---: |
| `$03` | Myu | `ENT_MYU(0)` | 3 | 8 | 5 | 10 | 32 / 16 | 10 | NO |
| `$04` | Bot | `ENT_BOT(0)` | 4 | 4 | 2 | 2 | 32 / 16 | 6 | NO |
| `$06` | Bubble (Slow) | `ENT_BUBBLE(0)` | 250 | 250 | 50 | 50 | 16 / 8 | 6 | NO |
| `$07` | Moa | `ENT_MOA(0)` | 16 | 8 | 50 | 10 | 96 / 48 | 10 | NO |
| `$0A` | Rebonack (Dismounted) | `ENT_REBONACK(0)` (dismounted phase) | 48 | 72 | 301 | 300 | 16 / 8 | 10 | NO |
| `$0C` | Wosu / Tinsuit | `ENT_WOSU(0)` | 2 | 6 | 0 | 0 | 16 / 8 | 10 | NO |
| `$0D` | Dripping Column | `ENT_BUBBLE(0)` (stand-in (DripCol->Bubble)) | 2 | 250 | 0 | 50 | 16 / 8 | 6 | NO |
| `$0E` | Bubble (Fast) | `ENT_BUBBLE(1)` | 250 | 250 | 50 | 50 | 16 / 8 | 6 | NO |
| `$0F` | Ra | `ENT_BAGOBAGO(0)` (mis-mapped (NES $0F in 4B is Ra!)) | 56 | 12 | 20 | 10 | 16 / 8 | 10 | NO |
| `$11` | Rope (Jumping) | `ENT_BOT(1)` (stand-in (Rope->Red Bot)) | 12 | 8 | 20 | 3 | 32 / 16 | 6 | NO |
| `$12` | Rope (Moving) | `ENT_BOT(1)` (stand-in (Rope->Red Bot)) | 12 | 8 | 20 | 3 | 32 / 16 | 6 | NO |
| `$18` | Iron Knuckle (Orange) | `ENT_KNUCKLE_ORG(0)` | 16 | 16 | 50 | 50 | 48 / 24 | 10 | NO |
| `$19` | Iron Knuckle (Red) | `ENT_KNUCKLE_RED(0)` | 24 | 24 | 100 | 100 | 96 / 48 | 10 | NO |
| `$1A` | Iron Knuckle (Blue) | `ENT_KNUCKLE_BLU(0)` | 56 | 40 | 150 | 150 | 96 / 48 | 10 | NO |
| `$1C` | Mau | `ENT_MOA(1)` (stand-in (Mau->Moa)) | 2 | 10 | 5 | 50 | 32 / 16 | 10 | NO |
| `$1D` | Wizrobe | `ENT_WIZROBE(0)` | 1 | 14 | 100 | 100 | 96 / 48 | 10 | NO |
| `$1E` | Doomknocker | `ENT_KNUCKLE_BLU(0)` (stand-in (Doomknocker->Blue Knuckle)) | 32 | 40 | 100 | 150 | 96 / 48 | 10 | NO |
| `$1F` | Stalfos (Red) | `ENT_STALFOS(0)` | 24 | 8 | 50 | 30 | 48 / 24 | 10 | NO |
| `$20` | Rebonack (Mounted, P3/P6) | `ENT_REBONACK(0)` | 72 | 72 | 301 | 300 | 96 / 48 | 10 | NO |
| `$21` | Barba (P6 Boss) | `ENT_BARBA(0)` | 192 | 192 | 700 | 700 | 224 / 112 | 10 | NO |
| `$22` | Carock (P4 Boss) | `ENT_CAROCK(0)` | 16 | 16 | 301 | 300 | 96 / 48 | 10 | NO |
| `$23` | Stalfos (Blue) | `ENT_STALFOS(1)` | 32 | 14 | 70 | 50 | 96 / 48 | 10 | NO |

### Bank 5: Great Palace
| NES ID | Enemy | GB Entity | NES HP | GB HP | NES XP | GB XP | NES Dmg (L1 / GB) | GB Dmg | Match |
| --- | --- | --- | --: | --: | --: | --: | --: | --: | :---: |
| `$03` | Myu | `ENT_MYU(0)` | 24 | 8 | 10 | 10 | 96 / 48 | 10 | NO |
| `$04` | Bot | `ENT_BOT(0)` | 48 | 4 | 10 | 2 | 96 / 48 | 6 | NO |
| `$06` | Moa | `ENT_MOA(1)` (direct (GP Moa)) | 6 | 10 | 5 | 50 | 32 / 16 | 10 | NO |
| `$07` | Ache | `ENT_ACHE(0)` | 4 | 4 | 3 | 3 | 16 / 8 | 10 | NO |
| `$0A` | Acheman | `ENT_ACHE(1)` | 2 | 8 | 0 | 10 | 48 / 24 | 10 | NO |
| `$10` | Fire Bago Bago | `ENT_BAGOBAGO(0)` | 8 | 12 | 20 | 10 | 96 / 48 | 10 | NO |
| `$11` | Fire Rope (Jumping) | `ENT_BOT(1)` (stand-in (Fire Rope->Red Bot)) | 12 | 8 | 20 | 3 | 144 / 72 | 6 | NO |
| `$12` | Fire Rope (Moving) | `ENT_BOT(1)` (stand-in (Fire Rope->Red Bot)) | 12 | 8 | 20 | 3 | 144 / 72 | 6 | NO |
| `$14` | Bubble (Slow) | `ENT_BUBBLE(0)` | 255 | 250 | 20 | 50 | 96 / 48 | 6 | NO |
| `$15` | Bubble (Fast) | `ENT_BUBBLE(1)` | 255 | 250 | 20 | 50 | 96 / 48 | 6 | NO |
| `$16` | Ra | `ENT_MOA(1)` (stand-in (Ra->Moa)) | 96 | 10 | 20 | 50 | 96 / 48 | 10 | NO |
| `$17` | Big Bubble | `ENT_BUBBLE(0)` (stand-in (Big Bubble->Bubble)) | 255 | 250 | 0 | 50 | 96 / 48 | 6 | NO |
| `$18` | Fokka (Orange) | `ENT_FOKKA(0)` | 0 | 20 | 70 | 200 | 224 / 112 | 10 | NO |
| `$19` | Fokka (Red) | `ENT_FOKKA(1)` | 48 | 20 | 70 | 200 | 224 / 112 | 10 | NO |
| `$1A` | Fokka (Blue) | `ENT_FOKKA(2)` | 96 | 20 | 100 | 200 | 224 / 112 | 10 | NO |
| `$1D` | Fokkeru | `ENT_FOKKA(2)` (stand-in (Fokkeru->Blue Fokka)) | 144 | 20 | 200 | 200 | 144 / 72 | 10 | NO |
| `$1E` | Giant Bot | `ENT_BOT(1)` (stand-in (Giant Bot->Red Bot)) | 56 | 8 | 0 | 3 | 96 / 48 | 6 | NO |
| `$22` | Thunderbird (GP Boss) | `ENT_THUNDERBIRD(0)` | 192 | 192 | 1000 | 1000 | 224 / 112 | 10 | NO |
| `$23` | Dark Link (GP Boss) | `ENT_DARK_LINK(0)` | 8 | 8 | 150 | 0 | 144 / 72 | 10 | NO |

## Ranked Mismatches (Highest Impact First)
| Rank | World | Enemy | GB Entity | Differences |
| --: | --- | --- | --- | --- |
| 1 | Bank 4B: Palaces 3, 4, 6 | Dripping Column (`$0D`) | `ENT_BUBBLE(0)` | DMG 6 vs 8 (NES 16); HP 250 vs 2; XP 50 vs 0 |
| 2 | Bank 2: East Hyrule / Maze Island | Lizalfos (Rock) (`$1D`) | `ENT_LIZALFOS(1)` | DMG 10 vs 24 (NES 48); HP 40 vs 1; XP 200 vs 50 |
| 3 | Bank 5: Great Palace | Big Bubble (`$17`) | `ENT_BUBBLE(0)` | DMG 6 vs 48 (NES 96); HP 250 vs 255; XP 50 vs 0 |
| 4 | Bank 4A: Palaces 1, 2, 5 | Dripping Column (`$0D`) | `ENT_BUBBLE(0)` | DMG 6 vs 8 (NES 16); XP 50 vs 0 |
| 5 | Bank 5: Great Palace | Fokka (Orange) (`$18`) | `ENT_FOKKA(0)` | DMG 10 vs 112 (NES 224); HP 20 vs 0; XP 200 vs 70 |
| 6 | Bank 4B: Palaces 3, 4, 6 | Wizrobe (`$1D`) | `ENT_WIZROBE(0)` | DMG 10 vs 48 (NES 96); HP 14 vs 1 |
| 7 | Bank 4A: Palaces 1, 2, 5 | Mau (`$1C`) | `ENT_MOA(1)` | DMG 10 vs 16 (NES 32); HP 10 vs 2; XP 50 vs 5 |
| 8 | Bank 4B: Palaces 3, 4, 6 | Mau (`$1C`) | `ENT_MOA(1)` | DMG 10 vs 16 (NES 32); HP 10 vs 2; XP 50 vs 5 |
| 9 | Bank 5: Great Palace | Acheman (`$0A`) | `ENT_ACHE(1)` | DMG 10 vs 24 (NES 48); HP 8 vs 2; XP 10 vs 0 |
| 10 | Bank 5: Great Palace | Moa (`$06`) | `ENT_MOA(1)` | DMG 10 vs 16 (NES 32); HP 10 vs 6; XP 50 vs 5 |
| 11 | Bank 2: East Hyrule / Maze Island | Bago Bago (`$10`) | `ENT_BAGOBAGO(1)` | DMG 10 vs 24 (NES 48); HP 16 vs 3; XP 20 vs 5 |
| 12 | Bank 1: West Hyrule / Death Mountain | Bago Bago (`$10`) | `ENT_BAGOBAGO(0)` | DMG 10 vs 16 (NES 32); HP 12 vs 3; XP 10 vs 3 |
| 13 | Bank 5: Great Palace | Giant Bot (`$1E`) | `ENT_BOT(1)` | DMG 6 vs 48 (NES 96); HP 8 vs 56; XP 3 vs 0 |
| 14 | Bank 4A: Palaces 1, 2, 5 | Bago Bago (`$10`) | `ENT_BAGOBAGO(0)` | DMG 10 vs 24 (NES 48); HP 12 vs 3; XP 10 vs 5 |
| 15 | Bank 1: West Hyrule / Death Mountain | Myu (`$03`) | `ENT_MYU(0)` | DMG 10 vs 16 (NES 32); HP 8 vs 3; XP 10 vs 3 |
| 16 | Bank 4A: Palaces 1, 2, 5 | Myu (`$03`) | `ENT_MYU(0)` | DMG 10 vs 16 (NES 32); HP 8 vs 3; XP 10 vs 3 |
| 17 | Bank 1: West Hyrule / Death Mountain | Red Octorok (Move) (`$12`) | `ENT_OCTOROK(1)` | DMG 10 vs 16 (NES 32); HP 12 vs 4; XP 20 vs 10 |
| 18 | Bank 5: Great Palace | Ra (`$16`) | `ENT_MOA(1)` | DMG 10 vs 48 (NES 96); HP 10 vs 96; XP 50 vs 20 |
| 19 | Bank 5: Great Palace | Fokka (Red) (`$19`) | `ENT_FOKKA(1)` | DMG 10 vs 112 (NES 224); HP 20 vs 48; XP 200 vs 70 |
| 20 | Bank 2: East Hyrule / Maze Island | Myu (`$03`) | `ENT_MYU(0)` | DMG 10 vs 16 (NES 32); HP 8 vs 3; XP 10 vs 5 |
| 21 | Bank 4B: Palaces 3, 4, 6 | Myu (`$03`) | `ENT_MYU(0)` | DMG 10 vs 16 (NES 32); HP 8 vs 3; XP 10 vs 5 |
| 22 | Bank 5: Great Palace | Fokka (Blue) (`$1A`) | `ENT_FOKKA(2)` | DMG 10 vs 112 (NES 224); HP 20 vs 96; XP 200 vs 100 |
| 23 | Bank 5: Great Palace | Bot (`$04`) | `ENT_BOT(0)` | DMG 6 vs 48 (NES 96); HP 4 vs 48; XP 2 vs 10 |
| 24 | Bank 2: East Hyrule / Maze Island | Leever (`$16`) | `ENT_LEEVER(0)` | DMG 10 vs 72 (NES 144); XP 30 vs 10 |
| 25 | Bank 5: Great Palace | Fire Rope (Jumping) (`$11`) | `ENT_BOT(1)` | DMG 6 vs 72 (NES 144); HP 8 vs 12; XP 3 vs 20 |
| 26 | Bank 5: Great Palace | Fire Rope (Moving) (`$12`) | `ENT_BOT(1)` | DMG 6 vs 72 (NES 144); HP 8 vs 12; XP 3 vs 20 |
| 27 | Bank 4A: Palaces 1, 2, 5 | Ra (`$0A`) | `ENT_MOA(1)` | DMG 10 vs 8 (NES 16); HP 10 vs 56; XP 50 vs 20 |
| 28 | Bank 5: Great Palace | Bubble (Slow) (`$14`) | `ENT_BUBBLE(0)` | DMG 6 vs 48 (NES 96); HP 250 vs 255; XP 50 vs 20 |
| 29 | Bank 5: Great Palace | Bubble (Fast) (`$15`) | `ENT_BUBBLE(1)` | DMG 6 vs 48 (NES 96); HP 250 vs 255; XP 50 vs 20 |
| 30 | Bank 2: East Hyrule / Maze Island | Aru Lowder (`$19`) | `ENT_ARULOWDER(0)` | DMG 10 vs 72 (NES 144); HP 16 vs 32; XP 20 vs 150 |
| 31 | Bank 1: West Hyrule / Death Mountain | Bit (`$05`) | `ENT_BOT(1)` | DMG 6 vs 8 (NES 16); HP 8 vs 3; XP 3 vs 2 |
| 32 | Bank 2: East Hyrule / Maze Island | Girobokku (`$15`) | `ENT_GIROBOKKU(0)` | DMG 10 vs 72 (NES 144); XP 50 vs 20 |
| 33 | Bank 5: Great Palace | Fokkeru (`$1D`) | `ENT_FOKKA(2)` | DMG 10 vs 72 (NES 144); HP 20 vs 144 |
| 34 | Bank 1: West Hyrule / Death Mountain | Blue Deeler (`$0E`) | `ENT_DEELER(1)` | DMG 10 vs 8 (NES 16); HP 12 vs 4 |
| 35 | Bank 4A: Palaces 1, 2, 5 | Wosu / Tinsuit (`$0C`) | `ENT_WOSU(0)` | DMG 10 vs 8 (NES 16); HP 6 vs 2 |
| 36 | Bank 4A: Palaces 1, 2, 5 | Guma (`$1E`) | `ENT_KNUCKLE_RED(0)` | DMG 10 vs 24 (NES 48); HP 24 vs 16; XP 100 vs 50 |
| 37 | Bank 4B: Palaces 3, 4, 6 | Wosu / Tinsuit (`$0C`) | `ENT_WOSU(0)` | DMG 10 vs 8 (NES 16); HP 6 vs 2 |
| 38 | Bank 4A: Palaces 1, 2, 5 | Moa (`$07`) | `ENT_MOA(0)` | DMG 10 vs 48 (NES 96); HP 8 vs 16; XP 10 vs 50 |
| 39 | Bank 4B: Palaces 3, 4, 6 | Moa (`$07`) | `ENT_MOA(0)` | DMG 10 vs 48 (NES 96); HP 8 vs 16; XP 10 vs 50 |
| 40 | Bank 2: East Hyrule / Maze Island | Lizalfos (Red) (`$1A`) | `ENT_LIZALFOS(1)` | DMG 10 vs 72 (NES 144); HP 40 vs 48; XP 200 vs 100 |
| 41 | Bank 4A: Palaces 1, 2, 5 | Rope (Jumping) (`$11`) | `ENT_BOT(1)` | DMG 6 vs 16 (NES 32); HP 8 vs 12; XP 3 vs 20 |
| 42 | Bank 4A: Palaces 1, 2, 5 | Rope (Moving) (`$12`) | `ENT_BOT(1)` | DMG 6 vs 16 (NES 32); HP 8 vs 12; XP 3 vs 20 |
| 43 | Bank 4B: Palaces 3, 4, 6 | Rope (Jumping) (`$11`) | `ENT_BOT(1)` | DMG 6 vs 16 (NES 32); HP 8 vs 12; XP 3 vs 20 |
| 44 | Bank 4B: Palaces 3, 4, 6 | Rope (Moving) (`$12`) | `ENT_BOT(1)` | DMG 6 vs 16 (NES 32); HP 8 vs 12; XP 3 vs 20 |
| 45 | Bank 4A: Palaces 1, 2, 5 | Mago / Wizrobe (`$1D`) | `ENT_WIZROBE(0)` | DMG 10 vs 48 (NES 96); HP 14 vs 32; XP 100 vs 200 |
| 46 | Bank 2: East Hyrule / Maze Island | Zora (`$18`) | `ENT_ZORA(0)` | DMG 10 vs 48 (NES 96); HP 20 vs 48; XP 30 vs 50 |
| 47 | Bank 1: West Hyrule / Death Mountain | Megmat (`$1F`) | `ENT_MEGMAT(0)` | DMG 10 vs 16 (NES 32); HP 10 vs 4 |
| 48 | Bank 4B: Palaces 3, 4, 6 | Doomknocker (`$1E`) | `ENT_KNUCKLE_BLU(0)` | DMG 10 vs 48 (NES 96); HP 40 vs 32; XP 150 vs 100 |
| 49 | Bank 5: Great Palace | Fire Bago Bago (`$10`) | `ENT_BAGOBAGO(0)` | DMG 10 vs 48 (NES 96); HP 12 vs 8; XP 10 vs 20 |
| 50 | Bank 1: West Hyrule / Death Mountain | Red Deeler (`$0D`) | `ENT_DEELER(0)` | DMG 10 vs 8 (NES 16); HP 8 vs 3 |
| 51 | Bank 5: Great Palace | Dark Link (GP Boss) (`$23`) | `ENT_DARK_LINK(0)` | DMG 10 vs 72 (NES 144); XP 0 vs 150 |
| 52 | Bank 2: East Hyrule / Maze Island | Moa (Blue) (`$06`) | `ENT_MOA(1)` | DMG 10 vs 48 (NES 96); HP 10 vs 48 |
| 53 | Bank 4B: Palaces 3, 4, 6 | Stalfos (Blue) (`$23`) | `ENT_STALFOS(1)` | DMG 10 vs 48 (NES 96); HP 14 vs 32; XP 50 vs 70 |
| 54 | Bank 1: West Hyrule / Death Mountain | Goriya (Red) (`$1A`) | `ENT_GORIYA(1)` | DMG 10 vs 16 (NES 32); HP 28 vs 14; XP 30 vs 20 |
| 55 | Bank 2: East Hyrule / Maze Island | Ache (`$07`) | `ENT_ACHE(0)` | DMG 10 vs 24 (NES 48); HP 4 vs 8; XP 3 vs 10 |
| 56 | Bank 2: East Hyrule / Maze Island | Boon (`$17`) | `ENT_BOON(0)` | DMG 10 vs 16 (NES 32); HP 16 vs 8; XP 30 vs 50 |
| 57 | Bank 5: Great Palace | Myu (`$03`) | `ENT_MYU(0)` | DMG 10 vs 48 (NES 96); HP 8 vs 24 |
| 58 | Bank 4B: Palaces 3, 4, 6 | Stalfos (Red) (`$1F`) | `ENT_STALFOS(0)` | DMG 10 vs 24 (NES 48); HP 8 vs 24; XP 30 vs 50 |
| 59 | Bank 4B: Palaces 3, 4, 6 | Ra (`$0F`) | `ENT_BAGOBAGO(0)` | DMG 10 vs 8 (NES 16); HP 12 vs 56; XP 10 vs 20 |
| 60 | Bank 2: East Hyrule / Maze Island | Bit (`$05`) | `ENT_BOT(1)` | DMG 6 vs 8 (NES 16); HP 8 vs 4; XP 3 vs 2 |
| 61 | Bank 2: East Hyrule / Maze Island | Red Deeler (`$0D`) | `ENT_DEELER(0)` | DMG 10 vs 24 (NES 48); HP 8 vs 12; XP 2 vs 5 |
| 62 | Bank 4A: Palaces 1, 2, 5 | Iron Knuckle (Blue) (`$1A`) | `ENT_KNUCKLE_BLU(0)` | DMG 10 vs 48 (NES 96); HP 40 vs 56 |
| 63 | Bank 4B: Palaces 3, 4, 6 | Iron Knuckle (Blue) (`$1A`) | `ENT_KNUCKLE_BLU(0)` | DMG 10 vs 48 (NES 96); HP 40 vs 56 |
| 64 | Bank 2: East Hyrule / Maze Island | Lizalfos (Blue) (`$1C`) | `ENT_LIZALFOS(2)` | DMG 10 vs 72 (NES 144); HP 48 vs 56 |
| 65 | Bank 2: East Hyrule / Maze Island | Blue Deeler (`$0E`) | `ENT_DEELER(1)` | DMG 10 vs 24 (NES 48); XP 3 vs 10 |
| 66 | Bank 4A: Palaces 1, 2, 5 | Gooma (P5 Boss) (`$21`) | `ENT_GOOMA(0)` | DMG 10 vs 112 (NES 224) |
| 67 | Bank 4B: Palaces 3, 4, 6 | Barba (P6 Boss) (`$21`) | `ENT_BARBA(0)` | DMG 10 vs 112 (NES 224) |
| 68 | Bank 5: Great Palace | Thunderbird (GP Boss) (`$22`) | `ENT_THUNDERBIRD(0)` | DMG 10 vs 112 (NES 224) |
| 69 | Bank 1: West Hyrule / Death Mountain | Moby (`$1E`) | `ENT_ACHE(0)` | DMG 10 vs 8 (NES 16); HP 4 vs 3; XP 3 vs 2 |
| 70 | Bank 1: West Hyrule / Death Mountain | Goriya (Orange) (`$19`) | `ENT_GORIYA(0)` | DMG 10 vs 16 (NES 32); HP 20 vs 12 |
| 71 | Bank 1: West Hyrule / Death Mountain | Daira (Orange) (`$17`) | `ENT_DAIRA(0)` | DMG 10 vs 24 (NES 48); HP 24 vs 18 |
| 72 | Bank 1: West Hyrule / Death Mountain | Daira (Red) (`$18`) | `ENT_DAIRA(1)` | DMG 10 vs 24 (NES 48); HP 32 vs 24 |
| 73 | Bank 4B: Palaces 3, 4, 6 | Rebonack (Mounted, P3/P6) (`$20`) | `ENT_REBONACK(0)` | DMG 10 vs 48 (NES 96); XP 300 vs 301 |
| 74 | Bank 4B: Palaces 3, 4, 6 | Carock (P4 Boss) (`$22`) | `ENT_CAROCK(0)` | DMG 10 vs 48 (NES 96); XP 300 vs 301 |
| 75 | Bank 2: East Hyrule / Maze Island | Lizalfos (Orange) (`$1B`) | `ENT_LIZALFOS(0)` | DMG 10 vs 48 (NES 96) |
| 76 | Bank 4A: Palaces 1, 2, 5 | Iron Knuckle (Red) (`$19`) | `ENT_KNUCKLE_RED(0)` | DMG 10 vs 48 (NES 96) |
| 77 | Bank 4B: Palaces 3, 4, 6 | Iron Knuckle (Red) (`$19`) | `ENT_KNUCKLE_RED(0)` | DMG 10 vs 48 (NES 96) |
| 78 | Bank 1: West Hyrule / Death Mountain | Goriya (Blue) (`$1B`) | `ENT_GORIYA(1)` | DMG 10 vs 16 (NES 32); HP 28 vs 18 |
| 79 | Bank 1: West Hyrule / Death Mountain | Red Octorok (Jump) (`$11`) | `ENT_OCTOROK(0)` | DMG 10 vs 16 (NES 32); HP 6 vs 4 |
| 80 | Bank 2: East Hyrule / Maze Island | Bot (`$04`) | `ENT_BOT(0)` | DMG 6 vs 16 (NES 32) |
| 81 | Bank 4A: Palaces 1, 2, 5 | Bot (`$04`) | `ENT_BOT(0)` | DMG 6 vs 16 (NES 32) |
| 82 | Bank 4B: Palaces 3, 4, 6 | Bot (`$04`) | `ENT_BOT(0)` | DMG 6 vs 16 (NES 32) |
| 83 | Bank 4B: Palaces 3, 4, 6 | Rebonack (Dismounted) (`$0A`) | `ENT_REBONACK(0)` | DMG 10 vs 8 (NES 16); HP 72 vs 48; XP 300 vs 301 |
| 84 | Bank 1: West Hyrule / Death Mountain | Moa (`$06`) | `ENT_MOA(0)` | DMG 10 vs 24 (NES 48) |
| 85 | Bank 1: West Hyrule / Death Mountain | Acheman (`$0A`) | `ENT_ACHE(1)` | DMG 10 vs 24 (NES 48) |
| 86 | Bank 2: East Hyrule / Maze Island | Acheman (`$0A`) | `ENT_ACHE(1)` | DMG 10 vs 24 (NES 48) |
| 87 | Bank 2: East Hyrule / Maze Island | Tektite (`$14`) | `ENT_TEKTITE(0)` | DMG 10 vs 24 (NES 48) |
| 88 | Bank 4A: Palaces 1, 2, 5 | Iron Knuckle (Orange) (`$18`) | `ENT_KNUCKLE_ORG(0)` | DMG 10 vs 24 (NES 48) |
| 89 | Bank 4A: Palaces 1, 2, 5 | Helmethead (P2 Boss) (`$21`) | `ENT_HELMETHEAD(0)` | DMG 10 vs 24 (NES 48) |
| 90 | Bank 4B: Palaces 3, 4, 6 | Iron Knuckle (Orange) (`$18`) | `ENT_KNUCKLE_ORG(0)` | DMG 10 vs 24 (NES 48) |
| 91 | Bank 4A: Palaces 1, 2, 5 | Stalfos (Blue) (`$23`) | `ENT_STALFOS(1)` | DMG 10 vs 16 (NES 32); HP 14 vs 12 |
| 92 | Bank 1: West Hyrule / Death Mountain | Bot (`$04`) | `ENT_BOT(0)` | DMG 6 vs 8 (NES 16); HP 4 vs 3 |
| 93 | Bank 1: West Hyrule / Death Mountain | Ache (`$07`) | `ENT_ACHE(0)` | DMG 10 vs 8 (NES 16); HP 4 vs 3 |
| 94 | Bank 1: West Hyrule / Death Mountain | Moblin (Orange) (`$14`) | `ENT_MOBLIN(0)` | DMG 10 vs 16 (NES 32) |
| 95 | Bank 1: West Hyrule / Death Mountain | Moblin (Red) (`$15`) | `ENT_MOBLIN(1)` | DMG 10 vs 16 (NES 32) |
| 96 | Bank 1: West Hyrule / Death Mountain | Moblin (Blue) (`$16`) | `ENT_MOBLIN(2)` | DMG 10 vs 16 (NES 32) |
| 97 | Bank 1: West Hyrule / Death Mountain | Geldarm (`$20`) | `ENT_GELDARM(0)` | DMG 10 vs 16 (NES 32) |
| 98 | Bank 2: East Hyrule / Maze Island | Blue Octorok (Jump) (`$11`) | `ENT_OCTOROK(1)` | DMG 10 vs 16 (NES 32) |
| 99 | Bank 2: East Hyrule / Maze Island | Blue Octorok (Move) (`$12`) | `ENT_OCTOROK(1)` | DMG 10 vs 16 (NES 32) |
| 100 | Bank 4A: Palaces 1, 2, 5 | Stalfos (Red) (`$1F`) | `ENT_STALFOS(0)` | DMG 10 vs 16 (NES 32) |
| 101 | Bank 4A: Palaces 1, 2, 5 | Horsehead (P1 Boss) (`$20`) | `ENT_HORSEHEAD(0)` | DMG 16 vs 24 (NES 48) |
| 102 | Bank 1: West Hyrule / Death Mountain | Lowder (`$1C`) | `ENT_LOWDER(0)` | DMG 6 vs 8 (NES 16) |
| 103 | Bank 1: West Hyrule / Death Mountain | Dumb Moblin (`$22`) | `ENT_MOBLIN(3)` | DMG 10 vs 8 (NES 16) |
| 104 | Bank 4A: Palaces 1, 2, 5 | Bubble (Slow) (`$06`) | `ENT_BUBBLE(0)` | DMG 6 vs 8 (NES 16) |
| 105 | Bank 4A: Palaces 1, 2, 5 | Bubble (Fast) (`$0E`) | `ENT_BUBBLE(1)` | DMG 6 vs 8 (NES 16) |
| 106 | Bank 4B: Palaces 3, 4, 6 | Bubble (Slow) (`$06`) | `ENT_BUBBLE(0)` | DMG 6 vs 8 (NES 16) |
| 107 | Bank 4B: Palaces 3, 4, 6 | Bubble (Fast) (`$0E`) | `ENT_BUBBLE(1)` | DMG 6 vs 8 (NES 16) |
| 108 | Bank 5: Great Palace | Ache (`$07`) | `ENT_ACHE(0)` | DMG 10 vs 8 (NES 16) |

