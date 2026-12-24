import GameCore
import XCTest
@testable import GamePresentation

/// Decision 1209 (upgrading Batch 8 D): verifies all six studio-built civil
/// aircraft models (r3 upgraded 4 types + 100-seat regional jet r2 + 777-300ER
/// class long-haul wide-body jet r3) decoded through ``Map3DAircraftStudio``,
/// ``Map3DAircraftStudies`` and ``Map3DAircraft/drawn``.
final class Map3DAircraftStudioTests: XCTestCase {
    private static let expectedTriangles: [Map3DAircraftStudies.Kind: (near: Int, far: Int)] = [
        .commuter19: (2_362, 876),
        .regional70: (2_776, 952),
        .regionalJet100: (3_144, 1_384),
        .narrowJet: (3_492, 1_124),
        .wideJet: (4_164, 1_236),
        .longHaulWide: (5_458, 1_886),
    ]

    func testStudioTriangleBudgetsAndFarRatio() {
        XCTAssertEqual(Map3DAircraftStudies.Kind.allCases.count, 6)
        for kind in Map3DAircraftStudies.Kind.allCases {
            let expected = Self.expectedTriangles[kind]!
            let near = Map3DAircraftStudies.model(kind, far: false)
            let far = Map3DAircraftStudies.model(kind, far: true)
            XCTAssertEqual(near.triangleCount, expected.near, kind.rawValue)
            XCTAssertEqual(far.triangleCount, expected.far, "\(kind.rawValue)-far")
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, "\(kind.rawValue) far < 50% near")
        }
    }

    func testDynamicSevenLiverySlotAndNightGlowArePreserved() {
        let drawnByName = Dictionary(uniqueKeysWithValues: Map3DAircraft.drawn.map { ($0.name, $0) })
        for kind in Map3DAircraft.Kind.allCases {
            for far in [false, true] {
                let name = Map3DAircraft.name(kind, far: far)
                let model = drawnByName[name]
                XCTAssertNotNil(model, name)
                guard let model else { continue }
                let clearCount = model.vertices.filter { $0.color >> 24 == 0 }.count
                let total = model.vertices.count
                let share = Double(clearCount) / Double(max(1, total))
                // longHaulWide r3 adds 154 individual cabin windows (+1,136 tris), bringing its livery share to 4.76%.
                XCTAssertGreaterThan(share, 0.04, "\(name) livery tint share too small: \(share)")
                XCTAssertLessThan(share, 0.30, "\(name) livery tint share too large: \(share)")

                // Cabin windows and navigation/beacon lamps glow at night.
                let glowingColours = Set(model.vertices.filter { $0.layer == Map3DVertex.glowing }.map(\.color))
                XCTAssertTrue(glowingColours.contains(Map3DStudyColor.window), "\(name) cabin windows glow")
                XCTAssertTrue(glowingColours.contains(Map3DStudyColor.lampRed), "\(name) nav/beacon red glows")
                XCTAssertTrue(glowingColours.contains(Map3DStudyColor.lampGreen), "\(name) nav green glows")
            }
        }
    }

    func testMeshyAircraftAttributionIsInDataSources() throws {
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let meshy = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "meshy" })
            XCTAssertTrue(meshy.detail.contains(language.text("100-seat regional jet", "百座區域噴射客機")), meshy.detail)
            XCTAssertTrue(meshy.detail.contains(language.text("long-haul wide-body jet", "長程大型廣體客機")), meshy.detail)
        }
    }

    /// Optional offline visual preview dump (gated by `AIRCRAFT_PREVIEW_DIR`)
    /// for `tools/layout-overview/render.py`: writes the 6-aircraft lineup
    /// (near + far, 7-livery tint check) and an airport apron scene.
    func testWriteAircraftPreviewBins() throws {
        guard let dir = ProcessInfo.processInfo.environment["AIRCRAFT_PREVIEW_DIR"], !dir.isEmpty else { return }
        let outDir = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func writeBin(_ mesh: Map3DMesh, to url: URL) throws {
            var data = Data()
            func put<T>(_ value: T) {
                var v = value
                withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
            }
            put(UInt32(mesh.vertices.count))
            put(UInt32(mesh.indices.count))
            for v in mesh.vertices {
                put(v.x); put(v.y); put(v.z)
                put(v.nx); put(v.ny); put(v.nz)
                put(v.color); put(v.layer)
            }
            for idx in mesh.indices { put(idx) }
            put(UInt32(0)); put(Float(0))
            try data.write(to: url)
        }

        // 1. All 6 aircraft lined up nose-to-nose on the showcase apron (near & far).
        try writeBin(Map3DAirShowcase.mesh(.aircraft, far: false), to: outDir.appendingPathComponent("lineup-6-near.bin"))
        try writeBin(Map3DAirShowcase.mesh(.aircraft, far: true), to: outDir.appendingPathComponent("lineup-6-far.bin"))

        // 2. Airport apron with terminal, boarding bridges, ground vehicles, and
        //    mixed fleet including regionalJet100, wideJet, and longHaulWide tinted
        //    through the 7-livery dynamic tint path (`Map3DAircraft.drawn`).
        let baseAirport = Map3DAirShowcase.mesh(.cityAirport, far: false)
        let drawnByName = Dictionary(uniqueKeysWithValues: Map3DAircraft.drawn.map { ($0.name, $0) })
        // Build a dedicated international apron showcase with all 6 kinds parked
        // cleanly beside the city terminal & taxiway (using 7 distinct liveries).
        var intlStage = Map3DAirShowcase.Stage()
        intlStage.place(Map3DAirportStudies.model(.cityTerminal, far: false))
        intlStage.add { m in
            m.box(82, 0, 0, 140, 290, 0.08, Map3DStudyColor.deck)
        }
        let apronStands: [(kind: Map3DAircraft.Kind, livery: Int, x: Float, y: Float)] = [
            (.commuter19, 2, 55, -122),
            (.regional70, 0, 62, -92),
            (.regionalJet100, 4, 68, -56),
            (.narrowJet, 1, 74, -14),
            (.wideJet, 5, 86, 46),
            (.longHaulWide, 6, 92, 118),
        ]
        for stand in apronStands {
            let tint = Map3DAircraft.liveries[stand.livery]
            let raw = try XCTUnwrap(drawnByName[Map3DAircraft.name(stand.kind, far: false)])
            let tinted = Map3DModelPack.Model(
                name: raw.name,
                vertices: raw.vertices.map { v in
                    var copy = v
                    if copy.color >> 24 == 0 { copy.color = tint }
                    return copy
                },
                minimum: raw.minimum,
                maximum: raw.maximum
            )
            intlStage.place(tinted, x: stand.x, y: stand.y, degrees: 180)
        }
        intlStage.place(Map3DAirportStudies.model(.tug, far: false), x: 38, y: -14)
        intlStage.place(Map3DAirportStudies.model(.fuelTruck, far: false), x: 70, y: 12, degrees: 90)
        intlStage.place(Map3DAirportStudies.model(.baggageCart, far: false), x: 64, y: 76)
        intlStage.place(Map3DAirportStudies.model(.boardingStairs, far: false), x: 52, y: -56, degrees: 90)
        try writeBin(intlStage.mesh(), to: outDir.appendingPathComponent("airport-apron-6.bin"))
        try writeBin(baseAirport, to: outDir.appendingPathComponent("city-airport.bin"))
    }

    func testPaletteSwitchOnlyChangesLiverySlot() {
        for kind in Map3DAircraftStudies.Kind.allCases {
            let a = Map3DAircraftStudies.model(kind, far: false, palette: 0)
            let b = Map3DAircraftStudies.model(kind, far: false, palette: 2)
            XCTAssertEqual(a.vertices.count, b.vertices.count, kind.rawValue)
            var changed = 0
            for (va, vb) in zip(a.vertices, b.vertices) {
                XCTAssertEqual(va.x, vb.x)
                XCTAssertEqual(va.y, vb.y)
                XCTAssertEqual(va.z, vb.z)
                if va.color != vb.color {
                    XCTAssertEqual(va.color, Map3DAircraftStudies.paints[0])
                    XCTAssertEqual(vb.color, Map3DAircraftStudies.paints[2])
                    changed += 1
                }
            }
            XCTAssertGreaterThan(changed, 0, kind.rawValue)
        }
    }
}
