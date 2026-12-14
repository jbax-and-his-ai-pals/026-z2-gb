# Task E: NES Rule Research Report (USA PRG0)

All NES facts below are verified against `019-z2-barba/.tools/z2disassembly/src/prg{0,1,2,4,5,7}.asm` and clean USA PRG0 `026-z2-gb/roms/z2.nes`. ROM file offsets use `16 + bank * 0x4000 + (cpu - base)`.

---

## 1. Replay After the Ending (New Game+)

### Ending Flag & Post-Ending Save
- At the end of the credits (`$076C = $04`, `$0761 = $0E`), `5:$8C03` (`prg5.asm:1131`) dispatches to `L921C` (`prg5.asm:1954-1977`, `5:$921C`, ROM `0x1522C`):
  - Sets **`$07A0 = #$01`** (`5:$921C-$921E`, `prg5.asm:1955-1956`, ROM `0x1522C`).
  - Zeroes current XP `$0775/$0776` (`5:$9221-$9226`, `prg5.asm:1957-1959`) and clears working RAM, then `INC $076C` (`5:$9244`).
- `$076C = $05` calls `LCF21` (`prg7.asm:2434-2440`) -> Bank 5 `LB9CA` (`prg5.asm:6869-6913`, `5:$B9CA`, ROM `0x179DA`), writing the 274-byte save slot to SRAM.

### Exact SRAM & Working-RAM Layout (`LBA6C`, `prg5.asm:6969-7034`, `5:$BA6C-$BAE2`)
| Block | Size | Working RAM | Slot 0 Primary / Mirror | Slot 1 Primary / Mirror | Slot 2 Primary / Mirror |
|---|---|---|---|---|---|
| Player Stats & Flags | `$32` (50 B) | `$0777-$07A8` | `$7402-$7433` / `$6002-$6033` | `$7434-$7465` / `$6034-$6065` | `$7466-$7497` / `$6066-$6097` |
| Item / Door Bits | `$E0` (224 B) | `$0600-$06DF` | `$749A-$7579` / `$6098-$6177` | `$757A-$7659` / `$6178-$6257` | `$765A-$7739` / `$6258-$6337` |
| Commit Marker | 1 B | — | `$7400` | `$7498` | `$773A` |

### File-Load & New Game+ Reset (`LB2B4`, `prg5.asm:5745-5788`, `5:$B2B4-$B302`, ROM `0x172C4`)
1. `JSR LB911` (`5:$B2B9`) loads `$0777-$07A8` and `$0600-$06DF` from SRAM.
2. `LDA $07A0 / CMP #$01 / BNE LB2EE` (`5:$B2BC-$B2C1`): runs NG+ reset **only if `$07A0 == $01`**:
   - Saves Downthrust (`$10`) and Upthrust (`$04`) from `$0796` via `AND #$14 / STA $00` (`5:$B2C3-$B2C8`).
   - Copies `bank5_Beginning_Values` (`5:$BAE3`, ROM `0x17AF3`) into `$0777,y` for `Y = $29` down to **`$0C` inclusive** (`CPY #$0C / BCS LB2CC`, `5:$B2CA-$B2D5`).
   - Reloads all `$E0` (224) bytes of `$0600-$06DF` from `5:$BB15-$BBF4` (ROM `0x17B25-0x17C04`, `5:$B2D7-$B2E2`).
   - Restores `$0796 = $00` (Downthrust/Upthrust only, clearing town/bridge bits in `$0796`).
   - Sets **`$07A0 = #$02`** (`5:$B2E9-$B2EB`) so saving/reloading mid-NG+ does not re-trigger reset.
3. `startup_init_begin_game` (`0:$AA08-$AA3F`, `prg0.asm:6181-6205`) fills HP/MP from `$0783/$0784`, recomputes next-level XP, spawns at North Castle, and `7:$C358` (`prg7.asm:686-688`) sets **`$0700 = #$03` lives**.

### Kept vs. Reset Summary
- **KEPT:** Attack/Magic/Life Levels (`$0777-$0779`), all 8 Spells (`$077B-$0782`), Downthrust & Upthrust (`$0796` bits `$10,$04`), Player Name (`$07A1-$07A8`).
- **RESET:** Heart & Magic Containers -> `4, 4` (`$0783-$0784` at `5:$BAEF-$BAF0`), all 8 Palace/Key Items (`$0785-$078C` -> `0`), Crystals Placed (`$078D-$0792` -> `0`, so `1:$879B`/`2:$879B` no longer seal palaces), Keys Held (`$0793` -> `0`), Crystals Remaining (`$0794` -> `6`), Quest items & town/bridge flags (`$0795-$079E` except `$14` in `$0796`), Save Counter (`$079F` -> `0`), all 224 bytes of `$0600-$06DF` (1-Up Dolls, P-Bags, Palace Treasures, Heart/Magic Containers, Locked Doors), Current XP (`0`), Lives (`3`), Overworld obstacles/reveals (never in SRAM; reloaded from ROM at `7:$CDBE-$CE13`).
- **File-Select Icon (`$07A0`):** **NOT a clear counter or star/sword** — `0`=uncleared, `1`=cleared/reset pending, `2`=NG+ active. `LB5B5` (`prg5.asm:6225-6245`) checks `($00),y` at `Y=$29` (`$742B`/`$745D`/`$748F`) for any nonzero value, and `LB39E` (`prg5.asm:5895-5905`) draws a **Triforce sprite** (tile `#$D2`, attr `#$01`).
- **GB Status:** `KEYITEM_HI_CLEAR` (`src/include/constants.inc:569`, set in `src/menu.asm:1909-1912`) is **never read anywhere** in `src/`.

