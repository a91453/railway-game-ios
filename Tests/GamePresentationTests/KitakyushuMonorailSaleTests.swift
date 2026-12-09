import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1272 (KITAKYUSHU-KOKURA-MONORAIL-STAGE2): the Kitakyushu
/// Monorail's Kokura Line on sale on Fukuoka's map: laid as a straddle
/// monorail's beam with its own trains, its nine sets in the Kikugaoka
/// depot past Kikugaoka overnight, its Kokura on the two beams Kokura
/// Station's model was built round (decision 1259 §4: 14.142 m apart,
/// their drawn line 11.663 m over the station's foot), the station
/// neither sunk onto the monorail (the 1.6 m of decision 1259 §4-3) nor
/// pushed off it, and a whole day run with no deadlock and no run left
/// unsent under both rules.
@MainActor
final class KitakyushuMonorailSaleTests: XCTestCase {
    static let id = "kitakyushumonorail:KM"
    static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// The model's two beams across Kokura Station's axis (decision 1259
    /// §4, `tools/fukuoka-map/kitakyushu-monorail/kokura_portal.json`), m.
    static let westBeam: Float = -97.738
    static let eastBeam: Float = -83.596
    /// Their tops over the model's foot, and the stretch along the axis
    /// the island platform holds (where the beams are looked at).
    static let beamTop: Float = 12.0
    static let island: ClosedRange<Float> = -83.988 ... -7.999
    /// The station's axis, east of north (`atan2(1, 4)`).
    static let axis = atan2(Float(1), 4)

    /// A game on Fukuoka's map with Kokura's and Kikugaoka's land bought,
    /// nothing laid (``Map3DStationLandmarksTests/fukuokaSessionBuyingKokuraLines()``'s way).
    static func kokuraSession(rules: NewGameRules = .realistic) throws -> GameSession {
        let ground = try FukuokaRailwaysTests.ground()
        var world = GameWorld.newOverseasGame(ground, balance: Money(4 * RelayKamomeTests.everyLine.amount), start: 0)
        var options = NewGameOptions()
        options.rules = rules
        options.apply(to: &world)
        try world.mapGround()
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        for (latitude, longitude) in [(Map3DKokuraStation.registration.latitude, Map3DKokuraStation.registration.longitude), (33.8198, 130.8773)] {
            try Self.own(latitude: latitude, longitude: longitude, in: &world, frame: frame)
        }
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try FukuokaRailwaysTests.railways()
        (session.population, session.water, session.heights) = (ground.population, ground.water, ground.heights)
        return session
    }

    /// Buys the map's tiles nearest the place until it is the company's.
    static func own(latitude: Double, longitude: Double, in world: inout GameWorld, frame: RealWorldFrame) throws {
        let place = frame.worldPosition(latitude: latitude, longitude: longitude)
        let target = PlanPoint(x: Int64(place.x.rounded()), y: Int64(place.y.rounded()))
        while !world.ownsGround(at: target) {
            let tile = try XCTUnwrap(world.mapTilesForSale().min { a, b in
                let aa = world.mapArea(of: a), ba = world.mapArea(of: b)
                let adx = Double((aa.minX + aa.maxX) / 2 - target.x), ady = Double((aa.minY + aa.maxY) / 2 - target.y)
                let bdx = Double((ba.minX + ba.maxX) / 2 - target.x), bdy = Double((ba.minY + ba.maxY) / 2 - target.y)
                return adx * adx + ady * ady < bdx * bdx + bdy * bdy
            })
            try world.buyMapTile(tile, passingMilestone: true)
        }
    }

