"""
build_sarutobi_dragons.py
Otimiza e pinta a cabeca de dragao oriental (dragonhiruzen.fbx) no Blender 5.3.0
sem usar a textura original do Tripo, gerando 3 variacoes elementais estilizadas
em anime (Doton / Katon / Suiton) com texturas bakeadas + previews de validacao.
"""
import math
import os
import bpy
from mathutils import Vector

SRC_FBX = r"C:\Users\vieir\Desktop\dragonhiruzen.fbx"
REPO_ROOT = os.getcwd()
OUT_VFX_DIR = os.path.join(REPO_ROOT, "Blender", "Sarutobi", "vfx")
PREVIEW_DIR = r"C:\Users\vieir\.gemini\antigravity\brain\fefaff95-6ce0-42bc-a97f-21da23c76e6f\scratch"
os.makedirs(OUT_VFX_DIR, exist_ok=True)
os.makedirs(PREVIEW_DIR, exist_ok=True)


def load_clean_mesh():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=SRC_FBX)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert meshes, "No mesh found in FBX"
    obj = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for m in meshes:
            m.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.join()

    # Remove non-mesh objects
    for o in list(bpy.context.scene.objects):
        if o != obj:
            bpy.data.objects.remove(o, do_unlink=True)

    # Apply transforms and center pivot at bounding-box center
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    me = obj.data
    coords = [v.co.copy() for v in me.vertices]
    mn = Vector((min(c.x for c in coords), min(c.y for c in coords), min(c.z for c in coords)))
    mx = Vector((max(c.x for c in coords), max(c.y for c in coords), max(c.z for c in coords)))
    center = (mn + mx) * 0.5
    size = mx - mn
    # Normalize so largest dimension = 1.0 (centered at 0,0,0), snout along -Y, horns along +Z
    inv = 1.0 / max(size.x, size.y, size.z, 1e-4)
    for v in me.vertices:
        v.co = (v.co - center) * inv
    me.update()

    # Clean normals & smooth shading
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    for p in me.polygons:
        p.use_smooth = True

    # Strip original Tripo materials completely
    me.materials.clear()
    for img in list(bpy.data.images):
        bpy.data.images.remove(img, do_unlink=True)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat, do_unlink=True)

    # Ensure clean UV map (keep existing if present, otherwise smart project)
    if not me.uv_layers:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02)
        bpy.ops.object.mode_set(mode="OBJECT")

    return obj


def srgb(r, g, b):
    """Convert 0-255 sRGB to Blender linear RGB tuple."""
    def c(v):
        x = v / 255.0
        return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4
    return (c(r), c(g), c(b), 1.0)


