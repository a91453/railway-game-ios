package io.github.a91453.railwaygame

/*
 * Decision 2101: Android 1:1 port of iOS decision 1574
 * (`Sources/GamePresentation/HokurikuPhase5NetworkSpec.swift`): the Hokuriku
 * Shinkansen's Phase 5 section, Tsuruga to Kurobe-Unazukionsen, with the
 * conventional lines, third-sector railways and tramways that meet it: its ten
 * stations (distances, places, platforms and passing tracks, the trains of the
 * 14 o'clock hour, three-language readings), the supplies and gauges of every
 * line, the AC/DC dead sections and 50/60 Hz changeovers a train crosses, the
 * two Shinkansen depots, and the region box of `jp-hokuriku` widened east so
 * Kurobe-Unazukionsen is on the map.
 *
 * Data and checks only: nothing in the game reads it yet. Whole numbers only:
 * distances in tenths of a kilometre (`tenthKm`) or metres, places in
 * millionths of a degree (`microDeg`), speeds in km/h, gauges in millimetres.
 * Supplies reuse [ElectrificationSystem] from
 * `TractionPowerNeutralSectionAdvisor.kt` (decision 1501 / 1727).
 *
 * `HokurikuPhase5NetworkEngineTest` reads the original Swift files and holds
 * every constant, enum, table row and canonical FNV-1a digest to them.
 */

/** How sure a row is. */
internal enum class HokurikuPhase5Certainty(val rawValue: String) {
    /** Taken from two sources that agree. */
    SOURCED("sourced"),

    /** An approximate value ("about 12 km"): good for the map, not a survey. */
    APPROXIMATE("approximate"),

    /** Not known yet; a game default stands in and is listed as pending. */
    PENDING("pending"),
}

/** How likely a speech voice is to read a name wrong. */
internal enum class HokurikuPhase5TTSRisk(val rawValue: String) {
    LOW("low"),
    MEDIUM("medium"),
    HIGH("high"),
}

/** The shape of a station's platforms. */
internal enum class HokurikuPhase5PlatformForm(val rawValue: String) {
    /** Island platforms, two platform tracks each. */
    ISLAND("island"),

    /** Side platforms, one platform track each. */
    SIDE("side"),
}

/** One station of the Phase 5 section, from Tsuruga eastward. */
internal data class HokurikuPhase5Station(
    val id: String,
    val nameJa: String,
    /** Traditional Chinese. */
    val nameZh: String,
    /** The reading, hiragana only. */
    val kana: String,
    /** The English name, ASCII only. */
    val enDisplay: String,
    /** Operating distance from Tsuruga, in tenths of a kilometre. */
    val tenthKmFromTsuruga: Int,
    /** Operating distance from Tokyo, in tenths of a kilometre. */
    val tenthKmFromTokyo: Int,
    val latMicroDeg: Int,
    val lonMicroDeg: Int,
    val form: HokurikuPhase5PlatformForm,
    val platforms: Int,
    /** Platform tracks (passing tracks not counted). */
    val tracks: Int,
    /** Tracks through the station with no platform, for a train that does not stop: 0 or 2 (one each way). */
    val passingTracks: Int,
    val trackNumbers: List<Int>,
    /** The end of the line: no train runs through it. */
    val isTerminal: Boolean,
    /** Down trains (toward Tsuruga) in the 14 o'clock hour, fewest and most. */
    val hour14DownMin: Int,
    val hour14DownMax: Int,
    val ttsRiskJa: HokurikuPhase5TTSRisk,
    val ttsRiskZh: HokurikuPhase5TTSRisk,
    /** The hiragana a Japanese voice is given in place of the kanji; needed whenever [ttsRiskJa] is medium or high. */
    val kanaOverride: String?,
    /** Readings a voice is known to make and the override prevents. */
    val misreadings: List<String>,
    /** Whether [nameZh] is still undecided. */
    val zhPending: Boolean,
    /** JR West station numbers at the station. */
    val jrNumbers: List<String>,
    /** Stop numbers of other operators at the station. */
    val stopCodes: List<String>,
    /** Lines of [HokurikuPhase5NetworkSpec.lines] a passenger changes to. */
    val interchanges: List<String>,
    /** Platform height above the ground and building height, metres; 0 where not recorded. */
    val platformAboveGroundM: Int,
    val buildingHeightM: Int,
)

/** Who runs a line. */
internal enum class HokurikuPhase5LineKind(val rawValue: String) {
    SHINKANSEN("shinkansen"),
    JR("jr"),
    THIRD_SECTOR("thirdSector"),
    PRIVATE_RAILWAY("privateRailway"),
    TRAM("tram"),
}

/** A line of the Phase 5 network. */
internal data class HokurikuPhase5Line(
    val id: String,
    val nameJa: String,
    val nameZh: String,
    val kind: HokurikuPhase5LineKind,
    val gaugeMm: Int,
    val power: ElectrificationSystem,
    val tenthKm: Int,
    /** Its top speed, km/h. */
    val designKmh: Int,
    val certainty: HokurikuPhase5Certainty,
)

/** What kind of supply boundary. */
internal enum class HokurikuPhase5BoundaryKind(val rawValue: String) {
    /** AC meets DC: a dual-current train coasts through with its breaker open. */
    AC_DC_DEAD_SECTION("acDcDeadSection"),

    /** 50 Hz meets 60 Hz on the Shinkansen: the ground switches the section as the train passes (an SP, sectioning post). */
    FREQUENCY_CHANGEOVER("frequencyChangeover"),
}

