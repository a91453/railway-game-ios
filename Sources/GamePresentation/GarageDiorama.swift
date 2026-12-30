import Foundation
import GameCore

/// Decision 1087 (`REF-GARAGE-DIORAMA`): living miniature 3D dioramas for
/// the train garage, built purely from ``Map3DPalette`` colours and
/// ``Map3DMesh`` procedural geometry (zero external textures, zero extra
/// render passes).
///
/// Six signature miniature settings frame the trains on display, and an
/// automatic matcher picks the most fitting setting for the featured train
/// across Taiwan, Japan, Hong Kong and Finland while letting the player
/// freely swap backdrops for photography.
public enum GarageDiorama {
    /// The six handcrafted miniature 3D backdrops available in the garage.
    public enum Theme: String, CaseIterable, Identifiable, Hashable, Sendable {
        /// South-Link coastal viaduct with Pacific water, stepped cliff and red lookout rail.
        case duoliangCoast
        /// High-mountain cypress forest with timber trestle accents and wayside shelter.
        case alishanForest
        /// Pingxi-style old street with shophouses flanking the rails, stone creek bridge and warm lanterns.
        case shifenOldStreet
        /// Contemporary elevated station viaduct with island platform, canopy and city greenway.
        case modernViaduct
        /// Elevated Japanese high-speed viaduct framed by blossom groves and a snow-capped distant peak.
        case japanShinkansen
        /// Nordic snowfield with frosted pines, frozen lake and timber station house.
        case nordicSnow

        public var id: String { rawValue }

        /// SF Symbol representing this diorama in the garage picker strip.
        public var symbol: String {
            switch self {
            case .duoliangCoast: "water.waves"
            case .alishanForest: "tree.fill"
            case .shifenOldStreet: "building.2.fill"
            case .modernViaduct: "tram.fill"
            case .japanShinkansen: "sparkles"
            case .nordicSnow: "snowflake"
            }
        }

        /// Short trilingual title for the diorama pill selector.
        public func name(in language: DisplayLanguage) -> String {
            switch (self, language) {
            case (.duoliangCoast, .english): "Duoliang Coast"
            case (.duoliangCoast, .traditionalChinese): "多良海岸"
            case (.duoliangCoast, .japanese): "多良海岸"
            case (.alishanForest, .english): "Alishan Forest"
            case (.alishanForest, .traditionalChinese): "阿里山林鐵"
            case (.alishanForest, .japanese): "阿里山森林"
            case (.shifenOldStreet, .english): "Shifen Street"
            case (.shifenOldStreet, .traditionalChinese): "十分老街"
            case (.shifenOldStreet, .japanese): "十分老街"
            case (.modernViaduct, .english): "Modern Viaduct"
            case (.modernViaduct, .traditionalChinese): "現代高架"
            case (.modernViaduct, .japanese): "現代高架駅"
            case (.japanShinkansen, .english): "Sakura Viaduct"
            case (.japanShinkansen, .traditionalChinese): "日本櫻道"
            case (.japanShinkansen, .japanese): "桜の高架橋"
            case (.nordicSnow, .english): "Nordic Snow"
            case (.nordicSnow, .traditionalChinese): "北歐雪原"
            case (.nordicSnow, .japanese): "北欧の雪原"
            }
        }

        /// One-line trilingual atmosphere subtitle shown in the garage badge.
        public func subtitle(in language: DisplayLanguage) -> String {
            switch (self, language) {
            case (.duoliangCoast, .english): "Pacific viaduct, stepped coast cliff & red lookout rail"
            case (.duoliangCoast, .traditionalChinese): "太平洋海岸高架橋、層疊山崖與紅欄杆觀景台"
            case (.duoliangCoast, .japanese): "太平洋を望む高架橋と赤い展望手すり"
            case (.alishanForest, .english): "Mountain cypress grove, timber trestle & wayside shelter"
            case (.alishanForest, .traditionalChinese): "高聳檜木林、木構棧橋與山間小候車亭"
            case (.alishanForest, .japanese): "ヒノキ林と木造トレッスル、山間の待合所"
            case (.shifenOldStreet, .english): "Trackside old street, stone creek bridge & glowing lanterns"
            case (.shifenOldStreet, .traditionalChinese): "火車門前過的老街騎樓、溪谷橋台與暖黃天燈"
            case (.shifenOldStreet, .japanese): "線路脇の古い街並みと渓谷橋、灯るランタン"
            case (.modernViaduct, .english): "Elevated double-track deck, platform canopy & city park"
            case (.modernViaduct, .traditionalChinese): "現代高架橋面、流線月台雨棚與城市綠帶"
            case (.modernViaduct, .japanese): "高架ホームと大屋根、都会のグリーンベルト"
            case (.japanShinkansen, .english): "High-speed viaduct, spring blossom trees & distant peak"
            case (.japanShinkansen, .traditionalChinese): "新幹線高架、春櫻樹叢與遠方覆雪名山"
            case (.japanShinkansen, .japanese): "新幹線高架と桜並木、雪を頂く遠山"
            case (.nordicSnow, .english): "Frosted pine woods, icy lake & red timber polar station"
            case (.nordicSnow, .traditionalChinese): "覆雪針葉松林、結冰湖面與北歐紅木小站"
            case (.nordicSnow, .japanese): "雪化粧の針葉樹林と氷湖、赤い木造駅舎"
            }
        }
    }

