import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// MOUNTAIN-FOLLOW-FPS (2026-12-04), run only with `MOUNTAIN_FOLLOW_REPORT`
/// set. The Hohi Line bought from a game begun round Kumamoto, a train
/// followed on the 3D map at 10× from the cab: what the main actor works
/// out at every tick leaving Kumamoto (the city) and nearing Aso (the
/// mountains), timed apart, the same parts as
/// ``Map3DCockpitCostReportTests`` with the whole scene key the 3D screen
/// rebuilds at every change of the world.
@MainActor
final class MountainFollowCostReportTests: XCTestCase {
    func testWhatATickCostsFollowingOverAso() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MOUNTAIN_FOLLOW_REPORT"] != nil else { throw XCTSkip("set MOUNTAIN_FOLLOW_REPORT=1") }
        let ticks = Int(environment["MOUNTAIN_FOLLOW_TICKS"] ?? "") ?? 600
        let bought = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(bought.buyableRealLines.first { $0.id == HohiLineTests.id })
        XCTAssertTrue(bought.acquireRealLine(bought.realLineOffer(for: real)), bought.message?.text ?? "")
        let line = try XCTUnwrap(bought.world.acquisition(of: HohiLineTests.id)?.line)
        let stationNamed = { (name: String) in bought.world.stations.first { $0.name == name }?.id }
        let kumamoto = try XCTUnwrap(stationNamed("熊本")), aso = try XCTUnwrap(stationNamed("阿蘇"))
        print("world: stations \(bought.world.stations.count), lines \(bought.world.lines.count), trains \(bought.world.trains.count), edges \(bought.world.network.edges.count)")

