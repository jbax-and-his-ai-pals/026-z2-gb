"""Generates 1:1 NES Zelda II unique encounter areas, caves, bridges, Bagu's Hut,
King's Tomb, Maze Island pitfalls, and battle arenas for 026-z2-gb.

Outputs:
  - src/unique_caves.inc     (BANK_CAVES: CaveMetatileTiles, CaveCollisionTable, 1:1 Cave rooms + conn + actors)
  - src/unique_biome.inc     (BANK_BATTLE / BANK_UNIQUE: BiomeMetatileTiles, BiomeCollisionTable, 1:1 Outdoor/Bridge/Battle rooms + actors)
  - src/unique_towns.inc     (BANK_TOWNS: BaguExteriorRoom, BaguInteriorRoom, KingsTombRoom + actors)
  - src/unique_key_areas.inc (BANK_UNIQUE: Overworld (world, x, y) -> Scene/Room/Spawn/Flags dispatch table)
"""

from __future__ import annotations
from pathlib import Path
import nes_z2
from nes_z2 import ROM, prg_off as off, rdb, rdw, decode_nes_area

ROOT = Path(__file__).resolve().parent.parent

def encode_packbits(grid_col_major: list[int]) -> list[int]:
    """Encode flat column-major bytes matching DecompressRoomRle in src/level.asm."""
    out: list[int] = []
    n = len(grid_col_major)
    i = 0
    while i < n:
        run = 1
        while i + run < n and grid_col_major[i + run] == grid_col_major[i] and run < 127:
            run += 1
        if run >= 3:
            out.append(0x80 | run)
            out.append(grid_col_major[i])
            i += run
        else:
            lit_start = i
            lit_len = 0
            while i < n and lit_len < 127:
                r = 1
                while i + r < n and grid_col_major[i + r] == grid_col_major[i] and r < 3:
                    r += 1
                if r >= 3:
                    break
                lit_len += 1
                i += 1
            if lit_len > 0:
                out.append(lit_len)
                out.extend(grid_col_major[lit_start : lit_start + lit_len])
    out.append(0)
    return out

def emit_rle_bytes(toks: list[int]) -> list[str]:
    lines = []
    for k in range(0, len(toks), 16):
        lines.append("\tdb " + ", ".join(f"${b:02X}" for b in toks[k : k + 16]))
    return lines

# ---------------------------------------------------------------------------
# Metatile Tables
# ---------------------------------------------------------------------------

CAVE_MT_TABLE = [
    (0,  0x00, (0x00, 0x00, 0x00, 0x00), "COLL_PASSABLE", "Black sky / air"),
    (1,  0x52, (0x05, 0x06, 0x03, 0x04), "COLL_SOLID",    "Cave rock top cap (NES $52)"),
    (2,  0x53, (0x01, 0x03, 0x02, 0x04), "COLL_SOLID",    "Cave solid rock fill (NES $53)"),
    (3,  0x54, (0x05, 0x07, 0x06, 0x08), "COLL_SOLID",    "Cave rock rim (NES $54)"),
    (4,  0x55, (0x01, 0x02, 0x07, 0x08), "COLL_SOLID",    "Cave stalactite overhang (NES $55)"),
    (5,  0x4D, (0x00, 0x00, 0x0D, 0x0D), "COLL_PASSABLE", "Cave bridge rope rail (NES $4D)"),
    (6,  0x5D, (0x0C, 0x0C, 0x00, 0x00), "COLL_SOLID",    "Cave bridge deck (NES $5D)"),
    (7,  0x80, (0x09, 0x09, 0x0A, 0x0A), "COLL_LAVA",     "Cave lava/water surface (NES $80)"),
    (8,  0x89, (0x0B, 0x0B, 0x0B, 0x0B), "COLL_LAVA",     "Cave deep lava/water (NES $89)"),
    (9,  0x85, (0x14, 0x15, 0x14, 0x15), "COLL_PASSABLE", "Cave fluted column shaft (NES $85)"),
    (10, 0x86, (0x10, 0x12, 0x11, 0x13), "COLL_PASSABLE", "Cave column capital (NES $86)"),
    (11, 0x8B, (0x0E, 0x0E, 0x0F, 0x0F), "COLL_SOLID",    "Cave stone brick barrier (NES $8B)"),
    (12, 0x8A, (0x00, 0x00, 0x00, 0x16), "COLL_PASSABLE", "Cave desert horizon step (NES $8A)"),
    (13, 0x8F, (0x17, 0x18, 0x17, 0x18), "COLL_SOLID",    "Cave canyon subsoil (NES $8F)"),
    (14, 0x40, (0x00, 0x00, 0x00, 0x00), "COLL_PLATFORM", "MT_ELEVATOR shaft (NES $40)"),
    (15, 0x46, (0x19, 0x00, 0x1A, 0x00), "COLL_PASSABLE", "Cave cactus top L (NES $46)"),
    (16, 0x47, (0x1A, 0x00, 0x1A, 0x00), "COLL_PASSABLE", "Cave cactus trunk (NES $47)"),
    (17, 0x48, (0x19, 0x00, 0x1A, 0x1B), "COLL_PASSABLE", "Cave cactus arm R (NES $48)"),
    (18, 0x49, (0x1A, 0x1C, 0x1A, 0x00), "COLL_PASSABLE", "Cave cactus arm L (NES $49)"),
    (19, 0x8F, (0x1D, 0x1D, 0x1D, 0x1D), "COLL_SOLID",    "Cave sand subsoil alt"),
]
NES_TO_CAVE_MT = {row[1]: row[0] for row in CAVE_MT_TABLE}
CAVE_COLL = {row[0]: row[3] for row in CAVE_MT_TABLE}

