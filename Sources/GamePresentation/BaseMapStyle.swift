import Foundation
import GameCore

// The game's own style for the OpenStreetMap base map of real-world maps
// (ARCHITECTURE decision 151): in the app icon's style (decision 84,
// `docs/UI_THEME.md`), for the tiles the app bundles for Taiwan
// (`Resources/BaseMap/taiwan.pmtiles`, made from the same extract as the
// game's water, zones and places by `tools/basemap/build_basemap.py`) and
// for OpenFreeMap's tiles everywhere else. Both follow the OpenMapTiles
// schema, the bundled ones a part of it, so one style draws either.
//
// It leaves out what the game draws itself: buildings (its city, decision
// 126), land use (its zones), points of interest and railways (Taiwan's
// real ones, ``RealRailways``). Road names keep `Ci/`'s guard against the
// labels of military and other sensitive sites
// (`osmSensitiveFacilityLabelFilter`). Its glyphs come with the app
// (`Resources/BaseMap/fonts/`, Noto Sans), so the bundled map needs no
// network at all; MapLibre draws Chinese and Japanese with the device's
// own font. In Taiwan the hills are shaded from the game's own ground
// heights (`Resources/BaseMap/taiwan_terrain.pmtiles`, decision 124's
// heights by `tools/basemap/build_terrain.py`), as the `Railway/`
// reference's `landscape-hillshade` shades its terrain.

/// The style MapLibre draws the OpenStreetMap base map in, as a style JSON
/// object.
public enum BaseMapStyle {
    /// Where the map's tiles come from.
    public enum Tiles: Equatable, Sendable {
        /// Taiwan's tiles the app bundles, at this PMTiles file's address.
        case bundled(pmtiles: String)
        /// OpenFreeMap's tiles of the whole world.
        case openFreeMap
    }

    /// OpenFreeMap's TileJSON of the whole world (OpenMapTiles schema).
    public static let openFreeMapTiles = "https://tiles.openfreemap.org/planet"
    /// The vector source every layer draws from.
    static let source = "openmaptiles"
    /// The tiles' layers the style draws, all of them in the bundled tiles.
    public static let sourceLayers: Set<String> = [
        "water", "waterway", "landcover", "park", "boundary", "transportation", "transportation_name", "place",
    ]
    /// The terrain source the hill shading draws from.
    static let terrainSource = "terrain"
    /// The fonts the style asks for, each bundled in every glyph range.
    public static let fonts = ["Noto Sans Regular", "Noto Sans Bold"]

    /// The source's address in a style: MapLibre reads a PMTiles file by
    /// its `pmtiles://` address.
    static func address(of tiles: Tiles) -> String {
        switch tiles {
        case .bundled(let file): "pmtiles://\(file)"
        case .openFreeMap: openFreeMapTiles
        }
    }

    /// The colours of the base map, light or dark (`docs/UI_THEME.md`).
    struct Colors {
        let land: String
        let water: String
        let waterLabel: String
        let wood: String
        let grass: String
        let park: String
        let sand: String
        let wetland: String
        /// Decision 393: the game's own farm lots' (`Palette.farmGround`).
        let farmland: String
        let road: String
        let roadMajor: String
        let motorway: String
        let casing: String
        let motorwayCasing: String
        let boundary: String
        /// The hill shading's shadow, light and valley colours.
        let shadow: String
        let highlight: String
        let accent: String
        let text: String
        let textMinor: String
        let halo: String

        static let light = Colors(
            land: "#ECEEF6", water: "#C3CEEA", waterLabel: "#344C8A",
            wood: "#D9E7D3", grass: "#E2EDDB", park: "#D2E8C4", sand: "#F1EBD8", wetland: "#D6E0EA", farmland: "#F1E6C8",
            road: "#FFFFFF", roadMajor: "#FFFFFF", motorway: "#FFE4B0",
            casing: "#CDD1E4", motorwayCasing: "#E2B866",
            boundary: "#262C57", shadow: "#4A5482", highlight: "#FFFFFF", accent: "#8D95BA",
            text: "#262C57", textMinor: "#5B6189", halo: "#ECEEF6"
        )
        static let dark = Colors(
            land: "#262C57", water: "#1A1F45", waterLabel: "#93A7DB",
            wood: "#2B4458", grass: "#2D3F60", park: "#2F4D52", sand: "#3A3B5C", wetland: "#293360", farmland: "#5A5236",
            road: "#363D72", roadMajor: "#424A84", motorway: "#6E6475",
            casing: "#1E2348", motorwayCasing: "#1E2348",
            boundary: "#ECEEF6", shadow: "#0D1029", highlight: "#5A63A3", accent: "#171B3D",
            text: "#ECEEF6", textMinor: "#B4B9D9", halo: "#262C57"
        )
    }

