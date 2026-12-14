# Task C: Clean-Slot Critical Path Report

**Snapshot Script:** `.claude/worktrees/antigravity/checks/critical_path.lua`
**Test Command (from snapshot root):**
```powershell
$root = "C:\jbax-and-his-ai-pals\026-z2-gb\.claude\worktrees\antigravity"
$dir = "$root\build\critical-path"
Remove-Item "$dir\play\*.sav", "$root\tools\mesen\Saves\critical-path*" -Force -ErrorAction SilentlyContinue
# (with build/z2gb.gb & build/z2gb.sym staged into $dir/play/ and $base injected)
& "$root\tools\mesen\Mesen.exe" --testrunner "$dir\play\critical-path.gb" "$dir\test.lua"
```
**Result:** `Failures 0`, `ExitCode=0` (all gate assertions and live blocker reproductions passed deterministically from a blank SRAM save).

---

## 1. Clean-Slot Route & State Log

All movement, dialogs, door unlocks, spell grants, and item pickups were driven by controller inputs (`emu.setInput`). Only `wOwX`/`wOwY` (with `wOwPixX`/`wOwPixY` sync) and `wLinkX` were written to skip long empty walks, each logged explicitly as `[SKIP]`. Zero writes were made to inventory, spells, levels, keys, HP/MP, or flags.

