/// The terminal throats of the lines of the Kansai map (decision 1835),
/// one entry an end (``RealLineTerminalThroat``).
enum RealLineTerminalThroatsKansai {
    static let throats: [RealLineTerminalThroat] = [
        // Decision 1301: the Sanyo Shinkansen's Shin-Osaka, past which
        // both its tracks run on toward Kyoto for the Tokaido Shinkansen
        // to join, as Hakata's do (three islands and six tracks: 20 and 21
        // for the Sanyo Shinkansen, 22 to 25 for the Tokaido and the
        // through trains). Not laid so where that line was bought first:
        // there it ends at its platforms.
        // Decision 1415: as wide apart as the trackways of
        // ``Map3DShinOsakaStation``'s three middle islands (each 10 to 11 m
        // wide, its tracks 1.6 to 2.4 m off its faces), each pair between
        // two islands 5 m apart.
        RealLineTerminalThroat(line: "sanyoshinkansen:SYK", stop: "新大阪", form: .bothTracksRunOnPast, tracks: [
            RealLineTerminalThroat.PlatformTrack("21", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("20", offset: 15, level: 1, main: .first),
            RealLineTerminalThroat.PlatformTrack("22", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("23", offset: -20.2, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("24", offset: -25.2, level: 3, main: .second),
            RealLineTerminalThroat.PlatformTrack("25", offset: -40.2, level: 4, main: .second),
        ]),
    ]

    /// The track profiles of the region's lines whose double track ends
    /// between two stations (``RealLineTrackProfile/declared``).
    static let profiles: [RealLineTrackProfile] = []
}
