import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 794: the winter event's trees and lights on the 3D map
/// (``Map3DWinterLights``).
final class Map3DWinterLightsTests: XCTestCase {
    private let calendar = WinterEvent.calendar(in: TimeZone(identifier: "Asia/Taipei")!)

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 20) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private static let demoWorld = DemoWorld.make(in: .english)
    private static let demo = Map3DScene(world: demoWorld)

    /// What a frame seen from `eye` on `date` holds.
    private func frame(_ lights: Map3DWinterLights, eye: Map3DPoint, on date: Date, switchedOn: Bool = true,
                       pack: Map3DModelPack = .standard) -> Map3DTrains.Frame {
        var frame = Map3DTrains.Frame()
        lights.add(to: &frame, pack: pack, eye: eye, at: date, switchedOn: switchedOn, calendar: calendar)
        return frame
    }

    /// Out of the event's dates, or with the settings' switch off, not
    /// one is drawn; in December with it on, they are.
    func testNoneOutsideTheEventOrWithTheSwitchOff() throws {
        let lights = Self.demo.winterLights
        let eye = try XCTUnwrap(lights.placements.first).point + Map3DPoint(0, 30, 0)
        for day in [date(2026, 11, 30, 23), date(2027, 1, 7, 0), date(2027, 6, 1), date(2027, 11, 15)] {
            XCTAssertTrue(frame(lights, eye: eye, on: day).instances.isEmpty, "\(day)")
        }
        for day in [date(2026, 12, 1, 0), date(2026, 12, 24), date(2027, 1, 6, 23)] {
            XCTAssertTrue(frame(lights, eye: eye, on: day, switchedOn: false).instances.isEmpty, "\(day) switched off")
            XCTAssertFalse(frame(lights, eye: eye, on: day).instances.isEmpty, "\(day)")
        }
    }

    /// The demo's map: every station building has its lights along its
    /// front, no more than ``Map3DWinterLights/mostStringsAFront`` each,
    /// hung at its eaves; no big tree off a real-world map; the same
    /// every time it is built.
    func testTheDemoMapsStations() {
        let placements = Self.demo.winterLights.placements
        let strings = placements.filter { $0.decor == .lightString }
        XCTAssertFalse(strings.isEmpty)
        XCTAssertFalse(placements.contains { $0.decor == .treeLarge })
        XCTAssertTrue(placements.allSatisfy { [.lightString, .treeMedium].contains($0.decor) })
        // Lengths of one front side by side, 4 m apart, end to end.
        var fronts: [[Map3DWinterLights.Placement]] = []
        for string in strings {
            if let last = fronts.last?.last, abs((string.point - last.point).length - 4) < 0.01 {
                fronts[fronts.count - 1].append(string)
            } else {
                fronts.append([string])
            }
        }
        XCTAssertTrue(fronts.allSatisfy { $0.count <= Map3DWinterLights.mostStringsAFront }, "\(fronts.map(\.count))")
        let ground = Self.demo.drawnGround
        for string in strings {
            let height = string.point.y - ground.height(x: string.point.x, z: string.point.z, world: Self.demoWorld)
            XCTAssertGreaterThanOrEqual(height, Map3DWinterLights.lowestString)
            XCTAssertLessThanOrEqual(height, Map3DWinterLights.highestString + 0.5)
        }
        XCTAssertEqual(Map3DScene(world: DemoWorld.make(in: .english)).winterLights, Self.demo.winterLights)
    }

    /// WINTER-LIGHTS-2: on every kind of station building the lights hang
    /// on the building itself: none over the forecourt (the last six
    /// metres of its bounds, four metres past each end), each on a face
    /// (something of the building just behind its line), alike on both
    /// sides of a building alike on both sides, no more than
    /// ``Map3DWinterLights/mostStringsAFront``.
    func testTheLightsHangOnEveryKindOfBuilding() throws {
        for profile in Map3DStationKit.Profile.allCases where Map3DStationKit.hasHouse(profile) {
            let all = Map3DStationKit.stations.filter { $0.profile == profile }
            var kinds = Array(all.prefix(1))
            if let first = all.first, let other = all.first(where: { $0.seed % 7 % 2 != first.seed % 7 % 2 }) { kinds.append(other) }
            for station in kinds {
                for expansion in [nil, StationExpansion.concourse, .hall] {
                    var kit = StationKitBuilder()
                    kit.house(station, expansion: expansion)
                    let bounds = try XCTUnwrap(kit.mesh.bounds)
                    let strings = Map3DWinterLights.strings(on: kit.mesh)
                    let name = "\(profile.rawValue) \(station.name) \(String(describing: expansion))"
                    XCTAssertFalse(strings.isEmpty, name)
                    XCTAssertLessThanOrEqual(strings.count, Map3DWinterLights.mostStringsAFront, name)
                    let middle = (bounds.min.z + bounds.max.z) / 2, half = (bounds.max.z - bounds.min.z) / 2
                    // The kit's recipes leave a forecourt and the ends; a
                    // studio's own model (decisions 929, 937) is the
                    // building to its bounds: its gateway or porch is the
                    // front.
                    let own = Map3DStudioStation(rawValue: station.id) != nil
                    let forecourt: Float = own ? 0 : 6, ends: Float = own ? 0 : 4
                    for string in strings {
                        XCTAssertLessThanOrEqual(string.x, bounds.max.x - forecourt + Map3DWinterLights.stringOut + 0.01, "\(name): over the forecourt")
                        XCTAssertLessThanOrEqual(abs(string.z - middle) + Map3DWinterLights.stringLength / 2, half - ends + 0.26, "\(name): past the building's end")
                        XCTAssertGreaterThanOrEqual(string.y, Map3DWinterLights.lowestString, name)
                        XCTAssertLessThanOrEqual(string.y, Map3DWinterLights.highestString + 0.01, name)
                        // Something of the building within half a metre behind the line, at its middle.
                        let behind = kit.mesh.vertices.contains { vertex in
                            vertex.x >= string.x - Map3DWinterLights.stringOut - 0.5 && vertex.x <= string.x
                                && abs(vertex.y - string.y) <= 3 && abs(vertex.z - string.z) <= 40
                        }
                        XCTAssertTrue(behind, "\(name): hangs in the air")
                    }
                    // The kit's plain buildings are alike on both sides
                    // (decision 899: not the halt, its shelter at one end).
                    if [.regional, .banqiao, .nangang, .hualien, .zuoying, .highSpeed].contains(profile) {
                        let offsets = strings.map { ($0.z - middle) }.sorted()
                        for (a, b) in zip(offsets, offsets.reversed()) { XCTAssertEqual(a, -b, accuracy: 0.01, name) }
                    }
                }
            }
        }
        // The kit's exit: along each long edge of its canopy, under its top.
        var exit = StationKitBuilder()
        exit.part(.undergroundExit)
        let top = try XCTUnwrap(exit.mesh.bounds).max
        for string in Map3DWinterLights.exitStrings {
            XCTAssertLessThan(string.y, top.y)
            XCTAssertEqual(abs(string.z), top.z, accuracy: 0.3)
        }
    }

    /// The most a frame draws stays in the budget, and a frame over the
    /// busiest spot of the demo draws no more; the trees go to their far
    /// models past ``Map3DWinterLights/treeNearReach`` and are gone past
    /// ``Map3DWinterLights/treeFarReach``, the lights past
    /// ``Map3DWinterLights/stringReach``.
    func testTheBudgetAndTheReaches() throws {
        XCTAssertLessThanOrEqual(Map3DWinterLights.mostTriangles, 42_000)
        let pack = Map3DModelPack.standard
        let lights = Self.demo.winterLights, day = date(2026, 12, 20)
        for placement in lights.placements {
            let drawn = frame(lights, eye: placement.point, on: day, pack: pack)
            let triangles = drawn.instances.reduce(0) { $0 + pack.models[$1.model].triangleCount }
            XCTAssertLessThanOrEqual(triangles, Map3DWinterLights.mostTriangles)
        }
        let tree = Map3DWinterLights(placements: [.init(decor: .treeLarge, point: .zero, forward: Map3DPoint(1, 0, 0)),
                                                  .init(decor: .lightString, point: .zero, forward: Map3DPoint(1, 0, 0))])
        func names(_ away: Float) -> [String] {
            frame(tree, eye: Map3DPoint(away, 0, 0), on: day, pack: pack).instances.map { pack.models[$0.model].name }.sorted()
        }
        XCTAssertEqual(names(100), [Map3DWinterDecor.lightString.modelName, Map3DWinterDecor.treeLarge.modelName])
        XCTAssertEqual(names(Map3DWinterLights.treeNearReach + 10), [Map3DWinterDecor.treeLargeFar.modelName])
        XCTAssertEqual(names(Map3DWinterLights.treeFarReach + 10), [])
        // The nearest are drawn, no more than the most.
        let many = Map3DWinterLights(placements: (0..<200).map {
            .init(decor: $0 % 2 == 0 ? .treeMedium : .lightString, point: Map3DPoint(Float($0), 0, 0), forward: Map3DPoint(1, 0, 0))
        })
        let crowd = frame(many, eye: .zero, on: day, pack: pack).instances
        XCTAssertEqual(crowd.filter { pack.models[$0.model].name == Map3DWinterDecor.treeMedium.modelName }.count, Map3DWinterLights.mostTrees)
        XCTAssertEqual(crowd.filter { pack.models[$0.model].name == Map3DWinterDecor.lightString.modelName }.count, Map3DWinterLights.mostStrings)
        XCTAssertTrue(crowd.allSatisfy { $0.transform[12] < 200 })
    }

    /// The bulbs light only at night: they are the models' lit vertices,
    /// which the shader lights by the night's lights and ``Map3DGlow``
    /// glows only when there are some; at noon there are none, at nine in
    /// the evening there are.
    func testTheBulbsLightOnlyAtNight() throws {
        let noon = Map3DLighting(minute: 12 * 60), evening = Map3DLighting(minute: 21 * 60)
        XCTAssertFalse(Map3DGlow.shows(lights: noon.lights))
        XCTAssertTrue(Map3DGlow.shows(lights: evening.lights))
        let pack = Map3DModelPack.standard
        for decor in Map3DWinterDecor.allCases {
            let index = try XCTUnwrap(pack.index(of: decor.modelName), decor.rawValue)
            let model = pack.models[index]
            let lit = model.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertFalse(lit.isEmpty, decor.rawValue)
            let bulbs = Set(Map3DWinterDecor.Material.allCases.filter(\.isBulb).map(\.colour))
            XCTAssertTrue(Set(lit.map(\.color)).isSubset(of: bulbs), "\(decor.rawValue): only the bulbs")
            XCTAssertLessThan(lit.count, model.vertices.count, "\(decor.rawValue): the tree itself is unlit")
            XCTAssertFalse(Map3DGlow.spots(of: model).isEmpty, decor.rawValue)
        }
    }

    /// The pack holds the five models after the commuter, before the route
    /// bus, as decision 790 made them.
    func testThePackHoldsTheModels() throws {
        let pack = Map3DModelPack.standard
        let names = pack.models.map(\.name)
        let first = try XCTUnwrap(names.firstIndex(of: Map3DWinterDecor.treeMedium.modelName))
        XCTAssertEqual(Array(names[first..<first + 5]), Map3DWinterDecor.allCases.map(\.modelName))
        XCTAssertEqual(names[first - 1], Map3DStreetModel.commuterWalking.modelName)
        // Decision 831: then Santa's sleigh; decision 838: then Taiwan's
        // SUV and yellow taxi; decision 840: then the Santa Claus
        // village's reindeer; decision 846: then the pedestrian signals
        // with no countdown; its later note: then Finland's street
        // furniture, then the route bus.
        XCTAssertEqual(names[first + 5], SantaFlight.Model.name)
        XCTAssertEqual(names[first + 6], Map3DStreetModel.suv.modelName)
        XCTAssertEqual(names[first + 7], Map3DStreetModel.yellowTaxi.modelName)
        let herd = Map3DReindeerHerd.drawn.map(\.name)
        XCTAssertEqual(Array(names[first + 8..<first + 8 + herd.count]), herd)
        let plain = Map3DPedestrianSignal.plainDrawn.map(\.name)
        XCTAssertEqual(Array(names[first + 8 + herd.count..<first + 8 + herd.count + plain.count]), plain)
        let finland = Map3DFinlandStreet.Unit.allCases.map(\.rawValue)
        let firstFinland = first + 8 + herd.count + plain.count
        XCTAssertEqual(Array(names[firstFinland..<firstFinland + finland.count]), finland)
        // Decision 889: then the yellow tit's four poses.
        let tits = Map3DYellowTit.drawn.map(\.name)
        XCTAssertEqual(Array(names[firstFinland + finland.count..<firstFinland + finland.count + tits.count]), tits)
        // Decision 921: then Japan's traffic signals.
        let japan = Map3DJapanSignal.Unit.allCases.map(\.rawValue)
        let firstJapan = firstFinland + finland.count + tits.count
        XCTAssertEqual(Array(names[firstJapan..<firstJapan + japan.count]), japan)
        // Decision 923: then Japan's utility poles and pedestrian signals.
        let japanStreet = Map3DJapanStreet.Unit.allCases.map(\.rawValue)
        let firstJapanStreet = firstJapan + japan.count
        XCTAssertEqual(Array(names[firstJapanStreet..<firstJapanStreet + japanStreet.count]), japanStreet)
        // Decision 918: then the parked bicycles.
        let bicycles = Map3DBicycle.Unit.allCases.map(\.rawValue) + Map3DPedestrian.drawn.map(\.name)
        XCTAssertEqual(Array(names[firstJapanStreet + japanStreet.count..<firstJapanStreet + japanStreet.count + bicycles.count]), bicycles)
        // Decisions 941 and 1912: then the level crossings' boom, post and
        // relay cabinet, each with its version from afar.
        let crossings = Map3DCrossingGate.drawn.map(\.name)
        let firstCrossings = firstJapanStreet + japanStreet.count + bicycles.count
        XCTAssertEqual(crossings.count, 16, "decision 1936: Taiwan's and Finland's own too")
        XCTAssertEqual(Array(names[firstCrossings..<firstCrossings + crossings.count]), crossings)
        // Decision 949: then the bicycle rack and shed.
        let parking = Map3DBikeParking.Unit.allCases.map(\.rawValue)
        let firstParking = firstCrossings + crossings.count
        XCTAssertEqual(Array(names[firstParking..<firstParking + parking.count]), parking)
        // Decision 1037: then the second batch of people, the route bus
        // still last.
        let secondPeople = Map3DPedestrian.secondDrawn.map(\.name)
        let firstSecond = firstParking + parking.count
        XCTAssertEqual(Array(names[firstSecond..<firstSecond + secondPeople.count]), secondPeople)
        // Decision 1110: then the landmarks' parts that turn; decision
        // 1109: then Ocean Park's cable car, the route bus still last.
        let turning = Map3DTurningRides.drawn.map(\.name)
        XCTAssertEqual(Array(names[firstSecond + secondPeople.count..<firstSecond + secondPeople.count + turning.count]), turning)
        let oceanPark = Map3DOceanParkCableway.drawn.map(\.name)
        let firstOceanPark = firstSecond + secondPeople.count + turning.count
        XCTAssertEqual(Array(names[firstOceanPark..<firstOceanPark + oceanPark.count]), oceanPark)
        let tracksideMicroAnim = Map3DTracksideMicroAnim.drawn.map(\.name)
        let firstTracksideMicroAnim = firstOceanPark + oceanPark.count
        XCTAssertEqual(Array(names[firstTracksideMicroAnim..<firstTracksideMicroAnim + tracksideMicroAnim.count]), tracksideMicroAnim)
        let waterfowl = Map3DWaterfowl.drawn.map(\.name)
        let firstWaterfowl = firstTracksideMicroAnim + tracksideMicroAnim.count
        XCTAssertEqual(Array(names[firstWaterfowl..<firstWaterfowl + waterfowl.count]), waterfowl)
        let japanCars = Map3DJapanCars.drawn.map(\.name)
        let firstJapanCars = firstWaterfowl + waterfowl.count
        XCTAssertEqual(Array(names[firstJapanCars..<firstJapanCars + japanCars.count]), japanCars)
        let natureTrees = Map3DNatureTrees.drawn.map(\.name)
        let firstNatureTrees = firstJapanCars + japanCars.count
        XCTAssertEqual(Array(names[firstNatureTrees..<firstNatureTrees + natureTrees.count]), natureTrees)
        let routeBuses = Map3DBusRegistry.drawn.map(\.name)
        let firstRouteBuses = firstNatureTrees + natureTrees.count
        XCTAssertEqual(Array(names[firstRouteBuses..<firstRouteBuses + routeBuses.count]), routeBuses)
        XCTAssertEqual(names[firstRouteBuses + routeBuses.count], Map3DLowFloorBus.routeModel().name)
        for decor in Map3DWinterDecor.allCases {
            XCTAssertEqual(pack.models[first + decor.index].triangleCount, try XCTUnwrap(decor.model).triangleCount)
        }
    }

    /// A plaza's big tree stands on its plaza on Taiwan's map (Banqiao) and
    /// on Hong Kong's (Tsim Sha Tsui), moved no farther than
    /// ``Map3DWinterLights/plazaSearch``; the Santa Claus village is on
    /// neither.
    func testThePlazasTrees() throws {
        let banqiao = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0141, longitudeDegrees: 121.4637))
        let taiwan = GameWorld.newGame(anchor: banqiao)
        let hongKong = GameWorld.newOverseasGame(try HongKongBaseMapTests.ground())
        for (world, plaza, landmarks) in [(taiwan, "banqiao", false), (hongKong, "tsim-sha-tsui", true)] {
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let spot = try XCTUnwrap(Map3DWinterLights.plazas.first { $0.name == plaza })
            let place = frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
            let metre = Double(WorldCoordinate.unitsPerMetre), reach = 1_500 * metre
            let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
            var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
            if landmarks { _ = builder.addHongKongLandmarks(frame: frame) }
            builder.addWinterDecor(frame: frame)
            let trees = builder.state.winter.winterDecor.filter { $0.decor == .treeLarge }
            XCTAssertEqual(trees.count, 1, plaza)
            let tree = try XCTUnwrap(trees.first)
            XCTAssertLessThanOrEqual(Map3DPoint(tree.point.x, 0, tree.point.z).length, Map3DWinterLights.plazaSearch + 0.01, plaza)
            XCTAssertFalse(builder.underLandmark(tree.point), plaza)
            // XMAS-TREE-SIZE: as big as it has room for, and its planter
            // on no station building or shop.
            XCTAssertEqual(tree.scale, Map3DWinterLights.plazaTreeScales[0], plaza)
            XCTAssertTrue(builder.isClearOfBuildings(tree.point, radius: Map3DWinterLights.plazaTreeFoot * tree.scale), plaza)
        }
    }

    /// Decision 2419: Kansai's and Kyushu's trees stand on the very spots
    /// they were surveyed at, at their real heights, in the scene as it is
    /// drawn there: clear of the map's roads, its track, its landmarks
    /// and every real building's outline.
    func testKansaisAndKyushusTreesStandWhereTheRealOnesDo() throws {
        let kansai = GameWorld.newOverseasGame(try KansaiRailwaysTests.ground()), kyushu = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 96 * metre
        let taiwanBase = try Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped)
        let taiwanBuildings = try Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped)
        for (name, map, world, decor, metres) in [("umeda-wonder-square", OverseasMap.kansai, kansai, Map3DWinterDecor.treeLarge, Float(25)),
                                                  ("kyoto-station", .kansai, kansai, .treeMedium, 7), ("tenjin-central-park", .fukuoka, kyushu, .treeMedium, 12)] {
            let ground = try map == .kansai ? KansaiRailwaysTests.ground() : FukuokaRailwaysTests.ground()
            let frame = try XCTUnwrap(RealWorldFrame(world: world)), plaza = try XCTUnwrap(Map3DWinterLights.plazas.first { $0.name == name })
            let place = frame.worldPosition(latitude: plaza.latitude, longitude: plaza.longitude)
            let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
            let file = try XCTUnwrap(XCTUnwrap(HongKongRailwaysTests.pack(map)).buildingsFile, name)
            let footprints = try FootprintTiles(data: taiwanBuildings, cities: [Data(contentsOf: file, options: .alwaysMapped)])
            let scene = Map3DScene(world: world, snapshot: nil, skyline: nil, frame: (region, place.x, place.y),
                                   baseMap: try BaseMapTiles(data: taiwanBase, cities: ground.baseMaps), cityTiles: [], footprints: footprints,
                                   heights: ground.heights, landCover: ground.landCover, lineBands: nil, railways: nil, temples: nil, water: ground.water)
            let trees = scene.winterLights.placements.filter { $0.decor != .lightString }
            XCTAssertEqual(trees.map(\.decor), [decor], name)
            let tree = try XCTUnwrap(trees.first, name)
            XCTAssertLessThan(Map3DPoint(tree.point.x, 0, tree.point.z).length, 0.1, "\(name): not moved")
            let height = try XCTUnwrap(XCTUnwrap(decor.model).vertices.map(\.z).max()) * tree.scale
            XCTAssertEqual(height, metres, accuracy: metres * 0.06, name)
            // No real building within its planter.
            let near = Map3DFootprints(tiles: footprints, frame: frame, region: region).buildings.compactMap { building -> (Float, String)? in
                guard let ring = building.rings.first else { return nil }
                let corners = ring.map { Map3DPoint(Float(($0.x - place.x) / metre), 0, Float(($0.y - place.y) / metre)) }
                let edges = zip(corners, corners.dropFirst() + corners.prefix(1)).map { a, b -> Float in
                    let way = b - a, share = way.dot(way) > 0 ? min(max(-(a.dot(way)) / way.dot(way), 0), 1) : 0
                    return (a + way * share).length
                }
                return (edges.min() ?? .infinity, "\(corners.count) corners")
            }.min { $0.0 < $1.0 }
            XCTAssertGreaterThan(near?.0 ?? .infinity, plaza.foot * tree.scale, "\(name): \(String(describing: near))")
        }
    }

    /// XMAS-TREE-SIZE: a big station's tree is drawn as big as its plaza
    /// has room for: on the demo's plazas, nothing across them since the
    /// made-up shops went (decision 2388), 15 m; a house across it, 12 m;
    /// and a frame draws it at its size.
    func testAStationsTreeIsAsBigAsItsPlaza() throws {
        let trees = Self.demo.winterLights.placements.filter { $0.decor == .treeMedium }
        XCTAssertFalse(trees.isEmpty)
        XCTAssertTrue(trees.allSatisfy { Map3DWinterLights.stationTreeScales.contains($0.scale) }, "\(trees.map(\.scale))")
        XCTAssertTrue(trees.allSatisfy { $0.scale == 2.5 }, "\(trees.map(\.scale))")
        // With nothing across the plaza, the biggest; a house across it,
        // 12 m; the plaza no deeper than the model's own planter, 6 m.
        let banqiao = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0141, longitudeDegrees: 121.4637))
        let world = GameWorld.newGame(anchor: banqiao)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 500 * metre
        let place = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: 25.0141, longitude: 121.4637)
        let x = place.x, y = place.y
        func scale(shopFrom near: Float?) -> Float? {
            let region = WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)
            var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world, heights: nil)
            builder.state.stations.stationFronts = [(centre: .zero, forward: Map3DPoint(1, 0, 0), depth: 20, wide: 40, top: 10, big: true, strings: [])]
            builder.state.stations.houseFootprints = [[Map3DPoint(-10, 0, -20), Map3DPoint(10, 0, -20), Map3DPoint(10, 0, 20), Map3DPoint(-10, 0, 20)]]
            if let near {
                builder.state.stations.houseFootprints.append([Map3DPoint(10 + near, 0, -3), Map3DPoint(30, 0, -3), Map3DPoint(30, 0, 3), Map3DPoint(10 + near, 0, 3)])
            }
            builder.addWinterDecor(frame: nil)
            return builder.state.winter.winterDecor.first { $0.decor == .treeMedium }?.scale
        }
        XCTAssertEqual(scale(shopFrom: nil), 2.5)
        XCTAssertEqual(scale(shopFrom: 12.1), 2)
        XCTAssertEqual(scale(shopFrom: 10.2), 1)
        XCTAssertNil(scale(shopFrom: 9))
        XCTAssertTrue(Self.demo.winterLights.placements.filter { $0.decor == .lightString }.allSatisfy { $0.scale == 1 })
        let tree = try XCTUnwrap(trees.first)
        let pack = Map3DModelPack.standard
        let drawn = frame(Map3DWinterLights(placements: [tree]), eye: tree.point + Map3DPoint(0, 30, 0), on: date(2026, 12, 20), pack: pack)
        let instance = try XCTUnwrap(drawn.instances.first)
        let up = Map3DPoint(instance.transform[8], instance.transform[9], instance.transform[10])
        XCTAssertEqual(up.length, tree.scale, accuracy: 0.001)
    }

    /// XMAS-TREE-SIZE: how far a point is from a building's outline.
    func testTheDistanceToAnOutline() {
        let square = [Map3DPoint(0, 0, 0), Map3DPoint(10, 0, 0), Map3DPoint(10, 0, 10), Map3DPoint(0, 0, 10)]
        XCTAssertEqual(Map3DScene.Builder.distance(from: Map3DPoint(5, 0, 5), to: square), 0)
        XCTAssertEqual(Map3DScene.Builder.distance(from: Map3DPoint(13, 0, 5), to: square), 3, accuracy: 0.001)
        XCTAssertEqual(Map3DScene.Builder.distance(from: Map3DPoint(13, 0, 14), to: square), 5, accuracy: 0.001)
        XCTAssertEqual(Map3DScene.Builder.distance(from: Map3DPoint(13, 0, 14), to: square.reversed()), 5, accuracy: 0.001)
        XCTAssertEqual(Map3DScene.Builder.distance(from: Map3DPoint(5, 0, 5), to: square.reversed()), 0)
    }

    /// A plaza's tree is moved to the nearest clear spot, and left out
    /// when none is near.
    func testAPlazasTreeMovesClear() {
        let middle = Map3DPoint(100, 0, 50)
        XCTAssertEqual(Map3DScene.Builder.plazaSpot(round: middle) { _ in true }, middle)
        let moved = Map3DScene.Builder.plazaSpot(round: middle) { ($0 - middle).length > 10 }
        XCTAssertEqual(moved.map { ($0 - middle).length } ?? 0, 16, accuracy: 0.01)
        XCTAssertNil(Map3DScene.Builder.plazaSpot(round: middle) { _ in false })
    }
}

private extension Map3DWinterDecor {
    var index: Int { Self.allCases.firstIndex(of: self)! }
}
