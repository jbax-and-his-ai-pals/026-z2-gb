"""Extracts Zelda II NES music and SFX data from roms/z2.nes (PRG Bank 6)
and generates src/include/audio.inc and src/audio_data.asm for Game Boy DMG.
"""
import math
from pathlib import Path
import nes_z2

ROOT = Path(__file__).resolve().parent.parent
ROM_PATH = ROOT / "roms" / "z2.nes"
INC_OUT = ROOT / "src" / "include" / "audio.inc"
DATA_OUT = ROOT / "src" / "audio_data.asm"

ROM = ROM_PATH.read_bytes()
B6 = ROM[16 + 6 * 0x4000 : 16 + 7 * 0x4000]

NES_CPU_HZ = 1789773.0
AUDIO_BANK = 4


def rd(addr: int) -> int:
    return B6[addr - 0x8000]


def nes_period_to_gb(t_nes: int, oct_shift: int = 0) -> int:
    """Convert NES pulse period T to GB 11-bit period P (also valid for GB Wave CH3)."""
    if t_nes == 0:
        return 0
    freq = NES_CPU_HZ / (16.0 * (t_nes + 1))
    if oct_shift < 0:
        freq /= float(1 << (-oct_shift))
    elif oct_shift > 0:
        freq *= float(1 << oct_shift)
    while freq < 65.0:
        freq *= 2.0
    p = round(2048.0 - 131072.0 / freq)
    return max(0, min(2047, p))


def nes_noise_to_gb(nes_400e: int) -> int:
    """Approximate NES $400E noise period/mode to GB rAUD4POLY byte."""
    nes_periods = [4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068]
    idx = nes_400e & 0x0F
    short_mode = (nes_400e & 0x80) != 0
    target_hz = NES_CPU_HZ / nes_periods[idx]

    best_poly = 0x52
    best_err = 1e18
    for s in range(14):
        for r in range(8):
            div = 0.5 if r == 0 else float(r)
            gb_hz = 524288.0 / (div * (2 ** (s + 1)))
            err = abs(gb_hz - target_hz) / target_hz
            if err < best_err:
                best_err = err
                best_poly = (s << 4) | (0x08 if short_mode else 0x00) | r
    return best_poly


# Unified GB note period table: 0=unused, 1=Rest (0), 2+=11-bit GB periods
period_map: dict[int, int] = {0: 1}
gb_periods: list[int] = [0, 0]


def get_note_id(t_nes: int, oct_shift: int = 0) -> int:
    if t_nes == 0:
        return 1
    p_gb = nes_period_to_gb(t_nes, oct_shift)
    if p_gb not in period_map:
        period_map[p_gb] = len(gb_periods)
        gb_periods.append(p_gb)
    return period_map[p_gb]


DRUM_PRESETS: list[tuple[int, int]] = [
    (0x00, 0x00),  # 0: unused
    (0x00, 0x00),  # 1: rest
    (0x71, nes_noise_to_gb(0x0A)),  # 2: Engine 2 crisp snare ($400C=$17, $400E=$0A)
    (0x61, nes_noise_to_gb(0x06)),  # 3: Engine 1 snare
    (0x61, nes_noise_to_gb(0x08)),  # 4: Engine 1 soft/kick thump
]


def map_eng1_env(env_ofs: int) -> tuple[int, int]:
    if env_ofs == 0x18:
        return (0x40, 0xB3)
    if env_ofs == 0x30:
        return (0x80, 0xA2)
    return (0x80, 0xC6)


def read_eng1_period(idx: int) -> int:
    return ((rd(0x808F + idx) & 7) << 8) | rd(0x8090 + idx)


def read_eng2_period(idx: int) -> int:
    return ((rd(0x918F + idx) & 7) << 8) | rd(0x9190 + idx)