    /// The line on sale, bought alone: its type, its guideway, its depot.
    func testSoldAsAStraddleMonorailWithItsDepot() throws {
        let session = try Self.kokuraSession()
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale on Fukuoka's map")
        XCTAssertEqual(real.trainType, .monorail)
        XCTAssertEqual(real.guideway, .straddle)
        XCTAssertEqual(real.cars, 4)
        XCTAssertEqual(real.name(in: .japanese), "北九州モノレール小倉線")
        XCTAssertEqual(OverseasMap.map(ofSystem: "kitakyushumonorail"), .fukuoka)
        XCTAssertEqual(DisplayCurrency.forMapIdentifier("kitakyushumonorail"), .jpy)
        try TimetableCheckupAllBoughtTests.buyAsSold([Self.id], in: session)
        let world = session.world
        let acquisition = try XCTUnwrap(world.acquisition(of: Self.id))
        let line = try XCTUnwrap(acquisition.line.flatMap { world.line(id: $0) })
        XCTAssertEqual(line.assignedTrains.count, 9, "the 1000 type's nine sets")
        XCTAssertTrue(line.assignedTrains.allSatisfy { world.train(id: $0)?.type == .monorail }, "every train a monorail")
        // The only track of the game: the line's, its depot's and its
        // Kokura's, all of it the beam.
        XCTAssertFalse(world.network.edges.isEmpty)
        for edge in world.network.edges {
            XCTAssertEqual(edge.system, .straddle, "\(edge.id) on the beam")
        }
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.id).map(\.chinese), ["企救丘總合基地"])
        XCTAssertEqual(RealLineDepotSite.kikugaoka.sidings, 9)
        let ends = line.stops.compactMap { world.station(id: $0)?.name }
        XCTAssertEqual(Set([ends.first, ends.last]), ["小倉", "企救丘"], "from Kokura to Kikugaoka")
    }

    /// What Kokura Station's model and the game's monorail make of each
    /// other once bought: across each model beam, how far the game's
    /// guideway is; its beam's top against the model's, as stood; the two
    /// beams' spacing; and where the station stands.
    struct Portal {
        var across: [Float] = []
        var spacing: [Float] = []
        var tops: [Float] = []
        var ground: Float = 0
        var foot: Float = 0
        var rails: (model: Float, drawn: Float)?
        var share: Float = 0
    }

    static func portal(_ session: GameSession) throws -> Portal {
        let world = session.world
        let landmark = Map3DKokuraStation.registration
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(built.contains(landmark.id), "Kokura Station stands")
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let snapshot = world.railwaySnapshot()
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
        var portal = Portal(ground: place.ground, rails: place.rails, share: place.share)
        portal.foot = [(Float(-1), Float(-1)), (1, -1), (1, 1), (-1, 1)].map { sx, sz in
            probe.drawnGround(x: place.centre.x + sx * half.x, z: place.centre.z + sz * half.y)
        }.min() ?? 0
        let box = (min: Map3DPoint(place.centre.x - half.x, 0, place.centre.z - half.y), max: Map3DPoint(place.centre.x + half.x, 0, place.centre.z + half.y))
        let lines = builder.guidewayLines(snapshot, within: box)
        let (c, s) = (cos(axis), sin(axis))
        // Along each model beam, every 4 m of the island, the game's
        // guideway nearest across it.
        for v in stride(from: island.lowerBound + 4, through: island.upperBound - 4, by: 4) {
            var found: [Float] = []
            for u in [westBeam, eastBeam] {
                // The model's (u across the station's axis, v along it) in
                // the scene: x east, z south.
                let p = Map3DPoint(place.centre.x + u * c + v * s, 0, place.centre.z - (-u * s + v * c))
                let normal = Map3DPoint(c, 0, s)
                var best: (distance: Float, across: Float, height: Float)?
                for line in lines {
                    for (a, b) in zip(line, line.dropFirst()) {
                        let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(p.x - a.x, 0, p.z - a.z)
                        let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
                        let q = Map3DPoint(a.x + ab.x * share, 0, a.z + ab.z * share)
                        let distance = Map3DPoint(p.x - q.x, 0, p.z - q.z).length
                        if distance < best?.distance ?? 8 { best = (distance, (q - p).dot(normal), a.y + (b.y - a.y) * share) }
                    }
                }
                guard let best else {
                    XCTFail("no guideway within 8 m of the model's beam at u \(u), v \(v)")
                    continue
                }
                portal.across.append(best.across)
                found.append(u + best.across)
                // The model's beam top as stood (``StationLandmarkPlace/stood(_:)``)
                // against the game's beam top over its drawn line.
                let stood = place.rails.map { beamTop < $0.model ? beamTop * $0.drawn / $0.model : beamTop + $0.drawn - $0.model } ?? beamTop
                portal.tops.append(best.height + Map3DGuideway.Kind.straddle.runningSurface - (place.ground + stood))
            }
            if found.count == 2 { portal.spacing.append(found[1] - found[0]) }
        }
        let text = "KOKURA-PORTAL ground \(place.ground) foot \(portal.foot) rails \(String(describing: place.rails)) share \(place.share) "
            + "across \(portal.across.min() ?? 0)…\(portal.across.max() ?? 0) spacing \(portal.spacing.min() ?? 0)…\(portal.spacing.max() ?? 0) "
            + "tops \(portal.tops.min() ?? 0)…\(portal.tops.max() ?? 0)\n"
        FileHandle.standardError.write(Data(text.utf8))
        return portal
    }

    static func assertAligned(_ portal: Portal, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(portal.across.isEmpty, file: file, line: line)
        // Within 0.4 m, under half the model's beam's 0.866 m: the
        // game's beam stands on it, not beside it (bought after the
        // Shinkansen and the Nippo Line, as far as 0.37 m off where the
        // landmark is set by the Shinkansen's track).
        for across in portal.across {
            XCTAssertEqual(across, 0, accuracy: 0.4, "the game's beam on the model's", file: file, line: line)
        }
        for spacing in portal.spacing {
            XCTAssertEqual(spacing, 14.142, accuracy: 0.15, "the two beams' 14.142 m", file: file, line: line)
        }
        for top in portal.tops {
            XCTAssertEqual(top, 0, accuracy: 0.1, "the game's beam top on the model's", file: file, line: line)
        }
        XCTAssertLessThanOrEqual(portal.share, Map3DScene.Builder.stationCutShare, file: file, line: line)
    }

    /// Decision 1259 §4-3: only the monorail bought at Kokura. The station
    /// stands on its own foot, not 1.6 m down onto the monorail's drawn
    /// line, and is stood on the monorail's beams: their drawn line
    /// 11.663 m over the foot.
    func testKokuraPortalWithOnlyTheMonorail() throws {
        let session = try Self.kokuraSession()
        try TimetableCheckupAllBoughtTests.buyAsSold([Self.id], in: session)
        let portal = try Self.portal(session)
        XCTAssertEqual(portal.ground, portal.foot, accuracy: 0.01, "on its own foot, not sunk onto the monorail")
        let rails = try XCTUnwrap(portal.rails, "stood on the monorail's beams")
        XCTAssertEqual(rails.model, 10.70, accuracy: 0.001)
        XCTAssertEqual(rails.drawn, 11.663, accuracy: 0.05, "the drawn line 11.663 m over the foot")
        Self.assertAligned(portal)
    }

    /// The Nippo Line and the Kyushu and Sanyo Shinkansen bought first,
    /// then the monorail: the station stands on the Shinkansen's rails as
    /// before, and the monorail's beams on the model's.
    func testKokuraPortalWithTheShinkansenAndNippoLine() throws {
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuyingKokuraLines()
        var world = session.world
        try Self.own(latitude: 33.8198, longitude: 130.8773, in: &world, frame: try XCTUnwrap(RealWorldFrame(world: world)))
        session.world = world
        try TimetableCheckupAllBoughtTests.buyAsSold([Self.id], in: session)
        let portal = try Self.portal(session)
        let rails = try XCTUnwrap(portal.rails, "stood on the Shinkansen's rails")
        XCTAssertEqual(rails.model, 12.3, accuracy: 0.001)
        Self.assertAligned(portal)
    }

    /// A whole day bought alone under each rule: no deadlock, every run
    /// sent.
    func testAWholeDayUnderBothRules() throws {
        for rules in [NewGameRules.simple, .realistic] {
            let session = try Self.kokuraSession(rules: rules)
            try TimetableCheckupAllBoughtTests.buyAsSold([Self.id], in: session)
            var world = session.world
            world.setSpeed(.normal)
            var deadlocked = 0
            while world.clock.now.seconds < GameTime.secondsPerDay {
                try world.advance(ticks: 1)
                if !world.deadlockedTrains().isEmpty { deadlocked += 1 }
            }
            let results = try TimetableCheckup.play(&world, day: 1)
            let text = "KITAKYUSHU-MONORAIL \(rules): deadlocked minutes \(deadlocked); \(results.map(\.description))\n"
            FileHandle.standardError.write(Data(text.utf8))
            XCTAssertEqual(deadlocked, 0, "\(rules): no deadlock on the first day")
            XCTAssertEqual(world.deadlockedTrains(), [], "\(rules): none at the second day's end")
            XCTAssertTrue(results.contains { $0.runs > 0 })
            XCTAssertEqual(results.reduce(0) { $0 + $1.notSent.count }, 0, "\(rules): every run of the second day sent")
        }
    }
}