def build_element_shader(elem_name: str, cfg: dict):
    """Builds a rich procedural anime shader using AO, Pointiness, Noise/Voronoi, and spatial masks (mouth, eyes, horns)."""
    mat = bpy.data.materials.new(f"Mat_{elem_name}")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])

    # Texture coordinates (Object space: centered -0.5..+0.5; snout = -Y, horns = +Z, left/right = +-X)
    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(texcoord.outputs["Object"], sep.inputs["Vector"])

    # Geometry Pointiness (highlights ONLY the sharpest ridges, mane tips, brow edges, fangs!)
    geom = nt.nodes.new("ShaderNodeNewGeometry")
    point_ramp = nt.nodes.new("ShaderNodeValToRGB")
    point_ramp.color_ramp.elements[0].position = 0.535
    point_ramp.color_ramp.elements[0].color = (0, 0, 0, 1)
    point_ramp.color_ramp.elements[1].position = 0.625
    point_ramp.color_ramp.elements[1].color = (1, 1, 1, 1)
    nt.links.new(geom.outputs["Pointiness"], point_ramp.inputs["Fac"])

    # Ambient Occlusion (deepens mouth interior, brow shadow, scale crevices!)
    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.samples = 16
    ao.inputs["Distance"].default_value = 0.32
    ao_ramp = nt.nodes.new("ShaderNodeValToRGB")
    ao_ramp.color_ramp.elements[0].position = 0.35
    ao_ramp.color_ramp.elements[0].color = (0, 0, 0, 1)
    ao_ramp.color_ramp.elements[1].position = 0.96
    ao_ramp.color_ramp.elements[1].color = (1, 1, 1, 1)
    nt.links.new(ao.outputs["AO"], ao_ramp.inputs["Fac"])

    # Procedural elemental pattern (Noise + Voronoi cracks/scales)
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = cfg["noise_scale"]
    noise.inputs["Detail"].default_value = 6.0
    noise.inputs["Roughness"].default_value = 0.65
    nt.links.new(texcoord.outputs["Object"], noise.inputs["Vector"])

    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.feature = "DISTANCE_TO_EDGE"
    vor.inputs["Scale"].default_value = cfg["vor_scale"]
    nt.links.new(texcoord.outputs["Object"], vor.inputs["Vector"])

    crack_ramp = nt.nodes.new("ShaderNodeValToRGB")
    crack_ramp.color_ramp.elements[0].position = 0.0
    crack_ramp.color_ramp.elements[0].color = (1, 1, 1, 1)
    crack_ramp.color_ramp.elements[1].position = cfg["crack_width"]
    crack_ramp.color_ramp.elements[1].color = (0, 0, 0, 1)
    nt.links.new(vor.outputs["Distance"], crack_ramp.inputs["Fac"])

    # 1. Base gradient from deep crevice -> rich midtone -> vibrant highlight (AO * 0.65 + Noise * 0.35)
    mix_base_fac = nt.nodes.new("ShaderNodeMix")
    mix_base_fac.data_type = "FLOAT"
    mix_base_fac.inputs["Factor"].default_value = 0.42
    nt.links.new(ao_ramp.outputs["Color"], mix_base_fac.inputs["A"])
    nt.links.new(noise.outputs["Fac"], mix_base_fac.inputs["B"])

    base_ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = base_ramp.color_ramp
    cr.elements[0].position = 0.16
    cr.elements[0].color = cfg["col_dark"]
    e_mid = cr.elements.new(0.62)
    e_mid.color = cfg["col_mid"]
    cr.elements[1].position = 0.94
    cr.elements[1].color = cfg["col_light"]
    nt.links.new(mix_base_fac.outputs["Result"], base_ramp.inputs["Fac"])

    # 2. Horn tips gradient (Z > 0.22 only!)
    horn_ramp = nt.nodes.new("ShaderNodeMapRange")
    horn_ramp.inputs["From Min"].default_value = 0.22
    horn_ramp.inputs["From Max"].default_value = 0.46
    horn_ramp.inputs["To Min"].default_value = 0.0
    horn_ramp.inputs["To Max"].default_value = 0.88
    horn_ramp.clamp = True
    nt.links.new(sep.outputs["Z"], horn_ramp.inputs["Value"])

    mix_horn = nt.nodes.new("ShaderNodeMix")
    mix_horn.data_type = "RGBA"
    nt.links.new(horn_ramp.outputs["Result"], mix_horn.inputs["Factor"])
    nt.links.new(base_ramp.outputs["Color"], mix_horn.inputs["A"])
    mix_horn.inputs["B"].default_value = cfg["col_horn"]

    # 3. Sharp edge / ridge accent (Pointiness)
    ridge_scale = nt.nodes.new("ShaderNodeMath")
    ridge_scale.operation = "MULTIPLY"
    ridge_scale.inputs[1].default_value = cfg["ridge_strength"]
    nt.links.new(point_ramp.outputs["Color"], ridge_scale.inputs[0])

    mix_ridge = nt.nodes.new("ShaderNodeMix")
    mix_ridge.data_type = "RGBA"
    nt.links.new(ridge_scale.outputs["Value"], mix_ridge.inputs["Factor"])
    nt.links.new(mix_horn.outputs["Result"], mix_ridge.inputs["A"])
    mix_ridge.inputs["B"].default_value = cfg["col_ridge"]

    # 4. Elemental veins / cracks / flame streaks (Voronoi edge)
    vein_scale = nt.nodes.new("ShaderNodeMath")
    vein_scale.operation = "MULTIPLY"
    vein_scale.inputs[1].default_value = cfg["vein_strength"]
    nt.links.new(crack_ramp.outputs["Color"], vein_scale.inputs[0])

    mix_vein = nt.nodes.new("ShaderNodeMix")
    mix_vein.data_type = "RGBA"
    nt.links.new(vein_scale.outputs["Value"], mix_vein.inputs["Factor"])
    nt.links.new(mix_ridge.outputs["Result"], mix_vein.inputs["A"])
    mix_vein.inputs["B"].default_value = cfg["col_vein"]

    # 5. Inner roaring mouth / throat glow: low Z (-0.36..-0.06), front-mid Y (-0.30..+0.02), near center |X| < 0.14, low AO!
    abs_x = nt.nodes.new("ShaderNodeMath")
    abs_x.operation = "ABSOLUTE"
    nt.links.new(sep.outputs["X"], abs_x.inputs[0])

    mouth_x = nt.nodes.new("ShaderNodeMapRange")
    mouth_x.inputs["From Min"].default_value = 0.10
    mouth_x.inputs["From Max"].default_value = 0.18
    mouth_x.inputs["To Min"].default_value = 1.0
    mouth_x.inputs["To Max"].default_value = 0.0
    mouth_x.clamp = True
    nt.links.new(abs_x.outputs["Value"], mouth_x.inputs["Value"])

    mouth_z = nt.nodes.new("ShaderNodeMapRange")
    mouth_z.inputs["From Min"].default_value = -0.02
    mouth_z.inputs["From Max"].default_value = -0.18
    mouth_z.inputs["To Min"].default_value = 0.0
    mouth_z.inputs["To Max"].default_value = 1.0
    mouth_z.clamp = True
    nt.links.new(sep.outputs["Z"], mouth_z.inputs["Value"])

    mouth_y = nt.nodes.new("ShaderNodeMapRange")
    mouth_y.inputs["From Min"].default_value = 0.04
    mouth_y.inputs["From Max"].default_value = -0.14
    mouth_y.inputs["To Min"].default_value = 0.0
    mouth_y.inputs["To Max"].default_value = 1.0
    mouth_y.clamp = True
    nt.links.new(sep.outputs["Y"], mouth_y.inputs["Value"])

    inv_ao = nt.nodes.new("ShaderNodeMath")
    inv_ao.operation = "SUBTRACT"
    inv_ao.inputs[0].default_value = 1.0
    nt.links.new(ao_ramp.outputs["Color"], inv_ao.inputs[1])

    m1 = nt.nodes.new("ShaderNodeMath"); m1.operation = "MULTIPLY"
    nt.links.new(mouth_x.outputs["Result"], m1.inputs[0])
    nt.links.new(mouth_z.outputs["Result"], m1.inputs[1])
    m2 = nt.nodes.new("ShaderNodeMath"); m2.operation = "MULTIPLY"
    nt.links.new(m1.outputs["Value"], m2.inputs[0])
    nt.links.new(mouth_y.outputs["Result"], m2.inputs[1])
    m3 = nt.nodes.new("ShaderNodeMath"); m3.operation = "MULTIPLY"
    nt.links.new(m2.outputs["Value"], m3.inputs[0])
    nt.links.new(inv_ao.outputs["Value"], m3.inputs[1])

    mouth_ramp = nt.nodes.new("ShaderNodeMapRange")
    mouth_ramp.inputs["From Min"].default_value = 0.18
    mouth_ramp.inputs["From Max"].default_value = 0.65
    mouth_ramp.inputs["To Min"].default_value = 0.0
    mouth_ramp.inputs["To Max"].default_value = 0.92
    mouth_ramp.clamp = True
    nt.links.new(m3.outputs["Value"], mouth_ramp.inputs["Value"])

    mix_mouth = nt.nodes.new("ShaderNodeMix")
    mix_mouth.data_type = "RGBA"
    nt.links.new(mouth_ramp.outputs["Result"], mix_mouth.inputs["Factor"])
    nt.links.new(mix_vein.outputs["Result"], mix_mouth.inputs["A"])
    mix_mouth.inputs["B"].default_value = cfg["col_mouth"]

    # 6. Fierce glowing eyes tucked right under brow ridge (|X|=0.125, Y=-0.19, Z=+0.005)
    sym_vec = nt.nodes.new("ShaderNodeCombineXYZ")
    nt.links.new(abs_x.outputs["Value"], sym_vec.inputs["X"])
    nt.links.new(sep.outputs["Y"], sym_vec.inputs["Y"])
    nt.links.new(sep.outputs["Z"], sym_vec.inputs["Z"])

    eye_dist = nt.nodes.new("ShaderNodeVectorMath")
    eye_dist.operation = "DISTANCE"
    eye_dist.inputs[1].default_value = (0.122, -0.188, 0.006)
    nt.links.new(sym_vec.outputs["Vector"], eye_dist.inputs[0])

    eye_mask = nt.nodes.new("ShaderNodeMapRange")
    eye_mask.inputs["From Min"].default_value = 0.030
    eye_mask.inputs["From Max"].default_value = 0.052
    eye_mask.inputs["To Min"].default_value = 1.0
    eye_mask.inputs["To Max"].default_value = 0.0
    eye_mask.clamp = True
    nt.links.new(eye_dist.outputs["Value"], eye_mask.inputs["Value"])

    mix_eye = nt.nodes.new("ShaderNodeMix")
    mix_eye.data_type = "RGBA"
    nt.links.new(eye_mask.outputs["Result"], mix_eye.inputs["Factor"])
    nt.links.new(mix_mouth.outputs["Result"], mix_eye.inputs["A"])
    mix_eye.inputs["B"].default_value = cfg["col_eye"]

    nt.links.new(mix_eye.outputs["Result"], emit.inputs["Color"])
    return mat


