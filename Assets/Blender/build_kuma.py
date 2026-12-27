"""
Bio — Kuma 3D Polar Bear Mascot Builder v2 (Blender 5.3.1)
Uses exact millimeter-accurate SubD + NURBS-tube limbs + Voxel Remesh + Corrective Smooth
sculpting to faithfully match our 4 Studio Polar Bear references with 0 floating parts:
  0: chill   (happy ^ ^ eyes, frosted blue headphones around neck, relaxed 3-toe paws on belly)
  1: working (big glossy eyes, frosted blue headphones on head, CNC aluminum MacBook w/ glow)
  2: busy    (determined brows, frosted blue sports headband, dynamic 3D running action pose)
  3: hot     (worried brows, rosy blush, tiny open pink mouth, melting ice cube + sweat drop)
"""

import bpy
import bmesh
import math
import os
from mathutils import Vector, Euler, Matrix

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = SCRIPT_DIR
PREVIEW_DIR = os.path.join(SCRIPT_DIR, "previews")
os.makedirs(OUT_DIR, exist_ok=True)
os.makedirs(PREVIEW_DIR, exist_ok=True)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def setup_cycles_metal(samples=44, res_x=480, res_y=480):
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type = 'METAL'
    prefs.get_devices()
    for d in prefs.devices:
        d.use = (d.type == 'METAL')
    scene.cycles.device = 'GPU'
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 8
    scene.cycles.diffuse_bounces = 4
    scene.cycles.glossy_bounces = 4
    scene.cycles.transmission_bounces = 8
    scene.cycles.transparent_max_bounces = 8
    scene.render.resolution_x = res_x
    scene.render.resolution_y = res_y
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = 'PNG'
    scene.render.image_settings.color_mode = 'RGBA'
    scene.view_settings.view_transform = 'AgX'
    try:
        scene.view_settings.look = 'AgX - Punchy'
    except Exception:
        scene.view_settings.look = 'None'
    scene.view_settings.exposure = 0.32


def set_smooth(obj):
    if obj.type != 'MESH':
        return
    mesh = obj.data
    n = len(mesh.polygons)
    if n > 0:
        mesh.polygons.foreach_set('use_smooth', [True] * n)
    mesh.update()


def make_collection(name):
    col = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(col)
    return col


