import GameCore

// Decision 1391 (KANSAI-WAVE3-ROLLING-STOCK-AND-DEPOT-SPEC): the stock,
// gauge, power supply and depot of each Kansai Wave 3 line (decision
// 1369's `tools/kansai-map/kansai_wave3_spec.json`), with the lines they
// run through onto, before any of them goes on sale. Nothing in the game
// reads it yet: it is the checklist the wiring of each line is held to,
// so that a third-rail train is never drawn on an overhead line (or the
// other way round), a 1,067 mm train never on 1,435 mm track, and no
// depot is laid where nobody measured one.

/// How a Kansai line takes its power.
enum KansaiPowerSupply: String, Hashable, Sendable, CaseIterable {
    /// 750 V DC from a third rail: the Osaka Metro (all but the Sakaisuji
    /// Line) and the Kita-Osaka Kyuko, which runs the Midosuji Line's
    /// trains.
    case dc750ThirdRail
    /// 1,500 V DC from overhead wire: Hankyu, Hanshin, Kintetsu's Nara
    /// Line, JR West's conventional lines and the Osaka Metro Sakaisuji
    /// Line, built for Hankyu's trains.
    case dc1500Overhead
}

/// What a train needs of the track, and what a line gives it: the rails'
/// gauge (GameCore's ``RailGauge``) and the power supply.
struct KansaiTraction: Hashable, Sendable {
    let gauge: RailGauge
    let power: KansaiPowerSupply

    /// 1,435 mm, 750 V third rail: the Osaka Metro's and the Kita-Osaka Kyuko's.
    static let metroThirdRail = KansaiTraction(gauge: .standard, power: .dc750ThirdRail)
    /// 1,435 mm, 1,500 V overhead: Hankyu, Hanshin, Kintetsu, the Sakaisuji Line.
    static let standardOverhead = KansaiTraction(gauge: .standard, power: .dc1500Overhead)
    /// 1,067 mm, 1,500 V overhead: JR West's conventional lines (and Nankai).
    static let capeOverhead = KansaiTraction(gauge: .cape, power: .dc1500Overhead)
}

/// Where a line stands against decision 1369's contract.
enum KansaiWave3Scope: String, Hashable, Sendable, CaseIterable {
    case wave3A = "3A"
    case wave3B = "3B"
    case wave3C = "3C"
    /// The contract's two comparison lines (`"wave": "base"`), on sale already.
    case specBase = "base"
    /// On the Kansai map already (`tools/kansai-map/kansai_lines.json`), a
    /// through-running partner of a Wave 3 line, not in the contract.
    case gameExisting = "game"
    /// In neither file yet: a line the work order names, kept here so the
    /// through-running it needs is checked before it is added.
    case outsideSpec = "outside"
}

/// One type of train a line runs.
struct KansaiWave3Stock: Hashable, Sendable {
    /// The series as players and fans know it (`大阪地鐵 400 系`).
    let name: String
    let traction: KansaiTraction
    /// The game's 3D set drawing exactly this series (``Map3DTrainSet``'s
    /// key, `Map3DOsakaMetro30000.key`); `nil` for a series still to be
    /// modelled.
    let modelKey: String?

    var isPending: Bool { modelKey == nil }
}

/// A line's depot: one the game lays already (``RealLineDepotSite``,
/// measured from OpenStreetMap), or one nobody has measured yet. A
/// pending one carries no coordinates at all, only the real depot's name
/// where it is known, so none can be laid from a guess.
enum KansaiWave3Depot: Hashable, Sendable {
    /// ``RealLineDepotSite/english`` of the line's site.
    case measured(english: String)
    /// Still to be surveyed; the real depot's name, `nil` where it is not
    /// yet established which one stables the line's trains.
    case surveyPending(candidate: String?)
}

