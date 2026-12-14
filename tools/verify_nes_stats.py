#!/usr/bin/env python3
"""NES vs GB combat-number oracle for Zelda II GB.

Reads NES HP, XP-code, attribute, and damage-code tables directly from
roms/z2.nes (via nes_z2.py) and compares them against the Game Boy stat tables
and literal assignments in src/enemies.asm and src/world_data.asm.

Scale conventions (verified against prg7.asm and src/sram.asm):
  - Enemy HP & Sword Attack Power: 1:1
  - Enemy XP: 1:1
  - Link Max HP & Enemy Damage to Link: 1:2 (GB = NES // 2)
    (NES = 32 units/container, 127..255; GB = 16 units/container, 64..128)
"""

from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

import nes_z2  # noqa: E402


# NES enemy names per bank/group (IDs $00..$23), from z2disassembly/src/prg*.asm
NES_NAMES_B1: dict[int, str] = {
    0x03: "Myu",
    0x04: "Bot",
    0x05: "Bit",
    0x06: "Moa",
    0x07: "Ache",
    0x0A: "Acheman",
    0x0D: "Red Deeler",
    0x0E: "Blue Deeler",
    0x10: "Bago Bago",
    0x11: "Red Octorok (Jump)",
    0x12: "Red Octorok (Move)",
    0x14: "Moblin (Orange)",
    0x15: "Moblin (Red)",
    0x16: "Moblin (Blue)",
    0x17: "Daira (Orange)",
    0x18: "Daira (Red)",
    0x19: "Goriya (Orange)",
    0x1A: "Goriya (Red)",
    0x1B: "Goriya (Blue)",
    0x1C: "Lowder",
    0x1E: "Moby",
    0x1F: "Megmat",
    0x20: "Geldarm",
    0x22: "Dumb Moblin",
}

NES_NAMES_B2: dict[int, str] = {
    0x03: "Myu",
    0x04: "Bot",
    0x05: "Bit",
    0x06: "Moa (Blue)",
    0x07: "Ache",
    0x0A: "Acheman",
    0x0D: "Red Deeler",
    0x0E: "Blue Deeler",
    0x10: "Bago Bago",
    0x11: "Blue Octorok (Jump)",
    0x12: "Blue Octorok (Move)",
    0x14: "Tektite",
    0x15: "Girobokku",
    0x16: "Leever",
    0x17: "Boon",
    0x18: "Zora",
    0x19: "Aru Lowder",
    0x1A: "Lizalfos (Red)",
    0x1B: "Lizalfos (Orange)",
    0x1C: "Lizalfos (Blue)",
    0x1D: "Lizalfos (Rock)",
}

NES_NAMES_B4A: dict[int, str] = {
    0x03: "Myu",
    0x04: "Bot",
    0x06: "Bubble (Slow)",
    0x07: "Moa",
    0x0A: "Ra",
    0x0C: "Wosu / Tinsuit",
    0x0D: "Dripping Column",
    0x0E: "Bubble (Fast)",
    0x10: "Bago Bago",
    0x11: "Rope (Jumping)",
    0x12: "Rope (Moving)",
    0x18: "Iron Knuckle (Orange)",
    0x19: "Iron Knuckle (Red)",
    0x1A: "Iron Knuckle (Blue)",
    0x1C: "Mau",
    0x1D: "Mago / Wizrobe",
    0x1E: "Guma",
    0x1F: "Stalfos (Red)",
    0x20: "Horsehead (P1 Boss)",
    0x21: "Helmethead (P2 Boss)",
    0x21 + 0x100: "Gooma (P5 Boss)",
    0x23: "Stalfos (Blue)",
}

NES_NAMES_B4B: dict[int, str] = {
    0x03: "Myu",
    0x04: "Bot",
    0x06: "Bubble (Slow)",
    0x07: "Moa",
    0x0A: "Rebonack (Dismounted)",
    0x0C: "Wosu / Tinsuit",
    0x0D: "Dripping Column",
    0x0E: "Bubble (Fast)",
    0x0F: "Ra",
    0x11: "Rope (Jumping)",
    0x12: "Rope (Moving)",
    0x18: "Iron Knuckle (Orange)",
    0x19: "Iron Knuckle (Red)",
    0x1A: "Iron Knuckle (Blue)",
    0x1C: "Mau",
    0x1D: "Wizrobe",
    0x1E: "Doomknocker",
    0x1F: "Stalfos (Red)",
    0x20: "Rebonack (Mounted, P3/P6)",
    0x21: "Barba (P6 Boss)",
    0x22: "Carock (P4 Boss)",
    0x23: "Stalfos (Blue)",
}

