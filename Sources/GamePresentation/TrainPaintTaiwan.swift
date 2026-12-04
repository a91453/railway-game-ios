// Decision 1046: the Taiwan Railway trains whose recipes were built in the
// game's colours of October (the Chu-Kuang coach's navy, the teal of the
// E500, the E1000 and the push-pull coaches, the EMU500's teal face, the
// EMU3000's slate face and teal line) are built in the real trains'
// colours, as decision 983 did for the 700T; the game's colours are the
// paints a player can choose for a line's trains instead (the owner,
// 2026-11-20: the real colour by default, the game's kept to choose).
//
// Each orange is its own: a paint turns every shade of one colour into the
// same shade of another (``TrainPaint/shade(of:in:)``), so the Chu-Kuang
// coach's orange is not a shade of the E200's or the E500's that haul it,
// and "navy coaches" leaves the locomotive as it is.

extension Map3DPalette {
    /// The Chu-Kuang coach's orange (photographs: a shade redder than the
    /// E200 that hauls it).
    public static let chuKuangOrange = Map3DColor.rgb(0xE65A2C)
    /// The Chu-Kuang coach's navy, its game colour from decision 430 to
    /// decision 1046.
    public static let chuKuangNavy = Map3DColor.rgb(0x262C57)
    /// The E500's orange (photographs of E519 and E554).
    public static let e500Orange = Map3DColor.rgb(0xEB7332)
    /// Decision 1137: the E500's roof panels, the grey-blue row along its
    /// roof (the studio's, from photographs of E501; the nearest earlier
    /// colour, `steel`, is ΔE 9.8 away).
    public static let e500Roof = Map3DColor.rgb(0x8E94B5)
    /// The push-pull Tze-Chiang's orange: the E1000's nose and the coaches'
    /// window band (photographs of E1029 at Xizhi).
    public static let pushPullOrange = Map3DColor.rgb(0xF06A2A)
    /// The EMU500's blue face and lines (photographs of EM515).
    public static let emu500Blue = Map3DColor.rgb(0x2B57B0)
    /// The EMU3000's black face (photographs at Qidu): a black a touch
    /// warm, so the trains' window lights (``Map3DTrainLights/isGlass(_:)``)
    /// do not take it for dark glass, and no shade of its charcoal fittings.
    public static let emu3000Black = Map3DColor.rgb(0x221F1E)
    /// The EMU3000's roof shoulder, a pale grey under the roof's edge where
    /// the game drew a teal line; no shade of the white body.
    public static let emu3000Shoulder = Map3DColor.rgb(0xC9D0D8)
    /// The teal the game built these trains in (`shopAwnings[0]`).
    static let taiwanGameTeal = Map3DPalette.shopAwnings[0]
}

enum TrainPaintTaiwan {
    static let navyCoaches = TrainPaint.Swap(from: Map3DPalette.chuKuangOrange, to: Map3DPalette.chuKuangNavy)
    static let tealE500 = TrainPaint.Swap(from: Map3DPalette.e500Orange, to: Map3DPalette.taiwanGameTeal)
    static let tealPushPull = TrainPaint.Swap(from: Map3DPalette.pushPullOrange, to: Map3DPalette.taiwanGameTeal)

    static func sets(_ keys: String...) -> [String] {
        keys.flatMap { [$0, $0 + "Far"] }
    }

    /// The Chu-Kuang coaches behind an E200, an R100, an R200 or the CT273.
    static let chuKuang = TrainPaintFamily(
        id: "chuKuang", sets: sets("E200CK", "R100CK", "R200CK", "SUMMER"),
        english: "Chu-Kuang coaches", chinese: "莒光號客車",
        ownEnglish: "Orange", ownChinese: "橘色", ownSwatch: Map3DPalette.chuKuangOrange,
        paints: [TrainPaint(id: "navy", english: "Navy", chinese: "深藍", swatch: Map3DPalette.chuKuangNavy, swaps: [navyCoaches])])

