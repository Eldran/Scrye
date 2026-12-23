#!/usr/bin/env python3
"""Regenerate every Scrye icon file from the two SVG masters in this folder.

    scrye.svg         the icon, used from 32 px up
    scrye-small.svg   the same idea with less in it, for 16-24 px (title bar, tray)

Run from anywhere: python3 packaging/icons/make-icons.py
Needs rsvg-convert (librsvg), ImageMagick's convert, and Pillow. The generated files are
committed, so this only has to run when the artwork changes.
"""
import io
import pathlib
import subprocess
import tempfile

from PIL import Image

here = pathlib.Path(__file__).resolve().parent
root = here.parent.parent
full, small = here / "scrye.svg", here / "scrye-small.svg"


def render(px: int) -> Image.Image:
    src = small if px <= 24 else full
    png = subprocess.run(["rsvg-convert", "-w", str(px), "-h", str(px), str(src)],
                         check=True, capture_output=True).stdout
    return Image.open(io.BytesIO(png)).convert("RGBA")


def mac(px: int) -> Image.Image:
    """Mac icons sit inside a margin: the tile is 824 of the 1024 canvas."""
    tile = round(px * 824 / 1024)
    tile += (px - tile) % 2          # keep it centred on whole pixels
    canvas = Image.new("RGBA", (px, px))
    canvas.paste(render(tile), ((px - tile) // 2,) * 2)
    return canvas


# Windows: 256 stored as PNG, the rest as bitmaps, which is what convert does by itself.
ico = root / "src/Scrye.App/Assets/scrye.ico"
ico.parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as tmp:
    names = []
    for px in (16, 20, 24, 32, 40, 48, 64, 256):
        names.append(f"{tmp}/{px}.png")
        render(px).save(names[-1])
    subprocess.run(["convert", *names, str(ico)], check=True)

# Linux: one PNG for the menu entry; the SVG master is there for anyone packaging it.
linux = root / "packaging/linux"
linux.mkdir(parents=True, exist_ok=True)
render(256).save(linux / "scrye.png")

# macOS: 16 and 32 pt are covered by their @2x entries.
macos = root / "packaging/macos"
macos.mkdir(parents=True, exist_ok=True)
sizes = (32, 64, 128, 256, 512)
mac(1024).save(macos / "Scrye.icns", append_images=[mac(px) for px in sizes])
