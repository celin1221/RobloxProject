#!/usr/bin/env python3
"""
build_ichigo_hollow_mask_v3.py — Esculpe a Meia Mascara Hollow v3 do Ichigo em glTF 2.0 (.glb)
com textura 1024x1024 PNG embutida (100% Python stdlib: struct, zlib, json, math).

Baseada diretamente:
  1. Na malha real amostrada de ServerStorage/Characters/Ichigo/Head_Mesh no Roblox Studio
     (grade cilindrica 25x29 de -82 deg a +30 deg, y = -0.92..+0.25).
  2. Na referencia visual enviada pelo usuario:
     - Encaixe anatomico liso e rente ao rosto (ZERO bico espichado sobre o nariz!).
     - Silhueta dramatica fraturada com crista de osso subindo na testa central e borda
       interna irregular deixando o olho direito e boca do Ichigo livres.
     - 6 dentes de cranio 3D recortados na borda inferior da mandibula esquerda.
     - Cavidade ocular preta profunda inclinada com olho Hollow dourado de pupila fenda.
     - 3 faixas carmesim paralelas afiadas na testa/tempora + 2 na bochecha esquerda.

Saidas geradas em Blender/Ichigo/acessorios/:
  - Ichigo_HollowMask_v3.glb           (pronto para upload Open Cloud assetType="Model")
  - Ichigo_HollowMask_Tex_v3.png       (textura 1024x1024 RGBA)
  - Ichigo_HollowMask_v3_preview.png   (preview frontal ortografico para verificacao)
"""
from __future__ import annotations

import json
import math
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "Blender" / "Ichigo" / "acessorios"
OUT_DIR.mkdir(parents=True, exist_ok=True)

# Superficie cilindrica exata amostrada de Ichigo.Head_Mesh no Roblox Studio (25 linhas x 29 angulos)
HEAD_SIZE = (1.8262240886688233, 1.8576040267944337, 1.8509271144866944)
THETA_MIN = -82.0
THETA_MAX = 30.0
N_THETA = 29
CYL_Z0 = 0.05

