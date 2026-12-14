#!/usr/bin/env python3
"""Generates 1:1 NES-accurate Zelda II Town data (Bank 3) for 026-z2-gb:
  - src/include/towns_strings.inc  (BANK_WORLD: all 98 WH/EH NES strings + NesMsgPtrs + TownSignMsgs)
  - src/include/towns_data.inc     (BANK_TOWNS: RLE rooms, TownDescTable, doors, edges, actors)
  - src/include/town_npcs.inc      (BANK_CODE_AI: TownNpcSpecTable)
"""
from __future__ import annotations
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
ROM_PATH = ROOT / "roms" / "z2.nes"
ROM = ROM_PATH.read_bytes()[16:]
B3 = ROM[3 * 0x4000 : 4 * 0x4000]

def prg_off(bk: int, addr: int) -> int:
    return bk * 0x4000 + (addr & 0x3FFF)

def rdb(bk: int, addr: int) -> int:
    return ROM[prg_off(bk, addr)]

def rdw(bk: int, addr: int) -> int:
    o = prg_off(bk, addr)
    return ROM[o] | (ROM[o + 1] << 8)

def b3b(addr: int) -> int:
    return B3[addr - 0x8000]

def b3w(addr: int) -> int:
    return B3[addr - 0x8000] | (B3[addr - 0x8000 + 1] << 8)

CHAR_MAP = {
    **{0xD0 + i: str(i) for i in range(10)},
    **{0xDA + i: chr(ord("A") + i) for i in range(26)},
    0xCE: "/", 0xCF: ".", 0xF4: " ", 0xF5: " ", 0xF6: "-",
    0xF7: ".", 0xF8: "!", 0xF9: "?", 0xFA: ".", 0xFB: ",",
    0xFC: "-", 0xC5: " ", 0xC6: ".", 0x34: "?", 0x36: "!",
}

def read_nes_str(idx: int, is_eh: bool) -> str:
    base_tbl = 0xB026 if is_eh else 0xAFBE
    ptr = b3w(base_tbl + idx * 2)
    off = ptr - 0x8000
    out: list[str] = []
    while True:
        b = B3[off]
        off += 1
        if b == 0xFF:
            break
        elif b in (0xFD, 0xFE):
            out.append("\n")
        else:
            out.append(CHAR_MAP.get(b, f"[{b:02X}]"))
    s = "".join(out)
    if "[32]" in s:
        s = "..."
    return s

def emit_dialog(label: str, text: str) -> str:
    allowed = set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 :-/.!?,>@'\n")
    assert all(c in allowed for c in text), f"Bad char in {label}: {text!r}"
    dlg_lines = text.split("\n")
    assert len(dlg_lines) <= 5, f"Too many lines in {label}: {dlg_lines!r}"
    for ln in dlg_lines:
        assert len(ln) <= 16, f"Line too long in {label}: {ln!r}"
    parts: list[str] = []
    for i, ln in enumerate(dlg_lines):
        if ln:
            parts.append(f'"{ln}"')
        if i < len(dlg_lines) - 1:
            parts.append("$0A")
    parts.append("0")
    return f"{label + '::':22s} db {', '.join(parts)}"

def encode_packbits(flat: list[int]) -> list[int]:
    out: list[int] = []
    n = len(flat)
    i = 0
    while i < n:
        run_val = flat[i]
        r = i + 1
        while r < n and flat[r] == run_val and (r - i) < 127:
            r += 1
        if r - i >= 3:
            out.append(0x80 | (r - i))
            out.append(run_val)
            i = r
        else:
            lit_start = i
            while i < n:
                if i + 2 < n and flat[i] == flat[i + 1] == flat[i + 2]:
                    break
                i += 1
                if i - lit_start >= 127:
                    break
            cnt = i - lit_start
            out.append(cnt)
            out.extend(flat[lit_start:i])
    out.append(0)
    return out

def emit_rle_bytes(toks: list[int]) -> list[str]:
    lines: list[str] = []
    for i in range(0, len(toks), 16):
        chunk = ", ".join(f"${b:02X}" for b in toks[i : i + 16])
        lines.append(f"\tdb {chunk}")
    return lines

