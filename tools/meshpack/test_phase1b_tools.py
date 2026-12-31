"""Decision 2374: the tools that make meshes write packs, and the ones that
read them (Android's packing scripts too) get the same bytes from a pack as
from the Swift file it takes the place of. Standard library only."""
import base64
import contextlib
import importlib.util
import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import meshpack  # noqa: E402

MESHES = os.path.join(ROOT, meshpack.MESH_DATA)
MATERIALS = ["wall", "roof"]


def tool(path):
    """A tool of the repository as a module of its own name: two are called
    `glb_to_swift`."""
    name = re.sub(r"\W", "_", path)
    spec = importlib.util.spec_from_file_location(name, os.path.join(ROOT, path))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def read(path, mode="r"):
    with open(path, mode, **({} if "b" in mode else {"encoding": "utf-8"})) as file:
        return file.read()


def decoded_apart(source):
    """The meshes of a dictionary in a Swift file, read a second way."""
    return {name: base64.b64decode("".join(text.split())) for name, text in re.findall(r'"([^"]+)": """\n(.*?)"""', source, re.DOTALL)}


def write_glb(path, nodes):
    """`nodes`: each a name, a material and its triangles' corners, metres."""
    blob = bytearray()
    gltf = {"asset": {"version": "2.0"}, "materials": [], "nodes": [], "meshes": [], "accessors": [], "bufferViews": []}

    def view(data, kind, count, shape):
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        gltf["accessors"].append({"bufferView": len(gltf["bufferViews"]) - 1, "componentType": kind, "count": count, "type": shape})
        blob.extend(data + bytes(-len(data) % 4))
        return len(gltf["accessors"]) - 1

    for name, material, corners in nodes:
        if {"name": material} not in gltf["materials"]:
            gltf["materials"].append({"name": material})
        points = view(b"".join(struct.pack("<3f", *p) for p in corners), 5126, len(corners), "VEC3")
        order = view(struct.pack(f"<{len(corners)}H", *range(len(corners))), 5123, len(corners), "SCALAR")
        gltf["nodes"].append({"name": name, "mesh": len(gltf["meshes"])})
        gltf["meshes"].append({"primitives": [{"attributes": {"POSITION": points}, "indices": order,
                                               "material": gltf["materials"].index({"name": material})}]})
    gltf["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(gltf).encode()
    text += b" " * (-len(text) % 4)
    body = struct.pack("<II", len(text), 0x4E4F534A) + text + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob)
    with open(path, "wb") as out:
        out.write(b"glTF" + struct.pack("<II", 2, 12 + len(body)) + body)


def box(low, high):
    """A closed box's twelve triangles."""
    x, y, z = zip(low, high)
    corner = [(x[i & 1], y[i >> 1 & 1], z[i >> 2]) for i in range(8)]
    quads = [(0, 4, 6, 2), (1, 3, 7, 5), (0, 1, 5, 4), (2, 6, 7, 3), (0, 2, 3, 1), (4, 5, 7, 6)]
    return [corner[i] for a, b, c, d in quads for i in (a, b, c, a, c, d)]


