#!/usr/bin/env python3
"""Convert version-1 `.m3dmodel` files into palette-indexed Swift meshes
(same binary layout as `tools/train-models/glb_to_swift.py`, standard library
only).

    python3 -I tools/train-models/m3dmodel_to_swift.py \\
        --enum Map3DTaiwanCars \\
        --palette '2B2E34:FF:0=0,41464F:FF:0=1,...' \\
        --palette-names tyre,trim,... \\
        --out Sources/GamePresentation/Map3DTaiwanCarsMesh.swift \\
        RailwayGameApp/Resources/Models/tw-sedan.m3dmodel ...

Each `.m3dmodel` is checked after quantisation:
- zero triangles dropped;
- every corner stays within half a grid step (0.5 mm by default, 5 mm with
  `--centimetres`) of the `.m3dmodel` corner;
- provenance JSON from each `.m3dmodel` header is kept in the generated file's
  header comments.
"""

import argparse
import base64
import json
import os
import struct


def read_m3dmodel(path):
    data = open(path, "rb").read()
    if len(data) < 16 or data[:4] != b"M3DM":
        raise SystemExit(f"{path}: not an M3DM file")
    version, reserved, tri_count, json_len = struct.unpack_from("<HHII", data, 4)
    if version != 1 or reserved != 0:
        raise SystemExit(f"{path}: unsupported version {version} (reserved {reserved})")
    provenance = data[16:16 + json_len].decode("utf-8")
    pad = (4 - (json_len % 4)) % 4
    off = 16 + json_len + pad
    expected = off + tri_count * 52
    if len(data) != expected:
        raise SystemExit(f"{path}: expected {expected} bytes, got {len(data)}")
    tris = []
    for _ in range(tri_count):
        flags = struct.unpack_from("<I", data, off)[0]
        off += 4
        pts = []
        cols = []
        for _ in range(3):
            x, y, z, col = struct.unpack_from("<fffI", data, off)
            off += 16
            pts.append((x, y, z))
            cols.append(col)
        if len(set(cols)) != 1:
            raise SystemExit(f"{path}: per-corner colour differs in one triangle")
        tris.append((pts, cols[0], flags))
    return provenance, tris


def color_key(col, flags):
    r = col & 0xFF
    g = (col >> 8) & 0xFF
    b = (col >> 16) & 0xFF
    a = (col >> 24) & 0xFF
    return f"{r:02X}{g:02X}{b:02X}:{a:02X}:{flags}"


def parse_palette_map(spec):
    mapping = {}
    for item in spec.split(","):
        item = item.strip()
        if not item:
            continue
        k, v = item.split("=", 1)
        mapping[k.strip().upper()] = int(v.strip())
    return mapping


def encode_and_verify(path, tris, mapping, per_metre=1000):
    index = {}
    points = []
    faces = []
    max_err = 0.0
    for pts, col, flags in tris:
        ck = color_key(col, flags)
        if ck not in mapping:
            raise SystemExit(f"{path}: colour key {ck} not in --palette")
        paint = mapping[ck]
        ids = []
        for p in pts:
            key = tuple(round(v * per_metre) for v in p)
            if any(abs(v) > 32767 for v in key):
                raise SystemExit(f"{path}: vertex {p} exceeds Int16 range at per_metre={per_metre}")
            for orig, q in zip(p, key):
                err = abs(orig - q / per_metre)
                if err > max_err:
                    max_err = err
            if key not in index:
                index[key] = len(points)
                points.append(key)
            ids.append(index[key])
        if len(set(ids)) != 3:
            raise SystemExit(f"{path}: degenerate triangle after quantisation: {pts}")
        faces.append((ids, paint))
    if len(faces) != len(tris):
        raise SystemExit(f"{path}: triangle count mismatch {len(faces)} != {len(tris)}")
    half_step = 0.5 / per_metre + 1e-6
    if max_err > half_step:
        raise SystemExit(f"{path}: max corner error {max_err:.6f} m > {half_step:.6f} m")
    if len(points) > 65535 or len(faces) > 65535:
        raise SystemExit(f"{path}: exceeds UInt16 vertex/triangle limit")
    out = bytearray(struct.pack("<H", len(points)))
    for p in points:
        out += struct.pack("<hhh", *p)
    out += struct.pack("<H", len(faces))
    for ids, paint in faces:
        out += struct.pack("<HHHB", ids[0], ids[1], ids[2], paint)
    return base64.b64encode(bytes(out)).decode("ascii"), len(points), len(faces), max_err


def main():
    parser = argparse.ArgumentParser(description="Convert v1 .m3dmodel files to Swift palette-indexed meshes.")
    parser.add_argument("--enum", required=True, dest="swift_enum")
    parser.add_argument("--palette", required=True, help="Comma-separated RRGGBB:AA:FLAGS=INDEX mappings")
    parser.add_argument("--palette-names", required=True, help="Comma-separated palette slot names for header comment")
    parser.add_argument("--rename", default="", help="Optional comma-separated old=new key renames")
    parser.add_argument("--centimetres", action="store_true")
    parser.add_argument("--out", required=True)
    parser.add_argument("files", nargs="+")
    args = parser.parse_args()

    mapping = parse_palette_map(args.palette)
    renames = {}
    for item in args.rename.split(","):
        item = item.strip()
        if item:
            old, new = item.split("=", 1)
            renames[old.strip()] = new.strip()
    per_metre = 100 if args.centimetres else 1000

    provenances = []
    entries = []
    for path in args.files:
        stem = os.path.splitext(os.path.basename(path))[0]
        key = renames.get(stem, stem)
        prov, tris = read_m3dmodel(path)
        encoded, v_count, t_count, max_err = encode_and_verify(path, tris, mapping, per_metre=per_metre)
        # Normalise provenance JSON onto one compact line for header comment.
        try:
            prov_line = json.dumps(json.loads(prov), ensure_ascii=False, separators=(",", ":"))
        except Exception:
            prov_line = " ".join(prov.split())
        provenances.append((key, prov_line))
        entries.append((key, encoded, v_count, t_count))
        print(f"{key}: {v_count} vertices, {t_count} triangles, max_err={max_err * 1000:.3f} mm, {len(encoded)} b64 chars")

    lines = [
        "// Generated by tools/train-models/m3dmodel_to_swift.py; do not edit by hand.",
        f"// Palette order: {', '.join(n.strip() for n in args.palette_names.split(',') if n.strip())}.",
    ]
    if args.centimetres:
        lines.append("// Coordinates in centimetres (perMetre: 100).")
    lines.append("// Provenance (carried from the retired .m3dmodel headers):")
    for key, prov_line in provenances:
        lines.append(f"//   {key}: {prov_line}")
    lines += [
        "",
        f"extension {args.swift_enum} {{",
        "    /// Each model's encoded mesh, by name.",
        "    static let encoded: [String: String] = [",
    ]
    for key, encoded, _, t_count in entries:
        lines.append(f'        // {t_count} triangles.')
        lines.append(f'        "{key}": """')
        for i in range(0, len(encoded), 120):
            lines.append("        " + encoded[i:i + 120])
        lines.append('        """,')
    lines += ["    ]", "}", ""]
    with open(args.out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


if __name__ == "__main__":
    main()
