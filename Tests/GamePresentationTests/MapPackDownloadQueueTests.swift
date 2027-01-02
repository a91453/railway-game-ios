import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1288 (MAPPACK-DOWNLOADER-513-GUARD): one map pack asked of the
/// system at a time, a download standing still at its start given up on,
/// error codes first, and the system's broken cache (0.6.0 (167),
/// DEBUG-167 §4.1) told to the player.
final class MapPackDownloadQueueTests: XCTestCase {
    override func tearDown() {
        for city in OverseasMap.allCases {
            MapPackDownloads.forget(city)
            for part in city.parts { MapPackDownloads.forget(part) }
        }
        super.tearDown()
    }

    // MARK: - MapPackDownloadQueue

    /// Six Kansai packs asked at once: the first runs, the others wait in
    /// the order they asked, and each one done wakes the next.
    func testOnePackRunsAtATimeAndTheRestFollowInOrder() {
        var queue = MapPackDownloadQueue<String>()
        let packs = ["kansai", "kansai-kyoto", "kansai-hyogo", "kansai-nara", "kansai-shiga", "kansai-wakayama"]
        XCTAssertTrue(queue.ask(packs[0]))
        for pack in packs.dropFirst() { XCTAssertFalse(queue.ask(pack), pack) }
        XCTAssertEqual(queue.running, "kansai")
        XCTAssertEqual(queue.waiting, Array(packs.dropFirst()))
        XCTAssertEqual(queue.position(of: "kansai-hyogo"), 1)
        XCTAssertNil(queue.position(of: "kansai"), "running, not waiting")
        // Asking again changes nothing: one place in the line each.
        XCTAssertFalse(queue.ask("kansai-kyoto"))
        XCTAssertFalse(queue.ask("kansai"))
        XCTAssertEqual(queue.waiting.count, 5)
        var order = ["kansai"]
        var current = "kansai"
        while let next = queue.finish(current) {
            order.append(next)
            current = next
        }
        XCTAssertEqual(order, packs)
        XCTAssertNil(queue.running)
        XCTAssertTrue(queue.ask("hongkong"), "free again")
    }

    /// A pack taken out of the line (cancelled, or its map removed) is
    /// skipped; finishing one that is not running changes nothing.
    func testAPackTakenOutOfTheLineIsSkipped() {
        var queue = MapPackDownloadQueue<String>()
        XCTAssertTrue(queue.ask("a"))
        XCTAssertFalse(queue.ask("b"))
        XCTAssertFalse(queue.ask("c"))
        XCTAssertTrue(queue.isWaiting("b"))
        XCTAssertTrue(queue.cancel("b"))
        XCTAssertFalse(queue.cancel("b"), "once")
        XCTAssertFalse(queue.cancel("a"), "the running one is not in the line")
        XCTAssertFalse(queue.isWaiting("b"))
        XCTAssertNil(queue.finish("c"), "not running")
        XCTAssertEqual(queue.running, "a")
        XCTAssertEqual(queue.finish("a"), "c")
        XCTAssertNil(queue.finish("c"))
        XCTAssertNil(queue.running)
    }

    // MARK: - MapPackStallWatch

    /// 0.6.0 (167): 363,072 of 24,263,140 bytes (1%) and then nothing.
    /// Stood still a minute at its start, the download is stalled.
    func testADownloadStandingStillAtItsStartStalls() {
        var watch = MapPackStallWatch(startedAt: 1000)
        XCTAssertNil(watch.stall(now: 1059))
        XCTAssertEqual(watch.stall(now: 1060), MapPackStall(seconds: 60, percent: 0), "nothing heard at all")
        watch.noteProgress(363_072.0 / 24_263_140.0, at: 1001)
        XCTAssertNil(watch.stall(now: 1060), "it moved at 1001")
        let stall = watch.stall(now: 1061)
        XCTAssertEqual(stall, MapPackStall(seconds: 60, percent: 1))
        XCTAssertEqual(stall?.description, "stalled: no progress for 60 s at 1%")
        // The same fraction again, or less, is not a move.
        watch.noteProgress(0.01, at: 1050)
        watch.noteProgress(.nan, at: 1050)
        XCTAssertNotNil(watch.stall(now: 1061))
    }

