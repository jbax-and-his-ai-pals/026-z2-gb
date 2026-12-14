# Task D: Missing-Enemy Design Specs & GB VRAM Budget

All NES facts below are verified against `019-z2-barba/.tools/z2disassembly/src/prg{1,4,5,7}.asm`, `ram-map.txt`, and clean USA PRG0 `026-z2-gb/roms/z2.nes`. All GB facts cite `026-z2-gb/src/` and `tools/`.

---

## 0. Shared NES Engine & Table Reference

- **Velocity format (4.4 signed fixed-point = `vel / 16` px/frame):** X movement `7:$D1CE` (`prg7.asm:2820-2857`, ROM `0x1D1DE`), Y movement `7:$D20A` (`prg7.asm:2860-2901`, ROM `0x1D21A`). Enemy gravity `bank7_Gravity` (`7:$DEBE`, `prg7.asm:4761-4765`, ROM `0x1DECE`) = **`+2/16` (`+0.125`) px/frame²**.
- **Bank table copy (`7:$CE77`, `prg7.asm:2332-2379`):** Copies `$2A1` bytes to `$6D00-$6FA0`: `$6D17` = projectile attr, `$6D21` = HP, `$6DD5` = attr/pal/XP (`pal<<6 | fire_only<<5 | steal_xp<<4 | xp_code`), `$6DF9` = vuln/dmg (`drop_str<<6 | imm_beam_fire<<5 | bit4<<4 | dmg_code`), `$6E1D` = size, `$6E41` = other (`imm_thunder<<7 | regen<<6 | tbird_2dmg<<5 | no_sword<<4 | low4`), `$6ED4` = tile table.
- **XP Table (`7:$DDC0`/`7:$DDDC`, `prg7.asm:4622-4630`):** `[0, 2, 3, 5, 10, 20, 30, 50, 70, 100, 150, 200, 301, 500, 700, 1000]`.
- **Damage Table (`7:$E2AF`, `prg7.asm:5401-5410`, Life Lv 1..8, halved by Shield `$070F`):**
  - DC `0`: `[16, 12, 12, 12, 8, 4, 4, 4]`
  - DC `1`: `[32, 28, 20, 16, 12, 12, 8, 8]`
  - DC `2`: `[48, 40, 36, 32, 24, 20, 16, 12]`
  - DC `3`: `[96, 72, 56, 48, 40, 32, 28, 24]`
  - DC `4`: `[144, 120, 96, 72, 56, 48, 40, 32]`
- **8×16 OAM Tile Rule:** Even tile IDs fetch `(tid, tid+1)` from `CHR.SPR` (`$0000-$0FFF`); odd tile IDs fetch `(tid&FE, (tid&FE)+1)` from `CHR.BG` (`$1000-$1FFF`). Palace CHR banks (`7:$CD2A-$CD34`): P1=`CHR4`, P2=`CHR5`, P3=`CHR9`, P4=`CHR10`, P5=`CHR11`, P6=`CHR12`, GP=`CHR6`.

> **Importer ID Discrepancies Found in `tools/import_z2_assets.py`:**
> - **Guma** is Bank 4 Type A **`$1E`** (P1, P2, P5). In Bank 4 Type B (P3, P4, P6), **`$1E`** is **Doomknocker** (boomerang-thrower, `4:$B0AD`/`4:$AF26`, 32 HP, 100 XP, DC 3, 7 pairs).
> - **Ra** uses **three IDs**: Bank 4A **`$0A`**, Bank 4B **`$0F`** (currently mis-mapped to `ENT_BAGOBAGO` in `ENEMY_MAP_B4_B`!), and Bank 5 GP **`$16`**.

---

## 1. Guma (Bank 4 Type A `$1E` — Palaces 1, 2, 5)
*(AI `4:$BA57` `prg4.asm:5956-6011`, Draw `4:$97E1` `prg4.asm:1912-1939`)*

1. **State Machine & Timers:**
   - Jumps whenever global frame counter `$12 == $00` (every **256 frames ≈ 4.27 s**, `4:$BA57-$BA5F`).
   - Increments `$AF,x` every frame (`4:$BAA0`): when `$AF,x < $D8` and `($AF,x & $1F) == 0` (`$00, $20, ..., $C0` — 7 throws per 256-frame cycle), sets `$0504,x = $0F` (15-frame windup with raised mace). At `$0504,x == $01`, fires Projectile `$06`.
   - Faces Link every 16 frames (`$12 & $0F == 0`, `7:$DC91`). Uses `L9E17` (`4:$9E17`, `$043E,x` recoil) instead of `Enemy_Stops_when_Hit`.