ELEMENTS = {
    "Doton": {
        "col_dark": srgb(32, 20, 13),       # Deep volcanic basalt crevices
        "col_mid": srgb(98, 66, 40),        # Rich rugged earth/granite stone
        "col_light": srgb(148, 106, 66),    # Warm carved sandstone plates
        "col_horn": srgb(184, 146, 94),     # Weathered granite/bone horns
        "col_ridge": srgb(218, 178, 118),   # Crisp beveled stone edges
        "col_vein": srgb(255, 168, 24),     # Glowing molten-amber chakra cracks
        "col_mouth": srgb(255, 186, 36),    # Fiery amber earth-chakra maw
        "col_eye": srgb(255, 224, 64),      # Blazing golden eyes
        "noise_scale": 8.0,
        "vor_scale": 8.5,
        "crack_width": 0.068,
        "ridge_strength": 0.42,
        "vein_strength": 0.85,
    },
    "Katon": {
        "col_dark": srgb(76, 6, 4),         # Deep volcanic crimson shadow
        "col_mid": srgb(214, 34, 6),        # Intense blazing anime crimson-orange
        "col_light": srgb(255, 108, 8),     # Molten fire orange
        "col_horn": srgb(255, 198, 36),     # Glowing golden-flame horns
        "col_ridge": srgb(255, 224, 86),    # Blazing yellow-gold crests & teeth
        "col_vein": srgb(255, 212, 62),     # Incandescent lava-fire veins
        "col_mouth": srgb(255, 244, 155),   # White-hot furnace roar inside jaw
        "col_eye": srgb(255, 252, 168),     # Blinding solar-yellow eyes
        "noise_scale": 5.5,
        "vor_scale": 6.5,
        "crack_width": 0.060,
        "ridge_strength": 0.55,
        "vein_strength": 0.48,
    },
    "Suiton": {
        "col_dark": srgb(5, 28, 104),       # Deep abyssal sapphire shadows
        "col_mid": srgb(12, 108, 232),      # Saturated anime ocean blue
        "col_light": srgb(38, 194, 255),    # Bright electric turquoise water
        "col_horn": srgb(156, 238, 255),    # Frothy cyan-white horn crests
        "col_ridge": srgb(224, 250, 255),   # Crisp sea-foam white edges & fangs
        "col_vein": srgb(165, 242, 255),    # Shimmering aqua caustics
        "col_mouth": srgb(205, 250, 255),   # Surging white-cyan torrent maw
        "col_eye": srgb(215, 255, 255),     # Glowing ice-cyan eyes
        "noise_scale": 6.5,
        "vor_scale": 7.5,
        "crack_width": 0.062,
        "ridge_strength": 0.58,
        "vein_strength": 0.52,
    },
}