# ---------------------------------------------------------------------------
# Materials (Bright Snowy Soft-Touch Vinyl + Frosted Cobalt-Ice Translucent Acrylic)
# ---------------------------------------------------------------------------
def build_materials():
    mats = {}

    # 1. Pure Snow-White Soft-Touch Vinyl Polar Bear Fur (matte porcelain + gentle SSS)
    m = bpy.data.materials.new("Mat_Kuma_Fur")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.985, 0.990, 1.000, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.58
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.30
    if "Subsurface Weight" in bsdf.inputs:
        bsdf.inputs["Subsurface Weight"].default_value = 0.25
    if "Subsurface Scale" in bsdf.inputs:
        bsdf.inputs["Subsurface Scale"].default_value = 0.045
    if "Subsurface Radius" in bsdf.inputs:
        bsdf.inputs["Subsurface Radius"].default_value = (0.85, 0.92, 1.0)
    if "Sheen Weight" in bsdf.inputs:
        bsdf.inputs["Sheen Weight"].default_value = 0.30
    if "Sheen Roughness" in bsdf.inputs:
        bsdf.inputs["Sheen Roughness"].default_value = 0.65
    mats["fur"] = m

    # 1b. Kuma Fur with Airbrushed Rosy Cheek Blush (Hot mood, relative to Head pivot Z=0.86)
    mh = m.copy()
    mh.name = "Mat_Kuma_Fur_Hot"
    nt_h = mh.node_tree
    bsdf_h = nt_h.nodes.get("Principled BSDF")
    tex_coord = nt_h.nodes.new("ShaderNodeTexCoord")
    sep = nt_h.nodes.new("ShaderNodeSeparateXYZ")
    nt_h.links.new(tex_coord.outputs["Object"], sep.inputs["Vector"])
    abs_x = nt_h.nodes.new("ShaderNodeMath")
    abs_x.operation = 'ABSOLUTE'
    nt_h.links.new(sep.outputs["X"], abs_x.inputs[0])
    comb = nt_h.nodes.new("ShaderNodeCombineXYZ")
    nt_h.links.new(abs_x.outputs["Value"], comb.inputs["X"])
    nt_h.links.new(sep.outputs["Y"], comb.inputs["Y"])
    nt_h.links.new(sep.outputs["Z"], comb.inputs["Z"])

    vdist = nt_h.nodes.new("ShaderNodeVectorMath")
    vdist.operation = 'DISTANCE'
    # Cheek blush centers in Head local space (head pivot at Z=0.86 -> world Z=1.17 -> local Z=0.31)
    vdist.inputs[1].default_value = (0.285, -0.355, 0.315)
    nt_h.links.new(comb.outputs["Vector"], vdist.inputs[0])

    ramp = nt_h.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.interpolation = 'EASE'
    ramp.color_ramp.elements[0].position = 0.02
    ramp.color_ramp.elements[0].color = (1.0, 0.38, 0.38, 1.0)
    ramp.color_ramp.elements[1].position = 0.165
    ramp.color_ramp.elements[1].color = (0.985, 0.990, 1.000, 1.0)
    nt_h.links.new(vdist.outputs["Value"], ramp.inputs["Fac"])
    nt_h.links.new(ramp.outputs["Color"], bsdf_h.inputs["Base Color"])
    mats["fur_hot"] = mh

    # 2. Glossy Obsidian Glass-Bead Eyes & Nose
    m = bpy.data.materials.new("Mat_Kuma_Obsidian")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.012, 0.014, 0.020, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.04
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 1.0
        bsdf.inputs["Coat Roughness"].default_value = 0.02
    mats["obsidian"] = m

    # 3. Matte Dark Brows / Mouth Cavity
    m = bpy.data.materials.new("Mat_Kuma_Brow")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.030, 0.035, 0.045, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.20
    mats["brow"] = m

    # 4. Warm Coral-Pink Tongue / Mouth (Hot mood)
    m = bpy.data.materials.new("Mat_Kuma_Mouth")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.88, 0.34, 0.36, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.34
    mats["mouth"] = m

    # 5. Frosted Translucent Cobalt-Blue Jelly Acrylic (Signature Headphones & Headband!)
    m = bpy.data.materials.new("Mat_Frosted_Blue")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.18, 0.43, 0.98, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.16
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.56
    bsdf.inputs["IOR"].default_value = 1.46
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.92
        bsdf.inputs["Coat Roughness"].default_value = 0.05
    if "Subsurface Weight" in bsdf.inputs:
        bsdf.inputs["Subsurface Weight"].default_value = 0.25
    mats["frosted_blue"] = m

    # 6. Soft Satin Cushion Blue
    m = bpy.data.materials.new("Mat_Cushion_Blue")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.26, 0.52, 1.00, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.26
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.36
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.55
    mats["cushion_blue"] = m

    # 7. CNC Anodized Silver Aluminum (MacBook)
    m = bpy.data.materials.new("Mat_Aluminum")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.83, 0.85, 0.89, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.86
    bsdf.inputs["Roughness"].default_value = 0.22
    mats["aluminum"] = m

    # 8. Matte Dark Keyboard / Bezel
    m = bpy.data.materials.new("Mat_Dark_Keys")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.07, 0.08, 0.10, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.42
    mats["dark_keys"] = m

    # 9. Soft Glowing Cyan-Blue Laptop Screen
    m = bpy.data.materials.new("Mat_Screen_Glow")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.58, 0.84, 1.0, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.08
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (0.60, 0.86, 1.0, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 3.2
    mats["screen_glow"] = m

    # 10. Crystal Glacier Ice Cube & Sweat Drop
    m = bpy.data.materials.new("Mat_Ice")
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.58, 0.84, 1.0, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.10
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = 0.86
    bsdf.inputs["IOR"].default_value = 1.31
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 1.0
        bsdf.inputs["Coat Roughness"].default_value = 0.03
    mats["ice"] = m

    return mats


# ---------------------------------------------------------------------------
# Exact Predictable Mesh Primitives + Organic Voxel-Remesh Sculpt Combiner
# ---------------------------------------------------------------------------
def make_ellipsoid_obj(name, location, radii, rotation=(0, 0, 0), segs=28, rings=18, col=None, mat=None):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    bmesh.ops.scale(bm, vec=radii, verts=bm.verts)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    obj.rotation_euler = rotation
    if col:
        col.objects.link(obj)
    set_smooth(obj)
    if mat:
        obj.data.materials.append(mat)
    return obj


def make_curve_tube_obj(name, points, bevel_depth=0.05, bevel_res=6, res_u=14, col=None, mat=None):
    """points: [(x, y, z, radius_mult), ...] -> smooth rounded capped tube mesh."""
    curve = bpy.data.curves.new(name + "_Curve", type='CURVE')
    curve.dimensions = '3D'
    curve.resolution_u = res_u
    curve.bevel_depth = bevel_depth
    curve.bevel_resolution = bevel_res
    curve.use_fill_caps = True
    spline = curve.splines.new('NURBS') if len(points) >= 3 else curve.splines.new('POLY')
    spline.points.add(len(points) - 1)
    for i, pt in enumerate(points):
        x, y, z = pt[:3]
        r = pt[3] if len(pt) > 3 else 1.0
        spline.points[i].co = (x, y, z, 1.0)
        spline.points[i].radius = r
    if spline.type == 'NURBS':
        spline.use_endpoint_u = True
        spline.order_u = min(4, len(points))

    obj = bpy.data.objects.new(name, curve)
    if col:
        col.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target='MESH')
    set_smooth(obj)
    obj.select_set(False)
    if mat:
        obj.data.materials.append(mat)
    return obj


def add_rounded_box(name, location, size, bevel_width=0.02, bevel_segs=4, rotation=(0, 0, 0), col=None, mat=None):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    obj.rotation_euler = rotation
    if col:
        col.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bev = obj.modifiers.new("Bevel", 'BEVEL')
    bev.width = bevel_width
    bev.segments = bevel_segs
    bev.limit_method = 'NONE'
    bpy.ops.object.convert(target='MESH')
    set_smooth(obj)
    obj.select_set(False)
    if mat:
        obj.data.materials.append(mat)
    return obj