2. **Movement Speeds (NES px/frame):**
   - Paces via `bank4_table` (`4:$BA54` = `$08, $F8`): `+$08` (**`+0.5 px/f`**) when `($AF>>6)&1 == 0`, `$F8` (**`-0.5 px/f`**) when `1` (64f each, independent of facing).
   - Jump launch: `$057E,x = $D0` (**`-3.0 px/f`**) + gravity `+0.125 px/f²`.
3. **Projectiles (`$06` Spiked Mace, `4:$9940` `prg4.asm:2122-2148`):**
   - Spawned at `VX = ±$10` (**`±1.0 px/f`**), `VY = $D5` (**`-2.6875 px/f`**), gravity **`+1/16` (`+0.0625`) px/f²** (`INC $0584,x`).
   - `4:$941D = $92`: **Damage Code `2`** (`48..12`), bits `7..6 = $80` (**unblockable by normal shield**; Reflect destroys it, does not bounce).
4. **HP, Damage, XP & Bits (`4:$943F/$94F3/$9517/$953B/$955F`, ROM `0x1144F..`):**
   - **16 HP** (`$10`), **50 XP** (`$87`, pal 2, no steal, sword OK), **Damage Code `2`** (`$A2`, strong drop, **immune to Beam & Fire `$20`**), hitbox `12×23` (`$80`), Thunder OK (`$00`).
5. **Sprite Tiles (`CHR4/5/11.SPR`, 16×32 = 4 OAM 8×16 pairs + 1 windup + 1 mace = 7 unique pairs):**
   - Body (`4:$95F6/$95FA`): Top `$E0/$E1, $E2/$E3`; Bot Frame 0 `$E4/$E5, $E6/$E7`, Frame 1 `$E8/$E9, $EA/$EB` (16f toggle while grounded).
   - Raised mace (`4:$95FE`): `$EC/$ED` at `X ± 12`. Thrown mace (`4:$95B3`): `$EE/$EF` rotating 4-way H/V flip every 4f (`4:$97B1`).

*(Note on Bank 4B `$1E` **Doomknocker**, `4:$B0AD` `prg4.asm:4496-4550`: **32 HP**, **100 XP**, **Damage Code `3`**, `steal=0`, `imm_beam_fire=1`, `imm_thunder=0`; walks/jumps and throws boomerang `$06` `4:$AD0D` at `±1.5 px/f` that returns; 7 unique 8×16 pairs in `CHR9/10/12.SPR` `$E0..$ED`.)*

---

## 2. Ra (Bank 4A `$0A`, Bank 4B `$0F`, Bank 5 `$16`)
*(4A: `4:$B9F4/$BA20/$B833`; 4B: `4:$ACAD/$ACDA/$ACA2`; 5: `5:$963B/$9667/$9695`)*

1. **State Machine & Timers:**
   - Spawns at screen edge ahead of Link's facing (`scroll_x + $EF` if Link faces Right, `scroll_x` if Left) at `Y = Link_Y - offset`, `$AF,x = 0`, `$057E,x = 0`.
   - Flies horizontally while oscillating vertically in a triangle-velocity wave (`$AF,x & 1` flips direction when `$057E,x` hits peak). Freezes on hit (`7:$DA02`). Ignores walls (`LDE40`).
   - On screen clip (`$C9 & $0C`): 4A/4B return if `$05C9 != 0` (scroll edge), else respawn ahead of Link; GP (`$16`) always respawns.
2. **Movement Speeds (NES px/frame):**
   - **4A (`$0A`):** `VX = ±$10` (**`±1.0 px/f`**), `AY = ±$02` (`0.125 px/f²`), peak `VY = ±$30` (`±3.0 px/f`, 96f period), `Y_off = 32 px`.
   - **4B (`$0F`):** `VX = ±$18` (**`±1.5 px/f`**), `AY = ±$02`, peak `VY = ±$2E` (`±2.875 px/f`, 92f period), `Y_off = 36 px`.
   - **5 GP (`$16`):** `VX = ±$18` (**`±1.5 px/f`**), `AY = ±$02`, peak `VY = ±$38` (`±3.5 px/f`, 112f period), `Y_off = 48 px`.
