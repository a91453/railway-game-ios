# Taiwan POIs for the 3D map

Decision [1671](../../docs/decisions/1671.md). Use a whole Taiwan extract
from osmtoday.com (`asia/taiwan.pbf`) and a Python environment with pyosmium
(`osmium` with FileProcessor). Keep the input snapshot date, SHA-256 and
osmium version with the build record. The tool never makes network requests.

```sh
python3 -I tools/pois/build_pois.py --selftest
python3 -I tools/pois/build_pois.py taiwan.pbf taiwan_pois.json
python3 -I tools/pois/build_pois.py points.geojson sample.json
```

The PBF path takes tagged nodes and ways (way bounding-box midpoint,
which can lie outside a concave polygon). Relations are skipped. For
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
| 0 containerPort | Exact 高雄港、基隆港、台中港、台北港、花蓮港 in name, name:zh or name:zh-Hant (臺 folds to 台) |
| 1 fishingHarbor | FISHING names, 漁港 or 遊艇港 suffix, marina or fishing tags, overriding 0 |
| 2 gasStation | amenity=fuel |
| 3 campsite | tourism=camp_site |
| 4–8 | amenity=fire_station, police, post_office, library, townhall in order |

The lists override classification of supplied points. They never invent
coordinates. Generic harbours and industrial ports alone cannot grant
container status. Review coverage and dock distances on the pinned extract
before shipping, especially adjacent basins and missing fishing points.

Credit © OpenStreetMap contributors, [ODbL 1.0](https://www.openstreetmap.org/copyright).
Keep attribution and the database licence with distributed data and add
the app credit when bundling the file in Phase 2.