BIOME_MT_TABLE = [
    (0,  0x00, (0x00, 0x00, 0x00, 0x00), "COLL_PASSABLE", "Sky / Air (NES $00)"),
    (1,  0x52, (0x10, 0x11, 0x0E, 0x0F), "COLL_SOLID",    "Rock cap / ledge (NES $52)"),
    (2,  0x53, (0x0C, 0x0E, 0x0D, 0x0F), "COLL_SOLID",    "Rock solid fill (NES $53)"),
    (3,  0x55, (0x0C, 0x0D, 0x12, 0x13), "COLL_SOLID",    "Rock rim (NES $55)"),
    (4,  0x4D, (0x00, 0x00, 0x17, 0x17), "COLL_PASSABLE", "Bridge rope rail (NES $4D)"),
    (5,  0x5D, (0x18, 0x18, 0x00, 0x00), "COLL_SOLID",    "Bridge deck (NES $5D)"),
    (6,  0x80, (0x14, 0x14, 0x15, 0x15), "COLL_WATER",    "Water / Lava surface (NES $80)"),
    (7,  0x89, (0x16, 0x16, 0x16, 0x16), "COLL_LAVA",     "Deep Water / Lava (NES $89)"),
    (8,  0x56, (0x1B, 0x1D, 0x1C, 0x1E), "COLL_SOLID",    "Dolmen L cap (NES $56)"),
    (9,  0x57, (0x1D, 0x1D, 0x1E, 0x1E), "COLL_SOLID",    "Dolmen beam (NES $57)"),
    (10, 0x58, (0x1D, 0x1F, 0x1E, 0x20), "COLL_SOLID",    "Dolmen R cap (NES $58)"),
    (11, 0x59, (0x74, 0x76, 0x75, 0x77), "COLL_SOLID",    "Vertical Dolmen / Cliff top (NES $59)"),
    (12, 0x5A, (0x75, 0x77, 0x75, 0x77), "COLL_SOLID",    "Vertical Dolmen / Cliff shaft (NES $5A)"),
    (13, 0x5B, (0x21, 0x23, 0x21, 0x23), "COLL_PASSABLE", "Tree stump top (NES $5B)"),
    (14, 0x40, (0x00, 0x00, 0x00, 0x00), "COLL_PLATFORM", "MT_ELEVATOR / Air (NES $40)"),
    (15, 0x5C, (0x21, 0x23, 0x22, 0x24), "COLL_SOLID",    "Tree stump base (NES $5C)"),
    (16, 0x8B, (0x19, 0x19, 0x1A, 0x1A), "COLL_SOLID",    "Brick wall / platform (NES $8B)"),
    (17, 0x8A, (0x00, 0x00, 0x00, 0x27), "COLL_PASSABLE", "Desert sand surface (NES $8A)"),
    (18, 0x8F, (0x7C, 0x7D, 0x7C, 0x7D), "COLL_SOLID",    "Earth ground fill (NES $8F)"),
    (19, 0x90, (0x46, 0x48, 0x47, 0x49), "COLL_SOLID",    "Forest leafy floor (NES $90)"),
    (20, 0x81, (0x6D, 0x00, 0x6F, 0x00), "COLL_PASSABLE", "Tall weed / stalk (NES $81)"),
    (21, 0x82, (0x6D, 0x6D, 0x6F, 0x6F), "COLL_PASSABLE", "Double weeds / grass tufts (NES $82)"),
    (22, 0x87, (0x6A, 0x6A, 0x6B, 0x6B), "COLL_SOLID",    "Swamp reeds top (NES $87)"),
    (23, 0x91, (0x6B, 0x6B, 0x6B, 0x6B), "COLL_SOLID",    "Swamp mud subsoil (NES $91)"),
    (24, 0x4B, (0x3E, 0x40, 0x3F, 0x41), "COLL_PASSABLE", "Forest tree trunk (NES $4B)"),
    (25, 0x4C, (0x63, 0x64, 0x25, 0x26), "COLL_PASSABLE", "Desert shrub / tree fork (NES $4C)"),
    (26, 0x8C, (0x38, 0x3A, 0x39, 0x3B), "COLL_PASSABLE", "Forest canopy full (NES $8C)"),
    (27, 0x8D, (0x38, 0x3A, 0x3C, 0x3D), "COLL_PASSABLE", "Forest canopy bottom edge (NES $8D)"),
    (28, 0x46, (0x4A, 0x00, 0x4B, 0x00), "COLL_PASSABLE", "Cactus top L (NES $46)"),
    (29, 0x47, (0x4B, 0x00, 0x4B, 0x00), "COLL_PASSABLE", "Cactus trunk (NES $47)"),
    (30, 0x48, (0x4A, 0x00, 0x4B, 0x4C), "COLL_PASSABLE", "Cactus arm R (NES $48)"),
    (31, 0x49, (0x4B, 0x4D, 0x4B, 0x00), "COLL_PASSABLE", "Cactus arm L (NES $49)"),
    (32, 0x51, (0x4E, 0x50, 0x4F, 0x51), "COLL_PASSABLE", "Volcano sky / crags (NES $51)"),
    (33, 0xC5, (0x52, 0x54, 0x53, 0x55), "COLL_PASSABLE", "Graveyard cross (NES $C5)"),
    (34, 0xC6, (0x56, 0x57, 0x00, 0x00), "COLL_PASSABLE", "Gravestone (NES $C6)"),
    (35, 0xC7, (0x58, 0x59, 0x00, 0x00), "COLL_PASSABLE", "Slanted cross (NES $C7)"),
    (36, 0xC0, (0x4C, 0x4E, 0x4C, 0x4E), "COLL_PASSABLE", "Curtain top (NES $C0)"),
    (37, 0xC1, (0x4C, 0x4E, 0x4D, 0x4F), "COLL_PASSABLE", "Curtain bottom (NES $C1)"),
    (38, 0xC9, (0x5C, 0x5C, 0x5C, 0x5C), "COLL_SOLID",    "Palace carpet floor (NES $C9)"),
    (39, 0x85, (0x61, 0x62, 0x61, 0x62), "COLL_PASSABLE", "Column shaft (NES $85)"),
    (40, 0x86, (0x5D, 0x5F, 0x5E, 0x60), "COLL_PASSABLE", "Column capital (NES $86)"),
    (41, 0x4E, (0x70, 0x71, 0x72, 0x73), "COLL_PASSABLE", "Fence rail L (NES $4E)"),
    (42, 0x4F, (0x5A, 0x71, 0x5B, 0x73), "COLL_PASSABLE", "Fence rail R (NES $4F)"),
    (43, 0x50, (0x68, 0x69, 0x68, 0x69), "COLL_SOLID",    "Sand/Floor alt (NES $50)"),
    (44, 0x40, (0x67, 0x67, 0x67, 0x67), "COLL_PASSABLE", "Forest Black Sky (NES $40 backdrop)"),
    (45, 0xC2, (0x32, 0x34, 0x33, 0x35), "COLL_PASSABLE", "Forest Cloud L+M (NES $C2)"),
    (46, 0xC3, (0x34, 0x36, 0x35, 0x37), "COLL_PASSABLE", "Forest Cloud M+R (NES $C3)"),
    (47, 0xC4, (0x36, 0x67, 0x37, 0x67), "COLL_PASSABLE", "Forest Cloud R (NES $C4)"),
    (48, 0x84, (0x44, 0x44, 0x45, 0x45), "COLL_PASSABLE", "Forest Undergrowth (NES $84)"),
    (49, 0x81, (0x42, 0x67, 0x43, 0x67), "COLL_PASSABLE", "Forest Fern Stalk (NES $81)"),
    (50, 0x83, (0x6C, 0x6C, 0x6E, 0x6E), "COLL_PASSABLE", "Grass tufts (NES $83)"),
]
NES_TO_BIOME_MT = {row[1]: row[0] for row in BIOME_MT_TABLE[:44]}
NES_TO_BIOME_MT[0x54] = 1
NES_TO_BIOME_MT[0x8E] = 18
NES_TO_BIOME_MT[0x83] = 50
BIOME_COLL = {row[0]: row[3] for row in BIOME_MT_TABLE}

NES_TOWN_MT = {
    0x00: 0,
    0x44: 41,
    0x45: 28,
    0x46: 63,
    0x47: 64,
    0x48: 65,
    0x4A: 66,
    0x4B: 67,
    0x4C: 68,
    0x4D: 69,
    0x53: 29,
    0x54: 29,
    0x82: 112,
    0x83: 113,
    0x84: 114,
    0x85: 115,
    0x86: 34,
    0x8C: 116,
    0x91: 41,
    0x93: 118,
    0x94: 117,
    0x95: 119,
    0x96: 120,
    0x97: 121,
    0x98: 122,
    0xC0: 50,
    0xC1: 51,
    0xC2: 52,
    0xC3: 53,
    0xC7: 54,
    0xC8: 55,
    0xC9: 56,
    0xCA: 57,
    0xCB: 58,
    0xCC: 59,
    0xD3: 58,
    0xD6: 41,
    0xE5: 54,
    0xE6: 55,
    0xE7: 50,
    0xE8: 51,
    0xE9: 60,
}

NES_ENEMY_B1 = {
    0x00: ("ENT_FAIRY", 0),
    0x01: ("ENT_RED_JAR", 0),
    0x03: ("ENT_MYU", 0),
    0x04: ("ENT_BOT", 0),
    0x05: ("ENT_BOT", 1),
    0x06: ("ENT_MOA", 0),
    0x07: ("ENT_ACHE", 0),
    0x0A: ("ENT_ACHE", 1),
    0x0B: ("ENT_BUBBLE_GEN", 0),
    0x0C: ("ENT_ROCK_GEN", 0),
    0x0D: ("ENT_DEELER", 0),
    0x0E: ("ENT_DEELER", 1),
    0x0F: ("ENT_BAGOBAGO", 1),
    0x10: ("ENT_BAGOBAGO", 0),
    0x11: ("ENT_OCTOROK", 0),
    0x12: ("ENT_OCTOROK", 1),
    0x14: ("ENT_MOBLIN", 0),
    0x15: ("ENT_MOBLIN", 1),
    0x16: ("ENT_MOBLIN", 2),
    0x17: ("ENT_DAIRA", 0),
    0x18: ("ENT_DAIRA", 1),
    0x19: ("ENT_GORIYA", 0),
    0x1A: ("ENT_GORIYA", 1),
    0x1B: ("ENT_GORIYA", 2),
    0x1C: ("ENT_LOWDER", 0),
    0x1F: ("ENT_MEGMAT", 0),
    0x20: ("ENT_GELDARM", 0),
    0x21: ("ENT_MOBLIN", 1),
    0x22: ("ENT_MOBLIN", 1),
}

NES_ENEMY_B2 = {
    0x00: ("ENT_FAIRY", 0),
    0x01: ("ENT_RED_JAR", 0),
    0x03: ("ENT_MYU", 0),
    0x04: ("ENT_BOT", 0),
    0x05: ("ENT_BOT", 1),
    0x06: ("ENT_MOA", 1),
    0x07: ("ENT_ACHE", 0),
    0x0A: ("ENT_ACHE", 1),
    0x0B: ("ENT_BUBBLE_GEN", 0),
    0x0C: ("ENT_ROCK_GEN", 0),
    0x0D: ("ENT_DEELER", 0),
    0x0E: ("ENT_DEELER", 1),
    0x0F: ("ENT_BAGOBAGO", 1),
    0x10: ("ENT_BAGOBAGO", 0),
    0x11: ("ENT_OCTOROK", 1),
    0x12: ("ENT_OCTOROK", 1),
    0x14: ("ENT_TEKTITE", 0),
    0x15: ("ENT_GIROBOKKU", 0),
    0x16: ("ENT_LEEVER", 0),
    0x17: ("ENT_BOON", 0),
    0x18: ("ENT_ZORA", 0),
    0x19: ("ENT_ARULOWDER", 0),
    0x1A: ("ENT_LIZALFOS", 1),
    0x1B: ("ENT_LIZALFOS", 0),
    0x1C: ("ENT_LIZALFOS", 2),
    0x1D: ("ENT_LIZALFOS", 0),
}

ITEMS_MAP = {
    6:  ("ENT_HAMMER", 0),
    10: ("ENT_PBAG", 0),   # 50 EXP
    11: ("ENT_PBAG", 1),   # 100 EXP
    12: ("ENT_PBAG", 2),   # 200 EXP
    13: ("ENT_PBAG", 3),   # 500 EXP
    14: ("ENT_MAGIC_CONT", 0),
    15: ("ENT_HEART_CONT", 0),
    16: ("ENT_BLUE_JAR", 0),
    17: ("ENT_RED_JAR", 0),
    18: ("ENT_1UP_DOLL", 0),
    19: ("ENT_KEY_ITEM", 10), # Child (extra idx 10 - 6 = 4 -> wait check LoadKeyItemSprite 0..11!)
    20: ("ENT_KEY_ITEM", 6),  # Trophy
    21: ("ENT_KEY_ITEM", 8),  # Medicine
}
# Note: in LoadKeyItemSprite (src/hud.asm) & constants.inc:
#   0..5 = Glove, Raft, Flute, Cross, Boots, Magic Key
#   6..11 = Trophy, Mirror, Medicine, Water of Life, Child, Bagu's Letter
# Wait check CheckKeyItemCollect (enemies.asm) / wKeyItems+1 bits vs sprite index:
#   In constants.inc: KEYITEM_TROPHY=6, KEYITEM_MIRROR=7, KEYITEM_HI_MEDICINE=0, WATER=1, CHILD=2, LETTER=3.
#   Check enemies.asm ENT_KEY_ITEM param mapping before assuming 8 vs 10!

