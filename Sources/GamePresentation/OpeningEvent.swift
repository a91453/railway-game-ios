import Foundation
import GameCore

// Decision 2173: the opening festival, from 7 January (the day after the
// winter event's last) to 31 January by the device's own date. Three
// missions, none kept for a week of its own, so all three can be done on
// the day the game is downloaded; a badge for each, and with them the
// opening livery and the postcard's mark. As the winter event (decision
// 788), nothing here is game state: the badges are a file beside the
// saves, and GameCore is untouched, so no save, golden value or replay moves.

/// The opening festival's calendar.
public enum OpeningEvent {
    /// The event's days, all in January.
    static let month = 1
    static let days = 7...31

    /// The event's dates, every language alike.
    public static let periodText = "1/7–1/31"

    /// Whether the event is on at `date`, by the device's calendar: from
    /// the first second of 7 January to the last of 31 January.
    public static func isOn(at date: Date, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard let month = parts.month, let day = parts.day else { return false }
        return month == Self.month && days.contains(day)
    }

    /// Whether the event's decorations (the rosette by the station master)
    /// show at `date`: during the event, unless the player switched the
    /// festive decorations off (``WinterEvent/decorationsKey``).
    public static func showsDecorations(at date: Date, switchedOn: Bool, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        switchedOn && isOn(at: date, calendar: calendar)
    }
}

/// Now, by the device's clock, for the events that follow its calendar.
public enum EventClock {
    /// The time now; for a screenshot (`-screenshot-opening-event`, Debug
    /// builds only) noon on 15 January, on from when the app opened.
    public static var now: Date {
        #if DEBUG
        if let opening { return opening.noon.addingTimeInterval(Date().timeIntervalSince(opening.opened)) }
        #endif
        return Date()
    }

    #if DEBUG
    private static let opening: (noon: Date, opened: Date)? = ProcessInfo.processInfo.arguments.contains("-screenshot-opening-event")
        ? WinterEvent.calendar().date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 12)).map { ($0, Date()) } : nil
    #endif
}

/// Something the player just did that a mission waits for.
public enum OpeningDeed: Hashable, Sendable {
    /// Took a train's handle, by hand or in a run's challenge.
    case drove
    /// Followed a train in the 3D map.
    case rode
    /// Took a photo of a landmark in the 3D map.
    case photographedLandmark
}

/// What the three missions read.
public struct OpeningFacts: Hashable, Sendable {
    /// Whether a line has a train out that runs to time.
    public var hasLineOnTime = false
    /// The station stamps in the passport (``StationStampRecords``).
    public var stamps: Int64 = 0
    /// What the player just did, if anything.
    public var deed: OpeningDeed?

    public init(stamps: Int = 0) { self.stamps = Int64(stamps) }

    public init(world: GameWorld, stamps: Int, deed: OpeningDeed? = nil) {
        self.stamps = Int64(stamps)
        self.deed = deed
        hasLineOnTime = Self.hasLineOnTime(in: world)
    }

    /// Whether any line has a train in service no later than a train on
    /// time may be (``CompanyFigures/onTimeSeconds``).
    static func hasLineOnTime(in world: GameWorld) -> Bool {
        let assigned = Set(world.lines.flatMap(\.assignedTrains))
        guard !assigned.isEmpty else { return false }
        return world.trains.contains { train in
            guard train.position != nil, assigned.contains(train.id), let late = world.lateness(of: train.id) else { return false }
            return late <= CompanyFigures.onTimeSeconds
        }
    }
}

/// One of the festival's missions.
public struct OpeningMission: Identifiable, Hashable, Sendable {
    typealias Text = @Sendable (DisplayLanguage) -> String

    public let id: String
    let title: Text, how: Text, badge: Text
    let progress: @Sendable (OpeningFacts) -> (now: Int64, need: Int64)?
    let test: @Sendable (OpeningFacts) -> Bool

    public static func == (lhs: OpeningMission, rhs: OpeningMission) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    public func title(in language: DisplayLanguage) -> String { title(language) }
    public func how(in language: DisplayLanguage) -> String { how(language) }
    /// The badge the mission gives.
    public func badge(in language: DisplayLanguage) -> String { badge(language) }

    public func isMet(by facts: OpeningFacts) -> Bool { test(facts) }

    public func progress(of facts: OpeningFacts) -> (now: Int64, need: Int64)? {
        progress(facts).map { (min($0.now, $0.need), $0.need) }
    }

    /// Whether the mission also gives the opening livery, for good.
    public var unlocksLivery: Bool { id == "stamps" }
    /// Whether it also puts the opening's mark on the player's postcards.
    public var marksPostcards: Bool { id == "drive" }

