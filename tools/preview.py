"""Paints what tools/preview.lua wrote: the addon's windows as the game would draw them, near enough to check the layout
without it (the game's own title font and icons are not at hand: Georgia and made up pictures stand in).

  python tools/preview.py advances tests/advances.lua  the fonts' letter widths, for the tests' mock and preview.lua
  python tools/preview.py paint <folder> [scale]       every <name>.json of the folder to <name>.png, cut to what is drawn

Needs Pillow.
"""
import colorsys
import functools
import glob
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont, ImageChops

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TITLE = "C:/Windows/Fonts/georgia.ttf"
FONTS = {n: os.path.join(ROOT, "Media", "Fonts", n) for n in ("Inter-Regular.ttf", "Inter-SemiBold.ttf")}
CHARS = "".join(map(chr, range(32, 127))) + "".join(map(chr, range(0x400, 0x460))) + "«»—–…·→’“”"


def advances(path):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("-- The width of each letter in the addon's fonts for a size of 1 (tools/preview.py); other stands for the title font.\nreturn {\n")
        for key, file in [*FONTS.items(), ("other", TITLE)]:
            font = ImageFont.truetype(file, 200)
            f.write("\t[%s] = {" % json.dumps(key))
            for c in CHARS:
                f.write(" [%s] = %.4f," % (json.dumps(c, ensure_ascii=False), font.getlength(c) / 200))
            f.write(" },\n")
        f.write("}\n")


@functools.lru_cache(None)
def texture(file):
    file = file.replace("\\", "/")
    if "/Media/" in file:
        base = os.path.join(ROOT, "Media", file.split("/Media/")[1])
        for ext in (".tga", ".blp"):
            if os.path.exists(base + ext):
                return Image.open(base + ext).convert("RGBA")
        raise SystemExit("no texture " + base)
    if file.startswith("item:") or "/Icons/" in file:
        # A made up icon: its colour by the name.
        n = sum(ord(c) * (i + 7) for i, c in enumerate(file))
        im = Image.new("RGBA", (64, 64))
        d = ImageDraw.Draw(im)
        for y in range(64):
            c = colorsys.hsv_to_rgb((n % 97) / 97, 0.55, 0.25 + 0.5 * y / 64)
            d.line([(0, y), (64, y)], fill=tuple(int(x * 255) for x in c) + (255,))
        return im
    if "CLASSES" in file:
        return Image.new("RGBA", (64, 64), (150, 140, 170, 255))
    return None


def crop(im, l, r, t, b, size, k=Image.BICUBIC):
    w, h = im.size
    return im.transform(size, Image.EXTENT, (l * w, t * h, r * w, b * h), k)


