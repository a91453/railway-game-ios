package io.github.a91453.railwaygame.data

import io.github.a91453.railwaygame.RegionalBasemapMap

/**
 * Decision 1762: where the game's real-world data comes from, the licences it
 * is used under and the open-source software the app bundles, as iOS's
 * `DataSourceCredits` (Sources/GamePresentation/DataSourceCredits*.swift) says
 * them. The notices a licence asks to be written as they are (Taiwan's Open
 * Government Data License sentence, the Copernicus DEM statement, Digitraffic's
 * source line, the Japanese 「…を加工して作成」 lines) are kept word for word;
 * every other notice is written in all three languages (decision 1957).
 *
 * Plain Kotlin, so the JVM tests read it with no device.
 */
enum class CreditLanguage {
    ENGLISH, CHINESE, JAPANESE;

    companion object {
        /** A locale's language code: "zh" Traditional Chinese, "ja" Japanese, anything else English. */
        fun of(languageCode: String?): CreditLanguage = when (languageCode?.lowercase()) {
            "zh" -> CHINESE
            "ja" -> JAPANESE
            else -> ENGLISH
        }
    }
}

/** One text in the three languages; [zh] and [ja] fall back to [en]. */
data class CreditText(val en: String, val zh: String = en, val ja: String = en) {
    fun of(language: CreditLanguage): String = when (language) {
        CreditLanguage.ENGLISH -> en
        CreditLanguage.CHINESE -> zh
        CreditLanguage.JAPANESE -> ja
    }

    val all: List<String> get() = listOf(en, zh, ja)
}

/** A link to a source or its licence. */
data class CreditLink(val title: CreditText, val url: String)

/** A licence text the app carries, read offline from `assets/[assetPath]`. */
data class BundledLicense(val id: String, val title: String, val assetPath: String)

/** One source of the game's data, or one bundled library. */
data class DataSourceCreditEntry(
    val id: String,
    val title: CreditText,
    /** What the game takes from it. */
    val detail: CreditText,
    /** The licence or notice it asks for. */
    val notice: CreditText,
    val links: List<CreditLink> = emptyList(),
    /** The licence texts the app carries for it. */
    val licenses: List<BundledLicense> = emptyList(),
)

enum class CreditSectionId { GLOBAL, TAIWAN, HONG_KONG, KYUSHU, KANSAI, ROVANIEMI, OPEN_SOURCE }

data class DataSourceCreditSection(
    val id: CreditSectionId,
    val title: CreditText,
    val credits: List<DataSourceCreditEntry>,
)

object DataSourceCreditsCatalog {
    // Links, as iOS's DataSourceCredits names them.
    const val OSM_COPYRIGHT_URL = "https://www.openstreetmap.org/copyright"
    const val ODBL_URL = "https://opendatacommons.org/licenses/odbl/1-0/"
    const val OPENMAPTILES_URL = "https://openmaptiles.org/"
    const val OPENMAPTILES_SCHEMA_URL = "https://openmaptiles.org/schema/"
    const val OVERTURE_URL = "https://overturemaps.org"
    const val OVERTURE_ATTRIBUTION_URL = "https://docs.overturemaps.org/attribution/"
    const val EAST_ASIAN_BUILDINGS_URL = "https://doi.org/10.5281/zenodo.8174931"
    const val WORLDPOP_URL = "https://www.worldpop.org"
    const val CC_BY_URL = "https://creativecommons.org/licenses/by/4.0/"
    const val CC0_URL = "https://creativecommons.org/publicdomain/zero/1.0/"
    const val COPERNICUS_DEM_URL = "https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM"
    const val WORLDCOVER_URL = "https://doi.org/10.5281/zenodo.7254221"
    const val TDX_URL = "https://tdx.transportdata.tw"
    const val OPEN_GOVERNMENT_LICENSE_URL = "https://data.gov.tw/license"
    const val MOI_TERRAIN_URL = "https://data.gov.tw/dataset/178729"
    const val DATA_GOV_HK_TERMS_URL = "https://data.gov.hk/en/terms-and-conditions"
    const val CSDI_TERMS_URL = "https://portal.csdi.gov.hk/csdi-webpage/doc/TNC"
    const val MLIT_KSJ_AGREEMENT_URL = "https://nlftp.mlit.go.jp/ksj/other/agreement.html"
    const val GSI_TERMS_URL = "https://www.gsi.go.jp/kikakuchousei/kikakuchousei40182.html"
    const val PLATEAU_POLICY_URL = "https://www.mlit.go.jp/plateau/site-policy/"
    const val ESTAT_TERMS_URL = "https://www.e-stat.go.jp/terms-of-use"
    const val MIC_CODES_URL = "https://www.soumu.go.jp/denshijiti/code.html"
    const val JAPAN_POST_URL = "https://www.post.japanpost.jp/zipcode/dl/readme_ro.html"
    const val WIKIDATA_URL = "https://www.wikidata.org"
    const val DIGITRAFFIC_TERMS_URL = "https://www.digitraffic.fi/en/terms-of-service/"
    const val MML_LICENCE_URL = "https://www.maanmittauslaitos.fi/en/opendata-licence-cc40"
    const val DIGIROAD_URL = "https://vayla.fi/en/transport-network/data/digiroad"
    const val MAPLIBRE_URL = "https://github.com/maplibre/maplibre-native"
    const val FILAMENT_URL = "https://github.com/google/filament"
    const val NOTO_SANS_URL = "https://notofonts.github.io"
    const val ANDROIDX_URL = "https://developer.android.com/jetpack/androidx"
    const val SWIFT_URL = "https://www.swift.org"
    const val LLVM_URL = "https://llvm.org"
    const val MINI_TOKYO_3D_URL = "https://github.com/nagix/mini-tokyo-3d"
    const val IMMERSIVE_MAP_URL = "https://github.com/artembobkin/ImmersiveMap"
    const val SLOP_NEW_YORK_URL = "https://github.com/mrdoob/slop-newyork"

    /** The sentence the Open Government Data License, version 1.0, asks to follow the provider, year and dataset (its annex). */
    val TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION = CreditText(
        en = "This open data is released to the public under the Open Government Data License, version 1.0; users may use it provided they comply with the terms of the licence.",
        zh = "（此開放資料依政府資料開放授權條款（Open Government Data License）第 1 版進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。）",
        ja = "This open data is released to the public under the Open Government Data License, version 1.0; users may use it provided they comply with the terms of the licence. （此開放資料依政府資料開放授權條款（Open Government Data License）第 1 版進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。）",
    )

    /** The Copernicus DEM licence's statement, word for word (one language: the licence's own). */
    const val COPERNICUS_DEM_STATEMENT =
        "Copernicus DEM GLO-30 (Matsu: GLO-90). Produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved. The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus WorldDEM-30."

