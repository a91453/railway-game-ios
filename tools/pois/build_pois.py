"""Build deterministic v1 POI triples from local OSM data (ODbL)."""
import argparse
import json
import math
from pathlib import Path

COMMERCIAL = set("高雄港 基隆港 台中港 台北港 花蓮港 蘇澳港 安平港".split())
FISHING = set("""東港漁港 八斗子漁港 南方澳漁港 正濱漁港 安平漁港 興達漁港
淡水漁人碼頭 富基漁港 布袋漁港 東石漁港 梧棲漁港 成功漁港 富岡漁港
興達港""".split())
AMENITIES = {"fuel": 2, "fire_station": 4, "police": 5, "post_office": 6,
             "library": 7, "townhall": 8}
FERRY_TERMINAL, MARINA = 9, 10
NAME_KEYS = ("name", "name:zh", "name:zh-Hant", "name:zh-Hant-HK", "name:zh-Hant-TW",
             "name:ja", "name:en")
TRANSIT_RAILWAY = {"tram_stop", "station", "halt", "subway_entrance", "stop"}
FERRY_PIER_WORDS = ("碼頭", "pier", "ferry", "埠頭", "フェリー")
CONTAINER_WORDS = ("貨櫃", "コンテナ", "container terminal")
ROAD_USE = ("motorcar", "motor_vehicle", "hgv", "motorcycle")


def text(tags, key):
    value = tags.get(key)
    return "" if value is None else str(value).strip()


def split_semicolon(value):
    """OSM multi-value tags, for example cargo=container;roro."""
    if value is None:
        return set()
    return {part.strip().lower() for part in str(value).split(";") if part.strip()}


def names(tags):
    """Every name variant, 臺 folded to 台, plus the part before the first space
    of a bilingual name such as 香港仔避風塘 Aberdeen Typhoon Shelter."""
    result = set()
    for key in NAME_KEYS:
        name = text(tags, key).replace("臺", "台")
        if name:
            result.update((name, name.split()[0]))
    return result


def contains(labels, words):
    return any(word in label.lower() for label in labels for word in words)


def classify(tags):
    if not hasattr(tags, "get"):
        raise ValueError("expected OSM tags")
    amenity = text(tags, "amenity")
    if amenity == "post_office" and "post_partner" in (text(tags, "post_office"),
                                                       text(tags, "post_office:type")):
        return None
    transit = (text(tags, "highway") == "bus_stop" or tags.get("public_transport") is not None
               or text(tags, "railway") in TRANSIT_RAILWAY)
    every = names(tags)
    # Name rules never apply to stops: a bus stop called 東港漁港 is not a harbour.
    labels = set() if transit else every
    seamark = split_semicolon(tags.get("seamark:harbour:category"))
    harbour = text(tags, "harbour")
    if (amenity == "ferry_terminal" or seamark & {"ferry", "passenger"}
            or text(tags, "man_made") == "pier" and (
                text(tags, "ferry") not in ("", "no")
                or text(tags, "building") == "transportation" and contains(every, FERRY_PIER_WORDS))):
        return FERRY_TERMINAL
    if (labels & FISHING or any(label.endswith(("漁港", "避風塘")) for label in labels)
            or harbour in ("fishing", "yes:fishing") or "fishing" in seamark
            or text(tags, "port") == "fishing"):
        return 1
    if (text(tags, "leisure") == "marina" or harbour == "marina" or "marina" in seamark
            or any(label.endswith(("遊艇港", "ヨットハーバー")) for label in labels)):
        return MARINA
    port_area = "port" in (text(tags, "industrial"), text(tags, "landuse"))
    if (labels & COMMERCIAL or "container" in seamark
            or port_area and ("container" in split_semicolon(tags.get("cargo"))
                              or contains(labels, CONTAINER_WORDS))):
        return 0
    if text(tags, "tourism") == "camp_site":
        return 3
    if (amenity == "fuel" and text(tags, "waterway") == "fuel"
            and not any(text(tags, key) in ("yes", "designated") for key in ROAD_USE)):
        return None
    return AMENITIES.get(amenity)


def coordinate(value, limit):
    if type(value) not in (float, int) or not -limit <= value <= limit:
        raise ValueError("invalid coordinate")
    return round(value * 100000)


def check_extent(extent):
    """(south, north, west, east) in degrees, inclusive. No antimeridian wrap."""
    if not isinstance(extent, (tuple, list)) or len(extent) != 4:
        raise ValueError("extent needs south, north, west, east")
    south, north, west, east = extent
    for value, limit in ((south, 90), (north, 90), (west, 180), (east, 180)):
        coordinate(value, limit)
    if south > north or west > east:
        raise ValueError("extent bounds out of order")
    return tuple(extent)


def parse_extent(value):
    try:
        parts = tuple(float(part) for part in value.split(","))
    except ValueError:
        raise argparse.ArgumentTypeError("extent needs S,N,W,E numbers") from None
    try:
        return check_extent(parts)
    except ValueError as error:
        raise argparse.ArgumentTypeError(str(error)) from None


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