    /// The attribution of Taiwan's bundled tiles (decision 191): MapLibre
    /// lists it, with its links, under the map's attribution button.
    public static let bundledAttribution =
        "<a href=\"https://openmaptiles.org/\">© OpenMapTiles</a> <a href=\"https://www.openstreetmap.org/copyright\">© OpenStreetMap contributors</a>"

    /// The attribution of Taiwan's hill-shading terrain source (decision 1762):
    /// shared with Android's bundled `style-*.json` so both platforms present
    /// the same elevation credits under MapLibre's attribution button.
    public static let taiwanTerrainAttribution =
        "<a href=\"https://data.gov.tw/dataset/178729\">MOI DTM</a> <a href=\"https://data.gov.tw/license\">(Open Government Data License 1.0)</a> <a href=\"https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM\">Copernicus DEM</a>"

    /// The attribution of a region's hill-shading terrain source in MapLibre's
    /// attribution dialog (decision 1762).
    public static func terrainAttribution(forCityName cityName: String?) -> String {
        switch cityName?.lowercased() {
        case "hongkong", "hong-kong", "hong_kong":
            return "<a href=\"https://portal.csdi.gov.hk/csdi-webpage/doc/TNC\">© Lands Department, HKSAR Government (CSDI)</a>"
        case "fukuoka", "kyushu", "kansai", "tokyo", "nagoya":
            return "<a href=\"https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html\">国土地理院の標高タイルを加工して作成</a>"
        case "rovaniemi":
            return "<a href=\"https://www.maanmittauslaitos.fi/en/opendata-licence-cc40\">© National Land Survey of Finland (MML), CC BY 4.0</a>"
        default:
            return taiwanTerrainAttribution
        }
    }

    /// The style JSON object for `tiles`, light or dark, its glyphs at
    /// `glyphs` (a MapLibre glyph address with `{fontstack}` and `{range}`),
    /// the hills shaded from the Terrarium PMTiles file at `terrain`, if any.
    ///
    /// Decision 991: `parts` are the PMTiles files of the parts of a city's
    /// map downloaded apart, each with tiles none of the others has: each
    /// is a source of its own, drawn by a copy of every layer of `tiles`
    /// right after it, so a part's water lies under every part's roads.
    public static func style(
        tiles: Tiles,
        dark: Bool,
        glyphs: String,
        terrain: String? = nil,
        terrainAttribution: String? = taiwanTerrainAttribution,
        parts: [String] = []
    ) -> [String: Any] {
        let colors = dark ? Colors.dark : Colors.light
        var vector: [String: Any] = ["type": "vector", "url": address(of: tiles)]
        if tiles == .openFreeMap {
            vector["attribution"] = "OpenFreeMap © OpenMapTiles Data from OpenStreetMap"
        } else {
            // Decision 191: the bundled tiles' sources in the map's
            // attribution button, linked as OpenMapTiles' own credit is.
            vector["attribution"] = bundledAttribution
        }
        var sources: [String: Any] = [source: vector]
        var drawn = layers(colors)
        if !parts.isEmpty {
            for (number, file) in parts.enumerated() {
                sources["\(source)-\(number + 1)"] = ["type": "vector", "url": "pmtiles://\(file)", "attribution": bundledAttribution] as [String: Any]
            }
            drawn = drawn.flatMap { layer -> [[String: Any]] in
                guard layer["source"] as? String == source, let id = layer["id"] as? String else { return [layer] }
                return [layer] + parts.indices.map { number in
                    var copy = layer
                    copy["id"] = "\(id)-\(number + 1)"
                    copy["source"] = "\(source)-\(number + 1)"
                    return copy
                }
            }
        }
        if let terrain {
            var dem: [String: Any] = [
                "type": "raster-dem", "url": "pmtiles://\(terrain)", "encoding": "terrarium", "tileSize": 512,
            ]
            if let terrainAttribution, !terrainAttribution.isEmpty {
                dem["attribution"] = terrainAttribution
            }
            sources[terrainSource] = dem
            // Over the woods and parks, under the water and roads.
            let water = drawn.firstIndex { $0["id"] as? String == "water" } ?? drawn.count
            drawn.insert(hillshade(colors), at: water)
        }
        return [
            "version": 8,
            "name": dark ? "Railway game (dark)" : "Railway game",
            "glyphs": glyphs,
            "sources": sources,
            "layers": drawn,
        ]
    }