def fuse_organic_sculpture(name, add_objs, sub_objs, col, mat,
                           voxel_size=0.011, pre_smooth=10, post_smooth=14,
                           target_tris=4200, origin=(0.0, 0.0, 0.0)):
    """
    Fuses overlapping solid mesh parts into a single seamless Pixar-smooth organic sculpture:
      1. Join all positive parts -> Voxel Remesh (melts overlaps seamlessly) -> Smooth
      2. If subtract cutters exist (e.g. concave ear bowls, toe grooves): Boolean Difference -> Voxel Remesh -> Smooth
      3. Decimate cleanly to target_tris while preserving silky smooth normals
      4. Shift origin to desired articulation pivot
    """
    bpy.ops.object.select_all(action='DESELECT')
    for o in add_objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = add_objs[0]
    if len(add_objs) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    # Bake world transform into mesh vertices so origin is strictly (0, 0, 0) in World Space!
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # First Voxel Remesh + Smooth melds all positive volumes into buttery organic vinyl
    rem = obj.modifiers.new("Remesh1", 'REMESH')
    rem.mode = 'VOXEL'
    rem.voxel_size = voxel_size
    rem.use_smooth_shade = True

    sm = obj.modifiers.new("Smooth1", 'SMOOTH')
    sm.factor = 0.5
    sm.iterations = pre_smooth
    bpy.ops.object.convert(target='MESH')

    # Subtract negative sculpt cutters cleanly (ear bowls, soft toe creases, flat floor contact!)
    if sub_objs:
        bpy.ops.object.select_all(action='DESELECT')
        for so in sub_objs:
            so.select_set(True)
        bpy.context.view_layer.objects.active = sub_objs[0]
        if len(sub_objs) > 1:
            bpy.ops.object.join()
        cutter = bpy.context.view_layer.objects.active
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

        bpy.ops.object.select_all(action='DESELECT')
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj

        boo = obj.modifiers.new("Carve", 'BOOLEAN')
        boo.operation = 'DIFFERENCE'
        boo.solver = 'EXACT' if hasattr(boo, 'solver') else 'FLOAT'
        try:
            boo.solver = 'FAST'
        except Exception:
            pass
        boo.object = cutter
        bpy.ops.object.convert(target='MESH')
        bpy.data.objects.remove(cutter, do_unlink=True)

        # Second Voxel Remesh + Smooth rounds all carved bevel edges softly!
        rem2 = obj.modifiers.new("Remesh2", 'REMESH')
        rem2.mode = 'VOXEL'
        rem2.voxel_size = voxel_size
        rem2.use_smooth_shade = True

        sm2 = obj.modifiers.new("Smooth2", 'SMOOTH')
        sm2.factor = 0.5
        sm2.iterations = post_smooth
        bpy.ops.object.convert(target='MESH')
    else:
        # Extra gentle smoothing pass for silky vinyl look
        sm2 = obj.modifiers.new("Smooth2", 'SMOOTH')
        sm2.factor = 0.5
        sm2.iterations = max(4, post_smooth // 2)
        bpy.ops.object.convert(target='MESH')

    # Clean decimation to exact target triangle budget for fast WebGL + native Metal!
    cur_tris = sum(max(1, len(p.vertices) - 2) for p in obj.data.polygons)
    if cur_tris > target_tris:
        dec = obj.modifiers.new("Decimate", 'DECIMATE')
        dec.ratio = max(0.05, float(target_tris) / float(cur_tris))
        bpy.ops.object.convert(target='MESH')

    # Shift vertices so object origin sits right at articulation pivot
    if origin != (0.0, 0.0, 0.0):
        ox, oy, oz = origin
        for v in obj.data.vertices:
            v.co.x -= ox
            v.co.y -= oy
            v.co.z -= oz
        obj.data.update()
        obj.location = (ox, oy, oz)

    set_smooth(obj)
    obj.select_set(False)
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    return obj


# ---------------------------------------------------------------------------
# 1. Sculpt Kuma Head — Faithful to Studio Polar Bear Proportions!
# ---------------------------------------------------------------------------
def build_head(col, mats):
    HEAD_PIVOT = (0.0, 0.0, 0.86)
    pos_parts = []
    sub_parts = []

    # Big full rounded egg-balloon head (matches bear_working.png / bear_chill.png!)
    pos_parts.append(make_ellipsoid_obj("h_cranium", (0.0, 0.02, 1.255), (0.455, 0.415, 0.415), col=col))
    # Subtle soft baby-fat cheek fullness (only gently wider at lower cheek line, NOT pointy!)
    pos_parts.append(make_ellipsoid_obj("h_cheek_l", (-0.135, -0.02, 1.155), (0.355, 0.365, 0.315), col=col))
    pos_parts.append(make_ellipsoid_obj("h_cheek_r", ( 0.135, -0.02, 1.155), (0.355, 0.365, 0.315), col=col))
    # Smooth rounded lower jaw & collar cup overlapping deeply into torso shoulders (0 gap on 3D turn!)
    pos_parts.append(make_ellipsoid_obj("h_jaw",     (0.0, 0.0, 1.03), (0.39, 0.365, 0.255), col=col))
    pos_parts.append(make_ellipsoid_obj("h_collar",  (0.0, 0.01, 0.87), (0.31, 0.295, 0.16), col=col))

    # Plump forward-projecting round polar bear muzzle / snout!
    pos_parts.append(make_ellipsoid_obj("h_muzzle",  (0.0, -0.355, 1.155), (0.175, 0.165, 0.145), col=col))

    # Cute round polar bear ears perched snugly RIGHT ON upper crown corners (deeply overlapped!)
    for sx, tag in [(-1, "l"), (1, "r")]:
        pos_parts.append(make_ellipsoid_obj(
            f"h_ear_{tag}",
            (sx * 0.315, 0.02, 1.565),
            (0.138, 0.095, 0.140),
            rotation=(0.0, sx * math.radians(20), sx * math.radians(-10)),
            col=col
        ))
        # Concave plush inner ear scoop carved softly into front face of ear!
        sub_parts.append(make_ellipsoid_obj(
            f"h_ear_cup_{tag}",
            (sx * 0.320, -0.058, 1.562),
            (0.076, 0.068, 0.078),
            rotation=(0.0, sx * math.radians(20), sx * math.radians(-10)),
            col=col
        ))

    head = fuse_organic_sculpture(
        "Kuma_Head", pos_parts, sub_parts, col, mats["fur"],
        voxel_size=0.011, pre_smooth=10, post_smooth=14,
        target_tris=4600, origin=HEAD_PIVOT
    )

    # Glossy oval obsidian nose perched cleanly on upper-front slope of muzzle!
    nose = make_ellipsoid_obj(
        "Kuma_Nose",
        (0.0, -0.492, 1.218 - HEAD_PIVOT[2]),
        (0.066, 0.044, 0.041),
        rotation=(math.radians(16), 0.0, 0.0),
        segs=24, rings=14, col=col, mat=mats["obsidian"]
    )
    nose.parent = head

    return head, HEAD_PIVOT


# ---------------------------------------------------------------------------
# 2. Mood-Specific Facial Expressions (Parented to Head!)
# ---------------------------------------------------------------------------
def build_expressions(head, head_pivot, cols, mats):
    pz = head_pivot[2]

    # --- WORKING: Big adorable glossy glass-bead eyes tucked snugly beside muzzle! ---
    for sx, tag in [(-1, "L"), (1, "R")]:
        eye = make_ellipsoid_obj(
            f"Eye_Working_{tag}",
            (sx * 0.175, -0.376, 1.262 - pz),
            (0.062, 0.048, 0.066),
            rotation=(0.0, 0.0, sx * math.radians(-18)),
            segs=24, rings=16, col=cols["working"], mat=mats["obsidian"]
        )
        eye.parent = head

    # --- CHILL: Happy curved smiling ^ ^ crescent eyes (bear_chill.png!) ---
    for sx, tag in [(-1, "L"), (1, "R")]:
        pts = [
            (sx * 0.118, -0.398, 1.248 - pz, 0.72),
            (sx * 0.155, -0.394, 1.284 - pz, 1.05),
            (sx * 0.198, -0.374, 1.278 - pz, 1.00),
            (sx * 0.232, -0.348, 1.246 - pz, 0.72),
        ]
        arc = make_curve_tube_obj(f"Eye_Chill_{tag}", pts, bevel_depth=0.017, bevel_res=5, res_u=12,
                                  col=cols["chill"], mat=mats["obsidian"])
        arc.parent = head

    # --- BUSY: Determined glossy eyes + adorable angled furrow brows (bear_busy.png!) ---
    for sx, tag in [(-1, "L"), (1, "R")]:
        eye = make_ellipsoid_obj(
            f"Eye_Busy_{tag}",
            (sx * 0.175, -0.376, 1.258 - pz),
            (0.060, 0.048, 0.064),
            rotation=(0.0, 0.0, sx * math.radians(-18)),
            segs=24, rings=16, col=cols["busy"], mat=mats["obsidian"]
        )
        eye.parent = head
        # Soft dark expressive slanted eyebrow cleanly tucked above inner eye corner
        brow_pts = [
            (sx * 0.122, -0.398, 1.300 - pz, 0.68),
            (sx * 0.172, -0.386, 1.315 - pz, 0.95),
            (sx * 0.220, -0.362, 1.326 - pz, 0.65),
        ]
        brow = make_curve_tube_obj(f"Brow_Busy_{tag}", brow_pts, bevel_depth=0.011, bevel_res=4, res_u=8,
                                   col=cols["busy"], mat=mats["brow"])
        brow.parent = head

    # --- HOT: Squinted tired eyes + worried /\ brows + cute tiny open pink mouth (bear_hot.png!) ---
    for sx, tag in [(-1, "L"), (1, "R")]:
        eye = make_ellipsoid_obj(
            f"Eye_Hot_{tag}",
            (sx * 0.176, -0.380, 1.252 - pz),
            (0.056, 0.044, 0.039),
            rotation=(math.radians(8), sx * math.radians(-10), sx * math.radians(-18)),
            segs=20, rings=14, col=cols["hot"], mat=mats["obsidian"]
        )
        eye.parent = head
        wb_pts = [
            (sx * 0.125, -0.396, 1.345 - pz, 0.70),
            (sx * 0.178, -0.384, 1.330 - pz, 0.95),
            (sx * 0.232, -0.358, 1.310 - pz, 0.70),
        ]
        wb = make_curve_tube_obj(f"Brow_Hot_{tag}", wb_pts, bevel_depth=0.011, bevel_res=4, res_u=10,
                                 col=cols["hot"], mat=mats["brow"])
        wb.parent = head

    # Cute open mouth & pink tongue right under snout!
    mouth_dark = make_ellipsoid_obj(
        "Mouth_Hot_Cavity",
        (0.0, -0.485, 1.124 - pz),
        (0.052, 0.028, 0.036),
        rotation=(math.radians(-12), 0.0, 0.0),
        segs=18, rings=12, col=cols["hot"], mat=mats["brow"]
    )
    mouth_dark.parent = head
    tongue = make_ellipsoid_obj(
        "Mouth_Hot_Tongue",
        (0.0, -0.493, 1.112 - pz),
        (0.042, 0.022, 0.024),
        rotation=(math.radians(-12), 0.0, 0.0),
        segs=18, rings=12, col=cols["hot"], mat=mats["mouth"]
    )
    tongue.parent = head


# ---------------------------------------------------------------------------
# 3. Seamless Chubby Seated Bodies (Chill / Working / Hot) + Dynamic Running Body
# ---------------------------------------------------------------------------
def make_pear_torso_obj(name, col, lean_x=0.0, lean_deg=0.0, scale_xy=1.0, z_min=0.04, z_max=0.94):
    """Builds ONE continuous seamless pear-shaped polar bear torso lathe mesh (ZERO horizontal pinches!)."""
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm = bmesh.new()
    # Profile (t from 0 bottom to 1 neck): (z, rx, ry, y_offset)
    profile = [
        (z_min + 0.00, 0.18, 0.17,  0.00),
        (z_min + 0.05, 0.36, 0.33,  0.00),
        (z_min + 0.14, 0.445, 0.405, 0.00),
        (z_min + 0.28, 0.455, 0.418, -0.015),
        (z_min + 0.44, 0.435, 0.398, -0.020),
        (z_min + 0.60, 0.395, 0.360, -0.005),
        (z_min + 0.74, 0.355, 0.328,  0.005),
        (z_min + 0.84, 0.315, 0.295,  0.010),
        (z_max,        0.18, 0.17,   0.010),
    ]
    segs = 32
    rings = []
    # Bottom pole
    v_bot = bm.verts.new((0.0, 0.0, z_min - 0.02))
    for (z, rx, ry, yoff) in profile:
        ring = []
        for i in range(segs):
            a = (i / segs) * math.tau
            ring.append(bm.verts.new((math.cos(a) * rx * scale_xy, math.sin(a) * ry * scale_xy + yoff, z)))
        rings.append(ring)
    v_top = bm.verts.new((0.0, 0.01, z_max + 0.03))

    for i in range(segs):
        j = (i + 1) % segs
        bm.faces.new((v_bot, rings[0][j], rings[0][i]))
        for r in range(len(rings) - 1):
            bm.faces.new((rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i]))
        bm.faces.new((rings[-1][i], rings[-1][j], v_top))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    if lean_deg != 0.0:
        obj.rotation_euler = (math.radians(lean_deg), 0.0, 0.0)
        obj.location = (lean_x, 0.0, 0.0)
    col.objects.link(obj)
    set_smooth(obj)
    return obj


