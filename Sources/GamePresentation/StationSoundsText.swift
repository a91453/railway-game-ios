import GameCore

// Decision 866: the station panel's sounds, the arrival chime and the
// departure melody the player picks for a station (decision 219, stage 2).
// GameCore keeps the choice (`Station.chime`, `Station.departureMelody`);
// what it is called, what "automatic" plays and the panel's commands are
// here so a Linux test can hold them.

extension StationChime {
    /// Its name on the panel.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .local: language.text("Small station bell", "小站鈴")
        case .metro: language.text("Interchange bell", "轉乘站鈴")
        case .tourist: language.text("Sightseeing chime", "觀光站鈴")
        }
    }
}

extension DepartureMelody {
    /// Its name on the panel.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .a: language.text("Melody 1", "旋律一")
        case .b: language.text("Melody 2", "旋律二")
        case .c: language.text("Melody 3", "旋律三")
        case .d: language.text("Melody 4", "旋律四")
        case .e: language.text("Melody 5", "旋律五")
        case .f: language.text("Melody 6", "旋律六")
        }
    }
}

/// Decision 866: the station panel's sounds row, for one station: what the
/// player set it to play, and what it plays when set to neither.
public struct StationSoundsChoice: Hashable, Sendable {
    /// The chime the player set, `nil` for automatic.
    public var chime: StationChime?
    /// The melody the player set, `nil` for each line's own.
    public var departureMelody: DepartureMelody?
    /// The chime the station rings when set to automatic.
    public var automaticChime: StationChime
    /// Decision 883: the melody the player wrote that it plays, `nil` for
    /// none.
    public var playerMelody: PlayerMelodyID?
    /// Decision 883: the melodies the player wrote, which the picker lists
    /// after the official ones.
    public var playerMelodies: [PlayerMelody]

    /// The row of station `id` in `world`, or `nil` for a depot (no train
    /// calls there in service) or a station that does not exist.
    public init?(of id: StationID, in world: GameWorld) {
        guard let station = world.station(id: id), !station.isDepot else { return nil }
        chime = station.chime
        departureMelody = station.departureMelody
        automaticChime = StationChime.automatic(id, in: world)
        playerMelody = station.playerMelody
        playerMelodies = world.playerMelodies
    }

    /// The chime picker's choice for `chime`: automatic says what it rings.
    public func chimeTitle(_ chime: StationChime?, in language: DisplayLanguage) -> String {
        guard let chime else {
            return language.text("Automatic (\(automaticChime.title(in: language)))", "自動（\(automaticChime.title(in: language))）")
        }
        return chime.title(in: language)
    }

    /// The melody picker's choice for `melody`.
    public static func melodyTitle(_ melody: DepartureMelody?, in language: DisplayLanguage) -> String {
        melody?.title(in: language) ?? language.text("Each line's own", "依路線")
    }

    /// What the row does for the player.
    public static func note(in language: DisplayLanguage) -> String {
        language.text(
            "The bell rings as trains arrive; the melody plays as the doors close on a train you are watching, at 60× or slower. Picking one plays it once, and the play buttons play it again.",
            "到站鈴在列車進站時響；發車旋律在你看著的列車關門時響（60 倍速以下）。選好會先播一次，按右邊的播放鈕可以再聽。"
        ) + " " + quietPhoneNote(in: language)
    }

    /// Decision 883 (later): why a sound the player asked for may not be
    /// heard. The third note: a preview follows the silent switch again,
    /// as every sound of the game does.
    public static func quietPhoneNote(in language: DisplayLanguage) -> String {
        language.text(
            "If you hear nothing, turn off silent mode and turn the volume up.",
            "聽不到時，請關掉手機的靜音模式並調高音量。"
        )
    }
}

extension GameSession {
    /// Decision 866: the selected station's sounds row, or `nil` when no
    /// station or a depot is selected.
    public var selectedStationSounds: StationSoundsChoice? {
        selectedStationID.flatMap { StationSoundsChoice(of: $0, in: world) }
    }

