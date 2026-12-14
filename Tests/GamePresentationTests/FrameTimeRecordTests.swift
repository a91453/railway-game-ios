import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 421 (V1): the frame time record's statistics, from samples
/// written out here.
final class FrameTimeRecordTests: XCTestCase {
    private let context2D = FrameTimeContext(screen: .map2D, speed: "normal", stations: 32, lines: 5)
    private let context3D = FrameTimeContext(screen: .map3D, speed: "normal", stations: 32, lines: 5,
                                             map3D: "automatic, standard full · moving 600000 + scene 1600000 triangles")

    /// Beats `intervals` milliseconds apart, from `start` seconds.
    private func beat(_ meter: FrameTimeMeter, _ intervals: [Double], from start: Double = 100) {
        var time = start
        meter.frame(at: time)
        for interval in intervals {
            time += interval / 1_000
            meter.frame(at: time)
        }
    }

    func testMedianAndPercentilesByNearestRank() {
        var distribution = FrameTimeDistribution()
        // 100 samples: 1.0 … 100.0 ms.
        for value in 1...100 { distribution.add(Double(value)) }
        let summary = distribution.summary
        XCTAssertEqual(summary?.count, 100)
        XCTAssertEqual(summary?.median, 50)
        XCTAssertEqual(summary?.p95, 95)
        XCTAssertEqual(summary?.p99, 99)
        XCTAssertEqual(summary?.longest, 100)
        // Nearest rank: of four, the median is the second.
        var four = FrameTimeDistribution()
        for value in [16.7, 16.6, 33.3, 16.8] { four.add(value) }
        XCTAssertEqual(four.percentile(0.5), 16.7)
        XCTAssertEqual(four.percentile(0.95), 33.3)
        XCTAssertEqual(four.percentile(1), 33.3)
    }

    func testStepsAreTenthsThenWholeMillisecondsThenTheLongest() {
        var distribution = FrameTimeDistribution()
        for value in [8.33, 99.94, 99.96, 250.4, 1_999.4, 2_500, 3_100.5] { distribution.add(value) }
        XCTAssertEqual(distribution.percentile(1.0 / 7), 8.3)
        XCTAssertEqual(distribution.percentile(2.0 / 7), 99.9)
        XCTAssertEqual(distribution.percentile(3.0 / 7), 100, "rounds up into whole milliseconds")
        XCTAssertEqual(distribution.percentile(4.0 / 7), 250)
        XCTAssertEqual(distribution.percentile(5.0 / 7), 1_999)
        XCTAssertEqual(distribution.percentile(6.0 / 7), 3_100.5, "past 2 s, the longest")
        XCTAssertEqual(distribution.longest, 3_100.5)
        // Nothing negative, nothing not a number.
        var odd = FrameTimeDistribution()
        odd.add(-3)
        odd.add(.nan)
        XCTAssertEqual(odd.count, 1)
        XCTAssertEqual(odd.percentile(0.5), 0)
        XCTAssertNil(FrameTimeDistribution().summary, "no sample, no summary")
    }

    func testStallsCountFromExactlyFiftyHundredAndTwoHundredFifty() {
        let meter = FrameTimeMeter()
        meter.begin(context2D, at: 100, wall: 1_000)
        beat(meter, [16.7, 49.9, 50, 99.9, 100, 249.9, 250, 16.7, 16.7, 16.7, 400])
        let segment = meter.end(at: 200)
        XCTAssertEqual(segment?.stalls, FrameTimeStalls(short: 2, long: 2, severe: 2))
        XCTAssertEqual(segment?.stalls.total, 6)
        XCTAssertEqual(segment?.longest?.milliseconds, 400)
        XCTAssertEqual(segment?.intervals?.count, 11)
        XCTAssertEqual(segment?.intervals?.longest, 400)
    }

