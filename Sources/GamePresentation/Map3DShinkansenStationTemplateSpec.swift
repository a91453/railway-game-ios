import Foundation

// MARK: - Decision 1482: SHINKANSEN-PASSING-STATION-3D-TEMPLATES

/// Decision 1482: the templates the 3D map builds the Tōkaidō and San'yō
/// Shinkansen's middle stations from, instead of a model of each: 11 on
/// the Tōkaidō (JR Central), 10 on the San'yō (JR West), and Okayama and
/// Hiroshima as the reference prototype of a large island-platform stop.
/// Pure values, no renderer: ``Map3DShinkansenStationGeometryBuilder``
/// turns an entry into boxes in the station kit's space (metres, +x along
/// the platforms, +y across them, +z up, the ground at z 0), so Linux
/// tests can check every station.
///
/// Colours are written as ARGB (`0xAARRGGBB`) and named after the
/// ``Map3DPalette`` colour each one is (the comment beside it), so this
/// file needs no palette symbol; ``ShinkansenStationLiveryPalette/rgb(_:)``
/// gives the `0xRRGGBB` the palette is written in.
enum Map3DShinkansenStationTemplateSpec {
    /// Every template, the Tōkaidō's from Tokyo, then the San'yō's from
    /// Shin-Osaka.
    static let all: [ShinkansenStationTemplateEntry] = [
        // Tōkaidō Shinkansen (JR Central): the middle stations.
        row("tokaido-odawara", 1, "小田原", "小田原", "Odawara", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .medium, landmark: "odawara-castle"),
        row("tokaido-atami", 2, "熱海", "熱海", "Atami", .jrCentralTokaido, .twoSideTunnelBracketedAllStop, height: 7.5, canopy: .cantilever, portals: .bothEnds, pending: false, concourse: .small, landmark: "atami-onsen-hillside"),
        row("tokaido-mishima", 3, "三島", "三島", "Mishima", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, variant: .threeTrackRefugeVariant, pending: false, concourse: .medium, landmark: "rakujuen-spring-garden"),
        row("tokaido-shin-fuji", 4, "新富士", "新富士", "Shin-Fuji", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "mt-fuji-backdrop"),
        row("tokaido-shizuoka", 5, "靜岡", "静岡", "Shizuoka", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .large, landmark: "sunpu-castle-park"),
        row("tokaido-kakegawa", 6, "掛川", "掛川", "Kakegawa", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "kakegawa-castle"),
        row("tokaido-hamamatsu", 7, "濱松", "浜松", "Hamamatsu", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .large, landmark: "act-city-tower"),
        row("tokaido-toyohashi", 8, "豐橋", "豊橋", "Toyohashi", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .medium, landmark: "toyohashi-ekimae-tram"),
        row("tokaido-mikawa-anjo", 9, "三河安城", "三河安城", "Mikawa-Anjō", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "nishi-mikawa-farmland"),
        row("tokaido-gifu-hashima", 10, "岐阜羽島", "岐阜羽島", "Gifu-Hashima", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "nobi-plain-paddies"),
        row("tokaido-maibara", 11, "米原", "米原", "Maibara", .jrCentralTokaido, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .medium, landmark: "ibuki-snow-belt"),
        // San'yō Shinkansen (JR West): the middle stations, and Okayama and
        // Hiroshima as the large island-platform reference prototype.
        row("sanyo-shin-kobe", 1, "新神戶", "新神戸", "Shin-Kobe", .jrWestSanyo, .twoSideTunnelBracketedAllStop, height: 12.0, canopy: .fullSpanVault, portals: .bothEnds, pending: false, concourse: .medium, landmark: "rokko-tunnel-nunobiki-falls"),
        row("sanyo-nishi-akashi", 2, "西明石", "西明石", "Nishi-Akashi", .jrWestSanyo, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "harima-coast-plain"),
        row("sanyo-himeji", 3, "姬路", "姫路", "Himeji", .jrWestSanyo, .mixedIslandSideThreeTrackTwoPassThrough, height: 10.5, canopy: .butterfly, portals: .none, pending: false, concourse: .medium, landmark: "himeji-castle-axis"),
        row("sanyo-aioi", 4, "相生", "相生", "Aioi", .jrWestSanyo, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "aioi-bay-shipyard"),
        row("sanyo-okayama", 5, "岡山", "岡山", "Okayama", .jrWestSanyo, .twoIslandFourTrackAllStop, height: 9.5, canopy: .butterfly, portals: .none, pending: false, concourse: .large, landmark: "okayama-castle-korakuen"),
        row("sanyo-shin-kurashiki", 6, "新倉敷", "新倉敷", "Shin-Kurashiki", .jrWestSanyo, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "kurashiki-bikan-gateway"),
        row("sanyo-fukuyama", 7, "福山", "福山", "Fukuyama", .jrWestSanyo, .twoSideTwoPassThrough, height: 13.5, canopy: .cantilever, portals: .none, pending: false, concourse: .medium, landmark: "fukuyama-castle"),
        row("sanyo-shin-onomichi", 8, "新尾道", "新尾道", "Shin-Onomichi", .jrWestSanyo, .twoSideTwoPassThrough, height: 11.0, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "onomichi-hills"),
        row("sanyo-mihara", 9, "三原", "三原", "Mihara", .jrWestSanyo, .twoSideTwoPassThrough, height: 12.0, canopy: .cantilever, portals: .none, pending: true, concourse: .medium, landmark: "mihara-castle-ruins"),
        row("sanyo-higashi-hiroshima", 10, "東廣島", "東広島", "Higashi-Hiroshima", .jrWestSanyo, .twoSideTwoPassThrough, height: 9.5, canopy: .cantilever, portals: .none, pending: false, concourse: .small, landmark: "kamo-plateau"),
        row("sanyo-hiroshima", 11, "廣島", "広島", "Hiroshima", .jrWestSanyo, .twoIslandFourTrackAllStop, height: 9.5, canopy: .butterfly, portals: .none, pending: false, tram: true, concourse: .large, landmark: "hiroshima-minamoa-2f-tram"),
        row("sanyo-shin-iwakuni", 12, "新岩國", "新岩国", "Shin-Iwakuni", .jrWestSanyo, .mixedIslandSideThreeTrackTwoPassThrough, height: 9.5, canopy: .butterfly, portals: .none, pending: false, concourse: .small, landmark: "kintaikyo-gateway"),
    ]