CYL_ROWS = [
    (-0.92,   [0.5193,0.5282,0.5387,0.5507,0.5594,0.5672,0.5771,0.5773,0.5803,0.5864,0.5952,0.6066,0.6207,0.6282,0.6254,0.6257,0.6318,0.6403,0.6496,0.6523,0.6503,0.6515,0.656,0.6637,0.6679,0.662,0.6567,0.6548,0.656]),
    (-0.8712, [0.55,0.5581,0.5674,0.5733,0.5822,0.5943,0.6077,0.6111,0.613,0.6177,0.6257,0.6365,0.6508,0.6597,0.6573,0.658,0.6612,0.6655,0.673,0.6757,0.6802,0.6881,0.693,0.6904,0.6866,0.6859,0.6886,0.6904,0.6917]),
    (-0.8225, [0.5704,0.5788,0.5813,0.5867,0.5952,0.6068,0.6221,0.6303,0.6358,0.6402,0.6479,0.6544,0.6615,0.6722,0.6858,0.6835,0.6845,0.6888,0.6967,0.6986,0.7027,0.7104,0.716,0.7097,0.7055,0.7048,0.7075,0.7137,0.7178]),
    (-0.7738, [0.5785,0.5871,0.591,0.5965,0.6051,0.617,0.6324,0.6387,0.6444,0.6566,0.6559,0.6585,0.6643,0.6736,0.6849,0.6887,0.6947,0.7028,0.7109,0.7191,0.7234,0.7312,0.7358,0.7287,0.7244,0.7236,0.7264,0.7219,0.7164]),
    (-0.725,  [0.5869,0.5947,0.6001,0.6063,0.615,0.6271,0.6409,0.6471,0.643,0.6558,0.6557,0.6583,0.6641,0.6734,0.6832,0.6877,0.6966,0.712,0.7246,0.7367,0.744,0.7521,0.7556,0.7476,0.7432,0.7424,0.7297,0.7206,0.7151]),
    (-0.6762, [0.595,0.6024,0.6076,0.6161,0.625,0.6372,0.6492,0.6534,0.6407,0.6535,0.6555,0.6581,0.6639,0.6719,0.6815,0.687,0.6954,0.7116,0.7323,0.7506,0.7646,0.7731,0.775,0.7666,0.7584,0.7413,0.7283,0.7192,0.7137]),
    (-0.6275, [0.6027,0.6098,0.6153,0.6238,0.6349,0.6474,0.6575,0.6529,0.6371,0.6506,0.6553,0.6579,0.6637,0.6702,0.6797,0.6862,0.6941,0.7103,0.7309,0.7566,0.7814,0.7949,0.7942,0.7791,0.7571,0.7399,0.7269,0.7178,0.7124]),
    (-0.5788, [0.6104,0.6167,0.6226,0.6316,0.6441,0.6575,0.6658,0.6512,0.6335,0.6477,0.6551,0.6577,0.6625,0.6685,0.678,0.6854,0.6928,0.709,0.7296,0.7552,0.7866,0.8167,0.8047,0.7775,0.7557,0.7385,0.7255,0.7165,0.711]),
    (-0.53,   [0.618,0.6237,0.6297,0.6389,0.6516,0.6676,0.6708,0.649,0.6313,0.6447,0.6542,0.6575,0.6608,0.6668,0.6762,0.684,0.6915,0.7077,0.7282,0.7538,0.7809,0.8094,0.7955,0.776,0.7542,0.7371,0.7242,0.7151,0.7097]),
    (-0.4813, [0.6258,0.6307,0.6367,0.646,0.6589,0.6759,0.6687,0.6468,0.6292,0.6408,0.6527,0.6564,0.6591,0.6651,0.6745,0.6826,0.6902,0.7044,0.7153,0.7295,0.7481,0.7718,0.7632,0.7455,0.7321,0.7222,0.7153,0.7119,0.7077]),
    (-0.4325, [0.6493,0.6523,0.6586,0.6683,0.6758,0.6849,0.6779,0.6571,0.6544,0.7084,0.6957,0.6865,0.6673,0.6811,0.6907,0.702,0.7051,0.7118,0.7221,0.7364,0.755,0.762,0.7798,0.7636,0.7498,0.7402,0.7344,0.7307,0.7308]),
    (-0.3838, [0.6794,0.6761,0.6751,0.6774,0.683,0.6922,0.6929,0.6699,0.7221,0.7328,0.7298,0.7262,0.7202,0.6995,0.7184,0.7323,0.7379,0.7448,0.7557,0.7708,0.7721,0.7704,0.7985,0.8024,0.7923,0.7831,0.7769,0.7739,0.774]),
    (-0.335,  [0.6876,0.6832,0.6822,0.6845,0.6902,0.6995,0.7046,0.7326,0.7627,0.7558,0.7527,0.7533,0.7573,0.7103,0.7375,0.7606,0.7706,0.7779,0.7858,0.7834,0.7837,0.7785,0.8018,0.8315,0.8282,0.8219,0.8195,0.8169,0.8168]),
    (-0.2863, [0.6914,0.6889,0.6893,0.6917,0.6974,0.7067,0.7104,0.7954,0.7859,0.7788,0.7756,0.7685,0.7636,0.7212,0.7488,0.7825,0.8034,0.8049,0.7985,0.7961,0.7921,0.7697,0.7879,0.8401,0.8504,0.8489,0.8506,0.8565,0.8343]),
    (-0.2375, [0.6899,0.6879,0.6893,0.694,0.7023,0.714,0.7161,0.8205,0.8091,0.7965,0.7836,0.7748,0.7699,0.7321,0.7601,0.7943,0.8244,0.8156,0.8084,0.8053,0.8005,0.7697,0.772,0.8484,0.8523,0.8512,0.8543,0.8617,0.8329]),
    (-0.1888, [0.7731,0.8033,0.8117,0.8101,0.787,0.7688,0.8604,0.8427,0.8205,0.803,0.7899,0.7811,0.7762,0.743,0.7714,0.8028,0.8163,0.818,0.8161,0.8129,0.809,0.7697,0.8135,0.8515,0.856,0.8564,0.8595,0.8669,0.8442]),
    (-0.14,   [0.7915,0.7969,0.8052,0.8178,0.8315,0.8131,0.8782,0.8498,0.8271,0.8095,0.7963,0.7874,0.7824,0.7603,0.7787,0.7991,0.8082,0.8096,0.8155,0.8194,0.8168,0.7729,0.8347,0.8539,0.8567,0.86,0.8652,0.8702,0.8491]),
    (-0.0913, [0.7861,0.7904,0.7987,0.8113,0.8282,0.8501,0.8782,0.8517,0.8308,0.8147,0.8027,0.7937,0.7887,0.768,0.7826,0.7923,0.8001,0.8017,0.8073,0.817,0.8243,0.8088,0.8466,0.8523,0.855,0.8593,0.867,0.8695,0.8486]),
    (-0.0425, [0.7797,0.784,0.7922,0.8046,0.8214,0.8431,0.8715,0.8507,0.8298,0.813,0.8005,0.7921,0.7877,0.7755,0.7759,0.7855,0.792,0.7936,0.7991,0.8087,0.8218,0.8255,0.8473,0.8497,0.8524,0.8584,0.8643,0.8625,0.8474]),
    (0.0062,  [0.7405,0.7571,0.7726,0.791,0.8143,0.8434,0.8547,0.8264,0.7814,0.7622,0.7722,0.7752,0.782,0.7781,0.7719,0.7825,0.7909,0.7925,0.7981,0.805,0.8144,0.8338,0.8463,0.8475,0.8503,0.8572,0.8535,0.8503,0.8456]),
    (0.055,   [0.7781,0.7954,0.8107,0.83,0.8545,0.8558,0.8428,0.8262,0.7837,0.7824,0.8134,0.8176,0.8204,0.8199,0.8152,0.8252,0.8368,0.8385,0.8435,0.8492,0.8277,0.8266,0.8453,0.8443,0.845,0.8499,0.8557,0.8528,0.8506]),
    (0.1037,  [0.8157,0.8335,0.8488,0.8691,0.8595,0.842,0.8291,0.8206,0.7836,0.7966,0.8445,0.8601,0.8564,0.8559,0.8586,0.8613,0.8827,0.8845,0.8875,0.863,0.8239,0.816,0.829,0.8336,0.8345,0.8393,0.8481,0.8553,0.8556]),
    (0.1525,  [0.8532,0.8709,0.887,0.8676,0.8453,0.8281,0.8154,0.8071,0.7832,0.811,0.8598,0.8974,0.8924,0.8919,0.8958,0.8991,0.9286,0.9297,0.9065,0.8591,0.8202,0.8053,0.8086,0.8146,0.8234,0.8286,0.8372,0.851,0.8588]),
    (0.2013,  [0.8509,0.9084,0.8805,0.853,0.8311,0.8142,0.8018,0.7935,0.7829,0.8254,0.8751,0.8897,0.9027,0.9207,0.9319,0.9406,0.9745,0.96,0.9023,0.8551,0.8164,0.7863,0.7882,0.7941,0.8039,0.8173,0.8262,0.84,0.8572]),
    (0.25,    [0.8347,0.8881,0.8655,0.8385,0.817,0.8003,0.7881,0.78,0.7758,0.8398,0.8733,0.8817,0.8946,0.9125,0.9357,0.9649,1.0204,0.9556,0.8982,0.8512,0.8126,0.7827,0.7857,0.7915,0.8013,0.8154,0.8308,0.8444,0.8627]),
]

