#!/usr/bin/env python3
"""
build_tower_token_icon.py — Gera o icone oficial da Moeda/Ficha da Torre Infinita
(Blender/UI/icones/tower_token.png, 256x256 RGBA) no estilo anime/cartoon do projeto:
contorno espesso #1A1233 (identico a coin.png e tower.png), medalhao octogonal
roxo-royal com aro dourado brilhante e emblema da torre/infinito no centro.
"""
from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw

OUTLINE = (26, 18, 51, 255)  # #1A1233
S = 1024  # 4x supersampling -> LANCZOS para 256x256
FINAL = 256
OUT_PATH = Path(__file__).resolve().parent.parent / "Blender" / "UI" / "icones" / "tower_token.png"


def regular_poly(cx: float, cy: float, r: float, sides: int, rot_deg: float = -90.0):
    pts = []
    for i in range(sides):
        a = math.radians(rot_deg + i * (360.0 / sides))
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def draw_rounded_poly_outline(draw: ImageDraw.ImageDraw, pts, width: int, fill=None, outline=OUTLINE):
    if fill is not None:
        draw.polygon(pts, fill=fill)
    n = len(pts)
    for i in range(n):
        p1, p2 = pts[i], pts[(i + 1) % n]
        draw.line([p1, p2], fill=outline, width=width)
    r = width * 0.48
    for x, y in pts:
        draw.ellipse([x - r, y - r, x + r, y + r], fill=outline)


def vertical_gradient_mask(size: int, poly_pts, top_c, bot_c) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).polygon(poly_pts, fill=255)
    grad = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = grad.load()
    ys = [p[1] for p in poly_pts]
    y0, y1 = min(ys), max(ys)
    span = max(1.0, y1 - y0)
    for y in range(int(y0), min(size, int(y1) + 1)):
        t = max(0.0, min(1.0, (y - y0) / span))
        col = tuple(int(top_c[i] + (bot_c[i] - top_c[i]) * t) for i in range(4))
        for x in range(size):
            px[x, y] = col
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(grad, (0, 0), mask)
    return out


def make_tower_token() -> Image.Image:
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cx, cy = S * 0.5, S * 0.5

    # 1. Medalhao octogonal externo (aro ciano-dourado / roxo com contorno grosso #1A1233)
    outer_pts = regular_poly(cx, cy, S * 0.41, 8, rot_deg=22.5)
    inner_rim = regular_poly(cx, cy, S * 0.325, 8, rot_deg=22.5)

    # Fundo do aro: gradiente violeta-real luminoso (distinto do coin amarelo e da gem rosa)
    rim_layer = vertical_gradient_mask(
        S, outer_pts, (192, 122, 255, 255), (108, 46, 214, 255)
    )
    img = Image.alpha_composite(img, rim_layer)

    # Face interna mais profunda (indigo-roxo escuro com degrade vertical)
    core_layer = vertical_gradient_mask(
        S, inner_rim, (74, 46, 152, 255), (34, 20, 82, 255)
    )
    img = Image.alpha_composite(img, core_layer)

    d = ImageDraw.Draw(img)

    # Contorno grosso do medalhao externo + aro interno nitido
    draw_rounded_poly_outline(d, outer_pts, width=48, fill=None, outline=OUTLINE)
    draw_rounded_poly_outline(d, inner_rim, width=22, fill=None, outline=OUTLINE)

    # Aro fino dourado de destaque ao redor do centro
    gold_ring = regular_poly(cx, cy, S * 0.305, 8, rot_deg=22.5)
    draw_rounded_poly_outline(d, gold_ring, width=10, fill=None, outline=(255, 214, 78, 220))

    # 2. Emblema central: Torre Pagoda estilizada em ouro brilhante (remetendo a tower.png + moeda)
    # Telhado superior
    roof1 = [(cx, cy - S * 0.215), (cx + S * 0.165, cy - S * 0.065), (cx - S * 0.165, cy - S * 0.065)]
    # Corpo superior
    mid_body = [
        (cx - S * 0.085, cy - S * 0.065), (cx + S * 0.085, cy - S * 0.065),
        (cx + S * 0.085, cy + S * 0.015), (cx - S * 0.085, cy + S * 0.015),
    ]
    # Telhado inferior
    roof2 = [(cx, cy - S * 0.055), (cx + S * 0.205, cy + S * 0.075), (cx - S * 0.205, cy + S * 0.075)]
    # Base da torre
    base_body = [
        (cx - S * 0.125, cy + S * 0.075), (cx + S * 0.125, cy + S * 0.075),
        (cx + S * 0.125, cy + S * 0.215), (cx - S * 0.125, cy + S * 0.215),
    ]

    # Sombra suave atras do emblema
    for poly in (base_body, roof2, mid_body, roof1):
        shifted = [(x, y + 14) for x, y in poly]
        d.polygon(shifted, fill=(20, 12, 46, 175))

    # Desenha base e corpo com degrade dourado quente
    draw_rounded_poly_outline(d, base_body, width=18, fill=(242, 168, 34, 255), outline=OUTLINE)
    # Portal brilhante ciano no centro da base
    door_w, door_h = S * 0.044, S * 0.095
    d.rounded_rectangle(
        [cx - door_w, cy + S * 0.115, cx + door_w, cy + S * 0.215],
        radius=int(door_w),
        fill=(72, 232, 255, 255),
        outline=OUTLINE,
        width=12,
    )
    draw_rounded_poly_outline(d, roof2, width=18, fill=(255, 206, 62, 255), outline=OUTLINE)
    draw_rounded_poly_outline(d, mid_body, width=16, fill=(242, 168, 34, 255), outline=OUTLINE)
    draw_rounded_poly_outline(d, roof1, width=18, fill=(255, 224, 96, 255), outline=OUTLINE)

    # Brilho especular branco no topo esquerdo (identico ao estilo do coin.png!)
    d.ellipse([cx - S * 0.26, cy - S * 0.34, cx - S * 0.09, cy - S * 0.24], fill=(255, 255, 255, 235))
    # Pequena faisca ciano no canto inferior direito
    spark_cx, spark_cy, sr = cx + S * 0.23, cy + S * 0.24, S * 0.045
    spark = [
        (spark_cx, spark_cy - sr),
        (spark_cx + sr * 0.32, spark_cy - sr * 0.32),
        (spark_cx + sr, spark_cy),
        (spark_cx + sr * 0.32, spark_cy + sr * 0.32),
        (spark_cx, spark_cy + sr),
        (spark_cx - sr * 0.32, spark_cy + sr * 0.32),
        (spark_cx - sr, spark_cy),
        (spark_cx - sr * 0.32, spark_cy - sr * 0.32),
    ]
    d.polygon(spark, fill=(140, 245, 255, 240))

    return img.resize((FINAL, FINAL), Image.Resampling.LANCZOS)


def main() -> None:
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    im = make_tower_token()
    im.save(OUT_PATH)
    print(f"Saved {OUT_PATH} ({im.size})")


if __name__ == "__main__":
    main()
