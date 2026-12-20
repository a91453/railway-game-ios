import Foundation

extension Map3DParkKit {
    public enum Example: String, CaseIterable, Sendable {
        case playground, sportsGround, gardenWalk, pocketPark
        public var id: String { "park-example-"+rawValue }
        public var name: String { switch self {
        case .playground: "社區兒童遊戲區"
        case .sportsGround: "校園運動休憩區"
        case .gardenWalk: "池畔涼亭與步橋"
        case .pocketPark: "社區花園與健身角"
        } }
    }
    /// Decision 1664: far LOD model for park scenes containing dual-LOD studio
    /// focal structures (`.pocketPark` carries the far tiered plaza fountain).
    public static func farModel(for example: Example) -> Map3DModelPack.Model? {
        guard example == .pocketPark,
              let fountain = Map3DMarketParkWorksWaveA2.model(.plazaFountain, far: true, named: Part.steppedFountain.id + "-far")
        else { return nil }
        var b = StationKitBuilder()
        b.add(fountain, at: Map3DPoint(0.2, 0, 0.4))
        return .flat(named: example.id + "-far", from: b.mesh)
    }

    public static func model(for example: Example) -> Map3DModelPack.Model {
        var b=StationKitBuilder()
        func add(_ p: Part,_ x: Float,_ y: Float,_ z: Float,angle: Float = 0) { b.add(model(for:p),at:Map3DPoint(x,y,z),angle:angle) }
        // Decision 1171: the studio's park trees, and its benches, each
        // seat towards `facing` (0 is +z, a quarter turn more −x).
        func trees(_ at: [(Float,Float)]) { if let m=Map3DParkRedesign.tree { for (i,p) in at.enumerated() { b.add(m,at:Map3DPoint(p.0,0.12,p.1),angle:Float(i)*0.9) } } }
        func bench(_ x: Float,_ z: Float,facing: Float = 0) { if let m=Map3DParkRedesign.bench { b.add(m,at:Map3DPoint(x,0.12,z),angle:facing) } }
        // Decision 1664: Wave A1 retro lantern lamps, slatted plaza benches and sorting bins.
        func waveA1(_ unit: Map3DStreetFurnitureWaveA1.Unit,_ x: Float,_ z: Float,angle: Float = 0) {
            if let m=Map3DStreetFurnitureWaveA1.model(unit) { b.add(m,at:Map3DPoint(x,0.12,z),angle:angle) }
        }
        switch example {
        case .playground:
            b.box(0,0,0,22,22,0.12,Map3DPalette.park)
            add(.slide,-4,0.12,-5);add(.swingSet,4,0.12,-5)
            add(.climbingFrame,-4,0.12,3);add(.sandpit,4,0.12,2)
            add(.seesaw,0,0.12,-1);add(.springRider,6,0.12,6);add(.steppingPods,-2,0.12,7)
            add(.musicChimes,-7,0.12,7);add(.playhouse,7,0.12,-9)
            trees([(-9,-9),(9,-2.5),(-9,0),(9,9.2)])
            bench(0,-9.6);bench(-9.9,-4.5,facing:-Float.pi/2);bench(9.9,3,facing:Float.pi/2)
            waveA1(.retroLamp,-9.5,8.5);waveA1(.retroLamp,9.5,-8.5);waveA1(.trashBin,1.6,-9.6)
        case .sportsGround:
            b.box(0,0,0,38,34,0.12,Map3DPalette.plaza)
            add(.basketballCourt,0,0.12,-7)
            add(.basketballHoop,-11,0.20,-7);add(.basketballHoop,11,0.20,-7,angle:Float.pi)
            add(.bleachers,0,0.12,3,angle:Float.pi/2)
            add(.badmintonCourt,-6,0.12,10);add(.tableTennis,8,0.12,10)
            add(.outdoorGymBars,14,0.12,7);add(.drinkingFountain,10,0.12,3)
            trees([(-16.8,14.8),(16.8,14.8),(-16.8,6),(-12,14.8)])
            bench(-11,4.2,facing:Float.pi);bench(13,13.5,facing:Float.pi)
            waveA1(.retroLamp,-16.5,-14.5);waveA1(.retroLamp,16.5,-14.5)
            waveA1(.plazaBench,-11,0.5);waveA1(.trashBin,-8.5,4.2)
        case .gardenWalk:
            b.box(0,0,0,24,24,0.12,Map3DPalette.park)
            add(.pondEdge,0,0.12,0)
            // Cross the short pond axis; real footings raise the abutments,
            // while adjoining path tops meet the bridge end deck at y=.32.
            add(.archedFootbridge,0,0.20,0,angle:Float.pi/2)
            for s: Float in [-1,1] {
                b.box(0,0.12,s*2.35,1.5,0.30,0.08,Map3DPalette.concrete)
                b.box(0,0.12,s*3.5,1.5,3,0.20,Map3DPalette.plaza)
            }
            // The pavilion's open side towards the pond's long walk.
            add(.gazebo,-6,0.12,-6,angle:Float.pi/2);add(.pergola,6,0.12,-5)
            trees([(-10,-10),(10,-10),(-10,10),(10,10),(-10.2,0)])
            bench(-2.4,7.2,facing:Float.pi);bench(2.4,7.2,facing:Float.pi)
            waveA1(.retroLamp,-5.5,9.5);waveA1(.retroLamp,5.5,9.5)
            waveA1(.plazaBench,0,-9.8);waveA1(.trashBin,4.0,7.2)
            add(.raisedFlowerBed,-6,0.12,5);add(.raisedFlowerBed,6,0.12,5)
            add(.parkGate,8,0.12,0,angle:Float.pi/2);add(.drinkingFountain,-2,0.12,-8.5)
        case .pocketPark:
            b.box(0,0,0,18,20,0.12,Map3DPalette.park)
            add(.toolShed,-6,0.12,-6);add(.compostBin,-6,0.12,-2)
            add(.trellis,-7,0.12,4);add(.raisedFlowerBed,-4.8,0.12,5.2)
            add(.steppedFountain,0.2,0.12,0.4);add(.pergola,4.8,0.12,-6.6)
            add(.outdoorGymBars,5,0.12,6.2);add(.balanceBeam,1,0.12,6.5)
            add(.boardwalkCorner,-1.6,0.12,-6.2)
            trees([(7,2.5),(-7,8),(7,8.2)])
            bench(5.0,-1.2,facing:Float.pi/2);bench(-2,8.6,facing:Float.pi)
            waveA1(.retroLamp,-3.8,8.2);waveA1(.plazaBench,1.5,8.6);waveA1(.trashBin,-0.2,8.6)
        }
        return .flat(named:example.id,from:b.mesh)
    }
}
