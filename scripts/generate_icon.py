#!/usr/bin/env python3
"""Generate crisp Apple Music-inspired crimson Liquid Glass app icons using Python stdlib only."""
import math
import os
import struct
import zlib


def write_png(path: str, width: int, height: int, rgba: bytes) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def render_icon(size: int) -> bytes:
    buf = bytearray(size * size * 4)
    for y in range(size):
        ny = y / (size - 1)
        for x in range(size):
            nx = x / (size - 1)

            # Apple Music crimson-to-rose luminous gradient
            r = 250 * (1.0 - 0.14 * ny) + 12 * (1.0 - nx)
            g = 34 + 54 * (1.0 - ny) * (1.0 - 0.4 * nx)
            b = 62 + 48 * ny

            # Subtle curved top glass highlight sheen
            dx_h = nx - 0.5
            dy_h = ny - 0.16
            sheen = math.exp(-((dx_h * dx_h) / 0.24 + (dy_h * dy_h) / 0.045))
            r += sheen * 46
            g += sheen * 42
            b += sheen * 44

            # Draw crisp white double beamed eighth note (♫)
            in_note = False
            # Left note head (ellipse around 0.33, 0.72)
            lx = (nx - 0.32) / 0.11
            ly = (ny - 0.72) / 0.085
            if lx * lx + ly * ly <= 1.0:
                in_note = True
            # Right note head (ellipse around 0.65, 0.66)
            rx = (nx - 0.65) / 0.11
            ry = (ny - 0.66) / 0.085
            if rx * rx + ry * ry <= 1.0:
                in_note = True
            # Left stem
            if 0.375 <= nx <= 0.43 and 0.29 <= ny <= 0.72:
                in_note = True
            # Right stem
            if 0.705 <= nx <= 0.76 and 0.22 <= ny <= 0.66:
                in_note = True
            # Slanted top beam connecting both stems
            if 0.375 <= nx <= 0.76:
                t = (nx - 0.375) / (0.76 - 0.375)
                beam_top = 0.29 - 0.07 * t
                if beam_top <= ny <= beam_top + 0.115:
                    in_note = True

            if in_note:
                r, g, b = 255.0, 255.0, 255.0

            idx = (y * size + x) * 4
            buf[idx] = int(max(0, min(255, r)))
            buf[idx + 1] = int(max(0, min(255, g)))
            buf[idx + 2] = int(max(0, min(255, b)))
            buf[idx + 3] = 255
    return bytes(buf)


def main() -> None:
    out_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Resources")
    os.makedirs(out_dir, exist_ok=True)
    write_png(os.path.join(out_dir, "AppIcon60x60@2x.png"), 120, 120, render_icon(120))
    write_png(os.path.join(out_dir, "AppIcon60x60@3x.png"), 180, 180, render_icon(180))
    print("Generated AppIcon60x60@2x.png and AppIcon60x60@3x.png in", out_dir)


if __name__ == "__main__":
    main()
