import Foundation
import GameCore

// Decision 2368: what a train's lit destination sign says: its kind of
// service and where it ends, in the languages the map's own trains use, one
// after another. Android's `Map3DTrainBoardEngine.kt` has the same words and
// the same turns (`train_board_ios.txt`).

public struct Map3DTrainDestination: Hashable, Sendable {
    /// A language a sign is written in.
    public enum Language: String, CaseIterable, Sendable { case chinese, japanese, english, finnish, swedish }

    /// The kind of service a sign names beside the station; a metro's names
    /// none.
    public enum Service: String, CaseIterable, Sendable {
        case local, fastLocal, ordinary, rapid, limitedExpress, tzeChiang, taroko, puyuma, chuKuang, highSpeed, shinkansen
        case direct, interCity, pendolino, night
        /// A ring line's train, which ends nowhere.
        case loop
        /// A train running empty.
        case empty

        /// Its word in Chinese, Japanese, English, Finnish and Swedish.
        var words: (chinese: String, japanese: String, english: String, finnish: String, swedish: String) {
            switch self {
            case .local: ("區間", "普通", "Local", "Lähijuna", "Närtåg")
            case .fastLocal: ("區間快", "区間快速", "Fast Local", "Lähijuna", "Närtåg")
            case .ordinary: ("普通", "普通", "Local", "Lähijuna", "Närtåg")
            case .rapid: ("快速", "快速", "Rapid", "Pikajuna", "Snälltåg")
            case .limitedExpress: ("特急", "特急", "Limited Express", "Pikajuna", "Snälltåg")
            case .tzeChiang: ("自強", "自強", "Tze-Chiang", "Tze-Chiang", "Tze-Chiang")
            case .taroko: ("太魯閣", "太魯閣", "Taroko", "Taroko", "Taroko")
            case .puyuma: ("普悠瑪", "普悠瑪", "Puyuma", "Puyuma", "Puyuma")
            case .chuKuang: ("莒光", "莒光", "Chu-Kuang", "Chu-Kuang", "Chu-Kuang")
            case .highSpeed: ("高鐵", "高鉄", "HSR", "HSR", "HSR")
            case .shinkansen: ("新幹線", "新幹線", "Shinkansen", "Shinkansen", "Shinkansen")
            case .direct: ("直達", "直通", "Express", "Pikajuna", "Snälltåg")
            case .interCity: ("IC", "IC", "IC", "IC", "IC")
            case .pendolino: ("Pendolino", "Pendolino", "Pendolino", "Pendolino", "Pendolino")
            case .night: ("夜車", "夜行", "Night Train", "Yöjuna", "Nattåg")
            case .loop: ("環狀", "環状", "Loop", "Rengas", "Ring")
            case .empty: ("回送", "回送", "Not in Service", "Ei matkustajille", "Ej i trafik")
            }
        }

        public func word(in language: Language) -> String {
            switch language {
            case .chinese: words.chinese
            case .japanese: words.japanese
            case .english: words.english
            case .finnish: words.finnish
            case .swedish: words.swedish
            }
        }
    }

    /// A station's names, as far as they are known.
    public struct Names: Hashable, Sendable {
        /// What the game calls it.
        public let own: String
        public let chinese: String?
        public let japanese: String?
        /// Its English name, and a Finnish station's own.
        public let latin: String?

        public init(own: String, chinese: String? = nil, japanese: String? = nil, latin: String? = nil) {
            self.own = own
            self.chinese = chinese
            self.japanese = japanese
            self.latin = latin
        }

        /// A station named `own` that is the real stations `real`.
        init(own: String, real: [RealRailways.Station]) {
            self.init(own: own, chinese: real.first?.chinese, japanese: real.lazy.compactMap(\.japanese).first,
                      latin: real.lazy.compactMap(\.english).first.map(RealRailways.Station.shown))
        }

        func name(in language: Language) -> String {
            switch language {
            case .chinese: chinese ?? own
            case .japanese: japanese ?? own
            case .english, .finnish, .swedish: latin ?? own
            }
        }
    }

    /// How long each language shows, in seconds (longer for a text that runs
    /// along the sign, ``Map3DTrainBoardText/showing(width:least:reduceMotion:)``).
    public static let turn = 3.0