3. **Projectiles:** **None.**
4. **HP, Damage, XP & Bits:**
   - **4A `$0A`:** **56 HP** (`$38`), **20 XP** (`$D5`, **steals 10 XP `$10`**), **DC `0`** (`$00`), **regenerates** (`$40`).
   - **4B `$0F`:** **56 HP** (`$38`), **20 XP** (`$D5`, **steals 10 XP `$10`**), **DC `0`** (`$40`, weak drop), **regenerates** (`$40`).
   - **5 GP `$16`:** **96 HP** (`$60`), **20 XP** (`$55`, **steals 10 XP `$10`**), **DC `3`** (`$43`), **immune to Thunder `$80` + regenerates `$40`** (`$C0`).
5. **Sprite Tiles (16×16 = 2 pairs, 1 static frame, native facing Right):**
   - **4A:** `CHR5/11`: `SPR $DC/$DD` + `BG $36/$37` (`4:$9656`).
   - **4B & GP:** `CHR10/12/6.BG`: `$34/$35` + `$36/$37` (`4:$AB94`, `5:$961E`).

---

## 3. Mau (`$1C`) & Mau Generator (`$1B`) (Bank 4A & 4B)
*(Gen Init `4:$9A28`, Gen AI `4:$B861` `prg4.asm:5638-5691`; Mau AI `4:$B8BB` `prg4.asm:5694-5732`, Draw `4:$B904`)*

1. **State Machine, Timers & Generator Logic:**
   - **Generator (`$1B`):** Enforces 1 active generator (`4:$9A28`). Every **128 frames** (`($12 & $7F) == 0` and `$05C9 == 0`), if an enemy slot `5..0` is free, spawns Mau (`$1C`) with **2 HP** at `Y = Link_Y - 2` on edge chosen by held D-pad (`$F7 & 1`, else RNG).
   - **Mau (`$1C`):** Increments `$AF,x` (`0..127` repeating square-wave staircase): `0..31` horizontal, `32..63` down, `64..95` horizontal, `96..127` up. Ignores walls (`LDE40`) and does not freeze on hit.
2. **Movement Speeds:** `±$08` (**`±0.5 px/f`**) horizontally during horizontal phases; `+$08` down / `-$08` up (**`±0.5 px/f`**) during vertical phases (`4:$B85F`).
3. **Projectiles (`$01` Energy Ball):** Fired every **64 frames** (`$AF & $3F == 0`) if Link is in front (`4:$B8E5`). Straight horizontal **`±2.0 px/f`** (`±$20`). `4:$9418 = $00` (**DC `0`**, **blockable & destroyed by normal shield**).
4. **HP, Damage, XP & Bits (`$1C` in 4A & 4B):** **2 HP** (`$02`), **5 XP** (`$93`, **steals 10 XP `$10`**), **DC `1`** (`$01`, `32..8`), hitbox `12×10` (`$01`), Thunder OK (`$00`).
5. **Sprite Tiles (`CHR9/10/11/12`):** Mau body 16×16 = **2 pairs** (`BG $38/$39, $3A/$3B`, `4:$95EA`/`$AAEA`), 1 static frame. Projectile `$01` = **1 pair** (`SPR $CE/$CF`).

---

## 4. Dripping Column (Bank 4A & 4B `$0D`)
*(AI `4:$B9BF` `prg4.asm:5856-5880`, Draw `4:$98EC`, Drop `$08` `4:$98F8` `prg4.asm:2086-2121`)*