    /// The hills, lit from the north-west: the `Railway/` reference's
    /// `landscape-hillshade` (exaggeration 0.42, light from 315°), in the
    /// game's colours.
    static func hillshade(_ c: Colors) -> [String: Any] {
        [
            "id": "hillshade", "type": "hillshade", "source": terrainSource,
            "paint": [
                "hillshade-exaggeration": 0.42,
                "hillshade-illumination-direction": 315,
                "hillshade-illumination-anchor": "map",
                "hillshade-shadow-color": c.shadow,
                "hillshade-highlight-color": c.highlight,
                "hillshade-accent-color": c.accent,
            ] as [String: Any],
        ]
    }

    /// The style as JSON, for a file MapLibre loads.
    public static func json(
        tiles: Tiles,
        dark: Bool,
        glyphs: String,
        terrain: String? = nil,
        terrainAttribution: String? = taiwanTerrainAttribution,
        parts: [String] = []
    ) throws -> Data {
        try JSONSerialization.data(
            withJSONObject: style(
                tiles: tiles,
                dark: dark,
                glyphs: glyphs,
                terrain: terrain,
                terrainAttribution: terrainAttribution,
                parts: parts
            ),
            options: [.sortedKeys]
        )
    }

    // MARK: - Layers

    static let roadClasses = ["motorway", "trunk", "primary", "secondary", "tertiary", "minor", "service"]

    static func layers(_ c: Colors) -> [[String: Any]] {
        var layers: [[String: Any]] = [
            ["id": "background", "type": "background", "paint": ["background-color": c.land]],
            fill("landcover-farmland", "landcover", ["==", ["get", "class"], "farmland"], c.farmland, minzoom: 9),
            fill("landcover-wood", "landcover", ["==", ["get", "class"], "wood"], c.wood, minzoom: 7),
            fill("landcover-grass", "landcover", ["==", ["get", "class"], "grass"], c.grass, minzoom: 9),
            fill("landcover-sand", "landcover", ["==", ["get", "class"], "sand"], c.sand, minzoom: 9),
            fill("landcover-wetland", "landcover", ["==", ["get", "class"], "wetland"], c.wetland, minzoom: 9),
            fill("park", "park", true, c.park, minzoom: 6),
            fill("water", "water", ["all", ["!=", ["get", "brunnel"], "tunnel"], ["!=", ["get", "class"], "swimming_pool"]], c.water, minzoom: 0),
            [
                "id": "waterway", "type": "line", "source": source, "source-layer": "waterway", "minzoom": 8,
                "filter": ["all", ["match", ["get", "class"], ["river", "canal", "stream"], true, false], ["!=", ["get", "brunnel"], "tunnel"]],
                "layout": ["line-cap": "round", "line-join": "round"],
                "paint": [
                    "line-color": c.water,
                    "line-width": [
                        "interpolate", ["exponential", 1.4], ["zoom"],
                        8, ["match", ["get", "class"], "river", 0.6, 0.2],
                        12, ["match", ["get", "class"], "river", 1.6, "canal", 1, 0.5],
                        18, ["match", ["get", "class"], "river", 8, "canal", 6, 3],
                    ] as [Any],
                ] as [String: Any],
            ],
            [
                "id": "boundary-district", "type": "line", "source": source, "source-layer": "boundary", "minzoom": 10,
                "filter": ["all", ["==", ["get", "admin_level"], 7], ["!=", ["get", "maritime"], 1]],
                "paint": ["line-color": c.boundary, "line-opacity": 0.18, "line-width": 1, "line-dasharray": [3, 2]] as [String: Any],
            ],
            [
                "id": "boundary-county", "type": "line", "source": source, "source-layer": "boundary", "minzoom": 5,
                "filter": ["all", ["<=", ["get", "admin_level"], 4], ["!=", ["get", "maritime"], 1]],
                "paint": [
                    "line-color": c.boundary, "line-opacity": 0.35, "line-dasharray": [3, 2],
                    "line-width": ["interpolate", ["linear"], ["zoom"], 5, 0.6, 12, 1.5],
                ] as [String: Any],
            ],
        ]
        layers += roads(c)
        layers += labels(c)
        return layers
    }