    /// The number of templates on each corridor (Okayama and Hiroshima
    /// counted on the San'yō).
    static let expectedCounts: [ShinkansenCorridorOperator: Int] = [.jrCentralTokaido: 11, .jrWestSanyo: 12]

    /// The template `id`, if there is one.
    static func entry(id: String) -> ShinkansenStationTemplateEntry? {
        all.first { $0.id == id }
    }

    /// The templates on `corridor`, in station order.
    static func entries(on corridor: ShinkansenCorridorOperator) -> [ShinkansenStationTemplateEntry] {
        all.filter { $0.corridorOperator == corridor }.sorted { $0.sequence < $1.sequence }
    }

    /// The templates of `topology`, in catalogue order.
    static func entries(with topology: ShinkansenStationTopology) -> [ShinkansenStationTemplateEntry] {
        all.filter { $0.topology == topology }
    }

    /// What is wrong with the catalogue: repeated ids, a corridor's count
    /// or station order, and each entry's own problems. Empty when sound.
    static func problems(of entries: [ShinkansenStationTemplateEntry] = Map3DShinkansenStationTemplateSpec.all) -> [String] {
        var found: [String] = []
        var seen = Set<String>()
        for entry in entries {
            if !seen.insert(entry.id).inserted { found.append("\(entry.id): id repeated") }
            found += entry.problems()
        }
        for corridor in ShinkansenCorridorOperator.allCases {
            let sequences = entries.filter { $0.corridorOperator == corridor }.map(\.sequence).sorted()
            if sequences.count != expectedCounts[corridor] {
                found.append("\(corridor.rawValue): \(sequences.count) templates, expected \(expectedCounts[corridor] ?? 0)")
            }
            if sequences != Array(1..<(sequences.count + 1)) {
                found.append("\(corridor.rawValue): station order is not 1…\(sequences.count)")
            }
        }
        return found
    }

