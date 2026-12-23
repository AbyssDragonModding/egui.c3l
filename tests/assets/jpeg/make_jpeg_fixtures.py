"""Generate the JPEG decoder test fixtures (and Pillow reference RGBA dumps).

Usage: python make_jpeg_fixtures.py [out_dir]   (default: ./assets next to this script)

Most files are written by Pillow (libjpeg-turbo). Sampling factors Pillow cannot write
(4:1:1, 4:4:0, 3-component non-JFIF mixes) are written by the tiny baseline encoder below,
which reuses the standard Huffman and quantization tables from a Pillow-written file.
Each `<name>.jpg` gets a `<name>.rgba` with Pillow's decode converted to RGBA.
"""
import io
import os
import sys

import numpy as np
from PIL import Image


def test_image(w, h, seed=1):
    """A small image with gradients, hard edges and some noise (so every code path is exercised)."""
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    r = 255 * x / max(w - 1, 1)
    g = 255 * y / max(h - 1, 1)
    b = 128 + 100 * np.sin(x * 0.7) * np.cos(y * 0.5)
    img = np.stack([r, g, b], axis=-1)
    # a saturated square and a dark disc
    img[h // 4 : h // 2, w // 4 : w // 2] = [230, 30, 40]
    img[(x - 0.7 * w) ** 2 + (y - 0.6 * h) ** 2 < (min(w, h) / 5) ** 2] = [20, 40, 160]
    img += rng.normal(0, 6, img.shape)
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), "RGB")


# ---------------------------------------------------------------------------------------------
# Minimal baseline encoder for arbitrary sampling factors.

ZIGZAG = [
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27,
    20, 13, 6, 7, 14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58,
    59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
]


def segments(data):
    pos = 2
    while pos < len(data):
        assert data[pos] == 0xFF
        m = data[pos + 1]
        if m == 0xDA:
            return
        n = data[pos + 2] << 8 | data[pos + 3]
        yield m, data[pos + 4 : pos + 2 + n]
        pos += 2 + n


def standard_tables(quality):
    buf = io.BytesIO()
    Image.new("RGB", (8, 8)).save(buf, "JPEG", quality=quality)
    q, huff = {}, {}
    for m, seg in segments(buf.getvalue()):
        if m == 0xDB:
            p = 0
            while p < len(seg):
                q[seg[p] & 15] = list(seg[p + 1 : p + 65])
                p += 65
        elif m == 0xC4:
            p = 0
            while p < len(seg):
                tc_th = seg[p]
                counts = list(seg[p + 1 : p + 17])
                n = sum(counts)
                vals = list(seg[p + 17 : p + 17 + n])
                huff[tc_th] = (counts, vals)
                p += 17 + n
    return q, huff


def codes(counts, vals):
    table, code, k = {}, 0, 0
    for length in range(1, 17):
        for _ in range(counts[length - 1]):
            table[vals[k]] = (code, length)
            code += 1
            k += 1
        code <<= 1
    return table


class BitWriter:
    def __init__(self):
        self.out = bytearray()
        self.acc = 0
        self.n = 0

    def put(self, value, length):
        for i in range(length - 1, -1, -1):
            self.acc = self.acc << 1 | (value >> i) & 1
            self.n += 1
            if self.n == 8:
                self.out.append(self.acc)
                if self.acc == 0xFF:
                    self.out.append(0)
                self.acc = self.n = 0

    def flush(self):
        if self.n:
            self.put((1 << (8 - self.n)) - 1, 8 - self.n)


def dct_matrix():
    c = np.zeros((8, 8))
    for u in range(8):
        for x in range(8):
            c[u, x] = (np.sqrt(0.125) if u == 0 else 0.5) * np.cos((2 * x + 1) * u * np.pi / 16)
    return c


def ycc(r, g, b):
    return [
        0.299 * r + 0.587 * g + 0.114 * b,
        -0.168736 * r - 0.331264 * g + 0.5 * b + 128,
        0.5 * r - 0.418688 * g - 0.081312 * b + 128,
    ]