        // A world `bought`'s, run on until `ready` holds of a train of the line.
        func until(_ ready: (GameWorld, Train) -> Bool) throws -> (GameWorld, TrainID) {
            var world = bought.world
            for _ in 0..<(3 * GameTime.secondsPerDay) {
                if let train = world.trains.first(where: { world.assignedLine(of: $0.id) == line && ready(world, $0) }) {
                    return (world, train.id)
                }
                try world.advance(ticks: 1)
            }
            throw XCTSkip("no train of the line got there")
        }
        func runningTo(_ station: StationID, within metres: Int64?) -> (GameWorld, Train) -> Bool {
            { world, train in
                guard case .travellingToStop(let stop, _)? = train.execution, train.timetable[stop].station == station else { return false }
                guard let metres else { return true }
                return (world.map3DDriverHUD(of: train.id, in: .traditionalChinese)?.metresToNext ?? .max) <= metres
            }
        }
        let city = try until { world, train in
            guard case .travellingToStop(let stop, _)? = train.execution, stop > 0 else { return false }
            return train.timetable[stop - 1].station == kumamoto
        }
        let mountain = try until(runningTo(aso, within: nil))
        for (name, start) in [("city, leaving Kumamoto", city), ("mountains, nearing Aso", mountain)] {
            try await report(name, world: start.0, train: start.1, ticks: ticks, from: bought)
        }
    }

    private func report(_ name: String, world: GameWorld, train: TrainID, ticks: Int, from bought: GameSession) async throws {
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = bought.railways
        session.population = bought.population
        session.water = bought.water
        session.heights = bought.heights
        session.followTrain(train)
        session.setMap3DOpen(true)
        if session.world.clock.isPaused { session.togglePause() }
        session.setSpeed(.x10)
        let clock = ContinuousClock()
        func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
        var sums: [String: Double] = [:]
        var longest: [String: Double] = [:]
        func time(_ name: String, _ body: () -> Void) {
            let t = ms(clock.measure(body))
            sums[name, default: 0] += t
            longest[name] = max(longest[name] ?? 0, t)
        }
        var motion = TrainMotion()
        var realClock: RealTrainClock?
        var ran = 0
        let first = session.world.map3DDriverHUD(of: train, in: .traditionalChinese)
        for index in 0..<ticks {
            guard let loop = session.beginLoopTick() else { break }
            let started = clock.now
            let outcome = await loop.work()
            let worked = ms(clock.now - started)
            sums["tick: work (off the main actor)", default: 0] += worked
            longest["tick: work (off the main actor)"] = max(longest["tick: work (off the main actor)"] ?? 0, worked)
            time("tick: finish") { _ = session.finish(loop, with: outcome) }
            ran += 1
            let world = session.map3DWorld
            let at = Double(index) * 0.1
            // Map3DSceneKey, whole, as the 3D screen's `.task(id:)` makes it.
            time("body: scene key, whole") {
                _ = world.network.edges.count
                _ = world.network.edges.last?.id
                _ = world.network.platforms.count
                _ = world.placedBuildings.count
                _ = world.clock.now.seconds / (7 * GameTime.secondsPerDay)
                _ = Map3DLineBands.Signature(world: world)
                _ = world.acquisitions.count { $0.kind == .railway }
                _ = world.roads?.roadCellCount ?? 0
                _ = world.roads?.built ?? []
                _ = Map3DStationKit.expansionSignature(of: world)
                _ = Map3DRailwayMuseum.shown(in: world)
                _ = Map3DFreightYard.signature(of: world)
                _ = Map3DGuidewaySignature(world: world)
                _ = Map3DTrackKindSignature(world: world)
                _ = Map3DScreenDoors.PlayerDoors.signature(world: world, chosen: "")
            }
            time("body: follow bar, stop ahead, manual drive") {
                _ = session.followedTrain
                _ = world.followBarInfo(of: train, in: .traditionalChinese)
                _ = world.map3DMetresToLookoutStop(of: train)
                _ = world.map3DStopAhead(of: train)
                _ = world.map3DMetresToStopAhead(of: train)
                _ = session.canManualDrive
                _ = LineBadge.codes(for: world.lines)
            }
            time("body: driver HUD") { _ = world.map3DDriverHUD(of: train, in: .traditionalChinese)?.promptText(in: .traditionalChinese) }
            time("body: weather, light, signal clock") {
                _ = Map3DWeather(MapWeather(world: world))
                _ = Map3DLighting(at: world.clock.now)
                _ = Map3DSignalTiming.Clock(world.clock, region: Map3DStreetRegion(world: world))
            }
            time("feed: glide + heights") {
                motion = session.trainMotion(after: motion, at: at)
                _ = session.map3DTrainHeights()
            }
            time("feed: Activity") { _ = Map3DStreetLife.Activity(world: world) }
            time("feed: Labels") { _ = Map3DTrainLabels(world: world) }
            time("feed: real trains' clock") { realClock = RealTrainClock(world: world, previous: realClock, time: at) }
        }
        let last = session.world.map3DDriverHUD(of: train, in: .traditionalChinese)
        print("== \(name): \(ran) ticks at \(session.world.clock.speed), \(first?.placeName ?? "-") \(first?.distanceText ?? "-") → \(last?.placeName ?? "-") \(last?.distanceText ?? "-") ==")
        var mainSum = 0.0
        for (part, sum) in sums.sorted(by: { $0.value > $1.value }) {
            if !part.contains("off the main") { mainSum += sum }
            print("  \(part): mean \(String(format: "%.3f", sum / Double(max(ran, 1)))) ms, longest \(String(format: "%.3f", longest[part] ?? 0)) ms")
        }
        print("  main actor in all: mean \(String(format: "%.3f", mainSum / Double(max(ran, 1)))) ms a tick")
    }
}