    /// The player's diorama selector state: either automatic per-train matching
    /// or a specific chosen theme.
    public enum Choice: Equatable, Hashable, Identifiable, Sendable {
        case auto
        case theme(Theme)

        public static let allCases: [Choice] = [.auto] + Theme.allCases.map(Choice.theme)

        public var id: String {
            switch self {
            case .auto: "auto"
            case .theme(let theme): theme.rawValue
            }
        }

        public var symbol: String {
            switch self {
            case .auto: "wand.and.stars"
            case .theme(let theme): theme.symbol
            }
        }

        public func name(in language: DisplayLanguage) -> String {
            switch self {
            case .auto:
                switch language {
                case .english: "Auto"
                case .traditionalChinese: "自動配景"
                case .japanese: "自動"
                }
            case .theme(let theme):
                theme.name(in: language)
            }
        }

        /// Resolves this choice to a concrete theme for `keys`.
        public func resolved(for keys: [String]) -> Theme {
            switch self {
            case .auto: GarageDiorama.recommended(for: keys)
            case .theme(let theme): theme
            }
        }
    }

    // MARK: - Automatic matching

    /// Recommends the signature diorama for a single train `key`.
    public static func recommended(forKey key: String) -> Theme {
        switch key {
        case "ALISHAN", Map3DAlishanEvi.key, "STEAM", "SUMMER":
            return .alishanForest
        case "dieselRailcar", "dieselExpress", "BLUE":
            return .shifenOldStreet
        case Map3DN700S.key, Map3DN700A.key, Map3DSeries700.key, Map3DN700SKamome.key,
             Map3DKyushu800.key, Map3DKyushu885.key, Map3DKyushu787.key, Map3DKyushuN700.key,
             Map3DKeikyuNew1000.key, Map3DFukuokaAirportLine.key, Map3DKumamotoTram.key:
            return .japanShinkansen
        case "highSpeed", Map3DN700ST.key:
            return .modernViaduct
        default:
            break
        }
        guard let entry = Map3DShowcase.entry(key) else { return .modernViaduct }
        switch entry.category {
        case .taiwanRailway: return .duoliangCoast
        case .highSpeed, .metro, .lightRail, .hongKong: return .modernViaduct
        case .japan: return .japanShinkansen
        case .finland: return .nordicSnow
        case .other: return .modernViaduct
        }
    }

    /// Recommends a diorama for the currently displayed trains (keyed off the
    /// first featured train in the garage).
    public static func recommended(for keys: [String]) -> Theme {
        guard let first = keys.first else { return .duoliangCoast }
        return recommended(forKey: first)
    }

    // MARK: - Procedural 3D diorama builder

    /// How far the diorama ground extends around the trains, in metres.
    static let margin: Float = 56
    /// Maximum decorative span along x so even a single 1-car train has a
    /// complete miniature diorama around it.
    static let minimumLength: Float = 96

    /// Builds a complete `Map3DScene.Chunk` containing the tracks under `rows`
    /// plus the selected procedural miniature diorama.
    public static func ground(_ rows: [Map3DShowcase.Row], theme: Theme) -> Map3DScene.Chunk {
        var mesh = Map3DMesh()
        let longest = max(rows.map(\.length).max() ?? 40, minimumLength)
        let across = Float(max(rows.count - 1, 0)) * Map3DShowcase.rowSpacing
        let minX = -longest - margin
        let maxX = margin
        let minZ = -margin
        let maxZ = across + margin

        // Theme base ground & signature miniature scenery.
        switch theme {
        case .duoliangCoast:
            buildDuoliangCoast(&mesh, rows: rows, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, across: across)
        case .alishanForest:
            buildAlishanForest(&mesh, rows: rows, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, across: across)
        case .shifenOldStreet:
            buildShifenOldStreet(&mesh, rows: rows, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, across: across)
        case .modernViaduct:
            buildModernViaduct(&mesh, rows: rows, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, across: across)
        case .japanShinkansen:
            buildJapanShinkansen(&mesh, rows: rows, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, across: across)
        case .nordicSnow:
            buildNordicSnow(&mesh, rows: rows, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, across: across)
        }

        // Standard tracks (ballast + gauge-accurate rails) under every displayed train.
        addTracks(&mesh, rows: rows, timberAccents: theme == .alishanForest)

        let count = mesh.indices.count
        let topHeight: Float = theme == .japanShinkansen ? 42 : 26
        return Map3DScene.Chunk(
            column: 0, row: 0, mesh: mesh, baseIndexCount: count,
            far: Map3DMesh(), farBoxes: [], close: Map3DMesh(), standIn: Map3DMesh(),
            shadows: Map3DMesh(), props: [],
            minimum: Map3DPoint(minX, -4, minZ),
            maximum: Map3DPoint(maxX, topHeight, maxZ),
            cityTops: Array(repeating: -.infinity, count: Map3DSeeThrough.cells * Map3DSeeThrough.cells),
            signs: [], coarse: false
        )
    }