NES_NAMES_B5: dict[int, str] = {
    0x03: "Myu",
    0x04: "Bot",
    0x06: "Moa",
    0x07: "Ache",
    0x0A: "Acheman",
    0x10: "Fire Bago Bago",
    0x11: "Fire Rope (Jumping)",
    0x12: "Fire Rope (Moving)",
    0x14: "Bubble (Slow)",
    0x15: "Bubble (Fast)",
    0x16: "Ra",
    0x17: "Big Bubble",
    0x18: "Fokka (Orange)",
    0x19: "Fokka (Red)",
    0x1A: "Fokka (Blue)",
    0x1D: "Fokkeru",
    0x1E: "Giant Bot",
    0x22: "Thunderbird (GP Boss)",
    0x23: "Dark Link (GP Boss)",
}


# GB (ENT_*, param) mappings matching tools/gen_unique_areas.py and tools/import_z2_assets.py
GB_MAP_B1: dict[int, tuple[str, int, str]] = {
    0x03: ("ENT_MYU", 0, "direct"),
    0x04: ("ENT_BOT", 0, "direct"),
    0x05: ("ENT_BOT", 1, "direct (Bit->Red Bot)"),
    0x06: ("ENT_MOA", 0, "direct"),
    0x07: ("ENT_ACHE", 0, "direct"),
    0x0A: ("ENT_ACHE", 1, "direct"),
    0x0D: ("ENT_DEELER", 0, "direct"),
    0x0E: ("ENT_DEELER", 1, "direct"),
    0x10: ("ENT_BAGOBAGO", 0, "direct"),
    0x11: ("ENT_OCTOROK", 0, "direct"),
    0x12: ("ENT_OCTOROK", 1, "stand-in (Move->Blue Octorok)"),
    0x14: ("ENT_MOBLIN", 0, "direct"),
    0x15: ("ENT_MOBLIN", 1, "direct"),
    0x16: ("ENT_MOBLIN", 2, "direct"),
    0x17: ("ENT_DAIRA", 0, "direct"),
    0x18: ("ENT_DAIRA", 1, "direct"),
    0x19: ("ENT_GORIYA", 0, "direct"),
    0x1A: ("ENT_GORIYA", 1, "direct"),
    0x1B: ("ENT_GORIYA", 1, "shared Red/Blue Goriya"),
    0x1C: ("ENT_LOWDER", 0, "direct"),
    0x1E: ("ENT_ACHE", 0, "stand-in (Moby->Ache)"),
    0x1F: ("ENT_MEGMAT", 0, "direct"),
    0x20: ("ENT_GELDARM", 0, "direct"),
    0x22: ("ENT_MOBLIN", 3, "direct (gen_unique_areas maps 0x22->param 1)"),
}

GB_MAP_B2: dict[int, tuple[str, int, str]] = {
    0x03: ("ENT_MYU", 0, "direct"),
    0x04: ("ENT_BOT", 0, "direct"),
    0x05: ("ENT_BOT", 1, "direct (Bit->Red Bot)"),
    0x06: ("ENT_MOA", 1, "direct (Blue Moa)"),
    0x07: ("ENT_ACHE", 0, "direct"),
    0x0A: ("ENT_ACHE", 1, "direct"),
    0x0D: ("ENT_DEELER", 0, "direct"),
    0x0E: ("ENT_DEELER", 1, "direct"),
    0x10: ("ENT_BAGOBAGO", 1, "direct (B2 Bago Bago)"),
    0x11: ("ENT_OCTOROK", 1, "direct (Blue Octorok)"),
    0x12: ("ENT_OCTOROK", 1, "direct (Blue Octorok)"),
    0x14: ("ENT_TEKTITE", 0, "direct"),
    0x15: ("ENT_GIROBOKKU", 0, "direct"),
    0x16: ("ENT_LEEVER", 0, "direct"),
    0x17: ("ENT_BOON", 0, "direct"),
    0x18: ("ENT_ZORA", 0, "direct"),
    0x19: ("ENT_ARULOWDER", 0, "direct"),
    0x1A: ("ENT_LIZALFOS", 1, "direct (Red)"),
    0x1B: ("ENT_LIZALFOS", 0, "direct (Orange)"),
    0x1C: ("ENT_LIZALFOS", 2, "direct (Blue)"),
    0x1D: ("ENT_LIZALFOS", 1, "stand-in (Rock->Red)"),
}

