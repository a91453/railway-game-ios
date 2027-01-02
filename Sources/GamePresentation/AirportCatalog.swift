import GameCore

// Taiwan's airports on a real-world map (decisions 695 and 700): where
// each passenger terminal stands, the passengers and flights of its
// average day, and where its flights go. The figures are the Civil
// Aviation Administration's annual statistics of 2025 (民航統計年報 114
// 年): each airport's passengers and aircraft movements and their domestic
// part (tables 28, 35 and 37), the domestic routes (table 48) and the
// international and cross-strait destinations of each airport (tables
// 50-1 to 50-6), divided by the days of the year. The coordinates are the
// terminals' in OpenStreetMap (ODbL 1.0). The hours are Songshan's 06:00
// to 23:00, Kaohsiung's curfew to 06:30 and Taichung's 07:00 to 23:00
// (2022); those of the eight smaller airports are the hours of their first
// and last flights in the Administration's domestic timetable of December
// 2026. Taoyuan's two terminals are two entries, each beside its own
// station of the Airport MRT; the split of its passengers, flights and
// destinations between them is this project's estimate, not a published
// figure. Taitung's flights are those of its scheduled routes: most of
// its 41,545 movements are training flights with no passengers. Wang'an
// (170 flights a year) and Hengchun (none) are left out, and Kinmen and
// Matsu lie outside the map: they are destinations only.

public enum AirportCatalog {
    /// The passengers and the flights between an airport and one of its
    /// destinations in the year, both ways together.
    struct Route {
        let to: String
        let passengers: Int64
        let flights: Int64
        /// Decision 1282: whether the route is domestic when the table of
        /// destinations would say otherwise (a flight between two of
        /// Japan's airports, which ``destinations`` lists as abroad);
        /// `nil` to go by the table and the place.
        let domestic: Bool?

        init(_ to: String, _ passengers: Int64, _ flights: Int64, domestic: Bool? = nil) {
            self.to = to
            self.passengers = passengers
            self.flights = flights
            self.domestic = domestic
        }
    }

    /// One terminal.
    struct Place {
        let key: String
        let chinese: String
        let english: String
        let latitude: Double
        let longitude: Double
        /// The passengers and the flights of its year.
        let yearlyPassengers: Int64
        let yearlyFlights: Int64
        /// The hours flights land and leave in (the last not included).
        let firstHour: Int
        let lastHour: Int
        /// The domestic part of its year.
        var domesticPassengers: Int64 = 0
        var domesticFlights: Int64 = 0
        /// Its main destinations; the rest of each kind is worked out.
        var routes: [Route] = []
        /// The passengers of the whole airport `routes` and the domestic
        /// part describe, when the place is one terminal of several; 0
        /// when they are its own.
        var routesOf: Int64 = 0
        /// Whether the place is outside Taiwan: its flights to Taiwan's
        /// airports are then international, not domestic.
        var isAbroad = false
    }

    /// The year the figures are of.
    public static let sourceYear = 2025

    /// A destination's names and whether its flights are domestic.
    static let destinations: [String: (chinese: String, english: String, domestic: Bool)] = [
        "knh": ("金門", "Kinmen", true), "mzg": ("澎湖", "Penghu", true), "lzn": ("馬祖南竿", "Matsu Nangan", true),
        "mfk": ("馬祖北竿", "Matsu Beigan", true), "ttt": ("臺東", "Taitung", true), "hun": ("花蓮", "Hualien", true),
        "cmj": ("七美", "Qimei", true), "wot": ("望安", "Wang'an", true), "tsa": ("臺北", "Taipei", true),
        "khh": ("高雄", "Kaohsiung", true), "rmq": ("臺中", "Taichung", true), "tnn": ("臺南", "Tainan", true),
        "cyi": ("嘉義", "Chiayi", true), "kyd": ("蘭嶼", "Lanyu", true), "gni": ("綠島", "Green Island", true),
        "hkg": ("香港", "Hong Kong", false), "nrt": ("東京成田", "Tokyo Narita", false), "hnd": ("東京羽田", "Tokyo Haneda", false),
        "osa": ("大阪", "Osaka", false), "icn": ("首爾仁川", "Seoul Incheon", false), "gmp": ("首爾金浦", "Seoul Gimpo", false),
        "bkk": ("曼谷", "Bangkok", false), "sin": ("新加坡", "Singapore", false), "mnl": ("馬尼拉", "Manila", false),
        "oka": ("沖繩", "Okinawa", false), "mfm": ("澳門", "Macau", false), "sgn": ("胡志明市", "Ho Chi Minh City", false),
        "sha": ("上海虹橋", "Shanghai Hongqiao", false), "tpe": ("臺北桃園", "Taipei Taoyuan", true),
        "fuk": ("福岡", "Fukuoka", false),
        // Decision 1282: Itami's flights to Kyushu.
        "kmj": ("熊本", "Kumamoto", false), "koj": ("鹿兒島", "Kagoshima", false), "ngs": ("長崎", "Nagasaki", false),
    ]

