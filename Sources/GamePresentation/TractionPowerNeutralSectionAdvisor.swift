import GameCore

/// Decision 1633. A fleet snapshot and regional examples, never a dispatch rule.
public enum TractionPowerNeutralSectionAdvisor {
    private typealias Spec = TractionPowerNeutralSectionSpec
    private typealias Engine = TractionPowerNeutralSectionEngine
    private typealias Profile = Spec.TractionProfile

    public struct Supply: Identifiable, Equatable, Sendable {
        public let system: ElectrificationSystem?
        public var id: String { system?.rawValue ?? "unknown" }
        public let label: String
        public let count: Int
    }

    public struct Crossing: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let supply: String
        public let detail: String?
        public let warning: String?
        let minimumEntryKmh: Int?
        let breakerOpenMetres: Int?
        let blockers: [ElectrificationSystem: [TractionBlocker]]
    }

    public struct Report: Equatable, Sendable {
        public let heading: String
        public let supplies: [Supply]
        public let caption: String
        public let crossings: [Crossing]
    }

    public static func title(in language: DisplayLanguage) -> String {
        language.text("Traction power and neutral sections", "電氣化供電制式與中性區間惰行過相顧問")
    }

    /// The caller only passes a copy-on-write world. Resolve acquired lines,
    /// count formations and run the metre-by-metre search off the main actor.
    @concurrent public static func report(in world: GameWorld, language: DisplayLanguage) async -> Report? {
        guard !world.trains.isEmpty, !Task.isCancelled else { return nil }
        let region = Region(world.geoAnchor)
        let keys = RealLineStock.setKeys(in: world)
        var counts: [ElectrificationSystem: Int] = [:]
        var longest: [String: Train] = [:]
        var unknown = 0
        for train in world.trains {
            guard !Task.isCancelled else { return nil }
            guard let system = supply(of: train, key: keys[train.id], region: region) else {
                unknown += 1
                continue
            }
            counts[system, default: 0] += 1
            // Only the two Taiwanese families have coasting examples with
            // matching single-system stock. Never mix their train lengths.
            if region == .taiwan, system == .ac25k60Hz {
                let highSpeed = keys[train.id].map { $0 == "highSpeed" || $0 == Map3DN700ST.key }
                    ?? (train.type == .highSpeed || (train.type == nil && train.performance.isHighSpeed))
                let family = highSpeed ? "thsr-700t" : "tra-ac25-emu"
                if let previous = longest[family], metres(previous) >= metres(train) { continue }
                longest[family] = train
            }
        }
        var supplies = ElectrificationSystem.allCases.compactMap { system -> Supply? in
            guard let count = counts[system] else { return nil }
            return Supply(system: system, label: label(system, language), count: count)
        }
        if unknown > 0 {
            supplies.append(Supply(system: nil, label: language.text("Unclassified stock", "供電制式不明"), count: unknown))
        }

        var crossings: [Crossing] = []
        for example in region.examples(in: language) {
            guard !Task.isCancelled else { return nil }
            guard let boundary = Spec.boundary(id: example.id) else { continue }
            let crossing = evaluate(boundary, example: example, train: longest[example.profile],
                                    supplies: supplies, language: language)
            crossings.append(crossing)
        }
        guard !Task.isCancelled else { return nil }
        let caption = crossings.isEmpty
            ? language.text("No representative power boundary for this map.", "這張地圖暫無代表供電交界。")
            : language.text("Regional examples only. Speeds and distances are game estimates.",
                            "以下為區域代表案例，速度與距離為遊戲估算值。")
        let heading = language.text("Estimated fleet power systems", "車隊供電制式估算")
        let regionName = region.name(in: language)
        return Report(heading: regionName.map { "\(heading) · \($0)" } ?? heading,
                      supplies: supplies, caption: caption, crossings: crossings)
    }

    // MARK: - Fleet

    /// The train's stored length is centre to centre. Include the last car
    /// too and round up once, after summing the full formation in world units.
    private static func metres(_ train: Train) -> Int {
        let unit = WorldCoordinate.unitsPerMetre
        return Int((train.length + train.carPitch + unit - 1) / unit)
    }

    private static let modelSystems: [String: ElectrificationSystem] = {
        var result: [String: ElectrificationSystem] = [:]
        for profile in Spec.profiles where profile.systems.count == 1 || profile.selfPowered {
            for key in profile.modelKeys {
                result[key] = profile.selfPowered ? .nonElectrified : profile.systems.first
            }
        }
        return result
    }()

    /// Decision 1655: electrification system for every implemented 3D real-stock
    /// set key, combining ``TractionPowerNeutralSectionSpec/profiles`` with the
    /// full set of registered Taiwan, Japan, Hong Kong and Finland models.
    static func supply(forModelKey key: String) -> ElectrificationSystem? {
        if let system = modelSystems[key] { return system }
        switch key {
        case "emu500", "emu700", "emu800", "emu900", "taroko", "puyuma", "pushPull", "pushPullE1000",
             "E200CK", "E500CK", "MINGRI", "STAR", "HAIFENG", "SHANLAN",
             Map3DKyushu800.key, Map3DN700A.key, Map3DN700ST.key:
            return .ac25k60Hz
        case Map3DKyushu783.key:
            return .ac20k60Hz
        case Map3DMTREastRailLine.key, Map3DMTRTuenMaLine.key,
             Map3DFinlandSr2.key, Map3DFinlandSr3.key, Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key:
            return .ac25k50Hz
        case "dieselRailcar", "dieselExpress", "R100CK", "R200CK", "BLUE", "SUMMER", "STEAM", "ALISHAN",
             Map3DAlishanEvi.key,
             Map3DKyushuKiha185.key, Map3DKyushuKiha200.key220, Map3DKyushuAsoboy.key,
             Map3DKyushuTamatebako.key, Map3DKyushuYufuinNoMori.key, Map3DKyushuKawasemiYamasemi.key:
            return .nonElectrified
        case "metroC341", "metroC371", "metroC381", "circular610", "kaohsiung", "taichungGreen", "wenhu",
             Map3DTrainSet.wenhuVAL256Key, Map3DTrainSet.wenhu370Key,
             Map3DTrainSet.sanyingKey, Map3DTrainSet.taoyuanAirport1000Key, Map3DTrainSet.taoyuanAirport2000Key,
             Map3DKitaOsaka8000.key,
             Map3DOsakaMetro20.key, Map3DOsakaMetro22.key, Map3DOsakaMetro23.key,
             Map3DOsakaMetro30000A.key, Map3DOsakaMetro400.key:
            return .dc750ThirdRail
        case "klrtCAF", "klrtCitadis": return .dc750LightRail
        case Map3DNagoyaN1000.key, Map3DNagoya2000.key, Map3DNagoya5050.key, Map3DTokyoMetro1000.key,
             Map3DTokyoMetro2000.key: return .dc600ThirdRail
        case Map3DNagasakiTram.Unit.type3000.key, Map3DNagasakiTram.Unit.type5000.key, Map3DNagasakiTram.Unit.type6000.key,
             Map3DNagasakiTram300.key,
             Map3DKagoshimaTram.Unit.type1000.key, Map3DKagoshimaTram.Unit.type7000.key, Map3DKagoshimaTram.Unit.type7500.key,
             Map3DKagoshimaTram9500.key, Map3DKumamotoTram1200.key:
            return .dc600Tramway
        case Map3DFukuokaAirportLine.key, Map3DFukuokaKaizukaLine.key, Map3DFukuokaNanakumaLine.key,
             Map3DKyushu305.key,
             Map3DKyotoSubway20.key,
             Map3DJRWest207.key, Map3DJRWest271.key, Map3DJRWest281.key, Map3DJRWest321.key, Map3DJRWest323.key,
             Map3DHankyu1300.key, Map3DHankyu2300.key, Map3DHankyu8000.key, Map3DHankyu9000.key,
             Map3DHanshin1000.key, Map3DHanshin5700.key, Map3DHanshin8000.key,
             Map3DKeihan8000.key, Map3DKeihan3000.key, Map3DKeihan13000.key, Map3DKeikyuNew1000.key,
             Map3DKintetsu2610.key, Map3DKintetsu5200.key, Map3DKintetsu5820.key, Map3DKintetsu80000.key, Map3DKintetsu9020.key,
             Map3DNankai8300.key, Map3DNankai50000.key, Map3DNankai12000.key,
             Map3DJRCentral313.key, Map3DJRCentral315.key, Map3DJREastE235.key, Map3DJREastE2331000.key, Map3DJREastE2333000.key,
             Map3DMeitetsu2000.key, Map3DMeitetsu2200.key, Map3DMeitetsu3500.key,
             Map3DJREastE2330.key, Map3DKeio5000.key, Map3DKeikyu2100.key, Map3DOdakyu5000.key, Map3DTokyu2020.key,
             Map3DAonami1000.key,
             Map3DMTRAirportLine.expressKey, Map3DMTRAirportLine.tungChungKey,
             Map3DMTRUrbanLine.key, Map3DMTRSouthIslandLine.key, Map3DMTRDisneylandLine.key:
            return .dc1500Overhead
        default: return nil
        }
    }

    /// RealLineStock knows which set actually runs on a purchased line,
    /// even when the cars in the save are a generic metro type.
    private static func supply(of train: Train, key: String?, region: Region) -> ElectrificationSystem? {
        if let key {
            return supply(forModelKey: key)
        }

        if let type = train.type {
            switch type {
            case .dr1000, .dr3100, .r100ChuKuang, .r200ChuKuang, .blueTrain, .alishan, .steam, .midsummerFormosa:
                return .nonElectrified
            case .emu3000, .emu100, .emu800, .taroko, .puyuma, .pushPull, .e200ChuKuang, .e500ChuKuang,
                 .haiFeng, .shanLan, .mingRi, .formosaStar: return .ac25k60Hz
            case .c381: return .dc750ThirdRail
            case .keikyuNew1000, .jrEastCommuter: return .dc1500Overhead
            case .highSpeed: return region.highSpeed
            case .a, .b, .c, .d, .l: return region.metro
            default: return nil
            }
        }
        guard let preset = PerformancePreset(matching: train.performance) else { return nil }
        switch preset {
        case .dieselRailcar, .dieselExpress, .forestRailway, .r100ChuKuang, .r200ChuKuang, .steam, .midsummerFormosa:
            return .nonElectrified
        case .highSpeed: return region.highSpeed
        case .metro: return region.metro
        case .metroC381: return .dc750ThirdRail
        case .local: return region.local
        case .emu3000, .emu100, .emu800, .taroko, .puyuma, .pushPull, .e200ChuKuang, .e500ChuKuang,
             .haiFeng, .mingRi, .formosaStar: return .ac25k60Hz
        case .keikyuNew1000: return .dc1500Overhead
        default: return nil
        }
    }

    /// Families sharing a supply (e.g. TRA and THSR) have identical
    /// electrical blockers. Keep multi-system capability out of this lookup.
    private static let singleSupplyProfiles: [ElectrificationSystem: Profile] = {
        var result: [ElectrificationSystem: Profile] = [:]
        for profile in Spec.profiles {
            if profile.selfPowered { result[.nonElectrified] = profile }
            if profile.systems.count == 1, let system = profile.systems.first { result[system] = profile }
        }
        return result
    }()

    // MARK: - Map

    /// Coarse corridor selection from the original map centre in E7.
    /// The discovery catalogue currently distinguishes only two Japanese maps.
    private enum Region {
        case taiwan, kyushu, sanyo, kansai, chubu, hokuriku, kanto, tohoku, hokkaido, other

        init(_ anchor: GeoAnchor?) {
            guard let anchor else { self = .other; return }
            let lat = anchor.latitude, lon = anchor.longitude
            let country = CountryLookup.country(at: anchor)
            // CountryLookup defaults to TW outside its coverage.
            if (215_000_000...265_000_000).contains(lat), (1_180_000_000...1_225_000_000).contains(lon),
               country == "TW" {
                self = .taiwan
                return
            }
            guard country == "JP" else { self = .other; return }
            switch (lat, lon) {
            case (415_000_000..., _): self = .hokkaido
            case (370_000_000..., 1_390_000_000...): self = .tohoku
            case (_, 1_390_000_000...): self = .kanto
            case (356_000_000..., 1_360_000_000...): self = .hokuriku
            case (_, 1_365_000_000...): self = .chubu
            case (_, 1_345_000_000...): self = .kansai
            case (_, 1_320_000_000...): self = .sanyo
            case (308_000_000..., _): self = .kyushu
            default: self = .other
            }
        }

        var highSpeed: ElectrificationSystem? {
            switch self {
            case .hokkaido, .tohoku: .ac25k50Hz
            case .other: nil
            default: .ac25k60Hz
            }
        }

        var local: ElectrificationSystem? {
            switch self {
            case .hokkaido, .tohoku: .ac20k50Hz
            case .kyushu, .hokuriku: .ac20k60Hz
            case .taiwan: .ac25k60Hz
            case .other: nil
            default: .dc1500Overhead
            }
        }

        var metro: ElectrificationSystem? {
            switch self {
            case .taiwan, .kansai: .dc750ThirdRail
            case .chubu: .dc600ThirdRail
            case .kyushu, .kanto: .dc1500Overhead
            default: nil
            }
        }

        func name(in language: DisplayLanguage) -> String? {
            switch self {
            case .taiwan: language.text("Taiwan", "台灣")
            case .kyushu: language.text("Kyushu and Yamaguchi", "九州與山口")
            case .sanyo: language.text("Sanyo", "山陽")
            case .kansai: language.text("Kansai", "關西")
            case .chubu: language.text("Chubu", "中部")
            case .hokuriku: language.text("Hokuriku", "北陸")
            case .kanto: language.text("Kanto", "關東")
            case .tohoku: language.text("Tohoku", "東北")
            case .hokkaido: language.text("Hokkaido", "北海道")
            case .other: nil
            }
        }

        func examples(in language: DisplayLanguage) -> [Example] {
            switch self {
            case .taiwan:
                [Example("tra-qidu", language.text("Badu → Qidu phase break", "八堵 → 七堵分相區"), "tra-ac25-emu", "EMU3000"),
                 Example("thsr-hsinchu-miaoli", language.text("THSR Hsinchu → Miaoli phase break", "高鐵新竹 → 苗栗分相區"), "thsr-700t", "700T"),
                 Example("sandiaoling", language.text("Sandiaoling · end of electrification", "三貂嶺・電化終點"))]
            case .kyushu, .sanyo:
                [Example("moji", language.text("Shimonoseki → Moji AC/DC dead section", "下關 → 門司交直流死區"), "acdc-60hz-emu", "415")]
            case .kansai:
                [Example("ikoma", language.text("Ikoma · Keihanna and Nara lines", "生駒・京阪奈線與奈良線")),
                 .tsuruga(language),
                 Example("kinosakionsen", language.text("Kinosaki Onsen · end of electrification", "城崎溫泉・電化終點"))]
            case .chubu:
                [Example("nagoya-fushimi", language.text("Fushimi · Higashiyama and Tsurumai lines", "伏見・東山線與鶴舞線")),
                 Example("fujikawa", language.text("Fujikawa phase break", "富士川分相區"))]
            case .hokuriku: [.tsuruga(language), .karuizawa(language)]
            case .kanto:
                [Example("toride-fujishiro", language.text("Toride → Fujishiro AC/DC dead section", "取手 → 藤代交直流死區"), "acdc-50hz-emu", "E531"),
                 .karuizawa(language)]
            case .hokkaido, .tohoku, .other: []
            }
        }
    }

    private struct Example {
        let id: String
        let title: String
        let profile: String
        let series: String

        init(_ id: String, _ title: String, _ profile: String = "", _ series: String = "") {
            self.id = id
            self.title = title
            self.profile = profile
            self.series = series
        }

        static func tsuruga(_ language: DisplayLanguage) -> Self {
            Self("tsuruga-minamiimajo", language.text("Tsuruga → Minami-Imajo AC/DC dead section", "敦賀 → 南今庄交直流死區"), "acdc-60hz-emu", "521")
        }

        static func karuizawa(_ language: DisplayLanguage) -> Self {
            Self("karuizawa-sakudaira", language.text("Karuizawa → Sakudaira frequency change", "輕井澤 → 佐久平異頻切換"))
        }
    }

    // MARK: - Passage

    private static func evaluate(_ boundary: Spec.BoundarySection, example: Example, train: Train?,
                                 supplies: [Supply], language: DisplayLanguage) -> Crossing {
        let a = label(boundary.sideA, language)
        let b = boundary.sideB == .nonElectrified ? language.text("No wire", "非電化") : label(boundary.sideB, language)
        let supply = boundary.sideA == boundary.sideB ? a : "\(a) → \(b)"
        var blockers: [ElectrificationSystem: [TractionBlocker]] = [:]
        var warnings: [String] = []
        for row in supplies {
            guard let system = row.system, let profile = singleSupplyProfiles[system] else { continue }
            let reasons = Engine.crossingBlockers(profile, boundary)
            guard let first = reasons.first else { continue }
            blockers[system] = reasons
            // A physical separation affects every train, including diesels.
            if reasons.contains(.boundaryClosed) { continue }
            let reason = reasonText(first, language)
            warnings.append(language.text("\(row.label) × \(row.count) cannot cross · \(reason)",
                                          "\(row.label) × \(row.count) 無法直通・\(reason)"))
        }

        var minimum: Int?
        var distance: Int?
        let detail: String?
        switch boundary.passage {
        case .notPassable:
            detail = nil
            warnings = [reasonText(.boundaryClosed, language)]
        case .selfPoweredOnly:
            detail = language.text("Only self-powered trains can continue.", "僅自帶動力的列車可繼續行駛。")
        case .groundSwitchedChangeover:
            detail = language.text("Ground switching · no coasting required", "地面切換・無須惰行")
        case .driverNotchOff, .automaticOnboard:
            let method = boundary.passage == .automaticOnboard
                ? language.text("Automatic cut-off", "車上自動斷電")
                : language.text("Manual cut-off", "司機斷電")
            if let base = Spec.profile(id: example.profile) {
                let profile = train.map { formation(base, train: $0) } ?? base
                let source = train.map { "\($0.name) · \($0.carsText(in: language))" }
                    ?? language.text("Reference train · \(example.series)", "參考車型・\(example.series)")
                if let speed = Engine.minimumEntryKmh(profile, boundary, fromSideA: true),
                   speed <= Engine.entryLimitKmh(profile, boundary) {
                    let metres = Engine.coastingMetres(profile, boundary)
                    minimum = speed
                    distance = metres
                    let figures = language.text("Minimum entry \(speed) km/h · main breaker open for \(metres) m",
                                                "最低進相速度 \(speed) km/h・主斷路器斷開距離 \(metres) m")
                    detail = "\(source) · \(method)\n\(figures)"
                } else {
                    detail = source
                    warnings.insert(language.text("Cannot coast through within the speed limit.", "在速限內無法惰行通過。"), at: 0)
                }
            } else {
                detail = method
            }
        }
        return Crossing(id: boundary.id, title: example.title, supply: supply, detail: detail,
                        warning: warnings.isEmpty ? nil : warnings.joined(separator: "\n"),
                        minimumEntryKmh: minimum, breakerOpenMetres: distance, blockers: blockers)
    }

    private static func formation(_ base: Profile, train: Train) -> Profile {
        Profile(id: base.id, nameZH: base.nameZH, examples: base.examples, modelKeys: base.modelKeys,
                systems: base.systems, collectors: base.collectors, selfPowered: base.selfPowered,
                resistance: base.resistance, rotatingMassPercent: base.rotatingMassPercent,
                maxKmh: min(base.maxKmh, Int(train.performance.topSpeed)), lengthMetres: metres(train))
    }

    private static func label(_ system: ElectrificationSystem, _ language: DisplayLanguage) -> String {
        switch system {
        case .ac20k50Hz, .ac20k60Hz, .ac25k50Hz, .ac25k60Hz:
            let kv = system.volts / 1_000
            return language.text("AC \(kv) kV \(system.hertz) Hz", "交流 \(kv) kV \(system.hertz) Hz")
        case .dc750ThirdRail, .dc600ThirdRail:
            return language.text("DC \(system.volts) V third rail", "直流 \(system.volts) V 第三軌")
        case .dc750LightRail:
            return language.text("DC 750 V light rail", "直流 750 V 輕軌")
        case .dc1500Overhead, .dc600Tramway:
            return language.text("DC \(system.volts) V overhead", "直流 \(system.volts) V 架空線")
        case .nonElectrified:
            return language.text("Diesel · no wire needed", "柴油動力・可行駛非電化路段")
        }
    }

    private static func reasonText(_ blocker: TractionBlocker, _ language: DisplayLanguage) -> String {
        switch blocker {
        case .missingPantograph: language.text("No pantograph", "缺少集電弓")
        case .missingThirdRailShoe: language.text("No third-rail shoe", "缺少第三軌集電靴")
        case .missingACTransformer: language.text("No AC transformer", "缺少交流變壓器")
        case let .unsupportedFrequency(hertz): language.text("Unsupported frequency · \(hertz) Hz", "不支援 \(hertz) Hz")
        case let .unsupportedVoltage(volts): language.text("Unsupported voltage · \(volts) V", "不支援 \(volts) V")
        case .needsSelfPower: language.text("Self power required", "需要自帶動力")
        case .boundaryClosed: language.text("Third rail and overhead lines have no through track here.", "此處第三軌與架空線路段無法直通。")
        }
    }
}
