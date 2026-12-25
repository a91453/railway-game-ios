import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// The game's own base map (ARCHITECTURE decision 151): its style, the
/// tiles it draws in and out of Taiwan, and the tiles and glyphs the app
/// bundles.
final class BaseMapStyleTests: XCTestCase {
    private static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources")
    private static let glyphs = "file:///app/BaseMap/fonts/{fontstack}/{range}.pbf"

    private static let water: WaterGrid = {
        do {
            return try WaterGrid(data: Data(contentsOf: resources.appendingPathComponent("RealWorld/taiwan_water.json")))
        } catch {
            preconditionFailure("\(error)")
        }
    }()

    private static func layers(_ tiles: BaseMapStyle.Tiles = .openFreeMap, dark: Bool = false) throws -> [[String: Any]] {
        let style = BaseMapStyle.style(tiles: tiles, dark: dark, glyphs: glyphs)
        return try XCTUnwrap(style["layers"] as? [[String: Any]])
    }

    // MARK: - The style

    func testTheStyleDrawsTheBundledTilesOrOpenFreeMaps() throws {
        let bundled = BaseMapStyle.style(tiles: .bundled(pmtiles: "file:///app/BaseMap/taiwan.pmtiles"), dark: false, glyphs: Self.glyphs)
        let sources = try XCTUnwrap(bundled["sources"] as? [String: [String: Any]])
        XCTAssertEqual(sources.keys.sorted(), ["openmaptiles"])
        XCTAssertEqual(sources["openmaptiles"]?["type"] as? String, "vector")
        XCTAssertEqual(sources["openmaptiles"]?["url"] as? String, "pmtiles://file:///app/BaseMap/taiwan.pmtiles")
        // Decision 191: the bundled tiles credit OpenMapTiles and
        // OpenStreetMap in the attribution button, with their links.
        let attribution = try XCTUnwrap(sources["openmaptiles"]?["attribution"] as? String)
        for part in ["© OpenMapTiles", "https://openmaptiles.org/", "© OpenStreetMap contributors", "https://www.openstreetmap.org/copyright"] {
            XCTAssertTrue(attribution.contains(part), part)
        }
        XCTAssertEqual(bundled["glyphs"] as? String, Self.glyphs)
        XCTAssertEqual(bundled["version"] as? Int, 8)

        let world = BaseMapStyle.style(tiles: .openFreeMap, dark: true, glyphs: Self.glyphs)
        let worldSources = try XCTUnwrap(world["sources"] as? [String: [String: Any]])
        XCTAssertEqual(worldSources["openmaptiles"]?["url"] as? String, "https://tiles.openfreemap.org/planet")
        XCTAssertEqual(worldSources["openmaptiles"]?["attribution"] as? String, "OpenFreeMap © OpenMapTiles Data from OpenStreetMap")
    }

    /// MapLibre reads the style as JSON; the same object comes back.
    func testTheStyleIsJSON() throws {
        for dark in [false, true] {
            let data = try BaseMapStyle.json(tiles: .openFreeMap, dark: dark, glyphs: Self.glyphs)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual((object["layers"] as? [Any])?.count, try Self.layers(dark: dark).count)
        }
    }

    /// Every layer but the background draws one of the tiles' layers, all of
    /// them in the bundled tiles (`tools/basemap/build_basemap.py`), and the
    /// layers' names are their own.
    func testEveryLayerDrawsALayerOfTheTiles() throws {
        let layers = try Self.layers()
        XCTAssertEqual(layers.first?["type"] as? String, "background")
        XCTAssertEqual(Set(layers.compactMap { $0["id"] as? String }).count, layers.count)
        for layer in layers.dropFirst() {
            XCTAssertEqual(layer["source"] as? String, "openmaptiles", "\(layer["id"] ?? "")")
            let sourceLayer = try XCTUnwrap(layer["source-layer"] as? String)
            XCTAssertTrue(BaseMapStyle.sourceLayers.contains(sourceLayer), sourceLayer)
        }
        XCTAssertEqual(Set(layers.compactMap { $0["source-layer"] as? String }), BaseMapStyle.sourceLayers)
    }