NES_TOWN_MT = {
    0x00: 0, 0x44: 0, 0xD3: 0,
    0x45: 28,
    0x53: 29, 0x54: 29,
    0x80: 30, 0x81: 31,
    0x84: 32, 0x85: 33,
    0x86: 34,
    0x87: 35, 0x88: 36,
    0x89: 37, 0x8A: 38, 0x8B: 39,
    0x8C: 40,
    0x91: 41, 0xD6: 41,
    0xCD: 42, 0xCE: 43,
    0xCF: 44, 0xD0: 45,
    0xD1: 46, 0xD2: 47,
    0xE3: 48, 0xE4: 49,
    0xC0: 50, 0xE7: 50,
    0xC1: 51, 0xE8: 51,
    0xC2: 52, 0xC3: 53,
    0xC7: 54, 0xE5: 54,
    0xC8: 55, 0xE6: 55,
    0xC9: 56, 0xCA: 57,
    0xCB: 58, 0xCC: 59,
    0xE9: 60, 0xEA: 61,
    0x55: 62,
    0x46: 63, 0x47: 64, 0x48: 65,
    0x4A: 66, 0x4B: 67, 0x4C: 68, 0x4D: 69,
    0x8D: 70, 0x8E: 71, 0x8F: 72, 0x90: 73,
    0x82: 92, 0x83: 93,
    0x4E: 94, 0x4F: 95,
    0x40: 96, 0x51: 96,
    0x56: 97, 0x92: 97,
    0xDC: 98,
    0x52: 33, 0x57: 32, 0x58: 32, 0xDD: 32,
    0x59: 0, 0x5A: 0,
    0xD9: 96, 0xD7: 98, 0xD8: 98, 0xDA: 98, 0xDB: 98,
}

# Bagu & King's Tomb metatile overrides (subset of TownBgTiles 112..122)
NES_BAGU_TOMB_MT = {
    **NES_TOWN_MT,
    0x44: 41,
    0x82: 112, 0x83: 113, 0x84: 114, 0x85: 115, 0x8C: 116,
    0x93: 118, 0x94: 117, 0x95: 119, 0x96: 120, 0x97: 121, 0x98: 122,
}

import nes_z2

def load_nes_decoder():
    def dec_by_area(bk: int, area_id: int, wtype: int):
        _, _, grid, _ = nes_z2.decode_nes_area(bk, nes_z2.rdw(bk, 0x8523 + area_id * 2), wtype)
        return grid
    return dec_by_area

DEC_GRID = load_nes_decoder()

STREET_ROWS = [0, 3, 5, 6, 7, 8, 9, 10, 11]
HOUSE_ROWS  = [0, 2, 4, 5, 7, 8, 9, 10, 11]
TOMB_ROWS   = [0, 4, 5, 6, 7, 8, 9, 10, 11]

def decode_street_cols(area_id: int) -> list[list[int]]:
    g = DEC_GRID(3, area_id, 1)
    if area_id == 0x01:
        for hc in range(16, 23):
            g[3][hc] = 0x84
    return [[NES_TOWN_MT[g[sr][c]] for sr in STREET_ROWS] for c in range(64)]

def decode_house16_cols(page: int) -> list[list[int]]:
    g = DEC_GRID(3, 0x1C, 1)
    cols = [[NES_TOWN_MT[g[sr][page * 16 + c]] for sr in HOUSE_ROWS] for c in range(16)]
    wall_col = 15 if page in (0, 2) else 0
    wall_mt  = 75 if page in (0, 2) else 74
    for r in range(2, 8):
        cols[wall_col][r] = wall_mt
    return cols

def decode_house32_cols(is_fireplace: bool) -> list[list[int]]:
    g = DEC_GRID(3, 0x30, 1)
    c0 = 32 if is_fireplace else 0
    return [[NES_TOWN_MT[g[sr][c0 + c]] for sr in HOUSE_ROWS] for c in range(32)]

def decode_bagu_tomb_16(area_id: int, c0: int) -> list[list[int]]:
    g = DEC_GRID(3, area_id, 1)
    return [[NES_BAGU_TOMB_MT[g[sr][c0 + c]] for sr in TOMB_ROWS] for c in range(16)]

def decode_basement_cols() -> list[list[int]]:
    cols: list[list[int]] = []
    for c in range(32):
        col = [0] * 9
        col[0] = 62
        col[8] = 62
        if c < 2:
            for r in range(4, 9): col[r] = 62
        elif c < 4:
            col[1] = 62
            for r in range(5, 9): col[r] = 62
        elif c < 6:
            col[1] = 62; col[2] = 62
            for r in range(6, 9): col[r] = 62
        elif c < 8:
            col[1] = 62; col[2] = 62; col[3] = 62
            for r in range(7, 9): col[r] = 62
        elif c < 27:
            col[1] = 62; col[2] = 62; col[3] = 62
        else:
            col = [62] * 9
        cols.append(col)
    return cols

