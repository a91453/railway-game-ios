import Foundation

/// Audits 3D model meshes for closed, consistently oriented outward
/// counter-clockwise (CCW) topology, positive signed volume, and triangle/vertex
/// normal agreement.
///
/// Only verified closed outward CCW models are eligible for GPU `.back` face
/// culling (`MTLCullMode.back` with `MTLWinding.counterClockwise`); thin
/// double-sided sheets (glass panes, overhead wires, signs, fences) and
/// open-ended hulls keep `.none`.
public enum Map3DClosedMeshAudit {
    public struct Report: Equatable, Sendable {
        public let triangleCount: Int
        public let validTriangleCount: Int
        public let degenerateTriangleCount: Int
        public let boundaryEdgeCount: Int
        public let nonManifoldEdgeCount: Int
        public let inconsistentEdgeCount: Int
        public let oppositeDuplicateFaceCount: Int
        public let invertedNormalCount: Int
        public let hasTransparentGlass: Bool
        public let signedVolume: Double

        /// True when the mesh is a closed 2-manifold with consistent outward CCW
        /// winding (`forward == 1 && reverse == 1` on every edge), positive
        /// signed volume, matching vertex normals, zero back-to-back sheets,
        /// and no transparent glass.
        public var isClosedOutwardCCW: Bool {
            validTriangleCount >= 4
                && degenerateTriangleCount == 0
                && boundaryEdgeCount == 0
                && nonManifoldEdgeCount == 0
                && inconsistentEdgeCount == 0
                && oppositeDuplicateFaceCount == 0
                && invertedNormalCount == 0
                && !hasTransparentGlass
                && signedVolume > 1e-6
        }
    }

    private struct VertexKey: Hashable {
        let x: Int64
        let y: Int64
        let z: Int64

        init(_ v: Map3DVertex, scale: Double = 100_000.0) {
            x = Int64((Double(v.x) * scale).rounded())
            y = Int64((Double(v.y) * scale).rounded())
            z = Int64((Double(v.z) * scale).rounded())
        }

        static func < (lhs: VertexKey, rhs: VertexKey) -> Bool {
            if lhs.x != rhs.x { return lhs.x < rhs.x }
            if lhs.y != rhs.y { return lhs.y < rhs.y }
            return lhs.z < rhs.z
        }
    }

    private struct UndirectedEdge: Hashable {
        let a: VertexKey
        let b: VertexKey

        init(_ u: VertexKey, _ v: VertexKey) {
            if u < v {
                a = u
                b = v
            } else {
                a = v
                b = u
            }
        }
    }

    private struct FaceKey: Hashable {
        let a: VertexKey
        let b: VertexKey
        let c: VertexKey

        init(_ k0: VertexKey, _ k1: VertexKey, _ k2: VertexKey) {
            var s0 = k0
            var s1 = k1
            var s2 = k2
            if s1 < s0 { swap(&s0, &s1) }
            if s2 < s1 {
                swap(&s1, &s2)
                if s1 < s0 { swap(&s0, &s1) }
            }
            a = s0
            b = s1
            c = s2
        }
    }

    private struct EdgeCounts {
        var forward: Int = 0
        var reverse: Int = 0
    }

    private static func recordEdge(_ u: VertexKey, _ v: VertexKey, into edges: inout [UndirectedEdge: EdgeCounts]) {
        let edge = UndirectedEdge(u, v)
        if u < v {
            edges[edge, default: EdgeCounts()].forward += 1
        } else {
            edges[edge, default: EdgeCounts()].reverse += 1
        }
    }

    private static func isInvertedNormal(_ v: Map3DVertex, nx: Double, ny: Double, nz: Double) -> Bool {
        let dot = nx * Double(v.nx) + ny * Double(v.ny) + nz * Double(v.nz)
        return !dot.isFinite || dot <= 0.0
    }

