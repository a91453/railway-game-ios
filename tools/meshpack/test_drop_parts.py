"""Decision 2396: `tools/landmarks/drop_parts.py` takes the parts of a
landmark's models inside an outline out of its mesh file, and leaves every
other vertex and triangle as it was. Standard library only."""
import os
import struct
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "tools", "landmarks"))
import glb_to_swift  # noqa: E402
import meshpack  # noqa: E402

TOOL = os.path.join(ROOT, "tools", "landmarks", "drop_parts.py")


def model(*squares):
    """Flat 2 m squares, each a part: its middle (metres) and its material."""
    points, triangles = [], []
    for east, north, paint in squares:
        first = len(points)
        points += [(int((east + x) * 100), int((north + y) * 100), 300) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        triangles += [(first, first + 1, first + 2, paint), (first, first + 2, first + 3, paint)]
    return (struct.pack("<H", len(points)) + b"".join(struct.pack("<hhH", *p) for p in points)
            + struct.pack("<H", len(triangles)) + b"".join(struct.pack("<HHHB", *t) for t in triangles))


class DropPartsTests(unittest.TestCase):
    INSIDE = "10,-5;20,-5;20,5;10,5"

    def run_tool(self, path, inside):
        return subprocess.run([sys.executable, "-I", TOOL, path, f"--inside={inside}", "--what", "the hall", "--pack"],
                              capture_output=True, text=True)

    def test_the_parts_inside_go_and_the_rest_stays(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "Map3DTestMesh.swift")
            near = model((-15, 0, 0), (15, 0, 1), (0, 0, 0), (12, 3, 0))
            far = model((-15, 0, 0), (15, 0, 1))
            text = glb_to_swift.mesh_file("Map3DTestMesh", ["wall", "roof"], "the studio's test", [("test", near, 16, 8), ("test-far", far, 8, 4)])
            with open(path, "w", encoding="utf-8") as file:
                file.write(text)
            done = self.run_tool(path, self.INSIDE)
            self.assertEqual(done.returncode, 0, done.stderr)
            models = meshpack.load_mesh_file(path)
            self.assertEqual(models, {"test": model((-15, 0, 0), (0, 0, 0)), "test-far": model((-15, 0, 0))})
            with open(path, encoding="utf-8") as file:
                self.assertIn("without the hall (drop_parts.py)", file.read())
            # A second run finds nothing, and writes nothing.
            again = self.run_tool(path, self.INSIDE)
            self.assertNotEqual(again.returncode, 0)
            self.assertIn("no part inside the outline", again.stderr)
            self.assertEqual(meshpack.load_mesh_file(path), models)


if __name__ == "__main__":
    unittest.main()
