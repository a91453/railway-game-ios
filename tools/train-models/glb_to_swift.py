#!/usr/bin/env python3
"""Write the local studio's palette-coloured GLB cars into the game's Swift
source as encoded meshes (no third-party modules).

    python3 -I tools/train-models/glb_to_swift.py \
        --enum Map3DMTRAirportLine \
        --materials aelBlue,teal,pearl,silver,cream,mtrRed,roof,mask,glass,headlamp,taillamp,steel,hardware,dark \
        --out Sources/Map3DMeshData/Map3DMTRAirportLineMesh.swift \
        DIR/mtr-airport-express-cab.glb DIR/mtr-airport-express-cab-far.glb ...

`--scale N` draws the models N times larger than the GLBs (the yellow tit,
decision 889, made at a real bird's 13 cm).

`--centimetres` writes each coordinate in centimetres instead of
millimetres, for a model reaching more than 32.7 m from its origin (decision
909: Hong Kong's 72 m ferry pier); the Swift side reads it with
`perMetre: 100`.

`--door-ranges FILE` (decision 1342) also writes, as JSON, each model's door
nodes (a node whose name has the word `door`, its `steps` not counted) and
the triangles they became in the Swift mesh, `[first, end)`, after the
degenerate triangles are dropped, with their outline in the game's metres
(``Map3DCarDoor``): two leaves of one door (`…-1a`, `…-1b`) joined. A door
whose triangles do not follow one another stops the tool. The Swift file is
the same, byte for byte, with or without it.

`--pack` (decision 2374) writes the meshes to `Packs/<enum>.m3mp` beside
`--out`, which then only names them.

The studio builds a car in Blender with one material per palette colour
(`.claude/skills/model-look/SKILL.md`, the brief's material table) and
exports a GLB: glTF's axes, +y up, the car along x with its cab at +x, the
coupling planes at ±half its length, the rail at y 0. This tool

- gives each triangle the index of its material's name in `--materials`
  (the Swift enum's `meshPalette` holds the colours in the same order, so
  the game, not the GLB's linear baseColor, decides each colour);
- turns glTF's axes onto the game's (+x the front, +y the left, +z up) by
  a rotation, so the winding and the faces' outward sides are kept;
- writes each GLB, named by its file name, as base64 of: the vertex count
  (UInt16), each vertex x, y, z in millimetres (Int16), the triangle count
  (UInt16), each triangle's three vertex indices (UInt16) and palette index
  (UInt8), little-endian (``Map3DRedCommuter/decodedMesh(_:named:palette:)``
  reads it).
"""

import argparse
import base64
import json
import os
import re
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "meshpack"))
import meshpack  # noqa: E402


def read_glb(path):
    data = open(path, "rb").read()
    if data[:4] != b"glTF":
        raise SystemExit(f"{path}: not a GLB")
    length = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length])
    offset = 20 + length
    blob_length = struct.unpack_from("<I", data, offset)[0]
    return gltf, data[offset + 8:offset + 8 + blob_length]


def accessor(gltf, blob, index):
    acc = gltf["accessors"][index]
    view = gltf["bufferViews"][acc["bufferView"]]
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
    fmt = {5126: "f", 5125: "I", 5123: "H", 5121: "B"}[acc["componentType"]]
    size = struct.calcsize(fmt)
    stride = view.get("byteStride", size * width)
    out = []
    for i in range(acc["count"]):
        values = struct.unpack_from("<" + fmt * width, blob, start + i * stride)
        out.append(values if width > 1 else values[0])
    return out


def triangles(path, materials, scale=1.0, only=None, nodes=None):
    gltf, blob = read_glb(path)
    # A node may only be moved (a translation, as Blender writes an
    # object's origin), not turned or scaled; each mesh is read where its
    # node puts it. With `only`, only the meshes of the nodes of that name
    # are read, about the node's own origin (decision 1109: the Ocean Park
    # Ferris wheel's wheel, turned about its axle each frame).
    offsets, names = {}, {}
    for node in gltf.get("nodes", []):
        if any(k in node for k in ("matrix", "rotation", "scale")):
            raise SystemExit(f"{path}: node {node.get('name')} is transformed; apply the transform before export")
        if "mesh" in node:
            names.setdefault(node["mesh"], node.get("name", ""))
        if "mesh" in node and (only is None or node.get("name") == only):
            offsets[node["mesh"]] = (0.0, 0.0, 0.0) if only is not None else node.get("translation", (0.0, 0.0, 0.0))
    if only is not None and not offsets:
        raise SystemExit(f"{path}: no node named {only}")
    out = []
    for number, mesh in enumerate(gltf["meshes"]):
        if only is not None and number not in offsets:
            continue
        shift = offsets.get(number, (0.0, 0.0, 0.0))
        for primitive in mesh["primitives"]:
            if primitive.get("mode", 4) != 4:
                raise SystemExit(f"{path}: only triangle lists are read")
            name = gltf["materials"][primitive["material"]].get("name")
            if name not in materials:
                raise SystemExit(f"{path}: material {name!r} is not in --materials")
            paint = materials.index(name)
            points = [tuple((v + d) * scale for v, d in zip(p, shift))
                      for p in accessor(gltf, blob, primitive["attributes"]["POSITION"])]
            ids = accessor(gltf, blob, primitive["indices"])
            for t in range(0, len(ids), 3):
                # glTF (x, y up, z right) -> game (x front, y left, z up).
                out.append(([(points[i][0], -points[i][2], points[i][1]) for i in ids[t:t + 3]], paint))
                if nodes is not None:
                    nodes.append(names.get(number, ""))
    return out


