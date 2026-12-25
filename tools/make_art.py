"""Packs the pictures of the raids, their bosses and the specs into Media/Art, as the game's BLP2 textures (DXT1 with
mipmaps), from the guild site's own copies (simbot-hive, internal/web/static):

  raid-<key>.blp   512x512, the part of the raid's loading screen behind the window (its shape is the window's, WINDOW)
  thumb-<key>.blp  128x64, the same raid in the list (its shape is THUMB)
  bosses.blp       512x256, the bosses' faces in cells of 64, in the order of BOSSES
  spec-<key>.blp   256x256, the right part of a spec's picture, where the hero stands

Usage: python tools/make_art.py <folder of the site's static files>     (needs Pillow 11.2 or newer)
"""
import io
import os
import struct
import sys

from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Media", "Art")
WINDOW, THUMB = 760 / 620, 74 / 46
RAIDS = ["barrow", "hyjal", "onyxia", "mc", "bwl", "aq20", "aq40", "zg", "naxx"]
# Art.lua finds a boss's cell by the same order.
BOSSES = [1084, 3337, 3338, 3339, 3340, 3341, 3342, 3343, 3344, 3345, 3346, 3347, 3348, 3349, 3483, 3484, 3485, 3486,
          3487, 3488, 3489, 3490, 3491]
SPECS = {
    "warrior_dps": "warrior-fury", "warrior_protection": "warrior-protection", "paladin_holy": "paladin-holy",
    "paladin_protection": "paladin-protection", "paladin_retribution": "paladin-retribution",
    "priest_healer": "priest-holy", "priest_dps": "priest-shadow", "shaman_elemental": "shaman-elemental",
    "shaman_enhancement": "shaman-enhancement", "shaman_restoration": "shaman-restoration",
    "druid_balance": "druid-balance", "druid_feralcat": "druid-feral", "druid_feralbear": "druid-guardian",
    "druid_restoration": "druid-restoration", "hunter_dps": "hunter-marksmanship", "rogue_dps": "rogue-assassination",
    "mage_dps": "mage-arcane", "warlock_dps": "warlock-affliction",
}


def dxt1(im):
    b = io.BytesIO()
    im.save(b, "DDS", pixel_format="DXT1")
    return b.getvalue()[128:]


def blp(im, name):
    """BLP2: magic, type 1, encoding 2 (DXT), alpha 0 bits, alpha encoding 0 (DXT1), mipmaps, size, 16 offsets, 16
    lengths, an unused palette, then the mipmaps from the largest to 1x1."""
    im = im.convert("RGB")
    w, h = im.size
    mips = []
    mw, mh = w, h
    while True:
        level = im if (mw, mh) == (w, h) else im.resize((mw, mh), Image.LANCZOS)
        # A block is 4x4: the smallest levels are padded to one.
        if mw < 4 or mh < 4:
            level = level.resize((max(4, mw), max(4, mh)))
        mips.append(dxt1(level))
        if mw == 1 and mh == 1:
            break
        mw, mh = max(1, mw // 2), max(1, mh // 2)
    offsets, sizes, at = [0] * 16, [0] * 16, 148 + 1024
    for i, m in enumerate(mips):
        offsets[i], sizes[i] = at, len(m)
        at += len(m)
    head = b"BLP2" + struct.pack("<IBBBBII", 1, 2, 0, 0, 1, w, h) + struct.pack("<16I", *offsets) + struct.pack("<16I", *sizes)
    with open(os.path.join(OUT, name + ".blp"), "wb") as f:
        f.write(head + b"\0" * 1024 + b"".join(mips))


def cover(im, aspect, x=0.5, y=0.5):
    """The largest part of im of this shape; x and y say where it lies (0 left or top, 1 right or bottom)."""
    w, h = im.size
    cw, ch = (h * aspect, h) if w / h > aspect else (w, w / aspect)
    left, top = (w - cw) * x, (h - ch) * y
    return im.crop((round(left), round(top), round(left + cw), round(top + ch)))


def main(src):
    os.makedirs(OUT, exist_ok=True)

    def pic(name):
        return Image.open(os.path.join(src, name)).convert("RGB")

    for key in RAIDS:
        big = f"bg-{key}.webp"
        im = pic(big if os.path.exists(os.path.join(src, big)) else f"raid-{key}.jpg")
        blp(cover(im, WINDOW, 0.4).resize((512, 512), Image.LANCZOS), "raid-" + key)
        blp(cover(pic(f"raid-{key}.jpg"), THUMB, 0.5).resize((128, 64), Image.LANCZOS), "thumb-" + key)
    faces = Image.new("RGB", (512, 256))
    for i, enc in enumerate(BOSSES):
        faces.paste(pic(f"boss-{enc}.jpg").resize((64, 64), Image.LANCZOS), (i % 8 * 64, i // 8 * 64))
    blp(faces, "bosses")
    for key, name in SPECS.items():
        im = pic(f"spec-{name}.webp")
        w, h = im.size
        blp(im.crop((round(w * 0.42), 0, w, h)).resize((256, 256), Image.LANCZOS), "spec-" + key)


if __name__ == "__main__":
    main(sys.argv[1])