def decode_eng1_section(hdr_addr: int, p2_override: tuple[int, int] | None = None, p1_override: tuple[int, int] | None = None) -> dict:
    tb = rd(hdr_addr + 0)
    ptr = rd(hdr_addr + 1) | (rd(hdr_addr + 2) << 8)
    tri_ofs = rd(hdr_addr + 3)
    p1_ofs = rd(hdr_addr + 4)
    noi_ofs = rd(hdr_addr + 5)
    p2_env_ofs = rd(hdr_addr + 6)
    p1_env_ofs = rd(hdr_addr + 7)

    p2_events: list[tuple[int, int]] = []
    pos = ptr
    dur = 8
    total_frames = 0
    while True:
        b = rd(pos)
        pos += 1
        if b == 0:
            break
        if b & 0x80:
            dur = rd(0x8084 + tb + (b & 0x0F))
            continue
        n_idx = b if b == 2 else (b + 4)
        note_id = get_note_id(read_eng1_period(n_idx))
        p2_events.append((note_id, dur))
        total_frames += dur

    def decode_melodic(start_ofs: int) -> list[tuple[int, int]]:
        if start_ofs == 0:
            return []
        ev: list[tuple[int, int]] = []
        p = ptr + start_ofs
        d = 8
        elapsed = 0
        while elapsed < total_frames:
            b = rd(p)
            p += 1
            if b == 0:
                break
            if b & 0x80:
                d = rd(0x8084 + tb + (b & 0x0F))
                continue
            n_idx = b if b == 2 else (b + 4)
            note_id = get_note_id(read_eng1_period(n_idx))
            step = min(d, total_frames - elapsed)
            ev.append((note_id, step))
            elapsed += step
        return ev

    def decode_noise(start_ofs: int) -> list[tuple[int, int]]:
        if start_ofs == 0:
            return []
        ev: list[tuple[int, int]] = []
        p = ptr + start_ofs
        d = 8
        elapsed = 0
        while elapsed < total_frames:
            b = rd(p)
            p += 1
            if b == 0:
                p = ptr + start_ofs
                if not ev:
                    break
                continue
            if b & 0x80:
                d = rd(0x8084 + tb + (b & 0x0F))
                continue
            drum_id = 1 if b == 2 else (3 if b == 0x0A else 4)
            step = min(d, total_frames - elapsed)
            ev.append((drum_id, step))
            elapsed += step
        return ev

    p2_duty, p2_env = p2_override if p2_override else map_eng1_env(p2_env_ofs)
    p1_duty, p1_env = p1_override if p1_override else map_eng1_env(p1_env_ofs)
    return {
        "ch2_duty": p2_duty,
        "ch2_env": p2_env,
        "ch1_duty": p1_duty,
        "ch1_env": p1_env,
        "flags": 0,
        "ch2": p2_events,
        "ch1": decode_melodic(p1_ofs),
        "ch3": decode_melodic(tri_ofs),
        "ch4": decode_noise(noi_ofs),
    }


def decode_eng2_section(hdr_addr: int, vibrato: bool) -> dict:
    tb = rd(hdr_addr + 0)
    ptr = rd(hdr_addr + 1) | (rd(hdr_addr + 2) << 8)
    tri_ofs = rd(hdr_addr + 3)
    p1_ofs = rd(hdr_addr + 4)
    noi_ofs = rd(hdr_addr + 5)

    def unpack_eng2_byte(b: int) -> tuple[int, int]:
        dur_idx = ((b & 1) << 2) | (b >> 6)
        dur = rd(0x914D + tb + dur_idx)
        note_bits = b & 0x3E
        return note_bits, dur

    p2_events: list[tuple[int, int]] = []
    pos = ptr
    total_frames = 0
    while True:
        b = rd(pos)
        pos += 1
        if b == 0:
            break
        note_bits, dur = unpack_eng2_byte(b)
        note_id = get_note_id(read_eng2_period(note_bits))
        p2_events.append((note_id, dur))
        total_frames += dur

    def decode_melodic(start_ofs: int) -> list[tuple[int, int]]:
        if start_ofs == 0:
            return []
        ev: list[tuple[int, int]] = []
        p = ptr + start_ofs
        elapsed = 0
        while elapsed < total_frames:
            b = rd(p)
            p += 1
            if b == 0:
                break
            note_bits, dur = unpack_eng2_byte(b)
            note_id = get_note_id(read_eng2_period(note_bits))
            step = min(dur, total_frames - elapsed)
            ev.append((note_id, step))
            elapsed += step
        return ev

    def decode_noise(start_ofs: int) -> list[tuple[int, int]]:
        if start_ofs == 0:
            return []
        ev: list[tuple[int, int]] = []
        p = ptr + start_ofs
        elapsed = 0
        while elapsed < total_frames:
            b = rd(p)
            p += 1
            if b == 0:
                p = ptr + start_ofs
                if not ev:
                    break
                continue
            note_bits, dur = unpack_eng2_byte(b)
            drum_id = 1 if note_bits == 0 else 2
            step = min(dur, total_frames - elapsed)
            ev.append((drum_id, step))
            elapsed += step
        return ev

    return {
        "ch2_duty": 0x80,
        "ch2_env": 0x95,
        "ch1_duty": 0x40,
        "ch1_env": 0x74,
        "flags": 1 if vibrato else 0,
        "ch2": p2_events,
        "ch1": decode_melodic(p1_ofs),
        "ch3": decode_melodic(tri_ofs),
        "ch4": decode_noise(noi_ofs),
    }


