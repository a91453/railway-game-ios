import Foundation
import XCTest

/// Decision 2615: what `GameAudio` does when the system takes the sound
/// away and gives it back. The app target is outside SwiftPM, so its source
/// is read as text; how it sounds is heard on a device alone.
final class GameAudioLifecycleGuardTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/App/\(name).swift"), encoding: .utf8)
    }

    /// The body of the one function or property that begins with `start`:
    /// to the brace that closes it.
    private func body(_ start: String, in source: String) throws -> String {
        let found = try XCTUnwrap(source.range(of: start), start)
        var depth = 0
        var out = ""
        for character in source[found.lowerBound...] {
            out.append(character)
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return out }
            }
        }
        XCTFail("\(start) never closes")
        return out
    }

    func testARestartOfTheAudioServerMakesEveryPlayerAgain() throws {
        let audio = try source("GameAudio")
        let opening = try body("init(defaults: UserDefaults", in: audio)
        XCTAssertTrue(opening.contains("AVAudioSession.mediaServicesWereResetNotification"))
        XCTAssertTrue(opening.contains("self.mediaServicesWereReset()"))
        let reset = try body("private func mediaServicesWereReset()", in: audio)
        for step in ["discardPlayers()", "cues.discardPlayers()", "isActive = false", "setSession()"] {
            XCTAssertTrue(reset.contains(step), step)
        }
        // Every player the class keeps is let go of: a new one must be too.
        let discard = try body("private func discardPlayers()", in: audio)
        let type = try XCTUnwrap(audio.range(of: "/// Plays one clap of thunder on a free player"))
        let kept = audio[..<type.lowerBound].split(separator: "\n")
            .filter { $0.contains("@ObservationIgnored private var") && $0.contains("AVAudioPlayer") }
            .compactMap { $0.components(separatedBy: "private var ")[1].components(separatedBy: ":").first }
        XCTAssertGreaterThanOrEqual(kept.count, 12, "\(kept)")
        for name in kept {
            XCTAssertTrue(discard.contains("\(name) = nil") || discard.contains("\(name).removeAll()"), name)
        }
        XCTAssertTrue(discard.contains("jointlessLoads.removeAll()"), "else the loop without its joints is never made again")
        let cues = try XCTUnwrap(audio.range(of: "private final class CuePlayers"))
        let cueDiscard = try body("func discardPlayers()", in: String(audio[cues.lowerBound...]))
        for name in ["queue.async", "staticPlayers.removeAll()", "synthesizedCache.removeAll(", "previewedPlayers = []", "activeCabChimePlayers = []"] {
            XCTAssertTrue(cueDiscard.contains(name), name)
        }
    }

    func testAnInterruptionStopsWhatWaitsAndItsEndBringsEveryLoopBack() throws {
        let audio = try source("GameAudio")
        let opening = try body("init(defaults: UserDefaults", in: audio)
        XCTAssertTrue(opening.contains("case .began: self.interruptionBegan()"))
        XCTAssertTrue(opening.contains("case .ended: self.interruptionEnded()"))
        XCTAssertTrue(opening.contains("AVAudioSession.routeChangeNotification"))
        let began = try body("private func interruptionBegan()", in: audio)
        XCTAssertTrue(began.contains("stopWaiting()") && began.contains("pauseLoops()"))
        let waiting = try body("private func stopWaiting()", in: audio)
        for task in ["musicRest = nil", "thunderTask = nil", "biomeAccentTask = nil", "stopCabAnnouncement()"] {
            XCTAssertTrue(waiting.contains(task), task)
        }
        let ended = try body("private func interruptionEnded()", in: audio)
        XCTAssertTrue(ended.contains("self.updatePlayers()"), "not the music alone")
        let all = try body("private func updatePlayers()", in: audio)
        for update in ["updateMusic", "updateRunning", "updateWeather", "updateGarbageTruck", "updateSleighBells", "updatePlatformAmbience", "updateBiomeAmbience"] {
            XCTAssertTrue(all.contains("\(update)()"), update)
        }
    }

    func testLeavingTheForegroundStopsTheLoopsAtOnce() throws {
        let audio = try source("GameAudio")
        let active = try body("func setActive(_ active: Bool)", in: audio)
        let pause = try XCTUnwrap(active.range(of: "pauseLoops()")), update = try XCTUnwrap(active.range(of: "updatePlayers()"))
        XCTAssertLessThan(pause.lowerBound, update.lowerBound, "paused before the fades begin")
        let loops = try body("private var loops: [AVAudioPlayer]", in: audio)
        for name in ["runningLoops", "motorLoops", "weatherLoops", "biomeBedPlayers", "bridgePlayer", "garbageTruckPlayer", "sleighBellsPlayer", "platformPlayer"] {
            XCTAssertTrue(loops.contains(name), name)
        }
    }

    func testALoopRestsWithTheEffectsAtNothing() throws {
        let audio = try source("GameAudio")
        for name in ["garbageTruckHeard", "sleighBellsHeard", "platformAmbienceHeard"] {
            XCTAssertTrue(try body("private var \(name): Bool", in: audio).contains("volumes.level(of: .effects) > 0"), name)
            XCTAssertTrue(audio.contains("!self.\(name) else { return }"), name)
        }
        XCTAssertTrue(audio.contains("garbageTruckVolume: Float = 0.18"))
    }

    /// The music goes to half while the cabin speaks, and always comes back:
    /// the end of the announcement, an interruption and a stop all pass
    /// through the one flag that tells it.
    func testTheMusicStepsBackWhileTheCabinSpeaksAndAlwaysReturns() throws {
        let audio = try source("GameAudio"), speaker = try source("CabAnnouncerSpeaker")
        XCTAssertTrue(audio.contains("cabAnnouncer.onSpeakingChanged = "))
        XCTAssertTrue(audio.contains("private static let cabAnnouncementDuck = 0.5"))
        let duck = try body("func setCabAnnouncementDucking(_ speaking: Bool)", in: audio)
        XCTAssertTrue(duck.contains("speaking ? Self.cabAnnouncementDuck : 1"))
        XCTAssertTrue(try body("private var musicLevel: Float", in: audio).contains("musicDuck * cabDuck"))
        let speak = try body("func speak(_ announcement: CabAnnouncement, volume: Float)", in: speaker)
        XCTAssertTrue(speak.contains("isSpeaking = true") && speak.contains("self.isSpeaking = false"))
        XCTAssertTrue(try body("func stop()", in: speaker).contains("isSpeaking = false"))
        for handler in ["private func handleAudioSessionInterruption(", "private func handleAudioRouteChange(", "private func handleMediaServicesReset("] {
            XCTAssertTrue(try body(handler, in: speaker).contains("stop()"), handler)
        }
    }
}
