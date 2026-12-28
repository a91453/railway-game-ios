import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2313: each region's lane widths, street lights and traffic.
final class Map3DStreetRegionalTrafficTests: XCTestCase {
    private static let regions: [Map3DStreetRegion] = [.taiwan, .japan, .hongKong, .finland]
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: Lanes

    func testEveryRegionsLaneWidths() {
        let table: [(kinds: [Map3DBaseMap.RoadKind], widths: [Float])] = [
            ([.motorway, .trunk], [3.50, 3.50, 3.65, 3.75]), ([.primary, .secondary], [3.25, 3.25, 3.40, 3.50]),
            ([.tertiary, .minor], [3.00, 3.00, 3.40, 3.25]), ([.service], [2.80, 2.75, 2.75, 2.75]),
        ]
        XCTAssertEqual(Set(table.flatMap(\.kinds)), Set(Map3DBaseMap.RoadKind.allCases))
        for (kinds, widths) in table {
            for kind in kinds { XCTAssertEqual(Self.regions.map { $0.laneWidth(kind) }, widths, "\(kind)") }
        }
    }

    /// The roads the map draws keep the number of lanes they had, each as
    /// wide as the region's or, where the road is short, its share.
    func testTheDrawnRoadsKeepTheirLanes() {
        for region in Self.regions {
            for kind in Map3DBaseMap.RoadKind.allCases {
                for ramp in [false, true] {
                    let width = Double(kind.width(ramp: ramp))
                    let lanes = Map3DRoadMarkings.lanes(oneWayWidth: width, region: region, kind: kind)
                    XCTAssertEqual(lanes.count, Map3DRoadMarkings.lanes(oneWayWidth: width), "\(region) \(kind) ramp \(ramp)")
                    XCTAssertLessThanOrEqual(lanes.width, Double(region.laneWidth(kind)))
                    XCTAssertLessThanOrEqual(lanes.width * Double(lanes.count), width + 1e-9)
                }
            }
        }
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 2, region: .finland, kind: .motorway).count, 1)
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 40, region: .taiwan, kind: .service).count, 3)
        // Where a region's lanes are narrower, a road of one width has more.
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 6, region: .taiwan, kind: .minor).count, 2)
        XCTAssertEqual(Map3DRoadMarkings.lanes(oneWayWidth: 6, region: .hongKong, kind: .minor).count, 1)
    }

    func testTheLaneLinesStandALaneApart() {
        let road = [Map3DBaseMap.Point(x: 0, z: 0), Map3DBaseMap.Point(x: 100, z: 0)]
        for (region, lane) in zip(Self.regions, [3.50, 3.50, 3.65, 3.75]) {
            let lines = Set(Map3DRoadMarkings.laneLines(along: road, width: 13, region: region, kind: .motorway).map { ($0[0].z * 1_000).rounded() / 1_000 })
            XCTAssertEqual(lines, [-lane / 2, lane / 2], "\(region)")
        }
    }

    // MARK: Street lights

    func testTheLightsColours() {
        XCTAssertEqual(Self.regions.map(\.mainLampLight.kelvin), [3_000, 4_500, 3_000, 3_000])
        XCTAssertEqual(Map3DLampLight.sodium.kelvin, 2_100)
        XCTAssertEqual(Map3DLampLight.warmLED.colour, Map3DProp.lampLight, "the light every map had")
        // The others are the warm white times how a black body differs from
        // its 3000 K (Tanner Helland's fit of its sRGB, 1000–6600 K).
        func body(_ light: Map3DLampLight) -> [Double] {
            let t = Double(light.kelvin) / 100
            return [255, 99.4708025861 * log(t) - 161.1195681661, 138.5177312231 * log(t - 10) - 305.0447927307]
        }
        func channels(_ colour: UInt32) -> [Double] { [0, 8, 16].map { Double((colour >> UInt32($0)) & 0xFF) } }
        for light in [Map3DLampLight.coolLED, .sodium] {
            var expected = zip(zip(body(light), body(.warmLED)), channels(Map3DProp.lampLight)).map { $0.0 / $0.1 * $1 }
            let top = expected.max()!
            expected = expected.map { $0 / top * 255 }
            for (made, wanted) in zip(channels(light.colour), expected) { XCTAssertEqual(made, wanted, accuracy: 1.5, "\(light)") }
        }
        // Japan's is cool (more blue than red), the others' warm.
        XCTAssertGreaterThan(channels(Map3DLampLight.coolLED.colour)[2], channels(Map3DLampLight.coolLED.colour)[0])
        for light in [Map3DLampLight.warmLED, .sodium] { XCTAssertGreaterThan(channels(light.colour)[0], channels(light.colour)[2] + 60) }
        // The heads keep their colours in the look.
        XCTAssertEqual(Map3DLampLight.warmLED.head, Map3DColor.rgb(0xFFC86B))
        for light in [Map3DLampLight.coolLED, .sodium] { XCTAssertEqual(Map3DLook.colour(light.head), light.head) }
        XCTAssertEqual(Set(Map3DLampLight.allCases.map(\.head)).count, 3)
    }

    /// The share of the stretches under sodium, the same every time, and a
    /// stretch all of one light.
    func testTheOldStretchesAreSodium() {
        let kinds: [Map3DBaseMap.RoadKind] = [.trunk, .primary, .tertiary]
        for region in Self.regions {
            for kind in kinds {
                var sodium = 0
                for x in Int32(-60)..<60 {
                    for z in Int32(-60)..<60 {
                        let light = region.lampLight(kind, at: (x * 256, z * 256))
                        XCTAssertTrue(light == .sodium || light == region.mainLampLight)
                        if light == .sodium { sodium += 1 }
                        if x % 20 == 0, z % 20 == 0 {
                            XCTAssertEqual(region.lampLight(kind, at: (x * 256 + 255, z * 256 + 255)), light, "one light a stretch")
                            XCTAssertEqual(region.lampLight(kind, at: (x * 256, z * 256)), light, "no flicker")
                        }
                    }
                }
                XCTAssertEqual(Float(sodium) / 14_400, region.sodiumShare(kind), accuracy: 0.012, "\(region) \(kind)")
            }
        }
        XCTAssertEqual(Map3DStreetRegion.taiwan.sodiumShare(.primary), 0.10)
        XCTAssertEqual(Map3DStreetRegion.hongKong.sodiumShare(.primary), 0.10)
        XCTAssertLessThan(Map3DStreetRegion.japan.sodiumShare(.primary), Map3DStreetRegion.japan.sodiumShare(.trunk))
        XCTAssertEqual(Map3DStreetRegion.finland.sodiumShare(.trunk), 0)
    }

    /// The face laid under a head of another light: level, facing down, just
    /// under the model's own, over the road.
    func testTheLitFaceUnderAHead() throws {
        for (lens, reach, model) in [(Map3DLampLens.street, Map3DProp.lampReach, Map3DProp.lamp.model()),
                                     (Map3DLampLens.japanesePole, Map3DJapanStreet.lampReach, try XCTUnwrap(Map3DJapanStreet.model(.poleLamp)))] {
            let lens = try XCTUnwrap(lens)
            let lowest = try XCTUnwrap(model.vertices.filter(\.glows).map(\.z).min())
            XCTAssertEqual(lens.height, lowest - 0.03, accuracy: 1e-4)
            let instance = Map3DInstance.prop(0, at: Map3DPoint(10, 1, 20), forward: Map3DPoint(1, 0, 0), scale: 1, tint: Map3DLampLight.coolLED.head)
            XCTAssertEqual(Map3DLampLight(of: instance), .coolLED)
            let corners = Array(lens.corners(of: instance).reversed())
            XCTAssertTrue(corners.allSatisfy { abs($0.y - 1 - lens.height) < 1e-4 })
            let normal = try XCTUnwrap((corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized)
            XCTAssertLessThan(normal.y, -0.99, "seen from below")
            XCTAssertEqual(corners.map(\.z).reduce(0, +) / 4, 20 - reach, accuracy: 0.3, "over the road")
        }
        XCTAssertNil(Map3DLampLens(Map3DProp.pole.model()), "a pole has no light")
        XCTAssertEqual(Map3DLampLight(of: .prop(0, at: .zero, forward: Map3DPoint(1, 0, 0), scale: 1, tint: Map3DColor.rgb(0xFFFFFF))), .warmLED)
    }

    /// A wet road gives back its region's light; with none told, the warm
    /// white; snow mirrors nothing and scatters the most.
    func testTheWetRoadsReflection() {
        for region in Self.regions {
            let wet = Map3DWetSurface.lampReflection(region.mainLampLight, wet: 1)
            XCTAssertEqual(wet.colour, region.mainLampLight.colour, "\(region)")
            XCTAssertGreaterThan(wet.mirror, 0.5)
        }
        XCTAssertNotEqual(Map3DWetSurface.lampReflection(Map3DStreetRegion.japan.mainLampLight, wet: 1).colour,
                          Map3DWetSurface.lampReflection(Map3DStreetRegion.taiwan.mainLampLight, wet: 1).colour)
        XCTAssertEqual(Map3DWetSurface.lampReflection(wet: 1).colour, Map3DProp.lampLight)
        let dry = Map3DWetSurface.lampReflection(wet: 0), wet = Map3DWetSurface.lampReflection(wet: 1)
        XCTAssertEqual(dry.mirror, 0)
        XCTAssertLessThan(wet.scatter, dry.scatter)
        let snow = Map3DWetSurface.lampReflection(Map3DStreetRegion.finland.mainLampLight, wet: 1, snow: 1)
        XCTAssertEqual(snow.mirror, 0)
        XCTAssertGreaterThan(snow.scatter, dry.scatter * 5)
    }

    /// The scenes themselves: each light's pool in its own colour, Japan's
    /// cool and Taiwan's warm, old stretches' sodium, and a lit face under
    /// each head that is not warm.
    func testTheScenesLights() throws {
        func scene(_ file: String, _ latitude: Double, _ longitude: Double) throws -> Map3DScene {
            let tiles = try BaseMapTiles(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/\(file).pmtiles"),
                                                    options: .alwaysMapped))
            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude))
            return Map3DScene(world: GameWorld.newGame(anchor: anchor), baseMap: tiles, cityTiles: [])
        }
        for (file, latitude, longitude, main) in [("BaseMap/taiwan", 25.0478, 121.5170, Map3DLampLight.warmLED), ("MapPacks/fukuoka/basemap", 33.5902, 130.4207, .coolLED)] {
            let scene = try scene(file, latitude, longitude)
            var pools: [UInt32: Int] = [:]
            for vertex in scene.chunks.flatMap(\.shadows.vertices) where vertex.color >> 24 > 0 && vertex.color & 0x00FF_FFFF != 0 {
                pools[vertex.color & 0x00FF_FFFF, default: 0] += 1
            }
            let own = pools[main.colour & 0x00FF_FFFF] ?? 0, sodium = pools[Map3DLampLight.sodium.colour & 0x00FF_FFFF] ?? 0
            XCTAssertGreaterThan(own, 100, file)
            XCTAssertGreaterThan(sodium, 0, file)
            XCTAssertLessThan(sodium * 4, own, file)
            let lit = scene.chunks.flatMap { $0.mesh.vertices }.filter(\.glows)
            XCTAssertTrue(lit.contains { $0.color == Map3DLampLight.sodium.head && $0.ny < -0.9 }, file)
            XCTAssertEqual(lit.contains { $0.color == Map3DLampLight.coolLED.head }, main == .coolLED, file)
        }
    }

    // MARK: Traffic

    private func lane(seed: Int32, taipei: Bool = false, buses: Bool = false, perHundred: Float = 6) throws -> Map3DStreetLife.Lane {
        let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(2_000, 0, 0)]))
        var lane = Map3DStreetLife.Lane(path: path, half: 5, twoWay: true, speed: 11, perHundred: perHundred, scooters: true, seed: (seed, 7), buses: buses)
        lane.taipei = taipei
        return lane
    }

    /// The share of each model among the drawn vehicles, those riding
    /// beside another counted, over 20,000 places; decision 2336: a lorry
    /// is drawn from the prototypes, no model of the pack's.
    private func mix(_ region: Map3DStreetRegion, taipei: Bool = false) throws -> (share: (Map3DStreetModel) -> Float, scooters: Float, taxis: Set<UInt32>) {
        var counts: [Map3DStreetModel: Int] = [:], taxis = Set<UInt32>(), lorries = 0
        for seed in Int32(0)..<100 {
            let lane = try lane(seed: seed &* 997, taipei: taipei)
            for index in 0..<200 {
                let vehicle = Map3DStreetLife.vehicle(index, of: 200, lane: lane, direction: 1, spacing: 20, buses: false, besides: true, region: region)
                if vehicle.kind == .heavyTruck { lorries += 1 } else { counts[vehicle.model, default: 0] += 1 }
                if let beside = vehicle.beside { counts[beside.model, default: 0] += 1 }
                if vehicle.model == .yellowTaxi { taxis.insert(vehicle.tint) }
            }
        }
        let all = Float(counts.values.reduce(lorries, +)), made = counts
        return ({ Float(made[$0] ?? 0) / all }, Float(counts.filter(\.key.isScooter).values.reduce(0, +)) / all, taxis)
    }

    /// Decision 2336's table (``Map3DTrafficMix``) on roads without buses.
    func testEachRegionsTraffic() throws {
        let hongKong = try mix(.hongKong)
        for (model, share) in [(Map3DStreetModel.car, Float(0.38 / 0.94)), (.suv, 0.15 / 0.94), (.taxi, 0.17 / 0.94), (.minibus, 0.015 / 0.94), (.van, 0.155 / 0.94)] {
            XCTAssertEqual(hongKong.share(model), share, accuracy: 0.015, "Hong Kong \(model)")
        }
        XCTAssertEqual(hongKong.scooters, 0.04 / 0.94, accuracy: 0.01)

        let taipei = try mix(.taiwan, taipei: true), taiwan = try mix(.taiwan)
        XCTAssertEqual(taipei.scooters, 0.46, accuracy: 0.02)
        XCTAssertEqual(taiwan.scooters, 0.57, accuracy: 0.02)
        XCTAssertEqual(taipei.share(.yellowTaxi), 0.07, accuracy: 0.01)
        XCTAssertEqual(taiwan.share(.yellowTaxi), 0.02, accuracy: 0.007)
        XCTAssertEqual(taiwan.taxis, [Map3DStreetLife.carPaints[7]])

        let japan = try mix(.japan)
        XCTAssertEqual(japan.share(.keiWagon) + japan.share(.keiTruck), 0.25 / 0.97, accuracy: 0.02)
        XCTAssertEqual(japan.share(.yellowTaxi), 0.06 / 0.97, accuracy: 0.01)
        XCTAssertEqual(japan.scooters, 0.03, accuracy: 0.01)
        XCTAssertEqual(japan.taxis, Set(Map3DTaxis.japanPaints))

        let finland = try mix(.finland)
        XCTAssertEqual(finland.scooters, 0)
        for (model, share) in [(Map3DStreetModel.suv, Float(0.30 / 0.98)), (.car, 0.48 / 0.98), (.van, 0.11 / 0.98), (.yellowTaxi, 0.03 / 0.98)] {
            XCTAssertEqual(finland.share(model), share, accuracy: 0.015, "Finland \(model)")
        }
        XCTAssertEqual(finland.taxis, Set(Map3DTaxis.finlandPaints))
        XCTAssertFalse(japan.taxis.union(finland.taxis).contains(Map3DStreetLife.carPaints[7]), "yellow is Taiwan's")
    }

    // MARK: Density

    func testTheFourDensities() throws {
        XCTAssertEqual(Map3DTrafficDensity.allCases.map(\.rawValue), [0, 16, 40, 60])
        XCTAssertEqual(Map3DTrafficDensity.allCases.map(\.multiplier), [0, 0.4, 1, 1.5])
        let lane = try lane(seed: 3, perHundred: 4)
        XCTAssertNil(Map3DStreetLife.places(on: lane, density: .none))
        XCTAssertEqual(Map3DTrafficDensity.allCases.map { Map3DStreetLife.places(on: lane, density: $0)?.count ?? 0 }, [0, 32, 80, 120])
        // The default is the traffic as it was, and no car is nearer than
        // 9 m to the next however dense.
        XCTAssertEqual(Map3DStreetLife.places(on: lane)?.count, 80)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(Map3DStreetLife.places(on: try self.lane(seed: 3, perHundred: 11), density: .busy)).spacing, 9)
        // Buses keep the room they need.
        let bus = try self.lane(seed: 3, buses: true, perHundred: 4)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(Map3DStreetLife.places(on: bus, density: .busy)).spacing, Map3DStreetLife.busSpacing)
    }

    /// Decision 2330: the vehicles each way, a row a road and a column a
    /// density. Android's `Map3DTrafficDensityTest` holds the same table.
    func testTheVehiclesOfARoadAtEachDensity() throws {
        var rows: [String] = []
        for length: Float in [45, 333, 2_000] {
            for perHundred: Float in [1.2, 4, 11] {
                for buses in [false, true] {
                    var lane = try lane(seed: 3, buses: buses, perHundred: perHundred)
                    lane.path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 0, 0), Map3DPoint(length, 0, 0)]))
                    rows.append(Map3DTrafficDensity.allCases.map { "\(Map3DStreetLife.places(on: lane, density: $0)?.count ?? 0)" }.joined(separator: " "))
                }
            }
        }
        XCTAssertEqual(rows, [
            "0 0 1 1", "0 0 1 1", "0 1 2 3", "0 1 2 2", "0 2 5 5", "0 2 5 5",
            "0 2 4 6", "0 2 4 6", "0 5 13 20", "0 5 13 19", "0 15 37 37", "0 15 37 37",
            "0 10 24 36", "0 10 24 36", "0 32 80 120", "0 32 80 117", "0 88 220 222", "0 88 220 222",
        ])
    }

    func testTheStreetsAtEachDensity() throws {
        var signalled = try lane(seed: 5, perHundred: 3)
        signalled.stops = [Map3DStreetLife.Stop(at: 1_000, direction: 1, road: .main, group: 0, kind: .primary)]
        signalled.schedules = Map3DStreetLife.schedules(of: signalled)
        var life = Map3DStreetLife()
        life.lanes = [signalled]
        XCTAssertEqual(life.density, .normal)
        func drawn(_ life: Map3DStreetLife, signals: Double?) -> [[Float]] {
            life.frame(target: Map3DPoint(1_000, 0, 0), distance: 1_200, time: 50, detail: .full, activity: .init(),
                       limits: Map3DStreetLimits(people: 0, vehicles: 10_000, buses: 30), signals: signals).instances.map(\.floats)
        }
        for signals in [nil, 50.0] {
            let counts = Map3DTrafficDensity.allCases.map { drawn(life.at(density: $0), signals: signals).count }
            XCTAssertEqual(counts[0], 0)
            XCTAssertEqual(counts, counts.sorted(), "\(counts)")
            XCTAssertEqual(Set(counts).count, 4, "\(counts)")
            XCTAssertEqual(drawn(life.at(density: .busy).at(density: .normal), signals: signals), drawn(life, signals: signals), "back as it was")
        }
    }
    // MARK: The setting (decision 2330)

    func testTheChoiceKeptOnTheDevice() throws {
        let suite = "Map3DStreetRegionalTrafficTests.density"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.removePersistentDomain(forName: suite)
        XCTAssertEqual(Map3DTrafficDensity.key, "map3D.trafficDensity")
        XCTAssertEqual(Map3DTrafficDensity.chosen(in: defaults), .normal, "before the player picks one")
        for density in Map3DTrafficDensity.allCases {
            defaults.set(density.rawValue, forKey: Map3DTrafficDensity.key)
            XCTAssertEqual(Map3DTrafficDensity.chosen(in: defaults), density)
        }
        for other in [41 as Any, "busy"] {
            defaults.set(other, forKey: Map3DTrafficDensity.key)
            XCTAssertEqual(Map3DTrafficDensity.chosen(in: defaults), .normal, "\(other)")
        }
    }

    func testTheSettingsWords() {
        XCTAssertEqual(Map3DTrafficDensity.allCases.map { $0.name(in: .traditionalChinese) }, ["關閉", "稀疏", "標準", "繁忙"])
        XCTAssertEqual(Map3DTrafficDensity.allCases.map { $0.name(in: .english) }, ["Off", "Sparse", "Standard", "Heavy"])
        XCTAssertEqual(Map3DTrafficDensity.allCases.map { $0.name(in: .japanese) }, ["オフ", "少なめ", "標準", "多め"])
        for words in [Map3DTrafficDensity.settingTitle(in:), Map3DTrafficDensity.settingFooter(in:)] {
            XCTAssertEqual(Set([DisplayLanguage.english, .traditionalChinese, .japanese].map(words)).count, 3)
        }
    }

    func testTheSettingsAndTheMapAreHookedUp() throws {
        let views = Self.root.appendingPathComponent("RailwayGameApp/Views")
        let settings = try String(contentsOf: views.appendingPathComponent("SettingsView.swift"), encoding: .utf8)
        for part in ["@AppStorage(Map3DTrafficDensity.key) private var trafficDensity: Map3DTrafficDensity = .normal", "Picker(selection: $trafficDensity)",
                     "\"settings.map3DTrafficDensity\"", "Map3DTrafficDensity.settingFooter(in: language)"] {
            XCTAssertTrue(settings.contains(part), part)
        }
        let feed = try String(contentsOf: views.appendingPathComponent("Map3D/Map3DTrainFeed.swift"), encoding: .utf8)
        XCTAssertTrue(feed.contains("traffic.streets(scene.streetLife, density: .chosen())"))
        XCTAssertFalse(feed.contains("scene.streetLife.frame("), "no frame passes the choice by")
    }

    /// What each frame gets: the scene's own streets at the default, the
    /// chosen density at once elsewhere, and the signalled roads' trips
    /// once, off the main actor.
    @MainActor
    func testTheStreetsKeptForTheFrames() async throws {
        var signalled = try lane(seed: 5, perHundred: 3)
        signalled.stops = [Map3DStreetLife.Stop(at: 1_000, direction: 1, road: .main, group: 0, kind: .primary)]
        signalled.schedules = Map3DStreetLife.schedules(of: signalled)
        var life = Map3DStreetLife()
        life.lanes = [signalled, try lane(seed: 6, perHundred: 3)]
        func trips(_ life: Map3DStreetLife) -> [Int] { life.lanes[0].schedules.map(\.count) }
        func drawn(_ life: Map3DStreetLife, signals: Double?) -> [[Float]] {
            life.frame(target: Map3DPoint(1_000, 0, 0), distance: 1_200, time: 50, detail: .full, activity: .init(),
                       limits: Map3DStreetLimits(people: 0, vehicles: 10_000, buses: 30), signals: signals).instances.map(\.floats)
        }
        let layer = Map3DStreetLife.DensityLayer()
        for signals in [nil, 50.0] {
            XCTAssertEqual(drawn(layer.streets(life, density: .normal), signals: signals), drawn(life, signals: signals), "as before the setting")
        }
        XCTAssertEqual(drawn(layer.streets(life, density: .none), signals: 50), [])
        XCTAssertEqual(layer.started, 0, "nothing to work out for either")

        let first = layer.streets(life, density: .busy)
        XCTAssertEqual(first.density, .busy)
        XCTAssertEqual(trips(first), trips(life), "the trips it had, until the new ones are in")
        await layer.working?.value
        let busy = layer.streets(life, density: .busy)
        XCTAssertEqual(trips(busy), trips(life.at(density: .busy)))
        XCTAssertGreaterThan(trips(busy)[0], trips(life)[0])
        for signals in [nil, 50.0] { XCTAssertEqual(drawn(busy, signals: signals), drawn(life.at(density: .busy), signals: signals)) }
        for _ in 0..<3 { _ = layer.streets(life, density: .busy) }
        XCTAssertEqual(layer.started, 1, "once, not every frame")

        // The scene built again after an edit: its traffic does not jump.
        var edited = life
        edited.lanes[0].collects = true
        XCTAssertEqual(trips(layer.streets(edited, density: .busy)), trips(busy))
        XCTAssertEqual(layer.started, 2)

        // Changed again before the trips are in: the last choice stands.
        _ = layer.streets(edited, density: .sparse)
        let late = layer.working
        _ = layer.streets(edited, density: .busy)
        await late?.value
        await layer.working?.value
        XCTAssertEqual(trips(layer.streets(edited, density: .busy)), trips(edited.at(density: .busy)))
        XCTAssertEqual(drawn(layer.streets(edited, density: .normal), signals: 50), drawn(edited, signals: 50))
        XCTAssertNil(layer.working)
    }
}