/// A Kansai line's stock and depot.
struct KansaiWave3StockLine: Hashable, Sendable {
    /// `system:lineID`, as ``LineAcquisition/realLine`` (`osakametro:T`).
    let id: String
    let chinese: String
    let scope: KansaiWave3Scope
    let traction: KansaiTraction
    /// Cars of the line's standard formation.
    let cars: Int
    let fleet: [KansaiWave3Stock]
    /// The existing set drawn for the line until its own series is
    /// modelled, of the same gauge and supply; `nil` when the fleet
    /// already has a model.
    let standInKey: String?
    let depot: KansaiWave3Depot

    var system: String { String(id.prefix { $0 != ":" }) }
    var network: String { String(id.drop { $0 != ":" }.dropFirst()) }
}

/// Two lines whose trains run through from one onto the other.
struct KansaiWave3ThroughPair: Hashable, Sendable {
    let from: String
    let to: String
    /// The station where the two meet.
    let at: String
    /// The contract's `shared` key holding both lines at ``at``; `nil`
    /// where the contract does not cover both lines.
    let sharedKey: String?
    /// Track between the two lines that belongs to neither (Hankyu's
    /// Senri Line between the Sakaisuji Line and the Kyoto Main Line).
    let via: String?
}

enum KansaiWave3RollingStockSpec {
    /// The gauge and supply of every existing set a Kansai line may draw.
    /// The Kyoto Municipal Subway's 20 series is here though no line below
    /// runs it: it shares its name with the Osaka Metro Chuo Line's 20
    /// series (third rail, still to be modelled), and is overhead-wired.
    static let modelTraction: [String: KansaiTraction] = [
        Map3DOsakaMetro30000.key: .metroThirdRail,
        Map3DOsakaMetro400.key: .metroThirdRail,
        Map3DOsakaMetro30000A.key: .metroThirdRail,
        Map3DOsakaMetro20.key: .metroThirdRail,
        Map3DKitaOsaka9000.key: .metroThirdRail,
        Map3DKitaOsaka8000.key: .metroThirdRail,
        Map3DOsakaMetro22.key: .metroThirdRail,
        Map3DOsakaMetro23.key: .metroThirdRail,
        Map3DOsakaMetro25.key: .metroThirdRail,
        Map3DOsakaMetro66.key: .standardOverhead,
        Map3DHankyu2300.key: .standardOverhead,
        Map3DHankyu1000.key: .standardOverhead,
        Map3DHankyu8000.key: .standardOverhead,
        Map3DHankyu9000.key: .standardOverhead,
        Map3DHankyu1300.key: .standardOverhead,
        Map3DHanshin1000.key: .standardOverhead,
        Map3DHanshin5700.key: .standardOverhead,
        Map3DHanshin8000.key: .standardOverhead,
        Map3DKintetsu80000.key: .standardOverhead,
        Map3DKintetsu5820.key: .standardOverhead,
        Map3DKintetsu8A.key: .standardOverhead,
        Map3DKintetsu9020.key: .standardOverhead,
        Map3DKeihan8000.key: .standardOverhead,
        Map3DKeihan3000.key: .standardOverhead,
        Map3DKeihan13000.key: .standardOverhead,
        Map3DKyotoSubway20.key: .standardOverhead,
        Map3DJRWest207.key: .capeOverhead,
        Map3DJRWest223.key: .capeOverhead,
        Map3DJRWest225.key: .capeOverhead,
        Map3DJRWest321.key: .capeOverhead,
        Map3DJRWest323.key: .capeOverhead,
        Map3DJRWest271.key: .capeOverhead,
        Map3DJRWest281.key: .capeOverhead,
        Map3DNankai50000.key: .capeOverhead,
        Map3DNankai12000.key: .capeOverhead,
    ]

    private static func stock(_ name: String, _ traction: KansaiTraction, _ key: String? = nil) -> KansaiWave3Stock {
        KansaiWave3Stock(name: name, traction: traction, modelKey: key)
    }