def add_3toe_paw_parts(pos_parts, sub_parts, center, aim_dir, up_dir, paw_r=0.11, col=None):
    """Adds a plump rounded paw + 2 crisp shallow toe-crease cutters creating 3 soft sculpted toes!"""
    c = Vector(center)
    f = Vector(aim_dir).normalized()
    u = Vector(up_dir).normalized()
    r = f.cross(u).normalized()
    u = r.cross(f).normalized()

    rot_m = Matrix((r, f, u)).transposed()
    rot_e = rot_m.to_euler()

    pos_parts.append(make_ellipsoid_obj("paw_palm", c, (paw_r * 1.10, paw_r * 1.18, paw_r * 0.86), rot_e, col=col))
    # 2 shallow crisp toe crease blades carved into the front tip of the paw!
    for side in (-0.38, 0.38):
        gpos = c + f * (paw_r * 0.98) + r * (side * paw_r) + u * (paw_r * 0.04)
        sub_parts.append(make_ellipsoid_obj(
            f"toe_groove_{side}", gpos, (paw_r * 0.13, paw_r * 0.45, paw_r * 0.95), rot_e, col=col
        ))


def build_seated_body(name, mode, col, mat):
    pos_parts = []
    sub_parts = []

    # ONE continuous buttery pear-shaped polar bear torso (zero horizontal snowman pinches!)
    pos_parts.append(make_pear_torso_obj("b_torso", col, scale_xy=1.0, z_min=0.04, z_max=0.92))
    # Cute fluffy snowball tail tucked at lower back!
    pos_parts.append(make_ellipsoid_obj("b_tail", (0.0, 0.43, 0.24), (0.115, 0.110, 0.112), col=col))

    # Flat soft floor base cutter at Z < 0.02 so seated bear sits solidly flush
    sub_parts.append(add_rounded_box("b_floor_cut", (0.0, -0.08, -0.18), (1.8, 1.8, 0.40),
                                     bevel_width=0.01, bevel_segs=2, col=col))

    # Chubby seamless seated legs curving smoothly out of hips + upright adorable 3-toe feet!
    for sx in (-1, 1):
        leg_pts = [
            (sx * 0.19, -0.04, 0.22, 1.18),
            (sx * 0.28, -0.20, 0.175, 1.05),
            (sx * 0.36, -0.37, 0.155, 0.94),
        ]
        pos_parts.append(make_curve_tube_obj(f"b_leg_{sx}", leg_pts, bevel_depth=0.142, bevel_res=6, res_u=12, col=col))

        ang = sx * math.radians(-26)
        fc = Vector((sx * 0.385, -0.435, 0.168))
        pos_parts.append(make_ellipsoid_obj(
            f"b_foot_{sx}", fc, (0.138, 0.112, 0.160),
            rotation=(math.radians(-14), 0.0, ang), col=col
        ))
        # 2 crisp cute toe grooves along top rim of upright foot sole (bear_chill.png!)
        for side in (-0.046, 0.046):
            dx = math.cos(ang) * side
            dy = math.sin(ang) * side
            sub_parts.append(make_ellipsoid_obj(
                f"b_ftoe_cut_{sx}_{side}",
                (fc.x + dx, fc.y + dy - 0.035, fc.z + 0.145),
                (0.016, 0.110, 0.068),
                rotation=(math.radians(-14), 0.0, ang), col=col
            ))

    # Seamless continuous curved NURBS-tube Arms resting CLEARLY in front of plush belly!
    if mode == "chill":
        for sx in (-1, 1):
            arm_pts = [
                (sx * 0.23,  0.00, 0.74, 1.12),
                (sx * 0.41, -0.10, 0.62, 1.04),
                (sx * 0.40, -0.31, 0.48, 0.96),
                (sx * 0.25, -0.43, 0.44, 0.88),
            ]
            pos_parts.append(make_curve_tube_obj(f"b_arm_{sx}", arm_pts, bevel_depth=0.116, bevel_res=6, res_u=14, col=col))
            add_3toe_paw_parts(pos_parts, sub_parts, (sx * 0.22, -0.44, 0.44), (-sx * 0.88, -0.45, -0.12), (0, 0, 1), 0.098, col)

    elif mode == "working":
        for sx in (-1, 1):
            arm_pts = [
                (sx * 0.23,  0.00, 0.74, 1.12),
                (sx * 0.41, -0.12, 0.63, 1.04),
                (sx * 0.37, -0.33, 0.52, 0.94),
                (sx * 0.24, -0.47, 0.46, 0.86),
            ]
            pos_parts.append(make_curve_tube_obj(f"b_arm_{sx}", arm_pts, bevel_depth=0.114, bevel_res=6, res_u=14, col=col))
            add_3toe_paw_parts(pos_parts, sub_parts, (sx * 0.22, -0.48, 0.46), (-sx * 0.40, -0.88, -0.20), (0, 0, 1), 0.092, col)

    elif mode == "hot":
        l_pts = [
            (-0.23,  0.00, 0.74, 1.12),
            (-0.41, -0.10, 0.62, 1.04),
            (-0.39, -0.31, 0.47, 0.95),
            (-0.24, -0.43, 0.43, 0.88),
        ]
        pos_parts.append(make_curve_tube_obj("b_arm_l", l_pts, bevel_depth=0.115, bevel_res=6, res_u=14, col=col))
        add_3toe_paw_parts(pos_parts, sub_parts, (-0.22, -0.44, 0.43), (0.88, -0.45, -0.12), (0, 0, 1), 0.095, col)

        r_pts = [
            (0.23,  0.00, 0.74, 1.12),
            (0.41, -0.12, 0.65, 1.04),
            (0.39, -0.32, 0.74, 0.96),
            (0.28, -0.40, 0.91, 0.90),
        ]
        pos_parts.append(make_curve_tube_obj("b_arm_r", r_pts, bevel_depth=0.114, bevel_res=6, res_u=14, col=col))
        add_3toe_paw_parts(pos_parts, sub_parts, (0.27, -0.41, 0.92), (-0.28, -0.22, 0.93), (0, -1, 0), 0.095, col)

    return fuse_organic_sculpture(
        name, pos_parts, sub_parts, col, mat,
        voxel_size=0.011, pre_smooth=8, post_smooth=8,
        target_tris=4600, origin=(0.0, 0.0, 0.0)
    )