class Case(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name

    def path(self, *names):
        return os.path.join(self.folder, *names)

    def run_tool(self, script, *arguments):
        result = subprocess.run([sys.executable, "-I", os.path.join(ROOT, script), *arguments], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout

    def assertShell(self, path):
        """What `test_packs.py` asks of a Swift file beside a pack."""
        source = read(path)
        self.assertIn(f"public enum {os.path.basename(path)[:-6]}: Map3DPackedMeshes {{", source)
        with self.assertRaisesRegex(meshpack.MeshPackError, "no mesh in it"):
            meshpack.parse_swift_meshes(source)
        return source


class WriterTests(Case):
    def test_the_two_glb_tools(self):
        near, far = self.path("house.glb"), self.path("house-far.glb")
        write_glb(near, [("body", "wall", box((-4, 0, -3), (4, 5, 3))), ("top", "roof", box((-5, 5, -4), (5, 6, 4)))])
        write_glb(far, [("body", "wall", box((-4, 0, -3), (4, 6, 3)))])
        for script, more in (("tools/train-models/glb_to_swift.py", []),
                             ("tools/landmarks/glb_to_swift.py", ["--enum", "Map3DHouse", "--source", "a test"])):
            with self.subTest(script):
                plain, packed = self.path("plain", "Map3DHouseMesh.swift"), self.path("packed", "Map3DHouseMesh.swift")
                for path, flag in ((plain, []), (packed, ["--pack"])):
                    os.makedirs(os.path.dirname(path), exist_ok=True)
                    self.run_tool(script, "--materials", ",".join(MATERIALS), *more, "--out", path, *flag, near, far)
                self.assertFalse(os.path.exists(meshpack.pack_path(plain)))
                want = decoded_apart(read(plain))
                self.assertEqual(list(want), ["house", "house-far"])
                self.assertEqual(meshpack.load_mesh_file(plain), want)
                self.assertEqual(meshpack.load_mesh_file(packed), want)
                self.assertEqual(read(meshpack.pack_path(packed), "rb"), meshpack.pack_bytes(want))
                self.assertIn("// Palette order: wall, roof.", self.assertShell(packed))
                shutil.rmtree(self.path("packed"))
                shutil.rmtree(self.path("plain"))

    def test_a_railings_glass_is_no_window(self):
        """Decision 2385: `--low-panes` gives the upright faces of a material
        that rise less than so much another material, and nothing else
        changes."""
        glb = self.path("exit.glb")
        write_glb(glb, [("wall", "wall", box((0, 0, 0), (4, 5, 3))), ("window", "roof", box((6, 0, 0), (9, 2, 0.1))),
                        ("railing", "roof", box((12, 0, 0), (15, 1, 0.1)))])
        meshes = {}
        for name, more in (("as-is", []), ("split", ["--low-panes", "roof:railing:1.2"])):
            out = self.path(f"Map3D{name[:2]}Mesh.swift")
            self.run_tool("tools/landmarks/glb_to_swift.py", "--enum", "Map3DExit", "--source", "a test",
                          "--materials", ",".join(MATERIALS + ["railing"]), *more, "--out", out, glb)
            data = meshpack.load_mesh_file(out)["exit"]
            points = struct.unpack_from("<H", data)[0]
            heights = [struct.unpack_from("<hhH", data, 2 + 6 * k)[2] for k in range(points)]
            faces = [struct.unpack_from("<HHHB", data, 4 + 6 * points + 7 * k) for k in range(struct.unpack_from("<H", data, 2 + 6 * points)[0])]
            meshes[name] = data[:4 + 6 * points], [(face[:3], face[3], max(heights[k] for k in face[:3])) for face in faces]
        self.assertEqual(meshes["split"][0], meshes["as-is"][0])
        self.assertEqual([face[0] for face in meshes["split"][1]], [face[0] for face in meshes["as-is"][1]])
        self.assertEqual({paint for _, paint, _ in meshes["as-is"][1]}, {0, 1})
        # The railing's four sides; its top and bottom, level, stay.
        moved = [face for face in meshes["split"][1] if face[1] == 2]
        self.assertEqual((len(moved), {top for _, _, top in moved}), (8, {100}))
        self.assertEqual(len([face for face in meshes["split"][1] if face[1] == 1]), 16)

    def test_an_enum_with_a_pack_stays_in_it(self):
        """Made again without `--pack`: the Swift file must not get meshes
        the pack would hide."""
        glb, out = self.path("house.glb"), self.path("Map3DHouseMesh.swift")
        arguments = ["tools/train-models/glb_to_swift.py", "--materials", ",".join(MATERIALS), "--out", out]
        write_glb(glb, [("body", "wall", box((-4, 0, -3), (4, 5, 3)))])
        self.run_tool(*arguments, "--pack", glb)
        before = meshpack.load_mesh_file(out)
        write_glb(glb, [("body", "roof", box((-4, 0, -3), (4, 7, 3)))])
        self.run_tool(*arguments, glb)
        self.assertShell(out)
        self.assertNotEqual(meshpack.load_mesh_file(out), before)

    def test_a_station_keeps_the_order_of_its_groups(self):
        glb, out = self.path("station.glb"), self.path("Map3DStationMesh.swift")
        names = ["GL|roof|wall", "B1|plat|roof", "1F|col|wall", "B2|slab|roof"]
        write_glb(glb, [(name, name.split("|")[2], box((k, 0, 0), (k + 1, 2, 3))) for k, name in enumerate(names)])
        script = "tools/landmarks/storey_glb_to_swift.py"
        arguments = [script, "--enum", "Map3DStationMesh", "--out", out, glb]
        self.run_tool(*arguments)
        want = meshpack.load_mesh_file(out)
        self.assertEqual(list(want), names)
        before = self.path("before.bin")
        self.run_tool("Android/cutaway/pack_station_mesh.py", out, before)
        self.run_tool(*arguments, "--pack")
        self.run_tool(*arguments, "--check")
        self.assertEqual(re.findall(r'\("([^"]+)", 8, 12\),', self.assertShell(out)), names)
        self.assertEqual(meshpack.load_mesh_file(out), want)
        self.assertNotEqual(list(meshpack.load_mesh_file(out)), names, "a pack that kept the order would test nothing")
        after = self.path("after.bin")
        self.run_tool("Android/cutaway/pack_station_mesh.py", out, after)
        self.assertEqual(read(after, "rb"), read(before, "rb"))

        write_glb(glb, [(names[0], "wall", box((0, 0, 0), (1, 2, 4)))])
        check = subprocess.run([sys.executable, "-I", os.path.join(ROOT, script), *arguments[1:], "--check"], capture_output=True, text=True)
        self.assertIn("is not what the GLBs make", check.stderr)

    def test_nothing_the_enum_offers_is_lost(self):
        source = ('// A header.\n\npublic enum Map3DAMesh {\n    public static let encoded: [String: String] = ["a": "AQ=="]\n'
                  '    public static let places: [(String, Float)] = [("a", 1)]\n}\n')
        path = self.path("Map3DAMesh.swift")
        with self.assertRaisesRegex(meshpack.MeshPackError, "places would be lost"):
            meshpack.write_mesh_source(path, source, pack=True)
        self.assertEqual(os.listdir(self.folder), [])
        with contextlib.redirect_stdout(io.StringIO()):
            meshpack.write_mesh_source(path, source, pack=True, members='    public static let places: [(String, Float)] = [("a", 1)]')
        self.assertIn('[("a", 1)]', self.assertShell(path))
        self.assertEqual(meshpack.load_mesh_file(path), {"a": b"\1"})

    def test_a_mesh_that_is_a_constant(self):
        path = self.path("Map3DAMesh.swift")
        source = 'public enum Map3DAMesh {\n    public static let farStand = """\n        AQ==\n        """\n}\n'
        with contextlib.redirect_stdout(io.StringIO()):
            meshpack.write_mesh_source(path, source, pack=True, members=meshpack.constants("farStand"))
        self.assertIn("static var farStand: String", self.assertShell(path))
        self.assertEqual(meshpack.load_mesh_file(path), {"farStand": b"\1"})

    def test_move(self):
        path = self.path("Map3DBicycleMesh.swift")
        want = meshpack.load_mesh_enum(ROOT, "Map3DBicycleMesh")
        if not os.path.exists(meshpack.pack_path(os.path.join(MESHES, "Map3DBicycleMesh.swift"))):
            shutil.copy(os.path.join(MESHES, "Map3DBicycleMesh.swift"), path)
            self.run_tool("tools/meshpack/meshpack.py", "move", path)
            self.assertShell(path)
            self.assertEqual(meshpack.load_mesh_file(path), want)


class ReaderTests(Case):
    """Each reader on the repository's own meshes, once as they are and once
    from packs."""

    def moved(self, *enums):
        """A `Sources/Map3DMeshData` under the test's folder with `enums` in
        packs, whichever way the repository has them."""
        folder = self.path(meshpack.MESH_DATA)
        os.makedirs(os.path.join(folder, "Packs"), exist_ok=True)
        for enum in enums:
            meshes = meshpack.load_mesh_enum(ROOT, enum)
            meshpack.write_pack(os.path.join(folder, "Packs", enum + ".m3mp"), meshes)
            with open(os.path.join(folder, enum + ".swift"), "w", encoding="utf-8") as file:
                file.write(f"public enum {enum}: Map3DPackedMeshes {{}}\n")
        return folder

    def test_android_street_vehicles(self):
        names = [f"Map3D{name}Mesh" for name in ("TaiwanCars", "JapanCars", "HongKongVehicles", "Scooter", "StreetVehiclesWaveB1")]
        moved = self.moved(*names)
        buses = os.path.join(ROOT, "Android", "street", "buses.bin")
        for folder, out in ((MESHES, "as-is.bin"), (moved, "moved.bin")):
            self.run_tool("Android/street/pack_street_vehicles.py", folder, buses, self.path(out))
        self.assertEqual(read(self.path("moved.bin"), "rb"), read(self.path("as-is.bin"), "rb"))

    def test_android_sleigh(self):
        moved = self.moved("Map3DReindeerMesh")
        for folder, out in ((MESHES, "as-is.bin"), (moved, "moved.bin")):
            self.run_tool("Android/sleigh/pack_sleigh_mesh.py", os.path.join(folder, "Map3DReindeerMesh.swift"), self.path(out))
        self.assertEqual(read(self.path("moved.bin"), "rb"), read(self.path("as-is.bin"), "rb"))
        self.assertEqual(read(self.path("moved.bin"), "rb"), meshpack.load_mesh_enum(ROOT, "Map3DReindeerMesh")["santa-sleigh-single"])

    def test_android_station(self):
        """The repository's own station, its order as the tool that makes it
        keeps it."""
        enum = "Map3DMinquanWestMesh"
        source = os.path.join(MESHES, enum + ".swift")
        self.run_tool("Android/cutaway/pack_station_mesh.py", source, self.path("as-is.bin"))
        data = read(self.path("as-is.bin"), "rb")
        magic, version, count = struct.unpack_from("<4sHH", data)
        self.assertEqual((magic, version), (b"SCUT", 1))
        order, meshes, at = [], {}, 8
        for _ in range(count):
            name = data[at + 1:at + 1 + data[at]].decode()
            at += 1 + data[at]
            length = struct.unpack_from("<I", data, at)[0]
            mesh = meshes[name] = data[at + 4:at + 4 + length]
            at += 4 + length
            points = struct.unpack_from("<H", mesh)[0]
            order.append((name, points, struct.unpack_from("<H", mesh, 2 + 6 * points)[0]))
        self.assertEqual(at, len(data))
        self.assertEqual(meshes, meshpack.load_mesh_enum(ROOT, enum))

        shell = os.path.join(self.moved(enum), enum + ".swift")
        refused = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "Android/cutaway/pack_station_mesh.py"), shell,
                                  self.path("no.bin")], capture_output=True, text=True)
        self.assertIn("does not name the groups", refused.stderr)
        members = tool("tools/landmarks/storey_glb_to_swift.py").packed_members(order)
        with open(shell, "w", encoding="utf-8") as file:
            file.write(meshpack.packed_shell(f"public enum {enum} {{ static let groups = 0 }}", enum, members))
        self.run_tool("Android/cutaway/pack_station_mesh.py", shell, self.path("moved.bin"))
        self.assertEqual(read(self.path("moved.bin"), "rb"), data)

    def test_the_wheels_far_stand(self):
        moved = self.moved("Map3DOceanParkWheelMesh")
        for folder, out in ((MESHES, "as-is"), (moved, "moved")):
            os.makedirs(self.path(out))
            self.run_tool("tools/landmarks/ocean_park_wheel_far.py", os.path.join(folder, "Map3DOceanParkWheelMesh.swift"),
                          self.path(out, "Map3DOceanParkWheelFarMesh.swift"))
        self.assertEqual(read(self.path("moved", "Map3DOceanParkWheelFarMesh.swift")), read(self.path("as-is", "Map3DOceanParkWheelFarMesh.swift")))

    def test_the_depot_kit(self):
        check = tool("tools/rail-depots/depot_kit_check.py")
        as_is = check.game_sheds()
        self.moved("Map3DRealDepotKitMesh")
        check.ROOT = self.folder
        self.assertEqual(check.game_sheds(), as_is)
        self.assertEqual(len(as_is), 2)

    def test_a_landmark_by_its_name(self):
        audit = tool("tools/jp-plateau/audit_lod1_footprints.py")
        moved = self.moved("Map3DFukuokaTowerMesh")
        os.makedirs(self.path("Sources", "GamePresentation"))
        shutil.copy(os.path.join(ROOT, "Sources", "GamePresentation", "Map3DFukuokaTower.swift"), self.path("Sources", "GamePresentation"))
        self.assertEqual(audit.landmark("fukuoka-tower", self.folder), audit.landmark("fukuoka-tower"))
        self.assertTrue(os.path.exists(os.path.join(moved, "Packs", "Map3DFukuokaTowerMesh.m3mp")))
        with self.assertRaises(KeyError):
            audit.landmark("no-such-landmark", self.folder)

    def test_the_style_audit_counts_the_same_meshes(self):
        audit = tool("tools/landmark-survey/style_audit.py")
        moved = self.moved("Map3DBicycleMesh", "Map3DScooterMesh")
        found = audit.mesh_data_meshes(audit.Path(moved))
        plain = [mesh for mesh in audit.mesh_data_meshes(audit.Path(MESHES)) if mesh["file"] in ("Map3DBicycleMesh.swift", "Map3DScooterMesh.swift")]
        self.assertEqual(found, plain)
        self.assertTrue(found)


if __name__ == "__main__":
    unittest.main()
