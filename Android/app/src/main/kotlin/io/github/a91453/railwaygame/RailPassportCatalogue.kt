package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.PhotoLensPreset as Lens
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine.Mode as Vantage
import io.github.a91453.railwaygame.PostcardTimeOfDay as Hour
import io.github.a91453.railwaygame.StationPassportFrame as Frame
import io.github.a91453.railwaygame.StationPassportRegion as Region

/*
 * Decision 2320: the railway passport's 49 postcards and 15 city stamps in the game's three
 * languages, entry by entry the same as iOS's decision 2318
 * (`Sources/GamePresentation/PostcardCatalogue.swift` and `RailPassportStampCatalogue.swift`).
 * The rules are in RailPassportEngine.kt. Data on values alone; no screen reads it yet. Change
 * iOS first: the tests hold every entry to its tables.
 */

/** A line of the passport in the game's three languages. */
internal data class RailPassportText(val english: String, val chinese: String, val japanese: String) {
    fun text(language: DisplayLanguage): String = language.pick(english, chinese, japanese)
}

/** When a postcard looks its best. Advice alone: a picture taken at another hour counts too. */
internal enum class PostcardTimeOfDay(
    val rawValue: String,
    /** The photo mode's light for it. */
    val lighting: PhotoLightingOverride,
) {
    MORNING("morning", PhotoLightingOverride.DAWN),
    DAY("day", PhotoLightingOverride.NOON),
    DUSK("dusk", PhotoLightingOverride.DUSK),
    NIGHT("night", PhotoLightingOverride.NIGHT),

    /** Night in the rain, the lights mirrored on the wet ground. The rain is the weather's: no light brings it. */
    RAINY_NIGHT("rainyNight", PhotoLightingOverride.NIGHT),
}

/** A postcard the player can take: one landmark, with the lens, the hour and the exposure that suit it. */
internal data class PostcardSpot(
    /** The landmark's name in the 3D map, the postcard's own too: a landmark has one postcard. */
    val landmarkID: String,
    val region: Region,
    /** The city stamp it counts for ([RailPassportStamp.id]). */
    val stampID: String,
    /** Where it is best taken from. */
    val vantage: Vantage,
    val recommendedLens: Lens,
    val recommendedTimeOfDay: Hour,
    val recommendedEV: PhotoExposureBias,
    val title: RailPassportText,
    val tip: RailPassportText,
    /** Decision 2586: which passport volume this postcard belongs to (1 for the initial catalogue; 2+ for later volumes). */
    val volume: Int = PostcardCatalogue.DEFAULT_VOLUME,
) {
    val id: String get() = landmarkID
}

/**
 * A city's stamp in the passport: grey until passenger trains have called at enough stations of
 * the city and enough of its postcards are taken, then in colour.
 */
internal data class RailPassportStamp(
    val id: String,
    val region: Region,
    val frameShape: Frame,
    /** How many different stations of the city. */
    val requiredStationStops: Int,
    /** How many different postcards of the city; 0 for a city with none. */
    val requiredPostcards: Int,
    val name: RailPassportText,
    val unlockHint: RailPassportText,
    /** What the passport gains when it is unlocked. */
    val rewardText: RailPassportText,
    /** Decision 2586: which passport volume this stamp belongs to (1 for the initial 15 city stamps; 2+ for later volumes). */
    val volume: Int = RailPassportStampCatalogue.DEFAULT_VOLUME,
)

