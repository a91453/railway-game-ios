import Foundation

/// Shared procedural shell, panel and rounded-window helpers used by the
/// code-built buses (``Map3DLowFloorBus``, ``Map3DMidiBus``, ``Map3DCoachBus``).
extension StationKitBuilder {
    /// Ear clipping keeps the wheel arches open; a fan would fill their
    /// concave cut-outs with triangles. Input contour is counter-clockwise.
    mutating func shuttleShell(_ contour: [Map3DPoint],halfWidth: Float,color: UInt32,shoulder: Bool = false) {
        var indices=Array(contour.indices),triangles: [[Int]]=[]
        func cross(_ a: Map3DPoint,_ b: Map3DPoint,_ c: Map3DPoint) -> Float { (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x) }
        while indices.count>3 {
            var clipped=false
            for i in indices.indices {
                let a=indices[(i+indices.count-1)%indices.count],b=indices[i],c=indices[(i+1)%indices.count]
                guard cross(contour[a],contour[b],contour[c])>0.000001 else { continue }
                let contains=indices.contains { p in
                    p != a && p != b && p != c && cross(contour[a],contour[b],contour[p]) >= -0.000001 && cross(contour[b],contour[c],contour[p]) >= -0.000001 && cross(contour[c],contour[a],contour[p]) >= -0.000001
                }
                if !contains { triangles.append([a,b,c]);indices.remove(at:i);clipped=true;break }
            }
            precondition(clipped,"Invalid shuttle body contour")
        }
        triangles.append(indices)
        func at(_ p: Map3DPoint,_ side: Float) -> Map3DPoint { Map3DPoint(p.x,p.y,side*(halfWidth-(shoulder ? max(0,p.y-2.48)*0.30 : 0))) }
        for t in triangles {
            mesh.addFacet(t.map { at(contour[$0],1) },color:color)
            mesh.addFacet(t.reversed().map { at(contour[$0],-1) },color:color)
        }
        for i in contour.indices {
            let j=(i+1)%contour.count,a=contour[i],b=contour[j]
            mesh.addFacet([at(a,-1),at(b,-1),at(b,1),at(a,1)],color:color)
        }
    }
    mutating func shuttlePanel(_ points: [Map3DPoint],normal: Map3DPoint,color: UInt32,glows: Bool = false) {
        let start=mesh.vertices.count
        face(points,inside:points.reduce(.zero,+)*(1/Float(points.count))-normal,color:color)
        if glows { mesh.makeGlowing(from:start) }
    }
    mutating func shuttleSideWindow(_ x: Float,_ y: Float,_ z: Float,width: Float,height: Float) {
        let r: Float=0.055,a=x-width/2,b=x+width/2
        let outline=[Map3DPoint(a+r,y,z),Map3DPoint(b-r,y,z),Map3DPoint(b,y+r,z),Map3DPoint(b,y+height-r,z),Map3DPoint(b-r,y+height,z),Map3DPoint(a+r,y+height,z),Map3DPoint(a,y+height-r,z),Map3DPoint(a,y+r,z)]
        shuttlePanel(outline,normal:Map3DPoint(0,0,z>0 ? 1 : -1),color:Self.glass)
    }
}
