#!/usr/bin/env python3
"""Unit tests for tools/train-models/glb_to_swift.py (--materials, --color0, --turn)."""

import base64
import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb_to_swift


def _pad4(raw):
    rem = len(raw) % 4
    return raw + b"\x00" * ((4 - rem) % 4)


def _write_glb(path, meshes_spec, materials=None):
    """Build a minimal valid glTF 2.0 binary file for testing."""
    blob = bytearray()
    buffer_views = []
    accessors = []

    def add_view(data_bytes):
        offset = len(blob)
        blob.extend(_pad4(data_bytes))
        view_id = len(buffer_views)
        buffer_views.append({"buffer": 0, "byteOffset": offset, "byteLength": len(data_bytes)})
        return view_id

    def add_accessor(view_id, component_type, count, acc_type, normalized=False):
        acc_id = len(accessors)
        entry = {"bufferView": view_id, "componentType": component_type, "count": count, "type": acc_type}
        if normalized:
            entry["normalized"] = True
        accessors.append(entry)
        return acc_id

    gltf_meshes = []
    nodes = []
    for mesh_idx, spec in enumerate(meshes_spec):
        pos_bytes = b"".join(struct.pack("<3f", *p) for p in spec["positions"])
        pos_acc = add_accessor(add_view(pos_bytes), 5126, len(spec["positions"]), "VEC3")
        idx_bytes = b"".join(struct.pack("<H", i) for i in spec["indices"])
        idx_acc = add_accessor(add_view(idx_bytes), 5123, len(spec["indices"]), "SCALAR")

        attrs = {"POSITION": pos_acc}
        if "color0" in spec:
            fmt, comp_type, acc_type, norm = spec["color0_format"]
            col_bytes = b"".join(struct.pack(fmt, *c) for c in spec["color0"])
            attrs["COLOR_0"] = add_accessor(add_view(col_bytes), comp_type, len(spec["color0"]), acc_type, normalized=norm)

        prim = {"attributes": attrs, "indices": idx_acc, "mode": 4}
        if "material" in spec:
            prim["material"] = spec["material"]
        gltf_meshes.append({"name": spec["name"], "primitives": [prim]})
        nodes.append({"name": spec["name"], "mesh": mesh_idx})

    gltf = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": list(range(len(nodes)))}],
        "nodes": nodes,
        "meshes": gltf_meshes,
        "buffers": [{"byteLength": len(blob)}],
        "bufferViews": buffer_views,
        "accessors": accessors,
    }
    if materials is not None:
        gltf["materials"] = [{"name": name} for name in materials]

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    pad_len = (4 - len(json_bytes) % 4) % 4
    json_chunk = json_bytes + b" " * pad_len
    total = 12 + 8 + len(json_chunk) + 8 + len(blob)
    out = bytearray(struct.pack("<3I", 0x46546C67, 2, total))
    out += struct.pack("<2I", len(json_chunk), 0x4E4F534A) + json_chunk
    out += struct.pack("<2I", len(blob), 0x004E4942) + blob
    with open(path, "wb") as handle:
        handle.write(out)


def _decode_encoded_mesh(b64_text):
    raw = base64.b64decode(b64_text)
    vc = struct.unpack_from("<H", raw, 0)[0]
    offset = 2
    verts = []
    for _ in range(vc):
        x, y, z = struct.unpack_from("<hhh", raw, offset)
        verts.append((x / 1000.0, y / 1000.0, z / 1000.0))
        offset += 6
    tc = struct.unpack_from("<H", raw, offset)[0]
    offset += 2
    tris = []
    for _ in range(tc):
        a, b, c, paint = struct.unpack_from("<HHHB", raw, offset)
        tris.append(([verts[a], verts[b], verts[c]], paint))
        offset += 7
    return verts, tris


def _signed_volume(tris):
    vol = 0.0
    for pts, _ in tris:
        p0, p1, p2 = pts
        cx = p1[1] * p2[2] - p1[2] * p2[1]
        cy = p1[2] * p2[0] - p1[0] * p2[2]
        cz = p1[0] * p2[1] - p1[1] * p2[0]
        vol += (p0[0] * cx + p0[1] * cy + p0[2] * cz) / 6.0
    return vol