internal object PostcardCatalogue {
    /** Decision 2586: the first volume's number, and the default when none is named. */
    const val DEFAULT_VOLUME = 1
    val spots: List<PostcardSpot> = listOf(
        // Taiwan
        PostcardSpot(
            "taipei-101", Region.TAIWAN, "tw:city:north",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Bamboo-Stalk Tower of Xinyi", "信義區的竹節高塔", "信義地区の竹節タワー"),
            RailPassportText(
                "Free camera: back off about 1.8 km and use 50 mm for the whole tower",
                "自由鏡頭退到約 1.8 公里，用 50 mm 拍全塔",
                "自由カメラで約1.8km離れ、50mmで全体を",
            ),
        ),
        PostcardSpot(
            "tw-landmark-taipei-dome", Region.TAIWAN, "tw:city:north",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Taipei Dome", "臺北大巨蛋", "台北の大ドーム"),
            RailPassportText(
                "Not visible from the line. Free camera, about 250 m back, 24 mm",
                "鐵道看不到，自由鏡頭退到約 250 m 用 24 mm",
                "線路からは見えない。約250m離れて24mmで",
            ),
        ),
        PostcardSpot(
            "tw-miramar-wheel", Region.TAIWAN, "tw:city:north",
            Vantage.TRAIN_WINDOW, Lens.STREET, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("The Dazhi Ferris Wheel", "大直的摩天輪", "大直の観覧車"),
            RailPassportText(
                "Shoot south from the elevated Wenhu line; the mall hides the base",
                "文湖線高架車窗朝南拍，商場會擋輪底",
                "文湖線の高架から南へ。輪の下は商業施設で隠れる",
            ),
        ),
        PostcardSpot(
            "tw-landmark-taipei-performing-arts-center", Region.TAIWAN, "tw:city:north",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.MORNING, PhotoExposureBias.of(0),
            RailPassportText("Taipei Performing Arts Center", "臺北表演藝術中心", "台北パフォーミングアーツセンター"),
            RailPassportText(
                "Faces west from Jiantan's elevated platform; it is close, go wide",
                "劍潭站高架月台朝西正對，距離近用廣角",
                "剣潭駅の高架ホームから西へ。近いので広角で",
            ),
        ),
        PostcardSpot(
            "tw-guandu-bridge", Region.TAIWAN, "tw:city:north",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Guandu Bridge", "關渡大橋", "関渡大橋"),
            RailPassportText(
                "Look south-west from the riverside Tamsui line; winter sunsets behind it",
                "淡水線沿河段朝西南，冬天夕陽落在橋後",
                "淡水線の川沿いから南西へ。冬は夕日が橋の向こうに",
            ),
        ),
        PostcardSpot(
            "tw-station-tra-taichung", Region.TAIWAN, "tw:city:central",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.RAINY_NIGHT, PhotoExposureBias.of(-2),
            RailPassportText("Taichung Station", "臺中車站", "台中駅"),
            RailPassportText(
                "Look north-west from the platform to the old hall; rain adds reflections",
                "高架月台朝西北看舊站房，雨夜有地面倒影",
                "高架ホームから北西に旧駅舎。雨の夜は路面が映る",
            ),
        ),
        PostcardSpot(
            "tw-landmark-taichung-intercontinental-baseball", Region.TAIWAN, "tw:city:central",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.MORNING, PhotoExposureBias.of(0),
            RailPassportText("Taichung Intercontinental Ballpark", "臺中洲際棒球場", "台中インターコンチネンタル野球場"),
            RailPassportText(
                "About 2 km off the line. Free camera, about 250 m back, 24 mm",
                "離山線約 2 公里，自由鏡頭退到約 250 m",
                "山線から約2km。自由カメラで約250m離れて",
            ),
        ),
        PostcardSpot(
            "tw-wenwu-temple", Region.TAIWAN, "tw:city:central",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Wenwu Temple, Sun Moon Lake", "日月潭文武廟", "日月潭の文武廟"),
            RailPassportText(
                "Off the line. Free camera from the lake side, about 280 m back",
                "不在沿線，自由鏡頭從湖面退到約 280 m",
                "沿線の外。自由カメラで湖側から約280m",
            ),
        ),
        PostcardSpot(
            "tw-station-hsr-tainan", Region.TAIWAN, "tw:city:south",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Shalun High-Speed Rail Station", "沙崙的高鐵站", "沙崙の高速鉄道駅"),
            RailPassportText(
                "The viaduct runs over the station; go wide toward the south-west",
                "高架就在站上方，廣角朝西南拍站房",
                "高架は駅の真上。広角で南西の駅舎を",
            ),
        ),
        PostcardSpot(
            "kaohsiung-85-sky-tower", Region.TAIWAN, "tw:city:south",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Skyscraper by Kaohsiung Harbour", "高雄港邊的摩天大樓", "高雄港のそばの超高層ビル"),
            RailPassportText(
                "Look north-east from the harbourside light rail; sunset lights its face",
                "環狀輕軌港邊段朝東北，夕照打在正面",
                "環状ライトレールの港沿いから北東へ。夕日が正面に",
            ),
        ),
        // Kansai
        PostcardSpot(
            "kansai-abeno-harukas", Region.KANSAI, "jp-kansai:city:osaka",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Supertall Tower of Tennoji", "天王寺的超高層大樓", "天王寺の超高層ビル"),
            RailPassportText(
                "Right south of Tennoji station; it is close, so look up at 14 mm",
                "天王寺站南側正對，距離近要 14 mm 仰拍",
                "天王寺駅の南側すぐ。近いので14mmで見上げて",
            ),
        ),
        PostcardSpot(
            "kansai-umeda-sky", Region.KANSAI, "jp-kansai:city:osaka",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.RAINY_NIGHT, PhotoExposureBias.of(-2),
            RailPassportText("Umeda's Towers Joined in the Sky", "梅田的空中連體大樓", "梅田の空でつながるビル"),
            RailPassportText(
                "Only a distant view from the train. Free camera, about 600 m back",
                "車窗只能遠望，自由鏡頭退到約 600 m",
                "車窓からは遠目だけ。自由カメラで約600m離れて",
            ),
        ),
        PostcardSpot(
            "kansai-kyoto-tower", Region.KANSAI, "jp-kansai:city:kyoto",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("White Tower by Kyoto Station", "京都站前的白色高塔", "京都駅前の白い塔"),
            RailPassportText(
                "The station hall blocks its south side; shoot from the north or 50° off",
                "站樓擋在塔南側，到站北側或偏 50° 以上拍",
                "駅ビルが塔の南をふさぐ。駅の北側か50°以上ずらして",
            ),
        ),
        PostcardSpot(
            "kansai-tsutenkaku", Region.KANSAI, "jp-kansai:city:osaka",
            Vantage.TRAIN_WINDOW, Lens.STANDARD, Hour.RAINY_NIGHT, PhotoExposureBias.of(-2),
            RailPassportText("Lookout Tower of Shinsekai", "新世界的展望塔", "新世界の展望塔"),
            RailPassportText(
                "About 390 m north of the loop line; wet streets mirror it at night",
                "環狀線車窗朝北約 390 m，雨夜看地面倒影",
                "環状線の車窓から北へ約390m。雨の夜は路面が映る",
            ),
        ),
        PostcardSpot(
            "kansai-kobe-port-tower", Region.KANSAI, "jp-kansai:city:kobe",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("Red Tower of Kobe Harbour", "神戶港的紅色塔", "神戸港の赤い塔"),
            RailPassportText(
                "An expressway viaduct cuts across it. Free camera, about 380 m back",
                "高速路高架切過塔身，自由鏡頭退到約 380 m",
                "高速道路の高架が横切る。自由カメラで約380m",
            ),
        ),
        PostcardSpot(
            "kansai-osaka-castle-keep", Region.KANSAI, "jp-kansai:city:osaka",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DAY, PhotoExposureBias.of(0),
            RailPassportText("Osaka Castle Keep", "大阪城天守閣", "大阪城天守閣"),
            RailPassportText(
                "Only the top half shows from the train. Free camera, about 200 m back",
                "車窗只見天守上半，自由鏡頭退到約 200 m",
                "車窓からは上半分だけ。自由カメラで約200m離れて",
            ),
        ),
        PostcardSpot(
            "kansai-kyoto-toji-pagoda", Region.KANSAI, "jp-kansai:city:kyoto",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Five-Storey Pagoda of To-ji", "東寺五重塔", "東寺の五重塔"),
            RailPassportText(
                "Seen far south from the Shinkansen viaduct. Free camera, 190 m back",
                "新幹線高架朝南可遠望，自由鏡頭退到約 190 m",
                "新幹線の高架から南に遠く。自由カメラで約190m",
            ),
        ),
        PostcardSpot(
            "kansai-kiyomizu-dera", Region.KANSAI, "jp-kansai:city:kyoto",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Kiyomizu-dera Temple", "清水寺", "清水寺"),
            RailPassportText(
                "On the Higashiyama slope, out of the line's sight. Free camera, 250 m",
                "東山山腰看不到鐵道，自由鏡頭退到約 250 m",
                "東山の中腹で線路から見えない。自由カメラで約250m",
            ),
        ),
        PostcardSpot(
            "kansai-fushimi-inari", Region.KANSAI, "jp-kansai:city:kyoto",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Fushimi Inari Taisha", "伏見稻荷大社", "伏見稲荷大社"),
            RailPassportText(
                "About 350 m east of the line; facing east, it is front-lit at dusk",
                "鐵道東側約 350 m，朝東拍黃昏是順光",
                "線路の東約350m。東向きなので夕方は順光",
            ),
        ),
        PostcardSpot(
            "jp-station-kyoto", Region.KANSAI, "jp-kansai:city:kyoto",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("Kyoto Station", "京都車站", "京都駅"),
            RailPassportText(
                "Right on the line; go wide to the north. For the whole hall, step back",
                "就在線上，廣角朝北；全景要退到站北側",
                "線路の真上。広角で北へ。全景は駅の北側から",
            ),
        ),
        // Kyushu and Yamaguchi
        PostcardSpot(
            "fukuoka-tower", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Seaside Tower of Momochihama", "百道濱的海邊高塔", "百道浜の海辺のタワー"),
            RailPassportText(
                "The subway runs underground here. Free camera, about 810 m back",
                "地鐵在地下看不到，自由鏡頭退到約 810 m",
                "地下鉄は地下で見えない。自由カメラで約810m",
            ),
        ),
        PostcardSpot(
            "fukuoka-dome", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Domed Ballpark by Tojinmachi", "唐人町旁的巨蛋球場", "唐人町そばのドーム球場"),
            RailPassportText(
                "Not visible from the line. Free camera from the sea side, 340 m back",
                "鐵道看不到，自由鏡頭從海側退到約 340 m",
                "線路から見えない。自由カメラで海側から約340m",
            ),
        ),
        PostcardSpot(
            "hakata-station", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.RAINY_NIGHT, PhotoExposureBias.of(-2),
            RailPassportText("Hakata Station", "博多車站", "博多駅"),
            RailPassportText(
                "Right on the line; for the whole hall, step back to the front square",
                "就在線上，站房全景要退到站前廣場",
                "線路の真上。駅舎の全景は駅前広場から",
            ),
        ),
        PostcardSpot(
            "kumamoto-castle-keep", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:kumamoto",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DAY, PhotoExposureBias.of(0),
            RailPassportText("Kumamoto Castle Keep", "熊本城天守", "熊本城の天守"),
            RailPassportText(
                "Needs 100 mm or more from the tram. Free camera, about 160 m back",
                "市電車窗要 100 mm 以上，自由鏡頭退約 160 m",
                "市電の窓からは100mm以上。自由カメラで約160m",
            ),
        ),
        PostcardSpot(
            "jp-landmark-huis-ten-bosch", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:nagasaki",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Dutch-Style Harbour Town, Sasebo", "佐世保的荷蘭風街區", "佐世保のオランダ風の街並み"),
            RailPassportText(
                "About 16 km from the game's lines. Free camera only",
                "離遊戲鐵道約 16 公里，只能自由鏡頭",
                "ゲームの線路から約16km。自由カメラのみ",
            ),
        ),
        PostcardSpot(
            "oita-beppu-tower", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:beppu-oita",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Lookout Tower of Beppu", "別府的展望塔", "別府の展望タワー"),
            RailPassportText(
                "About 400 m off the line; blocks hide its base. Free camera, 350 m",
                "離日豐本線約 400 m，大樓擋下半，退約 350 m",
                "日豊本線から約400m。ビルが下半分を隠す。約350m",
            ),
        ),
        PostcardSpot(
            "jp-station-kagoshima-chuo", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:kagoshima",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Kagoshima-Chuo Station", "鹿兒島中央車站", "鹿児島中央駅"),
            RailPassportText(
                "The Shinkansen viaduct is on top; go wide toward the north-east",
                "新幹線高架就在站上，廣角朝東北拍站前",
                "新幹線の高架は駅の上。広角で北東の駅前を",
            ),
        ),
        PostcardSpot(
            "yamaguchi-kaikyo-yume-tower", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Strait Lookout Tower, Shimonoseki", "下關的海峽展望塔", "下関の海峡展望タワー"),
            RailPassportText(
                "About 6 km from the Shinkansen. Free camera, about 540 m back",
                "離新幹線約 6 公里，自由鏡頭退到約 540 m",
                "新幹線から約6km。自由カメラで約540m離れて",
            ),
        ),
        PostcardSpot(
            "jp-castles-kokura", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Kokura Castle", "小倉城", "小倉城"),
            RailPassportText(
                "City blocks and the monorail get in the way. Free camera, 130 m back",
                "市區大樓與單軌擋視線，自由鏡頭退約 130 m",
                "ビルとモノレールが視線をさえぎる。自由カメラで約130m",
            ),
        ),
        PostcardSpot(
            "nagasaki-oura-church", Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:nagasaki",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Oura Church", "大浦天主堂", "大浦天主堂"),
            RailPassportText(
                "Needs 100 mm or more from the tram. Free camera, about 90 m back",
                "電車車窗要 100 mm 以上，自由鏡頭退約 90 m",
                "電車の窓からは100mm以上。自由カメラで約90m",
            ),
        ),
        // Hong Kong
        PostcardSpot(
            "hk-peak-tower", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("Lookout atop Victoria Peak", "太平山頂的觀景台", "ビクトリアピークの展望台"),
            RailPassportText(
                "The game has no Peak funicular. Free camera, about 160 m back",
                "遊戲沒有山頂纜車，自由鏡頭退到約 160 m",
                "ゲームに山頂のケーブルカーはない。自由カメラで約160m",
            ),
        ),
        PostcardSpot(
            "hk-m-plus", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("West Kowloon Visual Culture Museum", "西九的視覺文化博物館", "西九龍の視覚文化ミュージアム"),
            RailPassportText(
                "The railway runs underground. Free camera from the shore, 330 m back",
                "鐵道在地下，自由鏡頭從海濱退到約 330 m",
                "鉄道は地下。自由カメラで海辺から約330m",
            ),
        ),
        PostcardSpot(
            "hk-observation-wheel", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.RAINY_NIGHT, PhotoExposureBias.of(-2),
            RailPassportText("Ferris Wheel on Central's Waterfront", "中環海濱的摩天輪", "中環の海辺の観覧車"),
            RailPassportText(
                "Central's railways are underground; shoot from the water or across it",
                "中環一帶鐵道都在地下，從海上或對岸拍",
                "中環の鉄道は地下。海の上か対岸から",
            ),
        ),
        PostcardSpot(
            "hk-tiantan-buddha", Region.HONG_KONG, "hk:city:nt-lantau",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("Tian Tan Buddha", "天壇大佛", "天壇大仏"),
            RailPassportText(
                "A gateway stands in front; shift 20° left or right, or go higher",
                "牌坊在正前方，鏡頭左右偏 20° 或升高避開",
                "正面に牌坊。左右に20°ずらすか高い位置から",
            ),
        ),
        PostcardSpot(
            "hk-palace-museum", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(-3),
            RailPassportText("West Kowloon Palace Art Museum", "西九的宮廷文物博物館", "西九龍の宮廷文物博物館"),
            RailPassportText(
                "The railway runs underground. Free camera from the shore, 220 m back",
                "鐵道在地下，自由鏡頭從海濱退到約 220 m",
                "鉄道は地下。自由カメラで海辺から約220m",
            ),
        ),
        PostcardSpot(
            "hk-wong-tai-sin", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.DUSK, PhotoExposureBias.of(-1),
            RailPassportText("Wong Tai Sin Temple", "黃大仙祠", "黄大仙廟"),
            RailPassportText(
                "Wong Tai Sin station is underground. Free camera, about 160 m back",
                "黃大仙站在地下，自由鏡頭退到約 160 m",
                "黄大仙駅は地下。自由カメラで約160m",
            ),
        ),
        PostcardSpot(
            "hk-chi-lin-nunnery", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.DAY, PhotoExposureBias.of(0),
            RailPassportText("Chi Lin Nunnery", "志蓮淨苑", "志蓮浄苑"),
            RailPassportText(
                "Only the roofs show from the viaduct. Free camera, about 240 m back",
                "高架段只見屋頂，自由鏡頭退到約 240 m",
                "高架からは屋根だけ。自由カメラで約240m",
            ),
        ),
        PostcardSpot(
            "hk-che-kung-temple", Region.HONG_KONG, "hk:city:nt-lantau",
            Vantage.TRAIN_WINDOW, Lens.WIDE, Hour.DAY, PhotoExposureBias.of(0),
            RailPassportText("Che Kung Temple", "車公廟", "車公廟"),
            RailPassportText(
                "Faces south-east from the elevated station; the roofs stay clear",
                "車公廟站高架朝東南正對，廟頂不被擋",
                "車公廟駅の高架から南東に正対。屋根は隠れない",
            ),
        ),
        PostcardSpot(
            "hk-kai-tak-stadium", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.MORNING, PhotoExposureBias.of(0),
            RailPassportText("Kai Tak Main Stadium", "啟德的主場館", "啓徳のメインスタジアム"),
            RailPassportText(
                "Nearby railways are underground. Free camera, about 310 m back",
                "周邊的鐵道在地下，自由鏡頭退到約 310 m",
                "近くの鉄道は地下。自由カメラで約310m",
            ),
        ),
        PostcardSpot(
            "hk-west-kowloon-station", Region.HONG_KONG, "hk:city:island-kowloon",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("Hong Kong West Kowloon Station", "香港西九龍站", "香港西九龍駅"),
            RailPassportText(
                "The station is underground; shoot the roof park from street level",
                "車站本身在地下，屋頂公園要從地面拍",
                "駅は地下。屋上の公園は地上から",
            ),
        ),
        // Rovaniemi
        PostcardSpot(
            "rovaniemi-candle-bridge", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.TRAIN_WINDOW, Lens.WIDE, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("Lumberjack's Candle Bridge", "伐木工燭光橋", "木こりのろうそく橋"),
            RailPassportText(
                "Look west from the Kemijärvi line to take in the whole bridge",
                "凱米耶爾維線車窗朝西，可拍到全橋",
                "ケミヤルヴィ線の車窓から西に橋の全景",
            ),
        ),
        PostcardSpot(
            "rovaniemi-church", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.TRAIN_WINDOW, Lens.WIDE, Hour.DAY, PhotoExposureBias.of(3),
            RailPassportText("Rovaniemi Church", "羅瓦涅米教堂", "ロヴァニエミ教会"),
            RailPassportText(
                "About 90 m south of the line; add 1 EV for winter snow",
                "鐵道南側約 90 m，冬天雪景加 1 EV",
                "線路の南約90m。冬の雪景色は+1EV",
            ),
        ),
        PostcardSpot(
            "fi-landmark-rovaniemi-ounasvaara-ski-jump", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DAY, PhotoExposureBias.of(3),
            RailPassportText("Ounasvaara Ski Jump", "奧納斯瓦拉跳台", "オウナスヴァーラのジャンプ台"),
            RailPassportText(
                "Forest hides its lower part. Free camera, about 300 m back",
                "山坡森林擋下段，自由鏡頭退到約 300 m",
                "森が下の部分を隠す。自由カメラで約300m",
            ),
        ),
        PostcardSpot(
            "rovaniemi-arctic-village", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.NIGHT, PhotoExposureBias.of(-2),
            RailPassportText("Village on the Arctic Circle", "北極圈線上的村落", "北極圏の線上にある村"),
            RailPassportText(
                "About 2 km from the line. Free camera, about 180 m back",
                "離鐵道約 2 公里，自由鏡頭退到約 180 m",
                "線路から約2km。自由カメラで約180m",
            ),
        ),
        PostcardSpot(
            "fi-landmark-rovaniemi-pilke", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DAY, PhotoExposureBias.of(2),
            RailPassportText("Timber Forest Science House", "木構森林科學館", "木造の森林科学館"),
            RailPassportText(
                "The museum to the north-east blocks it; shoot from the south-east",
                "北極館在東北側擋住，改從東南朝西北拍",
                "北東の博物館がさえぎる。南東から北西に向けて",
            ),
        ),
        PostcardSpot(
            "fi-landmark-rovaniemi-aalto-center", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.TRAIN_WINDOW, Lens.ULTRA_WIDE, Hour.DAY, PhotoExposureBias.of(3),
            RailPassportText("Aalto Centre", "阿爾托中心", "アアルト・センター"),
            RailPassportText(
                "About 90 m north of the line; nearby blocks hide its sides",
                "鐵道北側約 90 m，周邊樓房擋住側面",
                "線路の北約90m。周りの建物が側面を隠す",
            ),
        ),
        PostcardSpot(
            "rovaniemi-glass-gallery", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.NIGHT, PhotoExposureBias.of(-3),
            RailPassportText("Glass Gallery of the Arctic Museum", "北極館的玻璃長廊", "北極博物館のガラス回廊"),
            RailPassportText(
                "Riverside trees block it; shoot from across the river, 200 m back",
                "河岸樹林擋住，從河對岸退到約 200 m",
                "川岸の林がさえぎる。対岸から約200m",
            ),
        ),
        PostcardSpot(
            "fi-landmark-rovaniemi-korundi", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.FREE_CAMERA, Lens.WIDE, Hour.DAY, PhotoExposureBias.of(2),
            RailPassportText("Korundi House of Culture", "科倫迪文化館", "コルンディ文化会館"),
            RailPassportText(
                "Low and hemmed in by blocks. Free camera, about 140 m away",
                "低矮又被樓房擋，自由鏡頭約 140 m 近拍",
                "低くてビルに隠れる。自由カメラで約140mから",
            ),
        ),
        PostcardSpot(
            "fi-landmark-kemijarvi-church", Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi",
            Vantage.FREE_CAMERA, Lens.STANDARD, Hour.DUSK, PhotoExposureBias.of(2),
            RailPassportText("Kemijärvi Church", "凱米耶爾維教堂", "ケミヤルヴィ教会"),
            RailPassportText(
                "About 1.6 km east of the line; open lakeshore. Free camera, 330 m",
                "鐵道東約 1.6 公里，湖岸開闊，退到約 330 m",
                "線路の東約1.6km。湖岸は開けている。約330m",
            ),
        ),
    )

    private val byLandmark = spots.associateBy { it.landmarkID }
    private val byRegion = spots.groupBy { it.region }
    private val byStamp = spots.groupBy { it.stampID }
    private val byVolume = spots.groupBy { it.volume }

    /** The passport volumes present in the catalogue, in ascending order. */
    val volumes: List<Int> = spots.map { it.volume }.distinct().sorted()

    fun spot(landmarkID: String): PostcardSpot? = byLandmark[landmarkID]

    /** In the catalogue's order. */
    fun spots(region: Region): List<PostcardSpot> = byRegion[region].orEmpty()

    /** Every postcard of [volume], in the catalogue's order. */
    fun spotsInVolume(volume: Int): List<PostcardSpot> = byVolume[volume].orEmpty()

    /** Every postcard of [region] in [volume], in the catalogue's order. */
    fun spots(region: Region, volume: Int): List<PostcardSpot> = byRegion[region].orEmpty().filter { it.volume == volume }

    /** The postcards that count for a city stamp, in the catalogue's order. */
    fun spots(stampID: String): List<PostcardSpot> = byStamp[stampID].orEmpty()

    /** The postcards of [volume] that count for a city stamp, in the catalogue's order. */
    fun spots(stampID: String, volume: Int): List<PostcardSpot> = byStamp[stampID].orEmpty().filter { it.volume == volume }
}

