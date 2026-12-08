import Foundation
import GameCore

/// Decision 883 & 1195: plays a melody the player wrote (``PlayerMelody``)
/// or a 1-bar cabin announcement chime on the music's sampled piano, as the
/// official departure melodies are (decision 853: 150 bpm, 3/4; four bars
/// with 3.0 s tail = 7.8 s for departure, or one bar with 0.6 s tail = 1.8 s
/// for cabin chimes), made on the device from a few recorded notes
/// (`melody-piano-<root>.wav`, `tools/audio/make_game_audio.py`), with no
/// audio framework: each note is the nearest recording, played faster or
/// slower to its pitch, its key let go a beat after it ends at the
/// earliest (as the official melodies' pedal holds it), the whole through
/// a small room (Freeverb's algorithm, public domain) and levelled to
/// sound as loud as the official melodies (`peak = 0.85`). The app plays the
/// result (``wav(_:)``) as it plays a sound file. Pure and deterministic, so
/// a Linux test can hold it.
public struct PlayerMelodySynth: Sendable {
    /// Decision 1243 (PR-A3): device-side shared instrument timbre for
    /// player departure melodies and 1-bar cab chimes. Stored only in
    /// `UserDefaults` (never in `GameCore` saves).
    public enum Timbre: String, CaseIterable, Hashable, Sendable {
        case piano
        case stationBell
        case feltPiano
        case clockwork

        public static let storageKey = "audio.melodyTimbre"
        public static let defaultTimbre: Timbre = .piano

        public static func load(stored: (String) -> Any? = { UserDefaults.standard.object(forKey: $0) }) -> Timbre {
            guard let raw = stored(storageKey) as? String, let timbre = Timbre(rawValue: raw) else {
                return defaultTimbre
            }
            return timbre
        }

        public static func save(_ timbre: Timbre, to defaults: UserDefaults = .standard) {
            defaults.set(timbre.rawValue, forKey: storageKey)
        }

        public func sampleName(_ root: Int) -> String {
            switch self {
            case .piano: "melody-piano-\(root)"
            case .stationBell, .clockwork: "melody-bell-\(root)"
            case .feltPiano: "melody-felt-\(root)"
            }
        }

        public var relayClickName: String? {
            self == .clockwork ? "melody-clockwork-click" : nil
        }

        public var relayClickGain: Float {
            self == .clockwork ? 0.52 : 0
        }

        public var activeDecaySeconds: Double? {
            self == .clockwork ? 0.24 : nil
        }

        public var highPassAlpha: Double? {
            self == .clockwork ? 0.86 : nil
        }

        public var highPassMakeupGain: Float {
            self == .clockwork ? 1.15 : 1.0
        }