    /// The game draws its own city, zones and railways: the map has no
    /// buildings, land use, points of interest or railways, and no
    /// railway class among its roads.
    func testTheMapLeavesOutWhatTheGameDraws() throws {
        let layers = try Self.layers()
        for left in ["building", "landuse", "poi", "aeroway", "housenumber", "mountain_peak"] {
            XCTAssertFalse(layers.contains { $0["source-layer"] as? String == left }, left)
        }
        let text = String(decoding: try BaseMapStyle.json(tiles: .openFreeMap, dark: false, glyphs: Self.glyphs), as: UTF8.self)
        for railway in ["\"rail\"", "\"transit\"", "\"ferry\""] {
            XCTAssertFalse(text.contains(railway), railway)
        }
    }

    /// Light and dark: the land is the game's own (`Palette.land`), the
    /// labels its ink on a halo of the land.
    func testTheLandIsTheGamesInLightAndDark() throws {
        for (dark, land, ink) in [(false, "#ECEEF6", "#262C57"), (true, "#262C57", "#ECEEF6")] {
            let layers = try Self.layers(dark: dark)
            XCTAssertEqual((layers.first?["paint"] as? [String: Any])?["background-color"] as? String, land)
            let city = try XCTUnwrap(layers.first { $0["id"] as? String == "place-city" })
            XCTAssertEqual((city["paint"] as? [String: Any])?["text-color"] as? String, ink)
            XCTAssertEqual((city["paint"] as? [String: Any])?["text-halo-color"] as? String, land)
        }
    }

    /// Every label is a name the app puts in the player's language
    /// (``OpenStreetMapBase/labelText(in:isJapan:)``), in a bundled font; the most
    /// important labels are the highest layers, placed first.
    func testLabelsAreNamesInTheBundledFonts() throws {
        let labels = try Self.layers().filter { $0["type"] as? String == "symbol" }
        XCTAssertFalse(labels.isEmpty)
        for label in labels {
            let layout = try XCTUnwrap(label["layout"] as? [String: Any])
            XCTAssertTrue(OpenStreetMapBase.showsName(layout["text-field"] as Any), "\(label["id"] ?? "")")
            let fonts = try XCTUnwrap(layout["text-font"] as? [String])
            XCTAssertTrue(fonts.allSatisfy(BaseMapStyle.fonts.contains), "\(fonts)")
        }
        XCTAssertEqual(labels.last?["id"] as? String, "place-city")
        // The style's labels after its other layers: the railways go under
        // the first of them, over the roads.
        let all = try Self.layers()
        let firstLabel = try XCTUnwrap(all.firstIndex { $0["type"] as? String == "symbol" })
        XCTAssertTrue(all[firstLabel...].allSatisfy { $0["type"] as? String == "symbol" })
    }

    /// Decision 189: the app keeps the map's labels off the real railways,
    /// so a place's name with no room where it is moves beside the place,
    /// on it first; names along roads and rivers stay on their lines.
    func testPlaceNamesMoveAsideRatherThanHide() throws {
        let labels = try Self.layers().filter { $0["type"] as? String == "symbol" }
        let places = labels.filter { ($0["source-layer"] as? String) == "place" }
        XCTAssertEqual(places.count, 7)
        for label in labels {
            let layout = try XCTUnwrap(label["layout"] as? [String: Any])
            let anchors = layout["text-variable-anchor"] as? [String]
            if layout["symbol-placement"] as? String == "line" {
                XCTAssertNil(anchors, "\(label["id"] ?? "")")
            } else {
                XCTAssertEqual(anchors?.first, "center", "\(label["id"] ?? "")")
                XCTAssertEqual(anchors?.count, 9)
                XCTAssertEqual(layout["text-radial-offset"] as? Double, 0.8)
            }
        }
    }

