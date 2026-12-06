import Foundation
import GameCore

/// Decision 1195: official 1-bar (3/4, 150 bpm, C major C5–C7) cabin
/// announcement chime presets following `music-lessons.md`: bright C6-focused
/// solo piano without low-frequency boxiness, harsh high-register overuse, or
/// minor-second dissonance, designed to precede native TTS announcements.
public enum CabChimePreset: String, CaseIterable, Codable, Hashable, Sendable {
    /// Rising I–IV–I3rd gesture (`G5 – C6 – F6 – E6`) for departures.
    case departure
    /// Theme-inspired descending phrase (`F6 – E6 – D6 – C6`) for approaching stops.
    case approaching
    /// Calm three-beat cadence (`E6 – D6 – C6`) for terminal arrivals.
    case terminus

    /// One-bar score notes in C major within `0..<CabChime.barTicks`.
    public var notes: [MelodyNote] {
        switch self {
        case .departure:
            [
                MelodyNote(pitch: 79, start: 0, length: 480),
                MelodyNote(pitch: 84, start: 480, length: 480),
                MelodyNote(pitch: 89, start: 960, length: 960),
                MelodyNote(pitch: 88, start: 1_920, length: 960),
            ]
        case .approaching:
            [
                MelodyNote(pitch: 89, start: 0, length: 480),
                MelodyNote(pitch: 88, start: 480, length: 480),
                MelodyNote(pitch: 86, start: 960, length: 960),
                MelodyNote(pitch: 84, start: 1_920, length: 960),
            ]
        case .terminus:
            [
                MelodyNote(pitch: 88, start: 0, length: 960),
                MelodyNote(pitch: 86, start: 960, length: 960),
                MelodyNote(pitch: 84, start: 1_920, length: 960),
            ]
        }
    }

    /// Preset title for pickers and previews.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .departure: language.text("Departure chime", "啟程提示音")
        case .approaching: language.text("Approaching chime", "進站提示音")
        case .terminus: language.text("Terminus chime", "終點站提示音")
        }
    }

    /// Short description of the musical feel.
    public func subtitle(in language: DisplayLanguage) -> String {
        switch self {
        case .departure: language.text("Warm rising four-note cue", "明亮上行四音，適合發車廣播")
        case .approaching: language.text("Gentle falling motif to C6", "柔和下行收束，適合進站廣播")
        case .terminus: language.text("Calm three-beat cadence", "沉穩三拍收尾，適合終點站")
        }
    }
}

/// Decision 1195: player's chosen 1-bar cabin announcement chime, persisted
/// on device alongside ``CabAnnouncerMode``.
public enum CabChimeSelection: Hashable, Sendable, Codable {
    /// Uses `.departure` after departure and `.approaching` / `.terminus` before arrival.
    case automatic
    /// Locks every cabin announcement to one official 1-bar preset.
    case official(CabChimePreset)
    /// Uses a player-authored or bar-1-adopted 1-bar chime (`name` shown in UI).
    case custom([MelodyNote], name: String?)
    /// Speaks cabin announcements immediately without a chime.
    case off

    /// Human-readable label for the workshop and settings.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .automatic:
            language.text("Automatic (Departure & Arrival)", "自動（依發車／進站切換）")
        case .official(let preset):
            preset.title(in: language)
        case .custom(_, let name):
            if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
                language.text("Custom: \(name)", "自訂：\(name)")
            } else {
                language.text("Custom 1-bar chime", "自訂 1 小節提示音")
            }
        case .off:
            language.text("Off (Voice only)", "關閉（僅播語音）")
        }
    }

    /// The 1-bar notes to sound before `phase`, or `nil` when chime is off.
    public func notes(for phase: CabAnnouncement.Phase, isTerminus: Bool) -> [MelodyNote]? {
        switch self {
        case .automatic:
            switch phase {
            case .departure: return CabChimePreset.departure.notes
            case .approaching: return (isTerminus ? CabChimePreset.terminus : .approaching).notes
            }
        case .official(let preset):
            return preset.notes
        case .custom(let notes, _):
            return CabChime.isValid(notes) ? notes : CabChimePreset.departure.notes
        case .off:
            return nil
        }
    }
}

/// Decision 1195: validation, persistence, and bar-1 extraction helpers for
/// 1-bar cabin announcement chimes.
public enum CabChime: Sendable {
    /// Device preference key (`UserDefaults`).
    public static let storageKey = "audio.cabChime"
    /// Duration of one 3/4 bar in score ticks (`2_880` ticks = 1.2 s at 150 bpm).
    public static let barTicks = PlayerMelodySynth.chimeLength
    /// Maximum notes allowed inside a 1-bar cabin chime.
    public static let maximumNotes = 32
    /// Delay (seconds) from chime onset before TTS speaks, matching one 1.2 s
    /// 3/4 bar at 150 bpm so the voice enters cleanly as the last note rings out.
    public static let speechLeadInSeconds: Double = 1.25

    /// Whether `notes` form a valid 1-bar cabin chime: 1 to ``maximumNotes``
    /// notes in ``PlayerMelody/pitches`` (C5–C7), on ``PlayerMelody/step``s
    /// inside `0..<barTicks`, ordered by `(start, pitch)` with no duplicate.
    public static func isValid(_ notes: [MelodyNote]) -> Bool {
        guard (1...maximumNotes).contains(notes.count) else { return false }
        for (index, note) in notes.enumerated() {
            guard PlayerMelody.pitches.contains(note.pitch),
                  note.start >= 0,
                  note.length >= PlayerMelody.step,
                  note.start % PlayerMelody.step == 0,
                  note.length % PlayerMelody.step == 0,
                  note.length <= barTicks - note.start
            else { return false }
            if index > 0 {
                let prev = notes[index - 1]
                guard (prev.start, prev.pitch) < (note.start, note.pitch) else { return false }
            }
        }
        return true
    }