1. **State Machine & Timers:** Stationary, intangible, indestructible column mouth. Every **64 frames** (`$AF,x & $3F == 0`), spawns Projectile `$08` at `(col_X+4, col_Y+18)` with `$044C,y = RNG & 7`: **1-in-8 (12.5%)** blue Bot-spawning drop (`0`), **7-in-8** red ordinary drop (`1..7`). On floor hit (`Y >= $90` via `7:$EA1C`), red drop disintegrates (`$F2`); blue drop spawns a **Palace Bot (`$04`, 4 HP)** hopping toward Link if a slot is free.
2. **Movement Speeds:** Column `0 px/f`. Drop: `VX = 0`, `VY0 = 0`, gravity **`+0.0625 px/f²`**. Spawned Bot hop: `VY = -2.0 px/f`, `VX = ±0.5 px/f`.
3. **Projectiles (`$08` Falling Drop):** `4:$941F = $80`: **DC `0`** (`16..4`), bits `7..6 = $80` (**unblockable by normal shield**, Reflect destroys).
4. **HP, Damage, XP & Bits:** 4A `$FA` / 4B `$02` HP (never checked), 0 XP (`$80`), **not hittable with sword + immune to Beam/Fire/Thunder** (`$6DF9=$30`, `$6E41=$90`).
5. **Sprite Tiles (`CHR5/11/12.BG`):** Column mouth 16×16 = **2 pairs** (`BG $8E/$8F, $90/$91` at `Y+14`, `4:$95EC`). Drop = **1 pair** (`BG $60/$61`, pal 2 red / pal 3 blue).

---

## 5. Rope — Jumping (`$11`) & Moving (`$12`) *(+ GP Fire Rope)*
*(AI: `$11` `7:$D842` `prg7.asm:3797-3835`, `$12` `7:$D888` `prg7.asm:3838-3868`; Draw: B4 `7:$F0A8`, GP `5:$96A0`)*

1. **State Machine & Timers:** Freezes 48f on hit (`7:$DA02`). Increments `$AF,x`: jumps every **128 frames** (`$AF & $7F == 0`). At jump apex (`$057E,x == 0`, 16f after launch), fires Projectile `$03` if Link is in front.
   - **`$11` Jumping:** Faces Link every frame, stationary horizontally.
   - **`$12` Moving:** Bounces off walls (`7:$E8EB`), turns toward Link at `$AF == $40/$C0`, and fires randomly while grounded every **128..255 frames** (`$0504,x = (RNG & $7F) | $80`).
2. **Movement Speeds:** `$11` `VX = 0`; `$12` `VX = ±$08` (**`±0.5 px/f`**). Jump `VY = $E0` (**`-2.0 px/f`**), gravity `+0.125 px/f²`.
3. **Projectiles (`$03` Rock / GP Fireball):** Straight horizontal **`±2.0 px/f`**.
   - **Palaces (`4:$941A = $41`):** **DC `1`** (`32..8`), **blockable & bounced by normal shield** (`vx=±0.5, vy=-0.5, grav=+0.125`).
   - **GP (`5:$941A = $81`):** **DC `1`** (`32..8`), **unblockable without Reflect**.
4. **HP, Damage, XP & Bits:**
   - **Palace (`$11/$12`):** **12 HP** (`$0C`), **20 XP** (`$C5`, no steal), **DC `1`** (`$41`, weak drop), Thunder OK (`$06`).
   - **GP Fire Rope (`$11/$12`):** **12 HP** (`$0C`), **20 XP** (`$85`, no steal), **DC `4`** (`$44`, `144..32`), Thunder OK (`$06`).
5. **Sprite Tiles (16×16 = 2 pairs/frame, 2 frames @ 8f cadence):**
   - **Palace (`CHR5/11.SPR`, `7:$EE63`):** Frame 0 `$C6/$C7, $C8/$C9`; Frame 1 `$CA/$CB, $CC/$CD`; Rock `$AE/$AF`.
   - **GP (`CHR6.BG/SPR`, `5:$961A`):** Frame 0 `BG $0A/$0B, $0C/$0D`; Frame 1 `BG $60/$61, $32/$33`; Fireball `SPR $84/$85`.

---

## 6. Fokkeru (Bank 5 `$1D` — Great Palace)
*(AI `5:$9E6B` `prg5.asm:3594-3634`, Draw `5:$A05B` `prg5.asm:3856-3873`)*