    // The series, by the traction they need.
    private static let metro30000 = stock("大阪地鐵 30000 系", .metroThirdRail, Map3DOsakaMetro30000.key)
    private static let kitakyu9000 = stock("北大阪急行 9000 形", .metroThirdRail, Map3DKitaOsaka9000.key)
    private static let kitakyu8000 = stock("北大阪急行 8000 形", .metroThirdRail, Map3DKitaOsaka8000.key)
    private static let hankyu2300 = stock("阪急 2300 系", .standardOverhead, Map3DHankyu2300.key)
    private static let hankyu1300 = stock("阪急 1300 系", .standardOverhead, Map3DHankyu1300.key)
    private static let hankyu1000 = stock("阪急 1000 系", .standardOverhead, Map3DHankyu1000.key)
    private static let hanshin1000 = stock("阪神 1000 系", .standardOverhead, Map3DHanshin1000.key)
    private static let kintetsu5820 = stock("近鐵 5820 系", .standardOverhead, Map3DKintetsu5820.key)
    private static let kintetsu9020 = stock("近鐵 9020 系", .standardOverhead, Map3DKintetsu9020.key)
    private static let jr207 = stock("JR 207 系", .capeOverhead, Map3DJRWest207.key)
    private static let jr321 = stock("JR 321 系", .capeOverhead, Map3DJRWest321.key)

