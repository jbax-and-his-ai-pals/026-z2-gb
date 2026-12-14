"""Shared clean-room USA PRG0 Zelda II (roms/z2.nes) decoder & oracle module.

Single source of truth for:
- ROM verification (size + SHA-256)
- Bank 7 6502 side-view area decoder ($C568/$C755/$C89D)
- Locked door ($0758) & elevator ($0757) capture
- Bank 1..5 enemy list ($7000-relative) & connectivity decoding
"""
from __future__ import annotations

import hashlib
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ROM_PATH = ROOT / "roms" / "z2.nes"
EXPECTED_SIZE = 262160
EXPECTED_SHA256 = "ad8c0fbcf092bf84b48e69fd3964eea4ed91bfe62abc352943d537979782680c"


def load_rom() -> bytes:
    if not ROM_PATH.exists():
        raise FileNotFoundError(f"Missing {ROM_PATH}")
    data = ROM_PATH.read_bytes()
    if len(data) != EXPECTED_SIZE:
        raise ValueError(f"Unexpected {ROM_PATH} size {len(data)} != {EXPECTED_SIZE}")
    digest = hashlib.sha256(data).hexdigest()
    if digest != EXPECTED_SHA256:
        raise ValueError(f"Unexpected {ROM_PATH} SHA-256 {digest} != {EXPECTED_SHA256}")
    return data


ROM = load_rom()


def prg_off(bank: int, addr: int) -> int:
    base = 0xC000 if bank == 7 else 0x8000
    return 16 + bank * 0x4000 + (addr - base)


def rdb(bank: int, addr: int) -> int:
    return ROM[prg_off(bank, addr)]


def rdw(bank: int, addr: int) -> int:
    o = prg_off(bank, addr)
    return ROM[o] | (ROM[o + 1] << 8)


@dataclass
class NesArea:
    width: int
    b2: int
    grid: list[list[int]]
    items: list[tuple[int, int, int]]
    locked_doors: list[int]
    elevators: list[int]