    /// Taiwan's hills are shaded from the game's own heights, as the
    /// `Railway/` reference's `landscape-hillshade`: a Terrarium source of
    /// 512-pixel tiles, lit from the north-west, over the woods and parks
    /// and under the water and roads. Without the terrain, or out of
    /// Taiwan, there is no shading.
    func testTaiwansHillsAreShadedFromTheGamesHeights() throws {
        let style = BaseMapStyle.style(
            tiles: .bundled(pmtiles: "file:///app/BaseMap/taiwan.pmtiles"), dark: false, glyphs: Self.glyphs,
            terrain: "file:///app/BaseMap/taiwan_terrain.pmtiles"
        )
        let sources = try XCTUnwrap(style["sources"] as? [String: [String: Any]])
        let terrain = try XCTUnwrap(sources["terrain"])
        XCTAssertEqual(terrain["type"] as? String, "raster-dem")
        XCTAssertEqual(terrain["url"] as? String, "pmtiles://file:///app/BaseMap/taiwan_terrain.pmtiles")
        XCTAssertEqual(terrain["encoding"] as? String, "terrarium")
        XCTAssertEqual(terrain["tileSize"] as? Int, 512)
        XCTAssertEqual(terrain["attribution"] as? String, BaseMapStyle.taiwanTerrainAttribution)
        XCTAssertTrue(BaseMapStyle.terrainAttribution(forCityName: "hongkong").contains("CSDI"))
        XCTAssertTrue(BaseMapStyle.terrainAttribution(forCityName: "fukuoka").contains("国土地理院"))
        XCTAssertTrue(BaseMapStyle.terrainAttribution(forCityName: "kansai").contains("国土地理院"))
        XCTAssertTrue(BaseMapStyle.terrainAttribution(forCityName: "rovaniemi").contains("MML"))
        let layers = try XCTUnwrap(style["layers"] as? [[String: Any]])
        let ids = layers.compactMap { $0["id"] as? String }
        let shade = try XCTUnwrap(ids.firstIndex(of: "hillshade"))
        XCTAssertEqual(ids[shade - 1], "park")
        XCTAssertEqual(ids[shade + 1], "water")
        let paint = try XCTUnwrap(layers[shade]["paint"] as? [String: Any])
        XCTAssertEqual(paint["hillshade-exaggeration"] as? Double, 0.42)
        XCTAssertEqual(paint["hillshade-illumination-direction"] as? Int, 315)
        XCTAssertEqual(layers[shade]["source"] as? String, "terrain")

        XCTAssertFalse(try Self.layers(.bundled(pmtiles: "file:///app/BaseMap/taiwan.pmtiles")).contains { $0["id"] as? String == "hillshade" })
        XCTAssertNil((BaseMapStyle.style(tiles: .openFreeMap, dark: true, glyphs: Self.glyphs)["sources"] as? [String: Any])?["terrain"])
    }