    /// Every line, the contract's Wave 3 first, in its order.
    static let lines: [KansaiWave3StockLine] = [
        // Wave 3A.
        KansaiWave3StockLine(
            id: "kitaosaka:NB", chinese: "北大阪急行", scope: .wave3A, traction: .metroThirdRail, cars: 10,
            fleet: [kitakyu9000, kitakyu8000, metro30000], standInKey: nil,
            depot: .surveyPending(candidate: "桃山台車庫")),
        KansaiWave3StockLine(
            id: "hankyu:HKKB", chinese: "阪急神戶線", scope: .wave3A, traction: .standardOverhead, cars: 8,
            fleet: [hankyu1000, stock("阪急 8000 系", .standardOverhead, Map3DHankyu8000.key)], standInKey: nil,
            depot: .surveyPending(candidate: "西宮車庫")),
        KansaiWave3StockLine(
            id: "hankyu:HKTB", chinese: "阪急寶塚線", scope: .wave3A, traction: .standardOverhead, cars: 8,
            fleet: [hankyu1000, stock("阪急 9000 系", .standardOverhead, Map3DHankyu9000.key)], standInKey: nil,
            depot: .surveyPending(candidate: "平井車庫")),
        KansaiWave3StockLine(
            id: "osakametro:T", chinese: "谷町線", scope: .wave3A, traction: .metroThirdRail, cars: 6,
            fleet: [stock("大阪地鐵 22 系", .metroThirdRail, Map3DOsakaMetro22.key), metro30000], standInKey: nil,
            depot: .surveyPending(candidate: "八尾車庫")),
        // Wave 3B.
        KansaiWave3StockLine(
            id: "osakametro:C", chinese: "中央線", scope: .wave3B, traction: .metroThirdRail, cars: 6,
            fleet: [stock("大阪地鐵 400 系", .metroThirdRail, Map3DOsakaMetro400.key),
                    stock("大阪地鐵 30000A 系", .metroThirdRail, Map3DOsakaMetro30000A.key),
                    stock("大阪地鐵 20 系", .metroThirdRail, Map3DOsakaMetro20.key)],
            standInKey: nil, depot: .surveyPending(candidate: "森之宮檢車場")),
        KansaiWave3StockLine(
            id: "jrwest:H", chinese: "JR 學研都市線", scope: .wave3B, traction: .capeOverhead, cars: 7,
            fleet: [jr321, jr207], standInKey: nil, depot: .surveyPending(candidate: nil)),
        KansaiWave3StockLine(
            id: "jrwest:HZ", chinese: "JR 東西線", scope: .wave3B, traction: .capeOverhead, cars: 7,
            fleet: [jr321, jr207], standInKey: nil, depot: .surveyPending(candidate: nil)),
        KansaiWave3StockLine(
            id: "jrwest:G", chinese: "JR 寶塚線", scope: .wave3B, traction: .capeOverhead, cars: 7,
            fleet: [jr321, jr207, stock("JR 223 系", .capeOverhead, Map3DJRWest223.key),
                    stock("JR 225 系", .capeOverhead, Map3DJRWest225.key)],
            standInKey: nil, depot: .surveyPending(candidate: nil)),
        // Wave 3C.
        KansaiWave3StockLine(
            id: "osakametro:Y", chinese: "四橋線", scope: .wave3C, traction: .metroThirdRail, cars: 6,
            fleet: [stock("大阪地鐵 23 系", .metroThirdRail, Map3DOsakaMetro23.key)], standInKey: nil,
            depot: .surveyPending(candidate: "綠木檢車場")),
        // The contract's comparison lines.
        KansaiWave3StockLine(
            id: "hankyu:HK", chinese: "阪急京都線", scope: .specBase, traction: .standardOverhead, cars: 8,
            fleet: [hankyu2300, hankyu1300], standInKey: nil, depot: .surveyPending(candidate: "正雀車庫")),
        KansaiWave3StockLine(
            id: "osakametro:M", chinese: "御堂筋線", scope: .specBase, traction: .metroThirdRail, cars: 10,
            fleet: [metro30000, kitakyu9000], standInKey: nil, depot: .surveyPending(candidate: "中百舌鳥檢車場")),
        // Through-running partners on the map already.
        KansaiWave3StockLine(
            id: "hanshin:HS", chinese: "阪神本線", scope: .gameExisting, traction: .standardOverhead, cars: 6,
            fleet: [hanshin1000, stock("阪神 8000 系", .standardOverhead, Map3DHanshin8000.key), stock("阪神 5700 系", .standardOverhead, Map3DHanshin5700.key)],
            standInKey: nil, depot: .measured(english: "Amagasaki Depot")),
        KansaiWave3StockLine(
            id: "hanshin:HSN", chinese: "阪神難波線", scope: .gameExisting, traction: .standardOverhead,
            cars: 6, fleet: [hanshin1000, kintetsu5820, kintetsu9020], standInKey: nil,
            depot: .surveyPending(candidate: "尼崎車庫（阪神本線）")),
        KansaiWave3StockLine(
            id: "kintetsu:A", chinese: "近鐵難波・奈良線", scope: .gameExisting, traction: .standardOverhead,
            cars: Map3DKintetsu5820.cars,
            fleet: [hanshin1000, stock("近鐵 8A 系", .standardOverhead, Map3DKintetsu8A.key), kintetsu5820, kintetsu9020],
            standInKey: nil, depot: .measured(english: "Saidaiji Depot")),
        // Named by the work order, in neither file yet.
        KansaiWave3StockLine(
            id: "osakametro:K", chinese: "堺筋線", scope: .outsideSpec, traction: .standardOverhead, cars: 8,
            fleet: [stock("大阪地鐵 66 系", .standardOverhead, Map3DOsakaMetro66.key), hankyu1300], standInKey: nil,
            depot: .surveyPending(candidate: "東吉田檢車場")),
        KansaiWave3StockLine(
            id: "osakametro:S", chinese: "千日前線", scope: .outsideSpec, traction: .metroThirdRail, cars: 4,
            fleet: [stock("大阪地鐵 25 系", .metroThirdRail, Map3DOsakaMetro25.key)], standInKey: nil,
            depot: .surveyPending(candidate: nil)),
    ]

