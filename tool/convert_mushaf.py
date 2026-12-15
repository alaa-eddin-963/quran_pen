"""Converts the King Fahd Complex Madinah Mushaf (Hafs) Illustrator files
into the page images the app loads.

Source: the official download from https://dm.qurancomplex.gov.sa
("1441-AI-hafs.zip": 604 PDF-compatible .ai files, NNN___Hafs39__DM.ai).

Usage (from the project root; requires PyMuPDF and Pillow):
    py tool/convert_mushaf.py <path/to/1441-AI-hafs.zip> [--width 1700] [--colours 32]

Writes assets/mushaf/page_001.webp … page_604.webp. Pages are rasterised
exactly as published (no cropping, recolouring or other edits) and the
script fails if any page is missing or has a different page size, since the
annotation coordinate system relies on every page sharing one aspect ratio.
"""
import argparse
import io
import re
import sys
import zipfile
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import pymupdf
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "mushaf"
PAGE_COUNT = 604
NAME = re.compile(r"(?:^|/)(\d{3})___Hafs.*\.ai$", re.IGNORECASE)


def render(args):
    number, data, width, colours = args
    page = pymupdf.open(stream=data, filetype="pdf")[0]
    w_pt, h_pt = page.rect.width, page.rect.height
    zoom = width / w_pt
    pix = page.get_pixmap(matrix=pymupdf.Matrix(zoom, zoom), alpha=False)
    img = Image.frombytes("RGB", (pix.width, pix.height), pix.samples)
    # Mushaf pages use a handful of flat colours. Reducing to a small palette
    # (no dithering) and storing losslessly keeps every diacritic edge exact,
    # with no lossy-compression softening, at about the size of lossy WebP.
    img = img.quantize(colours, dither=Image.Dither.NONE).convert("RGB")
    buf = io.BytesIO()
    img.save(buf, "WEBP", lossless=True, quality=100, method=6)
    (OUT / f"page_{number:03d}.webp").write_bytes(buf.getvalue())
    return number, (round(w_pt, 2), round(h_pt, 2)), img.size, buf.tell()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("zip", type=Path)
    ap.add_argument("--width", type=int, default=1700)
    ap.add_argument("--colours", type=int, default=32)
    a = ap.parse_args()

    jobs = {}
    with zipfile.ZipFile(a.zip) as z:
        for info in z.infolist():
            m = NAME.search(info.filename)
            if m:
                jobs[int(m.group(1))] = z.read(info)
    missing = sorted(set(range(1, PAGE_COUNT + 1)) - set(jobs))
    if missing:
        print(f"ERROR: missing pages {missing[:20]}", file=sys.stderr)
        return 1

    OUT.mkdir(parents=True, exist_ok=True)
    results = []
    with ProcessPoolExecutor() as pool:
        for r in pool.map(
            render,
            ((n, jobs[n], a.width, a.colours) for n in sorted(jobs)),
            chunksize=4,
        ):
            results.append(r)
            if r[0] % 50 == 0:
                print(f"  page {r[0]}/{PAGE_COUNT}", flush=True)

    sizes_pt = {r[1] for r in results}
    sizes_px = {r[2] for r in results}
    total = sum(r[3] for r in results)
    print(f"pages: {len(results)}  total: {total / 1024 / 1024:.1f} MB  "
          f"avg: {total / len(results) / 1024:.0f} KB")
    print(f"page size (pt): {sizes_pt}")
    print(f"image size (px): {sizes_px}")
    if len(sizes_pt) != 1:
        print("ERROR: pages have different sizes", file=sys.stderr)
        return 1
    (w, h), = sizes_pt
    print(f"aspect ratio (w/h): {w / h:.6f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
