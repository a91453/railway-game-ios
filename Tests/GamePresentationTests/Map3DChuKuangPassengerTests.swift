import XCTest
@testable import GamePresentation

/// Decision 1137: the studio's Chu-Kuang coach (assets-2 #1007); decision
/// 1302: its third round (#1355), 4,028 and 1,732 triangles.
final class Map3DChuKuangPassengerTests: XCTestCase {
    func testTheStudiosCoachNearAndFar() {
        let near = Map3DChuKuangPassenger.model(), far = Map3DChuKuangPassenger.model(far: true)
        XCTAssertEqual(near.triangleCount, 4_028)
        XCTAssertEqual(far.triangleCount, 1_732)
        for m in [near, far] {
            XCTAssertEqual(m.minimum.z, 0, accuracy: 0.0001, "its wheels on the rail")
            XCTAssertEqual(m.length, 20, accuracy: 0.001)
            XCTAssertEqual(m.maximum.y - m.minimum.y, 2.885, accuracy: 0.001, "the real coach's width")
            XCTAssertEqual(m.maximum.z, 3.797, accuracy: 0.002)
            XCTAssertFalse(m.vertices.contains(where: \.glows))
            XCTAssertTrue(m.vertices.contains { $0.layer == Map3DVertex.trainGlass }, "its windows marked glass")
            XCTAssertTrue(m.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        }
    }

    /// Cream above, a white line under the windows, orange below, on the
    /// sides (the long side faces have vertices only near the ends, so
    /// they are picked by their normals). The orange also frames the
    /// doors and the ends, so only its lowest reach is asked.
    func testTheChuKuangPaintIsCreamAboveAndOrangeBelow() throws {
        let paint = Map3DChuKuangPassenger.Paint.chuKuang
        let side = Map3DChuKuangPassenger.model().vertices.filter { abs($0.ny) > 0.9 }
        let orange = side.filter { $0.color == paint.body }.map(\.z)
        let cream = side.filter { $0.color == paint.upper }.map(\.z)
        let line = side.filter { $0.color == paint.line }.map(\.z)
        let lineLow = try XCTUnwrap(line.min()), lineHigh = try XCTUnwrap(line.max())
        XCTAssertTrue(lineLow > 1.8 && lineHigh < 2.0, "the line under the windows")
        XCTAssertLessThan(try XCTUnwrap(orange.min()), lineLow, "orange below the line")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(cream.min()), lineHigh, "cream above it")
    }

    /// Each paint changes only the three painted parts, every vertex where it is.
    func testPaintsChangeOnlyTheShellsThreeParts() {
        let base = Map3DChuKuangPassenger.model()
        let painted = Map3DChuKuangPassenger.Paint.chuKuang
        let parts: Set<UInt32> = [painted.body, painted.line, painted.upper]
        for paint in [Map3DChuKuangPassenger.Paint.mingRi, .formosaStar] {
            let other = Map3DChuKuangPassenger.model(paint: paint)
            XCTAssertEqual(other.vertices.map(\.position), base.vertices.map(\.position))
            for (a, b) in zip(base.vertices, other.vertices) where a.color != b.color {
                XCTAssertTrue(parts.contains(a.color))
            }
            XCTAssertNotEqual(other.name, base.name)
        }
    }

    func testTheCoachIsOnlyInTheSets() {
        let names = Set(Map3DModelPack.standard.models.map(\.name))
        XCTAssertFalse(names.contains("chukuang-standard"))
        XCTAssertTrue(names.contains("set-E500CK-car"))
        XCTAssertTrue(names.contains("set-MINGRI-car"))
    }
}