        public var damping: Double {
            switch self {
            case .piano, .stationBell: PlayerMelodySynth.damping
            case .feltPiano: 0.14
            case .clockwork: 0.045
            }
        }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .piano: language.text("Grand Piano", "平台鋼琴")
            case .stationBell: language.text("Station Bell", "車站鐘琴")
            case .feltPiano: language.text("Felt Piano", "毛氈鋼琴")
            case .clockwork: language.text("Clockwork Chime", "發條機械鐘")
            }
        }

        public func subtitle(in language: DisplayLanguage) -> String {
            switch self {
            case .piano: language.text("Warm, clear station piano", "清亮溫潤的標準車站鋼琴")
            case .stationBell: language.text("Crisp metallic concourse bell", "清脆明亮的金屬車站鐘聲")
            case .feltPiano: language.text("Soft, intimate felt hammers for night runs", "柔和溫暖的毛氈琴槌，適合夜景與慢車")
            case .clockwork: language.text("Mechanical relay click with brisk bell decay", "帶機械繼電器擊響與短促收尾的復古鐘琴")
            }
        }

        public static func settingTitle(in language: DisplayLanguage) -> String {
            language.text("Melody Timbre", "旋律音色")
        }

        public static func footerNote(in language: DisplayLanguage) -> String {
            language.text(
                "Choose the instrument voice used for your custom melodies and 1-bar cab chimes on this device.",
                "選擇這台裝置合成自訂發車旋律與 1 小節廣播提示音的樂器音色。"
            )
        }
    }

    /// Whether the synth renders a full 4-bar departure melody (7.8 s) or a
    /// crisp 1-bar cabin announcement chime (1.8 s).
    public enum RenderLength: Hashable, Sendable {
        /// Four bars of 3/4 at 150 bpm (4.8 s) + 3.0 s ring-out = 7.8 s.
        case departure
        /// One bar of 3/4 at 150 bpm (1.2 s) + 0.6 s short tail = 1.8 s.
        case chime

        var musicalTicks: Int {
            switch self {
            case .departure: PlayerMelody.length
            case .chime: PlayerMelodySynth.chimeLength
            }
        }

        var tailSeconds: Double {
            switch self {
            case .departure: PlayerMelodySynth.tail
            case .chime: PlayerMelodySynth.chimeTail
            }
        }

        var fadeSeconds: Double {
            switch self {
            case .departure: PlayerMelodySynth.fade
            case .chime: PlayerMelodySynth.chimeFade
            }
        }
    }

    /// The samples' and the result's rate.
    public static let rate = 32_000
    /// The tempo, as the official melodies'.
    public static let tempo = 150
    /// Ticks in a 1-bar cabin chime: one bar of 3/4 (1.2 s at 150 bpm).
    public static let chimeLength = 3 * PlayerMelody.ticksPerBeat
    /// The recorded notes' pitches (MIDI), a major third apart up to A6,
    /// and C7, the top of ``PlayerMelody/pitches``: every note a player
    /// can write is within two semitones of one.
    public static let roots = [74, 78, 82, 86, 90, 93, 96]
    /// The file of the recorded note `root`, in the app's `Audio`
    /// resources (default piano voice).
    public static func sampleName(_ root: Int) -> String {
        Timbre.piano.sampleName(root)
    }

    /// Seconds the result rings on after the melody's four bars, as the
    /// official melodies' (`tools/audio`: 7.8 s in all).
    static let tail = 3.0
    /// Seconds a 1-bar cabin chime rings on after its bar (1.8 s in all).
    static let chimeTail = 0.6
    /// Seconds faded out at the end of a 4-bar departure melody.
    static let fade = 0.3
    /// Seconds faded out at the end of a 1-bar cabin chime.
    static let chimeFade = 0.2
    /// The result's peak: a piano alone peaks some 3 dB higher than the
    /// official melodies (piano and accompaniment, peak 0.6, decision
    /// 853) at the same loudness, so it peaks there to sound as loud
    /// (−15.6 LUFS for official melody 1's tune, as loud as melody 1).
    static let peak: Float = 0.85
    /// Seconds a let-go key takes to fall silent (its damper).
    static let damping = 0.12
    /// The room's share of the result.
    static let wet: Float = 0.22

    /// The recorded notes, by pitch, at ``rate``.
    let samples: [Int: [Float]]
    /// Instrument voice rendered by this synth.
    public let timbre: Timbre
    /// Optional 16 ms mechanical strike click mixed ahead of each bell strike (`.clockwork`).
    let relayClick: [Float]?

    /// A synth on `samples`: one recording for each of ``roots``, mono,
    /// at ``rate``.
    public init?(samples: [Int: [Float]], timbre: Timbre = .piano, relayClick: [Float]? = nil) {
        guard Set(samples.keys) == Set(Self.roots), samples.values.allSatisfy({ !$0.isEmpty }) else { return nil }
        if timbre.relayClickName != nil {
            guard let relayClick, !relayClick.isEmpty else { return nil }
        }
        self.samples = samples
        self.timbre = timbre
        self.relayClick = relayClick
    }

    /// A synth on the recordings in `files` (each a 16-bit mono WAV file
    /// at ``rate``, by root), or `nil` if one is missing or not one.
    public init?(wavFiles: [Int: [UInt8]], timbre: Timbre = .piano, relayClickWAV: [UInt8]? = nil) {
        var samples: [Int: [Float]] = [:]
        for (root, bytes) in wavFiles {
            guard let frames = Self.frames(ofWAV: bytes) else { return nil }
            samples[root] = frames
        }
        let clickFrames: [Float]?
        if let relayClickWAV {
            guard let parsed = Self.frames(ofWAV: relayClickWAV) else { return nil }
            clickFrames = parsed
        } else {
            clickFrames = nil
        }
        self.init(samples: samples, timbre: timbre, relayClick: clickFrames)
    }

    /// The frame at which `ticks` fall.
    static func frame(_ ticks: Int) -> Int {
        ticks * rate * 60 / (tempo * PlayerMelody.ticksPerBeat)
    }

    /// `notes` played, mono at ``rate``: four bars and ``tail`` (7.8 s).
    public func render(_ notes: [MelodyNote]) -> [Float] {
        render(notes, length: .departure)
    }

    /// `notes` played, mono at ``rate``, in either 4-bar departure form
    /// (7.8 s) or 1-bar cabin chime form (1.8 s).
    public func render(_ notes: [MelodyNote], length: RenderLength) -> [Float] {
        let musicalTicks = length.musicalTicks
        let count = Self.frame(musicalTicks) + Int(length.tailSeconds * Double(Self.rate))
        var out = [Float](repeating: 0, count: count)
        let beat = Self.frame(PlayerMelody.ticksPerBeat)
        let bar = 3 * PlayerMelody.ticksPerBeat
        let decay = Float(1 / (timbre.damping * Double(Self.rate)))
        for note in notes {
            guard note.start >= 0, note.start < musicalTicks, note.length > 0 else { continue }
            let root = Self.roots.min { abs($0 - note.pitch) < abs($1 - note.pitch) } ?? Self.roots[0]
            guard let sample = samples[root] else { continue }
            let step = Float(pow(2, Double(note.pitch - root) / 12))
            let start = Self.frame(note.start)
            let end = min(note.start + note.length, musicalTicks)
            // The last notes ring on; any other key is let go a beat after
            // it was struck at the earliest.
            let release = end >= musicalTicks ? Int.max : max(Self.frame(end), start + beat)
            // A phrase swells to its middle and eases off, a bar's first
            // beat leans a little (`sampled_music.played`).
            let contour = 0.90 + 0.14 * sin(Double.pi * (Double(note.start) + Double(end - note.start) / 2) / Double(musicalTicks))
            let accent = note.start % bar == 0 ? 1.05 : note.start % PlayerMelody.ticksPerBeat == 0 ? 1.0 : 0.95
            let gain = Float(contour * accent)
            if timbre.relayClickGain > 0, let relayClick {
                let clickLimit = min(count - start, relayClick.count)
                if clickLimit > 0 {
                    let clickScale = gain * timbre.relayClickGain
                    for i in 0..<clickLimit {
                        out[start + i] += clickScale * relayClick[i]
                    }
                }
            }
            var position: Float = 0
            var frame = start
            let last = Float(sample.count - 1)
            let activeDecay = timbre.activeDecaySeconds.map { Float(1 / ($0 * Double(Self.rate))) }
            let hpfAlpha = timbre.highPassAlpha.map(Float.init)
            let hpfMakeup = timbre.highPassMakeupGain
            var hpfState: Float = 0
            var hpfPrevInput: Float = 0
            while frame < count, position < last {
                let index = Int(position)
                let fraction = position - Float(index)
                let raw = sample[index] + (sample[index + 1] - sample[index]) * fraction
                var value: Float
                if let hpfAlpha {
                    hpfState = hpfAlpha * (hpfState + raw - hpfPrevInput)
                    hpfPrevInput = raw
                    value = hpfState * hpfMakeup
                } else {
                    value = raw
                }
                if let activeDecay {
                    value *= exp(-Float(frame - start) * activeDecay)
                }
                if frame >= release {
                    let since = Float(frame - release) * decay
                    if since > 9 { break }
                    value *= exp(-since)
                }
                out[frame] += gain * value
                position += step
                frame += 1
            }
        }
        var room = Room(rate: Self.rate)
        for index in out.indices {
            out[index] += Self.wet * room.process(out[index])
        }
        // Fade out cleanly at the end so the file ends in silence.
        let fade = min(count, Int(length.fadeSeconds * Double(Self.rate)))
        for index in 0..<fade {
            out[count - fade + index] *= Float(fade - index) / Float(fade)
        }
        let loudest = out.reduce(Float(0)) { max($0, abs($1)) }
        if loudest > 0 {
            let scale = Self.peak / loudest
            for index in out.indices { out[index] *= scale }
        }
        return out
    }

    /// `frames` as a 16-bit mono WAV file at ``rate``.
    public static func wav(_ frames: [Float]) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(44 + 2 * frames.count)
        func word(_ value: UInt32) { bytes += [UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 24)] }
        func half(_ value: UInt16) { bytes += [UInt8(value & 0xFF), UInt8(value >> 8)] }
        let data = UInt32(2 * frames.count)
        bytes += Array("RIFF".utf8); word(36 + data); bytes += Array("WAVE".utf8)
        bytes += Array("fmt ".utf8); word(16); half(1); half(1); word(UInt32(rate)); word(UInt32(rate * 2)); half(2); half(16)
        bytes += Array("data".utf8); word(data)
        for frame in frames {
            let value = Int16(max(-32767, min(32767, (frame * 32767).rounded())))
            half(UInt16(bitPattern: value))
        }
        return bytes
    }

    /// The frames of a 16-bit mono PCM WAV file at ``rate``, or `nil` for
    /// any other.
    static func frames(ofWAV bytes: [UInt8]) -> [Float]? {
        func word(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24 }
        func half(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        guard bytes.count >= 12, Array(bytes[0..<4]) == Array("RIFF".utf8), Array(bytes[8..<12]) == Array("WAVE".utf8) else { return nil }
        var at = 12
        var format = false
        while at + 8 <= bytes.count {
            let tag = Array(bytes[at..<at + 4]), size = word(at + 4), body = at + 8
            guard body + size <= bytes.count else { return nil }
            if tag == Array("fmt ".utf8) {
                guard size >= 16, half(body) == 1, half(body + 2) == 1, word(body + 4) == rate, half(body + 14) == 16 else { return nil }
                format = true
            } else if tag == Array("data".utf8) {
                guard format else { return nil }
                return stride(from: body, to: body + size - 1, by: 2).map { Float(Int16(bitPattern: UInt16(half($0)))) / 32768 }
            }
            at = body + size + size % 2
        }
        return nil
    }
}