    /// Taoyuan's main destinations (table 50-1; Bangkok is its two
    /// airports together), shared between the terminals by their
    /// passengers.
    private static let taoyuanRoutes = [
        Route("hkg", 4_905_000, 27_044), Route("nrt", 3_472_299, 15_471), Route("osa", 2_925_614, 12_773), Route("bkk", 2_747_310, 13_809),
        Route("icn", 2_453_298, 9_372), Route("sin", 1_994_149, 7_513), Route("mnl", 1_785_334, 8_906), Route("oka", 1_568_890, 9_027),
        // FUKUOKA-OPEN: Fukuoka, for its map's flights (table 50-1).
        Route("fuk", 1_134_359, 5_238),
    ]

    static let places: [Place] = [
        Place(key: "tpe1", chinese: "桃園機場第一航廈", english: "Taoyuan Airport Terminal 1",
              latitude: 25.0814, longitude: 121.2374, yearlyPassengers: 21_500_000, yearlyFlights: 118_000, firstHour: 0, lastHour: 24,
              routes: taoyuanRoutes, routesOf: 47_795_969),
        Place(key: "tpe2", chinese: "桃園機場第二航廈", english: "Taoyuan Airport Terminal 2",
              latitude: 25.0773, longitude: 121.2322, yearlyPassengers: 26_295_969, yearlyFlights: 144_217, firstHour: 0, lastHour: 24,
              routes: taoyuanRoutes, routesOf: 47_795_969),
        Place(key: "tsa", chinese: "臺北松山機場", english: "Taipei Songshan Airport",
              latitude: 25.0641, longitude: 121.5522, yearlyPassengers: 5_624_611, yearlyFlights: 52_022, firstHour: 6, lastHour: 23,
              domesticPassengers: 2_598_347, domesticFlights: 36_176,
              routes: [Route("knh", 1_101_045, 11_512), Route("mzg", 935_711, 11_870), Route("lzn", 273_303, 4_646), Route("ttt", 196_350, 3_617),
                       Route("mfk", 76_657, 1_688), Route("hun", 14_205, 688),
                       Route("hnd", 1_467_240, 5_840), Route("sha", 655_356, 2_704), Route("gmp", 245_076, 1_460)]),
        Place(key: "rmq", chinese: "臺中國際機場", english: "Taichung International Airport",
              latitude: 24.2539, longitude: 120.5996, yearlyPassengers: 2_758_195, yearlyFlights: 27_235, firstHour: 7, lastHour: 23,
              domesticPassengers: 1_040_575, domesticFlights: 16_093,
              routes: [Route("mzg", 500_094, 7_929), Route("knh", 466_329, 6_815), Route("lzn", 65_115, 1_066), Route("hun", 9_931, 283),
                       Route("hkg", 438_977, 2_416), Route("icn", 289_765, 1_859), Route("mfm", 210_258, 1_516), Route("sgn", 186_833, 1_296),
                       Route("oka", 127_286, 776)]),
        Place(key: "khh", chinese: "高雄國際機場", english: "Kaohsiung International Airport",
              latitude: 22.5702, longitude: 120.3421, yearlyPassengers: 6_971_162, yearlyFlights: 59_057, firstHour: 6, lastHour: 24,
              domesticPassengers: 1_231_830, domesticFlights: 21_226,
              routes: [Route("mzg", 777_991, 12_534), Route("knh", 404_140, 6_272), Route("cmj", 17_681, 1_338), Route("hun", 17_070, 670),
                       Route("lzn", 3_485, 60), Route("wot", 1_766, 170),
                       Route("hkg", 1_253_468, 7_512), Route("nrt", 563_125, 3_776), Route("osa", 562_164, 3_382), Route("icn", 415_460, 2_314),
                       Route("mfm", 324_799, 2_432), Route("oka", 242_680, 1_628),
                       // FUKUOKA-OPEN: Fukuoka (table 50-2: 172,363 passengers and
                       // 1,120 flights from China Airlines' first flight on 15 April
                       // 2025, 261 days, made a whole year's).
                       Route("fuk", 241_044, 1_566)]),
        // Decision 700: the other airports of the map with scheduled
        // flights, after the five of decision 695 so those keep their
        // numbers.
        Place(key: "mzg", chinese: "澎湖機場", english: "Penghu Airport",
              latitude: 23.5607, longitude: 119.6296, yearlyPassengers: 2_401_323, yearlyFlights: 35_946, firstHour: 7, lastHour: 21,
              domesticPassengers: 2_400_167, domesticFlights: 35_889,
              routes: [Route("tsa", 935_711, 11_870), Route("khh", 777_991, 12_534), Route("rmq", 500_094, 7_929), Route("tnn", 135_858, 2_186),
                       Route("cyi", 42_319, 720), Route("cmj", 4_424, 605), Route("knh", 2_488, 45)]),
        Place(key: "hun", chinese: "花蓮機場", english: "Hualien Airport",
              latitude: 24.0257, longitude: 121.6140, yearlyPassengers: 82_461, yearlyFlights: 2_331, firstHour: 8, lastHour: 21,
              domesticPassengers: 41_227, domesticFlights: 1_641,
              routes: [Route("khh", 17_070, 670), Route("tsa", 14_205, 688), Route("rmq", 9_931, 283), Route("hkg", 35_466, 418)]),
        Place(key: "ttt", chinese: "臺東機場", english: "Taitung Airport",
              latitude: 22.7563, longitude: 121.1069, yearlyPassengers: 257_611, yearlyFlights: 7_557, firstHour: 7, lastHour: 21,
              domesticPassengers: 253_132, domesticFlights: 7_557,
              routes: [Route("tsa", 196_350, 3_617), Route("kyd", 32_627, 2_304), Route("gni", 22_015, 1_636)]),
        Place(key: "tnn", chinese: "臺南機場", english: "Tainan Airport",
              latitude: 22.9479, longitude: 120.2158, yearlyPassengers: 272_777, yearlyFlights: 4_361, firstHour: 7, lastHour: 19,
              domesticPassengers: 269_803, domesticFlights: 4_324,
              routes: [Route("mzg", 135_858, 2_186), Route("knh", 133_963, 2_138)]),
        Place(key: "cyi", chinese: "嘉義機場", english: "Chiayi Airport",
              latitude: 23.4546, longitude: 120.4038, yearlyPassengers: 82_409, yearlyFlights: 1_366, firstHour: 12, lastHour: 17,
              domesticPassengers: 82_409, domesticFlights: 1_366,
              routes: [Route("mzg", 42_319, 720), Route("knh", 40_091, 644)]),
        Place(key: "cmj", chinese: "七美機場", english: "Qimei Airport",
              latitude: 23.2117, longitude: 119.4179, yearlyPassengers: 22_115, yearlyFlights: 1_947, firstHour: 8, lastHour: 17,
              domesticPassengers: 22_115, domesticFlights: 1_947,
              routes: [Route("khh", 17_681, 1_338), Route("mzg", 4_424, 605)]),
        Place(key: "kyd", chinese: "蘭嶼機場", english: "Lanyu Airport",
              latitude: 22.0278, longitude: 121.5359, yearlyPassengers: 32_627, yearlyFlights: 2_306, firstHour: 8, lastHour: 17,
              domesticPassengers: 32_627, domesticFlights: 2_306,
              routes: [Route("ttt", 32_627, 2_304)]),
        Place(key: "gni", chinese: "綠島機場", english: "Green Island Airport",
              latitude: 22.6725, longitude: 121.4673, yearlyPassengers: 22_015, yearlyFlights: 2_232, firstHour: 8, lastHour: 17,
              domesticPassengers: 22_015, domesticFlights: 2_232,
              routes: [Route("ttt", 22_015, 1_636)]),
    ]