def bake_and_export(obj, elem_name: str, cfg: dict):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False

    mat = build_element_shader(elem_name, cfg)
    obj.data.materials.clear()
    obj.data.materials.append(mat)

    # Create target bake image
    tex_path = os.path.join(OUT_VFX_DIR, f"DragonHead_{elem_name}_v1.png")
    img = bpy.data.images.new(f"DragonHead_{elem_name}_v1", width=512, height=512, alpha=False)
    img.colorspace_settings.name = "sRGB"

    # Add unconnected Image Texture node as active bake target
    nt = mat.node_tree
    img_node = nt.nodes.new("ShaderNodeTexImage")
    img_node.image = img
    nt.nodes.active = img_node

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    bpy.ops.object.bake(type="EMIT", margin=8, use_clear=True)
    img.filepath_raw = tex_path
    img.file_format = "PNG"
    img.save()
    print(f"Baked texture: {tex_path}")

    # Replace shader with clean Principled BSDF using ONLY the baked PNG so Roblox imports native TextureID cleanly!
    clean_mat = bpy.data.materials.new(f"DragonHead_{elem_name}_Mat")
    clean_mat.use_nodes = True
    cnt = clean_mat.node_tree
    cnt.nodes.clear()
    c_out = cnt.nodes.new("ShaderNodeOutputMaterial")
    c_bsdf = cnt.nodes.new("ShaderNodeBsdfPrincipled")
    c_bsdf.inputs["Roughness"].default_value = 0.45 if elem_name == "Doton" else 0.28
    c_tex = cnt.nodes.new("ShaderNodeTexImage")
    baked_img = bpy.data.images.load(tex_path, check_existing=True)
    baked_img.pack()
    c_tex.image = baked_img
    cnt.links.new(c_tex.outputs["Color"], c_bsdf.inputs["Base Color"])
    cnt.links.new(c_bsdf.outputs["BSDF"], c_out.inputs["Surface"])

    obj.data.materials.clear()
    obj.data.materials.append(clean_mat)

    # Export at ~4.2 studs (0.042 in Blender -> 4.2 studs in Roblox FBX importer)
    obj.name = f"DragonHead_{elem_name}"
    obj.scale = (0.042, 0.042, 0.042)
    bpy.ops.object.transform_apply(scale=True)

    fbx_path = os.path.join(OUT_VFX_DIR, f"DragonHead_{elem_name}_v1.fbx")
    bpy.ops.export_scene.fbx(
        filepath=fbx_path,
        use_selection=True,
        axis_forward="-Z",
        axis_up="Y",
        path_mode="COPY",
        embed_textures=True,
        bake_anim=False,
    )
    print(f"Exported FBX: {fbx_path} ({os.path.getsize(fbx_path)} bytes)")

    # Restore unit scale for next bake/preview
    obj.scale = (1.0 / 0.042, 1.0 / 0.042, 1.0 / 0.042)
    bpy.ops.object.transform_apply(scale=True)
    return clean_mat


