import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// `tools/layout-overview/`: writes the meshes the game draws for the
/// player's school, hospital, hotels and department stores on their
/// plots and for the small station
/// kinds, for `render.py` to draw with a depth buffer. Does nothing unless
/// `LAYOUT_OVERVIEW_DIR` names a directory (it is a tool, not a check).
final class LayoutOverviewDumpTests: XCTestCase {
    /// The mesh as `render.py` reads it: little-endian counts, each vertex
    /// x, y (up), z, normal, colour (`Map3DVertex.color`), layer, then the
    /// indices; then the ground pad's colour (0 for none) and the plot's
    /// side in metres. `roof`, when given, stands for the player's roof
    /// colour the game swaps by the building.
    private func write(_ mesh: Map3DMesh, pad: UInt32?, side: Float, roof: UInt32? = nil, to url: URL) throws {
        var data = Data()
        func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        put(UInt32(mesh.vertices.count))
        put(UInt32(mesh.indices.count))
        for v in mesh.vertices {
            for value in [v.x, v.y, v.z, v.nx, v.ny, v.nz] { put(value) }
            put(roof != nil && v.color == Map3DPalette.playerRoof ? roof! : v.color)
            put(v.layer)
        }
        for index in mesh.indices { put(index) }
        put(pad ?? 0)
        put(side)
        try data.write(to: url)
    }

    private func station(_ profile: Map3DStationKit.Profile, tier: Int) -> Map3DStationKit.Station {
        Map3DStationKit.Station(id: "s", name: "s", system: "player", latitude: 0, longitude: 0, lines: [],
                                profile: profile, tier: tier, seed: 0, planned: false, isLandmark: false)
    }

    func testWriteTheMeshes() throws {
        guard let path = ProcessInfo.processInfo.environment["LAYOUT_OVERVIEW_DIR"] else { throw XCTSkip("LAYOUT_OVERVIEW_DIR not set") }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Decision 398's sequel: the hotel and department store too, each
        // studio model's colour groups and far versions.
        for kind in [PlacedBuildingKind.school, .hospital, .hotel, .departmentStore, .amusementPark] {
            // 3,072 world units are a school's 46 m (Map3DPlayerSchoolHospitalTests).
            let side = Float(kind.side) * 46 / 3_072
            for (look, layout) in try XCTUnwrap(Map3DScene.Builder.placedKitLayouts[kind]).enumerated() {
                // A layout whose roofs go by the building, its roofs in the first colour.
                try write(layout.mesh, pad: layout.pad, side: side, roof: layout.recolours ? Map3DScene.Builder.placedRoofs[0] : nil,
                          to: directory.appendingPathComponent("\(kind)-\(look).bin"))
                for (group, variant) in layout.variants.enumerated() {
                    try write(variant.mesh, pad: layout.pad, side: side, to: directory.appendingPathComponent("\(kind)-\(look)-\(group).bin"))
                    try write(variant.far, pad: layout.pad, side: side, to: directory.appendingPathComponent("\(kind)-\(look)-\(group)-far.bin"))
                }
            }
        }
        let stations: [(String, Map3DStationKit.Profile, Int, StationExpansion?, Bool)] = [
            ("hk-2f", .regional, 1, nil, true), ("hk-2f-concourse", .regional, 1, .concourse, true),
            ("hk-2f-hall", .regional, 1, .hall, true), ("hk-1f-hall", .regional, 3, .hall, true),
            ("hk-halt-concourse", .halt, 3, .concourse, true), ("tw-2f-hall", .regional, 1, .hall, false),
        ]
        for (name, profile, tier, expansion, hongKong) in stations {
            var kit = StationKitBuilder()
            kit.hongKong = hongKong
            kit.genericHouse(station(profile, tier: tier), expansion: expansion)
            try write(kit.mesh, pad: nil, side: 0, to: directory.appendingPathComponent("station-\(name).bin"))
        }
        // Decision 922: Japan's wooden station, a regional one not expanded.
        var wooden = StationKitBuilder()
        wooden.japanese = true
        wooden.genericHouse(station(.regional, tier: 3), expansion: nil)
        try write(wooden.mesh, pad: nil, side: 0, to: directory.appendingPathComponent("station-jp-wooden.bin"))
        // Its later note (2026-12-02): the modern one, here a station with
        // shops.
        var modern = StationKitBuilder()
        modern.japanese = true
        modern.commerce = .convenienceStore
        modern.genericHouse(station(.regional, tier: 3), expansion: nil)
        try write(modern.mesh, pad: nil, side: 0, to: directory.appendingPathComponent("station-jp-modern.bin"))
        // Decision 936: Fukuoka's footbridge over two tracks between two
        // side platforms, near and far.
        for far in [false, true] {
            try write(footbridge(.japan, far: far), pad: nil, side: 0,
                      to: directory.appendingPathComponent("footbridge-jp\(far ? "-far" : "").bin"))
        }
    }

    /// A footbridge as `Map3DScene.Builder` lays one: a tower on each of
    /// two side platforms 10.8 m apart, the spans between them, a wall at
    /// each end, a pier between the tracks.
    private func footbridge(_ style: Map3DStationFootbridge.Style, far: Bool) throws -> Map3DMesh {
        typealias Bridge = Map3DStationFootbridge
        let stair = try XCTUnwrap(Bridge.model(style, .stair, far: far)), span = try XCTUnwrap(Bridge.model(style, .span, far: far))
        let pier = try XCTUnwrap(Bridge.model(style, .pier, far: far)), end = try XCTUnwrap(Bridge.model(style, .end, far: far))
        let forward = Map3DPoint(1, 0, 0), right = Map3DPoint(0, 0, 1), top = Map3DScene.Builder.platformHeight
        let leftward: Float = Map3DPoint.up.cross(forward).dot(right) >= 0 ? 1 : -1
        func at(_ lateral: Float, _ height: Float) -> Map3DPoint { Map3DPoint(0, height, 0) + right * lateral }
        let towers: [Float] = [-5.4, 5.4]
        var mesh = Map3DMesh()
        for tower in towers { Bridge.add(stair, to: &mesh, at: at(tower, top) - forward * Bridge.corridorAxis, forward: forward) }
        let spans = Bridge.spans(from: towers[0], to: towers[1])
        for number in 0..<spans.count {
            let lateral = towers[0] + Bridge.towerHalfWidth + spans.length * (Float(number) + 0.5)
            Bridge.add(span, to: &mesh, at: at(lateral, top + Bridge.deck), forward: forward, stretch: spans.length / Bridge.spanLength)
        }
        let outer = Bridge.towerHalfWidth + Bridge.endHalf
        Bridge.add(end, to: &mesh, at: at(towers[0] - outer, top + Bridge.deck), forward: forward * -leftward)
        Bridge.add(end, to: &mesh, at: at(towers[1] + outer, top + Bridge.deck), forward: forward * leftward)
        Bridge.add(pier, to: &mesh, at: at(0, 0), forward: forward)
        return mesh
    }
}