    // Decision 712: the airports of the cities outside Taiwan
    // (``OverseasMap``), which only their own maps hold. Hong Kong
    // International Airport: 61.0 million passengers and 394,730 aircraft
    // movements in 2025 (Airport Authority Hong Kong, press release of
    // January 2026), open all day; its place is its station on the Airport
    // Express, inside the terminal's transport centre (OpenStreetMap, ODbL
    // 1.0, the map pack's own point). Its flights to Taiwan are the same
    // figures as Taiwan's airports' flights to it above (the Civil
    // Aviation Administration's tables 50-1 to 50-6), so both ends agree.
    static let overseasPlaces: [Place] = [
        Place(key: "hkg", chinese: "香港國際機場", english: "Hong Kong International Airport",
              latitude: 22.315901, longitude: 113.936517, yearlyPassengers: 61_000_000, yearlyFlights: 394_730, firstHour: 0, lastHour: 24,
              routes: [Route("tpe", 4_905_000, 27_044), Route("khh", 1_253_468, 7_512), Route("rmq", 438_977, 2_416), Route("hun", 35_466, 418)],
              isAbroad: true),
        // FUKUOKA-OPEN: Fukuoka Airport, 28,384,582 passengers in 2025
        // (decision 1287: the Osaka Regional Civil Aviation Bureau's
        // preliminary figures for the calendar year, as Fukuoka City's
        // page on the airport rounds them), 19,261,945 of them domestic,
        // and 195,418 movements (its fiscal year 2025, April to March:
        // the calendar year's is not published), 145,150 of them
        // domestic (twice the domestic landings of the Ministry of Land,
        // Infrastructure, Transport and Tourism's page on the airports it
        // runs); flights 07:00 to 22:00 (the airport's curfew). Its place is the
        // Kuko Line's Fukuoka Airport station, under the domestic
        // terminal (the map pack's own point). Its flights to Taiwan are
        // tables 50-1 and 50-2's, the same as Taiwan's end (Songshan,
        // Taichung, Hualien and Tainan do not fly there).
        Place(key: "fuk", chinese: "福岡機場", english: "Fukuoka Airport",
              latitude: 33.597347, longitude: 130.448069, yearlyPassengers: 28_384_582, yearlyFlights: 195_418, firstHour: 7, lastHour: 22,
              domesticPassengers: 19_261_945, domesticFlights: 145_150,
              routes: [Route("tpe", 1_134_359, 5_238), Route("khh", 241_044, 1_566)],
              isAbroad: true),
        // Decision 991 (JAPAN-PREFECTURE-PACKS): the other airports with
        // scheduled flights on Fukuoka's map, now that it holds the whole
        // of Fukuoka, Saga and Kumamoto Prefectures, after Fukuoka's so
        // the airports before them keep their numbers. Passengers and
        // movements (twice the landings) of 2025, the calendar year: the
        // Ministry of Land, Infrastructure, Transport and Tourism's
        // airport survey (令和7年空港管理状況調書). Hours: Kumamoto's
        // 07:30 to 21:30 and Saga's passenger terminal's to 22:00 (its
        // runway is open to midnight for cargo); Kitakyushu, at sea, is
        // open all day. Yamaguchi Ube's airport, in a corner of the map
        // outside the prefectures, was left out until decision 1115. Places: their passenger terminals in OpenStreetMap
        // (ODbL 1.0). Their flights to Taiwan are not named: they are part
        // of their flights abroad. Decision 1287: each one's domestic
        // part, which until then was left out, so every one of them read as
        // flying only abroad: its domestic passengers of 2025 are the
        // Osaka Regional Civil Aviation Bureau's preliminary figures for
        // the calendar year (令和7年 管内空港の利用概況集計表), and its
        // domestic movements the survey's movements in the share the
        // domestic landings have of its fiscal year 2025 (the Ministry's
        // pages on the airports, April to March), the calendar year's
        // split not being published. Amakusa, Iki and Iwakuni Kintaikyo
        // fly only within Japan.
        Place(key: "kmj", chinese: "熊本機場", english: "Aso Kumamoto Airport",
              latitude: 32.835798, longitude: 130.861338, yearlyPassengers: 3_854_269, yearlyFlights: 44_952, firstHour: 7, lastHour: 22,
              domesticPassengers: 3_211_042, domesticFlights: 40_948,
              isAbroad: true),
        Place(key: "hsg", chinese: "佐賀機場", english: "Kyushu Saga International Airport",
              latitude: 33.153274, longitude: 130.303328, yearlyPassengers: 628_786, yearlyFlights: 7_884, firstHour: 7, lastHour: 22,
              domesticPassengers: 471_746, domesticFlights: 6_871,
              isAbroad: true),
        // Kitakyushu's flights abroad in 2025 were to Incheon and Cheongju
        // (decision 1287: none to Taoyuan; scheduled flights there begin
        // in September 2026).
        Place(key: "kkj", chinese: "北九州機場", english: "Kitakyushu Airport",
              latitude: 33.839572, longitude: 131.031804, yearlyPassengers: 1_236_950, yearlyFlights: 17_732, firstHour: 0, lastHour: 24,
              domesticPassengers: 1_113_733, domesticFlights: 16_191,
              isAbroad: true),
        // Amakusa's flights are Amakusa Airlines' to Fukuoka and Kumamoto,
        // 08:00 to 20:00.
        Place(key: "axj", chinese: "天草機場", english: "Amakusa Airport",
              latitude: 32.48279, longitude: 130.155351, yearlyPassengers: 35_679, yearlyFlights: 2_660, firstHour: 8, lastHour: 20,
              domesticPassengers: 35_679, domesticFlights: 2_660,
              isAbroad: true),
        // Decision 997 (NAGASAKI-PACK): Nagasaki Prefecture's two on the
        // map, from the same survey. Nagasaki's, on its island in Omura
        // Bay, flies 07:00 to 22:00; Iki's, ORC's flights to Nagasaki
        // (decision 1287: none flew to Fukuoka in 2025), 08:30 to 19:00
        // (its 2026 operating rules). Goto's and Tsushima's islands are off
        // the map.
        Place(key: "ngs", chinese: "長崎機場", english: "Nagasaki Airport",
              latitude: 32.914029, longitude: 129.922458, yearlyPassengers: 3_215_977, yearlyFlights: 30_228, firstHour: 7, lastHour: 22,
              domesticPassengers: 3_156_063, domesticFlights: 29_650,
              isAbroad: true),
        Place(key: "iki", chinese: "壹岐機場", english: "Iki Airport",
              latitude: 33.749943, longitude: 129.783969, yearlyPassengers: 30_859, yearlyFlights: 1_322, firstHour: 8, lastHour: 19,
              domesticPassengers: 30_859, domesticFlights: 1_322,
              isAbroad: true),
        // Decision 1070 (KAGOSHIMA-PACK): Kagoshima Airport on the mainland,
        // from the same survey (5,820,535 passengers, 31,584 landings in 2025),
        // open 07:00 to 22:00. Domestic terminal: OpenStreetMap way 291304968.
        // Tanegashima, Yakushima and Amami's island airports are off the map.
        Place(key: "koj", chinese: "鹿兒島機場", english: "Kagoshima Airport",
              latitude: 31.801238, longitude: 130.715993, yearlyPassengers: 5_820_535, yearlyFlights: 63_168, firstHour: 7, lastHour: 22,
              domesticPassengers: 5_599_012, domesticFlights: 60_464,
              isAbroad: true),
        // Decision 1115 (YAMAGUCHI-PACK): Yamaguchi Prefecture's two, from
        // the same survey. Yamaguchi Ube (886,411 passengers, 4,075
        // landings in 2025; domestic terminal OpenStreetMap way 99270643)
        // is open 07:30 to 21:30 (its operating rules, 山口宇部空港供用規程).
        // Iwakuni Kintaikyo (543,964 passengers, 2,186 landings; terminal
        // way 495023419) is the civil side of the Iwakuni air station, open
        // 07:30 to 22:30 (decision 1287: the Ministry's page on the airport),
        // taken outward to the hour as Oita's.
        Place(key: "ubj", chinese: "山口宇部機場", english: "Yamaguchi Ube Airport",
              latitude: 33.932963, longitude: 131.274946, yearlyPassengers: 886_411, yearlyFlights: 8_150, firstHour: 7, lastHour: 22,
              domesticPassengers: 878_431, domesticFlights: 8_054,
              isAbroad: true),
        Place(key: "iwk", chinese: "岩國錦帶橋機場", english: "Iwakuni Kintaikyo Airport",
              latitude: 34.15879, longitude: 132.23491, yearlyPassengers: 543_964, yearlyFlights: 4_372, firstHour: 7, lastHour: 23,
              domesticPassengers: 543_964, domesticFlights: 4_372,
              isAbroad: true),
        // Decision 1128 (OITA-MIYAZAKI-PACK): Oita's and Miyazaki's, in the
        // map since decisions 1115 and 1070 but outside its prefectures
        // until now, from the same survey. Oita (1,940,837 passengers,
        // 11,493 landings in 2025), on the Kunisaki Peninsula, is open
        // 07:30 to 22:30 (its operating rules, 大分空港供用規程), taken
        // outward to the hour as Kumamoto's; OpenStreetMap draws no
        // terminal there, so its place is the bank counter inside it
        // (node 11597924491). Miyazaki (3,354,099 passengers, 22,230
        // landings), on the coast south of the city, is open 07:30 to
        // 21:30 (宮崎空港供用規程); terminal OpenStreetMap way 171972290.
        Place(key: "oit", chinese: "大分機場", english: "Oita Airport",
              latitude: 33.47708, longitude: 131.73247, yearlyPassengers: 1_940_837, yearlyFlights: 22_986, firstHour: 7, lastHour: 23,
              domesticPassengers: 1_843_883, domesticFlights: 21_618,
              isAbroad: true),
        Place(key: "kmi", chinese: "宮崎機場", english: "Miyazaki Airport",
              latitude: 31.873001, longitude: 131.441457, yearlyPassengers: 3_354_099, yearlyFlights: 44_460, firstHour: 7, lastHour: 22,
              domesticPassengers: 3_276_030, domesticFlights: 43_764,
              isAbroad: true),
        // Decision 1282 (KANSAI-AIRPORTS-AND-3-TRAINS): Kansai's two, after
        // Kyushu's so those keep their numbers. Decision 1287: their
        // figures of 2025, the calendar year, from Kansai Airports' report
        // on its three airports for December 2025 and the year. Kansai
        // International, open all day: 34,096,882 passengers and 212,224
        // movements, 6,571,307 and 44,996 of them domestic. Its flights to
        // Taiwan are tables 50-1 and 50-2's flights to Osaka, the same as
        // Taiwan's end (Kansai International is Osaka's only airport with
        // scheduled flights abroad). Osaka International (Itami) flies
        // only within Japan, 07:00 to 21:00: 16,175,135 passengers and
        // 138,352 movements. Its four flights to Kyushu's airports on the
        // Fukuoka map are named, their passengers the calendar year's by
        // route (the Ministry of Land, Infrastructure, Transport and
        // Tourism's air transport statistics) and their flights the day's
        // takeoffs and landings in Toyonaka City's summary of the
        // airport's January 2026 timetable, made a year's. Places: their
        // stations under the terminals, Kansai Airport (JR West and
        // Nankai) and Osaka Airport (the Osaka Monorail, OpenStreetMap
        // node 6124550318: decision 1287 moved it 465 m onto the station).
        Place(key: "kix", chinese: "關西國際機場", english: "Kansai International Airport",
              latitude: 34.43607, longitude: 135.24347, yearlyPassengers: 34_096_882, yearlyFlights: 212_224, firstHour: 0, lastHour: 24,
              domesticPassengers: 6_571_307, domesticFlights: 44_996,
              routes: [Route("tpe", 2_925_614, 12_773), Route("khh", 562_164, 3_382)],
              isAbroad: true),
        Place(key: "itm", chinese: "大阪國際機場（伊丹）", english: "Osaka International Airport (Itami)",
              latitude: 34.791377, longitude: 135.442003, yearlyPassengers: 16_175_135, yearlyFlights: 138_352, firstHour: 7, lastHour: 21,
              domesticPassengers: 16_175_135, domesticFlights: 138_352,
              routes: [Route("fuk", 727_805, 6_935, domestic: true), Route("koj", 694_859, 10_220, domestic: true),
                       Route("kmj", 575_625, 8_030, domestic: true), Route("ngs", 394_423, 5_840, domestic: true)],
              isAbroad: true),
        // Decision 1287: Kobe Airport, on its island off Kobe, after
        // Kansai's other two: 4,059,855 passengers and 36,283 movements in
        // 2025 (the same report), 3,654,610 and 33,524 of them domestic;
        // its flights abroad, since April 2025, are all charters, so none
        // is named and none opens Taiwan's map. Open 07:00 to 23:00 (Kobe
        // City's page on the airport). Its place is Kobe Airport station
        // of the Kobe New Transit, by the terminal (OpenStreetMap node
        // 4044964909).
        Place(key: "ukb", chinese: "神戶機場", english: "Kobe Airport",
              latitude: 34.63727, longitude: 135.22911, yearlyPassengers: 4_059_855, yearlyFlights: 36_283, firstHour: 7, lastHour: 23,
              domesticPassengers: 3_654_610, domesticFlights: 33_524,
              isAbroad: true),
    ]

