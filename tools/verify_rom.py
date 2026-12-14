"""Static parity, VRAM overlap, metatile bounds, and memory budget verifier for z2gb."""
from __future__ import annotations

import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAP_PATH = ROOT / "build" / "z2gb.map"
SYM_PATH = ROOT / "build" / "z2gb.sym"


def parse_sym() -> dict[str, tuple[int, int]]:
    syms: dict[str, tuple[int, int]] = {}
    for line in SYM_PATH.read_text(encoding="utf-8").splitlines():
        line = line.split(";", 1)[0].strip()
        if not line or ":" not in line:
            continue
        loc, name = line.split(None, 1)
        bank_s, addr_s = loc.split(":", 1)
        syms[name.strip()] = (int(bank_s, 16), int(addr_s, 16))
    return syms


def parse_map() -> dict[str, list[tuple[str, int, int, int]]]:
    """Return {region_name: [(section_name, start, end, size)]}."""
    regions: dict[str, list[tuple[str, int, int, int]]] = {}
    cur = None
    for line in MAP_PATH.read_text(encoding="utf-8").splitlines():
        m_hdr = re.match(r"^(ROM0 bank #0|ROMX bank #\d+|WRAM0|WRAMX bank #\d+|HRAM|OAM|VRAM bank #\d+):", line)
        if m_hdr:
            cur = m_hdr.group(1)
            regions[cur] = []
            continue
        if cur is None:
            continue
        m_sec = re.match(r"^\s+SECTION:\s+\$([0-9a-fA-F]+)(?:-\$([0-9a-fA-F]+))?\s+\(\$([0-9a-fA-F]+)\s+bytes\)\s+\[\"([^\"]+)\"\]", line)
        if m_sec:
            start = int(m_sec.group(1), 16)
            size = int(m_sec.group(3), 16)
            end = int(m_sec.group(2), 16) if m_sec.group(2) else start
            regions[cur].append((m_sec.group(4), start, end, size))
    return regions


def check_budgets(regions: dict[str, list[tuple[str, int, int, int]]], min_rom0_free: int) -> list[str]:
    errors: list[str] = []
    print("=== Memory Budgets (from build/z2gb.map) ===")
    for reg, secs in regions.items():
        used = sum(s[3] for s in secs)
        if reg.startswith("ROM0") or reg.startswith("ROMX"):
            cap = 16384
        elif reg == "WRAM0" or reg.startswith("WRAMX"):
            cap = 4096
        elif reg == "HRAM":
            cap = 127
        else:
            continue
        free = cap - used
        print(f"  {reg:14s}: {used:5d} / {cap:5d} B used ({free:5d} B free)")
        if free < 0:
            errors.append(f"{reg} overflowed by {-free} bytes!")
        if reg.startswith("ROM0") and free < min_rom0_free:
            errors.append(f"ROM0 free space {free} B < required {min_rom0_free} B")
    return errors


