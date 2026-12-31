import Foundation
import GameCore

/// Decision 1087 (`REF-GARAGE-DIORAMA`): trilingual knowledge cards for
/// trains showcased in the 3D garage, covering flagship rolling stock across
/// Taiwan, Japan, Hong Kong and Finland with friendly, plain-spoken railway
/// stories, signature routes and key facts.
public enum GarageTrainStories {
    /// A trilingual text bundle (English, Traditional Chinese, Japanese).
    public struct Trilingual: Equatable, Sendable {
        public let english: String
        public let chinese: String
        public let japanese: String

        public init(_ english: String, _ chinese: String, _ japanese: String) {
            self.english = english
            self.chinese = chinese
            self.japanese = japanese
        }

        public func text(in language: DisplayLanguage) -> String {
            switch language {
            case .english: english
            case .traditionalChinese: chinese
            case .japanese: japanese
            }
        }
    }

    /// One train's garage knowledge card.
    public struct Story: Equatable, Sendable {
        public let key: String
        public let tagline: Trilingual
        public let summary: Trilingual
        public let route: Trilingual
        public let era: Trilingual
        public let highlights: [Trilingual]

        public init(
            key: String,
            tagline: Trilingual,
            summary: Trilingual,
            route: Trilingual,
            era: Trilingual,
            highlights: [Trilingual]
        ) {
            self.key = key
            self.tagline = tagline
            self.summary = summary
            self.route = route
            self.era = era
            self.highlights = highlights
        }
    }

    /// Dedicated stories for flagship rolling stock across Taiwan, Japan,
    /// Hong Kong and Finland.
    public static let curated: [String: Story] = Dictionary(uniqueKeysWithValues: storiesList.map { ($0.key, $0) })

    /// Returns a trilingual story card for `key`: the train's dedicated story
    /// when curated, or a friendly region/category card so every train in the
    /// garage has a complete card.
    public static func story(for key: String) -> Story {
        if let exact = curated[key] { return exact }
        guard let entry = Map3DShowcase.entry(key) else { return fallbackStory(key: key, category: .other) }
        return fallbackStory(key: key, category: entry.category)
    }

    /// Formats a train's track gauge in all three languages.
    public static func gaugeLabel(for key: String, in language: DisplayLanguage) -> String {
        let gauge = Map3DShowcase.entry(key)?.gauge ?? 1.067
        if abs(gauge - 0.762) < 0.01 {
            return Trilingual("762 mm forest gauge", "762 mm 森林窄軌", "762 mm 森林狭軌").text(in: language)
        }
        if abs(gauge - 1.067) < 0.01 {
            return Trilingual("1,067 mm narrow gauge", "1,067 mm 窄軌", "1,067 mm 狭軌").text(in: language)
        }
        // Decision 1726: the Keio Line's 1,372 mm (Scotch) gauge.
        if abs(gauge - 1.372) < 0.01 {
            return Trilingual("1,372 mm Scotch gauge", "1,372 mm 蘇格蘭軌距", "1,372 mm 馬車軌間").text(in: language)
        }
        // Decision 1783: Hong Kong MTR's 1,432 mm gauge (urban, Airport Express, Tung Chung & Disneyland Resort lines).
        if abs(gauge - 1.432) < 0.002 {
            return Trilingual("1,432 mm MTR gauge", "1,432 mm 港鐵軌距", "1,432 mm MTR軌間").text(in: language)
        }
        if abs(gauge - 1.524) < 0.02 {
            return Trilingual("1,524 mm broad gauge", "1,524 mm 芬蘭寬軌", "1,524 mm 広軌").text(in: language)
        }
        return Trilingual("1,435 mm standard gauge", "1,435 mm 標準軌", "1,435 mm 標準軌").text(in: language)
    }

    // MARK: - Curated stories

