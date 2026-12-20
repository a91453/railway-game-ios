#!/usr/bin/env python3
"""The railway ways and railway land of a whole OpenStreetMap extract that
touch a box, one a line: id, length in metres, the tags that tell a yard
track from a main track, and both ends. Decision 1675 measured the Hanshin
Main Line's Ishiyagawa Depot with it (README.md).

    python3 -I tools/rail-depots/yard_ways.py kansai.pbf 34.7095 135.2425 34.7140 135.2510

The box is south, west, north, east. Needs pyosmium (`pip install osmium`,
BSD 2-Clause; decision 93). The data is OpenStreetMap's, ODbL 1.0.
"""
import math
import sys

KEPT = ("railway", "service", "name", "operator", "landuse", "bridge", "tunnel", "layer", "gauge", "usage")


def length(points):
    """Metres along `points`, (latitude, longitude) pairs."""
    total = 0.0
    for a, b in zip(points, points[1:]):
        total += math.hypot((b[0] - a[0]) * 111_320, (b[1] - a[1]) * 111_320 * math.cos(math.radians(a[0])))
    return total


def touches(points, south, west, north, east):
    return any(south <= latitude <= north and west <= longitude <= east for latitude, longitude in points)


def main(argv):
    if len(argv) != 6:
        print(__doc__, file=sys.stderr)
        return 2
    import osmium

    south, west, north, east = map(float, argv[2:6])
    found = []

    class Ways(osmium.SimpleHandler):
        def way(self, way):
            tags = dict(way.tags)
            if "railway" not in tags and tags.get("landuse") != "railway":
                return
            try:
                points = [(node.lat, node.lon) for node in way.nodes]
            except osmium.InvalidLocationError:
                return
            if touches(points, south, west, north, east):
                found.append((way.id, tags, points))

    Ways().apply_file(argv[1], locations=True)
    for way, tags, points in sorted(found, key=lambda row: row[0]):
        kept = {key: tags[key] for key in KEPT if key in tags}
        print(way, round(length(points)), kept,
              "%.6f,%.6f -> %.6f,%.6f" % (points[0][0], points[0][1], points[-1][0], points[-1][1]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
