"""
Bio — Export Kuma Blender Scene -> GLB + Compact Articulated Binary Pack
Computes raytraced multi-sample Ambient Occlusion per vertex directly in Blender
(against the full mood assembly so ear cups, chin shadow, toe creases, and
headphone/MacBook contact crevices look true-to-Cycles!) and exports:
  1. Standard .glb files per mood (kuma_{mood}.glb)
  2. Ultra-compact articulated binary mesh pack (kuma_3d_pack.json + .bin)
     usable 1:1 by both WebGL comparison demo and native Swift Metal renderer!

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender --background kuma_mascot.blend --python export_kuma_pack.py
"""

import bpy
import bmesh
import math
import os
import json
import struct
import base64
from mathutils import Vector, Matrix

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(SCRIPT_DIR, "export")
os.makedirs(OUT_DIR, exist_ok=True)

MAT_ID_MAP = {
    "Mat_Kuma_Fur":        0,
    "Mat_Kuma_Fur_Hot":    1,
    "Mat_Kuma_Obsidian":   2,
    "Mat_Kuma_Brow":       3,
    "Mat_Kuma_Mouth":      4,
    "Mat_Frosted_Blue":    5,
    "Mat_Cushion_Blue":    6,
    "Mat_Aluminum":        7,
    "Mat_Dark_Keys":       8,
    "Mat_Screen_Glow":     9,
    "Mat_Ice":            10,
}

# Precompute 32 Fibonacci-hemisphere sample directions for clean, noise-free raytraced AO
def fib_hemisphere(n=32):
    dirs = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n  # (0..1]
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden * i
        dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))
    return dirs

HEMI_DIRS = fib_hemisphere(28)