    private static let storiesList: [Story] = [
        // MARK: Taiwan Railway & Sightseeing
        Story(
            key: "emu3000",
            tagline: Trilingual("Silent Mobility Flagship", "靜謐移動的新世代主力", "静謐な移動を体現する主力特急"),
            summary: Trilingual(
                "Designed with Hitachi around a calm monochrome aesthetic, EMU3000 became Taiwan Railway's flagship intercity express and won Good Design Best 100. Its 12-car sets bring generous capacity and the first dedicated business class, Tengyun Cabin.",
                "由日立團隊以「靜謐移動」為題打造，拿下日本 Good Design Best 100。12 輛大編組扛起台鐵環島城際主力，也首創專屬商務車廂「騰雲座艙」，坐起來安靜又平穩。",
                "日立製作所と「静謐な移動」をテーマに開発され、グッドデザイン・ベスト100を受賞。12両編成で台湾鉄路の主力特急を担い、初のビジネスクラス「騰雲座艙」を備えます。"
            ),
            route: Trilingual("Round-Island Main Lines", "西部・東部・南迴環島幹線", "台湾環島幹線（西部・東部・南迴線）"),
            era: Trilingual("2021–Present", "2021 年登場・現役主力", "2021年〜現役主力"),
            highlights: [
                Trilingual("12-car non-tilting EMU built for smooth acceleration and quiet rides", "12 輛編組無傾斜機構，靠新線標準與平穩行車取勝", "12両固定編成で静粛性と高い輸送力を両立"),
                Trilingual("Sister cars were converted into the Hai-Feng and Shan-Lan sightseeing trains", "同系列車體改造成海風號與山嵐號觀光列車", "同系列から観光列車「海風号」「山嵐号」も誕生")
            ]
        ),
        Story(
            key: "taroko",
            tagline: Trilingual("Taiwan's First Tilting Express", "台灣首款傾斜式特急", "台湾初の振り子式特急"),
            summary: Trilingual(
                "Sharing its lineage with JR Kyushu's 885 series, the TEMU1000 Taroko tilts up to 5 degrees into curves so it can glide along Taiwan's winding eastern corridor far faster than conventional expresses.",
                "血統源自 JR 九州 885 系，是台鐵第一款傾斜式列車。過彎時車身最多傾斜 5 度，能比一般列車更快切過東部山海彎道，流線白底烤漆在陽光下特別亮眼。",
                "JR九州885系をルーツに持つ台湾初の振り子式列車。カーブで最大5度車体を傾け、曲線の多い東部幹線を軽快に駆け抜けます。"
            ),
            route: Trilingual("Shulin – Hualien (Eastern Corridor)", "樹林 — 花蓮（東部幹線）", "樹林〜花蓮（東部幹線）"),
            era: Trilingual("2007–Present", "2007 年登場・稀有限定班次", "2007年〜現役"),
            highlights: [
                Trilingual("All-reserved 8-car set with crisp white-and-orange styling", "全車對號 8 輛編組，全車烤漆配色辨識度極高", "全車指定席の8両編成、白基調の流線型デザイン"),
                Trilingual("Named by public vote after the dramatic marble gorge of Taroko", "列車名稱由公開徵名選出，致敬太魯閣峽谷", "公募で名付けられた花蓮・太魯閣渓谷にちなむ愛称")
            ]
        ),
        Story(
            key: "puyuma",
            tagline: Trilingual("Crimson Streak of the East Coast", "奔馳東岸的紅黑閃電", "東海岸を駆ける紅白の俊足"),
            summary: Trilingual(
                "Named after the Puyuma word for unity, TEMU2000 uses pneumatic air-spring tilting—similar in spirit to the Shinkansen N700—to trim hours off journeys between Taipei and Taitung.",
                "名字取自卑南族語「團結」。採用與新幹線同原理的空氣彈簧車體傾斜系統，兼顧過彎速度與機構可靠度，鮮明紅黑車頭是花東線最經典的風景。",
                "プユマ語で「団結」を意味する第2世代の傾斜式特急。空気ばねによる車体傾斜を採用し、台北と台東をぐっと近づけました。"
            ),
            route: Trilingual("Taipei – Hualien – Taitung", "臺北 — 花蓮 — 臺東（東部幹線）", "台北〜花蓮〜台東（東部幹線）"),
            era: Trilingual("2013–Present", "2013 年登場・東部要角", "2013年〜現役"),
            highlights: [
                Trilingual("Air-spring tilting leans 1–2° smoothly through mountain curves", "空氣彈簧微傾 1–2 度，結構簡潔且乘坐平順", "空気ばね傾斜で1〜2度滑らかにカーブを通過"),
                Trilingual("Bold crimson nose mask makes it instantly recognizable from afar", "流線紅黑塗裝在海岸與縱谷間一眼就能認出", "鮮やかな赤と黒の先頭マスクが遠目にも映える")
            ]
        ),
        Story(
            key: "emu900",
            tagline: Trilingual("The Smiling Commuter", "最美微笑區間車", "笑顔のヘッドライトが光る通勤電車"),
            summary: Trilingual(
                "Styled by Hyundai Rotem with French design studio MBD, EMU900 greets platforms with a curved smiling headlight and emerald waist stripe, carrying up to 1,800 commuters in bright 10-car sets.",
                "以「微笑頭燈」與亮綠腰帶驚豔全台的十輛編組通勤電聯車，內部配有明亮採光、孕婦優先座與直立式自行車架，把日常通勤變得很舒服。",
                "微笑むようなヘッドライトと鮮やかな緑帯が特徴の10両通勤電車。明るい車内に縦置き自転車ラックや優先席を備え、毎日の移動を快適にします。"
            ),
            route: Trilingual("Island-wide Local & Fast Local", "全台主要都會區間車・區間快車", "台湾各地の区間車・区間快車"),
            era: Trilingual("2021–Present", "2021 年登場・現役通勤主力", "2021年〜現役主力"),
            highlights: [
                Trilingual("Longest commuter formation on Taiwan Railway at 10 cars", "台鐵編組最長的 10 輛通勤車，滿載近 1,800 人", "台湾鉄路最長の10両通勤編成で大容量輸送を実現"),
                Trilingual("Built-in upright bicycle racks for effortless rail-and-ride trips", "車廂內建直立式單車架，說走就走的兩鐵旅行超方便", "車内に縦置きサイクルラックを常設")
            ]
        ),
        Story(
            key: "emu800",
            tagline: Trilingual("The Everyday Golden-Blue Commuter", "陪伴日常的微笑號", "街と街を結ぶ定番の通勤電車"),
            summary: Trilingual(
                "With its sweeping yellow-and-blue nose livery and streamlined cab, EMU800 brought 130 km/h express-grade speed to local services and became the beloved face of Taiwan's commuter rail.",
                "藍黃相間的微笑弧線車頭，把區間車帶入時速 130 公里世代。從早班通勤到假日出遊，是最常在各大車站遇見的熟悉夥伴。",
                "青と黄色の弧を描く流線型マスクで親しまれる8両通勤電車。最高130 km/hの俊足で都市圏から地方まで幅広く活躍します。"
            ),
            route: Trilingual("Western & Yilan Local Corridors", "西部縱貫線・宜蘭線區間車", "西部幹線・宜蘭線"),
            era: Trilingual("2014–Present", "2014 年登場・現役主力", "2014年〜現役"),
            highlights: [
                Trilingual("8-car stainless-steel formation with 130 km/h top speed", "8 輛不鏽鋼車體，最高營運時速達 130 公里", "8両ステンレス車体で最高速度130 km/h"),
                Trilingual("Pioneered spacious multi-purpose bicycle areas in end cars", "首尾車廂規劃寬敞自行車與無障礙空間", "先頭車にゆとりある自転車・多目的スペースを配置")
            ]
        ),
        Story(
            key: "pushPull",
            tagline: Trilingual("Classic Push-Pull Express Reborn", "世代接棒的推拉式自強號", "新世代機関車が牽くプッシュプル特急"),
            summary: Trilingual(
                "One locomotive pushing at the rear and another pulling up front—Taiwan's iconic Push-Pull Tze-Chiang now pairs its long passenger rakes with crisp new E500 electric locomotives.",
                "前後各一輛電力機車一推一拉的經典編組，陪伴台灣跨過三十年長途歲月；如今換上全新日製 E500 電力機車牽引，讓老牌自強號繼續神采奕奕奔馳。",
                "前後の電気機関車で客車を挟むプッシュプル特急。最新鋭のE500形電気機関車へバトンを繋ぎ、長距離幹線を走り続けます。"
            ),
            route: Trilingual("Keelung / Qidu – Chaozhou Western Main Line", "七堵 — 潮州（西部長途縱貫線）", "七堵〜潮州（西部幹線長距離）"),
            era: Trilingual("1996–Present (E500 Upgrade 2024)", "1996 年起服役・2024 年 E500 接棒", "1996年〜（2024年E500投入）"),
            highlights: [
                Trilingual("12 to 14 cars long, offering generous seating on trunk routes", "12 至 14 輛長編組，西部長途運能十足", "12〜14両の長大編成で幹線需要を支える"),
                Trilingual("Upgraded E500 locomotives deliver smoother traction and reliability", "東芝製 E500 新機車頭動力更穩、外型俐落", "東芝製E500形により牽引力と信頼性を大幅強化")
            ]
        ),
        Story(
            key: "dieselRailcar",
            tagline: Trilingual("Branch-Line Explorer", "走進山城與老街的支線精靈", "ローカル支線を巡る軽快ディーゼルカー"),
            summary: Trilingual(
                "Built to roam non-electrified branch lines like Pingxi, Neiwan and Jiji, the compact stainless-steel DR1000 diesel railcar threads right through Shifen Old Street and lush mountain valleys.",
                "專為非電化支線打造的輕巧不鏽鋼柴油客車，無論是平溪線十分老街的火車門前過，還是集集、內灣山谷，都能聽見它輕快的引擎聲。",
                "平渓線や集集線、内湾線などの非電化支線で活躍するステンレス気動車。十分老街の軒先をかすめる光景でおなじみです。"
            ),
            route: Trilingual("Pingxi, Neiwan & Jiji Branch Lines", "平溪線・內灣線・集集線", "平渓線・内湾線・集集線"),
            era: Trilingual("1998–Present", "1998 年登場・支線主角", "1998年〜現役"),
            highlights: [
                Trilingual("Self-powered diesel unit that needs no overhead catenary", "自帶柴油動力，輕鬆深入沒有電車線的秘境支線", "架線不要のディーゼル動力で山間支線を自在に走行"),
                Trilingual("Short 2–3 car consists match intimate rural station platforms", "2 到 3 節短編組，剛好停靠在懷舊小站月台", "2〜3両のコンパクト編成がローカル駅にぴったり")
            ]
        ),
        Story(
            key: "dieselExpress",
            tagline: Trilingual("Last Diesel Express of the East", "花東線上的不鏽鋼柴聯老將", "架線の下も駆ける孤高のディーゼル特急"),
            summary: Trilingual(
                "With its fluted stainless body and twin diesel roar, DR3100 is the final generation of diesel-multiple-unit Tze-Chiang expresses still running regular service along Taiwan's eastern line.",
                "波浪不鏽鋼車身配上渾厚柴油引擎聲，是台鐵目前僅存仍在定期營運的柴聯自強號，每一次在北迴與花東線現身都像活生生的鐵道史。",
                "コルゲート入りのステンレス車体と力強いエンジン音が魅力のDR3100形。定期運用に残る最後のディーゼル自強号です。"
            ),
            route: Trilingual("Shulin – Hualien", "樹林 — 花蓮（東部幹線）", "樹林〜花蓮"),
            era: Trilingual("1998–Present", "1998 年登場・稀有老將", "1998年〜現役"),
            highlights: [
                Trilingual("First Taiwanese diesel express delivered with automatic doors", "台鐵首批出廠就配備自動門的柴油城際列車", "自動ドアを標準装備した初のディーゼル特急"),
                Trilingual("Flexible 3-car modules can couple into 6- or 9-car expresses", "每組 3 輛可彈性重聯成 6 或 9 輛行駛", "3両ユニットを連結して最大9両まで柔軟に編成")
            ]
        ),
        Story(
            key: "BLUE",
            tagline: Trilingual("Breezy Vintage Pacific Cruiser", "吹著海風的骨董藍皮解憂號", "潮風を浴びて走るレトロ客車「藍皮解憂号」"),
            summary: Trilingual(
                "Opening windows, vintage ceiling fans and dark-blue steel coaches—the Blue Train preserves 1960s slow-rail charm as it traces the South-Link coast between Fangliao and Taitung.",
                "可以手動推開的車窗、喀啦喀啦轉的復古吊扇與綠皮座椅，藍皮解憂號把 1960 年代的慢車時光原封不動留了下來，沿著南迴微笑曲線吹海風最療癒。",
                "手で開けられる窓とレトロな天井扇風機、青い鋼製客車が1960年代の旅情をそのまま伝える観光列車。南迴線の海辺をのんびり走ります。"
            ),
            route: Trilingual("Fangliao – Taitung (South-Link Line)", "枋寮 — 臺東（南迴線）", "枋寮〜台東（南迴線）"),
            era: Trilingual("1960s Coaches · Revived 2021", "1960 年代車廂・2021 年復出", "1960年代製・2021年観光復活"),
            highlights: [
                Trilingual("Operable windows let sea breeze and rail rhythm fill the cabin", "全台唯一可開窗賞太平洋海景的動態骨董客車", "窓を開けて太平洋の潮風とジョイント音を満喫"),
                Trilingual("Crosses both the Taiwan Strait and Pacific sides in one journey", "一趟收盡台灣海峽與太平洋雙海景", "台湾海峡と太平洋、二つの海を一度に望む路線")
            ]
        ),
        Story(
            key: "HAIFENG",
            tagline: Trilingual("Coastal Dessert Panorama Train", "太平洋畔的甜點觀光列車", "海辺を走るスイーツ展望列車「海風号」"),
            summary: Trilingual(
                "Dressed in turquoise and coastal blue, Hai-Feng pairs panoramic sea-facing seats with artisanal Taiwanese desserts along breezy northern and coastal tracks.",
                "湛藍與翠綠車身呼應近海浪花，全景大窗搭上面海座位與在地烘焙甜點，是台鐵把海岸風景與下午茶揉在一起的夢幻觀光列車。",
                "エメラルドと海の青をまとった台湾初のスイーツ観光列車。パノラマ大窓と海向きシートで地元パティスリーの逸品を楽しめます。"
            ),
            route: Trilingual("Northern & Coastal Sightseeing Routes", "海岸・宜蘭觀光專線", "北部・東海岸観光ルート"),
            era: Trilingual("2024–Present", "2024 年登場・季節觀光列車", "2024年〜運行中"),
            highlights: [
                Trilingual("4-car panoramic formation converted from modern EMU stock", "由新世代電聯車改造的四輛全景大窗編組", "最新鋭電車をベースにした4両パノラマ編成"),
                Trilingual("Sister train to the emerald-gold Shan-Lan valley cruiser", "與奔馳花東縱谷的「山嵐號」為姊妹車", "花東縦谷を走る「山嵐号」の姉妹列車")
            ]
        ),
        Story(
            key: "SHANLAN",
            tagline: Trilingual("Rift Valley Rice-Field Cruiser", "穿梭花東縱谷的稻浪列車", "花東縦谷の稲穂を映す「山嵐号」"),
            summary: Trilingual(
                "Painted in warm yellow-green to echo East Rift Valley rice terraces, Shan-Lan glides between Hualien and Chishang with expansive windows framing mountain mist and golden fields.",
                "黃綠色塗裝就像花東縱谷隨風起伏的稻浪，大面積景觀窗把中央山脈山嵐與池上田野一次框進車廂裡。",
                "黄金色の稲穂を思わせる黄緑色の車体で花蓮〜池上を結ぶ観光列車。大きな窓いっぱいに山霧と田園風景が広がります。"
            ),
            route: Trilingual("Hualien – Chishang (East Rift Valley)", "花蓮 — 池上（花東縱谷線）", "花蓮〜池上（花東縦谷）"),
            era: Trilingual("2024–Present", "2024 年登場・縱谷觀光列車", "2024年〜運行中"),
            highlights: [
                Trilingual("Panoramic seating angled toward valley rice paddies and peaks", "全景大窗與溫潤內裝專為欣賞縱谷山景設計", "縦谷の山並みと水田を一望できるパノラマ座席"),
                Trilingual("4-car fixed set sharing its sleek platform with Hai-Feng", "與海風號同為四輛固定觀光編組", "海風号と同じ4両固定の観光専用編成")
            ]
        ),
        Story(
            key: "MINGRI",
            tagline: Trilingual("Five-Star Rail Cruising Flagship", "黑橘美學的五星觀光列車", "黒と橙が映える五つ星クルーズトレイン"),
            summary: Trilingual(
                "Finished in striking matte black and sunset orange with warm cypress-toned interiors, Ming-Ri and its dining sister Ming-Ri Kitchen turn round-island rail travel into a five-sense culinary voyage.",
                "沉穩霧黑配上台鐵經典暖橘，車內融入溫潤檜木質感並結合「鳴日廚房」在地料理，是台灣頂級鐵道旅行的門面代表。",
                "マットブラックと夕陽のオレンジが印象的な高級観光列車。ヒノキ調の車内と「鳴日キッチン」の美食で台湾一周の旅を彩ります。"
            ),
            route: Trilingual("Curated Round-Island Voyages", "環島・東岸・西岸精選套裝行程", "台湾一周・東西海岸クルーズ"),
            era: Trilingual("2020–Present", "2020 年登場・頂級觀光旗艦", "2020年〜運行中"),
            highlights: [
                Trilingual("Award-winning black-and-orange livery inspired by Taiwan's sunsets", "黑橘美學塗裝榮獲多項國際設計大獎", "国際デザイン賞に輝く黒とオレンジの洗練された意匠"),
                Trilingual("Dedicated lounge and dining cars showcase regional produce", "配置景觀客廳與餐車，把台灣食材端上移動餐桌", "ラウンジカーと食堂車で台湾各地の旬の味覚を提供")
            ]
        ),
        Story(
            key: "SUMMER",
            tagline: Trilingual("Queen of Steam in the Rift Valley", "花東縱谷的仲夏蒸機女王", "真夏の縦谷に汽笛が響くSL「仲夏宝島号」"),
            summary: Trilingual(
                "Every summer, steam locomotive CT273—affectionately nicknamed the Queen of Steam—hauls vintage coaches through the East Rift Valley with billowing white steam and resonant whistles.",
                "每年夏天限定登場的蒸汽專列！由「蒸機女王」CT273 牽引復古客車，在花東縱谷噴出白色蒸氣並拉響渾厚汽笛，是鐵道迷年度必追盛事。",
                "毎夏限定で運行されるSL列車。「SLの女王」CT273形が客車を牽引し、白煙と汽笛とともに花東縦谷を駆け抜けます。"
            ),
            route: Trilingual("Yuli – Taitung (Seasonal Steam Special)", "玉里 — 臺東（夏季限定專列）", "玉里〜台東（夏季限定）"),
            era: Trilingual("1943 Locomotive · Annual Summer Special", "1943 年名機・年度夏季限定", "1943年製機関車・夏季特別運行"),
            highlights: [
                Trilingual("Sister-train heritage tied to JR Hokkaido's SL Fuyu-no-Shitsugen", "源自與日本 JR 北海道「冬季濕原號」締結姊妹車紀念", "JR北海道「SL冬の湿原号」との姉妹列車提携がきっかけ"),
                Trilingual("Only a handful of departures run each summer", "每年僅開行數趟次，每班皆是一票難求", "毎年数本のみ運行されるプレミアム蒸気列車")
            ]
        ),
        Story(
            key: "ALISHAN",
            tagline: Trilingual("762 mm Cloud-Forest Climber", "穿梭雲海與神木的森林小火車", "雲海とヒノキの森を登る762 mm森林鉄道"),
            summary: Trilingual(
                "Climbing from Chiayi's warm plains to over 2,200 metres via spirals and switchbacks, the scarlet Alishan Forest Railway diesel train is one of the world's great mountain narrow-gauge railways.",
                "從嘉義平原一路藉著獨立山螺旋與之字形折返爬上海拔兩千多公尺，鮮紅車頭拉著客車穿梭在檜木林與雲海之間，是世界級的高山森林鐵道。",
                "嘉義の平野からループ線とスイッチバックで標高2,200 m超へ登る赤い森林列車。世界有数の山岳狭軌鉄道として知られます。"
            ),
            route: Trilingual("Chiayi – Fenqihu – Alishan", "嘉義 — 奮起湖 — 阿里山", "嘉義〜奮起湖〜阿里山"),
            era: Trilingual("1912 Line · Modern DL Fleet", "1912 年通車・現役登山列車", "1912年開通・現役山岳列車"),
            highlights: [
                Trilingual("Runs on 762 mm narrow gauge built for tight mountain curves", "採用 762 mm 森林窄軌，靈活貼合陡峭山壁彎道", "急曲線に対応するため762 mm軌間を採用"),
                Trilingual("Uses spiral loops and Z-shaped switchbacks to conquer steep grades", "以獨立山螺旋與之字形折返克服劇烈海拔落差", "ループ線とスイッチバックで急勾配を克服")
            ]
        ),
        Story(
            key: Map3DAlishanEvi.key,
            tagline: Trilingual("The Forest Railway's New Mountain Train", "阿里山林鐵的新一代登山列車", "阿里山森林鉄道の新しい登山列車"),
            summary: Trilingual(
                "A red diesel locomotive and five new coaches with large windows, the last with a cab of its own, so the train can be pushed up the mountain and pulled back down.",
                "紅色柴油機車搭配五節大車窗新客車，最後一節設有駕駛室，上山可由機車在後推進，下山再由機車在前牽引。",
                "赤いディーゼル機関車と大きな窓の新しい客車5両。最後尾の客車に運転室があり、登りは機関車が後ろから押し、下りは先頭で引きます。"
            ),
            route: Trilingual("Chiayi – Fenqihu – Alishan", "嘉義 — 奮起湖 — 阿里山", "嘉義〜奮起湖〜阿里山"),
            era: Trilingual("New Mountain Fleet", "新一代登山車隊", "新世代の登山車両"),
            highlights: [
                Trilingual("Runs on the forest railway's 762 mm narrow gauge", "行駛 762 mm 森林窄軌", "森林鉄道の762 mm軌間を走行"),
                Trilingual("White lamps lead and red lamps follow whichever end is ahead", "不論哪一端在前，前端亮白燈、尾端亮紅燈", "どちらが先頭でも、前は白、後ろは赤の灯火")
            ]
        ),
        // MARK: Taiwan High-Speed & Metro
        Story(
            key: "highSpeed",
            tagline: Trilingual("Taiwan's 300 km/h Orange-Striped Spine", "串起西部一日生活圈的橘黑閃電", "台湾西部を時速300 kmで結ぶ大動脈"),
            summary: Trilingual(
                "Derived from Japan's Shinkansen 700 series and tailored for Taiwan's tunnels and subtropical climate, the 12-car THSR 700T connects Taipei and Kaohsiung in around 90 minutes.",
                "結合新幹線 700 系技術並針對台灣氣候與隧道條件量身打造，白底橘黑腰帶的 12 輛編組以時速 300 公里把台北到高雄拉近到一個半小時。",
                "日本の700系新幹線技術をベースに台湾向けに最適化された12両編成。最高300 km/hで台北〜高雄を約90分で結びます。"
            ),
            route: Trilingual("Nangang – Zuoying (Taiwan High Speed Rail)", "南港 — 左營（台灣高鐵）", "南港〜左営（台湾高速鉄道）"),
            era: Trilingual("2007–Present", "2007 年通車・現役主力", "2007年〜現役主力"),
            highlights: [
                Trilingual("300 km/h cruising speed across viaducts and mountain tunnels", "營運時速 300 公里，穩定穿越高架橋與山岳隧道", "高架橋とトンネルを最高300 km/hで駆け抜ける"),
                Trilingual("First overseas export of Japanese Shinkansen rolling stock", "日本新幹線系統首度完整輸出海外的代表作", "日本の新幹線車両として初の海外輸出モデル")
            ]
        ),
        Story(
            key: "metroC341",
            tagline: Trilingual("Taipei's High-Capacity Stainless Workhorse", "台北捷運高運量經典主力", "台北MRTを支える高輸送力ステンレス車両"),
            summary: Trilingual(
                "Part of Taipei Metro's iconic 6-car heavy-rail fleet, C341 pairs clean stainless bodywork with wide automatic doors to move hundreds of thousands of riders smoothly every day.",
                "台北捷運高運量路網的重要成員，俐落不鏽鋼車體搭配寬敞車門與明亮車室，每天穩定疏運板南與淡水信義線龐大通勤人潮。",
                "台北MRTの基幹路線を支える6両編成のステンレス車両。広いドアと明るい車内で毎日の大輸送を軽快にこなします。"
            ),
            route: Trilingual("Taipei Metro Heavy-Rail Lines", "台北捷運高運量路線", "台北MRT高輸送路線"),
            era: Trilingual("2003–Present", "2003 年登場・現役", "2003年〜現役"),
            highlights: [
                Trilingual("6-car 1,435 mm standard-gauge formation with crisp blue band", "6 輛標準軌編組，車側經典藍帶辨識度極高", "1,435 mm標準軌の6両編成、象徴的なブルーライン"),
                Trilingual("Smooth regenerative braking built for dense urban stop spacing", "專為密集都會站距調校的平穩加減速性能", "高頻度運転に適した滑らかな加減速と回生ブレーキ")
            ]
        ),
        // MARK: Japan
        Story(
            key: Map3DN700S.key,
            tagline: Trilingual("Supreme Next-Generation Shinkansen", "次世代「Supreme」最高規新幹線", "次世代の頂点を極める「N700S」"),
            summary: Trilingual(
                "The 'S' stands for Supreme: N700S introduces a sculpted dual-wing nose that slices tunnel boom, active suspension for serene comfort, and onboard lithium-ion batteries for self-propelled safety.",
                "字尾 S 代表 Supreme！雙翼雕琢鼻頭大幅降低隧道微氣壓波，搭配主動式懸吊與車載鋰電池，是當今日本新幹線的科技標竿。",
                "「Supreme（最高）」の名を冠する最新鋭新幹線。デュアルスプリームウィング形先頭形状とバッテリー自走機能を備えた次世代の象徴です。"
            ),
            route: Trilingual("Tokaido & Sanyo Shinkansen", "東海道・山陽新幹線", "東海道・山陽新幹線"),
            era: Trilingual("2020–Present", "2020 年登場・最新旗艦", "2020年〜最新主力"),
            highlights: [
                Trilingual("Dual Supreme Wing nose cuts drag and tunnel noise", "雙翼流線鼻頭兼顧低風阻與靜音效果", "デュアルスプリームウィング形状で空気抵抗と騒音を低減"),
                Trilingual("Modular underfloor layout adapts cleanly from 6 to 16 cars", "模組化床下配置可彈性縮放 6 至 16 輛編組", "床下機器の小型化で6〜16両まで柔軟な編成が可能")
            ]
        ),
        Story(
            key: Map3DN700SKamome.key,
            tagline: Trilingual("Crimson-Accented West Kyushu Seagull", "躍動西九州的紅白海鷗號", "西九州を駆ける紅白の「かもめ」"),
            summary: Trilingual(
                "Styled by Eiji Mitooka in crisp white and JR Kyushu red, the 6-car N700S Kamome links Takeo-Onsen and Nagasaki with warm Japanese wood interiors and playful calligraphy.",
                "由水戶岡銳治操刀設計，純白車身搭上 JR 九州招牌赤紅與書法字體「かもめ」，6 輛精巧編組串起武雄溫泉與長崎港灣。",
                "水戸岡鋭治氏のデザインによる6両編成の西九州新幹線。白とJR九州レッドに力強い毛筆の「かもめ」が映えます。"
            ),
            route: Trilingual("Takeo-Onsen – Nagasaki (Nishi-Kyushu Shinkansen)", "武雄溫泉 — 長崎（西九州新幹線）", "武雄温泉〜長崎（西九州新幹線）"),
            era: Trilingual("2022–Present", "2022 年開業・西九州招牌", "2022年〜運行中"),
            highlights: [
                Trilingual("6-car N700S variant tailored for Nagasaki's scenic curves", "6 輛短編組 N700S，專為西九州山海線調校", "西九州の地形に合わせた6両編成のN700S"),
                Trilingual("Warm timber-trimmed seats give a boutique hotel feel", "車內運用溫潤木質元素，洋溢九州觀光美學", "温かみのある木材を活かした和モダンな客室")
            ]
        ),
        Story(
            key: Map3DKyushu800.key,
            tagline: Trilingual("Crafted Red-and-Gold Kyushu Tsubame", "融合傳統工藝的九州燕子號", "和の伝統工芸が息づく九州新幹線800系"),
            summary: Trilingual(
                "Built specifically for the steep grades of Kyushu, the 800 series pairs a poised white-and-red silhouette with cherrywood seats, woven Rush-grass blinds and gold-leaf accents inside.",
                "專為九州陡坡打造的 6 輛全動力新幹線，外觀俐落白底配赤紅線條，車內更融入櫻花木座椅與金箔工藝，像移動中的九州美術館。",
                "九州の急勾配に挑む全車電動車の6両編成。白と赤の端正な外観に、桜材の座席や金箔装飾など和の美意識を詰め込みました。"
            ),
            route: Trilingual("Hakata – Kagoshima-Chuo (Kyushu Shinkansen)", "博多 — 鹿兒島中央（九州新幹線）", "博多〜鹿児島中央（九州新幹線）"),
            era: Trilingual("2004–Present", "2004 年登場・九州經典", "2004年〜現役"),
            highlights: [
                Trilingual("All-motored 6-car set handles 35‰ mountain gradients with ease", "6 輛全動力編組，輕鬆征服九州 35‰ 陡坡", "全車電動車（6M）構成で35‰の急勾配を軽快に登坂"),
                Trilingual("Interiors feature Japanese wood, Nishijin textiles and gold leaf", "車室結合木工、西陣織與金箔等傳統工藝細節", "西陣織や桜材、金箔を取り入れた唯一無二の客室")
            ]
        ),
        Story(
            key: Map3DKyushu885.key,
            tagline: Trilingual("White Sonic & Taroko's Elder Cousin", "白色音速號・太魯閣號的血緣前輩", "白いソニック・台湾タロコ号のルーツ"),
            summary: Trilingual(
                "Sleek pearl-white bodywork, leather seats and pendulum tilting make JR Kyushu's 885 series an icon of Japanese express design—and the direct inspiration behind Taiwan's TEMU1000 Taroko.",
                "珍珠白流線車體與傾斜機構造就九州最美特急「白海鷗／白色音速號」，同時也是台灣太魯閣號的直系血緣前輩。",
                "真珠のような白い流線型ボディと振り子機構を持つJR九州の名車。台湾鉄路TEMU1000形「太魯閣号」の設計ベースでもあります。"
            ),
            route: Trilingual("Hakata – Oita (Sonic Express)", "博多 — 大分（音速號特急）", "博多〜大分（特急ソニック）"),
            era: Trilingual("2000–Present", "2000 年登場・設計獎名車", "2000年〜現役"),
            highlights: [
                Trilingual("Blue Ribbon Award winner known for its gallery-like cabin", "榮獲鐵道友之會藍絲帶獎，車內如藝廊般雅致", "鉄道友の会ブルーリボン賞受賞の洗練されたデザイン"),
                Trilingual("Shares its tilting architecture with Taiwan's Taroko Express", "傾斜車體技術直接啟發台灣 TEMU1000 太魯閣號", "車体傾斜技術が台湾の太魯閣号へ受け継がれた")
            ]
        ),
        Story(
            key: Map3DKyushu783.key,
            tagline: Trilingual("Hyper Saloon with Panoramic Cab & Four-Colour Blocks", "全景展望車頭與四色彩塊・九州交流特急", "前面展望と4色ブロックのハイパーサルーン"),
            summary: Trilingual(
                "JR Kyushu's first in-house AC limited express introduced wrap-around panoramic cab windows and a single centre passenger door dividing each car into A and B saloons, refreshed in brushed silver with crisp black, blue, red and green blocks.",
                "JR 九州首代自社設計交流特急電車，首創大傾角三片曲面全景展望車頭與每節正中央單開客門分隔 A、B 兩室；不鏽鋼銀車身配俐落黑藍紅綠四色方塊，奔馳日豐本線等九州特急路線。",
                "JR九州初の自社設計交流特急電車。大面積の前面展望窓と車両中央の1か所ドアによるA・B室分離が特徴で、ステンレス銀の車体に黒・青・赤・緑の4色ブロックを配した更新色で日豊本線などを走ります。"
            ),
            route: Trilingual("Oita – Miyazaki Airport (Nippo Main Line)", "大分 — 宮崎機場（日豐本線）", "大分〜宮崎空港（日豊本線）"),
            era: Trilingual("1988–Present", "1988 年登場・九州首代自社特急", "1988年〜現役"),
            highlights: [
                Trilingual("Wrap-around three-pane panoramic cab with upper lamp clusters and lower round fog lights", "三片曲面環景展望前擋風玻璃，搭配上排矩形主燈與下排雙圓霧燈", "3枚構成の前面展望ガラスと角型ヘッドライト・丸型フォグランプ"),
                Trilingual("Single centre door per side splits each coach into A and B saloons on the 4-car 20 kV AC set", "每節車正中央單開客門將車廂分切為 A、B 兩室，4 輛編成於 2 號車配置 20 kV 交流集電弓", "車両中央の片開きドアでA室・B室を分け、2号車に交流20 kVパンタグラフを搭載する4両編成")
            ]
        ),
        Story(
            key: Map3DKyushuKawasemiYamasemi.key,
            tagline: Trilingual("Indigo & Pine-Green Sightseeing Duo", "靛藍與墨綠雙色觀光特急", "藍と深緑が映える2両の観光特急"),
            summary: Trilingual(
                "Converted from two KiHa 47 diesel railcars by designer Eiji Mitooka, Kawasemi (Car 1, royal indigo) and Yamasemi (Car 2, pine green) celebrate Kyushu's riverside kingfishers with gold crests and warm cedar interiors.",
                "由水戶岡銳治操刀將兩輛キハ47 柴油客車改造而成：1 號車「翡翠」披上深邃靛藍、2 號車「山翡翠」換上松林墨綠，頂端金色雙鳥冠飾與木質內裝洋溢九州山溪風情。",
                "水戸岡鋭治氏がキハ47形2両を改装したD&S列車。1号車「かわせみ」の深い藍色と2号車「やませみ」の松林の深緑、屋根の金色エンブレムと木目調の客室が九州の渓谷に映えます。"
            ),
            route: Trilingual("Kumamoto – Miyaji (Hohi Main Line)", "熊本 — 阿蘇 — 宮地（豐肥本線）", "熊本〜阿蘇〜宮地（豊肥本線）"),
            era: Trilingual("2017–Present", "2017 年登場・九州觀光列車", "2017年〜運行中"),
            highlights: [
                Trilingual("Two contrasting KiHa 47 liveries coupled back to back: indigo Kawasemi and green Yamasemi", "藍綠雙色キハ47 背靠背固定兩輛編成，一眼辨認 1、2 號車", "藍の1号車と深緑の2号車が背中合わせに組まれた2両固定編成"),
                Trilingual("Self-powered diesel cars cruise non-electrified mountain gradients to Aso and Miyaji", "柴油動力直登阿蘇外輪山，穿梭立野折返線與非電化區間", "非電化区間と立野スイッチバックを駆け抜けるディーゼル観光特急")
            ]
        ),
        Story(
            key: Map3DKeikyuNew1000.key,
            tagline: Trilingual("Tokyo Bay's Scarlet Airport Flyer", "奔馳東京灣的赤紅京急電車", "羽田と都心を結ぶ赤い快特・京急新1000形"),
            summary: Trilingual(
                "Dressed in Keikyu's unmistakable scarlet with white window bands, the New 1000 series rockets between Haneda Airport, Yokohama and central Tokyo at up to 120 km/h on standard gauge.",
                "鮮明京急紅搭白色窗帶，是羽田機場往返橫濱與東京市區最熱血的通勤快車，標準軌 120 公里疾走配上俐落加減速深受鐵道迷喜愛。",
                "鮮やかな赤い車体に白い窓回りが映える京急の主力車両。標準軌ならではの120 km/h快特運転で羽田空港と都心を結びます。"
            ),
            route: Trilingual("Haneda Airport – Shinagawa – Yokohama", "羽田機場 — 品川 — 橫濱（京急線）", "羽田空港〜品川〜横浜（京急本線・空港線）"),
            era: Trilingual("2002–Present", "2002 年登場・京急主力", "2002年〜現役主力"),
            highlights: [
                Trilingual("Standard-gauge 1,435 mm commuter flying at 120 km/h", "1,435 mm 標準軌快特運轉，最高時速 120 公里", "1,435 mm標準軌を最高120 km/hで疾走"),
                Trilingual("Signature red-and-white livery evolved across aluminium and steel batches", "歷經鋁合金與不鏽鋼多世代演化，紅白魅力不減", "アルミ車からステンレス車まで進化を続ける名シリーズ")
            ]
        ),
        Story(
            key: Map3DKeihan3000.key,
            tagline: Trilingual("Blue-and-White Comfort Saloon with Twin Premium Cars", "藍白流線車頭與雙特等車・京阪城際特急", "紺と白のコンフォート・サルーンと2両のプレミアムカー"),
            summary: Trilingual(
                "Introduced for the Nakanoshima Line and Kyoto–Osaka limited expresses, Keihan's second-generation 3000 series pairs an arched blue crown and slanted amber crescent lamps with a post-2025 8-car consist featuring twin full-blue, gold-door Premium Cars in cars 5 and 6.",
                "為中之島線通車與京阪間特急打造的 2 代 3000 系「Comfort Saloon」，以深藍弧頂帽簷、三連橫列圓頭燈與半月琥珀燈條為招牌；2025 年改組後於 5、6 號車連結兩輛全藍金門 Premium Car，奔馳中之島線與京阪本線。",
                "中之島線開業と京阪間特急向けに誕生した2代目3000系「コンフォート・サルーン」。紺の曲線ルーフと三連前照灯・半月状の標識灯を備え、2025年秋以降は5・6号車に全紺・金色扉のプレミアムカー2両を連結した8両編成で走ります。"
            ),
            route: Trilingual("Nakanoshima / Yodoyabashi – Demachiyanagi (Keihan Lines)", "中之島／淀屋橋 — 出町柳（京阪中之島線・本線）", "中之島・淀屋橋〜出町柳（京阪中之島線・本線・鴨東線）"),
            era: Trilingual("2008–Present (2025 Twin Premium Car)", "2008 年登場・2025 年雙特等車編成", "2008年〜現役（2025年プレミアムカー2両化）"),
            highlights: [
                Trilingual("Dynamic Slash Moon front with three horizontal headlamps and twin slanted amber strips", "經典半月弧形琥珀燈槽搭配三顆橫排圓頭燈與大曲面轉角前擋風玻璃", "3連丸型ヘッドライトと斜め半月状のアンバー標識灯が際立つ先頭デザイン"),
                Trilingual("Cars 5 and 6 couple door-to-door as full-blue Premium Cars framed in gold on the 150 m standard-gauge set", "150 公尺標準軌 8 輛編成於 5、6 號車門對門對稱配置全藍金框特等車，1、4、8 號車配單臂集電弓", "全長150 mの標準軌8両編成で5・6号車に金色扉のプレミアムカーを向かい合わせ連結、1・4・8号車にシングルアームパンタを搭載")
            ]
        ),
        Story(
            key: Map3DKeihan13000.key,
            tagline: Trilingual("Green-and-White Standard-Gauge Commuter Workhorse", "濃綠黃綠腰帶微笑車頭・京阪主力通勤電車", "濃緑と白に若草帯が映える京阪の主力通勤車"),
            summary: Trilingual(
                "Wearing Keihan's signature deep-green upper body, lime waist stripe and ivory lower flank, the 13000 series (20-bandai) anchors everyday local, semi-express and express services across the Keihan Main, Oto and Nakanoshima Lines in crisp 7-car sets.",
                "身披濃綠、黃綠細腰帶與象牙白三段標準塗裝，13000 系（20 番台）以圓潤 U 形黑色微笑面罩、上燈箱雙 LED 頭燈與每側三扉雙開門成為京阪本線、鴨東線與中之島線日行百餘班的現役主力通勤車。",
                "濃緑と白のツートンに鮮やかな若草色の帯を巻いた京阪13000系（20番台）。U字形の黒マスクと上部2灯ヘッドライト、片側3扉の7両編成で京阪本線・鴨東線・中之島線の普通から急行まで幅広く活躍します。"
            ),
            route: Trilingual("Yodoyabashi / Nakanoshima – Demachiyanagi (Keihan Lines)", "淀屋橋／中之島 — 出町柳（京阪本線・中之島線）", "淀屋橋・中之島〜出町柳（京阪本線・鴨東線・中之島線）"),
            era: Trilingual("2012–Present (20-Bandai 7-Car Set)", "2012 年登場・20 番台 7 輛編成", "2012年〜現役（20番台7両編成）"),
            highlights: [
                Trilingual("Smiling U-shaped black nose mask with twin upper LED headlamps and amber-red half-moon marker strips", "圓弧 U 形微笑黑面罩、上燈箱雙圓頭燈與斜弧半月標識燈，與 3000／8000 系同場一眼分明", "U字形の黒マスクと上部2連LED前照灯・半月状の標識灯が際立つ先頭デザイン"),
                Trilingual("131.3 m 7-car 3M4T standard-gauge consist with crossed-arm PT-4805-A pantographs on cars 1, 4 and 7", "131.3 公尺標準軌 7 輛 3M4T 編成，1、4、7 號車配備下枠交差式集電弓與流線車頂空調罩", "全長131.3 mの標準軌7両3M4T編成、1・4・7号車に下枠交差式パンタグラフを搭載")
            ]
        ),
        Story(
            key: Map3DNankai12000.key,
            tagline: Trilingual("South Wave Reserved-Seat Coastal Express", "深海藍橘波浪線・大阪灣岸指定席特急", "深海ブルーとオレンジの波が駆ける大阪湾岸の指定席特急"),
            summary: Trilingual(
                "Sporting brushed stainless bodywork swept by deep-blue and orange South Wave bands, Nankai's 12000 series operates four-car reserved-seat express consists along Osaka Bay between Namba and Wakayamashi, with distinct car 1 and car 4 cab layouts engineered to couple seamlessly with the 8300 series.",
                "不鏽鋼銀色車身劃過深海藍與橘金交織的 South Wave 波浪線條，南海 12000 系以 4 輛指定席固定編成奔馳於難波與和歌山市間的大阪灣岸；1 號車與 4 號車擁有各自獨立的窗門配置，難波端更與 8300 系連結面高度精準對齊。",
                "ステンレス車体に青とオレンジのサウスウェーブ帯をまとった南海12000系。難波〜和歌山市間の大阪湾岸を走る4両固定の指定席特急で、1号車と4号車で異なる窓・扉配置を持ち、難波側先頭車は8300系と連結面高さを揃えた設計です。"
            ),
            route: Trilingual("Namba – Izumisano – Wakayamashi (Nankai Main Line)", "難波 — 泉佐野 — 和歌山市（南海本線）", "難波〜泉佐野〜和歌山市（南海本線）"),
            era: Trilingual("2011–Present (4-Car Express Set)", "2011 年登場・4 輛指定席特急編成", "2011年〜現役（4両指定席特急編成）"),
            highlights: [
                Trilingual("Two distinct cab cars: car 1 (6 wide + 1 narrow windows) and car 4 (7 wide + 1 narrow) with coupler height matched to the 8300 series", "兩端採獨立先頭車造型：1 號車 6 寬 1 窄窗、4 號車 7 寬 1 窄窗，連結器與車頂線條與 8300 系精準齊平", "1号車（6+1窓）と4号車（7+1窓）の異なる先頭車形状を忠実再現、連結器高さも8300系と一致"),
                Trilingual("82.86 m 1,067 mm narrow-gauge consist with twin upper headlamps, amber-red trapezoidal cheek lamps and inner-end single-arm pantographs", "82.86 公尺 1,067 mm 窄軌 4 輛編成，配備貫通門上雙圓頭燈、梯形琥珀紅複合燈與兩端內側單臂集電弓", "全長82.86 mの1,067 mm狭軌4両編成、貫通扉上の2灯前照灯・台形標識灯と両端内側のシングルアームパンタを搭載")
            ]
        ),
        // MARK: Hong Kong
        Story(
            key: Map3DMTRAirportLine.expressKey,
            tagline: Trilingual("24-Minute Harbour-to-Runway Express", "24 分鐘直達維港與機場的快綫", "香港島と国際空港を24分で結ぶエアポート・エクスプレス"),
            summary: Trilingual(
                "Sleek silver-and-teal coaches whisk travellers from Hong Kong International Airport across Tsing Ma Bridge straight into Central in just 24 minutes, with plush forward seating and baggage racks.",
                "流線銀灰配青綠塗裝，從香港國際機場疾馳跨過青馬大橋，只要 24 分鐘就能直達中環，寬敞絨布座椅與行李架讓旅程從落地就很從容。",
                "シルバーとティールグリーンの流線型車両で、香港国際空港から青馬大橋を渡り中環までわずか24分で直結します。"
            ),
            route: Trilingual("Hong Kong – Kowloon – Airport – AsiaWorld-Expo", "香港 — 九龍 — 機場 — 博覽館", "香港〜九龍〜空港〜博覧館"),
            era: Trilingual("1998–Present", "1998 年通車・機場門面", "1998年〜現役"),
            highlights: [
                Trilingual("135 km/h express service crossing the iconic Tsing Ma Bridge", "最高時速 135 公里，窗外可飽覽青馬大橋海景", "最高135 km/hで壮大な青馬大橋を横断"),
                Trilingual("Dedicated in-town check-in baggage car built into the consist", "編組內含市區預辦登機專屬行李車廂", "インタウンチェックイン対応の専用手荷物車を連結")
            ]
        ),
        Story(
            key: Map3DMTREastRailLine.key,
            tagline: Trilingual("Century-Old Corridor Now Crossing Victoria Harbour", "百年東鐵跨海直抵港島", "百年の歴史を持ちビクトリア湾を越える東鉄線"),
            summary: Trilingual(
                "Tracing Hong Kong's oldest railway from the northern border to Admiralty on Hong Kong Island, the 9-car R-Train keeps a signature First Class compartment alongside airy commuter cars.",
                "承載香港最悠久鐵道歷史，新世代九卡列車不只跨過維多利亞港直達金鐘，更保留港鐵唯一「頭等車廂」傳統，一眼就能認出車門旁的黃色標誌。",
                "香港最古の鉄道路線を受け継ぎ、現在はビクトリア湾を越えて金鐘まで直通。9両編成には香港MTR唯一のファーストクラス車両を備えます。"
            ),
            route: Trilingual("Admiralty – Hung Hom – Lo Wu / Lok Ma Chau", "金鐘 — 紅磡 — 羅湖／落馬洲", "金鐘〜紅磡〜羅湖／落馬洲"),
            era: Trilingual("2021–Present", "2021 年投入・跨海主力", "2021年〜現役"),
            highlights: [
                Trilingual("Only MTR urban line offering a dedicated First Class car", "全港唯一設有「頭等車廂」的重鐵路線", "MTRで唯一ファーストクラスを連結する路線"),
                Trilingual("9-car cross-harbour formation with dynamic route displays", "九節車廂跨海直通，車內配備動態路線螢幕", "9両編成で九龍と香港島をダイレクトに結ぶ")
            ]
        ),
        Story(
            key: Map3DMTRDisneylandLine.key,
            tagline: Trilingual("Storybook Resort Shuttle", "滿載童趣窗框的度假專列", "丸い耳の形の窓が並ぶ夢のリゾート列車"),
            summary: Trilingual(
                "With round-eared windows, brass-toned interiors and plush velvet sofas, this 4-car automated shuttle turns the short hop from Sunny Bay to the theme park at Penny's Bay into part of the fun.",
                "圓滾滾的圓耳造型車窗配復古金棕配色與絨布沙發座，短短幾分鐘從欣澳開往竹篙灣，還沒進樂園就先沉浸在童話氛圍裡。",
                "丸い耳の形の窓とクラシックな内装、ベルベット調のソファ座席で、欣澳駅から竹篙湾のテーマパークまでの数分間を夢のひとときに変えます。"
            ),
            route: Trilingual("Sunny Bay – Penny's Bay Theme Park", "欣澳 — 竹篙灣主題樂園", "欣澳〜竹篙湾テーマパーク"),
            era: Trilingual("2005–Present", "2005 年通車・無人駕駛專列", "2005年〜運行中"),
            highlights: [
                Trilingual("4-car driverless train with iconic shaped windows throughout", "四輛全自動無人駕駛編組，全車特色造型窗框", "4両編成の完全自動運転、象徴的なデザイン窓"),
                Trilingual("Curved panoramic front glass lets riders look straight down the track", "大片前窗視野讓大小朋友都能欣賞軌道風景", "大きな前面窓から線路風景を間近に楽しめる")
            ]
        ),
        Story(
            key: Map3DHKPeakTram.key,
            tagline: Trilingual("Heritage Green Funicular of Victoria Peak", "百餘年太平山經典登山纜車", "ビクトリア・ピークへ登る歴史的ケーブルカー"),
            summary: Trilingual(
                "Finished in heritage Peak Tram green, the 6th-generation car climbs steep slopes up to 25.7 degrees while panoramic windows frame Hong Kong's dramatic skyline tilting past.",
                "披上經典「山頂纜車綠」的第六代車廂，順著最陡 25.7 度坡道緩緩攀上太平山，窗外維港摩天大樓傾斜掠過的錯覺是全球獨一無二的體驗。",
                "伝統のピークトラム・グリーンをまとう第6世代車両。最大25.7度の急勾配を登りながら、傾いて見える香港の摩天楼を一望します。"
            ),
            route: Trilingual("Central – The Peak (Victoria Peak)", "中環花園道 — 太平山頂", "中環〜ビクトリア・ピーク"),
            era: Trilingual("1888 Line · 2022 6th-Gen Car", "1888 年通車・2022 年第六代車廂", "1888年開業・2022年第6世代導入"),
            highlights: [
                Trilingual("Cable-hauled funicular tackling grades up to 25.7 degrees", "鋼索牽引攀升最大 25.7 度陡坡，視野震撼", "ケーブル牽引で最大25.7度の急斜面を登坂"),
                Trilingual("Wraparound skylight glass expands the skyline panorama", "環景天窗大幅提升車內採光與維港視野", "パノラマ天窓で市街地と港の眺望がさらに拡大")
            ]
        ),
        // MARK: Finland
        Story(
            key: Map3DFinlandSr2.key,
            tagline: Trilingual("Alpine-Bred Workhorse of the North", "奔馳北歐雪原的綠白主力", "北欧の雪原を駆ける緑と白の主力特急"),
            summary: Trilingual(
                "Based on Switzerland's Lok 2000 and winterised for -40°C Arctic cold, VR's Sr2 electric locomotive pulls bright double-deck InterCity coaches smoothly across Finland's 1,524 mm broad gauge.",
                "源自瑞士 Lok 2000 並針對零下 40 度極寒強化，綠白塗裝的 Sr2 電力機車牽引寬敞雙層城際客車，在 1,524 mm 寬軌上平穩滑過森林與雪原。",
                "スイスLok 2000をベースに極寒仕様へ仕上げたSr2形電気機関車。1,524 mm広軌の上を2階建てインターシティ客車とともに滑らかに走ります。"
            ),
            route: Trilingual("Helsinki – Tampere – Oulu", "赫爾辛基 — 坦佩雷 — 奧盧", "ヘルシンキ〜タンペレ〜オウル"),
            era: Trilingual("1995–Present", "1995 年登場・芬蘭幹線主力", "1995年〜現役主力"),
            highlights: [
                Trilingual("1,524 mm Finnish broad gauge offers extra-wide double-deck cabins", "1,524 mm 芬蘭寬軌讓雙層客車空間特別寬敞", "1,524 mm広軌ならではのゆとりある2階建て客室"),
                Trilingual("Engineered for sub-Arctic snowstorms and 210 km/h running", "耐極地暴雪設計，最高時速可達 210 公里", "極寒の吹雪に耐え、最高210 km/hに対応")
            ]
        ),
        Story(
            key: Map3DFinlandSleeper.key,
            tagline: Trilingual("Santa Claus Express Under the Aurora", "駛向北極圈的雙層極光夜車", "オーロラの北極圏へ向かう2階建て夜行列車"),
            summary: Trilingual(
                "Boarding in Helsinki at dusk and waking up in snowy Lapland—Finland's famous double-deck night train pairs cozy en-suite sleeper cabins with a warm restaurant car and auto-carriers.",
                "傍晚從赫爾辛基發車、一覺醒來就置身白雪皚皚的拉普蘭！雙層臥鋪夜車配齊暖氣衛浴包廂與溫暖餐車，是追極光與聖誕老人村的夢幻列車。",
                "夕暮れのヘルシンキを発ち、目覚めれば白銀のラップランドへ。シャワー付き個室寝台と温かい食堂車を備えた北極圏への名物夜行列車です。"
            ),
            route: Trilingual("Helsinki – Rovaniemi / Kolari (Santa Claus Express)", "赫爾辛基 — 羅瓦涅米（聖誕老人特快）", "ヘルシンキ〜ロヴァニエミ（サンタクロース・エクスプレス）"),
            era: Trilingual("2006 Double-Deck Sleepers · Present", "雙層臥鋪現役・極光夜車", "2006年〜現役夜行列車"),
            highlights: [
                Trilingual("Upper-deck cabins feature private showers in Arctic comfort", "上層臥鋪包廂附獨立衛浴，雪夜乘車依舊溫暖", "2階寝台個室は専用シャワー付きで極寒の夜も快適"),
                Trilingual("Warm amber window glow stands out against deep polar nights", "深藍極夜裡透出的暖黃車窗燈光格外迷人", "深い極夜に浮かぶ暖かな車窓の灯りが旅情を誘う")
            ]
        ),
        Story(
            key: Map3DFinlandSleeper.sr3Key,
            tagline: Trilingual("Vectron-Powered Polar Night Express", "新世代 Vectron 牽引的極地夜車", "最新鋭Vectronが牽く北極圏ナイトエクスプレス"),
            summary: Trilingual(
                "Powered by Siemens Vectron Sr3 electric locomotives equipped with last-mile diesel boosters, this modern polar night train carries double-deck sleepers effortlessly deep into northern Finland.",
                "換上新世代西門子 Vectron（Sr3）電力機車牽引，具備強大防寒與輔助柴油模組，穩定拉著雙層臥鋪車廂一路駛向芬蘭極北雪原。",
                "最新鋭シーメンス製Vectron（Sr3形）が牽引する2階建て夜行列車。強力な耐寒性能で北欧の雪原を力強く駆け抜けます。"
            ),
            route: Trilingual("Helsinki – Rovaniemi – Kemijärvi", "赫爾辛基 — 羅瓦涅米 — 凱米耶爾維", "ヘルシンキ〜ロヴァニエミ〜ケミヤルヴィ"),
            era: Trilingual("2017–Present", "2017 年 Sr3 投入・極地主力", "2017年〜現役"),
            highlights: [
                Trilingual("Sr3 Vectron adds snowploughs and Arctic insulation packages", "Sr3 針對北歐冬季加裝除雪犁與極寒保溫套件", "スノープラウと耐寒パッケージを備えたSr3形機関車"),
                Trilingual("Smooth overnight ride across forests, lakes and Arctic tundra", "平穩穿越森林、冰湖與北極圈雪地", "森と氷湖、北極圏の雪原を静かに一夜で走破")
            ]
        ),
        // MARK: Decision 1843 Five-Train Pack
        Story(
            key: Map3DN700A.key,
            tagline: Trilingual("Tokaido & Sanyo 16-Car Flagship", "東海道・山陽 16 輛新幹線主力", "東海道・山陽新幹線の16両主力編成"),
            summary: Trilingual(
                "Evolving the N700 with enhanced braking, automatic cruise control and the Aero Double-Wing nose, the N700A carries high-frequency Nozomi, Hikari and Kodama services across the 1,435 mm Tokaido–Sanyo corridor at up to 300 km/h.",
                "在 N700 基礎上導入強化煞車、定速巡航與雙翼流線車頭（Aero Double-Wing），以 16 輛編組高密度奔馳於東海道・山陽新幹線，最高時速達 300 公里。",
                "N700系をベースにブレーキ性能と定速走行装置を強化した「Advance」仕様。エアロ・ダブルウィング形先頭車の16両編成で東海道・山陽新幹線を最高300 km/hで駆け抜けます。"
            ),
            route: Trilingual("Tokyo – Shin-Osaka – Hakata", "東京 — 新大阪 — 博多", "東京〜新大阪〜博多"),
            era: Trilingual("2013–Present", "2013 年登場・現役主力", "2013年〜現役主力"),
            highlights: [
                Trilingual("404.7 m 16-car set with twin single-arm pantographs on cars 5 and 12", "全長 404.7 公尺 16 輛編組，第 5、12 車配置單臂集電弓與低噪音隔音罩", "全長404.7 mの16両編成、5号車と12号車にシングルアームパンタグラフを搭載"),
                Trilingual("Pairs with N700S on the Tokaido and Sanyo Shinkansen corridor", "與 N700S 共同扛起東海道・山陽新幹線全線主力運能", "N700Sとともに東海道・山陽新幹線の高密度ダイヤを支える")
            ]
        ),
        Story(
            key: Map3DKagoshimaTram9500.key,
            tagline: Trilingual("Sakurajima's Yellow-and-Green Streetcar", "櫻島腳下的黃綠經典市電", "桜島を望む黄と緑の定番路面電車"),
            summary: Trilingual(
                "Rebuilt onto proven classic bogies with bright air-conditioned bodies in warm yellow and deep green, the 9500 type is the everyday workhorse gliding down Kagoshima's grass-carpeted tramways beside the low-floor fleet.",
                "沿用成熟轉向架並換裝明亮冷氣車體，以溫暖鵝黃配深綠腰帶穿梭於鹿兒島著名的草坪軌道，與低地板電車共同構成櫻島腳下最熟悉的街景。",
                "実績ある足回りに冷房付きの新造車体を載せた鹿児島市電の主力。黄と緑のツートンカラーで芝生軌道を軽快に走り、超低床車と並んで街の顔となっています。"
            ),
            route: Trilingual("Kagoshima City Tram Routes 1 & 2", "鹿兒島市電 1 系統・2 系統", "鹿児島市電 1系統・2系統"),
            era: Trilingual("1995–Present", "1995 年登場・現役主力", "1995年〜現役主力"),
            highlights: [
                Trilingual("12.5 m single-car double-ended streetcar on 1,435 mm standard gauge", "車長 12.5 公尺單節雙向駕駛電車，行駛於 1,435 mm 標準軌", "全長12.5 mの両運転台単車、1,435 mm標準軌仕様"),
                Trilingual("Asymmetric front single door and wide centre folding door speed boarding", "前門單開、中門寬敞雙開配置，讓後上前下動線流暢俐落", "前扉と広い中央扉を備え、街中での乗降をスムーズにこなす")
            ]
        ),
        Story(
            key: Map3DKumamotoTram1200.key,
            tagline: Trilingual("Classic Ivory-and-Green Castle Streetcar", "白綠相間的熊本城經典高地板市電", "熊本城下を走る白と緑のクラシック市電"),
            summary: Trilingual(
                "Serving Kumamoto's tram network since the late 1950s and refurbished with rooftop air-conditioning, the 1200 and 1350 types bring curved three-pane windshields and warm vintage charm alongside the city's articulated low-floor trams.",
                "自 1950 年代末活躍至今並加裝車頂冷氣翻新，圓潤三面車窗搭配象牙白與青綠塗裝，在熊本城下與低地板鉸接電車並肩奔馳。",
                "1950年代後半から活躍し冷房化改造を経て現役を続ける名車。丸みのある3枚窓とアイボリー・グリーンの塗装で、超低床車とともに熊本城下を結びます。"
            ),
            route: Trilingual("Kumamoto City Tram Lines A & B", "熊本市電 A 系統・B 系統", "熊本市電 A系統・B系統"),
            era: Trilingual("1958–Present", "1958 年登場・翻新現役", "1958年〜現役"),
            highlights: [
                Trilingual("12.0 m classic streetcar with central round headlamp and Z-type pantograph", "12 公尺經典單節車體，車頭配備單顆圓形大燈與 Z 型集電弓", "全長12.0 mの単車に中央丸型前照灯とZパンタグラフを装備"),
                Trilingual("Runs mixed-fleet service on Lines A and B alongside low-floor trams", "與低地板電車共同擔綱熊本市電 A、B 系統日常班次", "A・B系統で超低床電車と混在運用される熊本市電の定番")
            ]
        ),
        Story(
            key: Map3DNagasakiTram300.key,
            tagline: Trilingual("Nagasaki's Timeless Green-and-Cream Tram", "長崎港都的復古綠白路面電車", "長崎の坂と港に映える懐かしの路面電車"),
            summary: Trilingual(
                "Representing the beloved 200, 211 and 300 series streetcars built in the early 1950s, this compact 11-metre tram navigates Nagasaki's tight harbourfront curves in traditional cream and deep green.",
                "代表 1950 年代初期打造的 200、211 與 300 形經典單節市電，以精巧 11 公尺車身長年靈活穿梭於長崎港灣急彎與歷史街區。",
                "1950年代初頭に製造された200・211・300形を代表する11 m級の小型路面電車。クリームと濃緑の伝統塗装で長崎の急カーブと石畳の街を駆け抜けます。"
            ),
            route: Trilingual("Nagasaki Electric Tramway Routes 1 & 3", "長崎電氣軌道 1 系統・3 系統", "長崎電気軌道 1系統・3系統"),
            era: Trilingual("1950–Present", "1950 年代登場・現役名車", "1950年代〜現役"),
            highlights: [
                Trilingual("Compact 11.0 m body with single-leaf doors placed at both ends", "緊湊 11 公尺車身，車門設於兩端，轉彎半徑極小", "全長11.0 mの両端扉配置で狭い街角カーブも軽快に通過"),
                Trilingual("Signature single round headlamp paired with a classic left-offset tail lamp", "車頭單顆圓燈搭配經典左側單尾燈，復古辨識度十足", "中央の丸型前照灯と左寄せの単灯尾灯が往年の表情を伝える")
            ]
        ),
        Story(
            key: Map3DKyushu305.key,
            tagline: Trilingual("Smart White Through-Running Commuter", "白身黑面的筑肥・空港直通新銳", "白と黒のコントラストが際立つ空港直通電車"),
            summary: Trilingual(
                "Styled by Eiji Mitooka for JR Kyushu's Chikuhi Line and Fukuoka City Subway Airport Line through service, the six-car 305 series pairs a crisp white body and stark black emergency-door face with four wide double doors per side.",
                "由水戶岡銳治操刀設計，專為 JR 筑肥線與福岡市地鐵空港線直通運轉打造的 6 輛直流電車。俐落純白車身配上漆黑貫通門車頭與每側四扇寬門，通勤效率與辨識度兼備。",
                "水戸岡鋭治氏のデザインで筑肥線・福岡市地下鉄空港線直通向けに誕生した6両直流電車。白い車体に精悍な黒い前面、片側4扉の快適設計で都市と海沿いを結びます。"
            ),
            route: Trilingual("Chikuhi Line – Fukuoka Subway Airport Line", "JR 筑肥線 — 福岡市地鐵空港線直通", "筑肥線〜福岡市地下鉄空港線直通"),
            era: Trilingual("2015–Present", "2015 年登場・直通主力", "2015年〜現役主力"),
            highlights: [
                Trilingual("DC 1,500 V six-car set with twin single-arm pantographs on cars 3 and 5", "直流 1,500 V 六輛固定編組，第 3、5 車各配雙單臂集電弓", "直流1,500 Vの6両固定編成、3・5号車に各2基のパンタグラフを搭載"),
                Trilingual("Offset front emergency gangway door built for underground subway tunnels", "車頭採地下鐵規範貫通門配置，直通博多與福岡機場", "地下鉄トンネル直通仕様の前面非常貫通扉を装備")
            ]
        )
    ]

