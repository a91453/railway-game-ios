import Foundation

extension Map3DCoastalKit {
    public enum Example: String, CaseIterable, Sendable {
        case fishingHarbor, boatyard, seasideCamp, coastRestStop
        public var id: String { "coastal-example-"+rawValue }
        public var name: String { switch self {
        case .fishingHarbor: "小漁港理貨岸"
        case .boatyard: "修船與岸置工作場"
        case .seasideCamp: "海岸露營休憩區"
        case .coastRestStop: "濱海步道休息站"
        } }
    }
    /// Placement positions use native axes. Angles follow StationKitBuilder:
    /// radians, clockwise viewed from +z (x' = c*x+s*y, y' = -s*x+c*y).
    /// The same records build the scene and are exported for subsequent assembly.
    public struct Placement: Sendable {
        public let part: Part
        public let position: Map3DPoint
        public let angle: Float
    }
    public static func placements(for example: Example) -> [Placement] {
        func p(_ part: Part,_ x: Float,_ height: Float,_ right: Float,_ angle: Float = 0) -> Placement {
            .init(part:part,position:Map3DPoint(x,-right,height),angle:angle)
        }
        switch example {
        case .fishingHarbor:
            // Decision 1172: the studio's shelter open to the water, the
            // sorting table and the nets on the quay beside it, a floating
            // pier with the dinghy; the fishing boats are ``extras(for:)``.
            return [p(.auctionShelter,-4.5,quayTop,-4.5),p(.fishSortingTable,-3,quayTop,3.2),p(.insulatedFishCrate,-1.4,quayTop,2.2),
                    p(.netDryingRack,-7,quayTop,6.5),p(.mooringBollard,0.3,quayTop,-7.4),p(.mooringBollard,0.3,quayTop,-1.6),
                    p(.lifeRingStand,0.3,quayTop,0.6),
                    p(.floatingPontoon,3.2,0.08,3.5),p(.motorDinghy,4.0,-0.02,0.9)]
        case .boatyard:
            return [p(.boatWorkshop,-4,0.12,-3),p(.boatTrailer,4,0.12,-3),p(.rowingSkiff,4,0.74,-3),
                    p(.netDryingRack,-4,0.12,3),p(.fishSortingTable,0,0.12,3),p(.insulatedFishCrate,0,1.02,3),p(.slipway,4,0.12,3)]
        case .seasideCamp:
            return [p(.domeTent,-5,0.12,-4),p(.ridgeTent,-4,0.12,4),p(.hammockStand,2,0.12,-5),
                    p(.campKitchen,-1,0.12,0),p(.campTable,3,0.12,0),p(.foldingChair,3,0.12,-1.55,Float.pi/2),
                    p(.foldingChair,3,0.12,1.55,-Float.pi/2),p(.firePit,6,0.12,3),p(.kayakRack,6,0.12,-4)]
        case .coastRestStop:
            return [p(.beaconTower,-5,0.12,-3),p(.coastShelter,1,0.12,-3),p(.lifeguardTower,5,0.12,3),
                    p(.lifeRingStand,1,0.12,2),p(.seawallStairs,-4,0.12,3)]
        }
    }
    /// The fishing harbour's quay top and water, over its foot.
    static let quayTop: Float = 0.3
    /// Decision 1172: the studio's models a scene stands that are no part
    /// of the kit, placed as ``placements(for:)`` places a part: the
    /// fishing harbour's two fishing boats, one along the quay and one by
    /// the floating pier, each its waterline at the water.
    static func extras(for example: Example) -> [(model: Map3DModelPack.Model,position: Map3DPoint,angle: Float)] {
        guard example == .fishingHarbor,let boat=Map3DCoastalRedesign.fishingBoat else { return [] }
        let keel=quayTop-Map3DCoastalRedesign.fishingBoatWaterline
        return [(boat,Map3DPoint(2.6,4.5,keel),Float.pi/2),(boat,Map3DPoint(4.65,-6.4,keel),0)]
    }
    public static func model(for example: Example) -> Map3DModelPack.Model {
        var b=StationKitBuilder()
        if example == .fishingHarbor {
            b.box(-4.5,0,0,11,20,quayTop,Map3DPalette.concrete)
            b.box(5.5,-0.15,0,9,20,quayTop+0.15,Map3DPalette.water)
        } else { b.box(0,0,0,18,16,0.12,example == .boatyard ? Map3DPalette.concrete:Map3DPalette.forecourt) }
        for p in placements(for:example) {
            b.add(model(for:p.part),at:Map3DPoint(p.position.x,p.position.z,-p.position.y),angle:p.angle)
        }
        for e in extras(for:example) {
            b.add(e.model,at:Map3DPoint(e.position.x,e.position.z,-e.position.y),angle:e.angle)
        }
        return .flat(named:example.id,from:b.mesh)
    }

