/// The terminal throats of the lines of the Kyushu and Yamaguchi map
/// (decision 1835), one entry an end (``RealLineTerminalThroat``).
enum RealLineTerminalThroatsKyushu {
    static let throats: [RealLineTerminalThroat] = [
        // Decision 1279: the Kyushu Shinkansen's Hakata, past which both
        // its tracks run on, for the Sanyo Shinkansen's two to come in on.
        // The first track's island on its right, the second track's on
        // its left with a loop 11 m out, and a third island beyond that:
        // the station spreads to the left (east, the real platforms 11 to
        // 16 standing east of the older station), away from the subway's
        // two lines under the square to the west; spread to the right,
        // its outer island stood over a subway platform (1.4 m apart in
        // plan). Each loop a level deeper than the one inside it on its
        // side, so the inner one moves out over a longer ramp: an 11 m
        // loop's 100 m ramp toward a loop 5 m outside it came within
        // GameCore's 4 m of it. 14 to 16 belong to the second track: with
        // them on the first, the trains of the two ways stood at each
        // other's side of the throat and held it.
        RealLineTerminalThroat(line: "kyushushinkansen:KS", stop: "博多", form: .bothTracksRunOnPast, tracks: [
            RealLineTerminalThroat.PlatformTrack("12", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("11", offset: 11, level: 1, main: .first),
            RealLineTerminalThroat.PlatformTrack("13", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("14", offset: -16, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("15", offset: -21, level: 3, main: .second),
            RealLineTerminalThroat.PlatformTrack("16", offset: -32, level: 4, main: .second),
        ]),
    ]

    /// The track profiles of the region's lines whose double track ends
    /// between two stations (``RealLineTrackProfile/declared``).
    static let profiles: [RealLineTrackProfile] = []
}
