package io.github.a91453.railwaygame.data

/**
 * Decision 1973: Rovaniemi's map: iOS's `DataSourceCredits+Rovaniemi.swift`,
 * entry by entry with the same ids, texts and links. `DataSourceCreditsParityTest`
 * compares them, so a source reworded there is reworded here in the same words.
 */
internal object RovaniemiCredits {
    private val osmCopyright = CreditLink(CreditText("OpenStreetMap copyright", "OpenStreetMap 版權", "OpenStreetMap 著作権"), DataSourceCreditsCatalog.OSM_COPYRIGHT_URL)
    private val mmlLicence = CreditLink(CreditText("National Land Survey open data licence", "芬蘭國土測量局開放資料授權", "フィンランド国土調査局オープンデータライセンス"), DataSourceCreditsCatalog.MML_LICENCE_URL)
    private val ccBy = CreditLink(CreditText("CC BY 4.0"), DataSourceCreditsCatalog.CC_BY_URL)

    val section = DataSourceCreditSection(
        CreditSectionId.ROVANIEMI,
        CreditText("Rovaniemi", "羅瓦涅米", "ロヴァニエミ"),
        listOf(
            DataSourceCreditEntry(
                "rovaniemiVR",
                CreditText("VR’s trains in Lapland", "拉普蘭的芬蘭國鐵列車", "ラップランドのVRの列車"),
                CreditText(
                    "The line from Rovaniemi to Misi and Kemijärvi, and the main line south to Muurola, with every passenger train of a week in December at its real times.",
                    "從羅瓦涅米經米西到凱米耶爾維的路線，以及往南到穆羅拉的主線，十二月一週裡每一班客車都照真實時刻行駛。",
                    "ロヴァニエミからミシを経てケミヤルヴィへの路線と、南のムーロラへの本線。12月の1週間の旅客列車すべてが実際の時刻で走ります。",
                ),
                CreditText(
                    "Timetables, station codes and station names: Source: Fintraffic / digitraffic.fi, license CC 4.0 BY. Track, station positions, platforms, bridges and tunnels: © OpenStreetMap contributors, ODbL 1.0. The game is not affiliated with Fintraffic or VR Group.",
                    "時刻、車站代號與站名：Source: Fintraffic / digitraffic.fi, license CC 4.0 BY（來源 Fintraffic／digitraffic.fi，授權 CC 4.0 BY）。軌道、車站位置、月台、橋梁與隧道：© OpenStreetMap 貢獻者，ODbL 1.0。本遊戲與 Fintraffic、芬蘭國鐵（VR Group）沒有任何關係。",
                    "時刻表、駅コード、駅名：Source: Fintraffic / digitraffic.fi, license CC 4.0 BY。線路、駅の位置、ホーム、橋、トンネル：© OpenStreetMap contributors, ODbL 1.0。本ゲームは Fintraffic および VR Group とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Digitraffic licence", "Digitraffic 授權", "Digitraffic ライセンス"), DataSourceCreditsCatalog.DIGITRAFFIC_TERMS_URL),
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiMap",
                CreditText("Rovaniemi’s map", "羅瓦涅米的地圖", "ロヴァニエミの地図"),
                CreditText(
                    "On Rovaniemi’s map, the rivers and lakes, roads, woods, the airport and place names, on the flat map and the 3D map.",
                    "羅瓦涅米地圖上的河流與湖泊、道路、樹林、機場與地名，平面地圖與 3D 地圖都用。",
                    "ロヴァニエミの地図の川と湖、道路、森林、空港、地名。平面地図と3D地図の両方で使います。",
                ),
                CreditText(
                    "© OpenMapTiles © OpenStreetMap contributors. The map data is © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. The tiles’ layers follow the OpenMapTiles schema (CC BY 4.0).",
                    "© OpenMapTiles © OpenStreetMap 貢獻者。地圖資料 © OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。圖層照 OpenMapTiles 的格式（CC BY 4.0）。",
                    "© OpenMapTiles © OpenStreetMap contributors。地図データは © OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用、2026年12月までのデータです。タイルのレイヤーは OpenMapTiles スキーマ（CC BY 4.0）に従います。",
                ),
                listOf(
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiBuildings",
                CreditText("Rovaniemi’s buildings", "羅瓦涅米的建物", "ロヴァニエミの建物"),
                CreditText(
                    "On Rovaniemi’s map, the outlines, uses and heights of the buildings on the 3D map, and the uses and newer buildings the survey does not have.",
                    "羅瓦涅米地圖上，3D 地圖裡建物的外形、用途與高度，以及測量局沒有的用途與新建物。",
                    "ロヴァニエミの3D地図の建物の形、用途、高さと、測量データにない用途や新しい建物。",
                ),
                CreditText(
                    "Contains data from the National Land Survey of Finland Topographic Database, Buildings 3D (2022) and Laser scanning data (2011 and 2022), under the Creative Commons Attribution 4.0 licence. Uses and newer buildings: © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. Storeys that are neither measured nor recorded are this game’s estimate.",
                    "含芬蘭國土測量局（Maanmittauslaitos）地形資料庫、3D 建物（2022）與雷射掃描資料（2011、2022）的資料，依創用 CC 姓名標示 4.0 授權使用。用途與新建物：© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。沒有實測也沒有記錄的樓層數是本遊戲的估計。",
                    "フィンランド国立土地測量局（Maanmittauslaitos）地形データベース、3D建物（2022年）およびレーザー計測データ（2011年・2022年）のデータを含みます（クリエイティブ・コモンズ 表示 4.0 国際ライセンス）。用途と新しい建物：© OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用、2026年12月までのデータです。実測も記録もない階数は本ゲームの推定です。",
                ),
                listOf(
                    mmlLicence,
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiTerrain",
                CreditText("Rovaniemi’s terrain", "羅瓦涅米的地形", "ロヴァニエミの地形"),
                CreditText(
                    "Lapland’s hills and river valleys: how high the ground is where track is laid, and the hill shading of the map.",
                    "拉普蘭的山丘與河谷：軌道鋪設處地面多高，以及地圖上山的陰影。",
                    "ラップランドの丘と川の谷：線路を敷く場所の地面の高さと、地図の陰影起伏。",
                ),
                CreditText(
                    "Contains data from the National Land Survey of Finland Elevation model 10 m, 08/2023, under the Creative Commons Attribution 4.0 licence.",
                    "含芬蘭國土測量局（Maanmittauslaitos）10 公尺高程模型 2023 年 8 月的資料，依創用 CC 姓名標示 4.0 授權使用。",
                    "フィンランド国立土地測量局（Maanmittauslaitos）標高モデル 10 m（2023年8月）のデータを含みます（クリエイティブ・コモンズ 表示 4.0 国際ライセンス）。",
                ),
                listOf(
                    mmlLicence,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiStreetLevels",
                CreditText("Rovaniemi’s street levels", "羅瓦涅米的街道高度", "ロヴァニエミの道路の高さ"),
                CreditText(
                    "On Rovaniemi’s 3D map, how the roads rise and fall along Lapland’s slopes and river valleys.",
                    "羅瓦涅米的 3D 地圖上，道路沿拉普蘭坡地與河谷的起伏。",
                    "ロヴァニエミの3Dマップで、ラップランドの斜面や川谷に沿った道路の起伏を表すデータです。",
                ),
                CreditText(
                    "Source: Väylävirasto (Finnish Transport Infrastructure Agency) / Digiroad (CC BY 4.0) and the National Land Survey of Finland Elevation model 2 m, 08/2023 (CC BY 4.0). Smoothed along each street.",
                    "資料來源：芬蘭交通基礎設施局（Väylävirasto）／Digiroad（CC BY 4.0）與芬蘭國土測量局（Maanmittauslaitos）2 公尺高程模型 2023 年 8 月（CC BY 4.0）。沿道路中心線平滑過。",
                    "出典：Väylävirasto（フィンランド運輸インフラ庁）／Digiroad（CC BY 4.0）および National Land Survey of Finland Elevation model 2 m, 08/2023（CC BY 4.0）。各道路に沿って平滑化しています。",
                ),
                listOf(
                    CreditLink(CreditText("Digiroad"), DataSourceCreditsCatalog.DIGIROAD_URL),
                    CreditLink(CreditText("Elevation model 2 m", "2 公尺數值高程模型", "2m数値標高モデル"), "https://www.maanmittauslaitos.fi/en/maps-and-spatial-data/datasets-and-interfaces/product-descriptions/elevation-model-2-m"),
                    mmlLicence,
                    ccBy,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiPopulation",
                CreditText("Rovaniemi’s people", "羅瓦涅米的人口", "ロヴァニエミの人口"),
                CreditText(
                    "Where people live and work on Rovaniemi’s map, for how many ride from each station.",
                    "羅瓦涅米地圖上的人住在哪裡、在哪裡上班，用來算每一站有多少人搭車。",
                    "ロヴァニエミの地図で人が住む場所と働く場所。各駅の利用者数の計算に使います。",
                ),
                CreditText(
                    "Source: Statistics Finland, Population grid data 1 km × 1 km 2025 and Paavo – Open data by postal code area 2025, under the Creative Commons Attribution 4.0 licence; spread over the map’s buildings.",
                    "資料來源：芬蘭統計局（Statistics Finland）1 公里人口格網 2025 年、郵遞區開放統計 Paavo 2025 年，依創用 CC 姓名標示 4.0 授權使用；已依地圖上的建物細分。",
                    "出典：Statistics Finland, Population grid data 1 km × 1 km 2025 および Paavo – Open data by postal code area 2025、Creative Commons Attribution 4.0 ライセンスに基づき利用。地図上の建物に配分しています。",
                ),
                listOf(
                    ccBy,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiWeather",
                CreditText("Rovaniemi’s weather", "羅瓦涅米的天氣", "ロヴァニエミの天気"),
                CreditText(
                    "How often it rains, snows or thunders in each month on Rovaniemi’s map.",
                    "羅瓦涅米地圖上每個月多常下雨、下雪、打雷。",
                    "ロヴァニエミの地図で、月ごとに雨、雪、雷がどれくらいあるか。",
                ),
                CreditText(
                    "Finnish Meteorological Institute open data, CC BY 4.0: daily precipitation at Rovaniemi airport, 1998–2020, and lightning within 10 km of the town, 2011–2020, counted by month.",
                    "芬蘭氣象局開放資料，CC BY 4.0：羅瓦涅米機場 1998–2020 年的每日降水，與 2011–2020 年市區 10 公里內的閃電，按月計算。",
                    "フィンランド気象研究所オープンデータ、CC BY 4.0：ロヴァニエミ空港の日降水量（1998〜2020年）と、市から10km以内の落雷（2011〜2020年）を月別に集計。",
                ),
                listOf(
                    CreditLink(CreditText("Finnish Meteorological Institute open data", "芬蘭氣象局開放資料", "フィンランド気象研究所オープンデータ"), "https://en.ilmatieteenlaitos.fi/open-data"),
                    ccBy,
                ),
            ),
            DataSourceCreditEntry(
                "rovaniemiPlaceNames",
                CreditText("Lapland’s place names", "拉普蘭的地名", "ラップランドの地名"),
                CreditText(
                    "Lapland’s twenty-one municipalities and local settlement names for the current location label, station naming and city requests.",
                    "拉普蘭二十一個市鎮邊界與聚落名稱，用於目前位置顯示、車站命名與城市委託。",
                    "ラップランド21自治体と各地の集落名。現在地表示、駅名の設定、都市からの依頼に使います。",
                ),
                CreditText(
                    "Contains data from the National Land Survey of Finland Administrative Borders 1:100,000 (2026) and Geographic Names (09/2026), under the Creative Commons Attribution 4.0 licence.",
                    "含芬蘭國土測量局（Maanmittauslaitos）1:100,000 行政區界（2026）與地名資料庫（2026 年 9 月）的資料，依創用 CC 姓名標示 4.0 授權使用。",
                    "フィンランド国立土地測量局（Maanmittauslaitos）行政区画境界 1:100,000（2026）および地名データ（2026年9月）のデータを含みます（クリエイティブ・コモンズ 表示 4.0 国際ライセンス）。",
                ),
                listOf(
                    CreditLink(CreditText("Geographic Names (NLS)", "地名資料庫（芬蘭國土測量局）", "地名データ（フィンランド国立土地測量局）"), "https://www.maanmittauslaitos.fi/en/maps-and-spatial-data/datasets-and-interfaces/product-descriptions/geographic-names"),
                    mmlLicence,
                    ccBy,
                ),
            ),
        ),
    )
}