def build_running_body(name, col, mat):
    """Seamless dynamic 3D sprinting polar bear pose matching bear_busy.png!"""
    pos_parts = []

    # Continuous seamless forward-leaning sprinting pear torso
    pos_parts.append(make_pear_torso_obj("r_torso", col, lean_deg=12.0, scale_xy=0.88, z_min=0.14, z_max=0.92))
    pos_parts.append(make_ellipsoid_obj("r_tail",  (0.0,  0.41, 0.42), (0.112, 0.110, 0.110), col=col))

    # Left leg striding forward!
    l_leg = [
        (-0.15,  0.00, 0.38, 1.18),
        (-0.21, -0.16, 0.25, 1.04),
        (-0.24, -0.34, 0.16, 0.96),
    ]
    pos_parts.append(make_curve_tube_obj("r_leg_l", l_leg, bevel_depth=0.135, bevel_res=6, res_u=12, col=col))
    pos_parts.append(make_ellipsoid_obj("r_foot_l", (-0.25, -0.40, 0.14), (0.125, 0.145, 0.110),
                                        rotation=(math.radians(-18), 0, 0), col=col))

    # Right leg kicking backward!
    r_leg = [
        (0.15, 0.05, 0.38, 1.18),
        (0.20, 0.22, 0.29, 1.04),
        (0.24, 0.38, 0.24, 0.92),
    ]
    pos_parts.append(make_curve_tube_obj("r_leg_r", r_leg, bevel_depth=0.132, bevel_res=6, res_u=12, col=col))
    pos_parts.append(make_ellipsoid_obj("r_foot_r", (0.25, 0.42, 0.22), (0.118, 0.138, 0.105),
                                        rotation=(math.radians(42), 0, 0), col=col))

    # Right arm pumping forward with cute clenched fist!
    r_arm = [
        (0.22, -0.02, 0.72, 1.15),
        (0.39, -0.12, 0.65, 1.02),
        (0.41, -0.28, 0.66, 0.95),
        (0.34, -0.39, 0.76, 0.94),
    ]
    pos_parts.append(make_curve_tube_obj("r_arm_r", r_arm, bevel_depth=0.112, bevel_res=6, res_u=12, col=col))
    pos_parts.append(make_ellipsoid_obj("r_fist_r", (0.33, -0.41, 0.78), (0.108, 0.105, 0.112), col=col))

    # Left arm swinging backward!
    l_arm = [
        (-0.22, 0.02, 0.72, 1.15),
        (-0.40, 0.14, 0.64, 1.02),
        (-0.47, 0.29, 0.56, 0.94),
    ]
    pos_parts.append(make_curve_tube_obj("r_arm_l", l_arm, bevel_depth=0.112, bevel_res=6, res_u=12, col=col))
    pos_parts.append(make_ellipsoid_obj("r_fist_l", (-0.49, 0.32, 0.54), (0.104, 0.104, 0.104), col=col))

    return fuse_organic_sculpture(
        name, pos_parts, [], col, mat,
        voxel_size=0.012, pre_smooth=10, post_smooth=14,
        target_tris=4600, origin=(0.0, 0.0, 0.0)
    )


