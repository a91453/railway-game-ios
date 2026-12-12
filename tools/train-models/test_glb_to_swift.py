"""Decision 1342: `glb_to_swift.py --door-ranges` finds each door node's
triangles in the encoded mesh and leaves the Swift file as it was."""

import importlib.util
import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "glb_to_swift.py")
SPEC = importlib.util.spec_from_file_location("glb_to_swift", TOOL)
glb_to_swift = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(glb_to_swift)


def write_glb(path, nodes):
    """`nodes`: (name, translation, triangles), each triangle three glTF
    points (x, y up, z right), all of the one material `body`."""
    blob = bytearray()
    gltf = {"asset": {"version": "2.0"}, "materials": [{"name": "body"}], "nodes": [], "meshes": [],
            "accessors": [], "bufferViews": []}
    for name, translation, triangles in nodes:
        points = [p for triangle in triangles for p in triangle]
        start = len(blob)
        for p in points:
            blob += struct.pack("<fff", *p)
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": start, "byteLength": len(blob) - start})
        gltf["accessors"].append({"bufferView": len(gltf["bufferViews"]) - 1, "componentType": 5126,
                                  "count": len(points), "type": "VEC3"})
        start = len(blob)
        for i in range(len(points)):
            blob += struct.pack("<H", i)
        while len(blob) % 4:
            blob += b"\0"
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": start, "byteLength": 2 * len(points)})
        gltf["accessors"].append({"bufferView": len(gltf["bufferViews"]) - 1, "componentType": 5123,
                                  "count": len(points), "type": "SCALAR"})
        mesh = {"primitives": [{"attributes": {"POSITION": len(gltf["accessors"]) - 2},
                                "indices": len(gltf["accessors"]) - 1, "material": 0}]}
        gltf["meshes"].append(mesh)
        node = {"name": name, "mesh": len(gltf["meshes"]) - 1}
        if translation:
            node["translation"] = translation
        gltf["nodes"].append(node)
    gltf["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(gltf).encode()
    while len(text) % 4:
        text += b" "
    body = struct.pack("<II", len(text), 0x4E4F534A) + text + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob)
    with open(path, "wb") as out:
        out.write(b"glTF" + struct.pack("<II", 2, 12 + len(body)) + body)


def panel(x0, x1, y0, y1, z):
    """Two triangles of a wall at glTF z (the game's -y)."""
    return [[(x0, y0, z), (x1, y0, z), (x1, y1, z)], [(x0, y0, z), (x1, y1, z), (x0, y1, z)]]


class DoorRangesTests(unittest.TestCase):
    def run_tool(self, folder, glb, ranges):
        out = os.path.join(folder, "Map3DTestMesh.swift")
        command = [sys.executable, "-I", TOOL, "--materials", "body", "--out", out]
        if ranges:
            command += ["--door-ranges", os.path.join(folder, "doors.json")]
        command.append(glb)
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        with open(out, encoding="utf-8") as text:
            return text.read()

    def test_leaves_join_after_the_degenerate_triangles_are_dropped(self):
        with tempfile.TemporaryDirectory() as folder:
            glb = os.path.join(folder, "car.glb")
            degenerate = [(0, 0, 0), (0, 0, 0), (1, 0, 0)]
            write_glb(glb, [
                ("car-body", None, [degenerate] + panel(-10, 10, 0, 3, 1.4)),
                # The left wall is glTF's -z; the leaves moved by their node.
                ("car-door-left-1a", (0.5, 0, 0), panel(-1.15, -0.5, 1.1, 3.0, -1.45)),
                ("car-door-left-1b", (0.5, 0, 0), panel(-0.5, 0.15, 1.1, 3.0, -1.45)),
                ("car-door-steps", None, panel(-1, 1, 0.9, 1.0, -1.5)),
                ("car-crew-door-right-2", None, panel(8, 8.6, 1.2, 3.0, 1.45)),
            ])
            plain = self.run_tool(folder, glb, ranges=False)
            self.assertEqual(self.run_tool(folder, glb, ranges=True), plain)
            with open(os.path.join(folder, "doors.json"), encoding="utf-8") as text:
                doors = json.load(text)["car"]
        self.assertEqual([door["node"] for door in doors], ["car-door-left-1", "car-crew-door-right-2"])
        left, crew = doors
        self.assertEqual(left["triangles"], [2, 6])
        self.assertEqual((left["side"], left["x"], left["z"], left["wall"]), (1, [-0.65, 0.65], [1.1, 3.0], 1.45))
        self.assertFalse(left["crew"])
        self.assertEqual((crew["triangles"], crew["side"], crew["crew"]), ([8, 10], -1, True))

    def test_a_door_split_by_another_node_stops(self):
        nodes = ["car-door-left-1", "car-body", "car-door-left-1"]
        kept = [(0, [(0, 1450, 0)] * 3), (1, [(0, 0, 0)] * 3), (2, [(0, 1450, 0)] * 3)]
        with self.assertRaises(SystemExit):
            glb_to_swift.door_ranges(nodes, kept, 1000)


if __name__ == "__main__":
    unittest.main()