def decode_nes_objs(area_id: int) -> list[tuple[int, int, int, int]]:
    ep = b3w(0x85A1 + area_id * 2)
    off = 0x08A0 + (ep - 0x7000)
    ln = B3[off]
    data = B3[off + 1 : off + ln]
    out = []
    for k in range(0, len(data), 2):
        b0, b1 = data[k], data[k + 1]
        y = (b0 >> 4) & 0x0F
        page = (b1 >> 6) & 3
        x = page * 16 + (b0 & 0x0F)
        tid = b1 & 0x3F
        out.append((tid, page, x, y))
    return out

def nes_npc_msg_ids(tid: int, town: int) -> tuple[int, int]:
    is_eh = town >= 4
    base_off = 52 if is_eh else 0
    slot = tid - 0x0A
    y = slot * 4 + (town & 3)
    norm_tbl = 0xA2DC if is_eh else 0xA238
    alt_tbl  = 0xA340 if is_eh else 0xA29C
    n_id = b3b(norm_tbl + y)
    # Only NPCs whose NES handler INC $05 actually switch to alt string:
    #   $0A/$0B (4x talk), $0D (Saria Guard / Sword Master), $0E in Ruto only (Error tunnel),
    #   $0F (Wise Man), $14/$15/$16 (Quest Door Openers), $17/$18 (Healers)
    has_alt = (
        tid in (0x0A, 0x0B, 0x0D, 0x0F, 0x14, 0x15, 0x16, 0x17, 0x18)
        or (tid == 0x0E and town == 1)
    )
    a_id = b3b(alt_tbl + y) if has_alt else n_id
    return (base_off + n_id, (base_off + a_id) if a_id != n_id else 0xFF)

def classify_style(tid: int, town: int, area_id: int) -> int:
    if tid in (0x0A, 0x21, 0x22):
        return 0xFF
    if tid == 0x0B:
        return 5
    if tid == 0x17:
        return 2
    if tid == 0x18:
        return 3
    if area_id == 0x3C: # King's Tomb old woman
        return 3
    if tid == 0x11:
        return 1
    if tid == 0x14:
        return 1
    if tid in (0x12, 0x15, 0x16, 0x1F):
        return 1 if (tid != 0x1F or town in (1, 3, 6)) else 0
    if tid in (0x10, 0x20):
        if town == 0 and tid == 0x10: return 1
        if town == 0 and tid == 0x20: return 3
        if town == 1 and tid == 0x1F: return 1
        if town == 5 and tid == 0x10: return 1
        return 0
    if tid == 0x0C:
        return 1
    if tid in (0x0D, 0x0E, 0x1D, 0x1E):
        return 0 if tid != 0x1E else 4
    return 0

def classify_behavior_and_col(tid: int, town: int, area_id: int, x_local: int) -> tuple[int, int]:
    patrol = 0x80 if (area_id <= 0x17 and tid in (0x10, 0x11, 0x12, 0x1D, 0x1E, 0x1F, 0x20)) else 0
    if tid == 0x17: return (1, x_local)
    if tid == 0x18: return (2, x_local)
    if tid in (0x0A, 0x0B): return (3, 0)
    if (town == 0 and tid == 0x14) or (town == 1 and tid == 0x16) or \
       (town == 2 and tid == 0x14) or (town == 3 and tid == 0x15) or \
       (town == 4 and tid == 0x16) or (town == 5 and tid == 0x15) or \
       (town == 6 and tid == 0x15):
        return (4, x_local)
    if town == 2 and tid == 0x0D:
        return (5, 0)
    if area_id == 0x1F and tid == 0x10:
        return (6, 0)
    if town == 3 and area_id == 0x1F and tid == 0x0E:
        return (7, 0)
    if town == 1 and area_id == 0x1D and tid == 0x0E:
        return (8, 0)
    if town == 2 and area_id == 0x1E and tid == 0x21:
        return (9, 0)
    if town == 4 and area_id == 0x0D and tid == 0x21:
        return (10, 0)
    return (0 | patrol, 0)

