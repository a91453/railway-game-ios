/// The terminal throats of the lines of the Lapland map (decision 1835), one
/// entry an end (``RealLineTerminalThroat``): none yet, so each end is laid
/// as it was.
enum RealLineTerminalThroatsLapland {
    static let throats: [RealLineTerminalThroat] = []

    /// The track profiles of the region's lines whose double track ends
    /// between two stations (``RealLineTrackProfile/declared``).
    static let profiles: [RealLineTrackProfile] = [
        // Decision 2162: the line to Kemijärvi on one track out of Rovaniemi
        // and over the Kemijoki, as the real one is: Ounaskosken silta's
        // upper deck carries one (``Map3DOunaskoskenSilta/railDeck``), and a
        // second 5 m beside it ran in the air. From the first straight past
        // the bridge, 1.4 km on, it is laid double as before.
        RealLineTrackProfile(lines: ["vr:KJA"], segments: [
            TrackSegmentSpec(from: "羅瓦涅米", to: "凱米耶爾維", tracks: 2,
                             starts: .short(RealRailways.Coordinate(latitude: 66.50644, longitude: 25.75578))),
        ]),
    ]
}
