package io.github.a91453.railwaygame.data

/**
 * Decision 1973: Kansai's map: iOS's `DataSourceCredits+Kansai.swift` and `DataSourceCredits+KansaiStations.swift`,
 * entry by entry with the same ids, texts and links. `DataSourceCreditsParityTest`
 * compares them, so a source reworded there is reworded here in the same words.
 */
internal object KansaiCredits {
    private val ccBy = CreditLink(CreditText("CC BY 4.0"), DataSourceCreditsCatalog.CC_BY_URL)
    private val osmCopyright = CreditLink(CreditText("OpenStreetMap copyright", "OpenStreetMap 版權", "OpenStreetMap 著作権"), DataSourceCreditsCatalog.OSM_COPYRIGHT_URL)
    private val gsiTerms = CreditLink(CreditText("GSI Terms of Use (PDL 1.0)", "國土地理院使用條款（PDL 1.0）", "国土地理院コンテンツ利用規約（PDL1.0）"), DataSourceCreditsCatalog.GSI_TERMS_URL)
    private val plateau = CreditLink(CreditText("Project PLATEAU"), DataSourceCreditsCatalog.PLATEAU_POLICY_URL)
    private val eStatTerms = CreditLink(CreditText("e-Stat terms of use", "e-Stat 使用條款", "e-Stat 利用規約"), DataSourceCreditsCatalog.ESTAT_TERMS_URL)

