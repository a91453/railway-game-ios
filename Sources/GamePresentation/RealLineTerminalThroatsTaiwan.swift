/// The terminal throats of the lines of the Taiwan map (decision 1845), one
/// entry an end (``RealLineTerminalThroat``). Each is the end's real way in
/// as OpenStreetMap has it (© OpenStreetMap contributors, ODbL): both main
/// tracks run up to the platforms and the trains change track over a
/// scissors, or over two crossovers of opposite hands one after the other,
/// outside them. The numbers in each comment are the ways' ids, and how far
/// out from the station they lie along the line. The game lays either as one
/// scissors 56 m long, 30 m outside its own outermost turnout, and keeps the
/// number of platform tracks its timetable needs overnight. The ends left as
/// they were, and why, are in the decision.
enum RealLineTerminalThroatsTaiwan {
    static let throats: [RealLineTerminalThroat] = [
        // The Taiwan High Speed Rail's Zuoying, on the seven tracks it had
        // (decision 993). Outside its north end the two main tracks swap
        // over two crossovers of opposite hands (501134072 and 501132942,
        // 606 to 971 m out), and past the platforms (501199067, 501199070,
        // 501199071) both run on to the tail, a crossover (501139164)
        // between them. The three tracks beyond the real four are where the
        // night's trains stand, as before this entry.
        RealLineTerminalThroat(line: "thsr_sched:THSR", stop: "左營", form: .scissors(tail: .single), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: 11, level: 2, main: .first),
            RealLineTerminalThroat.PlatformTrack("4", offset: 16, level: 3, main: .first),
            RealLineTerminalThroat.PlatformTrack("5", offset: 27, level: 4, main: .first),
            RealLineTerminalThroat.PlatformTrack("6", offset: -16, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("7", offset: -21, level: 3, main: .second),
        ]),
        // The Yilan Line's Su'ao: two crossovers of opposite hands
        // (1033291383, 1342590439, 301 to 441 m out) before the platform
        // (978507305).
        RealLineTerminalThroat(line: "tra:宜蘭線", stop: "蘇澳", form: .scissors(tail: .single), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: 11, level: 1, main: .first),
        ]),
        // The North-Link Line's Su'aoxin, its Hualien side: two crossovers
        // of opposite hands (1342590457, 1342590445, 328 to 497 m out).
        // The loops of either side as deep as those opposite, as at
        // Hongshulin.
        RealLineTerminalThroat(line: "tra:北迴線", stop: "蘇澳新", form: .scissors(tail: .single), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: 6, level: 2, main: .first),
            RealLineTerminalThroat.PlatformTrack("4", offset: -11, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("5", offset: 12, level: 3, main: .first),
            RealLineTerminalThroat.PlatformTrack("6", offset: -17, level: 3, main: .second),
            RealLineTerminalThroat.PlatformTrack("7", offset: 18, level: 4, main: .first),
            RealLineTerminalThroat.PlatformTrack("8", offset: -23, level: 4, main: .second),
        ]),
        // The Kaohsiung Red Line's Gangshan: two crossovers of opposite
        // hands (1316259259, 1316259260, 149 to 266 m out) before side
        // platforms (1316259257, 1316259258), both tracks ending 120 m past
        // them.
        RealLineTerminalThroat(line: "krtc:KR", stop: "岡山車站", form: .scissors(tail: .none), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: 11, level: 1, main: .first),
            RealLineTerminalThroat.PlatformTrack("4", offset: -16, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("5", offset: 16, level: 2, main: .first),
        ]),
        // The Danhai light rail's Hongshulin: a scissors (658152869,
        // 658152870, 23 to 58 m out), its diagonals crossing in a diamond,
        // and both tracks ending at the buffers 44 m past the platform
        // (655301801). A loop on either side of the main tracks goes as
        // deep as the one opposite, so the two leave at one place: with the
        // right-hand ones a step shallower, a node of the second main track
        // joining two edges only was left among the turnouts, and in one
        // such arrangement the line came to stand for good.
        RealLineTerminalThroat(line: "ntdlrt:V", stop: "紅樹林", form: .scissors(tail: .none), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: -11, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("4", offset: 6, level: 2, main: .first),
            RealLineTerminalThroat.PlatformTrack("5", offset: -17, level: 3, main: .second),
            RealLineTerminalThroat.PlatformTrack("6", offset: 12, level: 3, main: .first),
            RealLineTerminalThroat.PlatformTrack("7", offset: 18, level: 4, main: .first),
        ]),
        // The Danhai light rail's Kanding: a scissors (605463607,
        // 605463608, 42 to 95 m out) before the platform (863543217), and
        // the tracks running on past it into the depot.
        RealLineTerminalThroat(line: "ntdlrt:V", stop: "崁頂", form: .scissors(tail: .single), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: 6, level: 2, main: .first),
            RealLineTerminalThroat.PlatformTrack("4", offset: -11, level: 2, main: .second),
            RealLineTerminalThroat.PlatformTrack("5", offset: 12, level: 3, main: .first),
            RealLineTerminalThroat.PlatformTrack("6", offset: -17, level: 3, main: .second),
        ]),
        // The Danhai light rail's Fisherman's Wharf: a scissors (873076881,
        // 873076882, 14 to 70 m out) and both tracks ending at the buffers
        // 44 m past the platforms (1329828441, 1329828442).
        RealLineTerminalThroat(line: "ntdlrt:VB", stop: "淡水漁人碼頭", form: .scissors(tail: .none), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
            RealLineTerminalThroat.PlatformTrack("3", offset: 6, level: 2, main: .first),
            RealLineTerminalThroat.PlatformTrack("4", offset: -11, level: 2, main: .second),
        ]),
        // The Ankeng light rail's Shisizhang: a scissors (1137756551,
        // 1137756552, the diamond 13922495462, 46 to 107 m out) and both
        // tracks ending at the buffers 29 m past the platform
        // (1271030661): the two real tracks and no more.
        RealLineTerminalThroat(line: "ntalrt:K", stop: "十四張", form: .scissors(tail: .none), tracks: [
            RealLineTerminalThroat.PlatformTrack("1", offset: 0, level: 0, main: .first),
            RealLineTerminalThroat.PlatformTrack("2", offset: -5, level: 1, main: .second),
        ]),
    ]

    /// The track profiles of the region's lines whose double track ends
    /// between two stations (``RealLineTrackProfile/declared``).
    static let profiles: [RealLineTrackProfile] = []
}