def pick_row_map(grid: list[list[int]], width: int) -> list[int]:
    has_canopy = any(grid[r][c] in (0x8C, 0x8D) for r in (1, 2, 3, 4) for c in range(width))
    has_elev = any(grid[r][c] == 0x40 for r in range(13) for c in range(width))
    if has_elev:
        # Preserve elevator shaft, bridge decks (row 9), & high ledge headroom across r0..r12
        if any(grid[9][c] == 0x5D for c in range(width)):
            return [0, 2, 4, 6, 7, 9, 10, 11, 12]
        return [0, 2, 4, 6, 7, 8, 10, 11, 12]
    if has_canopy:
        return [0, 3, 4, 7, 8, 9, 10, 11, 12]
    if any(grid[8][c] == 0x5D for c in range(width)) and not any(grid[r][c] == 0x52 for r in (1, 2, 3, 4) for c in range(width)):
        return [0, 5, 6, 7, 8, 9, 10, 11, 12]
    if any(grid[r][c] == 0x52 for r in (1, 2, 3, 4) for c in range(width)):
        if any(grid[r][c] == 0x52 for r in (2, 3) for c in range(width)):
            return [0, 1, 2, 4, 6, 8, 10, 11, 12]
        return [0, 2, 3, 4, 6, 8, 10, 11, 12]
    if any(grid[5][c] == 0x52 for c in range(width)):
        return [0, 2, 4, 5, 7, 9, 10, 11, 12]
    if any(grid[6][c] in (0x52, 0x5D) for c in range(width)):
        return [0, 2, 4, 6, 7, 9, 10, 11, 12]
    if any(grid[r][c] == 0x55 for r in (2, 3, 4) for c in range(width)):
        return [0, 3, 5, 7, 8, 9, 10, 11, 12]
    return [0, 5, 6, 7, 8, 9, 10, 11, 12]

def find_floor_y(gb_col_grid: list[list[int]], coll_tbl: dict[int, str], col: int, approx_gb_r: int) -> int:
    """Find feet Y (floor top = row * 16) at or below approx_gb_r in col."""
    w = len(gb_col_grid)
    c = max(0, min(w - 1, col))
    for r in range(max(1, approx_gb_r), 9):
        if coll_tbl.get(gb_col_grid[c][r], "COLL_PASSABLE") in ("COLL_SOLID", "COLL_PLATFORM"):
            return r * 16
    return 112

def carve_ledge_headroom(col_grid: list[list[int]], coll_tbl: dict[int, str]) -> None:
    """Row compression can leave a climbable NES ledge with too little air on the low side:
    Link (26px) stepping up onto a neighbour's floor needs that floor's two rows above it
    open in his own column too. Carve them (to backdrop 0) where they turned solid.
    Fixes e.g. CaveMi24/25 (Child cave), whose col 7/8 step left 16px."""
    def is_open(c: int, r: int) -> bool:
        return coll_tbl.get(col_grid[c][r], "COLL_PASSABLE") not in ("COLL_SOLID", "COLL_PLATFORM")

    def bands(c: int) -> list[tuple[int, int]]:
        out, r = [], 0
        while r < 9:
            if is_open(c, r):
                top = r
                while r < 9 and is_open(c, r):
                    r += 1
                if r < 9:
                    out.append((top, r))  # open rows top..r-1, floor row r
            else:
                r += 1
        return out

    width = len(col_grid)
    for c in range(width):
        for n in (c - 1, c + 1):
            if not 0 <= n < width:
                continue
            for top_c, fc in bands(c):
                for top_n, fn in bands(n):
                    if not (fn < fc <= fn + 3):
                        continue
                    if max(top_c, top_n) > min(fc, fn) - 1:
                        continue  # bands don't share any air
                    for r in range(max(1, fn - 2), fn):
                        if not is_open(c, r):
                            col_grid[c][r] = 0


def convert_area(bank: int, ptr_base: int, eptr_base: int, conn_base: int, area_idx: int,
                 nes_to_mt: dict[int, int], coll_tbl: dict[int, str],
                 enter_page: int = 0, item_flag_override: dict[str, int] | None = None):
    aptr = rdw(bank, ptr_base + area_idx * 2)
    eptr = rdw(bank, eptr_base + area_idx * 2)
    conn = [rdb(bank, conn_base + area_idx * 4 + k) for k in range(4)]
    w, b2, nes_grid, nes_items = decode_nes_area(bank, aptr, 0)

    c_start = 0
    if w == 16:
        c_start = enter_page * 16
    c_end = c_start + w

    row_map = pick_row_map(nes_grid, c_end)
    col_grid: list[list[int]] = []
    for c in range(c_start, c_end):
        col_bytes = [nes_to_mt[nes_grid[sr][c]] for sr in row_map]
        if coll_tbl is CAVE_COLL:
            # Ensure >= 32px (2 rows) headroom under compressed ceilings
            for r in range(2, 9):
                if coll_tbl[col_bytes[r]] == "COLL_SOLID" and col_bytes[r - 1] == 0:
                    if col_bytes[r - 2] in (1, 2, 3, 4) and all(col_bytes[k] in (1, 2, 3, 4) for k in range(r - 1)):
                        col_bytes[r - 2] = 0
                        if r >= 3 and col_bytes[r - 3] in (1, 2):
                            col_bytes[r - 3] = 4
            # Also keep elevator shaft row 4 clear above platform row 6
            if col_bytes[6] == 14 and col_bytes[4] in (1, 2, 3, 4):
                col_bytes[4] = 0
                if col_bytes[3] in (1, 2):
                    col_bytes[3] = 4
        col_grid.append(col_bytes)

    if coll_tbl is CAVE_COLL:
        carve_ledge_headroom(col_grid, coll_tbl)

    # Actors: collect items + enemies inside [c_start, c_end)
    actors: list[tuple[str, int, int, int]] = []

    def approx_gb_r(nes_r: int) -> int:
        best_r, best_d = 6, 99
        for gr in range(1, 8):
            d = abs(row_map[gr] - nes_r)
            if d < best_d:
                best_d, best_r = d, gr
        return best_r

    for ix, iy, it_id in nes_items:
        if not (c_start <= ix < c_end):
            continue
        if it_id not in ITEMS_MAP:
            continue
        ent_name, param = ITEMS_MAP[it_id]
        if item_flag_override and ent_name in item_flag_override:
            param = item_flag_override[ent_name]
        lx = ix - c_start
        x_px = lx * 16
        # Item sits on floor below its NES row
        y_px = find_floor_y(col_grid, coll_tbl, lx, approx_gb_r(iy))
        # Clamp safely away from exact edges if in 16-col screen
        x_px = max(16, min(w * 16 - 24, x_px))
        actors.append((ent_name, x_px, y_px, param))

    etable = NES_ENEMY_B1 if bank == 1 else NES_ENEMY_B2
    eaddr = 0x88A0 + (eptr - 0x7000)
    elen = rdb(bank, eaddr)
    pos = 1
    while pos + 1 < elen and len(actors) < 6:
        xy = rdb(bank, eaddr + pos)
        code = rdb(bank, eaddr + pos + 1)
        pos += 2
        nes_id = code & 0x3F
        if nes_id not in etable:
            raise ValueError(f"Bank {bank} area {area_idx:#04x} unmapped enemy {nes_id:#04x}")
        ex = ((code >> 6) & 3) * 16 + (xy & 0x0F)
        ey = xy >> 4
        if not (c_start <= ex < c_end):
            continue
        ent_name, param = etable[nes_id]
        lx = ex - c_start
        x_px = max(16, min(w * 16 - 24, lx * 16))
        if ent_name in ("ENT_MOA", "ENT_ACHE", "ENT_GIROBOKKU", "ENT_BOON", "ENT_FAIRY"):
            y_px = max(32, min(96, approx_gb_r(ey) * 16))
        elif ent_name == "ENT_DEELER":
            y_px = 40
        elif ent_name in ("ENT_BAGOBAGO", "ENT_ZORA"):
            y_px = 112
        elif ent_name == "ENT_BUBBLE_GEN":
            ent_name = "ENT_BUBBLE"
            y_px = 80
        else:
            y_px = find_floor_y(col_grid, coll_tbl, lx, approx_gb_r(ey))
        actors.append((ent_name, x_px, y_px, param))

    return {
        "aptr": aptr,
        "w": w,
        "c_start": c_start,
        "conn": conn,
        "col_grid": col_grid,
        "actors": actors,
        "row_map": row_map,
    }

# ---------------------------------------------------------------------------
# 3. Persistent Container / Doll / PBag Bit Assignments
# ---------------------------------------------------------------------------
# Containers:
#   wContainersFound bits 0..3 = Hearts: 0=WH(54,32), 1=WH(62,34), 2=EH(63,26), 3=EH(57,69)
#   wContainersFound bits 4..7 = Magic:  4=WH(16,30), 5=DM(8,34),  6=MI(41,28), 7=Spare
# 1-Up Dolls:
#   wDollsFound bits 0..5 = Dolls: 0=WH(8,41), 1=WH(38,72), 2=EH(26,51), 3=EH(48,14), 4..5=Unused
# Unique P-Bags (new SRAM byte wUniqueBagsFound bits 0..5):
#   bit 0 = WH(37,12) 50, bit 1 = WH(20,56) 100, bit 2 = WH(38,32)+R 200,
#   bit 3 = EH(10,28) 200, bit 4 = EH(54,61) 500, bit 5 = EH(53,34) 500,
#   bit 6 = EH(4,61) 500, bit 7 = EH Caves (25,41)+R / (31,48)+R