    private static func row(_ id: String, _ sequence: Int, _ zhName: String, _ jaName: String, _ enName: String,
                            _ corridor: ShinkansenCorridorOperator, _ topology: ShinkansenStationTopology,
                            height: Double, canopy: ShinkansenCanopyStyle,
                            portals: ShinkansenTunnelPortalArrangement,
                            variant: ShinkansenTopologyVariant = .standard,
                            pending: Bool, tram: Bool = false,
                            concourse: ShinkansenConcourseClass,
                            landmark: String) -> ShinkansenStationTemplateEntry {
        ShinkansenStationTemplateEntry(
            id: id, sequence: sequence, zhName: zhName, jaName: jaName, enName: enName,
            corridorOperator: corridor, topology: topology, topologyVariant: variant,
            viaductHeightMeters: height,
            platformLengthMeters: ShinkansenStationDimensions.sixteenCarPlatformLength,
            canopyStyle: canopy, tunnelPortals: portals,
            passingTrackVerificationPending: pending, elevatedTramLinkReserved: tram,
            concourseClass: concourse, landmarkTag: landmark,
            dimensions: ShinkansenStationDimensions.standard(concourse: concourse))
    }
}

// MARK: - The kinds

/// Which company's corridor a station is on: its band colour and palette.
enum ShinkansenCorridorOperator: String, CaseIterable, Codable, Hashable, Sendable {
    /// JR Central's Tōkaidō Shinkansen (Tokyo–Shin-Osaka).
    case jrCentralTokaido
    /// JR West's San'yō Shinkansen (Shin-Osaka–Hakata).
    case jrWestSanyo

    var livery: ShinkansenStationLiveryPalette {
        switch self {
        case .jrCentralTokaido: .jrCentral
        case .jrWestSanyo: .jrWest
        }
    }
}

/// The four track and platform arrangements of the templates.
enum ShinkansenStationTopology: String, CaseIterable, Codable, Hashable, Sendable {
    /// Two side platforms on the outer tracks, two through tracks in the
    /// middle: four tracks (the standard elevated passing station).
    case twoSideTwoPassThrough
    /// Two side platforms, no through track, a tunnel at each end: two
    /// tracks (Atami, Shin-Kobe).
    case twoSideTunnelBracketedAllStop
    /// One side and one island platform on three stopping tracks, two
    /// through tracks in the middle: five tracks (Himeji, Shin-Iwakuni).
    case mixedIslandSideThreeTrackTwoPassThrough
    /// Two island platforms on four stopping tracks, no through track
    /// (the large-station prototype: Okayama, Hiroshima).
    case twoIslandFourTrackAllStop

    var stoppingTrackCount: Int {
        switch self {
        case .twoSideTwoPassThrough: 2
        case .twoSideTunnelBracketedAllStop: 2
        case .mixedIslandSideThreeTrackTwoPassThrough: 3
        case .twoIslandFourTrackAllStop: 4
        }
    }

    var passThroughTrackCount: Int {
        switch self {
        case .twoSideTwoPassThrough, .mixedIslandSideThreeTrackTwoPassThrough: 2
        case .twoSideTunnelBracketedAllStop, .twoIslandFourTrackAllStop: 0
        }
    }

    var trackCount: Int { stoppingTrackCount + passThroughTrackCount }