    /// Decision 1277: each airport's longest runway, metres, by its key, as
    /// its aerodrome's published figures give it: the Civil Aeronautics
    /// Administration's AIP of Taiwan, the Airport Authority Hong Kong's
    /// and the Ministry of Land, Infrastructure, Transport and Tourism's
    /// airport pages for Japan's, read with each airport's own page (Iki's
    /// 1,200 m and Iwakuni Kintaikyo's 2,440 m are the Ministry's, which
    /// the 3D map's airfields do not hold). They decide which aircraft
    /// sizes an air route from or to it can fly
    /// (``AircraftSize/minimumRunwayMetres``); each is checked against
    /// the runways the 3D map draws (OpenStreetMap, ODbL 1.0) by
    /// `AirportCatalogTests`. Every place of the catalogue has one.
    static let runways: [String: Int64] = [
        "tpe1": 3_800, "tpe2": 3_800, "tsa": 2_605, "rmq": 3_659, "khh": 3_150, "mzg": 3_000, "hun": 2_750,
        "ttt": 2_439, "tnn": 3_048, "cyi": 3_048, "cmj": 843, "kyd": 1_123, "gni": 992,
        "hkg": 3_800, "fuk": 2_800, "kmj": 3_000, "hsg": 2_000, "kkj": 2_500, "axj": 1_000, "ngs": 3_000, "iki": 1_200,
        "koj": 3_000, "ubj": 2_500, "iwk": 2_440, "oit": 3_000, "kmi": 2_500,
        // Decision 1282: Kansai International's runway B (06L/24R) and
        // Itami's runway B (14R/32L), the AIP of Japan; decision 1287:
        // Kobe's one runway (Kobe City).
        "kix": 4_000, "itm": 3_000, "ukb": 2_500,
    ]