def check_vram(syms: dict[str, tuple[int, int]]) -> list[str]:
    errors: list[str] = []

    def span(start_lbl: str, end_lbl: str) -> int:
        b0, a0 = syms[start_lbl]
        b1, a1 = syms[end_lbl]
        assert b0 == b1, f"{start_lbl} and {end_lbl} in different banks"
        return a1 - a0

    # Check Block 2 BG tilesets <= 2048 B (128 tiles)
    print("=== Block 2 BG Tileset Sizes ($9000-$97FF, max 2048 B) ===")
    bg_sets = [
        ("Palace1BgTiles", "Palace1BgTilesEnd"),
        ("OverworldBgTiles", "OverworldBgTilesEnd"),
        ("TownBgTiles", "TownBgTilesEnd"),
        ("BiomeBgTiles", "BiomeBgTilesEnd"),
        ("CastleBgTiles", "CastleBgTilesEnd"),
        ("CaveBgTiles", "CaveBgTilesEnd"),
        ("TitleBgTiles", "TitleBgTilesEnd"),
    ]
    bg_counts: dict[str, int] = {}
    for s_lbl, e_lbl in bg_sets:
        if s_lbl not in syms or e_lbl not in syms:
            continue
        sz = span(s_lbl, e_lbl)
        tiles = sz // 16
        bg_counts[s_lbl] = tiles
        print(f"  {s_lbl:18s}: {tiles:3d} / 128 tiles ({sz:4d} B)")
        if sz > 2048:
            errors.append(f"{s_lbl} exceeds 128 tiles ({sz} B)")

    # Check $8000-$8FFF active VRAM spans per scene mode
    print("=== $8000-$8FFF Sprite/Font VRAM Overlap Check ===")
    ui_sz = span("UiFontTiles", "UiFontTilesEnd")
    perm_spr_sz = span("AllSpriteTiles", "AllSpriteTilesEnd")
    flame_sz = span("CastleFlameSprites", "CastleFlameSpritesEnd") if "CastleFlameSprites" in syms else 0
    perm_high_sz = span("HammerSprite", "FairyWingUpSpritesEnd")

    # Note: TitleSwordSprites ($88C0) is INSIDE AllSpriteTiles ($8000-$8A00) as placeholder;
    # TownOverlay ($88A0), OwOverlay ($88C0), BattleOverlayA ($88A0) overwrite the $88A0-$89BF overlay window.
    # Permanent active range for Link/shared sprites is $8000-$88A0 ($00..$89) + $89C0-$8A00 ($9C..$9F).
    # In Palace1, $88A0-$89BF is also live (LockedDoor $86, Crystal $88, DeathPoof $8A, etc.).
    scenes = {
        "Palace1": [
            ("AllSpriteTiles", 0x8000, 0x8000 + perm_spr_sz),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("Hammer..EnemyAnim($E2..$F9)", 0x8E20, 0x8FA0),
            ("PalaceDeathPoof2($FA..$FB)", 0x8FA0, 0x8FA0 + span("PalaceDeathPoof2Sprite", "PalaceDeathPoof2SpriteEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "Palace1Boss": [
            ("Link..Crystal($00..$89)", 0x8000, 0x88A0),
            ("BossBarSprites", 0x88C0, 0x88C0 + span("BossBarSprites", "BossBarSpritesEnd")),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("HorseheadExtraSprites", 0x8EC0, 0x8EC0 + span("HorseheadExtraSprites", "HorseheadExtraSpritesEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "Palace2_6Boss": [
            ("Link..Boss128($00..$7F)", 0x8000, 0x8800),
            ("Bubble..Crystal($84..$89)", 0x8840, 0x88A0),
            ("BossBarSprites", 0x88C0, 0x88C0 + span("BossBarSprites", "BossBarSpritesEnd")),
            ("PalaceDeathPoof($98..$99)", 0x8980, 0x89A0),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("PalaceEnemyAnim($F2..$F9)", 0x8F20, 0x8FA0),
            ("PalaceDeathPoof2($FA..$FB)", 0x8FA0, 0x8FA0 + span("PalaceDeathPoof2Sprite", "PalaceDeathPoof2SpriteEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "GreatPalace": [
            ("Link..Crystal($00..$89)", 0x8000, 0x88A0),
            ("GpOverlaySprites", 0x88C0, 0x88C0 + span("GpOverlaySprites", "GpOverlaySpritesEnd")),
            ("PalaceDeathPoof($98..$99)", 0x8980, 0x89A0),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("PalaceDeathPoof2($FA..$FB)", 0x8FA0, 0x8FA0 + span("PalaceDeathPoof2Sprite", "PalaceDeathPoof2SpriteEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "GPBoss53": [
            ("Link..Thunderbird($00..$7F)", 0x8000, 0x8800),
            ("BossBarSprites", 0x88C0, 0x88C0 + span("BossBarSprites", "BossBarSpritesEnd")),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("ThunderbirdAnim", 0x8F20, 0x8F20 + span("ThunderbirdAnimSprites", "ThunderbirdAnimSpritesEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "Town": [
            ("Link+Shared($00..$89)", 0x8000, 0x88A0),
            ("TownOverlay", 0x88A0, 0x88A0 + span("TownOverlaySprites", "TownOverlaySpritesEnd")),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("TownWoman..FairyUp", 0x8E20, 0x8E20 + perm_high_sz),
        ],
        "Overworld": [
            ("Link+Shared($00..$89)", 0x8000, 0x88A0),
            ("OwEncounterOverlay", 0x88C0, 0x88C0 + span("OwEncounterOverlaySprites", "OwEncounterOverlaySpritesEnd")),
            ("OwLinkSide2/Up($9C..$9F)", 0x89C0, 0x8A00),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("OwMon2..FairyUp", 0x8E20, 0x8E20 + perm_high_sz),
        ],
        "WHBattle": [
            ("Link+Pickups($00..$4F)", 0x8000, 0x8500),
            ("BattleOverlayD(Goriya)", 0x8580, 0x8580 + span("BattleOverlayDSprites", "BattleOverlayDSpritesEnd")),
            ("WhExtraOverlay($64..$6B)", 0x8640, 0x8640 + span("WhExtraOverlaySprites", "WhExtraOverlaySpritesEnd")),
            ("BattleOverlayC(Daira/Moa)", 0x8780, 0x8780 + span("BattleOverlayCSprites", "BattleOverlayCSpritesEnd")),
            ("BattleOverlayA(Moblin/Web)", 0x88A0, 0x88A0 + span("BattleOverlayASprites", "BattleOverlayASpritesEnd")),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("Hammer..Lowder($E2..$ED)", 0x8E20, 0x8E20 + span("HammerSprite", "LowderSpritesEnd")),
            ("BattleOverlayB(Oct/Deel/Gel/Meg)", 0x8F20, 0x8F20 + span("BattleOverlayBSprites", "BattleOverlayBSpritesEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "EHBattle": [
            ("Link+Pickups($00..$4F)", 0x8000, 0x8500),
            ("EhTektite($58..$5F)", 0x8580, 0x8600),
            ("EhOverlayA($64..$77)", 0x8640, 0x8640 + span("EhOverlayASprites", "EhOverlayASpritesEnd")),
            ("EhOverlayC($78..$7B)", 0x8780, 0x8780 + span("EhOverlayCSprites", "EhOverlayCSpritesEnd")),
            ("EhOverlayB($8A..$97)", 0x88A0, 0x88A0 + span("EhOverlayBSprites", "EhOverlayBSpritesEnd")),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
        "Cave": [
            ("Link+Pickups($00..$4F)", 0x8000, 0x8500),
            ("ElevatorBar($8A..$8B)", 0x88A0, 0x88C0),
            ("PalaceDeathPoof($98..$99)", 0x8980, 0x89A0),
            ("UiFontTiles", 0x8A00, 0x8A00 + ui_sz),
            ("PalaceDeathPoof2($FA..$FB)", 0x8FA0, 0x8FA0 + span("PalaceDeathPoof2Sprite", "PalaceDeathPoof2SpriteEnd")),
            ("FairyWingUp($FE..$FF)", 0x8FE0, 0x9000),
        ],
    }
    if flame_sz:
        scenes["Palace1"].append(("CastleFlame", 0x8DE0, 0x8DE0 + flame_sz))

    for sc_name, ranges in scenes.items():
        sorted_r = sorted(ranges, key=lambda x: (x[1], x[2]))
        for i in range(len(sorted_r) - 1):
            n0, s0, e0 = sorted_r[i]
            n1, s1, e1 = sorted_r[i + 1]
            if e0 > s1:
                errors.append(
                    f"VRAM overlap in {sc_name}: {n0} (${s0:04X}-${e0:04X}) overlaps {n1} (${s1:04X}-${e1:04X})"
                )
        for n, s, e in sorted_r:
            if e > 0x9000:
                errors.append(f"VRAM overflow past $9000 in {sc_name}: {n} ends at ${e:04X}")
    return errors


def check_palace_hazards(syms: dict[str, tuple[int, int]]) -> list[str]:
    """Check the linked actor lists, including the gate now enforced in GP room 0."""
    rom = MAP_PATH.with_suffix(".gb").read_bytes()
    constants = (ROOT / "src/include/constants.inc").read_text(encoding="utf-8")
    ids = {name: int(value) for name, value in re.findall(
        r"^def ENT_(\w+)\s+equ (\d+)", constants, re.M
    )}
    expected = {
        "Palace2Enemies7": ("BLOCK_GEN", 1),
        "Palace2Enemies12": ("ORB_SHOOTER", 6),
        "Palace2Enemies15": ("ORB_SHOOTER", 1),
        "Palace3Enemies3": ("BLOCK_GEN", 1),
        "Palace5Enemies1": ("ORB_SHOOTER", 1),
        "Palace5Enemies8": ("BLOCK_GEN", 1),
        "Palace6Enemies5": ("ORB_SHOOTER", 4),
        "GreatPalaceEnemies0": ("GP_BARRIER", 1),
    }
    errors = []
    bosses = {ids[n] for n in ("HORSEHEAD", "HELMETHEAD", "REBONACK", "CAROCK",
                                "GOOMA", "BARBA", "THUNDERBIRD", "DARK_LINK")}
    for name in expected.keys() - syms.keys():
        errors.append(f"Missing hazard room {name}")
    for name, (bank, addr) in syms.items():
        if not re.fullmatch(r"(?:GreatPalace|Palace[1-6])Enemies[0-9]+", name):
            continue
        offset = bank * 0x4000 + addr - 0x4000
        count = rom[offset]
        actors = rom[offset + 1:offset + 1 + count * 5:5]
        actual = [(k, actors.count(ids[k])) for k in ("BLOCK_GEN", "ORB_SHOOTER", "GP_BARRIER")
                  if ids[k] in actors]
        if actual != ([expected[name]] if name in expected else []):
            errors.append(f"{name} unexpected hazards {actual}")
        if actual and (bosses.intersection(actors) or count > 10):
            errors.append(f"{name} needs exclusive hazard tiles and two free actor slots")
    return errors


def check_palace_conn() -> list[str]:
    from collections import deque

    errors: list[str] = []
    sources = [
        (ROOT / "src" / "include" / "p1_rooms.inc", ["Palace1"]),
        (ROOT / "src" / "include" / "palaces_all.inc", ["Palace2", "Palace3", "Palace4", "Palace5", "Palace6", "GreatPalace"]),
    ]
    for path, names in sources:
        if not path.exists():
            continue
        txt = path.read_text(encoding="utf-8")
        for pname in names:
            m = re.search(rf"{pname}ConnTable::\n((?:\tdb .*\n)+)", txt)
            if not m:
                errors.append(f"{pname}ConnTable not found in {path.name}")
                continue
            lines = m.group(1).strip().splitlines()
            adj: list[list[int]] = []
            for r_idx, ln in enumerate(lines):
                nums = [x.strip() for x in re.sub(r"^\s*db\s+", "", ln.split(";")[0]).split(",")]
                vals = [int(x[1:], 16) if x.startswith("$") else int(x) for x in nums]
                edges: list[int] = []
                for d_name, d_pos in [("L", 0), ("D", 2), ("U", 4), ("R", 6)]:
                    rm = vals[d_pos]
                    if rm != 0xFF:
                        if rm >= len(lines):
                            errors.append(f"{pname} Room {r_idx} {d_name}_room={rm} out of range")
                        else:
                            edges.append(rm)
                if not (pname == "Palace1" and r_idx == 4) and vals[4] == 0 and vals[5] == 0:
                    errors.append(f"{pname} Room {r_idx} U_room/U_scr is 0,0 instead of $FF,0")
                if vals[2] == 0 and vals[3] == 0:
                    errors.append(f"{pname} Room {r_idx} D_room/D_scr is 0,0 instead of $FF,0")
                adj.append(edges)
            vis = {0}
            q = deque([0])
            while q:
                u = q.popleft()
                for v in adj[u]:
                    if v not in vis:
                        vis.add(v)
                        q.append(v)
            if len(vis) != len(lines):
                errors.append(f"{pname}: only {len(vis)}/{len(lines)} rooms reachable from Room 0")
    return errors


def check_cross_bank_calls(syms: dict[str, tuple[int, int]]) -> list[str]:
    errors: list[str] = []
    bk_map: dict[str, int] = {"AUDIO_BANK": 4}
    const_inc = ROOT / "src" / "include" / "constants.inc"
    if const_inc.exists():
        for ln in const_inc.read_text(encoding="utf-8").splitlines():
            m = re.match(r"^\s*def\s+(BANK_[A-Z0-9_]+)\s+equ\s+(\d+)", ln)
            if m:
                bk_map[m.group(1)] = int(m.group(2))

    print("=== Cross-Bank Call Guard ===")
    for p in sorted((ROOT / "src").glob("*.asm")):
        lines = p.read_text(encoding="utf-8").splitlines()
        cur_bank = 0
        for idx, ln in enumerate(lines):
            code = ln.split(";")[0].strip()
            m_sec = re.match(r'SECTION\s+"[^"]+",\s*(ROM0|ROMX|WRAM0|HRAM)(?:,\s*BANK\[([^\]]+)\])?', code, re.I)
            if m_sec:
                kind = m_sec.group(1).upper()
                if kind == "ROM0":
                    cur_bank = 0
                elif kind == "ROMX":
                    bk = (m_sec.group(2) or "").strip()
                    cur_bank = bk_map.get(bk, int(bk) if bk.isdigit() else -1)
                else:
                    cur_bank = -2
                continue
            if cur_bank < 0:
                continue
            m_call = re.match(r"(?:call|jp)\s+(?:(?:z|nz|c|nc),\s*)?([A-Za-z_][A-Za-z0-9_]*)$", code, re.I)
            if not m_call:
                continue
            tgt = m_call.group(1)
            if tgt not in syms:
                continue
            tb, _ = syms[tgt]
            if tb == 0 or tb == cur_bank:
                continue
            # Require an explicit SetRomBank to target bank within preceding 40 lines
            win = "\n".join(lines[max(0, idx - 40) : idx])
            has_guard = "SetRomBank" in win and (
                any(k for k, v in bk_map.items() if v == tb and k in win) or f"ld a, {tb}" in win
            )
            if not has_guard:
                errors.append(f"Unguarded cross-bank call {p.name}:{idx + 1} (bank {cur_bank} -> {tgt} bank {tb})")
    return errors


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--min-rom0-free", type=int, default=128)
    args = ap.parse_args()

    if not MAP_PATH.exists() or not SYM_PATH.exists():
        print("ERROR: build/z2gb.map or build/z2gb.sym missing. Run .\\build.ps1 first.")
        return 1

    regions = parse_map()
    syms = parse_sym()

    errors: list[str] = []
    errors += check_budgets(regions, args.min_rom0_free)
    errors += check_vram(syms)
    errors += check_palace_conn()
    errors += check_palace_hazards(syms)
    errors += check_cross_bank_calls(syms)

    if errors:
        print("\nVERIFICATION FAILED:")
        for e in errors:
            print(f"  [FAIL] {e}")
        return 1
    print("\nVERIFICATION PASSED.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
