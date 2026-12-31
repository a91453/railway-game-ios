import GameCore

/// Decision 536: the trains of a real line the company bought (decision
/// 315, decision 400) are drawn and named as the line's own stock, the
/// same as before it was bought (``Map3DRealTrains/formation(system:id:name:)``):
/// the Neiwan Line's DR1000 railcars, the Danhai light rail's own trains,
/// the Xinbeitou Branch Line's C371. So are the trains the player puts on
/// the line later. Only how they look and what they are called: their
/// performance, type and cars stay GameCore's, as bought.
public enum RealLineStock {
    /// The formation (``Map3DRealTrains/Formation``) of the real line `id`
    /// (``LineAcquisition/realLine``, `"tra:NEIWAN"`), `nil` for a line the
    /// game has no set of its own for.
    static func formation(ofRealLine id: String) -> Map3DRealTrains.Formation? {
        guard let colon = id.firstIndex(of: ":") else { return nil }
        let system = String(id[..<colon]), network = String(id[id.index(after: colon)...])
        let name = system == "tra" ? RealBranchLine.names[network]?.chinese ?? network : network
        let formation = Map3DRealTrains.formation(system: system, id: network, name: name)
        return formation.key.isEmpty ? nil : formation
    }

    /// The set key the trains of the real line `id`
    /// (``LineAcquisition/realLine``, `"tra:NEIWAN"`) are drawn as, `nil`
    /// for a line the game has no set of its own for.
    static func setKey(ofRealLine id: String) -> String? {
        formation(ofRealLine: id)?.key
    }

    /// Decision 1813: every set key drawn on the real line `id` (primary,
    /// alternate, and per-run formations), empty for a line the game has no
    /// set of its own for.
    static func allSetKeys(ofRealLine id: String) -> Set<String> {
        guard let formation = formation(ofRealLine: id) else { return [] }
        var keys: Set<String> = [formation.key]
        if let alternate = formation.alternate { keys.insert(alternate) }
        keys.formUnion(formation.runs.values.map(\.key))
        return keys
    }

    /// The set key train number `number` of the real line `id` is drawn as:
    /// its ``Map3DRealTrains/Formation/alternate`` for odd-numbered trains
    /// (matching ``Map3DRealTrains/formation(of:system:number:locked:)``),
    /// otherwise its primary key. Decision 1596: a train whose number is
    /// one of its ``Map3DRealTrains/Formation/runs`` the set of that run,
    /// only on a line whose runs follow the train's number
    /// (``Map3DRealTrains/Formation/runsFollowTrainNumber``).
    static func setKey(ofRealLine id: String, number: Int) -> String? {
        guard let formation = formation(ofRealLine: id) else { return nil }
        if formation.runsFollowTrainNumber, let own = formation.runs[number] { return own.key }
        return formation.alternate.map { number % 2 != 0 ? $0 : formation.key } ?? formation.key
    }

    /// The set key each train on a line `world` bought is drawn as
    /// (``setKey(ofRealLine:number:)``), by train: every train the line has,
    /// those it was bought with and those put on it since.
    /// Decision 1127: but a train of the Yilan Line on a limited express
    /// run, as that run's own stock. Decision 1152 (continued): and a
    /// train of the Hohi Line on an ASO BOY! run, decision 1164: or a
    /// local one (``hohiKey(of:in:)``). Decision 1765: and a train of the
    /// North-Link, Taitung, South-Link or Pingtung Line on a limited
    /// express run, as that run's own stock (``TaiwanTrunkExpressRuns``).
    static func setKeys(in world: GameWorld) -> [TrainID: String] {
        var keys: [TrainID: String] = [:]
        for acquisition in world.acquisitions where acquisition.kind == .railway {
            guard let id = acquisition.line, let line = world.line(id: id),
                  let formation = formation(ofRealLine: acquisition.realLine) else { continue }
            // Decision 1127: the Yilan Line's limited expresses, by the
            // run each train is on (``YilanLineExpressRuns``).
            let yilan = acquisition.realLine == RealBranchLine.yilanLine
            let hohi = acquisition.realLine == Self.hohiLine
            // Decision 1765: the four eastern and southern trunk lines',
            // each by its own table.
            let trunk = TaiwanTrunkExpressRuns.byLine[acquisition.realLine] != nil
            for train in line.assignedTrains {
                if yilan, let own = world.train(id: train).flatMap(YilanLineExpressRuns.setKey(of:)) {
                    keys[train] = own
                    continue
                }
                if trunk, let own = world.train(id: train).flatMap({ TaiwanTrunkExpressRuns.setKey(of: $0, onRealLine: acquisition.realLine) }) {
                    keys[train] = own
                    continue
                }
                if hohi, let own = world.train(id: train).flatMap({ hohiKey(of: $0, in: world) }) {
                    keys[train] = own
                    continue
                }
                // Decision 1596: only where the runs follow the train's
                // number; the Hohi Line's and the Sanyo Shinkansen's are
                // the runs of the line's day.
                if formation.runsFollowTrainNumber, let own = formation.runs[train.rawValue] {
                    keys[train] = own.key
                    continue
                }
                keys[train] = formation.alternate.map { train.rawValue % 2 != 0 ? $0 : formation.key } ?? formation.key
            }
        }
        return keys
    }

