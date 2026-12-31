import Foundation
@testable import GamePresentation
import XCTest

/// Registered bus models (``Map3DBusRegistry``), each keeping its own
/// geometry and hash lock file under `tools/bus-models/locks/<id>.json`.
final class Map3DBusRegistryTests: XCTestCase {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Every `Map3DBusRegistration(id: …)` in `Sources/GamePresentation` is
    /// listed once in `Map3DBusRegistryList.swift`, and has a 1-to-1 lock file
    /// under `tools/bus-models/locks/`.
    func testTheListIsEveryRegistrationInTheSources() throws {
        let sources = Self.root.appendingPathComponent("Sources/GamePresentation")
        var declared: [String] = []
        let pattern = try NSRegularExpression(pattern: #"Map3DBusRegistration\(\s*id:\s*"([^"]+)""#)
        for name in try FileManager.default.contentsOfDirectory(atPath: sources.path) where name.hasSuffix(".swift") {
            let text = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                declared.append(String(text[Range(match.range(at: 1), in: text)!]))
            }
        }
        let listed = Map3DBusRegistry.buses.map(\.id)
        XCTAssertEqual(listed.count, Set(listed).count, "a bus listed twice: \(listed)")
        XCTAssertEqual(
            Set(declared), Set(listed),
            "add `<Type>.registration,` to Map3DBusRegistryList.swift for each of \(Set(declared).subtracting(listed).sorted())"
        )
        let locks = Self.root.appendingPathComponent("tools/bus-models/locks")
        let files = try FileManager.default.contentsOfDirectory(atPath: locks.path).filter { $0.hasSuffix(".json") }
        XCTAssertEqual(Set(files), Set(listed.map { $0 + ".json" }), "one lock file per registered bus")
    }

    /// Every registered bus joins `Map3DModelPack.standard` with valid bounds,
    /// triangle budget, ground contact, glowing lamps, and no trainGlass layer.
    func testEveryRegisteredBusJoinsThePackWithinBudget() throws {
        let pack = Map3DModelPack.standard
        let names = Map3DBusRegistry.buses.map(\.modelName)
        XCTAssertEqual(names.count, Set(names).count, "two registered buses share a model name")
        for bus in Map3DBusRegistry.buses {
            let index = try XCTUnwrap(pack.index(of: bus.modelName), "\(bus.id) missing from standard pack")
            let model = pack.models[index]
            XCTAssertEqual(model.name, bus.modelName)
            XCTAssertTrue(Map3DCityBus.canFit(model), "\(bus.id) must have non-zero size")
            XCTAssertTrue(bus.triangles.contains(model.triangleCount), "\(bus.id): \(model.triangleCount) tris outside \(bus.triangles)")
            XCTAssertEqual(model.length, bus.length, accuracy: 0.35, "\(bus.id) length")
            XCTAssertEqual(model.maximum.z, bus.height, accuracy: 0.25, "\(bus.id) height")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.05, "\(bus.id) wheels on ground")
            XCTAssertTrue(model.vertices.contains(where: \.glows), "\(bus.id) has night lamps")
            XCTAssertFalse(model.vertices.contains { $0.layer == Map3DVertex.trainGlass }, "\(bus.id) must not use trainGlass")
            XCTAssertEqual(Map3DBusRegistry.registration(ofModel: bus.modelName)?.id, bus.id)
        }
    }
}