def collect_table_songs(base_addr: int, bit: int) -> list[int]:
    start_idx = rd(base_addr - 1 + bit + 1)
    if start_idx == 0:
        return []
    hdrs: list[int] = []
    pos = start_idx
    while True:
        h = rd(base_addr + pos)
        if h == 0:
            break
        hdrs.append(base_addr + h)
        pos += 1
    return hdrs


# Song catalog: (const_name, table_base, is_eng1, bit, loop_idx, next_song_const)
SONG_DEFS = [
    ("SONG_TITLE",         0x84DA, True,  0, 0xFF, "SONG_TITLE_MAIN"),
    ("SONG_TITLE_MAIN",    0x84DA, True,  1, 0,    "SONG_NONE"),
    ("SONG_AREA0_INTRO",   0xA000, False, 0, 0xFF, "SONG_OVERWORLD"),
    ("SONG_OVERWORLD",     0xA000, False, 1, 0,    "SONG_NONE"),
    ("SONG_BATTLE",        0xA000, False, 2, 0,    "SONG_NONE"),
    ("SONG_GAMEOVER",      0xA000, False, 4, 0xFF, "SONG_NONE"),
    ("SONG_TOWN_INTRO",    0xA3CA, False, 0, 0xFF, "SONG_TOWN"),
    ("SONG_TOWN",          0xA3CA, False, 1, 0,    "SONG_NONE"),
    ("SONG_TOWN_INTERIOR", 0xA3CA, False, 2, 0,    "SONG_NONE"),
    ("SONG_TOWN_ITEM",     0xA3CA, False, 4, 0xFF, "SONG_TOWN"),
    ("SONG_PALACE_INTRO",  0xA62F, False, 0, 0xFF, "SONG_PALACE"),
    ("SONG_PALACE",        0xA62F, False, 1, 0,    "SONG_NONE"),
    ("SONG_PALACE_BOSS",   0xA62F, False, 3, 0,    "SONG_NONE"),
    ("SONG_ITEM_GET",      0xA62F, False, 4, 0xFF, "SONG_PALACE"),
    ("SONG_TRIFORCE",      0xA62F, False, 6, 0xFF, "SONG_NONE"),
    ("SONG_GP_INTRO",      0xA936, False, 0, 0xFF, "SONG_GREAT_PALACE"),
    ("SONG_GREAT_PALACE",  0xA936, False, 1, 0,    "SONG_NONE"),
    ("SONG_GP_DARK_LINK",  0xA936, False, 2, 0,    "SONG_NONE"),
    ("SONG_GP_BOSS",       0xA936, False, 3, 0,    "SONG_NONE"),
    ("SONG_GP_TRIFORCE",   0xA936, False, 5, 0xFF, "SONG_NONE"),
    ("SONG_TRUE_ENDING",   0xA936, False, 6, 0xFF, "SONG_NONE"),
]


def capture_ch1_sfx(name: str, addr: int, val: int, prio: int, max_len: int = 64, use_p2: bool = False) -> dict:
    """Capture NES Bank 6 Pulse 1/2 SFX via 6502 runner and transcode to GB CH1_SWEEP."""
    raw = nes_z2.capture_bank6_sfx(addr, val, max_frames=max_len)
    key = "p2" if use_p2 else "p1"
    # Trim trailing silent frames
    last = len(raw) - 1
    while last > 0 and (raw[last][key][1] == 0 or raw[last][key][2] == 0):
        last -= 1
    active = raw[: last + 1]
    first_duty = 2
    first_vol = 12
    for f in active:
        d, v, t, _ = f[key]
        if v > 0 and t > 0:
            first_duty, first_vol = d, v
            break
    frames: list[int] = []
    prev_p = 0
    for idx, f in enumerate(active):
        _d, v, t, retrig = f[key]
        p = nes_period_to_gb(t) if (v > 0 and t > 0) else prev_p
        if idx > 0 and retrig:
            p |= 0x8000
        frames.append(p)
        prev_p = p & 0x7FFF
    if not frames:
        frames = [nes_period_to_gb(read_eng2_period(0x4E))]
    env = ((min(15, max(1, first_vol)) & 0x0F) << 4) | 0x02
    return {
        "name": name,
        "kind": "CH1_SWEEP",
        "duty": (first_duty & 3) << 6,
        "env": env,
        "prio": prio,
        "frames": frames,
    }


