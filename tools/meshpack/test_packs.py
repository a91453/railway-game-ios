"""The packs the game carries (Sources/Map3DMeshData/Packs), each beside the
Swift file that names it (decision 2372)."""
import os
import re
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import meshpack  # noqa: E402

FOLDER = os.path.join(ROOT, meshpack.MESH_DATA)
PACKS = os.path.join(FOLDER, "Packs")


class PackTests(unittest.TestCase):
    def setUp(self):
        self.packs = sorted(name for name in os.listdir(PACKS) if name != ".gitkeep")

    def test_only_packs_are_there(self):
        """The whole folder is copied into the app."""
        self.assertEqual([name for name in self.packs if not re.fullmatch(r"Map3D\w+\.m3mp", name)], [])

    def test_each_is_what_the_writer_writes(self):
        for name in self.packs:
            with self.subTest(name), open(os.path.join(PACKS, name), "rb") as file:
                meshes = meshpack.read_pack(file.name)
                self.assertTrue(meshes)
                self.assertEqual(file.read(), meshpack.pack_bytes(meshes))

    def test_its_swift_file_names_it_and_keeps_no_mesh(self):
        """With meshes in both, the game would draw one copy and the tools
        read the other: the mesh writers still write Swift files, so
        writing a moved model again must be followed by packing it."""
        for name in self.packs:
            enum = name[:-len(".m3mp")]
            with self.subTest(enum), open(os.path.join(FOLDER, enum + ".swift"), encoding="utf-8") as file:
                source = file.read()
                self.assertIn(f"public enum {enum}: Map3DPackedMeshes {{", source)
                with self.assertRaisesRegex(meshpack.MeshPackError, "no mesh in it",
                                            msg=f"{enum}.swift holds meshes beside its pack"):
                    meshpack.parse_swift_meshes(source)

    def test_every_enum_read_from_a_pack_has_one(self):
        for file in sorted(os.listdir(FOLDER)):
            if file.endswith(".swift") and file != "Map3DMeshPack.swift":
                with open(os.path.join(FOLDER, file), encoding="utf-8") as source:
                    if ": Map3DPackedMeshes" in source.read():
                        self.assertIn(file[:-len("swift")] + "m3mp", self.packs)


if __name__ == "__main__":
    unittest.main()
