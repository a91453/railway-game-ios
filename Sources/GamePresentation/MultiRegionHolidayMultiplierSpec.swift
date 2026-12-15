// MULTI-REGION-HOLIDAY-TIMETABLE-MULTIPLIER-SPEC (decision 1527): how the
// four regions' real festivals and long holidays (Taiwan, Hong Kong, Tokyo,
// Kansai) change a line's timetable: the ridership multiplier of each
// holiday mode and service class, the extra relief trains asked for and
// the three physical caps that bound them (spare consists, the block
// headway of a double or single track, the terminal's turnback slots), the
// dwell bloat and recovery buffer of an overloaded train, and whether the
// last train closes late or the line runs all night.
//
// Rules and data only, in whole numbers: permille, trains, consists,
// seconds and minutes. Nothing here reads the world, runs a train or picks
// a date: which day is which holiday stays with GameCore's calendar
// (Holidays.swift, decision 154; TaiwanHolidays.swift, decision 211, whose
// lunar dates tools/holiday-calendar/build_taiwan_lunar_dates.py prints).
// The engine is MultiRegionHolidayMultiplierEngine.swift;
// tools/holiday-calendar/multi_region_holiday_multiplier_audit.py
// recomputes the sixteen standard cases from this file with the same
// integer formulas.
//
// Every value carries where it comes from: `exactMath` (a unit, an
// arithmetic boundary or a hard safety limit of this contract) or
// `gameDefault` (a representative value no measurement has tuned yet; the
// audit's `--pending` lists every one).

import Foundation

/// Where a value comes from (decision 1527).
enum MultiRegionHolidayValueSource: String, Sendable, Equatable, Codable, CaseIterable {
    /// A unit, an arithmetic boundary or a hard safety limit.
    case exactMath
    /// A representative value still to be tuned.
    case gameDefault
}

/// The four regions whose festivals the contract knows.
enum MultiRegionHolidayRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan
    case hongKong
    case tokyo
    case kansai
}

/// A holiday or special operating mode. The first two hold in every
/// region; each of the others belongs to one region.
enum MultiRegionHolidayMode: String, Sendable, Equatable, Codable, CaseIterable {
    /// An ordinary working day: the 1,000‰ baseline.
    case weekdayNormal
    /// An ordinary Saturday or Sunday.
    case weekendRegular
    /// 台灣春節返鄉: long-distance trips up, commuting down.
    case twLunarNewYear
    /// 台灣中秋與三天連假.
    case twThreeDayHoliday
    /// 香港除夕至年初一: the metro runs all night.
    case hkLunarNewYearOvernight
    /// 香港八號風球: open-air light rail and ferries stop, the metro keeps a
    /// reduced service.
    case hkTyphoonSignal8
    /// 東京黃金週與盂蘭盆歸省.
    case tokyoObonGoldenWeek
    /// 東京大型展會或花火大會: one corridor takes a 2,200‰ surge.
    case tokyoMajorEventSurge
    /// 關西正月參拜與祇園祭: three lines across the cities, all night on
    /// New Year's Eve.
    case kansaiShogatsuFestival
}

/// The kind of service a multiplier applies to.
enum MultiRegionHolidayServiceClass: String, Sendable, Equatable, Codable, CaseIterable {
    /// 高鐵／新幹線.
    case highSpeedRail
    /// 台鐵幹線自強號／在來線特急.
    case conventionalLimitedExpress
    /// 通勤區間車／在來線普通.
    case commuterLocal
    /// 地下鐵、港鐵地底段.
    case urbanMetro
    /// 露天輕鐵、新交通.
    case openAirLightRail
    /// 渡輪.
    case ferry
}

/// Two main tracks or one on the line a relief train would run on.
enum MultiRegionHolidayTrackKind: String, Sendable, Equatable, Codable, CaseIterable {
    case doubleTrack
    case singleTrack
}

/// What a mode does to the end of the service day.
enum MultiRegionHolidayOvernightPolicy: String, Sendable, Equatable, Codable, CaseIterable {
    /// The last train runs at its usual time (plus any recovery buffer).
    case regularClose
    /// The last train runs later by the mode's extension minutes.
    case extendLastTrain
    /// 終夜運轉: trains run through the night to the first morning train.
    case overnightLoop
}