# Note on ENT_PBAG persistence: param bits 0..1 = value tier (0=50,1=100,2=200,3=500),
# bits 2..4 = unique bag index 0..7? Wait if bit 7 set, bits 0..1 = tier and bits 2..4 = bagIdx!
def pbag_param(tier: int, uid: int) -> int:
    return 0x80 | ((uid & 7) << 2) | (tier & 3)

# ---------------------------------------------------------------------------
# 4. Build All Cave Rooms (WH, DM, EH, MI Pitfall Caves)
# ---------------------------------------------------------------------------
cave_specs = [
    # (name, bank, ptr_base, eptr_base, conn_base, nes_map, enter_page, overrides)
    ("CaveWhParapa",       1, 0x8523, 0x85A1, 0x871B, 0x07, 0, None),            # 0: WH (48,11) <-> (55,16)
    ("CaveWhWCoast0",      1, 0x8523, 0x85A1, 0x871B, 0x09, 0, None),            # 1: WH (1,28) -> R
    ("CaveWhWCoast1",      1, 0x8523, 0x85A1, 0x871B, 0x0A, 0, None),            # 2: mid
    ("CaveWhWCoast2",      1, 0x8523, 0x85A1, 0x871B, 0x0B, 0, None),            # 3: -> WH (3,32)
    ("CaveWhMidoroE0",     1, 0x8523, 0x85A1, 0x871B, 0x0C, 0, None),            # 4: WH (38,32) -> R
    ("CaveWhMidoroE1",     1, 0x8523, 0x85A1, 0x871B, 0x0D, 0, {"ENT_PBAG": pbag_param(2, 2)}), # 5: 200 P-Bag
    ("CaveWhMidoroB0",     1, 0x8523, 0x85A1, 0x871B, 0x0E, 0, None),            # 6: WH (9,39) -> R
    ("CaveWhMidoroB1",     1, 0x8523, 0x85A1, 0x871B, 0x0F, 0, None),            # 7: Medicine
    ("CaveWhEastMtn0",     1, 0x8523, 0x85A1, 0x871B, 0x10, 0, None),            # 8: WH (54,32) -> R
    ("CaveWhEastMtn1",     1, 0x8523, 0x85A1, 0x871B, 0x11, 0, {"ENT_HEART_CONT": 0}), # 9: Heart #0
    ("CaveWhTombTun0",     1, 0x8523, 0x85A1, 0x871B, 0x12, 0, None),            # 10: WH (50,66) -> R
    ("CaveWhTombTun1",     1, 0x8523, 0x85A1, 0x871B, 0x13, 0, None),            # 11: -> WH (59,72)
    ("CaveWhTrophy",       1, 0x8523, 0x85A1, 0x871B, 0x21, 3, None),            # 12: WH (29,2) Trophy
    ("CaveWhMagic",        1, 0x8523, 0x85A1, 0x871B, 0x2D, 0, {"ENT_MAGIC_CONT": 4}), # 13: WH (16,30) Magic #0
]
# DM 1..26 -> indices 14..39
for dm_m in range(1, 27):
    ov = {"ENT_MAGIC_CONT": 5} if dm_m == 0x1A else None
    ep = 1 if dm_m == 0x1A else 0
    cave_specs.append((f"CaveDm{dm_m:02X}", 1, 0xA000, 0xA07E, 0xA1F8, dm_m, ep, ov))
# EH Caves -> indices 40..51
eh_cave_ids = [
    (0x08, None),
    (0x09, None),
    (0x0A, {"ENT_PBAG": pbag_param(3, 7)}),
    (0x0B, None),
    (0x0C, {"ENT_PBAG": pbag_param(3, 7)}),
    (0x0D, None),
    (0x0E, None),
    (0x10, None),
    (0x13, None),
    (0x14, None),
]
for eh_m, ov in eh_cave_ids:
    cave_specs.append((f"CaveEh{eh_m:02X}", 2, 0x8523, 0x85A1, 0x871B, eh_m, 0, ov))
# MI Pitfall Caves (0x22..0x25) -> indices 50..53
mi_cave_ids = [
    (0x22, 1, None),
    (0x23, 1, None),
    (0x24, 1, {"ENT_MAGIC_CONT": 6}),
    (0x25, 1, None),
]
for mi_m, ep, ov in mi_cave_ids:
    cave_specs.append((f"CaveMi{mi_m:02X}", 2, 0xA000, 0xA07E, 0xA1F8, mi_m, ep, ov))

# Map (world_group, nes_map) -> cave index so conn (L, D, U, R) resolves cleanly!
def decode_conn_target(raw: int, nes_map_to_idx: dict[int, int]) -> tuple[int, int]:
    """Decode NES conn byte ($FC=Exit OW, $FD=Warp OW, $FF=Blocked, else (target<<2)|scr)."""
    if raw == 0xFF or raw == 0x00:
        return (0xFF, 0) # Blocked unless 0x00? Wait in Caves 0x00 in D/U means no elevator!
    if raw == 0xFC:
        return (0xFE, 0) # Exit back to entry Overworld square
    if raw == 0xFD:
        return (0xFD, 0) # Warp to paired Overworld destination square!
    tgt = (raw >> 2) & 0x3F
    scr = raw & 3
    if tgt in nes_map_to_idx:
        return (nes_map_to_idx[tgt], scr)
    return (0xFF, 0)

wh_c_idx = {0x09:1, 0x0A:2, 0x0B:3, 0x0C:4, 0x0D:5, 0x0E:6, 0x0F:7, 0x10:8, 0x11:9, 0x12:10, 0x13:11}
dm_c_idx = {m: 14 + (m - 1) for m in range(1, 27)}
eh_c_idx = {eh_m: 40 + k for k, (eh_m, _) in enumerate(eh_cave_ids)}
mi_c_idx = {0x22: 50, 0x23: 51, 0x24: 52, 0x25: 53}

cave_data = []
for idx, (cname, bk, pbase, ebase, cbase, nmap, ep, ov) in enumerate(cave_specs):
    res = convert_area(bk, pbase, ebase, cbase, nmap, NES_TO_CAVE_MT, CAVE_COLL, ep, ov)
    res["name"] = cname
    res["bank"] = bk
    res["pbase"] = pbase
    res["nmap"] = nmap
    # Resolve L, D, U, R connections
    if bk == 1 and pbase == 0x8523: lookup = wh_c_idx
    elif bk == 1: lookup = dm_c_idx
    elif bk == 2 and pbase == 0x8523: lookup = eh_c_idx
    else: lookup = mi_c_idx
    # Note: In NES conn, raw==0x00 in L/R could mean world exit 0 or nothing, wait in all WH/DM/EH caves L/R use $FC/$FD or map link, while D/U use $00/$FF when unused!
    cL = decode_conn_target(res["conn"][0], lookup)
    cD = decode_conn_target(res["conn"][1], lookup)
    cU = decode_conn_target(res["conn"][2], lookup)
    cR = decode_conn_target(res["conn"][3], lookup)
    if cname == "CaveWhTrophy":
        cL = (0xFF, 0)
        cR = (0xFE, 0)
    elif cname == "CaveWhMagic":
        cL = (0xFE, 0)
        cR = (0xFF, 0)
    elif cname == "CaveDm1A":
        cL = (0xFE, 0)
        cR = (0xFE, 0)
    if cname in ("CaveMi22", "CaveMi23", "CaveMi24", "CaveMi25"):
        cL = (0xFE, 0)
        cR = (0xFE, 0)
    res["gb_conn"] = (cL[0], cL[1], cD[0], cD[1], cU[0], cU[1], cR[0], cR[1])
    cave_data.append(res)

# Emit unique_caves.inc
c_lines = [
    '; Auto-generated by tools/gen_unique_areas.py from roms/z2.nes',
    '',
    f'; CAVE_MT_COUNT = {len(CAVE_MT_TABLE)}',
    '',
    'SECTION "CaveDataBank", ROMX, BANK[BANK_CAVES]',
    '',
    'CaveMetatileTiles::',
]
for mid, nmt, qt, coll, desc in CAVE_MT_TABLE:
    c_lines.append(f"\tdb ${qt[0]:02X}, ${qt[1]:02X}, ${qt[2]:02X}, ${qt[3]:02X} ; {mid}: {desc}")
c_lines += ['', 'CaveCollisionTable::']
for mid, nmt, qt, coll, desc in CAVE_MT_TABLE:
    c_lines.append(f"\tdb {coll:13s} ; {mid}: {desc}")

# Deduplicate identical RLE layouts across caves!
rle_cache: dict[bytes, str] = {}
c_lines += ['', 'CaveRoomMetaTable:: ; 11 bytes/entry: dw rlePtr, db width, L,Lscr, D,Dscr, U,Uscr, R,Rscr']
for idx, cd in enumerate(cave_data):
    flat = bytes(b for col in cd["col_grid"] for b in col)
    if flat not in rle_cache:
        rle_cache[flat] = f"CaveRle_{cd['name']}"
    lbl = rle_cache[flat]
    gc = cd["gb_conn"]
    c_lines.append(f"\tdw {lbl:20s} ; {idx:2d}: {cd['name']} (aptr=${cd['aptr']:04X})")
    c_lines.append(f"\tdb {cd['w']}, ${gc[0]:02X}, {gc[1]}, ${gc[2]:02X}, {gc[3]}, ${gc[4]:02X}, {gc[5]}, ${gc[6]:02X}, {gc[7]}")

