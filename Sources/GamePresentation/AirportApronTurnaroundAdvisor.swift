import GameCore

/// Decision 1630. Only the inputs the air routes page needs. Both arrays
/// share their storage with the world until it changes them.
public struct AirportApronTurnaroundAdvisor: Equatable, Sendable {
    private typealias Engine = RailAirportApronTurnaroundEngine
    private typealias Registry = RailAirportApronRegistry

    private let airports: [Airport]
    private let routes: [GameCore.AirRoute]
    private let anchor: GeoAnchor?
    private let language: DisplayLanguage

    public init?(world: GameWorld, language: DisplayLanguage) {
        guard !world.airports.isEmpty else { return nil }
        airports = world.airports
        routes = world.airRoutes
        anchor = world.geoAnchor
        self.language = language
    }

    public struct Card: Equatable, Sendable {
        public let title: String
        public let rows: [Row]
        public let more: String
        public let note: String
    }

    public struct Row: Identifiable, Equatable, Sendable {
        public let id: Int
        public let name: String
        public let turnaround: String
        public let adjacent: String
        public let capacity: String
        public var blocked: Bool { lock == .blocked }
        public var shortfall: Bool { (overnightMargin ?? 0) < 0 }

        let profile: String
        let size: AircraftSize
        let code: RailAirportApronCode?
        let lock: RailAirportApronLock?
        let minimumSec: Int
        let basedAircraft: Int
        let overnightMargin: Int?
    }

    /// A mapped parking position is a nominal stand, not a live vacancy.
    /// Empty or missing geometry says nothing about an airport's capacity.
    @concurrent
    public static func standCounts(read: @Sendable () -> RealAirfields?) async throws -> [String: Int] {
        try Task.checkCancellation()
        var counts: [String: Int] = [:]
        for field in read()?.fields ?? [] where !field.stands.isEmpty {
            try Task.checkCancellation()
            counts[field.iata] = field.stands.count
        }
        return counts
    }

    @concurrent
    public func card(standCounts: [String: Int]) async throws -> Card {
        try Task.checkCancellation()
        let region = anchor.flatMap { RailDiscoveryRegion.detect(for: $0) }
        // Both Taoyuan terminals share one apron. Keep distinct scenario
        // airports separate even when they use the same regional profile.
        let groups = Dictionary(grouping: airports, by: Self.airportKey)
        var active: [Row] = []
        var previews: [Row] = []
        for airport in airports {
            try Task.checkCancellation()
            let key = Self.airportKey(airport)
            guard let terminals = groups[key], terminals.first?.id == airport.id else { continue }
            let ids = Set(terminals.map(\.id))
            let serving = routes.filter { ids.contains($0.airport) || $0.farAirport.map(ids.contains) == true }
            let based = serving.reduce(0) { $0 + (ids.contains($1.airport) ? $1.aircraft : 0) }
            let largest = serving.map(\.size).max { $0.seats < $1.seats }
            let size = largest ?? [.narrowBody, .regional].first(where: airport.takes) ?? .commuter
            let profile = Registry.airport(key) ?? Registry.airport(Self.reference(for: region, airport: airport))
            guard let profile, let span = Self.wingspan(size) else { continue }
            let name = switch key {
            case "TPE": language.text("Taoyuan Airport", "桃園機場")
            case "NGO": language.text("Chubu Centrair International Airport", "中部國際機場")
            default: airport.englishName.isEmpty ? airport.name : airport.title(in: language)
            }
            let row = makeRow(id: airport.id, name: name, profile: profile, size: size, span: span,
                              preview: largest == nil, stands: standCounts[key], based: based)
            if largest == nil { previews.append(row) } else { active.append(row) }
        }
        try Task.checkCancellation()
        return Card(
            title: language.text("Aircraft stands and turnaround", "停機位與航機折返整備"),
            rows: active + previews,
            more: language.text("Other airports", "其他機場"),
            note: language.text(
                "Estimates use the largest aircraft serving each airport. Overnight parking assumes your fleet returns to its home airport.",
                "依各機場最大機型試算。過夜裕度假設你的機隊全數回到出發機場停放。"))
    }

    private static func airportKey(_ airport: Airport) -> String {
        if let place = AirportCatalog.place(named: airport.name) {
            return place.key.hasPrefix("tpe") ? "TPE" : place.key.uppercased()
        }
        if let match = Registry.airports.first(where: {
            $0.title == airport.name || $0.code == airport.name || $0.code == airport.englishName
        }) { return match.code }
        return "#\(airport.id)"
    }