    /// The badge's drawing in the app's asset catalog.
    public var badgeImageName: String { "OpeningBadge-\(id)" }

    static let stampsNeeded: Int64 = 5

    public static let all: [OpeningMission] = [
        OpeningMission(
            id: "firstRun",
            title: { $0.text("Cut the Ribbon", "首航剪綵") },
            how: { $0.text("Have a train on one of your lines running on time.", "讓一條路線有列車準點行駛。") },
            badge: { $0.text("1.0 Founding Station Master", "1.0 創始站長") },
            progress: { _ in nil },
            test: \.hasLineOnTime
        ),
        OpeningMission(
            id: "drive",
            title: { $0.text("A Driver's First Day", "運轉士初體驗") },
            how: { $0.text("Drive a train by hand, or follow one on the 3D map.", "親手駕駛一班列車，或在 3D 地圖跟著列車走。") },
            badge: { $0.text("Opening Day Driver", "開業運轉士") },
            progress: { _ in nil },
            test: { $0.deed == .drove || $0.deed == .rode }
        ),
        OpeningMission(
            id: "stamps",
            title: { $0.text("Stamps Along the Line", "沿線名勝印章客") },
            how: { $0.text("Collect \(stampsNeeded) station stamps, or take a photo of a landmark on the 3D map.", "收集 \(stampsNeeded) 枚車站印章，或在 3D 地圖拍下一座地標。") },
            badge: { $0.text("Opening Stamp Collector", "開業印章客") },
            progress: { ($0.stamps, stampsNeeded) },
            test: { $0.stamps >= stampsNeeded || $0.deed == .photographedLandmark }
        ),
    ]

    public static func named(_ id: String) -> OpeningMission? {
        all.first { $0.id == id }
    }
}

/// The festival's badges the player earned, kept on the device beside the
/// achievements: not a save, so a new game keeps them, and a file that
/// cannot be read is none earned. Each is earned once, for good.
public struct OpeningEventRecords: Sendable {
    public let file: URL
    /// When each badge was earned, by its mission's ID.
    public private(set) var earned: [String: Date]

    public static let fileName = "opening-event.data"

    private struct VersionHeader: Decodable {
        let version: Int
    }

    private struct Stored: Codable {
        var version: Int
        var earned: [String: Date]
    }

    private static let version = 1
    private static let lock = NSLock()

    public init(file: URL) {
        self.file = file
        earned = Self.lock.withLock {
            let decoder = JSONDecoder()
            guard let data = try? Data(contentsOf: file),
                  let header = try? decoder.decode(VersionHeader.self, from: data),
                  header.version >= 1,
                  header.version <= Self.version,
                  let stored = try? decoder.decode(Stored.self, from: data)
            else { return [:] }
            return stored.earned
        }
        #if DEBUG
        // For a screenshot: every badge earned, none written down.
        if ProcessInfo.processInfo.arguments.contains("-screenshot-opening-badges") {
            for mission in OpeningMission.all { earned[mission.id] = EventClock.now }
        }
        #endif
    }

    public func hasEarned(_ mission: OpeningMission) -> Bool { earned[mission.id] != nil }

    /// The badges earned, in the missions' order.
    public var badges: [OpeningMission] { OpeningMission.all.filter(hasEarned) }

    public var hasAllBadges: Bool { badges.count == OpeningMission.all.count }

    /// Whether the opening livery can be put on: from its mission on, for
    /// good, after the event too.
    public var hasLivery: Bool { badges.contains(where: \.unlocksLivery) }

    /// Whether the player's postcards carry the opening's mark.
    public var hasPostcardMark: Bool { badges.contains(where: \.marksPostcards) }

    /// Earns every badge `facts` meet that is not earned yet, while the
    /// event is on at `date`; writes the file and returns them.
    public mutating func earn(meeting facts: OpeningFacts, at date: Date, calendar: Calendar = WinterEvent.calendar()) -> [OpeningMission] {
        guard !hasAllBadges, OpeningEvent.isOn(at: date, calendar: calendar) else { return [] }
        let new = OpeningMission.all.filter { !hasEarned($0) && $0.isMet(by: facts) }
        guard !new.isEmpty else { return [] }
        for mission in new { earned[mission.id] = date }
        save()
        return new
    }

