// Decision 1501 (TRACTION-POWER-NEUTRAL-SECTION-SPEC): how the railways of
// Taiwan and Japan's five regions draw their power, and what a train does
// where one supply meets another: the AC/DC dead sections a dual-current
// train coasts through with its main circuit breaker open, the phase breaks
// between two substations of the same 25 kV 60 Hz supply (the Taiwan
// Railway's and the Taiwan High Speed Rail's), the frequency boundaries of
// the Shinkansen, the places where an overhead-wire railway meets a
// third-rail metro and no train goes through, and the ends of the wire.
//
// Data and checks only: nothing in the game reads it yet. No train is run,
// no line is sold, no save, golden scenario or GameCore type changes. The
// arithmetic of ``TractionPowerNeutralSectionEngine`` is on whole numbers,
// so every result is the same on every platform.
// `tools/japan-corridor/traction_power_neutral_section_audit.py --check`
// reads the rows of this file and holds them to the same rules in Python;
// `TractionPowerNeutralSectionTests` holds the engine to the reference
// cases at the end of this file.
//
// Every section length, ruling grade, line speed and safe exit speed here is
// a game default (``TractionPowerNeutralSectionSpec/Certainty/gameDefault``),
// not a surveyed value; a boundary whose exact place is not known is
// ``TractionPowerNeutralSectionSpec/Certainty/representative``. Both are in
// ``TractionPowerNeutralSectionSpec/pendingItems``, never guessed as facts.

/// How a line is electrified, or that it is not.
public enum ElectrificationSystem: String, CaseIterable, Hashable, Sendable {
    /// 1,500 V DC overhead wire: the JR conventional lines of Tokyo, Nagoya
    /// and Kansai, the Sanyo Main Line to Shimonoseki, Kintetsu, Hankyu,
    /// Hanshin, Meitetsu, and the metro lines that run through to them.
    case dc1500Overhead
    /// 750 V DC third rail: Osaka Metro's Midosuji, Chuo, Tanimachi,
    /// Yotsubashi and Sennichimae lines, the Kita-Osaka Kyuko, Kintetsu's
    /// Keihanna Line, the Taipei and Kaohsiung metros.
    case dc750ThirdRail
    /// 600 V DC third rail: the Nagoya Municipal Subway's Higashiyama,
    /// Meijo and Meiko lines. Their trains have no pantograph and never run
    /// onto the 1,500 V overhead wire of the Tsurumai, Sakura-dori and
    /// Kamiiida lines or of Meitetsu.
    case dc600ThirdRail
    /// 750 V DC overhead wire of a light railway: the Utsunomiya Light Rail,
    /// the Danhai and Ankeng light rails; Kaohsiung's circular light rail
    /// charges at its stops and has no wire between them.
    case dc750LightRail
    /// 600 V DC overhead wire of a street tramway: most of Japan's trams
    /// (Kumamoto, Hiroshima). Added by decision 1501 beside the ticket's
    /// nine: the 750 V case would be wrong for them.
    case dc600Tramway
    /// 20 kV 50 Hz single-phase AC: JR East's conventional lines north of
    /// the dead sections (Tohoku, Joban, Uetsu) and JR Hokkaido's.
    case ac20k50Hz
    /// 20 kV 60 Hz single-phase AC: JR Kyushu's electrified lines and the
    /// old Hokuriku Main Line north of Tsuruga.
    case ac20k60Hz
    /// 25 kV 50 Hz single-phase AC: the Tohoku, Joetsu and Hokkaido
    /// Shinkansen and the Hokuriku Shinkansen's eastern sections.
    case ac25k50Hz
    /// 25 kV 60 Hz single-phase AC: the Tokaido, Sanyo and Kyushu
    /// Shinkansen, the Taiwan High Speed Rail and the Taiwan Railway's
    /// electrified lines. One supply, yet each substation feeds its own
    /// phase, so neutral sections still part them.
    case ac25k60Hz
    /// No wire: diesel railcars and locomotives, and bi-mode trains on
    /// their engines.
    case nonElectrified

    /// Direct current, alternating current or none.
    public enum Current: String, Hashable, Sendable {
        case dc
        case ac
        case none
    }

    public var current: Current {
        switch self {
        case .dc1500Overhead, .dc750ThirdRail, .dc600ThirdRail, .dc750LightRail, .dc600Tramway: .dc
        case .ac20k50Hz, .ac20k60Hz, .ac25k50Hz, .ac25k60Hz: .ac
        case .nonElectrified: .none
        }
    }

    /// The nominal voltage, 0 with no wire.
    public var volts: Int {
        switch self {
        case .dc1500Overhead: 1_500
        case .dc750ThirdRail, .dc750LightRail: 750
        case .dc600ThirdRail, .dc600Tramway: 600
        case .ac20k50Hz, .ac20k60Hz: 20_000
        case .ac25k50Hz, .ac25k60Hz: 25_000
        case .nonElectrified: 0
        }
    }

    /// The frequency, 0 for direct current and no wire.
    public var hertz: Int {
        switch self {
        case .ac20k50Hz, .ac25k50Hz: 50
        case .ac20k60Hz, .ac25k60Hz: 60
        default: 0
        }
    }

    /// What a train needs to draw from it, `nil` with no wire.
    public var collector: CurrentCollector? {
        switch self {
        case .dc750ThirdRail, .dc600ThirdRail: .thirdRailShoe
        case .nonElectrified: nil
        default: .pantograph
        }
    }
}

/// What a train draws its current with.
public enum CurrentCollector: String, CaseIterable, Hashable, Sendable {
    /// From an overhead wire.
    case pantograph
    /// From a third rail beside the running rails.
    case thirdRailShoe
}

/// Decision 1501: the supplies, boundaries and fleets of the contract.
public enum TractionPowerNeutralSectionSpec {
    /// The decision that wrote it.
    public static let decision = 1501
    /// Its task name.
    public static let task = "TRACTION-POWER-NEUTRAL-SECTION-SPEC"
    /// Whether the game loads it (it does not).
    public static let testDataOnly = true

    public enum Country: String, CaseIterable, Hashable, Sendable {
        case japan
        case taiwan
    }

