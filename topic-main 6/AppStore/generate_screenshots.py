#!/usr/bin/env python3
"""Generate App Store Connect–ready PNGs (RGB, no alpha). Run from AppStore/."""

from __future__ import annotations

import os
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent
OUT_IPHONE = ROOT / "screenshots" / "iphone-1290x2796"
OUT_IPAD = ROOT / "screenshots" / "ipad-2048x2732"

# Brand palette (editorial / dark)
C_BG_TOP = (14, 14, 14)
C_BG_BOT = (22, 18, 16)
C_TEXT = (245, 245, 240)
C_MUTED = (160, 155, 148)
C_ACCENT = (201, 169, 98)
C_CARD = (30, 30, 30)
C_SEG_SEL = (255, 255, 255)
C_SEG_BG = (0, 0, 0)

# Interesting-for labels (match InterestingForScorePicker.swift)
INTERESTING_LABELS = (
    "Fleeting",
    "Passing",
    "Good",
    "Great",
    "Epic",
    "Legendary",
    "Timeless",
)


def _try_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/Supplemental/Georgia.ttf",
        "/System/Library/Fonts/Georgia.ttf",
        "/Library/Fonts/Arial.ttf",
    ]
    for path in candidates:
        if os.path.isfile(path):
            try:
                return ImageFont.truetype(path, size)
            except OSError:
                continue
    return ImageFont.load_default()


def vertical_gradient(w: int, h: int) -> Image.Image:
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        t = y / max(h - 1, 1)
        r = int(C_BG_TOP[0] * (1 - t) + C_BG_BOT[0] * t)
        g = int(C_BG_TOP[1] * (1 - t) + C_BG_BOT[1] * t)
        b = int(C_BG_TOP[2] * (1 - t) + C_BG_BOT[2] * t)
        for x in range(w):
            px[x, y] = (r, g, b)
    return img


def rounded_rect(
    draw: ImageDraw.ImageDraw,
    xy: tuple[float, float, float, float],
    radius: float,
    fill: tuple[int, int, int] | None = None,
    outline: tuple[int, int, int] | None = None,
    width: int = 1,
) -> None:
    draw.rounded_rectangle(xy, radius=radius, fill=fill, outline=outline, width=width)