def decode_nes_area_ex(
    bank: int, ptr: int, world_type: int = 0, full_backdrop: bool = False
) -> NesArea:
    """Run NES Bank 7 area decoder ($C755/$C89D, or full $C568..$C5FB backdrop)."""
    mem = bytearray(65536)
    mem[0x8000:0xC000] = ROM[prg_off(bank, 0x8000) : prg_off(bank, 0xC000)]
    mem[0xC000:0x10000] = ROM[prg_off(7, 0xC000) : prg_off(7, 0x10000)]
    mem[0x00D4] = ptr & 0xFF
    mem[0x00D5] = ptr >> 8
    mem[0x0707] = world_type

    locked_doors: list[int] = []
    elevators: list[int] = []

    def watch_write(addr: int, val: int) -> None:
        mem[addr] = val
        if addr == 0x0758 and val != 0:
            col = ((val & 0xF0) >> 4) * 16 + (val & 0x0F)
            if col not in locked_doors:
                locked_doors.append(col)
        elif addr == 0x0757 and val != 0:
            col = ((val & 0xF0) >> 4) * 16 + (val & 0x0F)
            if col not in elevators:
                elevators.append(col)

    def run_6502(start_pc: int, stop_pc: int = 0xFFFF) -> None:
        a = x = y = 0
        sp = 0xFF
        c = z = n = 0
        steps = 0

        def nz(v: int) -> int:
            nonlocal z, n
            v &= 0xFF
            z = int(v == 0)
            n = int((v & 0x80) != 0)
            return v

        def push(v: int) -> None:
            nonlocal sp
            mem[0x0100 + sp] = v & 0xFF
            sp = (sp - 1) & 0xFF

        def pop() -> int:
            nonlocal sp
            sp = (sp + 1) & 0xFF
            return mem[0x0100 + sp]

        def r16(addr: int) -> int:
            return mem[addr] | (mem[(addr + 1) & 0xFFFF] << 8)

        push(0xFF)
        push(0xFF)
        pc = start_pc
        while pc != 0 and pc != stop_pc:
            steps += 1
            if steps > 500000:
                raise RuntimeError(f"Infinite loop in NES decoder at ${pc:04X}")
            op = mem[pc]
            pc += 1
            if op in (0xEA, 0xD8):
                pass
            elif op == 0x18:
                c = 0
            elif op == 0x38:
                c = 1
            elif op == 0x48:
                push(a)
            elif op == 0x68:
                a = nz(pop())
            elif op == 0xAA:
                x = nz(a)
            elif op == 0x8A:
                a = nz(x)
            elif op == 0xA8:
                y = nz(a)
            elif op == 0x98:
                a = nz(y)
            elif op == 0xE8:
                x = nz(x + 1)
            elif op == 0xCA:
                x = nz(x - 1)
            elif op == 0xC8:
                y = nz(y + 1)
            elif op == 0x88:
                y = nz(y - 1)
            elif op == 0xA9:
                a = nz(mem[pc]); pc += 1
            elif op == 0xA2:
                x = nz(mem[pc]); pc += 1
            elif op == 0xA0:
                y = nz(mem[pc]); pc += 1
            elif op == 0xA5:
                a = nz(mem[mem[pc]]); pc += 1
            elif op == 0xA6:
                x = nz(mem[mem[pc]]); pc += 1
            elif op == 0xA4:
                y = nz(mem[mem[pc]]); pc += 1
            elif op == 0xB5:
                a = nz(mem[(mem[pc] + x) & 0xFF]); pc += 1
            elif op == 0xAD:
                addr = r16(pc); pc += 2; a = nz(mem[addr])
            elif op == 0xAE:
                addr = r16(pc); pc += 2; x = nz(mem[addr])
            elif op == 0xAC:
                addr = r16(pc); pc += 2; y = nz(mem[addr])
            elif op == 0xBD:
                addr = (r16(pc) + x) & 0xFFFF; pc += 2; a = nz(mem[addr])
            elif op == 0xB9:
                addr = (r16(pc) + y) & 0xFFFF; pc += 2; a = nz(mem[addr])
            elif op == 0xBE:
                addr = (r16(pc) + y) & 0xFFFF; pc += 2; x = nz(mem[addr])
            elif op == 0xB1:
                zp = mem[pc]; pc += 1; addr = (r16(zp) + y) & 0xFFFF; a = nz(mem[addr])
            elif op == 0x85:
                watch_write(mem[pc], a); pc += 1
            elif op == 0x86:
                watch_write(mem[pc], x); pc += 1
            elif op == 0x84:
                watch_write(mem[pc], y); pc += 1
            elif op == 0x95:
                watch_write((mem[pc] + x) & 0xFF, a); pc += 1
            elif op == 0x8D:
                addr = r16(pc); pc += 2; watch_write(addr, a)
            elif op == 0x8E:
                addr = r16(pc); pc += 2; watch_write(addr, x)
            elif op == 0x8C:
                addr = r16(pc); pc += 2; watch_write(addr, y)
            elif op == 0x9D:
                addr = (r16(pc) + x) & 0xFFFF; pc += 2; watch_write(addr, a)
            elif op == 0x99:
                addr = (r16(pc) + y) & 0xFFFF; pc += 2; watch_write(addr, a)
            elif op == 0x91:
                zp = mem[pc]; pc += 1; addr = (r16(zp) + y) & 0xFFFF; watch_write(addr, a)
            elif op == 0xE6:
                zp = mem[pc]; pc += 1; watch_write(zp, nz(mem[zp] + 1))
            elif op == 0xC6:
                zp = mem[pc]; pc += 1; watch_write(zp, nz(mem[zp] - 1))
            elif op == 0xEE:
                addr = r16(pc); pc += 2; watch_write(addr, nz(mem[addr] + 1))
            elif op == 0xCE:
                addr = r16(pc); pc += 2; watch_write(addr, nz(mem[addr] - 1))
            elif op == 0x29:
                a = nz(a & mem[pc]); pc += 1
            elif op == 0x25:
                a = nz(a & mem[mem[pc]]); pc += 1
            elif op == 0x2D:
                addr = r16(pc); pc += 2; a = nz(a & mem[addr])
            elif op == 0x3D:
                addr = (r16(pc) + x) & 0xFFFF; pc += 2; a = nz(a & mem[addr])
            elif op == 0x09:
                a = nz(a | mem[pc]); pc += 1
            elif op == 0x05:
                a = nz(a | mem[mem[pc]]); pc += 1
            elif op == 0x0D:
                addr = r16(pc); pc += 2; a = nz(a | mem[addr])
            elif op == 0x49:
                a = nz(a ^ mem[pc]); pc += 1
            elif op == 0x0A:
                c = (a >> 7) & 1; a = nz(a << 1)
            elif op == 0x4A:
                c = a & 1; a = nz(a >> 1)
            elif op == 0x2A:
                nc = (a >> 7) & 1; a = nz((a << 1) | c); c = nc
            elif op == 0x6A:
                nc = a & 1; a = nz((a >> 1) | (c << 7)); c = nc
            elif op == 0x4E:
                addr = r16(pc); pc += 2; v = mem[addr]; c = v & 1; watch_write(addr, nz(v >> 1))
            elif op == 0x76:
                zp = (mem[pc] + x) & 0xFF; pc += 1; v = mem[zp]; nc = v & 1
                watch_write(zp, nz((v >> 1) | (c << 7))); c = nc
            elif op == 0x69:
                v = a + mem[pc] + c; pc += 1; c = int(v > 255); a = nz(v)
            elif op == 0x65:
                v = a + mem[mem[pc]] + c; pc += 1; c = int(v > 255); a = nz(v)
            elif op == 0x6D:
                addr = r16(pc); pc += 2; v = a + mem[addr] + c; c = int(v > 255); a = nz(v)
            elif op == 0xE9:
                v = a - mem[pc] - (1 - c); pc += 1; c = int(v >= 0); a = nz(v)
            elif op == 0xE5:
                v = a - mem[mem[pc]] - (1 - c); pc += 1; c = int(v >= 0); a = nz(v)
            elif op == 0xC9:
                m = mem[pc]; pc += 1; c = int(a >= m); nz(a - m)
            elif op == 0xC5:
                m = mem[mem[pc]]; pc += 1; c = int(a >= m); nz(a - m)
            elif op == 0xCD:
                addr = r16(pc); pc += 2; m = mem[addr]; c = int(a >= m); nz(a - m)
            elif op == 0xD1:
                zp = mem[pc]; pc += 1; m = mem[(r16(zp) + y) & 0xFFFF]; c = int(a >= m); nz(a - m)
            elif op == 0xE0:
                m = mem[pc]; pc += 1; c = int(x >= m); nz(x - m)
            elif op == 0xC0:
                m = mem[pc]; pc += 1; c = int(y >= m); nz(y - m)
            elif op == 0xCC:
                addr = r16(pc); pc += 2; m = mem[addr]; c = int(y >= m); nz(y - m)
            elif op in (0x10, 0x30, 0x50, 0x70, 0x90, 0xB0, 0xD0, 0xF0):
                boff = mem[pc]; pc += 1
                if boff >= 128:
                    boff -= 256
                take = {0x10: not n, 0x30: n, 0x50: True, 0x70: False, 0x90: not c, 0xB0: c, 0xD0: not z, 0xF0: z}[op]
                if take:
                    pc = (pc + boff) & 0xFFFF
            elif op == 0x4C:
                pc = r16(pc)
            elif op == 0x6C:
                pc = r16(r16(pc))
            elif op == 0x20:
                tgt = r16(pc); ret = (pc + 1) & 0xFFFF
                if tgt == 0xC2A6:
                    a = nz(1)
                    pc = (ret + 1) & 0xFFFF
                else:
                    push(ret >> 8); push(ret & 0xFF); pc = tgt
            elif op == 0x60:
                lo = pop(); hi = pop(); pc = ((hi << 8) | lo) + 1; pc &= 0xFFFF
            else:
                raise RuntimeError(f"Unsupported 6502 op 0x{op:02X} at ${pc-1:04X}")

    if full_backdrop:
        for a in range(0x6000, 0x6340):
            mem[a] = 0x40
        run_6502(0xC568, 0xC5FB)
    else:
        run_6502(0xC755)
        run_6502(0xC89D)

    width = (((mem[ptr + 1] & 0x60) >> 5) + 1) * 16
    grid = [[0] * 64 for _ in range(13)]
    for scr, base in enumerate((0x6000, 0x60D0, 0x61A0, 0x6270)):
        for r in range(13):
            for c_i in range(16):
                grid[r][scr * 16 + c_i] = mem[base + r * 16 + c_i]
    items: list[tuple[int, int, int]] = []
    for slot in range(6):
        if mem[0xB6 + slot]:
            items.append(
                (
                    mem[0x3C + slot] * 16 + (mem[0x4E + slot] >> 4),
                    (mem[0x2A + slot] - 0x20) >> 4,
                    mem[0xAF + slot],
                )
            )
    return NesArea(
        width=width,
        b2=mem[ptr + 2],
        grid=grid,
        items=items,
        locked_doors=locked_doors,
        elevators=elevators,
    )