/// A named whole-number constant of the rules.
struct MultiRegionHolidayConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let source: MultiRegionHolidayValueSource
}

/// What a holiday mode does beyond the multiplier matrix.
struct MultiRegionHolidayModeRule: Sendable, Equatable, Codable {
    let mode: MultiRegionHolidayMode
    /// The one region the mode belongs to, nil when it holds in all four.
    let region: MultiRegionHolidayRegion?
    let title: String
    /// Share of the surplus demand (in trains) the operator covers with
    /// relief trains, in permille.
    let reliefQuotaPermille: Int
    let overnightPolicy: MultiRegionHolidayOvernightPolicy
    /// Minutes the last train runs later; 0 unless `extendLastTrain`.
    let lastTrainExtensionMinutes: Int
    let source: MultiRegionHolidayValueSource
}

/// One cell of the ridership matrix: a mode and a service class.
struct MultiRegionHolidayCell: Sendable, Equatable, Codable {
    let mode: MultiRegionHolidayMode
    let serviceClass: MultiRegionHolidayServiceClass
    /// Ridership against an ordinary weekday, in permille; 0 means the
    /// service is suspended.
    let ridershipPermille: Int
    /// The least service kept, in permille of the weekday trains; 0 when
    /// suspended.
    let serviceFloorPermille: Int
    let source: MultiRegionHolidayValueSource
}

/// How much one minute of extra dwell costs a service class in recovery
/// buffer.
struct MultiRegionHolidayClassRule: Sendable, Equatable, Codable {
    let serviceClass: MultiRegionHolidayServiceClass
    let title: String
    /// Recovery buffer per extra dwell, in permille.
    let recoveryFactorPermille: Int
    let source: MultiRegionHolidayValueSource
}

/// One of the twelve cross-region holiday scenarios. Every case of a
/// scenario runs in its region and mode; the baseline scenario has
/// neither and takes any region with a mode that holds everywhere.
struct MultiRegionHolidayScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let region: MultiRegionHolidayRegion?
    let mode: MultiRegionHolidayMode?
}

/// The line and the day one evaluation runs on.
struct MultiRegionHolidayCaseInput: Sendable, Equatable, Codable {
    let region: MultiRegionHolidayRegion
    let mode: MultiRegionHolidayMode
    let serviceClass: MultiRegionHolidayServiceClass
    let trackKind: MultiRegionHolidayTrackKind
    /// The signalling's own headway on double track, in seconds.
    let signalledHeadwaySec: Int
    /// Run times of the single-track sections, in seconds; empty on double
    /// track.
    let singleTrackSectionRunSec: [Int]
    /// The window the trains are counted in, in seconds.
    let windowSec: Int
    /// Trains one way in the window on an ordinary weekday.
    let baseTrains: Int
    /// An ordinary weekday's load in that window, in permille of the
    /// consist's nominal capacity.
    let baseLoadPermille: Int
    /// Consists of the line standing spare, not rostered out.
    let spareConsistsAvailable: Int
    /// Consists a neighbouring depot can lend for the day.
    let neighborLoanConsists: Int
    /// Turnback and overnight stabling slots free for relief trains at the
    /// terminal (or at the through-service hand-over).
    let terminalTurnbackSlots: Int
    /// Stations the surge reaches.
    let affectedStops: Int
    /// The usual last train's arrival, in minutes of the service day (1440
    /// and on are after midnight).
    let lastTrainMinute: Int
    /// The next morning's first train, in minutes after midnight.
    let firstTrainMinute: Int
}

/// A standard case: an input and its exact output string.
struct MultiRegionHolidayStandardCase: Sendable, Equatable, Codable {
    let id: String
    let scenario: String
    let input: MultiRegionHolidayCaseInput
    let expected: String
}

/// The registry of decision 1527.
enum MultiRegionHolidayMultiplierRegistry {
    static let decision = 1527
    static let formulaVersion = "multi-region-holiday-multiplier-v1"

