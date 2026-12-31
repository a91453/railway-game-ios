// The data sources page: Fukuoka's map (Japan).
// One file of `DataSourceCredits` (DATA-CREDITS-PER-MAP): `sections(in:)` in
// DataSourceCredits.swift lists the sections in their order; the shared
// links and notices are there too.

extension DataSourceCredits {
    /// Decision 854: Fukuoka's map (`MapPacks/fukuoka`, made by
    /// `tools/fukuoka-map/`), credited once it is open.
    static func fukuokaSection(in language: DisplayLanguage) -> DataSourceSection {
        DataSourceSection(
            id: "fukuokaRailways",
            title: language.text("Fukuoka’s Railways", "福岡的鐵道"),
            credits: [
                DataSourceCredit(
                    id: "fukuokaSubway",
                    title: language.text("Fukuoka City Subway", "福岡市地鐵"),
                    detail: language.text(
                        "The Fukuoka City Subway’s three lines, the Kuko, Hakozaki and Nanakuma lines, with their stations’ names in Chinese, English and Japanese. There is no published timetable, so their trains run at estimated intervals.",
                        "福岡市地鐵的空港線、箱崎線與七隈線三條路線，車站有中文、英文與日文站名。沒有公開的時刻表，所以列車照估計的班距行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, platforms, tunnels, viaducts and line colours: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Fukuoka City Transportation Bureau or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、月台、隧道、高架與路線色：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與福岡市交通局、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // SHINKANSEN-SALE (decision 975): the Kyushu Shinkansen,
                // Hakata to Kumamoto (`MapPacks/fukuoka/kyushushinkansen.json`).
                DataSourceCredit(
                    id: "kyushuShinkansen",
                    title: language.text("Kyushu Shinkansen", "九州新幹線"),
                    detail: language.text(
                        "The Kyushu Shinkansen from Hakata to Kagoshima-Chuo, with its twelve stations’ names in Chinese, English and Japanese, running Mizuho, Sakura and Tsubame patterns at estimated times.",
                        "九州新幹線博多到鹿兒島中央全線，十二個車站有中文、英文與日文站名，含瑞穗、櫻花、燕子號停站模式，照估計的時刻行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, platforms, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、月台、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 998 (NISHI-KYUSHU-SALE): the Nishi-Kyushu Shinkansen,
                // Takeo-Onsen to Nagasaki, the Kyushu Shinkansen's second line
                // (`MapPacks/fukuoka/kyushushinkansen.json`, line `NK`);
                // credited from decision 2083.
                DataSourceCredit(
                    id: "nishiKyushuShinkansen",
                    title: language.text("Nishi-Kyushu Shinkansen", "西九州新幹線"),
                    detail: language.text(
                        "The Nishi-Kyushu Shinkansen from Takeo-Onsen to Nagasaki, with its five stations’ names in Chinese, English and Japanese. Its Kamome trains meet the Relay Kamome across the platform at Takeo-Onsen, at estimated times.",
                        "西九州新幹線武雄溫泉到長崎，五個車站有中文、英文與日文站名。海鷗號列車在武雄溫泉和海鷗接力號對面接續，照估計的時刻行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1028: the Relay Kamome, Hakata to Takeo-Onsen
                // (`MapPacks/fukuoka/jrkyushu.json`).
                DataSourceCredit(
                    id: "relayKamome",
                    title: language.text("Relay Kamome", "海鷗接力號"),
                    detail: language.text(
                        "JR Kyushu’s Relay Kamome from Hakata to Takeo-Onsen, with its six stations’ names in Chinese, English and Japanese. Its trains meet the Nishi-Kyushu Shinkansen across the platform at Takeo-Onsen, at estimated times.",
                        "JR九州海鷗接力號博多到武雄溫泉，六個車站有中文、英文與日文站名。列車在武雄溫泉和西九州新幹線對面接續，照估計的時刻行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, viaducts and the line colour: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、高架與路線色：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1144: the Hohi Line, Kumamoto to Oita, run by the
                // Kyushu Odan Express and the ASO BOY!
                // (`MapPacks/fukuoka/jrkyushu.json`).
                DataSourceCredit(
                    id: "hohiLine",
                    title: language.text("Hohi Line", "豐肥本線"),
                    detail: language.text(
                        "JR Kyushu’s Hohi Line from Kumamoto over Aso to Oita, with its eleven stations’ names in Chinese, English and Japanese. Its trains are the ASO BOY! and run to JR Kyushu’s timetable of its limited expresses; it has overhead wire only from Kumamoto to Higo-Ozu.",
                        "JR九州豐肥本線熊本經阿蘇到大分，十一個車站有中文、英文與日文站名。列車是 ASO BOY!，照 JR九州特急的時刻表行駛；只有熊本到肥後大津有架空線。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1147: the Nippo Line, Kokura to Oita and on to
                // Miyazaki Airport, run by its limited expresses
                // (`MapPacks/fukuoka/jrkyushu.json`).
                DataSourceCredit(
                    id: "nippoLine",
                    title: language.text("Nippo Line", "日豐本線"),
                    detail: language.text(
                        "JR Kyushu’s Nippo Line from Kokura to Oita and on to Miyazaki Airport, with its stations’ names in Chinese, English and Japanese. Its trains are the Sonic, the Nichirin and the Hyuga and run to JR Kyushu’s timetable of its limited expresses.",
                        "JR九州日豐本線小倉到大分，再到宮崎機場，車站有中文、英文與日文站名。列車是音速號、日輪號與日向號，照 JR九州特急的時刻表行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1029: the Sanyo Shinkansen, Hakata to Kokura; decision
                // 1120, on to Shin-Iwakuni
                // (`MapPacks/fukuoka/sanyoshinkansen.json`).
                DataSourceCredit(
                    id: "sanyoShinkansen",
                    title: language.text("Sanyo Shinkansen", "山陽新幹線"),
                    detail: language.text(
                        "JR West’s Sanyo Shinkansen from Hakata to Shin-Iwakuni, with its seven stations’ names in Chinese, English and Japanese, at estimated times.",
                        "JR西日本山陽新幹線博多到新岩國，七個車站有中文、英文與日文站名，照估計的時刻行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with West Japan Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與西日本旅客鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1041: the Kumamoto City Tram's Lines A and B
                // (`MapPacks/fukuoka/kumamotocity.json`), stations and
                // timetable from the operator's own GTFS feed (CC BY 2.1 JP).
                DataSourceCredit(
                    id: "kumamotoTram",
                    title: language.text("Kumamoto City Tram", "熊本市電"),
                    detail: language.text(
                        "The Kumamoto City Tram’s Lines A and B, with their stops’ names in Chinese, English and Japanese and their trams’ real timetable.",
                        "熊本市電 A 系統與 B 系統，電車站有中文、英文與日文站名，電車照真實時刻表行駛。"
                    ),
                    notice: language.text(
                        "Stops, their names and the timetable: Kumamoto City Transportation Bureau’s GTFS data (熊本市交通局), CC BY 2.1 JP, changed for the game. Track and depots: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Kumamoto City Transportation Bureau.",
                        "電車站、站名與時刻表：熊本市交通局的 GTFS 資料，CC BY 2.1 JP，為遊戲改過。軌道與車庫：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與熊本市交通局沒有任何關係。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("Kumamoto City Tram GTFS data", "熊本市電 GTFS 資料"), url: "https://gtfs-data.jp/search?target_feed=kumamoto-shiden/kumamotoshiden"),
                        DataSourceCredit.Link(title: "CC BY 2.1 JP", url: "https://creativecommons.org/licenses/by/2.1/jp/"),
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1102: the Nagasaki Electric Tramway's Routes 1 and
                // 3, and Route 5 since (`MapPacks/fukuoka/nagasakitram.json`), stops, their
                // names and the minutes between them from the operator's
                // route pages; the timetable laid out from its first and
                // last trams and headways.
                DataSourceCredit(
                    id: "nagasakiTram",
                    title: language.text("Nagasaki Electric Tramway", "長崎電氣軌道"),
                    detail: language.text(
                        "The Nagasaki Electric Tramway’s Routes 1, 3 and 5, with their stops’ names in Chinese, English and Japanese, at estimated times.",
                        "長崎電氣軌道 1、3、5 號系統，電車站有中文、英文與日文站名，照估計的時刻行駛。"
                    ),
                    notice: language.text(
                        "Stops, their names and the minutes between them, first and last trams and headways: the Nagasaki Electric Tramway’s route information (長崎電気軌道), changed for the game. Track and depots: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Nagasaki Electric Tramway.",
                        "電車站、站名、站間分鐘、首末班與班距：長崎電氣軌道公布的路線資訊，為遊戲改過。軌道與車庫：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與長崎電氣軌道沒有任何關係。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("Nagasaki Electric Tramway", "長崎電氣軌道"), url: "https://www.naga-den.com/pages/9/"),
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1119: the Kagoshima City Tram's Routes 1 and 2
                // (`MapPacks/fukuoka/kagoshimatram.json`), stops and their
                // names from the operator's route map, the timetable from
                // its timetable at each stop.
                DataSourceCredit(
                    id: "kagoshimaTram",
                    title: language.text("Kagoshima City Tram", "鹿兒島市電"),
                    detail: language.text(
                        "The Kagoshima City Tram’s Routes 1 and 2, with their stops’ names in Chinese, English and Japanese, to its timetable.",
                        "鹿兒島市電 1、2 系統，電車站有中文、英文與日文站名，照它的時刻表行駛。"
                    ),
                    notice: language.text(
                        "Stops, their names and the timetable: Kagoshima City Transportation Bureau’s route map and timetables at each stop (鹿児島市交通局), changed for the game. Track and depots: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Kagoshima City Transportation Bureau.",
                        "電車站、站名與時刻表：鹿兒島市交通局的路線圖與各站時刻表，為遊戲改過。軌道與車庫：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與鹿兒島市交通局沒有任何關係。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("Kagoshima City Transportation Bureau", "鹿兒島市交通局"), url: "https://www.kotsu-city-kagoshima.jp/"),
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1272: the Kitakyushu Monorail's Kokura Line
                // (`MapPacks/fukuoka/kitakyushumonorail.json`, decision 1259's
                // data), its times estimated from the operator's.
                DataSourceCredit(
                    id: "kitakyushuMonorail",
                    title: language.text("Kitakyushu Monorail", "北九州單軌電車"),
                    detail: language.text(
                        "The Kitakyushu Monorail from Kokura to Kikugaoka, with its stations’ names in Chinese, English and Japanese, at estimated times.",
                        "北九州單軌電車小倉到企救丘，車站有中文、英文與日文站名，照估計的時刻行駛。"
                    ),
                    notice: language.text(
                        "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, viaducts and depot: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kitakyushu Rapid Railway Company or the Government of Japan.",
                        "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、高架與機廠：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與北九州高速鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // FUKUOKA-GROUND: the pack's base map, buildings, heights and people.
                DataSourceCredit(
                    id: "fukuokaMap",
                    title: language.text("Fukuoka’s map", "福岡的地圖"),
                    detail: language.text(
                        "On Fukuoka’s map, the sea and rivers, roads, parks, the airport and place names, on the flat map and the 3D map.",
                        "福岡地圖上的海與河川、道路、公園、機場與地名，平面地圖與 3D 地圖都用。"
                    ),
                    notice: language.text(
                        "© OpenMapTiles © OpenStreetMap contributors. The map data is © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. The tiles’ layers follow the OpenMapTiles schema (CC BY 4.0).",
                        "© OpenMapTiles © OpenStreetMap 貢獻者。地圖資料 © OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。圖層照 OpenMapTiles 的格式（CC BY 4.0）。"
                    ),
                    links: [
                        openStreetMapCopyright(in: language),
                    ]
                ),
                DataSourceCredit(
                    id: "fukuokaBuildings",
                    title: language.text("Fukuoka’s buildings", "福岡的建物"),
                    detail: language.text(
                        "On Fukuoka’s map, the outlines and uses of the buildings on the 3D map, and their storeys where they are recorded or measured.",
                        "福岡地圖上，3D 地圖裡建物的外形與用途，有記錄或實測的還有樓層數。"
                    ),
                    notice: language.text(
                        "© OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. Outlines, uses and measured heights of the buildings OpenStreetMap does not have, and measured heights of those it has without storeys: MLIT’s 3D city models, 「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成. Where neither has a building: Overture Maps Foundation (overturemaps.org), buildings, release 2026-12-16.0 (ODbL 1.0), its outlines from Microsoft ML Building Footprints (ODbL 1.0) and Qian Shi et al., East Asian buildings, Zenodo, 2023 (CC BY 4.0). Takeo-Onsen Station’s 3D shape: 3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）（https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022）を加工して作成. Kurume Station’s 3D shape: 3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）（https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020）を加工して作成. Kokura Station’s 3D shape: 3D都市モデル（Project PLATEAU）北九州市（2020）（国土交通省／北九州市）（https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020）を加工して作成. Tosu Station’s 3D shape: 3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）（https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）を加工して作成. Sasebo Station’s and Huis Ten Bosch’s 3D shapes: 3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）（https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）を加工して作成. Tokuyama Station’s 3D shape: 3D都市モデル（Project PLATEAU）周南市（2024）（国土交通省／周南市）（https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024）を加工して作成. Nobeoka Station’s 3D shape: 3D都市モデル（Project PLATEAU）延岡市（2023）（国土交通省／延岡市）（https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023）を加工して作成. Storeys that are neither recorded nor measured are this game’s estimate.",
                        "© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。OpenStreetMap 以外之建物外形、用途與實測樓高，以及 OpenStreetMap 有建物但沒標樓層者的實測樓高：「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成（以日本國土交通省 3D 都市模型加工製作）。兩者都沒有的建物：Overture Maps Foundation（overturemaps.org）建物，2026-12-16.0 版（ODbL 1.0），外形來自 Microsoft ML Building Footprints（ODbL 1.0）與 Qian Shi 等人的東亞建物資料，Zenodo，2023（CC BY 4.0）。武雄溫泉站造型：3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）（https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022）を加工して作成。久留米站造型：3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）（https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020）を加工して作成。小倉站造型：3D都市モデル（Project PLATEAU）北九州市（2020）（国土交通省／北九州市）（https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020）を加工して作成。鳥栖站造型：3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）（https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）を加工して作成。佐世保站與豪斯登堡造型：3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）（https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）を加工して作成。德山站造型：3D都市モデル（Project PLATEAU）周南市（2024）（国土交通省／周南市）（https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024）を加工して作成。延岡站造型：3D都市モデル（Project PLATEAU）延岡市（2023）（国土交通省／延岡市）（https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023）を加工して作成。沒有記錄也沒有實測的樓層數是本遊戲的估計。"
                    ),
                    links: [
                        openStreetMapCopyright(in: language),
                        DataSourceCredit.Link(title: "Overture Maps", url: overtureURL),
                        DataSourceCredit.Link(title: language.text("East Asian buildings", "東亞建物資料"), url: eastAsianBuildingsURL),
                        DataSourceCredit.Link(title: "Project PLATEAU", url: "https://www.mlit.go.jp/plateau/site-policy/"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Takeo City (2022)", "Project PLATEAU：武雄市（2022）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Kurume City (2020)", "Project PLATEAU：久留米市（2020）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Kitakyushu City (2020)", "Project PLATEAU：北九州市（2020）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Tosu City (2025)", "Project PLATEAU：鳥栖市（2025）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Sasebo City (2022)", "Project PLATEAU：佐世保市（2022）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Shunan City (2024)", "Project PLATEAU：周南市（2024）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Nobeoka City (2023)", "Project PLATEAU：延岡市（2023）"), url: "https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023"),
                    ]
                ),
                DataSourceCredit(
                    id: "fukuokaTerrain",
                    title: language.text("Fukuoka’s terrain", "福岡的地形"),
                    detail: language.text(
                        "Fukuoka’s hills and plains: how high the ground is where track is laid, and the hill shading of the map.",
                        "福岡的山丘與平原：軌道鋪設處地面多高，以及地圖上山的陰影。"
                    ),
                    notice: language.text(
                        "Made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成).",
                        "国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。"
                    ),
                    links: [
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1223: the levels Kyushu's streets keep across all
                // eight prefectures (`<part>/road_levels.dat`), sampled from
                // GSI 1 m / 5 m / 10 m elevation tiles along OpenStreetMap's
                // ground streets.
                DataSourceCredit(
                    id: "fukuokaStreetLevels",
                    title: language.text("Fukuoka’s street levels", "福岡的街道高度"),
                    detail: language.text(
                        "On Fukuoka and Kyushu’s 3D map, how the roads rise and fall along the hills.",
                        "福岡與九州的 3D 地圖上，道路沿山坡的起伏。"
                    ),
                    notice: language.text(
                        "Made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成) along streets from © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0; smoothed along each street.",
                        "国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚沿 © OpenStreetMap 貢獻者〔依 ODbL 1.0 授權〕的道路中心線加工製作並平滑）。"
                    ),
                    links: [
                        gsiTermsOfUse(in: language),
                        openStreetMapCopyright(in: language),
                    ]
                ),
                DataSourceCredit(
                    id: "fukuokaPopulation",
                    title: language.text("Fukuoka’s people", "福岡的人口"),
                    detail: language.text(
                        "Where people live and where they work on Fukuoka’s map, for how many ride from each station and where they go.",
                        "福岡地圖上的人住在哪裡、在哪裡上班，用來算每一站有多少人搭車、要去哪裡。"
                    ),
                    notice: language.text(
                        "Made by processing the 2020 Population Census and the 2021 Economic Census for Business Activity, 500 m grids (Statistics Bureau, Ministry of Internal Affairs and Communications), from e-Stat, the portal site of official statistics of Japan (「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成). Each 500 m cell’s people and workers are spread evenly over it.",
                        "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（以日本總務省統計局 2020 年國勢調查與 2021 年經濟普查的 500 公尺網格加工製作，資料取自政府統計入口網站 e-Stat）。每個 500 公尺格的人與上班的人平均分在格內。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("e-Stat terms of use", "e-Stat 使用條款"), url: "https://www.e-stat.go.jp/terms-of-use"),
                    ]
                ),
                // Decision 1003: the months' rain and thunder
                // (`Disruptions.countryRain`).
                DataSourceCredit(
                    id: "fukuokaWeather",
                    title: language.text("Kyushu’s weather", "九州的天氣"),
                    detail: language.text(
                        "How often it rains or thunders in each month in each part of Kyushu’s map.",
                        "九州地圖上各地每個月多常下雨、打雷。"
                    ),
                    notice: language.text(
                        "Japan Meteorological Agency, normals of 1991–2020 at Fukuoka, Saga, Nagasaki and Kumamoto: days with 1.0 mm of precipitation or more and days with thunder (edited).",
                        "日本氣象廳 1991–2020 年平年值（福岡、佐賀、長崎、熊本）：日降水量 1.0 毫米以上日數與雷日數（經加工）。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("Japan Meteorological Agency: normals", "日本氣象廳：平年值"), url: "https://www.data.jma.go.jp/obd/stats/data/mdrr/normal/index.html"),
                    ]
                ),
                // FUKUOKA-OPEN: Fukuoka Airport on Fukuoka's map
                // (`AirportCatalog.overseasPlaces`).
                DataSourceCredit(
                    id: "fukuokaAirport",
                    title: language.text("Fukuoka Airport", "福岡機場"),
                    detail: language.text(
                        "On Fukuoka’s map, how many passengers and flights the airport has in a day, and its flights to Taiwan.",
                        "福岡地圖上機場一天有多少旅客與航班，以及飛台灣的航線。"
                    ),
                    notice: language.text(
                        "Passengers of 2025 and flights of the year to March 2026: Fukuoka City, from the Ministry of Land, Infrastructure, Transport and Tourism’s airport figures. Flights to Taiwan: Civil Aviation Administration, Ministry of Transportation and Communications (Taiwan), Civil Aviation Statistics annual report 2025. Position: OpenStreetMap contributors. The game is not affiliated with Fukuoka International Airport.",
                        "2025 年的旅客與 2025 年度（到 2026 年 3 月）的航班：福岡市整理的日本國土交通省機場統計。飛台灣的航線：交通部民用航空局《民航統計年報》2025 年。位置：OpenStreetMap 貢獻者。本遊戲與福岡國際機場沒有任何關係。"
                    ),
                    links: [
                        civilAviation(in: language),
                        DataSourceCredit.Link(title: language.text("Fukuoka City: Fukuoka Airport", "福岡市：福岡空港について"), url: "https://www.city.fukuoka.lg.jp/shisei/kotsu-toshiseibi/kukouchosa.html"),
                    ]
                ),
                // Decision 991: the map's other airports
                // (`AirportCatalog.overseasPlaces`).
                DataSourceCredit(
                    id: "kyushuAirports",
                    title: language.text("Kumamoto, Saga, Kitakyushu, Amakusa, Nagasaki, Iki, Kagoshima, Yamaguchi Ube, Iwakuni Kintaikyo, Oita and Miyazaki Airports", "熊本、佐賀、北九州、天草、長崎、壹岐、鹿兒島、山口宇部、岩國錦帶橋、大分、宮崎機場"),
                    detail: language.text(
                        "On Fukuoka’s map, how many passengers and flights each of these airports has in a day.",
                        "福岡地圖上這十一座機場一天各有多少旅客與航班。"
                    ),
                    notice: language.text(
                        "Passengers and flights of 2025: the Ministry of Land, Infrastructure, Transport and Tourism (Japan), airport survey 2025. Positions: OpenStreetMap contributors. The game is not affiliated with the airports.",
                        "2025 年的旅客與航班：日本國土交通省《令和 7 年空港管理狀況調書》。位置：OpenStreetMap 貢獻者。本遊戲與這十一座機場沒有任何關係。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("MLIT: airport figures", "國土交通省：空港管理狀況"), url: "https://www.mlit.go.jp/koku/15_bf_000185.html"),
                    ]
                ),
                // Decision 1248: Kyushu & Yamaguchi municipalities, wards and
                // settlements (`MapPacks/fukuoka/place_names.json`).
                DataSourceCredit(
                    id: "fukuokaPlaceNames",
                    title: language.text("Kyushu and Yamaguchi place names", "九州與山口的地名"),
                    detail: language.text(
                        "Municipalities, designated-city wards and local district names across Kyushu and Yamaguchi for the current location label, station naming and city requests.",
                        "九州七縣與山口縣的市區町村、政令指定都市行政區與各地名，用於目前位置顯示、車站命名與城市委託。"
                    ),
                    notice: language.text(
                        "Municipality and ward boundaries and locality centroids: made by processing 2020 Population Census small-area boundaries (Statistics Bureau, Ministry of Internal Affairs and Communications) from e-Stat (「令和2年国勢調査」小地域境界（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成). Municipal codes and readings: Ministry of Internal Affairs and Communications (PDL 1.0). Locality romanizations: Japan Post postal code data. Multilingual labels: Wikidata (CC0).",
                        "「令和2年国勢調査」小地域境界（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（以日本總務省統計局 2020 年國勢調查小地域邊界與中心點溶解並簡化製作，資料取自政府統計入口網站 e-Stat）。地方公共團體代碼與讀音：總務省（PDL 1.0）。地名羅馬字：日本郵便郵遞區號資料。多語對照：Wikidata（CC0）。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("e-Stat terms of use", "e-Stat 使用條款"), url: "https://www.e-stat.go.jp/terms-of-use"),
                        DataSourceCredit.Link(title: language.text("MIC municipal codes", "總務省地方公共團體代碼"), url: "https://www.soumu.go.jp/denshijiti/code.html"),
                        DataSourceCredit.Link(title: language.text("Japan Post postal data", "日本郵便郵遞區號資料"), url: "https://www.post.japanpost.jp/zipcode/dl/readme_ro.html"),
                    ]
                ),
            ],
            footer: japanProcessingNote(in: language)
        )
    }

    /// National Land Numerical Information's railway data (MLIT); Kansai's
    /// section credits it too (decision 1262).
    static func landNumericalRailwayData(in language: DisplayLanguage) -> DataSourceCredit.Link {
        DataSourceCredit.Link(title: language.text("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ"), url: "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html")
    }
}
