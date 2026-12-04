#!/usr/bin/env python3
"""Generate store screenshot MOCKUPS (Phase 12).

Device screenshots need Mohamed's phone; until then these labeled
mockups show the intended composition per docs/STORE_LISTING.md.
Each mockup is a stylized phone frame with simplified UI blocks in
the app's visual language plus AR/EN captions. They are clearly
marked MOCKUP and must be replaced with real captures before store
submission (see RELEASE_CHECKLIST.md).

Run from the repo root with the project venv:
    .venv/bin/python tools/make_store_mockups.py
"""
from pathlib import Path

import arabic_reshaper  # noqa: F401  (fallback if raqm missing)
from bidi.algorithm import get_display  # noqa: F401
from PIL import Image, ImageDraw, ImageFont, features

_RAQM = features.check("raqm")

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs/store-assets"
W, H = 1080, 1920
TEAL = (0, 105, 92)
TEAL_DARK = (0, 77, 64)
AMBER = (255, 193, 7)
BG = (245, 248, 247)
CARD = (255, 255, 255)
INK = (18, 38, 34)
MUTED = (110, 130, 125)
L1, L2, L3 = (211, 47, 47), (255, 193, 7), (21, 101, 192)

AR_FONT = ROOT / "mobile/assets/fonts/NotoSansArabic-Bold.ttf"
AR_FONT_R = ROOT / "mobile/assets/fonts/NotoSansArabic-Regular.ttf"
EN_FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
EN_FONT_R = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"


def ar(text: str) -> str:
    # PIL with libraqm shapes + bidi-orders Arabic itself; manual
    # reshaping would double-reverse. Keep raw text when raqm is on.
    if _RAQM:
        return text
    return get_display(arabic_reshaper.reshape(text))


def font(path, size):
    return ImageFont.truetype(str(path), size)


def rounded(d, box, r, **kw):
    d.rounded_rectangle(box, radius=r, **kw)


def phone_frame(d):
    rounded(d, [90, 300, 990, 1760], 70, fill=(20, 30, 28))
    rounded(d, [115, 325, 965, 1735], 50, fill=BG)
    return (115, 325, 965, 1735)


