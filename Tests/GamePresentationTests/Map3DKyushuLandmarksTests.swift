import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1018 (continued 4): the Chikugo River Lift Bridge, Dazaifu
/// Tenmangu's hall, gate and bridges, the Munakata, Yutoku Inari and Aoi
/// Aso shrines and the Tsujun and Tenmon bridges stand on Fukuoka's map,
/// Dazaifu's precinct outline is not drawn over its hall, and the Tenmon
/// Bridge takes the place of the map's own bridge. Decision 1018
/// (continued 5): Yoshinogari's main hall and watchtower and the Manda Pit
/// stand there too.
final class Map3DKyushuLandmarksTests: XCTestCase {
    static let landmarks = [Map3DChikugoLiftBridge.registration, Map3DDazaifuHonden.registration, Map3DDazaifuRomon.registration,
                            Map3DDazaifuTaikoBridge.registration, Map3DMunakataTaisha.registration, Map3DYutokuInari.registration,
                            Map3DAoiAsoShrine.registration, Map3DTsujunBridge.registration, Map3DTenmonBridge.registration,
                            // Decision 1018 (continued 5).
                            Map3DYoshinogariSanctuary.registration, Map3DYoshinogariWatchtower.registration, Map3DMandaPit.registration,
                            // Decision 1018 (continued 7).
                            Map3DKumamotoNagabei.registration, Map3DKumamotoCityHall.registration]

    // MARK: - Shared immutable Fukuoka ground, world, and base-map tiles (decision 2538)

    private struct BaseWorld: Sendable {
        let ground: OverseasGround
        let world: GameWorld
        let frame: RealWorldFrame
    }

    private final class SharedCache: @unchecked Sendable {
        private let lock = NSLock()
        private var cachedBase: BaseWorld?
        private var cachedBaseMapTiles: BaseMapTiles?

        func base() throws -> BaseWorld {
            if let existing = lock.withLock({ cachedBase }) { return existing }
            let ground = try FukuokaRailwaysTests.ground()
            var world = GameWorld.newOverseasGame(ground)
            try world.mapGround()
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let built = BaseWorld(ground: ground, world: world, frame: frame)
            lock.withLock {
                if cachedBase == nil { cachedBase = built }
            }
            return lock.withLock { cachedBase } ?? built
        }

        func baseMapTiles(cities: [Data]) throws -> BaseMapTiles {
            if let existing = lock.withLock({ cachedBaseMapTiles }) { return existing }
            let loaded = try BaseMapTiles(data: Data(contentsOf: HongKongBaseMapTests.taiwan, options: .alwaysMapped), cities: cities)
            lock.withLock {
                if cachedBaseMapTiles == nil { cachedBaseMapTiles = loaded }
            }
            return lock.withLock { cachedBaseMapTiles } ?? loaded
        }

        func clear() {
            lock.withLock {
                cachedBaseMapTiles = nil
                cachedBase = nil
            }
        }
    }

    private static let cache = SharedCache()

    override class func tearDown() {
        cache.clear()
        MainActor.assumeIsolated { GameSession.letWaitingRunsAheadEnd() }
        super.tearDown()
    }