    /// The lines whose trains run through onto one another.
    static let throughPairs: [KansaiWave3ThroughPair] = [
        KansaiWave3ThroughPair(from: "kitaosaka:NB", to: "osakametro:M", at: "江坂", sharedKey: "osakametro|江坂", via: nil),
        KansaiWave3ThroughPair(from: "osakametro:K", to: "hankyu:HK", at: "天神橋筋六丁目", sharedKey: nil,
                               via: "阪急千里線 天神橋筋六丁目–淡路"),
        KansaiWave3ThroughPair(from: "kintetsu:A", to: "hanshin:HSN", at: "大阪難波", sharedKey: nil, via: nil),
        KansaiWave3ThroughPair(from: "hanshin:HSN", to: "hanshin:HS", at: "尼崎", sharedKey: nil, via: nil),
        KansaiWave3ThroughPair(from: "jrwest:HZ", to: "jrwest:H", at: "京橋", sharedKey: "jrwest|京橋", via: nil),
        KansaiWave3ThroughPair(from: "jrwest:HZ", to: "jrwest:G", at: "尼崎", sharedKey: "jrwest|尼崎", via: nil),
    ]

    static func line(_ id: String) -> KansaiWave3StockLine? {
        lines.first { $0.id == id }
    }

    /// The series still to be modelled, each once, in the lines' order.
    static var pendingModels: [String] {
        var seen: Set<String> = []
        return lines.flatMap(\.fleet).filter(\.isPending).map(\.name).filter { seen.insert($0).inserted }
    }

    /// The existing sets the lines draw, their own or a stand-in.
    static var reusedModelKeys: Set<String> {
        Set(lines.flatMap { $0.fleet.compactMap(\.modelKey) + [$0.standInKey].compactMap { $0 } })
    }

    /// The sets ``Map3DRealTrains/japanFormation(system:id:name:)`` draws
    /// `line` as today: its main set, its odd-numbered trains' and those
    /// of single runs, each once; empty for a line it has none for.
    static func drawnModelKeys(of line: KansaiWave3StockLine) -> [String] {
        guard let drawn = Map3DRealTrains.japanFormation(system: line.system, id: line.network, name: line.network),
              !drawn.key.isEmpty else { return [] }
        let runs = drawn.runs.keys.sorted().compactMap { drawn.runs[$0]?.key }
        var seen: Set<String> = []
        return ([drawn.key] + [drawn.alternate].compactMap { $0 } + runs).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The lines ``Map3DRealTrains/japanFormation(system:id:name:)`` has no
    /// set for yet.
    static var notYetDrawn: [String] {
        lines.filter { drawnModelKeys(of: $0).isEmpty }.map(\.id)
    }

    /// By line, the series of its fleet the game has a model of but does
    /// not draw on it today (``drawnModelKeys(of:)``): a model in the game
    /// is not yet a model on the line. Lines with none are left out.
    static var modelledButNotDrawn: [String: [String]] {
        var found: [String: [String]] = [:]
        for line in lines {
            let drawn = Set(drawnModelKeys(of: line))
            let names = line.fleet.filter { stock in stock.modelKey.map { !drawn.contains($0) } ?? false }.map(\.name)
            if !names.isEmpty { found[line.id] = names }
        }
        return found
    }

    /// Lines whose system GameCore does not yet lay at a gauge
    /// (``TrackGauge/ofRealLine(_:)`` is `nil`): to be added there before
    /// the line goes on sale.
    static var gaugeNotYetInGame: [String] {
        lines.map(\.id).filter { TrackGauge.ofRealLine($0) == nil }
    }
}

/// Why a line's stock, a through pair or a depot record fails.
enum KansaiWave3StockViolation: Hashable, Sendable {
    case duplicateLine(String)
    case noCars(String)
    case emptyFleet(String)
    case unknownLine(String)
    case unknownModel(line: String, model: String)
    case gaugeMismatch(line: String, stock: String)
    case powerMismatch(line: String, stock: String)
    case throughGaugeMismatch(from: String, to: String)
    case throughPowerMismatch(from: String, to: String)
    /// A depot recorded as measured that the game has no site for.
    case depotSiteMissing(line: String, depot: String)
    /// A depot recorded as pending that the game lays already.
    case depotAlreadyMeasured(line: String)
    /// GameCore lays the line at a gauge other than the record's.
    case gameGaugeDisagrees(line: String)
}

/// Checks ``KansaiWave3RollingStockSpec``: every train fits its line's
/// gauge and supply, every through pair shares both, and every depot is
/// recorded as the game has it.
enum KansaiWave3StockValidator {
    /// Everything wrong with `lines` and `through`, empty when all holds.
    static func violations(lines: [KansaiWave3StockLine] = KansaiWave3RollingStockSpec.lines,
                           through: [KansaiWave3ThroughPair] = KansaiWave3RollingStockSpec.throughPairs)
        -> [KansaiWave3StockViolation] {
        var found: [KansaiWave3StockViolation] = []
        var ids: Set<String> = []
        for line in lines {
            if !ids.insert(line.id).inserted { found.append(.duplicateLine(line.id)) }
            if line.cars <= 0 { found.append(.noCars(line.id)) }
            if line.fleet.isEmpty { found.append(.emptyFleet(line.id)) }
            for stock in line.fleet {
                if let key = stock.modelKey, modelTraction(key) != stock.traction {
                    found.append(.unknownModel(line: line.id, model: key))
                }
                found += fit(stock.traction, named: stock.name, on: line)
            }
            if let key = line.standInKey {
                found += dispatching(key, onto: line)
            }
            // The sets the 3D map draws the line as today, where it draws one.
            for key in KansaiWave3RollingStockSpec.drawnModelKeys(of: line) {
                found += dispatching(key, onto: line)
            }
            if let gauge = TrackGauge.ofRealLine(line.id), gauge.rails != [line.traction.gauge] {
                found.append(.gameGaugeDisagrees(line: line.id))
            }
            found += depotViolations(of: line)
        }
        let byID = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for pair in through {
            guard let from = byID[pair.from] else { found.append(.unknownLine(pair.from)); continue }
            guard let to = byID[pair.to] else { found.append(.unknownLine(pair.to)); continue }
            if from.traction.gauge != to.traction.gauge { found.append(.throughGaugeMismatch(from: pair.from, to: pair.to)) }
            if from.traction.power != to.traction.power { found.append(.throughPowerMismatch(from: pair.from, to: pair.to)) }
        }
        return found
    }