internal object RailPassportStampCatalogue {
    /** Decision 2586: the first volume's number, and the default when none is named. */
    const val DEFAULT_VOLUME = 1
    val stamps: List<RailPassportStamp> = listOf(
        // Taiwan
        RailPassportStamp(
            "tw:city:north", Region.TAIWAN, Frame.CIRCLE, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("North Taiwan: River Mouth", "北台灣・河口", "台湾北部・河口"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在北台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "台湾北部で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour and a gold river line joins the cover",
                "北台灣章轉成彩色，護照封面加一道河口金線",
                "台湾北部のスタンプがカラーに。表紙に河口の金の線",
            ),
        ),
        RailPassportStamp(
            "tw:city:central", Region.TAIWAN, Frame.CIRCLE, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("Central Taiwan: Hills and Lake", "中台灣・山線湖光", "台湾中部・山の線と湖"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在中台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "台湾中部で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour with a border of rice ears",
                "中台灣章轉成彩色，內頁加一圈稻穗花邊",
                "台湾中部のスタンプがカラーに。稲穂の飾り枠つき",
            ),
        ),
        RailPassportStamp(
            "tw:city:south", Region.TAIWAN, Frame.CIRCLE, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("South Taiwan: Harbour City", "南台灣・港都", "台湾南部・港町"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在南台灣讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "台湾南部で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour with a sprig of flame-tree flowers",
                "南台灣章轉成彩色，內頁加一枝鳳凰花",
                "台湾南部のスタンプがカラーに。鳳凰木の花を添えて",
            ),
        ),
        RailPassportStamp(
            "tw:city:east", Region.TAIWAN, Frame.CIRCLE, requiredStationStops = 3, requiredPostcards = 0,
            RailPassportText("East Taiwan: Valley and Sea", "東台灣・縱谷與海", "台湾東部・縦谷と海"),
            RailPassportText("Have passenger trains call at 3 stations here", "在東台灣讓載客列車停靠 3 座車站", "台湾東部で旅客列車を3駅に停める"),
            RailPassportText(
                "The stamp turns to colour with a line of breaking waves",
                "東台灣章轉成彩色，內頁加一道浪花",
                "台湾東部のスタンプがカラーに。波しぶきの線つき",
            ),
        ),
        // Kansai
        RailPassportStamp(
            "jp-kansai:city:osaka", Region.KANSAI, Frame.OCTAGON, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("Osaka: River City and Castle", "大阪・水都與城", "大阪・水の都と城"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在大阪讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "大阪で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour with a strip of lights on the river",
                "大阪章轉成彩色，內頁加一排河面燈影",
                "大阪のスタンプがカラーに。川面の灯りの帯つき",
            ),
        ),
        RailPassportStamp(
            "jp-kansai:city:kyoto", Region.KANSAI, Frame.VERMILION_TORII, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("Kyoto: Vermilion Gates and Pagoda", "京都・朱門與古塔", "京都・朱の門と古い塔"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在京都讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "京都で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a red maple leaf", "京都章轉成彩色，內頁加一片紅楓", "京都のスタンプがカラーに。紅葉をひとひら"),
        ),
        RailPassportStamp(
            "jp-kansai:city:kobe", Region.KANSAI, Frame.OCTAGON, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("Kobe: Harbour and Hills", "神戶・港與山", "神戸・港と山"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在神戶讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "神戸で旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a small anchor", "神戶章轉成彩色，內頁加一枚小錨", "神戸のスタンプがカラーに。小さな錨つき"),
        ),
        // Kyushu and Yamaguchi
        RailPassportStamp(
            "jp-kyushu:city:fukuoka", Region.KYUSHU_YAMAGUCHI, Frame.OCTAGON, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("Fukuoka: Bay and Strait", "福岡・海灣與海峽", "福岡・湾と海峡"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在福岡讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "福岡で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a paper lantern", "福岡章轉成彩色，內頁加一盞紙燈籠", "福岡のスタンプがカラーに。紙の提灯つき"),
        ),
        RailPassportStamp(
            "jp-kyushu:city:nagasaki", Region.KYUSHU_YAMAGUCHI, Frame.OCTAGON, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("Nagasaki: Slopes and Trams", "長崎・坡道與電車", "長崎・坂道と電車"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在長崎讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "長崎で旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour with a double-arched stone bridge",
                "長崎章轉成彩色，內頁加一座雙拱石橋",
                "長崎のスタンプがカラーに。二連アーチの石橋つき",
            ),
        ),
        RailPassportStamp(
            "jp-kyushu:city:kagoshima", Region.KYUSHU_YAMAGUCHI, Frame.STATION_WINDOW, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("Kagoshima: Volcano Bay", "鹿兒島・火山灣", "鹿児島・火山の湾"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在鹿兒島讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "鹿児島で旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour with a wisp of volcanic smoke",
                "鹿兒島章轉成彩色，內頁加一縷火山煙",
                "鹿児島のスタンプがカラーに。噴煙のひとすじつき",
            ),
        ),
        RailPassportStamp(
            "jp-kyushu:city:beppu-oita", Region.KYUSHU_YAMAGUCHI, Frame.OCTAGON, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("Beppu-Oita: Hot-Spring Steam", "別府大分・湯煙", "別府大分・湯けむり"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在別府大分讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "別府大分で旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText(
                "The stamp turns to colour with three plumes of steam",
                "別府大分章轉成彩色，內頁加三道湯煙",
                "別府大分のスタンプがカラーに。湯けむり三本つき",
            ),
        ),
        RailPassportStamp(
            "jp-kyushu:city:kumamoto", Region.KYUSHU_YAMAGUCHI, Frame.OCTAGON, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("Kumamoto: Stone Walls and Volcano", "熊本・石垣與火山", "熊本・石垣と火山"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在熊本讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "熊本で旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a curved stone wall", "熊本章轉成彩色，內頁加一段弧形石垣", "熊本のスタンプがカラーに。反りの石垣つき"),
        ),
        // Hong Kong
        RailPassportStamp(
            "hk:city:island-kowloon", Region.HONG_KONG, Frame.CIRCLE, requiredStationStops = 3, requiredPostcards = 1,
            RailPassportText("Island and Kowloon: The Harbour", "港島九龍・維港", "香港島・九龍・港の夜"),
            RailPassportText(
                "Have passenger trains call at 3 stations here, then take 1 photo at a postcard spot",
                "在港島九龍讓載客列車停靠 3 座車站，再在打卡點拍 1 張",
                "香港島・九龍で旅客列車を3駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a red sail", "港島九龍章轉成彩色，內頁加一面紅帆", "香港島・九龍のスタンプがカラーに。赤い帆つき"),
        ),
        RailPassportStamp(
            "hk:city:nt-lantau", Region.HONG_KONG, Frame.CIRCLE, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("New Territories and Lantau", "新界大嶼山・山與廟", "新界・ランタオ・山と廟"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在新界大嶼山讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "新界・ランタオで旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a lotus flower", "新界大嶼山章轉成彩色，內頁加一朵蓮花", "新界・ランタオのスタンプがカラーに。蓮の花つき"),
        ),
        // Rovaniemi
        RailPassportStamp(
            "fi-rovaniemi:city:rovaniemi", Region.ROVANIEMI, Frame.SNOWFLAKE_ARCTIC, requiredStationStops = 2, requiredPostcards = 1,
            RailPassportText("Rovaniemi: The Arctic Circle", "羅瓦涅米・北極圈", "ロヴァニエミ・北極圏"),
            RailPassportText(
                "Have passenger trains call at 2 stations here, then take 1 photo at a postcard spot",
                "在羅瓦涅米讓載客列車停靠 2 座車站，再在打卡點拍 1 張",
                "ロヴァニエミで旅客列車を2駅に停める。撮影スポットで1枚撮る",
            ),
            RailPassportText("The stamp turns to colour with a band of aurora", "羅瓦涅米章轉成彩色，內頁加一道極光", "ロヴァニエミのスタンプがカラーに。オーロラの帯つき"),
        ),
    )

