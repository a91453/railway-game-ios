package io.github.a91453.railwaygame.data

import io.github.a91453.railwaygame.RegionalBasemapMap
import io.github.a91453.railwaygame.ui.panels.SUPPORT_EMAIL

/**
 * Decision 1762: where the game's real-world data comes from, the licences it
 * is used under and the open-source software the app bundles, as iOS's
 * `DataSourceCredits` (Sources/GamePresentation/DataSourceCredits*.swift) says
 * them. The notices a licence asks to be written as they are (Taiwan's Open
 * Government Data License sentence, the Copernicus DEM statement, Digitraffic's
 * source line, the Japanese 「…を加工して作成」 lines) are kept word for word;
 * every other notice is written in all three languages (decision 1957).
 * Decision 1973: the maps outside Taiwan are iOS's entries one by one, each map
 * in a file of its own as there ([HongKongCredits], [KyushuCredits],
 * [KansaiCredits], [RovaniemiCredits]).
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

enum class CreditSectionId { GLOBAL, TAIWAN, HONG_KONG, KYUSHU, KANSAI, ROVANIEMI, SOUNDS, OPEN_SOURCE }

data class DataSourceCreditSection(
    val id: CreditSectionId,
    val title: CreditText,
    val credits: List<DataSourceCreditEntry>,
    /** Decision 1973: a note under the credits that concerns all of them, as iOS's section footers. */
    val footer: CreditText? = null,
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
    const val CIVIL_AVIATION_URL = "https://www.caa.gov.tw"
    const val DIGITRAFFIC_TERMS_URL = "https://www.digitraffic.fi/en/terms-of-service/"
    const val MML_LICENCE_URL = "https://www.maanmittauslaitos.fi/en/opendata-licence-cc40"
    const val DIGIROAD_URL = "https://vayla.fi/en/transport-network/data/digiroad"
    const val MAPLIBRE_URL = "https://github.com/maplibre/maplibre-native"
    const val FILAMENT_URL = "https://github.com/google/filament"
    const val NOTO_SANS_URL = "https://notofonts.github.io"
    const val EARCUT_URL = "https://github.com/mapbox/earcut"
    const val PLAY_CORE_TERMS_URL = "https://developer.android.com/guide/playcore/license"
    const val ANDROID_SDK_TERMS_URL = "https://developer.android.com/studio/terms.html"
    const val ANDROIDX_URL = "https://developer.android.com/jetpack/androidx"
    const val SWIFT_URL = "https://www.swift.org"
    const val LLVM_URL = "https://llvm.org"
    const val MINI_TOKYO_3D_URL = "https://github.com/nagix/mini-tokyo-3d"
    const val IMMERSIVE_MAP_URL = "https://github.com/artembobkin/ImmersiveMap"
    const val SLOP_NEW_YORK_URL = "https://github.com/mrdoob/slop-newyork"
    const val HASH_WITHOUT_SINE_URL = "https://www.shadertoy.com/view/4djSRW"

    /** The sentence the Open Government Data License, version 1.0, asks to follow the provider, year and dataset (its annex). */
    val TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION = CreditText(
        en = "This open data is released to the public under the Open Government Data License, version 1.0; users may use it provided they comply with the terms of the licence.",
        zh = "（此開放資料依政府資料開放授權條款（Open Government Data License）第 1 版進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。）",
        ja = "This open data is released to the public under the Open Government Data License, version 1.0; users may use it provided they comply with the terms of the licence. （此開放資料依政府資料開放授權條款（Open Government Data License）第 1 版進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。）",
    )

    /** The Copernicus DEM licence's statement, word for word (one language: the licence's own). */
    const val COPERNICUS_DEM_STATEMENT =
        "Copernicus DEM GLO-30 (Matsu: GLO-90). Produced using Copernicus WorldDEM-30 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved. The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus WorldDEM-30."

    /**
     * Decision 1973: iOS's `japanProcessingNote`. Japan's Public Data License
     * 1.0 (1.1.2) asks that processed data say who processed it and not be
     * shown as the government's own.
     */
    val JAPAN_PROCESSING_NOTE = CreditText(
        "The data above marked 「…を加工して作成」 (made by processing) were processed by the developer of this game for use in it. The processed data are not the work of the Government of Japan or the other publishers, who do not vouch for them.",
        "上方標示「…を加工して作成」的資料，由本遊戲的開發者加工。加工後的資料不是日本政府或其他提供者的作品，他們也不為其內容背書。",
        "上記で「…を加工して作成」と記したデータは、本ゲームの開発者がゲーム用に加工したものです。加工後のデータは国その他の提供者が作成したものではなく、提供者がその内容を保証するものでもありません。",
    )

    /** Digitraffic's required source line, word for word. */
    const val DIGITRAFFIC_SOURCE_LINE = "Source: Fintraffic / digitraffic.fi, license CC 4.0 BY"

    /** Decision 1799 & 1815: Overture Maps buildings release (Taiwan and Kyushu, aligned with iOS). */
    const val OVERTURE_BUILDINGS_RELEASE = "2026-12-16.0"

    /** The National Land Numerical Information railway data's required line (CC BY 4.0). */
    const val MLIT_RAILWAY_LINE = "「国土数値情報（鉄道データ）」（国土交通省）を加工して作成"

    /** The GSI elevation tiles' required line (PDL 1.0). */
    const val GSI_ELEVATION_LINE = "国土地理院の標高タイルを加工して作成"

    /** PLATEAU's required line. */
    const val PLATEAU_LINE = "「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成"

    /** e-Stat's required line. */
    const val ESTAT_LINE = "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成"

    // The licence texts the app carries (assets/licenses/).
    val NOTO_SANS_OFL = BundledLicense("notoSansOfl", "SIL Open Font License 1.1 (Noto Sans)", "licenses/NotoSans-OFL.txt")
    val MAPLIBRE_BSD = BundledLicense("maplibreBsd", "BSD 2-Clause (MapLibre Native)", "licenses/MapLibre-BSD-2-Clause.txt")
    val APACHE_2 = BundledLicense("apache2", "Apache License 2.0", "licenses/Apache-2.0.txt")
    val SWIFT_RUNTIME_EXCEPTION = BundledLicense("swiftRuntime", "Apache License 2.0 with Runtime Library Exception (Swift)", "licenses/Swift-Runtime-Exception.txt")
    val LLVM_EXCEPTION = BundledLicense("llvmException", "Apache License 2.0 with LLVM Exceptions (libc++)", "licenses/LLVM-Exception.txt")

    /** Decision 1957 & 2465: the MIT projects' copyright notices and the licence, the same file as iOS's (decision 1869). */
    val MIT_NOTICES = BundledLicense("mitNotices", "Mini Tokyo 3D, ImmersiveMap, Slop New York, Hash without Sine", "licenses/MIT-notices.txt")

    /** Decision 2381: Map3DRealGroundEngine's Earcut is a port of it; the iOS app's file (decision 1799), copied in by the build. */
    val EARCUT_ISC = BundledLicense("earcutIsc", "ISC License (earcut)", "licenses/earcut-ISC.txt")

    /** The copyright lines of [MIT_NOTICES], word for word. */
    private const val MIT_COPYRIGHTS =
        "Mini Tokyo 3D: Copyright (c) 2019-2026 Akihiko Kusanagi; ImmersiveMap: Copyright (c) 2025-2026 ImmersiveMap contributors, Copyright (c) 2025-2026 Artem Bobkin; Slop New York: Copyright (c) 2026 Mr.doob; Hash without Sine (hash12): Copyright (c) 2014 David Hoskins (Dave Hoskins)"

    /** Every licence text the app carries, each once. */
    val bundledLicenses: List<BundledLicense> = listOf(MAPLIBRE_BSD, APACHE_2, NOTO_SANS_OFL, SWIFT_RUNTIME_EXCEPTION, LLVM_EXCEPTION, MIT_NOTICES, EARCUT_ISC)

    private fun link(en: String, zh: String, ja: String, url: String) = CreditLink(CreditText(en, zh, ja), url)

    private val osmCopyright = link("OpenStreetMap copyright", "OpenStreetMap 版權", "OpenStreetMap の著作権", OSM_COPYRIGHT_URL)
    private val ccBy = CreditLink(CreditText("CC BY 4.0"), CC_BY_URL)
    private val openGovernmentLicense = link("Open Government Data License", "政府資料開放授權條款", "政府資料開放授權條款（台湾）", OPEN_GOVERNMENT_LICENSE_URL)

    private val global = DataSourceCreditSection(
        CreditSectionId.GLOBAL,
        CreditText("Map and terrain (every map)", "地圖與地形（所有地圖）", "地図と地形（すべての地図）"),
        listOf(
            // Decision 2448: whom the ODbL's written offer is taken up with, as iOS names its mailbox (decision 503).
            DataSourceCreditEntry(
                "openStreetMap",
                CreditText("OpenStreetMap contributors", "OpenStreetMap 貢獻者", "OpenStreetMap 寄稿者"),
                CreditText(
                    "Track, stations, platforms, bridges, tunnels, roads, water and place names on every map.",
                    "每張地圖的軌道、車站、月台、橋梁、隧道、道路、水域與地名。",
                    "すべての地図の線路、駅、ホーム、橋梁、トンネル、道路、水域と地名。",
                ),
                CreditText(
                    "© OpenStreetMap contributors, under the Open Database License (ODbL) 1.0. The data files the game derives from it come with the app, and a complete machine-readable copy under the same licence is available by writing to $SUPPORT_EMAIL.",
                    "© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用。遊戲據此整理的資料檔隨 App 提供，也可來信 $SUPPORT_EMAIL 索取以相同授權提供的完整機器可讀檔案。",
                    "© OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用。ゲームがこれから作ったデータファイルはアプリに同梱しています。同じライセンスの完全な機械可読コピーは $SUPPORT_EMAIL 宛てにご連絡いただければ提供します。",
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
                    "The outlines of the buildings on the 3D maps of Taiwan and Kyushu where OpenStreetMap has none.",
                    "台灣與九州的 3D 地圖上，OpenStreetMap 沒有的建物外形。",
                    "台湾と九州の 3D 地図で、OpenStreetMap にない建物の形。",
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
                    CreditLink(CreditText("ODbL 1.0"), ODBL_URL),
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
            DataSourceCreditEntry(
                "meshy",
                CreditText("Meshy"),
                CreditText(
                    "Statues and an old tree on the 3D maps: the Great Buddha of Baguashan in Changhua, the pair of komainu at Akama Shrine in Shimonoseki, Saigō Takamori in Kagoshima, the Retired Emperor Kameyama in Fukuoka, the Great Camphor Tree of Kamō and Queen Victoria in Hong Kong. AI-generated, simplified and in the game’s colours.",
                    "3D 地圖上的雕像與老樹：彰化八卦山的大佛、下關赤間神宮的狛犬、鹿兒島的西鄉隆盛銅像、福岡的龜山上皇像、蒲生的大楠，以及香港的維多利亞女王像。AI 生成，經過簡化並換成遊戲的配色。",
                    "3D地図の像と老木：彰化の八卦山大仏、下関・赤間神宮の狛犬、鹿児島の西郷隆盛銅像、福岡の亀山上皇像、蒲生の大クス、香港のヴィクトリア女王像。AIで生成し、簡略化してゲームの配色にしたモデルです。",
                ),
                CreditText(
                    "Generated with Meshy (meshy.ai). The Saigō Takamori statue’s photograph: Bakkai, under CC BY 3.0, Wikimedia Commons; rebuilt in 3D by Meshy’s AI, simplified and recoloured by the game’s studio (changed).",
                    "以 Meshy（meshy.ai）生成。西鄉隆盛銅像的照片：Bakkai，CC BY 3.0，Wikimedia Commons；經 Meshy AI 重建 3D、遊戲工作室減面與重新著色（已修改）。",
                    "Meshy（meshy.ai）で生成。西郷隆盛銅像の写真：Bakkai、CC BY 3.0、Wikimedia Commons。Meshy のAIで3D化し、ゲームのスタジオが減面・再着色（改変あり）。",
                ),
                listOf(
                    CreditLink(CreditText("Meshy"), "https://www.meshy.ai"),
                    CreditLink(CreditText("Statue of Saigo Takamori in Kagoshima.jpg"), "https://commons.wikimedia.org/wiki/File:Statue_of_Saigo_Takamori_in_Kagoshima.jpg"),
                    CreditLink(CreditText("CC BY 3.0"), "https://creativecommons.org/licenses/by/3.0/"),
                ),
            ),
            // Decision 2406: the street cars since decision 2335.
            DataSourceCreditEntry(
                "kenney",
                CreditText("Kenney"),
                CreditText(
                    "Some of the cars on the 3D map’s streets: Kenney’s models, reshaped and in the game’s colours.",
                    "3D 地圖街上的部分汽車：Kenney 的模型，改了形狀並換成遊戲的配色。",
                    "3D地図の街を走る自動車の一部：Kenney のモデルを形を変えてゲームの配色にしたもの。",
                ),
                CreditText(
                    "Nature Kit, City Kit (Industrial) and Car Kit by Kenney (kenney.nl), under CC0 1.0 (public domain dedication).",
                    "Kenney（kenney.nl）的 Nature Kit、City Kit (Industrial) 與 Car Kit，依 CC0 1.0（公眾領域貢獻宣告）使用。",
                    "Kenney（kenney.nl）の Nature Kit、City Kit (Industrial)、Car Kit、CC0 1.0（パブリックドメイン提供）に基づき利用。",
                ),
                listOf(
                    CreditLink(CreditText("Nature Kit"), "https://kenney.nl/assets/nature-kit"),
                    CreditLink(CreditText("City Kit (Industrial)"), "https://kenney.nl/assets/city-kit-industrial"),
                    CreditLink(CreditText("Car Kit"), "https://kenney.nl/assets/car-kit"),
                    CreditLink(CreditText("CC0 1.0"), "https://creativecommons.org/publicdomain/zero/1.0/"),
                ),
            ),
            // Decision 2406: the trains' lit signs since decision 2376.
            DataSourceCreditEntry(
                "platformNameBoards",
                CreditText("Noto Sans TC"),
                CreditText(
                    "The letters of the destinations on the 3D map’s trains.",
                    "3D 地圖上列車目的地顯示的字形。",
                    "3D地図の列車の行先表示に使う文字。",
                ),
                CreditText(
                    "Noto Sans CJK, © Adobe (http://www.adobe.com/), with Reserved Font Name 'Source', under the SIL Open Font License 1.1, which comes with the app.",
                    "Noto Sans CJK，© Adobe（http://www.adobe.com/），保留字型名稱「Source」，依 SIL Open Font License 1.1 使用，授權條款隨 App 提供。",
                    "Noto Sans CJK、© Adobe（http://www.adobe.com/）、予約フォント名「Source」、SIL Open Font License 1.1 に基づき利用（ライセンスはアプリに同梱）。",
                ),
                listOf(
                    CreditLink(CreditText("Noto Sans CJK"), NOTO_SANS_URL),
                    CreditLink(CreditText("Noto Sans licence", "Noto Sans 授權條款", "Noto Sans ライセンス"), "https://openfontlicense.org/open-font-license-official-text/"),
                ),
                listOf(NOTO_SANS_OFL),
            ),
        ),
    )

    private val taiwan = DataSourceCreditSection(
        CreditSectionId.TAIWAN,
        CreditText("Taiwan", "台灣", "台湾"),
        listOf(
            // Decision 2406: the real lines for sale since decision 2291 (`assets/realrailways/`), in iOS's order and with its notices.
            DataSourceCreditEntry(
                "realRailways",
                CreditText("The real railways on the map", "地圖上的真實鐵道", "地図上の実在の鉄道"),
                CreditText(
                    "The real lines you can buy on Taiwan’s map, the railways below: their track, their stations and their platforms.",
                    "台灣地圖上可以收購的真實路線，也就是下面各家鐵道的軌道、車站與月台。",
                    "台湾の地図で購入できる実在の路線（下の各鉄道）の線路、駅、ホーム。",
                ),
                CreditText(
                    "Every line’s track and station positions follow OpenStreetMap’s track, and the platforms of the stations you can buy its platforms (© OpenStreetMap contributors, ODbL 1.0); the few stretches where OpenStreetMap is out of date or has no track follow MOTC TDX. Where each line’s station order, names, colours and times come from is under its operator below.",
                    "每條線的軌道走向與車站位置照 OpenStreetMap 的軌道畫，可以買的車站的月台照 OpenStreetMap 的月台（© OpenStreetMap 貢獻者，ODbL 1.0），少數 OpenStreetMap 過時或沒有軌道的路段照交通部 TDX。各線的站序、站名、路線色與時刻從哪裡來，寫在下面各營運機構。",
                    "各路線の線路と駅の位置は OpenStreetMap の線路に、購入できる駅のホームは OpenStreetMap のホームに従います（© OpenStreetMap contributors, ODbL 1.0）。OpenStreetMap が古いか線路がない一部区間は交通部 TDX に従います。各路線の駅順、駅名、路線色、時刻の出典は下の各事業者の項にあります。",
                ),
            ),
            DataSourceCreditEntry(
                "tra",
                CreditText("TRA", "台鐵", "台鉄"),
                CreditText(
                    "TRA’s stations and lines, and the six branch lines you can buy where the map reaches them: Pingxi, Shenao, Neiwan, Liujia, Jiji and Shalun. Their trains keep TRA’s real times.",
                    "台鐵的車站與路線，以及地圖範圍內可以收購的六條支線：平溪、深澳、內灣、六家、集集、沙崙，列車照台鐵的真實時刻開。",
                    "台鉄の駅と路線、および地図の範囲内で購入できる6支線（平渓・深澳・内湾・六家・集集・沙崙）。列車は台鉄の実際の時刻で走ります。",
                ),
                CreditText(
                    "Station order and names: TRA’s published station order. Colour: the blue of TRA’s logo. Branch line times: TRA open data.",
                    "站序與站名：台鐵公布的站序。路線色：台鐵標誌的藍色。支線時刻：台鐵開放資料。",
                    "駅順と駅名：台鉄が公表する駅順。路線色：台鉄ロゴの青。支線の時刻：台鉄オープンデータ。",
                ),
            ),
            DataSourceCreditEntry(
                "thsr",
                CreditText("High Speed Rail", "高鐵", "高鉄"),
                CreditText(
                    "The High Speed Rail’s line from Nangang to Zuoying and its 12 stations.",
                    "南港到左營的高鐵線與 12 個車站。",
                    "南港〜左営間の高鉄の路線と12駅。",
                ),
                CreditText(
                    "Station order, names, timetable and fares: MOTC TDX. Colour: the orange of the High Speed Rail’s logo.",
                    "站序、站名、班表與票價：交通部 TDX。路線色：高鐵標誌的橘色。",
                    "駅順、駅名、時刻表、運賃：交通部 TDX。路線色：高鉄ロゴのオレンジ。",
                ),
            ),
            DataSourceCreditEntry(
                "afr",
                CreditText("Alishan Forest Railway", "阿里山林鐵", "阿里山森林鉄道"),
                CreditText(
                    "The Main Line from Chiayi to Alishan and the Shenmu, Zhaoping and Zhushan Lines.",
                    "本線（嘉義到阿里山）、神木線、沼平線與祝山線。",
                    "本線（嘉義〜阿里山）と神木線、沼平線、祝山線。",
                ),
                CreditText(
                    "Station order and names: MOTC TDX. Colour: the red of the Alishan Forest Railway’s logo.",
                    "站序與站名：交通部 TDX。路線色：阿里山林鐵標誌的紅色。",
                    "駅順と駅名：交通部 TDX。路線色：阿里山森林鉄道ロゴの赤。",
                ),
            ),
            DataSourceCreditEntry(
                "taipeiMetro",
                CreditText("Taipei Metro", "台北捷運", "台北MRT"),
                CreditText(
                    "The names, order and colours of the Taipei Metro stations and lines you can buy.",
                    "可以收購的台北捷運路線與車站的站名、站序與路線色。",
                    "購入できる台北MRTの路線と駅の駅名、駅順、路線色。",
                ),
                CreditText(
                    "Station order and names: MOTC TDX. Colours: Taipei Metro’s website. Times: MOTC TDX’s station timetables; the Wenhu Line’s are set from its official headways and first and last trains.",
                    "站序與站名：交通部 TDX。路線色：台北捷運官網。時刻：交通部 TDX 的各站時刻表；文湖線照官方班距與首末班車排出。",
                    "駅順と駅名：交通部 TDX。路線色：台北MRTのウェブサイト。時刻：交通部 TDX の駅時刻表。文湖線は公式の運転間隔と始発・終電から設定。",
                ),
            ),
            DataSourceCreditEntry(
                "newTaipeiMetro",
                CreditText("New Taipei Metro", "新北捷運", "新北MRT"),
                CreditText(
                    "The names, order and colours of the Circular Line, the Danhai and Ankeng Light Rails and the Sanying Line you can buy.",
                    "可以收購的環狀線、淡海輕軌、安坑輕軌與三鶯線的站名、站序與路線色。",
                    "購入できる環状線、淡海ライトレール、安坑ライトレール、三鶯線の駅名、駅順、路線色。",
                ),
                CreditText(
                    "Station order and names: MOTC TDX; the Sanying Line’s from New Taipei Metro’s website. Colours: the Circular Line’s from Taipei Metro’s website, the other three from MOTC TDX. Times: MOTC TDX’s station timetables; the Sanying Line’s are set from New Taipei Metro’s announced headways and TDX’s times between stations.",
                    "站序與站名：交通部 TDX；三鶯線取自新北捷運官網。路線色：環狀線取自台北捷運官網，其他三線取自交通部 TDX。時刻：交通部 TDX 的各站時刻表；三鶯線照新北捷運公告的班距與 TDX 的站間時間排出。",
                    "駅順と駅名：交通部 TDX。三鶯線は新北MRTのウェブサイト。路線色：環状線は台北MRTのウェブサイト、他の3路線は交通部 TDX。時刻：交通部 TDX の駅時刻表。三鶯線は新北MRTが公表する運転間隔と TDX の駅間所要時間から設定。",
                ),
            ),
            DataSourceCreditEntry(
                "taoyuanMetro",
                CreditText("Taoyuan Airport MRT", "桃園機捷", "桃園空港MRT"),
                CreditText(
                    "The names, order and colour of the Taoyuan Airport MRT’s stations.",
                    "桃園機場捷運的站名、站序與路線色。",
                    "桃園空港MRTの駅名、駅順、路線色。",
                ),
                CreditText(
                    "Station order, names and times: MOTC TDX. Colour: MOTC TDX.",
                    "站序、站名與時刻：交通部 TDX。路線色：交通部 TDX。",
                    "駅順、駅名、時刻：交通部 TDX。路線色：交通部 TDX。",
                ),
            ),
            DataSourceCreditEntry(
                "taichungMetro",
                CreditText("Taichung Metro", "台中捷運", "台中MRT"),
                CreditText(
                    "The Green Line (Wuri–Wenxin–Beitun) from Beitun Main Station to HSR Taichung Station.",
                    "綠線（烏日文心北屯線），北屯總站到高鐵台中站。",
                    "北屯総站〜高鉄台中駅間の緑線（烏日文心北屯線）。",
                ),
                CreditText(
                    "Station order and names: MOTC TDX. Colour: MOTC TDX. Times: set from TDX’s official headways and first and last trains.",
                    "站序與站名：交通部 TDX。路線色：交通部 TDX。時刻：照 TDX 的官方班距與首末班車排出。",
                    "駅順と駅名：交通部 TDX。路線色：交通部 TDX。時刻：TDX の公式の運転間隔と始発・終電から設定。",
                ),
            ),
            DataSourceCreditEntry(
                "kaohsiungMetro",
                CreditText("Kaohsiung Metro", "高雄捷運", "高雄MRT"),
                CreditText(
                    "The Red Line, the Orange Line and the Circular Light Rail, each in its own colour.",
                    "紅線、橘線與環狀輕軌，每條線用自己的路線色。",
                    "紅線、橘線、環状ライトレール。各路線の色で描きます。",
                ),
                CreditText(
                    "Station order and names: MOTC TDX. Colours: Kaohsiung Metro’s website. Times: MOTC TDX’s station timetables.",
                    "站序與站名：交通部 TDX。路線色：高雄捷運官網。時刻：交通部 TDX 的各站時刻表。",
                    "駅順と駅名：交通部 TDX。路線色：高雄MRTのウェブサイト。時刻：交通部 TDX の駅時刻表。",
                ),
            ),
            DataSourceCreditEntry(
                "operators",
                CreditText("Names and operators", "名稱與營運機構", "名称と事業者"),
                CreditText(
                    "The English line and station names are compiled for this game.",
                    "英文的路線名與站名由本遊戲整理。",
                    "英語の路線名と駅名は本ゲームがまとめたものです。",
                ),
                CreditText(
                    "The game is not affiliated with any of the operators above.",
                    "本遊戲與上列各營運機構沒有任何關係。",
                    "本ゲームは上記のいずれの事業者とも関係ありません。",
                ),
            ),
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
                "traOpenData",
                CreditText("TRA open data", "台鐵開放資料", "台鉄オープンデータ"),
                CreditText(
                    "The real times of the TRA branch lines you can buy.",
                    "可以收購的台鐵支線的真實時刻。",
                    "購入できる台鉄の支線の実際の時刻。",
                ),
                CreditText(
                    en = "Taiwan Railway Corporation, 2026: train timetables and level crossings, from TRA open data (ods.railway.gov.tw). " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.en,
                    zh = "國營臺灣鐵路股份有限公司 2026 年列車時刻表與平交道公開資料，取自臺鐵開放資料 ods.railway.gov.tw" + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.zh,
                    ja = "国営台湾鉄路股份有限公司、2026年：列車時刻表および踏切、台鉄オープンデータ（ods.railway.gov.tw）より。 " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.ja,
                ),
                listOf(
                    CreditLink(CreditText("TRA open data", "臺鐵開放資料", "台鉄オープンデータ"), "https://ods.railway.gov.tw"),
                    openGovernmentLicense,
                ),
            ),
            DataSourceCreditEntry(
                "nlsc",
                CreditText("National Land Surveying and Mapping Center", "內政部國土測繪中心", "内政部国土測絵中心"),
                CreditText(
                    "Which stretches of the real lines you can buy are on bridges and viaducts or in tunnels.",
                    "可以收購的真實路線哪些路段在橋上、高架上或隧道裡。",
                    "購入できる実在の路線のどの区間が橋や高架、トンネルにあるか。",
                ),
                CreditText(
                    en = "National Land Surveying and Mapping Center, Ministry of the Interior, 2026: Taiwan Railway, High Speed Railway and Mass Rapid Transit. " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.en,
                    zh = "內政部國土測繪中心 2026 年臺灣鐵路、高速鐵路、捷運" + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.zh,
                    ja = "台湾内政部国土測絵中心、2026年：台湾鉄路、高速鉄路、捷運。 " + TAIWAN_OPEN_GOVERNMENT_ATTRIBUTION.ja,
                ),
                listOf(
                    CreditLink(CreditText("Taiwan Railway (data.gov.tw)", "臺灣鐵路（政府資料開放平臺）", "台湾鉄路（data.gov.tw）"), "https://data.gov.tw/dataset/73220"),
                    CreditLink(CreditText("High Speed Railway (data.gov.tw)", "高速鐵路（政府資料開放平臺）", "高速鉄路（data.gov.tw）"), "https://data.gov.tw/dataset/73221"),
                    CreditLink(CreditText("Mass Rapid Transit (data.gov.tw)", "捷運（政府資料開放平臺）", "捷運（data.gov.tw）"), "https://data.gov.tw/dataset/73222"),
                    openGovernmentLicense,
                ),
            ),
            DataSourceCreditEntry(
                "taiwanCensus",
                CreditText("Where Taiwan lives and works", "台灣住與上班的人", "台湾の居住と就業"),
                CreditText(
                    "How many people live and work round each place on Taiwan’s map, in the network overview’s layers of people and of the area you serve.",
                    "台灣地圖上各地住多少人、多少人在那裡上班，畫在路網全覽的人口與服務範圍圖層。",
                    "台湾の地図の各地に住む人と働く人の数。路線網の全体図の人口レイヤーとサービス範囲レイヤーに使います。",
                ),
                CreditText(
                    "Ministry of the Interior, Department of Statistics: population of the basic statistical areas (December 2024) and the basic statistical areas’ boundaries; Ministry of the Interior, Department of Household Registration: households and population by village (December 2020); Directorate-General of Budget, Accounting and Statistics: the 2020 Population and Housing Census (residents by township) and the 2021 Industry, Commerce and Service Census (persons engaged by township). Used under the Open Government Data License, version 1.0. The game spreads each area’s people over its buildings, and each township’s jobs over OpenStreetMap’s shops, offices, schools, sights and industrial land (© OpenStreetMap contributors, ODbL 1.0), on cells of about 230 m.",
                    "內政部統計處「統計區人口統計_最小統計區」（113 年 12 月）與「最小統計區圖」、內政部戶政司「村里戶數、單一年齡人口」（109 年 12 月）、行政院主計總處「109 年人口及住宅普查」（各鄉鎮市區常住人口）與「110 年工業及服務業普查」（各鄉鎮市區從業員工），依「政府資料開放授權條款第 1 版」使用。遊戲把每區的人分到區內的建物，每個鄉鎮市區的上班人數分到 OpenStreetMap 的店家、辦公室、學校、景點與工業區（© OpenStreetMap 貢獻者，ODbL 1.0），每格約 230 公尺。",
                    "内政部統計処：基本統計区の人口（2024年12月）と基本統計区の境界。内政部戸政司：村里別の世帯数と人口（2020年12月）。行政院主計総処：2020年人口及住宅普査（郷鎮市区別の常住人口）と2021年工業及服務業普査（郷鎮市区別の従業員数）。Open Government Data License, version 1.0 に基づき利用。ゲームでは各区の人口を区内の建物に、各郷鎮市区の就業者を OpenStreetMap の店舗、オフィス、学校、観光地、工業地（© OpenStreetMap contributors, ODbL 1.0）に、約230mのメッシュで配分しています。",
                ),
                listOf(
                    link("Statistical areas’ population", "統計區人口統計", "統計区の人口", "https://data.gov.tw/dataset/18681"),
                    link("Statistical areas’ boundaries", "最小統計區圖", "統計区の境界", "https://data.gov.tw/dataset/25128"),
                    link("Population by village", "村里戶數、單一年齡人口", "村里別の人口", "https://data.gov.tw/dataset/77132"),
                    openGovernmentLicense,
                ),
            ),
            DataSourceCreditEntry(
                "landPrice",
                CreditText("Land prices", "地價", "地価"),
                CreditText(
                    "How dear the land is in each place on Taiwan’s map.",
                    "台灣地圖上每個地方的地價。",
                    "台湾の地図の各地の地価。",
                ),
                CreditText(
                    "Ministry of the Interior, Department of Land Administration: real-price registry of real estate transactions, sales of 2021 to 2026; Ministry of the Interior: township boundaries; and the door-number points of Taiwan’s cities and counties by their governments, through OpenAddresses and Overture Maps. Used under the Open Government Data License, version 1.0. The game takes each sale’s land price over the country’s median of the same zone, on cells of about 230 m.",
                    "內政部地政司「不動產買賣實價登錄批次資料」（110 至 115 年的買賣）、內政部「鄉鎮市區界線」、各縣市政府的門牌坐標（經 OpenAddresses、Overture Maps 取得），依「政府資料開放授權條款第 1 版」使用。遊戲把每筆買賣的土地單價和全台同類分區的中位數相比，每格約 230 公尺。",
                    "内政部地政司：不動産取引の実価登録（2021〜2026年の売買）。内政部：郷鎮市区の境界。各県市政府の門牌座標（OpenAddresses、Overture Maps 経由）。Open Government Data License, version 1.0 に基づき利用。ゲームでは各売買の土地単価を全国の同じ用途地域の中央値と比べ、約230mのメッシュで集計しています。",
                ),
                listOf(
                    link("Real-price registry", "不動產買賣實價登錄批次資料", "実価登録", "https://data.gov.tw/dataset/18703"),
                    CreditLink(CreditText("OpenAddresses"), "https://openaddresses.io"),
                    openGovernmentLicense,
                ),
            ),
            DataSourceCreditEntry(
                "ridership",
                CreditText("Riders by station", "各站運量", "駅別の利用者"),
                CreditText(
                    "How many people use each station of the TRA, the High Speed Rail and Taiwan’s metros a day: a real line you buy sends more trains, and builds larger stations, where more people ride.",
                    "台鐵、高鐵與台灣各捷運每站每天進出多少人：收購真實路線時，人多的地方車站比較大、班次比較多。",
                    "台鉄、高鉄、台湾の各MRTの駅の1日の利用者数：実在の路線を購入すると、利用者の多い所ほど駅が大きく、列車が多くなります。",
                ),
                CreditText(
                    "Taiwan Railway Corporation, daily entries and exits by station; Taipei Rapid Transit Corporation, hourly entries and exits by station; Taichung Mass Rapid Transit Corporation, riders by station; Kaohsiung City Government, entries and exits by station of the Kaohsiung Metro: used under the Open Government Data License, version 1.0. Taiwan High Speed Rail Corporation, passengers entering and leaving each station; New Taipei Metro Corporation, daily riders by station; Taoyuan Metro Corporation, riders by station: from their published operating statistics.",
                    "國營臺灣鐵路股份有限公司「臺鐵每日各站點進出站人數」、臺北大眾捷運股份有限公司「臺北捷運各站分時進出量統計」、臺中捷運股份有限公司「臺中捷運股份有限公司捷運各站旅運量」、高雄市政府「高雄都會區大眾捷運系統各站旅運量入站、出站」，依「政府資料開放授權條款第 1 版」使用；台灣高速鐵路股份有限公司「客運運輸情形：各站進出旅客人數」、新北大眾捷運股份有限公司「營運統計數據：每日全線各站運量統計表」、桃園大眾捷運股份有限公司「各站旅運量統計」，取自其公布的營運統計。",
                    "台湾鉄路股份有限公司「台鉄毎日各站点進出站人数」、台北大衆捷運股份有限公司「台北捷運各站分時進出量統計」、台中捷運股份有限公司「捷運各站旅運量」、高雄市政府「高雄都会区大衆捷運系統各站旅運量」：Open Government Data License, version 1.0 に基づき利用。台湾高速鉄路股份有限公司「各站進出旅客人数」、新北大衆捷運股份有限公司「每日全線各站運量統計表」、桃園大衆捷運股份有限公司「各站旅運量統計」：各社が公表している営業統計によります。",
                ),
                listOf(
                    CreditLink(CreditText("TRA entries and exits", "臺鐵各站進出站人數", "台鉄の駅別入場・出場"), "https://data.gov.tw/dataset/8792"),
                    CreditLink(CreditText("Taipei Metro entries and exits", "臺北捷運各站進出量", "台北MRTの駅別入場・出場"), "https://data.gov.tw/dataset/128506"),
                    CreditLink(CreditText("Taichung Metro riders by station", "臺中捷運各站旅運量", "台中MRTの駅別利用者"), "https://data.gov.tw/dataset/175718"),
                    CreditLink(CreditText("Kaohsiung Metro entries and exits", "高雄捷運各站旅運量", "高雄MRTの駅別入場・出場"), "https://data.gov.tw/dataset/159641"),
                    CreditLink(CreditText("High Speed Rail operating statistics", "高鐵客運運輸情形", "高鉄の営業統計"), "https://www.thsrc.com.tw/corp/9571df11-8524-4935-8a46-0d5a72e6bc7c"),
                    CreditLink(CreditText("New Taipei Metro operating statistics", "新北捷運統計資料", "新北MRTの営業統計"), "https://www.ntmetro.com.tw/basic/?node=10145"),
                    CreditLink(CreditText("Taoyuan Metro operating statistics", "桃園捷運統計資料", "桃園MRTの営業統計"), "https://www.tymetro.com.tw/tymetro-new/tw/_pages/about/statistics.html"),
                    openGovernmentLicense,
                ),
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
            DataSourceCreditEntry(
                "airports",
                CreditText("Airport passengers, flights and destinations", "機場旅客、航班架次與航點", "空港の旅客数・便数・就航地"),
                CreditText(
                    "How busy each of Taiwan’s airports is, for the advice on air and rail.",
                    "台灣各機場有多繁忙，用在航空與鐵道的建議裡。",
                    "台湾の各空港の混み具合。航空と鉄道のアドバイスに使います。",
                ),
                CreditText(
                    "Source: Civil Aviation Administration, Ministry of Transportation and Communications, Civil Aviation Statistics annual report 2025 and its timetable of scheduled domestic flights. Terminal positions: OpenStreetMap contributors.",
                    "資料來源：交通部民用航空局「民航統計年報」114 年與「國內定期航線班機時刻表」。航廈位置：OpenStreetMap 貢獻者。",
                    "出典：台湾交通部民用航空局『民航統計年報』2025年と国内定期便時刻表。ターミナルの位置：OpenStreetMap contributors。",
                ),
                listOf(
                    link("Civil Aviation Administration", "交通部民用航空局", "交通部民用航空局（台湾）", CIVIL_AVIATION_URL),
                ),
            ),
            DataSourceCreditEntry(
                "taiwanWeather",
                CreditText("Taiwan’s weather", "台灣的天氣", "台湾の天気"),
                CreditText(
                    "On a map of Taiwan, how often it rains and thunders in each month in each part of the island: the north’s wet winters, the south’s dry ones and summer thunderstorms.",
                    "台灣地圖上各地每個月多常下雨、打雷：北部冬天多雨、南部冬天少雨，夏天午後雷陣雨。",
                    "台湾の地図の各地で、月ごとに雨や雷がどれくらいあるか：北部の雨の多い冬、南部の乾いた冬、夏の雷雨。",
                ),
                CreditText(
                    "Central Weather Administration open data: daily rainfall at 19 stations, 2017–2025, counted as days with 1 mm or more (edited; Open Government Data License, version 1.0). Thunder: airport weather reports of 2015–2024 from the Iowa Environmental Mesonet, Iowa State University, and the Global Summary of the Day of NOAA National Centers for Environmental Information (edited). Station positions: NOAA NCEI.",
                    "中央氣象署氣象資料開放平臺：19 個氣象站 2017–2025 年的每日雨量，數成 1 毫米以上的日數（經加工；政府資料開放授權條款第 1 版）。雷暴：美國愛荷華州立大學 Iowa Environmental Mesonet 的 2015–2024 年機場天氣報告，與美國國家海洋暨大氣總署國家環境資訊中心（NOAA NCEI）的每日摘要（經加工）。測站位置：NOAA NCEI。",
                    "中央気象署オープンデータ：19観測所の日降水量（2017〜2025年）、1mm以上の日数として集計（加工して作成、Open Government Data License, version 1.0）。雷：Iowa State University の Iowa Environmental Mesonet による空港気象通報（2015〜2024年）と、NOAA National Centers for Environmental Information の Global Summary of the Day（加工して作成）。観測所の位置：NOAA NCEI。",
                ),
                listOf(
                    link("Central Weather Administration: open data", "中央氣象署：氣象資料開放平臺", "中央気象署：オープンデータ", "https://opendata.cwa.gov.tw/"),
                    CreditLink(CreditText("Iowa Environmental Mesonet"), "https://mesonet.agron.iastate.edu/request/download.phtml"),
                    link("NOAA NCEI: Global Summary of the Day", "NOAA NCEI：每日摘要", "NOAA NCEI：Global Summary of the Day", "https://www.ncei.noaa.gov/access/metadata/landing-page/bin/iso?id=gov.noaa.ncdc:C00516"),
                    openGovernmentLicense,
                ),
            ),
            // Decision 2406: iOS's 3D map section, what this app has of it: the landmarks' packs and the road bridges.
            DataSourceCreditEntry(
                "taipeiTempleModels",
                CreditText("Taipei temple models", "臺北廟宇模型", "台北の寺廟モデル"),
                CreditText(
                    "The reference for the heights of Longshan Temple, Xingtian Temple, Zhinan Temple, six more of Taipei’s temples and a church in 3D maps. The 3D models are this game’s own.",
                    "3D 地圖上龍山寺、行天宮、指南宮等十座臺北廟宇與教堂的高度參考。3D 模型由本遊戲自製。",
                    "3D地図の龍山寺、行天宮、指南宮など台北の寺廟9か所と教会1か所の高さの参考資料。3Dモデルはこのゲームの自作です。",
                ),
                CreditText(
                    "Department of Civil Affairs, Taipei City Government: Taipei religious buildings 3D models, consulted for heights and other measurements, used under the Open Government Data License, version 1.0.",
                    "高度等尺寸參考臺北市政府民政局「臺北市宗教建築 3D 模型庫」，依政府資料開放授權條款第 1 版使用。",
                    "高さなどの寸法は、台北市政府民政局「台北市宗教建築3Dモデル」を参考にしています。Open Government Data License, version 1.0 に基づき利用。",
                ),
                listOf(
                    CreditLink(CreditText("Taipei religious buildings 3D models", "臺北市宗教建築 3D 模型庫", "台北市宗教建築3Dモデル"), "https://data.gov.tw/dataset/121136"),
                    openGovernmentLicense,
                ),
            ),
            DataSourceCreditEntry(
                "freewayBridges",
                CreditText("Tallest freeway bridges", "國道最高橋梁", "国道の最も高い橋"),
                CreditText(
                    "How high the tallest freeway bridges stand on Taiwan’s 3D map.",
                    "台灣的 3D 地圖上最高的幾座國道橋梁有多高。",
                    "台湾の3D地図で、国道の最も高い橋の高さ。",
                ),
                CreditText(
                    "Source: Freeway Bureau, Ministry of Transportation and Communications, the tallest bridges of the national freeways. Used under the Open Government Data License, version 1.0.",
                    "資料來源：交通部高速公路局「國道最高橋梁資訊」。依「政府資料開放授權條款第 1 版」使用。",
                    "出典：台湾交通部高速公路局「国道最高橋梁資訊」。Open Government Data License, version 1.0 に基づき利用。",
                ),
                listOf(
                    CreditLink(CreditText("Dataset (data.gov.tw)", "資料集（政府資料開放平臺）", "データセット（data.gov.tw）"), "https://data.gov.tw/dataset/30616"),
                    openGovernmentLicense,
                ),
            ),
        ),
    )

    /** Decision 1973: the music's instruments and the recordings the motor's sound is made after, as iOS's Sounds section. */
    private val sounds = DataSourceCreditSection(
        CreditSectionId.SOUNDS,
        CreditText("Sounds", "聲音", "サウンド"),
        listOf(
            DataSourceCreditEntry(
                "music",
                CreditText("Music", "音樂", "音楽"),
                CreditText(
                    "The theme is an original composition for the game. The piano is the Salamander Grand Piano; the strings and harp are from VS Chamber Orchestra: Community Edition.",
                    "主題曲是為遊戲原創的曲子。鋼琴是 Salamander Grand Piano，弦樂與豎琴取自 VS Chamber Orchestra: Community Edition。",
                    "テーマ曲はゲームのためのオリジナル曲です。ピアノはSalamander Grand Piano、弦楽器とハープはVS Chamber Orchestra: Community Editionを使用しています。",
                ),
                CreditText(
                    "Instrument samples: Salamander Grand Piano V3 by Alexander Holm, under CC BY 3.0, changed (one microphone, levels and tone); VS Chamber Orchestra: Community Edition by Versilian Studios, under CC0 1.0.",
                    "樂器取樣：Alexander Holm 的 Salamander Grand Piano V3，依 CC BY 3.0 使用，經修改（只取一支麥克風、調整音量與音色）；Versilian Studios 的 VS Chamber Orchestra: Community Edition，依 CC0 1.0。",
                    "楽器サンプル：Alexander HolmのSalamander Grand Piano V3、CC BY 3.0、改変あり（マイク1本、音量と音色）。Versilian StudiosのVS Chamber Orchestra: Community Edition、CC0 1.0。",
                ),
                listOf(
                    CreditLink(CreditText("Salamander Grand Piano"), "https://github.com/sfzinstruments/SalamanderGrandPiano"),
                    CreditLink(CreditText("CC BY 3.0"), "https://creativecommons.org/licenses/by/3.0/"),
                    CreditLink(CreditText("VS Chamber Orchestra: Community Edition"), "https://github.com/sgossner/VSCO-2-CE"),
                ),
            ),
            DataSourceCreditEntry(
                "motorSound",
                CreditText("Electric train recordings", "電車錄音", "電車の録音"),
                CreditText(
                    "The motors of an electric train you follow, pulling away and braking, which the game makes to sound like these recordings of a 313 series train in Japan.",
                    "跟隨電車時的馬達聲：起步加速與煞車，遊戲照這些日本 313 系電車的錄音自己合成。",
                    "追従中の電車のモーター音（発進とブレーキ）で、ゲームが日本の313系電車の次の録音に似せて作っています。",
                ),
                CreditText(
                    "Railway sound materials (てつおん素材), 313 series (3000 番台), from Simulation Country GAPAN 月本國, https://gepponkoku.nation.jp. The game plays none of the recordings themselves: its sounds are made after them.",
                    "てつおん素材「313系(3000番台)近郊型直流電車」，出自 Simulation Country GAPAN 月本國，https://gepponkoku.nation.jp。遊戲不播放錄音本身，聲音是照它們合成的。",
                    "てつおん素材 313系（3000 番台）、Simulation Country GAPAN 月本國、https://gepponkoku.nation.jp。ゲームは録音そのものは再生せず、それをもとに音を作っています。",
                ),
                listOf(
                    CreditLink(CreditText("Simulation Country GAPAN 月本國"), "https://gepponkoku.nation.jp"),
                ),
            ),
        ),
    )

    private val openSource = DataSourceCreditSection(
        CreditSectionId.OPEN_SOURCE,
        CreditText("Open-source and third-party software", "開放原始碼與第三方軟體", "オープンソース・第三者のソフトウェア"),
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
            // Decision 2448: not open source, so no licence text beside it: both terms are Google's own pages, as the libraries' POMs name them.
            DataSourceCreditEntry(
                "playAssetDelivery",
                CreditText("Google Play Asset Delivery"),
                CreditText(
                    "Downloads the maps you choose from Google Play.",
                    "從 Google Play 下載你選的地圖。",
                    "選んだ地図を Google Play からダウンロードします。",
                ),
                CreditText(
                    "© Google LLC, under the Play Core Software Development Kit Terms of Service; the Google Play services libraries it uses are under the Android Software Development Kit License.",
                    "© Google LLC，依 Play Core Software Development Kit Terms of Service 使用；它用到的 Google Play 服務程式庫依 Android Software Development Kit License 使用。",
                    "© Google LLC、Play Core Software Development Kit Terms of Service に基づき利用。これが使う Google Play 開発者サービスのライブラリは Android Software Development Kit License に基づき利用。",
                ),
                listOf(
                    link("Play Core SDK terms", "Play Core SDK 條款", "Play Core SDK の利用規約", PLAY_CORE_TERMS_URL),
                    link("Android SDK licence", "Android SDK 授權條款", "Android SDK のライセンス", ANDROID_SDK_TERMS_URL),
                ),
            ),
            // Decision 2556: the same, its POM naming only the Android SDK's terms.
            DataSourceCreditEntry(
                "playBilling",
                CreditText("Google Play Billing"),
                CreditText("Handles purchases.", "處理購買。", "購入の手続きを行います。"),
                CreditText(
                    "© Google LLC, under the Android Software Development Kit License.",
                    "© Google LLC，依 Android Software Development Kit License 使用。",
                    "© Google LLC、Android Software Development Kit License に基づき利用。",
                ),
                listOf(link("Android SDK licence", "Android SDK 授權條款", "Android SDK のライセンス", ANDROID_SDK_TERMS_URL)),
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
            // Decision 1957 & 2465: as iOS's bundledLicences lists them, one row and one text for the MIT ports.
            DataSourceCreditEntry(
                "mitNotices",
                CreditText("Mini Tokyo 3D, ImmersiveMap, Slop New York, Hash without Sine"),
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
                    CreditLink(CreditText("Hash without Sine"), HASH_WITHOUT_SINE_URL),
                ),
                listOf(MIT_NOTICES),
            ),
            // Decision 2381: iOS's map3DGround without puff, which this app does not carry.
            DataSourceCreditEntry(
                "earcut",
                CreditText("earcut"),
                CreditText(
                    "Lays the base map's roads, rivers, woods and parks on the 3D map's ground.",
                    "把底圖的道路、河川、森林與公園鋪在 3D 地圖的地面上。",
                    "ベースマップの道路、川、森、公園を 3D 地図の地面に敷きます。",
                ),
                CreditText(
                    "Copyright (c) 2016, Mapbox, under the ISC License. Altered from the original.",
                    "Copyright (c) 2016, Mapbox，依 ISC 授權使用。經過修改。",
                    "Copyright (c) 2016, Mapbox、ISC License に基づき利用。改変しています。",
                ),
                listOf(CreditLink(CreditText("earcut"), EARCUT_URL)),
                listOf(EARCUT_ISC),
            ),
        ),
    )

    /** Every section in its fixed order: the map and terrain, the five maps' regions, the sounds, the bundled software. */
    val sections: List<DataSourceCreditSection> = listOf(
        global,
        taiwan,
        HongKongCredits.section,
        KyushuCredits.section,
        KansaiCredits.section,
        RovaniemiCredits.section,
        sounds,
        openSource,
    )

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

    /**
     * Decision 2012: the short credit in the network overview's corner, which
     * covers the 3D map's: with [hasBaseMap] its tiles' too, first, as on the
     * 2D map (iOS's `mapCorner`).
     */
    fun networkOverviewCorner(regionId: String?, language: CreditLanguage, hasBaseMap: Boolean): String =
        map3DCorner(regionId, language).let { if (hasBaseMap) "© OpenMapTiles $it" else it }

    /**
     * iOS's `map3DPhoto`, per region: the short credit in the 3D map's corner.
     * Overture Maps is named where a map has something of it (decision 2065):
     * not on Hong Kong's (decision 2406) nor Kansai's (decision 2448).
     */
    fun map3DCorner(regionId: String?, language: CreditLanguage): String = when (regionSectionId(regionId)) {
        CreditSectionId.HONG_KONG -> CreditText(
            "© OpenStreetMap · LandsD / CSDI",
            "© OpenStreetMap · 地政總署 / CSDI",
            "© OpenStreetMap · 地政総署 / CSDI",
        )
        CreditSectionId.KANSAI -> CreditText(
            "© OpenStreetMap · GSI · PLATEAU",
            "© OpenStreetMap · 國土地理院 · PLATEAU",
            "© OpenStreetMap · 国土地理院 · PLATEAU",
        )
        CreditSectionId.KYUSHU -> CreditText(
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
