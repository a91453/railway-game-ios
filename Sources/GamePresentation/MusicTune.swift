import Foundation

// Decision 815: the game's music has two tunes. The theme plays all year;
// from 1 December to 6 January, the winter event's days by the device's
// own date (`WinterEvent`), the winter tune, an arrangement of Jingle
// Bells (public domain) arranged in tools/audio, takes turns
// with the theme: the winter tune once, the theme once, and again, so a
// tune everyone knows is not heard round and round for 37 days. The music
// switch, the three volumes and the follow duck act on whichever plays.
// Decision 815's later note: a turn plays the tune's file made to be
// played once, which starts from silence and rings out at its end, and
// the next turn follows a short rest (``MusicTurnChange``), as a record
// changes songs; the two never overlap, since they differ in metre and
// tempo. The theme's seamless loop plays outside the event.

/// Which tune the game's music plays.
public enum MusicTune: String, CaseIterable, Sendable {
    /// The game's own theme (decision 79).
    case theme
    /// The winter tune, during the winter event (decision 815).
    case winter

    /// The tune the music starts with on `date`: the winter one while the
    /// winter event is on, the theme otherwise.
    public static func playing(at date: Date, calendar: Calendar = WinterEvent.calendar()) -> MusicTune {
        WinterEvent.isOn(at: date, calendar: calendar) ? .winter : .theme
    }

    /// What the music plays when it starts or the app comes back to the
    /// foreground on `date`, `current` having played before (`nil`: none
    /// yet). Outside the winter event the theme loops. During it the two
    /// tunes take turns, each played once: a turn already under way goes
    /// on, and the theme looping from before the event gives way to the
    /// winter tune at once.
    public static func play(at date: Date, continuing current: MusicPlay?, calendar: Calendar = WinterEvent.calendar()) -> MusicPlay {
        let tune = playing(at: date, calendar: calendar)
        guard tune == .winter else { return MusicPlay(tune: .theme, loops: true) }
        if let current, !current.loops { return current }
        return MusicPlay(tune: .winter, loops: false)
    }

    /// What follows `finished` when it has played to its end on `date`
    /// (only a turn that does not loop ends): the other tune while the
    /// winter event is on, the theme looping once it is over.
    public static func play(after finished: MusicTune, at date: Date, calendar: Calendar = WinterEvent.calendar()) -> MusicPlay {
        guard playing(at: date, calendar: calendar) == .winter else { return MusicPlay(tune: .theme, loops: true) }
        return MusicPlay(tune: finished == .winter ? .theme : .winter, loops: false)
    }
}

/// Decision 1775: a bundled music recording with an explicit seamless-loop
/// flag so playback never infers looping behaviour from its file extension.
public struct MusicTrack: Hashable, Sendable {
    public let name: String
    public let fileExtension: String
    /// Made to loop with no seam (the tools cut it so); played with `numberOfLoops = -1`.
    public let loopsSeamlessly: Bool

    public init(name: String, fileExtension: String, loopsSeamlessly: Bool) {
        self.name = name
        self.fileExtension = fileExtension
        self.loopsSeamlessly = loopsSeamlessly
    }
}

/// What the game's music plays (decision 815): a tune, and whether it
/// loops on its own or, played once, gives way to the next
/// (``MusicTune/play(after:at:calendar:)``).
public struct MusicPlay: Equatable, Sendable {
    public var tune: MusicTune
    public var loops: Bool

    public init(tune: MusicTune, loops: Bool) {
        self.tune = tune
        self.loops = loops
    }

    /// The bundled track it plays (`Resources/Audio/`): the theme's
    /// seamless loop, or a tune's recording made to be played once (ringing
    /// out at its end). The winter tune is only ever played once.
    public var track: MusicTrack {
        switch (tune, loops) {
        case (.theme, true): MusicTrack(name: "music-loop", fileExtension: "caf", loopsSeamlessly: true)
        case (.theme, false): MusicTrack(name: "music-theme", fileExtension: "m4a", loopsSeamlessly: false)
        case (.winter, _): MusicTrack(name: "music-winter", fileExtension: "m4a", loopsSeamlessly: false)
        }
    }

    /// The bundled file it plays (`Resources/Audio/`), kept as a tuple for
    /// callers that only need the bundle lookup key.
    public var resource: (name: String, extension: String) {
        let track = self.track
        return (track.name, track.fileExtension)
    }

    /// Whether `track` should loop seamlessly when played for this slot: only
    /// when both the slot loops and `track` itself was authored to loop
    /// without a seam.
    public func loopsSeamlessly(playing track: MusicTrack) -> Bool {
        loops && track.loopsSeamlessly
    }
}

/// Decision 815's later note: how one turn of the music gives way to the
/// next. A turn's file rings out at its end on its own (the tools make
/// it so), so nothing fades: the music rests ``rest`` seconds and the next
/// turn starts from its first note.
public enum MusicTurnChange {
    public static let rest: Double = 1.5
}
