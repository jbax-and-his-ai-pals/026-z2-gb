"""Generate 10 valid 8,192-byte SameBoy SRAM checkpoint saves in play/checkpoints/."""

from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "play" / "checkpoints"

SRAM_SIZE = 8192
SLOT_SIZE = 128
MAGIC_0 = 0x5A
MAGIC_1 = 0x33
PAYLOAD_SIZE = 77  # wSramEnd - wSramStart


def build_slot(
    atk: int = 1,
    mag: int = 1,
    life: int = 1,
    hp: int = 64,
    max_hp: int = 64,
    mp: int = 64,
    max_mp: int = 64,
    xp: int = 0,
    keys: int = 0,
    lives: int = 3,
    spells: int = 0,
    has_candle: int = 0,
    p1_clear: int = 0,
    ow_x: int = 23,
    ow_y: int = 22,
    ow_world: int = 0,
    has_hammer: int = 0,
    broken_boulders: int = 0,
    has_downthrust: int = 0,
    has_upthrust: int = 0,
    key_items: int = 0,
    palaces_cleared: int = 0,
    containers_found: int = 0,
    dolls_found: int = 0,
    town_flags: int = 0,
) -> bytes:
    # Build exact 60-byte struct matching src/sram.asm wSramStart..wSramEnd
    payload = bytearray()
    payload += struct.pack(
        "<BBBBBBBHBBBBBBBBBBBBHBBBH",
        atk,
        mag,
        life,
        hp,
        max_hp,
        mp,
        max_mp,
        xp,
        keys,
        lives,
        spells,
        has_candle,
        p1_clear,
        ow_x,
        ow_y,
        ow_world,
        has_hammer,
        broken_boulders,
        has_downthrust,
        has_upthrust,
        key_items,
        palaces_cleared,
        containers_found,
        dolls_found,
        town_flags,
    )
    payload += bytes(24)  # wUnlockedDoors (24)
    payload += bytes(24)  # wCollectedItems (24)
    payload += bytes(1)   # wUniqueBagsFound (1)
    assert len(payload) == PAYLOAD_SIZE, f"Expected {PAYLOAD_SIZE} bytes, got {len(payload)}"

    chk = (sum(payload) & 0xFF) ^ 0xA5
    slot = bytearray([MAGIC_0, MAGIC_1]) + payload + bytearray([chk])
    slot += bytes(SLOT_SIZE - len(slot))
    return bytes(slot)


def write_save(filename: str, slot0: bytes) -> None:
    buf = bytearray(SRAM_SIZE)
    buf[0:SLOT_SIZE] = slot0
    out_path = OUT_DIR / filename
    out_path.write_bytes(buf)

    # Self-verify
    raw = out_path.read_bytes()
    assert len(raw) == SRAM_SIZE
    assert raw[0] == MAGIC_0 and raw[1] == MAGIC_1
    expected_chk = (sum(raw[2 : 2 + PAYLOAD_SIZE]) & 0xFF) ^ 0xA5
    assert raw[2 + PAYLOAD_SIZE] == expected_chk


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    checkpoints = [
        ("01_rauru.sav", dict(atk=1, mag=1, life=1, ow_x=46, ow_y=24, ow_world=0)),
        ("02_parapa_palace.sav", dict(atk=2, mag=2, life=2, hp=64, max_hp=64, mp=64, max_mp=64, spells=0x01, ow_x=62, ow_y=2, ow_world=0)),
        ("03_ruto_saria_mido.sav", dict(atk=3, mag=3, life=3, hp=80, max_hp=80, mp=80, max_mp=80, spells=0x0F, has_candle=1, p1_clear=1, palaces_cleared=0x01, containers_found=0x11, has_downthrust=1, ow_x=60, ow_y=45, ow_world=0)),
        ("04_death_mountain.sav", dict(atk=4, mag=4, life=4, hp=80, max_hp=80, mp=80, max_mp=80, spells=0x0F, has_candle=1, p1_clear=1, palaces_cleared=0x01, containers_found=0x11, has_downthrust=1, has_hammer=1, ow_x=10, ow_y=34, ow_world=1)),
        ("05_palace2_midoro.sav", dict(atk=4, mag=4, life=4, hp=96, max_hp=96, mp=80, max_mp=80, spells=0x0F, has_candle=1, p1_clear=1, palaces_cleared=0x01, containers_found=0x13, has_downthrust=1, has_hammer=1, ow_x=11, ow_y=34, ow_world=0)),
        ("06_palace3_island.sav", dict(atk=5, mag=5, life=5, hp=96, max_hp=96, mp=96, max_mp=96, spells=0x0F, has_candle=1, p1_clear=1, palaces_cleared=0x03, containers_found=0x33, has_downthrust=1, has_hammer=1, key_items=0x01, ow_x=57, ow_y=68, ow_world=0)),
        ("07_east_hyrule_raft.sav", dict(atk=5, mag=5, life=5, hp=96, max_hp=96, mp=96, max_mp=96, spells=0x0F, has_candle=1, p1_clear=1, palaces_cleared=0x07, containers_found=0x33, has_downthrust=1, has_hammer=1, key_items=0x03, ow_x=61, ow_y=67, ow_world=0)),
        ("08_palace4_maze.sav", dict(atk=6, mag=6, life=6, hp=112, max_hp=112, mp=112, max_mp=112, spells=0x3F, has_candle=1, p1_clear=1, palaces_cleared=0x07, containers_found=0x77, has_downthrust=1, has_upthrust=1, has_hammer=1, key_items=0x03, ow_x=60, ow_y=28, ow_world=3)),
        ("09_palace5_6_kasuto.sav", dict(atk=7, mag=7, life=7, hp=112, max_hp=112, mp=112, max_mp=112, spells=0xFF, has_candle=1, p1_clear=1, palaces_cleared=0x1F, containers_found=0x77, has_downthrust=1, has_upthrust=1, has_hammer=1, key_items=0x37, ow_x=57, ow_y=48, ow_world=2)),
        ("10_great_palace.sav", dict(atk=8, mag=8, life=8, hp=128, max_hp=128, mp=128, max_mp=128, lives=5, spells=0xFF, has_candle=1, p1_clear=1, palaces_cleared=0x3F, containers_found=0xFF, dolls_found=0x0F, has_downthrust=1, has_upthrust=1, has_hammer=1, key_items=0x3F, ow_x=29, ow_y=39, ow_world=2)),
    ]
    for fname, kw in checkpoints:
        write_save(fname, build_slot(**kw))
    print(f"Wrote & verified {len(checkpoints)} checkpoint saves in {OUT_DIR}")


if __name__ == "__main__":
    main()