    func testCompletedUnitsKeepACoarseFractionAliveUntilTheyStop() {
        var watch = MapPackStallWatch(startedAt: 0)
        watch.noteProgress(0, completedUnitCount: 1, at: 50)
        XCTAssertNil(watch.stall(now: 100))
        watch.noteProgress(0.01, completedUnitCount: 100, at: 100)
        watch.noteProgress(0.01, completedUnitCount: 101, at: 150)
        XCTAssertNil(watch.stall(now: 200))
        watch.noteProgress(0.01, completedUnitCount: 101, at: 201)
        watch.noteProgress(0.01, completedUnitCount: 90, at: 202)
        watch.noteProgress(0.01, completedUnitCount: 101, at: 203)
        XCTAssertEqual(watch.stall(now: 210), MapPackStall(seconds: 60, percent: 1))
    }

    func testRepeatedZeroProgressCannotHideAStall() {
        var watch = MapPackStallWatch(startedAt: 0)
        watch.noteProgress(0, completedUnitCount: 0, at: 30)
        watch.noteProgress(0, completedUnitCount: 0, at: 59)
        XCTAssertEqual(watch.stall(now: 60), MapPackStall(seconds: 60, percent: 0))
    }

    /// A download that moves, or that the system says something new of,
    /// or that has come past its start, does not stall.
    func testADownloadThatMovesOrIsPastItsStartDoesNotStall() {
        var moving = MapPackStallWatch(startedAt: 0)
        for second in stride(from: 10.0, through: 600, by: 10) {
            moving.noteProgress(second / 100_000, at: second)
            XCTAssertNil(moving.stall(now: second + 5), "\(second)")
        }
        var paused = MapPackStallWatch(startedAt: 0)
        paused.note(.ended, at: 50)
        XCTAssertNil(paused.stall(now: 100))
        XCTAssertNotNil(paused.stall(now: 110))
        paused.note(.began, at: 20)
        XCTAssertNotNil(paused.stall(now: 110), "an older word does not move it back")
        // Decision 2613: a pause is no move.
        paused.note(.paused, at: 100)
        XCTAssertNotNil(paused.stall(now: 110))
        var past = MapPackStallWatch(startedAt: 0)
        past.noteProgress(0.03, at: 1)
        XCTAssertNil(past.stall(now: 150), "past its start: the system may be unpacking it")
        // Decision 1331: but not for ever.
        XCTAssertNotNil(past.stall(now: 1 + MapPackStallWatch.lateSeconds))
        XCTAssertEqual(MapPackStallWatch.seconds, 60)
        XCTAssertEqual(MapPackStallWatch.lowWater, 0.02)
        XCTAssertEqual(MapPackStallWatch.lateSeconds, 150, "decision 2613")
    }