    /** Digitraffic's required source line, word for word. */
    const val DIGITRAFFIC_SOURCE_LINE = "Source: Fintraffic / digitraffic.fi, license CC 4.0 BY"

    /** Decision 1799 & 1815: Overture Maps buildings release (Taiwan and Kyushu, aligned with iOS). */
    const val OVERTURE_BUILDINGS_RELEASE = "2026-12-16.0"

    /** The National Land Numerical Information railway data's required line (CC BY 4.0). */
    const val MLIT_RAILWAY_LINE = "「国土数値情報（鉄道データ）」（国土交通省）を加工して作成"

    /** The GSI elevation tiles' required line (PDL 1.0). */
    const val GSI_ELEVATION_LINE = "国土地理院の標高タイルを加工して作成"

    /** The GSI optimized vector tiles' required line. */
    const val GSI_VECTOR_LINE = "国土地理院最適化ベクトルタイルを加工して作成"

    /** PLATEAU's required line. */
    const val PLATEAU_LINE = "「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成"

    /** PLATEAU's required line for each city's model the game takes a station's or landmark's shape from. */
    private const val PLATEAU_KYUSHU_LINES = "3D都市モデル（Project PLATEAU）北九州市（2020）（国土交通省／北九州市）を加工して作成. 3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）を加工して作成. 3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）を加工して作成. 3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）を加工して作成. 3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）を加工して作成"
    private const val PLATEAU_KANSAI_LINES = "3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）を加工して作成. 3D都市モデル（Project PLATEAU）京都市（2025）（国土交通省／京都市）を加工して作成"

    /** e-Stat's required line. */
    const val ESTAT_LINE = "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成"

    // The licence texts the app carries (assets/licenses/).
    val NOTO_SANS_OFL = BundledLicense("notoSansOfl", "SIL Open Font License 1.1 (Noto Sans)", "licenses/NotoSans-OFL.txt")
    val MAPLIBRE_BSD = BundledLicense("maplibreBsd", "BSD 2-Clause (MapLibre Native)", "licenses/MapLibre-BSD-2-Clause.txt")
    val APACHE_2 = BundledLicense("apache2", "Apache License 2.0", "licenses/Apache-2.0.txt")
    val SWIFT_RUNTIME_EXCEPTION = BundledLicense("swiftRuntime", "Apache License 2.0 with Runtime Library Exception (Swift)", "licenses/Swift-Runtime-Exception.txt")
    val LLVM_EXCEPTION = BundledLicense("llvmException", "Apache License 2.0 with LLVM Exceptions (libc++)", "licenses/LLVM-Exception.txt")

    /** Decision 1957: the three MIT projects' copyright notices and the licence, the same file as iOS's (decision 1869). */
    val MIT_NOTICES = BundledLicense("mitNotices", "Mini Tokyo 3D, ImmersiveMap, Slop New York", "licenses/MIT-notices.txt")

    /** The copyright lines of [MIT_NOTICES], word for word. */
    private const val MIT_COPYRIGHTS =
        "Mini Tokyo 3D: Copyright (c) 2019-2026 Akihiko Kusanagi; ImmersiveMap: Copyright (c) 2025-2026 ImmersiveMap contributors, Copyright (c) 2025-2026 Artem Bobkin; Slop New York: Copyright (c) 2026 Mr.doob"

    /** Every licence text the app carries, each once. */
    val bundledLicenses: List<BundledLicense> = listOf(MAPLIBRE_BSD, APACHE_2, NOTO_SANS_OFL, SWIFT_RUNTIME_EXCEPTION, LLVM_EXCEPTION, MIT_NOTICES)

    private fun link(en: String, zh: String, ja: String, url: String) = CreditLink(CreditText(en, zh, ja), url)

    private val osmCopyright = link("OpenStreetMap copyright", "OpenStreetMap 版權", "OpenStreetMap の著作権", OSM_COPYRIGHT_URL)
    private val ccBy = CreditLink(CreditText("CC BY 4.0"), CC_BY_URL)
    private val openGovernmentLicense = link("Open Government Data License", "政府資料開放授權條款", "政府資料開放授權條款（台湾）", OPEN_GOVERNMENT_LICENSE_URL)
    private val dataGovHkTerms = link("DATA.GOV.HK Terms and Conditions of Use", "資料一線通使用條款及條件", "DATA.GOV.HK 利用規約", DATA_GOV_HK_TERMS_URL)
    private val csdiTerms = link("CSDI Portal Terms and Conditions of Use", "空間數據共享平台使用條款", "CSDI ポータル利用規約", CSDI_TERMS_URL)
    private val ksjAgreement = link("National Land Numerical Information terms", "国土数値情報使用條款", "国土数値情報 利用約款", MLIT_KSJ_AGREEMENT_URL)
    private val gsiTerms = link("GSI terms of use", "國土地理院使用條款", "国土地理院コンテンツ利用規約", GSI_TERMS_URL)
    private val plateauPolicy = CreditLink(CreditText("Project PLATEAU"), PLATEAU_POLICY_URL)
    private val estatTerms = link("e-Stat terms of use", "e-Stat 使用條款", "e-Stat 利用規約", ESTAT_TERMS_URL)
    private val mmlLicence = link("National Land Survey open data licence", "芬蘭國土測量局開放資料授權", "フィンランド国土調査局 オープンデータ利用許諾", MML_LICENCE_URL)