1. **State Machine & Timers:** Always faces Link (`7:$DC91`), uses `$043E,x` recoil (`5:$9E42`). Continuously hops whenever grounded (`$A8,x & $04`). Fires Projectile `$07` every **64 frames** (`$AF,x & $3F == 0`).
2. **Movement Speeds:** On each landing, RNG picks `VX` from `[+0.25, -0.25, +0.50, -0.50] px/f` (`5:$9E67`: `$04, $FC, $08, $F8`) and `VY` = 50% `-1.0 px/f` (`$F0`) / 50% `-2.0 px/f` (`$E0`); gravity `+0.125 px/f²`.
3. **Projectiles (`$07` Lobbed Fireball -> Ground Flame, `5:$9BE1` `prg5.asm:3187-3256`):**
   - Launches at `VX = ±1.0 px/f`, `VY = -2.0 px/f`, gravity `+0.0625 px/f²`. On floor hit: **75%** stationary flame (`48f` lifetime) or **25%** creeping flame toward Link (`±1.0 px/f`, `255f` lifetime, decelerating `1/16 px/f` every 8f).
   - `5:$941E = $A4`: **DC `4`** (`144..32`), **unblockable by normal shield** (Reflect extinguishes), **pierces Link** (`$20`, stays burning!).
4. **HP, Damage, XP & Bits (`5:$943E/$94F2/$9516/$953A/$955E`):** **144 HP** (`$90`), **200 XP** (`$8B`, no steal), **DC `4`** (`$34`, **immune to Beam & Fire `$20`**), hitbox `12×23` (`$80`), Thunder OK (`$00`).
5. **Sprite Tiles (`CHR6.SPR`, 16×32 = 4 pairs/frame, 8 unique body pairs + 2 proj pairs):**
   - Top wings-up `$E0/$E2`, wings-down `$E8/$EA` (16f); Bot legs-1 `$E4/$E6`, legs-2 `$EC/$EE` (8f). Proj: airborne `CHR6.BG $3E/$3F`, ground flame `CHR6.SPR $52/$53`.

---

## 7. Giant Bot / King Bot (Bank 5 `$1E` — Great Palace)
*(AI `5:$A180` `prg5.asm:4022-4095`, Draw `5:$96A5` `prg5.asm:2370-2467`)*

1. **State Machine & Timers:**
   - **Split check:** If `$C2,x < $30` (`48` HP, after `>= 9` dmg), immediately splits into **5 GP Bots (`$04`)** in slots `5..1` with `VY = -3.0 px/f`, random `VX` in `-1.0..+0.9375 px/f`, and **vanilla quirk (`5:$A1B4-$A1BB`): `A = $D0` sets `$C2,y = $D0` (208 HP)** on each spawned Bot!
   - Dormant (`$81,x == 0`) until on-screen and Link within `±48 px`. When active & grounded, 1-in-8 chance/frame (`$051B & 7 == 0`) to hop toward Link.
2. **Movement Speeds:** Idle `0 px/f`. Hop: `VX = ±1.0 px/f` (`±$10`), `VY = -1.5 px/f` (`$E8`), gravity `+0.125 px/f²`.
3. **Projectiles:** **None.**
4. **HP, Damage, XP & Bits (`5:$943F/$94F3/$9517/$953B/$955F`):** **56 HP** (`$38`, splits `<48`), **0 XP** (`$C0`, 5 Bots give `5×10 = 50 XP`), **DC `3`** (`$33`, **immune to Beam & Fire `$20`**), hitbox `32×24` (`$90`), **immune to Thunder `$80`**.
5. **Sprite Tiles (`CHR6.SPR`, 48×32 = 12 OAM sprites mirrored, 6 unique pairs):** Inner `$F2/$F3, $F4/$F5` (top), `$F8/$F9, $FA/$FB` (bot); outer skirts `$F0/$F1, $F6/$F7` (wobble 1 px every 16f).

---

## 8. Big Bubble (Bank 5 `$17` — Great Palace)
*(Init `5:$A127`, AI `5:$A075` `prg5.asm:3876-3965`, Draw `5:$A133` `prg5.asm:3979-4016`)*

