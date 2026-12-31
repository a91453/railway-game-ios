import GameCore

// The sights of Taiwan a real-world game starts with (ARCHITECTURE decision
// 174). The list began as OpenWorld's `destination-catalog.js`
// (`OpenWorld/reference_snapshot/play/src/world/destination-catalog.js` of
// the owner's reference repository) without the places a railway cannot
// reach (the offshore islands) and the invented ones, with the hot springs
// and the Pingxi sky lanterns added; decision 250 added the island's famous
// sights round its towns (`t…`), so that a 16 km map where people live
// usually has two to five. The places are put on the map by
// `tools/tourism-spots/build_tourism_spots.py` from OpenStreetMap
// (ODbL 1.0), which writes `tools/tourism-spots/taiwan_attractions.json`;
// `TourismSessionTests` checks this table against that file. It is Swift
// rather than a resource because every new game reads its short rows.

public enum AttractionCatalog {
    /// One place: its reference key, names, kind, rating in hundredths of a
    /// star, and where it is on the Earth in degrees.
    public struct Spot: Hashable, Sendable {
        public let id: String
        public let name: String
        public let englishName: String
        public let kind: AttractionKind
        public let stars: Int
        public let latitude: Double
        public let longitude: Double

        init(_ id: String, _ name: String, _ englishName: String, _ kind: AttractionKind, _ stars: Int, _ latitude: Double, _ longitude: Double) {
            self.id = id
            self.name = name
            self.englishName = englishName
            self.kind = kind
            self.stars = stars
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    public static let spots: [Spot] = [
        Spot("s01", "墾丁・小灣", "Kenting Xiaowan", .coast, 400, 21.94509, 120.79897),
        Spot("s02", "九份", "Jiufen", .town, 400, 25.10873, 121.84357),
        Spot("s04", "清水斷崖", "Qingshui Cliff", .mountain, 400, 24.21887, 121.68914),
        Spot("s06", "日月潭", "Sun Moon Lake", .mountain, 450, 23.85472, 120.91679),
        Spot("s07", "阿里山", "Alishan", .mountain, 450, 23.50863, 120.80127),
        Spot("s08", "太魯閣", "Taroko", .mountain, 450, 24.1555, 121.62163),
        Spot("s09", "野柳", "Yehliu", .coast, 350, 25.20535, 121.69142),
        Spot("s11", "合歡山", "Hehuanshan", .mountain, 350, 24.13204, 121.29521),
        Spot("s12", "高美濕地", "Gaomei Wetlands", .coast, 350, 24.31111, 120.56278),
        Spot("s15", "池上伯朗大道", "Chishang Brown Avenue", .mountain, 300, 23.1243, 121.2208),
        Spot("s16", "七星潭", "Qixingtan", .coast, 300, 24.03844, 121.6242),
        Spot("s17", "陽明山擎天崗", "Qingtiangang", .mountain, 300, 25.16498, 121.57558),
        Spot("s18", "清境", "Qingjing", .mountain, 350, 24.04585, 121.15662),
        Spot("s20", "玉山群峰", "Yushan", .mountain, 400, 23.54289, 120.90859),
        Spot("s21", "遠雄海洋公園", "Farglory Ocean Park", .town, 300, 23.90155, 121.60149),
        Spot("s23", "陶朱隱園", "Taozhu Yinyuan", .landmark, 300, 25.0386, 121.5704),
        Spot("s25", "淡江大橋", "Danjiang Bridge", .landmark, 250, 25.1753, 121.4178),
        Spot("s26", "麗寶賽車場", "Lihpao Racing Park", .town, 250, 24.32392, 120.69589),
        Spot("s27", "Xpark・水族探索", "Xpark", .town, 350, 25.01713, 121.21404),
        Spot("h01", "北投溫泉", "Beitou Hot Springs", .hotSpring, 350, 25.13661, 121.50713),
        Spot("h02", "烏來溫泉", "Wulai Hot Springs", .hotSpring, 350, 24.86416, 121.55144),
        Spot("h03", "礁溪溫泉", "Jiaoxi Hot Springs", .hotSpring, 350, 24.82117, 121.76991),
        Spot("h04", "關子嶺溫泉", "Guanziling Hot Springs", .hotSpring, 300, 23.33952, 120.50412),
        Spot("h05", "四重溪溫泉", "Sichongxi Hot Springs", .hotSpring, 300, 22.08335, 120.73428),
        Spot("p01", "平溪天燈", "Pingxi Sky Lanterns", .town, 350, 25.04266, 121.77678),
        Spot("t001", "台北101", "Taipei 101", .landmark, 350, 25.03393, 121.56461),
        Spot("t002", "中正紀念堂", "Chiang Kai-shek Memorial Hall", .landmark, 350, 25.03479, 121.52149),
        Spot("t003", "國立故宮博物院", "National Palace Museum", .museum, 350, 25.10204, 121.54908),
        Spot("t004", "艋舺龍山寺", "Lungshan Temple", .temple, 300, 25.03726, 121.49986),
        Spot("t005", "西門町", "Ximending", .town, 300, 25.04203, 121.5073),
        Spot("t006", "士林夜市", "Shilin Night Market", .nightMarket, 300, 25.08881, 121.52495),
        Spot("t007", "大稻埕迪化街", "Dadaocheng", .town, 300, 25.05591, 121.51004),
        Spot("t008", "象山", "Elephant Mountain", .mountain, 250, 25.02654, 121.57554),
        Spot("t009", "貓空", "Maokong", .mountain, 300, 24.96891, 121.58821),
        Spot("t010", "臺北市立動物園", "Taipei Zoo", .town, 300, 24.99584, 121.58535),
        Spot("t011", "國父紀念館", "Sun Yat-sen Memorial Hall", .landmark, 250, 25.04, 121.56028),
        Spot("t012", "饒河街夜市", "Raohe Night Market", .nightMarket, 250, 25.05055, 121.57543),
        Spot("t013", "華山1914文創園區", "Huashan 1914", .town, 250, 25.04471, 121.529),
        Spot("t014", "竹子湖", "Zhuzihu", .mountain, 250, 25.16828, 121.53937),
        Spot("t015", "淡水老街", "Tamsui Old Street", .town, 350, 25.16968, 121.44075),
        Spot("t016", "淡水漁人碼頭", "Tamsui Fisherman's Wharf", .harbour, 300, 25.18355, 121.40865),
        Spot("t017", "紅毛城", "Fort San Domingo", .landmark, 300, 25.17534, 121.43292),
        Spot("t018", "猴硐貓村", "Houtong Cat Village", .town, 250, 25.08714, 121.82657),
        Spot("t019", "三峽老街", "Sanxia Old Street", .town, 300, 24.93373, 121.3698),
        Spot("t020", "鶯歌老街", "Yingge Old Street", .town, 300, 24.95164, 121.3488),
        Spot("t021", "深坑老街", "Shenkeng Old Street", .town, 250, 25.0015, 121.6141),
        Spot("t022", "白沙灣", "Baishawan Beach", .coast, 250, 25.28454, 121.51688),
        Spot("t023", "福隆海水浴場", "Fulong Beach", .coast, 300, 25.01987, 121.94825),
        Spot("t024", "鼻頭角", "Bitou Cape", .coast, 250, 25.12693, 121.92238),
        Spot("t025", "三貂角燈塔", "Sandiao Cape Lighthouse", .coast, 250, 25.00742, 122.00108),
        Spot("t026", "碧潭", "Bitan", .town, 250, 24.95523, 121.53537),
        Spot("t027", "朱銘美術館", "Juming Museum", .museum, 250, 25.24449, 121.61078),
        Spot("t028", "富貴角燈塔", "Fuguijiao Lighthouse", .coast, 250, 25.29835, 121.53759),
        Spot("t029", "坪林茶鄉", "Pinglin Tea Town", .mountain, 250, 24.93715, 121.71156),
        Spot("t030", "林本源園邸", "Lin Family Garden", .town, 250, 25.0107, 121.45473),
        Spot("t031", "基隆廟口夜市", "Keelung Miaokou Night Market", .nightMarket, 300, 25.12855, 121.74285),
        Spot("t032", "和平島", "Heping Island", .coast, 300, 25.16092, 121.76693),
        Spot("t033", "正濱漁港", "Zhengbin Fishing Port", .harbour, 250, 25.1525, 121.76899),
        Spot("t034", "八斗子潮境", "Badouzi", .coast, 250, 25.14493, 121.79217),
        Spot("t035", "大溪老街", "Daxi Old Street", .town, 300, 24.88536, 121.28737),
        Spot("t036", "慈湖", "Cihu", .landmark, 250, 24.84063, 121.29518),
        Spot("t037", "石門水庫", "Shimen Reservoir", .mountain, 250, 24.81315, 121.24555),
        Spot("t038", "小人國", "Window on China", .town, 250, 24.846, 121.212),
        Spot("t039", "拉拉山", "Lalashan", .mountain, 300, 24.73038, 121.43411),
        Spot("t040", "角板山", "Jiaobanshan", .mountain, 250, 24.8166, 121.34971),
        Spot("t041", "永安漁港", "Yong'an Fishing Port", .harbour, 200, 24.98899, 121.01425),
        Spot("t042", "桃園忠烈祠", "Taoyuan Martyrs' Shrine", .landmark, 200, 25.00615, 121.3251),
        Spot("t043", "六福村", "Leofoo Village", .town, 300, 24.82025, 121.18114),
        Spot("t044", "新竹城隍廟", "Hsinchu City God Temple", .temple, 300, 24.80433, 120.96602),
        Spot("t045", "南寮漁港", "Nanliao Fishing Port", .harbour, 250, 24.84962, 120.92889),
        Spot("t046", "香山濕地", "Xiangshan Wetland", .coast, 250, 24.78355, 120.91498),
        Spot("t047", "內灣老街", "Neiwan Old Street", .town, 300, 24.70621, 121.18102),
        Spot("t048", "北埔老街", "Beipu Old Street", .town, 250, 24.69994, 121.0577),
        Spot("t049", "司馬庫斯", "Smangus", .mountain, 300, 24.578, 121.336),
        Spot("t050", "勝興車站", "Shengxing Station", .town, 300, 24.39264, 120.78819),
        Spot("t051", "龍騰斷橋", "Longteng Bridge Ruins", .mountain, 300, 24.35862, 120.7732),
        Spot("t052", "三義木雕街", "Sanyi Wood Carving Street", .town, 250, 24.40594, 120.76106),
        Spot("t053", "南庄老街", "Nanzhuang Old Street", .town, 300, 24.59906, 120.9992),
        Spot("t054", "泰安溫泉", "Tai'an Hot Springs", .hotSpring, 300, 24.47151, 120.9787),
        Spot("t055", "通霄海水浴場", "Tongxiao Beach", .coast, 250, 24.49612, 120.67093),
        Spot("t056", "好望角", "Haowangjiao", .coast, 200, 24.60194, 120.73119),
        Spot("t057", "逢甲夜市", "Fengjia Night Market", .nightMarket, 350, 24.17821, 120.64599),
        Spot("t058", "彩虹眷村", "Rainbow Village", .town, 250, 24.13378, 120.60993),
        Spot("t059", "臺中國家歌劇院", "National Taichung Theater", .landmark, 250, 24.16287, 120.64039),
        Spot("t060", "宮原眼科", "Miyahara", .town, 250, 24.138, 120.684),
        Spot("t061", "路思義教堂", "Luce Memorial Chapel", .landmark, 250, 24.17889, 120.60053),
        Spot("t062", "大甲鎮瀾宮", "Dajia Jenn Lann Temple", .temple, 300, 24.34527, 120.62346),
        Spot("t063", "梧棲漁港", "Wuqi Fishing Port", .harbour, 250, 24.29231, 120.51778),
        Spot("t064", "谷關溫泉", "Guguan Hot Springs", .hotSpring, 300, 24.20353, 121.00684),
        Spot("t065", "武陵農場", "Wuling Farm", .mountain, 300, 24.37663, 121.30872),
        Spot("t066", "新社花海", "Xinshe", .mountain, 250, 24.18826, 120.81167),
        Spot("t067", "后豐鐵馬道", "Houfeng Bikeway", .town, 250, 24.28523, 120.72951),
        Spot("t068", "霧峰林家", "Wufeng Lin Family Mansion", .town, 200, 24.06308, 120.70124),
        Spot("t069", "鹿港老街", "Lukang Old Street", .town, 350, 24.05595, 120.43295),
        Spot("t070", "八卦山大佛", "Baguashan Buddha", .landmark, 300, 24.07857, 120.54887),
        Spot("t071", "彰化扇形車庫", "Changhua Roundhouse", .landmark, 300, 24.08611, 120.54013),
        Spot("t072", "田尾公路花園", "Tianwei Highway Garden", .town, 250, 23.89612, 120.53123),
        Spot("t073", "王功漁港", "Wanggong Fishing Port", .harbour, 250, 23.96904, 120.32455),
        Spot("t074", "集集車站", "Jiji Station", .town, 300, 23.82688, 120.78543),
        Spot("t075", "溪頭", "Xitou", .mountain, 300, 23.6741, 120.79637),
        Spot("t076", "埔里酒廠", "Puli Winery", .town, 250, 23.9693, 120.96009),
        Spot("t077", "九族文化村", "Formosan Aboriginal Culture Village", .town, 300, 23.86607, 120.94836),
        Spot("t078", "車埕", "Checheng", .town, 250, 23.83335, 120.86576),
        Spot("t079", "奧萬大", "Aowanda", .mountain, 250, 23.95343, 121.17752),
        Spot("t080", "東埔溫泉", "Dongpu Hot Springs", .hotSpring, 300, 23.56519, 120.93197),
        Spot("t081", "中台禪寺", "Chung Tai Chan Monastery", .temple, 250, 24.00924, 120.94455),
        Spot("t082", "北港朝天宮", "Beigang Chaotian Temple", .temple, 350, 23.56811, 120.30467),
        Spot("t083", "劍湖山世界", "Janfusun Fancyworld", .town, 300, 23.61789, 120.57778),
        Spot("t084", "西螺大橋", "Xiluo Bridge", .landmark, 250, 23.80616, 120.46073),
        Spot("t085", "虎尾糖廠", "Huwei Sugar Factory", .town, 200, 23.709, 120.432),
        Spot("t086", "斗六太平老街", "Douliu Taiping Old Street", .town, 200, 23.70875, 120.542),
        Spot("t087", "檜意森活村", "Hinoki Village", .town, 250, 23.48574, 120.45433),
        Spot("t088", "奮起湖", "Fenqihu", .mountain, 300, 23.50227, 120.69666),
        Spot("t089", "故宮南院", "Southern Branch of the Palace Museum", .museum, 300, 23.47383, 120.29235),
        Spot("t090", "東石漁人碼頭", "Dongshi Fisherman's Wharf", .harbour, 250, 23.45109, 120.13529),
        Spot("t091", "新港奉天宮", "Xingang Fengtian Temple", .temple, 250, 23.55678, 120.34789),
        Spot("t092", "赤崁樓", "Chihkan Tower", .landmark, 350, 22.99736, 120.20268),
        Spot("t093", "安平古堡", "Anping Old Fort", .landmark, 350, 23.0013, 120.16051),
        Spot("t094", "神農街", "Shennong Street", .town, 250, 22.99783, 120.19596),
        Spot("t095", "臺南孔廟", "Tainan Confucius Temple", .temple, 250, 22.99036, 120.20406),
        Spot("t096", "奇美博物館", "Chimei Museum", .museum, 350, 22.93438, 120.22618),
        Spot("t097", "四草綠色隧道", "Sicao Green Tunnel", .coast, 250, 23.0209, 120.13482),
        Spot("t098", "七股鹽山", "Qigu Salt Mountain", .coast, 300, 23.15418, 120.1042),
        Spot("t099", "井仔腳瓦盤鹽田", "Jingzaijiao Salt Field", .coast, 200, 23.187, 120.079),
        Spot("t100", "烏山頭水庫", "Wushantou Reservoir", .mountain, 250, 23.2078, 120.36983),
        Spot("t101", "新化老街", "Xinhua Old Street", .town, 200, 23.038, 120.31),
        Spot("t102", "十鼓文創園區", "Ten Drum Culture Village", .town, 200, 22.93904, 120.23098),
        Spot("t103", "麻豆代天府", "Madou Daitian Temple", .temple, 200, 23.19024, 120.26013),
        Spot("t104", "駁二藝術特區", "The Pier-2 Art Center", .town, 300, 22.61958, 120.28213),
        Spot("t105", "旗津", "Cijin", .coast, 300, 22.61326, 120.26858),
        Spot("t106", "西子灣", "Sizihwan", .coast, 300, 22.6235, 120.26238),
        Spot("t107", "蓮池潭", "Lotus Pond", .town, 300, 22.67865, 120.29704),
        Spot("t108", "六合夜市", "Liuhe Night Market", .nightMarket, 250, 22.63233, 120.2998),
        Spot("t109", "佛光山", "Fo Guang Shan", .temple, 350, 22.75492, 120.44743),
        Spot("t110", "義大世界", "E-DA World", .town, 300, 22.73089, 120.40897),
        Spot("t111", "高雄85大樓", "85 Sky Tower", .landmark, 250, 22.61165, 120.30013),
        Spot("t112", "衛武營", "Weiwuying", .landmark, 250, 22.62671, 120.34326),
        Spot("t113", "美濃", "Meinong", .town, 250, 22.91116, 120.55747),
        Spot("t114", "旗山老街", "Qishan Old Street", .town, 250, 22.88461, 120.48192),
        Spot("t115", "寶來溫泉", "Baolai Hot Springs", .hotSpring, 250, 23.108, 120.702),
        Spot("t116", "茂林", "Maolin", .mountain, 250, 22.88442, 120.66534),
        Spot("t117", "田寮月世界", "Tianliao Moon World", .mountain, 250, 22.88784, 120.38774),
        Spot("t118", "澄清湖", "Chengcing Lake", .town, 250, 22.65631, 120.35166),
        Spot("t119", "鵝鑾鼻燈塔", "Eluanbi Lighthouse", .coast, 350, 21.90196, 120.85163),
        Spot("t120", "國立海洋生物博物館", "National Museum of Marine Biology and Aquarium", .coast, 350, 22.04604, 120.69833),
        Spot("t121", "大鵬灣", "Dapeng Bay", .coast, 250, 22.45426, 120.47636),
        Spot("t122", "台灣原住民族文化園區", "Indigenous Peoples Cultural Park", .town, 250, 22.70771, 120.6569),
        Spot("t123", "勝利星村", "Victory Village", .town, 200, 22.67824, 120.48456),
        Spot("t124", "恆春古城", "Hengchun Old Town", .landmark, 250, 22.001, 120.746),
        Spot("t125", "佳樂水", "Jialeshui", .coast, 250, 22.00655, 120.877),
        Spot("t126", "國立傳統藝術中心", "National Center for Traditional Arts", .town, 300, 24.68614, 121.82236),
        Spot("t127", "羅東夜市", "Luodong Night Market", .nightMarket, 300, 24.67628, 121.76862),
        Spot("t128", "蘇澳冷泉", "Su'ao Cold Spring", .hotSpring, 300, 24.5968, 121.851),
        Spot("t129", "南方澳", "Nanfang'ao", .harbour, 250, 24.58523, 121.87186),
        Spot("t130", "太平山", "Taipingshan", .mountain, 350, 24.49282, 121.53502),
        Spot("t131", "外澳海灘", "Waiao Beach", .coast, 250, 24.87736, 121.84328),
        Spot("t132", "蘭陽博物館", "Lanyang Museum", .museum, 250, 24.86882, 121.83265),
        Spot("t133", "梅花湖", "Meihua Lake", .mountain, 200, 24.64307, 121.73286),
        Spot("t134", "鳩之澤溫泉", "Jiuzhize Hot Springs", .hotSpring, 250, 24.587, 121.515),
        Spot("t135", "東大門夜市", "Dongdamen Night Market", .nightMarket, 300, 23.97239, 121.61067),
        Spot("t136", "鯉魚潭", "Liyu Lake", .mountain, 250, 23.92938, 121.506),
        Spot("t137", "瑞穗溫泉", "Ruisui Hot Springs", .hotSpring, 250, 23.49652, 121.34329),
        Spot("t138", "六十石山", "Liushidan Mountain", .mountain, 300, 23.124, 121.278),
        Spot("t139", "石梯坪", "Shitiping", .coast, 250, 23.4908, 121.51007),
        Spot("t140", "林田山", "Lintianshan", .town, 200, 23.71856, 121.40157),
        Spot("t141", "三仙台", "Sanxiantai", .coast, 300, 23.12363, 121.41272),
        Spot("t142", "多良車站", "Duoliang Station", .coast, 300, 22.50754, 120.9589),
        Spot("t143", "知本溫泉", "Zhiben Hot Springs", .hotSpring, 300, 22.69606, 121.02412),
        Spot("t144", "鹿野高台", "Luye Highland", .mountain, 300, 22.91597, 121.12075),
        Spot("t145", "鐵花村", "Tiehua Village", .town, 250, 22.75322, 121.14605),
        Spot("t146", "小野柳", "Xiaoyeliu", .coast, 250, 22.79448, 121.19585),
        Spot("t147", "新莊廟街", "Xinzhuang Temple Street", .town, 200, 25.03633, 121.45336),
        Spot("t148", "林口竹林山觀音寺", "Zhulinshan Guanyin Temple", .temple, 200, 25.0825, 121.39067),
        Spot("t149", "埔心牧場", "Puxin Ranch", .town, 250, 24.92, 121.181),
        Spot("t150", "竹圍漁港", "Zhuwei Fishing Port", .harbour, 250, 25.11732, 121.24224),
        Spot("t151", "承天禪寺", "Chengtian Temple", .mountain, 200, 24.975, 121.429),
        Spot("t152", "新瓦屋客家文化保存區", "Xinwawu Hakka Village", .town, 200, 24.81203, 121.02707),
        Spot("t153", "東港東隆宮", "Donglong Temple", .temple, 300, 22.46305, 120.44879),
        Spot("t154", "九二一地震教育園區", "921 Earthquake Museum", .museum, 250, 24.04229, 120.69888),
        Spot("t155", "汐止拱北殿", "Gongbei Temple", .mountain, 200, 25.09439, 121.64195),
        Spot("t156", "大樹舊鐵橋", "Old Iron Bridge of Dashu", .landmark, 250, 22.65575, 120.42935),
        Spot("t157", "橋頭糖廠", "Qiaotou Sugar Factory", .town, 250, 22.75522, 120.31552),
        Spot("t158", "國立臺灣歷史博物館", "National Museum of Taiwan History", .museum, 250, 23.05887, 120.23387),
        Spot("t159", "望高寮", "Wanggaoliao", .mountain, 200, 24.14514, 120.57807),
        Spot("t160", "嘉義文化路夜市", "Chiayi Wenhua Road Night Market", .nightMarket, 250, 23.48081, 120.44939),
        Spot("t161", "蘭潭", "Lantan Lake", .mountain, 200, 23.46562, 120.48099),
        Spot("t162", "百果山", "Baiguoshan", .mountain, 200, 23.94677, 120.60655),
        Spot("t163", "富岡老街", "Fugang Old Street", .town, 200, 24.93517, 121.08306),
        Spot("t164", "虎頭埤", "Hutoupi", .mountain, 250, 23.02847, 120.34075),
        Spot("t165", "豐原廟東夜市", "Fengyuan Miaodong Night Market", .nightMarket, 200, 24.25121, 120.7193),
        Spot("t166", "石岡水壩", "Shigang Dam", .mountain, 200, 24.277, 120.781),
        Spot("t167", "崎頂海水浴場", "Qiding Beach", .coast, 200, 24.72288, 120.86524),
        Spot("t168", "苗栗鐵道文物展示館", "Miaoli Railway Museum", .museum, 200, 24.57, 120.822),
        Spot("t169", "萬金聖母聖殿", "Wanjin Basilica", .landmark, 200, 22.59508, 120.61117),
        Spot("t170", "幾米廣場", "Jimmy Square", .town, 200, 24.75249, 121.75692),
        Spot("t171", "冬山河親水公園", "Dongshan River Water Park", .town, 250, 24.63828, 121.79012),
        Spot("t172", "古坑華山", "Gukeng Huashan", .mountain, 200, 23.637, 120.606),
        Spot("t173", "中興新村", "Zhongxing New Village", .town, 200, 23.95721, 120.68769),
        Spot("t174", "湖口老街", "Hukou Old Street", .town, 250, 24.87724, 121.05832),
        Spot("t175", "南鯤鯓代天府", "Nankunshen Daitian Temple", .temple, 300, 23.28584, 120.14344),
        Spot("t176", "阿公店水庫", "Agongdian Reservoir", .mountain, 200, 22.82115, 120.3571),
        Spot("t177", "蚵仔寮漁港", "Keziliao Fishing Port", .harbour, 200, 22.72549, 120.25244),
        Spot("t178", "菁寮老街", "Jingliao Old Street", .town, 200, 23.355, 120.357),
        Spot("t179", "山上花園水道博物館", "Shanshang Water Museum", .museum, 200, 23.0871, 120.35988),
        Spot("t180", "尖山埤", "Jianshanpi", .mountain, 200, 23.26269, 120.39143),
        Spot("t181", "明德水庫", "Mingde Reservoir", .mountain, 200, 24.58652, 120.89707),
        Spot("t182", "草漯沙丘", "Caota Sand Dunes", .coast, 250, 25.07447, 121.13145),
        Spot("t183", "鹽水月津港", "Yueijin Harbor", .town, 250, 23.31745, 120.26603),
        Spot("t184", "吉安慶修院", "Qingxiu Temple", .temple, 200, 23.9736, 121.56457),
        Spot("t185", "紅毛港文化園區", "Hongmaogang Cultural Park", .coast, 200, 22.55064, 120.31799),
        Spot("t186", "松柏嶺受天宮", "Songbailing Shoutian Temple", .mountain, 250, 23.889, 120.656),
        Spot("t187", "苑裡藺草文化館", "Yuanli Rush Weaving Museum", .museum, 200, 24.414, 120.651),
        Spot("t188", "初鹿牧場", "Chulu Ranch", .mountain, 250, 22.802, 121.074),
        Spot("t189", "雲中街生活聚落", "Yunzhong Street Settlement", .town, 200, 23.70835, 120.53995),
        // Decision 589: the Bali end of the Tamsui–Bali ferry.
        Spot("t190", "八里渡船頭老街", "Bali Old Street", .town, 250, 25.15853, 121.4348),
        // Decision 774: fishing ports on the Tourism Administration's list.
        Spot("t191", "龍鳳漁港", "Longfeng Fishing Port", .harbour, 200, 24.69996, 120.85677),
        Spot("t192", "布袋漁港", "Budai Fishing Port", .harbour, 250, 23.37931, 120.15568),
    ]

    // Decision 894: each country's sights are a table of their own:
    // Taiwan's above (``spots``, which `tools/tourism-spots` writes), then
    // Hong Kong's, Finland's and Japan's, in ``byCountry``. A map holds the
    // ones inside its bounds, so each map lists its own country's only.
    // The overseas places are OpenStreetMap's (ODbL 1.0, credited in
    // `DataSourceCredits`), read from osmtoday.com's whole extracts of
    // 2026-11-20 (`asia/china/hong_kong.pbf`, `europe/finland.pbf`,
    // `asia/japan/kyushu.pbf`); each row names the element it was read
    // from. The few rated four stars or more ask for a line on a new map
    // (``MapAlerts/alertedSightStars``), as Taiwan's best-known do: two or
    // three a map.

    /// Decision 880: Hong Kong's sights. The first is the one the Ngong
    /// Ping cable car goes up to: the Tian Tan Buddha, way 45659816
    /// (`tourism=attraction`), 460 m from the cable car's upper station.
    /// Decision 894 added the rest.
    public static let hongKongSpots: [Spot] = [
        Spot("hk01", "天壇大佛", "Tian Tan Buddha", .landmark, 350, 22.25395, 113.90502),
        // Way 143716612, the Peak Tower at the Peak Tram's upper end.
        Spot("hk02", "太平山頂", "Victoria Peak", .mountain, 400, 22.27127, 114.15005),
        // Way 377094298 (`tourism=theme_park`); the Disneyland Resort line's end.
        // Decision 2065: named by its bay, not by the park's trademark
        // (``formerNames`` finds it in older saves).
        Spot("hk03", "竹篙灣主題樂園", "Penny's Bay Theme Park", .town, 400, 22.31194, 114.04238),
        // The park is a relation; its middle, between its substations (ways 301326736, 657941234).
        Spot("hk04", "海洋公園", "Ocean Park", .town, 400, 22.24600, 114.17600),
        // Way 880775625.
        Spot("hk05", "廟街夜市", "Temple Street Night Market", .nightMarket, 350, 22.30689, 114.17008),
        // Way 880780511.
        Spot("hk06", "女人街", "Ladies' Market", .nightMarket, 300, 22.31710, 114.17102),
        // Way 264462808.
        Spot("hk07", "黃大仙祠", "Wong Tai Sin Temple", .temple, 350, 22.34274, 114.19374),
        // Way 109743814.
        Spot("hk08", "志蓮淨苑", "Chi Lin Nunnery", .temple, 300, 22.34062, 114.20553),
        // Way 137331476.
        Spot("hk09", "車公廟", "Che Kung Temple", .temple, 300, 22.37331, 114.18300),
        // Way 319658451, on Hollywood Road.
        Spot("hk10", "文武廟", "Man Mo Temple", .temple, 300, 22.28396, 114.15009),
        // The clock tower of the 3D map's landmarks (decision 2220), beside the Cultural Centre.
        Spot("hk11", "尖沙咀鐘樓", "Tsim Sha Tsui Clock Tower", .landmark, 350, 22.29358, 114.16954),
        // Way 998741825, before the Convention Centre (decision 791).
        Spot("hk12", "金紫荊廣場", "Golden Bauhinia Square", .landmark, 300, 22.28425, 114.17385),
        // Node 2106910301, in the International Commerce Centre (decision 791).
        Spot("hk13", "天際100", "Sky100", .landmark, 300, 22.30334, 114.16038),
        // Way 549702815.
        Spot("hk14", "M+", "M+", .museum, 350, 22.30078, 114.15906),
        // Way 640750810.
        Spot("hk15", "香港故宮文化博物館", "Hong Kong Palace Museum", .museum, 350, 22.30168, 114.15562),
        // Way 323202866.
        Spot("hk16", "香港摩天輪", "Hong Kong Observation Wheel", .landmark, 300, 22.28545, 114.16172),
        // Way 988355887.
        Spot("hk17", "蘭桂坊", "Lan Kwai Fong", .town, 300, 22.28077, 114.15528),
        // Node 1122164722.
        Spot("hk18", "赤柱市集", "Stanley Market", .town, 300, 22.21820, 114.21252),
        // Way 155997180.
        Spot("hk19", "淺水灣", "Repulse Bay", .coast, 300, 22.23665, 114.19594),
        // Way 244105525, the fishing village's market.
        Spot("hk20", "大澳", "Tai O", .harbour, 300, 22.25461, 113.86176),
        // Way 100134959.
        Spot("hk21", "香港濕地公園", "Hong Kong Wetland Park", .coast, 300, 22.46892, 114.00620),
    ]

    /// Decision 894: Finland's sights, round Rovaniemi on the Arctic Circle.
    public static let finlandSpots: [Spot] = [
        // Way 638826898 (`tourism=theme_park`), the village of decision 818 and its reindeer (decision 840).
        Spot("fi01", "聖誕老人村", "Santa Claus Village", .landmark, 450, 66.54302, 25.84579),
        // Node 13626402703.
        Spot("fi02", "北極圈科學館", "Arktikum", .museum, 400, 66.50754, 25.72598),
        // Way 550880589, the ski slopes over the town.
        Spot("fi03", "歐納斯山", "Ounasvaara", .mountain, 350, 66.50565, 25.78707),
        // Way 788810046.
        Spot("fi04", "伐木工蠟燭橋", "Lumberjack's Candle Bridge", .landmark, 250, 66.50286, 25.74243),
        // Way 190256486.
        Spot("fi05", "羅瓦涅米教堂", "Rovaniemi Church", .temple, 250, 66.49462, 25.72877),
        // Way 154893241.
        Spot("fi06", "科倫迪文化館", "Korundi House of Culture", .museum, 250, 66.50089, 25.71866),
        // Way 49921713, Alvar Aalto's hall.
        Spot("fi07", "拉普蘭廳", "Lappia Hall", .landmark, 250, 66.49696, 25.72019),
        // Way 347217443.
        Spot("fi08", "羅瓦涅米民俗博物館", "Rovaniemi Local Heritage Museum", .museum, 200, 66.47979, 25.74117),
        // Way 49747658.
        Spot("fi09", "拉普蘭森林博物館", "Forestry Museum of Lapland", .museum, 200, 66.47792, 25.75895),
        // Way 220594337, at the Kemijärvi line's end.
        Spot("fi10", "凱米耶爾維教堂", "Kemijärvi Church", .temple, 200, 66.71546, 27.43843),
    ]

    /// Japan's sights: Kyushu's and Yamaguchi's, then Kansai's (decision
    /// 2304), whose later place keeps the earlier ones' numbers.
    public static let japanSpots: [Spot] = kyushuSpots + kansaiSpots

    /// Decision 894: the sights round Fukuoka; decision 994: and the
    /// rest of Fukuoka, Saga and Kumamoto prefectures; decision 997: and
    /// Nagasaki Prefecture's; decisions 1070 and 1115: and Kagoshima's and
    /// Yamaguchi's; decision 1128: and Oita's and Miyazaki's.
    public static let kyushuSpots: [Spot] = [
        // Way 772670439, the 3D map's tower (decision 854).
        Spot("jp01", "福岡塔", "Fukuoka Tower", .landmark, 400, 33.59333, 130.35151),
        // Way 28445837, the 3D map's dome.
        Spot("jp02", "福岡巨蛋", "Fukuoka Dome", .landmark, 350, 33.59530, 130.36215),
        // Node 4908537226.
        Spot("jp03", "中洲屋台", "Nakasu Yatai", .nightMarket, 400, 33.59139, 130.40706),
        // Way 45779975.
        Spot("jp04", "櫛田神社", "Kushida Shrine", .temple, 350, 33.59300, 130.41041),
        // Between its two bicycle parks (nodes 13040556464, 13040556495).
        Spot("jp05", "博多運河城", "Canal City Hakata", .town, 350, 33.59025, 130.41112),
        // Way 23344558.
        Spot("jp06", "大濠公園", "Ohori Park", .town, 350, 33.58706, 130.37695),
        // Way 345642780, the castle's park.
        Spot("jp07", "福岡城跡", "Fukuoka Castle Ruins", .landmark, 300, 33.58440, 130.38230),
        // Node 7077357362, the main hall.
        Spot("jp08", "筥崎宮", "Hakozaki Shrine", .temple, 300, 33.61459, 130.42346),
        // Way 767775372.
        Spot("jp09", "東長寺", "Tocho-ji", .temple, 300, 33.59513, 130.41410),
        // Way 210616030.
        Spot("jp10", "福岡市博物館", "Fukuoka City Museum", .museum, 300, 33.58982, 130.35310),
        // Node 1423779941.
        Spot("jp11", "福岡亞洲美術館", "Fukuoka Asian Art Museum", .museum, 250, 33.59497, 130.40582),
        // Way 169652278.
        Spot("jp12", "福岡市動植物園", "Fukuoka Zoo and Botanical Garden", .town, 300, 33.57333, 130.38927),
        // Node 7077424152, on Shikanoshima.
        Spot("jp13", "志賀海神社", "Shikaumi Shrine", .temple, 250, 33.66808, 130.31316),
        // Decision 994: the rest of Fukuoka, Saga and Kumamoto prefectures,
        // the three of the Japan map (decision 991), read from the same
        // extract of 2026-11-25. Those outside a map's bounds stay off it
        // until it grows to them.
        // Fukuoka prefecture. Way 1353165321.
        Spot("jp14", "太宰府天滿宮", "Dazaifu Tenmangu", .temple, 350, 33.52107, 130.53591),
        // Way 134721523.
        Spot("jp15", "九州國立博物館", "Kyushu National Museum", .museum, 300, 33.51815, 130.53810),
        // Way 1180032939.
        Spot("jp16", "竈門神社", "Kamado Shrine", .temple, 250, 33.52885, 130.55244),
        // Node 9079593371.
        Spot("jp17", "門司港懷舊區", "Mojiko Retro", .town, 350, 33.94393, 130.96488),
        // Way 32387865, beside Mojiko station.
        Spot("jp18", "九州鐵道紀念館", "Kyushu Railway History Museum", .museum, 300, 33.94333, 130.96208),
        // Way 153209407, the keep.
        Spot("jp19", "小倉城", "Kokura Castle", .landmark, 300, 33.88451, 130.87417),
        // Way 660855879.
        Spot("jp20", "旦過市場", "Tanga Market", .town, 250, 33.88145, 130.87965),
        // Node 1250723383, the summit of the night view.
        Spot("jp21", "皿倉山", "Mount Sarakura", .mountain, 300, 33.84646, 130.79646),
        // Way 541232948.
        Spot("jp22", "河內藤園", "Kawachi Wisteria Garden", .mountain, 300, 33.83206, 130.79239),
        // Way 1106136483, the quasi-national park.
        Spot("jp23", "平尾台", "Hiraodai", .mountain, 250, 33.76377, 130.90403),
        // Way 427344589, Hetsu-miya.
        Spot("jp24", "宗像大社", "Munakata Taisha", .temple, 300, 33.83028, 130.51435),
        // Way 182326230.
        Spot("jp25", "海之中道海洋世界", "Marine World Uminonakamichi", .coast, 300, 33.66090, 130.36377),
        // Way 705639494.
        Spot("jp26", "能古島海島公園", "Nokonoshima Island Park", .coast, 250, 33.63282, 130.30133),
        // Node 6386259585, the wedded rocks.
        Spot("jp27", "櫻井二見浦", "Sakurai Futamigaura", .coast, 300, 33.64016, 130.19669),
        // Node 5543105952, where the punts set off.
        Spot("jp28", "柳川遊船", "Yanagawa River Cruise", .town, 350, 33.16693, 130.41637),
        // Way 360717768.
        Spot("jp29", "御花", "Ohana Villa", .landmark, 250, 33.15827, 130.39817),
        // Way 1223204149, the town's museum.
        Spot("jp30", "秋月城下町", "Akizuki Castle Town", .town, 250, 33.46930, 130.69404),
        // Way 1151608789.
        Spot("jp31", "二日市溫泉", "Futsukaichi Onsen", .hotSpring, 250, 33.48979, 130.51433),
        // Node 5576408468.
        Spot("jp32", "原鶴溫泉", "Harazuru Onsen", .hotSpring, 250, 33.35173, 130.78126),
        // Saga prefecture. Way 500427895.
        Spot("jp33", "唐津城", "Karatsu Castle", .landmark, 300, 33.45354, 129.97818),
        // Node 5688817086.
        Spot("jp34", "七釜", "Nanatsugama", .coast, 250, 33.54896, 129.93196),
        // Node 6657820685.
        Spot("jp35", "波戶岬", "Cape Hado", .coast, 250, 33.55528, 129.84659),
        // Node 3388730193.
        Spot("jp36", "名護屋城跡", "Hizen Nagoya Castle Ruins", .landmark, 250, 33.52912, 129.86991),
        // Node 12871663876.
        Spot("jp37", "吉野里歷史公園", "Yoshinogari Historical Park", .landmark, 300, 33.32542, 130.38438),
        // Way 753612753.
        Spot("jp38", "祐德稻荷神社", "Yutoku Inari Shrine", .temple, 300, 33.07436, 130.10863),
        // Way 568000739, the public bath.
        Spot("jp39", "嬉野溫泉", "Ureshino Onsen", .hotSpring, 300, 33.09660, 129.98554),
        // Node 5228408622, behind the gate tower.
        Spot("jp40", "武雄溫泉", "Takeo Onsen", .hotSpring, 300, 33.19658, 130.01429),
        // Way 991958955.
        Spot("jp41", "御船山樂園", "Mifuneyama Rakuen", .town, 250, 33.18208, 130.01783),
        // Node 3755901803, Arita's porcelain torii.
        Spot("jp42", "陶山神社", "Tozan Shrine", .temple, 250, 33.18894, 129.89929),
        // Way 260195961.
        Spot("jp43", "大川內山", "Okawachiyama", .town, 250, 33.23443, 129.89360),
        // Way 511628392.
        Spot("jp44", "佐賀城本丸歷史館", "Saga Castle History Museum", .museum, 250, 33.24536, 130.30280),
        // Way 480824452.
        Spot("jp45", "佐賀熱氣球博物館", "Saga Balloon Museum", .museum, 250, 33.25243, 130.30051),
        // Kumamoto prefecture. Way 375062710, the castle's park.
        Spot("jp46", "熊本城", "Kumamoto Castle", .landmark, 400, 32.80591, 130.70527),
        // Way 682657477.
        Spot("jp47", "水前寺成趣園", "Suizenji Jojuen", .town, 350, 32.79087, 130.73455),
        // Node 5412185621.
        Spot("jp48", "熊本熊廣場", "Kumamon Square", .town, 250, 32.80185, 130.71244),
        // Way 660871771.
        Spot("jp49", "熊本市動植物園", "Kumamoto City Zoo and Botanical Garden", .town, 250, 32.77476, 130.74816),
        // Node 1423805703.
        Spot("jp50", "本妙寺", "Honmyo-ji", .temple, 200, 32.81720, 130.68672),
        // Node 917987193, the volcano.
        Spot("jp51", "阿蘇山", "Mount Aso", .mountain, 350, 32.88270, 131.09474),
        // Node 5603129121.
        Spot("jp52", "草千里濱", "Kusasenri", .mountain, 300, 32.88071, 131.05384),
        // Way 412025724.
        Spot("jp53", "阿蘇神社", "Aso Shrine", .temple, 250, 32.94781, 131.11582),
        // Way 477419441, the lookout.
        Spot("jp54", "大觀峰", "Daikanbo", .mountain, 300, 32.99567, 131.06710),
        // Node 2753566590.
        Spot("jp55", "黑川溫泉", "Kurokawa Onsen", .hotSpring, 350, 33.07771, 131.14194),
        // Node 8270409909, the spa's shrine.
        Spot("jp56", "杖立溫泉", "Tsuetate Onsen", .hotSpring, 250, 33.18075, 131.03613),
        // Node 4478978090.
        Spot("jp57", "鍋瀑布", "Nabegataki Falls", .mountain, 250, 33.13785, 131.03511),
        // Node 4486759494.
        Spot("jp58", "白川水源", "Shirakawa Spring", .mountain, 250, 32.82447, 131.09453),
        // Node 6228628173.
        Spot("jp59", "通潤橋", "Tsujun Bridge", .landmark, 300, 32.68150, 130.99389),
        // Node 5340095133.
        Spot("jp60", "三角西港", "Misumi West Port", .harbour, 250, 32.62199, 130.45575),
        // Node 5603040088, the first of the Amakusa bridges.
        Spot("jp61", "天門橋", "Tenmon Bridge", .landmark, 250, 32.61122, 130.45849),
        // Node 4583029374.
        Spot("jp62", "崎津聚落", "Sakitsu Village", .town, 300, 32.31300, 130.02443),
        // Way 928735534.
        Spot("jp63", "大江天主堂", "Oe Church", .temple, 250, 32.33687, 129.99290),
        // Node 1735884331.
        Spot("jp64", "人吉城跡", "Hitoyoshi Castle Ruins", .landmark, 250, 32.21112, 130.76656),
        // Way 258076699.
        Spot("jp65", "青井阿蘇神社", "Aoi Aso Shrine", .temple, 300, 32.21345, 130.75308),
        // Way 694507095, the public bath Sakurayu.
        Spot("jp66", "山鹿溫泉", "Yamaga Onsen", .hotSpring, 250, 33.01439, 130.68899),
        // Way 1540939189.
        Spot("jp67", "萬田坑", "Manda Pit", .landmark, 250, 33.00305, 130.45039),
        // Decision 997: Nagasaki Prefecture's, from here on.
        // Node 5336401732.
        Spot("jp68", "眼鏡橋", "Megane Bridge", .landmark, 300, 32.74729, 129.87999),
        // Way 484294967, the Dutch trading post's site.
        Spot("jp69", "出島", "Dejima", .museum, 350, 32.74365, 129.87275),
        // Node 4813297521.
        Spot("jp70", "新地中華街", "Shinchi Chinatown", .town, 300, 32.74213, 129.87446),
        // Way 243003159.
        Spot("jp71", "大浦天主堂", "Oura Church", .temple, 350, 32.73413, 129.87012),
        // Way 552140518.
        Spot("jp72", "哥拉巴園", "Glover Garden", .landmark, 350, 32.73328, 129.86924),
        // Way 718120975.
        Spot("jp73", "長崎原爆資料館", "Nagasaki Atomic Bomb Museum", .museum, 300, 32.77270, 129.86449),
        // Node 1859550205.
        Spot("jp74", "長崎平和公園", "Nagasaki Peace Park", .landmark, 300, 32.77297, 129.86261),
        // Node 4641487651, the peak.
        Spot("jp75", "稻佐山", "Mount Inasa", .mountain, 350, 32.75343, 129.84934),
        // Way 716597818.
        Spot("jp76", "崇福寺", "Sofukuji Temple", .temple, 250, 32.74257, 129.88349),
        // Way 544258615.
        Spot("jp77", "長崎諏訪神社", "Nagasaki Suwa Shrine", .temple, 250, 32.75416, 129.88172),
        // Way 191502696, the island.
        Spot("jp78", "軍艦島", "Gunkanjima", .landmark, 350, 32.62763, 129.73812),
        // Way 552135649.
        Spot("jp79", "豪斯登堡", "Huis Ten Bosch", .landmark, 350, 33.08737, 129.78905),
        // Node 3023900936, where the islands' boats leave.
        Spot("jp80", "九十九島", "Kujukushima Islands", .coast, 300, 33.16245, 129.67894),
        // Node 1791894729.
        Spot("jp81", "西海橋", "Saikai Bridge", .landmark, 250, 33.04913, 129.75952),
        // Way 476451777, the spa's information office.
        Spot("jp82", "雲仙溫泉", "Unzen Onsen", .hotSpring, 350, 32.73849, 130.26163),
        // Node 1331880180.
        Spot("jp83", "小濱溫泉", "Obama Onsen", .hotSpring, 250, 32.72969, 130.20693),
        // Way 477197128, the keep.
        Spot("jp84", "島原城", "Shimabara Castle", .landmark, 300, 32.78926, 130.36720),
        // Way 476222575, the ropeway's lookout under Mount Fugen.
        Spot("jp85", "仁田峠", "Nita Pass", .mountain, 250, 32.75047, 130.28552),
        // Way 586353581.
        Spot("jp86", "平戶城", "Hirado Castle", .landmark, 250, 33.36855, 129.55754),
        // Way 787827963.
        Spot("jp87", "平戶沙勿略紀念教會", "Hirado Xavier Memorial Church", .temple, 250, 33.36957, 129.54955),
        // Node 1423820502.
        Spot("jp88", "長崎企鵝水族館", "Nagasaki Penguin Aquarium", .museum, 250, 32.75818, 129.94676),
        // Decision 1070 (KAGOSHIMA-PACK): Kagoshima Prefecture's mainland
        // sights, after Nagasaki's so the sights before them keep their
        // numbers. All <= 350 stars so Japan's alerted sights stay three.
        // Node 1280125814, the volcano.
        Spot("jp89", "櫻島", "Sakurajima", .mountain, 350, 31.58057, 130.65798),
        // Way 683084837.
        Spot("jp90", "仙巖園", "Sengan-en", .landmark, 350, 31.61816, 130.57911),
        // Node 589671404.
        Spot("jp91", "城山展望台", "Shiroyama Observatory", .landmark, 300, 31.59626, 130.55009),
        // Node 270007340, Tenmonkan-dori at the shopping arcade.
        Spot("jp92", "天文館", "Tenmonkan", .town, 300, 31.59076, 130.55533),
        // Way 117143629.
        Spot("jp93", "維新故鄉館", "Museum of the Meiji Restoration", .museum, 250, 31.58458, 130.54782),
        // Way 196458884.
        Spot("jp94", "鹿兒島水族館", "Kagoshima City Aquarium", .museum, 300, 31.59594, 130.56438),
        // Way 810023057, Tsurumaru Castle Goromon gate.
        Spot("jp95", "鶴丸城跡", "Kagoshima Castle Ruins", .landmark, 250, 31.59830, 130.55568),
        // Way 1044426803, Saraku sand bath hall.
        Spot("jp96", "指宿砂浴", "Ibusuki Sand Bath", .hotSpring, 350, 31.22982, 130.65188),
        // Way 1388000553, lakeside park on the shore of Lake Ikeda.
        Spot("jp97", "池田湖", "Lake Ikeda", .mountain, 300, 31.24665, 130.54596),
        // Node 8050918563, the peak.
        Spot("jp98", "開聞岳", "Mount Kaimon", .mountain, 350, 31.17996, 130.52844),
        // Node 6372364103, the southernmost JR station.
        Spot("jp99", "西大山站", "Nishi-Oyama Station", .landmark, 250, 31.19030, 130.57646),
        // Node 1068357078.
        Spot("jp100", "長崎鼻", "Cape Nagasakibana", .coast, 250, 31.15577, 130.58666),
        // Way 1412118015.
        Spot("jp101", "霧島神宮", "Kirishima Shrine", .temple, 350, 31.85885, 130.87132),
        // Node 7041296603, Maruo Onsen.
        Spot("jp102", "霧島溫泉", "Kirishima Onsen", .hotSpring, 300, 31.89354, 130.82761),
        // Node 1423924901, Crane Park Izumi.
        Spot("jp103", "出水鶴博物館", "Izumi Crane Museum", .museum, 250, 32.09821, 130.34346),
        // Way 503050025.
        Spot("jp104", "知覽特攻平和會館", "Chiran Peace Museum", .museum, 300, 31.36358, 130.43439),
        // Node 5061555446.
        Spot("jp105", "知覽武家屋敷", "Chiran Samurai Residences", .town, 300, 31.37966, 130.44812),
        // Node 928680931, Cape Sata observatory.
        Spot("jp106", "佐多岬", "Cape Sata", .coast, 300, 30.99704, 130.65911),
        // Way 624265029, Sogi Falls Park.
        Spot("jp107", "曾木瀑布", "Sogi Falls", .mountain, 250, 32.01238, 130.57427),
        // Node 4822775593, viewpoint.
        Spot("jp108", "雄川瀑布", "Ogawa Falls", .mountain, 250, 31.20006, 130.82510),
        // Decision 1115 (YAMAGUCHI-PACK): Yamaguchi Prefecture's sights,
        // after Kagoshima's so the sights before them keep their numbers.
        // All <= 350 stars so Japan's alerted sights stay three.
        // Way 1116301427, the bridge.
        Spot("jp109", "關門橋", "Kanmon Bridge", .landmark, 300, 33.96167, 130.95880),
        // Way 556811656, the shrine's grounds.
        Spot("jp110", "赤間神宮", "Akama Shrine", .temple, 300, 33.95970, 130.94869),
        // Way 221599486.
        Spot("jp111", "唐戶市場", "Karato Market", .town, 300, 33.95662, 130.94582),
        // Way 550189992.
        Spot("jp112", "海峽夢塔", "Kaikyo Yume Tower", .landmark, 250, 33.94980, 130.92974),
        // Way 221599485.
        Spot("jp113", "海響館", "Kaikyokan Aquarium", .museum, 250, 33.95443, 130.94243),
        // Relation 8444040, the islet.
        Spot("jp114", "巖流島", "Ganryujima", .coast, 250, 33.93335, 130.92980),
        // Relation 11257081, the park on the summit.
        Spot("jp115", "火之山公園", "Mount Hinoyama Park", .mountain, 250, 33.97303, 130.96002),
        // Way 1556044332, the bridge.
        Spot("jp116", "角島大橋", "Tsunoshima Bridge", .coast, 350, 34.35133, 130.88903),
        // Way 687937931.
        Spot("jp117", "元乃隅神社", "Motonosumi Shrine", .temple, 300, 34.42008, 131.06317),
        // Node 1350895116, the main entrance.
        Spot("jp118", "秋芳洞", "Akiyoshido Cave", .mountain, 350, 34.22806, 131.30341),
        // Way 1103057593, the grassland.
        Spot("jp119", "秋吉台", "Akiyoshidai Plateau", .mountain, 300, 34.25272, 131.30965),
        // Node 3018655868.
        Spot("jp120", "瑠璃光寺五重塔", "Rurikoji Five-storied Pagoda", .temple, 300, 34.19018, 131.47292),
        // Node 11221615751.
        Spot("jp121", "湯田溫泉", "Yuda Onsen", .hotSpring, 250, 34.16495, 131.45723),
        // Node 11630385962.
        Spot("jp122", "萩城跡", "Hagi Castle Ruins", .landmark, 300, 34.41752, 131.38378),
        // Way 555592247.
        Spot("jp123", "松下村塾", "Shoka Sonjuku", .museum, 250, 34.41214, 131.41734),
        // Way 114057844, Kikuya-yokocho.
        Spot("jp124", "萩城下町", "Hagi Castle Town", .town, 300, 34.41080, 131.39299),
        // Way 936543803.
        Spot("jp125", "防府天滿宮", "Hofu Tenmangu", .temple, 250, 34.06310, 131.57428),
        // Way 34582350, the bridge.
        Spot("jp126", "錦帶橋", "Kintai Bridge", .landmark, 350, 34.16717, 132.17908),
        // Node 1423656100.
        Spot("jp127", "岩國城", "Iwakuni Castle", .landmark, 250, 34.17525, 132.17427),
        // Way 1431643583, Onto, the town's bath.
        Spot("jp128", "長門湯本溫泉", "Nagato-Yumoto Onsen", .hotSpring, 250, 34.32884, 131.17197),
        // Decision 1128 (OITA-MIYAZAKI-PACK): Oita Prefecture's and Miyazaki
        // Prefecture's sights, after Yamaguchi's so the sights before them
        // keep their numbers. All <= 350 stars so Japan's alerted sights
        // stay three.
        // Way 1359597112, the Hells of Beppu tour (Kannawa).
        Spot("jp129", "別府地獄巡禮", "Hells of Beppu", .hotSpring, 350, 33.31575, 131.46986),
        // Way 162781794, Kinrinko Lake in Yufuin.
        Spot("jp130", "由布院溫泉金鱗湖", "Yufuin Onsen and Lake Kinrin", .hotSpring, 350, 33.26675, 131.36903),
        // Node 9359546305, by the upper shrine.
        Spot("jp131", "宇佐神宮", "Usa Jingu", .temple, 300, 33.52618, 131.37530),
        // Way 753075842, the Stone Buddhas' park.
        Spot("jp132", "臼杵石佛", "Usuki Stone Buddhas", .temple, 250, 33.09069, 131.76390),
        // Node 5603129029.
        Spot("jp133", "九重夢大吊橋", "Kokonoe Yume Suspension Bridge", .mountain, 300, 33.17418, 131.22707),
        // Node 6363970565, Ao-no-Domon in the Yabakei gorge.
        Spot("jp134", "耶馬溪青之洞門", "Yabakei and Ao-no-Domon", .mountain, 250, 33.49933, 131.17260),
        // Node 745200320, the falls.
        Spot("jp135", "原尻瀑布", "Harajiri Falls", .mountain, 250, 32.96438, 131.45117),
        // No OpenStreetMap object; the street's middle from the research
        // file (OITA-MIYAZAKI-LINES §9-1).
        Spot("jp136", "豐後高田昭和之町", "Bungotakada Showa Town", .town, 250, 33.55789, 131.43860),
        // Node 2460191723.
        Spot("jp137", "岡城跡", "Oka Castle Ruins", .landmark, 250, 32.96920, 131.40782),
        // Node 7041677485.
        Spot("jp138", "高崎山自然動物園", "Takasakiyama Monkey Park", .mountain, 300, 33.25826, 131.53279),
        // Node 4563512590, the viewpoint over the Manai Falls.
        Spot("jp139", "高千穗峽", "Takachiho Gorge", .mountain, 350, 32.70179, 131.30094),
        // Node 5087204138, the west shrine.
        Spot("jp140", "天岩戶神社", "Amanoiwato Shrine", .temple, 250, 32.73450, 131.35069),
        // Way 486892124.
        Spot("jp141", "青島神社", "Aoshima Shrine", .coast, 350, 31.80441, 131.47527),
        // Way 1312406391.
        Spot("jp142", "鵜戶神宮", "Udo Jingu", .temple, 300, 31.64953, 131.46633),
        // Way 1416305326.
        Spot("jp143", "日南太陽花園", "Sun Messe Nichinan", .coast, 250, 31.66281, 131.46065),
        // Way 644311594, the castle town.
        Spot("jp144", "飫肥城下町", "Obi Castle Town", .town, 300, 31.62604, 131.35347),
        // Node 6337163474, the cape.
        Spot("jp145", "都井岬", "Cape Toi", .coast, 250, 31.36701, 131.34177),
        // Node 14278620701, the plateau's footbath and shop.
        Spot("jp146", "蝦野高原", "Ebino Plateau", .mountain, 250, 31.94583, 130.84282),
        // Way 472070461, the first group of mounds.
        Spot("jp147", "西都原古墳群", "Saitobaru Burial Mounds", .museum, 250, 32.11382, 131.39407),
        // Way 287809086, the main building of 1932.
        Spot("jp148", "宮崎縣廳", "Miyazaki Prefectural Office", .landmark, 250, 31.91106, 131.42385),
    ]

    /// Decision 2304: Kansai's sights, each at an element of the
    /// OpenStreetMap extract of December 2026 (ODbL 1.0; a way or relation
    /// at the middle of its bounds). The ratings leave a new game's 16 km
    /// map at most three sights of 400, which ask for a line
    /// (``MapAlerts/alertedSightStars``). New ones go at the end.
    public static let kansaiSpots: [Spot] = [
        // Osaka Prefecture's 20.
        // Way 34619038, the keep.
        Spot("ks01", "大阪城", "Osaka Castle", .landmark, 400, 34.68737, 135.52585),
        // Way 254319878.
        Spot("ks02", "通天閣", "Tsutenkaku Tower", .landmark, 350, 34.65254, 135.50631),
        // Node 4029007869.
        Spot("ks03", "道頓堀", "Dotonbori", .nightMarket, 400, 34.66903, 135.50157),
        // Node 4161997589, the market.
        Spot("ks04", "黑門市場", "Kuromon Market", .nightMarket, 300, 34.66533, 135.50698),
        // Way 410957183, its longest stretch.
        Spot("ks05", "心齋橋筋商店街", "Shinsaibashi-suji Shopping Street", .town, 300, 34.67335, 135.50136),
        // Relation 6994284.
        Spot("ks06", "海遊館", "Osaka Aquarium Kaiyukan", .museum, 350, 34.65488, 135.42892),
        // Way 382746499, the Ferris wheel by the harbour.
        Spot("ks07", "天保山", "Tempozan", .harbour, 250, 34.65620, 135.43097),
        // Relation 3389505.
        Spot("ks08", "梅田藍天大廈", "Umeda Sky Building", .landmark, 350, 34.70530, 135.49014),
        // Way 579077537, the temple's grounds.
        Spot("ks09", "四天王寺", "Shitennoji Temple", .temple, 300, 34.65463, 135.51640),
        // Way 186423245, the shrine's grounds.
        Spot("ks10", "住吉大社", "Sumiyoshi Taisha", .temple, 350, 34.61271, 135.49300),
        // Way 363304259.
        Spot("ks11", "大阪天滿宮", "Osaka Temmangu Shrine", .temple, 300, 34.69615, 135.51278),
        // Way 231449189.
        Spot("ks12", "國立國際美術館", "The National Museum of Art, Osaka", .museum, 250, 34.69169, 135.49209),
        // Node 4920617728.
        Spot("ks13", "大阪歷史博物館", "Osaka Museum of History", .museum, 250, 34.68262, 135.52081),
        // Way 173693696.
        Spot("ks14", "大阪市立美術館", "Osaka City Museum of Fine Arts", .museum, 250, 34.65009, 135.51049),
        // Way 1368703227, the Tower of the Sun.
        Spot("ks15", "萬博紀念公園・太陽之塔", "Expo'70 Commemorative Park", .landmark, 350, 34.80952, 135.53240),
        // Node 962963605, the falls.
        Spot("ks16", "箕面瀑布", "Minoh Falls", .mountain, 300, 34.85389, 135.47197),
        // Way 30908252, the burial mound.
        Spot("ks17", "大仙陵古墳", "Nintoku-tenno-ryo Kofun", .landmark, 350, 34.56342, 135.48678),
        // Way 573872905, the keep.
        Spot("ks18", "岸和田城", "Kishiwada Castle", .landmark, 250, 34.45879, 135.37077),
        // Way 54037338.
        Spot("ks19", "中之島公園", "Nakanoshima Park", .town, 250, 34.69242, 135.50777),
        // Way 641161666, the temple's grounds.
        Spot("ks20", "勝尾寺", "Katsuoji Temple", .temple, 300, 34.86559, 135.49248),
        // Kyoto Prefecture's 22.
        // Way 336641107, the temple's grounds.
        Spot("ks21", "清水寺", "Kiyomizu-dera Temple", .temple, 400, 34.99442, 135.78448),
        // Way 899425893, the main hall; the grounds (way 96291583) climb the mountain behind it.
        Spot("ks22", "伏見稻荷大社", "Fushimi Inari Taisha", .temple, 400, 34.96717, 135.77335),
        // Node 6199656003, the Golden Pavilion.
        Spot("ks23", "金閣寺", "Kinkaku-ji", .temple, 400, 35.03952, 135.72845),
        // Way 87960601, the Silver Pavilion.
        Spot("ks24", "銀閣寺", "Ginkaku-ji", .temple, 350, 35.02654, 135.79804),
        // Way 519319727, the bridge.
        Spot("ks25", "嵐山・渡月橋", "Togetsu-kyo Bridge", .mountain, 350, 35.01287, 135.67776),
        // Way 409723494, the temple's grounds.
        Spot("ks26", "天龍寺", "Tenryu-ji", .temple, 350, 35.01617, 135.67462),
        // Way 57111281, the grounds.
        Spot("ks27", "二條城", "Nijo-jo Castle", .landmark, 350, 35.01396, 135.74851),
        // Way 554879249, the grounds.
        Spot("ks28", "京都御所", "Kyoto Imperial Palace", .landmark, 300, 35.02526, 135.76235),
        // Way 328903218, the shrine's grounds.
        Spot("ks29", "八坂神社", "Yasaka Shrine", .temple, 350, 35.00349, 135.77839),
        // Way 27908626, the street south of Shijo.
        Spot("ks30", "祇園花見小路", "Hanamikoji Street", .town, 350, 35.00268, 135.77485),
        // Way 772134672, the arcade.
        Spot("ks31", "錦市場", "Nishiki Market", .nightMarket, 350, 35.00503, 135.76471),
        // Relation 5333011.
        Spot("ks32", "京都塔", "Kyoto Tower", .landmark, 300, 34.98756, 135.75933),
        // Way 290375264.
        Spot("ks33", "京都鐵道博物館", "Kyoto Railway Museum", .museum, 350, 34.98649, 135.74271),
        // Way 100296031, the Phoenix Hall.
        Spot("ks34", "平等院", "Byodoin Temple", .temple, 400, 34.88929, 135.80760),
        // Way 31842037.
        Spot("ks35", "三十三間堂", "Sanjusangen-do", .temple, 350, 34.98799, 135.77178),
        // Way 359896810, the temple's grounds.
        Spot("ks36", "東寺", "To-ji Temple", .temple, 350, 34.98119, 135.74771),
        // Way 352013907, the temple's grounds.
        Spot("ks37", "南禪寺", "Nanzen-ji", .temple, 300, 35.01162, 135.79268),
        // Way 356686305, its middle stretch.
        Spot("ks38", "哲學之道", "Philosopher's Path", .town, 300, 35.02559, 135.79572),
        // Way 98106488, the shrine's grounds.
        Spot("ks39", "下鴨神社", "Shimogamo Shrine", .temple, 300, 35.03697, 135.77273),
        // Way 98103477, the temple's grounds.
        Spot("ks40", "龍安寺", "Ryoan-ji Temple", .temple, 350, 35.03349, 135.71806),
        // Way 343853160.
        Spot("ks41", "貴船神社", "Kifune Shrine", .temple, 300, 35.12181, 135.76300),
        // Way 472691724, the sandbar.
        Spot("ks42", "天橋立", "Amanohashidate", .coast, 400, 35.56799, 135.19288),
        // Hyogo Prefecture's 12.
        // Way 99457921.
        Spot("ks43", "神戶港塔", "Kobe Port Tower", .landmark, 400, 34.68263, 135.18672),
        // Way 529083594.
        Spot("ks44", "美利堅公園", "Meriken Park", .harbour, 300, 34.68324, 135.18833),
        // Way 283443790.
        Spot("ks45", "南京町", "Nankinmachi", .nightMarket, 350, 34.68799, 135.18808),
        // Node 4409743589.
        Spot("ks46", "北野異人館街", "Kitano-cho Historic District", .town, 350, 34.70126, 135.18973),
        // Way 677780046, the shrine's grounds.
        Spot("ks47", "生田神社", "Ikuta Shrine", .temple, 300, 34.69477, 135.19049),
        // Way 262667576, the Kin-no-Yu bath house in the town.
        Spot("ks48", "有馬溫泉", "Arima Onsen", .hotSpring, 400, 34.79679, 135.24794),
        // Node 1513935256, the summit.
        Spot("ks49", "六甲山", "Mt. Rokko", .mountain, 350, 34.77799, 135.26374),
        // Node 4826443727, the lookout.
        Spot("ks50", "摩耶山掬星台", "Mt. Maya Kikuseidai", .mountain, 300, 34.73395, 135.20670),
        // Way 400448368, the bridge.
        Spot("ks51", "明石海峽大橋", "Akashi Kaikyo Bridge", .landmark, 350, 34.61685, 135.02106),
        // Node 2078509079.
        Spot("ks52", "舞子海上步道", "Maiko Marine Promenade", .coast, 250, 34.63114, 135.03303),
        // Way 320467169.
        Spot("ks53", "須磨海濱公園", "Suma Seaside Park", .coast, 250, 34.64390, 135.12746),
        // Way 182492589.
        Spot("ks54", "兵庫縣立美術館", "Hyogo Prefectural Museum of Art", .museum, 250, 34.69923, 135.21815),
        // Nara Prefecture's 9.
        // Way 43558119, the Great Buddha Hall.
        Spot("ks55", "東大寺", "Todai-ji Temple", .temple, 400, 34.68899, 135.83987),
        // Way 1123268906, the Middle Gate at the main shrine.
        Spot("ks56", "春日大社", "Kasugataisha Shrine", .temple, 350, 34.68149, 135.84847),
        // Way 454304197, the lawn at Ukigumo; the park (way 456314269) reaches far into the hills.
        Spot("ks57", "奈良公園", "Nara Park", .town, 350, 34.68390, 135.84140),
        // Way 1134439456, the temple's grounds.
        Spot("ks58", "興福寺", "Kohfukuji", .temple, 350, 34.68318, 135.83190),
        // Way 43549741, the temple's grounds.
        Spot("ks59", "法隆寺", "Horyu-ji", .temple, 400, 34.61398, 135.73598),
        // Way 208682432, the temple's grounds.
        Spot("ks60", "藥師寺", "Yakushiji Temple", .temple, 300, 34.66873, 135.78452),
        // Node 5654119556.
        Spot("ks61", "平城宮跡", "Nara Palace Site Historical Park", .landmark, 300, 34.69059, 135.79585),
        // Way 179810887, the Zao Hall of Kinpusen-ji.
        Spot("ks62", "吉野山", "Mt. Yoshino", .mountain, 350, 34.36838, 135.85885),
        // Way 1455208274.
        Spot("ks63", "石舞台古墳", "Ishibutai Kofun", .landmark, 250, 34.46685, 135.82614),
        // Shiga Prefecture's 6.
        // Way 405835515, the Konpon Chudo hall.
        Spot("ks64", "比叡山延曆寺", "Enryakuji Temple", .temple, 350, 35.07044, 135.84094),
        // Way 363244224, the keep.
        Spot("ks65", "彥根城", "Hikone Castle", .landmark, 400, 35.27648, 136.25192),
        // Way 1460649870, the temple's grounds.
        Spot("ks66", "石山寺", "Ishiyamadera Temple", .temple, 300, 34.96041, 135.90549),
        // Way 120574059, Hakuun Bridge over the moat.
        Spot("ks67", "近江八幡・八幡堀", "Hachimanbori Moat", .town, 300, 35.13982, 136.09060),
        // Node 297870907, the glass house on the square.
        Spot("ks68", "長濱黑壁廣場", "Kurokabe Square", .town, 300, 35.38068, 136.26708),
        // Way 585711663, the park among the inns.
        Spot("ks69", "雄琴溫泉", "Ogoto Onsen", .hotSpring, 250, 35.08899, 135.89366),
        // Wakayama Prefecture's 6.
        // Way 1363855538, the temple's grounds.
        Spot("ks70", "高野山金剛峯寺", "Kongobuji Temple", .temple, 400, 34.21398, 135.58365),
        // Way 382680050, the mausoleum.
        Spot("ks71", "高野山奧之院", "Okunoin", .temple, 350, 34.22335, 135.60573),
        // Node 402167963.
        Spot("ks72", "和歌山城", "Wakayama Castle", .landmark, 350, 34.22765, 135.17151),
        // Way 718344919, the temple's grounds.
        Spot("ks73", "紀三井寺", "Kimiidera Temple", .temple, 300, 34.18487, 135.18973),
        // Way 1053833785.
        Spot("ks74", "淡嶋神社", "Awashima Shrine", .temple, 250, 34.27370, 135.06669),
        // Node 4459340589, Furo Bridge on the bay.
        Spot("ks75", "和歌浦", "Wakanoura", .coast, 250, 34.18677, 135.17273),
    ]

    /// Decision 894: every country's table, Taiwan's first.
    public static let byCountry: [[Spot]] = [spots, hongKongSpots, finlandSpots, japanSpots]

    /// Every country's sights, in ``byCountry``'s order.
    public static let allSpots: [Spot] = byCountry.flatMap { $0 }

    /// The sights outside Taiwan.
    static let overseasSpots: [Spot] = byCountry.dropFirst().flatMap { $0 }

    /// The spots that lie inside a world of `bounds` laid over the Earth as
    /// `frame` says, as attractions numbered from 1 in the catalog's order
    /// (``byCountry``). Empty away from them all.
    public static func attractions(in frame: RealWorldFrame, bounds: WorldBounds, only ids: Set<String>? = nil) -> [Attraction] {
        var found: [Attraction] = []
        for spot in allSpots where ids?.contains(spot.id) ?? true {
            let position = frame.worldPosition(latitude: spot.latitude, longitude: spot.longitude)
            guard position.x >= 0, position.y >= 0, position.x < Double(bounds.width), position.y < Double(bounds.height) else { continue }
            found.append(Attraction(
                id: AttractionID(rawValue: found.count + 1), name: spot.name, englishName: spot.englishName,
                point: PlanPoint(x: Int64(position.x.rounded()), y: Int64(position.y.rounded())), kind: spot.kind, baseStars: spot.stars
            ))
        }
        return found
    }

    /// Decision 2065: the English names sights had in saves made before
    /// they were renamed, and their ids here: a save keeps its sights'
    /// names and no key to this table.
    static let formerNames = ["Hong Kong Disneyland": "hk03"]

    /// Decision 880: `world` with the sights of its map, when it is a free
    /// game on a real-world map outside Taiwan whose catalog has sights
    /// the world lacks: as ``AirportCatalog/withAirports(_:)`` gives an
    /// older save its airports. Decision 894: a world with none gets them
    /// all; one with some (a Hong Kong save holding only the Tian Tan
    /// Buddha) keeps its own, shops and counts and all, and gets the
    /// missing ones after them (``GameWorld/addAttractions(_:)``), told
    /// apart by their English names (decision 2065: a sight renamed since,
    /// ``formerNames``, takes its new names first). Taiwan's maps, the scenarios and a
    /// demo with tourism turned off on Taiwan's ground are returned as
    /// they are.
    public static func withSights(_ world: GameWorld) -> GameWorld {
        guard world.scenario == nil, let frame = RealWorldFrame(world: world) else { return world }
        let sights = attractions(in: frame, bounds: world.bounds, only: Set(overseasSpots.map(\.id)))
        guard !sights.isEmpty else { return world }
        var world = world
        guard let held = world.tourism?.attractions else {
            world.setTourism(sights)
            return world
        }
        for (former, id) in formerNames where held.contains(where: { $0.englishName == former }) {
            guard let spot = overseasSpots.first(where: { $0.id == id }) else { continue }
            world.renameAttraction(former, name: spot.name, englishName: spot.englishName)
        }
        let names = Set((world.tourism?.attractions ?? held).map(\.englishName))
        world.addAttractions(sights.filter { !names.contains($0.englishName) })
        return world
    }
}