    /// The Chu-Kuang coaches behind an E500.
    static let e500ChuKuang = TrainPaintFamily(
        id: "e500ChuKuang", sets: sets("E500CK"),
        english: "E500 and Chu-Kuang coaches", chinese: "E500 與莒光號客車",
        ownEnglish: "Orange", ownChinese: "橘色", ownSwatch: Map3DPalette.chuKuangOrange,
        paints: [TrainPaint(id: "navy", english: "Navy coaches", chinese: "深藍客車",
                            swatch: Map3DPalette.chuKuangNavy, swaps: [navyCoaches]),
                 TrainPaint(id: "game", english: "Teal locomotive, navy coaches", chinese: "青綠機車、深藍客車",
                            swatch: Map3DPalette.taiwanGameTeal, swaps: [tealE500, navyCoaches])])

    /// The Formosa Star's E500 (its pink coaches are their own, decision 953).
    static let formosaStar = TrainPaintFamily(
        id: "formosaStar", sets: sets("STAR"),
        english: "Formosa Star's E500", chinese: "環島之星的 E500",
        ownEnglish: "Orange", ownChinese: "橘色", ownSwatch: Map3DPalette.e500Orange,
        paints: [TrainPaint(id: "teal", english: "Teal", chinese: "青綠", swatch: Map3DPalette.taiwanGameTeal, swaps: [tealE500])])

    /// The push-pull Tze-Chiang with an E500 at each end (decision 425).
    static let pushPull = TrainPaintFamily(
        id: "pushPull", sets: sets("pushPull"),
        english: "Push-pull Tze-Chiang", chinese: "推拉式自強號",
        ownEnglish: "Orange", ownChinese: "橘色", ownSwatch: Map3DPalette.pushPullOrange,
        paints: [TrainPaint(id: "teal", english: "Teal", chinese: "青綠", swatch: Map3DPalette.taiwanGameTeal,
                            swaps: [tealE500, tealPushPull])])

    /// The push-pull Tze-Chiang with its E1000 power cars (decision 427).
    static let pushPullE1000 = TrainPaintFamily(
        id: "pushPullE1000", sets: sets("pushPullE1000"),
        english: "Push-pull Tze-Chiang (E1000)", chinese: "推拉式自強號（E1000）",
        ownEnglish: "Orange", ownChinese: "橘色", ownSwatch: Map3DPalette.pushPullOrange,
        paints: [TrainPaint(id: "teal", english: "Teal", chinese: "青綠", swatch: Map3DPalette.taiwanGameTeal, swaps: [tealPushPull])])

    static let emu500 = TrainPaintFamily(
        id: "emu500", sets: sets("emu500"),
        english: "EMU500", chinese: "EMU500",
        ownEnglish: "Blue", ownChinese: "藍色", ownSwatch: Map3DPalette.emu500Blue,
        paints: [TrainPaint(id: "teal", english: "Teal", chinese: "青綠", swatch: Map3DPalette.taiwanGameTeal,
                            swaps: [TrainPaint.Swap(from: Map3DPalette.emu500Blue, to: Map3DPalette.taiwanGameTeal)])])

    static let emu3000 = TrainPaintFamily(
        id: "emu3000", sets: sets("emu3000"),
        english: "EMU3000", chinese: "EMU3000",
        ownEnglish: "Black face", ownChinese: "黑色車臉", ownSwatch: Map3DPalette.emu3000Black,
        paints: [TrainPaint(id: "game", english: "Slate face, teal line", chinese: "灰紫車臉、青綠線",
                            swatch: Map3DPalette.taiwanGameTeal,
                            swaps: [TrainPaint.Swap(from: Map3DPalette.emu3000Black, to: Map3DPalette.tunnelLining),
                                    TrainPaint.Swap(from: Map3DPalette.emu3000Shoulder, to: Map3DPalette.taiwanGameTeal)])])

    static let all = [chuKuang, e500ChuKuang, formosaStar, pushPull, pushPullE1000, emu500, emu3000]
}
