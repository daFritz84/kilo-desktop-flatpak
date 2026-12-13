#!/usr/bin/env python3
"""Minimal PNG downsampler (nearest-neighbor) for build-time icon fitting.

Usage: png-downscale.py <in.png> <out.png> <max-dim>

Supports 8-bit RGB/RGBA/GREY/GRAY interlace-free PNGs. Exits non-zero on
anything unexpected so the caller can fall back.
"""
import struct
import sys
import zlib


def main() -> int:
    if len(sys.argv) != 4:
        return 2
    src, dst, max_dim = sys.argv[1], sys.argv[2], int(sys.argv[3])
    data = open(src, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return 1
    pos = 8
    ihdr = None
    idat = b""
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        ctype = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        if ctype == b"IHDR":
            ihdr = struct.unpack(">IIBBBBB", chunk)
        elif ctype == b"IDAT":
            idat += chunk
        elif ctype == b"IEND":
            break
        pos += 12 + length
    if ihdr is None:
        return 1
    width, height, depth, color, comp, filt, interlace = ihdr
    if depth != 8 or interlace != 0 or comp != 0 or filt != 0:
        return 1
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(color)
    if channels is None:
        return 1
    raw = zlib.decompress(idat)
    stride = width * channels
    if len(raw) != (stride + 1) * height:
        return 1
    # Unfilter
    rows = []
    prev = bytearray(stride)
    off = 0
    for _ in range(height):
        f = raw[off]
        line = bytearray(raw[off + 1 : off + 1 + stride])
        off += stride + 1
        if f == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 0xFF
        elif f == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif f == 3:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 0xFF
        elif f == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 0xFF
        rows.append(line)
        prev = line
    # Nearest-neighbor downscale
    scale = max(width, height) / max_dim
    if scale <= 1:
        return 1
    nw, nh = max(1, int(width / scale)), max(1, int(height / scale))
    out_rows = bytearray()
    for y in range(nh):
        sy = min(height - 1, int(y * scale))
        out_rows.append(0)
        srow = rows[sy]
        for x in range(nw):
            sx = min(width - 1, int(x * scale))
            out_rows += srow[sx * channels : sx * channels + channels]
    new_ihdr = struct.pack(">IIBBBBB", nw, nh, 8, color, 0, 0, 0)
    out = b"\x89PNG\r\n\x1a\n"
    out += struct.pack(">I", 13) + b"IHDR" + new_ihdr + struct.pack(">I", zlib.crc32(b"IHDR" + new_ihdr))
    comp_data = zlib.compress(bytes(out_rows), 9)
    out += struct.pack(">I", len(comp_data)) + b"IDAT" + comp_data + struct.pack(">I", zlib.crc32(b"IDAT" + comp_data))
    out += struct.pack(">I", 0) + b"IEND" + struct.pack(">I", zlib.crc32(b"IEND"))
    open(dst, "wb").write(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())