    var sidePlatformCount: Int {
        switch self {
        case .twoSideTwoPassThrough, .twoSideTunnelBracketedAllStop: 2
        case .mixedIslandSideThreeTrackTwoPassThrough: 1
        case .twoIslandFourTrackAllStop: 0
        }
    }

    var islandPlatformCount: Int {
        switch self {
        case .twoSideTwoPassThrough, .twoSideTunnelBracketedAllStop: 0
        case .mixedIslandSideThreeTrackTwoPassThrough: 1
        case .twoIslandFourTrackAllStop: 2
        }
    }

    var platformCount: Int { sidePlatformCount + islandPlatformCount }
}

/// A note on a station whose real track layout differs from its
/// topology's in a way the template does not draw.
enum ShinkansenTopologyVariant: String, CaseIterable, Codable, Hashable, Sendable {
    case standard
    /// Mishima: one platform road is a third refuge track; drawn as the
    /// standard four-track passing station until the layout is surveyed.
    case threeTrackRefugeVariant
}

/// The platform roofs.
enum ShinkansenCanopyStyle: String, CaseIterable, Codable, Hashable, Sendable {
    /// A flat roof over each platform on one row of columns (a side
    /// platform's along its back, an island's down its middle).
    case cantilever
    /// Each platform's roof two wings over a lower gutter on its middle
    /// row of columns.
    case butterfly
    /// One roof over every platform and track, its crown raised, on a row
    /// of columns at each outer platform's back.
    case fullSpanVault
}

/// Tunnel portals at the station's ends.
enum ShinkansenTunnelPortalArrangement: String, CaseIterable, Codable, Hashable, Sendable {
    case none
    case bothEnds

    var hasPortals: Bool { self == .bothEnds }
}

/// The size of the concourse under the viaduct.
enum ShinkansenConcourseClass: String, CaseIterable, Codable, Hashable, Sendable {
    case small, medium, large

    /// Along the platforms, metres.
    var length: Double {
        switch self {
        case .small: 48
        case .medium: 64
        case .large: 120
        }
    }

    /// Across the platforms, metres.
    var depth: Double {
        switch self {
        case .small: 16
        case .medium: 20
        case .large: 28
        }
    }
}

// MARK: - Dimensions

/// The engineering numbers of a template, metres. The defaults are the
/// standard elevated Shinkansen station; ``problems()`` checks each
/// against its allowed range.
struct ShinkansenStationDimensions: Codable, Hashable, Sendable {
    /// Standard gauge.
    var trackGauge: Double = 1.435
    /// Between the two main lines' centres (and the two through tracks').
    var trackCenterSpacing: Double = 4.30
    /// Between a through track and the stopping track beside it.
    var passToStopTrackSpacing: Double = 4.60
    /// From a stopping track's centre to its platform's edge: half the
    /// structure gauge at platform height.
    var structureGaugeHalfWidth: Double = 1.725
    var trackSlabHalfWidth: Double = 1.5
    var trackSlabThickness: Double = 0.20
    var railHeight: Double = 0.15
    /// Platform top over the rail top (the Shinkansen's high platform).
    var platformHeightAboveRail: Double = 1.25
    var sidePlatformWidth: Double = 6.5
    var islandPlatformWidth: Double = 10.5
    var soundBarrierHeight: Double = 2.3
    var pierSpacing: Double = 27.0
    /// Between the AC 25 kV overhead line's portal frames.
    var catenaryPortalSpacing: Double = 45.0
    /// Contact wire over the rail top.
    var contactWireHeight: Double = 5.0
    var concourseLength: Double = 64
    var concourseDepth: Double = 20
    /// How far the yellow warning strip stands above the platform top.
    var warningStripLift: Double = 0.02
    /// From a platform's end to the middle of the tunnel portal beyond it.
    var portalOffset: Double = 20.0
    /// The viaduct beyond each platform end where there is no portal.
    var approachLength: Double = 20.0