extension MountainFollowCostReportTests {
    /// The still scene round Kumamoto station and round Aso, the Hohi Line
    /// bought: its chunks, and the street furniture and trees of the
    /// chunks within `MOUNTAIN_SCENE_RADIUS` metres (2 km by default), the
    /// instances the 3D map gathers into one buffer (Map3DPropBatch).
    func testWhatTheSceneHoldsRoundAso() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MOUNTAIN_SCENE_REPORT"] != nil else { throw XCTSkip("set MOUNTAIN_SCENE_REPORT=1") }
        let radius = Float(environment["MOUNTAIN_SCENE_RADIUS"] ?? "") ?? 2_000
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == HohiLineTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let resources = Map3DRealTrainsTests.resources, base = resources.appendingPathComponent("BaseMap")
        let overseas = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) }
        let cities = overseas.compactMap { city in HongKongRailwaysTests.pack(city).map { (city, $0) } }
        let grounds = cities.compactMap { try? OverseasGround(city: $0.0, pack: $0.1) }
        let ground = grounds.first { $0.holds(world) }
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                     cities: grounds.flatMap(\.baseMaps))
        let city = CityTileArea.areas(in: base.appendingPathComponent("city"))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                            cities: cities.map(\.1).flatMap(\.buildingsFiles).compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) })
        let heights = try XCTUnwrap(session.heights ?? ground?.heights)
        let snapshot = world.railwaySnapshot(), skyline = CitySkyline(world: world)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let pack = Map3DModelPack.standard
        for (name, latitude, longitude) in [("Kumamoto station", 32.7900, 130.6890), ("Aso station", 32.9520, 131.1210),
                                            ("between Tateno and Aso", 32.8930, 131.0400)] {
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            let clock = ContinuousClock()
            var scene: Map3DScene!
            let built = clock.measure {
                scene = Map3DScene(world: world, snapshot: snapshot, skyline: skyline, focus: (x: at.x, y: at.y), baseMap: tiles, cityTiles: city,
                                   footprints: footprints, heights: heights, landCover: ground?.landCover, railways: session.railways)
            }
            let centre = scene.point(worldX: at.x, worldY: at.y, height: 0)
            var near = 0, props = 0, kinds: [String: Int] = [:], vertices = 0
            var ground = 0, groundAlways = 0, full = 0, far8 = 0, propTriangles = 0, nearMesh = 0, nearShadow = 0
            for chunk in scene.chunks {
                vertices += chunk.mesh.vertices.count
                ground += chunk.baseIndexCount / 3
                groundAlways += chunk.baseIndexCount(at: Map3DFarDetail.always) / 3
                full += chunk.mesh.indices.count / 3
                far8 += chunk.farFrame(at: 8).triangles
                let middle = (chunk.minimum + chunk.maximum) * 0.5
                let dx = middle.x - centre.x, dz = middle.z - centre.z
                guard (dx * dx + dz * dz).squareRoot() <= radius else { continue }
                near += 1
                props += chunk.props.count
                nearMesh += chunk.mesh.indices.count / 3 + chunk.standIn.indices.count / 3 + chunk.close.indices.count / 3
                nearShadow += chunk.shadows.indices.count / 3
                for prop in chunk.props {
                    let model = Int(prop.model)
                    propTriangles += model < pack.models.count ? pack.models[model].triangleCount : 0
                    kinds[model < pack.models.count ? pack.models[model].name : "?", default: 0] += 1
                }
            }
            print("MOUNTAIN-SCENE \(name): built in \(built), \(scene.chunks.count) chunks, \(vertices) vertices; within \(Int(radius)) m: \(near) chunks, \(props) props (\(props * 56 / 1024) KB as 56-byte instances)")
            print("  triangles over all \(scene.chunks.count) chunks: whole meshes \(full), ground+track+roads \(ground), of it always drawn \(groundAlways), afar at level 8 \(far8); per chunk ground always \(groundAlways / max(scene.chunks.count, 1))")
            print("  within radius: chunk meshes \(nearMesh) triangles, shadows \(nearShadow), props \(propTriangles)")
            print("  models: " + ["prop-tree", "scenery-pineTall", "scenery-pine", "scenery-pineYoung", "jp-pole", "prop-lamp"].map { name in "\(name) \(pack.models.first { $0.name == name }?.triangleCount ?? -1)" }.joined(separator: ", "))
            print("  props: " + kinds.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
    }
}