def capture_ch4_sfx(name: str, addr: int, val: int, prio: int, max_len: int = 32) -> dict:
    """Capture NES Bank 6 Noise SFX via 6502 runner and transcode to GB CH4_SWEEP."""
    raw = nes_z2.capture_bank6_sfx(addr, val, max_frames=max_len)
    last = len(raw) - 1
    while last > 0 and raw[last]["ns"][0] == 0:
        last -= 1
    active = raw[: last + 1]
    first_vol = 12
    for f in active:
        if f["ns"][0] > 0:
            first_vol = f["ns"][0]
            break
    frames = [nes_noise_to_gb(f["ns"][1] & 0x0F) for f in active] or [nes_noise_to_gb(0x0C)]
    env = ((min(15, max(1, first_vol)) & 0x0F) << 4) | 0x02
    return {"name": name, "kind": "CH4_SWEEP", "env": env, "prio": prio, "frames": frames}


def capture_ch4_env_sfx(name: str, addr: int, val: int, prio: int, max_len: int = 32) -> dict:
    """Capture NES Bank 6 Noise SFX with per-frame (poly, env) for DMG CH4_ENV."""
    raw = nes_z2.capture_bank6_sfx(addr, val, max_frames=max_len)
    last = len(raw) - 1
    while last > 0 and raw[last]["ns"][0] == 0:
        last -= 1
    active = raw[: last + 1]
    frames: list[tuple[int, int]] = []
    for f in active:
        vol, mode_per, _retrig = f["ns"]
        poly = nes_noise_to_gb(mode_per & 0x0F)
        env = (min(15, max(0, vol)) & 0x0F) << 4
        frames.append((poly, env))
    if not frames:
        frames = [(nes_noise_to_gb(0x0C), 0xC0)]
    return {"name": name, "kind": "CH4_ENV", "duty": 0, "env": 0, "prio": prio, "frames": frames}


def capture_ch1_rich_sfx(
    name: str,
    addr: int,
    val: int,
    prio: int,
    max_len: int = 64,
    gb_sweep: int = 0x00,
    use_p2: bool = False,
) -> dict:
    """Capture NES Bank 6 Pulse SFX with per-frame (period|retrig, vol|duty) for DMG CH1_RICH."""
    raw = nes_z2.capture_bank6_sfx(addr, val, max_frames=max_len)
    if gb_sweep != 0:
        key = "p2_pre" if use_p2 else "p1_pre"
    else:
        key = "p2" if use_p2 else "p1"
    last = len(raw) - 1
    while last > 0 and (raw[last][key][1] == 0 or raw[last][key][2] == 0):
        last -= 1
    active = raw[: last + 1]
    frames: list[tuple[int, int]] = []
    prev_p = 0
    prev_v = 0
    for idx, f in enumerate(active):
        d, v, t, retrig = f[key][:4]
        p = nes_period_to_gb(t) if (v > 0 and t > 0) else prev_p
        prev_p = p
        if v > 0 and (retrig or v != prev_v):
            p |= 0x8000
        prev_v = v
        packed_env_duty = ((min(15, max(0, v)) & 0x0F) << 4) | (d & 0x03)
        frames.append((p, packed_env_duty))
    if not frames:
        frames = [(nes_period_to_gb(read_eng2_period(0x4E)) | 0x8000, 0xC2)]
    return {"name": name, "kind": "CH1_RICH", "duty": gb_sweep, "env": 0, "prio": prio, "frames": frames}