GB_MAP_B4A: dict[int, tuple[str, int, str]] = {
    0x03: ("ENT_MYU", 0, "direct"),
    0x04: ("ENT_BOT", 0, "direct"),
    0x06: ("ENT_BUBBLE", 0, "direct"),
    0x07: ("ENT_MOA", 0, "direct"),
    0x0A: ("ENT_MOA", 1, "stand-in (Ra->Moa)"),
    0x0C: ("ENT_WOSU", 0, "direct"),
    0x0D: ("ENT_BUBBLE", 0, "stand-in (DripCol->Bubble)"),
    0x0E: ("ENT_BUBBLE", 1, "direct"),
    0x10: ("ENT_BAGOBAGO", 0, "direct"),
    0x11: ("ENT_BOT", 1, "stand-in (Rope->Red Bot)"),
    0x12: ("ENT_BOT", 1, "stand-in (Rope->Red Bot)"),
    0x18: ("ENT_KNUCKLE_ORG", 0, "direct"),
    0x19: ("ENT_KNUCKLE_RED", 0, "direct"),
    0x1A: ("ENT_KNUCKLE_BLU", 0, "direct"),
    0x1C: ("ENT_MOA", 1, "stand-in (Mau->Moa)"),
    0x1D: ("ENT_WIZROBE", 0, "direct"),
    0x1E: ("ENT_KNUCKLE_RED", 0, "stand-in (Guma->Red Knuckle)"),
    0x1F: ("ENT_STALFOS", 0, "direct"),
    0x20: ("ENT_HORSEHEAD", 0, "boss"),
    0x21: ("ENT_HELMETHEAD", 0, "boss (P2)"),
    0x21 + 0x100: ("ENT_GOOMA", 0, "boss (P5)"),
    0x23: ("ENT_STALFOS", 1, "direct"),
}

GB_MAP_B4B: dict[int, tuple[str, int, str]] = {
    0x03: ("ENT_MYU", 0, "direct"),
    0x04: ("ENT_BOT", 0, "direct"),
    0x06: ("ENT_BUBBLE", 0, "direct"),
    0x07: ("ENT_MOA", 0, "direct"),
    0x0A: ("ENT_REBONACK", 0, "dismounted phase"),
    0x0C: ("ENT_WOSU", 0, "direct"),
    0x0D: ("ENT_BUBBLE", 0, "stand-in (DripCol->Bubble)"),
    0x0E: ("ENT_BUBBLE", 1, "direct"),
    0x0F: ("ENT_BAGOBAGO", 0, "mis-mapped (NES $0F in 4B is Ra!)"),
    0x11: ("ENT_BOT", 1, "stand-in (Rope->Red Bot)"),
    0x12: ("ENT_BOT", 1, "stand-in (Rope->Red Bot)"),
    0x18: ("ENT_KNUCKLE_ORG", 0, "direct"),
    0x19: ("ENT_KNUCKLE_RED", 0, "direct"),
    0x1A: ("ENT_KNUCKLE_BLU", 0, "direct"),
    0x1C: ("ENT_MOA", 1, "stand-in (Mau->Moa)"),
    0x1D: ("ENT_WIZROBE", 0, "direct"),
    0x1E: ("ENT_KNUCKLE_BLU", 0, "stand-in (Doomknocker->Blue Knuckle)"),
    0x1F: ("ENT_STALFOS", 0, "direct"),
    0x20: ("ENT_REBONACK", 0, "boss"),
    0x21: ("ENT_BARBA", 0, "boss"),
    0x22: ("ENT_CAROCK", 0, "boss"),
    0x23: ("ENT_STALFOS", 1, "direct"),
}