    /// Where `place`'s flights go: its main destinations in its order,
    /// then the rest of its domestic and of its international ones, so
    /// they add up to its year.
    static func destinations(of place: Place) -> [AirDestination] {
        // A terminal of several takes its share of the airport's routes.
        func own(_ value: Int64) -> Int64 {
            place.routesOf > 0 ? value * place.yearlyPassengers / place.routesOf : value
        }
        var list: [AirDestination] = []
        var named: (home: (passengers: Int64, flights: Int64), abroad: (passengers: Int64, flights: Int64)) = ((0, 0), (0, 0))
        for route in place.routes {
            guard let names = destinations[route.to] else { continue }
            let passengers = own(route.passengers), flights = own(route.flights)
            let domestic = route.domestic ?? (names.domestic && !place.isAbroad)
            list.append(AirDestination(name: names.chinese, englishName: names.english, isDomestic: domestic,
                                       yearlyPassengers: passengers, yearlyFlights: flights))
            if domestic {
                named.home = (named.home.passengers + passengers, named.home.flights + flights)
            } else {
                named.abroad = (named.abroad.passengers + passengers, named.abroad.flights + flights)
            }
        }
        let home = (passengers: own(place.domesticPassengers), flights: own(place.domesticFlights))
        if home.passengers > named.home.passengers {
            list.append(AirDestination(name: "", englishName: "", isDomestic: true, yearlyPassengers: home.passengers - named.home.passengers,
                                       yearlyFlights: max(0, home.flights - named.home.flights)))
        }
        let abroad = (passengers: place.yearlyPassengers - home.passengers, flights: place.yearlyFlights - home.flights)
        if abroad.passengers > named.abroad.passengers {
            list.append(AirDestination(name: "", englishName: "", isDomestic: false, yearlyPassengers: abroad.passengers - named.abroad.passengers,
                                       yearlyFlights: max(0, abroad.flights - named.abroad.flights)))
        }
        return list
    }