def box_center(locations):
    """Bounding-box midpoint of (lat, lon) pairs; can lie outside a concave outline."""
    lats, lons = zip(*locations)
    return (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2


def pbf_points(path):
    import osmium

    processor = osmium.FileProcessor(str(path)).with_locations()
    # Multipolygon relations arrive as assembled areas where pyosmium offers them.
    # Areas built from closed ways repeat the way itself and are skipped.
    areas = hasattr(processor, "with_areas")
    if areas:
        processor = processor.with_areas()
    for obj in processor.with_filter(osmium.filter.EmptyTagFilter()):
        if obj.is_node():
            kind = classify(obj.tags)
            if kind is not None:
                yield obj.location.lat, obj.location.lon, kind
        elif obj.is_way():
            kind = classify(obj.tags)
            if kind is not None:
                yield (*box_center([(n.location.lat, n.location.lon) for n in obj.nodes]), kind)
        elif areas and obj.is_area() and not obj.from_way():
            kind = classify(obj.tags)
            outer = [(n.lat, n.lon) for ring in obj.outer_rings() for n in ring]
            if kind is not None and outer:
                yield (*box_center(outer), kind)


def build(points, extent=None):
    bounds = None if extent is None else check_extent(extent)
    rows = set()
    for lat, lon, kind in points:
        key = coordinate(lat, 90), coordinate(lon, 180)
        if kind is None:
            continue
        if bounds and not (bounds[0] <= lat <= bounds[1] and bounds[2] <= lon <= bounds[3]):
            continue
        rows.add((*key, kind))
    rows -= {(lat, lon, 0) for lat, lon, kind in rows if kind == 1}
    return {"version": 1, "pois": [v for row in sorted(rows) for v in row]}


def expect_error(action, errors, case):
    try:
        action()
    except errors:
        return
    raise AssertionError(case)


def selftest():
    # One tag set per kind 0..10, index equals kind.
    tags = [{"name": "臺中港"}, {"harbour": "fishing"}, {"amenity": "fuel"},
            {"tourism": "camp_site"}] + [{"amenity": a} for a in list(AMENITIES)[1:]] + [
            {"amenity": "ferry_terminal"}, {"leisure": "marina"}]
    nodes = [dict(type="node", lat=24.123456, lon=120+i, tags=t) for i, t in enumerate(tags)]
    expected = [v for i in range(11) for v in (2412346, (120+i)*100000, i)]
    assert build(json_points({"elements": nodes[::-1] + nodes})) == {"version": 1, "pois": expected}
    # Taiwan's seven international commercial ports; 安平港 and 布袋港 left the fishing list.
    assert COMMERCIAL == set("高雄港 基隆港 台中港 台北港 花蓮港 蘇澳港 安平港".split())
    assert not {"安平港", "布袋港"} & FISHING and {"安平漁港", "布袋漁港", "興達港"} <= FISHING
    assert all(classify({"name": name}) == 0 for name in COMMERCIAL)
    assert all(classify({"name": name, "harbour": "yes"}) == 1 for name in FISHING)
    assert classify({"name": "臺灣蘇澳港"}) is None and classify({"name": "蘇澳港"}) == 0
    assert classify({"name": "布袋港"}) is None
    assert classify({"name": "高雄港", "harbour": "fishing"}) == 1
    assert classify({"name": "小漁港", "name:zh": "基隆港"}) == 1
    assert classify({"name": "基隆港旁", "industrial": "port"}) is None
    # Marinas are their own kind now (were 1): tags, seamark lists and name suffixes.
    for marina in [{"harbour": "marina"}, {"seamark:harbour:category": "marina;yacht"},
                   {"name": "後壁湖遊艇港"}, {"name:ja": "小戸ヨットハーバー"}]:
        assert classify(marina) == MARINA, marina
    assert classify({"leisure": "marina", "name": "東港漁港"}) == 1
    # Ferry terminals: amenity, seamark lists and Hong Kong style piers.
    for ferry in [{"seamark:harbour:category": "passenger"},
                  {"seamark:harbour:category": "fishing; Ferry"},
                  {"man_made": "pier", "ferry": "yes"},
                  {"man_made": "pier", "building": "transportation", "name": "中環碼頭 Central Piers"},
                  {"man_made": "pier", "building": "transportation", "name:ja": "博多ふ頭フェリー"},
                  {"amenity": "ferry_terminal", "public_transport": "station", "name": "東港漁港"}]:
        assert classify(ferry) == FERRY_TERMINAL, ferry
    for pier in [{"man_made": "pier", "ferry": "no"}, {"man_made": "pier", "name": "Pier 7"},
                 {"man_made": "pier", "building": "transportation", "name": "Sun Deck"}]:
        assert classify(pier) is None, pier
    # Overseas container terminals need cargo, seamark or a container name.
    for port in [{"industrial": "port", "cargo": "container"},
                 {"landuse": "port", "cargo": "bulk; Container;roro"},
                 {"seamark:harbour:category": "container"},
                 {"industrial": "port", "name": "葵青貨櫃碼頭 Kwai Tsing Container Terminals"},
                 {"landuse": "port", "name:ja": "夢洲コンテナターミナル"}]:
        assert classify(port) == 0, port
    for port in [{"industrial": "port", "cargo": "bulk;roro"}, {"name": "Container Terminal 9"},
                 {"landuse": "port", "name": "Ocean Terminal"}]:
        assert classify(port) is None, port
    # Stops never take a harbour name rule.
    for stop in [{"highway": "bus_stop", "name": "東港漁港"},
                 {"public_transport": "platform", "name": "香港仔避風塘"},
                 {"railway": "tram_stop", "name": "高雄港"},
                 {"railway": "station", "name": "マリノアヨットハーバー"},
                 {"railway": "halt", "industrial": "port", "name": "貨櫃中心"}]:
        assert classify(stop) is None, stop
    # Bilingual Hong Kong names and typhoon shelters.
    assert classify({"name": "香港仔避風塘 Aberdeen Typhoon Shelter"}) == 1
    assert classify({"name:en": "Shau Kei Wan", "name:zh-Hant-HK": "筲箕灣避風塘"}) == 1
    assert classify({"name:zh-Hant-TW": "臺東富岡漁港"}) == 1
    assert classify({"name": "Aberdeen Typhoon Shelter"}) is None
    # Post partners and marine fuel stay out.
    assert classify({"amenity": "post_office", "post_office": "post_partner"}) is None
    assert classify({"amenity": "post_office", "post_office:type": "post_partner"}) is None
    assert classify({"amenity": "post_office", "post_office": "branch"}) == 6
    assert classify({"waterway": "fuel"}) is None
    assert classify({"amenity": "fuel", "waterway": "fuel"}) is None
    assert classify({"amenity": "fuel", "waterway": "fuel", "motorcar": "yes"}) == 2
    assert split_semicolon(" a; B ;;c ") == {"a", "b", "c"} and split_semicolon(None) == set()
    # Extent: Yantian lies north of Hong Kong, Himeji west of Keihanshin.
    hong_kong, keihanshin = (22.15, 22.5584, 113.82, 114.45), (34.3, 35.1, 135.0, 135.8)
    yantian, aberdeen = (22.57467, 114.26793, 0), (22.2445, 114.153, 1)
    himeji, kobe = (34.7766, 134.6582, 0), (34.6698, 135.2185, 9)
    assert build([yantian, aberdeen], hong_kong)["pois"] == [2224450, 11415300, 1]
    assert build([himeji, kobe], keihanshin)["pois"] == [3466980, 13521850, 9]
    assert build([himeji, kobe])["pois"] == [3466980, 13521850, 9, 3477660, 13465820, 0]
    assert build([(22.5584, 114.45, 2)], hong_kong)["pois"] == [2255840, 11445000, 2]
    assert parse_extent("22.15,22.5584,113.82,114.45") == hong_kong
    for bad in [(1, 0, 0, 1), (0, 1, 1, 0), (0, 1, 0), (0, 91, 0, 1), (0, 1, math.nan, 1), "0,1,0,1"]:
        expect_error(lambda: build([], bad), ValueError, bad)
    for bad in ["1,2,3", "a,b,c,d", "1,0,0,1"]:
        expect_error(lambda: parse_extent(bad), argparse.ArgumentTypeError, bad)
    assert box_center([(1, 2), (3, 6), (2, 4)]) == (2, 4)
    feature = dict(type="Feature", geometry=dict(type="Point", coordinates=[121, 25]),
                   properties={"tags": {"name": "正濱漁港"}})
    harbor = list(json_points(dict(type="FeatureCollection", features=[feature])))
    way = dict(type="way", center=dict(lat=25, lon=121), tags={"name": "基隆港"})
    assert build(harbor + list(json_points({"elements": [way]})))["pois"] == [2500000, 12100000, 1]
    for bad in [None, True, "25", math.nan, math.inf, -91, 91]:
        expect_error(lambda: build([(bad, 121, 0)]), ValueError, bad)
    for doc in [{}, {"elements": {}}, {"elements": [dict(nodes[0], lon=181)]},
                {"elements": [dict(nodes[0], tags=[])]}, {"elements": [{"type": "way"}]}]:
        expect_error(lambda: build(json_points(doc)), (KeyError, ValueError), doc)
    print("POI selftest passed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true")
    parser.add_argument("--extent", type=parse_extent, metavar="S,N,W,E",
                        help="keep only points within these degree bounds, inclusive")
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
        result = build(points, args.extent)
        args.output.write_text(json.dumps(result, separators=(",", ":")) + "\n", encoding="utf-8")
    except (AttributeError, ImportError, KeyError, OSError, RuntimeError, TypeError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