GB_MAP_B5: dict[int, tuple[str, int, str]] = {
    0x03: ("ENT_MYU", 0, "direct"),
    0x04: ("ENT_BOT", 0, "direct"),
    0x06: ("ENT_MOA", 1, "direct (GP Moa)"),
    0x07: ("ENT_ACHE", 0, "direct"),
    0x0A: ("ENT_ACHE", 1, "direct"),
    0x10: ("ENT_BAGOBAGO", 0, "direct"),
    0x11: ("ENT_BOT", 1, "stand-in (Fire Rope->Red Bot)"),
    0x12: ("ENT_BOT", 1, "stand-in (Fire Rope->Red Bot)"),
    0x14: ("ENT_BUBBLE", 0, "direct"),
    0x15: ("ENT_BUBBLE", 1, "direct"),
    0x16: ("ENT_MOA", 1, "stand-in (Ra->Moa)"),
    0x17: ("ENT_BUBBLE", 0, "stand-in (Big Bubble->Bubble)"),
    0x18: ("ENT_FOKKA", 0, "direct"),
    0x19: ("ENT_FOKKA", 1, "direct"),
    0x1A: ("ENT_FOKKA", 2, "direct"),
    0x1D: ("ENT_FOKKA", 2, "stand-in (Fokkeru->Blue Fokka)"),
    0x1E: ("ENT_BOT", 1, "stand-in (Giant Bot->Red Bot)"),
    0x22: ("ENT_THUNDERBIRD", 0, "boss"),
    0x23: ("ENT_DARK_LINK", 0, "boss"),
}


BATTLE_ENT_ORDER = [
    "ENT_MOBLIN",
    "ENT_OCTOROK",
    "ENT_DEELER",
    "ENT_GELDARM",
    "ENT_MEGMAT",
    "ENT_MOA",
    "ENT_DAIRA",
    "ENT_GORIYA",
    "ENT_BAGOBAGO",
    "ENT_MYU",
    "ENT_TEKTITE",
    "ENT_LEEVER",
    "ENT_ARULOWDER",
    "ENT_ZORA",
    "ENT_GIROBOKKU",
    "ENT_BOON",
    "ENT_LIZALFOS",
]


@dataclass
class NesEnemyStats:
    nes_id: int
    name: str
    hp: int
    xp: int
    dmg_l1_nes: int
    dmg_l1_gb: int
    dmg_code: int
    steal_xp: bool
    steal_amt: int
    fire_only: bool
    imm_beam_fire: bool
    imm_thunder: bool


@dataclass
class GbEnemyStats:
    ent: str
    param: int
    hp: int
    xp: int
    dmg_l1: int


@dataclass
class ComparisonRow:
    world: str
    nes: NesEnemyStats
    gb: GbEnemyStats
    mapping_note: str

    @property
    def hp_match(self) -> bool:
        return self.nes.hp == self.gb.hp

    @property
    def xp_match(self) -> bool:
        return self.nes.xp == self.gb.xp

    @property
    def dmg_match(self) -> bool:
        return self.nes.dmg_l1_gb == self.gb.dmg_l1

    @property
    def all_match(self) -> bool:
        return self.hp_match and self.xp_match and self.dmg_match


def load_nes_global_tables() -> tuple[list[int], list[int], list[list[int]]]:
    """Read Bank 7 Attack Power, XP-code->XP, and Damage-code->HP tables from roms/z2.nes."""
    atk_power = [nes_z2.rdb(7, 0xE66D + i) for i in range(8)]
    xp_table = [
        nes_z2.rdb(7, 0xDDC0 + i) | (nes_z2.rdb(7, 0xDDDC + i) << 8)
        for i in range(16)
    ]
    dmg_matrix = [
        [nes_z2.rdb(7, 0xE2AF + dc * 8 + lv) for lv in range(8)]
        for dc in range(8)
    ]
    return atk_power, xp_table, dmg_matrix