    static let constants: [MultiRegionHolidayConstant] = [
        MultiRegionHolidayConstant(name: "permilleDenominator", value: 1_000, unit: "permille", source: .exactMath),
        MultiRegionHolidayConstant(name: "doubleTrackMinHeadwaySec", value: 120, unit: "s", source: .exactMath),
        MultiRegionHolidayConstant(name: "singleTrackMinHeadwaySec", value: 600, unit: "s", source: .exactMath),
        MultiRegionHolidayConstant(name: "singleTrackCrossingClearanceSec", value: 60, unit: "s", source: .gameDefault),
        MultiRegionHolidayConstant(name: "dwellBloatStartPermille", value: 1_000, unit: "permille", source: .exactMath),
        MultiRegionHolidayConstant(name: "dwellBloatSaturationPermille", value: 2_200, unit: "permille", source: .gameDefault),
        MultiRegionHolidayConstant(name: "dwellBloatMinSec", value: 15, unit: "s", source: .gameDefault),
        MultiRegionHolidayConstant(name: "dwellBloatMaxSec", value: 90, unit: "s", source: .gameDefault),
        MultiRegionHolidayConstant(name: "minimumMaintenanceWindowMinutes", value: 240, unit: "min", source: .gameDefault),
        MultiRegionHolidayConstant(name: "secondsPerMinute", value: 60, unit: "s", source: .exactMath),
        MultiRegionHolidayConstant(name: "minutesPerDay", value: 1_440, unit: "min", source: .exactMath),
    ]

    static let modes: [MultiRegionHolidayModeRule] = [
        MultiRegionHolidayModeRule(mode: .weekdayNormal, region: nil, title: "平日基準", reliefQuotaPermille: 1_000, overnightPolicy: .regularClose, lastTrainExtensionMinutes: 0, source: .exactMath),
        MultiRegionHolidayModeRule(mode: .weekendRegular, region: nil, title: "一般週末", reliefQuotaPermille: 500, overnightPolicy: .regularClose, lastTrainExtensionMinutes: 0, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .twLunarNewYear, region: .taiwan, title: "台灣春節返鄉尖峰", reliefQuotaPermille: 1_000, overnightPolicy: .extendLastTrain, lastTrainExtensionMinutes: 30, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .twThreeDayHoliday, region: .taiwan, title: "台灣中秋與三天連假", reliefQuotaPermille: 800, overnightPolicy: .regularClose, lastTrainExtensionMinutes: 0, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .hkLunarNewYearOvernight, region: .hongKong, title: "香港除夕通宵", reliefQuotaPermille: 800, overnightPolicy: .overnightLoop, lastTrainExtensionMinutes: 0, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .hkTyphoonSignal8, region: .hongKong, title: "香港八號風球", reliefQuotaPermille: 0, overnightPolicy: .regularClose, lastTrainExtensionMinutes: 0, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .tokyoObonGoldenWeek, region: .tokyo, title: "東京黃金週與盂蘭盆歸省", reliefQuotaPermille: 1_000, overnightPolicy: .regularClose, lastTrainExtensionMinutes: 0, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .tokyoMajorEventSurge, region: .tokyo, title: "東京大型展會與花火大會", reliefQuotaPermille: 1_000, overnightPolicy: .extendLastTrain, lastTrainExtensionMinutes: 45, source: .gameDefault),
        MultiRegionHolidayModeRule(mode: .kansaiShogatsuFestival, region: .kansai, title: "關西正月參拜與祇園祭", reliefQuotaPermille: 900, overnightPolicy: .overnightLoop, lastTrainExtensionMinutes: 0, source: .gameDefault),
    ]

