# Real POIs for the 3D map

Decisions [1671](../../docs/decisions/1671.md) and
[1705](../../docs/decisions/1705.md). Use a whole Taiwan extract
from osmtoday.com (`asia/taiwan.pbf`), or the region's own extract for
Hong Kong, Kyushu and Yamaguchi, Keihanshin and Rovaniemi, and a Python
environment with pyosmium
(`osmium` with FileProcessor). Keep the input snapshot date, SHA-256 and
osmium version with the build record. The tool never makes network requests.

```sh
python3 -I tools/pois/build_pois.py --selftest
python3 -I tools/pois/build_pois.py taiwan.pbf taiwan_pois.json
python3 -I tools/pois/build_pois.py points.geojson sample.json
python3 -I tools/pois/build_pois.py --extent 22.15,22.5584,113.82,114.45 hong-kong.pbf hong_kong_pois.json
```

`--extent S,N,W,E` keeps only points within those degree bounds, edges
included (no antimeridian wrap). A regional extract reaches past the map:
Hong Kong's holds Shenzhen's Yantian port north of 22.5584, and a
Keihanshin cut west of 135.0 drops Himeji port.

The PBF path takes tagged nodes and ways (way bounding-box midpoint,
which can lie outside a concave polygon). Where pyosmium offers
`with_areas()`, multipolygon relations come in as assembled areas at the
midpoint of their outer rings' bounding box; areas built from closed ways
are skipped because the way already counted. Without it relations are
skipped. For
offline interchange and tests, the standard library also reads GeoJSON
FeatureCollection Points with [longitude, latitude] and flat properties
or properties.tags, and saved Overpass JSON elements with tags and node
lat/lon or way/relation center.lat and center.lon. No Overpass queries.

```json
{"elements":[{"type":"node","lat":25.123456,"lon":121.5,"tags":{"amenity":"fuel"}}]}
```

This yields `{"version":1,"pois":[2512346,12150000,2]}`. Round degrees
times 100000 to nearest (Python round), deduplicate identical triples,
drop commercial at any shared fishing coordinate, then sort triples.
Distinct amenities at one point survive. Names and OSM IDs are discarded.

| Kind | Selection |
|---|---|
| 0 containerPort | Exact 高雄港、基隆港、台中港、台北港、花蓮港、蘇澳港、安平港 (Taiwan's seven international commercial ports); `seamark:harbour:category` listing `container`; `industrial=port` or `landuse=port` with `cargo` listing `container` or a name containing 貨櫃, コンテナ or Container Terminal |
| 1 fishingHarbor | FISHING names (安平漁港, 布袋漁港 and 興達港 among them; 安平港 and 布袋港 left in 1705), a name or its first word ending in 漁港 or 避風塘, `harbour=fishing` or `yes:fishing`, `seamark:harbour:category` listing `fishing`, `port=fishing` |
| 2 gasStation | amenity=fuel, except marine fuel (`waterway=fuel` with no motorcar, motor_vehicle, hgv or motorcycle access) |
| 3 campsite | tourism=camp_site |
| 4–8 | amenity=fire_station, police, post_office, library, townhall in order; a post office tagged `post_partner` (a counter in a shop) is skipped |
| 9 ferryTerminal | amenity=ferry_terminal; `seamark:harbour:category` listing `ferry` or `passenger`; `man_made=pier` with `ferry` other than `no`, or with `building=transportation` and a name containing 碼頭, Pier, Ferry, 埠頭 or フェリー |
| 10 marina | leisure=marina, harbour=marina, `seamark:harbour:category` listing `marina`, a name or its first word ending in 遊艇港 or ヨットハーバー (these were kind 1 before 1705) |

When several rows match, 9 wins, then 1, 10 and 0. Semicolon lists
(`cargo`, `seamark:harbour:category`) are split and compared in lower
case. Names come from name, name:zh, name:zh-Hant, name:zh-Hant-HK,
name:zh-Hant-TW, name:ja and name:en, 臺 folded to 台; a bilingual name
such as 香港仔避風塘 Aberdeen Typhoon Shelter is also read by its first
word. Name rules never apply to stops (`highway=bus_stop`, any
`public_transport`, or railway tram_stop, station, halt,
subway_entrance, stop): a bus stop called 東港漁港 is not a harbour.

The lists override classification of supplied points. They never invent
coordinates. Generic harbours and industrial ports alone cannot grant
container status. Review coverage and dock distances on the pinned extract
before shipping, especially adjacent basins and missing fishing points.

Credit © OpenStreetMap contributors, [ODbL 1.0](https://www.openstreetmap.org/copyright).
Keep attribution and the database licence with distributed data and add
the app credit when bundling the file in Phase 2.