    private val global = DataSourceCreditSection(
        CreditSectionId.GLOBAL,
        CreditText("Map and terrain (every map)", "地圖與地形（所有地圖）", "地図と地形（すべての地図）"),
        listOf(
            DataSourceCreditEntry(
                "openStreetMap",
                CreditText("OpenStreetMap contributors", "OpenStreetMap 貢獻者", "OpenStreetMap 寄稿者"),
                CreditText(
                    "Track, stations, platforms, bridges, tunnels, roads, water and place names on every map.",
                    "每張地圖的軌道、車站、月台、橋梁、隧道、道路、水域與地名。",
                    "すべての地図の線路、駅、ホーム、橋梁、トンネル、道路、水域と地名。",
                ),
                CreditText(
                    "© OpenStreetMap contributors. The map data is © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0.",
                    "© OpenStreetMap 貢獻者。地圖資料 © OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用。",
                    "© OpenStreetMap contributors。地図データは © OpenStreetMap contributors、Open Database License（ODbL）1.0 に基づき利用。",
                ),
                listOf(osmCopyright, CreditLink(CreditText("ODbL 1.0"), ODBL_URL)),
            ),
            DataSourceCreditEntry(
                "openMapTiles",
                CreditText("OpenMapTiles"),
                CreditText(
                    "The layers of the base map's tiles.",
                    "底圖圖磚的圖層格式。",
                    "ベースマップのタイルのレイヤー構成。",
                ),
                CreditText(
                    "© OpenMapTiles © OpenStreetMap contributors. The tiles' layers follow the OpenMapTiles schema (CC BY 4.0).",
                    "© OpenMapTiles © OpenStreetMap 貢獻者。圖層照 OpenMapTiles 的格式（CC BY 4.0）。",
                    "© OpenMapTiles © OpenStreetMap contributors。タイルのレイヤーは OpenMapTiles スキーマ（CC BY 4.0）に準拠。",
                ),
                listOf(CreditLink(CreditText("OpenMapTiles"), OPENMAPTILES_URL), link("OpenMapTiles schema", "OpenMapTiles 格式", "OpenMapTiles スキーマ", OPENMAPTILES_SCHEMA_URL)),
            ),
            DataSourceCreditEntry(
                "overture",
                CreditText("Overture Maps buildings", "Overture Maps 建物", "Overture Maps の建物"),
                CreditText(
                    "The outlines of the buildings on the 3D maps where OpenStreetMap has none.",
                    "3D 地圖上 OpenStreetMap 沒有的建物外形。",
                    "3D 地図で OpenStreetMap にない建物の形。",
                ),
                CreditText(
                    "© OpenStreetMap contributors, Overture Maps Foundation (overturemaps.org), buildings, release $OVERTURE_BUILDINGS_RELEASE, under the Open Database License (ODbL) 1.0. Its outlines are © OpenStreetMap contributors (ODbL 1.0), Microsoft ML Building Footprints (ODbL 1.0) and, where OpenStreetMap has none, Qian Shi et al., “A first high-quality vector data of buildings in East Asian countries based on a comprehensive large-scale mapping framework”, Zenodo, 2023 (CC BY 4.0).",
                    "© OpenStreetMap 貢獻者，Overture Maps Foundation（overturemaps.org）建物，$OVERTURE_BUILDINGS_RELEASE 版，依開放資料庫授權（ODbL）1.0 使用。外形來自 © OpenStreetMap 貢獻者（ODbL 1.0）、Microsoft ML Building Footprints（ODbL 1.0），OpenStreetMap 沒有的地方來自 Qian Shi 等人〈A first high-quality vector data of buildings in East Asian countries based on a comprehensive large-scale mapping framework〉，Zenodo，2023（CC BY 4.0）。",
                    "© OpenStreetMap contributors、Overture Maps Foundation（overturemaps.org）buildings、リリース $OVERTURE_BUILDINGS_RELEASE、Open Database License（ODbL）1.0 に基づき利用。建物の形は © OpenStreetMap contributors（ODbL 1.0）、Microsoft ML Building Footprints（ODbL 1.0）、OpenStreetMap にない場所は Qian Shi et al.「A first high-quality vector data of buildings in East Asian countries based on a comprehensive large-scale mapping framework」、Zenodo、2023（CC BY 4.0）によります。",
                ),
                listOf(
                    CreditLink(CreditText("Overture Maps"), OVERTURE_URL),
                    link("Overture attribution", "Overture 標示方式", "Overture の帰属表示", OVERTURE_ATTRIBUTION_URL),
                    link("East Asian buildings", "東亞建物資料", "東アジアの建物データ", EAST_ASIAN_BUILDINGS_URL),
                    ccBy,
                ),
            ),
            DataSourceCreditEntry(
                "worldPop",
                CreditText("WorldPop"),
                CreditText(
                    "Where a building's height or a place's population is not recorded, the game's estimate starts from WorldPop's population.",
                    "沒有記載高度的建物或人口，遊戲由 WorldPop 的人口估計。",
                    "高さや人口の記録がない場所は、WorldPop の人口から推計しています。",
                ),
                CreditText(
                    "WorldPop (www.worldpop.org), under the Creative Commons Attribution 4.0 licence (CC BY 4.0).",
                    "WorldPop（www.worldpop.org），依創用 CC 姓名標示 4.0（CC BY 4.0）授權使用。",
                    "WorldPop（www.worldpop.org）、クリエイティブ・コモンズ 表示 4.0 国際ライセンス（CC BY 4.0）に基づき利用。",
                ),
                listOf(CreditLink(CreditText("WorldPop"), WORLDPOP_URL), ccBy),
            ),
            DataSourceCreditEntry(
                "copernicusDem",
                CreditText("Copernicus DEM"),
                CreditText(
                    "The lie of the land where Taiwan's own terrain model does not reach: Penghu, Matsu, Green Island and a patch of the mountains of Miaoli.",
                    "台灣的地形模型沒有涵蓋的地方的地形：澎湖、馬祖、綠島，以及苗栗山區的一小塊。",
                    "台湾の地形モデルがない場所（澎湖、馬祖、緑島、苗栗の山地の一部）の地形。",
                ),
                CreditText(COPERNICUS_DEM_STATEMENT),
                listOf(CreditLink(CreditText("Copernicus DEM"), COPERNICUS_DEM_URL)),
            ),
            DataSourceCreditEntry(
                "esaWorldCover",
                CreditText("ESA WorldCover"),
                CreditText(
                    "What covers the ground outside the towns (forest, fields, grassland, bare ground, wetland) on the 3D map, and where its forests have trees.",
                    "城鎮以外的地面是森林、農田、草地、裸地還是濕地，畫在 3D 地圖上，森林裡也長出樹。",
                    "市街地の外の地表（森林、農地、草地、裸地、湿地）と 3D 地図の森の木。",
                ),
                CreditText(
                    "© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium. ESA WorldCover 10 m 2021 v200, under CC BY 4.0. Simplified for the game.",
                    "© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium。ESA WorldCover 10 m 2021 v200，依 CC BY 4.0 授權使用，為遊戲簡化過。",
                    "© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium。ESA WorldCover 10 m 2021 v200、CC BY 4.0 に基づき利用。ゲーム用に簡略化しています。",
                ),
                listOf(CreditLink(CreditText("ESA WorldCover"), WORLDCOVER_URL), ccBy),
            ),
        ),
    )

