#!/usr/bin/env python3
"""Write the local studio's palette-coloured GLB cars into the game's Swift
source as encoded meshes (no third-party modules).

    python3 -I tools/train-models/glb_to_swift.py \
        --enum Map3DMTRAirportLine \
        --materials aelBlue,teal,pearl,silver,cream,mtrRed,roof,mask,glass,headlamp,taillamp,steel,hardware,dark \
        --out Sources/GamePresentation/Map3DMTRAirportLineMesh.swift \
        DIR/mtr-airport-express-cab.glb DIR/mtr-airport-express-cab-far.glb ...

    python3 -I tools/train-models/glb_to_swift.py \
        --enum Map3DRailCTrees \
        --color0 \
        --color0-palette leafShade2:1D2228,leafShade1:1D2228,leafBase:ECEDEA,leafHighlight:ECEDEA,barkShadow:6F6257,barkLit:8A6A4F \
        --color0-mesh-bands '00_leaves:leafShade2,leafShade1,leafBase,leafHighlight;00_leaves_far:leafBase;01_bark:barkShadow,barkLit' \
        --out Sources/GamePresentation/Map3DRailCTreesMesh.swift \
        DIR/tree_sakura.glb DIR/tree_sakura_far.glb ...

`--scale N` draws the models N times larger than the GLBs (the yellow tit,
decision 889, made at a real bird's 13 cm).

`--turn DEGREES` turns the GLB about glTF +Y (up) before mapping to the
game's axes (use `--turn 90` when a GLB's front faces glTF +Z so front
becomes +X).

`--centimetres` writes each coordinate in centimetres instead of
millimetres, for a model reaching more than 32.7 m from its origin (decision
909: Hong Kong's 72 m ferry pier); the Swift side reads it with
`perMetre: 100`.

The studio builds a car in Blender with one material per palette colour
(`.claude/skills/model-look/SKILL.md`, the brief's material table) and
exports a GLB: glTF's axes, +y up, the car along x with its cab at +x, the
coupling planes at ±half its length, the rail at y 0. This tool

- gives each triangle the index of its material's name in `--materials`
  (or, under `--color0`, quantizes each triangle's vertex `COLOR_0`
  either to the nearest `Map3DPalette`-aligned swatch in `--color0-palette`
  or into luminance bands per mesh via `--color0-mesh-bands`);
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
import math
import os
import re
import struct


DEFAULT_PALETTE_SWIFT = os.path.normpath(
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Sources", "GamePresentation", "Map3DPalette.swift")
)
_HEX_CONST_RE = re.compile(
    r"^\s*(?:public\s+)?static\s+let\s+(\w+)(?:\s*:\s*UInt32)?\s*=\s*(?:Map3DColor\.)?rgb\(\s*0x([0-9A-Fa-f_]+)\s*\)",
    re.MULTILINE,
)


def read_glb(path):
    with open(path, "rb") as handle:
        data = handle.read()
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


def _hex_to_rgb(hex_text):
    clean = hex_text.replace("_", "")
    if len(clean) != 6:
        raise SystemExit(f"expected 6-digit RRGGBB hex colour, got {hex_text!r}")
    value = int(clean, 16)
    return ((value >> 16) & 0xFF) / 255.0, ((value >> 8) & 0xFF) / 255.0, (value & 0xFF) / 255.0


def parse_map3d_palette(path=DEFAULT_PALETTE_SWIFT):
    """Read scalar RRGGBB swatch constants in declaration order from Map3DPalette.swift."""
    if not path or not os.path.exists(path):
        raise SystemExit(f"palette Swift file not found: {path}")
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    entries = []
    seen = set()
    for name, hex_text in _HEX_CONST_RE.findall(text):
        if len(hex_text.replace("_", "")) == 6 and name not in seen:
            seen.add(name)
            entries.append((name, _hex_to_rgb(hex_text)))
    if not entries:
        raise SystemExit(f"no scalar RGB swatches found in {path}")
    return entries


def resolve_color0_palette(spec, palette_swift=DEFAULT_PALETTE_SWIFT):
    """Parse --color0-palette ('name[:RRGGBB],...') or fall back to Map3DPalette.swift."""
    if not spec:
        return parse_map3d_palette(palette_swift)
    known = None
    entries = []
    for raw in spec.split(","):
        token = raw.strip()
        if not token:
            continue
        if ":" in token:
            name, hex_text = token.split(":", 1)
            entries.append((name.strip(), _hex_to_rgb(hex_text.strip())))
        else:
            if known is None:
                known = dict(parse_map3d_palette(palette_swift))
            if token not in known:
                raise SystemExit(f"palette swatch {token!r} not in {palette_swift}; pass {token}:RRGGBB")
            entries.append((token, known[token]))
    if not entries:
        raise SystemExit("--color0-palette is empty")
    return entries


def parse_mesh_bands(spec, palette_names):
    """Parse --color0-mesh-bands ('meshA:slot0,slot1,...;meshB:slot2')."""
    if not spec:
        return {}
    by_name = {name: i for i, name in enumerate(palette_names)}
    bands = {}
    for entry in spec.split(";"):
        chunk = entry.strip()
        if not chunk:
            continue
        if ":" not in chunk:
            raise SystemExit(f"invalid --color0-mesh-bands entry {chunk!r}; expected mesh:slot0,slot1,...")
        mesh_name, slots_text = chunk.split(":", 1)
        slots = []
        for slot in slots_text.split(","):
            s = slot.strip()
            if s not in by_name:
                raise SystemExit(f"mesh-band slot {s!r} is not in --color0-palette {palette_names}")
            slots.append(by_name[s])
        if not slots:
            raise SystemExit(f"mesh {mesh_name!r} has no band slots")
        bands[mesh_name.strip()] = slots
    return bands


def _read_color0_rgb(gltf, blob, index):
    acc = gltf["accessors"][index]
    scale = {5126: 1.0, 5123: 65535.0, 5121: 255.0}.get(acc["componentType"])
    if scale is None:
        raise SystemExit(f"unsupported COLOR_0 componentType {acc['componentType']}")
    if acc["type"] not in ("VEC3", "VEC4"):
        raise SystemExit(f"unsupported COLOR_0 accessor type {acc['type']}")
    raw = accessor(gltf, blob, index)
    return [tuple(max(0.0, min(1.0, v / scale)) for v in c[:3]) for c in raw]


def _redmean_distance_sq(a, b):
    rm = 0.5 * (a[0] + b[0])
    dr = a[0] - b[0]
    dg = a[1] - b[1]
    db = a[2] - b[2]
    return (2.0 + rm) * dr * dr + 4.0 * dg * dg + (3.0 - rm) * db * db


def _luminance(rgb):
    return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]


def _node_offsets(gltf, path, only=None):
    # A node may only be moved (a translation, as Blender writes an
    # object's origin), not turned or scaled; each mesh is read where its
    # node puts it. With `only`, only the meshes of the nodes of that name
    # are read, about the node's own origin (decision 1109: the Ocean Park
    # Ferris wheel's wheel, turned about its axle each frame).
    offsets = {}
    for node in gltf.get("nodes", []):
        if any(k in node for k in ("matrix", "rotation", "scale")):
            raise SystemExit(f"{path}: node {node.get('name')} is transformed; apply the transform before export")
        if "mesh" in node and (only is None or node.get("name") == only):
            offsets[node["mesh"]] = (0.0, 0.0, 0.0) if only is not None else node.get("translation", (0.0, 0.0, 0.0))
    if only is not None and not offsets:
        raise SystemExit(f"{path}: no node named {only}")
    return offsets


def _transformed_points(points, shift, scale, turn):
    moved = [tuple((v + d) * scale for v, d in zip(p, shift)) for p in points]
    if turn:
        rad = math.radians(turn)
        c, s = math.cos(rad), math.sin(rad)
        moved = [(x * c + z * s, y, -x * s + z * c) for x, y, z in moved]
    # glTF (x, y up, z right) -> game (x front, y left, z up).
    return [(x, -z, y) for x, y, z in moved]


def triangles(path, materials, scale=1.0, only=None, turn=0.0):
    gltf, blob = read_glb(path)
    offsets = _node_offsets(gltf, path, only)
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
            points = _transformed_points(accessor(gltf, blob, primitive["attributes"]["POSITION"]), shift, scale, turn)
            ids = accessor(gltf, blob, primitive["indices"])
            for t in range(0, len(ids), 3):
                out.append(([points[i] for i in ids[t:t + 3]], paint))
    return out


def triangles_color0(path, palette, scale=1.0, only=None, turn=0.0, mesh_bands=None):
    """Read GLB geometry coloured by vertex COLOR_0 and quantize to palette slots."""
    gltf, blob = read_glb(path)
    offsets = _node_offsets(gltf, path, only)
    mesh_bands = mesh_bands or {}
    out = []
    for number, mesh in enumerate(gltf["meshes"]):
        if only is not None and number not in offsets:
            continue
        shift = offsets.get(number, (0.0, 0.0, 0.0))
        mesh_name = mesh.get("name", "")
        bands = mesh_bands.get(mesh_name) or mesh_bands.get("*")
        for primitive in mesh["primitives"]:
            if primitive.get("mode", 4) != 4:
                raise SystemExit(f"{path}: only triangle lists are read")
            attrs = primitive["attributes"]
            if "COLOR_0" not in attrs:
                raise SystemExit(f"{path}: mesh {mesh_name!r} has no COLOR_0 attribute for --color0 mode")
            points = _transformed_points(accessor(gltf, blob, attrs["POSITION"]), shift, scale, turn)
            colors = _read_color0_rgb(gltf, blob, attrs["COLOR_0"])
            ids = accessor(gltf, blob, primitive["indices"])
            tri_rgbs = []
            for t in range(0, len(ids), 3):
                i0, i1, i2 = ids[t:t + 3]
                c0, c1, c2 = colors[i0], colors[i1], colors[i2]
                tri_rgbs.append(((c0[0] + c1[0] + c2[0]) / 3.0, (c0[1] + c1[1] + c2[1]) / 3.0, (c0[2] + c1[2] + c2[2]) / 3.0))
            if bands is not None:
                lums = [_luminance(rgb) for rgb in tri_rgbs]
                lo = min(lums) if lums else 0.0
                hi = max(lums) if lums else 0.0
                span = hi - lo
                for idx, t in enumerate(range(0, len(ids), 3)):
                    if span < 1e-6:
                        slot = bands[len(bands) // 2]
                    else:
                        bin_idx = min(len(bands) - 1, int((lums[idx] - lo) / span * len(bands)))
                        slot = bands[bin_idx]
                    out.append(([points[i] for i in ids[t:t + 3]], slot))
            else:
                for idx, t in enumerate(range(0, len(ids), 3)):
                    rgb = tri_rgbs[idx]
                    slot = min(range(len(palette)), key=lambda p_i: _redmean_distance_sq(rgb, palette[p_i][1]))
                    out.append(([points[i] for i in ids[t:t + 3]], slot))
    return out


def encode(tris, per_metre=1000):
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
    if len(points) > 65535 or len(faces) > 65535:
        raise SystemExit("more than 65,535 vertices or triangles")
    out = bytearray(struct.pack("<H", len(points)))
    for p in points:
        out += struct.pack("<hhh", *p)
    out += struct.pack("<H", len(faces))
    for ids, paint in faces:
        out += struct.pack("<HHHB", *ids, paint)
    return base64.b64encode(bytes(out)).decode(), len(faces)


def _compact_palette(all_tris, palette_entries):
    """Keep only palette slots used by `all_tris`, preserving palette_entries order."""
    used = sorted({paint for tris in all_tris for _, paint in tris})
    if len(used) > 255:
        raise SystemExit(f"compressed palette uses {len(used)} swatches, over 255 UInt8 slots")
    remap = {old: new for new, old in enumerate(used)}
    compacted_names = [palette_entries[i][0] for i in used]
    remapped = [[(pts, remap[paint]) for pts, paint in tris] for tris in all_tris]
    return compacted_names, remapped


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--enum", required=True, help="the Swift enum the extension is for")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--materials", help="material names in palette order, comma-separated")
    mode.add_argument("--color0", action="store_true",
                      help="quantize triangle COLOR_0 vertex colours instead of reading material names")
    parser.add_argument("--color0-palette",
                        help="optional comma-separated palette entries name[:RRGGBB] for --color0 (defaults to Map3DPalette.swift)")
    parser.add_argument("--color0-mesh-bands",
                        help="optional semicolon-separated mesh luminance bands: mesh:slot0,slot1,...;...")
    parser.add_argument("--palette-swift", default=DEFAULT_PALETTE_SWIFT,
                        help="path to Map3DPalette.swift for resolving swatch names in --color0 mode")
    parser.add_argument("--out", required=True)
    parser.add_argument("--scale", type=float, default=1.0,
                        help="how many times larger the game draws the models than the GLBs (default 1)")
    parser.add_argument("--turn", type=float, default=0.0,
                        help="degrees to turn each GLB around glTF +Y (up) before axis conversion (default 0)")
    parser.add_argument("--centimetres", action="store_true",
                        help="write coordinates in centimetres, not millimetres (models over 32.7 m from the origin)")
    parser.add_argument("glbs", nargs="+")
    a = parser.parse_args()

    per_metre = 100 if a.centimetres else 1000
    if a.color0:
        palette_entries = resolve_color0_palette(a.color0_palette, a.palette_swift)
        palette_names = [name for name, _ in palette_entries]
        mesh_bands = parse_mesh_bands(a.color0_mesh_bands, palette_names)
        raw_tris = [triangles_color0(path, palette_entries, a.scale, turn=a.turn, mesh_bands=mesh_bands)
                    for path in a.glbs]
        if a.color0_palette:
            if len(palette_names) > 255:
                raise SystemExit("more than 255 palette entries")
            final_names, final_tris = palette_names, raw_tris
        else:
            final_names, final_tris = _compact_palette(raw_tris, palette_entries)
    else:
        final_names = a.materials.split(",")
        final_tris = [triangles(path, final_names, a.scale, turn=a.turn) for path in a.glbs]

    lines = [
        "// Generated by tools/train-models/glb_to_swift.py; do not edit by hand.",
        "// Palette order: " + ", ".join(final_names) + ".",
        "",
        f"extension {a.enum} {{",
        "    /// Each model's encoded mesh, by its GLB's file name.",
        "    static let encoded: [String: String] = [",
    ]
    for path, tris in zip(a.glbs, final_tris):
        name = os.path.splitext(os.path.basename(path))[0]
        text, count = encode(tris, per_metre)
        print(f"{name}: {count} triangles")
        lines.append(f'        // {count} triangles.')
        lines.append(f'        "{name}": """')
        for i in range(0, len(text), 120):
            lines.append("        " + text[i:i + 120])
        lines.append('        """,')
    lines += ["    ]", "}", ""]
    with open(a.out, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines))


if __name__ == "__main__":
    main()