    /// Decision 1596: what the trains of the real line `id` are called
    /// (``lineName(ofSet:in:)`` of its set), but the Hanshin Main Line's
    /// three fleets together (decisions 1457 and 1473): its set, the 1000
    /// series, is also the only stock of lines that run no other.
    static func lineName(ofRealLine id: String, in language: DisplayLanguage) -> String? {
        if id == "hanshin:HS" {
            return language.text("Hanshin Series 1000 / 5700 / 8000", "阪神 1000 系／5700 系／8000 系")
        }
        // Decision 1765: the fleets decision 1755 gave the Hanshin Namba
        // Line (its 1000 series, Kintetsu's 5820 and 9020 through from
        // Nara), the Kintetsu Namba and Nara Lines (the 5820, 9020 and 8A)
        // and the Sanyo Shinkansen (the N700S, Kyushu's N700 on the
        // Mizuho and Sakura, the 500 series on the Kodama).
        switch id {
        case "hanshin:HSN":
            return trilingual(language, "Hanshin Series 1000, Kintetsu 5820 / 9020", "阪神 1000 系、近鐵 5820 系／9020 系", "阪神1000系、近鉄5820系・9020系")
        case "kintetsu:A":
            return trilingual(language, "Kintetsu Series 5820 / 9020 / 8A", "近鐵 5820 系／9020 系／8A 系", "近鉄5820系・9020系・8A系")
        case "sanyoshinkansen:SY", "sanyoshinkansen:SYK":
            return trilingual(language, "N700S / N700A / N700 / Series 500", "N700S／N700A／N700／500 系", "N700S・N700A・N700・500系")
        case "tokaidoshinkansen:TK":
            return trilingual(language, "N700S / N700A", "N700S／N700A", "N700S・N700A")
        // Decision 1843: Fukuoka Subway Airport Line shares runs with JR Kyushu 305 series.
        case "fksubway:K":
            return trilingual(language, "Fukuoka subway Airport line / JR Kyushu 305 series", "福岡市地鐵空港線／JR 九州 305 系", "福岡市地下鉄空港線・JR九州305系")
        // Decision 1843: Nagasaki and Kagoshima tram lines pair classic high-floor fleets with low-floor fleets.
        case "nagasakitram:1", "nagasakitram:3":
            return trilingual(language, "Nagasaki Tram 200 / 300 / 3000 / 5000 / 6000 types", "長崎電氣軌道 200／300／3000／5000／6000 形", "長崎電気軌道 200・300・3000・5000・6000形")
        case "kagoshimatram:1", "kagoshimatram:2":
            return trilingual(language, "Kagoshima City Tram 1000 / 7000 / 7500 / 9500 types", "鹿兒島市電 1000／7000／7500／9500 形", "鹿児島市電 1000・7000・7500・9500形")
        // Decision 1793: Nippo Line south runs four-car 787 and 783 series expresses.
        case "jrkyushu:NS":
            return trilingual(language, "Series 787 / 783", "787／783 系", "787／783系")
        // Decision 1810 & decision 1813: Keihan Main & Oto Lines run 8000,
        // 3000 and 13000 series; Nakanoshima Line runs 3000 and 13000 series.
        case "keihan:KH":
            return trilingual(language, "Keihan Series 8000 / 3000 / 13000", "京阪 8000 系／3000 系／13000 系", "京阪8000系・3000系・13000系")
        case "keihan:KHN":
            return trilingual(language, "Keihan Series 3000 / 13000", "京阪 3000 系／13000 系", "京阪3000系・13000系")
        // Decision 1817: Nankai Main Line runs four-car 8300 commuter and 12000 express sets.
        case "nankai:NK":
            return trilingual(language, "Nankai Series 8300 / 12000", "南海 8300 系／12000 系", "南海8300系・12000系")
        default:
            break
        }
        return setKey(ofRealLine: id).flatMap { lineName(ofSet: $0, in: language) }
    }