    static let trackGaugeMeters = 1.435
    static let minimumTrackCenterSpacing = 4.30
    static let structureGaugeHalfWidthRange: ClosedRange<Double> = 1.70...1.75
    static let standardViaductDeckHeight = 9.5
    static let viaductDeckHeightRange: ClosedRange<Double> = 7.5...14.0
    /// A 16-car N700S or N700A is about 404.7 m; the platform keeps a margin.
    static let sixteenCarTrainLength = 404.7
    static let sixteenCarPlatformLength = 410.0
    static let sidePlatformWidthRange: ClosedRange<Double> = 5.5...7.5
    static let islandPlatformWidthRange: ClosedRange<Double> = 9.0...12.0
    static let platformHeightAboveRailMeters = 1.25
    static let soundBarrierHeightRange: ClosedRange<Double> = 2.0...2.6
    static let pierSpacingRange: ClosedRange<Double> = 24.0...30.0
    static let catenaryPortalSpacingRange: ClosedRange<Double> = 40.0...50.0
    static let contactWireHeightMeters = 5.0
    static let minimumWarningStripLift = 0.02
    /// Faces of the same direction closer than this must not overlap.
    static let minimumCoplanarOffset = 0.015

    /// The standard numbers with `concourse`'s size.
    static func standard(concourse: ShinkansenConcourseClass) -> ShinkansenStationDimensions {
        var dimensions = ShinkansenStationDimensions()
        dimensions.concourseLength = concourse.length
        dimensions.concourseDepth = concourse.depth
        return dimensions
    }

    /// Each number outside its range. Empty when sound.
    func problems() -> [String] {
        let tolerance = 1e-9
        var found: [String] = []
        func check(_ ok: Bool, _ what: String) {
            if !ok { found.append(what) }
        }
        check(abs(trackGauge - Self.trackGaugeMeters) < tolerance, "trackGauge \(trackGauge) is not \(Self.trackGaugeMeters)")
        check(trackCenterSpacing >= Self.minimumTrackCenterSpacing - tolerance, "trackCenterSpacing \(trackCenterSpacing) below \(Self.minimumTrackCenterSpacing)")
        check(passToStopTrackSpacing >= Self.minimumTrackCenterSpacing - tolerance, "passToStopTrackSpacing \(passToStopTrackSpacing) below \(Self.minimumTrackCenterSpacing)")
        check(Self.structureGaugeHalfWidthRange.contains(structureGaugeHalfWidth), "structureGaugeHalfWidth \(structureGaugeHalfWidth) outside 1.70…1.75")
        check(trackSlabHalfWidth > 0 && trackSlabHalfWidth < structureGaugeHalfWidth, "trackSlabHalfWidth \(trackSlabHalfWidth) reaches the platform edge")
        check(trackSlabThickness > 0 && railHeight > 0, "track slab and rail must have height")
        check(abs(platformHeightAboveRail - Self.platformHeightAboveRailMeters) < tolerance, "platformHeightAboveRail \(platformHeightAboveRail) is not 1.25")
        check(Self.sidePlatformWidthRange.contains(sidePlatformWidth), "sidePlatformWidth \(sidePlatformWidth) outside 5.5…7.5")
        check(Self.islandPlatformWidthRange.contains(islandPlatformWidth), "islandPlatformWidth \(islandPlatformWidth) outside 9.0…12.0")
        check(Self.soundBarrierHeightRange.contains(soundBarrierHeight), "soundBarrierHeight \(soundBarrierHeight) outside 2.0…2.6")
        check(Self.pierSpacingRange.contains(pierSpacing), "pierSpacing \(pierSpacing) outside 24.0…30.0")
        check(Self.catenaryPortalSpacingRange.contains(catenaryPortalSpacing), "catenaryPortalSpacing \(catenaryPortalSpacing) outside 40.0…50.0")
        check(abs(contactWireHeight - Self.contactWireHeightMeters) < tolerance, "contactWireHeight \(contactWireHeight) is not 5.0")
        check(concourseLength > 0 && concourseDepth > 0, "concourse must have a size")
        check(warningStripLift >= Self.minimumWarningStripLift - tolerance, "warningStripLift \(warningStripLift) below 0.02")
        check(portalOffset > 2 && approachLength > 2, "portalOffset and approachLength must clear the platform end")
        return found
    }
}

