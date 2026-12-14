"""Generates uncompressed .bmp visual contact sheets comparing roms/z2.nes CHR tiles
against DMG 2bpp tiles in src/graphics.asm under build/parity_sheets/.
"""
from __future__ import annotations

import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NES_PATH = ROOT / "roms" / "z2.nes"
GFX_PATH = ROOT / "src" / "graphics.asm"
OUT_DIR = ROOT / "build" / "parity_sheets"

DMG_PALETTE = [
    (224, 248, 208),  # 0: White
    (136, 192, 112),  # 1: Light
    (52, 104, 86),    # 2: Dark
    (8, 24, 32),      # 3: Black
]


def write_bmp(path: Path, width: int, height: int, pixels: list[tuple[int, int, int]]) -> None:
    row_bytes = width * 3
    pad = (4 - (row_bytes % 4)) % 4
    stride = row_bytes + pad
    img_size = stride * height
    file_size = 54 + img_size
    hdr = struct.pack(
        "<2sIHHI", b"BM", file_size, 0, 0, 54
    ) + struct.pack(
        "<IIIHHIIIIII", 40, width, height, 1, 24, 0, img_size, 2835, 2835, 0, 0
    )
    rows = bytearray()
    for y in range(height - 1, -1, -1):
        base = y * width
        for x in range(width):
            r, g, b = pixels[base + x]
            rows.extend((b, g, r))
        rows.extend(b"\x00" * pad)
    path.write_bytes(hdr + bytes(rows))


def parse_gb_tiles_from_asm() -> dict[str, list[list[str]]]:
    sections: dict[str, list[list[str]]] = {}
    cur_lbl = None
    cur_rows: list[str] = []
    for line in GFX_PATH.read_text(encoding="utf-8").splitlines():
        m_lbl = re.match(r"^([A-Za-z0-9_]+)::", line)
        if m_lbl:
            lbl = m_lbl.group(1)
            if lbl.endswith("End"):
                if cur_lbl and cur_rows:
                    tiles = [cur_rows[i : i + 8] for i in range(0, len(cur_rows) - 7, 8)]
                    sections[cur_lbl] = tiles
                cur_lbl = None
                cur_rows = []
            else:
                cur_lbl = lbl
                cur_rows = []
            continue
        s = line.strip()
        if cur_lbl and s.startswith("dw `"):
            cur_rows.append(s[4:12])
    return sections


def render_tiles_grid(tiles: list[list[str]], cols: int = 16, scale: int = 2) -> tuple[int, int, list[tuple[int, int, int]]]:
    rows_cnt = max(1, (len(tiles) + cols - 1) // cols)
    w = cols * 8 * scale
    h = rows_cnt * 8 * scale
    bg = (40, 40, 48)
    buf = [bg] * (w * h)
    for idx, t in enumerate(tiles):
        tx = (idx % cols) * 8 * scale
        ty = (idx // cols) * 8 * scale
        for py in range(8):
            for px in range(8):
                col = DMG_PALETTE[int(t[py][px])]
                for sy in range(scale):
                    for sx in range(scale):
                        buf[(ty + py * scale + sy) * w + (tx + px * scale + sx)] = col
    return w, h, buf


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sections = parse_gb_tiles_from_asm()
    for name, tiles in sections.items():
        w, h, buf = render_tiles_grid(tiles, cols=16, scale=2)
        write_bmp(OUT_DIR / f"{name}.bmp", w, h, buf)
    print(f"Wrote {len(sections)} parity sheets to {OUT_DIR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