    private val taiwan = DataSourceCreditSection(
        CreditSectionId.TAIWAN,
        CreditText("Taiwan", "台灣", "台湾"),
        listOf(
            DataSourceCreditEntry(
                "tdx",
                CreditText("MOTC Transport Data eXchange (TDX)", "交通部運輸資料流通服務平臺（TDX）", "交通部 TDX（台湾）"),
                CreditText(
                    "Taiwan's rail stations, lines, station order, timetables, headways and fares, and its bus and coach routes.",
                    "台灣的軌道車站、路線、站序、時刻、班距與票價，以及公車與客運路線。",
                    "台湾の鉄道駅、路線、駅順、時刻、運転間隔、運賃とバス路線。",
                ),
                CreditText(
                    en = "Ministry of Transportation and Communications, Transport Data eXchange (TDX), 2026: rail stations, lines, station order of lines, line shapes, travel times between stations, headways, station timetables, the High Speed Rail's daily timetable and its origin–destination fares; Taiwan Railway's live train delays, 20 November 2025 to 26 October 2026; city and county bus and highway bus routes, stops, shapes, schedules and fares. " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.en,
                    zh = "交通部運輸資料流通服務平臺（TDX）2026 年軌道車站、路線、路線站序、路線線型、站間行駛時間、班距、車站時刻表、高鐵每日時刻表與高鐵起訖站票價；臺鐵列車即時誤點（2025 年 11 月 20 日至 2026 年 10 月 26 日）；市區與縣市公車、公路客運路線、路線站序、路線線型、班表與票價" + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.zh,
                    ja = "台湾交通部 Transport Data eXchange（TDX）、2026年：鉄道の駅、路線、路線の駅順、路線形状、駅間所要時間、運転間隔、駅時刻表、高鉄の毎日の時刻表と区間運賃。台鉄の列車遅延のリアルタイム情報（2025年11月20日〜2026年10月26日）。市内・県内バスと公路客運の路線、停留所、路線形状、時刻表、運賃。 " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.ja,
                ),
                listOf(CreditLink(CreditText("TDX"), TDX_URL), openGovernmentLicense),
            ),
            DataSourceCreditEntry(
                "taiwanOpenData",
                CreditText("Government Open Data Platform", "政府資料開放平臺", "政府資料開放平臺（台湾）"),
                CreditText(
                    "How many people live and work round a station on Taiwan's map, and how dear the land is.",
                    "台灣地圖上車站周圍住多少人、多少人在那裡上班，以及土地的價格。",
                    "台湾の地図で駅の周りに住み働く人の数と地価。",
                ),
                CreditText(
                    en = "Ministry of the Interior, Department of Statistics: population of the basic statistical areas (December 2024) and their boundaries; Ministry of the Interior, Department of Household Registration: households and population by village (December 2020); Directorate-General of Budget, Accounting and Statistics: the 2020 Population and Housing Census and the 2021 Industry, Commerce and Service Census; Ministry of the Interior, Department of Land Administration: real-price registry of real estate transactions, sales of 2021 to 2026. Used under the Open Government Data License, version 1.0. " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.en,
                    zh = "內政部統計處「統計區人口統計_最小統計區」（113 年 12 月）與「最小統計區圖」、內政部戶政司「村里戶數、單一年齡人口」（109 年 12 月）、行政院主計總處「109 年人口及住宅普查」與「110 年工業及服務業普查」、內政部地政司「不動產買賣實價登錄批次資料」（110 至 115 年的買賣），依「政府資料開放授權條款第 1 版」使用。" + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.zh,
                    ja = "内政部統計処：基本統計区の人口（2024年12月）と境界。内政部戸政司：村里別の世帯数と人口（2020年12月）。行政院主計総処：2020年人口及住宅普査と2021年工業及服務業普査。内政部地政司：不動産取引の実価登録（2021〜2026年の売買）。Open Government Data License, version 1.0 に基づき利用。 " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.ja,
                ),
                listOf(link("Statistical areas' population", "統計區人口統計", "統計区人口", "https://data.gov.tw/dataset/18681"), openGovernmentLicense),
            ),
            DataSourceCreditEntry(
                "moiTerrain",
                CreditText("Taiwan's terrain (MOI DTM)", "台灣的地形（內政部 DTM）", "台湾の地形（内政部 DTM）"),
                CreditText(
                    "How high the ground is on Taiwan's main island, the islets beside it and Kinmen, the hillsides too steep to build on, and the shaded hills of the base map.",
                    "台灣本島、鄰近小島與金門的地面高低、不能新蓋的陡坡，以及底圖上山的陰影。",
                    "台湾本島、周辺の島、金門の地面の高さ、建設できない急斜面とベースマップの陰影。",
                ),
                CreditText(
                    en = "Department of Land Administration, Ministry of the Interior, 2026: the 2026 edition of the 20-metre grid digital terrain model (DTM) of the whole of Taiwan. " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.en,
                    zh = "內政部地政司 2026 年「2026年版全臺灣20公尺網格數值地形模型DTM資料」" + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.zh,
                    ja = "台湾内政部地政司、2026年：「2026年版全台湾20公尺網格数値地形模型DTM資料」（台湾全域20mメッシュ数値地形モデル）。 " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.ja,
                ),
                listOf(link("The dataset", "資料集", "データセット", MOI_TERRAIN_URL), openGovernmentLicense),
            ),
        ),
    )

