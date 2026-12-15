"""Blender 5.3 headless generator for 7 organic stylized anime VFX meshes (.fbx).
Run: D:\\Blender\\blender.exe --background --python scripts/build_vfx_meshes.py
Outputs to Blender/Vfx/meshes/*.fbx (never overwrites unrelated assets; versioned _v1).
"""
import math
import os
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

OUT_DIR = Path(__file__).resolve().parent.parent / "Blender" / "Vfx" / "meshes"
OUT_DIR.mkdir(parents=True, exist_ok=True)


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export_fbx(obj, filename: str, flat_shaded: bool = False):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if flat_shaded:
        bpy.ops.object.shade_flat()
    else:
        bpy.ops.object.shade_smooth()
    out_path = str(OUT_DIR / filename)
    bpy.ops.export_scene.fbx(
        filepath=out_path,
        use_selection=True,
        apply_scale_options="FBX_SCALE_ALL",
        axis_forward="-Z",
        axis_up="Y",
        mesh_smooth_type="OFF" if flat_shaded else "FACE",
    )
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    print(f"Exported {filename} ({tris} tris)")


def make_obj(name: str, bm: bmesh.types.BMesh):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_slash_crescent():
    """Sharp curved anime blade crescent with tapered tips and raised energy ridge."""
    reset_scene()
    bm = bmesh.new()
    segs = 28
    rings = []
    for i in range(segs + 1):
        u = i / segs
        ang = math.radians(-115 + u * 230)
        taper = math.sin(u * math.pi) ** 0.72
        r_mid = 2.0 + 0.18 * math.sin(u * math.pi)
        width = 0.92 * taper
        thick = 0.22 * taper
        # Slightly twisted blade angle for dynamic silhouette
        ca, sa = math.cos(ang), math.sin(ang)
        r_out = r_mid + width * 0.62
        r_in = r_mid - width * 0.38
        # 4 cross-section vertices: outer knife edge, top ridge, inner tail, bottom ridge
        v_out = bm.verts.new((ca * r_out, 0.0, sa * r_out))
        v_top = bm.verts.new((ca * (r_mid + width * 0.12), thick, sa * (r_mid + width * 0.12)))
        v_in = bm.verts.new((ca * r_in, 0.0, sa * r_in))
        v_bot = bm.verts.new((ca * (r_mid + width * 0.12), -thick * 0.7, sa * (r_mid + width * 0.12)))
        rings.append((v_out, v_top, v_in, v_bot))

    for i in range(segs):
        a = rings[i]
        b = rings[i + 1]
        for j in range(4):
            jn = (j + 1) % 4
            bm.faces.new((a[j], a[jn], b[jn], b[j]))

    obj = make_obj("vfx_slash_crescent_v1", bm)
    export_fbx(obj, "vfx_slash_crescent_v1.fbx")


def build_shock_dome():
    """Twisted anime impact shockwave dome with organic serrated ridges."""
    reset_scene()
    bm = bmesh.new()
    u_segs = 28
    v_segs = 10
    grid = []
    for vi in range(v_segs + 1):
        v = vi / v_segs
        phi = v * math.pi * 0.52  # slightly over hemisphere
        row = []
        for ui in range(u_segs):
            u = ui / u_segs
            theta = u * math.pi * 2 + v * 0.65  # swirl twist
            ridge = 1.0 + 0.11 * math.sin(u * math.pi * 14) * math.sin(v * math.pi)
            jagged_rim = 1.0 + (0.14 * math.sin(u * math.pi * 10) if v > 0.75 else 0.0)
            r = math.sin(phi) * 2.0 * ridge * jagged_rim
            y = math.cos(phi) * 1.45 * (1.0 - 0.08 * math.sin(u * math.pi * 6))
            row.append(bm.verts.new((math.cos(theta) * r, y, math.sin(theta) * r)))
        grid.append(row)

    for vi in range(v_segs):
        for ui in range(u_segs):
            un = (ui + 1) % u_segs
            bm.faces.new((grid[vi][ui], grid[vi][un], grid[vi + 1][un], grid[vi + 1][ui]))

    obj = make_obj("vfx_shock_dome_v1", bm)
    export_fbx(obj, "vfx_shock_dome_v1.fbx")