def center_text(
    draw: ImageDraw.ImageDraw,
    text: str,
    y: int,
    w: int,
    font: ImageFont.ImageFont,
    fill: tuple[int, int, int],
) -> None:
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    draw.text(((w - tw) // 2, y), text, font=font, fill=fill)


def draw_accent_line(draw: ImageDraw.ImageDraw, cx: int, y: int, half: int = 120) -> None:
    draw.line([(cx - half, y), (cx + half, y)], fill=C_ACCENT, width=2)


def save_rgb_png(path: Path, img: Image.Image) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    rgb = img.convert("RGB")
    rgb.save(path, format="PNG", optimize=True)


def draw_interesting_for_bars(
    d: ImageDraw.ImageDraw,
    bx: float,
    by: float,
    bw: float,
    selected: int = 5,
) -> None:
    """Bar selector mock aligned with in-app Interesting For (7 vertical capsules on white)."""
    rating_count = 7
    sel = min(max(selected, 1), rating_count)
    pad = 14.0
    chart_h = 52.0
    inner_w = max(bw - pad * 2, 1)
    inner_h = chart_h - 4
    min_bar_h = inner_h * 0.08
    bar_w = min(max(inner_w * 0.05, 1.25), 2.25, inner_w / max(rating_count, 1))
    span = max(inner_w - bar_w, 0)
    n = float(rating_count)

    wx = bx + pad
    wy = by + pad
    rounded_rect(d, (bx, by, bx + bw, by + chart_h + pad * 2 + 36), 12, fill=(255, 255, 255))

    d.text(
        (int(wx), int(wy)),
        "INTERESTING FOR",
        font=_try_font(11),
        fill=(148, 163, 184),
    )
    chart_y = wy + 22

    for i in range(rating_count):
        bar_score = i + 1
        t = pow(float(bar_score) / float(rating_count), 2.0)
        h = min_bar_h + t * (inner_h - min_bar_h)
        base_l = (72.0 - (float(bar_score) / float(rating_count)) * 72.0) / 100.0
        in_range = bar_score <= sel
        L = max(base_l * 0.58, 0.06) if in_range else base_l
        alpha = 1.0 if in_range else 0.2
        gray = int(L * 255 * alpha + (1 - alpha) * 220)
        gray = max(0, min(255, gray))
        x = wx + (0 if n <= 1 else (float(i) / (n - 1)) * span)
        y_top = chart_y + inner_h - h
        rounded_rect(
            d,
            (x, y_top, x + bar_w, chart_y + inner_h),
            max(bar_w / 2, 1),
            fill=(gray, gray, gray),
        )

    label = f"{sel} – {INTERESTING_LABELS[sel - 1]}"
    d.text((int(wx), int(chart_y + inner_h + 8)), label, font=_try_font(13), fill=(15, 23, 42))


# —— iPhone 1290 x 2796 ——


def iphone_01_brand(w: int, h: int) -> Image.Image:
    img = vertical_gradient(w, h)
    d = ImageDraw.Draw(img)
    font_logo = _try_font(56)
    font_slogan = _try_font(36)
    font_sub = _try_font(24)
    font_small = _try_font(26)
    cx = w // 2

    center_text(d, "Upto.", 200, w, font_logo, C_TEXT)
    draw_accent_line(d, cx, 290)
    center_text(d, "Keep what matters.", 330, w, font_slogan, C_TEXT)
    center_text(d, "Capture & resurface moments", 392, w, font_sub, C_MUTED)

    pw, ph = 920, 1780
    x0 = (w - pw) // 2
    y0 = 480
    rounded_rect(d, (x0, y0, x0 + pw, y0 + ph), 56, fill=C_CARD, outline=C_MUTED, width=2)

    sx, sy = x0 + 48, y0 + 72
    sw = pw - 96
    sh = 64
    rounded_rect(d, (sx, sy, sx + sw, sy + sh), 12, fill=C_SEG_BG)
    half = sw // 2
    rounded_rect(d, (sx + 6, sy + 6, sx + half - 6, sy + sh - 6), 8, fill=C_SEG_SEL)
    d.text((sx + half // 2 - 28, sy + 18), "Add", font=font_small, fill=(0, 0, 0))
    d.text((sx + half + half // 2 - 38, sy + 18), "View", font=font_small, fill=C_TEXT)

    cy = sy + sh + 48
    for _ in range(3):
        rounded_rect(d, (sx, cy, sx + sw, cy + 200), 16, fill=(42, 42, 42))
        rounded_rect(d, (sx + 16, cy + 16, sx + 200, cy + 184), 10, fill=(70, 70, 70))
        d.text((sx + 224, cy + 48), "Your moment…", font=font_small, fill=C_MUTED)
        cy += 232

    return img


def iphone_02_resurface(w: int, h: int) -> Image.Image:
    img = vertical_gradient(w, h)
    d = ImageDraw.Draw(img)
    title = _try_font(40)
    body = _try_font(24)
    cx = w // 2

    center_text(d, "Rate what matters.", 190, w, title, C_TEXT)
    draw_accent_line(d, cx, 258)
    center_text(d, "Upto's ranking mechanism resurfaces it.", 298, w, body, C_MUTED)

    pw, ph = 920, 1720
    x0 = (w - pw) // 2
    y0 = 400
    rounded_rect(d, (x0, y0, x0 + pw, y0 + ph), 56, fill=C_CARD, outline=C_MUTED, width=2)

    # Note card with image + interesting-for
    sx = x0 + 48
    sy = y0 + 56
    sw = pw - 96
    rounded_rect(d, (sx, sy, sx + sw, sy + 520), 20, fill=(42, 42, 42))
    ix, iy = sx + 20, sy + 20
    iw, ih = sw - 40, 240
    for j in range(ih):
        t = j / max(ih - 1, 1)
        r = int(72 + 35 * t)
        g = int(78 + 40 * t)
        b = int(74 + 38 * t)
        d.line([(ix, iy + j), (ix + iw, iy + j)], fill=(r, g, b))
    d.text((ix, iy + ih + 16), "Evening walk", font=_try_font(30), fill=C_TEXT)
    d.text((ix, iy + ih + 56), "Still thinking about the light on the water.", font=body, fill=C_MUTED)

    bar_w = sw - 40
    draw_interesting_for_bars(d, float(ix), float(iy + ih + 112), float(bar_w), selected=5)

    return img


def iphone_03_visual(w: int, h: int) -> Image.Image:
    img = vertical_gradient(w, h)
    d = ImageDraw.Draw(img)
    title = _try_font(38)
    body = _try_font(22)
    cx = w // 2

    center_text(d, "Add an image to every note.", 190, w, title, C_TEXT)
    draw_accent_line(d, cx, 258)
    center_text(d, "Your own, search for one, or let Upto add one for you.", 298, w, body, C_MUTED)

    pw, ph = 920, 1780
    x0 = (w - pw) // 2
    y0 = 380
    rounded_rect(d, (x0, y0, x0 + pw, y0 + ph), 56, fill=C_CARD, outline=C_MUTED, width=2)

    ix, iy = x0 + 48, y0 + 72
    iw, ih = pw - 96, 780
    rounded_rect(d, (ix, iy, ix + iw, iy + ih), 20, fill=(55, 62, 58))
    for j in range(ih):
        t = j / max(ih - 1, 1)
        r = int(80 + 40 * t)
        g = int(90 + 50 * t)
        b = int(85 + 45 * t)
        d.line([(ix, iy + j), (ix + iw, iy + j)], fill=(r, g, b))

    ty = iy + ih + 36
    d.text((ix, ty), "Saturday market", font=_try_font(34), fill=C_TEXT)
    d.text((ix, ty + 50), "Found the ceramics stall — bookmarked for gifts.", font=_try_font(24), fill=C_MUTED)

    # Image source chips
    chip_y = ty + 120
    chip_h = 44
    labels = ["Library", "Search", "Upto"]
    cx_chips = ix + iw // 2
    total_w = 520
    start_x = cx_chips - total_w // 2
    cw = total_w // 3 - 12
    for i, lab in enumerate(labels):
        x1 = start_x + i * (cw + 18)
        rounded_rect(d, (x1, chip_y, x1 + cw, chip_y + chip_h), 10, fill=(48, 48, 48), outline=C_MUTED, width=1)
        tw = d.textbbox((0, 0), lab, font=body)[2]
        d.text((x1 + (cw - tw) // 2, chip_y + 10), lab, font=body, fill=C_TEXT)

    return img


def iphone_04_collections(w: int, h: int) -> Image.Image:
    img = vertical_gradient(w, h)
    d = ImageDraw.Draw(img)
    title = _try_font(40)
    body = _try_font(24)
    small = _try_font(22)
    cx = w // 2

    center_text(d, "Group notes into collections.", 190, w, title, C_TEXT)
    draw_accent_line(d, cx, 258)
    center_text(d, "Invite others to collaborate on a collection.", 298, w, body, C_MUTED)

    pw, ph = 920, 1720
    x0 = (w - pw) // 2
    y0 = 380
    rounded_rect(d, (x0, y0, x0 + pw, y0 + ph), 56, fill=C_CARD, outline=C_MUTED, width=2)

    avy = y0 + 56
    for i, name in enumerate(["You", "Maya", "Jon"]):
        ax = x0 + 48 + i * 168
        rounded_rect(d, (ax, avy, ax + 64, avy + 64), 32, fill=(90, 90, 90))
        d.text((ax, avy + 72), name, font=small, fill=C_MUTED)

    gx, gy = x0 + 48, y0 + 200
    gap = 16
    tw = (pw - 96 - gap) // 2
    th = 190
    for row in range(2):
        for col in range(2):
            x1 = gx + col * (tw + gap)
            y1 = gy + row * (th + gap)
            rounded_rect(d, (x1, y1, x1 + tw, y1 + th), 14, fill=(44, 44, 44))

    d.text((x0 + 48, gy + 2 * (th + gap) + 24), "Summer trip", font=_try_font(32), fill=C_TEXT)
    d.text((x0 + 48, gy + 2 * (th + gap) + 76), "12 notes · shared", font=body, fill=C_MUTED)

    return img


# —— iPad 2048 x 2732 ——


def ipad_slide(
    w: int,
    h: int,
    headline: str,
    sub: str,
    draw_right_panel,
) -> Image.Image:
    img = vertical_gradient(w, h)
    d = ImageDraw.Draw(img)
    font_h = _try_font(50)
    font_b = _try_font(26)

    d.text((80, 200), headline, font=font_h, fill=C_TEXT)
    draw_accent_line(d, 80 + 160, 288, half=140)
    d.text((80, 318), sub, font=font_b, fill=C_MUTED)

    pw, ph = 1180, 2100
    x0 = w - pw - 72
    y0 = (h - ph) // 2
    rounded_rect(d, (x0, y0, x0 + pw, y0 + ph), 48, fill=C_CARD, outline=C_MUTED, width=2)
    draw_right_panel(d, x0, y0, pw, ph)
    return img


def ipad_01_brand(w: int, h: int) -> Image.Image:
    def panel(d_draw: ImageDraw.ImageDraw, x0: float, y0: float, pw: float, ph: float) -> None:
        font_small = _try_font(26)
        sx, sy = x0 + 40, y0 + 56
        sw = pw - 80
        sh = 56
        rounded_rect(d_draw, (sx, sy, sx + sw, sy + sh), 12, fill=C_SEG_BG)
        half = sw // 2
        rounded_rect(d_draw, (sx + 6, sy + 6, sx + half - 6, sy + sh - 6), 8, fill=C_SEG_SEL)
        d_draw.text((sx + half // 2 - 32, sy + 14), "Add", font=font_small, fill=(0, 0, 0))
        d_draw.text((sx + half + 40, sy + 14), "View", font=font_small, fill=C_TEXT)
        cy = sy + sh + 36
        for _ in range(4):
            rounded_rect(d_draw, (sx, cy, sx + sw, cy + 150), 14, fill=(42, 42, 42))
            cy += 174

    return ipad_slide(
        w,
        h,
        "Upto.",
        "Keep what matters.\nCapture & resurface moments.",
        panel,
    )


def ipad_02_resurface(w: int, h: int) -> Image.Image:
    def panel(d_draw: ImageDraw.ImageDraw, x0: float, y0: float, pw: float, ph: float) -> None:
        sx = x0 + 40
        sy = y0 + 48
        sw = pw - 80
        rounded_rect(d_draw, (sx, sy, sx + sw, sy + 380), 18, fill=(42, 42, 42))
        ix, iy = sx + 18, sy + 18
        iw, ih = sw - 36, 200
        for j in range(ih):
            t = j / max(ih - 1, 1)
            r = int(72 + 35 * t)
            g = int(78 + 40 * t)
            b = int(74 + 38 * t)
            d_draw.line([(ix, iy + j), (ix + iw, iy + j)], fill=(r, g, b))
        d_draw.text((ix, iy + ih + 12), "Evening walk", font=_try_font(28), fill=C_TEXT)
        draw_interesting_for_bars(d_draw, float(ix), float(iy + ih + 52), float(iw), selected=5)

    return ipad_slide(
        w,
        h,
        "Rate what matters.",
        "Upto's ranking mechanism resurfaces it.",
        panel,
    )


def ipad_03_visual(w: int, h: int) -> Image.Image:
    def panel(d_draw: ImageDraw.ImageDraw, x0: float, y0: float, pw: float, ph: float) -> None:
        body = _try_font(24)
        ix, iy = x0 + 40, y0 + 56
        iw, ih = pw - 80, 680
        rounded_rect(d_draw, (ix, iy, ix + iw, iy + ih), 18, fill=(55, 62, 58))
        for j in range(ih):
            t = j / max(ih - 1, 1)
            r = int(80 + 40 * t)
            g = int(90 + 50 * t)
            b = int(85 + 45 * t)
            d_draw.line([(ix, iy + j), (ix + iw, iy + j)], fill=(r, g, b))
        d_draw.text((ix, iy + ih + 24), "Saturday market", font=_try_font(32), fill=C_TEXT)
        d_draw.text(
            (ix, iy + ih + 72),
            "Found the ceramics stall — bookmarked for gifts.",
            font=body,
            fill=C_MUTED,
        )
        chip_y = iy + ih + 140
        labels = ["Library", "Search", "Upto"]
        gap = 18
        cw = (iw - gap * 2) // 3
        for i, lab in enumerate(labels):
            x1 = ix + i * (cw + gap)
            rounded_rect(d_draw, (x1, chip_y, x1 + cw, chip_y + 42), 10, fill=(48, 48, 48), outline=C_MUTED)
            tw = d_draw.textbbox((0, 0), lab, font=body)[2]
            d_draw.text((x1 + (cw - tw) // 2, chip_y + 10), lab, font=body, fill=C_TEXT)

    return ipad_slide(
        w,
        h,
        "Add an image to every note.",
        "Your own, search for one, or let Upto add one for you.",
        panel,
    )


def ipad_04_collections(w: int, h: int) -> Image.Image:
    def panel(d_draw: ImageDraw.ImageDraw, x0: float, y0: float, pw: float, ph: float) -> None:
        small = _try_font(22)
        body = _try_font(24)
        avy = y0 + 52
        for i, name in enumerate(["You", "Maya", "Jon"]):
            ax = x0 + 40 + i * 130
            rounded_rect(d_draw, (ax, avy, ax + 60, avy + 60), 30, fill=(88, 88, 88))
            d_draw.text((ax, avy + 68), name, font=small, fill=C_MUTED)
        gx, gy = x0 + 40, y0 + 180
        gap = 14
        tw = (pw - 80 - gap) // 2
        th = 160
        for row in range(2):
            for col in range(2):
                x1 = gx + col * (tw + gap)
                y1 = gy + row * (th + gap)
                rounded_rect(d_draw, (x1, y1, x1 + tw, y1 + th), 12, fill=(44, 44, 44))
        d_draw.text((gx, gy + 2 * (th + gap) + 20), "Summer trip", font=_try_font(32), fill=C_TEXT)
        d_draw.text((gx, gy + 2 * (th + gap) + 68), "12 notes · shared", font=body, fill=C_MUTED)

    return ipad_slide(
        w,
        h,
        "Group notes into collections.",
        "Invite others to collaborate on a collection.",
        panel,
    )


def main() -> None:
    iphone_specs = [
        ("01-brand.png", iphone_01_brand),
        ("02-resurface.png", iphone_02_resurface),
        ("03-visual-notes.png", iphone_03_visual),
        ("04-collections.png", iphone_04_collections),
    ]
    ipad_specs = [
        ("01-brand.png", ipad_01_brand),
        ("02-resurface.png", ipad_02_resurface),
        ("03-visual-notes.png", ipad_03_visual),
        ("04-collections.png", ipad_04_collections),
    ]

    iw, ih = 1290, 2796
    for name, fn in iphone_specs:
        save_rgb_png(OUT_IPHONE / name, fn(iw, ih))

    pw, ph = 2048, 2732
    for name, fn in ipad_specs:
        save_rgb_png(OUT_IPAD / name, fn(pw, ph))

    print("Wrote:", OUT_IPHONE, "and", OUT_IPAD)


if __name__ == "__main__":
    main()