    static func fill(_ id: String, _ layer: String, _ filter: Any, _ color: String, minzoom: Int) -> [String: Any] {
        var out: [String: Any] = [
            "id": id, "type": "fill", "source": source, "source-layer": layer, "minzoom": minzoom,
            "paint": ["fill-color": color, "fill-antialias": true] as [String: Any],
        ]
        if !(filter is Bool) {
            out["filter"] = filter
        }
        return out
    }

    /// A road's width at each zoom, by its class.
    static func roadWidth(casing: Bool) -> [Any] {
        let extra = casing ? 1.5 : 0
        func at(_ widths: [String: Double], other: Double) -> [Any] {
            var match: [Any] = ["match", ["get", "class"]]
            for name in roadClasses {
                if let width = widths[name] {
                    match += [name, width + (width > 0 ? extra : 0)]
                }
            }
            return match + [other]
        }
        var expression: [Any] = ["interpolate", ["exponential", roadWidthBase], ["zoom"]]
        for stop in roadWidthStops { expression += [stop.zoom, at(stop.widths, other: 0)] }
        return expression
    }

    /// The road widths, points, at each zoom, by class; between two zooms
    /// they grow by ``roadWidthBase`` a zoom.
    static let roadWidthStops: [(zoom: Double, widths: [String: Double])] = [
        (5, ["motorway": 0.5]),
        (8, ["motorway": 1, "trunk": 0.8, "primary": 0.4]),
        (11, ["motorway": 2, "trunk": 1.6, "primary": 1.2, "secondary": 0.8, "tertiary": 0.4]),
        (14, ["motorway": 5, "trunk": 4.5, "primary": 3.5, "secondary": 3, "tertiary": 2.5, "minor": 1.5, "service": 0.6]),
        (18, ["motorway": 18, "trunk": 16, "primary": 14, "secondary": 12, "tertiary": 10, "minor": 8, "service": 4]),
    ]
    static let roadWidthBase = 1.4

    /// A road of class `name`'s width, points, at `zoom`, as the map draws
    /// it (``roadWidth(casing:)`` without its casing; decision 476).
    static func roadWidth(of name: String, zoom: Double) -> Double {
        let stops = roadWidthStops
        guard let first = stops.first, let last = stops.last else { return 0 }
        if zoom <= first.zoom { return first.widths[name] ?? 0 }
        if zoom >= last.zoom { return last.widths[name] ?? 0 }
        let upper = stops.firstIndex { $0.zoom >= zoom } ?? stops.count - 1
        let low = stops[upper - 1], high = stops[upper]
        let span = high.zoom - low.zoom
        let t = (pow(roadWidthBase, zoom - low.zoom) - 1) / (pow(roadWidthBase, span) - 1)
        let from = low.widths[name] ?? 0, to = high.widths[name] ?? 0
        return from + (to - from) * t
    }

    static func roadColor(_ c: Colors, casing: Bool) -> [Any] {
        if casing {
            return ["match", ["get", "class"], ["motorway", "trunk"], c.motorwayCasing, c.casing]
        }
        return ["match", ["get", "class"], ["motorway", "trunk"], c.motorway, ["primary", "secondary", "tertiary"], c.roadMajor, c.road]
    }

    /// The roads: tunnels faint under everything, then every road's casing
    /// and fill, the larger over the smaller; bridges over them all.
    static func roads(_ c: Colors) -> [[String: Any]] {
        let classes: [Any] = ["match", ["get", "class"], roadClasses, true, false]
        let sortKey: [Any] = ["match", ["get", "class"], "motorway", 7, "trunk", 6, "primary", 5, "secondary", 4, "tertiary", 3, "minor", 2, 1]
        func road(_ id: String, brunnel: Any, casing: Bool, opacity: Double = 1) -> [String: Any] {
            [
                "id": id, "type": "line", "source": source, "source-layer": "transportation", "minzoom": 5,
                "filter": ["all", classes, brunnel],
                "layout": ["line-cap": "round", "line-join": "round", "line-sort-key": sortKey] as [String: Any],
                "paint": [
                    "line-color": roadColor(c, casing: casing),
                    "line-width": roadWidth(casing: casing),
                    "line-opacity": opacity,
                ] as [String: Any],
            ]
        }
        let tunnel: [Any] = ["==", ["get", "brunnel"], "tunnel"]
        let bridge: [Any] = ["==", ["get", "brunnel"], "bridge"]
        let ground: [Any] = ["!", ["match", ["get", "brunnel"], ["tunnel", "bridge"], true, false]]
        return [
            road("road-tunnel", brunnel: tunnel, casing: false, opacity: 0.5),
            road("road-casing", brunnel: ground, casing: true),
            road("road", brunnel: ground, casing: false),
            road("bridge-casing", brunnel: bridge, casing: true),
            road("bridge", brunnel: bridge, casing: false),
        ]
    }

