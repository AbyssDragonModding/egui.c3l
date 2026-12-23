"""Writes png_suite.bin for tests/egui_image_test.c3 (run from anywhere).

Records: u32 png_len, png, u32 width, u32 height, expected RGBA8 (big endian integers).
"""
import os, struct, zlib

ADAM7 = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)]
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}

def chunk(t, d):
    return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))

def pack(samples, depth):
    if depth == 16:
        return b''.join(struct.pack('>H', s) for s in samples)
    bits = ''.join(format(s, '0%db' % depth) for s in samples)
    bits += '0' * (-len(bits) % 8)
    return bytes(int(bits[i:i + 8], 2) for i in range(0, len(bits), 8))

def paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else b if pb <= pc else c

def filtered(kind, row, prev, bpp):
    out = bytearray([kind])
    for i, v in enumerate(row):
        a = row[i - bpp] if i >= bpp else 0
        b = prev[i] if prev else 0
        c = prev[i - bpp] if prev and i >= bpp else 0
        out.append((v - [0, a, b, (a + b) // 2, paeth(a, b, c)][kind]) & 255)
    return bytes(out)

def make(ct, depth, interlace, w, h, trns, level=9):
    n, top = CHANNELS[ct], (1 << depth) - 1
    entries = min(top + 1, 256)
    palette = [((i * 37) & 255, (i * 91 + 5) & 255, (255 - i * 3) & 255) for i in range(entries)]
    px = [[[(x * 7 + y * 13 + c * 29 + x * y) * (1 if depth < 16 else 1009) % (top + 1) for c in range(n)]
           for x in range(w)] for y in range(h)]
    bpp = max(1, n * depth // 8)
    raw = bytearray()
    for x0, y0, dx, dy in (ADAM7 if interlace else [(0, 0, 1, 1)]):
        xs, prev = range(x0, w, dx), None
        if not xs:
            continue
        for i, y in enumerate(range(y0, h, dy)):
            row = pack([s for x in xs for s in px[y][x]], depth)
            raw += filtered(i % 5, row, prev, bpp)
            prev = row

    to8 = lambda v: (v * 255 + top // 2) // top
    extra, key = b'', None
    if ct == 3:
        extra = chunk(b'PLTE', bytes(v for e in palette for v in e))
        if trns:
            extra += chunk(b'tRNS', bytes((i * 50) & 255 for i in range(entries // 2 or 1)))
    elif trns:
        key = px[h // 2][w // 2]
        extra = chunk(b'tRNS', b''.join(struct.pack('>H', v) for v in key))

    rgba = bytearray()
    for row in px:
        for s in row:
            if ct == 3:
                i = s[0]
                a = (i * 50) & 255 if trns and i < (entries // 2 or 1) else 255
                rgba += bytes(palette[i]) + bytes([a])
            elif ct in (0, 2):
                c = [to8(v) for v in s]
                rgba += bytes((c * 3 if ct == 0 else c) + [0 if s == key else 255])
            elif ct == 4:
                rgba += bytes([to8(s[0])] * 3 + [to8(s[1])])
            else:
                rgba += bytes(to8(v) for v in s)

    z = zlib.compress(bytes(raw), level)
    idat = chunk(b'IDAT', z[:5]) + chunk(b'IDAT', b'') + chunk(b'IDAT', z[5:])
    png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, depth, ct, 0, 0, interlace))
           + chunk(b'tEXt', b'a\0b') + extra + idat + chunk(b'IEND', b''))
    return struct.pack('>I', len(png)) + png + struct.pack('>II', w, h) + bytes(rgba)

out = bytearray()
for ct, depths in [(0, [1, 2, 4, 8, 16]), (2, [8, 16]), (3, [1, 2, 4, 8]), (4, [8, 16]), (6, [8, 16])]:
    for d in depths:
        for il in (0, 1):
            out += make(ct, d, il, 11, 10, False)
            if ct in (0, 2, 3):
                out += make(ct, d, il, 11, 10, True)
for w, h in [(1, 1), (2, 3), (5, 1), (1, 9)]:
    out += make(6, 8, 1, w, h, False)
    out += make(0, 1, 1, w, h, False)
out += make(6, 8, 0, 13, 7, False, level=0)  # stored deflate blocks

with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'png_suite.bin'), 'wb') as f:
    f.write(out)
