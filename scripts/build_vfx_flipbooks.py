"""Procedural anime 4x4 Flipbook sprite sheet (1024x1024 RGBA) & Beam Scroll texture generator.
Generates 8 stylized white/alpha 4x4 flipbooks (for dynamic ColorSequence tinting in Roblox)
and 2 seamless tileable beam textures under Blender/Vfx/textures/.
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = Path(__file__).resolve().parent.parent / "Blender" / "Vfx" / "textures"
OUT_DIR.mkdir(parents=True, exist_ok=True)

CELL = 256
GRID = 4
SIZE = CELL * GRID  # 1024x1024


def make_sheet(render_frame_fn, filename: str):
    sheet = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    for idx in range(16):
        r, c = divmod(idx, GRID)
        t = idx / 15.0
        frame = render_frame_fn(t, idx)
        sheet.paste(frame, (c * CELL, r * CELL))
    out = OUT_DIR / filename
    sheet.save(out, "PNG")
    print(f"Generated {out.name} ({SIZE}x{SIZE} 4x4 flipbook)")


def coords_grid(size=CELL):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (x - size * 0.5) / (size * 0.5)
    ny = (y - size * 0.5) / (size * 0.5)
    rad = np.sqrt(nx * nx + ny * ny)
    ang = np.arctan2(ny, nx)
    return nx, ny, rad, ang


NX, NY, RAD, ANG = coords_grid(CELL)


def to_white_rgba(alpha_f: np.ndarray, brightness_f: np.ndarray | None = None) -> Image.Image:
    a = np.clip(alpha_f, 0.0, 1.0)
    b = np.clip(brightness_f, 0.0, 1.0) if brightness_f is not None else np.ones_like(a)
    arr = np.zeros((CELL, CELL, 4), dtype=np.uint8)
    rgb = (b * 255).astype(np.uint8)
    arr[:, :, 0] = rgb
    arr[:, :, 1] = rgb
    arr[:, :, 2] = rgb
    arr[:, :, 3] = (a * 255).astype(np.uint8)
    return Image.fromarray(arr, "RGBA")


def frame_explosion(t: float, idx: int) -> Image.Image:
    # Anime explosion: blinding burst -> expanding jagged fireball lobes -> hollowing ring -> embers
    r_outer = 0.24 + 0.72 * (t ** 0.55)
    r_inner = max(0.0, (t - 0.34) * 1.12)
    lobes = 1.0 + 0.18 * np.sin(ANG * 7 + t * 2.5) + 0.11 * np.cos(ANG * 11 - t * 3.8)
    dist_out = (r_outer * lobes - RAD) * 8.5
    dist_in = (RAD - r_inner * (0.9 + 0.16 * np.sin(ANG * 5 + idx))) * 7.0
    shell = np.clip(dist_out, 0, 1) * np.clip(dist_in, 0, 1)
    # Hot core flash in early frames
    core = np.exp(-((RAD / max(0.12, 0.42 * (1.0 - t * 0.85))) ** 2)) * max(0.0, 1.0 - t * 1.4)
    # Rim cel-shading highlight
    bright = np.clip(0.75 + 0.25 * core + 0.20 * (1.0 - np.abs(RAD - r_outer * 0.82) * 4.0), 0.65, 1.0)
    fade = 1.0 if t < 0.7 else max(0.0, (1.0 - t) / 0.3)
    alpha = np.clip((shell * 0.92 + core) * fade, 0.0, 1.0)
    # Soft edge zeroing near cell border so neighboring frames never bleed
    edge = np.clip((0.96 - RAD) * 10.0, 0.0, 1.0)
    return to_white_rgba(alpha * edge, bright)


def frame_smoke_cel(t: float, idx: int) -> Image.Image:
    # Stylized cel-shaded anime cloud cluster expanding & dissolving cleanly
    alpha = np.zeros_like(RAD)
    bright = np.full_like(RAD, 0.82)
    rng = np.random.default_rng(42)
    for k in range(7):
        ang = (k / 7.0) * math.pi * 2 + 0.4
        dist = (0.10 + 0.42 * (t ** 0.7)) * (0.75 + 0.35 * rng.random())
        cx, cy = math.cos(ang) * dist, math.sin(ang) * dist
        pr = (0.28 + 0.18 * math.sin(t * math.pi * 0.8)) * (0.7 + 0.4 * rng.random())
        d = np.sqrt((NX - cx) ** 2 + (NY - cy) ** 2)
        puff = np.clip((pr - d) * 12.0, 0.0, 1.0)
        # Carve inner hole late in life
        if t > 0.5:
            hole = np.clip((d - pr * ((t - 0.5) * 1.55)) * 10.0, 0.0, 1.0)
            puff *= hole
        # Top-left anime highlight rim
        lit = np.clip(0.78 + 0.22 * (-(NX - cx) - (NY - cy)) / max(0.1, pr), 0.65, 1.0)
        bright = np.where(puff > alpha, lit, bright)
        alpha = np.maximum(alpha, puff)
    fade = 1.0 if t < 0.65 else max(0.0, (1.0 - t) / 0.35)
    edge = np.clip((0.96 - RAD) * 12.0, 0.0, 1.0)
    return to_white_rgba(alpha * fade * edge, bright)


def frame_slash_arc(t: float, idx: int) -> Image.Image:
    # Sweeping razor-sharp anime crescent slash filling ~82% of each 256x256 cell
    head = -math.pi * 0.90 + (t ** 0.55) * math.pi * 2.15
    tail = head - (1.85 + 0.75 * (1.0 - t))
    rel = (ANG - tail) % (2 * math.pi)
    span = max(0.25, head - tail)
    in_arc = (rel >= 0) & (rel <= span)
    u = np.where(in_arc, rel / span, 0.0)
    taper = np.where(in_arc, np.sin(u * math.pi) ** 0.58, 0.0)
    r_mid = 0.66 + 0.14 * t
    half_w = (0.24 * (1.0 - t * 0.42)) * taper
    band = np.clip((half_w - np.abs(RAD - r_mid)) * 20.0, 0.0, 1.0) * taper
    core = np.clip((half_w * 0.40 - np.abs(RAD - (r_mid + half_w * 0.24))) * 28.0, 0.0, 1.0)
    fade = 1.0 if t < 0.68 else max(0.0, (1.0 - t) / 0.32)
    alpha = np.clip((band * 0.92 + core) * fade, 0.0, 1.0)
    edge = np.clip((0.97 - RAD) * 14.0, 0.0, 1.0)
    return to_white_rgba(alpha * edge, np.clip(0.84 + 0.16 * core, 0, 1))


def frame_impact_star(t: float, idx: int) -> Image.Image:
    # Sharp anime 4-point + 8-point starburst flash with radiating spikes
    s4 = np.abs(np.cos(ANG * 2 + 0.2)) ** 10
    s8 = np.abs(np.cos(ANG * 4 - 0.1)) ** 14
    grow = 0.22 + 0.72 * (1.0 - (1.0 - t) ** 2.2)
    r_lim = (0.18 + 0.72 * s4 + 0.45 * s8) * grow
    star = np.clip((r_lim - RAD) * 14.0, 0.0, 1.0)
    ring_r = 0.15 + 0.76 * t
    ring = np.clip((0.06 * (1.0 - t * 0.5) - np.abs(RAD - ring_r)) * 26.0, 0.0, 1.0) * (1.0 - t)
    fade = 1.0 if t < 0.45 else max(0.0, (1.0 - t) / 0.55)
    alpha = np.clip((star + ring) * fade, 0.0, 1.0)
    edge = np.clip((0.96 - RAD) * 12.0, 0.0, 1.0)
    return to_white_rgba(alpha * edge)


def frame_electric(t: float, idx: int) -> Image.Image:
    # 16 distinct jagged branching anime lightning bolts
    img = Image.new("RGBA", (CELL, CELL), (255, 255, 255, 0))
    draw = ImageDraw.Draw(img)
    rng = np.random.default_rng(1000 + idx * 37)
    cx, cy = CELL // 2, CELL // 2
    bolts = 3 if t < 0.75 else 2
    alpha_v = int(255 * (1.0 if t < 0.65 else max(0.15, (1.0 - t) / 0.35)))
    for b in range(bolts):
        ang = rng.uniform(0, math.pi * 2)
        pts = [(cx, cy)]
        cur_x, cur_y = float(cx), float(cy)
        steps = 6
        step_len = (CELL * 0.42 * (0.45 + 0.55 * min(1.0, t * 1.6))) / steps
        for s in range(steps):
            ang += rng.uniform(-0.75, 0.75)
            cur_x += math.cos(ang) * step_len
            cur_y += math.sin(ang) * step_len
            pts.append((int(cur_x), int(cur_y)))
            if s in (2, 4) and rng.random() < 0.7:
                bang = ang + rng.choice([-1, 1]) * rng.uniform(0.5, 1.1)
                bx = cur_x + math.cos(bang) * step_len * 1.4
                by = cur_y + math.sin(bang) * step_len * 1.4
                draw.line([(int(cur_x), int(cur_y)), (int(bx), int(by))], fill=(255, 255, 255, int(alpha_v * 0.75)), width=4)
        draw.line(pts, fill=(255, 255, 255, int(alpha_v * 0.55)), width=12)
        draw.line(pts, fill=(255, 255, 255, alpha_v), width=5)
    glow = img.filter(ImageFilter.GaussianBlur(radius=3.5))
    return Image.alpha_composite(glow, img)


def frame_water_splash(t: float, idx: int) -> Image.Image:
    # Cresting anime water ring + flying foam droplets
    r_ring = 0.18 + 0.68 * (t ** 0.65)
    waves = 1.0 + 0.14 * np.sin(ANG * 6 + t * 3.0) + 0.09 * np.cos(ANG * 10)
    thick = 0.14 * (1.0 - t * 0.55)
    ring = np.clip((thick - np.abs(RAD - r_ring * waves)) * 18.0, 0.0, 1.0)
    # Droplets flying outward
    drops = np.zeros_like(RAD)
    for k in range(10):
        a = (k / 10.0) * math.pi * 2 + 0.25
        dr = min(0.88, r_ring * (1.05 + 0.18 * (k % 3)) + 0.05)
        dx, dy = math.cos(a) * dr, math.sin(a) * dr
        d = np.sqrt((NX - dx) ** 2 + (NY - dy) ** 2)
        drops = np.maximum(drops, np.clip((0.065 * (1.0 - t * 0.4) - d) * 24.0, 0.0, 1.0))
    fade = 1.0 if t < 0.65 else max(0.0, (1.0 - t) / 0.35)
    edge = np.clip((0.96 - RAD) * 12.0, 0.0, 1.0)
    return to_white_rgba(np.clip((ring + drops) * fade * edge, 0.0, 1.0))


def frame_petals(t: float, idx: int) -> Image.Image:
    # Tumbling anime sakura petal / razor leaf spinning in perspective
    rot = t * math.pi * 2.0
    tilt = 0.35 + 0.65 * abs(math.cos(t * math.pi * 2.0))
    c, s = math.cos(rot), math.sin(rot)
    rx = (NX * c - NY * s) / 0.58
    ry = (NX * s + NY * c) / (0.34 * tilt)
    # Pointed teardrop/petal silhouette with notch
    d = np.sqrt(rx * rx + ry * ry)
    notch = np.where((rx > 0.35) & (np.abs(ry) < 0.22), 0.28, 0.0)
    petal = np.clip((0.92 - d - notch) * 12.0, 0.0, 1.0)
    vein = np.clip(0.84 + 0.16 * np.exp(-((ry * 4.0) ** 2)), 0.0, 1.0)
    edge = np.clip((0.95 - RAD) * 10.0, 0.0, 1.0)
    return to_white_rgba(petal * edge, vein)


def frame_energy_pulse(t: float, idx: int) -> Image.Image:
    # Crisp jagged anime energy ring pulsing outward
    r = 0.16 + 0.76 * (t ** 0.6)
    jagged = 1.0 + 0.10 * np.sin(ANG * 12 + t * 4.0) + 0.06 * np.cos(ANG * 7)
    w = 0.12 * (1.0 - t * 0.5)
    ring = np.clip((w - np.abs(RAD - r * jagged)) * 22.0, 0.0, 1.0)
    inner_glow = np.clip((w * 1.9 - np.abs(RAD - r * jagged)) * 8.0, 0.0, 1.0) * 0.45
    fade = 1.0 if t < 0.62 else max(0.0, (1.0 - t) / 0.38)
    edge = np.clip((0.96 - RAD) * 12.0, 0.0, 1.0)
    return to_white_rgba(np.clip((ring + inner_glow) * fade * edge, 0.0, 1.0))


def make_beam_scroll(filename: str, windy: bool = False):
    w, h = 512, 256
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u = x / w * 2 * math.pi  # periodic horizontally -> 100% seamless scroll!
    v = (y - h * 0.5) / (h * 0.5)  # -1..1 across beam width
    if windy:
        ribbon1 = np.exp(-(((v - 0.32 * np.sin(u * 2)) / 0.16) ** 2))
        ribbon2 = np.exp(-(((v + 0.35 * np.sin(u * 3 + 1.2)) / 0.13) ** 2)) * 0.8
        ribbon3 = np.exp(-(((v - 0.18 * np.cos(u * 4)) / 0.10) ** 2)) * 0.7
        alpha = np.clip(ribbon1 + ribbon2 + ribbon3, 0.0, 1.0)
    else:
        core = np.exp(-((v / 0.24) ** 2))
        wave = 0.5 + 0.5 * np.sin(u * 4 + v * 6.0) * np.cos(u * 2 - v * 3.0)
        sheath = np.exp(-((v / 0.62) ** 2)) * (0.45 + 0.55 * wave)
        streaks = np.exp(-(((v - 0.36 * np.sin(u * 3)) / 0.12) ** 2)) * 0.55
        alpha = np.clip(core + sheath * 0.72 + streaks, 0.0, 1.0)
    # Taper vertical edges cleanly to 0
    alpha *= np.clip((0.96 - np.abs(v)) * 12.0, 0.0, 1.0)
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    arr[:, :, 0:3] = 255
    arr[:, :, 3] = (alpha * 255).astype(np.uint8)
    out = OUT_DIR / filename
    Image.fromarray(arr, "RGBA").save(out, "PNG")
    print(f"Generated {out.name} ({w}x{h} seamless beam)")


if __name__ == "__main__":
    make_sheet(frame_explosion, "flip_explosion_v1.png")
    make_sheet(frame_smoke_cel, "flip_smoke_cel_v1.png")
    make_sheet(frame_slash_arc, "flip_slash_arc_v1.png")
    make_sheet(frame_impact_star, "flip_impact_star_v1.png")
    make_sheet(frame_electric, "flip_electric_v1.png")
    make_sheet(frame_water_splash, "flip_water_splash_v1.png")
    make_sheet(frame_petals, "flip_petals_v1.png")
    make_sheet(frame_energy_pulse, "flip_energy_pulse_v1.png")
    make_beam_scroll("beam_energy_scroll_v1.png", windy=False)
    make_beam_scroll("beam_wind_scroll_v1.png", windy=True)
    print(f"All 10 stylized anime VFX textures exported to {OUT_DIR}")
