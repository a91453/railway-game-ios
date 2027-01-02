import Foundation
@testable import GamePresentation
import XCTest

/// Decision 895: the registered landmarks (``Map3DLandmarkRegistry``), each
/// in its own files, checked here so no test is edited for a new one.
final class Map3DLandmarkRegistryTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let locks = root.appendingPathComponent("tools/landmarks/locks")

    /// Every `Map3DLandmarkRegistration(id: …)` in the sources is in the
    /// list once, every one in the list has its lock file and no lock file
    /// is left without its landmark (a landmark whose line was forgotten,
    /// or a line two branches both added); no id is a pre-registry
    /// landmark's.
    func testTheListIsEveryRegistrationInTheSources() throws {
        let sources = Self.root.appendingPathComponent("Sources/GamePresentation")
        var declared: [String] = []
        let pattern = try NSRegularExpression(pattern: #"Map3DLandmarkRegistration\(\s*id:\s*"([^"]+)""#)
        for name in try FileManager.default.contentsOfDirectory(atPath: sources.path) where name.hasSuffix(".swift") {
            let text = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                declared.append(String(text[Range(match.range(at: 1), in: text)!]))
            }
        }
        let listed = Map3DLandmarkRegistry.landmarks.map(\.id)
        XCTAssertEqual(listed.count, Set(listed).count, "a landmark listed twice: \(listed)")
        XCTAssertEqual(Set(declared), Set(listed),
                       "add `<Type>.registration,` to Map3DLandmarkRegistryList.swift for each of \(Set(declared).subtracting(listed).sorted())")
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.locks.path).filter { $0.hasSuffix(".json") }
        XCTAssertEqual(Set(files), Set(listed.map { $0 + ".json" }), "one lock file a registered landmark")
        XCTAssertTrue(Set(listed).isDisjoint(with: Map3DHongKongLandmark.allCases.map(\.rawValue)))
        for landmark in Map3DLandmarkRegistry.landmarks {
            XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.id, landmark.id)
            XCTAssertEqual(Set(landmark.encoded.keys), [landmark.id, landmark.id + "-far"], "\(landmark.id): its near and far models only")
        }
    }

    /// CRASH-182: the list's one-time initializer may keep a copy of every
    /// element on the stack, so an element is a pointer, not the values.
    func testAListedLandmarkIsAReference() {
        XCTAssertEqual(MemoryLayout<Map3DLandmarkRegistration>.size, MemoryLayout<UnsafeRawPointer>.size)
    }

    /// Every model decodes, near and far, as tall and wide as its
    /// registration says (half a metre either way), standing on its foot
    /// with its footprint's middle at the origin (or, decision 2179, where
    /// a station says it is, ``Map3DStationLandmark/middle``); the far model has at most
    /// half the near one's triangles and no colour it lacks; each stays
    /// within one model's budget, and the landmarks within the budgets of
    /// ``testTheBudgets``.
    func testTheModels() {
        for landmark in Map3DLandmarkRegistry.landmarks {
            let id = landmark.id
            let near = landmark.model(full: true), far = landmark.model(full: false)
            let middle = landmark.station?.middle ?? (x: 0, y: 0)
            for model in [near, far] {
                XCTAssertFalse(model.vertices.isEmpty, "\(id)")
                guard !model.vertices.isEmpty else { continue }
                let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y), zs = model.vertices.map(\.z)
                XCTAssertEqual(zs.max()!, landmark.size.z, accuracy: 0.5, "\(id) height")
                XCTAssertEqual(zs.min()!, 0, accuracy: 0.01, "\(id) foot")
                if model.full {
                    XCTAssertEqual(xs.max()! - xs.min()!, landmark.size.x, accuracy: 0.5, "\(id) east")
                    XCTAssertEqual(ys.max()! - ys.min()!, landmark.size.y, accuracy: 0.5, "\(id) north")
                    XCTAssertEqual((xs.max()! + xs.min()!) / 2, middle.x, accuracy: 0.5, "\(id) centred east")
                    XCTAssertEqual((ys.max()! + ys.min()!) / 2, middle.y, accuracy: 0.5, "\(id) centred north")
                } else {
                    // Decision 927: the far model may leave out small
                    // parts at its edge (the posts of the Dragon and Tiger
                    // Pagodas' zigzag bridge), so it stands within the near
                    // one's footprint, not over it; how far its middle may
                    // be from the near one's is
                    // ``testTheFarModelStandsWhereTheNearOneDoes``.
                    let half = (x: landmark.size.x / 2 + 0.5, y: landmark.size.y / 2 + 0.5)
                    XCTAssertTrue(xs.allSatisfy { abs($0 - middle.x) <= half.x } && ys.allSatisfy { abs($0 - middle.y) <= half.y }, "\(id) far within near")
                }
            }
            XCTAssertLessThanOrEqual(near.indices.count / 3, 15_000, "\(id)")
            XCTAssertLessThanOrEqual(far.indices.count * 2, near.indices.count + 3, "\(id) far")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), "\(id) far colours")
            XCTAssertEqual(Set(near.vertices.map(\.color)), Set(landmark.palette), "\(id): every palette colour used, no other")
            XCTAssertTrue(landmark.glass.union(landmark.bandedGlass).allSatisfy(landmark.palette.indices.contains), "\(id) glass")
        }
    }

    /// LANDMARK-FAR-ORIGIN (decision 927, later): where the near model
    /// gives way to the far one nothing moves and no long part comes from
    /// nowhere. The scene sets both on one origin and one ground
    /// (``Map3DScene/Builder/addHongKongLandmarks(frame:snapshot:)``), so
    /// what is left to keep is the models themselves: the middle of the
    /// far model's footprint within a metre of the near one's, its foot
    /// and its top within 0.3 m (and the centimetre the models are kept
    /// in). A far model without a part that reaches past the rest fails
    /// here, as the Dragon and Tiger Pagodas' did without its 27 m zigzag
    /// bridge (13.53 m) and Lalu Island's without its rafts (4.24 m):
    /// write it with `glb_to_swift.py --far-keeps-outlying`.
    func testTheFarModelStandsWhereTheNearOneDoes() {
        for landmark in Map3DLandmarkRegistry.landmarks {
            let near = landmark.model(full: true), far = landmark.model(full: false)
            guard !near.vertices.isEmpty, !far.vertices.isEmpty else { continue }
            let drift = Self.drift(near: near, far: far)
            XCTAssertLessThanOrEqual(drift.level, 1.0, "\(landmark.id): its far model's footprint is not where its near one's is")
            XCTAssertLessThanOrEqual(abs(drift.foot), 0.305, "\(landmark.id): its far model's foot")
            XCTAssertLessThanOrEqual(abs(drift.top), 0.305, "\(landmark.id): its far model's top")
        }
        // The two it was written for keep the parts their far models had
        // left out: the bridge to its west end, the rafts either side.
        for id in ["tw-dragon-tiger-pagodas", "tw-lalu-island"] {
            guard let landmark = Map3DLandmarkRegistry.registration(id) else { return XCTFail(id) }
            let xs = landmark.model(full: false).vertices.map(\.x)
            XCTAssertEqual(xs.max()! - xs.min()!, landmark.size.x, accuracy: 0.5, "\(id): its far model as long as its near one")
        }
    }

    /// The rule catches a far model that left a part out, or was centred
    /// on its own footprint (decision 927's `--centre`): a 10 m block with
    /// a 30 m pier to its west, and the block alone.
    func testAFarModelWithoutAnOutlyingPartIsCaught() {
        func block(_ mesh: inout LandmarkMesh, x: ClosedRange<Float>, height: Float) {
            let corners: [LandmarkMesh.P3] = [(x.lowerBound, -5, 0), (x.upperBound, -5, 0), (x.upperBound, 5, height), (x.lowerBound, 5, height)]
            mesh.tri(corners[0], corners[1], corners[2], Map3DPalette.stone, LandmarkMesh.plain)
            mesh.tri(corners[0], corners[2], corners[3], Map3DPalette.stone, LandmarkMesh.plain)
        }
        var near = LandmarkMesh(full: true), far = LandmarkMesh(full: false), whole = LandmarkMesh(full: false)
        block(&near, x: 0...10, height: 20)
        block(&near, x: -30...0, height: 1)
        block(&far, x: 0...10, height: 19.5)
        block(&whole, x: 0...10, height: 20)
        block(&whole, x: -29.5...0, height: 1)
        let cut = Self.drift(near: near, far: far)
        XCTAssertEqual(cut.level, 15, accuracy: 0.001)
        XCTAssertEqual(cut.top, -0.5, accuracy: 0.001)
        XCTAssertEqual(cut.foot, 0, accuracy: 0.001)
        XCTAssertEqual(Self.drift(near: near, far: whole).level, 0.25, accuracy: 0.001)
    }

    /// How far the far model's box is from the near one's: the middle of
    /// its footprint (metres, level), its foot and its top (metres up).
    static func drift(near: LandmarkMesh, far: LandmarkMesh) -> (level: Float, foot: Float, top: Float) {
        func span(_ mesh: LandmarkMesh, _ value: (Map3DVertex) -> Float) -> (low: Float, high: Float) {
            let values = mesh.vertices.map(value)
            return (values.min() ?? 0, values.max() ?? 0)
        }
        func middle(_ mesh: LandmarkMesh, _ value: (Map3DVertex) -> Float) -> Float {
            let reach = span(mesh, value)
            return (reach.low + reach.high) / 2
        }
        let east = middle(far) { $0.x } - middle(near) { $0.x }, north = middle(far) { $0.y } - middle(near) { $0.y }
        let nearUp = span(near) { $0.z }, farUp = span(far) { $0.z }
        return ((east * east + north * north).squareRoot(), farUp.low - nearUp.low, farUp.high - nearUp.high)
    }

    /// Decision 1018's continuation: the landmarks' budgets, as the game
    /// builds them. A scene builds only the landmarks inside its map's
    /// ground, a new game's 32 km square at first, more as land is bought
    /// (decision 969), so the near models any one square of that size holds
    /// stay within 60,000 triangles (decision 895's budget, once a whole
    /// map's: Taiwan's reached 59,860 from Keelung to Kaohsiung, never on
    /// one screen); and a map bought whole keeps all of its landmarks, near
    /// and far, within 20 MB (Taiwan's 9.9 MB in 2026-11, its fullest
    /// square 23,602 triangles; a tenth of the 206 MB the Taipei scene's
    /// meshes keep, `Map3DMotionBudgetTests.testWhatTheMapKeepsInMemory`).
    /// Decision 1018 (continued 5): 24 MB, an eighth of it, once decision
    /// 1033's truss bridges (8.5 MB, each span a copy of its own) took
    /// Taiwan's to 19.6 MB and 碧潭吊橋 to 20.2 MB.
    /// Decision 1018 (continued 8): 28 MB, still under a seventh of the
    /// 206 MB Taipei scene mesh baseline (13.6%), once Batch 8 C's Wenwu
    /// Temple middle hall (3,024 near / 716 far triangles; in one precinct
    /// with the others since decision 2282) took Taiwan's whole-map landmark mesh total to
    /// 24,395,184 bytes (24.40 MB).
    /// Decision 1133: 32 MB, under a sixth of the 206 MB baseline (15.5%),
    /// once the Yamaguchi landmarks (Kintai Bridge, Rurikoji's pagoda,
    /// Akama Shrine with its komainu, the Kanmon Bridge's two halves and
    /// Kaikyo Yume Tower) took the Japan map's to some 28.4 MB, Kyushu's
    /// eight prefectures and Yamaguchi on one map bought whole; a game
    /// builds only the land it holds (decision 969).
    /// Decision 1141: 36 MB, 17.5% of the 206 MB baseline, once Ōita's and
    /// Miyazaki's five (the prefectural office, Aoshima Shrine, Beppu
    /// Tower, Usa Jingū's upper shrine and the Takachiho Bridge's two
    /// halves) took the Japan map's to 33.33 MB.
    /// Decision 1155: counted as the GPU holds them since #3116 (Track 4a),
    /// each vertex packed to 32 bytes (``Map3DPackedVertex``); the indices
    /// still at 4 bytes, as a chunk of more than 65,535 vertices keeps
    /// (one of fewer takes 2). The Japan map's came to 28.26 MB.
    /// Decision 1110: the square is 8.192 km (half a map tile) and holds
    /// 100,000 triangles. A chunk is drawn in full only within the
    /// camera's detail reach of its target or of the ground under its eye
    /// (``Map3DCamera/wantsDetail(minimum:maximum:wasDetailed:)``: at most
    /// 2.5 km of either, the two at most 1.8 km apart), so no screen holds
    /// near models more than some 7.3 km apart, chunks included; the
    /// 32 km square added up landmarks no screen shows together. 100,000
    /// is a tenth of the lowest tier's frame (``Map3DSceneBudget``, 1.0
    /// million): Hong Kong's fairy-tale park, 21 landmarks in 900 m, some
    /// 83,000.
    /// Decision 1198: 120,000 (12% of the lowest tier's 1.0 million frame
    /// budget), once Penny's Bay's full resort precinct — the 21 park
    /// landmarks (82,814), the terminus station hall (decision 1187, 5,340),
    /// and the three waterfront resort hotels (Victorian 5,312, expedition
    /// courtyard 5,447, modern Art Deco 2,218) — reached 101,131 near
    /// triangles inside one 8.192 km square (whole-map Hong Kong GPU meshes
    /// 24.72 MB, well within the 36 MB cap).
    /// Decision 1227: 42 MB, once Kyushu's third station batch (Saga,
    /// Miyazaki, and Beppu stations) took the Japan map's whole-map landmark
    /// GPU mesh total to 36.90 MB across eight prefectures and Yamaguchi
    /// (a game builds only the land tiles it owns, decision 969).
    /// Decision 1943: 60 MB, once Lugang Longshan Temple, the Eternal
    /// Golden Castle and the British consul's residence at Takow took
    /// Taiwan's to 43.49 MB, with room for the Taiwan landmarks that come
    /// next. The square's 120,000 triangles, which bound what one screen
    /// draws, stay.
    /// Decision 1989: a mesh many landmarks share (the truss bridges'
    /// pieces, Fo Guang Shan's pagodas; ``Map3DLandmarkPrototypes``) is
    /// on the GPU once, near and far, and each that stands is a record
    /// more (56 bytes), as the renderer keeps them. The cap stays.
    /// Decision 2267: a vertex many triangles share is on the GPU once
    /// (``Map3DPackedMesh``, what the renderer makes its buffers of), so
    /// each mesh is counted so, turned as it stands. The cap stays.
    /// Decisions 2302 and 2530: a landmark laid into its chunk's mesh takes 20 bytes
    /// a vertex and 8 more for each with a place on a texture
    /// (``Map3DCompactMesh``); a shared one's meshes, drawn as instances,
    /// still 32. The cap stays.
    /// Decision 2358: 90 MB (the owner), a landmark's own triangles and the
    /// square's 120,000 unchanged; and the square is a square: every
    /// landmark of a map is laid on one plan (``Plan``). Each had been laid
    /// by its own latitude's metres a degree of longitude, counted from
    /// Greenwich, which leaned the square over (Hong Kong's by 37 degrees, Kansai's by 53).
    /// Decision 2390: 180,000 for the 8.192 km square (the owner), as much
    /// more as the 90 MB is than the 60; and a square of half its side,
    /// 4.096 km, holds 110,000: the camera draws near models within some
    /// 2.2 km of its target, so what stands in one such square is what one
    /// screen may draw in full. The fullest is Penny's Bay's 101,131.
    /// Decision 2502: 300,000 for the 8.192 km square (the owner, 2026-12-31),
    /// for Taichung's elevated stations; the 4.096 km square's 110,000 and
    /// the 90 MB stay.
    /// Decision 2533: 160,000 for the 4.096 km square (the owner, 2027-01-01),
    /// for Hong Kong Island & Kowloon heritage landmarks; the 8.192 km
    /// square's 300,000, the 90 MB and one landmark's own triangles stay.
    /// Decision 2579: 175,000 for the 4.096 km square (the owner, 2027-01-02),
    /// for Tsim Sha Tsui Former Marine Police Headquarters; the 8.192 km
    /// square's 300,000, the 90 MB and one landmark's own triangles stay.
    func testTheBudgets() throws {
        var placed: [String: [(x: Double, y: Double, triangles: Int)]] = [:]
        var bytes: [String: Int] = [:], before: [String: Int] = [:]
        var shared: Set<String> = []
        func count(_ near: LandmarkMesh, _ far: LandmarkMesh, turned rotation: Float = 0, sharing name: String?, on map: String) {
            var instanced = false
            if let name, Map3DLandmarkPrototypes.useSharedMeshes, let prototype = Map3DLandmarkPrototypes.index(of: name),
               Map3DLandmarkPrototypes.all[prototype].instanceable {
                instanced = true
                bytes[map, default: 0] += MemoryLayout<Map3DPackedInstance>.stride
                before[map, default: 0] += MemoryLayout<Map3DPackedInstance>.stride
                guard shared.insert(name).inserted else { return }
            }
            for model in [near, far] {
                let mesh = model.placed(origin: .zero, ground: 0, rotation: rotation)
                let packed = Map3DPackedMesh(mesh)
                bytes[map, default: 0] += instanced ? packed.budgetBytes : Map3DCompactMesh(packed).budgetBytes
                before[map, default: 0] += packed.budgetBytes
            }
        }
        for landmark in Map3DLandmarkRegistry.landmarks {
            let near = landmark.model(full: true), far = landmark.model(full: false)
            let at = try Plan(map: landmark.map).metres(latitude: landmark.latitude, longitude: landmark.longitude)
            placed[landmark.map, default: []].append((at.east, at.north, near.indices.count / 3))
            count(near, far, sharing: landmark.sharedMesh, on: landmark.map)
        }
        // Decision 1033: the truss bridges, laid span by span, count in
        // Taiwan's, all at their middle.
        for bridge in Map3DTrussBridge.allCases {
            let at = try Plan(map: "taiwan").metres(latitude: bridge.line.latitude, longitude: bridge.line.longitude)
            placed["taiwan", default: []].append((at.east, at.north, bridge.nearTriangles))
            for piece in bridge.pieces {
                count(bridge.model(piece.model, full: true), bridge.model(piece.model, full: false), sharing: piece.model, on: "taiwan")
            }
        }
        // Decision 2236: and Sky Gate Bridge R in Kansai's, each span where it
        // stands: the straight truss spans one shared mesh, the rest cut to
        // their joints in their chunks.
        let kansai = try Plan(map: "kansai")
        let bridge = Map3DSkyGateBridge.placed { latitude, longitude in
            let at = kansai.metres(latitude: latitude, longitude: longitude)
            return Map3DPoint(Float(at.east), 0, Float(-at.north))
        }
        for span in bridge.spans {
            let near = Map3DSkyGateBridge.model(span.model, full: true), far = Map3DSkyGateBridge.model(span.model, full: false)
            placed["kansai", default: []].append((Double(span.middle.x), -Double(span.middle.z), near.indices.count / 3))
            count(near, far, turned: span.turn, sharing: span.isStraight ? span.model : nil, on: "kansai")
        }
        for (map, landmarks) in placed {
            let most = Self.fullestSquare(landmarks), close = Self.fullestSquare(landmarks, side: 4_096)
            XCTAssertLessThanOrEqual(most, 300_000, "\(map): the near triangles of one 8 km square")
            // Decision 2579: 175,000 for the 4.096 km square (the owner, 2027-01-02), for Tsim Sha Tsui Former Marine Police Headquarters.
            XCTAssertLessThanOrEqual(close, 175_000, "\(map): the near triangles of one 4 km square")
            XCTAssertLessThanOrEqual(bytes[map] ?? 0, 90_000_000, "\(map): every landmark's meshes, near and far")
            print("LANDMARK-BUDGET \(map): \(bytes[map] ?? 0) bytes (\(before[map] ?? 0) before decision 2302), fullest square \(most) triangles, of 4.096 km \(close)")
        }
        XCTAssertEqual(shared.count, Map3DLandmarkPrototypes.all.count, "every shared mesh counted, once")
    }

    /// The most triangles a square of `square` metres holds (8.192 km unless
    /// asked otherwise), its sides running east and north: the fullest has a landmark on its west edge and one on its
    /// south edge.
    static func fullestSquare(_ landmarks: [(x: Double, y: Double, triangles: Int)], side square: Double = 8_192) -> Int {
        var most = 0
        for west in landmarks {
            for south in landmarks {
                most = max(most, landmarks.filter {
                    $0.x >= west.x && $0.x <= west.x + square && $0.y >= south.y && $0.y <= south.y + square
                }.reduce(0) { $0 + $1.triangles })
            }
        }
        return most
    }

    /// Decision 2358: a map laid flat as the game's world is
    /// (``RealWorldFrame``): metres east and north of one place, a degree of
    /// longitude as long everywhere as it is there, so what lies due north
    /// of a place on the Earth lies due north of it here.
    struct Plan {
        let latitude: Double
        let longitude: Double

        init(latitude: Double, longitude: Double) { (self.latitude, self.longitude) = (latitude, longitude) }

        /// Round where the game opens `map`: Taiwan's whole island by its
        /// middle, another map by its arrival.
        init(map: String) throws {
            if map == "taiwan" {
                self.init(latitude: WholeTaiwan.anchor.latitudeDegrees, longitude: WholeTaiwan.anchor.longitudeDegrees)
            } else {
                let arrival = try XCTUnwrap(OverseasMap.allCases.first { $0.packFolder == map }, "no such map: \(map)").arrival
                self.init(latitude: arrival.latitude, longitude: arrival.longitude)
            }
        }

        func metres(latitude: Double, longitude: Double) -> (east: Double, north: Double) {
            ((longitude - self.longitude) * 111_320 * cos(self.latitude * .pi / 180), (latitude - self.latitude) * 111_320)
        }
    }

    /// Decision 2390: the smaller square holds what stands within its side
    /// and no more, edges and all; the larger one all of it.
    func testTheSmallerSquareCountsOnlyWhatIsClose() {
        let row: [(x: Double, y: Double, triangles: Int)] = [(0, 0, 1), (4_096, 0, 2), (4_097, 4_096, 4), (8_192, 0, 8)]
        XCTAssertEqual(Self.fullestSquare(row, side: 4_096), 14)
        XCTAssertEqual(Self.fullestSquare(Array(row.prefix(2)), side: 4_096), 3)
        XCTAssertEqual(Self.fullestSquare([row[0], row[2]], side: 4_096), 4)
        XCTAssertEqual(Self.fullestSquare(row), 15)
    }

    /// Decision 2358: two landmarks 8 km apart due north are one above the
    /// other on every map, and share a square; two farther apart east to
    /// west than its side share none, however far apart they lie north to
    /// south (what the leaning square took for one).
    func testTheSquareDoesNotLean() throws {
        for map in Set(Map3DLandmarkRegistry.landmarks.map(\.map)) {
            let plan = try Plan(map: map), north = 8_000 / 111_320.0
            let foot = plan.metres(latitude: plan.latitude + 0.2, longitude: plan.longitude + 0.3)
            let head = plan.metres(latitude: plan.latitude + 0.2 + north, longitude: plan.longitude + 0.3)
            XCTAssertEqual(head.east - foot.east, 0, accuracy: 1e-6, map)
            XCTAssertEqual(head.north - foot.north, 8_000, accuracy: 1e-6, map)
            XCTAssertEqual(Self.fullestSquare([(foot.east, foot.north, 1), (head.east, head.north, 2)]), 3, map)
            let degree = 111_320 * cos(plan.latitude * .pi / 180)
            for way in [1.0, -1.0] {
                let beside = plan.metres(latitude: plan.latitude + 0.2 + north / 2, longitude: plan.longitude + 0.3 + way * 9_100 / degree)
                XCTAssertEqual(abs(beside.east - foot.east), 9_100, accuracy: 1e-6, map)
                XCTAssertEqual(Self.fullestSquare([(foot.east, foot.north, 1), (beside.east, beside.north, 2)]), 2, map)
            }
        }
    }

    /// Decision 1989: Taiwan's landmarks the budget above does not count
    /// (made before the registry, ``Map3DTaipeiLandmark``; and 美麗島's four entrances), by the same
    /// count. Their bytes are printed and may not grow; whether the 90 MB
    /// takes them in waits for a measurement on a phone. One moved into the
    /// registry leaves this list and counts there. Decision 2267: each
    /// vertex counted once, and decision 2530: at 20 bytes, as the budget does.
    func testTheLandmarksOutsideTheBudgetDoNotGrow() {
        func bytes(_ meshes: [LandmarkMesh]) -> Int {
            meshes.reduce(0) { $0 + Map3DCompactMesh(Map3DPackedMesh(vertices: $1.vertices, indices: $1.indices)).budgetBytes }
        }
        var measured: [(name: String, bytes: Int)] = Map3DTaipeiLandmark.allCases.map { landmark in
            ("\(landmark)", bytes([landmark.model(full: true), landmark.model(full: false)]))
        }
        measured.append(("formosaEntrances", bytes(Map3DFormosaEntrances.models(full: true) + Map3DFormosaEntrances.models(full: false))))
        let most: [String: Int] = [
            "taipei101": 487_556, "taipeiMainStation": 541_544, "kaohsiungMainStation": 57_176, "kaohsiung85SkyTower": 436_736,
            "shinKongLifeTower": 278_088, "kaohsiungMusicCenter": 558_072,
            "chiangKaiShekMemorialHall": 271_632,
            "libertySquareGate": 279_520, "nationalTheater": 305_348, "nationalConcertHall": 303_708, "presidentialOffice": 412_880,
            "ximenRedHouse": 246_092, "sunYatSenMemorialHall": 263_136, "grandHotel": 424_296,
            "formosaEntrances": 304_856,
        ]
        for (name, bytes) in measured {
            print("LANDMARK-OUTSIDE \(name): \(bytes) bytes")
            XCTAssertLessThanOrEqual(bytes, most[name] ?? 0, "\(name): grown, or a new landmark that belongs in the registry")
        }
        print("LANDMARK-OUTSIDE total: \(measured.reduce(0) { $0 + $1.bytes }) bytes")
    }

    /// The encoding is read whole or not at all.
    func testABrokenMeshIsRefused() throws {
        let landmark = try XCTUnwrap(Map3DLandmarkRegistry.landmarks.first)
        let text = try XCTUnwrap(landmark.encoded[landmark.id])
        let bytes = try Array(XCTUnwrap(Data(base64Encoded: text, options: .ignoreUnknownCharacters)))
        func decoded(_ bytes: [UInt8], palette: [UInt32] = landmark.palette) -> LandmarkMesh? {
            LandmarkMesh.decodedLandmark(bytes, full: true, palette: palette, glass: landmark.glass)
        }
        XCTAssertNotNil(decoded(bytes))
        XCTAssertNil(decoded(Array(bytes.dropLast())))
        XCTAssertNil(decoded(bytes + [0]))
        XCTAssertNil(decoded(bytes, palette: Array(landmark.palette.dropLast())), "a material past the palette")
    }

    /// Each landmark's models are as its lock file holds: FNV-1a of every
    /// vertex field and index, and the triangle count. A changed value is
    /// a deliberate model change the pull request must justify; run with
    /// `LANDMARK_LOCKS_WRITE=1` to write the files anew.
    func testEveryRegisteredLandmarkIsAsLocked() throws {
        let write = ProcessInfo.processInfo.environment["LANDMARK_LOCKS_WRITE"] == "1"
        for landmark in Map3DLandmarkRegistry.landmarks {
            var models: [String: [String: Any]] = [:]
            for full in [true, false] {
                let mesh = landmark.model(full: full)
                models[full ? landmark.id : landmark.id + "-far"] = ["hash": Self.hash(mesh), "triangles": mesh.indices.count / 3]
            }
            let url = Self.locks.appendingPathComponent(landmark.id + ".json")
            let lock: [String: Any] = [
                "comment": "Decision 895: the models of the registered landmark \(landmark.id): FNV-1a of every vertex field and index "
                    + "(Map3DLandmarkRegistryTests). A changed value is a deliberate model change the PR must justify.",
                "models": models,
            ]
            let text = String(decoding: try JSONSerialization.data(withJSONObject: lock, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self) + "\n"
            if write {
                try text.write(to: url, atomically: true, encoding: .utf8)
                continue
            }
            let held = try String(contentsOf: url, encoding: .utf8)
            XCTAssertEqual(held, text, "\(landmark.id): its models are not as locked")
        }
    }

    static func hash(_ mesh: LandmarkMesh) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ value: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) {
                hash ^= UInt64((value >> UInt32(shift)) & 0xFF)
                hash = hash &* 0x0000_0100_0000_01B3
            }
        }
        for v in mesh.vertices {
            for field in [v.x, v.y, v.z, v.nx, v.ny, v.nz, v.u, v.v, v.layer] { add(field.bitPattern) }
            add(v.color)
        }
        mesh.indices.forEach(add)
        let text = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - text.count) + text
    }
}