// MARK: - Colours

/// A corridor's colours, ARGB (`0xAARRGGBB`, alpha always FF). The 3D
/// map draws no letters: the name boards are blocks of the corridor's
/// band colour on white.
struct ShinkansenStationLiveryPalette: Codable, Hashable, Sendable {
    var viaductConcrete: UInt32
    var soundBarrier: UInt32
    var trackSlab: UInt32
    var rail: UInt32
    var platformSurface: UInt32
    var warningStrip: UInt32
    var platformFence: UInt32
    var canopyRoof: UInt32
    var canopySteel: UInt32
    var catenarySteel: UInt32
    var contactWire: UInt32
    var concourseWall: UInt32
    var concourseGlassNight: UInt32
    var canopyLightNight: UInt32
    var portalConcrete: UInt32
    var hillside: UInt32
    var nameBoard: UInt32
    var corridorBand: UInt32

    // Each colour is the Map3DPalette colour of the same role:
    // viaductConcrete concrete, soundBarrier hall walls (#DADCDD),
    // trackSlab ballast, rail rail, platformSurface platform,
    // warningStrip platformEdge, platformFence railTop, canopyRoof roof
    // (JR Central) or tankSteel (JR West), canopySteel and catenarySteel
    // steel, contactWire dark, concourseWall terrazzo, the two night
    // lights tunnelLamp, portalConcrete portal, hillside embankment,
    // nameBoard tile white (#EDEFF0). The bands are the companies' own:
    // JR Central's orange #FF7F00 and JR West's blue #0072BC.

    /// The Tōkaidō's: JR Central's orange band.
    static let jrCentral = ShinkansenStationLiveryPalette(
        viaductConcrete: 0xFFCFCBC2,
        soundBarrier: 0xFFDADCDD,
        trackSlab: 0xFF7E786D,
        rail: 0xFF6E7379,
        platformSurface: 0xFFDCD6C8,
        warningStrip: 0xFFF2C94C,
        platformFence: 0xFFC9CED4,
        canopyRoof: 0xFFC4C8D6,
        canopySteel: 0xFF8A9099,
        catenarySteel: 0xFF8A9099,
        contactWire: 0xFF2B2F36,
        concourseWall: 0xFFE3DCCB,
        concourseGlassNight: 0xFFFFE2A6,
        canopyLightNight: 0xFFFFE2A6,
        portalConcrete: 0xFF8B9096,
        hillside: 0xFF9DB07E,
        nameBoard: 0xFFEDEFF0,
        corridorBand: 0xFFFF7F00
    )

    /// The San'yō's: JR West's blue band.
    static let jrWest = ShinkansenStationLiveryPalette(
        viaductConcrete: 0xFFCFCBC2,
        soundBarrier: 0xFFDADCDD,
        trackSlab: 0xFF7E786D,
        rail: 0xFF6E7379,
        platformSurface: 0xFFDCD6C8,
        warningStrip: 0xFFF2C94C,
        platformFence: 0xFFC9CED4,
        canopyRoof: 0xFFC8CDD2,
        canopySteel: 0xFF8A9099,
        catenarySteel: 0xFF8A9099,
        contactWire: 0xFF2B2F36,
        concourseWall: 0xFFE3DCCB,
        concourseGlassNight: 0xFFFFE2A6,
        canopyLightNight: 0xFFFFE2A6,
        portalConcrete: 0xFF8B9096,
        hillside: 0xFF9DB07E,
        nameBoard: 0xFFEDEFF0,
        corridorBand: 0xFF0072BC
    )