/** A place where one supply meets another. */
internal data class HokurikuPhase5Boundary(
    val id: String,
    val nameJa: String,
    val kind: HokurikuPhase5BoundaryKind,
    /** The line it is on. */
    val line: String,
    /** The supply on the Tokyo or Maibara side, and on the other side. */
    val sideA: ElectrificationSystem,
    val sideB: ElectrificationSystem,
    val gaugeMm: Int,
    /** Operating distance from Tokyo, tenths of a kilometre; `null` where not known. */
    val tenthKmFromTokyo: Int?,
    /** Distance from the named station, metres; `null` where not known. */
    val metresFromStation: Int?,
    /** Distance from the nearest tunnel portal, metres; `null` where none. */
    val metresFromPortal: Int?,
    /** Whether it lies inside the Phase 5 region box. */
    val insidePhase5: Boolean,
    val certainty: HokurikuPhase5Certainty,
    /** The same boundary's row in decision 1501, if it has one. */
    val ref1501: String?,
)

/** A train type. */
internal data class HokurikuPhase5Vehicle(
    val id: String,
    val nameJa: String,
    val gaugeMm: Int,
    /** The supplies it draws from; empty for a self-powered train. */
    val systems: List<ElectrificationSystem>,
    /** Diesel or diesel-hybrid: runs with or without a wire, draws none. */
    val selfPowered: Boolean,
    val maxKmh: Int,
    val cars: Int,
)

/** A Shinkansen service's stops in the Phase 5 section, from Tsuruga east. */
internal data class HokurikuPhase5Service(
    val id: String,
    val nameJa: String,
    val stops: List<String>,
    val certainty: HokurikuPhase5Certainty,
)

/** Which way from its station a depot lies. */
internal enum class HokurikuPhase5Direction(val rawValue: String) {
    WEST("west"),
    SOUTH("south"),
}

/** A Shinkansen depot. */
internal data class HokurikuPhase5Depot(
    val id: String,
    val nameJa: String,
    val nearStation: String,
    /** How far from that station, tenths of a kilometre. */
    val tenthKmOffset: Int,
    val direction: HokurikuPhase5Direction,
    /** The platform track it is reached from; `null` where not recorded. */
    val accessTrack: Int?,
    /** Arrival and storage tracks; 0 where not recorded. */
    val storageTracks: Int,
    /** Sets it can hold; 0 where not recorded. */
    val capacitySets: Int,
    /** Sets and cars allotted to it; 0 where not recorded. */
    val fleetSets: Int,
    val fleetCars: Int,
    val certainty: HokurikuPhase5Certainty,
)

/** A region box in millionths of a degree. */
internal data class HokurikuPhase5RegionBox(
    val id: String,
    val southMicroDeg: Int,
    val northMicroDeg: Int,
    val westMicroDeg: Int,
    val eastMicroDeg: Int,
)

/** How the east edge of `jp-hokuriku` reaches Kurobe-Unazukionsen. */
internal enum class HokurikuPhase5EastEdgeMode(val rawValue: String) {
    /** The box's east edge moves to 137.55°: the station is on the map. */
    EXTENDED_BOX("extendedBox"),

    /** The box stays at 137.4°: the station is reached through an east portal, off the map. */
    EAST_PORTAL("eastPortal"),
}

/** What a reference case or scenario asks the engine. */
internal enum class HokurikuPhase5CaseKind(val rawValue: String) {
    /** Overtaking at `target`; `flag`: the fast train stops there too. */
    OVERTAKE("overtake"),

    /** `subject` runs on line `target`. */
    LINE("line"),

    /** `subject` crosses boundary `target`. */
    BOUNDARY("boundary"),

    /** Station `target` against a box; `flag`: the extended box. */
    REGION("region"),

    /** Service `subject` overtakes service `other` at station `targets[0]`. */
    PLAN("plan"),

    /** `subject` runs `targets` in order (`line:` and `boundary:` items). */
    ROUTE("route"),

    /** How many stations fall in a box; `flag`: the extended box. */
    REGION_SWEEP("regionSweep"),
}

/** One of the sixteen reference cases. */
internal data class HokurikuPhase5ReferenceCase(
    val id: String,
    val kind: HokurikuPhase5CaseKind,
    val subject: String,
    val target: String,
    val flag: Boolean,
    val expected: String,
)

/** One of the twelve operating scenarios. */
internal data class HokurikuPhase5Scenario(
    val id: String,
    val titleZh: String,
    val kind: HokurikuPhase5CaseKind,
    val subject: String,
    val other: String,
    val targets: List<String>,
    val flag: Boolean,
    val expected: String,
)

/** A value not known yet. */
internal data class HokurikuPhase5PendingItem(
    val scope: String,
    val field: String,
)

/** Decision 1574 / 2101: the rows of the contract. */
internal object HokurikuPhase5NetworkSpec {
    const val DECISION = 1574
    const val TASK = "HOKURIKU-PHASE5-NETWORK-SPEC"

    /** Whether the game loads it (it does not). */
    const val TEST_DATA_ONLY = true

    /** The `RegionID` raw value the section belongs to. */
    const val REGION_ID = "jp-hokuriku"

    /** Tsuruga's operating distance from Tokyo, tenths of a kilometre. */
    const val TSURUGA_FROM_TOKYO_TENTH_KM = 5756

    /** The Shinkansen's design speed, gauge and cars per set. */
    const val DESIGN_KMH = 260
    const val SHINKANSEN_GAUGE_MM = 1435
    const val CONVENTIONAL_GAUGE_MM = 1067
    const val SHINKANSEN_CARS = 12

