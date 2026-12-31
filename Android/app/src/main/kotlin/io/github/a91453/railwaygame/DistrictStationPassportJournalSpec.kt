package io.github.a91453.railwaygame

/*
 * Decision 2087: the district and local-food pages of the station passport, value
 * by value the same as iOS's
 * (Sources/GamePresentation/DistrictStationPassportJournalSpec.swift). The
 * arithmetic is in DistrictStationPassportJournalEngine.kt.
 *
 * Only values: the regions, the three steps of a page, the first catalogue of
 * stations and foods, and sixteen worked cases with their exact answers. Foods are
 * everyday dishes: no shop, brand or mascot is named. Times are whole seconds since
 * 1970.
 *
 * DistrictJournalPresenter.kt words it for the screen. DistrictStationPassportJournalEngineTest
 * reads the Swift files and holds this one to them, so change the two together.
 */

/**
 * A region of the passport, by the code its IDs start with. The last three are
 * reserved: no map of theirs is open yet.
 */
internal enum class PassportRegionCode(val rawValue: String) {
    TAIWAN("tw"),
    HONG_KONG("hk"),
    KYUSHU("jp-kyushu"),
    KANSAI("jp-kansai"),
    ROVANIEMI("fi-rovaniemi"),
    TOKYO("jp-tokyo"),
    NAGOYA("jp-nagoya"),
    HOKKAIDO("jp-hokkaido"),
    ;

    companion object {
        /** The regions players can reach. A screen asks for these. */
        val activeLaunchRegions: Set<PassportRegionCode> = setOf(TAIWAN, HONG_KONG, KYUSHU, KANSAI, ROVANIEMI)
    }
}

/**
 * Whether a page can still be collected. An entry is never deleted and its ID never
 * given to another: one that goes away is [RETIRED].
 */
internal enum class PassportEntryLifecycle(val rawValue: String) {
    ACTIVE("active"),

    /** Shown for good to whoever has it, and counted for nobody. */
    RETIRED("retired"),
}

/** How far a station's page is open; compared in this order. */
internal enum class PassportUnlockStage(val rawValue: Int) {
    LOCKED(0),

    /** The player's trains served the station (decision 348's stamp). */
    OPENED_BY_SERVICE(1),

    /** The player rode there: the local-food page is open. */
    FOOD_BY_RIDE(2),

    /**
     * The player walked to the stamp desk inside: the stamp is in colour. Only where
     * the station has an indoor walk.
     */
    COLOR_BY_WALK(3),
}

/** A local dish, by its everyday name. One that several stations share is collected once. */
internal data class PassportFoodItemSpec(
    /** `<region>:food:<slug>`, or `shared:food:<slug>`; never changed. */
    val id: String,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
    val textZH: String,
    val textEN: String,
    val textJA: String,
)

/** A station's page. */
internal data class PassportStationEntrySpec(
    /** `<region>:station:<slug>`; never changed and never used again. */
    val id: String,
    /** The place, as an iOS stamp has it (`RealRailways.stationKey`). */
    val stationKey: String,
    val region: PassportRegionCode,
    /** `<region>:line:<slug>`: the one line badge it counts for. */
    val lineGroupID: String,
    val hasIndoorWalk: Boolean,
    val foodItemID: String,
    val lifecycle: PassportEntryLifecycle,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
    /** What a page not open yet says of the station. */
    val hintZH: String,
    val hintEN: String,
    val hintJA: String,
)

/** One of the worked cases both platforms answer. */
internal data class PassportStandardCase(
    val id: String,
    /** The passports to merge, before the events. */
    val payloads: List<List<PassportJournalRecord>> = listOf(emptyList()),
    val events: List<Event> = emptyList(),
    val activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
    /** Whether it asks the real catalogue, or the five made-up stations. */
    val usesCatalogue: Boolean = false,
    /** The answer, to the letter, and its FNV-1a. */
    val expected: String,
    val digest: ULong,
) {
    sealed interface Event {
        data class Service(val region: PassportRegionCode, val stationKey: String, val atEpochSec: Long) : Event
        data class Ride(val entryID: String, val leg: RideLegQualification, val atEpochSec: Long) : Event
        data class Walk(val entryID: String, val atEpochSec: Long) : Event
    }
}

internal object DistrictStationPassportJournalSpec {
    /** The version of [PassportJournalSavePayload] this build writes. */
    const val CURRENT_SCHEMA_VERSION: Long = 1

    /** A ride counts from this far, or from this long. Either will do. */
    const val MINIMUM_RIDE_DISTANCE_M: Long = 200
    const val MINIMUM_RIDE_ELAPSED_SEC: Long = 10

    /** FNV-1a, 64 bits. */
    const val FNV_OFFSET_BASIS: ULong = 0xcbf29ce484222325uL
    const val FNV_PRIME: ULong = 0x100000001b3uL

    fun fnv1a64(text: String): ULong =
        text.toByteArray().fold(FNV_OFFSET_BASIS) { hash, byte -> (hash xor byte.toUByte().toULong()) * FNV_PRIME }