/// A small room: Freeverb's eight combs and four all-passes (Jezar at
/// Dreampoint's algorithm, public domain), mono, its delays scaled from
/// 44.1 kHz.
private struct Room {
    private var combs: [(buffer: [Float], index: Int, store: Float)]
    private var passes: [(buffer: [Float], index: Int)]
    private let feedback: Float = 0.80
    private let damp: Float = 0.3

    init(rate: Int) {
        let scale = Double(rate) / 44_100
        combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map { (Array(repeating: 0, count: max(1, Int(Double($0) * scale))), 0, 0) }
        passes = [556, 441, 341, 225].map { (Array(repeating: 0, count: max(1, Int(Double($0) * scale))), 0) }
    }

    mutating func process(_ input: Float) -> Float {
        let fed = input * 0.015
        var out: Float = 0
        for i in combs.indices {
            let delayed = combs[i].buffer[combs[i].index]
            combs[i].store = delayed * (1 - damp) + combs[i].store * damp
            combs[i].buffer[combs[i].index] = fed + combs[i].store * feedback
            combs[i].index = (combs[i].index + 1) % combs[i].buffer.count
            out += delayed
        }
        for i in passes.indices {
            let delayed = passes[i].buffer[passes[i].index]
            passes[i].buffer[passes[i].index] = out + delayed * 0.5
            passes[i].index = (passes[i].index + 1) % passes[i].buffer.count
            out = delayed - out
        }
        return out * 3
    }
}
