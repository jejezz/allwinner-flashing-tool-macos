#!/usr/bin/env python3
"""Hawk Flasher 아이콘을 그려서 모든 플랫폼 아이콘을 만든다.

    python3 tool/icon/make_flasher_icon.py

흑청색 정사각형 칩 + 오른쪽 아래 고양이 발자국 도장. 그림은 이 파일이 직접 그린다(고양이 원본 이미지가 필요 없다).
그린 글리프를 assets/icon/source_glyph.png(1024px)에 저장하고, 플랫폼별 크기·모양은 generate_icons.py의
함수를 그대로 쓴다. 다른 점은 둘이다:
  - 판(plate)은 크림색 단색이다.
  - Windows·Linux 아이콘은 판 없이 모양만 쓴다.
daylight-pdf-flutter의 tool/icon/make_pdf_icon.py와 같은 방식이다(conventions/icons.md "도장 방식").
도장은 모든 앱이 같은 크기(마스터 1024px에서 지름 388px)다.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_icons as gi  # noqa: E402

SS = 4096            # 그리는 캔버스 (180 단위 좌표 → SS)
K = SS / 180
WHITE = (255, 255, 255, 255)
MAIN = (0x16, 0x23, 0x3B, 255)        # 도장 테두리·발자국 색
CREAM = (0xF3, 0xEE, 0xE8)
STAMP_PX = 388.5     # 도장 바깥 지름(마스터 1024px 기준). daylight-pdf 아이콘의 값이며 모든 앱이 같다
FONTS = ['arialbd.ttf', 'C:/Windows/Fonts/arialbd.ttf', '/System/Library/Fonts/Supplemental/Arial Bold.ttf',
         'DejaVuSans-Bold.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf']

def pts(*xy: float) -> list[tuple[float, float]]:
    return [(xy[i] * K, xy[i + 1] * K) for i in range(0, len(xy), 2)]


def ellipse(d, cx, cy, rx, ry, rot, fill) -> None:
    a = math.radians(rot)
    poly = []
    for i in range(72):
        t = 2 * math.pi * i / 72
        x, y = rx * math.cos(t), ry * math.sin(t)
        poly.append(((cx + x * math.cos(a) - y * math.sin(a)) * K,
                     (cy + x * math.sin(a) + y * math.cos(a)) * K))
    d.polygon(poly, fill=fill)


def paw(d, cx, cy, s, fill) -> None:
    ellipse(d, cx, cy + 8 * s, 12 * s, 10 * s, 0, fill)
    for dx, dy, rot in ((-15, -4, -20), (-6, -14, 0), (6, -14, 0), (15, -4, 20)):
        ellipse(d, cx + dx * s, cy + dy * s, 4.5 * s, 6 * s, rot, fill)


def font(size: int) -> ImageFont.FreeTypeFont:
    for name in FONTS:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    raise SystemExit('굵은 글꼴을 찾지 못했다')


class Pen:
    """180 단위 좌표로 그리는 붓."""

    def __init__(self, d):
        self.d = d

    def poly(self, *xy, fill):
        self.d.polygon(pts(*xy), fill=fill)

    def rr(self, x0, y0, x1, y1, r, fill):
        self.d.rounded_rectangle((x0 * K, y0 * K, x1 * K, y1 * K), r * K, fill=fill)

    def ci(self, cx, cy, r, fill):
        self.d.ellipse(((cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K), fill=fill)

    def ring(self, cx, cy, r, w, fill):
        self.d.ellipse(((cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K), outline=fill, width=round(w * K))

    def arc(self, x0, y0, x1, y1, a0, a1, w, fill):
        self.d.arc((x0 * K, y0 * K, x1 * K, y1 * K), a0, a1, fill=fill, width=round(w * K))

    def ln(self, xy, w, fill):
        self.d.line(pts(*xy), fill=fill, width=round(w * K), joint='curve')
        for i in range(0, len(xy), 2):
            self.ci(xy[i], xy[i + 1], w / 2, fill)

    def tx(self, x, y, s, em, fill):
        self.d.text((x * K, y * K), s, font=font(round(em * K)), fill=fill, anchor='ms')

    def ell(self, cx, cy, rx, ry, rot, fill):
        ellipse(self.d, cx, cy, rx, ry, rot, fill)


def bez(p0, p1, p2, n=14):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
             (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1]) for t in (i / n for i in range(n + 1))]


def flat(points):
    return [v for p in points for v in p]


def draw_glyph() -> Image.Image:
    """도장 크기가 앱마다 같도록, 모양을 키운 뒤의 도장 지름이 STAMP_PX가 되게 도장 배율을 조정한다."""
    sc = 1.0
    for _ in range(6):
        glyph, px = _draw(sc)
        if abs(px - STAMP_PX) < 0.5:
            break
        sc *= STAMP_PX / px
    return glyph


def shape(c: Pen) -> None:
    pin = (0x8F, 0xA3, 0xBF, 255)
    for i in range(5):
        p = 52 + i * 19
        c.rr(p - 4, 16, p + 4, 40, 3, pin)
        c.rr(p - 4, 140, p + 4, 164, 3, pin)
        c.rr(16, p - 4, 40, p + 4, 3, pin)
        c.rr(140, p - 4, 164, p + 4, 3, pin)
    c.rr(34, 34, 146, 146, 12, MAIN)
    c.ci(54, 54, 6, (0x5F, 0xA8, 0xFF, 255))
    c.d.rectangle((62 * K, 62 * K, 118 * K, 118 * K), outline=(255, 255, 255, 210), width=round(3 * K))


def _draw(sc: float) -> tuple[Image.Image, float]:
    page = Image.new('RGBA', (SS, SS), (0, 0, 0, 0))
    shape(Pen(ImageDraw.Draw(page)))
    page = page.rotate(6, resample=Image.BICUBIC, center=(90 * K, 90 * K))  # -6° (반시계)

    d = ImageDraw.Draw(page)
    c = Pen(d)
    c.ci(136, 140, 32 * sc, MAIN)
    c.ci(136, 140, 28 * sc, WHITE)
    paw(d, 136, 140 + 3 * sc, 0.8 * sc, MAIN)
    art = page.crop(page.getbbox())
    scale = gi.MASTER / max(art.size)
    return (gi.centre(Image.new('RGBA', (gi.MASTER, gi.MASTER), (0, 0, 0, 0)), gi.fit(art, gi.MASTER)),
            64 * sc * K * scale)


def cream_plate(size: int) -> Image.Image:
    return Image.new('RGB', (size, size), CREAM)


def bare(glyph: Image.Image) -> Image.Image:
    return gi.centre(Image.new('RGBA', (gi.MASTER, gi.MASTER), (0, 0, 0, 0)), gi.fit(glyph, gi.MASTER))


def main() -> None:
    glyph = draw_glyph()
    gi.ICON_DIR.mkdir(parents=True, exist_ok=True)
    glyph.save(gi.ICON_DIR / 'source_glyph.png')
    print('glyph    assets/icon/source_glyph.png')

    gi.gradient = cream_plate      # 판 색: 크림 단색
    gi.MAC_GLYPH = 730
    gi.DESKTOP_GLYPH_FRACTION = 0.80
    gi.WINDOWS_GLYPH_FRACTION = 1.0

    mac = gi.macos_icon(glyph)
    mac.save(gi.ICON_DIR / 'app_icon_1024.png')
    mac.resize((256, 256), Image.LANCZOS).save(gi.ICON_DIR / 'app_icon.png')
    print('master   assets/icon/app_icon_1024.png, app_icon.png (256)')
    gi.write_macos(mac)
    gi.write_windows(glyph)
    gi.write_linux(bare(glyph))
    mobile = gi.mobile_icon(glyph)
    gi.write_ios(mobile)
    gi.write_android(mobile, glyph)


if __name__ == '__main__':
    main()