    val section = DataSourceCreditSection(
        CreditSectionId.KANSAI,
        CreditText("Kansai", "關西", "関西"),
        listOf(
            DataSourceCreditEntry(
                "kansaiLines",
                CreditText("Railways of Osaka, Kyoto and Kobe", "大阪、京都、神戶的鐵道", "大阪・京都・神戸の鉄道"),
                CreditText(
                    "Osaka Metro’s Midosuji Line, the Sanyo Shinkansen from Shin-Kobe to Shin-Osaka, the Tokaido Shinkansen from Shin-Osaka to Maibara, JR West’s Kyoto, Kobe, Osaka Loop, Hanwa and Kansai Airport Lines (with the Haruka limited express), Hankyu’s Kyoto Main Line, Hanshin’s Main and Namba Lines, Kintetsu’s Namba and Nara Lines, Keihan’s Main, Oto and Nakanoshima Lines and Nankai’s Main and Airport Lines, with their stations’ names in Chinese, English and Japanese. Some lines run at estimated intervals, while through-running, rapid and limited-express services follow scheduled calling patterns.",
                    "大阪地鐵御堂筋線、山陽新幹線新神戶到新大阪、東海道新幹線新大阪到米原、JR西日本的京都・神戶線、大阪環狀線、阪和線與關西機場線（含特急遙號）、阪急京都本線、阪神本線與難波線、近鐵難波・奈良線、京阪本線・鴨東線與中之島線，以及南海本線與空港線，車站有中文、英文與日文站名。部分路線照估計的班距行駛，直通與快急／特急班次依時刻表停靠或跳站。",
                    "Osaka Metro御堂筋線、山陽新幹線の新神戸〜新大阪、東海道新幹線の新大阪〜米原、JR西日本のJR京都線・JR神戸線・大阪環状線・阪和線・関西空港線（特急「はるか」を含む）、阪急京都本線、阪神本線・阪神なんば線、近鉄難波線・奈良線、京阪電鉄（京阪本線・鴨東線・中之島線）、南海電鉄（南海本線・空港線）の各路線と、中国語・英語・日本語の駅名。一部の路線は推定の運転間隔で走り、直通列車や快速急行・特急は時刻表の停車パターンに従って運行します。",
                ),
                CreditText(
                    "Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges of the two Shinkansen lines, JR Kyoto, Kobe, Hanwa and Kansai Airport Lines, Midosuji Line, Hankyu Kyoto Main Line, Keihan Main, Oto and Nakanoshima Lines and Nankai Main and Airport Lines (and missing bridges on the Kansai Airport limited express Haruka’s route, the Osaka Loop, Hanshin Main and Kintetsu Namba–Nara Lines) aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). The game is not affiliated with Osaka Metro, West Japan Railway Company, Central Japan Railway Company, Hankyu Corporation, Hanshin Electric Railway, Kintetsu Railway, Keihan Electric Railway, Nankai Electric Railway or the Government of Japan.",
                    "軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；兩條新幹線、JR 京都・神戶・阪和・關西機場線、御堂筋線、阪急京都本線、京阪本線・鴨東線・中之島線與南海本線・空港線的軌道中心線與漏標橋梁（以及關空特急遙號行經路段、大阪環狀線、阪神本線與近鐵難波・奈良線漏標橋梁）以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。本遊戲與 Osaka Metro、西日本旅客鐵道、東海旅客鐵道、阪急電鐵、阪神電氣鐵道、近畿日本鐵道、京阪電氣鐵道、南海電氣鐵道、日本政府沒有任何關係。",
                    "線路、トンネル、高架：© OpenStreetMap contributors, ODbL 1.0。新幹線2路線、JR京都・神戸・阪和・関西空港線、御堂筋線、阪急京都本線、京阪本線・鴨東線・中之島線および南海本線・空港線の線路中心線と未記載の橋梁（ならびに関空特急「はるか」の経路、大阪環状線・阪神本線・近鉄難波線・奈良線の未記載の橋梁）は国土地理院最適化ベクトルタイルを加工して作成。駅と日本語駅名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成、CC BY 4.0。本ゲームはOsaka Metro、西日本旅客鉄道、東海旅客鉄道、阪急電鉄、阪神電気鉄道、近畿日本鉄道、京阪電気鉄道、南海電気鉄道および日本国政府とは関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("National Land Numerical Information: Railway Data", "国土数値情報 鉄道データ", "国土数値情報 鉄道データ"), "https://nlftp.mlit.go.jp/ksj/gml/datalist/KsjTmplt-N02-2025.html"),
                    ccBy,
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "kansaiMap",
                CreditText("Kansai’s map", "京阪神的地圖", "京阪神の地図"),
                CreditText(
                    "On Kansai’s map, the sea, lakes and rivers, roads, parks, the airports and place names, on the flat map and the 3D map.",
                    "京阪神地圖上的海、湖泊與河川、道路、公園、機場與地名，平面地圖與 3D 地圖都用。",
                    "京阪神の地図の海と湖と川、道路、公園、空港、地名。平面地図と3D地図の両方で使います。",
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
                "kansaiBuildings",
                CreditText("Kansai’s buildings", "京阪神的建物", "京阪神の建物"),
                CreditText(
                    "On Kansai’s map, the outlines and uses of the buildings on the 3D map, and their storeys where they are recorded.",
                    "京阪神地圖上，3D 地圖裡建物的外形與用途，有記錄的還有樓層數。",
                    "京阪神の3D地図の建物の形と用途、および記録のある階数。",
                ),
                CreditText(
                    "© OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. Storeys that are not recorded are this game’s estimate.",
                    "© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。沒有記錄的樓層數是本遊戲的估計。",
                    "© OpenStreetMap contributors、Open Database License (ODbL) 1.0 に基づき利用、2026年12月までのデータです。記録のない階数はゲームの推定です。",
                ),
                listOf(
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "kansaiAbenoHarukas",
                CreditText("Abeno Harukas", "阿倍野 HARUKAS", "あべのハルカス"),
                CreditText(
                    "On Kansai’s 3D map, the shape of Abeno Harukas and the ground it stands on.",
                    "京阪神的 3D 地圖上，阿倍野 HARUKAS 的外形與它所在的地面。",
                    "京阪神の3Dマップで、あべのハルカスの形と建つ地面。",
                ),
                CreditText(
                    "Outline and storeys: © OpenStreetMap contributors, ODbL 1.0. Ground: made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成). The tower’s footprint checked against: 3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. The game is not affiliated with Abeno Harukas or the Kintetsu Group.",
                    "外框與樓層：© OpenStreetMap 貢獻者，ODbL 1.0。 地面：国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。 塔樓的平面以此核對： 3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 本遊戲與阿倍野 HARUKAS、近鐵集團沒有任何關係。",
                    "外形と階数：© OpenStreetMap contributors、ODbL 1.0。 地面：国土地理院の標高タイルを加工して作成。 タワーの平面形状の照合： 3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 本ゲームはあべのハルカスおよび近鉄グループとは関係ありません。",
                ),
                listOf(
                    osmCopyright,
                    gsiTerms,
                    plateau,
                    CreditLink(CreditText(
                        "Project PLATEAU: Osaka City (2025)",
                        "Project PLATEAU：大阪市（2025）",
                        "Project PLATEAU：大阪市（2025）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025"),
                ),
            ),
            DataSourceCreditEntry(
                "kansaiKoshien",
                CreditText("Hanshin Koshien Stadium", "阪神甲子園球場", "阪神甲子園球場"),
                CreditText(
                    "On Kansai’s 3D map, the shape and heights of Hanshin Koshien Stadium.",
                    "京阪神的 3D 地圖上，阪神甲子園球場的外形與高度。",
                    "京阪神の3Dマップにある阪神甲子園球場の形と高さです。",
                ),
                CreditText(
                    "Outlines: © OpenStreetMap contributors, ODbL 1.0. Heights: made by processing Hyogo Prefecture’s 1 m surface model (兵庫県_全域DSM（2010年度～2018年度）、兵庫県), CC BY 4.0. The game is not affiliated with the stadium, the Hanshin Tigers or Hanshin Electric Railway.",
                    "外框：© OpenStreetMap 貢獻者，ODbL 1.0。 高度：以兵庫縣 1 公尺數值表層模型加工製作（兵庫県_全域DSM（2010年度～2018年度）、兵庫県），CC BY 4.0。 本遊戲與球場、阪神虎隊、阪神電氣鐵道沒有任何關係。",
                    "外形：© OpenStreetMap contributors、ODbL 1.0。 高さ：兵庫県の1mメッシュ数値表層モデル（兵庫県_全域DSM（2010年度～2018年度）、兵庫県）を加工して作成。CC BY 4.0。 このゲームは、球場、阪神タイガース、阪神電気鉄道とは関係ありません。",
                ),
                listOf(
                    osmCopyright,
                    CreditLink(CreditText("Hyogo Prefecture: elevation data", "兵庫縣：標高資料", "兵庫県：標高データ"), "https://www.geospatial.jp/ckan/dataset/2010-2018-hyogo-geo-potal"),
                    ccBy,
                ),
            ),
            DataSourceCreditEntry(
                "kansaiMuseumAndDome",
                CreditText("Kobe Maritime Museum and Kyocera Dome Osaka", "神戶海洋博物館與京瓷巨蛋大阪", "神戸海洋博物館と京セラドーム大阪"),
                CreditText(
                    "On Kansai’s 3D map, the shapes of the Kobe Maritime Museum and Kyocera Dome Osaka and the ground they stand on.",
                    "京阪神的 3D 地圖上，神戶海洋博物館與京瓷巨蛋大阪的外形與它們所在的地面。",
                    "京阪神の3Dマップにある神戸海洋博物館と京セラドーム大阪の形と、建っている地面です。",
                ),
                CreditText(
                    "Outlines: © OpenStreetMap contributors, ODbL 1.0. Ground: made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成). The game is not affiliated with the museum, the dome, Kawasaki Heavy Industries, Kyocera Corporation or the ORIX Buffaloes.",
                    "外框：© OpenStreetMap 貢獻者，ODbL 1.0。 地面：国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。 本遊戲與博物館、巨蛋、川崎重工業、京瓷公司、歐力士猛牛隊沒有任何關係。",
                    "外形：© OpenStreetMap contributors、ODbL 1.0。 地面：国土地理院の標高タイルを加工して作成。 このゲームは、博物館、ドーム、川崎重工業、京セラ株式会社、オリックス・バファローズとは関係ありません。",
                ),
                listOf(
                    osmCopyright,
                    gsiTerms,
                ),
            ),
            DataSourceCreditEntry(
                "kansaiTerrain",
                CreditText("Kansai’s terrain", "京阪神的地形", "京阪神の地形"),
                CreditText(
                    "Kansai’s hills and plains: how high the ground is where track is laid, and the hill shading of the map.",
                    "京阪神的山丘與平原：軌道鋪設處地面多高，以及地圖上山的陰影。",
                    "京阪神の山と平野：線路を敷く場所の地面の高さと、地図の陰影起伏。",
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
                "kansaiStreetLevels",
                CreditText("Kansai’s street levels", "京阪神的街道高度", "京阪神の道路の高さ"),
                CreditText(
                    "On Kansai’s 3D map, how the roads rise and fall along the hills.",
                    "京阪神的 3D 地圖上，道路沿山坡的起伏。",
                    "京阪神の3Dマップで、坂道に沿った道路の起伏を表すデータです。",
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
                "kansaiPopulation",
                CreditText("Kansai’s people", "京阪神的人口", "京阪神の人口"),
                CreditText(
                    "Where people live and where they work on Kansai’s map, for how many ride from each station and where they go.",
                    "京阪神地圖上的人住在哪裡、在哪裡上班，用來算每一站有多少人搭車、要去哪裡。",
                    "京阪神の地図で人が住む場所と働く場所。各駅の利用者数と行き先の計算に使います。",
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
                "kansaiAirports",
                CreditText(
                    "Kansai International, Osaka International (Itami) and Kobe Airports",
                    "關西國際、大阪國際（伊丹）與神戶機場",
                    "関西国際空港、大阪国際空港（伊丹）、神戸空港",
                ),
                CreditText(
                    "On Kansai’s map, how many passengers and flights each of these airports has in a day, and where their flights go.",
                    "京阪神地圖上這三座機場一天各有多少旅客與航班，以及飛往哪裡。",
                    "関西の地図で、これらの空港それぞれの1日の旅客数と便数、および就航先。",
                ),
                CreditText(
                    "Passengers and flights of 2025: Kansai Airports. Itami’s flights to Kyushu: the Ministry of Land, Infrastructure, Transport and Tourism (Japan), air transport statistics, and Toyonaka City. Flights to Taiwan: Civil Aviation Administration, Ministry of Transportation and Communications (Taiwan), Civil Aviation Statistics annual report 2025. Positions: OpenStreetMap contributors. The game is not affiliated with the airports.",
                    "2025 年的旅客與航班：關西機場公司。伊丹飛九州的航線：日本國土交通省航空輸送統計與豐中市。飛台灣的航線：交通部民用航空局《民航統計年報》2025 年。位置：OpenStreetMap 貢獻者。本遊戲與這三座機場沒有任何關係。",
                    "2025年の旅客数と便数：関西エアポート。伊丹と九州を結ぶ路線：国土交通省 航空輸送統計、豊中市。台湾への路線：台湾 交通部民用航空局『民航統計年報』2025年。位置：OpenStreetMap 貢献者。本ゲームは各空港とは一切関係ありません。",
                ),
                listOf(
                    CreditLink(CreditText("Kansai Airports: traffic report", "關西機場公司：利用狀況", "関西エアポート：利用状況"), "https://assets.kansai-airports.co.jp/e7d7ab78-j_260126_trafficreport_december2025.pdf"),
                    CreditLink(CreditText("Civil Aviation Administration", "交通部民用航空局", "交通部民用航空局"), DataSourceCreditsCatalog.CIVIL_AVIATION_URL),
                    osmCopyright,
                ),
            ),
            DataSourceCreditEntry(
                "kansaiPlaceNames",
                CreditText("Kansai place names", "京阪神的地名", "京阪神の地名"),
                CreditText(
                    "Municipalities, designated-city wards and local district names across Shiga, Kyoto, Osaka, Hyogo, Nara and Wakayama for the current location label, station naming and city requests.",
                    "滋賀、京都、大阪、兵庫、奈良、和歌山六府縣的市區町村、政令指定都市行政區與各地名，用於目前位置顯示、車站命名與城市委託。",
                    "滋賀・京都・大阪・兵庫・奈良・和歌山の2府4県の市区町村、政令指定都市の行政区および各地名。現在地表示、駅名の設定、都市からの依頼に使います。",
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
            DataSourceCreditEntry(
                "kansaiStations",
                CreditText("Kansai’s station buildings", "京阪神的車站建築", "京阪神の駅舎"),
                CreditText(
                    "The 3D buildings of Osaka, Shin-Osaka, Kyoto, Hankyu’s Osaka-umeda, Kansai Airport, Nankai’s Namba, Shin-Imamiya and Tennoji Stations.",
                    "大阪、新大阪、京都、阪急大阪梅田、關西機場、南海難波、新今宮與天王寺八座車站的 3D 建築。",
                    "大阪駅、新大阪駅、京都駅、阪急大阪梅田駅、関西空港駅、南海なんば駅、新今宮駅、天王寺駅の3D駅舎。",
                ),
                CreditText(
                    "3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 3D都市モデル（Project PLATEAU）京都市（2025）（国土交通省／京都市）（https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025）を加工して作成. Outlines: © OpenStreetMap contributors, ODbL 1.0. Kansai Airport, Nankai’s Namba, Shin-Imamiya and Tennoji Stations: drawn from OpenStreetMap outlines and track lines.",
                    "3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 3D都市モデル（Project PLATEAU）京都市（2025）（国土交通省／京都市）（https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025）を加工して作成. 外框：© OpenStreetMap 貢獻者，ODbL 1.0。 關西機場、南海難波、新今宮與天王寺四站：依 OpenStreetMap 的外框與軌道線繪製。",
                    "3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. 3D都市モデル（Project PLATEAU）京都市（2025）（国土交通省／京都市）（https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025）を加工して作成. 外形：© OpenStreetMap contributors、ODbL 1.0。 関西空港駅、南海なんば駅、新今宮駅、天王寺駅：OpenStreetMap の外形と線路データから作成。",
                ),
                listOf(
                    plateau,
                    CreditLink(CreditText(
                        "Project PLATEAU: Osaka City (2025)",
                        "Project PLATEAU：大阪市（2025）",
                        "Project PLATEAU：大阪市（2025）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025"),
                    CreditLink(CreditText(
                        "Project PLATEAU: Kyoto City (2025)",
                        "Project PLATEAU：京都市（2025）",
                        "Project PLATEAU：京都市（2025）",
                    ), "https://www.geospatial.jp/ckan/dataset/plateau-26100-kyoto-shi-2025"),
                    osmCopyright,
                ),
            ),
        ),
        footer = DataSourceCreditsCatalog.JAPAN_PROCESSING_NOTE,
    )
}