    /// The airports that lie inside a world of `bounds` laid over the Earth
    /// as `frame` says, in the catalogue's order.
    public static func airports(in frame: RealWorldFrame, bounds: WorldBounds) -> [Airport] {
        var list: [Airport] = []
        for place in places + overseasPlaces {
            let position = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            guard position.x >= 0, position.y >= 0, position.x < Double(bounds.width), position.y < Double(bounds.height) else { continue }
            list.append(Airport(
                id: list.count + 1, name: place.chinese, englishName: place.english,
                point: PlanPoint(x: Int64(position.x.rounded()), y: Int64(position.y.rounded())),
                dailyPassengers: place.yearlyPassengers / 365, dailyFlights: place.yearlyFlights / 365,
                firstHour: place.firstHour, lastHour: place.lastHour, destinations: destinations(of: place),
                longestRunwayMetres: runways[place.key]
            ))
        }
        return list
    }

    /// `world` with the airports of its map, when it is a free game on a
    /// real-world map (decision 695): its sights are the catalogue's and
    /// it has no scenario. One saved before there were airports gets them;
    /// one whose airports are an earlier catalogue's gets today's
    /// (decision 700: the destinations and the smaller airports), each
    /// airport it had keeping yesterday's counts. Any other world is
    /// returned as it is.
    public static func withAirports(_ world: GameWorld) -> GameWorld {
        guard world.tourism != nil, world.scenario == nil, let frame = RealWorldFrame(world: world) else { return world }
        let names = Set((places + overseasPlaces).map(\.chinese))
        guard world.airports.allSatisfy({ names.contains($0.name) }) else { return world }
        var world = world
        world.setAirports(airports(in: frame, bounds: world.bounds))
        return world
    }
}

