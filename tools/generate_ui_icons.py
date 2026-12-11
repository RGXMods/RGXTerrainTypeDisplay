#!/usr/bin/env python3
"""Generate the addon's UI action glyphs as 64x64 RGBA TGA files.

This is not terrain artwork: terrain uses Blizzard's in-game zone textures.
The one glyph here is the Material Design "build" wrench (Apache-2.0),
rendered white on transparent for the options header and Debug title bar.
"""

import subprocess
import tempfile
from pathlib import Path

from PIL import Image

SIZE = 256
OUT = Path(__file__).resolve().parent.parent / "media"
SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
<path fill="#ffffff" d="M22.7 19l-9.1-9.1c.9-2.3.4-5-1.5-6.9-2-2-5-2.4-7.4-1.3L9 6 6 9 1.6 4.7C.4 7.1.9 10.1 2.9 12.1c1.9 1.9 4.6 2.4 6.9 1.5l9.1 9.1c.4.4 1 .4 1.4 0l2.3-2.3c.5-.4.5-1.1.1-1.4z"/>
</svg>
"""


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        svg_path = Path(tmp) / "wrench.svg"
        png_path = Path(tmp) / "wrench.png"
        svg_path.write_text(SVG, encoding="utf-8")
        subprocess.run([
            "rsvg-convert", "-w", str(SIZE), "-h", str(SIZE),
            "-o", str(png_path), str(svg_path),
        ], check=True)
        image = Image.open(png_path).convert("RGBA")
        image = image.resize((64, 64), Image.Resampling.LANCZOS)
        image.save(OUT / "material-wrench.tga", "TGA")
    print(f"wrote material-wrench.tga to {OUT}")


if __name__ == "__main__":
    main()