def capture_dpcm_hurt_sfx(name: str, prio: int = 5) -> dict:
    """Decode NES Bank 7 DPCM sample #1 ($E9=$01 at $F300) and synthesize DMG CH1_RICH frames."""
    # Bank 6 DPCM table L917B/L917C indexed by Y = 1 << 1 = 2
    d_addr = 0xC000 + (rd(0x917B + 2) << 6)
    d_len = (rd(0x917C + 2) << 4) + 1
    off = nes_z2.prg_off(7, d_addr)
    raw = nes_z2.ROM[off : off + d_len]

    # Decode 1-bit LSB-first DPCM stream (+2 / -2 clamped 0..127, starting at 64)
    level = 64
    samples: list[float] = []
    for b in raw:
        for bit in range(8):
            level = min(127, level + 2) if ((b >> bit) & 1) else max(0, level - 2)
            samples.append(float(level - 64))

    rate = NES_CPU_HZ / 54.0
    n_slices = 4
    slice_stats: list[tuple[float, int]] = []
    for k in range(n_slices):
        a = k * len(samples) // n_slices
        b = (k + 1) * len(samples) // n_slices
        seg = samples[a:b]
        mean = sum(seg) / len(seg)
        seg = [x - mean for x in seg]
        rms = math.sqrt(sum(x * x for x in seg) / len(seg))
        best_hz = 250
        best_mag = -1.0
        for hz in range(100, 600, 5):
            re = sum(seg[n] * math.cos(2.0 * math.pi * hz * n / rate) for n in range(len(seg))) / len(seg)
            im = sum(seg[n] * math.sin(2.0 * math.pi * hz * n / rate) for n in range(len(seg))) / len(seg)
            mag = math.hypot(re, im)
            if mag > best_mag:
                best_mag = mag
                best_hz = hz
        slice_stats.append((rms, best_hz))

    max_rms = max(r for r, _ in slice_stats) or 1.0
    frames: list[tuple[int, int]] = []
    for rms, dom_hz in slice_stats:
        p_gb = max(0, min(2047, round(2048.0 - 131072.0 / dom_hz))) | 0x8000
        vol = max(6, min(15, round(15.0 * rms / max_rms)))
        packed_env_duty = (vol << 4) | 0
        frames.append((p_gb, packed_env_duty))

    return {"name": name, "kind": "CH1_RICH", "duty": 0x1D, "env": 0, "prio": prio, "frames": frames}


def jump_sfx() -> dict:
    """DMG addition. NES 0:$94F8..$952A has no cue, and $EF=$01 clears SFX."""
    # A short rising 25% pulse, with a soft tail for repeated pogo bounces.
    frames = [
        (round(2048 - 131072 / hz) | 0x8000, (vol << 4) | 1)
        for hz, vol in [(330, 6), (392, 6), (466, 5), (554, 4), (622, 3), (659, 2), (698, 1)]
    ]
    return dict(name="SFX_JUMP", kind="CH1_RICH", duty=0, env=0, prio=2, frames=frames)


def low_hp_sfx() -> dict:
    # 6:$93AE writes $96 to $4000 (constant volume, length enabled)
    # and $70 to $4003 (length index 14 = 26 half-frames). The runner
    # models the 48-frame software timer but not the APU length counter.
    cue = capture_ch1_sfx("SFX_LOW_HP", 0xEF, 0x40, prio=0, max_len=13)
    cue["env"] &= 0xF0
    return cue


def build_sfx_data() -> list[dict]:
    """Capture Bank 6 effects in constants.inc order. Verified by checks/sound.py."""
    return [
        capture_ch4_env_sfx("SFX_SWORD", 0xED, 0x20, prio=2, max_len=16),
        capture_ch4_sfx("SFX_HIT", 0xED, 0x02, prio=3, max_len=8),
        capture_ch1_sfx("SFX_CLINK", 0xEC, 0x02, prio=2, max_len=16),
        jump_sfx(),
        capture_ch1_rich_sfx("SFX_PICKUP", 0xEF, 0x08, prio=4, max_len=64, gb_sweep=0x17),
        capture_ch1_sfx("SFX_LEVELUP", 0xEC, 0x40, prio=5, max_len=40),
        capture_dpcm_hurt_sfx("SFX_HURT", prio=5),
        capture_ch1_sfx("SFX_DOOR", 0xEE, 0x01, prio=3, max_len=32, use_p2=True),
        capture_ch1_rich_sfx("SFX_BEAM", 0xEF, 0x08, prio=2, max_len=64, gb_sweep=0x17),
        capture_ch4_env_sfx("SFX_EXPLODE", 0xED, 0x04, prio=4, max_len=18),
        capture_ch4_env_sfx("SFX_TEXT_BLIP", 0xEC, 0x60, prio=1, max_len=5),
        low_hp_sfx(),
        capture_ch1_rich_sfx("SFX_SPELL", 0xEC, 0x04, prio=5, max_len=76),
        capture_ch4_env_sfx("SFX_ENEMY_DIE", 0xED, 0x10, prio=3, max_len=16),
        capture_ch1_sfx("SFX_CURSOR", 0xEF, 0x10, prio=1, max_len=4),
        # 7:$D9B2 clears the door noise after 16 ticks.
        capture_ch4_env_sfx("SFX_KEY_UNLOCK", 0xEC, 0x80, prio=4, max_len=16),
        capture_ch1_rich_sfx("SFX_ELEVATOR", 0xEF, 0x20, prio=3, max_len=12),
        # Keep the port's 48-frame cap since it respawns immediately.
        capture_ch1_rich_sfx("SFX_LINK_DIE", 0xEC, 0x01, prio=6, max_len=48),
        capture_ch1_rich_sfx("SFX_CRYSTAL", 0xEF, 0x08, prio=6, max_len=64, gb_sweep=0x17),
        capture_ch1_rich_sfx("SFX_DEFLECT", 0xEC, 0x02, prio=3, max_len=32),
        capture_ch1_sfx("SFX_FAIRY", 0xEC, 0xC0, prio=5, max_len=124),
        # 6:$9597 writes $28 to $400F (four half-frames).
        capture_ch4_env_sfx("SFX_FIRE", 0xED, 0x40, prio=3, max_len=2),
        capture_ch1_sfx("SFX_BOSS_ROAR", 0xEC, 0x04, prio=5, max_len=60),
        # 0:$83F5. Both pulses play in unison until music takes over at frame 79.
        capture_ch1_rich_sfx("SFX_ENCOUNTER", 0xEE, 0x02, prio=4, max_len=79, use_p2=True),
        capture_ch1_sfx("SFX_PAUSE", 0xEE, 0x08, prio=3, max_len=11, use_p2=True),
        # 7:$CF9F -> $05E9 -> 0:$889C. Stop before timer underflow.
        capture_ch1_rich_sfx("SFX_ENCOUNTER_EXIT", 0xEE, 0x04, prio=4, max_len=32, use_p2=True),
        capture_ch1_sfx("SFX_FLUTE", 0xEC, 0x08, prio=5, max_len=124),
        capture_ch4_env_sfx("SFX_ENEMY_HIT", 0xED, 0x10, prio=3, max_len=16),
        capture_ch1_rich_sfx("SFX_DROP", 0xEF, 0x04, prio=3, max_len=20),
        capture_ch1_sfx("SFX_CONFIRM", 0xEE, 0x08, prio=4, max_len=11, use_p2=True),
    ]