    /** In the passport's order. New entries go at the end of their region's. */
    val foods: List<PassportFoodItemSpec> = listOf(
        PassportFoodItemSpec(
            id = "tw:food:rice-sheet-soup", titleZH = "鼎邊趖", titleEN = "Rice Sheet Soup", titleJA = "鼎辺趖（ディンビエンツォ）",
            textZH = "米漿沿著熱鍋邊烘成薄片，再煮進海鮮清湯。",
            textEN = "Rice batter set in thin sheets on the side of a hot pot, then simmered in a light seafood soup.",
            textJA = "米の生地を熱い鍋の縁で薄く固め、海鮮のスープで煮た港町の一杯です。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:beef-noodle-soup", titleZH = "牛肉麵", titleEN = "Beef Noodle Soup", titleJA = "牛肉麺",
            textZH = "燉得軟嫩的牛肉，配上濃郁的湯頭與麵條。",
            textEN = "Tender stewed beef with noodles in a rich broth.",
            textJA = "やわらかく煮込んだ牛肉と麺を、濃いめのスープで味わいます。",
        ),
        PassportFoodItemSpec(
            id = "shared:food:tea-egg", titleZH = "茶葉蛋", titleEN = "Tea Egg", titleJA = "茶葉蛋（茶たまご）",
            textZH = "水煮蛋敲出裂紋，在茶葉與香料裡慢慢滷入味。",
            textEN = "A boiled egg with a cracked shell, slowly steeped in tea and spices.",
            textJA = "ゆで卵の殻にひびを入れ、茶葉と香辛料でじっくり煮込みます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:braised-dried-tofu", titleZH = "滷豆干", titleEN = "Braised Dried Tofu", titleJA = "豆干の煮込み",
            textZH = "壓得緊實的豆干，滷到鹹香入味。",
            textEN = "Firm pressed tofu, braised until savoury all the way through.",
            textJA = "固く締めた豆腐を、中まで味がしみるように煮込みます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:pork-ball-soup", titleZH = "貢丸湯", titleEN = "Pork Ball Soup", titleJA = "豚肉団子のスープ",
            textZH = "豬肉捶打成彈牙的丸子，煮一碗清湯。",
            textEN = "Springy balls of pounded pork in a clear soup.",
            textJA = "豚肉をたたいて弾力を出した団子を、澄んだスープで煮ます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:fish-ball-soup", titleZH = "魚丸湯", titleEN = "Fish Ball Soup", titleJA = "魚団子のスープ",
            textZH = "魚漿裹著肉餡，在熱湯裡浮起來就熟了。",
            textEN = "Fish paste wrapped round a pork filling, ready when it floats in the hot soup.",
            textJA = "魚のすり身で肉あんを包み、熱いスープに浮いてきたら食べごろです。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:oyster-omelette", titleZH = "蚵仔煎", titleEN = "Oyster Omelette", titleJA = "牡蠣オムレツ",
            textZH = "鮮蚵、雞蛋與青菜下鍋煎，淋上甜鹹的醬汁。",
            textEN = "Oysters, egg and greens fried together under a sweet and savoury sauce.",
            textJA = "牡蠣と卵と青菜を焼き、甘辛いたれをかけます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:braised-pork-rice", titleZH = "滷肉飯", titleEN = "Braised Pork Rice", titleJA = "ルーローハン",
            textZH = "切碎的五花肉滷得油亮，連滷汁一起淋在白飯上。",
            textEN = "Chopped pork belly braised until glossy, spooned over rice with its sauce.",
            textJA = "刻んだ豚ばら肉をつやよく煮込み、煮汁ごと白いご飯にかけます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:taro-balls", titleZH = "芋圓", titleEN = "Taro Balls", titleJA = "タロイモ団子",
            textZH = "芋頭揉成的小圓子，配甜湯或碎冰都好吃。",
            textEN = "Chewy little balls of taro, good in sweet soup or over crushed ice.",
            textJA = "タロイモを練った小さな団子を、甘いスープやかき氷と合わせます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:sun-cake", titleZH = "太陽餅", titleEN = "Sun Cake", titleJA = "太陽餅",
            textZH = "層層酥皮包著麥芽糖餡，輕輕一咬就掉屑。",
            textEN = "Flaky layers of pastry round a malt sugar filling.",
            textJA = "幾重ものパイ生地で麦芽糖のあんを包んだ焼き菓子です。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:ba-wan", titleZH = "肉圓", titleEN = "Ba-wan Meatball", titleJA = "バーワン",
            textZH = "半透明的外皮包著肉餡，淋上醬汁趁熱吃。",
            textEN = "A translucent, chewy skin round a pork filling, served hot with sauce.",
            textJA = "半透明のもちもちした皮で肉あんを包み、たれをかけて熱いうちに食べます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:turkey-rice", titleZH = "雞肉飯", titleEN = "Turkey Rice", titleJA = "七面鳥ご飯",
            textZH = "火雞肉鋪在白飯上，拌一匙油蔥與雞汁。",
            textEN = "Turkey over rice with a spoonful of fried shallots and drippings.",
            textJA = "七面鳥の肉をご飯にのせ、揚げねぎと肉汁を合わせます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:railway-bento", titleZH = "鐵路便當", titleEN = "Railway Bento", titleJA = "鉄道弁当",
            textZH = "一塊排骨、滷蛋和幾樣配菜，裝成一盒帶上車。",
            textEN = "A pork chop, a braised egg and a few side dishes, packed to eat on board.",
            textJA = "骨付き豚肉に煮卵と数品のおかずを詰め、車内で味わいます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:danzai-noodles", titleZH = "擔仔麵", titleEN = "Danzai Noodles", titleJA = "担仔麺",
            textZH = "小小一碗麵，蝦湯鮮甜，放上肉燥和一尾蝦。",
            textEN = "A small bowl of noodles in shrimp broth, topped with minced pork and a shrimp.",
            textJA = "小ぶりの器に海老だしの麺を盛り、肉そぼろと海老をのせます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:sesame-flatbread", titleZH = "燒餅", titleEN = "Sesame Flatbread", titleJA = "焼餅（シャオビン）",
            textZH = "撒滿芝麻的麵餅烤得酥香，早餐最對味。",
            textEN = "Bread layered and baked crisp under a coat of sesame, best at breakfast.",
            textJA = "ごまをまぶして香ばしく焼いた、朝食の定番です。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:duck-rice", titleZH = "鴨肉飯", titleEN = "Duck Rice", titleJA = "鴨肉ご飯",
            textZH = "切片鴨肉鋪在白飯上，淋一匙鹹香的滷汁。",
            textEN = "Sliced duck over rice with a spoonful of savoury sauce.",
            textJA = "薄切りの鴨肉をご飯にのせ、香ばしいたれをかけます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:papaya-milk", titleZH = "木瓜牛奶", titleEN = "Papaya Milk", titleJA = "パパイヤミルク",
            textZH = "熟木瓜和牛奶一起打勻，夜市裡消暑的一杯。",
            textEN = "Ripe papaya blended with milk, a cooling drink at the night market.",
            textJA = "熟したパパイヤと牛乳を合わせた、夜市の涼しい一杯です。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:scallion-pancake", titleZH = "蔥油餅", titleEN = "Scallion Pancake", titleJA = "葱油餅",
            textZH = "麵皮裡揉進滿滿青蔥，煎到兩面金黃。",
            textEN = "Dough folded with plenty of scallion and fried golden on both sides.",
            textJA = "青ねぎをたっぷり折り込み、両面をきつね色に焼きます。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:wonton-soup", titleZH = "扁食湯", titleEN = "Wonton Soup", titleJA = "ワンタンスープ",
            textZH = "薄皮包著飽滿的肉餡，撒上芹菜和油蔥。",
            textEN = "Thin wrappers round a plump pork filling, with celery and fried shallots.",
            textJA = "薄い皮で肉あんを包み、セロリと揚げねぎを散らします。",
        ),
        PassportFoodItemSpec(
            id = "tw:food:rice-drop-noodles", titleZH = "米苔目", titleEN = "Rice Drop Noodles", titleJA = "米苔目（ビータイバッ）",
            textZH = "滑溜的米製短麵條，湯裡撒上一把柴魚片。",
            textEN = "Smooth short noodles made of rice, in soup under a handful of bonito flakes.",
            textJA = "米で作ったなめらかな短い麺に、かつお節をたっぷりのせます。",
        ),
        PassportFoodItemSpec(
            id = "hk:food:milk-tea", titleZH = "港式奶茶", titleEN = "Hong Kong Milk Tea", titleJA = "香港式ミルクティー",
            textZH = "濃濃的紅茶反覆沖過濾袋，再兌入淡奶。",
            textEN = "Strong black tea poured again and again through a cloth filter, then mixed with evaporated milk.",
            textJA = "濃い紅茶を布のフィルターで何度もこし、無糖練乳を合わせます。",
        ),
        PassportFoodItemSpec(
            id = "hk:food:wonton-noodles", titleZH = "雲吞麵", titleEN = "Wonton Noodles", titleJA = "ワンタン麺",
            textZH = "鮮蝦雲吞配上爽口的細蛋麵。",
            textEN = "Shrimp wontons with thin, springy egg noodles.",
            textJA = "海老ワンタンに、歯ごたえのよい細い卵麺を合わせます。",
        ),
        PassportFoodItemSpec(
            id = "hk:food:curry-fish-balls", titleZH = "咖哩魚蛋", titleEN = "Curry Fish Balls", titleJA = "カレー魚団子",
            textZH = "魚蛋在咖哩汁裡煮到入味，串起來邊走邊吃。",
            textEN = "Fish balls simmered in curry sauce and eaten off a skewer.",
            textJA = "魚団子をカレーソースで煮込み、串に刺して食べ歩きます。",
        ),
        PassportFoodItemSpec(
            id = "hk:food:roast-pigeon", titleZH = "燒乳鴿", titleEN = "Roast Pigeon", titleJA = "鳩のロースト",
            textZH = "外皮烤得香脆，裡面仍然多汁。",
            textEN = "Crisp skin outside, still juicy within.",
            textJA = "皮はぱりっと、中はしっとりと焼き上げます。",
        ),
        PassportFoodItemSpec(
            id = "hk:food:tofu-pudding", titleZH = "豆腐花", titleEN = "Tofu Pudding", titleJA = "豆腐花",
            textZH = "剛做好的嫩豆腐，淋上糖水或撒上黃糖。",
            textEN = "Freshly set silken tofu with syrup or brown sugar.",
            textJA = "できたてのやわらかな豆腐に、シロップや赤砂糖をかけます。",
        ),
        PassportFoodItemSpec(
            id = "jp-tokyo:food:monjayaki", titleZH = "文字燒", titleEN = "Monjayaki", titleJA = "もんじゃ焼き",
            textZH = "稀稀的麵糊在鐵板上煎開，用小鏟子刮著吃。",
            textEN = "A thin batter spread over a hot griddle and eaten with a tiny spatula.",
            textJA = "ゆるい生地を鉄板に広げ、小さなへらで食べます。",
        ),
        PassportFoodItemSpec(
            id = "jp-hokkaido:food:miso-ramen", titleZH = "味噌拉麵", titleEN = "Miso Ramen", titleJA = "味噌ラーメン",
            textZH = "味噌湯底濃厚暖胃，適合下雪的日子。",
            textEN = "A hearty miso broth for a snowy day.",
            textJA = "濃厚な味噌スープが、雪の日にうれしい一杯です。",
        ),
    )