def read_nes_bank_stats(
    bank: int,
    base: int,
    names: dict[int, str],
    xp_table: list[int],
    dmg_matrix: list[list[int]],
) -> dict[int, NesEnemyStats]:
    """Read all active enemy stats for a NES bank/table base directly from roms/z2.nes."""
    out: dict[int, NesEnemyStats] = {}
    for key, name in names.items():
        nes_id = key & 0xFF
        hp = nes_z2.rdb(bank, base + 0x21 + nes_id)
        attr = nes_z2.rdb(bank, base + 0xD5 + nes_id)
        vuln = nes_z2.rdb(bank, base + 0xF9 + nes_id)
        other = nes_z2.rdb(bank, base + 0x141 + nes_id)

        # Runtime overrides in NES code (read directly from ROM bytes)
        if bank == 4 and key == 0x21 and base == 0x9400:
            # 4:$BC7E -> $BC76 (Y=0 Helmethead): HP, Attr, Vuln
            hp = nes_z2.rdb(4, 0xBC76)
            attr = nes_z2.rdb(4, 0xBC78)
            vuln = nes_z2.rdb(4, 0xBC7A)
        elif bank == 4 and key == 0x121 and base == 0x9400:
            # 4:$BC7E -> $BC76 (Y=1 Gooma): HP, Attr, Vuln
            hp = nes_z2.rdb(4, 0xBC77)
            attr = nes_z2.rdb(4, 0xBC79)
            vuln = nes_z2.rdb(4, 0xBC7B)
        elif bank == 4 and key == 0x0A and base == 0xA900:
            # 4:$B030: Rebonack dismounted knight hardcoded HP ($30 = 48)
            hp = nes_z2.rdb(4, 0xB031)
        elif bank == 5 and key == 0x23:
            # 5:$979A: Dark Link hardcoded 8-hit counter ($08 = 8)
            hp = nes_z2.rdb(5, 0x979B)
        elif bank in (1, 2, 4) and nes_id == 0x10 and base == 0x9400:
            # 7:$D7CE: Bago Bago dynamic spawn hardcoded 3 HP
            hp = nes_z2.rdb(7, 0xD7CF)

        xp_code = attr & 0x0F
        dc = vuln & 0x0F
        if dc >= 8:
            dc = 7
        dmg_nes = dmg_matrix[dc][0]
        steal_xp = bool(attr & 0x10)
        steal_amt = (20 if nes_id == 0x06 else 10) if steal_xp else 0

        out[key] = NesEnemyStats(
            nes_id=nes_id,
            name=name,
            hp=hp,
            xp=xp_table[xp_code],
            dmg_l1_nes=dmg_nes,
            dmg_l1_gb=(dmg_nes + 1) // 2 if dmg_nes == 255 else dmg_nes // 2,
            dmg_code=dc,
            steal_xp=steal_xp,
            steal_amt=steal_amt,
            fire_only=bool(attr & 0x20),
            imm_beam_fire=bool(vuln & 0x20),
            imm_thunder=bool(other & 0x80),
        )
    return out