---

## 2. P-Bag Persistence (East Hyrule Caves `0x0A` & `0x0C`)

- **Confirmed Two Independent 500-XP P-Bags:**
  1. **Area `0x0A`** (`2:$8537`, ROM `0x8547` -> `2:$8EB4`, ROM `0x8EC4`, `prg2.asm:1346-1348`): `0B E0 80 0E E3 00 A7 0F 0D D1 0F` -> Item `$0D` (500-XP P-Bag) on **screen 3**. Entered via Area `0x09` from OW `(25,41)`. Tracked at **`$0645` bit 4 (`$10`)** (Slot 0 SRAM `$74DF` bit 4).
  2. **Area `0x0C`** (`2:$853B`, ROM `0x854B` -> `2:$8F9B`, ROM `0x8FAB`, `prg2.asm:1386-1388`): `0B E0 80 0E E3 00 A5 0F 0D D3 0F` -> Item `$0D` (500-XP P-Bag) on **screen 3**. Entered via Area `0x0B` from OW `(31,48)`. Tracked at **`$0646` bit 4 (`$10`)** (Slot 0 SRAM `$74E0` bit 4).
  - **GB Bug Confirmed:** `tools/gen_unique_areas.py:450,452` assigns `pbag_param(3, 7)` to both `0x0A` and `0x0C`.