    // MARK: - Category fallback so every train has a polished trilingual card

    private static func fallbackStory(key: String, category: Map3DShowcase.Category) -> Story {
        switch category {
        case .taiwanRailway:
            return Story(
                key: key,
                tagline: Trilingual("Taiwan Railway Fleet", "台鐵環島路網成員", "台湾鉄路ネットワークの一員"),
                summary: Trilingual(
                    "Running across Taiwan's 1,067 mm narrow-gauge network, this train links coastal towns, bustling cities and mountain corridors with dependable everyday service.",
                    "行駛於台灣 1,067 mm 環島鐵路網，串聯山海小鎮與都會樞紐，陪伴旅人走過日常通勤與環島風景。",
                    "台湾の1,067 mm狭軌ネットワークを走り、海辺の町から大都市、山間の路線まで日々の移動を支える列車です。"
                ),
                route: Trilingual("Taiwan Railway Network", "台鐵環島路網", "台湾鉄路各線"),
                era: Trilingual("Active Fleet", "台鐵代表車種", "台湾鉄路 現役・名車"),
                highlights: [
                    Trilingual("Built for 1,067 mm coastal and mountain corridors", "專為台灣 1,067 mm 山海路網調校", "1,067 mm狭軌の山海路線に最適化"),
                    Trilingual("Swap backdrops above to photograph it by coast or old street", "可切換上方地景，幫愛車拍出海岸或老街美照", "上のジオラマ切替で海辺や老街の風景と撮影可能")
                ]
            )
        case .highSpeed:
            return Story(
                key: key,
                tagline: Trilingual("High-Speed Intercity Express", "極速城際新幹線／高鐵", "都市間を結ぶ高速鉄道"),
                summary: Trilingual(
                    "Streamlined for 300 km/h cruising on dedicated 1,435 mm standard-gauge viaducts, this high-speed set shrinks cross-country journeys into effortless day trips.",
                    "在專屬 1,435 mm 標準軌高架上高速奔馳，以流線空氣力學外型把跨城市長途縮短成輕鬆的一日生活圈。",
                    "1,435 mm標準軌の専用高架を流線型ボディで高速走行し、遠距離の都市間移動を日帰り圏内へ縮めます。"
                ),
                route: Trilingual("Dedicated High-Speed Corridor", "高速鐵路專用線", "高速鉄道幹線"),
                era: Trilingual("Modern High-Speed Era", "現代高速鐵路主力", "現代高速鉄道"),
                highlights: [
                    Trilingual("Aerodynamic nose minimizes tunnel boom and drag", "流線車鼻有效降低高速風阻與隧道音爆", "流線型ノーズで空気抵抗とトンネル微気圧波を低減"),
                    Trilingual("Standard-gauge 1,435 mm track delivers whisper-smooth stability", "1,435 mm 標準軌提供高速行駛時的絕佳平穩度", "1,435 mm標準軌による優れた高速安定性")
                ]
            )
        case .metro:
            return Story(
                key: key,
                tagline: Trilingual("Urban Rapid Transit Fleet", "都會快捷捷運列車", "都市を軽快に結ぶメトロ車両"),
                summary: Trilingual(
                    "Designed for frequent headways, wide doors and crisp acceleration, this metro train keeps metropolitan stations flowing smoothly from early morning to midnight.",
                    "寬大車門與俐落加減速設計，專為高密度班距的都會捷運而生，從清晨首班車到深夜都準時把乘客送達目的地。",
                    "広い乗降ドアと俊敏な加減速を備え、高頻度ダイヤが求められる都市鉄道のスムーズな輸送を支えます。"
                ),
                route: Trilingual("Metropolitan Rapid Transit", "都會捷運路網", "都市高速鉄道（メトロ）"),
                era: Trilingual("Modern Urban Transit", "現代都會捷運", "現代都市メトロ"),
                highlights: [
                    Trilingual("Rapid boarding layout built for peak-hour station turns", "寬敞車門與流暢動線，尖峰時刻上下車不塞車", "ラッシュ時の乗降をスムーズにする広幅ドア設計"),
                    Trilingual("Quiet electric traction suited for elevated and underground lines", "低噪音電力驅動，高架與地下路段同樣安靜", "高架・地下どちらにも適した静かな電気駆動")
                ]
            )
        case .lightRail:
            return Story(
                key: key,
                tagline: Trilingual("Street-Level Low-Floor Tram", "貼近街區的低地板輕軌", "街並みに溶け込む低床ライトレール"),
                summary: Trilingual(
                    "Gliding quietly along waterfront boulevards and tree-lined streets, this articulated low-floor tram offers step-free boarding and panoramic street-level views.",
                    "貼近路面與港灣綠廊靜靜滑行，低地板無階梯設計讓長輩、推車與旅人都能輕鬆上車，窗外就是城市日常風景。",
                    "水辺や並木道を静かに滑るように走る低床路面電車。段差のない乗降口と大きな窓で街の景色を間近に楽しめます。"
                ),
                route: Trilingual("Waterfront & Urban Light Rail", "都會與港灣輕軌線", "都市・ウォーターフロントLRT"),
                era: Trilingual("Contemporary Low-Floor LRT", "現代低地板輕軌", "現代低床LRT"),
                highlights: [
                    Trilingual("100% low-floor cabin for effortless step-free access", "低地板無障礙車室，上下車一步到位", "段差のないバリアフリー低床フロア"),
                    Trilingual("Articulated modules hug tight city street curves gracefully", "多節鉸接車體能優雅轉過街角小半徑彎道", "連接構造で街中の急カーブも滑らかに通過")
                ]
            )
        case .hongKong:
            return Story(
                key: key,
                tagline: Trilingual("Hong Kong Rail Network", "香港都會鐵路主力", "香港の都市鉄道ネットワーク"),
                summary: Trilingual(
                    "Engineered for one of the world's busiest transit systems, this Hong Kong train combines crisp reliability, spacious doors and clean modern styling across harbour and hills.",
                    "為全球最繁忙鐵路網之一打造，兼具超高準點率、寬敞車室與俐落外型，日夜穿梭於維多利亞港與新界山海之間。",
                    "世界有数の高密度輸送を誇る香港鉄道の主力車両。高い定時性と洗練されたデザインで港と新界を結びます。"
                ),
                route: Trilingual("Hong Kong MTR Network", "香港鐵路路網", "香港MTR路線網"),
                era: Trilingual("Active Hong Kong Fleet", "香港現役主力", "香港 現役車両"),
                highlights: [
                    Trilingual("High-density commuter interior built for world-class frequency", "高運量空間配置，從容應付世界級密集班距", "高頻度運転に対応する大容量レイアウト"),
                    Trilingual("Try Dusk or Night lighting to see its glowing cab and windows", "切換黃昏或夜晚光影，欣賞亮起的車燈與車窗", "夕暮れ・夜景モードで灯るライトと車窓を楽しめます")
                ]
            )
        case .japan:
            return Story(
                key: key,
                tagline: Trilingual("Japanese Regional & Urban Rail", "日本鐵道精工美學", "日本の精緻な鉄道デザイン"),
                summary: Trilingual(
                    "Blending crisp industrial design with pinpoint punctuality, this Japanese train serves bustling commuter hubs and scenic regional corridors alike.",
                    "融合細膩工業美學與分秒不差的準點精神，無論是繁華都會轉乘樞紐還是風景如畫的地方幹線，都展現滿滿日本鐵道魅力。",
                    "洗練されたデザインと正確な定時運行を兼ね備え、活気ある都市圏から風光明媚な地方路線まで幅広く活躍します。"
                ),
                route: Trilingual("Japanese Urban & Regional Lines", "日本都會與地方鐵道", "日本各地の都市・地方路線"),
                era: Trilingual("Active Japanese Fleet", "日本現役車隊", "日本 現役車両"),
                highlights: [
                    Trilingual("Pairs beautifully with the Sakura Viaduct backdrop", "搭配「日本櫻道」地景與遠山背景格外合拍", "「桜の高架橋」ジオラマとの相性が抜群"),
                    Trilingual("Detailed exterior trim crafted to match real Japanese prototypes", "車體塗裝與比例忠實呼應日本實車細節", "実車のプロポーションと塗装ディテールを忠実に表現")
                ]
            )
        case .finland:
            return Story(
                key: key,
                tagline: Trilingual("Finnish Broad-Gauge Nordic Rail", "芬蘭寬軌極地鐵道", "フィンランド広軌の北欧鉄道"),
                summary: Trilingual(
                    "Built for Finland's 1,524 mm broad gauge and harsh Nordic winters, this train combines warm, bright interiors with steadfast winter traction across pine forests and frozen lakes.",
                    "專為芬蘭 1,524 mm 寬軌與嚴寒北歐冬季打造，車外能抵禦暴雪、車內溫暖明亮，穩健穿梭在針葉林與結冰湖泊之間。",
                    "1,524 mm広軌と厳しい北欧の冬に耐える設計。暖かい車内と確かな耐寒性能で針葉樹林と氷湖の合間を走ります。"
                ),
                route: Trilingual("Finnish National Rail Network", "芬蘭國鐵路網", "フィンランド国鉄幹線"),
                era: Trilingual("Active Nordic Fleet", "芬蘭現役車隊", "フィンランド 現役車両"),
                highlights: [
                    Trilingual("1,524 mm broad gauge provides spacious, stable winter riding", "1,524 mm 寬軌帶來更寬敞穩定的雪地乘車感", "1,524 mm広軌がもたらすゆとりと安定感"),
                    Trilingual("Try Night mode in the Nordic Snow diorama for warm cabin glow", "在「北歐雪原」切換夜晚模式，暖光對比超迷人", "「北欧の雪原」夜景モードで温かな車窓の灯りを堪能")
                ]
            )
        case .other:
            return Story(
                key: key,
                tagline: Trilingual("Special & Heritage Rolling Stock", "特色與經典鐵道車種", "特別・クラシック鉄道車両"),
                summary: Trilingual(
                    "From heritage steam engines to futuristic guided transit, this special vehicle expands what your railway network can build and showcase.",
                    "從經典懷舊動力到前衛導軌系統，這款特色車種為你的鐵道世界帶來與眾不同的風景與玩法。",
                    "クラシックな名車から次世代の案内軌条システムまで、あなたの鉄道世界に多彩な個性を添える特別車両です。"
                ),
                route: Trilingual("Custom & Special Lines", "特色與自訂路線", "特別・カスタム路線"),
                era: Trilingual("Special Collection", "車庫典藏車種", "ガレージ特別コレクション"),
                highlights: [
                    Trilingual("Rotate freely or toggle Turntable to inspect every detail", "自由拖曳旋轉或開啟轉台，360 度欣賞細節", "自由な視点操作やターンテーブルで細部を鑑賞"),
                    Trilingual("Switch between Day, Dusk and Night for studio-grade photos", "切換白天、黃昏與夜晚，拍出不同氛圍的車庫寫真", "昼・夕方・夜の光で多彩な雰囲気を撮影可能")
                ]
            )
        }
    }
}
