import Foundation

extension StationKitBuilder {
    mutating func coastalCamp(_ part: Map3DCoastalKit.Part) {
        let wood=Self.coastalWood,steel=Self.steel,white=Self.white,green=Self.coastalGreen,blue=Self.coastalBlue
        switch part {
        case .domeTent,.ridgeTent,.campTable,.firePit: break // The studio's (Map3DHarborWaveB2, decision 1667).
        case .hammockStand:
            for x: Float in [-1.65,1.65] {
                box(x,0,0,0.3,1.3,0.12,wood)
                for z: Float in [-0.55,0.55] { beam(Map3DPoint(x,0.1,z),Map3DPoint(x,1.45,0),0.10,wood) }
            }
            box(0,0.12,0,3.35,0.12,0.12,wood)
            // Thick sagging cloth and ropes meet exactly the same end nodes.
            for i in 0..<8 {
                let x=Float(i)/8*2.6-1.3,nx=Float(i+1)/8*2.6-1.3
                let y: Float=0.58+0.47*(x/1.3)*(x/1.3),ny: Float=0.58+0.47*(nx/1.3)*(nx/1.3)
                coastalPanel(Map3DPoint(x,y,0),Map3DPoint(nx,ny,0),width:0.85,thickness:0.035,color:i%2==0 ? green:white)
            }
            for sign: Float in [-1,1] { for z: Float in [-0.42,0.42] {
                civicTube(Map3DPoint(sign*1.3,1.05,z),Map3DPoint(sign*1.65,1.4,0),radius:0.025,color:steel,sides:8)
            } }
        case .campKitchen:
            civicLegs(0,0,0,length:1.5,width:0.65,height:0.88,color:steel)
            box(0,0.88,0,1.8,0.85,0.06,wood)
            box(0,0.25,0,1.6,0.7,0.05,steel)
            box(0,0.94,0.38,1.8,0.06,0.24,steel)
            box(-0.48,0.94,0,0.65,0.58,0.07,Self.ink)
            for x: Float in [-0.62,-0.33] { coastalRing(Map3DPoint(x,1.025,0),radius:0.11,tube:0.018,color:steel,segments:8) }
            cylinder(0.48,0.30,0,radius:0.18,height:0.42,color:blue,sides:10)
            cylinder(0.48,0.72,0,radius:0.06,height:0.08,color:steel,sides:8)
            // Gas line is held by the worktop, rather than hanging in air.
            civicTube(Map3DPoint(0.48,0.8,0),Map3DPoint(0.48,0.91,0.28),radius:0.02,color:Self.ink,sides:6)
        case .foldingChair:
            for z: Float in [-0.32,0.32] {
                for x: Float in [-0.35,0.35] { box(x,0,z,0.09,0.09,0.05,steel) }
                beam(Map3DPoint(-0.35,0.04,z),Map3DPoint(0.30,0.52,z),0.055,steel)
                beam(Map3DPoint(0.35,0.04,z),Map3DPoint(-0.28,0.52,z),0.055,steel)
                box(-0.28,0.5,z,0.055,0.055,0.55,steel)
                box(-0.02,0.69,z,0.62,0.08,0.05,wood)
            }
            box(0,0.49,0,0.65,0.65,0.04,green)
            box(-0.28,0.65,0,0.05,0.65,0.40,green)
        case .kayakRack:
            for x: Float in [-1,1] {
                box(x,0,0,0.35,1.8,0.10,wood);box(x,0.1,0,0.14,0.14,2.1,wood)
                for y: Float in [0.65,1.45] { box(x,y,0,0.14,1.6,0.10,wood) }
            }
            beam(Map3DPoint(-1,0.2,0),Map3DPoint(1,2.0,0),0.08,steel)
            // Two long low closed hulls, each resting on its own rack arm.
            for (y,z) in [(Float(0.75),Float(-0.45)),(1.55,0.45)] {
                let p=[Map3DPoint(-1.7,y,z),Map3DPoint(-1.25,y,z-0.23),Map3DPoint(1.25,y,z-0.23),Map3DPoint(1.7,y,z),Map3DPoint(1.25,y,z+0.23),Map3DPoint(-1.25,y,z+0.23)]
                coastalPrism(p,p.map { $0+Map3DPoint(0,0.18,0) },y<1 ? blue:green)
                box(0,y+0.18,z,0.65,0.3,0.025,Self.ink)
            }
        default: break
        }
    }
}