c_lines += ['', 'CaveActorPtrs::']
for idx, cd in enumerate(cave_data):
    c_lines.append(f"\tdw CaveActors_{cd['name']} ; {idx:2d}")
c_lines.append('')

emitted_rle = set()
for cd in cave_data:
    flat = bytes(b for col in cd["col_grid"] for b in col)
    lbl = rle_cache[flat]
    if lbl not in emitted_rle:
        emitted_rle.add(lbl)
        toks = encode_packbits(list(flat))
        c_lines.append(f"{lbl}::")
        c_lines.extend(emit_rle_bytes(toks))

c_lines.append('')
for cd in cave_data:
    c_lines.append(f"CaveActors_{cd['name']}::")
    c_lines.append(f"\tdb {len(cd['actors'])}")
    for en, xpx, ypx, prm in cd["actors"]:
        c_lines.append(f"\tdb {en}, LOW({xpx}), HIGH({xpx}), {ypx}, ${prm:02X}")

c_lines.append('')
(ROOT / "src" / "include" / "unique_caves.inc").write_text("\n".join(c_lines), encoding="utf-8")
print(f"Wrote src/unique_caves.inc: {len(cave_data)} caves, {len(emitted_rle)} unique RLE layouts")

# ---------------------------------------------------------------------------
# 5. Build All Outdoor Unique Areas, Bridges, Battle Arenas & MI Outdoor Pitfalls
# ---------------------------------------------------------------------------
# Indices BIOME_ROOM_*:
biome_specs = [
    # Bridges & Bubble Path & Dolmens & Unique Spots (WH):
    ("BiomeWhBridge01",    1, 0x8523, 0x85A1, 0x871B, 0x01, 0, None, False), # 0: WH Bridge (16,52)
    ("BiomeWhBridge02",    1, 0x8523, 0x85A1, 0x871B, 0x02, 0, None, False), # 1: WH Bridge (26,57)
    ("BiomeWhBridge04",    1, 0x8523, 0x85A1, 0x871B, 0x04, 0, None, False), # 2: WH Bridge (26,67) -> R 3
    ("BiomeWhBridge05",    1, 0x8523, 0x85A1, 0x871B, 0x05, 0, None, False), # 3: WH Bridge (34,67) <- L 2
    ("BiomeWhBubblePath",  1, 0x8523, 0x85A1, 0x871B, 0x06, 0, None, False), # 4: WH (61,27)
    ("BiomeWhFairy",       1, 0x8523, 0x85A1, 0x871B, 0x14, 1, None, False), # 5: WH (7,34)/(33,57) Fairy
    ("BiomeWhLostWoods0",  1, 0x8523, 0x85A1, 0x871B, 0x15, 0, None, False), # 6: WH (20,46)
    ("BiomeWhLostWoods1",  1, 0x8523, 0x85A1, 0x871B, 0x16, 0, None, False), # 7: WH (17,47)
    ("BiomeWhLostWoods2",  1, 0x8523, 0x85A1, 0x871B, 0x17, 0, None, False), # 8: WH (19,48)/(23,47)
    ("BiomeWhDolmenHeart", 1, 0x8523, 0x85A1, 0x871B, 0x26, 0, {"ENT_HEART_CONT": 1}, False), # 9: WH (62,34) Heart #1
    ("BiomeWhMidoDock",    1, 0x8523, 0x85A1, 0x871B, 0x29, 0, None, False), # 10: WH (61,47)
    ("BiomeWhSpec50",      1, 0x8523, 0x85A1, 0x871B, 0x2B, 0, {"ENT_PBAG": pbag_param(0, 0)}, False), # 11: WH (37,12) 50
    ("BiomeWhSpec100",     1, 0x8523, 0x85A1, 0x871B, 0x2E, 0, {"ENT_PBAG": pbag_param(1, 1)}, False), # 12: WH (20,56) 100
    ("BiomeWhSwampDoll",   1, 0x8523, 0x85A1, 0x871B, 0x33, 1, {"ENT_1UP_DOLL": 0}, False), # 13: WH (8,41) Doll #0
    ("BiomeWhSwampJar",    1, 0x8523, 0x85A1, 0x871B, 0x33, 2, None, False), # 14: WH (17,37) RedJar
    ("BiomeWhGraveJar",    1, 0x8523, 0x85A1, 0x871B, 0x38, 0, None, False), # 15: WH (48,62) Pyramid+Cross+RedJar
    ("BiomeWhRoadJar",     1, 0x8523, 0x85A1, 0x871B, 0x39, 3, None, False), # 16: WH (37,38) RedJar
    ("BiomeWhDesertDoll",  1, 0x8523, 0x85A1, 0x871B, 0x39, 2, {"ENT_1UP_DOLL": 1}, False), # 17: WH (38,72) Doll #1
    # EH Bridges & Unique Spots:
    ("BiomeEhBridge00",    2, 0x8523, 0x85A1, 0x871B, 0x00, 0, None, False), # 18: EH (35,63)
    ("BiomeEhBridge01",    2, 0x8523, 0x85A1, 0x871B, 0x01, 0, None, False), # 19: EH (37,70)
    ("BiomeEhBridge02",    2, 0x8523, 0x85A1, 0x871B, 0x02, 0, None, False), # 20: EH (21,46)
    ("BiomeEhBridge03",    2, 0x8523, 0x85A1, 0x871B, 0x03, 0, None, False), # 21: EH (17,51)
    ("BiomeEhBridge04",    2, 0x8523, 0x85A1, 0x871B, 0x04, 0, None, False), # 22: EH (19,54)
    ("BiomeEhBridge05",    2, 0x8523, 0x85A1, 0x871B, 0x05, 0, None, False), # 23: EH (24,66)
    ("BiomeEhBridge06",    2, 0x8523, 0x85A1, 0x871B, 0x06, 0, None, False), # 24: EH (9,6)
    ("BiomeEhRiverHeart",  2, 0x8523, 0x85A1, 0x871B, 0x07, 0, {"ENT_HEART_CONT": 2}, False), # 25: EH (63,26) Heart #2
    ("BiomeEhBridge17",    2, 0x8523, 0x85A1, 0x871B, 0x17, 0, None, False), # 26: EH (10,8)
    ("BiomeEhBridge18",    2, 0x8523, 0x85A1, 0x871B, 0x18, 0, None, False), # 27: EH (8,56)
    ("BiomeEhBridge19",    2, 0x8523, 0x85A1, 0x871B, 0x19, 0, None, False), # 28: EH (3,53)
    ("BiomeEhBridge1A",    2, 0x8523, 0x85A1, 0x871B, 0x1A, 0, None, False), # 29: EH (8,69)
    ("BiomeEhDesert500",   2, 0x8523, 0x85A1, 0x871B, 0x21, 0, {"ENT_PBAG": pbag_param(3, 5)}, False), # 30: EH (53,34) 500
    ("BiomeEhForest200",   2, 0x8523, 0x85A1, 0x871B, 0x26, 0, {"ENT_PBAG": pbag_param(2, 3)}, False), # 31: EH (10,28) 200
    ("BiomeEhDolmen500",   2, 0x8523, 0x85A1, 0x871B, 0x2C, 0, {"ENT_PBAG": pbag_param(3, 4)}, False), # 32: EH (54,61) 500
    ("BiomeEhFairy",       2, 0x8523, 0x85A1, 0x871B, 0x2D, 1, None, False), # 33: EH (13,38) Fairy
    ("BiomeEhDesertHeart", 2, 0x8523, 0x85A1, 0x871B, 0x2E, 1, {"ENT_HEART_CONT": 3}, False), # 34: EH (57,69) Heart #3
    ("BiomeEhSwampDoll",   2, 0x8523, 0x85A1, 0x871B, 0x33, 0, {"ENT_1UP_DOLL": 2}, False), # 35: EH (26,51) Doll #2
    ("BiomeEhRoadJar",     2, 0x8523, 0x85A1, 0x871B, 0x39, 3, None, False), # 36: EH (34,26) RedJar
    ("BiomeEhDesertDoll",  2, 0x8523, 0x85A1, 0x871B, 0x39, 2, {"ENT_1UP_DOLL": 3}, False), # 37: EH (48,14) Doll #3
    ("BiomeEhLavaAru",     2, 0x8523, 0x85A1, 0x871B, 0x3D, 0, None, False), # 38: EH (4,61) Lava?
    ("BiomeEhVoD500",      2, 0x8523, 0x85A1, 0x871B, 0x3E, 1, {"ENT_PBAG": pbag_param(3, 6)}, False), # 39: EH (4,61) VoD 500
    ("BiomeEhVoDJar",      2, 0x8523, 0x85A1, 0x871B, 0x3E, 2, None, False), # 40: EH (27,69) VoD RedJar
    # MI Outdoor Pitfalls (Forest 0x28 & Coastal 0x2F..0x33):
    ("BiomeMiPit28",       2, 0xA000, 0xA07E, 0xA1F8, 0x28, 0, None, False), # 41: MI (40,37)
    ("BiomeMiPit2F",       2, 0xA000, 0xA07E, 0xA1F8, 0x2F, 0, None, False), # 42: MI (48,28)
    ("BiomeMiPit30",       2, 0xA000, 0xA07E, 0xA1F8, 0x30, 0, None, False), # 43: MI (51,19)
    ("BiomeMiPit31",       2, 0xA000, 0xA07E, 0xA1F8, 0x31, 0, None, False), # 44: MI (46,20)
    ("BiomeMiPit32",       2, 0xA000, 0xA07E, 0xA1F8, 0x32, 0, None, False), # 45: MI (48,16)
    ("BiomeMiPit33",       2, 0xA000, 0xA07E, 0xA1F8, 0x33, 0, None, False), # 46: MI (50,12)
    # Random Battle Arenas (WH/DM = Bank 1, EH/MI = Bank 2; 48 cols each!):
    ("BiomeRndWhDesertW",  1, 0x8523, 0x85A1, 0x871B, 0x1D, 0, None, True),  # 47
    ("BiomeRndWhDesertH",  1, 0x8523, 0x85A1, 0x871B, 0x1E, 0, None, True),  # 48
    ("BiomeRndWhGrassW",   1, 0x8523, 0x85A1, 0x871B, 0x22, 0, None, True),  # 49
    ("BiomeRndWhGrassH",   1, 0x8523, 0x85A1, 0x871B, 0x23, 0, None, True),  # 50
    ("BiomeRndWhForestW",  1, 0x8523, 0x85A1, 0x871B, 0x27, 0, None, True),  # 51
    ("BiomeRndWhForestH",  1, 0x8523, 0x85A1, 0x871B, 0x28, 0, None, True),  # 52
    ("BiomeRndWhSwampW",   1, 0x8523, 0x85A1, 0x871B, 0x2F, 0, None, True),  # 53
    ("BiomeRndWhSwampH",   1, 0x8523, 0x85A1, 0x871B, 0x30, 0, None, True),  # 54
    ("BiomeRndWhGraveW",   1, 0x8523, 0x85A1, 0x871B, 0x34, 0, None, True),  # 55
    ("BiomeRndWhGraveH",   1, 0x8523, 0x85A1, 0x871B, 0x35, 0, None, True),  # 56
    ("BiomeRndWhRoad",     1, 0x8523, 0x85A1, 0x871B, 0x39, 1, None, False), # 57: WH/DM Road empty desert (16 cols, 0 enemies)
    ("BiomeRndEhDesertW",  2, 0x8523, 0x85A1, 0x871B, 0x1D, 0, None, True),  # 58
    ("BiomeRndEhDesertH",  2, 0x8523, 0x85A1, 0x871B, 0x1E, 0, None, True),  # 59
    ("BiomeRndEhGrassW",   2, 0x8523, 0x85A1, 0x871B, 0x22, 0, None, True),  # 60
    ("BiomeRndEhGrassH",   2, 0x8523, 0x85A1, 0x871B, 0x23, 0, None, True),  # 61
    ("BiomeRndEhForestW",  2, 0x8523, 0x85A1, 0x871B, 0x27, 0, None, True),  # 62
    ("BiomeRndEhForestH",  2, 0x8523, 0x85A1, 0x871B, 0x28, 0, None, True),  # 63
    ("BiomeRndEhSwampW",   2, 0x8523, 0x85A1, 0x871B, 0x2F, 0, None, True),  # 64
    ("BiomeRndEhSwampH",   2, 0x8523, 0x85A1, 0x871B, 0x30, 0, None, True),  # 65
    ("BiomeRndEhGraveW",   2, 0x8523, 0x85A1, 0x871B, 0x34, 0, None, True),  # 66
    ("BiomeRndEhGraveH",   2, 0x8523, 0x85A1, 0x871B, 0x35, 0, None, True),  # 67
    ("BiomeRndEhLava",     2, 0x8523, 0x85A1, 0x871B, 0x3B, 0, None, True),  # 68
    ("BiomeRndEhRoad",     2, 0x8523, 0x85A1, 0x871B, 0x39, 1, None, False), # 69: EH/MI Road empty desert (16 cols, 0 enemies)
]

