package io.github.a91453.railwaygame.data

/**
 * Decision 1973: Hong Kong's map: iOS's `DataSourceCredits+HongKong.swift`,
 * entry by entry with the same ids, texts and links. `DataSourceCreditsParityTest`
 * compares them, so a source reworded there is reworded here in the same words.
 */
internal object HongKongCredits {
    private val dataGovHkTerms = CreditLink(CreditText("DATA.GOV.HK Terms and Conditions of Use", "資料一線通使用條款及條件", "DATA.GOV.HK 利用規約"), DataSourceCreditsCatalog.DATA_GOV_HK_TERMS_URL)
    private val osmCopyright = CreditLink(CreditText("OpenStreetMap copyright", "OpenStreetMap 版權", "OpenStreetMap 著作権"), DataSourceCreditsCatalog.OSM_COPYRIGHT_URL)
    private val csdiTerms = CreditLink(CreditText("CSDI Portal Terms and Conditions of Use", "空間數據共享平台使用條款", "CSDI Portal 利用規約"), DataSourceCreditsCatalog.CSDI_TERMS_URL)

    val section = DataSourceCreditSection(
        CreditSectionId.HONG_KONG,
        CreditText("Hong Kong", "香港", "香港"),
        listOf(
            DataSourceCreditEntry(
                "hongKongMTR",
                CreditText("MTR", "港鐵", "MTR"),
                CreditText(
                    "The ten railway lines of Hong Kong’s MTR, from the Airport Express to the Disneyland Resort Line, each in its own colour, with their stations’ Chinese and English names. Their trains run to times estimated from how often and how fast the real trains ran on the days they were watched.",
                    "香港港鐵的十條鐵路綫，從機場快綫到迪士尼綫，每條綫用自己的路綫色，車站有中文與英文站名。列車的時刻是照觀察那幾天真實列車的班距與行車時間估出來的。",
                    "香港MTRの10路線（エアポート・エクスプレスからディズニーランド・リゾート線まで）を各路線の色で描き、駅名は中国語と英語です。列車は、観測した日の実際の列車の運転間隔と所要時間から推定した時刻で走ります。",
                ),
                CreditText(
                    "Track, station positions, platforms, station names, bridges, tunnels and line colours: © OpenStreetMap contributors, ODbL 1.0. Station names and order are checked against, and station codes come from, MTR Corporation Limited’s open data on DATA.GOV.HK (MTR Lines and Stations), used under DATA.GOV.HK’s Terms and Conditions of Use. Headways and running times: worked out from MTR’s Next Train open data on DATA.GOV.HK, November 2026. The intellectual property rights in the MTR data belong to MTR Corporation Limited. The game is not affiliated with MTR Corporation Limited or the Hong Kong SAR Government.",
                    "軌道、車站位置、月台、站名、橋梁、隧道與路綫色：© OpenStreetMap 貢獻者，ODbL 1.0。站名與站序用香港鐵路有限公司在「資料一線通」（DATA.GOV.HK）公開的「港鐵路綫及車站」資料核對，車站代號取自該資料，依「資料一線通」的使用條款及條件使用。班距與行車時間：由港鐵在「資料一線通」公開的「下一班列車」資料（2026 年 11 月）算出。港鐵資料的知識產權屬香港鐵路有限公司所有。本遊戲與香港鐵路有限公司、香港特別行政區政府沒有任何關係。",
                    "線路、駅の位置、ホーム、駅名、橋、トンネル、路線色：© OpenStreetMap contributors, ODbL 1.0。駅名と駅順は DATA.GOV.HK で公開されている MTR Corporation Limited のオープンデータ（MTR Lines and Stations）で照合し、駅コードもこれによります。DATA.GOV.HK の利用規約に基づき利用。運転間隔と所要時間：DATA.GOV.HK の MTR Next Train オープンデータ（2026年11月）から算出。MTRデータの知的財産権は MTR Corporation Limited に帰属します。本ゲームは MTR Corporation Limited および香港特別行政区政府とは関係ありません。",
                ),
                listOf(
                    dataGovHkTerms,
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongMap",
                CreditText("Hong Kong’s map", "香港的地圖", "香港の地図"),
                CreditText(
                    "On Hong Kong’s map, the land and the sea, roads, parks, woods and place names, on the flat map and the 3D map.",
                    "香港地圖上的陸地與海、道路、公園、樹林與地名，平面地圖與 3D 地圖都用。",
                    "香港の地図の陸と海、道路、公園、森林、地名。平面地図と3D地図の両方で使います。",
                ),
                CreditText(
                    "© OpenMapTiles © OpenStreetMap contributors. The map data is © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026; the tiles and the tool that makes them come with the app. The tiles’ layers follow the OpenMapTiles schema (CC BY 4.0).",
                    "© OpenMapTiles © OpenStreetMap 貢獻者。地圖資料 © OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月；圖磚與產生它的工具隨 App 提供。圖層照 OpenMapTiles 的格式（CC BY 4.0）。",
                    "© OpenMapTiles © OpenStreetMap contributors。地図データは © OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用、2026年12月までのデータです。タイルと、それを作るツールはアプリに同梱しています。タイルのレイヤーは OpenMapTiles スキーマ（CC BY 4.0）に従います。",
                ),
                listOf(
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongTerrain",
                CreditText("Hong Kong’s terrain", "香港的地形", "香港の地形"),
                CreditText(
                    "Hong Kong’s hills and sea: how high the ground is where track is laid, and the hill shading of the map.",
                    "香港的山與海：軌道鋪設處地面多高，以及地圖上山的陰影。",
                    "香港の山と海：線路を敷く場所の地面の高さと、地図の陰影起伏。",
                ),
                CreditText(
                    "Digital Terrain Model, Lands Department, Government of the Hong Kong SAR, via the CSDI Portal (Common Spatial Data Infrastructure), used under the CSDI Portal Terms and Conditions of Use; the Government and the Lands Department keep their intellectual property rights in the data.",
                    "數碼地形模型，香港特別行政區政府地政總署，經空間數據共享平台（CSDI）提供，依空間數據共享平台的使用條款使用；資料的智慧財產權屬香港特別行政區政府與地政總署。",
                    "Digital Terrain Model、香港特別行政区政府地政総署、CSDI Portal（Common Spatial Data Infrastructure）経由、CSDI Portal の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および地政総署に帰属します。",
                ),
                listOf(
                    CreditLink(CreditText("Digital Terrain Model", "數碼地形模型", "数値地形モデル（Digital Terrain Model）"), "https://portal.csdi.gov.hk/geoportal/?datasetId=landsd_rcd_1638158088368_93806"),
                    csdiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongStreetLevels",
                CreditText("Hong Kong’s street levels", "香港的街道高度", "香港の道路の高さ"),
                CreditText(
                    "On Hong Kong’s 3D map, how the roads rise and fall along the hills.",
                    "香港的 3D 地圖上，道路沿山坡的起伏。",
                    "香港の3Dマップで、坂道に沿った道路の起伏を表すデータです。",
                ),
                CreditText(
                    "3D Pedestrian Network and 5 m Digital Terrain Model (along streets outside the pedestrian network), Lands Department, Government of the Hong Kong SAR, via the CSDI Portal (Common Spatial Data Infrastructure), used under the CSDI Portal Terms and Conditions of Use; the Government and the Lands Department keep their intellectual property rights in the data. Smoothed along each street.",
                    "三維行人道路網與 5 公尺數碼地形模型（用於行人網未涵蓋的街道），香港特別行政區政府地政總署，經空間數據共享平台（CSDI）提供，依空間數據共享平台的使用條款使用；資料的智慧財產權屬香港特別行政區政府與地政總署。沿道路中心線平滑過。",
                    "3D Pedestrian Network および 5 m Digital Terrain Model（歩行者ネットワーク外の道路に使用）、香港特別行政区政府地政総署、CSDI Portal（Common Spatial Data Infrastructure）経由、CSDI Portal の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および地政総署に帰属します。各道路に沿って平滑化しています。",
                ),
                listOf(
                    CreditLink(CreditText("3D Pedestrian Network", "三維行人道路網", "3D歩行者ネットワーク"), "https://portal.csdi.gov.hk/geoportal/?datasetId=landsd_rcd_1637222018065_52265"),
                    CreditLink(CreditText("Digital Terrain Model", "數碼地形模型", "数値地形モデル（Digital Terrain Model）"), "https://portal.csdi.gov.hk/geoportal/?datasetId=landsd_rcd_1638158088368_93806"),
                    csdiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongLandUse",
                CreditText("Hong Kong’s land use", "香港的土地用途", "香港の土地利用"),
                CreditText(
                    "On Hong Kong’s 3D map, the colour of the ground outside the city, its woods, scrub, grassland, farms and wetlands, and the trees in its woods.",
                    "香港的 3D 地圖上，市區以外地面的顏色：樹林、灌叢、草地、農地與濕地，以及樹林裡的樹。",
                    "香港の3D地図で、市街地以外の地面の色（森林、低木、草地、農地、湿地）と森林の木々。",
                ),
                CreditText(
                    "Land use: Planning Department, Government of the Hong Kong SAR, via DATA.GOV.HK (2025 Raster Grids on Land Utilization), used under DATA.GOV.HK’s Terms and Conditions of Use. Simplified for the game.",
                    "土地用途：香港特別行政區政府規劃署，經「資料一線通」（DATA.GOV.HK）提供（2025 年土地利用網格），依「資料一線通」的使用條款及條件使用，為遊戲簡化過。",
                    "土地利用：香港特別行政区政府規劃署、DATA.GOV.HK 経由（2025 Raster Grids on Land Utilization）、DATA.GOV.HK の利用規約に基づき利用。ゲーム用に簡略化しています。",
                ),
                listOf(
                    CreditLink(CreditText("Raster Grids on Land Utilization", "土地利用網格", "土地利用ラスターデータ（Raster Grids on Land Utilization）"), "https://data.gov.hk/en-data/dataset/hk-pland-pland1-land-utilization-in-hong-kong-raster-grid"),
                    dataGovHkTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongFootbridges",
                CreditText("Hong Kong’s footbridges", "香港的行人天橋", "香港の歩道橋"),
                CreditText(
                    "On Hong Kong’s 3D map, the footbridges and elevated walkways over its streets, open, covered or enclosed, at their real heights, with their stairs, ramps, escalators and lifts.",
                    "香港的 3D 地圖上，跨越街道的行人天橋與高架行人道，分露天、有蓋、室內三種，照真實高度架設，並有落地的樓梯、斜道、扶手電梯與升降機。",
                    "香港の3Dマップでは、道路をまたぐ歩道橋や高架歩道を実際の高さで再現しています。屋根のないもの、屋根付きのもの、屋内型のものがあり、階段やスロープ、エスカレーター、エレベーターも備えています。",
                ),
                CreditText(
                    "3D Pedestrian Network, Lands Department, Government of the Hong Kong SAR, via the CSDI Portal (Common Spatial Data Infrastructure), used under the CSDI Portal Terms and Conditions of Use; the Government and the Lands Department keep their intellectual property rights in the data. Simplified for the game.",
                    "三維行人道路網，香港特別行政區政府地政總署，經空間數據共享平台（CSDI）提供，依空間數據共享平台的使用條款使用；資料的智慧財產權屬香港特別行政區政府與地政總署。為遊戲簡化過。",
                    "3D Pedestrian Network、香港特別行政区政府地政総署、CSDI Portal（Common Spatial Data Infrastructure）経由、CSDI Portal の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および地政総署に帰属します。ゲーム用に簡略化しています。",
                ),
                listOf(
                    CreditLink(CreditText("3D Pedestrian Network", "三維行人道路網", "3D歩行者ネットワーク"), "https://portal.csdi.gov.hk/geoportal/?datasetId=landsd_rcd_1637222018065_52265"),
                    csdiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongSlopes",
                CreditText("Hong Kong’s slopes", "香港的斜坡", "香港の斜面"),
                CreditText(
                    "On Hong Kong’s 3D map, the man-made slopes on its hillsides, grassed or hard-surfaced, and their retaining walls.",
                    "香港的 3D 地圖上，山邊的人造斜坡，分植草與硬面，以及擋土牆。",
                    "香港の3Dマップに表示される丘陵地の人工斜面（芝生やコンクリートなどで覆われた法面）と擁壁です。",
                ),
                CreditText(
                    "Registered Man-made Slopes, Geotechnical Engineering Office, Civil Engineering and Development Department, Government of the Hong Kong SAR, via the CSDI Portal and DATA.GOV.HK, used under the Terms and Conditions of Use of GEO Data and DATA.GOV.HK’s Terms and Conditions of Use; the Government keeps its intellectual property rights in the data. Simplified for the game into outlines and walls: not the original official records.",
                    "已登記的人造斜坡，香港特別行政區政府土木工程拓展署土力工程處，經空間數據共享平台（CSDI）與「資料一線通」（DATA.GOV.HK）提供，依土力工程處資料使用條款與「資料一線通」的使用條款及條件使用；資料的智慧財產權屬香港特別行政區政府。已為遊戲簡化為幾何面，非原始官方記錄。",
                    "登録人工斜面（Registered Man-made Slopes）、香港特別行政区政府土木工程拓展署土力工程処、CSDI Portal および DATA.GOV.HK 経由。GEO データ利用規約および DATA.GOV.HK の利用規約に基づき利用。データの知的財産権は香港特別行政区政府に帰属します。ゲーム用に斜面の輪郭と擁壁に簡略化しており、公式記録の原本ではありません。",
                ),
                listOf(
                    CreditLink(CreditText("Registered Man-made Slopes", "已登記的人造斜坡", "登録人工斜面"), "https://portal.csdi.gov.hk/geoportal/?datasetId=cedd_rcd_1636517655915_91216"),
                    CreditLink(CreditText("Man-made slopes on DATA.GOV.HK", "資料一線通的人造斜坡資料", "DATA.GOV.HK の人工斜面データ"), "https://data.gov.hk/en-data/dataset/hk-cedd-csu-cedd-man-made-slopes"),
                    csdiTerms,
                    dataGovHkTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongBuildings",
                CreditText("Hong Kong’s buildings", "香港的建物", "香港の建物"),
                CreditText(
                    "On Hong Kong’s 3D map, where each building stands, its outline and how tall it is.",
                    "香港的 3D 地圖上每棟建物的位置、外形與高度。",
                    "香港の3D地図で、各建物の位置、形、高さ。",
                ),
                CreditText(
                    "Outlines and heights: Building data, Lands Department, Government of the Hong Kong SAR, via the CSDI Portal (Common Spatial Data Infrastructure), used under the CSDI Portal Terms and Conditions of Use; the Government and the Lands Department keep their intellectual property rights in the data. What each building is used for: © OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026; the file made from them and the tool that makes it come with the app. Where a building’s height is not recorded, the game estimates it from the recorded buildings like it and from WorldPop’s population (CC BY 4.0). The shapes of the landmark towers and Penny’s Bay waterfront resort hotels, and where the Tsing Ma Bridge’s towers stand and how tall they are: 3D Visualisation Map (non-textured individualised models), Lands Department, Government of the Hong Kong SAR, via Open3Dhk and the CSDI Portal, used under the CSDI Portal Terms and Conditions of Use; the Government and the Lands Department keep their intellectual property rights in the data. Hong Kong International Airport’s terminals and control tower: the game’s own models, checked against the Lands Department’s outlines. Two International Finance Centre, The Center and the Bank of China Tower: the game’s own models, their outlines from OpenStreetMap, the ground round them from the Lands Department’s Digital Terrain Model and the Civil Engineering and Development Department’s 2020 LiDAR survey, via the CSDI Portal. The Tian Tan Buddha, Po Lin Monastery and its stone arch, Che Kung Temple, the Hong Kong Observation Wheel, Nina Tower, Tsang Tai Uk, the Kwai Tsing Container Terminals, Kat Hing Wai, Fung Ying Seen Koon, Central Plaza, the Blue House in Wan Chai, the Hong Kong Heritage Museum, Kom Tong Hall, Flagstaff House, Liu Man Shek Tong Ancestral Hall, the Old District Office North, the Sam Tung Uk Museum, Western Market, Sha Tin Racecourse, the Main Building of the University of Hong Kong, Hong Kong City Hall, St Andrew’s Church, the Former Kowloon British School, Lui Seng Chun, Mei Ho House, the Kowloon Mosque, Murray House, the Hong Kong Museum of Medical Sciences, the Kowloon Walled City Yamen, the Lo Pan Temple, the Former French Mission Building, The Helena May, King Yin Lei, St Mary’s Church, the Old Wan Chai Post Office, Haw Par Mansion, the Hong Kong Museum of History, the Former North Kowloon Magistracy, the Old Yau Ma Tei Police Station, Tung Lin Kok Yuen, the Hung Hom Kwun Yum Temple, Lin Fa Kung, the Kowloon Union Church, St Teresa’s Church, the Tang Chung Ling Ancestral Hall, Kau Yan Church, Maryknoll Convent School, King’s College, the Tin Hau Temple in Causeway Bay, the Hau Wong Temple in Kowloon City, Béthanie in Pok Fu Lam, the Yau Ma Tei Theatre, University Hall in Pok Fu Lam, the Former Marine Police Headquarters in Tsim Sha Tsui, and Tai Fu Tai Mansion in San Tin: the game’s own models, their outlines from OpenStreetMap, their heights and proportions checked against the Lands Department’s 3D Visualisation Map.",
                    "外形與高度：建築物資料，香港特別行政區政府地政總署，經空間數據共享平台（CSDI）提供，依空間數據共享平台的使用條款使用；資料的智慧財產權屬香港特別行政區政府與地政總署。建物的用途：© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月；由它們做成的檔與產生它的工具隨 App 提供。沒有記載高度的建物，由遊戲依同類有記載的建物與 WorldPop 的人口（CC BY 4.0）估計。地標大樓與竹篙灣海濱三座度假酒店的外形，以及青馬大橋橋塔的位置與高度：香港特別行政區政府地政總署 3D 視覺化地圖（無貼圖單棟模型），經 Open3Dhk 與空間數據共享平台（CSDI）提供，依空間數據共享平台的使用條款使用；資料的智慧財產權屬香港特別行政區政府與地政總署。香港國際機場的客運大樓與控制塔：遊戲自己的模型，依地政總署的建物外形核對。國際金融中心二期、中環中心與中銀大廈：遊戲自己的模型，外形依 OpenStreetMap，周圍的地面依地政總署的數碼地形模型與土木工程拓展署的 2020 年光達測量，經空間數據共享平台提供。天壇大佛、寶蓮禪寺與石牌坊、沙田車公廟、香港摩天輪、如心廣場、曾大屋、葵青貨櫃碼頭、吉慶圍、蓬瀛仙館、中環廣場、灣仔藍屋、香港文化博物館、甘棠第、旗桿屋、廖萬石堂、舊北區理民府、三棟屋博物館、西港城、沙田馬場、香港大學本部大樓、香港大會堂、聖安德烈堂、前九龍英童學校、雷生春、美荷樓、九龍清真寺、美利樓、香港醫學博物館、九龍寨城衙門、魯班先師廟、前法國外方傳道會大樓、梅夫人婦女會主樓、景賢里、聖馬利亞堂、舊灣仔郵政局、虎豹別墅、香港歷史博物館、前北九龍裁判法院、舊油麻地警署、東蓮覺苑、紅磡觀音廟、蓮花宮、九龍佑寧堂、聖德肋撒堂、松嶺鄧公祠、救恩堂、瑪利諾修院學校、英皇書院、銅鑼灣天后廟、九龍城侯王古廟、薄扶林伯大尼修院、油麻地戲院、薄扶林大學堂、尖沙咀前水警總區總部，以及新田大夫第：遊戲自己的模型，外形依 OpenStreetMap，高度與比例對照地政總署的 3D 視覺化地圖。",
                    "形と高さ：Building data、香港特別行政区政府地政総署、CSDI Portal（Common Spatial Data Infrastructure）経由、CSDI Portal の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および地政総署に帰属します。建物の用途：© OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用、2026年12月までのデータです。これから作ったファイルと、それを作るツールはアプリに同梱しています。高さの記録がない建物は、記録のある同種の建物と WorldPop の人口（CC BY 4.0）からゲームが推定します。ランドマークタワーと竹篙湾海浜の3棟のリゾートホテルの形、および青馬大橋の主塔の位置と高さ：3D Visualisation Map（non-textured individualised models）、香港特別行政区政府地政総署、Open3Dhk および CSDI Portal 経由、CSDI Portal の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および地政総署に帰属します。香港国際空港のターミナルビルと管制塔：ゲーム独自のモデルで、地政総署の建物の外形と照合しています。国際金融中心第2期、中環中心、中国銀行タワー：ゲーム独自のモデルで、外形は OpenStreetMap、周囲の地面は地政総署の Digital Terrain Model と土木工程拓展署の2020年 LiDAR 測量（CSDI Portal 経由）によります。天壇大仏、宝蓮寺と石の牌坊、沙田の車公廟、香港観覧車、如心広場（ニーナタワー）、曾大屋、葵青コンテナターミナル、吉慶囲、蓬瀛仙館、セントラルプラザ、湾仔の藍屋（ブルーハウス）、香港文化博物館、甘棠第（コム・トン・ホール）、フラッグスタッフ・ハウス、廖万石堂、旧北区理民府、三棟屋博物館、西港城、沙田競馬場、香港大学本館、香港大会堂、聖アンデレ教会、旧九龍英国人学校、雷生春、美荷楼、九龍モスク、マレー・ハウス、香港医学博物館、九龍寨城の衙門、魯班先師廟、旧フランス外国宣教会ビル、ヘレナ・メイ本館、景賢里、聖マリア堂、旧湾仔郵便局、虎豹別墅、香港歴史博物館、旧北九龍裁判所、旧油麻地警察署、東蓮覚苑、紅磡の観音廟、蓮花宮、九龍ユニオン教会、聖テレサ教会、松嶺鄧公祠、救恩堂、メリノール修道院学校、英皇書院、銅鑼湾の天后廟、九龍城の侯王古廟、薄扶林のベタニー修道院、油麻地劇場、薄扶林の大学堂、尖沙咀の旧水上警察本部、および新田の大夫第：ゲーム独自のモデルで、外形は OpenStreetMap によるもので、高さと比率は地政総署の 3D Visualisation Map と照合しています。",
                ),
                listOf(
                    CreditLink(CreditText("Building data", "建築物資料", "建物データ（Building data）"), "https://portal.csdi.gov.hk/geoportal/?datasetId=landsd_rcd_1637211194312_35158"),
                    CreditLink(CreditText("3D Visualisation Map", "三維視像化地圖", "3D可視化地図（3D Visualisation Map）"), "https://3d.map.gov.hk"),
                    CreditLink(CreditText("2020 LiDAR survey", "2020 年光達測量", "2020年 LiDAR 測量"), "https://portal.csdi.gov.hk/geoportal/?datasetId=cedd_rcd_1629267205233_87895"),
                    csdiTerms,
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongPeople",
                CreditText("Hong Kong’s people", "香港的人口", "香港の人口"),
                CreditText(
                    "On Hong Kong’s map, how many people live and work round each station, which sets how many ride from it and where they go.",
                    "香港地圖上每座車站周圍住了多少人、有多少人在那裡上班，決定有多少人從那裡搭車、往哪裡去。",
                    "香港の地図で各駅の周りに住む人と働く人の数。駅の利用者数と行き先を決めます。",
                ),
                CreditText(
                    "Residents: 2021 Population Census, Census and Statistics Department. Jobs: Quarterly Survey of Employment and Vacancies, 2021, Census and Statistics Department. Tertiary Planning Units and land use: Planning Department. All Government of the Hong Kong SAR, via DATA.GOV.HK and the CSDI Portal (Common Spatial Data Infrastructure), used under their Terms and Conditions of Use. Spread over the homes and workplaces for the game.",
                    "住的人：2021 年人口普查，政府統計處。上班的人：2021 年就業及職位空缺按季統計調查，政府統計處。小規劃統計區與土地用途：規劃署。都是香港特別行政區政府的資料，經「資料一線通」（DATA.GOV.HK）與空間數據共享平台（CSDI）提供，依兩者的使用條款使用；為遊戲分配到住宅與工作的地方。",
                    "居住者：2021年人口センサス、政府統計処。就業者：2021年 Quarterly Survey of Employment and Vacancies、政府統計処。小規劃統計区（TPU）と土地利用：規劃署。いずれも香港特別行政区政府のデータで、DATA.GOV.HK と CSDI Portal（Common Spatial Data Infrastructure）経由、それぞれの利用規約に基づき利用。ゲーム用に住宅と職場へ配分しています。",
                ),
                listOf(
                    CreditLink(CreditText("2021 Population Census", "2021 年人口普查", "2021年人口センサス"), "https://data.gov.hk/en-data/dataset/hk-censtatd-census_geo-2021-population-census-by-ssg"),
                    CreditLink(CreditText("Persons engaged by Tertiary Planning Unit", "按小規劃統計區劃分的就業人數", "小規劃統計区（TPU）別の就業者数"), "https://data.gov.hk/en-data/dataset/hk-censtatd-tablechart-215-16009"),
                    dataGovHkTerms,
                    csdiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "hongKongWeather",
                CreditText("Hong Kong’s weather", "香港的天氣", "香港の天気"),
                CreditText(
                    "How often it rains or thunders in each month on Hong Kong’s map.",
                    "香港地圖上每個月多常下雨、打雷。",
                    "香港の地図で、月ごとに雨や雷がどれくらいあるか。",
                ),
                CreditText(
                    "Hong Kong Observatory: days with thunderstorms in its monthly normals of 1991–2020, and days with 1 mm of rain or more counted from its daily rainfall of 1991–2020.",
                    "香港天文台：1991–2020 年月平均值的雷暴日數，與由 1991–2020 年每日雨量算出的 1 毫米以上雨日。",
                    "香港天文台：1991〜2020年の月平年値の雷雨日数と、1991〜2020年の日降水量から数えた1mm以上の降水日数。",
                ),
                listOf(
                    CreditLink(CreditText("Hong Kong Observatory", "香港天文台", "香港天文台"), "https://www.hko.gov.hk/en/cis/normal/1991_2020/normals.htm"),
                ),
            ),
            DataSourceCreditEntry(
                "hongKongAirport",
                CreditText("Hong Kong International Airport", "香港國際機場", "香港国際空港"),
                CreditText(
                    "On Hong Kong’s map, how many passengers and flights the airport has in a day, and its flights to Taiwan.",
                    "香港地圖上機場一天有多少旅客與航班，以及飛台灣的航線。",
                    "香港の地図で、空港の1日の旅客数と便数、および台湾行きの路線。",
                ),
                CreditText(
                    "Passengers and flights of 2025: Airport Authority Hong Kong’s traffic figures. Flights to Taiwan: Civil Aviation Administration, Ministry of Transportation and Communications (Taiwan), Civil Aviation Statistics annual report 2025. Position: OpenStreetMap contributors. The game is not affiliated with Airport Authority Hong Kong.",
                    "2025 年的旅客與航班：香港機場管理局公布的航空交通量。飛台灣的航線：交通部民用航空局《民航統計年報》2025 年。位置：OpenStreetMap 貢獻者。本遊戲與香港機場管理局沒有任何關係。",
                    "2025年の旅客数と便数：香港空港管理局の交通量統計。台湾行きの路線：台湾交通部民用航空局『民航統計年報』2025年。位置：OpenStreetMap contributors。本ゲームは香港空港管理局とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Civil Aviation Administration", "交通部民用航空局", "交通部民用航空局"), DataSourceCreditsCatalog.CIVIL_AVIATION_URL),
                ),
            ),
            DataSourceCreditEntry(
                "hongKongPlaceNames",
                CreditText("Hong Kong’s place names", "香港的地名", "香港の地名"),
                CreditText(
                    "Hong Kong’s eighteen districts and local place names for the current location label, station naming and city requests.",
                    "香港十八區區界與各區地名，用於目前位置顯示、車站命名與城市委託。",
                    "香港18区と各地の地名。現在地表示、駅名の設定、都市からの依頼に使います。",
                ),
                CreditText(
                    "18 District Boundaries: Home Affairs Department. GeoInfo Place Name: Survey and Mapping Office, Lands Department. Both Government of the Hong Kong SAR, via the Common Spatial Data Infrastructure (CSDI) Portal, used under the CSDI Portal and DATA.GOV.HK Terms and Conditions of Use; the Government and the departments keep their intellectual property rights in the data. Simplified and split into settlements and districts for the game.",
                    "地方行政區分界：民政事務總署。地方名稱：地政總署測繪處。兩者皆屬香港特別行政區政府資料，經空間數據共享平台（CSDI）提供，依空間數據共享平台及「資料一線通」（DATA.GOV.HK）的使用條款及條件使用；資料的智慧財產權屬香港特別行政區政府與相關部門。為遊戲簡化邊界並整理為聚落與分區。",
                    "18区境界：民政事務総署。地名データ（GeoInfo Place Name）：地政総署測絵処。いずれも香港特別行政区政府の資料で、CSDI Portal（Common Spatial Data Infrastructure）経由、CSDI Portal および DATA.GOV.HK の利用規約に基づき利用。データの知的財産権は香港特別行政区政府および関係機関に帰属します。ゲーム用に境界を簡略化し、集落と区に整理しています。",
                ),
                listOf(
                    CreditLink(CreditText("18 District Boundaries (HAD)", "地方行政區分界（民政事務總署）", "地方行政区境界（民政事務総署）"), "https://portal.csdi.gov.hk/geoportal/?datasetId=had_rcd_1634523272907_75218"),
                    CreditLink(CreditText("Place Name (Lands Department)", "地方名稱（地政總署）", "地名データ（地政総署）"), "https://portal.csdi.gov.hk/geoportal/?datasetId=landsd_rcd_1648571595120_89752"),
                    csdiTerms,
                    dataGovHkTerms,
                ),
            ),
        ),
    )
}