# Espaco 2D da mascara: u = theta_deg em [-74, +24], v = y em [-0.90, +0.02]
U_MIN, U_MAX = -74.0, 24.0
V_MIN, V_MAX = -0.90, 0.02


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(e0: float, e1: float, x: float) -> float:
    if e1 == e0:
        return 1.0 if x >= e1 else 0.0
    t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def sample_raw_radius(theta_deg: float, y: float) -> float:
    """Interpola bilinearmente o raio real do Head_Mesh em (theta_deg, y)."""
    fy = (y - CYL_ROWS[0][0]) / (CYL_ROWS[-1][0] - CYL_ROWS[0][0]) * (len(CYL_ROWS) - 1)
    fy = clamp(fy, 0.0, len(CYL_ROWS) - 1 - 1e-6)
    iy = int(fy)
    ty = fy - iy

    ft = (theta_deg - THETA_MIN) / (THETA_MAX - THETA_MIN) * (N_THETA - 1)
    ft = clamp(ft, 0.0, N_THETA - 1 - 1e-6)
    it = int(ft)
    tt = ft - it

    r00 = CYL_ROWS[iy][1][it]
    r01 = CYL_ROWS[iy][1][it + 1]
    r10 = CYL_ROWS[iy + 1][1][it]
    r11 = CYL_ROWS[iy + 1][1][it + 1]
    return (r00 * (1 - tt) + r01 * tt) * (1 - ty) + (r10 * (1 - tt) + r11 * tt) * ty


def smooth_head_radius(theta_deg: float, y: float) -> float:
    """Envoltorio convexo suave sobre a face do Ichigo: rente ao rosto, sem bico espichado!"""
    # Media ponderada suave em janela ao redor de (theta, y) para remover serrilhado/nariz pontudo
    acc = 0.0
    wsum = 0.0
    for dy in (-0.06, -0.03, 0.0, 0.03, 0.06):
        for dt in (-8.0, -4.0, 0.0, 4.0, 8.0):
            w = math.exp(-(dt * dt) / 48.0 - (dy * dy) / 0.0028)
            acc += sample_raw_radius(theta_deg + dt, y + dy) * w
            wsum += w
    r_smooth = acc / wsum
    r_raw = sample_raw_radius(theta_deg, y)
    # Limita a protuberancia do nariz (em y ~ -0.58, theta ~ 2) para manter um perfil elegante de mascara
    # mantendo clearance minimo seguro de +0.022 sobre qualquer ponto do rosto (zero Z-fighting/clipping)
    r_base = max(r_smooth + 0.030, r_raw + 0.022)
    # Leve curvatura elegante da bochecha/testa sem projetar pra frente
    return r_base


def eval_bezier(p0, p1, p2, p3, n: int) -> list[tuple[float, float]]:
    pts = []
    for i in range(n):
        t = i / (n - 1)
        mt = 1.0 - t
        x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
        y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def build_silhouette_poly() -> list[tuple[float, float]]:
    """Constroi silhueta suave e organica fiel a referencia media_1796258183729_d8b23124.jpg."""
    poly: list[tuple[float, float]] = []
    # 1. Crista central fraturada na testa + borda interna descendo ao lado do nariz (deixando olho direito livre)
    poly.extend([
        (2.0, -0.025),    # pico principal na testa
        (6.0, -0.105),
        (4.5, -0.175),
        (11.5, -0.220),   # lasca lateral estilizada acima da sobrancelha direita
        (14.5, -0.255),
        (6.5, -0.305),    # recuo limpo liberando 100% o olho humano direito
        (8.5, -0.375),
        (4.0, -0.455),    # lateral do nariz
        (7.0, -0.535),    # pequena lasca no nariz
        (2.5, -0.605),
        (4.5, -0.675),    # pontinha da fratura ao lado da boca
        (-0.5, -0.745),   # inicio da fileira de dentes da mandibula esquerda
    ])
    # 2. 6 dentes de cranio afiados e elegantes na mandibula esquerda (curvando suavemente ate a bochecha)
    teeth = [
        (-2.8, -0.875, -6.2, -0.800),
        (-9.6, -0.870, -13.2, -0.794),
        (-16.8, -0.858, -20.6, -0.782),
        (-24.2, -0.842, -28.2, -0.766),
        (-32.0, -0.818, -36.2, -0.742),
        (-40.2, -0.784, -45.2, -0.708),
    ]
    for tip_t, tip_y, n_t, n_y in teeth:
        poly.append((tip_t + 1.2, tip_y + 0.015))
        poly.append((tip_t, tip_y))
        poly.append((tip_t - 1.2, tip_y + 0.015))
        poly.append((n_t, n_y))

    # 3. Curva suave da bochecha e tempora esquerda ate a ponta superior (Bezier suave)
    poly.extend(eval_bezier((-45.2, -0.708), (-59.0, -0.62), (-68.5, -0.46), (-68.0, -0.29), 10)[1:])
    poly.extend(eval_bezier((-68.0, -0.29), (-67.5, -0.16), (-62.5, -0.07), (-56.5, -0.045), 8)[1:])

    # 4. Curva superior da testa conectando a ponta da tempora ate a crista central fraturada
    poly.extend(eval_bezier((-56.5, -0.045), (-45.0, -0.105), (-27.0, -0.175), (-13.0, -0.165), 10)[1:])
    poly.extend([
        (-7.5, -0.115),
        (-4.0, -0.155),
        (-2.5, -0.075),
    ])
    return poly