def generate() -> None:
    section_cache: dict[tuple[int, bool, bool], dict] = {}
    song_sections: dict[str, list[tuple[int, bool, bool]]] = {}

    for name, base, is_eng1, bit, _loop, _nxt in SONG_DEFS:
        hdrs = collect_table_songs(base, bit)
        if name == "SONG_TITLE_MAIN":
            # NES Engine 1 ($82AD..$82CF) chains bit 1 -> bit 2 -> bit 3 -> bit 4 -> loop bit 1
            hdrs = (
                hdrs
                + collect_table_songs(base, 2)
                + collect_table_songs(base, 3)
                + collect_table_songs(base, 4)
            )
        vib = (not is_eng1) and (bit == 0)
        e1_p2 = (0x80, 0x95) if name == "SONG_TITLE_MAIN" else None
        e1_p1 = (0x40, 0x74) if name == "SONG_TITLE_MAIN" else None
        keys = []
        for h in hdrs:
            k = (h, is_eng1, vib, e1_p2, e1_p1)
            if k not in section_cache:
                section_cache[k] = (
                    decode_eng1_section(h, e1_p2, e1_p1)
                    if is_eng1
                    else decode_eng2_section(h, vib)
                )
            keys.append(k)
        song_sections[name] = keys

    sfx_list = build_sfx_data()

    inc_lines = [
        "; Auto-generated by tools/import_z2_audio.py from roms/z2.nes",
        "if !def(AUDIO_INC)",
        "def AUDIO_INC equ 1",
        "",
        f"def AUDIO_BANK equ {AUDIO_BANK}",
        "def SONG_NONE  equ $FF",
        "",
        "; Song IDs (internal extracted Bank 6 catalog)",
    ]
    for idx, (name, *_rest) in enumerate(SONG_DEFS):
        inc_lines.append(f"def {name:<20} equ {idx}")
    inc_lines += [
        f"def NUM_SONGS            equ {len(SONG_DEFS)}",
        "",
        "; High-level wMusicTrack IDs (compatible with existing PlayMusic callers)",
        "def MUSIC_OFF            equ 0",
        "def MUSIC_OVERWORLD      equ 1",
        "def MUSIC_PALACE         equ 2",
        "def MUSIC_TOWN           equ 3",
        "def MUSIC_BOSS           equ 4",
        "def MUSIC_TITLE          equ 5",
        "def MUSIC_BATTLE         equ 6",
        "def MUSIC_ITEM_GET       equ 7",
        "def MUSIC_TRIFORCE       equ 8",
        "def MUSIC_GREAT_PALACE   equ 9",
        "def MUSIC_OVERWORLD_INTRO equ 10",
        "def MUSIC_TOWN_INTERIOR  equ 11",
        "def MUSIC_TOWN_ITEM      equ 12",
        "def MUSIC_GP_BOSS        equ 13",
        "def MUSIC_DARK_LINK      equ 14",
        "def MUSIC_AWAKENING      equ 15",
        "def MUSIC_ENDING         equ 16",
        "def MUSIC_GAMEOVER       equ 17",
        "def NUM_MUSIC_TRACKS     equ 18",
        "",
        "def SFX_KIND_CH1_SWEEP   equ 0",
        "def SFX_KIND_CH4_SWEEP   equ 1",
        "def SFX_KIND_CH1_RICH    equ 2",
        "def SFX_KIND_CH4_ENV     equ 3",
        "def NUM_SFX              equ " + str(len(sfx_list)),
        "",
        "ENDC ; AUDIO_INC",
        "",
    ]
    INC_OUT.write_text("\n".join(inc_lines), encoding="utf-8")

    asm: list[str] = [
        "; Auto-generated by tools/import_z2_audio.py from roms/z2.nes (PRG Bank 6)",
        'include "hardware.inc"',
        'include "constants.inc"',
        'include "audio.inc"',
        "",
        'SECTION "AudioData", ROMX, BANK[AUDIO_BANK]',
        "",
        "; Maps PlayMusic track IDs (0..17) -> SONG_* IDs",
        "MusicTrackToSong::",
        "\tdb SONG_NONE         ; 0: MUSIC_OFF",
        "\tdb SONG_OVERWORLD    ; 1: MUSIC_OVERWORLD",
        "\tdb SONG_PALACE_INTRO ; 2: MUSIC_PALACE (chains into SONG_PALACE)",
        "\tdb SONG_TOWN_INTRO   ; 3: MUSIC_TOWN (chains into SONG_TOWN)",
        "\tdb SONG_PALACE_BOSS  ; 4: MUSIC_BOSS",
        "\tdb SONG_TITLE        ; 5: MUSIC_TITLE (chains into SONG_TITLE_MAIN)",
        "\tdb SONG_BATTLE       ; 6: MUSIC_BATTLE",
        "\tdb SONG_ITEM_GET     ; 7: MUSIC_ITEM_GET (chains into SONG_PALACE)",
        "\tdb SONG_TRIFORCE     ; 8: MUSIC_TRIFORCE",
        "\tdb SONG_GP_INTRO     ; 9: MUSIC_GREAT_PALACE",
        "\tdb SONG_AREA0_INTRO  ; 10: MUSIC_OVERWORLD_INTRO (chains into SONG_OVERWORLD)",
        "\tdb SONG_TOWN_INTERIOR ; 11: MUSIC_TOWN_INTERIOR",
        "\tdb SONG_TOWN_ITEM    ; 12: MUSIC_TOWN_ITEM",
        "\tdb SONG_GP_BOSS      ; 13: MUSIC_GP_BOSS",
        "\tdb SONG_GP_DARK_LINK ; 14: MUSIC_DARK_LINK",
        "\tdb SONG_GP_TRIFORCE  ; 15: MUSIC_AWAKENING",
        "\tdb SONG_TRUE_ENDING  ; 16: MUSIC_ENDING",
        "\tdb SONG_GAMEOVER     ; 17: MUSIC_GAMEOVER",
        "",
        "; 32-sample 4-bit rich warm bass wave for CH3 Wave RAM ($FF30-$FF3F)",
        "AudioTriWave::",
        "\tdb $26, $AD, $FF, $FF, $FF, $EC, $A8, $64",
        "\tdb $32, $10, $00, $00, $00, $00, $00, $01",
        "",
        "; Unified GB 11-bit period lookup (0=unused, 1=rest, 2+=period)",
        "GbNotePeriods::",
    ]
    for i, p in enumerate(gb_periods):
        asm.append(f"\tdw ${p:04X} ; ${i:02X}")

    asm += ["", "; CH4 drum presets (rAUD4ENV, rAUD4POLY)", "GbDrumTable::"]
    for i, (env, poly) in enumerate(DRUM_PRESETS):
        asm.append(f"\tdb ${env:02X}, ${poly:02X} ; ${i:02X}")

    asm += ["", "; Song Table: loop_section_idx ($FF=no loop), next_song_id, dw SectionList", "SongTable::"]
    for name, _b, _e, _bit, loop_idx, nxt in SONG_DEFS:
        asm.append(f"\tdb ${loop_idx:02X}, {nxt}")
        asm.append(f"\tdw SongSecs_{name}")

    asm.append("")
    for name, *_rest in SONG_DEFS:
        asm.append(f"SongSecs_{name}:")
        for h, is_eng1, vib, e1_p2, e1_p1 in song_sections[name]:
            asm.append(f"\tdw Sec_{h:04X}_{1 if is_eng1 else 2}_{1 if vib else 0}")
        asm.append("\tdw $0000")

    asm.append("")
    for (h, is_eng1, vib, e1_p2, e1_p1), sec in sorted(section_cache.items()):
        tag = f"Sec_{h:04X}_{1 if is_eng1 else 2}_{1 if vib else 0}"
        asm += [
            f"{tag}:",
            f"\tdb ${sec['ch2_env']:02X}, ${sec['ch2_duty']:02X}, ${sec['ch1_env']:02X}, ${sec['ch1_duty']:02X}, ${sec['flags']:02X}",
            f"\tdw {tag}_Ch2",
            f"\tdw {tag + '_Ch1' if sec['ch1'] else '$0000'}",
            f"\tdw {tag + '_Ch3' if sec['ch3'] else '$0000'}",
            f"\tdw {tag + '_Ch4' if sec['ch4'] else '$0000'}",
        ]

        def emit_stream(lbl: str, events: list[tuple[int, int]]) -> None:
            asm.append(f"{lbl}:")
            if events:
                for i in range(0, len(events), 8):
                    c = ", ".join(f"${n:02X},${d:02X}" for n, d in events[i : i + 8])
                    asm.append(f"\tdb {c}")
            asm.append("\tdb $00")

        emit_stream(f"{tag}_Ch2", sec["ch2"])
        if sec["ch1"]:
            emit_stream(f"{tag}_Ch1", sec["ch1"])
        if sec["ch3"]:
            emit_stream(f"{tag}_Ch3", sec["ch3"])
        if sec["ch4"]:
            emit_stream(f"{tag}_Ch4", sec["ch4"])

    asm += ["", "; SFX Table (indexed by SFX_* - 1; 6 bytes/entry): kind, duty, env, len, dw data", "SfxTable::"]
    kind_map = {
        "CH1_SWEEP": "SFX_KIND_CH1_SWEEP",
        "CH4_SWEEP": "SFX_KIND_CH4_SWEEP",
        "CH1_RICH": "SFX_KIND_CH1_RICH",
        "CH4_ENV": "SFX_KIND_CH4_ENV",
    }
    for sfx in sfx_list:
        kind_sym = kind_map[sfx["kind"]]
        duty = sfx.get("duty", 0)
        asm.append(f"\tdb {kind_sym}, ${duty:02X}, ${sfx['env']:02X}, {len(sfx['frames'])}")
        asm.append(f"\tdw SfxData_{sfx['name']}")

    asm += ["", "; SFX Priority Table (indexed by SFX_* - 1)", "SfxPrioTable::"]
    for sfx in sfx_list:
        asm.append(f"\tdb {sfx['prio']} ; {sfx['name']}")

    asm.append("")
    for sfx in sfx_list:
        asm.append(f"SfxData_{sfx['name']}:")
        if sfx["kind"] == "CH1_SWEEP":
            vals = ", ".join(f"${p:04X}" for p in sfx["frames"])
            asm.append(f"\tdw {vals}")
        elif sfx["kind"] == "CH1_RICH":
            for i in range(0, len(sfx["frames"]), 4):
                chunk = sfx["frames"][i : i + 4]
                vals = ", ".join(
                    f"${p & 0xFF:02X},${(p >> 8) & 0xFF:02X},${ed:02X}"
                    for p, ed in chunk
                )
                asm.append(f"\tdb {vals}")
        elif sfx["kind"] == "CH4_ENV":
            for i in range(0, len(sfx["frames"]), 8):
                chunk = sfx["frames"][i : i + 8]
                vals = ", ".join(f"${poly:02X},${env:02X}" for poly, env in chunk)
                asm.append(f"\tdb {vals}")
        else:
            vals = ", ".join(f"${p:02X}" for p in sfx["frames"])
            asm.append(f"\tdb {vals}")

    DATA_OUT.write_text("\n".join(asm) + "\n", encoding="utf-8")
    print(f"Generated {INC_OUT.relative_to(ROOT)} and {DATA_OUT.relative_to(ROOT)} (BANK {AUDIO_BANK})")


if __name__ == "__main__":
    generate()