    private val hongKong = DataSourceCreditSection(
        CreditSectionId.HONG_KONG,
        CreditText("Hong Kong", "香港", "香港"),
        listOf(
            DataSourceCreditEntry(
                "hongKongMtr",
                CreditText("MTR open data", "港鐵開放資料", "MTR オープンデータ"),
                CreditText(
                    "The MTR's lines and stations, their names and codes, and the trains' headways and running times.",
                    "港鐵的路綫與車站、站名與代號，以及列車的班距與行車時間。",
                    "MTR の路線と駅、駅名と駅コード、列車の運転間隔と所要時間。",
                ),
                CreditText(
                    "Track, station positions, platforms, station names, bridges, tunnels and line colours: © OpenStreetMap contributors, ODbL 1.0. Station names and order are checked against, and station codes come from, MTR Corporation Limited's open data on DATA.GOV.HK (MTR Lines and Stations), used under DATA.GOV.HK's Terms and Conditions of Use. Headways and running times: worked out from MTR's Next Train open data on DATA.GOV.HK, November 2026. The intellectual property rights in the MTR data belong to MTR Corporation Limited. The game is not affiliated with MTR Corporation Limited or the Hong Kong SAR Government.",
                    "軌道、車站位置、月台、站名、橋梁、隧道與路綫色：© OpenStreetMap 貢獻者，ODbL 1.0。站名與站序用香港鐵路有限公司在「資料一線通」（DATA.GOV.HK）公開的「港鐵路綫及車站」資料核對，車站代號取自該資料，依「資料一線通」的使用條款及條件使用。班距與行車時間：由港鐵在「資料一線通」公開的「下一班列車」資料（2026 年 11 月）算出。港鐵資料的知識產權屬香港鐵路有限公司所有。本遊戲與香港鐵路有限公司、香港特別行政區政府沒有任何關係。",
                    "線路、駅の位置、ホーム、駅名、橋、トンネル、路線色：© OpenStreetMap contributors, ODbL 1.0。駅名と駅順は DATA.GOV.HK で公開されている MTR Corporation Limited のオープンデータ（MTR Lines and Stations）で照合し、駅コードもこれによります。DATA.GOV.HK の利用規約に基づき利用。運転間隔と所要時間：DATA.GOV.HK の MTR Next Train オープンデータ（2026年11月）から算出。MTRデータの知的財産権は MTR Corporation Limited に帰属します。本ゲームは MTR Corporation Limited および香港特別行政区政府とは関係ありません。",
                ),
                listOf(dataGovHkTerms, osmCopyright),
            ),
            DataSourceCreditEntry(
                "hongKongPeople",
                CreditText("Census and Statistics Department, Planning Department", "政府統計處、規劃署", "政府統計処・計画署"),
                CreditText(
                    "How many people live and work round each station on Hong Kong's map.",
                    "香港地圖上每座車站周圍住了多少人、有多少人在那裡上班。",
                    "香港の地図で各駅の周りに住み働く人の数。",
                ),
                CreditText(
                    "Residents: 2021 Population Census, Census and Statistics Department. Jobs: Quarterly Survey of Employment and Vacancies, 2021, Census and Statistics Department. Tertiary Planning Units and land use: Planning Department. All Government of the Hong Kong SAR, via DATA.GOV.HK and the CSDI Portal (Common Spatial Data Infrastructure), used under their Terms and Conditions of Use. Spread over the homes and workplaces for the game.",
                    "住的人：2021 年人口普查，政府統計處。上班的人：2021 年就業及職位空缺按季統計調查，政府統計處。小規劃統計區與土地用途：規劃署。都是香港特別行政區政府的資料，經「資料一線通」（DATA.GOV.HK）與空間數據共享平台（CSDI）提供，依兩者的使用條款使用；為遊戲分配到住宅與工作的地方。",
                    "居住者：2021年人口センサス、政府統計処。就業者：2021年 Quarterly Survey of Employment and Vacancies、政府統計処。小規劃統計区（TPU）と土地利用：規劃署。いずれも香港特別行政区政府のデータで、DATA.GOV.HK と CSDI Portal（Common Spatial Data Infrastructure）経由、それぞれの利用規約に基づき利用。ゲーム用に住宅と職場へ配分しています。",
                ),
                listOf(dataGovHkTerms, csdiTerms),
            ),
            DataSourceCreditEntry(
                "hongKongLandsD",
                CreditText("Lands Department (CSDI Portal)", "地政總署（空間數據共享平台）", "地政総署（CSDI ポータル）"),
                CreditText(
                    "Hong Kong's terrain, its buildings' outlines and heights, the 3D pedestrian network's footbridges and street levels, and its place names.",
                    "香港的地形、建物外形與高度、三維行人道路網的天橋與街道高度，以及地名。",
                    "香港の地形、建物の形と高さ、3D 歩行者ネットワークの歩道橋と道路の高さ、地名。",
                ),
                CreditText(
                    "Digital Terrain Model, Building data, 3D Visualisation Map, 3D Pedestrian Network and GeoInfo Place Name: Lands Department; 18 District Boundaries: Home Affairs Department. All Government of the Hong Kong SAR, via the CSDI Portal (Common Spatial Data Infrastructure), used under the CSDI Portal and DATA.GOV.HK Terms and Conditions of Use; the Government and the departments keep their intellectual property rights in the data.",
                    "數碼地形模型、建築物資料、三維視像化地圖、三維行人道路網與地方名稱：地政總署；地方行政區分界：民政事務總署。都是香港特別行政區政府的資料，經空間數據共享平台（CSDI）提供，依空間數據共享平台及「資料一線通」（DATA.GOV.HK）的使用條款及條件使用；資料的智慧財產權屬香港特別行政區政府與相關部門。",
                    "Digital Terrain Model、Building data、3D Visualisation Map、3D Pedestrian Network、地名データ（GeoInfo Place Name）：地政総署。18区境界：民政事務総署。いずれも香港特別行政区政府のデータで、CSDI Portal（Common Spatial Data Infrastructure）経由、CSDI Portal および DATA.GOV.HK の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および関係機関に帰属します。",
                ),
                listOf(csdiTerms, dataGovHkTerms),
            ),
        ),
    )

    private val japanCommon = listOf(
        DataSourceCreditEntry(
            "mlitRailway",
            CreditText("National Land Numerical Information (Railway Data)", "國土數值情報（鐵道資料）", "国土数値情報（鉄道データ）"),
            CreditText(
                "The stations and their Japanese names.",
                "車站與日文站名。",
                "駅と駅名。",
            ),
            CreditText(
                en = "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 ($MLIT_RAILWAY_LINE).",
                zh = "車站與日文站名：$MLIT_RAILWAY_LINE，CC BY 4.0。",
                ja = "駅と駅名：$MLIT_RAILWAY_LINE（CC BY 4.0）。",
            ),
            listOf(ksjAgreement, ccBy),
        ),
        DataSourceCreditEntry(
            "gsi",
            CreditText("Geospatial Information Authority of Japan", "日本國土地理院", "国土地理院"),
            CreditText(
                "How high the ground is, the hill shading and the roads' levels, and track centrelines checked against its vector tiles.",
                "地面高低、山的陰影與道路高度，軌道中心線也以它的向量圖磚校準。",
                "地面の高さ、陰影、道路の高さと、ベクトルタイルで整えた線路の中心線。",
            ),
            CreditText(
                en = "Made by processing the Geospatial Information Authority of Japan's elevation tiles ($GSI_ELEVATION_LINE); track centrelines aligned with its Optimized Vector Tiles ($GSI_VECTOR_LINE). Under the Public Data License 1.0 (PDL 1.0).",
                zh = "$GSI_ELEVATION_LINE（以日本國土地理院的標高圖磚加工製作）；軌道中心線以$GSI_VECTOR_LINE。依公共資料授權 1.0（PDL 1.0）使用。",
                ja = "$GSI_ELEVATION_LINE。線路の中心線は$GSI_VECTOR_LINE。公共データ利用規約 第1.0版（PDL1.0）に基づき利用。",
            ),
            listOf(gsiTerms),
        ),
        DataSourceCreditEntry(
            "eStat",
            CreditText("e-Stat (Population Census, Economic Census)", "e-Stat（國勢調查、經濟普查）", "政府統計の総合窓口（e-Stat）"),
            CreditText(
                "Where people live and work, and the municipality and ward boundaries.",
                "人住在哪裡、在哪裡上班，以及市區町村與行政區的邊界。",
                "人が住み働く場所と、市区町村・行政区の境界。",
            ),
            CreditText(
                en = "Made by processing the 2020 Population Census and the 2021 Economic Census for Business Activity, 500 m grids, and the 2020 Population Census small-area boundaries (Statistics Bureau, Ministry of Internal Affairs and Communications), from e-Stat, the portal site of official statistics of Japan ($ESTAT_LINE). Each 500 m cell's people and workers are spread evenly over it.",
                zh = "$ESTAT_LINE（以日本總務省統計局 2020 年國勢調查與 2021 年經濟普查的 500 公尺網格及小地域邊界加工製作，資料取自政府統計入口網站 e-Stat）。每個 500 公尺格的人與上班的人平均分在格內。",
                ja = "$ESTAT_LINE。各 500 m メッシュの人口と従業者はメッシュ内に均等に配分。",
            ),
            listOf(estatTerms),
        ),
        DataSourceCreditEntry(
            "japanPlaceCodes",
            CreditText("Municipal codes, postal data and Wikidata", "地方公共團體代碼、郵遞區號資料與 Wikidata", "地方公共団体コード・郵便番号データ・Wikidata"),
            CreditText(
                "Municipality names and readings, locality romanizations and multilingual labels.",
                "市區町村名稱與讀音、地名羅馬字與多語對照。",
                "市区町村名と読み、地名のローマ字表記と多言語表記。",
            ),
            CreditText(
                "Municipal codes and readings: Ministry of Internal Affairs and Communications (PDL 1.0). Locality romanizations: Japan Post postal code data. Multilingual labels: Wikidata (CC0).",
                "地方公共團體代碼與讀音：總務省（PDL 1.0）。地名羅馬字：日本郵便郵遞區號資料。多語對照：Wikidata（CC0）。",
                "地方公共団体コードと読み：総務省（PDL1.0）。地名のローマ字：日本郵便 郵便番号データ。多言語表記：Wikidata（CC0）。",
            ),
            listOf(
                link("MIC municipal codes", "總務省地方公共團體代碼", "総務省 地方公共団体コード", MIC_CODES_URL),
                link("Japan Post postal data", "日本郵便郵遞區號資料", "日本郵便 郵便番号データ", JAPAN_POST_URL),
                CreditLink(CreditText("Wikidata"), WIKIDATA_URL),
                CreditLink(CreditText("CC0 1.0"), CC0_URL),
            ),
        ),
    )