def tangent_basis(n):
    up = Vector((0.0, 0.0, 1.0)) if abs(n.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    t = up.cross(n).normalized()
    b = n.cross(t).normalized()
    return t, b


def compute_vertex_ao(depsgraph, world_pos, world_norm, max_dist=0.55):
    t, b = tangent_basis(world_norm)
    origin = world_pos + world_norm * 0.004
    occ = 0.0
    for d in HEMI_DIRS:
        ray_dir = (t * d.x + b * d.y + world_norm * d.z).normalized()
        hit, loc, _hn, _fi, _obj, _mat = bpy.context.scene.ray_cast(depsgraph, origin, ray_dir, distance=max_dist)
        if hit:
            dist = (loc - origin).length
            # Smooth quadratic falloff so close crevices (ear cup, neck, toes) darken softly
            w = max(0.0, 1.0 - dist / max_dist)
            occ += w * w
    ao = max(0.20, 1.0 - (occ / len(HEMI_DIRS)) * 1.65)
    return min(1.0, ao)


def is_descendant_of(obj, ancestor_name):
    p = obj.parent
    while p is not None:
        if p.name == ancestor_name:
            return True
        p = p.parent
    return False


def collect_mood_objects(mood_key):
    """Returns list of mesh objects visible for a given mood."""
    shared_col = bpy.data.collections.get("Kuma_Shared")
    mood_col = bpy.data.collections.get(f"Mood_{mood_key.capitalize()}")
    objs = []
    for col in (shared_col, mood_col):
        if col:
            for o in col.all_objects:
                if o.type == 'MESH':
                    objs.append(o)
    return objs


def export_mood_data(mood_key, head_pivot):
    # Hide other mood collections so ray_cast AO only occludes against active mood!
    for k in ("chill", "working", "busy", "hot"):
        c = bpy.data.collections.get(f"Mood_{k.capitalize()}")
        if c:
            c.hide_viewport = (k != mood_key)
            c.hide_render = (k != mood_key)

    head = bpy.data.objects.get("Kuma_Head")
    if head:
        head.rotation_euler = (0.0, 0.0, 0.0)
    bpy.context.view_layer.update()
    depsgraph = bpy.context.evaluated_depsgraph_get()

    objs = collect_mood_objects(mood_key)

    # Group meshes by articulation part:
    #   "body"  : world-space body & torso-attached props (rotates with drag yaw/pitch)
    #   "head"  : head-local (around head_pivot) head, nose, brows, headwear (tracks cursor in 3D!)
    #   "eyeL"  : left eye mesh (head-local + centered for smooth real-time blinking!)
    #   "eyeR"  : right eye mesh
    parts = {"body": [], "head": [], "eyeL": [], "eyeR": []}

    hp_vec = Vector(head_pivot)

    # Determine eye centers (head-local) for blink pivot
    eye_centers = {"eyeL": [0.0, 0.0, 0.0], "eyeR": [0.0, 0.0, 0.0]}

    for obj in objs:
        is_head = (obj.name == "Kuma_Head") or is_descendant_of(obj, "Kuma_Head")
        if obj.name.startswith("Eye_") and obj.name.endswith("_L") and mood_key != "chill":
            part_key = "eyeL"
        elif obj.name.startswith("Eye_") and obj.name.endswith("_R") and mood_key != "chill":
            part_key = "eyeR"
        elif is_head:
            part_key = "head"
        else:
            part_key = "body"

        mat_name = obj.data.materials[0].name if len(obj.data.materials) > 0 and obj.data.materials[0] else "Mat_Kuma_Fur"
        if obj.name == "Kuma_Head" and mood_key == "hot":
            mat_id = MAT_ID_MAP["Mat_Kuma_Fur_Hot"]
        else:
            mat_id = MAT_ID_MAP.get(mat_name, 0)

        eval_obj = obj.evaluated_get(depsgraph)
        mesh = eval_obj.to_mesh()
        mesh.calc_loop_triangles()

        mw = obj.matrix_world
        nw = mw.to_3x3().inverted_safe().transposed()

        # Convert Blender Z-up, -Y forward -> WebGL/Metal Y-up, +Z forward:
        #   glX =  blX
        #   glY =  blZ - centerZ
        #   glZ = -blY
        # For head-local parts, express position relative to head_pivot so rotation is pure around (0,0,0)!
        verts_data = []
        world_verts = []
        for v in mesh.vertices:
            wp = mw @ v.co
            wn = (nw @ v.normal).normalized()
            ao = compute_vertex_ao(depsgraph, wp, wn)
            world_verts.append((wp, wn, ao))

        if part_key in ("eyeL", "eyeR") and len(world_verts) > 0:
            avg = sum((wv[0] for wv in world_verts), Vector((0, 0, 0))) / len(world_verts)
            rel = avg - hp_vec
            eye_centers[part_key] = [round(rel.x, 4), round(rel.z, 4), round(-rel.y, 4)]

        for wp, wn, ao in world_verts:
            if is_head:
                p = wp - hp_vec
                px, py, pz = p.x, p.z, -p.y
            else:
                # Center whole bear around Y=0.82 vertically
                px, py, pz = wp.x, wp.z - 0.84, -wp.y
            nx, ny, nz = wn.x, wn.z, -wn.y
            verts_data.append((px, py, pz, nx, ny, nz, ao, mat_id))

        tris = []
        for tri in mesh.loop_triangles:
            i0, i1, i2 = tri.vertices[0], tri.vertices[1], tri.vertices[2]
            # Check orientation after handedness-preserving transform (x, z, -y) -> det = +1!
            tris.append((i0, i1, i2))

        eval_obj.to_mesh_clear()
        parts[part_key].append((verts_data, tris))

    # Pack each part into compact binary:
    # Vertex layout (16 bytes/vert, 4-byte aligned for Metal & WebGL!):
    #   int16 px, py, pz  (scale 8192 -> range +-4.0, 0.12mm precision!)
    #   int16 nx, ny, nz  (scale 32767)
    #   uint8 ao          (0..255)
    #   uint8 mat_id      (0..255)
    #   uint16 pad        (0)
    # Index layout: uint16 per triangle index
    packed_parts = {}
    total_tris = 0
    for pk, chunks in parts.items():
        v_bytes = bytearray()
        i_bytes = bytearray()
        v_offset = 0
        tri_count = 0
        for vlist, tlist in chunks:
            for (px, py, pz, nx, ny, nz, ao, mat_id) in vlist:
                qpx = max(-32767, min(32767, int(round(px * 8192.0))))
                qpy = max(-32767, min(32767, int(round(py * 8192.0))))
                qpz = max(-32767, min(32767, int(round(pz * 8192.0))))
                qnx = max(-32767, min(32767, int(round(nx * 32767.0))))
                qny = max(-32767, min(32767, int(round(ny * 32767.0))))
                qnz = max(-32767, min(32767, int(round(nz * 32767.0))))
                qao = max(0, min(255, int(round(ao * 255.0))))
                v_bytes += struct.pack("<hhhhhhBBH", qpx, qpy, qpz, qnx, qny, qnz, qao, mat_id, 0)
            for (a, b, c) in tlist:
                i_bytes += struct.pack("<HHH", a + v_offset, b + v_offset, c + v_offset)
            v_offset += len(vlist)
            tri_count += len(tlist)
        total_tris += tri_count
        packed_parts[pk] = {
            "vCount": v_offset,
            "iCount": tri_count * 3,
            "v": base64.b64encode(bytes(v_bytes)).decode("ascii"),
            "i": base64.b64encode(bytes(i_bytes)).decode("ascii"),
        }

    # Also export standard GLB for this mood!
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    glb_path = os.path.join(OUT_DIR, f"kuma_{mood_key}.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
    )
    print(f"Exported {mood_key}: {total_tris} tris -> {glb_path}")

    return {
        "headPivotY": round(head_pivot[2] - 0.84, 4),
        "eyeCenters": eye_centers,
        "parts": packed_parts,
    }


def main():
    head = bpy.data.objects.get("Kuma_Head")
    head_pivot = tuple(head.location) if head else (0.0, 0.0, 0.88)

    pack = {"version": 1, "posScale": 8192.0, "moods": {}}
    for mood in ("chill", "working", "busy", "hot"):
        pack["moods"][mood] = export_mood_data(mood, head_pivot)

    out_json = os.path.join(OUT_DIR, "kuma_3d_pack.json")
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(pack, f, separators=(",", ":"))
    size_kb = os.path.getsize(out_json) / 1024.0
    print(f"Wrote compact articulated 3D pack: {out_json} ({size_kb:.1f} KB)")


if __name__ == "__main__":
    main()
