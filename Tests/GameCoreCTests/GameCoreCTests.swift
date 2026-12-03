import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// GameCore's C interface (decision 1117): the functions the Android app
/// calls give what GameCore and GamePresentation give for the same save.
final class GameCoreCTests: XCTestCase {
    /// The save the Android app carries: the Taoyuan Airport MRT at 16:40
    /// of its first day (`SaveFixtures/README.md`).
    static let save = "v107-terminal-platform-wait.json"

    private func saveData() throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("SaveFixtures").appendingPathComponent(Self.save))
    }

    private func load(_ data: Data) -> (handle: UnsafeMutableRawPointer?, error: String) {
        var error = [CChar](repeating: 0, count: 512)
        let handle = data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), &error, Int64(error.count))
        }
        return (handle, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    private func trains(_ handle: UnsafeMutableRawPointer?) -> [[Double]] {
        let count = Int(worldTrains(handle, nil, 0))
        var values = [Double](repeating: 0, count: count * trainStride)
        XCTAssertEqual(Int(worldTrains(handle, &values, Int32(count))), count)
        return (0..<count).map { Array(values[$0 * trainStride..<($0 + 1) * trainStride]) }
    }

    func testTheSaveRunsAsGameCoreRunsIt() throws {
        let data = try saveData()
        var world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let loaded = load(data)
        let handle = try XCTUnwrap(loaded.handle, loaded.error)
        defer { worldFree(handle) }

        XCTAssertEqual(worldSeconds(handle), world.clock.now.seconds)
        XCTAssertEqual(worldSetSpeed(handle, 7), 0, "7 tenths a tick is no speed of the game's")
        XCTAssertEqual(worldSetSpeed(handle, 10), 1)
        world.setSpeed(.x10)
        XCTAssertEqual(worldAdvance(handle, -1), 0)

        // Ten minutes of game time, a tick (a game second) at a time, as
        // the app runs it.
        var moved = false
        let before = trains(handle)
        for _ in 0..<600 {
            XCTAssertEqual(worldAdvance(handle, 1), 1)
            try world.advance(ticks: 1)
        }
        XCTAssertEqual(worldSeconds(handle), world.clock.now.seconds)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let placed = world.trains.filter { $0.position != nil }
        let after = trains(handle)
        XCTAssertEqual(after.count, placed.count)
        XCTAssertGreaterThan(after.count, 5, "the line's afternoon trains")
        for (values, train) in zip(after, placed) {
            let location = try XCTUnwrap(train.position.flatMap(world.location(of:)))
            let place = frame.coordinate(worldX: Double(location.position.x), worldY: Double(location.position.y))
            XCTAssertEqual(values[0], Double(train.id.rawValue))
            XCTAssertEqual(values[1], place.longitude, accuracy: 1e-9)
            XCTAssertEqual(values[2], place.latitude, accuracy: 1e-9)
            XCTAssertTrue((0..<360).contains(values[3]))
            XCTAssertEqual(values[4], trainState(train))
            if let earlier = before.first(where: { $0[0] == values[0] }), earlier[1] != values[1] || earlier[2] != values[2] { moved = true }
        }
        XCTAssertTrue(moved, "trains are running")
        XCTAssertTrue(after.contains { $0[4] == 1 }, "some are on their way")
        XCTAssertTrue(after.contains { $0[4] == 0 }, "some wait at a station")
    }

    func testTheMapTheTrackAndTheStations() throws {
        let data = try saveData()
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let loaded = load(data)
        let handle = try XCTUnwrap(loaded.handle, loaded.error)
        defer { worldFree(handle) }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))

        var longitude = 0.0, latitude = 0.0
        XCTAssertEqual(worldAnchor(handle, &longitude, &latitude), 1)
        XCTAssertEqual(longitude, frame.anchor.longitudeDegrees)
        XCTAssertEqual(latitude, frame.anchor.latitudeDegrees)

        // The track: nothing is written into a buffer too small.
        let needed = Int(worldTracks(handle, nil, 0))
        let lines = world.network.edges.compactMap { world.trackGeometry(of: $0.id)?.points }
        XCTAssertEqual(needed, lines.reduce(0) { $0 + 1 + 2 * $1.count })
        var values = [Double](repeating: -1, count: needed)
        XCTAssertEqual(Int(worldTracks(handle, &values, Int64(needed - 1))), needed)
        XCTAssertEqual(values.first, -1)
        XCTAssertEqual(Int(worldTracks(handle, &values, Int64(needed))), needed)
        var index = 0
        for points in lines {
            XCTAssertEqual(values[index], Double(points.count))
            let first = frame.coordinate(worldX: Double(points[0].x), worldY: Double(points[0].y))
            XCTAssertEqual(values[index + 1], first.longitude, accuracy: 1e-9)
            XCTAssertEqual(values[index + 2], first.latitude, accuracy: 1e-9)
            index += 1 + 2 * points.count
        }
        XCTAssertEqual(index, needed)

        XCTAssertEqual(Int(worldStationCount(handle)), world.stations.count)
        for (index, station) in world.stations.enumerated() {
            var name = [CChar](repeating: 0, count: 256)
            XCTAssertEqual(worldStation(handle, Int32(index), &longitude, &latitude, &name, Int32(name.count)), station.isDepot ? 2 : 1)
            XCTAssertEqual(String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self), station.name)
            let place = frame.coordinate(worldX: Double(station.point.x), worldY: Double(station.point.y))
            XCTAssertEqual(longitude, place.longitude, accuracy: 1e-9)
            XCTAssertEqual(latitude, place.latitude, accuracy: 1e-9)
        }
        XCTAssertEqual(worldStation(handle, Int32(world.stations.count), &longitude, &latitude, nil, 0), 0)

        // A name longer than its buffer is cut at a whole character.
        if let station = world.stations.first(where: { $0.name.utf8.count > $0.name.unicodeScalars.count }),
           let index = world.stations.firstIndex(of: station) {
            var short = [CChar](repeating: 0x7F, count: 5)
            _ = worldStation(handle, Int32(index), &longitude, &latitude, &short, 5)
            let cut = String(decoding: short.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            XCTAssertTrue(station.name.hasPrefix(cut))
            XCTAssertFalse(cut.unicodeScalars.contains("\u{FFFD}"))
        }
    }

    func testWhatIsNotASaveIsRefusedWithAReason() {
        let refused = load(Data(#"{"saveVersion": 1}"#.utf8))
        XCTAssertNil(refused.handle)
        XCTAssertFalse(refused.error.isEmpty)
        XCTAssertNil(load(Data()).handle)
        // No world: every question answers nothing rather than crashing.
        XCTAssertEqual(worldSeconds(nil), 0)
        XCTAssertEqual(worldTrains(nil, nil, 0), 0)
        XCTAssertEqual(worldAdvance(nil, 1), 0)
        worldFree(nil)
    }
}
