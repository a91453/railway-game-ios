import Foundation
import GameCore

/// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): user preference and eligibility
/// rules for native system-TTS cabin announcements while following or driving
/// a passenger train. Pure presentation state — never stored in saves.
public enum CabAnnouncerMode: Sendable {
    /// `@AppStorage` key persisted on device alongside `Map3DCabViewMode.storageKey`.
    public static let storageKey = "map.cabAnnouncer"
    /// Enabled by default; respects the player's Sound Effects switch and volume.
    public static let defaultEnabled = true
    /// Fastest simulation speed at which spoken announcements remain intelligible
    /// (real time `1×` full broadcast and `10×` compact single-language next-stop
    /// callout; suppressed at `60×`, `600×`, `1200×`, `6000×` and pause).
    public static let maximumSpeed: GameSpeed = .x10
    /// Decision 2393: shortest real-time leg duration (seconds) that still speaks
    /// a compact `10×` callout; shorter hops skip speech so voices never clip.
    public static let compactMinimumRealSeconds: Double = 3.0
    /// Decision 2393: fallback minimum leg distance (metres) for compact `10×`
    /// callouts when no timetable `run` duration is present (e.g. manual drive).
    public static let compactMinimumLegMetres: Double = 350.0
    /// Decision 2393: in compact `10×` mode, do not start a fresh callout inside
    /// the final 30% of the leg so it always finishes cleanly before arrival.
    public static let compactRemainingShareFloor: Double = 0.30

    /// Decision 2393: whether `speed` uses compact single-language, once-per-stop
    /// callouts (`10×`) instead of full bilingual departure + approaching scripts (`1×`).
    public static func isCompact(speed: GameSpeed) -> Bool {
        speed.tenthsPerTick > GameSpeed.x1.tenthsPerTick
            && speed.tenthsPerTick <= maximumSpeed.tenthsPerTick
    }

    /// Follow camera views that hear in-train announcements: cab, passenger
    /// window, and chase views (behind / above-behind). External spectator views
    /// (`.side`, `.station`) remain quiet.
    public static func allows(view: Map3DFollow.View) -> Bool {
        switch view {
        case .cab, .window, .back, .aboveBack:
            return true
        case .side, .station:
            return false
        }
    }

    /// Whether simulation speed is slow enough for cabin announcements to be readable.
    public static func allows(speed: GameSpeed, isPaused: Bool) -> Bool {
        !isPaused && speed.tenthsPerTick <= maximumSpeed.tenthsPerTick
    }

    /// Single source of truth for when active speech should be immediately silenced.
    public static func shouldSilence(
        isFollowingTrain: Bool,
        followView: Map3DFollow.View?,
        speed: GameSpeed,
        isPaused: Bool,
        enabled: Bool,
        soundsOn: Bool
    ) -> Bool {
        guard isFollowingTrain, enabled, soundsOn, let followView else { return true }
        return !allows(view: followView) || !allows(speed: speed, isPaused: isPaused)
    }

    /// Setting row and accessibility title.
    public static func toggleTitle(in language: DisplayLanguage) -> String {
        language.text("Cab Announcements", "車內廣播")
    }

    /// Current enabled/muted state label for accessibility values and menus.
    public static func statusText(enabled: Bool, in language: DisplayLanguage) -> String {
        enabled
            ? language.text("Announcements On", "車內廣播開啟")
            : language.text("Announcements Muted", "車內廣播靜音")
    }

    /// Accessibility hint for the quick toggle button on the follow bar.
    public static func hint(enabled: Bool, in language: DisplayLanguage) -> String {
        enabled
            ? language.text(
                "Speaks next-stop and arrival announcements while following a train. Tap to mute.",
                "跟車時播放下一站與到站車內廣播。點一下靜音。"
            )
            : language.text(
                "Cab announcements are muted. Tap to turn on.",
                "車內廣播已靜音。點一下開啟。"
            )
    }
}

/// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): one ready-to-speak cabin
/// announcement produced by ``CabAnnouncer`` and handed to the host's native TTS
/// synthesizer. Contains zero platform audio dependencies so it runs identically
/// on Linux tests, iOS, and future platforms.
public struct CabAnnouncement: Hashable, Sendable {
    /// Announcement stage along a station-to-station leg.
    public enum Phase: String, CaseIterable, Hashable, Sendable {
        /// Shortly after departing a station: announces line/service and next stop.
        case departure
        /// Shortly before reaching the next station (or terminus).
        case approaching
    }

    /// Deduplication identity ensuring a given `(train, cycle, stop, phase)` is
    /// spoken at most once.
    public struct Key: Hashable, Sendable {
        public let trainID: TrainID
        public let cycle: Int64
        public let stopIndex: Int
        public let phase: Phase

        public init(trainID: TrainID, cycle: Int64, stopIndex: Int, phase: Phase) {
            self.trainID = trainID
            self.cycle = cycle
            self.stopIndex = stopIndex
            self.phase = phase
        }
    }

    public let key: Key
    /// Localized natural speech text.
    public let text: String
    /// BCP-47 voice language tag matching `DisplayLanguage` (`zh-TW`, `en-US`, `ja-JP`).
    public let voiceLanguage: String
    /// Target station name for the upcoming stop.
    public let stationName: String
    /// `true` when the upcoming stop is the terminal station of this trip.
    public let isTerminus: Bool
    /// Names of connecting passenger lines at the upcoming stop (empty if none).
    public let transferLines: [String]
    /// Decision 1228: ordered pre-recorded phrase / station-name / splice-pause
    /// segments consumed by `CabAnnouncerSpeaker`'s PA audio engine.
    public let segments: [CabSpeechSegment]
    /// Decision 1228: ordered PA broadcast languages (bilingual `local + en-US`
    /// on real-world regional maps; single language on generated/custom maps).
    public let speechLanguages: [CabSpeechLanguage]
    /// Decision 1240 (PR-A0b): region, railway system, and coordinate context
    /// used by `CabStationAudioLibrary` to resolve pre-recorded station audio
    /// without cross-region leaks or homograph collisions.
    public let stationAudioContext: CabStationAudioContext

    public init(
        key: Key,
        text: String,
        voiceLanguage: String,
        stationName: String,
        isTerminus: Bool,
        transferLines: [String],
        segments: [CabSpeechSegment] = [],
        speechLanguages: [CabSpeechLanguage] = [],
        stationAudioContext: CabStationAudioContext = CabStationAudioContext()
    ) {
        self.key = key
        self.text = text
        self.voiceLanguage = voiceLanguage
        self.stationName = stationName
        self.isTerminus = isTerminus
        self.transferLines = transferLines
        self.segments = segments
        self.speechLanguages = speechLanguages
        self.stationAudioContext = stationAudioContext
    }
}