    /// Where a place's name may go, the first that has room: on the place,
    /// then beside it.
    static let placeAnchors = ["center", "top", "bottom", "left", "right", "top-left", "top-right", "bottom-left", "bottom-right"]
    /// How far beside the place a moved name goes, in ems.
    static let placeOffset = 0.8

    /// The labels, the least important first: MapLibre places the labels
    /// of higher layers first.
    static func labels(_ c: Colors) -> [[String: Any]] {
        func text(_ id: String, _ layer: String, minzoom: Double, filter: Any, size: Any, color: String, bold: Bool = false, line: Bool = false) -> [String: Any] {
            var layout: [String: Any] = [
                "text-field": ["get", "name"],
                "text-font": [bold ? fonts[1] : fonts[0]],
                "text-size": size,
                "text-max-width": 8,
            ]
            if line {
                layout["symbol-placement"] = "line"
                layout["text-rotation-alignment"] = "map"
                layout["symbol-spacing"] = 350
            } else {
                // Decision 189: a name with no room where it is, such as a
                // village on the real railway, moves beside it rather than
                // leaving the map.
                layout["text-variable-anchor"] = placeAnchors
                layout["text-radial-offset"] = placeOffset
            }
            return [
                "id": id, "type": "symbol", "source": source, "source-layer": layer, "minzoom": minzoom,
                "filter": filter,
                "layout": layout,
                "paint": ["text-color": color, "text-halo-color": c.halo, "text-halo-width": 1.5, "text-halo-blur": 0.5] as [String: Any],
            ]
        }
        func places(_ classes: [String]) -> [Any] {
            ["match", ["get", "class"], classes, true, false]
        }
        func size(_ low: Int, _ small: Double, _ high: Int, _ large: Double) -> [Any] {
            ["interpolate", ["linear"], ["zoom"], low, small, high, large]
        }
        let named: [Any] = ["has", "name"]
        // Lanes (巷) and alleys crowd the map: their names only close up.
        let minorRoads = ["minor", "service"]
        return [
            text("road-label-minor", "transportation_name", minzoom: 15.5,
                 filter: ["all", named, ["match", ["get", "class"], minorRoads, true, false], sensitiveFacilityLabelFilter()],
                 size: size(15, 10, 18, 12), color: c.textMinor, line: true),
            text("road-label", "transportation_name", minzoom: 10,
                 filter: ["all", named, ["match", ["get", "class"], roadClasses.filter { !minorRoads.contains($0) }, true, false], sensitiveFacilityLabelFilter()],
                 size: size(10, 10, 16, 12), color: c.textMinor, line: true),
            text("waterway-label", "waterway", minzoom: 12,
                 filter: ["all", named, ["match", ["get", "class"], ["river", "canal"], true, false]],
                 size: size(12, 10, 16, 12), color: c.waterLabel, line: true),
            text("place-small", "place", minzoom: 13, filter: ["all", named, places(["neighbourhood", "hamlet"])],
                 size: size(13, 10, 16, 12), color: c.textMinor),
            text("place-village", "place", minzoom: 12, filter: ["all", named, places(["village", "quarter"])],
                 size: size(12, 10, 16, 13), color: c.textMinor),
            text("place-suburb", "place", minzoom: 11, filter: ["all", named, places(["suburb"])],
                 size: size(11, 11, 16, 14), color: c.text),
            text("place-island", "place", minzoom: 8, filter: ["all", named, places(["island", "islet"])],
                 size: size(8, 10, 14, 13), color: c.waterLabel),
            text("place-town", "place", minzoom: 8, filter: ["all", named, places(["town"])],
                 size: size(8, 11, 14, 15), color: c.text),
            text("place-county", "place", minzoom: 7, filter: ["all", named, places(["county"])],
                 size: size(7, 11, 11, 14), color: c.text, bold: true).merging(["maxzoom": 11]) { $1 },
            text("place-city", "place", minzoom: 4, filter: ["all", named, places(["city"])],
                 size: size(6, 12, 12, 17), color: c.text, bold: true),
        ]
    }