    static let classes: [MultiRegionHolidayClassRule] = [
        MultiRegionHolidayClassRule(serviceClass: .highSpeedRail, title: "高鐵／新幹線", recoveryFactorPermille: 1_200, source: .gameDefault),
        MultiRegionHolidayClassRule(serviceClass: .conventionalLimitedExpress, title: "台鐵幹線／在來線特急", recoveryFactorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayClassRule(serviceClass: .commuterLocal, title: "通勤區間車／在來線普通", recoveryFactorPermille: 800, source: .gameDefault),
        MultiRegionHolidayClassRule(serviceClass: .urbanMetro, title: "地下鐵／港鐵地底段", recoveryFactorPermille: 700, source: .gameDefault),
        MultiRegionHolidayClassRule(serviceClass: .openAirLightRail, title: "露天輕鐵／新交通", recoveryFactorPermille: 600, source: .gameDefault),
        MultiRegionHolidayClassRule(serviceClass: .ferry, title: "渡輪", recoveryFactorPermille: 1_000, source: .gameDefault),
    ]

    /// Nine modes by six classes, mode by mode in `MultiRegionHolidayMode`
    /// order and class by class in `MultiRegionHolidayServiceClass` order.
    static let cells: [MultiRegionHolidayCell] = [
        MultiRegionHolidayCell(mode: .weekdayNormal, serviceClass: .highSpeedRail, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .exactMath),
        MultiRegionHolidayCell(mode: .weekdayNormal, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .exactMath),
        MultiRegionHolidayCell(mode: .weekdayNormal, serviceClass: .commuterLocal, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .exactMath),
        MultiRegionHolidayCell(mode: .weekdayNormal, serviceClass: .urbanMetro, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .exactMath),
        MultiRegionHolidayCell(mode: .weekdayNormal, serviceClass: .openAirLightRail, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .exactMath),
        MultiRegionHolidayCell(mode: .weekdayNormal, serviceClass: .ferry, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .exactMath),
        MultiRegionHolidayCell(mode: .weekendRegular, serviceClass: .highSpeedRail, ridershipPermille: 1_150, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .weekendRegular, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_100, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .weekendRegular, serviceClass: .commuterLocal, ridershipPermille: 700, serviceFloorPermille: 700, source: .gameDefault),
        MultiRegionHolidayCell(mode: .weekendRegular, serviceClass: .urbanMetro, ridershipPermille: 850, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .weekendRegular, serviceClass: .openAirLightRail, ridershipPermille: 900, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .weekendRegular, serviceClass: .ferry, ridershipPermille: 1_200, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twLunarNewYear, serviceClass: .highSpeedRail, ridershipPermille: 1_650, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twLunarNewYear, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_650, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twLunarNewYear, serviceClass: .commuterLocal, ridershipPermille: 820, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twLunarNewYear, serviceClass: .urbanMetro, ridershipPermille: 780, serviceFloorPermille: 750, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twLunarNewYear, serviceClass: .openAirLightRail, ridershipPermille: 800, serviceFloorPermille: 750, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twLunarNewYear, serviceClass: .ferry, ridershipPermille: 1_300, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twThreeDayHoliday, serviceClass: .highSpeedRail, ridershipPermille: 1_400, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twThreeDayHoliday, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_350, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twThreeDayHoliday, serviceClass: .commuterLocal, ridershipPermille: 850, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twThreeDayHoliday, serviceClass: .urbanMetro, ridershipPermille: 900, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twThreeDayHoliday, serviceClass: .openAirLightRail, ridershipPermille: 950, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .twThreeDayHoliday, serviceClass: .ferry, ridershipPermille: 1_250, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkLunarNewYearOvernight, serviceClass: .highSpeedRail, ridershipPermille: 1_100, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkLunarNewYearOvernight, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkLunarNewYearOvernight, serviceClass: .commuterLocal, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkLunarNewYearOvernight, serviceClass: .urbanMetro, ridershipPermille: 1_450, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkLunarNewYearOvernight, serviceClass: .openAirLightRail, ridershipPermille: 1_200, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkLunarNewYearOvernight, serviceClass: .ferry, ridershipPermille: 1_300, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkTyphoonSignal8, serviceClass: .highSpeedRail, ridershipPermille: 400, serviceFloorPermille: 500, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkTyphoonSignal8, serviceClass: .conventionalLimitedExpress, ridershipPermille: 400, serviceFloorPermille: 500, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkTyphoonSignal8, serviceClass: .commuterLocal, ridershipPermille: 400, serviceFloorPermille: 500, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkTyphoonSignal8, serviceClass: .urbanMetro, ridershipPermille: 450, serviceFloorPermille: 600, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkTyphoonSignal8, serviceClass: .openAirLightRail, ridershipPermille: 0, serviceFloorPermille: 0, source: .gameDefault),
        MultiRegionHolidayCell(mode: .hkTyphoonSignal8, serviceClass: .ferry, ridershipPermille: 0, serviceFloorPermille: 0, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoObonGoldenWeek, serviceClass: .highSpeedRail, ridershipPermille: 1_550, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoObonGoldenWeek, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_300, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoObonGoldenWeek, serviceClass: .commuterLocal, ridershipPermille: 750, serviceFloorPermille: 700, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoObonGoldenWeek, serviceClass: .urbanMetro, ridershipPermille: 800, serviceFloorPermille: 750, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoObonGoldenWeek, serviceClass: .openAirLightRail, ridershipPermille: 900, serviceFloorPermille: 800, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoObonGoldenWeek, serviceClass: .ferry, ridershipPermille: 1_100, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoMajorEventSurge, serviceClass: .highSpeedRail, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoMajorEventSurge, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoMajorEventSurge, serviceClass: .commuterLocal, ridershipPermille: 1_100, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoMajorEventSurge, serviceClass: .urbanMetro, ridershipPermille: 2_200, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoMajorEventSurge, serviceClass: .openAirLightRail, ridershipPermille: 1_500, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .tokyoMajorEventSurge, serviceClass: .ferry, ridershipPermille: 1_300, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .highSpeedRail, ridershipPermille: 1_350, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .conventionalLimitedExpress, ridershipPermille: 1_300, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .commuterLocal, ridershipPermille: 1_150, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .urbanMetro, ridershipPermille: 1_200, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .openAirLightRail, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),
        MultiRegionHolidayCell(mode: .kansaiShogatsuFestival, serviceClass: .ferry, ridershipPermille: 1_000, serviceFloorPermille: 1_000, source: .gameDefault),
    ]

    static let scenarios: [MultiRegionHolidayScenario] = [
        MultiRegionHolidayScenario(id: "S01", title: "台灣春節台鐵東部幹線加開受單線間隔封頂", region: .taiwan, mode: .twLunarNewYear),
        MultiRegionHolidayScenario(id: "S02", title: "台灣高鐵連假 12 車編組備車極限", region: .taiwan, mode: .twThreeDayHoliday),
        MultiRegionHolidayScenario(id: "S03", title: "台灣春節高鐵返鄉加班全數滿足", region: .taiwan, mode: .twLunarNewYear),
        MultiRegionHolidayScenario(id: "S04", title: "台灣春節通勤區間車減班", region: .taiwan, mode: .twLunarNewYear),
        MultiRegionHolidayScenario(id: "S05", title: "香港八號風球露天輕鐵與渡輪停駛", region: .hongKong, mode: .hkTyphoonSignal8),
        MultiRegionHolidayScenario(id: "S06", title: "香港八號風球港鐵地底段縮班保底", region: .hongKong, mode: .hkTyphoonSignal8),
        MultiRegionHolidayScenario(id: "S07", title: "香港除夕通宵接續清晨首班", region: .hongKong, mode: .hkLunarNewYearOvernight),
        MultiRegionHolidayScenario(id: "S08", title: "東京大型展會單廊道 2,200‰ 湧入與直通折返上限", region: .tokyo, mode: .tokyoMajorEventSurge),
        MultiRegionHolidayScenario(id: "S09", title: "東京黃金週新幹線加班受閉塞間隔封頂", region: .tokyo, mode: .tokyoObonGoldenWeek),
        MultiRegionHolidayScenario(id: "S10", title: "關西正月參拜備車不足由鄰廠補齊", region: .kansai, mode: .kansaiShogatsuFestival),
        MultiRegionHolidayScenario(id: "S11", title: "關西正月參拜鄰廠也不足而截班", region: .kansai, mode: .kansaiShogatsuFestival),
        MultiRegionHolidayScenario(id: "S12", title: "平日與一般週末基準", region: nil, mode: nil),
    ]

    /// 花東線 single-track sections (decision 1510's local run times,
    /// 吉安 to 東竹).
    static let eastCorridorSingleSectionsSec = [1_080, 1_200, 720, 1_320, 1_440, 900]

    static let standardCases: [MultiRegionHolidayStandardCase] = [
        MultiRegionHolidayStandardCase(id: "C01", scenario: "S12", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .weekdayNormal, serviceClass: .commuterLocal, trackKind: .doubleTrack, signalledHeadwaySec: 180, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 12, baseLoadPermille: 900, spareConsistsAvailable: 2, neighborLoanConsists: 0, terminalTurnbackSlots: 2, affectedStops: 10, lastTrainMinute: 1_440, firstTrainMinute: 330), expected: "weekdayNormal/commuterLocal ridership=1000 planned=12 requested=0 granted=0 bottleneck=demandMet headwayCap=8@180s turnback=2 spare=2+0 borrowed=0 unmet=0 load=900 dwell=+0s buffer=0min close=regularClose@24:00 window=330"),
        MultiRegionHolidayStandardCase(id: "C02", scenario: "S12", input: MultiRegionHolidayCaseInput(region: .kansai, mode: .weekendRegular, serviceClass: .commuterLocal, trackKind: .doubleTrack, signalledHeadwaySec: 150, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 10, baseLoadPermille: 950, spareConsistsAvailable: 2, neighborLoanConsists: 0, terminalTurnbackSlots: 2, affectedStops: 10, lastTrainMinute: 1_470, firstTrainMinute: 300), expected: "weekendRegular/commuterLocal ridership=700 planned=7 requested=0 granted=0 bottleneck=demandMet headwayCap=17@150s turnback=2 spare=2+0 borrowed=0 unmet=0 load=950 dwell=+0s buffer=0min close=regularClose@24:30 window=270"),
        MultiRegionHolidayStandardCase(id: "C03", scenario: "S01", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .twLunarNewYear, serviceClass: .conventionalLimitedExpress, trackKind: .singleTrack, signalledHeadwaySec: 0, singleTrackSectionRunSec: [1_080, 1_200, 720, 1_320, 1_440, 900], windowSec: 21_600, baseTrains: 5, baseLoadPermille: 950, spareConsistsAvailable: 6, neighborLoanConsists: 0, terminalTurnbackSlots: 4, affectedStops: 8, lastTrainMinute: 1_380, firstTrainMinute: 300), expected: "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=2 bottleneck=blockHeadway headwayCap=2@3000s turnback=4 spare=6+0 borrowed=0 unmet=2 load=1120 dwell=+22s buffer=3min close=lateClose@23:33(+33) window=327"),
        MultiRegionHolidayStandardCase(id: "C04", scenario: "S01", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .twLunarNewYear, serviceClass: .conventionalLimitedExpress, trackKind: .singleTrack, signalledHeadwaySec: 0, singleTrackSectionRunSec: [1_080, 1_200, 720, 1_320, 1_440, 900], windowSec: 21_600, baseTrains: 5, baseLoadPermille: 950, spareConsistsAvailable: 1, neighborLoanConsists: 0, terminalTurnbackSlots: 4, affectedStops: 8, lastTrainMinute: 1_380, firstTrainMinute: 300), expected: "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=1 bottleneck=spareConsists headwayCap=2@3000s turnback=4 spare=1+0 borrowed=0 unmet=3 load=1307 dwell=+34s buffer=5min close=lateClose@23:35(+35) window=325"),
        MultiRegionHolidayStandardCase(id: "C05", scenario: "S02", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .twThreeDayHoliday, serviceClass: .highSpeedRail, trackKind: .doubleTrack, signalledHeadwaySec: 240, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 8, baseLoadPermille: 900, spareConsistsAvailable: 3, neighborLoanConsists: 0, terminalTurnbackSlots: 6, affectedStops: 6, lastTrainMinute: 1_440, firstTrainMinute: 360), expected: "twThreeDayHoliday/highSpeedRail ridership=1400 planned=8 requested=4 granted=3 bottleneck=spareConsists headwayCap=7@240s turnback=6 spare=3+0 borrowed=0 unmet=1 load=917 dwell=+0s buffer=0min close=regularClose@24:00 window=360"),
        MultiRegionHolidayStandardCase(id: "C06", scenario: "S03", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .twLunarNewYear, serviceClass: .highSpeedRail, trackKind: .doubleTrack, signalledHeadwaySec: 240, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 8, baseLoadPermille: 900, spareConsistsAvailable: 8, neighborLoanConsists: 0, terminalTurnbackSlots: 6, affectedStops: 6, lastTrainMinute: 1_440, firstTrainMinute: 360), expected: "twLunarNewYear/highSpeedRail ridership=1650 planned=8 requested=6 granted=6 bottleneck=demandMet headwayCap=7@240s turnback=6 spare=8+0 borrowed=0 unmet=0 load=849 dwell=+0s buffer=0min close=lateClose@24:30(+30) window=330"),
        MultiRegionHolidayStandardCase(id: "C07", scenario: "S04", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .twLunarNewYear, serviceClass: .commuterLocal, trackKind: .doubleTrack, signalledHeadwaySec: 180, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 12, baseLoadPermille: 900, spareConsistsAvailable: 2, neighborLoanConsists: 0, terminalTurnbackSlots: 2, affectedStops: 10, lastTrainMinute: 1_440, firstTrainMinute: 330), expected: "twLunarNewYear/commuterLocal ridership=820 planned=10 requested=0 granted=0 bottleneck=demandMet headwayCap=10@180s turnback=2 spare=2+0 borrowed=0 unmet=0 load=886 dwell=+0s buffer=0min close=lateClose@24:30(+30) window=300"),
        MultiRegionHolidayStandardCase(id: "C08", scenario: "S05", input: MultiRegionHolidayCaseInput(region: .hongKong, mode: .hkTyphoonSignal8, serviceClass: .openAirLightRail, trackKind: .doubleTrack, signalledHeadwaySec: 180, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 15, baseLoadPermille: 2_000, spareConsistsAvailable: 30, neighborLoanConsists: 10, terminalTurnbackSlots: 30, affectedStops: 20, lastTrainMinute: 1_470, firstTrainMinute: 330), expected: "hkTyphoonSignal8/openAirLightRail suspended ridership=0 planned=0 granted=0 close=suspended"),
        MultiRegionHolidayStandardCase(id: "C09", scenario: "S05", input: MultiRegionHolidayCaseInput(region: .hongKong, mode: .hkTyphoonSignal8, serviceClass: .ferry, trackKind: .doubleTrack, signalledHeadwaySec: 600, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 4, baseLoadPermille: 1_200, spareConsistsAvailable: 3, neighborLoanConsists: 0, terminalTurnbackSlots: 3, affectedStops: 2, lastTrainMinute: 1_410, firstTrainMinute: 390), expected: "hkTyphoonSignal8/ferry suspended ridership=0 planned=0 granted=0 close=suspended"),
        MultiRegionHolidayStandardCase(id: "C10", scenario: "S06", input: MultiRegionHolidayCaseInput(region: .hongKong, mode: .hkTyphoonSignal8, serviceClass: .urbanMetro, trackKind: .doubleTrack, signalledHeadwaySec: 120, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 20, baseLoadPermille: 800, spareConsistsAvailable: 4, neighborLoanConsists: 0, terminalTurnbackSlots: 8, affectedStops: 12, lastTrainMinute: 1_500, firstTrainMinute: 360), expected: "hkTyphoonSignal8/urbanMetro ridership=450 planned=12 requested=0 granted=0 bottleneck=demandMet headwayCap=18@120s turnback=8 spare=4+0 borrowed=0 unmet=0 load=600 dwell=+0s buffer=0min close=regularClose@25:00 window=300"),
        MultiRegionHolidayStandardCase(id: "C11", scenario: "S07", input: MultiRegionHolidayCaseInput(region: .hongKong, mode: .hkLunarNewYearOvernight, serviceClass: .urbanMetro, trackKind: .doubleTrack, signalledHeadwaySec: 120, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 24, baseLoadPermille: 850, spareConsistsAvailable: 4, neighborLoanConsists: 0, terminalTurnbackSlots: 8, affectedStops: 12, lastTrainMinute: 1_500, firstTrainMinute: 360), expected: "hkLunarNewYearOvernight/urbanMetro ridership=1450 planned=24 requested=9 granted=4 bottleneck=spareConsists headwayCap=6@120s turnback=8 spare=4+0 borrowed=0 unmet=5 load=1057 dwell=+18s buffer=3min close=overnightLoop@30:00 window=0"),
        MultiRegionHolidayStandardCase(id: "C12", scenario: "S08", input: MultiRegionHolidayCaseInput(region: .tokyo, mode: .tokyoMajorEventSurge, serviceClass: .urbanMetro, trackKind: .doubleTrack, signalledHeadwaySec: 180, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 12, baseLoadPermille: 900, spareConsistsAvailable: 10, neighborLoanConsists: 0, terminalTurnbackSlots: 3, affectedStops: 6, lastTrainMinute: 1_470, firstTrainMinute: 300), expected: "tokyoMajorEventSurge/urbanMetro ridership=2200 planned=12 requested=15 granted=3 bottleneck=turnbackSlots headwayCap=8@180s turnback=3 spare=10+0 borrowed=0 unmet=12 load=1584 dwell=+51s buffer=4min close=lateCloseCapped@25:00(+30/49) window=240"),
        MultiRegionHolidayStandardCase(id: "C13", scenario: "S09", input: MultiRegionHolidayCaseInput(region: .tokyo, mode: .tokyoObonGoldenWeek, serviceClass: .highSpeedRail, trackKind: .doubleTrack, signalledHeadwaySec: 210, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 15, baseLoadPermille: 900, spareConsistsAvailable: 6, neighborLoanConsists: 0, terminalTurnbackSlots: 4, affectedStops: 4, lastTrainMinute: 1_440, firstTrainMinute: 360), expected: "tokyoObonGoldenWeek/highSpeedRail ridership=1550 planned=15 requested=9 granted=2 bottleneck=blockHeadway headwayCap=2@210s turnback=4 spare=6+0 borrowed=0 unmet=7 load=1231 dwell=+29s buffer=3min close=lateClose@24:03(+3) window=357"),
        MultiRegionHolidayStandardCase(id: "C14", scenario: "S10", input: MultiRegionHolidayCaseInput(region: .kansai, mode: .kansaiShogatsuFestival, serviceClass: .commuterLocal, trackKind: .doubleTrack, signalledHeadwaySec: 150, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 14, baseLoadPermille: 950, spareConsistsAvailable: 1, neighborLoanConsists: 2, terminalTurnbackSlots: 4, affectedStops: 10, lastTrainMinute: 1_470, firstTrainMinute: 300), expected: "kansaiShogatsuFestival/commuterLocal ridership=1150 planned=14 requested=3 granted=3 bottleneck=demandMet headwayCap=10@150s turnback=4 spare=1+2 borrowed=2 unmet=0 load=900 dwell=+0s buffer=0min close=overnightLoop@29:00 window=0"),
        MultiRegionHolidayStandardCase(id: "C15", scenario: "S11", input: MultiRegionHolidayCaseInput(region: .kansai, mode: .kansaiShogatsuFestival, serviceClass: .urbanMetro, trackKind: .doubleTrack, signalledHeadwaySec: 150, singleTrackSectionRunSec: [], windowSec: 3_600, baseTrains: 16, baseLoadPermille: 950, spareConsistsAvailable: 1, neighborLoanConsists: 1, terminalTurnbackSlots: 4, affectedStops: 10, lastTrainMinute: 1_470, firstTrainMinute: 300), expected: "kansaiShogatsuFestival/urbanMetro ridership=1200 planned=16 requested=4 granted=2 bottleneck=spareConsists headwayCap=8@150s turnback=4 spare=1+1 borrowed=1 unmet=2 load=1014 dwell=+15s buffer=2min close=overnightLoop@29:00 window=0"),
        MultiRegionHolidayStandardCase(id: "C16", scenario: "S01", input: MultiRegionHolidayCaseInput(region: .taiwan, mode: .twLunarNewYear, serviceClass: .conventionalLimitedExpress, trackKind: .singleTrack, signalledHeadwaySec: 0, singleTrackSectionRunSec: [1_080, 1_200, 720, 1_320, 1_440, 900], windowSec: 21_600, baseTrains: 5, baseLoadPermille: 950, spareConsistsAvailable: 2, neighborLoanConsists: 0, terminalTurnbackSlots: 4, affectedStops: 8, lastTrainMinute: 1_380, firstTrainMinute: 300), expected: "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=2 bottleneck=blockHeadway headwayCap=2@3000s turnback=4 spare=2+0 borrowed=0 unmet=2 load=1120 dwell=+22s buffer=3min close=lateClose@23:33(+33) window=327"),
    ]

    static func constant(_ name: String) -> Int {
        constants.first { $0.name == name }?.value ?? 0
    }

    static func modeRule(_ mode: MultiRegionHolidayMode) -> MultiRegionHolidayModeRule? {
        modes.first { $0.mode == mode }
    }

    static func cell(_ mode: MultiRegionHolidayMode, _ serviceClass: MultiRegionHolidayServiceClass) -> MultiRegionHolidayCell? {
        cells.first { $0.mode == mode && $0.serviceClass == serviceClass }
    }

    static func classRule(_ serviceClass: MultiRegionHolidayServiceClass) -> MultiRegionHolidayClassRule? {
        classes.first { $0.serviceClass == serviceClass }
    }
}