biome_data = []
for idx, (bname, bk, pbase, ebase, cbase, nmap, ep, ov, is_rnd) in enumerate(biome_specs):
    res = convert_area(bk, pbase, ebase, cbase, nmap, NES_TO_BIOME_MT, BIOME_COLL, ep, ov)
    if bname == "BiomeWhSpec50":
        # 1:1 NES Bank 1 Area 0x2B (with 0x8C7C backdrop clouds/trunk/black sky, canopy, stalks, undergrowth)
        _, _, nes_bg, _ = decode_nes_area(1, res["aptr"], 0, full_backdrop=True)
        spec50_rows = [0, 1, 3, 4, 6, 9, 10, 11, 12]
        SPEC50_MT = {
            0x40: 44, # Forest Black Sky
            0x4B: 24, # Forest Central Tree Trunk
            0x81: 49, # Forest Fern Stalk
            0x84: 48, # Forest Undergrowth
            0x8C: 26, # Forest Canopy Full
            0x8D: 27, # Forest Canopy Bottom Edge
            0x90: 19, # Forest Leafy Ground
            0xC2: 45, # Forest Cloud L+M
            0xC3: 46, # Forest Cloud M+R
            0xC4: 47, # Forest Cloud R
        }
        res["col_grid"] = [[SPEC50_MT[nes_bg[sr][col]] for sr in spec50_rows] for col in range(64)]
        # Preserve persistent 50 EXP P-Bag + 3 Blue Aches perched on canopy edge (Y=48, param=1 -> OBP1)
        res["actors"] = [
            ("ENT_PBAG", 608, 112, pbag_param(0, 0)),
            ("ENT_ACHE", 448, 48, 1),
            ("ENT_ACHE", 480, 48, 1),
            ("ENT_ACHE", 544, 48, 1),
        ]
    elif bname in ("BiomeRndWhForestW", "BiomeRndWhForestH"):
        # The trees grow behind the canopy. Keep the encounter's light sky
        # and sample the backdrop with the same row map as the foreground.
        _, _, nes_bg, _ = decode_nes_area(bk, res["aptr"], 0, full_backdrop=True)
        for col, tiles in enumerate(res["col_grid"]):
            for row, src_row in enumerate(res["row_map"]):
                # Continue trunks through the omitted undergrowth row so
                # the ground stays light behind the actors' feet.
                if nes_bg[min(src_row, 9)][col] == 0x4B and src_row <= 10:
                    tiles[row] = NES_TO_BIOME_MT[0x4B]
    elif bname in ("BiomeRndWhGrassW", "BiomeRndWhGrassH", "BiomeRndEhGrassW", "BiomeRndEhGrassH"):
        # Preserve NES $83 grass tufts along the ground surface (row 9 -> GB row 5)
        _, _, nes_bg, _ = decode_nes_area(bk, res["aptr"], 0, full_backdrop=True)
        for col in range(len(res["col_grid"])):
            if res["col_grid"][col][5] == 17 and nes_bg[9][col] == 0x83:
                res["col_grid"][col][5] = 50
    res["name"] = bname
    res["is_rnd"] = is_rnd
    # Two-screen bridge links (WH 04 <-> 05; others exit directly to Overworld)
    connL, connR = 0xFE, 0xFE
    if bname == "BiomeWhBridge04": connR = 3
    elif bname == "BiomeWhBridge05": connL = 2; connR = 0xFD
    res["connL"] = connL
    res["connR"] = connR
    biome_data.append(res)

b_lines = [
    '; Auto-generated by tools/gen_unique_areas.py from roms/z2.nes',
    '',
    f'; BIOME_MT_COUNT = {len(BIOME_MT_TABLE)}',
    '',
    'SECTION "BiomeDataBank", ROMX, BANK[BANK_BATTLE]',
    '',
    'BiomeMetatileTiles::',
]
for mid, nmt, qt, coll, desc in BIOME_MT_TABLE:
    b_lines.append(f"\tdb ${qt[0]:02X}, ${qt[1]:02X}, ${qt[2]:02X}, ${qt[3]:02X} ; {mid}: {desc}")
b_lines += ['', 'BiomeCollisionTable::']
for mid, nmt, qt, coll, desc in BIOME_MT_TABLE:
    b_lines.append(f"\tdb {coll:13s} ; {mid}: {desc}")

# Deduplicate RLE layouts (keep all RLE in BANK_UNIQUE if > 8KB in BANK_BATTLE, or put rooms in BANK_UNIQUE!)
b_rle_cache: dict[bytes, str] = {}
b_lines += ['', 'BiomeRoomMetaTable:: ; 7 bytes/entry: db rleBank, dw rlePtr, db width, db connL, db connR, db isRnd']
for idx, bd in enumerate(biome_data):
    flat = bytes(b for col in bd["col_grid"] for b in col)
    if flat not in b_rle_cache:
        b_rle_cache[flat] = f"BiomeRle_{bd['name']}"
    lbl = b_rle_cache[flat]
    b_lines.append(f"\tdb BANK_UNIQUE")
    b_lines.append(f"\tdw {lbl}")
    b_lines.append(f"\tdb {bd['w']}, ${bd['connL']:02X}, ${bd['connR']:02X}, {1 if bd['is_rnd'] else 0} ; {idx}: {bd['name']}")

b_lines += ['', 'BiomeActorPtrs::']
for idx, bd in enumerate(biome_data):
    b_lines.append(f"\tdw BiomeActors_{bd['name']} ; {idx}")

b_lines.append('')
for bd in biome_data:
    b_lines.append(f"BiomeActors_{bd['name']}::")
    b_lines.append(f"\tdb {len(bd['actors'])}")
    for en, xpx, ypx, prm in bd["actors"]:
        b_lines.append(f"\tdb {en}, LOW({xpx}), HIGH({xpx}), {ypx}, ${prm:02X}")

b_lines += ['', 'SECTION "UniqueBiomeRleBank", ROMX, BANK[BANK_UNIQUE]', '']
emitted_b_rle = set()
for bd in biome_data:
    flat = bytes(b for col in bd["col_grid"] for b in col)
    lbl = b_rle_cache[flat]
    if lbl not in emitted_b_rle:
        emitted_b_rle.add(lbl)
        toks = encode_packbits(list(flat))
        b_lines.append(f"{lbl}::")
        b_lines.extend(emit_rle_bytes(toks))