    private val byID = stamps.associateBy { it.id }
    private val byRegion = stamps.groupBy { it.region }
    private val byVolume = stamps.groupBy { it.volume }

    /** The passport volumes present in the catalogue, in ascending order. */
    val volumes: List<Int> = stamps.map { it.volume }.distinct().sorted()

    fun stamp(id: String): RailPassportStamp? = byID[id]

    /** In the catalogue's order. */
    fun stamps(region: Region): List<RailPassportStamp> = byRegion[region].orEmpty()

    /** Every stamp of [volume], in the catalogue's order. */
    fun stampsInVolume(volume: Int): List<RailPassportStamp> = byVolume[volume].orEmpty()

    /** Every stamp of [region] in [volume], in the catalogue's order. */
    fun stamps(region: Region, volume: Int): List<RailPassportStamp> = byRegion[region].orEmpty().filter { it.volume == volume }

    /** Something wrong with a stamp or a postcard, by its ID. */
    sealed interface Problem {
        data class RepeatedStamp(val id: String) : Problem
        data class RepeatedPostcard(val id: String) : Problem

        /** A stamp nothing has to be done for, or with a negative requirement. */
        data class FreeStamp(val id: String) : Problem

        /** A stamp that asks for more postcards than its city has in its volume. */
        data class TooFewPostcards(val id: String) : Problem

