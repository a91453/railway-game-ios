package io.github.a91453.railwaygame.data

/**
 * Decision 1973: Kyushu's map: iOS's `DataSourceCredits+Fukuoka.swift`,
 * entry by entry with the same ids, texts and links. `DataSourceCreditsParityTest`
 * compares them, so a source reworded there is reworded here in the same words.
 */
internal object KyushuCredits {
    private val ccBy = CreditLink(CreditText("CC BY 4.0"), DataSourceCreditsCatalog.CC_BY_URL)
    private val osmCopyright = CreditLink(CreditText("OpenStreetMap copyright", "OpenStreetMap 版權", "OpenStreetMap 著作権"), DataSourceCreditsCatalog.OSM_COPYRIGHT_URL)
    private val gsiTerms = CreditLink(CreditText("GSI Terms of Use (PDL 1.0)", "國土地理院使用條款（PDL 1.0）", "国土地理院コンテンツ利用規約（PDL1.0）"), DataSourceCreditsCatalog.GSI_TERMS_URL)
    private val eStatTerms = CreditLink(CreditText("e-Stat terms of use", "e-Stat 使用條款", "e-Stat 利用規約"), DataSourceCreditsCatalog.ESTAT_TERMS_URL)

    val section = DataSourceCreditSection(
        CreditSectionId.KYUSHU,
        CreditText("Kyushu and Yamaguchi", "九州與山口", "九州・山口"),
        listOf(
            DataSourceCreditEntry(
                "fukuokaSubway",
                CreditText("Fukuoka City Subway", "福岡市地鐵", "福岡市地下鉄"),
                CreditText(
                    "The Fukuoka City Subway’s three lines, the Kuko, Hakozaki and Nanakuma lines, with their stations’ names in Chinese, English and Japanese. There is no published timetable, so their trains run at estimated intervals.",
                    "福岡市地鐵的空港線、箱崎線與七隈線三條路線，車站有中文、英文與日文站名。沒有公開的時刻表，所以列車照估計的班距行駛。",
                    "福岡市地下鉄の空港線・箱崎線・七隈線の3路線で、駅名は中国語・英語・日本語です。公開された時刻表がないため、列車は推定の運転間隔で走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, platforms, tunnels, viaducts and line colours: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Fukuoka City Transportation Bureau or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、月台、隧道、高架與路線色：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與福岡市交通局、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、ホーム、トンネル、高架、路線色：© OpenStreetMap contributors, ODbL 1.0。線路中心線は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは福岡市交通局および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "kyushuShinkansen",
                CreditText("Kyushu Shinkansen", "九州新幹線", "九州新幹線"),
                CreditText(
                    "The Kyushu Shinkansen from Hakata to Kagoshima-Chuo, with its twelve stations’ names in Chinese, English and Japanese, running Mizuho, Sakura and Tsubame patterns at estimated times.",
                    "九州新幹線博多到鹿兒島中央全線，十二個車站有中文、英文與日文站名，含瑞穗、櫻花、燕子號停站模式，照估計的時刻行駛。",
                    "博多〜鹿児島中央間の九州新幹線全線で、12駅の駅名は中国語・英語・日本語です。みずほ・さくら・つばめの停車パターンを含み、推定の時刻で走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, platforms, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、月台、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、ホーム、トンネル、高架：© OpenStreetMap contributors, ODbL 1.0。線路中心線および未記載の橋梁は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは九州旅客鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "nishiKyushuShinkansen",
                CreditText("Nishi-Kyushu Shinkansen", "西九州新幹線", "西九州新幹線"),
                CreditText(
                    "The Nishi-Kyushu Shinkansen from Takeo-Onsen to Nagasaki, with its five stations’ names in Chinese, English and Japanese. Its Kamome trains meet the Relay Kamome across the platform at Takeo-Onsen, at estimated times.",
                    "西九州新幹線武雄溫泉到長崎，五個車站有中文、英文與日文站名。海鷗號列車在武雄溫泉和海鷗接力號對面接續，照估計的時刻行駛。",
                    "武雄温泉〜長崎間の西九州新幹線で、5駅の駅名は中国語・英語・日本語です。かもめは武雄温泉でリレーかもめと対面乗り換えで接続し、推定の時刻で走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、トンネル、高架：© OpenStreetMap contributors, ODbL 1.0。線路中心線および未記載の橋梁は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは九州旅客鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "relayKamome",
                CreditText("Relay Kamome", "海鷗接力號", "リレーかもめ"),
                CreditText(
                    "JR Kyushu’s Relay Kamome from Hakata to Takeo-Onsen, with its six stations’ names in Chinese, English and Japanese. Its trains meet the Nishi-Kyushu Shinkansen across the platform at Takeo-Onsen, at estimated times.",
                    "JR九州海鷗接力號博多到武雄溫泉，六個車站有中文、英文與日文站名。列車在武雄溫泉和西九州新幹線對面接續，照估計的時刻行駛。",
                    "博多〜武雄温泉間のJR九州リレーかもめで、6駅の駅名は中国語・英語・日本語です。武雄温泉で西九州新幹線と対面乗り換えで接続し、推定の時刻で走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, viaducts and the line colour: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、高架與路線色：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、高架、路線色：© OpenStreetMap contributors, ODbL 1.0。線路中心線および未記載の橋梁は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは九州旅客鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hohiLine",
                CreditText("Hohi Line", "豐肥本線", "豊肥本線"),
                CreditText(
                    "JR Kyushu’s Hohi Line from Kumamoto over Aso to Oita, with its eleven stations’ names in Chinese, English and Japanese. Its trains are the ASO BOY! and run to JR Kyushu’s timetable of its limited expresses; it has overhead wire only from Kumamoto to Higo-Ozu.",
                    "JR九州豐肥本線熊本經阿蘇到大分，十一個車站有中文、英文與日文站名。列車是 ASO BOY!，照 JR九州特急的時刻表行駛；只有熊本到肥後大津有架空線。",
                    "熊本から阿蘇を越えて大分へ向かうJR九州豊肥本線で、11駅の駅名は中国語・英語・日本語です。列車はあそぼーい！で、JR九州の特急の時刻表どおりに走ります。架線があるのは熊本〜肥後大津間だけです。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、トンネル、高架：© OpenStreetMap contributors, ODbL 1.0。線路中心線および未記載の橋梁は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは九州旅客鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "nippoLine",
                CreditText("Nippo Line", "日豐本線", "日豊本線"),
                CreditText(
                    "JR Kyushu’s Nippo Line from Kokura to Oita and on to Miyazaki Airport, with its stations’ names in Chinese, English and Japanese. Its trains are the Sonic, the Nichirin and the Hyuga and run to JR Kyushu’s timetable of its limited expresses.",
                    "JR九州日豐本線小倉到大分，再到宮崎機場，車站有中文、英文與日文站名。列車是音速號、日輪號與日向號，照 JR九州特急的時刻表行駛。",
                    "小倉から大分を経て宮崎空港へ向かうJR九州日豊本線で、駅名は中国語・英語・日本語です。列車はソニック・にちりん・ひゅうがで、JR九州の特急の時刻表どおりに走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kyushu Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與九州旅客鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、トンネル、高架：© OpenStreetMap contributors, ODbL 1.0。線路中心線および未記載の橋梁は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは九州旅客鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "sanyoShinkansen",
                CreditText("Sanyo Shinkansen", "山陽新幹線", "山陽新幹線"),
                CreditText(
                    "JR West’s Sanyo Shinkansen from Hakata to Shin-Iwakuni, with its seven stations’ names in Chinese, English and Japanese, at estimated times.",
                    "JR西日本山陽新幹線博多到新岩國，七個車站有中文、英文與日文站名，照估計的時刻行駛。",
                    "博多〜新岩国間のJR西日本山陽新幹線で、7駅の駅名は中国語・英語・日本語です。列車は推定の時刻で走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with West Japan Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線與漏標橋梁以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與西日本旅客鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、トンネル、高架：© OpenStreetMap contributors, ODbL 1.0。線路中心線および未記載の橋梁は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは西日本旅客鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "kumamotoTram",
                CreditText("Kumamoto City Tram", "熊本市電", "熊本市電"),
                CreditText(
                    "The Kumamoto City Tram’s Lines A and B, with their stops’ names in Chinese, English and Japanese and their trams’ real timetable.",
                    "熊本市電 A 系統與 B 系統，電車站有中文、英文與日文站名，電車照真實時刻表行駛。",
                    "熊本市電のA系統とB系統。電停名は中国語・英語・日本語で、電車は実際の時刻表どおりに走ります。",
                ),
                CreditText(
                    "Stops, their names and the timetable: Kumamoto City Transportation Bureau’s GTFS data (熊本市交通局), CC BY 2.1 JP, changed for the game. Track and depots: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Kumamoto City Transportation Bureau.",
                    "電車站、站名與時刻表：熊本市交通局的 GTFS 資料，CC BY 2.1 JP，為遊戲改過。軌道與車庫：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與熊本市交通局沒有任何關係。",
                    "電停、電停名と時刻表：熊本市交通局のGTFSデータ、CC BY 2.1 JP、ゲーム用に加工。軌道と車庫：© OpenStreetMap contributors、ODbL 1.0。線路中心線は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは熊本市交通局とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Kumamoto City Tram GTFS data", "熊本市電 GTFS 資料", "熊本市電 GTFS データ"), "https://gtfs-data.jp/search?target_feed=kumamoto-shiden/kumamotoshiden"),
                    CreditLink(CreditText("CC BY 2.1 JP"), "https://creativecommons.org/licenses/by/2.1/jp/"),
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "nagasakiTram",
                CreditText("Nagasaki Electric Tramway", "長崎電氣軌道", "長崎電気軌道"),
                CreditText(
                    "The Nagasaki Electric Tramway’s Routes 1, 3 and 5, with their stops’ names in Chinese, English and Japanese, at estimated times.",
                    "長崎電氣軌道 1、3、5 號系統，電車站有中文、英文與日文站名，照估計的時刻行駛。",
                    "長崎電気軌道の1系統・3系統・5系統。電停名は中国語・英語・日本語で、電車は推定の時刻で走ります。",
                ),
                CreditText(
                    "Stops, their names and the minutes between them, first and last trams and headways: the Nagasaki Electric Tramway’s route information (長崎電気軌道), changed for the game. Track and depots: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Nagasaki Electric Tramway.",
                    "電車站、站名、站間分鐘、首末班與班距：長崎電氣軌道公布的路線資訊，為遊戲改過。軌道與車庫：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與長崎電氣軌道沒有任何關係。",
                    "電停・電停名・電停間の所要分・始発と終電・運転間隔：長崎電気軌道の路線案内を、ゲーム用に加工。線路と車庫：© OpenStreetMap contributors、ODbL 1.0。線路中心線は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは長崎電気軌道とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Nagasaki Electric Tramway", "長崎電氣軌道", "長崎電気軌道"), "https://www.naga-den.com/pages/9/"),
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "kagoshimaTram",
                CreditText("Kagoshima City Tram", "鹿兒島市電", "鹿児島市電"),
                CreditText(
                    "The Kagoshima City Tram’s Routes 1 and 2, with their stops’ names in Chinese, English and Japanese, to its timetable.",
                    "鹿兒島市電 1、2 系統，電車站有中文、英文與日文站名，照它的時刻表行駛。",
                    "鹿児島市電の1系統と2系統。電停名は中国語・英語・日本語で、電車は時刻表どおりに走ります。",
                ),
                CreditText(
                    "Stops, their names and the timetable: Kagoshima City Transportation Bureau’s route map and timetables at each stop (鹿児島市交通局), changed for the game. Track and depots: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with the Kagoshima City Transportation Bureau.",
                    "電車站、站名與時刻表：鹿兒島市交通局的路線圖與各站時刻表，為遊戲改過。軌道與車庫：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與鹿兒島市交通局沒有任何關係。",
                    "電停、電停名と時刻表：鹿児島市交通局の路線図と電停ごとの時刻表、ゲーム用に加工。軌道と車庫：© OpenStreetMap contributors、ODbL 1.0。線路中心線は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは鹿児島市交通局とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Kagoshima City Transportation Bureau", "鹿兒島市交通局", "鹿児島市交通局"), "https://www.kotsu-city-kagoshima.jp/"),
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "kitakyushuMonorail",
                CreditText("Kitakyushu Monorail", "北九州單軌電車", "北九州モノレール"),
                CreditText(
                    "The Kitakyushu Monorail from Kokura to Kikugaoka, with its stations’ names in Chinese, English and Japanese, at estimated times.",
                    "北九州單軌電車小倉到企救丘，車站有中文、英文與日文站名，照估計的時刻行駛。",
                    "小倉〜企救丘間の北九州モノレールで、駅名は中国語・英語・日本語です。列車は推定の時刻で走ります。",
                ),
                CreditText(
                    "Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). Track, viaducts and depot: © OpenStreetMap contributors, ODbL 1.0; track centrelines aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). The game is not affiliated with Kitakyushu Rapid Railway Company or the Government of Japan.",
                    "車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。軌道、高架與機廠：© OpenStreetMap 貢獻者，ODbL 1.0；軌道中心線以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。本遊戲與北九州高速鐵道、日本政府沒有任何關係。",
                    "駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。線路、高架、車両基地：© OpenStreetMap contributors, ODbL 1.0。線路中心線は国土地理院最適化ベクトルタイルを加工して作成。本ゲームは北九州高速鉄道株式会社および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaMap",
                CreditText("Fukuoka’s map", "福岡的地圖", "福岡の地図"),
                CreditText(
                    "On Fukuoka’s map, the sea and rivers, roads, parks, the airport and place names, on the flat map and the 3D map.",
                    "福岡地圖上的海與河川、道路、公園、機場與地名，平面地圖與 3D 地圖都用。",
                    "福岡の地図の海と川、道路、公園、空港、地名。平面地図と3D地図の両方で使います。",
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
                "fukuokaBuildings",
                CreditText("Fukuoka’s buildings", "福岡的建物", "福岡の建物"),
                CreditText(
                    "On Fukuoka’s map, the outlines and uses of the buildings on the 3D map, and their storeys where they are recorded or measured.",
                    "福岡地圖上，3D 地圖裡建物的外形與用途，有記錄或實測的還有樓層數。",
                    "福岡の3D地図の建物の形と用途、および記録または実測のある階数。",
                ),
                CreditText(
                    "© OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. Outlines, uses and measured heights of the buildings OpenStreetMap does not have, and measured heights of those it has without storeys: MLIT’s 3D city models, 「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成. Where neither has a building: Overture Maps Foundation (overturemaps.org), buildings, release 2026-12-16.0 (ODbL 1.0), its outlines from Microsoft ML Building Footprints (ODbL 1.0) and Qian Shi et al., East Asian buildings, Zenodo, 2023 (CC BY 4.0). Takeo-Onsen Station’s 3D shape: 3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）（https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022）を加工して作成. Kurume Station’s 3D shape: 3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）（https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020）を加工して作成. Kokura Station’s 3D shape: 3D都市モデル（Project PLATEAU）北九州市（2020）（国土交通省／北九州市）（https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020）を加工して作成. Tosu Station’s 3D shape: 3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）（https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）を加工して作成. Sasebo Station’s and Huis Ten Bosch’s 3D shapes: 3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）（https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）を加工して作成. Tokuyama Station’s 3D shape: 3D都市モデル（Project PLATEAU）周南市（2024）（国土交通省／周南市）（https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024）を加工して作成. Nobeoka Station’s 3D shape: 3D都市モデル（Project PLATEAU）延岡市（2023）（国土交通省／延岡市）（https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023）を加工して作成. Storeys that are neither recorded nor measured are this game’s estimate.",
                    "© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。OpenStreetMap 以外之建物外形、用途與實測樓高，以及 OpenStreetMap 有建物但沒標樓層者的實測樓高：「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成（以日本國土交通省 3D 都市模型加工製作）。兩者都沒有的建物：Overture Maps Foundation（overturemaps.org）建物，2026-12-16.0 版（ODbL 1.0），外形來自 Microsoft ML Building Footprints（ODbL 1.0）與 Qian Shi 等人的東亞建物資料，Zenodo，2023（CC BY 4.0）。武雄溫泉站造型：3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）（https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022）を加工して作成。久留米站造型：3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）（https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020）を加工して作成。小倉站造型：3D都市モデル（Project PLATEAU）北九州市（2020）（国土交通省／北九州市）（https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020）を加工して作成。鳥栖站造型：3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）（https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）を加工して作成。佐世保站與豪斯登堡造型：3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）（https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）を加工して作成。德山站造型：3D都市モデル（Project PLATEAU）周南市（2024）（国土交通省／周南市）（https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024）を加工して作成。延岡站造型：3D都市モデル（Project PLATEAU）延岡市（2023）（国土交通省／延岡市）（https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023）を加工して作成。沒有記錄也沒有實測的樓層數是本遊戲的估計。",
                    "© OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用、2026年12月までのデータです。OpenStreetMap にない建物の形状・用途・実測の高さと、OpenStreetMap にあって階数のない建物の実測の高さ：「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成。どちらにもない建物：Overture Maps Foundation（overturemaps.org）buildings、リリース 2026-12-16.0（ODbL 1.0）。形状は Microsoft ML Building Footprints（ODbL 1.0）と Qian Shi et al., East Asian buildings, Zenodo, 2023（CC BY 4.0）によります。武雄温泉駅の3D形状：3D都市モデル（Project PLATEAU）武雄市（2022）（国土交通省／武雄市）（https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022）を加工して作成。久留米駅の3D形状：3D都市モデル（Project PLATEAU）久留米市（2020）（国土交通省／久留米市）（https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020）を加工して作成。小倉駅の3D形状：3D都市モデル（Project PLATEAU）北九州市（2020）（国土交通省／北九州市）（https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020）を加工して作成。鳥栖駅の3D形状：3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）（https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）を加工して作成。佐世保駅とハウステンボスの3D形状：3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）（https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）を加工して作成。徳山駅の3D形状：3D都市モデル（Project PLATEAU）周南市（2024）（国土交通省／周南市）（https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024）を加工して作成。延岡駅の3D形状：3D都市モデル（Project PLATEAU）延岡市（2023）（国土交通省／延岡市）（https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023）を加工して作成。記録も実測もない階数は本ゲームの推定です。",
                ),
                listOf(
                    osmCopyright,
                    CreditLink(CreditText("Overture Maps"), DataSourceCreditsCatalog.OVERTURE_URL),
                    CreditLink(CreditText("East Asian buildings", "東亞建物資料", "東アジア建物データ"), DataSourceCreditsCatalog.EAST_ASIAN_BUILDINGS_URL),
                    CreditLink(CreditText("Project PLATEAU"), DataSourceCreditsCatalog.PLATEAU_POLICY_URL),
                    CreditLink(CreditText(
                        "Project PLATEAU: Takeo City (2022)",
                        "Project PLATEAU：武雄市（2022）",
                        "Project PLATEAU：武雄市（2022）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Kurume City (2020)",
                        "Project PLATEAU：久留米市（2020）",
                        "Project PLATEAU：久留米市（2020）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Kitakyushu City (2020)",
                        "Project PLATEAU：北九州市（2020）",
                        "Project PLATEAU：北九州市（2020）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Tosu City (2025)",
                        "Project PLATEAU：鳥栖市（2025）",
                        "Project PLATEAU：鳥栖市（2025）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Sasebo City (2022)",
                        "Project PLATEAU：佐世保市（2022）",
                        "Project PLATEAU：佐世保市（2022）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Shunan City (2024)",
                        "Project PLATEAU：周南市（2024）",
                        "Project PLATEAU：周南市（2024）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Nobeoka City (2023)",
                        "Project PLATEAU：延岡市（2023）",
                        "Project PLATEAU：延岡市（2023）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023"),
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaTerrain",
                CreditText("Fukuoka’s terrain", "福岡的地形", "福岡の地形"),
                CreditText(
                    "Fukuoka’s hills and plains: how high the ground is where track is laid, and the hill shading of the map.",
                    "福岡的山丘與平原：軌道鋪設處地面多高，以及地圖上山的陰影。",
                    "福岡の山と平野：線路を敷く場所の地面の高さと、地図の陰影起伏。",
                ),
                CreditText(
                    "Made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成).",
                    "国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。",
                    "国土地理院の標高タイルを加工して作成",
                ),
                listOf(
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaStreetLevels",
                CreditText("Fukuoka’s street levels", "福岡的街道高度", "福岡の道路の高さ"),
                CreditText(
                    "On Fukuoka and Kyushu’s 3D map, how the roads rise and fall along the hills.",
                    "福岡與九州的 3D 地圖上，道路沿山坡的起伏。",
                    "福岡・九州の3Dマップで、坂道に沿った道路の起伏を表すデータです。",
                ),
                CreditText(
                    "Made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成) along streets from © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0; smoothed along each street.",
                    "国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚沿 © OpenStreetMap 貢獻者〔依 ODbL 1.0 授權〕的道路中心線加工製作並平滑）。",
                    "国土地理院の標高タイルを加工して作成。© OpenStreetMap contributors（Open Database License (ODbL) 1.0）の道路中心線に沿って取得し、各道路ごとに平滑化しています。",
                ),
                listOf(
                    gsiTerms,
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaPopulation",
                CreditText("Fukuoka’s people", "福岡的人口", "福岡の人口"),
                CreditText(
                    "Where people live and where they work on Fukuoka’s map, for how many ride from each station and where they go.",
                    "福岡地圖上的人住在哪裡、在哪裡上班，用來算每一站有多少人搭車、要去哪裡。",
                    "福岡の地図で人が住む場所と働く場所。各駅の利用者数と行き先の計算に使います。",
                ),
                CreditText(
                    "Made by processing the 2020 Population Census and the 2021 Economic Census for Business Activity, 500 m grids (Statistics Bureau, Ministry of Internal Affairs and Communications), from e-Stat, the portal site of official statistics of Japan (「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成). Each 500 m cell’s people and workers are spread evenly over it.",
                    "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（以日本總務省統計局 2020 年國勢調查與 2021 年經濟普查的 500 公尺網格加工製作，資料取自政府統計入口網站 e-Stat）。每個 500 公尺格的人與上班的人平均分在格內。",
                    "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（500mメッシュ）。各500mメッシュの人口と従業者はメッシュ内に均等に配置しています。",
                ),
                listOf(
                    eStatTerms,
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaWeather",
                CreditText("Kyushu’s weather", "九州的天氣", "九州の天気"),
                CreditText(
                    "How often it rains or thunders in each month in each part of Kyushu’s map.",
                    "九州地圖上各地每個月多常下雨、打雷。",
                    "九州の地図の各地で、月ごとに雨や雷がどれくらいあるか。",
                ),
                CreditText(
                    "Japan Meteorological Agency, normals of 1991–2020 at Fukuoka, Saga, Nagasaki and Kumamoto: days with 1.0 mm of precipitation or more and days with thunder (edited).",
                    "日本氣象廳 1991–2020 年平年值（福岡、佐賀、長崎、熊本）：日降水量 1.0 毫米以上日數與雷日數（經加工）。",
                    "気象庁、福岡・佐賀・長崎・熊本の平年値（1991〜2020年）：日降水量1.0mm以上の日数と雷日数（加工して作成）。",
                ),
                listOf(
                    CreditLink(CreditText("Japan Meteorological Agency: normals", "日本氣象廳：平年值", "気象庁：平年値"), "https://www.data.jma.go.jp/obd/stats/data/mdrr/normal/index.html"),
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaAirport",
                CreditText("Fukuoka Airport", "福岡機場", "福岡空港"),
                CreditText(
                    "On Fukuoka’s map, how many passengers and flights the airport has in a day, and its flights to Taiwan.",
                    "福岡地圖上機場一天有多少旅客與航班，以及飛台灣的航線。",
                    "福岡の地図で、空港の1日の旅客数と便数、および台湾行きの路線。",
                ),
                CreditText(
                    "Passengers of 2025 and flights of the year to March 2026: Fukuoka City, from the Ministry of Land, Infrastructure, Transport and Tourism’s airport figures. Flights to Taiwan: Civil Aviation Administration, Ministry of Transportation and Communications (Taiwan), Civil Aviation Statistics annual report 2025. Position: OpenStreetMap contributors. The game is not affiliated with Fukuoka International Airport.",
                    "2025 年的旅客與 2025 年度（到 2026 年 3 月）的航班：福岡市整理的日本國土交通省機場統計。飛台灣的航線：交通部民用航空局《民航統計年報》2025 年。位置：OpenStreetMap 貢獻者。本遊戲與福岡國際機場沒有任何關係。",
                    "2025年の旅客数と2025年度（2026年3月まで）の便数：国土交通省の空港統計を福岡市がまとめたもの。台湾行きの路線：台湾交通部民用航空局『民航統計年報』2025年。位置：OpenStreetMap contributors。本ゲームは福岡国際空港株式会社とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Civil Aviation Administration", "交通部民用航空局", "交通部民用航空局"), DataSourceCreditsCatalog.CIVIL_AVIATION_URL),
                    CreditLink(CreditText("Fukuoka City: Fukuoka Airport", "福岡市：福岡空港について", "福岡市：福岡空港について"), "https://www.city.fukuoka.lg.jp/shisei/kotsu-toshiseibi/kukouchosa.html"),
                ),
            ),
            DataSourceCreditEntry(
                "kyushuAirports",
                CreditText(
                    "Kumamoto, Saga, Kitakyushu, Amakusa, Nagasaki, Iki, Kagoshima, Yamaguchi Ube, Iwakuni Kintaikyo, Oita and Miyazaki Airports",
                    "熊本、佐賀、北九州、天草、長崎、壹岐、鹿兒島、山口宇部、岩國錦帶橋、大分、宮崎機場",
                    "熊本・佐賀・北九州・天草・長崎・壱岐・鹿児島・山口宇部・岩国錦帯橋・大分・宮崎空港",
                ),
                CreditText(
                    "On Fukuoka’s map, how many passengers and flights each of these airports has in a day.",
                    "福岡地圖上這十一座機場一天各有多少旅客與航班。",
                    "福岡の地図で、これらの空港それぞれの1日の旅客数と便数。",
                ),
                CreditText(
                    "Passengers and flights of 2025: the Ministry of Land, Infrastructure, Transport and Tourism (Japan), airport survey 2025. Positions: OpenStreetMap contributors. The game is not affiliated with the airports.",
                    "2025 年的旅客與航班：日本國土交通省《令和 7 年空港管理狀況調書》。位置：OpenStreetMap 貢獻者。本遊戲與這十一座機場沒有任何關係。",
                    "2025年の旅客数と便数：国土交通省「令和7年空港管理状況調書」。位置：OpenStreetMap contributors。本ゲームはこれらの空港とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("MLIT: airport figures", "國土交通省：空港管理狀況", "国土交通省：空港管理状況"), "https://www.mlit.go.jp/koku/15_bf_000185.html"),
                ),
            ),
            DataSourceCreditEntry(
                "fukuokaPlaceNames",
                CreditText("Kyushu and Yamaguchi place names", "九州與山口的地名", "九州・山口の地名"),
                CreditText(
                    "Municipalities, designated-city wards and local district names across Kyushu and Yamaguchi for the current location label, station naming and city requests.",
                    "九州七縣與山口縣的市區町村、政令指定都市行政區與各地名，用於目前位置顯示、車站命名與城市委託。",
                    "九州7県と山口県の市区町村、政令指定都市の行政区および各地名。現在地表示、駅名の設定、都市からの依頼に使います。",
                ),
                CreditText(
                    "Municipality and ward boundaries and locality centroids: made by processing 2020 Population Census small-area boundaries (Statistics Bureau, Ministry of Internal Affairs and Communications) from e-Stat (「令和2年国勢調査」小地域境界（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成). Municipal codes and readings: Ministry of Internal Affairs and Communications (PDL 1.0). Locality romanizations: Japan Post postal code data. Multilingual labels: Wikidata (CC0).",
                    "「令和2年国勢調査」小地域境界（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（以日本總務省統計局 2020 年國勢調查小地域邊界與中心點溶解並簡化製作，資料取自政府統計入口網站 e-Stat）。地方公共團體代碼與讀音：總務省（PDL 1.0）。地名羅馬字：日本郵便郵遞區號資料。多語對照：Wikidata（CC0）。",
                    "「令和2年国勢調査」小地域境界（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（市区町村・行政区境界および小地域重心）。地方公共団体コード・読み：総務省（PDL 1.0）。地名ローマ字：日本郵便 郵便番号データ。多言語ラベル：Wikidata（CC0）。",
                ),
                listOf(
                    eStatTerms,
                    CreditLink(CreditText("MIC municipal codes", "總務省地方公共團體代碼", "総務省 地方公共団体コード"), DataSourceCreditsCatalog.MIC_CODES_URL),
                    CreditLink(CreditText("Japan Post postal data", "日本郵便郵遞區號資料", "日本郵便 郵便番号データ"), DataSourceCreditsCatalog.JAPAN_POST_URL),
                ),
            ),
        ),
        footer = DataSourceCreditsCatalog.JAPAN_PROCESSING_NOTE,
    )
}
