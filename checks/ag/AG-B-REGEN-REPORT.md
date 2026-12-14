# Task B: Generator Reproducibility Report

All 4 generators (`tools/gen_towns.py`, `tools/gen_unique_areas.py`, `tools/import_z2_assets.py`, `tools/import_z2_audio.py`) were executed twice inside the snapshot `.claude/worktrees/antigravity` and compared byte-for-byte against both the main checkout (`026-z2-gb`) and the pre-run snapshot.

---

## 1. Snapshot Change Made (Generator Bug Fixed)

- **File modified in snapshot:** `.claude/worktrees/antigravity/tools/gen_unique_areas.py:16`
- **Bug:** Line 16 hardcoded `ROOT = Path(r"c:\jbax-and-his-ai-pals\026-z2-gb")` instead of deriving the repo root from `__file__`, which would silently overwrite the main checkout's `src/include/unique_*.inc` when run from any worktree/clone.
- **Fix applied in snapshot:**
  ```python
  ROOT = Path(__file__).resolve().parent.parent
  ```
  *(Recommendation: port this 1-line fix to the main checkout's `tools/gen_unique_areas.py:16`.)*

---

## 2. Byte-for-Byte Reproducibility Matrix (All 13 Generated Files)

| Generated File | Size (B) | Run 1 == Run 2 | Regen vs Main Checkout | Regen vs Pre-Run Snapshot | Root Cause |
|---|---:|:---:|:---:|:---:|---|
| `src/include/towns_data.inc` | 71,376 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/town_npcs.inc` | 2,402 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/towns_strings.inc` | 9,761 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/unique_caves.inc` | 96,703 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/unique_biome.inc` | 98,478 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/unique_towns.inc` | 2,406 | DET | **MATCH** | **MATCH** | Exact reproduction *(unused by ASM)* |
| `src/include/unique_key_areas.inc` | 7,193 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/p1_rooms.inc` | 104,727 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/palaces_all.inc` | 538,730 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/graphics.asm` | 166,658 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/world_data.asm` | 69,884 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/include/audio.inc` | 1,796 | DET | **MATCH** | **MATCH** | Exact reproduction |
| `src/audio_data.asm` | 65,263 | DET | **DIFF** | **MATCH** | **Generator script drift (not a hand edit)** — see §3 |

---

## 3. Explanation of `src/audio_data.asm` Diff

- **Finding:** **Zero hand edits** were found in any of the 13 generated files.
- `src/audio_data.asm` reproduced the snapshot's pre-run copy **byte-for-byte** (`65,263` bytes).
- Its diff against the main checkout (`SfxData_SFX_SPELL` and `SfxData_SFX_LINK_DIE`, setting bit 7 `$80` on volume-change frames) is caused solely by the audio side-chat updating `tools/import_z2_audio.py:399-406` (`capture_ch1_rich_sfx` `prev_v` tracking) in the main checkout after the snapshot was created.

---

## 4. Generator Scripts, Dependencies & Inputs

None of the 4 generators take CLI flags; all run with `python tools/<script>.py` from repo root.

| Generator Script | Imported Python Helpers | Data Inputs | Output Files Written |
|---|---|---|---|
| `tools/gen_towns.py` | `tools/nes_z2.py` | `roms/z2.nes` (SHA-256 `ad8c0fbcf...`) | `src/include/towns_strings.inc`, `src/include/town_npcs.inc`, `src/include/towns_data.inc` |
| `tools/gen_unique_areas.py` | `tools/nes_z2.py` | `roms/z2.nes` | `src/include/unique_caves.inc`, `src/include/unique_biome.inc`, `src/include/unique_towns.inc`, `src/include/unique_key_areas.inc` |
| `tools/import_z2_assets.py` | `tools/nes_z2.py`, `tools/gen_towns.py` *(called at L2473-2477)* | `roms/z2.nes` | `src/graphics.asm`, `src/include/p1_rooms.inc`, `src/include/palaces_all.inc`, `src/world_data.asm` *(+ re-runs `gen_towns.build_all_towns()`)* |
| `tools/import_z2_audio.py` | `tools/nes_z2.py` | `roms/z2.nes` | `src/include/audio.inc`, `src/audio_data.asm` |

### `.gitignore` Audit
- **Main checkout `.gitignore:12-25`:** Already updated to allow-list all 4 generators (`!tools/gen_towns.py`, `!tools/gen_unique_areas.py`, `!tools/import_z2_assets.py`, `!tools/import_z2_audio.py`), `!tools/nes_z2.py`, `!tools/verify_rom.py`, `!tools/verify_nes_oracle.py`, `!tools/gen_test_saves.py`, `!tools/dump_parity_sheets.py`, `!tools/test_parity.lua`, `!tools/launch_set.ps1`, `!tools/gen_mesen_states.lua`, `!tools/gen_state_set.lua`.
- **Snapshot `.gitignore:12-18`:** Still has the older 6-file allow-list (missing `gen_towns.py`, `gen_unique_areas.py`, `import_z2_audio.py`, etc.).