def parse_gb_tables() -> tuple[
    list[int],
    list[int],
    dict[tuple[str, int], GbEnemyStats],
]:
    """Parse GB AtkPowerTable, LifeDefenseTable, and enemy HP/XP/Damage from src/."""
    world_txt = (ROOT / "src" / "world_data.asm").read_text(encoding="utf-8")
    m_atk = re.search(r"AtkPowerTable::\s*db\s*([^\r\n]+)", world_txt)
    m_def = re.search(r"LifeDefenseTable::\s*db\s*([^\r\n]+)", world_txt)
    assert m_atk and m_def, "Could not locate AtkPowerTable / LifeDefenseTable in src/world_data.asm"
    gb_atk = [int(x.strip()) for x in m_atk.group(1).split(",")]
    gb_def = [int(x.strip()) for x in m_def.group(1).split(",")]

    enemies_txt = (ROOT / "src" / "enemies.asm").read_text(encoding="utf-8")

    # Parse BattleEnemyHpTable (17 rows x 2 params)
    hp_block = re.search(
        r"BattleEnemyHpTable:\s*\r?\n((?:\s*db\s+[^\r\n]+\r?\n)+)",
        enemies_txt,
    )
    assert hp_block, "Could not parse BattleEnemyHpTable"
    battle_hp: dict[tuple[str, int], int] = {}
    hp_rows = re.findall(r"^\s*db\s+(\d+)\s*,\s*(\d+)", hp_block.group(1), re.M)
    assert len(hp_rows) == len(BATTLE_ENT_ORDER)
    for ent, (p0, p1) in zip(BATTLE_ENT_ORDER, hp_rows):
        battle_hp[(ent, 0)] = int(p0)
        battle_hp[(ent, 1)] = int(p1)
    # Special branches in GetBattleEnemyHpBanked (src/enemies.asm ~L7837-7861)
    battle_hp[("ENT_MOBLIN", 2)] = 18
    battle_hp[("ENT_MOBLIN", 3)] = 2
    battle_hp[("ENT_LIZALFOS", 2)] = 48

    # Parse BattleEnemyXpTable (17 rows x 2 params)
    xp_block = re.search(
        r"BattleEnemyXpTable:\s*\r?\n((?:\s*db\s+[^\r\n]+\r?\n)+)",
        enemies_txt,
    )
    assert xp_block, "Could not parse BattleEnemyXpTable"
    battle_xp: dict[tuple[str, int], int] = {}
    xp_rows = re.findall(r"^\s*db\s+(\d+)\s*,\s*(\d+)", xp_block.group(1), re.M)
    assert len(xp_rows) == len(BATTLE_ENT_ORDER)
    for ent, (p0, p1) in zip(BATTLE_ENT_ORDER, xp_rows):
        battle_xp[(ent, 0)] = int(p0)
        battle_xp[(ent, 1)] = int(p1)
    battle_xp[("ENT_MOBLIN", 2)] = battle_xp[("ENT_MOBLIN", 1)]
    battle_xp[("ENT_MOBLIN", 3)] = 0
    battle_xp[("ENT_LIZALFOS", 2)] = battle_xp[("ENT_LIZALFOS", 1)]

    # Non-battle HP from SetActorInitialStats (src/enemies.asm:828-975)
    nonbattle_hp: dict[tuple[str, int], int] = {
        ("ENT_BOT", 0): 4,
        ("ENT_BOT", 1): 8,
        ("ENT_LOWDER", 0): 4,
        ("ENT_STALFOS", 0): 8,
        ("ENT_STALFOS", 1): 14,
        ("ENT_KNUCKLE_ORG", 0): 16,
        ("ENT_KNUCKLE_RED", 0): 24,
        ("ENT_KNUCKLE_BLU", 0): 40,
        ("ENT_HORSEHEAD", 0): 32,
        ("ENT_HELMETHEAD", 0): 48,
        ("ENT_REBONACK", 0): 72,
        ("ENT_CAROCK", 0): 16,
        ("ENT_GOOMA", 0): 144,
        ("ENT_BARBA", 0): 192,
        ("ENT_FOKKA", 0): 20,
        ("ENT_FOKKA", 1): 20,
        ("ENT_FOKKA", 2): 20,
        ("ENT_WIZROBE", 0): 14,
        ("ENT_THUNDERBIRD", 0): 192,
        ("ENT_DARK_LINK", 0): 8,
        ("ENT_BUBBLE", 0): 250,
        ("ENT_BUBBLE", 1): 250,
        ("ENT_ACHE", 0): 4,
        ("ENT_ACHE", 1): 8,
        ("ENT_WOSU", 0): 6,
    }

    # Non-battle XP from .bossDeathDone and DamageCurActorByB.notBossKill
    nonbattle_xp: dict[tuple[str, int], int] = {
        ("ENT_BOT", 0): 2,
        ("ENT_BOT", 1): 3,
        ("ENT_LOWDER", 0): 3,
        ("ENT_STALFOS", 0): 30,
        ("ENT_STALFOS", 1): 50,
        ("ENT_KNUCKLE_ORG", 0): 50,
        ("ENT_KNUCKLE_RED", 0): 100,
        ("ENT_KNUCKLE_BLU", 0): 150,
        ("ENT_HORSEHEAD", 0): 50,
        ("ENT_HELMETHEAD", 0): 200,
        ("ENT_REBONACK", 0): 300,
        ("ENT_CAROCK", 0): 300,
        ("ENT_GOOMA", 0): 500,
        ("ENT_BARBA", 0): 700,
        ("ENT_FOKKA", 0): 200,
        ("ENT_FOKKA", 1): 200,
        ("ENT_FOKKA", 2): 200,
        ("ENT_WIZROBE", 0): 100,
        ("ENT_THUNDERBIRD", 0): 1000,
        ("ENT_DARK_LINK", 0): 0,
        ("ENT_BUBBLE", 0): 50,
        ("ENT_BUBBLE", 1): 50,
        ("ENT_ACHE", 0): 3,
        ("ENT_ACHE", 1): 10,
        ("ENT_WOSU", 0): 0,
    }

    # Contact damage from CheckEnemyHitsLink (src/enemies.asm:4267-4308)
    def contact_dmg(ent: str) -> int:
        if ent in ("ENT_BUBBLE", "ENT_BOT", "ENT_LOWDER"):
            return 6
        if ent == "ENT_HORSEHEAD":
            return 16
        return 10

    gb_stats: dict[tuple[str, int], GbEnemyStats] = {}
    for k, hp in {**battle_hp, **nonbattle_hp}.items():
        ent, param = k
        xp = battle_xp[k] if k in battle_xp else nonbattle_xp[k]
        gb_stats[k] = GbEnemyStats(ent=ent, param=param, hp=hp, xp=xp, dmg_l1=contact_dmg(ent))
    return gb_atk, gb_def, gb_stats