def encode(tris, per_metre=1000, kept=None):
    index, points, faces = {}, [], []
    for pts, paint in tris:
        ids = []
        for p in pts:
            key = tuple(round(v * per_metre) for v in p)
            if any(abs(v) > 32767 for v in key):
                raise SystemExit(f"a vertex is more than {32767 / per_metre:g} m from the origin"
                                 + ("" if per_metre == 100 else "; try --centimetres"))
            if key not in index:
                index[key] = len(points)
                points.append(key)
            ids.append(index[key])
        if len(set(ids)) == 3:
            faces.append((ids, paint))
            if kept is not None:
                kept.append((len(faces) - 1, [points[i] for i in ids]))
        elif kept is not None:
            kept.append((None, None))
    if len(points) > 65535 or len(faces) > 65535:
        raise SystemExit("more than 65,535 vertices or triangles")
    out = bytearray(struct.pack("<H", len(points)))
    for p in points:
        out += struct.pack("<hhh", *p)
    out += struct.pack("<H", len(faces))
    for ids, paint in faces:
        out += struct.pack("<HHHB", *ids, paint)
    return base64.b64encode(bytes(out)).decode(), len(faces)


def door_ranges(nodes, kept, per_metre):
    """The door nodes' triangles in the encoded mesh (``encode``'s `kept`,
    one entry per source triangle), with their outline in metres."""
    doors = {}
    for name, (face, corners) in zip(nodes, kept):
        if face is None or not re.search(r"(^|-)door(-|$)", name) or "steps" in name:
            continue
        # Two leaves of one door, `…-1a` and `…-1b`, are one door.
        door = doors.setdefault(re.sub(r"(\d)-?[ab]$", r"\1", name), {"faces": [], "points": []})
        door["faces"].append(face)
        door["points"] += corners
    out = []
    for name, door in doors.items():
        faces = door["faces"]
        if faces != list(range(faces[0], faces[0] + len(faces))):
            raise SystemExit(f"door {name}: its triangles do not follow one another")
        xs = [p[0] / per_metre for p in door["points"]]
        ys = [p[1] / per_metre for p in door["points"]]
        zs = [p[2] / per_metre for p in door["points"]]
        out.append({"node": name, "triangles": [faces[0], faces[-1] + 1], "side": 1 if sum(ys) > 0 else -1,
                    "x": [min(xs), max(xs)], "z": [min(zs), max(zs)], "wall": min(abs(y) for y in ys),
                    "crew": "crew" in name})
    return sorted(out, key=lambda door: door["triangles"])


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--enum", help="legacy parent Swift enum (optional; output uses --out's file stem in Map3DMeshData)")
    parser.add_argument("--materials", required=True, help="material names in palette order, comma-separated")
    parser.add_argument("--out", required=True)
    parser.add_argument("--scale", type=float, default=1.0,
                        help="how many times larger the game draws the models than the GLBs (default 1)")
    parser.add_argument("--centimetres", action="store_true",
                        help="write coordinates in centimetres, not millimetres (models over 32.7 m from the origin)")
    parser.add_argument("--door-ranges", metavar="FILE",
                        help="also write each model's door triangles and outlines to FILE as JSON (decision 1342)")
    parser.add_argument("--pack", action="store_true", help=meshpack.PACK_HELP)
    parser.add_argument("glbs", nargs="+")
    a = parser.parse_args()
    materials = a.materials.split(",")
    stem = os.path.splitext(os.path.basename(a.out))[0]
    lines = [
        "// Generated by tools/train-models/glb_to_swift.py; do not edit by hand.",
        "// Palette order: " + ", ".join(materials) + ".",
        "",
        f"public enum {stem} {{",
        "    /// Each model's encoded mesh, by its GLB's file name.",
        "    public static let encoded: [String: String] = [",
    ]
    ranges = {}
    for path in a.glbs:
        name = os.path.splitext(os.path.basename(path))[0]
        nodes, kept = ([], []) if a.door_ranges else (None, None)
        per_metre = 100 if a.centimetres else 1000
        text, count = encode(triangles(path, materials, a.scale, nodes=nodes), per_metre, kept)
        if a.door_ranges:
            ranges[name] = door_ranges(nodes, kept, per_metre)
        print(f"{name}: {count} triangles")
        lines.append(f'        // {count} triangles.')
        lines.append(f'        "{name}": """')
        for i in range(0, len(text), 120):
            lines.append("        " + text[i:i + 120])
        lines.append('        """,')
    lines += ["    ]", "}", ""]
    meshpack.write_mesh_source(a.out, "\n".join(lines), a.pack)
    if a.door_ranges:
        with open(a.door_ranges, "w") as out:
            json.dump(ranges, out, indent=1, sort_keys=True)
            out.write("\n")


if __name__ == "__main__":
    main()