    // MARK: - Tracks

    private static func addTracks(_ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row], timberAccents: Bool) {
        let ballast = Map3DPaint(.ballast, .tile(width: 5, height: 2.4))
        for row in rows {
            let gauge = Map3DShowcase.entry(row.key)?.gauge ?? 1.067
            let startX = row.tailX - 8
            let endX: Float = 8
            let line = [Map3DPoint(startX, Map3DShowcase.railTop, row.z), Map3DPoint(endX, Map3DShowcase.railTop, row.z)]
            mesh.addRibbon(
                along: line, width: Map3DScene.Builder.bedTop, lift: -Map3DScene.Builder.bedDrop, depth: 0.6,
                top: Map3DPalette.ballast, side: Map3DPalette.ballast, topPaint: ballast
            )
            let offset = (gauge + Map3DScene.Builder.railWidth) / 2
            for side: Float in [-1, 1] {
                mesh.addRibbon(
                    along: line, width: Map3DScene.Builder.railWidth, offset: side * offset, lift: 0,
                    depth: Map3DScene.Builder.railHeight, top: Map3DPalette.railTop, side: Map3DPalette.rail
                )
            }
            if timberAccents {
                // Wooden guard beams beside the forest track.
                let span = endX - startX
                let midX = (startX + endX) * 0.5
                for side: Float in [-1, 1] {
                    mesh.addBox(
                        base: Map3DPoint(midX, 0.02, row.z + side * 1.95),
                        forward: Map3DPoint(1, 0, 0), length: span, width: 0.28, height: 0.36,
                        top: Map3DPalette.timber, side: Map3DPalette.timber
                    )
                }
            }
        }
    }

    // MARK: - 1. Duoliang Coast (多良海岸)

    private static func buildDuoliangCoast(
        _ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row],
        minX: Float, maxX: Float, minZ: Float, maxZ: Float, across: Float
    ) {
        let coastZ = across + 5.5
        // Land base behind the seawall.
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: coastZ, y: 0, color: Map3DPalette.paved)

        // Pacific Ocean in front (+z side) with water shader tag.
        let waterStart = mesh.vertices.count
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: coastZ, maxZ: maxZ, y: -0.9, color: Map3DPalette.water)
        mesh.makeWater(from: waterStart)

        // Coastal seawall & viaduct coping along the ocean edge.
        let length = maxX - minX
        let midX = (minX + maxX) * 0.5
        mesh.addBox(
            base: Map3DPoint(midX, -1.2, coastZ - 0.8),
            forward: Map3DPoint(1, 0, 0), length: length, width: 2.2, height: 1.5,
            top: Map3DPalette.concrete, side: Map3DPalette.bridge
        )
        // Coastal viaduct piers stepping down into the water.
        var pierX = minX + 10
        while pierX < maxX - 8 {
            mesh.addBox(
                base: Map3DPoint(pierX, -1.6, coastZ + 0.7),
                forward: Map3DPoint(1, 0, 0), length: 1.8, width: 1.4, height: 1.6,
                top: Map3DPalette.concrete, side: Map3DPalette.portal
            )
            // Shoreline breakwater blocks.
            mesh.addBox(
                base: Map3DPoint(pierX + 4.5, -1.1, coastZ + 2.4),
                forward: Map3DPoint(1, 0, 0), length: 2.0, width: 1.8, height: 0.75,
                top: Map3DPalette.plaza, side: Map3DPalette.concrete
            )
            pierX += 14
        }

        // Signature red coastal railing along the oceanfront walkway.
        mesh.addBox(
            base: Map3DPoint(midX, 0.75, coastZ - 0.15),
            forward: Map3DPoint(1, 0, 0), length: length - 12, width: 0.14, height: 0.14,
            top: Map3DPalette.trainRed, side: Map3DPalette.trainRed
        )
        var postX = minX + 8
        while postX < maxX - 8 {
            mesh.addBox(
                base: Map3DPoint(postX, 0.25, coastZ - 0.15),
                forward: Map3DPoint(1, 0, 0), length: 0.14, width: 0.14, height: 0.65,
                top: Map3DPalette.trainRed, side: Map3DPalette.trainRed
            )
            postX += 4.5
        }

        // Stepped coastal mountain cliff behind the tracks (-z side).
        let cliffTiers: [(zOffset: Float, width: Float, height: Float, color: UInt32)] = [
            (-11, 10, 3.2, Map3DPalette.embankment),
            (-21, 14, 7.6, Map3DPalette.park),
            (-35, 18, 13.5, Map3DPalette.forestFloor),
            (-48, 16, 19.0, Map3DColor.shaded(Map3DPalette.crown, 0.85))
        ]
        for tier in cliffTiers {
            mesh.addBox(
                base: Map3DPoint(midX, 0, tier.zOffset),
                forward: Map3DPoint(1, 0, 0), length: length, width: tier.width, height: tier.height,
                top: tier.color, side: Map3DColor.shaded(tier.color, 0.86)
            )
        }

        // Duoliang lookout terrace with red rails and warm dusk/night lamps.
        mesh.addBox(
            base: Map3DPoint(-10, 3.2, -9.2),
            forward: Map3DPoint(1, 0, 0), length: 24, width: 4.5, height: 0.6,
            top: Map3DPalette.terrazzo, side: Map3DPalette.concrete
        )
        mesh.addBox(
            base: Map3DPoint(-10, 4.4, -7.1),
            forward: Map3DPoint(1, 0, 0), length: 24, width: 0.16, height: 0.18,
            top: Map3DPalette.trainRed, side: Map3DPalette.trainRed
        )
        for lampX: Float in [-20, -10, 0] {
            addLampPost(&mesh, at: Map3DPoint(lampX, 3.8, -7.4), height: 2.6)
        }

        // Coastal greenery on the stepped ridge.
        var treeX = minX + 12
        var idx = 0
        while treeX < maxX - 10 {
            let z: Float = idx.isMultiple(of: 2) ? -14.5 : -24.0
            let baseY: Float = idx.isMultiple(of: 2) ? 3.2 : 7.6
            addRoundTree(&mesh, at: Map3DPoint(treeX, baseY, z), scale: 1.0 + Float(idx % 3) * 0.25, crownColor: Map3DPalette.crown)
            treeX += 11
            idx += 1
        }
    }

    // MARK: - 2. Alishan Forest (阿里山林鐵)

    private static func buildAlishanForest(
        _ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row],
        minX: Float, maxX: Float, minZ: Float, maxZ: Float, across: Float
    ) {
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, y: 0, color: Map3DPalette.forestFloor)
        let length = maxX - minX
        let midX = (minX + maxX) * 0.5

        // Gentle terraced mountain ridge behind the rails (-z) and low mossy bank in front (+z).
        mesh.addBox(
            base: Map3DPoint(midX, 0, -14),
            forward: Map3DPoint(1, 0, 0), length: length, width: 12, height: 2.6,
            top: Map3DPalette.park, side: Map3DPalette.embankment
        )
        mesh.addBox(
            base: Map3DPoint(midX, 0, -29),
            forward: Map3DPoint(1, 0, 0), length: length, width: 20, height: 6.8,
            top: Map3DPalette.forestFloor, side: Map3DColor.shaded(Map3DPalette.embankment, 0.88)
        )
        mesh.addBox(
            base: Map3DPoint(midX, 0, across + 14),
            forward: Map3DPoint(1, 0, 0), length: length, width: 10, height: 1.0,
            top: Map3DPalette.embankment, side: Map3DPalette.forestFloor
        )

        // Wayside timber station shelter beside the featured train (-z side).
        let shelterBase = Map3DPoint(-12, 0, -6.2)
        mesh.addBox(
            base: shelterBase,
            forward: Map3DPoint(1, 0, 0), length: 14, width: 3.4, height: 0.45,
            top: Map3DPalette.timber, side: Map3DPalette.trunk
        )
        for postX: Float in [-17.5, -12, -6.5] {
            mesh.addBox(
                base: Map3DPoint(postX, 0.45, -7.2),
                forward: Map3DPoint(1, 0, 0), length: 0.28, width: 0.28, height: 3.1,
                top: Map3DPalette.trunk, side: Map3DPalette.trunk
            )
        }
        // Timber gable roof.
        mesh.addBox(
            base: Map3DPoint(-12, 3.5, -6.4),
            forward: Map3DPoint(1, 0, 0), length: 15.2, width: 4.2, height: 0.45,
            top: Map3DPalette.redBrick, side: Map3DPalette.timber
        )
        mesh.addBox(
            base: Map3DPoint(-12, 3.95, -6.4),
            forward: Map3DPoint(1, 0, 0), length: 14.2, width: 2.2, height: 0.55,
            top: Map3DPalette.redBrick, side: Map3DPalette.redBrick
        )
        // Warm station lantern under the eaves.
        mesh.addBox(
            base: Map3DPoint(-12, 2.9, -4.8),
            forward: Map3DPoint(1, 0, 0), length: 0.45, width: 0.45, height: 0.55,
            top: Map3DPalette.tunnelLamp, side: Map3DPalette.amberHeadlightPool
        )

        // Tall Alishan cypress trees forming a layered forest skyline.
        var x = minX + 8
        var i = 0
        while x < maxX - 6 {
            let backZ: Float = i.isMultiple(of: 2) ? -12.5 : -19.0
            let backY: Float = i.isMultiple(of: 2) ? 2.6 : 6.8
            addCypressTree(&mesh, at: Map3DPoint(x, backY, backZ), height: 8.5 + Float(i % 4) * 2.2, frosted: false)
            if i % 3 == 0 {
                addCypressTree(&mesh, at: Map3DPoint(x + 3.5, 6.8, -28.0), height: 12.0 + Float(i % 3) * 2.0, frosted: false)
            }
            // Low trees far in front so the camera view of the train stays clear.
            if i % 2 == 0 {
                addCypressTree(&mesh, at: Map3DPoint(x + 2, 1.0, across + 17.5), height: 5.0 + Float(i % 2) * 1.4, frosted: false)
            }
            x += 9.5
            i += 1
        }
    }

    // MARK: - 3. Shifen Old Street (十分老街)

    private static func buildShifenOldStreet(
        _ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row],
        minX: Float, maxX: Float, minZ: Float, maxZ: Float, across: Float
    ) {
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, y: 0, color: Map3DPalette.paved)
        let length = maxX - minX
        let midX = (minX + maxX) * 0.5

        // Trackside paved pedestrian walkways on both sides.
        mesh.addBox(
            base: Map3DPoint(midX, 0, -4.8),
            forward: Map3DPoint(1, 0, 0), length: length - 20, width: 3.4, height: 0.16,
            top: Map3DPalette.plaza, side: Map3DPalette.concrete
        )
        mesh.addBox(
            base: Map3DPoint(midX, 0, across + 4.8),
            forward: Map3DPoint(1, 0, 0), length: length - 20, width: 3.4, height: 0.16,
            top: Map3DPalette.plaza, side: Map3DPalette.concrete
        )

        // Creek stream crossing near the front end (+x side) with stone bridge abutments.
        let creekStart = mesh.vertices.count
        addGroundQuad(&mesh, minX: 14, maxX: 28, minZ: minZ, maxZ: maxZ, y: -0.45, color: Map3DPalette.water)
        mesh.makeWater(from: creekStart)
        for abutmentX: Float in [13.2, 28.8] {
            mesh.addBox(
                base: Map3DPoint(abutmentX, -0.6, across * 0.5),
                forward: Map3DPoint(1, 0, 0), length: 1.6, width: across + 12, height: 1.0,
                top: Map3DPalette.portal, side: Map3DPalette.redBrick
            )
        }

        // Row of Taiwanese shophouses along the back (-z) side of the street.
        let wallPalette: [UInt32] = [Map3DPalette.terrazzo, Map3DPalette.redBrick, Map3DPalette.plaza, Map3DPalette.concrete]
        let canopyPalette: [UInt32] = [Map3DPalette.canopy, Map3DPalette.trainRed, Map3DPalette.timber]
        var shopX: Float = -longestShopSpan(rows)
        var i = 0
        while shopX < 8 {
            let width: Float = 6.2
            let height: Float = 5.4 + Float(i % 3) * 1.4
            let wall = wallPalette[i % wallPalette.count]
            let canopy = canopyPalette[i % canopyPalette.count]
            // Main shophouse volume.
            mesh.addBox(
                base: Map3DPoint(shopX, 0.16, -9.8),
                forward: Map3DPoint(1, 0, 0), length: width - 0.3, width: 6.4, height: height,
                top: Map3DPalette.cityRoof, side: wall
            )
            // Arcade awning facing the track.
            mesh.addBox(
                base: Map3DPoint(shopX, 2.7, -6.2),
                forward: Map3DPoint(1, 0, 0), length: width - 0.5, width: 1.6, height: 0.26,
                top: canopy, side: canopy
            )
            // Glowing lantern hung beneath the awning.
            mesh.addBox(
                base: Map3DPoint(shopX, 2.15, -5.6),
                forward: Map3DPoint(1, 0, 0), length: 0.42, width: 0.42, height: 0.52,
                top: Map3DPalette.playerRoof, side: Map3DPalette.player
            )
            shopX += width
            i += 1
        }

        // Floating sky lanterns rising gently in the background sky.
        let lanternSpots: [(Float, Float, Float)] = [(-28, 9.5, -16), (-14, 12.0, -21), (-2, 10.5, -15), (9, 13.2, -19)]
        for (lx, ly, lz) in lanternSpots {
            mesh.addBox(
                base: Map3DPoint(lx, ly, lz),
                forward: Map3DPoint(1, 0, 0), length: 0.72, width: 0.72, height: 0.96,
                top: Map3DPalette.player, side: Map3DPalette.amberHeadlightPool
            )
        }

        // Green hill backdrop behind the old street.
        mesh.addBox(
            base: Map3DPoint(midX, 0, -32),
            forward: Map3DPoint(1, 0, 0), length: length, width: 22, height: 10.5,
            top: Map3DPalette.park, side: Map3DPalette.embankment
        )
    }

    private static func longestShopSpan(_ rows: [Map3DShowcase.Row]) -> Float {
        min(max((rows.map(\.length).max() ?? 60), 48), 110)
    }

    // MARK: - 4. Modern Viaduct (現代高架站)

    private static func buildModernViaduct(
        _ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row],
        minX: Float, maxX: Float, minZ: Float, maxZ: Float, across: Float
    ) {
        // City park greenway below.
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, y: -0.9, color: Map3DPalette.ground)
        let length = maxX - minX
        let midX = (minX + maxX) * 0.5

        // Elevated viaduct slab supporting all displayed rows.
        let deckWidth = across + 12.0
        let deckMidZ = across * 0.5
        mesh.addBox(
            base: Map3DPoint(midX, -0.9, deckMidZ),
            forward: Map3DPoint(1, 0, 0), length: length, width: deckWidth, height: 0.9,
            top: Map3DPalette.paved, side: Map3DPalette.concrete
        )
        // Acoustic parapet walls along front and back edges.
        for edgeZ in [deckMidZ - deckWidth * 0.5 + 0.35, deckMidZ + deckWidth * 0.5 - 0.35] {
            mesh.addBox(
                base: Map3DPoint(midX, 0, edgeZ),
                forward: Map3DPoint(1, 0, 0), length: length, width: 0.45, height: 1.05,
                top: Map3DPalette.tankSteel, side: Map3DPalette.concrete
            )
        }

        // Sleek station platform along the back (-z) side of the first track.
        let platLength = min(length * 0.6, 120)
        let platCenterX: Float = -platLength * 0.35
        mesh.addBox(
            base: Map3DPoint(platCenterX, 0, -4.4),
            forward: Map3DPoint(1, 0, 0), length: platLength, width: 4.2, height: 1.15,
            top: Map3DPalette.platform, side: Map3DPalette.concrete
        )
        // Yellow platform safety edge.
        mesh.addBox(
            base: Map3DPoint(platCenterX, 1.15, -2.42),
            forward: Map3DPoint(1, 0, 0), length: platLength, width: 0.24, height: 0.04,
            top: Map3DPalette.platformEdge, side: Map3DPalette.platformEdge
        )
        // Modern station canopy & steel columns.
        mesh.addBox(
            base: Map3DPoint(platCenterX, 4.8, -4.6),
            forward: Map3DPoint(1, 0, 0), length: platLength - 4, width: 4.8, height: 0.32,
            top: Map3DPalette.roof, side: Map3DPalette.canopy
        )
        var colX = platCenterX - platLength * 0.44
        while colX <= platCenterX + platLength * 0.44 {
            mesh.addBox(
                base: Map3DPoint(colX, 1.15, -5.2),
                forward: Map3DPoint(1, 0, 0), length: 0.4, width: 0.4, height: 3.65,
                top: Map3DPalette.steel, side: Map3DPalette.steel
            )
            // Illuminated overhead platform light strip.
            mesh.addBox(
                base: Map3DPoint(colX, 4.65, -4.0),
                forward: Map3DPoint(1, 0, 0), length: 2.4, width: 0.3, height: 0.14,
                top: Map3DPalette.tunnelLamp, side: Map3DPalette.tunnelLamp
            )
            colX += 14
        }

        // Urban trees & park strips beyond the viaduct.
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: -12, y: -0.85, color: Map3DPalette.yard)
        var treeX = minX + 12
        while treeX < maxX - 10 {
            addRoundTree(&mesh, at: Map3DPoint(treeX, -0.85, -18), scale: 1.25, crownColor: Map3DPalette.crown)
            treeX += 16
        }
    }

    // MARK: - 5. Japan Shinkansen Sakura Viaduct (日本櫻道)

    private static func buildJapanShinkansen(
        _ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row],
        minX: Float, maxX: Float, minZ: Float, maxZ: Float, across: Float
    ) {
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, y: -0.8, color: Map3DPalette.park)
        let length = maxX - minX
        let midX = (minX + maxX) * 0.5
        let deckWidth = across + 10.0
        let deckMidZ = across * 0.5

        // Crisp concrete Shinkansen viaduct deck & sound barriers.
        mesh.addBox(
            base: Map3DPoint(midX, -0.8, deckMidZ),
            forward: Map3DPoint(1, 0, 0), length: length, width: deckWidth, height: 0.8,
            top: Map3DPalette.concrete, side: Map3DPalette.tankSteel
        )
        for edgeZ in [deckMidZ - deckWidth * 0.5 + 0.3, deckMidZ + deckWidth * 0.5 - 0.3] {
            mesh.addBox(
                base: Map3DPoint(midX, 0, edgeZ),
                forward: Map3DPoint(1, 0, 0), length: length, width: 0.36, height: 1.15,
                top: Map3DPalette.sidewalk, side: Map3DPalette.tankSteel
            )
        }

        // Minimalist overhead catenary portals framing the high-speed track.
        var portalX = minX + 18
        while portalX < maxX - 14 {
            mesh.addBox(
                base: Map3DPoint(portalX, 0, deckMidZ - deckWidth * 0.5 + 0.6),
                forward: Map3DPoint(1, 0, 0), length: 0.32, width: 0.32, height: 6.8,
                top: Map3DPalette.steel, side: Map3DPalette.steel
            )
            mesh.addBox(
                base: Map3DPoint(portalX, 0, deckMidZ + deckWidth * 0.5 - 0.6),
                forward: Map3DPoint(1, 0, 0), length: 0.32, width: 0.32, height: 6.8,
                top: Map3DPalette.steel, side: Map3DPalette.steel
            )
            mesh.addBox(
                base: Map3DPoint(portalX, 6.55, deckMidZ),
                forward: Map3DPoint(1, 0, 0), length: 0.24, width: deckWidth - 1.0, height: 0.28,
                top: Map3DPalette.tankSteel, side: Map3DPalette.steel
            )
            portalX += 28
        }

        // Spring sakura blossom trees lining both sides of the viaduct (using warm pale blossom palette colour).
        let sakuraBlossom = Map3DPalette.houseWalls[1].color // soft pale pink-cream #F2E2D6
        let sakuraLight = Map3DPalette.sidewalk
        var treeX = minX + 10
        var i = 0
        while treeX < maxX - 8 {
            let blossom = i.isMultiple(of: 2) ? sakuraBlossom : sakuraLight
            addRoundTree(&mesh, at: Map3DPoint(treeX, -0.8, -11.5 - Float(i % 3) * 3.0), scale: 1.15 + Float(i % 2) * 0.25, crownColor: blossom)
            if i % 2 == 0 {
                addRoundTree(&mesh, at: Map3DPoint(treeX + 4, -0.8, across + 13.5), scale: 0.95, crownColor: sakuraBlossom)
            }
            treeX += 11
            i += 1
        }

        // Distant iconic snow-capped mountain silhouette behind the sakura avenue.
        let peakX: Float = -24
        let peakZ: Float = -44
        mesh.addBox(
            base: Map3DPoint(peakX, -0.8, peakZ),
            forward: Map3DPoint(1, 0, 0), length: 58, width: 22, height: 11,
            top: Map3DPalette.bridge, side: Map3DPalette.tunnelWall
        )
        mesh.addBox(
            base: Map3DPoint(peakX, 10.2, peakZ),
            forward: Map3DPoint(1, 0, 0), length: 38, width: 15, height: 10,
            top: Map3DPalette.tunnelWall, side: Map3DPalette.bridge
        )
        mesh.addBox(
            base: Map3DPoint(peakX, 20.2, peakZ),
            forward: Map3DPoint(1, 0, 0), length: 20, width: 9, height: 8,
            top: Map3DPalette.sidewalk, side: Map3DPalette.ground
        )
    }

    // MARK: - 6. Nordic Snowfield (北歐雪原)

    private static func buildNordicSnow(
        _ mesh: inout Map3DMesh, rows: [Map3DShowcase.Row],
        minX: Float, maxX: Float, minZ: Float, maxZ: Float, across: Float
    ) {
        // Clean Nordic snow blanket.
        addGroundQuad(&mesh, minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ, y: 0, color: Map3DPalette.sidewalk)
        let length = maxX - minX
        let midX = (minX + maxX) * 0.5

        // Frozen polar lake on the front (+z) side.
        let lakeStart = mesh.vertices.count
        addGroundQuad(&mesh, minX: minX + 16, maxX: maxX - 12, minZ: across + 11, maxZ: maxZ - 6, y: -0.25, color: Map3DPalette.water)
        mesh.makeWater(from: lakeStart)

        // Snowdrifts behind the tracks.
        mesh.addBox(
            base: Map3DPoint(midX, 0, -24),
            forward: Map3DPoint(1, 0, 0), length: length, width: 22, height: 3.4,
            top: Map3DPalette.sidewalk, side: Map3DPalette.ground
        )

        // Classic Nordic red-timber station house with snow-laden roof and warm glowing windows.
        let stationX: Float = -14
        mesh.addBox(
            base: Map3DPoint(stationX, 0, -5.0),
            forward: Map3DPoint(1, 0, 0), length: 18, width: 3.2, height: 0.55,
            top: Map3DPalette.timber, side: Map3DPalette.trunk
        )
        mesh.addBox(
            base: Map3DPoint(stationX, 0.55, -9.2),
            forward: Map3DPoint(1, 0, 0), length: 13.5, width: 5.4, height: 4.2,
            top: Map3DPalette.trainRed, side: Map3DPalette.trainRed
        )
        // Snow-blanketed pitched roof.
        mesh.addBox(
            base: Map3DPoint(stationX, 4.75, -9.2),
            forward: Map3DPoint(1, 0, 0), length: 14.6, width: 6.2, height: 0.7,
            top: Map3DPalette.sidewalk, side: Map3DPalette.ground
        )
        mesh.addBox(
            base: Map3DPoint(stationX, 5.45, -9.2),
            forward: Map3DPoint(1, 0, 0), length: 13.6, width: 3.4, height: 0.9,
            top: Map3DPalette.sidewalk, side: Map3DPalette.ground
        )
        // Warm amber cabin windows & platform lamp posts.
        for winX: Float in [stationX - 4.2, stationX, stationX + 4.2] {
            mesh.addBox(
                base: Map3DPoint(winX, 2.0, -6.45),
                forward: Map3DPoint(1, 0, 0), length: 1.4, width: 0.16, height: 1.3,
                top: Map3DPalette.tunnelLamp, side: Map3DPalette.amberHeadlightPool
            )
        }
        addLampPost(&mesh, at: Map3DPoint(stationX - 7.5, 0.55, -4.0), height: 3.0)
        addLampPost(&mesh, at: Map3DPoint(stationX + 7.5, 0.55, -4.0), height: 3.0)

        // Frosted Nordic pine forest.
        var treeX = minX + 8
        var i = 0
        while treeX < maxX - 8 {
            if abs(treeX - stationX) > 10.5 {
                addCypressTree(&mesh, at: Map3DPoint(treeX, 0, -10.5 - Float(i % 3) * 2.5), height: 7.2 + Float(i % 3) * 1.8, frosted: true)
            }
            addCypressTree(&mesh, at: Map3DPoint(treeX + 3, 3.4, -23.0 - Float(i % 2) * 5.0), height: 9.5 + Float(i % 3) * 1.6, frosted: true)
            treeX += 10.5
            i += 1
        }
    }

    // MARK: - Shared miniature props

    private static func addGroundQuad(
        _ mesh: inout Map3DMesh, minX: Float, maxX: Float, minZ: Float, maxZ: Float, y: Float, color: UInt32
    ) {
        mesh.addQuad(
            Map3DPoint(minX, y, minZ), Map3DPoint(minX, y, maxZ),
            Map3DPoint(maxX, y, maxZ), Map3DPoint(maxX, y, minZ),
            color: color
        )
    }

    private static func addRoundTree(_ mesh: inout Map3DMesh, at base: Map3DPoint, scale: Float, crownColor: UInt32) {
        let trunkH = 2.0 * scale
        mesh.addBox(
            base: base, forward: Map3DPoint(1, 0, 0),
            length: 0.45 * scale, width: 0.45 * scale, height: trunkH,
            top: Map3DPalette.trunk, side: Map3DPalette.trunk
        )
        mesh.addBox(
            base: base + Map3DPoint(0, trunkH, 0), forward: Map3DPoint(1, 0, 0),
            length: 3.1 * scale, width: 3.1 * scale, height: 2.4 * scale,
            top: crownColor, side: Map3DColor.shaded(crownColor, 0.90)
        )
        mesh.addBox(
            base: base + Map3DPoint(0, trunkH + 2.2 * scale, 0), forward: Map3DPoint(1, 0, 0),
            length: 2.1 * scale, width: 2.1 * scale, height: 1.2 * scale,
            top: crownColor, side: Map3DColor.shaded(crownColor, 0.94)
        )
    }

    private static func addCypressTree(_ mesh: inout Map3DMesh, at base: Map3DPoint, height: Float, frosted: Bool) {
        let trunkH = height * 0.24
        mesh.addBox(
            base: base, forward: Map3DPoint(1, 0, 0),
            length: 0.52, width: 0.52, height: trunkH,
            top: Map3DPalette.trunk, side: Map3DPalette.trunk
        )
        let darkNeedle = Map3DColor.shaded(Map3DPalette.crown, 0.72)
        let tiers: [(yFrac: Float, w: Float, hFrac: Float)] = [
            (0.22, 3.0, 0.26),
            (0.46, 2.2, 0.25),
            (0.69, 1.35, 0.24)
        ]
        for tier in tiers {
            let y = base.y + height * tier.yFrac
            let h = height * tier.hFrac
            let topColor = frosted ? Map3DPalette.sidewalk : Map3DPalette.crown
            mesh.addBox(
                base: Map3DPoint(base.x, y, base.z), forward: Map3DPoint(1, 0, 0),
                length: tier.w, width: tier.w, height: h,
                top: topColor, side: darkNeedle
            )
        }
    }

    private static func addLampPost(_ mesh: inout Map3DMesh, at base: Map3DPoint, height: Float) {
        mesh.addBox(
            base: base, forward: Map3DPoint(1, 0, 0),
            length: 0.16, width: 0.16, height: height,
            top: Map3DPalette.dark, side: Map3DPalette.dark
        )
        mesh.addBox(
            base: base + Map3DPoint(0, height, 0), forward: Map3DPoint(1, 0, 0),
            length: 0.44, width: 0.44, height: 0.36,
            top: Map3DPalette.tunnelLamp, side: Map3DPalette.amberHeadlightPool
        )
    }
}