    func testTheLongestStallSaysWhenAndInWhatContext() throws {
        let meter = FrameTimeMeter()
        meter.begin(context3D, at: 10, wall: 1_761_000_000)
        // Ten 16.7 ms intervals, a 180 ms stall, ten more, a 120 ms one.
        beat(meter, Array(repeating: 16.7, count: 10) + [180] + Array(repeating: 16.7, count: 10) + [120], from: 10)
        let segment = try XCTUnwrap(meter.end(at: 20))
        let longest = try XCTUnwrap(segment.longest)
        XCTAssertEqual(longest.milliseconds, 180)
        XCTAssertEqual(longest.at, 0.3, "10 × 16.7 ms + 180 ms in, to a tenth")
        XCTAssertTrue(longest.parts.isEmpty, "3D has no 2D parts")
        XCTAssertEqual(segment.context, context3D)
        XCTAssertEqual(segment.began, 1_761_000_000)
        XCTAssertEqual(segment.seconds, 10)
        XCTAssertEqual(segment.intervals?.median, 16.7)
    }

    func testFramesThatNeverReachedTheScreenAreCountedApart() {
        let meter = FrameTimeMeter()
        meter.begin(context3D, at: 0, wall: 0)
        beat(meter, Array(repeating: 16.7, count: 10), from: 1)
        meter.frame(at: 0)
        meter.frame(at: 0)
        let segment = meter.end(at: 2)
        XCTAssertEqual(segment?.notPresented, 2)
        XCTAssertEqual(segment?.intervals?.count, 10, "not among the intervals")
        XCTAssertEqual(segment?.stalls.total, 0)
    }

    func testAnEmptyOrShortStretchIsNotKeptAndAnEmptyLogSaysNothing() {
        let meter = FrameTimeMeter()
        XCTAssertNil(meter.end(at: 1), "nothing begun")
        meter.begin(context2D, at: 0, wall: 0)
        XCTAssertNil(meter.end(at: 1), "no frame")
        meter.begin(context2D, at: 0, wall: 0)
        beat(meter, Array(repeating: 16.7, count: FrameTimeMeter.fewestIntervals - 1))
        XCTAssertNil(meter.end(at: 1), "too few intervals")
        XCTAssertNil(FrameTimeLog().reportText(in: .english))
        XCTAssertEqual(FrameTimeLog.decoded(Data("not json".utf8)), FrameTimeLog())
    }

    func testAStretchEndsWhenTheScreenOrSpeedChangesOrItRunsTooLong() {
        let meter = FrameTimeMeter()
        XCTAssertNil(meter.update(context2D, at: 0, wall: 0), "begins one")
        beat(meter, Array(repeating: 16.7, count: 20), from: 0.5)
        var more = context2D
        more.stations = 40
        XCTAssertNil(meter.update(more, at: 1, wall: 1), "the counts are only the latest")
        XCTAssertEqual(meter.context?.stations, 40)
        var faster = more
        faster.speed = "double"
        let ended = meter.update(faster, at: 2, wall: 2)
        XCTAssertEqual(ended?.context.stations, 40)
        XCTAssertEqual(ended?.context.speed, "normal")
        XCTAssertEqual(meter.context?.speed, "double")
        beat(meter, Array(repeating: 16.7, count: 20), from: 3)
        XCTAssertNil(meter.update(faster, at: 2 + FrameTimeMeter.longestSegment - 1, wall: 0))
        XCTAssertNotNil(meter.update(faster, at: 2 + FrameTimeMeter.longestSegment, wall: 0), "too long: a new one")
    }