    /**
     * In the passport's order: 20 stations of Taiwan, 6 of Hong Kong, and two of
     * regions that are not open.
     */
    val stations: List<PassportStationEntrySpec> = listOf(
        PassportStationEntrySpec(
            id = "tw:station:keelung", stationKey = "基隆", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:rice-sheet-soup", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "基隆", titleEN = "Keelung", titleJA = "基隆",
            hintZH = "縱貫線的北端，出站就是港口。",
            hintEN = "The north end of the West Coast line, right by the harbour.",
            hintJA = "縦貫線の北の端。駅を出ると港が広がります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:taipei", stationKey = "台北", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:beef-noodle-soup", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "台北", titleEN = "Taipei", titleJA = "台北",
            hintZH = "高鐵、台鐵與捷運交會的首都大站。",
            hintEN = "The capital's great station, where high-speed, main line and metro trains meet.",
            hintJA = "高鉄、台鉄、MRTが集まる首都の大きな駅です。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:banqiao", stationKey = "板橋", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "shared:food:tea-egg", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "板橋", titleEN = "Banqiao", titleJA = "板橋",
            hintZH = "從台北往西南，過了河的轉乘大站。",
            hintEN = "A large interchange across the river, south-west of Taipei.",
            hintJA = "台北から南西へ、川を渡った先の乗り換え駅です。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:taoyuan", stationKey = "桃園", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:braised-dried-tofu", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "桃園", titleEN = "Taoyuan", titleJA = "桃園",
            hintZH = "國際機場所在的城市，縱貫線會經過這裡。",
            hintEN = "The city of the international airport, on the West Coast line.",
            hintJA = "国際空港のある街。縦貫線が通ります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:hsinchu", stationKey = "新竹", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:pork-ball-soup", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "新竹", titleEN = "Hsinchu", titleJA = "新竹",
            hintZH = "風很大的城市，有一座百年老站房。",
            hintEN = "A windy city with a station building more than a century old.",
            hintJA = "風の強い街に、百年を超える駅舎があります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:tamsui", stationKey = "淡水", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:tamsui",
            hasIndoorWalk = false, foodItemID = "tw:food:fish-ball-soup", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "淡水", titleEN = "Tamsui", titleJA = "淡水",
            hintZH = "捷運紅線的北端，河口看得到夕陽。",
            hintEN = "The north end of the metro's Red Line, with sunsets over the river mouth.",
            hintJA = "MRTレッドラインの北の端。河口に夕日が沈みます。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:shilin", stationKey = "士林", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:tamsui",
            hasIndoorWalk = false, foodItemID = "tw:food:oyster-omelette", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "士林", titleEN = "Shilin", titleJA = "士林",
            hintZH = "捷運紅線上，靠近熱鬧的夜市。",
            hintEN = "On the metro's Red Line, close to a lively night market.",
            hintJA = "MRTレッドラインの、にぎやかな夜市に近い駅です。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:minquan-west-road", stationKey = "民權西路", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:tamsui",
            hasIndoorWalk = true, foodItemID = "tw:food:braised-pork-rice", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "民權西路", titleEN = "Minquan W. Rd.", titleJA = "民権西路",
            hintZH = "捷運紅線與橘線在地下交會，站內可以散步。",
            hintEN = "The metro's Red and Orange lines meet underground here, and you can walk inside.",
            hintJA = "MRTのレッドラインとオレンジラインが地下で交わり、駅の中を歩けます。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:ruifang", stationKey = "瑞芳", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:east-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:taro-balls", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "瑞芳", titleEN = "Ruifang", titleJA = "瑞芳",
            hintZH = "往山城與平溪線，都在這裡轉車。",
            hintEN = "Change here for the hill towns and the Pingxi line.",
            hintJA = "山あいの町や平渓線へは、ここで乗り換えます。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:taichung", stationKey = "台中", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:high-speed",
            hasIndoorWalk = false, foodItemID = "tw:food:sun-cake", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "台中", titleEN = "Taichung", titleJA = "台中",
            hintZH = "中部最大的城市，高鐵在這裡停靠。",
            hintEN = "The largest city of central Taiwan, served by high-speed trains.",
            hintJA = "中部でいちばん大きな街。高鉄が停まります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:changhua", stationKey = "彰化", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:ba-wan", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "彰化", titleEN = "Changhua", titleJA = "彰化",
            hintZH = "山線與海線的會合點，附近有扇形車庫。",
            hintEN = "The Mountain and Coast lines join here, near a historic roundhouse.",
            hintJA = "山線と海線が合流する駅。近くに扇形車庫があります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:chiayi", stationKey = "嘉義", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:turkey-rice", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "嘉義", titleEN = "Chiayi", titleJA = "嘉義",
            hintZH = "北回歸線旁的城市，森林鐵路從這裡上山。",
            hintEN = "A city by the Tropic of Cancer, where the forest railway starts its climb.",
            hintJA = "北回帰線のそばの街。森林鉄道はここから山へ登ります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:fenqihu", stationKey = "奮起湖", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:alishan-forest",
            hasIndoorWalk = false, foodItemID = "tw:food:railway-bento", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "奮起湖", titleEN = "Fenqihu", titleJA = "奮起湖",
            hintZH = "森林鐵路的半山腰，常有雲霧。",
            hintEN = "Halfway up the forest railway, often in the mist.",
            hintJA = "森林鉄道の中腹にある、霧の多い駅です。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:tainan", stationKey = "台南", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:danzai-noodles", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "台南", titleEN = "Tainan", titleJA = "台南",
            hintZH = "南部的古都，巷子裡有許多老廟。",
            hintEN = "The old capital in the south, with temples down its lanes.",
            hintJA = "南部の古都。路地に古い廟がたくさんあります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:zuoying", stationKey = "左營", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:high-speed",
            hasIndoorWalk = false, foodItemID = "tw:food:sesame-flatbread", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "左營", titleEN = "Zuoying", titleJA = "左営",
            hintZH = "高鐵的南端終點，離蓮池潭不遠。",
            hintEN = "The south end of the high-speed line, not far from Lotus Pond.",
            hintJA = "高鉄の南の終点。蓮池潭の近くです。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:kaohsiung", stationKey = "高雄", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:west-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:duck-rice", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "高雄", titleEN = "Kaohsiung", titleJA = "高雄",
            hintZH = "南部的港都，縱貫線在這裡接上屏東線。",
            hintEN = "The southern port city, where the West Coast line meets the Pingtung line.",
            hintJA = "南部の港町。縦貫線と屏東線がつながります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:formosa-boulevard", stationKey = "美麗島", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:kaohsiung-metro",
            hasIndoorWalk = false, foodItemID = "tw:food:papaya-milk", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "美麗島", titleEN = "Formosa Boulevard", titleJA = "美麗島",
            hintZH = "高雄捷運兩線交會，抬頭有彩色玻璃穹頂。",
            hintEN = "Kaohsiung's two metro lines cross here, under a dome of coloured glass.",
            hintJA = "高雄MRTの2路線が交わる駅。頭上に色ガラスのドームがあります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:yilan", stationKey = "宜蘭", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:east-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:scallion-pancake", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "宜蘭", titleEN = "Yilan", titleJA = "宜蘭",
            hintZH = "沿著海岸往南，來到蘭陽平原。",
            hintEN = "South along the coast, on the Lanyang Plain.",
            hintJA = "海岸に沿って南へ、蘭陽平野の街です。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:hualien", stationKey = "花蓮", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:east-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:wonton-soup", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "花蓮", titleEN = "Hualien", titleJA = "花蓮",
            hintZH = "東部的大站，山和海都在旁邊。",
            hintEN = "The east coast's great station, between the mountains and the sea.",
            hintJA = "東部の大きな駅。山と海のあいだにあります。",
        ),
        PassportStationEntrySpec(
            id = "tw:station:taitung", stationKey = "台東", region = PassportRegionCode.TAIWAN, lineGroupID = "tw:line:east-coast",
            hasIndoorWalk = false, foodItemID = "tw:food:rice-drop-noodles", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "台東", titleEN = "Taitung", titleJA = "台東",
            hintZH = "東部幹線的南端，南迴線從這裡接上。",
            hintEN = "The south end of the East Coast line, where the South Link begins.",
            hintJA = "東部幹線の南の端。南廻線とつながります。",
        ),
        PassportStationEntrySpec(
            id = "hk:station:central", stationKey = "中環", region = PassportRegionCode.HONG_KONG, lineGroupID = "hk:line:tsuen-wan",
            hasIndoorWalk = false, foodItemID = "hk:food:milk-tea", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "中環", titleEN = "Central", titleJA = "中環",
            hintZH = "荃灣線的南端，在香港島的商業中心。",
            hintEN = "The south end of the Tsuen Wan line, in Hong Kong Island's business district.",
            hintJA = "荃湾線の南の端。香港島のビジネス街にあります。",
        ),
        PassportStationEntrySpec(
            id = "hk:station:tsim-sha-tsui", stationKey = "尖沙咀", region = PassportRegionCode.HONG_KONG, lineGroupID = "hk:line:tsuen-wan",
            hasIndoorWalk = false, foodItemID = "hk:food:wonton-noodles", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "尖沙咀", titleEN = "Tsim Sha Tsui", titleJA = "尖沙咀",
            hintZH = "九龍半島的南端，隔海看得到香港島。",
            hintEN = "The tip of the Kowloon peninsula, facing Hong Kong Island.",
            hintJA = "九龍半島の南の端。海の向こうに香港島が見えます。",
        ),
        PassportStationEntrySpec(
            id = "hk:station:mong-kok", stationKey = "旺角", region = PassportRegionCode.HONG_KONG, lineGroupID = "hk:line:tsuen-wan",
            hasIndoorWalk = false, foodItemID = "hk:food:curry-fish-balls", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "旺角", titleEN = "Mong Kok", titleJA = "旺角",
            hintZH = "九龍的熱鬧街區，可以轉乘觀塘線。",
            hintEN = "A busy Kowloon district, with a change to the Kwun Tong line.",
            hintJA = "九龍のにぎやかな街。観塘線に乗り換えられます。",
        ),
        PassportStationEntrySpec(
            id = "hk:station:tsuen-wan", stationKey = "荃灣", region = PassportRegionCode.HONG_KONG, lineGroupID = "hk:line:tsuen-wan",
            hasIndoorWalk = false, foodItemID = "shared:food:tea-egg", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "荃灣", titleEN = "Tsuen Wan", titleJA = "荃湾",
            hintZH = "荃灣線的另一端，在新界的西邊。",
            hintEN = "The other end of the Tsuen Wan line, in the west of the New Territories.",
            hintJA = "荃湾線のもう一方の端。新界の西にあります。",
        ),
        PassportStationEntrySpec(
            id = "hk:station:sha-tin", stationKey = "沙田", region = PassportRegionCode.HONG_KONG, lineGroupID = "hk:line:east-rail",
            hasIndoorWalk = false, foodItemID = "hk:food:roast-pigeon", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "沙田", titleEN = "Sha Tin", titleJA = "沙田",
            hintZH = "東鐵線上，城門河邊的新市鎮。",
            hintEN = "A new town by the Shing Mun River, on the East Rail line.",
            hintJA = "東鉄線の、城門河のほとりのニュータウンです。",
        ),
        PassportStationEntrySpec(
            id = "hk:station:tai-po-market", stationKey = "大埔墟", region = PassportRegionCode.HONG_KONG, lineGroupID = "hk:line:east-rail",
            hasIndoorWalk = false, foodItemID = "hk:food:tofu-pudding", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "大埔墟", titleEN = "Tai Po Market", titleJA = "大埔墟",
            hintZH = "沿東鐵線往北，過了沙田的老墟市。",
            hintEN = "An old market town on the East Rail line, north of Sha Tin.",
            hintJA = "東鉄線を北へ、沙田の先にある古い市場町です。",
        ),
        PassportStationEntrySpec(
            id = "jp-tokyo:station:tokyo", stationKey = "東京", region = PassportRegionCode.TOKYO, lineGroupID = "jp-tokyo:line:tokaido",
            hasIndoorWalk = false, foodItemID = "jp-tokyo:food:monjayaki", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "東京", titleEN = "Tokyo", titleJA = "東京",
            hintZH = "紅磚站房聞名的首都大站。",
            hintEN = "The capital's great station, known for its red-brick building.",
            hintJA = "赤れんがの駅舎で知られる首都の駅です。",
        ),
        PassportStationEntrySpec(
            id = "jp-hokkaido:station:sapporo", stationKey = "札幌", region = PassportRegionCode.HOKKAIDO, lineGroupID = "jp-hokkaido:line:hakodate",
            hasIndoorWalk = false, foodItemID = "jp-hokkaido:food:miso-ramen", lifecycle = PassportEntryLifecycle.ACTIVE,
            titleZH = "札幌", titleEN = "Sapporo", titleJA = "札幌",
            hintZH = "北國的大城，冬天的街道積滿了雪。",
            hintEN = "The great city of the north, deep in snow all winter.",
            hintJA = "冬は雪に包まれる、北の大きな街です。",
        ),
    )