    /// Decision 1765: a name written out in each language, for names the
    /// translation table does not hold.
    private static func trilingual(_ language: DisplayLanguage, _ english: String, _ chinese: String, _ japanese: String) -> String {
        switch language {
        case .english: english
        case .traditionalChinese: chinese
        case .japanese: japanese
        }
    }

    /// The Hohi Line (decision 1144).
    static let hohiLine = "jrkyushu:HH"

    /// Decision 1152 (continued) & decision 1773: the morning Kumamoto–Miyaji
    /// sightseeing runs (departing before 13:00) draw as the ASO BOY! and the
    /// afternoon runs (departing from 13:00) as the Kawasemi Yamasemi (the
    /// Kyushu Odan runs through to Oita). Decision 1164: the KiHa 220's on a
    /// local run between Miyaji and Bungo-Taketa, the KiHa 200's on one from
    /// the Oita side to Miyaji (Oita, Mie-machi). `nil` otherwise, the line's
    /// KiHa 185. GameCore's runs carry no stock and any train takes any run,
    /// as on the Yilan Line (``YilanLineExpressRuns``).
    static func hohiKey(of train: Train, in world: GameWorld) -> String? {
        guard let first = train.timetable.first, let last = train.timetable.last, train.timetable.count > 1 else { return nil }
        let ends = Set([first.station, last.station].compactMap { world.station(id: $0)?.name })
        guard ends.contains("宮地") else { return nil }
        if ends.contains("熊本") {
            let departure = (first.departure.seconds % GameTime.secondsPerDay + GameTime.secondsPerDay) % GameTime.secondsPerDay
            return departure < 13 * GameTime.secondsPerHour ? Map3DKyushuAsoboy.key : Map3DKyushuKawasemiYamasemi.key
        }
        if ends.contains("豐後竹田") { return Map3DKyushuKiha200.key220 }
        if !ends.isDisjoint(with: ["大分", "三重町"]) { return Map3DKyushuKiha200.key }
        return nil
    }