    /// Decision 866: sets the selected station's arrival chime, `nil` for
    /// automatic, through `GameWorld.setStationChime(_:to:)`, and plays the
    /// chime it rings now once.
    public func setSelectedStationChime(_ chime: StationChime?) {
        guard let station = selectedStation else { return }
        let done = perform(.setStationChime(station.id, chime)) { _, _, after in
            let rung = StationChime.of(station.id, in: after)
            return chime == nil
                ? language.text("\(station.name) rings its own bell again: \(rung.title(in: .english)).",
                                "\(station.name) 的到站鈴改回自動：\(rung.title(in: .traditionalChinese))。")
                : language.text("\(station.name) now rings the \(rung.title(in: .english)).",
                                "\(station.name) 的到站鈴改為\(rung.title(in: .traditionalChinese))。")
        }
        if done != nil { previewSelectedStationChime() }
    }

    /// Decision 866: sets the selected station's departure melody, `nil`
    /// for each line's own, through
    /// `GameWorld.setStationDepartureMelody(_:to:)`, and plays the melody
    /// once (for each line's own, what the first line calling there plays
    /// at this station, decision 868).
    public func setSelectedStationDepartureMelody(_ melody: DepartureMelody?) {
        guard let station = selectedStation else { return }
        let done = perform(.setStationDepartureMelody(station.id, melody)) { _, _, _ in
            guard let melody else {
                return language.text("\(station.name) plays each line's own melody again.", "\(station.name) 的發車旋律改回依路線。")
            }
            return language.text("\(station.name) now plays \(melody.title(in: .english)) as doors close.",
                                 "\(station.name) 的發車旋律改為\(melody.title(in: .traditionalChinese))。")
        }
        if done != nil { previewSelectedStationMelody() }
    }

    /// Decision 883 (later): plays `cue` because the player asked to hear it.
    func preview(_ cue: SoundCue) {
        (previewSound ?? playSound)?(cue)
    }

    /// Decision 883 (later): rings the selected station's arrival bell once, the
    /// one set or the automatic one.
    public func previewSelectedStationChime() {
        guard let station = selectedStation, !station.isDepot else { return }
        preview(.arrival(watched: true, chime: StationChime.of(station.id, in: world)))
    }

    /// Decision 883 (later): plays the selected station's departure melody once:
    /// the one the player wrote or picked, or else what the first line
    /// calling there plays at this station (decision 868), melody 1 where
    /// no line calls yet.
    public func previewSelectedStationMelody() {
        guard let station = selectedStation, !station.isDepot else { return }
        preview(selectedStationMelodyCue(station))
    }

    private func selectedStationMelodyCue(_ station: Station) -> SoundCue {
        if let melody = station.playerMelody.flatMap({ world.playerMelody(id: $0) }) { return .playerDeparture(melody.notes) }
        if let melody = station.departureMelody { return .departure(melody) }
        guard let line = world.lines.first(where: { !$0.isFreight && $0.stops.contains(station.id) }) else {
            return .departure(.a)
        }
        let direction = line.direction(at: station.id)
        if let assigned = line.departureMelody(for: direction) {
            switch assigned {
            case .player(let id):
                if let melody = world.playerMelody(id: id) { return .playerDeparture(melody.notes) }
            case .official(let official):
                return .departure(official)
            }
        }
        return .departure(DepartureMelody.of(lineNamed: line.name, atStationNamed: station.name))
    }
}

/// Decision 883: what the station panel's melody picker can pick: each
/// line's own, one of the official melodies, or one the player wrote.
public enum StationMelodyPick: Hashable, Sendable {
    case lines
    case official(DepartureMelody)
    case player(PlayerMelodyID)
}

extension StationSoundsChoice {
    /// Decision 883: the picker's pick now.
    public var melodyPick: StationMelodyPick {
        if let playerMelody { return .player(playerMelody) }
        return departureMelody.map(StationMelodyPick.official) ?? .lines
    }