    /**
     * The made-up stations of the cases: a line of two with a retired third, one of
     * another city that shares a food, and one of a region that is not open.
     */
    val caseStations: List<PassportStationEntrySpec> = listOf(
        caseStation("tw:station:case-a", PassportRegionCode.TAIWAN, line = "tw:line:case-1", food = "shared:food:case-egg"),
        caseStation("tw:station:case-b", PassportRegionCode.TAIWAN, line = "tw:line:case-1", indoor = true, food = "tw:food:case-noodle"),
        caseStation("tw:station:case-r", PassportRegionCode.TAIWAN, line = "tw:line:case-1", food = "tw:food:case-cake",
            lifecycle = PassportEntryLifecycle.RETIRED),
        caseStation("hk:station:case-h", PassportRegionCode.HONG_KONG, line = "hk:line:case-2", food = "shared:food:case-egg"),
        caseStation("jp-tokyo:station:case-t", PassportRegionCode.TOKYO, line = "jp-tokyo:line:case-3", food = "jp-tokyo:food:case-rice"),
    )

    private fun caseStation(
        id: String, region: PassportRegionCode, line: String, indoor: Boolean = false, food: String,
        lifecycle: PassportEntryLifecycle = PassportEntryLifecycle.ACTIVE,
    ) = PassportStationEntrySpec(
        id = id, stationKey = id, region = region, lineGroupID = line, hasIndoorWalk = indoor, foodItemID = food,
        lifecycle = lifecycle, titleZH = id, titleEN = id, titleJA = id, hintZH = id, hintEN = id, hintJA = id,
    )