    private val kyushu = DataSourceCreditSection(
        CreditSectionId.KYUSHU,
        CreditText("Kyushu and Yamaguchi", "九州與山口", "九州・山口"),
        japanCommon + listOf(
            DataSourceCreditEntry(
                "plateauKyushu",
                CreditText("Project PLATEAU (Kyushu)", "Project PLATEAU（九州）", "Project PLATEAU（九州）"),
                CreditText(
                    "Measured building heights, and the 3D shapes of Kokura, Kurume, Takeo-Onsen, Tosu and Sasebo stations.",
                    "實測的樓高，以及小倉、久留米、武雄溫泉、鳥栖與佐世保車站的造型。",
                    "実測の建物の高さと、小倉・久留米・武雄温泉・鳥栖・佐世保駅の形。",
                ),
                CreditText(
                    en = "$PLATEAU_LINE. $PLATEAU_KYUSHU_LINES. Under the Public Data License 1.0 (PDL 1.0).",
                    zh = "$PLATEAU_LINE。${PLATEAU_KYUSHU_LINES.replace(". ", "。")}。依公共資料授權 1.0（PDL 1.0）使用。",
                    ja = "$PLATEAU_LINE。${PLATEAU_KYUSHU_LINES.replace(". ", "。")}。公共データ利用規約 第1.0版（PDL1.0）に基づき利用。",
                ),
                listOf(plateauPolicy),
            ),
            DataSourceCreditEntry(
                "kumamotoTram",
                CreditText("Kumamoto City Tram GTFS-JP", "熊本市電 GTFS-JP", "熊本市電 GTFS-JP"),
                CreditText(
                    "The Kumamoto City Tram's stops, their names and its real timetable.",
                    "熊本市電的電車站、站名與真實時刻表。",
                    "熊本市電の電停、電停名と実際の時刻表。",
                ),
                CreditText(
                    "Stops, their names and the timetable: Kumamoto City Transportation Bureau's GTFS data (熊本市交通局), CC BY 2.1 JP, changed for the game. The game is not affiliated with the Kumamoto City Transportation Bureau.",
                    "電車站、站名與時刻表：熊本市交通局的 GTFS 資料，CC BY 2.1 JP，為遊戲改過。本遊戲與熊本市交通局沒有任何關係。",
                    "電停、電停名、時刻表：熊本市交通局の GTFS データ（CC BY 2.1 JP）をゲーム用に加工。本ゲームは熊本市交通局とは関係ありません。",
                ),
                listOf(CreditLink(CreditText("CC BY 2.1 JP"), "https://creativecommons.org/licenses/by/2.1/jp/")),
            ),
        ),
    )

    private val kansai = DataSourceCreditSection(
        CreditSectionId.KANSAI,
        CreditText("Kansai", "關西", "関西"),
        japanCommon + listOf(
            DataSourceCreditEntry(
                "plateauKansai",
                CreditText("Project PLATEAU (Osaka, Kyoto)", "Project PLATEAU（大阪、京都）", "Project PLATEAU（大阪・京都）"),
                CreditText(
                    "Measured building heights and the 3D shapes of landmark buildings in Osaka and Kyoto.",
                    "大阪與京都的實測樓高與地標建物造型。",
                    "大阪・京都の実測の建物の高さとランドマークの形。",
                ),
                CreditText(
                    en = "$PLATEAU_LINE. $PLATEAU_KANSAI_LINES. Under the Public Data License 1.0 (PDL 1.0).",
                    zh = "$PLATEAU_LINE。${PLATEAU_KANSAI_LINES.replace(". ", "。")}。依公共資料授權 1.0（PDL 1.0）使用。",
                    ja = "$PLATEAU_LINE。${PLATEAU_KANSAI_LINES.replace(". ", "。")}。公共データ利用規約 第1.0版（PDL1.0）に基づき利用。",
                ),
                listOf(plateauPolicy),
            ),
        ),
    )