    /// Who runs a line, as the contract's coverage counts them.
    public enum Category: String, CaseIterable, Hashable, Sendable {
        /// A JR conventional line.
        case jr
        /// A Shinkansen line.
        case shinkansen
        /// A Japanese private railway.
        case privateRailway
        /// A metro or subway.
        case metro
        /// A light railway or tramway.
        case lightRail
        /// The Taiwan Railway.
        case tra
        /// The Taiwan High Speed Rail.
        case thsr
    }

    /// How sure a value is.
    public enum Certainty: String, CaseIterable, Hashable, Sendable {
        /// Read from public sources.
        case verified
        /// The right kind of place on the right line; the exact spot is not
        /// known and the row stands for every one like it.
        case representative
        /// Chosen for the game, not measured.
        case gameDefault
    }

    /// What kind of meeting of two supplies a boundary is.
    public enum BoundaryKind: String, CaseIterable, Hashable, Sendable {
        /// Direct current on one side, alternating on the other: a dead
        /// section a dual-current train coasts through, its main circuit
        /// breaker open while it changes over.
        case acDcDeadSection
        /// The same alternating supply fed from two substations in different
        /// phases.
        case phaseBreak
        /// The same alternating voltage at 50 Hz on one side and 60 Hz on
        /// the other.
        case frequencyBoundary
        /// An overhead-wire railway meets a third-rail one (or two voltages
        /// of third rail meet): no train goes through.
        case nonTraversable
        /// The wire ends: past it only a train with its own engine runs.
        case electrifiedEnd
    }

    /// How a train gets past a boundary.
    public enum PassageMethod: String, CaseIterable, Hashable, Sendable {
        /// The driver shuts off power at the warning sign and coasts.
        case driverNotchOff
        /// The train's own equipment shuts off power over the section from
        /// signals in the track, and the train coasts.
        case automaticOnboard
        /// Switches on the ground change the section's feed as the train
        /// passes (the Shinkansen's changeover sections); the train keeps
        /// power but for a fraction of a second and does not coast.
        case groundSwitchedChangeover
        /// Only a train with its own engine goes on: nothing to switch.
        case selfPoweredOnly
        /// No train goes through.
        case notPassable
    }

    /// The resistance a coasting train meets, in thousandths of a per mille
    /// of its weight: `a + b·V + c·V²/100`, `V` in km/h. The form is the
    /// running-resistance formula Japanese railways use; the coefficients
    /// are game defaults chosen so a class's coasting deceleration is of the
    /// right size (a 16-car Shinkansen at 300 km/h meets 10 ‰).
    public enum RunningResistance: String, CaseIterable, Hashable, Sendable {
        case commuterEMU
        case intercityEMU
        case metro
        case tram
        case highSpeed
        case locomotiveHauled
        case dieselRailcar

        public var a: Int {
            switch self {
            case .commuterEMU: 1_600
            case .intercityEMU: 1_400
            case .metro: 1_800
            case .tram: 2_500
            case .highSpeed: 1_000
            case .locomotiveHauled: 2_000
            case .dieselRailcar: 1_800
            }
        }

        public var b: Int {
            switch self {
            case .commuterEMU: 20
            case .intercityEMU: 18
            case .metro: 25
            case .tram: 30
            case .highSpeed: 12
            case .locomotiveHauled: 20
            case .dieselRailcar: 22
            }
        }

        public var c: Int {
            switch self {
            case .commuterEMU: 25
            case .intercityEMU: 20
            case .metro: 30
            case .tram: 40
            case .highSpeed: 6
            case .locomotiveHauled: 30
            case .dieselRailcar: 28
            }
        }
    }

    /// A real line and its supply.
    public struct LineSupply: Hashable, Sendable {
        public let id: String
        public let nameJA: String
        public let nameZH: String
        public let country: Country
        public let category: Category
        public let system: ElectrificationSystem
    }

    /// A place where two supplies meet.
    public struct BoundarySection: Hashable, Sendable {
        public let id: String
        public let nameJA: String
        public let nameZH: String
        public let country: Country
        public let category: Category
        /// The line the boundary is on.
        public let line: String
        /// The two stations it lies between, side A's first (one station
        /// where the meeting is at a station).
        public let between: [String]
        public let sideA: ElectrificationSystem
        public let sideB: ElectrificationSystem
        public let kind: BoundaryKind
        public let passage: PassageMethod
        /// How much unpowered wire a train coasts under, 0 where it does
        /// not coast.
        public let neutralSectionMetres: Int
        /// The ruling grade from side A to side B, in tenths of a per mille,
        /// positive uphill.
        public let gradeTenthsPermille: Int
        /// The fastest a train may enter it.
        public let lineSpeedKmh: Int
        /// The slowest a coasting train may leave it: below this the
        /// contract counts it as at risk of stalling under a dead wire.
        public let minimumExitKmh: Int
        /// How sure its place is.
        public let location: Certainty
        /// How sure its length, grade and speeds are.
        public let geometry: Certainty

        /// Whether a train coasts through it with power off.
        public var requiresCoasting: Bool {
            passage == .driverNotchOff || passage == .automaticOnboard
        }

        /// Its two systems.
        public var systems: Set<ElectrificationSystem> { [sideA, sideB] }
    }

    /// What a family of trains can draw its power from.
    public struct TractionProfile: Hashable, Sendable {
        public let id: String
        public let nameZH: String
        /// Real series of the family.
        public let examples: [String]
        /// The game's model keys of those series (`Map3D…` keys and decision
        /// 1483's Nagoya keys), empty where the game has none yet.
        public let modelKeys: [String]
        /// The wires it can draw from.
        public let systems: Set<ElectrificationSystem>
        public let collectors: Set<CurrentCollector>
        /// Whether it carries its own engine.
        public let selfPowered: Bool
        public let resistance: RunningResistance
        /// Its mass with the rotating parts counted, as a percentage of its
        /// static mass.
        public let rotatingMassPercent: Int
        public let maxKmh: Int
        /// Its usual length, which a coasting train adds to the section
        /// (its last pantograph must clear the section too).
        public let lengthMetres: Int

