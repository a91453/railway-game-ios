import unittest

import numpy as np

from port_check import _off_sidewalls


class NoseFilterTest(unittest.TestCase):
    def test_flat_front_spans_both_sidewalls(self):
        triangles = np.array([
            [[5, 2, -1], [5, 2, 1], [5, 3, 1]],
            [[4, 2, 1], [5, 2, 1], [5, 3, 1]],
            [[4, 2, -1], [5, 2, -1], [5, 3, -1]],
        ])
        np.testing.assert_array_equal(_off_sidewalls(triangles, 0.99), [True, False, False])


if __name__ == "__main__":
    unittest.main()