def build_wind_vortex():
    """Twin intertwined spiral ribbons rising in a stylized tornado funnel."""
    reset_scene()
    bm = bmesh.new()
    segs = 36
    for strand in range(2):
        phase = strand * math.pi
        rings = []
        for i in range(segs + 1):
            u = i / segs
            ang = phase + u * math.pi * 5.2
            r = 0.75 + u * 1.85
            y = -1.6 + u * 3.8
            taper = math.sin(u * math.pi) ** 0.65
            w = 0.42 * taper
            th = 0.08 * taper
            ca, sa = math.cos(ang), math.sin(ang)
            v0 = bm.verts.new((ca * (r + th), y + w * 0.5, sa * (r + th)))
            v1 = bm.verts.new((ca * (r - th), y + w * 0.5, sa * (r - th)))
            v2 = bm.verts.new((ca * (r - th), y - w * 0.5, sa * (r - th)))
            v3 = bm.verts.new((ca * (r + th), y - w * 0.5, sa * (r + th)))
            rings.append((v0, v1, v2, v3))
        for i in range(segs):
            a, b = rings[i], rings[i + 1]
            for j in range(4):
                jn = (j + 1) % 4
                bm.faces.new((a[j], a[jn], b[jn], b[j]))

    obj = make_obj("vfx_wind_vortex_v1", bm)
    export_fbx(obj, "vfx_wind_vortex_v1.fbx")


def build_impact_ring():
    """Jagged sonic impact ring with radiating anime spike flares."""
    reset_scene()
    bm = bmesh.new()
    segs = 32
    rings = []
    for i in range(segs):
        u = i / segs
        ang = u * math.pi * 2
        spike = 1.0 + 0.24 * (0.5 + 0.5 * math.sin(ang * 8)) + 0.10 * math.cos(ang * 13)
        r_out = 2.1 * spike
        r_in = 1.42
        h = 0.26 * (1.0 + 0.35 * math.sin(ang * 8))
        ca, sa = math.cos(ang), math.sin(ang)
        v_out = bm.verts.new((ca * r_out, 0.0, sa * r_out))
        v_top = bm.verts.new((ca * (r_in + 0.28), h, sa * (r_in + 0.28)))
        v_in = bm.verts.new((ca * r_in, 0.0, sa * r_in))
        v_bot = bm.verts.new((ca * (r_in + 0.28), -h * 0.6, sa * (r_in + 0.28)))
        rings.append((v_out, v_top, v_in, v_bot))

    for i in range(segs):
        a = rings[i]
        b = rings[(i + 1) % segs]
        for j in range(4):
            jn = (j + 1) % 4
            bm.faces.new((a[j], a[jn], b[jn], b[j]))

    obj = make_obj("vfx_impact_ring_v1", bm)
    export_fbx(obj, "vfx_impact_ring_v1.fbx")


def build_rock_spike():
    """Asymmetric faceted earth/crystal spike bursting upward."""
    reset_scene()
    bm = bmesh.new()
    sides = 7
    levels = [
        (0.0, 1.05, 0.0, 0.0),
        (0.9, 0.88, 0.08, 0.05),
        (2.1, 0.52, -0.06, 0.10),
        (3.2, 0.22, 0.04, -0.04),
    ]
    rows = []
    for li, (y, rad, ox, oz) in enumerate(levels):
        row = []
        for s in range(sides):
            ang = (s / sides) * math.pi * 2 + li * 0.14
            jitter = 0.82 + 0.32 * ((math.sin(s * 2.7 + li * 1.9) + 1) * 0.5)
            row.append(bm.verts.new((ox + math.cos(ang) * rad * jitter, y, oz + math.sin(ang) * rad * jitter)))
        rows.append(row)
    tip = bm.verts.new((0.06, 4.1, -0.05))
    base_center = bm.verts.new((0.0, 0.0, 0.0))

    for li in range(len(rows) - 1):
        for s in range(sides):
            sn = (s + 1) % sides
            bm.faces.new((rows[li][s], rows[li][sn], rows[li + 1][sn], rows[li + 1][s]))
    for s in range(sides):
        sn = (s + 1) % sides
        bm.faces.new((rows[-1][s], rows[-1][sn], tip))
        bm.faces.new((rows[0][sn], rows[0][s], base_center))

    obj = make_obj("vfx_rock_spike_v1", bm)
    export_fbx(obj, "vfx_rock_spike_v1.fbx")


