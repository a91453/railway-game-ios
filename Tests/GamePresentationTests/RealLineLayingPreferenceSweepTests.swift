import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1400: the Hanshin Namba Line's legs into Osaka-Namba keep
/// their lane and way (REVIEW-L52 P3-7, ``RealLineLaying/preferring(_:to:platform:alternates:)``),
/// a four-track line's pieces are taken by position, never by a forced
/// look-up (REVIEW-L52 P3-8, ``QuadTrackLaying/laidOrder(main:order:)``),
/// and the lists the Airport Express's joining gave the Tung Chung Line
/// go once the two are laid apart again (REVIEW-L51 P3-2,
/// ``RealLineLaying/releasedFromOwnPlatforms(_:at:)``,
/// ``RealLineLaying/corridorHostsJoined(left:realLine:in:)``).
final class RealLineLayingPreferenceSweepTests: XCTestCase {
    private static func platform(_ edge: Int, station: Int = 1) -> TrackPlatform {
        TrackPlatform(station: StationID(rawValue: station), edge: .edge(edge), start: 0, end: 100)
    }

    // MARK: P3-7, the Namba legs

    func testTheNambaLegsKeepTheirLaneAndWay() {
        let namba = (1...4).map { Self.platform($0) }
        let elsewhere = Self.platform(9)
        let onward = Self.platform(7, station: 2)
        let way = [TrackTraversal(edge: .edge(5), direction: .forward), TrackTraversal(edge: namba[0].edge, direction: .backward)]
        let astray = [TrackTraversal(edge: .edge(5), direction: .forward), TrackTraversal(edge: elsewhere.edge, direction: .forward)]
        let preferences = [
            LineRoutePreference(from: 1, to: 0, tracks: way, platform: namba[0], lane: .express),
            LineRoutePreference(from: 2, to: 0, tracks: astray, platform: elsewhere, lane: .local),
            LineRoutePreference(from: 1, to: 0, platform: elsewhere),
            LineRoutePreference(from: 0, to: 1, tracks: [way[0]], platform: onward, lane: .express),
        ]
        let rebuilt = RealLineLaying.preferring(preferences, to: 0, platform: namba[0], alternates: Array(namba[1...3]))
        XCTAssertEqual(rebuilt.count, preferences.count)
        // Every leg into Namba: its first platform and the three after it.
        for leg in rebuilt.prefix(3) {
            XCTAssertEqual(leg.platform, namba[0])
            XCTAssertEqual(leg.alternates, Array(namba[1...3]))
        }
        // Its lane, always.
        XCTAssertEqual(rebuilt.map(\.lane), [.express, .local, nil, .express])
        // Its way when that ends on the first platform's track; not one to another platform.
        XCTAssertEqual(rebuilt[0].tracks, way)
        XCTAssertEqual(rebuilt[1].tracks, [])
        XCTAssertEqual(rebuilt[2].tracks, [])
        // A leg elsewhere is as it was.
        XCTAssertEqual(rebuilt[3], preferences[3])
    }