extension MountainFollowCostReportTests {
    /// What one frame of the cab view draws, as the Metal view shares it
    /// out (Map3DSceneBudget on the higher tier), at Kumamoto station and
    /// in the mountains before Aso: the chunks in view, in full and
    /// simplified, and their triangles by kind. The owner's iPhone draws
    /// some 7 ms of GPU a million triangles (FPS_DEVICE_2026-11-12 §7).
    func testWhatACabFrameDrawsRoundAso() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MOUNTAIN_CAB_REPORT"] != nil else { throw XCTSkip("set MOUNTAIN_CAB_REPORT=1") }
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == HohiLineTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let resources = Map3DRealTrainsTests.resources, base = resources.appendingPathComponent("BaseMap")
        let overseas = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) }
        let cities = overseas.compactMap { city in HongKongRailwaysTests.pack(city).map { (city, $0) } }
        let grounds = cities.compactMap { try? OverseasGround(city: $0.0, pack: $0.1) }
        let ground = grounds.first { $0.holds(world) }
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                     cities: grounds.flatMap(\.baseMaps))
        let city = CityTileArea.areas(in: base.appendingPathComponent("city"))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                            cities: cities.map(\.1).flatMap(\.buildingsFiles).compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) })
        let heights = try XCTUnwrap(session.heights ?? ground?.heights)
        let snapshot = world.railwaySnapshot(), skyline = CitySkyline(world: world)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let pack = Map3DModelPack.standard
        let lod = Map3DPropLOD.Table(pack: pack)
        let trees = Set(["prop-tree", "scenery-pineTall", "scenery-pine", "scenery-pineYoung"])
        let places: [(String, (Double, Double), (Double, Double))] = [
            ("Kumamoto station, looking east", (32.7900, 130.6890), (32.7950, 130.7400)),
            ("between Tateno and Aso, looking to Aso", (32.8930, 131.0400), (32.9520, 131.1210)),
            ("Aso station, looking east", (32.9520, 131.1210), (32.9600, 131.1700)),
        ]
        for (name, from, toward) in places {
            let at = frame.worldPosition(latitude: from.0, longitude: from.1)
            let ahead = frame.worldPosition(latitude: toward.0, longitude: toward.1)
            let scene = Map3DScene(world: world, snapshot: snapshot, skyline: skyline, focus: (x: at.x, y: at.y), baseMap: tiles, cityTiles: city,
                                   footprints: footprints, heights: heights, landCover: ground?.landCover, railways: session.railways)
            var eye = scene.point(worldX: at.x, worldY: at.y, height: 0)
            eye.y = scene.drawnGround.height(x: eye.x, z: eye.z, world: world) + 4
            let toward3D = scene.point(worldX: ahead.x, worldY: ahead.y, height: 0)
            for viewport in [(width: Float(874), height: Float(402)), (width: Float(402), height: Float(874))] {
                var camera = Map3DCamera(target: eye, distance: Map3DCamera.nearest, heading: 0, viewport: viewport)
                camera.heading = Map3DFollow.heading(of: toward3D - eye)
                let tilt = Map3DFollow.View.cab.tilt
                camera.pitch = tilt
                camera.lens = Map3DFollow.cabLens
                camera.distance = Map3DCamera.nearest
                camera.target = eye + camera.forward * (camera.distance * sinf(tilt)) - Map3DPoint(0, camera.distance * cosf(tilt), 0)
                let matrix = camera.viewProjection
                let level = Map3DFarDetail.level(distance: camera.distance)
                struct Seen { let chunk: Map3DScene.Chunk; let detailed: Bool; let distance: Float; let cost: Map3DSceneBudget.Cost; let props: Int }
                var seen: [Seen] = []
                for chunk in scene.chunks where Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix) {
                    let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum)
                    let afar = Map3DFarDetail.drawn(chunk.farLevels[level], distance: camera.distance)
                    let groundTriangles = afar.baseTriangles
                    let simplified = groundTriangles + afar.far / 3 + afar.boxTriangles + afar.shadows / 3
                    var props = 0
                    for prop in chunk.props where Int(prop.model) < pack.models.count { props += pack.models[Int(prop.model)].triangleCount }
                    let whole = detailed
                        ? chunk.mesh.indices.count / 3 + chunk.standIn.indices.count / 3 + chunk.shadows.indices.count / 3 + 2 * chunk.signs.count + props
                        : simplified
                    let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
                    seen.append(Seen(chunk: chunk, detailed: detailed, distance: Map3DStreaming.distance(of: key, to: camera.target),
                                     cost: Map3DSceneBudget.Cost(whole: whole, simplified: simplified, ground: groundTriangles), props: props))
                }
                seen.sort { $0.distance < $1.distance }
                let shares = Map3DSceneBudget.shares(of: seen.map(\.cost), within: Map3DSceneBudget.triangles(tier: .higher))
                var parts: [String: Int] = [:], counts: [Map3DSceneBudget.Share: Int] = [:], draws = 0
                for (entry, share) in zip(seen, shares) {
                    counts[share, default: 0] += 1
                    let chunk = entry.chunk, afar = Map3DFarDetail.drawn(chunk.farLevels[level], distance: camera.distance)
                    switch share {
                    case .nothing: continue
                    case .ground:
                        parts["ground afar", default: 0] += afar.baseTriangles; draws += 1
                    case .whole where entry.detailed:
                        parts["in full: ground, track, roads", default: 0] += chunk.baseIndexCount / 3
                        parts["in full: city", default: 0] += (chunk.mesh.indices.count - chunk.baseIndexCount) / 3
                        parts["in full: stand-ins, close", default: 0] += chunk.standIn.indices.count / 3
                        parts["in full: ground shadows", default: 0] += chunk.shadows.indices.count / 3
                        let eyeDistance = Map3DStreaming.distance(of: Map3DStreaming.Key(column: chunk.column, row: chunk.row), to: camera.eye)
                        for prop in chunk.props where Int(prop.model) < pack.models.count && lod.draws(model: Int(prop.model), chunkDistance: eyeDistance) {
                            let model = pack.models[Int(prop.model)]
                            parts[trees.contains(model.name) ? "in full: trees" : "in full: other props", default: 0] += model.triangleCount
                        }
                        draws += 4
                    default:
                        parts["afar: ground, track, main roads", default: 0] += afar.baseTriangles
                        parts["afar: simplified city", default: 0] += afar.far / 3 + afar.boxTriangles
                        parts["afar: ground shadows", default: 0] += afar.shadows / 3
                        draws += 3
                    }
                }
                let total = parts.values.reduce(0, +)
                print("CAB-FRAME \(name), \(Int(viewport.width))×\(Int(viewport.height)): \(seen.count) chunks in view (\(seen.filter(\.detailed).count) in full); shares " +
                      counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "; \(total) triangles, ~\(draws) draws")
                for (part, triangles) in parts.sorted(by: { $0.value > $1.value }) { print("    \(part): \(triangles)") }
            }
        }
    }
}