    /// The languages of `region`'s signs, the first the one that stays with
    /// Reduce Motion; a map of no real place has only the game's own names.
    public static func languages(of region: RailDiscoveryRegion?) -> [Language] {
        switch region {
        case .taiwan, .hongKong: [.chinese, .english]
        case .kyushu, .kansai: [.japanese, .english]
        case .rovaniemi: [.finnish, .swedish, .english]
        case nil: []
        }
    }

    /// What it says, a text for each language, none twice; none at all for a
    /// sign with nothing to say.
    public let texts: [String]
    /// How wide each is, in dots.
    let widths: [Int]
    /// The kind of service it names, if any, and how many dots from each
    /// text's start its word takes (decision 2375: drawn on a colour of its
    /// own).
    public let service: Service?
    let wordWidths: [Int]

    /// `service` to the station `names` on `region`'s map; either may be
    /// left out.
    public init(service: Service?, names: Names?, region: RailDiscoveryRegion?) {
        let languages = Self.languages(of: region)
        self.service = service
        var said: [String] = [], words: [String] = []
        for language in languages.isEmpty ? [nil] : languages.map(Optional.some) {
            let word = language.flatMap { service?.word(in: $0) }
            let name = names.map { names in language.map { names.name(in: $0) } ?? names.own }
            // As the platforms' boards write it: 臺 as 台.
            let text = [word, name].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                .joined(separator: " ").replacingOccurrences(of: "臺", with: "台")
            if !said.contains(text) {
                said.append(text)
                words.append(word ?? "")
            }
        }
        let lit = zip(said, words).map { ($0, Map3DTrainBoardText.width(of: $0), Map3DTrainBoardText.width(of: $1)) }.filter { $0.1 > 0 }
        texts = lit.map(\.0)
        widths = lit.map(\.1)
        wordWidths = lit.map(\.2)
    }

    /// Which text shows `seconds` on (any clock that runs on), and how long
    /// it has been up; `nil` for a sign with nothing to say. With Reduce
    /// Motion the first, still.
    public func shown(at seconds: Double, reduceMotion: Bool = false) -> (index: Int, since: Double)? {
        guard !texts.isEmpty else { return nil }
        guard !reduceMotion, seconds.isFinite else { return (0, 0) }
        let turns = widths.map { Map3DTrainBoardText.showing(width: $0, least: Self.turn) }
        let round = turns.reduce(0, +)
        var left = seconds.truncatingRemainder(dividingBy: round)
        if left < 0 { left += round }
        for (index, turn) in turns.enumerated() {
            if left < turn { return (index, left) }
            left -= turn
        }
        return (0, 0)
    }
}

// MARK: - The player's trains

extension Map3DTrainDestination {
    /// What `train`'s signs say, `region` the world's
    /// (``RailDiscoveryRegion/detect(for:)``): where its trip ends, or
    /// that it runs in a ring or empty. `nil` for a freight train and one
    /// with nowhere to go.
    public init?(train: Train, in world: GameWorld, region: RailDiscoveryRegion?, railways: RealRailways?) {
        let line = world.assignedLine(of: train.id).flatMap { world.line(id: $0) }
        guard line?.isFreight != true else { return nil }
        if train.isDeadheading {
            self.init(service: .empty, names: nil, region: region)
        } else if line?.isRing == true {
            self.init(service: .loop, names: nil, region: region)
        } else {
            guard let station = Self.terminus(of: train).flatMap({ world.station(id: $0) }), !station.isDepot, !station.isSignal else { return nil }
            var real: [RealRailways.Station] = []
            if let railways, let frame = RealWorldFrame(world: world) {
                let at = frame.coordinate(worldX: Double(station.location.x), worldY: Double(station.location.y))
                real = railways.stations(named: station.name, near: RealRailways.Coordinate(latitude: at.latitude, longitude: at.longitude))
            }
            var calls: [Int]?
            if let line, let pattern = world.assignedPattern(of: train.id), line.patterns.indices.contains(pattern) {
                calls = line.patterns[pattern].calls
            }
            self.init(service: Self.service(of: train.type, calls: calls, region: region), names: Names(own: station.name, real: real), region: region)
        }
        if texts.isEmpty { return nil }
    }