/// Pure, deterministic cabin announcement planner for `GamePresentation`.
public enum CabAnnouncer: Sendable {
    /// Distance covered after departure before speaking the next-stop announcement.
    public static let departureStartMetres: Double = 35
    /// Maximum distance from departure where a departure announcement may still trigger.
    public static let departureWindowMetres: Double = 400
    /// Distance remaining before the next stop to trigger an approaching announcement.
    public static let approachMetres: Double = 550
    /// Earlier approach distance for high-speed trains so speech completes before stopping.
    public static let highSpeedApproachMetres: Double = 1_200
    /// Minimum remaining distance before stopping; avoids starting speech right at a standstill.
    public static let minimumRemainingMetres: Double = 15

    /// BCP-47 speech synthesis locale tag matching `language`.
    public static func voiceLanguage(for language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: "zh-TW"
        case .english: "en-US"
        case .japanese: "ja-JP"
        }
    }

    /// Connecting passenger lines and real-network interchange status at `stationID`.
    public static func transferInfo(
        at stationID: StationID,
        excluding currentLineID: LineID?,
        in world: GameWorld
    ) -> (lines: [String], hasRealTransfer: Bool) {
        transferInfo(at: stationID, excluding: currentLineID, in: world, for: nil)
    }

    /// Decision 1698: connecting passenger lines resolved into `speechLanguage`
    /// when `speechLanguage` is non-nil (for bilingual PA audio segments), or
    /// preserving the world's display names when `nil`.
    static func transferInfo(
        at stationID: StationID,
        excluding currentLineID: LineID?,
        in world: GameWorld,
        for speechLanguage: CabSpeechLanguage?
    ) -> (lines: [String], hasRealTransfer: Bool) {
        let complex = Set(world.transferGroup(of: stationID)?.stations ?? [stationID])
        var seen: Set<String> = []
        var lineNames: [String] = []
        for line in world.lines where line.id != currentLineID && !line.isFreight {
            guard line.stops.contains(where: complex.contains) else { continue }
            let resolved = speechLanguage.map { localizedLineName(of: line, in: world, for: $0) } ?? line.name
            let trimmed = resolved.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            lineNames.append(trimmed)
            if lineNames.count >= 2 { break }
        }
        let hasRealTransfer = complex.contains { (world.station(id: $0)?.transferPoints ?? 0) > 0 }
        return (lineNames, hasRealTransfer)
    }

    /// Whether `stopIndex` is the terminal stop of `train`'s current trip.
    /// Ring lines never announce a terminus.
    public static func isTerminus(stopIndex: Int, of train: Train, in world: GameWorld) -> Bool {
        if let lineID = world.assignedLine(of: train.id), world.line(id: lineID)?.isRing == true {
            return false
        }
        guard train.timetable.indices.contains(stopIndex), train.timetable.count >= 2 else {
            return false
        }
        let departedStop = max(0, stopIndex - 1)
        if let trip = train.trip(leaving: departedStop) {
            return stopIndex == trip.upperBound
        }
        return stopIndex == train.timetable.count - 1
    }

    /// Builds localized, natural cabin announcement text without repeating
    /// station suffixes or hardcoding region-specific recordings. Applies
    /// ``CabAnnouncerPronunciation/spoken(_:for:)`` to `stationName` and
    /// `destinationName` for natural TTS reading while leaving display names
    /// untouched.
    public static func script(
        phase: CabAnnouncement.Phase,
        serviceName: String?,
        destinationName: String?,
        stationName: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool,
        in language: DisplayLanguage
    ) -> String {
        let rawStation = stationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let service = serviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDestination = destinationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanService = (service?.isEmpty == false) ? service : nil
        let distinctDestination = (rawDestination?.isEmpty == false && rawDestination != rawStation) ? rawDestination : nil
        let station = CabAnnouncerPronunciation.spoken(rawStation, for: language)
        let cleanDestination = distinctDestination.map { CabAnnouncerPronunciation.spoken($0, for: language) }

        switch language {
        case .traditionalChinese:
            return traditionalChineseScript(
                phase: phase,
                service: cleanService,
                destination: cleanDestination,
                station: station,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        case .english:
            return englishScript(
                phase: phase,
                service: cleanService,
                destination: cleanDestination,
                station: station,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        case .japanese:
            return japaneseScript(
                phase: phase,
                service: cleanService,
                destination: cleanDestination,
                station: station,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        }
    }

    /// Decision 2393: concise next-stop text spoken in compact `10×` mode
    /// (single sentence, ~1.5–2 s delivery, no welcome/destination/transfers).
    public static func compactScript(
        stationName: String,
        isTerminus: Bool,
        in language: DisplayLanguage
    ) -> String {
        let rawStation = stationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let station = CabAnnouncerPronunciation.spoken(rawStation, for: language)
        switch language {
        case .traditionalChinese:
            return isTerminus ? "下一站是終點站，\(station)。" : "下一站，\(station)。"
        case .english:
            return isTerminus ? "The next stop is \(station), the terminal station." : "Next stop, \(station)."
        case .japanese:
            return isTerminus ? "次は、終点、\(station)です。" : "次は、\(station)です。"
        }
    }

    /// Decision 2393: concise single-language PA segments spoken in compact `10×`
    /// mode, reusing only existing pre-recorded next-stop phrases (~1.5–2 s).
    public static func compactSegments(
        stationName: String,
        isTerminus: Bool,
        language: CabSpeechLanguage
    ) -> [CabSpeechSegment] {
        let rawStation = stationName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawStation.isEmpty else { return [] }
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        switch language {
        case .jaJP:
            return [
                .phrase(isTerminus ? .jaNextTerminus : .jaNext),
                prefixPause,
                stationSegment(rawStation, language: .jaJP),
                prefixPause,
                .phrase(.jaDesu),
            ]
        case .zhTW:
            return [
                .phrase(isTerminus ? .zhTwNextTerminus : .zhTwNext),
                prefixPause,
                stationSegment(rawStation, language: .zhTW),
            ]
        case .zhHK:
            return [
                .phrase(isTerminus ? .zhHkNextTerminus : .zhHkNext),
                prefixPause,
                stationSegment(rawStation, language: .zhHK),
            ]
        case .fiFI:
            return [
                .phrase(isTerminus ? .fiNextTerminus : .fiNext),
                prefixPause,
                stationSegment(rawStation, language: .fiFI),
            ]
        case .enUS:
            if isTerminus {
                return [
                    .phrase(.enNextIs),
                    prefixPause,
                    stationSegment(rawStation, language: .enUS),
                    prefixPause,
                    .phrase(.enTerminalStation),
                ]
            }
            return [
                .phrase(.enNext),
                prefixPause,
                stationSegment(rawStation, language: .enUS),
            ]
        }
    }

    /// Stateless evaluation for a single snapshot of `world`.
    /// Returns a ``CabAnnouncement`` when the followed train is within either
    /// the departure or approaching trigger window, or `nil` otherwise.
    /// Decision 2393: when `compact` is `nil`, automatically switches to compact
    /// single-language once-per-stop mode at `10×` (skipping legs shorter than
    /// 3 real seconds).
    public static func evaluate(
        following train: Train?,
        in world: GameWorld,
        view: Map3DFollow.View?,
        language: DisplayLanguage,
        enabled: Bool = true,
        drivenProgress: (coveredMetres: Double, remainingMetres: Double)? = nil,
        compact: Bool? = nil
    ) -> CabAnnouncement? {
        guard enabled,
              let train,
              let view,
              CabAnnouncerMode.allows(view: view),
              CabAnnouncerMode.allows(speed: world.clock.speed, isPaused: world.clock.isPaused),
              !train.isDeadheading,
              !isFreight(train, in: world),
              case .travellingToStop(let stopIndex, let cycle)? = train.execution,
              train.timetable.indices.contains(stopIndex)
        else { return nil }

        let targetStationID = train.timetable[stopIndex].station
        guard let station = world.station(id: targetStationID),
              !station.isSignal,
              !station.isDepot
        else { return nil }

        guard let progress = legProgress(of: train, in: world, drivenProgress: drivenProgress) else {
            return nil
        }

        let isCompact = compact ?? CabAnnouncerMode.isCompact(speed: world.clock.speed)
        let baseApproach = train.performance.isHighSpeed ? highSpeedApproachMetres : approachMetres
        let total = max(progress.totalMetres, progress.coveredMetres + progress.remainingMetres)
        let effectiveApproach = total > 0 ? min(baseApproach, total * 0.40) : baseApproach
        let effectiveDepartureStart = total > 0 ? min(departureStartMetres, total * 0.10) : departureStartMetres
        let maxDepartureCover = total > 0
            ? min(max(departureWindowMetres, total * 0.35), max(0, total - effectiveApproach))
            : departureWindowMetres

        let phase: CabAnnouncement.Phase
        if isCompact {
            let speedFactor = max(
                1.0,
                Double(world.clock.speed.tenthsPerTick) / Double(GameSpeed.x1.tenthsPerTick)
            )
            if drivenProgress == nil, let run = train.times?.run {
                if Double(run.seconds) / speedFactor < CabAnnouncerMode.compactMinimumRealSeconds {
                    return nil
                }
            } else if total < CabAnnouncerMode.compactMinimumLegMetres {
                return nil
            }
            let remainingFloor = max(minimumRemainingMetres, total * CabAnnouncerMode.compactRemainingShareFloor)
            if progress.coveredMetres >= effectiveDepartureStart && progress.remainingMetres > remainingFloor {
                phase = .departure
            } else {
                return nil
            }
        } else if progress.remainingMetres <= effectiveApproach && progress.remainingMetres >= minimumRemainingMetres {
            phase = .approaching
        } else if progress.coveredMetres >= effectiveDepartureStart
            && progress.coveredMetres <= maxDepartureCover
            && progress.remainingMetres > effectiveApproach
        {
            phase = .departure
        } else {
            return nil
        }

        let lineID = world.assignedLine(of: train.id)
        let serviceName = announcementServiceLabel(of: train, lineID: lineID, in: world, language: language)
        let terminusFlag = isTerminus(stopIndex: stopIndex, of: train, in: world)
        let destinationStation = announcementDestinationStation(of: train, stopIndex: stopIndex, lineID: lineID, in: world)
        let destinationName = destinationStation?.name
        let transfers = transferInfo(at: targetStationID, excluding: lineID, in: world)
        let region = RailDiscoveryRegion.detect(for: world)
        let fullSpeechLanguages = CabSpeechLanguage.languagePair(for: region, displayLanguage: language)
        let speechLanguages = isCompact ? Array(fullSpeechLanguages.prefix(1)) : fullSpeechLanguages
        let systemID = lineID.flatMap { id in
            world.acquisitions
                .first { $0.kind == .railway && $0.line == id }
                .flatMap { acquisition in
                    acquisition.realLine.split(separator: ":").first.map(String.init)
                }
        }
        var stationCoordinates: [String: CabStationAudioContext.Coordinate] = [:]
        if let frame = RealWorldFrame(world: world) {
            if !isCompact, let destinationStation, destinationStation.name != station.name {
                let destCoord = frame.coordinate(
                    worldX: Double(destinationStation.point.x),
                    worldY: Double(destinationStation.point.y)
                )
                stationCoordinates[destinationStation.name] = CabStationAudioContext.Coordinate(
                    latitude: destCoord.latitude,
                    longitude: destCoord.longitude
                )
            }
            let stopCoord = frame.coordinate(worldX: Double(station.point.x), worldY: Double(station.point.y))
            stationCoordinates[station.name] = CabStationAudioContext.Coordinate(
                latitude: stopCoord.latitude,
                longitude: stopCoord.longitude
            )
        }
        let stationAudioContext = CabStationAudioContext(
            region: region,
            systemID: systemID,
            stationCoordinates: stationCoordinates
        )
        let plannedSegments: [CabSpeechSegment]
        let text: String
        let announcedTransfers: [String]
        if isCompact {
            plannedSegments = speechLanguages.first.map {
                compactSegments(stationName: station.name, isTerminus: terminusFlag, language: $0)
            } ?? []
            text = compactScript(stationName: station.name, isTerminus: terminusFlag, in: language)
            announcedTransfers = []
        } else {
            // Decision 1698: resolve service and transfer line names per PA speech
            // language so bilingual announcements never leak UI-language tokens
            // (e.g. English "Express" or Chinese line names) into the other track.
            var serviceNamesByLanguage: [CabSpeechLanguage: String] = [:]
            var transferLinesByLanguage: [CabSpeechLanguage: [String]] = [:]
            for speechLang in speechLanguages {
                if let localizedService = announcementServiceLabel(
                    of: train,
                    lineID: lineID,
                    in: world,
                    for: speechLang
                ) {
                    serviceNamesByLanguage[speechLang] = localizedService
                }
                transferLinesByLanguage[speechLang] = transferInfo(
                    at: targetStationID,
                    excluding: lineID,
                    in: world,
                    for: speechLang
                ).lines
            }
            plannedSegments = segments(
                phase: phase,
                serviceNamesByLanguage: serviceNamesByLanguage,
                destinationName: destinationName,
                stationName: station.name,
                isTerminus: terminusFlag,
                transferLinesByLanguage: transferLinesByLanguage,
                hasRealTransfer: transfers.hasRealTransfer,
                languages: speechLanguages
            )
            text = script(
                phase: phase,
                serviceName: serviceName,
                destinationName: destinationName,
                stationName: station.name,
                isTerminus: terminusFlag,
                transferLines: transfers.lines,
                hasRealTransfer: transfers.hasRealTransfer,
                in: language
            )
            announcedTransfers = transfers.lines
        }
        return CabAnnouncement(
            key: CabAnnouncement.Key(trainID: train.id, cycle: cycle, stopIndex: stopIndex, phase: phase),
            text: text,
            voiceLanguage: voiceLanguage(for: language),
            stationName: station.name,
            isTerminus: terminusFlag,
            transferLines: announcedTransfers,
            segments: plannedSegments,
            speechLanguages: speechLanguages,
            stationAudioContext: stationAudioContext
        )
    }

    // MARK: - Internal helpers

    private static func isFreight(_ train: Train, in world: GameWorld) -> Bool {
        if world.isFreightTrain(train.id) { return true }
        return train.type?.rawValue == "FREIGHT"
    }

    private static func legProgress(
        of train: Train,
        in world: GameWorld,
        drivenProgress: (coveredMetres: Double, remainingMetres: Double)?
    ) -> (coveredMetres: Double, remainingMetres: Double, totalMetres: Double)? {
        if let drivenProgress {
            let covered = max(0, drivenProgress.coveredMetres)
            let remaining = max(0, drivenProgress.remainingMetres)
            return (covered, remaining, covered + remaining)
        }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        if let run = train.times?.run, let curve = world.runCurve(of: run, for: train.performance) {
            let elapsed = max(0, world.clock.now.seconds - run.start.seconds)
            let doneUnits = elapsed >= run.seconds ? run.length : curve.distance(at: elapsed * 1000)
            let total = Double(run.length) / metre
            let covered = Double(doneUnits) / metre
            let remaining = Double(max(0, run.length - doneUnits)) / metre
            return (covered, remaining, total)
        }
        if let leftUnits = world.pathDistanceLeft(of: train) {
            let remaining = Double(leftUnits) / metre
            let elapsedSeconds = train.times?.departure.map { Double(max(0, world.clock.now.seconds - $0.seconds)) } ?? 0
            let speedMPS = world.trainSpeedKMH(of: train.id) / 3.6
            let covered = max(0, elapsedSeconds * speedMPS)
            return (covered, remaining, covered + remaining)
        }
        return nil
    }

    /// Decision 1698: maps a PA speech language to the `DisplayLanguage` used
    /// to resolve localized real-line names and fallback train-type titles.
    /// Decision 1776: skip-stop service-tier suffixes are resolved directly per
    /// ``CabSpeechLanguage`` in ``formatServiceLabel(baseName:of:line:in:speechLanguage:)``
    /// so Hong Kong Cantonese (`zh-HK`) does not inherit Taiwan's suffixes.
    static func displayLanguage(for speechLanguage: CabSpeechLanguage) -> DisplayLanguage {
        switch speechLanguage {
        case .zhTW, .zhHK: .traditionalChinese
        case .jaJP: .japanese
        case .enUS, .fiFI: .english
        }
    }

    /// Decision 1698: resolves the spoken name of `line` in `speechLanguage`.
    /// Acquired real-world lines whose stored name still matches one of their
    /// built-in localized names are mapped to `speechLanguage`'s canonical
    /// name; custom player lines and player-renamed lines keep `line.name`.
    /// Decision 1750: the names are those the line is bought under
    /// (``RealBranchLine/name(in:)``, the through-run Shinkansen's own), so
    /// the lookup and the purchase share one source; a line in Japan with no
    /// Japanese name of its own is spoken in Japanese by its route name
    /// (``spokenJapaneseRouteNames``).
    static func localizedLineName(
        of line: ServiceLine,
        in world: GameWorld,
        for speechLanguage: CabSpeechLanguage
    ) -> String {
        let trimmed = line.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let realLine = world.acquisitions.first(where: { $0.kind == .railway && $0.line == line.id })?.realLine,
              let name = purchasedName(ofRealLine: realLine),
              DisplayLanguage.allCases.contains(where: { name($0) == trimmed })
        else { return line.name }
        if speechLanguage == .jaJP, let spoken = spokenJapaneseRouteNames[realLine] {
            return spoken
        }
        return name(displayLanguage(for: speechLanguage))
    }

    /// Decision 1750: the name the real line `id` (``LineAcquisition/realLine``)
    /// is bought under in each display language, or `nil` for an id no
    /// catalog sells.
    static func purchasedName(ofRealLine id: String) -> ((DisplayLanguage) -> String)? {
        if id == ShinkansenThroughRuns.realLineID { return ShinkansenThroughRuns.lineName(in:) }
        if id == KansaiShinkansenThroughRuns.realLineID { return KansaiShinkansenThroughRuns.lineName(in:) }
        if let row = (RealBranchLine.urbanLines + RealBranchLine.overseasLines).first(where: {
            "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)" == id
        }) {
            return RealBranchLine(network: row.network, english: row.english, chinese: row.chinese, stops: [], system: row.system).name(in:)
        }
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, parts[0] == "tra", let names = RealBranchLine.names[parts[1]] {
            return RealBranchLine(network: parts[1], english: names.english, chinese: names.chinese, stops: []).name(in:)
        }
        return nil
    }

    /// Decision 1750 & 1775: the Japanese a line in Japan is announced by
    /// where its spoken route name differs from the catalog display name (for
    /// example the legacy Shin-Minamata Shinkansen omits the parenthetical
    /// suffix when spoken): the route's `ja` in its map pack's
    /// `station_names.json` (`routes`), which a test keeps this equal to.
    static let spokenJapaneseRouteNames: [String: String] = [
        "kyushushinkansen:KS2": "九州新幹線",
    ]

    private static func announcementServiceLabel(
        of train: Train,
        lineID: LineID?,
        in world: GameWorld,
        language: DisplayLanguage
    ) -> String? {
        if let lineID, let line = world.line(id: lineID) {
            return formatServiceLabel(
                baseName: line.name,
                of: train,
                line: line,
                in: world,
                speechLanguage: CabSpeechLanguage(displayLanguage: language)
            )
        }
        if let type = train.type {
            return type.title(in: language)
        }
        return nil
    }

    private static func announcementServiceLabel(
        of train: Train,
        lineID: LineID?,
        in world: GameWorld,
        for speechLanguage: CabSpeechLanguage
    ) -> String? {
        if let lineID, let line = world.line(id: lineID) {
            let localized = localizedLineName(of: line, in: world, for: speechLanguage)
            return formatServiceLabel(
                baseName: localized,
                of: train,
                line: line,
                in: world,
                speechLanguage: speechLanguage
            )
        }
        if let type = train.type {
            return type.title(in: displayLanguage(for: speechLanguage))
        }
        return nil
    }

    /// Decision 1776: formats `baseName` with any skip-stop service-tier suffix
    /// for `speechLanguage`. Hong Kong Cantonese (`zh-HK`) keeps the clean line
    /// name as MTR announcements do, without Taiwan's 「直達車」/「快速列車」
    /// suffixes.
    private static func formatServiceLabel(
        baseName: String,
        of train: Train,
        line: ServiceLine,
        in world: GameWorld,
        speechLanguage: CabSpeechLanguage
    ) -> String {
        if let patternIndex = world.assignedPattern(of: train.id),
           line.patterns.indices.contains(patternIndex)
        {
            let calls = line.patterns[patternIndex].calls
            let passes = calls.count >= 2 && calls.count < calls[calls.count - 1] - calls[0] + 1
            if passes {
                switch (calls.count == 2, speechLanguage) {
                case (true, .zhTW): return "\(baseName)直達車"
                case (false, .zhTW): return "\(baseName)快速列車"
                case (_, .zhHK): return baseName
                case (true, .enUS), (true, .fiFI): return "\(baseName) Non-stop"
                case (false, .enUS), (false, .fiFI): return "\(baseName) Express"
                case (true, .jaJP): return "\(baseName)直通"
                case (false, .jaJP): return "\(baseName)快速"
                }
            }
        }
        return baseName
    }

    private static func announcementDestinationStation(
        of train: Train,
        stopIndex: Int,
        lineID: LineID?,
        in world: GameWorld
    ) -> Station? {
        if let lineID, world.line(id: lineID)?.isRing == true { return nil }
        let departed = max(0, stopIndex - 1)
        guard let trip = train.trip(leaving: departed),
              train.timetable.indices.contains(trip.upperBound)
        else { return nil }
        return world.station(id: train.timetable[trip.upperBound].station)
    }

    // MARK: - Localized scripts

    private static func traditionalChineseScript(
        phase: CabAnnouncement.Phase,
        service: String?,
        destination: String?,
        station: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> String {
        switch phase {
        case .departure:
            var parts: [String] = []
            if let service, let destination {
                parts.append("各位旅客您好，歡迎搭乘\(service)，開往\(destination)。")
            } else if let service {
                parts.append("各位旅客您好，歡迎搭乘\(service)。")
            } else if let destination {
                parts.append("各位旅客您好，本列車開往\(destination)。")
            }
            if isTerminus {
                parts.append("下一站是終點站，\(station)。")
            } else {
                parts.append("下一站，\(station)。")
            }
            if !transferLines.isEmpty {
                parts.append("可轉乘\(transferLines.joined(separator: "、"))。")
            } else if hasRealTransfer {
                parts.append("本站可轉乘其他路線。")
            }
            return parts.joined()

        case .approaching:
            if isTerminus {
                return "即將抵達終點站，\(station)。感謝您的搭乘，下車時請記得隨身行李。"
            }
            var text = "即將抵達，\(station)。"
            if !transferLines.isEmpty {
                text += "轉乘\(transferLines.joined(separator: "、"))的旅客，請準備下車。"
            } else if hasRealTransfer {
                text += "轉乘其他路線的旅客，請準備下車。"
            } else {
                text += "請準備下車。"
            }
            return text
        }
    }

    private static func englishScript(
        phase: CabAnnouncement.Phase,
        service: String?,
        destination: String?,
        station: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> String {
        switch phase {
        case .departure:
            var parts: [String] = []
            if let service, let destination {
                parts.append("Welcome aboard \(service), bound for \(destination).")
            } else if let service {
                parts.append("Welcome aboard \(service).")
            } else if let destination {
                parts.append("This train is bound for \(destination).")
            }
            if isTerminus {
                parts.append("The next stop is \(station), the terminal station.")
            } else {
                parts.append("Next stop, \(station).")
            }
            if !transferLines.isEmpty {
                parts.append("Change here for \(transferLines.joined(separator: " and ")).")
            } else if hasRealTransfer {
                parts.append("Transfer is available at this station.")
            }
            return parts.joined(separator: " ")

        case .approaching:
            if isTerminus {
                return "Now approaching \(station), the terminal station. Thank you for riding with us."
            }
            var parts = ["Now approaching \(station)."]
            if !transferLines.isEmpty {
                parts.append("Change here for \(transferLines.joined(separator: " and ")).")
            } else if hasRealTransfer {
                parts.append("Transfer is available here.")
            }
            return parts.joined(separator: " ")
        }
    }

    private static func japaneseScript(
        phase: CabAnnouncement.Phase,
        service: String?,
        destination: String?,
        station: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> String {
        switch phase {
        case .departure:
            var parts: [String] = []
            if let service, let destination {
                parts.append("ご乗車ありがとうございます。\(service)、\(destination)行きです。")
            } else if let service {
                parts.append("ご乗車ありがとうございます。\(service)です。")
            } else if let destination {
                parts.append("ご乗車ありがとうございます。\(destination)行きです。")
            }
            if isTerminus {
                parts.append("次は、終点、\(station)です。")
            } else {
                parts.append("次は、\(station)です。")
            }
            if !transferLines.isEmpty {
                parts.append("\(transferLines.joined(separator: "、"))はお乗り換えです。")
            } else if hasRealTransfer {
                parts.append("他路線はお乗り換えです。")
            }
            return parts.joined()

        case .approaching:
            if isTerminus {
                return "まもなく、終点、\(station)に到着します。ご乗車ありがとうございました。"
            }
            var text = "まもなく、\(station)に到着します。"
            if !transferLines.isEmpty {
                text += "\(transferLines.joined(separator: "、"))はお乗り換えです。"
            } else if hasRealTransfer {
                text += "他路線はお乗り換えです。"
            }
            return text
        }
    }

    // MARK: - Decision 1228: Pre-recorded PA speech segment planning

    /// Builds an ordered sequence of pre-recorded `.m4a` phrases, station-name
    /// slots, and deterministic splice pauses for `region` and `displayLanguage`.
    ///
    /// Real-world regional maps produce bilingual broadcasts (`local + en-US`)
    /// separated by ``CabSpeechTiming/languageSwitchMs``; blank/custom maps
    /// produce single-language broadcasts matching `displayLanguage`.
    public static func segments(
        phase: CabAnnouncement.Phase,
        serviceName: String?,
        destinationName: String?,
        stationName: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool,
        region: RailDiscoveryRegion?,
        displayLanguage: DisplayLanguage
    ) -> [CabSpeechSegment] {
        segments(
            phase: phase,
            serviceName: serviceName,
            destinationName: destinationName,
            stationName: stationName,
            isTerminus: isTerminus,
            transferLines: transferLines,
            hasRealTransfer: hasRealTransfer,
            languages: CabSpeechLanguage.languagePair(for: region, displayLanguage: displayLanguage)
        )
    }

    /// Builds an ordered PA segment sequence across the requested `languages`
    /// (deduplicated in order), inserting ``CabSpeechTiming/languageSwitchMs``
    /// between consecutive languages.
    public static func segments(
        phase: CabAnnouncement.Phase,
        serviceName: String?,
        destinationName: String?,
        stationName: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool,
        languages: [CabSpeechLanguage]
    ) -> [CabSpeechSegment] {
        var services: [CabSpeechLanguage: String] = [:]
        var transfers: [CabSpeechLanguage: [String]] = [:]
        for lang in languages {
            if let serviceName { services[lang] = serviceName }
            transfers[lang] = transferLines
        }
        return segments(
            phase: phase,
            serviceNamesByLanguage: services,
            destinationName: destinationName,
            stationName: stationName,
            isTerminus: isTerminus,
            transferLinesByLanguage: transfers,
            hasRealTransfer: hasRealTransfer,
            languages: languages
        )
    }

    /// Decision 1698: builds an ordered PA segment sequence across `languages`,
    /// supplying each speech language with its own localized service label and
    /// connecting transfer line names.
    public static func segments(
        phase: CabAnnouncement.Phase,
        serviceNamesByLanguage: [CabSpeechLanguage: String],
        destinationName: String?,
        stationName: String,
        isTerminus: Bool,
        transferLinesByLanguage: [CabSpeechLanguage: [String]],
        hasRealTransfer: Bool,
        languages: [CabSpeechLanguage]
    ) -> [CabSpeechSegment] {
        let rawStation = stationName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawStation.isEmpty else { return [] }

        let rawDestinationTrimmed = destinationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let distinctDestination = (rawDestinationTrimmed?.isEmpty == false && rawDestinationTrimmed != rawStation)
            ? rawDestinationTrimmed
            : nil

        var uniqueLanguages: [CabSpeechLanguage] = []
        for lang in languages where !uniqueLanguages.contains(lang) {
            uniqueLanguages.append(lang)
        }
        guard !uniqueLanguages.isEmpty else { return [] }

        var result: [CabSpeechSegment] = []
        for (index, speechLanguage) in uniqueLanguages.enumerated() {
            let serviceTrimmed = serviceNamesByLanguage[speechLanguage]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanService = (serviceTrimmed?.isEmpty == false) ? serviceTrimmed : nil
            let cleanTransfers = (transferLinesByLanguage[speechLanguage] ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let block = singleLanguageSegments(
                language: speechLanguage,
                phase: phase,
                service: cleanService,
                rawDestination: distinctDestination,
                rawStation: rawStation,
                isTerminus: isTerminus,
                transferLines: cleanTransfers,
                hasRealTransfer: hasRealTransfer
            )
            guard !block.isEmpty else { continue }
            if index > 0 && !result.isEmpty {
                result.append(.pause(milliseconds: CabSpeechTiming.languageSwitchMs))
            }
            result.append(contentsOf: block)
        }
        return result
    }

    /// Builds safety/utility PA segments (door closing or mind-the-gap/step)
    /// across `languages`, inserting ``CabSpeechTiming/languageSwitchMs`` on
    /// language transitions.
    public static func safetySegments(
        kind: CabSafetyAnnouncementKind,
        languages: [CabSpeechLanguage]
    ) -> [CabSpeechSegment] {
        var uniqueLanguages: [CabSpeechLanguage] = []
        for lang in languages where !uniqueLanguages.contains(lang) {
            uniqueLanguages.append(lang)
        }
        var result: [CabSpeechSegment] = []
        for lang in uniqueLanguages {
            let phrase: CabSpeechPhrase? = switch (kind, lang) {
            case (.doorClosing, .jaJP): .jaDoorClosing
            case (.doorClosing, .zhTW): .zhTwDoorClosing
            case (.doorClosing, .zhHK): .zhHkDoorClosing
            case (.doorClosing, .enUS): .enDoorClosing
            case (.doorClosing, .fiFI): nil
            case (.mindStepOrGap, .jaJP): .jaMindStep
            case (.mindStepOrGap, .zhTW): .zhTwMindGap
            case (.mindStepOrGap, .zhHK): .zhHkMindGap
            case (.mindStepOrGap, .fiFI): .fiMindStep
            case (.mindStepOrGap, .enUS): .enMindGap
            }
            guard let phrase else { continue }
            if !result.isEmpty {
                result.append(.pause(milliseconds: CabSpeechTiming.languageSwitchMs))
            }
            result.append(.phrase(phrase))
        }
        return result
    }

    private static func singleLanguageSegments(
        language: CabSpeechLanguage,
        phase: CabAnnouncement.Phase,
        service: String?,
        rawDestination: String?,
        rawStation: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> [CabSpeechSegment] {
        switch language {
        case .jaJP:
            return japaneseSegments(
                phase: phase,
                service: service,
                rawDestination: rawDestination,
                rawStation: rawStation,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        case .zhTW:
            return taiwanMandarinSegments(
                phase: phase,
                service: service,
                rawDestination: rawDestination,
                rawStation: rawStation,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        case .zhHK:
            return hongKongCantoneseSegments(
                phase: phase,
                service: service,
                rawDestination: rawDestination,
                rawStation: rawStation,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        case .fiFI:
            return finnishSegments(
                phase: phase,
                service: service,
                rawDestination: rawDestination,
                rawStation: rawStation,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        case .enUS:
            return englishSegments(
                phase: phase,
                service: service,
                rawDestination: rawDestination,
                rawStation: rawStation,
                isTerminus: isTerminus,
                transferLines: transferLines,
                hasRealTransfer: hasRealTransfer
            )
        }
    }

    private static func stationSegment(_ rawName: String, language: CabSpeechLanguage) -> CabSpeechSegment {
        .stationName(rawName: rawName, spokenText: language.spokenName(rawName), language: language)
    }

    private static func japaneseSegments(
        phase: CabAnnouncement.Phase,
        service: String?,
        rawDestination: String?,
        rawStation: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> [CabSpeechSegment] {
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        let clausePause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.clausePauseMs)
        var out: [CabSpeechSegment] = []

        func appendJapaneseTransfers() {
            if !transferLines.isEmpty {
                out.append(clausePause)
                for (index, line) in transferLines.enumerated() {
                    if index > 0 {
                        out.append(.phrase(.jaPause))
                    }
                    out.append(.spokenText(line, language: .jaJP))
                }
                out.append(prefixPause)
                out.append(.phrase(.jaTransfer))
            } else if hasRealTransfer {
                out.append(clausePause)
                out.append(.phrase(.jaTransferOther))
            }
        }

        switch phase {
        case .departure:
            if let service, let rawDestination {
                out.append(.phrase(.jaWelcome))
                out.append(clausePause)
                out.append(.phrase(.jaBoundPrefix))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .jaJP))
                out.append(.phrase(.jaPause))
                out.append(stationSegment(rawDestination, language: .jaJP))
                out.append(prefixPause)
                out.append(.phrase(.jaBoundSuffix))
            } else if let service {
                out.append(.phrase(.jaWelcome))
                out.append(clausePause)
                out.append(.phrase(.jaBoundPrefix))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .jaJP))
                out.append(prefixPause)
                out.append(.phrase(.jaDesu))
            } else if let rawDestination {
                out.append(.phrase(.jaWelcome))
                out.append(clausePause)
                out.append(.phrase(.jaBoundPrefix))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .jaJP))
                out.append(prefixPause)
                out.append(.phrase(.jaBoundSuffix))
            }

            if !out.isEmpty {
                out.append(clausePause)
            }
            out.append(.phrase(isTerminus ? .jaNextTerminus : .jaNext))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .jaJP))
            out.append(prefixPause)
            out.append(.phrase(.jaDesu))
            appendJapaneseTransfers()

        case .approaching:
            out.append(.phrase(isTerminus ? .jaApproachingTerminus : .jaApproaching))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .jaJP))
            out.append(prefixPause)
            out.append(.phrase(.jaArrivingAt))
            if isTerminus {
                out.append(clausePause)
                out.append(.phrase(.jaBelongings))
                out.append(clausePause)
                out.append(.phrase(.jaThankYou))
            } else {
                appendJapaneseTransfers()
            }
        }
        return out
    }

    private static func taiwanMandarinSegments(
        phase: CabAnnouncement.Phase,
        service: String?,
        rawDestination: String?,
        rawStation: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> [CabSpeechSegment] {
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        let clausePause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.clausePauseMs)
        var out: [CabSpeechSegment] = []

        switch phase {
        case .departure:
            if let service, let rawDestination {
                out.append(.phrase(.zhTwGreeting))
                out.append(prefixPause)
                out.append(.phrase(.zhTwWelcomeAboard))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .zhTW))
                out.append(clausePause)
                out.append(.phrase(.zhTwBoundFor))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .zhTW))
            } else if let service {
                out.append(.phrase(.zhTwGreeting))
                out.append(prefixPause)
                out.append(.phrase(.zhTwWelcomeAboard))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .zhTW))
            } else if let rawDestination {
                out.append(.phrase(.zhTwGreeting))
                out.append(prefixPause)
                out.append(.phrase(.zhTwTrainBoundFor))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .zhTW))
            }

            if !out.isEmpty {
                out.append(clausePause)
            }
            out.append(.phrase(isTerminus ? .zhTwNextTerminus : .zhTwNext))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .zhTW))

            if !transferLines.isEmpty {
                out.append(clausePause)
                out.append(.phrase(.zhTwTransferCan))
                out.append(prefixPause)
                out.append(.spokenText(transferLines.joined(separator: "、"), language: .zhTW))
            } else if hasRealTransfer {
                out.append(clausePause)
                out.append(.phrase(.zhTwTransferOther))
            }

        case .approaching:
            out.append(.phrase(isTerminus ? .zhTwApproachingTerminus : .zhTwApproaching))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .zhTW))
            out.append(clausePause)
            if isTerminus {
                out.append(.phrase(.zhTwTerminusThanks))
            } else if !transferLines.isEmpty {
                out.append(.phrase(.zhTwTransferPrefix))
                out.append(prefixPause)
                out.append(.spokenText(transferLines.joined(separator: "、"), language: .zhTW))
                out.append(prefixPause)
                out.append(.phrase(.zhTwTransferPrepareExit))
            } else if hasRealTransfer {
                out.append(.phrase(.zhTwTransferOtherPrepareExit))
            } else {
                out.append(.phrase(.zhTwPrepareExit))
            }
        }
        return out
    }

    private static func hongKongCantoneseSegments(
        phase: CabAnnouncement.Phase,
        service: String?,
        rawDestination: String?,
        rawStation: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> [CabSpeechSegment] {
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        let clausePause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.clausePauseMs)
        var out: [CabSpeechSegment] = []

        switch phase {
        case .departure:
            if let service, let rawDestination {
                out.append(.phrase(.zhHkGreeting))
                out.append(prefixPause)
                out.append(.phrase(.zhHkWelcomeAboard))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .zhHK))
                out.append(clausePause)
                out.append(.phrase(.zhHkBoundFor))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .zhHK))
            } else if let service {
                out.append(.phrase(.zhHkGreeting))
                out.append(prefixPause)
                out.append(.phrase(.zhHkWelcomeAboard))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .zhHK))
            } else if let rawDestination {
                out.append(.phrase(.zhHkGreeting))
                out.append(prefixPause)
                out.append(.phrase(.zhHkTrainBoundFor))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .zhHK))
            }

            if !out.isEmpty {
                out.append(clausePause)
            }
            out.append(.phrase(isTerminus ? .zhHkNextTerminus : .zhHkNext))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .zhHK))

            if !transferLines.isEmpty {
                out.append(clausePause)
                out.append(.phrase(.zhHkTransferCan))
                out.append(prefixPause)
                out.append(.spokenText(transferLines.joined(separator: "、"), language: .zhHK))
            } else if hasRealTransfer {
                out.append(clausePause)
                out.append(.phrase(.zhHkTransferOther))
            }

        case .approaching:
            out.append(.phrase(isTerminus ? .zhHkApproachingTerminus : .zhHkApproaching))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .zhHK))
            out.append(clausePause)
            if isTerminus {
                out.append(.phrase(.zhHkTerminusThanks))
            } else if !transferLines.isEmpty {
                out.append(.phrase(.zhHkTransferPrefix))
                out.append(prefixPause)
                out.append(.spokenText(transferLines.joined(separator: "、"), language: .zhHK))
                out.append(prefixPause)
                out.append(.phrase(.zhHkTransferPrepareExit))
            } else if hasRealTransfer {
                out.append(.phrase(.zhHkTransferOtherPrepareExit))
            } else {
                out.append(.phrase(.zhHkPrepareExit))
            }
        }
        return out
    }

    private static func finnishSegments(
        phase: CabAnnouncement.Phase,
        service: String?,
        rawDestination: String?,
        rawStation: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> [CabSpeechSegment] {
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        let clausePause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.clausePauseMs)
        var out: [CabSpeechSegment] = []

        switch phase {
        case .departure:
            if service != nil || rawDestination != nil {
                out.append(.phrase(.fiWelcome))
                if let rawDestination {
                    out.append(clausePause)
                    out.append(.phrase(.fiDestinationIs))
                    out.append(prefixPause)
                    out.append(stationSegment(rawDestination, language: .fiFI))
                }
            }

            if !out.isEmpty {
                out.append(clausePause)
            }
            out.append(.phrase(isTerminus ? .fiNextTerminus : .fiNext))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .fiFI))

            if !transferLines.isEmpty {
                out.append(clausePause)
                out.append(.phrase(.fiTransferLine))
                out.append(prefixPause)
                out.append(.spokenText(transferLines.joined(separator: ", "), language: .fiFI))
            } else if hasRealTransfer {
                out.append(clausePause)
                out.append(.phrase(.fiTransferOther))
            }

        case .approaching:
            out.append(.phrase(isTerminus ? .fiApproachingTerminus : .fiApproaching))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .fiFI))
            out.append(clausePause)
            if isTerminus {
                out.append(.phrase(.fiBelongings))
                out.append(clausePause)
                out.append(.phrase(.fiThankYou))
            } else if !transferLines.isEmpty {
                out.append(.phrase(.fiTransferLine))
                out.append(prefixPause)
                out.append(.spokenText(transferLines.joined(separator: ", "), language: .fiFI))
                out.append(clausePause)
                out.append(.phrase(.fiTransferPrepareExit))
            } else if hasRealTransfer {
                out.append(.phrase(.fiTransferPrepareExit))
            } else {
                out.append(.phrase(.fiPrepareExit))
            }
        }
        return out
    }

    private static func englishSegments(
        phase: CabAnnouncement.Phase,
        service: String?,
        rawDestination: String?,
        rawStation: String,
        isTerminus: Bool,
        transferLines: [String],
        hasRealTransfer: Bool
    ) -> [CabSpeechSegment] {
        let prefixPause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.prefixToStationMs)
        let clausePause = CabSpeechSegment.pause(milliseconds: CabSpeechTiming.clausePauseMs)
        var out: [CabSpeechSegment] = []

        func appendEnglishTransferLines() {
            out.append(.phrase(.enChangeHereFor))
            out.append(prefixPause)
            for (index, line) in transferLines.enumerated() {
                if index > 0 {
                    out.append(prefixPause)
                    out.append(.phrase(.enAnd))
                    out.append(prefixPause)
                }
                out.append(.spokenText(line, language: .enUS))
            }
        }

        switch phase {
        case .departure:
            if let service, let rawDestination {
                out.append(.phrase(.enWelcomeAboard))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .enUS))
                out.append(clausePause)
                out.append(.phrase(.enBoundFor))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .enUS))
            } else if let service {
                out.append(.phrase(.enWelcomeAboard))
                out.append(prefixPause)
                out.append(.spokenText(service, language: .enUS))
            } else if let rawDestination {
                out.append(.phrase(.enThisTrainBoundFor))
                out.append(prefixPause)
                out.append(stationSegment(rawDestination, language: .enUS))
            }

            if !out.isEmpty {
                out.append(clausePause)
            }
            if isTerminus {
                out.append(.phrase(.enNextIs))
                out.append(prefixPause)
                out.append(stationSegment(rawStation, language: .enUS))
                out.append(prefixPause)
                out.append(.phrase(.enTerminalStation))
            } else {
                out.append(.phrase(.enNext))
                out.append(prefixPause)
                out.append(stationSegment(rawStation, language: .enUS))
            }

            if !transferLines.isEmpty {
                out.append(clausePause)
                appendEnglishTransferLines()
            } else if hasRealTransfer {
                out.append(clausePause)
                out.append(.phrase(.enTransferStation))
            }

        case .approaching:
            out.append(.phrase(.enApproaching))
            out.append(prefixPause)
            out.append(stationSegment(rawStation, language: .enUS))
            if isTerminus {
                out.append(prefixPause)
                out.append(.phrase(.enTerminalStation))
                out.append(clausePause)
                out.append(.phrase(.enThankYou))
                out.append(clausePause)
                out.append(.phrase(.enBelongings))
            } else if !transferLines.isEmpty {
                out.append(clausePause)
                appendEnglishTransferLines()
            } else if hasRealTransfer {
                out.append(clausePause)
                out.append(.phrase(.enTransferHere))
            } else {
                out.append(clausePause)
                out.append(.phrase(.enPrepareExit))
            }
        }
        return out
    }
}

