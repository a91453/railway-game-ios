import Foundation

extension StationKitBuilder {
    mutating func coastalStructure(_ part: Map3DCoastalKit.Part) {
        let wood=Self.coastalWood,blue=Self.coastalBlue,sand=Self.coastalSand,white=Self.white,steel=Self.steel
        switch part {
        case .beaconTower,.auctionShelter: break // The studio's (Map3DCoastalRedesign, decision 1172).
        case .coastShelter:
            box(0,0,0,4.8,3.8,0.12,sand)
            for x: Float in [-1.9,1.9] { for z: Float in [-1.4,1.4] { box(x,0.12,z,0.16,0.16,2.48,steel) } }
            box(0,2.52,0,4.1,3.1,0.16,steel);gable(0,2.68,0,4.1,3.1,0.55,blue)
            box(-2,0.12,0,0.12,2.9,1.2,white)
            bench(-1.55,0.12,0,back:false)
        case .lifeguardTower:
            for x: Float in [-1,1] { for z: Float in [-1,1] {
                box(x,0,z,0.28,0.28,0.12,Map3DPalette.concrete)
                beam(Map3DPoint(x,0.08,z),Map3DPoint(x*0.82,2,z*0.82),0.15,wood)
            } }
            for z: Float in [-0.9,0.9] {
                beam(Map3DPoint(-0.95,0.2,z),Map3DPoint(0.85,1.95,z),0.10,white)
                beam(Map3DPoint(0.95,0.2,z),Map3DPoint(-0.85,1.95,z),0.10,white)
            }
            box(0,1.96,0,2.2,2.2,0.15,wood)
            for x: Float in [-0.95,0.95] { for z: Float in [-0.95,0.95] { box(x,2.1,z,0.12,0.12,1.85,white) } }
            box(-0.98,2.1,0,0.10,2,0.85,blue)
            for sign: Float in [-1,1] { box(0,2.1,sign*0.98,2,0.10,0.65,blue);box(0,3.05,sign*0.98,2,0.07,0.07,white) }
            gable(0,3.95,0,2.2,2.2,0.55,blue)
            for z: Float in [-0.42,0.42] { beam(Map3DPoint(2.1,0.04,z),Map3DPoint(0.9,2.12,z),0.08,steel) }
            for i in 0..<7 { let t=Float(i)/6;box(2.1-1.2*t,0.08+2.0*t,0,0.22,0.92,0.07,wood) }
        case .boatWorkshop:
            box(0,0,0,7.5,5.5,0.15,Map3DPalette.concrete)
            box(-3.2,0.15,0,0.18,4.8,2.85,white)
            for z: Float in [-2.4,2.4] { box(0,0.15,z,6.4,0.16,2.85,Map3DPalette.shedWalls[0]) }
            box(3.2,2.5,0,0.18,4.8,0.5,white)
            for z: Float in [-2.3,2.3] { box(3.2,0.15,z,0.20,0.2,2.85,steel) }
            gable(0,3.0,0,6.6,4.9,0.8,blue)
            // Closed backed window on the actual rear wall, facing outwards.
            box(-3.30,1.3,0,0.04,1.8,0.8,Self.glass)
            box(-2.5,0.15,-1.6,0.8,1.1,0.9,wood)
            for z: Float in [-1,1] { box(0,0.15,z,4.8,0.2,0.15,steel) }
        case .slipway:
            let p=[Map3DPoint(-3,0,-1.5),Map3DPoint(3,0,-1.5),Map3DPoint(3,0.12,-1.5),Map3DPoint(-3,1.2,-1.5)]
            coastalPrism(p,p.map { $0+Map3DPoint(0,0,3) },Map3DPalette.concrete)
            for z: Float in [-1.1,1.1] { beam(Map3DPoint(-2.95,1.21,z),Map3DPoint(2.95,0.15,z),0.06,steel) }
            for i in 0..<12 { let x=Float(i)*0.45-2.5;box(x,0.66-x*0.18,0,0.08,2,0.02,white) }
        case .seawallStairs:
            stairs(0,0,0,run:3.6,width:2.4,rise:2.0)
            box(2.15,0,0,0.7,2.4,2.0,Map3DPalette.concrete)
            for z: Float in [-1.2,1.2] { box(2.1,2,z,0.7,0.08,0.9,steel) }
        case .floatingPontoon:
            for z: Float in [-0.8,0.8] { box(0,0,z,3.8,0.65,0.38,Self.ink) }
            for x: Float in [-1.5,1.5] { box(x,0.32,0,0.14,2.5,0.12,steel) }
            box(0,0.44,0,4.2,2.6,0.08,wood)
            for x: Float in [-1.8,1.8] { for z: Float in [-1.1,1.1] { cylinder(x,0.52,z,radius:0.06,height:0.2,color:steel,sides:8) } }
        default: break
        }
    }
}