    /// Extracts the first bar (`0..<barTicks`) of a 4-bar melody, clamping
    /// notes that ring past bar 1, or returns `nil` if bar 1 has no notes.
    public static func firstBar(of notes: [MelodyNote]) -> [MelodyNote]? {
        var barNotes: [MelodyNote] = []
        for note in notes where note.start >= 0 && note.start < barTicks {
            let clampedLength = min(note.length, barTicks - note.start)
            guard clampedLength >= PlayerMelody.step else { continue }
            barNotes.append(MelodyNote(pitch: note.pitch, start: note.start, length: clampedLength))
            if barNotes.count == maximumNotes { break }
        }
        barNotes.sort { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
        return isValid(barNotes) ? barNotes : nil
    }

    /// Encodes `selection` for `UserDefaults` storage.
    public static func encode(_ selection: CabChimeSelection) -> Data? {
        try? JSONEncoder().encode(selection)
    }

    /// Decodes a stored ``CabChimeSelection``, falling back to `.automatic`
    /// if missing or invalid (including invalid custom note payloads).
    public static func decode(from data: Data?) -> CabChimeSelection {
        guard let data, let decoded = try? JSONDecoder().decode(CabChimeSelection.self, from: data) else {
            return .automatic
        }
        if case .custom(let notes, _) = decoded, !isValid(notes) {
            return .automatic
        }
        return decoded
    }

    /// Reads the stored selection using `stored` (`UserDefaults.object(forKey:)`).
    public static func load(stored: (String) -> Any?) -> CabChimeSelection {
        decode(from: stored(storageKey) as? Data)
    }

    /// Persists `selection` into `defaults`.
    public static func save(_ selection: CabChimeSelection, to defaults: UserDefaults = .standard) {
        if let data = encode(selection) {
            defaults.set(data, forKey: storageKey)
        }
    }

    /// Title of the cabin chime control in the Sound Hub and Settings.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Cab Announcement Chime", "車內廣播提示音")
    }

    /// Explanatory note shown in the workshop's Cab Chime section.
    public static func note(in language: DisplayLanguage) -> String {
        language.text(
            "A crisp 1-bar piano chime plays before each cab announcement while following or driving a passenger train at 10× or slower. Follows Sound Effects and stops immediately if muted, paused, unfollowed, or sped up.",
            "在跟車或手駕客運列車（10 倍速以下）播報車內廣播前，先輕響 1 小節鋼琴提示音。跟隨音效開關與其他音效音量，靜音、暫停、取消跟車或切快轉都會立即停止。"
        ) + " " + StationSoundsChoice.quietPhoneNote(in: language)
    }
}

/// Decision 1195: a 1-bar piano roll draft (`columns = 6`, eighth-note grid in
/// 3/4) for customizing the cabin announcement chime in the Melody Workshop.
public struct CabChimeDraft: Hashable, Sendable {
    public static let columns = CabChime.barTicks / MelodyDraft.column // 6 columns

    public var name: String
    public private(set) var notes: [MelodyNote]
    public var length: MelodyDraft.NoteLength = .quarter

    public init(from selection: CabChimeSelection, in language: DisplayLanguage) {
        switch selection {
        case .custom(let notes, let customName) where CabChime.isValid(notes):
            self.name = customName ?? language.text("My cab chime", "我的廣播提示音")
            self.notes = notes
        case .official(let preset):
            self.name = preset.title(in: language)
            self.notes = preset.notes
        case .automatic, .off, .custom:
            self.name = language.text("My cab chime", "我的廣播提示音")
            self.notes = CabChimePreset.departure.notes
        }
    }

    public init(name: String, notes: [MelodyNote]) {
        self.name = name
        self.notes = notes
    }

    public func sounds(row: Int, column: Int) -> Bool {
        noteIndex(row: row, column: column) != nil
    }

    public func starts(row: Int, column: Int) -> Bool {
        guard MelodyDraft.rows.indices.contains(row) else { return false }
        return notes.contains { $0.pitch == MelodyDraft.rows[row] && $0.start == column * MelodyDraft.column }
    }

    private func noteIndex(row: Int, column: Int) -> Int? {
        guard MelodyDraft.rows.indices.contains(row) else { return nil }
        let pitch = MelodyDraft.rows[row]
        let tick = column * MelodyDraft.column
        return notes.firstIndex { $0.pitch == pitch && $0.start <= tick && tick < $0.start + $0.length }
    }

    public mutating func tap(row: Int, column: Int) {
        guard MelodyDraft.rows.indices.contains(row), (0..<Self.columns).contains(column) else { return }
        if let existing = noteIndex(row: row, column: column) {
            notes.remove(at: existing)
            return
        }
        let pitch = MelodyDraft.rows[row]
        let start = column * MelodyDraft.column
        let span = min(length.rawValue * MelodyDraft.column, CabChime.barTicks - start)
        notes.removeAll { $0.pitch == pitch && $0.start < start + span && start < $0.start + $0.length }
        guard notes.count < CabChime.maximumNotes else { return }
        notes.append(MelodyNote(pitch: pitch, start: start, length: span))
        notes.sort { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }

    public mutating func start(from preset: CabChimePreset) {
        notes = preset.notes
    }

    @discardableResult
    public mutating func start(fromFirstBarOf melody: PlayerMelody) -> Bool {
        guard let bar = CabChime.firstBar(of: melody.notes) else { return false }
        notes = bar
        name = melody.name
        return true
    }

    public mutating func clear() {
        notes = []
    }

    public var canSave: Bool {
        CabChime.isValid(notes)
    }
}