def build_comparisons(
    xp_table: list[int],
    dmg_matrix: list[list[int]],
    gb_stats: dict[tuple[str, int], GbEnemyStats],
) -> list[ComparisonRow]:
    configs = [
        ("Bank 1: West Hyrule / Death Mountain", 1, 0x9400, NES_NAMES_B1, GB_MAP_B1),
        ("Bank 2: East Hyrule / Maze Island", 2, 0x9400, NES_NAMES_B2, GB_MAP_B2),
        ("Bank 4A: Palaces 1, 2, 5", 4, 0x9400, NES_NAMES_B4A, GB_MAP_B4A),
        ("Bank 4B: Palaces 3, 4, 6", 4, 0xA900, NES_NAMES_B4B, GB_MAP_B4B),
        ("Bank 5: Great Palace", 5, 0x9400, NES_NAMES_B5, GB_MAP_B5),
    ]
    rows: list[ComparisonRow] = []
    for world_name, bank, base, names, gb_map in configs:
        nes_table = read_nes_bank_stats(bank, base, names, xp_table, dmg_matrix)
        for key, nes in nes_table.items():
            ent, param, note = gb_map[key]
            gb = gb_stats[(ent, param)]
            rows.append(ComparisonRow(world=world_name, nes=nes, gb=gb, mapping_note=note))
    return rows


def mismatch_severity(row: ComparisonRow) -> tuple[float, str]:
    """Score mismatch severity for ranking (higher = more severe)."""
    if row.all_match:
        return (0.0, "")
    nes_d = max(1, row.nes.dmg_l1_gb)
    dmg_ratio = abs(nes_d - row.gb.dmg_l1) / nes_d
    hp_ratio = abs(row.nes.hp - row.gb.hp) / max(1, row.nes.hp)
    xp_ratio = abs(row.nes.xp - row.gb.xp) / max(1, row.nes.xp) if (row.nes.xp or row.gb.xp) else 0.0
    stand_in_penalty = 0.5 if "stand-in" in row.mapping_note or "mis-mapped" in row.mapping_note else 0.0
    score = dmg_ratio * 3.0 + hp_ratio * 2.0 + xp_ratio * 1.5 + stand_in_penalty
    reasons = []
    if not row.dmg_match:
        reasons.append(f"DMG {row.gb.dmg_l1} vs {row.nes.dmg_l1_gb} (NES {row.nes.dmg_l1_nes})")
    if not row.hp_match:
        reasons.append(f"HP {row.gb.hp} vs {row.nes.hp}")
    if not row.xp_match:
        reasons.append(f"XP {row.gb.xp} vs {row.nes.xp}")
    return (score, "; ".join(reasons))


