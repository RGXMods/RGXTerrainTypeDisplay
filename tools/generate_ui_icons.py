#!/usr/bin/env python3
"""Generate the addon's UI action glyphs as 64x64 RGBA TGA files.

This is not terrain artwork: terrain uses Blizzard's in-game zone textures.
The debugging bug glyph is rendered white on transparent for the Options
header and Debug page.
"""

import subprocess
import tempfile
from pathlib import Path

from PIL import Image

SIZE = 256
OUT = Path(__file__).resolve().parent.parent / "media"
SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
<g fill="none" stroke="#ffffff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
  <path d="M8.5 7V6a3.5 3.5 0 0 1 7 0v1M9.6 3.5l-2-2m6.8 2 2-2"/>
  <path d="M6.5 10 3 7.5m3 6H2.5m4 3.5L3 20m14.5-10L21 7.5m-3 6h3.5m-4 3.5L21 20"/>
  <rect x="6.5" y="7" width="11" height="14" rx="5.5"/>
  <path d="M12 11v6.5"/>
</g>
</svg>
"""


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        svg_path = Path(tmp) / "debug-bug.svg"
        png_path = Path(tmp) / "debug-bug.png"
        svg_path.write_text(SVG, encoding="utf-8")
        subprocess.run([
            "rsvg-convert", "-w", str(SIZE), "-h", str(SIZE),
            "-o", str(png_path), str(svg_path),
        ], check=True)
        image = Image.open(png_path).convert("RGBA")
        image = image.resize((64, 64), Image.Resampling.LANCZOS)
        image.save(OUT / "debug-bug.tga", "TGA")
    print(f"wrote debug-bug.tga to {OUT}")


if __name__ == "__main__":
    main()
