#!/usr/bin/env python3
"""Lengths, bearings and places along a line, for the Kansai tools
(decision 1257). Standard library only: the checks and the tests read
the staged files with it, without pyosmium.

Points are (longitude, latitude) in degrees, as GeoJSON's and
`tools/fukuoka-map/build_fukuoka_rail.py`'s; lengths are metres on the
same sphere as that tool's `metres`.
"""
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "map_pack_common"))
from box_geometry import E7, clip_segment, degrees, e7, inside  # noqa: E402,F401  (every region's, decision 1839)

EARTH_RADIUS_M = 6371008.8


def metres(a, b):
    """Between two (lon, lat) points."""
    dlon, dlat = math.radians(b[0] - a[0]), math.radians(b[1] - a[1])
    h = math.sin(dlat / 2) ** 2 + math.cos(math.radians(a[1])) * math.cos(math.radians(b[1])) * math.sin(dlon / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(h))


def along(points):
    """The length of the line up to each of its points."""
    out = [0.0]
    for a, b in zip(points, points[1:]):
        out.append(out[-1] + metres(a, b))
    return out


def length(points):
    return along(points)[-1]


def bearing(a, b):
    """Which way `b` lies from `a`, in degrees clockwise from north,
    `0 <= bearing < 360`."""
    lat1, lat2 = math.radians(a[1]), math.radians(b[1])
    dlon = math.radians(b[0] - a[0])
    x = math.sin(dlon) * math.cos(lat2)
    y = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(dlon)
    return math.degrees(math.atan2(x, y)) % 360


def turn(a, b):
    """How far apart two bearings are, `0 ... 180`."""
    d = abs(a - b) % 360
    return 360 - d if d > 180 else d


def _flat(origin, p):
    """`p` in metres east and north of `origin` (near it)."""
    k = math.radians(1) * EARTH_RADIUS_M
    return ((p[0] - origin[0]) * k * math.cos(math.radians(origin[1])), (p[1] - origin[1]) * k)


def project(points, p):
    """The place on the line nearest `p`: how far along the line it is
    and how far from `p`, in metres, the segment it is on (the index of
    the segment's first point) and the place itself."""
    reach = along(points)
    best = None
    for i, (a, b) in enumerate(zip(points, points[1:])):
        bx, by = _flat(a, b)
        px, py = _flat(a, p)
        span = bx * bx + by * by
        t = 0.0 if span == 0 else max(0.0, min(1.0, (px * bx + py * by) / span))
        at = (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))
        off = metres(at, p)
        if best is None or off < best["offset"]:
            best = {"along": reach[i] + t * (reach[i + 1] - reach[i]), "offset": off, "segment": i, "at": at}
    if best is None:
        raise ValueError("a line has two points or more")
    return best


def point_at(points, d, reach=None):
    """The place `d` metres along the line (its ends beyond them)."""
    reach = reach or along(points)
    if d <= 0:
        return tuple(points[0])
    if d >= reach[-1]:
        return tuple(points[-1])
    for i in range(len(points) - 1):
        if reach[i + 1] >= d:
            t = (d - reach[i]) / ((reach[i + 1] - reach[i]) or 1)
            a, b = points[i], points[i + 1]
            return (a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))
    return tuple(points[-1])


def heading_at(points, d, chord=400.0):
    """Which way the line runs `d` metres along it: the bearing over
    `chord` metres round the place (less at the line's ends)."""
    reach = along(points)
    a = point_at(points, max(0.0, d - chord / 2), reach)
    b = point_at(points, min(reach[-1], d + chord / 2), reach)
    return bearing(a, b)