b_lines.append('')
(ROOT / "src" / "include" / "unique_biome.inc").write_text("\n".join(b_lines), encoding="utf-8")
print(f"Wrote src/unique_biome.inc: {len(biome_data)} areas, {len(emitted_b_rle)} unique RLE layouts")

# ---------------------------------------------------------------------------
# 6. Build Bagu Exterior/Interior + King's Tomb (BANK_TOWNS #14)
# ---------------------------------------------------------------------------
def decode_town_16(bank3_map: int, c_start: int, row_map: list[int]) -> list[list[int]]:
    aptr = rdw(3, 0x8523 + bank3_map * 2)
    w, b2, grid, _ = decode_nes_area(3, aptr, 1)
    cols = []
    for c in range(c_start, c_start + 16):
        cols.append([NES_TOWN_MT[grid[sr][c]] for sr in row_map])
    return cols

town_row_map = [0, 4, 5, 6, 7, 8, 9, 10, 11]
bagu_ext_cols = decode_town_16(0x18, 0, town_row_map)
bagu_int_cols = decode_town_16(0x1F, 16, town_row_map)
# Bagu Interior walls: ensure left border col 0 is Solid House Wall L (74) like RauruOldWomanHouseRoom
for r in range(2, 8):
    bagu_int_cols[0][r] = 74
# King's Tomb
tomb_cols = decode_town_16(0x3C, 0, town_row_map)

t_lines = [
    '; Auto-generated by tools/gen_unique_areas.py from roms/z2.nes (Bank 3)',
    '',
    'SECTION "TownUniqueDataBank", ROMX, BANK[BANK_TOWNS]',
    '',
    'BaguExteriorRoom::',
]
for ci, col in enumerate(bagu_ext_cols):
    t_lines.append(f"\tdb {', '.join(str(x) for x in col)} ; col {ci:2d}")
t_lines += ['', 'BaguInteriorRoom::']
for ci, col in enumerate(bagu_int_cols):
    t_lines.append(f"\tdb {', '.join(str(x) for x in col)} ; col {ci:2d}")
t_lines += ['', 'KingsTombRoom::']
for ci, col in enumerate(tomb_cols):
    t_lines.append(f"\tdb {', '.join(str(x) for x in col)} ; col {ci:2d}")

t_lines.append('')
(ROOT / "src" / "include" / "unique_towns.inc").write_text("\n".join(t_lines), encoding="utf-8")
print("Wrote src/unique_towns.inc: BaguExteriorRoom, BaguInteriorRoom, KingsTombRoom")

