"""Compare linked DMG sound data to a fresh import from the user's NES ROM."""
from pathlib import Path
import re
import struct
import sys

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / "tools"))
from import_z2_audio import AUDIO_BANK, build_sfx_data
from verify_rom import parse_sym


def audit():
    rom = (root / "build/z2gb.gb").read_bytes()
    symbols = parse_sym()
    constants = (root / "src/include/constants.inc").read_text()
    ids = {int(i): name for name, i in re.findall(r"def (SFX_\w+)\s+equ (\d+)", constants) if int(i)}
    callers = set()
    for path in (root / "src").glob("*.asm"):
        callers.update(re.findall(r"^\s*ld a, (SFX_\w+)", path.read_text(encoding="utf8"), re.M))

    def offset(label):
        bank, address = symbols[label]
        assert bank == AUDIO_BANK, label
        return (bank - 1) * 0x4000 + address

    table = offset("SfxTable")
    priority = offset("SfxPrioTable")
    effects = build_sfx_data()
    assert len(ids) == len(effects) and priority == table + 6 * len(effects)
    formats = {"CH1_SWEEP": (0, "<H"), "CH4_SWEEP": (1, "B"),
               "CH1_RICH": (2, "<HB"), "CH4_ENV": (3, "BB")}
    for i, effect in enumerate(effects):
        name = effect["name"]
        assert ids[i + 1] == name and name in callers, name
        label = "SfxData_" + name
        kind, fmt = formats[effect["kind"]]
        frames = effect["frames"]
        header = struct.pack("<BBBBH", kind, effect.get("duty", 0), effect["env"],
                             len(frames), symbols[label][1])
        assert rom[table + 6*i:table + 6*i + 6] == header, name
        assert rom[priority + i] == effect["prio"], name
        assert (effect["prio"] == 0) == (name == "SFX_LOW_HP"), name
        pairs = [f if isinstance(f, tuple) else (f, effect["env"]) for f in frames]
        assert any(v & 0xf0 and (kind & 1 or p & 0x7ff) for p, v in pairs), name
        data = b"".join(struct.pack(fmt, *pair[:1 if kind < 2 else 2]) for pair in pairs)
        start = offset(label)
        assert rom[start:start + len(data)] == data, name
        print(f"{i+1:2} {name:20} {effect['kind']:10} {len(frames):3} frames")
    print(f"Verified {len(effects)} linked effects")


if __name__ == "__main__":
    audit()