    /// Writes the file after adding what it holds now (the earlier date
    /// where both have one), as the winter event's does.
    private mutating func save() {
        Self.lock.withLock {
            let manager = FileManager.default
            if manager.fileExists(atPath: file.path) {
                guard let data = try? Data(contentsOf: file) else { return }
                let decoder = JSONDecoder()
                let header = try? decoder.decode(VersionHeader.self, from: data)
                if let header, header.version > Self.version { return }
                if let header, header.version >= 1, let stored = try? decoder.decode(Stored.self, from: data) {
                    earned.merge(stored.earned) { mine, theirs in min(mine, theirs) }
                } else {
                    let damaged = file.appendingPathExtension("damaged")
                    try? manager.removeItem(at: damaged)
                    guard (try? manager.moveItem(at: file, to: damaged)) != nil else { return }
                }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try? manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? encoder.encode(Stored(version: Self.version, earned: earned)).write(to: file, options: .atomic)
        }
    }
}

/// The station master's part: in the ordinary uniform, it says once that
/// the festival has begun.
public enum OpeningStationMaster {
    /// The year of the last festival told of.
    public static let toldKey = "event.openingTold"

    /// The drawing worn by the station master's side during the event.
    public static let rosetteImageName = "OpeningRosette"

    /// The card to tell at `date`, if this year's festival was not told of
    /// yet (`told`, ``toldKey``), with what to keep once it is told.
    public static func announcement(at date: Date, told: String?, calendar: Calendar = WinterEvent.calendar()) -> (beat: StoryBeat, key: String)? {
        guard OpeningEvent.isOn(at: date, calendar: calendar) else { return nil }
        let year = calendar.component(.year, from: date), key = String(year)
        guard key != told else { return nil }
        return (StoryBeat(
            "opening.\(year)", .openingFestival(year: year), .stationMaster,
            "We are open for service! Until 31 January, three opening missions wait for you in Goals, with badges and a commemorative livery.",
            "全線開業了！1 月 31 日前，「目標」裡有三項開業任務，完成就能拿到徽章和紀念塗裝。"
        ), key)
    }
}

/// Whether a photo of the 3D map shows one of its landmarks.
public enum OpeningLandmarkPhoto {
    /// A landmark counts from this size in the picture on: its height or
    /// its width over its distance from the camera (a 60 m tower 1.5 km away).
    static let leastSize: Float = 0.04

    /// Whether `camera` sees a landmark of `world`'s map well enough, in
    /// the scene whose origin is `origin` (``Map3DScene/originX``).
    /// `ground` is the height under a point of the scene.
    public static func showsLandmark(
        in world: GameWorld, camera: Map3DCamera, origin: (x: Double, y: Double), ground: (_ x: Float, _ z: Float) -> Float
    ) -> Bool {
        guard let frame = RealWorldFrame(world: world) else { return false }
        let region = WorldRegion(bounds: world.bounds), metre = Double(WorldCoordinate.unitsPerMetre)
        let matrix = camera.viewProjection, eye = camera.eye
        return places.contains { place in
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            guard (region.minX...region.maxX).contains(at.x), (region.minY...region.maxY).contains(at.y) else { return false }
            let x = Float((at.x - origin.x) / metre), z = Float((at.y - origin.y) / metre)
            let foot = ground(x, z), half = place.width / 2
            let away = (Map3DPoint(x, foot + place.height / 2, z) - eye).length
            guard max(place.height, place.width) >= away * leastSize else { return false }
            // The middle half of it, so an edge of its box is not a photo of it.
            return Map3DCamera.sees(minimum: Map3DPoint(x - half / 2, foot + place.height * 0.25, z - half / 2),
                                    maximum: Map3DPoint(x + half / 2, foot + place.height * 0.75, z + half / 2), through: matrix)
        }
    }

    /// Every landmark the map draws: where, how wide and how high, metres.
    static let places: [(latitude: Double, longitude: Double, width: Float, height: Float)] =
        Map3DLandmarkRegistry.landmarks.map { ($0.latitude, $0.longitude, max($0.size.x, $0.size.y), $0.size.z) }
            // Decision 2230: include the legacy Taiwan landmarks (Taipei 101,
            // Taipei Main Station, CKS Memorial Hall, etc.) so photographing
            // them counts for the Opening Festival mission.
            + Map3DTaipeiLandmark.allCases.map { landmark in
                let half = landmark.body
                let height = landmark.model(full: false).vertices.map(\.z).max() ?? 30
                return (landmark.latitude, landmark.longitude, max(half.x, half.y) * 2, max(height, 10))
            }
            // Hong Kong's towers, drawn from the city's own model.
            + Map3DHongKongLandmark.allCases.map { ($0.latitude, $0.longitude, 40, 60) }
}

extension GameSession {
    /// Tells the launcher what the player just did, for the festival's
    /// missions; `nil` to look at the network alone.
    public func noteOpeningDeed(_ deed: OpeningDeed?) {
        openingEventCheck?(deed)
    }