1. **State Machine & Timers:** Freezes 48f on hit (`7:$DA02`). Bounces diagonally off walls/floors/screen edges. Drains **1 raw MP/frame** when `$A8,x & $10 != 0` (effective 0.5 MP/f due to `LE4D9` parity, ignores `$0518` i-frames). When HP `< $C0` (`192`, after `>= 64` dmg), doubles own `VX/VY` (`±1.0 -> ±2.0 px/f`), becomes **Fast Bubble (`$15`, 255 HP)**, and spawns a **second Fast Bubble (`$15`, 255 HP)** at `(X+16, Y+16)` with inverted `VY`.
2. **Movement Speeds:** **`VX = ±1.0 px/f`, `VY = ±1.0 px/f`** (splits into `±2.0 px/f` Fast Bubbles).
3. **Projectiles:** **None.**
4. **HP, Damage, XP & Bits (`5:$9438/$94EC/$9510/$9534/$9558`):** **255 HP** (`$FF`, splits `<192`), **0 XP** (`$C0`; split Fast Bubbles yield 20 XP each), **DC `3`** (`$33`, **immune to Beam & Fire `$20`** + MP drain), hitbox `12×23` (`$80`), **immune to Thunder + regenerates** (`$C6`).
5. **Sprite Tiles (`CHR6.BG`, 32×32 = 6 OAM sprites mirrored, 3 unique odd-tile pairs):** `$06/$07` (center top), `$08/$09` (center bot), `$04/$05` (outer wings); rainbow palette cycles `0..3` every 2f.

---

## 9. Moby (`$1E`) & Moby Generator (`$1D`) (Bank 1 — WH/DM Strong Battles)
*(Gen Init `1:$984E`, Gen AI `1:$9B31` `prg1.asm:2870-2926`; Moby AI `1:$9B94` `prg1.asm:2929-2942`, Draw `1:$9DF6`)*

1. **State Machine, Timers & Generator Logic:** Max 1 active generator (`1:$984E`). Every **128 frames** (`$12 & $7F == 0`), spawns Moby (`$1E`, **3 HP**) at `X = scroll_x + ($30 or $D0)`, `Y = $20` (32 px), facing Link. Moby dives straight down until `Moby_Y >= Link_Y`, then swoops horizontally off-screen (ignores terrain `LDE40`). Freezes on hit (`7:$DA02`).
2. **Movement Speeds:** Dive: `VX = 0`, **`VY = +2.0 px/f`** (`+$20`). Swoop: **`VX = ±2.0 px/f`** (`±$20`), `VY = 0`.
3. **Projectiles:** **None.**
4. **HP, Damage, XP & Bits (Bank 1 `$1E`, `1:$943F/$94F3/$9517/$953B/$955F`):** **3 HP** (`$03`), **2 XP** (`$51`, **steals 10 XP `$10`**), **DC `0`** (`$00`, vulnerable to Beam/Fire/Thunder), hitbox `12×10` (`$01`).
5. **Sprite Tiles (`CHR1.SPR`, 16×16 = 2 pairs/frame, 3 unique pairs @ 8f cadence):** `$D0/$D1` (head, shared) + `$D2/$D3` (wings up) / `$D4/$D5` (wings down).

---

## 10. Hidden Red Jar (Bank 4A, 4B, 5 `$05`)
*(4A `4:$B83E` `prg4.asm:5615-5632`; 4B `4:$AF61` `prg4.asm:4302-4328`; 5 `5:$A521` `prg5.asm:4571-4595`)*

1. **Reveal Trigger & State Machine:** Placed invisibly (`R2 = RTS`, no contact collision) over palace statues (`12×10` hitbox). **Revealed ONLY by melee sword hit (`$A8,x & $20` via `7:$E677`)** — NOT by proximity, contact, Beam, Fire, or Thunder (255 HP, immune to Beam/Fire). On sword hit:
   - **Bank 4A (P1, P2, P5):** **100% Red Magic Jar** (`$A1=$01, $AF=$11, $040E=$18`, full MP refill).
   - **Bank 4B (P3, P4, P6):** **50% Red Magic Jar** (`$051B & $80 == 0`) / **50% Red Iron Knuckle** (`$A1=$19`, 24 HP).
   - **Bank 5 (GP):** **50% Red Magic Jar** (`$051B & $80 == 0`) / **50% Red Fokka** (`$A1=$19`, 48 HP).
2. **Movement Speeds:** `0 px/f` hidden; falls at `+0.0625 px/f²` as Red Jar (`7:$D959`).
3. **Projectiles:** **None.**
4. **HP, Damage, XP & Bits:** `255 HP` (`$FF`), `0 XP` (B4) / `10 XP` (B5), immune to Beam/Fire (`$20`), B4A immune to Thunder (`$86`). Never deals contact damage while hidden.
5. **Sprite Tiles:** **0 tiles** while hidden; reveals into `SPR $8A/$8B` (Red Jar, pal 2) or standard Red Iron Knuckle / Red Fokka.