    /// `Ci/`'s `osmSensitiveFacilityLabelFilter`, on road names.
    func testRoadNamesHideSensitiveSites() throws {
        let filter = BaseMapStyle.sensitiveFacilityLabelFilter()
        let text = String(decoding: try JSONSerialization.data(withJSONObject: filter), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix(#"["!",["any",["in",["to-string",["coalesce",["get","class"],""]],["literal",["military","barracks""#))
        for field in ["subclass", "amenity", "landuse", "man_made", "power", "generator:source"] {
            XCTAssertTrue(text.contains(#"["get","\#(field)"]"#), field)
        }
        for id in ["road-label", "road-label-minor"] {
            let label = try XCTUnwrap(try Self.layers().first { $0["id"] as? String == id })
            let filterText = String(decoding: try JSONSerialization.data(withJSONObject: label["filter"] as Any), as: UTF8.self)
            XCTAssertTrue(filterText.contains(text), id)
        }
    }

    // MARK: - Which tiles

    /// Taiwan's tiles where Taiwan's land is within 2 km of the map's
    /// middle: the main island, Penghu, Kinmen and Matsu, even a middle on
    /// a river; not Xiamen, though Kinmen is in sight, nor the open strait
    /// or elsewhere; OpenFreeMap's without the water grid.
    /// Decision 991: each part of a city's map is a source of its own,
    /// drawn by a copy of every tile layer right after the layer, so the
    /// parts' water lies under all their roads and the order is kept.
    func testThePartsOfACitysMapAreDrawnLayerByLayer() throws {
        let whole = BaseMapStyle.style(tiles: .bundled(pmtiles: "file:///a/basemap.pmtiles"), dark: false, glyphs: Self.glyphs)
        let cut = BaseMapStyle.style(
            tiles: .bundled(pmtiles: "file:///a/basemap.pmtiles"), dark: false, glyphs: Self.glyphs,
            parts: ["file:///b/basemap.pmtiles", "file:///c/basemap.pmtiles"]
        )
        let sources = try XCTUnwrap(cut["sources"] as? [String: Any])
        XCTAssertEqual((sources["openmaptiles-1"] as? [String: Any])?["url"] as? String, "pmtiles://file:///b/basemap.pmtiles")
        XCTAssertEqual((sources["openmaptiles-2"] as? [String: Any])?["url"] as? String, "pmtiles://file:///c/basemap.pmtiles")
        let before = try XCTUnwrap(whole["layers"] as? [[String: Any]]), after = try XCTUnwrap(cut["layers"] as? [[String: Any]])
        let tileLayers = before.filter { $0["source"] as? String == "openmaptiles" }
        XCTAssertFalse(tileLayers.isEmpty)
        XCTAssertEqual(after.count, before.count + 2 * tileLayers.count)
        // The layers as they were, each tile layer followed by its parts'.
        let ids = after.compactMap { $0["id"] as? String }
        let original = before.compactMap { $0["id"] as? String }
        XCTAssertEqual(ids.filter(Set(original).contains), original)
        for layer in tileLayers {
            let id = try XCTUnwrap(layer["id"] as? String)
            let at = try XCTUnwrap(ids.firstIndex(of: id))
            XCTAssertEqual(Array(ids[at...].prefix(3)), [id, "\(id)-1", "\(id)-2"])
            XCTAssertEqual(after[at + 2]["source"] as? String, "openmaptiles-2")
        }
    }

    func testOnlyMapsInTaiwanDrawTheBundledTiles() throws {
        func draws(_ latitude: Double, _ longitude: Double, water: WaterGrid? = BaseMapStyleTests.water) throws -> Bool {
            BaseMapStyle.drawsTaiwan(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)), water: water)
        }
        XCTAssertTrue(try draws(25.047_9, 121.517_0), "Taipei")
        XCTAssertTrue(try draws(25.068_0, 121.497_0), "the Tamsui river at Taipei")
        XCTAssertTrue(try draws(25.025_7, 121.737_7), "Pingxi")
        XCTAssertTrue(try draws(23.569_0, 119.579_0), "Penghu")
        XCTAssertTrue(try draws(24.432_0, 118.317_0), "Kinmen")
        XCTAssertTrue(try draws(26.160_0, 119.950_0), "Matsu")
        XCTAssertTrue(try draws(22.639_5, 120.302_5), "Kaohsiung")
        XCTAssertFalse(try draws(24.479_8, 118.081_9), "Xiamen")
        XCTAssertFalse(try draws(24.000_0, 119.500_0), "the strait")
        XCTAssertFalse(try draws(35.681_2, 139.767_1), "Tokyo")
        XCTAssertFalse(try draws(25.047_9, 121.517_0, water: nil), "no water grid")
    }

    // MARK: - The bundled files

    /// The tiles the app bundles: a PMTiles v3 archive of gzipped vector
    /// tiles, zooms 0–14, round all of Taiwan's land.
    func testTheBundledTilesAreTaiwans() throws {
        let file = Self.resources.appendingPathComponent("BaseMap/taiwan.pmtiles")
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let header = try XCTUnwrap(try handle.read(upToCount: 127))
        XCTAssertEqual(header.count, 127)
        XCTAssertEqual(String(decoding: header.prefix(7), as: UTF8.self), "PMTiles")
        let bytes = [UInt8](header)
        func int32(_ at: Int) -> Double {
            let raw = UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
            return Double(Int32(bitPattern: raw)) / 10_000_000
        }
        XCTAssertEqual(bytes[7], 3, "version")
        XCTAssertEqual(bytes[97], 2, "gzipped directories")
        XCTAssertEqual(bytes[98], 2, "gzipped tiles")
        XCTAssertEqual(bytes[99], 1, "vector tiles")
        XCTAssertEqual(bytes[100], 0, "first zoom")
        XCTAssertEqual(bytes[101], 14, "last zoom")
        let (west, south, east, north) = (int32(102), int32(106), int32(110), int32(114))
        XCTAssertLessThan(west, 118.1, "Kinmen")
        XCTAssertGreaterThan(east, 122.1, "the east coast")
        XCTAssertLessThan(south, 21.8, "Orchid Island")
        XCTAssertGreaterThan(north, 26.4, "Matsu")
    }

    /// The terrain the app bundles: a PMTiles v3 archive of PNG tiles
    /// (Terrarium heights), zooms 0–9, over the heights' grid.
    func testTheBundledTerrainIsTheGamesHeights() throws {
        let file = Self.resources.appendingPathComponent("BaseMap/taiwan_terrain.pmtiles")
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let bytes = [UInt8](try XCTUnwrap(try handle.read(upToCount: 127)))
        XCTAssertEqual(String(decoding: bytes.prefix(7), as: UTF8.self), "PMTiles")
        XCTAssertEqual(bytes[7], 3, "version")
        XCTAssertEqual(bytes[98], 1, "uncompressed tiles")
        XCTAssertEqual(bytes[99], 2, "PNG tiles")
        XCTAssertEqual(bytes[100], 0, "first zoom")
        XCTAssertEqual(bytes[101], 9, "last zoom")
    }

    /// Every font the style asks for has the ranges of Latin and of
    /// punctuation with glyphs in them; a range of only Chinese, which
    /// MapLibre draws with the device's font, has no file.
    func testTheBundledGlyphsHaveLatinAndPunctuation() throws {
        let fonts = Self.resources.appendingPathComponent("BaseMap/fonts")
        for font in BaseMapStyle.fonts {
            for range in ["0-255", "256-511", "8192-8447"] {
                let file = fonts.appendingPathComponent(font).appendingPathComponent("\(range).pbf")
                let size = try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int)
                XCTAssertGreaterThan(size, 10_000, "\(font) \(range)")
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: fonts.appendingPathComponent(font).appendingPathComponent("19968-20223.pbf").path))
            // An unexpected script finds a file, even an empty one.
            XCTAssertTrue(FileManager.default.fileExists(atPath: fonts.appendingPathComponent(font).appendingPathComponent("1024-1279.pbf").path))
        }
    }