def _tetra_positions_indices():
    pts = [(0.0, 0.0, 0.0), (1.0, 0.0, 0.0), (0.0, 1.0, 0.0), (0.0, 0.0, 2.0)]
    # Outward-wound tetrahedron (+z front asymmetric so +turn 90 is obvious).
    idx = [0, 2, 1, 0, 1, 3, 0, 3, 2, 1, 2, 3]
    return pts, idx


class GlbToSwiftTests(unittest.TestCase):
    def test_materials_mode_unchanged_and_turn_preserves_winding(self):
        pts, idx = _tetra_positions_indices()
        with tempfile.TemporaryDirectory() as tmp:
            glb = os.path.join(tmp, "box.glb")
            _write_glb(
                glb,
                [{"name": "m", "positions": pts, "indices": idx, "material": 1}],
                materials=["a", "b"],
            )
            tris_0 = glb_to_swift.triangles(glb, ["a", "b"])
            b64_0, count_0 = glb_to_swift.encode(tris_0)
            self.assertEqual(count_0, 4)
            verts_0, dec_0 = _decode_encoded_mesh(b64_0)
            self.assertTrue(all(p == 1 for _, p in dec_0))
            self.assertGreater(_signed_volume(dec_0), 0.25)
            # Without --turn, glTF +z -> game -y
            self.assertAlmostEqual(min(v[1] for v in verts_0), -2.0, places=3)

            tris_90 = glb_to_swift.triangles(glb, ["a", "b"], turn=90.0)
            b64_90, count_90 = glb_to_swift.encode(tris_90)
            self.assertEqual(count_90, 4)
            verts_90, dec_90 = _decode_encoded_mesh(b64_90)
            self.assertGreater(_signed_volume(dec_90), 0.25)
            # With --turn 90, glTF +z (0..2) becomes game +x (0..2)
            self.assertAlmostEqual(max(v[0] for v in verts_90), 2.0, places=3)
            self.assertAlmostEqual(max(v[1] for v in verts_90), 1.0, places=3)
            self.assertAlmostEqual(max(v[2] for v in verts_90), 1.0, places=3)

    def test_color0_palette_quantization_handles_ubyte_ushort_float(self):
        with tempfile.TemporaryDirectory() as tmp:
            for tag, fmt, colors in [
                ("ubyte4", ("<4B", 5121, "VEC4", True), [(235, 235, 235, 255), (255, 16, 12, 255), (160, 160, 160, 255)]),
                ("ushort3", ("<3H", 5123, "VEC3", True), [(60395, 60395, 60395), (65535, 4112, 3084), (41120, 41120, 41120)]),
                ("float3", ("<3f", 5126, "VEC3", False), [(0.92, 0.92, 0.92), (1.0, 0.06, 0.04), (0.63, 0.63, 0.63)]),
            ]:
                # Three separate triangles, one per swatch.
                pts = [
                    (0, 0, 0), (1, 0, 0), (0, 1, 0),
                    (2, 0, 0), (3, 0, 0), (2, 1, 0),
                    (4, 0, 0), (5, 0, 0), (4, 1, 0),
                ]
                idx = [0, 1, 2, 3, 4, 5, 6, 7, 8]
                tri_cols = [colors[0]] * 3 + [colors[1]] * 3 + [colors[2]] * 3
                glb = os.path.join(tmp, f"{tag}.glb")
                _write_glb(glb, [{"name": "00_car", "positions": pts, "indices": idx, "color0": tri_cols, "color0_format": fmt}])
                palette = glb_to_swift.resolve_color0_palette("tyre:A0A0A0,body:EBEBEB,tailLamp:FF0F0A")
                tris = glb_to_swift.triangles_color0(glb, palette, turn=90.0)
                self.assertEqual([p for _, p in tris], [1, 2, 0], f"failed for {tag}")

    def test_color0_mesh_bands_and_map3dpalette_default_cli(self):
        with tempfile.TemporaryDirectory() as tmp:
            # Canopy with 4 luminance tiers + bark with 2 tiers + flat LOD card.
            pts = [
                (0, 1, 0), (1, 1, 0), (0, 2, 0),
                (1, 1, 0), (2, 1, 0), (1, 2, 0),
                (2, 1, 0), (3, 1, 0), (2, 2, 0),
                (3, 1, 0), (4, 1, 0), (3, 2, 0),
            ]
            idx = list(range(12))
            leaf_cols = [(160, 160, 160, 255)] * 3 + [(180, 180, 180, 255)] * 3 + [(200, 200, 200, 255)] * 3 + [(220, 220, 220, 255)] * 3
            bark_pts = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 0, 0), (2, 0, 0), (1, 1, 0)]
            bark_idx = list(range(6))
            bark_cols = [(220, 220, 220, 255)] * 3 + [(255, 255, 255, 255)] * 3

            near_glb = os.path.join(tmp, "tree_sample.glb")
            _write_glb(near_glb, [
                {"name": "00_leaves", "positions": pts, "indices": idx, "color0": leaf_cols, "color0_format": ("<4B", 5121, "VEC4", True)},
                {"name": "01_bark", "positions": bark_pts, "indices": bark_idx, "color0": bark_cols, "color0_format": ("<4B", 5121, "VEC4", True)},
            ])
            far_glb = os.path.join(tmp, "tree_sample_far.glb")
            _write_glb(far_glb, [
                {"name": "00_leaves_far", "positions": pts[:3], "indices": idx[:3], "color0": [(200, 200, 200, 255)] * 3, "color0_format": ("<4B", 5121, "VEC4", True)},
            ])
            lo_glb = os.path.join(tmp, "tree_sample_lo.glb")
            _write_glb(lo_glb, [
                {"name": "00_leaves", "positions": pts[:3], "indices": idx[:3], "color0": [(200, 200, 200, 255)] * 3, "color0_format": ("<4B", 5121, "VEC4", True)},
            ])

            out_swift = os.path.join(tmp, "TreeSampleMesh.swift")
            script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "glb_to_swift.py")
            subprocess.check_call([
                sys.executable, "-I", script,
                "--enum", "TreeSample",
                "--color0",
                "--color0-palette", "leafShade2:1D2228,leafShade1:1D2228,leafBase:ECEDEA,leafHighlight:ECEDEA,barkShadow:6F6257,barkLit:8A6A4F",
                "--color0-mesh-bands", "00_leaves:leafShade2,leafShade1,leafBase,leafHighlight;00_leaves_far:leafBase;01_bark:barkShadow,barkLit",
                "--out", out_swift,
                near_glb, far_glb, lo_glb,
            ])
            with open(out_swift, encoding="utf-8") as handle:
                text = handle.read()
            self.assertIn("// Palette order: leafShade2, leafShade1, leafBase, leafHighlight, barkShadow, barkLit.", text)
            self.assertIn("extension TreeSample {", text)

            # Extract base64 strings back out and confirm slot indices.
            for name, expected_slots in [
                ("tree_sample", [0, 1, 2, 3, 4, 5]),
                ("tree_sample_far", [2]),
                ("tree_sample_lo", [2]),
            ]:
                marker = f'"{name}": """\n'
                start = text.index(marker) + len(marker)
                end = text.index('"""', start)
                b64 = "".join(text[start:end].split())
                _, tris = _decode_encoded_mesh(b64)
                self.assertEqual([p for _, p in tris], expected_slots, name)

            # Verify default Map3DPalette fallback (no --color0-palette / --color0-mesh-bands) works too.
            default_swift = os.path.join(tmp, "DefaultPaletteMesh.swift")
            subprocess.check_call([
                sys.executable, "-I", script,
                "--enum", "DefaultSample",
                "--color0",
                "--out", default_swift,
                near_glb,
            ])
            with open(default_swift, encoding="utf-8") as handle:
                default_text = handle.read()
            self.assertIn("// Palette order:", default_text)
            self.assertNotIn("Palette order: .", default_text)


if __name__ == "__main__":
    unittest.main()