def build_beam_spiral():
    """Hollow twin-helix sleeve wrapping forward along -Z for anime energy beams."""
    reset_scene()
    bm = bmesh.new()
    segs = 40
    for strand in range(2):
        phase = strand * math.pi
        rings = []
        for i in range(segs + 1):
            u = i / segs
            ang = phase + u * math.pi * 6.0
            z = (u - 0.5) * 8.0
            r = 1.05 + 0.15 * math.sin(u * math.pi * 4)
            taper = math.sin(u * math.pi) ** 0.45
            w = 0.36 * taper
            th = 0.07 * taper
            ca, sa = math.cos(ang), math.sin(ang)
            v0 = bm.verts.new((ca * (r + th), sa * (r + th), z + w * 0.5))
            v1 = bm.verts.new((ca * (r - th), sa * (r - th), z + w * 0.5))
            v2 = bm.verts.new((ca * (r - th), sa * (r - th), z - w * 0.5))
            v3 = bm.verts.new((ca * (r + th), sa * (r + th), z - w * 0.5))
            rings.append((v0, v1, v2, v3))
        for i in range(segs):
            a, b = rings[i], rings[i + 1]
            for j in range(4):
                jn = (j + 1) % 4
                bm.faces.new((a[j], a[jn], b[jn], b[j]))

    obj = make_obj("vfx_beam_spiral_v1", bm)
    export_fbx(obj, "vfx_beam_spiral_v1.fbx")


def build_aura_shell():
    """Organic energy orb shell with harmonic surface displacement."""
    reset_scene()
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.6)
    for v in bm.verts:
        p = v.co.normalized()
        disp = 1.0 + 0.12 * math.sin(p.x * 5.0 + p.y * 4.0) * math.cos(p.z * 5.0)
        v.co *= disp
    obj = make_obj("vfx_aura_shell_v1", bm)
    export_fbx(obj, "vfx_aura_shell_v1.fbx")


def build_rock_chunk():
    """Stylized angular low-poly anime rock chunk (flat-shaded crisp facets, zero blocky edges)."""
    reset_scene()
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
    # Sculpt crisp asymmetric anime debris silhouette via deterministic plane-clipping + angular ridges
    clip_planes = [
        (Vector((0.82, 0.45, 0.35)).normalized(), 0.72),
        (Vector((-0.75, 0.55, -0.35)).normalized(), 0.68),
        (Vector((0.15, -0.92, 0.36)).normalized(), 0.58),
        (Vector((-0.30, -0.40, 0.86)).normalized(), 0.74),
        (Vector((0.45, 0.25, -0.85)).normalized(), 0.70),
        (Vector((-0.88, -0.22, 0.42)).normalized(), 0.76),
    ]
    for v in bm.verts:
        p = v.co.copy()
        # Non-uniform rocky elongation (natural fractured slab proportions)
        p.x *= 1.18
        p.y *= 0.78
        p.z *= 0.96
        # Subtle crystalline ridge displacement
        ang_noise = 0.08 * math.sin(p.x * 4.7 + p.z * 3.1) + 0.06 * math.cos(p.y * 5.3 - p.x * 2.9)
        p *= (1.0 + ang_noise)
        # Flatten vertices against fracture planes to produce sharp stylized anime facets
        for n, d in clip_planes:
            proj = p.dot(n)
            if proj > d:
                p -= n * (proj - d) * 0.88
        v.co = p

    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.06)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    obj = make_obj("vfx_rock_chunk_v1", bm)
    export_fbx(obj, "vfx_rock_chunk_v1.fbx", flat_shaded=True)


if __name__ == "__main__":
    build_slash_crescent()
    build_shock_dome()
    build_wind_vortex()
    build_impact_ring()
    build_rock_spike()
    build_beam_spiral()
    build_aura_shell()
    build_rock_chunk()
    print(f"All 8 stylized VFX meshes exported to {OUT_DIR}")