    /// What a train drawn as set `key` is called, `nil` for a set that is
    /// no real line's stock.
    static func name(ofSet key: String, in language: DisplayLanguage) -> String? {
        switch key {
        case "dieselRailcar": language.text("DR1000 railcar", "DR1000 柴油客車")
        case "emu800": language.text("EMU800 local", "EMU800 區間車")
        case "emu500": language.text("EMU500 local", "EMU500 區間車")
        case "emu900": language.text("EMU900 local", "EMU900 區間車")
        case "danhaiLRT": language.text("Danhai light rail train", "淡海輕軌列車")
        case "ankengLRT": language.text("Ankeng light rail train", "安坑輕軌列車")
        case "metroC371": language.text("Taipei Metro C371", "北捷 C371")
        case "metroC381": language.text("Taipei Metro C381", "北捷 C381")
        case "wenhu": language.text("Wenhu Line train", "文湖線列車")
        case Map3DTrainSet.wenhuVAL256Key: language.text("Wenhu Line VAL256", "文湖線 VAL256")
        case Map3DTrainSet.wenhu370Key: language.text("Wenhu Line Type 370", "文湖線 370 型")
        case Map3DTrainSet.sanyingKey: language.text("Sanying Line train", "三鶯線列車")
        case "taichungGreen": language.text("Taichung Metro Green Line train", "臺中捷運綠線列車")
        case "circular610": language.text("Circular Line train", "環狀線列車")
        case "kaohsiung": language.text("Kaohsiung Metro train", "高雄捷運列車")
        case Map3DTrainSet.taoyuanAirport1000Key: language.text("Airport MRT Type 1000", "機場捷運 1000 型")
        case "klrtCAF": language.text("Kaohsiung light rail CAF Urbos", "高雄輕軌 CAF Urbos")
        case "klrtCitadis": language.text("Kaohsiung light rail Citadis", "高雄輕軌 Citadis")
        // Decision 1765: the Taiwan Railway's limited expresses (decisions
        // 1127 and 1765), its fourth local fleet, the High Speed Rail's and
        // the Alishan Forest Railway's trains.
        case "emu700": language.text("EMU700 local", "EMU700 區間車")
        case "emu3000": language.text("EMU3000 Tze-Chiang", "EMU3000 新自強號")
        case "puyuma": language.text("TEMU2000 Puyuma", "TEMU2000 普悠瑪號")
        case "taroko": language.text("TEMU1000 Taroko", "TEMU1000 太魯閣號")
        case "pushPull", "pushPullE1000": language.text("Push-pull Tze-Chiang", "推拉式自強號")
        case Map3DRealTrains.dr3100.key: language.text("DR3100 diesel Tze-Chiang", "DR3100 柴聯自強號")
        case "E200CK": language.text("Chu-Kuang, E200 locomotive", "莒光號（E200 電力機車）")
        case "BLUE": language.text("Blue Train sightseeing train", "藍皮解憂號")
        case Map3DTHSR700T.key: language.text("THSR 700T", "台灣高鐵 700T")
        case "ALISHAN": language.text("Alishan Forest Railway mountain train", "阿里山林鐵登山列車")
        // Decision 2450.
        case Map3DAlishanEvi.key: language.text("Alishan Evi (Senli)", "森里號（Evi）")
        // Decision 1765: Hong Kong's, Fukuoka's, the Kitakyushu Monorail's
        // and Finland's trains, by the garage's names; the resort line's
        // by what it is, not the resort's name.
        case Map3DMTRAirportLine.expressKey: language.text("Hong Kong Airport Express train", "香港機場快綫列車")
        case Map3DMTRAirportLine.tungChungKey: language.text("Hong Kong Tung Chung line train", "香港東涌綫列車")
        case Map3DMTREastRailLine.key: language.text("Hong Kong East Rail line train", "香港東鐵綫列車")
        case Map3DMTRUrbanLine.key: language.text("Hong Kong urban line train", "香港市區綫列車")
        case Map3DMTRSouthIslandLine.key: language.text("Hong Kong South Island line train", "香港南港島綫列車")
        case Map3DMTRDisneylandLine.key: trilingual(language, "Hong Kong bay resort shuttle train", "香港海灣樂園接駁列車", "香港ベイリゾート連絡電車")
        case Map3DFukuokaAirportLine.key: language.text("Fukuoka subway Airport line train", "福岡市地鐵空港線列車")
        case Map3DFukuokaNanakumaLine.key: language.text("Fukuoka subway Nanakuma line train", "福岡市地鐵七隈線列車")
        // Decision 1783: the Kitakyushu Monorail's 1000 series.
        case Map3DGuidedMonorail.key: language.text("Kitakyushu Monorail 1000 series", "北九州單軌 1000 形")
        case Map3DFinlandSr2.key: language.text("Finnish intercity, Sr2 electric", "芬蘭城際列車（Sr2 電力機車）")
        case Map3DFinlandSr3.key: language.text("Finnish intercity, Sr3 electric", "芬蘭城際列車（Sr3 電力機車）")
        case Map3DFinlandSleeper.key: language.text("Finnish night train, double-deck sleepers (Sr2)", "芬蘭夜車（雙層臥鋪車，Sr2）")
        case Map3DFinlandSleeper.sr3Key: language.text("Finnish night train, double-deck sleepers (Sr3)", "芬蘭夜車（雙層臥鋪車，Sr3）")
        // TAP-FREEZE-151: the Kyushu and Nishi-Kyushu Shinkansen's
        // (decisions 977, 978 and 998).
        case Map3DN700S.key: language.text("N700S", "N700S")
        case Map3DN700A.key: language.text("N700A", "N700A")
        case Map3DN700ST.key: language.text("N700ST", "N700ST")
        case Map3DSeries700.key: language.text("Series 700", "700 系")
        case Map3DKyushuN700.key: language.text("N700", "N700")
        case Map3DKyushu800.key: language.text("Series 800", "800 系")
        case Map3DN700SKamome.key: language.text("N700S Kamome", "N700S かもめ")
        // Decision 1028 (continued): the Relay Kamome's.
        case Map3DKyushu885.key: language.text("Series 885", "885 系")
        case Map3DKyushu787.key: language.text("Series 787", "787 系")
        // Decision 1793: JR Kyushu's 783 series Hyper Saloon on Nippo Line south.
        case Map3DKyushu783.key: language.text("Series 783", "783 系")
        // Decision 1843: JR Kyushu's 305 series on Chikuhi / Fukuoka Subway Airport Line through runs.
        case Map3DKyushu305.key: language.text("JR Kyushu 305 series", "JR 九州 305 系")
        // Decision 1144 & decision 1773: the Hohi Line's sightseeing expresses.
        case Map3DKyushuAsoboy.key: language.text("ASO BOY!", "ASO BOY!")
        case Map3DKyushuKawasemiYamasemi.key: language.text("Kawasemi Yamasemi", "翡翠 山翡翠")
        // Decision 1152: the Hohi and Nippo lines' local trains.
        case Map3DKyushu815.key: language.text("Series 815", "815 系")
        // Decision 1152: the Sonic's older fleet.
        case Map3DKyushu883.key: language.text("Series 883", "883 系")
        case Map3DKyushuKiha185.key: language.text("KiHa 185 series", "キハ185 系")
        // Decision 1164: the Hohi Line's local railcars.
        case Map3DKyushuKiha200.key: language.text("KiHa 200 series", "キハ200 系")
        case Map3DKyushuKiha200.key220: language.text("KiHa 220", "キハ220 形")
        // Decision 1551: Nagoya's Higashiyama Line.
        case Map3DNagoyaN1000.key: language.text("Nagoya Municipal N1000", "名古屋市營 N1000 形")
        case Map3DNagoya2000.key: language.text("Nagoya Municipal 2000", "名古屋市營 2000 形")
        case Map3DNagoya5050.key: language.text("Nagoya Municipal 5050", "名古屋市營 5050 形")
        // Decision 1274: Kansai's three lines' trains.
        case Map3DJRWest223.key: language.text("Series 223-2000", "223 系 2000 番台")
        case Map3DHankyu2300.key: language.text("Hankyu Series 2300", "阪急 2300 系")
        case Map3DOsakaMetro30000.key: language.text("Series 30000", "30000 系")
        // Decision 1440: the Chuo and Sakaisuji Lines' trains.
        case Map3DOsakaMetro400.key: language.text("Series 400", "400 系")
        // Decision 1474: the Chuo Line's 30000A series.
        case Map3DOsakaMetro30000A.key: language.text("Series 30000A", "30000A 系")
        // Decision 1475: the Chuo Line's alternate 20 series fleet.
        case Map3DOsakaMetro20.key: language.text("Series 20", "20 系")
        case Map3DOsakaMetro66.key: language.text("Series 66", "66 系")
        // Decision 1464: the Tanimachi and Yotsubashi Lines' commuter trains.
        case Map3DOsakaMetro22.key: language.text("Series 22", "22 系")
        case Map3DOsakaMetro23.key: language.text("Series 23", "23 系")
        // Decision 1469: the Sennichimae Line's trains.
        case Map3DOsakaMetro25.key: language.text("Series 25", "25 系")
        // Decision 1291: the JR Kyoto and Kobe Lines' other fleet, and
        // Kansai's trains for the lines not yet on sale.
        case Map3DJRWest225.key: language.text("Series 225-100", "225 系 100 番台")
        case Map3DKeihan8000.key: language.text("Keihan Series 8000", "京阪 8000 系")
        // Decision 1810: Keihan's 3000 series (2nd-gen) on Nakanoshima & Main Lines.
        case Map3DKeihan3000.key: language.text("Keihan Series 3000", "京阪 3000 系")
        // Decision 1813: Keihan's 13000 series (20-bandai) commuter fleet on Main & Nakanoshima Lines.
        case Map3DKeihan13000.key: language.text("Keihan Series 13000", "京阪 13000 系")
        case Map3DHanshin1000.key: language.text("Hanshin Series 1000", "阪神 1000 系")
        case Map3DShinkansen500.key: language.text("Series 500", "500 系")
        case Map3DJRWest271.key: language.text("Series 271 Haruka", "271 系 HARUKA")
        // Decision 1294: Kansai's four flagship trains.
        case Map3DJRWest281.key: language.text("Series 281 Haruka", "281 系 HARUKA")
        case Map3DJRWest323.key: language.text("Series 323", "323 系")
        case Map3DKintetsu80000.key: language.text("Kintetsu Series 80000 Hinotori", "近鐵 80000 系「火之鳥」")
        case Map3DNankai50000.key: language.text("Nankai Series 50000 Rapi:t", "南海 50000 系 Rapi:t")
        // Decision 1461: the Nankai Main Line's commuter trains.
        case Map3DNankai8300.key: language.text("Nankai Series 8300", "南海 8300 系")
        // Decision 1817: the Nankai Main Line's four-car 12000 series express fleet.
        case Map3DNankai12000.key: language.text("Nankai 12000 series", "南海 12000 系")
        // Decision 1441: Kintetsu commuter sets.
        case Map3DKintetsu5200.key: language.text("Kintetsu Series 5200", "近鐵 5200 系")
        case Map3DKintetsu2610.key: language.text("Kintetsu Series 2610", "近鐵 2610 系")
        case Map3DKintetsu5820.key: language.text("Kintetsu Series 5820", "近鐵 5820 系")
        case Map3DKintetsu8A.key: language.text("Kintetsu Series 8A", "近鐵 8A 系")
        case Map3DKintetsu9020.key: language.text("Kintetsu Series 9020", "近鐵 9020 系")
        // Decision 1442: the JR Takarazuka, Gakkentoshi and Tozai Lines' trains.
        case Map3DJRWest321.key: language.text("Series 321", "321 系")
        case Map3DJRWest207.key: language.text("Series 207 refurbished", "207 系體質改善車")
        // Decisions 1550 and 1567: Nagoya's JR Central trains.
        case Map3DJRCentral313.key: language.text("JR Central 313 series", "JR 東海 313 系")
        case Map3DJRCentral315.key: language.text("JR Central 315 series", "JR 東海 315 系")
        // Decision 1691: the Yamanote Line's eleven-car E235 series 0.
        case Map3DJREastE235.key: language.text("JR East E235 series", "JR 東日本 E235 系")
        // Decision 1695: the Keihin-Tohoku and Negishi Lines' ten-car E233 series 1000.
        case Map3DJREastE2331000.key: language.text("JR East E233-1000 series", "JR 東日本 E233 系 1000 番台")
        // Decision 1697: the Tokaido Line's fifteen-car E233-3000 (10 + 5).
        case Map3DJREastE2333000.key: language.text("JR East E233-3000 series", "JR 東日本 E233 系 3000 番台")
        // Decision 1710: the Ginza Line's six-car 1000 series.
        case Map3DTokyoMetro1000.key: language.text("Tokyo Metro 1000 series", "東京地下鐵 1000 系")
        // Decision 1718: the Marunouchi Line's six-car 2000 series.
        case Map3DTokyoMetro2000.key: language.text("Tokyo Metro 2000 series", "東京地下鐵 2000 系")
        // Decision 1726: the Keio Line's ten-car second 5000 series.
        case Map3DKeio5000.key: language.text("Keio 5000 series", "京王 5000 系")
        // Decision 1733: the Keikyu Main Line's eight-car 2100 series express.
        case Map3DKeikyu2100.key: language.text("Keikyu 2100 series", "京急 2100 形")
        // Decision 1742: the Odakyu Line's ten-car second 5000 series.
        case Map3DOdakyu5000.key: language.text("Odakyu 5000 series", "小田急 5000 形")
        // Decision 1757: the Den-en-toshi Line's ten-car 2020 series.
        case Map3DTokyu2020.key: language.text("Tokyu 2020 series", "東急電鐵 2020 系")
        // Decision 1450: the Hankyu Kobe and Takarazuka Lines' trains.
        case Map3DHankyu1000.key: language.text("Hankyu Series 1000", "阪急 1000 系")
        // Decision 1465: the Hankyu Kobe Line's alternate 8000 series fleet.
        case Map3DHankyu8000.key: language.text("Hankyu Series 8000", "阪急 8000 系")
        // Decision 1466: the Hankyu Takarazuka Line's alternate 9000 series fleet.
        case Map3DHankyu9000.key: language.text("Hankyu Series 9000", "阪急 9000 系")
        // Decision 1468: the Hankyu Kyoto and Sakaisuji Lines' alternate 1300 series fleet.
        case Map3DHankyu1300.key: language.text("Hankyu Series 1300", "阪急 1300 系")
        case Map3DAonami1000.key: language.text("Aonami 1000 series", "青波線 1000 形")
        // Decision 1453: the Kyoto Municipal Subway Karasuma Line's trains.
        case Map3DKyotoSubway20.key: language.text("Kyoto Subway Series 20", "京都市營地下鐵 20 系")
        // Decision 1455: the Kita-Osaka Kyuko's trains, through onto the Midosuji Line.
        case Map3DKitaOsaka9000.key: language.text("Kita-Osaka 9000 series", "北大阪急行 9000 形")
        // Decision 1467: the Kita-Osaka Kyuko's 8000 series POLESTAR.
        case Map3DKitaOsaka8000.key: language.text("Kita-Osaka 8000 series", "北大阪急行 8000 形")
        // Decision 1457: the Hanshin Main Line's locals, beside the 1000 series.
        case Map3DHanshin5700.key: language.text("Hanshin Series 5700", "阪神 5700 系")
        // Decision 1473: the Hanshin Main Line's 8000 series express fleet.
        case Map3DHanshin8000.key: language.text("Hanshin Series 8000", "阪神 8000 系")
        case Map3DMeitetsu2000.key: language.text("Meitetsu Series 2000 Mu-Sky", "名鐵 2000 系 μSKY")
        // Decision 1600: the Meitetsu 3500 series's fixed four-car set.
        case Map3DMeitetsu3500.key: language.text("Meitetsu Series 3500", "名鐵 3500 系")
        // Decision 1602: the Meitetsu 2200 series, reserved-seat and commuter cars in one set.
        case Map3DMeitetsu2200.key: language.text("Meitetsu Series 2200", "名鐵 2200 系")
        // Decision 1696: the Chuo Line Rapid's twelve-car E233-0 with its two Green cars.
        case Map3DJREastE2330.key: language.text("JR East E233-0 series", "JR 東日本 E233 系 0 番台")
        // Decision 1041 (continued): the Kumamoto City Tram's.
        case Map3DKumamotoTram.key: language.text("Kumamoto low-floor tram", "熊本市電低地板電車")
        // Decision 1843: Kyushu classic high-floor streetcars.
        case Map3DKumamotoTram1200.key: language.text("Kumamoto City Tram 1200 / 1350 type", "熊本市電 1200／1350 形")
        // Decision 1116: the Nagasaki trams' three types.
        case Map3DNagasakiTram.Unit.type3000.key: language.text("Nagasaki Tram 3000 type", "長崎電氣軌道 3000 形")
        case Map3DNagasakiTram.Unit.type5000.key: language.text("Nagasaki Tram 5000 type", "長崎電氣軌道 5000 形")
        case Map3DNagasakiTram.Unit.type6000.key: language.text("Nagasaki Tram 6000 type", "長崎電氣軌道 6000 形")
        case Map3DNagasakiTram300.key: language.text("Nagasaki Tram 200 / 211 / 300 type", "長崎電氣軌道 200／211／300 形")
        // KAGOSHIMA-TRAM-MODEL: the Kagoshima trams' three types.
        case Map3DKagoshimaTram.Unit.type1000.key: language.text("Kagoshima City Tram 1000 type", "鹿兒島市電 1000 形")
        case Map3DKagoshimaTram.Unit.type7000.key: language.text("Kagoshima City Tram 7000 type", "鹿兒島市電 7000 形")
        case Map3DKagoshimaTram.Unit.type7500.key: language.text("Kagoshima City Tram 7500 type", "鹿兒島市電 7500 形")
        case Map3DKagoshimaTram9500.key: language.text("Kagoshima City Tram 9500 type", "鹿兒島市電 9500 形")
        default: nil
        }
    }

