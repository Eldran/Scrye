#!/usr/bin/env python3
"""Regenerate every Scrye icon file from the three SVG masters in this folder.

    scrye.svg         the icon, used from 32 px up
    scrye-small.svg   the same idea with less in it, for 16-24 px (title bar, tray)
    scrye-phone.svg   for the companion on a phone: the background runs to the edges and the
                      orb is smaller, because Android crops the icon to a circle

Run from anywhere: python3 packaging/icons/make-icons.py
Needs rsvg-convert (librsvg), ImageMagick's convert, and Pillow. The generated files are
committed, so this only has to run when the artwork changes.
"""
import base64
import io
import pathlib
import re
import subprocess
import tempfile
import textwrap

from PIL import Image

here = pathlib.Path(__file__).resolve().parent
root = here.parent.parent
full, small = here / "scrye.svg", here / "scrye-small.svg"
phone = here / "scrye-phone.svg"


def render(px: int, src: pathlib.Path | None = None) -> Image.Image:
    src = src or (small if px <= 24 else full)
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

# The phone companion: its three icons are literals in PwaAssets.cs, so they are replaced there.
cs = root / "src/Scrye.Companion.Server/Client/PwaAssets.cs"
text = cs.read_text(encoding="utf-8")


def put(name: str, body: str) -> None:
    global text
    text, n = re.subn(rf'({name} = (?:Convert\.FromBase64String\()?""")\n.*?\n("""|    """)',
                      lambda m: f"{m[1]}\n{body}\n{m[2]}", text, count=1, flags=re.S)
    assert n == 1, name


put("Icon", phone.read_text(encoding="utf-8").strip())
for px in (192, 512):
    buf = io.BytesIO()
    render(px, phone).convert("RGB").quantize(256, dither=Image.Dither.NONE).save(buf, "PNG", optimize=True)
    lines = textwrap.wrap(base64.b64encode(buf.getvalue()).decode(), 100)
    put(f"Icon{px}", "\n".join("    " + line for line in lines))
cs.write_text(text, encoding="utf-8", newline="\n")