def decode_nes_area(
    bank: int, ptr: int, world_type: int = 0, full_backdrop: bool = False
) -> tuple[int, int, list[list[int]], list[tuple[int, int, int]]]:
    res = decode_nes_area_ex(bank, ptr, world_type=world_type, full_backdrop=full_backdrop)
    return res.width, res.b2, res.grid, res.items


def decode_enemy_list(bank: int, eptr_base: int, area_idx: int) -> list[tuple[int, int, int, int, int]]:
    """Decode raw NES enemy/object entries using the $7000-relative pointer formula.

    Returns list of (nes_id, x_col, y_row, raw_b0, raw_b1).
    """
    eptr = rdw(bank, eptr_base + area_idx * 2)
    eaddr = 0x88A0 + (eptr - 0x7000)
    elen = rdb(bank, eaddr)
    if elen == 0 or (elen % 2) == 0:
        raise ValueError(f"Invalid NES enemy list len={elen} at bank={bank} area={area_idx} eptr=${eptr:04X}")
    entries: list[tuple[int, int, int, int, int]] = []
    pos = 1
    while pos + 1 < elen:
        b0 = rdb(bank, eaddr + pos)
        b1 = rdb(bank, eaddr + pos + 1)
        pos += 2
        nes_id = b1 & 0x3F
        x_col = ((b1 >> 6) & 3) * 16 + (b0 & 0x0F)
        y_row = (b0 >> 4) & 0x0F
        entries.append((nes_id, x_col, y_row, b0, b1))
    return entries


