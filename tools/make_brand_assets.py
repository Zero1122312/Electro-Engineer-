#!/usr/bin/env python3
"""Generate Electro Engineer launch brand assets (Phase 12).

Draws the app icon (deep-teal rounded square, panel glyph + amber
bolt) and splash art with PIL, writes:
  - mobile/assets/brand/icon-1024.png (master)
  - mobile/assets/brand/icon-foreground-432.png (adaptive fg)
  - mobile/assets/brand/splash-1024.png
  - mobile/android/app/src/main/res/mipmap-*/ic_launcher.png
  - mobile/android/app/src/main/res/drawable-nodpi/splash_image.png

Run from the repo root:  python tools/make_brand_assets.py
"""
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
TEAL = (0, 105, 92)        # app seed 0xFF00695C
TEAL_DARK = (0, 77, 64)
AMBER = (255, 193, 7)      # bolt / L2 amber
WHITE = (255, 255, 255)
PANEL = (224, 242, 241)    # pale teal panel face
INK = (0, 60, 50)


def draw_icon(size: int, rounded: bool = True) -> Image.Image:
    """Panel glyph with breaker rows + amber bolt, teal ground."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = size / 1024
    if rounded:
        d.rounded_rectangle([0, 0, size - 1, size - 1],
                            radius=int(220 * u), fill=TEAL)
    else:
        d.rectangle([0, 0, size - 1, size - 1], fill=TEAL)
    # panel enclosure
    px, py, pw, ph = 212 * u, 172 * u, 600 * u, 680 * u
    d.rounded_rectangle([px, py, px + pw, py + ph], radius=int(48 * u),
                        fill=PANEL, outline=INK, width=max(2, int(14 * u)))
    # incomer
    d.rounded_rectangle([px + 60 * u, py + 56 * u, px + 240 * u, py + 176 * u],
                        radius=int(20 * u), fill=INK)
    # breaker rows (phase colors L1 red, L2 amber, L3 blue)
    colors = [(211, 47, 47), AMBER, (21, 101, 192), (211, 47, 47),
              AMBER, (21, 101, 192)]
    for i, c in enumerate(colors):
        x = px + 60 * u + i * 82 * u
        d.rounded_rectangle([x, py + 250 * u, x + 62 * u, py + 400 * u],
                            radius=int(14 * u), fill=c, outline=INK,
                            width=max(2, int(8 * u)))
        d.rectangle([x + 22 * u, py + 300 * u, x + 40 * u, py + 350 * u],
                    fill=WHITE)
    # busbar line
    d.line([px + 60 * u, py + 470 * u, px + 540 * u, py + 470 * u],
           fill=INK, width=max(2, int(16 * u)))
    # amber bolt bottom-right
    bx, by = px + 330 * u, py + 490 * u
    bolt = [(bx + 90 * u, by), (bx, by + 150 * u), (bx + 70 * u, by + 150 * u),
            (bx + 30 * u, by + 280 * u), (bx + 170 * u, by + 110 * u),
            (bx + 100 * u, by + 110 * u)]
    d.polygon(bolt, fill=AMBER, outline=INK, width=max(2, int(10 * u)))
    return img


def draw_splash(size: int = 1024) -> Image.Image:
    img = Image.new("RGBA", (size, size), TEAL_DARK + (255,))
    d = ImageDraw.Draw(img)
    icon = draw_icon(640, rounded=True)
    img.paste(icon, ((size - 640) // 2, (size - 640) // 2 - 60), icon)
    # simple bars suggesting a load chart under the icon
    u = size / 1024
    base = 820 * u
    for i, h in enumerate([60, 110, 80, 140, 100]):
        x = 332 * u + i * 76 * u
        d.rounded_rectangle([x, base - h * u, x + 48 * u, base],
                            radius=int(10 * u), fill=AMBER)
    return img


def main() -> None:
    brand = ROOT / "mobile/assets/brand"
    brand.mkdir(parents=True, exist_ok=True)
    master = draw_icon(1024)
    master.save(brand / "icon-1024.png")
    fg = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    inner = draw_icon(300, rounded=True)
    fg.paste(inner, (66, 66), inner)
    fg.save(brand / "icon-foreground-432.png")
    splash = draw_splash()
    splash.save(brand / "splash-1024.png")

    res = ROOT / "mobile/android/app/src/main/res"
    for folder, px in [("mipmap-mdpi", 48), ("mipmap-hdpi", 72),
                       ("mipmap-xhdpi", 96), ("mipmap-xxhdpi", 144),
                       ("mipmap-xxxhdpi", 192)]:
        out = res / folder / "ic_launcher.png"
        master.resize((px, px), Image.LANCZOS).save(out)
        print("wrote", out)
    nodpi = res / "drawable-nodpi"
    nodpi.mkdir(exist_ok=True)
    splash.resize((512, 512), Image.LANCZOS).save(nodpi / "splash_image.png")
    print("wrote", nodpi / "splash_image.png")
    print("brand assets in", brand)


if __name__ == "__main__":
    main()
