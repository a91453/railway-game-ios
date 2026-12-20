"""Build deterministic v1 POI triples from local OSM data (ODbL)."""
import argparse
import json
import math
from pathlib import Path

COMMERCIAL = set("高雄港 基隆港 台中港 台北港 花蓮港".split())
FISHING = set("""東港漁港 八斗子漁港 南方澳漁港 正濱漁港 安平漁港 興達漁港
淡水漁人碼頭 富基漁港 布袋漁港 東石漁港 梧棲漁港 成功漁港 富岡漁港
安平港 興達港 布袋港""".split())
AMENITIES = {"fuel": 2, "fire_station": 4, "police": 5, "post_office": 6,
             "library": 7, "townhall": 8}


def classify(tags):
    if not hasattr(tags, "get"):
        raise ValueError("expected OSM tags")
    names = {str(tags.get(key, "")).strip().replace("臺", "台")
             for key in ("name", "name:zh", "name:zh-Hant")}
    if (names & FISHING or any(name.endswith(("漁港", "遊艇港")) for name in names)
            or tags.get("leisure") == "marina"
            or tags.get("harbour") in ("fishing", "marina", "yes:fishing")
            or tags.get("seamark:harbour:category") in ("fishing", "marina")
            or tags.get("port") == "fishing"):
        return 1
    if names & COMMERCIAL:
        return 0
    if tags.get("tourism") == "camp_site":
        return 3
    return AMENITIES.get(tags.get("amenity"))


def coordinate(value, limit):
    if type(value) not in (float, int) or not -limit <= value <= limit:
        raise ValueError("invalid coordinate")
    return round(value * 100000)


def json_points(doc):
    if doc.get("type") == "FeatureCollection":
        features = doc["features"]
        if not isinstance(features, list):
            raise ValueError("expected features array")
        for feature in features:
            geometry = feature["geometry"]
            if feature["type"] != "Feature" or geometry["type"] != "Point":
                raise ValueError("expected GeoJSON Point feature")
            lon, lat = geometry["coordinates"]
            props = feature["properties"]
            yield lat, lon, classify(props.get("tags", props))
    else:
        if not isinstance(doc["elements"], list):
            raise ValueError("expected elements array")
        for item in doc["elements"]:
            if item["type"] not in ("node", "way", "relation"):
                raise ValueError("unknown element")
            point = item if item["type"] == "node" else item["center"]
            yield point["lat"], point["lon"], classify(item.get("tags", {}))


def pbf_points(path):
    import osmium

    processor = osmium.FileProcessor(str(path)).with_locations()
    for obj in processor.with_filter(osmium.filter.EmptyTagFilter()):
        if not (obj.is_node() or obj.is_way()):
            continue
        kind = classify(obj.tags)
        if kind is None:
            continue
        if obj.is_node():
            yield obj.location.lat, obj.location.lon, kind
        else:
            lats = [n.location.lat for n in obj.nodes]
            lons = [n.location.lon for n in obj.nodes]
            yield (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2, kind


def build(points):
    rows = set()
    for lat, lon, kind in points:
        key = coordinate(lat, 90), coordinate(lon, 180)
        if kind is not None:
            rows.add((*key, kind))
    rows -= {(lat, lon, 0) for lat, lon, kind in rows if kind == 1}
    return {"version": 1, "pois": [v for row in sorted(rows) for v in row]}


def selftest():
    tags = [{"name": "臺中港"}, {"leisure": "marina"}, {"amenity": "fuel"},
            {"tourism": "camp_site"}] + [{"amenity": a} for a in list(AMENITIES)[1:]]
    nodes = [dict(type="node", lat=24.123456, lon=120+i, tags=t) for i, t in enumerate(tags)]
    expected = [v for i in range(9) for v in (2412346, (120+i)*100000, i)]
    assert build(json_points({"elements": nodes[::-1] + nodes})) == {"version": 1, "pois": expected}
    assert all(classify({"name": name}) == 0 for name in COMMERCIAL)
    assert all(classify({"name": name, "harbour": "yes"}) == 1 for name in FISHING)
    assert classify({"name": "高雄港", "harbour": "fishing"}) == 1
    assert classify({"name": "小漁港", "name:zh": "基隆港"}) == 1
    assert classify({"name": "基隆港旁", "industrial": "port"}) is None
    feature = dict(type="Feature", geometry=dict(type="Point", coordinates=[121, 25]),
                   properties={"tags": {"name": "正濱漁港"}})
    harbor = list(json_points(dict(type="FeatureCollection", features=[feature])))
    way = dict(type="way", center=dict(lat=25, lon=121), tags={"name": "基隆港"})
    assert build(harbor + list(json_points({"elements": [way]})))["pois"] == [2500000, 12100000, 1]
    for bad in [None, True, "25", math.nan, math.inf, -91, 91]:
        try:
            build([(bad, 121, 0)])
        except ValueError:
            continue
        raise AssertionError(bad)
    for doc in [{}, {"elements": {}}, {"elements": [dict(nodes[0], lon=181)]},
                {"elements": [dict(nodes[0], tags=[])]}, {"elements": [{"type": "way"}]}]:
        try:
            build(json_points(doc))
        except (KeyError, ValueError):
            continue
        raise AssertionError(doc)
    print("POI selftest passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("input", type=Path, nargs="?")
    parser.add_argument("output", type=Path, nargs="?")
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if not args.input or not args.output or args.input.resolve() == args.output.resolve():
        parser.error("provide separate input and output files")
    try:
        points = (pbf_points(args.input) if args.input.suffix == ".pbf"
                  else json_points(json.loads(args.input.read_text(encoding="utf-8"))))
        args.output.write_text(json.dumps(build(points), separators=(",", ":")) + "\n", encoding="utf-8")
    except (AttributeError, ImportError, KeyError, OSError, RuntimeError, TypeError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