    /**
     * Metres per degree of longitude at Kurobe-Unazukionsen's latitude
     * (36.87°: 111,320 m × cos 36.87°); a game default for the whole box.
     */
    const val METRES_PER_DEGREE_LONGITUDE = 89060

    /** The east edge this decision chooses. */
    val CHOSEN_EAST_EDGE: HokurikuPhase5EastEdgeMode = HokurikuPhase5EastEdgeMode.EXTENDED_BOX

    /** The digest of [HokurikuPhase5NetworkEngine.canonicalText] for the standard rows; iOS and Python compute the same. */
    const val EXPECTED_DIGEST: ULong = 0xe7df_64d8_6b57_c378uL

    val stations: List<HokurikuPhase5Station> = listOf(
        HokurikuPhase5Station(
            id = "tsuruga", nameJa = "敦賀", nameZh = "敦賀", kana = "つるが", enDisplay = "Tsuruga",
            tenthKmFromTsuruga = 0, tenthKmFromTokyo = 5756, latMicroDeg = 35_644_600, lonMicroDeg = 136_078_100,
            form = HokurikuPhase5PlatformForm.ISLAND, platforms = 2, tracks = 4, passingTracks = 0,
            trackNumbers = listOf(11, 12, 13, 14), isTerminal = true, hour14DownMin = 3, hour14DownMax = 3,
            ttsRiskJa = HokurikuPhase5TTSRisk.MEDIUM, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = "つるが", misreadings = listOf("とんが"), zhPending = false,
            jrNumbers = listOf("JR-A01", "JR-B08"), stopCodes = emptyList(),
            interchanges = listOf("jr-hokuriku-biwako", "jr-kosei", "hapiline-fukui"),
            platformAboveGroundM = 21, buildingHeightM = 37,
        ),
        HokurikuPhase5Station(
            id = "echizen-takefu", nameJa = "越前たけふ", nameZh = "越前たけふ", kana = "えちぜんたけふ", enDisplay = "Echizen-Takefu",
            tenthKmFromTsuruga = 302, tenthKmFromTokyo = 5454, latMicroDeg = 35_895_700, lonMicroDeg = 136_199_300,
            form = HokurikuPhase5PlatformForm.SIDE, platforms = 2, tracks = 2, passingTracks = 2,
            trackNumbers = listOf(1, 2), isTerminal = false, hour14DownMin = 2, hour14DownMax = 2,
            ttsRiskJa = HokurikuPhase5TTSRisk.HIGH, ttsRiskZh = HokurikuPhase5TTSRisk.HIGH,
            kanaOverride = "えちぜんたけふ", misreadings = listOf("えちぜんたけう"), zhPending = true,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = emptyList(),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "fukui", nameJa = "福井", nameZh = "福井", kana = "ふくい", enDisplay = "Fukui",
            tenthKmFromTsuruga = 492, tenthKmFromTokyo = 5264, latMicroDeg = 36_062_400, lonMicroDeg = 136_224_400,
            form = HokurikuPhase5PlatformForm.ISLAND, platforms = 1, tracks = 2, passingTracks = 0,
            trackNumbers = listOf(11, 12), isTerminal = false, hour14DownMin = 2, hour14DownMax = 3,
            ttsRiskJa = HokurikuPhase5TTSRisk.LOW, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = null, misreadings = emptyList(), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(),
            interchanges = listOf("fukui-railway", "hapiline-fukui", "echizen-railway"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "awaraonsen", nameJa = "芦原温泉", nameZh = "蘆原溫泉", kana = "あわらおんせん", enDisplay = "Awaraonsen",
            tenthKmFromTsuruga = 672, tenthKmFromTokyo = 5084, latMicroDeg = 36_215_600, lonMicroDeg = 136_235_600,
            form = HokurikuPhase5PlatformForm.SIDE, platforms = 2, tracks = 2, passingTracks = 0,
            trackNumbers = listOf(11, 12), isTerminal = false, hour14DownMin = 2, hour14DownMax = 2,
            ttsRiskJa = HokurikuPhase5TTSRisk.HIGH, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = "あわらおんせん", misreadings = listOf("あしはらおんせん"), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = listOf("hapiline-fukui"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "kagaonsen", nameJa = "加賀温泉", nameZh = "加賀溫泉", kana = "かがおんせん", enDisplay = "Kagaonsen",
            tenthKmFromTsuruga = 835, tenthKmFromTokyo = 4921, latMicroDeg = 36_320_100, lonMicroDeg = 136_350_900,
            form = HokurikuPhase5PlatformForm.SIDE, platforms = 2, tracks = 2, passingTracks = 2,
            trackNumbers = listOf(11, 12), isTerminal = false, hour14DownMin = 2, hour14DownMax = 2,
            ttsRiskJa = HokurikuPhase5TTSRisk.LOW, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = null, misreadings = emptyList(), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = listOf("ir-ishikawa"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "komatsu", nameJa = "小松", nameZh = "小松", kana = "こまつ", enDisplay = "Komatsu",
            tenthKmFromTsuruga = 980, tenthKmFromTokyo = 4776, latMicroDeg = 36_402_900, lonMicroDeg = 136_453_400,
            form = HokurikuPhase5PlatformForm.SIDE, platforms = 2, tracks = 2, passingTracks = 0,
            trackNumbers = listOf(11, 12), isTerminal = false, hour14DownMin = 2, hour14DownMax = 2,
            ttsRiskJa = HokurikuPhase5TTSRisk.LOW, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = null, misreadings = emptyList(), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = listOf("ir-ishikawa"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "kanazawa", nameJa = "金沢", nameZh = "金澤", kana = "かなざわ", enDisplay = "Kanazawa",
            tenthKmFromTsuruga = 1251, tenthKmFromTokyo = 4505, latMicroDeg = 36_578_100, lonMicroDeg = 136_648_600,
            form = HokurikuPhase5PlatformForm.ISLAND, platforms = 2, tracks = 4, passingTracks = 0,
            trackNumbers = listOf(11, 12, 13, 14), isTerminal = false, hour14DownMin = 3, hour14DownMax = 3,
            ttsRiskJa = HokurikuPhase5TTSRisk.LOW, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = null, misreadings = emptyList(), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = listOf("ir-ishikawa", "jr-nanao"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "shin-takaoka", nameJa = "新高岡", nameZh = "新高岡", kana = "しんたかおか", enDisplay = "Shin-Takaoka",
            tenthKmFromTsuruga = 1648, tenthKmFromTokyo = 4108, latMicroDeg = 36_726_400, lonMicroDeg = 137_010_800,
            form = HokurikuPhase5PlatformForm.SIDE, platforms = 2, tracks = 2, passingTracks = 0,
            trackNumbers = listOf(11, 12), isTerminal = false, hour14DownMin = 2, hour14DownMax = 2,
            ttsRiskJa = HokurikuPhase5TTSRisk.LOW, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = null, misreadings = emptyList(), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = listOf("jr-johana"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "toyama", nameJa = "富山", nameZh = "富山", kana = "とやま", enDisplay = "Toyama",
            tenthKmFromTsuruga = 1837, tenthKmFromTokyo = 3919, latMicroDeg = 36_701_200, lonMicroDeg = 137_213_100,
            form = HokurikuPhase5PlatformForm.ISLAND, platforms = 2, tracks = 4, passingTracks = 0,
            trackNumbers = listOf(11, 12, 13, 14), isTerminal = false, hour14DownMin = 2, hour14DownMax = 3,
            ttsRiskJa = HokurikuPhase5TTSRisk.MEDIUM, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = "とやま", misreadings = listOf("とみやま"), zhPending = false,
            jrNumbers = emptyList(), stopCodes = listOf("C15", "T01"),
            interchanges = listOf("ainokaze-toyama", "jr-takayama", "toyama-tram", "dentetsu-toyama"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
        HokurikuPhase5Station(
            id = "kurobe-unazukionsen", nameJa = "黒部宇奈月温泉", nameZh = "黑部宇奈月溫泉", kana = "くろべうなづきおんせん", enDisplay = "Kurobe-Unazukionsen",
            tenthKmFromTsuruga = 2175, tenthKmFromTokyo = 3581, latMicroDeg = 36_874_000, lonMicroDeg = 137_481_400,
            form = HokurikuPhase5PlatformForm.SIDE, platforms = 2, tracks = 2, passingTracks = 0,
            trackNumbers = listOf(11, 12), isTerminal = false, hour14DownMin = 1, hour14DownMax = 1,
            ttsRiskJa = HokurikuPhase5TTSRisk.HIGH, ttsRiskZh = HokurikuPhase5TTSRisk.LOW,
            kanaOverride = "くろべうなづきおんせん", misreadings = listOf("くろべうなつきおんせん", "くろべうなずきおんせん"), zhPending = false,
            jrNumbers = emptyList(), stopCodes = emptyList(), interchanges = listOf("dentetsu-toyama"),
            platformAboveGroundM = 0, buildingHeightM = 0,
        ),
    )

    val lines: List<HokurikuPhase5Line> = listOf(
        HokurikuPhase5Line(
            id = "hokuriku-shinkansen-p5", nameJa = "北陸新幹線（敦賀–黒部宇奈月温泉）", nameZh = "北陸新幹線（敦賀–黑部宇奈月溫泉）",
            kind = HokurikuPhase5LineKind.SHINKANSEN, gaugeMm = 1435, power = ElectrificationSystem.AC25K_60HZ,
            tenthKm = 2175, designKmh = 260, certainty = HokurikuPhase5Certainty.SOURCED,
        ),
        HokurikuPhase5Line(
            id = "hapiline-fukui", nameJa = "ハピラインふくい線", nameZh = "HAPI-LINE 福井線",
            kind = HokurikuPhase5LineKind.THIRD_SECTOR, gaugeMm = 1067, power = ElectrificationSystem.AC20K_60HZ,
            tenthKm = 843, designKmh = 120, certainty = HokurikuPhase5Certainty.SOURCED,
        ),
        HokurikuPhase5Line(
            id = "ir-ishikawa", nameJa = "IRいしかわ鉄道線", nameZh = "IR石川鐵道線",
            kind = HokurikuPhase5LineKind.THIRD_SECTOR, gaugeMm = 1067, power = ElectrificationSystem.AC20K_60HZ,
            tenthKm = 642, designKmh = 120, certainty = HokurikuPhase5Certainty.SOURCED,
        ),
        HokurikuPhase5Line(
            id = "ainokaze-toyama", nameJa = "あいの風とやま鉄道線", nameZh = "愛之風富山鐵道線",
            kind = HokurikuPhase5LineKind.THIRD_SECTOR, gaugeMm = 1067, power = ElectrificationSystem.AC20K_60HZ,
            tenthKm = 1001, designKmh = 120, certainty = HokurikuPhase5Certainty.SOURCED,
        ),
        HokurikuPhase5Line(
            id = "nihonkai-hisui", nameJa = "日本海ひすいライン", nameZh = "日本海翡翠線",
            kind = HokurikuPhase5LineKind.THIRD_SECTOR, gaugeMm = 1067, power = ElectrificationSystem.AC20K_60HZ,
            tenthKm = 593, designKmh = 110, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "jr-hokuriku-biwako", nameJa = "北陸本線（米原–敦賀）", nameZh = "北陸本線（米原–敦賀）",
            kind = HokurikuPhase5LineKind.JR, gaugeMm = 1067, power = ElectrificationSystem.DC1500_OVERHEAD,
            tenthKm = 459, designKmh = 120, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "jr-kosei", nameJa = "湖西線", nameZh = "湖西線",
            kind = HokurikuPhase5LineKind.JR, gaugeMm = 1067, power = ElectrificationSystem.DC1500_OVERHEAD,
            tenthKm = 741, designKmh = 130, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "jr-nanao", nameJa = "七尾線", nameZh = "七尾線",
            kind = HokurikuPhase5LineKind.JR, gaugeMm = 1067, power = ElectrificationSystem.DC1500_OVERHEAD,
            tenthKm = 595, designKmh = 100, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "jr-takayama", nameJa = "高山本線", nameZh = "高山本線",
            kind = HokurikuPhase5LineKind.JR, gaugeMm = 1067, power = ElectrificationSystem.NON_ELECTRIFIED,
            tenthKm = 2258, designKmh = 120, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "jr-johana", nameJa = "城端線", nameZh = "城端線",
            kind = HokurikuPhase5LineKind.JR, gaugeMm = 1067, power = ElectrificationSystem.NON_ELECTRIFIED,
            tenthKm = 299, designKmh = 85, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "toyama-tram", nameJa = "富山地方鉄道 富山軌道線", nameZh = "富山地方鐵道 富山市內電車",
            kind = HokurikuPhase5LineKind.TRAM, gaugeMm = 1067, power = ElectrificationSystem.DC600_TRAMWAY,
            tenthKm = 154, designKmh = 40, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "fukui-railway", nameJa = "福井鉄道 福武線", nameZh = "福井鐵道 福武線",
            kind = HokurikuPhase5LineKind.TRAM, gaugeMm = 1067, power = ElectrificationSystem.DC600_TRAMWAY,
            tenthKm = 214, designKmh = 65, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "echizen-railway", nameJa = "えちぜん鉄道", nameZh = "越前鐵道",
            kind = HokurikuPhase5LineKind.PRIVATE_RAILWAY, gaugeMm = 1067, power = ElectrificationSystem.DC600_TRAMWAY,
            tenthKm = 530, designKmh = 65, certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Line(
            id = "dentetsu-toyama", nameJa = "富山地方鉄道 本線", nameZh = "富山地方鐵道 本線",
            kind = HokurikuPhase5LineKind.PRIVATE_RAILWAY, gaugeMm = 1067, power = ElectrificationSystem.DC1500_OVERHEAD,
            tenthKm = 533, designKmh = 95, certainty = HokurikuPhase5Certainty.PENDING,
        ),
    )

    /** From Tokyo westward for the Shinkansen, then the conventional lines. */
    val boundaries: List<HokurikuPhase5Boundary> = listOf(
        HokurikuPhase5Boundary(
            id = "shin-karuizawa-sp", nameJa = "軽井沢付近 50→60 Hz 切替",
            kind = HokurikuPhase5BoundaryKind.FREQUENCY_CHANGEOVER, line = "hokuriku-shinkansen",
            sideA = ElectrificationSystem.AC25K_50HZ, sideB = ElectrificationSystem.AC25K_60HZ,
            gaugeMm = 1435, tenthKmFromTokyo = null, metresFromStation = null, metresFromPortal = null,
            insidePhase5 = false, certainty = HokurikuPhase5Certainty.PENDING, ref1501 = "karuizawa-sakudaira",
        ),
        HokurikuPhase5Boundary(
            id = "shin-takada-sp", nameJa = "上越妙高付近 60→50 Hz 切替",
            kind = HokurikuPhase5BoundaryKind.FREQUENCY_CHANGEOVER, line = "hokuriku-shinkansen",
            sideA = ElectrificationSystem.AC25K_60HZ, sideB = ElectrificationSystem.AC25K_50HZ,
            gaugeMm = 1435, tenthKmFromTokyo = null, metresFromStation = null, metresFromPortal = null,
            insidePhase5 = false, certainty = HokurikuPhase5Certainty.PENDING, ref1501 = null,
        ),
        HokurikuPhase5Boundary(
            id = "shin-itoigawa-sp", nameJa = "糸魚川–黒部宇奈月温泉間 50→60 Hz 切替",
            kind = HokurikuPhase5BoundaryKind.FREQUENCY_CHANGEOVER, line = "hokuriku-shinkansen",
            sideA = ElectrificationSystem.AC25K_50HZ, sideB = ElectrificationSystem.AC25K_60HZ,
            gaugeMm = 1435, tenthKmFromTokyo = null, metresFromStation = null, metresFromPortal = null,
            insidePhase5 = false, certainty = HokurikuPhase5Certainty.PENDING, ref1501 = null,
        ),
        HokurikuPhase5Boundary(
            id = "tsuruga-north-dead-section", nameJa = "敦賀北方デッドセクション",
            kind = HokurikuPhase5BoundaryKind.AC_DC_DEAD_SECTION, line = "hapiline-fukui",
            sideA = ElectrificationSystem.DC1500_OVERHEAD, sideB = ElectrificationSystem.AC20K_60HZ,
            gaugeMm = 1067, tenthKmFromTokyo = null, metresFromStation = 1700, metresFromPortal = 400,
            insidePhase5 = true, certainty = HokurikuPhase5Certainty.SOURCED, ref1501 = "tsuruga-minamiimajo",
        ),
        HokurikuPhase5Boundary(
            id = "tsubata-nanao-dead-section", nameJa = "津幡–中津幡間デッドセクション",
            kind = HokurikuPhase5BoundaryKind.AC_DC_DEAD_SECTION, line = "jr-nanao",
            sideA = ElectrificationSystem.AC20K_60HZ, sideB = ElectrificationSystem.DC1500_OVERHEAD,
            gaugeMm = 1067, tenthKmFromTokyo = null, metresFromStation = null, metresFromPortal = null,
            insidePhase5 = true, certainty = HokurikuPhase5Certainty.PENDING, ref1501 = null,
        ),
        HokurikuPhase5Boundary(
            id = "itoigawa-kajiyashiki-dead-section", nameJa = "糸魚川–梶屋敷間デッドセクション",
            kind = HokurikuPhase5BoundaryKind.AC_DC_DEAD_SECTION, line = "nihonkai-hisui",
            sideA = ElectrificationSystem.AC20K_60HZ, sideB = ElectrificationSystem.DC1500_OVERHEAD,
            gaugeMm = 1067, tenthKmFromTokyo = null, metresFromStation = null, metresFromPortal = null,
            insidePhase5 = false, certainty = HokurikuPhase5Certainty.PENDING, ref1501 = null,
        ),
    )

    val vehicles: List<HokurikuPhase5Vehicle> = listOf(
        HokurikuPhase5Vehicle(
            id = "w7", nameJa = "W7系", gaugeMm = 1435,
            systems = listOf(ElectrificationSystem.AC25K_50HZ, ElectrificationSystem.AC25K_60HZ),
            selfPowered = false, maxKmh = 260, cars = 12,
        ),
        HokurikuPhase5Vehicle(
            id = "e7", nameJa = "E7系", gaugeMm = 1435,
            systems = listOf(ElectrificationSystem.AC25K_50HZ, ElectrificationSystem.AC25K_60HZ),
            selfPowered = false, maxKmh = 260, cars = 12,
        ),
        HokurikuPhase5Vehicle(
            id = "n700s", nameJa = "N700S（60 Hz 単周波の対照）", gaugeMm = 1435,
            systems = listOf(ElectrificationSystem.AC25K_60HZ),
            selfPowered = false, maxKmh = 300, cars = 16,
        ),
        HokurikuPhase5Vehicle(
            id = "e5", nameJa = "E5系（50 Hz 単周波の対照）", gaugeMm = 1435,
            systems = listOf(ElectrificationSystem.AC25K_50HZ),
            selfPowered = false, maxKmh = 320, cars = 10,
        ),
        HokurikuPhase5Vehicle(
            id = "jr521", nameJa = "521系", gaugeMm = 1067,
            systems = listOf(ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_60HZ),
            selfPowered = false, maxKmh = 120, cars = 2,
        ),
        HokurikuPhase5Vehicle(
            id = "jr225", nameJa = "225系（直流専用の対照）", gaugeMm = 1067,
            systems = listOf(ElectrificationSystem.DC1500_OVERHEAD),
            selfPowered = false, maxKmh = 130, cars = 4,
        ),
        HokurikuPhase5Vehicle(
            id = "hc85", nameJa = "HC85系", gaugeMm = 1067,
            systems = emptyList(), selfPowered = true, maxKmh = 120, cars = 4,
        ),
        HokurikuPhase5Vehicle(
            id = "kiha120", nameJa = "キハ120形", gaugeMm = 1067,
            systems = emptyList(), selfPowered = true, maxKmh = 95, cars = 1,
        ),
        HokurikuPhase5Vehicle(
            id = "toyama-lrv", nameJa = "富山地方鉄道 低床車", gaugeMm = 1067,
            systems = listOf(ElectrificationSystem.DC600_TRAMWAY),
            selfPowered = false, maxKmh = 40, cars = 3,
        ),
        HokurikuPhase5Vehicle(
            id = "fukui-f1000", nameJa = "福井鉄道 F1000形", gaugeMm = 1067,
            systems = listOf(ElectrificationSystem.DC600_TRAMWAY),
            selfPowered = false, maxKmh = 65, cars = 3,
        ),
        HokurikuPhase5Vehicle(
            id = "echizen-l", nameJa = "えちぜん鉄道 L形", gaugeMm = 1067,
            systems = listOf(ElectrificationSystem.DC600_TRAMWAY),
            selfPowered = false, maxKmh = 65, cars = 2,
        ),
    )

    val services: List<HokurikuPhase5Service> = listOf(
        HokurikuPhase5Service(
            id = "kagayaki", nameJa = "かがやき",
            stops = listOf("tsuruga", "fukui", "kanazawa", "toyama"),
            certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Service(
            id = "hakutaka", nameJa = "はくたか",
            stops = listOf(
                "tsuruga", "echizen-takefu", "fukui", "awaraonsen", "kagaonsen",
                "komatsu", "kanazawa", "shin-takaoka", "toyama", "kurobe-unazukionsen",
            ),
            certainty = HokurikuPhase5Certainty.PENDING,
        ),
        HokurikuPhase5Service(
            id = "tsurugi-all-stops", nameJa = "つるぎ（各駅）",
            stops = listOf(
                "tsuruga", "echizen-takefu", "fukui", "awaraonsen", "kagaonsen",
                "komatsu", "kanazawa", "shin-takaoka", "toyama",
            ),
            certainty = HokurikuPhase5Certainty.SOURCED,
        ),
        HokurikuPhase5Service(
            id = "tsurugi-rapid", nameJa = "つるぎ（速達）",
            stops = listOf("tsuruga", "fukui", "kanazawa"),
            certainty = HokurikuPhase5Certainty.SOURCED,
        ),
    )

    val depots: List<HokurikuPhase5Depot> = listOf(
        HokurikuPhase5Depot(
            id = "hakusan-general-depot", nameJa = "白山総合車両所", nearStation = "kanazawa",
            tenthKmOffset = 120, direction = HokurikuPhase5Direction.WEST,
            accessTrack = null, storageTracks = 0, capacitySets = 0, fleetSets = 22, fleetCars = 264,
            certainty = HokurikuPhase5Certainty.APPROXIMATE,
        ),
        HokurikuPhase5Depot(
            id = "tsuruga-branch-depot", nameJa = "白山総合車両所敦賀支所", nearStation = "tsuruga",
            tenthKmOffset = 20, direction = HokurikuPhase5Direction.SOUTH,
            accessTrack = 14, storageTracks = 7, capacitySets = 10, fleetSets = 0, fleetCars = 0,
            certainty = HokurikuPhase5Certainty.APPROXIMATE,
        ),
    )

    /**
     * The legacy box is decision 1245's `jp-hokuriku` box as
     * `NagoyaWave1WiringChecker.regionBoxes` writes it (35.6–37.0°N,
     * 135.9–137.4°E); the extended one moves only its east edge.
     */
    val regionBoxes: List<HokurikuPhase5RegionBox> = listOf(
        HokurikuPhase5RegionBox(
            id = "legacy", southMicroDeg = 35_600_000, northMicroDeg = 37_000_000,
            westMicroDeg = 135_900_000, eastMicroDeg = 137_400_000,
        ),
        HokurikuPhase5RegionBox(
            id = "extended", southMicroDeg = 35_600_000, northMicroDeg = 37_000_000,
            westMicroDeg = 135_900_000, eastMicroDeg = 137_550_000,
        ),
    )

    val referenceCases: List<HokurikuPhase5ReferenceCase> = listOf(
        HokurikuPhase5ReferenceCase("overtake-echizen-takefu-pass", HokurikuPhase5CaseKind.OVERTAKE, "", "echizen-takefu", false, "passThrough"),
        HokurikuPhase5ReferenceCase("overtake-kagaonsen-pass", HokurikuPhase5CaseKind.OVERTAKE, "", "kagaonsen", false, "passThrough"),
        HokurikuPhase5ReferenceCase("overtake-fukui-pass", HokurikuPhase5CaseKind.OVERTAKE, "", "fukui", false, "forbidden:noPassingTrack"),
        HokurikuPhase5ReferenceCase("overtake-kanazawa-both-stop", HokurikuPhase5CaseKind.OVERTAKE, "", "kanazawa", true, "bothStop"),
        HokurikuPhase5ReferenceCase("overtake-tsuruga-terminal", HokurikuPhase5CaseKind.OVERTAKE, "", "tsuruga", true, "forbidden:terminal"),
        HokurikuPhase5ReferenceCase("w7-phase5-line", HokurikuPhase5CaseKind.LINE, "w7", "hokuriku-shinkansen-p5", false, "ok"),
        HokurikuPhase5ReferenceCase("e7-shin-itoigawa-sp", HokurikuPhase5CaseKind.BOUNDARY, "e7", "shin-itoigawa-sp", false, "groundSwitched"),
        HokurikuPhase5ReferenceCase("n700s-shin-itoigawa-sp", HokurikuPhase5CaseKind.BOUNDARY, "n700s", "shin-itoigawa-sp", false, "blocked:system-ac25k50Hz"),
        HokurikuPhase5ReferenceCase("521-tsuruga-north", HokurikuPhase5CaseKind.BOUNDARY, "jr521", "tsuruga-north-dead-section", false, "coast"),
        HokurikuPhase5ReferenceCase("225-tsuruga-north", HokurikuPhase5CaseKind.BOUNDARY, "jr225", "tsuruga-north-dead-section", false, "blocked:system-ac20k60Hz"),
        HokurikuPhase5ReferenceCase("521-tsubata-nanao", HokurikuPhase5CaseKind.BOUNDARY, "jr521", "tsubata-nanao-dead-section", false, "coast"),
        HokurikuPhase5ReferenceCase("hc85-takayama", HokurikuPhase5CaseKind.LINE, "hc85", "jr-takayama", false, "selfPowered"),
        HokurikuPhase5ReferenceCase("521-takayama", HokurikuPhase5CaseKind.LINE, "jr521", "jr-takayama", false, "blocked:noWire"),
        HokurikuPhase5ReferenceCase("w7-hapiline", HokurikuPhase5CaseKind.LINE, "w7", "hapiline-fukui", false, "blocked:gauge-1067"),
        HokurikuPhase5ReferenceCase("kurobe-legacy-box", HokurikuPhase5CaseKind.REGION, "", "kurobe-unazukionsen", false, "beyondEast:7249"),
        HokurikuPhase5ReferenceCase("kurobe-extended-box", HokurikuPhase5CaseKind.REGION, "", "kurobe-unazukionsen", true, "inside"),
    )

    val scenarios: List<HokurikuPhase5Scenario> = listOf(
        HokurikuPhase5Scenario(
            id = "kagayaki-passes-tsurugi-echizen-takefu", titleZh = "かがやき在越前たけふ走通過線越過各停つるぎ",
            kind = HokurikuPhase5CaseKind.PLAN, subject = "kagayaki", other = "tsurugi-all-stops",
            targets = listOf("echizen-takefu"), flag = false, expected = "passThrough",
        ),
        HokurikuPhase5Scenario(
            id = "rapid-passes-tsurugi-kagaonsen", titleZh = "速達つるぎ在加賀溫泉越過各停つるぎ",
            kind = HokurikuPhase5CaseKind.PLAN, subject = "tsurugi-rapid", other = "tsurugi-all-stops",
            targets = listOf("kagaonsen"), flag = false, expected = "passThrough",
        ),
        HokurikuPhase5Scenario(
            id = "kagayaki-awaraonsen-no-passing", titleZh = "蘆原溫泉無通過線不可排越行",
            kind = HokurikuPhase5CaseKind.PLAN, subject = "kagayaki", other = "tsurugi-all-stops",
            targets = listOf("awaraonsen"), flag = false, expected = "forbidden:noPassingTrack",
        ),
        HokurikuPhase5Scenario(
            id = "kagayaki-komatsu-no-passing", titleZh = "小松暫照無通過線不可排越行",
            kind = HokurikuPhase5CaseKind.PLAN, subject = "kagayaki", other = "tsurugi-all-stops",
            targets = listOf("komatsu"), flag = false, expected = "forbidden:noPassingTrack",
        ),
        HokurikuPhase5Scenario(
            id = "kagayaki-hakutaka-kanazawa", titleZh = "金澤島式四線緩急接續",
            kind = HokurikuPhase5CaseKind.PLAN, subject = "kagayaki", other = "hakutaka",
            targets = listOf("kanazawa"), flag = false, expected = "bothStop",
        ),
        HokurikuPhase5Scenario(
            id = "rapid-tsurugi-fukui-two-tracks", titleZh = "福井一面二線兩車皆停仍不可越行",
            kind = HokurikuPhase5CaseKind.PLAN, subject = "tsurugi-rapid", other = "tsurugi-all-stops",
            targets = listOf("fukui"), flag = false, expected = "forbidden:noPassingTrack",
        ),
        HokurikuPhase5Scenario(
            id = "w7-tokyo-to-tsuruga", titleZh = "W7 系東京直通敦賀通過三處頻率切換",
            kind = HokurikuPhase5CaseKind.ROUTE, subject = "w7", other = "",
            targets = listOf("boundary:shin-karuizawa-sp", "boundary:shin-takada-sp", "boundary:shin-itoigawa-sp", "line:hokuriku-shinkansen-p5"),
            flag = false, expected = "ok",
        ),
        HokurikuPhase5Scenario(
            id = "e5-blocked-at-karuizawa", titleZh = "E5 系 50 Hz 單頻在輕井澤受阻",
            kind = HokurikuPhase5CaseKind.ROUTE, subject = "e5", other = "",
            targets = listOf("boundary:shin-karuizawa-sp", "line:hokuriku-shinkansen-p5"),
            flag = false, expected = "blocked:system-ac25k60Hz",
        ),
        HokurikuPhase5Scenario(
            id = "521-maibara-to-nanao", titleZh = "521 系米原經敦賀與津幡兩死區直通七尾線",
            kind = HokurikuPhase5CaseKind.ROUTE, subject = "jr521", other = "",
            targets = listOf(
                "line:jr-hokuriku-biwako", "boundary:tsuruga-north-dead-section",
                "line:hapiline-fukui", "line:ir-ishikawa", "boundary:tsubata-nanao-dead-section", "line:jr-nanao",
            ),
            flag = false, expected = "ok",
        ),
        HokurikuPhase5Scenario(
            id = "225-into-hapiline", titleZh = "直流專用 225 系不可進入交流區",
            kind = HokurikuPhase5CaseKind.ROUTE, subject = "jr225", other = "",
            targets = listOf("line:jr-hokuriku-biwako", "boundary:tsuruga-north-dead-section", "line:hapiline-fukui"),
            flag = false, expected = "blocked:system-ac20k60Hz",
        ),
        HokurikuPhase5Scenario(
            id = "toyama-lrv-onto-dentetsu", titleZh = "600 V 路面電車不可駛入電鐵富山 1500 V 本線",
            kind = HokurikuPhase5CaseKind.ROUTE, subject = "toyama-lrv", other = "",
            targets = listOf("line:toyama-tram", "line:dentetsu-toyama"),
            flag = false, expected = "blocked:system-dc1500Overhead",
        ),
        HokurikuPhase5Scenario(
            id = "extended-box-sweep", titleZh = "擴展區域盒收進全部十站",
            kind = HokurikuPhase5CaseKind.REGION_SWEEP, subject = "", other = "",
            targets = emptyList(), flag = true, expected = "inside:10",
        ),
    )

    /** Values not known yet, beside every row of [HokurikuPhase5Certainty.PENDING]. */
    val pendingRows: List<HokurikuPhase5PendingItem> = listOf(
        HokurikuPhase5PendingItem("shin-karuizawa-sp", "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem("shin-takada-sp", "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem("shin-itoigawa-sp", "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem("komatsu", "passingTracks"),
        HokurikuPhase5PendingItem("shin-takaoka", "tenthKmFromTokyo"),
        HokurikuPhase5PendingItem("shin-takaoka", "trackNumbers"),
        HokurikuPhase5PendingItem("kurobe-unazukionsen", "trackNumbers"),
        HokurikuPhase5PendingItem("echizen-takefu", "nameZh"),
        HokurikuPhase5PendingItem("toyama", "hour14DownMax"),
        HokurikuPhase5PendingItem("tsuruga", "jrNumbers"),
        HokurikuPhase5PendingItem("toyama", "stopCodes"),
        HokurikuPhase5PendingItem("hakusan-general-depot", "fleetSets"),
        HokurikuPhase5PendingItem("contract", "metresPerDegreeLongitude"),
        HokurikuPhase5PendingItem("vehicles", "maxKmh"),
    )
}