# ---------------------------------------------------------------------------
# 4. High-Craft Designer Props (Tightly Fitted to V2 Head & Body!)
# ---------------------------------------------------------------------------
def build_earcup(prefix, location, rot_euler, col, mats, parent=None, scale=1.0):
    objs = []
    cush = make_ellipsoid_obj(
        f"{prefix}_Cushion", location, (0.056 * scale, 0.132 * scale, 0.140 * scale),
        rotation=rot_euler, segs=24, rings=14, col=col, mat=mats["cushion_blue"]
    )
    objs.append(cush)
    mat_rot = Euler(rot_euler, 'XYZ').to_matrix()
    out_dir = mat_rot @ Vector((1.0 if location[0] >= 0 else -1.0, 0.0, 0.0))
    shell = make_ellipsoid_obj(
        f"{prefix}_Shell", Vector(location) + out_dir * (0.032 * scale),
        (0.044 * scale, 0.116 * scale, 0.124 * scale),
        rotation=rot_euler, segs=24, rings=14, col=col, mat=mats["frosted_blue"]
    )
    objs.append(shell)
    cap = make_ellipsoid_obj(
        f"{prefix}_Cap", Vector(location) + out_dir * (0.064 * scale),
        (0.022 * scale, 0.072 * scale, 0.078 * scale),
        rotation=rot_euler, segs=20, rings=12, col=col, mat=mats["cushion_blue"]
    )
    objs.append(cap)
    for o in objs:
        if parent:
            o.parent = parent
    return objs


def build_headphones_on_head(head, head_pivot, col, mats):
    """Snugly fitted frosted blue studio headphones arching cleanly in front of ears!"""
    pz = head_pivot[2]
    band_pts = []
    for i in range(13):
        t = i / 12.0
        ang = math.radians(-102 + t * 204)
        # Sweeps cleanly in front of the ears over the upper crown with zero clipping!
        x = math.sin(ang) * 0.478
        z = 1.268 + math.cos(ang) * 0.432 - pz
        y = -0.075 + abs(math.sin(ang)) * 0.055
        r = 1.15 - 0.20 * abs(math.sin(ang))
        band_pts.append((x, y, z, r))
    band = make_curve_tube_obj("HP_Head_Band", band_pts, bevel_depth=0.036, bevel_res=3, res_u=6,
                               col=col, mat=mats["frosted_blue"])
    band.parent = head

    build_earcup("HP_Head_L", (-0.472, -0.020, 1.188 - pz), (0.0, math.radians(-8), 0.0),
                 col, mats, parent=head, scale=1.02)
    build_earcup("HP_Head_R", ( 0.472, -0.020, 1.188 - pz), (0.0, math.radians( 8), 0.0),
                 col, mats, parent=head, scale=1.02)