    func scene(round landmark: Map3DLandmarkRegistration, half: Double = 400)
        throws -> (builder: Map3DScene.Builder, frame: RealWorldFrame, region: WorldRegion, ground: OverseasGround) {
        let base = try Self.cache.base()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = base.frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let region = WorldRegion(minX: at.x - half * metre, minY: at.y - half * metre, maxX: at.x + half * metre, maxY: at.y + half * metre)
        return (
            Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: base.world, heights: base.ground.heights),
            base.frame,
            region,
            base.ground
        )
    }

    static let kagoshimaLandmarks = [
        Map3DKagoshimaSenganenGoten.registration, Map3DKagoshimaSenganenSuzumon.registration,
        Map3DKagoshimaTsurumaruGoromon.registration, Map3DKagoshimaTerukuniTorii.registration,
        Map3DKagoshimaTerukuniHaiden.registration, Map3DKagoshimaSakurajimaFerryTerminal.registration,
        Map3DKagoshimaAquarium.registration, Map3DKagoshimaCityHall.registration,
        // Decision 1148.
        Map3DKagoshimaSaigoStatue.registration,
    ]

    /// Each is built where it stands, on its map's ground, no lower than
    /// the lowest ground under it.
    func testTheyStandOnFukuokasMap() throws {
        for landmark in Self.landmarks {
            XCTAssertEqual(landmark.map, "fukuoka")
            var (builder, frame, _, _) = try scene(round: landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
            let feet = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 20 }.map(\.y)
            XCTAssertGreaterThan(feet.max() ?? 0, (feet.min() ?? 0) + 5, "\(landmark.id) stands up")
        }
    }

    /// Each of the 8 Kagoshima landmarks stands on the Kagoshima end of
    /// Fukuoka's map with its expected height (Suzumon is 4.80 m tall).
    func testKagoshimaLandmarksStandOnFukuokasMap() throws {
        for landmark in Self.kagoshimaLandmarks {
            XCTAssertEqual(landmark.map, "fukuoka")
            var (builder, frame, _, _) = try scene(round: landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
            let feet = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 20 }.map(\.y)
            XCTAssertGreaterThan(feet.max() ?? 0, (feet.min() ?? 0) + 4, "\(landmark.id) stands up")
        }
    }

    static let nagasakiLandmarks = [Map3DNagasakiOuraChurch.registration, Map3DNagasakiGloverHouse.registration]

    /// Ōura Church and the former Glover House stand on the Nagasaki end
    /// of Fukuoka's map, on the Minamiyamate hillside over their stone
    /// bases; the church's belfry and cross, at its front, are at its north
    /// end, as OpenStreetMap and its listing have them.
    func testNagasakiLandmarksStandOnFukuokasMap() throws {
        for landmark in Self.nagasakiLandmarks {
            XCTAssertEqual(landmark.map, "fukuoka")
            XCTAssertGreaterThan(landmark.sink, 0, "\(landmark.id) stands over its base down the hillside")
            var (builder, frame, _, _) = try scene(round: landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
            let feet = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 20 }.map(\.y)
            XCTAssertGreaterThan(feet.max() ?? 0, (feet.min() ?? 0) + 8, "\(landmark.id) stands up")
        }
        let church = Map3DNagasakiOuraChurch.registration.model(full: true)
        let cross = try XCTUnwrap(church.vertices.max { $0.z < $1.z })
        XCTAssertGreaterThan(cross.y, 10, "the belfry at the north end")
        XCTAssertEqual(cross.x, 0, accuracy: 0.5, "the belfry on the church's axis")
    }

    static let nagasakiWave10 = [
        Map3DNagasakiMeganebashi.registration, Map3DNagasakiDejimaOmotemon.registration,
        Map3DNagasakiPeaceStatue.registration, Map3DNagasakiPeaceFountain.registration,
        Map3DNagasakiInasaObservatory.registration,
    ]

    /// Megane Bridge, Dejima's Front Gate and its bridge, the Peace
    /// Statue, the Fountain of Peace and the Mount Inasa observatory stand
    /// on the Nagasaki end of Fukuoka's map: the two bridges with their
    /// decks level with the banks (BRIDGE-LANDMARK-DECK), the others over
    /// their bases down the slope.
    func testNagasakiWave10LandmarksStandOnFukuokasMap() throws {
        for landmark in Self.nagasakiWave10 {
            XCTAssertEqual(landmark.map, "fukuoka")
            XCTAssertTrue(landmark.deck != nil || landmark.sink > 0, landmark.id)
            var (builder, frame, _, _) = try scene(round: landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
            let feet = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 20 }.map(\.y)
            XCTAssertGreaterThan(feet.max() ?? 0, (feet.min() ?? 0) + 4, "\(landmark.id) stands up")
        }
    }

    /// Megane Bridge lies along OpenStreetMap's way 496841322 (309.8° east
    /// of north) and Dejima's Front Gate Bridge along way 614890565
    /// (22.0°): the line between each deck's two ends.
    func testNagasakiBridgesLieAlongTheirWays() throws {
        for (landmark, bearing) in [(Map3DNagasakiMeganebashi.registration, Float(309.8)),
                                    (Map3DNagasakiDejimaOmotemon.registration, Float(22.0))] {
            let deck = try XCTUnwrap(landmark.deck)
            let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: landmark.model(full: true), deck: deck))
            var found = atan2(ends[1].x - ends[0].x, ends[1].y - ends[0].y) * 180 / .pi
            found = (found + 360).truncatingRemainder(dividingBy: 180)
            let wanted = bearing.truncatingRemainder(dividingBy: 180)
            let off = min(abs(found - wanted), 180 - abs(found - wanted))
            // The ends are a deck's corners, not its middle line: a
            // corner-to-corner line is within some 30° of a short deck's.
            XCTAssertLessThan(off, 30, "\(landmark.id): its deck at \(found)°")
        }
    }

    static let yamaguchiLandmarks = [
        Map3DYamaguchiKintaiBridge.registration, Map3DYamaguchiRurikojiPagoda.registration,
        Map3DYamaguchiAkamaShrine.registration, Map3DYamaguchiKanmonBridge.shimonoseki,
        Map3DYamaguchiKanmonBridge.moji, Map3DYamaguchiKaikyoYumeTower.registration,
    ]

    /// Decision 1133: Kintai Bridge, the Rurikō-ji pagoda, Akama Shrine's
    /// sea gate, the Kanmon Bridge's two halves and Kaikyo Yume Tower
    /// stand on the Yamaguchi end of Fukuoka's map: the bridges with
    /// their decks (BRIDGE-LANDMARK-DECK), the others over their bases in
    /// the ground.
    func testYamaguchiLandmarksStandOnFukuokasMap() throws {
        for landmark in Self.yamaguchiLandmarks {
            XCTAssertEqual(landmark.map, "fukuoka")
            XCTAssertTrue(landmark.deck != nil || landmark.sink > 0, landmark.id)
            var (builder, frame, _, _) = try scene(round: landmark)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(landmark.id), landmark.id)
            let feet = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 20 }.map(\.y)
            XCTAssertGreaterThan(feet.max() ?? 0, (feet.min() ?? 0) + 8, "\(landmark.id) stands up")
        }
    }

    /// Kintai Bridge lies along OpenStreetMap's way 34582350 (307.0° east
    /// of north), its deck's two ends some 190 m apart.
    func testKintaiBridgeLiesAlongItsWay() throws {
        let bridge = Map3DYamaguchiKintaiBridge.registration
        let deck = try XCTUnwrap(bridge.deck)
        let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: bridge.model(full: false), deck: deck))
        XCTAssertGreaterThan(hypot(ends[1].x - ends[0].x, ends[1].y - ends[0].y), 185, "the deck's two ends")
        var found = atan2(ends[1].x - ends[0].x, ends[1].y - ends[0].y) * 180 / .pi
        found = (found + 360).truncatingRemainder(dividingBy: 180)
        let off = min(abs(found - 127), 180 - abs(found - 127))
        XCTAssertLessThan(off, 5, "its deck at \(found)°")
    }

    /// The Kanmon Bridge's two halves meet over the strait: their road,
    /// 70 m over the sea on both, ends where the other's begins, and the
    /// map's own bridge under the two is left out.
    func testKanmonBridgesHalvesMeet() throws {
        let halves = [Map3DYamaguchiKanmonBridge.shimonoseki, Map3DYamaguchiKanmonBridge.moji]
        var (builder, frame, region, ground) = try scene(round: halves[0], half: 900)
        let built = builder.addHongKongLandmarks(frame: frame)
        for half in halves { XCTAssertTrue(built.contains(half.id), half.id) }
        // The middle of OSM way 1116301427, and its long side (122.0°:
        // east and some half as far south in the scene).
        let at = frame.worldPosition(latitude: 33.9621673, longitude: 130.9577921)
        let middle = builder.point(x: at.x, y: at.y, height: 0)
        let axis = (x: Float(sin(122.0 * Double.pi / 180)), z: Float(-cos(122.0 * Double.pi / 180)))
        let road = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.roofSlate }.map { vertex in
            (along: (vertex.x - middle.x) * axis.x + (vertex.z - middle.z) * axis.z,
             across: (vertex.x - middle.x) * axis.z - (vertex.z - middle.z) * axis.x, up: vertex.y)
        }.filter { abs($0.across) < 16 }
        XCTAssertEqual(try XCTUnwrap(road.map(\.up).min()), 70, accuracy: 0.05, "the road over the sea")
        XCTAssertEqual(try XCTUnwrap(road.map(\.up).max()), 70, accuracy: 0.05, "the road over the sea")
        XCTAssertGreaterThan(try XCTUnwrap(road.map(\.along).max()) - XCTUnwrap(road.map(\.along).min()), 1_060, "the road from shore to shore")
        // The two ends nearest the middle, one of each half, at it.
        let west = try XCTUnwrap(road.map(\.along).filter { $0 < 100 }.max())
        let east = try XCTUnwrap(road.map(\.along).filter { $0 > -100 }.min())
        XCTAssertEqual(west, 0, accuracy: 0.3, "the Shimonoseki half's end")
        XCTAssertEqual(east, 0, accuracy: 0.3, "the Moji half's end")

        let tiles = try Self.cache.baseMapTiles(cities: ground.baseMaps)
        let origin = frame.worldPosition(latitude: halves[0].latitude, longitude: halves[0].longitude)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: origin.x, originY: origin.y)
        func onIt(_ points: [Map3DBaseMap.Point]) -> Bool {
            points.allSatisfy { point in
                let x = Float(point.x) - middle.x, z = Float(point.z) - middle.z
                return abs(x * axis.x + z * axis.z) < 540 && abs(x * axis.z - z * axis.x) < 20
            }
        }
        let bridges = map.roads.filter { $0.bridgeLevel > 0 && onIt($0.points) }
        XCTAssertFalse(bridges.isEmpty, "the map's bridge over the strait")
        let left = map.leavingOut(builder.landmarkDecks(frame: frame))
        XCTAssertTrue(left.roads.filter { $0.bridgeLevel > 0 && onIt($0.points) }.isEmpty, "left out under the two halves")
    }

    /// Akama Shrine's gate takes the studio's komainu and stone lanterns
    /// at the foot of its steps (compose_glb.py): the gate's 3,964 near and
    /// 1,692 far triangles, two komainu of 596 and 600 (120 each far) and
    /// two lanterns of 126 (54 far), less the four the centimetre welding
    /// leaves out.
    func testAkamaShrineHasItsKomainuAndLanterns() {
        let shrine = Map3DYamaguchiAkamaShrine.registration
        XCTAssertEqual(shrine.model(full: true).indices.count / 3, 5408)
        XCTAssertEqual(shrine.model(full: false).indices.count / 3, 1692 + 2 * 120 + 2 * 54)
    }

    /// Decision 1141: the Miyazaki Prefectural Office's main building
    /// stands on the Miyazaki end of Fukuoka's map, its base in the ground,
    /// its tower some 20 m up, and faces south: its porch's palms (the
    /// only `bracketGreen`) all south of its middle, its long side turned
    /// back to OpenStreetMap's 86.3°.
    func testMiyazakiKenchoFacesSouth() throws {
        let kencho = Map3DMiyazakiKencho.registration
        XCTAssertEqual(kencho.map, "fukuoka")
        XCTAssertEqual(kencho.sink, 2.5)
        XCTAssertEqual(kencho.model(full: true).indices.count / 3, 3548)
        XCTAssertEqual(kencho.model(full: false).indices.count / 3, 1540)
        var (builder, frame, _, _) = try scene(round: kencho)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(kencho.id))
        let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 45 }
        let palms = near.filter { $0.color == Map3DPalette.bracketGreen }
        XCTAssertFalse(palms.isEmpty, "the palms")
        // The scene's z runs south.
        XCTAssertGreaterThan(try XCTUnwrap(palms.map(\.z).min()), 12, "the palms south of its middle")
        let tile = near.filter { $0.color == Map3DPalette.kyushuGold }
        let up = try XCTUnwrap(tile.map(\.y).max()) - XCTUnwrap(near.map(\.y).min())
        XCTAssertGreaterThan(up, 21, "its tower over its foot")
        // The south wall's east end lies north of its west end: 3.6° over
        // its 72.8 m is 4.6 m.
        let east = try XCTUnwrap(tile.filter { $0.x > 34 }.map(\.z).max())
        let west = try XCTUnwrap(tile.filter { $0.x < -34 }.map(\.z).max())
        XCTAssertEqual(east - west, -4.6, accuracy: 1.0, "its long side at 86.3°")
    }

    /// Decision 1141: Aoshima Shrine stands in the north-west of its
    /// precinct on Fukuoka's map, its ground in the ground, and faces
    /// 145°, down its approach to the beach: the far end of its paving
    /// (`mtrSilver`) from its halls' copper roofs (`mtrRoofSilver`) lies
    /// that way, some 25 m off.
    func testMiyazakiAoshimaShrineFacesTheBeach() throws {
        let shrine = Map3DMiyazakiAoshimaShrine.registration
        XCTAssertEqual(shrine.map, "fukuoka")
        XCTAssertEqual(shrine.sink, 4.5)
        XCTAssertEqual(shrine.model(full: true).indices.count / 3, 4492)
        XCTAssertEqual(shrine.model(full: false).indices.count / 3, 1992)
        var (builder, frame, _, _) = try scene(round: shrine)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(shrine.id))
        let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 40 }
        let roofs = near.filter { $0.color == Map3DPalette.mtrRoofSilver }
        let hall = (x: roofs.map(\.x).reduce(0, +) / Float(roofs.count), z: roofs.map(\.z).reduce(0, +) / Float(roofs.count))
        let front = try XCTUnwrap(near.filter { $0.color == Map3DPalette.mtrSilver }.max { a, b in
            hypot(a.x - hall.x, a.z - hall.z) < hypot(b.x - hall.x, b.z - hall.z)
        })
        XCTAssertGreaterThan(hypot(front.x - hall.x, front.z - hall.z), 20, "its approach")
        // The scene's z runs south.
        let bearing = (atan2(front.x - hall.x, hall.z - front.z) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        XCTAssertEqual(bearing, 145, accuracy: 15, "its approach toward the beach")
        let forest = near.filter { $0.color == Map3DPalette.embankment }
        XCTAssertGreaterThan(try XCTUnwrap(forest.map(\.y).max()) - XCTUnwrap(near.map(\.y).min()), 14, "its forest over its foot")
    }

    /// Decision 1141: Usa Jingū's upper shrine stands on the Ōita end of
    /// Fukuoka's map, its gate (the lattice windows, `patinaGreen`, only
    /// on its front) south of its halls toward 173.1°, as the halls'
    /// fronts face in OSM, 12.4 m to its ridge ends over the ground.
    func testOitaUsaJinguFacesSouth() throws {
        let shrine = Map3DOitaUsaJingu.registration
        XCTAssertEqual(shrine.map, "fukuoka")
        XCTAssertEqual(shrine.sink, 2.0)
        XCTAssertEqual(shrine.model(full: true).indices.count / 3, 5460)
        XCTAssertEqual(shrine.model(full: false).indices.count / 3, 2372)
        var (builder, frame, _, _) = try scene(round: shrine)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(shrine.id))
        let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 25 }
        let ridges = near.filter { $0.color == Map3DPalette.trackInsulator }
        let halls = (x: ridges.map(\.x).reduce(0, +) / Float(ridges.count), z: ridges.map(\.z).reduce(0, +) / Float(ridges.count))
        let windows = near.filter { $0.color == Map3DPalette.patinaGreen }
        let gate = (x: windows.map(\.x).reduce(0, +) / Float(windows.count), z: windows.map(\.z).reduce(0, +) / Float(windows.count))
        XCTAssertGreaterThan(hypot(gate.x - halls.x, gate.z - halls.z), 8, "its gate before its halls")
        // The scene's z runs south.
        let bearing = (atan2(gate.x - halls.x, halls.z - gate.z) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        XCTAssertEqual(bearing, 173.1, accuracy: 10, "its gate toward the south")
        // Over its own foot: its grove (decision 1165) lies round it, its
        // banks' bottoms a metre under the ground.
        let foot = try XCTUnwrap(builder.state.landmarks.placedGround[shrine.id])
        XCTAssertEqual(try XCTUnwrap(ridges.map(\.y).max()) - foot, 14.44, accuracy: 0.5, "its gate's ridge ends over its foot")
    }

    /// Decision 1141: the Takachiho Bridge's two halves meet over the
    /// gorge on the Miyazaki end of Fukuoka's map: their trusses one line
    /// along 330.5° (no wider than the bridge across it), 314.3 m from the
    /// first truss to the last, the rails' heads at ``railLevel`` and the
    /// piers' feet ``railHeight`` below.
    func testMiyazakiTakachihoBridgeSpansTheGorge() throws {
        let bridge = Map3DMiyazakiTakachihoBridge.self
        XCTAssertEqual(bridge.east.model(full: true).indices.count / 3 + bridge.west.model(full: true).indices.count / 3, 4896)
        XCTAssertEqual(bridge.east.model(full: false).indices.count / 3 + bridge.west.model(full: false).indices.count / 3, 1912)
        var (builder, frame, _, _) = try scene(round: bridge.east)
        let built = builder.addHongKongLandmarks(frame: frame)
        XCTAssertTrue(built.contains(bridge.east.id) && built.contains(bridge.west.id))
        // The scene's z runs south; its middle 88.44 m toward 330.5° of
        // the east half's.
        let axis = (x: sin(330.5 * Float.pi / 180), z: -cos(330.5 * Float.pi / 180))
        let middle = (x: 88.44 * axis.x, z: 88.44 * axis.z)
        let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x - middle.x, $0.z - middle.z) < 200 }
        let trusses = near.filter { $0.color == Map3DPalette.mtrRoofSilver }
        let along = trusses.map { ($0.x - middle.x) * axis.x + ($0.z - middle.z) * axis.z }
        let across = trusses.map { ($0.x - middle.x) * axis.z - ($0.z - middle.z) * axis.x }
        XCTAssertEqual(try XCTUnwrap(along.max()) - XCTUnwrap(along.min()), 314.3, accuracy: 1, "its trusses end to end")
        XCTAssertLessThan(try XCTUnwrap(across.map(abs).max()), 3.5, "along 330.5°")
        let rails = near.filter { $0.color == Map3DPalette.stone }
        XCTAssertEqual(try XCTUnwrap(rails.map(\.y).max()), bridge.railLevel, accuracy: 0.5, "its rails' heads")
        let piers = near.filter { $0.color == Map3DPalette.concrete }
        XCTAssertEqual(try XCTUnwrap(piers.map(\.y).min()), bridge.railLevel - bridge.railHeight, accuracy: 0.5, "its piers' feet")
    }

    /// Decision 1141: Beppu Tower stands on the Ōita end of Fukuoka's map,
    /// 100 m from its base's foot to its lightning rod, its base's south
    /// face, the one with apricot panels at its two ends (`washing[4]`, on
    /// the north face too), along 75° and so facing 165°, as the tower's
    /// walls do in OSM.
    func testOitaBeppuTowerFacesItsOutline() throws {
        let tower = Map3DOitaBeppuTower.registration
        XCTAssertEqual(tower.map, "fukuoka")
        XCTAssertEqual(tower.model(full: true).indices.count / 3, 3844)
        XCTAssertEqual(tower.model(full: false).indices.count / 3, 1764)
        var (builder, frame, _, _) = try scene(round: tower)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(tower.id))
        let near = builder.nearMeshes.values.flatMap(\.vertices).filter { hypot($0.x, $0.z) < 15 }
        let white = near.filter { $0.color == Map3DPalette.tileWhite }
        XCTAssertEqual(try XCTUnwrap(white.map(\.y).max()) - XCTUnwrap(near.map(\.y).min()), 102, accuracy: 0.5, "its rod over its foot")
        // The scene's z runs south: the south face's panels, its two
        // ends' farthest apart, lie along 75° (so the face looks to 165°).
        let south = near.filter { $0.color == Map3DPalette.washing[4] && $0.z > 0 }
        let west = try XCTUnwrap(south.min { $0.x < $1.x }), east = try XCTUnwrap(south.max { $0.x < $1.x })
        XCTAssertGreaterThan(hypot(east.x - west.x, east.z - west.z), 18, "the face's width")
        let bearing = (atan2(east.x - west.x, west.z - east.z) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        XCTAssertEqual(bearing, 75, accuracy: 4, "its south face along 75°")
    }

    /// OpenStreetMap draws Dazaifu's hall, cloister and gate as one
    /// outline 78 m by 50 m whose middle is in the courtyard, which the
    /// hall's model does not cover: it is not drawn (it counts as built),
    /// and no other building is left out with it.
    func testDazaifusPrecinctOutlineIsNotDrawnOverItsHall() throws {
        let hall = Map3DDazaifuHonden.registration
        var (builder, frame, _, _) = try scene(round: hall)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(hall.id))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka))
        let footprintTiles = try FootprintTiles(
            data: Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped),
            cities: pack.buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        )
        let place = frame.worldPosition(latitude: hall.latitude, longitude: hall.longitude)
        let reach = 80 * metre
        let buildingsRegion = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        let buildings = Map3DFootprints(tiles: footprintTiles, frame: frame, region: buildingsRegion).buildings.filter { building in
            guard let ring = building.rings.first, !ring.isEmpty else { return false }
            let x = ring.reduce(0) { $0 + $1.x } / Double(ring.count), y = ring.reduce(0) { $0 + $1.y } / Double(ring.count)
            return abs(x - place.x) <= reach && abs(y - place.y) <= reach
        }
        func size(_ building: Map3DFootprints.Building) -> Double {
            let xs = building.rings[0].map(\.x), ys = building.rings[0].map(\.y)
            return (xs.max()! - xs.min()!) * (ys.max()! - ys.min()!) / (metre * metre)
        }
        func replaced(_ building: Map3DFootprints.Building) -> Bool {
            let ring = building.rings[0]
            let middle = builder.point(x: ring.reduce(0) { $0 + $1.x } / Double(ring.count), y: ring.reduce(0) { $0 + $1.y } / Double(ring.count), height: 0)
            return builder.state.landmarks.replacedPlots.contains { $0.minX <= middle.x && middle.x <= $0.maxX && $0.minZ <= middle.z && middle.z <= $0.maxZ }
        }
        let precinct = try XCTUnwrap(buildings.max { size($0) < size($1) })
        XCTAssertGreaterThan(size(precinct), 3_000, "the precinct's outline")
        XCTAssertTrue(replaced(precinct))
        XCTAssertEqual(buildings.filter(replaced).count, 1, "only the precinct")
    }

    /// The Tenmon Bridge's road is 43.24 m over the sea it stands in, and
    /// the map's own raised road over the strait is left out under it.
    func testTheTenmonBridgeTakesTheMapsBridge() throws {
        let bridge = Map3DTenmonBridge.registration
        let deck = try XCTUnwrap(bridge.deck)
        let ends = try XCTUnwrap(Map3DScene.Builder.deckEnds(of: bridge.model(full: true), deck: deck))
        XCTAssertGreaterThan(hypot(ends[0].x - ends[1].x, ends[0].y - ends[1].y), 500, "the deck's two ends")
        var (builder, frame, region, ground) = try scene(round: bridge)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(bridge.id))
        let road = builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.dark && hypot($0.x, $0.z) < 300 }
        XCTAssertEqual(try XCTUnwrap(road.map(\.y).max()), deck, accuracy: 0.5, "its road over the sea")

        let at = frame.worldPosition(latitude: bridge.latitude, longitude: bridge.longitude)
        let tiles = try Self.cache.baseMapTiles(cities: ground.baseMaps)
        let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: at.x, originY: at.y)
        // Along its axis (+x at 109.7°: east and a third as far south in
        // the scene), within its length: the trunk road's bridge, not the
        // expressway's Tenjo Bridge 100 m to the south-west.
        let axis = (x: sin(109.7 * Double.pi / 180), z: -cos(109.7 * Double.pi / 180))
        func onIt(_ points: [Map3DBaseMap.Point]) -> Bool {
            points.allSatisfy { point in
                let along = point.x * axis.x + point.z * axis.z
                let across = point.x * axis.z - point.z * axis.x
                return abs(along) < 270 && abs(across) < 15
            }
        }
        XCTAssertEqual(map.roads.filter { $0.bridgeLevel > 0 && onIt($0.points) }.count, 1, "the map's bridge over the strait")
        let left = map.leavingOut(builder.landmarkDecks(frame: frame))
        XCTAssertTrue(left.roads.filter { $0.bridgeLevel > 0 && onIt($0.points) }.isEmpty)
        XCTAssertEqual(left.roads.filter { $0.bridgeLevel > 0 }.count, map.roads.filter { $0.bridgeLevel > 0 }.count - 1, "the Tenjo Bridge stays")
        XCTAssertEqual(left.roads.filter { $0.bridgeLevel == 0 }.count, map.roads.filter { $0.bridgeLevel == 0 }.count, "the roads on the ground stay")
    }

    /// Decision 1148: the Saigō Takamori statue stands 8 m in all (5.26 m
    /// of bronze on its stone base), on the Kagoshima end of Fukuoka's
    /// map, and the data sources name it AI-generated and credit the
    /// photograph it was generated from as CC BY 3.0 asks.
    func testSaigoStatueStandsEightMetresAndIsCredited() throws {
        let statue = Map3DKagoshimaSaigoStatue.registration
        XCTAssertEqual(statue.size.z, 8.0, accuracy: 0.01)
        let near = statue.model(full: true)
        let heights = near.vertices.map(\.z)
        XCTAssertEqual((heights.max() ?? 0) - (heights.min() ?? 0), 8.0, accuracy: 0.02)
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let meshy = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "meshy" })
            XCTAssertTrue(meshy.detail.contains(language.text("Saigō Takamori", "西鄉隆盛銅像")))
            XCTAssertTrue(meshy.detail.contains(language.text("AI-generated (Meshy)", "AI 生成（Meshy）")))
            XCTAssertTrue(meshy.notice.contains("Bakkai") && meshy.notice.contains("CC BY 3.0"))
            XCTAssertTrue(meshy.links.contains { $0.url == DataSourceCredits.saigoStatuePhotoURL })
            XCTAssertTrue(meshy.links.contains { $0.url == DataSourceCredits.ccBy3URL })
        }
    }

    /// Decision 1167: the Retired Emperor Kameyama's statue in Higashi
    /// Park stands 9.50 m in all (4.84 m of bronze on its granite base) on
    /// Fukuoka's map, faces 299° down the steps that climb to it (its
    /// shaku and the front of its robes lean that way from its middle),
    /// and the data sources name it AI-generated from a description.
    func testKameyamaStatueStandsInHigashiParkFacingTheSteps() throws {
        let statue = Map3DFukuokaKameyamaStatue.registration
        XCTAssertEqual(statue.map, "fukuoka")
        XCTAssertEqual(statue.size.z, 9.5, accuracy: 0.01)
        var (builder, frame, _, _) = try scene(round: statue)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(statue.id))
        for full in [true, false] {
            let model = statue.model(full: full)
            let heights = model.vertices.map(\.z)
            XCTAssertEqual((heights.max() ?? 0) - (heights.min() ?? 0), 9.5, accuracy: 0.02)
            let figure = model.vertices.filter { $0.z > 5 }
            let east = figure.map(\.x).reduce(0, +) / Float(figure.count)
            let north = figure.map(\.y).reduce(0, +) / Float(figure.count)
            let bearing = (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            XCTAssertEqual(bearing, 299, accuracy: 10, "faces the steps (full: \(full))")
        }
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let meshy = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "meshy" })
            XCTAssertTrue(meshy.detail.contains(language.text(
                "The statue of the Retired Emperor Kameyama in Higashi Park, Fukuoka: AI-generated (Meshy) from a description",
                "福岡東公園的龜山上皇像：AI 生成（Meshy），依文字描述生成")))
        }
    }

    /// Decision 1179: the Great Camphor Tree of Kamō (蒲生的大楠) stands
    /// 30.00 m tall on Kagoshima's map (the `fukuoka` pack) with an
    /// embankment-coloured mossy plinth for the 2.13 m slope under its
    /// roots, and the data sources name it AI-generated (Meshy).
    func testKamouOokusuStandsInAiraWithItsPlinth() throws {
        let tree = Map3DKagoshimaKamouOokusu.registration
        XCTAssertEqual(tree.map, "fukuoka")
        XCTAssertEqual(tree.size.z, 30.0, accuracy: 0.01)
        XCTAssertEqual(tree.plinth, Map3DPalette.embankment)
        var (builder, frame, _, _) = try scene(round: tree)
        XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(tree.id))
        for full in [true, false] {
            let model = tree.model(full: full)
            let heights = model.vertices.map(\.z)
            XCTAssertEqual((heights.max() ?? 0) - (heights.min() ?? 0), 30.0, accuracy: 0.02)
        }
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let meshy = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "meshy" })
            XCTAssertTrue(meshy.detail.contains(language.text(
                "The Great Camphor Tree of Kamō at Kamō Hachiman Shrine, Kagoshima: AI-generated (Meshy) from a description",
                "鹿兒島蒲生八幡神社的蒲生的大楠：AI 生成（Meshy），依文字描述生成")))
        }
    }
}