extension Airport {
    public func title(in language: DisplayLanguage) -> String {
        language.text(englishName, name)
    }
}

extension AirportDay {
    /// The airport's day in a sentence or two: its flights and passengers,
    /// and how many ride the company's trains.
    public func summary(in language: DisplayLanguage) -> String {
        if isClosed {
            return language.text("Closed by the typhoon today: no flights.", "今天因颱風關閉，沒有航班。")
        }
        let today = language.text(
            "\(flights.groupedText) flights and \(passengers.groupedText) air passengers today.",
            "今天 \(flights.groupedText) 架次航班、\(passengers.groupedText) 位旅客進出。"
        )
        guard station != nil else {
            return today + language.text(
                " No station yet: build one that trains call at within 800 m of the terminal and its passengers will ride your trains.",
                "還沒有車站：在航廈 800 公尺內蓋一座有列車停靠的車站，旅客就會搭你的車。"
            )
        }
        guard riders > 0 else {
            return today + language.text(
                " Nobody rides your trains yet: its station needs a line to stations where people live.",
                "還沒有人搭你的車：這一站要有路線通到有人住的車站。"
            )
        }
        return today + language.text(
            " \(ridersFrom.groupedText) ride your trains from the airport and \(ridersTo.groupedText) to it.",
            "其中 \(ridersFrom.groupedText) 人搭你的車離開機場、\(ridersTo.groupedText) 人搭你的車來搭機。"
        )
    }

