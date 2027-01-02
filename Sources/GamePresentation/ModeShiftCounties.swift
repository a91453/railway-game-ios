import GameCore

// Decision 332: how many of a pair's trips at most take a scooter or a car
// instead under the realistic rule, by the county or city a real-world
// map starts in.
//
// Ministry of Transportation and Communications, Department of
// Statistics, 2024 National Travel Survey (113 年民眾日常使用運具狀況調查,
// summary analysis of June 2025), table 4: the private motor vehicles'
// share of trips by the county or city people live in, 2024
// (data.gov.tw dataset 6248, Open Government Data License, version 1.0;
// credited in `DataSourceCredits`). Written here rather than bundled as a
// file: 22 numbers the app need not read at launch.

public enum ModeShiftCounties {
    /// Table 4's 2024 column, in thousandths, by county or city.
    public static let shares: [String: Int64] = [
        "臺北市": 370, "基隆市": 545, "新北市": 548, "桃園市": 731,
        "連江縣": 743, "金門縣": 804, "宜蘭縣": 805, "高雄市": 812,
        "新竹市": 814, "臺中市": 816, "新竹縣": 822, "澎湖縣": 826,
        "苗栗縣": 836, "花蓮縣": 841, "臺南市": 851, "嘉義市": 853,
        "嘉義縣": 857, "雲林縣": 864, "臺東縣": 867, "南投縣": 872,
        "屏東縣": 888, "彰化縣": 891,
    ]

    /// The realistic rule's cap for a whole-Taiwan game
    /// (``GameLauncher/startWholeTaiwan()``, decision 2599): Taipei City's
    /// share from table 4 (`370`, matching a four-tile start in Taipei), so
    /// urban metro networks on the island-wide map are not hit by the rural-
    /// weighted national average (`720`) while a world carries one cap.
    public static let wholeTaiwanCap: Int64 = shares["臺北市"] ?? ModeShift.nationalShare

    /// The realistic rule's cap for a new game round `anchor`: the share
    /// of the county or city it is in, or the national one
    /// (``ModeShift/nationalShare``) on a blank map, abroad, at sea or
    /// without the place names.
    public static func cap(at anchor: GeoAnchor?, in names: PlaceNames?) -> Int64 {
        guard let anchor, let names else { return ModeShift.nationalShare }
        let point = RealRailways.Coordinate(latitude: anchor.latitudeDegrees, longitude: anchor.longitudeDegrees)
        return names.county(containing: point).flatMap { shares[$0] } ?? ModeShift.nationalShare
    }

    /// The realistic rule's cap for an overseas map
    /// (``GameLauncher/startOverseasMap(_:wholeMap:start:)``, decision 2599).
    ///
    /// Overseas travel-survey datasets (Hong Kong, Japan, Finland) are not
    /// yet bundled or credited in ``DataSourceCredits``, so every overseas
    /// map intentionally stays on ``ModeShift/nationalShare`` (`720`) until
    /// an official regional survey is added, credited and balanced.
    public static func cap(for city: OverseasMap) -> Int64 {
        switch city {
        case .hongKong, .rovaniemi, .fukuoka, .kansai, .tokyo:
            ModeShift.nationalShare
        }
    }
}