    // MARK: - Style file cache (decision 1242, REVIEW-L48 P2-1)

    /// Downloading a prefecture pack deletes the base-only hashed JSON file on
    /// disk; deleting that prefecture pack in the same launch to return to the
    /// original combination must prune/reject the stale `written` entry and
    /// write a live style file instead of returning a deleted path.
    func testStyleFileAddressSurvivesPrefectureDownloadAndRemovalRoundTrip() throws {
        let caches = FileManager.default.temporaryDirectory
            .appendingPathComponent("BaseMapStyleCacheTests \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: caches) }

        let baseTiles = URL(fileURLWithPath: "/packs/fukuoka/basemap.pmtiles")
        let terrain = URL(fileURLWithPath: "/packs/fukuoka/terrain.pmtiles")
        let sagaTiles = URL(fileURLWithPath: "/packs/fukuoka-saga/basemap.pmtiles")
        var written: [String: String] = [:]

        let baseOnlyAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: .init(name: "fukuoka", tiles: baseTiles, terrain: terrain, parts: []),
            dark: false,
            glyphs: Self.glyphs
        ))
        let baseOnlyURL = try XCTUnwrap(URL(string: baseOnlyAddress))
        XCTAssertTrue(FileManager.default.fileExists(atPath: baseOnlyURL.path))

        // Cache hit keeps returning the existing file when nothing changed.
        XCTAssertEqual(
            BaseMapStyle.styleFileAddress(
                in: caches,
                written: &written,
                taiwan: false,
                city: .init(name: "fukuoka", tiles: baseTiles, terrain: terrain, parts: []),
                dark: false,
                glyphs: Self.glyphs
            ),
            baseOnlyAddress
        )