def build_all_towns():
    layouts: dict[str, tuple[int, list[int]]] = {}
    def reg_layout(key: str, cols: list[list[int]]) -> str:
        flat = [b for col in cols for b in col]
        if key not in layouts:
            layouts[key] = (len(cols), flat)
        return key

    for a in range(0x01, 0x18):
        if a == 0x03: continue
        reg_layout(f"Street_{a:02X}", decode_street_cols(a))
    for p in range(4):
        reg_layout(f"House16_p{p}", decode_house16_cols(p))
    reg_layout("House32_Wise", decode_house32_cols(False))
    reg_layout("House32_Fire", decode_house32_cols(True))
    reg_layout("Basement32", decode_basement_cols())
    reg_layout("BaguExt", decode_bagu_tomb_16(0x18, 0))
    reg_layout("BaguInt", decode_bagu_tomb_16(0x1F, 16))
    # Ensure Bagu interior left wall solid (74)
    for r in range(2, 8):
        layouts["BaguInt"][1][0 * 9 + r] = 74
    reg_layout("KingsTomb", decode_bagu_tomb_16(0x3C, 0))

    rle_by_flat: dict[bytes, str] = {}
    layout_to_rle: dict[str, str] = {}
    for key, (w, flat) in layouts.items():
        fb = bytes(flat)
        if fb not in rle_by_flat:
            rle_by_flat[fb] = f"TownRle_{key}"
        layout_to_rle[key] = rle_by_flat[fb]

    npc_specs: list[tuple[int, int, int, int, int]] = []
    def add_npc(msg_n: int, msg_a: int, beh: int, style: int, dcol: int) -> int:
        tpl = (msg_n, msg_a, beh, style, dcol)
        if tpl in npc_specs:
            return npc_specs.index(tpl)
        idx = len(npc_specs)
        npc_specs.append(tpl)
        return idx

    quest_npc_ids = [0xFF] * 7
    def area_actors(area_id: int, town: int, target_page: int | None = None, house_type: str = "") -> list[tuple[str, int, int, int]]:
        objs = decode_nes_objs(area_id)
        acts: list[tuple[str, int, int, int]] = []
        for tid, page, x_tile, y_tile in objs:
            if tid == 0x23:
                continue
            if target_page is not None and page != target_page:
                continue
            x_local = x_tile - (target_page * 16 if target_page is not None else 0)
            if tid == 0x06:
                y_px = max(48, min(112, y_tile * 16))
                acts.append(("ENT_MOA", x_local * 16, y_px, 1))
                continue
            if tid == 0x0F:
                acts.append(("ENT_TOWN_WIZARD", 25 * 16, 128, town))
                continue
            if tid == 0x0D and area_id in (0x2C, 0x2D):
                acts.append(("ENT_SWORD_MASTER", 25 * 16, 128, 0 if area_id == 0x2C else 1))
                continue
            if area_id <= 0x17 and tid in (0x21, 0x22):
                if (area_id == 0x0A and x_local == 30) or (area_id == 0x0D and x_local == 34):
                    pass
                else:
                    continue
            msg_n, msg_a = nes_npc_msg_ids(tid, town)
            # In King's Tomb (0x3C), $0D has only WH[51] ("THIS IS KINGS TOMB")
            if area_id == 0x3C:
                msg_a = 0xFF
            beh, dcol = classify_behavior_and_col(tid, town, area_id, x_local)
            sty = classify_style(tid, town, area_id)
            nid = add_npc(msg_n, msg_a, beh, sty, dcol)
            if (beh & 0x0F) == 4 and town < 7:
                quest_npc_ids[town] = nid
            y_px = 96 if (area_id == 0x20 and tid == 0x0A) else 128
            x_px = x_local * 16
            if area_id == 0x1F and target_page == 1: # Bagu center inside cabin
                x_px = 96
            elif house_type == "16_R" and x_local == 0:
                x_px = 48
            elif house_type == "16_L" and x_local >= 13:
                x_px = 192
            acts.append(("ENT_TOWN_NPC", x_px, y_px, nid))
        if area_id == 0x2E:
            acts.append(("ENT_MAGIC_CONT", 25 * 16, 128, 0x07))
        # Fit MAX_ACTORS (=6): in Old Kasuto streets with 8 Moas, thin evenly across all 4 screen pages
        if len(acts) > 6 and area_id in (0x15, 0x16):
            acts = [acts[i] for i in (0, 2, 3, 4, 6, 7)]
        return acts

    def h16_room(area_id: int, page: int, town: int, ret_room: int, ret_col: int) -> dict:
        open_left = page in (0, 2)
        ht = "16_L" if open_left else "16_R"
        ret_x = ret_col * 16
        return {
            "layout": f"House16_p{page}", "w": 16,
            "edgeL": (ret_room, ret_x, 128, 0) if open_left else (0xFE, 0, 128, 0),
            "edgeR": (0xFE, 0, 128, 0) if open_left else (ret_room, ret_x, 128, 0),
            "actors": area_actors(area_id, town, page, ht),
        }

    def h32_entry_room(area_id: int, town: int, ret_room: int, ret_col: int, bsm_room: int, ret_y: int = 128, is_fire: bool = False) -> dict:
        return {
            "layout": "House32_Fire" if is_fire else "House32_Wise", "w": 32,
            "edgeL": (ret_room, ret_col * 16, ret_y, 1 if ret_y != 128 else 0),
            "edgeR": (0xFE, 0, 128, 0) if is_fire else (bsm_room, 24, 64, 0),
            "actors": area_actors(area_id, town, 2 if is_fire else None),
        }

    def bsm_room(area_id: int, town: int, entry_room: int, ret_x: int = 472) -> dict:
        return {
            "layout": "Basement32", "w": 32,
            "edgeL": (entry_room, ret_x, 128, 1),
            "edgeR": (0xFE, 0, 128, 0),
            "actors": area_actors(area_id, town),
        }

    towns = [
        {
            "name": "Rauru", "street_cnt": 2, "entry": (1, 984, 1), "quest_door": (0, 34),
            "rooms": [
                {"layout": "Street_01", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x01, 0)},
                {"layout": "Street_02", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x02, 0)},
                h16_room(0x1C, 1, 0, 0, 19),
                h32_entry_room(0x30, 0, 0, 34, 4),
                bsm_room(0x24, 0, 3),
                h16_room(0x1C, 3, 0, 1, 28),
            ],
            "doors": [
                (0x00, 0, 18, 20, 2, 208, 128, 1),
                (0x10, 0, 33, 35, 3,  24, 128, 0),
                (0x00, 1, 27, 29, 5, 208, 128, 1),
            ],
        },
        {
            "name": "Ruto", "street_cnt": 2, "entry": (1, 984, 1), "quest_door": (0, 51),
            "rooms": [
                {"layout": "Street_04", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x04, 1)},
                {"layout": "Street_05", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x05, 1)},
                h16_room(0x1D, 1, 1, 0, 38),
                h32_entry_room(0x31, 1, 0, 51, 4),
                bsm_room(0x25, 1, 3),
                h16_room(0x1D, 2, 1, 1, 10),
            ],
            "doors": [
                (0x00, 0, 37, 39, 2, 208, 128, 1),
                (0x10, 0, 50, 52, 3,  24, 128, 0),
                (0x00, 1,  9, 11, 5,  24, 128, 0),
            ],
        },
        {
            "name": "Saria", "street_cnt": 3, "entry": (0, 24, 0), "quest_door": (2, 21),
            "rooms": [
                {"layout": "Street_06", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x06, 2)},
                {"layout": "Street_07", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (2, 24, 128, 0), "actors": area_actors(0x07, 2)},
                {"layout": "Street_08", "w": 64, "edgeL": (1, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x08, 2)},
                h16_room(0x1E, 3, 2, 0, 45),
                h16_room(0x1E, 1, 2, 0, 58),
                h16_room(0x1E, 2, 2, 1, 21),
                h16_room(0x1E, 0, 2, 1, 57),
                h32_entry_room(0x32, 2, 2, 21, 8),
                bsm_room(0x26, 2, 7),
            ],
            "doors": [
                (0x00, 0, 44, 46, 3, 208, 128, 1),
                (0x00, 0, 57, 59, 4, 208, 128, 1),
                (0x00, 1, 20, 22, 5,  24, 128, 0),
                (0x00, 1, 56, 58, 6,  24, 128, 0),
                (0x10, 2, 20, 22, 7,  24, 128, 0),
            ],
        },
        {
            "name": "Mido", "street_cnt": 3, "entry": (2, 984, 1), "quest_door": (0, 49),
            "rooms": [
                {"layout": "Street_09", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x09, 3)},
                {"layout": "Street_0A", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (2, 24, 128, 0), "actors": area_actors(0x0A, 3)},
                {"layout": "Street_0B", "w": 64, "edgeL": (1, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x0B, 3)},
                h32_entry_room(0x33, 3, 0, 49, 4),
                bsm_room(0x27, 3, 3),
                h32_entry_room(0x38, 3, 1, 30, 6, ret_y=48),
                bsm_room(0x2C, 3, 5),
                h16_room(0x1F, 2, 3, 2, 11),
            ],
            "doors": [
                (0x10, 0, 48, 50, 3,  24, 128, 0),
                (0x20, 1, 29, 31, 5,  24, 128, 0),
                (0x00, 2, 10, 12, 7,  24, 128, 0),
            ],
        },
        {
            "name": "Nabooru", "street_cnt": 3, "entry": (2, 984, 1), "quest_door": (1, 50),
            "rooms": [
                {"layout": "Street_0C", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x0C, 4)},
                {"layout": "Street_0D", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (2, 24, 128, 0), "actors": area_actors(0x0D, 4)},
                {"layout": "Street_0E", "w": 64, "edgeL": (1, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x0E, 4)},
                h16_room(0x20, 2, 4, 0, 41),
                h32_entry_room(0x34, 4, 1, 50, 5),
                bsm_room(0x28, 4, 4),
                h16_room(0x20, 1, 4, 2, 28),
            ],
            "doors": [
                (0x00, 0, 40, 42, 3,  24, 128, 0),
                (0x10, 1, 49, 51, 4,  24, 128, 0),
                (0x00, 2, 27, 29, 6, 208, 128, 1),
            ],
        },
        {
            "name": "Darunia", "street_cnt": 3, "entry": (2, 984, 1), "quest_door": (0, 51),
            "rooms": [
                {"layout": "Street_0F", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x0F, 5)},
                {"layout": "Street_10", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (2, 24, 128, 0), "actors": area_actors(0x10, 5)},
                {"layout": "Street_11", "w": 64, "edgeL": (1, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x11, 5)},
                h32_entry_room(0x35, 5, 0, 51, 4),
                bsm_room(0x29, 5, 3),
                h32_entry_room(0x39, 5, 1, 56, 6, ret_y=32),
                bsm_room(0x2D, 5, 5),
                h16_room(0x21, 2, 5, 2, 37),
            ],
            "doors": [
                (0x10, 0, 50, 52, 3,  24, 128, 0),
                (0x20, 1, 55, 57, 5,  24, 128, 0),
                (0x00, 2, 36, 38, 7,  24, 128, 0),
            ],
        },
        {
            "name": "NewKasuto", "street_cnt": 3, "entry": (2, 984, 1), "quest_door": (0, 21),
            "rooms": [
                {"layout": "Street_12", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x12, 6)},
                {"layout": "Street_13", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (2, 24, 128, 0), "actors": area_actors(0x13, 6)},
                {"layout": "Street_14", "w": 64, "edgeL": (1, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x14, 6)},
                h32_entry_room(0x3A, 6, 0, 21, 7),
                h16_room(0x22, 3, 6, 0, 37),
                h32_entry_room(0x1A, 6, 1, 29, 6, is_fire=True),
                bsm_room(0x2A, 6, 5, ret_x=360),
                bsm_room(0x2E, 6, 3),
            ],
            "doors": [
                (0x10, 0, 20, 22, 3,  24, 128, 0),
                (0x00, 0, 36, 38, 4, 208, 128, 1),
                (0x00, 1, 28, 30, 5,  24, 128, 0),
                (0x02, 5, 21, 24, 6,  24,  64, 0),
            ],
        },
        {
            "name": "OldKasuto", "street_cnt": 3, "entry": (2, 984, 1), "quest_door": (0xFF, 0),
            "rooms": [
                {"layout": "Street_15", "w": 64, "edgeL": (0xFF, 0, 128, 0), "edgeR": (1, 24, 128, 0), "actors": area_actors(0x15, 7)},
                {"layout": "Street_16", "w": 64, "edgeL": (0, 984, 128, 1), "edgeR": (2, 24, 128, 0), "actors": area_actors(0x16, 7)},
                {"layout": "Street_17", "w": 64, "edgeL": (1, 984, 128, 1), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x17, 7)},
                h16_room(0x21, 1, 7, 0, 39),
                h16_room(0x22, 0, 7, 0, 53),
                h16_room(0x23, 3, 7, 1, 10),
                h16_room(0x23, 2, 7, 1, 23),
                h16_room(0x23, 1, 7, 1, 52),
                h16_room(0x23, 0, 7, 2, 19),
                h32_entry_room(0x37, 7, 2, 44, 10),
                bsm_room(0x2B, 7, 9),
            ],
            "doors": [
                (0x00, 0, 38, 40,  3, 208, 128, 1),
                (0x00, 0, 52, 54,  4,  24, 128, 0),
                (0x00, 1,  9, 11,  5, 208, 128, 1),
                (0x00, 1, 22, 24,  6,  24, 128, 0),
                (0x00, 1, 51, 53,  7, 208, 128, 1),
                (0x00, 2, 18, 20,  8,  24, 128, 0),
                (0x00, 2, 43, 45,  9,  24, 128, 0),
            ],
        },
        {
            "name": "Bagu", "street_cnt": 1, "entry": (0, 24, 0), "quest_door": (0xFF, 0),
            "rooms": [
                {"layout": "BaguExt", "w": 16, "edgeL": (0xFF, 0, 128, 0), "edgeR": (0xFF, 0, 128, 0), "actors": []},
                {"layout": "BaguInt", "w": 16, "edgeL": (0xFE, 0, 128, 0), "edgeR": (0, 112, 128, 1), "actors": area_actors(0x1F, 3, 1, "16_R")},
            ],
            "doors": [
                (0x00, 0, 6, 8, 1, 208, 128, 1),
            ],
        },
        {
            "name": "KingsTomb", "street_cnt": 1, "entry": (0, 24, 0), "quest_door": (0xFF, 0),
            "rooms": [
                {"layout": "KingsTomb", "w": 16, "edgeL": (0xFF, 0, 128, 0), "edgeR": (0xFF, 0, 128, 0), "actors": area_actors(0x3C, 0)},
            ],
            "doors": [],
        },
    ]

    # --- 1. src/include/towns_strings.inc (BANK_WORLD) ---
    str_lines = [
        "; Auto-generated by tools/gen_towns.py from roms/z2.nes (Bank 3)",
        "; All 98 canonical NES Bank 3 town/NPC/sign/wizard/sword-master strings",
        "",
        "NesMsgPtrs::",
    ]
    all_str_labels = [f"NesWhMsg{i}" for i in range(52)] + [f"NesEhMsg{i}" for i in range(46)]
    for i in range(0, len(all_str_labels), 8):
        str_lines.append("\tdw " + ", ".join(all_str_labels[i : i + 8]))
    str_lines += [
        "",
        "TownSignMsgs::",
        "\tdw NesWhMsg11, NesWhMsg20, NesWhMsg29, NesWhMsg41 ; Rauru, Ruto, Saria, Mido",
        "\tdw NesEhMsg10, NesEhMsg24, NesEhMsg34, NesEhMsg42 ; Nabooru, Darunia, New Kasuto, Old Kasuto",
        "",
    ]
    for i in range(52):
        str_lines.append(emit_dialog(f"NesWhMsg{i}", read_nes_str(i, False)))
    for i in range(46):
        str_lines.append(emit_dialog(f"NesEhMsg{i}", read_nes_str(i, True)))
    str_lines.append("")
    (ROOT / "src" / "include" / "towns_strings.inc").write_text("\n".join(str_lines), encoding="utf-8")

    # --- 2. src/include/town_npcs.inc (BANK_CODE_AI) ---
    npc_lines = [
        "; Auto-generated by tools/gen_towns.py from roms/z2.nes (Bank 3)",
        "; Format: db msgNormIdx, msgAltIdx ($FF=none), behFlags (bit7=patrol, bits0..3=kind), visualStyle ($FF=invis), doorCol",
        "TownNpcSpecTable::",
    ]
    for nid, (mn, ma, beh, sty, dcol) in enumerate(npc_specs):
        npc_lines.append(f"\tdb {mn:2d}, ${ma:02X}, ${beh:02X}, ${sty:02X}, {dcol:2d} ; npc {nid:2d}")
    npc_lines.append("")
    (ROOT / "src" / "include" / "town_npcs.inc").write_text("\n".join(npc_lines), encoding="utf-8")

    # --- 3. src/include/towns_data.inc (BANK_TOWNS) ---
    d_lines = [
        "; Auto-generated by tools/gen_towns.py from roms/z2.nes (Bank 3)",
        "; All 8 Towns + Bagu + King's Tomb in BANK_TOWNS (RLE-compressed layouts)",
        "",
        "TownStreetCountTable::",
        "\tdb " + ", ".join(str(t["street_cnt"]) for t in towns),
        "",
        "; Default Overworld entry per town 0..9: db roomId, spawnX_lo, spawnX_hi, facing",
        "TownEntryRoomTable::",
    ]
    for tid, t in enumerate(towns):
        er, ex, ef = t["entry"]
        d_lines.append(f"\tdb {er}, LOW({ex}), HIGH({ex}), {ef} ; {tid}: {t['name']}")
    d_lines += [
        "",
        "; Quest-locked street door per town 0..9: db streetRoom ($FF=none), doorCol",
        "TownQuestDoorTable::",
    ]
    for tid, t in enumerate(towns):
        qr, qc = t["quest_door"]
        d_lines.append(f"\tdb ${qr:02X}, {qc:2d} ; {tid}: {t['name']}")
    d_lines += [
        "",
        "; Quest Door-Opener NPC IDs for Towns 0..6 ($FF = none)",
        "TownQuestNpcIds::",
        "\tdb " + ", ".join(f"${q:02X}" for q in quest_npc_ids),
    ]
    d_lines += [
        "",
        "; Town descriptor table (10 bytes each): dw roomPtrs, roomWidths, edgeExits, doorsTable, actorPtrs",
        "TownDescTable::",
    ]
    for tid, t in enumerate(towns):
        n = t["name"]
        d_lines.append(f"\tdw Town{n}RoomPtrs, Town{n}RoomWidths, Town{n}EdgeExits, Town{n}Doors, Town{n}ActorPtrs ; {tid}")
    d_lines.append("")

    for t in towns:
        n = t["name"]
        rooms = t["rooms"]
        d_lines.append(f"Town{n}RoomPtrs::")
        d_lines.append("\tdw " + ", ".join(layout_to_rle[r["layout"]] for r in rooms))
        d_lines.append(f"Town{n}RoomWidths::")
        d_lines.append("\tdb " + ", ".join(str(r["w"]) for r in rooms))
        d_lines.append(f"Town{n}EdgeExits::")
        for ri, r in enumerate(rooms):
            dl, xl, yl, fl = r["edgeL"]
            dr, xr, yr, fr = r["edgeR"]
            d_lines.append(f"\tdb ${dl:02X}, LOW({xl}), HIGH({xl}), {yl:3d}, {fl} ; R{ri} L")
            d_lines.append(f"\tdb ${dr:02X}, LOW({xr}), HIGH({xr}), {yr:3d}, {fr} ; R{ri} R")
        d_lines.append(f"Town{n}Doors::")
        for flg, sr, minc, maxc, dr, dx, dy, df in t["doors"]:
            d_lines.append(f"\tdb ${flg:02X}, {sr}, {minc:2d}, {maxc:2d}, {dr:2d}, LOW({dx}), HIGH({dx}), {dy}, {df}")
        d_lines.append("\tdb $FF")
        d_lines.append(f"Town{n}ActorPtrs::")
        d_lines.append("\tdw " + ", ".join(f"Town{n}Actors{ri}" for ri in range(len(rooms))))
        for ri, r in enumerate(rooms):
            acts = r["actors"]
            d_lines.append(f"Town{n}Actors{ri}::")
            d_lines.append(f"\tdb {len(acts)}")
            for en, xpx, ypx, prm in acts:
                d_lines.append(f"\tdb {en}, LOW({xpx}), HIGH({xpx}), {ypx}, ${prm:02X}")
        d_lines.append("")

    emitted_rle: set[str] = set()
    rle_total = 0
    for key, (w, flat) in layouts.items():
        lbl = layout_to_rle[key]
        if lbl in emitted_rle:
            continue
        emitted_rle.add(lbl)
        toks = encode_packbits(flat)
        rle_total += len(toks)
        d_lines.append(f"{lbl}::")
        d_lines.extend(emit_rle_bytes(toks))
    d_lines.append("")
    (ROOT / "src" / "include" / "towns_data.inc").write_text("\n".join(d_lines), encoding="utf-8")
    print(f"Generated towns_strings.inc (98 msgs), town_npcs.inc ({len(npc_specs)} specs), towns_data.inc ({len(emitted_rle)} RLE layouts, {rle_total} RLE bytes)")

if __name__ == "__main__":
    build_all_towns()