# ---------------------------------------------------------------------------
# 7. Build OwKeyAreaTable (BANK_UNIQUE)
# ---------------------------------------------------------------------------
# Entry format (12 bytes):
#   db world (0=WH,1=DM,2=EH,3=MI), x, y, kind (1=CAVE, 2=BIOME, 3=BAGU, 4=TOMB)
#   db roomId, exitDir (4=Left, 1=Right, 5=Center/Page1, 6=CustomSpawnX)
#   dw customSpawnX (ignored unless exitDir==6)
#   db dstWorld, dstX, dstY, caveKind (0=passage/none, 2=treasure/one-way; bit 7=entryRight)
KEY_ENTRIES = [
    # (world, x, y, kind, room_id, exit_dir, spawn_x, dst_w, dst_x, dst_y, ckind)
    # --- WEST HYRULE (World 0) ---
    (0, 21, 46, 3, 0, 4, 0, 0, 21, 46, 0), # Bagu's Hut!
    (0, 50, 58, 4, 0, 4, 0, 0, 50, 58, 0), # King's Tomb!
    # WH Caves (matching CaveWh* indices 0..13)
    (0, 48, 11, 1,  0, 4,   0, 0, 55, 16, 0x00), # Parapa N -> S
    (0, 55, 16, 1,  0, 1,   0, 0, 48, 11, 0x80), # Parapa S -> N
    (0,  1, 28, 1,  1, 4,   0, 0,  3, 32, 0x00), # West Coast N -> S
    (0,  3, 32, 1,  3, 1,   0, 0,  1, 28, 0x80), # West Coast S -> N
    (0, 38, 32, 1,  4, 4,   0, 0, 38, 32, 0x02), # Midoro E (200 P-Bag, NO fake Bagu)
    (0,  9, 39, 1,  6, 4,   0, 0,  9, 39, 0x02), # Midoro Boulder Cave (Medicine)
    (0, 54, 32, 1,  8, 4,   0, 0, 54, 32, 0x02), # East Mtn Boulder Cave (Heart #0)
    (0, 50, 66, 1, 10, 4,   0, 0, 59, 72, 0x00), # King's Tomb Tunnel W -> E
    (0, 59, 72, 1, 11, 1,   0, 0, 50, 66, 0x80), # King's Tomb Tunnel E -> W
    (0, 29,  2, 1, 12, 1,   0, 0, 29,  2, 0x02), # Parapa Trophy Cave (enter Right)
    (0, 16, 30, 1, 13, 4,   0, 0, 16, 30, 0x02), # S of North Castle Magic #0
    # WH Unique Outdoor / Bridges / Clearings (Biome indices 0..17)
    (0, 16, 52, 2,  0, 6, 512, 0, 16, 52, 0x02), # WH Bridge 01
    (0, 26, 57, 2,  1, 6, 512, 0, 26, 57, 0x02), # WH Bridge 02
    (0, 26, 67, 2,  2, 4,   0, 0, 34, 67, 0x00), # WH Bridge 04 -> 05 W->E
    (0, 34, 67, 2,  3, 1,   0, 0, 26, 67, 0x80), # WH Bridge 05 <- 04 E->W
    (0, 61, 27, 2,  4, 6, 280, 0, 61, 27, 0x02), # WH Bubble Path
    (0,  7, 34, 2,  5, 4,   0, 0,  7, 34, 0x02), # WH Fairy 1
    (0, 33, 57, 2,  5, 4,   0, 0, 33, 57, 0x02), # WH Fairy 2
    (0, 20, 46, 2,  6, 6, 512, 0, 20, 46, 0x02), # Lost Woods
    (0, 21, 47, 2,  6, 6, 512, 0, 21, 47, 0x02), # Lost Woods
    (0, 17, 47, 2,  7, 6, 512, 0, 17, 47, 0x02), # Lost Woods
    (0, 19, 48, 2,  8, 6, 512, 0, 19, 48, 0x02), # Lost Woods
    (0, 23, 47, 2,  8, 6, 512, 0, 23, 47, 0x02), # Lost Woods
    (0, 62, 34, 2,  9, 6, 280, 0, 62, 34, 0x02), # WH Grass Dolmens Heart #1
    (0, 37, 12, 2, 11, 6, 512, 0, 37, 12, 0x02), # WH Spec 50
    (0, 20, 56, 2, 12, 6, 512, 0, 20, 56, 0x02), # WH Spec 100
    (0,  8, 41, 2, 13, 4,   0, 0,  8, 41, 0x02), # WH Swamp Doll #0
    (0, 17, 37, 2, 14, 4,   0, 0, 17, 37, 0x02), # WH Swamp RedJar
    (0, 48, 62, 2, 15, 6, 280, 0, 48, 62, 0x02), # WH Graveyard Cross Pyramid
    (0, 37, 38, 2, 16, 4,   0, 0, 37, 38, 0x02), # WH Road RedJar
    (0, 38, 72, 2, 17, 4,   0, 0, 38, 72, 0x02), # WH Desert Doll #1

    # --- DEATH MOUNTAIN (World 1) --- (paired 2-way passages, Hammer Cave, Spectacle Rock)
    (1,  4, 11, 1, 14, 1,   0, 1,  0, 12, 0x80), # DM 01 E -> W (0,12)
    (1,  9, 10, 1, 15, 4,   0, 1, 11, 12, 0x00), # DM 02 N -> S
    (1, 11, 12, 1, 15, 1,   0, 1,  9, 10, 0x80), # DM 02 S -> N
    (1, 16, 13, 1, 16, 4,   0, 1, 14,  9, 0x00), # DM 03 W -> E
    (1, 14,  9, 1, 16, 1,   0, 1, 16, 13, 0x80), # DM 03 E -> W
    (1,  3, 15, 1, 17, 4,   0, 1,  7, 15, 0x00), # DM 04 W -> E
    (1,  7, 15, 1, 17, 1,   0, 1,  3, 15, 0x80), # DM 04 E -> W
    (1,  3, 18, 1, 18, 4,   0, 1,  5, 17, 0x00), # DM 05 W -> E (Lava bridge)
    (1,  5, 17, 1, 18, 1,   0, 1,  3, 18, 0x80), # DM 05 E -> W
    (1, 14, 17, 1, 19, 4,   0, 1, 16, 18, 0x00), # DM 06 W -> E
    (1, 16, 18, 1, 19, 1,   0, 1, 14, 17, 0x80), # DM 06 E -> W
    (1,  4, 21, 1, 20, 4,   0, 1,  5, 24, 0x00), # DM 07 N -> S
    (1,  5, 24, 1, 20, 1,   0, 1,  4, 21, 0x80), # DM 07 S -> N
    (1, 20, 18, 1, 21, 4,   0, 1, 20, 20, 0x00), # DM 08 N -> S (Lava bridge)
    (1, 20, 20, 1, 21, 1,   0, 1, 20, 18, 0x80), # DM 08 S -> N
    (1, 22, 22, 1, 22, 4,   0, 1, 20, 24, 0x00), # DM 09 N -> S
    (1, 20, 24, 1, 22, 1,   0, 1, 22, 22, 0x80), # DM 09 S -> N
    (1,  3, 29, 1, 23, 4,   0, 1,  7, 27, 0x00), # DM 0A W -> E
    (1,  7, 27, 1, 23, 1,   0, 1,  3, 29, 0x80), # DM 0A E -> W
    (1, 15, 28, 1, 24, 4,   0, 1, 18, 27, 0x00), # DM 0B W -> E
    (1, 18, 27, 1, 24, 1,   0, 1, 15, 28, 0x80), # DM 0B E -> W
    (1, 13, 30, 1, 25, 4,   0, 1, 17, 30, 0x00), # DM 0C W -> E
    (1, 17, 30, 1, 25, 1,   0, 1, 13, 30, 0x80), # DM 0C E -> W
    (1, 16, 35, 1, 26, 4,   0, 1, 18, 33, 0x00), # DM 0D W -> E
    (1, 18, 33, 1, 26, 1,   0, 1, 16, 35, 0x80), # DM 0D E -> W
    (1, 22, 33, 1, 27, 4,   0, 1, 24, 30, 0x00), # DM 0E W -> E
    (1, 24, 30, 1, 27, 1,   0, 1, 22, 33, 0x80), # DM 0E E -> W
    (1, 10, 34, 1, 28, 4,   0, 1, 10, 34, 0x02), # DM 0F Hammer Cave Network!
    (1, 11, 24, 1, 35, 4,   0, 1, 14, 24, 0x00), # DM 16 W -> E
    (1, 14, 24, 1, 35, 1,   0, 1, 11, 24, 0x80), # DM 16 E -> W
    (1,  9, 17, 1, 36, 4,   0, 1, 11, 18, 0x00), # DM 17 W -> E (w/ elev)
    (1, 11, 18, 1, 36, 1,   0, 1,  9, 17, 0x80), # DM 17 E -> W
    (1,  8, 22, 1, 37, 4,   0, 1, 10, 21, 0x00), # DM 18 W -> E
    (1, 10, 21, 1, 37, 1,   0, 1,  8, 22, 0x80), # DM 18 E -> W
    (1, 18, 10, 1, 38, 4,   0, 1, 18, 14, 0x00), # DM 19 N -> S
    (1, 18, 14, 1, 38, 1,   0, 1, 18, 10, 0x80), # DM 19 S -> N
    (1,  8, 34, 1, 39, 6, 280, 1,  8, 34, 0x02), # DM 1A Spectacle Rock Magic #1!
    # Also map DM (7,7) <-> WH (10,65) and DM (23,7) <-> WH (21,66) & DM (0,12)<->(4,11)
    (0, 10, 65, 1, 14, 4,   0, 1,  7,  7, 0x00), # WH W -> DM W
    (1,  7,  7, 1, 14, 1,   0, 0, 10, 65, 0x80), # DM W -> WH W
    (0, 21, 66, 1, 14, 4,   0, 1, 23,  7, 0x00), # WH E -> DM E
    (1, 23,  7, 1, 14, 1,   0, 0, 21, 66, 0x80), # DM E -> WH E
    (1,  0, 12, 1, 14, 4,   0, 1,  4, 11, 0x00), # DM (0,12) -> (4,11)

    # --- EAST HYRULE (World 2) ---
    # EH Caves (indices 40..49)
    (2, 24, 22, 1, 40, 4,   0, 2, 27, 18, 0x00), # EH North passage W -> E
    (2, 27, 18, 1, 40, 1,   0, 2, 24, 22, 0x80), # EH North passage E -> W
    (2, 25, 41, 1, 41, 4,   0, 2, 25, 41, 0x02), # EH Valley Cave -> 500 P-Bag
    (2, 31, 48, 1, 43, 4,   0, 2, 31, 48, 0x02), # EH Swamp Cave -> 500 P-Bag
    (2, 49, 48, 1, 45, 4,   0, 2, 57, 48, 0x00), # EH Kasuto passage W -> E
    (2, 57, 48, 1, 46, 1,   0, 2, 49, 48, 0x80), # EH Kasuto passage E -> W
    (2,  2, 45, 1, 47, 4,   0, 2,  4, 45, 0x00), # Three-Eye Rock W -> E
    (2,  4, 45, 1, 47, 1,   0, 2,  2, 45, 0x80), # Three-Eye Rock E -> W
    (2,  6, 47, 1, 48, 4,   0, 2, 10, 47, 0x00), # EH Desert passage W -> E
    (2, 10, 47, 1, 49, 1,   0, 2,  6, 47, 0x80), # EH Desert passage E -> W
    # EH Bridges & Unique Spots (Biome indices 18..40)
    (2, 35, 63, 2, 18, 6, 512, 2, 35, 63, 0x02), # EH Bridge 00
    (2, 37, 70, 2, 19, 6, 512, 2, 37, 70, 0x02), # EH Bridge 01
    (2, 21, 46, 2, 20, 6, 512, 2, 21, 46, 0x02), # EH Bridge 02
    (2, 17, 51, 2, 21, 6, 512, 2, 17, 51, 0x02), # EH Bridge 03
    (2, 19, 54, 2, 22, 6, 512, 2, 19, 54, 0x02), # EH Bridge 04
    (2, 24, 66, 2, 23, 6, 512, 2, 24, 66, 0x02), # EH Bridge 05
    (2,  9,  6, 2, 24, 6, 512, 2,  9,  6, 0x02), # EH Bridge 06
    (2, 63, 26, 2, 25, 4,   0, 2, 63, 26, 0x02), # EH River Heart #2
    (2, 10,  8, 2, 26, 6, 512, 2, 10,  8, 0x02), # EH Bridge 17
    (2,  8, 56, 2, 27, 6, 512, 2,  8, 56, 0x02), # EH Bridge 18
    (2,  3, 53, 2, 28, 6, 512, 2,  3, 53, 0x02), # EH Bridge 19
    (2,  8, 69, 2, 29, 6, 512, 2,  8, 69, 0x02), # EH Bridge 1A
    (2, 53, 34, 2, 30, 6, 280, 2, 53, 34, 0x02), # EH Desert 500 P-Bag
    (2, 10, 28, 2, 31, 6, 280, 2, 10, 28, 0x02), # EH Forest 200 P-Bag
    (2, 54, 61, 2, 32, 6, 280, 2, 54, 61, 0x02), # EH Forest Dolmen 500 P-Bag
    (2, 13, 38, 2, 33, 4,   0, 2, 13, 38, 0x02), # EH Fairy
    (2, 57, 69, 2, 34, 4,   0, 2, 57, 69, 0x02), # EH SE Desert Heart #3
    (2, 26, 51, 2, 35, 6, 280, 2, 26, 51, 0x02), # EH Swamp Doll #2
    (2, 34, 26, 2, 36, 4,   0, 2, 34, 26, 0x02), # EH Road RedJar
    (2, 48, 14, 2, 37, 4,   0, 2, 48, 14, 0x02), # EH Desert Doll #3
    (2,  4, 61, 2, 39, 4,   0, 2,  4, 61, 0x02), # EH Valley of Death 500 P-Bag
    (2, 27, 69, 2, 40, 4,   0, 2, 27, 69, 0x02), # EH Valley of Death RedJar

    # --- MAZE ISLAND (World 3) ---
    # Cave pitfalls (50..53) + Outdoor pitfalls (Biome 41..46)
    (3, 45, 32, 1, 50, 6, 280, 3, 45, 32, 0x02), # MI Pit 22
    (3, 48, 38, 1, 51, 6, 280, 3, 48, 38, 0x02), # MI Pit 23
    (3, 41, 28, 1, 52, 6, 280, 3, 41, 28, 0x02), # MI Pit 24 Magic #2
    (3, 57, 30, 1, 53, 6, 280, 3, 57, 30, 0x02), # MI Pit 25 Kidnapped Child!
    (3, 40, 37, 2, 41, 4,   0, 3, 40, 37, 0x02), # MI Pit 28 (Forest)
    (3, 48, 28, 2, 42, 6, 280, 3, 48, 28, 0x02), # MI Pit 2F
    (3, 51, 19, 2, 43, 6, 280, 3, 51, 19, 0x02), # MI Pit 30
    (3, 46, 20, 2, 44, 6, 280, 3, 46, 20, 0x02), # MI Pit 31
    (3, 48, 16, 2, 45, 6, 280, 3, 48, 16, 0x02), # MI Pit 32
    (3, 50, 12, 2, 46, 6, 280, 3, 50, 12, 0x02), # MI Pit 33
]

k_lines = [
    '; Auto-generated by tools/gen_unique_areas.py',
    '',
    '; KEY_AREA_* defined in constants.inc',
    '',
    'SECTION "OwKeyAreaData", ROMX, BANK[BANK_UNIQUE]',
    '',
    '; 12 bytes/entry: world, x, y, kind, roomId, exitDir, dw spawnX, dstW, dstX, dstY, ckind',
    'OwKeyAreaTable::',
]
for ent in KEY_ENTRIES:
    w, x, y, kind, rid, edir, sx, dw, dx, dy, ckind = ent
    k_lines.append(f"\tdb {w}, {x:2d}, {y:2d}, {kind}, {rid:2d}, {edir}, LOW({sx}), HIGH({sx}), {dw}, {dx:2d}, {dy:2d}, ${ckind:02X}")
k_lines += ["\tdb $FF", ""]
(ROOT / "src" / "include" / "unique_key_areas.inc").write_text("\n".join(k_lines), encoding="utf-8")
print(f"Wrote src/unique_key_areas.inc: {len(KEY_ENTRIES)} entries")