    /// What is wrong with drawing set `key` on line `id`; empty when it fits.
    static func violations(dispatching key: String, onto id: String,
                           lines: [KansaiWave3StockLine] = KansaiWave3RollingStockSpec.lines) -> [KansaiWave3StockViolation] {
        guard let line = lines.first(where: { $0.id == id }) else { return [.unknownLine(id)] }
        return dispatching(key, onto: line)
    }

    private static func modelTraction(_ key: String) -> KansaiTraction? {
        KansaiWave3RollingStockSpec.modelTraction[key]
    }

    private static func dispatching(_ key: String, onto line: KansaiWave3StockLine) -> [KansaiWave3StockViolation] {
        guard let traction = modelTraction(key) else { return [.unknownModel(line: line.id, model: key)] }
        return fit(traction, named: key, on: line)
    }

    private static func fit(_ traction: KansaiTraction, named stock: String, on line: KansaiWave3StockLine)
        -> [KansaiWave3StockViolation] {
        var found: [KansaiWave3StockViolation] = []
        if traction.gauge != line.traction.gauge { found.append(.gaugeMismatch(line: line.id, stock: stock)) }
        if traction.power != line.traction.power { found.append(.powerMismatch(line: line.id, stock: stock)) }
        return found
    }

    private static func depotViolations(of line: KansaiWave3StockLine) -> [KansaiWave3StockViolation] {
        let sites = RealLineDepotSite.sites(of: line.id)
        switch line.depot {
        case .measured(let english):
            return sites.contains { $0.english == english } ? [] : [.depotSiteMissing(line: line.id, depot: english)]
        case .surveyPending:
            return sites.isEmpty ? [] : [.depotAlreadyMeasured(line: line.id)]
        }
    }
}
