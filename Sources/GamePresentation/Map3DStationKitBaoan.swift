import Foundation

// Bao'an's grounds (decision 1337: its building is the studio's): the
// tall palm on its forecourt.
extension StationKitBuilder {
    /// A tall palm, its trunk a little bent, its fronds drooping.
    mutating func palm(_ x: Float,_ y: Float,_ z: Float,height: Float) {
        let knots=[Map3DPoint(x,y,z),Map3DPoint(x+0.15,y+height*0.4,z+0.35),Map3DPoint(x+0.1,y+height*0.75,z+0.2),Map3DPoint(x,y+height,z)]
        for i in 0..<3 { beam(knots[i],knots[i+1]+Map3DPoint(0,0.1,0),0.42-Float(i)*0.05,Map3DPalette.trunk) }
        let top=knots[3],below=top-Map3DPoint(0,4,0)
        // Two rings of fronds: the upper ones short and raised, the lower long and drooping.
        for i in 0..<18 {
            let upper=i%2==0,a=Float(i)*Float.pi/9,out=Map3DPoint(cosf(a),0,sinf(a)),side=Map3DPoint(-sinf(a),0,cosf(a))*(upper ? 0.5 : 0.65),green=Map3DProp.greens[i%5]
            let mid=top+out*(upper ? 1.3 : 1.9)+Map3DPoint(0,upper ? 1.3 : 0.5,0),tip=top+out*(upper ? 2.5 : 3.5)+Map3DPoint(0,upper ? 0.9 : -1.5,0)
            for quad in [[top-side*0.4,top+side*0.4,mid+side,mid-side],[mid-side,mid+side,tip+side*0.25,tip-side*0.25]] {
                face(quad,inside:below,color:green)
                face(quad.map { $0-Map3DPoint(0,0.05,0) },inside:quad[0]+Map3DPoint(0,6,0),color:Map3DColor.shaded(green,0.7))
            }
        }
        box(top.x,top.y-0.5,top.z,0.7,0.7,0.9,Map3DProp.greens[1])
    }
}