/// Stateful per-session deduplicator wrapping ``CabAnnouncer/evaluate(following:in:view:language:enabled:drivenProgress:)``
/// so consecutive frames never repeat or spam the same `(trainID, cycle, stopIndex, phase)`
/// of one run.
public struct CabAnnouncerPlanner: Equatable, Sendable {
    private var announcedKeys: Set<CabAnnouncement.Key> = []
    private var activeTrainID: TrainID?
    /// When the run under way leaves its first stop. Every run of a real line
    /// is a timetable of its own that starts at stop 0 of cycle 0 again, so
    /// its keys are those of the run before it (decision 2412).
    private var activeRunStart: GameTime?

    public init() {}

    /// Clears deduplication history (e.g., when unfollowing or leaving a game).
    public mutating func reset() {
        announcedKeys.removeAll(keepingCapacity: false)
        activeTrainID = nil
        activeRunStart = nil
    }

    /// Evaluates the current train state and returns a new ``CabAnnouncement``
    /// only if its `(trainID, cycle, stopIndex, phase)` has not already been spoken in this run.
    public mutating func nextAnnouncement(
        following train: Train?,
        in world: GameWorld,
        view: Map3DFollow.View?,
        language: DisplayLanguage,
        enabled: Bool = true,
        drivenProgress: (coveredMetres: Double, remainingMetres: Double)? = nil,
        compact: Bool? = nil
    ) -> CabAnnouncement? {
        let runStart = train?.timetable.first?.departure
        if train?.id != activeTrainID || runStart != activeRunStart {
            activeTrainID = train?.id
            activeRunStart = runStart
            announcedKeys.removeAll(keepingCapacity: true)
        }
        guard let announcement = CabAnnouncer.evaluate(
            following: train,
            in: world,
            view: view,
            language: language,
            enabled: enabled,
            drivenProgress: drivenProgress,
            compact: compact
        ) else {
            return nil
        }
        guard announcedKeys.insert(announcement.key).inserted else {
            return nil
        }
        // Keep history bounded on very long continuous rides.
        if announcedKeys.count > 32 {
            announcedKeys = [announcement.key]
        }
        return announcement
    }
}