    /// Audits `vertices` (3 vertices per triangle in model space).
    public static func audit(_ vertices: [Map3DVertex]) -> Report {
        let triangleCount = vertices.count / 3
        guard vertices.count >= 12, vertices.count.isMultiple(of: 3) else {
            let hasGlass = vertices.contains(where: \.isTransparentGlass)
            return Report(
                triangleCount: triangleCount,
                validTriangleCount: 0,
                degenerateTriangleCount: triangleCount,
                boundaryEdgeCount: 0,
                nonManifoldEdgeCount: 0,
                inconsistentEdgeCount: 0,
                oppositeDuplicateFaceCount: 0,
                invertedNormalCount: 0,
                hasTransparentGlass: hasGlass,
                signedVolume: 0
            )
        }

        // Shift coordinates to bounding-box origin for numerically stable signed volume.
        var minX = Double.infinity, minY = Double.infinity, minZ = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity, maxZ = -Double.infinity
        var hasTransparentGlass = false
        for v in vertices {
            if v.isTransparentGlass { hasTransparentGlass = true }
            let vx = Double(v.x), vy = Double(v.y), vz = Double(v.z)
            if vx < minX { minX = vx }
            if vy < minY { minY = vy }
            if vz < minZ { minZ = vz }
            if vx > maxX { maxX = vx }
            if vy > maxY { maxY = vy }
            if vz > maxZ { maxZ = vz }
        }
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let cz = (minZ + maxZ) * 0.5

        var edges: [UndirectedEdge: EdgeCounts] = [:]
        edges.reserveCapacity(triangleCount * 3 / 2)
        var faces: [FaceKey: (plus: Int, minus: Int)] = [:]
        faces.reserveCapacity(triangleCount)

        var validTriangles = 0
        var degenerateTriangles = 0
        var invertedNormals = 0
        var volume6 = 0.0

        for first in stride(from: 0, to: vertices.count, by: 3) {
            let v0 = vertices[first]
            let v1 = vertices[first + 1]
            let v2 = vertices[first + 2]

            let k0 = VertexKey(v0)
            let k1 = VertexKey(v1)
            let k2 = VertexKey(v2)

            let ax = Double(v0.x) - cx, ay = Double(v0.y) - cy, az = Double(v0.z) - cz
            let bx = Double(v1.x) - cx, by = Double(v1.y) - cy, bz = Double(v1.z) - cz
            let px = Double(v2.x) - cx, py = Double(v2.y) - cy, pz = Double(v2.z) - cz

            let e1x = bx - ax, e1y = by - ay, e1z = bz - az
            let e2x = px - ax, e2y = py - ay, e2z = pz - az
            let crossX = e1y * e2z - e1z * e2y
            let crossY = e1z * e2x - e1x * e2z
            let crossZ = e1x * e2y - e1y * e2x
            let crossLen = (crossX * crossX + crossY * crossY + crossZ * crossZ).squareRoot()

            if k0 == k1 || k1 == k2 || k2 == k0 || !crossLen.isFinite || crossLen <= 1e-10 {
                degenerateTriangles += 1
                continue
            }

            validTriangles += 1

            let nx = crossX / crossLen
            let ny = crossY / crossLen
            let nz = crossZ / crossLen
            if isInvertedNormal(v0, nx: nx, ny: ny, nz: nz)
                || isInvertedNormal(v1, nx: nx, ny: ny, nz: nz)
                || isInvertedNormal(v2, nx: nx, ny: ny, nz: nz) {
                invertedNormals += 1
            }

            // 6 * signed tetrahedron volume: dot(a, cross(b, p))
            let bCrossPx = by * pz - bz * py
            let bCrossPy = bz * px - bx * pz
            let bCrossPz = bx * py - by * px
            volume6 += ax * bCrossPx + ay * bCrossPy + az * bCrossPz

            recordEdge(k0, k1, into: &edges)
            recordEdge(k1, k2, into: &edges)
            recordEdge(k2, k0, into: &edges)

            // Track unordered vertex-triple orientation parity to catch back-to-back sheets.
            let faceKey = FaceKey(k0, k1, k2)
            let parity = ((k0 < k1 ? 0 : 1) + (k1 < k2 ? 0 : 1) + (k0 < k2 ? 0 : 1)) & 1
            if parity == 0 {
                faces[faceKey, default: (0, 0)].plus += 1
            } else {
                faces[faceKey, default: (0, 0)].minus += 1
            }
        }

        var boundaryEdges = 0
        var nonManifoldEdges = 0
        var inconsistentEdges = 0
        for counts in edges.values {
            let total = counts.forward + counts.reverse
            if total == 1 {
                boundaryEdges += 1
            } else if total > 2 {
                nonManifoldEdges += 1
            }
            if counts.forward != counts.reverse {
                inconsistentEdges += 1
            }
        }

        var oppositeDuplicates = 0
        for counts in faces.values where counts.plus > 0 && counts.minus > 0 {
            oppositeDuplicates += min(counts.plus, counts.minus)
        }

        return Report(
            triangleCount: triangleCount,
            validTriangleCount: validTriangles,
            degenerateTriangleCount: degenerateTriangles,
            boundaryEdgeCount: boundaryEdges,
            nonManifoldEdgeCount: nonManifoldEdges,
            inconsistentEdgeCount: inconsistentEdges,
            oppositeDuplicateFaceCount: oppositeDuplicates,
            invertedNormalCount: invertedNormals,
            hasTransparentGlass: hasTransparentGlass,
            signedVolume: volume6 / 6.0
        )
    }

    /// Audits `model`.
    public static func audit(_ model: Map3DModelPack.Model) -> Report {
        audit(model.vertices)
    }

    /// Computes the set of model indices in `models` verified as closed outward CCW.
    public static func closedCCWModelIndices(in models: [Map3DModelPack.Model]) -> Set<Int> {
        let flags = Map3DParallel.map(models.count) { index in
            audit(models[index]).isClosedOutwardCCW
        }
        var result = Set<Int>()
        for (index, ok) in flags.enumerated() where ok {
            result.insert(index)
        }
        return result
    }
}
