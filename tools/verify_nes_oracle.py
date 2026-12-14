"""Verifies tools/nes_z2.py against every room/area in roms/z2.nes and runs BFS reachability on all 7 palaces."""
from __future__ import annotations

from collections import deque
import nes_z2

PALACES = [
    ("Palace1", 1, 4, 0x8523, 0x85A1, 0x871B, 0,  14, 3, 0x00, 0x20),
    ("Palace2", 2, 4, 0x8523, 0x85A1, 0x871B, 14, 35, 3, 0x01, 0x21),
    ("Palace3", 3, 4, 0xA000, 0xA07E, 0xA1F8, 0,  15, 4, 0x02, 0x20),
    ("Palace4", 4, 4, 0xA000, 0xA07E, 0xA1F8, 15, 36, 4, 0x03, 0x22),
    ("Palace5", 5, 4, 0x8523, 0x85A1, 0x871B, 35, 63, 3, 0x04, 0x21),
    ("Palace6", 6, 4, 0xA000, 0xA07E, 0xA1F8, 36, 63, 4, 0x05, 0x21),
    ("GreatPalace", 7, 5, 0x8523, 0x85A1, 0x871B, 0, 55, 5, None, 0x23),
]

ITEM_NAMES = {
    0x00: "Candle", 0x01: "Glove", 0x02: "Raft", 0x03: "Boots",
    0x04: "Flute", 0x05: "Cross", 0x06: "Hammer", 0x07: "MagicKey",
    0x08: "Key", 0x0A: "RedJar", 0x0B: "BlueJar",
    0x0C: "PBag50", 0x0D: "PBag100", 0x0E: "PBag200", 0x0F: "PBag500",
    0x10: "HeartCont", 0x11: "MagicCont", 0x12: "1UpDoll",
}


def bfs_reachable(conn: list[list[tuple[int, int]]], start: int = 0) -> set[int]:
    vis = {start}
    q = deque([start])
    while q:
        r = q.popleft()
        for tgt, _scr in conn[r]:
            if tgt != 0xFF and tgt not in vis:
                vis.add(tgt)
                q.append(tgt)
    return vis


def main() -> int:
    errors: list[str] = []

    # 1. Verify Bank 3 Towns (areas 0..27)
    for aid in range(28):
        ptr = nes_z2.rdw(3, 0x8523 + aid * 2)
        nes_z2.decode_nes_area_ex(3, ptr, world_type=1, full_backdrop=False)
    print("Bank 3 (Towns 0..27): decoded OK")

    # 2. Verify all 7 Palaces
    for name, pid, bk, pbase, ebase, cbase, r0, r1, wt, key_item_id, boss_nid in PALACES:
        cnt = r1 - r0
        conn = nes_z2.decode_palace_conn(bk, cbase, r0, cnt, is_p1=(pid == 1))
        reach = bfs_reachable(conn, 0)

        boss_rooms: list[int] = []
        crystal_rooms: list[int] = []
        key_item_rooms: list[tuple[int, str]] = []
        total_keys = 0
        total_doors = 0
        all_tiles: set[int] = set()
        all_eids: set[int] = set()

        for i in range(cnt):
            area_idx = r0 + i
            ptr = nes_z2.rdw(bk, pbase + area_idx * 2)
            res = nes_z2.decode_nes_area_ex(bk, ptr, world_type=wt, full_backdrop=True)
            for row in res.grid:
                all_tiles.update(row[: res.width])
            elist = nes_z2.decode_enemy_list(bk, ebase, area_idx)
            for nid, x_col, y_row, _b0, _b1 in elist:
                all_eids.add(nid)
                if nid == boss_nid:
                    boss_rooms.append(i)
                if nid == 0x14 and pid != 7:
                    crystal_rooms.append(i)
            for _ix, _iy, it_id in res.items:
                if it_id == 0x08:
                    total_keys += 1
                if key_item_id is not None and it_id == key_item_id:
                    key_item_rooms.append((i, ITEM_NAMES.get(it_id, hex(it_id))))
            total_doors += len(res.locked_doors)
            # Also count enemy-list 0x02 locked doors if any
            total_doors += sum(1 for nid, *_ in elist if nid == 0x02)

        print(
            f"{name:11s}: rooms={cnt:2d}, reach={len(reach):2d}/{cnt:2d}, "
            f"boss={boss_rooms}, crystal={crystal_rooms}, key_item={key_item_rooms}, "
            f"keys={total_keys}, doors={total_doors}"
        )
        print(f"   tiles={[hex(t) for t in sorted(all_tiles)]}")
        print(f"   enemy_ids={[hex(e) for e in sorted(all_eids)]}")

        if not boss_rooms:
            errors.append(f"{name}: no boss room (nid={boss_nid:#x}) found")
        for br in boss_rooms:
            if br not in reach:
                errors.append(f"{name}: boss room {br} not reachable from Room 0")
        if pid != 7:
            if not crystal_rooms:
                errors.append(f"{name}: no crystal room (0x14) found")
            for cr in crystal_rooms:
                if cr not in reach:
                    errors.append(f"{name}: crystal room {cr} not reachable from Room 0")
            if not key_item_rooms:
                errors.append(f"{name}: key item {key_item_id:#x} not found")
            for kr, _kn in key_item_rooms:
                if kr not in reach:
                    errors.append(f"{name}: key item room {kr} not reachable from Room 0")
            if total_keys < 1:
                errors.append(f"{name}: no keys found")
        else:
            if 53 not in reach or 54 not in reach:
                errors.append(f"{name}: GP rooms 53/54 not reachable")

    if errors:
        print("\nORACLE ERRORS:")
        for e in errors:
            print(f"  [FAIL] {e}")
        return 1
    print("\nNES ORACLE VERIFICATION PASSED.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
