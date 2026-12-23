"""Writes the WebP test fixtures and their reference decodings (Pillow / libwebp) into ./assets.

For every `<name>.webp` a `<name>.rgba` is written: an ASCII header line
`<width> <height> <frames> <duration_ms>...` followed by the composed RGBA8 canvas of each frame.
Run with Python 3 + Pillow (with WebP support); the output is deterministic.
"""
import io
import os
import random
import struct

from PIL import Image, features

assert features.check("webp"), "Pillow lacks WebP support"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets")
os.makedirs(OUT, exist_ok=True)


def gradient_noise(w, h, alpha, seed, noise=24):
    rnd = random.Random(seed)
    im = Image.new("RGBA", (w, h))
    px = im.load()
    for y in range(h):
        for x in range(w):
            n = rnd.randrange(noise) if noise else 0
            r = (x * 255 // max(1, w - 1) + n) & 255
            g = (y * 255 // max(1, h - 1) + 2 * n) & 255
            b = ((x + y) * 4 + n) & 255
            a = (255 - (x * 200 // max(1, w - 1))) if alpha else 255
            if alpha and (x // 6 + y // 6) % 5 == 0:
                a = 0
            px[x, y] = (r, g, b, a)
    return im


def palette_image(w, h, ncolors, seed, alpha=False):
    rnd = random.Random(seed)
    cols = [(rnd.randrange(256), rnd.randrange(256), rnd.randrange(256),
             (rnd.randrange(256) if alpha else 255)) for _ in range(ncolors)]
    im = Image.new("RGBA" if alpha else "RGB", (w, h))
    px = im.load()
    for y in range(h):
        for x in range(w):
            c = cols[(x // 3 + y // 2 + (x * y) % 3) % ncolors]
            px[x, y] = c if alpha else c[:3]
    return im


def photo(w, h, seed):
    """Smooth shapes plus mild noise: something lossy coding has to work at."""
    rnd = random.Random(seed)
    im = Image.new("RGB", (w, h))
    px = im.load()
    for y in range(h):
        for x in range(w):
            r = int(128 + 100 * ((x - w / 3) ** 2 + (y - h / 2) ** 2 < (w / 4) ** 2)) + rnd.randrange(16)
            g = (x * 3 + y * 2 + rnd.randrange(30)) & 255
            b = 255 - (y * 255 // max(1, h - 1)) if x < w * 2 // 3 else 40 + rnd.randrange(60)
            px[x, y] = (min(r, 255), g, b)
    return im


def reference(name, data):
    im = Image.open(io.BytesIO(data))
    frames = []
    durations = []
    n = getattr(im, "n_frames", 1)
    for i in range(n):
        im.seek(i)
        frames.append(im.convert("RGBA").tobytes())
        durations.append(im.info.get("duration", 0) if n > 1 else 0)
    w, h = im.size
    head = ("%d %d %d %s\n" % (w, h, n, " ".join(str(d) for d in durations))).encode()
    with open(os.path.join(OUT, name + ".rgba"), "wb") as f:
        f.write(head + b"".join(frames))
    return w, h, n, durations


def save(name, im, **kw):
    buf = io.BytesIO()
    im.save(buf, "WEBP", **kw)
    write(name, buf.getvalue())


def write(name, data):
    with open(os.path.join(OUT, name + ".webp"), "wb") as f:
        f.write(data)
    w, h, n, d = reference(name, data)
    print("%-22s %6d bytes  %dx%d frames=%d durations=%s" % (name, len(data), w, h, n, d))


# ---- RIFF helpers for hand-made files ----
def chunk(fourcc, payload):
    pad = b"\0" if len(payload) & 1 else b""
    return fourcc + struct.pack("<I", len(payload)) + payload + pad


def riff(chunks):
    body = b"WEBP" + b"".join(chunks)
    return b"RIFF" + struct.pack("<I", len(body)) + body


def parse_chunks(data):
    assert data[:4] == b"RIFF" and data[8:12] == b"WEBP"
    at, out = 12, []
    while at + 8 <= len(data):
        cc, size = data[at:at + 4], struct.unpack("<I", data[at + 4:at + 8])[0]
        out.append((cc, data[at + 8:at + 8 + size]))
        at += 8 + size + (size & 1)
    return out


def vp8x(flags, w, h):
    return chunk(b"VP8X", bytes([flags, 0, 0, 0]) + (w - 1).to_bytes(3, "little") + (h - 1).to_bytes(3, "little"))


def filter_alpha(alpha, w, h, method):
    """Apply WebP alpha filtering (1 horizontal, 2 vertical, 3 gradient) to raw alpha rows."""
    out = bytearray(len(alpha))
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if method == 0 or (x == 0 and y == 0):
                p = 0
            elif method == 1:
                p = alpha[i - w] if x == 0 else alpha[i - 1]
            elif method == 2:
                p = alpha[i - 1] if y == 0 else alpha[i - w]
            else:
                if x == 0:
                    p = alpha[i - w]
                elif y == 0:
                    p = alpha[i - 1]
                else:
                    p = max(0, min(255, alpha[i - 1] + alpha[i - w] - alpha[i - w - 1]))
            out[i] = (alpha[i] - p) & 255
    return bytes(out)


def lossy_with_raw_alpha(name, im, method, quality=80):
    """VP8X + uncompressed ALPH (filter `method`) + VP8, built by hand around Pillow's VP8 chunk."""
    w, h = im.size
    buf = io.BytesIO()
    im.convert("RGB").save(buf, "WEBP", quality=quality)
    vp8 = dict(parse_chunks(buf.getvalue()))[b"VP8 "]
    alpha = im.getchannel("A").tobytes()
    alph = bytes([method << 2]) + filter_alpha(alpha, w, h, method)
    write(name, riff([vp8x(0x10, w, h), chunk(b"ALPH", alph), chunk(b"VP8 ", vp8)]))


def main():
    # Lossless, full colour with alpha: predictor / cross-colour / subtract-green transforms + colour cache.
    save("lossless_rgba", gradient_noise(64, 48, True, 1), lossless=True, exact=True, method=4)
    save("lossless_rgba_m6", gradient_noise(64, 48, True, 2, noise=8), lossless=True, exact=True, method=6, quality=100)
    save("lossless_rgb", gradient_noise(40, 30, False, 3), lossless=True, method=4)
    save("lossless_odd", gradient_noise(37, 29, True, 4), lossless=True, exact=True)
    # Colour indexing: 2 / 4 / 16 colours (pixel bundling 8 / 4 / 2 per pixel) and > 16 colours.
    save("lossless_pal2", palette_image(37, 29, 2, 5), lossless=True)
    save("lossless_pal4", palette_image(37, 29, 4, 6), lossless=True)
    save("lossless_pal16", palette_image(37, 29, 16, 7, alpha=True), lossless=True, exact=True)
    save("lossless_pal100", palette_image(64, 48, 100, 8), lossless=True)
    # Lossy (VP8): various qualities and sizes.
    save("lossy_rgb", photo(64, 48, 9), quality=80)
    save("lossy_q10", photo(96, 80, 10), quality=10)
    save("lossy_q100", photo(48, 40, 11), quality=100)
    save("lossy_odd", photo(37, 29, 12), quality=75)
    # Lossy with alpha: VP8X + ALPH (libwebp compresses alpha losslessly and picks a filter).
    rgba = photo(37, 29, 13).convert("RGBA")
    rgba.putalpha(gradient_noise(37, 29, True, 14).getchannel("A"))
    save("lossy_alpha", rgba, quality=80)
    save("lossy_alpha_m6", rgba, quality=60, method=6)
    for m in range(4):
        lossy_with_raw_alpha("lossy_rawalpha_f%d" % m, rgba, m)
    # Animation: 3 frames, different durations; frame 2 only changes a sub-rectangle,
    # frame 3 adds transparency.
    f1 = palette_image(40, 30, 12, 15, alpha=False).convert("RGBA")
    f2 = f1.copy()
    f2.paste((200, 30, 30, 255), (10, 8, 22, 18))
    f3 = f2.copy()
    f3.paste((0, 0, 0, 0), (0, 0, 14, 10))
    f3.paste((20, 220, 90, 255), (26, 20, 38, 28))
    save("anim_lossless", f1, save_all=True, append_images=[f2, f3], duration=[100, 250, 400],
         loop=0, lossless=True)
    # The same with "dispose to background" set on frames 1 and 2 (Pillow's encoder never sets it).
    chunks = parse_chunks(open(os.path.join(OUT, "anim_lossless.webp"), "rb").read())
    out, k = [], 0
    for cc, payload in chunks:
        if cc == b"ANMF":
            payload = bytearray(payload)
            if k < 2:
                payload[15] |= 1
            k += 1
        out.append(chunk(cc, bytes(payload)))
    write("anim_dispose", riff(out))
    save("anim_lossy", f1, save_all=True, append_images=[f2, f3], duration=[80, 120, 160],
         loop=0, quality=70)

    save("lossy_big", photo(200, 150, 30), quality=50, method=6)
    # Semi-transparent frames blended over each other (libwebp rounds blending slightly differently).
    b1 = gradient_noise(32, 24, True, 31, noise=4)
    b2 = Image.new("RGBA", (32, 24), (0, 0, 0, 0))
    b2.paste((30, 60, 250, 128), (4, 4, 28, 20))
    b3 = b2.copy()
    b3.paste((250, 200, 10, 77), (0, 10, 32, 24))
    save("anim_blend", b1, save_all=True, append_images=[b2, b3], duration=[30, 60, 90], loop=0,
         lossless=True)
    # The same with blending forced on and no disposal: semi-transparent over semi-transparent.
    chunks = parse_chunks(open(os.path.join(OUT, "anim_blend.webp"), "rb").read())
    out = []
    for cc, payload in chunks:
        if cc == b"ANMF":
            payload = bytearray(payload)
            payload[15] = 0
        out.append(chunk(cc, bytes(payload)))
    write("anim_blend_forced", riff(out))

    # Tiny fixtures (24x16) meant to be committed with the repo's tests.
    save("tiny_lossless", gradient_noise(24, 16, True, 20, noise=6), lossless=True, exact=True)
    save("tiny_pal", palette_image(24, 16, 3, 21), lossless=True)
    save("tiny_lossy", photo(24, 16, 22), quality=80)
    tiny = photo(24, 16, 23).convert("RGBA")
    tiny.putalpha(gradient_noise(24, 16, True, 24).getchannel("A"))
    save("tiny_lossy_alpha", tiny, quality=80)
    t1 = palette_image(24, 16, 4, 25).convert("RGBA")
    t2 = t1.copy()
    t2.paste((255, 0, 0, 255), (4, 4, 12, 10))
    t3 = t2.copy()
    t3.paste((0, 0, 0, 0), (14, 6, 24, 16))
    save("tiny_anim", t1, save_all=True, append_images=[t2, t3], duration=[50, 100, 150],
         loop=0, lossless=True)


if __name__ == "__main__":
    main()
