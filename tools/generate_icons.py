#!/usr/bin/env python3
"""Draw RGX Terrain Type Display's original biome icons as 64x64 RGBA TGA files.

Requires Pillow. The source shapes are deliberately simple, high-contrast and
readable at HUD size. No Blizzard or competitor artwork is used.
"""

from pathlib import Path
from PIL import Image, ImageDraw

SCALE = 4
SIZE = 64 * SCALE
OUT = Path(__file__).resolve().parent.parent / "media" / "icons"

BIOMES = {
    "forest": "58be81",
    "marsh": "6b8e4e",
    "wasteland": "c2a15a",
    "desert": "e8c15a",
    "snowy": "9be8ff",
    "mountain": "a98a7a",
    "haunted": "9d6bc8",
    "underground": "8a8a8a",
    "volcanic": "ff6b35",
    "city": "ffd700",
}


def rgb(value):
    return tuple(int(value[index:index + 2], 16) for index in (0, 2, 4))


def mix(color, other, amount):
    return tuple(round(a * (1 - amount) + b * amount) for a, b in zip(color, other))


def canvas(color):
    image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    dark = mix(color, (7, 10, 14), 0.78)
    draw.rounded_rectangle((8, 8, SIZE - 8, SIZE - 8), radius=42,
                           fill=dark + (255,), outline=color + (255,), width=8)
    draw.rounded_rectangle((22, 22, SIZE - 22, SIZE - 22), radius=30,
                           outline=mix(color, (255, 255, 255), 0.15) + (170,), width=3)
    return image, draw


def line(draw, points, fill=(245, 248, 250, 255), width=14):
    draw.line(points, fill=fill, width=width, joint="curve")


def forest(draw, accent):
    white = (242, 250, 244, 255)
    draw.rectangle((116, 142, 140, 208), fill=white)
    for box in ((70, 42, 186, 150), (52, 84, 164, 174), (94, 78, 206, 180)):
        draw.ellipse(box, fill=mix(accent, (255, 255, 255), 0.30) + (255,), outline=white, width=5)


def marsh(draw, accent):
    white = (241, 248, 230, 255)
    for x, top in ((82, 58), (126, 40), (170, 70)):
        line(draw, ((x, 190), (x, top)), white, 9)
        draw.ellipse((x - 13, top - 18, x + 13, top + 30), fill=mix(accent, (255, 255, 255), 0.25) + (255,))
    for y in (166, 194):
        draw.arc((42, y - 20, 214, y + 26), 5, 175, fill=white, width=10)


def wasteland(draw, accent):
    white = (250, 242, 220, 255)
    draw.polygon(((44, 174), (84, 86), (122, 118), (170, 60), (216, 174)),
                 fill=mix(accent, (0, 0, 0), 0.18) + (255,), outline=white)
    line(draw, ((126, 116), (112, 150), (136, 168), (122, 208)), white, 10)
    line(draw, ((112, 150), (78, 164)), white, 8)
    line(draw, ((136, 168), (174, 184)), white, 8)


def desert(draw, accent):
    white = (255, 249, 222, 255)
    draw.ellipse((158, 38, 206, 86), fill=white)
    draw.pieslice((22, 94, 236, 260), 180, 355, fill=mix(accent, (255, 255, 255), 0.18) + (255,), outline=white, width=6)
    draw.arc((0, 132, 190, 252), 190, 345, fill=white, width=12)


def snowy(draw, accent):
    white = (244, 253, 255, 255)
    center = (128, 126)
    import math
    for degrees in (0, 60, 120):
        angle = math.radians(degrees)
        dx, dy = math.cos(angle) * 82, math.sin(angle) * 82
        line(draw, ((center[0] - dx, center[1] - dy), (center[0] + dx, center[1] + dy)), white, 11)
        for sign in (-1, 1):
            x, y = center[0] + sign * dx * 0.62, center[1] + sign * dy * 0.62
            for branch in (-1, 1):
                a = angle + (0 if sign > 0 else math.pi) + branch * math.pi / 4
                line(draw, ((x, y), (x - math.cos(a) * 28, y - math.sin(a) * 28)), white, 8)
    draw.ellipse((113, 111, 143, 141), fill=mix(accent, (255, 255, 255), 0.45) + (255,))


