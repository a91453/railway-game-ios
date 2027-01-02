import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1331 (MAP-PACK-RESILIENCE-B05-B06): a map pack's fetch gives up
/// on a call to the system that never answers (``MapPackPhaseDeadline``),
/// a download standing still past its start (``MapPackStallWatch``), and
/// the player can cancel one downloading now; what the settings and the
/// map picker say follows what the downloader does.
final class MapPackPhaseDeadlineTests: XCTestCase {
    override func tearDown() {
        for city in OverseasMap.allCases {
            MapPackDownloads.forget(city)
            MapPackDownloads.noteRemoval(city, failed: false)
            for part in city.parts {
                MapPackDownloads.forget(part)
                MapPackDownloads.noteRemoval(part, failed: false)
            }
        }
        super.tearDown()
    }

    /// A call that waits until it is let go, whether cancelled or not, as
    /// the system's calls did on 0.6.0 (167).
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var waiter: CheckedContinuation<Void, Never>?
        private var open = false

        func wait() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                if open {
                    lock.unlock()
                    continuation.resume()
                } else {
                    waiter = continuation
                    lock.unlock()
                }
            }
        }

        func release() {
            lock.lock()
            open = true
            let waiting = waiter
            waiter = nil
            lock.unlock()
            waiting?.resume()
        }
    }

    // MARK: - F1: MapPackPhaseDeadline

    /// Neither the timer nor the system call is allowed to finish until
    /// the caller has returned and both tasks have received cancellation.
    func testCallerCancellationReturnsBeforeTheDeadlineAndTheRemovalEnds() async throws {
        let pending = MapPackPendingRemovals()
        let id = "mappack-kansai"
        let timer = Gate(), removal = Gate()
        defer {
            timer.release()
            removal.release()
        }
        let timerStarted = XCTestExpectation(description: "timer started")
        let workStarted = XCTestExpectation(description: "removal started")
        let timerCancelled = XCTestExpectation(description: "timer cancelled")
        let workCancelled = XCTestExpectation(description: "removal cancelled")
        let returned = XCTestExpectation(description: "caller received CancellationError")
        let caller = Task {
            do {
                try await MapPackPhaseDeadline.remove(id, pending: pending, sleep: { _ in
                    await withTaskCancellationHandler {
                        timerStarted.fulfill()
                        await timer.wait()
                    } onCancel: { timerCancelled.fulfill() }
                }) {
                    await withTaskCancellationHandler {
                        workStarted.fulfill()
                        await removal.wait()
                    } onCancel: { workCancelled.fulfill() }
                }
                XCTFail("the cancelled caller should throw")
            } catch is CancellationError {
                returned.fulfill()
            } catch {
                XCTFail("unexpected \(error)")
            }
        }
        await fulfillment(of: [timerStarted, workStarted], timeout: 2)
        caller.cancel()
        await fulfillment(of: [returned, timerCancelled, workCancelled], timeout: 2)
        XCTAssertTrue(pending.isPending(id), "a cancelled removal might still go through")
        removal.release()
        for _ in 0..<200 where pending.isPending(id) {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(pending.isPending(id))
    }

    func testCancellationBeforeRegistrationSkipsRemovalAndClearsItsToken() async {
        let pending = MapPackPendingRemovals()
        let id = "mappack-kansai"
        let start = Gate()
        let caller = Task {
            await start.wait()
            try await MapPackPhaseDeadline.remove(id, pending: pending) {
                XCTFail("an already cancelled caller must not start a removal")
            }
        }
        caller.cancel()
        start.release()
        do {
            try await caller.value
            XCTFail("the cancelled caller should throw")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertFalse(pending.isPending(id))
    }

    /// A manifest that never comes is given up on after its deadline, as a
    /// stalled download: Try Again, not reinstall advice.
    func testACallThatNeverAnswersIsGivenUpOn() async {
        let gate = Gate()
        defer { gate.release() }
        do {
            _ = try await MapPackPhaseDeadline.run(.manifest, sleep: { _ in }) { () async throws -> Int in
                await gate.wait()
                return 1
            }
            XCTFail("it should time out")
        } catch let timeout as MapPackPhaseTimeout {
            XCTAssertEqual(timeout, MapPackPhaseTimeout(phase: .manifest, seconds: 45))
            XCTAssertEqual(MapPackTrouble(failure: timeout.description), .stalled)
            XCTAssertEqual(MapPackTrouble(failure: "ensure(kansai v3): manifest: \(timeout)"), .stalled)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    /// A call that answers before its deadline gives its answer, or its
    /// error, once.
    func testACallThatAnswersFirstWins() async throws {
        let value = try await MapPackPhaseDeadline.run(.checkForUpdates, sleep: { _ in
            try? await Task.sleep(nanoseconds: 3_600_000_000_000)
        }) { 7 }
        XCTAssertEqual(value, 7)

        struct Refused: Error, Equatable {}
        do {
            _ = try await MapPackPhaseDeadline.run(.remove, sleep: { _ in
                try? await Task.sleep(nanoseconds: 3_600_000_000_000)
            }) { () async throws -> Int in throw Refused() }
            XCTFail("it should throw")
        } catch {
            XCTAssertEqual(error as? Refused, Refused())
        }
    }

    /// The deadlines: under the minute a download may stand still at its
    /// start; removing, a local step, shorter.
    func testEachPhaseHasItsDeadline() {
        XCTAssertEqual(MapPackPhaseDeadline.seconds(.manifest), 45)
        XCTAssertEqual(MapPackPhaseDeadline.seconds(.checkForUpdates), 45)
        XCTAssertEqual(MapPackPhaseDeadline.seconds(.remove), 30)
        for phase in MapPackPhase.allCases {
            XCTAssertLessThan(TimeInterval(MapPackPhaseDeadline.seconds(phase)), MapPackStallWatch.seconds)
        }
        XCTAssertEqual(
            MapPackPhaseTimeout(phase: .checkForUpdates, seconds: 45).description,
            "stalled: checkForUpdates did not answer in 45 s"
        )
    }

    /// Calls given up on, however many, are no sign of the system's broken
    /// cache: the player is not told to delete the app.
    func testATimeoutIsNotReinstallAdvice() {
        let failures = [
            "manifest: \(MapPackPhaseTimeout(phase: .manifest, seconds: 45))",
            "checkForUpdates: \(MapPackPhaseTimeout(phase: .checkForUpdates, seconds: 45))",
            "\(MapPackPhaseTimeout(phase: .remove, seconds: 30))",
        ]
        XCTAssertFalse(MapPackTrouble.needsReinstall(failures))
        XCTAssertTrue(MapPackTrouble.needsReinstall(failures + ["NSCocoaErrorDomain (513): ensure"]))
    }

    // MARK: - F2, F3: MapPackStallWatch past its start

    /// A download standing still at 37% is given up on after
    /// ``MapPackStallWatch/lateSeconds``, not after the minute of its start.
    func testALateDownloadStandingStillIsGivenUpOnAfterLateSeconds() {
        var watch = MapPackStallWatch(startedAt: 0)
        watch.noteProgress(0.37, at: 10)
        XCTAssertNil(watch.stall(now: 10 + 60))
        XCTAssertNil(watch.stall(now: 10 + 149))
        XCTAssertEqual(watch.stall(now: 10 + 150), MapPackStall(seconds: 150, percent: 37))
    }

    /// Decision 2613: what the system says besides progress. One that began
    /// or ended moved, once for the same bytes; pauses never count, so one
    /// that pauses and begins over and over still times out.
    func testPausesAndRepeatedStartsDoNotHideAStall() {
        var watch = MapPackStallWatch(startedAt: 0)
        watch.noteProgress(0.31, at: 10)
        for time in stride(from: 20.0, through: 150, by: 10) { watch.note(.paused, at: time) }
        XCTAssertEqual(watch.lastMove, 10)
        XCTAssertEqual(watch.stall(now: 160), MapPackStall(seconds: 150, percent: 31))
        watch.note(.began, at: 100)
        XCTAssertNil(watch.stall(now: 249))
        for time in stride(from: 110.0, through: 240, by: 10) {
            watch.note(.paused, at: time)
            watch.note(.began, at: time)
            watch.noteProgress(0.31, at: time)
        }
        XCTAssertEqual(watch.stall(now: 250), MapPackStall(seconds: 150, percent: 31))
        // All of it came: the system unpacks it, and has its own wait for that.
        watch.note(.ended, at: 240)
        XCTAssertNil(watch.stall(now: 389))
        XCTAssertNotNil(watch.stall(now: 390))
        // Further bytes, and a start counts again.
        watch.noteProgress(0.32, at: 300)
        watch.note(.began, at: 320)
        XCTAssertEqual(watch.lastMove, 320)
    }

    /// Decision 2613: looking in on a download standing still does not start
    /// its wait over, however often (an iPad stood at 31% that way).
    func testComingBackDoesNotStartTheWaitOver() {
        var watch = MapPackStallWatch(startedAt: 0)
        watch.noteProgress(0.31, at: 10)
        for time in stride(from: 30.0, through: 130, by: 20) { watch.noteResumed(at: time) }
        XCTAssertEqual(watch.lastMove, 10)
        XCTAssertNil(watch.stall(now: 159))
        XCTAssertEqual(watch.stall(now: 160), MapPackStall(seconds: 150, percent: 31))
        // At its start too.
        var start = MapPackStallWatch(startedAt: 0)
        start.noteResumed(at: 30)
        XCTAssertNotNil(start.stall(now: 60))
    }

    /// Decision 1331 & 2613: what the system did while the app was away was
    /// not heard, so a wait that ran out meanwhile is held open a moment for
    /// it to say so: once, until the download comes further.
    func testComingBackListensBeforeGivingUp() {
        var watch = MapPackStallWatch(startedAt: 0)
        watch.noteProgress(0.31, at: 10)
        watch.noteResumed(at: 600)
        XCTAssertNil(watch.stall(now: 614))
        XCTAssertEqual(watch.stall(now: 615), MapPackStall(seconds: 605, percent: 31))
        // Looking in again and again does not hold it open for ever.
        watch.noteResumed(at: 605)
        watch.noteResumed(at: 620)
        XCTAssertNotNil(watch.stall(now: 620))
        // A healthy one is heard of, and goes on.
        watch.noteProgress(0.8, at: 621)
        XCTAssertNil(watch.stall(now: 770))
        watch.noteResumed(at: 900)
        XCTAssertNil(watch.stall(now: 914), "held open once more since it came further")
        XCTAssertNotNil(watch.stall(now: 915))
    }

    // MARK: - F4: cancelling the one downloading

    /// The one at the front of the line cancelled (its fetch gives its turn
    /// back), the next one runs; one cancelled while waiting is skipped.
    func testCancellingTheOneAtTheFrontLetsTheNextGo() {
        var queue = MapPackDownloadQueue<String>()
        XCTAssertTrue(queue.ask("A"))
        XCTAssertFalse(queue.ask("B"))
        XCTAssertFalse(queue.ask("C"))
        XCTAssertFalse(queue.cancel("A"), "running, not waiting: its fetch is stopped instead")
        XCTAssertEqual(queue.finish("A"), "B")
        XCTAssertTrue(queue.cancel("C"))
        XCTAssertNil(queue.finish("B"))
        XCTAssertNil(queue.running)
    }

    /// A map the player asked for can be cancelled while it downloads, not
    /// only while it waits; one that comes with the app cannot. The row
    /// of the one downloading has no "starts once" note.
    func testAPackDownloadingNowCanBeCancelled() {
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: .downloading, carried: false, playing: false, queued: false), .cancel)
        XCTAssertEqual(MapPackChoices.offer(.fukuoka, status: .downloading, carried: false, playing: false), .cancel)
        XCTAssertEqual(MapPackChoices.offer(.hongKong, status: .downloading, carried: false, playing: false, queued: false), .none)
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: .downloading, carried: true, playing: false), .none, "the Debug app's own")
        let part = MapPackPart(city: .kansai, folder: "kansai-kyoto")
        XCTAssertEqual(MapPackChoices.offer(part, status: .downloading, carried: false, playing: false, queued: false), .cancel)
        XCTAssertNil(MapPackChoices.note(.cancel, .kansai, in: .english, queued: false))
        XCTAssertNil(MapPackChoices.note(.cancel, part, in: .english, queued: false))
        XCTAssertEqual(MapPackChoices.note(.cancel, .kansai, in: .english, queued: true), MapPackChoices.queuedNote(in: .english))
    }

    // MARK: - F5, F6, F7: what the player is told

    /// A download that came and could not be used is not fetched again by
    /// itself, so nothing says it is: the settings' row says it cannot be
    /// used, and the map picker sends the player to Download Again.
    func testARefusedDownloadDoesNotPromiseToComeByItself() {
        let refused = MapPackStatus.refused(.differsFromBundled)
        for language in DisplayLanguage.allCases {
            let text = OverseasMap.kansai.notDownloadedText(refused, in: language)
            for promise in ["by itself", "自動", "自動で"] { XCTAssertFalse(text.contains(promise), "\(language): \(text)") }
            XCTAssertEqual(refused.text(in: language, carried: false), language.text("Couldn't use the download", "下載的資料無法使用"))
        }
        XCTAssertEqual(
            OverseasMap.kansai.notDownloadedText(refused, in: .traditionalChinese),
            "日本・京阪神的地圖下載後無法使用，請到設定按「重新下載」。這張地圖上的存檔都會留著。"
        )
        XCTAssertEqual(refused.text(in: .english, carried: true), "Built-in data", "the Debug app reads its own")
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: refused, carried: false, playing: false), .download)
        // A download that did not come still says it comes by itself: it does.
        XCTAssertTrue(OverseasMap.kansai.notDownloadedText(.failed("offline"), in: .english).contains("by itself"))
    }

    /// A map waiting behind another's download says so in the map picker
    /// and on opening a save.
    func testAQueuedMapSaysItWaits() {
        XCTAssertEqual(
            OverseasMap.kansai.notDownloadedText(.downloading, in: .english, percent: 3, queued: true),
            "The map of Japan · Kansai is waiting for another map to finish downloading. You can play here once it has downloaded."
        )
        XCTAssertEqual(
            OverseasMap.kansai.notDownloadedText(.downloading, in: .traditionalChinese, queued: true),
            "日本・京阪神的地圖排在其他地圖後面下載，下載完就可以玩。"
        )
        XCTAssertTrue(OverseasMap.kansai.notDownloadedText(.downloading, in: .english, percent: 3).contains("(3%)"))
        MapPackDownloads.note(.kansai, .downloading)
        MapPackDownloads.noteQueued(.kansai, true)
        XCTAssertEqual(
            OverseasMap.kansai.notDownloadedText(in: .english),
            OverseasMap.kansai.notDownloadedText(.downloading, in: .english, queued: true)
        )
    }

    /// The reinstall advice asks the player to keep their saves first, in
    /// the words of the saves' list and the game menu.
    func testTheReinstallNoteKeepsTheSavesFirst() {
        let english = MapPackTrouble.reinstallNote(in: .english)
        XCTAssertTrue(english.contains("In iCloud"))
        XCTAssertTrue(english.contains("Export Save"))
        XCTAssertLessThan(try XCTUnwrap(english.range(of: "Export Save")).lowerBound, try XCTUnwrap(english.range(of: "deleted with the app")).lowerBound)
        let chinese = MapPackTrouble.reinstallNote(in: .traditionalChinese)
        XCTAssertTrue(chinese.contains("已在 iCloud"))
        XCTAssertTrue(chinese.contains("匯出存檔"))
        XCTAssertTrue(MapPackTrouble.reinstallNote(in: .japanese).contains("セーブを書き出す"))
    }

    /// A removal that did not all go is said so, until the map is removed
    /// or downloaded again.
    func testARemovalThatDidNotAllGoIsSaidSo() {
        let part = MapPackPart(city: .fukuoka, folder: "fukuoka-saga")
        XCTAssertFalse(MapPackDownloads.removalFailed(.fukuoka))
        let heard = expectation(forNotification: MapPackDownloads.statusChanged, object: nil)
        MapPackDownloads.noteRemoval(.fukuoka, failed: true)
        wait(for: [heard], timeout: 1)
        XCTAssertTrue(MapPackDownloads.removalFailed(.fukuoka))
        MapPackDownloads.noteRemoval(part, failed: true)
        XCTAssertTrue(MapPackDownloads.removalFailed(part))
        XCTAssertEqual(
            MapPackChoices.removalFailedNote(.kansai, in: .english),
            "Some of the map of Japan · Kansai could not be removed. Try again later."
        )
        XCTAssertEqual(MapPackChoices.removalFailedNote(.kansai, in: .traditionalChinese), "日本・京阪神的地圖有一部分沒刪掉，請稍後再試。")
        MapPackDownloads.noteRemoval(.fukuoka, failed: false)
        MapPackDownloads.noteRemoval(part, failed: false)
        XCTAssertFalse(MapPackDownloads.removalFailed(.fukuoka))
        XCTAssertFalse(MapPackDownloads.removalFailed(part))
    }

    // MARK: - S4: an earlier part's file cut short

    /// An earlier version's file may differ in size; one cut to less than
    /// half is not taken.
    func testAnEarlierPartCutShortIsNotTaken() {
        XCTAssertTrue(MapPackDownloads.mayBeEarlierVersion(bytes: 95, listed: 100))
        XCTAssertTrue(MapPackDownloads.mayBeEarlierVersion(bytes: 50, listed: 100))
        XCTAssertTrue(MapPackDownloads.mayBeEarlierVersion(bytes: 300, listed: 100), "an earlier version may be larger")
        XCTAssertFalse(MapPackDownloads.mayBeEarlierVersion(bytes: 30, listed: 100))
        XCTAssertFalse(MapPackDownloads.mayBeEarlierVersion(bytes: 0, listed: 100))
    }

    // MARK: - Decision 1341: a cancel kept, a removal given up on

    /// A removal given up on stays under way until the system's call ends,
    /// so no download of the same pack starts meanwhile; then it is gone.
    func testARemovalGivenUpOnStaysPendingUntilItEnds() async throws {
        let pending = MapPackPendingRemovals()
        let gate = Gate()
        do {
            try await MapPackPhaseDeadline.remove("mappack-kansai", pending: pending, sleep: { _ in }) { await gate.wait() }
            XCTFail("it should time out")
        } catch let timeout as MapPackPhaseTimeout {
            XCTAssertEqual(timeout, MapPackPhaseTimeout(phase: .remove, seconds: 30))
        }
        XCTAssertTrue(pending.isPending("mappack-kansai"))
        XCTAssertEqual(pending.pending(among: ["mappack-kansai-hyogo", "mappack-kansai"]), "mappack-kansai")
        XCTAssertNil(pending.pending(among: ["mappack-fukuoka"]))
        gate.release()
        for _ in 0..<200 where pending.isPending("mappack-kansai") {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertFalse(pending.isPending("mappack-kansai"), "its late end is heard")
    }

    /// A removal that answers in time is no longer under way once it has,
    /// whether it went or failed.
    func testARemovalThatAnswersIsNotPending() async throws {
        let pending = MapPackPendingRemovals()
        try await MapPackPhaseDeadline.remove("mappack-hongkong", pending: pending, sleep: { _ in
            try? await Task.sleep(nanoseconds: 3_600_000_000_000)
        }) {}
        XCTAssertFalse(pending.isPending("mappack-hongkong"))
        struct Refused: Error {}
        do {
            try await MapPackPhaseDeadline.remove("mappack-hongkong", pending: pending, sleep: { _ in
                try? await Task.sleep(nanoseconds: 3_600_000_000_000)
            }) { throw Refused() }
            XCTFail("it should throw")
        } catch is Refused {}
        XCTAssertFalse(pending.isPending("mappack-hongkong"))
    }

    /// The late end of an earlier removal does not clear a later one of
    /// the same pack, nor the other way round.
    func testALateEndOfAnEarlierRemovalKeepsALaterOne() {
        let pending = MapPackPendingRemovals()
        let first = pending.begin("mappack-fukuoka")
        let second = pending.begin("mappack-fukuoka")
        XCTAssertNotEqual(first, second)
        pending.end("mappack-fukuoka", token: first)
        XCTAssertTrue(pending.isPending("mappack-fukuoka"), "the later removal is still under way")
        pending.end("mappack-fukuoka", token: first)
        XCTAssertTrue(pending.isPending("mappack-fukuoka"))
        pending.end("mappack-fukuoka", token: second)
        XCTAssertFalse(pending.isPending("mappack-fukuoka"))
    }

    /// A fetch the player cancelled is not tried again, however its try
    /// ended (0.6.0 (169) review: one that failed after the cancel paused
    /// and tried again), unless the pack was asked for again after it.
    func testACancelledFetchIsNotTriedAgain() {
        XCTAssertTrue(MapPackRetry.stops(finished: false, removed: false, cancelled: true, askedAgain: false))
        XCTAssertFalse(MapPackRetry.stops(finished: false, removed: false, cancelled: true, askedAgain: true), "asked for again after the cancel")
        XCTAssertFalse(MapPackRetry.stops(finished: false, removed: false, cancelled: false, askedAgain: false), "a failure is tried again")
        XCTAssertTrue(MapPackRetry.stops(finished: true, removed: false, cancelled: false, askedAgain: false))
        XCTAssertFalse(MapPackRetry.stops(finished: true, removed: false, cancelled: false, askedAgain: true))
        XCTAssertTrue(MapPackRetry.stops(finished: false, removed: true, cancelled: false, askedAgain: true))
    }
}