    /// The station the trip `train` is on ends at; for one waiting where its
    /// last trip ended, the next trip's.
    static func terminus(of train: Train) -> StationID? {
        guard var trip = train.currentTrip else { return nil }
        if case .waitingAtStop(let stop, _) = train.execution, stop == trip.upperBound, let next = train.trip(leaving: 0),
           train.timetable[next.upperBound].station != train.timetable[stop].station { trip = next }
        return train.timetable[trip.upperBound].station
    }

    /// The word for a train of `type` that calls at `calls` of its line's
    /// stops (`nil`: all of them); none for a metro, a tram and the
    /// sightseeing trains, whose signs give only the station.
    static func service(of type: TrainType?, calls: [Int]?, region: RailDiscoveryRegion?) -> Service? {
        let passes = calls.map { $0.count >= 2 && $0.count < $0[$0.count - 1] - $0[0] + 1 } ?? false
        let isJapan = region == .kyushu || region == .kansai
        switch type {
        case .highSpeed?: return isJapan ? .shinkansen : .highSpeed
        case .taroko?: return .taroko
        case .puyuma?: return .puyuma
        case .emu3000?, .pushPull?, .emu100?, .dr3100?: return region == .taiwan ? .tzeChiang : isJapan ? .limitedExpress : .interCity
        case .e200ChuKuang?, .e500ChuKuang?, .r100ChuKuang?, .r200ChuKuang?: return .chuKuang
        case .emu800?, .dr1000?, .jrEastCommuter?, .keikyuNew1000?:
            if passes { return isJapan ? .rapid : .fastLocal }
            return .local
        default: return passes ? .direct : nil
        }
    }
}

// MARK: - The real timetables' trains

extension Map3DTrainDestination {
    /// How far a run's end may lie from a station and still be it, in
    /// kilometres along the line.
    static let nearest = 0.5

    /// The station of `line` a run's end `km` along it is.
    public static func station(atKm km: Double, of line: RealTrainTraffic.Line) -> RealOperationStation? {
        guard km.isFinite else { return nil }
        let ring = line.ringKm
        let near = zip(line.line.stations, line.stationKm).map { (station: $0, off: abs(RealTrainRun.way(from: $1, to: km, ringKm: ring))) }
            .min { $0.off < $1.off }
        return near.flatMap { $0.off <= nearest ? $0.station : nil }
    }

