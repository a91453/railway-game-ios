// The data sources page: Kansai's map (Japan).
// One file of `DataSourceCredits` (DATA-CREDITS-PER-MAP): `sections(in:)` in
// DataSourceCredits.swift lists the sections in their order; the shared
// links and notices are there too.

extension DataSourceCredits {
    /// Decision 1262: Kansai's map (`MapPacks/kansai`, made by
    /// `tools/kansai-map/`), credited once it is open: its railways now,
    /// its ground's sources when the pack has its ground.
    static func kansaiSection(in language: DisplayLanguage) -> DataSourceSection {
        DataSourceSection(
            id: "kansaiRailways",
            title: language.text("Kansai’s Railways", "京阪神的鐵道"),
            credits: [
                // Decision 2083: the GSI calibration names every line it moved
                // (`tools/kansai-map/kansai_sources.json`: Keihan `KH`, `KHN`,
                // Nankai `NK`, `NKA`) and the Haruka's recovered bridges
                // (`HRK`); the notice opens with the track, as the list grew.
                DataSourceCredit(
                    id: "kansaiLines",
                    title: language.text("Railways of Osaka, Kyoto and Kobe", "大阪、京都、神戶的鐵道"),
                    detail: language.text(
                        "Osaka Metro’s Midosuji Line, the Sanyo Shinkansen from Shin-Kobe to Shin-Osaka, the Tokaido Shinkansen from Shin-Osaka to Maibara, JR West’s Kyoto, Kobe, Osaka Loop, Hanwa and Kansai Airport Lines (with the Haruka limited express), Hankyu’s Kyoto Main Line, Hanshin’s Main and Namba Lines, Kintetsu’s Namba and Nara Lines, Keihan’s Main, Oto and Nakanoshima Lines and Nankai’s Main and Airport Lines, with their stations’ names in Chinese, English and Japanese. Some lines run at estimated intervals, while through-running, rapid and limited-express services follow scheduled calling patterns.",
                        "大阪地鐵御堂筋線、山陽新幹線新神戶到新大阪、東海道新幹線新大阪到米原、JR西日本的京都・神戶線、大阪環狀線、阪和線與關西機場線（含特急遙號）、阪急京都本線、阪神本線與難波線、近鐵難波・奈良線、京阪本線・鴨東線與中之島線，以及南海本線與空港線，車站有中文、英文與日文站名。部分路線照估計的班距行駛，直通與快急／特急班次依時刻表停靠或跳站。"
                    ),
                    notice: language.text(
                        "Track, tunnels and viaducts: © OpenStreetMap contributors, ODbL 1.0; track centrelines and missing bridges of the two Shinkansen lines, JR Kyoto, Kobe, Hanwa and Kansai Airport Lines, Midosuji Line, Hankyu Kyoto Main Line, Keihan Main, Oto and Nakanoshima Lines and Nankai Main and Airport Lines (and missing bridges on the Kansai Airport limited express Haruka’s route, the Osaka Loop, Hanshin Main and Kintetsu Namba–Nara Lines) aligned with the Geospatial Information Authority of Japan’s Optimized Vector Tiles (国土地理院最適化ベクトルタイルを加工して作成). Stations and their Japanese names: made by processing “National Land Numerical Information (Railway Data)” (Ministry of Land, Infrastructure, Transport and Tourism), CC BY 4.0 (「国土数値情報（鉄道データ）」（国土交通省）を加工して作成). The game is not affiliated with Osaka Metro, West Japan Railway Company, Central Japan Railway Company, Hankyu Corporation, Hanshin Electric Railway, Kintetsu Railway, Keihan Electric Railway, Nankai Electric Railway or the Government of Japan.",
                        "軌道、隧道與高架：© OpenStreetMap 貢獻者，ODbL 1.0；兩條新幹線、JR 京都・神戶・阪和・關西機場線、御堂筋線、阪急京都本線、京阪本線・鴨東線・中之島線與南海本線・空港線的軌道中心線與漏標橋梁（以及關空特急遙號行經路段、大阪環狀線、阪神本線與近鐵難波・奈良線漏標橋梁）以国土地理院最適化ベクトルタイルを加工して作成（日本國土地理院最適化向量圖磚加工校準）。車站與日文站名：「国土数値情報（鉄道データ）」（国土交通省）を加工して作成，CC BY 4.0。本遊戲與 Osaka Metro、西日本旅客鐵道、東海旅客鐵道、阪急電鐵、阪神電氣鐵道、近畿日本鐵道、京阪電氣鐵道、南海電氣鐵道、日本政府沒有任何關係。"
                    ),
                    links: [
                        landNumericalRailwayData(in: language),
                        ccByLicense,
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1262 (KANSAI-GROUND) & Review L50 P2-2: the pack's base map,
                // buildings, elevation terrain and census population.
                DataSourceCredit(
                    id: "kansaiMap",
                    title: language.text("Kansai’s map", "京阪神的地圖"),
                    detail: language.text(
                        "On Kansai’s map, the sea, lakes and rivers, roads, parks, the airports and place names, on the flat map and the 3D map.",
                        "京阪神地圖上的海、湖泊與河川、道路、公園、機場與地名，平面地圖與 3D 地圖都用。"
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
                    id: "kansaiBuildings",
                    title: language.text("Kansai’s buildings", "京阪神的建物"),
                    detail: language.text(
                        "On Kansai’s map, the outlines and uses of the buildings on the 3D map, and their storeys where they are recorded.",
                        "京阪神地圖上，3D 地圖裡建物的外形與用途，有記錄的還有樓層數。"
                    ),
                    notice: language.text(
                        "© OpenStreetMap contributors, under the Open Database License (ODbL) 1.0, data to December 2026. Storeys that are not recorded are this game’s estimate.",
                        "© OpenStreetMap 貢獻者，依開放資料庫授權（ODbL）1.0 使用，資料到 2026 年 12 月。沒有記錄的樓層數是本遊戲的估計。"
                    ),
                    links: [
                        openStreetMapCopyright(in: language),
                    ]
                ),
                // Decision 1444: Abeno Harukas on the 3D map, made from
                // OpenStreetMap's outline on the GSI DEM's ground, its west
                // tower's corners checked against PLATEAU's Osaka City
                // (2025) model, which PDL 1.0 asks to be named as processed.
                DataSourceCredit(
                    id: "kansaiAbenoHarukas",
                    title: language.text("Abeno Harukas", "阿倍野 HARUKAS"),
                    detail: language.text(
                        "On Kansai’s 3D map, the shape of Abeno Harukas and the ground it stands on.",
                        "京阪神的 3D 地圖上，阿倍野 HARUKAS 的外形與它所在的地面。"
                    ),
                    notice: language.text("Outline and storeys: © OpenStreetMap contributors, ODbL 1.0.", "外框與樓層：© OpenStreetMap 貢獻者，ODbL 1.0。")
                        + " " + language.text(
                            "Ground: made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成).",
                            "地面：国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。"
                        )
                        + " " + language.text("The tower’s footprint checked against:", "塔樓的平面以此核對：")
                        + " 3D都市モデル（Project PLATEAU）大阪市（2025）（国土交通省／大阪市）（https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025）を加工して作成. "
                        + language.text(
                            "The game is not affiliated with Abeno Harukas or the Kintetsu Group.",
                            "本遊戲與阿倍野 HARUKAS、近鐵集團沒有任何關係。"
                        ),
                    links: [
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                        DataSourceCredit.Link(title: "Project PLATEAU", url: "https://www.mlit.go.jp/plateau/site-policy/"),
                        DataSourceCredit.Link(title: language.text("Project PLATEAU: Osaka City (2025)", "Project PLATEAU：大阪市（2025）"),
                                              url: "https://www.geospatial.jp/ckan/dataset/plateau-27100-osaka-shi-2025"),
                    ]
                ),
                // Decision 1963: its heights are read from Hyogo
                // Prefecture's own survey.
                DataSourceCredit(
                    id: "kansaiKoshien",
                    title: language.text("Hanshin Koshien Stadium", "阪神甲子園球場"),
                    detail: language.text(
                        "On Kansai’s 3D map, the shape and heights of Hanshin Koshien Stadium.",
                        "京阪神的 3D 地圖上，阪神甲子園球場的外形與高度。"
                    ),
                    notice: language.text("Outlines: © OpenStreetMap contributors, ODbL 1.0.", "外框：© OpenStreetMap 貢獻者，ODbL 1.0。")
                        + " " + language.text(
                            "Heights: made by processing Hyogo Prefecture’s 1 m surface model (兵庫県_全域DSM（2010年度～2018年度）、兵庫県), CC BY 4.0.",
                            "高度：以兵庫縣 1 公尺數值表層模型加工製作（兵庫県_全域DSM（2010年度～2018年度）、兵庫県），CC BY 4.0。"
                        )
                        + " " + language.text(
                            "The game is not affiliated with the stadium, the Hanshin Tigers or Hanshin Electric Railway.",
                            "本遊戲與球場、阪神虎隊、阪神電氣鐵道沒有任何關係。"
                        ),
                    links: [
                        openStreetMapCopyright(in: language),
                        DataSourceCredit.Link(title: language.text("Hyogo Prefecture: elevation data", "兵庫縣：標高資料"),
                                              url: "https://www.geospatial.jp/ckan/dataset/2010-2018-hyogo-geo-potal"),
                        DataSourceCredit.Link(title: "CC BY 4.0", url: "https://creativecommons.org/licenses/by/4.0/"),
                    ]
                ),
                // Decision 1975: made on OpenStreetMap's outlines, their
                // foundations as deep as the GSI's ground falls under them.
                DataSourceCredit(
                    id: "kansaiMuseumAndDome",
                    title: language.text("Kobe Maritime Museum and Kyocera Dome Osaka", "神戶海洋博物館與京瓷巨蛋大阪"),
                    detail: language.text(
                        "On Kansai’s 3D map, the shapes of the Kobe Maritime Museum and Kyocera Dome Osaka and the ground they stand on.",
                        "京阪神的 3D 地圖上，神戶海洋博物館與京瓷巨蛋大阪的外形與它們所在的地面。"
                    ),
                    notice: language.text("Outlines: © OpenStreetMap contributors, ODbL 1.0.", "外框：© OpenStreetMap 貢獻者，ODbL 1.0。")
                        + " " + language.text(
                            "Ground: made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成).",
                            "地面：国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。"
                        )
                        + " " + language.text(
                            "The game is not affiliated with the museum, the dome, Kawasaki Heavy Industries, Kyocera Corporation or the ORIX Buffaloes.",
                            "本遊戲與博物館、巨蛋、川崎重工業、京瓷公司、歐力士猛牛隊沒有任何關係。"
                        ),
                    links: [
                        openStreetMapCopyright(in: language),
                        gsiTermsOfUse(in: language),
                    ]
                ),
                DataSourceCredit(
                    id: "kansaiTerrain",
                    title: language.text("Kansai’s terrain", "京阪神的地形"),
                    detail: language.text(
                        "Kansai’s hills and plains: how high the ground is where track is laid, and the hill shading of the map.",
                        "京阪神的山丘與平原：軌道鋪設處地面多高，以及地圖上山的陰影。"
                    ),
                    notice: language.text(
                        "Made by processing the Geospatial Information Authority of Japan’s elevation tiles (国土地理院の標高タイルを加工して作成).",
                        "国土地理院の標高タイルを加工して作成（以日本國土地理院的標高圖磚加工製作）。"
                    ),
                    links: [
                        gsiTermsOfUse(in: language),
                    ]
                ),
                // Decision 1280: the levels Kansai's streets keep across all
                // six prefectures (`<part>/road_levels.dat`), sampled from
                // GSI 1 m / 5 m / 10 m elevation tiles along OpenStreetMap's
                // ground streets.
                DataSourceCredit(
                    id: "kansaiStreetLevels",
                    title: language.text("Kansai’s street levels", "京阪神的街道高度"),
                    detail: language.text(
                        "On Kansai’s 3D map, how the roads rise and fall along the hills.",
                        "京阪神的 3D 地圖上，道路沿山坡的起伏。"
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
                    id: "kansaiPopulation",
                    title: language.text("Kansai’s people", "京阪神的人口"),
                    detail: language.text(
                        "Where people live and where they work on Kansai’s map, for how many ride from each station and where they go.",
                        "京阪神地圖上的人住在哪裡、在哪裡上班，用來算每一站有多少人搭車、要去哪裡。"
                    ),
                    notice: language.text(
                        "Made by processing the 2020 Population Census and the 2021 Economic Census for Business Activity, 500 m grids (Statistics Bureau, Ministry of Internal Affairs and Communications), from e-Stat, the portal site of official statistics of Japan (「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成). Each 500 m cell’s people and workers are spread evenly over it.",
                        "「令和2年国勢調査」「令和3年経済センサス‐活動調査」（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成（以日本總務省統計局 2020 年國勢調查與 2021 年經濟普查的 500 公尺網格加工製作，資料取自政府統計入口網站 e-Stat）。每個 500 公尺格的人與上班的人平均分在格內。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("e-Stat terms of use", "e-Stat 使用條款"), url: "https://www.e-stat.go.jp/terms-of-use"),
                    ]
                ),
                // Decision 1287: Kansai's three airports
                // (`AirportCatalog.overseasPlaces`).
                DataSourceCredit(
                    id: "kansaiAirports",
                    title: language.text("Kansai International, Osaka International (Itami) and Kobe Airports", "關西國際、大阪國際（伊丹）與神戶機場"),
                    detail: language.text(
                        "On Kansai’s map, how many passengers and flights each of these airports has in a day, and where their flights go.",
                        "京阪神地圖上這三座機場一天各有多少旅客與航班，以及飛往哪裡。"
                    ),
                    notice: language.text(
                        "Passengers and flights of 2025: Kansai Airports. Itami’s flights to Kyushu: the Ministry of Land, Infrastructure, Transport and Tourism (Japan), air transport statistics, and Toyonaka City. Flights to Taiwan: Civil Aviation Administration, Ministry of Transportation and Communications (Taiwan), Civil Aviation Statistics annual report 2025. Positions: OpenStreetMap contributors. The game is not affiliated with the airports.",
                        "2025 年的旅客與航班：關西機場公司。伊丹飛九州的航線：日本國土交通省航空輸送統計與豐中市。飛台灣的航線：交通部民用航空局《民航統計年報》2025 年。位置：OpenStreetMap 貢獻者。本遊戲與這三座機場沒有任何關係。"
                    ),
                    links: [
                        DataSourceCredit.Link(title: language.text("Kansai Airports: traffic report", "關西機場公司：利用狀況"),
                                              url: "https://assets.kansai-airports.co.jp/e7d7ab78-j_260126_trafficreport_december2025.pdf"),
                        civilAviation(in: language),
                        openStreetMapCopyright(in: language),
                    ]
                ),
                // Decision 1276: Kansai six-prefecture municipalities, wards and
                // settlements (`MapPacks/kansai/place_names.json`).
                DataSourceCredit(
                    id: "kansaiPlaceNames",
                    title: language.text("Kansai place names", "京阪神的地名"),
                    detail: language.text(
                        "Municipalities, designated-city wards and local district names across Shiga, Kyoto, Osaka, Hyogo, Nara and Wakayama for the current location label, station naming and city requests.",
                        "滋賀、京都、大阪、兵庫、奈良、和歌山六府縣的市區町村、政令指定都市行政區與各地名，用於目前位置顯示、車站命名與城市委託。"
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
}
