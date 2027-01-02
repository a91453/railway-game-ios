/// Decision 415: the "What's New" card (這版新增): what each build brought,
/// for the player, in both languages. It shows once, the first time an
/// updated app opens (``GameLauncher/showsWhatsNew``), and again from Help.
///
/// Before each TestFlight release, the newest entry is written with
/// `.github/testflight-whats-new.md` (decision 415 says how; every release,
/// owner 2026-11-28, which `tools/release/testflight-local.sh` checks), and
/// each line's Japanese goes into the Japanese table under its English
/// (`Translations/Japanese.swift`): a new entry
/// on top with a new ``Entry/id`` shows the card again to everyone who
/// updates; an entry already released keeps its id.
///
/// A pull request between releases does not edit ``entries``: it adds a
/// file of its own with its line to `WhatsNewNext/new/` or
/// `WhatsNewNext/fixed/` (the README there), so two pull requests never
/// change the same line, and the release moves them here.
public enum WhatsNew {
    /// One build's news.
    public struct Entry: Equatable, Sendable, Identifiable {
        /// Never changed once released: the card shows again whenever the
        /// newest entry's id is not the one last seen.
        public let id: String
        /// What the player can now do, one line each.
        public let items: [Line]
        /// What works again.
        public let fixes: [Line]
    }

    /// One line in both languages.
    public struct Line: Equatable, Sendable {
        public let english: String
        public let chinese: String

        public func text(in language: DisplayLanguage) -> String {
            language.text(english, chinese)
        }
    }

    /// The released builds' news, the newest first. The next build's lines
    /// wait in `WhatsNewNext/` until its release.
    public static let entries: [Entry] = [
        // 192 (0.9.0 JR Kyoto & Kobe Four Tracks, Two-Way Crossovers, Map Picker Tabs, Window Sights, Scenic Photo Spots, 16 Kyoto, Hong Kong & Taipei Landmarks): decisions 2549, 2558, 2560-2561, 2569, 2571-2572, 2574-2576, 2578-2581, 2583-2585, 2594-2595, 2598-2599, 2601.
        Entry(
            id: "2027-01-02-192",
            items: [
                Line(
                    english: "The JR Kyoto and Kobe Lines now have four tracks, with Special Rapid trains on the outer two. If you own them already, remove them (and Haruka, if you have it) and buy them again.",
                    chinese: "JR 京都・神戶線有四股軌道了，外側兩股跑新快速。已經買過的，先拆掉（有關空特急遙也一起拆）再重買就會換新。"
                ),
                Line(
                    english: "Stations on double track now get crossovers both ways, so trains go out on one track and come back on the other. At older stations, tap “Add crossovers the other way.”",
                    chinese: "複線車站的渡線兩個方向都通了，列車去程和回程分走兩側的軌道。舊車站點「補上另一方向的渡線」就能補齊。"
                ),
                Line(
                    english: "Choosing a real-world map is clearer: each region has its own tab, starting places come first, and whole maps that count no achievements are at the bottom.",
                    chinese: "選實景地圖更清楚：每個地區各有分頁，起點排在最前面，不計成就與排名的「自由全開」移到最底下。"
                ),
                Line(
                    english: "Riding with a train at a window or in the cab, you are told which side a landmark will be on before it comes by. Tap to look.",
                    chinese: "從車窗或駕駛室跟車時，經過地標前會先說在左側還是右側；點一下，鏡頭就轉過去看。"
                ),
                Line(
                    english: "Photo mode has a Scenic button that flies to the best views on each map. By day, the Blue Train dims its coach lights in tunnels.",
                    chinese: "拍照模式多了「精選」，一點就飛到各地圖的精選機位。藍皮解憂號白天進隧道，車廂會熄燈轉昏黃。"
                ),
                Line(
                    english: "Sightseeing and night trains now welcome you aboard as they set off. Seasonal specials add Hong Kong and Rovaniemi, and View now takes you straight there.",
                    chinese: "觀光列車與夜車離開首站時會送上歡迎詞；季節觀光列車新增香港與羅瓦涅米，按「現在去看」就能直接前往。"
                ),
                Line(
                    english: "Five World Heritage temples and shrines join Kyoto's 3D map: Kinkaku-ji, Ryoan-ji, Tenryu-ji, Daigo-ji, and Shimogamo Shrine.",
                    chinese: "京都 3D 地圖新增五座世界遺產：金閣寺、龍安寺、天龍寺、醍醐寺、下鴨神社。"
                ),
                Line(
                    english: "Five more heritage landmarks join Hong Kong's 3D map: the Tang Chung Ling Ancestral Hall in Fanling, Kau Yan Church, Maryknoll Convent School, King's College, and the Tin Hau Temple in Causeway Bay.",
                    chinese: "香港 3D 地圖新增五座古蹟：粉嶺松嶺鄧公祠、西營盤救恩堂、九龍塘瑪利諾修院學校、般咸道英皇書院、銅鑼灣天后廟。"
                ),
                Line(
                    english: "Four heritage landmarks join the 3D map: the Hau Wong Temple, Béthanie and the Yau Ma Tei Theatre in Hong Kong, and the Qingshan Temple in Taipei's Wanhua.",
                    chinese: "3D 地圖新增四座古蹟：香港九龍城侯王古廟、薄扶林伯大尼修院、油麻地戲院，以及臺北萬華艋舺青山宮。"
                ),
                Line(
                    english: "The Former Marine Police Headquarters in Tsim Sha Tsui joins Hong Kong's 3D map, with its colonnaded main building, signal tower, terraces and red-brick fire station.",
                    chinese: "香港 3D 地圖新增尖沙咀前水警總區總部：列柱迴廊的主樓、訊號塔、層層露台與紅磚消防局都在。"
                ),
                Line(
                    english: "University Hall in Pok Fu Lam joins Hong Kong's 3D map: a white, castle-like mansion on the hillside, with red roofs, turrets and arcades.",
                    chinese: "香港 3D 地圖新增薄扶林大學堂：山坡上像城堡的白色大宅，紅瓦頂、角塔與拱廊都在。"
                ),
                Line(
                    english: "Maps now download with less free space on the device, and when there isn't enough room, the game tells you how much to free up.",
                    chinese: "下載地圖需要預留的空間變少了；裝置空間不足時，會告訴你大約要清出多少。"
                ),
            ],
            fixes: [
                Line(
                    english: "The 3D map is steadier and uses less memory, so the game is less likely to close when you leave the app, open the Train Garage or the 3D city full screen, or take photos for a long time.",
                    chinese: "3D 地圖更穩也更省記憶體：切到背景、全螢幕開車庫或 3D 城市、拍照拍很久時，比較不會閃退。"
                ),
                Line(
                    english: "New games on the whole of Taiwan with realistic rules no longer start with too few riders on the metros and railways around Taipei.",
                    chinese: "用寫實規則開「全台灣」新局時，台北都會區的捷運與鐵路運量不再偏低。"
                ),
                Line(
                    english: "The Taiwan High Speed Rail demo now uses the line's three real depots too. With Traffic control off, a full depot no longer leaves trains stuck at platforms, and through trains no longer cross to the opposite platform.",
                    chinese: "台灣高鐵示範也用上三座真實機廠。關閉行車控制時，機廠停滿不再讓列車塞在月台，也不會誤切到對向月台。"
                ),
                Line(
                    english: "Loading a map or a save can be stopped and started again right away, and the button to go back stays on the screen at the largest text sizes.",
                    chinese: "載入地圖或存檔時，可以取消後馬上重新載入；最大字級下也一定看得到返回鈕。"
                ),
                Line(
                    english: "Running out of money in a lesson no longer leaves you stuck: you get just enough tutorial aid to finish the step.",
                    chinese: "課程中把錢花光不會再卡住，會收到剛好夠完成這一步的教學補助。"
                ),
                Line(
                    english: "On small phones held sideways, the map's buttons, place names and messages no longer cover one another, even with large text.",
                    chinese: "小手機橫著拿時，地圖上的按鈕、地名和訊息不再互相蓋住，字放大也一樣。"
                ),
                Line(
                    english: "With the largest text on a small phone, the game menu button is no longer cut off. On iPad, the name of the place ahead no longer shows through the bar at the top.",
                    chinese: "小螢幕手機用大字時，選單按鈕不再被切掉；iPad 上方的工具列也不再和後面的地名疊在一起。"
                ),
                Line(
                    english: "Words on buttons and cards over the map read clearly on any map, and long choices are no longer cut off in narrow windows.",
                    chinese: "地圖上按鈕和卡片的字，不管地圖多亮多暗都看得清楚；視窗比較窄時，長的選項也不會被截掉。"
                ),
                Line(
                    english: "Less moves on the 2D map with Reduce Motion on: its key, the build bar and the track options fade instead of sliding or growing.",
                    chinese: "開「減少動態效果」時，2D 地圖的圖例、施工列與軌道選項改用淡入淡出，不再滑動或放大。"
                ),
            ]
        ),
        // 190 (0.9.0 THSR Three Real Depots & Full-Length Platform Barriers, Haruka on the Hanwa Line, iPad Two-Handed Pencil Pro, 41 Taiwan & Hong Kong Landmarks and Stations): decisions 2416, 2502, 2506, 2517, 2519, 2524, 2528, 2533, 2536, 2539, 2545, 2548, 2550, 2554.
        Entry(
            id: "2027-01-01-190",
            items: [
                Line(
                    english: "The Taiwan High Speed Rail you buy now comes with its three real depots, where they stand and with their real tracks: Wuri Depot, Yanchao Main Workshop and Zuoying Depot.",
                    chinese: "新買的台灣高鐵有三座照真實位置與股道鋪的機廠：烏日基地、燕巢總機廠、左營機廠。"
                ),
                Line(
                    english: "On the 3D map, the sound barriers at Taiwan High Speed Rail's elevated stations now run the length of the platforms and stay in view from afar.",
                    chinese: "台灣高鐵高架車站中間的隔音牆加長到和月台一樣長，鏡頭拉遠也看得到。"
                ),
                Line(
                    english: "On the Kansai map, when you newly buy the Hanwa Line and then the Haruka limited express, Haruka runs on the Hanwa Line's tracks, and the stopping trains pull aside at eight stations to let it by. Hineno Depot now has its 19 sidings where the real ones are.",
                    chinese: "京阪神新買阪和線，再買特急「遙」，遙會走阪和線，普通車在八站靠邊讓它先過。日根野支所照真實位置鋪 19 股。"
                ),
                Line(
                    english: "On iPad, the 3D map now takes both hands: press H, G or U to change the level while the Pencil draws track. Driving by hand, twist an Apple Pencil Pro to work the handle notch by notch, and hold Space to keep the horn sounding.",
                    chinese: "iPad 3D 地圖可以雙手並用：按 H、G、U 換高架、地面、地下，同時用筆鋪軌。開車時轉筆桿推電門，按住空白鍵長鳴。"
                ),
                Line(
                    english: "The Taichung Metro's Wenhua Senior High School, Wenxin Yinghua, Shui-an Temple and Wenxin Forest Park stations and Taiwan Railway's Wuquan Station have their own 3D models.",
                    chinese: "臺中捷運文華高中、文心櫻花、水安宮、文心森林公園四站，還有臺鐵五權站，都有專屬 3D 模型了。"
                ),
                Line(
                    english: "The Taichung Metro's Jiude Station and Taiwan Railway's Toujiacuo Station have their own 3D models, and Nankunshen Daitian Temple in Tainan stands on the map with its five-door gateway.",
                    chinese: "臺中捷運九德站與臺鐵頭家厝站換上專屬 3D 模型，臺南南鯤鯓代天府連同五門牌樓也登上地圖。"
                ),
                Line(
                    english: "Four more landmarks in Taichung on Taiwan's 3D map: the International Convention and Exhibition Center at Shuinan, the Shuinan Transit Hub, the skybridge that joins the two, and the old Taichung Distillery.",
                    chinese: "臺中再添四座 3D 地標：水湳的國際會展中心、轉運中心和連接兩館的立體通廊，還有舊臺中酒廠。"
                ),
                Line(
                    english: "Four more landmarks stand in 3D: Murray House, the Hong Kong Museum of Medical Sciences and the Kowloon Walled City Yamen in Hong Kong, and the Taichung Seventh District Diamond Tower in Taiwan.",
                    chinese: "香港的美利樓、香港醫學博物館、九龍寨城衙門，還有臺中七期鑽石雙塔，四座 3D 地標登上地圖。"
                ),
                Line(
                    english: "Five new landmarks on Taiwan's 3D map: Taipei Post Office by the old North Gate, Taipei Guest House, Songshan's Ciyou Temple, Dalongdong's Baoan Temple, and Keelung Tower.",
                    chinese: "臺北與基隆新增五座 3D 地標：北門旁的臺北郵局、臺北賓館、松山慈祐宮、大龍峒保安宮，還有基隆塔。"
                ),
                Line(
                    english: "Five heritage buildings join Taipei's 3D map: the Control Yuan, the Executive Yuan, Zhongshan Hall, the Museum of Contemporary Art, and the Shilin Official Residence.",
                    chinese: "臺北新增五座 3D 古蹟：監察院、行政院、臺北中山堂、臺北當代藝術館，還有士林官邸。"
                ),
                Line(
                    english: "Four historic buildings join Hong Kong's 3D map: the Former French Mission Building and The Helena May in Central, King Yin Lei on Stubbs Road, and St Mary's Church in Causeway Bay.",
                    chinese: "香港 3D 地圖新增四座歷史建築：中環的前法國外方傳道會大樓與梅夫人婦女會主樓、司徒拔道的景賢里、銅鑼灣的聖馬利亞堂。"
                ),
                Line(
                    english: "The Lo Pan Temple in Kennedy Town now stands on Hong Kong's 3D map.",
                    chinese: "香港堅尼地城的魯班先師廟登上 3D 地圖。"
                ),
                Line(
                    english: "Five more landmarks join Hong Kong's 3D map: the Old Wan Chai Post Office, Haw Par Mansion in Tai Hang, the Museum of History in Tsim Sha Tsui East, the Former North Kowloon Magistracy, and the Old Yau Ma Tei Police Station.",
                    chinese: "香港 3D 地圖新增五座地標：舊灣仔郵政局、大坑虎豹別墅、香港歷史博物館、前北九龍裁判法院、舊油麻地警署。"
                ),
                Line(
                    english: "Five more heritage landmarks join Hong Kong's 3D map: Tung Lin Kok Yuen in Happy Valley, the Hung Hom Kwun Yum Temple, Lin Fa Kung in Tai Hang, the Kowloon Union Church, and St Teresa's Church.",
                    chinese: "香港 3D 地圖新增五座古蹟：跑馬地東蓮覺苑、紅磡觀音廟、大坑蓮花宮、九龍佑寧堂、聖德肋撒堂。"
                ),
            ],
            fixes: []
        ),
        // 189 (0.9.0 Alishan Evi & Real Timetable, iPad Keyboard/Trackpad/Pencil, Manual-Drive Door Side, 37 Five-Region Landmarks & Stations, True Crossings): decisions 2402, 2411, 2414, 2446, 2450, 2459-2460, 2463, 2473, 2477, 2481-2482, 2489, 2492-2493, 2497-2500, 2503.
        Entry(
            id: "2026-12-31-189",
            items: [
                Line(
                    english: "Buy the Alishan Forest Railway and the new Evi (Senli) runs beside the classic DL-38; or pick one of them for every train.",
                    chinese: "買下阿里山林鐵，新列車森里號（Evi）會和經典 DL-38 交錯行駛，也能讓全線都換成其中一款。"
                ),
                Line(
                    english: "The Alishan Forest Railway's real trains now run on the map before you buy it: the new Evi (Senli) and the classic DL-38 take turns on the main line, and its stations list the next departures.",
                    chinese: "還沒買下阿里山林鐵，也能看到照時刻表行駛的真實班次：本線森里號（Evi）與經典 DL-38 交錯，車站也會列出下一班。"
                ),
                Line(
                    english: "On iPad, the 3D map now works with a keyboard, a trackpad and Apple Pencil. Hold ⌘ to see the keys, double-tap the Pencil to switch tools, or drive a train from the keyboard.",
                    chinese: "iPad 的 3D 地圖支援鍵盤、觸控板和 Apple Pencil：長按 ⌘ 看快捷鍵，點兩下筆換工具，鍵盤也能開車。"
                ),
                Line(
                    english: "When you drive by hand, the screen now shows which side the doors open on as you near a stop and while you stand there: left, right or both, to match the platforms on the 3D map.",
                    chinese: "手動駕駛進站與停站時，會顯示左側、右側或雙側開門，與 3D 月台一致。"
                ),
                Line(
                    english: "HSR Hsinchu Station and Taiwan Railway's Liujia Station beside it have their own 3D models: two great curving wings of roof, and the curved white footbridge that joins the two.",
                    chinese: "高鐵新竹站與旁邊的臺鐵六家站換上專屬 3D 模型，看得到兩片弧形大屋頂，和連接兩站的白色弧形空橋。"
                ),
                Line(
                    english: "Fengyuan Station with its slanting folded roof, the Taichung Metro's Jiushe, Wenxin Chongde and Jiuzhangli stations, and Lordi's Square in Rovaniemi have their own 3D models.",
                    chinese: "臺鐵豐原站的斜摺大屋頂、臺中捷運舊社、文心崇德、九張犁三站，還有羅瓦涅米的洛迪廣場，都有專屬 3D 模型了。"
                ),
                Line(
                    english: "Lilin Station on Taiwan Railway's Taichung line and the Taichung Metro's Sihwei Elementary School and Nantun stations have their own 3D models: folded screens under a long roof, a raised silver roof with amber fins, and a waving yellow band.",
                    chinese: "臺鐵栗林站與臺中捷運四維國小、南屯兩站換上專屬 3D 模型，斜摺屏板、銀白長屋頂和波浪黃帶都看得到。"
                ),
                Line(
                    english: "Four new landmarks in Taichung on Taiwan's 3D map: the National Library of Public Information, the Imperial Sugar Company's lakeside office, the Green Museumbrary, and the shopping centre beside the Intercontinental Baseball Stadium.",
                    chinese: "臺中新增四座 3D 地標：國立公共資訊圖書館、湖畔的帝國製糖廠營業所、臺中綠美圖，以及洲際棒球場旁的購物廣場。"
                ),
                Line(
                    english: "Five new landmarks stand in 3D: the riverside farm museum in Rovaniemi, Hong Kong City Hall, St Andrew's Church in Tsim Sha Tsui, the Kaohsiung Museum of Fine Arts, and the shopping centre on Fuxing Road behind Taichung Station.",
                    chinese: "3D 地圖新增五座地標：羅瓦涅米河邊的農莊博物館、香港大會堂、尖沙咀聖安德烈堂、高雄市立美術館，以及臺中復興路商場。"
                ),
                Line(
                    english: "Five heritage landmarks now stand in 3D: the Former Kowloon British School, Lui Seng Chun, Mei Ho House and the Kowloon Mosque in Hong Kong, and Donglong Temple with its golden gateway in Donggang, Pingtung.",
                    chinese: "香港的前九龍英童學校、旺角雷生春、深水埗美荷樓、尖沙咀九龍清真寺，以及屏東東港東隆宮的金色牌樓，都進駐 3D 地圖了。"
                ),
                Line(
                    english: "Three more landmarks stand in 3D: the National Museum of Taiwan Literature in Tainan, Sha Tin Racecourse with its covered parade ring by Hong Kong's East Rail Line, and the Main Building of the University of Hong Kong.",
                    chinese: "地圖新增三座 3D 地標：臺南的國立臺灣文學館、香港東鐵綫旁的沙田馬場看台與馬匹亮相圈，以及香港大學本部大樓。"
                ),
                Line(
                    english: "Four more landmarks stand in 3D: Ninnaji in Kyoto and Kohfukuji in Nara, each with its five-storey pagoda, the Memorial Hall of Founding of Yilan Administration, and Hong Kong's Western Market.",
                    chinese: "地圖新增四座 3D 地標：京都仁和寺與奈良興福寺的佛殿和五重塔、宜蘭設治紀念館，以及香港上環的西港城。"
                ),
                Line(
                    english: "Shimabara Castle in Nagasaki and Koxinga's Shrine in Tainan now stand on the map as full 3D models, the shrine with its halls, gates and garden.",
                    chinese: "長崎島原城與臺南延平郡王祠都有完整的 3D 模型了，延平郡王祠連殿堂、山門與庭園都看得到。"
                ),
                Line(
                    english: "Four old places stand in 3D: Hong Kong's Liu Man Shek Tong Ancestral Hall, the Old District Office North in Tai Po and the Sam Tung Uk Museum, and the Taipei Confucius Temple.",
                    chinese: "地圖新增四座古蹟的 3D 模型：香港廖萬石堂、大埔舊北區理民府、荃灣三棟屋博物館，以及臺北市孔廟。"
                ),
            ],
            fixes: [
                Line(
                    english: "Hong Kong's Airport Express and Tung Chung Line no longer weave across each other, and on the Kansai map Haruka passes over the JR Kyoto Line and the Hankyu Kyoto Line under it, as they really do.",
                    chinese: "香港機場快綫與東涌綫不再畫得互相穿插；京阪神的「遙」照真實從 JR 京都線上方、阪急京都線從下方通過。"
                ),
                Line(
                    english: "On the Taipei Circular Line between Zhonghe, Qiaohe and Zhongyuan, the two tracks now run on upper and lower decks instead of passing through each other.",
                    chinese: "新北環狀線中和到中原段改回真實的上下雙層高架，雙向列車各走一層，不再同高互穿。"
                ),
                Line(
                    english: "On the Hong Kong map, trains of a newly bought Tung Chung Line now open their doors on the correct side at Olympic, onto platforms between the two tracks.",
                    chinese: "香港地圖新收購的東涌綫，奧運站的月台改在兩條軌道之間，列車會開對邊的車門。"
                ),
                Line(
                    english: "On the 3D maps of Taichung and Kaohsiung, old buildings and shop signs no longer cut through the new landmarks.",
                    chinese: "臺中與高雄的 3D 地圖上，舊街區的建物和招牌不再穿進新地標裡。"
                ),
                Line(
                    english: "After you lay or remove track on uneven ground, cars and people on the streets nearby now stay on the road instead of floating above it or sinking into it.",
                    chinese: "在高低起伏的地方鋪設或拆除軌道後，附近街上的車輛和行人會走在路面上，不再浮空或陷進地裡。"
                ),
            ]
        ),
        // 187 (0.8.0 Long-Line OOM Fix, Consistent Auto Line Colours, 3D FPS Toggle, THSR 700T Cab Front & Barriers, Station Crowds/Gaps, New Year Finale, 28 Five-Region Landmarks & Android Challenges/Shops): decisions 2386, 2394-2396, 2399, 2404, 2407, 2412, 2419-2421, 2424, 2438, 2440-2442, 2444-2445, 2452-2454.
        Entry(
            id: "2026-12-30-187",
            items: [
                Line(
                    english: "Six landmarks in Kyushu and Kyoto now stand as full 3D models: the Kyushu Railway History Museum, Kushida Shrine, Kitsuki Castle, Ginkaku-ji, Heian Shrine and the Nanzen-ji aqueduct.",
                    chinese: "九州鐵道紀念館、櫛田神社、杵築城、京都銀閣寺、平安神宮與南禪寺水路閣，都有完整的 3D 模型了。"
                ),
                Line(
                    english: "Wenxin Zhongqing and Fengle Park on the Taichung Metro have their own 3D models, and the Lin Family Garden, the Anping Tree House, the Pingtung Academy and the Taoyuan Martyrs' Shrine now stand on the map.",
                    chinese: "臺中捷運文心中清、豐樂公園兩站換上專屬 3D 模型，地圖上也多了林本源園邸、安平樹屋、屏東書院與桃園忠烈祠。"
                ),
                Line(
                    english: "The 3D map gains Hong Kong's Blue House, Heritage Museum and Cross Bay Link, Japan's Kasugataisha Shrine, Kimiidera Temple and Miyazaki Shrine, and Rovaniemi's city library.",
                    chinese: "3D 地圖新增香港灣仔藍屋、文化博物館與將軍澳跨灣大橋，日本春日大社、紀三井寺、宮崎神宮，以及羅瓦涅米市立圖書館。"
                ),
                Line(
                    english: "Tanzi Station on Taiwan Railway's Taichung line has its own 3D model with a twin-arched roof, and Taitung Railway Art Village is on the map with its old platforms, turntable and engine shed.",
                    chinese: "臺鐵潭子站換上雙拱屋頂的專屬 3D 高架站體，臺東鐵道藝術村也放上地圖，看得到舊月台、轉車盤和車庫。"
                ),
                Line(
                    english: "The 3D map gains Nara's Yakushiji Temple and Toshodaiji Temple, Kaohsiung's Sanfong Temple and Hong Kong's Kom Tong Hall, and a finer Lappia Hall in Rovaniemi.",
                    chinese: "3D 地圖新增奈良藥師寺與唐招提寺、高雄三鳳宮、香港甘棠第，羅瓦涅米的拉普蘭廳也換上更細緻的模型。"
                ),
                Line(
                    english: "Christmas trees now stand on the 3D map by Osaka's Umeda Sky Building, in front of Kyoto Station and in Fukuoka's Tenjin Central Park, through January 6.",
                    chinese: "大阪梅田藍天大廈、京都車站前和福岡天神中央公園，在 3D 地圖上立起耶誕樹，展到 1 月 6 日。"
                ),
                Line(
                    english: "At midnight on New Year's Eve the 3D map's fireworks fall silent for ten seconds, then burst into a one-minute finale. You can now see them from 12 km away.",
                    chinese: "跨年零點前，3D 地圖的煙火會先靜場 10 秒，再連放一分鐘壓軸；12 公里外也看得到。"
                ),
                Line(
                    english: "Three heritage landmarks are now full 3D models on the map: Shofukuji Temple in Fukuoka, Flagstaff House in Hong Kong, and Lukang Tianhou Temple in Changhua.",
                    chinese: "地圖新增三座古蹟的 3D 模型：福岡聖福寺、香港旗桿屋（茶具文物館）與彰化鹿港天后宮。"
                ),
                Line(
                    english: "Passengers now wait on the platforms of 22 stations with their own 3D models, such as Taichung, HSR Zuoying and Maibara.",
                    chinese: "臺中、高鐵左營、米原等 22 座有專屬 3D 模型的車站，月台上現在有旅客候車。"
                ),
                Line(
                    english: "On the 3D map, Taiwan High Speed Rail's elevated stations now have sound barriers between the through tracks and the platform tracks.",
                    chinese: "3D 地圖的台灣高鐵高架車站，直通股道和月台股道之間多了一道隔音牆。"
                ),
            ],
            fixes: [
                Line(
                    english: "On the Kansai map, the Kansai Airport Line you buy now uses the Hanwa Line's platforms at Hineno, and the Nankai Airport Line uses the Nankai Main Line's at Izumisano.",
                    chinese: "京阪神地圖新買的關西機場線在日根野改用阪和線的月台，南海空港線在泉佐野改用南海本線的月台，不再各蓋一座。"
                ),
                Line(
                    english: "Where one line passes over another, the piers of the upper line no longer stand on the tracks below.",
                    chinese: "兩條路線上下交叉的地方，上層的橋墩不再立在下層的軌道上。"
                ),
                Line(
                    english: "Cab announcements now keep playing after your train turns back and starts another trip.",
                    chinese: "跟車時，列車折返再出發後，車內廣播會繼續照常播報。"
                ),
                Line(
                    english: "At night on the 3D map, platform lights now fall on the platform itself, not on the street under an elevated station.",
                    chinese: "3D 地圖夜裡的月台燈會照在月台上，不再照到高架車站底下的街道。"
                ),
                Line(
                    english: "Snow on Rovaniemi's 3D map is brighter at night, no longer as dark as bare ground.",
                    chinese: "羅瓦涅米的 3D 地圖，夜裡的雪地變亮了，不再和沒有雪的地面一樣暗。"
                ),
                Line(
                    english: "When buildings on the 3D map turn see-through so you can see your train, their shopfronts now do too.",
                    chinese: "3D 地圖的建築變透明、讓你看見列車時，一樓店面也會一起變透明。"
                ),
                Line(
                    english: "Following a train from outside, the camera now stays above hills and water, and under the road on the Kansai Airport bridge. On curves, the view from the cab and the windows tilts gently.",
                    chinese: "從車外跟著列車看時，鏡頭不會再穿進山坡和水面，過關西機場連絡橋會走在公路下方。過彎時，駕駛室和車窗的視野會微微傾斜。"
                ),
                Line(
                    english: "At Tanzi, Taichung, Miaoli High Speed Rail and other elevated stations in Taiwan, tracks you have not bought are now level and no longer cut through platforms and roofs.",
                    chinese: "台灣的潭子、台中、高鐵苗栗等高架站，沒買線時站內的軌道也是平的，不會再切掉月台和屋頂。"
                ),
                Line(
                    english: "Trains at a few stations with their own 3D models, such as Taitung and HSR Changhua, now open their doors on the platform side.",
                    chinese: "臺東、高鐵彰化等幾座專屬 3D 車站，列車現在會開靠月台那一側的車門。"
                ),
                Line(
                    english: "At many stations with their own 3D models, such as Osaka, Kokura and HSR Changhua, platforms now reach the trains, and people wait on more of them.",
                    chinese: "大阪、小倉、高鐵彰化等許多專屬 3D 車站，月台現在貼近列車，也有更多月台有人候車。"
                ),
                Line(
                    english: "On High Speed Rail viaducts, station crossovers and sidings now sit on the same pale concrete as the main tracks, with no dark blocks.",
                    chinese: "高鐵高架站的渡線與側線，現在和正線一樣是淺色混凝土道床，不再冒出深灰方塊。"
                ),
                Line(
                    english: "Ferries at Gushan and Cijin in Kaohsiung now berth right at the front of each terminal's boarding pier.",
                    chinese: "高雄鼓山與旗津的渡輪，現在會正對輪渡站的登船碼頭靠泊，不再停到旁邊。"
                ),
                Line(
                    english: "Each line now keeps one colour on every map, list, train and bus, a new line shows its colour before it opens, and the 3D frame rate hides when switched off.",
                    chinese: "路線的自動顏色在地圖、清單、列車和公車上都一樣，不再亂跳；開線前就看得到顏色。關掉幀率後，3D 地圖不再顯示。"
                ),
                Line(
                    english: "From above, the Taiwan High Speed Rail 700T's windscreen, black mask and headlights now stand out clearly on the 3D map.",
                    chinese: "3D 地圖上的高鐵 700T 車頭層次更清楚，從上方看也分得出前擋玻璃、黑色面罩與頭燈。"
                ),
                Line(
                    english: "Buying a long real line no longer freezes the 3D map or closes the app.",
                    chinese: "在 3D 地圖收購很長的真實路線，不會再卡住或閃退。"
                ),
            ]
        ),
        // 186 (0.8.0 Banked Curves, Train LED Boards, Horizon Ridges, 12 km Skyline, Red-Light Queues, Schematic Postcard, HSR & Taichung/Taitung/Kansai 2.0): banked curves & leaning trains (2344/2349); red-light queues & Taiwan scooter box (2345/2351); schematic/geographic network postcard (2350/2353/2413); 12 km skyline landmarks (2357); horizon mountain ridges (2363/2365); Taichung City Hall station/hall/council (2366); train LED destination boards (2368/2375/2376/2387); Taroko 2.0 (2370); HSR Changhua/Yunlin/Chiayi (2377); Taitung & Kaohsiung Central Park Exit 1 (2385); Taichung airport/Wufeng/Gaomei/malls & HK Central Plaza (2390); Koyasan Kongobuji & Ishiyamadera (2400); Photo Mode copy (2391); 10x short announcements (2393); THSR demo & evening queue (2354); fixes (2348/2361/2364 stutter/memory, 2352 floating bars, 2360/2378 HK Mid-Levels, 2371/2380 Android world-pos, 2379 demo TRA track, 2383 manual-drive stop cue, 2384/2392 viaduct/bridge piers, 2388 retire fake shops, 2389 noise walls).
        Entry(
            id: "2026-12-29-186",
            items: [
                Line(
                    english: "The Taiwan High Speed Rail demo is now the same line as the one you can buy, with the same stations, real depots and real day of trains.",
                    chinese: "台灣高鐵示範改成和收購的高鐵同一條：車站、真實機廠和一天的班次都一樣。"
                ),
                Line(
                    english: "Curves on all five maps are banked like the real track, and trains lean into them.",
                    chinese: "五張地圖的彎道都照真實軌道做出超高，列車過彎會跟著傾斜。"
                ),
                Line(
                    english: "On 3D streets, cars queue at red lights, and in Taiwan scooters wait in their own box at the front.",
                    chinese: "3D 街道上，車子會在紅燈前排隊；在台灣，機車停在前面的機慢車停等區。"
                ),
                Line(
                    english: "Your network's postcard can show all lines as an official-style map with eight directions, or as they lie on the ground.",
                    chinese: "路網明信片可以切換成八方位的官方路線圖，或照實際地理位置的路線圖。"
                ),
                Line(
                    english: "The tallest landmarks stay on the skyline up to 12 km away.",
                    chinese: "最高的地標在 12 公里外也看得到天際線上的剪影。"
                ),
                Line(
                    english: "Real mountain ridges now ring the 3D map's horizon, fading into the haze as they get farther away.",
                    chinese: "3D 地圖四周的地平線換上真實的遠山，越遠越淡，融進霧裡。"
                ),
                Line(
                    english: "The Taichung Metro's Taichung City Hall station has its own 3D model, wave-shaped shells and all, and the City Hall and City Council stand beside it.",
                    chinese: "臺中捷運市政府站換上波浪外殼的專屬 3D 模型，旁邊新增臺中市政大樓與臺中市議會兩座地標。"
                ),
                Line(
                    english: "Trains now light up their destination on LED boards.",
                    chinese: "列車會亮起 LED 目的地燈箱了。"
                ),
                Line(
                    english: "Taiwan's Taroko tilting train has a more lifelike 3D shape: a longer nose, fuller shoulders, and upper headlamps at the real train's height.",
                    chinese: "台鐵太魯閣號的 3D 外形更像實車了：車鼻更修長、車肩更飽滿，高位頭燈也回到實車的高度。"
                ),
                Line(
                    english: "Changhua, Yunlin and Chiayi on the Taiwan High Speed Rail have lifelike new 3D stations, and on a newly bought line trains stop right beside Changhua's platforms.",
                    chinese: "高鐵彰化、雲林、嘉義三站換上更像實景的 3D 車站；新買的高鐵，列車會停在彰化站的月台旁。"
                ),
                Line(
                    english: "Taitung Station has a new 3D model with its wave-shaped roof, and Exit 1 of the Kaohsiung Metro's Central Park station now stands as its great steel wing.",
                    chinese: "臺鐵臺東站換上波浪屋頂的新 3D 站房，高雄捷運中央公園站 1 號出口也換成大片飛翼鋼棚。"
                ),
                Line(
                    english: "Taichung adds its airport's international terminal, the Lin family mansion at Wufeng, the Gaomei Wetlands and two shopping centres in 3D, and Hong Kong's Central Plaza has a finer model.",
                    chinese: "臺中新增國際機場航廈、霧峰林家、高美濕地與兩座商場的 3D 模型，香港中環廣場也換上更細緻的外形。"
                ),
                Line(
                    english: "In Photo Mode, Cutaway is now called Interior, and Clay Overview is now Model View.",
                    chinese: "拍照模式的「掀頂剖視」改名為「透視」，「白模俯瞰」改名為「模型視角」。"
                ),
                Line(
                    english: "At 10× speed, on-board announcements switch to one short line per station, so they no longer cut each other off.",
                    chinese: "10 倍速時，車內廣播改成每站一句短報，不再互相打斷。"
                ),
                Line(
                    english: "Two temples join the Kansai 3D map: Kongobuji on Koyasan, and Ishiyamadera in Otsu with its main hall out over the slope on tall posts.",
                    chinese: "關西地圖新增高野山金剛峯寺與大津石山寺的 3D 模型，石山寺本堂用高柱架在山坡上。"
                ),
            ],
            fixes: [
                Line(
                    english: "Evening Taiwan High Speed Rail trains no longer queue outside Nangang. If you already own the line, update its timetable from the line's panel.",
                    chinese: "台灣高鐵晚上不再塞在南港站外。已經買下這條線的話，在路線面板按「更新至最新時刻表」就會換上。"
                ),
                Line(
                    english: "The 3D map stutters less and uses less memory.",
                    chinese: "3D 地圖更少卡頓，也更省記憶體。"
                ),
                Line(
                    english: "The floating red and blue bars above train fronts are gone, so the noses show their real shape.",
                    chinese: "列車車頭上方漂浮的紅藍條拿掉了，車頭回到原本的曲面外形。"
                ),
                Line(
                    english: "Hong Kong's Mid-Levels roads no longer sink under buildings or leave gaps between upper and lower roads.",
                    chinese: "香港半山的道路不再被建物蓋住，上下兩層道路之間也不再露出空隙。"
                ),
                Line(
                    english: "In the demo city, Taiwan Railway's second track is laid on the same side as the real one.",
                    chinese: "示範城市的臺鐵複線，第二股改鋪在真實第二股的那一側。"
                ),
                Line(
                    english: "Driving by hand in snow or downhill, the Stop ahead cue now comes early enough to stop. A slow frame rate no longer moves where the train stops.",
                    chinese: "手動駕駛在雪地或下坡時，「前方停車」提示會提早出現，來得及煞停。畫面卡頓也不再影響停車位置。"
                ),
                Line(
                    english: "Tall noise walls now line viaducts only beside dense housing, schools and hospitals, so country viaducts look out over open fields.",
                    chinese: "高架只在密集住宅、學校與醫院旁築高隔音牆，郊區高架恢復開闊的窗外風景。"
                ),
            ]
        ),
        // 185 (0.8.0 Railway Passport, Photo Grid, EMU800/EMU900/Edm 2.0, Kansai Airport Bridge, Regional Streets & 28 Landmarks): railway passport & stamps (2318/2322/2329/2339); photo guide, lenses & grid (2315/2322/2333); trains EMU800 (2337), EMU900 (2319), Puyuma (2301), Taroko (2306), Finland intercity (2310) & Edm sleeper (2347); Kansai Airport bridge (2305); Daqing/Songzhu/Beitun (2308/2312/2298); landmarks (2299/2300/2309/2317/2321/2324/2328/2332/2340); regional streets, lights & traffic (2313/2326/2330/2336); cars & Transit (2303); Kansai sights (2304); fixes (2303 sideways overlap, 2302/2311 memory & smoother frames, 2316/2327 Taichung far view).
        Entry(
            id: "2026-12-28-185",
            items: [
                Line(
                    english: "The station passport has a railway passport page: 15 city stamps, each with its own emblem, and 49 landmark postcards. Tap one to see what is left to do.",
                    chinese: "車站護照新增「鐵道護照」：15 枚各有圖騰的城市印章與 49 張地標明信片，點開就看得到還差什麼。"
                ),
                Line(
                    english: "Photo Mode shows how to frame each postcard, sets the lens and exposure in one tap, and adds 14, 135 and 200 mm lenses, ±2 EV and a thirds grid.",
                    chinese: "拍照模式會提示取景、一鍵套用焦距與曝光，新增 14、135、200 mm、正負 2 級曝光與九宮格構圖線。"
                ),
                Line(
                    english: "New 3D models for Taiwan's EMU800 and EMU900 commuter trains, the Puyuma and Taroko, and Finland's double-deck intercity, with doors that open at stations.",
                    chinese: "台鐵 EMU800、EMU900 區間車、普悠瑪號、太魯閣號與芬蘭雙層城際列車換上新 3D 模型，到站會開門。"
                ),
                Line(
                    english: "Finland's night trains have a new 3D model of the double-deck sleeping car, with recessed windows lit on both decks at night and doors that open at stations.",
                    chinese: "芬蘭夜車的雙層臥鋪車換上新的 3D 模型：車窗有深度，夜裡上下兩層的窗都亮，到站時車門會往外推再滑開。"
                ),
                Line(
                    english: "JR and Nankai trains to Kansai Airport now share one pair of tracks over the sea bridge, whichever line you buy first.",
                    chinese: "往關西機場的 JR 與南海列車，在海上的聯絡橋共用同一對軌道，先買哪一家都可以。"
                ),
                Line(
                    english: "Taichung's Daqing and Songzhu stations have their own 3D models, joined by covered bridges, and so does Beitun Main Station.",
                    chinese: "臺中大慶、松竹的臺鐵站與捷運站有專屬 3D 模型並以空橋相連，北屯總站也有專屬模型。"
                ),
                Line(
                    english: "Three new landmarks on Taiwan's 3D map: the National Museum of Natural Science and the 921 Earthquake Museum in Taichung, and the white Tropic of Cancer marker at Ruisui in Hualien.",
                    chinese: "台灣 3D 地圖新增三座地標：台中的國立自然科學博物館與霧峰的九二一地震教育園區，以及花蓮瑞穗的北回歸線標誌。"
                ),
                Line(
                    english: "New Taiwan landmarks: Yingge Ceramics Museum, Tamsui's Lover's Bridge, Gongtian Temple, the Nanke archaeology museum, Houtong's coal plant, Qingxiu Temple, Heping Power Plant and Taichung's conservatory.",
                    chinese: "台灣新增鶯歌陶瓷博物館、淡水情人橋、白沙屯拱天宮、南科考古館、猴硐整煤廠、吉安慶修院、和平電廠與臺中植物園溫室。"
                ),
                Line(
                    english: "Kansai adds Nijo Castle, Otori Taisha, the Kyoto Railway Museum, the Torikai Shinkansen depot, Sojiji, Nagai stadium, the Hyogo art museum and a brewery in Suita.",
                    chinese: "關西新增二條城、大鳥大社、京都鐵道博物館、鳥飼新幹線基地、總持寺、長居競技場、兵庫縣立美術館與吹田啤酒廠。"
                ),
                Line(
                    english: "Kyushu adds Usuki Castle, the Shin-Aso Bridge, the Mizuki earthwork and Tsuno Shrine; Hong Kong adds Fung Ying Seen Koon, Nina Tower, Tsang Tai Uk, the Kwai Tsing terminals and Kat Hing Wai.",
                    chinese: "九州新增臼杵城跡、新阿蘇大橋、水城跡、都農神社；香港新增蓬瀛仙館、如心廣場、曾大屋、葵青貨櫃碼頭與吉慶圍。"
                ),
                Line(
                    english: "Rovaniemi's church and the Lumberjack's Candle Bridge have new 3D models.",
                    chinese: "羅瓦涅米教堂與伐木工燭火橋換上新的 3D 模型。"
                ),
                Line(
                    english: "Streets follow each region's lanes, vehicles and street-light colour, with trucks and Japanese and Finnish taxis; rainy roads reflect the lights.",
                    chinese: "街道照各地區的車道、車種與路燈顏色，多了大貨車與日本、芬蘭計程車，雨夜路面映出路燈。"
                ),
                Line(
                    english: "Settings add four Street Traffic levels for the 3D map, and elevated roads have expansion joints every three or four spans.",
                    chinese: "設定新增 3D 地圖的「道路車流」四檔，高架道路每 3 到 4 跨有一道伸縮縫。"
                ),
                Line(
                    english: "Change how many cars a line's trains have right on its page, with the cost and capacity shown first. Buses, cable cars and ferries are together under Transit, on the 3D map too, which now has the ★ for sights.",
                    chinese: "路線頁可直接加減車廂，先看費用與運能；公車、纜車、渡輪都在「接駁」，3D 地圖也一點就到，上方還多了觀光景點的 ★。"
                ),
                Line(
                    english: "Kansai has 75 sights to serve, from Osaka Castle to Kiyomizu-dera and Nara. The station passport and its local food are easier to find in Achievements and Goals.",
                    chinese: "京阪神新增 75 個觀光景點，大阪城、清水寺、東大寺都在。「車站護照與街區美食」也能從成就與目標直接看到。"
                ),
            ],
            fixes: [
                Line(
                    english: "On a sideways 3D map, the buttons, the photo row and building hints no longer cover each other.",
                    chinese: "3D 地圖橫放時，按鈕、拍照列與建造提示不再互相蓋住。"
                ),
                Line(
                    english: "The 3D map uses less memory, lowers its resolution slightly before dropping frames, and draws distant Taichung more lightly.",
                    chinese: "3D 地圖更省記憶體，吃緊時先稍降解析度不先掉格，臺中遠景也畫得更輕。"
                ),
            ]
        ),
        // 184 (0.8.0 Five-Region Natural Cab Voices, Dense HSR Noise Barriers, Smooth 2.0 Fleet & Landmarks): five-region cab voices & 138 Kansai private-rail stations (2297); HSR Taoyuan/A18 (2248), Miaoli (2290), Tainan/Shalun (2273), Taichung (2293), Wuri pair (2295), real HSR heights (2254), dense-area noise barriers (2283); landmarks Wenwu Temple (2282), Changhua Roundhouse (2252), Huashan/NTMOFA/Intercontinental (2296), Yehliu/Miramar/Ci'en/Lalu (2294), Gushan/Cijin & Huis Ten Bosch (2280), Nobeoka (2224), Tian Tan Buddha (2262), Che Kung Temple (2270), Central Wheel (2274), Central towers (2253); trains EMU3000 (2286), 700T (2260), Kyushu 800 (2269) & N700 (2276), MTR Airport/Tung Chung (2292), East Rail/Urban fronts (2277/2279), 500 roof (2272), smooth curves & nose AO (2268/2281/2285); night lighting (2242), shore foam & horizon (2259), elevated roads (2256), window seat (2258), world rules & contracts (2257), passport districts (2261); fixes (2255, crash-stack, 2266, 2271, 2275, 2288).
        Entry(
            id: "2026-12-27-184",
            items: [
                Line(
                    english: "Cabin announcements across all five maps have new natural voices, plus 138 newly voiced Kansai private-rail stations.",
                    chinese: "全五區車內廣播全面換上全新自然語音，並補齊關西私鐵 138 座車站日英雙語站名播報。"
                ),
                Line(
                    english: "Taiwan's 3D map has new models for HSR Taoyuan & A18, Miaoli, Tainan & Shalun, Taichung Station, and both Wuri stations.",
                    chinese: "台灣高鐵桃園與機捷 A18、苗栗、臺南與沙崙、臺鐵臺中與烏日雙站均換上專屬 3D 模型。"
                ),
                Line(
                    english: "New and rebuilt Taiwan 3D landmarks: Wenwu Temple, Changhua Roundhouse, Huashan 1914, NTMOFA, Taichung Baseball Stadium and more.",
                    chinese: "台灣 3D 地圖新增與重塑文武廟、彰化扇形車庫、華山 1914、國美館、臺中洲際棒球場、野柳與美麗華等。"
                ),
                Line(
                    english: "New 3D train models: Taiwan EMU3000 & 700T, Kyushu 800 & N700 series, and Hong Kong Airport Express & Tung Chung trains.",
                    chinese: "台鐵 EMU3000、高鐵 700T、九州新幹線 800 與 N700 系及港鐵機場快綫與東涌綫換上全新 3D 列車。"
                ),
                Line(
                    english: "Streamlined train noses and roofs are now smooth curves without dark ripples, and colour bands blend cleanly.",
                    chinese: "3D 列車車鼻與車頂改為平順曲面，流線車鼻不再出現深色波浪斑，跨色帶接縫也更滑順。"
                ),
                Line(
                    english: "Hong Kong's 3D map rebuilds Tian Tan Buddha & Po Lin Monastery, Che Kung Temple, the Central Wheel and three Central towers.",
                    chinese: "香港 3D 地圖重塑天壇大佛與寶蓮禪寺、車公廟全園區、中環摩天輪，以及國金二期、中環中心與中銀大廈。"
                ),
                Line(
                    english: "Japan's 3D map adds Nobeoka Station in Miyazaki and Huis Ten Bosch in Sasebo, plus Gushan & Cijin ferry piers in Kaohsiung.",
                    chinese: "日本地圖新增宮崎延岡站與佐世保豪斯登堡，高雄新增鼓山與旗津輪渡站 3D 模型。"
                ),
                Line(
                    english: "High-speed lines now place tall noise barriers only beside dense housing, schools and hospitals, keeping countryside views open.",
                    chinese: "高鐵與新幹線只在密集住宅區、學校與醫院旁設 2.4 公尺隔音牆，其餘路段改矮護欄可賞景。"
                ),
                Line(
                    english: "Elevated high-speed stations stand at their real height, and elevated roads now cross cleanly over low railway viaducts.",
                    chinese: "台灣高架高鐵站改為真實高度（臺中最高），高架道路跨過較低鐵路高架且不再中途落地。"
                ),
                Line(
                    english: "Landmarks light up at night on 3D maps, with shallow shore water, wave foam and warm dawn-and-dusk horizon glow.",
                    chinese: "3D 地圖新增地標夜間亮燈、近岸淺青綠水色與浪沫，以及晨昏朝太陽一側的地平線暖光。"
                ),
                Line(
                    english: "Riding in 3D window view, pick your car and window seat with sea-side and sunset-side indicators.",
                    chinese: "3D 車窗視角可自由挑選車廂與靠窗座位，並直接標出靠海側與夕陽側。"
                ),
                Line(
                    english: "Choose money rules in new games or settings, take government contracts for subsidies, and send express cargo from freight yards.",
                    chinese: "新遊戲與設定可選收支規則；開啟深度經營後可接政府合約領補助，貨運場支援快遞運送。"
                ),
                Line(
                    english: "The station stamp passport adds a Districts page showing local food along each line and your badge progress.",
                    chinese: "車站紀念章護照新增「街區美食」頁，可查看沿線街區在地美食與每條路線的徽章進度。"
                ),
            ],
            fixes: [
                Line(
                    english: "Traffic lights and pedestrian signals on the 3D map no longer stand in rivers or on empty ground under bridges and viaducts.",
                    chinese: "修正 3D 地圖跨河大橋水面與高架橋下空地誤冒紅綠燈與行人號誌的問題。"
                ),
                Line(
                    english: "Opening a saved game directly into the 3D map no longer crashes, and 3D map rebuilds use less working memory.",
                    chinese: "修正開啟存檔進 3D 地圖時可能閃退的問題，並降低 3D 地圖開啟與重建的工作記憶體。"
                ),
                Line(
                    english: "On the 3D map, roads up close no longer dip and jump over uneven ground, and hillside roads climb more smoothly.",
                    chinese: "3D 地圖近看馬路不再忽高忽低，山坡路段起伏也更平順自然。"
                ),
                Line(
                    english: "High-speed trains now appear on the 3D map around more stations and long straight stretches even before you buy the line.",
                    chinese: "修正還沒買高鐵時，3D 地圖部分車站與長直線路段看不到高速列車的問題。"
                ),
                Line(
                    english: "Updating every overseas map in one day now succeeds without false copy-limit errors.",
                    chinese: "修正一天內更新完所有海外地圖時，等待隔天限額卻誤報「下載資料無法使用」的問題。"
                ),
            ]
        ),
        // 182 (0.8.0 Blueprint, Trip Challenge, Opening Festival & 5-Region 2.0 Fleet/Landmark Wave): Blueprint mode (1917), Trip Challenge (1915), Network Timelapse (1916), Opening Festival 1/7-1/31 (2173); Japan smooth-nose 2.0 trains (500 series 2169, 281 Haruka 2240, Nankai Rapi:t 2190, Kintetsu Hinotori 2228, JR Kyushu 787 2206 & 885 2154); Metro sliding-door 2.0 trains (Taipei C381 2245, MTR Q-Train 2239, MTR East Rail R-Train 2251); Taiwan 2.0 stations & landmarks (Taichung HSR complex 2244, Zuoying HSR 2235, Yilan Station 2222, Fo Guang Shan 2211, Chihkan Tower 2189, Dragon & Tiger Pagodas 2198); Hong Kong 2.0 (Wong Tai Sin 2243, Chi Lin Nunnery & Coastal Defence 2247, Cultural Centre 2231, Clock Tower 2220, Tsui Sing Lau 2130); Kyushu 2.0 (Hakata 2179, Yufuin 2226, Sendai 2225, Izumi 2234, Fukuoka Dome & Oka Castle 2247, Nakatsu Castle 2160, Isahaya Meganebashi 2158); Kansai 2.0 (Horyuji 2155, Saidaiji 2233, Kansai Airport Sky Gate Bridge 2236); Rovaniemi 2.0 (Santa Claus Village 2147, Ounaskoski Bridge 2162, Kemijärvi Station 2247); fixes (2167, 2168, 2183, 2205, 2237, berth-behind-ending-train, overview-first-pack, overview-map-parts).
        Entry(
            id: "2026-12-26-182",
            items: [
                Line(
                    english: "Blueprint mode lets you sketch tracks, stations and lines on the 2D map, check budget and warnings, and build all at once.",
                    chinese: "2D 地圖新增藍圖模式：先畫軌道、車站與路線、看預算與提醒，再一次全部興建。"
                ),
                Line(
                    english: "Trip Challenge: drive several stops in a row in 3D and earn an S to C grade for the whole run.",
                    chinese: "新增 3D 連跑挑戰：連續手動開好幾站，完成整趟拿下 S 到 C 評級。"
                ),
                Line(
                    english: "Opening Festival runs 7 to 31 January: finish three missions for badges, fireworks and a navy-and-gold livery.",
                    chinese: "1/7 到 1/31 舉辦開業紀念祭：完成三項任務，拿徽章、放煙火並解鎖深藍金腰帶塗裝。"
                ),
                Line(
                    english: "Network Timelapse plays back how your railway grew day by day with milestones and clearance overlays.",
                    chinese: "新增路網縮時回顧：按日期播放鐵道擴張歷程，附成長摘要卡與淨空檢視。"
                ),
                Line(
                    english: "New smooth-nose 3D trains in Japan: 500 series Shinkansen, JR West 281 Haruka, Nankai Rapi:t, Kintetsu Hinotori and JR Kyushu 787.",
                    chinese: "日本流線列車全面翻新：新幹線 500 系、281 系 HARUKA、南海 Rapi:t、近鐵火之鳥與九州 787 系。"
                ),
                Line(
                    english: "Metro fleets rebuilt with sliding doors: Taipei Metro C381, Hong Kong Urban Line Q-Train and East Rail Line R-Train.",
                    chinese: "捷運與港鐵滑門新車上線：台北捷運 C381、港鐵市區綫 Q-Train 與東鐵綫 R-Train（含頭等黃門）。"
                ),
                Line(
                    english: "Taiwan stations in 3D: Taichung HSR–TRA–MRT complex, Zuoying HSR–TRA complex, and Yilan Station with Diudiudang Forest.",
                    chinese: "台灣新車站：高鐵臺中三鐵共構、高鐵左營與新左營站，以及宜蘭車站與對街丟丟噹森林。"
                ),
                Line(
                    english: "Southern Taiwan landmarks rebuilt: Fo Guang Shan Buddha Museum with eight pagodas, Chihkan Tower garden and Dragon & Tiger Pagodas.",
                    chinese: "南台灣全園區翻新：高雄佛光山佛陀紀念館八塔、臺南赤崁樓全園與蓮池潭龍虎塔。"
                ),
                Line(
                    english: "Hong Kong 3D landmarks: Wong Tai Sin, Chi Lin Nunnery, Coastal Defence Museum, Cultural Centre, Clock Tower and Tsui Sing Lau.",
                    chinese: "香港 2.0 地標大集合：黃大仙祠、志蓮淨苑與南蓮園池、海防博物館、文化中心、尖沙咀鐘樓與屏山聚星樓。"
                ),
                Line(
                    english: "Kyushu stations and landmarks: Hakata, Yufuin, Sendai and Izumi Stations, plus Fukuoka Dome, Oka Castle, Nakatsu Castle and Meganebashi.",
                    chinese: "九州大補水：博多、由布院、川內、出水四座車站，加上福岡巨蛋、岡城跡、中津城與諫早眼鏡橋。"
                ),
                Line(
                    english: "Kansai additions: Horyuji's western precinct, Saidaiji Temple in Nara, and the double-deck Kansai Airport Sky Gate Bridge.",
                    chinese: "京阪神新增奈良法隆寺西院伽藍、西大寺全園區，以及公路在上鐵路在下的關西機場聯絡橋。"
                ),
                Line(
                    english: "Rovaniemi on the 3D map: rebuilt Santa Claus Village with the Arctic Circle line, double-deck Ounaskoski Bridge and Kemijärvi Station.",
                    chinese: "羅瓦涅米三連發：聖誕老人村與北極圈白線全翻新、歐納斯公鐵雙層橋與終點凱米耶爾維車站。"
                ),
            ],
            fixes: [
                Line(
                    english: "Edge stations on overseas maps draw full ridership, and moving a line to another platform updates transfer routes right away.",
                    chinese: "海外地圖邊緣車站不再少客；調整路線停靠月台後，旅客立刻依新轉乘時間重選路徑。"
                ),
                Line(
                    english: "Copying a line keeps its code and dwell time; late trains obey curve limits after holds, and load charts show riders with network routing off.",
                    chinese: "複製路線會保留代碼與停站時間；誤點再開守彎道限速；關閉跨線路徑時載客圖正常顯示。"
                ),
                Line(
                    english: "Kyoto's Togetsukyo Bridge stands above the river again, and roads meet the decks of 3D landmark bridges cleanly.",
                    chinese: "京都渡月橋回到河面上不沉水，3D 地標橋兩端馬路也與橋面平順接齊。"
                ),
                Line(
                    english: "With block signals on, a train behind one ending its run now takes a free platform right away instead of waiting.",
                    chinese: "開閉塞號誌時，前車在月台收班，後車會立刻改進其他空月台不再乾等。"
                ),
                Line(
                    english: "Network overview opens on all of Kansai or Kyushu with richer offline coasts and roads, and uses Japanese place names in Japanese.",
                    chinese: "大阪或福岡開局的路網全覽直接涵蓋全區並補齊離線底圖；日文介面顯示日文地名。"
                ),
            ]
        ),
        // 181 (0.8.0 New Year & 5-Region Landmark Grand Slam): New Year fireworks 12/26-1/6 (2013); 3D compass (1997), sleigh responsiveness (2016), postcard Network Records (2011), offline Network Overview geography, Taiwan streetscape (2000), smoother long 3D ride adaptive quality (2001); Taiwan landmarks & stations: Kaohsiung Main Station cloud canopy (2003), Old Takao Station (2042), Formosa Boulevard always-on entrances (1998), Taipei 4 historic gates (1953/2010/2026/2033), National Taiwan Museum (1961), Taoyuan Main Library & Fort San Domingo (1974), Hsinchu City God & Dajia Jenn Lann (1958), Taichung Prefectural Hall (2004), Beigang Chaotian, Lugang Folk Arts, Tainan Great South Gate, National Stadium & Great Harbor Bridge (2002); Kansai Wave I 35+ landmarks & stations (Kiyomizu-dera, Fushimi Inari, Yasaka, Higashi Honganji, Sanjusangendo, Tofukuji, Byodoin, Iwashimizu, Umekoji Roundhouse, Todaiji, Heijo Suzakumon & Audience Hall, Shitennoji, Sumiyoshi, Osaka Central Public Hall, Kyocera Dome, Hanazono Rugby Stadium, Kishiwada, Kyoto Racecourse, Shimamoto Distillery, Rinku Gate Tower, Umeda/Hirakata/Kobe big wheels, Kobe/Maibara/Wakayamashi Stations, Hikone/Wakayama/Amagasaki Castles, Kobe Maritime Museum, Minatogawa/Ikuta/Nishinomiya Shrines); Kyushu/Yamaguchi: rebuilt Kumamoto Castle (2118) & Suizenji Garden (2122), Nagasaki Sofukuji & Suwa Shrine (1987), Tokuyama Station (2129); Hong Kong: Science Park Golden Egg (2146), Hong Kong Railway Museum (2133); Rovaniemi: Kemijärvi church & 1774 bell tower (2132); fixes: map-specific data-source credits (2065), Nankai Airport Line shared platform at Rinku Town.
        Entry(
            id: "2026-12-25-181",
            items: [
                Line(
                    english: "Fireworks light up the 3D night map over Taipei 101, Victoria Harbour, Kobe and other landmarks, 26 December to 6 January.",
                    chinese: "12/26 到 1/6，3D 夜景的台北 101、維多利亞港與神戶港等地標上空會放煙火，跨年夜最熱鬧。"
                ),
                Line(
                    english: "A 3D compass sits right on the map to snap back north; Santa's sleigh responds faster, and Postcards add Network Records.",
                    chinese: "3D 地圖常駐指北針一鍵回正北；聖誕雪橇更跟手並跟隨暫停倍速；明信片新增「路網之最」。"
                ),
                Line(
                    english: "Network Overview shows faint coasts, roads and town names offline; Taiwan streets gain real awnings, and long 3D follow runs smoother.",
                    chinese: "路網全覽離線顯示淡淡海岸、道路與地名；台灣街景換上彩色遮雨棚與淺磚外牆；3D 久跟車更順暢。"
                ),
                Line(
                    english: "Kaohsiung Main Station gains its planted cloud canopy, old Takao Station joins Hamasen, and Formosa Boulevard's four domes always stand.",
                    chinese: "高雄車站換上雲朵天棚與樹狀鋼柱、哈瑪星新增舊打狗驛，美麗島四座玻璃出入口未買線即見。"
                ),
                Line(
                    english: "New and rebuilt Northern Taiwan landmarks: Taipei's four city gates, National Taiwan Museum, Taoyuan Main Library, Fort San Domingo and Hsinchu City God Temple.",
                    chinese: "北台灣新地標：臺北府城四座古城門、國立臺灣博物館、桃園市立總圖、淡水紅毛城與新竹都城隍廟。"
                ),
                Line(
                    english: "More Taiwan landmarks: Taichung Prefectural Hall, Dajia and Beigang temples, Lugang Folk Arts, Tainan Great South Gate, National Stadium and Great Harbor Bridge.",
                    chinese: "中南台灣新地標：臺中州廳、大甲鎮瀾宮、北港朝天宮、鹿港民俗文物館、臺南大南門、世運主場館與大港橋。"
                ),
                Line(
                    english: "Kansai Kyoto landmarks: full Kiyomizu-dera, Fushimi Inari, Yasaka Shrine, Higashi Honganji, Sanjusangendo, Tofukuji, Byodoin, Iwashimizu and Umekoji Roundhouse.",
                    chinese: "京都 3D 大滿貫：清水寺、伏見稻荷、八坂神社、東本願寺、三十三間堂、東福寺、平等院、石清水與梅小路扇形車庫。"
                ),
                Line(
                    english: "Osaka and Nara landmarks: Todaiji, Heijo Suzakumon and Audience Hall, Shitennoji, Sumiyoshi Taisha, Central Public Hall and Kishiwada Castle.",
                    chinese: "大阪與奈良古蹟：東大寺大佛殿、平城宮朱雀門與大極殿、四天王寺、住吉大社、中央公會堂與岸和田城。"
                ),
                Line(
                    english: "More Kansai landmarks: Kyocera Dome, Hanazono Rugby Stadium, Kyoto Racecourse, Shimamoto Distillery, Rinku Gate Tower and three big wheels.",
                    chinese: "京阪神新亮點：京瓷巨蛋、花園橄欖球場、京都競馬場、島本紅磚蒸餾廠、臨空門塔與梅田／枚方／神戶三座摩天輪。"
                ),
                Line(
                    english: "Hyogo, Shiga and Wakayama landmarks: Kobe, Maibara and Wakayamashi Stations, Hikone, Wakayama and Amagasaki Castles, Kobe Maritime Museum and three shrines.",
                    chinese: "兵庫滋賀和歌山：神戶／米原／和歌山市站、彥根／和歌山／尼崎城、神戶海洋博物館、湊川／生田／西宮神社。"
                ),
                Line(
                    english: "Kyushu and Yamaguchi on the 3D map: rebuilt Kumamoto Castle and Suizenji Garden, Nagasaki's Sofukuji and Suwa Shrine, plus Tokuyama Station.",
                    chinese: "九州與山口：熊本城與水前寺成趣園全套翻新、長崎崇福寺與諏訪神社，以及山口德山站與站前圖書館。"
                ),
                Line(
                    english: "Hong Kong and Rovaniemi on the 3D map: Science Park's Golden Egg, Hong Kong Railway Museum, plus Kemijärvi's white church and 1774 bell tower.",
                    chinese: "香港與羅瓦涅米：白石角科學園「金蛋」會議廳、香港鐵路博物館，以及凱米耶爾維教堂與 1774 古鐘樓。"
                ),
            ],
            fixes: [
                Line(
                    english: "3D photos, network postcards and the map's corner now credit the data sources of the map you are playing.",
                    chinese: "3D 照片、路網明信片與地圖角落的資料來源，改成標示你正在玩的那張地圖。"
                ),
                Line(
                    english: "On the Kansai map, the Nankai Airport Line you buy now stands beside the JR line at Rinku Town, across one shared platform.",
                    chinese: "京阪神地圖新買的南海空港線，在臨空城和 JR 關西機場線緊鄰，共用一座月台。"
                ),
            ]
        ),
        // 180 (0.8.0 Christmas Eve Grand Slam): Santa sleigh drone & Christmas Day show + 3,000 m aircraft follow (1954); Rovaniemi 5 landmarks (1965); Hanshin Koshien Stadium (1963); 1x Speed Sense trilogy P1 (1966) + P2A acoustics (1968) + P2B visuals (1971); regional manual-drive lever direction (1964); regional level crossings & HK zero heavy-rail gates (1906, 1936, 1960), viaduct noise barriers & TW concrete poles (1937), regional platform screen doors (1959); light-rail station kit (1905) & Kaohsiung grass track (1908); 3D Cab jump & skyline tilt & minimap view cone (1913, 1918, 1947); Taiwan nationwide Wave B–F 40+ rebuilt/new landmarks (Taipei, Taichung Opera, Weiwuying, Tainan Confucius Temple & Judicial Museum, Kenting Eluanbi & Aquarium, Taipei Music Center, Fukuoka Tower); fixes for light-rail crossings (1901), landscape follow bar (1903), East/South single-track dispatch (1911), 3D horizon fade, continue loading overlay (1939), 3D game menu rebuilds (1920), UI dark contrast / VoiceOver / fleet status filter (1941–1952).
        Entry(
            id: "2026-12-24-180",
            items: [
                Line(
                    english: "Take the reins of Santa's sleigh over the 3D map until 6 January, and see his team fly low over the city all through Christmas Day.",
                    chinese: "1 月 6 日前可以在 3D 地圖上駕馭聖誕老人的雪橇；聖誕節整天，雪橇都會低空飛過城市。"
                ),
                Line(
                    english: "New on Rovaniemi's 3D map: Arktikum rebuilt on both sides of the highway, plus Pilke, the Aalto Center, Korundi and the Ounasvaara ski jumps.",
                    chinese: "羅瓦涅米 3D 地圖：Arktikum 重建、新增皮爾凱科學中心、阿爾托中心、科倫迪藝術之家與歐納斯山跳台。"
                ),
                Line(
                    english: "From the cab, speed now feels like speed: dynamic FOV, streaming sleepers, Rail-Level view, trackside posts, passing wind and railway acoustics.",
                    chinese: "駕駛室速度感全面升級：動態視野、貼軌視角、界標柱與邊緣氣流線，搭會車氣浪、軌縫與風噪聲學。"
                ),
                Line(
                    english: "Driving by hand, the lever now follows local convention: pull down for power in Taiwan, Japan and Hong Kong, push up in Finland, or pick in Settings.",
                    chinese: "手動駕駛主控桿依當地慣例：台日港下拉加速、芬蘭上推加速；也可在設定中自選方向。"
                ),
                Line(
                    english: "Tap Cab on any 3D train tag to hop in, drag two fingers up to look over the skyline, and see your view cone on the network overview.",
                    chinese: "點 3D 列車標籤就能坐進駕駛室，雙指上推平視城市天際線，路網全覽也顯示目前視野扇形。"
                ),
                Line(
                    english: "Level crossings, viaduct noise barriers, Taiwan concrete poles and platform screen doors now match each region, with no heavy-rail gates in Hong Kong.",
                    chinese: "平交道、高架隔音牆、臺灣水泥電桿與月台門全面在地寫實化，香港重鐵路口不再畫柵欄。"
                ),
                Line(
                    english: "Light rail stops on the 3D map have new low platforms, canopies and glass screens, and both tracks of Kaohsiung's light rail loop now run on grass.",
                    chinese: "輕軌車站換上低月台、雨棚與玻璃擋風屏；高雄輕軌環狀線內外圈都鋪上綠草皮軌道。"
                ),
                Line(
                    english: "Japan on the 3D map: Hanshin Koshien Stadium in Kansai with its brick walls, silver roof and floodlights, plus a new Fukuoka Tower.",
                    chinese: "日本 3D 地標：京阪神新增阪神甲子園球場（紅磚外牆、銀傘與四座照明塔），福岡塔也換上新模型。"
                ),
                Line(
                    english: "New Taipei 3D landmarks: Taipei Dome, Taipei Performing Arts Center, Taipei Music Center, Tao Zhu Yin Yuan, National Palace Museum and Taipei Arena.",
                    chinese: "台北 3D 新地標：臺北大巨蛋、北藝中心、臺北流行音樂中心、陶朱隱園、故宮博物院與臺北小巨蛋。"
                ),
                Line(
                    english: "Rebuilt Taipei classics: National Theater and Concert Hall, Sun Yat-sen Memorial Hall, Shin Kong Tower, Taipei Fine Arts Museum, Children's Park and nine historic temples.",
                    chinese: "台北經典翻新：兩廳院、國父紀念館、新光摩天大樓、北美館、兒童新樂園與龍山寺等九座廟宇教堂。"
                ),
                Line(
                    english: "New in Northern and Central Taiwan: National Taichung Theater, Shihsanhang Museum, Hsinchu East Gate, Lanyang Museum, Chung Tai Chan Monastery and Lugang Longshan Temple.",
                    chinese: "北中台灣地標：臺中國家歌劇院（含屋頂花園噴水池）、十三行、新竹迎曦門、蘭陽博物館、中台禪寺與鹿港龍山寺。"
                ),
                Line(
                    english: "New in Tainan and Chiayi: Confucius Temple, Judicial Museum, Chimei Museum, Anping Old Fort, Eternal Golden Castle, Tainan Art Museum 2, Hayashi Store and Palace Museum South.",
                    chinese: "雲嘉南地標：臺南孔子廟、司法博物館、奇美博物館、安平古堡、億載金城、南美館二館、林百貨與故宮南院。"
                ),
                Line(
                    english: "New in Kaohsiung and Kenting: Weiwuying, 85 Sky Tower, Cruise Terminal, Exhibition Center, Dream Mall, Arena, Main Library, Takow Consulate, Eluanbi Lighthouse and Aquarium.",
                    chinese: "高屏地標：衛武營、85 大樓、旅運中心、展覽館、夢時代、高雄巨蛋、總圖、打狗領事官邸、鵝鑾鼻燈塔與海生館。"
                ),
            ],
            fixes: [
                Line(
                    english: "Light rail and tram street crossings no longer have railway barriers and bells, only their road markings.",
                    chinese: "輕軌與路面電車的路口不再有火車平交道的柵欄與警鈴，只留路面標線。"
                ),
                Line(
                    english: "Following a train on a sideways phone, the top row is no longer cut off or shifting, places show clearly, and Taiwan High Speed Rail's badge reads HSR.",
                    chinese: "橫放手機跟車時頂列不再被裁切或跳動，目前位置更清楚，高鐵徽章統一顯示為 HSR。"
                ),
                Line(
                    english: "On Taiwan's North-Link, South-Link, Yilan and Taitung lines, fewer trains wait for a free platform far ahead, and fewer runs are cancelled or late.",
                    chinese: "臺鐵北迴線、南迴線、宜蘭線與臺東線的列車，比較少為了等終點月台而停著不走，停駛和誤點的班次也變少。"
                ),
                Line(
                    english: "Leaning the 3D map over from high up, the far edge of the land now fades into the sky instead of stopping at a hard line.",
                    chinese: "3D 地圖拉高後斜著看，遠方的地面會慢慢融入天空，不再有一條硬切的邊。"
                ),
                Line(
                    english: "Continuing a saved game no longer sometimes leaves the loading screen up over the map.",
                    chinese: "繼續上次的遊戲時，載入畫面不會再偶爾停在地圖上不消失。"
                ),
                Line(
                    english: "Following a departing plane in 3D, the camera now stays with it as it climbs away instead of stopping partway up.",
                    chinese: "在 3D 地圖跟隨起飛的飛機，鏡頭會一路跟著爬升，不再飛到一半就停下。"
                ),
                Line(
                    english: "The 3D game menu no longer rebuilds while open, dark-mode contrast and VoiceOver labels are cleaner, and fleet sheets now filter by status.",
                    chinese: "修正 3D 遊戲選單開啟時反覆重建卡頓，強化深色模式對比、旁白標籤與車隊狀態篩選。"
                ),
            ]
        ),
        // 179 (0.8.0 pre-review): 3D default launch (1866) + full 3D build tools (1859) + Train Appearance picker (1834); Taipei Wave A 7/7 (Taipei 101 1899, Taipei Main Station / Presidential Office / CKS Memorial Hall & Liberty Square Gate / Grand Hotel / Red House 1900) + Kaohsiung 3/3 (Music Center & Formosa Boulevard 1884, 1941 Old Station 1898); Hong Kong 4 landmarks (Space Museum 1816, Hung Hom 1826, Xiqu Centre 1837, Kai Tak Stadium 1841); Kyushu JR Aso Station (1808) + 8 Japanese trains (N700A, JR Kyushu 305, Kagoshima/Kumamoto/Nagasaki trams 1843, Keihan 3000 1810, Keihan 13000 1813, Nankai 12000 1817); Taiwan dual-track terminal throats (1845) & Danhai overnight fix (1897), map pack hot-reload fuse (1812), dawn depot dispatch (1821), Shinkansen terminus dispatch (1822), Kansai 16-line 30x perf (1889), blank-map 3D perf (1892), iOS Increased Memory Limit (1878), trilingual terminology polish (1888).
        Entry(
            id: "2026-12-23-179",
            items: [
                Line(
                    english: "Every game now opens on the 3D map, new and blank ones too, with the station master there to help. You can choose 2D in Settings.",
                    chinese: "每一局都直接開在 3D 地圖，新局和空白地圖也一樣，站長也搬進來幫忙；想用 2D 可到設定裡改。"
                ),
                Line(
                    english: "On the 3D map you can now open bus and ferry routes, build roads, cable cars, passing loops and depots, zone, sell buildings and buy land.",
                    chinese: "3D 地圖上可以開公車與渡輪、鋪路、蓋纜車、待避線與機廠，也能劃分區、出售建物、買地。"
                ),
                Line(
                    english: "Give a line you built another train's look: open the line's page and choose Train Appearance.",
                    chinese: "自己蓋的路線可以換列車外觀：打開路線頁，點「列車外觀」就能選。"
                ),
                Line(
                    english: "Taipei 101 is rebuilt on the 3D map, with its eight flared sections, coins and mall, and it lights up after dark.",
                    chinese: "3D 地圖的台北 101 重新打造：八節竹節塔身、古銅錢與購物中心都更像本尊，入夜會亮燈。"
                ),
                Line(
                    english: "Taipei on the 3D map: new models of Taipei Main Station, the Presidential Office, Chiang Kai-shek Memorial Hall and its gate, the Grand Hotel and the Red House.",
                    chinese: "3D 地圖的台北換上新模型：臺北車站、總統府、中正紀念堂與自由廣場牌樓、圓山大飯店、西門紅樓。"
                ),
                Line(
                    english: "Kaohsiung on the 3D map: a new Music Center on the harbour, and Formosa Boulevard station's four praying-hands glass entrances.",
                    chinese: "3D 地圖的高雄有新的流行音樂中心，美麗島站路口也立起四座「祈禱」玻璃出入口。"
                ),
                Line(
                    english: "Kaohsiung's old 1941 station, in front of the new one on the 3D map, is remade from photographs: crown-shaped tiled roof, curved gable and round windows.",
                    chinese: "3D 地圖高雄車站前的 1941 年舊站房照著照片重做，帝冠式瓦頂、唐破風和圓窗都看得到。"
                ),
                Line(
                    english: "Hong Kong's Hung Hom Station now has its white wave-roof concourse and multi-storey car park north of Hong Kong Coliseum.",
                    chinese: "香港地圖紅磡站新增白色連續波浪頂大堂、九層白帶立體停車場與車站高架大平台，與紅館南北相望。"
                ),
                Line(
                    english: "Hong Kong Space Museum's white geodesic dome and curved exhibition wing now stand along Tsim Sha Tsui's waterfront.",
                    chinese: "香港地圖尖沙咀海旁新增香港太空館，重現標誌性白色半蛋形天象廳圓頂與弧形懸挑展覽翼樓。"
                ),
                Line(
                    english: "Hong Kong's West Kowloon Cultural District now features the Xiqu Centre with its curved aluminium-fin lantern facade and parted-curtain corner arches.",
                    chinese: "香港西九文化區新增戲曲中心，呈現圓角波浪鋁鰭燈籠外觀、掀開大拱門與酒紅梭形開口。"
                ),
                Line(
                    english: "Hong Kong's Kai Tak Stadium now stands at Kai Tak Sports Park with its blue-to-lilac faceted oval bowl and closed white roof.",
                    chinese: "香港啟德體育園新增啟德主場館，重現藍紫漸變三角外殼、雙主桁架與閉合白色天幕。"
                ),
                Line(
                    english: "JR Aso Station on Kyushu's map now has its charcoal timber Hohi Line hall and twin platforms.",
                    chinese: "九州地圖的阿蘇站新增豐肥本線深炭黑切妻灰瓦木造站房、站前金屬長庇與雙側月台。"
                ),
                Line(
                    english: "Five Japanese trains join the fleet: Shinkansen N700A, JR Kyushu 305 series, and classic trams for Kagoshima, Kumamoto and Nagasaki.",
                    chinese: "新增新幹線 N700A、JR 九州 305 系，以及鹿兒島、熊本與長崎三款經典路面電車。"
                ),
                Line(
                    english: "Keihan's eight-car 3000 series with twin Premium Cars joins the garage, Nakanoshima Line and Main Line runs, with opening doors.",
                    chinese: "列車展示、京阪中之島線與京阪本線新增京阪 3000 系雙特等車 8 輛編成，客門可以開關。"
                ),
                Line(
                    english: "Keihan's seven-car 13000 series commuter train joins the garage, Main Line and Nakanoshima Line runs, with opening doors.",
                    chinese: "列車展示、京阪本線與中之島線新增京阪 13000 系 7 輛通勤編成，客門可以開關。"
                ),
                Line(
                    english: "Nankai's four-car 12000 series express train joins the garage and Nankai Main Line runs, with opening doors.",
                    chinese: "列車展示與南海本線新增南海 12000 系 4 輛特急編成，客門可以開關。"
                ),
                Line(
                    english: "Newly bought Taiwan lines come into their end stations on two tracks, so trains arrive and leave at the same time.",
                    chinese: "新買的台灣路線在多個終點站改成雙線進站，進站和出站的列車能同時走。"
                ),
                Line(
                    english: "Updated map packs now refresh the 2D map immediately, with retry limits to protect device storage.",
                    chinese: "重新下載或更新地圖包後 2D 地圖會立即重新載入，並加上重試與寫入上限保護儲存空間。"
                ),
            ],
            fixes: [
                Line(
                    english: "At dawn, a metro or city line's depot now sends trains to the same end of the line one after another instead of waiting for each to arrive, so fewer early Hanwa Line trains are missing.",
                    chinese: "清晨都會線的機廠可以接連放車去同一個終點站，不必等前一列到站，阪和線一早少開的班次變少。"
                ),
                Line(
                    english: "Shinkansen trains no longer wait at Hakata for one that is still far down the line, so fewer Kyushu Shinkansen runs are late or missing.",
                    chinese: "新幹線列車不再為了還在遠方的車卡在博多站，九州新幹線晚開和少開的班次變少。"
                ),
                Line(
                    english: "Faster route calculation on full Kansai networks, smoother 3D on blank maps, and higher iOS memory headroom.",
                    chinese: "關西全線買齊後旅客路線與報價大幅加速、空白地圖 3D 更順暢，並開啟 iOS 擴充記憶體上限。"
                ),
                Line(
                    english: "Fixed Danhai Light Rail overnight deadlocks at Tamsui Fisherman's Wharf and refined Chinese, English, and Japanese railway terms.",
                    chinese: "修正淡海輕軌淡水漁人碼頭夜間收班死結，並統一中英日三語鐵道用語。"
                ),
            ]
        ),
        // 178 (0.8.0 pre-review): 0.8.0 version bump (paywall disabled for pre-review); Kyushu Wave 3 stations (Shin-Tosu 1774, Shin-Shimonoseki 1778, Miyazaki Airport 1780, Hyugashi 1788, Shin-Suizenji 1789) + trains (Kawasemi Yamasemi 1773, 783 series 1793); one-tap real-line timetable refresh (1761); Taiwan tiered 3D road network LOD + map-pack guards (1775, 1784, 1787, 1792); Kansai/Kyushu 10-year starter construction loans (1786) + grade-separated real-track depots for Qingpu/Luzhu/Kumamoto/Sendai (1794); iCloud conflict TOCTOU fix (1795), launcher preferences hardening & legacy save compatibility (1797), Taiwan 13/13 true trackside stations (1771), independent credits disclaimers & offline licences (1797, 1799).
        Entry(
            id: "2026-12-22-178",
            items: [
                Line(
                    english: "Already-bought real lines can now tap \"Update to the latest timetable\" on the line page to apply updated schedules.",
                    chinese: "舊存檔已收購的真實路線，現可在路線頁按「更新至最新時刻表」一鍵套用最新版時刻表。"
                ),
                Line(
                    english: "Kyushu adds custom 3D stations at Shin-Tosu, Shin-Shimonoseki, Miyazaki Airport, Hyugashi, and Shin-Suizenji.",
                    chinese: "九州新增新鳥栖、新下關、宮崎機場、日向市與新水前寺五座專屬 3D 站房。"
                ),
                Line(
                    english: "Kyushu's two-car Kawasemi Yamasemi and four-car 783 series trains join the garage and local runs, with opening doors.",
                    chinese: "九州新增「翡翠 山翡翠」2 輛編成與 783 系 4 輛編成列車，均附車門開關動畫。"
                ),
                Line(
                    english: "Taiwan's real-world map gains tiered 3D road networks with real tunnel openings, bridge pier clearance, and map-pack guards.",
                    chinese: "台灣實景地圖新增分級 3D 道路網（含隧道真實開口與橋墩避讓）及全區地圖包驗證。"
                ),
                Line(
                    english: "Kansai and Kyushu starts now offer 10-year starter loans, and four depots add grade-separated real-track leads.",
                    chinese: "京阪神與九州開局新增 10 年期開局建設融資；青埔、蘆竹、熊本與川內機廠改採立體真實股道引線。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed iCloud conflict save races, hardened launcher preferences decoding, and verified multi-region legacy save compatibility.",
                    chinese: "根治 iCloud 衝突存檔同步競態，強化啟動偏好逐欄容錯解碼並確保舊版多區存檔完整相容。"
                ),
                Line(
                    english: "Aligned all 13 Taiwan stations to their true trackside, and added independent credits disclaimers and full offline licences.",
                    chinese: "台灣 13 座實景站房全數對齊真實站側；資料來源頁補齊獨立開發免責聲明與完整離線開源授權。"
                ),
            ]
        ),
        // 177: Taiwan custom 3D stations Changhua/Yuanlin/Douliu/Xinying (1768) + 33-station placement audit (1756); real-track OSM depots with multi-train stabling for Ankeng, Hakata (1730), Daliao/Beitun, Wenhu & Danhai (1754); Japanese real rolling stock wiring (1755) + Yufuin no Mori R3 (1689); Tokyo Wave 1-2 showcase 10 trains (1691, 1695-1697, 1710, 1718, 1726, 1733, 1742, 1757); 6 m stacked tunnels (1722, 1753), Rovaniemi 1.0 polish (1743), real POIs (1683, 1685, 1705); Kansai W1-W4 timetable convergence (1693, 1711, 1723, 1746) & single-side depot turn-back; first-launch batched 3D model pack (1766, 1555 -> 397 MiB), GPU buffer LRU (1759), 4 GB memory budget & MetricKit reports (1690, 1699); Okabe-Ito colorblind palette (1706, 1751), 44 pt 3D build bar & Dynamic Type (1760), cab announcer language match (1698, 1750), 57 Japanese train names (1749), offline licences + PDL 1.0 (1763); Fangliao Pingtung-after-South-Link fix (1688) & form overlap fix (1687).
        Entry(
            id: "2026-12-21-177",
            items: [
                Line(
                    english: "Taiwan adds custom 3D stations at Changhua, Yuanlin, Douliu, and Xinying, plus real-track depots with multi-train stabling.",
                    chinese: "台灣新增彰化、員林、斗六與新營 3D 站房；安坑、淡海、文湖、北屯、大寮與博多改採真實股道機廠，長股道可停多列。"
                ),
                Line(
                    english: "Japanese lines wire in real rolling stock including Kintetsu 5820, 9020, and 8A, Sanyo N700 and 500, and 7-car JR Kyushu 883.",
                    chinese: "日本路線接上近鐵 5820／9020／8A、山陽 N700／500 與 7 輛 883 系實車，並精修由布院之森。"
                ),
                Line(
                    english: "Ten Tokyo commuter and express trains with animated doors join the 3D showcase, from JR East E235/E233 to Tokyu 2020.",
                    chinese: "3D 展示新增十款附開門動畫東京列車：E235／E233、東京メトロ、京王、京急、小田急與東急 2020。"
                ),
                Line(
                    english: "Two tunnels can now stack with 6 m clearance, Rovaniemi gets 1.0 polish, and maps add harbour, civic, and service-station landmarks.",
                    chinese: "雙層隧道上下最小高差放寬至 6 公尺；羅瓦涅米完成 1.0 潤飾，實景地圖新增港灣、加油站與公共建築。"
                ),
                Line(
                    english: "Accessibility adds Okabe-Ito line colours, 44 pt 3D build buttons, 57 Japanese train names, and offline licences with PDL 1.0 notices.",
                    chinese: "導入色盲友善配色、3D 建造列 44 pt 熱區、動態字級與 57 款日文車名，並內建離線授權與 PDL 1.0。"
                ),
                Line(
                    english: "3D now builds model packs in batches with an LRU GPU buffer budget for 4–6 GB devices, and reports include MetricKit memory stats.",
                    chinese: "3D 首啟改分批建模型包並加 GPU 緩衝回收，大幅壓低 4–6 GB 峰值記憶體，並附 MetricKit 指標。"
                ),
            ],
            fixes: [
                Line(
                    english: "Kansai timetables now run on time across Osaka Loop (5 min all day), Hanshin (with Ishiyagawa Depot), JR, Keihan, Nankai, and Haruka.",
                    chinese: "京阪神時刻表全面準點：大阪環狀線全日 5 分班距、阪神增配石屋川車庫、新幹線與遙號準點並支援單側折返。"
                ),
                Line(
                    english: "Bilingual cabin announcements now speak official line and transfer names in each broadcast language, and Fangliao lays cleanly.",
                    chinese: "雙語車內廣播改依語系播報正確路線與轉乘名，並修正台灣真實地形先買南迴線後再買屏東線於枋寮受阻的問題。"
                ),
                Line(
                    english: "Fixed overlapping text in Blueprint Planner and Map Layers forms on iPhone and iPad, and reduced 3D memory usage on lower-RAM devices.",
                    chinese: "修正多線藍圖試算器與地圖圖層表單在 iPhone／iPad 的文字重疊，並提升低記憶體裝置 3D 執行穩定度。"
                ),
            ]
        ),
        // 176: Taiwan Pingtung Line + Chaozhou Depot (1643), Kaohsiung Metro Red Line & Circular Line with real depots (1640), custom 3D stations for Fenglin/Zhiben (1638), Pingtung/Chaozhou/Fangliao (1650), and Taimali/Dawu (1663); Kyoto Togetsukyo Bridge (1639), Kyoto Toji Pagoda + Nagoya 2000 & Osaka Metro 22 bogie upgrades (1647), JR Central 313 bogie upgrade (1634); 3D corner minimap with FOV cone (1648, 1662), far-horizon fade & Clay Overview mode (1651), urban/harbor ambience & works SFX (1652), 3D miniature street props, vehicles, harbor fleet/cranes, commercial/civic halls & residential/Nordic houses (1664, 1666, 1667, 1668, 1669); operations & planning panels: multi-line blueprint (1627), Shinkansen departure board (1628), freight tonnage/shunting (1629), airport apron turnaround (1630), closure bus bridge (1631), overtake loop (1632), traction neutral sections (1633), degraded signal (1635), save health (1636); UI/perf/l10n & checkup fixes (1637, 1641, 1644, 1645, 1646, 1655, 1658, 1662).
        Entry(
            id: "2026-12-20-176",
            items: [
                Line(
                    english: "Taiwan's real-world map adds the TRA Pingtung Line from Xinzuoying to Fangliao with Chaozhou Depot, plus the Kaohsiung Metro Red Line and Circular Line with their depots.",
                    chinese: "台灣實景地圖新增台鐵屏東線（新左營至枋寮，附潮州基地）、高雄捷運紅線與環狀線，均附線旁實景機廠。"
                ),
                Line(
                    english: "Custom 3D stations debut at Pingtung, Chaozhou, Fangliao, Taimali, Dawu, Fenglin, and Zhiben; Kansai adds Kyoto's Togetsukyo Bridge and Toji Pagoda, and JR Central 313, Nagoya 2000, and Osaka Metro 22 receive bogie upgrades.",
                    chinese: "3D 新增屏東、潮州、枋寮、太麻里、大武、鳳林與知本站房；京阪神加入渡月橋與東寺五重塔，並精修三款日本列車轉向架。"
                ),
                Line(
                    english: "3D view adds a corner minimap with a live viewing cone, natural horizon fade, optional Clay Overview mode, and urban and harbor ambience with worksite sound effects.",
                    chinese: "3D 地圖新增帶即時視野扇形的角落小地圖、遠景地平線自然淡出、白模俯瞰模式，以及都會港灣環境音景與施工拆除音效。"
                ),
                Line(
                    english: "3D cities upgrade street furniture, market and park props, emergency and works vehicles, harbor boats and gantry cranes, shops, civic halls, and residential and Nordic houses.",
                    chinese: "3D 城鎮全面翻新街景道具、救急與工程車輛、海港船隊與龍門吊、商店、公共廳舍，以及住宅與北歐民宅模型。"
                ),
                Line(
                    english: "New panels add a Shinkansen departure board, freight tonnage and shunting, airport apron turnaround, rail-replacement bus bridges, overtake loops, traction neutral sections, degraded signal advice, multi-line blueprints, and save health checks.",
                    chinese: "新增高鐵與新幹線發車板、貨運調車、機坪折返、中斷接駁、待避線、供電中性區間、號誌降級、多線藍圖與存檔健康面板。"
                ),
            ],
            fixes: [
                Line(
                    english: "Smoothed 3D minimap camera updates, tidied compact train diagram and fleet layouts, and improved advisor panel loading and currency display.",
                    chinese: "優化 3D 小地圖鏡頭更新、精簡窄螢幕運行圖與車隊排版，並改善各顧問面板載入速度與跨區幣別顯示。"
                ),
                Line(
                    english: "Refined Japanese railway terminology and regional IC card labels, added a tutorial skip resume hint, and fixed horizontal photo bar and save summary edge cases.",
                    chinese: "修正日文鐵道用語與各區電子票證名稱、新增略過教學後的接續提示，並改善橫向拍照列與存檔摘要邊界判斷。"
                ),
            ]
        ),
        // 175: Taiwan South-Link Line + Fangliao sidings + Breezy Blue 6-car (1601), Taichung Green Line + Beitun Depot (1607), Kaohsiung Orange Line + Daliao Depot (1617); 3D cutaway (1615), Meitetsu 2200 (1602) & 5 Kansai/Nagoya bogie R3/R4 upgrades (1608-1613); 12/11 feedback #1 line hours shortcut (1625) & #3 double-track block advance behind standing train (1626); quad-track UI (1606), traffic overlay bottlenecks (1612), station SDO guide (1614), HSR-air pricing (1616), seasonal tourism board (1618), offline map storage budget + PrivacyInfo (1619), diagram anomaly (1620), turnaround crew (1621), holiday ops (1622), IC clearing (1623), reliability 3.01x & TPH capacity insight (1624).
        Entry(
            id: "2026-12-16-175",
            items: [
                Line(
                    english: "On the Taiwan real-world map you can buy the South-Link Line from Fangliao to Taitung, meeting the Taitung Line at Taitung. The Blue Train on the line now shows as its own blue coaches.",
                    chinese: "臺灣實景地圖可以買南迴線（枋寮到臺東），在臺東接臺東線；沿線的藍皮解憂號也換成自己的藍色車廂。"
                ),
                Line(
                    english: "Taiwan's real-world map adds the Taichung Metro Green Line and Kaohsiung Metro Orange Line, complete with Beitun and Daliao Depots.",
                    chinese: "台灣實景地圖新增台中捷運綠線與高雄捷運橘線，並附北屯機廠與大寮機廠。"
                ),
                Line(
                    english: "3D map and photo mode add a building cutaway view, Meitetsu 2200 joins the showcase, and five Kansai and Nagoya trains receive bogie refinements.",
                    chinese: "3D 地圖與拍照模式新增建築剖面透視；展示櫃新增名鐵 2200 系，並精修關西與名古屋五款列車轉向架。"
                ),
                Line(
                    english: "Lines list now shows operating hours with one-tap first and last train setup, and quad-track corridors let you pick local or express tracks.",
                    chinese: "路線總覽直接顯示營運時間並支援一鍵設定首末班車；四軌路段新增快慢線股道選擇與停靠設定。"
                ),
                Line(
                    english: "On double-track lines with block sections, following trains now advance to the last clear block outside a station instead of waiting at the previous stop.",
                    chinese: "複線閉塞區間中，前車停靠車站時後車可推進至站外最後安全閉塞分界點等候，不再留在前一站空等。"
                ),
                Line(
                    english: "Station, timetable, and train diagram panels add delay anomaly checks, turnaround crew estimates, holiday surge forecasts, SDO door guides, and capacity insights.",
                    chinese: "車站、時刻表與運行圖新增異常偵測、折返整備、假日尖峰預估、選擇性車門引導、體感延誤與容量洞察。"
                ),
                Line(
                    english: "Tourism, economy, and settings add seasonal special train boards, HSR-air fare advice, IC fare clearing summaries, and offline map cache budgets.",
                    chinese: "觀光、財務與設定頁新增季節觀光專列看板、高鐵航空比價建議、電子票證拆帳摘要與離線地圖空間管理。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed single-track head-on waits, depot return blocking, and Taitung berth deadlocks on Taiwan's eastern and southern lines.",
                    chinese: "修正東部與南迴單線對向長途車卡死、回送進機廠受阻及臺東站換股互鎖問題。"
                ),
                Line(
                    english: "Fixed Japanese capacity limit phrasing and added the required disk space API declaration for offline map storage.",
                    chinese: "修正日文路線容量上限敘述，並補齊離線地圖快取所需的磁碟空間隱私宣告。"
                ),
            ]
        ),
        // 174: Taitung Line + Guanshan Old/Fuli/Yuli 3D stations (1407, 1529, 1563), Kansai Wave 3 15 trains, 5 on lines and 10 in the showcase, + Kansai 3D doors (1453-1475, 1458, 1462, 1530), Nagoya Wave 1 7 showcase trains (1550-1555, 1567), streetscape + HK footbridges/slopes (1392, 1463); save header streaming (1456), depot census/order (1445, 1398), Japanese news/credits (1528, 1561). Decision 1596 (REVIEW-L55 P2-2): lines claiming Shinkansen sound barriers, selective door operation, the Keikyu coordinates, the offline cache and the iPad HUD, none of them wired into the app, removed.
        Entry(
            id: "2026-12-15-174",
            items: [
                Line(
                    english: "Taiwan's real-world map adds the Taitung Line from Taitung to Hualien with real passing loops, timetable, and 3D Guanshan Old, Fuli, and Yuli stations.",
                    chinese: "台灣實景地圖新增臺東線（臺東至花蓮），含單雙線、真實時刻與關山舊站、富里、玉里 3D 站房。"
                ),
                Line(
                    english: "Kansai's lines now run Hankyu 1300, Hanshin 5700 and 8000, Nankai 8300, and Kita-Osaka 9000 trains.",
                    chinese: "關西路線開始跑阪急 1300、阪神 5700／8000、南海 8300 與北急 9000 列車。"
                ),
                Line(
                    english: "The train showcase adds Kansai's Hankyu 8000 and 9000 and Kintetsu 9020.",
                    chinese: "列車展示新增關西的阪急 8000／9000 與近鐵 9020 系。"
                ),
                Line(
                    english: "The train showcase adds Osaka Metro 20, 22, 23, 25, and 30000A, Kita-Osaka 8000, and Kyoto Subway 20.",
                    chinese: "列車展示新增大阪地鐵 20／22／23／25／30000A、北急 8000 與京都地鐵 20 系。"
                ),
                Line(
                    english: "Seven Nagoya-area trains debut in the showcase: JR Central 315 and 313, Nagoya Subway N1000 and 2000, Aonami 1000, Kintetsu 5200, and Meitetsu 2000.",
                    chinese: "列車展示新增名古屋七款：JR東海315／313、市營N1000／2000、青波1000、近鐵5200、名鐵2000。"
                ),
                Line(
                    english: "3D cities refresh streetscape buildings, and the Hong Kong map pack adds footbridges and retaining slopes.",
                    chinese: "3D 街景建築翻新，香港地圖包新增人行天橋與人工護坡。"
                ),
                Line(
                    english: "Kansai 3D trains now open animated side doors at stations.",
                    chinese: "關西 3D 列車到站新增車門開關動畫。"
                ),
            ],
            fixes: [
                Line(
                    english: "Reading save summaries no longer loads full snapshots, and depots reliably keep timetables supplied across all real-world lines.",
                    chinese: "讀取存檔清單不再載入整份存檔快照，各實景路線機廠補車與配車邏輯更穩定。"
                ),
                Line(
                    english: "Fixed Japanese news log and credits phrasing.",
                    chinese: "修正日文新聞紀錄與鳴謝用語。"
                ),
            ]
        ),
        // 173: Hankyu 1000 showcase (1450); 172 hotfix for map pack BAErrorDomain 100, 3D cancelled scene builds & automatic load governor (1451), Kumamoto Tram A Hohi clearance (1448), Hanshin depot guard & depot addition train top-up (1449).
        Entry(
            id: "2026-12-14-173",
            items: [
                Line(
                    english: "The train showcase has another Kansai train: the Hankyu 1000 series of the Kobe and Takarazuka Lines.",
                    chinese: "列車展示多了阪急 1000 系（神戶線、寶塚線的八輛編成）。"
                ),
            ],
            fixes: [
                Line(
                    english: "Updating an installed map pack no longer stalls on a duplicate download error, so new city scenery installs cleanly.",
                    chinese: "已裝過的地圖包有新版時不再因重複排程失敗卡住，新場景可順利更新。"
                ),
                Line(
                    english: "Opening 3D view on a large network no longer piles up cancelled scene builds or drops automatic graphics quality while the first frame loads.",
                    chinese: "大型路網開啟 3D 時不再重疊重建場景導致閃退，首次載入畫面也不會誤降自動畫質。"
                ),
                Line(
                    english: "On the Kyushu map, the Kumamoto Tram A Line can now be bought cleanly after the Hohi Line is already in place.",
                    chinese: "九州地圖已買豐肥本線時，熊本市電 A 系統不再因交會高度不足無法購買。"
                ),
                Line(
                    english: "Adding a depot to an existing real-world line now buys the trains its timetable needs, and the Hanshin Main Line no longer runs without its Amagasaki depot.",
                    chinese: "幫既有實景路線加蓋車庫時會補配時刻表所需列車，阪神本線也不再於無車庫狀態下誤售。"
                ),
            ]
        ),
        // 172: Kansai Keihan/Nankai (1349), North-Link (1360), Umeda Sky + Abeno Harukas (1443, 1444), showcase Osaka Metro 400/66, Kintetsu 5820/8A, JR West 321/207 (1440, 1441, 1442), manual-drive traction (1401), VVVF 45 km/h (1412), station-front commercial (1393), far canopy (1418), cutting walls (1429), road walls + shared piers (1430, 1417), HK AEL list note (1403), Japanese lessons/help/start places (1416, 1423, 1428), first-map hint + retry (1426); Haruka Kyoto + Osaka Loop (1385), Shin-Osaka + Kansai platform ends (1384, 1415, 1395), Hanshin 20 sets + Amagasaki 12 (1427), map pack integrity/queue (1413), 3D memory (1408, 1437), narrow/large-text UI (1403, 1396), Munakata + Fukuoka Tower (1411), cutting pier feet (1439), taxiway wingtip hold (1399), rain shelter (1400).
        Entry(
            id: "2026-12-14-172",
            items: [
                Line(
                    english: "On the Kansai map, buy Keihan's Main, Oto and Nakanoshima Lines and Nankai's Main and Airport Lines, and change at Kyobashi, Yodoyabashi, Namba, Shin-Imamiya and Kansai Airport.",
                    chinese: "京阪神地圖新增京阪本線・鴨東線、中之島線與南海本線、空港線，可在京橋、淀屋橋、難波、新今宮與關西機場轉乘。"
                ),
                Line(
                    english: "On the real-world map of Taiwan you can buy the North-Link Line from Su'aoxin to Hualien, with its Hualien depot and real timetable. It shares Su'aoxin with the Yilan Line.",
                    chinese: "台灣實景地圖可以買北迴線（蘇澳新到花蓮），附花蓮機務段與真實時刻，在蘇澳新和宜蘭線共站。"
                ),
                Line(
                    english: "Osaka's skyline on the Kansai 3D map gains the Umeda Sky Building, with its floating garden between the twin towers, and the 300 m Abeno Harukas by Tennoji.",
                    chinese: "京阪神 3D 地圖新增梅田藍天大廈（雙塔間的空中庭園）與天王寺旁 300 公尺高的阿倍野 HARUKAS。"
                ),
                Line(
                    english: "The train showcase has six more Kansai trains: Osaka Metro's 400 and 66 series, the Kintetsu 5820 and 8A series, and JR West's 321 and refurbished 207 series.",
                    chinese: "列車展示新增京阪神六款：大阪地鐵 400／66 系、近鐵 5820／8A 系、JR 西日本 321／207 系。"
                ),
                Line(
                    english: "Driving a train feels truer to its kind: it pulls hard from a stand and eases off near top speed, high-speed trains brake more firmly as they slow for a station, and each kind has its own emergency brake.",
                    chinese: "開火車更貼近各車種：起步有力、接近極速漸緩，高鐵減速進站煞得更俐落，緊急煞車也各車不同。"
                ),
                Line(
                    english: "Follow an electric train or metro as it pulls away and its motor now rises in one smooth note from 30 to 55 km/h.",
                    chinese: "跟著電聯車或捷運起步時，馬達聲在時速 30 到 55 公里間一路平順往上唱。"
                ),
                Line(
                    english: "In 3D, the shops in front of big stations include a new office block with an arcade, a columned bank and a metro entrance you can see leads underground.",
                    chinese: "3D 大車站站前換上有騎樓的商辦大樓、列柱銀行，以及看得出往地下走的捷運出入口。"
                ),
                Line(
                    english: "Zoomed out in 3D, hillsides, riverbanks and street trees stay green to the horizon instead of going bare 1.6 km away.",
                    chinese: "3D 拉遠時，山坡、河岸與行道樹不再在 1.6 公里外突然變禿，綠意一路延伸到地平線。"
                ),
                Line(
                    english: "In 3D, railway cuttings in central Osaka, Kyoto, Kobe and West Kowloon now have upright concrete walls instead of wide grass banks.",
                    chinese: "3D 大阪、京都、神戶與西九龍市區的鐵路路塹改用直立混凝土擋牆，不再挖出寬大草坡。"
                ),
                Line(
                    english: "In 3D, retaining walls along hillside roads have real thickness and a coping, high fills get a railing, and three or four viaducts side by side share one pier.",
                    chinese: "3D 坡地道路的擋土牆有了厚度與壓頂，高填方加上護欄，三、四條並排高架共用一支橋墩。"
                ),
                Line(
                    english: "In the list of real lines to buy, the Airport Express now says it shares the Tung Chung Line's tracks west of Tsing Yi under signalling rules.",
                    chinese: "可收購的真實路線清單直接註明：號誌規則下機場快綫與東涌綫共用青衣以西的軌道。"
                ),
                Line(
                    english: "In Japanese, the lessons, challenge cards, stories and Help are now all in Japanese, starting places such as Osaka and Kobe read in Japanese, and several mistranslated words are fixed.",
                    chinese: "日文介面的課程、挑戰卡、故事與說明全面日文化，起點地名改顯示日文，並修正多處誤譯。"
                ),
                Line(
                    english: "The first time you choose a real-world map, the game says which regions open later by air and asks you to confirm, and a map whose download failed can be tried again with one tap.",
                    chinese: "第一次選實景地圖時，會先說明其他地區要等航線開航並請你確認；下載失敗的地圖點一下就能重試。"
                ),
            ],
            fixes: [
                Line(
                    english: "On the Kansai map, the Haruka now ends at its bay platform beside Kyoto Station instead of running through the building, and the Osaka Loop Line stops at platforms 1 and 2 at Osaka Station.",
                    chinese: "京阪神地圖的特急 HARUKA 改停京都站站房旁的頭端月台，不再穿過站房；大阪環狀線在大阪站停 1、2 號月台。"
                ),
                Line(
                    english: "At Shin-Osaka, the Shinkansen's six tracks now lie between the station's island platforms, and the station no longer stretches upward once the Shinkansen is bought; several Kansai hubs also put their platforms where the real ones are.",
                    chinese: "新大阪站新幹線六股改落在島式月台之間，買下新幹線後站體不再被拉長；關西幾座大站月台也對準實際位置。"
                ),
                Line(
                    english: "When bought, the Hanshin Main Line now comes with 20 trains and a 12-track Amagasaki Depot and allows five minutes to turn at each end, so far fewer trains run late.",
                    chinese: "買阪神本線時改配 20 列車、尼崎車庫擴為 12 股，兩端各留 5 分鐘折返，誤點大幅減少。"
                ),
                Line(
                    english: "A map that downloads damaged is no longer treated as ready, and one stuck download no longer holds up the maps queued behind it.",
                    chinese: "下載壞掉的地圖不再被當成可用，一個下載卡住也不會擋住後面排隊的地圖。"
                ),
                Line(
                    english: "Following a train in 3D lets go of the scenery left behind out of sight, and towns full of schools, clinics and factories use far less memory up close, so there is less stutter.",
                    chinese: "3D 跟車時會放掉車後看不到的場景，學校、診所、工廠多的市區近景也大幅省記憶體，較少卡頓。"
                ),
                Line(
                    english: "On narrow windows, Split View and the largest text sizes, the photo menus, map alerts, the delay choice and the next station while driving are no longer cut off.",
                    chinese: "窄視窗、分割畫面與最大字級下，拍照選單、地圖提醒、誤點選項與開火車時的下一站不再被截斷。"
                ),
                Line(
                    english: "On the Kyushu map, Munakata Taisha's Hetsumiya stands in its real place and Fukuoka Tower has its true width.",
                    chinese: "九州地圖的宗像大社邊津宮移回正確位置，福岡塔的寬度也照實測修正。"
                ),
                Line(
                    english: "Viaduct piers and ramp walls in railway cuttings now reach down to the cutting floor instead of hanging in mid-air.",
                    chinese: "路塹裡的高架橋墩與匝道擋牆改站到開挖後的地面上，不再懸在半空。"
                ),
                Line(
                    english: "At airports, a plane waiting at a taxiway crossing now holds clear of the other plane's wingtips.",
                    chinese: "機場滑行道路口等候的飛機會停在別架的翼尖之外，不再看到翼尖穿過機頭。"
                ),
                Line(
                    english: "In rain or on wet ground, the dry patch under bridges keeps up when you pan quickly, and clear nights in flat cities with no viaducts cost the phone less.",
                    chinese: "雨天或路面濕時快速移動鏡頭，橋下的遮雨範圍會立刻跟上；沒有高架的平地晴夜也更省電。"
                ),
            ]
        ),
        // 171: 0.7.0 opener — green low-floor tram model, wider 3D train door animation, line/station advisor panels, 3D field edge polish.
        Entry(
            id: "2026-12-13-171",
            items: [
                Line(
                    english: "The green low-floor tram has a new, finer model, near and far, and its doors open at stations.",
                    chinese: "綠色低地板電車換上更精細的新模型，遠看也是，到站會開關門。"
                ),
                Line(
                    english: "Up close in 3D, more trains open and close their doors at stations: Keihan, Kintetsu, Nankai, the 500 series, Kyushu's tourist trains, TRA diesels and coaches, light rail, trams and the Wenhu line.",
                    chinese: "3D 近看時，京阪、近鐵、南海、500 系、九州觀光列車、台鐵柴客與客車、輕軌、路面電車和文湖線停站也會開關門。"
                ),
                Line(
                    english: "Lines and stations now show travel-time, frequency and transfer advice right in their panels.",
                    chinese: "路線與車站面板新增班距、轉乘與行車建議，一眼掌握營運重點。"
                ),
            ],
            fixes: [
                Line(
                    english: "Polished 3D field edges so neighboring farmland plots meet cleanly without overlapping lines.",
                    chinese: "優化 3D 農田邊界繪製，相鄰田埂不再重疊閃爍。"
                ),
            ]
        ),
        // 170: emergency 3D streaming OOM SIGABRT & highSpeedTrack CPU hotfix (1359).
        Entry(
            id: "2026-12-13-170",
            items: [
                Line(
                    english: "In 3D on large networks, the map now loads only the current region's map packs and sheds distant chunks early to keep memory smooth.",
                    chinese: "大型路網切進 3D 時只載入當前地區地圖包並提早釋放遠處場景塊，記憶體更順暢。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed crashes and high CPU load while following trains or returning to 3D on large networks.",
                    chinese: "修正大型路網在 3D 跟車或切回 3D 時可能過載與閃退的問題。"
                ),
            ]
        ),
        // 169: Kansai Hanshin Main/Namba & Kintetsu Namba–Nara (1333), JR Hanwa/Kansai Airport + Haruka (1303), Sanyo+Tokaido Shinkansen through Shin-Osaka (1301), Osaka Loop Line (1300), train doors open at stations Phase 1 + 2A (1325, 1342), photo light/lens, trackside camera & drive-on (1310, 1313, 1319, 1340), map alerts once + tap to go (1312), Zhuifen/Bao'an/Jiji stations (1337), reworked trains (1302, 1305, 1321, 1323, 1324, 1327, 1328, 1335), HK 8 landmarks (1339), 3D roads (1299); Sanyo keep-left Hakata–Kokura (1322), map download resilience & save guard (1308, 1331, 1341, 1343), Shinkansen bundle train count (1341), Japanese tutorial (1332).
        Entry(
            id: "2026-12-12-169",
            items: [
                Line(
                    english: "On the Kansai map, buy the Hanshin Main Line, the Hanshin Namba Line and the Kintetsu Namba and Nara Lines together, and change at Amagasaki and Osaka-Namba.",
                    chinese: "京阪神地圖可一次收購阪神本線、阪神難波線與近鐵難波・奈良線，在尼崎與大阪難波轉乘。"
                ),
                Line(
                    english: "On the Kansai map, JR's Hanwa Line and Kansai Airport Line are on sale with Hineno Depot; under realistic rules, the Haruka limited express from Kyoto to Kansai Airport comes with them.",
                    chinese: "京阪神地圖開賣 JR 阪和線與關西機場線，附日根野支所；寫實規則下還有京都—關西機場的特急「遙」。"
                ),
                Line(
                    english: "Under realistic rules on the Kansai map, buy the Sanyo and Tokaido Shinkansen together, running through Shin-Osaka, with the Torikai depot.",
                    chinese: "京阪神地圖（寫實規則）可合購山陽・東海道新幹線，在新大阪直通，附鳥飼基地。"
                ),
                Line(
                    english: "The JR Osaka Loop Line is on sale on the Kansai map, with Morinomiya Depot and 8-car 323 series trains.",
                    chinese: "京阪神地圖開賣 JR 大阪環狀線，附森之宮支所與 323 系 8 輛列車。"
                ),
                Line(
                    english: "Up close in 3D, high-speed trains and over twenty TRA, Taoyuan Metro, Kansai, JR Kyushu, Hong Kong and monorail trains open and close their doors on the platform side at stations.",
                    chinese: "3D 近看時，高鐵、新幹線與台鐵、桃捷、京阪神、JR 九州、香港與單軌等廿多款列車停站會在月台側開關車門。"
                ),
                Line(
                    english: "Photo mode can set the light of the hour and the lens, and has a trackside camera that waits by the line ahead of the train you follow.",
                    chinese: "拍照模式可調晨昏光線與焦距，還能在列車前方的路旁定點追焦。"
                ),
                Line(
                    english: "When you drive a train, carry on to the next station, and see a score for the whole run at the end.",
                    chinese: "開火車可以一站接一站往下開，最後看整班的總評。"
                ),
                Line(
                    english: "Map alerts tell of each problem once; tap one to go to its train, station or line and see how much money the fix still needs.",
                    chinese: "地圖提醒同一件事只提醒一次；點一下就帶你到那列車、車站或路線，並說還差多少錢。"
                ),
                Line(
                    english: "In 3D, the wooden stations at Zhuifen, Bao'an and Jiji look like the real buildings, with their forecourts, palm, fences, flower pots and name boards.",
                    chinese: "3D 裡追分、保安、集集三座木造站房照真實站房重做，站前廣場、椰子樹與站名牌都留著。"
                ),
                Line(
                    english: "In 3D, more than a dozen trains look closer to the real ones, from the EMU3000 and the push-pull Tze-Chiang to JR Kyushu's 787, 883 and 885 and the monorail.",
                    chinese: "3D 十多款列車更像真車：EMU3000、推拉式自強號、JR 九州 787／883／885 系與單軌列車等。"
                ),
                Line(
                    english: "On Hong Kong's 3D map, eight landmarks such as the Bank of China Tower, the ICC and the Clock Tower are more detailed and no longer flicker.",
                    chinese: "香港 3D 地圖的中銀大廈、環球貿易廣場、尖沙咀鐘樓等八座地標更精緻，也不再閃爍。"
                ),
                Line(
                    english: "On the 3D map, roads and their markings hug the ground, distant crossings and centre lines no longer shimmer, and street lights stay under low bridges at night.",
                    chinese: "3D 地圖的馬路與標線更貼合路面，拉遠不再閃爍，夜晚高架橋下的路燈光暈不再穿出橋底。"
                ),
            ],
            fixes: [
                Line(
                    english: "Sanyo Shinkansen trains from Hakata now keep to their own track up to Kokura, so fewer run late and fewer departures from Kokura are missed.",
                    chinese: "山陽新幹線從博多往小倉改走自己方向的軌道，誤點與小倉漏發的班次都減少了。"
                ),
                Line(
                    english: "Map downloads no longer hold up the whole queue: a slow one carries on while it makes progress, and Cancel really stops it.",
                    chinese: "地圖下載不再整串卡住：慢速下載有進度就繼續，按取消就真的停下。"
                ),
                Line(
                    english: "A game whose map is missing, damaged or older than the save is neither opened nor saved over; update the map and your saves are all still there.",
                    chinese: "地圖包缺少、損壞或比存檔舊時，這局不會開也不會被蓋掉；更新地圖後存檔都還在。"
                ),
                Line(
                    english: "Buying the Sanyo and Tokaido Shinkansen together now counts their through trains too, as many as you get.",
                    chinese: "合購山陽＋東海道新幹線時，卡片與完成訊息的列車數含直通列車，和實際交付一致。"
                ),
                Line(
                    english: "The tutorial and lessons read more naturally in Japanese.",
                    chinese: "日文介面的教學與課程改成更自然的日文。"
                ),
            ]
        ),
        // 168: Hakata north double-throat & Hakata General Depot (1279), Kobe Airport, Itami position & JP domestic/international split (1287), HK Airport Express shared track across Tsing Ma Bridge (1289), HKIA 10 terminals & control tower (1290), Kansai 6+4 trains (1291, 1294), Kansai 4 south hero stations (1293), sequential single map download queue & 1% stall recovery, iPad 2D (i) map attribution crash fix.
        Entry(
            id: "2026-12-11-168",
            items: [
                Line(
                    english: "Hakata's Shinkansen platforms have two tracks north to the Sanyo Shinkansen, and the Hakata General Depot keeps trains overnight.",
                    chinese: "博多新幹線月台往山陽新幹線改成雙線，夜間列車可停博多綜合車輛所。"
                ),
                Line(
                    english: "Kobe Airport is on the Kansai map, and Japan's airports count their domestic and international passengers apart.",
                    chinese: "京阪神地圖多了神戶機場；日本各機場分開算國內線與國際線旅客。"
                ),
                Line(
                    english: "On the Hong Kong map, the Airport Express bought with or after the Tung Chung Line shares its track west of Tsing Yi, across the Tsing Ma Bridge.",
                    chinese: "香港地圖：有了東涌綫再買機場快綫，青衣以西兩線共用軌道過青馬大橋。"
                ),
                Line(
                    english: "Hong Kong International Airport's terminals and control tower now stand on Hong Kong's 3D map.",
                    chinese: "香港 3D 地圖上有了香港國際機場的客運大樓與控制塔。"
                ),
                Line(
                    english: "The train showcase has four more Kansai trains: the 281 series Haruka, the Osaka Loop Line's 323 series, the Kintetsu 80000 Hinotori and the Nankai 50000 Rapi:t.",
                    chinese: "列車展示多了 281 系 HARUKA、大阪環狀線 323 系、近鐵 80000 系與南海 50000 系。"
                ),
                Line(
                    english: "The JR Kyoto and Kobe Lines now also run the 225 series, and the train showcase has four more Kansai trains: the Keihan 8000, the Hanshin 1000, the 500 series Shinkansen and the 271 series Haruka.",
                    chinese: "JR 京都・神戶線多了 225 系；列車展示多了京阪 8000、阪神 1000、500 系與 271 系 HARUKA。"
                ),
                Line(
                    english: "Kansai Airport, Nankai’s Namba, Shin-Imamiya and Tennoji Stations stand in 3D on the Kansai map.",
                    chinese: "京阪神地圖的關西機場、南海難波、新今宮與天王寺四座車站，3D 裡看得到真實的站房。"
                ),
                Line(
                    english: "Map downloads now go one at a time; one that stops at its start says so and offers Try Again, and Settings says when reinstalling the app is needed.",
                    chinese: "地圖下載改成一次一張；卡在開頭不動會停下並可「再試一次」，需要重裝 App 時設定頁會說明。"
                ),
            ],
            fixes: [
                Line(
                    english: "Mizuho and Sakura through trains no longer get stuck at Kokura or Kagoshima-Chuo, and buying the Sanyo Shinkansen at any hour brings them.",
                    chinese: "瑞穗、櫻花直通車不再卡在小倉或鹿兒島中央，任何時刻買山陽新幹線都有直通車。"
                ),
                Line(
                    english: "Fixed a crash on iPad when tapping the 2D map's (i) attribution button.",
                    chinese: "修正 iPad 點選 2D 地圖右下角「(i)」資料來源按鈕時閃退的問題。"
                ),
            ]
        ),
        // 167: Kansai map opens (decision 1278: flights to Osaka, the Midosuji Line, JR's Kyoto and Kobe Lines and Hankyu's Kyoto Line on sale, Shin-Osaka on three levels 1273, its trains and six landmarks 1274, 99 stations' cab voices 1276, its own tour spots and missions, the map picker's two Japan rows, six-prefecture road levels 1280, KIX/ITM airports 1282, four hero stations 1284), Metal Phase 3B wind/seasons/wetness (1285), Kitakyushu Monorail (1272, 1275), Kumamoto Line B through (1255); lines bought after 04:00 wait for the morning (1270), Kumamoto trams after the Kyushu Shinkansen and Alishan on flat ground (1268), runway-length air routes and 3D stands (1277).
        Entry(
            id: "2026-12-10-167",
            items: [
                Line(
                    english: "Japan's second map, Kansai, is open: open flights from Taiwan to Osaka, then start round Osaka, Kyoto, Kobe, Nara, Otsu or Wakayama.",
                    chinese: "日本第二張地圖「日本・京阪神」開放：開通台灣飛大阪的航線後，可從大阪、京都、神戶等六地開始。"
                ),
                Line(
                    english: "On the Kansai map you can buy Osaka Metro's Midosuji Line, JR's Kyoto and Kobe Lines and Hankyu's Kyoto Line; at Shin-Osaka they cross on three levels.",
                    chinese: "京阪神地圖可以買大阪地鐵御堂筋線、JR 京都・神戶線與阪急京都本線，三線在新大阪立體交會。"
                ),
                Line(
                    english: "Kansai has its own trains, six landmarks such as Osaka Castle and Kiyomizu-dera, and cab announcements for all 99 stations in Japanese and English.",
                    chinese: "京阪神有專屬列車與大阪城、清水寺等六座地標，99 站都有日英雙語車內站名廣播。"
                ),
                Line(
                    english: "Osaka, Shin-Osaka, Kyoto and Hankyu Osaka-Umeda stations join in 3D, with surveyed elevated roads and bridges across Kansai's six prefectures.",
                    chinese: "大阪、新大阪、京都與阪急大阪梅田四座實景 3D 車站上線，六府縣 3D 高架道路與橋梁同步分層顯示。"
                ),
                Line(
                    english: "Kansai International and Osaka Itami airports are now open on the Kansai map: fly between Kansai and Taiwan via KIX, or to Kyushu via Itami.",
                    chinese: "京阪神地圖新增關西國際機場與大阪伊丹機場：關西國際機場可開往返台灣航線，伊丹機場可飛九州國內線。"
                ),
                Line(
                    english: "Kansai has its own scenic spots for the 3D tour and its own exploration missions in the station stamp passport.",
                    chinese: "京阪神有自己的 3D 巡禮景點與車站集章的巡線任務。"
                ),
                Line(
                    english: "The map picker now names Japan's two maps Japan · Kyushu and Japan · Kansai.",
                    chinese: "地圖選單把日本的兩張地圖分成「日本・九州」與「日本・京阪神」。"
                ),
                Line(
                    english: "On the Japan map you can buy the Kitakyushu Monorail from Kokura to Kikugaoka; its trains enter Kokura Station's building and sleep at the Kikugaoka depot.",
                    chinese: "日本地圖可以買北九州單軌電車（小倉到企救丘），列車開進小倉車站大樓，晚上回企救丘基地。"
                ),
                Line(
                    english: "On the Japan map, Kumamoto's Line B trams now run through from Kami-Kumamoto past Karashimacho to Kengunmachi on Line A's track.",
                    chinese: "日本地圖的熊本市電 B 系統現在從上熊本經辛島町直通到健軍町，和 A 系統共用軌道。"
                ),
                Line(
                    english: "3D trees now sway in the breeze and shift leaf colors through the seasons; roofs and roads glisten in rain while staying dry under canopies.",
                    chinese: "3D 樹木會隨微風搖擺並隨四季變換葉色，下雨時屋頂與路面呈現濕潤反光，雨棚與高架下保持乾爽。"
                ),
            ],
            fixes: [
                Line(
                    english: "Trains of a line bought after 04:00 wait where they are for the next morning and are no longer marked stuck; neither are trains standing at a platform overnight.",
                    chinese: "04:00 後買的路線，列車留在原地等隔天首班，不再被標「卡住了」；夜裡停月台的列車也不會。"
                ),
                Line(
                    english: "Kumamoto's trams can be bought after the Kyushu Shinkansen, and the Alishan Forest Railway on flat ground.",
                    chinese: "先買九州新幹線後也能買熊本市電，平坦地形也能買阿里山林業鐵路。"
                ),
                Line(
                    english: "Air routes now look at runway length, so a short island runway is no longer sold large jets, and planes no longer share a stand in 3D.",
                    chinese: "航線會看跑道長度，短跑道的離島機場不再能買大型客機；3D 機坪的飛機也不再停在同一個機位。"
                ),
            ]
        ),
        // 166: Large-save 2D/3D performance & memory relief (decisions 1236, 1239, 1244, 1250, 1254), iOS UI alignment & 3D camera framing shift (1256, 1260, 1261, 1263, 1267), pre-synthesized bilingual station cab announcements & natural system voice selection (1237, 1240), 3D ambient/rail SFX & 4 melody timbres (1243), overseas local place names (1248), vaulted underground stations with sloped glass exits (1241); Hong Kong 2D basemap sea seams & island labels (1252), Kagoshima City Tram evening peak departure (1258), 3D manual-drive view menu & Japan pack 2D reload (1238, 1242).
        Entry(
            id: "2026-12-09-166",
            items: [
                Line(
                    english: "Large saves stall far less at 6000× when selecting stations or lines, and 3D draws far-off streets more lightly for smoother, steadier rides.",
                    chinese: "上百站大存檔在平面 6000× 選站選線大幅減少卡頓與記憶體用量，3D 跟車遠景建築更省資源、切換進出更穩定。"
                ),
                Line(
                    english: "Refreshed the HUD, economy panel, build rail, follow bar and Settings appearance cards; opening a panel in 3D gently shifts the camera aside.",
                    chinese: "介面全面整理：精簡底部建造列、翻新經濟面板與跟車列、設定新增外觀卡片，在 3D 開面板時鏡頭會自動平滑讓位。"
                ),
                Line(
                    english: "Cab announcements now play pre-synthesized local and English station names across Taiwan, Kyushu, Hong Kong and Rovaniemi, avoiding robotic voices.",
                    chinese: "車內廣播新增台灣、九州、香港與羅瓦涅米全真實車站雙語自然站名語音，避開機械合成音並支援來電中斷後自動復原。"
                ),
                Line(
                    english: "3D routes add landscape ambience, tunnel, crossing and curve rail SFX, and four shared melody voices selectable in Settings.",
                    chinese: "3D 地圖新增路線自然音景、隧道／平交道／彎道鐵道音效，設定頁可切換四款旋律與提示音音色。"
                ),
                Line(
                    english: "Hong Kong, Lapland and Kyushu maps now show real local districts and place names for current location, station naming and city requests.",
                    chinese: "香港、拉普蘭與九州實景地圖新增在地行政區與聚落地名，用於目前位置顯示、車站命名與城市委託。"
                ),
                Line(
                    english: "Underground stations now feature vaulted concourses, B1/B2 escalators and glass street exits fitted cleanly to sloped terrain.",
                    chinese: "地下車站改採圓拱月台與 B1/B2 穿堂電扶梯零件組，地面出口升級為依斜坡貼地開孔的玻璃雨遮亭。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed square sea seams and repeated island labels on Hong Kong's 2D base map (takes effect once the Hong Kong map pack updates).",
                    chinese: "修正香港 2D 底圖維多利亞港與南丫島一帶的海面方塊接縫與島名重複問題（更新香港地圖包後生效）。"
                ),
                Line(
                    english: "Kagoshima City Tram Route 2 under realistic rules now departs Korimoto on schedule during the evening peak.",
                    chinese: "修正鹿兒島市電在寫實規則下，傍晚尖峰 2 系統自郡元發車的班次延誤，使班距更貼近時刻表。"
                ),
                Line(
                    english: "Fixed the 3D manual-driving view menu flickering on FPS updates, improved high-speed location labels, and fixed 2D map reload after deleting a Japan pack.",
                    chinese: "修正 3D 手駕視角選單閃爍跳頂、高鐵跟車改顯示車站與雙語鄉鎮，並修好刪掉日本縣份包未重開時 2D 底圖無法重載。"
                ),
            ]
        ),
        // 165: 5-language cab announcements shared audio pack (87 common phrases + device voice for station names), Japan prefecture-split on-demand map packs, default 3D start for real-world maps, Sasebo station, 3D camera tunnel guard / near-lens tree fade / two-stage map jump, realistic manual drive physics + WSP + ATS-P + predicted stop, Taiwan peak rush-hour simulation speedup (decision 1235); 3D live build entity refresh at 6000x.
        Entry(
            id: "2026-12-08-165",
            items: [
                Line(
                    english: "Cabin announcements now speak common phrases in natural recorded voices in each region's language and English, with station names read by your device's best voice.",
                    chinese: "車內廣播常用句改採預錄自然語音（當地語言加英語，帶車廂喇叭音色與停頓），站名仍採裝置最佳語音。"
                ),
                Line(
                    english: "The Japan map now downloads only the Fukuoka base pack first; other prefectures download on demand and can be managed separately in Settings.",
                    chinese: "日本地圖改為福岡基礎包加 7 縣分區按需下載，設定中可個別下載或刪除各縣。"
                ),
                Line(
                    english: "Real-world maps now open directly in 3D by default (tutorials and blank maps stay in 2D; toggleable in Settings).",
                    chinese: "實景地圖現在預設直接以 3D 視角開局（教學與空白地圖維持 2D，可在設定切換）。"
                ),
                Line(
                    english: "Sasebo Station on Kyushu's map now has its own 3D station building and elevated platforms.",
                    chinese: "九州地圖的佐世保車站現在有了專屬 3D 站體與高架月台。"
                ),
                Line(
                    english: "In the 3D map, the camera following a train stays inside the tunnel instead of cutting through the hill, trees right in front of the lens get out of the way, and a long jump across the map turns first and then comes down.",
                    chinese: "3D 跟車進隧道不再穿山，貼在鏡頭前的樹會讓開；跨地圖飛鏡先轉向再下降，遠處的畫面也不再抖動。"
                ),
                Line(
                    english: "Manual driving now models traction curves, drag and grades, rain/snow wheel slip, ATS-P speed protection and a predicted stop pointer.",
                    chinese: "手動駕駛新增擬真牽引、阻力坡度與雨雪空轉滑走，加上 ATS-P 保護與停車位置預測指標。"
                ),
                Line(
                    english: "Large-map simulation speeds up by up to a third at peak rush hour with identical timetables, routes and saves.",
                    chinese: "大地圖尖峰時段模擬運算再提速最高約三分之一，時刻表、行車路線與存檔結果完全不變。"
                ),
            ],
            fixes: [
                Line(
                    english: "Tracks, stations and buildings placed in 3D now appear right away even while running at 6000× speed or expanding into new cities.",
                    chinese: "在 3D 地圖高倍速鋪軌、設站或造鎮時，軌道與建物不再卡在藍色預覽，建好立即顯示實體模型。"
                ),
            ]
        ),
        // 164: 7 Kyushu stations (Tosu, Kagoshima-Chuo, Nagasaki, Oita, Saga, Miyazaki, Beppu), 17 Kyushu/Yamaguchi rail lines aligned + 140+ bridges, 4-country surveyed 3D road levels (TW/JP/HK/FI), 3D Metal rendering modernization & crowd trim, 3D camera feel & aircraft flare, 6-aircraft civil family, 1/2/4-track station templates & 60x slowdown guardrail, nature trees/shrubs, Japanese kei cars, 5 original 3/4 melody presets; elevated shadows & sloped station plinth (Beppu), HK SIL/TCL depot leads, map pack update refetch, Hashimoto depot alignment.
        Entry(
            id: "2026-12-08-164",
            items: [
                Line(
                    english: "Tosu, Kagoshima-Chuo, Nagasaki, Oita, Saga, Miyazaki and Beppu stations on Kyushu's map now have their own 3D buildings and platforms.",
                    chinese: "九州地圖的鳥栖、鹿兒島中央、長崎、大分、佐賀、宮崎與別府 7 座車站換上專屬 3D 站體與月台。"
                ),
                Line(
                    english: "All 17 Kyushu and Yamaguchi railway lines now align with surveyed rail centrelines and recover over 140 missing bridges.",
                    chinese: "九州與山口 17 條鐵道與市電全面對齊國土地理院實測中心線，並補回逾 140 座漏標橋梁。"
                ),
                Line(
                    english: "3D roads across Taiwan, Kyushu, Hong Kong and Rovaniemi now follow surveyed ground elevations for smoother hillsides and fewer floating roads.",
                    chinese: "台灣、九州、香港與羅瓦涅米四地 3D 道路全面接軌實測高程，山坡起伏更平順、減少道路懸空或埋地。"
                ),
                Line(
                    english: "Major 3D Metal rendering upgrade with specialized shaders, pipeline cache, GPU batching and FP16 lighting for smoother, cooler play.",
                    chinese: "3D 地圖 Metal 繪圖全面升級：特化著色器、管線快取、GPU 批次與省電著色，畫面更流暢、發熱更低。"
                ),
                Line(
                    english: "3D map panning compensates for oblique tilt, train cameras gently bank into curves, aircraft land with a smooth flare and tight take-off tracking, and station crowds stay clear of tracks.",
                    chinese: "3D 地圖斜視拖曳加入透視補償，列車過彎柔和微傾，航機起降自然平飄與緊貼跟隨，並全面強化軌道與月台行人淨空。"
                ),
                Line(
                    english: "Trimmed 3D background street crowds and halved them at 60×+ speed to reduce heat and save headroom while keeping all trains and buses.",
                    chinese: "適度精簡 3D 街道背景人車密度，高倍速時自動再減量，保留火車與公車並降低發熱、留出更多效能空間。"
                ),
                Line(
                    english: "Airports now host a 100-seat regional jet and a long-haul wide-body jet, and all six civil aircraft feature sculpted noses with six-pane windshields.",
                    chinese: "機場新增百座區域噴射客機與長程大型廣體客機，全系列六款客機同步升級圓順機鼻與六片獨立駕駛艙風擋。"
                ),
                Line(
                    english: "Pick 1-, 2- or 4-track station templates with toggleable crossovers, and get automatic slowdown to 10× when 60×+ runs into stuck trains or full stations.",
                    chinese: "建站支援 1／2／4 股直站模板與前後渡線開關；60× 以上遇列車卡住、客滿或資金危機自動降速到 10×。"
                ),
                Line(
                    english: "Cherry blossom, ginkgo, zelkova, spruce, cypress, palm trees, and flowering shrubs now enrich streets, stations, and hills.",
                    chinese: "街道、站前與山林新增櫻花、銀杏、闊葉樹、雲杉、柏樹、棕櫚與花叢灌木。"
                ),
                Line(
                    english: "Japanese tall-box kei wagons and kei trucks now drive along roads on Japan maps.",
                    chinese: "日本地圖的道路多了方盒輕自動車與輕型貨卡行駛。"
                ),
                Line(
                    english: "Five original 3/4 departure melody presets are now in the Melody Workshop and Sound Hub to preview, customize, or share.",
                    chinese: "旋律工作坊與聲音中樞新增五組原創 3/4 發車旋律預設，可直接套用、試聽與複製分享碼。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed floating shadows beneath trains on viaducts and bridges, and added sloped coastal plinths so elevated stations like Beppu sit flush with the ground.",
                    chinese: "修正高架與橋樑列車地面陰影懸空，並為斜坡高架站（如別府站）補上台基讓一樓齊地不埋坡。"
                ),
                Line(
                    english: "Hong Kong's South Island Line and Tung Chung Line depot leads no longer hold up outgoing morning trains or overnight stabling.",
                    chinese: "修正香港南港島綫與東涌綫車廠出入軌空車占位，收班回庫與早班出庫不再受阻。"
                ),
                Line(
                    english: "Map pack updates now refetch cleanly when a newer pack is published and show clear progress when replacing an older version.",
                    chinese: "修正地圖包新版釋出後的重新下載流程，更新舊版地圖包時狀態顯示更清楚。"
                ),
                Line(
                    english: "Aligned Fukuoka Subway Nanakuma Line's Hashimoto Depot with the surveyed west track so buying the line with its depot connects cleanly.",
                    chinese: "福岡市地下鐵七隈線橋本車輛基地對齊實測西端路線，連同基地購入路線接軌更順暢。"
                ),
            ]
        ),
        // 163: 3D cab view, cab announcements, Sound Hub & Melody Workshop, train sim audio pack, CT273 steam rods, freight export & storage rent, Kokura, Kurume & Takeo-Onsen stations, Penny's Bay station & hotels, Kamō no Ōkusu & Queen Victoria statue, waterfowl, Kyushu flush tram rails, smooth roads & Hong Kong retaining walls, iPad bottom drawer, busy Taiwan & Hong Kong simulation speedup; cab pronunciation, city bus far from stations, 1x follow speed feel, Kagoshima tram depot, 3D city build cyan box, 4 landmarks aligned.
        Entry(
            id: "2026-12-06-163",
            items: [
                Line(
                    english: "Follow any train from inside a 3D cab with six train-matched interiors, raindrops and wipers on the glass, and a clean-view toggle.",
                    chinese: "列車跟車加入 3D 駕駛室視角，依車種切換六款駕駛台，雨天有雨滴與雨刷，也能一鍵切回純淨視野。"
                ),
                Line(
                    english: "Hear voice cabin announcements for next stops, transfers and terminal arrivals while following or driving trains at 1× or 10×.",
                    chinese: "一倍與十倍速跟車或手動駕駛時加入車內廣播，自動播報下一站、轉乘與終點站，並可隨時靜音。"
                ),
                Line(
                    english: "The Melody Workshop becomes a Sound Hub: set 1-bar cab announcement chimes, separate outbound and inbound line melodies, and trade melodies with offline share codes.",
                    chinese: "旋律工作坊升級聲音中樞：可設路線去返程發車雙曲、車內廣播 1 小節提示音，並用純文字分享碼交換旋律。"
                ),
                Line(
                    english: "Manual drive adds notch clicks and air brake hiss, trains gain steel bridge rumble, door locks and passing wind, cabs muffle rain, and stations hum with crowd murmur.",
                    chinese: "手動駕駛加入段位喀噠與氣軔排氣聲，補齊鐵橋轟鳴、會車風壓、關門鎖與駕駛室雨聲，進站時伴隨月台人聲。"
                ),
                Line(
                    english: "The Midsummer Formosa CT273 steam locomotive now animates its driving rods and valve gear in sync with speed, puffing gentle smoke at idle and steam plumes underway.",
                    chinese: "仲夏寶島號 CT273 蒸汽機車新增隨車速律動的連桿與閥動機構，停車冒輕煙，行駛時噴出陣陣蒸汽。"
                ),
                Line(
                    english: "Freight trains can sell cargo outside: what they bring to a freight yard at an outside connection earns a price per ton on top of its fare, up to a daily limit. Building materials left unused at a station now pay a small storage rent.",
                    chinese: "貨運列車把貨送到外地連絡站的貨運場，運費之外還能賣到外地（每天有上限）；車站堆著沒用的建材要付一點倉租。"
                ),
                Line(
                    english: "Kokura Station in Kyushu now has its Shinkansen and monorail concourse, with surface local platforms below.",
                    chinese: "九州小倉站換上新幹線與單軌貫穿的實景高架站房，地面在來線月台依然齊全。"
                ),
                Line(
                    english: "Kurume Station on the Japan map now has its curved-glass Shinkansen viaduct hall and twin red-brick arched entrances.",
                    chinese: "九州久留米站換上九州新幹線曲面玻璃高架站房，以及東西兩側紅磚拱門樓。"
                ),
                Line(
                    english: "Takeo-Onsen Station on the Japan map now has its Nishi-Kyushu Shinkansen viaduct hall and north-side red-brick gate.",
                    chinese: "九州武雄溫泉站換上西九州新幹線高架站房，以及北口紅磚樓門。"
                ),
                Line(
                    english: "Hong Kong's Penny's Bay branch line terminus now has its Victorian iron-and-glass station hall beside the fairy-tale park.",
                    chinese: "香港大嶼山竹篙灣支綫終點站換上維多利亞風格鑄鐵玻璃站房。"
                ),
                Line(
                    english: "Hong Kong's Penny's Bay waterfront now has three resort hotels beside the fairy-tale park: Victorian, expedition courtyard and modern Art Deco.",
                    chinese: "香港大嶼山竹篙灣海濱新增三座度假酒店：維多利亞、探險庭院與現代海濱風格。"
                ),
                Line(
                    english: "Kagoshima's Kamō Hachiman Shrine now has the giant camphor tree Kamō no Ōkusu, and Hong Kong's Victoria Park the seated bronze statue of Queen Victoria.",
                    chinese: "鹿兒島蒲生八幡神社新增巨樹「蒲生的大楠」，香港維多利亞公園新增維多利亞女王銅像。"
                ),
                Line(
                    english: "Mallard ducks and mute swan families now glide across lakes, park ponds and quiet harbours.",
                    chinese: "湖泊、公園水池與平靜港灣多了綠頭鴨群與天鵝家族悠游水面。"
                ),
                Line(
                    english: "In Kumamoto, Nagasaki and Kagoshima, street-tram rails now sit flush with the road, with trams, stops and wires following the surface; owned lines update automatically.",
                    chinese: "熊本、長崎、鹿兒島市電鋼軌嵌進路面與馬路齊平，電車、電停與架空線貼齊路面，已買路線自動套用。"
                ),
                Line(
                    english: "Roads across every map rise and fall more smoothly, and Hong Kong's hillside streets follow surveyed levels with retaining walls along steep cuts.",
                    chinese: "各地圖道路起伏更平順；香港山坡道路照實測高度鋪設，切入斜坡處加上擋土牆。"
                ),
                Line(
                    english: "In narrow windows on iPad, the side panel turns into a bottom drawer so the map is no longer squeezed.",
                    chinese: "iPad 窄視窗模式下，側邊面板改為底部抽屜，地圖不再被擠窄。"
                ),
                Line(
                    english: "Busy Taiwan and Hong Kong networks simulate about a third faster, making high-speed play smoother.",
                    chinese: "台灣與香港大地圖多車尖峰運算提速約三成，高倍速行駛與操作更流暢。"
                ),
            ],
            fixes: [
                Line(
                    english: "Improved cabin announcement pronunciation for station names across Taiwan, Hong Kong, Kyushu and Lapland.",
                    chinese: "修正台灣、香港、九州與拉普蘭四區站名的車內廣播發音，播報更準確。"
                ),
                Line(
                    english: "City buses can be opened on streets far from any station again, on the Japan map too.",
                    chinese: "離車站很遠的路面也能開市區公車了，日本地圖一起修好。"
                ),
                Line(
                    english: "Following a train at 1×, the camera now comes in close at ordinary train speeds, and for timetable trains you have not bought too.",
                    chinese: "一倍速跟車時，一般列車的速度鏡頭就會拉近，還沒買下的時刻表列車也一樣。"
                ),
                Line(
                    english: "With realistic rules, the Kagoshima tram no longer jams beside its depot at night, and its first trams of the morning leave on time.",
                    chinese: "寫實規則下，鹿兒島市電晚上不再卡在車庫口，清晨的班次準時發車。"
                ),
                Line(
                    english: "Placing buildings in 3D far from where you opened the 3D map no longer gets stuck as a cyan box, and appears right away.",
                    chinese: "在離 3D 開啟位置很遠的街區造鎮時，建物不再卡成半透明青色方塊，蓋好馬上長出實體建築。"
                ),
                Line(
                    english: "Taichung Station, the Taiwan Provincial City God Temple, the Omura depot office and Fenqihu Station now sit where and how they really do.",
                    chinese: "臺中車站、臺灣省城隍廟、大村車輛基地辦公室與奮起湖車站，擺放位置與方向對齊實景。"
                ),
            ]
        ),
        // 162: buses (five kinds, peak and night headways, subsidies, satisfaction, road events), Tateno switchback, Hohi locals KiHa 200/220, Alishan push-pull and signal stations, real-line first/last trains, follow-camera speed feel, Kameyama statue, landmark woods, park, seaside and civic kits, Changhua roundhouse, HKCEC, Taichung and Nangang stations, credits; Japan map 99%, Nanakuma, Kumamoto and Kagoshima mornings, Yilan simple, landmarks on slopes, Alishan 66‰, mountain follow.
        Entry(
            id: "2026-12-05-162",
            items: [
                Line(
                    english: "Bus routes can now run five kinds of bus, from minibuses and standard buses to electric, articulated and intercity coaches, each with its own seats, speed and running cost; pick one on the route's panel.",
                    chinese: "公車路線可選五種車：小巴、標準、電動、雙節與城際客運，各有座位、速度與營運費，在路線面板裡換。"
                ),
                Line(
                    english: "Buses can run different headways at the peaks, off-peak and at night, or stop overnight, and rural and rail-feeder routes get a subsidy toward their losses.",
                    chinese: "公車可分尖峰、離峰、夜間設班距，夜間也能停駛；偏鄉與鐵路接駁路線虧損時可拿營運補貼。"
                ),
                Line(
                    english: "In new games, each bus route has a daily satisfaction score that nudges its riders up or down, and road works, fuel prices and car-free days come and go.",
                    chinese: "新遊戲中公車路線每天有滿意度，會讓乘客增減；也會遇到道路施工、油電價波動與無車日。"
                ),
                Line(
                    english: "The Hohi Line climbs out of Tateno by its real switchback: trains reverse at Tateno and again on the turnback track above it, instead of going round two loops.",
                    chinese: "豐肥本線在立野照真實的 Z 字折返爬山：列車在立野倒車一次、在上面的折返線再倒車一次，不再繞兩個迴圈。"
                ),
                Line(
                    english: "The Hohi Line now runs ten local trains a day east of Miyaji, drawn as JR Kyushu's red KiHa 200 and KiHa 220 railcars, which also join the train showcase.",
                    chinese: "豐肥本線宮地以東每天多十班普通車，畫成 JR 九州的紅色キハ200、キハ220，列車展示也看得到。"
                ),
                Line(
                    english: "On the Alishan Forest Railway, the locomotive now stays at the same end of the train through each zigzag, pushing uphill and pulling downhill as the real one does, instead of the whole train flipping round.",
                    chinese: "阿里山林鐵過之字形折返時，機車留在同一端，和真的一樣上山推、下山拉，不再整列掉頭。"
                ),
                Line(
                    english: "Signal stations: on the Alishan Forest Railway, trains now stop at Diyi Fendao and Dier Fendao only to reverse up the zigzag, as the real ones do, with no one getting on or off. They show as small diamonds on the map.",
                    chinese: "號誌站：阿里山林鐵的第一分道、第二分道和真的一樣，列車只停車倒車爬上之字形，乘客不上下車；地圖上是小菱形。"
                ),
                Line(
                    english: "A line with a real timetable can now leave out its earliest and latest trains; the trains it keeps run at their real times.",
                    chinese: "照真實時刻表的路線，也能不開最早或最晚的班次，留下的班次照真實時刻行駛。"
                ),
                Line(
                    english: "Following a train from behind or from the side, the camera now comes closer and wider the faster it goes, so the ground rushes past at speed. Reduce Motion turns this off.",
                    chinese: "從後方或旁邊跟車時，車越快鏡頭越近越廣，速度感更明顯；開「減少動態效果」就不會。"
                ),
                Line(
                    english: "Fukuoka's Higashi Park now has the statue of the Retired Emperor Kameyama on its granite base, facing Hakata Bay.",
                    chinese: "福岡東公園立起龜山上皇像，站在方石台座上望向博多灣。"
                ),
                Line(
                    english: "Eight landmarks now stand among their own woods: Yūtoku Inari, Usa Jingū, Rurikō-ji, Karatsu Castle and Munakata Taisha in Japan, and the Ci'en Pagoda, Zhinan Temple and the Wenwu Temple in Taiwan.",
                    chinese: "八座地標周圍多了樹林：祐德稻荷、宇佐神宮、瑠璃光寺、唐津城、宗像大社，與慈恩塔、指南宮、文武廟。"
                ),
                Line(
                    english: "City parks have a new pavilion with upturned eaves and a new slide, and now have benches and trees.",
                    chinese: "城市公園換上飛簷涼亭與新溜滑梯，也多了長椅和樹。"
                ),
                Line(
                    english: "Fishing harbours and marinas have a new auction shed and lighthouse, with fishing boats, a yacht club and sailing boats, at your piers too.",
                    chinese: "漁港與遊艇港換上新拍賣棚與燈塔，碼頭多了漁船、遊艇會所與帆船。"
                ),
                Line(
                    english: "City clinics have a new building with a white cross on blue, and some civic lots now hold a community centre with a tiled roof and a porch.",
                    chinese: "城市診所換上藍底白十字的新建築，部分公共地塊多了陶瓦屋頂、有前廊的社區活動中心。"
                ),
                Line(
                    english: "The Changhua roundhouse is rebuilt to match the real one, its twelve tracks and turntable where they really are.",
                    chinese: "彰化扇形車庫照實景重建，十二股道與轉車台在真實位置。"
                ),
                Line(
                    english: "Hong Kong's Convention and Exhibition Centre has a touched-up model.",
                    chinese: "香港會議展覽中心換上修整版的模型。"
                ),
                Line(
                    english: "Taichung Station's elevated building and Nangang Station with its twin towers and C building have new models that match the real ones.",
                    chinese: "臺中車站高架新站與南港車站（含 A、B 雙塔與 C 棟）換上照實景做的新模型。"
                ),
                Line(
                    english: "The data sources page no longer lists the author's own models.",
                    chinese: "資料來源頁不再列出作者自己做的模型。"
                ),
            ],
            fixes: [
                Line(
                    english: "After an update, the Japan map's download no longer stays at 99%: the start screen follows it and says when the map is ready.",
                    chinese: "更新後日本地圖下載不再停在 99%：首頁會跟著進度更新，下載好就告訴你。"
                ),
                Line(
                    english: "On the Japan map, the Fukuoka subway Nanakuma Line keeps to its timetable after the rush hours.",
                    chinese: "日本地圖的福岡地鐵七隈線，尖峰過後不再整批誤點。"
                ),
                Line(
                    english: "On the Japan map, the Kumamoto tram no longer leaves Kengunmachi without a tram for half an hour in the morning.",
                    chinese: "日本地圖的熊本市電，早上健軍町不再半小時等不到電車。"
                ),
                Line(
                    english: "Under realistic rules, Kyushu Shinkansen trains no longer get stuck at Kagoshima-Chuo at dawn, and the Kagoshima tram's line 2 sends out its early trams.",
                    chinese: "寫實規則下，九州新幹線清晨不再卡在鹿兒島中央；鹿兒島市電 2 系統清晨的車照常發出。"
                ),
                Line(
                    english: "On the TRA Yilan Line under simple rules, fewer trains are missed or leave the depot late.",
                    chinese: "宜蘭線在簡易規則下，沒發與出庫誤點的班次變少。"
                ),
                Line(
                    english: "Landmarks on sloping ground no longer sink into it: the Bungo-Mori and Changhua roundhouses, Taipei 101, Taipei and Kaohsiung stations, Hong Kong's convention centre and more, and civic buildings on slopes too.",
                    chinese: "斜坡上的地標不再陷進地裡：豐後森與彰化的扇形車庫、台北 101、台北與高雄車站、香港會展等，坡地公共建築也是。"
                ),
                Line(
                    english: "The Alishan Forest Railway now stays within its steepest grade all the way to Alishan, and Pingzhena's platform no longer sits in a tunnel.",
                    chinese: "阿里山林鐵一路照陡坡上限爬到阿里山站，屏遮那月台不再埋在隧道裡。"
                ),
                Line(
                    english: "Following a train from the cab at ten times speed on mountain lines such as the Hohi Line runs more smoothly.",
                    chinese: "在豐肥本線等山線用駕駛室視角 10 倍速跟車更順。"
                ),
            ]
        ),
        // 161: Oita and Miyazaki, playable 3D map, Alishan Forest Railway, fare classes, Hohi and Nippo lines, JR Kyushu 815/883/KiHa 185, Mizuho/Sakura through, Kyushu and Yamaguchi landmarks, Saigo statue, TRA and KLRT models, Yilan expresses, line hours, blocked-line reasons, window side, city kit and roofs, crossings and cranes, snow music; map pack update, depot turnout, Fukuoka/Kumamoto, HSR blank, older iPhones, HSBC.
        Entry(
            id: "2026-12-04-161",
            items: [
                Line(
                    english: "The Japan map now covers all of Kyushu with Oita and Miyazaki prefectures: two new starts, two airports and 20 sights, from Beppu's hot springs to Takachiho Gorge and Aoshima.",
                    chinese: "日本地圖加入大分、宮崎兩縣，九州到齊：可從大分、宮崎開局，新增兩座機場與別府、高千穗峽、青島等 20 個景點。"
                ),
                Line(
                    english: "You can now run your railway from the 3D map: tap a train to follow it, and lay track, place stations, build the city and open Lines and Finances without going back to the flat map.",
                    chinese: "3D 地圖可以直接經營：點列車就跟車，鋪軌、設站、造鎮、路線與財務都不用切回平面地圖。"
                ),
                Line(
                    english: "The Alishan Forest Railway is on sale on the Taiwan map, its trains reversing up three switchbacks where the real ones are.",
                    chinese: "台灣地圖可以買阿里山林鐵，第一分道、第二分道、神木三處之字形照真實位置倒車折返。"
                ),
                Line(
                    english: "Each train model now has its own fare and room: commuter trains crowd in more riders at the ordinary fare, expresses and sightseeing trains charge more for fewer seats. The showroom card and the line page show both; trains you already own run as before.",
                    chinese: "每款車有自己的票價與滿載上限：通勤車擠得多、票價照舊，對號與觀光列車票貴人少。型錄與路線頁看得到；已有的車照舊。"
                ),
                Line(
                    english: "The Hohi Line from Kumamoto over Aso to Oita is on sale on the Japan map, its Kyushu Odan Limited Express run by the red KiHa 185, with the ASO BOY! too.",
                    chinese: "日本地圖可以買豐肥本線（熊本經阿蘇到大分），九州橫斷特急由紅色キハ185 行駛，也有 ASO BOY!。"
                ),
                Line(
                    english: "The Nippo Line from Kokura to Oita and on to Miyazaki Airport is on sale on the Japan map, run by the Sonic, the Nichirin and the Hyuga.",
                    chinese: "日本地圖可以買日豐本線（小倉到大分，再到宮崎機場），由音速號、日輪號與日向號行駛。"
                ),
                Line(
                    english: "The train showcase has three more JR Kyushu trains: the 815 series local train, the blue 883 series Sonic and the red KiHa 185.",
                    chinese: "列車展示多三款 JR 九州車：815 系、883 系音速號與紅色キハ185。"
                ),
                Line(
                    english: "The Mizuho and Sakura now run their real timetable from Kagoshima-Chuo through Hakata to Kokura, no longer stopping short at Kumamoto.",
                    chinese: "瑞穗與櫻花照真實時刻從鹿兒島中央經博多開到小倉，不再只開到熊本。"
                ),
                Line(
                    english: "On the Japan map, Beppu Tower, the upper shrine of Usa Jingū, Miyazaki's Prefectural Office, Aoshima Shrine, the Takachiho Bridge and the Bungo-Mori roundhouse now stand.",
                    chinese: "日本地圖多了別府塔、宇佐神宮上宮、宮崎縣廳本館、青島神社、高千穗鐵橋與豐後森機關庫。"
                ),
                Line(
                    english: "On the Japan map, Yamaguchi now has Kintai Bridge, the Rurikō-ji pagoda, the Kanmon Bridge, Kaikyo Yume Tower and Akama Shrine's sea gate with komainu and stone lanterns at its steps.",
                    chinese: "日本地圖的山口多了錦帶橋、瑠璃光寺五重塔、關門橋、海峽夢塔，和石階下有狛犬與石燈籠的赤間神宮水天門。"
                ),
                Line(
                    english: "On the Japan map, Kagoshima now has the statue of Saigō Takamori at the foot of Shiroyama.",
                    chinese: "日本地圖的鹿兒島多了城山腳下的西鄉隆盛銅像。"
                ),
                Line(
                    english: "The E500 locomotive and the Chu-Kuang coaches look like the real ones, cream above and orange below, and the Ming-Ri sightseeing train is now hauled by an E500 in its charcoal and orange.",
                    chinese: "E500 電力機車與莒光號客車照實車重畫（上米色、下橘紅）；鳴日號改由 E500 牽引，客車換成深炭灰配橘。"
                ),
                Line(
                    english: "The EMU3000, the push-pull Tze-Chiang's E1000, the R100 and R200, the Breezy Blue and the Kaohsiung light rail's two trains look like the real ones, and the E200's cab has rounded corners.",
                    chinese: "EMU3000、E1000、R100、R200、藍皮解憂號與高雄輕軌兩款電車照實車重畫，E200 車頭改圓角。"
                ),
                Line(
                    english: "On the TRA Yilan Line, limited expresses run as their own trains: the EMU3000, Puyuma, Taroko, push-pull and DR3100 Tze-Chiang, and the Chu-Kuang. Local trains are as before.",
                    chinese: "宜蘭線的對號列車改用各自的車：EMU3000、普悠瑪、太魯閣、推拉式與柴聯自強、莒光；區間車照舊。"
                ),
                Line(
                    english: "A built line's first and last train can now be moved in Lines, ten minutes at a time.",
                    chinese: "路線建好後，也能在「路線」裡調首班車和末班車，每次 10 分鐘。"
                ),
                Line(
                    english: "When trains cannot run part of a line, its page now says why and what to do, and Show me takes you to the spot.",
                    chinese: "路線有一段列車開不過去時，路線頁會說原因與怎麼修，按「帶我去看」直接到卡住的地方。"
                ),
                Line(
                    english: "Following a train, tap Window again to look out of the other side.",
                    chinese: "跟隨列車時，車窗視角再點一次「車窗」就換看另一側。"
                ),
                Line(
                    english: "Up close, the city's own schools, clinics, fire stations and factory yards have detailed buildings, and Taiwanese towns show tin rooms on their roofs and pitched roofs on low houses.",
                    chinese: "城市的學校、診所、消防隊與貨場換成細緻建築；台灣城鎮的屋頂有了頂樓加蓋與斜屋頂。"
                ),
                Line(
                    english: "Level-crossing lamps flash, freight-yard gantry cranes move, and the snowy Finland music has new harmonies.",
                    chinese: "平交道警示燈會閃、貨場門式吊車會動；芬蘭雪國的背景音樂重寫和聲，更好聽。"
                ),
            ],
            fixes: [
                Line(
                    english: "A map whose new version is out now updates by itself, and Settings shows an Update button for it.",
                    chinese: "地圖有新版時會自己更新，設定裡也多了「更新」按鈕。"
                ),
                Line(
                    english: "Under realistic rules, a non-stop train far down the line no longer holds up trains leaving a depot ahead of it, so Kyushu Shinkansen, High Speed Rail and Yilan Line trains run closer to time.",
                    chinese: "寫實規則下，遠方的直達車不再擋住前方機廠的出庫車，九州新幹線、高鐵與宜蘭線的班次更準點。"
                ),
                Line(
                    english: "The Fukuoka subway's Kuko and Hakozaki lines no longer queue late before their termini, and Kumamoto trams no longer get stuck going back to the depot in the morning.",
                    chinese: "福岡地下鐵空港線、箱崎線不再在終點前排隊誤點；熊本市電早上回車庫不再卡住。"
                ),
                Line(
                    english: "Following a High Speed Rail train at ten times speed no longer shows a wide blank ahead, and newly loaded city blocks on the 3D map fade in instead of popping up.",
                    chinese: "高鐵 10 倍速跟車時前方不再一片空白；3D 地圖新載入的街區會慢慢浮現，不再突然跳出。"
                ),
                Line(
                    english: "On older iPhones the 3D map runs more smoothly and uses less battery.",
                    chinese: "較舊的 iPhone 上，3D 地圖更順也更省電。"
                ),
                Line(
                    english: "Hong Kong's HSBC Main Building has a touched-up model.",
                    chinese: "香港滙豐總行大廈換上修整版的模型。"
                ),
            ]
        ),
        // 160: Kagoshima tram, Kyushu trams and sightseeing trains, Nagasaki landmarks, Yamaguchi, Sanyo Shinkansen to Shin-Iwakuni, Ocean Park rides, Taipei light rail/MRT models, Japan map on demand; launch crash, catalog purchase, garage card, Yilan evening, landmark night windows, Puyuma roof.
        Entry(
            id: "2026-12-03-160",
            items: [
                Line(
                    english: "The Kagoshima tram's Routes 1 and 2 are on sale together on the Japan map, running to their real timetable from their own depots.",
                    chinese: "日本地圖可以一起買鹿兒島市電 1、2 系統，電車照真實時刻表從自己的車庫出發。"
                ),
                Line(
                    english: "Nagasaki's and Kagoshima's trams are now their own types, and the garage has three Kyushu sightseeing trains, ASO BOY! among them.",
                    chinese: "長崎、鹿兒島的電車換成各自的車款，車庫多了由布院之森、指宿之玉手箱、ASO BOY! 三列觀光列車。"
                ),
                Line(
                    english: "On the Japan map, Nagasaki now has Megane Bridge, Dejima's Front Gate and its bridge, the Peace Statue, the Fountain of Peace and the Mount Inasa observatory.",
                    chinese: "日本地圖的長崎多了眼鏡橋、出島表門橋、平和祈念像、平和之泉和稻佐山展望台。"
                ),
                Line(
                    english: "The Japan map now reaches Yamaguchi Prefecture, with a Shimonoseki start, two airports and 20 more sights, from the Kanmon Strait to Hagi and the Kintai Bridge.",
                    chinese: "日本地圖延伸到山口縣，可從下關開局，新增山口宇部、岩國兩座機場與關門海峽、萩、錦帶橋等 20 個景點。"
                ),
                Line(
                    english: "With realistic rules, the Sanyo Shinkansen on the Japan map now runs from Hakata through Yamaguchi to Shin-Iwakuni.",
                    chinese: "寫實規則的日本地圖，山陽新幹線延伸經山口縣到新岩國。"
                ),
                Line(
                    english: "Ocean Park on the Hong Kong map now has its theatre, water slides, roller coaster, pirate ship and spinning rides, and its buildings wear the park's colours.",
                    chinese: "香港地圖的海洋公園多了海洋劇場、水上樂園滑梯、雲霄飛車、海盜船和旋轉遊樂設施，園內建築換上園區配色。"
                ),
                Line(
                    english: "The Danhai and Ankeng light rail, Wenhu line and Taoyuan Airport MRT trains are redrawn from photographs.",
                    chinese: "淡海、安坑輕軌、文湖線與桃園機場捷運的列車照實車重畫。"
                ),
                Line(
                    english: "The Japan map (about 210 MB) no longer downloads with the app: it downloads when its flights open or you first pick it. One already on your device stays.",
                    chinese: "日本地圖（約 210 MB）不再隨 App 下載：開航或第一次選它時才下載，已下載的照用。"
                ),
            ],
            fixes: [
                Line(
                    english: "The game no longer closes by itself shortly after opening while a map downloads.",
                    chinese: "修好地圖下載時，開遊戲十幾秒後會自己關掉的問題。"
                ),
                Line(
                    english: "When a line has no trains yet, buying from the train catalog puts them in service at once, and the station hint no longer covers the build-a-line card.",
                    chinese: "路線還沒有車時，在車種型錄按下就直接買車開始營運；車站提示不再擋住建路線的按鈕。"
                ),
                Line(
                    english: "In the garage, the train story card closes again with the phone held sideways, and the camera turns while the buttons are hidden.",
                    chinese: "車庫橫拿時名車故事卡收得回來，按鈕不會跑出畫面；隱藏按鈕後也能滑動轉鏡頭。"
                ),
                Line(
                    english: "On the TRA Yilan Line under realistic rules, trains no longer come to a stand for good at Luodong in the evening, so the rest of the day's trains run.",
                    chinese: "寫實規則下，宜蘭線傍晚不再有列車在羅東互等停住，之後的班次照常發車。"
                ),
                Line(
                    english: "Landmarks at night show tidy rows of lit windows instead of a patchwork of lit blocks.",
                    chinese: "地標建築晚上的窗燈改成整齊一排排的窗，不再亮成一塊塊的格子。"
                ),
                Line(
                    english: "The Puyuma's roof now carries two air-conditioning covers per car, as the real train does.",
                    chinese: "普悠瑪車頂改成跟真車一樣，每節兩個大冷氣罩。"
                ),
            ]
        ),
        // 159: side-business venues, Hong Kong fairy-tale park and Ocean Park, TRA EMU700/800/900, Nagasaki Oura/Glover, Beimen/Fenqihu, terminus, real calendar, Yilan/Danhai/Taoyuan timing.
        Entry(
            id: "2026-12-03-159",
            items: [
                Line(
                    english: "Build a morning market, an office tower, a leisure farm, a theatre or a sports arena: each brings riders at its own hours and earns from them.",
                    chinese: "可以蓋早市、玻璃商辦、休閒農場、劇場和體育館，各在自己的時段帶乘客來，也靠他們賺錢。"
                ),
                Line(
                    english: "A fairy-tale theme park now stands on Lantau on the Hong Kong map, with its castle, its main street and rides that turn.",
                    chinese: "香港地圖的大嶼山多了一座童話樂園：城堡、大街，還有會轉的旋轉木馬和咖啡杯。"
                ),
                Line(
                    english: "Ocean Park stands on the Hong Kong map, with its tower, aquarium, coaster, turning Ferris wheel and moving cable car.",
                    chinese: "香港地圖上有海洋公園：高塔、水族館、雲霄飛車、會轉的摩天輪和會動的纜車。"
                ),
                Line(
                    english: "The TRA EMU700 and EMU800 commuter trains and the EMU900's middle cars have new, more detailed models on the 3D map.",
                    chinese: "台鐵 EMU700、EMU800 區間車與 EMU900 中間車在 3D 地圖上換成更細緻的新車款。"
                ),
                Line(
                    english: "On the Japan map, Oura Church and the former Glover House now stand on the Nagasaki hillside above the Oura Tenshudo tram stop.",
                    chinese: "日本地圖的長崎南山手，大浦天主堂電車站上方多了大浦天主堂與舊哥拉巴住宅。"
                ),
                Line(
                    english: "On the Japan map, some small stations are now modern ones with a glass front and a steel platform canopy; a station you add shops to is rebuilt this way.",
                    chinese: "日本地圖的部分小站改成玻璃正面、鋼骨月台雨棚的現代站房；加蓋商店的小站也會改建成這樣。"
                ),
                Line(
                    english: "Beimen station of the Alishan Forest Railway has its own historic timber building, and Fenqihu has its old wooden engine shed.",
                    chinese: "阿里山林鐵北門站換成古蹟木造站房，奮起湖多了老木造車庫。"
                ),
                Line(
                    english: "The primary school you build has a new tiled-roof look with a gabled gym, and family restaurants now stand by suburban roads on the Japan map.",
                    chinese: "自己蓋的國小換成斜瓦頂校舍與山形頂體育館；日本地圖郊外路邊多了家庭餐廳。"
                ),
            ],
            fixes: [
                Line(
                    english: "A train arriving at a terminus no longer stops outside behind a train ending its run there: it takes a free platform.",
                    chinese: "列車進終點站時，若月台上的前車在那裡收班，會改進空月台，不再停在站外等。"
                ),
                Line(
                    english: "The calendar has real months now: February has 28 days, 29 in a leap year, and holidays fall on their real dates.",
                    chinese: "日曆改成真實的大小月：二月 28 天，閏年 29 天，假日也落在真正的日期。"
                ),
                Line(
                    english: "A station's faster growth from ample building materials now counts only the materials trains bring there.",
                    chinese: "建材充足讓車站周邊長得快，現在只算火車運來的建材。"
                ),
                Line(
                    english: "On the TRA Yilan Line under realistic rules, the 06:45 train from Yilan is sent out again instead of staying in the depot.",
                    chinese: "寫實規則下，宜蘭線宜蘭 06:45 的早班車會照常發車，不再留在車庫沒開。"
                ),
                Line(
                    english: "Danhai Light Rail and Taoyuan Airport MRT trains keep better time: trains going back to the depot no longer hold up the others.",
                    chinese: "淡海輕軌與桃園機場捷運更準點：回車庫的空車不再擋住其他列車。"
                ),
            ]
        ),
        // 158: Nagasaki Tram Routes 1 & 3, 4 civil aircraft models, DR3100/DR1000, Tainan/Chiayi stations, Wenwu Wusheng Hall, save-load & UI/sound fixes.
        Entry(
            id: "2026-12-02-158",
            items: [
                Line(
                    english: "The Nagasaki tram's Routes 1 and 3 are on sale together on the Japan map, running from their own depots.",
                    chinese: "日本地圖可以一起買長崎路面電車 1、3 號系統，電車從自己的車庫出發。"
                ),
                Line(
                    english: "All four passenger aircraft types at airports now use newly detailed 3D studio models with seven liveries and glowing night windows.",
                    chinese: "機場起降與停靠的四款客機全面換上更細緻的 3D 模型，保留七款機身塗裝與夜間亮燈客艙窗。"
                ),
                Line(
                    english: "The DR3100 diesel Tze-Chiang and the DR1000 railcar now run as their own models on the 3D map.",
                    chinese: "DR3100 柴聯自強號與 DR1000 柴油客車在 3D 地圖上換成各自的專屬車款。"
                ),
                Line(
                    english: "Tainan and Chiayi stations now have their own historic station buildings on the 3D map.",
                    chinese: "臺南與嘉義兩座古蹟車站在 3D 地圖上換成專屬站房。"
                ),
                Line(
                    english: "Sun Moon Lake's Wenwu Temple middle hall (Wusheng Hall) now has its own studio-built 3D model, completing all three halls up the hillside.",
                    chinese: "日月潭文武廟中殿「武聖殿」換上專屬 3D 建築模型，前、中、後三殿依山勢完整呈現。"
                ),
            ],
            fixes: [
                Line(
                    english: "Where a double line enters a tunnel, no slope of earth stands across the track any more.",
                    chinese: "雙線鐵路進出隧道時，軌道前不再有一片山坡擋住。"
                ),
                Line(
                    english: "The station departure board shows minutes only: its clock and countdowns no longer tick every second.",
                    chinese: "車站發車看板只顯示到分，時鐘與倒數不再每秒跳動。"
                ),
                Line(
                    english: "A Japan game begun before the map reached Kagoshima can buy the Kyushu Shinkansen again, as far as Shin-Minamata.",
                    chinese: "日本地圖延伸到鹿兒島之前開的局，又能買九州新幹線了（到新水俁）。"
                ),
                Line(
                    english: "The 3D map's buttons and cards stay on screen on a phone held sideways, in Spotter TV and while following a train.",
                    chinese: "手機橫拿時，賞機 TV 與跟車的 3D 地圖按鈕和卡片不再被切出畫面。"
                ),
                Line(
                    english: "On the train roster's Arrange page, the rows and the hours scroll again; hold a name or a box still to drag it.",
                    chinese: "列車運用表的「編排」頁又能上下左右捲動；按住車名或格子不動，才會拖起來。"
                ),
                Line(
                    english: "Saves made while a passenger waited for a train that never stops there load again.",
                    chinese: "有乘客在等一班不停靠的列車時寫的存檔，又讀得回來了。"
                ),
                Line(
                    english: "Trying a station bell or saving a melody no longer freezes the game for a few seconds.",
                    chinese: "試聽到站鈴、發車旋律或儲存自己寫的旋律時，遊戲不再卡住好幾秒。"
                ),
            ]
        ),
        // 157: Yilan Line, Kyushu Shinkansen to Kagoshima-Chuo, new 3D landmarks/stations, Spotter TV, split-flap board, mood music, 100% Japanese.
        Entry(
            id: "2026-12-01-157",
            items: [
                Line(
                    english: "The Kyushu Shinkansen now runs all the way to Kagoshima-Chuo with Izumi, Sendai and Kagoshima-Chuo stations, Sendai Sidings, and Mizuho, Sakura and Tsubame services.",
                    chinese: "日本地圖的九州新幹線全線通車至鹿兒島中央，新增出水、川內、鹿兒島中央站、川內留置線與瑞穗、櫻花、燕子三車種班次。"
                ),
                Line(
                    english: "The TRA Yilan Line (Badu–Su'ao, 27 stations) is now on sale on the Taiwan real-world map, with its real timetable, 8-car EMU sets, three yards, and the dedicated Ruifang station building.",
                    chinese: "台鐵宜蘭線（八堵—蘇澳，27 站）開放台灣實景收購，含真實時刻表、8 節區間車、三座調車場與瑞芳專屬站房。"
                ),
                Line(
                    english: "Mizuho and Sakura through trains now run straight across the Kyushu and Sanyo Shinkansen between Kumamoto and Kokura, stopping for two minutes at Hakata.",
                    chinese: "收購九州新幹線與山陽新幹線後，瑞穗號與櫻花號直通班次會一車從熊本直通小倉，並在博多停靠 2 分鐘。"
                ),
                Line(
                    english: "The Japan map now reaches Kagoshima Prefecture's mainland, with Kagoshima Airport and 20 more sights, from Sakurajima and Sengan-en to Ibusuki and Kirishima Shrine.",
                    chinese: "日本地圖往南延伸至鹿兒島縣本土，新增鹿兒島機場與櫻島、仙巖園、指宿砂浴、霧島神宮等 20 個景點。"
                ),
                Line(
                    english: "Six Kagoshima landmarks added: Sengan-en, Tsurumaru Castle Gate, Terukuni Shrine, Sakurajima Ferry, Aquarium and City Hall.",
                    chinese: "鹿兒島新增六處地標：仙巖園、鶴丸城御樓門、照國神社、櫻島渡輪航廈、鹿兒島水族館與市役所。"
                ),
                Line(
                    english: "Hsinchu, Old Taichung, Dongshan, and Chishang stations now have their real-life station buildings in the 3D map.",
                    chinese: "新竹、舊臺中、冬山與池上四座臺鐵車站在 3D 地圖上換成專屬實景站體。"
                ),
                Line(
                    english: "Added two Kowloon landmarks on the Hong Kong map: Hong Kong West Kowloon Station and the Hong Kong Coliseum in Hung Hom.",
                    chinese: "香港地圖新增兩座九龍地標：高鐵香港西九龍站與紅磡香港體育館（紅館）。"
                ),
                Line(
                    english: "Added two Hong Kong heritage landmarks: The Peninsula Hong Kong in Tsim Sha Tsui and the Court of Final Appeal Building in Central.",
                    chinese: "香港地圖新增兩座經典歷史地標：尖沙咀香港半島酒店與中環終審法院大樓。"
                ),
                Line(
                    english: "Added three Taiwanese landmark cable-stayed bridges—Gaoping River Bridge, New Taipei Bridge, and Dazhi Bridge—each with its own tower silhouette and stay cables.",
                    chinese: "台灣地圖新增三座地標斜張橋：高屏溪斜張橋、新北大橋與大直橋，各自具備獨特的橋塔造型與紅白斜拉索。"
                ),
                Line(
                    english: "Ita Thao and Xuanguang piers at Sun Moon Lake now have piers and tour boats.",
                    chinese: "日月潭伊達邵碼頭與玄光寺碼頭加上碼頭與遊艇。"
                ),
                Line(
                    english: "Rovaniemi station now has its snowy 1954 station building and VR double-deck car-carrier loading ramp.",
                    chinese: "羅瓦涅米站換上專屬冬季積雪站房，並於東側站場新增雙層汽車載運車裝卸坡台。"
                ),
                Line(
                    english: "Elevated stations in Japan now have station houses under the viaduct and enclosed halls for Shinkansen and expanded stations.",
                    chinese: "日本的高架站現在有高架下站房，新幹線與擴建站則改為整座高架站廳。"
                ),
                Line(
                    english: "Japan's 3D streets now feature newly modelled horizontal traffic signals and five concrete utility pole types with transformers and street lights.",
                    chinese: "日本 3D 街道換上全新製作的橫式三燈紅綠燈與五款混凝土配電桿（含變壓器、礙子與附路燈款）。"
                ),
                Line(
                    english: "Six company side-business buildings, terminal concourse halls, flagship station towers, and three flatiron corner buildings got new 3D looks.",
                    chinese: "六棟公司副業建築、圓頂頭端站大廳、商業旗艦車站大樓與三款銳角三角樓換上全新 3D 外觀。"
                ),
                Line(
                    english: "Upgraded bogies on 11 THSR, Shinkansen, JR Kyushu, and Keikyu trains with sculpted wheels, axles, fishbelly frames, and axleboxes.",
                    chinese: "高鐵、新幹線、JR 九州與京急共 11 款列車換上新版立體轉向架，細緻呈現輪組、魚腹側框與軸箱。"
                ),
                Line(
                    english: "Upgraded 3D landmarks across Taiwan, Hong Kong, Kyushu and Rovaniemi with sky-reflective glass, heritage brick, weathered patina bronze, warm limestone, terracotta and slate tile tones.",
                    chinese: "升級台灣、香港、九州與羅瓦涅米 3D 地標建築材質配色，換上晴空玻璃、古蹟紅磚、銅綠、溫潤石材與陶瓦色票。"
                ),
                Line(
                    english: "Added Airport Spotter TV auto-rotation, tap-to-inspect flight cards, 28 original liveries to spot, and overseas airports in Air Collection.",
                    chinese: "新增機場賞機 TV 自動輪播、點選飛機航班卡與 28 款原創塗裝目擊收集，並補齊海外機場航空收藏。"
                ),
                Line(
                    english: "Any station page opens a full-screen departure board (classic split-flap or modern LED) with high-contrast night mode and live per-second countdowns.",
                    chinese: "任一車站頁可一鍵開全螢幕發車看板，切換經典翻頁板與電子板，入夜自動高對比發光並逐秒倒數。"
                ),
                Line(
                    english: "The 3D train garage now showcases trains inside six miniature dioramas with automatic backdrop matching and expandable trilingual train story cards.",
                    chinese: "3D 車庫全新推出六座微縮立體地景，能依愛車自動配景或自由換景拍照，並可展開三語名車故事卡。"
                ),
                Line(
                    english: "Background music now adapts across metro, coastal, countryside, mountain and Nordic chamber tracks with smooth crossfades, plus a mood picker in Settings.",
                    chinese: "背景音樂新增都會、海岸、鄉村、山岳與雪國五首真實室內樂原創氛圍曲，會隨地景與時段平滑切換，也可在設定中手動鎖定。"
                ),
                Line(
                    english: "Switch any line between modern and vintage style on the 3D map, with wooden or lattice masts, semaphores and timber fences.",
                    chinese: "路線面板可切換現代／懷舊風格，3D 地圖沿線改繪木製或桁架電車桿、臂木式號誌與木柵欄。"
                ),
                Line(
                    english: "On the Fukuoka map, Hakozaki Line trains now run straight through onto the Kuko Line at Nakasu-Kawabata all the way to Meinohama.",
                    chinese: "福岡地圖的箱崎線列車現在會從中洲川端直通空港線一路開到姪濱，不用在中洲川端換車。"
                ),
                Line(
                    english: "Added Rail Discovery with curated scenic tours across all four maps, live route and station search, and one-tap bookmarking.",
                    chinese: "新增鐵道巡禮導覽：四區精選名景一鍵巡禮、全路網即時搜尋營運與列車狀態，並可收藏至景點鏡位。"
                ),
                Line(
                    english: "Added Exploration Missions inside the Station Stamp Passport with curated branch tours across all four regions and universal network milestones.",
                    chinese: "車站紀念章護照新增「巡線探索任務」：收錄台灣、香港、九州與羅瓦涅米支線巡禮及全路網里程碑，即時顯示進度。"
                ),
                Line(
                    english: "Save up to 10 camera spots per map (with auto-detected place names) and jump back from 2D, 3D, or Photo Mode.",
                    chinese: "新增景點鏡位書籤：每圖最多存 10 個鏡位（自動帶入地名），支援 2D、3D 與拍照模式一鍵跳回。"
                ),
                Line(
                    english: "3D lighting now shifts smoothly by sun elevation from neutral daylight to warm amber dusk and cool blue night, with soft warm-amber ground pools under streetlights and ahead of running train headlights.",
                    chinese: "3D 地圖光影會隨太陽高度從白晝中性平滑切換至黃昏暖橘與深夜冷藍，並搭配路燈與列車車頭燈前方的柔和暖琥珀色地面光暈。"
                ),
                Line(
                    english: "The 3D map now shows subtle directional place labels along the screen edges as you rotate the camera, alongside one-tap compass reset to north.",
                    chinese: "3D 地圖旋轉鏡頭時，畫面邊緣會淡淡提示各方向的遠方地名路標（如「往基隆」「往高雄」），並可由指南針一鍵轉回正北。"
                ),
                Line(
                    english: "The 2D and 3D maps now show the nearest station, street or place name under the camera focus.",
                    chinese: "2D 與 3D 地圖移動鏡頭時，角落會顯示目前焦點所在的站名、路名或地名。"
                ),
                Line(
                    english: "Station panels now show a 24-hour ridership strip highlighting busy and quiet hours with a plain-language tip.",
                    chinese: "車站面板新增 24 小時客流條，一眼看出尖峰與空窗時段並附白話經營提示。"
                ),
                Line(
                    english: "Station pages now include an expandable Off-Station Bus Feeders card listing nearby company, coach and city bus stops; tap any stop to jump to it on the map.",
                    chinese: "車站面板新增「站外接駁情報」卡，彙整周邊公司公車、國道客運與市區公車，點選站牌即可飛往地圖查看。"
                ),
                Line(
                    english: "Track building now shows a side-by-side comparison card for surface, elevated, and tunnel costs and annual upkeep, with one-tap switching.",
                    chinese: "鋪軌預覽新增「結構比較」卡，並排顯示地面、高架與隧道造價、年維護費與優點，點一下即可切換。"
                ),
                Line(
                    english: "Track cards now preview passenger impact, detour lines, and cross-line transfer disruption before or during a track closure.",
                    chinese: "選取軌道準備封閉時，即時分析受影響路線、替代繞道建議、跨線轉乘衝擊與預估旅次。"
                ),
                Line(
                    english: "Pick an optional long-term career goal in New Game Options to trigger a one-time credits celebration when reached.",
                    chinese: "新遊戲選項可自選長期經營志向，達成時會播一次通關慶祝與製作名單，之後可繼續玩。"
                ),
                Line(
                    english: "Ample building materials (500 t+) at a station now speed up nearby city growth by 25%.",
                    chinese: "貨運開啟時，車站建材存量達 500 噸以上，周邊城市成長加快 25%。"
                ),
                Line(
                    english: "Calibrated Taiwan’s 3D level crossings with 384 official TRA records for accurate locations, track widths, and gate placement.",
                    chinese: "以台鐵 384 處官方平交道資料校準台灣 3D 地圖平交道位置、股數寬度與柵欄方向。"
                ),
                Line(
                    english: "Japanese interface translations now reach 100% coverage across all screens, including 3D building info, photo filters, and data credits.",
                    chinese: "日文介面翻譯已達 100% 全覆蓋，補齊 3D 建物資訊、拍照篩選與資料來源說明等剩餘文字。"
                ),
            ],
            fixes: [
                Line(
                    english: "Non-stop Taiwan High Speed Rail expresses now stay on the through main tracks instead of swerving into passing loops or stalling at 0 km/h.",
                    chinese: "高鐵直達車過站現在會直行正線，不再彎進待避側線或偶爾降到 0 km/h 卡住。"
                ),
                Line(
                    english: "Bus routes on Japan, Hong Kong and Rovaniemi maps now snap to real streets instead of requiring own-built roads.",
                    chinese: "修正日本、香港與羅瓦涅米地圖公車與道路誤判無底圖問題，開公車直接吸附真實街道尋路，不再強制自畫道路。"
                ),
                Line(
                    english: "3D follow cameras now lead moving trains smoothly ahead, tunnel portal wingwalls clear adjacent tracks, and train cars light up sequentially entering tunnels.",
                    chinese: "3D 跟車視角行駛時會自然前導留白、斜交隧道洞口翼牆自動退讓淨空，列車進出隧道改為逐節平滑亮滅燈。"
                ),
                Line(
                    english: "Fixed Hakata's station building disappearing in 3D when adjacent tracks overlap and prevented THSR train tails from drifting off curves.",
                    chinese: "修正博多站站房在鄰近軌道重疊時消失的問題，並修正高鐵尾節車廂過彎偏移。"
                ),
            ]
        ),
        // 156: everything after 154's card (155 went out without a card of its own).
        Entry(
            id: "2026-11-30-156",
            items: [
                Line(
                    english: "Your own metro stations can have platform screen doors on the 3D map: pick full-height, half-height or none on the station page.",
                    chinese: "自己蓋的捷運站可在車站頁選月台門（全高、半高或不裝），3D 地圖照著畫。"
                ),
                Line(
                    english: "The station page lists the stations within walking distance, with the minutes to walk and the lines there.",
                    chinese: "車站頁「轉乘」列出走得到的車站、步行幾分與那裡的路線。"
                ),
                Line(
                    english: "The train catalogue's card says what kind of line a train suits and, opened from a line, how many riders a day pay its fixed cost there.",
                    chinese: "車種型錄的車卡會說這款車適合哪種線；從路線打開時，還會說這條線每天多少人次付得起固定開銷。"
                ),
                Line(
                    english: "On the Japan map, ground stations, stations above the tracks, wooden country stations and station footbridges have new looks.",
                    chinese: "日本地圖的地面站、橋上站、木造站房與跨站天橋換上新外型。"
                ),
                Line(
                    english: "City buses on the 3D streets are now low-floor buses drawn in the same style as the other buses.",
                    chinese: "3D 街上的市區公車換成和其他公車同一種畫風的低地板公車。"
                ),
                Line(
                    english: "The schools, hospitals, department stores, tower hotels and amusement parks you build have new looks on the 3D map.",
                    chinese: "自己蓋的國小、醫院、百貨、高塔飯店與遊樂園在 3D 地圖換上新外型。"
                ),
                Line(
                    english: "Chu-Kuang coaches, the E500, the push-pull Tze-Chiang, EMU500 and EMU3000 now wear their real colours; the old colours can be chosen on a line's page.",
                    chinese: "莒光號客車、E500、推拉式自強號、EMU500、EMU3000 改成真車顏色，原本的顏色可在路線頁選。"
                ),
                Line(
                    english: "The Nanakuma Line in Fukuoka and the Disneyland Resort Line in Hong Kong are now sold by themselves.",
                    chinese: "福岡七隈線、香港迪士尼綫改成可以單獨收購，不用和其他線一起買。"
                ),
                Line(
                    english: "Depots on the 3D map now have four new facilities: a train wash, an inspection shed, a crew dormitory, and a track maintenance base.",
                    chinese: "機廠在 3D 地圖上新增自動洗車機、單股檢修庫、乘務員宿舍與保線基地四種設施外觀。"
                ),
                Line(
                    english: "Ershui and Shuili stations on the Jiji Line now have their real-life station buildings on the 3D map.",
                    chinese: "集集線二水站與水里站在 3D 地圖上換成照真實站房製作的站體。"
                ),
                Line(
                    english: "On the Japan map, Kumamoto Castle's Nagabei wall and Kumamoto City Hall are added, and Fukuoka's gas holders, water towers and brick-yard coal bunkers have new looks.",
                    chinese: "日本地圖新增熊本城長塀與熊本市役所，並翻新福岡球形瓦斯槽、給水塔與老磚廠給炭台的外觀。"
                ),
                Line(
                    english: "High-speed and intercity express trains with time to spare in their timetable now hold their top speed on long open stretches and slow down approaching the station, still arriving on time.",
                    chinese: "時刻表留有餘裕的高鐵、新幹線與長途快車，在長距離開闊路段會跑滿最高時速，快進站前再放慢，依然準點到站。"
                ),
            ],
            fixes: [
                Line(
                    english: "Kumamoto City Tram trams added after buying the line now keep to 40 km/h like the others.",
                    chinese: "熊本市電買下後再加的電車，也和其他電車一樣最高 40 km/h。"
                ),
                Line(
                    english: "When a line opens while you are building, the map stays where you are working.",
                    chinese: "在建造時有路線通車，地圖會停在你正在做的地方。"
                ),
                Line(
                    english: "On the 3D map, buses and cars keep to the road on hills and flyovers instead of sinking into it or floating over it.",
                    chinese: "3D 地圖上，公車和汽車在山坡路與高架上會貼著路面，不再陷進路裡或浮在路上。"
                ),
                Line(
                    english: "Cable car stations in the 3D map stand on the ground with a base on slopes, and towers are tall enough for cabins to clear hills and roofs.",
                    chinese: "3D 地圖的纜車站落在地面、坡地有基座，塔柱會加高，車廂不再穿過山坡和屋頂。"
                ),
                Line(
                    english: "A depot whose sidings are on a viaduct has its sheds at the sidings' height on a base, no longer on the ground below.",
                    chinese: "股道在高架上的機廠，廠房跟著股道的高度並補上基座，不再掉在橋下的地面。"
                ),
                Line(
                    english: "Elevated roads on the 3D map: stacked decks each keep their own height and ramps follow the road round its bends, so far fewer roads break into steps.",
                    chinese: "3D 地圖的高架道路上下層各走各的高度，引道順著彎路下坡，路面的斷層少了很多。"
                ),
                Line(
                    english: "Finnish houses and blocks of flats on the 3D map keep the same roof height as you zoom out, instead of jumping taller or shorter.",
                    chinese: "3D 地圖上芬蘭的木屋和公寓，拉遠時屋頂高度不再忽高忽低。"
                ),
                Line(
                    english: "Newly bought high-speed lines (the Shinkansen lines and the Taiwan High Speed Rail) keep an even grade: their viaducts no longer rise and fall with the ground.",
                    chinese: "新買的新幹線與台灣高鐵，高架不再跟著地面上下起伏，軌道平順多了。"
                ),
                Line(
                    english: "Buildings on a hillside stand on foundations down to the ground, no longer with their downhill side in the air.",
                    chinese: "山坡上的房子補上基礎接到地面，下坡那一側不再懸空。"
                ),
                Line(
                    english: "A newly bought Kyushu Shinkansen has its Kumamoto platforms where the real ones are, about 100 m south of where they were.",
                    chinese: "新買的九州新幹線，熊本站月台放在真實的位置（比原本偏南約 100 公尺）。"
                ),
                Line(
                    english: "Kumamoto City Tram stops now stand level with the tram doors, and a stop on the inside of a curve stands back from the trams.",
                    chinese: "熊本市電的電停和車門一樣高了，彎道內側的電停往後退，不再壓到電車。"
                ),
                Line(
                    english: "Temples and landmarks on a slope now stand on a stone base, their uphill side no longer in the ground.",
                    chinese: "坡地上的廟宇和地標改站在石基座上，上坡那一側不再埋進地面。"
                ),
                Line(
                    english: "A line with a leg trains cannot drive is still drawn on the map where they can, and its page says which leg it is.",
                    chinese: "有一段開不過去的路線，地圖上照樣畫出能開的段，路線頁會說是哪一段。"
                ),
                Line(
                    english: "The Peak Tram in Hong Kong can be followed on the 3D map, and its track now shows ballast, sleepers and rails.",
                    chinese: "香港的山頂纜車可以跟車了，軌道也畫出道床、枕木與鋼軌。"
                ),
                Line(
                    english: "Platforms on the 3D map stand on the ground or on their viaduct instead of floating, and the side of a cutting no longer runs into a platform.",
                    chinese: "3D 地圖的月台不再浮空：坡地與路堤上有牆落到地面，高架月台有橋面托著；路塹的邊坡也不再切進月台。"
                ),
                Line(
                    english: "In the 3D view, road bridges over the track stand clear of the overhead line, and the roads under the Danhai light rail's viaduct stay under it.",
                    chinese: "立體地圖裡，跨過軌道的公路橋高過架空線；淡海輕軌高架下的公路留在高架下面，不再抬到軌道上。"
                ),
                Line(
                    english: "A leg's route choices on a line's page open in a list of their own, which no longer jumps back to the top or shows rows twice while the game runs.",
                    chinese: "路線頁每一段的進路選項改開成自己的清單，遊戲進行中不再跳回最上面或重複出現。"
                ),
                Line(
                    english: "Street lights, poles, signals, bus stops and roadside trees on the 3D map stand on the pavement or the ground, no longer in the air or in the road.",
                    chinese: "3D 地圖的路燈、電線桿、號誌、站牌和行道樹站在人行道或地面上，不再浮在空中或站在車道裡。"
                ),
                Line(
                    english: "A newly bought Taiwan High Speed Rail has three island platforms at Zuoying and at Nangang, so every track has a platform.",
                    chinese: "新買的台灣高鐵，左營、南港都是三座島式月台，每一股都有月台。"
                ),
                Line(
                    english: "In the 3D view, the overhead line's masts on a viaduct stand on its deck instead of hanging beside it, and the wires pass under road bridges.",
                    chinese: "立體地圖裡，高架上的電桿站回橋面，不再懸在橋外；電車線從公路橋下面穿過。"
                ),
                Line(
                    english: "Airports on the 3D map have flat ground: each runway lies on one level.",
                    chinese: "3D 地圖的機場地面是平的：每條跑道在同一個平面上。"
                ),
                Line(
                    english: "The Dragon and Tiger Pagodas keep their zigzag bridge when you zoom out.",
                    chinese: "龍虎塔拉遠看也有九曲橋。"
                ),
                Line(
                    english: "With Low Power Mode on, the High Quality 3D map now draws a little less while it cannot keep up, instead of dropping frames.",
                    chinese: "開著低耗電模式時，高畫質的 3D 地圖跟不上會先少畫一點，不再掉格。"
                ),
                Line(
                    english: "Opening the 3D map no longer rewrites the train models to storage at every launch.",
                    chinese: "開 3D 地圖不再每次啟動都把列車模型重寫進儲存空間。"
                ),
                Line(
                    english: "A road lifted over low track no longer runs into the viaduct beside it; it passes under the track instead.",
                    chinese: "被抬高跨過軌道的馬路不再撞進旁邊的高架，改從軌道下方穿過。"
                ),
                Line(
                    english: "While you pick stations for a new line or follow a lesson, tapping a leg of a line's route opens its list of tracks again.",
                    chinese: "選新路線的車站或教學進行中，點路線的一段會再打開可走的軌道清單。"
                ),
                Line(
                    english: "A street tram's rails lie level with the road they run in, no longer on a raised strip down its middle.",
                    chinese: "路面電車的軌道和馬路同一個高度，不再像路中間的一道土堤。"
                ),
                Line(
                    english: "The Taiwan High Speed Rail's Taichung station has its two island platforms and six tracks, and station buildings cut open over the track no longer flicker in the 3D view.",
                    chinese: "高鐵台中站改成真實的兩座島式月台、六股軌道；立體地圖裡被軌道穿過的車站建築不再閃爍。"
                ),
                Line(
                    english: "On the 3D map, Kaohsiung Station's green canopy no longer overlaps the Kaohsiung Main Station landmark.",
                    chinese: "3D 地圖的高雄車站站房不再與高雄車站地標重疊。"
                ),
                Line(
                    english: "In realistic mode, peak-hour punctuality on Hong Kong's South Island, East Rail (Lok Ma Chau) and Tung Chung lines is much better, as following trains no longer block the terminus early.",
                    chinese: "寫實模式下，香港南港島綫、東鐵綫（落馬洲）與東涌綫的尖峰準點率大幅改善，後車不再提早卡住終點站進路。"
                ),
                Line(
                    english: "Side streets meeting bridge ramps now slope smoothly up to meet the ramp instead of dropping off at a step.",
                    chinese: "接上高架與跨線橋引道的側街改成平順斜坡接上，路口不再出現半層樓的台階。"
                ),
                Line(
                    english: "Buying long real lines such as the Kyushu and Sanyo Shinkansen is now much faster.",
                    chinese: "收購九州新幹線、山陽新幹線等真實路線的速度大幅加快。"
                ),
                Line(
                    english: "Seas, lakes and rivers on the 3D map now have a flat water surface.",
                    chinese: "3D 地圖的海、湖泊與河面現在是平的。"
                ),
                Line(
                    english: "At Kumamoto Station, the Kyushu Shinkansen's passing tracks are straightened so buying lines there succeeds regardless of order.",
                    chinese: "熊本站的九州新幹線待避線拉直，無論先買哪一條路線都能順利收購。"
                ),
                Line(
                    english: "When following a train on the 3D map, only the train you are following shows through buildings and terrain.",
                    chinese: "在 3D 地圖跟車時，只有正在跟的那班車會透視顯示，其他列車不再跟著透視。"
                ),
            ],
        ),
        // 149–154: everything after 148's card (150 and 151 shipped
        // it; 152 and 153 went out without a card of their own).
        Entry(
            id: "2026-11-28-154",
            items: [
                Line(
                    english: "The game speaks Japanese: choose 日本語 under Language in Settings and it takes effect the next time the app opens; stations and lines on the Japan map show their Japanese names.",
                    chinese: "可以用日文玩：設定的「語言」選日本語，下次開啟生效；日本地圖的站名、線名也用日文。"
                ),
                Line(
                    english: "The app no longer carries its maps: a map downloads the first time you open it (you need to be online), and Map in Settings can remove one or download it again.",
                    chinese: "App 不再內建地圖：第一次開某張地圖會自動下載（要連網路）；設定的「地圖」可刪除或重新下載。"
                ),
                Line(
                    english: "A real line you buy now has its opening when its first train leaves: a bugle call, a banner, and the map shows the line.",
                    chinese: "買下的真實路線在首班車開出時舉行通車典禮：號角、通車橫幅，地圖帶到那條線。"
                ),
                Line(
                    english: "The Kyushu Shinkansen goes on south from Kumamoto to Shin-Yatsushiro and Shin-Minamata on the Japan map; a game that already has Hakata to Kumamoto can buy the rest.",
                    chinese: "日本地圖的九州新幹線往南延到新八代、新水俁；已經買了博多到熊本的局可以加買這一段。"
                ),
                Line(
                    english: "The Relay Kamome from Hakata to Takeo-Onsen is on sale on the Japan map, run by 885 and 787 series trains, and at Takeo-Onsen it meets the N700S Kamome across the platform.",
                    chinese: "日本地圖可以買海鷗接力號（博多到武雄溫泉，885 系與 787 系），在武雄溫泉同月台轉 N700S 海鷗號。"
                ),
                Line(
                    english: "With realistic rules, a Japan game that owns the Kyushu Shinkansen can buy the Sanyo Shinkansen from Hakata to Kokura: its sixteen-car trains run into the Kyushu Shinkansen's platforms at Hakata.",
                    chinese: "寫實規則的日本地圖買了九州新幹線後，可收購山陽新幹線（博多到小倉），16 節列車開進九州新幹線的博多月台。"
                ),
                Line(
                    english: "The Kumamoto City Tram's Lines A and B are on sale together on the Japan map: white and wine-red low-floor trams run to their real timetable from their own depots.",
                    chinese: "日本地圖可以一起買熊本市電 A、B 系統：白底酒紅色的低地板電車照真實時刻表從自己的車庫出車。"
                ),
                Line(
                    english: "The Japan map's introduction now tells of Fukuoka, Saga, Nagasaki and Kumamoto and the lines you can buy there.",
                    chinese: "日本地圖的介紹改寫成福岡、佐賀、長崎、熊本四縣與現在能買的路線。"
                ),
                Line(
                    english: "The Taiwan High Speed Rail is for sale in a Taiwan game with realistic rules: buy it from Nangang to Zuoying with its viaducts, depots, land along the way and the real day of trains; it pays a monthly upkeep once bought.",
                    chinese: "寫實規則的台灣新局可以收購台灣高鐵：南港到左營的高架、機廠、沿線的地和真實一天的班次一起買下，之後每月付維護費。"
                ),
                Line(
                    english: "The Taiwan High Speed Rail you buy runs 700T trains, and on high-speed lines you build yourself every other train is an N700ST in Taiwan High Speed Rail colours.",
                    chinese: "買下的台灣高鐵全是 700T；自己蓋的高鐵線，單號車是台灣高鐵塗裝的 N700ST。"
                ),
                Line(
                    english: "The Nishi-Kyushu Shinkansen runs the N700S Kamome, and the suspended monorail has a new model.",
                    chinese: "西九州新幹線換成 N700S 海鷗號，懸吊式單軌換新模型。"
                ),
                Line(
                    english: "After you build two stations joined by track, Build offers their line in one tap; New Line in Lines starts picking stations at once.",
                    chinese: "蓋好兩座有軌道相連的車站後，建設裡一鍵就能建路線；路線的「新路線」一按就開始選站。"
                ),
                Line(
                    english: "On a real-world map, tap a search result and Build Here is there at once; places whose names match come first.",
                    chinese: "實景地圖選址：點搜尋結果就能直接按「在這裡建造」，名稱相符的排最前面。"
                ),
                Line(
                    english: "Taiwan's 3D maps show the latest buildings: ones put up or mapped since September appear, and ones pulled down are gone.",
                    chinese: "台灣 3D 地圖的建物更新到最新：九月以後新蓋、新畫上的房子出現了，拆掉的也不見了。"
                ),
                Line(
                    english: "Taichung's 3D map now draws its buildings from the city's own building map: every street lined as it really is, and nearly three times as many buildings.",
                    chinese: "台中市的 3D 地圖改用市府建物圖：每條街的房子照實際位置排好，建物多了將近三倍。"
                ),
                Line(
                    english: "On the Taiwan 3D map, streets the building map left bare are lined with the homes really sold there, as tall as they are: the towers round Taoyuan's high-speed station now stand.",
                    chinese: "台灣 3D 地圖上建物圖漏掉的街，路邊改蓋那裡真的賣過的房子，樓層照實際：桃園高鐵站旁的大樓現在立起來了。"
                ),
                Line(
                    english: "On the Taiwan map, land is dear where real land is dear: a lot in a city's middle costs far more than one in the hills, whatever you zone it.",
                    chinese: "台灣地圖的地價照真實行情：市中心的地比山區貴得多，改了分區也一樣。"
                ),
                Line(
                    english: "On the Japan map, Kumamoto, Kokura and Karatsu Castles now stand where they are, and Kumamoto and Tara stations have their real station buildings.",
                    chinese: "日本地圖多了熊本城、小倉城、唐津城，熊本站、多良站換成真實站房。"
                ),
                Line(
                    english: "Ground-level stations on the Japan map have Japanese station buildings that go up a size as the station grows, long single-post platform roofs and railings at the platform ends.",
                    chinese: "日本地圖的地面站換上日本站房，擴建時換大一級；月台有單柱的長雨棚和端頭欄杆。"
                ),
                Line(
                    english: "On the Japan map, small island-platform stations and enlarged ground stations have their station building over the tracks, with stairs down to the platforms.",
                    chinese: "日本地圖的島式小站和擴建過的地面站，站房蓋在軌道上方，走樓梯下月台。"
                ),
                Line(
                    english: "On the Japan map, Dazaifu Tenmangu, Munakata Taisha, Yutoku Inari and Aoi Aso shrines now stand where they are, with the Chikugo River Lift Bridge, the Tsujun Bridge and the Tenmon Bridge.",
                    chinese: "日本地圖多了太宰府天滿宮、宗像大社、祐德稻荷、青井阿蘇神社，以及筑後川昇開橋、通潤橋和天門橋。"
                ),
                Line(
                    english: "On the Japan map, Mojiko station, the Former Moji Customs House and the Mitsui Club now stand in Mojiko, and Suizenji garden in Kumamoto has its Noh stage and two stone bridges.",
                    chinese: "日本地圖的門司港多了門司港站、舊門司稅關和三井俱樂部，熊本水前寺成趣園也有了能樂殿和兩座石橋。"
                ),
                Line(
                    english: "On the Japan map, the main hall and watchtower of Yoshinogari and the Mandaken mine now stand.",
                    chinese: "日本地圖多了吉野里遺跡的主祭殿與物見櫓，以及萬田坑。"
                ),
                Line(
                    english: "On the Taiwan map, Fo Guang Shan, Yehliu's Queen's Head, the Bitan Suspension Bridge and the Peng Wan Bridge now stand where they are, and the Tamsui line's elevated stations have a new model.",
                    chinese: "台灣地圖多了佛光山、野柳女王頭、碧潭吊橋和鵬灣跨海大橋；淡水線的高架站換新模型。"
                ),
                Line(
                    english: "Xiluo Bridge and the old Dashu iron bridge now stand over their rivers, and long Taiwan ferry routes sail a Xiaoliuqiu fast ferry.",
                    chinese: "西螺大橋和大樹舊鐵橋立在河上；台灣的長程渡輪改用小琉球高速客輪。"
                ),
                Line(
                    english: "On the Hong Kong map, Wong Tai Sin Temple, Chi Lin Nunnery and Che Kung Temple now stand where they are.",
                    chinese: "香港地圖多了黃大仙祠、志蓮淨苑和車公廟。"
                ),
                Line(
                    english: "On the Hong Kong map, the cable car mode can lay the Peak Tram on its real track: two cars climb to The Peak every day from 7:30 to 23:00.",
                    chinese: "香港地圖的纜車模式可照真實路線鋪山頂纜車，兩台車廂每天 7:30 到 23:00 上下山頂。"
                ),
                Line(
                    english: "Stations of lines you buy line up with the real platforms, and Tainan's 1936 station building stands where it really is.",
                    chinese: "收購路線的月台對準真實月台；台南 1936 年的站房移到真正的位置。"
                ),
                Line(
                    english: "Elevated stations on lines you buy now stand at a real viaduct's height, about 10 m up, instead of climbing higher than the viaduct either side.",
                    chinese: "收購路線的高架車站降到真實高架的高度（約離地 10 公尺），不再比兩邊的高架高出一截。"
                ),
                Line(
                    english: "Passers-by change with the place and the hour, and there are as many scooters as each place has: many in Taiwan, few in Japan and Hong Kong, none in Finland.",
                    chinese: "路人照地點與時段換人，機車多寡照各地：台灣多、日本香港少、芬蘭沒有。"
                ),
                Line(
                    english: "Temples have dragons on their roofs and dragon columns at their gates, shrines a Tudigong figure, and some squares a dog and pigeons. Elevated stations with shops have a row of shops under the viaduct.",
                    chinese: "廟頂有剪黏雙龍、門口有龍柱，土地公廟有土地公，有的廟埕有狗和鴿子；有車站商業的高架站，高架下有一排店。"
                ),
                Line(
                    english: "Street trams stop at low open-air stops, some building materials trains now run silver cement wagons from cement silo yards, and Ōmura depot stands beside the Nishi-Kyushu Shinkansen.",
                    chinese: "路面電車停在沒有雨棚的矮月台；部分建材列車改成銀色水泥車，從水泥筒倉貨場出發；西九州新幹線旁看得到大村車輛基地。"
                ),
            ],
            fixes: [
                Line(
                    english: "Choose a type on a line's page no longer gets stuck, and the N700 is back in the Japan catalogue.",
                    chinese: "路線頁按「選擇車種」不再卡住，日本的車種型錄也看得到 N700 了。"
                ),
                Line(
                    english: "Maps open again on the phones that could not read them after a map update.",
                    chinese: "地圖換新版後有些手機讀不到地圖的問題修好了。"
                ),
                Line(
                    english: "High-speed crossovers and station tracks are drawn whole again.",
                    chinese: "高鐵與新幹線的渡線、站內股道不再破圖。"
                ),
                Line(
                    english: "A train waiting to turn back at the end of its line stands inside the platform, not a car past it.",
                    chinese: "列車在路線終點等著折返時停在月台內，不再超出一節。"
                ),
                Line(
                    english: "Stations tapped for a new line after its ends, or added to a line, go where the track passes them, so the line still shows and its trains call there.",
                    chinese: "選好起終點後再點的車站、或加進路線的車站，會照軌道排進正確位置，路線照常顯示，列車也會停靠。"
                ),
                Line(
                    english: "Following a train for a long time, or watching trains run into a big station, no longer gets slower and slower.",
                    chinese: "長時間跟車、列車進大站時畫面不再越來越卡。"
                ),
                Line(
                    english: "Big maps run more smoothly: Hong Kong with everything bought at rush hour, and Taiwan with everything bought under realistic rules.",
                    chinese: "大地圖比較順了：香港全買後的尖峰時段，和台灣全買的寫實規則。"
                ),
                Line(
                    english: "In the 3D view, tunnels on flat ground have portals, side-by-side bridges have no railing between them, and ramps are no longer too steep.",
                    chinese: "3D 道路：平地隧道有洞口，並排的橋中間不再立護欄，交流道匝道不再太陡。"
                ),
                Line(
                    english: "Fukuoka's traffic light poles are no longer half black, and their lamp frames are whole.",
                    chinese: "福岡的紅綠燈柱子不再半邊黑，燈框也不缺角。"
                ),
                Line(
                    english: "Parks are no longer built in nature reserves, national parks or on water.",
                    chinese: "公園不再蓋在自然保留區、國家公園或水上。"
                ),
                Line(
                    english: "Dazaifu Tenmangu's main hall and gate no longer sink into the slope.",
                    chinese: "太宰府天滿宮的本殿與樓門不再陷進斜坡。"
                ),
                Line(
                    english: "The card of the tutorial's last step no longer jumps back and forth.",
                    chinese: "教學最後一步的卡片不再來回跳。"
                ),
                Line(
                    english: "The tutorial's card no longer covers what its step points at, such as your cash on an iPad.",
                    chinese: "教學卡片不再蓋住這一步要看的地方，例如 iPad 上的現金。"
                ),
            ]
        ),
        // 148.
        Entry(
            id: "2026-11-26-148",
            items: [
                Line(
                    english: "Fukuoka’s map now holds the whole of Fukuoka, Saga and Kumamoto Prefectures, with Kumamoto, Saga, Kitakyushu and Amakusa Airports; a new game begins in central Fukuoka and buys the rest.",
                    chinese: "福岡地圖擴大到整個福岡、佐賀、熊本三縣，多了熊本、佐賀、北九州、天草機場；新局從福岡市中心開始，其餘用買的。"
                ),
                Line(
                    english: "The Japan map now reaches the whole of Nagasaki Prefecture, with Nagasaki and Iki Airports and 21 more sights, from Dejima to Huis Ten Bosch.",
                    chinese: "日本地圖收進整個長崎縣，多了長崎、壹岐機場與出島、豪斯登堡等 21 個景點。"
                ),
                Line(
                    english: "A new game on the Japan map can start round Fukuoka, Saga, Kumamoto or Nagasaki.",
                    chinese: "日本地圖的新局可以選從福岡、佐賀、熊本或長崎開始。"
                ),
                Line(
                    english: "Kyushu Shinkansen stations are laid with their real platforms: six tracks at Hakata, four at Shin-Tosu and Kumamoto, three at Chikugo-Funagoya.",
                    chinese: "九州新幹線各站照真實月台鋪：博多 6 股、新鳥栖與熊本 4 股、筑後船小屋 3 股。"
                ),
                Line(
                    english: "On the Japan map you can now buy the Nishi-Kyushu Shinkansen from Takeo-Onsen to Nagasaki by itself: five stations, 42 trains a day of six-car N700S sets.",
                    chinese: "日本地圖可以單獨買西九州新幹線（武雄溫泉—長崎）：5 站，6 節 N700S 一天 42 班。"
                ),
                Line(
                    english: "The Japan map has 54 more sights across Fukuoka, Saga and Kumamoto, from Dazaifu and Mojiko to Kumamoto Castle and Mount Aso.",
                    chinese: "日本地圖多了福岡、佐賀、熊本三縣 54 個景點，太宰府、門司港、熊本城、阿蘇山都在。"
                ),
                Line(
                    english: "The garage has the Kyushu Shinkansen's 800 series too: white with a red roof and a thin red line, six cars.",
                    chinese: "車庫也多了九州新幹線 800 系：白車身、紅車頂、窗下一條紅細線，六節。"
                ),
                Line(
                    english: "The garage has the 700 Series in its own white and blue, sixteen cars.",
                    chinese: "車庫多了原塗裝的 700 系：白色車身、窗下藍帶，十六節。"
                ),
                Line(
                    english: "The high-speed 700T has a new model in the real train's white and orange, twelve cars.",
                    chinese: "高鐵 700T 換新模型，塗成真車的白底橘帶，十二節。"
                ),
                Line(
                    english: "Choose a paint for a line's trains on the line's page; the high-speed 700T now wears its real orange band.",
                    chinese: "路線頁可以替這條線的列車選塗裝；高鐵 700T 改成真車的橘色帶。"
                ),
                Line(
                    english: "The Train Pack's white high-speed train is now the N700S: white with two blue lines, twelve cars.",
                    chinese: "列車包的白色高速列車換成 N700S：白色車身、窗下兩道藍線，十二節。"
                ),
                Line(
                    english: "A new train to buy: the Keikyu New 1000, each car its real 18 m.",
                    chinese: "新車款：京急新1000形，每節是真車的 18 公尺。"
                ),
                Line(
                    english: "Photo Mode on the 3D map: the buttons step aside, one tap takes the camera to a train, a station or the skyline, and the shutter saves the picture to Photos.",
                    chinese: "3D 地圖有拍照模式：按鈕收起來，一鍵把鏡頭帶到列車、車站或天際線，按快門就存到「照片」。"
                ),
                Line(
                    english: "On maps of Taiwan and Kyushu each place has its own weather: it can rain in the north while the south is clear, and fewer riders set out only where it rains.",
                    chinese: "台灣與九州地圖各地天氣不同：北部下雨時南部可能放晴，只有下雨的地方搭車的人變少。"
                ),
                Line(
                    english: "On the Hong Kong map, people now live and work where the 2021 census puts them: offices in Central and Admiralty, homes in the new towns, and rush hours between them.",
                    chinese: "香港地圖的住與上班人口改用 2021 年官方普查：中環、金鐘是上班的地方，新市鎮是住的地方，早晚有通勤人潮。"
                ),
                Line(
                    english: "New games on Taiwan and Hong Kong start with about 33 by 33 km and buy the rest; Hong Kong and Japan can also open the whole map, which counts no achievements.",
                    chinese: "台灣與香港新局一開始約 33 × 33 公里，其餘用買的；香港與日本也可選整張全開（不計成就）。"
                ),
                Line(
                    english: "Lay two tracks of different gauges side by side and build an island between them: passengers change trains across the platform.",
                    chinese: "兩股不同軌距的軌道並排蓋一座島式月台，乘客走過月台就能換車（像新幹線對面接在來線）。"
                ),
                Line(
                    english: "In the 3D map, each track's rails are as far apart as its gauge: standard gauge is wider, 762 mm narrower.",
                    chinese: "3D 地圖裡，每段軌道的鋼軌照它的軌距畫：標準軌比較寬，762 mm 比較窄。"
                ),
                Line(
                    english: "The track card is simpler: track type, gauge, double track and Lay Track up front, the rest under More options.",
                    chinese: "鋪軌卡片變簡單：軌道種類、軌距、複線和鋪設在前面，其他收進「更多選項」。"
                ),
                Line(
                    english: "The Japan map has the buildings it was missing in Kitakyushu, Iizuka and Munakata, and real heights for Kumamoto, Kitakyushu, Kurume and Sasebo.",
                    chinese: "日本地圖補上北九州、飯塚、宗像缺的建物，熊本、北九州、久留米、佐世保的大樓照實際高度。"
                ),
                Line(
                    english: "Buildings on the Rovaniemi map now follow Finland's official survey: real outlines, and real heights in the town.",
                    chinese: "羅瓦涅米地圖的建物改用芬蘭官方測量資料：外形照實際，市區的大樓照實際高度。"
                ),
                Line(
                    english: "Buildings across Taiwan now take their storeys from official records (the usage permits of New Taipei, Taipei, Tainan and Hsinchu City, and the real-price registry of home sales), so towers stand at their real height.",
                    chinese: "全台建物樓層改用官方紀錄（新北、臺北、臺南、新竹市的使用執照與內政部實價登錄），大樓照實際高度。"
                ),
                Line(
                    english: "The Japan map packs are about 12 MB smaller to download, and the app itself takes less space.",
                    chinese: "日本地圖包下載小了約 12 MB，App 本身也變小。"
                ),
            ],
            fixes: [
                Line(
                    english: "The Danhai, Ankeng and Kaohsiung light rail trains are drawn at their real length, no longer stretched.",
                    chinese: "淡海、安坑、高雄輕軌的列車照真車長度畫，不再被拉長。"
                ),
                Line(
                    english: "The Kyushu Shinkansen, the Fukuoka City Subway, the MTR and the lines at Rovaniemi now run under overhead wires, as the real ones do.",
                    chinese: "九州新幹線、福岡地鐵、港鐵和羅瓦涅米的線上方都有架空電車線了，和真的一樣。"
                ),
                Line(
                    english: "A school's pitch, court and sandpit are no longer hidden under the ground, and its stair tower has windows.",
                    chinese: "國小的操場、球場與沙坑不再被地面蓋住，校舍轉角的樓梯間也有窗了。"
                ),
                Line(
                    english: "Hong Kong, Kyushu and Rovaniemi now rain and thunder as often as they really do each month, and Rovaniemi keeps Finland’s holidays with no typhoons.",
                    chinese: "香港、九州、羅瓦涅米每月下雨打雷的天數照真實，羅瓦涅米改過芬蘭的假日，也不再有颱風。"
                ),
                Line(
                    english: "Double track laid on from high-speed or metro track now lays its second track and crossovers at the same gauge, so its trains run on both.",
                    chinese: "從高鐵或捷運軌道接出去鋪的複線，第二條和渡線也是同一種軌距，車兩條都能跑。"
                ),
                Line(
                    english: "On the Japan map, the 3D view no longer fills fields with houses: each spot has as many homes as people live and work there.",
                    chinese: "日本地圖的 3D 不再在田裡蓋滿房子，房子多少照當地住和上班的人數。"
                ),
            ]
        ),
        // 147.
        Entry(
            id: "2026-11-25-147",
            items: [
                Line(
                    english: "The Japan map reaches south to Kumamoto; Fukuoka saves grow with it and keep everything built.",
                    chinese: "日本地圖往南延伸到熊本；福岡的舊存檔跟著長大，蓋好的都不動。"
                ),
                Line(
                    english: "The Kyushu Shinkansen from Hakata to Kumamoto is on sale on the Japan map.",
                    chinese: "日本地圖可以買九州新幹線（博多到熊本）。"
                ),
                Line(
                    english: "The garage has the Kyushu Shinkansen's N700 series: white-blue with a navy and gold line, eight cars.",
                    chinese: "車庫多了九州新幹線 N700 系：白藍車身、窗下深藍鑲金的線，八節。"
                ),
                Line(
                    english: "Hong Kong: the transit tool's ferry mode lays the two harbour crossings, Central and Wan Chai to Tsim Sha Tsui.",
                    chinese: "香港：接駁工具的渡輪模式可以照真實航線開中環、灣仔到尖沙咀的兩條港內渡輪。"
                ),
                Line(
                    english: "Each track has its own gauge: high-speed, regular, and forest railway trains run only on the rails that fit them.",
                    chinese: "每段軌道有自己的軌距：高鐵、台鐵、林鐵的車各跑適合自己的軌。"
                ),
                Line(
                    english: "Pick a train by its model only: the card shows how it runs, and an older train can go back to its factory settings.",
                    chinese: "列車只要選車款，卡片上看得到它怎麼跑；舊車可以一鍵改回原廠。"
                ),
                Line(
                    english: "Taroko, Puyuma, local EMUs, the DMU Tze-Chiang and the C381 run like the real trains.",
                    chinese: "太魯閣、普悠瑪、區間車、柴聯自強、C381 照真車的性能跑。"
                ),
                Line(
                    english: "The catalog and fleet assignment list only the trains that can run on that line.",
                    chinese: "車種型錄與車隊配屬只列這條線跑得了的車。"
                ),
                Line(
                    english: "Metro, light rail and rubber-tyred lines look like their own kind of track up close.",
                    chinese: "捷運、輕軌、膠輪線的軌道拉近看得出是哪一種。"
                ),
                Line(
                    english: "Tracing a real line on flat ground builds a bridge over rivers, and picks the right one of two parallel lines.",
                    chinese: "平坦地形描真實鐵路過河會架橋；兩條線並排時會選順路的那條。"
                ),
                Line(
                    english: "The Alishan line can be traced station to station, and its switchbacks are explained.",
                    chinese: "阿里山線可以一站一站描完，之字形折返的地方會說明怎麼做。"
                ),
                Line(
                    english: "Level crossings appear where real-map roads meet tracks at ground level.",
                    chinese: "實景地圖的道路和地面軌道交會處也有平交道。"
                ),
                Line(
                    english: "Your primary schools and hospitals have new, detailed buildings.",
                    chinese: "自己蓋的國小與醫院換成更精細的新建築。"
                ),
                Line(
                    english: "Hong Kong stations stay Hong Kong-style when you expand them.",
                    chinese: "香港的車站擴建後仍是香港款的站房。"
                ),
                Line(
                    english: "Hillsides look like smooth slopes, and Rovaniemi's ground follows more precise terrain data.",
                    chinese: "山坡看起來是連續的坡；羅瓦涅米的地面改用更準的高程資料。"
                ),
                Line(
                    english: "After buying land, the expand-map controls fold into a round button.",
                    chinese: "擴建地圖買過地後，收成一顆圓形按鈕。"
                ),
            ],
            fixes: []
        ),
        // 146.
        Entry(
            id: "2026-11-24-146",
            items: [
                Line(
                    english: "Change a train's type after it is on a line, or change a whole line's trains at once from the Lines panel.",
                    chinese: "線上有車之後也能換車型；路線面板可以把整條線的車一次換成另一款。"
                ),
                Line(
                    english: "Buy trains straight from the catalog in the fleet overview, then assign them to a line.",
                    chinese: "在車隊總覽的型錄就能買車，買下後再配屬到路線。"
                ),
                Line(
                    english: "Track laying starts with a choice: ordinary track, or a straddle monorail, maglev or suspended monorail guideway.",
                    chinese: "鋪軌先選軌道種類：一般軌道，或跨座式單軌、磁浮、懸吊式單軌的軌道梁。"
                ),
                Line(
                    english: "Monorail, maglev and suspended trains run on their own guideways, with platforms level with their doors.",
                    chinese: "單軌、磁浮與懸吊式單軌列車在自己的軌道梁上跑，月台和車門一樣高。"
                ),
                Line(
                    english: "The red commuter train is now the Keikyu New 1000, with a finer model: bogies and wheels, and its own look from afar.",
                    chinese: "紅色通勤車正名為京急新1000形，換上更精細的模型：看得到轉向架與車輪，遠看也有自己的樣子。"
                ),
                Line(
                    english: "The steam train pulls wooden coaches.",
                    chinese: "蒸汽列車拉的客車換成木造客車。"
                ),
                Line(
                    english: "The Formosa Star's coaches take the Chu-Kuang coach's body, painted pink.",
                    chinese: "環島之星的客車換成莒光客車的車身，漆成粉紅色。"
                ),
                Line(
                    english: "A train's card shows that train's own model, with its name and performance beside it.",
                    chinese: "列車卡的縮圖畫的是這款車自己的樣子，車名與性能並在一旁。"
                ),
                Line(
                    english: "Taiwan's ground follows more precise terrain data, so lines meet far fewer false slopes.",
                    chinese: "台灣的地面高度改用更準的地形資料，沿線假的陡坡少了很多。"
                ),
                Line(
                    english: "When you buy a branch line, its short bridges over streams are laid as bridges, as on the real line.",
                    chinese: "收購支線時，過溪的短橋照真實鋪成橋。"
                ),
                Line(
                    english: "The diesel express runs with the DR3100's real acceleration and braking.",
                    chinese: "柴聯自強號照 DR3100 實車的加速與減速跑。"
                ),
                Line(
                    english: "Bicycles stand in racks by bus stops and station exits, and in a shed at the company's schools.",
                    chinese: "腳踏車停進車架，在公車站旁與車站出口旁；公司蓋的學校有腳踏車棚。"
                ),
            ],
            fixes: [
                Line(
                    english: "Tapping Arrange in the fleet roster no longer freezes the app, even with many trains or the phone held sideways.",
                    chinese: "運用表點「編排」不再卡住閃退，列車多或橫拿時也一樣。"
                ),
                Line(
                    english: "The type catalog opened from a train's card changes that train, not whichever train is selected.",
                    chinese: "從列車卡打開的車種型錄，改的一定是那列車。"
                ),
                Line(
                    english: "The DR1000 is no longer taken for the diesel express: its card shows the DR1000.",
                    chinese: "DR1000 不再被當成柴聯自強號，列車卡畫的是 DR1000。"
                ),
                Line(
                    english: "On a phone held sideways, the depot mode's siding choices stay in reach.",
                    chinese: "手機橫拿時，機廠模式的股道選項不再被擠出卡片。"
                ),
                Line(
                    english: "Lesson 1's last step opens its card once the first fare comes in and asks you to tap Finish Tutorial.",
                    chinese: "教學第 1 關最後一步收到車資後，卡片會打開，請你按「完成教學」。"
                ),
                Line(
                    english: "Skipping a lesson step picks the tool and mode the next steps need, and the card says what is still missing.",
                    chinese: "略過教學的步驟後，會替你選好工具與模式，還缺什麼也會告訴你。"
                ),
                Line(
                    english: "The Taoyuan Airport MRT on its real timetable runs late far less in the early morning and the afternoon peak.",
                    chinese: "桃園機捷照真實時刻表跑時，清晨與下午尖峰的誤點少了很多。"
                ),
                Line(
                    english: "Wulai's green cabin is no longer called a crystal cabin.",
                    chinese: "烏來纜車的綠色車廂不再被叫成水晶吊廂。"
                ),
                Line(
                    english: "No other temple stands inside the Wen Wu Temple any more.",
                    chinese: "文武廟裡不再疊著另一座廟。"
                ),
            ]
        ),
        // 145.
        Entry(
            id: "2026-11-23-145",
            items: [
                Line(
                    english: "Fukuoka's pedestrian signal boxes are dark, like the real ones.",
                    chinese: "福岡的行人號誌燈箱改成深色，和真的一樣。"
                ),
                Line(
                    english: "The Finnish night train has a double-deck seating car.",
                    chinese: "芬蘭夜車多了一節雙層座車。"
                ),
                Line(
                    english: "The Finnish night train has a restaurant car.",
                    chinese: "芬蘭夜車多了一節餐車。"
                ),
                Line(
                    english: "The EMU100 has its own 3D model.",
                    chinese: "EMU100 自強號有自己的 3D 模型。"
                ),
                Line(
                    english: "The garage has Hong Kong's Peak Tram car.",
                    chinese: "車庫多了香港山頂纜車的車廂。"
                ),
                Line(
                    english: "Monorail trains have a 3D model instead of a box.",
                    chinese: "單軌列車有 3D 模型，不再是方塊。"
                ),
                Line(
                    english: "Maglev trains have a 3D model instead of a box.",
                    chinese: "磁浮列車有 3D 模型，不再是方塊。"
                ),
                Line(
                    english: "Light monorail trains hang from their beam as a 3D model instead of a box.",
                    chinese: "輕型單軌列車有懸吊式的 3D 模型，不再是方塊。"
                ),
                Line(
                    english: "The Midsummer Formosa's steam locomotive is a new CT273 model.",
                    chinese: "仲夏寶島號的蒸汽機車換成新的 CT273 模型。"
                ),
                Line(
                    english: "Long ferry routes in Hong Kong are sailed by a catamaran.",
                    chinese: "香港較長的渡輪航線改由雙體船行駛。"
                ),
                Line(
                    english: "The Wulai cable car has its two cabins, one green and one red, passing each other.",
                    chinese: "烏來纜車換成兩部對開的車廂，一綠一紅。"
                ),
                Line(
                    english: "The high-speed stations at Miaoli, Changhua, Yunlin and Chiayi have their own buildings.",
                    chinese: "高鐵苗栗、彰化、雲林、嘉義站有了自己的站房。"
                ),
                Line(
                    english: "Pingxi and Rinan stations are drawn as their own timber station houses.",
                    chinese: "平溪站與日南站畫成各自的木造站房。"
                ),
                Line(
                    english: "Jingtong on the Pingxi Line and Checheng on the Jiji Line have timber stations modelled on the real ones.",
                    chinese: "平溪線菁桐、集集線車埕換上照真實站房做的木造車站。"
                ),
                Line(
                    english: "Hexing and Neiwan on the Neiwan Line have stations modelled on their real buildings.",
                    chinese: "內灣線合興、內灣換成照真實站房做的樣子。"
                ),
                Line(
                    english: "Shanjia on the Western Line and Shifen on the Pingxi Line have stations modelled on their real buildings.",
                    chinese: "台鐵山佳、平溪線十分換上照真實站房做的車站。"
                ),
                Line(
                    english: "Small stations on the Nordic map are yellow timber station houses.",
                    chinese: "北歐地圖的小站改成黃色的木造站房。"
                ),
                Line(
                    english: "Level crossings have barrier machines with striped arms and warning lights; the arms come down before a train arrives and rise once it has passed, over a yellow-hatched road.",
                    chinese: "平交道有了柵欄機：黃黑相間的欄杆與警示燈，列車快到時放下、過了才升起，路面畫上黃色網狀線。"
                ),
                Line(
                    english: "The moon in the night sky shows its real phase and stands where the real moon is.",
                    chinese: "夜空的月亮照真實的月相與位置出現，有圓有缺。"
                ),
                Line(
                    english: "Hong Kong's small stations are new station houses modelled on real ones.",
                    chinese: "香港的小車站換上照真實車站做的新站房。"
                ),
                Line(
                    english: "The back stays of Rovaniemi's Lumberjack's Candle bridge are separate cables, anchored on the abutment.",
                    chinese: "羅瓦涅米蠟燭橋的背索拆成一根一根，落在橋台上。"
                ),
                Line(
                    english: "Night markets have strings of bulbs that light up after dark, striped canopies and snack carts, and temples have a Tiangong burner and a pair of stone lions.",
                    chinese: "夜市有了入夜會亮的燈泡串、紅白帆布棚與小吃推車，廟前多了天公爐與一對石獅。"
                ),
                Line(
                    english: "The Tian Tan Buddha and Po Lin Monastery stand at Ngong Ping, where the cable car ends.",
                    chinese: "昂坪纜車終點旁多了天壇大佛與寶蓮禪寺。"
                ),
                Line(
                    english: "The red and green post boxes on the pavements are new, with a slot frame on each and a lid over the box.",
                    chinese: "人行道上的紅綠郵筒換新：投信口有白框，方箱上加頂蓋。"
                ),
                Line(
                    english: "The stations you build have a dark edge along the roof.",
                    chinese: "自己蓋的車站屋頂加了一圈深色邊。"
                ),
                Line(
                    english: "Stations on the ground have footbridges or underpass stairs, and island platforms have transfer signs.",
                    chinese: "地面車站有了跨站天橋或地下道入口，島式月台有轉乘指示牌。"
                ),
                Line(
                    english: "Hong Kong: M+ stands in West Kowloon beside Kowloon station, a thin tall slab across the middle of its long dark podium, as surveyed.",
                    chinese: "香港西九文化區多了 M+：九龍站旁，長長的深色基座正中立著一片薄薄的高樓，大小與位置照實測。"
                ),
                Line(
                    english: "Hong Kong: the Hong Kong Palace Museum stands by the harbour in West Kowloon, wider at each storey up.",
                    chinese: "香港西九文化區多了香港故宮文化博物館：在海邊，一層比一層往外挑。"
                ),
                Line(
                    english: "Bicycles are parked by some bus stops; in Taiwan, rows of orange public bicycles too.",
                    chinese: "有些公車站旁停著腳踏車；台灣還看得到一排橘色的公共自行車。"
                ),
                Line(
                    english: "People seen close up now differ: office workers, students, elders, travellers with suitcases, someone under an umbrella.",
                    chinese: "近看街上與月台的人不再都一樣：有上班族、學生、長者、拉行李的旅客和撐傘的人。"
                ),
                Line(
                    english: "New landmarks: Ci'en Pagoda, Lalu Island and the front and rear halls of Wenwu Temple at Sun Moon Lake, the National Taichung Theater and Luce Chapel in Taichung, Weiwuying in Kaohsiung and Chihkan Tower in Tainan.",
                    chinese: "新地標：日月潭慈恩塔、拉魯島、文武廟前後殿，台中歌劇院、路思義教堂，高雄衛武營，台南赤崁樓。"
                ),
                Line(
                    english: "Guandu Bridge spans the Tamsui River: three red arches, the middle one highest, with cars crossing on top.",
                    chinese: "淡水河上多了關渡大橋：三座紅色拱橋，中間最高，車子從橋上開過。"
                ),
                Line(
                    english: "The big welcome canopy in front of Hualien station is a waved timber canopy like the real one.",
                    chinese: "花蓮車站前的迎客大傘換成照真實做的木構波浪雨棚。"
                ),
            ],
            fixes: [
                Line(
                    english: "Tapping Arrange on the train roster no longer closes the app.",
                    chinese: "點車隊運用表的「編排」不再閃退。"
                ),
                Line(
                    english: "Fukuoka's water towers stand properly on the ground, on open legs.",
                    chinese: "福岡給水塔的底部改正，好好站在地上。"
                ),
                Line(
                    english: "The Taoyuan Airport MRT no longer jams after it is rebuilt.",
                    chinese: "機場捷運改建後不再卡車。"
                ),
                Line(
                    english: "At large text sizes, the Build, Station and Remove row stays at the top of the network tool's card instead of being pushed out of reach.",
                    chinese: "字放大時，建設工具上排的「建造、車站、拆除」不再被擠出畫面。"
                ),
                Line(
                    english: "Something you have just built that lies under the details card or a panel moves into view.",
                    chinese: "剛蓋好的東西若被資訊卡或面板蓋住，地圖會移過去讓你看到。"
                ),
                Line(
                    english: "Lessons ring and number the towns to link on the map, so you can find them while zooming out.",
                    chinese: "教學課會在地圖上圈出要連的城鎮並標上號碼，拉遠時找得到。"
                ),
                Line(
                    english: "Station names near the bottom of the map no longer cover their station, and tutorial step counts and panel titles are no longer cut off.",
                    chinese: "地圖下方的站名不再蓋住車站，教學的步數與面板標題也不再被切掉。"
                ),
                Line(
                    english: "On iPad, the start screen's menu stands near the middle instead of the top half.",
                    chinese: "iPad 開始畫面的選單站在畫面中間，不再擠在上半部。"
                ),
            ]
        ),
        // 144.
        Entry(
            id: "2026-11-22-144",
            items: [
                Line(
                    english: "Fukuoka's streets have Japanese traffic lights, pedestrian lights, utility poles, street lights and bus stops.",
                    chinese: "福岡的街道換上日本的紅綠燈、行人燈、電線桿、路燈與公車站牌。"
                ),
                Line(
                    english: "Small stations you build in Fukuoka have wooden station houses, and Fukuoka's gas holders and water towers stand where they really are.",
                    chinese: "在福岡蓋的小站換成木造站房，福岡的球形瓦斯槽與給水塔也照真實位置立起來。"
                ),
                Line(
                    english: "The train catalogue shows each train as its 3D model, and a train's card shows one name.",
                    chinese: "車種型錄改用 3D 列車模型圖，列車卡只留一個車名。"
                ),
                Line(
                    english: "Hong Kong's Central waterfront has its observation wheel, beside the Star Ferry piers.",
                    chinese: "香港中環海濱多了摩天輪，就在天星碼頭旁。"
                ),
                Line(
                    english: "Changhua's Baguashan has its Great Buddha, and Kaohsiung's Lotus Pond its Dragon and Tiger Pagodas.",
                    chinese: "彰化八卦山多了大佛，高雄蓮池潭多了龍虎塔。"
                ),
                Line(
                    english: "Taipei's Dazhi has the Miramar Ferris wheel, and Tamsui its Fort San Domingo.",
                    chinese: "台北大直多了美麗華摩天輪，淡水多了紅毛城。"
                ),
            ],
            fixes: [
                Line(
                    english: "A junction of divided roads has one set of zebra crossings, not a heap of them.",
                    chinese: "分隔道路的路口只畫一套斑馬線，不再擠成一坨。"
                ),
                Line(
                    english: "One-way streets have lane lines instead of a centre line, and their traffic goes one way.",
                    chinese: "單行道不畫中心線，改畫車道線，車也只往一個方向開。"
                ),
                Line(
                    english: "Trains heading for a set platform keep to their own track, so fewer late runs in Hong Kong.",
                    chinese: "開往指定月台的列車照自己的軌道走，香港晚點的班次變少。"
                ),
                Line(
                    english: "With VoiceOver, each row of the train catalogue is a button again.",
                    chinese: "使用 VoiceOver 時，車種型錄的每一列又能當按鈕點。"
                ),
            ]
        ),
        // 143.
        Entry(
            id: "2026-11-21-143",
            items: [
                Line(
                    english: "On the full-screen station page, its sections sit on four pages: operations, passengers, surroundings, and freight; a wide screen shows two columns.",
                    chinese: "車站頁蓋滿畫面時分成營運、旅客、周邊與土地、貨運與拆除四頁，畫面寬時分兩欄。"
                ),
                Line(
                    english: "Changing lines takes as long as the walk between the two lines' platforms: across the platform is quickest, and stations show it.",
                    chinese: "轉乘時間看兩條線停的月台：對面月台轉乘最快，走天橋、上下樓較久；車站頁與挑月台時看得到。"
                ),
                Line(
                    english: "A full-screen train catalogue: sort by type, price, seats, speed or cost, and show only what you can afford.",
                    chinese: "車種型錄改成全螢幕，可依類別、價格、每節人數、速度、成本排序，也能只看買得起的。"
                ),
                Line(
                    english: "Hong Kong's Peak has the Peak Tower, and the harbour has its ferries and two kinds of pier.",
                    chinese: "香港太平山頂多了凌霄閣，維港多了港內渡輪與兩款碼頭。"
                ),
                Line(
                    english: "Rovaniemi has four landmarks: the Lumberjack's Candle Bridge, Arktikum, the church and Santa Claus Village.",
                    chinese: "羅瓦涅米多了四座地標：蠟燭橋、Arktikum 玻璃長廊、羅瓦涅米教堂、北極圈聖誕老人村。"
                ),
                Line(
                    english: "Rovaniemi's night train carries car carriers, closed and open, at its end.",
                    chinese: "羅瓦涅米夜車車尾掛上汽車運輸車，有封閉式與露天式。"
                ),
                Line(
                    english: "New train models: the MTR South Island Line, TEMU2000 and TEMU1000, and the EMU900's cab with its bright green band.",
                    chinese: "新的列車模型：港鐵南港島綫、台鐵 TEMU2000 與 TEMU1000 整列，EMU900 換新車臉、腰帶改亮綠。"
                ),
                Line(
                    english: "Taiwan's street lights, utility poles, traffic lights, rubbish trucks and recycling trucks have new models.",
                    chinese: "台灣的路燈、電線桿、紅綠燈、垃圾車與資源回收車換上新模型。"
                ),
            ],
            fixes: [
                Line(
                    english: "A diagonal road's fork no longer takes an extra cell.",
                    chinese: "斜拖道路的分岔不再多佔一格。"
                ),
                Line(
                    english: "Road bridges over rivers and the sea stand above the water.",
                    chinese: "過河、過海的公路橋抬高到水面上，不再貼著水。"
                ),
                Line(
                    english: "Holding the phone sideways, the folded tutorial card no longer covers the ✓.",
                    chinese: "手機橫拿時，摺起的教學卡片不再蓋住 ✓。"
                ),
                Line(
                    english: "A line that cannot be removed says why before you confirm.",
                    chinese: "刪不了的路線，確認視窗會先說明原因。"
                ),
                Line(
                    english: "Tapping your own track beside a ferry station selects the track.",
                    chinese: "在渡輪站旁點自己的軌道，照常選到軌道。"
                ),
            ]
        ),
        // 142.
        Entry(
            id: "2026-11-20-142",
            items: [
                Line(
                    english: "Fukuoka opens: fly there from Taoyuan or Kaohsiung, download its map, and run its three subway lines with their own trains.",
                    chinese: "福岡開放：從桃園或高雄飛福岡，下載地圖後經營市營地鐵三條線，跑的是福岡自己的列車。"
                ),
                Line(
                    english: "Fukuoka's 3D map has Japanese streets and buildings, Fukuoka Tower, the Dome and Hakata Station.",
                    chinese: "福岡的 3D 地圖有日本的街道與建築、福岡塔、巨蛋與博多站。"
                ),
                Line(
                    english: "Hong Kong, Rovaniemi and Fukuoka have their own tourist spots, and visitors come by train.",
                    chinese: "香港、羅瓦涅米、福岡都有自己的觀光景點，遊客會搭車來玩。"
                ),
                Line(
                    english: "Tap a real ferry station to open its ferry; piers stand at the real terminals.",
                    chinese: "點真實的渡輪站就能開航，碼頭照真實位置，航線繞過岬角。"
                ),
                Line(
                    english: "Your own houses, shops and office blocks look like real Taiwanese buildings up close.",
                    chinese: "自己蓋的住宅、商店與辦公大樓，近看換成台灣街上的透天厝、騎樓店面與辦公樓。"
                ),
                Line(
                    english: "Stations you build use new station buildings.",
                    chinese: "自己蓋的車站與小站換上新的站房。"
                ),
                Line(
                    english: "Rovaniemi has Finnish wooden houses and flats, and new Finnish trains, night sleepers among them.",
                    chinese: "羅瓦涅米多了北歐木屋與公寓，還有芬蘭的新機車、雙層控制車與臥鋪夜車。"
                ),
                Line(
                    english: "Platform name boards follow each system's own style.",
                    chinese: "月台站名牌依各地系統換上自己的樣式：福岡、台灣捷運、港鐵、芬蘭。"
                ),
                Line(
                    english: "Cable cars light up at night, and Ngong Ping has its own cabins.",
                    chinese: "纜車天黑後亮燈，昂坪纜車換上自己的吊廂。"
                ),
                Line(
                    english: "Holding the phone sideways, the tools sit at the right edge, under your thumb.",
                    chinese: "手機橫拿時，資料、路線、建設搬到右邊，拇指就按得到。"
                ),
                Line(
                    english: "Put the Christmas livery on every passenger line in one tap.",
                    chinese: "聖誕塗裝可以一鍵套到全部客運路線。"
                ),
                Line(
                    english: "Level crossings show their flangeways and wing rails in 3D.",
                    chinese: "平面交叉在 3D 裡畫出輪緣槽與翼軌。"
                ),
                Line(
                    english: "The station master sometimes flies to the platform you are watching.",
                    chinese: "站長黃山雀白天偶爾會飛到你正在看的月台。"
                ),
                Line(
                    english: "Hong Kong's Sunny Bay and Tsing Yi each have one island where two lines meet.",
                    chinese: "香港欣澳、青衣兩站照真實收成一座島，兩條線同島轉乘。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fukuoka's Airport and Nanakuma Lines keep to time at peak hours; the Nanakuma Line comes with its depot.",
                    chinese: "福岡空港線、七隈線尖峰不再晚點；七隈線連橋本機廠一起買。"
                ),
                Line(
                    english: "Lok Ma Chau's peak trains on Hong Kong's East Rail Line come as often as the timetable says.",
                    chinese: "港鐵東鐵綫落馬洲尖峰的班距回到時刻表的樣子。"
                ),
                Line(
                    english: "Hongshulin has enough tracks for the Blue Coast Line's trains to stay overnight.",
                    chinese: "紅樹林站照真實鋪足股道，藍海線的車可以在紅樹林過夜。"
                ),
                Line(
                    english: "Laying track clears only the real buildings it actually covers.",
                    chinese: "鋪軌道、月台與站房時，只清掉真的壓到的建築。"
                ),
                Line(
                    english: "Melody previews play even with the phone on silent.",
                    chinese: "試聽到站鈴與發車旋律時，手機靜音也聽得到。"
                ),
                Line(
                    english: "Sanying Line's early train at Yingtao Fude leaves on time instead of waiting behind an empty train.",
                    chinese: "三鶯線鶯桃福德的早班車不再被空車擋住，準時發車。"
                ),
            ]
        ),
        // 141.
        Entry(
            id: "2026-11-19-141",
            items: [
                Line(
                    english: "A track you draw across another at the same height makes a level crossing where they meet.",
                    chinese: "畫線越過同一高度的軌道時，交會處自動做成平面交叉。"
                ),
                Line(
                    english: "Write your own departure melody in the melody workshop and give it to any station.",
                    chinese: "在旋律工作坊寫自己的發車旋律，指定給想要的車站。"
                ),
                Line(
                    english: "Platforms have station name boards along their backs.",
                    chinese: "平面、高架、地下月台的背面立起站名牌。"
                ),
                Line(
                    english: "Rovaniemi's streets have Finnish bus shelters, street lights, give-way signs, roundabout lines and street name signs.",
                    chinese: "羅瓦涅米多了芬蘭的候車亭、路燈、讓路標誌、圓環讓路線與路名牌。"
                ),
                Line(
                    english: "Remove a downloaded map's data in Settings, or download it again.",
                    chinese: "設定裡可以刪除已下載的地圖資料，或重新下載。"
                ),
                Line(
                    english: "Zhuzhong has side platforms with an island between the two lines, all on one viaduct.",
                    chinese: "竹中站照真實配成兩側月台加一座島，兩條線同在高架一層。"
                ),
                Line(
                    english: "Hong Kong's 3D blocks draw faster, and saves with many Taiwan lines run more smoothly.",
                    chinese: "香港 3D 街區畫得更快，台灣買很多線的存檔跑得更順。"
                ),
            ],
            fixes: [
                Line(
                    english: "The last train gets into its terminus even when trains done for the day fill a platform there.",
                    chinese: "收班車占著終點月台時，末班車改進另一個空月台。"
                ),
                Line(
                    english: "The rebuilt Taoyuan Airport MRT no longer jams.",
                    chinese: "機場捷運改建線不再卡死。"
                ),
                Line(
                    english: "Official departure melody 2 plays its first, highest note.",
                    chinese: "官方發車旋律二開頭最高的那個音會響出來。"
                ),
                Line(
                    english: "Binhai Shalun has one island platform, and the Blue Coast Line runs through from Hongshulin.",
                    chinese: "濱海沙崙站照真實只剩一座島，藍海線從紅樹林直通，不用在沙崙轉車。"
                ),
            ]
        ),
        // 140.
        Entry(
            id: "2026-11-19-140",
            items: [
                Line(
                    english: "Real lines that share a station are sold together, so you buy the whole group at once.",
                    chinese: "共用車站的真實路線改成一起收購，一次買下整組。"
                ),
                Line(
                    english: "Cable car mode can lay the real Sun Moon Lake, Wulai and Ngong Ping cable cars, and visitors nearby ride them.",
                    chinese: "纜車模式可以照真實路線拉日月潭、烏來、昂坪纜車，附近景點的遊客會來搭。"
                ),
                Line(
                    english: "Tsing Ma Bridge has its towers and cables, and Danjiang Bridge its tower and stay cables.",
                    chinese: "青馬大橋有了橋塔與主纜，淡江大橋有了橋塔與斜拉索。"
                ),
                Line(
                    english: "Sun Moon Lake has its pier, boats, Wenwu Temple and pavilion.",
                    chinese: "日月潭多了碼頭、遊艇、文武廟與涼亭。"
                ),
                Line(
                    english: "Underground stations show their platforms, and bought underground stations lie in tunnels.",
                    chinese: "地下車站畫出月台，收購的真實地下站照真實鋪進隧道。"
                ),
                Line(
                    english: "Every platform has the same benches, vending machines and signs.",
                    chinese: "平面、高架、地下月台都放上同一套長椅、販賣機與看板。"
                ),
                Line(
                    english: "Choose each station's arrival chime and departure melody; there are now six melodies.",
                    chinese: "可以替每一站選到站鈴與發車旋律，發車旋律加到六首。"
                ),
                Line(
                    english: "Rovaniemi's trains are Finland's Sr2 locomotives with double-deck coaches.",
                    chinese: "羅瓦涅米的列車換成芬蘭 Sr2 電力機車與雙層客車。"
                ),
                Line(
                    english: "Elevated roads stand higher, and new parts of the 3D map appear faster.",
                    chinese: "高架道路蓋得更高，3D 地圖補畫新地方更快。"
                ),
            ],
            fixes: [
                Line(
                    english: "A line you remove and buy back returns to its old place.",
                    chinese: "刪掉再買回來的路線會回到原本的位置。"
                ),
                Line(
                    english: "Lines sharing a station always have platforms side by side at one height.",
                    chinese: "共用車站的路線，月台一律並排在同一高度。"
                ),
                Line(
                    english: "Tsing Ma Bridge's road no longer sinks to the sea, and Hong Kong's hillside roads lie level.",
                    chinese: "青馬大橋公路不再沉到海面，香港山坡路不再傾斜。"
                ),
                Line(
                    english: "Screen doors, queue lines and stop signs match where trains really stop.",
                    chinese: "月台門、排隊線與停車位置牌照列車實際停的位置排。"
                ),
                Line(
                    english: "A game plays out the same at normal and ten-times speed.",
                    chinese: "一倍速和十倍速玩出來的結果一樣。"
                ),
            ]
        ),
        // 139.
        Entry(
            id: "2026-11-18-139",
            items: [
                Line(
                    english: "Hong Kong's East Rail, South Island and Disneyland Resort lines run their own real trains.",
                    chinese: "香港東鐵綫、南港島綫、迪士尼綫換上自己的真實列車。"
                ),
                Line(
                    english: "At night only the windows of Hong Kong's trains light up, not their doors and frames.",
                    chinese: "港鐵列車夜裡只有窗戶亮，門與窗框不再跟著發光。"
                ),
                Line(
                    english: "Following or driving a train, each line plays its own departure melody as the doors close.",
                    chinese: "跟著列車或駕駛時，關門前會響那條路線自己的發車旋律。"
                ),
                Line(
                    english: "Real lines you buy have platform screen doors where the real stations do, full or half height.",
                    chinese: "收購的真實路線，月台照真實裝上全高或半高的月台門。"
                ),
                Line(
                    english: "A station's card shows the real station's name in its other language under its name.",
                    chinese: "車站卡片的站名下面，多一行真實車站的原文名字。"
                ),
                Line(
                    english: "Rovaniemi's streets have Finland's own signals, street lights and bus stops, and no traffic lights at roundabouts.",
                    chinese: "羅瓦涅米街上換成芬蘭的號誌、路燈與站牌，圓環不再裝紅綠燈。"
                ),
                Line(
                    english: "Ballast trains are made of Taiwan Railway's hopper wagons.",
                    chinese: "砂石列車換成台鐵的石斗車。"
                ),
            ],
            fixes: [
                Line(
                    english: "Two lines sharing a station now have their platforms side by side at one height, not one stacked above the other.",
                    chinese: "兩條線共用車站時，月台並排在同一高度，不再一座疊在另一座上方。"
                ),
                Line(
                    english: "Hong Kong's South Island line no longer misses trains at the peaks.",
                    chinese: "香港南港島綫尖峰不再漏發班次。"
                ),
                Line(
                    english: "Roads crossing on one bridge deck stand at their own levels, and ramp edges no longer show under the main road.",
                    chinese: "同一座橋上交叉的道路照各自樓層分高度，引道邊緣不再畫進主線底下。"
                ),
                Line(
                    english: "The Hong Kong map fetches its new version itself instead of staying on the built-in data.",
                    chinese: "香港地圖遇到舊版會自己要新版，不再停在「使用內建資料」。"
                ),
            ]
        ),
        // 138.
        Entry(
            id: "2026-11-18-138",
            items: [
                Line(
                    english: "Rovaniemi opens: pick it from the new-game list from the start.",
                    chinese: "羅瓦涅米開放：新遊戲的地圖清單一開始就能選。"
                ),
                Line(
                    english: "Rovaniemi's track belongs to the state: buying a line costs nothing for the track.",
                    chinese: "羅瓦涅米的軌道屬於國家，買線不用付鋪軌的錢。"
                ),
                Line(
                    english: "Rovaniemi has snowy trees, frozen rivers, the northern lights on clear nights, and reindeer by Santa Claus Village.",
                    chinese: "羅瓦涅米樹帶雪、河結冰，晴夜有極光，聖誕老人村旁有馴鹿。"
                ),
                Line(
                    english: "Buying Hong Kong's South Island or Tung Chung line builds its real depot, where trains spend the night.",
                    chinese: "香港新買南港島綫、東涌綫時會蓋出真實車廠，收班後列車回廠。"
                ),
                Line(
                    english: "Hong Kong's Tuen Ma line has its own eight-car train.",
                    chinese: "香港屯馬綫有自己的 8 節列車。"
                ),
                Line(
                    english: "Hong Kong's countryside in 3D is coloured from real land use, and woods grow trees.",
                    chinese: "香港 3D 地圖的鄉間照真實土地上色，林地會長樹。"
                ),
                Line(
                    english: "Cars on Taiwan's streets are saloons, SUVs, vans and yellow taxis instead of boxes.",
                    chinese: "台灣街上的汽車換成轎車、休旅車、廂型車與黃色計程車。"
                ),
                Line(
                    english: "Freight trains show what they carry, and stations with a freight yard show it beside the track.",
                    chinese: "貨運列車看得出載了什麼，有貨運場的車站旁邊有貨場。"
                ),
                Line(
                    english: "High-speed, metro and Wenhu line trains are as long as the real ones.",
                    chinese: "高鐵、捷運與文湖線的列車照真車的長度排。"
                ),
                Line(
                    english: "Motorways no longer ride over every hill, and ramps come down to the ground inside their bridges.",
                    chinese: "國道不再跟著山起伏，匝道與引道在橋裡就下到地面。"
                ),
                Line(
                    english: "The theme is now a minuet for piano and strings, and in December it takes turns with the winter music.",
                    chinese: "主題曲換成鋼琴與弦樂的小步舞曲，12 月起與冬季曲輪流播放。"
                ),
            ],
            fixes: [
                Line(
                    english: "Real trains on the map no longer have a double-width gap between cars.",
                    chinese: "地圖上真實列車的車廂之間，縫隙不再是兩倍寬。"
                ),
                Line(
                    english: "Laying track, the end no longer snaps to a spot beside another track.",
                    chinese: "鋪軌時終點不會再停在另一條軌道旁邊。"
                ),
                Line(
                    english: "Zuoying's roof frame no longer shows as white stripes across the trains.",
                    chinese: "左營站屋頂骨架不再像一排白條橫過列車。"
                ),
            ]
        ),
        // 137.
        Entry(
            id: "2026-11-17-137",
            items: [
                Line(
                    english: "The 3D map opens faster the first time.",
                    chinese: "第一次打開 3D 地圖變快了。"
                ),
                Line(
                    english: "The E200 electric locomotive is rebuilt, its roof and sides closer to the real one.",
                    chinese: "台鐵 E200 電力機車重做，車頂與車身側面更像真車。"
                ),
                Line(
                    english: "Tall buildings in 3D have five kinds of windows, and balconies, sunshades and bay windows up close.",
                    chinese: "3D 高樓多了五種窗戶，近看有陽台、遮陽板與凸窗。"
                ),
                Line(
                    english: "Hong Kong's buildings look like Hong Kong: residential towers, tong lau and glass towers.",
                    chinese: "香港的建物換成香港的樣子：住宅塔、唐樓與玻璃帷幕。"
                ),
                Line(
                    english: "Taiwan's countryside in 3D is coloured from real land cover, and forests grow trees.",
                    chinese: "台灣 3D 地圖的鄉間照真實土地上色，森林會長樹。"
                ),
                Line(
                    english: "Sunrise and sunset in 3D follow the place and the game's date.",
                    chinese: "3D 地圖的日出日落照所在地與遊戲日期。"
                ),
                Line(
                    english: "The theme has a new melody, and winter music plays from 1 December to 6 January.",
                    chinese: "主題曲改版；12 月 1 日到 1 月 6 日換成冬季曲。"
                ),
                Line(
                    english: "Laying track colours the preview by how fast a curve can be run, and the end snaps to track beside it.",
                    chinese: "鋪軌預覽依彎道能跑多快上色，拖到旁邊的軌道時終點會對齊。"
                ),
                Line(
                    english: "Roads you draw run straight and smooth, and join the streets they meet.",
                    chinese: "自己畫的路又直又順，接到街道時路口會接起來。"
                ),
                Line(
                    english: "Shifen can be rebuilt with an island platform after you buy it.",
                    chinese: "買下的十分可以改成島式月台。"
                ),
            ],
            fixes: [
                Line(
                    english: "Settings now use the Hong Kong map you downloaded.",
                    chinese: "設定的香港地圖下載後，現在會真的用上。"
                ),
                Line(
                    english: "On Hong Kong's South Island and Tung Chung lines, idle trains blocking a full end run empty to the other end.",
                    chinese: "香港南港島綫與東涌綫收班後一端停滿時，擋路的空車會開去另一端。"
                ),
                Line(
                    english: "A train no longer waits behind a spare train on its platform; it takes an empty one on the way.",
                    chinese: "備用車占著月台時，後面的車在路上就改進空的月台。"
                ),
                Line(
                    english: "A Christmas livery picked in a game never saved by hand stays after the app restarts.",
                    chinese: "沒手動存過的新遊戲，選的聖誕塗裝重開 App 不再不見。"
                ),
            ]
        ),
        // 136.
        Entry(
            id: "2026-11-17-136",
            items: [
                Line(
                    english: "Hong Kong has the Hong Kong Convention and Exhibition Centre in 3D.",
                    chinese: "香港 3D 地圖多了香港會議展覽中心。"
                ),
                Line(
                    english: "From 1 December to 6 January, a Christmas livery for a passenger line adds a snowy roof, wreaths and lights, and a ribbon on the lead car.",
                    chinese: "12 月 1 日到 1 月 6 日，聖誕塗裝會替列車加上雪頂、花環與燈，頭車繫緞帶。"
                ),
            ],
            fixes: [
                Line(
                    english: "On an iPhone held sideways with large text, the ✕ ✓ buttons for double track and platform spots no longer squeeze off the screen.",
                    chinese: "iPhone 橫拿、字級調大時，鋪雙線與選月台的 ✕ ✓ 不再擠出畫面。"
                ),
                Line(
                    english: "With signalling on, trains that only stop at a terminal no longer cut in front of trains that still have to go on, so fewer trains wait on one another.",
                    chinese: "管制開著時，只是進終點停著的列車不再搶在還要往前開的車前面，互相等的情況變少。"
                ),
            ]
        ),
        // 135.
        Entry(
            id: "2026-11-17-135",
            items: [
                Line(
                    english: "Laying track shows a cleaner screen: what has nothing to do with the track is put away, and a stretch that cannot be built says why and what would work.",
                    chinese: "鋪軌時畫面更乾淨：和這段軌道無關的東西先收起，不能鋪時才說原因與建議。"
                ),
                Line(
                    english: "Hong Kong has the HSBC Main Building in 3D.",
                    chinese: "香港 3D 地圖多了滙豐總行大廈。"
                ),
                Line(
                    english: "Settings, under Map, say whether the Hong Kong map is downloaded, downloading or using the built-in data.",
                    chinese: "設定的「地圖」多一列，看得到香港地圖是已下載、下載中，還是使用內建資料。"
                ),
                Line(
                    english: "From 1 December to 6 January, stations and their entrances hang Christmas lights, and big stations have a Christmas tree in front.",
                    chinese: "12 月 1 日到 1 月 6 日，站房與出入口掛上聖誕燈串，大站站前有聖誕樹，晚上會亮。"
                ),
                Line(
                    english: "In those weeks a passenger line's settings can give its trains a Christmas livery.",
                    chinese: "同一段期間，客運路線的設定可以替列車換上聖誕塗裝。"
                ),
            ],
            fixes: [
                Line(
                    english: "With signalling off, trains in a depot no longer wait on one another until most of the next day's trains never leave.",
                    chinese: "關掉行車管制後，機廠裡的列車不再互相等到第二天大半班次發不出去。"
                ),
                Line(
                    english: "With signalling off, trains that block one another are marked on the map, and one is let through each minute.",
                    chinese: "行車管制關著時，互相擋住的列車會在地圖上標出來，每分鐘放一列先走。"
                ),
                Line(
                    english: "On an iPhone held sideways, the card no longer covers the reason a stretch of track cannot be built.",
                    chinese: "iPhone 橫拿鋪軌時，卡片不再蓋住不能鋪的原因。"
                ),
                Line(
                    english: "Eight of Hong Kong's landmarks no longer flicker as the camera moves.",
                    chinese: "香港八棟地標在鏡頭移動時不再閃爍。"
                ),
            ]
        ),
        // 134.
        Entry(
            id: "2026-11-16-134",
            items: [
                Line(
                    english: "Hong Kong has eight landmarks in 3D: ICC, Two IFC, Central Plaza, the Bank of China Tower, Cheung Kong Center, The Center, the Clock Tower and the Cultural Centre.",
                    chinese: "香港 3D 地圖多了八棟地標：環球貿易廣場、國金二期、中環廣場、中銀大廈、長江中心、中環中心、尖沙咀鐘樓、文化中心。"
                ),
                Line(
                    english: "Hong Kong's Airport Express, Tung Chung line and urban line trains have finer doors and windows, a light grey roof and air-conditioning units.",
                    chinese: "機場快綫、東涌綫、市區綫的列車門窗分得更細，車頂改淺灰，加上冷氣機。"
                ),
                Line(
                    english: "A depot's shed and stabling shelter have a silver-grey metal roof.",
                    chinese: "機廠的檢修庫與駐車棚換上銀灰色的鐵皮屋頂。"
                ),
            ],
            fixes: [
                Line(
                    english: "The Taoyuan Airport MRT and the Wenhu line no longer leave out a few of the day's trains.",
                    chinese: "機場捷運與文湖線一天裡不再少發幾班車。"
                ),
                Line(
                    english: "With an iPhone held sideways, the roster's Arrange page is no longer hidden under the notch.",
                    chinese: "iPhone 橫拿時，運用表「編排」頁的車名不再被瀏海擋住。"
                ),
                Line(
                    english: "A building that was drawn twice in the 3D map is drawn once, so its outline no longer doubles.",
                    chinese: "3D 地圖裡同一棟被畫兩次的建物只畫一次，輪廓不再重疊。"
                ),
                Line(
                    english: "The Pingxi and Neiwan lines are bought with their real island platforms, and the island list no longer names light rail stops.",
                    chinese: "收購平溪線、內灣線時，十分、竹東等站直接鋪成島式月台；島式站清單不再列出輕軌的站。"
                ),
            ]
        ),
        // 133.
        Entry(
            id: "2026-11-15-133",
            items: [
                Line(
                    english: "Hong Kong's Airport Express and Tung Chung line run their own trains, and four urban lines run the urban line train.",
                    chinese: "機場快綫、東涌綫換上自己的列車；荃灣、港島、觀塘、將軍澳綫跑市區綫列車。"
                ),
                Line(
                    english: "Commuter trains of four or more cars with no model set are drawn as a red commuter car with doors, windows and lamps.",
                    chinese: "沒有指定車型的 4 節以上通勤車，3D 地圖畫成有門窗、車燈的紅色通勤車。"
                ),
                Line(
                    english: "A depot's shed is as long as its sidings, with their tracks, and as tall as the trains kept there.",
                    chinese: "機廠的檢修庫照股道長度與股數蓋，高度配合停在這裡的列車。"
                ),
                Line(
                    english: "Up close, people on platforms, forecourts, streets and bus stops are commuters; further away they stay as before.",
                    chinese: "近看月台、站前、街上與公車站，行人換成通勤乘客；遠處照舊。"
                ),
                Line(
                    english: "Fishing harbours and wharves are harbours now, busy at lunch and sunset and quieter in the rain, with Longfeng and Budai added.",
                    chinese: "漁港與漁人碼頭獨立成港口碼頭：中午、傍晚兩波人潮，雨天少更多；多了龍鳳、布袋漁港。"
                ),
                Line(
                    english: "A line's own page has four tabs, Overview, Trains, Stops and Settings, and two columns on a wide screen.",
                    chinese: "路線詳情分成總覽、列車、停靠站、設定四頁；寬畫面分兩欄。"
                ),
                Line(
                    english: "The train roster has an Arrange page: drag unplanned trains in and see the gaps between two runs.",
                    chinese: "列車運用表多一頁「編排」：拖入還沒排的列車，兩趟之間畫出空檔。"
                ),
                Line(
                    english: "The follow cameras behind and above a train look further ahead along the line.",
                    chinese: "跟車的後方、上後方鏡頭視角縮窄，往行駛方向多看一段。"
                ),
            ],
            fixes: [
                Line(
                    english: "Hong Kong's trains are no longer drawn as three boxes, and have their real number of cars.",
                    chinese: "港鐵各綫的列車不再畫成三節方塊，節數照真實。"
                ),
                Line(
                    english: "The real-world demo no longer opens with an island rebuild card it cannot carry out.",
                    chinese: "實景示範一開局不再跳出改不了的島式站改建卡。"
                ),
                Line(
                    english: "The high-speed demo's Banqiao, already an island, is no longer listed for an island rebuild.",
                    chinese: "高鐵示範的板橋本來就是島式，不再列進改建清單。"
                ),
                Line(
                    english: "Signalling and laying track find their way faster, so big maps such as Hong Kong run more smoothly.",
                    chinese: "行車控制排路與鋪線變快，香港等大地圖比較不卡。"
                ),
            ]
        ),
        // 132.
        Entry(
            id: "2026-11-15-132",
            items: [
                Line(
                    english: "You can buy real air routes from the lines panel, choose flights and aircraft, and see them on the map.",
                    chinese: "路線面板可以收購機場真實的航線，選班數與飛機大小，2D 地圖畫出航線。"
                ),
                Line(
                    english: "Buying an air route to Hong Kong opens the Hong Kong map too.",
                    chinese: "收購一條飛香港的航線，也會開放香港地圖。"
                ),
                Line(
                    english: "Your routes' aircraft take off and land on their timetable on the 3D map, and you can follow one up to cruise.",
                    chinese: "買下的航線，飛機在 3D 地圖照時刻起降，可以跟著飛到巡航高度。"
                ),
                Line(
                    english: "Concerts and games are held at stadiums and arenas, exhibitions at exhibition halls.",
                    chinese: "演唱會、球賽辦在體育場與巨蛋，展覽在展覽館。"
                ),
                Line(
                    english: "Night markets fill in the evening; landmarks, museums and temples each draw visitors at their own times.",
                    chinese: "夜市傍晚熱鬧；地標、博物館、廟宇各有自己的人潮時段。"
                ),
                Line(
                    english: "Buying a real station lays its real platforms: an island where it has one, two sides where it has two.",
                    chinese: "收購真實車站時照真實月台型式鋪：島式站中間一座島，岸式站兩側各一座。"
                ),
                Line(
                    english: "A double-track station with two side platforms can be rebuilt as an island, one by one or all at once.",
                    chinese: "雙線岸式站可以改成島式月台；舊存檔的真實島式站可以一次改建。"
                ),
                Line(
                    english: "After each year's accounts, a year-end appraisal grades five things, with two new achievements.",
                    chinese: "每年結算後有年終考核，五項各給等第；另有兩個新成就。"
                ),
                Line(
                    english: "A leg of a line can have its own list of platforms, and switches can take time to throw.",
                    chinese: "路線的一段可以排月台清單；交通控制多「道岔扳轉要時間」。"
                ),
                Line(
                    english: "City buildings have more roof and wall colours, and the industrial yards have a coal bunker.",
                    chinese: "城市建築多幾種屋頂與牆色；工業區的空地多了儲煤台。"
                ),
            ],
            fixes: [
                Line(
                    english: "A bought real station's platforms can be lengthened, and high-speed platforms fit a whole train.",
                    chinese: "收購的真實車站月台可以加長、加月台軌道；高鐵月台停得下整列車。"
                ),
                Line(
                    english: "Stations on real viaducts, such as Qiyan, can be built when you trace a real line.",
                    chinese: "沿真實鐵路描線經過高架車站（奇岩等）時，蓋得了站與月台軌道。"
                ),
                Line(
                    english: "Hong Kong's island stations have island platforms, and its airport lines can be bought in any order.",
                    chinese: "香港真實島式站是島式月台；機場快綫、東涌綫、迪士尼綫任何順序都能收購。"
                ),
                Line(
                    english: "Stadiums, big sheds, huts and round walls no longer get windows they do not have.",
                    chinese: "體育館、大型廠房、小屋與圓牆不再畫出真實沒有的窗戶。"
                ),
                Line(
                    english: "A failed save when going back to the main screen no longer loses your game.",
                    chinese: "回主畫面時存檔失敗，不再丟掉原本那一局。"
                ),
                Line(
                    english: "The 3D map uses less memory.",
                    chinese: "3D 地圖用的記憶體比較少。"
                ),
            ]
        ),
        // 131.
        Entry(
            id: "2026-11-14-131",
            items: [
                Line(
                    english: "In a new game on realistic rules, passengers who wait too long leave; the station panel shows how many did.",
                    chinese: "寫實規則的新遊戲：乘客等太久會離開，車站面板寫著有多少人等太久走了。"
                ),
                Line(
                    english: "In a new game on realistic rules, taxes are settled once a year as in Taiwan, with a reminder a month before they are due.",
                    chinese: "寫實規則的新遊戲：稅照台灣的方式一年結算，繳稅前一個月站長會提醒。"
                ),
                Line(
                    english: "In a new game on realistic rules, when two trains want the same platform, the one that waited first goes in first.",
                    chinese: "寫實規則的新遊戲：兩列車要進同一座月台時，先等的先進。"
                ),
                Line(
                    english: "Crowds for concerts and games come before the start and after the end, and the news says when the event ends.",
                    chinese: "演唱會、球賽的人潮集中在開場前與散場後；消息卡寫著散場時間。"
                ),
                Line(
                    english: "A line's page and a station's page fill the screen; the list of lines stays beside the map.",
                    chinese: "路線詳情與車站詳情改成全螢幕；路線清單照舊在地圖旁。"
                ),
                Line(
                    english: "On the Hong Kong map, traffic keeps left, with Hong Kong's lights, double-decker buses, minibuses and taxis.",
                    chinese: "香港地圖的街上車靠左，有香港的紅綠燈、雙層巴士、小巴與計程車。"
                ),
                Line(
                    english: "Hong Kong International Airport is on the 3D map, and Hong Kong's buildings have their surveyed shapes and heights.",
                    chinese: "香港國際機場上了 3D 地圖；香港的建物改用政府測量的外形與高度。"
                ),
                Line(
                    english: "Ten of Taipei's temples, Lungshan Temple and Hsing Tian Kong among them, stand on the 3D map in their real shapes.",
                    chinese: "臺北十座寺廟（艋舺龍山寺、行天宮等）照真實外形出現在 3D 地圖。"
                ),
                Line(
                    english: "Stations that have island platforms in real life have them on the demo lines too.",
                    chinese: "示範路線上真實是島式月台的站，現在有島式月台。"
                ),
                Line(
                    english: "On the 3D map the real ground is smoothed first, so roads no longer rise and fall square by square.",
                    chinese: "3D 地圖的實景地面先整平，道路不再一格一格起伏。"
                ),
            ],
            fixes: [
                Line(
                    english: "After you buy a station, the real tracks and trains along that line make way, instead of doubling yours.",
                    chinese: "收購車站後，真實的軌道和列車整條讓開，不再疊成兩套。"
                ),
                Line(
                    english: "Hong Kong's Disneyland Resort Line, the Tseung Kwan O Line to LOHAS Park and the East Rail Line's Lok Ma Chau branch no longer jam.",
                    chinese: "香港迪士尼綫、將軍澳綫（康城）與東鐵綫落馬洲支線不再卡死。"
                ),
                Line(
                    english: "Trains no longer stop for good at a platform they cannot leave, and a stopped train says why.",
                    chinese: "列車不再開進走不下去的月台後一直停著；停住的列車寫得出原因。"
                ),
                Line(
                    english: "Placing a station levels the ground without a word when it can; when it cannot, it says what to do.",
                    chinese: "設站時能整平就直接整平，不再說坡度；整平不了只說一句該怎麼做。"
                ),
                Line(
                    english: "When you place a station the confirm box keeps clear of the line, and the build card no longer shows the price twice.",
                    chinese: "設站時確認框讓開路線；鋪軌的施工卡不再重複金額。"
                ),
                Line(
                    english: "When the list of lines is narrow, its filter and sort show as icons instead of cut-off words.",
                    chinese: "路線清單的工具列放不下字時，篩選與排序改成圖示。"
                ),
                Line(
                    english: "Long names on the build cards are no longer cut off in English.",
                    chinese: "英文的建造卡片，長名稱不再被截斷。"
                ),
                Line(
                    english: "Saving, loading and going back to the main screen are quicker, and large networks run smoother.",
                    chinese: "存檔、讀檔、回主畫面比較快；大路網跑起來比較順。"
                ),
            ]
        ),
        // 130.
        Entry(
            id: "2026-11-14-130",
            items: [
                Line(
                    english: "Hong Kong is a new map, with its buildings in 3D and the MTR’s lines to buy. Start on Taiwan or on Hong Kong; the other opens once an airport that flies there has 500 passengers on your trains in one day.",
                    chinese: "新地圖「香港」，3D 有建物、可收購港鐵。台灣、香港選一張開始；飛另一邊的機場一天有 500 人搭你的列車，另一張就開。"
                ),
                Line(
                    english: "Tap a stretch of track with the select tool to close it: trains take another way or wait. If a train is on it, it closes once the train has passed; you can cancel that, or open the track again.",
                    chinese: "選取工具點一段軌道可以封閉：列車改走別條路或等候；上面有車就等它通過再封，可取消，也能再開放。"
                ),
                Line(
                    english: "In management mode you can take term loans of 1 to 10 years: the rate is fixed when you sign, and you pay it all back when due, or early.",
                    chinese: "經營模式可以借定期貸款：1 到 10 年，利率簽約時固定，到期一次還本付息，也能提前還。"
                ),
                Line(
                    english: "The economy view fills the screen, in four pages: Overview, Loans, Fares and Reports.",
                    chinese: "經濟明細改成全螢幕，分總覽、借款、票價、報表四頁。"
                ),
                Line(
                    english: "A sight's card shows about how many visitors it has in a year, from the Tourism Administration's figures.",
                    chinese: "景點卡片寫著這個景點一年約有多少遊客（交通部觀光署的統計）。"
                ),
                Line(
                    english: "At night on the 3D map the city goes dark: windows, street lights, stations and your tracks and trains are lit.",
                    chinese: "3D 地圖的夜晚：城市暗下來，亮著的是窗戶、路燈、車站，以及你的軌道與列車。"
                ),
                Line(
                    english: "By day the 3D map's roofs are a shade darker and blocks are tinted by what they are used for; station buildings stand out more.",
                    chinese: "3D 地圖白天的屋頂深一些，街廓的地面依用途帶點顏色；站房在地圖上比較清楚。"
                ),
                Line(
                    english: "On real-world maps, blocks with few real buildings get houses along their streets, and the blocks beside Kaohsiung Station are no longer empty.",
                    chinese: "實景地圖上真實建物稀疏的街廓，沿街補上房子；高雄車站旁的街廓不再是空地。"
                ),
                Line(
                    english: "When trains wait at both ends of a single track, the one that waited first goes first, and the other says which train it is letting go first.",
                    chinese: "單線兩端都有列車在等時，先等的先走；讓路的列車會寫「讓某某先走」。"
                ),
                Line(
                    english: "Hong Kong's map has its hills and sea: the 2D map shades the hills, and on the 3D map the ground rises and falls as it really does.",
                    chinese: "香港地圖有了山和海：2D 地圖看得到山影，3D 地圖的地面照真實的高低起伏。"
                ),
                Line(
                    english: "Your company's land now rises with the city round it, and what you build lifts the land nearby: shops lift homes, offices lift shops.",
                    chinese: "公司建物的地會跟著周圍漲；你蓋的東西也帶動附近地價，例如商店讓住宅漲、辦公讓商店漲。"
                ),
                Line(
                    english: "Adding a train to a line also shows about what that train would make a day.",
                    chinese: "加開一列車時，也看得到這列車大約一天賺多少。"
                ),
                Line(
                    english: "A city whose sights your railway brings many visitors to can be titled mostly tourism.",
                    chinese: "鐵道載很多遊客去景點的城市，稱號會是「以觀光為主」。"
                ),
            ],
            fixes: [
                Line(
                    english: "Driving by hand, when you come in too fast for the stopping assist, the stopping bar says so: brake first.",
                    chinese: "手動駕駛進站太快、輔助停車接不了手時，停車條會寫「太快，先煞車」。"
                ),
                Line(
                    english: "With unlimited funds on, loans are paused: you cannot borrow or pay back until you turn it off.",
                    chinese: "資金無限開著時貸款暫停，不能借也不能還，關掉後照常。"
                ),
                Line(
                    english: "Zoomed far out on the 3D map, station buildings no longer disappear, and the outer city no longer comes and goes as you pan.",
                    chinese: "3D 地圖拉遠時，車站的站房不再消失；平移時外圈的城市不會一下有一下沒有。"
                ),
                Line(
                    english: "High speeds run smoother on a network with many trains.",
                    chinese: "列車多的路網，高倍速時比較順。"
                ),
                Line(
                    english: "On double track, a train takes a free platform as it leaves, and no longer flashes deadlocked on every run.",
                    chinese: "複線上的列車發車時就換到空的月台，不再每趟閃一下「互相卡住」。"
                ),
                Line(
                    english: "The 3D map no longer stalls for a moment at midnight, when the day's flights change.",
                    chinese: "3D 地圖過午夜換日時，不再因為換當天航班卡一下。"
                ),
                Line(
                    english: "On real-world maps, the 3D map no longer shows sandy squares beside stations or scattered blue specks on the ground.",
                    chinese: "實景地圖的 3D 地圖上，車站旁不再有土黃色方塊，地上也沒有零星的藍色碎塊。"
                ),
            ]
        ),
        // 129.
        Entry(
            id: "2026-11-13-129",
            items: [
                Line(
                    english: "On real-world maps, the 3D map now shows intercity coaches driving their routes on their timetables, and a coach station at each coach stop.",
                    chinese: "實景地圖的 3D 地圖上，看得到長途客運照班次沿路線行駛，客運站的位置也有一座客運站。"
                ),
                Line(
                    english: "Driving by hand has a stopping assist: slow down first and it brakes the last metres onto the stopping point. A run it helps earns at most half the bonus; turn it off in the view menu.",
                    chinese: "手動駕駛多了輔助停車：先把速度降下來，最後幾公尺幫你停準。用了輔助獎金最多一半，可在視角選單關掉。"
                ),
            ],
            fixes: [
                Line(
                    english: "After a run driven by hand stops, the look from the side stands nearer the train.",
                    chinese: "手動駕駛停穩後從旁邊看成績時，鏡頭離列車近一些。"
                ),
                Line(
                    english: "Opening the 3D map no longer freezes for a moment on a big network.",
                    chinese: "路網大的存檔，開 3D 地圖時不再卡住一下。"
                ),
                Line(
                    english: "Zoomed all the way out, the 3D map fills in everything you can see instead of leaving bare ground, and the view stops at the map's edge.",
                    chinese: "3D 地圖拉到最遠時，看得到的地方都會補上地面與道路，不再留一大片空地；鏡頭也不會拖出地圖外。"
                ),
                Line(
                    english: "The 3D map runs smoother zoomed far out: distant small streets and buildings are left out, main roads, rivers and railways stay.",
                    chinese: "3D 地圖拉遠時比較順：很遠的小路與小建築不畫，幹道、河流、鐵路照舊。"
                ),
            ]
        ),
        // 128.
        Entry(
            id: "2026-11-13-128",
            items: [
                Line(
                    english: "Intercity coaches now run on real-world maps, on their real timetables. Between two stations with a direct coach, some passengers take the coach instead; where a coach stop is beside your station, people getting off change to your trains.",
                    chinese: "實景地圖上，真實的長途客運照班次自己跑：有直達客運的兩站，部分旅客改搭客運；客運站旁有你的車站，下車的人轉搭你的車。"
                ),
                Line(
                    english: "A station that serves a coach stop has an Intercity Coaches section: today's coaches and passengers, and how many changed to or from your trains.",
                    chinese: "服務到客運站的車站，面板多了「長途客運」一節：今天的班次、旅客，以及有多少人和你的列車轉乘。"
                ),
                Line(
                    english: "Jiji and Bao'an station buildings: a station you renamed no longer shows the real station's name on its board.",
                    chinese: "集集、保安站房：你改過名字的車站，站名牌不再寫真實的站名。"
                ),
                Line(
                    english: "Driving by hand: over the last 200 m a stopping bar shows how far the stopping point is and whether you passed it, a marker stands beside the track, and once stopped you see the train from the side with your result.",
                    chinese: "手動駕駛進站最後 200 公尺有停車條，看離停車點多遠、有沒有過頭；軌道旁有停車標，停穩後從旁邊看成績。"
                ),
                Line(
                    english: "Laying track now tells you once that holding the height figure and sliding raises or lowers that end. The station master's advice shows when a tap takes you there, and the train diagram says how to zoom.",
                    chinese: "鋪軌時會提示一次：按住高度那一格上下滑可架高或挖低。站長的建議能點的有記號；運行圖寫了怎麼縮放。"
                ),
            ],
            fixes: [
                Line(
                    english: "The 3D map draws far less on a large network with many bought real lines: it uses about a third less memory and runs smoother.",
                    chinese: "路網大、買了很多真實路線時，3D 地圖畫的東西少很多：記憶體少用約三分之一，也比較順。"
                ),
                Line(
                    english: "A high-speed line laid with Lay the real lines here now runs high-speed trains at high-speed line speeds; metro, light rail and the Alishan line run their own trains too. Lines laid earlier change when laid again.",
                    chinese: "用「鋪好這一帶的真實路線」鋪的高鐵現在是高鐵車與高鐵的速度；捷運、輕軌、林鐵也是自己的車。舊的線要重鋪才換。"
                ),
                Line(
                    english: "The Airport MRT can be bought wherever your map starts, and Kaohsiung's metro runs trains when laid with Lay the real lines here.",
                    chinese: "機場捷運不論開局選哪裡都買得成；用「鋪好這一帶的真實路線」鋪的高雄捷運有車在跑了。"
                ),
                Line(
                    english: "Aircraft no longer jump to new places at midnight.",
                    chinese: "午夜時飛機不再突然換位置。"
                ),
                Line(
                    english: "The collection's Aircraft page and the Attractions panel open faster, and tapping an aircraft opens that one.",
                    chinese: "圖鑑飛機頁與觀光景點面板開得比較快；點哪一架飛機就開哪一架。"
                ),
                Line(
                    english: "The driving lever no longer jumps after a drag is interrupted.",
                    chinese: "駕駛拉桿拖到一半被打斷後不會亂跳。"
                ),
                Line(
                    english: "Tapping a station with an aircraft taxiing nearby selects the station.",
                    chinese: "車站旁有飛機滑行時，點車站就是選車站。"
                ),
            ]
        ),
        // 127 (and 124 to 126, which went out without an entry).
        Entry(
            id: "2026-11-12-127",
            items: [
                Line(
                    english: "On the 3D map, airports have runways, aprons and terminals; aircraft park at the stands and take off and land with the day's flights, and the runway lights come on at night.",
                    chinese: "3D 地圖看得到機場：跑道、停機坪、航廈，飛機停在機位上，也照當天航班起降，晚上跑道有燈。"
                ),
                Line(
                    english: "Real-world maps have 12 airports. Build a station where trains call within 800 m of a terminal and its passengers ride your trains.",
                    chinese: "實景地圖共有 12 座機場。在航廈 800 公尺內蓋一座有列車停靠的車站，旅客就搭你的車。"
                ),
                Line(
                    english: "Tap an airport on the map to see today's flights, domestic and international passengers, and where the flights go.",
                    chinese: "點地圖上的機場，看今天的航班、國內線與國際線旅客，還有飛往哪裡各幾班。"
                ),
                Line(
                    english: "Tap an aircraft that is moving on the 3D map to follow it: from behind, from the side or from a cabin window. At night its lights are on.",
                    chinese: "在 3D 地圖點一架在動的飛機就能跟著看：後方、旁邊、機艙窗；晚上機身有燈。"
                ),
                Line(
                    english: "The collection has an Aircraft page: four aircraft and two airports to look at in 3D, and the airports of your map.",
                    chinese: "圖鑑多了「飛機」頁：四種飛機和兩座機場可以近看 3D，還有這張地圖的機場。"
                ),
                Line(
                    english: "Drive a train yourself: follow one on the 3D map, tap Drive and bring it to a stop at the next station. A good stop on time earns a bonus.",
                    chinese: "手動駕駛：在 3D 地圖跟著一列車按「駕駛」，開到下一站停好；停得準又準點有獎金。"
                ),
                Line(
                    english: "While you drive, the next station is in a bar at the top and the speed and the lever are at the edge, so the track ahead stays clear.",
                    chinese: "駕駛時下一站在上方一條，速度與拉桿在邊上，前方的軌道不再被擋住。"
                ),
                Line(
                    english: "Jiji and Bao'an stations have their real wooden station buildings on the 3D map.",
                    chinese: "集集、保安車站在 3D 地圖換成真的木造站房。"
                ),
                Line(
                    english: "A new building, the Railway Museum: its red-brick hall shows the trains your company has owned, and you can walk through the exhibits.",
                    chinese: "新建物「鐵道博物館」：紅磚館舍展示公司擁有過的車，可以進館一件一件看。"
                ),
                Line(
                    english: "A station's platforms can be made longer without removing them first, and so can a track added with Platform Track.",
                    chinese: "車站的月台可以直接加長，不用先拆；用「月台軌道」加的那一股也可以。"
                ),
                Line(
                    english: "Before you buy trains, you are told about how much they will earn a day.",
                    chinese: "買車時先告訴你這些車大約一天賺多少。"
                ),
                Line(
                    english: "A building's card shows what you paid and what it is worth now.",
                    chinese: "建物卡看得到當初花多少、現在值多少。"
                ),
                Line(
                    english: "Cities have a size title and a type, at the bottom of Goals, and you are told when a city moves up.",
                    chinese: "城市有規模稱號與類型，在「目標」最下面；城市升級時會告訴你。"
                ),
                Line(
                    english: "The 3D map shows underground lines: trains in tunnels with their headlights on the walls.",
                    chinese: "3D 地圖看得到地下：隧道裡的列車，車頭燈照在牆上。"
                ),
                Line(
                    english: "Buttons and panels have sounds, and reaching a goal plays a short tune.",
                    chinese: "按鈕與面板有聲音，達成目標時有一段短音樂。"
                ),
                Line(
                    english: "The app icon and the map's floating buttons have the new glass look.",
                    chinese: "App 圖示與地圖上的浮動按鈕換成新的玻璃樣式。"
                ),
            ],
            fixes: [
                Line(
                    english: "A large network with many trains runs more smoothly.",
                    chinese: "路網大、列車多的時候比較順。"
                ),
                Line(
                    english: "The 3D map runs more smoothly in rain.",
                    chinese: "3D 地圖下雨時比較順。"
                ),
                Line(
                    english: "Selling a building and rebuilding it every year no longer makes money.",
                    chinese: "每年把建物賣掉再重蓋，不再穩賺。"
                ),
                Line(
                    english: "Attractions you can reach by building a station are no longer folded away as outside the map.",
                    chinese: "自己蓋車站到得了的景點，不再收進地圖外。"
                ),
                Line(
                    english: "On the Neiwan Line, the stationmaster's advice now matches the goals.",
                    chinese: "內灣線站長的建議和目標一致了。"
                ),
                Line(
                    english: "In the museum, a train type bought today is listed as not yet on show instead of not yet owned.",
                    chinese: "博物館裡今天剛買的車種寫「還沒展出」，不再寫「還沒擁有」。"
                ),
            ]
        ),
        // 123.
        Entry(
            id: "2026-11-09-123",
            items: [
                Line(
                    english: "The 3D map has nine more real station buildings: Keelung, Chiayi, Tainan, Beimen, Fenqihu, Alishan, Wushulin, Xihu and Qiaotou.",
                    chinese: "3D 地圖多了 9 座真實站房：基隆、嘉義、臺南、北門、奮起湖、阿里山、烏樹林、溪湖、橋頭。"
                ),
                Line(
                    english: "A new challenge, Neiwan Line: Into the Hakka Hills, with three new characters: Granny Peng, Uncle Luo and Xiaoyu.",
                    chinese: "新挑戰「內灣線：駛進客家山城」，有三個新角色：彭阿婆、阿羅伯、小宇。"
                ),
                Line(
                    english: "On the 3D map, temples, courtyard houses and old shophouses have Chinese roofs and red-brick fronts, and Keelung South station's canopy has its roof frame and skylights.",
                    chinese: "3D 地圖的廟宇、三合院、老街屋有中式屋頂與紅磚立面；基隆南站雨棚有屋頂結構與天窗。"
                ),
                Line(
                    english: "Electric trains hum as they speed up and brake, and go quiet when coasting.",
                    chinese: "電車加速和煞車時有馬達聲，惰行時安靜。"
                ),
                Line(
                    english: "When you cannot afford a building, the message says where nearby it costs less.",
                    chinese: "錢不夠蓋建物時，說明會指出附近哪裡蓋得起。"
                ),
                Line(
                    english: "The tourism page says what attractions do, and the ones outside your map are folded away.",
                    chinese: "觀光頁只說景點做什麼，地圖外的景點收起來。"
                ),
                Line(
                    english: "On the high-speed demo, the fares page shows the high-speed fares passengers pay.",
                    chinese: "高鐵示範的票價頁寫出旅客實際付的高鐵票價。"
                ),
                Line(
                    english: "When the tutorial ends, you are told how to pass the first lesson.",
                    chinese: "教學結束時告訴你第 1 關怎麼過關。"
                ),
                Line(
                    english: "On iPad in Split View or Slide Over, sheets open at half height so the map stays in view.",
                    chinese: "iPad 分割畫面或 Slide Over 時，下半卡開半高，看得到地圖。"
                ),
            ],
            fixes: [
                Line(
                    english: "The Taoyuan Airport MRT can be rebuilt right after the first night's last train, a day sooner.",
                    chinese: "機場捷運第一晚收班後就能改建，早一天。"
                ),
                Line(
                    english: "On the Taoyuan Airport MRT, trains between Huanbei and Airport Terminal 1 now run on the second afternoon, and far fewer trips are missed all day.",
                    chinese: "機場捷運第 2 天下午環北到機場第一航廈不再停開，全天沒發的班次少很多。"
                ),
                Line(
                    english: "From the second lesson on, platform mode can remove platforms again.",
                    chinese: "教學第 2 課起，月台模式又能拆月台。"
                ),
                Line(
                    english: "The speed hint no longer closes a route map or other window you have open.",
                    chinese: "倍速提示不會再把開著的路線圖等畫面關掉。"
                ),
                Line(
                    english: "Opening the map and laying track leave the screen less busy, so it answers sooner.",
                    chinese: "開地圖和鋪軌後背景少算很多，畫面比較快有反應。"
                ),
                Line(
                    english: "On a Mac, settings say Mac.",
                    chinese: "在 Mac 上，設定寫 Mac。"
                ),
                Line(
                    english: "Correction to the last build: tapping a station is no quicker; what got faster are the passenger arcs of stations and lines on the map.",
                    chinese: "更正上一版：點車站本身沒有變快；變快的是地圖上車站和路線的旅客去向弧線。"
                ),
                Line(
                    english: "Correction to the last build: only the Taoyuan Airport MRT can be rebuilt as the real railway, at Chang Gung Hospital.",
                    chinese: "更正上一版：照真實改建只有機場捷運的長庚醫院站一段。"
                ),
                Line(
                    english: "Correction to the last build: the Taoyuan Airport MRT jams much less, not never; the extra trips are under simple rules, and a few evening trips still do not run.",
                    chinese: "更正上一版：機場捷運卡住少很多，但沒有完全不卡；多開的班次是簡單規則下的，傍晚仍有幾班沒開。"
                ),
                Line(
                    english: "Correction to an earlier build: the cab window view glides at 10× and 60×; 1× is unchanged.",
                    chinese: "更正之前的版本：車窗視角滑行連貫的是 10 倍速和 60 倍速，1 倍速沒有改。"
                ),
                Line(
                    english: "Correction to an earlier build: on the Kaohsiung Circular Light Rail, empty trains run shorter distances, not fewer trips.",
                    chinese: "更正之前的版本：高雄環狀輕軌的空車是跑得比較短，趟數沒有變少。"
                ),
            ]
        ),
        // 122.
        Entry(
            id: "2026-11-08",
            items: [
                Line(
                    english: "Track height is now set right on the preview bar: press and drag the ↕ cell up or down to change the end height in metres.",
                    chinese: "鋪軌時按住上方預覽列的「↕」格上下滑，就能調終點高度（公尺）。"
                ),
                Line(
                    english: "The real lines for sale are listed nearest first, and the ones you cannot buy yet are greyed out with how far away they are.",
                    chinese: "可買的真實路線依距離由近到遠排，買不到的灰掉，並寫約幾公里外。"
                ),
                Line(
                    english: "The Taoyuan Airport MRT you already bought can be rebuilt as the real railway at Chang Gung Hospital; if something is in the way, the card says where.",
                    chinese: "已收購的機場捷運可選擇照真實改建長庚醫院站一段，被擋住時會說哪裡。"
                ),
                Line(
                    english: "The 3D map opens on the nearest track when you open it with the whole island in view, shows the game clock in the corner, and distant windows now light up at night.",
                    chinese: "從全台進 3D 會開在最近的軌道上；角落有遊戲時鐘，遠處夜窗也會亮。"
                ),
                Line(
                    english: "Taiwan Railway has the new timetable, and Tainan station and its tracks are now drawn underground, as they have been since the line moved underground.",
                    chinese: "臺鐵換上台南地下化後的新時刻表，臺南站與鄰近軌道改畫成地下。"
                ),
                Line(
                    english: "Track numbers also keep clear of station circles and waiting-passenger bubbles.",
                    chinese: "軌道編號也避開站點圓圈和候車人數泡泡。"
                ),
                Line(
                    english: "The train card has Follow beside its title, and the game menu has a Trains and 3D City entry.",
                    chinese: "列車卡的「跟隨」移到標題旁；☰ 選單新增「列車與 3D 城市」。"
                ),
                Line(
                    english: "On iPad, the tutorial frames both towns, sheets use the full height, settings say iPad, and the start screen has two columns.",
                    chinese: "iPad 上教學框住兩座城鎮、下半卡開成全高、設定寫對裝置、開始畫面分兩欄。"
                ),
            ],
            fixes: [
                Line(
                    english: "The passenger arcs of a station or a line appear on the map much sooner.",
                    chinese: "地圖上車站和路線的旅客去向弧線出現得快很多。"
                ),
                Line(
                    english: "After you buy a large line such as the Wenhu line, fast speeds keep up again.",
                    chinese: "收購文湖線這類大路線後，高倍速又跑得動了。"
                ),
                Line(
                    english: "The map library is upgraded, which fixes a possible crash while labels are drawn.",
                    chinese: "地圖套件升級，修掉一個畫站名時可能的當機。"
                ),
                Line(
                    english: "The line page no longer zooms out to the whole island, and the first message of a new line counts trains and stops correctly.",
                    chinese: "路線頁不再縮到整個台灣；開線訊息照實際列數和站數寫。"
                ),
                Line(
                    english: "A bought line shows its first-day loss correctly, and a waiting train's label names the blocking train only once.",
                    chinese: "收購當天的虧損算對了；等進路標籤只在最近一列寫擋住的車名。"
                ),
                Line(
                    english: "A train following another no longer stops on track the line only uses the other way, so the Taoyuan Airport MRT jams much less.",
                    chinese: "跟著前車走的列車不再停在逆向軌道上，機場捷運互等卡死少很多。"
                ),
                Line(
                    english: "A newly bought Taoyuan Airport MRT now runs about fourteen more trips a day, because trains ending at Airport Terminal 1 can wait at another platform and mostly no longer block the express.",
                    chinese: "現在買下機場捷運，每天多開約十四班；在第一航廈站結束的車停到另一個月台，大多不再卡住直達車。"
                ),
            ]
        ),
        // 121.
        Entry(
            id: "2026-11-08-121",
            items: [
                Line(
                    english: "Track building lets you raise or lower the end of the track yourself for bridges and tunnels, and when a track is refused it offers a height that works.",
                    chinese: "鋪軌時可以自己調終點的高度（橋、隧道），被拒絕時直接給你一個能過的高度。"
                ),
                Line(
                    english: "On a single line with three trains, one tap adds the passing loops it needs.",
                    chinese: "單線上跑三列車時，一鍵加齊需要的待避線。"
                ),
                Line(
                    english: "Track numbers on the map keep clear of switches and station names, and can be turned off in the layers list.",
                    chinese: "地圖上的軌道編號避開道岔和站名，可在圖層清單關掉。"
                ),
                Line(
                    english: "The layers bar on the map can be folded away.",
                    chinese: "地圖上的圖層列可以收起來。"
                ),
                Line(
                    english: "The Collection now shows the ferries as 3D ships, and has a new Cable Car page.",
                    chinese: "圖鑑的渡輪改用 3D 船展示，並新增纜車頁。"
                ),
                Line(
                    english: "The 3D map shows eleven real station buildings (Taiwan Railway and high-speed rail) in their real places, with the tracks left clear and windows lit at night.",
                    chinese: "3D 地圖多了 11 個真實站房外觀（臺鐵與高鐵），照真實位置放，軌道讓開，晚上亮窗。"
                ),
                Line(
                    english: "A new game opens on the first town, and the help page's search box no longer covers the first entry.",
                    chinese: "新遊戲開場直接框住第一座城鎮；說明頁的搜尋框不再蓋住第一條。"
                ),
                Line(
                    english: "A heat map now outlines the tracks so they stay visible.",
                    chinese: "熱圖開著時，軌道多一圈白邊，看得到。"
                ),
            ],
            fixes: [
                Line(
                    english: "The tutorial card no longer covers buttons, banners or the clock, and the tutorial now says to press \u{2715} to finish building.",
                    chinese: "教學卡片不再擋住按鈕、通知和時鐘，教學也改成「按 ✕ 結束建造」。"
                ),
                Line(
                    english: "Notices at the top of the map keep their width when a side panel is open, the speed warning shows in full, and income pop-ups fade out before the status bar.",
                    chinese: "開側面板時地圖上緣的通知不再被擠窄，倍速提示完整顯示，收入飄字在狀態列前淡出。"
                ),
                Line(
                    english: "The \"where people are\" legend is no longer hidden behind the station master.",
                    chinese: "「哪裡人多」圖例不再被站務員蓋住。"
                ),
                Line(
                    english: "After you buy a real line, the 2D map runs smoother, and the line page opens with less stutter.",
                    chinese: "收購真實路線後 2D 地圖比較順，路線頁打開不再卡一下。"
                ),
                Line(
                    english: "Pausing, resuming or changing speed no longer makes the game stall on the hour.",
                    chinese: "暫停、繼續或換速度，整點不再卡一下。"
                ),
                Line(
                    english: "Three trains on one single line no longer lock up.",
                    chinese: "單線上三列車不再卡死。"
                ),
                Line(
                    english: "A depot no longer shows \"crowded\" or a service area, and the service-area switch now really turns it off.",
                    chinese: "機廠不再顯示「擠」和服務圈，服務圈開關關了就真的關。"
                ),
                Line(
                    english: "On the high-speed demo, Liujia Depot now sits north of the Touqian River instead of over the water.",
                    chinese: "高鐵示範的六家基地收在頭前溪北岸，不再蓋在河上。"
                ),
            ]
        ),
        // 120.
        Entry(
            id: "2026-11-07-120",
            items: [
                Line(
                    english: "The tracks into a depot you build now fan out like a real train yard.",
                    chinese: "自己蓋的機廠，進出的分岔改成像真實車場的扇形。"
                ),
                Line(
                    english: "The high-speed demo's northern end now has Nangang Sidings and Liujia Depot beside Hsinchu, laid out as in real life.",
                    chinese: "高鐵示範北端：南港留置線和新竹旁的六家基地，照真實配置。"
                ),
                Line(
                    english: "On the Kaohsiung Circular Light Rail, the depot's tracks now run in a strip along the line like the real Light Rail Depot, so empty trains run shorter distances.",
                    chinese: "高雄環狀輕軌的機廠照真實輕軌機廠沿線排成一條帶，空車跑得比較短。"
                ),
                Line(
                    english: "The 3D map shows road tunnel mouths, and lights glow at night.",
                    chinese: "3D 地圖多了公路隧道口，晚上的燈有光暈。"
                ),
            ],
            fixes: [
                Line(
                    english: "At 10× speed game time keeps up, even with trains waiting at stations to depart.",
                    chinese: "10 倍速時遊戲時間跟得上，有車在站上等出發也不再拖慢。"
                ),
                Line(
                    english: "Correction to the last build: the cab window view only now glides smoothly instead of jerking, at 10× and 60×.",
                    chinese: "更正上一版：車窗視角走走停停，這一版才真的改好，10 倍速和 60 倍速都滑行連貫。"
                ),
                Line(
                    english: "Following a train in 3D no longer drops you back to 2D after a short while.",
                    chinese: "3D 跟車不會沒多久自己跳回 2D。"
                ),
                Line(
                    english: "The 3D map uses less memory.",
                    chinese: "3D 地圖比較省記憶體。"
                ),
                Line(
                    english: "The Wenhu Line runs late less often in realistic mode.",
                    chinese: "文湖線擬真模式誤點變少。"
                ),
                Line(
                    english: "Vehicle dispatch on the Kaohsiung Circular Light Rail is more accurate.",
                    chinese: "高雄環狀輕軌的車輛調度更準。"
                ),
            ]
        ),
        // 119.1.
        Entry(
            id: "2026-11-07-119-1",
            items: [
                Line(
                    english: "The Kaohsiung Circular Light Rail can now be bought: it follows the real tracks, has a light rail depot, and keeps running every trip with traffic control off.",
                    chinese: "高雄環狀輕軌開放收購：照真實股道鋪、有輕軌機廠，行車控制關掉也不漏班。"
                ),
                Line(
                    english: "Cable car cabins now change with the place: near Sun Moon Lake you get the Sun Moon Lake cabin, and the cabin glass is clear.",
                    chinese: "纜車吊廂照地點換，日月潭附近是日月潭吊廂，玻璃改透明。"
                ),
                Line(
                    english: "Real-world buildings along a street now show arcade pillars, window grilles, air conditioners, upright signs and rooftop add-ons.",
                    chinese: "實景建物沿街立面多了騎樓柱、鐵窗、冷氣機、直立招牌和頂樓加蓋。"
                ),
                Line(
                    english: "The Changhua Roundhouse now has locomotives parked in its stalls.",
                    chinese: "彰化扇形車庫的庫位停著機車。"
                ),
            ],
            fixes: [
                Line(
                    english: "Laying track or adding a platform on the 3D map now redraws only the area around it, so it feels smoother.",
                    chinese: "3D 地圖鋪軌、加月台只重畫周圍，操作更順。"
                ),
                Line(
                    english: "The 3D map uses less memory.",
                    chinese: "3D 地圖比較省記憶體。"
                ),
                Line(
                    english: "The cab window view no longer jerks along in fits and starts.",
                    chinese: "車窗視角走走停停的問題修好了。"
                ),
                Line(
                    english: "After you rebuild a real-world line, the whole scene updates with it.",
                    chinese: "改建實景線後，整片場景跟著更新。"
                ),
                Line(
                    english: "The picture no longer jumps after you pause.",
                    chinese: "暫停後畫面不再跳一下。"
                ),
                Line(
                    english: "Small fixes to the sights panel and a few other spots.",
                    chinese: "觀光景點面板等幾處小修。"
                ),
            ]
        ),
        // 118.1.
        Entry(
            id: "2026-11-06-118-1",
            items: [
                Line(
                    english: "On the Wenhu Line you buy, the Muzha and Neihu depots are laid out like the real yards, with an extra track in and out of the depot, and buying costs a little less.",
                    chinese: "收購的文湖線，木柵、內湖機廠照真實車場鋪，多一條進出機廠的線，收購也便宜一點。"
                ),
                Line(
                    english: "On the Taoyuan Airport MRT you buy, express trains stop only at the real express stations, and Chang Gung Memorial Hospital has passing tracks on both sides.",
                    chinese: "收購的桃園機場捷運，直達車照真實的站停車，長庚醫院兩側有待避線。"
                ),
                Line(
                    english: "With traffic control on, spare trains that cannot depart and block the way go back to the depot first.",
                    chinese: "行車控制下多出來、發不出去又擋路的空車會先回機廠。"
                ),
            ],
            fixes: [
                Line(
                    english: "Ferry mode now tints shores far from any station, such as Cijin and Bali, light blue, so you can build a pier there.",
                    chinese: "旗津、八里這些離車站遠的岸邊，渡輪模式也會標出淺藍色，可以直接蓋碼頭。"
                ),
                Line(
                    english: "Fixed the game freezing or crashing while the sights panel was open.",
                    chinese: "觀光景點面板開著時遊戲會卡住、當掉，修好了。"
                ),
                Line(
                    english: "Where a highway ramp meets the bridge deck, the road surface now lines up instead of overlapping.",
                    chinese: "高速公路匝道接上橋面的地方，路面高度對齊，不再互相交疊。"
                ),
                Line(
                    english: "On a large network, starting a line or building a station or track no longer stalls for a moment.",
                    chinese: "路網大了以後，開路線、蓋車站、蓋軌道不再卡一下。"
                ),
            ]
        ),
        // 115.1.
        Entry(
            id: "2026-11-06-115-1",
            items: [
                Line(
                    english: "In ferry mode the shore squares where a pier can go are tinted light blue, and a tap near the shore lands on the nearest one. Tap too far away and you are told which way the shore is.",
                    chinese: "渡輪模式把能蓋碼頭的岸邊格子塗成淡藍；點在岸邊附近就會落在最近的一格，點太遠會告訴你岸在哪個方向。"
                ),
                Line(
                    english: "Real trains on the 3D map now use the platform tracks they are scheduled for, and side-by-side viaducts no longer leave a gap between them.",
                    chinese: "3D 地圖的真實列車會進被排定的月台股道，並排的高架橋面中間也不再漏縫。"
                ),
                Line(
                    english: "Idle mode now also follows the real trains running on the map, with the train's name and destination shown faintly in the corner.",
                    chinese: "放空模式也會跟著地圖上跑的真實列車，角落淡淡寫出車名與往哪裡。"
                ),
                Line(
                    english: "The Xiaobitan Branch Line you buy is now a single track with one train shuttling back and forth, and costs less.",
                    chinese: "新買的小碧潭支線照真實鋪成單線，一列車來回，收購價也便宜了。"
                ),
                Line(
                    english: "Building a bigger station elsewhere no longer leaves sights such as Jiji and Pingxi with no tourists.",
                    chinese: "別處蓋了大站，集集、平溪這類景點也不會再沒有觀光客。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed a crash that could happen when opening the real-world map or the high-speed demo.",
                    chinese: "修正開啟真實世界地圖或高鐵示範時可能閃退的問題。"
                ),
                Line(
                    english: "Taking a stop off a line you bought now also takes away that stop's regular riders.",
                    chinese: "從買下的支線拿掉一站後，那一站的常客也跟著不見。"
                ),
                Line(
                    english: "Cable cars and ferries no longer connect to a depot.",
                    chinese: "纜車與渡輪不再接到機廠。"
                ),
                Line(
                    english: "The advice to shorten a train to fewer cars now gives a number that fits the platform.",
                    chinese: "列車太長時「減到幾節」的提示，節數現在停得進月台。"
                ),
            ]
        ),
        // 114.1.
        Entry(
            id: "2026-11-05-114-1",
            items: [
                Line(
                    english: "The Taoyuan Airport MRT joins the real-world maps: you can buy it and run its timetable.",
                    chinese: "實景地圖有了桃園機場捷運，可以買下來、照時刻表營運。"
                ),
                Line(
                    english: "On the 3D map you can follow a ferry: from the bridge, from a cabin window, from behind and above, or from the side.",
                    chinese: "3D 地圖可以跟隨渡輪：駕駛台、船艙窗、上後方、旁邊四種視角。"
                ),
                Line(
                    english: "At 600× speed the game runs more smoothly, and the pause on the hour is gone.",
                    chinese: "600 倍速下跑得更順，整點不再頓一下。"
                ),
                Line(
                    english: "On the 3D street scene, cars stop at the stop line for a red light and pedestrians wait for the green walking figure.",
                    chinese: "3D 街景裡，車會在停止線前等紅燈，行人會等小綠人亮了才走。"
                ),
                Line(
                    english: "A branch line you buy now brings regular riders you can see: the buying card shows about how many a day.",
                    chinese: "收購的支線會帶來看得見的常客；收購卡上寫著沿線的常客每天約多少人。"
                ),
                Line(
                    english: "The 3D map of Kaohsiung harbour now has the Kaohsiung Music Center.",
                    chinese: "3D 地圖的高雄港多了高雄流行音樂中心。"
                ),
            ],
            fixes: [
                Line(
                    english: "Fixed crashes when adding a line or a station, and when drawing track.",
                    chinese: "修正新增路線、車站與畫軌道時可能閃退的問題。"
                ),
                Line(
                    english: "Fixed a crash that could happen while moving around the 3D map.",
                    chinese: "修正在 3D 地圖移動時可能閃退的問題。"
                ),
            ]
        ),
        // 113.1.
        Entry(
            id: "2026-11-05-113-1",
            items: [
                Line(
                    english: "The Bus button is now Transit, with Bus and Ferry inside. Lay a ferry route between two piers; the demo has Tamsui to Bali and Gushan to Cijin.",
                    chinese: "「公車」鈕改叫「接駁」，裡面分公車、渡輪；可以開渡輪航線，示範有淡水—八里、鼓山—旗津。"
                ),
                Line(
                    english: "Settings' Garage is now the Collection, with a page for trains and a page for ferries.",
                    chinese: "設定的「車庫」改叫「圖鑑」，分列車、渡輪兩頁。"
                ),
                Line(
                    english: "Tourists ride ferries, buses and cable cars to sights no station reaches. Bali has a new sight, the Bali Ferry Pier old street, and the Maokong Gondola meets MRT Taipei Zoo.",
                    chinese: "觀光客會搭渡輪、公車、纜車去車站走不到的景點；八里多了「八里渡船頭老街」，貓空纜車接捷運動物園。"
                ),
                Line(
                    english: "On the 3D map you can follow a cable car cabin: out of its window, from behind and above, or from the side.",
                    chinese: "3D 地圖可以跟隨纜車吊廂：窗外、上後方、旁邊三種視角。"
                ),
                Line(
                    english: "On the 3D map, ferries sail between Tamsui and Bali and between Gushan and Cijin on their timetable, and the piers have a waiting shelter and a gangway.",
                    chinese: "3D 地圖上，淡水—八里、鼓山—旗津的渡輪依班次往返；碼頭有候船棚與跳板。"
                ),
                Line(
                    english: "The 3D map of Kaohsiung harbour now has the Great Harbor Bridge and the Gushan and Cijin ferry terminals.",
                    chinese: "3D 地圖的高雄港多了大港橋與鼓山、旗津輪渡站。"
                ),
                Line(
                    english: "Following a bus, its window view looks out the right side. Following a train or bus at a stop, you can switch to the view from the station.",
                    chinese: "跟隨公車的「車窗」視角改看右側；跟隨列車或公車停站時，可以直接切到「從車站看」。"
                ),
                Line(
                    english: "Following a cable car cabin, buildings in the way of the camera turn see-through.",
                    chinese: "跟隨纜車吊廂時，擋住鏡頭的建築會變半透明。"
                ),
                Line(
                    english: "Placing a train, you choose its platform; if it does not fit, you are told why and what to change. With no station chosen, the button asks you to tap one first.",
                    chinese: "放車時可以選月台；放不下會說出原因和怎麼改；還沒選車站時，按鈕會請你先點地圖上的車站。"
                ),
                Line(
                    english: "A train waiting at a station with no line can be assigned to the line from its page.",
                    chinese: "停在站上、沒有路線的車，可以從路線頁配屬給這條線。"
                ),
                Line(
                    english: "On an iPhone held sideways, a details card keeps its main button in view, and the car count and platform sit just above Place Here.",
                    chinese: "iPhone 橫放時，詳細卡片的主要按鈕一直看得到；放車的車廂數和月台就在「放在這裡」上面。"
                ),
                Line(
                    english: "The Network tool's mode row scrolls sideways and keeps the chosen mode in view.",
                    chinese: "「路網」工具的模式列可以左右滑，選中的模式會留在畫面內。"
                ),
            ],
            fixes: [
                Line(
                    english: "City bus routes no longer link to a depot, so riders do not pile up at the Muzha depot.",
                    chinese: "市區公車的轉乘不再接到機廠，木柵機廠不會多出一堆乘客。"
                ),
                Line(
                    english: "Fixed a crash when picking a new line's second station.",
                    chinese: "修正新增路線時選第二個車站就閃退的問題。"
                ),
                Line(
                    english: "A train between runs can take a free berth, so trains no longer wait on each other at a terminal.",
                    chinese: "兩趟之間的列車可以先進空著的股道，終點站不再互相等。"
                ),
            ]
        ),
        // 112.1.
        Entry(
            id: "2026-11-04-112-1",
            items: [
                Line(
                    english: "New stations are named after nearby schools, hospitals, parks and shopping areas. Under the name box, tap a suggestion such as a bus stop, a junction or a road to use it.",
                    chinese: "新車站會用附近的學校、醫院、公園、商圈取名；取名欄下還有公車站牌、路口、路名可以一點就換。"
                ),
                Line(
                    english: "Drawing a new line on the map is less cluttered: the buttons and reminders that were in the way fold away, and the line summary shows once.",
                    chinese: "在地圖上畫新路線時畫面清爽了：礙事的按鈕和提醒會收起，路線摘要只出現一次。"
                ),
                Line(
                    english: "A depot you build joins the line it connects to; with several lines nearby, buttons let you choose.",
                    chinese: "鋪好的機廠會自動接上相連的路線；附近有好幾條線時，會給按鈕讓你選。"
                ),
                Line(
                    english: "Station pages can add a crossover between the two tracks of an old double-track station, and Make double track adds crossovers beside the stations. A third train now fits.",
                    chinese: "舊的複線車站，車站面板可以加渡線；「升級為複線」也會在車站旁加渡線，第三列車放得進去。"
                ),
                Line(
                    english: "Bought metro and light rail lines, such as the Wenhu Line, now run on the right, on the track of their own direction.",
                    chinese: "買下文湖線等捷運、輕軌後，列車改走自己方向那條軌道，靠右行駛。"
                ),
                Line(
                    english: "Taiwan's named festivals are on the real-world maps: Dajia Mazu, the Pingxi lanterns, New Year's Eve at Taipei 101 and the Mid-Autumn Festival bring extra riders to nearby stations. Mazu, the lanterns and Mid-Autumn follow the lunar calendar.",
                    chinese: "實景地圖有了台灣節慶：大甲媽祖、平溪天燈、101 跨年、中秋讓附近車站多出乘客；媽祖、天燈、中秋依農曆。"
                ),
                Line(
                    english: "On the 3D map you can follow a bus: tap a bus, or use Follow a Bus on a line card or a stop. Buses are drawn even with street scenes off.",
                    chinese: "3D 地圖可以跟隨公車：點公車，或用路線卡、站牌的「跟隨公車」；街景關著也看得到公車。"
                ),
                Line(
                    english: "Following a train has a window view: look out of a side window from the middle of the train.",
                    chinese: "跟隨列車多了「車窗」視角：坐在車廂中段，從側邊車窗往外看。"
                ),
                Line(
                    english: "Cable cars and their stations are on the 3D map, with cabins riding the ropes.",
                    chinese: "3D 地圖有纜車、塔柱和站房，吊廂沿著纜線行駛。"
                ),
                Line(
                    english: "The 3D map has the Changhua Roundhouse beside its turntable.",
                    chinese: "3D 地圖的彰化扇形車庫上線了，連著轉車台。"
                ),
                Line(
                    english: "The Network tool has a cable car mode: lay a cable, set its stops and read each cable car's card. The real Taipei map has a Maokong Gondola demo.",
                    chinese: "「路網」工具多了纜車模式：拉纜線、設站，每條纜車有自己的卡片；真實台北有貓空纜車示範。"
                ),
                Line(
                    english: "The Report a Problem page says where to send your report.",
                    chinese: "「回報問題」頁寫清楚了要寄到哪裡。"
                ),
            ],
            fixes: [
                Line(
                    english: "Trains stop inside the platform instead of poking half a car past its end. If a train is longer than a platform, you are told which station and how to fix it.",
                    chinese: "列車停站時整列停在月台內，不再伸出半節；列車比月台長時會告訴你是哪一站。"
                ),
                Line(
                    english: "The \"train stuck\" warning no longer flashes on the Xinbeitou and Liujia lines when nothing is stuck.",
                    chinese: "新北投、六家線不再無端閃出「列車卡住」。"
                ),
                Line(
                    english: "Trains stuck facing each other at the end of a double track now get through, instead of waiting all day.",
                    chinese: "複線終點兩列車互相卡住時會自己解開，不再整天不動。"
                ),
                Line(
                    english: "With Reduce Motion on, panels fold and scroll without animation, and VoiceOver can pick a train in the fleet list.",
                    chinese: "開「減少動態效果」時，面板收合與捲動不再有動畫；VoiceOver 可以選到車隊裡的列車。"
                ),
                Line(
                    english: "On iOS 26, floating panels over the map follow the screen's rounded corners.",
                    chinese: "iOS 26 上，浮在地圖上的面板角落更貼合螢幕圓角。"
                ),
            ]
        ),
        // 111.1, with what 108.1, 109.1 and 110.1 brought: none had an entry
        // here when it was released.
        Entry(
            id: "2026-11-04-111-1",
            items: [
                Line(
                    english: "The first time you buy a model of train, a card shows its first set coming ashore in Taiwan.",
                    chinese: "第一次買到某一款車時，會跳出一張卡片，看它的第一批車在港口上岸。"
                ),
                Line(
                    english: "Following a diesel train, you hear its engine idle at stations, roar as it pulls away and settle as it coasts.",
                    chinese: "跟隨柴油車時聽得到引擎聲：停站時怠轉，起步時加速變大聲，滑行時回到怠轉。"
                ),
                Line(
                    english: "The Wenhu Line can be bought on the real-world maps of Taipei, New Taipei and Taoyuan, with the Muzha depot by the zoo.",
                    chinese: "台北、新北、桃園的實景地圖可以收購捷運文湖線，連同動物園旁的木柵機廠。"
                ),
                Line(
                    english: "On the 3D map, Wenhu Line trains are the real VAL256 and Type 370 cars.",
                    chinese: "3D 地圖的文湖線換成真車的樣子：VAL256 和 370 型兩款都會跑。"
                ),
                Line(
                    english: "On the 3D map, Taoyuan Airport MRT commuter trains are the blue Type 1000 and express trains the purple Type 2000.",
                    chinese: "3D 地圖的機場捷運：普通車是藍色 1000 型，直達車是紫色 2000 型。"
                ),
                Line(
                    english: "TRA local trains now include the eight-car EMU700.",
                    chinese: "台鐵區間車多了八節的 EMU700。"
                ),
                Line(
                    english: "The Sea Breeze and Mountain Mist trains have their own rebuilt look on the 3D map.",
                    chinese: "3D 地圖的海風號、山嵐號換成專屬的改造車外觀。"
                ),
                Line(
                    english: "Drag up with two fingers on the 3D map to tilt the camera further, up to 60 degrees.",
                    chinese: "3D 地圖兩指往上拖，鏡頭可以再斜下去看街景，最多到 60 度。"
                ),
                Line(
                    english: "The 3D map has the Shin Kong Life Tower in Taipei and the 85 Sky Tower in Kaohsiung.",
                    chinese: "3D 地圖放上台北新光摩天大樓和高雄 85 大樓。"
                ),
                Line(
                    english: "Shadows on the 3D map have softer, finer edges.",
                    chinese: "3D 地圖的影子邊緣更柔、更細。"
                ),
                Line(
                    english: "A line bought before its depot came with it can add the real depot under Depot on the Lines page.",
                    chinese: "舊存檔裡早就買下、沒有機廠的路線，可以在路線頁的「所屬機廠」加建真實機廠。"
                ),
                Line(
                    english: "A slow train waits in a passing loop to let a faster one overtake it.",
                    chinese: "快車追上慢車時，慢車會開進待避線讓快車先走。"
                ),
                Line(
                    english: "Sights count their visitors for yesterday, this year and last year, including riders of lines that run only mornings or evenings.",
                    chinese: "觀光景點的昨天、今年、去年人次有數字了，只開早晚的線載的人也算進去。"
                ),
            ],
            fixes: [
                Line(
                    english: "The Wenhu Line can be bought in the high-speed rail demo.",
                    chinese: "高鐵示範開局可以收購文湖線了。"
                ),
                Line(
                    english: "On lines run to a real timetable, trains leaving the depot go round parked ones and no trips are missed.",
                    chinese: "照真實時刻表開的線，從機廠出來的列車會繞開停著的車，不再漏掉班次。"
                ),
                Line(
                    english: "Zoomed in, bubbles, fare labels and station cards no longer cover station names.",
                    chinese: "放大地圖時，對話泡泡、票價標籤和站牌卡片不再蓋住站名。"
                ),
                Line(
                    english: "On the 3D map, train labels follow their trains.",
                    chinese: "3D 地圖的列車標籤會跟著列車，不再停在畫面左上角。"
                ),
                Line(
                    english: "Coming back from another app no longer pauses the game for a moment.",
                    chinese: "從別的 App 切回遊戲時，不再停頓一下。"
                ),
                Line(
                    english: "More places where the game could close during an animation are fixed.",
                    chinese: "修掉更多畫面在動畫進行中可能讓遊戲閃退的地方。"
                ),
                Line(
                    english: "Day passes are paid in every midnight, and amusement parks and the other businesses get their pass holders too.",
                    chinese: "一日券每天午夜都會入帳了，遊樂園等子公司也有一日券客人。"
                ),
                Line(
                    english: "Trains leaving a depot no longer run through parked trains, and a slow train on a timetable also lets a faster one overtake it.",
                    chinese: "出機廠的列車不再穿過停著的車；照班次開的慢車也會讓快車越行。"
                ),
                Line(
                    english: "The Lines page says when a depot's sidings are all too short for the line's trains.",
                    chinese: "機廠的停車線都比列車短時，路線頁會提醒。"
                ),
                Line(
                    english: "With traffic control off, a train no longer waits for a platform held for a train that cannot reach it.",
                    chinese: "行車控制關閉時，列車不再為了一列過不來的車空等月台。"
                ),
                Line(
                    english: "Adding a depot charges the price shown when you add it.",
                    chinese: "加建機廠照按下那一刻的價格收費。"
                ),
                Line(
                    english: "Platforms set on both tracks of a double track get crossovers beside them, so trains in each direction can pass instead of meeting head-on.",
                    chinese: "在複線兩條都設月台時，旁邊會自動加渡線，兩個方向的車能錯開，不再頂住。"
                ),
            ]
        ),
        Entry(
            id: "2026-11-02-105-1",
            items: [
                Line(
                    english: "The Breezy Blue train now has two blue R100 locomotives pulling its blue coaches.",
                    chinese: "藍皮解憂號換成兩台藍色 R100 機車重連，拉著藍皮客車。"
                ),
                Line(
                    english: "Freight trains on the 3D map are an R200 locomotive pulling container wagons, with a diesel horn.",
                    chinese: "貨運線的列車在 3D 地圖上是 R200 機車拉貨櫃車，汽笛也換成柴油機車的。"
                ),
                Line(
                    english: "Chu-Kuang trains behind an R100 have a new orange R100 locomotive.",
                    chinese: "R100 牽引的莒光號換上新的橘色 R100 機車。"
                ),
                Line(
                    english: "The R200 now hauls freight, so R200 Chu-Kuang trains are no longer sold; the ones you have keep running.",
                    chinese: "R200 改拉貨運，買車時不再有 R200 莒光號；已經有的照常行駛。"
                ),
                Line(
                    english: "The Ankeng light rail comes with its real depot, where its trains rest overnight.",
                    chinese: "收購安坑輕軌時一起拿到真實的安坑機廠，晚上列車回機廠休息。"
                ),
            ],
            fixes: [
                Line(
                    english: "On the 3D map, sloping ground no longer shows sharp spikes.",
                    chinese: "3D 地圖上，坡地的地面不再冒出尖尖的三角形。"
                ),
                Line(
                    english: "On the 3D map, a train at a curved platform keeps its front and back cars on the track.",
                    chinese: "3D 地圖上，停在彎道月台的列車，頭尾不再甩出軌道外。"
                ),
                Line(
                    english: "On the 2D map, a crowded station's ring no longer covers its name.",
                    chinese: "2D 地圖上，擁擠車站的圓環不再蓋住站名。"
                ),
            ]
        ),
        Entry(
            id: "2026-11-01-104-1",
            items: [
                Line(
                    english: "Schools and hospitals you build bring students and patients by train, shown on the station card.",
                    chinese: "蓋好的學校、醫院會帶學生和看病的旅客搭車來，車站卡上看得到人數。"
                ),
                Line(
                    english: "A real line you buy keeps its own trains, such as the DR1000 on branch lines and the Danhai light rail.",
                    chinese: "收購的真實路線保留自己的車：支線是 DR1000，淡海是淡海輕軌列車。"
                ),
                Line(
                    english: "The Ankeng light rail can now be bought as a real line.",
                    chinese: "安坑輕軌開放收購。"
                ),
                Line(
                    english: "On the 2D map, an expanded station shows a small station mark beside its name.",
                    chinese: "2D 地圖上，擴建過的車站在站名旁會多一個小站房記號。"
                ),
                Line(
                    english: "A station can be expanded once it was full on 4 of the last 7 days; its card counts the days so far.",
                    chinese: "最近 7 天裡有 4 天客滿的車站才能擴建，車站卡會寫目前幾天。"
                ),
                Line(
                    english: "Taiwan Railway trains on the real-world map run to the real train-by-train timetable.",
                    chinese: "實景地圖的台鐵列車，照真實的逐班時刻表行駛。"
                ),
                Line(
                    english: "The Alishan line runs DL-38 diesel locomotives with Alishan coaches, and Chu-Kuang trains have a new R200 locomotive.",
                    chinese: "阿里山線換成 DL-38 柴油機車與阿里山客車；莒光號換上新的 R200 機車。"
                ),
                Line(
                    english: "An expanded station grows on the 3D map too, and tapping a station there shows its name board.",
                    chinese: "擴建過的車站在 3D 地圖上也會變大；點 3D 地圖上的車站會出現站名牌。"
                ),
                Line(
                    english: "The economy panel shows the whole company's punctuality over the last 7 days.",
                    chinese: "經營面板多了全公司最近 7 天的準點率。"
                ),
                Line(
                    english: "A real line you bought and then removed can be bought again.",
                    chinese: "收購來的真實路線拆掉之後，可以再買回來。"
                ),
                Line(
                    english: "A train that stops because it finds no route, or because the depot is full, tells you why.",
                    chinese: "找不到路、或機廠停滿而停著的列車，會說出原因。"
                ),
                Line(
                    english: "Switching to free mode lets you turn on unlimited money.",
                    chinese: "轉成自由模式時，可以打開無限資金。"
                ),
                Line(
                    english: "The train roster writes large amounts of money the same short way as the rest of the game.",
                    chinese: "車隊表的金額也改用萬、億來寫。"
                ),
            ],
            fixes: [
                Line(
                    english: "Tracing a long line on a big network previews much faster.",
                    chinese: "路網大的時候，長距離描線的預覽快了很多。"
                ),
                Line(
                    english: "On a large network, the pause at 6 a.m. while the day's runs are planned is much shorter.",
                    chinese: "路網大的時候，每天早上 6 點排班時的停頓短了很多。"
                ),
                Line(
                    english: "The total in the middle of the economy pie chart now fits inside the ring.",
                    chinese: "經營圓餅圖中間的總金額完整放進圓環裡，不再被切掉。"
                ),
                Line(
                    english: "Tapping in the mountains on the 3D map lands where your finger is, and hidden track behind a hill is not picked.",
                    chinese: "在 3D 地圖的山區點選，會落在手指下的地方，山後看不到的軌道不會被點到。"
                ),
                Line(
                    english: "Tracing from the end of a track shows one preview line, no longer two on top of each other.",
                    chinese: "從軌道端點描線時，預覽只畫一條，不再重疊。"
                ),
                Line(
                    english: "On iPad, tapping Finish in step 8 of tutorial lesson 5 no longer can close the app.",
                    chinese: "修好 iPad 入門第 5 課第 8 步按「完成建立」時可能閃退的問題。"
                ),
            ]
        ),
        Entry(
            id: "2026-11-01-102-1",
            items: [
                Line(
                    english: "A crowded station can be expanded, from 4,000 to 8,000 to 16,000 waiting passengers.",
                    chinese: "人潮擠滿的車站可以擴建，候車人數從 4,000 加到 8,000，再到 16,000。"
                ),
                Line(
                    english: "The line card shows how punctual the line was over the last 7 days, beside Taiwan Railway's year.",
                    chinese: "路線卡多了最近 7 天的準點率，括號裡是台鐵近一年的數字。"
                ),
                Line(
                    english: "Money is shown in New Taiwan dollars, with a rough figure in US dollars beside large amounts.",
                    chinese: "金額改用新台幣，大金額用萬、億來寫。"
                ),
                Line(
                    english: "The real-map, high-speed and Taiwan Railway demos have tourists and real transfers.",
                    chinese: "實景、高鐵與台鐵示範有觀光客，也能照真實車站轉乘。"
                ),
                Line(
                    english: "At a station with a passing loop, trains running through keep to the straight main line.",
                    chinese: "有待避線的車站，通過的車走直的正線，等候的車進外側股道。"
                ),
                Line(
                    english: "When a train waits and will not move off by itself, you are told which train it waits for.",
                    chinese: "列車一直等著不走時，會說出它在等哪一班車。"
                ),
            ],
            fixes: [
                Line(
                    english: "Trains on the Sanying line no longer all stop when an empty train heads back to the depot.",
                    chinese: "三鶯線不會再因為回送車擋住對向而整條停住。"
                ),
                Line(
                    english: "Placing or rerouting a train checks that it can climb a mountain line.",
                    chinese: "放車或改路線時，會先檢查列車爬不爬得上山線。"
                ),
                Line(
                    english: "Skipping the night and giving orders no longer make the screen stall.",
                    chinese: "跳過夜晚、下指令時，畫面不會再停頓。"
                ),
                Line(
                    english: "If saving fails as you go back to the start screen, you can leave without saving.",
                    chinese: "回開始畫面時存檔失敗，可以選擇不存檔離開。"
                ),
                Line(
                    english: "Dragging a zone fills it in a clearer colour, so shops and offices are easy to tell apart.",
                    chinese: "拖曳分區時的顏色更清楚，商業區和辦公區一眼分得出來。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-31-101-1",
            items: [
                Line(
                    english: "Build has a Zoning tool of its own; the station master points out empty land to zone, and you hear when the first building goes up.",
                    chinese: "建設多了「分區」工具；站長會指出可以劃分區的空地，第一棟建物蓋好時會通知。"
                ),
                Line(
                    english: "Building a station, you pick its layout first and the whole station is built at once.",
                    chinese: "蓋車站時先選排法，整個車站一次蓋好。"
                ),
                Line(
                    english: "The train roster opens from the line page and the train card, and you arrange trains by dragging them.",
                    chinese: "列車運用表可以從路線頁和列車卡直接打開，拖拉就能排班。"
                ),
                Line(
                    english: "When track can't be laid, you are told which condition stops it; tunnels can go down to 1,024 m.",
                    chinese: "鋪軌被擋時會說出是哪個條件；隧道最深可到地下 1,024 公尺。"
                ),
                Line(
                    english: "The zoning layer says for each square whether it will build, waits for the station, is too far away or is not needed yet.",
                    chinese: "分區圖層會標出每一格是會蓋、等車站成長、離車站太遠，還是目前不缺。"
                ),
                Line(
                    english: "Track you lay beside a station's platforms joins that station, and a missing-materials note says what to do next.",
                    chinese: "自己拉的軌道旁有車站月台，就加成那站的月台；缺建材時會說下一步。"
                ),
                Line(
                    english: "Each game takes one row in the save list, keeps its last three versions, and several rows can be deleted at once.",
                    chinese: "同一局存檔只佔一列，列內留最近 3 版，也可以多選刪除。"
                ),
                Line(
                    english: "The DR3100 diesel express runs four times a day on the real-world map.",
                    chinese: "實景地圖每天多跑四班 DR3100 柴聯自強號。"
                ),
                Line(
                    english: "Dragging a zone greys out the squares no station reaches, and the Zoning tool opens on the use the city needs most.",
                    chinese: "拖曳分區時，車站搆不到的格子先變灰；分區工具打開時先選城市最缺的用途。"
                ),
                Line(
                    english: "Trains that stop wait on the passing loop, leaving the main line to trains running through.",
                    chinese: "停站的列車改停待避線，正線留給通過的車。"
                ),
            ],
            fixes: [
                Line(
                    english: "Starting a lesson from the goals panel saves the game you are playing first.",
                    chinese: "從目標面板開始關卡前，會先存好目前這局。"
                ),
                Line(
                    english: "Laying track from the 3D view, Expand Map no longer sends you back to 3D.",
                    chinese: "從 3D 進來鋪軌時，按「擴建地圖」不會再跳回 3D。"
                ),
                Line(
                    english: "Dragging a new line from the end of a track no longer freezes the map.",
                    chinese: "從軌道端點拖曳描線時，畫面不再卡住。"
                ),
                Line(
                    english: "On an iPhone held sideways, a side panel's station or line name shows whole above it, and no empty mini map sits on the right.",
                    chinese: "iPhone 橫拿時，側邊面板的站名與路線名完整顯示，右側不再有空的小地圖框。"
                ),
                Line(
                    english: "Sights fold away as you zoom out, a station's warnings share one badge, and taps go to stations and track first.",
                    chinese: "景點依縮放收起、同一站的警告合成一顆徽章，點擊先給車站與軌道。"
                ),
                Line(
                    english: "Pressing Build from the 3D map brings you back to the same 3D view when you finish.",
                    chinese: "從 3D 按「建設」，蓋完會回到 3D 原本的視角。"
                ),
                Line(
                    english: "Taking up your own road no longer holds up the next tap.",
                    chinese: "拆自己的路不再讓下一次點按卡住。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-31-100",
            items: [
                Line(
                    english: "Money is now counted in New Taiwan dollars: fares, prices and costs are about three times what they were, and old saves convert on their own.",
                    chinese: "金額改用新台幣：票價、價錢與成本約是原來的三倍，舊存檔會自動換算。"
                ),
                Line(
                    english: "The high-speed demo's fares follow the official fare table, and the default distance fares are whole dollars.",
                    chinese: "高鐵示範的票價照官方票價表，預設的分段票價都是整數元。"
                ),
            ],
            fixes: []
        ),
        Entry(
            id: "2026-10-31-99",
            items: [
                Line(
                    english: "At 4 a.m. each day, people still waiting at a station go home, so stations no longer stay full overnight.",
                    chinese: "每天凌晨 4 點，還在車站等的人會先回家，車站不會整夜一直滿著。"
                ),
                Line(
                    english: "The DR1000 diesel railcar on the 3D map looks like the real one.",
                    chinese: "3D 地圖裡的 DR1000 柴油客車，照實車的樣子畫。"
                ),
                Line(
                    english: "When a stretch of track can't be built, the build card names the one reason why.",
                    chinese: "軌道蓋不了時，建造卡會直接說是什麼原因。"
                ),
                Line(
                    english: "With no line yet, the Lines panel says what is missing and takes you to Build, and the station master offers the tutorial.",
                    chinese: "還沒有路線時，路線面板會說缺什麼並帶你去建設，站長也會先問要不要教學。"
                ),
                Line(
                    english: "Tracing a real line you can buy says what it costs, and Build has a Buy Line button.",
                    chinese: "描線經過可收購的真實路線時會提示價格，建設裡也多了「收購路線」。"
                ),
            ],
            fixes: [
                Line(
                    english: "Buses keep a one-way street's direction on a road laid along it.",
                    chinese: "沿著單行道鋪的路，公車照樣照單行的方向走。"
                ),
                Line(
                    english: "Undo lets go of the road stretch you picked to take up.",
                    chinese: "按復原會放掉剛選要拆的那段路。"
                ),
                Line(
                    english: "A station's name tag moved off a bubble no longer covers the station next to it.",
                    chinese: "車站名牌避開泡泡時，不再蓋到旁邊的車站。"
                ),
                Line(
                    english: "On an iPhone held sideways, the loading screen fits, the whole spending ring shows in the economy panel, and the map legend sits low while you build.",
                    chinese: "iPhone 橫拿時，載入畫面完整、經濟的支出圓環不再被切，建設時圖例移到下方不擋地圖。"
                ),
                Line(
                    english: "The game menu shows labels beside its buttons on iPad and on an iPhone held upright.",
                    chinese: "iPad 與直拿的 iPhone，遊戲選單的按鈕旁有文字。"
                ),
                Line(
                    english: "On an iPhone held sideways, the Lines panel shows your lines first, panel titles wrap instead of being cut, and the four building tools fit without scrolling.",
                    chinese: "iPhone 橫拿時，路線面板先列出你的路線，面板標題不再被切，四個建設工具不用捲。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-30-98",
            items: [
                Line(
                    english: "The Danhai, Ankeng and Kaohsiung light rail trains look like the real ones on the 3D map.",
                    chinese: "3D 地圖裡淡海、安坑、高雄輕軌的列車，照實車的樣子畫。"
                ),
                Line(
                    english: "A road laid along an existing street shows on the 3D map at once, and buses redraw onto a new road right away.",
                    chinese: "沿著地圖上現有街道鋪的路，3D 立刻看得到，公車改走新路也立刻重畫。"
                ),
            ],
            fixes: [
                Line(
                    english: "With many saves, going back to the start screen and opening the save list are much faster.",
                    chinese: "存檔多時，回開始畫面與存檔清單變快。"
                ),
                Line(
                    english: "The card for buying a real line shows the total in bold, and a line bought before 4 a.m. says it starts with today's first train.",
                    chinese: "收購真實路線的卡片，合計用粗體；凌晨 4 點前收購，寫今天首班車起開。"
                ),
                Line(
                    english: "Going back to the start screen from the menu no longer freezes, even with many saves.",
                    chinese: "從選單回開始畫面不再凍住，存檔多也一樣。"
                ),
                Line(
                    english: "Tapping a missing-materials bubble on the map jumps to the station panel's materials row every time, not just the first.",
                    chinese: "點地圖上缺建材的泡泡，每次都會跳到車站面板的建材列，不只第一次。"
                ),
                Line(
                    english: "On an iPhone held sideways, a tutorial card's text stops at the end of a whole line instead of cutting a line in half.",
                    chinese: "iPhone 橫拿時，教學卡的說明停在整行，不再切掉半行字。"
                ),
                Line(
                    english: "On the real-world map, a road a bus route uses can no longer be taken up.",
                    chinese: "實景地圖上，公車線在用的路不能拆。"
                ),
                Line(
                    english: "The quote card for buying a real line is prepared in the background and no longer freezes the screen.",
                    chinese: "收購真實路線的報價卡改在背景準備，不再卡住畫面。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-30-96",
            items: [
                Line(
                    english: "You can buy the Danhai LRT Green Mountain Line; the Danhai depot past Kanding is built with it, and its trains rest there overnight.",
                    chinese: "淡海輕軌綠山線可以買了，崁頂後面的淡海機廠一起蓋，車晚上收在機廠。"
                ),
                Line(
                    english: "The Danhai LRT's two lines can be bought in either order: after the Blue Coast Line, the Green Mountain Line is laid beside it.",
                    chinese: "淡海輕軌兩條線先買哪條都可以：先買藍海線，綠山線會鋪在它旁邊。"
                ),
                Line(
                    english: "Settings has a new Garage, where everyone can look at the trains.",
                    chinese: "設定裡多了「車庫」，每個人都能看列車展示。"
                ),
                Line(
                    english: "The tutorial's step to see who rides opens the station's Riders group at once.",
                    chinese: "教學「點車站看誰在搭車」那一步，直接打開車站的「旅客與運量」。"
                ),
            ],
            fixes: [
                Line(
                    english: "Following a train on the 3D map at 10× speed is smoother.",
                    chinese: "3D 地圖跟著列車、開 10 倍速時更順。"
                ),
                Line(
                    english: "The 3D garbage and recycling trucks no longer have holes, and no black triangles show through at night.",
                    chinese: "3D 的垃圾車和資源回收車不再破洞，晚上不再透出黑色三角。"
                ),
                Line(
                    english: "In the bus tool, stop names no longer pile up with your own stops or a same-named stop across the road, and zooming out is smoother.",
                    chinese: "公車工具的站名不再和你的站牌、對面同名站疊在一起；拉遠看也更順。"
                ),
                Line(
                    english: "Dragging a building to find its place is smoother.",
                    chinese: "拖著建築找位置時更順。"
                ),
                Line(
                    english: "A line bought in the daytime starts with the next morning's first train, and riders no longer wait all day for it, so trains no longer stall at Zhuzhong.",
                    chinese: "白天買的線隔天首班車才開，開之前旅客不再先去等，列車不再卡在竹中。"
                ),
                Line(
                    english: "Holding an iPad or phone upright while adding a line, the two-station card sits above the corner buttons and no longer runs off the screen.",
                    chinese: "iPad 與手機直拿新增路線時，兩站比較卡移到角落按鈕上方，不再超出螢幕。"
                ),
                Line(
                    english: "Jumping to a group from a station panel's menu stops at the start of that group.",
                    chinese: "車站面板從選單跳組，會停在那一組的開頭。"
                ),
                Line(
                    english: "Rain on the maps is redrawn less often, saving battery and running smoother.",
                    chinese: "下雨時地圖少重畫，更省電也更順。"
                ),
                Line(
                    english: "Last month's report can be opened again from Data after it is closed.",
                    chinese: "月報關掉之後，在「資料」還能再打開上個月的那一份。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-30-95",
            items: [
                Line(
                    english: "The lines panel is a short list with two rows per line (yesterday's riders, profit and a trend); tap a line for a page of its own, with previous and next line.",
                    chinese: "路線面板改成短清單，每條線兩行；點一條線進它自己的頁，有上一條與下一條。"
                ),
                Line(
                    english: "Long line lists fold into groups, and a new Needs attention filter shows only the lines to look at.",
                    chinese: "線多時分組可收合，也能只看「需要注意」的線。"
                ),
                Line(
                    english: "Three new charts show how full things are: riders between stops on a line's panel, a section hour by hour, and each day's fullest train.",
                    chinese: "三張新的載客圖：路線面板的各站間載客、區間各時段、每日最擠的一班。"
                ),
                Line(
                    english: "The Finance panel shows income and costs as two donut charts.",
                    chinese: "財務面板用兩張甜甜圈圖，看錢從哪裡來、花到哪裡去。"
                ),
                Line(
                    english: "Bubbles, fares, prices and place names on the map no longer cover each other, and the whole of Taiwan comes first when you pick a real-world map.",
                    chinese: "地圖上的泡泡、票價、價錢和地名不再互相蓋住；選實景地圖時，「整個臺灣」排在第一個。"
                ),
                Line(
                    english: "Buying the Sanying line builds the real Sanxia depot with it, so its trains rest there overnight and start on time in the morning.",
                    chinese: "買三鶯線時一起蓋真實的三峽機廠，車晚上收在機廠，早上準時出發。"
                ),
                Line(
                    english: "Roads you lay are drawn as wide as the map's own lanes, and city buses follow one-way streets and go through tunnels.",
                    chinese: "你鋪的路畫得和底圖的巷弄一樣寬；市區公車照單行道的方向走，也會穿過隧道。"
                ),
                Line(
                    english: "The loading screen shows the steps actually done, and you can go back to the previous screen.",
                    chinese: "載入畫面顯示實際完成的步驟，也能回到上一個畫面。"
                ),
                Line(
                    english: "In a station's panel, jump between groups from the menu in the navigation bar; tapping a short-of-materials bubble opens the freight group.",
                    chinese: "車站面板的跳組改到導覽列的選單；點「缺建材」泡泡，直接停在貨運那一組。"
                ),
                Line(
                    english: "In 3D, the Puyuma is redrawn as an eight-car train with new lights and red stripes.",
                    chinese: "3D 的普悠瑪換成新版八節車，燈與紅色雙帶重畫。"
                ),
                Line(
                    english: "Kaohsiung's Red and Orange lines run three-car trains, Taichung's Green line runs the new two-car train, and the Mingri runs in the E200 Mingri style.",
                    chinese: "高雄紅橘線跑三節車，台中綠線跑新版兩節車，鳴日號改畫 E200 鳴日號風格。"
                ),
            ],
            fixes: [
                Line(
                    english: "Choosing the high-speed rail or Yilan line demo closes the menu at once, and the loading screen is no longer covered.",
                    chinese: "高鐵、宜蘭線示範按下就關掉選單，載入畫面不再被蓋住。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-29-94",
            items: [
                Line(
                    english: "With no bus tool chosen, tap the road and then the stops in order to open a city bus route that skips stations.",
                    chinese: "公車工具什麼都沒選時點路面，再依序點站牌，就開一條不經過車站的市區路線。"
                ),
                Line(
                    english: "The new Route | Road switch lets you drag a finger across the map to lay your own roads, and take a stretch away.",
                    chinese: "工具上方多了「路線｜道路」切換：單指拖過地圖自己鋪路，也能拆掉一段。"
                ),
                Line(
                    english: "Tracing along a real line now joins the track you or an acquisition already laid, and that stretch costs nothing.",
                    chinese: "沿著真實路線描線，碰到自己或收購的軌道會直接接上繼續描，這一段不用再付錢。"
                ),
                Line(
                    english: "Real lines give way to your own track: where your track covers one, that stretch and its real trains are not drawn, and a line mostly made of your stations runs no real trains. Take yours away and they come back.",
                    chinese: "自己的軌道蓋住的真實路線不再畫出來，那一段的真實列車也不跑；車站大多是你的那條線，整條不跑真實列車。拆掉就回來。"
                ),
                Line(
                    english: "The Sanying line can be bought, and its real timetable runs on both days; in 3D it is a two-car train.",
                    chinese: "三鶯線可以買了，真實班次兩天都照常發車；3D 裡的三鶯線是兩節一組的車。"
                ),
                Line(
                    english: "Taichung Metro's Green line trains in 3D have redrawn fronts and bodies.",
                    chinese: "3D 的台中捷運綠線，車頭與車身重畫。"
                ),
                Line(
                    english: "3D street corners have bus stop poles, and three in ten stops have a pair of red and green post boxes.",
                    chinese: "3D 街角的公車站多了站牌，三成的站旁有一對紅綠郵筒。"
                ),
                Line(
                    english: "Holding the phone sideways with the detail card open, the layers strip folds into one Layers button, and the next step and Skip night fold by width.",
                    chinese: "手機橫拿、開著細節卡時，地圖上方空間不夠，圖層條會收成一顆「圖層」鈕，下一步與「跳過夜晚」也依寬度收起來。"
                ),
                Line(
                    english: "Finance charts: a line's ridership and profit are separate charts, the income chart's legend shows costs, and all five charts can be read point by point with VoiceOver.",
                    chinese: "財務圖表：路線的運量與損益分成兩張圖；收入與成本圖的圖例看得到成本；五張圖都能用 VoiceOver 逐點聽。"
                ),
                Line(
                    english: "Removing things such as clearing a timetable, a platform or a freight yard asks to confirm first.",
                    chinese: "清空時刻表、拆月台、拆貨運場、刪停靠站這類移除動作，先跳確認再執行。"
                ),
            ],
            fixes: [
                Line(
                    english: "After loading a save or changing a route, trains stop for about a third as long.",
                    chinese: "載入存檔和改路線之後，列車停住的那幾秒縮短到約三分之一。"
                ),
                Line(
                    english: "After building a station, opening a line, renaming a station or buying a train, the screen pauses less.",
                    chinese: "蓋車站、開路線、改站名、買列車之後，畫面少卡一截。"
                ),
                Line(
                    english: "The follow bar, finance charts and ledger no longer redraw every moment, so they stay smoother while open.",
                    chinese: "跟隨列車、財務圖表和帳目不再每個瞬間重算，開著時更順。"
                ),
                Line(
                    english: "In dark mode, the bankruptcy countdown and news count on red are easy to read.",
                    chinese: "深色模式下，紅底上的破產倒數和新聞數字看得清楚。"
                ),
                Line(
                    english: "Small buttons on phones are easier to tap.",
                    chinese: "手機上的小按鈕更好點了。"
                ),
                Line(
                    english: "Closing 3D while it is still loading no longer wastes the work, and reopening picks it up; the speed tip shows again if it was dismissed unseen.",
                    chinese: "3D 還在載入時關掉不會白費，重開接著用；速度提示被收掉時還會再跳一次。"
                ),
                Line(
                    english: "Stop following is no longer red, and the layer notes, colour names and sell-train confirmation read more clearly.",
                    chinese: "「取消跟隨」不再是紅色，圖層說明、顏色名稱、賣車確認的文字更清楚。"
                ),
                Line(
                    english: "With Reduce Motion on, bubbles, the mini map and panels no longer bounce or slide.",
                    chinese: "打開「減少動態效果」後，泡泡、小地圖和面板不再彈跳或滑動。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-28-93",
            items: [
                Line(
                    english: "Each Taipei Metro line in 3D runs its own trains: C371, C381 and C341, and the Circular line's four-car train.",
                    chinese: "3D 的台北捷運各線跑自己的車：C371、C381、C341，環狀線是四節的列車。"
                ),
                Line(
                    english: "The Liujia and Neiwan lines can both be bought, in either order; Zhuzhong's Liujia line platform is raised, as in reality.",
                    chinese: "六家線和內灣線都能買，先買哪條都行；竹中的六家線月台照真實架高。"
                ),
                Line(
                    english: "Central Taipei in 3D has its landmarks and old city gates; Taipei Station and Taipei 101 are redrawn, and Kaohsiung Station has its two towers.",
                    chinese: "3D 的台北市中心多了地標與城門；台北車站和 101 重畫，高雄車站多了兩棟共構大樓。"
                ),
                Line(
                    english: "3D maps have conifers, shrubs and storage tanks.",
                    chinese: "3D 地圖多了針葉樹、灌木叢和儲槽。"
                ),
                Line(
                    english: "3D quality follows each device's memory and chip: larger iPads look sharper, and phones with less memory stay steady.",
                    chinese: "3D 的畫質照每台裝置的記憶體與晶片調整：大 iPad 更清楚，記憶體小的手機更穩。"
                ),
                Line(
                    english: "When your device can't keep up with the speed you set, a tip says how fast this map really runs and offers to switch to that speed.",
                    chinese: "裝置跑不到設定的倍速時，會跳一次提示，告訴你這張地圖實際跑得到多快，並可一鍵改成那一檔。"
                ),
            ],
            fixes: [
                Line(
                    english: "At 6000× on a big map the game no longer pauses every few seconds or at 6:00 each morning.",
                    chinese: "大地圖開 6000 倍速，不再每隔幾秒或每天早上 6 點卡一下。"
                ),
                Line(
                    english: "The first time 3D opens it no longer freezes for a moment, and far-off city blocks draw faster.",
                    chinese: "第一次開 3D 不再頓一下，遠處的城市畫得更快。"
                ),
                Line(
                    english: "The speed you set is kept through the night skip and in the demo lines.",
                    chinese: "設定的遊戲速度在跳過夜晚和示範路線裡都會保留。"
                ),
                Line(
                    english: "Road markings on bridge approaches lie flat on the road, and pedestrian signals no longer jump.",
                    chinese: "橋頭引道的標線貼著路面，行人號誌不再跳格。"
                ),
                Line(
                    english: "On the whole-island map, bus stops, stations and track line up with Apple Maps instead of sitting about 1 km off.",
                    chinese: "整島世界的站牌、車站和軌道對齊 Apple 地圖，不再偏約 1 公里。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-28",
            items: [
                Line(
                    english: "At night the 3D trains light up: headlights, tail lights and lit windows.",
                    chinese: "夜裡 3D 的列車會亮燈：車頭燈、車尾紅燈和車廂窗。"
                ),
                Line(
                    english: "Train windows reflect the sky, and stainless steel cars shine like metal.",
                    chinese: "列車車窗會反光，不鏽鋼車身有金屬光澤。"
                ),
                Line(
                    english: "The 3D map's pale tint is softer; traffic lights and level crossings keep their own colours.",
                    chinese: "3D 地圖的淡色調更柔；紅綠燈和平交道仍保留原色。"
                ),
                Line(
                    english: "Scooters on 3D streets ride like Taipei's: three kinds, side by side, parked in a row under arcades.",
                    chinese: "3D 街上多了台北那樣的機車：三種車、並排騎、騎樓前停一排。"
                ),
                Line(
                    english: "3D crossings have zebra crossings, scooter waiting boxes, hook-turn boxes and red and yellow kerb lines, as in Taiwan.",
                    chinese: "3D 路口照台灣的做法畫斑馬線、機車停等區、待轉區和紅黃線。"
                ),
                Line(
                    english: "Lanes have marked footpaths, and arcade widths follow the road's class.",
                    chinese: "巷子有標線畫出的人行道，騎樓也依道路等級調整寬度。"
                ),
                Line(
                    english: "3D crossings show pedestrian signals: the green man and the countdown.",
                    chinese: "3D 路口有行人號誌：小綠人和倒數。"
                ),
                Line(
                    english: "3D depots have maintenance sheds, and the Changhua Roundhouse has its turntable.",
                    chinese: "3D 機廠多了檢修庫，彰化的扇形車庫有轉車台。"
                ),
                Line(
                    english: "3D platforms have stop markers, edge lights, bins and train destination boards.",
                    chinese: "3D 月台多了停車位置標、月台邊燈、回收桶和車頭方向幕。"
                ),
                Line(
                    english: "A garbage truck makes its rounds in the evening.",
                    chinese: "傍晚街上會有垃圾車。"
                ),
                Line(
                    english: "City buses run on roads you lay yourself.",
                    chinese: "市區公車可以走自己鋪的路。"
                ),
                Line(
                    english: "Real-world Taiwan maps that give all the land now have roads and buses too, including old games, the demo and the Pingxi Line challenge.",
                    chinese: "土地全給的台灣實景地圖也有道路與公車（舊存檔、實景示範、平溪線挑戰）。"
                ),
                Line(
                    english: "A new real-world game can start at a place in each of Taiwan's 22 counties and cities.",
                    chinese: "實景新局：台灣 22 個縣市各有一個地點可選。"
                ),
                Line(
                    english: "Passenger route searches are much faster, so games with many lines run smoother.",
                    chinese: "乘客的路線搜尋快了很多，線多的存檔更順。"
                ),
            ],
            fixes: [
                Line(
                    english: "Changing the game speed no longer drops the work in progress; the timeline no longer stalls with many trains.",
                    chinese: "改遊戲速度時不再丟掉正在算的進度；車多時時間軸不再卡住。"
                ),
                Line(
                    english: "Train showcase: tap the screen after hiding the buttons and they come back.",
                    chinese: "列車展示：隱藏按鈕後點畫面，按鈕會回來。"
                ),
            ]
        ),
        Entry(
            id: "2026-10-27",
            items: [
                Line(
                    english: "In 3D, the TRA local trains are the new EMU800, EMU500 and EMU900, running mixed.",
                    chinese: "3D 的台鐵區間車換成新的 EMU800、EMU500 和 EMU900，三款混著跑。"
                ),
                Line(
                    english: "In 3D, half the Taipei Metro trains are the new C341.",
                    chinese: "3D 的台北捷運有一半換成新的 C341。"
                ),
                Line(
                    english: "Kaohsiung Station stands on the 3D map: the new station, its great canopy and the old station building.",
                    chinese: "3D 地圖多了高雄車站：新站房、大天棚和帝冠式舊站房。"
                ),
                Line(
                    english: "In 3D, the Puyuma, the Chu-Kuang coaches and the push-pull Tze-Chiang have a new look; the push-pull sets have an E500 at each end.",
                    chinese: "3D 的普悠瑪號、莒光號客車和推拉式自強號換新外型，推拉式兩端都是 E500。"
                ),
                Line(
                    english: "With the train pack, the push-pull Tze-Chiang can take the classic E1000 look.",
                    chinese: "列車包裡，推拉式自強號可以換成 E1000 經典外觀。"
                ),
                Line(
                    english: "Old games can turn on roads and buses: choose the bus tool and tap Turn On Roads and Buses.",
                    chinese: "舊存檔也能開公車：選公車工具，按「打開道路與公車」。"
                ),
                Line(
                    english: "The traffic lights at 3D crossings change with the clock.",
                    chinese: "3D 路口的紅綠燈會照時間換燈。"
                ),
            ],
            fixes: []
        ),
        Entry(
            id: "2026-10-26",
            items: [
                Line(
                    english: "Draw your own bus routes from a station: tap the stops along the streets, and the buses run in 2D and 3D.",
                    chinese: "可以從車站自己畫公車路線：沿著街點站牌，公車在 2D 和 3D 都會跑。"
                ),
                Line(
                    english: "On real-world maps the buses follow the real streets, and a stop tapped beside a real bus stop takes its place and name.",
                    chinese: "實景地圖的公車沿真的街道走；點在真的公車站旁，站牌會吸過去、用它的站名。"
                ),
                Line(
                    english: "Bus stops are numbered, arrows point the way to the station, and one line sums up the stops, distance and minutes.",
                    chinese: "站牌有編號，箭頭指向車站，上方一行寫站數、公里和分鐘。"
                ),
                Line(
                    english: "How to Get There, in a station's panel: pick where to go and see the lines, changes, minutes and fare.",
                    chinese: "車站面板的「怎麼搭」：選要去哪，就看到搭哪條線、轉幾次、幾分鐘、多少錢。"
                ),
                Line(
                    english: "The line panel and the ridership layer show each line's riders, the most crowded sections and the trips no line serves.",
                    chinese: "路線面板與載客量圖層：看每條線的客流、最擠的區間和沒接到的旅客。"
                ),
                Line(
                    english: "In 3D, the Taroko Express, the E500 and the push-pull Tze-Chiang coaches have a new look.",
                    chinese: "3D 的太魯閣號、E500 與推拉式自強號客車外型重做。"
                ),
            ],
            fixes: [
                Line(
                    english: "Continuing or loading a game no longer freezes the screen.",
                    chinese: "按「繼續」或讀存檔時，畫面不再凍住。"
                ),
                Line(
                    english: "The bus tool and the 3D map no longer stop for a moment the first time they read the streets.",
                    chinese: "公車工具和 3D 地圖第一次讀街道時，不再停一下。"
                ),
                Line(
                    english: "When the phone is busy in 3D, the street traffic thins out first; every train and bus stays.",
                    chinese: "3D 負荷重時先少畫街上的車，列車和公車一輛都不少。"
                ),
                Line(
                    english: "In Business and Group count only department stores, hotels and amusement parks.",
                    chinese: "成就「多角經營」「企業集團」只算百貨公司、飯店、遊樂園。"
                ),
            ]
        ),
    ]

    /// The newest entry's id: what ``LauncherPreferences/whatsNewSeen``
    /// is compared with.
    public static var edition: String? { entries.first?.id }

    /// The card's title.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("What's New", "這版新增")
    }

    /// The headings over an entry's two lists.
    public static func itemsHeading(in language: DisplayLanguage) -> String {
        language.text("New", "新增")
    }

    public static func fixesHeading(in language: DisplayLanguage) -> String {
        language.text("Fixed", "修好的")
    }

    /// Under the row's title in Help.
    public static func helpDetail(in language: DisplayLanguage) -> String {
        language.text("What the latest update brought", "最近一次更新多了什麼")
    }

    /// The row's identifier in Help, for the UI tests.
    public static let helpIdentifier = "help.whatsNew"
    /// The card's close button, for the UI tests.
    public static let doneIdentifier = "whatsNew.done"

    /// Whether Help's search, `query`, shows the row: with no search, and
    /// with a search for its title or one of the newest entry's words.
    public static func shows(matching query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard !words.isEmpty else { return true }
        let lines = (entries.first.map { $0.items + $0.fixes } ?? []).flatMap { [$0.english, $0.chinese] }
        let haystack = ([
            title(in: .english), title(in: .traditionalChinese), title(in: .japanese),
            helpDetail(in: .english), helpDetail(in: .traditionalChinese), helpDetail(in: .japanese),
            "update version 更新 版本 新功能",
        ] + lines).joined(separator: "\n").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}