    /// Decision 883: the picker's choices, in order: each line's own, the
    /// official melodies, then the player's.
    public var melodyPicks: [StationMelodyPick] {
        [.lines] + DepartureMelody.allCases.map(StationMelodyPick.official) + playerMelodies.map { .player($0.id) }
    }

    /// Decision 883: a choice's name on the picker.
    public func melodyTitle(_ pick: StationMelodyPick, in language: DisplayLanguage) -> String {
        switch pick {
        case .lines: Self.melodyTitle(nil, in: language)
        case .official(let melody): Self.melodyTitle(melody, in: language)
        case .player(let id): playerMelodies.first { $0.id == id }?.name ?? ""
        }
    }
}

extension GameSession {
    /// Decision 883: sets the selected station's melody to `pick`, and
    /// plays it once.
    public func setSelectedStationMelody(_ pick: StationMelodyPick) {
        switch pick {
        case .lines: setSelectedStationDepartureMelody(nil)
        case .official(let melody): setSelectedStationDepartureMelody(melody)
        case .player(let id): setSelectedStationPlayerMelody(id)
        }
    }
}

/// Decision 1195: what a line's outbound or inbound departure melody picker
/// can select: automatic (the line's hashed pair), one of the official six,
/// or a player-authored melody.
public enum LineMelodyPick: Hashable, Sendable {
    case automatic
    case official(DepartureMelody)
    case player(PlayerMelodyID)

    public init(_ assigned: AssignedDepartureMelody?) {
        switch assigned {
        case nil: self = .automatic
        case .official(let melody): self = .official(melody)
        case .player(let id): self = .player(id)
        }
    }

    public var assigned: AssignedDepartureMelody? {
        switch self {
        case .automatic: nil
        case .official(let melody): .official(melody)
        case .player(let id): .player(id)
        }
    }
}

/// Decision 1195: the line panel's and Sound Hub's dual outbound/inbound
/// departure melody state for one passenger line.
public struct LineSoundsChoice: Hashable, Sendable {
    public let lineID: LineID
    public let lineName: String
    public let isRing: Bool
    public let firstStopName: String
    public let lastStopName: String
    public let automaticBase: DepartureMelody
    public let outbound: AssignedDepartureMelody?
    public let inbound: AssignedDepartureMelody?
    public let playerMelodies: [PlayerMelody]

    public init?(of id: LineID, in world: GameWorld) {
        guard let line = world.line(id: id) else { return nil }
        lineID = line.id
        lineName = line.name
        isRing = line.isRing
        firstStopName = line.stops.first.flatMap { world.station(id: $0)?.name } ?? ""
        lastStopName = line.stops.last.flatMap { world.station(id: $0)?.name } ?? ""
        automaticBase = DepartureMelody.of(lineNamed: line.name)
        outbound = line.outboundMelody
        inbound = line.inboundMelody
        playerMelodies = world.playerMelodies
    }

    public var outboundPick: LineMelodyPick { LineMelodyPick(outbound) }
    public var inboundPick: LineMelodyPick { LineMelodyPick(inbound) }

    public func pick(for direction: LineDirection) -> LineMelodyPick {
        switch direction {
        case .outbound: outboundPick
        case .inbound: inboundPick
        }
    }

    /// All picker choices in order: automatic, official A–F, then player melodies.
    public var picks: [LineMelodyPick] {
        [.automatic] + DepartureMelody.allCases.map(LineMelodyPick.official) + playerMelodies.map { .player($0.id) }
    }

