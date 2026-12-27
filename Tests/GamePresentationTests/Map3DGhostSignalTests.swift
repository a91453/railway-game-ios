import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2288 on the real map: round Taipei's viaducts and its bridges
/// over the Tamsui, each traffic signal and pedestrian signal belongs to a
/// crossroads of the streets on the ground, and nothing of the street
/// stands in the river. Before it, where two decks parted (忠孝橋 and
/// 環河快速道路) their crossroads' signals stood under them, on the water
/// and on the grass.
final class Map3DGhostSignalTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Point = Map3DBaseMap.Point

    /// What stands round a place, and what of it should not.
    struct Count {
        var signals = 0, walks = 0, furniture = 0
        /// Signals and pedestrian signals of a crossroads the ground has not.
        var ghostSignals = 0, ghostWalks = 0
        /// Over the base map's water.
        var wetSignals = 0, wetWalks = 0, wetFurniture = 0
    }

    private func count(_ name: String, _ latitude: Double, _ longitude: Double, reach: Double) throws -> Count {
        let (builder, roads, _) = try Map3DRoadStackRampTests.site(.taiwan, latitude, longitude, reach: reach)
        let signalModels = Set([Map3DProp.signalGo, .signalStop, .signalAmber].compactMap { Builder.propModels[$0] })
        let walkHead = try XCTUnwrap(Builder.walkModels).placed.head
        let others = Set([Map3DProp.busStop, .vending, .lamp, .pole, .tree].compactMap { Builder.propModels[$0] }
            + [Builder.sceneryModels[.busStopPole], Builder.sceneryModels[.postBoxes], Builder.bikeParkingModels[.rack]].compactMap { $0 }
            + Builder.bicycleModels.values + Builder.natureTreeModels.values)
        // The crossroads of the streets on the ground alone: where their
        // signals and pedestrian signals are planned.
        let ground = Map3DRoadMarkings(roads.filter { $0.bridgeLevel == 0 })
        let signalFeet = ground.signals.map(\.foot), walkFeet = ground.walks.map(\.foot)
        // A piece planned in a lane steps out of it, at most twice.
        let step = 2 * (Builder.laneStep + Builder.laneShoulder) + 0.1
        func planned(_ p: Point, _ feet: [Point]) -> Bool { feet.contains { Map3DRoadMarkings.distance($0, p) <= step } }
        var count = Count()
        for instance in builder.props.values.flatMap({ $0 }) {
            let foot = Map3DPoint(instance.transform[12], instance.transform[13], instance.transform[14])
            let p = Point(x: Double(foot.x), z: Double(foot.z)), wet = builder.isOverWater(foot)
            if signalModels.contains(instance.model) {
                count.signals += 1
                count.wetSignals += wet ? 1 : 0
                count.ghostSignals += planned(p, signalFeet) ? 0 : 1
            } else if instance.model == walkHead {
                count.walks += 1
                count.wetWalks += wet ? 1 : 0
                count.ghostWalks += planned(p, walkFeet) ? 0 : 1
            } else if others.contains(instance.model) {
                count.furniture += 1
                count.wetFurniture += wet ? 1 : 0
            }
        }
        print("decision 2288, \(name): \(roads.filter { $0.bridgeLevel > 0 }.count) of \(roads.count) roads on bridges; \(count)")
        return count
    }

    private func assertNoGhosts(_ name: String, _ latitude: Double, _ longitude: Double, reach: Double = 900, file: StaticString = #filePath, line: UInt = #line) throws {
        let count = try count(name, latitude, longitude, reach: reach)
        XCTAssertGreaterThan(count.signals, 0, "\(name): the streets' own signals", file: file, line: line)
        XCTAssertGreaterThan(count.walks, 0, "\(name): the streets' own pedestrian signals", file: file, line: line)
        XCTAssertEqual(count.ghostSignals, 0, "\(name): signals of no crossroads", file: file, line: line)
        XCTAssertEqual(count.ghostWalks, 0, "\(name): pedestrian signals of no crossroads", file: file, line: line)
        XCTAssertEqual(count.wetSignals, 0, "\(name): signals in the water", file: file, line: line)
        XCTAssertEqual(count.wetWalks, 0, "\(name): pedestrian signals in the water", file: file, line: line)
        XCTAssertEqual(count.wetFurniture, 0, "\(name): street furniture in the water", file: file, line: line)
    }

    /// 忠孝橋 over the Tamsui, from 三重 to 西門: 6 signals and 27
    /// pedestrian signals of no crossroads before, 3 and 12 in the river.
    func testZhongxiaoBridgeOverTheTamsui() throws {
        try assertNoGhosts("忠孝橋", 25.0495, 121.5020, reach: 1_100)
    }

    /// 圓山, by the Keelung River: 1 and 2 before, and 9 pieces of street
    /// furniture in the river.
    func testYuanshanByTheKeelungRiver() throws {
        try assertNoGhosts("圓山", 25.0705, 121.5365)
    }

    /// 建國高架 over 忠孝東路 and 市民大道: none before either; the streets
    /// under the viaduct keep their own.
    func testJianguoViaductOverZhongxiaoEastRoad() throws {
        try assertNoGhosts("建國高架×忠孝東路", 25.0415, 121.5377)
    }
}