- **How NES Tracks Side-View Items (`$0600-$06DF`, `prg7.asm:540-605`, `7:$C265-$C2C9`):**
  - 224 bytes (`$0600-$06DF`), 1 bit per `(area_id, screen_page 0..3)` (`1`=present, `0`=taken; even area -> bits `7..4`, odd area -> bits `3..0`).
  - **Area `0x0F` items** (P-Bags, Containers, 1-Up Dolls, Keys, Palace Treasures, Trophy, Medicine, Child, King's Tomb Red Jar): spawned by `LC9A5` (`prg7.asm:1594-1635`) only if `$0600-$06DF` bit is `1`; `bank7_get_item` (`7:$E771-$E778`) clears the bit permanently (`$AF,x` bit 7 = `0`).
  - **Enemy drops** (`7:$E870`): `$AF,x` bit 7 = `1` (`$8A..$91`), so `BMI LE77D` skips `$0600-$06DF`.
  - **Enemy-table Red Jars (`eid = $01` & `$05`):** Spawned via `$7000` (`LD658`, `prg7.asm:3505-3561`), **do NOT check `$0600-$06DF` on spawn**, and **respawn** whenever `7:$CD9A` reloads `$7000-$73FF` on region/world transition.

---

## 3. XP Steal (`$10` Bit in `$6DD5,y` Across Banks 1, 2, 4A, 4B, 5)

- **Trigger & Amount (`prg7.asm:5412-5425`, `7:$E2EF-$E305`, ROM `0x1E2FF`):**
  - When Link is hit (`$0518 == 0`), `LDA $6DD5,y; AND #$10`: if set, queues `LDA #$0A` (**10 XP**), except `CPY #$06` queues `LDA #$14` (**20 XP**). Stored in `$05E8`.
  - **Quirk:** Because `CPY #$06` checks raw ID `$06`, **OW & GP Moas (`$06`) steal 20 XP**, while **Palace 1–6 Moas (`$07`) steal 10 XP** (`$06` in Bank 4 is Slow Bubble).
- **Drain & Underflow Guard (`LD477`, `prg7.asm:3234-3256`, `7:$D477-$D4AA`, ROM `0x1D487`):**
  - Drains **1 XP/frame** (`DEC $05E8`) from `$0775:$0776` (progress toward next level, `0..next-1`).
  - Checks `LDA $0776; ORA $0775; BEQ LD4AB`: **clamps at `0`** (cannot underflow and never reduces a level).

### Complete `$6DD5,y` Steal-Bit (`$10`) Table — Active Gameplay Enemies
*(Unused/generator slots with bit `$10`: B1 `$09/$0B/$0C`, B2 `$09/$0B/$0C/$0F`, B4A `$1B`, B4B `$1B`, B5 `$09/$1B/$1C`.)*

| Bank / Table | ROM Offset | All Active Enemies with Bit `$10` Set (ID, Name, Byte, Steal) |
|---|---|---|
| **Bank 1** (`1:$94D5`) | `0x054E5` | **`$06` Moa** (`$94`, **20 XP**); **`$10` Bago Bago** (`$92`, 10 XP); **`$1E` Moby** (`$51`, 10 XP); **`$22` Dumb Moblin** (`$50`, 10 XP) |
| **Bank 2** (`2:$94D5`) | `0x094E5` | **`$06` Moa** (`$D7`, **20 XP**); **`$10` Bago Bago** (`$93`, 10 XP) |
| **Bank 4A** (`4:$94D5`) | `0x114E5` | **`$07` Moa** (`$57`, 10 XP); **`$0A` Ra** (`$D5`, 10 XP); **`$0C` Wosu** (`$50`, 10 XP); **`$10` Bago Bago** (`$93`, 10 XP); **`$1C` Mau** (`$93`, 10 XP) |
| **Bank 4B** (`4:$A9D5`) | `0x129E5` | **`$07` Moa** (`$57`, 10 XP); **`$0C` Wosu** (`$50`, 10 XP); **`$0F` Ra** (`$D5`, 10 XP); **`$1C` Mau** (`$93`, 10 XP) |
| **Bank 5** (`5:$94D5`) | `0x154E5` | **`$06` Moa** (`$D3`, **20 XP**); **`$10` Fire Bago Bago** (`$95`, 10 XP); **`$16` Ra** (`$55`, 10 XP) |

All other active enemy IDs in Banks 1, 2, 4A, 4B, and 5 have bit `$10 = 0` (including Myu, Bot, Bit, Ache, Acheman, Deelers, Octoroks, Moblins, Dairas, Goriyas, Lowder, Megmat, Geldarm, Tektite, Girobokku, Leever, Boon, Zora, Aru Lowder, Lizalfos, Bubbles, Ropes, Iron Knuckles, Mago/Wizrobe, Guma, Doomknocker, Fokkas, Fokkeru, Giant Bot, and all Bosses).

---

## 4. Bubble Magic Drain

- **Routine (`4:$99D1-$99F8` `prg4.asm:2218-2238`, ROM `0x119E1`; `5:$A075-$A09C` `prg5.asm:3876-3896`, ROM `0x16085`):**
  - Calls `JSR LDE3D` (`7:$DE3D` -> `LE4D9`), then tests `LDA $A8,x; AND #$10`. If set, subtracts **`#$01`** from `$0773` (Magic meter, 32 units/container, clamped ≥ `0`), sets `$074F |= $80`, and calls `bank7_Link_Collision_Detection`.
- **When `$A8,x` bit `$10` is set/cleared (`LE4D9`, `prg7.asm:5726-5796`, `7:$E4D9-$E555`, ROM `0x1E4E9`):**
  - For Worlds `0, 3, 4, 5`, `LE4D9` gates collision on `($12 & 1)` vs `(X & 1)`: even slots check on odd frames, odd slots check on even frames. On skipped frames or non-overlap, `LE54F` (`7:$E54F`) clears bit `$10` (`AND #$EF`).
  - **Rate:** **1 raw magic unit per checked overlapping frame** = **0.5 raw units/frame (15 units/sec)** continuously (~2.13 s per container).
  - **I-frame Quirk:** Neither `LE4D9` nor Bubble's drain checks `$0518` (Link invulnerability timer), so magic continues draining even while Link is blinking!

---

## 5. Thunder Spell Screen Flash

- **Trigger (`0:$8E10-$8E18`, `prg0.asm:2217-2222`, ROM `0x0E20`):**
  - For spell index `>= 5` (`Y >= 6`: Reflect, Spell, Thunder), sets `$074B = #$A0` (32 frames, bit 7 = `1` enables backdrop flash). `Thunder_Spell` (`0:$91E6`) makes no extra palette writes.
- **Palette Writes & Timing (`0:$9235-$92A8`, `prg0.asm:2850-2907`, ROM `0x1245`):**
  - Decrements `$074B` from `$A0` -> `$80` (**31 active flash frames + 1 restore frame = 32 frames**), queuing a 4-byte PPU write to **`$3F10..$3F13`** (`$3F00` universal backdrop mirror + Link Sprite Palette 0) from `$69C8-$69DF` (copied from `0:$A9F0-$AA07`, ROM `0x2A00`):
    - `Y = $074B & 3` cycles `3, 2, 1, 0` (4-frame period):
      - `Y=3`: Backdrop `$16` (Red-Orange), Link `[$01, $21, $01]`
      - `Y=2`: Backdrop `$2A` (Bright Green), Link `[$31, $30, $31]`
      - `Y=1`: Backdrop `$16` (Red-Orange), Link `[$01, $21, $01]`
      - `Y=0`: Backdrop `$12` (Medium Blue), Link `[$30, $12, $30]`
    - `Y=4` (frame 32 restore): Backdrop `$0751` (normal room BG), Link `[$18, $36, $2A]` (`$16` if Shield).
- **Scope:** Flashes **only** `$3F00` (`$3F10`) backdrop + Link Sprite Palette 0 (`$3F11-$3F13`). Other BG/sprite palettes and `$2001` color emphasis bits are **not** modified.