    /// What the trains of a line drawn as set `key` are called: as
    /// ``name(ofSet:in:)``, but a local line's three fleets together;
    /// decision 558: and the Wenhu line's two; decision 535 (continued,
    /// KLRT): and the Kaohsiung light rail's two.
    static func lineName(ofSet key: String, in language: DisplayLanguage) -> String? {
        switch key {
        case "emu800": language.text("EMU500 / 800 / 900 local", "EMU500／800／900 區間車")
        case Map3DTrainSet.wenhu370Key: language.text("Wenhu Line VAL256 / Type 370", "文湖線 VAL256／370 型")
        case "klrtCitadis": language.text("Kaohsiung light rail CAF / Citadis", "高雄輕軌 CAF／Citadis")
        // Decision 2450: the forest railway's classic train and the new one.
        case "ALISHAN": trilingual(language, "Alishan DL-38 / Evi (Senli)", "阿里山號 DL-38／森里號（Evi）", "阿里山号 DL-38／森里号（Evi）")
        case Map3DKyushuN700.key: language.text("N700 / Series 800", "N700／800 系")
        case Map3DKyushu885.key: language.text("Series 885 / 787", "885／787 系")
        // Decision 1455: the Midosuji and Kita-Osaka Kyuko lines' two fleets.
        case Map3DOsakaMetro30000.key: language.text("Series 30000 / Kita-Osaka 9000", "30000 系／北大阪急行 9000 形")
        // Decision 1475: the Chuo Line's 400 and 20 series fleets;
        // decision 1596: and its 30000A series (decision 1474).
        case Map3DOsakaMetro400.key: language.text("Series 400 / 20 / 30000A", "400 系／20 系／30000A 系")
        // Decision 1596: the Kita-Osaka Kyuko's 8000 series too (decision 1467).
        case Map3DKitaOsaka9000.key: language.text("Kita-Osaka 9000 / 8000, Osaka Metro 30000", "北大阪急行 9000 形／8000 形、大阪 Metro 30000 系")
        // Decision 1596: the Hankyu Kyoto Main Line's 1300 series (decision 1468).
        case Map3DHankyu2300.key: language.text("Hankyu Series 2300 / 1300", "阪急 2300 系／1300 系")
        // Decision 1116.
        case Map3DNagasakiTram.lineKey: language.text("Nagasaki Tram 3000 / 5000 / 6000 types", "長崎電氣軌道 3000／5000／6000 形")
        case Map3DKagoshimaTram.lineKey: language.text("Kagoshima City Tram 1000 / 7000 / 7500 types", "鹿兒島市電 1000／7000／7500 形")
        // Decision 1783: Kumamoto City Tram Lines A and B operate both high-floor and low-floor fleets.
        case Map3DKumamotoTram.key: language.text("Kumamoto City Tram", "熊本市電")
        default: name(ofSet: key, in: language)
        }
    }
}

extension GameWorld {
    /// Decision 536: what train `id` is, when it runs on a real line the
    /// company bought: that line's stock, as the 3D map draws it (a local
    /// line's three fleets split by the train's number, as
    /// ``Map3DTrainSet/variant(of:number:locked:)``); `nil` for any other.
    public func boughtStockText(of id: TrainID, in language: DisplayLanguage) -> String? {
        guard let key = RealLineStock.setKeys(in: self)[id] else { return nil }
        return RealLineStock.name(ofSet: Map3DTrainSet.variant(of: key, number: id.rawValue), in: language)
    }

    /// Decision 536: what the trains of line `id` are, when it is a real
    /// line the company bought; `nil` for any other.
    public func boughtStockText(ofLine id: LineID, in language: DisplayLanguage) -> String? {
        guard let acquisition = acquisitions.first(where: { $0.kind == .railway && $0.line == id }) else { return nil }
        return RealLineStock.lineName(ofRealLine: acquisition.realLine, in: language)
    }
}
