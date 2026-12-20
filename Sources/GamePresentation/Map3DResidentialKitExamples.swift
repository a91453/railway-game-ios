import Foundation

extension Map3DResidentialKit {
    public enum Example: String, CaseIterable, Sendable {
        case laneStreet, cornerBlock, ruralCourtyard, roofGarden, suburbanCourtyard
        public var id: String { "residential-example-" + rawValue }
        public var name: String { switch self {
        case .laneStreet: "台灣巷弄透天街廓"
        case .cornerBlock: "轉角住宅與街邊小亭"
        case .ruralCourtyard: "鄉間庭院與住宅"
        case .roofGarden: "露台住宅與屋頂設備"
        case .suburbanCourtyard: "郊區庭院透天聚落"
        } }
    }
    public static func model(for example: Example) -> Map3DModelPack.Model {
        scene(example, far: false)
    }
    /// Decision 1668: far LOD stand-in for examples built from Wave B3-C studio
    /// suburban houses (``SuburbanHouse``), placing only their `-far` models at
    /// `z = 0`; `nil` for procedural examples.
    public static func farModel(for example: Example) -> Map3DModelPack.Model? {
        let far = scene(example, far: true)
        return far.vertices.isEmpty ? nil : far
    }
    private static func scene(_ example: Example, far: Bool) -> Map3DModelPack.Model {
        var b=StationKitBuilder()
        func add(_ part: Part,_ x: Float,_ y: Float,_ z: Float,angle: Float = 0) {
            if !far { b.add(model(for:part),at:Map3DPoint(x,y,z),angle:angle) }
        }
        func addHouse(_ house: SuburbanHouse,_ x: Float,_ y: Float,_ z: Float,angle: Float = 0) {
            b.add(model(for:house,far:far),at:Map3DPoint(x,far ? 0 : y,z),angle:angle)
        }
        func ground(_ x: Float,_ y: Float,_ z: Float,_ length: Float,_ width: Float,_ height: Float,_ color: UInt32) {
            if !far { b.box(x,y,z,length,width,height,color) }
        }
        switch example {
        case .laneStreet:
            ground(0,0,0,25,25,0.12,Map3DPalette.plaza)
            ground(7,0.12,0,5,25,0.02,Map3DPalette.road(.minor))
            add(.narrowTownhouse,-4,0.12,-6);add(.arcadeTownhouse,-4,0.12,5)
            add(.ironGate,1.5,0.12,-11);add(.drainageChannel,4.2,0.12,-5)
            add(.drainageChannel,4.2,0.12,1);add(.planter,2.5,0.12,9)
        case .cornerBlock:
            ground(0,0,0,30,27,0.12,Map3DPalette.plaza)
            ground(8,0.12,0,5,27,0.02,Map3DPalette.road(.minor))
            add(.cornerHouse,-5,0.12,-6);add(.cornerKiosk,-4,0.12,8)
            add(.utilityPole,4.2,0.12,11);add(.brickWall,3,0.12,-10)
            add(.planter,3,0.12,-3);add(.drainageChannel,5,0.12,4)
        case .ruralCourtyard:
            ground(0,0,0,38,42,0.12,Map3DPalette.park)
            add(.courtyardHouse,-7,0.12,-10);add(.farmHouse,-7,0.12,11)
            add(.fruitTree,8,0.12,-12);add(.clothesline,8,0.12,4)
            add(.tileWall,13,0.12,-7);add(.ironGate,13,0.12,-1)
        case .roofGarden:
            ground(0,0,0,22,23,0.12,Map3DPalette.plaza)
            add(.roofTerraceHouse,-2,0.12,0)
            // The roof's top is 6.56m above this building mount.
            add(.waterTank,-3.7,6.68,1.7);add(.roofSolar,-1.1,6.68,1.2)
            add(.planter,5.2,0.12,-7);add(.bikeShed,6.0,0.12,6)
        case .suburbanCourtyard:
            ground(0,0,0,34,34,0.12,Map3DPalette.park)
            ground(11,0.12,0,5,34,0.02,Map3DPalette.road(.minor))
            addHouse(.courtyardA,-5,0.12,-8);addHouse(.courtyardB,-5,0.12,8)
            add(.brickWall,6.5,0.12,-11);add(.ironGate,6.5,0.12,-6)
            add(.brickWall,6.5,0.12,0);add(.ironGate,6.5,0.12,6);add(.brickWall,6.5,0.12,11)
            add(.fruitTree,3.2,0.12,-11.5);add(.fruitTree,3.2,0.12,11.5);add(.planter,3.2,0.12,0)
            add(.drainageChannel,7.8,0.12,-6);add(.drainageChannel,7.8,0.12,6)
        }
        return .flat(named:far ? example.id + Map3DWaveB3Residential.farSuffix : example.id,from:b.mesh)
    }
}