---

## 11. Exact Placement Census (`roms/z2.nes` via `nes_z2.decode_enemy_list`)

| Enemy | NES ID | Exact Rooms (`R<room>×<count>`) | Total (Rooms) |
|---|---|---|---:|
| **Guma** (4A only) | `$1E` | **P1:** R2×1, R8×1, R12×1 (3); **P2:** R14×1, R16×2, R17×1 (4); **P5:** R11×1, R19×1 (2) | **9** (8) |
| *(Doomknocker, 4B)* | `$1E` | **P3:** R1×1, R4×1, R12×1 (3); **P4:** R1×2, R2×1, R9×1, R10×1, R15×1, R20×1 (7); **P6:** R3×1, R6×1 (2) | **12** (11) |
| **Ra** | `$0A`/`$0F`/`$16` | **P2:** R4×2 (2); **P4:** R7×2, R19×2 (4); **P5:** R3×2, R25×2 (4); **P6:** R13×2 (2); **GP:** R5×2, R12×2, R19×2, R23×2, R36×2, R39×2, R40×2, R45×2 (16) | **28** (14) |
| **Mau Gen** | `$1B` | **P3:** R7×2, R9×2 (4); **P4:** R17×2 (2); **P5:** R27×2 (2); **P6:** R23×2 (2) | **10** (5) |
| **Dripping Col** | `$0D` | **P2:** R2×1, R3×2, R5×2, R6×1, R13×2 (8); **P5:** R4×1, R10×1, R12×2, R22×2, R24×2 (8); **P6:** R15×2 (2) | **18** (11) |
| **Rope (Jump)** | `$11` | **P2:** R8×2 (2); **P5:** R1×5 (5); **GP (Fire):** R9×6, R15×1, R21×5, R23×2, R28×1, R35×3 (18) | **25** (8) |
| **Rope (Move)** | `$12` | **P2:** R10×4 (4); **P5:** R10×4 (4) | **8** (2) |
| **Fokkeru** | `$1D` | **GP:** R2×1, R4×1, R8×1, R11×2, R14×1, R22×2, R29×1, R31×1, R46×1 | **11** (9) |
| **Giant Bot** | `$1E` | **GP:** R37×1 *(sole)*, R48×1 *(sole)* | **2** (2) |
| **Big Bubble** | `$17` | **GP:** R18×1, R31×1, R32×1, R51×2 | **5** (4) |
| **Hidden Red Jar** | `$05` | **P1:** R2; **P2:** R0,1,6,17; **P3:** R0,7,9; **P4:** R0,7,10,17; **P5:** R7,11,15,23,24,26; **P6:** R0,4,7,23,26; **GP:** R10,16,17,23,33,34,35,44,52×2 | **33** (32) |
| **Moby Gen** | `$1D` (B1) | **WH Strong (`$075A==2`):** South Forest (`1:$89EB`), Swamp (`1:$89D1`), Lava (`1:$89D1`) ×2 each; **DM Strong:** Forest (`1:$8BF9`) ×2 | **Outdoor Strong** |

---

## 12. GB VRAM OBJ Overlay Budget (`$8000-$8FFF`) & Fit Plan