        // Unrelated city/mode style cached alongside Fukuoka must stay intact.
        let darkWithBaseAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: .init(name: "fukuoka", tiles: baseTiles, terrain: terrain, parts: []),
            dark: true,
            glyphs: Self.glyphs
        ))
        let darkWithBaseURL = try XCTUnwrap(URL(string: darkWithBaseAddress))
        XCTAssertTrue(FileManager.default.fileExists(atPath: darkWithBaseURL.path))

        // Step 2: download Saga prefecture -> writes new hash and deletes old light JSON.
        let withSagaAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: .init(name: "fukuoka", tiles: baseTiles, terrain: terrain, parts: [sagaTiles]),
            dark: false,
            glyphs: Self.glyphs
        ))
        XCTAssertNotEqual(withSagaAddress, baseOnlyAddress)
        let withSagaURL = try XCTUnwrap(URL(string: withSagaAddress))
        XCTAssertTrue(FileManager.default.fileExists(atPath: withSagaURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: baseOnlyURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: darkWithBaseURL.path), "other mode file stays intact")
        XCTAssertFalse(written.values.contains(baseOnlyAddress), "deleted file key must be pruned from written cache")
        XCTAssertTrue(written.values.contains(darkWithBaseAddress), "other mode cache key stays intact")

        // Step 3: remove Saga prefecture returning to base-only combination.
        let roundTripAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: .init(name: "fukuoka", tiles: baseTiles, terrain: terrain, parts: []),
            dark: false,
            glyphs: Self.glyphs
        ))
        XCTAssertEqual(roundTripAddress, baseOnlyAddress)
        XCTAssertTrue(FileManager.default.fileExists(atPath: baseOnlyURL.path), "returning to base-only must recreate the file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: withSagaURL.path))
        XCTAssertFalse(written.values.contains(withSagaAddress))
    }

    /// Even if an external cleanup deletes a cached style JSON from disk
    /// without going through `styleFileAddress`, `cachedStyleFileAddress`
    /// verifies existence on disk before returning a hit and evicts missing keys.
    func testCachedStyleFileAddressEvictsMissingFileFromWrittenCache() throws {
        let caches = FileManager.default.temporaryDirectory
            .appendingPathComponent("BaseMapStyleEvictTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: caches) }

        var written: [String: String] = [:]
        let initialAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: nil,
            dark: false,
            glyphs: Self.glyphs
        ))
        let initialURL = try XCTUnwrap(URL(string: initialAddress))
        try FileManager.default.removeItem(at: initialURL)

        let descriptor = BaseMapStyle.styleFileDescriptor(taiwan: false, city: nil, dark: false)
        XCTAssertNil(BaseMapStyle.cachedStyleFileAddress(forKey: descriptor.key, in: &written))
        XCTAssertNil(written[descriptor.key], "stale entry must be removed when file is missing")

        let rewrittenAddress = try XCTUnwrap(BaseMapStyle.styleFileAddress(
            in: caches,
            written: &written,
            taiwan: false,
            city: nil,
            dark: false,
            glyphs: Self.glyphs
        ))
        XCTAssertEqual(rewrittenAddress, initialAddress)
        XCTAssertTrue(FileManager.default.fileExists(atPath: initialURL.path))
    }

    func testObsoleteStyleFileNamesMatchesOnlySameCityAndModeHashedFiles() {
        let existing = [
            "BaseMapStyle-fukuoka-light-1111.json",
            "BaseMapStyle-fukuoka-light-2222.json",
            "BaseMapStyle-fukuoka-dark-1111.json",
            "BaseMapStyle-hongkong-light-1111.json",
            "BaseMapStyle-taiwan-light.json",
            "BaseMapStyle-fukuoka-light-1111.json.bak",
            "other.json",
        ]
        let obsolete = BaseMapStyle.obsoleteStyleFileNames(
            in: existing,
            keeping: "BaseMapStyle-fukuoka-light-2222.json",
            basePrefix: "BaseMapStyle-fukuoka-light"
        )
        XCTAssertEqual(obsolete, ["BaseMapStyle-fukuoka-light-1111.json"])
    }
}