    private val rovaniemi = DataSourceCreditSection(
        CreditSectionId.ROVANIEMI,
        CreditText("Rovaniemi", "羅瓦涅米", "ロヴァニエミ"),
        listOf(
            DataSourceCreditEntry(
                "digitraffic",
                CreditText("Fintraffic / Digitraffic"),
                CreditText(
                    "Every passenger train of a week in December at its real times, the station codes and names.",
                    "十二月一週裡每一班客車的真實時刻、車站代號與站名。",
                    "12 月の 1 週間の全旅客列車の実際の時刻、駅コードと駅名。",
                ),
                CreditText(
                    en = "Timetables, station codes and station names: $DIGITRAFFIC_SOURCE_LINE. The game is not affiliated with Fintraffic or VR Group.",
                    zh = "時刻、車站代號與站名：$DIGITRAFFIC_SOURCE_LINE（來源 Fintraffic／digitraffic.fi，授權 CC 4.0 BY）。本遊戲與 Fintraffic、芬蘭國鐵（VR Group）沒有任何關係。",
                    ja = "時刻、駅コード、駅名：$DIGITRAFFIC_SOURCE_LINE。本ゲームは Fintraffic および VR Group とは関係ありません。",
                ),
                listOf(link("Digitraffic licence", "Digitraffic 授權", "Digitraffic ライセンス", DIGITRAFFIC_TERMS_URL)),
            ),
            DataSourceCreditEntry(
                "mml",
                CreditText("National Land Survey of Finland (MML)", "芬蘭國土測量局（MML）", "フィンランド国土調査局（MML）"),
                CreditText(
                    "The buildings' outlines and heights, how high the ground is and the hill shading.",
                    "建物的外形與高度、地面高低與山的陰影。",
                    "建物の形と高さ、地面の高さと陰影。",
                ),
                CreditText(
                    "Contains data from the National Land Survey of Finland Topographic Database and Buildings 3D (2022), Elevation model 10 m, 08/2023 and Elevation model 2 m, 08/2023, under the Creative Commons Attribution 4.0 licence.",
                    "含芬蘭國土測量局（Maanmittauslaitos）地形資料庫與 3D 建物（2022）、10 公尺高程模型 2023 年 8 月與 2 公尺高程模型 2023 年 8 月的資料，依創用 CC 姓名標示 4.0 授權使用。",
                    "フィンランド国土調査局（Maanmittauslaitos）の地形データベースと 3D 建物（2022年）、標高モデル 10 m（2023年8月）、標高モデル 2 m（2023年8月）のデータを含みます（クリエイティブ・コモンズ 表示 4.0 国際ライセンス）。",
                ),
                listOf(mmlLicence, ccBy),
            ),
            DataSourceCreditEntry(
                "statisticsFinland",
                CreditText("Statistics Finland and Väylävirasto Digiroad", "芬蘭統計局與交通基礎設施局 Digiroad", "フィンランド統計局・Väylävirasto Digiroad"),
                CreditText(
                    "Where people live and work, and how the roads rise and fall.",
                    "人住在哪裡、在哪裡上班，以及道路的起伏。",
                    "人が住み働く場所と、道路の起伏。",
                ),
                CreditText(
                    "Source: Statistics Finland, Population grid data 1 km × 1 km 2025 and Paavo – Open data by postal code area 2025, under the Creative Commons Attribution 4.0 licence; spread over the map's buildings. Source: Väylävirasto (Finnish Transport Infrastructure Agency) / Digiroad (CC BY 4.0). Smoothed along each street.",
                    "資料來源：芬蘭統計局（Statistics Finland）1 公里人口格網 2025 年、郵遞區開放統計 Paavo 2025 年，依創用 CC 姓名標示 4.0 授權使用；已依地圖上的建物細分。資料來源：芬蘭交通基礎設施局（Väylävirasto）／Digiroad（CC BY 4.0）。沿道路中心線平滑過。",
                    "出典：フィンランド統計局（Statistics Finland）Population grid data 1 km × 1 km 2025 および Paavo – Open data by postal code area 2025、クリエイティブ・コモンズ 表示 4.0 国際ライセンスに基づき利用。地図上の建物に配分しています。出典：フィンランド運輸インフラ庁（Väylävirasto）／Digiroad（CC BY 4.0）。各道路に沿って平滑化しています。",
                ),
                listOf(CreditLink(CreditText("Digiroad"), DIGIROAD_URL), ccBy),
            ),
        ),
    )

    private val openSource = DataSourceCreditSection(
        CreditSectionId.OPEN_SOURCE,
        CreditText("Open-source software", "開放原始碼軟體", "オープンソースソフトウェア"),
        listOf(
            DataSourceCreditEntry(
                "maplibre",
                CreditText("MapLibre Native Android"),
                CreditText("Draws the 2D map.", "繪製 2D 地圖。", "2D 地図を描画。"),
                CreditText(
                    "Copyright (c) 2021 MapLibre contributors, (c) 2018-2021 MapTiler.com, (c) 2014-2020 Mapbox, under the BSD 2-Clause License.",
                    "Copyright (c) 2021 MapLibre contributors, (c) 2018-2021 MapTiler.com, (c) 2014-2020 Mapbox，依 BSD 2-Clause License 授權使用。",
                    "Copyright (c) 2021 MapLibre contributors, (c) 2018-2021 MapTiler.com, (c) 2014-2020 Mapbox、BSD 2-Clause License に基づき利用。",
                ),
                listOf(CreditLink(CreditText("MapLibre Native"), MAPLIBRE_URL)),
                listOf(MAPLIBRE_BSD),
            ),
            DataSourceCreditEntry(
                "filament",
                CreditText("Google Filament"),
                CreditText("Draws the 3D map.", "繪製 3D 地圖。", "3D 地図を描画。"),
                CreditText(
                    "Copyright (C) Google LLC, under the Apache License 2.0.",
                    "Copyright (C) Google LLC，依 Apache License 2.0 授權使用。",
                    "Copyright (C) Google LLC、Apache License 2.0 に基づき利用。",
                ),
                listOf(CreditLink(CreditText("Filament"), FILAMENT_URL)),
                listOf(APACHE_2),
            ),
            DataSourceCreditEntry(
                "notoSans",
                CreditText("Noto Sans"),
                CreditText("The base map's labels.", "底圖的文字。", "ベースマップのラベル。"),
                CreditText(
                    "© The Noto Project Authors, under the SIL Open Font License 1.1.",
                    "© The Noto Project Authors，依 SIL Open Font License 1.1 授權使用。",
                    "© The Noto Project Authors、SIL Open Font License 1.1 に基づき利用。",
                ),
                listOf(CreditLink(CreditText("Noto Sans"), NOTO_SANS_URL)),
                listOf(NOTO_SANS_OFL),
            ),
            DataSourceCreditEntry(
                "androidx",
                CreditText("AndroidX, Jetpack Compose and Kotlin", "AndroidX、Jetpack Compose 與 Kotlin", "AndroidX、Jetpack Compose、Kotlin"),
                CreditText("The app's screens and code.", "App 的畫面與程式。", "アプリの画面とコード。"),
                CreditText(
                    "Copyright The Android Open Source Project and JetBrains s.r.o., under the Apache License 2.0.",
                    "Copyright The Android Open Source Project and JetBrains s.r.o.，依 Apache License 2.0 授權使用。",
                    "Copyright The Android Open Source Project and JetBrains s.r.o.、Apache License 2.0 に基づき利用。",
                ),
                listOf(CreditLink(CreditText("AndroidX"), ANDROIDX_URL)),
                listOf(APACHE_2),
            ),
            DataSourceCreditEntry(
                "swiftRuntime",
                CreditText("Swift Runtime & FoundationEssentials"),
                CreditText("Runs the game's rules.", "執行遊戲的規則。", "ゲームのルールを実行。"),
                CreditText(
                    "Copyright (c) 2014 - 2026 Apple Inc. and the Swift project authors, under the Apache License 2.0 with Runtime Library Exception.",
                    "Copyright (c) 2014 - 2026 Apple Inc. and the Swift project authors，依 Apache License 2.0 with Runtime Library Exception 授權使用。",
                    "Copyright (c) 2014 - 2026 Apple Inc. and the Swift project authors、Apache License 2.0 with Runtime Library Exception に基づき利用。",
                ),
                listOf(CreditLink(CreditText("Swift"), SWIFT_URL)),
                listOf(SWIFT_RUNTIME_EXCEPTION),
            ),
            DataSourceCreditEntry(
                "libcxx",
                CreditText("Android NDK libc++ (libc++_shared)"),
                CreditText("The C++ library the native code runs on.", "原生程式使用的 C++ 函式庫。", "ネイティブコードの C++ ライブラリ。"),
                CreditText(
                    "The LLVM Project, under the Apache License 2.0 with LLVM Exceptions.",
                    "The LLVM Project，依 Apache License 2.0 with LLVM Exceptions 授權使用。",
                    "The LLVM Project、Apache License 2.0 with LLVM Exceptions に基づき利用。",
                ),
                listOf(CreditLink(CreditText("LLVM"), LLVM_URL)),
                listOf(LLVM_EXCEPTION),
            ),
            // Decision 1957: as iOS's bundledLicences lists them, one row and one text for the three.
            DataSourceCreditEntry(
                "mitNotices",
                CreditText("Mini Tokyo 3D, ImmersiveMap, Slop New York"),
                CreditText(
                    "Parts of the game's 3D maps, train movement and stations are based on these projects.",
                    "遊戲的 3D 地圖、列車行駛與車站，有一部分以這些專案為基礎。",
                    "ゲームの 3D 地図、列車の動き、駅の一部は、これらのプロジェクトをもとにしています。",
                ),
                CreditText(
                    "$MIT_COPYRIGHTS, each under the MIT License.",
                    "$MIT_COPYRIGHTS，都依 MIT 授權使用。",
                    "$MIT_COPYRIGHTS、いずれも MIT License に基づき利用。",
                ),
                listOf(
                    CreditLink(CreditText("Mini Tokyo 3D"), MINI_TOKYO_3D_URL),
                    CreditLink(CreditText("ImmersiveMap"), IMMERSIVE_MAP_URL),
                    CreditLink(CreditText("Slop New York"), SLOP_NEW_YORK_URL),
                ),
                listOf(MIT_NOTICES),
            ),
        ),
    )