def format_markdown(
    nes_atk: list[int],
    gb_atk: list[int],
    rows: list[ComparisonRow],
) -> str:
    lines: list[str] = []
    lines.append("## Scale & Global Constants")
    lines.append(f"- **NES Attack Power (Lv 1–8, `7:$E66D`):** `{nes_atk}`")
    lines.append(f"- **GB Attack Power (`AtkPowerTable`):** `{gb_atk}` -> **Match: {'YES' if nes_atk == gb_atk else 'NO'}**")
    lines.append("- **HP & XP Scale:** `1:1`")
    lines.append("- **Link Max HP & Contact Damage Scale:** `1:2` (`GB = NES // 2`; NES = 32/container, GB = 16/container)")
    lines.append("")

    worlds: list[str] = []
    for r in rows:
        if r.world not in worlds:
            worlds.append(r.world)

    total = len(rows)
    exact = sum(1 for r in rows if r.all_match)
    lines.append(f"**Summary:** {exact}/{total} exact matches across all 5 worlds ({total - exact} mismatches).")
    lines.append("")

    for w in worlds:
        lines.append(f"### {w}")
        lines.append("| NES ID | Enemy | GB Entity | NES HP | GB HP | NES XP | GB XP | NES Dmg (L1 / GB) | GB Dmg | Match |")
        lines.append("| --- | --- | --- | --: | --: | --: | --: | --: | --: | :---: |")
        for r in rows:
            if r.world != w:
                continue
            gb_label = f"`{r.gb.ent}({r.gb.param})`"
            if r.mapping_note not in ("direct", "boss"):
                gb_label += f" ({r.mapping_note})"
            m = "YES" if r.all_match else "NO"
            lines.append(
                f"| `${r.nes.nes_id:02X}` | {r.nes.name} | {gb_label} "
                f"| {r.nes.hp} | {r.gb.hp} | {r.nes.xp} | {r.gb.xp} "
                f"| {r.nes.dmg_l1_nes} / {r.nes.dmg_l1_gb} | {r.gb.dmg_l1} | {m} |"
            )
        lines.append("")

    mismatches = [(mismatch_severity(r), r) for r in rows if not r.all_match]
    mismatches.sort(key=lambda item: item[0][0], reverse=True)
    lines.append("## Ranked Mismatches (Highest Impact First)")
    lines.append("| Rank | World | Enemy | GB Entity | Differences |")
    lines.append("| --: | --- | --- | --- | --- |")
    for idx, ((_score, reason), r) in enumerate(mismatches, start=1):
        lines.append(f"| {idx} | {r.world} | {r.nes.name} (`${r.nes.nes_id:02X}`) | `{r.gb.ent}({r.gb.param})` | {reason} |")
    lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify GB enemy HP/XP/damage against roms/z2.nes.")
    parser.add_argument("--markdown", action="store_true", help="Print full Markdown tables.")
    args = parser.parse_args()

    nes_atk, xp_table, dmg_matrix = load_nes_global_tables()
    gb_atk, _gb_def, gb_stats = parse_gb_tables()
    rows = build_comparisons(xp_table, dmg_matrix, gb_stats)

    if args.markdown:
        print(format_markdown(nes_atk, gb_atk, rows))
    else:
        total = len(rows)
        exact = sum(1 for r in rows if r.all_match)
        hp_ok = sum(1 for r in rows if r.hp_match)
        xp_ok = sum(1 for r in rows if r.xp_match)
        dmg_ok = sum(1 for r in rows if r.dmg_match)
        print(f"NES vs GB Combat Stat Oracle ({total} entries):")
        print(f"  Exact all-stat matches : {exact}/{total}")
        print(f"  HP matches             : {hp_ok}/{total}")
        print(f"  XP matches             : {xp_ok}/{total}")
        print(f"  Damage (L1) matches    : {dmg_ok}/{total}")
        print("Run with --markdown for full per-world tables and ranked mismatches.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