def mountain(draw, accent):
    white = (250, 246, 242, 255)
    draw.polygon(((34, 194), (106, 58), (152, 130), (180, 88), (226, 194)),
                 fill=mix(accent, (0, 0, 0), 0.12) + (255,), outline=white)
    draw.polygon(((77, 108), (106, 58), (132, 98), (112, 90), (102, 112), (94, 94)), fill=white)
    draw.polygon(((160, 120), (180, 88), (200, 120), (184, 110), (176, 124)), fill=white)


def haunted(draw, accent):
    white = (248, 239, 255, 255)
    draw.pieslice((62, 38, 194, 196), 180, 360, fill=white)
    draw.rectangle((62, 112, 194, 176), fill=white)
    draw.polygon(((62, 160), (62, 202), (88, 182), (112, 204), (136, 182), (164, 204), (194, 178), (194, 160)), fill=white)
    dark = mix(accent, (0, 0, 0), 0.65) + (255,)
    draw.ellipse((88, 102, 112, 136), fill=dark)
    draw.ellipse((144, 102, 168, 136), fill=dark)


def underground(draw, accent):
    white = (245, 245, 248, 255)
    draw.arc((38, 42, 218, 228), 180, 360, fill=white, width=18)
    line(draw, ((48, 134), (48, 202)), white, 18)
    line(draw, ((208, 134), (208, 202)), white, 18)
    draw.polygon(((128, 82), (158, 126), (128, 196), (98, 126)),
                 fill=mix(accent, (210, 225, 255), 0.45) + (255,), outline=white)
    line(draw, ((128, 88), (128, 190)), white, 5)


def volcanic(draw, accent):
    white = (255, 244, 229, 255)
    draw.polygon(((38, 202), (94, 98), (112, 108), (144, 108), (162, 98), (220, 202)),
                 fill=mix(accent, (0, 0, 0), 0.28) + (255,), outline=white)
    draw.polygon(((112, 110), (102, 148), (128, 168), (120, 202), (150, 202), (154, 158), (136, 140), (144, 110)),
                 fill=mix(accent, (255, 230, 80), 0.45) + (255,))
    for box in ((72, 42, 96, 66), (116, 28, 144, 56), (164, 48, 186, 70)):
        draw.ellipse(box, fill=white)


def city(draw, accent):
    white = (255, 250, 226, 255)
    draw.rectangle((54, 106, 202, 202), fill=mix(accent, (0, 0, 0), 0.20) + (255,), outline=white, width=7)
    for x in (54, 104, 154):
        draw.rectangle((x, 64, x + 48, 116), fill=mix(accent, (0, 0, 0), 0.20) + (255,), outline=white, width=7)
        draw.rectangle((x + 14, 48, x + 32, 72), fill=white)
    draw.rounded_rectangle((108, 142, 148, 202), radius=16, fill=mix(accent, (0, 0, 0), 0.70) + (255,))


DRAWERS = {
    "forest": forest, "marsh": marsh, "wasteland": wasteland,
    "desert": desert, "snowy": snowy, "mountain": mountain,
    "haunted": haunted, "underground": underground,
    "volcanic": volcanic, "city": city,
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    sheet = Image.new("RGBA", (64 * 5, 64 * 2), (20, 22, 26, 255))
    for index, (name, hex_color) in enumerate(BIOMES.items()):
        color = rgb(hex_color)
        image, draw = canvas(color)
        DRAWERS[name](draw, color)
        image = image.resize((64, 64), Image.Resampling.LANCZOS)
        image.save(OUT / f"{name}.tga", "TGA")
        sheet.alpha_composite(image, ((index % 5) * 64, (index // 5) * 64))
    sheet.save("/tmp/opencode/ttd-icon-sheet.png")
    print(f"wrote {len(BIOMES)} icons to {OUT}")


if __name__ == "__main__":
    main()