| Step | Location / Room | HP | MP | XP | Keys | Inventory / Flags | Gate / Assertion | Result |
|---|---|---:|---:|---:|---:|---|---|---|
| 1. Fresh Boot | North Castle R0 `(376,128)` | 64/64 | 64/64 | 0 | 0 | Spells `$00`, KeyItems `$00/$00` | Fresh save stats (`Atk=1, Mag=1, Life=1, MaxHp=64, MaxMp=64, Keys=0`) | PASS |
| 1b. Exit Castle | WH `(23,22)` | 64/64 | 64/64 | 0 | 0 | Spells `$00`, KeyItems `$00/$00` | Walk left out of North Castle to `(23,22)` | PASS |
| 2. Rauru | Town0 R4 `(394,128)` | 64/64 | 64/64 | 0 | 0 | **Spells `$01`** (Shield) | Quest door opens (`wTownDoorOpenMask` bit 0), Wise Man grants Shield | PASS |
| 3. CaveWhMagic | Cave R13 `(24,80)` | 64/64 | 64/64 | 0 | 0 | Spells `$01` | **Candle BEFORE:** `hPlayfieldBgp == $FB (251)`, `rOBP1 == $BC (188)` | PASS |
| 3b. MC #1 | Cave R13 `(933,48)` | 64/64 | **80/80** | 0 | 0 | Spells `$01`, `Cont=$10` | Magic Container #1 collected via jump (`wMaxMp == 80`) | PASS |
| 4. Ruto (Before) | Town1 R0 `(812,128)` | 64/64 | 80/80 | 0 | 0 | Spells `$01` | **Trophy BEFORE:** `wTownDoorOpenMask` bit 1 == 0, `up` stays in R0 | PASS |
| 5. Trophy Cave | Cave R12 `(67,76)` | 54/64 | 80/80 | 0 | 0 | Spells `$01`, **KeyItems `$40/$00`** | Trophy picked up (`wKeyItems` bit 6 == 1) | PASS |
| 6. Ruto (After) | Town1 R4 `(394,128)` | 64/64 | 80/80 | 0 | 0 | **Spells `$03`** (Jump) | **Trophy AFTER:** quest door opens (`bit 1 == 1`), Wise Man grants Jump | PASS |
| 7. Parapa Cave | WH `(48,11)` | 64/64 | 80/80 | 0 | 0 | Spells `$03`, KeyItems `$40/$00` | Enter `(55,16)` -> walk left -> exit to WH `(48,11)` | PASS |
| 8. Palace 1 | P1 R0 `(32,128)` -> R4 -> R3 `(976,112)` -> R5 `(258,112)` | 64/64 | 80/80 | 0 | 0 | Spells `$03`, KeyItems `$40/$00` | `wCurPalace == 0`; R5 locked door (`X=272`) blocks at `X=258 < 272` with 0 keys (**Blocker #1**) | PASS (repro) |
| 10. Bagu's Cabin | Town8 R1 `(102,128)` | 44/64 | 80/80 | 0 | 0 | Spells `$03`, **KeyItems `$40/$08`** | Bagu grants Letter (`wKeyItems+1` bit 3 == 1) | PASS |
| 11. Saria North | Town2 R3 `(86,128)` | 44/64 | 80/80 | 0 | 0 | `wTownFlags` bit 2: `0 -> 1` | **Bridge BEFORE:** `wRoomBuffer[48*9+8] == 96` (water), `bit 2 == 0`; Guard sets `bit 2 == 1` | PASS |
| 11b. Saria Bridge | Town2 R0 `(774,133)` | 44/64 | 80/80 | 0 | 0 | `wTownFlags` bit 2 == 1 | **Bridge AFTER (Blocker #2):** `wRoomBuffer[48*9+8] == 94` (`COLL_PASSABLE`), Link falls through (`Y=133 > 128`) | PASS (repro) |

### Coordinate Skips Logged (`[SKIP]`)
- OW: `(23,22)->(47,24)` (Rauru), `(46,24)->(16,29)` (CaveWhMagic), `(16,30)->(3,6)` (Ruto), `(2,6)->(29,3)` (Trophy), `(29,2)->(3,6)` (Ruto), `(2,6)->(55,17)` (Parapa Cave), `(48,11)->(61,2)` (Palace 1), `(62,2)->(20,46)` (Bagu), `(21,46)->(8,58)` (Saria).
- Side-view `wLinkX` skips: Rauru R1/R0/R1, CaveWhMagic R13, Ruto R1/R0/R1, Trophy Cave R12, Parapa Cave, Palace 1 R0/R4/R3/R5, Saria R0 (`704` and `760`).

---

## 2. Live-Reproduced Clean-Slot Blockers (Stopped Here)

1. **Palace 1 Key-Count Shortage & `R3` Block Wall (`src/include/p1_rooms.inc`, `src/player.asm:1235-1241`):**
   - **Live Repro:** Entering Palace 1 from a clean slot (`wKeys = 0`) and navigating `R0 -> R4 -> R5` hits `ENT_LOCKED_DOOR` at `X=272` (`P1 R5 X=258 < 272`).
   - **Root Cause (`p1_rooms.inc`):** `Palace1` contains **8 `ENT_LOCKED_DOOR`s** (`R1@272, R5@272, R6@288, R7@288, R8@288, R10@752, R12@272, R13@576`) vs only **3 `ENT_KEY`s** (`R3@48, R1@976, R2@960`). Even after collecting `R3` Key #1 (`1` key) and unlocking `R5@272` (`0` keys), **`R6@288` is impassable with 0 keys** before reaching `R7 -> U:R1` or `R2`! Additionally, `P1 R3` Key #1 (`X=48, Y=80`) is encased in `MT_BREAKABLE` rows 3..5 (`cols 2..19`), requiring jump-stabbing through 18 columns of blocks (though `src/player.asm:1235-1238` does allow P1 blocks to break without Glove).
2. **Saria River Bridge Patches to `COLL_PASSABLE` Metatile `94` (`src/level.asm:409` vs `src/level.asm:1530`):**
   - **Live Repro:** After collecting Bagu's Letter and talking to the Saria River Guard (`Town2 R3`, `wTownFlags` bit 2 `0 -> 1`), returning to `Town2 R0` patches `wRoomBuffer[48*9 + 8]` to **`94`** (expected `81`, `COLL_SOLID` Bridge Deck). Walking right onto `X=760..774` drops Link straight through the bridge (`Y=133`).
   - **Root Cause:** `src/level.asm:409` writes `94` (`Town Stone/Brick Wall`, `COLL_PASSABLE` at `src/level.asm:1530`) instead of `81` (`Bridge Deck`, `COLL_SOLID`). This blocks reaching Saria R1/R2 (Mirror & Life spell).

---

## 3. Downstream Clean-Slot Blockers Verified Statically

The following additional progression blockers were confirmed in the snapshot source and will block a full clean-slot run even after fixing the two blockers above:

1. **Pit-drop room transitions (`wConnDownRoom` without elevator) not implemented (`src/player.asm:1722-1728`):**
   - Falling past `SCREEN_HEIGHT_PX` (`144`) unconditionally sets `wNeedsRespawn = 1` without checking `wConnDownRoom`.
   - **Blocks:** **Palace 4 Boots (`R16`)** (`R9 --D(pit)--> R15 --R--> R16`, blocking Ocean Palace P5 overworld access) and **Palace 6 Barba (`R22`)** (`R4 --D--> R9 --D--> R12 ... R18 --D--> R21 --R--> R22`).
2. **Ceiling fly-up room transitions (`wConnUpRoom` without elevator) not implemented (`src/player.asm:1729-1735`):**
   - Reaching `Y < 0` clamps `wLinkY = 0` at `.clampTop` instead of checking `wConnUpRoom`.
   - **Blocks:** **Great Palace Thunderbird (`R53`) & Dark Link (`R54`)** (requires `R11 --U--> R36`, `R45 --U--> R48`, `R49 --U--> R52`).
3. **Maze Island Caves `CaveMi24` (MC #3) & `CaveMi25` (Child) 16px exit clearance softlock (`src/player.asm:1620`):**
   - Both caves spawn at `X=280, Y=112` with right side sealed and left exit (`L=$FE`) requiring stepping from `col 8` (`floor Y=112, ceiling Y=64`) onto `col 7` (`floor Y=80`, leaving only **16px** clearance). `GetLinkHeight` (`src/player.asm:1620`) returns `26px` standing (even in Fairy form) and `18px` crouching, trapping Link inside.
4. **Mido & Darunia Sword Master roofs require Fairy (`src/player.asm:1677`):**
   - Roofs are 80px/96px above `Y=128`; `JUMP` spell reaches 54px, so `FAIRY` spell must be cast to enter Downthrust (Mido) and Upthrust (Darunia) houses.