def header(d, box, title_ar):
    x0, y0, x1, _ = box
    rounded(d, [x0, y0, x1, y0 + 110], 0, fill=TEAL)
    d.text(((x0 + x1) // 2, y0 + 55), ar(title_ar),
           font=font(AR_FONT, 44), fill=(255, 255, 255), anchor="mm")


def card(d, x, y, w, h):
    rounded(d, [x, y, x + w, y + h], 28, fill=CARD, outline=(220, 230, 227),
            width=2)


def caption(d, ar_text, en_text):
    d.text((W // 2, 120), ar(ar_text), font=font(AR_FONT, 56),
           fill=INK, anchor="mm")
    d.text((W // 2, 195), en_text, font=font(EN_FONT, 34),
           fill=MUTED, anchor="mm")
    # MOCKUP badge
    rounded(d, [W // 2 - 110, 225, W // 2 + 110, 275], 25, fill=AMBER)
    d.text((W // 2, 250), "MOCKUP", font=font(EN_FONT, 30), fill=INK,
           anchor="mm")


def bars(d, x, y, values, colors, maxh=180, bw=54, gap=26):
    for i, (v, c) in enumerate(zip(values, colors)):
        h = int(maxh * v)
        bx = x + i * (bw + gap)
        rounded(d, [bx, y + maxh - h, bx + bw, y + maxh], 10, fill=c)


def mock_dashboard():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "كل أدواتك الكهربائية في مكان واحد",
            "Every electrical tool in one place")
    box = phone_frame(d)
    header(d, box, "المهندس الكهربائي")
    x0, y0, x1, _ = box
    card(d, x0 + 40, y0 + 150, 810, 190)
    d.text((x1 - 80, y0 + 205), ar("اسأل المهندس الذكي"),
           font=font(AR_FONT, 40), fill=TEAL, anchor="rm")
    d.text((x1 - 80, y0 + 265), ar("تصميم كامل من وصف بسيط"),
           font=font(AR_FONT_R, 32), fill=MUTED, anchor="rm")
    tiles = [(L1, "الإضاءة"), (L2, "اللوحات"), (L3, "الكابلات"),
             (TEAL, "المقايسات"), (AMBER, "الرسم"), ((120, 90, 200), "الأكواد")]
    for i, (c, label) in enumerate(tiles):
        tx = x0 + 40 + (i % 3) * 280
        ty = y0 + 380 + (i // 3) * 300
        card(d, tx, ty, 250, 260)
        d.ellipse([tx + 70, ty + 40, tx + 180, ty + 150], fill=c)
        d.text((tx + 125, ty + 205), ar(label), font=font(AR_FONT, 34),
               fill=INK, anchor="mm")
    card(d, x0 + 40, y0 + 1020, 810, 260)
    bars(d, x0 + 90, y0 + 1060, [0.5, 0.9, 0.65, 0.8, 0.4],
         [TEAL, AMBER, L3, L1, TEAL])
    return img


def mock_ai():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "صمّم بالكلام- والمهندس الذكي يحسب",
            "Describe it - the AI Engineer designs it")
    box = phone_frame(d)
    header(d, box, "المهندس الذكي")
    x0, y0, x1, _ = box
    card(d, x0 + 40, y0 + 150, 810, 170)
    d.text((x1 - 80, y0 + 235),
           ar("صمم مكتب 6x4 فيه 2 تكييف و6 برايز"),
           font=font(AR_FONT_R, 34), fill=INK, anchor="rm")
    rows = [("8 كشافات - 663 لوكس", TEAL), ("لوحة 16A - 5 دوائر", L3),
            ("كابل رئيسي 4 مم2 سويدي", AMBER), ("مقايسة 48,681 ج.م", L1)]
    for i, (label, c) in enumerate(rows):
        y = y0 + 370 + i * 170
        card(d, x0 + 40, y, 810, 140)
        d.ellipse([x0 + 80, y + 35, x0 + 150, y + 105], fill=c)
        d.text((x1 - 80, y + 70), ar(label), font=font(AR_FONT, 36),
               fill=INK, anchor="rm")
    card(d, x0 + 40, y0 + 1080, 810, 200)
    d.text((x1 - 80, y0 + 1180), ar("كل رقم له مصدر ومرجع كود"),
           font=font(AR_FONT, 34), fill=TEAL, anchor="rm")
    return img


def mock_panel():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "لوحات مرسومة- دوس على القاطع",
            "Drawn panel fronts - tap a breaker")
    box = phone_frame(d)
    header(d, box, "تصميم اللوحات")
    x0, y0, x1, _ = box
    card(d, x0 + 60, y0 + 170, 770, 900)
    d.rounded_rectangle([x0 + 120, y0 + 230, x0 + 330, y0 + 360], 20, fill=INK)
    for row in range(2):
        for i, c in enumerate([L1, L2, L3, L1, L2, L3]):
            bx = x0 + 120 + i * 115
            by = y0 + 430 + row * 240
            rounded(d, [bx, by, bx + 85, by + 180], 14, fill=c, outline=INK,
                    width=3)
            d.rectangle([bx + 32, by + 60, bx + 53, by + 120], fill=(255, 255, 255))
    d.line([x0 + 120, y0 + 950, x0 + 770, y0 + 950], fill=INK, width=10)
    card(d, x0 + 40, y0 + 1130, 810, 180)
    d.text((x1 - 80, y0 + 1220), ar("فحوصات الحماية لكل دائرة"),
           font=font(AR_FONT, 36), fill=TEAL, anchor="rm")
    return img


def mock_lighting():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "خريطة إضاءة حرارية لكل غرفة",
            "Lux heatmaps for every room")
    box = phone_frame(d)
    header(d, box, "تصميم الإضاءة")
    x0, y0, x1, _ = box
    # heatmap grid
    for r in range(6):
        for c in range(8):
            v = 1 - abs(c - 3.5) / 5 - abs(r - 2.5) / 6
            col = (255, int(200 * v + 40), int(60 * (1 - v)))
            d.rectangle([x0 + 60 + c * 97, y0 + 180 + r * 120,
                         x0 + 155 + c * 97, y0 + 298 + r * 120], fill=col)
    card(d, x0 + 40, y0 + 950, 810, 300)
    bars(d, x0 + 90, y0 + 1000, [0.95, 0.7, 0.5, 0.85],
         [AMBER, TEAL, L3, AMBER], maxh=160)
    d.text((x1 - 80, y0 + 1210), ar("متوسط 663 لوكس - تجانس 0.82"),
           font=font(AR_FONT, 34), fill=INK, anchor="rm")
    return img


def mock_drawing():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "ارسم المخطط- واحسب منه",
            "Draw the plan - quantities follow")
    box = phone_frame(d)
    header(d, box, "استوديو الرسم")
    x0, y0, x1, _ = box
    d.rectangle([x0 + 80, y0 + 200, x0 + 770, y0 + 800], outline=INK, width=8)
    d.line([x0 + 480, y0 + 200, x0 + 480, y0 + 800], fill=INK, width=5)
    for (cx, cy) in [(200, 320), (330, 320), (620, 320), (200, 560),
                     (330, 560), (620, 560)]:
        d.ellipse([x0 + cx - 26, y0 + cy - 26, x0 + cx + 26, y0 + cy + 26],
                  fill=AMBER, outline=INK, width=3)
    d.rectangle([x0 + 90, y0 + 700, x0 + 170, y0 + 790], fill=TEAL)
    card(d, x0 + 40, y0 + 880, 810, 320)
    d.text((x1 - 80, y0 + 970), ar("تصدير PDF وDXF للأوتوكاد"),
           font=font(AR_FONT, 36), fill=TEAL, anchor="rm")
    d.text((x1 - 80, y0 + 1050), ar("أطوال كابلات من الرسمة نفسها"),
           font=font(AR_FONT_R, 32), fill=MUTED, anchor="rm")
    return img


def mock_boq():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "مقايسة مسعّرة بالجنيه",
            "Priced BOQ in EGP")
    box = phone_frame(d)
    header(d, box, "حصر الكميات والتقارير")
    x0, y0, x1, _ = box
    rows = [("كابل 2.5 مم2", "55 م"), ("قاطع 16A", "5"),
            ("كشاف بانل", "8"), ("كاشف دخان", "2")]
    for i, (label, qty) in enumerate(rows):
        y = y0 + 170 + i * 150
        card(d, x0 + 40, y, 810, 120)
        d.text((x1 - 80, y + 60), ar(label), font=font(AR_FONT, 36),
               fill=INK, anchor="rm")
        d.text((x0 + 80, y + 60), qty, font=font(AR_FONT, 34),
               fill=TEAL, anchor="lm")
    card(d, x0 + 40, y0 + 820, 810, 220)
    d.text((x1 - 80, y0 + 930), ar("الإجمالي 48,681 ج.م"),
           font=font(AR_FONT, 44), fill=TEAL, anchor="rm")
    return img


def mock_codes():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "مكتبة أكواد مصرية ودولية",
            "Egyptian & international codes library")
    box = phone_frame(d)
    header(d, box, "مكتبة الأكواد")
    x0, y0, x1, _ = box
    rows = ["الكود المصري", "IEC 60364", "EN 12464-1", "EN 54", "SBC 401"]
    for i, label in enumerate(rows):
        y = y0 + 170 + i * 160
        card(d, x0 + 40, y, 810, 130)
        d.rectangle([x0 + 80, y + 30, x0 + 150, y + 100], fill=TEAL)
        d.text((x1 - 80, y + 65), ar(label), font=font(AR_FONT, 36),
               fill=INK, anchor="rm")
    return img