    /** Every section in its fixed order: the map and terrain, the five maps' regions, the bundled software. */
    val sections: List<DataSourceCreditSection> = listOf(global, taiwan, hongKong, kyushu, kansai, rovaniemi, openSource)

    fun section(id: CreditSectionId): DataSourceCreditSection = sections.first { it.id == id }

    /** The region section of GameCore's region id; Taiwan's for none (the bundled map and demo are Taiwan's). */
    fun regionSectionId(regionId: String?): CreditSectionId = when (RegionalBasemapMap.of(regionId)) {
        RegionalBasemapMap.HONG_KONG -> CreditSectionId.HONG_KONG
        RegionalBasemapMap.KYUSHU -> CreditSectionId.KYUSHU
        RegionalBasemapMap.KANSAI -> CreditSectionId.KANSAI
        RegionalBasemapMap.ROVANIEMI -> CreditSectionId.ROVANIEMI
        RegionalBasemapMap.TAIWAN, null -> CreditSectionId.TAIWAN
    }

    /** The sections with the active map's region first, then the rest in their order. */
    fun orderedFor(regionId: String?): List<DataSourceCreditSection> {
        val active = regionSectionId(regionId)
        return listOf(section(active)) + sections.filter { it.id != active }
    }

    /** iOS's `map3DPhoto`, per region: the short credit in the 3D map's corner. */
    fun map3DCorner(regionId: String?, language: CreditLanguage): String = when (regionSectionId(regionId)) {
        CreditSectionId.HONG_KONG -> CreditText(
            "© OpenStreetMap · Overture Maps · LandsD / CSDI",
            "© OpenStreetMap · Overture Maps · 地政總署 / CSDI",
            "© OpenStreetMap · Overture Maps · 地政総署 / CSDI",
        )
        CreditSectionId.KYUSHU, CreditSectionId.KANSAI -> CreditText(
            "© OpenStreetMap · GSI · PLATEAU · Overture Maps",
            "© OpenStreetMap · 國土地理院 · PLATEAU · Overture Maps",
            "© OpenStreetMap · 国土地理院 · PLATEAU · Overture Maps",
        )
        CreditSectionId.ROVANIEMI -> CreditText("© OpenStreetMap · MML · Fintraffic")
        else -> CreditText(
            "© OpenStreetMap · Overture Maps · MOI DTM · Copernicus DEM · © ESA WorldCover · MOTC TDX",
            "© OpenStreetMap · Overture Maps · 內政部 DTM · Copernicus DEM · © ESA WorldCover · 交通部 TDX",
            "© OpenStreetMap · Overture Maps · 内政部 DTM · Copernicus DEM · © ESA WorldCover · 交通部 TDX",
        )
    }.of(language)

    /**
     * The 2D style's `sources.terrain.attribution` (MapLibre's attribution
     * dialog) for the region's hill shading. Taiwan's is written into the
     * bundled `assets/basemap/style-*.json`; [io.github.a91453.railwaygame.TrainMapStyleRewriter]
     * writes the others.
     */
    fun terrainAttribution(regionId: String?): String = when (regionSectionId(regionId)) {
        CreditSectionId.HONG_KONG ->
            """<a href="$CSDI_TERMS_URL">© Lands Department, HKSAR Government (CSDI)</a>"""
        CreditSectionId.KYUSHU, CreditSectionId.KANSAI ->
            """<a href="$GSI_TERMS_URL">$GSI_ELEVATION_LINE</a>"""
        CreditSectionId.ROVANIEMI ->
            """<a href="$MML_LICENCE_URL">© National Land Survey of Finland (MML), CC BY 4.0</a>"""
        else ->
            """<a href="$MOI_TERRAIN_URL">MOI DTM</a> <a href="$OPEN_GOVERNMENT_LICENSE_URL">(Open Government Data License 1.0)</a> <a href="$COPERNICUS_DEM_URL">Copernicus DEM</a>"""
    }
}