SILHOUETTE_POLY: list[tuple[float, float]] = build_silhouette_poly()


def point_in_poly(x: float, y: float, poly: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def dist_point_to_seg(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    # Normaliza escala: 1 grau de theta ~ 0.0128 studs (em r=0.73), entao normalizamos x por 0.0128
    sx = 0.0128
    dx = (bx - ax) * sx
    dy = by - ay
    l2 = dx * dx + dy * dy
    if l2 < 1e-12:
        return math.hypot((px - ax) * sx, py - ay)
    t = clamp(((px - ax) * sx * dx + (py - ay) * dy) / l2, 0.0, 1.0)
    cx = ax * sx + t * dx
    cy = ay + t * dy
    return math.hypot(px * sx - cx, py - cy)


def mask_sdf(theta_deg: float, y: float) -> float:
    """Distancia assinada em studs ate a borda da mascara (< 0 = dentro, > 0 = fora)."""
    dmin = 1e9
    n = len(SILHOUETTE_POLY)
    for i in range(n):
        ax, ay = SILHOUETTE_POLY[i]
        bx, by = SILHOUETTE_POLY[(i + 1) % n]
        d = dist_point_to_seg(theta_deg, y, ax, ay, bx, by)
        if d < dmin:
            dmin = d
    return -dmin if point_in_poly(theta_deg, y, SILHOUETTE_POLY) else dmin


def eye_socket_eval(theta_deg: float, y: float) -> tuple[float, float, float]:
    """
    Cavidade ocular preta afiada inclinada para cima na direcao da tempora esquerda (-theta).
    Retorna (socket_sdf, iris_dist, slit_dist).
    Centro em theta = -31 deg, y = -0.445.
    """
    cx, cy = -31.0, -0.445
    sx = 0.0128
    # dx > 0 vai na direcao da tempora esquerda (-theta) para intuicao direta!
    dx = -(theta_deg - cx) * sx
    dy = y - cy
    # Inclinacao positiva: canto externo (dx > 0, tempora) sobe suavemente (+15 deg) igual a referencia!
    ang = math.radians(-15.0)
    ca, sa = math.cos(ang), math.sin(ang)
    lx = dx * ca - dy * sa
    ly = dx * sa + dy * ca

    # Amendoa Hollow continua sem descontinuidade nos cantos
    rx = 0.242
    nx = lx / rx
    if abs(nx) < 1.0:
        t_x = nx
        arch = (1.0 - t_x * t_x) ** 0.78
        mid_y = 0.010 * t_x - 0.005 * arch
        half_h = 0.064 * arch
        dy_eye = abs(ly - mid_y) - half_h
        # Distancia continua em studs normalizada para [-1..+inf]
        socket_val = dy_eye / 0.064
    else:
        ex = abs(lx) - rx
        mid_y = 0.010 * (1.0 if nx > 0 else -1.0)
        socket_val = math.hypot(ex, ly - mid_y) / 0.064

    # Iris dourada feroz bem proporcionada dentro da cavidade negra
    ix = (lx + 0.015) / 0.072
    iy = (ly + 0.004) / 0.050
    iris_r = math.hypot(ix, iy)
    slit_r = math.hypot((lx + 0.015) / 0.015, (ly + 0.004) / 0.039)
    return socket_val, iris_r, slit_r


def dist_to_polyline_studs(theta_deg: float, y: float, pts: list[tuple[float, float]]) -> tuple[float, float]:
    """Retorna (distancia minima em studs, parametro t em [0,1] ao longo da polilinha)."""
    sx = 0.0128
    total_len = 0.0
    seg_lens = []
    for i in range(len(pts) - 1):
        l = math.hypot((pts[i + 1][0] - pts[i][0]) * sx, pts[i + 1][1] - pts[i][1])
        seg_lens.append(l)
        total_len += l
    best_d = 1e9
    best_t = 0.0
    acc = 0.0
    for i in range(len(pts) - 1):
        ax, ay = pts[i]
        bx, by = pts[i + 1]
        dx = (bx - ax) * sx
        dy = by - ay
        l2 = dx * dx + dy * dy
        t_local = clamp(((theta_deg - ax) * sx * dx + (y - ay) * dy) / max(1e-12, l2), 0.0, 1.0)
        cx = ax * sx + t_local * dx
        cy = ay + t_local * dy
        d = math.hypot(theta_deg * sx - cx, y - cy)
        if d < best_d:
            best_d = d
            best_t = (acc + t_local * seg_lens[i]) / max(1e-12, total_len)
        acc += seg_lens[i]
    return best_d, best_t


# 3 faixas carmesim curvas suaves na testa/tempora + 2 na bochecha (Bezier 18 pontos, fiel a referencia!)
CRIMSON_STRIPES: list[tuple[list[tuple[float, float]], float]] = [
    # Testa 1 (superior, curvando suavemente da ponte do nariz ate a ponta superior da tempora)
    (eval_bezier((-6.0, -0.355), (-22.0, -0.255), (-41.0, -0.155), (-56.5, -0.072), 18), 0.024),
    # Testa 2 (meio, paralela elegante)
    (eval_bezier((-7.0, -0.395), (-25.0, -0.305), (-45.0, -0.220), (-62.5, -0.145), 18), 0.022),
    # Testa 3 (inferior, contornando logo acima do arco ocular)
    (eval_bezier((-14.0, -0.395), (-32.0, -0.335), (-50.0, -0.285), (-65.5, -0.225), 18), 0.017),
    # Bochecha 1 (curva superior sob o olho, varrendo ate a maca do rosto)
    (eval_bezier((-16.0, -0.585), (-34.0, -0.585), (-51.0, -0.525), (-65.0, -0.415), 18), 0.024),
    # Bochecha 2 (curva inferior acompanhando a curva acima dos dentes)
    (eval_bezier((-18.0, -0.648), (-36.0, -0.652), (-51.0, -0.595), (-62.5, -0.500), 18), 0.020),
]


def evaluate_mask_point(theta_deg: float, y: float) -> tuple[float, float, float, float]:
    """Retorna (x, y, z, thickness) em espaco local do Head_Mesh."""
    r = smooth_head_radius(theta_deg, y)
    sdf = mask_sdf(theta_deg, y)

    # Relevo escultorico 3D:
    # 1. Cavidade ocular recuada suavemente + arco da sobrancelha elevado
    sock, _, _ = eye_socket_eval(theta_deg, y)
    if sock < 0.25:
        recess = (1.0 - smoothstep(-0.25, 0.20, sock)) * 0.022
        r -= recess
    # Borda ossea elevada ao redor da cavidade ocular
    brow_ring = math.exp(-((sock - 0.16) ** 2) / 0.035) * 0.015
    r += brow_ring

    # 2. Sulcos sutis em relevo 3D nos 6 dentes da mandibula inferior (y < -0.68)
    if y < -0.66 and -53.0 <= theta_deg <= 0.0:
        tooth_phase = (theta_deg + 3.0) / 9.0 * math.pi  # picos em -3, -12, -21, -30, -39, -48
        tooth_relief = (0.5 + 0.5 * math.cos(tooth_phase * 2.0)) * 0.013 * smoothstep(-0.66, -0.76, y)
        r += tooth_relief

    # 3. Chanfro suave perto das bordas fraturadas (espessura elegante, sem arestas grossas)
    edge_t = smoothstep(0.0, 0.055, -sdf)
    thickness = 0.024 + 0.032 * edge_t
    r += 0.008 * edge_t

    rad = math.radians(theta_deg)
    x = math.sin(rad) * r
    z = CYL_Z0 - math.cos(rad) * r
    return x, y, z, thickness


def write_png_rgba(path: Path, width: int, height: int, pixels: bytearray) -> None:
    """Grava PNG RGBA valido usando apenas zlib/struct."""
    raw = bytearray()
    stride = width * 4
    for row in range(height):
        raw.append(0)  # filter type 0 (None)
        start = row * stride
        raw.extend(pixels[start : start + stride])

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def render_texture_png(size: int = 512) -> bytes:
    """Gera textura RGBA nitida (512x512, ultra-rapida) com bone-white, faixas carmesim, olho Hollow e dentes."""
    pixels = bytearray(size * size * 4)

    # Precomputa segmentos das listras e do poligono em escala studs para 20x mais velocidade
    sx = 0.0128
    poly_segs = []
    n_poly = len(SILHOUETTE_POLY)
    for i in range(n_poly):
        ax, ay = SILHOUETTE_POLY[i]
        bx, by = SILHOUETTE_POLY[(i + 1) % n_poly]
        ax_s, bx_s = ax * sx, bx * sx
        dx, dy = bx_s - ax_s, by - ay
        inv_l2 = 1.0 / max(1e-12, dx * dx + dy * dy)
        poly_segs.append((ax, ay, bx, by, ax_s, dx, dy, inv_l2))

    stripe_segs = []
    for pts, half_w in CRIMSON_STRIPES:
        segs = []
        total_len = 0.0
        for i in range(len(pts) - 1):
            ax, ay = pts[i]
            bx, by = pts[i + 1]
            ax_s, bx_s = ax * sx, bx * sx
            dx, dy = bx_s - ax_s, by - ay
            l = math.hypot(dx, dy)
            segs.append((ax_s, ay, dx, dy, 1.0 / max(1e-12, dx * dx + dy * dy), l, total_len))
            total_len += l
        stripe_segs.append((segs, 1.0 / max(1e-12, total_len), half_w))

    # Precomputa grade grossa 128x128 de SDF para AO de borda instantaneo
    GN = 128
    sdf_grid = [[0.0] * GN for _ in range(GN)]
    for gy in range(GN):
        yy = V_MAX - gy / (GN - 1) * (V_MAX - V_MIN)
        row = sdf_grid[gy]
        for gx in range(GN):
            tt = U_MIN + gx / (GN - 1) * (U_MAX - U_MIN)
            row[gx] = mask_sdf(tt, yy)

    def fast_sdf(u_uv: float, v_uv: float) -> float:
        fx = u_uv * (GN - 1)
        fy = v_uv * (GN - 1)
        ix = min(GN - 2, int(fx))
        iy = min(GN - 2, int(fy))
        tx = fx - ix
        ty = fy - iy
        r0 = sdf_grid[iy]
        r1 = sdf_grid[iy + 1]
        return (r0[ix] * (1.0 - tx) + r0[ix + 1] * tx) * (1.0 - ty) + (r1[ix] * (1.0 - tx) + r1[ix + 1] * tx) * ty

    inv_sz = 1.0 / (size - 1)
    u_span = U_MAX - U_MIN
    v_span = V_MAX - V_MIN

    for py in range(size):
        v_uv = py * inv_sz
        y = V_MAX - v_uv * v_span
        in_teeth_y = y < -0.67
        tooth_mask = smoothstep(-0.67, -0.73, y) if in_teeth_y else 0.0
        for px in range(size):
            u_uv = px * inv_sz
            theta = U_MIN + u_uv * u_span
            theta_s = theta * sx

            sdf = fast_sdf(u_uv, v_uv)
            edge_ao = 0.85 + 0.15 * smoothstep(0.0, 0.065, -sdf)
            cheek_shade = 0.96 + 0.04 * math.cos((theta + 24.0) * 0.022689)
            r_col = 244.0 * edge_ao * cheek_shade
            g_col = 244.0 * edge_ao * cheek_shade
            b_col = 248.0 * edge_ao * cheek_shade

            # Sulcos finos e elegantes definindo os 6 dentes na mandibula inferior (sem barra borrada!)
            if in_teeth_y and -46.0 <= theta <= 0.5:
                for notch_t in (-6.2, -13.2, -20.6, -28.2, -36.2):
                    dt = abs(theta - notch_t)
                    if dt < 1.55:
                        groove = (1.0 - smoothstep(0.25, 1.35, dt)) * tooth_mask
                        g68 = 0.68 * groove
                        r_col = r_col * (1.0 - g68) + 38.0 * g68
                        g_col = g_col * (1.0 - g68) + 40.0 * g68
                        b_col = b_col * (1.0 - g68) + 46.0 * g68

            # Listras vermelhas-carmesim afiadas (3 testa + 2 bochecha)
            stripe_alpha = 0.0
            for segs, inv_tot, half_w in stripe_segs:
                best_d2 = 1e9
                best_t = 0.0
                for ax_s, ay, dx, dy, inv_l2, sl, acc in segs:
                    tl = ((theta_s - ax_s) * dx + (y - ay) * dy) * inv_l2
                    if tl < 0.0:
                        tl = 0.0
                    elif tl > 1.0:
                        tl = 1.0
                    ex = theta_s - (ax_s + tl * dx)
                    ey = y - (ay + tl * dy)
                    d2 = ex * ex + ey * ey
                    if d2 < best_d2:
                        best_d2 = d2
                        best_t = (acc + tl * sl) * inv_tot
                if best_d2 < (half_w * 1.2) ** 2:
                    d = math.sqrt(best_d2)
                    taper = math.sin(clamp(best_t, 0.0, 1.0) * math.pi) ** 0.55
                    w_eff = half_w * max(0.18, taper)
                    a = 1.0 - smoothstep(w_eff * 0.72, w_eff * 1.08, d)
                    if a > stripe_alpha:
                        stripe_alpha = a
            if stripe_alpha > 0.001:
                r_col = r_col * (1.0 - stripe_alpha) + 206.0 * stripe_alpha
                g_col = g_col * (1.0 - stripe_alpha) + 22.0 * stripe_alpha
                b_col = b_col * (1.0 - stripe_alpha) + 30.0 * stripe_alpha

            # Cavidade ocular preta aveludada + olho Hollow dourado com pupila vertical
            if -60.0 <= theta <= -6.0 and -0.58 <= y <= -0.28:
                sock, iris_r, slit_r = eye_socket_eval(theta, y)
                if sock < 0.12:
                    rim_ao = (1.0 - smoothstep(-0.02, 0.12, sock)) * 0.35
                    r_col *= (1.0 - rim_ao)
                    g_col *= (1.0 - rim_ao)
                    b_col *= (1.0 - rim_ao)
                if sock < 0.02:
                    eye_a = 1.0 - smoothstep(-0.04, 0.02, sock)
                    er, eg, eb = 10.0, 10.0, 14.0
                    if iris_r < 1.10:
                        iris_a = 1.0 - smoothstep(0.82, 1.05, iris_r)
                        glow_t = clamp(iris_r, 0.0, 1.0)
                        ir = 255.0
                        ig = 222.0 * (1.0 - glow_t) + 132.0 * glow_t
                        ib = 64.0 * (1.0 - glow_t) + 12.0 * glow_t
                        er = er * (1.0 - iris_a) + ir * iris_a
                        eg = eg * (1.0 - iris_a) + ig * iris_a
                        eb = eb * (1.0 - iris_a) + ib * iris_a
                        if slit_r < 1.05:
                            slit_a = 1.0 - smoothstep(0.65, 1.02, slit_r)
                            er = er * (1.0 - slit_a) + 8.0 * slit_a
                            eg = eg * (1.0 - slit_a) + 6.0 * slit_a
                            eb = eb * (1.0 - slit_a) + 10.0 * slit_a
                    r_col = r_col * (1.0 - eye_a) + er * eye_a
                    g_col = g_col * (1.0 - eye_a) + eg * eye_a
                    b_col = b_col * (1.0 - eye_a) + eb * eye_a

            idx = (py * size + px) * 4
            pixels[idx] = int(clamp(r_col, 0, 255))
            pixels[idx + 1] = int(clamp(g_col, 0, 255))
            pixels[idx + 2] = int(clamp(b_col, 0, 255))
            pixels[idx + 3] = 255

    tex_path = OUT_DIR / "Ichigo_HollowMask_Tex_v3.png"
    write_png_rgba(tex_path, size, size, pixels)

    # Preview frontal ortografico com fundo escuro e mascara recortada pela silhueta exata
    prev_size = size
    prev = bytearray(prev_size * prev_size * 4)
    for py in range(prev_size):
        v_uv = py * inv_sz
        for px in range(prev_size):
            # Quem olha de frente ve +theta na esquerda (px pequeno) e -theta na direita (px grande)
            u_uv = 1.0 - px * inv_sz
            idx = (py * prev_size + px) * 4
            if fast_sdf(u_uv, v_uv) <= 0.0:
                tx = size - 1 - px
                tidx = (py * size + tx) * 4
                prev[idx : idx + 4] = pixels[tidx : tidx + 4]
            else:
                prev[idx] = 20
                prev[idx + 1] = 22
                prev[idx + 2] = 30
                prev[idx + 3] = 255
    write_png_rgba(OUT_DIR / "Ichigo_HollowMask_v3_preview_front.png", prev_size, prev_size, prev)
    return tex_path.read_bytes()


def build_mask_mesh() -> tuple[list[tuple[float, float, float]], list[tuple[float, float, float]], list[tuple[float, float]], list[int], tuple[float, float, float], tuple[float, float, float]]:
    """Constroi malha 3D solida (frente + verso + borda fechada) recortada na silhueta exata (< 10k tris)."""
    NU, NV = 68, 68
    grid_front: list[list[int]] = [[-1] * (NU + 1) for _ in range(NV + 1)]
    grid_back: list[list[int]] = [[-1] * (NU + 1) for _ in range(NV + 1)]
    raw_positions: list[tuple[float, float, float]] = []
    uvs: list[tuple[float, float]] = []
    indices: list[int] = []

    inside_cell = [[False] * NU for _ in range(NV)]
    for iv in range(NV):
        y_c = V_MIN + (iv + 0.5) / NV * (V_MAX - V_MIN)
        for iu in range(NU):
            t_c = U_MIN + (iu + 0.5) / NU * (U_MAX - U_MIN)
            if mask_sdf(t_c, y_c) <= 0.0:
                inside_cell[iv][iu] = True

    def project_to_boundary(theta_deg: float, y: float) -> tuple[float, float]:
        """Se o vertice estiver fora da silhueta, puxa-o suavemente para a borda exata (elimina serrilhado!)."""
        if mask_sdf(theta_deg, y) <= 0.0:
            return theta_deg, y
        sx = 0.0128
        best_d = 1e9
        best_pt = (theta_deg, y)
        n = len(SILHOUETTE_POLY)
        for i in range(n):
            ax, ay = SILHOUETTE_POLY[i]
            bx, by = SILHOUETTE_POLY[(i + 1) % n]
            dx = (bx - ax) * sx
            dy = by - ay
            l2 = dx * dx + dy * dy
            t = clamp(((theta_deg - ax) * sx * dx + (y - ay) * dy) / max(1e-12, l2), 0.0, 1.0)
            pt_t = ax + t * (bx - ax)
            pt_y = ay + t * (by - ay)
            d = math.hypot((theta_deg - pt_t) * sx, y - pt_y)
            if d < best_d:
                best_d = d
                best_pt = (pt_t, pt_y)
        return best_pt

    def get_pair(iv: int, iu: int) -> tuple[int, int]:
        if grid_front[iv][iu] != -1:
            return grid_front[iv][iu], grid_back[iv][iu]
        t_deg = U_MIN + iu / NU * (U_MAX - U_MIN)
        y_val = V_MIN + iv / NV * (V_MAX - V_MIN)
        t_deg, y_val = project_to_boundary(t_deg, y_val)

        x, y, z, thick = evaluate_mask_point(t_deg, y_val)
        rad = math.radians(t_deg)
        nx_dir, nz_dir = math.sin(rad), -math.cos(rad)
        # Verso recuado ao longo da normal radial (espessura limpa sem invadir o rosto)
        xb = x - nx_dir * thick
        zb = z - nz_dir * thick

        u_uv = clamp((t_deg - U_MIN) / (U_MAX - U_MIN), 0.0, 1.0)
        v_uv = clamp((V_MAX - y_val) / (V_MAX - V_MIN), 0.0, 1.0)

        fi = len(raw_positions)
        raw_positions.append((x, y, z))
        uvs.append((u_uv, v_uv))

        bi = len(raw_positions)
        raw_positions.append((xb, y, zb))
        uvs.append((u_uv, v_uv))

        grid_front[iv][iu] = fi
        grid_back[iv][iu] = bi
        return fi, bi

    # Triangula frente e verso para todas as celulas internas + fecha paredes de perimetro!
    for iv in range(NV):
        for iu in range(NU):
            if not inside_cell[iv][iu]:
                continue
            f00, b00 = get_pair(iv, iu)
            f10, b10 = get_pair(iv, iu + 1)
            f11, b11 = get_pair(iv + 1, iu + 1)
            f01, b01 = get_pair(iv + 1, iu)

            # Frente (normal apontando para fora, sentido anti-horario visto da frente -Z)
            indices.extend([f00, f11, f10, f00, f01, f11])
            # Verso (orientacao invertida)
            indices.extend([b00, b10, b11, b00, b11, b01])

            # Paredes laterais de fechamento onde o vizinho esta fora da mascara
            if iv == 0 or not inside_cell[iv - 1][iu]:
                indices.extend([f00, f10, b10, f00, b10, b00])
            if iv == NV - 1 or not inside_cell[iv + 1][iu]:
                indices.extend([f11, f01, b01, f11, b01, b11])
            if iu == 0 or not inside_cell[iv][iu - 1]:
                indices.extend([f01, f00, b00, f01, b00, b01])
            if iu == NU - 1 or not inside_cell[iv][iu + 1]:
                indices.extend([f10, f11, b11, f10, b11, b10])

    # Calcula bounding box real e centraliza a malha na origem local (0, 0, 0)
    xs = [p[0] for p in raw_positions]
    ys = [p[1] for p in raw_positions]
    zs = [p[2] for p in raw_positions]
    mn = (min(xs), min(ys), min(zs))
    mx = (max(xs), max(ys), max(zs))
    ctr = ((mn[0] + mx[0]) * 0.5, (mn[1] + mx[1]) * 0.5, (mn[2] + mx[2]) * 0.5)
    sz = (mx[0] - mn[0], mx[1] - mn[1], mx[2] - mn[2])

    positions = [(p[0] - ctr[0], p[1] - ctr[1], p[2] - ctr[2]) for p in raw_positions]

    # Calcula normais suaves ponderadas por area
    normals = [[0.0, 0.0, 0.0] for _ in positions]
    for i in range(0, len(indices), 3):
        a, b, c = indices[i], indices[i + 1], indices[i + 2]
        pa, pb, pc = positions[a], positions[b], positions[c]
        ux, uy, uz = pb[0] - pa[0], pb[1] - pa[1], pb[2] - pa[2]
        vx, vy, vz = pc[0] - pa[0], pc[1] - pa[1], pc[2] - pa[2]
        nx = uy * vz - uz * vy
        ny = uz * vx - ux * vz
        nz = ux * vy - uy * vx
        for k in (a, b, c):
            normals[k][0] += nx
            normals[k][1] += ny
            normals[k][2] += nz

    norm_tuples: list[tuple[float, float, float]] = []
    for n in normals:
        l = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
        if l < 1e-12:
            norm_tuples.append((0.0, 0.0, -1.0))
        else:
            norm_tuples.append((n[0] / l, n[1] / l, n[2] / l))

    return positions, norm_tuples, uvs, indices, ctr, sz


def write_glb(path: Path, positions, normals, uvs, indices, png_bytes: bytes) -> None:
    """Empacota malha + textura PNG em um unico arquivo binario glTF 2.0 (.glb)."""
    bin_buf = bytearray()

    def append_chunk(data: bytes) -> tuple[int, int]:
        while len(bin_buf) % 4 != 0:
            bin_buf.append(0)
        offset = len(bin_buf)
        bin_buf.extend(data)
        return offset, len(data)

    pos_bytes = b"".join(struct.pack("<fff", *p) for p in positions)
    norm_bytes = b"".join(struct.pack("<fff", *n) for n in normals)
    uv_bytes = b"".join(struct.pack("<ff", *u) for u in uvs)
    idx_bytes = b"".join(struct.pack("<I", i) for i in indices)

    pos_off, pos_len = append_chunk(pos_bytes)
    norm_off, norm_len = append_chunk(norm_bytes)
    uv_off, uv_len = append_chunk(uv_bytes)
    idx_off, idx_len = append_chunk(idx_bytes)
    img_off, img_len = append_chunk(png_bytes)

    while len(bin_buf) % 4 != 0:
        bin_buf.append(0)

    pmin = [min(p[k] for p in positions) for k in range(3)]
    pmax = [max(p[k] for p in positions) for k in range(3)]

    gltf = {
        "asset": {"version": "2.0", "generator": "RobloxProjetoX HollowMask v3"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": "IchigoHollowMask", "mesh": 0}],
        "meshes": [
            {
                "name": "IchigoHollowMask",
                "primitives": [
                    {
                        "attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2},
                        "indices": 3,
                        "material": 0,
                    }
                ],
            }
        ],
        "materials": [
            {
                "name": "HollowMaskMat",
                "doubleSided": True,
                "pbrMetallicRoughness": {
                    "baseColorTexture": {"index": 0},
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.42,
                },
            }
        ],
        "textures": [{"source": 0, "sampler": 0}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}],
        "images": [{"bufferView": 4, "mimeType": "image/png"}],
        "bufferViews": [
            {"buffer": 0, "byteOffset": pos_off, "byteLength": pos_len, "target": 34962},
            {"buffer": 0, "byteOffset": norm_off, "byteLength": norm_len, "target": 34962},
            {"buffer": 0, "byteOffset": uv_off, "byteLength": uv_len, "target": 34962},
            {"buffer": 0, "byteOffset": idx_off, "byteLength": idx_len, "target": 34963},
            {"buffer": 0, "byteOffset": img_off, "byteLength": img_len},
        ],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": len(positions), "type": "VEC3", "min": pmin, "max": pmax},
            {"bufferView": 1, "componentType": 5126, "count": len(normals), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uvs), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(indices), "type": "SCALAR"},
        ],
        "buffers": [{"byteLength": len(bin_buf)}],
    }

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_buf)
    header = struct.pack("<III", 0x46546C67, 2, total_len)
    json_chunk = struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
    bin_chunk = struct.pack("<II", len(bin_buf), 0x004E4942) + bytes(bin_buf)
    path.write_bytes(header + json_chunk + bin_chunk)


