"""M3MP v1 (decision 2367): the format, its checks and the two sources of a
mesh enum. Standard library only:

    python3 -I -m unittest discover -s tools/meshpack -p 'test_*.py'
"""
import base64
import contextlib
import hashlib
import io
import os
import re
import struct
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import meshpack  # noqa: E402

FIXTURE = os.path.join(HERE, "fixtures", "interop-v1.m3mp")
# Two names FNV-1a 64 gives the same hash, 0.
COLLIDING = ["!0IC=VloaY", "QvXtM>@Fp%"]
# What the fixture holds; Map3DMeshPackTests.swift expects the same.
INTEROP = {
    "bicycle": bytes(range(256)),
    "bicycle-far": bytes(range(256)),
    COLLIDING[0]: b"first of two",
    COLLIDING[1]: b"second",
    "車站": "臺北".encode("utf-8"),
    "empty": b"",
}
# Real meshes in the three shapes the mesh writers use: dictionaries, a list
# of tuples and constants of their own.
REAL = ["Map3DBicycleMesh", "Map3DBanyanTreeMesh", "Map3DSceneryPropsMesh",
        "Map3DMinquanWestMesh", "Map3DCommuterFigureMesh", "Map3DStreetVehiclesWaveB1Mesh"]


class Case(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name

    def path(self, name="a.m3mp"):
        return os.path.join(self.folder, name)

    def written(self, contents):
        with open(self.path(), "wb") as file:
            file.write(contents)
        return self.path()


class FormatTests(Case):
    def test_known_checksums(self):
        self.assertEqual(meshpack.fnv1a64(b""), 0xCBF29CE484222325)
        self.assertEqual(meshpack.fnv1a64(b"a"), 0xAF63DC4C8601EC8C)
        self.assertEqual(meshpack.fnv1a64(b"foobar"), 0x85944171F73967E8)
        self.assertEqual([meshpack.fnv1a64(name.encode()) for name in COLLIDING], [0, 0])

    def test_the_layout_is_the_documented_one(self):
        data = meshpack.pack_bytes({"ab": b"123"})
        self.assertEqual(data[:4], b"M3MP")
        self.assertEqual(struct.unpack_from("<HHII", data, 4), (1, 80, 1, 0))
        self.assertEqual(struct.unpack_from("<QQQQ", data, 16), (80, 120, 128, 136))
        self.assertEqual(struct.unpack_from("<Q", data, 48)[0], meshpack.fnv1a64(data[80:128]))
        self.assertEqual(data[56:72], hashlib.sha256(data[128:]).digest()[:16])
        self.assertEqual(data[72:80], bytes(8))
        self.assertEqual(struct.unpack_from("<QIHBBQIIQ", data, 80),
                         (meshpack.fnv1a64(b"ab"), 0, 2, 0, 0, 128, 3, 3, meshpack.fnv1a64(b"123")))
        self.assertEqual(data[120:], b"ab" + bytes(6) + b"123" + bytes(5))

    def test_round_trip(self):
        meshpack.write_pack(self.path(), INTEROP)
        self.assertEqual(meshpack.read_pack(self.path()), INTEROP)
        self.assertEqual(os.listdir(self.folder), ["a.m3mp"], "no temporary file is left")

    def test_the_shared_fixture(self):
        """The writer still gives, byte for byte, the file the Swift reader's
        tests open. Rewrite it only when the format changes, and then as v2."""
        with open(FIXTURE, "rb") as file:
            self.assertEqual(file.read(), meshpack.pack_bytes(INTEROP))

    def test_order_of_the_dictionary_does_not_matter(self):
        backwards = dict(reversed(list(INTEROP.items())))
        self.assertEqual(meshpack.pack_bytes(backwards), meshpack.pack_bytes(INTEROP))

    def test_equal_contents_are_stored_once(self):
        entries = {f"m{i}": b"x" * 1000 for i in range(5)}
        once, each = meshpack.pack_bytes(entries), meshpack.pack_bytes(entries, dedup=False)
        self.assertEqual(len(each) - len(once), 4000)
        for data in (once, each):
            self.assertEqual(meshpack.read_pack(self.written(data)), entries)

    def test_colliding_names_are_ordered_by_their_bytes(self):
        for names in (COLLIDING, COLLIDING[::-1]):
            entries = {name: name.encode() for name in names}
            read = meshpack.read_pack(self.written(meshpack.pack_bytes(entries)))
            self.assertEqual(list(read), sorted(COLLIDING))
            self.assertEqual(read, entries)

    def test_empty_pack(self):
        data = meshpack.pack_bytes({})
        self.assertEqual(len(data), 80)
        self.assertEqual(meshpack.read_pack(self.written(data)), {})

    def test_name_lengths(self):
        longest = "n" * 65535
        self.assertEqual(meshpack.read_pack(self.written(meshpack.pack_bytes({longest: b"1"}))), {longest: b"1"})
        for name in ("", longest + "n"):
            with self.assertRaises(meshpack.MeshPackError):
                meshpack.pack_bytes({name: b"1"})

    def test_a_failed_write_leaves_the_old_file(self):
        meshpack.write_pack(self.path(), {"a": b"1"})
        with self.assertRaises(meshpack.MeshPackError):
            meshpack.write_pack(self.path(), {"": b"1"})
        self.assertEqual(meshpack.read_pack(self.path()), {"a": b"1"})


class DamageTests(Case):
    def test_every_truncation_is_refused(self):
        data = meshpack.pack_bytes(INTEROP)
        for length in range(len(data)):
            with self.assertRaises(meshpack.MeshPackError, msg=f"{length} bytes"):
                meshpack.read_pack(self.written(data[:length]))
        with self.assertRaises(meshpack.MeshPackError):
            meshpack.read_pack(self.written(data + bytes(8)))

    def test_every_changed_byte_is_refused(self):
        data = meshpack.pack_bytes(INTEROP)
        for position in range(len(data)):
            damaged = bytearray(data)
            damaged[position] ^= 0x41
            with self.assertRaises(meshpack.MeshPackError, msg=f"byte {position}"):
                meshpack.read_pack(self.written(bytes(damaged)))

    def test_without_verify_only_the_payload_goes_unchecked(self):
        damaged = bytearray(meshpack.pack_bytes({"a": b"12345678"}))
        damaged[-1] ^= 1
        path = self.written(bytes(damaged))
        self.assertEqual(meshpack.read_pack(path, verify=False), {"a": b"12345679"})
        with self.assertRaises(meshpack.MeshPackError):
            meshpack.read_pack(path)


class SourceTests(Case):
    def swift_file(self, name):
        """The enum's Swift file with its meshes in it: the repository's, or,
        once they are in a pack, one written from the pack as it was before."""
        path = os.path.join(ROOT, meshpack.MESH_DATA, name + ".swift")
        if not os.path.exists(meshpack.pack_path(path)):
            return path
        shape = {"Map3DMinquanWestMesh": '        ("{}", """\n{}\n        """),\n',
                 "Map3DCommuterFigureMesh": '    public static let {} = """\n{}\n        """\n'}.get(
                     name, '        "{}": """\n{}\n        """,\n')
        path = self.path(name + ".swift")
        with open(path, "w", encoding="utf-8") as file:
            file.write(f"public enum {name} {{\n")
            for mesh, raw in meshpack.load_mesh_enum(ROOT, name).items():
                text = base64.b64encode(raw).decode()
                file.write(shape.format(mesh, "\n".join("        " + text[i:i + 100] for i in range(0, len(text), 100))))
            file.write("}\n")
        return path

    def decoded_apart(self, path):
        """The file's meshes read a second way: every run of Base64 text."""
        with open(path, encoding="utf-8") as file:
            # With its space: a line of Base64 may begin with two slashes.
            source = re.sub(r"^\s*// .*$", "", file.read(), flags=re.MULTILINE)
        blocks = re.findall(r'"""\n(.*?)"""', source, re.DOTALL)
        lines = re.findall(r'": "([A-Za-z0-9+/=]+)"', source)
        return sorted(base64.b64decode("".join(text.split())) for text in blocks + lines)

    def test_real_meshes_survive_the_pack_bit_for_bit(self):
        packs = os.path.join(self.folder, meshpack.MESH_DATA, "Packs")
        os.makedirs(packs)
        for name in REAL:
            with self.subTest(name):
                path = self.swift_file(name)
                from_swift = meshpack.load_mesh_file(path)
                self.assertEqual(from_swift, meshpack.load_mesh_enum(ROOT, name))
                self.assertEqual(sorted(from_swift.values()), self.decoded_apart(path))
                meshpack.write_pack(os.path.join(packs, name + ".m3mp"), from_swift)
                self.assertEqual(meshpack.load_mesh_enum(self.folder, name), from_swift)

    def test_every_mesh_file_can_be_read(self):
        folder = os.path.join(ROOT, meshpack.MESH_DATA)
        for file in sorted(os.listdir(folder)):
            if file.endswith(".swift") and file != "Map3DMeshPack.swift":
                with self.subTest(file):
                    self.assertTrue(meshpack.load_mesh_enum(ROOT, file[:-len(".swift")]))

    def test_names_by_the_way_they_are_held(self):
        source = '''
        // "not": "this",
        public enum A {
            /* nor "this" */
            static let far: String = """
                AQ==
                """
            static let table: [String: String] = ["a|b": "Ag==", "c": """
                Aw
                ==
                """]
            static let list: [(name: String, mesh: String)] = [("d", "BA=="), ("e", "BQ==")]
            static let places: [(String, Float)] = [("yellow", 1.5), ("blue", -2)]
        }
        '''.replace("far: String", "far")
        self.assertEqual(meshpack.parse_swift_meshes(source),
                         {"far": b"\1", "a|b": b"\2", "c": b"\3", "d": b"\4", "e": b"\5"})

    def test_what_cannot_be_read_is_refused(self):
        for source in ("enum A {}", 'let a = "not base64!"', 'let a = "AQ==\\n"', '["a": "AQ==", "a": "Ag=="]',
                       'f("AQ==")', 'let a = """\nAQ==', 'let a = #"""\nAQ==\n"""#'):
            with self.subTest(source), self.assertRaises(meshpack.MeshPackError):
                meshpack.parse_swift_meshes(source)
        for name in ("", "../Packs/A", "A.m3mp"):
            with self.subTest(name), self.assertRaises(meshpack.MeshPackError):
                meshpack.load_mesh_enum(ROOT, name)

    def test_command_line(self):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            self.assertEqual(meshpack.main(["pack", "--out", self.folder, "Map3DBicycleMesh"]), 0)
            self.assertEqual(meshpack.main(["list", self.path("Map3DBicycleMesh.m3mp")]), 0)
            self.assertEqual(meshpack.main(["pack", "--out", self.folder, "NoSuchMesh"]), 1)
        self.assertRegex(out.getvalue(), r"(?m)^ +\d+  bicycle$")
        self.assertIn("NoSuchMesh", err.getvalue())


if __name__ == "__main__":
    unittest.main()