def mock_verification():
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)
    caption(d, "شفافية كاملة في حالة الاعتماد",
            "Full transparency on sign-off status")
    box = phone_frame(d)
    header(d, box, "حالة التحقق والاعتماد")
    x0, y0, x1, _ = box
    card(d, x0 + 40, y0 + 170, 810, 240)
    rounded(d, [x0 + 80, y0 + 260, x1 - 80, y0 + 300], 20,
            fill=(225, 235, 232))
    rounded(d, [x0 + 80, y0 + 260, x0 + 80 + int(690 * 8 / 60), y0 + 300], 20,
            fill=TEAL)
    d.text((x1 - 80, y0 + 230), ar("معتمد 8 من 60 - السويدي"),
           font=font(AR_FONT, 36), fill=TEAL, anchor="rm")
    for i, (label, c) in enumerate([("كابلات - مفتوح", L1),
                                    ("إضاءة - مفتوح", AMBER),
                                    ("سويدي - معتمد", TEAL)]):
        y = y0 + 470 + i * 150
        card(d, x0 + 40, y, 810, 120)
        d.ellipse([x0 + 80, y + 35, x0 + 130, y + 85], fill=c)
        d.text((x1 - 80, y + 60), ar(label), font=font(AR_FONT, 34),
               fill=INK, anchor="rm")
    return img


MOCKS = [
    ("01-dashboard", mock_dashboard),
    ("02-ai-engineer", mock_ai),
    ("03-panel-front", mock_panel),
    ("04-lighting-heatmap", mock_lighting),
    ("05-drawing-studio", mock_drawing),
    ("06-boq", mock_boq),
    ("07-codes-library", mock_codes),
    ("08-verification", mock_verification),
]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for name, fn in MOCKS:
        path = OUT / f"{name}-mockup.png"
        fn().save(path)
        print("wrote", path)
    # Feature graphic 1024x500
    fg = Image.new("RGB", (1024, 500), TEAL)
    d = ImageDraw.Draw(fg)
    icon = Image.open(ROOT / "mobile/assets/brand/icon-1024.png").resize(
        (340, 340), Image.LANCZOS)
    fg.paste(icon, (60, 80), icon)
    d.text((980, 200), ar("المهندس الكهربائي"), font=font(AR_FONT, 72),
           fill=(255, 255, 255), anchor="rm")
    d.text((980, 290), ar("تصميم كهربائي كامل بالعربي"),
           font=font(AR_FONT_R, 40), fill=(200, 235, 230), anchor="rm")
    d.text((980, 450), "MOCKUP", font=font(EN_FONT, 26), fill=AMBER,
           anchor="rm")
    fg.save(OUT / "feature-graphic-mockup.png")
    print("wrote", OUT / "feature-graphic-mockup.png")


if __name__ == "__main__":
    main()