        /** A postcard whose stamp there is none of, or one of another region or volume. */
        data class StrayPostcard(val id: String) : Problem

        /** An empty line in one of the languages. */
        data class MissingText(val id: String) : Problem

        /** A stamp or postcard whose volume number is less than 1. */
        data class InvalidVolume(val id: String) : Problem
    }

    /** Whether every stamp can be unlocked and every postcard counts for one. */
    val isValid: Boolean get() = problems().isEmpty()

    fun problems(
        stamps: List<RailPassportStamp> = this.stamps,
        postcards: List<PostcardSpot> = PostcardCatalogue.spots,
    ): List<Problem> {
        val found = mutableListOf<Problem>()
        val stampMeta = mutableMapOf<String, Pair<Region, Int>>()
        fun isMissing(vararg texts: RailPassportText): Boolean =
            texts.any { text -> DisplayLanguage.entries.any { RailPassportEngine.isUnnamed(text.text(it)) } }
        for (stamp in stamps) {
            if (stampMeta.put(stamp.id, stamp.region to stamp.volume) != null) found += Problem.RepeatedStamp(stamp.id)
            if (stamp.volume < 1) found += Problem.InvalidVolume(stamp.id)
            if (stamp.requiredStationStops < 1 || stamp.requiredPostcards < 0) found += Problem.FreeStamp(stamp.id)
            if (postcards.count { it.stampID == stamp.id && it.volume == stamp.volume } < stamp.requiredPostcards) {
                found += Problem.TooFewPostcards(stamp.id)
            }
            if (isMissing(stamp.name, stamp.unlockHint, stamp.rewardText)) found += Problem.MissingText(stamp.id)
        }
        val seen = mutableSetOf<String>()
        for (postcard in postcards) {
            if (!seen.add(postcard.id)) found += Problem.RepeatedPostcard(postcard.id)
            if (postcard.volume < 1) found += Problem.InvalidVolume(postcard.id)
            val expected = stampMeta[postcard.stampID]
            if (expected == null || expected.first != postcard.region || expected.second != postcard.volume) {
                found += Problem.StrayPostcard(postcard.id)
            }
            if (isMissing(postcard.title, postcard.tip)) found += Problem.MissingText(postcard.id)
        }
        return found
    }
}
