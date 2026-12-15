"""Generates the app's icons from the logo sheet in assets/icons.

Usage (from the project root, requires Pillow):
    py tool/generate_icons.py

Source: "assets/icons/Quran Pen Logo Collection.png" (top-left tile = app
icon). The gold/cream emblem is keyed out of the green tile and re-composed
on a clean emerald background, so every output has crisp edges and the
correct transparency:

* assets/icons/app_logo.png                     in-app logo (rounded tile)
* android/.../mipmap-*/ic_launcher.png          legacy launcher icon
* android/.../mipmap-*/ic_launcher_foreground.png / _monochrome.png
* android/.../mipmap-anydpi-v26/ic_launcher.xml adaptive + themed icon
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SHEET = ROOT / "assets" / "icons" / "Quran Pen Logo Collection.png"
RES = ROOT / "android" / "app" / "src" / "main" / "res"

# Measured on the sheet: the emblem inside the top-left app-icon tile.
EMBLEM_BOX = (141, 104, 631, 589)
PAD = 10

# Brand colours (match lib/core/theme/app_theme.dart).
EMERALD = (11, 93, 67)
EMERALD_DEEP = (3, 60, 42)

DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def emblem() -> Image.Image:
    """Gold/cream emblem on a transparent background."""
    sheet = Image.open(SHEET).convert("RGB")
    x0, y0, x1, y1 = EMBLEM_BOX
    crop = sheet.crop((x0 - PAD, y0 - PAD, x1 + PAD, y1 + PAD))
    out = Image.new("RGBA", crop.size)
    src, dst = crop.load(), out.load()
    lo, hi = 35, 105  # red channel: tile green ~0-10, gold/cream 140-250
    for y in range(crop.height):
        for x in range(crop.width):
            r, g, b = src[x, y]
            a = min(max((r - lo) / (hi - lo), 0.0), 1.0)
            dst[x, y] = (r, g, b, round(a * 255))
    return out.crop(out.getbbox())


def fit(img: Image.Image, box: int) -> Image.Image:
    s = box / max(img.size)
    return img.resize((round(img.width * s), round(img.height * s)), Image.LANCZOS)


def gradient(size: int) -> Image.Image:
    g = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(g)
    for y in range(size):
        t = y / (size - 1)
        d.line(
            [(0, y), (size, y)],
            fill=tuple(round(a + (b - a) * t) for a, b in zip(EMERALD, EMERALD_DEEP)),
        )
    return g


def rounded_tile(mark: Image.Image, size: int, inset: float, radius: float,
                 emblem_ratio: float) -> Image.Image:
    """Emerald rounded square with the emblem centred; transparent corners."""
    ss = 4  # supersample the mask for smooth corners
    big = size * ss
    mask = Image.new("L", (big, big), 0)
    m = round(big * inset)
    ImageDraw.Draw(mask).rounded_rectangle(
        (m, m, big - m - 1, big - m - 1), radius=round(big * radius), fill=255
    )
    mask = mask.resize((size, size), Image.LANCZOS)
    tile = gradient(size).convert("RGBA")
    tile.putalpha(mask)
    e = fit(mark, round(size * emblem_ratio))
    tile.alpha_composite(e, ((size - e.width) // 2, (size - e.height) // 2))
    return tile


def adaptive_foreground(mark: Image.Image, size: int) -> Image.Image:
    """108dp canvas; emblem kept inside the 66dp safe-zone circle."""
    fg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    e = fit(mark, round(size * 0.54))
    fg.alpha_composite(e, ((size - e.width) // 2, (size - e.height) // 2))
    return fg


def monochrome(fg: Image.Image) -> Image.Image:
    """Android 13 themed icon: only alpha matters, the OS tints it."""
    mono = Image.new("RGBA", fg.size, (255, 255, 255, 0))
    mono.putalpha(fg.getchannel("A"))
    return mono


def main() -> None:
    mark = emblem()
    master = rounded_tile(mark, 1024, inset=0.0, radius=0.22, emblem_ratio=0.70)
    logo = master.resize((512, 512), Image.LANCZOS)
    logo.save(ROOT / "assets" / "icons" / "app_logo.png", optimize=True)

    legacy = rounded_tile(mark, 1024, inset=0.04, radius=0.20, emblem_ratio=0.66)
    fg_master = adaptive_foreground(mark, 1024)
    for name, k in DENSITIES.items():
        d = RES / f"mipmap-{name}"
        d.mkdir(parents=True, exist_ok=True)
        legacy.resize((round(48 * k),) * 2, Image.LANCZOS).save(
            d / "ic_launcher.png", optimize=True)
        fg = fg_master.resize((round(108 * k),) * 2, Image.LANCZOS)
        fg.save(d / "ic_launcher_foreground.png", optimize=True)
        monochrome(fg).save(d / "ic_launcher_monochrome.png", optimize=True)

    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />\n'
        '</adaptive-icon>\n',
        encoding="utf-8",
    )
    (RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#%02X%02X%02X</color>\n'
        '</resources>\n' % EMERALD,
        encoding="utf-8",
    )

    # Previews for visual checking (not used by the app).
    preview = Image.new("RGBA", (1100, 420), (251, 248, 241, 255))
    preview.alpha_composite(logo.resize((300, 300)), (30, 60))
    dark = Image.new("RGBA", (330, 330), (18, 22, 20, 255))
    dark.alpha_composite(logo.resize((260, 260)), (35, 35))
    preview.alpha_composite(dark, (360, 45))
    circle = Image.new("L", (300, 300), 0)
    ImageDraw.Draw(circle).ellipse((0, 0, 299, 299), fill=255)
    adaptive = Image.new("RGBA", (300, 300), EMERALD + (255,))
    adaptive.alpha_composite(fg_master.resize((300, 300), Image.LANCZOS))
    adaptive.putalpha(circle)
    preview.alpha_composite(adaptive, (730, 60))
    preview.save(ROOT / "build" / "icon_preview.png")
    print("ok", mark.size)


if __name__ == "__main__":
    main()
