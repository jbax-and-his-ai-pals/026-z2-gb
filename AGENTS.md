# Zelda II GB (`026-z2-gb`) — Agent Notes

Game Boy (DMG) demake of **Zelda II: The Adventure of Link** built from clean USA PRG0 (`roms/z2.nes`) data via RGBDS (`build.ps1`).

## Upstream Sources of Truth (`019-z2-barba`)

Treat the sibling `019-z2-barba` repository's shared docs as the **upstream sources of truth** for Zelda II (USA PRG0) technical data and multi-target engineering lessons:

- **`../019-z2-barba/docs/Z2-NES-REFERENCE.md`** — Vanilla Zelda II (USA PRG0) technical reference: ROM/PRG bank layout, overworld RLE maps & terrain IDs, side-view room decoder, area/enemy/connectivity tables, and verified addresses.
- **`../019-z2-barba/docs/SHARED-GOTCHAS.md`** — Shared Zelda II & multi-target engineering gotchas: Bank 4 table splits, `$7000`-relative enemy pointer quirks, elevator connectivity edge cases, town NPC alt-text (`INC $05`) rules, clean-room asset pipelines, VRAM/CHR collision prevention, cross-bank call safety, and deterministic test/checkpoint hygiene.

### Working Rules

1. **Reference `019-z2-barba` first for critical Zelda II information:** Before assuming or reverse-engineering vanilla Zelda II behavior, addresses, or data formats, check `../019-z2-barba/docs/Z2-NES-REFERENCE.md`, `../019-z2-barba/docs/SHARED-GOTCHAS.md`, and (when needed) `../019-z2-barba/docs/z2-bank-index.md` and `../019-z2-barba/.tools/z2disassembly/ram-map.txt`.
2. **Contribute upstream as needed:** When you uncover new vanilla Zelda II data quirks, verified addresses, or cross-project gotchas while working on the Game Boy demake, update `../019-z2-barba/docs/Z2-NES-REFERENCE.md` or `../019-z2-barba/docs/SHARED-GOTCHAS.md` so both projects stay in sync.