    /// What the signs of the train at `line`'s place `key` say
    /// (``RealTrainTraffic/places(of:at:on:dayBefore:)``: its key, where
    /// it is and where it heads), on game day `day`. `ends`: where Taiwan
    /// Railway's trains end (``ends(of:)``), for one that runs on past this
    /// line. `nil` where the timetable does not tell.
    public init?(line: RealTrainTraffic.Line, place: (key: String, km: Double, towardKm: Double), on day: RealServiceDay, dayBefore: RealServiceDay,
                 ends: [String: String] = [:], region: RailDiscoveryRegion?, railways: RealRailways?) {
        let run = line.run(ofPlace: place.key, on: day, dayBefore: dayBefore)
        let service = Self.service(of: line, key: place.key, run: run, region: region)
        if let ring = line.ringKm, run.map({ Self.goesRound($0, ringKm: ring) }) ?? true {
            self.init(service: .loop, names: nil, region: region)
            return
        }
        let end: String?
        if line.system == "tra", let number = place.key.lastIndex(of: "#").map({ String(place.key[place.key.index(after: $0)...]) }), let far = ends[number] {
            end = far
        } else if let km = run?.stops.last?.km {
            end = Self.station(atKm: km, of: line)?.name
        } else {
            // There and back by its headway: the line's end it heads for.
            end = place.towardKm == place.km ? nil : (place.towardKm > place.km ? line.line.stations.last : line.line.stations.first)?.name
        }
        guard let end else { return nil }
        let at = line.line.stations.first { $0.name == end }.map { RealRailways.Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
        let site = RealRailwayOperations.siteSystems[line.system] ?? line.system
        let named = railways?.stations(named: end, near: at) ?? []
        // Its own system's first: an interchange may differ in English.
        let real = named.filter { $0.system.id == site } + named.filter { $0.system.id != site }
        self.init(service: service, names: Names(own: end, real: real), region: region)
        if texts.isEmpty { return nil }
    }

    /// Whether `run` is a whole turn of a ring `ringKm` long, ending where
    /// it began.
    static func goesRound(_ run: RealTrainRun, ringKm: Double) -> Bool {
        guard let first = run.stops.first, let last = run.stops.last else { return true }
        return abs(RealTrainRun.way(from: first.km, to: last.km, ringKm: ringKm)) < 0.05
    }

    /// Where each of Taiwan Railway's trains ends, by its number: a train's
    /// run on one line stops where it leaves that line, not where it ends.
    public static func ends(of week: RealWeekTimetable) -> [String: String] {
        week.trains.reduce(into: [:]) { ends, train in ends[train.number] = train.stops.last?.name }
    }

    /// The systems of `station_names.json` whose trains are the Shinkansen's,
    /// and those of Japan's railways whose trains have a kind.
    static let shinkansen: Set<String> = ["kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen"]
    static let japanRailways: Set<String> = ["jrkyushu", "jrwest", "hankyu", "hanshin", "keihan", "kintetsu", "nankai"]

    static func service(of line: RealTrainTraffic.Line, key: String, run: RealTrainRun?, region: RailDiscoveryRegion?) -> Service? {
        switch line.system {
        case "tra": return RealTrainTraffic.traModel(ofPlace: key).map(service(ofTaiwanModel:)) ?? .local
        case "thsr": return .highSpeed
        case "tymc": return RealTrainTraffic.isExpress(place: key) ? .direct : nil
        case "vr": return line.name(ofPlace: key).flatMap(service(ofFinnishTrain:))
        case let system where shinkansen.contains(system): return .shinkansen
        case let system where japanRailways.contains(system):
            // The bundled timetables call at every station; one that does
            // not say what a train passing some is says nothing.
            guard let run else { return .ordinary }
            let calls = Set(run.stops.map(\.km)), ends = (calls.min() ?? 0)...(calls.max() ?? 0)
            return line.stationKm.allSatisfy { !ends.contains($0) || calls.contains($0) } ? .ordinary : nil
        default: return nil
        }
    }

    /// Taiwan Railway's service of a train of `model`, as its timetable
    /// names it (`自強(3000障)`).
    static func service(ofTaiwanModel model: String) -> Service? {
        if model.hasPrefix("區間快") { return .fastLocal }
        if model.hasPrefix("區間") { return .local }
        if model.hasPrefix("自強") { return model.contains("太") ? .taroko : model.contains("普") ? .puyuma : .tzeChiang }
        if model.hasPrefix("莒光") { return .chuKuang }
        return model.hasPrefix("普通") ? .ordinary : nil
    }

    /// VR's service of the train `name` (`IC 24`, `PYO 265`).
    static func service(ofFinnishTrain name: String) -> Service? {
        switch name.split(separator: " ").first {
        case "IC": .interCity
        case "S": .pendolino
        case "PYO": .night
        default: nil
        }
    }
}

extension RealTrainTraffic.Line {
    /// The run of the train at place `key`
    /// (``RealTrainTraffic/places(of:at:on:dayBefore:)``); `nil` for a line
    /// with only headways and for a key that is none of its own.
    func run(ofPlace key: String, on day: RealServiceDay, dayBefore: RealServiceDay) -> RealTrainRun? {
        let isBefore = key.hasPrefix("-"), own = isBefore ? String(key.dropFirst()) : key
        switch schedule {
        case .sets(_, let sets):
            guard let hash = own.lastIndex(of: "#") else { return nil }
            return sets[String(own[..<hash])]?.run(ofKey: String(own[own.index(after: hash)...]))
        case .daily(let runs): return runs.run(ofKey: own)
        case .week(let days): return days[RealWeekTimetable.bit(of: isBefore ? dayBefore : day)].run(ofKey: own)
        case .headway: return nil
        }
    }

    /// The name the timetable gives the train at place `key` (`IC 24`).
    func name(ofPlace key: String) -> String? {
        guard case .sets(_, let sets) = schedule else { return nil }
        let own = key.hasPrefix("-") ? key.dropFirst() : key[...]
        guard let hash = own.lastIndex(of: "#") else { return nil }
        return sets[String(own[..<hash])]?.name(ofKey: String(own[own.index(after: hash)...]))
    }
}

extension RealTrainTraffic.Runs {
    /// The run whose key is `key` (``key(_:)``).
    func run(ofKey key: String) -> RealTrainRun? {
        guard let index = keys == nil ? Int(key) : keys?.firstIndex(of: key), runs.indices.contains(index) else { return nil }
        return runs[index]
    }
}