    /// The acquisition rebuilds Namba's legs through the helper.
    func testTheAcquisitionRebuildsNambaThroughTheHelper() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GamePresentation/RealLineAcquisition.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("preferences = Self.preferring(preferences, to: 0, platform: namba[0], alternates: Array(namba[1...3]))"))
        XCTAssertFalse(source.contains("return LineRoutePreference(from: pref.from, to: 0, platform: namba[0], alternates: Array(namba[1...3]))"))
    }

    // MARK: P3-8, the four tracks' order

    func testTheQuadTracksAreLaidMainFirstByPosition() throws {
        typealias Track = QuadTrackLaying.Track
        let order = [Track(lane: .express, up: false), Track(lane: .local, up: false), Track(lane: .local, up: true), Track(lane: .express, up: true)]
        let laid = try XCTUnwrap(QuadTrackLaying.laidOrder(main: order[1], order: order))
        XCTAssertEqual(laid, [order[1], order[0], order[2], order[3]])
        XCTAssertEqual(QuadTrackLaying.laidOrder(main: order[0], order: order), order)
        // A track named twice, too few or too many, or the main not among them: nothing laid, no crash.
        XCTAssertNil(QuadTrackLaying.laidOrder(main: order[1], order: [order[0], order[1], order[1], order[3]]))
        XCTAssertNil(QuadTrackLaying.laidOrder(main: order[0], order: [order[0], order[0], order[0], order[0]]))
        XCTAssertNil(QuadTrackLaying.laidOrder(main: order[1], order: Array(order.prefix(3))))
        XCTAssertNil(QuadTrackLaying.laidOrder(main: order[1], order: order + [order[2]]))
        XCTAssertNil(QuadTrackLaying.laidOrder(main: order[3], order: [order[0], order[1], order[2], order[0]]))
        XCTAssertNil(QuadTrackLaying.laidOrder(main: order[1], order: []))
    }

    /// The laying takes each piece's track by position, with no forced
    /// unwrap left.
    func testTheLayingHasNoForcedLookUp() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GamePresentation/RealLineQuadTrack.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("tracks.first { $0.value == number }!"))
        XCTAssertTrue(source.contains("for (key, plan) in zip(laidOrder, plans) {"))
        XCTAssertTrue(source.contains("guard let laidOrder = Self.laidOrder(main: main, order: order) else { return nil }"))
    }

    // MARK: L51 P3-2, the host's lists

    /// Kept to their own platforms (decision 1281) and released again, the
    /// host's legs are as they were: one platform each, with their way and
    /// lane; kept once more, the same lists.
    func testTheHostsListsGoWhenTheLinesArePartedAgain() {
        let p = Self.platform(1), q = Self.platform(2)
        let stops = [StationID(rawValue: 2), StationID(rawValue: 1), StationID(rawValue: 2)]
        let network = RealLineQuadTrackTests.otherLineAtTheStation()
        let way = [TrackTraversal(edge: .edge(1), direction: .forward)]
        let original = [
            LineRoutePreference(from: 0, to: 1, tracks: way, platform: p),
            LineRoutePreference(from: 2, to: 1, platform: q),
            LineRoutePreference(from: 0, to: 1, platform: p, lane: .local),
            LineRoutePreference(from: 2, to: 1, platform: q, lane: .local),
        ]
        let kept = RealLineLaying.keptToOwnPlatforms(original, stops: stops, in: network)
        XCTAssertEqual(kept.map(\.alternates), [[q], [p], [q], [p]], "joined: each lists its own other platform")
        let released = RealLineLaying.releasedFromOwnPlatforms(kept, at: [1])
        XCTAssertEqual(released, original, "parted: as before they were joined")
        XCTAssertEqual(RealLineLaying.keptToOwnPlatforms(released, stops: stops, in: network), kept, "joined again: the same lists")
        // Only the stops named.
        XCTAssertEqual(RealLineLaying.releasedFromOwnPlatforms(kept, at: [0, 2]), kept)
        XCTAssertEqual(RealLineLaying.releasedFromOwnPlatforms(original, at: [1]), original)
    }

    /// A list that is not the rule's (another line's platform in it, or
    /// fewer of the line's own than it names) stays.
    func testOtherListsStay() {
        let p = Self.platform(1), q = Self.platform(2), r = Self.platform(3), s = Self.platform(4)
        let theirs = [
            LineRoutePreference(from: 0, to: 1, platform: p, alternates: [r]),
            LineRoutePreference(from: 2, to: 1, platform: q),
        ]
        // p's list names r alone, where the rule would name both of the
        // others listed at the station (q and r): not the rule's.
        XCTAssertEqual(RealLineLaying.releasedFromOwnPlatforms(theirs, at: [1]), theirs)
        let shorter = [
            LineRoutePreference(from: 0, to: 1, platform: p, alternates: [q]),
            LineRoutePreference(from: 2, to: 1, platform: r),
            LineRoutePreference(from: 3, to: 1, platform: s),
        ]
        XCTAssertEqual(RealLineLaying.releasedFromOwnPlatforms(shorter, at: [1]), shorter)
        let repeated = [LineRoutePreference(from: 0, to: 1, platform: p, alternates: [q, q]), LineRoutePreference(from: 2, to: 1, platform: q)]
        XCTAssertEqual(RealLineLaying.releasedFromOwnPlatforms(repeated, at: [1]), repeated)
    }

    /// Only a line that left track still joined to its host's, joined
    /// between stations as the Airport Express is, counts: nothing left,
    /// a line with no such stretch, Haruka with the JR Kyoto Line (decision
    /// 2612) not bought and the Nagasaki trams' routes do not.
    func testOnlyTheAirportExpressShapeCounts() {
        let world = GameWorld.newGame()
        XCTAssertEqual(RealLineLaying.corridorHostsJoined(left: [], realLine: "hkmtr:AEL", in: world), [])
        XCTAssertEqual(RealLineLaying.corridorHostsJoined(left: [.edge(1)], realLine: "hkmtr:AEL", in: world), [], "the host not bought")
        for line in ["hkmtr:TCL", "jrwest:HRK", "nagasakitram:5"] {
            XCTAssertEqual(RealLineLaying.corridorHostsJoined(left: [.edge(1)], realLine: line, in: world), [], line)
        }
    }

    /// The purchase reads what the line left before taking it up, and
    /// releases the host's lists only when laid apart after being joined.
    func testThePurchaseReleasesOnlyWhenPartedAfterJoining() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GamePresentation/RealLineAcquisition.swift"), encoding: .utf8)
        let read = try XCTUnwrap(source.range(of: "let joinedBefore = Self.corridorHostsJoined(left: world.trackLeft(by: acquisition.realLine), realLine: acquisition.realLine, in: world)"))
        let cleared = try XCTUnwrap(source.range(of: "try acquisition.clearing?.apply(to: &world)", range: read.upperBound..<source.endIndex))
        XCTAssertLessThan(read.lowerBound, cleared.lowerBound)
        let joined = try XCTUnwrap(source.range(of: "if acquisition.pieces.contains(where: { $0.gaps != nil }) {"))
        let parted = try XCTUnwrap(source.range(of: "} else if !joinedBefore.isEmpty {", range: joined.upperBound..<source.endIndex))
        XCTAssertTrue(source[parted.upperBound...].contains("Self.releasedFromOwnPlatforms(host.routePreferences, at: at)"))
    }
}