def build_headphones_on_neck(col, mats):
    """Frosted blue headphones resting snugly around Kuma's collar/shoulders (bear_chill.png)!"""
    band_pts = []
    for i in range(13):
        t = i / 12.0
        ang = math.radians(-128 + t * 256)
        x = math.sin(ang) * 0.405
        y = 0.02 + math.cos(ang) * 0.375
        z = 0.875 - max(0.0, -math.cos(ang)) * 0.095
        band_pts.append((x, y, z, 0.95))
    make_curve_tube_obj("HP_Neck_Band", band_pts, bevel_depth=0.030, bevel_res=3, res_u=6,
                        col=col, mat=mats["frosted_blue"])

    build_earcup("HP_Neck_L", (-0.265, -0.365, 0.805), (math.radians(16), math.radians(-12), math.radians(-42)),
                 col, mats, parent=None, scale=0.92)
    build_earcup("HP_Neck_R", ( 0.265, -0.365, 0.805), (math.radians(16), math.radians( 12), math.radians( 42)),
                 col, mats, parent=None, scale=0.92)


def build_macbook(col, mats):
    """Precision CNC anodized aluminum MacBook resting comfortably in lap (bear_working.png)!"""
    root = bpy.data.objects.new("MacBook_Root", None)
    root.location = (0.0, -0.545, 0.375)
    root.rotation_euler = (math.radians(5), 0.0, math.radians(6))
    col.objects.link(root)

    base = add_rounded_box("MacBook_Base", (0.0, 0.0, 0.0), (0.60, 0.38, 0.026),
                           bevel_width=0.008, bevel_segs=3, col=col, mat=mats["aluminum"])
    base.parent = root

    kbd = add_rounded_box("MacBook_Keyboard", (0.0, -0.02, 0.013), (0.50, 0.19, 0.006),
                          bevel_width=0.002, bevel_segs=2, col=col, mat=mats["dark_keys"])
    kbd.parent = root

    for py in (-0.07, -0.02):
        port = add_rounded_box(f"MacBook_Port_{py:.2f}", (-0.301, py, 0.0), (0.006, 0.024, 0.008),
                               bevel_width=0.002, bevel_segs=2, col=col, mat=mats["dark_keys"])
        port.parent = root

    lid_pivot = bpy.data.objects.new("MacBook_Lid_Pivot", None)
    lid_pivot.location = (0.0, -0.185, 0.012)
    lid_pivot.rotation_euler = (math.radians(-18), 0.0, 0.0)
    col.objects.link(lid_pivot)
    lid_pivot.parent = root

    lid = add_rounded_box("MacBook_Lid", (0.0, 0.0, 0.200), (0.60, 0.018, 0.39),
                          bevel_width=0.006, bevel_segs=3, col=col, mat=mats["aluminum"])
    lid.parent = lid_pivot

    bezel = add_rounded_box("MacBook_Bezel", (0.0, 0.009, 0.200), (0.565, 0.004, 0.355),
                            bevel_width=0.002, bevel_segs=2, col=col, mat=mats["dark_keys"])
    bezel.parent = lid_pivot

    screen = add_rounded_box("MacBook_Screen", (0.0, 0.0115, 0.202), (0.535, 0.002, 0.325),
                             bevel_width=0.001, bevel_segs=1, col=col, mat=mats["screen_glow"])
    screen.parent = lid_pivot