    /// Decision 1667: placement record for ``HarborAsset`` assemblies
    /// (native coordinates: +x seaward, +y port/along-shore, +z up).
    public struct HarborPlacement: Sendable {
        public let asset: HarborAsset
        public let position: Map3DPoint
        public let angle: Float
    }

    /// Modular cargo-berth & harbor working-fleet layout aligned to the
    /// Wave B2-A / B2-B datums:
    /// - `pierCount` modular piers tiled every 14.0 m along y, origin at `quayTop - 2.00`;
    /// - gantry cranes seated on `quayTop` with rail centres at x = ±6.40 m;
    /// - optional offshore trawler (draft 0.75 m) and harbor workboat (draft 0.60 m)
    ///   moored seaward of the +14.0 m pier fenders on `waterLevel`.
    public static func cargoBerthPlacements(
        pierCount: Int = 4,
        craneOffsetsY: [Float] = [-18, 0, 18],
        quayTop: Float = Map3DHarborWaveB2.pierModuleDeckHeight,
        waterLevel: Float = 0,
        includeFleet: Bool = true
    ) -> [HarborPlacement] {
        let spans = max(1, pierCount)
        let spanY = Map3DHarborWaveB2.pierModuleSpanY
        let firstY = -Float(spans - 1) * spanY / 2
        let pierZ = Map3DHarborWaveB2.pierOriginZ(quayTop: quayTop)
        let craneZ = Map3DHarborWaveB2.craneOriginZ(quayTop: quayTop)
        var result: [HarborPlacement] = []
        for index in 0..<spans {
            result.append(HarborPlacement(
                asset: .pierModule,
                position: Map3DPoint(0, firstY + Float(index) * spanY, pierZ),
                angle: 0
            ))
        }
        for y in craneOffsetsY {
            result.append(HarborPlacement(
                asset: .gantryCrane,
                position: Map3DPoint(0, y, craneZ),
                angle: 0
            ))
        }
        if includeFleet {
            result.append(HarborPlacement(
                asset: .offshoreTrawler,
                position: Map3DPoint(17.0, 10.0, Map3DHarborWaveB2.boatOriginZ(waterLevel: waterLevel, waterline: Map3DHarborWaveB2.offshoreTrawlerWaterline)),
                angle: Float.pi / 2
            ))
            result.append(HarborPlacement(
                asset: .workboat,
                position: Map3DPoint(17.0, -10.0, Map3DHarborWaveB2.boatOriginZ(waterLevel: waterLevel, waterline: Map3DHarborWaveB2.workboatWaterline)),
                angle: Float.pi / 2
            ))
        }
        return result
    }

    /// Assembles the modular cargo berth (and optional working fleet) at near or `-far` LOD.
    public static func cargoBerthModel(
        pierCount: Int = 4,
        craneOffsetsY: [Float] = [-18, 0, 18],
        quayTop: Float = Map3DHarborWaveB2.pierModuleDeckHeight,
        waterLevel: Float = 0,
        includeFleet: Bool = true,
        far: Bool = false
    ) -> Map3DModelPack.Model {
        var b = StationKitBuilder()
        for placement in cargoBerthPlacements(
            pierCount: pierCount,
            craneOffsetsY: craneOffsetsY,
            quayTop: quayTop,
            waterLevel: waterLevel,
            includeFleet: includeFleet
        ) {
            if let mesh = model(for: placement.asset, far: far) {
                b.add(mesh, at: Map3DPoint(placement.position.x, placement.position.z, -placement.position.y), angle: placement.angle)
            }
        }
        return .flat(named: far ? "coastal-cargoBerth-far" : "coastal-cargoBerth", from: b.mesh)
    }
}