        /// Whether it takes its power from `system`: from its wire, or with
        /// no wire from its own engine (a diesel under a wire runs, but does
        /// not draw from it).
        public func drawsPower(from system: ElectrificationSystem) -> Bool {
            system == .nonElectrified ? selfPowered : systems.contains(system)
        }
    }

    /// One case the engine is held to, in both Swift and Python.
    public struct ReferenceCase: Hashable, Sendable {
        public let id: String
        public let profile: String
        public let boundary: String
        public let fromSideA: Bool
        public let entryKmh: Int
        public let poweredInside: Bool
        /// A what-if grade the train meets instead of the boundary's, in
        /// tenths of a per mille, `nil` for the boundary's own.
        public let gradeOverride: Int?
        public let expected: String

        public init(id: String, profile: String, boundary: String, fromSideA: Bool, entryKmh: Int,
                    poweredInside: Bool, gradeOverride: Int? = nil, expected: String) {
            self.id = id
            self.profile = profile
            self.boundary = boundary
            self.fromSideA = fromSideA
            self.entryKmh = entryKmh
            self.poweredInside = poweredInside
            self.gradeOverride = gradeOverride
            self.expected = expected
        }
    }

    /// Something the contract has not settled.
    public struct PendingItem: Hashable, Sendable, Comparable {
        public let scope: String
        public let field: String

        public static func < (lhs: PendingItem, rhs: PendingItem) -> Bool {
            (lhs.scope, lhs.field) < (rhs.scope, rhs.field)
        }
    }

    // MARK: Limits the rows are held to

    /// A coasting phase break's length range, in metres (game defaults).
    public static let phaseBreakMetres = 40...100
    /// A coasting AC/DC dead section's length range, in metres (game
    /// defaults).
    public static let acDcDeadSectionMetres = 300...500
    /// Every boundary's grade, in tenths of a per mille, at most this steep.
    public static let maxGradeTenthsPermille = 400
    /// The range of rotating-mass percentages a profile may have.
    public static let rotatingMassPercent = 100...130
    /// The boundary rows' count range the contract asks for.
    public static let boundaryCount = 12...16

    // MARK: Rows

    private static func line(_ id: String, _ ja: String, _ zh: String, _ country: Country, _ category: Category, _ system: ElectrificationSystem) -> LineSupply {
        LineSupply(id: id, nameJA: ja, nameZH: zh, country: country, category: category, system: system)
    }

    /// Real lines and their supplies: at least one of every system.
    public static let lines: [LineSupply] = [
        line("tokaido-main", "東海道本線", "東海道本線", .japan, .jr, .dc1500Overhead),
        line("sanyo-main", "山陽本線（下関まで）", "山陽本線（至下關）", .japan, .jr, .dc1500Overhead),
        line("kintetsu-nara", "近鉄奈良線", "近鐵奈良線", .japan, .privateRailway, .dc1500Overhead),
        line("hankyu-kobe", "阪急神戸線", "阪急神戶線", .japan, .privateRailway, .dc1500Overhead),
        line("hanshin-main", "阪神本線", "阪神本線", .japan, .privateRailway, .dc1500Overhead),
        line("meitetsu-nagoya", "名鉄名古屋本線", "名鐵名古屋本線", .japan, .privateRailway, .dc1500Overhead),
        line("osaka-metro-sakaisuji", "大阪メトロ堺筋線", "大阪地鐵堺筋線", .japan, .metro, .dc1500Overhead),
        line("nagoya-tsurumai", "名古屋市営地下鉄鶴舞線", "名古屋市營地下鐵鶴舞線", .japan, .metro, .dc1500Overhead),
        line("osaka-metro-midosuji", "大阪メトロ御堂筋線", "大阪地鐵御堂筋線", .japan, .metro, .dc750ThirdRail),
        line("osaka-metro-chuo", "大阪メトロ中央線", "大阪地鐵中央線", .japan, .metro, .dc750ThirdRail),
        line("kintetsu-keihanna", "近鉄けいはんな線", "近鐵京阪奈線", .japan, .privateRailway, .dc750ThirdRail),
        line("taipei-metro-bannan", "台北捷運板南線", "台北捷運板南線", .taiwan, .metro, .dc750ThirdRail),
        line("kaohsiung-metro-red", "高雄捷運紅線", "高雄捷運紅線", .taiwan, .metro, .dc750ThirdRail),
        line("nagoya-higashiyama", "名古屋市営地下鉄東山線", "名古屋市營地下鐵東山線", .japan, .metro, .dc600ThirdRail),
        line("nagoya-meijo", "名古屋市営地下鉄名城線", "名古屋市營地下鐵名城線", .japan, .metro, .dc600ThirdRail),
        line("utsunomiya-lrt", "宇都宮ライトレール", "宇都宮輕軌", .japan, .lightRail, .dc750LightRail),
        line("danhai-lrt", "淡海ライトレール", "淡海輕軌", .taiwan, .lightRail, .dc750LightRail),
        line("kaohsiung-lrt", "高雄ライトレール", "高雄輕軌", .taiwan, .lightRail, .dc750LightRail),
        line("kumamoto-tram", "熊本市電", "熊本市電", .japan, .lightRail, .dc600Tramway),
        line("joban-north", "常磐線（藤代以北）", "常磐線（藤代以北）", .japan, .jr, .ac20k50Hz),
        line("tohoku-main-north", "東北本線（黒磯以北）", "東北本線（黑磯以北）", .japan, .jr, .ac20k50Hz),
        line("kagoshima-main", "鹿児島本線", "鹿兒島本線", .japan, .jr, .ac20k60Hz),
        line("hapiline-fukui", "ハピラインふくい線", "幸福線福井線", .japan, .jr, .ac20k60Hz),
        line("tohoku-shinkansen", "東北新幹線", "東北新幹線", .japan, .shinkansen, .ac25k50Hz),
        line("hokuriku-shinkansen-east", "北陸新幹線（高崎–軽井沢）", "北陸新幹線（高崎–輕井澤）", .japan, .shinkansen, .ac25k50Hz),
        line("tokaido-shinkansen", "東海道新幹線", "東海道新幹線", .japan, .shinkansen, .ac25k60Hz),
        line("sanyo-shinkansen", "山陽新幹線", "山陽新幹線", .japan, .shinkansen, .ac25k60Hz),
        line("kyushu-shinkansen", "九州新幹線", "九州新幹線", .japan, .shinkansen, .ac25k60Hz),
        line("thsr", "台湾高速鉄道", "台灣高鐵", .taiwan, .thsr, .ac25k60Hz),
        line("tra-western-trunk", "台湾鉄路 西部幹線", "臺鐵西部幹線", .taiwan, .tra, .ac25k60Hz),
        line("sanin-main-west", "山陰本線（城崎温泉以西）", "山陰本線（城崎溫泉以西）", .japan, .jr, .nonElectrified),
        line("tra-pingxi", "台湾鉄路 平渓線", "臺鐵平溪線", .taiwan, .tra, .nonElectrified),
    ]