    /// `Ci/`'s `osmSensitiveFacilityLabelFilter`: a label is shown only if
    /// none of its kinds is a military, mining or power site.
    public static func sensitiveFacilityLabelFilter() -> [Any] {
        let sensitive = [
            "military", "barracks", "base", "naval_base", "airbase", "checkpoint", "bunker", "danger_area", "range",
            "mine", "mineshaft", "mining", "quarry", "pit", "power", "power_plant", "plant", "generator", "substation",
            "transformer", "converter", "switchgear",
        ]
        let fields = ["class", "subclass", "type", "fclass", "kind", "amenity", "landuse", "man_made", "power", "generator:source"]
        let any: [Any] = ["any"] + fields.map { field -> Any in
            ["in", ["to-string", ["coalesce", ["get", field], ""]], ["literal", sensitive]] as [Any]
        }
        return ["!", any]
    }

    // MARK: - Which tiles

    /// How close Taiwan's land must be to a map's middle for the map to
    /// use the bundled tiles.
    public static let taiwanReach = 2_000.0

    /// Whether a real-world map whose middle is `anchor` draws Taiwan's
    /// bundled tiles: Taiwan's land (the game's water grid, ``WaterGrid``,
    /// where land that is not Taiwan's, such as Xiamen's, is sea) lies within
    /// ``taiwanReach`` of it. Elsewhere, and without the water grid, the
    /// map draws OpenFreeMap's tiles.
    public static func drawsTaiwan(anchor: GeoAnchor, water: WaterGrid?) -> Bool {
        water?.hasLand(nearLatitude: anchor.latitudeDegrees, longitude: anchor.longitudeDegrees, within: taiwanReach) ?? false
    }

    // MARK: - Style file cache

    /// A city map pack's inputs to the generated MapLibre style JSON file
    /// (decisions 858, 1229).
    public struct StyleCity: Equatable, Sendable {
        public let name: String
        public let tiles: URL
        public let terrain: URL?
        public let parts: [URL]

        public init(name: String, tiles: URL, terrain: URL?, parts: [URL]) {
            self.name = name
            self.tiles = tiles
            self.terrain = terrain
            self.parts = parts
        }
    }

    /// Naming and cache-key metadata for a generated base map style JSON file.
    public struct StyleFileDescriptor: Equatable, Sendable {
        public let basePrefix: String
        public let fileName: String
        public let key: String
        public let isHashedCity: Bool
    }

