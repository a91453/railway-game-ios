import GameCore

// Decision 2229: the lines Hong Kong's and Rovaniemi's maps sell, for the
// build catalog (``rg_world_catalog_count``) of a game on them.
//
// They are the lines GamePresentation has on sale there
// (`GameSession.buyableRealLines`: those of `RealBranchLine.overseasLines`
// whose runs the map pack holds), in its order, with the pack's stations,
// colours and headways. Written out here because this target does not read
// the map packs (decision 1117); `OverseasLineCatalogTests` holds them to
// GamePresentation's answer.
//
// Finland's lines come with the trains the purchase on iOS brings. Hong Kong's
// come with fewer where that many stand in each other's way on this
// catalog's plainer track, which has no sidings: the tests say which.

/// Hong Kong's six lines on sale, then Rovaniemi's two.
let overseasLineCatalog: [CatalogLineSpec] = hongKongLineCatalog + rovaniemiLineCatalog

let hongKongLineCatalog: [CatalogLineSpec] = [
    CatalogLineSpec(
        key: "hkmtr:TCL", code: "TCL", name: "東涌綫", colorRgb: 0xF7943E,
        isElevated: true, isLightRail: false, elevationMetres: 18,
        trainType: .b, carsPerTrain: 2, initialTrains: 6, defaultHeadwayMinutes: 6,
        stops: [
            CatalogStopSpec(name: "香港", latitude: 22.284918, longitude: 114.158304, demandKind: .office, dailyTrips: 89_974),
            CatalogStopSpec(name: "九龍", latitude: 22.304966, longitude: 114.161507, demandKind: .residential, dailyTrips: 23_371),
            CatalogStopSpec(name: "奧運", latitude: 22.31764, longitude: 114.160154, demandKind: .residential, dailyTrips: 52_383),
            CatalogStopSpec(name: "南昌", latitude: 22.326144, longitude: 114.153598, demandKind: .residential, dailyTrips: 38_745),
            CatalogStopSpec(name: "茘景", latitude: 22.348284, longitude: 114.125984, demandKind: .residential, dailyTrips: 24_538),
            CatalogStopSpec(name: "青衣", latitude: 22.358386, longitude: 114.107431, demandKind: .residential, dailyTrips: 44_382),
            CatalogStopSpec(name: "欣澳", latitude: 22.33182, longitude: 114.028894, demandKind: .residential, dailyTrips: 49),
            CatalogStopSpec(name: "東涌", latitude: 22.289158, longitude: 113.941405, demandKind: .residential, dailyTrips: 17_226),
        ],
        keepsRight: false, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
    CatalogLineSpec(
        key: "hkmtr:AEL", code: "AEL", name: "機場快綫", colorRgb: 0x00888A,
        isElevated: true, isLightRail: false, elevationMetres: 28,
        trainType: .b, carsPerTrain: 2, initialTrains: 4, defaultHeadwayMinutes: 10,
        stops: [
            CatalogStopSpec(name: "香港", latitude: 22.285016, longitude: 114.158366, demandKind: .office, dailyTrips: 88_008),
            CatalogStopSpec(name: "九龍", latitude: 22.304947, longitude: 114.161553, demandKind: .residential, dailyTrips: 25_224),
            CatalogStopSpec(name: "青衣", latitude: 22.358341, longitude: 114.107421, demandKind: .residential, dailyTrips: 43_869),
            CatalogStopSpec(name: "機場", latitude: 22.315889, longitude: 113.936558, demandKind: .office, dailyTrips: 2_381, headingDegrees: 310),
            CatalogStopSpec(name: "博覽館", latitude: 22.321997, longitude: 113.942219, demandKind: .office, dailyTrips: 630, headingDegrees: 77),
        ],
        keepsRight: false, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
    CatalogLineSpec(
        key: "hkmtr:EAL_LMC", code: "LMC", name: "東鐵綫（落馬洲）", colorRgb: 0x53B7E8,
        isElevated: false, isLightRail: false, elevationMetres: -24,
        trainType: .b, carsPerTrain: 2, initialTrains: 2, defaultHeadwayMinutes: 8,
        stops: [
            CatalogStopSpec(name: "上水", latitude: 22.501124, longitude: 114.12805, demandKind: .residential, dailyTrips: 36_973),
            CatalogStopSpec(name: "落馬洲", latitude: 22.514375, longitude: 114.065685, demandKind: .civic, dailyTrips: 33),
        ],
        keepsRight: false, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
    CatalogLineSpec(
        key: "hkmtr:TKL_LHP", code: "LHP", name: "將軍澳綫（康城）", colorRgb: 0x7D499D,
        isElevated: false, isLightRail: false, elevationMetres: -24,
        trainType: .b, carsPerTrain: 2, initialTrains: 2, defaultHeadwayMinutes: 6,
        stops: [
            CatalogStopSpec(name: "將軍澳", latitude: 22.307442, longitude: 114.259946, demandKind: .residential, dailyTrips: 60_994),
            CatalogStopSpec(name: "康城", latitude: 22.295511, longitude: 114.268799, demandKind: .residential, dailyTrips: 19_487),
        ],
        keepsRight: false, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
    CatalogLineSpec(
        key: "hkmtr:SIL", code: "SIL", name: "南港島綫", colorRgb: 0xB6BD00,
        isElevated: false, isLightRail: false, elevationMetres: -24,
        trainType: .b, carsPerTrain: 2, initialTrains: 4, defaultHeadwayMinutes: 3,
        stops: [
            CatalogStopSpec(name: "金鐘", latitude: 22.27836, longitude: 114.166098, demandKind: .office, dailyTrips: 57_166),
            CatalogStopSpec(name: "海洋公園", latitude: 22.248658, longitude: 114.174374, demandKind: .residential, dailyTrips: 3_838, headingDegrees: 215),
            CatalogStopSpec(name: "黃竹坑", latitude: 22.247823, longitude: 114.167527, demandKind: .office, dailyTrips: 5_147),
            CatalogStopSpec(name: "利東", latitude: 22.241871, longitude: 114.156105, demandKind: .residential, dailyTrips: 24_096),
            CatalogStopSpec(name: "海怡半島", latitude: 22.242347, longitude: 114.149089, demandKind: .residential, dailyTrips: 20_058),
        ],
        keepsRight: false, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
    CatalogLineSpec(
        key: "hkmtr:DRL", code: "DRL", name: "迪士尼綫", colorRgb: 0xF173AC,
        isElevated: false, isLightRail: false, elevationMetres: 0,
        trainType: .b, carsPerTrain: 2, initialTrains: 2, defaultHeadwayMinutes: 10,
        stops: [
            CatalogStopSpec(name: "迪士尼", latitude: 22.315538, longitude: 114.045142, demandKind: .scenic, dailyTrips: 1_033),
            CatalogStopSpec(name: "欣澳", latitude: 22.331704, longitude: 114.029038, demandKind: .office, dailyTrips: 44),
        ],
        isAtGrade: true, keepsRight: false, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
]

let rovaniemiLineCatalog: [CatalogLineSpec] = [
    CatalogLineSpec(
        key: "vr:KJA", code: "KJA", name: "凱米耶爾維線", colorRgb: 0x3FA535,
        isElevated: false, isLightRail: false, elevationMetres: 0,
        trainType: nil, carsPerTrain: 2, initialTrains: 3, defaultHeadwayMinutes: 60,
        stops: [
            CatalogStopSpec(name: "羅瓦涅米", latitude: 66.498014, longitude: 25.705335, demandKind: .residential, dailyTrips: 3_228),
            CatalogStopSpec(name: "米西", latitude: 66.617959, longitude: 26.687584, demandKind: .residential, dailyTrips: 7),
            CatalogStopSpec(name: "凱米耶爾維", latitude: 66.724271, longitude: 27.40377, demandKind: .residential, dailyTrips: 352),
        ],
        isAtGrade: true, isStateTrack: true, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
    CatalogLineSpec(
        key: "vr:MUL", code: "MUL", name: "羅瓦涅米—穆羅拉", colorRgb: 0x1E6B3A,
        isElevated: false, isLightRail: false, elevationMetres: 0,
        trainType: nil, carsPerTrain: 2, initialTrains: 4, defaultHeadwayMinutes: 60,
        stops: [
            CatalogStopSpec(name: "羅瓦涅米", latitude: 66.498014, longitude: 25.705335, demandKind: .residential, dailyTrips: 3_228),
            CatalogStopSpec(name: "穆羅拉", latitude: 66.370776, longitude: 25.375003, demandKind: .residential, dailyTrips: 272),
        ],
        isAtGrade: true, isStateTrack: true, trackOffsetMetres: 60, hasTwoPlatformEnds: true, longestCurveReachMetres: 1_500
    ),
]
