#!/usr/bin/env python3
"""Render *simulated* Löyly screenshots for watchOS and Wear OS.

These are illustrations drawn from the apps' layouts and a fixed sample
visit -- not captures from a simulator or a real watch. They exist so the
README can show the four screens before either port has run on hardware.
Replace them with real captures once the apps run on devices.

Usage: python3 tools/make_simulated_screenshots.py [output-dir]
Default output dir: screenshots/ next to this script's parent.
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

BLACK = (0, 0, 0)
WHITE = (255, 255, 255)
GRAY = (170, 170, 178)
CARD = (26, 26, 34)
ORANGE = (255, 128, 0)
ORANGE_DARK = (204, 85, 0)
BLUE = (40, 110, 255)
RED = (255, 59, 48)
GREEN = (52, 199, 89)
SHADE_SAUNA = (51, 26, 0)
SHADE_BREAK = (0, 17, 51)

# One consistent sample visit across every screen/platform.
HR_SERIES = [72, 74, 78, 88, 101, 112, 121, 126, 128, 124, 112, 98, 88, 84,
             86, 96, 110, 122, 131, 136, 133, 118, 102, 92, 87, 90, 104,
             118, 128, 132, 128]
PHASES = [0] * 3 + [1] * 6 + [0] * 5 + [1] * 6 + [0] * 5 + [1] * 6  # 0 break, 1 sauna
TEMP_SERIES = [31.0, 31.4, 32.0, 33.1, 34.4, 35.6, 36.5, 37.2, 37.6, 37.1,
               36.2, 35.1, 34.2, 33.8, 34.0, 34.9, 36.0, 37.1, 38.0, 38.5,
               38.3, 37.4, 36.3, 35.4, 34.8, 35.0, 36.1, 37.2, 38.1, 38.6, 38.6]


def font(size, bold=False):
    return ImageFont.truetype(FONT_BOLD if bold else FONT, size)


def text(d, xy, s, size, fill=WHITE, bold=False, anchor="mm"):
    d.text(xy, s, font=font(size, bold), fill=fill, anchor=anchor)


def flame(d, cx, cy, s, color=RED):
    d.polygon([(cx, cy - s), (cx + s * 0.7, cy + s * 0.25), (cx + s * 0.5, cy + s),
               (cx - s * 0.5, cy + s), (cx - s * 0.7, cy + s * 0.25)], fill=color)
    d.polygon([(cx, cy - s * 0.25), (cx + s * 0.33, cy + s * 0.5),
               (cx + s * 0.25, cy + s), (cx - s * 0.25, cy + s),
               (cx - s * 0.33, cy + s * 0.5)], fill=(255, 214, 0))


def heart(d, cx, cy, s, color=RED):
    d.ellipse([cx - s, cy - s * 0.75, cx, cy + s * 0.25], fill=color)
    d.ellipse([cx, cy - s * 0.75, cx + s, cy + s * 0.25], fill=color)
    d.polygon([(cx - s, cy - s * 0.1), (cx + s, cy - s * 0.1), (cx, cy + s)], fill=color)


def thermo(d, cx, cy, s, color=ORANGE):
    d.rounded_rectangle([cx - s * 0.25, cy - s, cx + s * 0.25, cy + s * 0.5],
                        radius=s * 0.25, fill=color)
    d.ellipse([cx - s * 0.5, cy + s * 0.25, cx + s * 0.5, cy + s * 1.25], fill=color)
    d.ellipse([cx - s * 0.25, cy + s * 0.5, cx + s * 0.25, cy + s], fill=WHITE)


def wind(d, cx, cy, s, color=GREEN):
    for dy, x1 in [(-0.5, 0.5), (0.25, 1.0), (1.0, 0.33)]:
        d.line([cx - s, cy + s * dy, cx + s * x1, cy + s * dy], fill=color, width=4)


def snow(d, cx, cy, s, color=BLUE):
    for i in range(3):
        a = i * math.pi / 3
        dx, dy = s * math.cos(a), s * math.sin(a)
        d.line([cx - dx, cy - dy, cx + dx, cy + dy], fill=color, width=4)
    d.ellipse([cx - 3, cy - 3, cx + 3, cy + 3], fill=color)


def dots(d, w, h, page, y=None):
    y = y or h - 18
    for i in range(4):
        x = w / 2 + (i - 1.5) * 20
        d.ellipse([x - 4, y - 4, x + 4, y + 4], fill=WHITE if i == page else (80, 80, 88))


def cards(d, w, y, temp_value):
    vals = [("128", "HR", RED, heart), ("--", "BRPM", GREEN, wind),
            (temp_value, "TEMP", ORANGE, thermo)]
    cw, ch = w * 0.29, 104
    for i, (v, lab, col, icon) in enumerate(vals):
        cx = w * (0.19 + 0.31 * i)
        d.rounded_rectangle([cx - cw / 2, y, cx + cw / 2, y + ch], radius=18, fill=CARD)
        icon(d, cx, y + 26, 13, col)
        text(d, (cx, y + 62), v, 34, col, bold=True)
        text(d, (cx, y + 90), lab, 16, GRAY)


def live(w, h, temp_value, toggle_label):
    img = Image.new("RGB", (w, h), BLACK)
    d = ImageDraw.Draw(img)
    band = int(h * 0.17)
    d.rectangle([0, 0, w, band], fill=ORANGE_DARK)
    d.rectangle([0, 0, w, band * 2 // 3], fill=ORANGE)
    flame(d, w * 0.15, band / 2, 16)
    flame(d, w * 0.85, band / 2, 16)
    text(d, (w / 2, band / 2), "SAUNA 3", 34, BLACK, bold=True)
    text(d, (w / 2, band + 58), "8:24", 76, WHITE, bold=True)
    text(d, (w / 2, band + 112), "total 34:10   sauna 19:40", 21, GRAY)
    cards(d, w, band + 140, temp_value)
    by = band + 140 + 122
    d.rounded_rectangle([w * 0.12, by, w * 0.88, by + 58], radius=29, fill=BLUE)
    text(d, (w / 2, by + 29), toggle_label, 26, WHITE, bold=True)
    dots(d, w, h, 0)
    return img


def chart(w, h, temp_value, with_temp_line):
    img = Image.new("RGB", (w, h), BLACK)
    d = ImageDraw.Draw(img)
    text(d, (w / 2, 42), "TEMP + HR" if with_temp_line else "HR chart", 26, WHITE, bold=True)
    x0, x1, y0, y1 = w * 0.10, w * 0.90, h * 0.20, h * 0.72
    n = len(HR_SERIES)
    for i in range(n):
        x = x0 + (x1 - x0) * i / n
        d.rectangle([x, y0, x + (x1 - x0) / n + 1, y1],
                    fill=SHADE_SAUNA if PHASES[i] else SHADE_BREAK)

    def series(data, lo, hi, color):
        pts = []
        for i, v in enumerate(data):
            x = x0 + (x1 - x0) * i / (n - 1)
            frac = max(0.0, min(1.0, (v - lo) / (hi - lo)))
            pts.append((x, y1 - frac * (y1 - y0)))
        d.line(pts, fill=color, width=5, joint="curve")

    if with_temp_line:
        series(TEMP_SERIES, 25, 45, ORANGE)
    series(HR_SERIES, 40, 150, RED)
    heart(d, w * 0.24, h * 0.80, 12)
    text(d, (w * 0.30, h * 0.80), "HR 128  (40-150)", 22, RED, anchor="lm")
    thermo(d, w * 0.24, h * 0.87, 12)
    label = f"temp {temp_value} C  (25-45)" if with_temp_line else "temp --.- C (no live sensor)"
    text(d, (w * 0.30, h * 0.87), label, 22, ORANGE, anchor="lm")
    dots(d, w, h, 1)
    return img


def rows_screen(w, h, title, color, icon, rows, page, inset=0.16):
    img = Image.new("RGB", (w, h), BLACK)
    d = ImageDraw.Draw(img)
    icon(d, w * (inset + 0.04), 52, 17, color)
    icon(d, w * (0.96 - inset), 52, 17, color)
    text(d, (w / 2, 52), title, 32, color, bold=True)
    y = h * 0.20
    step = (h * 0.72) / max(len(rows), 1)
    for lab, val in rows:
        text(d, (w * inset, y), lab, 24, GRAY, anchor="lm")
        text(d, (w * (1 - inset), y), val, 24, WHITE, anchor="rm")
        y += step
    dots(d, w, h, page)
    return img


def saunas(w, h, temp_max, breathing, inset=0.16):
    return rows_screen(w, h, "SAUNAS", ORANGE, flame, [
        ("entries", "3"), ("total", "19:40"), ("average", "6:33"),
        ("longest", "8:24"), ("HR avg/max", "121 / 136"),
        ("breathing", breathing), ("temp max", temp_max)], 2, inset)


def breaks(w, h, inset=0.16):
    return rows_screen(w, h, "BREAKS", BLUE, snow, [
        ("breaks", "3"), ("total", "14:30"), ("average", "4:50"),
        ("longest", "6:10"), ("HR lowest", "72"),
        ("peak after", "136"), ("HR drop 5 min", "-44"),
        ("drop avg", "-41")], 3, inset)


def round_mask(img):
    w, h = img.size
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).ellipse([2, 2, w - 3, h - 3], fill=255)
    out = Image.new("RGB", (w, h), (18, 18, 20))
    out.paste(img, (0, 0), mask)
    ImageDraw.Draw(out).ellipse([2, 2, w - 3, h - 3], outline=(90, 90, 98), width=3)
    return out


def strip(images, caption):
    pad, cap_h = 16, 44
    w = sum(i.width for i in images) + pad * (len(images) + 1)
    h = max(i.height for i in images) + pad * 2 + cap_h
    out = Image.new("RGB", (w, h), (18, 18, 20))
    x = pad
    for img in images:
        out.paste(img, (x, pad))
        x += img.width + pad
    text(ImageDraw.Draw(out), (w / 2, h - cap_h / 2 - 4), caption, 24, GRAY)
    return out


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "screenshots")
    os.makedirs(out_dir, exist_ok=True)

    # watchOS: 45 mm Apple Watch is 396x484 pt; rendered at that size.
    # No live temperature/breathing API -> --.- / -- and HR-only chart.
    watchos = [live(396, 484, "--.-", "Leave sauna"),
               chart(396, 484, "--.-", with_temp_line=False),
               saunas(396, 484, "--.-", "--"),
               breaks(396, 484)]
    # Wear OS: round 454x454. Temperature shown for watches that expose a
    # live sensor to apps; it degrades to --.- where they do not.
    wearos = [round_mask(live(454, 454, "38.6", "LEAVE SAUNA")),
              round_mask(chart(454, 454, "38.6", with_temp_line=True)),
              round_mask(saunas(454, 454, "38.6", "--", inset=0.19)),
              round_mask(breaks(454, 454, inset=0.19))]

    names = ["live", "chart", "saunas", "breaks"]
    for platform, images in [("watchos", watchos), ("wearos", wearos)]:
        for name, img in zip(names, images):
            path = os.path.join(out_dir, f"{platform}-{name}.png")
            img.save(path)
            print(path)
        caption = (f"Löyly for {'Apple Watch' if platform == 'watchos' else 'Wear OS'}"
                   " — simulated screenshots, sample visit, not a device capture")
        path = os.path.join(out_dir, f"{platform}-preview.png")
        strip(images, caption).save(path)
        print(path)


if __name__ == "__main__":
    main()
