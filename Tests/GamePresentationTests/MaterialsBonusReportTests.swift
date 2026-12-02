import Foundation
@testable import GameCore
import GamePresentation
import XCTest

/// REVIEW-L42 P3-5 (decision 1105): where decision 1090's ample-materials
/// growth bonus holds, station by station, on three new-game lines played
/// with no player: two towns with no freight, the same with a freight line
/// of building materials, and a town to an outside connection with no
/// freight. Prints a table; asserts nothing. `BALANCE_REPORT=<days>`.
final class MaterialsBonusReportTests: XCTestCase {
    func testWhereTheAmpleMaterialsBonusHolds() throws {
        guard let value = ProcessInfo.processInfo.environment["BALANCE_REPORT"], let days = Int(value), days > 0 else {
            throw XCTSkip("set BALANCE_REPORT=<days> to print the materials bonus report")
        }
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var out: [String] = []

        var plain = try newGameLine(through: [towns[0], towns[1]])
        plain.setOutsideConnections(true)
        out += try table(&plain, days: days, title: "Two towns, no freight")

        var freighted = try newGameLine(through: [towns[0], towns[1]])
        freighted.setOutsideConnections(true)
        try addMaterialsLine(&freighted)
        out += try table(&freighted, days: days, title: "Two towns, a freight line of building materials")

        // The town nearest an edge of the map, and a station on the edge
        // beside it: an outside connection with people round it.
        let bounds = GameWorld.newGameBounds
        func edgePoint(of town: PlanPoint) -> (distance: Int64, point: PlanPoint) {
            let inset: Int64 = 32_000
            return [
                (town.x, PlanPoint(x: inset, y: town.y)),
                (bounds.width - town.x, PlanPoint(x: bounds.width - inset, y: town.y)),
                (town.y, PlanPoint(x: town.x, y: inset)),
                (bounds.height - town.y, PlanPoint(x: town.x, y: bounds.height - inset)),
            ].min { $0.0 < $1.0 }!
        }
        let town = towns.min { edgePoint(of: $0).distance < edgePoint(of: $1).distance }!
        let edge = edgePoint(of: town)
        out.append("\nThe town nearest an edge lies \(edge.distance / WorldCoordinate.unitsPerMetre) m from it.")
        // A new map's towns lie inland, so a town of 13 × 13 cells of 200
        // residents is put round the outside connection, as on a real map.
        var connected = try newGameLine(through: [edge.point, town])
        var land = connected.land.cells
        let row = Int(edge.point.y / Land.cellLength) - 6, column = Int(edge.point.x / Land.cellLength) - 6
        for r in row..<(row + 13) {
            for c in column..<(column + 13) where r >= 0 && c >= 0 && !land.contains(where: { $0.row == r && $0.column == c }) {
                land.append(LandCell(row: r, column: c, use: .residential, residents: 200, jobs: 0))
            }
        }
        try connected.setLand(land)
        out += try table(&connected, days: days, title: "A town at an outside connection, a line to the town nearest the edge, no freight")
        print(out.joined(separator: "\n"))
    }

    private func addMaterialsLine(_ world: inout GameWorld) throws {
        let passenger = try XCTUnwrap(world.lines.first)
        let train = try XCTUnwrap(world.train(id: try XCTUnwrap(passenger.assignedTrains.first)))
        for station in world.stations.map(\.id) {
            try world.buildFreightFacility(at: station)
            try world.setFreightProduct(at: station, to: .materials)
        }
        try world.setTrafficControl(false)
        let goods = try world.createLine(named: "Materials", stops: passenger.stops.reversed()).id
        try world.setLineServiceWindow(goods, to: .allDay)
        try world.setLineFreight(goods, to: true)
        try world.setLineTrainsInService(goods, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let freight = try world.purchaseTrain(named: "Freight 1").id
        try world.setTrainCars(freight, to: train.cars)
        guard case .onEdge(let traversal, let offset)? = train.position else { throw XCTSkip("the passenger train is off the track") }
        try world.placeTrain(freight, at: .onEdge(TrackTraversal(edge: traversal.edge, direction: .backward), offset: offset))
        try world.setTrainContinuation(freight, along: [], stoppingAt: offset)
        try world.setTrainMovementRate(freight, to: 512)
        try world.assignTrain(freight, to: goods)
    }

    private func table(_ world: inout GameWorld, days: Int, title: String) throws -> [String] {
        let stops = world.stations.map(\.id)
        var lines = [
            "", "### \(title), \(days) days", "",
            "| Day | Station | Outside connection | Stock (t) | Ample | Short | People in catchment | Received by train (all, t) | Used (all, t) |",
            "| --: | --: | --- | --: | --- | --- | --: | --: | --: |",
        ]
        var player = try reportPlayer(world)
        try player.advance(ticks: 1)
        var ampleDays: [StationID: Int] = [:]
        for day in 1...days {
            try player.playDay()
            let w = player.world
            for id in stops where w.hasAmpleMaterials(at: id) { ampleDays[id, default: 0] += 1 }
            guard [1, 3, 7, 14, 30, 60, 90, 180, 360].contains(day) || day == days else { continue }
            for id in stops {
                guard let station = w.station(id: id) else { continue }
                var people: Int64 = 0
                w.land.forEachCell(within: Land.catchmentRadius, of: station.location) { index, _ in
                    people += w.land.cells[index].residents + w.land.cells[index].jobs
                }
                lines.append("| \(day) | \(id.rawValue) | \(w.isOutsideConnection(id) ? "yes" : "") | \(w.materialsStock(at: id)) | \(w.hasAmpleMaterials(at: id) ? "yes" : "") | \(w.freight?.lastShort.contains(id) == true ? "yes" : "") | \(people) | \(w.freight?.materialsReceived ?? 0) | \(w.freight?.materialsUsed ?? 0) |")
            }
        }
        lines.append("")
        lines.append("Days with the bonus: " + stops.map { "station \($0.rawValue) \(ampleDays[$0] ?? 0)/\(days)" }.joined(separator: ", "))
        world = player.world
        return lines
    }
}