def encode_baseline(img, sampling, quality=75, restart=0, kind="ycc"):
    """Encode `img` as baseline JPEG with sampling factors [(h, v), ...].

    kind: "ycc" (JFIF YCbCr from RGB), "gray" (L), "rgb_ids" (RGB stored as is, component ids
    'R','G','B', no JFIF/Adobe marker) or "ycck" (from a CMYK image, Adobe APP14 transform 2).
    """
    q, huff = standard_tables(quality)
    a = np.asarray(img).astype(np.float64)
    gray = kind == "gray"
    ids = [1, 2, 3, 4]
    tables = [0, 1, 1, 0]
    if gray:
        planes = [a]
    elif kind == "ycc":
        planes = ycc(a[..., 0], a[..., 1], a[..., 2])
    elif kind == "rgb_ids":
        planes = [a[..., 0], a[..., 1], a[..., 2]]
        ids = [ord("R"), ord("G"), ord("B")]
        tables = [0, 0, 0]
    else:  # ycck: YCC of the (true) C, M, Y values, and K inverted (Adobe convention)
        planes = ycc(a[..., 0], a[..., 1], a[..., 2]) + [255 - a[..., 3]]
    h_img, w_img = planes[0].shape
    hmax = max(s[0] for s in sampling)
    vmax = max(s[1] for s in sampling)
    mx = -(-w_img // (8 * hmax))
    my = -(-h_img // (8 * vmax))
    comps = []
    for plane, (hs, vs) in zip(planes, sampling):
        full = np.pad(plane, ((0, my * 8 * vmax - h_img), (0, mx * 8 * hmax - w_img)), mode="edge")
        fx, fy = hmax // hs, vmax // vs
        small = full.reshape(full.shape[0] // fy, fy, full.shape[1] // fx, fx).mean(axis=(1, 3))
        comps.append(small - 128)
    C = dct_matrix()
    dc_codes = [codes(*huff[0x00]), codes(*huff[0x01])]
    ac_codes = [codes(*huff[0x10]), codes(*huff[0x11])]
    bw = BitWriter()
    preds = [0] * len(comps)

    def emit(v, ci):
        t = tables[ci]
        block = C @ v @ C.T
        quant = q[t]
        coef = [int(round(block.flat[ZIGZAG[k]] / quant[k])) for k in range(64)]
        diff = coef[0] - preds[ci]
        preds[ci] = coef[0]

        def bits(val):
            s = abs(val).bit_length()
            return s, (val if val >= 0 else val + (1 << s) - 1)

        s, v = bits(diff)
        bw.put(*dc_codes[t][s])
        bw.put(v, s)
        run = 0
        last = max([k for k in range(1, 64) if coef[k]] or [0])
        for k in range(1, last + 1):
            if coef[k] == 0:
                run += 1
                continue
            while run > 15:
                bw.put(*ac_codes[t][0xF0])
                run -= 16
            s, v = bits(coef[k])
            bw.put(*ac_codes[t][run << 4 | s])
            bw.put(v, s)
            run = 0
        if last < 63:
            bw.put(*ac_codes[t][0x00])

    mcu = 0
    rst = 0
    for y in range(my):
        for x in range(mx):
            if restart and mcu and mcu % restart == 0:
                bw.flush()
                bw.out += bytes([0xFF, 0xD0 + rst])
                rst = (rst + 1) & 7
                preds = [0] * len(comps)
            for ci, (hs, vs) in enumerate(sampling):
                for v in range(vs):
                    for h in range(hs):
                        by, bx = (y * vs + v) * 8, (x * hs + h) * 8
                        emit(comps[ci][by : by + 8, bx : bx + 8], ci)
            mcu += 1
    bw.flush()

    def seg(m, payload):
        return bytes([0xFF, m, (len(payload) + 2) >> 8, (len(payload) + 2) & 255]) + bytes(payload)

    out = bytearray(b"\xff\xd8")
    if kind in ("ycc", "gray"):
        out += seg(0xE0, b"JFIF\0\x01\x01\0\0\x01\0\x01\0\0")
    if kind == "ycck":
        out += seg(0xEE, b"Adobe\0\x64\0\0\0\0\x02")
    out += seg(0xDB, bytes([0] + q[0] + ([1] + q[1] if 1 in tables[: len(planes)] else [])))
    sof = [8, h_img >> 8, h_img & 255, w_img >> 8, w_img & 255, len(comps)]
    for ci, (hs, vs) in enumerate(sampling):
        sof += [ids[ci], hs << 4 | vs, tables[ci]]
    out += seg(0xC0, bytes(sof))
    for key in (0x00, 0x10) + ((0x01, 0x11) if 1 in tables[: len(planes)] else ()):
        counts, vals = huff[key]
        out += seg(0xC4, bytes([key] + counts + vals))
    if restart:
        out += seg(0xDD, bytes([restart >> 8, restart & 255]))
    sos = [len(comps)]
    for ci in range(len(comps)):
        sos += [ids[ci], tables[ci] * 0x11]
    sos += [0, 63, 0]
    out += seg(0xDA, bytes(sos))
    out += bw.out + b"\xff\xd9"
    return bytes(out)


# ---------------------------------------------------------------------------------------------


def pillow_bytes(img, **kw):
    buf = io.BytesIO()
    img.save(buf, "JPEG", **kw)
    return buf.getvalue()


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")
    os.makedirs(out_dir, exist_ok=True)
    rgb = test_image(32, 24)
    odd = test_image(37, 29, seed=2)
    files = {
        "baseline_420": pillow_bytes(rgb, quality=75, subsampling=2),
        "baseline_444": pillow_bytes(rgb, quality=75, subsampling=0),
        "baseline_422": pillow_bytes(rgb, quality=75, subsampling=1),
        "gray": pillow_bytes(rgb.convert("L"), quality=75),
        "progressive_420": pillow_bytes(rgb, quality=75, subsampling=2, progressive=True),
        "progressive_444_odd": pillow_bytes(odd, quality=90, subsampling=0, progressive=True),
        "progressive_gray_odd": pillow_bytes(odd.convert("L"), quality=75, progressive=True),
        "odd_420": pillow_bytes(odd, quality=75, subsampling=2),
        "odd_422": pillow_bytes(odd, quality=75, subsampling=1),
        "restart_420": pillow_bytes(odd, quality=75, subsampling=2, restart_marker_blocks=1),
        "restart_progressive": pillow_bytes(odd, quality=75, subsampling=2, progressive=True, restart_marker_blocks=2),
        "cmyk": pillow_bytes(rgb.convert("CMYK"), quality=90),
        "optimized_420": pillow_bytes(odd, quality=50, subsampling=2, optimize=True),
        "custom_411": encode_baseline(odd, [(4, 1), (1, 1), (1, 1)]),
        "custom_440": encode_baseline(odd, [(1, 2), (1, 1), (1, 1)], restart=3),
        "custom_mixed": encode_baseline(odd, [(2, 2), (2, 1), (1, 2)]),
        "custom_ycck": encode_baseline(odd.convert("CMYK"), [(2, 2), (1, 1), (1, 1), (2, 2)], kind="ycck"),
        "custom_rgb_ids": encode_baseline(odd, [(1, 1), (1, 1), (1, 1)], kind="rgb_ids"),
        "adobe_rgb": pillow_bytes(rgb, quality=75, keep_rgb=True),
    }
    for name, data in files.items():
        with open(os.path.join(out_dir, name + ".jpg"), "wb") as f:
            f.write(data)
        im = Image.open(io.BytesIO(data))
        im.load()
        with open(os.path.join(out_dir, name + ".rgba"), "wb") as f:
            f.write(im.convert("RGBA").tobytes())
        print(f"{name}: {im.mode} {im.size} {len(data)} bytes")


if __name__ == "__main__":
    main()