    /// Decision 1244: a stretch keeps, of the frame that drew the most
    /// triangles, what they were (the still scene, the sun's shadow map,
    /// the rest) and the rung it was drawn on, and its report says so
    /// after the most; a record kept before reads as it did.
    func testTheFrameWithTheMostTrianglesIsTakenApart() throws {
        let meter = FrameTimeMeter()
        meter.begin(context3D, at: 0, wall: 0)
        beat(meter, Array(repeating: 16.7, count: 12), from: 1)
        let rung = Map3DLoadLevel(tier: .higher, streets: .full).summary
        meter.drew(cpuMilliseconds: 5, triangles: 900_000, drawCalls: 200, chunks: 90, peak: FrameTimePeak(scene: 700_000, sunMap: 0, level: rung))
        meter.drew(cpuMilliseconds: 5, triangles: 2_540_868, drawCalls: 407, chunks: 140,
                   peak: FrameTimePeak(scene: 1_400_000, sunMap: 900_000, level: rung, camera: 148))
        // A later, lighter frame on a lower rung: the most stays the heavy frame's.
        meter.drew(cpuMilliseconds: 5, triangles: 800_000, drawCalls: 420, chunks: 150,
                   peak: FrameTimePeak(scene: 600_000, sunMap: 0, level: Map3DLoadLevel.all[0].summary))
        let segment = try XCTUnwrap(meter.end(at: 3))
        XCTAssertEqual(segment.triangles, 2_540_868)
        XCTAssertEqual(segment.drawCalls, 420, "each its most, as before")
        XCTAssertEqual(segment.chunks, 150)
        XCTAssertEqual(segment.peak, FrameTimePeak(scene: 1_400_000, sunMap: 900_000, level: rung, camera: 148))
        var log = FrameTimeLog()
        log.add(segment)
        let said = "that frame: scene budgeted 1400000, sun map 900000, the rest 240868, camera 148 m; "
            + "higher full · moving 1000000 + scene 2400000 triangles"
        XCTAssertTrue(try XCTUnwrap(log.reportText(in: .english)).contains("most 2540868 triangles, 420 draw calls, 150 chunks (\(said))"))
        XCTAssertTrue(try XCTUnwrap(log.reportText(in: .traditionalChinese)).contains("最多 2540868 三角形、420 draw call、150 場景塊 (\(said))"))
        // A frame with nothing said of it (an older caller) takes the last one's away.
        let plain = FrameTimeMeter()
        plain.begin(context3D, at: 0, wall: 0)
        beat(plain, Array(repeating: 16.7, count: 12), from: 1)
        plain.drew(cpuMilliseconds: 5, triangles: 100, drawCalls: 1, chunks: 1, peak: FrameTimePeak(scene: 90, sunMap: 0))
        plain.drew(cpuMilliseconds: 5, triangles: 200, drawCalls: 1, chunks: 1)
        XCTAssertNil(try XCTUnwrap(plain.end(at: 3)).peak)
        // A record kept before decision 1244 still reads, with no such part.
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(segment)) as? [String: Any]
        old?["peak"] = nil
        let read = try JSONDecoder().decode(FrameTimeSegment.self, from: JSONSerialization.data(withJSONObject: try XCTUnwrap(old)))
        XCTAssertNil(read.peak)
        XCTAssertEqual(read.triangles, 2_540_868)
        XCTAssertFalse(read.lines(in: .english).joined().contains("that frame"))
    }

    /// Decision 1432 (MEAS-0): every frame's four stages are counted into
    /// the stretch's (the sun's shadow map only over the frames that drew
    /// it again), the frame with the most triangles keeps its own, the
    /// four draw calls add up to that frame's, and the report says both in
    /// either language.
    func testAFramesFourStagesAreTimedAndTheirDrawCallsAddUp() throws {
        func stages(sun: (Double, Int)? = nil, _ opaque: (Double, Int), _ moving: (Double, Int), _ late: (Double, Int)) -> FrameTimePasses {
            FrameTimePasses(
                sunShadow: sun.map { FrameTimePasses.Pass(milliseconds: $0.0, drawCalls: $0.1) },
                opaqueScene: FrameTimePasses.Pass(milliseconds: opaque.0, drawCalls: opaque.1),
                movingItems: FrameTimePasses.Pass(milliseconds: moving.0, drawCalls: moving.1),
                translucentAndLate: FrameTimePasses.Pass(milliseconds: late.0, drawCalls: late.1)
            )
        }
        let light = stages((3.0, 120), (1.0, 50), (0.4, 30))
        let heavy = stages(sun: (2.0, 100), (4.0, 200), (1.5, 60), (0.5, 47))
        let lighter = stages((2.0, 110), (0.5, 40), (0.3, 20))
        XCTAssertEqual(heavy.drawCalls, 407, "the four stages' are the frame's")
        XCTAssertEqual(heavy.milliseconds, 8)
        XCTAssertEqual(light.drawCalls, 200, "no sun map drawn: three stages")
        // A stage's time is kept to a hundredth, and is never below 0.
        XCTAssertEqual(FrameTimePasses.Pass(milliseconds: 3.14159, drawCalls: 1).milliseconds, 3.14)
        XCTAssertEqual(FrameTimePasses.Pass(milliseconds: -2, drawCalls: 1).milliseconds, 0)
        XCTAssertEqual(FrameTimePasses.Pass(milliseconds: .nan, drawCalls: 1).milliseconds, 0)

        let meter = FrameTimeMeter()
        meter.begin(context3D, at: 0, wall: 0)
        beat(meter, Array(repeating: 16.7, count: 12), from: 1)
        meter.drew(cpuMilliseconds: 6, triangles: 900_000, drawCalls: light.drawCalls, chunks: 90,
                   peak: FrameTimePeak(scene: 700_000, sunMap: 0, passes: light))
        meter.drew(cpuMilliseconds: 11, triangles: 2_540_868, drawCalls: heavy.drawCalls, chunks: 140,
                   peak: FrameTimePeak(scene: 1_400_000, sunMap: 900_000, camera: 148, passes: heavy))
        meter.drew(cpuMilliseconds: 5, triangles: 800_000, drawCalls: lighter.drawCalls, chunks: 150,
                   peak: FrameTimePeak(scene: 600_000, sunMap: 0, passes: lighter))
        // An older caller's frame, with nothing said of its stages: its CPU
        // time is counted, and no stage.
        meter.drew(cpuMilliseconds: 5, triangles: 100, drawCalls: 1, chunks: 1)
        let segment = try XCTUnwrap(meter.end(at: 3))
        XCTAssertEqual(segment.cpu?.count, 4)
        XCTAssertEqual(segment.passes, FrameTimePassStats(
            sunShadow: FrameTimeStats(count: 1, median: 2, p95: 2, p99: 2, longest: 2),
            opaqueScene: FrameTimeStats(count: 3, median: 3, p95: 4, p99: 4, longest: 4),
            movingItems: FrameTimeStats(count: 3, median: 1, p95: 1.5, p99: 1.5, longest: 1.5),
            translucentAndLate: FrameTimeStats(count: 3, median: 0.4, p95: 0.5, p99: 0.5, longest: 0.5)
        ))
        // The frame with the most triangles keeps its own stages.
        XCTAssertEqual(segment.peak, FrameTimePeak(scene: 1_400_000, sunMap: 900_000, camera: 148, passes: heavy))
        XCTAssertEqual(segment.peak?.passes?.drawCalls, 407)
        XCTAssertEqual(segment.drawCalls, 407)

        // Written and read again, nothing is lost.
        var log = FrameTimeLog()
        log.add(segment)
        let read = FrameTimeLog.decoded(try log.encoded())
        XCTAssertEqual(read, log)
        XCTAssertEqual(read.segments.first?.passes?.opaqueScene?.p95, 4)
        XCTAssertEqual(read.segments.first?.peak?.passes?.sunShadow, FrameTimePasses.Pass(milliseconds: 2, drawCalls: 100))
        XCTAssertEqual(read.segments.first?.peak?.passes?.opaqueScene, FrameTimePasses.Pass(milliseconds: 4, drawCalls: 200))
        XCTAssertEqual(read.segments.first?.peak?.passes?.translucentAndLate.drawCalls, 47)

        let english = try XCTUnwrap(log.reportText(in: .english))
        XCTAssertTrue(english.contains(
            "  CPU encode by stage (3 frames), median / p95: sun shadow 2.0 / 2.0 ms (redrawn ×1) · opaque scene 3.0 / 4.0 ms"
                + " · trains and moving 1.0 / 1.5 ms · translucent and late 0.4 / 0.5 ms"
        ), english)
        XCTAssertTrue(english.contains(
            "  frame with the most triangles, encode: sun shadow 2.00 ms, 100 draw calls"
                + " · opaque scene 4.00 ms, 200 draw calls (50% of 8.00 ms, 49% of 407 draw calls)"
                + " · trains and moving 1.50 ms, 60 draw calls · translucent and late 0.50 ms, 47 draw calls"
        ), english)
        // After the line of the most triangles, which reads as it did.
        let most = try XCTUnwrap(english.range(of: "most 2540868 triangles, 407 draw calls, 150 chunks (that frame: scene budgeted 1400000"))
        XCTAssertLessThan(most.lowerBound, try XCTUnwrap(english.range(of: "CPU encode by stage")).lowerBound)
        let chinese = try XCTUnwrap(log.reportText(in: .traditionalChinese))
        XCTAssertTrue(chinese.contains(
            "  各階段 CPU 編碼（3 格），中位數／p95：太陽陰影 2.0 / 2.0 ms（重畫 ×1） · 不透明場景 3.0 / 4.0 ms"
                + " · 列車與動件 1.0 / 1.5 ms · 半透明與後段 0.4 / 0.5 ms"
        ), chinese)
        XCTAssertTrue(chinese.contains(
            "  三角形最多那一格的編碼：太陽陰影 2.00 ms、100 draw call"
                + " · 不透明場景 4.00 ms、200 draw call（占 8.00 ms 的 50%、407 draw call 的 49%）"
                + " · 列車與動件 1.50 ms、60 draw call · 半透明與後段 0.50 ms、47 draw call"
        ), chinese)
        // A frame that did not draw the sun's map again says three stages.
        XCTAssertEqual(
            light.line(in: .english),
            "frame with the most triangles, encode: opaque scene 3.00 ms, 120 draw calls (68% of 4.40 ms, 60% of 200 draw calls)"
                + " · trains and moving 1.00 ms, 50 draw calls · translucent and late 0.40 ms, 30 draw calls"
        )
        XCTAssertNil(FrameTimePassStats().line(in: .english), "no stage timed, no line")
        // The flat map's stretch has no stages, whatever it is handed.
        let flat = FrameTimeMeter()
        flat.begin(context2D, at: 0, wall: 0)
        beat(flat, Array(repeating: 16.7, count: 12), from: 1)
        flat.drew(cpuMilliseconds: 5, triangles: 100, drawCalls: 200, chunks: 1, peak: FrameTimePeak(scene: 90, sunMap: 0, passes: light))
        XCTAssertNil(try XCTUnwrap(flat.end(at: 3)).passes)
    }

    /// Decision 1432: a `frame-times.json` kept before it, with no stage
    /// in a stretch or in its heaviest frame, still reads and reports as
    /// it did, and written again gains no such part.
    func testARecordKeptBeforeTheStagesStillReads() throws {
        let old = #"{"segments":[{"began":1765000000,"chunks":140,"#
            + #""context":{"lines":12,"map3D":"automatic, lower full","screen":"follow3D","speed":"normal","stations":184},"#
            + #""cpu":{"count":600,"longest":14.2,"median":6.1,"p95":9.8,"p99":12},"drawCalls":407,"#
            + #""gpu":{"count":600,"longest":15,"median":7.5,"p95":11,"p99":13.1},"#
            + #""intervals":{"count":599,"longest":41.7,"median":16.7,"p95":16.8,"p99":33.3},"#
            + #""memoryLeast":1300,"memoryPeak":1875,"memoryWarnings":0,"notPresented":0,"#
            + #""peak":{"camera":148,"level":"lower full","scene":1400000,"sunMap":900000},"#
            + #""seconds":10,"stalls":{"long":0,"severe":0,"short":0},"thermal":["nominal"],"triangles":2540868}]}"#
        let log = FrameTimeLog.decoded(Data(old.utf8))
        XCTAssertEqual(log.segments.count, 1, "an old record is not thrown away")
        let segment = try XCTUnwrap(log.segments.first)
        XCTAssertNil(segment.passes)
        XCTAssertEqual(segment.peak, FrameTimePeak(scene: 1_400_000, sunMap: 900_000, level: "lower full", camera: 148))
        XCTAssertNil(segment.peak?.passes)
        XCTAssertEqual(segment.cpu, FrameTimeStats(count: 600, median: 6.1, p95: 9.8, p99: 12, longest: 14.2))
        XCTAssertEqual(segment.drawCalls, 407)
        let english = try XCTUnwrap(log.reportText(in: .english))
        XCTAssertTrue(english.contains(
            "most 2540868 triangles, 407 draw calls, 140 chunks"
                + " (that frame: scene budgeted 1400000, sun map 900000, the rest 240868, camera 148 m; lower full)"
        ), english)
        XCTAssertFalse(english.contains("encode"), english)
        let chinese = try XCTUnwrap(log.reportText(in: .traditionalChinese))
        XCTAssertFalse(chinese.contains("編碼"), chinese)
        XCTAssertFalse(String(decoding: try log.encoded(), as: UTF8.self).contains("passes"))
        // Callers written before it go on as they were.
        XCTAssertNil(FrameTimePeak(scene: 90, sunMap: 0).passes)
        XCTAssertNil(FrameTimeSegment(context: context3D, began: 0, seconds: 60, intervals: nil).passes)
    }

    func testThe3DMapsWorkMemoryAndHeat() throws {
        let meter = FrameTimeMeter()
        meter.begin(context3D, at: 0, wall: 0)
        for (cpu, gpu) in [(4.0, 6.0), (5.0, 7.0), (12.0, 20.0)] {
            meter.drew(cpuMilliseconds: cpu, triangles: Int(cpu) * 1_000, drawCalls: Int(gpu), chunks: 3)
            meter.gpu(milliseconds: gpu)
        }
        meter.memory(footprint: 500 * 1_048_576, available: 1_500 * 1_048_576)
        meter.memory(footprint: 700 * 1_048_576, available: 1_300 * 1_048_576)
        meter.memory(footprint: 600 * 1_048_576, available: nil)
        meter.memoryWarning()
        for state in ["nominal", "nominal", "fair", "serious", "fair"] { meter.thermal(state) }
        beat(meter, Array(repeating: 16.7, count: 10), from: 1)
        let segment = try XCTUnwrap(meter.end(at: 2))
        XCTAssertEqual(segment.cpu, FrameTimeStats(count: 3, median: 5, p95: 12, p99: 12, longest: 12))
        XCTAssertEqual(segment.gpu?.median, 7)
        XCTAssertEqual(segment.triangles, 12_000)
        XCTAssertEqual(segment.drawCalls, 20)
        XCTAssertEqual(segment.chunks, 3)
        XCTAssertEqual(segment.memoryPeak, 700)
        XCTAssertEqual(segment.memoryLeast, 1_300)
        XCTAssertEqual(segment.memoryWarnings, 1)
        XCTAssertEqual(segment.thermal, ["nominal", "fair", "serious", "fair"])
    }

    /// The flat map's longest stall carries decision 328's parts timed in
    /// it, the longest first, and what no part was timed in.
    func testThe2DLongestStallCarriesItsParts() throws {
        let costs = FrameCostMeter()
        costs.keepsFrameParts = true
        let meter = FrameTimeMeter(costs: costs)
        meter.begin(context2D, at: 0, wall: 0)
        beat(meter, Array(repeating: 16.7, count: 10), from: 1)
        // In the next frame, 300 ms: the parts take 120 + 80 + 30 + 10.
        costs.record(.afterStep, milliseconds: 120)
        costs.record(.stepNews, milliseconds: 100) // a piece of the one above: not counted again
        costs.record(.ground, milliseconds: 80)
        costs.record(.labels, milliseconds: 30)
        costs.record(.trains, milliseconds: 10)
        costs.record(.step, milliseconds: 500) // off the main thread
        XCTAssertTrue(meter.frame(at: 1.167 + 0.3))
        // The next frame's parts start afresh.
        costs.record(.ground, milliseconds: 60)
        meter.frame(at: 1.167 + 0.3 + 0.0167)
        let segment = try XCTUnwrap(meter.end(at: 2))
        let longest = try XCTUnwrap(segment.longest)
        XCTAssertEqual(longest.milliseconds, 300)
        // Decision 505: the news, a piece of the tick's step, is listed
        // too, but not taken from what was not timed.
        XCTAssertEqual(longest.parts, [
            FrameTimeStall.Part(part: "afterStep", milliseconds: 120),
            FrameTimeStall.Part(part: "stepNews", milliseconds: 100),
            FrameTimeStall.Part(part: "ground", milliseconds: 80),
            FrameTimeStall.Part(part: "labels", milliseconds: 30),
            FrameTimeStall.Part(part: "trains", milliseconds: 10),
            FrameTimeStall.Part(part: FrameTimeStall.Part.untimed, milliseconds: 60),
        ])
        XCTAssertEqual(segment.stalls.severe, 1)
    }

    /// Decision 505 (97.1's 6000× stalls of 1–3.6 s, nearly all "other"):
    /// the longest stall lists the view update and the views' bodies in
    /// it, which "other" still holds, and the game's clock it ended at.
    /// On origin/main the record listed neither (the view update was
    /// timed only with the readout on, and a body never) nor the clock.
    func testThe2DLongestStallTellsTheViewUpdateAndTheGameClock() throws {
        let costs = FrameCostMeter()
        costs.keepsFrameParts = true
        let meter = FrameTimeMeter(costs: costs)
        meter.begin(context2D, at: 0, wall: 0)
        beat(meter, Array(repeating: 16.7, count: 10), from: 1)
        costs.record(.viewUpdate, milliseconds: 3_000)
        costs.record(.mapBody, milliseconds: 2_500)
        costs.record(.hudBody, milliseconds: 40)
        costs.record(.railway, milliseconds: 8)
        // Day 38, 06:47:30.
        let game: Int64 = 37 * GameTime.secondsPerDay + 6 * GameTime.secondsPerHour + 47 * 60 + 30
        XCTAssertTrue(meter.frame(at: 1.167 + 3.6, game: game))
        let segment = try XCTUnwrap(meter.end(at: 5))
        let longest = try XCTUnwrap(segment.longest)
        XCTAssertEqual(longest.game, game)
        XCTAssertEqual(longest.parts, [
            FrameTimeStall.Part(part: "viewUpdate", milliseconds: 3_000),
            FrameTimeStall.Part(part: "mapBody", milliseconds: 2_500),
            FrameTimeStall.Part(part: "hudBody", milliseconds: 40),
            FrameTimeStall.Part(part: "railway", milliseconds: 8),
            FrameTimeStall.Part(part: FrameTimeStall.Part.untimed, milliseconds: 3_592),
        ])
        let text = segment.lines(in: .traditionalChinese).joined(separator: "\n")
        XCTAssertTrue(text.contains("最長 3600.0 ms（第 4.8 秒，遊戲第 38 日 06:47）：畫面更新 3000.0 ms、地圖 2500.0 ms"), text)
        // A record kept before it has no clock, and reads as before.
        let old = try JSONDecoder().decode(FrameTimeStall.self, from: Data(#"{"milliseconds":300,"at":1.5,"parts":[]}"#.utf8))
        XCTAssertNil(old.game)
    }

    func testTheLogKeepsTheNewestWithinItsCountAndSize() throws {
        var log = FrameTimeLog()
        for index in 0..<(FrameTimeLog.mostSegments + 5) {
            log.add(FrameTimeSegment(context: context2D, began: Double(index), seconds: 60, intervals: nil))
        }
        XCTAssertEqual(log.segments.count, FrameTimeLog.mostSegments)
        XCTAssertEqual(log.segments.first?.began, Double(FrameTimeLog.mostSegments + 4), "the newest first")
        XCTAssertEqual(log.segments.last?.began, 5, "the oldest dropped")
        // Past the size: the oldest go first.
        var big = FrameTimeLog()
        let wide = FrameTimeContext(screen: .map3D, map3D: String(repeating: "x", count: 8_000))
        for index in 0..<12 { big.add(FrameTimeSegment(context: wide, began: Double(index), seconds: 60, intervals: nil)) }
        XCTAssertLessThanOrEqual(try big.encoded().count, FrameTimeLog.mostBytes)
        XCTAssertLessThan(big.segments.count, 12)
        XCTAssertEqual(big.segments.first?.began, 11)
        XCTAssertEqual(FrameTimeLog.decoded(try big.encoded()), big)
    }

    func testTheReportCallsThe2DPartABeatAndShowsBothParts() throws {
        let meter = FrameTimeMeter()
        var log = FrameTimeLog()
        meter.begin(context2D, at: 0, wall: 1_761_480_000)
        beat(meter, Array(repeating: 16.7, count: 10) + [260], from: 1)
        meter.begin(context3D, at: 10, wall: 1_761_480_010).map { log.add($0) }
        beat(meter, Array(repeating: 16.7, count: 10), from: 11)
        meter.frame(at: 0)
        meter.drew(cpuMilliseconds: 5, triangles: 400_000, drawCalls: 120, chunks: 30)
        meter.gpu(milliseconds: 8)
        log.add(try XCTUnwrap(meter.end(at: 12)))
        let chinese = try XCTUnwrap(log.reportText(in: .traditionalChinese))
        XCTAssertTrue(chinese.contains("2D 節拍（主執行緒醒來準備下一格的間隔，不是上螢幕的時間）"), chinese)
        XCTAssertTrue(chinese.contains("3D 上螢幕間隔"), chinese)
        XCTAssertTrue(chinese.contains("250 ms 以上（嚴重）×1；最長 260.0 ms"), chinese)
        XCTAssertTrue(chinese.contains("沒上螢幕 1 格"), chinese)
        XCTAssertTrue(chinese.contains("最多 400000 三角形、120 draw call、30 場景塊"), chinese)
        XCTAssertFalse(chinese.contains("2D 幀時間"), chinese)
        let english = try XCTUnwrap(log.reportText(in: .english))
        XCTAssertTrue(english.contains("2D beat"), english)
        XCTAssertFalse(english.lowercased().contains("2d frame time"), english)
        XCTAssertTrue(english.contains("median 16.7 ms, p95 16.7 ms"), english)
        // The newest first: 3D, then 2D.
        XCTAssertLessThan(try XCTUnwrap(english.range(of: "3D frames")).lowerBound, try XCTUnwrap(english.range(of: "2D beat")).lowerBound)
    }

    /// A report written while a stretch runs shows it first, and it goes on.
    func testAReportShowsTheStretchGoingOnFirst() throws {
        let meter = FrameTimeMeter()
        var log = FrameTimeLog()
        log.add(FrameTimeSegment(context: context3D, began: 0, seconds: 60, intervals: nil))
        meter.begin(context2D, at: 0, wall: 100)
        beat(meter, Array(repeating: 16.7, count: 10) + [300], from: 1)
        let going = try XCTUnwrap(meter.current(at: 3))
        XCTAssertEqual(going.stalls.severe, 1)
        XCTAssertEqual(going.seconds, 3)
        let text = try XCTUnwrap(log.reportText(in: .english, going: going))
        XCTAssertLessThan(try XCTUnwrap(text.range(of: "2D beat")).lowerBound, try XCTUnwrap(text.range(of: "3D frames")).lowerBound)
        beat(meter, [16.7], from: 3)
        XCTAssertEqual(meter.end(at: 4)?.intervals?.count, 13, "it went on: two more")
        XCTAssertEqual(log.segments.count, 1, "not kept")
        XCTAssertNil(FrameTimeMeter().current(at: 1))
    }
}
