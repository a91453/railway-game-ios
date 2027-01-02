import GameCore
import Map3DTrackLayout

// Buying a real branch line (ARCHITECTURE decision 315): on a real-world
// map, a TRA branch line with its track, stations, trains and real
// timetable, in one command (``PlayerCommand/acquireRealLine(_:)``). The
// session lays it out on a copy of the world as the ground demo lays the
// Pingxi Line (decision 132, ``RealWorldDemo/GroundLayout``): the real
// line's centre line from its junction to its terminal, level at each
// station, a passing loop where the real trains meet or stand side by
// side, the trains where the real ones stand at midnight, and the line
// running TRA's own trains (decision 133, `tra_branch_runs.json`). GameCore
// then records the purchase and its riders' price
// (``GameWorld/recordLineAcquisition(line:realLine:dailyRiders:tier:)``).
//
// The reference has no purchase of a line (decision 315's reference
// table): its data (the timetable, the stations' riders) and the ground
// demo's layout are what is reused.

/// A TRA branch line a company can buy (decision 315), a light rail
/// (decision 400, 10j-2) or a metro line (10j-3).
public struct RealBranchLine: Hashable, Sendable {
    /// Its `tra.json` id (`PINGXI`), or its line's id in its system's
    /// `<system>.json` (`VB`).
    public let network: String
    public let english: String
    public let chinese: String
    /// Its stations by their Chinese names, the junction first.
    public let stops: [String]
    /// The site's system of its stations and track: `tra_sched`, `ntdlrt`,
    /// `mrt` (Taipei's metro).
    public let system: String
    /// Decision 400: the line already bought that it shares its first
    /// stations with (`ntdlrt:V`), when it is laid only from where they
    /// part; `nil` for the whole line.
    public let after: String?
    /// KS-OLD-SAVE-SOUTH (decision 1082's later note): the station it is
    /// sold to on a map that holds it only that far, its runs those of
    /// `metro_runs.json`'s entry for it there (``runsID``): the Kyushu
    /// Shinkansen to Kumamoto on Japan's map before decision 1070; `nil`
    /// for the whole line.
    public let endsAt: String?
    /// Decision 400 (10j-3): what kind of railway it is, which sets what
    /// its riders cost.
    public let tier: LineAcquisition.Tier
    /// Decision 400 (10j-3): whether its first station is another line's
    /// it leaves, as a branch line's junction (Beitou, the Xinbeitou
    /// Branch's), whose riders that line has.
    let leavesALine: Bool
    /// Decision 535 (continued, KLRT): whether it is a ring (the
    /// Kaohsiung Circular Light Rail, `metro_runs.json`'s `loop`), laid
    /// round with no ends and run round both ways.
    public let isRing: Bool

    public init(
        network: String, english: String, chinese: String, stops: [String], system: String = RealBranchLine.tra, after: String? = nil,
        tier: LineAcquisition.Tier? = nil, leavesALine: Bool = false, ring: Bool = false, endsAt: String? = nil
    ) {
        self.network = network
        self.english = english
        self.chinese = chinese
        self.stops = stops
        self.system = system
        self.after = after
        self.endsAt = endsAt
        self.tier = tier ?? (system == Self.tra ? .branch : .lightRail)
        self.leavesALine = leavesALine
        isRing = ring
    }

    /// The name GameCore records it by (``LineAcquisition/realLine``):
    /// `tra:PINGXI`, `ntdlrt:VB`, `trtc:R_XBT`.
    public var id: String { system == Self.tra ? "tra:\(network)" : "\(Self.dataSystem(of: system)):\(network)" }

    /// KS-OLD-SAVE-SOUTH: the name its runs and its depots are found by:
    /// ``id``, or `kyushushinkansen:KS to 熊本` for one sold only as far as
    /// ``endsAt``.
    var runsID: String { endsAt.map { "\(id) to \($0)" } ?? id }

    public static let tra = "tra_sched"

    /// The app's files a site system's lines are in (`trtc.json` for
    /// `mrt`).
    /// Decision 1149: the Alishan Forest Railway's, `afr_sched` on the
    /// site, in `afr.json`.
    static func dataSystem(of system: String) -> String { system == "mrt" ? "trtc" : system == afr ? "afr" : system }

    /// Decision 1149: the site's system of the Alishan Forest Railway.
    public static let afr = "afr_sched"

    /// Decision 1149: whether it is the Alishan Forest Railway's, a
    /// mountain line climbing past the game's grade, its trains mountain
    /// trains (decision 515), turning back at its zigzags.
    var isForestRailway: Bool { system == Self.afr }

    /// Whether it is a light rail or a metro rather than a TRA branch line.
    var isUrban: Bool { system != Self.tra }

    /// Decision 564: whether its trains keep to the right on its double
    /// track, as the real ones drawn on it before it was bought do
    /// (``Map3DRealTrains/rightHand``: the metros and light rails); the
    /// TRA's keep left (decision 202).
    var keepsRight: Bool { Self.keepsRight(realLine: id) }

    /// ``keepsRight``, of the line bought as `realLine` (its ``id``).
    static func keepsRight(realLine: String) -> Bool {
        guard let network = realLine.split(separator: ":", maxSplits: 1).first.map(String.init) else { return false }
        return Map3DRealTrains.rightHand.contains(network == "trtc" ? "mrt" : network)
    }

    /// Decision 828: whether the line bought as `realLine` runs on the
    /// state's track (``LineAcquisition/stateTrack``): Finland's, whose
    /// track the state keeps and lets VR's trains run on.
    static func runsOnStateTrack(realLine: String) -> Bool {
        realLine.hasPrefix("vr:")
    }

    /// Whether it is laid with a second track beside the first.
    /// Decision 603: every light rail and metro but those in
    /// ``singleTrackUrban``, laid on one track as the real ones are.
    var isDoubleTrack: Bool { isUrban ? !Self.singleTrackUrban.contains(id) : Self.doubleTrack.contains(network) }

    /// Cars of its trains: the DR1000's three on the branch lines
    /// (decision 315's reference row), the Yilan Line's eight (decision
    /// 1093, matching ``Map3DRealTrains`` EMU800 local sets and `TRADemo`),
    /// as the demo's on the light rails and metros
    /// (``DemoRealLines/cars(ofLine:system:)``).
    /// Decisions 535 and 1640: four on the Wenhu and Circular lines.
    /// Decision 1360: and the North-Link Line's eight, as the Yilan Line's;
    /// decision 1363 the Taitung Line's.
    var cars: Int {
        if isTRATrunkLine { return 8 }
        guard isUrban else { return RealLineAcquisition.carsPerTrain }
        // Decision 535 (continued, KLRT): the Kaohsiung light rail's two,
        // its 34 m trains as long as Danhai's, not the Kaohsiung metro's
        // three. Decision 1300: scoped to `krtc:C` so heavy-rail rings such
        // as the Osaka Loop Line (`jrwest:O`) use their own 8-car formation
        // from ``DemoRealLines/cars(ofLine:system:)``.
        if id == "krtc:C" { return 2 }
        return isWenhu || id == "trtc:Y" ? 4 : DemoRealLines.cars(ofLine: "\(system)|\(network)", system: system)
    }

    /// SHINKANSEN-SALE (decision 975): how long its platforms (and its
    /// depot's sidings) are: a car more than its trains at the standard
    /// car's 16 m, as every line's before; for high-speed sets no less
    /// than the train itself in a world with real car lengths (decision
    /// 227), where six 25 m cars do not stand at seven cars' 112 m.
    func platformLength(real: Bool) -> Int64 {
        Self.streetTramStop(system: system) ?? Self.platformLength(cars: cars, of: trainType, real: real)
    }

    /// Decisions 1041, 1102 and 1119: the systems that run street trams,
    /// the Kumamoto City Tram, the Nagasaki Electric Tramway and the
    /// Kagoshima City Tram, whose trams
    /// stop at ``streetTramStop(system:)`` and run as
    /// ``streetTramPerformance(system:)``.
    static let streetTramSystems: Set<String> = ["kumamotocity", "nagasakitram", "kagoshimatram"]

    /// Decision 1041: the length of a street tram's stop, where `system`
    /// runs street trams: the Kumamoto City Tram's 26 m, the studio's
    /// unroofed stop (``Map3DTramStop``), which holds its longest real
    /// trams (the 2400's three sections, 21.35 m) and stands in place of
    /// the game's platform; a car more than its one-car trains (32 m)
    /// would be longer than a stop, and drawn as a platform with a
    /// canopy. `nil` for the other systems.
    static func streetTramStop(system: String) -> Int64? {
        Self.streetTramSystems.contains(system) ? 26 * WorldCoordinate.unitsPerMetre : nil
    }

    /// Decision 1041: how its trams run where `system` runs street trams:
    /// the Kumamoto City Tram's 40 km/h at most, the limit of Japan's
    /// tramway operating rules (軌道運転規則, article 53, for cars with
    /// power brakes) its trams run to, starting and braking as the game's
    /// metro trains do. `nil` for the other systems, whose trains run as
    /// their type does.
    static func streetTramPerformance(system: String) -> TrainPerformance? {
        Self.streetTramSystems.contains(system)
            ? TrainPerformance(acceleration: TrainPerformance.metro.acceleration,
                               braking: TrainPerformance.metro.braking, topSpeed: 40) : nil
    }

    /// REVIEW-L39 P3-1: ``streetTramPerformance(system:)`` of line `line`,
    /// where it is a street tram system's bought line; `nil` for every
    /// other line.
    static func streetTramPerformance(of line: LineID, in world: GameWorld) -> TrainPerformance? {
        guard let bought = world.acquisitions.first(where: { $0.line == line }) else { return nil }
        return streetTramPerformance(system: String(bought.realLine.split(separator: ":").first ?? ""))
    }

    /// Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): top operating speed of a
    /// high-speed system — 260 km/h on the Kyushu Shinkansen (and Nishi-Kyushu
    /// Shinkansen, Seibi Shinkansen design speed) versus 300 km/h on the Sanyo
    /// Shinkansen and Taiwan High Speed Rail. Keeps ``TrainPerformance/highSpeed``'s
    /// acceleration, braking and coast so ``TrainPerformance/isHighSpeed`` stays
    /// `true`.
    static func highSpeedPerformance(system: String) -> TrainPerformance {
        let topSpeed: Int64
        switch system {
        case "kyushushinkansen": topSpeed = 260
        case "tokaidoshinkansen": topSpeed = 285
        default: return .highSpeed
        }
        let base = TrainPerformance.highSpeed
        return TrainPerformance(
            acceleration: base.acceleration, braking: base.braking, topSpeed: topSpeed,
            alternativeAcceleration: base.alternativeAcceleration,
            alternativeBraking: base.alternativeBraking,
            coast: base.coast
        )
    }

    /// SHINKANSEN-SALE (decision 975) & decision 1781
    /// (REAL-LINE-PLATFORM-LENGTH-TRUE-SCALE): how long a `cars`-car train's
    /// platforms are: a car more than the train at the standard 16 m car
    /// length, and no less than the train's own real length when `real` is
    /// set (decision 227), for every train type rather than high-speed sets
    /// alone.
    static func platformLength(cars: Int, of type: TrainType?, real: Bool) -> Int64 {
        DemoRealLines.platformLength(cars: cars, of: type, carLength: Train.carLength, real: real)
    }

    /// SANYO-HAKATA-SHARED (decision 1032): how many cars a station's
    /// platforms hold where the real ones hold more than the line's own
    /// trains: the Kyushu Shinkansen's at Hakata, whose tracks 11 to 16
    /// take the Sanyo Shinkansen's sixteen cars, which run onto them.
    static func realPlatformCars(system: String, network: String, name: String) -> Int? {
        if system == "hanshin", network == "HS", name == "尼崎" || name == "大物" { return 8 }
        return system == "kyushushinkansen" && network == "KS" && name == "博多" ? 16 : nil
    }

    /// SANYO-HAKATA-SHARED (decision 1032) & decision 1781
    /// (REAL-LINE-PLATFORM-LENGTH-TRUE-SCALE): its platforms' length at a
    /// station: ``realPlatformCars(system:network:name:)`` where another
    /// line's longer trains run onto it, and, in a world with real car
    /// lengths, the real measured platform length from `tra_platforms.json`
    /// (`stationData`) on TRA trunk lines, never shorter than the line's
    /// own train requires.
    func platformLength(at name: String, real: Bool, stationData: RealStationData? = nil) -> Int64 {
        let base: Int64
        if let held = Self.realPlatformCars(system: system, network: network, name: name), held > cars {
            base = Self.platformLength(cars: held, of: trainType, real: real)
        } else {
            base = platformLength(real: real)
        }
        guard real, isTRATrunkLine, let data = stationData else { return base }
        // Decision 1781: on the alternating single/double-track Taitung Line,
        // apply measured `tra_platforms.json` lengths at major hubs (特等/一等/二等:
        // Hualien 332 m, Yuli 308 m, Taitung 315 m) while keeping minor stops at
        // the true 8-car real length (160 m) so 8-car trains never overhang and
        // single-track meet windows along Hualien–Yuli remain deadlock-free.
        if isTaitungLine {
            guard let grade = data.stationClass(forStation: name), grade.tier <= 2 else { return base }
        }
        let metres: Double?
        if let platform = data.platform(forStation: name) {
            metres = platform.lengthMetres
        } else if let grade = data.stationClass(forStation: name) {
            metres = data.estimatedPlatformLength(for: grade)
        } else {
            metres = nil
        }
        guard let metres else { return base }
        return Self.measuredPlatformLengthUnits(metres: metres, base: base)
    }

    /// Decision 1861 (LONG-PLATFORM-THROATS): the metros and private
    /// railways whose platforms, a real train long since decision 1781, set
    /// a train standing at an end further in than before: under the simple
    /// rules, where a train holds its whole way to its next call, it then
    /// held the end's turnouts for longer. Their first end's loops reach no
    /// further than its platforms need
    /// (``RealLineLayout/shortened(toHold:)``), and at their last end the
    /// trains stop where they did
    /// (``RealLineLayout/lastEndShift(half:before:)``). Only the lines a
    /// day's timetable was measured on, together where they are bought
    /// together (docs/decisions/1861.md): the rest are laid as they were.
    static let endsKeptShort: Set<String> = ["hanshin:HS", "hanshin:HSN", "kintetsu:A"]

    /// Decision 1861: the lines whose ends are kept so only where a train
    /// holds a block at a time. Under the simple rules the Hanwa and Kansai
    /// Airport lines' day is within its budget as they are, and later so.
    static let endsKeptShortWithBlockSections: Set<String> = ["jrwest:R", "jrwest:S"]

    /// Decision 1861: whether the line's ends are kept so in a world with
    /// block sections or without.
    func keepsEndsShort(blockSections: Bool) -> Bool {
        Self.endsKeptShort.contains(id) || (blockSections && Self.endsKeptShortWithBlockSections.contains(id))
    }

    /// Converts a measured/estimated platform length in metres to fixed-point
    /// `Int64` world units, guarding `metres.isFinite && metres > 0 && metres <= 2_000`
    /// so malformed external data safely falls back to `base` without trapping
    /// on `Double` -> `Int64` conversion (decision 1818, L2-05).
    static func measuredPlatformLengthUnits(metres: Double, base: Int64) -> Int64 {
        guard RealStationData.isValidPlatformLengthMetres(metres) else { return base }
        let measured = Int64((metres * Double(WorldCoordinate.unitsPerMetre)).rounded())
        return max(base, measured)
    }

    /// Whether it is the Wenhu Line (decision 535), whose rubber-tyred
    /// medium-capacity trains are the game's APM.
    var isWenhu: Bool { system == "mrt" && network == "BR" }

    /// Decision 556: whether its runs turn back at stations between its
    /// ends, so it is laid with a crossover either side of each such
    /// station (the Taoyuan Airport MRT's expresses turn at Airport
    /// Terminal 2, its shuttles at Terminal 1 and Huanbei).
    /// THSR-SALE (decision 993): the Taiwan High Speed Rail's trains turn
    /// at Taichung (17 a day start or end there); with no crossover there
    /// a train in from Zuoying left for Zuoying again on the northbound
    /// track, against the trains coming north, and the line deadlocked
    /// south of Taichung on its first morning.
    /// Decision 1041: and a street tram's (the Kumamoto City Tram's Line A,
    /// whose trams turn at Kumamoto-Ekimae, Suidōchō, Shin-Suizenji-Ekimae
    /// and Karashimachō as the real ones do): with none, a tram turned
    /// there ran back on the other way's track, met the next one head on,
    /// and was pushed back a stop at a time.
    /// Decision 1082: and the Kyushu Shinkansen (`KS`), whose Hakata–Kumamoto
    /// and Kumamoto–Kagoshima-Chuo short turns reverse at Kumamoto and whose
    /// Tsubame 301 starts/ends at Sendai out of Sendai Sidings.
    /// Decision 1093: and the Yilan Line, whose trains turn back at
    /// Su'aoxin, Ruifang, Yilan, Toucheng, Fulong and Luodong.
    /// Decision 1360: and the North-Link Line, whose trains turn back at
    /// Heping and Nan'ao.
    /// Decision 1363: and the Taitung Line, whose trains turn back at
    /// Yuli, Chishang, Guanshan, Guangfu and Shoufeng.
    /// Decision 1120: and the Sanyo Shinkansen to Shin-Iwakuni, at Kokura,
    /// where the through trains (decision 1066) turn back
    /// (``othersTurnBackAt``).
    var turnsBackBetween: Bool {
        id == "trtc:Y" || isTaoyuanAirport || isTaiwanHighSpeedRail || isTRATrunkLine || (id == "kyushushinkansen:KS" && endsAt == nil)
            || id == "tokaidoshinkansen:TK"
            || Self.streetTramStop(system: system) != nil || !othersTurnBackAt.isEmpty
    }

    /// Decision 1120: the stations between its ends where trains of
    /// another line on its track turn back, though none of its own runs
    /// does: Kokura on the Sanyo Shinkansen to Shin-Iwakuni, where the
    /// Mizuho and Sakura through trains (decision 1066) end. With no
    /// crossover there a through train left Kokura for Hakata on the
    /// track the line's own trains take the other way, and met them head
    /// on at Asa.
    var othersTurnBackAt: [String] {
        switch id {
        case "sanyoshinkansen:SY" where endsAt == nil: ["小倉"]
        // Decision 1303: Kansai Airport Line joins Hanwa Line at Hineno and
        // its shuttles turn back on Hineno's platforms, so lay turnback
        // crossovers on the Hanwa Line at Hineno.
        case "jrwest:R": ["日根野"]
        // Decision 2386: and the Airport Line's on Nankai's at Izumisano.
        case "nankai:NK": ["泉佐野"]
        case "hanshin:HS": ["尼崎"]
        default: []
        }
    }

    /// Decision 2386: the airport line that turns off this one at `station`
    /// and stands there on two loops beyond an island on the airport's side
    /// (``realLoops(system:network:name:end:)``): Izumisano's and Hineno's.
    /// `lines`: those, on that side, that leave no room for the loops where
    /// they are the company's before this one.
    var roomForAirportLine: (lines: [String], station: String)? {
        switch id {
        case "nankai:NK": (["nankai:NKA"], "泉佐野")
        case "jrwest:R": (["jrwest:S", "jrwest:HRK"], "日根野")
        default: nil
        }
    }

    /// THSR-SALE (decision 993): whether it is the Taiwan High Speed Rail.
    var isTaiwanHighSpeedRail: Bool { id == Self.taiwanHighSpeedRail }
    /// Decision 1093: whether it is the TRA Yilan Line (Badu–Su'ao).
    var isYilanLine: Bool { id == Self.yilanLine }
    /// Decision 1360: whether it is the TRA North-Link Line
    /// (Su'aoxin–Hualien).
    var isNorthLinkLine: Bool { id == Self.northLinkLine }
    /// Decision 1363: whether it is the TRA Taitung Line (Taitung–Hualien).
    var isTaitungLine: Bool { id == Self.taitungLine }
    /// Decision 1601: whether it is the TRA South-Link Line
    /// (Fangliao–Taitung).
    var isSouthLinkLine: Bool { id == Self.southLinkLine }
    /// Decision 1360: whether it is one of the TRA's eastern trunk lines on
    /// sale, the Yilan Line or the North-Link Line, laid alike: double
    /// track, eight-car EMUs on platforms with loops reaching past them,
    /// four-track stations where the expresses overtake, trains turning
    /// back between the ends, and yards beside the line.
    /// Decision 1363: and the Taitung Line, laid alike but for its single
    /// stretches (``RealLineTrackProfile/taitungLine``), whose stations are
    /// laid as a single line's are, with their real passing loops.
    /// Decision 1601: and the South-Link Line, single but for its one
    /// double stretch (``RealLineTrackProfile/southLinkLine``).
    var isEasternTrunkLine: Bool { isYilanLine || isNorthLinkLine || isTaitungLine || isSouthLinkLine }
    /// Decision 1643: Pingtung uses the same eight-car TRA stock, turnbacks
    /// and station layouts as the eastern trunk, including the western tail.
    var isPingtungLine: Bool { id == Self.pingtungLine }
    var isTRATrunkLine: Bool { isEasternTrunkLine || isPingtungLine }
    /// Decision 1861 (LONG-PLATFORM-THROATS): how much longer than the
    /// others' the ramps of a trunk line's first two loops out are:
    /// decision 1781's 25 m, less where its stations' turnouts then stood
    /// so far out that a day's trains met later. The Taitung Line's keep
    /// some of it: with none, a train of its second day stood deadlocked.
    var trunkLoopRampExtra: Double {
        if isNorthLinkLine { return 0 }
        if isTaitungLine { return 10 * RealLineAcquisition.metre }
        return isSouthLinkLine ? 14 * RealLineAcquisition.metre : WorldPath.tangentReach
    }
    /// Decision 1861: how far a trunk line's loops run on straight past a
    /// platform's margin before their ramp.
    var trunkLoopLead: Double { isSouthLinkLine ? 15 * RealLineAcquisition.metre : WorldPath.tangentReach }
    /// KYUSHU-LOOPS-STRAIGHT (decision 993 §11) & decision 1082: the Kyushu
    /// Shinkansen, whose loops reach further so they run straight beside
    /// the platform (``RealLineLayout/ends(of:at:)``).
    /// KS-OLD-SAVE-SOUTH: and Kumamoto to Shin-Minamata, sold on the old
    /// map (decision 1030).
    /// Decision 1301: and Kansai's Sanyo (`SYK`) and Tokaido (`TK`)
    /// Shinkansen, whose 16-car (400 m) platforms also reach past their
    /// loops' straight without the extra margin and tangent reach.
    var straightensItsLoops: Bool {
        id == "kyushushinkansen:KS" || id == Self.kyushuShinkansenToShinMinamata
            || id == "sanyoshinkansen:SYK" || id == "tokaidoshinkansen:TK"
    }

    /// THSR-SALE (decision 993): the Taiwan High Speed Rail's name in the
    /// data.
    static let taiwanHighSpeedRail = "thsr_sched:THSR"

    /// Decision 1093: the TRA Yilan Line's network name and id in the data.
    static let yilanNetwork = "宜蘭線"
    static let yilanLine = "tra:宜蘭線"

    /// Decision 1360: the TRA North-Link Line's network name and id in the
    /// data.
    static let northLinkNetwork = "北迴線"
    static let northLinkLine = "tra:北迴線"

    /// Decision 1363: the TRA Taitung Line's network name and id in the
    /// data.
    static let taitungNetwork = "臺東線"
    static let taitungLine = "tra:臺東線"

    /// Decision 1601: the TRA South-Link Line's network name and id in the
    /// data.
    static let southLinkNetwork = "南迴線"
    static let southLinkLine = "tra:南迴線"
    static let pingtungNetwork = "屏東線"
    static let pingtungLine = "tra:屏東線"

    /// KS-OLD-SAVE-SOUTH (decision 1082's later note): Kumamoto to
    /// Shin-Minamata (decision 1030), sold only on a map that holds the
    /// Kyushu Shinkansen only as far as Shin-Minamata (Japan's map before
    /// decision 1070), beside the line to Kumamoto sold there
    /// (``soldOnlyWhereShort``).
    static let kyushuShinkansenToShinMinamata = "kyushushinkansen:KS2"

    /// KS-OLD-SAVE-SOUTH: the lines sold only where the map does not hold
    /// the whole of another, by that line's id: there they are sold as
    /// before it reached past the old map's edge.
    static let soldOnlyWhereShort: [String: String] = [kyushuShinkansenToShinMinamata: "kyushushinkansen:KS"]

    /// The lines on sale only where trains run in block sections
    /// (realistic rules): the High Speed Rail (THSR-SALE, decision 993);
    /// SANYO-SHINKANSEN-KOKURA (decision 1029), the Sanyo Shinkansen, whose
    /// trains run 55.9 km from Hakata to Kokura with no station between.
    /// Without block sections a train sets off only when no train is on
    /// its way, the other way, to the station it leaves (the way to the
    /// next stop is taken whole, both stations' turnouts with it): a whole
    /// day under simple rules sent each of its sets only once the train
    /// coming the other way was in, 131 of 148 runs late and 8 not sent.
    static let onSaleInBlockSectionsOnly: Set<String> = [
        taiwanHighSpeedRail, "sanyoshinkansen:SY",
        // Decision 1301: Kansai's Sanyo (32.6 km) and Tokaido (38.9 / 68.1 km)
        // Shinkansen sections run 5–7.5 min headways over long inter-station
        // stretches and require block sections (realistic rules).
        "sanyoshinkansen:SYK", "tokaidoshinkansen:TK",
        // Decision 1303: Limited Express Haruka runs 38.8 km / 34.8 km non-stop
        // legs and shares the Kansai Airport Line past Hineno via SharedCorridor.
        "jrwest:HRK",
    ]

    /// Decision 2565: the lines whose purchase turns block sections on in a
    /// game of simple rules, which keeps the rest of them
    /// (``NewGameRules/init(of:)``): the Taiwan Railway's long lines, whose
    /// expresses and stopping trains take turns on legs of up to 20 km.
    /// With each leg taken whole a second day left 39, 38, 10, 10 and 26
    /// of their runs not sent; in block sections 0 to 2.
    static let turnsBlockSectionsOn: Set<String> = [
        yilanLine, northLinkLine, taitungLine, southLinkLine, pingtungLine,
    ]

    /// Decision 993: what the Taiwan High Speed Rail pays a month for its
    /// upkeep once bought, NT$10,000,000. It is sold with realistic rules
    /// only, whose trains cost more to run: a day of a new Taiwan game
    /// with it earned some NT$6.8 million on the line after the fee, so
    /// after the year's taxes its price, land and all, pays back in about
    /// three years, and a line with fewer riders still earns (the
    /// measured figures are in the decision). Every other line pays none.
    static let highSpeedMonthlyFee = Money(1_000_000_000)

    /// Decision 993: what line `id` pays a month once bought.
    static func monthlyFee(of id: String) -> Money {
        id == taiwanHighSpeedRail ? highSpeedMonthlyFee : .zero
    }

    /// Decision 605: the stations between its ends (by their names in the
    /// timetable) laid with a passing loop outside each of its two tracks,
    /// four tracks and two island platforms, where its express trains
    /// overtake the stopping ones: the Taoyuan Airport MRT's Chang Gung
    /// Memorial Hospital (A8), where every one of the real timetable's
    /// overtakes is.
    var overtakeStations: [String] { Self.overtakeStations(system: system, network: network) }

    /// ``overtakeStations`` of the line `network` of `system`.
    ///
    /// THSR-SALE (decision 993): the Taiwan High Speed Rail's stations of
    /// four tracks or more, Taipei, Taoyuan, Hsinchu, Miaoli, Taichung,
    /// Changhua, Yunlin, Chiayi and Tainan (Banqiao, one island and two
    /// tracks, as every line's station of two). With one track each way,
    /// under the simple rules a train could not leave for the next station
    /// while the one ahead stood at its platform (a train standing is
    /// never followed), and from 07:00 on the first day the line queued
    /// behind each stop: 59 runs not sent that day, and the next morning's
    /// trains stood at the southern end.
    static func overtakeStations(system: String, network: String) -> [String] {
        if system == "tymc" && network == "A" { return ["長庚醫院站"] }
        if system == "thsr_sched" && network == "THSR" { return thsrFourTrackStations }
        if system == tra && network == yilanNetwork { return yilanFourTrackStations }
        if system == tra && network == northLinkNetwork { return northLinkFourTrackStations }
        if system == tra && network == taitungNetwork { return taitungFourTrackStations }
        if system == tra && network == pingtungNetwork {
            return ["美術館", "高雄", "鳳山", "九曲堂", "屏東", "西勢", "潮州", "南州"]
        }
        return []
    }

    /// THSR-SALE (decision 993): the Taiwan High Speed Rail's stations
    /// between its ends laid with four tracks (``overtakeStations``): the
    /// real ones are two side platforms on loops either side of two
    /// through tracks (Taoyuan, Hsinchu, Miaoli, Changhua, Yunlin, Chiayi,
    /// Tainan), two islands and four tracks (Taipei), or two islands
    /// either side of two through tracks, six tracks (Taichung, laid so
    /// since decision 1060: ``thsrTaichungLoops``).
    static let thsrFourTrackStations = ["台北", "桃園", "新竹", "苗栗", "台中", "彰化", "雲林", "嘉義", "台南"]

    /// Decision 1093: the Yilan Line's stations between Badu and Su'ao
    /// laid with four tracks (two main tracks and two passing loops) so
    /// express trains (Tze-Chiang, Puyuma, Taroko, EMU3000, Chu-Kuang)
    /// overtake stopping local trains without queuing behind them.
    static let yilanFourTrackStations = ["四腳亭", "瑞芳", "猴硐", "雙溪", "福隆", "大里", "龜山", "頭城", "礁溪", "宜蘭", "羅東", "冬山", "蘇澳新"]

    /// Decision 1360: the North-Link Line's stations between Su'aoxin and
    /// Hualien laid with four tracks (two main tracks and two passing
    /// loops), the three with real passing tracks either side
    /// (`tra_overtake_tracks.json`): Xincheng (Taroko), Heping and Nan'ao,
    /// where the expresses overtake the local trains.
    static let northLinkFourTrackStations = ["新城 (太魯閣)", "和平", "南澳"]

    /// Decision 1363: the Taitung Line's station laid with four tracks (two
    /// main tracks and a loop outside each): Yuli, the line's largest
    /// station between its ends, at the north end of a double stretch,
    /// where its trains turn back, wait for the trains off the single line
    /// to Sanmin, and the expresses overtake. Every other station of its
    /// double stretches has its two main tracks; those of its single
    /// stretches their real passing loops (`tra_branch_runs.json`'s
    /// `tracks`).
    static let taitungFourTrackStations = ["玉里"]

    /// Decision 748: its stations (by their names in the timetable) whose
    /// real platform is one island between the line's two ways, laid with
    /// those two tracks ``RealLineAcquisition/islandSpacing`` apart so the
    /// 3D map draws the island between them (decision 741's 11 m). Between
    /// the ends the second track moves out round the station; at an end
    /// the first loop on the right stands that far out. The MTR's lines on
    /// sale, from MTR Corporation's station layout plans, checked against
    /// Wikipedia's platform tables and OpenStreetMap: not the cross-platform
    /// interchanges, where each island has one track of each of two lines
    /// (Lai King, Nam Cheong, Sunny Bay), nor the Airport Express, whose
    /// two ways stand on platforms of their own.
    /// Decision 2493: Olympic too, whose two platforms both stand between
    /// the Tung Chung Line's two ways (the Airport Express passes between
    /// them), so a train's doors open on the inner side, its right, each
    /// way, as at an island; laid 5 m apart they opened on the outer side.
    /// Nam Cheong's and Sunny Bay's open on the outer side and stay so; Lai
    /// King's and Tsing Yi's two ways, one over the other, open on one side
    /// up the line and the other down it, which this list cannot say.
    /// Decision 792: a TRA branch line's from decision 760's table
    /// (``RealStationPlatformTypes``, OSM and the official station plans),
    /// as a station bought on its own is laid; Taiwan's light rails and
    /// metros, which the table does not hold, as they were.
    var islandStations: [String] {
        system == Self.tra
            ? stops.filter { RealStationPlatformTypes.island.contains("\(system)|\($0)") && !overtakeStations.contains($0) }
            : Self.islandStations(system: system, network: network)
    }

    /// ``islandStations`` of the light rail or metro `network` of `system`.
    static func islandStations(system: String, network: String) -> [String] {
        guard system == "hkmtr" else { return [] }
        return switch network {
        case "TCL": ["香港", "九龍", "奧運", "東涌"]
        case "SIL": ["金鐘", "利東", "黃竹坑", "海怡半島"]
        case "EAL_LMC": ["落馬洲"]
        case "TKL_LHP": ["將軍澳", "康城"]
        default: []
        }
    }

    /// Decision 2386: the end of the loops ``realLoops(system:network:name:end:)``
    /// gives a station between the ends that joins no track there: -1 the
    /// side the line comes from (up the line, as it is laid), 1 the side it
    /// goes on to, 0 neither. Hineno's two are for the Kansai Airport Line's
    /// trains, which turn back there: open to the airport and Wakayama only.
    /// Joined toward Tennoji too, the Hanwa Line's stopping trains were
    /// planned to overtake each other on them, and at a station with an
    /// overtake planned the game sends every line's trains to the loops:
    /// Haruka's from the airport went onto the Hanwa Line's track, behind its
    /// stopping trains to that line's end.
    static func loopsEndShort(system: String, network: String, name: String) -> Int {
        system == "jrwest" && network == "R" && name == "日根野" ? -1 : 0
    }

    /// Decision 2416: the Hanwa Line's stations between Tennoji and Hineno
    /// where the real one's stopping trains wait for faster ones (Japanese
    /// Wikipedia's 阪和線, facts only): there a loop outside each main track,
    /// on which its trains, which all call everywhere, stop, and Haruka
    /// passes between them.
    static let hanwaPassingStations: Set<String> = ["鶴之丘", "杉本町", "上野芝", "鳳", "和泉府中", "東岸和田", "東貝塚", "熊取"]

    /// Decision 2416: whether the set that stands overnight at station
    /// `name`, before the middle of the line, starts the day toward the
    /// line's last stop: Haruka's at Osaka, the airport's way. Facing Kyoto
    /// it turned back across the line's other trains each morning.
    func startsTowardItsLastStop(from name: String) -> Bool {
        system == "jrwest" && network == "HRK" && name == "大阪"
    }

    /// Decision 995: the loops of each of its stations laid as the real
    /// one's platforms stand, by the station's name in the timetable:
    /// each its offset (positive on the right going up the line), its
    /// level and whether it leaves the second track, as
    /// ``RealLineLaying/endStationSides(of:name:loops:layout:)`` and
    /// ``RealLineLaying/throughStationSides(of:name:tracks:overtakes:layout:)``
    /// give them; `nil` for a station laid as every line's are. The Kyushu
    /// Shinkansen's, from each station's 駅構造 (Japanese Wikipedia, checked
    /// 2026-11-25), its trains keeping left so the second track is the
    /// down one (toward Kumamoto):
    /// Hakata three islands and six tracks (島式 3 面 6 線), Shin-Tosu an
    /// island outside each main track (島式 2 面 4 線, no through track),
    /// Chikugo-Funagoya a side platform on the up track and an island
    /// between the down track and its loop (単式＋島式 2 面 3 線), Kumamoto
    /// two islands and four tracks (島式 2 面 4 線); Kurume, Shin-Ōmuta and
    /// Shin-Tamana two side platforms (相対式 2 面 2 線), as every line's
    /// station of two tracks is laid.
    /// Decision 998: the Nishi-Kyushu Shinkansen's (Japanese Wikipedia's
    /// 駅構造, checked 2026-11-26), its trains keeping left so the second
    /// track is the one toward Nagasaki: Nagasaki two islands and four
    /// tracks (島式 2 面 4 線, 11 to 14), laid as Kumamoto's; Takeo-Onsen's
    /// two tracks (11 and 12, each beside a platform the Relay Kamome
    /// stands across), Ureshino-Onsen, Shin-Ōmura and Isahaya two side
    /// platforms (相対式 2 面 2 線), as every line's station of two tracks
    /// is laid.
    static func realLoops(system: String, network: String, name: String, end: Bool) -> [(Double, Int, Bool)]? {
        if system == "thsr_sched", network == "THSR" {
            guard end else {
                return switch name {
                case "台中": thsrTaichungLoops
                case "苗栗": HighSpeedStationTracks.miaoli.loops
                case "彰化": HighSpeedStationTracks.changhua.loops
                default: nil
                }
            }
            return switch name {
            case "左營": thsrZuoyingLoops
            case "南港": thsrNangangLoops
            default: nil
            }
        }
        let island = RealLineAcquisition.islandSpacing, between = HighSpeedDemo.trackOffset
        // Decision 1643: Chaozhou's six platform tracks, with a second
        // loop outside each passing loop. The two inner loops come first
        // for routePreferences. Keep the two island faces at each of the
        // four-track stops far enough apart to draw the platform.
        if system == tra, network == pingtungNetwork {
            if name == "潮州", !end {
                let inner = RealWorldDemo.groundLoopOffset
                return [(inner, 1, false), (-inner, 1, true), (inner + island, 2, false), (-inner - island, 2, true)]
            }
            if !end, overtakeStations(system: system, network: network).contains(name) {
                return [(island, 1, false), (-island, 1, true)]
            }
            // Decision 1806: TRA Xinzuoying on the surface with its real five
            // tracks (two island platforms / 4 platform tracks at +16/+5 m and
            // -5/-16 m flanking the centre through track at 0 m), keeping
            // >= 12 m horizontal clearance west of THSR Zuoying.
            if name == "新左營", end {
                return [(between, 1, false), (-between, 1, false), (between + island, 2, false),
                        (-between - island, 2, false)]
            }
        }
        // Give the Namba Line turnbacks their own platforms. A set
        // standing overnight must not block a late Main Line local.
        if system == "hanshin", network == "HS", name == "尼崎", !end {
            return [(island, 1, false), (-island, 1, true)]
        }
        // Decision 2386: Izumisano's and Hineno's four tracks: the airport
        // line's two beyond an island from the main line's own track, on the
        // airport's side, where its trains turn back and stand overnight.
        // The second a little further out than two tracks stand: a loop bows
        // out some metres between the ends of its platform, the inner more.
        // With no loop free there the airport line was laid platforms of its
        // own beside the station's.
        if !end, system == "nankai" && network == "NK" && name == "泉佐野" || system == "jrwest" && network == "R" && name == "日根野" {
            return [(island, 1, false), (island + between + 2 * RealLineAcquisition.metre, 2, false)]
        }
        // Decision 2416: where a Hanwa Line train stands aside for Haruka on
        // the one pair of tracks: a loop outside each main track.
        if system == "jrwest", network == "R", !end, hanwaPassingStations.contains(name) {
            return [(island, 1, false), (-island, 1, true)]
        }
        // Decision 1385: the Haruka's bay at Kyoto (track 30) has the
        // station building on its north side (on its right going up the
        // line, west): every other bay track the timetable needs stands
        // on its south side, where the real station's through tracks lie.
        // One either side, as every end's, the north one ran into the
        // building's west tower.
        if system == "jrwest", network == "HRK", name == "京都", end {
            return (1...3).map { (-Double($0) * RealWorldDemo.groundLoopOffset, $0, false) }
        }
        // Real Kokura Shinkansen station has two island platforms and four tracks
        // (島式 2 面 4 線, 11–14 番線): tracks 11–13 serve Sanyo Shinkansen while
        // track 14 keeps Sanyo–Kyushu through trains clear of Sanyo arrivals.
        // Decision 1120 (YAMAGUCHI-LINES): on the line to Shin-Iwakuni Kokura
        // stands between, an island outside each main track, as Shin-Tosu;
        // as the end of the line sold to it on the old map (``endsAt``), as
        // before. Shin-Iwakuni (2 面 3 線 and two through tracks, Japanese
        // Wikipedia's 駅構造, checked 2026-12-03) as the end: five tracks
        // each beside a platform (``realTracks(of:)``), standing the five
        // trains the timetable leaves there overnight, laid as every line's
        // end (spread to the left as Hakata's, its outer loop came within
        // 4 m of the next). Shin-Shimonoseki, Asa, Shin-Yamaguchi and
        // Tokuyama, two side platforms outside two through tracks, laid
        // with the platforms on the main tracks: the timetable overtakes
        // at none of them.
        if system == "sanyoshinkansen", network == "SY" {
            return switch (name, end) {
            case ("小倉", true): [(island, 1, false), (-between, 1, false), (-(between + island), 2, false)]
            case ("小倉", false): [(island, 1, false), (-island, 1, true)]
            default: nil
            }
        }
        // Decision 1301: Shin-Osaka Shinkansen (three islands and six tracks,
        // mirroring Hakata: south island tracks 20–21 for Sanyo, north four
        // tracks 22–25 for Tokaido and through trains) and Kyoto Shinkansen
        // (two islands and four tracks, 11–14番線, as Shin-Tosu).
        // Decision 1415: Shin-Osaka's as wide apart as the trackways of
        // ``Map3DShinOsakaStation``'s three middle islands (each 10 to 11 m
        // wide, its tracks 1.6 to 2.4 m off its faces), each pair between
        // two islands 5 m apart: from the first track, 15 m to the right
        // (south) across the second island from the south, and on the
        // left the second track 5 m, then 20.2, 25.2 and 40.2 m across the
        // third and fourth. Laid 11 m apart across each island, as every
        // other end's, the tracks came onto the model's islands: its
        // islands are 15 to 16 m apart from trackway to trackway.
        // Decision 1835: the Sanyo Shinkansen's own end there, the same
        // six tracks, is ``RealLineTerminalThroatsKansai``'s.
        let shinOsaka: [(Double, Int, Bool)] = [
            (15 * RealLineAcquisition.metre, 1, false), (-between, 1, false), (-20.2 * RealLineAcquisition.metre, 2, false),
            (-25.2 * RealLineAcquisition.metre, 3, false), (-40.2 * RealLineAcquisition.metre, 4, false),
        ]
        if system == "sanyoshinkansen", network == "SYK" {
            return switch (name, end) {
            case ("新神戶", true): [(island, 1, false), (-between, 1, false), (-(between + island), 2, false)]
            default: nil
            }
        }
        if system == "tokaidoshinkansen", network == "TK" {
            return switch (name, end) {
            case ("新大阪", true): shinOsaka
            case ("京都", false): [(island, 1, false), (-island, 1, true)]
            default: nil
            }
        }
        // Decision 1147: the Nippo Line's Nobeoka, south of Oita, where
        // the Hyuga's four sets stand overnight and start their day: its
        // three platform tracks (2 面 3 線, the timetable study's §B3) and
        // the sidings beside them, five loops off the main track; a single
        // track's station has two levels either side, four loops, and the
        // timetable stands six trains there at once. Decision 2224: as the
        // real ones lie (OpenStreetMap), the main track track 2: track 1
        // beside it on the right going down to Miyazaki, west, along the
        // station building's platform; track 3 across the island on the
        // left, and the sidings beyond it, where the real yard is. Laid
        // evenly either side, two ran through the station building and the
        // hall at its front (``Map3DNobeokaStation``).
        // Decision 1272 (KITAKYUSHU-KOKURA-MONORAIL-STAGE2): the Kitakyushu
        // Monorail's Kokura, an island between two beams that run into
        // Kokura Station's fourth floor (``Map3DKokuraStation``): the
        // line comes in along the west beam, and its second track is the
        // east beam, the model's 14.142 m to the left going up the line
        // (decision 1259 §4), not the 11 m of every island
        // (``RealLineAcquisition/islandSpacing``), which drew the game's
        // beam beside the model's.
        if system == "kitakyushumonorail", network == "KM", end, name == "小倉" {
            return [(-kokuraMonorailBeams, 1, false)]
        }
        if system == "jrkyushu", network == "NS", end, name == "延岡" {
            let offset = RealWorldDemo.groundLoopOffset
            return [(-island, 1, false), (between, 1, false)] + (1...3).map { (-island - Double($0) * offset, $0 + 1, false) }
        }
        guard system == "kyushushinkansen" else { return nil }
        if network == "NK" {
            guard end else { return nil }
            return switch name {
            case "長崎": [(island, 1, false), (-between, 1, false), (-(between + island), 2, false)]
            // Takeo-Onsen: the line comes in on track 12, the second
            // track (11) a track's spacing to its right, north-west, a
            // side platform outside each. Decision 1028: track 11's the
            // island's other side when the Relay Kamome is bought, whose
            // track 10 stands 12 m further north-west (OpenStreetMap's
            // ways 1258185405, 1258185406 and 458032623); decision 998
            // laid it on the left, 17 m from track 10, too far for one
            // island between them.
            case "武雄溫泉": [(between, 1, false)]
            default: nil
            }
        }
        guard network == "KS" else { return nil }
        if end {
            return switch name {
            // Hakata: ``RealLineTerminalThroatsKyushu`` (decision 1835).
            // Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): Kagoshima-Chuo is an
            // elevated terminal with two island platforms and four tracks (島式
            // 2 面 4 線, 11–14 番線, 8-car, turnaround crossover on the Hakata
            // side), laid as Nagasaki's.
            case "鹿兒島中央": [(island, 1, false), (-between, 1, false), (-(between + island), 2, false)]
            // KS-OLD-SAVE-SOUTH: Kumamoto as the end of the line sold to it
            // on the old map (``endsAt``), as before decision 1082: the
            // first track's island on its right, the other a track's
            // spacing to the left.
            case "熊本": [(island, 1, false), (-between, 1, false), (-(between + island), 2, false)]
            default: nil
            }
        }
        return switch name {
        case "新鳥栖": [(island, 1, false), (-island, 1, true)]
        case "筑後船小屋": [(-island, 1, true)]
        // Decision 1082: Kumamoto is now an intermediate through station with
        // its real two island platforms and four tracks (島式 2 面 4 線,
        // 11–14 番線), as Shin-Tosu; the temporary Kumamoto yard is retired.
        case "熊本": [(island, 1, false), (-island, 1, true)]
        // Shin-Minamata: one island on the up side (tracks 11/12) and one side
        // platform on the down side (track 13), 2 面 3 線.
        case "新水俁": [(island, 1, false)]
        default: nil
        }
    }

    /// Decision 1272: a station whose platforms stand at a guideway a
    /// station landmark was built round (``Map3DStationLandmark/guideway``),
    /// by its name in the timetable: the landmark's place, the half of
    /// its body east–west and north–south (``Map3DHongKongLandmark/body(of:)``,
    /// over whose corners' lowest ground it stands) and how far over that
    /// its guideway's track is laid, metres, the drawn line
    /// (``Map3DScene/railLift`` over the track) at the model's beams once
    /// stood on its rails. Kokura's Kitakyushu Monorail: 11.663 m drawn
    /// (decision 1259 §4), the beams' 12.963 m tops less the running
    /// surface's 1.3 m. `nil` for every other.
    static func landmarkGuideway(system: String, network: String, name: String)
        -> (latitude: Double, longitude: Double, half: (east: Double, south: Double), line: Double)? {
        guard system == "kitakyushumonorail", network == "KM", name == "小倉" else { return nil }
        let landmark = Map3DKokuraStation.registration
        return (landmark.latitude, landmark.longitude, kokuraBody, kokuraMonorailLine - Double(Map3DScene.railLift))
    }

    /// Decision 1272: the four corners of the station landmark
    /// ``landmarkGuideway(system:network:name:)`` names, in the world; none
    /// for every other station.
    static func landmarkFeet(system: String, network: String, name: String, frame: RealWorldFrame) -> [WorldVector] {
        guard let stood = landmarkGuideway(system: system, network: network, name: name) else { return [] }
        let centre = WorldVector(frame.worldPosition(latitude: stood.latitude, longitude: stood.longitude))
        let metre = RealLineAcquisition.metre
        return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { sx, sz in
            WorldVector(x: centre.x + sx * stood.half.east * metre, y: centre.y + sz * stood.half.south * metre)
        }
    }

    /// Decision 1272: Kokura Station's body, half its model's extent east–west
    /// and north–south (``Map3DHongKongLandmark/body(of:)``, pinned by
    /// `KitakyushuMonorailSaleTests`).
    static let kokuraBody = (east: 200.815, south: 98.8)

    /// Decision 1272: the Kitakyushu Monorail's drawn line at Kokura over
    /// the station's foot, metres (decision 1259 §4).
    static let kokuraMonorailLine = 11.663

    /// Decision 1272: how far apart the Kitakyushu Monorail's two beams
    /// stand at Kokura, centre to centre, as Kokura Station's model has
    /// them (`tools/fukuoka-map/kitakyushu-monorail/kokura_portal.json`,
    /// decision 1259 §4): 14.142 m.
    static let kokuraMonorailBeams = 14.142 * RealLineAcquisition.metre

    /// THSR-ZUOYING-ISLANDS (decision 993, 2026-11-29): the Taiwan High
    /// Speed Rail's Zuoying, three islands and six tracks as the railway's
    /// own platform plan has it (decision 741's table), the islands where
    /// OpenStreetMap has them (ways 501199071, 501199070 and 501199067,
    /// 6.6 to 8.2 m wide, 10.8 m left of the line's track and 6.6 and
    /// 22.3 m right of it going south; `tools/hsr-platforms`): the line's
    /// own track and the first loop on the right an island's width apart
    /// (``RealLineAcquisition/islandSpacing``, 11 m), the next pair a
    /// track's spacing (``HighSpeedDemo/trackOffset``, 5 m) further right,
    /// and on the left a pair from a track's spacing out; the seventh
    /// track its timetable needs (decision 993 §3) a track's spacing
    /// outside the left pair, a side platform on its outer side. Each loop
    /// a level deeper than the one inside it on its side, so it moves out
    /// over a longer ramp, and an island's width over two levels' ramps at
    /// least (100 m): the metro's 50 m a level the line is laid with
    /// would bend a single level's 11 m sharply. Laid as every end was,
    /// one to three levels each side 6 m apart, the islands between were
    /// 2.5 m and less: two of the seven were too narrow to draw.
    static let thsrZuoyingLoops: [(Double, Int, Bool)] = {
        let island = RealLineAcquisition.islandSpacing, between = HighSpeedDemo.trackOffset
        return [
            (island, 2, false), (island + between, 3, false), (2 * island + between, 4, false),
            (-between, 1, false), (-(between + island), 2, false), (-(2 * between + island), 3, false),
        ]
    }()

    /// THSR-TAICHUNG (decision 1060, 2026-11-30): the Taiwan High Speed
    /// Rail's Taichung, two islands and six tracks, the two in the middle
    /// through tracks with no platform (the railway's own plan, decision
    /// 741's table: platforms 1A and 1B southbound, 2A and 2B northbound;
    /// OpenStreetMap's ways 619247349 and 619247350, 12.4 m and 18.6 m
    /// either side of the line's track): outside each main track a loop a
    /// loop's offset out (6 m, as its other stations' loops, too near for
    /// a platform between) and a second an island's width
    /// (``RealLineAcquisition/islandSpacing``, 11 m) beyond it, a level
    /// deeper so it moves out over a longer ramp, the island between the
    /// two. The inner loops first: the stopping trains' platforms
    /// (``RealLineLaying/routePreferences(_:stops:keepingRight:onLoops:)``),
    /// 1B and 2A, as the real trains'; the outer ones a train takes when
    /// its own is taken. It was laid as the stations of four tracks are,
    /// a side platform outside each of two loops.
    static let thsrTaichungLoops: [(Double, Int, Bool)] = {
        let inner = RealWorldDemo.groundLoopOffset, outer = inner + RealLineAcquisition.islandSpacing
        return [(inner, 1, false), (-inner, 1, true), (outer, 2, false), (-outer, 2, true)]
    }()

    /// THSR-NANGANG-ISLANDS (decision 993 §11, 2026-11-29): Nangang, under
    /// the ground, three islands and six tracks as the railway's own plan
    /// has it (decision 741's table), all three south of the line's track
    /// (on its left going up the line) where OpenStreetMap has them (ways
    /// 710690883, 706686410 and 706686411, 5.3, 23.3 and 43.7 m south;
    /// `tools/hsr-platforms`): the line's own track and the first loop an
    /// island's width apart, then twice a loop 7 m out and its island's
    /// partner, the islands 5.5, 23.5 and 41.5 m out. The real ones stand
    /// further apart, but a gap of 7.52 m and more (a 2 m platform and
    /// two edges) and under an island's width the 3D map takes for an
    /// island (``Map3DUndergroundStations/lay(_:point:)``): at 9 m, the
    /// tracks either side of it were laid as one 5.8 m island. The seventh track its timetable needs (decision 993 §3) a
    /// track's spacing north of the line's, a side platform on its outer
    /// side. Each loop a level deeper than the one inside it, as at
    /// Zuoying. Laid as Zuoying's the other way round (§10), one of its
    /// islands stood north of the line's track.
    static let thsrNangangLoops: [(Double, Int, Bool)] = {
        let island = RealLineAcquisition.islandSpacing, between = HighSpeedDemo.trackOffset
        let first = island, second = first + 7 * RealLineAcquisition.metre, third = second + island
        let fourth = third + 7 * RealLineAcquisition.metre, fifth = fourth + island
        return [(-first, 2, false), (-second, 3, false), (-third, 4, false), (-fourth, 5, false), (-fifth, 6, false), (between, 1, false)]
    }()

    /// Decision 995: the tracks with a platform of each of the line's
    /// stations ``realLoops(system:network:name:end:)`` lays, more or fewer
    /// than its timetable stands trains at once (`metro_runs.json`'s
    /// `tracks`): Kumamoto's four, its depot holding the sets its two
    /// islands do not.
    /// THSR-SALE (decision 993): the Taiwan High Speed Rail's four-track
    /// stations (``thsrFourTrackStations``).
    static func realTracks(of id: String) -> [String: Int] {
        switch id {
        // Decision 1060: Taichung's six.
        case taiwanHighSpeedRail: Dictionary(uniqueKeysWithValues: thsrFourTrackStations.map { ($0, $0 == "台中" ? 6 : 4) })
        case "kyushushinkansen:KS": ["博多": 6, "新鳥栖": 4, "筑後船小屋": 3, "熊本": 4, "新水俁": 3, "鹿兒島中央": 4]
        // KS-OLD-SAVE-SOUTH: the line to Kumamoto sold on the old map, as
        // before decision 1082.
        case "kyushushinkansen:KS to 熊本": ["博多": 6, "新鳥栖": 4, "筑後船小屋": 3, "熊本": 4]
        // Decision 998: Takeo-Onsen's two and Nagasaki's four.
        case "kyushushinkansen:NK": ["武雄溫泉": 2, "長崎": 4]
        // Decision 1120: Kokura's four and Shin-Iwakuni's five; Kokura's
        // four as the end of the line sold on the old map.
        case "sanyoshinkansen:SY": ["小倉": 4, "新岩國": 5]
        case "sanyoshinkansen:SY to 小倉": ["小倉": 4]
        // Decision 1301: Shin-Kobe's four (three for Sanyo's own turnarounds +
        // one outer track reserved for Shin-Osaka–Kyoto through sets),
        // Shin-Osaka's six shared Shinkansen platforms (three islands), and
        // Kyoto's four (two islands, 11–14番線) plus Maibara's four.
        case "sanyoshinkansen:SYK": ["新神戶": 4, "新大阪": 6]
        case "tokaidoshinkansen:TK": ["新大阪": 6, "京都": 4, "米原": 4]
        // Decision 1272: the Kitakyushu Monorail's Kokura, its two beams
        // (島式 1 面 2 線), where the timetable would stand three at
        // once with the game's dwell.
        case "kitakyushumonorail:KM": ["小倉": 2]
        default: [:]
        }
    }

    /// How its stations' loops are laid: a TRA branch line's, a light
    /// rail's, a metro's; decision 995, a high-speed line's.
    var stationLayout: RealLineLayout {
        // THSR-SALE (decision 993): the Taiwan High Speed Rail keeps the
        // metro's loops it was measured with (decision 993 §4); laying it
        // as decision 995's high-speed line is a later step.
        // Decision 1093: the Yilan Line runs eight-car EMU trains and needs
        // 150 m loop reach to hold its 144 m platforms cleanly.
        // Decision 1360: and the North-Link Line's, as the Yilan Line's.
        if Self.streetTramStop(system: system) != nil { return .streetTram }
        if isTRATrunkLine { return .metro }
        return !isUrban ? .branch : trainType == .highSpeed && !isTaiwanHighSpeedRail ? .highSpeed : cars > RealLineLayout.lightRailCars ? .metro : .lightRail
    }

    /// Decision 1041: how long its second track takes to move out beside
    /// the first past an end station, and back in short of the other: a
    /// street tram's 40 m, as its stops stand 150 to 500 m apart (Line A's
    /// last two, Nihongiguchi and Tasakibashi, 148 m), where the 100 m of
    /// every other line's (``HighSpeedDemo/rampLength``) put a stop's
    /// second platform on the curve.
    var secondTrackRamp: Double {
        Self.streetTramStop(system: system) != nil ? 40 * RealLineAcquisition.metre : HighSpeedDemo.rampLength
    }

    /// Decision 2386: how long the crossovers either side of a station its
    /// trains turn back at are: as its second track's ramp, but the Hanwa
    /// Line's 125 m, so that the one toward Wakayama past Hineno's loops ends
    /// where the Kansai Airport Line turns off: shorter, a piece of some 24 m
    /// is left between the two, which a train of either way holds, and more
    /// of the Hanwa Line's were late in a day than may be; from 140 m the
    /// airport line finds no turnout there.
    var turnbackCrossover: Double { id == "jrwest:R" ? 125 * RealLineAcquisition.metre : secondTrackRamp }

    /// Decision 652: the stations between its ends (by their names in the
    /// timetable) whose turn-back crossover on the next stop's side is
    /// laid the other way round, facing the trains coming in: a train in
    /// on its own track crosses there to the other way's platform, stops,
    /// and leaves from it back the way it came. The Taoyuan Airport MRT's
    /// Airport Terminal 1 (A12), where the shuttles from Huanbei turn, so
    /// they need not stand on the Taipei-bound track the expresses from
    /// Terminal 2 need. Its next stop, Terminal 2, turns trains back too,
    /// and its crossover on that side, between the two, still takes a
    /// train turned back at Terminal 1 over to its own track; the 455 m
    /// between the stations has no room for a third.
    var facingTurnbackStations: [String] { isTaoyuanAirport ? ["機場第一航廈站"] : [] }

    /// SHALUN-ONE-ISLAND: a line that, bought after the one it shares its
    /// first stations with (decision 400), runs on that line's track as
    /// far as this station (by its name in the timetable) and is laid only
    /// from there: the Blue Coast Line, whose trains run from Hongshulin
    /// over the Green Mountain Line's track and leave it past Binhai
    /// Shalun's one island. `nil` for any other line, or one bought first.
    var leavesAt: String? {
        guard after != nil else { return nil }
        return Self.leavesAt(system: system, network: network)
    }

    /// ``leavesAt`` of the line `network` of `system`, bought after the
    /// one it shares its first stations with.
    /// SANYO-HAKATA-SHARED (decision 1032, the owner on 2026-11-27: 「還是
    /// 要改共用 為未來直通做準備」): the Sanyo Shinkansen at Hakata, its
    /// first stop, from the far end of the track the Kyushu Shinkansen's
    /// six platform tracks run out onto there (``continuingNode(at:toward:in:)``):
    /// its trains stand at that line's platforms, as the real ones at
    /// Hakata's shared 11 to 16.
    static func leavesAt(system: String, network: String) -> String? {
        switch (system, network) {
        case ("ntdlrt", "VB"): "濱海沙崙"
        case ("sanyoshinkansen", "SY"): "博多"
        // Decision 1301: Tokaido Shinkansen joins Sanyo Shinkansen's double-
        // throat platforms at Shin-Osaka for Shin-Kobe–Shin-Osaka–Kyoto through
        // running.
        case ("tokaidoshinkansen", "TK"): "新大阪"
        // Decision 1303: Kansai Airport Line branches off JR Hanwa Line south
        // of Hineno station (`RealBranchLine.leavesToTheRight`).
        case ("jrwest", "S"): "日根野"
        // Decision 2386: Nankai's Airport Line begins at Izumisano's own
        // platforms on the Main Line and turns off it for the airport.
        case ("nankai", "NKA"): "泉佐野"
        case ("hanshin", "HSN"): "大物"
        case ("kintetsu", "A"): "大阪難波"
        case ("fksubway", "H"): "中洲川端"
        // Decision 1255 (KUMAMOTO-TRAM-THROUGH): Kumamoto's Line B, whose
        // real trams run from Kengunmachi over Line A's track and leave
        // it past Karashimacho for Kami-Kumamoto.
        case ("kumamotocity", "B"): "辛島町"
        default: nil
        }
    }

    /// Decision 1255 (KUMAMOTO-TRAM-THROUGH): whether the line, bought
    /// after the one whose track it runs on (``leavesAt``), leaves that
    /// track to the right: Kumamoto's Line B, which turns north off Line
    /// A's track past Karashimacho toward Kami-Kumamoto as Line A runs on
    /// west. Its trams keep left, so those bound for Kami-Kumamoto cross
    /// Line A's other track on the flat there, as those of the lines that
    /// leave to the left and keep right do (Danhai's Blue Coast Line).
    var leavesToTheRight: Bool { Self.leavesToTheRight(realLine: id) }

    static func leavesToTheRight(realLine: String) -> Bool { realLine == "kumamotocity:B" || realLine == "jrwest:S" || realLine == "nankai:NKA" || realLine == "hanshin:HSN" }

    /// Decision 2386: whether it leaves that track where the two lines'
    /// drawings part, past the crossovers its trains turn back over
    /// (``RealLineLaying/partingSplit(traced:near:across:theirs:end:in:)``).
    var partsFromItsDrawing: Bool { Self.partingLines.contains { $0.line == id } }

    /// Those lines, each with the line whose track it leaves.
    static let partingLines: [(line: String, host: String)] = [("jrwest:S", "jrwest:R"), ("nankai:NKA", "nankai:NK")]

    /// SANYO-HAKATA-SHARED (decision 1032): the lines on sale only once the
    /// line whose track they run onto (``leavesAt``, the line their
    /// ``overseasLines`` row shares) is the company's: the Sanyo
    /// Shinkansen, whose Hakata is the Kyushu Shinkansen's. Laid alone it
    /// stood its own three tracks beside that line's six, joined to
    /// nothing, so no train could ever run from one onto the other
    /// (decision 1029); the Blue Coast Line, which runs on to its own
    /// end, is still sold first too (decision 493).
    static let runsOntoOnly: Set<String> = ["sanyoshinkansen:SY"]

    /// Decision 556: whether the ground under its depots beside the line
    /// is read in as far as their ladders may reach, as under a yard past
    /// an end (decision 549, continued), so a yard over water (Qingpu's,
    /// over the ponds of the Taoyuan tableland) is raised clear of it.
    /// Only the Taoyuan Airport MRT, so the Danhai and Ankeng depots and
    /// their prices stay as they were.
    /// Decision 1360: and the North-Link Line's, its Hualien depot.
    var readsGroundBesideYards: Bool { isTaoyuanAirport || isTRATrunkLine || id == "krtc:KR" || id == "trtc:Y" }

    /// Decision 712: whether each of its stations is laid where its own
    /// line's point of it is (`track_stations.geojson` has one a line),
    /// not at the station's one point, which is its first line's
    /// (``RealRailways/stations``). The MTR's lines: Admiralty's point is
    /// the East Rail Line's, 33 m from the South Island Line's end, so the
    /// South Island Line's way began on the East Rail Line's drawing and
    /// turned some 100° onto its own inside its end station; the loops
    /// laid round that bend lay too close for a train on each, and the
    /// line was refused. Decision 1640: Banqiao on the Circular Line is
    /// over 200 m from the Bannan Line's station point. The Orange Line's
    /// own point puts its platforms east of the Red Line at Formosa Boulevard.
    var standsOnItsOwnPoints: Bool { OverseasMap.map(ofSystem: system) != nil || id == "trtc:Y" || id == "krtc:KO" }

    /// Decision 1119: whether its track runs on past its ends only as far
    /// as its end's loops need (a street tram's 60 m and 60 m more), not
    /// the 260 m of the lines of before (``RealLineAcquisition/runOn``):
    /// the Kagoshima City Tram's, whose Route 2 ends on the Tōso Line
    /// short of Kōrimoto, heading for Route 1's track some 180 m on.
    var runsOnOnlyPastItsLoops: Bool { system == "kagoshimatram" }

    /// Decision 1272: whether the line's tracks stop at its platforms at
    /// its end `name`, with no run-on past them and its loops not joined
    /// back beyond them: the Kitakyushu Monorail's at Kokura, whose two
    /// beams end inside Kokura Station's building, short of JR's tracks
    /// through it (some 77 m past the stop, where a run-on crossed them
    /// at their height).
    ///
    /// Decision 1385: and the Limited Express Haruka's at Kyoto, whose
    /// real track 30 is a bay cut into the west end of platform 0, ending
    /// at a buffer stop short of the station building. Run on 260 m east
    /// as every other end, the track went through the building's west
    /// tower and its hall (``Map3DKyotoStation``), and its loops rejoined
    /// it inside them.
    func endsAtItsPlatforms(_ name: String) -> Bool {
        if system == "kitakyushumonorail" && network == "KM" && name == "小倉" { return true }
        // Decision 1349: Hankyu's two stub termini. South of Osaka-umeda
        // the run-on reached JR's tracks at Osaka (230 m on). East of
        // Kyoto-kawaramachi, in the tunnel under Shijo, it reached
        // Keihan's tunnel at Gion-shijo (226 m on) at the same depth.
        // The real tracks end at the platforms at both ends.
        if id == "hankyu:HK" && (name == "大阪梅田" || name == "京都河原町") { return true }
        // Decision 1349: Keihan's Yodoyabashi, a terminus under the street
        // whose run-on reached the Midosuji Line's tunnel at its own
        // depth, and its Nakanoshima Line's Temmabashi, where a run-on
        // ran into the main line's curve toward Kyobashi.
        if system == "keihan" && ((network == "KH" && name == "淀屋橋") || (network == "KHN" && name == "天滿橋")) { return true }
        // Decision 1385: the Haruka's bay at Kyoto; decision 2273: the
        // Shalun Line's terminal (``bufferStop``).
        return Self.bufferStop(system: system, network: network, name: name) != nil
    }

    /// Decision 1385: the buffer stop a line's bay track ends at, at its
    /// end `name` (``endsAtItsPlatforms(_:)``), where the line as drawn
    /// stops short of it: the track runs on from the drawing's end
    /// straight to it and no further, and the platform stands back from
    /// it by its margin (``RealWorldDemo/platformMargin``). `nil` for
    /// every other end.
    ///
    /// The Haruka's at Kyoto: the pack's drawing of the line stops at the
    /// station's point, the middle of platform 30 (235 m, the west part of
    /// the 558 m platform 0 and 30 share), 254.6 m west of the station
    /// building's middle; the buffer stands at platform 30's east end,
    /// where platform 0 begins. On ``Map3DKyotoStation`` (built on
    /// PLATEAU's Kyoto City 2025 buildings and OpenStreetMap's outlines)
    /// platform 0's west end is 135.7 m west of the model's middle and the
    /// west tower's south wall 28.9 m north of it: the buffer 138 m west
    /// and 25 m north of the middle, 2.3 m short of platform 0 and the
    /// track 3.9 m clear of the tower.
    ///
    /// Decision 2273: the Shalun Line's at Shalun, whose building stands
    /// across the end of its two tracks (OpenStreetMap's end 4 m short of
    /// it). Run on 260 m, they went through the building and past the
    /// high-speed station's hall behind it (``Map3DTainanHSRStation``), on
    /// a bank of earth. The drawing already stops there, so the buffer is
    /// 1.6 m on from its end.
    static func bufferStop(system: String, network: String, name: String) -> (latitude: Double, longitude: Double)? {
        switch (system, network, name) {
        case ("jrwest", "HRK", "京都"): (34.9856160, 135.7571083)
        case (tra, "SHALUN", "沙崙"): (22.9238623, 120.2864204)
        default: nil
        }
    }

    /// Decision 1415: the real line of a line's first track through its
    /// end `name`, where the line as drawn lies off it: the ends of the
    /// platform it is laid along, west first. The track is laid straight
    /// along it from the platform's middle back past the platform's other
    /// end and its margin, curves back onto the drawing over
    /// ``RealLineLaying/platformTrackBlend`` beyond that, and runs on past
    /// the end straight along it (``RealLineLaying/ontoPlatformTrack(_:atStart:from:to:straight:)``);
    /// the station's middle is the platform's. `nil` for every other end.
    ///
    /// Shin-Osaka's Shinkansen, the Sanyo's end and the Tokaido's start,
    /// laid by whichever is bought first (the other runs onto its track,
    /// or ends at its own platforms beside it): ``Map3DShinOsakaStation``'s
    /// five island platforms (its mesh, measured) run 21.9 degrees north
    /// of east from some 210 m west of the model's middle to 190 m east of
    /// it, and the six tracks (``realLoops(system:network:name:end:)``)
    /// stand in the trackways either side of the three middle islands:
    /// the first track 29.1 m south of the model's middle across the
    /// islands, the two main tracks 5 m apart in the middle of the
    /// trackway north of the second island from the south (8.2 to 8.4 m
    /// wide), and its platform's middle 12 m west of it. The line as
    /// drawn lies 4 to 6 m north of the middle, over the fourth island,
    /// and its point is 82 m east of the middle: laid on it, the tracks
    /// stood 35 m north and 94 m east of the model's (decision 1385). The
    /// islands' trackways run 0.21 degrees clockwise of their axis
    /// (21.69 degrees north of east), so the track does too.
    static func platformTrack(system: String, network: String, name: String)
        -> (west: (latitude: Double, longitude: Double), east: (latitude: Double, longitude: Double))? {
        let shinkansen = (system == "sanyoshinkansen" && network == "SYK") || (system == "tokaidoshinkansen" && network == "TK")
        return shinkansen && name == "新大阪" ? ((34.7327180, 135.4981197), (34.7340459, 135.5021825)) : nil
    }

    /// KAGOSHIMA-REALISTIC-2 (decision 1119's later note): whether, bought
    /// with a depot between its ends, it keeps the timetable's positioning
    /// runs that take trains away from its ends (decision 479 has the
    /// depot's own empty runs take them in and out instead). The
    /// Kagoshima City Tram's Route 2, laid from Takamibaba once Route 1 is
    /// the company's: its real trams run on to Kagoshima-ekimae and from
    /// the morning on go on as Route 1 or back to the depot beside Shinden,
    /// so 13 to 17 stood at Takamibaba's three tracks with nothing to run,
    /// and at Korimoto those that came in after the evening's peak stood
    /// till morning; under block sections a line's end sends none of them
    /// to the depot (decision 948). The tool sends each back as soon as no
    /// later run there needs it (`extract_metro_runs.BACK_EARLY`).
    var keepsRunsAwayFromItsEnds: Bool { system == "kagoshimatram" && network == "2" && after != nil }

    /// Whether it is the Taoyuan Airport MRT (decision 556).
    var isTaoyuanAirport: Bool { system == "tymc" && network == "A" }

    /// Decision 556: the steepest grade its track is laid at. The Taoyuan
    /// Airport MRT climbs some 226 m onto the Linkou plateau in the 4.5 km
    /// from Taishan Guihe to the National Taiwan Sport University, some
    /// 5 % (the ground the game reads), past the game's 4 %
    /// (``TrackProfile/maximumGrade``): it is laid at 3.8 %, just under
    /// it, and its stations may stand further from the ground (``stationSlack``),
    /// up to 48 m, on a viaduct below the plateau and in a cutting or a
    /// tunnel on it. Every other line at the demo's 2.5 %.
    ///
    /// HIGH-SPEED-PROFILE (decision 1045): the Sanyo Shinkansen at its
    /// real 15‰, where a line within it fits the ground the game reads
    /// (``risingGrades``).
    /// Decision 1273: Osaka's subway at 35‰, the steepest Japan's
    /// standard gives a line of electric trains: the Midosuji Line comes
    /// off its bridge over the Yodo River into the tunnel Nakatsu stands
    /// in within 760 m, 19.1 m down, 25.2‰; at 25‰ no line reached, and
    /// the game laid it under the river instead, Nishinakajima-Minamigata's
    /// viaduct let down to 4 m, across Hankyu's track on the ground at
    /// Minamikata (bought after Hankyu's line, it was refused).
    /// Decision 1149: the Alishan Forest Railway's 66 in 1000, its real
    /// 62.5 and the drawing's corners cut, under mountain track's 70
    /// (decision 515).
    var rulingGrade: Double {
        if isForestRailway { return 0.066 }
        if isTaoyuanAirport { return 0.038 }
        if system == "sanyoshinkansen" { return 0.015 }
        // The Namba Line descends from the upper deck at Nishikujo to
        // Kujo's tunnel. Nara climbs out of Uehommachi to Tsuruhashi.
        if system == "osakametro" || id == "hanshin:HSN" { return 0.035 }
        return RealWorldDemo.rulingGrade
    }

    /// Decision 1740: the grade the lead of a depot laid on its real
    /// tracks keeps to (``RealLineDepotLayout/lay(_:traced:real:along:at:from:lineHeight:grade:first:length:beyond:tandem:ground:in:)``):
    /// its ruling grade, but the Wenhu Line's a depot's own 3 %
    /// (``RealLineDepotLayout/grade``): its rubber-tyred trains climb the
    /// real line's 6 %, and the Neihu Depot's lead drops from the viaduct
    /// past Taipei Nangang Exhibition Center to the yard 9.25 m below
    /// within 380 m, which the line's 2.5 % does not reach. The line's
    /// own track keeps its ruling grade.
    var depotLeadGrade: Double { isWenhu ? RealLineDepotLayout.grade : rulingGrade }

    /// Decision 1045: the grades its track is tried at in turn: its
    /// ``rulingGrade``, then the demo's 2.5 % where that is gentler and no
    /// line within it fits.
    var risingGrades: [Double] {
        // Decision 1349: Keihan's main line climbs from Temmabashi's
        // tunnel to its viaduct over the Loop Line at Kyobashi. The
        // Nakanoshima Line descends below the Midosuji Line at Oebashi.
        if id == "kintetsu:A" || id == "keihan:KH" || id == "keihan:KHN" { return [rulingGrade, 0.035] }
        return rulingGrade < RealWorldDemo.rulingGrade ? [rulingGrade, RealWorldDemo.rulingGrade] : [rulingGrade]
    }

    /// Decision 556: how much further from the ground than they ask its
    /// stations may stand, tried in turn (``TrackRise/slack``).
    var stationSlack: [Double] {
        isTaoyuanAirport ? TrackRise.slack + [24.0, 36, 48].map { $0 * RealWorldDemo.metre } : TrackRise.slack
    }

    /// Whether its price pays for the riders of its first station: not at a
    /// branch line's junction, which is the main line's, nor where a light
    /// rail joins the one bought before, whose riders that paid for.
    var paysForFirstStop: Bool { isUrban && after == nil && !leavesALine }

    /// The type of its trains: the game's light metro on a light rail, its
    /// heavy metro on Taipei's and Kaohsiung's (decision 1617), its medium
    /// one on the Sanying Line, its APM on the Wenhu Line (decision 535);
    /// `nil` (the game's first) on a branch line.
    var trainType: TrainType? {
        // Decision 1149: mountain trains on the Alishan Forest Railway.
        if isForestRailway { return .alishan }
        switch tier {
        case .branch: return nil
        case .lightRail: return .c
        // SHINKANSEN-SALE (decision 975): high-speed sets on the Kyushu
        // Shinkansen, which makes the line a high-speed one (decision 168).
        case .metro:
            if isWenhu { return .apm }
            // Decision 1617: and Kaohsiung's metro, as the demo has it.
            if (system == "mrt" && network != "Y") || system == "krtc" { return .a }
            // Decision 1272: the straddle monorail on the Kitakyushu
            // Monorail, as the demo draws it.
            let type = DemoRealLines.trainType(ofLine: "\(system)|\(network)", system: system)
            // Decision 1855: and JR East's 20.0 m cars, where the B type's
            // 19.5 m left a 15-car train's platforms 7.5 m short.
            return type == .highSpeed || type == .monorail || type == .jrEastCommuter ? type : .b
        }
    }

    /// Decision 1272 (KITAKYUSHU-KOKURA-MONORAIL-STAGE2): the guideway its
    /// track is laid as (``TrackSystem``, decision 951), its trains' own:
    /// the straddle monorail's beam on the Kitakyushu Monorail; `nil` for
    /// a line on rails, whose track takes the system of the track it
    /// joins (``TrackEdgePlan/system``), ordinary track where it joins
    /// none, as before.
    var guideway: TrackSystem? { Self.guideway(ofRealLine: id) }

    /// ``guideway`` of the line bought as `realLine` (its ``id``).
    static func guideway(ofRealLine realLine: String) -> TrackSystem? {
        let parts = realLine.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let network = parts[1].split(separator: " ").first.map(String.init) ?? parts[1]
        let system = DemoRealLines.trainType(ofLine: "\(parts[0])|\(network)", system: parts[0])?.trackSystem ?? .conventional
        return system.isGuideway ? system : nil
    }

    /// The light rails and metro lines on sale (decision 400, 10j-2 and
    /// 10j-3): their system, line, names, the line whose first stations
    /// they share, their tier and whether they leave another line at their
    /// first station. A line is on sale where `metro_runs.json` has its
    /// runs (`tools/real-timetables/extract_metro_runs.py` says why the
    /// others are not). Decision 535 (continued, KLRT): Kaohsiung's
    /// Circular Light Rail, a ring, round both ways. The Wenhu Line is, with its two depots, since its two days run under
    /// every rule (decision 549 continued).
    static let urbanLines: [(system: String, network: String, english: String, chinese: String, shares: String?, tier: LineAcquisition.Tier, leavesALine: Bool)] = [
        ("ntdlrt", "V", "Danhai LRT Green Mountain Line", "淡海輕軌綠山線", "ntdlrt:VB", .lightRail, false),
        ("ntdlrt", "VB", "Danhai LRT Blue Coast Line", "淡海輕軌藍海線", "ntdlrt:V", .lightRail, false),
        ("ntalrt", "K", "Ankeng LRT", "安坑輕軌", nil, .lightRail, false),
        ("mrt", "R_XBT", "Xinbeitou Branch Line", "新北投支線", nil, .metro, true),
        ("mrt", "G_XBT", "Xiaobitan Branch Line", "小碧潭支線", nil, .metro, true),
        ("sanying", "LB", "Sanying Line", "三鶯線", nil, .metro, false),
        ("mrt", "BR", "Wenhu Line", "文湖線", nil, .metro, false),
        ("mrt", "Y", "Circular Line", "環狀線", nil, .metro, false),
        ("tymc", "A", "Taoyuan Airport MRT", "桃園機場捷運", nil, .metro, false),
        ("krtc", "C", "Kaohsiung Circular Light Rail", "高雄環狀輕軌", nil, .lightRail, false),
        // Decision 1607: Taichung Metro Green Line with Beitun Depot past 北屯總站.
        ("tmrt", "TG", "Taichung Metro Green Line", "臺中捷運綠線", nil, .metro, false),
        // Decision 1640: the Red Line with the South and North depots.
        ("krtc", "KR", "Kaohsiung Metro Red Line", "高雄捷運紅線", nil, .metro, false),
        // Decision 1617: the Kaohsiung Metro Orange Line with the Daliao Depot past 大寮.
        ("krtc", "KO", "Kaohsiung Metro Orange Line", "高雄捷運橘線", nil, .metro, false),
        // THSR-SALE (decision 993): the Taiwan High Speed Rail, Nangang to
        // Zuoying, the real day's trains (`extract_thsr_runs.py`), with a
        // depot past each end, as the Kyushu Shinkansen is sold (decision 975).
        ("thsr_sched", "THSR", "Taiwan High Speed Rail", "台灣高鐵", nil, .metro, false),
        // ZIGZAG-REVERSE (decision 1149): the Alishan Forest Railway, Chiayi
        // to Alishan, its trains turning back at its three zigzags.
        (RealBranchLine.afr, "AFR_ALISHAN", "Alishan Forest Railway", "阿里山林鐵", nil, .branch, false),
    ]

    public func name(in language: DisplayLanguage) -> String {
        if language == .japanese, let japanese = Self.japaneseNames["\(system)|\(network)"] { return japanese }
        // Decision 1360: written out, so its Japanese (北廻線) is in the
        // translation table, as the Yilan Line's is.
        if isNorthLinkLine { return language.text("North-Link Line", "北迴線") }
        // Decision 1363: and the Taitung Line's (台東線).
        if isTaitungLine { return language.text("Taitung Line", "臺東線") }
        // Decision 1601: and the South-Link Line's (南廻線).
        if isSouthLinkLine { return language.text("South-Link Line", "南迴線") }
        if isPingtungLine { return language.text("Pingtung Line", "屏東線") }
        return language.text(english, chinese)
    }

    /// Decision 1034: the official Japanese names of the lines in Japan,
    /// by system and line id; the others are named in English in Japanese,
    /// as in English.
    static let japaneseNames: [String: String] = [
        "fksubway|K": "空港線",
        "fksubway|H": "箱崎線",
        "fksubway|N": "七隈線",
        "kyushushinkansen|KS": "九州新幹線",
        "kyushushinkansen|NK": "西九州新幹線",
        "jrkyushu|RK": "リレーかもめ",
        "jrkyushu|HH": "豊肥本線",
        "jrkyushu|NP": "日豊本線（小倉〜大分）",
        "jrkyushu|NS": "日豊本線（大分〜宮崎空港）",
        "kumamotocity|A": "熊本市電A系統",
        "kumamotocity|B": "熊本市電B系統",
        "nagasakitram|1": "長崎電気軌道1号系統",
        "nagasakitram|3": "長崎電気軌道3号系統",
        "kagoshimatram|1": "鹿児島市電1系統",
        "kagoshimatram|2": "鹿児島市電2系統",
        // Decision 1272: N02's name of the line.
        "kitakyushumonorail|KM": "北九州モノレール小倉線",
        // Decision 1300: the Osaka Loop Line.
        "jrwest|O": "大阪環状線",
        // Decision 1301: Kansai's Sanyo and Tokaido Shinkansen.
        "sanyoshinkansen|SYK": "山陽新幹線（新神戸〜新大阪）",
        "tokaidoshinkansen|TK": "東海道新幹線",
        // Decision 1303: Hanwa Line, Kansai Airport Line, Limited Express Haruka.
        "jrwest|R": "阪和線",
        "jrwest|S": "関西空港線",
        "jrwest|HRK": "特急はるか",
        "hanshin|HS": DisplayLanguage.japanese.text("Hanshin Main Line", "阪神本線"),
        "hanshin|HSN": DisplayLanguage.japanese.text("Hanshin Namba Line", "阪神難波線"),
        "kintetsu|A": DisplayLanguage.japanese.text("Kintetsu Namba and Nara Line", "近鐵難波・奈良線"),
        // Decision 1349: Keihan's and Nankai's lines.
        "keihan|KH": DisplayLanguage.japanese.text("Keihan Main and Oto Lines", "京阪本線・鴨東線"),
        "keihan|KHN": DisplayLanguage.japanese.text("Keihan Nakanoshima Line", "京阪中之島線"),
        "nankai|NK": DisplayLanguage.japanese.text("Nankai Main Line", "南海本線"),
        "nankai|NKA": DisplayLanguage.japanese.text("Nankai Airport Line", "南海空港線"),
    ]

    /// Decision 400: the runs of the light rail or metro `id`, from where
    /// it parts from `after` when that is already bought; decision 493,
    /// the whole line's where `extract_metro_runs.py` lists none from there
    /// (the Green Mountain Line after the Blue Coast Line, laid beside it).
    static func metroRuns(of id: String, after: String?, in railways: RealRailways) -> RealLineRuns? {
        after.flatMap { railways.metroRuns["\(id) after \($0)"] } ?? railways.metroRuns[id]
    }

    /// The lines on sale (decision 315; decision 1093 adds the Yilan Line;
    /// decision 1360 the North-Link Line; decision 1363 the Taitung Line;
    /// decision 1601 the South-Link Line).
    static let names: [String: (english: String, chinese: String)] = [
        "PINGXI": ("Pingxi Line", "平溪線"),
        "JIJI": ("Jiji Line", "集集線"),
        "NEIWAN": ("Neiwan Line", "內灣線"),
        "SHENAO": ("Shenao Line", "深澳線"),
        "LIUJIA": ("Liujia Line", "六家線"),
        "SHALUN": ("Shalun Line", "沙崙線"),
        yilanNetwork: ("Yilan Line", "宜蘭線"),
        northLinkNetwork: ("North-Link Line", "北迴線"),
        taitungNetwork: ("Taitung Line", "臺東線"),
        southLinkNetwork: ("South-Link Line", "南迴線"),
        pingtungNetwork: ("Pingtung Line", "屏東線"),
    ]

    /// The lines on sale that are double track, laid with a second track
    /// beside the first (decision 315's later note; decision 1093 adds
    /// the Yilan Line, decision 1360 the North-Link Line); the others run
    /// on a single track with passing loops. Decision 1363: the Taitung
    /// Line is in neither: its profile (``RealLineTrackProfile/taitungLine``)
    /// lays it double and single by stretches. Decision 1601: nor the
    /// South-Link Line (``RealLineTrackProfile/southLinkLine``).
    static let doubleTrack: Set<String> = ["LIUJIA", "SHALUN", yilanNetwork, northLinkNetwork]

    /// Decision 603: the light rails and metros on sale (by ``id``) laid
    /// on a single track, as the real ones are: the Xiaobitan Branch Line
    /// (OSM: one track from Qizhang to Xiaobitan, one platform track at
    /// Xiaobitan), its one train shuttling it. `metro_runs.json` gives
    /// each end one track (`extract_metro_runs.py`'s `SINGLE_TRACK`).
    /// Decision 1144: and the Hohi Line, single track all its way.
    /// Decision 1149: and the Alishan Forest Railway.
    /// Decision 1147: and the Nippo Line south of Oita.
    static let singleTrackUrban: Set<String> = ["trtc:G_XBT", "jrkyushu:HH", "afr:AFR_ALISHAN", "jrkyushu:NS"]
}

/// How a line's stations are laid (decision 315; decision 400 for the
/// light rails): how far each loop reaches from its station, how long it
/// takes to move out, how far it stands off the track it leaves, and how
/// many deep the loops of an end station may lie either side.
struct RealLineLayout {
    let loopReach: Double
    let loopRamp: Double
    let loopOffset: Double
    let endLevels: Int
    /// Decision 1781: extra S-curve ramp length used inside a TRA trunk loop's
    /// 100 m lead (`loopRamp + 2 * tangentReach`) so 6 m loops shift over 75 m
    /// (~60 km/h) instead of 50 m (~35–40 km/h) while still ending
    /// `WorldPath.tangentReach` (25 m) clear of the platform margin.
    var rampExtra: Double = 0

    /// A branch line's: the ground demo's loops, one either side.
    static let branch = RealLineLayout(
        loopReach: RealWorldDemo.loopReach, loopRamp: RealWorldDemo.loopRamp, loopOffset: RealWorldDemo.groundLoopOffset, endLevels: 1
    )
    /// A light rail's: its stations 500 m to 1.4 km apart and its trains
    /// short, a loop reaches 100 m and moves out over 50 m; the trains an
    /// end stands at once on loops two deep either side, the outer one its
    /// ramp further out and longer, so neither crosses the other; three
    /// deep where an end stands six or seven (decision 489, the Green
    /// Mountain Line bought with its depot: its trains stand there by day,
    /// not overnight).
    static let lightRail = RealLineLayout(
        loopReach: 100 * RealLineAcquisition.metre, loopRamp: 50 * RealLineAcquisition.metre, loopOffset: RealWorldDemo.groundLoopOffset, endLevels: 3
    )
    /// The most cars a train laid with ``lightRail``'s loops has: their
    /// straight 100 m holds its platform.
    static let lightRailCars = 3
    /// Decision 1041: a street tram's (Kumamoto's), its stops 150 to 500 m
    /// apart and its trams one 18 m car: a loop reaches 60 m and moves out
    /// over 30 m (a curve of some 37 m radius, its 6 m out), one either
    /// side of an end, so an end's loops stay short of the next stop. Its
    /// straight, 60 m, holds the 26 m stop with the 16 m kept clear of a
    /// node either side (``RealWorldDemo/platformMargin``); at 50 m it did
    /// not, and the loop was laid as one edge along the track.
    static let streetTram = RealLineLayout(
        loopReach: 60 * RealLineAcquisition.metre, loopRamp: 30 * RealLineAcquisition.metre, loopOffset: RealWorldDemo.groundLoopOffset, endLevels: 1
    )
    /// A metro's of longer trains (decision 400, 10j-3): as a light rail's,
    /// its loops reaching 150 m, so their straight holds a platform of six
    /// cars and more.
    static let metro = RealLineLayout(
        loopReach: 150 * RealLineAcquisition.metre, loopRamp: 50 * RealLineAcquisition.metre, loopOffset: RealWorldDemo.groundLoopOffset, endLevels: 2
    )

    /// Decision 995: a high-speed line's (the Kyushu Shinkansen's), its
    /// loops an island's width out (``RealLineAcquisition/islandSpacing``)
    /// and more: each level's straight holds its eight 25 m cars' 200 m
    /// platform (the reach less the ramp, either side of the station),
    /// moving out over 100 m a level, so an 11 m loop's curve is no
    /// sharper than a metro's 6 m one over 50 m; four levels deep at an
    /// end (Hakata's six tracks).
    static let highSpeed = RealLineLayout(
        loopReach: 200 * RealLineAcquisition.metre, loopRamp: 100 * RealLineAcquisition.metre, loopOffset: RealWorldDemo.groundLoopOffset, endLevels: 4
    )

    /// THSR-SALE (decision 993): the loops reaching far enough that a
    /// platform `half` long either side of its station lies on their
    /// straight, past their ramps. The High Speed Rail's 300 m platforms
    /// are longer than a metro's loops hold (150 m out, 50 m of it ramp:
    /// 200 m of straight, the Kyushu Shinkansen's), and its loops were
    /// laid as a single edge on the line's own track. Every other line's
    /// platform fits as it was, so its loops are laid as before.
    func holding(half: Double) -> RealLineLayout {
        let reach = max(loopReach, half + loopRamp)
        return RealLineLayout(loopReach: reach, loopRamp: loopRamp, loopOffset: loopOffset, endLevels: endLevels, rampExtra: rampExtra)
    }

    /// THSR-SALE (decision 993): the High Speed Rail's ends lie at least
    /// three deep either side, seven tracks, as a light rail's end with a
    /// depot (its timetable stands seven trains at each end). Every other
    /// line's as it was.
    /// THSR-ZUOYING-ISLANDS (decision 993, 2026-11-29): and its loops
    /// reaching a platform's margin (``RealWorldDemo/platformMargin``)
    /// further, so the first node clear of the platform stands past the
    /// ramp, where the loop runs straight beside the line. With the
    /// platform's half and the ramp only, no node could stand closer to
    /// the platform than 16 m inside the ramp; the loop's middle edge left
    /// that node along the ramp's slant and bowed out across the whole
    /// platform (6 m out at its ends, 13.5 m at its middle), and the next
    /// loops out bowed less, coming within 4.5 m of it: at Zuoying the 3D
    /// map found no room for two of its seven platforms.
    /// KYUSHU-LOOPS-STRAIGHT (decision 993 §11, 2026-11-29): the Kyushu
    /// Shinkansen's too, Hakata to Kumamoto and on to Shin-Minamata, at
    /// each station by its `name` (none: as it was): its 200 m platforms
    /// and their margin reach 116 m from the station, past the 100 m of
    /// straight its loops had, and they bowed out 2 to 3.9 m beside the
    /// platform (Shin-Tosu's 11 m loops 14.9 m out at the middle).
    /// KUMAMOTO-LOOPS-STRAIGHT (decision 993 §12, 2026-11-29): Kumamoto's
    /// too. They were left as they were (1.5 to 3.4 m), loops reaching
    /// further refused: the line's own track ended 317 m past the
    /// station, where its depot's yard begins
    /// (``RealLineDepotSite/kumamoto``), and its second loop out, 300 m
    /// either side, ended within a metre of that end or past it (which
    /// one, by where the purchases before it had left the station: bought
    /// after the Relay Kamome it was refused where alone it was not). The
    /// depot now stands 54.5 m further on along the line. The Nishi-Kyushu
    /// Shinkansen's 150 m platforms lie on the straight (0.5 m and
    /// less), as they were.
    func ends(of line: RealBranchLine, at name: String? = nil) -> RealLineLayout {
        if line.straightensItsLoops, name != nil {
            return RealLineLayout(
                loopReach: loopReach + RealWorldDemo.platformMargin + WorldPath.tangentReach, loopRamp: loopRamp, loopOffset: loopOffset, endLevels: endLevels
            )
        }
        // Decision 1067 (HAKOZAKI-THROUGH): Meinohama holds both the Kuko
        // Line's and the Hakozaki Line's overnight trains (as Hongshulin
        // holds the two Danhai lines', decision 885).
        if line.id == "hanshin:HSN", name == nil || name == "大阪難波" {
            return RealLineLayout(loopReach: loopReach, loopRamp: loopRamp, loopOffset: loopOffset, endLevels: 4)
        }
        if line.id == "fksubway:K", name == "姪濱" {
            return RealLineLayout(loopReach: loopReach, loopRamp: loopRamp, loopOffset: loopOffset, endLevels: max(endLevels, 3))
        }
        // Decision 1093: the Yilan Line's 8-car platforms (144 m; half 72 m)
        // plus platformMargin (16 m) and tangentReach (25 m) reach 113 m,
        // past .metro's 100 m straight; extend loopReach as THSR does
        // (decision 993 §10–11) so Badu's and four-track stations' loops
        // stay straight beside the platforms.
        // Decision 1360: and the North-Link Line's, four deep at an end:
        // Su'aoxin, the end where it meets the Yilan Line, stands eight of
        // its trains at once in the evening (its through trains cut there),
        // more than three deep either side holds.
        // Decision 1363: the Taitung Line's three deep: Hualien, the end it
        // shares with the North-Link Line, stands seven at once.
        guard line.isTaiwanHighSpeedRail || line.isTRATrunkLine else { return self }
        // Decision 1806: THSR Zuoying's 4-level loop fan needs `endLevels = 4`
        // once Zuoying Depot moves off the legacy SW `beyond` tail onto its real
        // NE location, so the south run-on extends clear past the outermost loop.
        let endDepth = (line.isNorthLinkLine || (line.isTaiwanHighSpeedRail && (name == nil || name == "左營"))) ? 4 : 3
        return RealLineLayout(
            loopReach: loopReach + RealWorldDemo.platformMargin + WorldPath.tangentReach, loopRamp: loopRamp, loopOffset: loopOffset,
            endLevels: max(endLevels, endDepth),
            rampExtra: line.isTRATrunkLine ? line.trunkLoopRampExtra : rampExtra
        )
    }

    /// Decision 1861 (LONG-PLATFORM-THROATS): the loops of an end reaching
    /// only as far as a platform `half` long either side of the station,
    /// its margin and their ramp, so the turnouts stand nearer the
    /// platforms and are free sooner; as they were where that is further.
    func shortened(toHold half: Double) -> RealLineLayout {
        RealLineLayout(
            loopReach: min(loopReach, half + RealWorldDemo.platformMargin + loopRamp), loopRamp: loopRamp, loopOffset: loopOffset,
            endLevels: endLevels, rampExtra: rampExtra
        )
    }

    /// Decision 1861 (LONG-PLATFORM-THROATS): how far along the line the
    /// platforms of its last end lie from the station, now `half` either
    /// side and `before` until decision 1781: back towards the line, so
    /// their far end, where a train coming in stops, is where it was. None
    /// where the loops' straight would not hold them and their margin.
    func lastEndShift(half: Double, before: Double) -> Double {
        guard half > before, 2 * half - before + RealWorldDemo.platformMargin <= loopReach - loopRamp else { return 0 }
        return before - half
    }

    /// The `level`th loop out (from 1): its reach and its ramp.
    /// Decision 1781: `rampExtra` widens level-1 (50 → 75 m) and level-2
    /// (100 → 125 m) loop ramps while keeping level-3 at 150 m so every
    /// adjacent loop pair keeps ≥ 4.22 m lateral clearance at switches.
    func reach(level: Int) -> Double { loopReach + Double(level - 1) * loopRamp }
    func ramp(level: Int) -> Double { Double(level) * loopRamp + (level <= 2 ? rampExtra : 0) }
}

/// A real line bought, as the session laid it out: every node, edge,
/// station, platform and train, so the command log replays it without the
/// real data (decision 193).
public struct RealLineAcquisition: Hashable, Sendable, Codable {
    /// A node of a piece built before.
    public struct NodeAt: Hashable, Sendable, Codable {
        public let piece: Int
        public let node: Int
    }

    /// A stretch of track: its nodes, the first and last perhaps nodes of
    /// pieces built before, and its edges between them, each `distances`
    /// along the plan's path; `together`, built as one (a passing loop,
    /// ``GameWorld/buildTrackEdges(_:)``). `ground` is read in first.
    public struct Piece: Hashable, Sendable, Codable {
        public let nodes: [WorldCoordinate]
        public let start: NodeAt?
        public let end: NodeAt?
        public let curves: [TrackCurve]
        public let distances: [Double]
        public let structure: TrackStructure
        public let together: Bool
        public let ground: [PlanPoint]
        /// SHALUN-ONE-ISLAND: whether its first node is one the world
        /// already has, exactly at its first position (the other line's
        /// track the line leaves); `nil` for one it builds (and in the logs
        /// of before).
        public var startsOnTrack: Bool? = nil
        /// GRADE-CROSSING-SHALUN: its nodes (by index) that stand on a
        /// track the world already has, which is split there, the piece
        /// crossing it on the flat; `nil` for none (and in the logs of
        /// before).
        public var crossings: [Int]? = nil
        /// BRANCH-SHORT-BRIDGE (decision 950): what carries each of its
        /// edges, where some differ from ``structure`` (the real line's
        /// short bridges); `nil` where all are ``structure`` (and in the
        /// logs of before). Read through ``structure(ofEdge:)``.
        public var structures: [TrackStructure]? = nil
        /// ZIGZAG-REVERSE (decision 1149): whether it is mountain track
        /// (decision 515), steeper than other track may be; `nil` for
        /// not (and in the logs of before).
        public var mountain: Bool? = nil
        /// TATENO-ZIGZAG (decision 1161): where its track folds at a
        /// switchback: no edge is built from node `edge` (a dead-end
        /// tail's end) to the next, and that next node is node `turnout`
        /// again, which the edge after leaves back the way the tail came.
        public struct Fold: Hashable, Sendable, Codable {
            public let edge: Int
            public let turnout: Int
        }
        /// TATENO-ZIGZAG (decision 1161): its folds, in order; `nil` for
        /// none (and in the logs of before).
        public var folds: [Fold]? = nil
        /// SHARED-CORRIDOR-AEL-WIRING (decision 1281): a stretch of it
        /// that is not built, the line's trains running there on another
        /// line's track: no edge from node `from` on to node `to`, and
        /// none of the nodes between them.
        public struct Gap: Hashable, Sendable, Codable {
            public let from: Int
            public let to: Int
        }
        /// SHARED-CORRIDOR-AEL-WIRING (decision 1281): its gaps, in
        /// order; `nil` for none (and in the logs of before).
        public var gaps: [Gap]? = nil
        /// QUAD-TRACK-PHASE2A-ENGINE (decision 1307): on a four-track
        /// line, the lane whose trains run on it (``QuadTrackLaying``);
        /// `nil` for track of no lane (a crossover, and every piece
        /// before).
        public var lane: RunLane? = nil
        /// Decision 1307: with ``lane``, whether its trains run along it
        /// toward its last node (up the line's way); `nil` for track of
        /// no lane.
        public var up: Bool? = nil
    }

    /// SHALUN-ONE-ISLAND: a line whose trains run on the track of the
    /// line `line` (a real line's id) as far as its stop `stop`, past
    /// which its own track leaves the platform track `platform` names:
    /// at that station they stop there both ways, and at the stations
    /// before it where `line`'s trains do.
    public struct Joining: Hashable, Sendable, Codable {
        public let line: String
        public let stop: Int
        /// The station's platform on the track left, by its edge's far
        /// node: where the line's own track starts.
        public let at: WorldCoordinate
        /// GRADE-CROSSING-SHALUN: the platform track its trains coming
        /// back take there, by its edge's far node, where its second track
        /// starts; `nil` where they take `at`'s both ways (decision 885 as
        /// first laid).
        public var inbound: WorldCoordinate? = nil
    }

    /// A place on a piece: `distance` along its path.
    public struct PieceAt: Hashable, Sendable, Codable {
        public let piece: Int
        public let distance: Double
    }

    /// A station: one the company has (the junction's, decision 315 §4),
    /// or a new one by its real name at `at`, with `demand` where a managed
    /// company sets ridership rather than the land.
    public struct Stop: Hashable, Sendable, Codable {
        public let name: String
        public let at: PlanPoint
        public let existing: StationID?
        public let demand: StationDemand
        /// Decision 1153: whether it is a signal station, where the line's
        /// trains only stop to turn back (a zigzag's upper tail) and nobody
        /// boards: `nil` for none (and in the logs of before).
        public var signal: Bool? = nil
    }

    /// A platform of stop `stop`, from `at` on for `length`.
    public struct Platform: Hashable, Sendable, Codable {
        public let stop: Int
        public let at: PieceAt
        public let length: Int64
    }

    /// A train standing at a platform beginning at `at` overnight, facing
    /// along its piece or back.
    public struct Start: Hashable, Sendable, Codable {
        public let name: String
        public let at: PieceAt
        public let forward: Bool
        /// SHALUN-ONE-ISLAND: a platform of the company's it stands at
        /// instead, at a station of the line it joins (``joins``); `nil`
        /// for one on its own track (and in the logs of before).
        public var onPlatform: TrackPlatform? = nil
        /// Decision 1740: at a tandem depot's siding (whose platform
        /// begins at `at`), the slot it stands at, its head `slot` trains
        /// and gaps short of the platform's far end
        /// (`GameWorld.depotStablingSlots(_:length:)`); `nil` for one at
        /// the far end of a platform its own length (and in the logs of
        /// before).
        public var slot: Int? = nil
    }

    public let realLine: String
    public let pieces: [Piece]
    public let stops: [Stop]
    public let platforms: [Platform]
    public let lineName: String
    public let color: LineColor?
    public let runs: [LineRun]
    public let trains: [Start]
    public let cars: Int
    /// Decision 400: the type of its trains, the game's light metro on a
    /// light rail; `nil` for the game's first (and in the logs of before).
    public let trainType: TrainType?
    /// The real riders a day of its stations past the junction (decision
    /// 298), which its price pays for.
    public let dailyRiders: Int64
    /// Decision 400 (10j-3): what kind of railway it is, which sets what
    /// each of its riders costs; `nil` for a branch line (and in the logs
    /// of before, a light rail's then priced as one).
    public let tier: LineAcquisition.Tier?
    /// Decision 401: the tiles under it the company does not own yet, on a
    /// map bought tile by tile, in the order they are bought, each beside
    /// one owned by then; `nil` for none (and in the logs of before).
    public let tiles: [MapTile]?
    /// Decision 479: the real depot bought with it, the line's; `nil` for
    /// none (and in the logs of before).
    public let depot: Depot?
    /// Decision 535: the line's other real depots (the Wenhu Line's second,
    /// past its other end); `nil` for none (and in the logs of before).
    public let moreDepots: [Depot]?
    /// Decision 528: the track the same line left when it was bought and
    /// removed before, taken up first; `nil` for none (and in the logs of
    /// before).
    public let clearing: RealLineClearing?
    /// Decision 535 (continued, KLRT): whether the line is a ring, its
    /// runs going round it (``LineRun/way``, along ``stops``); `nil` for
    /// a line with ends (and in the logs of before).
    public let ring: Bool?
    /// Decision 1066 (SHINKANSEN-THROUGH): an additional through service line
    /// created alongside this acquisition (Mizuho and Sakura running across
    /// the Kyushu and Sanyo Shinkansen through the shared Hakata platforms).
    public struct ThroughService: Hashable, Sendable, Codable {
        public let realLine: String
        public let lineName: String
        public let color: LineColor?
        public let beforeJoin: [StationID]
        public let ownStops: [Int]
        public let runs: [LineRun]
        public let cars: Int
        public let trainType: TrainType
        public let trains: [Start]
        public let depots: [StationID]?
        /// Decision 1126 (SHINKANSEN-THROUGH-KAGOSHIMA): the indices of the
        /// joined line's runs the through service takes over, taken off
        /// that line when it is built; `nil` for none (decision 1066's
        /// Kumamoto–Kokura service, and in the logs of before).
        public let takesRuns: [Int]?

        public init(
            realLine: String, lineName: String, color: LineColor?, beforeJoin: [StationID], ownStops: [Int],
            runs: [LineRun], cars: Int, trainType: TrainType, trains: [Start], depots: [StationID]? = nil,
            takesRuns: [Int]? = nil
        ) {
            self.realLine = realLine
            self.lineName = lineName
            self.color = color
            self.beforeJoin = beforeJoin
            self.ownStops = ownStops
            self.runs = runs
            self.cars = cars
            self.trainType = trainType
            self.trains = trains
            self.depots = depots
            self.takesRuns = takesRuns
        }
    }

    /// SHALUN-ONE-ISLAND: the line whose track it runs on to where it
    /// leaves it; `nil` for one on its own track (and in the logs of
    /// before).
    public let joins: Joining?
    /// Decision 1066 (SHINKANSEN-THROUGH): a through service line running
    /// across this line and the line it joins; `nil` for none (and in the
    /// logs of before).
    public let through: ThroughService?
    /// Decision 2565: whether buying it turns the world's block sections on
    /// (decision 212), first: a game of simple rules buying one of
    /// ``RealBranchLine/turnsBlockSectionsOn``; `nil` for not (and in the
    /// logs of before).
    public let blockSections: Bool?

    /// Decision 1341: every train the purchase buys and pays for: its own
    /// and, for a line that brings a through service (decision 1066), the
    /// through service's. What its card and its status line count.
    public var trainsBought: Int {
        trains.count + (through?.trains.count ?? 0)
    }

    public init(
        realLine: String, pieces: [Piece], stops: [Stop], platforms: [Platform], lineName: String, color: LineColor?, runs: [LineRun],
        trains: [Start], cars: Int, trainType: TrainType? = nil, dailyRiders: Int64, tiles: [MapTile]?, tier: LineAcquisition.Tier? = nil,
        depot: Depot? = nil, moreDepots: [Depot]? = nil, clearing: RealLineClearing? = nil, ring: Bool? = nil, joins: Joining? = nil,
        through: ThroughService? = nil, blockSections: Bool? = nil
    ) {
        self.realLine = realLine
        self.pieces = pieces
        self.stops = stops
        self.platforms = platforms
        self.lineName = lineName
        self.color = color
        self.runs = runs
        self.trains = trains
        self.cars = cars
        self.trainType = trainType
        self.dailyRiders = dailyRiders
        self.tiles = tiles
        self.tier = tier
        self.depot = depot
        self.moreDepots = moreDepots
        self.clearing = clearing
        self.ring = ring
        self.joins = joins
        self.through = through
        self.blockSections = blockSections
    }

    /// It, taking `clearing` up first (decision 528).
    func clearing(_ clearing: RealLineClearing?) -> RealLineAcquisition {
        RealLineAcquisition(
            realLine: realLine, pieces: pieces, stops: stops, platforms: platforms, lineName: lineName, color: color, runs: runs, trains: trains,
            cars: cars, trainType: trainType, dailyRiders: dailyRiders, tiles: tiles, tier: tier, depot: depot, moreDepots: moreDepots,
            clearing: clearing, ring: ring, joins: joins, through: through, blockSections: blockSections
        )
    }

    /// STATION-ALIGN-APPLY (decision 1022): how far from the line's way a
    /// real platform's ends may lie for the station to be laid along it.
    static let realPlatformReach = 80 * metre

    /// STATION-ALIGN-APPLY (decision 1022): the stations at `at` along a
    /// line's way `length` long, each moved so its platforms' middle is
    /// the middle of the real platforms' ends `realEnds` (along the same
    /// way; `nil` where OpenStreetMap has none), so the platforms `half`
    /// either side of it lie along the real ones. A station stays where it
    /// was where that is more than ``RealPlatformEnds/farthest`` metres
    /// off, where the real platforms are shorter than 10 m (a mark, not a
    /// platform), where an end's loops would leave the way (`endReach`
    /// from its end; no farther in than that, or than it was where it was
    /// farther), or where it would come nearer a neighbour than
    /// `gap` (two platforms and their loops) and nearer than it was.
    static func alignedStations(
        _ at: [(along: Double, away: Double)], realEnds: [(Double, Double)?], half: Double, length: Double, endReach: Double, gap: Double
    ) -> [(along: Double, away: Double)] {
        var placed = at
        let wanted: [Double?] = at.indices.map { index in
            guard index < realEnds.count, let (first, last) = realEnds[index], last - first >= 10 * metre else { return nil }
            let middle = (first + last) / 2
            guard abs(middle - at[index].along) <= RealPlatformEnds.farthest * metre else { return nil }
            // Never farther past the room an end needs than it was.
            let low = min(index == 0 ? endReach : half + RealWorldDemo.platformMargin, at[index].along)
            let high = max(length - (index == at.count - 1 ? endReach : half + RealWorldDemo.platformMargin), at[index].along)
            guard low <= high else { return nil }
            return min(max(middle, low), high)
        }
        func clear(_ value: Double, of index: Int, from neighbour: Int) -> Bool {
            guard at.indices.contains(neighbour) else { return true }
            let before = abs(at[index].along - at[neighbour].along)
            // One before is where it was left; one after may yet move.
            let candidates = neighbour < index ? [placed[neighbour].along] : [placed[neighbour].along, wanted[neighbour] ?? placed[neighbour].along]
            return candidates.allSatisfy { other in
                let distance = abs(value - other)
                return distance >= min(gap, before) && (value - other).sign == (at[index].along - at[neighbour].along).sign
            }
        }
        for index in at.indices {
            guard let value = wanted[index], clear(value, of: index, from: index - 1), clear(value, of: index, from: index + 1) else { continue }
            placed[index] = (value, at[index].away)
        }
        return placed
    }

    /// Decision 1781 (REAL-LINE-PLATFORM-LENGTH-TRUE-SCALE): clamps each
    /// station's measured real platform length (`targetLengths`) between
    /// `baseLengths` (the line's own train minimum) and what fits clear of
    /// the path ends and adjacent stations' platforms, passing loops and
    /// turnouts (`clearances` between stop `i` and `i + 1`). Never shrinks a
    /// station below `baseLengths[i]`.
    static func clampedPlatformLengths(
        along: [Double],
        pathLength: Double,
        baseLengths: [Int64],
        targetLengths: [Int64],
        deepestLevels: [Int],
        openEnds: [Int],
        leavingFirst: Bool,
        clearances: [Double],
        layoutForHalf: (Int, Double) -> RealLineLayout
    ) -> [Int64] {
        guard along.count == baseLengths.count,
              along.count == targetLengths.count,
              along.count == deepestLevels.count,
              along.count == openEnds.count
        else { return targetLengths }
        var halves = targetLengths.map { Double($0) / 2 }
        let floorHalves = baseLengths.map { Double($0) / 2 }
        let probeHalf = 10_000 * metre
        func reach(_ index: Int, half: Double) -> Double {
            if leavingFirst && index == 0 { return 0 }
            let level = deepestLevels[index]
            if level > 0 { return layoutForHalf(index, half).reach(level: level) }
            return half + RealWorldDemo.platformMargin
        }
        func overhead(_ index: Int) -> Double {
            if leavingFirst && index == 0 { return 0 }
            let level = deepestLevels[index]
            if level > 0 { return layoutForHalf(index, probeHalf).reach(level: level) - probeHalf }
            return RealWorldDemo.platformMargin
        }
        // Keep ends inside path bounds where not open-ended at the platform.
        if !along.isEmpty, !leavingFirst, openEnds[0] == 0, halves[0] > floorHalves[0] {
            let available = max(0, along[0] - metre)
            if reach(0, half: halves[0]) > available {
                halves[0] = max(floorHalves[0], available - overhead(0))
            }
        }
        if let last = along.indices.last, !(leavingFirst && last == 0), openEnds[last] == 0, halves[last] > floorHalves[last] {
            let available = max(0, pathLength - along[last] - metre)
            if reach(last, half: halves[last]) > available {
                halves[last] = max(floorHalves[last], available - overhead(last))
            }
        }
        // Keep adjacent stations' spans clear of each other and any ramp/crossover between them.
        if along.count >= 2 {
            for i in 0..<(along.count - 1) {
                let next = i + 1
                let distance = along[next] - along[i]
                let clearance = i < clearances.count ? clearances[i] : 2 * RealWorldDemo.shortestEdge
                let r1 = reach(i, half: halves[i])
                let r2 = reach(next, half: halves[next])
                let excess = r1 + r2 + clearance - distance
                guard excess > 0 else { continue }
                let slack1 = max(0, r1 - reach(i, half: floorHalves[i]))
                let slack2 = max(0, r2 - reach(next, half: floorHalves[next]))
                let totalSlack = slack1 + slack2
                guard totalSlack > 0 else { continue }
                let cut1 = min(slack1, excess * slack1 / totalSlack)
                let cut2 = min(slack2, excess - cut1)
                let extra1 = min(slack1 - cut1, max(0, excess - cut1 - cut2))
                let totalCut1 = cut1 + extra1
                if totalCut1 > 0 {
                    halves[i] = max(floorHalves[i], (r1 - totalCut1) - overhead(i))
                }
                if cut2 > 0 {
                    halves[next] = max(floorHalves[next], (r2 - cut2) - overhead(next))
                }
            }
        }
        return along.indices.map { index in
            guard targetLengths[index] > baseLengths[index] else { return targetLengths[index] }
            let clamped = Int64((2 * halves[index]).rounded(.down))
            return min(targetLengths[index], max(baseLengths[index], clamped))
        }
    }

    /// Cars per train: the DR1000's three (decision 315's reference row).
    static let carsPerTrain = 3
    static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// How far past each end the track runs on, so a loop at a terminal
    /// has room: a loop's reach and a little.
    static let runOn = RealWorldDemo.loopReach + 60 * metre
    /// How near the real junction a station of the company's is the one
    /// the line joins (decision 295's 450 m).
    static let junctionReach = 450 * metre
    /// How far a real station may be from its line's centre line.
    static let stationReach = 150 * metre
    /// ZHUZHONG-LEVEL: how far an interchange end's loop lies from its
    /// track: close enough that the 3D map draws no island between the two
    /// (half of it under ``Map3DScene/Builder``'s narrowest platform and
    /// edge, 2.6 m, even where the curve opens it a little), so each faces
    /// out: one to its side platform, the other across the island to the
    /// other line.
    static let interchangeLoopOffset = 4.5 * metre
    /// Decision 489: how far beside the other line's track a line bought
    /// after it is laid where they part: clear of its double track, with
    /// the end's loops two deep (12 m) and the 4 m between tracks.
    static let besideOffset = 30 * metre
    /// Decision 748: how far apart the two tracks either side of an island
    /// platform (``RealBranchLine/islandStations``) stand: decision 741's
    /// 11 m (``PlatformTrackLayout/island``), room for the 3D map to draw
    /// the island between two trains.
    static let islandSpacing = Double(PlatformTrackLayout.island.spacing)
    /// Decision 748: how far an island end's other loops stand from its
    /// first track, on the side away from the island: beyond the 15 m
    /// within which the 3D map pairs a platform with the nearest track
    /// across from it, so the first track's platform pairs with the
    /// island's other track (a loop 6 m away would be the nearer partner,
    /// too near for an island, and leave the island half drawn); the
    /// loops beyond it 6 m apart as an end's are.
    static let besideIslandOffset = 16 * metre

    /// Decision 462: how far over the ground a station stood up to clear
    /// the company's track there (decision 809) stands at least: as high
    /// as a station on the ground beside it may, and the clearance of
    /// track crossing over track (``TrackStructure/clearance``) above that.
    static let raisedStation = RealWorldDemo.stationReach + Double(TrackStructure.clearance)

    /// Decision 1023: how far over the ground a station on its line's real
    /// viaduct stands at least: as high as the viaduct between stations
    /// (``TrackRise/carriedHeight``, 10 m), as real elevated stations'
    /// rails are 10–12 m up (Hakata 12.3 m, Kumamoto 10 m, the Taipei MRT
    /// shells' 9 m); at ``raisedStation``'s 16 m their rails stood some
    /// 17.8 m up. Where its track then meets another at one level, the
    /// purchase's later tries (decision 552's clearing, decision 809's
    /// standing up) hold it clear as before.
    static let viaductStation = TrackRise.carriedHeight

    /// Decision 462: whether a station `at` along a line's path, its
    /// neighbours `before` and `after` (`nil` at an end), stands on the
    /// real line's viaduct: a bridge at least ``TrackRise/shortestCarried``
    /// long under it carries the line on at least that far toward each
    /// neighbour. A station beside another line's viaduct, which its path
    /// runs along only a little way (the Neiwan Line's at Zhuzhong, beside
    /// the Liujia Line's), stays on the ground.
    static func isRaised(at: Double, before: Double?, after: Double?, carried: [TrackRise.Carried]) -> Bool {
        let reach = TrackRise.shortestCarried
        return carried.contains { stretch in
            stretch.kind == .bridge && stretch.range.contains(at)
                && before.map { stretch.range.lowerBound <= at - min(reach, at - $0) } ?? true
                && after.map { stretch.range.upperBound >= at + min(reach, $0 - at) } ?? true
        }
    }

    /// Decision 678: how far under the ground a station in the real line's
    /// tunnel stands at least: where the real tunnel's bounds keep the
    /// track either side of it (``TrackRise/carriedDepth``), so they and
    /// the station's do not clash.
    static let sunkStation = TrackRise.carriedDepth

    /// Decision 867: how far past a real tunnel's end a station's middle
    /// may be and still stand in it (``isSunk(at:before:after:carried:)``):
    /// about half a platform.
    static let sunkNear = 96.0 * RealWorldDemo.metre

    /// Decision 678, decision 462's other half: whether a station `at`
    /// along a line's path, its neighbours `before` and `after` (`nil` at
    /// an end), stands in the real line's tunnel: a tunnel at least
    /// ``TrackRise/shortestCarried`` long over it carries the line on at
    /// least that far toward each neighbour.
    ///
    /// Decision 867: the tunnel may begin or end up to ``sunkNear`` from
    /// the station's middle. The real tunnels are drawn from one
    /// station's middle to the next's (the Tung Chung Line's from Hong
    /// Kong, the Hakozaki Line's from Gofukumachi), so a station at a
    /// tunnel's end stood on its very edge and was in it or not by a
    /// rounding.
    static func isSunk(at: Double, before: Double?, after: Double?, carried: [TrackRise.Carried]) -> Bool {
        let reach = TrackRise.shortestCarried
        return carried.contains { stretch in
            stretch.kind == .tunnel && stretch.isLong
                && stretch.range.lowerBound - sunkNear <= at && at <= stretch.range.upperBound + sunkNear
                && before.map { stretch.range.lowerBound <= at - min(reach, at - $0) } ?? true
                && after.map { stretch.range.upperBound >= at + min(reach, $0 - at) } ?? true
        }
    }

    /// Decision 401: `tiles` in an order the company can buy them, each
    /// beside one owned or bought before it (``GameWorld/buyMapTile(_:passingMilestone:)``),
    /// by row and then column among those it could buy next; `nil` when
    /// some never touch the land owned.
    static func buyingOrder(of tiles: Set<MapTile>, owned: [MapTile]) -> [MapTile]? {
        var reached = Set(owned), left = tiles.subtracting(reached), order: [MapTile] = []
        while !left.isEmpty {
            guard let next = left.sorted().first(where: { $0.neighbours.contains(where: reached.contains) }) else { return nil }
            order.append(next)
            reached.insert(next)
            left.remove(next)
        }
        return order
    }
}

/// What buying a line costs, item by item (decision 315 §2).
public struct RealLineAcquisitionPrice: Hashable, Sendable {
    /// The tiles under it not owned yet (decision 401).
    public let land: Money
    /// Its track, stations and platforms, at the game's prices.
    public let building: Money
    public let trains: Money
    /// Its riders (``LineAcquisition/value(ofDailyRiders:tier:)``).
    public let riders: Money

    public var total: Money { land + building + trains + riders }
}

/// The offer of a line: what the purchase lays and costs, or why it
/// cannot be bought here.
public struct RealLineOffer: Sendable {
    public let line: RealBranchLine
    public let acquisition: RealLineAcquisition?
    public let price: RealLineAcquisitionPrice?
    /// Why it cannot be bought, as the player reads it.
    public let problem: String?
    /// Decision 1919: the purchase built to price it, for the purchase
    /// itself to take over; `nil` where it is built again.
    var trial: RealLineTrial?

    /// Decision 993: what the card says under the price of a line that
    /// pays a monthly fee once bought; `nil` for any other.
    public func monthlyFeeText(in language: DisplayLanguage) -> String? {
        let fee = RealBranchLine.monthlyFee(of: line.id)
        guard fee > .zero else { return nil }
        return language.text(
            "Once bought, it pays \(fee.moneyText) a month for its upkeep.",
            "買下後每月另付維護費 \(fee.moneyText)。"
        )
    }

    /// The card's price rows (decision 315 §2), and the total last.
    public func priceRows(in language: DisplayLanguage) -> [(label: String, amount: Money)] {
        guard let price, let acquisition else { return [] }
        let tiles = acquisition.tiles?.count ?? 0
        let land = tiles == 0 ? [] : [
            (label: language.text("\(tiles) \(tiles == 1 ? "tile" : "tiles") of land along it", "沿線的 \(tiles) 塊地"), amount: price.land),
        ]
        return land + [
            (language.text("Track, stations and platforms", "軌道、車站與月台"), price.building),
            (language.text("\(acquisition.trainsBought) trains", "\(acquisition.trainsBought) 列車"), price.trains),
            // Decision 595: a branch line's set out from its stations each
            // day once it is bought.
            (line.isUrban ? language.text("Its regulars along the line", "沿線的常客") : language.text(
                "Its regulars along the line, about \(acquisition.dailyRiders.formatted()) a day",
                "沿線的常客：每天約 \(acquisition.dailyRiders.formatted()) 人"
            ), price.riders),
            (language.text("Total", "合計"), price.total),
        ]
    }

    /// What the purchase brings, in a line.
    public func summaryText(in language: DisplayLanguage) -> String {
        let stops = line.stops.count
        guard let acquisition else { return language.text("\(stops) stations", "\(stops) 站") }
        // Decision 535 (continued, KLRT): a ring has no ends to name.
        let summary = line.isRing ? language.text(
            "Round the ring: \(stops) stations, \(acquisition.trainsBought) trains and the real timetable",
            "繞一圈：\(stops) 站、\(acquisition.trainsBought) 列車與真實班次"
        ) : language.text(
            "\(line.stops.first ?? "") to \(line.stops.last ?? ""): \(stops) stations, \(acquisition.trainsBought) trains and the real timetable",
            "\(line.stops.first ?? "")—\(line.stops.last ?? "")：\(stops) 站、\(acquisition.trainsBought) 列車與真實班次"
        )
        // Decision 528: what it takes up first.
        guard let clearing = acquisition.clearing else { return summary }
        return summary + language.text(". ", "。") + clearing.text(in: language)
    }

    /// What the company still lacks to buy it with `balance`, or `nil`
    /// when it has enough (or there is nothing to buy).
    public func shortfallText(balance: Money, in language: DisplayLanguage) -> String? {
        guard let total = price?.total else { return nil }
        return RealLineLoanPlan.shortfallText(total: total, balance: balance, availableLoan: nil, in: language)
    }

    /// What the company still lacks to buy it with `balance`, accounting for
    /// `availableLoan` in management mode (decision 1782), or `nil` when it
    /// already has enough (or there is nothing to buy).
    public func shortfallText(balance: Money, availableLoan: Money, in language: DisplayLanguage) -> String? {
        guard let total = price?.total else { return nil }
        return RealLineLoanPlan.shortfallText(total: total, balance: balance, availableLoan: availableLoan, in: language)
    }

    /// Financing plan to borrow the shortfall and buy this line in `world`,
    /// or `nil` when the offer has a problem, cash already covers it, or
    /// borrowing cannot cover the shortfall (decision 1782).
    public func loanPlan(in world: GameWorld) -> RealLineLoanPlan? {
        guard acquisition != nil, problem == nil, let total = price?.total else { return nil }
        return RealLineLoanPlan.plan(price: total, in: world)
    }

    /// What the card says when the game has real transfers off.
    public static func transfersOffText(in language: DisplayLanguage) -> String {
        language.text(
            "Real transfers are off: the line has only the riders of the towns along it.",
            "關掉了真實轉乘，這條線只有沿線城鎮的旅客。"
        )
    }
}

extension GameSession {
    // MARK: - On sale

    /// The branch lines this map sells (decision 315 §1): on a real-world
    /// map with the real trains loaded, each whose stations all lie in the
    /// world and that the company has not bought.
    public var buyableRealLines: [RealBranchLine] {
        // Decision 328: worked out again only when the map, the lines
        // bought or the railways change, not at every tick while a panel
        // asks (some 2 ms each time).
        realLineSale.lines
    }

    /// The lines on sale and those the map holds only part of, worked out
    /// again only when what they come from changes.
    var realLineSale: RealLineSale {
        let key = BuyableRealLinesKey(bounds: world.bounds, anchor: world.geoAnchor, bought: world.acquisitions, railways: railwaysRevision, highSpeedRail: RealBranchLine.sellsHighSpeedRail(world))
        if let memo = buyableRealLinesMemo, memo.key == key { return memo.sale }
        let sale = workOutRealLineSale()
        buyableRealLinesMemo = (key, sale)
        return sale
    }

    private func workOutRealLineSale() -> RealLineSale {
        guard let railways, let frame = RealWorldFrame(world: world) else { return RealLineSale(lines: [], partlyOnTheMap: [], bought: false) }
        var sale = RealLineSale(lines: [], partlyOnTheMap: [], bought: false)
        var lines = RealBranchLine.names.keys.sorted().compactMap { network -> RealBranchLine? in
            guard let runs = railways.branchRuns[network], let names = RealBranchLine.names[network] else { return nil }
            return RealBranchLine(network: network, english: names.english, chinese: names.chinese, stops: runs.stops)
        }
        // Decision 862: every line the map holds whole, bought or not,
        // by its id, with its whole line's stops: which lines share a
        // station does not change as they are bought.
        var whole: [(id: String, system: String, stops: [String])] = lines.map { ($0.id, $0.system, $0.stops) }
        // Decision 400: the light rails; one sharing its first stations
        // with a line bought, from where they part, or not at all where its
        // trips from there do not fit.
        // Decision 697: and an open overseas city's, which have runs only
        // when its files are read.
        for rail in RealBranchLine.urbanLines + RealBranchLine.overseasLines {
            let id = "\(RealBranchLine.dataSystem(of: rail.system)):\(rail.network)"
            let onSale = RealBranchLine.onSale(rail, in: world, railways: railways)
            // KS-OLD-SAVE-SOUTH: one sold only as far as this map holds it
            // shares the stations it is sold with; one sold only where
            // another is so shares none where it is not.
            if let onSale, onSale.endsAt != nil {
                whole.append((id, rail.system, onSale.stops))
            } else if onSale != nil || RealBranchLine.soldOnlyWhereShort[id] == nil, let runs = RealBranchLine.metroRuns(of: id, after: nil, in: railways) {
                whole.append((id, rail.system, runs.stops))
            }
            guard let line = onSale else {
                if world.acquisition(of: id) != nil { sale.bought = true }
                continue
            }
            lines.append(line)
        }
        func isOnTheMap(_ name: String, system: String) -> Bool {
            realPoint(of: name, system: system, railways: railways, frame: frame).map { world.bounds.contains($0.plan) } ?? false
        }
        for line in lines {
            guard world.acquisition(of: line.id) == nil else {
                sale.bought = true
                continue
            }
            let onTheMap = line.stops.count { isOnTheMap($0, system: line.system) }
            if onTheMap == line.stops.count {
                sale.lines.append(line)
            } else if onTheMap > 0 {
                sale.partlyOnTheMap.append(line)
            }
        }
        // Decision 862: the lines on sale that share a station with
        // another the map holds whole (one bought too) are sold together.
        whole.removeAll { line in !line.stops.allSatisfy { isOnTheMap($0, system: line.system) } }
        // Decision 1058: but one that only meets them at an interchange.
        let groups = RealLineBundle.groups(of: whole.map { (RealLineBundle.groupingSystem(of: $0.id, system: $0.system), $0.stops) })
        let groupOf = Dictionary(zip(whole.map(\.id), groups), uniquingKeysWith: { first, _ in first })
        var together: [Int: [RealBranchLine]] = [:], order: [Int] = []
        for (index, line) in sale.lines.enumerated() {
            // A line the list does not hold whole (none today) is sold alone.
            let group = groupOf[line.id] ?? -1 - index
            if together[group] == nil { order.append(group) }
            together[group, default: []].append(line)
        }
        sale.bundles = order.compactMap { together[$0].map(RealLineBundle.init) }
        return sale
    }

    /// Decision 336: why the lines panel lists no real line for sale, in a
    /// line; `nil` while it lists some, and in the tutorial or a lesson.
    public var realLinesForSaleNote: String? {
        guard tutorial == nil, lesson == nil else { return nil }
        guard world.geoAnchor != nil else {
            return language.text(
                "Real branch lines are for sale on real-world maps.",
                "真實支線只在實景地圖上可以收購。"
            )
        }
        guard railways != nil else {
            return language.text("The real railways are still loading.", "真實鐵路還在載入。")
        }
        let sale = realLineSale
        guard sale.lines.isEmpty else { return nil }
        if !sale.partlyOnTheMap.isEmpty {
            let names = sale.partlyOnTheMap.map { $0.name(in: language) }.joined(separator: language.text(" and ", "、"))
            return language.text(
                "This map holds only part of the \(names). A line is for sale when all its stations are on the map.",
                "這張地圖只框到\(names)的一部分。整條線的車站都在地圖上，才可以收購。"
            )
        }
        if sale.bought {
            return language.text("You own every real branch line on this map.", "這張地圖上的真實支線都是你的了。")
        }
        return language.text("No real branch line runs through this map.", "這張地圖上沒有可以收購的真實支線。")
    }

    /// The branch line on sale that real station `name` (its Chinese name)
    /// is on past its junction, if any; or, of `system`, the line on sale
    /// of that system (a light rail's first station is its own).
    public func buyableRealLine(through name: String, system: String = RealBranchLine.tra) -> RealBranchLine? {
        buyableRealLines.first { $0.system == system && ($0.paysForFirstStop ? $0.stops[...] : $0.stops.dropFirst()).contains(name) }
    }

    /// The branch line on sale that station `id` stands on past its
    /// junction, by the real station beside it (decision 315 §1), if any.
    public func buyableRealLine(at id: StationID) -> RealBranchLine? {
        guard let station = world.station(id: id), !station.isDepot,
              let place = nearestRealStation(to: station.point) else { return nil }
        return place.stations.lazy.compactMap { self.buyableRealLine(through: $0.chinese, system: $0.system.id) }.first
    }

    /// Opens the purchase card for `line` (decision 497): at once, saying
    /// it is being prepared (``preparingRealLine``), while the line is laid
    /// out and priced off the main actor (``realLineLaying``; up to 2 s on
    /// a real map of 64 stations, all of it a frozen screen before). The
    /// offer shows only if it was laid out on the world as it still is
    /// (``commandRevision`` and the railways unchanged); otherwise it is
    /// laid out again on the world as it is now. Closing the card drops it.
    /// Decision 862: the card is that of the bundle `line` is sold in,
    /// every line that shares a station with it.
    /// Decision 1932: a running game is paused until the card closes.
    public func offerRealLine(_ line: RealBranchLine) {
        let bundle = realLineBundle(of: line)
        pauseForRealLineCard()
        preparingRealLine = bundle
        shownRealLineOffer = nil
        layRealLineOffer(bundle)
    }

    private func layRealLineOffer(_ bundle: RealLineBundle) {
        realLineOfferTask?.cancel()
        let laying = realLineLaying, revision = commandRevision, railways = railwaysRevision, releases = trialReleases
        realLineOfferTask = Task {
            let offer = await Task.detached(priority: .userInitiated) { laying.offer(for: bundle) }.value
            guard !Task.isCancelled, preparingRealLine == bundle else { return }
            guard commandRevision == revision, railwaysRevision == railways else {
                layRealLineOffer(bundle)
                return
            }
            realLineOfferTask = nil
            // The offer first: with neither, the card is closed.
            shownRealLineOffer = trialReleases == releases ? offer : offer.withoutTrials
            preparingRealLine = nil
        }
    }

    /// Closes the purchase card, or stops preparing it.
    public func closeRealLineOffer() {
        realLineOfferTask?.cancel()
        realLineOfferTask = nil
        preparingRealLine = nil
        shownRealLineOffer = nil
    }

    /// Waits for the offer being prepared, if any (for the tests).
    func realLineOfferPrepared() async {
        while let task = realLineOfferTask {
            await task.value
            if realLineOfferTask == task { break }
        }
    }

    private func realPoint(of name: String, system: String, railways: RealRailways, frame: RealWorldFrame) -> WorldVector? {
        RealLineLaying.realPoint(of: name, system: system, railways: railways, frame: frame)
    }

    /// What laying out and pricing a real line reads of the session, taken
    /// as it is now (decision 497).
    var realLineLaying: RealLineLaying {
        var laying = RealLineLaying(
            world: world, railways: railways, traces: realRailwayTraces, language: language, population: population, places: places,
            water: water, coverage: coverage, heights: heights
        )
        laying.sharesCorridors = sharesCorridors
        laying.depotsOnRealTracks = depotsOnRealTracks
        return laying
    }

    /// ``RealLineLaying/offer(for:)`` on the world as it is now, on the
    /// main actor.
    public func realLineOffer(for line: RealBranchLine) -> RealLineOffer {
        realLineLaying.offer(for: line)
    }

    func realLineOffer(for line: RealBranchLine, raising: RealLineLaying.StationRaising, depot: Bool = true) -> (offer: RealLineOffer, crossesTrack: Bool) {
        let laid = realLineLaying.offer(for: line, raising: raising, depot: depot)
        return (laid.offer, laid.crossesTrack)
    }

    func build(_ acquisition: RealLineAcquisition, in world: inout GameWorld, recording: Bool = true) throws(GameError) -> RealLineAcquisitionPrice {
        // Decision 1919: as its offer built it, on this very world.
        if recording, let trial = RealLineTrial.inHand.first(where: { $0.acquisition == acquisition }), let built = trial.built(on: world) {
            world = built
            return trial.price
        }
        return try realLineLaying.build(acquisition, in: &world, recording: recording)
    }

    func buildStepByStep(_ acquisition: RealLineAcquisition, in world: inout GameWorld, recording: Bool = true) throws(GameError) -> RealLineAcquisitionPrice {
        try realLineLaying.buildStepByStep(acquisition, in: &world, recording: recording)
    }
}

/// Decision 1849: a line laid beside another's drawing
/// (``RealBranchLine/overseasLanes``, ``RealBranchLine/overseasCorridors``).
struct RealLineLane: Hashable, Sendable {
    /// The line whose drawing it keeps to one side of.
    let beside: String
    /// How far off that drawing it keeps at least, in metres: positive on
    /// its right going up the line, negative on its left.
    let offset: Double
    /// How far the line's way may turn off the other's and still be moved
    /// into the lane: the least cosine of the angle between the two. 0.8
    /// (37°) unless the lane says another: 0.5 (60°) beside the Kansai
    /// Airport Line, 0.92 (23°) beside the Hanwa Line.
    var turnCosine = RealLineLane.usualTurnCosine
    /// Whether the line is held an island's width off the other at the
    /// stations both call at (LANE-SHARED-ISLAND), not the whole lane's
    /// offset.
    var sharesIslands = false
    /// Decision 2305: the stretch it shares the other's track along.
    var shared: Shared?

    static let usualTurnCosine = 0.8

    /// Decision 2305: two lines on one pair of tracks between two stations
    /// both call at, each with its own platforms at both. At the first the
    /// lane's line stands with a track either side of the other's two
    /// (Rinku Town: Nankai's on the outside, JR's between them), its second
    /// track having crossed under them short of the station; past it the four
    /// come together. At the far end they part the same way, each side's two
    /// abreast, and the second track crosses back over the other's where that
    /// has gone down into its tunnel. Laid so with the other the company's or
    /// not, so the second bought finds the first where the real track is.
    /// In metres, short of the station it is about.
    struct Shared: Hashable, Sendable {
        let from: String
        let to: String
        /// Where short of `from` its second track moves off its first, and
        /// the height it then goes under the other's at, over the map's datum.
        let spreads: Stretch
        let under: Double
        /// How far past the platforms at `from` its tracks have closed onto
        /// the other's drawing.
        let closes: Double
        /// Where short of `to` they part from it, one either side, and where
        /// the second comes back beside the first, over the other's track no
        /// lower than `over`.
        let opens: Stretch
        let returns: Stretch
        let over: Double

        struct Stretch: Hashable, Sendable {
            let begins: Double
            let ends: Double

            init(_ begins: Double, _ ends: Double) {
                self.begins = begins
                self.ends = ends
            }
        }
    }
}

/// Decision 497: what laying out, pricing and building a real line reads
/// of the session (``GameSession/realLineLaying``), as values, so a line's
/// offer can be laid out off the main actor.
struct RealLineLaying: Sendable {
    /// Decision 2466: what the lines are laid on, held once and read in place:
    /// the world and the map's data are kilobytes, and a Debug build keeps a
    /// copy of them in a function's stack frame wherever a value holding them
    /// is handed on.
    final class Given: Sendable {
        let world: GameWorld
        let railways: RealRailways?
        /// ``GameSession/realRailwayTraces``.
        let traces: RealRailwayTraces?
        let population: PopulationGrid?
        let places: PlaceGrid?
        let water: WaterGrid?
        let coverage: CoverageGrid?
        let heights: HeightGrid?

        init(world: GameWorld, railways: RealRailways?, traces: RealRailwayTraces?, population: PopulationGrid?, places: PlaceGrid?, water: WaterGrid?,
             coverage: CoverageGrid?, heights: HeightGrid?) {
            self.world = world
            self.railways = railways
            self.traces = traces
            self.population = population
            self.places = places
            self.water = water
            self.coverage = coverage
            self.heights = heights
        }
    }

    let given: Given
    let language: DisplayLanguage
    var world: GameWorld { given.world }
    var railways: RealRailways? { given.railways }
    var traces: RealRailwayTraces? { given.traces }
    var population: PopulationGrid? { given.population }
    var places: PlaceGrid? { given.places }
    var water: WaterGrid? { given.water }
    var coverage: CoverageGrid? { given.coverage }
    var heights: HeightGrid? { given.heights }
    /// Decision 2466: what a line's laying asks the world for most, answered
    /// without a copy of the world where it is asked.
    var realCarLengths: Bool { given.world.realCarLengths }
    var blockSections: Bool { given.world.blockSections }
    var worldStations: [Station] { given.world.stations }
    var worldFrame: RealWorldFrame? { RealWorldFrame(world: given.world) }
    func isInBounds(_ point: PlanPoint) -> Bool { given.world.bounds.contains(point) }
    /// Whether the line `id` is the company's.
    func isOwned(_ id: String) -> Bool { given.world.acquisition(of: id) != nil }
    /// What `line` left when it was removed.
    func leftBefore(by line: RealBranchLine) -> (own: [TrackEdgeID], shared: [TrackEdgeID], hung: [TrackEdgeID])? { RealLineClearing.left(in: given.world, for: line) }
    /// Decision 649: stops each offer once the land check (the tiles under
    /// the line touch the company's) has passed, with no problem and no
    /// purchase, for the list of lines for sale to grey out those whose
    /// land does not.
    var landCheckOnly = false
    /// LANE-SHARED-ISLAND: whether a line in a lane is held an island's
    /// width off the other at the stations both call at
    /// (``inLane(_:of:runs:frame:railways:traces:)``).
    var laneIslands = true
    /// STATION-ALIGN-APPLY (decision 1022): whether each station's
    /// platforms are laid along the real ones where OpenStreetMap has
    /// them (``RealRailways/platformEnds``), not round the station's
    /// point; a line refused so is laid round the points as before.
    var alignsPlatforms = true
    /// Decision 1722 (GRADED-VERTICAL-CLEARANCE-PRESENTATION): the
    /// systems whose lines keep two tunnels' clearance (GameCore's 6 m,
    /// decision 1709) from a tunnel they cross or stand over in a tunnel,
    /// not the whole clearance (8 m): where the purchase holds a line
    /// clear of the company's track
    /// (``crossingLevels(of:along:rise:ground:)``) and where the storeys
    /// of a station stand (``VerticalInterchangeRule/tunnelClearance``).
    /// ``gradedClearanceSystems`` in the game; a line refused so is laid
    /// with the whole clearance, as before the decision
    /// (``gradesClearance``).
    var gradedSystems = RealLineLaying.gradedClearanceSystems
    var gradesClearance = true

    /// Whether `line` is laid by decision 1722's graded clearance.
    func grades(_ line: RealBranchLine) -> Bool {
        gradesClearance && gradedSystems.contains(line.system)
    }

    /// Decision 1722: the systems of ``gradedSystems`` in the game: those
    /// of the Tokyo map's lines (decision 1477: the Tokyo Metro, the Toei
    /// subway and the railways that run through them, none on sale yet),
    /// whose tunnels lie over each other as no map's before it. The
    /// lines of the maps open before the decision keep the whole
    /// clearance everywhere, so each is laid to the unit as it was: their
    /// timetables' checkups and the 3D placement audit's baselines were
    /// measured on that track.
    static let gradedClearanceSystems: Set<String> = ["jreast", "keikyu", "keisei", "metro", "mm", "toei", "tokyu"]
    /// SHARED-CORRIDOR-AEL-WIRING (decision 1281): whether a line that
    /// runs on another line's track between stations is laid onto that
    /// track where that line is the company's
    /// (``corridorPlan(for:runs:path:spans:busy:second:ramp:railways:frame:traces:)``);
    /// a line refused so is laid on a way of its own as before. Off but
    /// where the session has it on (``GameSession/sharesCorridors``).
    var sharesCorridors = false
    /// Decision 2305: laid onto the track the two lines share or refused:
    /// no way of its own beside it instead. On while the line's own track
    /// of before still stands there, which is taken up first.
    var onlyOnSharedTrack = false
    /// Decision 1694: whether a depot with a site on its real tracks
    /// (``RealLineDepotSite/onRealTracks``) is laid there. Off but where
    /// the session has it on (``GameSession/depotsOnRealTracks``).
    var depotsOnRealTracks = false
    /// Decision 2354: how the game lays a line it sells, a session's
    /// (``GameSession/sharesCorridors``, ``GameSession/depotsOnRealTracks``)
    /// and the high-speed demo's (``HighSpeedDemo``) alike.
    static let gameSharesCorridors = true, gameDepotsOnRealTracks = false
    /// Decision 2354: whether the line bought pays no monthly fee
    /// (``RealBranchLine/monthlyFee(of:)``): the high-speed demo's.
    var waivesMonthlyFee = false
    /// Decision 1754: whether the depots of ``RealLineDepotSite/bought(with:onRealTracks:)``
    /// are laid; off, the line's own yards (``RealLineDepotSite/sites(of:onRealTracks:)``)
    /// in their place, where a purchase with them was refused.
    var laysRealDepots = true
    /// Decision 1850: whether those depots' second real leads are laid; off
    /// where a purchase with them was refused.
    var laysSecondLeads = true
    /// Decision 2549: whether a line's fast trains get the tracks of their
    /// own it is declared with (``QuadTrackSpec/declared(of:)``); off where a
    /// purchase with them was refused, which is then laid without them and
    /// without their runs.
    var laysExpressPairs = true
    /// Decision 1835: the terminals whose throats are laid as listed
    /// (``RealLineTerminalThroat``); every other end is laid as before.
    var terminalThroats = RealLineTerminalThroat.declared
    /// Decision 1835: the profiles its lines are laid by
    /// (``RealLineTrackProfile/declared``).
    var trackProfiles = RealLineTrackProfile.declared
    /// Decision 1849: the lanes its lines are laid in, by line
    /// (``RealBranchLine/lanes(of:)``).
    var lanes = RealBranchLine.declaredLanes
    /// Decision 1849: the levels its stations' storeys are worked out from
    /// (``RealTrackLevel/declared``).
    var trackLevels = RealTrackLevel.declared
    /// Decision 1919: what laying this offer out has worked out already,
    /// shared by every way it is tried on this world (a copy of this value
    /// shares it, ``on(_:)`` starts afresh).
    let work = RealLineLayingWork()

    init(
        world: GameWorld, railways: RealRailways?, traces: RealRailwayTraces?, language: DisplayLanguage, population: PopulationGrid?, places: PlaceGrid?,
        water: WaterGrid?, coverage: CoverageGrid?, heights: HeightGrid?
    ) {
        given = Given(world: world, railways: railways, traces: traces, population: population, places: places, water: water, coverage: coverage, heights: heights)
        self.language = language
    }

    static func realPoint(of name: String, system: String, railways: RealRailways, frame: RealWorldFrame) -> WorldVector? {
        railways.stations.first { $0.id == "\(system)|\(name)" }.map {
            WorldVector(frame.worldPosition(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude))
        }
    }

    private func realPoint(of name: String, system: String, railways: RealRailways, frame: RealWorldFrame) -> WorldVector? {
        Self.realPoint(of: name, system: system, railways: railways, frame: frame)
    }

    /// ``GameSession/newStationDemand(at:)``.
    private func newStationDemand(at point: PlanPoint) -> StationDemand {
        GameSession.newStationDemand(at: point, in: world, population: population, places: places)
    }
}

/// Decision 2466: how one way of laying a line out came out, held by
/// reference: a Debug build keeps a copy of every answer a function is handed
/// in its stack frame, and an offer with its purchase is a kilobyte.
final class RealLineTried: Sendable {
    let offer: RealLineOffer
    /// Whether the line was refused where it met another track, so that it is
    /// worth trying another way.
    let crossesTrack: Bool
    /// The line as laid where GameCore refused it.
    let laid: RealLineAcquisition?

    init(_ offer: RealLineOffer, crossesTrack: Bool = false, laid: RealLineAcquisition? = nil) {
        self.offer = offer
        self.crossesTrack = crossesTrack
        self.laid = laid
    }

    convenience init(_ tried: (offer: RealLineOffer, crossesTrack: Bool, laid: RealLineAcquisition?)) {
        self.init(tried.offer, crossesTrack: tried.crossesTrack, laid: tried.laid)
    }

    var isLaid: Bool { offer.acquisition != nil }
    var isRefused: Bool { offer.problem != nil }
    /// Whether some of its track is another line's.
    var sharesTrack: Bool { offer.acquisition?.pieces.contains { $0.gaps != nil } == true }
}

extension RealLineLaying {
    // MARK: - The offer

    /// Lays `line` out on a copy of the world and prices it (decision 315):
    /// the purchase, or why it cannot be made here (track in the way, land
    /// not bought, a grade too steep). Want of cash is not a problem here:
    /// the card weighs the price against the balance.
    ///
    /// Decision 462: a station on its line's real viaduct stands up on it
    /// (``RealLineAcquisition/isRaised(at:before:after:carried:)``). Where
    /// the track still meets another's at one level, the line is laid once
    /// more with the stations it shares with the company's raised too: a
    /// line bought before decision 462 lies on the ground at Zhuzhong
    /// whichever it was.
    func offer(for line: RealBranchLine) -> RealLineOffer {
        // Decision 2305: a line laid beside the track it shares would clear
        // what it left on that track before, and leave it standing.
        var first = self
        if Self.corridorSpecs(of: line.id).contains(where: \.joinsByTurnouts), !landCheckOnly, leftBefore(by: line) != nil {
            first.onlyOnSharedTrack = true
        }
        let laid = first.laidOfferOnceClear(for: line)
        if landCheckOnly { return laid.offer }
        // Decision 528: refused where the same line, bought and removed
        // before, left its track, laid again on the world without that
        // track, which is taken up first. A first purchase, or one nothing
        // is in the way of, takes nothing up.
        guard !laid.isLaid, let left = leftBefore(by: line),
              var clearing = RealLineClearing.clearing(
                  in: world, taking: left.own + left.hung + left.shared, shared: !left.shared.isEmpty || !left.hung.isEmpty
              )
        else { return laid.offer }
        func refusal(_ error: GameError) -> RealLineOffer {
            RealLineOffer(line: line, acquisition: nil, price: nil, problem: language.text(
                "The track the line left cannot be taken up: ", "這條線之前留下的軌道拆不掉："
            ) + error.playerMessage(in: language))
        }
        func laying(taking clearing: RealLineClearing) -> (tried: RealLineTried, cleared: RealLineGround?) {
            var cleared = world.pricingCopy()
            do throws(GameError) {
                try clearing.apply(to: &cleared)
            } catch {
                return (RealLineTried(refusal(error)), nil)
            }
            var laying = RealLineLaying(
                world: cleared, railways: railways, traces: traces, language: language, population: population, places: places, water: water,
                coverage: coverage, heights: heights
            )
            laying.sharesCorridors = sharesCorridors
            laying.depotsOnRealTracks = depotsOnRealTracks
            laying.gradedSystems = gradedSystems
            laying.gradesClearance = gradesClearance
            laying.terminalThroats = terminalThroats
            laying.trackProfiles = trackProfiles
            laying.lanes = lanes
            laying.trackLevels = trackLevels
            laying.waivesMonthlyFee = waivesMonthlyFee
            let again = laying.laidOfferOnceClear(for: line)
            // LIUJIA-REBUY (decision 528, later): still refused, the line
            // is laid where it stood, on its real way, no station moved
            // beside the company's track (SHARED-STATION-LEVEL): not
            // beside track that was itself laid beside this line (the
            // Neiwan Line's at Zhuzhong, bought with the Liujia Line and
            // after it: beside that, 60 m from where the Neiwan Line lies
            // bought alone, the Liujia Line's hooked way crossed itself
            // at every height). Only then: a line laid beside another's
            // (the Neiwan Line) would be laid under it on its real way.
            if !again.isLaid {
                let stood = laying.laidOfferOnceClear(for: line, whereItStood: true)
                if stood.isLaid { return (stood, RealLineGround(cleared)) }
            }
            return (again, RealLineGround(cleared))
        }
        let again = laying(taking: clearing)
        guard var acquisition = again.tried.offer.acquisition, let cleared = again.cleared else { return again.tried.offer }
        @inline(never) func takeUpOnlyWhatIsInTheWay() {
            // #1636 second review, P2: the track the line sharing its first
            // stations left is taken up only where the line laid without it
            // comes onto it (or close beside it); the rest (the Green
            // Mountain Line's way to Kanding, for the Blue Coast Line) stays.
            // A piece missed, the purchase built on the world without the
            // rest names it, and it is taken up too.
            if !left.shared.isEmpty {
                var built = cleared.world
                let before = Set(built.network.edges.map(\.id))
                var taking: [TrackEdgeID] = []
                if (try? build(acquisition, in: &built, recording: false)) != nil {
                    taking = RealLineClearing.overlapping(left.shared, in: world, laid: built, besides: before)
                } else {
                    taking = left.shared
                }
                // The least that lets the purchase be built; the whole of it
                // where something else refuses the purchase.
                var narrowed = clearing
                narrowing: for _ in 0...left.shared.count {
                    let tried = RealLineClearing.clearing(in: world, taking: left.own + left.hung + taking, shared: !taking.isEmpty || !left.hung.isEmpty)
                    var probe = world.pricingCopy()
                    do throws(GameError) {
                        try tried?.apply(to: &probe)
                        _ = try build(acquisition, in: &probe, recording: false)
                        if let tried { narrowed = tried }
                        break narrowing
                    } catch {
                        let blocking: TrackEdgeID? = switch error {
                        case .trackConflict(let edge), .trackTooClose(let edge): edge
                        default: nil
                        }
                        guard let blocking, left.shared.contains(blocking), !taking.contains(blocking) else { break narrowing }
                        taking.append(blocking)
                    }
                }
                // Laid again on the world keeping the rest; refused there
                // after all, the whole is taken up as before.
                if narrowed != clearing, let narrowedAcquisition = laying(taking: narrowed).tried.offer.acquisition {
                    acquisition = narrowedAcquisition
                    clearing = narrowed
                }
            }
        }
        takeUpOnlyWhatIsInTheWay()
        @inline(never) func priced() -> RealLineOffer {
            let bought = acquisition.clearing(clearing)
            var probe = world.pricingCopy()
            do throws(GameError) {
                let price = try build(bought, in: &probe)
                return RealLineOffer(line: line, acquisition: bought, price: price, problem: nil)
            } catch {
                return refusal(error)
            }
        }
        return priced()
    }

    /// Decision 2305: `line` as ``laidOffer(for:whereItStood:)`` lays it, but
    /// for one that shares another company's track over turnouts
    /// (``SharedCorridorSpec/joinsByTurnouts``) while a train runs over where
    /// they would go: refused until it has passed, as a loop built in its way
    /// is, rather than laid for good on a second viaduct over the sea. Laid
    /// off that track only where it could not be on it without the trains
    /// either.
    private func laidOfferOnceClear(for line: RealBranchLine, whereItStood: Bool = false) -> RealLineTried {
        guard sharesCorridors, !onlyOnSharedTrack, !landCheckOnly, let spec = Self.corridorSpecs(of: line.id).first(where: \.joinsByTurnouts),
              isOwned(spec.host) else { return laidOffer(for: line, whereItStood: whereItStood) }
        @inline(never) func sharing(in ground: RealLineGround?) -> RealLineTried {
            var sharing = ground.map { on($0.world) } ?? on(world)
            sharing.onlyOnSharedTrack = true
            return sharing.laidOffer(for: line, whereItStood: whereItStood)
        }
        func isShared(_ laid: RealLineTried) -> Bool {
            laid.sharesTrack
        }
        let laid = sharing(in: nil)
        if isShared(laid) { return laid }
        /// The world without the trains on its track, and the first of them.
        @inline(never) func clearOfTrains() -> (ground: RealLineGround, held: TrainID?) {
            var clear = world.pricingCopy()
            let placed = world.trains.filter { $0.position != nil }
            let assigned = Set(clear.lines.flatMap(\.assignedTrains))
            try? clear.unassignTrains(placed.compactMap { assigned.contains($0.id) ? $0.id : nil })
            var held: TrainID?
            for train in placed {
                if clear.train(id: train.id)?.execution != nil { try? clear.stopTrainService(train.id) }
                if (try? clear.unplaceTrain(train.id)) != nil, held == nil { held = train.id }
            }
            return (RealLineGround(clear), held)
        }
        let clear = clearOfTrains()
        if let held = clear.held, isShared(sharing(in: clear.ground)) {
            return RealLineTried(RealLineOffer(line: line, acquisition: nil, price: nil, problem: GameError.trackReserved(held).playerMessage(in: language)))
        }
        return !laid.isLaid ? laidOffer(for: line, whereItStood: whereItStood) : laid
    }

    /// ``offer(for:)`` without taking up what the line left before, and
    /// the line as laid where GameCore refused it.
    /// With `whereItStood`, on its real way, no station moved beside the
    /// company's track (decision 528, later).
    private func laidOffer(for line: RealBranchLine, whereItStood: Bool = false) -> RealLineTried {
        let laid = laidOfferWithItsDepots(for: line, whereItStood: whereItStood)
        // Decision 2549: a line whose fast trains' own tracks do not fit here
        // (another line laid close beside it before) is laid on two, its
        // stopping trains only, as it was before the decision.
        guard !laid.isLaid, laysExpressPairs, !landCheckOnly, QuadTrackSpec.declared(of: line.id)?.laysExpressPair(stops: line.stops) == true else { return laid }
        var plain = self
        plain.laysExpressPairs = false
        let again = plain.laidOfferWithItsDepots(for: line, whereItStood: whereItStood)
        return !again.isLaid ? laid : again
    }

    private func laidOfferWithItsDepots(for line: RealBranchLine, whereItStood: Bool) -> RealLineTried {
        let laid = laidOfferGrading(for: line, whereItStood: whereItStood)
        // Decision 1754: refused with a depot on its real tracks
        // (``RealLineDepotSite/boughtOnRealTracks``), laid with the line's
        // own yards, as before that depot moved: a world whose ground was
        // not read (the line's viaduct end stands higher over the yard
        // than its lead can come down), or whose trains are longer than
        // their real cars (the real sidings hold fewer), takes the line as
        // it did. The real depots take no line off sale.
        let traces = RealLineDepotSite.bought(with: line.runsID, onRealTracks: depotsOnRealTracks, blockSections: blockSections).compactMap(\.traced)
        guard !laid.isLaid, laysRealDepots, !landCheckOnly, !traces.isEmpty else { return laid }
        // Decision 1850: first with each depot's first real lead only.
        if traces.contains(where: { $0.secondLead != nil }) {
            var once = self
            once.laysSecondLeads = false
            let again = once.laidOfferGrading(for: line, whereItStood: whereItStood)
            if again.isLaid { return again }
        }
        var plain = self
        plain.laysRealDepots = false
        let again = plain.laidOfferGrading(for: line, whereItStood: whereItStood)
        return !again.isLaid ? laid : again
    }

    private func laidOfferGrading(for line: RealBranchLine, whereItStood: Bool) -> RealLineTried {
        let laid = laidOfferSharingCorridors(for: line, whereItStood: whereItStood)
        // Decision 1722: refused with its tunnels held two tunnels'
        // clearance from the tunnels they cross, laid with the whole
        // clearance everywhere, as before the decision: the graded rule
        // takes no line off sale.
        guard !laid.isLaid, grades(line), !landCheckOnly else { return laid }
        var plain = self
        plain.gradesClearance = false
        let again = plain.laidOfferSharingCorridors(for: line, whereItStood: whereItStood)
        return !again.isLaid ? laid : again
    }

    private func laidOfferSharingCorridors(for line: RealBranchLine, whereItStood: Bool) -> RealLineTried {
        let laid = laidOfferOnItsWay(for: line, whereItStood: whereItStood)
        // SHARED-CORRIDOR-AEL-WIRING (decision 1281): refused onto the
        // track of the line it runs on (that line's track taken where a
        // junction would cut it, a train of its on the way), laid on a
        // way of its own as before.
        guard !laid.isLaid, sharesCorridors, !onlyOnSharedTrack, !landCheckOnly,
              SharedCorridorSpec.declared(of: line.id).contains(where: { isOwned($0.host) }) else { return laid }
        var plain = self
        plain.sharesCorridors = false
        let again = plain.laidOfferOnItsWay(for: line, whereItStood: whereItStood)
        // Decision 2305: the other line's track stands on this one's real way
        // where it was bought first: then beside it.
        if !again.isLaid, let beside = Self.corridorSpecs(of: line.id).compactMap(\.besideHost).first, lanes[line.id] == nil {
            plain.lanes[line.id] = [beside]
            let moved = plain.laidOfferOnItsWay(for: line, whereItStood: whereItStood)
            if moved.isLaid { return moved }
        }
        return !again.isLaid ? laid : again
    }

    private func laidOfferOnItsWay(for line: RealBranchLine, whereItStood: Bool) -> RealLineTried {
        let laid = laidOfferAligned(for: line, whereItStood: whereItStood)
        // STATION-ALIGN-APPLY (decision 1022): refused with its platforms
        // along the real ones (a station moved onto a curve or a slope its
        // loops do not fit), laid round the stations' points as before.
        // Not where the same line, bought and removed, left its track:
        // that is taken up first (decision 528, ``offer(for:)``), and laid
        // round the points the line would miss it and stand beside it.
        guard !laid.isLaid, alignsPlatforms, railways?.platformEnds != nil, !landCheckOnly,
              leftBefore(by: line) == nil
        else { return laid }
        var plain = self
        plain.alignsPlatforms = false
        let again = plain.laidOfferAligned(for: line, whereItStood: whereItStood)
        return !again.isLaid ? laid : again
    }

    private func laidOfferAligned(for line: RealBranchLine, whereItStood: Bool) -> RealLineTried {
        let laid = laidOfferInLanes(for: line, whereItStood: whereItStood)
        // LANE-SHARED-ISLAND: refused so (a game that bought the Airport
        // Express before its lane moved, on the Disneyland side), laid in
        // its lane as before. Decision 1919: only a line one of whose lanes
        // shares an island (``RealLineLane/sharesIslands``), as any other
        // is laid the same without them (Haruka's 16 tries of 39).
        // Decision 2305: nor where it was tried on the other's track: first
        // beside it at the shared islands (``laidOfferSharingCorridors``).
        guard !laid.isLaid, laneIslands, lanes[line.id]?.contains(where: \.sharesIslands) == true, !onlyOnSharedTrack, !landCheckOnly,
              !(laysSharedTrack(of: line) && Self.corridorSpecs(of: line.id).contains { isOwned($0.host) })
        else { return laid }
        var plain = self
        plain.laneIslands = false
        let again = plain.laidOfferInLanes(for: line, whereItStood: whereItStood)
        return !again.isLaid ? laid : again
    }

    private func laidOfferInLanes(for line: RealBranchLine, whereItStood: Bool) -> RealLineTried {
        func offer(depot: Bool) -> RealLineTried {
            // SHALUN-ONE-ISLAND: a line that runs on over the track of the
            // line it shares its first stations with is laid from where it
            // leaves it, if it can be; as before (from where they part, its
            // own end beside the other's) where it cannot.
            if line.leavesAt != nil {
                let joined = self.tried(line, raising: .viaducts, depot: depot, whereItStood: whereItStood, joining: true)
                // SANYO-HAKATA-SHARED (decision 1032): the Sanyo
                // Shinkansen laid beside the Kyushu Shinkansen's Hakata, as
                // decision 1029 laid it, where that was bought before its
                // platforms there held sixteen cars.
                if !joined.isRefused { return joined }
                // Decision 1301: a joining line that crosses another company's
                // track further along its route (e.g. Tokaido Shinkansen over
                // Hankyu Kyoto Main Line) retries with `clearingTrack: true`
                // while staying joined at its double-throat end.
                if joined.crossesTrack {
                    for raising in [StationRaising.viaducts, .viaductsAndShared] {
                        let clear = self.tried(line, raising: raising, depot: depot, clearingTrack: true, whereItStood: whereItStood, joining: true)
                        if !clear.isRefused { return clear }
                    }
                }
            }
            let laid = self.tried(line, raising: .viaducts, depot: depot, whereItStood: whereItStood)
            guard laid.crossesTrack else { return laid }
            if whereItStood {
                for (raising, clear) in [(StationRaising.viaductsAndShared, false), (.viaducts, true), (.viaductsAndShared, true)] {
                    let other = self.tried(line, raising: raising, depot: depot, clearingTrack: clear, whereItStood: true)
                    if !other.isRefused { return other }
                }
                return laid
            }
            // SHARED-STATION-THROUGH: before standing the shared stations
            // up, the line laid beside the company's track at a station it
            // shares between its ends too (Fukuoka's Kuko Line, bought last,
            // along the Hakozaki Line's track at Nakasu-Kawabata), at the
            // height of the platforms there.
            let through = self.tried(line, raising: .viaducts, depot: depot, besideThrough: true)
            if !through.isRefused { return through }
            let raised = self.tried(line, raising: .viaductsAndShared, depot: depot)
            if !raised.isRefused { return raised }
            // Decision 552 (continued): still meeting another track at one
            // level, the line is laid once more held clear over (or under)
            // each track it crosses. Only where both refused, so a line
            // nothing is in the way of is laid as before.
            for raising in [StationRaising.viaducts, .viaductsAndShared] {
                let clear = self.tried(line, raising: raising, depot: depot, clearingTrack: true)
                if !clear.isRefused { return clear }
            }
            return laid
        }
        // Decision 479: without its depot where that cannot be laid; not
        // a line whose end has no room for its trains without it
        // (decision 489), nor one whose ends were counted with its depot
        // beside the line (decision 1449, ``RealLineDepotSite/endsCountedWithIt``).
        let laid = offer(depot: true)
        guard !laid.isLaid, Self.boughtWithoutItsDepot(line.runsID) else { return laid }
        let without = offer(depot: false)
        return !without.isLaid ? laid : without
    }

    /// Decision 479: whether the line whose runs are `runsID`
    /// (``RealBranchLine/runsID``), where its depot cannot be laid, is
    /// offered without it: a line with depots, each beside the line
    /// (decision 489: not one past an end, whose end has no room for its
    /// trains without it), none of them one its ends were counted with
    /// (decision 1449).
    static func boughtWithoutItsDepot(_ runsID: String) -> Bool {
        let sites = RealLineDepotSite.sites(of: runsID)
        return !sites.isEmpty && sites.allSatisfy { $0.beyond == nil && !$0.endsCountedWithIt }
    }

    /// Decision 753: how near the drawing of the line it keeps beside
    /// (``RealBranchLine/overseasLanes``) a line's way is moved to its
    /// side; from there to twice as far, less and less.
    static let laneReach = 40 * RealLineAcquisition.metre

    /// The way of the line `id` as its purchase follows the real line,
    /// from its first stop to its last, run on straight past each, or
    /// `nil`.
    private func drawnWay(of id: String, frame: RealWorldFrame, railways: RealRailways, traces: RealRailwayTraces) -> WorldPath? {
        drawnWayAndStops(of: id, frame: frame, railways: railways, traces: traces)?.way
    }

    /// ``drawnWay(of:frame:railways:traces:)``, with the line's runs and
    /// where each of its stops stands, in the runs' order.
    func drawnWayAndStops(of id: String, frame: RealWorldFrame, railways: RealRailways, traces: RealRailwayTraces) -> RealLineLayingWork.DrawnWay? {
        work.drawnWay(of: id) { drawWayAndStops(of: id, frame: frame, railways: railways, traces: traces) }
    }

    private func drawWayAndStops(
        of id: String, frame: RealWorldFrame, railways: RealRailways, traces: RealRailwayTraces
    ) -> RealLineLayingWork.DrawnWay? {
        guard let rail = RealBranchLine.overseasLines.first(where: { "\($0.system):\($0.network)" == id }),
              let runs = RealBranchLine.metroRuns(of: id, after: nil, in: railways) else { return nil }
        let ownStops = railways.stops["\(rail.system)|\(rail.network)"] ?? []
        let points = runs.stops.compactMap { name in
            ownStops.first { $0.chinese == name }.map { WorldVector(frame.worldPosition(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)) }
                ?? realPoint(of: name, system: rail.system, railways: railways, frame: frame)
        }
        let traced: WorldPath
        if runs.ring, let ringLine = railways.lines.first(where: { $0.lineKey == "\(rail.system)|\(rail.network)" }) {
            let loopPoints = ringLine.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
            guard loopPoints.count > 2 else { return nil }
            traced = WorldPath(loopPoints).smoothed()
        } else {
            let reach = RealLineAcquisition.stationReach
            guard points.count == runs.stops.count, let firstPoint = points.first, let lastPoint = points.last,
                  let first = traces.snap(firstPoint, within: reach, system: rail.system),
                  let last = traces.snap(lastPoint, within: reach, group: traces.groups[first.place.line]),
                  let way = traces.path(from: first.place, to: last.place) else { return nil }
            traced = WorldPath(way).smoothed()
        }
        guard traced.length > 2 * RealLineAcquisition.runOn else { return nil }
        if runs.ring { return (traced, runs, points, rail.system) }
        let start = traced.point(at: 0), end = traced.point(at: traced.length)
        let drawn = WorldPath(
            [start + traced.tangent(at: 0).reversed * RealLineAcquisition.runOn] + traced.points
                + [end + traced.tangent(at: traced.length) * RealLineAcquisition.runOn]
        )
        return (drawn, runs, points, rail.system)
    }

    /// Decision 2305: whether `line`'s lane lies on the other's drawing along
    /// the stretch the two share (``RealLineLane/shared``): where the game
    /// lays lines onto each other's track, by the rules it plays.
    func laysSharedTrack(of line: RealBranchLine) -> Bool {
        sharesCorridors && laneIslands && lanes[line.id]?.contains { $0.shared != nil } == true
            && (blockSections || Self.corridorSpecs(of: line.id).contains(where: \.sharesUnderSimpleRules))
    }

    /// Decision 2386: line `id`'s lanes (``lanes``) with those it is laid in
    /// beside a line it runs on the track of
    /// (``SharedCorridorSpec/approach``; where it is not laid on it,
    /// ``SharedCorridorSpec/besideHost``), each before the lane beside the
    /// next line it runs on.
    func lanesBesideHosts(of id: String) -> [RealLineLane] {
        var own = lanes[id] ?? []
        let specs = SharedCorridorSpec.declared(of: id)
        for (index, spec) in specs.enumerated() {
            let isOn = sharesCorridors && Self.corridorSpecs(of: id).contains(spec) && isOwned(spec.host) && Self.standsAside(on: spec.host, in: given.world)
            guard let approach = isOn ? spec.approach : spec.besideHost, spec.approach != nil, !own.contains(where: { $0.beside == approach.beside }) else { continue }
            let later = Set(specs[(index + 1)...].map(\.host))
            own.insert(approach, at: own.firstIndex { later.contains($0.beside) } ?? own.count)
        }
        return own
    }

    /// Decision 753: `laid`, the way of `line`, kept to its side of the
    /// drawing of the line it is laid beside (``RealBranchLine/overseasLanes``)
    /// at least the lane's offset off it, where the two lie within
    /// ``laneReach``, and less and less out to twice that; unchanged for
    /// any other line.
    ///
    /// Decision 753 (later, LANE-SHARED-ISLAND): at a station both lines
    /// call at (by its name in both timetables: Tsing Yi, Sunny Bay), the
    /// way is held exactly ``laneIsland(at:of:runs:beside:besideLine:besideRuns:side:)``
    /// off the other's drawing instead, so the two lines' nearest tracks
    /// stand an island's width apart and the 3D map draws one island
    /// between them, as the real cross-platform interchanges are; from
    /// there it moves back out to the lane over ``laneIslandBlend``.
    /// Before, the lane's offset held there too: the Airport Express's
    /// track stood 20 m from the Tung Chung Line's at Tsing Yi, the
    /// Disneyland Resort Line's 35 m at Sunny Bay, two stations side by
    /// side. `points` are the line's stops, `runs` its runs.
    private func inLane(
        _ laid: WorldPath, of line: RealBranchLine, runs: RealLineRuns,
        frame: RealWorldFrame, railways: RealRailways, traces: RealRailwayTraces
    ) -> WorldPath {
        let own = lanesBesideHosts(of: line.id)
        guard !own.isEmpty else { return laid }
        var current = laid
        for lane in own {
            guard let drawn = drawnWayAndStops(of: lane.beside, frame: frame, railways: railways, traces: traces) else { continue }
            let other = drawn.way
            // Decision 1349: Haruka can run beside JR's airport tracks
            // when it cannot merge. Reserve that lane even when Nankai
            // is bought first, keeping its gap beyond Haruka's outer rail.
            let outer = line.id == "nankai:NKA"
                ? lanes["jrwest:HRK"]?.first { $0.beside == lane.beside }?.offset ?? 0 : 0
            let offset = (outer + lane.offset) * RealLineAcquisition.metre
            // The shared stations: where each stands along the other's
            // drawing, and how far off it the way stands there.
            let besideLine = RealBranchLine(
                network: String(lane.beside.split(separator: ":", maxSplits: 1).last ?? ""), english: "", chinese: "",
                stops: drawn.runs.stops, system: drawn.system, tier: line.tier
            )
            let shared = laysSharedTrack(of: line) ? lane.shared : nil
            let islands: [(along: Double, offset: Double)] = !(laneIslands && lane.sharesIslands) ? [] : runs.stops.indices.compactMap { index in
                let name = runs.stops[index]
                guard let at = drawn.runs.stops.firstIndex(of: name) else { return nil }
                // Decision 2305: its first track alone on this side of the
                // other's there, the second beyond them.
                if name == shared?.from {
                    return (other.nearest(drawn.points[at]).along, (offset > 0 ? 1 : -1) * RealLineAcquisition.islandSpacing)
                }
                let held = Self.laneIsland(
                    at: index, of: line, runs: runs, beside: at, besideLine: besideLine, besideRuns: drawn.runs, side: offset > 0 ? 1 : -1
                )
                guard abs(held) < abs(offset) else { return nil }
                return (other.nearest(drawn.points[at]).along, held)
            }
            let ends = shared.flatMap { shared -> ClosedRange<Double>? in
                guard let from = drawn.runs.stops.firstIndex(of: shared.from), let to = drawn.runs.stops.firstIndex(of: shared.to) else { return nil }
                let low = other.nearest(drawn.points[from]).along, high = other.nearest(drawn.points[to]).along
                return low < high ? low...high : nil
            }
            current = work.keptInLane(
                current, beside: other, lane: lane, offset: offset, islands: islands,
                platform: Double(line.platformLength(real: realCarLengths)) / 2 + RealLineAcquisition.runOn, shared: ends
            )
        }
        return current
    }

    /// Decision 1849: `way` moved into `lane`, `offset` (world units) off
    /// `other`, the drawing it is laid beside: one lane of
    /// ``inLane(_:of:runs:frame:railways:traces:)``. Where the two turn off
    /// each other more than the lane allows (``RealLineLane/turnCosine``)
    /// it stays. `islands` are the shared stations, how far along `other`
    /// each is and how far off it the way is held there, over `platform`
    /// either way. `shared` is where along `other` the stations of the
    /// lane's shared stretch are (decision 2305), `nil` where it is laid in
    /// the lane all its way.
    static func keptInLane(
        _ way: WorldPath, beside other: WorldPath, lane: RealLineLane, offset: Double,
        islands: [(along: Double, offset: Double)], platform: Double, shared: ClosedRange<Double>? = nil
    ) -> WorldPath {
        let reach = laneReach, blend = laneIslandBlend
        let otherNear = WorldPath.Near(other, reach: 2 * reach)
        let spacing = 5 * RealLineAcquisition.metre, count = max(2, Int((way.length / spacing).rounded()))
        let moved = (0...count).map { step -> WorldVector in
            let along = way.length * Double(step) / Double(count)
            let point = way.point(at: along)
            guard let near = otherNear.nearest(point), near.away < 2 * reach else { return point }
            let tangent = way.tangent(at: along)
            let otherTangent = other.tangent(at: near.along)
            guard abs(tangent.dot(otherTangent)) > lane.turnCosine else { return point }
            let on = other.point(at: near.along), normal = otherTangent.normal
            let side = (point - on).dot(normal)
            // Decision 2305: along the stretch the two share, where the lane
            // says whichever side the way lies; short of its first station no
            // nearer than the island, on the way's own drawing.
            if let shared, let stretch = lane.shared, let island = islands.first(where: { abs($0.along - shared.lowerBound) < 1 }),
               let end = islands.first(where: { abs($0.along - shared.upperBound) < 1 }) {
                // From 0 to 1 between two places along, evenly at both ends.
                func eased(_ place: Double, from low: Double, to high: Double) -> Double {
                    let t = min(max((place - low) / (high - low), 0), 1)
                    return t * t * (3 - 2 * t)
                }
                func passed(_ part: RealLineLane.Shared.Stretch) -> Double {
                    let metre = RealLineAcquisition.metre
                    return eased(near.along, from: shared.upperBound - part.begins * metre, to: shared.upperBound - part.ends * metre)
                }
                let closes = shared.lowerBound + platform
                let held = island.offset * (1 - eased(near.along, from: closes, to: closes + stretch.closes * RealLineAcquisition.metre) + passed(stretch.opens))
                    + (end.offset - island.offset) * passed(stretch.returns)
                let isShort = near.along < shared.lowerBound - platform
                let off = isShort ? (offset > 0 ? max(0, held - side) : min(0, held - side)) : held - side
                return point + normal * (off * (1 - eased(near.away, from: reach, to: 2 * reach)))
            }
            var lanePoint = point
            let northOfA = lane.beside == "jrwest:A" && offset < 0
                && (near.along < 5_200 * RealLineAcquisition.metre || near.along > 30_210 * RealLineAcquisition.metre)
            let target = northOfA ? -offset : offset
            let short = target > 0 ? max(0, target - side) : min(0, target - side)
            if short != 0 {
                let t = min(max((near.away - reach) / reach, 0), 1), share = 1 - t * t * (3 - 2 * t)
                lanePoint = point + normal * (short * share)
            }
            // The nearest shared station's island, held over its platform
            // and loops, and blended back to the lane beyond.
            guard let island = islands.min(by: { abs($0.along - near.along) < abs($1.along - near.along) }) else { return lanePoint }
            let t = min(max((abs(near.along - island.along) - platform) / blend, 0), 1)
            let u = min(max((near.away - reach) / reach, 0), 1)
            let share = (1 - t * t * (3 - 2 * t)) * (1 - u * u * (3 - 2 * u))
            // Only ever nearer, on the lane's side: where the way already
            // runs nearer than the island (Hong Kong, Kowloon), it stays.
            let laneSide = (lanePoint - on).dot(normal), sign: Double = offset > 0 ? 1 : -1
            guard share > 0, laneSide * sign > abs(island.offset) else { return lanePoint }
            return lanePoint + normal * ((island.offset - laneSide) * share)
        }
        return WorldPath(moved).smoothed()
    }

    /// LANE-SHARED-ISLAND: how far a lane's line moves from the island
    /// held at a shared station back out to its lane.
    static let laneIslandBlend = 200 * RealLineAcquisition.metre

    /// Decision 1415: how far before a station's real first track
    /// (``RealBranchLine/platformTrack(system:network:name:)``) the line
    /// leaves its drawing to come onto it, past the platform's far end
    /// and its margin. Shin-Osaka's Sanyo Shinkansen comes 34 m across in
    /// it, on curves of 1,800 m radius or more.
    static let platformTrackBlend = 700 * RealLineAcquisition.metre

    /// Decision 1415: `drawn`, a line's way, with its end (its start when
    /// `atStart`) moved onto a station's real first track, the straight
    /// from `west` to `east` (``RealBranchLine/platformTrack(system:network:name:)``):
    /// the way ends (starts) at the straight's middle, the station's, and
    /// runs straight along it back over `straight` (the platform's half
    /// and its margin), then on a cubic curve, tangent to the straight and
    /// to the drawing, onto the drawing ``platformTrackBlend`` further on.
    /// The run-on past the end then goes on along the straight.
    static func ontoPlatformTrack(_ drawn: WorldPath, atStart: Bool, from west: WorldVector, to east: WorldVector, straight: Double) -> WorldPath {
        let middle = (west + east) * 0.5
        // Along the way, toward its end.
        let toEnd = atStart ? drawn.tangent(at: 0).reversed : drawn.tangent(at: drawn.length)
        let along = (east - west).unit, way = along.dot(toEnd) >= 0 ? along : along.reversed
        let at = drawn.nearest(middle).along
        let metre = RealLineAcquisition.metre
        func curve(_ a: WorldVector, _ aWay: WorldVector, _ b: WorldVector, _ bWay: WorldVector) -> [WorldVector] {
            let handle = (b - a).length / 3
            let c1 = a + aWay * handle, c2 = b - bWay * handle
            return (1...16).map { step in
                let t = Double(step) / 16, u = 1 - t
                return a * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + b * (t * t * t)
            }
        }
        if atStart {
            let leaves = min(drawn.length, at + straight + platformTrackBlend)
            let out = middle - way * straight
            let kept = zip(drawn.points, drawn.distances).filter { $0.1 > leaves + metre }.map(\.0)
            return WorldPath([middle, out] + curve(out, way.reversed, drawn.point(at: leaves), drawn.tangent(at: leaves)) + kept)
        }
        let leaves = max(0, at - straight - platformTrackBlend)
        let into = middle - way * straight
        let kept = zip(drawn.points, drawn.distances).filter { $0.1 < leaves - metre }.map(\.0)
        return WorldPath(kept + [drawn.point(at: leaves)] + curve(drawn.point(at: leaves), drawn.tangent(at: leaves), into, way) + [middle])
    }

    /// Decision 2386: whether `line` is laid at the station `name` without
    /// the loops its airport line stands on
    /// (``RealBranchLine/roomForAirportLine``): that line, bought before it,
    /// has platforms and a way out of its own there, over which they would lie
    /// (and at Hineno Haruka, with which there the airport line has to stand
    /// apart).
    func hasNoRoomForAirportLine(_ line: RealBranchLine, at name: String) -> Bool {
        guard let room = line.roomForAirportLine, room.station == name else { return false }
        return room.lines.contains { isOwned($0) }
    }

    /// LANE-SHARED-ISLAND: how far off the drawing of the line it is laid
    /// beside (on the lane's `side`, -1 left) a lane's line stands at a
    /// station both call at, its stop `index` and the other's `beside`:
    /// past the other's tracks there on that side, an island's width
    /// (``RealLineAcquisition/islandSpacing``), and its own tracks on the
    /// side toward the other.
    static func laneIsland(
        at index: Int, of line: RealBranchLine, runs: RealLineRuns,
        beside: Int, besideLine: RealBranchLine, besideRuns: RealLineRuns, side: Double
    ) -> Double {
        func extent(_ line: RealBranchLine, _ runs: RealLineRuns, _ index: Int) -> ClosedRange<Double> {
            let name = runs.stops[index], tracks = runs.tracks[name] ?? 1
            let layout = line.stationLayout.ends(of: line)
            // Decision 1849: a loop line's first and last stops are stations
            // between the ends as its others are.
            guard runs.ring || (index > 0 && index < runs.stops.count - 1) else {
                return endStationExtent(of: line, name: name, tracks: tracks, layout: layout)
            }
            // Decision 1363: where the second track runs past the station
            // (on a line of one or two tracks all its way, as before).
            let overtakes = line.hasSecondTrack(at: name) && line.overtakeStations.contains(name) && runs.runs.contains { !$0.passes.isEmpty }
            return throughStationExtent(of: line, name: name, tracks: tracks, overtakes: overtakes, layout: layout)
        }
        let theirs = extent(besideLine, besideRuns, beside), own = extent(line, runs, index)
        let past = side < 0 ? -theirs.lowerBound : theirs.upperBound
        let toward = side < 0 ? own.upperBound : -own.lowerBound
        return side * (past + RealLineAcquisition.islandSpacing + toward)
    }

    /// Which of a line's stations stand raised (decision 462).
    enum StationRaising {
        /// None, as before decision 462 (the layout old saves hold).
        case none
        /// Those on the real line's viaduct.
        case viaducts
        /// Those, and those whose station the company already has.
        case viaductsAndShared
    }

    /// The offer of `line` with its stations raised as `raising` says,
    /// whether GameCore refused it for its track meeting another's at one
    /// level (``GameError/trackConflict(_:)``), and the line as laid where
    /// GameCore refused it (decision 528).
    ///
    /// Decision 552 (continued): with `clearingTrack`, the line's track is
    /// held at least ``TrackStructure/clearance`` and a margin over each
    /// track of the company's it crosses (under it, where the line as
    /// first laid runs lower), as a real line bridges another.
    ///
    /// SHARED-STATION-THROUGH: with `besideThrough`, a station between the
    /// line's ends that the company has already is laid beside its track
    /// as an end is (``sharedEnds(of:points:through:shared:extent:)``);
    /// refused where no such station moves the way, so that only a line
    /// that needs it is laid so.
    ///
    /// Decision 875 (TSING-YI-LEVEL): a station the company has already
    /// stands at the height of its platforms there up on a viaduct too,
    /// as at those on the ground (decision 863): one station, one level.
    /// Where the line cannot be laid so (no grade reaches it, or its
    /// track then meets another's at one level: the Neiwan Line's crosses
    /// the Liujia Line's at Zhuzhong, which only two levels allow), it is
    /// laid as before the decision, each station by its own line's real
    /// structure.
    ///
    /// Decision 528 (later, LIUJIA-REBUY): with `whereItStood`, no station
    /// is moved beside the company's track (SHARED-STATION-LEVEL): the
    /// line lies on its real way, as when nothing stood there.
    func offer(
        for line: RealBranchLine, raising: StationRaising, depot: Bool = true, clearingTrack: Bool = false, besideThrough: Bool = false,
        whereItStood: Bool = false, joining: Bool = false
    ) -> (offer: RealLineOffer, crossesTrack: Bool, laid: RealLineAcquisition?) {
        let tried = tried(
            line, raising: raising, depot: depot, clearingTrack: clearingTrack, besideThrough: besideThrough, whereItStood: whereItStood, joining: joining
        )
        return (tried.offer, tried.crossesTrack, tried.laid)
    }

    private func tried(
        _ line: RealBranchLine, raising: StationRaising, depot: Bool = true, clearingTrack: Bool = false, besideThrough: Bool = false,
        whereItStood: Bool = false, joining: Bool = false
    ) -> RealLineTried {
        func laid(following: Set<Int>?, followed: inout Set<Int>) -> RealLineTried {
            offer(
                for: line, raising: raising, depot: depot, clearingTrack: clearingTrack, besideThrough: besideThrough, whereItStood: whereItStood,
                joining: joining, following: following, followed: &followed
            )
        }
        var followed: Set<Int> = []
        let level = laid(following: nil, followed: &followed)
        guard level.isRefused, !followed.isEmpty else { return level }
        var none: Set<Int> = []
        var best = laid(following: [], followed: &none)
        // DANHAI-OLD-SAVE: where not every such station can be stood at
        // the company's platforms at once, as many as can be: taken one
        // by one from the line's first on, and from its last back, the
        // way that stands more of them (the Green Mountain Line beside
        // the Blue Coast Line bought whole before it, decision 493: its
        // end at Hongshulin is longer than the Blue Coast Line's, and no
        // grade reaches both that line's platforms there and those of
        // the stations after it). Only where the line can be laid at all
        // without the rule, and one station is stood so or not as before.
        guard followed.count > 1, !best.isRefused else { return best }
        // All but the first or the last of them first: an end's level
        // stretch is the line's longest.
        let inOrder = followed.sorted()
        for left in [inOrder[0], inOrder[inOrder.count - 1]] {
            var stood: Set<Int> = []
            let tried = laid(following: followed.subtracting([left]), followed: &stood)
            if !tried.isRefused { return tried }
        }
        var most = 0
        for stops in [inOrder, inOrder.reversed()] {
            var kept: Set<Int> = [], last = best
            for stop in stops {
                var stood: Set<Int> = []
                let tried = laid(following: kept.union([stop]), followed: &stood)
                guard !tried.isRefused else { continue }
                kept.insert(stop)
                last = tried
            }
            if kept.count > most {
                most = kept.count
                best = last
            }
            if kept.count >= followed.count - 1 { break }
        }
        return best
    }

    /// ``offer(for:raising:depot:clearingTrack:besideThrough:)``, with
    /// decision 875's rule or without it; `followed` is set where the rule
    /// moved a station from where its own line's structure stood it.
    /// ZHUZHONG-LEVEL (decision 875, later): where an end station stands
    /// between two drawn lines of one railway (Zhuzhong: the Neiwan Line
    /// and, 13 m beside it, the Liujia Line's own track, which leaves the
    /// Neiwan Line 15 m short of the station), the nearest line is not
    /// always the one the way goes on along: from the Neiwan Line the
    /// Liujia Line's way ran back 15 m, across to its own track and on
    /// again, a hook the smoothing turned into a platform square to both
    /// lines that crossed the Neiwan Line in the station. Each end is
    /// snapped to whichever drawn line about as near (within 30 m more) gives the shortest way
    /// between them, so a way never doubles back at its ends; where only
    /// one line is near, as at most stations, nothing changes.
    static func endsWithoutDoublingBack(
        traces: RealRailwayTraces, from start: WorldVector, to end: WorldVector,
        nearest: (RealRailwayTraces.Snap, RealRailwayTraces.Snap)
    ) -> (RealRailwayTraces.Snap, RealRailwayTraces.Snap) {
        // Only lines about as near as the nearest: a line farther off is
        // another track, not this station's.
        let group = traces.groups[nearest.0.place.line], beside = 30 * RealLineAcquisition.metre
        let firsts = traces.snaps(start, within: nearest.0.distance + beside, group: group)
        let lasts = traces.snaps(end, within: nearest.1.distance + beside, group: group)
        guard firsts.count > 1 || lasts.count > 1 else { return nearest }
        func length(_ a: RealRailwayTraces.Snap, _ b: RealRailwayTraces.Snap) -> Double? {
            traces.path(from: a.place, to: b.place).map { WorldPath($0).length }
        }
        guard var best = length(nearest.0, nearest.1).map({ (nearest, $0) }) else { return nearest }
        for a in firsts {
            for b in lasts where a.place != nearest.0.place || b.place != nearest.1.place {
                // A metre's margin, so two lines drawn over each other keep
                // the nearest.
                if let way = length(a, b), way < best.1 - RealLineAcquisition.metre { best = ((a, b), way) }
            }
        }
        return best.0
    }

    /// The runs `line` is laid for, with the tracks its stations have.
    @inline(never) private func laidRuns(of line: RealBranchLine) -> RealLineRuns? {
        guard let railways,
              let runs = line.isUrban ? RealBranchLine.metroRuns(of: line.runsID, after: line.after, in: railways) : railways.branchRuns[line.network]
        else { return nil }
        let joined = line.joinedTracks(runs, in: railways)
        return expressPair(of: line, stops: joined.stops) == nil ? joined.withoutExpresses() : joined
    }

    /// Decision 2549: the four-track stretch of `line` whose fast tracks are
    /// laid outside its double track; `nil` for every other line.
    private func expressPair(of line: RealBranchLine, stops: [String]) -> QuadTrackSpec? {
        guard laysExpressPairs, let spec = QuadTrackSpec.declared(of: line.id), spec.laysExpressPair(stops: stops), !isHemmedIn(spec) else { return nil }
        return spec
    }

    /// Decision 2549: whether a line of the company's laid in a lane beside
    /// that of `spec` (``RealBranchLine/overseasCorridors``) stands where its
    /// fast tracks go: a Haruka bought while its lane was nearer. Laid all the
    /// same, the line stands on a viaduct over it from end to end; so it is
    /// laid on two tracks on its own ground, as it was.
    private func isHemmedIn(_ spec: QuadTrackSpec) -> Bool {
        let beside = RealBranchLine.overseasCorridors.filter { $0.value.contains { $0.beside == spec.line } }.keys
        let edges = beside.flatMap { given.world.acquisition(of: $0)?.track ?? [] }
        guard !edges.isEmpty, let railways, let traces, let frame = RealWorldFrame(world: given.world),
              let drawn = drawnWayAndStops(of: spec.line, frame: frame, railways: railways, traces: traces) else { return false }
        let way = WorldPath.Near(drawn.way, reach: Self.laneReach)
        // A lane's line passes over from one side to the other now and then;
        // one in the way has one of its two tracks there all along.
        var inTheWay = 0, clear = 0
        for edge in edges {
            guard let middle = given.world.trackGeometry(of: edge).map({ WorldVector($0.location(at: $0.length / 2).position.plan) }),
                  let near = way.nearest(middle) else { continue }
            if near.away < QuadExpressPair.room { inTheWay += 1 } else { clear += 1 }
        }
        return 4 * inTheWay > clear
    }

    private func offer(
        for line: RealBranchLine, raising: StationRaising, depot: Bool, clearingTrack: Bool, besideThrough: Bool, whereItStood: Bool,
        joining: Bool, following: Set<Int>?, followed: inout Set<Int>
    ) -> RealLineTried {
        func refused(_ english: String, _ chinese: String) -> RealLineTried {
            RealLineTried(RealLineOffer(line: line, acquisition: nil, price: nil, problem: language.text(english, chinese)))
        }
        func refusedForLand() -> RealLineTried {
            refused(
                "The land this line crosses does not touch yours. Use Expand Map to buy up to the line first, then buy it.",
                "這條線經過的地和你的地不相連。先用「擴建地圖」買到這條線旁邊，再收購。"
            )
        }
        guard let railways, let frame = worldFrame, var runs = laidRuns(of: line), let traces else {
            return refused("This map has no real railway to buy.", "這張地圖沒有可以收購的真實鐵路。")
        }
        // The pack carries the whole service. Only the track past
        // Daimotsu is new. The join restores Amagasaki and every call.
        let fromDaimotsu = joining && line.id == "hanshin:HSN"
        let diamondReach = fromDaimotsu ? 100 * RealLineAcquisition.metre : 0
        if fromDaimotsu, runs.stops.first == "尼崎" {
            runs.stops.removeFirst()
            // Two sets start at Amagasaki. At Osaka-Namba allow for
            // four Hanshin and four Kintetsu sets at a time.
            runs.tracks["大阪難波"] = 8
        }
        guard !isOwned(line.id) else {
            return refused("This line is already yours.", "這條線已經是你的了。")
        }
        @inline(never) func refuseBeforeTheLineItRunsOnto() -> RealLineTried? {
            // SANYO-HAKATA-SHARED (decision 1032): only onto the track of the
            // line it runs onto, once that is the company's.
            if RealBranchLine.runsOntoOnly.contains(line.id), line.after == nil {
                let onto = RealBranchLine.overseasLines.first { $0.system == line.system && $0.network == line.network }?.shares
                let other = (RealBranchLine.urbanLines + RealBranchLine.overseasLines).first { "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)" == onto }
                let english = other?.english ?? "the line it runs onto", chinese = other?.chinese ?? "它要開進的路線"
                return refused(
                    "Its trains run onto the \(english)'s track and stand at its platforms: buy the \(english) first.",
                    "這條線的列車開進\(chinese)的軌道、停在它的月台，要先買\(chinese)。"
                )
            }
            return nil
        }
        if let refused = refuseBeforeTheLineItRunsOnto() { return refused }
        @inline(never) func stationPoints() -> [WorldVector] {
            // Decision 712: an overseas line's stations where its own line has
            // them, not where the first line of the station does.
            let ownStops = line.standsOnItsOwnPoints ? railways.stops["\(line.system)|\(line.network)"] ?? [] : []
            return runs.stops.compactMap { name in
                ownStops.first { $0.chinese == name }.map { WorldVector(frame.worldPosition(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)) }
                    ?? realPoint(of: name, system: line.system, railways: railways, frame: frame)
            }
        }
        var points = stationPoints()
        guard points.count == runs.stops.count, points.allSatisfy({ isInBounds($0.plan) }) else {
            return refused("The whole line is not on this map.", "這張地圖框不住整條線。")
        }
        // SHALUN-ONE-ISLAND: laid from the far end of the platform track
        // of the other line's it leaves, along that track's way there.
        // GRADE-CROSSING-SHALUN: its first track, for the trains toward
        // its terminal (they keep right), from the platform track across
        // the station, crossing the other line's track that turns off from
        // the near one on the flat; its second, for the trains coming back,
        // from the near one (`inbound`), whose onward edge it crosses
        // (`crossed`).
        // SANYO-HAKATA-SHARED (decision 1032): a line whose first stop is
        // the one it joins the track at (the Sanyo Shinkansen's Hakata) is
        // laid on from the far end of the track that station's platform
        // tracks run out onto, with no `inbound` and nothing `crossed`:
        // its trains turn back at the other line's platforms, and its
        // second track leaves its first past the lead, as at any end.
        var joined: (station: StationID, node: WorldCoordinate, way: WorldVector, full: RealLineRuns, stop: Int, inbound: WorldCoordinate?, crossed: TrackEdgeID?)?
        // Decision 1255: the other line's edge the second track crosses
        // on the flat, for a line leaving to the right.
        var secondCrosses: Set<TrackEdgeID>?
        // Decision 1255: the ends of the platform tracks at the station
        // it leaves the other's track past (near, across), where its
        // tracks themselves leave the other's further on.
        var joinedPlatformEnds: (near: WorldCoordinate, across: WorldCoordinate)?
        @inline(never) func joinTheOthersTrack() -> RealLineTried? {
            if joining {
                guard let name = line.leavesAt, runs.stops.first == name, points.count > 1, line.isDoubleTrack,
                      let full = line.after.flatMap({ railways.metroRuns["\(line.id) through \($0)"] }) ?? railways.metroRuns[line.id],
                      let stop = full.stops.firstIndex(of: name), Array(full.stops[stop...]) == runs.stops else {
                    return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                }
                if stop == 0,
                   let onto = line.after.flatMap({ world.acquisition(of: $0)?.track }).map(Set.init),
                   let end = Self.continuingNode(at: points[0], toward: points[1], on: onto, in: world) {
                    // Decision 1279: its second track from the other track's
                    // end, where both of that line's run on past the station.
                    joined = (end.station, end.node, end.way, full, stop, end.inbound, nil)
                    points[0] = WorldVector(end.node.plan)
                } else {
                    // Decision 1067: works for both right-hand (Danhai) and
                    // left-hand (Fukuoka) double-track lines leaving to the
                    // left of the parent line (`second` is on the left).
                    // Decision 1255: Kumamoto's Line B leaves Line A to the
                    // right (``RealBranchLine/leavesToTheRight``).
                    // Decision 1303: when joining an intermediate station where
                    // the joining line turns sharply past it (Kansai Airport
                    // Line leaving Hanwa south of Hineno before turning NW),
                    // look along the initial drawn trace so `leavingNode` picks
                    // the platform exit facing that junction.
                    let leavingToward: WorldVector = {
                        guard line.id == "jrwest:S" else { return points[1] }
                        let system = line.isUrban ? line.system : nil
                        if let first = traces.snap(points[0], within: RealLineAcquisition.stationReach, system: system) {
                            let path = traces.lines[first.place.line].path
                            let probe = min(path.length, first.place.along + 250 * RealLineAcquisition.metre)
                            let ahead = path.point(at: probe)
                            if (ahead - points[0]).length > 10 * RealLineAcquisition.metre { return ahead }
                        }
                        return points[1]
                    }()
                    guard let leaving = Self.leavingNode(at: points[0], toward: leavingToward, in: world),
                          (WorldVector(leaving.node.plan) - WorldVector(leaving.across.node.plan)).dot(leaving.way.normal) * (line.leavesToTheRight ? -1 : 1) < 0 else {
                        return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                    }
                    // Decision 1255: a line leaving to the right (Kumamoto's
                    // Line B) lays its first track from the near platform
                    // track, onto which it runs straight out, and its second,
                    // inside it, from the one across the station: that one
                    // crosses the near track's way on (``secondCrosses``).
                    if line.leavesToTheRight {
                        joined = (leaving.station, leaving.node, leaving.way, full, stop, leaving.across.node, nil)
                        if fromDaimotsu {
                            // The two drawings have already parted at Daimotsu.
                            // Leave at the platform ends, crossing the nearer
                            // main track once on the way from the far platform.
                            secondCrosses = [leaving.onward]
                        } else {
                            joinedPlatformEnds = (leaving.node, leaving.across.node)
                        }
                    } else {
                        joined = (leaving.station, leaving.across.node, leaving.across.way, full, stop, leaving.node, leaving.onward)
                    }
                    points[0] = WorldVector(leaving.across.node.plan)
                    // Decision 1067: size the line's own stations (e.g. its
                    // terminal) for the full through-service timetable's tracks.
                    for stopName in runs.stops.dropFirst() {
                        if let needed = full.tracks[stopName] {
                            runs.tracks[stopName] = max(runs.tracks[stopName] ?? 1, needed)
                        }
                    }
                }
            }
            return nil
        }
        if let refused = joinTheOthersTrack() { return refused }
        // GRADE-CROSSING-SHALUN: a line leaving the other's track past a
        // station between its ends (the Blue Coast Line's Binhai Shalun),
        // whose second track starts on that track too.
        let leavesThrough = joined?.inbound != nil
        @inline(never) func offerRingOrZigzags() -> RealLineTried? {
            // Decision 535 (continued, KLRT): a ring is laid round, with no ends.
            if line.isRing {
                return RealLineTried(ringOffer(for: line, runs: runs, points: points, raising: raising, depot: depot, clearingTrack: clearingTrack, railways: railways, frame: frame))
            }
            // Decision 1149 (ZIGZAG-REVERSE): a line that climbs by zigzags
            // is laid leg by leg, each zigzag's station on its tail.
            // Decision 1161 (TATENO-ZIGZAG): not a line laid as every other is,
            // its way only folded at its switchbacks (below).
            if let zigzags = line.zigzags, !zigzags.lines.isEmpty {
                return RealLineTried(zigzagOffer(for: line, zigzags: zigzags, runs: runs, points: points, railways: railways, frame: frame))
            }
            return nil
        }
        if let offer = offerRingOrZigzags() { return offer }
        // The real line's way from the junction to the terminal, run on
        // straight past each end (Checheng stands 81 m past the end of
        // the Jiji Line's drawing).
        // A light rail's own track, not the metro's beside it.
        let reach = RealLineAcquisition.stationReach, ownSystem = line.isUrban ? line.system : nil
        // Decision 489: a line bought after the one it shares its first
        // stations with (decision 400) starts where they part, on the
        // drawn line its last station is on, not the other's: from the
        // other's, the way to its end runs back to where they meet.
        let parting = line.after == nil ? nil : traces.snap(points[points.count - 1], within: reach, system: ownSystem).flatMap {
            traces.snap(points[0], within: reach, only: $0.place.line)
        }
        guard let nearestFirst = parting ?? traces.snap(points[0], within: reach, system: ownSystem),
              let nearestLast = traces.snap(points[points.count - 1], within: reach, group: traces.groups[nearestFirst.place.line]) else {
            return refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
        }
        let (first, last) = parting == nil
            ? Self.endsWithoutDoublingBack(traces: traces, from: points[0], to: points[points.count - 1], nearest: (nearestFirst, nearestLast))
            : (nearestFirst, nearestLast)
        guard let way = traces.path(from: first.place, to: last.place) else {
            return refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
        }
        // Decision 1301: when `tokaidoshinkansen:TK` is bought before
        // `sanyoshinkansen:SYK` (e.g. starting from Kyoto or reversed buy
        // order), `SYK` ends at its Shin-Osaka platforms (`endsAtPlatforms`)
        // so its east run-on never crosses `TK`'s curve 347 m east of
        // Shin-Osaka.
        let sanyoAfterTokaido = line.id == "sanyoshinkansen:SYK" && isOwned("tokaidoshinkansen:TK")
        // Decision 1835: the throats listed for its two ends, by the stop's
        // index, each with exactly the tracks its entry lists.
        let throats = RealLineTerminalThroat.ends(of: line, stops: runs.stops, joined: joined != nil, among: terminalThroats)
        for (stop, throat) in throats { runs.tracks[runs.stops[stop]] = throat.tracks.count }
        func endsAtPlatforms(_ name: String) -> Bool {
            line.endsAtItsPlatforms(name) || (sanyoAfterTokaido && name == "新大阪") || throats.values.contains { $0.stop == name && $0.scissorsTail == RealLineTerminalThroat.Tail.none }
        }
        var traced = WorldPath(way).smoothed()
        // Decisions 2290 and 2377: along Miaoli's, Changhua's and Chiayi's platforms.
        if line.id == RealBranchLine.taiwanHighSpeedRail {
            for station in HighSpeedStationTracks.all { traced = station.aligned(traced, frame: frame) }
        }
        guard traced.length > 2 * RealLineAcquisition.runOn else {
            return refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
        }
        // Decision 1415: an end whose real first track the drawing lies off
        // (``RealBranchLine/platformTrack(system:network:name:)``, Shin-Osaka's
        // Shinkansen), laid along it, its station at its platform's middle,
        // by the line that lays the station's tracks: not one that runs
        // onto another's track there, nor one that ends at its own
        // platforms beside another's. How far the way moved off the
        // drawing there, so the real viaducts along it are still found.
        var platformTrackShift = 0.0
        @inline(never) func moveOntoPlatformTracks() {
            for stop in Set([0, runs.stops.count - 1]).sorted() where !(joined != nil && stop == 0) && !endsAtPlatforms(runs.stops[stop]) {
                guard let track = RealBranchLine.platformTrack(system: line.system, network: line.network, name: runs.stops[stop]) else { continue }
                let west = WorldVector(frame.worldPosition(latitude: track.west.latitude, longitude: track.west.longitude))
                let east = WorldVector(frame.worldPosition(latitude: track.east.latitude, longitude: track.east.longitude))
                guard isInBounds(west.plan), isInBounds(east.plan) else { continue }
                let straight = Double(line.platformLength(at: runs.stops[stop], real: realCarLengths, stationData: railways.stationData)) / 2 + RealWorldDemo.platformMargin
                let middle = (west + east) * 0.5
                // Across the drawing, not along it (the Tokaido's point is 92 m
                // east of the platforms' middle, on its drawing).
                let near = traced.nearest(middle).along
                platformTrackShift = max(platformTrackShift, abs((middle - traced.point(at: near)).dot(traced.tangent(at: near).normal)))
                traced = Self.ontoPlatformTrack(traced, atStart: stop == 0, from: west, to: east, straight: straight)
                points[stop] = middle
            }
        }
        moveOntoPlatformTracks()
        let startDirection = traced.tangent(at: 0), endDirection = traced.tangent(at: traced.length)
        // Decision 479: its real depot's leads and yard, where it has one.
        // Decision 535: the Wenhu Line has two, one past each end.
        let depotSites = laysRealDepots
            ? RealLineDepotSite.bought(with: line.runsID, onRealTracks: depotsOnRealTracks, blockSections: blockSections)
            : RealLineDepotSite.sites(of: line.runsID)
        func worldPoints(_ site: RealLineDepotSite) -> [WorldVector] {
            [site.junction, site.yard.start, site.yard.end].map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
        }
        // Decision 556: every depot beside the line between its ends
        // (the Taoyuan Airport MRT has two).
        let midDepotSites = depotSites.filter { $0.beyond == nil }
        // Decision 489: past the end its depot stands beyond, the line
        // runs on as the real one does, straight to where its leads leave
        // it and round into the yard's way, not straight on.
        let depotEnds: [(stop: Int, site: RealLineDepotSite, points: [WorldVector])] = depot ? depotSites.compactMap { site in
            site.beyond.flatMap { runs.stops.firstIndex(of: $0) }.map { ($0, site, worldPoints(site)) }
        } : []
        func onMap(_ point: (latitude: Double, longitude: Double)) -> WorldVector {
            WorldVector(frame.worldPosition(latitude: point.latitude, longitude: point.longitude))
        }
        // Decision 602 (continued): an end station whose real platform the
        // drawn line stops short of (the Wenhu Line's at Nangang Exhibition
        // Center, 86 m on, its point the Bannan Line's) stands on its own
        // platform, which the run-on below goes through.
        for (stop, site, _) in depotEnds {
            if let platform = site.fan?.platform { points[stop] = onMap(platform) }
        }
        // L11-5: the platform's point is checked too, not only the stop's.
        guard points.allSatisfy({ isInBounds($0.plan) }) else {
            return refused("The whole line is not on this map.", "這張地圖框不住整條線。")
        }
        // SANYO-HAKATA-SHARED (decision 1032): a station's platforms as
        // long as the real ones, and the loops there long enough to hold
        // them (decision 993's ``RealLineLayout/holding(half:)``). Where
        // they are longer than the line's own, the straight holds the
        // platform's edge too, past the platform's margin: a loop's 430 m
        // edge ending on its ramp bent away from the next loop's and came
        // within GameCore's 4 m of it at Hakata.
        let baseLengths = runs.stops.map { line.platformLength(at: $0, real: realCarLengths) }
        @inline(never) func realPlatformLengths() -> [Int64] {
            runs.stops.map { line.platformLength(at: $0, real: realCarLengths, stationData: railways.stationData) }
        }
        var stopLengths = realPlatformLengths()
        var halves = stopLengths.map { Double($0) / 2 }
        let longer = runs.stops.map { RealBranchLine.realPlatformCars(system: line.system, network: line.network, name: $0) != nil }
        let endsAddMargin = line.straightensItsLoops || line.isTaiwanHighSpeedRail || line.isTRATrunkLine
        let keepsEndsShort = realCarLengths && line.keepsEndsShort(blockSections: blockSections)
        func stationLayout(at index: Int, half: Double) -> RealLineLayout {
            let needsMargin = longer[index]
                || (!endsAddMargin && half + RealWorldDemo.platformMargin > line.stationLayout.loopReach - line.stationLayout.loopRamp)
            // Decision 1781: TRA trunk stations (160–431 m) preserve at least
            // `loopRamp + 2 * tangentReach` (100 m) of loop lead beyond
            // `half + platformMargin`, so the 75 m S-curve ramp ends 25 m clear
            // of the platform margin at every station while leaving legacy 144 m
            // (`half = 72 m`) layouts unchanged at 191 m.
            // Decision 1835: at a listed end too, whatever its line: with a
            // node nearer the ramp than that, two loops 5 m apart bowed onto
            // each other beside their platforms. Not where both tracks run
            // on past, laid as before.
            let straight = throats[index].map { $0.form != .bothTracksRunOnPast } ?? false
            let extra = (needsMargin || straight ? RealWorldDemo.platformMargin : 0)
                + (straight ? WorldPath.tangentReach : line.isTRATrunkLine ? line.trunkLoopLead : 0)
            let layout = line.stationLayout.holding(half: half + extra).ends(of: line, at: runs.stops[index])
            // Decision 1861: a listed line's first end no longer than its
            // platforms need.
            return keepsEndsShort && index == 0 ? layout.shortened(toHold: half) : layout
        }
        var layouts = runs.stops.indices.map { stationLayout(at: $0, half: halves[$0]) }
        // Decision 1861: and its last end's platforms set back along the
        // line, so its trains stop where they did.
        func platformShift(at index: Int) -> Double {
            guard keepsEndsShort, index == runs.stops.count - 1 else { return 0 }
            return layouts[index].lastEndShift(half: halves[index], before: Double(line.platformLength(at: runs.stops[index], real: false)) / 2)
        }
        // Decision 1385: an end whose bay track ends at a buffer stop the
        // drawn line stops short of (``RealBranchLine/bufferStop(system:network:name:)``):
        // the track runs on straight to the buffer, and its station stands
        // back from it, its platform's end a margin short of the buffer.
        var bufferStops: [Int: WorldVector] = [:]
        @inline(never) func findBufferStops() {
            for stop in Set([0, runs.stops.count - 1]) where !(joined != nil && stop == 0) {
                guard let buffer = RealBranchLine.bufferStop(system: line.system, network: line.network, name: runs.stops[stop]).map(onMap) else { continue }
                let from = traced.point(at: stop == 0 ? 0 : traced.length), back = halves[stop] + RealWorldDemo.platformMargin
                guard isInBounds(buffer.plan), (buffer - from).length > RealLineAcquisition.metre else { continue }
                bufferStops[stop] = buffer
                points[stop] = buffer - (buffer - from).unit * back
            }
        }
        findBufferStops()
        // Decision 995: far enough on for the deepest loops of an end
        // (a high-speed line's reach 400 m), every other layout's, whose
        // loops reach no further than 200 m, as it was; decision 1032, of
        // an end whose platforms are longer than the line's own.
        // Decision 1119: a line that runs on only as far as its own
        // loops need (``RealBranchLine/runsOnOnlyPastItsLoops``).
        // Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): an end past
        // which both its tracks run on
        // (``RealLineTerminalThroat/Form/bothTracksRunOnPast``), either the
        // line's first stop (Hakata) or its last stop (decision 1301:
        // Shin-Osaka on `sanyoshinkansen:SYK` when `tokaidoshinkansen:TK` is
        // not yet laid; `endsAtPlatforms` above).
        let throatStop: Int? = !line.isDoubleTrack ? nil : throats.first { $0.value.form == .bothTracksRunOnPast && !endsAtPlatforms($0.value.stop) }?.key
        func runOnLength(at stop: Int) -> Double {
            // Decision 1301: a double-throat end (`throatStop == stop`) or
            // Kansai's 16-car Shinkansen ends (`SYK`/`TK`, 400 m platforms
            // with 4-level Shin-Osaka loops) use `layouts[stop]` so the run-on
            // fits both the deepest loop and any throat crossover.
            let layout = stopLengths[stop] > baseLengths[stop]
                || longer[stop] || throats[stop] != nil || line.id == "hanshin:HSN" || line.id == "sanyoshinkansen:SYK" || line.id == "tokaidoshinkansen:TK"
                || line.isTaiwanHighSpeedRail || line.isTRATrunkLine
                ? layouts[stop] : line.stationLayout
            // Decision 1279: and on past the crossover there, which takes
            // the trains out from the second track's platforms over to the
            // first (``throatCrossovers``).
            let crossover = throatStop == stop ? HighSpeedDemo.rampLength + 2 * RealWorldDemo.shortestEdge : 0
            let past = layout.reach(level: max(layout.endLevels, throats[stop]?.deepest ?? 0)) + 60 * RealLineAcquisition.metre + crossover
            // Decision 1272 / 1301: an end whose tracks stop at its platforms,
            // only as far as their margin.
            if endsAtPlatforms(runs.stops[stop]) { return halves[stop] + RealWorldDemo.platformMargin }
            // Decision 1688: Fangliao on the Pingtung Line has 3 tracks (1 loop
            // level each side, ~191 m reach), and a coastal creek lies ~276 m
            // south of the station. Extending the south run-on for a 2-level
            // end (~351 m) pushed the unused tail past the loop rejoin into the
            // creek, which could not climb over the water once the South-Link
            // Line fixed Fangliao at ground level. Stopping 20 m past Fangliao's
            // level-1 loop rejoin keeps all 3 tracks double-ended while staying
            // dry on real terrain with Taiwan water in both buy orders.
            if line.isPingtungLine && runs.stops[stop] == "枋寮" {
                return layout.reach(level: 1) + 20 * RealLineAcquisition.metre
            }
            return line.runsOnOnlyPastItsLoops ? past : max(RealLineAcquisition.runOn, past)
        }
        func runOn(from end: WorldVector, leaving way: WorldVector, at stop: Int) -> [WorldVector] {
            // Decision 1385: straight to its buffer stop, and no further.
            if let buffer = bufferStops[stop] { return [buffer] }
            guard let (_, site, points) = depotEnds.first(where: { $0.stop == stop }) else { return [end + way * runOnLength(at: stop)] }
            // Decision 1700: a depot on its real tracks past the end: on
            // along the real lead, the line's own end where it really is.
            if let trace = site.traced {
                let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                return RealLineDepotLayout.Traced.runOn(of: trace, real: real, from: end, leaving: way, least: runOnLength(at: stop))
                    ?? [end + way * runOnLength(at: stop)]
            }
            // Decision 602: a fanned yard's lead along the real leads to
            // its throat, from where the line's track runs on past the end.
            if let fan = site.fan {
                // Decision 602 (continued): on from where the drawn line
                // stops, through the real platform and the real junction.
                if let platform = fan.platform {
                    return Array(RealLineDepotLayout.Fan.lead(
                        from: end, leaving: way, through: [onMap(platform), points[0]] + fan.leads.map(onMap), to: onMap(fan.throat),
                        yardWay: (points[2] - points[1]).unit
                    ).dropFirst())
                }
                let junction = end + way * max(0, (points[0] - end).dot(way))
                return RealLineDepotLayout.Fan.lead(
                    from: junction, leaving: way, through: fan.leads.map(onMap), to: onMap(fan.throat), yardWay: (points[2] - points[1]).unit
                )
            }
            // In the yard's way 50 m short of its sidings' near ends, so
            // the game's ladder, longer than the real one, stays within
            // the real depot.
            let yard = (points[2] - points[1]).unit, into = points[1] - yard * (50 * RealLineAcquisition.metre)
            let junction = end + way * max(0, (points[0] - end).dot(way))
            let handle = 0.4 * (into - junction).length
            let curve = (1...16).map { step -> WorldVector in
                let t = Double(step) / 16, u = 1 - t
                let b = junction + way * handle, c = into - yard * handle
                return junction * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + into * (t * t * t)
            }
            return [junction] + curve
        }
        let end = runOn(from: traced.point(at: traced.length), leaving: endDirection, at: runs.stops.count - 1)
        // SHALUN-ONE-ISLAND: from the node it leaves, straight on along
        // the track's way there, onto its own drawing.
        // Decision 1255 (KUMAMOTO-TRAM-THROUGH): Line B's drawing lies on
        // Line A's near track for some 190 m past Karashimacho, round its
        // bend west, to where Line A turns south and Line B goes on west.
        // Its tracks leave Line A's there, not at the platforms' ends,
        // where Line A's two tracks, 5 m apart, bend at once: its first
        // from the near track on a turnout, out to the side it leaves to
        // and along Line A ``throughOffset`` off it, back onto its own
        // drawing once Line A has turned away; its second, inside it,
        // from the far track on a turnout further on, over the near one on
        // a diamond.
        var throughSplit: (path: WorldPath, at: WorldCoordinate)?
        var throughSplitSecondWay: WorldVector?
        // Decision 2386: where its second track crosses the near one.
        var partingCrossing: (along: Double, z: Int64)?
        @inline(never) func splitFromTheOthersTrack() -> RealLineTried? {
            if line.leavesToTheRight, let ends = joinedPlatformEnds, let theirs = line.after.flatMap({ world.acquisition(of: $0)?.track }) {
                // Decision 2386: Kansai's airport lines where the drawings part.
                let parting = line.partsFromItsDrawing
                    ? Self.partingSplit(traced: traced, near: ends.near, across: ends.across, theirs: Set(theirs), end: end, in: world) : nil
                partingCrossing = parting?.crossing
                let split = line.partsFromItsDrawing
                    ? parting.map { ($0.path, $0.first, $0.second, $0.crossed) }
                    : Self.throughSplit(traced: traced, near: ends.near, across: ends.across, theirs: Set(theirs), end: end, in: world)
                        .map { ($0.path, $0.first, $0.second, $0.crossed) }
                guard let split: (path: WorldPath, first: (at: WorldCoordinate, way: WorldVector), second: (at: WorldCoordinate, way: WorldVector), crossed: Set<TrackEdgeID>) = split else {
                    return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                }
                throughSplit = (split.path, split.first.at)
                joined?.node = split.first.at
                joined?.way = split.first.way
                joined?.inbound = split.second.at
                throughSplitSecondWay = split.second.way
                secondCrosses = split.crossed
            }
            return nil
        }
        if let refused = splitFromTheOthersTrack() { return refused }
        let laid = joined.map { joined in
            let start = WorldVector(joined.node.plan), lead = RealLineAcquisition.joinLead
            // Decision 1301: when a line joining a double-throat end starts
            // offset from its traced curve (Shin-Osaka's straight 833 m
            // double-throat run-on ends 77 m SE of the Tokaido Shinkansen's
            // curve north), blend smoothly onto the real alignment over a
            // gentle Hermite curve instead of hooking back to `traced(lead)`.
            let startOffset = (traced.point(at: 0) - start).length
            if fromDaimotsu || (joined.stop == 0 && throughSplit == nil && startOffset > 20 * RealLineAcquisition.metre) {
                let p0 = fromDaimotsu ? start : start + joined.way * lead
                let reach = fromDaimotsu ? 235 * RealLineAcquisition.metre : max(lead * 4, startOffset * 14)
                let rejoin = min(traced.length - 60 * RealLineAcquisition.metre, reach)
                let target = traced.point(at: rejoin), endWay = traced.tangent(at: rejoin)
                let handle = (target - p0).length / 3
                let c1 = p0 + joined.way * handle, c2 = target - endWay * handle
                let blend = (1...16).map { step -> WorldVector in
                    let t = Double(step) / 16, u = 1 - t
                    return p0 * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + target * (t * t * t)
                }
                let entry = fromDaimotsu ? [start] : [start, start + joined.way * (lead / 2), p0]
                return WorldPath(entry + blend + zip(traced.points, traced.distances).filter { $0.1 > rejoin }.map(\.0) + end)
            }
            let direct = WorldPath([start, start + joined.way * (lead / 2)] + zip(traced.points, traced.distances).filter { $0.1 > lead }.map(\.0) + end)
            // Decision 1255 (KUMAMOTO-TRAM-THROUGH): from its turnout on
            // the other line's near track, out to the side it leaves to
            // (``RealLineLaying/throughSplit``).
            if let split = throughSplit {
                return split.path
            }
            if let crossed = joined.crossed, Self.flatCrossing(of: direct, with: crossed, in: world) == nil {
                // Decision 1067 (HAKOZAKI-THROUGH): where the parent line runs
                // straight alongside the branch past the station (Kuko Line
                // runs ~140 m northeast past Nakasu-Kawabata before curving
                // toward Gion), swing cleanly left across its track on a flat
                // diamond and clear it before rejoining the real alignment.
                let m = RealLineAcquisition.metre, w = joined.way, left = w.normal.reversed
                let rejoin = min(280 * m, max(lead, traced.length - 60 * m))
                let swing = [
                    start,
                    start + w * (20 * m),
                    start + w * (55 * m) + left * (13 * m),
                    start + w * (100 * m) + left * (18 * m),
                    start + w * (180 * m) + left * (18 * m),
                    traced.point(at: rejoin),
                ]
                return WorldPath(swing + zip(traced.points, traced.distances).filter { $0.1 > rejoin }.map(\.0) + end)
            }
            return direct
        } ?? WorldPath(runOn(from: traced.point(at: 0), leaving: startDirection.reversed, at: 0).reversed() + traced.points + end)
        // Decision 489: a line bought after the one it shares its first
        // stations with (decision 400) has its own end where they part,
        // whose loops and run-on lie along the other's track: it is laid
        // beside it there, on the side away from where the other turns
        // off, and back onto its own line past its first stop's loops.
        // Decision 493: one bought whole after it (the Green Mountain Line
        // after the Blue Coast Line) is laid beside it from its first stop
        // to where they part.
        @inline(never) func findParting() -> Int {
            let other = line.after.flatMap { RealBranchLine.metroRuns(of: $0, after: nil, in: railways)?.stops } ?? []
            return runs.stops.indices.dropLast().first { !other.contains(runs.stops[$0 + 1]) } ?? 0
        }
        let parts = findParting()
        func beside(_ laid: WorldPath, to stop: WorldVector) -> WorldPath {
            let first = laid.nearest(stop).along, full = first + RealLineAcquisition.runOn, blend = 150 * RealLineAcquisition.metre
            func vote(_ points: [PlanPoint]) -> Double {
                points.reduce(0.0) { votes, plan in
                    let point = WorldVector(plan)
                    guard (point - stop).length < (parts == 0 ? full : RealLineAcquisition.runOn + RealLineAcquisition.stationReach) + blend else { return votes }
                    let near = laid.nearest(point)
                    guard parts == 0 || near.along > first - RealLineAcquisition.runOn, near.along < full + blend,
                          near.away > 10 * RealLineAcquisition.metre, near.away < RealLineAcquisition.stationReach else { return votes }
                    return votes + (point - laid.point(at: near.along)).dot(laid.tangent(at: near.along).normal)
                }
            }
            var votes = vote(world.network.nodes.map(\.position.plan))
            // Decision 493: where no node is near enough (the Blue Coast
            // Line's lie far apart round Binhai Shalun), points along the
            // track between them.
            if votes == 0 {
                votes = vote(world.network.edges.flatMap { edge -> [PlanPoint] in
                    guard let from = world.network.node(edge.from), let to = world.network.node(edge.to),
                          let geometry = TrackGeometry(from: from.position, to: to.position, curve: edge.curve) else { return [] }
                    return NetworkBuilding.surveyedPoints(of: geometry)
                })
            }
            let side = votes > 0 ? -1.0 : 1.0
            // Decision 493: along a whole shared stretch, each point moved
            // square to the way over 50 m either side of it, so a tight bend
            // (Binhai Shalun's) does not fold the track laid 30 m inside it.
            let across = 50 * RealLineAcquisition.metre
            func normal(at distance: Double) -> WorldVector {
                guard parts > 0 else { return laid.tangent(at: distance).normal }
                return (laid.point(at: min(distance + across, laid.length)) - laid.point(at: max(distance - across, 0))).unit.normal
            }
            let moved = WorldPath(zip(laid.points, laid.distances).map { point, distance in
                let t = min(max((distance - full) / blend, 0), 1), share = 1 - t * t * (3 - 2 * t)
                return point + normal(at: distance) * (side * RealLineAcquisition.besideOffset * share)
            })
            return parts > 0 ? moved.smoothed() : moved
        }
        @inline(never) func findJunctionStation() -> Station? {
            // The stations: the company's own by the junction, if it has one;
            // and, decision 400, any other by its real name within 450 m (a
            // transfer to the company's line, or the line bought before): the
            // line's platforms join it.
            // Review BUGHUNT_BUILD P3-3: never a depot, which no line calls at.
            // Decision 1273: nor another real station beside its first
            // (``isAnotherRealStation``): Hankyu's Osaka-umeda, 307 m from the
            // Midosuji Line's Umeda, was laid as platforms of Umeda.
            // Decision 1399: the declared stations are looked up once for all
            // the stations by the junction, and only when the first stop is
            // declared and a station is near.
            let nearJunction = worldStations
                .filter { !$0.isDepot && (WorldVector($0.location) - points[0]).length <= RealLineAcquisition.junctionReach }
            let declaredStations: DeclaredStations? = nearJunction.isEmpty || RealTrackLevel.declared(line: line.id, station: runs.stops[0]) == nil
                ? nil : DeclaredStations(railways: railways, frame: frame, language: language)
            // Decision 1643: Xinzuoying has its own platforms. Neither
            // Zuoying of the HSR nor the metro's Zuoying is a TRA junction.
            return nearJunction
                .filter { !line.isPingtungLine || $0.name == runs.stops[0] }
                .filter { !isAnotherRealStation($0, than: runs.stops[0], of: line, at: points[0], railways: railways, frame: frame, declaredStations: declaredStations) }
                .min { (WorldVector($0.location) - points[0]).length < (WorldVector($1.location) - points[0]).length }
        }
        let junctionStation = findJunctionStation()
        // Decision 1273: its stops that are a storey of their station
        // (``storey(of:at:railways:frame:traces:)``), by the stop's index.
        let laysStations = joined == nil || line.laysStationsPastJoin
        let storeys: [Int: Storey] = !laysStations ? [:] : Dictionary(uniqueKeysWithValues: runs.stops.indices.compactMap { index in
            if joined != nil && index == 0 { return nil }
            return storey(of: line, at: runs.stops[index], railways: railways, frame: frame, traces: traces).map { (index, $0) }
        })
        func sameName(_ index: Int) -> StationID? {
            let real = railways.stations.first { $0.id == "\(line.system)|\(runs.stops[index])" }
            var names = Set([runs.stops[index], real?.name(in: language)].compactMap { $0 })
            // Decision 1640: only the Airport MRT data includes the 站 suffix.
            let counterpart: String? = switch (line.id, runs.stops[index]) {
            case ("trtc:Y", "新北產業園區"): "tymc|新北產業園區站"
            case ("tymc:A", "新北產業園區站"): "mrt|新北產業園區"
            default: nil
            }
            if let counterpart, let other = railways.station(id: counterpart) {
                names.formUnion(Self.realNames(of: other, in: language))
            }
            return worldStations
                .filter { !$0.isDepot && names.contains($0.name) && (WorldVector($0.location) - points[index]).length <= RealLineAcquisition.junctionReach }
                .min { (WorldVector($0.location) - points[index]).length < (WorldVector($1.location) - points[index]).length }?.id
        }
        let cars = line.cars
        let platformLength = line.platformLength(real: realCarLengths)
        let half = Double(platformLength) / 2
        // Decision 1360 (MIXED-TRACK, laid): the main tracks of each leg,
        // from the line's profile (``RealBranchLine/trackLegs(stops:)``):
        // two or one all its way for every line sold before, as
        // ``RealBranchLine/isDoubleTrack`` said. A station has the second
        // track's platform where a leg either side of it is double
        // (``hasSecond``): every station between the ends of a double line,
        // none of a single one, and on a mixed one those of its double run,
        // the cuts at its ends among them.
        let legs = line.trackLegs(stops: runs.stops, among: trackProfiles)
        let double = legs.isEmpty ? line.isDoubleTrack : legs.contains { $0 >= 2 }
        let secondRuns = RealLineTrackProfile.doubleRuns(of: legs)
        // Decision 1835: the stations its second track ends short of.
        let shortOf = line.stopsShortOf(stops: runs.stops, among: trackProfiles)
        func hasSecond(_ index: Int) -> Bool {
            double && index > 0 && index < runs.stops.count - 1 && (legs.isEmpty || secondRuns.contains { $0.contains(index) }) && !shortOf.contains(index)
        }
        // Decision 2549: its fast trains' own pair of tracks, and where its
        // stopping tracks have an island between them then.
        let quad = double && legs.allSatisfy { $0 == 2 } && joined == nil ? expressPair(of: line, stops: runs.stops) : nil
        let islandStations = quad?.localIslands ?? line.islandStations
        // THSR-SALE (decision 993): loops long enough for the platform.
        let layout = line.stationLayout.holding(half: half).ends(of: line)
        // SHARED-STATION-LEVEL: a line's end at a station another of the
        // company's lines calls at, whose track lies along its way, is laid
        // beside that track, an island's width out, not over it.
        @inline(never) func movedIntoItsLane() -> WorldPath {
            inLane(
                line.after == nil || joined != nil ? laid : beside(laid, to: points[parts]), of: line, runs: runs,
                frame: frame, railways: railways, traces: traces
            )
        }
        let inItsLane = movedIntoItsLane()
        // ZHUZHONG-LEVEL: a branch line's end station with one loop that
        // another real line of its railway runs beside, 8 to 30 m off and
        // along it (Zhuzhong: the Liujia Line's own track 13 m from the
        // Neiwan Line's), is an interchange: its loop goes on the side away
        // from the other line, 5 m out as two side platforms are (decision
        // 760), so the track nearer the other line faces it across one
        // island and the loop has a side platform of its own, as the real
        // station's second floor stands (a side platform, then an island,
        // three tracks). Before, the Liujia Line's loop lay toward the
        // Neiwan Line 6 m from its track, and the 3D map drew a 3 m island
        // inside each line and nothing between them. Which side the other
        // line is on, by the stop's index: 1 on the right going up the line.
        let interchangeSide: (Int) -> Double? = { index in
            guard !line.isUrban, index == 0 || index == runs.stops.count - 1 else { return nil }
            let at = inItsLane.nearest(points[index]).along
            let point = inItsLane.point(at: at), way = inItsLane.tangent(at: at)
            let other = traces.snaps(point, within: 30 * RealLineAcquisition.metre, system: line.system).first { snap in
                snap.distance > 8 * RealLineAcquisition.metre
                    && abs(traces.lines[snap.place.line].path.tangent(at: snap.place.along).dot(way)) > 0.9
            }
            return other.map { (($0.point - point).dot(way.normal)) > 0 ? 1 : -1 }
        }
        func endSides(_ index: Int, name: String, loops: Int) -> [(Double, Int, Bool)] {
            if loops == 1, throats[index] == nil, !line.islandStations.contains(name), let other = interchangeSide(index) {
                return [(other * RealLineAcquisition.interchangeLoopOffset, 1, false)]
            }
            return Self.endStationSides(of: line, name: name, loops: loops, layout: layout, throats: terminalThroats)
        }
        // SHINKANSEN-SALE (decision 975): a station on its line's real
        // viaduct, at a station of the company's whose platforms all lie
        // under the ground, is not moved beside the company's track: a
        // viaduct and a tunnel are in neither's way, and the real station
        // stands so (JR's Hakata, the Kyushu Shinkansen up on its viaduct,
        // over the subway's Hakata). Moved beside the Kuko Line's platforms
        // (some 56 m off, where its own real station is 66 m off), the
        // line found none of its real
        // viaduct there, came down to the subway's platforms 10 m under
        // the ground, and met the Kuko Line's track at one level.
        // Decision 1415: and as far as it was moved onto a station's real
        // first track (``platformTrackShift``).
        let ownLane = ((lanes[line.id]?.map(\.offset).map(abs).max() ?? 0) + (line.after != nil && parts > 0 ? RealLineAcquisition.besideOffset / RealLineAcquisition.metre : 0))
            * RealLineAcquisition.metre + platformTrackShift
        // Decision 2305: laid in a lane beside the bridge the real track is
        // on, it is not on that bridge's deck, whatever height its rails are.
        let isBesideTheDeck = !laysSharedTrack(of: line) && lanes[line.id]?.contains { $0.shared != nil } == true
        func structures(along way: WorldPath, reach: Double) -> [TrackRise.Carried] {
            let found = work.stretches(along: way, system: line.system, reach: reach) {
                railways.structures?.stretches(along: way, frame: frame, system: line.system, reach: reach) ?? []
            }
            return isBesideTheDeck ? found.map { TrackRise.Carried(range: $0.range, kind: $0.kind, length: $0.length) } : found
        }
        var carriedInItsLane: (at: [Double], carried: [TrackRise.Carried])?
        func carried() -> (at: [Double], carried: [TrackRise.Carried]) {
            let own = carriedInItsLane ?? (
                points.map { inItsLane.nearest($0).along },
                structures(along: inItsLane, reach: RealRailStructures.reach + ownLane)
            )
            carriedInItsLane = own
            return own
        }
        func standsOverATunnel(_ index: Int, _ station: StationID) -> Bool {
            guard platformsAreUnderTheGround(of: station) else { return false }
            let own = carried()
            return RealLineAcquisition.isRaised(
                at: own.at[index], before: index > 0 ? own.at[index - 1] : nil, after: index < own.at.count - 1 ? own.at[index + 1] : nil, carried: own.carried
            )
        }
        // Decision 995, the other way round: a station in its line's real
        // tunnel is not moved beside the company's track up on a viaduct
        // there. The Kuko Line, bought after the Kyushu Shinkansen, had its
        // Hakata moved 37 m toward the Shinkansen's viaduct, 191.7 m off
        // the Nanakuma Line's where without it it stands 154.3 m off.
        func standsInATunnel(_ index: Int) -> Bool {
            let own = carried()
            return RealLineAcquisition.isSunk(
                at: own.at[index], before: index > 0 ? own.at[index - 1] : nil, after: index < own.at.count - 1 ? own.at[index + 1] : nil, carried: own.carried
            )
        }
        // SANYO-SHINKANSEN-KOKURA (decision 1029): a station on its line's
        // real viaduct is not moved beside the company's track under the
        // ground there. The Sanyo Shinkansen, bought after the Kyushu
        // Shinkansen, had its Hakata moved west over the Kuko Line, 47 m
        // off the Kyushu Shinkansen's islands, which spread east.
        func standsOnAViaduct(_ index: Int) -> Bool {
            let own = carried()
            return RealLineAcquisition.isRaised(
                at: own.at[index], before: index > 0 ? own.at[index - 1] : nil, after: index < own.at.count - 1 ? own.at[index + 1] : nil, carried: own.carried
            )
        }
        // Decision 1093: the Shenao Line runs parallel 6–12 m north of the
        // Yilan Line for ~980 m west of Ruifang before diverging north;
        // search 1,100 m along the corridor so sharedEnds holds the offset
        // until the two lines part cleanly in either buy order.
        let sharedReach: Double? = (line.isYilanLine || line.id == "tra:SHENAO") ? 1_100 * RealLineAcquisition.metre : nil
        let besideShared = whereItStood || !laysStations ? nil : sharedEnds(
            of: inItsLane, points: points, through: besideThrough, alongReach: sharedReach, shared: { index in
                if joined != nil && index == 0 { return nil }
                // Decision 1272: not one at a landmark's guideway, which
                // stays where the landmark was built round it (Kokura's
                // monorail, not moved beside JR's platforms).
                guard RealBranchLine.landmarkGuideway(system: line.system, network: line.network, name: runs.stops[index]) == nil,
                      !(line.id == "jrwest:R" && runs.stops[index] == "天王寺") else { return nil }
                let station = (index == 0 ? junctionStation?.id : nil) ?? sameName(index)
                guard let station else { return nil }
                // Decision 1849: nor beside track on another deck.
                if let storey = storeys[index], standsOnAnotherDeck(station, than: storey) { return nil }
                return standsOverATunnel(index, station) ? nil : station
            },
            extent: { index in
                let name = runs.stops[index], tracks = runs.tracks[name] ?? 1
                guard index > 0, index < runs.stops.count - 1 else {
                    // Decision 1336: a four-track end's, all four, as a
                    // station between the ends takes them (decision 1307).
                    if let quad = Self.quadStationExtent(of: line.id, name: name) { return quad }
                    let offsets = endSides(index, name: name, loops: max(0, tracks - 1)).prefix(max(0, tracks - 1)).map(\.0)
                    return min(0, offsets.min() ?? 0)...max(0, offsets.max() ?? 0)
                }
                // Decision 1363: where the second track runs past it.
                let overtakes = line.hasSecondTrack(at: name) && line.overtakeStations.contains(name) && runs.runs.contains { !$0.passes.isEmpty }
                return Self.throughStationExtent(of: line, name: name, tracks: tracks, overtakes: overtakes, layout: layout, real: !hasNoRoomForAirportLine(line, at: name))
            },
            // Decision 1336: a four-track station's throat, searched whole.
            yard: { index in
                Self.quadStationYard(of: line.id, name: runs.stops[index], platformLength: stopLengths[index])
            },
            sunk: standsInATunnel, raised: standsOnAViaduct, storey: { storeys[$0] != nil }
        )
        if besideThrough, besideShared?.moved.contains(where: { $0 > 0 && $0 < runs.stops.count - 1 }) != true {
            return refused("No station between the line's ends is beside the company's track.", "這條線中間沒有和公司軌道並排的共用車站。")
        }
        // Decision 1161 (TATENO-ZIGZAG): a line whose trains reverse at a
        // switchback on the way (the Hohi Line at Tateno) has its way
        // folded there: a dead-end tail with the stop's station past each
        // turnout, the next leg out of the turnout the way the train came
        // (``folded(_:at:offset:ramp:)``). A single track only, on its own
        // way from end to end.
        // Decision 2549: and its four tracks clear of another line's piers.
        let unfolded = (quad.flatMap { QuadAside.declared[$0.line] } ?? []).reduce(besideShared?.path ?? inItsLane) { way, aside in
            aside.moved(way, middle: WorldVector(frame.worldPosition(latitude: aside.latitude, longitude: aside.longitude)))
        }
        let path: WorldPath
        let folds: [RealWorldDemo.TrackPlan.Fold]
        let foldedStops: [Int: Double]
        let besideFolds: [ClosedRange<Double>]
        if let zigzags = line.zigzags, zigzags.lines.isEmpty {
            let turning = runs.stops.indices.filter { zigzags.stops.contains(runs.stops[$0]) && $0 > 0 && $0 < runs.stops.count - 1 }
            let stood: [(point: WorldVector, reach: Double)] = turning.map { index in
                let name = runs.stops[index], loops = (runs.tracks[name] ?? 1) - 1
                let deepest = endSides(index, name: name, loops: loops).prefix(max(0, loops)).map(\.1).max() ?? 1
                return (points[index], loops > 0 ? layouts[index].reach(level: deepest) : halves[index] + RealWorldDemo.platformMargin)
            }
            guard !double, joined == nil, let way = Self.folded(unfolded, at: stood, offset: layout.loopOffset + Self.foldSpacing, ramp: layout.ramp(level: 1)) else {
                return refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
            }
            path = way.path
            folds = way.folds
            foldedStops = Dictionary(uniqueKeysWithValues: zip(turning, way.stops))
            besideFolds = way.beside
        } else {
            path = unfolded
            folds = []
            foldedStops = [:]
            besideFolds = []
        }
        // GRADE-CROSSING-SHALUN: where its first track crosses the other
        // line's on the flat.
        var crossing: (along: Double, at: WorldCoordinate)?
        @inline(never) func findFlatCrossing() -> RealLineTried? {
            if let joined, let crossed = joined.crossed {
                guard let found = Self.flatCrossing(of: path, with: crossed, in: world) else {
                    return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                }
                crossing = found
            }
            return nil
        }
        if let refused = findFlatCrossing() { return refused }
        // Decision 1161: a switchback's stop on its tail.
        let atPoints = points.indices.map { index in foldedStops[index].map { (along: $0, away: 0.0) } ?? path.nearest(points[index]) }
        // Decision 2386: but the station a line leaves the other's track some
        // way past, which is the other's.
        let leavesFurtherOn = throughSplit != nil && line.partsFromItsDrawing
        guard atPoints.dropFirst(leavesFurtherOn ? 1 : 0).allSatisfy({ $0.away <= RealLineAcquisition.stationReach }), zip(atPoints, atPoints.dropFirst()).allSatisfy({ $0.along < $1.along }) else {
            return refused("The real line's stations are not along its track here.", "真實車站不在這段鐵路上。")
        }
        // STATION-ALIGN-APPLY (decision 1022): each station's platforms
        // along the real ones where OpenStreetMap has them, their middle
        // at the real platforms' middle; their length as before (the
        // trains'). Not the station it leaves another line's track past
        // (SHALUN-ONE-ISLAND), whose platform is the other line's.
        let realEnds: [(Double, Double)?] = runs.stops.indices.map { index in
            guard alignsPlatforms, !(joined != nil && index == 0), foldedStops[index] == nil,
                  let ends = railways.platformEnds?.ends(line: line.id, station: runs.stops[index]) else { return nil }
            let first = path.nearest(WorldVector(frame.worldPosition(latitude: ends.first.latitude, longitude: ends.first.longitude)))
            let last = path.nearest(WorldVector(frame.worldPosition(latitude: ends.last.latitude, longitude: ends.last.longitude)))
            guard max(first.away, last.away) <= RealLineAcquisition.realPlatformReach else { return nil }
            return (min(first.along, last.along), max(first.along, last.along))
        }
        let endLevel = max(1, layout.endLevels)
        let along = RealLineAcquisition.alignedStations(
            atPoints, realEnds: realEnds, half: half, length: path.length,
            endReach: max(half + RealWorldDemo.platformMargin, layout.reach(level: endLevel)),
            gap: 2 * (half + RealWorldDemo.platformMargin) + 2 * layout.loopReach
        )

        // The ground under the way, read in on a copy, and under the depot's.
        let step = 32 * RealLineAcquisition.metre, side = 16 * RealLineAcquisition.metre
        let depotWays = depotSites.map { WorldPath(worldPoints($0)) }
        // DEMO-KRTC (2026-11-12): and under the way's very end. The last
        // step stopped up to 32 m short of it, so where a block of ground
        // began in between (which depends on where the world was picked),
        // the end's ground was not read and counted as sea level: the
        // Taoyuan Airport MRT, ending 133 m up at Laojie River, was then
        // refused as too steep in a world picked at 25.02, 121.30.
        let samples = ([path] + depotWays).flatMap { way in
            ((0...Int(way.length / step)).map { Double($0) * step } + [way.length]).flatMap { distance -> [PlanPoint] in
                let point = way.point(at: distance)
                return [(-side, -side), (-side, side), (side, -side), (side, side)].map { dx, dy in WorldVector(x: point.x + dx, y: point.y + dy).plan }
            }
        }
        // Decision 549 (continued): and the ground under a yard past an
        // end, as far as its ladder may reach (the Muzha depot's, past the
        // real yard, over the Jingmei River), read but not bought.
        let yardSamples = depotEnds.flatMap { _, site, points -> [PlanPoint] in
            // Decision 1700: under a depot on its real tracks past an end.
            if let trace = site.traced {
                let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                return RealLineDepotLayout.Traced.groundSamples(of: trace, real: real, step: step).filter { isInBounds($0) }
            }
            return RealLineDepotLayout.groundSamples(
                beyond: points, site: site, length: line.platformLength(real: realCarLengths), back: 50 * RealLineAcquisition.metre, step: step,
                throat: site.fan.map { onMap($0.throat) }
            )
        } + (depot && line.readsGroundBesideYards ? midDepotSites : []).flatMap { site in
            RealLineDepotLayout.groundSamples(
                of: worldPoints(site), site: site, length: line.platformLength(real: realCarLengths), back: 50 * RealLineAcquisition.metre, step: step
            )
        } + (depot ? midDepotSites : []).flatMap { site -> [PlanPoint] in
            // Decision 1694: under a depot laid on its real tracks.
            guard let trace = site.traced else { return [] }
            let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
            return RealLineDepotLayout.Traced.groundSamples(of: trace, real: real, step: step).filter { isInBounds($0) }
        }
        // Decision 401: on a map bought tile by tile, the tiles under the
        // way not owned yet are bought with the line, their land and water
        // read in before the track is laid over them.
        var tiles: [MapTile] = []
        @inline(never) func findLandToBuy() -> RealLineTried? {
            if let expansion = world.mapExpansion {
                let wanted = Set(samples.map { MapExpansion.tile(at: $0) }).filter { world.isOnMap($0) && !expansion.owns($0) }
                guard let order = RealLineAcquisition.buyingOrder(of: wanted, owned: expansion.owned) else { return refusedForLand() }
                if landCheckOnly { return RealLineTried(RealLineOffer(line: line, acquisition: nil, price: nil, problem: nil)) }
                tiles = order
            }
            return nil
        }
        if let refused = findLandToBuy() { return refused }
        // Decision 1272: and the ground under the corners of a station
        // landmark a guideway is laid through, its foot (Kokura's, read
        // but not bought: the 3D map stands the building on the lowest).
        let landmarkSamples = runs.stops.flatMap { name in
            RealBranchLine.landmarkFeet(system: line.system, network: line.network, name: name, frame: frame)
        }
        // Decision 1273: and under each line's station at a station it is
        // a storey of, whose highest ground the storeys stand over.
        let storeySamples = storeys.values.flatMap(\.stations)
        let besideSamples = yardSamples + (landmarkSamples + storeySamples).map(\.plan)
        // Decision 1919: once for all the ways the line is tried along it.
        let read = work.ground(under: samples, beside: besideSamples, tiles: tiles) {
            var draft = world.pricingCopy()
            for tile in tiles {
                try? draft.buyMapTile(tile, passingMilestone: true)
            }
            if !tiles.isEmpty {
                GameSession.readLand(roundStationsOf: &draft, population: population, places: places, water: self.water, coverage: coverage)
            }
            try? draft.readGround(under: samples + besideSamples, from: heights)
            return draft
        }
        let mapped = read.isMapped
        // Decision 753: under an overseas line, the ground and water under
        // its second track too, a track's offset to either side, the
        // higher ground and any water (the Tung Chung Line's second track
        // west of Sunny Bay crossed a cell of water its first did not, once
        // the Disneyland Resort Line's land was read in, and stood too low
        // over it).
        // Decision 1093: and the Yilan Line, whose second track along the
        // Keelung River (between Sijiaoting and Ruifang) and the coast
        // crosses water cells its first track misses.
        // Decision 1360: and the North-Link Line, along the Suhua coast.
        let besideTrack = (line.standsOnItsOwnPoints || line.isTRATrunkLine) ? HighSpeedDemo.trackOffset : nil
        func around(_ point: WorldVector) -> [WorldVector] {
            guard let besideTrack else { return [point] }
            return [point] + [(besideTrack, 0.0), (-besideTrack, 0), (0, besideTrack), (0, -besideTrack)].map { dx, dy in
                WorldVector(x: point.x + dx, y: point.y + dy)
            }
        }
        func ground(_ point: WorldVector) -> Double {
            around(point).map { Double(read.height(at: $0.plan) ?? 0) }.max() ?? 0
        }
        func wet(_ point: WorldVector) -> Bool {
            read.isWater(at: point.plan)
        }
        func water(_ point: WorldVector) -> Bool {
            mapped && around(point).contains(where: wet)
        }
        // Decision 1268: a track's own ground and water, at its own
        // points only: a passing loop stands beside the line at its own
        // offset, and is not a second track's offset wide on every side
        // again (Kumamoto's Line A at Tasakibashi, 6 m off its track, was
        // checked for the Tsuboi River's water 11 m off once the Kyushu
        // Shinkansen had read the land round it in, and refused).
        func pointGround(_ point: WorldVector) -> Double {
            Double(read.height(at: point.plan) ?? 0)
        }
        func pointWater(_ point: WorldVector) -> Bool {
            mapped && wet(point)
        }

        // Each station level, its loops' stretch with it. On a double track
        // a station between the ends has the second track's platform too,
        // and a loop only on the other side.
        var forced = [0, path.length] + (crossing.map { [$0.along] } ?? [])
        // Decision 2386: at the other line's height from where its second
        // track crosses that line's near one till it lies beside its first.
        let partingLevel = partingCrossing.map { crossing in
            TrackRise.Level(crossing.along...(crossing.along + RealWorldDemo.shortestEdge), at: Double(crossing.z))
        }
        forced += partingLevel.map { [$0.range.lowerBound, $0.range.upperBound] } ?? []
        // Decision 1161: a node at each switchback's turnout, at its tail's
        // end, and where the way is back at the turnout.
        for fold in folds {
            forced += [fold.turnout, fold.tail, fold.onward]
        }
        // GRADE-CROSSING-SHALUN: at the crossed track's height where it
        // crosses it.
        var levels: [TrackRise.Level] = crossing.map { [TrackRise.Level($0.along...$0.along, at: Double($0.at.z))] } ?? []
        levels += partingLevel.map { [$0] } ?? []
        // Decision 1272: a landmark's guideway station's level (by its
        // index in `levels`), and the level it would have had without.
        var landmarkLevels: [Int: TrackRise.Level] = [:]
        // Decision 1273: the stretch and height of each stop that is a
        // storey over or under the ground.
        var storeyLevels: [(range: ClosedRange<Double>, height: Double)] = []
        var zones: [ClosedRange<Double>] = []
        var spans: [ClosedRange<Double>] = []
        // Decision 1272: `open`, a loop at an end whose tracks stop at its
        // platforms (``RealBranchLine/endsAtItsPlatforms``), not joined
        // past them: -1 at its start, 1 at its end, 0 for every other.
        var loopSpans: [(stop: Int, a: Double, b: Double, offset: Double, ramp: Double, onSecond: Bool, open: Int)] = []
        // Decision 1279: where the track beside the first at an end both
        // tracks run on past rejoins the first, and its ramp there.
        var throatJoin: (at: Double, ramp: Double)?
        // Decision 809: whether one of its stations is the company's
        // already, which ``StationRaising/viaductsAndShared`` stands up.
        func sharesAStation() -> Bool { junctionStation != nil || runs.stops.indices.contains { sameName($0) != nil } }
        // Decision 867: a line laid in a lane beside another's drawing
        // (decision 753) is its lane's offset from the real tunnels the
        // two share (the Airport Express 25 m from the Tung Chung Line's
        // under Hong Kong and Kowloon), so its tunnels are looked for that
        // much further off.
        // Decision 875: and its bridges and viaducts: the Airport Express
        // found none of the viaduct Tsing Yi's station stands on nor of
        // the Lantau Link's bridges, 25 m off its lane, and ran along the
        // ground and low over the water beside the Tung Chung Line up on
        // them.
        // DANHAI-OLD-SAVE: and one laid beside the line it shares its
        // first stations with along the whole of their stretch (decision
        // 493, the Green Mountain Line after the Blue Coast Line), 30 m
        // off the real viaduct the two share: it found none of it, and
        // its platforms stood on the ground 10 to 17 m under the other's
        // at seven stations.
        let lane = ownLane
        // Decision 1161: none along a switchback's tail and the stretch
        // back from it, which lie level and off the real line's drawing.
        let carried = structures(along: path, reach: RealRailStructures.reach + lane)
            .filter { stretch in !folds.contains { ($0.turnout...$0.onward).overlaps(stretch.range) } }
        // Decision 678: the stations in the line's real tunnel (the Wenhu
        // Line's first; decision 867, Hong Kong's and Fukuoka's; decision
        // 871, every line's: Qizhang on the Xiaobitan branch, Huanbei on
        // the Taoyuan Airport MRT, which also passes under the Tamsui
        // River). Decision
        // 867: and one the real tunnel reaches from one side only, when
        // the station next to it on the other side is under the ground
        // (in the real tunnel itself, or at the company's underground
        // platforms there): the Hakozaki Line's tunnel is drawn from
        // Gofukumachi, 440 m from Nakasu-Kawabata's platforms under the
        // Kuko Line's.
        let sunkStations: [Bool] = {
            let before = { (index: Int) in index > 0 ? along[index - 1].along : nil }
            let after = { (index: Int) in index < along.count - 1 ? along[index + 1].along : nil }
            let strict = along.indices.map {
                // Decision 1349: the main line climbs out of its tunnel
                // just past Temmabashi. Keep both lines underground even
                // where the tunnel ends short of the usual 160 m reach.
                (line.system == "keihan" && runs.stops[$0] == "天滿橋")
                    || RealLineAcquisition.isSunk(at: along[$0].along, before: before($0), after: after($0), carried: carried)
            }
            func isUnder(_ index: Int) -> Bool {
                if strict[index] { return true }
                guard let station = index == 0 ? junctionStation?.id ?? sameName(index) : sameName(index),
                      let there = sharedPlatformHeight(of: station) else { return false }
                return there <= ground(path.point(at: along[index].along)) - RealLineAcquisition.sunkStation + RealWorldDemo.metre
            }
            return along.indices.map { index in
                if strict[index] { return true }
                let at = along[index].along
                let fromAfter = index > 0 && after(index) != nil && isUnder(index - 1)
                    && RealLineAcquisition.isSunk(at: at, before: nil, after: after(index), carried: carried)
                let fromBefore = index < along.count - 1 && before(index) != nil && isUnder(index + 1)
                    && RealLineAcquisition.isSunk(at: at, before: before(index), after: nil, carried: carried)
                return fromAfter || fromBefore
            }
        }()
        @inline(never) func clampPlatformLengths() {
            // Decision 1781: clamp measured real platform lengths against
            // path ends and adjacent station spacing before laying spans and loops.
            if zip(stopLengths, baseLengths).contains(where: { $0 > $1 }) {
                let hasExpresses = runs.runs.contains { !$0.passes.isEmpty }
                let deepestLevels: [Int] = runs.stops.indices.map { index in
                    let leaving = joined != nil && index == 0
                    guard !leaving else { return 0 }
                    let name = runs.stops[index], between = hasSecond(index)
                    let overtakes = between && line.overtakeStations.contains(name) && hasExpresses
                    let real = between && !hasNoRoomForAirportLine(line, at: name) ? RealBranchLine.realLoops(system: line.system, network: line.network, name: name, end: false) : nil
                    var loops = real?.count ?? (overtakes ? 2 : (runs.tracks[name] ?? 1) - (between ? 2 : 1))
                    let offset = layout.loopOffset
                    var sides: [(Double, Int, Bool)] = real ?? (overtakes
                        ? [(offset, 1, false), (-offset, 1, true)]
                        : between ? [(offset, 1, false)] : endSides(index, name: name, loops: loops))
                    if let throat = throats[index], throat.scissorsTail != nil { return throat.deepest }
                    if throatStop == index, let attached = throats[index]?.attached {
                        sides = attached.loops
                        loops = attached.loops.count
                    }
                    guard loops > 0 else { return 0 }
                    return sides.prefix(loops).map(\.1).max() ?? 1
                }
                let openEnds: [Int] = runs.stops.indices.map { index in
                    !endsAtPlatforms(runs.stops[index]) ? 0 : index == 0 ? -1 : index == runs.stops.count - 1 ? 1 : 0
                }
                let gapClear = RealWorldDemo.shortestEdge, rampClear = line.secondTrackRamp
                let clearances: [Double] = (0..<max(0, runs.stops.count - 1)).map { i in
                    let doubleSide = double && (i == 0 || i + 1 == runs.stops.count - 1 || hasSecond(i) != hasSecond(i + 1))
                    let turnbackOrIsland = double && (
                        line.turnsBackBetween && (line.id != "nankai:NK" || !hasNoRoomForAirportLine(line, at: "泉佐野"))
                            || islandStations.contains(runs.stops[i])
                            || islandStations.contains(runs.stops[i + 1])
                    )
                    return 2 * gapClear + (doubleSide || turnbackOrIsland ? rampClear : 0)
                }
                stopLengths = RealLineAcquisition.clampedPlatformLengths(
                    along: along.map(\.along),
                    pathLength: path.length,
                    baseLengths: baseLengths,
                    targetLengths: stopLengths,
                    deepestLevels: deepestLevels,
                    openEnds: openEnds,
                    leavingFirst: joined != nil,
                    clearances: clearances,
                    layoutForHalf: stationLayout(at:half:)
                )
                halves = stopLengths.map { Double($0) / 2 }
                layouts = runs.stops.indices.map { stationLayout(at: $0, half: halves[$0]) }
            }
        }
        clampPlatformLengths()
        // Decision 1835: the throats both main tracks run into, by the
        // stop's index.
        var scissorsAt: [Int: RealLineTerminalThroat.Plan] = [:]
        @inline(never) func levelStations() -> RealLineTried? {
            for (index, name) in runs.stops.enumerated() {
                let at = along[index].along
                // SHALUN-ONE-ISLAND: the station it leaves the other line's
                // track past has no platform of its own, its stretch the lead
                // before the second track leaves the first.
                let leaving = joined != nil && index == 0
                let half = halves[index], layout = layouts[index]
                let shift = platformShift(at: index)
                let zone = leaving ? at...at : (at + shift - half)...(at + shift + half)
                zones.append(zone)
                let between = hasSecond(index)
                // Decision 605: a station where the expresses overtake has a
                // loop outside each track, whatever its timetable stands there;
                // a timetable with no expresses (as it was before) none.
                let overtakes = between && line.overtakeStations.contains(name) && runs.runs.contains { !$0.passes.isEmpty }
                // SHALUN-ONE-ISLAND: none at the station it leaves the other
                // line's track past, whose platform is the other line's.
                // Decision 995: as many as the real station has.
                let real = between && !hasNoRoomForAirportLine(line, at: name) ? RealBranchLine.realLoops(system: line.system, network: line.network, name: name, end: false) : nil
                var loops = leaving ? 0 : real?.count ?? (overtakes ? 2 : (runs.tracks[name] ?? 1) - (between ? 2 : 1))
                // A positive offset is on the right going up the line; on a
                // double track the second track is on the left, so a loop
                // between the ends is on the right. An end station's loops lie
                // either side, the deeper ones (decision 400) further out.
                // Decision 605: an overtaking station's second loop is on the
                // left of the second track.
                let offset = layout.loopOffset
                // Decision 748: an island end's first loop on the right the
                // island's width out, the others 5 m from the track inside them.
                // Decision 792: a TRA branch line's too (a single track's
                // every station is laid as an end is), where it has two
                // tracks; decision 792's sequel: three too (Zhongzhou and
                // Shalun), the third 16 m out on the other side with a loop's
                // first reach and ramp, as a branch line's other loops: with
                // the second level's longer ones it did not fit their curves.
                var sides: [(Double, Int, Bool)] = real ?? (overtakes
                    ? [(offset, 1, false), (-offset, 1, true)]
                    : between ? [(offset, 1, false)] : endSides(index, name: name, loops: loops))
                // Decision 1279 / 1301: at an end both tracks run on past, the loop
                // a track's spacing to the left is the track beside the first
                // there (``throatTrack``), rejoining the first where the loop
                // did past the station; the loops beyond it leave that track
                // on the run-on's side and rejoin the first on the other.
                // Decision 1835: which belong to it as the entry says, at an
                // end both tracks run into (`scissors`) too, whose loops leave
                // the second track on the line's side.
                let scissors = throats[index]?.plan(at: at, half: half, length: path.length, layout: layout, atStart: index == 0, gap: RealWorldDemo.shortestEdge)
                if throatStop == index || scissors != nil, let attached = throats[index]?.attached {
                    if scissors == nil {
                        throatJoin = (index == 0 ? at + layout.reach(level: attached.second) : at - layout.reach(level: attached.second), layout.ramp(level: attached.second))
                    }
                    sides = attached.loops
                    loops = attached.loops.count
                }
                guard loops <= sides.count else {
                    return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
                }
                let own: ClosedRange<Double>
                if loops > 0 {
                    let deepest = sides.prefix(loops).map(\.1).max() ?? 1
                    // Decision 1272 / 1301: at an end whose tracks stop at its
                    // platforms, its loops stop where the line does.
                    // Decision 2386: a station's between the ends, at its platforms.
                    let short = real == nil ? 0 : RealBranchLine.loopsEndShort(system: line.system, network: line.network, name: name)
                    let open = short != 0 ? short : !endsAtPlatforms(name) ? 0 : index == 0 ? -1 : index == runs.stops.count - 1 ? 1 : 0
                    let low = short < 0 ? zone.lowerBound - RealWorldDemo.platformMargin : open < 0 ? 0.0 : -Double.infinity
                    let high = short > 0 ? zone.upperBound + RealWorldDemo.platformMargin : open > 0 ? path.length : .infinity
                    own = max(low, at - layout.reach(level: deepest))...min(high, at + layout.reach(level: deepest))
                    for (side, level, onSecond) in sides.prefix(loops) {
                        let reach = layout.reach(level: level)
                        let a = max(low, at - reach), b = min(high, at + reach)
                        loopSpans.append((index, a, b, side, layout.ramp(level: level), onSecond, open))
                        forced += short < 0 ? [b] : short > 0 ? [a] : [a, b]
                    }
                } else if leaving {
                    own = at...max(at + RealLineAcquisition.joinLead, (crossing?.along ?? at) + RealWorldDemo.shortestEdge)
                } else {
                    own = (zone.lowerBound - RealWorldDemo.platformMargin)...(zone.upperBound + RealWorldDemo.platformMargin)
                }
                spans.append(scissors?.station ?? own)
                forced += scissors?.forced ?? [own.lowerBound, own.upperBound]
                // Decision 1835: level over its crossover too.
                let span = scissors?.level ?? own
                if let scissors { scissorsAt[index] = scissors }
                let height = ground(path.point(at: at))
                // Decision 462: a station on its line's real viaduct stands up
                // on it, clear over a station on the ground beside it (the
                // Liujia Line's platforms at Zhuzhong over the Neiwan Line's).
                let shared = (index == 0 ? junctionStation?.id : sameName(index)) != nil
                // Decision 1273: a storey of its station stands where the
                // rule says, not up to clear the others nor as its structure
                // data says.
                let storey = storeys[index]
                // Decision 809: stood up to clear the company's track there.
                // Decision 1349: the two airport lines have separate lanes.
                // A crossing inland must not lift either station on the bridge
                // approach or at the airport above the other line's platforms.
                let airportPair = (line.id == "jrwest:S" || line.id == "nankai:NKA") && (name == "臨空城" || name == "關西機場")
                let stoodUp = raising == .viaductsAndShared && shared && storey == nil && !airportPair
                let raised = storey.map { $0.level == .elevated } ?? {
                    // Both lanes enter Rinku Town on the bridge viaduct.
                    if airportPair && name == "臨空城" { return true }
                    if RealTrackLevel.declared(line: line.id, station: name)?.level == .ground { return stoodUp }
                    return switch raising {
                    case .none: false
                    case .viaducts, .viaductsAndShared:
                        stoodUp || RealLineAcquisition.isRaised(
                            at: at, before: index > 0 ? along[index - 1].along : nil, after: index < along.count - 1 ? along[index + 1].along : nil, carried: carried
                        )
                    }
                }()
                // Decision 678: one in its line's real tunnel stands down in
                // it (the Wenhu Line's Songshan Airport and Dazhi).
                let sunk = storey.map { $0.level == .underground } ?? (!raised && sunkStations[index])
                let low = raised
                    ? height + (stoodUp ? RealLineAcquisition.raisedStation : RealLineAcquisition.viaductStation)
                    : sunk ? height - RealLineAcquisition.sunkStation - 2 * RealWorldDemo.stationReach : height - RealWorldDemo.stationReach
                var level = TrackRise.Level(span, from: low, to: low + 2 * RealWorldDemo.stationReach)
                // Decision 1349: allow for the lower bank under the outer
                // tracks at Demachiyanagi and the adjoining Nakanoshima
                // platforms at Temmabashi before fixing the shared height.
                if mapped, sunk, line.id == "keihan:KH", name == "出町柳" || name == "天滿橋" {
                    level = TrackRise.Level(span, from: low, to: height - RealLineAcquisition.sunkStation - 2 * RealLineAcquisition.metre)
                }
                // Decision 1272: at the guideway a station landmark was built
                // round, over the lowest ground under it, as it stands.
                let stood = RealBranchLine.landmarkGuideway(system: line.system, network: line.network, name: name)
                let regular = level
                if let stood {
                    let foot = RealBranchLine.landmarkFeet(system: line.system, network: line.network, name: name, frame: frame)
                        .map(pointGround).min() ?? height
                    level = TrackRise.Level(span, at: foot + stood.line * RealLineAcquisition.metre)
                }
                // SHARED-STATION-LEVEL: laid beside the company's station, at
                // the height of its platforms there. SHARED-STATION-THROUGH: at
                // any station of the company's, laid beside it or not (Fukuoka's
                // two Hakatas, 150 m apart), and between the ends too.
                // Decision 867: a station in the real tunnel too, at the
                // company's platforms there wherever they are under the
                // ground's reach (in a tunnel as this one would be, or on the
                // ground in a game saved before); and one not in the real
                // tunnel's drawing (the Hakozaki Line's first 440 m, from
                // Nakasu-Kawabata) down at the company's underground platforms.
                let under = (height - RealLineAcquisition.sunkStation - 2 * RealWorldDemo.stationReach)...(height + RealWorldDemo.stationReach)
                let station = index == 0 ? junctionStation?.id ?? sameName(index) : sameName(index)
                // Decision 1272: not one at a landmark's guideway, which
                // stands as the landmark was built (Kokura's monorail, 10 m over
                // JR's platforms beside it).
                // Decision 1643: the TRA tunnel passes under the surface
                // circular light rail at Gushan and Science and Technology
                // Museum. Sharing a name must not pull it up to street level.
                let belowTram = line.isPingtungLine && (name == "鼓山" || name == "科工館")
                if stood == nil, storey == nil, !belowTram, !raised, let station, let there = sharedPlatformHeight(of: station),
                   (level.low...level.high).contains(there) || under.contains(there) {
                    level = TrackRise.Level(span, at: there)
                }
                level.staysUnder = sunk
                // Decision 875: one station, one level, on a viaduct too. At
                // the company's platforms up on a viaduct there: a station
                // on the line's own real viaduct (the Tung Chung Line's and
                // the Airport Express's at Tsing Yi, to the metre), and one
                // on none where the company has no platform on the ground
                // (the Blue Coast Line's at Binhai Shalun, at the Green
                // Mountain Line's 5 m over falling ground). Not one stood up
                // to clear them (decision 809), nor one in its real tunnel.
                // Decision 1301: a station explicitly declared on the ground
                // (Kyoto JR Kyoto Line beside the Tokaido Shinkansen's viaduct)
                // stays on the ground even when bought after the elevated line.
                if stood == nil, storey == nil, following?.contains(index) ?? true, !stoodUp, !sunk,
                   (RealTrackLevel.declared(line: line.id, station: name)?.level != .ground
                        || !RealTrackLevel.declaredLines(at: name).contains { RealTrackLevel.declared(line: $0, station: name)?.level == .elevated }),
                   let station,
                   let there = sharedPlatformHeight(of: station, onViaduct: true),
                   raised || sharedPlatformHeight(of: station) == nil {
                    level = TrackRise.Level(span, at: there)
                    followed.insert(index)
                }
                // Decision 1273: a storey over or under the ground at the
                // rule's height over the highest ground under the station's
                // lines' stations, whichever of them is bought first; one on
                // the ground as any station on the ground.
                // Level as far as where the lines it crosses cross it.
                if let storey, storey.level != .ground {
                    level = storey.levelTrack(span, along: path, ground: pointGround, fallback: height)
                    // Decision 1349: the outer track at Kyobashi crosses the
                    // Loop Line on the approach to the level platform span.
                    if line.id == "keihan:KH", name == "京橋" {
                        level = TrackRise.Level(level.range, at: level.low + Self.crossingMargin)
                    }
                    level.staysUnder = sunk
                    storeyLevels.append((level.range, level.low))
                }
                // SHALUN-ONE-ISLAND: at the node it leaves the track from.
                if index == 0, let joined {
                    // Hold the diamond level across both tracks at Daimotsu.
                    // The second track rejoins just past the crossing, with
                    // too little length to start its climb independently.
                    level = TrackRise.Level(at...(at + diamondReach), at: Double(joined.node.z))
                    followed.remove(index)
                }
                // Decision 1161: a switchback's tail level from its turnout to
                // its end, and so back to the turnout, at its station's height.
                if foldedStops[index] != nil, let fold = folds.first(where: { ($0.turnout...$0.tail).contains(at) }) {
                    level = TrackRise.Level(fold.turnout...fold.onward, from: level.low, to: level.high)
                }
                if stood != nil { landmarkLevels[levels.count] = regular }
                levels.append(level)
            }
            return nil
        }
        if let refused = levelStations() { return refused }
        @inline(never) func levelKnownCrossings() {
            // Decision 2459: over or under the lines it crosses between its
            // stations, as in reality, whichever is bought first.
            for hold in RealLineCrossingHold.all where hold.line == line.id && hold.beside.map({ isOwned($0) }) ?? true {
                levels.append(hold.level(along: path, ground: pointGround, frame: frame))
            }
        }
        levelKnownCrossings()
        // A double track's second track, for the trains toward the
        // terminal, on their left (Taiwan's trains keep left, and the
        // game's choose that track by keeping left, decision 202; decision
        // 564: on a metro or light rail, whose trains keep right, the
        // trains toward the junction take it, ``routePreferences(_:stops:keepingRight:)``): beside the
        // first from past the junction's station to short of the
        // terminal's, as the high-speed demo's up track (decision 281); the
        // trains toward the junction keep to the first. Each end station is
        // on the first alone, with its loops.
        let ramp = line.secondTrackRamp, gap = RealWorldDemo.shortestEdge
        var seconds: [(a: Double, b: Double, out: Double, back: Double)] = []
        @inline(never) func laySecondTrack() -> RealLineTried? {
            if double, let first = spans.first, let last = spans.last {
                // GRADE-CROSSING-SHALUN: a line joining another's track has its
                // second track from the station it leaves, beside the first.
                // SANYO-HAKATA-SHARED (decision 1032): from the end of the
                // track it runs on out of its first stop, out to its offset
                // along the lead it runs on there (``joinLead``: the first
                // track turns hard onto its drawing past it, and a ramp the
                // usual length crossed it), so a train coming in waits for the
                // platforms on its own track, clear of the one going out (from
                // past the lead, the trains of the two ways met head on on the
                // one track between all day).
                let fromEnd = joined?.stop == 0
                // Decision 1835: through the station and past it at an end both
                // tracks run into, onto the first there, or as far as the first
                // where it ends at the platforms (no ramp).
                let atFirst = scissorsAt[0], atLast = scissorsAt[runs.stops.count - 1]
                // Decision 2549: and past its fast track's turnout.
                let lead = quad == nil ? 0 : QuadExpressPair.lead(gap: gap)
                let a = atFirst.map { $0.join?.at ?? 0 } ?? (!leavesThrough && !fromEnd ? first.upperBound + gap + lead : first.lowerBound)
                let b = atLast.map { $0.join?.at ?? path.length } ?? (last.lowerBound - gap - lead)
                // Decision 1349: Kitahama is only 352 m from Yodoyabashi.
                // Its 144 m platform needs 16 m clear at either end. Beyond
                // the 200 m throat and 30 m gap, one 30 m edge fits before it.
                let out = atFirst.map { $0.join?.ramp ?? 0 } ?? (fromEnd ? RealLineAcquisition.joinLead : (line.id == "keihan:KH" ? gap : ramp))
                guard b - a > 2 * ramp + gap else {
                    return refused("The line is too short for its second track here.", "這條線太短，放不下第二條正線。")
                }
                // Decision 1835: where its double stretches begin and end between
                // two stations (``TrackSegmentSpec/End``), along the way.
                func place(_ end: TrackSegmentSpec.End) -> RealLineTrackProfile.Place? {
                    end.place.map { RealLineTrackProfile.Place(at: path.nearest(onMap(($0.latitude, $0.longitude))).along, isShort: end.isShort) }
                }
                let doublePlaces = (RealLineTrackProfile.of(line, among: trackProfiles)?.doubleEnds(alongEitherWay: runs.stops) ?? []).map { (starts: place($0.starts), ends: place($0.ends)) }
                // Decision 1360: a line of single and double stretches, its second
                // track along its run of double legs only, leaving and joining the
                // first past the stations its single legs begin at (the cuts).
                // Decision 1363: one stretch of it for each run (the Taitung
                // Line's four), each leaving and rejoining the first on its own.
                guard let laid = RealLineTrackProfile.secondTracks(legs: legs, spans: spans, laid: (a, b, out), gap: gap, ramp: ramp, places: doublePlaces) else {
                    return refused("This line's single and double track cannot be laid here yet.", "這條線的單線與雙線區間，這裡還鋪不出來。")
                }
                // Decision 1781: where a real throat-turnout depot leaves the
                // double track close past an end station whose real platform is
                // longer than the old 144 m (Hualien, Taitung), shorten only that
                // end's second-track merge ramp (still >= 30 m for the 5 m track
                // offset, gentler than a 6 m / 50 m passing loop) so the real
                // switch stands clear of the ramp on the parallel double track.
                let throatTurnoutAlongs: [Double] = depot ? midDepotSites.compactMap { site in
                    guard site.throatTurnout, let trace = site.traced, let root = trace.berths.first?.nodes.first else { return nil }
                    let point = onMap((trace.nodes[root].latitude, trace.nodes[root].longitude))
                    guard isInBounds(point.plan) else { return nil }
                    return path.nearest(point).along
                } : []
                var adjusted: [(a: Double, b: Double, out: Double, back: Double)] = []
                for stretch in laid {
                    var sOut = stretch.out
                    var sBack = atLast != nil && stretch.b == b ? atLast?.join?.ramp ?? 0 : ramp
                    for j in throatTurnoutAlongs {
                        if j > stretch.a + 2 * gap, j <= stretch.a + sOut + gap {
                            sOut = min(sOut, max(gap, j - stretch.a - gap - RealLineAcquisition.metre))
                        }
                        if j < stretch.b - 2 * gap, j >= stretch.b - sBack - gap {
                            sBack = min(sBack, max(gap, stretch.b - j - gap - RealLineAcquisition.metre))
                        }
                    }
                    guard stretch.b - stretch.a > sOut + sBack + gap else {
                        return refused("The line is too short for its second track here.", "這條線太短，放不下第二條正線。")
                    }
                    forced += [stretch.a, stretch.a + sOut, stretch.b - sBack, stretch.b]
                    adjusted.append((stretch.a, stretch.b, sOut, sBack))
                }
                seconds = adjusted
            }
            return nil
        }
        if let refused = laySecondTrack() { return refused }
        // The second track's first stretch: a line's only one, but on a
        // line of more than one run of double legs (decision 1363). A line
        // joining another's track, or running along another's corridor,
        // has its second track from there, as before.
        let second = seconds.first
        // Decision 1363: whether a stretch from `low` to `high` along the
        // way lies within one stretch of the second track, clear of its
        // ramps: where a crossover, a depot's wye or an island station's
        // ramps may stand (for a line of one stretch, as before).
        func withinSecond(_ low: Double, _ high: Double) -> Bool {
            seconds.contains { low > $0.a + $0.out + gap && high < $0.b - $0.back - gap }
        }
        // Decision 602: a fanned yard's second lead, beside the first from
        // the end station's outermost switch to where the real two join, on
        // the side the real second lies: from the switch itself, so that a
        // train out of the yard and one into it share no single track
        // there (laid a short edge further on, a train out on one lead and
        // one in from a loop met head on on that edge, the Neihu deadlock
        // of decision 602).
        var secondLeads: [(a: Double, b: Double, offset: Double)] = []
        @inline(never) func laySecondLeads() {
            for (stop, site, _) in depotEnds where stop == 0 || stop == runs.stops.count - 1 {
                guard let real = site.fan?.second, let first = spans.first, let last = spans.last else { continue }
                let joins = path.nearest(onMap(real.joins)).along
                let (a, b) = stop == 0 ? (joins, first.lowerBound) : (last.upperBound, joins)
                guard b - a > 2 * ramp + gap else { continue }
                let on = onMap(real.on), at = path.nearest(on).along
                let side: Double = (on - path.point(at: at)).dot(path.tangent(at: at).normal) >= 0 ? 1 : -1
                // Nodes every 30 m between its ramps, so that it follows the
                // first lead's bends (one edge across them cut over it).
                forced += [a, a + ramp, b - ramp, b] + Array(stride(from: a + ramp + 30 * RealLineAcquisition.metre, to: b - ramp, by: 30 * RealLineAcquisition.metre))
                secondLeads.append((a, b, side * HighSpeedDemo.trackOffset))
            }
        }
        laySecondLeads()
        // Decision 479: the depot's wye and crossovers, on the second
        // track's side of the line, clear of the stations and the second
        // track's ramps.
        // Decision 829: `onFirst` where the yard lies on the first track's
        // side of the line (Siu Ho Wan, north of the Tung Chung Line): the
        // wye leaves the first track, and the crossovers either side are
        // the other way round.
        var depotsAt: [(site: RealLineDepotSite, points: [WorldVector], j: Double, onFirst: Bool, marks: [Double])] = []
        var taken: [ClosedRange<Double>] = []
        @inline(never) func reserveThroatCrossovers() -> RealLineTried? {
            // Decision 1835: the crossover short of each end both tracks run
            // into, clear of the other stations.
            for (stop, throat) in scissorsAt.sorted(by: { $0.key < $1.key }) {
                let reach = (throat.scissors.lowerBound - gap)...(throat.scissors.upperBound + gap)
                guard reach.lowerBound > 0, reach.upperBound < path.length,
                      !spans.enumerated().contains(where: { $0.offset != stop && $0.element.overlaps(reach) }), !taken.contains(where: { $0.overlaps(reach) }) else {
                    return refused("A crossover does not fit here.", "這裡放不下渡線。")
                }
                taken.append(reach)
            }
            return nil
        }
        if let refused = reserveThroatCrossovers() { return refused }
        // Decision 748: round each island station between the ends, the
        // second track moved out to the island's width along the station's
        // stretch, over a ramp either side clear of the other stations and
        // of the second track's own ramps; where one does not fit, the
        // station keeps its two side platforms.
        var islands: [(a: Double, low: Double, high: Double, b: Double, out: Double, isSpread: Bool)] = []
        @inline(never) func spreadIslandStations() {
            if !seconds.isEmpty {
                for stop in Set(islandStations.compactMap { runs.stops.firstIndex(of: $0) }).sorted()
                where stop > 0 && stop < runs.stops.count - 1 {
                    let span = spans[stop]
                    let reach = (span.lowerBound - ramp - gap)...(span.upperBound + ramp + gap)
                    guard withinSecond(reach.lowerBound, reach.upperBound),
                          !spans.enumerated().contains(where: { $0.offset != stop && $0.element.overlaps(reach) }),
                          !taken.contains(where: { $0.overlaps(reach) }) else { continue }
                    forced += [span.lowerBound - ramp, span.upperBound + ramp]
                    islands.append((
                        span.lowerBound - ramp, span.lowerBound, span.upperBound, span.upperBound + ramp, RealLineAcquisition.islandSpacing - HighSpeedDemo.trackOffset, false
                    ))
                    taken.append(reach)
                }
            }
        }
        spreadIslandStations()
        // Decision 748: out to the island's width round an island station,
        // eased over its ramps as the second leads are.
        func islandOut(_ distance: Double) -> Double {
            for island in islands where distance > island.a && distance < island.b {
                let t = min(1, max(0, min((distance - island.a) / (island.low - island.a), (island.b - distance) / (island.b - island.high))))
                return island.out * t * t * (3 - 2 * t)
            }
            return 0
        }
        // Decision 2305: how fast it goes out there, on a spread's ramps,
        // which have nodes along them.
        func spreadSlope(_ distance: Double) -> Double {
            for island in islands where island.isSpread && distance > island.a && distance < island.b {
                let ramp = distance < island.low ? island.low - island.a : distance > island.high ? island.high - island.b : 0
                guard ramp != 0 else { return 0 }
                let t = (distance - (ramp > 0 ? island.a : island.b)) / ramp
                return island.out * 6 * t * (1 - t) / ramp
            }
            return 0
        }
        // Decision 2549: its fast trains' tracks, outside the two.
        let expressInto = quad == nil ? nil : loopSpans.filter { $0.stop == 0 && $0.offset > 0 }.max { $0.offset < $1.offset }.flatMap { first in
            loopSpans.filter { $0.stop == runs.stops.count - 1 && $0.offset < 0 }.min { $0.offset < $1.offset }.map { (first: first, last: $0) }
        }
        let express = quad.flatMap { quad in
            second.flatMap { second in
                expressInto.flatMap { ends in
                    QuadExpressPair(
                        quad, stops: runs.stops, spans: spans, second: (second.a, second.b), first: .init(at: ends.first.b, offset: ends.first.offset),
                        last: .init(at: ends.last.a, offset: ends.last.offset), gap: gap, ramp: ramp
                    )
                }
            }
        }
        if quad != nil, express == nil {
            return refused("The line is too short for its second track here.", "這條線太短，放不下第二條正線。")
        }
        // (A node the line has there already, but for the rounding, is that one.)
        forced = (express?.forced ?? []).reduce(into: forced) { nodes, at in
            if !nodes.contains(where: { abs($0 - at) < QuadExpressPair.sameNode }) { nodes.append(at) }
        }
        @inline(never) func spreadRoundTheOthersTrack() -> RealLineTried? {
            // Decision 2305: its second track on the far side of the other's two
            // either end of the stretch they share (``RealLineLane/Shared``).
            if !seconds.isEmpty, laysSharedTrack(of: line), let lane = lanes[line.id]?.first(where: { $0.shared != nil }), let shared = lane.shared,
               let from = runs.stops.firstIndex(of: shared.from), let to = runs.stops.firstIndex(of: shared.to), from < to,
               let drawn = drawnWayAndStops(of: lane.beside, frame: frame, railways: railways, traces: traces) {
                let metre = RealLineAcquisition.metre
                func place(_ short: Double, of stop: Int) -> Double { along[stop].along - short * metre }
                let closes = along[from].along + Double(platformLength) / 2 + RealLineAcquisition.runOn
                let spread = [
                    (a: place(shared.spreads.begins, of: from), low: place(shared.spreads.ends, of: from), high: closes, b: closes + shared.closes * metre),
                    (a: place(shared.opens.begins, of: to), low: place(shared.opens.ends, of: to), high: place(shared.returns.begins, of: to), b: place(shared.returns.ends, of: to)),
                ]
                let near = WorldPath.Near(drawn.way, reach: Self.laneReach)
                for (stretch, isUnder) in zip(spread, [true, false]) {
                    let reach = (stretch.a - gap)...(stretch.b + gap)
                    guard withinSecond(reach.lowerBound, reach.upperBound), !taken.contains(where: { $0.overlaps(reach) }),
                          !spans.enumerated().contains(where: { $0.offset != from && $0.element.overlaps(reach) }) else {
                        return refused("The line's stations do not fit here.", "這條線的車站放不下。")
                    }
                    // Nodes along its ramps, so that it keeps to them, far enough
                    // apart for a turnout between them; none so near the end of
                    // the bridge's deck that it takes the place of the deck's own
                    // there (``RealLineAcquisition/railDeckNodes(_:length:forced:keepOut:rise:)``),
                    // which the track is level from.
                    let deckEnds = carried.filter { $0.rail != nil }.flatMap { [$0.range.lowerBound, $0.range.upperBound] }
                    for (low, high) in [(stretch.a, stretch.low), (stretch.high, stretch.b)] {
                        let count = ((high - low) / (120 * metre)).rounded(.down)
                        forced += (0...Int(count)).map { low + (high - low) * Double($0) / count }.filter { node in
                            !spans[from].contains(node) && !deckEnds.contains { abs($0 - node) < RealWorldDemo.shortestEdge }
                        }
                    }
                    islands.append((stretch.a, stretch.low, stretch.high, stretch.b, 2 * RealLineAcquisition.islandSpacing, true))
                    // Where it crosses the other's: from where it is within a
                    // train of the one track to where it is clear of the second.
                    let crossing = stride(from: stretch.a, to: stretch.b, by: 5 * metre).filter { place in
                        let point = path.point(at: place) - path.tangent(at: place).normal * (HighSpeedDemo.trackOffset + islandOut(place))
                        guard isUnder ? place < spans[from].lowerBound : place > stretch.high, let on = near.nearest(point) else { return false }
                        let side = (point - drawn.way.point(at: on.along)).dot(drawn.way.tangent(at: on.along).normal)
                        return side < 5 * metre && side > -HighSpeedDemo.trackOffset - 5 * metre
                    }
                    guard let first = crossing.first, let last = crossing.last else { continue }
                    levels.append(
                        isUnder
                            ? TrackRise.Level(first...last, from: (shared.under - 2) * metre, to: shared.under * metre)
                            : TrackRise.Level(first...last, from: shared.over * metre, to: (shared.over + 2) * metre)
                    )
                }
            }
            return nil
        }
        if let refused = spreadRoundTheOthersTrack() { return refused }
        @inline(never) func placeDepotWyes() {
            if depot, !seconds.isEmpty {
                for site in midDepotSites where site.traced == nil {
                    let points = worldPoints(site)
                    let j = path.nearest(points[0]).along
                    let marks = RealLineDepotLayout.marks(at: j, ramp: site.rampLength)
                    let reach = marks[0]...marks[marks.count - 1]
                    // Decision 1119: or where the line passes the yard.
                    let sidedAt = site.sidedAtTheYard ? path.nearest(points[1]).along : j
                    let side = (points[1] - path.point(at: sidedAt)).dot(path.tangent(at: sidedAt).normal)
                    if side < 0 || site.mayLeaveTheFirstTrack,
                       let stretch = seconds.first(where: { reach.lowerBound > $0.a + ramp + gap && reach.upperBound < $0.b - ramp - gap }),
                       !spans.contains(where: { $0.overlaps(reach) }), !taken.contains(where: { $0.overlaps(reach) }) {
                        forced += marks
                        // Decision 1360: a node a train's length past the
                        // crossover toward the end the depot stables for, where
                        // a train waiting for that end's throat stops clear of
                        // the crossover (``RealLineDepotSite/standsClearOfItsCrossover``).
                        if site.standsClearOfItsCrossover, let end = site.stablesFor.flatMap({ runs.stops.firstIndex(of: $0) }) {
                            let clear = Double(platformLength) + RealWorldDemo.platformMargin + gap
                            let at = end == 0 ? marks[0] - clear : marks[marks.count - 1] + clear
                            if at > stretch.a + ramp + gap, at < stretch.b - ramp - gap, !spans.contains(where: { $0.contains(at) }) {
                                forced.append(at)
                            }
                        }
                        depotsAt.append((site, points, j, side >= 0, marks))
                        taken.append(reach)
                    }
                }
                // Decision 1714: a depot on its real tracks whose real lead
                // leaves the line on the second track's side: one turnout off
                // the second track where the real lead leaves it, between the
                // two crossovers a depot's wye stands between. Decision 1730:
                // on the first track's side of a double track too, off the
                // first track, the crossovers taking a train on the second
                // track over to the first before it and back after it, so the
                // lead never crosses the second track.
                for site in midDepotSites {
                    guard let trace = site.traced, let berth = trace.berths.first, let root = berth.nodes.first else { continue }
                    let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                    guard real.allSatisfy({ isInBounds($0.plan) }),
                          let bearing = RealLineDepotLayout.Traced.bearing(of: berth.nodes.map { real[$0] }, along: path) else { continue }
                    let j = path.nearest(real[root]).along
                    // Decision 2386: a crossover may stand in a station's throat
                    // among loops on the other side of the line from the lead.
                    let stations = spans.indices.map { stop in
                        RealLineDepotLayout.Throat(span: spans[stop], platforms: zones[stop], loops: loopSpans.filter { $0.stop == stop }.map { ($0.a, $0.b, $0.offset, $0.onSecond) })
                    }
                    guard let marks = RealLineDepotLayout.marks(at: j, ramp: site.rampLength, side: bearing.side, clearOf: stations, further: site.farCrossoverFurther * RealLineAcquisition.metre) else { continue }
                    let reach = marks[0]...marks[marks.count - 1]
                    guard seconds.contains(where: { reach.lowerBound > $0.a + ramp + gap && reach.upperBound < $0.b - ramp - gap }),
                          !taken.contains(where: { $0.overlaps(reach) }) else { continue }
                    forced += marks
                    depotsAt.append((site, worldPoints(site), j, bearing.side > 0, marks))
                    taken += site.farCrossoverFurther > 0 ? [marks[0]...j, marks[3]...marks[5]] : [reach]
                }
            }
        }
        placeDepotWyes()
        // Decision 1767: a depot on its real tracks whose real lead leaves
        // the double track at the throat of the end station it stables for
        // (``RealLineDepotSite/throatTurnout``): one turnout where the real
        // one stands, off the first track where the lead lies on its side
        // and off the second where it lies on that one, with no crossovers
        // either side: a train comes out of the station on the first track
        // and runs on along it, or takes the second track's ramp, to the
        // turnout. Where the real switch is not clear of the station, its
        // loops and the second track's ramps, the depot is not laid there.
        // Decision 1991: a crossover beside it where one fits, chosen below
        // (`throatCrossovers`).
        var throatAt: [(site: RealLineDepotSite, trace: RealLineDepotTrace, real: [WorldVector], j: Double, way: Double, onFirst: Bool)] = []
        @inline(never) func placeThroatTurnouts() {
            if depot, !seconds.isEmpty {
                for site in midDepotSites where site.throatTurnout && !depotsAt.contains(where: { $0.site.chinese == site.chinese }) {
                    guard let trace = site.traced, let berth = trace.berths.first, let root = berth.nodes.first else { continue }
                    let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                    guard real.allSatisfy({ isInBounds($0.plan) }),
                          let bearing = RealLineDepotLayout.Traced.bearing(of: berth.nodes.map { real[$0] }, along: path) else { continue }
                    let j = path.nearest(real[root]).along
                    let busy = spans + taken + loopSpans.map { $0.a...$0.b } + secondLeads.map { $0.a...$0.b }
                    guard seconds.contains(where: { j > $0.a + $0.out + gap && j < $0.b - $0.back - gap }),
                          !busy.contains(where: { $0.lowerBound - gap < j && j < $0.upperBound + gap }) else { continue }
                    forced.append(j)
                    taken.append((j - gap)...(j + gap))
                    throatAt.append((site, trace, real, j, bearing.way, bearing.side > 0))
                }
            }
        }
        placeThroatTurnouts()
        // Decision 1694: a depot laid on its real tracks, one turnout off
        // the line where the real lead leaves it; where a station, a loop,
        // the second track or another depot's turnouts stand there, the
        // shortest edge past them the way the lead leaves.
        var tracedAt: [(site: RealLineDepotSite, trace: RealLineDepotTrace, real: [WorldVector], j: Double)] = []
        @inline(never) func placeTracedDepots() {
            if depot {
                for site in midDepotSites where !depotsAt.contains(where: { $0.site.traced != nil && $0.site.chinese == site.chinese })
                    && !throatAt.contains(where: { $0.site.chinese == site.chinese }) {
                    guard let trace = site.traced else { continue }
                    let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                    guard real.allSatisfy({ isInBounds($0.plan) }), let berth = trace.berths.first, let root = berth.nodes.first,
                          let bearing = RealLineDepotLayout.Traced.bearing(of: berth.nodes.map { real[$0] }, along: path) else { continue }
                    let busy = spans + taken + loopSpans.map { $0.a...$0.b } + seconds.map { $0.a...$0.b } + secondLeads.map { $0.a...$0.b }
                    func blocked(_ at: Double) -> ClosedRange<Double>? { busy.first { $0.lowerBound - gap < at && at < $0.upperBound + gap } }
                    var j = path.nearest(real[root]).along
                    for _ in 0..<8 {
                        guard let block = blocked(j) else { break }
                        j = bearing.way > 0 ? block.upperBound + gap : block.lowerBound - gap
                    }
                    guard blocked(j) == nil, j > gap, j < path.length - gap else { continue }
                    forced.append(j)
                    taken.append((j - gap)...(j + gap))
                    tracedAt.append((site, trace, real, j))
                }
            }
        }
        placeTracedDepots()
        // Decision 556: a crossover either side of each station between
        // the ends a run starts or ends at, so a train turning back there
        // crosses to the other track: on the junction's side from the
        // second track to the first, on the terminal's from the first to
        // the second, each trailing for the trains running through.
        // Where one does not fit clear of the stations, the depots' wyes
        // and the second track's ramps, it is left out.
        var turnbacks: [(low: Double, high: Double, facing: Bool)] = []
        @inline(never) func placeTurnbacks() -> RealLineTried? {
            // Decision 2386: the Nankai Main Line's trains turn back at its ends;
            // its crossovers at Izumisano are the Airport Line's.
            if line.turnsBackBetween, !seconds.isEmpty, line.id != "nankai:NK" || !hasNoRoomForAirportLine(line, at: "泉佐野") {
                // Decision 1640: a train out of Shisizhang only reverses
                // for a start back towards Dapinglin. The other starts and
                // the outward workings continue on their own track.
                let turning = Set(runs.runs.filter {
                    !$0.positioning && (line.id != "trtc:Y" || $0.calls.last?.station == runs.stops.first)
                }.flatMap { run in
                    [run.calls[0].station, run.calls[run.calls.count - 1].station]
                } + line.othersTurnBackAt).compactMap { runs.stops.firstIndex(of: $0) }.filter { $0 > 0 && $0 < runs.stops.count - 1 }.sorted()
                let facingStops = Set(line.facingTurnbackStations.compactMap { runs.stops.firstIndex(of: $0) }), crossover = line.turnbackCrossover
                for stop in turning {
                    let span = spans[stop]
                    // Decision 652: on the next stop's side, facing the trains
                    // coming in.
                    let sides: [(low: Double, high: Double, facing: Bool)] = [
                        (span.lowerBound - 2 * gap - crossover, span.lowerBound - 2 * gap, false),
                        (span.upperBound + 2 * gap, span.upperBound + 2 * gap + crossover, facingStops.contains(stop))
                    ]
                    for (first, last, isFacing) in sides {
                        // Decision 2416: a whole edge past a depot's switch
                        // that others' crossovers may stand beside.
                        let past = depotsAt.first { $0.site.farCrossoverFurther > 0 && abs(first - $0.j) < gap }.map { $0.j + gap + 1 - first } ?? 0
                        let (low, high) = (first + past, last + past)
                        let reach = (low - gap)...(high + gap)
                        guard withinSecond(low, high),
                              !spans.contains(where: { $0.overlaps(reach) }), !taken.contains(where: { $0.overlaps(reach) }) else {
                            // Decision 654 (REVIEW-L15-5): the line's trains need
                            // a facing one (decision 652), so a line whose facing
                            // crossover does not fit is not laid, rather than laid
                            // without it: every purchase of it then turns red.
                            if isFacing {
                                return refused("A crossover does not fit here.", "這裡放不下渡線。")
                            }
                            continue
                        }
                        forced += [low, high]
                        turnbacks.append((low, high, isFacing))
                        taken.append(reach)
                    }
                }
            }
            return nil
        }
        if let refused = placeTurnbacks() { return refused }
        // Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT) & decision 1301:
        // at an end both tracks run on past (`throatStop` == 0 or last), the
        // track beside the first there (``throatTrack``), joining it past the
        // station's other side where the loop it stands for did
        // (``throatJoin``), and a crossover on the run-on between the first
        // track and that track.
        var throatTrack: (stop: Int, joins: Double, ramp: Double, crossover: (low: Double, high: Double))?
        @inline(never) func placeThroatTrack() -> RealLineTried? {
            if let throatStop, spans.indices.contains(throatStop), let throatJoin {
                let endSpan = spans[throatStop]
                let crossover: (low: Double, high: Double) = throatStop == 0
                    ? (low: endSpan.lowerBound - 2 * gap - ramp, high: endSpan.lowerBound - 2 * gap)
                    : (low: endSpan.upperBound + 2 * gap, high: endSpan.upperBound + 2 * gap + ramp)
                let reach = (crossover.low - gap)...(crossover.high + gap)
                guard crossover.low > gap, crossover.high < path.length - gap,
                      !spans.contains(where: { $0.overlaps(reach) }), !taken.contains(where: { $0.overlaps(reach) }) else {
                    return refused("A crossover does not fit here.", "這裡放不下渡線。")
                }
                let rampBoundary = throatStop == 0 ? throatJoin.at - throatJoin.ramp : throatJoin.at + throatJoin.ramp
                forced += [crossover.low, crossover.high, rampBoundary, throatJoin.at]
                // A node at each end of its platforms, as the loops beside
                // have: with the rejoin's nodes the first track's edge there
                // otherwise ran on past the platforms, and its cubic bowed
                // 0.7 m off the loops' line (KYUSHU-LOOPS-STRAIGHT).
                if zones.indices.contains(throatStop) {
                    let zone = zones[throatStop]
                    forced += [zone.lowerBound - RealWorldDemo.platformMargin, zone.upperBound + RealWorldDemo.platformMargin]
                }
                throatTrack = (throatStop, throatJoin.at, throatJoin.ramp, crossover)
                taken.append(reach)
            }
            return nil
        }
        if let refused = placeThroatTrack() { return refused }
        // Decision 1850: where each real depot's second real lead leaves the
        // line, past everything else that wants room there; a depot whose
        // second finds none is laid with its first lead only, as before.
        var secondTurnouts: [(depot: String, turnout: RealLineDepotLayout.SecondTurnout)] = []
        @inline(never) func placeSecondTurnouts() {
            for (site, j, onFirst) in depotsAt.map({ ($0.site, $0.j, $0.onFirst) }) + throatAt.map({ ($0.site, $0.j, $0.onFirst) }) + tracedAt.map({ ($0.site, $0.j, true) }) {
                guard laysSecondLeads, let trace = site.traced, trace.secondLead != nil else { continue }
                let busy = spans + taken + loopSpans.map { $0.a...$0.b } + secondLeads.map { $0.a...$0.b }
                guard let turnout = RealLineDepotLayout.secondTurnout(
                    of: trace, real: trace.nodes.map { onMap(($0.latitude, $0.longitude)) }, along: path, first: (j, onFirst), ramp: site.rampLength,
                    stations: spans, isDouble: { reach in seconds.contains { reach.lowerBound > $0.a + $0.out && reach.upperBound < $0.b - $0.back } },
                    isClear: { reach in reach.lowerBound > 0 && reach.upperBound < path.length && !busy.contains { $0.overlaps(reach) } }
                ) else { continue }
                forced += turnout.marks
                taken.append(turnout.reach)
                secondTurnouts.append((site.chinese, turnout))
            }
        }
        placeSecondTurnouts()
        // Decision 1991: a crossover beside each throat turnout, where one
        // fits past everything already chosen, for the trains whose own way
        // is the track the lead does not leave. A depot whose second lead is
        // laid has its way there over that one.
        var throatCrossovers: [RealLineDepotLayout.ThroatCrossover] = []
        @inline(never) func placeThroatCrossovers() {
            for (site, _, _, j, way, onFirst) in throatAt where !secondTurnouts.contains(where: { $0.depot == site.chinese }) {
                // The turnout's own room is the crossover's first edge.
                let own = (j - gap)...(j + gap)
                let busy = spans + taken.filter { $0 != own } + loopSpans.map { $0.a...$0.b } + secondLeads.map { $0.a...$0.b }
                guard let crossover = RealLineDepotLayout.throatCrossover(
                    at: j, way: way, onFirst: onFirst, ramp: site.rampLength,
                    isDouble: { withinSecond($0.lowerBound, $0.upperBound) },
                    isClear: { reach in !busy.contains { $0.overlaps(reach) } }
                ) else { continue }
                forced += crossover.marks
                taken.append(crossover.reach)
                throatCrossovers.append(crossover)
            }
        }
        placeThroatCrossovers()
        // Decision 1045: at each of its grades in turn, planned above the
        // sea (`taut`): a line within its bounds as straight as they let
        // it, rather than one that rises and falls with the ground; a
        // high-speed line's bounds from the ground's envelopes (`smooth`).
        // Each depot's turnouts held where the line was laid before, so
        // its lead still gets down to the yard (Siu Ho Wan, Fukuoka's,
        // and real-track throat-turnout depots such as Taitung and Hualien).
        let depotTurnouts = depotsAt.map { depot in
            (depot.marks[0] - gap)...(depot.marks[depot.marks.count - 1] + gap)
        } + throatAt.map { ($0.j - gap)...($0.j + gap) } + secondTurnouts.map(\.turnout.reach) + throatCrossovers.map(\.reach)
        // SHARED-CORRIDOR-AEL-WIRING (decision 1281): the stretch the
        // line runs on another line's track, that line the company's: a
        // node of its own track at each end, at the height of the other
        // line's track at the junction there.
        // Decision 2386: every such stretch, in the line's order.
        let corridors: [CorridorPlan] = second.map { second in
            // Decision 1363: a line of one stretch of second track only.
            // Decision 2386: one that leaves another's track at its first
            // station may run onto a third's further on (Nankai's Airport
            // Line, off the Main Line at Izumisano and onto JR's bridge).
            guard joined == nil || joined?.stop == 0 && Self.corridorSpecs(of: line.id).contains(where: \.joinsByTurnouts), folds.isEmpty, seconds.count == 1 else { return [] }
            let busy = taken + loopSpans.map { $0.a...$0.b } + secondLeads.map { $0.a...$0.b }
            return work.corridors(RealLineLayingWork.Corridor(
                line: line.id, shares: sharesCorridors, stops: runs.stops, way: path.points, spans: spans, busy: busy, second: [second.a, second.b], ramp: ramp
            )) {
                corridorPlans(
                    for: line, runs: runs, path: path, spans: spans, busy: busy,
                    second: (second.a, second.b), spread: islandOut, ramp: ramp, railways: railways, frame: frame, traces: traces
                )
            }
        } ?? []
        @inline(never) func forceCorridorNodes() {
            for corridor in corridors {
                forced += corridor.diverge != nil ? [corridor.from, corridor.to] : [corridor.from]
                levels.append(TrackRise.Level(corridor.from...corridor.from, at: Double(corridor.merge.height)))
                if let diverge = corridor.diverge {
                    levels.append(TrackRise.Level(corridor.to...corridor.to, at: Double(diverge.height)))
                    levels += corridor.under
                }
                loopSpans.removeAll { corridor.onHosts.contains($0.stop) }
            }
        }
        forceCorridorNodes()
        // Decision 1279 / 1301: one leaving the track beside the first at an
        // end both tracks run on past rejoins the first. Decision 1835: and
        // one leaving the second track at an end both tracks run into,
        // where that one comes onto the first past the station.
        func rejoinedBases(_ stop: Int, _ onSecond: Bool) -> (start: Double?, end: Double?) {
            guard onSecond else { return (nil, nil) }
            if stop == throatStop { return stop == 0 ? (nil, 0) : (0, nil) }
            return (scissorsAt[stop]?.startBase, scissorsAt[stop]?.endBase)
        }
        // Decision 1268: the line along each station's passing loops laid
        // over the loops' own ground and water as well as its own: a loop
        // is laid at the line's height there, so the line stands as high
        // over the water and the ground as its loop must (Tasakibashi's
        // loop over the Tsuboi River's water, held at a platform on the
        // ground, did not fit).
        let loopFootprints: [(minX: Double, maxX: Double, minY: Double, maxY: Double, reach: Double, points: [WorldVector])] = loopSpans.map { loop in
            let base = loop.onSecond ? -HighSpeedDemo.trackOffset : 0
            let (startBase, endBase) = rejoinedBases(loop.stop, loop.onSecond)
            let points = path.offset(from: loop.a, to: loop.b, by: loop.offset, ramp: loop.ramp, from: base, open: loop.open, endBase: endBase, startBase: startBase).points
            let reach = abs(base) + abs(loop.offset) + 8 * RealLineAcquisition.metre
            let xs = points.map(\.x), ys = points.map(\.y)
            return ((xs.min() ?? 0) - reach, (xs.max() ?? 0) + reach, (ys.min() ?? 0) - reach, (ys.max() ?? 0) + reach, reach, points)
        }
        func loopPoint(beside point: WorldVector) -> WorldVector? {
            var best: (point: WorldVector, away: Double)?
            for loop in loopFootprints where loop.minX <= point.x && point.x <= loop.maxX && loop.minY <= point.y && point.y <= loop.maxY {
                for candidate in loop.points {
                    let away = (candidate - point).length
                    if away <= loop.reach, away < best?.away ?? .infinity { best = (candidate, away) }
                }
            }
            return best?.point
        }
        func lineGround(_ point: WorldVector) -> Double {
            let own = ground(point)
            guard let beside = loopPoint(beside: point) else { return own }
            return max(own, pointGround(beside))
        }
        func lineWater(_ point: WorldVector) -> Bool {
            water(point) || (loopPoint(beside: point).map(pointWater) ?? false)
        }
        let wayGround = work.wayGround(of: path, on: read, beside: besideTrack, loops: loopFootprints.map { ($0.points, $0.reach) })
        func laidRise(
            levels: [TrackRise.Level], grades: [Double] = line.risingGrades, gentler: [(range: ClosedRange<Double>, share: Double)] = []
        ) -> (rise: TrackRise, grade: Double)? {
            let samples = TrackRise.samples(along: path, levels: levels)
            let (heights, wet) = wayGround.read(samples, along: path, ground: lineGround, water: lineWater)
            for grade in grades {
                if let rise = work.rise(TrackRise.Asked(
                    distances: samples, ground: heights, wet: wet, levels: levels, grade: grade, carried: carried, slack: line.stationSlack, sunk: true,
                    smooth: line.trainType == .highSpeed, taut: true, held: depotTurnouts,
                    gentler: gentler.map { TrackRise.Asked.Gentler(range: $0.range, share: $0.share) }
                )) { return (rise, grade) }
            }
            return nil
        }
        guard var (rise, laidGrade) = laidRise(levels: levels) else {
            return refused(
                "The track cannot climb along this line within the steepest grade.",
                "沿這條線的高低差超過遊戲的坡度上限，鋪不上去。"
            )
        }
        @inline(never) func holdClearOfCrossedTrack() -> RealLineTried? {
            if clearingTrack {
                var crossings = RealLineLaying.crossingLevels(
                    of: world.network, along: path, rise: rise, ground: grades(line) ? pointGround : nil, work: work
                )
                // Decision 1272: a guideway's clearance where it lies short of
                // GameCore's not widened by its stations' slack (the Kitakyushu
                // Monorail's over the Nippo Line north of Jono was laid 4 m
                // short of it, and GameCore refused the crossing); one it
                // clears already as before (at Kokura its station's own level,
                // 9.8 m over JR's track there, within the margin).
                if line.trainType?.trackSystem.isGuideway == true {
                    let margin = RealLineLaying.crossingMargin
                    for index in crossings.indices {
                        let level = crossings[index], height = rise.height(at: level.range.lowerBound)
                        crossings[index].firm = height < level.low - margin && level.low.isFinite || height > level.high + margin && level.high.isFinite
                    }
                    // A track the company has laid through a landmark's
                    // guideway station without that clearance (Fukuoka's
                    // Nippo Line, bought after the Kagoshima Line at JR's
                    // Kokura, 14.4 m up under the monorail's platforms): the
                    // station gives way, as any other station would stand.
                    for (index, regular) in landmarkLevels where crossings.contains(where: { $0.firm && levels[index].range.contains($0.range.lowerBound) }) {
                        levels[index] = regular
                    }
                }
                // Decision 1273: the track of another storey of a station,
                // under or over this line's storey there, is clear of it by
                // the rule (the track's crossing clearance, not the margin
                // more this keeps of a track between stations): the Midosuji
                // Line's viaduct 8 m under the Shinkansen's at Shin-Osaka.
                let margin = RealLineLaying.crossingMargin
                func isClearAlready(_ crossing: TrackRise.Level) -> Bool {
                    (joined != nil && crossing.range.lowerBound <= max(diamondReach, RealLineAcquisition.joinLead))
                        || corridors.contains { ($0.from...$0.to).contains(crossing.range.lowerBound) }
                        || storeyLevels.contains { $0.range.contains(crossing.range.lowerBound) && $0.height >= crossing.low - margin && $0.height <= crossing.high + margin }
                }
                crossings.removeAll(where: isClearAlready)
                guard !crossings.isEmpty,
                      var clear = laidRise(levels: levels + crossings) else {
                    return refused(
                        "The track cannot climb along this line within the steepest grade.",
                        "沿這條線的高低差超過遊戲的坡度上限，鋪不上去。"
                    )
                }
                // Decision 2386: an airport line over the other's all but along it
                // cannot stay as high as that one climbs beside it to the station
                // they share (JR's over Nankai's before Rinku Town): then only
                // over what of it lies under its two tracks.
                if line.partsFromItsDrawing, joined != nil,
                   crossings.contains(where: { clear.rise.height(at: $0.range.lowerBound) < $0.low - margin }) {
                    let under = RealLineLaying.crossingLevels(
                        of: world.network, along: path, rise: rise, right: RealLineLaying.crossingReach - HighSpeedDemo.trackOffset,
                        ground: grades(line) ? pointGround : nil, work: work
                    ).filter { !isClearAlready($0) }
                    if !under.isEmpty, let over = laidRise(levels: levels + under) { (crossings, clear) = (under, over) }
                }
                (rise, laidGrade) = clear
                levels += crossings
            }
            return nil
        }
        if let refused = holdClearOfCrossedTrack() { return refused }
        // Not cut close over the second track's ramps: an edge of the
        // first cut short in one would meet the second's whole ramp at the
        // joint with tangents of different lengths, and a train keeping
        // left (decision 202) would tell the two ways apart by their
        // rounding, not by the side they lead to (Danhai's Blue Coast Line
        // sent its trains back on the wrong track).
        // Decision 950: a node at each end of the real line's short
        // bridges, the edges between laid as bridges where they may be.
        // Decision 1781: on a mixed single/double line, keep short-bridge
        // nodes outside `GameWorld.followingGap` (400 m) on the single-track
        // approach to each double-track cut turnout. A plain-track node closer
        // than `followingGap` creates a short single-track block boundary where
        // an opposing train leaving the double track can enter the stub before
        // a following train on the single track clears the gap behind a leading
        // train entering the double track (Pingtung Line north of Nanzhou).
        let cutApproaches: [ClosedRange<Double>] = {
            guard !legs.isEmpty, !legs.allSatisfy({ $0 >= 2 }) || !shortOf.isEmpty, seconds.count == secondRuns.count else { return [] }
            let approach = Double(GameWorld.followingGap)
            var ranges: [ClosedRange<Double>] = []
            for (run, stretch) in zip(secondRuns, seconds) {
                if run.lowerBound > 0 || shortOf.contains(run.lowerBound) {
                    ranges.append(max(0, stretch.a - approach)...stretch.a)
                }
                if run.upperBound < runs.stops.count - 1 || shortOf.contains(run.upperBound) {
                    ranges.append(stretch.b...min(path.length, stretch.b + approach))
                }
            }
            return ranges
        }()
        func mainPlan(rise: TrackRise) -> (plan: RealWorldDemo.TrackPlan, shortBridges: [ClosedRange<Double>]) {
            let shortBridges = RealLineAcquisition.shortBridges(carried, length: path.length, forced: forced, keepOut: zones + cutApproaches, rise: rise)
            let ends = forced + shortBridges.flatMap { [$0.lowerBound, $0.upperBound] }
            // Decision 2162: and on a landmark's deck.
            let decks = RealLineAcquisition.railDeckNodes(carried, length: path.length, forced: ends, keepOut: zones, rise: rise)
            let plan = RealWorldDemo.TrackPlan(
                path, forced: ends + decks, avoiding: zones, close: loopSpans.map { $0.a...$0.b } + besideFolds,
                start: joined.map { ($0.node.plan, $0.way) }, rise: rise, structure: .automatic, folds: folds
            )
            return (plan, shortBridges)
        }
        // The second track beside `main`: its plan, the first's nodes it
        // stands beside, and the first's nodes it leaves and rejoins.
        // Decision 1363: of one of its stretches, `leavesThrough` only for
        // the first (a stretch after it always leaves the first track at a
        // turnout).
        func secondPlan(
            _ second: (a: Double, b: Double, out: Double, back: Double), leavesThrough: Bool, beside main: RealWorldDemo.TrackPlan
        ) -> (plan: RealWorldDemo.TrackPlan, beside: [Int], a: Int, b: Int)? {
            let node = { (distance: Double) in main.distances.firstIndex { abs($0 - distance) < 1 } }
            // Decision 1835: an end of its own, beside the first's, where
            // it has no ramp.
            let ownStart = leavesThrough || second.out == 0, ownEnd = second.back == 0
            guard let a = node(second.a), let inner = node(second.a + second.out), let outer = node(second.b - second.back), let b = node(second.b),
                  a < inner || second.out == 0, inner <= outer, outer < b || ownEnd
            else { return nil }
            // GRADE-CROSSING-SHALUN: from the first node on, its offset
            // all the way: its first node is the near platform track's end.
            let beside = (!ownStart ? [a] + Array(inner...outer) : Array(a...outer)) + (ownEnd ? [] : [b])
            let plan = RealWorldDemo.TrackPlan(
                beside: main, at: beside,
                offsets: beside.map { ($0 == a && !ownStart) || ($0 == b && !ownEnd) ? 0 : -HighSpeedDemo.trackOffset - islandOut(main.distances[$0]) },
                slopes: beside.map { -spreadSlope(main.distances[$0]) }, following: true
            )
            return (plan, beside, a, b)
        }
        // Decision 1363: every stretch's, in the line's order; `nil` where
        // one cannot be laid.
        func secondPlans(beside main: RealWorldDemo.TrackPlan) -> [(plan: RealWorldDemo.TrackPlan, beside: [Int], a: Int, b: Int)]? {
            let plans = seconds.enumerated().compactMap { index, second in
                secondPlan(second, leavesThrough: index == 0 && leavesThrough, beside: main)
            }
            return plans.count == seconds.count ? plans : nil
        }
        // TRACK-GRADE-CAP (decision 1045, later): the heights keep to the
        // grade along the path, but an edge is shorter than the path
        // between its nodes where it cuts across the drawing's corners, and
        // the second track's is on the inside of a bend (the Wenhu Line's
        // at Huzhou 8 % shorter, 26.9 ‰ on a 25 ‰ line; the Sanyo
        // Shinkansen's first edges out of Hakata, 17.5 ‰ on 15 ‰). Where
        // an edge of either is steeper than the grade the track was laid
        // at, the track is laid again at the same grade, gentler along that
        // stretch by as much as the edge is shorter (and by a unit for the
        // rounding of its nodes' heights), until none is; where that no
        // longer fits, as it was.
        /// Decision 2549: the track of its fast trains going up the way, or
        /// down it, outside the line's second track or `main`, and the
        /// nodes of `main` it is laid by.
        func expressPlan(up: Bool, beside main: RealWorldDemo.TrackPlan) -> (plan: RealWorldDemo.TrackPlan, beside: [Int])? {
            guard let express, let beside = express.beside(main.distances, up: up) else { return nil }
            let plan = RealWorldDemo.TrackPlan(
                beside: main, at: beside,
                offsets: beside.map { node in
                    guard node != (up ? beside.first : beside.last) else { return 0 }
                    let distance = main.distances[node], out = express.out(up: up, at: distance)
                    return up ? -HighSpeedDemo.trackOffset - islandOut(distance) - out : out
                },
                following: true
            )
            return (plan, beside)
        }
        var gentler: [(range: ClosedRange<Double>, share: Double)] = []
        var (main, shortBridges) = mainPlan(rise: rise)
        @inline(never) func relayGentler() {
            for _ in 0..<RealLineAcquisition.gradeRelays {
                let steep = RealLineAcquisition.steeperThan(laidGrade, main, work: work)
                    + (secondPlans(beside: main) ?? []).flatMap { RealLineAcquisition.steeperThan(laidGrade, $0.plan, work: work) }
                    + [true, false].compactMap { expressPlan(up: $0, beside: main) }.flatMap { RealLineAcquisition.steeperThan(laidGrade, $0.plan, work: work) }
                guard !steep.isEmpty, let again = laidRise(levels: levels, grades: [laidGrade], gentler: gentler + steep) else { break }
                gentler += steep
                rise = again.rise
                (main, shortBridges) = mainPlan(rise: rise)
            }
        }
        relayGentler()
        forced += shortBridges.flatMap { [$0.lowerBound, $0.upperBound] }
        var plans: [(plan: RealWorldDemo.TrackPlan, start: RealLineAcquisition.NodeAt?, end: RealLineAcquisition.NodeAt?, together: Bool)] = [
            (main, nil, nil, false),
        ]
        var platformsAt: [(stop: Int, piece: Int, zone: ClosedRange<Double>)] = zones.enumerated().filter { joined == nil || $0.offset > 0 }.map {
            ($0.offset, 0, $0.element)
        }
        var besideNodes: [Int] = []
        // Decision 1363: each stretch of the second track, its piece (the
        // first's piece 1, as every line's second track was, the others
        // right after it) and the first's nodes it stands beside.
        var secondPieces: [(piece: Int, beside: [Int])] = []
        @inline(never) func planSecondTrack() -> RealLineTried? {
            if !seconds.isEmpty {
                guard let laid = secondPlans(beside: main) else {
                    return refused("The line is too short for its second track here.", "這條線太短，放不下第二條正線。")
                }
                for (index, (plan, beside, a, b)) in laid.enumerated() {
                    let leaves = index == 0 && leavesThrough
                    plans.append((
                        plan, !leaves && seconds[index].out > 0 ? RealLineAcquisition.NodeAt(piece: 0, node: a) : nil,
                        seconds[index].back > 0 ? RealLineAcquisition.NodeAt(piece: 0, node: b) : nil, true
                    ))
                    secondPieces.append((plans.count - 1, beside))
                    // The second track's platforms of the stations of its run.
                    let run = secondRuns.indices.contains(index) ? secondRuns[index] : nil
                    platformsAt += zones.indices.filter { hasSecond($0) && (laid.count == 1 || run?.contains($0) == true) }.map { ($0, plans.count - 1, zones[$0]) }
                }
                besideNodes = secondPieces[0].beside
            }
            return nil
        }
        if let refused = planSecondTrack() { return refused }
        // Decision 1363: the second track's node beside the first's node
        // `node`, on whichever stretch stands beside it.
        func onSecond(_ node: Int) -> RealLineAcquisition.NodeAt? {
            for (piece, beside) in secondPieces {
                if let at = beside.firstIndex(of: node) { return RealLineAcquisition.NodeAt(piece: piece, node: at) }
            }
            return nil
        }
        // Decision 1363: the stretch of the second track the station at
        // `stop` stands beside.
        func secondStretch(atStop stop: Int) -> (piece: Int, beside: [Int])? {
            guard secondPieces.count > 1 else { return secondPieces.first }
            return secondRuns.firstIndex { $0.contains(stop) }.flatMap { secondPieces.indices.contains($0) ? secondPieces[$0] : nil }
        }
        @inline(never) func platformThroatEnds() -> RealLineTried? {
            // Decision 1835: the second track's platform at each end both
            // tracks run into.
            for stop in scissorsAt.keys.sorted() {
                guard let piece = secondStretch(atStop: stop)?.piece else {
                    return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
                }
                platformsAt.append((stop, piece, zones[stop]))
            }
            return nil
        }
        if let refused = platformThroatEnds() { return refused }
        // Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): at an end both
        // tracks run on past, the track beside the first where the second
        // runs, from the far end of its run-on (a second end there, for the
        // line that joins it) through the station, with a platform there,
        // Decision 1279 / 1301: the track beside the first at `throatStop`
        // (start end 0 or far end), joining the first over a ramp past the
        // station's other side (``throatTrack``); the loops on its side leave
        // it on the run-on's side and rejoin the first on the other.
        var throatPiece: Int?
        var throatNodes: [Int] = []
        @inline(never) func planThroatTrack() -> RealLineTried? {
            if let throatTrack {
                guard let join = main.distances.firstIndex(where: { abs($0 - throatTrack.joins) < 1 }) else {
                    return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
                }
                if throatTrack.stop == 0 {
                    guard join > 0 else {
                        return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
                    }
                    throatNodes = Array(0...join)
                    let offsets = throatNodes.map { index -> Double in
                        let t = min(1, max(0, (throatTrack.joins - main.distances[index]) / throatTrack.ramp))
                        return -HighSpeedDemo.trackOffset * t * t * (3 - 2 * t)
                    }
                    plans.append((
                        RealWorldDemo.TrackPlan(beside: main, at: throatNodes, offsets: offsets, following: true),
                        nil, RealLineAcquisition.NodeAt(piece: 0, node: join), true
                    ))
                } else {
                    guard join < main.nodes.count - 1 else {
                        return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
                    }
                    throatNodes = Array(join...(main.nodes.count - 1))
                    let offsets = throatNodes.map { index -> Double in
                        let t = min(1, max(0, (main.distances[index] - throatTrack.joins) / throatTrack.ramp))
                        return -HighSpeedDemo.trackOffset * t * t * (3 - 2 * t)
                    }
                    plans.append((
                        RealWorldDemo.TrackPlan(beside: main, at: throatNodes, offsets: offsets, following: true),
                        RealLineAcquisition.NodeAt(piece: 0, node: join), nil, true
                    ))
                }
                throatPiece = plans.count - 1
                platformsAt.append((throatTrack.stop, plans.count - 1, zones[throatTrack.stop]))
            }
            return nil
        }
        if let refused = planThroatTrack() { return refused }
        // Decision 950: the plans laid along their own path (the passing
        // loops), not along the line's.
        var offPath: Set<Int> = []
        var loopPieces: [(stop: Int, offset: Double, piece: Int, from: Double, zone: ClosedRange<Double>)] = []
        @inline(never) func planLoops() -> RealLineTried? {
            for loop in loopSpans {
                // Decision 1279 / 1301: a loop on the track beside the first at an
                // end both tracks run on past (``throatTrack``).
                let onThroat = throatTrack != nil && loop.stop == throatTrack?.stop && loop.onSecond && throatPiece != nil
                // Decision 1363: the stretch of the second track it leaves.
                let loopSecond = loop.onSecond ? secondStretch(atStop: loop.stop) : nil
                for offset in [loop.offset] {
                    // Decision 605: a loop beside the second track leaves and
                    // rejoins it, the second track's offset from the first.
                    let base = loop.onSecond ? -HighSpeedDemo.trackOffset : 0
                    // Decision 1279 / 1301: rejoining the first track, past the
                    // station from the end both tracks run on past.
                    let (startBase, endBase) = rejoinedBases(loop.stop, loop.onSecond)
                    let loopPath = path.offset(from: loop.a, to: loop.b, by: offset, ramp: loop.ramp, from: base, open: loop.open, endBase: endBase, startBase: startBase)
                    func shifted(_ node: (point: PlanPoint, direction: WorldVector)?, at distance: Double, by base: Double) -> (point: PlanPoint, direction: WorldVector)? {
                        guard let node, base != 0 else { return node }
                        return ((WorldVector(node.point) + path.tangent(at: distance).normal * base).plan, node.direction)
                    }
                    // Decision 1272: an open loop joins the line at one end only.
                    func joined(at distance: Double, end: Bool) -> (node: (point: PlanPoint, direction: WorldVector), at: Int)? {
                        let onFirst = (end && endBase != nil) || (!end && startBase != nil)
                        guard let node = shifted(main.node(at: distance), at: distance, by: onFirst ? 0 : base),
                              let index = main.distances.firstIndex(where: { abs($0 - distance) < 1 }),
                              let at = onFirst ? index : onThroat ? throatNodes.firstIndex(of: index) : loop.onSecond ? loopSecond?.beside.firstIndex(of: index) : index
                        else { return nil }
                        return (node, at)
                    }
                    let startJoin = loop.open < 0 ? nil : joined(at: loop.a, end: false), endJoin = loop.open > 0 ? nil : joined(at: loop.b, end: true)
                    guard let loopRise = TrackRise(
                        path: loopPath, ground: pointGround, water: pointWater,
                        levels: [TrackRise.Level(0...loopPath.length, at: Double(rise.node(at: loop.open < 0 ? loop.b : loop.a)))]
                    ), loop.open < 0 || startJoin != nil, loop.open > 0 || endJoin != nil
                    else {
                        return refused("A passing loop does not fit here.", "這裡放不下待避線。")
                    }
                    // The middle of the loop, flat for a platform as long as
                    // the line's: a metro's trains are longer than the demo's.
                    // Decision 1041: a street tram's stop its own 26 m, shorter
                    // than the demo's platform, which would cover the whole of
                    // its short loop and leave no room for a node at either
                    // ramp's end (the loop laid as one edge along the track).
                    let shortest = RealBranchLine.streetTramStop(system: line.system) != nil
                    let middle = loop.open == 0 ? loopPath.length / 2
                        : loop.open > 0 ? along[loop.stop].along - loop.a : loopPath.length - (loop.b - along[loop.stop].along)
                    let loopHalf = shortest ? halves[loop.stop] : max(halves[loop.stop], Double(RealWorldDemo.platformLength) / 2)
                    let shift = platformShift(at: loop.stop)
                    let zone = (middle + shift - loopHalf)...(middle + shift + loopHalf)
                    // The track it leaves: the first one, or a second beside it.
                    let itsPiece = onThroat ? throatPiece ?? 0 : loop.onSecond ? loopSecond?.piece ?? 1 : 0
                    offPath.insert(plans.count)
                    plans.append((
                        RealWorldDemo.TrackPlan(
                            loopPath, forced: [0, loopPath.length], avoiding: [zone], close: [0...loopPath.length],
                            start: startJoin?.node, end: endJoin?.node, rise: loopRise, structure: .automatic
                        ),
                        startJoin.map { RealLineAcquisition.NodeAt(piece: startBase != nil ? 0 : itsPiece, node: $0.at) },
                        endJoin.map { RealLineAcquisition.NodeAt(piece: endBase != nil ? 0 : itsPiece, node: $0.at) }, true
                    ))
                    platformsAt.append((loop.stop, plans.count - 1, zone))
                    loopPieces.append((loop.stop, loop.offset, plans.count - 1, loop.a, zone))
                }
            }
            return nil
        }
        if let refused = planLoops() { return refused }
        // Decision 2549: each fast track a piece of its own, off the first
        // track past one end and into the other's outermost loop, at the end
        // of its platform.
        var expressPieces: [Int: Bool] = [:], expressEnds: [Int: Int] = [:]
        @inline(never) func planExpressPair() -> RealLineTried? {
            guard let express, let expressInto else { return nil }
            for up in [false, true] {
                let into = up ? expressInto.last : expressInto.first
                guard let (plan, beside) = expressPlan(up: up, beside: main), let leaves = up ? beside.first : beside.last,
                      let loop = loopPieces.first(where: { $0.stop == into.stop && $0.offset == into.offset }),
                      let node = up ? plans[loop.piece].plan.distances.lastIndex(where: { $0 < loop.zone.lowerBound + 1 })
                        : plans[loop.piece].plan.distances.firstIndex(where: { $0 > loop.zone.upperBound - 1 })
                else {
                    return refused("The line is too short for its second track here.", "這條線太短，放不下第二條正線。")
                }
                let its = plans[loop.piece].plan
                let whole = RealWorldDemo.TrackPlan(plan, to: its.nodes[node], height: its.heights[node], distance: loop.from + its.distances[node], atEnd: up)
                let turnout = RealLineAcquisition.NodeAt(piece: 0, node: leaves), platform = RealLineAcquisition.NodeAt(piece: loop.piece, node: node)
                expressPieces[plans.count] = up
                expressEnds[into.stop] = loop.piece
                platformsAt += express.platformStops.map { ($0, plans.count, zones[$0]) }
                plans.append((whole, up ? turnout : platform, up ? platform : turnout, true))
            }
            return nil
        }
        if let refused = planExpressPair() { return refused }
        // Decision 479: the crossovers either side of the depot's wye, the
        // first before it to the first track, the second after it from
        // the first track, as the second track's ramps are laid.
        let mainNode = { (distance: Double) in main.distances.firstIndex { abs($0 - distance) < 1 } }
        var depotMarks: [[(main: Int, second: Int)]] = []
        // Decision 1363: the piece of the stretch of the second track each
        // depot's wye and crossovers stand beside (piece 1 on a line of one
        // stretch, as before).
        var depotSecondPieces: [Int] = []
        @inline(never) func planDepotTurnouts() {
            for (_, _, j, onFirst, places) in depotsAt {
                let found = mainNode(j).flatMap(onSecond)
                let beside = found.flatMap { at in secondPieces.first { $0.piece == at.piece } } ?? secondPieces.first
                let secondPiece = beside?.piece ?? 1
                let marks: [(main: Int, second: Int)] = places.compactMap { mark in
                    mainNode(mark).flatMap { node in beside?.beside.firstIndex(of: node).map { (main: node, second: $0) } }
                }
                depotMarks.append(marks)
                depotSecondPieces.append(secondPiece)
                if marks.count == 6 {
                    let depotMarks = marks
                    let offset = -HighSpeedDemo.trackOffset
                    let first = { (mark: Int) in RealLineAcquisition.NodeAt(piece: 0, node: depotMarks[mark].main) }
                    let second = { (mark: Int) in RealLineAcquisition.NodeAt(piece: secondPiece, node: depotMarks[mark].second) }
                    // Decision 829: to the track the wye leaves before it, and
                    // back from that track after it.
                    plans.append((
                        RealWorldDemo.TrackPlan(beside: main, at: [depotMarks[0].main, depotMarks[1].main], offsets: onFirst ? [offset, 0] : [0, offset]),
                        onFirst ? second(0) : first(0), onFirst ? first(1) : second(1), true
                    ))
                    plans.append((
                        RealWorldDemo.TrackPlan(beside: main, at: [depotMarks[4].main, depotMarks[5].main], offsets: onFirst ? [0, offset] : [offset, 0]),
                        onFirst ? first(4) : second(4), onFirst ? second(5) : first(5), true
                    ))
                }
            }
        }
        planDepotTurnouts()
        @inline(never) func planTurnbacks() {
            // Decision 556: the turn-back crossovers, each from the first track
            // nearer the junction to the second further from it. Decision 564:
            // where the trains keep right, the two tracks' ways are the other
            // way round, and so is each crossover: from the second track nearer
            // the junction to the first further from it, still trailing for
            // the trains running through and still taking a train turned back
            // onto the other way's track over to its own.
            // Decision 652: a facing one the other way round.
            for (low, high, facing) in turnbacks {
                // Decision 1363: both ends on one stretch of the second track.
                guard let a = mainNode(low), let b = mainNode(high), let secondA = onSecond(a), let secondB = onSecond(b), secondA.piece == secondB.piece
                else { continue }
                plans.append(line.keepsRight != facing ? (
                    RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: [-HighSpeedDemo.trackOffset, 0]),
                    secondA, RealLineAcquisition.NodeAt(piece: 0, node: b), true
                ) : (
                    RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: [0, -HighSpeedDemo.trackOffset]),
                    RealLineAcquisition.NodeAt(piece: 0, node: a), secondB, true
                ))
            }
        }
        planTurnbacks()
        @inline(never) func planThroatCrossovers() {
            // Decision 1991: the crossover beside each throat turnout.
            for crossover in throatCrossovers {
                guard let a = mainNode(crossover.low), let b = mainNode(crossover.high), let secondA = onSecond(a), let secondB = onSecond(b), secondA.piece == secondB.piece
                else { continue }
                plans.append(crossover.fromFirst ? (
                    RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: [0, -HighSpeedDemo.trackOffset]),
                    RealLineAcquisition.NodeAt(piece: 0, node: a), secondB, true
                ) : (
                    RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: [-HighSpeedDemo.trackOffset, 0]),
                    secondA, RealLineAcquisition.NodeAt(piece: 0, node: b), true
                ))
            }
        }
        planThroatCrossovers()
        @inline(never) func planThroatTrackCrossover() -> RealLineTried? {
            // Decision 1279 / 1301: the crossover on the run-on past an end both
            // tracks run on past: at stop 0 (Hakata) from `main(low)` to
            // `throat(high)` so northbound trains from 13–16 cross to the left-hand
            // outbound track; at the far end (Shin-Osaka) from `throat(low)` to
            // `main(high)` so westbound arrivals from Kyoto on `main` cross onto
            // `throat`'s platforms 22–25 while eastbound departures leave straight
            // out on `throat`.
            if let throatTrack, let throatPiece {
                if throatTrack.stop == 0 {
                    guard let a = mainNode(throatTrack.crossover.low), let b = mainNode(throatTrack.crossover.high), let beside = throatNodes.firstIndex(of: b)
                    else { return refused("A crossover does not fit here.", "這裡放不下渡線。") }
                    plans.append((
                        RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: [0, -HighSpeedDemo.trackOffset]),
                        RealLineAcquisition.NodeAt(piece: 0, node: a), RealLineAcquisition.NodeAt(piece: throatPiece, node: beside), true
                    ))
                } else {
                    guard let a = mainNode(throatTrack.crossover.low), let b = mainNode(throatTrack.crossover.high), let beside = throatNodes.firstIndex(of: a)
                    else { return refused("A crossover does not fit here.", "這裡放不下渡線。") }
                    plans.append((
                        RealWorldDemo.TrackPlan(beside: main, at: [a, b], offsets: [-HighSpeedDemo.trackOffset, 0]),
                        RealLineAcquisition.NodeAt(piece: throatPiece, node: beside), RealLineAcquisition.NodeAt(piece: 0, node: b), true
                    ))
                }
            }
            return nil
        }
        if let refused = planThroatTrackCrossover() { return refused }
        @inline(never) func planSecondLeads() {
            // Decision 602: the second leads, after the pieces others name by
            // their index.
            // Beside every node of the first between its switches, the offset
            // eased in and out over a ramp: the first lead bends there, and
            // one edge across a bend cut over it. Each switch's two edges span
            // the same stretch, so they leave along tangents of the same length
            // (decision 543).
            for lead in secondLeads {
                guard let a = mainNode(lead.a), let b = mainNode(lead.b), b > a + 1 else { continue }
                let beside = Array(a...b)
                let offsets = beside.map { index -> Double in
                    let distance = main.distances[index]
                    let t = min(1, max(0, min(distance - lead.a, lead.b - distance) / ramp))
                    return lead.offset * t * t * (3 - 2 * t)
                }
                plans.append((
                    RealWorldDemo.TrackPlan(beside: main, at: beside, offsets: offsets, following: true),
                    RealLineAcquisition.NodeAt(piece: 0, node: a), RealLineAcquisition.NodeAt(piece: 0, node: b), true
                ))
            }
        }
        planSecondLeads()
        var pieces = plans.enumerated().map { number, entry in
            let plan = entry.plan
            let nodes = plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) }
            let ground = plan.curves.indices.flatMap { index -> [PlanPoint] in
                let surveyed = work.groundCover(from: nodes[index], to: nodes[index + 1], curve: plan.curves[index])
                return [nodes[index].plan, nodes[index + 1].plan] + surveyed
            }
            var piece = RealLineAcquisition.Piece(
                nodes: nodes, start: entry.start, end: entry.end, curves: plan.curves, distances: plan.distances, structure: plan.structure,
                together: entry.together, ground: ground
            )
            if let up = expressPieces[number] { (piece.lane, piece.up) = (.express, up) }
            if !offPath.contains(number) {
                piece.structures = RealLineAcquisition.shortBridgeStructures(
                    nodes: nodes, curves: plan.curves, distances: plan.distances, bridges: shortBridges, structure: plan.structure, in: read.world
                )
            }
            return piece
        }
        @inline(never) func layThroatCrossovers() -> RealLineTried? {
            // Decision 1835: the scissors crossover short of each end both
            // tracks run into.
            for (_, throat) in scissorsAt.sorted(by: { $0.key < $1.key }) {
                let range = throat.scissors
                guard let low = mainNode(range.lowerBound), let high = mainNode(range.upperBound), let secondLow = onSecond(low), let secondHigh = onSecond(high),
                      secondLow.piece == secondHigh.piece else {
                    return refused("A crossover does not fit here.", "這裡放不下渡線。")
                }
                func corner(_ at: RealLineAcquisition.NodeAt) -> RealLineTerminalThroat.Corner {
                    RealLineTerminalThroat.Corner(at: at, position: pieces[at.piece].nodes[at.node], way: plans[at.piece].plan.nodes[at.node].direction.unit)
                }
                pieces += RealLineTerminalThroat.diagonals(
                    first: (corner(RealLineAcquisition.NodeAt(piece: 0, node: low)), corner(RealLineAcquisition.NodeAt(piece: 0, node: high))),
                    second: (corner(secondLow), corner(secondHigh)), distances: (range.lowerBound, range.upperBound), structure: pieces[0].structure
                )
            }
            return nil
        }
        if let refused = layThroatCrossovers() { return refused }
        @inline(never) func checkFolds() -> RealLineTried? {
            // Decision 1161: the main track's folds, by its nodes.
            if !folds.isEmpty {
                let laidFolds = folds.compactMap { fold -> RealLineAcquisition.Piece.Fold? in
                    guard let turnout = mainNode(fold.turnout), let tail = mainNode(fold.tail), mainNode(fold.onward) == tail + 1 else { return nil }
                    return RealLineAcquisition.Piece.Fold(edge: tail, turnout: turnout)
                }
                guard laidFolds.count == folds.count else {
                    return refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
                }
                pieces[0].folds = laidFolds
            }
            return nil
        }
        if let refused = checkFolds() { return refused }
        @inline(never) func joinPieces() -> RealLineTried? {
            // SHALUN-ONE-ISLAND: its first node the one it leaves the track
            // from, to the unit.
            if let joined, var first = pieces.first {
                var nodes = [joined.node] + first.nodes.dropFirst()
                // GRADE-CROSSING-SHALUN: its node where it crosses the other
                // line's track, on that track, to the unit.
                var crossings: [Int]?
                if let crossing, let index = first.distances.firstIndex(where: { abs($0 - crossing.along) < 1 }), index > 0, index < nodes.count - 1 {
                    nodes[index] = crossing.at
                    crossings = [index]
                }
                first = RealLineAcquisition.Piece(
                    nodes: nodes, start: first.start, end: first.end, curves: first.curves, distances: first.distances,
                    structure: first.structure, together: first.together, ground: first.ground, startsOnTrack: throughSplit == nil ? true : nil
                )
                // Decision 1255: its first node splits the other line's near
                // track there, a turnout.
                first.crossings = throughSplit == nil ? crossings : [0]
                first.structures = pieces[0].structures
                pieces[0] = first
                // GRADE-CROSSING-SHALUN: its second track from the near
                // platform track's end, to the unit, along its way there.
                if let secondCrosses, let across = joined.inbound {
                    let across = (at: across, way: throughSplitSecondWay ?? joined.way)
                    // Decision 1255: the second track of a line leaving to the
                    // right, from the platform track across the station
                    // straight over the near one's way on, on a diamond, to
                    // the first of its own nodes it reaches so, and on as laid.
                    guard second != nil, pieces.count > 1, plans[1].start == nil,
                          let laid = Self.crossingFromAcross(pieces[1], from: across, over: secondCrosses, in: world) else {
                        return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                    }
                    pieces[1] = laid.piece
                    // Decision 2386: a stretch of another line's track further on
                    // (the Kansai Airport Line on Nankai's bridge) finds its nodes
                    // where they now are, after the three the diamond put first.
                    besideNodes = [-1, -1, -1] + besideNodes.dropFirst(laid.kept)
                    if throughSplit == nil {
                        pieces[1].startsOnTrack = true
                        pieces[1].crossings = [1]
                    }
                    for index in pieces.indices {
                        func moved(_ at: RealLineAcquisition.NodeAt?) -> RealLineAcquisition.NodeAt?? {
                            guard let at, at.piece == 1 else { return .some(at) }
                            if at.node == 0 { return .some(at) }
                            guard at.node >= laid.kept else { return nil }
                            return .some(RealLineAcquisition.NodeAt(piece: 1, node: at.node - laid.kept + 3))
                        }
                        guard let start = moved(pieces[index].start), let end = moved(pieces[index].end) else {
                            return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                        }
                        if start != pieces[index].start || end != pieces[index].end {
                            pieces[index] = pieces[index].with(start: start, end: end)
                        }
                    }
                } else if second != nil, pieces.count > 1, plans[1].start == nil, let inbound = joined.inbound, let next = pieces[1].nodes.dropFirst().first,
                   case .cubic(_, let c2)? = pieces[1].curves.first {
                    let piece = pieces[1], start = WorldVector(inbound.plan)
                    let handle = (WorldVector(next.plan) - start).length / 3
                    let curve = TrackCurve.cubic((start + joined.way * handle).plan, c2)
                    let surveyed = TrackGeometry(from: inbound, to: next, curve: curve).map(NetworkBuilding.groundCover(of:)) ?? []
                    var replaced = RealLineAcquisition.Piece(
                        nodes: [inbound] + piece.nodes.dropFirst(), start: nil, end: piece.end, curves: [curve] + piece.curves.dropFirst(),
                        distances: piece.distances, structure: piece.structure, together: piece.together,
                        ground: [inbound.plan, next.plan] + surveyed + piece.ground, startsOnTrack: true
                    )
                    replaced.crossings = piece.crossings
                    replaced.structures = piece.structures
                    pieces[1] = replaced
                }
            }
            return nil
        }
        if let refused = joinPieces() { return refused }
        // Decision 1850: a real depot's second lead's turnout on the tracks
        // as laid, and the company's other tracks its leads may cross.
        func secondTrack(_ site: RealLineDepotSite) -> RealLineDepotLayout.SecondTrack? {
            secondTurnouts.first { $0.depot == site.chinese }?.turnout.track { along, onFirst in
                guard let node = mainNode(along), let at = onFirst ? RealLineAcquisition.NodeAt(piece: 0, node: node) : onSecond(node) else { return nil }
                let plan = at.piece == 0 ? main : plans[at.piece].plan
                return (at, WorldVector(plan.nodes[at.node].point), plan.heights[at.node], plan.nodes[at.node].direction.unit)
            }
        }
        func otherTracks(round real: [WorldVector]) -> RealLineDepotLayout.OtherTracks {
            RealLineDepotLayout.OtherTracks(of: world.network, round: real, besides: Set(world.trackLeft(by: line.id)))
        }
        var depotsLaid: [(stop: Int?, depot: RealLineAcquisition.Depot)] = []
        // Decision 556: where along the line each depot beside it stands.
        var depotAlong: [Int: Double] = [:]
        // Decision 1030: which end's overnight trains each depot beside
        // the line stables (``RealLineDepotSite/stablesFor``).
        var depotStablesFor: [Int: String] = [:]
        @inline(never) func layDepots() {
            for (((site, points, j, onFirst, _), marks), secondPiece) in zip(zip(depotsAt, depotMarks), depotSecondPieces) {
                // Decision 1714: on its real tracks, off the second track;
                // decision 1730, off the first where its lead is on that side.
                if let trace = site.traced {
                    guard marks.count == 6 else { continue }
                    let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                    let off = onFirst ? main : plans[secondPiece].plan, at = onFirst ? marks[2].main : marks[2].second
                    let lineHeights = main
                    guard let laid = RealLineDepotLayout.lay(
                        site, traced: trace, real: real, along: path, at: j,
                        from: (
                            RealLineAcquisition.NodeAt(piece: onFirst ? 0 : secondPiece, node: at), WorldVector(off.nodes[at].point), off.heights[at],
                            off.nodes[at].direction.unit
                        ),
                        lineHeight: { along in
                            guard let next = lineHeights.distances.firstIndex(where: { $0 > along }), next > 0 else {
                                return Double(lineHeights.heights[along <= 0 ? 0 : lineHeights.heights.count - 1])
                            }
                            let a = lineHeights.distances[next - 1], b = lineHeights.distances[next]
                            return Double(lineHeights.heights[next - 1]) + Double(lineHeights.heights[next] - lineHeights.heights[next - 1]) * (along - a) / (b - a)
                        },
                        grade: line.depotLeadGrade, first: pieces.count,
                        length: site.sidingCars.map { RealBranchLine.platformLength(cars: $0, of: line.trainType, real: realCarLengths) } ?? platformLength,
                        tandem: site.tandem, second: secondTrack(site), others: otherTracks(round: real), ground: ground, in: language
                    ) else { continue }
                    pieces += laid.pieces
                    depotAlong[depotsLaid.count] = j
                    depotStablesFor[depotsLaid.count] = site.stablesFor
                    depotsLaid.append((nil, laid.depot))
                    continue
                }
                guard let laid = RealLineDepotLayout.lay(
                    site, points: points, along: path, at: j, second: plans[onFirst ? 0 : secondPiece].plan, onFirst: onFirst, secondPiece: secondPiece,
                    marks: marks, first: pieces.count,
                    // Decision 1279: or as long as its own sidings are.
                    length: site.sidingCars.map { RealBranchLine.platformLength(cars: $0, of: line.trainType, real: realCarLengths) } ?? platformLength,
                    lineGrade: line.rulingGrade, ground: ground, water: water, in: language
                ) else { continue }
                pieces += laid.pieces
                depotAlong[depotsLaid.count] = j
                depotStablesFor[depotsLaid.count] = site.stablesFor
                depotsLaid.append((nil, laid.depot))
            }
        }
        layDepots()
        @inline(never) func layThroatDepots() {
            // Decision 1767: at an end station's throat, off the track on the
            // lead's side.
            for (site, trace, real, j, _, onFirst) in throatAt {
                guard let node = mainNode(j) else { continue }
                let off: RealLineAcquisition.NodeAt
                if onFirst {
                    off = RealLineAcquisition.NodeAt(piece: 0, node: node)
                } else {
                    guard let second = onSecond(node) else { continue }
                    off = second
                }
                let plan = off.piece == 0 ? main : plans[off.piece].plan
                func lineHeight(_ along: Double) -> Double {
                    guard let next = main.distances.firstIndex(where: { $0 > along }), next > 0 else {
                        return Double(main.heights[along <= 0 ? 0 : main.heights.count - 1])
                    }
                    let a = main.distances[next - 1], b = main.distances[next]
                    return Double(main.heights[next - 1]) + Double(main.heights[next] - main.heights[next - 1]) * (along - a) / (b - a)
                }
                guard let laid = RealLineDepotLayout.lay(
                    site, traced: trace, real: real, along: path, at: j,
                    from: (off, WorldVector(plan.nodes[off.node].point), plan.heights[off.node], plan.nodes[off.node].direction.unit),
                    lineHeight: lineHeight, grade: line.depotLeadGrade, first: pieces.count,
                    length: site.sidingCars.map { RealBranchLine.platformLength(cars: $0, of: line.trainType, real: realCarLengths) } ?? platformLength,
                    tandem: site.tandem, second: secondTrack(site), others: otherTracks(round: real), ground: ground, in: language
                ) else { continue }
                pieces += laid.pieces
                depotAlong[depotsLaid.count] = j
                depotStablesFor[depotsLaid.count] = site.stablesFor
                depotsLaid.append((nil, laid.depot))
            }
        }
        layThroatDepots()
        @inline(never) func layTracedDepots() {
            // Decision 1694: a depot on its real tracks, off the first track.
            for (site, trace, real, j) in tracedAt {
                guard let node = mainNode(j) else { continue }
                func lineHeight(_ along: Double) -> Double {
                    guard let next = main.distances.firstIndex(where: { $0 > along }), next > 0 else {
                        return Double(main.heights[along <= 0 ? 0 : main.heights.count - 1])
                    }
                    let a = main.distances[next - 1], b = main.distances[next]
                    return Double(main.heights[next - 1]) + Double(main.heights[next] - main.heights[next - 1]) * (along - a) / (b - a)
                }
                guard let laid = RealLineDepotLayout.lay(
                    site, traced: trace, real: real, along: path, at: j,
                    from: (RealLineAcquisition.NodeAt(piece: 0, node: node), WorldVector(main.nodes[node].point), main.heights[node], main.nodes[node].direction.unit),
                    lineHeight: lineHeight, grade: line.depotLeadGrade, first: pieces.count,
                    length: site.sidingCars.map { RealBranchLine.platformLength(cars: $0, of: line.trainType, real: realCarLengths) } ?? platformLength,
                    tandem: site.tandem, second: secondTrack(site), others: otherTracks(round: real), ground: ground, in: language
                ) else { continue }
                pieces += laid.pieces
                depotAlong[depotsLaid.count] = j
                depotStablesFor[depotsLaid.count] = site.stablesFor
                depotsLaid.append((nil, laid.depot))
            }
        }
        layTracedDepots()
        @inline(never) func layEndDepots() -> RealLineTried? {
            // Decision 489: a depot past an end, its lead on from the main
            // track's end there; decision 535, one past each end.
            for (end, site, points) in depotEnds where end == 0 || end == runs.stops.count - 1 {
                let last = end == 0 ? 0 : main.nodes.count - 1
                let way = end == 0 ? path.tangent(at: 0).reversed : path.tangent(at: path.length)
                // Decision 1700: on its real tracks, on from the line's end.
                if let trace = site.traced {
                    let real = trace.nodes.map { onMap(($0.latitude, $0.longitude)) }
                    let height = Double(main.heights[last])
                    guard let laid = RealLineDepotLayout.lay(
                        site, traced: trace, real: real, along: path, at: end == 0 ? 0 : path.length,
                        from: (RealLineAcquisition.NodeAt(piece: 0, node: last), WorldVector(main.nodes[last].point), main.heights[last], way),
                        lineHeight: { _ in height }, grade: line.depotLeadGrade, first: pieces.count,
                        length: site.sidingCars.map { RealBranchLine.platformLength(cars: $0, of: line.trainType, real: realCarLengths) } ?? platformLength,
                        beyond: true, tandem: site.tandem, others: otherTracks(round: real), ground: ground, in: language
                    ) else {
                        return refused("The line's depot does not fit here.", "這條線的機廠放不下。")
                    }
                    pieces += laid.pieces
                    depotsLaid.append((end, laid.depot))
                    continue
                }
                guard let laid = RealLineDepotLayout.lay(
                    site, beyond: (RealLineAcquisition.NodeAt(piece: 0, node: last), WorldVector(main.nodes[last].point), main.heights[last], way),
                    shed: (points[1] + points[2]) * 0.5, first: pieces.count, length: platformLength, ground: ground, water: water, in: language
                ) else {
                    return refused("The line's depot does not fit here.", "這條線的機廠放不下。")
                }
                pieces += laid.pieces
                depotsLaid.append((end, laid.depot))
            }
            return nil
        }
        if let refused = layEndDepots() { return refused }
        @inline(never) func layCorridors() -> RealLineTried? {
            // SHARED-CORRIDOR-AEL-WIRING (decision 1281): its two tracks not
            // built along the stretch it runs on the other line's, and a
            // double junction onto that line's two at each end of it.
            for corridor in corridors {
                func refusedToJoin() -> RealLineTried {
                    refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                }
                // The way a piece's track runs at one of its nodes, going up
                // the line: as its edge into it ends, or its edge out starts.
                func way(of piece: RealLineAcquisition.Piece, at node: Int, into: Bool) -> WorldVector {
                    let here = WorldVector(piece.nodes[node].plan), other = WorldVector(piece.nodes[into ? node - 1 : node + 1].plan)
                    let along = into ? here - other : other - here
                    guard case .cubic(let first, let last) = piece.curves[into ? node - 1 : node] else { return along.unit }
                    let handle = into ? here - WorldVector(last) : WorldVector(first) - here
                    return handle.length > 1 ? handle.unit : along.unit
                }
                func ends(_ node: Int, _ secondNode: Int, into: Bool) -> (
                    first: (at: WorldCoordinate, way: WorldVector, node: RealLineAcquisition.NodeAt),
                    second: (at: WorldCoordinate, way: WorldVector, node: RealLineAcquisition.NodeAt)
                ) {
                    let firstWay = way(of: pieces[0], at: node, into: into), secondWay = way(of: pieces[1], at: secondNode, into: into)
                    return (
                        (pieces[0].nodes[node], into ? firstWay : firstWay.reversed, RealLineAcquisition.NodeAt(piece: 0, node: node)),
                        (pieces[1].nodes[secondNode], into ? secondWay : secondWay.reversed, RealLineAcquisition.NodeAt(piece: 1, node: secondNode))
                    )
                }
                func truncated(_ piece: RealLineAcquisition.Piece, through lastNode: Int, dropEnd: Bool) -> RealLineAcquisition.Piece {
                    let nodes = Array(piece.nodes.prefix(lastNode + 1))
                    let curves = Array(piece.curves.prefix(lastNode))
                    let distances = Array(piece.distances.prefix(lastNode + 1))
                    let ground = curves.indices.flatMap { index -> [PlanPoint] in
                        let surveyed = work.groundCover(from: nodes[index], to: nodes[index + 1], curve: curves[index])
                        return [nodes[index].plan, nodes[index + 1].plan] + surveyed
                    }
                    var cut = RealLineAcquisition.Piece(
                        nodes: nodes, start: piece.start, end: dropEnd ? nil : piece.end, curves: curves, distances: distances,
                        structure: piece.structure, together: piece.together, ground: ground, startsOnTrack: piece.startsOnTrack
                    )
                    cut.crossings = piece.crossings?.filter { $0 <= lastNode }
                    cut.structures = piece.structures.map { Array($0.prefix(lastNode)) }
                    cut.mountain = piece.mountain
                    cut.folds = piece.folds
                    // Decision 2386: with the stretches before it.
                    cut.gaps = piece.gaps ?? []
                    return cut
                }
                guard let firstSpec = corridor.chain.first, let lastSpec = corridor.chain.last,
                      let firstTracks = corridor.tracks.first, let lastTracks = corridor.tracks.last else { return refusedToJoin() }
                // The line's platforms at the stops on the hosts' are not laid.
                platformsAt.removeAll { corridor.onHosts.contains($0.stop) }
                if corridor.diverge != nil {
                    guard pieces.count > 1, let a = mainNode(corridor.from), let b = mainNode(corridor.to), a > 0, a < b, b < pieces[0].nodes.count - 1,
                          let secondA = besideNodes.firstIndex(of: a), let secondB = besideNodes.firstIndex(of: b), secondA > 0, secondB < pieces[1].nodes.count - 1,
                          !platformsAt.contains(where: { $0.piece < 2 && $0.zone.overlaps(corridor.from...corridor.to) }),
                          !pieces.dropFirst(2).contains(where: { piece in
                              [piece.start, piece.end].compactMap(\.self).contains {
                                  $0.piece == 0 && $0.node >= a && $0.node <= b || $0.piece == 1 && $0.node >= secondA && $0.node <= secondB
                              }
                          })
                    else { return refusedToJoin() }
                    var joining: [RealLineAcquisition.Piece] = []
                    for (node, secondNode, into) in [(a, secondA, true), (b, secondB, false)] {
                        let ends = ends(node, secondNode, into: into)
                        let first = WorldVector(ends.first.at.plan), second = WorldVector(ends.second.at.plan)
                        guard let junction = Self.corridorJunction(
                                  of: into ? firstSpec : lastSpec, merging: into, first: first, second: second, way: ends.first.way, secondWay: ends.second.way,
                                  tracks: into ? firstTracks : lastTracks
                              ),
                              junction.nearIsFirst == corridor.merge.nearIsFirst,
                              let laid = Self.corridorPieces(junction, first: ends.first, second: ends.second, like: pieces[0]) else { return refusedToJoin() }
                        joining += laid
                    }
                    pieces[0].gaps = (pieces[0].gaps ?? []) + [RealLineAcquisition.Piece.Gap(from: a, to: b)]
                    pieces[1].gaps = (pieces[1].gaps ?? []) + [RealLineAcquisition.Piece.Gap(from: secondA, to: secondB)]
                    pieces += joining
                } else {
                    let endStop = runs.stops.count - 1
                    guard pieces.count > 1, let a = mainNode(corridor.from), a > 0, a < pieces[0].nodes.count - 1,
                          let secondA = besideNodes.firstIndex(of: a), secondA > 0, secondA < pieces[1].nodes.count - 1,
                          corridor.from < zones[endStop].lowerBound,
                          !platformsAt.contains(where: { $0.piece < 2 && $0.zone.overlaps(corridor.from...corridor.to) }),
                          !pieces.dropFirst(2).contains(where: { piece in
                              [piece.start, piece.end].compactMap(\.self).contains {
                                  $0.piece == 0 && $0.node >= a || $0.piece == 1 && $0.node >= secondA
                              }
                          })
                    else { return refusedToJoin() }
                    let ends = ends(a, secondA, into: true)
                    guard let junction = Self.corridorJunction(
                        of: firstSpec, merging: true, first: WorldVector(ends.first.at.plan), second: WorldVector(ends.second.at.plan), way: ends.first.way,
                        secondWay: ends.second.way, tracks: firstTracks
                    ), junction.nearIsFirst == corridor.merge.nearIsFirst,
                          let laid = Self.corridorPieces(junction, first: ends.first, second: ends.second, like: pieces[0]) else { return refusedToJoin() }
                    pieces[0] = truncated(pieces[0], through: a, dropEnd: false)
                    pieces[1] = truncated(pieces[1], through: secondA, dropEnd: true)
                    pieces += laid
                }
            }
            return nil
        }
        if let refused = layCorridors() { return refused }

        // Decision 1115: a stop whose 64 m cell is water (a stop at the end
        // of a bridge, Senbabashi's on the Kumamoto tram over the Tsuboi
        // River, which the map's anchor moving put in a wet cell) has its
        // station at the nearest dry point along the line, at most 48 m
        // off; its platforms stay where they are.
        func dryStop(_ middle: Double) -> PlanPoint {
            let at = path.point(at: middle)
            guard mapped, wet(at) else { return at.plan }
            for step in 1...6 {
                for side in [-1.0, 1.0] {
                    let moved = min(max(middle + side * Double(step) * 8 * RealLineAcquisition.metre, 0), path.length)
                    if !wet(path.point(at: moved)) { return path.point(at: moved).plan }
                }
            }
            // Decision 1349: Keihan's tunnels also run along the river.
            // If the entire stretch is wet, look across it for the station
            // entrance within the same 48 m, leaving the platforms in place.
            if line.system == "keihan" {
                let normal = path.tangent(at: middle).normal
                for step in 1...6 {
                    for side in [-1.0, 1.0] {
                        let bank = at + normal * (side * Double(step) * 8 * RealLineAcquisition.metre)
                        if !wet(bank) { return bank.plan }
                    }
                }
            }
            return at.plan
        }
        var stops = runs.stops.enumerated().map { index, name in
            let at = dryStop(along[index].along)
            let real = railways.stations.first { $0.id == "\(line.system)|\(name)" }
            // Decision 1153: a signal station is always the line's own.
            let signal = line.zigzags?.signals.contains(name) == true
            return RealLineAcquisition.Stop(
                name: real?.name(in: language) ?? name, at: at, existing: signal ? nil : index == 0 ? junctionStation?.id : sameName(index),
                demand: newStationDemand(at: at), signal: signal ? true : nil
            )
        }
        if corridors.contains(where: { $0.onHosts.contains { stops[$0].existing == nil } }) {
            return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
        }
        // SHALUN-ONE-ISLAND: the other line's stations before, the
        // company's, where its trains call on that line's track.
        var stopsBefore = 0
        @inline(never) func addStopsBeforeTheJoin() -> RealLineTried? {
            if let joined {
                guard let station = world.station(id: joined.station) else {
                    return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                }
                var before: [RealLineAcquisition.Stop] = []
                for name in joined.full.stops.prefix(joined.stop) {
                    let real = railways.stations.first { $0.id == "\(line.system)|\(name)" }
                    let names = Set([name, real?.name(in: language)].compactMap { $0 })
                    let point = realPoint(of: name, system: line.system, railways: railways, frame: frame)
                    guard let point, let existing = worldStations
                        .filter({ !$0.isDepot && names.contains($0.name) && (WorldVector($0.location) - point).length <= RealLineAcquisition.junctionReach })
                        .min(by: { (WorldVector($0.location) - point).length < (WorldVector($1.location) - point).length })
                    else {
                        return refused("The line cannot join the track it runs on here.", "這條線在這裡接不上它要行駛的軌道。")
                    }
                    before.append(RealLineAcquisition.Stop(name: existing.name, at: existing.location, existing: existing.id, demand: newStationDemand(at: existing.location)))
                }
                stops[0] = RealLineAcquisition.Stop(name: station.name, at: station.location, existing: station.id, demand: stops[0].demand)
                stops = before + stops
                stopsBefore = before.count
            }
            return nil
        }
        if let refused = addStopsBeforeTheJoin() { return refused }
        let platforms = platformsAt.map {
            RealLineAcquisition.Platform(
                stop: stopsBefore + $0.stop, at: RealLineAcquisition.PieceAt(piece: $0.piece, distance: $0.zone.lowerBound),
                length: stopLengths[$0.stop]
            )
        }

        // The trains where the real ones stand at midnight, one to a track,
        // each facing up the line but at the terminal. Decision 400: a light
        // rail's train an end has no track for stands at a station between,
        // on the track toward the end nearer it, facing it.
        // Decision 479: those the real timetable leaves at a station
        // between the ends stand in the depot, while it has room; decision
        // 489, those it leaves at the end the depot stands past.
        var starts: [RealLineAcquisition.Start] = []
        // Decision 1740: a tandem depot's sidings a train to each slot,
        // every siding's far end first (``RealLineAcquisition/Depot/berths(train:)``).
        let trainLength = Int64(max(0, cars - 1)) * Train.carPitch(of: line.trainType, real: realCarLengths)
        var depotRooms = depotsLaid.map { $0.depot.berths(train: trainLength) }
        let lastStop = runs.stops.count - 1
        // SHALUN-ONE-ISLAND: where the real ones stand at a station of the
        // line it joins, at that line's platforms there no train stands
        // at, facing along the line; the rest on its own track.
        var standingOnTrack: [String: Int] = [:]
        @inline(never) func standTrainsOnTheOthersTrack() {
            if let joined {
                for (name, overnight) in joined.full.overnight.sorted(by: { $0.key < $1.key }) {
                    guard let index = joined.full.stops.firstIndex(of: name), index < joined.stop, let station = stops[index].existing,
                          let next = index + 1 < stops.count ? stops[index + 1].existing.flatMap({ world.station(id: $0) }) : nil,
                          let here = world.station(id: station) else { continue }
                    let taken = Set(world.trains.compactMap { train -> TrackEdgeID? in
                        if case .onEdge(let traversal, _)? = train.position { return traversal.edge }
                        return nil
                    })
                    let platforms = fromDaimotsu
                        ? Self.amagasakiTurnbacks(in: world, at: station) : world.network.platforms(of: station)
                    let free = platforms
                        .filter { !taken.contains($0.edge) && $0.end - $0.start >= platformLength }
                        .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
                    for platform in free.prefix(overnight) {
                        guard let geometry = world.trackGeometry(of: platform.edge) else { continue }
                        let direction = geometry.location(at: (platform.start + platform.end) / 2).direction
                        let way = WorldVector(next.location) - WorldVector(here.location)
                        let along = Double(direction.dx) * way.x + Double(direction.dy) * way.y
                        var start = RealLineAcquisition.Start(name: "", at: RealLineAcquisition.PieceAt(piece: 0, distance: 0), forward: along > 0)
                        start.onPlatform = platform
                        starts.append(start)
                        standingOnTrack[name, default: 0] += 1
                    }
                }
            }
        }
        standTrainsOnTheOthersTrack()
        // SANYO-HAKATA-SHARED (decision 1032): those the real timetable
        // leaves at the first stop, where it joins the other line's track,
        // at that line's platforms its trains take there
        // (``RealLineLaying/platformsAtJoinedEnd(station:line:in:)``),
        // facing toward its next stop. Decision 1301: when the joining line
        // itself brings a depot stabling that first stop (Tokaido Shinkansen's
        // Torikai Depot stabling Shin-Osaka), keep those platforms clear and
        // stable the sets in that depot below instead.
        let joinedFirstStabledInOwnDepot = joined?.stop == 0 && (runs.stops.first.map { name in
            depotsLaid.indices.contains { depotStablesFor[$0] == name }
        } ?? false)
        // Saidaiji is near Nara. Stage as many morning departures as
        // fit on Kintetsu's tracks at Osaka-Namba, the rest at the yard.
        let stagesAtNamba = line.id == "kintetsu:A" && joinedFirstStabledInOwnDepot
        @inline(never) func standTrainsAtTheJoin() -> RealLineTried? {
            if let joined, joined.stop == 0, !joinedFirstStabledInOwnDepot || stagesAtNamba,
               let name = runs.stops.first, let overnight = joined.full.overnight[name], overnight > 0,
               let other = line.after.flatMap({ world.acquisition(of: $0)?.line }) {
                let taken = Set(world.trains.compactMap { train -> TrackEdgeID? in
                    if case .onEdge(let traversal, _)? = train.position { return traversal.edge }
                    return nil
                })
                let free = Self.platformsAtJoinedEnd(station: joined.station, line: other, in: world)
                    .filter { !taken.contains($0.edge) && $0.end - $0.start >= platformLength }
                guard free.count >= (stagesAtNamba ? 1 : overnight) else {
                    return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                }
                let next = WorldVector(stops[1].at)
                for platform in free.prefix(overnight) {
                    guard let geometry = world.trackGeometry(of: platform.edge) else { continue }
                    let location = geometry.location(at: (platform.start + platform.end) / 2)
                    let way = next - WorldVector(location.position.plan)
                    let along = Double(location.direction.dx) * way.x + Double(location.direction.dy) * way.y
                    var start = RealLineAcquisition.Start(name: "", at: RealLineAcquisition.PieceAt(piece: 0, distance: 0), forward: along > 0)
                    start.onPlatform = platform
                    starts.append(start)
                    standingOnTrack[name, default: 0] += 1
                }
            }
            return nil
        }
        if let refused = standTrainsAtTheJoin() { return refused }
        let onOwnTrack: [String: Int]? = joined.map { joined in
            // Decision 1301: Tokaido Shinkansen joining at Shin-Osaka with its
            // own Torikai Depot stables Shin-Osaka and Kyoto sets directly in
            // Torikai Depot and Maibara sets at Maibara.
            if joinedFirstStabledInOwnDepot {
                return joined.full.overnight.merging(standingOnTrack) { total, staged in total - staged }
            }
            // Decision 1255 (KUMAMOTO-TRAM-THROUGH): a depot past its far
            // end (Kumamoto's Line B, Kami-Kumamoto's) holds that end's
            // trains as well as its tracks, so they stand there, as the
            // real ones do, not one at each stop before it. The other
            // lines that join a track (Danhai's, Fukuoka's, the Sanyo
            // Shinkansen) have no such depot and stand as they did.
            var tracks = runs.tracks
            let held = depotsLaid.indices.filter { depotsLaid[$0].stop == lastStop }.reduce(0) { $0 + depotRooms[$1].count }
            if held > 0, let last = runs.stops.last { tracks[last] = (tracks[last] ?? 1) + held }
            return Self.overnightOnOwnTrack(joined.full, stops: runs.stops, tracks: tracks, elsewhere: standingOnTrack.values.reduce(0, +))
        }
        // Decision 1640: keep each end's places until that end has been
        // served. Sanduo sorts before Siaogang, but the south depot's
        // thirteen places are all needed by Siaogang's trains.
        let demand = onOwnTrack ?? runs.overnight
        var reserved = depotStablesFor.mapValues { demand[$0] ?? 0 }
        @inline(never) func standTrainsOvernight() -> RealLineTried? {
            for (name, overnight) in demand.sorted(by: { $0.key < $1.key }) {
                guard let stop = runs.stops.firstIndex(of: name) else { continue }
                var count = overnight
                // The depot past this end, or, on a line with none past an
                // end, the one beside the line for a station between.
                // Decision 556: the nearest beside the line first, then the
                // next nearest while the station has trains left. Decision
                // 1030: at an end, the one beside the line that stables its
                // trains. Decision 1093: a line with both an end depot and
                // depots beside the line (the Yilan Line) stables intermediate
                // overnight trains in its nearest depot beside the line.
                let rooms: [Int] = {
                    if stop > 0 && stop < lastStop {
                        return depotsLaid.indices.filter { depotsLaid[$0].stop == nil }
                            .sorted { abs((depotAlong[$0] ?? 0) - along[stop].along) < abs((depotAlong[$1] ?? 0) - along[stop].along) }
                    }
                    let atEnd = depotsLaid.indices.filter { depotsLaid[$0].stop == stop }
                    if !atEnd.isEmpty { return atEnd }
                    // Decision 1806: an endpoint with no `beyond` depot of its own
                    // uses any beside-the-line depots that stable for it (nearest
                    // first, overflowing onto station platforms if needed) even
                    // when the opposite endpoint has a `beyond` depot (e.g. THSR
                    // Nangang `beyond` + Zuoying/Yanchao `stablesFor`).
                    return depotsLaid.indices.filter { depotStablesFor[$0] == name }
                        .sorted { abs((depotAlong[$0] ?? 0) - along[stop].along) < abs((depotAlong[$1] ?? 0) - along[stop].along) }
                }()
                for room in rooms {
                    if depotStablesFor[room] == name { reserved[room] = 0 }
                    while count > 0, depotRooms[room].count > (reserved[room] ?? 0) {
                        let berth = depotRooms[room].removeFirst()
                        var start = RealLineAcquisition.Start(name: "", at: berth.at, forward: true)
                        start.slot = berth.slot
                        starts.append(start)
                        count -= 1
                    }
                }
                if count == 0 { continue }
                if let host = corridors.compactMap({ $0.host(ofStop: stop, named: name) }).first {
                    guard let station = stops[stop].existing, let hostTrack = world.acquisition(of: host)?.track.map(Set.init),
                          lastStop > 0 else {
                        return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                    }
                    let taken = Set(world.trains.compactMap { train -> TrackEdgeID? in
                        if case .onEdge(let traversal, _)? = train.position { return traversal.edge }
                        return nil
                    }).union(starts.compactMap(\.onPlatform?.edge))
                    let free = world.network.platforms(of: station)
                        .filter { hostTrack.contains($0.edge) && !taken.contains($0.edge) && $0.end - $0.start >= platformLength }
                        .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
                    guard free.count >= count else {
                        return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                    }
                    let way = WorldVector(stops[max(stop - 1, 0)].at) - WorldVector(stops[stop].at)
                    for platform in free.prefix(count) {
                        guard let geometry = world.trackGeometry(of: platform.edge) else {
                            return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                        }
                        let direction = geometry.location(at: (platform.start + platform.end) / 2).direction
                        let along = Double(direction.dx) * way.x + Double(direction.dy) * way.y
                        var start = RealLineAcquisition.Start(name: "", at: RealLineAcquisition.PieceAt(piece: 0, distance: 0), forward: along > 0)
                        start.onPlatform = platform
                        starts.append(start)
                    }
                    continue
                }
                var tracks = platformsAt.filter { $0.stop == stop && expressPieces[$0.piece] == nil && expressEnds[stop] != $0.piece }
                var forward = stop < lastStop
                if hasSecond(stop) {
                    forward = 2 * stop > lastStop || line.startsTowardItsLastStop(from: name)
                    // Facing up the line, on the second track; decision 564,
                    // on the first where the trains keep right.
                    tracks = forward != line.keepsRight ? tracks.filter { $0.piece != 0 } + tracks.filter { $0.piece == 0 } : tracks
                }
                guard count <= tracks.count else {
                    return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                }
                for track in tracks.prefix(count) {
                    starts.append(RealLineAcquisition.Start(
                        name: "", at: RealLineAcquisition.PieceAt(piece: track.piece, distance: track.zone.lowerBound), forward: forward
                    ))
                }
            }
            return nil
        }
        if let refused = standTrainsOvernight() { return refused }
        @inline(never) func standExpressesOvernight() -> RealLineTried? {
            // Decision 2549: one to a fast track's platform, facing the way
            // that track's trains run, and, at an end, to the one it runs
            // into, facing the line.
            for (name, counts) in runs.expressOvernight.sorted(by: { $0.key < $1.key }) {
                for (up, count) in zip([true, false], counts) where count > 0 {
                    guard count == 1, let track = platformsAt.first(where: {
                        runs.stops[$0.stop] == name && (expressPieces[$0.piece] == up || expressEnds[$0.stop] == $0.piece)
                    }) else {
                        return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                    }
                    starts.append(RealLineAcquisition.Start(name: "", at: RealLineAcquisition.PieceAt(piece: track.piece, distance: track.zone.lowerBound), forward: up))
                }
            }
            return nil
        }
        if let refused = standExpressesOvernight() { return refused }
        let lineName = line.name(in: language)
        @inline(never) func nameTrains() {
            // Decision 1740: a tandem siding's trains placed from its points
            // on, the slot nearest them first: under traffic control a train
            // just placed holds its track to the far end until it is told
            // where to stop, so one placed behind another would be refused.
            let inTandem = starts.indices.filter { starts[$0].slot != nil }
            for (index, start) in zip(inTandem, inTandem.map { starts[$0] }.enumerated().sorted {
                ($0.element.slot ?? 0, -$0.offset) > ($1.element.slot ?? 0, -$1.offset)
            }.map(\.element)) {
                starts[index] = start
            }
            starts = starts.enumerated().map { number, start in
                var named = RealLineAcquisition.Start(name: RealWorldDemo.trainName(line: lineName, number: number + 1, in: language), at: start.at, forward: start.forward)
                named.onPlatform = start.onPlatform
                named.slot = start.slot
                return named
            }
        }
        nameTrains()
        @inline(never) func lineRuns() -> [LineRun] {
            // Decision 479: with the depot, its own empty runs take the
            // trains in and out, not the real timetable's positioning runs.
            // Decision 489: a depot past an end takes in and sends out only
            // that end's; the runs taking the other end's trains back there
            // for the night stay.
            // KAGOSHIMA-REALISTIC-2: a line that keeps those taking trains
            // away from its ends (``RealBranchLine/keepsRunsAwayFromItsEnds``).
            // Decision 605: an express run passes the stations it does not
            // stop at.
            // SHALUN-ONE-ISLAND: the whole line's runs, its empty ones too:
            // a day's runs take as many trains into each end as out of it,
            // so the trains standing at the far end instead of the other
            // line's platforms stand there again each night.
            return joined.map { joined in
                joined.full.runs.filter {
                    !stagesAtNamba || !($0.positioning || $0.train == "回送")
                }.map { $0.lineRun(stops: joined.full.stops) }
            } ?? runs.runs.filter {
                depotsLaid.isEmpty || !depotEnds.isEmpty || !($0.positioning || $0.train == "回送")
                    // Decision 1643: keep the timed transfers that clear the two
                    // termini and Chaozhou. The depot replaces only the rest.
                    || line.isPingtungLine && $0.kind == "調度回送"
                    || line.keepsRunsAwayFromItsEnds && [runs.stops.first, runs.stops.last].contains($0.calls.first?.station)
            }.map { run in
                run.lineRun(stops: runs.stops)
            }
        }
        let lineRuns = lineRuns()
        @inline(never) func dailyRiders() -> Int64 {
            return (line.paysForFirstStop ? runs.stops[...] : runs.stops.dropFirst()).reduce(Int64(0)) { total, name in
                guard line.zigzags?.signals.contains(name) != true,
                      let real = railways.stations.first(where: { $0.id == "\(line.system)|\(name)" }) else { return total }
                return total + Int64(railways.ridership?.riders(of: real, data: railways.stationData) ?? 0)
            }
        }
        let riders = dailyRiders()
        @inline(never) func lineColor() -> LineColor? {
            // KS-OLD-SAVE-SOUTH: Kumamoto to Shin-Minamata, which the map's
            // lines no longer hold, in the Kyushu Shinkansen's red.
            let network = line.id == RealBranchLine.kyushuShinkansenToShinMinamata ? "KS" : line.network
            return railways.lines.first { line.isUrban ? $0.lineKey == "\(line.system)|\(network)" : $0.system.id == RealBranchLine.tra && $0.name.hasPrefix(line.chinese) }
                .flatMap { LineColor(rgb: Int($0.palette.color.red) << 16 | Int($0.palette.color.green) << 8 | Int($0.palette.color.blue)) }
        }
        let color = lineColor()
        // Decision 1066 (SHINKANSEN-THROUGH): when the Sanyo Shinkansen joins
        // the Kyushu Shinkansen at Hakata, also plan Mizuho and Sakura through
        // trains running Kumamoto–Hakata–Kokura.
        // Decision 1301: when the Tokaido Shinkansen (`tokaidoshinkansen:TK`)
        // joins the Sanyo Shinkansen (`sanyoshinkansen:SYK`) at Shin-Osaka,
        // plan Nozomi/Hikari through trains running Shin-Kobe–Shin-Osaka–Kyoto
        // using Torikai Depot's remaining spare sidings.
        let throughService: RealLineAcquisition.ThroughService? = {
            guard let joined, joined.stop == 0, let other = line.after else { return nil }
            if line.network == "SY", line.system == "sanyoshinkansen", let kokura = runs.stops.firstIndex(of: "小倉") {
                // Decision 1120: Kokura found by name, the line's end on the old
                // map and a station between on the line to Shin-Iwakuni.
                // The through set stands past Kokura's first two tracks: the
                // line's own overnight berths on the old map, its two main tracks
                // on the line to Shin-Iwakuni, where none of its sets stands.
                let kokuraUsed = max((onOwnTrack ?? runs.overnight)["小倉"] ?? 0, 2)
                let kokuraTracks = platformsAt.filter { $0.stop == kokura }.map { (piece: $0.piece, zone: $0.zone) }
                return ShinkansenThroughRuns.plan(
                    kyushuRealLine: other, kokuraPlatforms: kokuraTracks, kokuraUsedCount: kokuraUsed, language: language, in: world
                )
            }
            if line.network == "TK", line.system == "tokaidoshinkansen", runs.stops.firstIndex(of: "京都") == 1 {
                let spareTorikai = (depotRooms.first ?? []).map(\.at)
                return KansaiShinkansenThroughRuns.plan(
                    sanyoRealLine: other, torikaiSpareBerths: spareTorikai, language: language, in: world
                )
            }
            return nil
        }()
        // Decision 1835: nothing but turnouts in a throat both tracks run
        // into.
        if !scissorsAt.isEmpty {
            pieces = RealLineTerminalThroat.pruned(pieces, mains: [0] + secondPieces.map(\.piece), in: scissorsAt.values.map(\.throat))
        }
        func acquisition(buying tiles: [MapTile]) -> RealLineAcquisition {
            RealLineAcquisition(
                realLine: line.id, pieces: pieces, stops: stops, platforms: platforms, lineName: lineName, color: color, runs: lineRuns,
                trains: starts, cars: cars, trainType: line.trainType, dailyRiders: min(riders, LineAcquisition.maximumDailyRiders),
                tiles: tiles.isEmpty ? nil : tiles, tier: line.tier == .branch ? nil : line.tier, depot: depotsLaid.first?.depot,
                moreDepots: depotsLaid.count > 1 ? depotsLaid.dropFirst().map(\.depot) : nil,
                joins: joined.flatMap { joined in
                    line.after.map {
                        var joins = RealLineAcquisition.Joining(line: $0, stop: joined.stop, at: joinedPlatformEnds?.near ?? joined.node)
                        joins.inbound = joinedPlatformEnds?.across ?? joined.inbound
                        return joins
                    }
                },
                through: throughService,
                blockSections: !blockSections && RealBranchLine.turnsBlockSectionsOn.contains(line.id) ? true : nil
            )
        }

        @inline(never) func tryPurchase() -> RealLineTried {
            // GameCore's answer and the price, on a funded copy. A tile the
            // track reaches between the samples is bought with the others.
            while true {
                let bought = acquisition(buying: tiles)
                do throws(GameError) {
                    // Decision 1919: once for each purchase, however many of
                    // the ways the line is tried come to it.
                    let trial = try work.trial(of: bought) { () throws(GameError) in
                        var probe = world.pricingCopy()
                        let price = try build(bought, in: &probe)
                        return RealLineTrial(acquisition: bought, price: price, before: work.fingerprint(of: world), after: probe)
                    }
                    return RealLineTried(RealLineOffer(line: line, acquisition: bought, price: trial.price, problem: nil, trial: trial))
                } catch {
                    if case .mapTileNotOwned(let tile) = error, let owned = world.mapExpansion?.owned, !tiles.contains(tile) {
                        guard let order = RealLineAcquisition.buyingOrder(of: Set(tiles + [tile]), owned: owned) else { return refusedForLand() }
                        tiles = order
                        continue
                    }
                    // Decision 753: for the lines laid in a lane beside
                    // another's drawing, track too close is met as track
                    // crossed, where their drawings cross (the Airport Express
                    // over the Tung Chung Line at Tung Chung).
                    // Decision 809: so too for a line outside Taiwan sharing a
                    // station with the company's, whose platform it runs
                    // beside (the Muurola line at Rovaniemi, bought after the
                    // Kemijärvi line, beside its platform; the other way round
                    // the two crossed there and were met so already).
                    // Decision 1093: and the Yilan Line when bought after Shenao
                    // or Pingxi, whose tracks run parallel beside it at Ruifang
                    // and Sandiaoling (hitting trackTooClose before besideThrough
                    // shifts it beside them).
                    // Decision 1360: and the North-Link Line bought after the
                    // Yilan Line, beside its track at Su'aoxin.
                    let crosses = switch error {
                    case .trackConflict: true
                    case .trackTooClose: line.sharesALane || ((line.standsOnItsOwnPoints || line.isTRATrunkLine) && sharesAStation())
                    default: false
                    }
                    return RealLineTried(RealLineOffer(line: line, acquisition: nil, price: nil, problem: error.playerMessage(in: language)), crossesTrack: crosses, laid: bought)
                }
            }
        }
        return tryPurchase()
    }

    /// Decision 552 (continued): how far beside the path a point of
    /// another track counts as crossing it: the second track's offset
    /// and a little, so both tracks clear it.
    static let crossingReach = HighSpeedDemo.trackOffset + 4 * RealLineAcquisition.metre
    /// And how far beyond ``TrackStructure/clearance`` the line is held
    /// from it, for its edges' grade straying from the line between
    /// samples (``TrackRise/fit``) and its height rounding.
    static let crossingMargin = 2 * RealLineAcquisition.metre

    /// Decision 1722: what the laying keeps between the rails of two
    /// tracks carried by `a` and `b` where one passes over the other:
    /// GameCore's clearance for the two (decision 1709: 6 m between two
    /// tunnels, 8 m between any others) and ``crossingMargin``.
    static func keptClearance(between a: TrackSectionKind, and b: TrackSectionKind) -> Double {
        Double(TrackStructure.requiredClearance(between: a, and: b)) + crossingMargin
    }

    /// Decision 1722: whether `edge` is in a tunnel `distance` along it,
    /// and as far as ``crossingReach`` and a sample's step either way
    /// (what of it counts as crossing a path there,
    /// ``crossingLevels(of:along:rise:ground:)``); a tunnel that runs to
    /// the edge's end runs to it. An edge built as a tunnel is one whole;
    /// an automatic edge's sections say where it is (decision 124).
    static func isInTunnel(_ edge: TrackEdge, at distance: Int64) -> Bool {
        let within = Int64(crossingReach + 4 * RealLineAcquisition.metre)
        return edge.sectionSpans.contains { span in
            span.kind == .tunnel
                && (span.start == 0 || span.start + within <= distance)
                && (span.end >= edge.length || distance + within <= span.end)
                && span.start <= distance && distance <= span.end
        }
    }

    /// Decision 552 (continued): where `path` crosses a track of
    /// `network`, the height the line must keep there, as a level of no
    /// length at each point of that track within ``crossingReach`` of the
    /// path: at least ``TrackStructure/clearance`` and ``crossingMargin``
    /// over it where `rise` runs above it there, as far under it where
    /// it runs below. Sampled every 4 m along each track.
    ///
    /// Decision 1722 (GRADED-VERTICAL-CLEARANCE-PRESENTATION): with
    /// `ground`, the ground under the line, the height kept is graded as
    /// GameCore's rule is (decision 1709,
    /// ``TrackStructure/requiredClearance(between:and:)``): where the
    /// other track is in a tunnel there (``isInTunnel(_:at:)``) and the
    /// line is as deep under its own ground as the laying lays a real
    /// tunnel (``TrackRise/carriedDepth``, 2 m under where GameCore's
    /// ground makes a cutting a tunnel) both as `rise` has it and laid
    /// ``keptClearance(between:and:)`` of two tunnels from the other,
    /// that; over the tunnel no higher than that depth, so the line stays
    /// in its tunnel there. Everywhere else as without `ground`: a line
    /// on a viaduct or in a cutting over a tunnel keeps the whole. Where
    /// a track that asks the whole clearance and one that asks the
    /// tunnels' are sampled at one metre of the path, the whole.
    ///
    /// Decision 2386: a track on the path's right only within `right` of it:
    /// the second track is on its left.
    static func crossingLevels(
        of network: RailwayNetwork, along path: WorldPath, rise: TrackRise, right: Double = crossingReach, ground: ((WorldVector) -> Double)? = nil, work: RealLineLayingWork? = nil
    ) -> [TrackRise.Level] {
        let step = Int64(4 * RealLineAcquisition.metre)
        let keep = keptClearance(between: .surface, and: .surface)
        let compact = keptClearance(between: .tunnel, and: .tunnel)
        var found: [Int: TrackRise.Level] = [:]
        var whole: Set<Int> = []
        let xs = path.points.map(\.x), ys = path.points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return [] }
        let box = (x: (minX - crossingReach)...(maxX + crossingReach), y: (minY - crossingReach)...(maxY + crossingReach))
        // Spatial grid over `path`'s segments expanded by `crossingReach`,
        // preserving ascending segment order so nearest-segment ties match
        // `WorldPath.nearest(_:)` to the bit without scanning every segment.
        struct Cell: Hashable { let x: Int; let y: Int }
        let cellSize = 256.0 * RealLineAcquisition.metre
        let invCell = 1.0 / cellSize
        var grid: [Cell: [Int]] = [:]
        for index in 0..<max(0, path.points.count - 1) {
            let a = path.points[index], b = path.points[index + 1]
            let cx0 = Int(((min(a.x, b.x) - crossingReach) * invCell).rounded(.down))
            let cx1 = Int(((max(a.x, b.x) + crossingReach) * invCell).rounded(.down))
            let cy0 = Int(((min(a.y, b.y) - crossingReach) * invCell).rounded(.down))
            let cy1 = Int(((max(a.y, b.y) + crossingReach) * invCell).rounded(.down))
            for cx in cx0...cx1 {
                for cy in cy0...cy1 {
                    grid[Cell(x: cx, y: cy), default: []].append(index)
                }
            }
        }
        func nearest(to point: WorldVector, in segments: [Int]) -> (along: Double, away: Double) {
            var best = (along: 0.0, away: Double.infinity)
            let px = point.x, py = point.y
            path.points.withUnsafeBufferPointer { points in
                path.distances.withUnsafeBufferPointer { distances in
                    for index in segments {
                        let ax = points[index].x, ay = points[index].y
                        let alongX = points[index + 1].x - ax, alongY = points[index + 1].y - ay
                        let squared = alongX * alongX + alongY * alongY
                        let t = squared > 0 ? max(0, min(1, ((px - ax) * alongX + (py - ay) * alongY) / squared)) : 0
                        let dx = ax + alongX * t - px, dy = ay + alongY * t - py
                        let away = (dx * dx + dy * dy).squareRoot()
                        if away < best.away {
                            best = (distances[index] + t * (distances[index + 1] - distances[index]), away)
                        }
                    }
                }
            }
            return best
        }
        for edge in network.edges {
            guard let from = network.node(edge.from), let to = network.node(edge.to) else { continue }
            var eMinX = Double(min(from.position.x, to.position.x))
            var eMaxX = Double(max(from.position.x, to.position.x))
            var eMinY = Double(min(from.position.y, to.position.y))
            var eMaxY = Double(max(from.position.y, to.position.y))
            if case .cubic(let c1, let c2) = edge.curve {
                eMinX = min(eMinX, Double(min(c1.x, c2.x)))
                eMaxX = max(eMaxX, Double(max(c1.x, c2.x)))
                eMinY = min(eMinY, Double(min(c1.y, c2.y)))
                eMaxY = max(eMaxY, Double(max(c1.y, c2.y)))
            }
            guard eMaxX >= box.x.lowerBound, eMinX <= box.x.upperBound,
                  eMaxY >= box.y.lowerBound, eMinY <= box.y.upperBound else { continue }
            let ecx0 = Int((eMinX * invCell).rounded(.down))
            let ecx1 = Int((eMaxX * invCell).rounded(.down))
            let ecy0 = Int((eMinY * invCell).rounded(.down))
            let ecy1 = Int((eMaxY * invCell).rounded(.down))
            var hitsGrid = false
            outer: for cx in ecx0...ecx1 {
                for cy in ecy0...ecy1 {
                    if grid[Cell(x: cx, y: cy)] != nil {
                        hitsGrid = true
                        break outer
                    }
                }
            }
            guard hitsGrid,
                  let geometry = work.map({ $0.geometry(of: edge, from: from.position, to: to.position) })
                      ?? TrackGeometry(from: from.position, to: to.position, curve: edge.curve, profile: edge.profile) else { continue }
            for distance in stride(from: Int64(0), through: geometry.length, by: Int(step)) {
                let position = geometry.location(at: distance).position
                let px = Double(position.x), py = Double(position.y)
                guard box.x.contains(px), box.y.contains(py),
                      let segments = grid[Cell(x: Int((px * invCell).rounded(.down)), y: Int((py * invCell).rounded(.down)))] else { continue }
                let near = nearest(to: WorldVector(position.plan), in: segments)
                guard near.away <= crossingReach, near.along > 0, near.along < path.length else { continue }
                if near.away > right, (WorldVector(position.plan) - path.point(at: near.along)).dot(path.tangent(at: near.along).normal) > 0 { continue }
                let other = Double(position.z)
                let above = rise.height(at: near.along) >= other
                // One level a metre of the path (the last track sampled there).
                let metre = Int((near.along / RealLineAcquisition.metre).rounded())
                // Decision 1722: two tunnels' clearance where both are.
                if let ground, isInTunnel(edge, at: distance) {
                    let roof = ground(path.point(at: near.along)) - TrackRise.carriedDepth
                    if rise.height(at: near.along) <= roof, above ? other + compact <= roof : other - compact <= roof {
                        guard !whole.contains(metre) else { continue }
                        found[metre] = above
                            ? TrackRise.Level(near.along...near.along, from: other + compact, to: roof)
                            : TrackRise.Level(near.along...near.along, from: other - compact - TrackRise.highest, to: other - compact)
                        continue
                    }
                }
                whole.insert(metre)
                found[metre] = above
                    ? TrackRise.Level(near.along...near.along, from: other + keep, to: other + keep + TrackRise.highest)
                    : TrackRise.Level(near.along...near.along, from: other - keep - TrackRise.highest, to: other - keep)
            }
        }
        return found.keys.sorted().compactMap { found[$0] }
    }

    // MARK: - Building it

    /// Decision 1147: on a single track, the legs into a station between
    /// the line's ends where a run ends or starts, and its train stands
    /// (Saiki, where two stand for the night), may take the station's other
    /// platforms when their own is taken; a leg a run comes in on to end
    /// there goes first to the platform of the other way, which its train
    /// leaves from next, keeping its own way's free for the trains that go
    /// on. With none, the last Nichirin to Miyazaki was sent to its own
    /// way's platform at Saiki, where a Sonic stood for the night, and
    /// waited outside the station.
    static func standingAlternates(of runs: [LineRun], preferences: [LineRoutePreference], platformsOf: [Int: [TrackPlatform]], stops: Int) -> [LineRoutePreference] {
        let standing = Set(runs.flatMap { [$0.from, $0.to] }).filter { $0 > 0 && $0 < stops - 1 }
        var ending: Set<[Int]> = []
        for run in runs where standing.contains(run.to) {
            let step = run.to >= run.from ? 1 : -1
            let calls = stride(from: run.from, through: run.to, by: step).filter { !run.passes.contains($0) }
            if calls.count >= 2 { ending.insert([calls[calls.count - 2], run.to]) }
        }
        return preferences.map { own in
            guard standing.contains(own.to), own.alternates.isEmpty, let all = platformsOf[own.to] else { return own }
            if all.count > LineRoutePreference.maximumAlternates + 1 {
                // More platforms than a list names (Nobeoka's six): a leg a
                // run ends on takes the loops outside the two main
                // platforms, outermost first, the mains kept for the
                // trains that go on; the others keep none.
                guard ending.contains([own.from, own.to]) else { return own }
                let mains = Set(preferences.filter { $0.to == own.to && $0.lane == own.lane && !ending.contains([$0.from, $0.to]) }.map(\.platform))
                let loops = Array(all.reversed().filter { !mains.contains($0) }.prefix(LineRoutePreference.maximumAlternates + 1))
                guard let first = loops.first else { return own }
                return LineRoutePreference(from: own.from, to: own.to, tracks: own.tracks, platform: first, alternates: Array(loops.dropFirst()), lane: own.lane)
            }
            let step = own.to > own.from ? 1 : -1
            var first = own.platform
            if ending.contains([own.from, own.to]),
               let back = preferences.first(where: { $0.from == own.to + step && $0.to == own.to && $0.lane == own.lane })?.platform {
                first = back
            }
            var others: [TrackPlatform] = []
            for platform in [own.platform] + all where platform != first && !others.contains(platform) {
                others.append(platform)
            }
            others = Array(others.prefix(LineRoutePreference.maximumAlternates))
            return others.isEmpty ? own : LineRoutePreference(from: own.from, to: own.to, tracks: own.tracks, platform: first, alternates: others, lane: own.lane)
        }
    }

    /// Decision 1400 (REVIEW-L51 P3-2): the lines `realLine` may be laid
    /// onto (``SharedCorridorSpec``, by their real line) whose track the
    /// track it left when removed (`left`) still meets at a node: it was
    /// joined to them (decision 1289), and their legs were kept to their
    /// own platforms then (``keptToOwnPlatforms(_:stops:in:)``). None for
    /// a line that left nothing or was laid apart.
    ///
    /// Only a stretch joined between stations at both ends, as decision
    /// 1281 lays it (the Airport Express's: onto the track past one
    /// station, off it where the two ways part, no stop shared on it):
    /// laid apart, such a line no longer touches the other's track. A
    /// line that ends on the other's track (Haruka's at Kansai Airport,
    /// ``SharedCorridorSpec/Junction/lineEnd``) stays joined there, and
    /// the trams' routes that share stops are never laid with gaps; their
    /// lists stay as they are.
    static func corridorHostsJoined(left: [TrackEdgeID], realLine: String, in world: GameWorld) -> Set<String> {
        guard !left.isEmpty else { return [] }
        let leftEdges = Set(left)
        return Set(corridorSpecs(of: realLine).filter { spec in
            guard spec.calls.isEmpty, case .past = spec.merge, divergesBetweenStations(spec),
                  let track = world.acquisition(of: spec.host)?.track.map(Set.init), !track.isEmpty else { return false }
            return world.network.nodes.contains { node in
                node.ends.contains { leftEdges.contains($0.edge) } && node.ends.contains { track.contains($0.edge) }
            }
        }.map(\.host))
    }

    /// Decision 1400 (REVIEW-L51 P3-2): ``keptToOwnPlatforms(_:stops:in:)``
    /// undone for the legs into the stops `at`: a leg whose list is just
    /// the line's own other platforms there for its lane (decision 1336),
    /// as many as that names (all of them, up to
    /// ``LineRoutePreference/maximumAlternates``), stops at its one
    /// platform again (decision 57), keeping its way and lane. A list of
    /// any other shape (one naming another line's platform, a shorter
    /// one) is not that rule's and is kept. Kept again (the line bought
    /// joined once more), each such leg lists the same platforms.
    static func releasedFromOwnPlatforms(_ preferences: [LineRoutePreference], at stops: Set<Int>) -> [LineRoutePreference] {
        struct Into: Hashable {
            let stop: Int
            let lane: RunLane?
        }
        var own: [Into: Set<TrackPlatform>] = [:]
        for preference in preferences {
            own[Into(stop: preference.to, lane: preference.lane), default: []].formUnion([preference.platform] + preference.alternates)
        }
        return preferences.map { preference in
            guard !preference.alternates.isEmpty, stops.contains(preference.to),
                  let mine = own[Into(stop: preference.to, lane: preference.lane)] else { return preference }
            let others = mine.subtracting([preference.platform])
            let listed = Set(preference.alternates)
            guard listed.count == preference.alternates.count, listed.isSubset(of: others),
                  listed.count == min(others.count, LineRoutePreference.maximumAlternates) else { return preference }
            return LineRoutePreference(from: preference.from, to: preference.to, tracks: preference.tracks, platform: preference.platform, lane: preference.lane)
        }
    }

    /// Decision 1400 (REVIEW-L52 P3-7): `preferences` with every leg into
    /// stop `stop` sent to `platform` first and then `alternates` (decision
    /// 740), as the Shinkansen's rebuilt legs are: each keeps its lane
    /// (decision 1304), and its way (`tracks`) when that way ends on
    /// `platform`'s track; a way to another platform is dropped, since it
    /// would lead the train past the one it now prefers.
    static func preferring(_ preferences: [LineRoutePreference], to stop: Int, platform: TrackPlatform,
                           alternates: [TrackPlatform]) -> [LineRoutePreference] {
        preferences.map { pref in
            guard pref.to == stop else { return pref }
            let tracks = pref.tracks.last?.edge == platform.edge ? pref.tracks : []
            return LineRoutePreference(from: pref.from, to: stop, tracks: tracks, platform: platform, alternates: alternates, lane: pref.lane)
        }
    }

    /// Decision 1147: on a single track with a loop at each station, the
    /// legs the line's runs drive past stations (decision 605's express
    /// runs, decision 1066's legs), each to the platform the leg from the
    /// station before names: its own way's side. With none, a limited
    /// express from Tsuno to Takanabe, past Kawaminami, took the nearest
    /// platform of Takanabe, the other way's, where a train stood waiting
    /// for it to come out of the single track, and the two were stuck.
    static func passingLegs(of runs: [LineRun], preferences: [LineRoutePreference]) -> [LineRoutePreference] {
        var legs: [LineRoutePreference] = []
        for run in runs {
            let step = run.to >= run.from ? 1 : -1
            let calls = stride(from: run.from, through: run.to, by: step).filter { !run.passes.contains($0) }
            for (from, to) in zip(calls, calls.dropFirst()) where abs(to - from) > 1 {
                // Decision 1307: the leg's preference for the run's lane
                // (decision 1304), its own lane's leg into the station, or
                // the leg of no lane's.
                let into = preferences.filter { $0.from == to - step && $0.to == to }
                guard let own = into.first(where: { run.lane != nil && $0.lane == run.lane }) ?? into.first(where: { $0.lane == nil }) else { continue }
                guard !legs.contains(where: { $0.from == from && $0.to == to && $0.lane == own.lane }) else { continue }
                legs.append(LineRoutePreference(from: from, to: to, platform: own.platform, alternates: own.alternates, lane: own.lane))
            }
        }
        return legs
    }

    /// The legs a purchase names: its own stations' (`own`), but for a
    /// leg the track it joins names (`onTrack`,
    /// ``routesOnTrack(of:stations:keepingRight:in:)``), that one. A leg is
    /// its two stops and its lane (decisions 1304, 1336): a leg the joined
    /// track names for a lane only keeps the line's own of no lane beside
    /// it, as a train of no lane takes no lane's preference.
    static func legs(own: [LineRoutePreference], onTrack: [LineRoutePreference]) -> [LineRoutePreference] {
        own.filter { own in !onTrack.contains { $0.from == own.from && $0.to == own.to && $0.lane == own.lane } } + onTrack
    }

    /// A purchase's run as its line runs it, the line's stops in the
    /// other order (`last` the last stop's index): its ends and the stops
    /// it passes counted from the other end, its way round a ring turned
    /// with them, its times, days and lane (decision 1304) as they are.
    /// Turned twice, the run it was (decision 1336).
    static func turned(_ run: LineRun, last: Int) -> LineRun {
        LineRun(
            from: last - run.from, to: last - run.to, times: run.times, days: run.days,
            way: run.way.map { $0 == .inner ? .outer : .inner }, passes: run.passes.map { last - $0 }, lane: run.lane
        )
    }

    /// Builds `acquisition` in `world` and records it (decision 315 §5):
    /// all of it or, throwing, none, the caller's copy dropped. What each
    /// part cost. Not `recording`, the same line built by the company
    /// itself, its runs from now on (what `AcquisitionReportTests`
    /// compares a purchase with).
    @discardableResult
    /// Where the trains of a line bought stop at a station of more than one
    /// track, by the line's stops (the terminal first, the junction last):
    /// coming from the terminal's side on the main track, from the
    /// junction's on the loop, and into either end on the main track.
    /// Under simple rules (decision 258) a train may take another track of
    /// a station only where no train is planned the other way along it
    /// (decision 57). At an end every track a train is planned along is run
    /// both ways (decision 278), and a line's plan sets off from every
    /// track of its first stop, so a train coming in to the junction, where
    /// the real trains stand two and three at night, to a train standing
    /// on the track its route names waited for it all day. With the
    /// junction last and each way's track named, its other tracks are
    /// planned by nobody and are free to take; the terminals have one.
    /// Decision 564: where the trains keep right (a metro or light rail,
    /// ``RealBranchLine/keepsRight``), a station between the ends the other
    /// way round: from the terminal's side on the second track, from the
    /// junction's on the main, which then lie on each train's right.
    /// THSR-SALE (decision 993): with `onLoops`, a station between the
    /// ends with a loop outside each track (its platforms the two main
    /// tracks' and then the loops', ``RealBranchLine/overtakeStations``)
    /// names the loops: the trains stop beside the side platforms, as the
    /// real High Speed Rail's do, and the main tracks between stay free
    /// for the trains that pass. With the stopping trains on the main
    /// tracks, under simple rules (no block sections) a train passing one
    /// standing there waited for it to leave, and the line queued.
    /// Decision 2416: or those of `loopStops` only.
    static func routePreferences(
        _ platformsOf: [Int: [TrackPlatform]], stops: Int, keepingRight: Bool = false, onLoops: Bool = false, loopStops: Set<Int> = []
    ) -> [LineRoutePreference] {
        var routes: [LineRoutePreference] = []
        for (stop, platforms) in platformsOf.sorted(by: { $0.key < $1.key }) where platforms.count > 1 {
            let between = stop > 0 && stop < stops - 1
            // Decision 1060: of a station's four loops (Taichung's), the
            // first two, the inner ones.
            let loops = (onLoops || loopStops.contains(stop)) && between && platforms.count >= 4 ? 2 : 0
            let (down, up) = between && keepingRight ? (1 + loops, loops) : (loops, stop == 0 ? 0 : 1 + loops)
            if stop > 0 { routes.append(LineRoutePreference(from: stop - 1, to: stop, platform: platforms[down])) }
            if stop < stops - 1 { routes.append(LineRoutePreference(from: stop + 1, to: stop, platform: platforms[up])) }
        }
        return routes
    }

    func build(_ acquisition: RealLineAcquisition, in world: inout GameWorld, recording: Bool = true) throws(GameError) -> RealLineAcquisitionPrice {
        // One edit for the passengers (decision 275): every track, platform,
        // line and train step below otherwise looked again at every group
        // waiting on the map (``GameWorld/abandonUnservedPassengers()``,
        // each line's journey worked out afresh), some hundred times for
        // one line; on the player's real map of 64 stations and 15 lines
        // (96.1) that was 24 s to buy the Danhai light rail and as long
        // again to lay its offer, all on the main actor. Nothing in a
        // purchase takes a service away, so the groups the finished
        // purchase leaves are those the steps one at a time left
        // (`PassengerCheckOnceTests`).
        try world.editTrackAsOne { (world: inout GameWorld) throws(GameError) in
            try buildStepByStep(acquisition, in: &world, recording: recording)
        }
    }

    /// ``build(_:in:recording:)``'s steps, each its own command for the
    /// passengers, as purchases were built before 0.5.0 (96.1)'s report:
    /// what the tests compare the one edit with.
    func buildStepByStep(_ acquisition: RealLineAcquisition, in world: inout GameWorld, recording: Bool = true) throws(GameError) -> RealLineAcquisitionPrice {
        // Decision 2565: first, so its trains set off by them.
        if acquisition.blockSections == true { world.setBlockSections(true) }
        let opening = world.economy.balance
        @inline(never) func buyLand() throws(GameError) {
            // Decision 401: the tiles under it first, their land and water read
            // in before the track is laid over them.
            if let tiles = acquisition.tiles {
                for tile in tiles {
                    try world.buyMapTile(tile, passingMilestone: true)
                }
                GameSession.readLand(roundStationsOf: &world, population: population, places: places, water: water, coverage: coverage)
            }
        }
        try buyLand()
        let landed = world.economy.balance
        // Decision 1400 (REVIEW-L51 P3-2): the lines whose track what it
        // left still meets, read before that is taken up.
        let joinedBefore = Self.corridorHostsJoined(left: world.trackLeft(by: acquisition.realLine), realLine: acquisition.realLine, in: world)
        // Decision 528: what the same line left when it was removed.
        try acquisition.clearing?.apply(to: &world)
        let standing = Set(world.network.edges.map(\.id))
        var nodes: [[TrackNodeID]] = []
        var edges: [[TrackEdgeID]] = []
        func lay(_ world: inout GameWorld) throws(GameError) {
            for piece in acquisition.pieces {
                try world.readGround(under: piece.ground, from: heights)
                var ids: [TrackNodeID] = []
                var moved: [Int: (x: Int64, y: Int64)] = [:]
                // Decision 1281: no node inside a gap, nor an edge across it.
                let inGap = { (node: Int) in piece.gaps?.contains { $0.from < node && node < $0.to } == true }
                let acrossGap = { (edge: Int) in piece.gaps?.contains { $0.from <= edge && edge < $0.to } == true }
                // Decision 1281: a line joining another's track between
                // stations has its turnouts' and diamonds' handles moved
                // with their nodes too (below).
                let sharesTrack = acquisition.pieces.contains { $0.gaps != nil }
                let movesHandles = RealBranchLine.leavesToTheRight(realLine: acquisition.realLine) || sharesTrack
                for (index, position) in piece.nodes.enumerated() {
                    if inGap(index), let before = ids.last {
                        // Decision 1281: a place kept for it, never used.
                        ids.append(before)
                    } else if index == 0, piece.startsOnTrack == true {
                        // SHALUN-ONE-ISLAND: the node of the track it leaves.
                        guard let node = world.network.nodes.first(where: { $0.position == position }) else { throw .invalidTrackGeometry }
                        ids.append(node.id)
                    } else if piece.crossings?.contains(index) == true {
                        // GRADE-CROSSING-SHALUN: the track it crosses, split
                        // where it crosses it: a diamond; at the node it
                        // left there when it was removed, bought again.
                        if let node = world.network.nodes.first(where: { $0.position == position }) {
                            ids.append(node.id)
                            continue
                        }
                        guard let under = Self.edge(under: position, in: world) else { throw .invalidTrackGeometry }
                        // Decision 2386: a line on another's track cuts it
                        // where a leg names the way over it too.
                        let split = try sharesTrack ? Self.splitKeepingWalks(under.edge, at: under.distance, in: &world)
                            : world.splitTrackEdge(under.edge, at: under.distance)
                        ids.append(split)
                        // Decision 1255: the node lands where the crossed
                        // edge's own curve is cut, some centimetres off the
                        // planned point; the handles either side move with
                        // it, so the line runs on straight across (with no
                        // kink over 1 in 16, ``TrackNodeEnd/exits``).
                        if movesHandles, let at = world.network.node(split)?.position {
                            moved[index] = (at.x - position.x, at.y - position.y)
                        }
                    } else if index == 0, let start = piece.start {
                        ids.append(nodes[start.piece][start.node])
                    } else if index == piece.nodes.count - 1, let end = piece.end {
                        ids.append(nodes[end.piece][end.node])
                    } else if let fold = piece.folds?.first(where: { $0.edge + 1 == index }) {
                        // Decision 1161: back at the switchback's turnout.
                        guard ids.indices.contains(fold.turnout), fold.edge > 0 else { throw .invalidTrackGeometry }
                        ids.append(ids[fold.turnout])
                    } else {
                        ids.append(try world.buildTrackNode(at: position))
                    }
                }
                func handled(_ curve: TrackCurve, _ index: Int) -> TrackCurve {
                    guard case .cubic(let first, let second) = curve, moved[index] != nil || moved[index + 1] != nil else { return curve }
                    let a = moved[index] ?? (0, 0), b = moved[index + 1] ?? (0, 0)
                    return .cubic(PlanPoint(x: first.x + a.x, y: first.y + a.y), PlanPoint(x: second.x + b.x, y: second.y + b.y))
                }
                if piece.together, piece.gaps != nil {
                    // Decision 1281: each stretch between its gaps built
                    // as one; an edge across a gap is not built, and the
                    // edge before it (or the first after) stands in its
                    // place, so the edges stay one to each stretch of
                    // ``Piece/distances`` (nothing stands in a gap).
                    guard piece.folds == nil else { throw .invalidTrackGeometry }
                    var built: [TrackEdgeID?] = Array(repeating: nil, count: piece.curves.count)
                    var stretch: [Int] = []
                    func buildStretch() throws(GameError) {
                        guard !stretch.isEmpty else { return }
                        let laid = try world.buildTrackEdges(stretch.map { index in
                            TrackEdgePlan(
                                from: ids[index], to: ids[index + 1], curve: handled(piece.curves[index], index), structure: piece.structure(ofEdge: index),
                                mountain: piece.mountain == true,
                                system: RealBranchLine.guideway(ofRealLine: acquisition.realLine), gauge: TrackGauge.ofRealLine(acquisition.realLine)
                            )
                        })
                        for (index, edge) in zip(stretch, laid) { built[index] = edge }
                        stretch = []
                    }
                    for index in piece.curves.indices {
                        if acrossGap(index) {
                            try buildStretch()
                        } else {
                            stretch.append(index)
                        }
                    }
                    try buildStretch()
                    guard let any = built.compactMap(\.self).first else { throw .invalidTrackGeometry }
                    var last = any
                    edges.append(built.map { edge in
                        if let edge { last = edge }
                        return last
                    })
                } else if piece.together {
                    // Decision 1161: only a track laid edge by edge folds.
                    guard piece.folds == nil else { throw .invalidTrackGeometry }
                    edges.append(try world.buildTrackEdges(piece.curves.enumerated().map { index, curve in
                        TrackEdgePlan(
                            from: ids[index], to: ids[index + 1], curve: handled(curve, index), structure: piece.structure(ofEdge: index), mountain: piece.mountain == true,
                            system: RealBranchLine.guideway(ofRealLine: acquisition.realLine), gauge: TrackGauge.ofRealLine(acquisition.realLine)
                        )
                    }))
                } else {
                    var built: [TrackEdgeID] = []
                    for (index, curve) in piece.curves.enumerated() {
                        // Decision 1161: no track from a tail's end back
                        // to its turnout; the edge before stands in its
                        // place, so the edges stay one to each stretch of
                        // ``Piece/distances`` (nothing stands on a fold).
                        if piece.folds?.contains(where: { $0.edge == index }) == true, let before = built.last {
                            built.append(before)
                            continue
                        }
                        // Decision 1281: nor across a gap.
                        if acrossGap(index), let before = built.last {
                            built.append(before)
                            continue
                        }
                        built.append(try world.buildTrackEdge(from: ids[index], to: ids[index + 1], curve: handled(curve, index), structure: piece.structure(ofEdge: index),
                                                             mountain: piece.mountain == true, system: RealBranchLine.guideway(ofRealLine: acquisition.realLine),
                                                             gauge: TrackGauge.ofRealLine(acquisition.realLine)))
                    }
                    edges.append(built)
                }
                nodes.append(ids)
            }
        }
        // Decision 1067 (HAKOZAKI-THROUGH): a line joining another's station
        // track (e.g. Hakozaki Line at Nakasu-Kawabata) may meet an idle
        // overnight train of that line standing on a platform there. Lift any
        // idle train on the joined platforms while laying the junction track,
        // then put it back where it stood.
        var lifted: [(id: TrainID, position: TrainPosition, line: LineID?, pattern: Int?)] = []
        @inline(never) func liftIdleTrains() throws(GameError) {
            if let joins = acquisition.joins {
                let joinNodes = Set([joins.at, joins.inbound].compactMap(\.self).compactMap { pos in
                    world.network.nodes.first { $0.position == pos }?.id
                })
                let joinEdges = Set(world.network.edges.filter { joinNodes.contains($0.from) || joinNodes.contains($0.to) }.map(\.id))
                var toUnassign: [TrainID] = []
                for train in world.trains where train.execution == nil && train.reservation.isEmpty {
                    guard case .onEdge(let traversal, _)? = train.position, joinEdges.contains(traversal.edge) else { continue }
                    let assigned = world.lines.first { $0.assignedTrains.contains(train.id) }
                    let pattern = assigned?.patterns.firstIndex { $0.trains.contains(train.id) }
                    if assigned != nil { toUnassign.append(train.id) }
                    lifted.append((train.id, train.position!, assigned?.id, pattern))
                }
                try world.unassignTrains(toUnassign)
                for item in lifted {
                    try world.unplaceTrain(item.id)
                }
            }
        }
        try liftIdleTrains()
        // Decision 828: the state pays for the track of a line on its
        // track, so its price is the stations, depots and trains.
        let stateTrack = RealBranchLine.runsOnStateTrack(realLine: acquisition.realLine)
        try world.deferringTrackFouling { (world: inout GameWorld) throws(GameError) in
            if stateTrack {
                try world.layStateTrack(lay)
            } else {
                try lay(&world)
            }
        }
        @inline(never) func putIdleTrainsBack() throws(GameError) {
            for item in lifted {
                try world.placeTrain(item.id, at: item.position)
                if case .onEdge(_, let offset) = item.position {
                    try world.setTrainContinuation(item.id, along: [], stoppingAt: offset)
                }
                try world.setTrainMovementRate(item.id, to: 512)
                if let line = item.line {
                    try world.assignTrain(item.id, to: line, pattern: item.pattern)
                }
            }
        }
        try putIdleTrainsBack()
        /// The edge `at` is on and how far along it.
        func edge(_ at: RealLineAcquisition.PieceAt, in network: RailwayNetwork) throws(GameError) -> (TrackEdgeID, Int64) {
            guard acquisition.pieces.indices.contains(at.piece) else { throw .invalidTrackGeometry }
            let distances = acquisition.pieces[at.piece].distances, built = edges[at.piece]
            guard !built.isEmpty, distances.count == built.count + 1 else { throw .invalidTrackGeometry }
            let index = max(0, min(built.count - 1, distances.lastIndex { $0 <= at.distance } ?? 0))
            let a = distances[index], b = distances[index + 1]
            let length = Double(network.edge(built[index])?.length ?? 0)
            return (built[index], Int64(((at.distance - a) / max(b - a, 1) * length).rounded()))
        }
        // Where a platform (and a train standing at it) `length` long from
        // `at` starts: moved back to end a metre short of its edge's end
        // when it would run past it, as the edge on the inside of a curve
        // can be a little shorter than the plan's stretch it was fitted to.
        func berth(_ at: RealLineAcquisition.PieceAt, length: Int64, in network: RailwayNetwork) throws(GameError) -> (TrackEdgeID, Int64) {
            let (on, offset) = try edge(at, in: network)
            let edgeLength = network.edge(on)?.length ?? 0
            guard offset + length > edgeLength else { return (on, offset) }
            return (on, max(0, edgeLength - length - Int64(RealLineAcquisition.metre)))
        }

        // Decision 1919: the new stations as one command, so the land is
        // shared out among them once.
        var stations: [StationID] = []
        @inline(never) func buildStations() throws(GameError) {
            for stop in acquisition.stops {
                guard let existing = stop.existing else { continue }
                guard world.station(id: existing) != nil else { throw .unknownStation(existing) }
            }
            var newStations = try world.buildStations(acquisition.stops.filter { $0.existing == nil }.map { ($0.name, $0.at) })[...]
            for stop in acquisition.stops {
                if let existing = stop.existing {
                    stations.append(existing)
                } else if let station = newStations.popFirst() {
                    if stop.signal == true {
                        // Decision 1153: closed to passengers from the start.
                        try world.setStationSignal(station.id, to: true)
                    } else if world.accounts.mode == .management, !world.landDemand {
                        try world.setStationDemand(station.id, to: stop.demand)
                    }
                    stations.append(station.id)
                }
            }
        }
        try buildStations()
        // Each stop's platforms, the main track's first.
        var platformsOf: [Int: [TrackPlatform]] = [:]
        try world.deferringTrackFouling { (world: inout GameWorld) throws(GameError) in
            for platform in acquisition.platforms {
                guard stations.indices.contains(platform.stop) else { throw .invalidTrackGeometry }
                let (on, offset) = try berth(platform.at, length: platform.length, in: world.network)
                try world.addTrackPlatform(stations[platform.stop], on: on, from: offset, to: offset + platform.length)
                platformsOf[stations.count - 1 - platform.stop, default: []].append(TrackPlatform(station: stations[platform.stop], edge: on, start: offset, end: offset + platform.length))
            }
        }
        GameSession.readLand(roundStationsOf: &world, population: population, places: places, water: water, coverage: coverage)

        // The line runs from its terminal to its junction: see
        // ``routePreferences(_:stops:keepingRight:)``.
        let last = stations.count - 1
        let line = try world.createLine(named: acquisition.lineName, stops: stations.reversed())
        if let color = acquisition.color { try world.setLineColor(line.id, to: color) }
        try world.setLineServiceWindow(line.id, to: .allDay)
        // SHINKANSEN-SALE (decision 975): a line of high-speed sets is
        // planned at high speed, which makes it a high-speed line
        // (decision 168): its riders pay the high-speed fare, and its
        // stations draw the long trips of the people round them.
        // Decision 1082: Kyushu Shinkansen runs at 260 km/h (Sanyo & THSR stay 300 km/h).
        let realSystem = String(acquisition.realLine.split(separator: ":").first ?? "")
        let highSpeedPerformance = acquisition.trainType == .highSpeed ? RealBranchLine.highSpeedPerformance(system: realSystem) : nil
        if let highSpeedPerformance { try world.setLinePerformance(line.id, to: highSpeedPerformance) }
        // Decision 1082: populate Kyushu Shinkansen 2025-04-01 real fares
        // (by operating km, 1 TWD = 4.8 JPY) for all present Kyushu stations.
        if realSystem == "kyushushinkansen" { try KyushuShinkansenFares.apply(to: &world) }
        // Decision 1041: street trams planned and run at their 40 km/h.
        let tramPerformance = RealBranchLine.streetTramPerformance(system: realSystem)
        if let tramPerformance { try world.setLinePerformance(line.id, to: tramPerformance) }
        // Decision 535 (continued, KLRT): a ring, before its runs; each
        // run's way round turned with the stops.
        let ring = acquisition.ring == true
        if ring { try world.setLineRing(line.id, to: true) }
        try world.setLineRuns(line.id, to: acquisition.runs.map { Self.turned($0, last: last) })
        // Decision 564: a metro's or light rail's trains keep right, the
        // platforms it names and every other way its trains find.
        let keepsRight = RealBranchLine.keepsRight(realLine: acquisition.realLine)
        // SHALUN-ONE-ISLAND: and, on the track of the line it joins, the
        // platforms that line's trains take.
        // SANYO-HAKATA-SHARED (decision 1032): a leg it names there in
        // place of its own station's.
        var onTrack = try acquisition.joins.map { joins throws(GameError) in try Self.routesOnTrack(of: joins, stations: stations, keepingRight: keepsRight, in: world) } ?? []
        var ownPlatformsOf = platformsOf
        @inline(never) func takeOffTurningRuns() throws(GameError) {
            // Decision 1255: the joined line's runs that start or end where
            // this line leaves its track, taken off its timetable. Decision
            // 2386: not the Hanwa Line's two out of Hineno Depot, whose trains
            // stand on its main tracks there, not on the Kansai Airport Line's.
            if RealBranchLine.leavesToTheRight(realLine: acquisition.realLine), acquisition.realLine != "jrwest:S", let joins = acquisition.joins, stations.indices.contains(joins.stop),
               let theirs = world.acquisition(of: joins.line)?.line.flatMap({ world.line(id: $0) }) {
                let taken = Self.runsTurning(at: stations[joins.stop], of: theirs)
                if !taken.isEmpty, taken.count < theirs.runs.count { try world.removeLineRuns(theirs.id, at: taken) }
            }
        }
        try takeOffTurningRuns()
        // Decision 1120: Kokura the line's first stop (its terminal) on
        // the old map, the second on the line to Shin-Iwakuni.
        let kokura = acquisition.through?.realLine == ShinkansenThroughRuns.realLineID
            ? acquisition.through.map { last - ($0.ownStops.first ?? 1) }
            : nil
        @inline(never) func shareOutKokura() {
            if let kokura, kokura > 0, let kokuraAll = platformsOf[kokura], kokuraAll.count >= 4 {
                // Decision 1120: Kokura between, laid as Shin-Tosu: the first
                // track's platform (the trains toward Hakata), the second's
                // (from Hakata), then the loop beside each, in that order. Each
                // of the line's trains stops on its own way's side only, the
                // one from Hakata at the second track's main platform and then
                // the loop beside it, so it never crosses to the other way's
                // track; the through trains take that loop first
                // (``ShinkansenThroughRuns/routePreferences(of:joins:kokuraPlatforms:kokuraBetween:in:)``),
                // which a train of the line's waiting on it behind one standing
                // there held until the through set was sent empty to its depot.
                let west = [kokuraAll[0], kokuraAll[2]], east = [kokuraAll[1], kokuraAll[3]]
                ownPlatformsOf[kokura] = kokuraAll
                // Decision 1126: by the way to the platform, not a walk: the
                // walk the joined line names starts on a track at Hakata the
                // line's trains do not stand on, so it was never taken, and
                // every train from Hakata went to the loop instead, the
                // through trains' own. The line keeps to the two main
                // platforms: the loops are the through trains', two of which
                // stand there overnight; a train of the line's own on a loop
                // at dawn sent them to the depot at Kumamoto (decision 297).
                onTrack = onTrack.map { pref in
                    guard pref.to == kokura else { return pref }
                    return LineRoutePreference(from: pref.from, to: pref.to, platform: east[0], alternates: [], lane: pref.lane)
                }
                // Toward Hakata, a list (decision 740) with the other main
                // platform after its own, which the track from Shin-Shimonoseki
                // does not reach: with the first track's platform taken, the
                // train waits for it, where with no list it went to whichever
                // platform of the station was free (decision 57), the loop
                // behind the through set standing there.
                // So too for each run that passes Shin-Shimonoseki (a leg of
                // its own, decision 1066's express legs): with no preference
                // for that leg it went to the loop.
                var fromWest: Set<Int> = [kokura - 1]
                for run in world.line(id: line.id)?.runs ?? [] where run.from < kokura && run.to >= kokura && !run.passes.contains(kokura) {
                    if let call = (run.from..<kokura).last(where: { !run.passes.contains($0) }) { fromWest.insert(call) }
                }
                onTrack.removeAll { fromWest.contains($0.from) && $0.to == kokura }
                for from in fromWest.sorted() {
                    onTrack.append(LineRoutePreference(from: from, to: kokura, platform: west[0], alternates: [east[0]]))
                }
            } else if let kokura, let kokuraAll = platformsOf[kokura], kokuraAll.count >= 4 {
                // Reserve one spare Kokura platform (not Sanyo's two overnight
                // tracks 0..1 and not Sanyo's leavingWalk primary) for the through
                // service, and give Sanyo the remaining three tracks with alternates
                // so Sanyo arrivals never block on or displace through sets.
                let leavingPlatform = onTrack.first(where: { $0.to == kokura })?.platform
                let kokuraThrough = kokuraAll.dropFirst(2).first(where: { $0 != leavingPlatform }) ?? kokuraAll[2]
                let kokuraSanyo = kokuraAll.filter { $0 != kokuraThrough }
                ownPlatformsOf[kokura] = kokuraSanyo
                onTrack = onTrack.map { pref in
                    guard pref.to == kokura else { return pref }
                    let alts = kokuraSanyo.filter { $0 != pref.platform }
                    return LineRoutePreference(
                        from: pref.from, to: pref.to, tracks: pref.tracks, platform: pref.platform,
                        alternates: Array(alts.prefix(LineRoutePreference.maximumAlternates)), lane: pref.lane
                    )
                }
            }
        }
        shareOutKokura()
        var preferences = ring ? Self.ringRoutePreferences(ownPlatformsOf, stops: stations.count, keepingRight: keepsRight)
            : Self.legs(own: Self.routePreferences(
                ownPlatformsOf, stops: stations.count, keepingRight: keepsRight,
                onLoops: acquisition.realLine == RealBranchLine.taiwanHighSpeedRail || acquisition.realLine == RealBranchLine.yilanLine
                    || acquisition.realLine == RealBranchLine.northLinkLine,
                loopStops: acquisition.realLine != "jrwest:R" ? [] : Set(stations.indices.filter {
                    RealBranchLine.hanwaPassingStations.contains(world.station(id: stations[last - $0])?.name ?? "")
                })
            ), onTrack: onTrack)
        @inline(never) func preferStationTracks() {
            if RealBranchLine.singleTrackUrban.contains(acquisition.realLine), let runs = world.line(id: line.id)?.runs {
                preferences += Self.passingLegs(of: runs, preferences: preferences)
                preferences = Self.standingAlternates(of: runs, preferences: preferences, platformsOf: ownPlatformsOf, stops: stations.count)
            }
            // The four inner berths are the Namba Line's. Name all four
            // so a Kintetsu train waiting for its return cannot block the
            // only preferred platform from Sakuragawa.
            if acquisition.realLine == "hanshin:HSN", let namba = platformsOf[0], namba.count == 8 {
                // Decision 1400 (REVIEW-L52 P3-7): keeping each leg's lane and way.
                preferences = Self.preferring(preferences, to: 0, platform: namba[0], alternates: Array(namba[1...3]))
            }
            // Decision 1301: Sanyo Shinkansen (`sanyoshinkansen:SYK`) at Shin-Kobe
            // (4 tracks): keep Sanyo's own arrivals on platforms 0–2 so platform 3
            // stays exclusively free for Shin-Kobe–Shin-Osaka–Kyoto through sets.
            if acquisition.realLine == "sanyoshinkansen:SYK", let shinKobeAll = platformsOf[1], shinKobeAll.count >= 4 {
                preferences = preferences.map { pref in
                    guard pref.from == 0, pref.to == 1 else { return pref }
                    let tracks = pref.tracks.last?.edge == shinKobeAll[0].edge ? pref.tracks : []
                    return LineRoutePreference(
                        from: pref.from, to: pref.to, tracks: tracks, platform: shinKobeAll[0], alternates: [shinKobeAll[1], shinKobeAll[2]], lane: pref.lane
                    )
                }
            }
            // Decision 1301: Tokaido Shinkansen at Kyoto (4-track station:
            // [main0(west), main1(east), loopRight(west), loopLeft(east)]): let
            // trains arriving from either side also use their direction's outer
            // loop so Nozomi short turns and Hikari/Kodama to Maibara never queue.
            if acquisition.realLine == "tokaidoshinkansen:TK", let kyotoAll = platformsOf[1], kyotoAll.count >= 4 {
                preferences = preferences.map { pref in
                    guard pref.to == 1 else { return pref }
                    if pref.from == 0 {
                        let tracks = pref.tracks.last?.edge == kyotoAll[0].edge ? pref.tracks : []
                        return LineRoutePreference(from: pref.from, to: pref.to, tracks: tracks, platform: kyotoAll[0], alternates: [kyotoAll[2]], lane: pref.lane)
                    }
                    if pref.from == 2 {
                        let tracks = pref.tracks.last?.edge == kyotoAll[1].edge ? pref.tracks : []
                        return LineRoutePreference(from: pref.from, to: pref.to, tracks: tracks, platform: kyotoAll[1], alternates: [kyotoAll[3]], lane: pref.lane)
                    }
                    return pref
                }
            }
        }
        preferStationTracks()
        @inline(never) func preferHostPlatforms() {
            // Decision 2386: a stop on another line's platforms between the
            // line's ends (Haruka's Hineno on the Hanwa Line's), each way at the
            // platform the other line's trains running that way take.
            if acquisition.pieces.contains(where: { $0.gaps != nil }), last > 1 {
                let hosts = SharedCorridorSpec.declared(of: acquisition.realLine)
                    .compactMap { world.acquisition(of: $0.host)?.line.flatMap { world.line(id: $0) } }
                let runs = world.line(id: line.id)?.runs ?? []
                for to in 1..<last where platformsOf[to] == nil && !preferences.contains(where: { $0.to == to }) {
                    preferences += Self.routesOnHosts(hosts, to: to, stops: Array(stations.reversed()), runs: runs, in: world)
                }
            }
            if let lineEndSpec = SharedCorridorSpec.declared(of: acquisition.realLine).first(where: { $0.diverge == .lineEnd }),
               let hostTrack = world.acquisition(of: lineEndSpec.host)?.track.map(Set.init), !hostTrack.isEmpty,
               stations.count > 1, !preferences.contains(where: { $0.to == 0 }) {
                let hostPlatforms = world.network.platforms(of: stations[last])
                    .filter { hostTrack.contains($0.edge) }
                    .sorted { $0.edge == $1.edge ? $0.start < $1.start : $0.edge < $1.edge }
                if let primary = hostPlatforms.first {
                    let alternates = Array(hostPlatforms.dropFirst().prefix(LineRoutePreference.maximumAlternates))
                    var sources: Set<Int> = [1]
                    for run in world.line(id: line.id)?.runs ?? [] where run.from > 0 && run.to == 0 && !run.passes.contains(0) {
                        if let call = (run.to + 1...run.from).first(where: { !run.passes.contains($0) }) { sources.insert(call) }
                    }
                    for from in sources.sorted() {
                        preferences.append(LineRoutePreference(from: from, to: 0, platform: primary, alternates: alternates))
                    }
                }
            }
        }
        preferHostPlatforms()
        @inline(never) func preferQuadTracks() {
            // Decision 1307: a four-track line's (its tracks of a lane), each
            // leg's whole way on its lane's track, for each lane and for runs
            // of none, which take the stopping lane's.
            // Decision 2549: a line with a pair of fast tracks outside its own
            // two names the legs of the trains on it beside the others'.
            if acquisition.pieces.contains(where: { $0.lane == .express }), !acquisition.pieces.contains(where: { $0.lane == .local }) {
                var tracks: [TrackEdgeID: Bool] = [:]
                for (piece, laid) in zip(acquisition.pieces, edges) where piece.lane == .express {
                    for edge in laid { tracks[edge] = piece.up }
                }
                let ends = Set(acquisition.pieces.filter { $0.lane == .express }.flatMap { [$0.start, $0.end] }.compactMap { $0?.piece }.filter { $0 != 0 }.flatMap { edges[$0] })
                preferences = Self.keepingOff(ends, preferences, platformsOf: platformsOf)
                    + Self.expressLegs(of: world.line(id: line.id)?.runs ?? [], platformsOf: platformsOf, tracks: tracks, ends: ends)
            } else if acquisition.pieces.contains(where: { $0.lane != nil }), !ring {
                var tracks: [TrackEdgeID: QuadTrackLaying.Track] = [:]
                for (piece, laid) in zip(acquisition.pieces, edges) {
                    guard let lane = piece.lane, let up = piece.up else { continue }
                    for edge in laid { tracks[edge] = QuadTrackLaying.Track(lane: lane, up: up) }
                }
                var standing: [(stop: Int, track: QuadTrackLaying.Track, platform: TrackPlatform)] = []
                for (stop, platforms) in platformsOf {
                    for platform in platforms {
                        guard let track = tracks[platform.edge] else { continue }
                        standing.append((stop, track, platform))
                    }
                }
                preferences = Self.quadRoutePreferences(
                    tracks: tracks, platforms: standing, runs: world.line(id: line.id)?.runs ?? [], stops: stations.count, lineRunsUp: false,
                    allowed: Set(edges.joined()), in: world
                )
            }
        }
        preferQuadTracks()
        try world.setLineRoutePreferences(line.id, to: preferences)
        if keepsRight { try world.setLineKeepsRight(line.id, to: true) }
        @inline(never) func keepLinesToTheirPlatforms() throws(GameError) {
            // SHARED-CORRIDOR-AEL-WIRING (decision 1281): joined to the track
            // of the line it runs on, each of the two keeps to its own
            // platforms at the stations they share.
            if acquisition.pieces.contains(where: { $0.gaps != nil }) {
                let hosts = SharedCorridorSpec.declared(of: acquisition.realLine).compactMap { world.acquisition(of: $0.host)?.line }
                let hostParents = SharedCorridorSpec.declared(of: acquisition.realLine).compactMap { spec in
                    (RealBranchLine.urbanLines + RealBranchLine.overseasLines).first {
                        "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)" == spec.host
                    }?.shares
                }.compactMap { world.acquisition(of: $0)?.line }
                // Decision 2305: two companies' lines side by side at the end
                // they share have no leg to the other platform of their own
                // there, so it is told them (``SharedCorridorSpec/joinsByTurnouts``).
                var ownTrack: [LineID: Set<TrackEdgeID>] = [:]
                for spec in SharedCorridorSpec.declared(of: acquisition.realLine) where spec.joinsByTurnouts {
                    ownTrack[line.id] = Set(edges.joined())
                    if let host = world.acquisition(of: spec.host), let id = host.line { ownTrack[id] = Set(host.track ?? []) }
                }
                for id in Array(Set([line.id] + hosts + hostParents)).sorted(by: { $0.rawValue < $1.rawValue }) {
                    guard let joined = world.line(id: id) else { continue }
                    let own = ownTrack[id] ?? []
                    try world.setLineRoutePreferences(
                        id, to: RealLineLaying.keptToOwnPlatforms(joined.routePreferences, stops: joined.stops, on: own, in: world.network)
                    )
                    for (index, pattern) in joined.patterns.enumerated() {
                        try world.setLineRoutePreferences(
                            id, to: RealLineLaying.keptToOwnPlatforms(pattern.routePreferences, stops: joined.stops, on: own, in: world.network), pattern: index
                        )
                    }
                }
            } else if !joinedBefore.isEmpty {
                // Decision 1400 (REVIEW-L51 P3-2): bought again apart from the
                // line it was joined to (decision 1289: its old junctions
                // taken up above), so the lists that joining gave that line's
                // legs (and its parents') into the stations the two share go:
                // one platform each again, as before the two were joined.
                // Removing it alone keeps them: what it left stays joined.
                let specs = SharedCorridorSpec.declared(of: acquisition.realLine).filter { joinedBefore.contains($0.host) }
                let hosts = specs.compactMap { world.acquisition(of: $0.host)?.line }
                let hostParents = specs.compactMap { spec in
                    (RealBranchLine.urbanLines + RealBranchLine.overseasLines).first {
                        "\(RealBranchLine.dataSystem(of: $0.system)):\($0.network)" == spec.host
                    }?.shares
                }.compactMap { world.acquisition(of: $0)?.line }
                let shared = Set(stations)
                for id in Array(Set(hosts + hostParents)).sorted(by: { $0.rawValue < $1.rawValue }) {
                    guard let host = world.line(id: id) else { continue }
                    let at = Set(host.stops.indices.filter { shared.contains(host.stops[$0]) })
                    guard !at.isEmpty else { continue }
                    try world.setLineRoutePreferences(id, to: Self.releasedFromOwnPlatforms(host.routePreferences, at: at))
                    for (index, pattern) in host.patterns.enumerated() {
                        try world.setLineRoutePreferences(id, to: Self.releasedFromOwnPlatforms(pattern.routePreferences, at: at), pattern: index)
                    }
                }
            }
        }
        try keepLinesToTheirPlatforms()
        // Decision 479: the depot, a platform along each siding, the line's.
        // Decision 535: and its others, the Wenhu Line's two.
        var depots: [StationID] = []
        @inline(never) func buildDepots() throws(GameError) {
            for depot in [acquisition.depot].compactMap(\.self) + (acquisition.moreDepots ?? []) {
                let station = try world.buildStation(named: depot.name, at: depot.at)
                try world.deferringTrackFouling { (world: inout GameWorld) throws(GameError) in
                    for (index, at) in depot.platforms.enumerated() {
                        let length = depot.length(of: index)
                        let (on, offset) = try berth(at, length: length, in: world.network)
                        try world.addTrackPlatform(station.id, on: on, from: offset, to: offset + length)
                    }
                }
                try world.setStationDepot(station.id, to: true)
                depots.append(station.id)
            }
        }
        try buildDepots()
        if !depots.isEmpty { try world.setLineDepots(line.id, to: depots) }
        // Review BUGHUNT_BUILD P3-4: after the depot, whose station and
        // platforms are building, not trains.
        let built = world.economy.balance
        let count = acquisition.trains.count
        try world.setLineTrainsInService(line.id, to: TrainsInService(peak: count, offPeak: count, low: count))
        let length = RealBranchLine.streetTramStop(system: realSystem)
            ?? RealBranchLine.platformLength(cars: acquisition.cars, of: acquisition.trainType, real: world.realCarLengths)
        @inline(never) func buyTrains() throws(GameError) {
            for start in acquisition.trains {
                let train: TrainID
                if let type = acquisition.trainType {
                    train = try world.purchaseTrain(named: start.name, as: type).id
                } else {
                    train = try world.purchaseTrain(named: start.name).id
                }
                try world.setTrainCars(train, to: acquisition.cars)
                if let highSpeedPerformance, highSpeedPerformance != .highSpeed {
                    try world.setTrainPerformance(train, to: highSpeedPerformance)
                }
                if let tramPerformance { try world.setTrainPerformance(train, to: tramPerformance) }
                let on: TrackEdgeID, at: Int64
                if let platform = start.onPlatform {
                    guard world.network.platforms.contains(platform) else { throw .invalidTrackGeometry }
                    (on, at) = (platform.edge, platform.start)
                } else {
                    (on, at) = try berth(start.at, length: length, in: world.network)
                }
                let edgeLength = world.network.edge(on)?.length ?? 0
                var offset = start.forward ? at + length : edgeLength - at
                // Decision 1781: on a TRA station platform longer than the line's
                // train (real measured lengths from `tra_platforms.json`), place a
                // forward overnight start at the platform's departure end so it
                // matches arriving trains and backward starts at `platform.start`.
                if start.slot == nil, start.forward, realSystem == RealBranchLine.tra,
                   let platform = start.onPlatform ?? world.network.platforms.first(where: {
                       $0.edge == on && $0.start <= at + Int64(RealLineAcquisition.metre) && at <= $0.end
                   }),
                   world.station(id: platform.station)?.isDepot == false,
                   platform.end > offset {
                    offset = platform.end
                }
                // Decision 1740: at a slot of a tandem depot's siding, as
                // GameCore's own (`GameWorld.depotStablingSlots(_:length:)`).
                if let slot = start.slot, start.forward, start.onPlatform == nil, let standing = world.train(id: train) {
                    guard let platform = world.network.platforms.first(where: {
                        $0.edge == on && $0.start <= at + Int64(RealLineAcquisition.metre) && at <= $0.end
                    }) else { throw .invalidTrackGeometry }
                    offset = platform.end - Int64(slot) * (standing.length + GameWorld.tandemGap)
                }
                try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: on, direction: start.forward ? .forward : .backward), offset: offset))
                try world.setTrainContinuation(train, along: [], stoppingAt: offset)
                try world.setTrainMovementRate(train, to: 512)
                try world.assignTrain(train, to: line.id)
            }
        }
        try buyTrains()
        if acquisition.pieces.contains(where: { $0.gaps != nil }) {
            try world.setLineRoutePreferences(line.id, to: Self.straightPastTheHost(line.id, of: acquisition.realLine, in: world))
        }
        // Decision 1066 (SHINKANSEN-THROUGH) & decision 1301: build the
        // Shinkansen through service line (Mizuho/Sakura at Hakata, or
        // Nozomi/Hikari at Shin-Osaka) when planned.
        var throughBuilt: (line: LineID, realLine: String)?
        @inline(never) func buildThroughService() throws(GameError) {
            if let through = acquisition.through, let joins = acquisition.joins {
                let throughStops = through.beforeJoin + through.ownStops.map { stations[$0] }
                let throughLine = try world.createLine(named: through.lineName, stops: throughStops)
                if let color = through.color { try world.setLineColor(throughLine.id, to: color) }
                try world.setLineServiceWindow(throughLine.id, to: .allDay)
                try world.setLinePerformance(throughLine.id, to: .highSpeed)
                try world.setLineRuns(throughLine.id, to: through.runs)
                let throughRoutes: [LineRoutePreference]
                if through.realLine == KansaiShinkansenThroughRuns.realLineID {
                    let kyotoStopIndex = last - (through.ownStops.first ?? 1)
                    let kyotoPlatforms = platformsOf[kyotoStopIndex] ?? []
                    throughRoutes = try KansaiShinkansenThroughRuns.routePreferences(
                        of: throughStops, joins: joins, kyotoPlatforms: kyotoPlatforms, in: world
                    )
                } else {
                    let kokuraPlatforms = kokura.flatMap { platformsOf[$0] } ?? []
                    throughRoutes = try ShinkansenThroughRuns.routePreferences(
                        of: throughStops, joins: joins, kokuraPlatforms: kokuraPlatforms, kokuraBetween: (kokura ?? 0) > 0,
                        runs: through.runs, in: world
                    )
                }
                // Decision 1126 / 1301: the host line's runs that the through
                // trains now run, taken off its own timetable.
                if let taken = through.takesRuns, !taken.isEmpty, let hostLine = world.acquisition(of: joins.line)?.line {
                    try world.removeLineRuns(hostLine, at: taken)
                }
                try world.setLineRoutePreferences(throughLine.id, to: throughRoutes)
                let combinedDepots: [StationID] = through.realLine == KansaiShinkansenThroughRuns.realLineID
                    ? depots + (through.depots ?? [])
                    : (through.depots ?? [])
                if !combinedDepots.isEmpty {
                    try world.setLineDepots(throughLine.id, to: combinedDepots)
                }
                let throughCount = through.trains.count
                try world.setLineTrainsInService(throughLine.id, to: TrainsInService(peak: throughCount, offPeak: throughCount, low: throughCount))
                let throughLength = RealBranchLine.platformLength(cars: through.cars, of: through.trainType, real: world.realCarLengths)
                for start in through.trains {
                    let train = try world.purchaseTrain(named: start.name, as: through.trainType).id
                    try world.setTrainCars(train, to: through.cars)
                    let on: TrackEdgeID, at: Int64
                    if let platform = start.onPlatform {
                        guard world.network.platforms.contains(platform) else { throw .invalidTrackGeometry }
                        (on, at) = (platform.edge, platform.start)
                    } else {
                        (on, at) = try berth(start.at, length: throughLength, in: world.network)
                    }
                    let edgeLength = world.network.edge(on)?.length ?? 0
                    let offset = start.forward ? at + throughLength : edgeLength - at
                    try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: on, direction: start.forward ? .forward : .backward), offset: offset))
                    try world.setTrainContinuation(train, along: [], stoppingAt: offset)
                    try world.setTrainMovementRate(train, to: 512)
                    try world.assignTrain(train, to: throughLine.id)
                }
                throughBuilt = (throughLine.id, through.realLine)
            }
        }
        try buildThroughService()
        let bought = world.economy.balance
        @inline(never) func record() throws(GameError) {
            if recording {
                // Decision 528: the track it laid, standing, left behind if
                // the line is removed.
                // GRADE-CROSSING-SHALUN: not the parts of another line's
                // track it split to cross it, which stay that line's.
                let others = Set(world.acquisitions.flatMap { $0.track ?? [] })
                let laid = world.network.edges.map(\.id).filter { !standing.contains($0) && !others.contains($0) }
                try world.recordLineAcquisition(
                    line: line.id, realLine: acquisition.realLine, dailyRiders: acquisition.dailyRiders,
                    tier: acquisition.tier ?? .branch,
                    track: laid.isEmpty ? nil : laid, stateTrack: stateTrack,
                    monthlyFee: waivesMonthlyFee ? .zero : RealBranchLine.monthlyFee(of: acquisition.realLine)
                )
                if let throughBuilt {
                    try world.recordLineAcquisition(
                        line: throughBuilt.line, realLine: throughBuilt.realLine, dailyRiders: 0, tier: .metro, track: nil
                    )
                }
            }
        }
        try record()
        return RealLineAcquisitionPrice(
            land: opening - landed, building: landed - built, trains: built - bought, riders: bought - world.economy.balance
        )
    }
}

/// What the "line bought" card says (decision 315 §8): the line, its
/// stations at each end, and what the company now runs.
public struct RealLineAcquired: Hashable, Sendable {
    public let line: LineID
    public let name: String
    public let color: LineColor?
    /// The junction's and the terminal's names.
    public let ends: (from: String, to: String)
    public let stations: Int
    /// Its length in metres, along the main track.
    public let metres: Int64
    public let trains: Int
    /// The real trains of a weekday (Wednesday) it runs.
    public let weekdayTrains: Int
    /// BUGHUNT_BUILD P3-2: whether it runs from that day's first train
    /// (bought before ``LineAcquisition/sameDayCutoff``), not the next day's.
    public var startsToday = false
    /// Decision 535 (continued, KLRT): whether it is a ring, with no ends.
    public var ring = false
    /// Decision 862: the lines bought with it in one purchase, in the
    /// order they were laid after it; none for a line bought alone.
    public var with: [RealLineAcquired] = []

    public static func == (a: RealLineAcquired, b: RealLineAcquired) -> Bool {
        a.line == b.line && a.name == b.name && a.color == b.color && a.ends == b.ends && a.stations == b.stations && a.metres == b.metres
            && a.trains == b.trains && a.weekdayTrains == b.weekdayTrains && a.startsToday == b.startsToday && a.ring == b.ring
            && a.with == b.with
    }

    /// What the card's band says: the line, or "Airport Express and 2
    /// more" (``RealLineBundle/title(in:)``).
    public func titleText(in language: DisplayLanguage) -> String {
        with.isEmpty ? name : language.text("\(name) and \(with.count) more", "\(name)等 \(with.count + 1) 條路線")
    }

    /// Where it runs, under the seal: its two ends, or round the ring;
    /// decision 862: how many lines, of several bought together.
    public func endsText(in language: DisplayLanguage) -> String {
        guard with.isEmpty else { return language.text("\(with.count + 1) lines", "\(with.count + 1) 條路線") }
        return ring ? language.text("Round the ring", "繞一圈") : "\(ends.from)—\(ends.to)"
    }

    /// The seal, as VoiceOver reads it.
    public func sealText(in language: DisplayLanguage) -> String {
        guard with.isEmpty else { return language.text("Bought: \(with.count + 1) lines", "收購：\(with.count + 1) 條路線") }
        return ring ? language.text("Bought: round the ring", "收購：繞一圈")
            : language.text("Bought: \(ends.from) to \(ends.to)", "收購：\(ends.from)—\(ends.to)")
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(line)
    }

    /// "7 stations, 13.0 km, 3 trains".
    public func sizeText(in language: DisplayLanguage) -> String {
        let km = String(format: "%.1f", Double(metres) / 1_000)
        return language.text(
            "\(stations) stations, \(km) km, \(trains) \(trains == 1 ? "train" : "trains")",
            "\(stations) 站、\(km) 公里、\(trains) 列車"
        )
    }

    /// The card's lines under the seal: ``sizeText(in:)``, or (decision
    /// 862) each line bought with its name before its size.
    public func sizeTexts(in language: DisplayLanguage) -> [String] {
        guard !with.isEmpty else { return [sizeText(in: language)] }
        return ([self] + with).map { $0.name + language.text(": ", "：") + $0.sizeText(in: language) }
    }

    public func handoverText(in language: DisplayLanguage) -> String {
        RealLineAcquired.handoverText(today: startsToday, in: language)
    }

    /// BUGHUNT_BUILD P3-2: from which day's first train a line bought at
    /// `time` is the company's (``LineAcquisition/firstServiceDay(at:)``):
    /// that day's before four in the morning, the next day's after.
    public static func startsToday(at time: GameTime) -> Bool {
        let day = time.seconds >= 0 ? time.seconds / GameTime.secondsPerDay : (time.seconds + 1) / GameTime.secondsPerDay - 1
        return LineAcquisition.firstServiceDay(at: time) == day
    }

    /// "Yours to run from today's (or tomorrow's) first train", without a
    /// full stop.
    public static func handoverText(today: Bool, in language: DisplayLanguage) -> String {
        today
            ? language.text("Yours to run from today's first train", "今天首班車起由你經營")
            : language.text("Yours to run from tomorrow's first train", "明天首班車起由你經營")
    }

    public func timetableText(in language: DisplayLanguage) -> String {
        let weekdayTrains = with.reduce(weekdayTrains) { $0 + $1.weekdayTrains }
        return language.text("Real timetable: \(weekdayTrains) trains a weekday", "真實班次：平日 \(weekdayTrains) 班")
    }
}

extension RealLineAcquired {
    /// What the card says of `acquisition`, bought as `line`.
    init(_ acquisition: RealLineAcquisition, line: LineID, today: Bool) {
        let main = acquisition.pieces.first
        let ring = acquisition.ring == true
        // A ring's main track and its seam, round once; a line with ends
        // without the run-on past them.
        let metres = ring
            ? Int64(acquisition.pieces.prefix(3).enumerated().filter { $0.offset != 1 }.reduce(0) { $0 + ($1.element.distances.last ?? 0) } / RealLineAcquisition.metre)
            : main.map { piece in
                // Decision 1161: nor a switchback's tail, there and back.
                let folded = (piece.folds ?? []).reduce(0.0) { total, fold in
                    guard piece.distances.indices.contains(fold.edge + 1), piece.distances.indices.contains(fold.turnout) else { return total }
                    return total + piece.distances[fold.edge + 1] - piece.distances[fold.turnout]
                }
                return Int64(((piece.distances.last ?? 0) - folded - 2 * RealLineAcquisition.runOn) / RealLineAcquisition.metre)
            } ?? 0
        // Wednesday: 1 << 3.
        let weekday = acquisition.runs.count { $0.days & (1 << 3) != 0 }
        self.init(
            line: line, name: acquisition.lineName, color: acquisition.color,
            ends: (acquisition.stops.first?.name ?? "", acquisition.stops.last?.name ?? ""),
            stations: acquisition.stops.count, metres: max(0, metres), trains: acquisition.trains.count, weekdayTrains: weekday,
            startsToday: today, ring: ring
        )
    }
}

extension GameSession {
    /// Buys the line `offer` laid out (decision 315), as one command: its
    /// track, stations, trains and real timetable. The card it opens
    /// (``lastLineAcquired``) says what was bought; a refusal says why.
    @discardableResult
    public func acquireRealLine(_ offer: RealLineOffer) -> Bool {
        // Decision 1451: timed, so a stall it causes is named.
        FrameCostMeter.shared.measure(.purchase) { buyRealLine(offer) }
    }

    /// ``acquireRealLine(_:)``, untimed (decision 1451: a bundle of one
    /// line is timed once, as the bundle).
    func buyRealLine(_ offer: RealLineOffer) -> Bool {
        guard let acquisition = offer.acquisition else {
            message = StatusMessage(kind: .failure, text: offer.problem ?? "")
            return false
        }
        let ownedBefore = Set(world.mapExpansion?.owned ?? [])
        let name = acquisition.lineName
        let today = RealLineAcquired.startsToday(at: world.clock.now)
        let handover = RealLineAcquired.handoverText(today: today, in: language)
        let made = RealLineTrial.$inHand.withValue([offer.trial].compactMap(\.self)) {
            perform(.acquireRealLine(acquisition)) { _, _, _ in
                language.text(
                    "Bought \(name): its track, \(acquisition.stops.count) stations, \(acquisition.trainsBought) trains and its real timetable. \(handover).",
                    "已收購\(name)：軌道、\(acquisition.stops.count) 座車站、\(acquisition.trainsBought) 列車與真實班次。\(handover)。"
                )
            }
        }
        guard let line = made?.line else { return false }
        let newTiles = (world.mapExpansion?.owned ?? []).filter { !ownedBefore.contains($0) }
        askForOverseasParts(intersecting: newTiles, extraPoints: acquisition.stops.map(\.at))
        lastLineAcquired = RealLineAcquired(acquisition, line: line.id, today: today)
        shownRealLineOffer = nil
        selectLine(line.id)
        playSound?(.lineAcquired)
        // Decision 1044: its opening ceremony waits for its first train.
        awaitOpening(of: [line.id])
        // Decision 1072: check whether every real line on this map is now acquired.
        checkAcquireAllRealLinesCareerGoal()
        return true
    }
}

/// What ``GameSession/buyableRealLines`` is worked out from (decision 328).
struct BuyableRealLinesKey: Equatable {
    let bounds: WorldBounds
    let anchor: GeoAnchor?
    let bought: [LineAcquisition]
    /// ``GameSession/railwaysRevision``.
    let railways: Int
    /// THSR-SALE: whether the High Speed Rail is sold
    /// (``RealBranchLine/sellsHighSpeedRail(_:)``).
    let highSpeedRail: Bool
}

/// The real lines of a map (decision 336): on sale, held only in part,
/// and whether the company has bought one.
struct RealLineSale {
    var lines: [RealBranchLine]
    var partlyOnTheMap: [RealBranchLine]
    var bought: Bool
    /// Decision 862: ``lines`` as they are sold, those that share a
    /// station together.
    var bundles: [RealLineBundle] = []
}

extension RealLineAcquisition {
    /// TRACK-GRADE-CAP (decision 1045, later): how many times a line's
    /// track is laid again, gentler where an edge would climb steeper than
    /// its grade, before it is left as it is.
    static let gradeRelays = 4

    /// TRACK-GRADE-CAP: the stretches of the path whose edge in `plan`
    /// climbs or falls steeper than `grade` along its own length (as
    /// ``TrackGeometry/steepestGrade`` measures it), each with the share of
    /// `grade` the path there may climb for the edge to keep to it: the
    /// edge's length over the path's between its nodes, a unit less for
    /// the rounding of the two nodes' heights.
    ///
    /// Decision 1919: with `work`, an edge that rises no more than `grade`
    /// takes it over its length, which is the same at every height, is
    /// passed over by that length alone (a thousandth less, for the
    /// rounding of the comparison).
    static func steeperThan(
        _ grade: Double, _ plan: RealWorldDemo.TrackPlan, work: RealLineLayingWork? = nil
    ) -> [(range: ClosedRange<Double>, share: Double)] {
        plan.curves.indices.compactMap { index in
            let a = plan.nodes[index].point, b = plan.nodes[index + 1].point
            if let work {
                let rise = abs(plan.heights[index + 1] - plan.heights[index])
                if rise == 0 { return nil }
                guard let length = work.length(from: a, to: b, curve: plan.curves[index]) else { return nil }
                if Double(rise) <= 0.999 * grade * Double(length) { return nil }
            }
            guard let geometry = TrackGeometry(
                from: WorldCoordinate(x: a.x, y: a.y, z: plan.heights[index]), to: WorldCoordinate(x: b.x, y: b.y, z: plan.heights[index + 1]),
                curve: plan.curves[index]
            ) else { return nil }
            let steepest = geometry.steepestGrade
            let along = plan.distances[index + 1] - plan.distances[index]
            guard steepest.run > 0, abs(Double(steepest.rise)) > grade * Double(steepest.run), along > 0 else { return nil }
            let length = Double(geometry.length)
            let share = max(0.5, (grade * length - 1) / (grade * along))
            return (plan.distances[index]...plan.distances[index + 1], min(share, 1 - 1 / (grade * along)))
        }
    }
}

extension RealLineLaying {
    /// QUAD-TRACK-PHASE2A-ENGINE (decision 1307): the tracks of a
    /// four-track line beside its first (`main`, the track at the line's
    /// way): one plan for each of `tracks` (the line's second, third and
    /// fourth), each node `offset` of its track off the first's node at
    /// the same distance, as the second track is laid
    /// (``RealWorldDemo/TrackPlan/init(beside:at:offsets:following:)``),
    /// so a ramp between two offsets is one edge leaving and reaching
    /// each node along the line.
    static func quadPlans(
        beside main: RealWorldDemo.TrackPlan, tracks: [QuadTrackLaying.Track], offset: (QuadTrackLaying.Track, Double) -> Double
    ) -> [RealWorldDemo.TrackPlan] {
        let indices = Array(main.distances.indices)
        return tracks.map { track in
            RealWorldDemo.TrackPlan(beside: main, at: indices, offsets: main.distances.map { offset(track, $0) }, following: true)
        }
    }

    /// Decision 1307: the route preferences of a four-track line, by its
    /// stops (`stops` of them): for each leg between two neighbouring
    /// stops, one for each lane and one of no lane, and for each leg a
    /// run drives past stops (decision 605), one of its lane; each to the
    /// platform of the leg's lane's track the way it runs at the stop it
    /// goes to, by its whole way (``LineRoutePreference/tracks``) from the
    /// platform of the stop it leaves on that track (at an end of the
    /// line, its lane's other track, where its trains come in and turn
    /// back), so keeping left or not the way is the same. A leg of no lane
    /// takes the stopping lane's way: a run of no lane, and a train sent
    /// empty, keep off the fast tracks.
    ///
    /// `tracks` is the line's tracks of a lane, by their edges; `allowed`
    /// every edge it laid (its crossovers too); `lineRunsUp`, whether a
    /// train going from a stop to the next one in the line's order runs
    /// up the way (``QuadTrack/up``). A way leaves its lane's track only
    /// where it must (an end's ladder); where no way is found the
    /// preference names its platform alone.
    static func quadRoutePreferences(
        tracks: [TrackEdgeID: QuadTrackLaying.Track], platforms: [(stop: Int, track: QuadTrackLaying.Track, platform: TrackPlatform)],
        runs: [LineRun], stops: Int, lineRunsUp: Bool, allowed: Set<TrackEdgeID>? = nil, in world: GameWorld
    ) -> [LineRoutePreference] {
        guard stops >= 2 else { return [] }
        let allowed = allowed ?? Set(tracks.keys)
        func platform(at stop: Int, on track: QuadTrackLaying.Track) -> TrackPlatform? {
            platforms.filter { $0.stop == stop && $0.track == track }.map(\.platform).min { ($0.edge.number, $0.start) < ($1.edge.number, $1.start) }
        }
        var legs: [(from: Int, to: Int, lane: RunLane?)] = []
        func add(_ from: Int, _ to: Int, _ lane: RunLane?) {
            guard !legs.contains(where: { $0.from == from && $0.to == to && $0.lane == lane }) else { return }
            legs.append((from, to, lane))
        }
        for stop in 0..<(stops - 1) {
            for (from, to) in [(stop, stop + 1), (stop + 1, stop)] {
                for lane in [RunLane?.none, .local, .express] { add(from, to, lane) }
            }
        }
        for run in runs where run.way == nil {
            let step = run.to >= run.from ? 1 : -1
            let calls = stride(from: run.from, through: run.to, by: step).filter { !run.passes.contains($0) }
            for (from, to) in zip(calls, calls.dropFirst()) where abs(to - from) > 1 { add(from, to, run.lane) }
        }
        var preferences: [LineRoutePreference] = []
        for leg in legs {
            let up = (leg.to > leg.from) == lineRunsUp
            let track = QuadTrackLaying.Track(lane: leg.lane ?? .local, up: up)
            guard let destination = platform(at: leg.to, on: track) else { continue }
            let atEnd = leg.from == 0 || leg.from == stops - 1
            let home = atEnd ? QuadTrackLaying.Track(lane: track.lane, up: !up) : track
            // None from a station whose platforms the lane has none of
            // (a fast track's closed one): no train of it starts there.
            guard let origin = platform(at: leg.from, on: home) ?? platform(at: leg.from, on: track) else { continue }
            let walk = Self.quadWalk(
                from: TrackTraversal(edge: origin.edge, direction: up ? .forward : .backward), to: destination.edge,
                keeping: [track, tracks[origin.edge] ?? track], tracks: tracks, allowed: allowed, in: world
            ) ?? []
            preferences.append(LineRoutePreference(from: leg.from, to: leg.to, tracks: walk, platform: destination, lane: leg.lane))
        }
        return preferences
    }

    /// Decision 1307: the shortest way from `start` (the edge a train
    /// stands on, the way it faces) to the edge `goal`, over the edges
    /// `allowed`, each edge of a track not one of `keeping` counted as
    /// far as a million edges: a way that leaves its tracks only where it
    /// must. `nil` where there is none.
    static func quadWalk(
        from start: TrackTraversal, to goal: TrackEdgeID, keeping: [QuadTrackLaying.Track], tracks: [TrackEdgeID: QuadTrackLaying.Track],
        allowed: Set<TrackEdgeID>, in world: GameWorld
    ) -> [TrackTraversal]? {
        let detour = 1e12
        func cost(_ traversal: TrackTraversal) -> Double {
            let length = Double(world.network.edge(traversal.edge)?.length ?? 0)
            guard let track = tracks[traversal.edge], !keeping.contains(track) else { return length }
            return length + detour
        }
        var best: [TrackTraversal: Double] = [start: 0]
        var before: [TrackTraversal: TrackTraversal] = [:]
        var open: Set<TrackTraversal> = [start]
        while let current = open.min(by: { (best[$0] ?? .infinity, $0.edge.number) < (best[$1] ?? .infinity, $1.edge.number) }) {
            open.remove(current)
            if current.edge == goal {
                var walk = [current]
                while let previous = before[walk[0]] { walk.insert(previous, at: 0) }
                return walk
            }
            let here = best[current] ?? .infinity
            for next in world.transitions(after: current) where allowed.contains(next.edge) {
                let reach = here + cost(next)
                if reach < best[next] ?? .infinity {
                    best[next] = reach
                    before[next] = current
                    open.insert(next)
                }
            }
        }
        return nil
    }
}
