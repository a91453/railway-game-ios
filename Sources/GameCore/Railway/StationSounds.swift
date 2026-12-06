/// Decision 866: the sounds a station can be set to play, which the player
/// picks on the station panel (decision 219, stage 2). GameCore only keeps
/// the choice (``Station/chime``, ``Station/departureMelody``); no rule reads
/// it, and the app plays the sounds. A station set to neither plays what
/// its place in the network calls for, as every station did before.

/// Which of the arrival chimes a station rings (decision 219, stage 1).
public enum StationChime: String, Codable, CaseIterable, Hashable, Sendable {
    /// A small station: the two-note bell (`station-chime.wav`).
    case local
    /// An interchange: two passenger lines or more call there, or a high
    /// speed line does. The four-note bell of the reference's airport
    /// announcements, C5–E5–G5–C6.
    case metro
    /// An attraction is within the station's catchment (decision 174): a
    /// light plucked phrase on the C major pentatonic scale.
    case tourist
}

/// Decision 853: the melodies a train plays as its doors start closing,
/// written for the game (`tools/audio/scores/departure-*.score.json`).
/// Decision 868 added `d`, `e` and `f`, which a save of version 110 on can
/// hold.
public enum DepartureMelody: String, Codable, CaseIterable, Hashable, Sendable {
    /// Rising: I, IV, ii, I, over a harp.
    case a
    /// Falling, the bass stepping down: IV, I, ii, I, over pizzicato strings.
    case b
    /// Over a held C: I, IV, a suspended V, I, over a harp and soft strings.
    case c
    /// Falling figures, each a step higher: I, ii, a suspended V, I, over a
    /// harp.
    case d
    /// Falling, then climbing: ii, I, IV, I, over pizzicato strings.
    case e
    /// Long notes, left open on the fifth: I, IV, a suspended V, I, over a
    /// harp and soft strings.
    case f
}

/// Decision 1195: a departure melody assigned to a line direction, either
/// one of the official six or a melody the player wrote.
public enum AssignedDepartureMelody: Hashable, Sendable {
    case official(DepartureMelody)
    case player(PlayerMelodyID)
}

extension AssignedDepartureMelody: Codable {
    private enum CodingKeys: String, CodingKey {
        case official, player
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.allKeys.count == 1 else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "An assigned departure melody specifies either \"official\" or \"player\"."
                )
            )
        }
        if container.contains(.official) {
            self = .official(try container.decode(DepartureMelody.self, forKey: .official))
        } else {
            self = .player(try container.decode(PlayerMelodyID.self, forKey: .player))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .official(let melody):
            try container.encode(melody, forKey: .official)
        case .player(let id):
            try container.encode(id, forKey: .player)
        }
    }
}
