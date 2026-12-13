// Decision 1420: the Debug launch argument that opens a map outside Taiwan
// for its screenshots (the App Store's Japanese ones first), as decision
// 712's `-screenshot-hong-kong` opened Hong Kong's. The app's Debug launch
// code (`RailwayGameApp.swift`) hands the argument's text here and does
// what the value says; this file only reads the text, so every case can be
// tested on Linux.

/// What `-screenshot-overseas <region>[;<line>,<line>...][;<lat>,<lon>]`
/// (or the older `-screenshot-hong-kong <line>,<lat>,<lon>`) asks for: the
/// map to open in the demo mode, the real lines to buy there, and the
/// place whose nearest stop a train of the first line is followed at.
///
/// `fukuoka;jrkyushu:HH` opens Fukuoka's map and buys the Hohi Line;
/// `kansai;jrwest:A,osakametro:M` opens Kansai's and buys JR West's Kyoto
/// and Kobe Lines and the Midosuji Line;
/// `hongKong;hkmtr:AEL;22.3049,114.1615` is what
/// `-screenshot-hong-kong hkmtr:AEL,22.3049,114.1615` has always meant.
public struct OverseasScreenshotLaunch: Equatable, Sendable {
    /// The argument this reads.
    public static let argument = "-screenshot-overseas"
    /// Decision 712's argument, still read as before.
    public static let hongKongArgument = "-screenshot-hong-kong"
    /// The time the game is run on to once the lines are bought: 07:40, the
    /// morning decision 712's Hong Kong screenshots were taken at.
    public static let morning: Int64 = 7 * 3_600 + 40 * 60

    /// A place on the map, in degrees.
    public struct Place: Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double

        /// The place, its latitude clamped to ±90° and its longitude to
        /// ±180°, or `nil` for a number that is not finite.
        public init?(latitude: Double, longitude: Double) {
            guard latitude.isFinite, longitude.isFinite else { return nil }
            self.latitude = min(max(latitude, -90), 90)
            self.longitude = min(max(longitude, -180), 180)
        }
    }

    /// The map to open.
    public let map: OverseasMap
    /// The real lines to buy, in order, each `<system>:<line>` of one of
    /// the map's systems (``OverseasMap/systems``), none twice.
    public let lines: [String]
    /// The place whose nearest stop a train of the first line is followed
    /// at; `nil` follows the train nearest that line's middle.
    public let place: Place?

    /// Reads `-screenshot-overseas`'s value, or `nil` when it is not one:
    /// an unknown region, a line of a system the map does not have, a
    /// line written without its system, a place that is not two numbers,
    /// a place with no line to follow, or more than three parts.
    public init?(overseas value: String) {
        let parts = value.split(separator: ";", omittingEmptySubsequences: false).map { $0.trimmingSpaces }
        guard (1...3).contains(parts.count), let map = Self.map(named: parts[0]) else { return nil }
        var lines: [String] = []
        var place: Place?
        for (index, part) in parts.enumerated().dropFirst() {
            if let read = Self.place(part) {
                // The place comes last, after the lines.
                guard index == parts.count - 1, place == nil else { return nil }
                place = read
            } else {
                guard index == 1, let read = Self.lines(part, on: map) else { return nil }
                lines = read
            }
        }
        guard place == nil || !lines.isEmpty else { return nil }
        self.map = map
        self.lines = lines
        self.place = place
    }

    /// Reads `-screenshot-hong-kong`'s value as decision 712 did: exactly
    /// `<line>,<lat>,<lon>`, a line of the MTR's, on Hong Kong's map.
    public init?(hongKong value: String) {
        let parts = value.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingSpaces }
        guard parts.count == 3, let lines = Self.lines(parts[0], on: .hongKong), lines.count == 1,
              let latitude = Double(parts[1]), let longitude = Double(parts[2]),
              let place = Place(latitude: latitude, longitude: longitude)
        else { return nil }
        self.map = .hongKong
        self.lines = lines
        self.place = place
    }

    /// The launch the two arguments' values ask for: `-screenshot-overseas`'s
    /// when it is given and valid, else `-screenshot-hong-kong`'s.
    public static func resolve(overseas: String?, hongKong: String?) -> OverseasScreenshotLaunch? {
        overseas.flatMap(OverseasScreenshotLaunch.init(overseas:)) ?? hongKong.flatMap(OverseasScreenshotLaunch.init(hongKong:))
    }

    /// The map a region is named by: its case's name (`hongKong`,
    /// `fukuoka`, `kansai`, `rovaniemi`), in any case, with or without
    /// hyphens and underscores (`hong-kong`). Only a map that is open.
    static func map(named name: String) -> OverseasMap? {
        let key = name.lowercased().filter { $0 != "-" && $0 != "_" }
        guard !key.isEmpty else { return nil }
        return OverseasMap.allCases.first { $0.rawValue.lowercased() == key && OverseasMaps.open.contains($0) }
    }

    /// `<system>:<line>` items separated by commas, each of one of `map`'s
    /// systems, a repeated one kept once; `nil` when any is not.
    static func lines(_ text: String, on map: OverseasMap) -> [String]? {
        var lines: [String] = []
        for item in text.split(separator: ",", omittingEmptySubsequences: false) {
            let line = item.trimmingSpaces
            let halves = line.split(separator: ":", omittingEmptySubsequences: false)
            guard halves.count == 2, map.systems.contains(String(halves[0])),
                  !halves[1].isEmpty, halves[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
            else { return nil }
            if !lines.contains(line) { lines.append(line) }
        }
        return lines.isEmpty ? nil : lines
    }

    /// `<lat>,<lon>`, two numbers, or `nil`.
    static func place(_ text: String) -> Place? {
        let numbers = text.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingSpaces }
        guard numbers.count == 2, let latitude = Double(numbers[0]), let longitude = Double(numbers[1]) else { return nil }
        return Place(latitude: latitude, longitude: longitude)
    }
}

private extension Substring {
    /// The text without spaces at either end.
    var trimmingSpaces: String {
        String(drop(while: { $0 == " " }).reversed().drop(while: { $0 == " " }).reversed())
    }
}
