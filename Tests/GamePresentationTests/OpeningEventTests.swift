import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2173: the opening festival, by the device's date: its days, its
/// three missions, the badges kept beside the saves, and what they give.
final class OpeningEventTests: XCTestCase {
    private var directory: URL!
    private let calendar = WinterEvent.calendar(in: TimeZone(identifier: "Asia/Taipei")!)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("OpeningEventTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func records() -> OpeningEventRecords {
        OpeningEventRecords(file: directory.appendingPathComponent(OpeningEventRecords.fileName))
    }

    /// A line of the helper's between two towns, its trains out in service.
    private func runningWorld() throws -> GameWorld {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 60)
        return world
    }

    // MARK: The days

    /// From the first minute of 7 January to the last of 31 January, at the
    /// player's own midnight.
    func testTheFestivalRunsFrom7To31January() {
        XCTAssertFalse(OpeningEvent.isOn(at: date(2027, 1, 6, 23, 59), calendar: calendar))
        XCTAssertTrue(OpeningEvent.isOn(at: date(2027, 1, 7, 0, 0), calendar: calendar))
        XCTAssertTrue(OpeningEvent.isOn(at: date(2027, 1, 31, 23, 59), calendar: calendar))
        XCTAssertFalse(OpeningEvent.isOn(at: date(2027, 2, 1, 0, 0), calendar: calendar))
        XCTAssertFalse(OpeningEvent.isOn(at: date(2027, 7, 15), calendar: calendar))
        // 00:30 on 7 January in Taipei is still the 6th in UTC.
        XCTAssertFalse(OpeningEvent.isOn(at: date(2027, 1, 7, 0, 30), calendar: WinterEvent.calendar(in: TimeZone(identifier: "UTC")!)))
    }

    /// The winter event and the festival follow each other, never together.
    func testItBeginsTheDayAfterTheWinterEvent() {
        for day in 1...31 {
            let on = (WinterEvent.isOn(at: date(2027, 1, day), calendar: calendar), OpeningEvent.isOn(at: date(2027, 1, day), calendar: calendar))
            XCTAssertNotEqual(on.0, on.1, "1/\(day)")
        }
        XCTAssertEqual(WinterStationMaster.outfit(at: date(2027, 1, 7), switchedOn: true, calendar: calendar), "", "the ordinary uniform")
    }

    func testTheDecorationsFollowTheFestivalAndTheSwitch() {
        XCTAssertTrue(OpeningEvent.showsDecorations(at: date(2027, 1, 15), switchedOn: true, calendar: calendar))
        XCTAssertFalse(OpeningEvent.showsDecorations(at: date(2027, 1, 15), switchedOn: false, calendar: calendar))
        XCTAssertFalse(OpeningEvent.showsDecorations(at: date(2027, 2, 1), switchedOn: true, calendar: calendar))
    }

    // MARK: The missions

    func testThreeMissionsInEveryLanguage() {
        XCTAssertEqual(OpeningMission.all.map(\.id), ["firstRun", "drive", "stamps"])
        XCTAssertEqual(OpeningMission.all.filter(\.unlocksLivery).map(\.id), ["stamps"])
        XCTAssertEqual(OpeningMission.all.filter(\.marksPostcards).map(\.id), ["drive"])
        XCTAssertEqual(OpeningMission.all.map { $0.badge(in: .traditionalChinese) }, ["1.0 創始站長", "開業運轉士", "開業印章客"])
        for mission in OpeningMission.all {
            for texts in [mission.title(in:), mission.how(in:), mission.badge(in:)] {
                XCTAssertEqual(Set(DisplayLanguage.allCases.map(texts)).count, DisplayLanguage.allCases.count, "\(mission.id): each language its own")
            }
        }
    }

    /// The first: an empty company meets nothing, a line with a train out
    /// on time does, and one whose trains are all late does not.
    func testTheFirstRunIsATrainInServiceOnTime() throws {
        let first = try XCTUnwrap(OpeningMission.named("firstRun"))
        XCTAssertEqual(OpeningMission.all.filter { $0.isMet(by: OpeningFacts(world: .newGame(), stamps: 0)) }, [])
        let world = try runningWorld()
        let assigned = Set(world.lines.flatMap(\.assignedTrains))
        let onTime = world.trains.contains {
            assigned.contains($0.id) && $0.position != nil && (world.lateness(of: $0.id).map { $0 <= CompanyFigures.onTimeSeconds } ?? false)
        }
        XCTAssertTrue(onTime, "the helper's line runs to time")
        XCTAssertTrue(first.isMet(by: OpeningFacts(world: world, stamps: 0)))
        // Taken off its line, the same train is no line's.
        var idle = world
        for train in assigned { try idle.unassignTrain(train) }
        XCTAssertFalse(first.isMet(by: OpeningFacts(world: idle, stamps: 0)))
    }

    func testTheOtherTwoReadWhatThePlayerDidAndTheStamps() throws {
        let drive = try XCTUnwrap(OpeningMission.named("drive")), stamps = try XCTUnwrap(OpeningMission.named("stamps"))
        var facts = OpeningFacts()
        XCTAssertFalse(drive.isMet(by: facts))
        for deed in [OpeningDeed.drove, .rode] {
            facts.deed = deed
            XCTAssertTrue(drive.isMet(by: facts))
            XCTAssertFalse(stamps.isMet(by: facts))
        }
        facts.deed = .photographedLandmark
        XCTAssertFalse(drive.isMet(by: facts))
        XCTAssertTrue(stamps.isMet(by: facts))
        facts = OpeningFacts(stamps: 4)
        XCTAssertFalse(stamps.isMet(by: facts))
        XCTAssertEqual(stamps.progress(of: facts)?.now, 4)
        facts = OpeningFacts(stamps: 12)
        XCTAssertTrue(stamps.isMet(by: facts))
        XCTAssertEqual(stamps.progress(of: facts)?.now, 5)
        XCTAssertEqual(stamps.progress(of: facts)?.need, 5)
    }

    // MARK: The badges

    /// Every badge met comes at once, only during the festival, once, and
    /// stays on the device.
    func testBadgesAreEarnedAtOnceDuringTheFestivalAndOnce() {
        var facts = OpeningFacts(stamps: 5)
        facts.hasLineOnTime = true
        facts.deed = .drove
        var kept = records()
        XCTAssertEqual(kept.earn(meeting: facts, at: date(2027, 1, 6, 23, 59), calendar: calendar), [])
        XCTAssertEqual(kept.earn(meeting: facts, at: date(2027, 2, 1, 0, 0), calendar: calendar), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.file.path))
        XCTAssertEqual(kept.earn(meeting: facts, at: date(2027, 1, 7, 0, 0), calendar: calendar), OpeningMission.all, "all on the first day")
        XCTAssertTrue(kept.hasAllBadges && kept.hasLivery && kept.hasPostcardMark)
        XCTAssertEqual(kept.earn(meeting: facts, at: date(2027, 1, 8), calendar: calendar), [], "once")
        XCTAssertEqual(kept.earn(meeting: facts, at: date(2028, 1, 8), calendar: calendar), [], "not again the next year")
        XCTAssertEqual(records().badges, OpeningMission.all, "read back")
        XCTAssertEqual(records().earned["firstRun"], date(2027, 1, 7, 0, 0))
    }

    func testADamagedFileIsMovedAsideNotLost() throws {
        let file = directory.appendingPathComponent(OpeningEventRecords.fileName)
        let damagedFile = file.appendingPathExtension("damaged")
        for broken in ["not json", #"{"version":1}"#, #"{"version":0,"earned":{}}"#] {
            let raw = Data(broken.utf8)
            try? FileManager.default.removeItem(at: damagedFile)
            try raw.write(to: file)
            var kept = records()
            XCTAssertEqual(kept.earned, [:], broken)
            XCTAssertEqual(kept.earn(meeting: OpeningFacts(stamps: 5), at: date(2027, 1, 9), calendar: calendar).map(\.id), ["stamps"], broken)
            XCTAssertTrue(FileManager.default.fileExists(atPath: damagedFile.path), broken)
            XCTAssertEqual(try Data(contentsOf: damagedFile), raw, broken)
            XCTAssertEqual(records().badges.map(\.id), ["stamps"], broken)
        }
    }

    /// Decision 2591: a file written by a newer version whose payload fields
    /// changed must stay untouched byte-for-byte, never moved to `.damaged`
    /// and never overwritten with v1.
    func testANewerVersionWithChangedSchemaIsLeftUntouchedAndNotMovedAside() throws {
        let file = directory.appendingPathComponent(OpeningEventRecords.fileName)
        let newer = Data(#"{"version":99,"badges":[{"id":"firstRun","awardedAt":"2028-01-08T00:00:00Z"}]}"#.utf8)
        try newer.write(to: file)
        var kept = records()
        XCTAssertEqual(kept.earned, [:])
        XCTAssertEqual(kept.earn(meeting: OpeningFacts(stamps: 5), at: date(2027, 1, 9), calendar: calendar).map(\.id), ["stamps"])
        XCTAssertEqual(try Data(contentsOf: file), newer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.appendingPathExtension("damaged").path))
        XCTAssertEqual(records().earned, [:], "never overwritten with v1")
    }

    func testConcurrentWritesSerializeWithoutLosingBadges() {
        let file = directory.appendingPathComponent(OpeningEventRecords.fileName)
        let day = date(2027, 1, 9)
        let tz = calendar
        let payloads: [OpeningFacts] = [
            { var f = OpeningFacts(); f.hasLineOnTime = true; return f }(),
            { var f = OpeningFacts(); f.deed = .drove; return f }(),
            OpeningFacts(stamps: 5),
        ]
        DispatchQueue.concurrentPerform(iterations: 18) { i in
            var kept = OpeningEventRecords(file: file)
            _ = kept.earn(meeting: payloads[i % payloads.count], at: day, calendar: tz)
        }
        XCTAssertEqual(OpeningEventRecords(file: file).badges, OpeningMission.all)
    }

    /// The launcher: a demo earns nothing, nor a day outside the festival; a
    /// game is told at once in the news and on the status line, and the
    /// fireworks go up once.
    @MainActor
    func testTheGameIsToldAndTheFireworksGoUpOnce() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        let session = GameSession(world: try runningWorld(), language: .traditionalChinese)
        session.news.isDemo = true
        launcher.checkOpeningEvent(of: session, deed: .drove, at: date(2027, 1, 10), calendar: calendar)
        XCTAssertEqual(launcher.openingEvent.earned, [:], "a demo earns nothing")
        session.news.isDemo = false
        launcher.checkOpeningEvent(of: session, deed: .drove, at: date(2027, 2, 10), calendar: calendar)
        XCTAssertEqual(launcher.openingEvent.earned, [:], "nothing outside the festival")
        XCTAssertFalse(session.takeOpeningShow())

        launcher.checkOpeningEvent(of: session, at: date(2027, 1, 10), calendar: calendar)
        XCTAssertEqual(launcher.openingEvent.badges.map(\.id), ["firstRun"])
        XCTAssertEqual(session.message?.text, "獲得徽章：1.0 創始站長")
        XCTAssertTrue(session.news.items.contains { $0.text(in: .traditionalChinese).hasPrefix("開業紀念祭：完成「首航剪綵」") })
        XCTAssertTrue(session.takeOpeningShow(at: date(2027, 1, 10), calendar: calendar))
        XCTAssertFalse(session.takeOpeningShow(at: date(2027, 1, 10), calendar: calendar), "one show")
        session.celebrateOpening()
        XCTAssertFalse(session.takeOpeningShow(at: date(2027, 2, 1), calendar: calendar), "stale show expires after 1/31")
        XCTAssertFalse(session.takeOpeningShow(at: date(2027, 1, 10), calendar: calendar), "expired request is cleared")
        XCTAssertFalse(session.hasOpeningPostcardMark || session.openingLiveryAvailable)

        launcher.checkOpeningEvent(of: session, deed: .rode, at: date(2027, 1, 10), calendar: calendar)
        XCTAssertTrue(session.hasOpeningPostcardMark)
        XCTAssertFalse(session.openingLiveryAvailable)
        launcher.checkOpeningEvent(of: session, deed: .photographedLandmark, at: date(2027, 1, 10), calendar: calendar)
        XCTAssertTrue(session.openingLiveryAvailable)
        XCTAssertTrue(launcher.openingEvent.hasAllBadges)
    }

    /// Taking the handle, and each game hour, ask the launcher to look.
    @MainActor
    func testTheGameAsksEachHourAndOnTakingTheHandle() throws {
        let session = GameSession(world: try runningWorld(), language: .english)
        var asked: [OpeningDeed?] = []
        session.openingEventCheck = { asked.append($0) }
        session.advance(ticks: 60)
        XCTAssertFalse(asked.isEmpty)
        XCTAssertTrue(asked.allSatisfy { $0 == nil })
        asked = []
        let train = try XCTUnwrap(session.world.trains.first { session.world.canManualDrive($0.id) }?.id)
        session.followTrain(train)
        session.startManualDrive()
        XCTAssertNotNil(session.manualDriveReading, "the train is driven by hand")
        XCTAssertEqual(asked, [.drove])
    }

    // MARK: The livery

    /// Locked until the stamps' badge; then kept by the game's row, and
    /// never on a line together with the Christmas livery.
    @MainActor
    func testTheLiveryIsLockedThenKeptAndOneOfTheTwo() throws {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        let session = GameSession(world: try runningWorld(), language: .traditionalChinese)
        let line = try XCTUnwrap(session.world.lines.first).id
        launcher.attachOpeningEvent(to: session, row: "row-1")
        session.setOpeningLivery(true, for: line)
        session.setOpeningLiveryOnAllPassengerLines(true)
        XCTAssertEqual(session.openingLiveryChosen, [], "locked")

        launcher.attachChristmasLivery(to: session, row: "row-1", at: date(2026, 12, 23), calendar: calendar)
        session.setChristmasLivery(true, for: line)
        launcher.checkOpeningEvent(of: session, deed: .photographedLandmark, at: date(2027, 1, 10), calendar: calendar)
        var told: [Set<LineID>] = []
        session.openingLiveryChanged = { told.append($0) }
        session.setOpeningLivery(true, for: line)
        XCTAssertTrue(session.wearsOpeningLivery(line) && session.allPassengerLinesWearOpeningLivery)
        XCTAssertEqual(session.christmasLiveryChosen, [], "the last chosen wins")
        XCTAssertEqual(told, [[line]])
        session.setChristmasLivery(true, for: line)
        XCTAssertEqual(session.openingLiveryLines, [])
        session.setOpeningLiveryOnAllPassengerLines(true)
        XCTAssertEqual(session.openingLiveryLines, [line])
        XCTAssertEqual(session.christmasLiveryChosen, [])
        session.setChristmasLiveryOnAllPassengerLines(true)
        XCTAssertEqual(session.openingLiveryChosen, [])
        session.setOpeningLiveryOnAllPassengerLines(true)
        session.setOpeningLiveryOnAllPassengerLines(false)
        XCTAssertEqual(session.openingLiveryChosen, [])
        // After the festival it is still there.
        launcher.attachOpeningEvent(to: session, row: nil)
        XCTAssertTrue(session.openingLiveryAvailable)
    }

    /// A game only autosaved keeps its opening livery when the app reopens.
    @MainActor
    func testAGameKeepsItsLiveryWhenTheAppReopens() async throws {
        let world = try runningWorld(), line = try XCTUnwrap(world.lines.first).id
        let library = SaveLibrary(directory: directory)
        try library.save(world, as: .autosave, at: date(2027, 1, 10))
        var kept = records()
        XCTAssertEqual(kept.earn(meeting: OpeningFacts(stamps: 5), at: date(2027, 1, 10), calendar: calendar).count, 1)
        do {
            let launcher = GameLauncher(library: library, language: .traditionalChinese)
            await launcher.continueGame(at: date(2027, 1, 10))?.value
            let session = try XCTUnwrap(launcher.session)
            session.setOpeningLivery(true, for: line)
            XCTAssertNotNil(launcher.gameRow, "the first choice gives the game its row")
            XCTAssertTrue(launcher.autosaveCurrentGame(at: date(2027, 1, 10)))
        }
        let reopened = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await reopened.continueGame(at: date(2027, 3, 1))?.value
        XCTAssertEqual(try XCTUnwrap(reopened.session).openingLiveryLines, [line], "after the festival too")
    }

    func testThePreferencesKeepTheLinesByRow() {
        var preferences = LauncherPreferences()
        preferences.openingLiveries = ["row-1": [3, 7]]
        let file = directory.appendingPathComponent("prefs.data")
        preferences.write(to: file)
        XCTAssertEqual(LauncherPreferences.read(from: file)?.openingLiveries, ["row-1": [3, 7]])
    }

    /// The postcard's mark stands clear of the title and the map.
    func testThePostcardsMarkHasRoom() throws {
        let world = try runningWorld()
        XCTAssertFalse(NetworkPostcard(world: world, companyName: "", in: .english).hasOpeningMark)
        XCTAssertTrue(NetworkPostcard(world: world, companyName: "", in: .english, hasOpeningMark: true).hasOpeningMark)
        let mark = PostcardLayout.openingMark
        for part in [PostcardLayout.stationMaster, PostcardLayout.title(hasOpeningMark: true), PostcardLayout.subtitle, PostcardLayout.body] {
            XCTAssertFalse(mark.intersects(part), "\(part)")
        }
        XCTAssertLessThanOrEqual(mark.x + mark.width, PostcardLayout.size.width - 2 * PostcardLayout.border)
        XCTAssertEqual(PostcardLayout.title(hasOpeningMark: false), PostcardLayout.title)
    }

    // MARK: The photo

    /// A photo counts with a landmark of the map in it, close enough to
    /// see; not looking away, from too far, or on a blank map.
    func testAPhotoShowsALandmark() throws {
        let place = try XCTUnwrap(OpeningLandmarkPhoto.places.first { $0.height > 30 })
        var world = GameWorld.newGame()
        XCTAssertFalse(OpeningLandmarkPhoto.showsLandmark(in: world, camera: Map3DCamera(distance: 500), origin: (0, 0)) { _, _ in 0 }, "a blank map")
        world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: Int64(place.latitude * 1e7), longitude: Int64(place.longitude * 1e7))))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        let target = Map3DPoint(Float(at.x / metre), 0, Float(at.y / metre))
        func shows(_ target: Map3DPoint, _ distance: Float) -> Bool {
            OpeningLandmarkPhoto.showsLandmark(in: world, camera: Map3DCamera(target: target, distance: distance), origin: (0, 0)) { _, _ in 0 }
        }
        XCTAssertTrue(shows(target, 500))
        XCTAssertFalse(shows(target, 20_000), "a dot")
        XCTAssertFalse(shows(target + Map3DPoint(1_500, 0, 0), 300), "out of the picture")

        // Decision 2230: photographing legacy Taiwan landmarks such as Taipei 101 counts.
        let taipei101 = Map3DTaipeiLandmark.taipei101
        var taipeiWorld = GameWorld.newGame()
        taipeiWorld.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitude: Int64(taipei101.latitude * 1e7), longitude: Int64(taipei101.longitude * 1e7))))
        let taipeiFrame = try XCTUnwrap(RealWorldFrame(world: taipeiWorld))
        let at101 = taipeiFrame.worldPosition(latitude: taipei101.latitude, longitude: taipei101.longitude)
        let target101 = Map3DPoint(Float(at101.x / metre), 0, Float(at101.y / metre))
        XCTAssertTrue(
            OpeningLandmarkPhoto.showsLandmark(in: taipeiWorld, camera: Map3DCamera(target: target101, distance: 800), origin: (0, 0)) { _, _ in 0 },
            "Taipei 101 must count for the opening photo mission"
        )
    }

    // MARK: The station master and the drawings

    func testTheStationMasterTellsItOnceAFestival() throws {
        XCTAssertNil(OpeningStationMaster.announcement(at: date(2027, 1, 6), told: nil, calendar: calendar))
        let told = try XCTUnwrap(OpeningStationMaster.announcement(at: date(2027, 1, 7), told: "", calendar: calendar))
        XCTAssertEqual(told.beat.speaker, .stationMaster)
        XCTAssertEqual(told.beat.moment, .openingFestival(year: 2027))
        XCTAssertEqual(told.key, "2027")
        XCTAssertNil(OpeningStationMaster.announcement(at: date(2027, 1, 20), told: told.key, calendar: calendar))
        XCTAssertNil(OpeningStationMaster.announcement(at: date(2027, 2, 1), told: nil, calendar: calendar))
    }

    /// Each badge and the rosette are drawings in the app's asset catalog,
    /// SVGs of the shapes Xcode reads (art-style §3).
    func testEachDrawingIsInTheAssetCatalog() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let catalog = root.appendingPathComponent("RailwayGameApp/Resources/Assets.xcassets")
        let allowed: Set<String> = ["svg", "/svg", "path", "circle", "ellipse", "rect"]
        for name in OpeningMission.all.map(\.badgeImageName) + [OpeningStationMaster.rosetteImageName] {
            let set = catalog.appendingPathComponent("\(name).imageset")
            let contents = try JSONSerialization.jsonObject(with: Data(contentsOf: set.appendingPathComponent("Contents.json"))) as? [String: Any]
            let file = try XCTUnwrap((contents?["images"] as? [[String: Any]])?.first?["filename"] as? String, name)
            let svg = try String(contentsOf: set.appendingPathComponent(file), encoding: .utf8)
            XCTAssertTrue(svg.hasPrefix(#"<svg xmlns="http://www.w3.org/2000/svg" width="120" height="120" viewBox="0 0 120 120">"#), name)
            let elements = Set(svg.split(separator: "<").compactMap { $0.split(whereSeparator: { " >".contains($0) }).first.map(String.init) })
            XCTAssertTrue(elements.isSubset(of: allowed), "\(name): \(elements.subtracting(allowed))")
            for banned in ["transform", "opacity", "gradient"] { XCTAssertFalse(svg.contains(banned), "\(name) uses \(banned)") }
        }
    }
}