    static func reference(for region: RailDiscoveryRegion?, airport: Airport) -> String {
        switch region {
        case .hongKong: "HKG"
        case .kansai: "KIX"
        case .kyushu: "FUK"
        case .taiwan, .rovaniemi, nil: airport.firstHour == 0 && airport.lastHour == 24 ? "TPE" : "TSA"
        }
    }

    /// The same representative spans as Map3DAircraftStudies, in mm.
    /// The commuter falls below the lower bound of decision 1568.
    private static func wingspan(_ size: AircraftSize) -> Int? {
        switch size {
        case .commuter: 16_970
        case .regional: 27_050
        case .narrowBody: Registry.aircraftType("A20N")?.wingspanMm
        case .wideBody: Registry.aircraftType("A359")?.wingspanMm
        }
    }

    /// Sample adjacent pairs from 1568 (C01, C02, C04 and C03's C6).
    /// Airports without a pair use the same compact layout as C6.
    private static func neighbor(_ profile: String) -> (metres: Int, envelope: RailAirportApronCode) {
        switch profile {
        case "HKG": (62, .codeE)
        case "KIX": (60, .codeE)
        case "NGO": (56, .codeE)
        default: (45, .codeC)
        }
    }

    private func makeRow(id: Int, name: String, profile: RailAirportApronAirport, size: AircraftSize, span: Int,
                         preview: Bool, stands: Int?, based: Int) -> Row {
        let code = Engine.code(forWingspanMm: span)
        let pair = Self.neighbor(profile.code)
        let lock = code.map { _ in
            Engine.lock(distanceMm: pair.metres * 1_000, requestMm: span, envelope: pair.envelope)
        }
        let seconds = profile.taxiInSec + Engine.groundSec(profile, Engine.body(forWingspanMm: span))
        let minutes = Engine.ceilDiv(seconds, Registry.secondsPerMinute)
        let aircraft = size.name(in: language)
        let label = preview ? language.text("Example · \(aircraft)", "範例 · \(aircraft)") : aircraft
        let grade = code.map { "ICAO \($0.rawValue.suffix(1))" } ?? language.text("Below ICAO C", "低於 ICAO C 級")
        let time = language.text("At least \(minutes) min from landing to pushback (based on \(profile.code))",
                                 "落地至後推至少 \(minutes) 分鐘（參考 \(profile.code)）")
        let margin = stands.map { $0 - based }
        return Row(
            id: id, name: name, turnaround: "\(label) · \(grade)\n\(time)",
            adjacent: adjacentText(lock, metres: pair.metres), capacity: capacityText(stands, based: based, margin: margin),
            profile: profile.code, size: size, code: code, lock: lock, minimumSec: seconds,
            basedAircraft: based, overnightMargin: margin)
    }

    private func adjacentText(_ lock: RailAirportApronLock?, metres: Int) -> String {
        switch lock {
        case .clear:
            return language.text("At \(metres) m the adjacent stand is unrestricted.", "相距 \(metres) 公尺，鄰位可照常使用。")
        case .cap(let mm):
            let limit = "\(mm / 1_000).\(String(1_000 + mm % 1_000).dropFirst())"
            return language.text("At \(metres) m the adjacent stand takes wingspans up to \(limit) m.",
                                 "相距 \(metres) 公尺，鄰位限翼展 \(limit) 公尺以內。")
        case .blocked:
            return language.text("At \(metres) m the adjacent stand must stay empty.", "相距 \(metres) 公尺，鄰位須留空。")
        case nil:
            return language.text("No adjacent stand estimate for this size.", "此機型沒有鄰位限制試算。")
        }
    }

    private func capacityText(_ stands: Int?, based: Int, margin: Int?) -> String {
        guard let stands, let spare = margin else {
            return language.text("Home fleet \(based) · Stand capacity unknown", "駐場 \(based) 架 · 機位容量不詳")
        }
        let total = language.text("Mapped stands \(stands) · Home fleet \(based)", "圖上機位 \(stands) 個 · 駐場 \(based) 架")
        let overnight = spare < 0
            ? language.text("Overnight stand shortage · \(-spare)", "過夜缺 \(-spare) 個機位")
            : language.text("Overnight stands left · \(spare)", "過夜剩 \(spare) 個機位")
        return "\(total)\n\(overnight)"
    }
}