    /// Localized direction heading (using terminal names or inner/outer ring).
    public func directionTitle(_ direction: LineDirection, in language: DisplayLanguage) -> String {
        if isRing {
            return switch direction {
            case .outbound: language.text("Inner ring (stop order)", "內環（順著站序）")
            case .inbound: language.text("Outer ring (reverse)", "外環（逆著站序）")
            }
        }
        return switch direction {
        case .outbound:
            lastStopName.isEmpty
                ? language.text("Outbound", "去程")
                : language.text("Outbound (To \(lastStopName))", "去程（往 \(lastStopName)）")
        case .inbound:
            firstStopName.isEmpty
                ? language.text("Inbound", "返程")
                : language.text("Inbound (To \(firstStopName))", "返程（往 \(firstStopName)）")
        }
    }

    /// Picker label for `pick`.
    public func title(for pick: LineMelodyPick, in language: DisplayLanguage) -> String {
        switch pick {
        case .automatic:
            let base = automaticBase.title(in: language)
            let pair = automaticBase.companion.title(in: language)
            return language.text("Automatic (\(base) / \(pair))", "自動（\(base)／\(pair)）")
        case .official(let melody):
            return melody.title(in: language)
        case .player(let id):
            return playerMelodies.first { $0.id == id }?.name ?? ""
        }
    }

    /// SoundCue that plays when previewing `direction` of this line.
    public func previewCue(for direction: LineDirection) -> SoundCue {
        switch pick(for: direction) {
        case .automatic:
            return .departure(direction == .outbound ? automaticBase : automaticBase.companion)
        case .official(let melody):
            return .departure(melody)
        case .player(let id):
            if let notes = playerMelodies.first(where: { $0.id == id })?.notes {
                return .playerDeparture(notes)
            }
            return .departure(automaticBase)
        }
    }

    /// Explanatory section title and footer note.
    public static func sectionTitle(in language: DisplayLanguage) -> String {
        language.text("Departure Melodies", "發車旋律")
    }

    public static func note(in language: DisplayLanguage) -> String {
        language.text(
            "Sets outbound and inbound melodies for this line; station overrides take priority.",
            "設定這條路線的去程與返程發車旋律；車站個別設定會優先於路線。"
        )
    }
}

extension GameSession {
    /// Decision 1195: the sounds configuration for `lineID`, or `nil` if unknown.
    public func lineSoundsChoice(for lineID: LineID) -> LineSoundsChoice? {
        LineSoundsChoice(of: lineID, in: world)
    }

    /// Decision 1195: sets `lineID`'s outbound or inbound departure melody,
    /// and plays it once when applied.
    public func setLineDepartureMelody(_ lineID: LineID, direction: LineDirection, to pick: LineMelodyPick) {
        guard let line = world.line(id: lineID) else { return }
        let choiceBefore = LineSoundsChoice(of: lineID, in: world)
        let dirName = choiceBefore?.directionTitle(direction, in: language) ?? ""
        let done = perform(.setLineDepartureMelody(lineID, direction: direction, melody: pick.assigned)) { _, _, after in
            let choiceAfter = LineSoundsChoice(of: lineID, in: after)
            let melodyName = choiceAfter?.title(for: pick, in: language) ?? ""
            return language.text(
                "\(line.name) \(dirName) melody: \(melodyName).",
                "\(line.name) \(dirName)發車旋律改為\(melodyName)。"
            )
        }
        if done != nil {
            previewLineMelody(lineID, direction: direction)
        }
    }

    /// Decision 1195: previews `lineID`'s melody in `direction`.
    public func previewLineMelody(_ lineID: LineID, direction: LineDirection) {
        guard let choice = LineSoundsChoice(of: lineID, in: world) else { return }
        preview(choice.previewCue(for: direction))
    }

    /// Decision 1195: plays a 1-bar cabin announcement chime preview.
    public func previewCabChime(_ notes: [MelodyNote]) {
        guard CabChime.isValid(notes) else { return }
        preview(.cabChime(notes))
    }

    /// Decision 1195: plays an official 1-bar cabin announcement chime preset.
    public func previewCabChime(_ preset: CabChimePreset) {
        preview(.cabChime(preset.notes))
    }
}
