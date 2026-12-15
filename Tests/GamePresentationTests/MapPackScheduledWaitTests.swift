@testable import GamePresentation
import XCTest

/// Decision 1597 (REVIEW-L55 P2-3): the wait for a download the system
/// already has scheduled goes on while it has not begun, and an earlier
/// version left on the device is not taken as the newest.
final class MapPackScheduledWaitTests: XCTestCase {
    private typealias Reading = MapPackScheduledWait.Reading
    private let grace = MapPackScheduledWait.graceSeconds

    // MARK: - Reading the system's status

    func testWhatTheStatusSays() {
        // Not on the device: short of what was asked, either way.
        XCTAssertEqual(Reading.of(downloading: false, onDevice: false, latest: false, versionBehind: nil, updatePending: false).behind, true)
        XCTAssertEqual(Reading.of(downloading: false, onDevice: false, latest: true, versionBehind: nil, updatePending: false).behind, true)
        // On the device and any version will do.
        XCTAssertEqual(Reading.of(downloading: false, onDevice: true, latest: false, versionBehind: true, updatePending: true).behind, false)
        // Asked for the newest: the version on the device first, then the status.
        XCTAssertEqual(Reading.of(downloading: false, onDevice: true, latest: true, versionBehind: true, updatePending: false).behind, true)
        XCTAssertEqual(Reading.of(downloading: false, onDevice: true, latest: true, versionBehind: false, updatePending: true).behind, false)
        XCTAssertEqual(Reading.of(downloading: false, onDevice: true, latest: true, versionBehind: nil, updatePending: true).behind, true)
        XCTAssertNil(Reading.of(downloading: false, onDevice: true, latest: true, versionBehind: nil, updatePending: false).behind)
        XCTAssertTrue(Reading.of(downloading: true, onDevice: true, latest: true, versionBehind: nil, updatePending: false).downloading)
    }

    // MARK: - The wait

    /// REVIEW-L55 P2-3: scheduled, not begun, and the pack on the device
    /// older: 0.7.0 (174) stopped waiting at once; it waits (the stall
    /// watch gives up on it), through its download, until the new version
    /// is there.
    func testAScheduledDownloadNotYetBegunIsWaitedFor() {
        var wait = MapPackScheduledWait(startedAt: 0)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: true), now: 0), .wait)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: true), now: grace * 3), .wait, "past the grace too")
        XCTAssertEqual(wait.step(Reading(downloading: true, behind: true), now: grace * 3 + 2), .wait)
        XCTAssertTrue(wait.sawDownload)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: false), now: grace * 3 + 4), .over)
    }

    func testADownloadThatEndedStillBehindIsWaitedForAWhileThenChecked() {
        var wait = MapPackScheduledWait(startedAt: 0)
        XCTAssertEqual(wait.step(Reading(downloading: true, behind: true), now: 10), .wait)
        // Installing it may take a moment after the download.
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: true), now: 12), .wait)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: true), now: 10 + grace - 1), .wait)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: true), now: 10 + grace), .over)
        XCTAssertTrue(MapPackScheduledWait.isStillEarlier(latest: true, behind: true), "and not taken as the newest")
    }

    func testAStatusThatSaysNothingIsWaitedThroughForTheGrace() {
        var wait = MapPackScheduledWait(startedAt: 100)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: nil), now: 100), .wait)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: nil), now: 100 + grace - 0.5), .wait)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: nil), now: 100 + grace), .over)
    }

    func testAPackAlreadyAsAskedEndsTheWaitAtOnce() {
        var wait = MapPackScheduledWait(startedAt: 0)
        XCTAssertEqual(wait.step(Reading(downloading: false, behind: false), now: 0), .over)
        XCTAssertFalse(wait.sawDownload)
    }

    // MARK: - After the wait

    func testOnlyAnEarlierVersionAskedForItsNewestIsStillEarlier() {
        XCTAssertTrue(MapPackScheduledWait.isStillEarlier(latest: true, behind: true))
        XCTAssertFalse(MapPackScheduledWait.isStillEarlier(latest: true, behind: false))
        XCTAssertFalse(MapPackScheduledWait.isStillEarlier(latest: true, behind: nil), "the system does not say: taken as before")
        XCTAssertFalse(MapPackScheduledWait.isStillEarlier(latest: false, behind: true), "any version was asked for")
    }

    func testTheReportSaysWhichVersions() {
        XCTAssertEqual(MapPackStillEarlier(wanted: 3, local: 2).description, "scheduled download ended still earlier than v3 (on device v2)")
        XCTAssertEqual(MapPackStillEarlier(wanted: 3, local: nil).description, "scheduled download ended still earlier than v3")
    }
}