    // MARK: - Decision 2613: a fetch and its removal, one after the other

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.withLock { lines.append(line) } }
        var all: [String] { lock.withLock { lines } }
    }

    /// A removal asked for while the pack is fetched deletes nothing until
    /// the fetch has ended; a fetch asked for meanwhile waits for it in turn.
    func testARemovalWaitsForTheFetchUnderWay() async {
        let exclusion = MapPackExclusion<String>()
        let log = Log()
        let (gate, open) = AsyncStream<Void>.makeStream()
        let fetch = Task {
            await exclusion.run("kansai") {
                log.add("fetch begins")
                for await _ in gate {}
                log.add("fetch ends")
            }
        }
        while !exclusion.isHeld("kansai") { await Task.yield() }
        let removal = Task { await exclusion.run("kansai") { log.add("removed") } }
        while exclusion.waiters(for: "kansai") < 1 { await Task.yield() }
        let again = Task { await exclusion.run("kansai") { log.add("fetched again") } }
        while exclusion.waiters(for: "kansai") < 2 { await Task.yield() }
        // Another pack is not held up.
        await exclusion.run("fukuoka") { log.add("other") }
        XCTAssertFalse(log.all.contains("removed"))
        open.finish()
        await fetch.value
        await removal.value
        await again.value
        XCTAssertEqual(log.all.filter { $0 != "other" }, ["fetch begins", "fetch ends", "removed", "fetched again"])
        XCTAssertFalse(exclusion.isHeld("kansai"))
        XCTAssertEqual(exclusion.waiters(for: "kansai"), 0)
    }

    /// Copies that could not be deleted are not a removal that went well,
    /// nor is a pack the system kept one that is gone.
    func testARemovalThatLeftSomethingIsSaidToHaveFailed() {
        XCTAssertEqual(MapPackRemoval(systemRemoved: true, copyErrors: []), .done)
        XCTAssertEqual(MapPackRemoval(systemRemoved: true, copyErrors: ["kansai: NSCocoaErrorDomain (513)"]), .copiesLeft)
        XCTAssertEqual(MapPackRemoval(systemRemoved: false, copyErrors: []), .kept)
        XCTAssertFalse(MapPackRemoval.done.failed)
        XCTAssertTrue(MapPackRemoval.copiesLeft.failed)
        XCTAssertTrue(MapPackRemoval.kept.failed)
    }

    /// The order of the iOS app's removal, which no Linux test can run.
    func testTheAppTakesThePlayersWordBeforeItRemoves() throws {
        let downloader = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("RailwayGameApp/App/MapPackDownloader.swift"), encoding: .utf8
        )
        for (name, kind) in [("remove(_ city: OverseasMap)", "city"), ("remove(_ part: MapPackPart)", "part")] {
            var rest = downloader[try XCTUnwrap(downloader.range(of: "static func \(name) async -> Bool {")).upperBound...]
            for step in [
                "MapPackChoices.set(\(kind), removed: true)", "cancelRunning(target)", "await exclusion.run(target)",
                "guard isRemoved(target) else { return nil }", "try await removePack(\(kind).assetPackID", "removeCopies(target)",
                "guard outcome != .kept else {", "MapPackChoices.set(\(kind), removed: false)", "noteRemoval(\(kind), failed: true)",
            ] {
                rest = rest[try XCTUnwrap(rest.range(of: step), "\(kind): \(step)").upperBound...]
            }
        }
        XCTAssertTrue(downloader.contains("let outcome = await exclusion.run(target) { () async -> Outcome in"), "a fetch holds it too")
    }

    // MARK: - Decision 2613: what the app does by itself after a failure

    /// A full disk and a cache the system may not write end the try at once
    /// and remove nothing; a stale manifest may have its one clean retry.
    func testWhatEndsAFetchAndWhatMayRemoveAPack() {
        let stale = "ensure(kansai v3, latest=true): ASDErrorDomain (-88404) license"
        for terminal in [
            "ensure(kansai v3, latest=false): NSCocoaErrorDomain (640) no space",
            "Error Domain=NSPOSIXErrorDomain Code=28 \"No space left on device\"",
            MapPackTrouble.insufficientStorageText(shortfallBytes: 5),
            "NSCocoaErrorDomain (513): you don't have permission to save Manifest.json",
        ] {
            XCTAssertTrue(MapPackRecovery.isTerminal(terminal), terminal)
            XCTAssertTrue(MapPackRecovery.stopsAsking(after: terminal), terminal)
            XCTAssertFalse(MapPackRecovery.mayRemovePack(after: [terminal]), terminal)
            XCTAssertFalse(MapPackRecovery.mayRemovePack(after: [stale, terminal]), terminal)
        }
        XCTAssertFalse(MapPackRecovery.isTerminal(stale))
        XCTAssertTrue(MapPackRecovery.mayRemovePack(after: [stale, stale]))
        XCTAssertTrue(MapPackRecovery.stopsAsking(after: stale), "no longer every five minutes")
        let offline = "NSURLErrorDomain (-1009) offline"
        XCTAssertFalse(MapPackRecovery.isTerminal(offline))
        XCTAssertFalse(MapPackRecovery.stopsAsking(after: offline), "asked again once there is a network")
    }

    /// A download that stopped at 31% is asked for again twice; one that
    /// stood still at its start is not (decision 1288).
    func testADownloadThatStoppedPastItsStartIsAskedForAgainAFewTimes() {
        let late = MapPackStall(seconds: 150, percent: 31)
        XCTAssertTrue(MapPackRecovery.asksAgain(after: late, retries: 0))
        XCTAssertTrue(MapPackRecovery.asksAgain(after: late, retries: 1))
        XCTAssertFalse(MapPackRecovery.asksAgain(after: late, retries: 2))
        for percent in 0...2 {
            XCTAssertFalse(MapPackRecovery.asksAgain(after: MapPackStall(seconds: 60, percent: percent), retries: 0))
        }
    }

    // MARK: - MapPackErrorText

    /// Every written form of a code, each once, in order.
    func testTheCodesAnErrorNames() {
        XCTAssertEqual(MapPackErrorText.code(domain: "NSCocoaErrorDomain", code: 513), "NSCocoaErrorDomain (513)")
        XCTAssertEqual(
            MapPackErrorText.codes(in: #"ensure(kansai-kyoto v1, latest=false): BAErrorDomain(2) failed; underlying=NSCocoaErrorDomain (513) no permission; Error Domain=ASDErrorDomain Code=-88404 "x"; again NSCocoaErrorDomain(513)"#),
            ["BAErrorDomain (2)", "NSCocoaErrorDomain (513)", "ASDErrorDomain (-88404)"]
        )
        XCTAssertEqual(MapPackErrorText.codes(in: "assetPack(mappack-fukuoka): v(3) and size(12)"), [], "not error names")
        XCTAssertEqual(MapPackErrorText.codes(in: "no network"), [])
    }

    /// The code first, so a line cut at 200 characters (a 16-pack manifest
    /// before it on 167) still says it.
    func testTheCodesComeFirstSoACutLineKeepsThem() {
        let manifest = (1...16).map { "pack\($0):v\($0)" }.joined(separator: ",")
        let text = "ensure(kansai-kyoto v1, latest=true): manifest=[\(manifest)] BAErrorDomain (2) the download failed"
        XCTAssertFalse(String(text.prefix(200)).contains("BAErrorDomain"), "the case 167 lost")
        let first = MapPackErrorText.codesFirst(text)
        XCTAssertTrue(first.hasPrefix("BAErrorDomain (2): ensure("))
        XCTAssertTrue(String(first.prefix(40)).contains("BAErrorDomain (2)"))
        XCTAssertEqual(MapPackErrorText.codesFirst(first), first, "not twice")
        XCTAssertEqual(MapPackErrorText.codesFirst("no network"), "no network")
        let many = (1...6).map { "E\($0)Domain (\($0))" }.joined(separator: " ")
        XCTAssertTrue(MapPackErrorText.codesFirst(many).hasPrefix("E1Domain (1), E2Domain (2), E3Domain (3), E4Domain (4): "), "four at most")
    }

    // MARK: - MapPackTrouble

    /// The signs of the system's broken cache seen on 166 and 167, and a
    /// stall that is only a stall.
    func testWhatEachFailureTellsOf() {
        let cache: [String] = [
            "NSCocoaErrorDomain (513): checkForUpdates: NSCocoaErrorDomain (513) you don't have permission to save Manifest.json",
            "Error Domain=NSCocoaErrorDomain Code=513 \"Staged\"",
            "ensure(fukuoka v15, latest=false): ASDErrorDomain (-88404) license",
            "fetch error: something -88404",
            "[0x90008000] archive stream read error (header)",
            "url(for:) said Staged Subpaths.plist could not be saved",
        ]
        for text in cache { XCTAssertEqual(MapPackTrouble(failure: text), .systemCache, text) }
        let stall = MapPackStall(seconds: 61, percent: 1).description
        XCTAssertEqual(MapPackTrouble(failure: "ensure(kansai v1, latest=false): \(stall)"), .stalled)
        XCTAssertEqual(MapPackTrouble(failure: "\(stall); checkForUpdates: NSCocoaErrorDomain (513) x"), .systemCache, "the stronger sign")
        XCTAssertNil(MapPackTrouble(failure: "NSURLErrorDomain (-1009) offline"))
        XCTAssertNil(MapPackTrouble(failure: "NSCocoaErrorDomain (514) other"))
    }

    /// Decision 2580: want of room is told apart from every other failure,
    /// with how much to free, and never as a wait for a network.
    func testWantOfRoomIsToldWithHowMuchToFree() throws {
        let words = MapPackTrouble.insufficientStorageText(shortfallBytes: 15_466_142)
        let trouble = try XCTUnwrap(MapPackTrouble(failure: words))
        XCTAssertEqual(trouble, .insufficientStorage(shortfallBytes: 15_466_142))
        XCTAssertEqual(trouble.megabytesToFree, 16, "rounded up")
        XCTAssertEqual(MapPackTrouble.insufficientStorage(shortfallBytes: 1).megabytesToFree, 1)
        XCTAssertEqual(MapPackTrouble.insufficientStorage(shortfallBytes: 2_000_000).megabytesToFree, 2)
        XCTAssertNil(MapPackTrouble.stalled.megabytesToFree)
        // As a copy's clue says it, and as the system says a disk is full.
        let clue = "NSCocoaErrorDomain (513): url(for:) said x; copy said MapPacks/rovaniemi/pack.json: \(words); 3 files"
        XCTAssertEqual(MapPackTrouble(failure: clue), trouble, "freeing room before reinstalling the app")
        XCTAssertFalse(MapPackTrouble.needsReinstall([clue]))
        for full in ["NSCocoaErrorDomain (640): no space", "Error Domain=NSPOSIXErrorDomain Code=28 \"No space left on device\"", "insufficient storage"] {
            XCTAssertEqual(MapPackTrouble(failure: full), .insufficientStorage(shortfallBytes: nil), full)
        }

        XCTAssertEqual(trouble.note(in: .english), "Not enough storage on this device. Free up about 16 MB, then try again.")
        XCTAssertEqual(trouble.note(in: .traditionalChinese), "這台裝置的儲存空間不足。請先清出約 16 MB，再試一次。")
        XCTAssertEqual(trouble.note(in: .japanese), "この端末の空き容量が足りません。約16 MB空けてから、もう一度お試しください。")

        let failed = MapPackStatus.failed(words)
        XCTAssertEqual(failed.text(in: .english, carried: false), "Not enough storage")
        XCTAssertEqual(failed.text(in: .traditionalChinese, carried: false), "儲存空間不足")
        XCTAssertEqual(failed.text(in: .japanese, carried: false), "空き容量不足")
        XCTAssertEqual(failed.text(in: .traditionalChinese, carried: true), "使用內建資料")
        XCTAssertEqual(MapPackChoices.offer(.rovaniemi, status: failed, carried: false, playing: false), .retry)
        for canTap in [false, true] {
            let name = OverseasMap.rovaniemi.pickerName(in: .traditionalChinese)
            let text = OverseasMap.rovaniemi.notDownloadedText(failed, in: .traditionalChinese, canTap: canTap)
            XCTAssertEqual(text, "這台裝置的儲存空間不足，放不下\(name)的地圖。請先清出約 16 MB，再試一次。")
        }

        // Update and Download Again say it too, where the map there is read on.
        XCTAssertTrue([MapPackChoices.Offer.retry, .update, .download].allSatisfy(trouble.isShown(beside:)))
        XCTAssertFalse([MapPackChoices.Offer.none, .remove, .inUse, .get, .cancel].contains(where: trouble.isShown(beside:)))
        XCTAssertTrue(MapPackTrouble.stalled.isShown(beside: .retry))
        XCTAssertFalse(MapPackTrouble.stalled.isShown(beside: .update))
        let settings = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("RailwayGameApp/Views/SettingsView.swift"), encoding: .utf8
        )
        XCTAssertEqual(settings.components(separatedBy: "trouble.isShown(beside: offer)").count - 1, 2, "a city's row and a part's")
    }

    /// Reinstalling is said only when a failure explicitly shows the broken
    /// system cache (`.systemCache`); pure `.stalled` failures (even two or
    /// more) may be the network and must not advise deleting the app
    /// (REVIEW-L51 P2-1).
    func testWhenTheSettingsSayToReinstall() {
        let stall = MapPackStall(seconds: 60, percent: 1).description
        XCTAssertFalse(MapPackTrouble.needsReinstall([]))
        XCTAssertFalse(MapPackTrouble.needsReinstall(["no network", stall]))
        XCTAssertFalse(MapPackTrouble.needsReinstall([stall, "x \(stall)"]), "two pure stalls may be the network")
        XCTAssertTrue(MapPackTrouble.needsReinstall(["ASDErrorDomain (-88404)"]))
        XCTAssertTrue(MapPackTrouble.needsReinstall(["NSCocoaErrorDomain (513) no permission"]))
        XCTAssertTrue(MapPackTrouble.needsReinstall(["[0x90008000] archive stream read error (header)"]))
        XCTAssertTrue(MapPackTrouble.needsReinstall(["url(for:) said Staged Subpaths.plist could not be saved"]))
    }

    /// The store tells it of a city's and a part's downloads: pure stalls do
    /// not trigger reinstall advice, while explicit system cache errors
    /// (such as 513 or Japan's base pack on 167, v15 and -88404) do.
    func testTheDownloadsTellOfTheBrokenCache() throws {
        let kansai = try XCTUnwrap(OverseasMap.kansai.parts.first)
        let other = try XCTUnwrap(OverseasMap.kansai.parts.dropFirst().first)
        let stall = MapPackStall(seconds: 60, percent: 1).description
        XCTAssertFalse(MapPackDownloads.needsReinstall())
        MapPackDownloads.note(kansai, .failed(stall))
        XCTAssertEqual(MapPackDownloads.trouble(kansai), .stalled)
        XCTAssertFalse(MapPackDownloads.needsReinstall(), "one stall")
        MapPackDownloads.note(other, .failed(stall))
        XCTAssertFalse(MapPackDownloads.needsReinstall(), "two pure stalls must not ask to reinstall")
        MapPackDownloads.note(kansai, .failed("NSCocoaErrorDomain (513) no permission"))
        XCTAssertEqual(MapPackDownloads.trouble(kansai), .systemCache)
        XCTAssertTrue(MapPackDownloads.needsReinstall(), "explicit system cache error")
        XCTAssertFalse(MapPackDownloads.needsReinstall([.hongKong]))
        MapPackDownloads.note(kansai, .downloaded)
        MapPackDownloads.note(other, .downloaded)
        XCTAssertFalse(MapPackDownloads.needsReinstall())
        MapPackDownloads.noteWay(.fukuoka, "fetch error: ASDErrorDomain (-88404): ensure(fukuoka v15, latest=false)")
        MapPackDownloads.note(.fukuoka, .earlier)
        XCTAssertEqual(MapPackDownloads.trouble(.fukuoka), .systemCache)
        XCTAssertTrue(MapPackDownloads.needsReinstall())
        MapPackDownloads.noteWay(.fukuoka, nil)
        XCTAssertNil(MapPackDownloads.trouble(.fukuoka))
    }

    // MARK: - What the settings say and offer

    /// A download waiting for its turn says so, is reported so, and can be
    /// taken out of the line when the player asked for it.
    func testAWaitingDownloadSaysSoAndCanBeCancelled() throws {
        let part = try XCTUnwrap(OverseasMap.kansai.parts.first)
        MapPackDownloads.noteQueued(part, true)
        XCTAssertFalse(MapPackDownloads.isQueued(part), "only while downloading")
        MapPackDownloads.note(part, .downloading)
        let heard = expectation(forNotification: MapPackDownloads.statusChanged, object: nil)
        MapPackDownloads.noteQueued(part, true)
        wait(for: [heard], timeout: 1)
        XCTAssertTrue(MapPackDownloads.isQueued(part))
        XCTAssertEqual(MapPackStatus.downloading.text(in: .english, carried: false, queued: true), "Waiting to download")
        XCTAssertEqual(MapPackStatus.downloading.text(in: .traditionalChinese, carried: false, percent: 1, queued: true), "排隊等待下載")
        XCTAssertEqual(MapPackStatus.downloading.text(in: .traditionalChinese, carried: false, percent: 1), "下載中 1%")
        XCTAssertTrue(try XCTUnwrap(MapPackDownloads.report(of: [.kansai])).contains("downloading (queued)"))
        XCTAssertEqual(MapPackChoices.offer(part, status: .downloading, carried: false, playing: false, queued: true), .cancel)
        // Decision 1331: one downloading now can be cancelled too.
        XCTAssertEqual(MapPackChoices.offer(part, status: .downloading, carried: false, playing: false), .cancel)
        XCTAssertEqual(MapPackChoices.offer(part, status: .downloading, carried: true, playing: false, queued: true), .none)
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: .downloading, carried: false, playing: false, queued: true), .cancel)
        XCTAssertEqual(MapPackChoices.offer(.hongKong, status: .downloading, carried: false, playing: false, queued: true), .none, "comes with the app: not cancelled")
        XCTAssertEqual(MapPackChoices.buttonTitle(.cancel, in: .traditionalChinese), "取消下載")
        XCTAssertEqual(MapPackChoices.note(.cancel, part, in: .traditionalChinese), "等目前這張地圖下載完就會開始。")
        XCTAssertEqual(MapPackChoices.note(.cancel, .kansai, in: .english), "Starts once the map downloading now has finished.")
        // Its turn over, or any other status, it no longer waits.
        MapPackDownloads.note(part, .downloaded)
        XCTAssertFalse(MapPackDownloads.isQueued(part))
        MapPackDownloads.note(.kansai, .downloading)
        MapPackDownloads.noteQueued(.kansai, true)
        XCTAssertTrue(MapPackDownloads.isQueued(.kansai))
        MapPackDownloads.noteQueued(.kansai, false)
        XCTAssertFalse(MapPackDownloads.isQueued(.kansai))
    }

    /// A download that stopped says so and offers Try Again; one that
    /// failed for want of a network still says what it did.
    func testAStoppedDownloadOffersTryAgain() {
        let stopped = MapPackStatus.failed(MapPackStall(seconds: 60, percent: 1).description)
        XCTAssertEqual(stopped.text(in: .english, carried: false), "Download stopped")
        XCTAssertEqual(stopped.text(in: .traditionalChinese, carried: false), "下載停住了")
        XCTAssertEqual(stopped.text(in: .traditionalChinese, carried: true), "使用內建資料")
        XCTAssertEqual(MapPackStatus.failed("no network").text(in: .traditionalChinese, carried: false), "尚未下載")
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: stopped, carried: false, playing: false), .retry)
        XCTAssertEqual(MapPackChoices.offer(.kansai, status: .failed("no network"), carried: false, playing: false), .download)
        XCTAssertEqual(MapPackChoices.buttonTitle(.retry, in: .traditionalChinese), "再試一次")
        XCTAssertEqual(MapPackChoices.buttonTitle(.retry, in: .english), "Try Again")
        XCTAssertNil(MapPackChoices.note(.retry, .kansai, in: .english))
        XCTAssertTrue(OverseasMap.kansai.notDownloadedText(stopped, in: .traditionalChinese).hasSuffix("的地圖下載停住了，請到設定按「再試一次」。"))
        XCTAssertTrue(stopped.canBeAsked, "asking for its map tries again")
    }

    /// The player reads every sentence in each of the three languages,
    /// the reinstall one saying what restarting cannot do.
    func testTheWordsInEachLanguage() {
        let zh = MapPackTrouble.reinstallNote(in: .traditionalChinese)
        // Decision 1331: and to keep the saves before reinstalling.
        XCTAssertTrue(zh.hasPrefix("系統的地圖包快取在版本更新後出現異常，重新開機也清不掉。刪除並重新安裝 App 之前"))
        XCTAssertTrue(MapPackTrouble.reinstallNote(in: .english).contains("Before you delete and reinstall the app"))
        let texts: [(DisplayLanguage) -> String] = [
            MapPackTrouble.reinstallNote(in:),
            MapPackTrouble.stalled.note(in:),
            MapPackTrouble.systemCache.note(in:),
            MapPackTrouble.insufficientStorage(shortfallBytes: 1).note(in:),
            MapPackTrouble.insufficientStorage(shortfallBytes: nil).note(in:),
            { OverseasMap.kansai.notDownloadedText(.failed("insufficient storage"), in: $0) },
            { OverseasMap.kansai.notDownloadedText(.failed(MapPackTrouble.insufficientStorageText(shortfallBytes: 1)), in: $0) },
            MapPackChoices.queuedNote(in:),
            { MapPackChoices.buttonTitle(.retry, in: $0) ?? "" },
            { MapPackChoices.buttonTitle(.cancel, in: $0) ?? "" },
            { MapPackStatus.downloading.text(in: $0, carried: false, queued: true) },
            { MapPackStatus.failed(MapPackStall(seconds: 60, percent: 1).description).text(in: $0, carried: false) },
            { OverseasMap.kansai.notDownloadedText(.failed(MapPackStall(seconds: 60, percent: 1).description), in: $0) },
        ]
        for text in texts {
            let english = text(.english), japanese = text(.japanese)
            XCTAssertFalse(japanese.isEmpty)
            XCTAssertNotEqual(japanese, english, "Japanese, not English: \(english)")
            XCTAssertNotEqual(text(.traditionalChinese), english)
        }
    }
}