    /// Every colour, in declaration order.
    var allColors: [UInt32] {
        [viaductConcrete, soundBarrier, trackSlab, rail, platformSurface, warningStrip, platformFence,
         canopyRoof, canopySteel, catenarySteel, contactWire, concourseWall, concourseGlassNight,
         canopyLightNight, portalConcrete, hillside, nameBoard, corridorBand]
    }

    /// `argb` without its alpha: the `0xRRGGBB` ``Map3DPalette`` is written in.
    static func rgb(_ argb: UInt32) -> UInt32 {
        argb & 0x00FFFFFF
    }
}

// MARK: - The entry

/// One station's template.
struct ShinkansenStationTemplateEntry: Codable, Hashable, Sendable {
    let id: String
    /// The station's place on its corridor (1 the nearest Tokyo on the
    /// Tōkaidō, the nearest Shin-Osaka on the San'yō), counting only the
    /// templates.
    let sequence: Int
    let zhName: String
    let jaName: String
    let enName: String
    let corridorOperator: ShinkansenCorridorOperator
    let topology: ShinkansenStationTopology
    let topologyVariant: ShinkansenTopologyVariant
    /// The viaduct deck's top over the ground.
    let viaductHeightMeters: Double
    let platformLengthMeters: Double
    let canopyStyle: ShinkansenCanopyStyle
    let tunnelPortals: ShinkansenTunnelPortalArrangement
    /// Whether the station's through tracks are still to be checked
    /// against a track plan (Mihara).
    let passingTrackVerificationPending: Bool
    /// Hiroshima: the 2025 station building (minamoa) and the tram's
    /// second-floor entry, a place kept for them in the concourse.
    let elevatedTramLinkReserved: Bool
    let concourseClass: ShinkansenConcourseClass
    /// The landmark or setting the station is known by, for whoever
    /// places scenery next to it.
    let landmarkTag: String
    let dimensions: ShinkansenStationDimensions

    var livery: ShinkansenStationLiveryPalette { corridorOperator.livery }

    /// Okayama and Hiroshima: the large-station reference prototype.
    var isLargeReferencePrototype: Bool { topology == .twoIslandFourTrackAllStop }

    /// What is wrong with this entry. Empty when sound.
    func problems() -> [String] {
        var found = dimensions.problems().map { "\(id): \($0)" }
        if id.isEmpty || zhName.isEmpty || jaName.isEmpty || enName.isEmpty || landmarkTag.isEmpty {
            found.append("\(id): a name or the landmark tag is empty")
        }
        if sequence < 1 { found.append("\(id): sequence \(sequence) below 1") }
        if !ShinkansenStationDimensions.viaductDeckHeightRange.contains(viaductHeightMeters) {
            found.append("\(id): viaduct height \(viaductHeightMeters) outside 7.5…14.0")
        }
        if platformLengthMeters < ShinkansenStationDimensions.sixteenCarPlatformLength {
            found.append("\(id): platform \(platformLengthMeters) m shorter than 410 m")
        }
        if abs(dimensions.concourseLength - concourseClass.length) > 1e-9 || abs(dimensions.concourseDepth - concourseClass.depth) > 1e-9 {
            found.append("\(id): concourse size is not its class's")
        }
        if (topology == .twoSideTunnelBracketedAllStop) != tunnelPortals.hasPortals {
            found.append("\(id): tunnel portals only, and always, at a tunnel-bracketed station")
        }
        if passingTrackVerificationPending && topology.passThroughTrackCount == 0 {
            found.append("\(id): no through track to verify")
        }
        if elevatedTramLinkReserved && !isLargeReferencePrototype {
            found.append("\(id): the tram link is kept only at a large station")
        }
        for color in livery.allColors where color >> 24 != 0xFF {
            found.append("\(id): colour \(String(color, radix: 16)) is not opaque")
        }
        return found
    }
}
