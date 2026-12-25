import Foundation
import XCTest

/// Decision 2070: the running loop's joints are patched off the main
/// thread, the speed acoustics' engine pauses at once when the sounds go
/// off or the app goes away, and its player lets go of its observers. The
/// app's side is read from its source, which only Xcode builds, as
/// `GameAudioMemoryReleaseTests` does.
final class GameAudioMainThreadTests: XCTestCase {
    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The text of `source` from `start` to the next `end` after it.
    private static func part(of source: String, from start: String, to end: String) throws -> String {
        let from = try XCTUnwrap(source.range(of: start), start)
        let to = try XCTUnwrap(source.range(of: end, range: from.upperBound..<source.endIndex), end)
        return String(source[from.upperBound..<to.lowerBound])
    }

    func testTheRunningLoopsJointsArePatchedOffTheMainThread() throws {
        let audio = try Self.source("RailwayGameApp/App/GameAudio.swift")
        XCTAssertFalse(audio.contains("playerWithoutJoints"), "no decoding on the main actor")
        // Heard at once as recorded; nothing decoded or patched here.
        let load = try Self.part(of: audio, from: "private func loadRunning(", to: "private func prepareWithoutJoints(")
        XCTAssertTrue(load.contains("Self.player(named: file.name, extension: file.extension, volume: 0, rate: true)"))
        XCTAssertTrue(load.contains("prepareWithoutJoints(loop)"))
        for slow in ["AVAudioFile", "withoutRecordedJoints", "SpeedAcousticEngine.wav"] {
            XCTAssertFalse(load.contains(slow), slow)
        }
        // Made once, on a detached task, and dropped if cancelled or the
        // audio has gone.
        let prepare = try Self.part(of: audio, from: "private func prepareWithoutJoints(", to: "private nonisolated static func wavWithoutJoints(")
        XCTAssertTrue(prepare.contains("jointlessLoads[loop] == nil"))
        XCTAssertTrue(prepare.contains("Task.detached(priority: .utility)"))
        XCTAssertTrue(prepare.contains("[weak self]"))
        XCTAssertTrue(prepare.contains("!Task.isCancelled"))
        // The work itself touches nothing of the main actor's.
        let work = try Self.part(of: audio, from: "private nonisolated static func wavWithoutJoints(", to: "private func useWithoutJoints(")
        XCTAssertTrue(work.contains("SpeedAcousticEngine.withoutRecordedJoints"))
        XCTAssertFalse(work.contains("self."))
        XCTAssertFalse(work.contains("runningLoops"))
        // Written back into the cache, a loop sounding handed over.
        let use = try Self.part(of: audio, from: "private func useWithoutJoints(", to: "private func loadMotor(")
        XCTAssertTrue(use.contains("runningLoops[loop] = patched"))
        XCTAssertTrue(use.contains("patched.currentTime = min(recorded.currentTime"))
        XCTAssertTrue(use.contains("updateRunning()"))
    }

    func testSilencePausesTheEngineAtOnce() throws {
        let audio = try Self.source("RailwayGameApp/App/GameAudio.swift")
        let silence = try Self.part(of: audio, from: "    func silence() {", to: "    func strike(")
        XCTAssertTrue(silence.contains("queue.async"))
        XCTAssertTrue(silence.contains("isWanted = false"))
        XCTAssertTrue(silence.contains("engine?.pause()"))
        XCTAssertFalse(silence.contains("rest()"), "not a second later, and not only when wanted")
        XCTAssertFalse(silence.contains("if isWanted"))
        // A train coming to a stop still fades out over the second.
        let play = try Self.part(of: audio, from: "    func play(_ mix: SpeedAcousticMix?) {", to: "    func silence() {")
        XCTAssertTrue(play.contains("if isWanted { rest() }"))
    }

    func testTheSpeedAcousticPlayerLetsGoOfItsObservers() throws {
        let audio = try Self.source("RailwayGameApp/App/GameAudio.swift")
        let player = try Self.part(of: audio, from: "private final class SpeedAcousticPlayer", to: "/// Decision 379: the cues' players (``SoundCue``)")
        XCTAssertTrue(player.contains("NotificationCenter.default.addObserver"))
        let deinitBody = try Self.part(of: player, from: "deinit {", to: "}")
        XCTAssertTrue(deinitBody.contains("observers.forEach(NotificationCenter.default.removeObserver)"))
    }
}