    /// The day's domestic and international passengers and where its
    /// flights leave for (decision 700): the four destinations with the
    /// most flights today, then the rest together. `nil` when the airport
    /// is closed or lists no destinations.
    public func destinationsText(in language: DisplayLanguage) -> String? {
        guard !isClosed, !departures.isEmpty else { return nil }
        let kinds: String
        if domesticPassengers == 0 {
            kinds = language.text("All its flights are international or cross-strait.", "都是國際及兩岸航線。")
        } else if internationalPassengers == 0 {
            kinds = language.text("All its flights are domestic.", "都是國內線。")
        } else {
            kinds = language.text(
                "\(domesticPassengers.groupedText) domestic passengers, \(internationalPassengers.groupedText) international and cross-strait.",
                "國內線 \(domesticPassengers.groupedText) 人、國際及兩岸航線 \(internationalPassengers.groupedText) 人。"
            )
        }
        let named = departures.enumerated().filter { !$0.element.destination.isRest && $0.element.flights > 0 }
            .sorted { $0.element.flights != $1.element.flights ? $0.element.flights > $1.element.flights : $0.offset < $1.offset }
            .prefix(4).map(\.element)
        guard !named.isEmpty else { return kinds }
        let others = departures.reduce(Int64(0)) { $0 + $1.flights } - named.reduce(Int64(0)) { $0 + $1.flights }
        // The place's own name first, then the count in brackets: a bare
        // "name count" has no words for a table to know it by (decision 2615).
        var parts = named.map { departure in
            let place = language.text(departure.destination.englishName, departure.destination.name)
            return language.text("\(place) (\(departure.flights.groupedText))" as DisplayTextTemplate, "\(place) \(departure.flights.groupedText) 班")
        }
        if others > 0 {
            parts.append(language.text("others (\(others.groupedText))", "其他 \(others.groupedText) 班"))
        }
        return kinds + language.text(" Flights leaving today: ", "今天飛往：") + parts.joined(separator: language.text(", ", "、")) + language.text(".", "。")
    }

    /// Yesterday's count, or `nil` before the first day ends.
    public func yesterdayText(in language: DisplayLanguage) -> String? {
        guard airport.yesterdayFlights > 0 || airport.yesterdayRiders > 0 else { return nil }
        return language.text(
            "Yesterday: \(airport.yesterdayFlights.groupedText) flights, \(airport.yesterdayPassengers.groupedText) air passengers, \(airport.yesterdayRiders.groupedText) on your trains.",
            "昨天：\(airport.yesterdayFlights.groupedText) 架次、\(airport.yesterdayPassengers.groupedText) 位旅客，\(airport.yesterdayRiders.groupedText) 人搭你的車。"
        )
    }

    /// What more the railway can do, or `nil` when it carries all it can.
    public func growthText(in language: DisplayLanguage) -> String? {
        guard !isClosed, station != nil, riders > 0, riders < 2 * ridersAtMost else { return nil }
        return language.text(
            "Link its station to more stations where people live and more passengers ride; the airport draws more flights as they do.",
            "讓這一站通到更多有人住的車站，搭車的旅客會更多，機場的航班也跟著增加。"
        )
    }
}
