import Foundation
#if canImport(Glibc)
import Glibc
#elseif os(Android)
import Android
#endif
@testable import GameCore
import XCTest

/// Every route of a synthetic network of many stations, timed, with the
/// process's peak memory (派工單 BB: the searches of #1385 kept a copy of
/// themselves at every call, past 1 GB at 120 stations). Run on request:
///
///     PASSENGER_ROUTE_SYNTHETIC=200 swift test -c release --filter PassengerRouteMemoryReportTests
///
/// `PASSENGER_ROUTE_SYNTHETIC` is the number of stations: a line for
/// every five, both ways, of 12 to 21 stations, with walks between
/// stations near each other. Each origin asks every destination its three
/// routes, as a passenger plan does. The checksum of the routes compares
/// two builds.
final class PassengerRouteMemoryReportTests: XCTestCase {
    func testEveryRouteOfASyntheticNetwork() throws {
        guard let stations = Int(ProcessInfo.processInfo.environment["PASSENGER_ROUTE_SYNTHETIC"] ?? "") else {
            throw XCTSkip("set PASSENGER_ROUTE_SYNTHETIC=<stations> to time a synthetic network")
        }
        var random = SplitMix64(seed: 0xBB_2026_1028)
        let ids = (1...stations).map { StationID(rawValue: $0) }
        var paths: [PassengerRouteGraph.ServicePath] = []
        for line in 1...max(1, stations / 5) {
            let calls = Array(random.shuffled(ids).prefix(12 + random.below(10)))
            let runs = (1..<calls.count).map { _ in Int64(90 + random.below(300)) }
            let headway = Int64(300 + random.below(900))
            for direction in [LineDirection.outbound, .inbound] {
                let forward = direction == .outbound
                paths.append(PassengerRouteGraph.ServicePath(
                    line: LineID(rawValue: line), pattern: nil, direction: direction,
                    stations: forward ? calls : calls.reversed(), runSeconds: forward ? runs : runs.reversed(),
                    headway: headway, isRing: false, dwellSeconds: 30))
            }
        }
        let metre = WorldCoordinate.unitsPerMetre
        let points = ids.map { _ in PlanPoint(x: Int64(random.below(20_000)) * metre, y: Int64(random.below(20_000)) * metre) }
        var walks: [StationID: [PassengerWalk]] = [:]
        for (from, origin) in ids.enumerated() {
            for (to, destination) in ids.enumerated() where to != from {
                if let walk = PassengerWalk(from: points[from], to: points[to], station: destination) {
                    walks[origin, default: []].append(walk)
                }
            }
        }
        let graph = PassengerRouteGraph(paths: paths, walks: walks, closed: [])
        var searches = PassengerRouteSearches(graph: graph)
        var checksum: UInt64 = 0xcbf2_9ce4_8422_2325
        var routes = 0
        let clock = ContinuousClock()
        let spent = clock.measure {
            for origin in ids {
                for destination in ids where destination != origin {
                    for route in searches.routes(from: origin, to: destination, limit: 3, choicesOnly: false).sorted(by: passengerRoutePrecedes) {
                        routes += 1
                        for byte in String(describing: route).utf8 {
                            checksum = (checksum ^ UInt64(byte)) &* 0x100_0000_01b3
                        }
                    }
                }
            }
        }
        print("stations \(stations), paths \(paths.count), routes \(routes), checksum \(String(checksum, radix: 16)), "
            + "time \(spent), searches with rides banned \(searches.boundedSearches), peak memory \(Self.peakMegabytes()) MB")
    }

    /// The process's peak resident memory (`getrusage`'s `ru_maxrss`:
    /// kilobytes on Linux and Android, bytes on Apple's systems).
    static func peakMegabytes() -> Int {
        var usage = rusage()
        #if canImport(Darwin)
        getrusage(RUSAGE_SELF, &usage)
        return Int(usage.ru_maxrss) / 1_048_576
        #elseif os(Android)
        // Bionic takes a plain Int32 `who`, like Darwin; the kernel still
        // reports kilobytes, like glibc (decision 1103).
        getrusage(RUSAGE_SELF, &usage)
        return Int(usage.ru_maxrss) / 1_024
        #else
        getrusage(__rusage_who_t(RUSAGE_SELF.rawValue), &usage)
        return Int(usage.ru_maxrss) / 1_024
        #endif
    }
}