    /// Decision 1229: deterministic 64-bit FNV-1a hex digest for style cache
    /// filenames so MapLibre sees a distinct URL whenever active prefecture
    /// parts change mid-session (`styleAddress != address`).
    public static func stableHashHex(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    /// Decision 1831: the `generation` of the style of the map being shown:
    /// how many times the pack of `city` (`nil` on Taiwan's map and the
    /// rest of the world, which read no downloaded pack) was taken or
    /// forgotten, so another map's download leaves this one's style as it is.
    public static func generation(of city: OverseasMap?) -> Int {
        city.map(MapPackDownloads.changeCount(of:)) ?? 0
    }

    /// Computes the style JSON filename prefix, hashed filename (when a city
    /// pack is active), and in-memory cache key.
    ///
    /// Decision 1812 (H1): `generation` (since decision 1831 the shown
    /// city's own, ``generation(of:)``) is folded into the city style
    /// signature so redownloading a pack to the same `MapPackCopies/` path
    /// yields a new style URL and forces MapLibre to reopen the updated
    /// PMTiles file rather than holding a deleted inode.
    public static func styleFileDescriptor(
        taiwan: Bool,
        city: StyleCity?,
        dark: Bool,
        generation: Int = 0
    ) -> StyleFileDescriptor {
        let basePrefix = "BaseMapStyle-\(taiwan ? "taiwan" : city?.name ?? "world")-\(dark ? "dark" : "light")"
        // Decision 858, 1229 & 1812: include a deterministic hash of the active
        // tiles, terrain, prefecture parts, and pack generation in the filename
        // itself so updating a pack or adding/removing a prefecture mid-session
        // produces a new file URL and triggers MapLibre to reload its style
        // immediately.
        let isHashedCity = !taiwan && city != nil
        let signature: String = if let city, isHashedCity {
            ([city.tiles.path, city.terrain?.path ?? "", "gen=\(generation)"] + city.parts.map(\.path))
                .joined(separator: "|")
        } else {
            ""
        }
        let fileName = isHashedCity ? "\(basePrefix)-\(stableHashHex(signature)).json" : "\(basePrefix).json"
        return StyleFileDescriptor(
            basePrefix: basePrefix,
            fileName: fileName,
            key: fileName + signature,
            isHashedCity: isHashedCity
        )
    }

    /// Returns the cached `file://` style URL string for `key` only if its
    /// file still exists on disk; otherwise evicts the stale `written` entry
    /// and returns `nil` (decision 1242, REVIEW-L48 P2-1).
    public static func cachedStyleFileAddress(
        forKey key: String,
        in written: inout [String: String],
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> String? {
        guard let address = written[key] else { return nil }
        guard let url = URL(string: address), url.isFileURL, fileExists(url.path) else {
            written.removeValue(forKey: key)
            return nil
        }
        return address
    }

    /// Lists older hashed style JSON filenames for the same city and light/dark
    /// mode that should be deleted when writing `currentFileName`.
    public static func obsoleteStyleFileNames(
        in existingFiles: [String],
        keeping currentFileName: String,
        basePrefix: String
    ) -> [String] {
        existingFiles.filter { item in
            item != currentFileName && item.hasPrefix("\(basePrefix)-") && item.hasSuffix(".json")
        }
    }

    /// Removes in-memory `written` cache entries pointing to `removedFiles`
    /// so a deleted style file is never returned on a later cache lookup in the
    /// same launch (decision 1242, REVIEW-L48 P2-1).
    public static func removeStaleStyleEntries(
        from written: inout [String: String],
        removedFiles: [URL]
    ) {
        let removedPaths = Set(removedFiles.map { $0.standardizedFileURL.path })
        guard !removedPaths.isEmpty else { return }
        written = written.filter { _, address in
            guard let url = URL(string: address), url.isFileURL else { return false }
            return !removedPaths.contains(url.standardizedFileURL.path)
        }
    }

    /// Resolves, caches, and (on cache miss) writes the MapLibre style JSON
    /// file inside `cachesDirectory`, pruning obsolete city-mode hashed JSON
    /// files and their stale `written` entries (decisions 858, 1229, 1242).
    public static func styleFileAddress(
        in cachesDirectory: URL,
        written: inout [String: String],
        taiwan: Bool,
        taiwanTiles: URL? = nil,
        taiwanTerrain: URL? = nil,
        city: StyleCity? = nil,
        dark: Bool,
        glyphs: String,
        generation: Int = 0
    ) -> String? {
        let descriptor = styleFileDescriptor(taiwan: taiwan, city: city, dark: dark, generation: generation)
        if let address = cachedStyleFileAddress(forKey: descriptor.key, in: &written) {
            return address
        }
        let source: Tiles = if taiwan, let taiwanTiles {
            .bundled(pmtiles: taiwanTiles.absoluteString)
        } else if let city {
            .bundled(pmtiles: city.tiles.absoluteString)
        } else {
            .openFreeMap
        }
        guard let data = try? json(
            tiles: source,
            dark: dark,
            glyphs: glyphs,
            terrain: taiwan ? taiwanTerrain?.absoluteString : city?.terrain?.absoluteString,
            terrainAttribution: taiwan ? taiwanTerrainAttribution : Self.terrainAttribution(forCityName: city?.name),
            parts: taiwan ? [] : city?.parts.map(\.absoluteString) ?? []
        ) else {
            return nil
        }
        let file = cachesDirectory.appendingPathComponent(descriptor.fileName)
        if descriptor.isHashedCity,
           let existing = try? FileManager.default.contentsOfDirectory(atPath: cachesDirectory.path)
        {
            let obsolete = obsoleteStyleFileNames(
                in: existing,
                keeping: descriptor.fileName,
                basePrefix: descriptor.basePrefix
            ).map { cachesDirectory.appendingPathComponent($0) }
            for obsoleteFile in obsolete {
                try? FileManager.default.removeItem(at: obsoleteFile)
            }
            removeStaleStyleEntries(from: &written, removedFiles: obsolete)
        }
        guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        written[descriptor.key] = file.absoluteString
        return file.absoluteString
    }
}
