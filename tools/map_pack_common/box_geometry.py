"""Boxes and places in degrees, for every region's map pack tools (moved out
of `tools/kansai-map/kansai_geometry.py`, decision 1839, which still gives
them by the same names). Standard library only.

A box is `{"north", "south", "west", "east"}`; a point is (longitude,
latitude), as GeoJSON's.
"""
# Ten-millionths of a degree, GameCore's `GeoAnchor` (decision 1245).
E7 = 10_000_000


def inside(extent, point, margin=0.0):
    """Whether (lon, lat) `point` is in the box, `margin` degrees or more
    from each of its edges."""
    return (extent["south"] + margin <= point[1] <= extent["north"] - margin
            and extent["west"] + margin <= point[0] <= extent["east"] - margin)


def clip_segment(a, b, extent):
    """The part of the segment from (lon, lat) `a` to `b` inside the box
    (Liang-Barsky), as its two ends; `None` when none of it is."""
    t0, t1 = 0.0, 1.0
    dx, dy = b[0] - a[0], b[1] - a[1]
    for p, q in ((-dx, a[0] - extent["west"]), (dx, extent["east"] - a[0]), (-dy, a[1] - extent["south"]), (dy, extent["north"] - a[1])):
        if p == 0:
            if q < 0:
                return None
            continue
        t = q / p
        if p < 0:
            t0 = max(t0, t)
        else:
            t1 = min(t1, t)
        if t0 > t1:
            return None
    return (a[0] + t0 * dx, a[1] + t0 * dy), (a[0] + t1 * dx, a[1] + t1 * dy)


def e7(degrees):
    """Degrees as GameCore's `GeoAnchor` holds them."""
    return int(round(degrees * E7))


def degrees(value_e7):
    return value_e7 / E7