def decode_palace_conn(
    bank: int, conn_base: int, r0: int, cnt: int, is_p1: bool = False
) -> list[list[tuple[int, int]]]:
    """Decode [L, D, U, R] connectivity for a palace's rooms, returning [(room_or_FF, scr), ...]."""
    out: list[list[tuple[int, int]]] = []
    for i in range(cnt):
        area_idx = r0 + i
        row: list[tuple[int, int]] = []
        for di in range(4):
            b = rdb(bank, conn_base + area_idx * 4 + di)
            tgt = (b >> 2) - r0
            # Note: Palace 1 Room 4 Up == $00 genuinely connects up to Room 0 screen 2
            p1_r4_up = is_p1 and i == 4 and di == 2 and b == 0
            if b == 0xFC or (di in (1, 2) and b == 0 and not p1_r4_up) or tgt < 0 or tgt >= cnt:
                row.append((0xFF, 0))
            else:
                row.append((tgt, b & 3))
        out.append(row)
    return out


def capture_bank6_sfx(addr: int, val: int, max_frames: int = 120) -> list[dict]:
    """Run NES Bank 6 audio engine (6:$9000) frame-by-frame to capture exact APU SFX writes.

    Simulates NES Pulse 1 ($4000-$4003), Pulse 2 ($4004-$4007), and Noise ($400C-$400F),
    including hardware sweep ($4001/$4005) and envelope decay/constant volume.
    """
    mem = bytearray(65536)
    mem[0x8000:0xC000] = ROM[prg_off(6, 0x8000) : prg_off(6, 0xC000)]
    mem[0xC000:0x10000] = ROM[prg_off(7, 0xC000) : prg_off(7, 0xC000)]

    # Track NES APU channel state across frames
    apu = {
        "p1": {"ctrl": 0x10, "sweep": 0, "timer": 0, "len": 0, "retrig": False, "sw_div": 0},
        "p2": {"ctrl": 0x10, "sweep": 0, "timer": 0, "len": 0, "retrig": False, "sw_div": 0},
        "ns": {"ctrl": 0x10, "mode_per": 0, "len": 0, "retrig": False},
    }

    def apu_write(a: int, v: int) -> None:
        mem[a] = v
        if a == 0x4000:
            apu["p1"]["ctrl"] = v
        elif a == 0x4001:
            apu["p1"]["sweep"] = v
            apu["p1"]["sw_div"] = ((v >> 4) & 7) + 1
        elif a == 0x4002:
            apu["p1"]["timer"] = (apu["p1"]["timer"] & 0x700) | v
        elif a == 0x4003:
            apu["p1"]["timer"] = (apu["p1"]["timer"] & 0x0FF) | ((v & 7) << 8)
            apu["p1"]["len"] = 1
            apu["p1"]["retrig"] = True
        elif a == 0x4004:
            apu["p2"]["ctrl"] = v
        elif a == 0x4005:
            apu["p2"]["sweep"] = v
            apu["p2"]["sw_div"] = ((v >> 4) & 7) + 1
        elif a == 0x4006:
            apu["p2"]["timer"] = (apu["p2"]["timer"] & 0x700) | v
        elif a == 0x4007:
            apu["p2"]["timer"] = (apu["p2"]["timer"] & 0x0FF) | ((v & 7) << 8)
            apu["p2"]["len"] = 1
            apu["p2"]["retrig"] = True
        elif a == 0x400C:
            apu["ns"]["ctrl"] = v
        elif a == 0x400E:
            apu["ns"]["mode_per"] = v
        elif a == 0x400F:
            apu["ns"]["len"] = 1
            apu["ns"]["retrig"] = True

    def step_sweep(ch: dict, is_p1: bool) -> None:
        sw = ch["sweep"]
        if (sw & 0x80) == 0:
            return
        shift = sw & 7
        if shift == 0:
            return
        ch["sw_div"] -= 1
        if ch["sw_div"] <= 0:
            ch["sw_div"] = ((sw >> 4) & 7) + 1
            t = ch["timer"]
            delta = t >> shift
            if sw & 0x08:  # negate
                t -= delta + (1 if is_p1 else 0)
            else:
                t += delta
            if t < 8 or t > 0x7FF:
                ch["len"] = 0
            else:
                ch["timer"] = t

    a = x = y = 0
    sp = 0xFF
    c = z = n = 0

    def nz(v: int) -> int:
        nonlocal z, n
        v &= 0xFF
        z = int(v == 0)
        n = int((v & 0x80) != 0)
        return v

    def push(v: int) -> None:
        nonlocal sp
        mem[0x0100 + sp] = v & 0xFF
        sp = (sp - 1) & 0xFF

    def pop() -> int:
        nonlocal sp
        sp = (sp + 1) & 0xFF
        return mem[0x0100 + sp]

    def r16(p: int) -> int:
        return mem[p] | (mem[(p + 1) & 0xFFFF] << 8)

    def wr(p: int, v: int) -> None:
        v &= 0xFF
        if 0x4000 <= p <= 0x4017:
            apu_write(p, v)
        else:
            mem[p] = v

    def run_frame() -> None:
        nonlocal a, x, y, sp, c, z, n
        sp = 0xFF
        push(0xFF)
        push(0xFF)
        pc = 0x9000
        steps = 0
        while pc != 0:
            steps += 1
            if steps > 100000:
                raise RuntimeError(f"Infinite loop in Bank 6 at ${pc:04X}")
            op = mem[pc]; pc += 1
            if op in (0xEA, 0xD8, 0x58, 0x78): pass
            elif op == 0x18: c = 0
            elif op == 0x38: c = 1
            elif op == 0x48: push(a)
            elif op == 0x68: a = nz(pop())
            elif op == 0x08: push(0x20 | (n << 7) | (z << 1) | c)
            elif op == 0x28: fl = pop(); n = (fl >> 7) & 1; z = (fl >> 1) & 1; c = fl & 1
            elif op == 0xAA: x = nz(a)
            elif op == 0x8A: a = nz(x)
            elif op == 0xA8: y = nz(a)
            elif op == 0x98: a = nz(y)
            elif op == 0x9A: sp = x
            elif op == 0xBA: x = nz(sp)
            elif op == 0xE8: x = nz(x + 1)
            elif op == 0xCA: x = nz(x - 1)
            elif op == 0xC8: y = nz(y + 1)
            elif op == 0x88: y = nz(y - 1)
            elif op == 0xA9: a = nz(mem[pc]); pc += 1
            elif op == 0xA2: x = nz(mem[pc]); pc += 1
            elif op == 0xA0: y = nz(mem[pc]); pc += 1
            elif op == 0xA5: a = nz(mem[mem[pc]]); pc += 1
            elif op == 0xB5: a = nz(mem[(mem[pc] + x) & 0xFF]); pc += 1
            elif op == 0xA6: x = nz(mem[mem[pc]]); pc += 1
            elif op == 0xB6: x = nz(mem[(mem[pc] + y) & 0xFF]); pc += 1
            elif op == 0xA4: y = nz(mem[mem[pc]]); pc += 1
            elif op == 0xB4: y = nz(mem[(mem[pc] + x) & 0xFF]); pc += 1
            elif op == 0xAD: p = r16(pc); pc += 2; a = nz(mem[p])
            elif op == 0xAE: p = r16(pc); pc += 2; x = nz(mem[p])
            elif op == 0xAC: p = r16(pc); pc += 2; y = nz(mem[p])
            elif op == 0xBD: p = (r16(pc) + x) & 0xFFFF; pc += 2; a = nz(mem[p])
            elif op == 0xB9: p = (r16(pc) + y) & 0xFFFF; pc += 2; a = nz(mem[p])
            elif op == 0xBE: p = (r16(pc) + y) & 0xFFFF; pc += 2; x = nz(mem[p])
            elif op == 0xBC: p = (r16(pc) + x) & 0xFFFF; pc += 2; y = nz(mem[p])
            elif op == 0xB1: zp = mem[pc]; pc += 1; p = (r16(zp) + y) & 0xFFFF; a = nz(mem[p])
            elif op == 0x85: wr(mem[pc], a); pc += 1
            elif op == 0x95: wr((mem[pc] + x) & 0xFF, a); pc += 1
            elif op == 0x86: wr(mem[pc], x); pc += 1
            elif op == 0x96: wr((mem[pc] + y) & 0xFF, x); pc += 1
            elif op == 0x84: wr(mem[pc], y); pc += 1
            elif op == 0x94: wr((mem[pc] + x) & 0xFF, y); pc += 1
            elif op == 0x8D: p = r16(pc); pc += 2; wr(p, a)
            elif op == 0x8E: p = r16(pc); pc += 2; wr(p, x)
            elif op == 0x8C: p = r16(pc); pc += 2; wr(p, y)
            elif op == 0x9D: p = (r16(pc) + x) & 0xFFFF; pc += 2; wr(p, a)
            elif op == 0x99: p = (r16(pc) + y) & 0xFFFF; pc += 2; wr(p, a)
            elif op == 0x91: zp = mem[pc]; pc += 1; p = (r16(zp) + y) & 0xFFFF; wr(p, a)
            elif op == 0xE6: zp = mem[pc]; pc += 1; wr(zp, nz(mem[zp] + 1))
            elif op == 0xF6: zp = (mem[pc] + x) & 0xFF; pc += 1; wr(zp, nz(mem[zp] + 1))
            elif op == 0xC6: zp = mem[pc]; pc += 1; wr(zp, nz(mem[zp] - 1))
            elif op == 0xD6: zp = (mem[pc] + x) & 0xFF; pc += 1; wr(zp, nz(mem[zp] - 1))
            elif op == 0xEE: p = r16(pc); pc += 2; wr(p, nz(mem[p] + 1))
            elif op == 0xFE: p = (r16(pc) + x) & 0xFFFF; pc += 2; wr(p, nz(mem[p] + 1))
            elif op == 0xCE: p = r16(pc); pc += 2; wr(p, nz(mem[p] - 1))
            elif op == 0xDE: p = (r16(pc) + x) & 0xFFFF; pc += 2; wr(p, nz(mem[p] - 1))
            elif op == 0x29: a = nz(a & mem[pc]); pc += 1
            elif op == 0x25: a = nz(a & mem[mem[pc]]); pc += 1
            elif op == 0x2D: p = r16(pc); pc += 2; a = nz(a & mem[p])
            elif op == 0x3D: p = (r16(pc) + x) & 0xFFFF; pc += 2; a = nz(a & mem[p])
            elif op == 0x39: p = (r16(pc) + y) & 0xFFFF; pc += 2; a = nz(a & mem[p])
            elif op == 0x24: m = mem[mem[pc]]; pc += 1; z = int((a & m) == 0); n = (m >> 7) & 1
            elif op == 0x2C: p = r16(pc); pc += 2; m = mem[p]; z = int((a & m) == 0); n = (m >> 7) & 1
            elif op == 0x09: a = nz(a | mem[pc]); pc += 1
            elif op == 0x05: a = nz(a | mem[mem[pc]]); pc += 1
            elif op == 0x0D: p = r16(pc); pc += 2; a = nz(a | mem[p])
            elif op == 0x1D: p = (r16(pc) + x) & 0xFFFF; pc += 2; a = nz(a | mem[p])
            elif op == 0x49: a = nz(a ^ mem[pc]); pc += 1
            elif op == 0x45: a = nz(a ^ mem[mem[pc]]); pc += 1
            elif op == 0x4D: p = r16(pc); pc += 2; a = nz(a ^ mem[p])
            elif op == 0x0A: c = (a >> 7) & 1; a = nz(a << 1)
            elif op == 0x06: zp = mem[pc]; pc += 1; v = mem[zp]; c = (v >> 7) & 1; wr(zp, nz(v << 1))
            elif op == 0x0E: p = r16(pc); pc += 2; v = mem[p]; c = (v >> 7) & 1; wr(p, nz(v << 1))
            elif op == 0x4A: c = a & 1; a = nz(a >> 1)
            elif op == 0x46: zp = mem[pc]; pc += 1; v = mem[zp]; c = v & 1; wr(zp, nz(v >> 1))
            elif op == 0x4E: p = r16(pc); pc += 2; v = mem[p]; c = v & 1; wr(p, nz(v >> 1))
            elif op == 0x2A: nc = (a >> 7) & 1; a = nz((a << 1) | c); c = nc
            elif op == 0x26: zp = mem[pc]; pc += 1; v = mem[zp]; nc = (v >> 7) & 1; wr(zp, nz((v << 1) | c)); c = nc
            elif op == 0x6A: nc = a & 1; a = nz((a >> 1) | (c << 7)); c = nc
            elif op == 0x66: zp = mem[pc]; pc += 1; v = mem[zp]; nc = v & 1; wr(zp, nz((v >> 1) | (c << 7))); c = nc
            elif op == 0x6E: p = r16(pc); pc += 2; v = mem[p]; nc = v & 1; wr(p, nz((v >> 1) | (c << 7))); c = nc
            elif op == 0x69: v = a + mem[pc] + c; pc += 1; c = int(v > 255); a = nz(v)
            elif op == 0x65: v = a + mem[mem[pc]] + c; pc += 1; c = int(v > 255); a = nz(v)
            elif op == 0x6D: p = r16(pc); pc += 2; v = a + mem[p] + c; c = int(v > 255); a = nz(v)
            elif op == 0x7D: p = (r16(pc) + x) & 0xFFFF; pc += 2; v = a + mem[p] + c; c = int(v > 255); a = nz(v)
            elif op == 0x79: p = (r16(pc) + y) & 0xFFFF; pc += 2; v = a + mem[p] + c; c = int(v > 255); a = nz(v)
            elif op == 0xE9: v = a - mem[pc] - (1 - c); pc += 1; c = int(v >= 0); a = nz(v)
            elif op == 0xE5: v = a - mem[mem[pc]] - (1 - c); pc += 1; c = int(v >= 0); a = nz(v)
            elif op == 0xED: p = r16(pc); pc += 2; v = a - mem[p] - (1 - c); c = int(v >= 0); a = nz(v)
            elif op == 0xC9: m = mem[pc]; pc += 1; c = int(a >= m); nz(a - m)
            elif op == 0xC5: m = mem[mem[pc]]; pc += 1; c = int(a >= m); nz(a - m)
            elif op == 0xCD: p = r16(pc); pc += 2; m = mem[p]; c = int(a >= m); nz(a - m)
            elif op == 0xDD: p = (r16(pc) + x) & 0xFFFF; pc += 2; m = mem[p]; c = int(a >= m); nz(a - m)
            elif op == 0xD9: p = (r16(pc) + y) & 0xFFFF; pc += 2; m = mem[p]; c = int(a >= m); nz(a - m)
            elif op == 0xD1: zp = mem[pc]; pc += 1; m = mem[(r16(zp) + y) & 0xFFFF]; c = int(a >= m); nz(a - m)
            elif op == 0xE0: m = mem[pc]; pc += 1; c = int(x >= m); nz(x - m)
            elif op == 0xE4: m = mem[mem[pc]]; pc += 1; c = int(x >= m); nz(x - m)
            elif op == 0xEC: p = r16(pc); pc += 2; m = mem[p]; c = int(x >= m); nz(x - m)
            elif op == 0xC0: m = mem[pc]; pc += 1; c = int(y >= m); nz(y - m)
            elif op == 0xC4: m = mem[mem[pc]]; pc += 1; c = int(y >= m); nz(y - m)
            elif op == 0xCC: p = r16(pc); pc += 2; m = mem[p]; c = int(y >= m); nz(y - m)
            elif op in (0x10, 0x30, 0x50, 0x70, 0x90, 0xB0, 0xD0, 0xF0):
                boff = mem[pc]; pc += 1
                if boff >= 128: boff -= 256
                take = {0x10: not n, 0x30: n, 0x50: True, 0x70: False, 0x90: not c, 0xB0: c, 0xD0: not z, 0xF0: z}[op]
                if take: pc = (pc + boff) & 0xFFFF
            elif op == 0x4C: pc = r16(pc)
            elif op == 0x6C: pc = r16(r16(pc))
            elif op == 0x20:
                tgt = r16(pc); ret = (pc + 1) & 0xFFFF
                push(ret >> 8); push(ret & 0xFF); pc = tgt
            elif op == 0x60:
                lo = pop(); hi = pop(); pc = ((hi << 8) | lo) + 1; pc &= 0xFFFF
            else:
                raise RuntimeError(f"Unsupported 6502 op 0x{op:02X} at ${pc-1:04X}")

    mem[addr] = val
    frames: list[dict] = []
    quiet = 0
    for _ in range(max_frames):
        apu["p1"]["retrig"] = False
        apu["p2"]["retrig"] = False
        apu["ns"]["retrig"] = False
        run_frame()
        p1_pre_timer = apu["p1"]["timer"]
        p2_pre_timer = apu["p2"]["timer"]
        # Step hardware sweep twice per 60Hz frame (~120Hz sweep clock)
        step_sweep(apu["p1"], True)
        step_sweep(apu["p1"], True)
        step_sweep(apu["p2"], False)
        step_sweep(apu["p2"], False)

        p1_vol = apu["p1"]["ctrl"] & 0x0F if apu["p1"]["len"] > 0 else 0
        p2_vol = apu["p2"]["ctrl"] & 0x0F if apu["p2"]["len"] > 0 else 0
        ns_vol = apu["ns"]["ctrl"] & 0x0F if apu["ns"]["len"] > 0 else 0
        if (apu["p1"]["ctrl"] & 0x10) == 0 and apu["p1"]["len"] > 0:
            p1_vol = max(1, p1_vol)
        if (apu["ns"]["ctrl"] & 0x10) == 0 and apu["ns"]["len"] > 0:
            ns_vol = max(1, ns_vol)

        sfx_busy = any(mem[0x07DF + k] != 0 for k in range(0x21))
        frames.append({
            "p1": (apu["p1"]["ctrl"] >> 6, p1_vol, apu["p1"]["timer"], apu["p1"]["retrig"]),
            "p2": (apu["p2"]["ctrl"] >> 6, p2_vol, apu["p2"]["timer"], apu["p2"]["retrig"]),
            "p1_pre": (apu["p1"]["ctrl"] >> 6, p1_vol, p1_pre_timer, apu["p1"]["retrig"], apu["p1"]["sweep"]),
            "p2_pre": (apu["p2"]["ctrl"] >> 6, p2_vol, p2_pre_timer, apu["p2"]["retrig"], apu["p2"]["sweep"]),
            "ns": (ns_vol, apu["ns"]["mode_per"], apu["ns"]["retrig"]),
            "busy": sfx_busy,
        })
        if not sfx_busy and p1_vol == 0 and p2_vol == 0 and ns_vol == 0:
            quiet += 1
            if quiet >= 3:
                break
        else:
            quiet = 0
    return frames