extension MountainFollowCostReportTests {
    /// What the 3D map's place pill and compass edge labels cost each
    /// time they are worked out (every 0.2 s and 0.15 s while the camera
    /// moves), round Kumamoto and round Aso.
    func testWhatThePlaceLabelsCostRoundAso() throws {
        guard ProcessInfo.processInfo.environment["MOUNTAIN_LABELS_REPORT"] != nil else { throw XCTSkip("set MOUNTAIN_LABELS_REPORT=1") }
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == HohiLineTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let names = CurrentPlaceNameTests.bundledPlaceNames
        print("LABELS railways \(session.railways != nil), place names \(names != nil)")
        let clock = ContinuousClock()
        func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }
        for (name, latitude, longitude) in [("Kumamoto station", 32.7900, 130.6890), ("between Tateno and Aso", 32.8930, 131.0400),
                                            ("Aso station", 32.9520, 131.1210)] {
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            var place = 0.0, edges = 0.0
            for step in 0..<20 {
                let x = at.x + Double(step) * 100 * Double(WorldCoordinate.unitsPerMetre)
                place += ms(clock.measure { _ = CurrentPlaceName.resolve(worldX: x, worldY: at.y, world: world, railways: session.railways,
                                                                       placeNames: names, language: .traditionalChinese) })
                edges += ms(clock.measure { _ = Map3DCompassEdgeLabels.resolve(worldX: x, worldY: at.y, heading: 1.2, world: world, railways: session.railways,
                                                                              placeNames: names, language: .traditionalChinese) })
            }
            print("LABELS \(name): place pill \(String(format: "%.2f", place / 20)) ms, edge labels \(String(format: "%.2f", edges / 20)) ms a time")
        }
    }
}
