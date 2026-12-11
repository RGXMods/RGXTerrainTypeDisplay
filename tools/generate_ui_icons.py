#!/usr/bin/env python3
"""Generate the addon's UI action glyphs as 64x64 RGBA TGA files.

This is not terrain artwork: terrain uses Blizzard's in-game zone textures.
The single glyph here is the flat, single-colour material wrench used by the
options header diagnostics action.
"""

from pathlib import Path

from PIL import Image, ImageDraw

SCALE = 4
SIZE = 64 * SCALE
OUT = Path(__file__).resolve().parent.parent / "media"


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    white = (255, 255, 255, 255)
    clear = (0, 0, 0, 0)

    # Handle, round at the lower-left end (no key-ring hole).
    draw.line(((88, 174), (158, 104)), fill=white, width=28)
    draw.ellipse((66, 152, 122, 208), fill=white)

    # Open-end head: a solid disc with a wedge cut out of the top-right.
    head = (136, 36, 232, 132)
    draw.ellipse(head, fill=white)
    draw.line(((188, 80), (250, 14)), fill=clear, width=56)
    draw.line(((196, 90), (252, 56)), fill=clear, width=34)

    # Center the glyph's visible bounds so the header icon shares the version
    # line's optical baseline instead of floating above it.
    bounds = image.getbbox()
    if bounds:
        glyph = image.crop(bounds)
        image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        image.alpha_composite(glyph, (
            (SIZE - glyph.width) // 2,
            (SIZE - glyph.height) // 2,
        ))
    image = image.resize((64, 64), Image.Resampling.LANCZOS)
    image.save(OUT / "material-wrench.tga", "TGA")
    print(f"wrote material-wrench.tga to {OUT}")


if __name__ == "__main__":
    main()