- **Usable 8×16 pairs:** `97` pairs total (`$00..$9E` [80p] + `$DE..$FE` [17p]; `UiFontTiles` occupies `$8A00-$8DDD` = `$A0..$DC`, `src/hud.asm:34-37`).
- **Permanent side-scroll pairs (`49p`):** Link `$00..$44` (35p), Common items/fairy `$46..$4E` (5p), `SPR_XP_0..3` `$50..$56` (4p), `SPR_BOT_*` `$60..$62` (2p), `SPR_XP_5/7` `$EE/$F0` (2p), `SPR_FAIRY2` `$FE` (1p).
- **Palaces 1–6 Normal (`src/hud.asm:56-200`):** `79p` used → **18 free pairs** (`19` outside P1 R8 Candle `$E4`): `$58..$5E` (4p), `$78..$82` (6p), `$DE..$E2` (3p), `$E6..$EC` (4p), `$FC` (1p) + `$E4` outside P1 R8. Hazard rooms use `$78/$7A` (`SPR_HAZARD`), leaving **17 free pairs**. Boss rooms leave **12p** (P1 R13) or **16p** (P2–P6).
- **Great Palace Normal (`src/hud.asm:96-120`):** Stalfos (`$64..$6A`, 4p), Iron Knuckle (`$6C..$76`, 6p), `PalaceEnemyAnimSprites` (`$F2..$F8`, 4p), and `SPR_KEY_ITEM` (`$9A`, 1p) are unused in GP → **35 free pairs** (`33` in R0 Barrier, `27` in R53 Thunderbird)!
- **WH/DM Battle (`src/hud.asm:249-262`):** **9 free pairs**: `$6C..$76` (6p unused Iron Knuckle) + `$DE/$E0/$E4` (3p).

### Fit Assessment (ALL 10 Enemies Fit With ZERO Evictions!)
1. **Hidden Red Jar (`0p`):** Uses existing `SPR_JAR` (`$4A`), `SPR_KNUCKLE` (`$6C..$76`), or `SPR_FOKKA_*` (`$8C..$92`).
2. **Guma / Doomknocker (`7p`):** Split Type A (P1/P2/P5) vs Type B (P3/P4/P6) overlays sharing **`$58..$5E` + `$DE/$E0/$E2`** (never coexist, never in boss/hazard rooms).
3. **Ra (`2p`):** P2/P4/P5/P6 **`$E6/$E8`**; GP **`$64/$66`**.
4. **Mau (`2p`):** P3/P4/P5/P6 **`$EA/$EC`**.
5. **Dripping Column (`2–3p`):** P2/P5/P6 **`$7C/$7E`** (+ `$80` or reuse `$84` for droplet; free even in hazard rooms!).
6. **Rope / Fire Rope (`4p`):** P2/P5 **`$80/$82/$FC/$E4`** (Candle `$E4` is P1 R8 only); GP **`$68..$6E`**.
7. **Fokkeru (`9–10p`):** GP **`$70..$76`** (4p) + **`$F2..$F8`** (4p) + **`$DE`** (existing `CastleFlame` for ground flame) + **`$E0`** (airborne fireball).
8. **Giant Bot (`6p`):** GP **`$78..$82`** (unused in GP R37/R48).
9. **Big Bubble (`3p`):** GP **`$E2/$E4/$E6`**.
10. **Moby (`3p`):** WH/DM Battle **`$6C/$6E/$70`** (leaves 6 pairs free).

*(Note: `tools/verify_rom.py:110-191` `check_vram` span lists will need updating when overlaying unused ranges in `AllSpriteTiles`, and `LoadXpPopupDigits` at `src/main.asm:910` currently collides with `HorseheadExtraSprites` `$EE/$F0` in P1 R13.)*

---

## 13. Recommended Implementation Order

1. **Hidden Red Jar (`$05`)** — `0` VRAM pairs, 33 rooms across all 7 palaces; fixes 33 free MP refills and restores Red Knuckle/Fokka ambushes.
2. **Ra (`$0A`/`$0F`/`$16`)** — `2` pairs, 28 instances (16 in GP alone); also fixes `ENEMY_MAP_B4_B` `$0F` mis-mapping.
3. **Guma (`$1E` 4A) & Doomknocker (`$1E` 4B)** — `7` shared pairs, 21 instances across P1–P6; biggest combat-feel gap.
4. **Fokkeru (`$1D` GP)** — `9–10` pairs in GP's 35 free slots, 11 instances; signature GP enemy.
5. **Rope / Fire Rope (`$11`/`$12`)** — `4` pairs, 33 instances across P2/P5/GP.
6. **Dripping Column (`$0D`)** — `2–3` pairs, 18 instances across P2/P5/P6.
7. **Mau + Generator (`$1B`/`$1C`)** — `2` pairs, 10 generators across P3–P6.
8. **Big Bubble (`$17`)** — `3` pairs, 5 instances in GP.
9. **Giant Bot (`$1E` GP)** — `6` pairs, 2 rooms in GP.
10. **Moby + Generator (`$1D`/`$1E` B1)** — `3` pairs in WH/DM Strong battles.
