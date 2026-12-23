import Foundation
import GameCore
import Map3DMeshData

// Formosa Boulevard station's (美麗島站) four glass entrances round its
// roundabout, decision 1884, in place of decision 321's two glass
// pyramids: the local studio's model, each entrance inside OpenStreetMap's
// outline of it (ways 214524876 to 214524879, ODbL) and its shape read from
// photographs, written here by `tools/landmarks/glb_to_swift.py --turn 0`
// (``encoded``).

/// The four entrances: two leaning wings of glass that meet as hands in
/// prayer, their tips to the roundabout and their doorways away from it.
enum Map3DFormosaEntrances {
    /// steelWhite, metalSilver, panePale, paneMid, paneDeep, mastLouvre,
    /// doorShade, graniteDark, groove, stepStone, planterGreen: all
    /// existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.tymetroSilver,
        Map3DPalette.commPanelGlass,
        Map3DPalette.glazing,
        Map3DPalette.paneSky,
        Map3DPalette.steel,
        Map3DPalette.arcade,
        Map3DPalette.slateRoofTile,
        Map3DPalette.tymetroHardware,
        Map3DPalette.tymetroSteel,
        Map3DPalette.park,
    ]
    /// The base under each entrance: its planter wall's dark granite,
    /// carried down to the ground.
    static let baseColour = Map3DPalette.slateRoofTile

    /// The model's origin: the station's place in the catalogue
    /// (``Map3DStationKit/stations``).
    static let latitude = 22.631365, longitude = 120.301992

    /// The middle of each entrance's plan, exits 1 to 4 (north-west,
    /// south-west, south-east, north-east), metres east and north of the
    /// origin.
    static let middles: [LandmarkMesh.P2] = [(-44.79, 30.22), (-47.62, -31.58), (25.05, -31.56), (29.30, 39.33)]

    /// How far each exit stands from its surveyed place, metres east and
    /// north: exit 2's planter is 2.3 m from the base map's centre line of
    /// 中正四路, whose lanes the game draws 4.5 m to that side, so it stands
    /// 2.6 m back from the road, on its pavement.
    static let setBacks: [LandmarkMesh.P2] = [(0, 0), (0.91, -2.44), (0, 0), (0, 0)]

    /// Where `middle` is on the Earth: the metres a degree the studio's
    /// survey took.
    static func place(of middle: LandmarkMesh.P2) -> (latitude: Double, longitude: Double) {
        (latitude + Double(middle.y) / 110_574, longitude + Double(middle.x) / (111_320 * cos(latitude * .pi / 180)))
    }

    /// Exits 1 to 4, each round its own middle (+x east, +y north, +z up),
    /// in full close by or their far models; empty if the model does not
    /// decode (`Map3DKaohsiungLandmarksTests` keeps that from happening).
    static func models(full: Bool) -> [LandmarkMesh] {
        let name = full ? "tw-kaohsiung-formosa-boulevard" : "tw-kaohsiung-formosa-boulevard-far"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let all = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: palette, glass: [])
        else { return [] }
        var exits = middles.map { _ in LandmarkMesh(full: full) }
        for at in stride(from: 0, to: all.indices.count, by: 3) {
            let corners = all.indices[at..<(at + 3)].map { all.vertices[Int($0)] }
            let x = corners.reduce(0) { $0 + $1.x } / 3, y = corners.reduce(0) { $0 + $1.y } / 3
            // The entrances are 35 m apart: each face is the nearest's.
            guard let exit = middles.indices.min(by: { hypot(x - middles[$0].x, y - middles[$0].y) < hypot(x - middles[$1].x, y - middles[$1].y) })
            else { continue }
            let base = UInt32(exits[exit].vertices.count)
            exits[exit].vertices += corners.map { v in
                Map3DVertex(Map3DPoint(v.x - middles[exit].x, v.y - middles[exit].y, v.z), normal: Map3DPoint(v.nx, v.ny, v.nz),
                            color: v.color, u: v.u, v: v.v, layer: v.layer)
            }
            exits[exit].indices += [base, base + 1, base + 2]
        }
        return exits
    }
}

extension Map3DFormosaEntrances {
    static var encoded: [String: String] { Map3DMeshData.Map3DFormosaEntrancesMesh.encoded }
}

extension Map3DScene.Builder {
    /// Decision 1884: the outline of the ground each of 美麗島's entrances
    /// takes, where it stands in the scene, at height 0.
    func formosaOutlines(frame: RealWorldFrame) -> [[Map3DPoint]] {
        Map3DFormosaEntrances.models(full: false).enumerated().map { exit, model in
            let centre = formosaCentre(exit, frame: frame)
            return (model.footOutline()?.ring ?? []).map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) }
        }
    }

    private func formosaCentre(_ exit: Int, frame: RealWorldFrame) -> Map3DPoint {
        let middle = Map3DFormosaEntrances.middles[exit], back = Map3DFormosaEntrances.setBacks[exit]
        let place = Map3DFormosaEntrances.place(of: (middle.x + back.x, middle.y + back.y))
        let world = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        return point(x: world.x, y: world.y, height: 0)
    }

    /// Decision 1884: 美麗島's four entrances where the real ones stand, once
    /// for the lines' stations there, each on the highest drawn ground under
    /// its own outline with a granite base down to the lowest (the ground
    /// falls round the roundabout); not one the open track or a platform
    /// comes by. No real building, street light or tree stands in them.
    mutating func addFormosaEntrances(frame: RealWorldFrame) {
        guard state.stations.formosaOutlines.isEmpty else { return }
        let outlines = formosaOutlines(frame: frame)
        let near = Map3DFormosaEntrances.models(full: true), far = Map3DFormosaEntrances.models(full: false)
        guard near.count == outlines.count, far.count == outlines.count else { return }
        for (exit, outline) in outlines.enumerated() where outline.count >= 3 && isClearOfOpenTrack(outline) {
            let centre = formosaCentre(exit, frame: frame)
            guard let yard = yard(under: near[exit], colour: Map3DFormosaEntrances.baseColour, centre: centre, rotation: 0) else { continue }
            let based = yard.top - yard.bottom - LandmarkMesh.plinthTuck >= Map3DTaipeiLandmark.partLeast
            let key = key(of: centre)
            for full in [true, false] where !full || !isCoarse(key) {
                var model = full ? near[exit] : far[exit]
                if based { model.addPlinth(yard.ring, top: yard.top, bottom: yard.bottom, colour: yard.colour) }
                var mesh = model.placed(origin: centre, ground: yard.ground, rotation: 0)
                Map3DLook.restyle(&mesh, keeping: keptColours, strength: Map3DStationKit.houseLook)
                if full {
                    ownColourNear[key, default: Map3DMesh()].append(mesh)
                } else {
                    ownColourFar[key, default: Map3DMesh()].append(mesh)
                }
            }
            let footprint = outline.map { Map3DPoint($0.x, yard.ground, $0.z) }
            state.stations.formosaOutlines.append(footprint)
            state.stations.houseFootprints.append(footprint)
            state.stations.stationOutlines.append(StationOutline(footprint, margin: Self.stationOutlineMargin))
        }
        let standing = state.stations.formosaOutlines
        guard !standing.isEmpty else { return }
        for (key, instances) in props {
            props[key] = instances.filter { instance in
                let foot = Map3DPoint(instance.transform[12], 0, instance.transform[14])
                return !standing.contains { Self.inside(foot, [$0]) }
            }
        }
    }
}