def paint(path, scale):
    data = json.load(open(path, encoding="utf-8"))
    ops = data["ops"]
    size = (int(data["w"] * scale), int(data["h"] * scale))
    canvas = Image.new("RGBA", size, (58, 66, 62, 255))
    seen = [size[0], size[1], 0, 0]
    px = lambda v: int(round(v * scale))

    def put(layer, x, y, clip):
        if clip:
            m = Image.new("L", layer.size, 0)
            ImageDraw.Draw(m).rectangle((px(clip[0]) - x, px(clip[1]) - y, px(clip[2]) - x - 1, px(clip[3]) - y - 1), fill=255)
            layer.putalpha(ImageChops.multiply(layer.getchannel("A"), m))
        if x < 0 or y < 0:
            layer = layer.crop((max(0, -x), max(0, -y), layer.width, layer.height))
            x, y = max(0, x), max(0, y)
        if layer.width and layer.height and x < size[0] and y < size[1]:
            canvas.alpha_composite(layer, (x, y))
        seen[0], seen[1] = min(seen[0], x), min(seen[1], y)
        seen[2], seen[3] = max(seen[2], x + layer.width), max(seen[3], y + layer.height)

    for op in ops:
        x0, y0, x1, y1 = (px(v) for v in op["at"])
        if op["kind"] == "tex":
            w, h = x1 - x0, y1 - y0
            if w <= 0 or h <= 0:
                continue
            c = op["coords"]
            im = texture(op["file"])
            layer = crop(im, c[0], c[1], c[2], c[3], (w, h)) if im else Image.new("RGBA", (w, h), (255,) * 4)
            r, g, b, a = layer.split()
            if "low" in op:
                lo, hi = op["low"], op["high"]
                ramp = Image.linear_gradient("L").resize((w, h))
                def mix(ch, i):
                    lut = [max(0, min(255, int(255 * (hi[i] + (lo[i] - hi[i]) * v / 255)))) for v in range(256)]
                    return ImageChops.multiply(ch, ramp.point(lut))
                r, g, b, a = mix(r, 0), mix(g, 1), mix(b, 2), mix(a, 3)
            else:
                r, g, b, a = (ch.point([int(v * max(0, min(1, k))) for v in range(256)]) for ch, k in zip((r, g, b, a), op["color"]))
            for m in op["masks"]:
                mx0, my0, mx1, my1 = m["at"]
                l, t, rr, bb = op["at"]
                mi = texture(m["file"]).getchannel("A")
                ex = ((l - mx0) / (mx1 - mx0), (rr - mx0) / (mx1 - mx0), (t - my0) / (my1 - my0), (bb - my0) / (my1 - my0))
                a = ImageChops.multiply(a, crop(mi, ex[0], ex[1], ex[2], ex[3], (w, h)))
            put(Image.merge("RGBA", (r, g, b, a)), x0, y0, op["clip"])
        else:
            file = FONTS.get(op["font"].replace("\\", "/").split("/")[-1], TITLE)
            font = ImageFont.truetype(file, max(1, round(op["size"] * scale)))
            asc, desc = font.getmetrics()
            lh = op["size"] * 1.21 * scale
            wbox, total = x1 - x0, lh * len(op["lines"])
            col = tuple(int(255 * max(0, min(1, v))) for v in op["color"])
            up = int(lh)  # room over the first line and under the last: letters may reach out of theirs
            layer = Image.new("RGBA", (max(1, wbox + 8), int(total) + 2 * up), (0, 0, 0, 0))
            d = ImageDraw.Draw(layer)
            for i, line in enumerate(op["lines"]):
                parts, tw = [], 0
                for p in line:
                    if "icon" in p:
                        parts.append((p, tw))
                        tw += p["w"] * scale
                        continue
                    s = p["text"]
                    if op["cut"]:
                        while s and tw + font.getlength(s + "...") > wbox:
                            s = s[:-1]
                        s = s + "..." if s != p["text"] else s
                    parts.append(({"text": s, "color": p["color"]}, tw))
                    tw += font.getlength(s)
                x = 0 if op["justify"] == "LEFT" else wbox - tw if op["justify"] == "RIGHT" else (wbox - tw) / 2
                mid = up + lh * (i + 0.5)
                for p, at in parts:
                    if "icon" in p:
                        f = p["spec"].split(":")
                        im = texture(p["icon"])
                        if im:
                            s = max(1, round(p["w"] * scale))
                            im = im.resize((s, s), Image.BICUBIC)
                            tint = tuple(int(v) for v in f[-3:]) if len(f) >= 13 else (255, 255, 255)
                            layer.alpha_composite(Image.merge("RGBA", (*Image.new("RGB", im.size, tint).split(), im.getchannel("A"))),
                                                  (max(0, int(x + at)), max(0, int(mid - s / 2))))
                        continue
                    c = tuple(int(p["color"][k:k + 2], 16) for k in (0, 2, 4)) + (col[3],) if p["color"] else col
                    d.text((x + at, mid - (asc + desc) / 2), p["text"], font=font, fill=c)
            put(layer, x0, int(round((y0 + y1) / 2 - total / 2)) - up, op["clip"])
    pad = 14
    box = (max(0, seen[0] - pad), max(0, seen[1] - pad), min(size[0], seen[2] + pad), min(size[1], seen[3] + pad))
    canvas.crop(box).convert("RGB").save(path[:-5] + ".png")


if __name__ == "__main__":
    if sys.argv[1] == "advances":
        advances(sys.argv[2])
    else:
        for p in sorted(glob.glob(os.path.join(sys.argv[2], "*.json"))):
            paint(p, float(sys.argv[3]) if len(sys.argv) > 3 else 1.5)