def build_headband(head, head_pivot, col, mats):
    """Snugly wrapping frosted blue athletic headband hugging forehead (bear_busy.png)!"""
    pz = head_pivot[2]
    # Sample exact horizontal cross-section of cranium at Z=1.39 so band wraps 100% snugly!
    pts = []
    n = 32
    for i in range(n):
        ang = (i / n) * math.tau
        # Cranium at Z=1.39 (0.135 above 1.255, rz=0.415 -> factor sqrt(1-(0.135/0.415)^2)=0.946)
        # rx_head ≈ 0.430, ry_head ≈ 0.392 -> inner radius slightly inside so 0 air gap!
        x = math.sin(ang) * 0.422
        y = -math.cos(ang) * 0.386 + 0.020
        z = 1.402 - math.cos(ang) * 0.024 - pz
        pts.append((x, y, z))

    mesh = bpy.data.meshes.new("Headband_Mesh")
    bm = bmesh.new()
    h = 0.058
    thick = 0.032
    rings_in, rings_out = [], []
    for (x, y, z) in pts:
        v_dir = Vector((x, y, 0.0)).normalized()
        p_in_b = Vector((x, y, z - h))
        p_in_t = Vector((x, y, z + h))
        p_out_b = p_in_b + v_dir * thick
        p_out_t = p_in_t + v_dir * thick
        rings_in.append((bm.verts.new(p_in_b), bm.verts.new(p_in_t)))
        rings_out.append((bm.verts.new(p_out_b), bm.verts.new(p_out_t)))

    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((rings_out[i][0], rings_out[j][0], rings_out[j][1], rings_out[i][1]))
        bm.faces.new((rings_in[j][0], rings_in[i][0], rings_in[i][1], rings_in[j][1]))
        bm.faces.new((rings_out[i][1], rings_out[j][1], rings_in[j][1], rings_in[i][1]))
        bm.faces.new((rings_in[i][0], rings_in[j][0], rings_out[j][0], rings_out[i][0]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("Prop_Headband", mesh)
    col.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    sub = obj.modifiers.new("Subsurf", 'SUBSURF')
    sub.levels = 1
    sub.render_levels = 1
    bpy.ops.object.convert(target='MESH')
    set_smooth(obj)
    obj.select_set(False)
    obj.data.materials.append(mats["frosted_blue"])
    obj.parent = head


def build_ice_and_sweat(head, head_pivot, col, mats):
    """Melting crystal glacier ice cube resting directly on crown + glossy sweat drop (bear_hot.png)!"""
    pz = head_pivot[2]

    # Top of head cranium is at Z = 1.255 + 0.415 = 1.670 -> rest ice cube flush at Z = 1.755!
    ice = add_rounded_box(
        "Prop_IceCube",
        location=(0.0, 0.015, 1.755 - pz),
        size=(0.245, 0.235, 0.225),
        bevel_width=0.042, bevel_segs=4,
        rotation=(math.radians(3), math.radians(-4), math.radians(10)),
        col=col, mat=mats["ice"]
    )
    for v in ice.data.vertices:
        if v.co.z > 0.05:
            r2 = v.co.x * v.co.x + v.co.y * v.co.y
            v.co.z -= 0.018 * math.exp(-r2 * 45.0)
    ice.data.update()
    ice.parent = head

    # Glossy teardrop sweat drop clinging snugly to temple!
    mesh = bpy.data.meshes.new("Prop_Sweat_Mesh")
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=14, radius=1.0)
    for v in bm.verts:
        if v.co.z > 0:
            taper = max(0.06, 1.0 - v.co.z * 0.88)
            v.co.x *= taper
            v.co.y *= taper
            v.co.z *= 1.55
    bm.to_mesh(mesh)
    bm.free()
    sweat = bpy.data.objects.new("Prop_SweatDrop", mesh)
    sweat.location = (-0.325, -0.285, 1.385 - pz)
    sweat.scale = (0.036, 0.028, 0.054)
    sweat.rotation_euler = (math.radians(-8), math.radians(16), math.radians(32))
    col.objects.link(sweat)
    set_smooth(sweat)
    sweat.data.materials.append(mats["ice"])
    sweat.parent = head


# ---------------------------------------------------------------------------
# 5. Bright Apple Studio Softbox Lighting & Telephoto Product Camera
# ---------------------------------------------------------------------------
def setup_studio(col):
    world = bpy.data.worlds.new("StudioWorld")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.85, 0.88, 0.95, 1.0)
    bg.inputs["Strength"].default_value = 0.62

    def add_area_light(name, loc, target, energy, size, color=(1.0, 1.0, 1.0)):
        ld = bpy.data.lights.new(name, type='AREA')
        ld.energy = energy
        ld.size = size
        ld.color = color
        lo = bpy.data.objects.new(name, ld)
        lo.location = loc
        direction = Vector(target) - Vector(loc)
        lo.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
        col.objects.link(lo)
        return lo

    add_area_light("KeyLight",  (-2.5, -2.9, 3.2), (0, 0, 0.85), 320, 2.8, (1.0, 0.99, 0.98))
    add_area_light("FillLight", ( 3.0, -2.4, 1.8), (0, 0, 0.80), 170, 3.4, (0.90, 0.95, 1.0))
    add_area_light("RimLight",  ( 1.2,  3.2, 2.8), (0, 0, 0.95), 220, 2.4, (0.94, 0.97, 1.0))

    cam_data = bpy.data.cameras.new("StudioCam")
    cam_data.lens = 85.0
    cam = bpy.data.objects.new("StudioCam", cam_data)
    col.objects.link(cam)
    bpy.context.scene.camera = cam
    return cam


def aim_camera(cam, loc, target=(0.0, 0.0, 0.86)):
    cam.location = loc
    direction = Vector(target) - Vector(loc)
    cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()


def main():
    clear_scene()
    setup_cycles_metal(samples=44, res_x=480, res_y=480)

    col_studio = make_collection("Studio")
    col_shared = make_collection("Kuma_Shared")
    cols = {
        "chill":   make_collection("Mood_Chill"),
        "working": make_collection("Mood_Working"),
        "busy":    make_collection("Mood_Busy"),
        "hot":     make_collection("Mood_Hot"),
    }

    mats = build_materials()
    cam = setup_studio(col_studio)

    head, head_pivot = build_head(col_shared, mats)
    build_expressions(head, head_pivot, cols, mats)

    build_seated_body("Body_Chill",   "chill",   cols["chill"],   mats["fur"])
    build_seated_body("Body_Working", "working", cols["working"], mats["fur"])
    build_running_body("Body_Busy",              cols["busy"],    mats["fur"])
    build_seated_body("Body_Hot",     "hot",     cols["hot"],     mats["fur"])

    build_headphones_on_neck(cols["chill"], mats)
    build_headphones_on_head(head, head_pivot, cols["working"], mats)
    build_macbook(cols["working"], mats)
    build_headband(head, head_pivot, cols["busy"], mats)
    build_ice_and_sweat(head, head_pivot, cols["hot"], mats)

    blend_path = os.path.join(OUT_DIR, "kuma_mascot.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"Saved Blender scene: {blend_path}")

    def show_only_mood(active_key):
        for k, c in cols.items():
            c.hide_render = (k != active_key)
            c.hide_viewport = (k != active_key)
        head.data.materials[0] = mats["fur_hot"] if active_key == "hot" else mats["fur"]
        head.rotation_euler = (math.radians(-5) if active_key == "busy" else 0.0, 0.0, 0.0)

    front_34 = (-1.45, -4.45, 1.24)
    back_34  = ( 2.25,  4.05, 1.42)

    for mood in ["chill", "working", "busy", "hot"]:
        show_only_mood(mood)
        aim_camera(cam, front_34, target=(0.0, 0.0, 0.88))
        out_png = os.path.join(PREVIEW_DIR, f"v2_{mood}_front.png")
        bpy.context.scene.render.filepath = out_png
        bpy.ops.render.render(write_still=True)
        print(f"Rendered: {out_png}")

    show_only_mood("working")
    aim_camera(cam, back_34, target=(0.0, 0.0, 0.88))
    out_back = os.path.join(PREVIEW_DIR, "v2_working_back.png")
    bpy.context.scene.render.filepath = out_back
    bpy.ops.render.render(write_still=True)
    print(f"Rendered: {out_back}")

    print("\n=== TRIANGLE COUNTS ===")
    for obj in sorted(bpy.data.objects, key=lambda o: o.name):
        if obj.type == 'MESH':
            tris = sum(max(1, len(p.vertices) - 2) for p in obj.data.polygons)
            print(f"  {obj.name:24s}: {tris:6d} tris")


if __name__ == "__main__":
    main()