    /// Says that a festival badge was earned, as the winter event's: in
    /// the news, on the status line and with the coins.
    func noteOpeningBadge(_ mission: OpeningMission) {
        news.add(day: world.clock.now.seconds / GameTime.secondsPerDay, .achievement) { language in
            mission.unlocksLivery
                ? language.text(
                    "Opening Festival: \(mission.title(in: language)) done. The opening livery is yours to keep.",
                    "開業紀念祭：完成「\(mission.title(in: language))」，「祝・開業」紀念塗裝永久解鎖。"
                )
                : language.text(
                    "Opening Festival: \(mission.title(in: language)) done. Badge earned: \(mission.badge(in: language)).",
                    "開業紀念祭：完成「\(mission.title(in: language))」，獲得徽章「\(mission.badge(in: language))」。"
                )
        }
        isMessageKeptOutOfNews = true
        message = StatusMessage(kind: .success, text: language.text(
            "Badge earned: \(mission.badge(in: language))",
            "獲得徽章：\(mission.badge(in: language))"
        ))
        isMessageKeptOutOfNews = false
        playSound?(.income)
    }

    /// Asks for the opening's fireworks over the 3D map: they go up when it
    /// is next drawn (``Map3DOpeningShow``).
    public func celebrateOpening() { openingShowWaits = true }

    /// Whether the fireworks were asked for since last asked; the 3D map
    /// takes the request once. Decision 2230: when `date` is supplied, a
    /// stale request from before the festival ended is cleared without firing.
    public func takeOpeningShow(at date: Date? = nil, calendar: Calendar = WinterEvent.calendar()) -> Bool {
        defer { if openingShowWaits { openingShowWaits = false } }
        guard openingShowWaits else { return false }
        if let date, !OpeningEvent.isOn(at: date, calendar: calendar) { return false }
        return true
    }

    // MARK: The livery

    /// The passenger lines drawn in the opening livery now: those chosen
    /// that still run passengers, once it is unlocked.
    public var openingLiveryLines: Set<LineID> {
        guard openingLiveryAvailable, !openingLiveryChosen.isEmpty else { return [] }
        return Set(world.lines.filter { !$0.isFreight && openingLiveryChosen.contains($0.id) }.map(\.id))
    }

    /// Whether `line` wears the opening livery.
    public func wearsOpeningLivery(_ line: LineID) -> Bool { openingLiveryLines.contains(line) }

    /// Puts the opening livery on `line` or takes it off; nothing while it
    /// is locked. Only how its trains look: no command, nothing saved with
    /// the game. A line in it leaves the Christmas livery.
    public func setOpeningLivery(_ on: Bool, for line: LineID) {
        guard openingLiveryAvailable, world.lines.contains(where: { $0.id == line && !$0.isFreight }) else { return }
        var chosen = openingLiveryChosen.filter { id in world.lines.contains { $0.id == id } }
        if on { chosen.insert(line) } else { chosen.remove(line) }
        if on, christmasLiveryChosen.contains(line) { changeChristmasLivery(to: christmasLiveryChosen.subtracting([line])) }
        changeOpeningLivery(to: chosen)
    }

    /// Whether every passenger line wears the opening livery; false with
    /// none to wear it.
    public var allPassengerLinesWearOpeningLivery: Bool {
        let passenger = world.lines.filter { !$0.isFreight }
        return !passenger.isEmpty && openingLiveryLines.count == passenger.count
    }

    /// Puts the opening livery on every passenger line the company has now,
    /// or takes it off them all; nothing while it is locked.
    public func setOpeningLiveryOnAllPassengerLines(_ on: Bool) {
        guard openingLiveryAvailable else { return }
        let chosen = on ? Set(world.lines.filter { !$0.isFreight }.map(\.id)) : []
        if on { changeChristmasLivery(to: christmasLiveryChosen.subtracting(chosen)) }
        changeOpeningLivery(to: chosen)
    }

    func changeOpeningLivery(to chosen: Set<LineID>) {
        guard chosen != openingLiveryChosen else { return }
        openingLiveryChosen = chosen
        openingLiveryChanged?(chosen)
    }

    func changeChristmasLivery(to chosen: Set<LineID>) {
        guard chosen != christmasLiveryChosen else { return }
        christmasLiveryChosen = chosen
        christmasLiveryChanged?(chosen)
    }
}