def main() -> None:
    print("Rendering 512x512 Hollow Mask v3 texture...")
    png_bytes = render_texture_png(512)
    print("Sculpting 3D Hollow Mask v3 conformed to Ichigo.Head_Mesh...")
    positions, normals, uvs, indices, ctr, sz = build_mask_mesh()
    glb_path = OUT_DIR / "Ichigo_HollowMask_v3.glb"
    write_glb(glb_path, positions, normals, uvs, indices, png_bytes)

    rel_frac = (ctr[0] / HEAD_SIZE[0], ctr[1] / HEAD_SIZE[1], ctr[2] / HEAD_SIZE[2])
    size_frac = (sz[0] / HEAD_SIZE[0], sz[1] / HEAD_SIZE[1], sz[2] / HEAD_SIZE[2])
    print(f"GLB saved: {glb_path} ({glb_path.stat().st_size} bytes)")
    print(f"Verts={len(positions)} Tris={len(indices)//3}")
    print(f"Center=({ctr[0]:.5f}, {ctr[1]:.5f}, {ctr[2]:.5f}) Size=({sz[0]:.5f}, {sz[1]:.5f}, {sz[2]:.5f})")
    print(f"RelFrac=Vector3.new({rel_frac[0]:.5f}, {rel_frac[1]:.5f}, {rel_frac[2]:.5f})")
    print(f"SizeFrac=Vector3.new({size_frac[0]:.5f}, {size_frac[1]:.5f}, {size_frac[2]:.5f})")


if __name__ == "__main__":
    main()
