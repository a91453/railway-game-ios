import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1020: the station landmarks (``Map3DStationLandmark``), one
/// rule for each: they stand before and after their line is bought, with
/// nothing of them in the room the trains and the platforms need; a
/// station of the game under one draws no building, entrances or canopies
/// of its own, only its platforms; Duoliang's stands on the South Link
/// Line's rails, the line between its two platforms.
@MainActor
final class Map3DStationLandmarksTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// The seven station landmarks (Mojiko's, Penny's Bay's, Takeo-Onsen's
    /// and Kurume's too) are registered as such, and Kumamoto's tower is not
    /// (no track runs through it).
    func testTheStationLandmarks() {
        let stations = Map3DLandmarkRegistry.landmarks.filter { $0.station != nil }.map(\.id)
        XCTAssertEqual(Set(stations), ["hakata-station", "kumamoto-station", "duoliang-station", "jp-mojiko-station", "hk-resort-station", "jp-station-takeo-onsen", "jp-station-kurume"])
        XCTAssertNil(Map3DKumamotoStationTower.registration.station)
        XCTAssertEqual(Map3DDuoliangStation.registration.station?.railHeight, 2.5)
        XCTAssertEqual(Map3DTakeoOnsenStation.registration.station?.railHeight, 10)
        XCTAssertEqual(Map3DKurumeStation.registration.station?.railHeight, 11.5)
    }

    /// The builder round `landmark` on `world`, its track, platforms,
    /// viaducts, landmarks and stations laid as the scene lays them.
    static func built(round landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways? = nil,
                      reach: Double = 500) throws -> (builder: Map3DScene.Builder, built: Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let reach = reach * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world, heights: heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    /// Hakata's and Kumamoto's stand with the Kyushu Shinkansen bought,
    /// its viaduct and platforms in the room their models leave (nothing
    /// of either in the trains' room), and stand for the line's Hakata
    /// and Kumamoto: neither draws a building, entrances or canopies of
    /// its own, and no footprint of the game's own building is under
    /// either. Before the line is bought both stand as scenery.
    func testTheyStandOverTheBoughtShinkansen() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        for landmark in [Map3DHakataStation.registration, Map3DKumamotoStation.registration, Map3DKumamotoStationTower.registration] {
            let (_, built) = try Self.built(round: landmark, world: session.world, heights: session.heights)
            XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) before the line is bought")
        }
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == KyushuShinkansenTests.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: KyushuShinkansenTests.id)?.line)))
        for (landmark, name) in [(Map3DHakataStation.registration, "博多"), (Map3DKumamotoStation.registration, "熊本")] {
            let stop = try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == name })
            let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var probe = builder
            let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
            XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare, "\(landmark.id): \(place.intrusion) m² in the trains' room")
            XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) with the Shinkansen bought")
            // Its rails on the viaduct's, and nothing of it left in the
            // trains' room once cut.
            // Decision 1023: stretched up to them where they are higher
            // (Kumamoto's), stood down onto them where they are lower
            // (Hakata's 12.3 m over the viaduct's 10 m).
            let model = try XCTUnwrap(landmark.station?.railHeight)
            let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
            let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)), "\(landmark.id): the viaduct's rails under it")
            XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01,
                           "\(landmark.id): its rails on the viaduct's")
            XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "\(landmark.id) cut clear")
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "\(name) stands under \(landmark.id)")
            XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "\(name): no kit canopy")
            XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "\(name)'s platforms stay")
            for footprint in builder.state.stations.houseFootprints {
                let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
                XCTAssertFalse(place.plan.covers(middle), "\(name): a building of the game's own under \(landmark.id)")
            }
            // Its rails as high in the model's room as the game lays them:
            // the viaduct's rails over the model's foot.
            let rails = world.network.platforms(of: stop).compactMap { platform -> Double? in
                guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
                return Double(geometry.location(at: (platform.start + platform.end) / 2).position.z) / Self.metre
            }
            print("STATION-LANDMARK \(landmark.id): ground \(place.ground) m, rails \(rails) m, model's \(String(describing: place.rails)), moved \(place.centre), \(place.intrusion) m² (\(place.share * 100) %) cut")
        }
    }

    /// Duoliang's stands on the South Link Line's drawn track (the real
    /// line's, not the player's), its rails (2.5 m over its foot) on the
    /// drawn rails' height, the line running between its two platforms
    /// with nothing of the model in a car's room; and the line there is
    /// as many tracks as the gap between the platforms takes.
    func testDuoliangStandsOnTheSouthLinkLine() throws {
        let (session, _) = try DemoRealLinesTrackReportTests.game(at: "金崙", in: "tra_sched", half: 4_000)
        let landmark = Map3DDuoliangStation.registration
        let (builder, built) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame)
        XCTAssertTrue(built.contains(landmark.id), "Duoliang over the South Link Line")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare, "\(place.intrusion) m² of the model in a car's room")
        // The drawn lanes through the model's middle: their rails at the
        // model's (its foot 2.5 m under them).
        let centre = place.centre
        let lanes = builder.state.realTrains.realTrackLines.compactMap { lane -> (distance: Float, rails: Float)? in
            var best: (distance: Float, rails: Float)?
            for (a, b) in zip(lane, lane.dropFirst()) {
                let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(centre.x - a.x, 0, centre.z - a.z)
                let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
                let distance = (ap - ab * share).length
                if distance < best?.distance ?? .greatestFiniteMagnitude { best = (distance, a.y + (b.y - a.y) * share) }
            }
            return best.flatMap { $0.distance < 12 ? $0 : nil }
        }
        print("STATION-LANDMARK duoliang-station: ground \(place.ground) m, lanes \(lanes), model's \(String(describing: place.rails)), moved \(place.centre), \(place.intrusion) m² (\(place.share * 100) %) cut")
        XCTAssertFalse(lanes.isEmpty, "the line runs through it")
        let nearest = try XCTUnwrap(lanes.min { $0.distance < $1.distance })
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 2.5), nearest.rails, accuracy: 0.05, "its rails on the drawn rails")
        let cut = place.room.intrusion(of: place.mesh(landmark.model(full: true)))
        XCTAssertLessThan(cut, 0.01, "nothing of it left in the room once cut")
    }

    /// Regression: Hakata Station must stay standing when acquiring single
    /// lines (conventional or Shinkansen), Shinkansen + conventional lines
    /// together, or all Fukuoka lines passing through Hakata, without sinking
    /// to lower conventional track or disappearing over `stationCutShare`.
    func testHakataStandsAcrossMultipleAcquiredLines() throws {
        let landmark = Map3DHakataStation.registration
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let milestones: [[String]] = [
            ["jrkyushu:RK"],
            ["kyushushinkansen:KS", "sanyoshinkansen:SY"],
            ["fksubway:K", "fksubway:N"]
        ]
        var acquired: [String] = []
        for batch in milestones {
            for id in batch {
                let buyable = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "missing \(id)")
                XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: buyable)), "\(id): \(session.message?.text ?? "")")
                acquired.append(id)
            }
            let (builder, built) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            var probe = builder
            let place = probe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame)
            print("STATION-LANDMARK hakata-station after \(acquired): ground \(place.ground) m, rails \(String(describing: place.rails)), \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands)")
            XCTAssertTrue(place.stands, "hakata-station must stand after acquiring \(acquired) (share=\(place.share))")
            XCTAssertTrue(built.contains(landmark.id), "hakata-station must be built after acquiring \(acquired)")
            XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "hakata-station cut clear after \(acquired)")
        }
    }

    /// Decision 1187: Penny's Bay resort line terminus (`hk-resort-station`)
    /// stands on Hong Kong's map both before and after acquiring `hkmtr:DRL`,
    /// its open north track corridor clearing the branch line's tracks and
    /// platform, replacing the game's generic station house and kit canopy
    /// while keeping the laid platform, and staying above Hong Kong's
    /// `drawnGround` without sinking half a metre under terrain.
    func testHKResortStationStandsOverTheBranchLine() throws {
        let landmark = Map3DHKResortStation.registration
        let session = try HongKongMapTests.hongKong()
        let (_, before) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(before.contains(landmark.id), "hk-resort-station before hkmtr:DRL is bought")

        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:DRL" }, "hkmtr:DRL buyable")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: "hkmtr:DRL")?.line)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let anchorWorld = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let stop = try XCTUnwrap(line.stops.min { a, b in
            let pa = world.station(id: a)?.location ?? PlanPoint(x: 0, y: 0)
            let pb = world.station(id: b)?.location ?? PlanPoint(x: 0, y: 0)
            return hypot(Double(pa.x) - anchorWorld.x, Double(pa.y) - anchorWorld.y)
                < hypot(Double(pb.x) - anchorWorld.x, Double(pb.y) - anchorWorld.y)
        })

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let model = landmark.model(full: true)
        let foot = try XCTUnwrap(model.footOutline())
        let groundSamples = LandmarkMesh.plinthSamples(foot.ring, step: 1).map { p in
            probe.drawnGround(x: place.centre.x + p.x, z: place.centre.z - p.y)
        }
        let groundMin = try XCTUnwrap(groundSamples.min()), groundMax = try XCTUnwrap(groundSamples.max())
        let sunk = groundMax - (place.ground + foot.z)
        let stopPlatforms = world.railwaySnapshot().platforms.filter { $0.platform.station == stop }
        let platformAnchors = stopPlatforms.compactMap { Map3DStreetLife.Path($0.points.map { probe.point($0) }) }
            .map { $0.at($0.length / 2).point }
        print("STATION-LANDMARK hk-resort-station: ground \(place.ground) m, drawnGround [\(groundMin), \(groundMax)] m (sunk \(sunk) m), centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands), platformAnchors=\(platformAnchors), under=\(builder.state.stations.underStationLandmarks.contains(stop)), roofed=\(builder.state.stations.shellRoofed.contains(stop))")

        XCTAssertTrue(place.stands, "hk-resort-station must stand after hkmtr:DRL is bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "hk-resort-station built after hkmtr:DRL is bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertLessThan(place.room.intrusion(of: place.mesh(model)), 0.01, "hk-resort-station cut clear")
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "hk-resort-station floor must not sink 0.5 m under drawnGround")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "terminus stands under hk-resort-station")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under hk-resort-station")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "laid platform stays")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under hk-resort-station")
        }
    }

    /// Decision 1192: Takeo-Onsen Station (`jp-station-takeo-onsen`) stands on
    /// Kyushu's (`fukuoka`) map both before and after acquiring the Relay
    /// Kamome (`jrkyushu:RK`) and Nishi-Kyushu Shinkansen
    /// (`kyushushinkansen:NK`), its 10 m elevated rail deck aligned to the
    /// drawn viaduct rails, replacing the game's generic station house and kit
    /// canopy while keeping the across-the-platform transfer platforms, and
    /// crediting Project PLATEAU Takeo City (2022) (PDL 1.0) in Data Sources.
    func testTakeoOnsenStandsOverTheShinkansenAndRelayKamome() throws {
        let landmark = Map3DTakeoOnsenStation.registration
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let (_, before) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(before.contains(landmark.id), "jp-station-takeo-onsen before RK/NK are bought")

        for id in [RelayKamomeTests.id, NishiKyushuShinkansenTests.id] {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "missing \(id)")
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), "\(id): \(session.message?.text ?? "")")
        }
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "武雄溫泉" }?.id, "武雄溫泉 station")

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let model = try XCTUnwrap(landmark.station?.railHeight)
        let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-takeo-onsen: the viaduct's rails under it")
        print("STATION-LANDMARK jp-station-takeo-onsen: ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(drawn) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-takeo-onsen must stand after RK/NK are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-takeo-onsen built after RK/NK are bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01, "jp-station-takeo-onsen: its rails on the viaduct's")
        XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "jp-station-takeo-onsen cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "武雄溫泉 stands under jp-station-takeo-onsen")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-takeo-onsen")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "laid platforms stay")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-takeo-onsen")
        }

        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
            XCTAssertTrue(buildings.notice.contains("plateau-41206-takeo-shi-2022"), "\(language): PLATEAU Takeo 2022 credit")
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022" })
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.mlit.go.jp/plateau/site-policy/" })
        }
    }

    /// Decision 1197: Kurume Station (`jp-station-kurume`) stands on Kyushu's
    /// (`fukuoka`) map both before and after acquiring the Kyushu Shinkansen
    /// (`kyushushinkansen:KS`), its 11.5 m elevated rail deck aligned to the
    /// drawn viaduct rails, replacing the game's generic station house and kit
    /// canopy while keeping the side platforms, and crediting Project PLATEAU
    /// Kurume City (2020) (PDL 1.0) in Data Sources.
    func testKurumeStandsOverTheKyushuShinkansen() throws {
        let landmark = Map3DKurumeStation.registration
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let (_, before) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(before.contains(landmark.id), "jp-station-kurume before KS is bought")

        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == KyushuShinkansenTests.id }, "missing \(KyushuShinkansenTests.id)")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "久留米" }?.id, "久留米 station")

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let model = try XCTUnwrap(landmark.station?.railHeight)
        let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-kurume: the viaduct's rails under it")
        print("STATION-LANDMARK jp-station-kurume: ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(drawn) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-kurume must stand after KS is bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-kurume built after KS is bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01, "jp-station-kurume: its rails on the viaduct's")
        XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "jp-station-kurume cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "久留米 stands under jp-station-kurume")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-kurume")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "laid platforms stay")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-kurume")
        }

        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
            XCTAssertTrue(buildings.notice.contains("plateau-40203-kurume-shi-2020"), "\(language): PLATEAU Kurume 2020 credit")
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020" })
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.mlit.go.jp/plateau/site-policy/" })
        }
    }
}