    /// The boundaries: AC/DC dead sections, phase and frequency breaks, the
    /// places no train goes through, and the ends of the wire.
    public static let boundaries: [BoundarySection] = [
        BoundarySection(id: "moji", nameJA: "門司デッドセクション", nameZH: "門司交直流死區", country: .japan, category: .jr, line: "鹿児島本線", between: ["下関", "門司"], sideA: .dc1500Overhead, sideB: .ac20k60Hz, kind: .acDcDeadSection, passage: .driverNotchOff, neutralSectionMetres: 400, gradeTenthsPermille: 50, lineSpeedKmh: 85, minimumExitKmh: 10, location: .verified, geometry: .gameDefault),
        BoundarySection(id: "toride-fujishiro", nameJA: "取手–藤代デッドセクション", nameZH: "取手–藤代交直流死區", country: .japan, category: .jr, line: "常磐線", between: ["取手", "藤代"], sideA: .dc1500Overhead, sideB: .ac20k50Hz, kind: .acDcDeadSection, passage: .driverNotchOff, neutralSectionMetres: 400, gradeTenthsPermille: 0, lineSpeedKmh: 120, minimumExitKmh: 10, location: .verified, geometry: .gameDefault),
        BoundarySection(id: "tsuruga-minamiimajo", nameJA: "敦賀–南今庄デッドセクション", nameZH: "敦賀–南今庄交直流死區", country: .japan, category: .jr, line: "北陸本線（ハピラインふくい線）", between: ["敦賀", "南今庄"], sideA: .dc1500Overhead, sideB: .ac20k60Hz, kind: .acDcDeadSection, passage: .driverNotchOff, neutralSectionMetres: 350, gradeTenthsPermille: 115, lineSpeedKmh: 120, minimumExitKmh: 10, location: .verified, geometry: .gameDefault),
        BoundarySection(id: "fujikawa", nameJA: "富士川 切替セクション", nameZH: "富士川切換區間", country: .japan, category: .shinkansen, line: "東海道新幹線", between: ["新富士", "静岡"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .groundSwitchedChangeover, neutralSectionMetres: 0, gradeTenthsPermille: 0, lineSpeedKmh: 285, minimumExitKmh: 0, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "karuizawa-sakudaira", nameJA: "軽井沢–佐久平 異周波切替", nameZH: "輕井澤–佐久平異頻切換", country: .japan, category: .shinkansen, line: "北陸新幹線", between: ["軽井沢", "佐久平"], sideA: .ac25k50Hz, sideB: .ac25k60Hz, kind: .frequencyBoundary, passage: .groundSwitchedChangeover, neutralSectionMetres: 0, gradeTenthsPermille: 0, lineSpeedKmh: 260, minimumExitKmh: 0, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "tra-shulin", nameJA: "樹林 き電区分", nameZH: "樹林分相區", country: .taiwan, category: .tra, line: "縱貫線", between: ["樹林", "山佳"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .driverNotchOff, neutralSectionMetres: 60, gradeTenthsPermille: 60, lineSpeedKmh: 110, minimumExitKmh: 10, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "tra-qidu", nameJA: "七堵 き電区分", nameZH: "七堵分相區", country: .taiwan, category: .tra, line: "縱貫線", between: ["八堵", "七堵"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .driverNotchOff, neutralSectionMetres: 60, gradeTenthsPermille: 80, lineSpeedKmh: 90, minimumExitKmh: 10, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "tra-hsinchu", nameJA: "新竹 き電区分", nameZH: "新竹分相區", country: .taiwan, category: .tra, line: "縱貫線", between: ["竹北", "新竹"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .driverNotchOff, neutralSectionMetres: 60, gradeTenthsPermille: 0, lineSpeedKmh: 130, minimumExitKmh: 10, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "tra-changhua", nameJA: "彰化 き電区分", nameZH: "彰化分相區", country: .taiwan, category: .tra, line: "縱貫線", between: ["彰化", "花壇"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .driverNotchOff, neutralSectionMetres: 60, gradeTenthsPermille: 30, lineSpeedKmh: 130, minimumExitKmh: 10, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "tra-xinzuoying", nameJA: "新左営 き電区分", nameZH: "新左營分相區", country: .taiwan, category: .tra, line: "縱貫線", between: ["新左營", "左營"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .driverNotchOff, neutralSectionMetres: 60, gradeTenthsPermille: -20, lineSpeedKmh: 100, minimumExitKmh: 10, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "tra-hualien", nameJA: "花蓮 き電区分", nameZH: "花蓮分相區", country: .taiwan, category: .tra, line: "北迴線", between: ["北埔", "花蓮"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .driverNotchOff, neutralSectionMetres: 60, gradeTenthsPermille: 100, lineSpeedKmh: 110, minimumExitKmh: 10, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "thsr-hsinchu-miaoli", nameJA: "台湾高鉄 新竹–苗栗 き電区分", nameZH: "高鐵新竹–苗栗分相區", country: .taiwan, category: .thsr, line: "台灣高鐵", between: ["新竹", "苗栗"], sideA: .ac25k60Hz, sideB: .ac25k60Hz, kind: .phaseBreak, passage: .automaticOnboard, neutralSectionMetres: 80, gradeTenthsPermille: 20, lineSpeedKmh: 300, minimumExitKmh: 30, location: .representative, geometry: .gameDefault),
        BoundarySection(id: "ikoma", nameJA: "生駒（けいはんな線｜奈良線）", nameZH: "生駒（京阪奈線｜奈良線）", country: .japan, category: .privateRailway, line: "近鉄けいはんな線・奈良線", between: ["生駒"], sideA: .dc750ThirdRail, sideB: .dc1500Overhead, kind: .nonTraversable, passage: .notPassable, neutralSectionMetres: 0, gradeTenthsPermille: 0, lineSpeedKmh: 0, minimumExitKmh: 0, location: .verified, geometry: .verified),
        BoundarySection(id: "nagoya-fushimi", nameJA: "伏見（東山線｜鶴舞線）", nameZH: "伏見（東山線｜鶴舞線）", country: .japan, category: .metro, line: "名古屋市営地下鉄東山線・鶴舞線", between: ["伏見"], sideA: .dc600ThirdRail, sideB: .dc1500Overhead, kind: .nonTraversable, passage: .notPassable, neutralSectionMetres: 0, gradeTenthsPermille: 0, lineSpeedKmh: 0, minimumExitKmh: 0, location: .verified, geometry: .verified),
        BoundarySection(id: "sandiaoling", nameJA: "三貂嶺（宜蘭線｜平渓線）", nameZH: "三貂嶺（宜蘭線｜平溪線）", country: .taiwan, category: .tra, line: "宜蘭線・平溪線", between: ["三貂嶺"], sideA: .ac25k60Hz, sideB: .nonElectrified, kind: .electrifiedEnd, passage: .selfPoweredOnly, neutralSectionMetres: 0, gradeTenthsPermille: 0, lineSpeedKmh: 0, minimumExitKmh: 0, location: .verified, geometry: .verified),
        BoundarySection(id: "kinosakionsen", nameJA: "城崎温泉（電化区間終端）", nameZH: "城崎溫泉（電化區間終點）", country: .japan, category: .jr, line: "山陰本線", between: ["城崎温泉"], sideA: .dc1500Overhead, sideB: .nonElectrified, kind: .electrifiedEnd, passage: .selfPoweredOnly, neutralSectionMetres: 0, gradeTenthsPermille: 0, lineSpeedKmh: 0, minimumExitKmh: 0, location: .verified, geometry: .verified),
    ]

    /// The fleets, by what they can draw from.
    public static let profiles: [TractionProfile] = [
        TractionProfile(id: "dc1500-emu", nameZH: "直流 1,500 V 架空線電聯車", examples: ["JR西日本 223系・225系", "JR東海 315系", "阪急 1000系", "近鉄 8A系", "名鉄 3300系", "大阪メトロ 66系（堺筋線）"], modelKeys: ["jrWest223", "jrWest225", "hankyu1000", "kintetsu8A", "osakaMetro66", "nagoya-wave1/meitetsu-3300-general"], systems: [.dc1500Overhead], collectors: [.pantograph], selfPowered: false, resistance: .commuterEMU, rotatingMassPercent: 108, maxKmh: 130, lengthMetres: 160),
        TractionProfile(id: "third-rail-750", nameZH: "750 V 第三軌電聯車", examples: ["大阪メトロ 30000系・30000A系・20系・25系", "北大阪急行 9000形", "近鉄 7000系（けいはんな線）", "台北捷運 C381 型", "高雄捷運 C301 型"], modelKeys: ["osakaMetro30000", "osakaMetro25", "kitaOsaka9000"], systems: [.dc750ThirdRail], collectors: [.thirdRailShoe], selfPowered: false, resistance: .metro, rotatingMassPercent: 110, maxKmh: 95, lengthMetres: 190),
        TractionProfile(id: "third-rail-600", nameZH: "600 V 第三軌電聯車（名古屋）", examples: ["名古屋市営地下鉄 N1000形（東山線）", "名古屋市営地下鉄 2000形（名城線）"], modelKeys: ["nagoya-wave1/nagoya-subway-n1000", "nagoya-wave1/nagoya-subway-2000"], systems: [.dc600ThirdRail], collectors: [.thirdRailShoe], selfPowered: false, resistance: .metro, rotatingMassPercent: 110, maxKmh: 65, lengthMetres: 95),
        TractionProfile(id: "light-rail-750", nameZH: "750 V 輕軌列車", examples: ["宇都宮ライトレール HU300形", "淡海輕軌列車", "安坑輕軌列車", "高雄輕軌列車"], modelKeys: ["danhaiLRT", "ankengLRT"], systems: [.dc750LightRail], collectors: [.pantograph], selfPowered: false, resistance: .tram, rotatingMassPercent: 110, maxKmh: 70, lengthMetres: 35),
        TractionProfile(id: "tram-600", nameZH: "600 V 路面電車", examples: ["熊本市電 0800形", "広島電鉄 5000形"], modelKeys: ["kumamotoTram"], systems: [.dc600Tramway], collectors: [.pantograph], selfPowered: false, resistance: .tram, rotatingMassPercent: 110, maxKmh: 40, lengthMetres: 30),
        TractionProfile(id: "acdc-60hz-emu", nameZH: "交直流電聯車（直流 1,500 V＋交流 20 kV 60 Hz）", examples: ["JR九州 415系1500番台", "521系"], modelKeys: [], systems: [.dc1500Overhead, .ac20k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .intercityEMU, rotatingMassPercent: 108, maxKmh: 110, lengthMetres: 80),
        TractionProfile(id: "acdc-50hz-emu", nameZH: "交直流電聯車（直流 1,500 V＋交流 20 kV 50 Hz）", examples: ["JR東日本 E531系", "E501系"], modelKeys: [], systems: [.dc1500Overhead, .ac20k50Hz], collectors: [.pantograph], selfPowered: false, resistance: .commuterEMU, rotatingMassPercent: 108, maxKmh: 130, lengthMetres: 300),
        TractionProfile(id: "triple-current-locomotive", nameZH: "交直流三電源電力機車（貨物）", examples: ["JR貨物 EH500形", "EF510形"], modelKeys: [], systems: [.dc1500Overhead, .ac20k50Hz, .ac20k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .locomotiveHauled, rotatingMassPercent: 104, maxKmh: 110, lengthMetres: 500),
        TractionProfile(id: "kyushu-ac60-emu", nameZH: "交流 20 kV 60 Hz 電聯車（JR九州）", examples: ["JR九州 813系・815系・817系", "885系", "787系", "883系"], modelKeys: ["kyushu815", "kyushu885", "kyushu787", "kyushu883"], systems: [.ac20k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .intercityEMU, rotatingMassPercent: 108, maxKmh: 130, lengthMetres: 120),
        TractionProfile(id: "shinkansen-60hz", nameZH: "新幹線 25 kV 60 Hz", examples: ["N700S", "N700系（九州 8両）", "500系", "700系", "N700S（かもめ）"], modelKeys: ["n700s", "kyushuN700", "shinkansen500", "series700", "n700sKamome"], systems: [.ac25k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .highSpeed, rotatingMassPercent: 106, maxKmh: 300, lengthMetres: 404),
        TractionProfile(id: "shinkansen-dual-frequency", nameZH: "新幹線 25 kV 50／60 Hz 雙頻", examples: ["E7系", "W7系"], modelKeys: [], systems: [.ac25k50Hz, .ac25k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .highSpeed, rotatingMassPercent: 106, maxKmh: 260, lengthMetres: 300),
        TractionProfile(id: "shinkansen-50hz", nameZH: "新幹線 25 kV 50 Hz", examples: ["E5系"], modelKeys: [], systems: [.ac25k50Hz], collectors: [.pantograph], selfPowered: false, resistance: .highSpeed, rotatingMassPercent: 106, maxKmh: 320, lengthMetres: 253),
        TractionProfile(id: "tra-ac25-emu", nameZH: "臺鐵 25 kV 60 Hz 電聯車與電力機車", examples: ["EMU3000 型", "EMU900 型", "EMU800 型", "TEMU2000 普悠瑪號", "EMU100 型", "E500 型推拉式"], modelKeys: ["emu3000", "EMU100"], systems: [.ac25k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .intercityEMU, rotatingMassPercent: 108, maxKmh: 130, lengthMetres: 240),
        TractionProfile(id: "thsr-700t", nameZH: "台灣高鐵 700T", examples: ["700T 型"], modelKeys: ["highSpeed"], systems: [.ac25k60Hz], collectors: [.pantograph], selfPowered: false, resistance: .highSpeed, rotatingMassPercent: 106, maxKmh: 300, lengthMetres: 304),
        TractionProfile(id: "diesel", nameZH: "柴油客車與柴聯車", examples: ["JR九州 キハ200系", "JR西日本 キハ47形（山陰本線）", "臺鐵 DR1000 型", "DR3100 型"], modelKeys: ["kyushuKiha200"], systems: [], collectors: [], selfPowered: true, resistance: .dieselRailcar, rotatingMassPercent: 106, maxKmh: 110, lengthMetres: 60),
    ]

    /// The cases the engine must answer the same in Swift and Python
    /// (``TractionPowerNeutralSectionEngine/verdictCode(_:)``).
    public static let referenceCases: [ReferenceCase] = [
        ReferenceCase(id: "moji-415-clear", profile: "acdc-60hz-emu", boundary: "moji", fromSideA: true, entryKmh: 70, poweredInside: false, expected: "clear:62"),
        ReferenceCase(id: "moji-415-slow", profile: "acdc-60hz-emu", boundary: "moji", fromSideA: true, entryKmh: 25, poweredInside: false, expected: "accelerate:30"),
        ReferenceCase(id: "moji-eh500-clear", profile: "triple-current-locomotive", boundary: "moji", fromSideA: false, entryKmh: 60, poweredInside: false, expected: "clear:61"),
        ReferenceCase(id: "moji-815-blocked", profile: "kyushu-ac60-emu", boundary: "moji", fromSideA: false, entryKmh: 60, poweredInside: false, expected: "blocked:unsupportedVoltage-1500"),
        ReferenceCase(id: "moji-223-blocked", profile: "dc1500-emu", boundary: "moji", fromSideA: true, entryKmh: 60, poweredInside: false, expected: "blocked:missingACTransformer"),
        ReferenceCase(id: "moji-415-powered", profile: "acdc-60hz-emu", boundary: "moji", fromSideA: true, entryKmh: 70, poweredInside: true, expected: "powered"),
        ReferenceCase(id: "toride-e531-overspeed", profile: "acdc-50hz-emu", boundary: "toride-fujishiro", fromSideA: true, entryKmh: 125, poweredInside: false, expected: "overspeed:120"),
        ReferenceCase(id: "toride-415-frequency", profile: "acdc-60hz-emu", boundary: "toride-fujishiro", fromSideA: true, entryKmh: 90, poweredInside: false, expected: "blocked:unsupportedFrequency-50"),
        ReferenceCase(id: "tsuruga-521-stopped", profile: "acdc-60hz-emu", boundary: "tsuruga-minamiimajo", fromSideA: true, entryKmh: 0, poweredInside: false, expected: "accelerate:39"),
        ReferenceCase(id: "tsuruga-eh500-heavy", profile: "triple-current-locomotive", boundary: "tsuruga-minamiimajo", fromSideA: true, entryKmh: 40, poweredInside: false, expected: "accelerate:57"),
        ReferenceCase(id: "fujikawa-n700s", profile: "shinkansen-60hz", boundary: "fujikawa", fromSideA: true, entryKmh: 285, poweredInside: false, expected: "groundSwitched"),
        ReferenceCase(id: "karuizawa-e7", profile: "shinkansen-dual-frequency", boundary: "karuizawa-sakudaira", fromSideA: true, entryKmh: 260, poweredInside: false, expected: "groundSwitched"),
        ReferenceCase(id: "karuizawa-e5-blocked", profile: "shinkansen-50hz", boundary: "karuizawa-sakudaira", fromSideA: true, entryKmh: 260, poweredInside: false, expected: "blocked:unsupportedFrequency-60"),
        ReferenceCase(id: "qidu-emu3000-clear", profile: "tra-ac25-emu", boundary: "tra-qidu", fromSideA: true, entryKmh: 80, poweredInside: false, expected: "clear:74"),
        ReferenceCase(id: "qidu-emu3000-slow", profile: "tra-ac25-emu", boundary: "tra-qidu", fromSideA: true, entryKmh: 20, poweredInside: false, expected: "accelerate:29"),
        ReferenceCase(id: "hualien-emu-uphill-stall", profile: "tra-ac25-emu", boundary: "tra-hualien", fromSideA: true, entryKmh: 15, poweredInside: false, expected: "accelerate:31"),
        ReferenceCase(id: "xinzuoying-downhill", profile: "tra-ac25-emu", boundary: "tra-xinzuoying", fromSideA: true, entryKmh: 15, poweredInside: false, expected: "clear:15"),
        ReferenceCase(id: "hsinchu-emu-powered", profile: "tra-ac25-emu", boundary: "tra-hsinchu", fromSideA: true, entryKmh: 100, poweredInside: true, expected: "powered"),
        ReferenceCase(id: "thsr-700t-clear", profile: "thsr-700t", boundary: "thsr-hsinchu-miaoli", fromSideA: true, entryKmh: 300, poweredInside: false, expected: "clear:298"),
        ReferenceCase(id: "thsr-700t-crawl", profile: "thsr-700t", boundary: "thsr-hsinchu-miaoli", fromSideA: true, entryKmh: 10, poweredInside: false, expected: "accelerate:35"),
        ReferenceCase(id: "moji-eh500-steep-what-if", profile: "triple-current-locomotive", boundary: "moji", fromSideA: true, entryKmh: 40, poweredInside: false, gradeOverride: 300, expected: "prohibited:88"),
        ReferenceCase(id: "moji-diesel-own-engine", profile: "diesel", boundary: "moji", fromSideA: true, entryKmh: 40, poweredInside: false, expected: "selfPowered"),
        ReferenceCase(id: "fujikawa-n700s-overspeed", profile: "shinkansen-60hz", boundary: "fujikawa", fromSideA: true, entryKmh: 300, poweredInside: false, expected: "overspeed:285"),
        ReferenceCase(id: "ikoma-keihanna", profile: "third-rail-750", boundary: "ikoma", fromSideA: true, entryKmh: 30, poweredInside: false, expected: "blocked:missingPantograph,unsupportedVoltage-1500,boundaryClosed"),
        ReferenceCase(id: "ikoma-8a", profile: "dc1500-emu", boundary: "ikoma", fromSideA: false, entryKmh: 30, poweredInside: false, expected: "blocked:missingThirdRailShoe,unsupportedVoltage-750,boundaryClosed"),
        ReferenceCase(id: "fushimi-n1000", profile: "third-rail-600", boundary: "nagoya-fushimi", fromSideA: true, entryKmh: 30, poweredInside: false, expected: "blocked:missingPantograph,unsupportedVoltage-1500,boundaryClosed"),
        ReferenceCase(id: "sandiaoling-emu", profile: "tra-ac25-emu", boundary: "sandiaoling", fromSideA: true, entryKmh: 30, poweredInside: false, expected: "blocked:needsSelfPower"),
        ReferenceCase(id: "sandiaoling-diesel", profile: "diesel", boundary: "sandiaoling", fromSideA: true, entryKmh: 30, poweredInside: false, expected: "selfPowered"),
        ReferenceCase(id: "kinosaki-diesel", profile: "diesel", boundary: "kinosakionsen", fromSideA: false, entryKmh: 40, poweredInside: false, expected: "selfPowered"),
    ]

    /// What the contract has not settled: every game-default geometry and
    /// every representative place, and the items below.
    public static let extraPendingItems: [PendingItem] = [
        PendingItem(scope: "tra", field: "phaseBreakLocations"),
        PendingItem(scope: "thsr", field: "phaseBreakLocations"),
        PendingItem(scope: "thsr", field: "passageMethod"),
        PendingItem(scope: "hokuriku-shinkansen", field: "frequencyChangeovers"),
    ]

    /// Everything pending, sorted.
    public static var pendingItems: [PendingItem] {
        var items = extraPendingItems
        for boundary in boundaries {
            if boundary.location != .verified { items.append(PendingItem(scope: boundary.id, field: "location")) }
            if boundary.geometry != .verified { items.append(PendingItem(scope: boundary.id, field: "geometry")) }
        }
        return items.sorted()
    }

    // MARK: Lookups

    public static func boundary(id: String) -> BoundarySection? {
        boundaries.first { $0.id == id }
    }

    public static func profile(id: String) -> TractionProfile? {
        profiles.first { $0.id == id }
    }

    public static func lines(on system: ElectrificationSystem) -> [LineSupply] {
        lines.filter { $0.system == system }
    }

    // MARK: Checks

    /// Something a row breaks.
    public enum Problem: Hashable, Sendable {
        case duplicateLine(String)
        case duplicateBoundary(String)
        case duplicateBoundaryPlace(String)
        case duplicateProfile(String)
        case duplicateCase(String)
        case systemWithoutLine(ElectrificationSystem)
        case systemWithoutProfile(ElectrificationSystem)
        case categoryWithoutLine(Category)
        case categoryWithoutBoundary(Category)
        case kindMismatch(String)
        case passageMismatch(String)
        case sectionLength(String)
        case grade(String)
        case speeds(String)
        case between(String)
        case geometryCertainty(String)
        case nobodyCrosses(String)
        case nobodyBlocked(String)
        case boundaryCount(Int)
        case profileCollectors(String)
        case profilePower(String)
        case profileNumbers(String)
        case profileModelKey(String)
        case profileExamples(String)
        case caseReference(String)
        case caseResult(String)
    }

    /// The kind a boundary between two systems must be.
    public static func expectedKind(_ a: ElectrificationSystem, _ b: ElectrificationSystem) -> BoundaryKind {
        if a == .nonElectrified || b == .nonElectrified { return .electrifiedEnd }
        if a.collector != b.collector { return .nonTraversable }
        if a.current != b.current { return .acDcDeadSection }
        if a.current == .ac {
            if a == b { return .phaseBreak }
            if a.volts == b.volts { return .frequencyBoundary }
        }
        return .nonTraversable
    }

    /// The passages a kind of boundary allows.
    public static func allowedPassages(_ kind: BoundaryKind) -> Set<PassageMethod> {
        switch kind {
        case .acDcDeadSection: [.driverNotchOff, .automaticOnboard]
        case .phaseBreak, .frequencyBoundary: [.driverNotchOff, .automaticOnboard, .groundSwitchedChangeover]
        case .nonTraversable: [.notPassable]
        case .electrifiedEnd: [.selfPoweredOnly]
        }
    }

    /// Everything the given rows break; empty for the contract's own.
    public static func problems(
        lines: [LineSupply] = lines,
        boundaries: [BoundarySection] = boundaries,
        profiles: [TractionProfile] = profiles,
        cases: [ReferenceCase] = referenceCases
    ) -> [Problem] {
        var found: [Problem] = []

        var seen = Set<String>()
        for row in lines where !seen.insert(row.id).inserted { found.append(.duplicateLine(row.id)) }
        seen = []
        var places = Set<String>()
        for row in boundaries {
            if !seen.insert(row.id).inserted { found.append(.duplicateBoundary(row.id)) }
            let place = row.line + "|" + row.between.joined(separator: "–")
            if !places.insert(place).inserted { found.append(.duplicateBoundaryPlace(row.id)) }
        }
        seen = []
        for row in profiles where !seen.insert(row.id).inserted { found.append(.duplicateProfile(row.id)) }
        seen = []
        for row in cases where !seen.insert(row.id).inserted { found.append(.duplicateCase(row.id)) }

        if !boundaryCount.contains(boundaries.count) { found.append(.boundaryCount(boundaries.count)) }

        for system in ElectrificationSystem.allCases {
            if !lines.contains(where: { $0.system == system }) { found.append(.systemWithoutLine(system)) }
            if !profiles.contains(where: { $0.drawsPower(from: system) }) {
                found.append(.systemWithoutProfile(system))
            }
        }
        for category in Category.allCases {
            if !lines.contains(where: { $0.category == category }) { found.append(.categoryWithoutLine(category)) }
        }
        for category in [Category.jr, .shinkansen, .privateRailway, .metro, .tra, .thsr]
        where !boundaries.contains(where: { $0.category == category }) {
            found.append(.categoryWithoutBoundary(category))
        }

        for row in boundaries {
            if row.kind != expectedKind(row.sideA, row.sideB) { found.append(.kindMismatch(row.id)) }
            if !allowedPassages(row.kind).contains(row.passage) { found.append(.passageMismatch(row.id)) }
            if row.between.isEmpty || row.between.count > 2 || Set(row.between).count != row.between.count {
                found.append(.between(row.id))
            }
            if row.requiresCoasting {
                let range = row.kind == .acDcDeadSection ? acDcDeadSectionMetres : phaseBreakMetres
                if !range.contains(row.neutralSectionMetres) { found.append(.sectionLength(row.id)) }
                if row.between.count != 2 { found.append(.between(row.id)) }
                if abs(row.gradeTenthsPermille) > maxGradeTenthsPermille { found.append(.grade(row.id)) }
                if row.lineSpeedKmh <= 0 || row.minimumExitKmh <= 0 || row.minimumExitKmh >= row.lineSpeedKmh {
                    found.append(.speeds(row.id))
                }
            } else if row.passage == .groundSwitchedChangeover {
                if row.neutralSectionMetres != 0 { found.append(.sectionLength(row.id)) }
                if row.lineSpeedKmh <= 0 || row.minimumExitKmh != 0 { found.append(.speeds(row.id)) }
                if row.between.count != 2 { found.append(.between(row.id)) }
            } else {
                if row.neutralSectionMetres != 0 { found.append(.sectionLength(row.id)) }
                if row.gradeTenthsPermille != 0 { found.append(.grade(row.id)) }
                if row.lineSpeedKmh != 0 || row.minimumExitKmh != 0 { found.append(.speeds(row.id)) }
                if row.geometry != .verified { found.append(.geometryCertainty(row.id)) }
            }
            // A diesel crosses every wire on its own engine; a boundary
            // under the wire needs an electric fleet that crosses it.
            let crossers = row.kind == .electrifiedEnd ? profiles : profiles.filter { !$0.selfPowered }
            if row.passage != .notPassable,
               !crossers.contains(where: { TractionPowerNeutralSectionEngine.crossingBlockers($0, row).isEmpty }) {
                found.append(.nobodyCrosses(row.id))
            }
            if !profiles.contains(where: { !TractionPowerNeutralSectionEngine.crossingBlockers($0, row).isEmpty }) {
                found.append(.nobodyBlocked(row.id))
            }
        }

        for row in profiles {
            let needed = Set(row.systems.compactMap(\.collector))
            if needed != row.collectors { found.append(.profileCollectors(row.id)) }
            if row.systems.contains(.nonElectrified) || (row.systems.isEmpty && !row.selfPowered) {
                found.append(.profilePower(row.id))
            }
            if !rotatingMassPercent.contains(row.rotatingMassPercent) || row.maxKmh <= 0 || row.lengthMetres <= 0 {
                found.append(.profileNumbers(row.id))
            }
            if row.modelKeys.contains(where: \.isEmpty) || Set(row.modelKeys).count != row.modelKeys.count {
                found.append(.profileModelKey(row.id))
            }
            if row.examples.isEmpty { found.append(.profileExamples(row.id)) }
        }

        for row in cases {
            guard let profile = profiles.first(where: { $0.id == row.profile }),
                  let boundary = boundaries.first(where: { $0.id == row.boundary }) else {
                found.append(.caseReference(row.id))
                continue
            }
            let verdict = TractionPowerNeutralSectionEngine.assess(
                profile, boundary, fromSideA: row.fromSideA, entryKmh: row.entryKmh, poweredInside: row.poweredInside,
                gradeOverride: row.gradeOverride)
            if TractionPowerNeutralSectionEngine.verdictCode(verdict) != row.expected { found.append(.caseResult(row.id)) }
        }
        return found
    }
}