def render_preview(mats):
    """Render all 3 painted dragon heads side-by-side in 3/4 view for visual inspection."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 1200
    scene.render.resolution_y = 520
    scene.world = bpy.data.worlds.new("W")
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.04, 0.06, 0.11, 1.0)
        bg.inputs[1].default_value = 1.0

    for idx, elem in enumerate(["Doton", "Katon", "Suiton"]):
        fbx_path = os.path.join(OUT_VFX_DIR, f"DragonHead_{elem}_v1.fbx")
        before = set(scene.objects)
        bpy.ops.import_scene.fbx(filepath=fbx_path)
        new_objs = [o for o in scene.objects if o not in before and o.type == "MESH"]
        for o in new_objs:
            o.scale = (24.0, 24.0, 24.0)
            o.location = ((idx - 1) * 1.15, 0.0, 0.0)
            o.rotation_euler = (0.0, 0.0, math.radians(-26))

    for name, loc, rot, energy in [
        ("Key", (0, -5, 5), (math.radians(48), 0, math.radians(20)), 4.2),
        ("Fill", (5, 4, 2), (math.radians(60), 0, math.radians(-140)), 2.2),
    ]:
        ld = bpy.data.lights.new(name, type="SUN")
        ld.energy = energy
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        lo.rotation_euler = rot
        scene.collection.objects.link(lo)

    cam_d = bpy.data.cameras.new("Cam")
    cam_d.lens = 45
    cam = bpy.data.objects.new("Cam", cam_d)
    cam.location = Vector((0.0, -4.45, 0.55))
    cam.rotation_euler = (Vector((0, 0, 0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(cam)
    scene.camera = cam

    out_png = os.path.join(PREVIEW_DIR, "dragons_painted_preview.png")
    scene.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
    print("Preview saved:", out_png)


def main():
    obj = load_clean_mesh()
    mats = {}
    for elem, cfg in ELEMENTS.items():
        mats[elem] = bake_and_export(obj, elem, cfg)
    render_preview(mats)


if __name__ == "__main__":
    main()
