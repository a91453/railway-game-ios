#!/usr/bin/env python3
"""Join a landmark's GLB and small pieces set round it into one GLB (no
third-party modules). Decision 1133: Akama Shrine's sea gate with the
pair of komainu and the two stone lanterns at the foot of its steps,
drawn as one landmark (``Map3DLandmarkRegistration`` holds one mesh).

Every `--part` is a GLB placed in the base GLB's own frame (glTF's axes:
+x, +y up, +z) at `X,Y,Z` metres, turned `YAW` degrees about +y as glTF
turns (anticlockwise seen from above, so 90 takes its +x onto −z). Its
points are moved there; the output has one mesh, one primitive a
material (the materials joined by name, the base's first) and one node
with no transform, so `tools/landmarks/glb_to_swift.py` reads it as any
studio GLB. Only positions and triangle indices are kept: the game reads
nothing else. `--rename OLD=NEW` paints the material OLD as NEW, the base's and
the parts' (the far stone lantern's fire box `roofSlate` as the near
one's `mtrCharcoal`: a far model has no colour its near one lacks; the
Kanmon Bridge's road `mtrCharcoal` as `roofSlate`, the review's lighter
grey). With no `--part` it only renames.

    python3 -I tools/landmarks/compose_glb.py --out /tmp/akama.glb \\
        DIR/landmark-yamaguchi-akama-shrine.glb \\
        --part PROPS/jp-shrine-komainu-a.glb@-6.8,0,8.4,-90 ...
"""

import argparse
import json
import math
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from glb_to_swift import accessor, read_glb  # noqa: E402


def triangles(path, place=(0.0, 0.0, 0.0, 0.0)):
    """The GLB's triangles by material name: each a list of three points,
    moved by `place` (x, y, z, yaw)."""
    gltf, blob = read_glb(path)
    for node in gltf["nodes"]:
        if any(k in node for k in ("matrix", "translation", "rotation", "scale", "children")):
            raise SystemExit(f"{path}: node {node.get('name')} is transformed; apply it in Blender")
    tx, ty, tz, yaw = place
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    out = {}
    for mesh in gltf["meshes"]:
        for prim in mesh["primitives"]:
            if prim.get("mode", 4) != 4:
                raise SystemExit(f"{path}: only triangle lists are read")
            name = gltf["materials"][prim["material"]]["name"]
            pos = accessor(gltf, blob, prim["attributes"]["POSITION"])
            idx = accessor(gltf, blob, prim["indices"]) if "indices" in prim else list(range(len(pos)))
            # About +y: x' = x cos + z sin, z' = −x sin + z cos.
            moved = [(x * c + z * s + tx, y + ty, -x * s + z * c + tz) for x, y, z in pos]
            out.setdefault(name, []).extend(moved[i] for i in idx)
    return out


def write_glb(path, by_material, name):
    """One mesh of `by_material` (name → flat list of points, three a
    triangle), unindexed points per primitive, float32."""
    blob, views, accessors, prims, materials = bytearray(), [], [], [], []
    for material, points in by_material.items():
        start = len(blob)
        for p in points:
            blob += struct.pack("<3f", *p)
        views.append({"buffer": 0, "byteOffset": start, "byteLength": len(blob) - start, "target": 34962})
        accessors.append({
            "bufferView": len(views) - 1, "componentType": 5126, "count": len(points), "type": "VEC3",
            "min": [min(p[k] for p in points) for k in range(3)], "max": [max(p[k] for p in points) for k in range(3)],
        })
        materials.append({"name": material})
        prims.append({"attributes": {"POSITION": len(accessors) - 1}, "material": len(materials) - 1, "mode": 4})
    gltf = {
        "asset": {"version": "2.0", "generator": "railway-game-ios tools/landmarks/compose_glb.py"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": name, "mesh": 0}],
        "meshes": [{"name": name, "primitives": prims}], "materials": materials,
        "buffers": [{"byteLength": len(blob)}], "bufferViews": views, "accessors": accessors,
    }
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    blob += b"\0" * (-len(blob) % 4)
    data = struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(text) + 8 + len(blob))
    data += struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob)
    with open(path, "wb") as f:
        f.write(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--out", required=True)
    parser.add_argument("--part", action="append", default=[], metavar="GLB@X,Y,Z,YAW")
    parser.add_argument("--rename", action="append", default=[], metavar="OLD=NEW")
    parser.add_argument("base")
    a = parser.parse_args()
    rename = dict(r.split("=", 1) for r in a.rename)
    pieces = [(a.base, (0.0, 0.0, 0.0, 0.0))]
    for part in a.part:
        path, _, at = part.rpartition("@")
        place = tuple(float(v) for v in at.split(","))
        if not path or len(place) != 4:
            raise SystemExit(f"--part {part}: GLB@X,Y,Z,YAW")
        pieces.append((path, place))
    joined = {}
    for path, place in pieces:
        for material, points in triangles(path, place).items():
            joined.setdefault(rename.get(material, material), []).extend(points)
    name = os.path.splitext(os.path.basename(a.out))[0]
    write_glb(a.out, joined, name)
    print(f"{a.out}: {sum(len(p) for p in joined.values()) // 3} triangles, materials {','.join(joined)}")


if __name__ == "__main__":
    main()