    private const val A = "tw:station:case-a"
    private const val B = "tw:station:case-b"
    private const val R = "tw:station:case-r"
    private const val H = "hk:station:case-h"
    private const val T = "jp-tokyo:station:case-t"

    private fun leg(
        distanceM: Long, elapsedSec: Long, window: Boolean = true, previous: Boolean = true, continuous: Boolean = true, doors: Boolean = true,
    ) = RideLegQualification(window, previous, continuous, doors, distanceM, elapsedSec)

    private fun service(region: PassportRegionCode, key: String, at: Long) = PassportStandardCase.Event.Service(region, key, at)
    private fun ride(id: String, leg: RideLegQualification, at: Long) = PassportStandardCase.Event.Ride(id, leg, at)
    private fun walk(id: String, at: Long) = PassportStandardCase.Event.Walk(id, at)

    val cases: List<PassportStandardCase> = listOf(
        // Nothing collected.
        PassportStandardCase("C01", expected = "C01 v1{} shown=3 open=[] done=0/3 food=0/2[] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0xe46f2019e4a1bbe6uL),
        // Served, and no more.
        PassportStandardCase("C02", events = listOf(service(PassportRegionCode.TAIWAN, A, 100)), expected = "C02 v1{tw:station:case-a=100/-/-} shown=3 open=[tw:station:case-a=1/2] done=0/3 food=0/2[] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0x79e66c3a50bb15ccuL),
        // A ride of exactly 200 m.
        PassportStandardCase("C03", events = listOf(service(PassportRegionCode.TAIWAN, A, 100), ride(A, leg(200, 0), 200)), expected = "C03 v1{tw:station:case-a=100/200/-} shown=3 open=[tw:station:case-a=2/2+] done=1/3 food=1/2[shared:food:case-egg] lines=[tw:line:case-1=1/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0xfe3254600154d9eeuL),
        // A ride of exactly 10 s, to a station with no stamp yet.
        PassportStandardCase("C04", events = listOf(ride(A, leg(0, 10), 200)), expected = "C04 v1{tw:station:case-a=200/200/-} shown=3 open=[tw:station:case-a=2/2+] done=1/3 food=1/2[shared:food:case-egg] lines=[tw:line:case-1=1/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0x956fc0423b24dd64uL),
        // One metre and one second short.
        PassportStandardCase("C05", events = listOf(service(PassportRegionCode.TAIWAN, A, 100), ride(A, leg(199, 9), 200)), expected = "C05 v1{tw:station:case-a=100/-/-} shown=3 open=[tw:station:case-a=1/2] done=0/3 food=0/2[] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0x9dda209be9e5dfdduL),
        // Long enough, but each breaks one of the four conditions.
        PassportStandardCase("C06", events = listOf(
            ride(A, leg(5_000, 300, window = false), 200), ride(A, leg(5_000, 300, previous = false), 201),
            ride(B, leg(5_000, 300, continuous = false), 202), ride(H, leg(5_000, 300, doors = false), 203),
        ), expected = "C06 v1{} shown=3 open=[] done=0/3 food=0/2[] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0xbbdf2f8910b7697fuL),
        // No indoor walk: 2/2 is all there is, and a walk adds nothing.
        PassportStandardCase("C07", events = listOf(ride(A, leg(900, 70), 200), walk(A, 300)), expected = "C07 v1{tw:station:case-a=200/200/-} shown=3 open=[tw:station:case-a=2/2+] done=1/3 food=1/2[shared:food:case-egg] lines=[tw:line:case-1=1/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0x3e1accdba6c050buL),
        // An indoor walk: 2/3 after the ride.
        PassportStandardCase("C08", events = listOf(ride(B, leg(900, 70), 200)), expected = "C08 v1{tw:station:case-b=200/200/-} shown=3 open=[tw:station:case-b=2/3] done=0/3 food=1/2[tw:food:case-noodle] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0x2e30f506fccf73euL),
        // The walk came before the ride: it is kept, and the ride makes it 3/3.
        PassportStandardCase("C09", events = listOf(walk(B, 150), ride(B, leg(900, 70), 200)), expected = "C09 v1{tw:station:case-b=150/200/150} shown=3 open=[tw:station:case-b=3/3+] done=1/3 food=1/2[tw:food:case-noodle] lines=[tw:line:case-1=1/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0x819c66064471ee4uL),
        // Retired: whoever has it keeps it, and it counts for nothing.
        PassportStandardCase("C10", payloads = listOf(listOf(PassportJournalRecord(R, 50, 60, null))),
            events = listOf(ride(R, leg(900, 70), 10)), expected = "C10 v1{tw:station:case-r=50/60/-} shown=4 open=[tw:station:case-r=2/2+~] done=0/3 food=0/2[tw:food:case-cake] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0xe6dbd85f71e8f5bfuL),
        // Retired: nobody else can start it, or sees it.
        PassportStandardCase("C11", events = listOf(service(PassportRegionCode.TAIWAN, R, 100), ride(R, leg(900, 70), 200), walk(R, 300)), expected = "C11 v1{} shown=3 open=[] done=0/3 food=0/2[] lines=[tw:line:case-1=0/2 hk:line:case-2=0/1] merge=true,true,true", digest = 0xc86bf676b146e397uL),
        // One food of two cities is one food.
        PassportStandardCase("C12", events = listOf(ride(A, leg(900, 70), 200), ride(H, leg(900, 70), 300)), expected = "C12 v1{hk:station:case-h=300/300/-;tw:station:case-a=200/200/-} shown=3 open=[tw:station:case-a=2/2+ hk:station:case-h=2/2+] done=2/3 food=1/2[shared:food:case-egg] lines=[tw:line:case-1=1/2 hk:line:case-2=1/1+] merge=true,true,true", digest = 0x303d2111d743714uL),
        // The real catalogue: a region that is not open shows nothing, even where the
        // file has a record of it.
        PassportStandardCase("C13", payloads = listOf(listOf(PassportJournalRecord("jp-tokyo:station:tokyo", 10, 20, null))), events = listOf(
            service(PassportRegionCode.TOKYO, "東京", 5), service(PassportRegionCode.HOKKAIDO, "札幌", 5),
            ride("jp-hokkaido:station:sapporo", leg(900, 70), 6),
            service(PassportRegionCode.TAIWAN, "台北", 100), ride("hk:station:tsuen-wan", leg(900, 70), 300),
        ), usesCatalogue = true, expected = "C13 v1{hk:station:tsuen-wan=300/300/-;jp-tokyo:station:tokyo=10/20/-;tw:station:taipei=100/-/-} shown=26 open=[tw:station:taipei=1/2 hk:station:tsuen-wan=2/2+] done=1/26 food=1/25[shared:food:tea-egg] lines=[tw:line:west-coast=0/9 tw:line:tamsui=0/3 tw:line:east-coast=0/4 tw:line:high-speed=0/2 tw:line:alishan-forest=0/1 tw:line:kaohsiung-metro=0/1 hk:line:tsuen-wan=1/4 hk:line:east-rail=0/2] merge=true,true,true", digest = 0x382ced12d56404c2uL),
        // The same made-up region once it is open.
        PassportStandardCase("C14", events = listOf(service(PassportRegionCode.TOKYO, T, 5), ride(T, leg(900, 70), 6)),
            activeRegions = setOf(PassportRegionCode.TOKYO), expected = "C14 v1{jp-tokyo:station:case-t=5/6/-} shown=1 open=[jp-tokyo:station:case-t=2/2+] done=1/1 food=1/1[jp-tokyo:food:case-rice] lines=[jp-tokyo:line:case-3=1/1+] merge=true,true,true", digest = 0x5d983deea3f35118uL),
        // Three passports, one page twice in one of them: the earliest of each time,
        // in any order.
        PassportStandardCase("C15", payloads = listOf(
            listOf(PassportJournalRecord(B, 300, null, 90), PassportJournalRecord(A, 40, null, null)),
            listOf(PassportJournalRecord(A, 50, 45, null), PassportJournalRecord(H, 7, null, null), PassportJournalRecord(A, 30, null, null)),
            listOf(PassportJournalRecord(B, 200, 250, 95)),
        ), expected = "C15 v1{hk:station:case-h=7/-/-;tw:station:case-a=30/45/-;tw:station:case-b=200/250/90} shown=3 open=[tw:station:case-a=2/2+ tw:station:case-b=3/3+ hk:station:case-h=1/2] done=2/3 food=2/2[shared:food:case-egg tw:food:case-noodle] lines=[tw:line:case-1=2/2+ hk:line:case-2=0/1] merge=true,true,true", digest = 0x4407aae709f8dd00uL),
        // The whole line: its badge. Doing it all again changes no time.
        PassportStandardCase("C16", events = listOf(
            service(PassportRegionCode.TAIWAN, A, 100), ride(A, leg(900, 70), 200), ride(B, leg(900, 70), 210), walk(B, 220),
            service(PassportRegionCode.TAIWAN, A, 900), ride(A, leg(900, 70), 901), ride(B, leg(900, 70), 902), walk(B, 903),
        ), expected = "C16 v1{tw:station:case-a=100/200/-;tw:station:case-b=210/210/220} shown=3 open=[tw:station:case-a=2/2+ tw:station:case-b=3/3+] done=2/3 food=2/2[shared:food:case-egg tw:food:case-noodle] lines=[tw:line:case-1=2/2+ hk:line:case-2=0/1] merge=true,true,true", digest = 0xfa01db5c10c2ab1auL),
    )
}
