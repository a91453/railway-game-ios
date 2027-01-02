import Foundation
import XCTest

/// Decision 2598: static source guards for the iOS Metal 3D renderer and
/// station cutaway view lifecycle, GPU background drain, memory release, and
/// deferred cutaway label updates. The iOS app target is not built on Linux,
/// so these guards verify the exact invariants in SwiftPM tests too.
final class Map3DMetalLifecycleGuardTests: XCTestCase {
    private static let map3DDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views/Map3D")

    private static func read(_ file: String) throws -> String {
        stripLineComments(try String(contentsOf: map3DDirectory.appendingPathComponent(file), encoding: .utf8))
    }

    /// Removes `//` comments while preserving string literals so source guards
    /// only match executable Swift code, never prose inside comments.
    private static func stripLineComments(_ source: String) -> String {
        var out = ""
        out.reserveCapacity(source.count)
        var index = source.startIndex
        while index < source.endIndex {
            let ch = source[index]
            if ch == "\"" {
                out.append(ch)
                index = source.index(after: index)
                while index < source.endIndex {
                    let s = source[index]
                    out.append(s)
                    if s == "\\" {
                        index = source.index(after: index)
                        if index < source.endIndex {
                            out.append(source[index])
                            index = source.index(after: index)
                        }
                        continue
                    }
                    index = source.index(after: index)
                    if s == "\"" { break }
                }
                continue
            }
            if ch == "/" {
                let next = source.index(after: index)
                if next < source.endIndex && source[next] == "/" {
                    index = source[next...].firstIndex(of: "\n") ?? source.endIndex
                    continue
                }
            }
            out.append(ch)
            index = source.index(after: index)
        }
        return out
    }

    /// Extracts the brace-delimited body of the first declaration containing
    /// `signature`, respecting nested braces and skipping strings.
    private static func body(of signature: String, in source: String) throws -> String {
        let range = try XCTUnwrap(source.range(of: signature), "Missing signature: \(signature)")
        let braceStart = signature.hasSuffix("{") ? source.index(before: range.upperBound) : range.upperBound
        guard let openBrace = source[braceStart...].firstIndex(of: "{") else {
            XCTFail("Missing opening brace after: \(signature)")
            return ""
        }
        var depth = 0
        var index = openBrace
        while index < source.endIndex {
            let ch = source[index]
            if ch == "\"" {
                index = source.index(after: index)
                while index < source.endIndex {
                    if source[index] == "\\" {
                        index = source.index(after: index)
                        if index < source.endIndex { index = source.index(after: index) }
                        continue
                    }
                    if source[index] == "\"" {
                        break
                    }
                    index = source.index(after: index)
                }
            } else if ch == "{" {
                depth += 1
            } else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[openBrace...index])
                }
            }
            if index < source.endIndex {
                index = source.index(after: index)
            }
        }
        XCTFail("Unclosed brace for: \(signature)")
        return ""
    }

    // MARK: - NEW B-1: Metal background execution guard & GPU drain

    func testMap3DMetalViewRegistersActiveAndBackgroundLifecycleAndRemovesObserverInDeinit() throws {
        let metal = try Self.read("Map3DMetalView.swift")
        for notification in [
            "UIApplication.willResignActiveNotification",
            "UIApplication.didBecomeActiveNotification",
            "UIApplication.didEnterBackgroundNotification",
            "UIApplication.willEnterForegroundNotification",
            "UIApplication.didReceiveMemoryWarningNotification",
        ] {
            XCTAssertTrue(metal.contains(notification), "Map3DMetalView must observe \(notification)")
        }

        let deinitBody = try Self.body(of: "deinit {", in: metal)
        XCTAssertTrue(deinitBody.contains("NotificationCenter.default.removeObserver(self)"))

        let resignBody = try Self.body(of: "@objc private func appWillResignActive()", in: metal)
        XCTAssertTrue(resignBody.contains("isAppAway = true"))
        XCTAssertTrue(resignBody.contains("updatePace()"))

        let activeBody = try Self.body(of: "@objc private func appDidBecomeActive()", in: metal)
        XCTAssertTrue(activeBody.contains("isAppAway = false"))
        XCTAssertTrue(activeBody.contains("updatePace()"))
    }

    func testMap3DMetalViewUpdatePaceStopsImmediatelyWhenAppAwayEvenWithPendingCaptures() throws {
        let metal = try Self.read("Map3DMetalView.swift")
        let paceBody = try Self.body(of: "private func updatePace()", in: metal)
        XCTAssertTrue(
            paceBody.contains("pacing.isHidden = isAppAway || ((window == nil || isCoveredWhole) && captures.isEmpty)"),
            "isAppAway must pause rendering even when captures is non-empty"
        )
        XCTAssertFalse(
            paceBody.contains("(window == nil || isAppAway || isCoveredWhole) && captures.isEmpty"),
            "isAppAway must not be gated by captures.isEmpty"
        )
    }

    func testMap3DMetalViewGuardsDrawBeforeFrameInFlightWaitAndGuardsAllCommitPaths() throws {
        let metal = try Self.read("Map3DMetalView.swift")

        let drawBody = try Self.body(of: "override func draw(_ rect: CGRect)", in: metal)
        let awayGuard = try XCTUnwrap(
            drawBody.range(of: "guard !isAppAway, UIApplication.shared.applicationState != .background else { return }"),
            "draw(_:) must guard !isAppAway and applicationState != .background"
        )
        let waitCall = try XCTUnwrap(
            drawBody.range(of: "frameInFlight.wait()"),
            "draw(_:) must still synchronize frameInFlight"
        )
        XCTAssertLessThan(
            awayGuard.upperBound, waitCall.lowerBound,
            "isAppAway/background guard must run strictly before frameInFlight.wait() so the semaphore never leaks"
        )
        XCTAssertTrue(drawBody.contains("commitTracked(commands)"))

        // Verify post-wait early returns in draw(_:) restore frameInFlight when fills is true.
        let afterFill = try XCTUnwrap(drawBody.range(of: "fillFrameBuffers()"))
        let tail = String(drawBody[afterFill.upperBound...])
        let passGuard = try XCTUnwrap(tail.range(of: "guard let pass = currentRenderPassDescriptor"))
        let encoderGuard = try XCTUnwrap(tail.range(of: "guard let encoder = commands.makeRenderCommandEncoder"))
        let passGuardSlice = String(tail[passGuard.lowerBound..<encoderGuard.lowerBound])
        XCTAssertTrue(passGuardSlice.contains("if drawFrame.fills { frameInFlight.signal() }"))
        let afterEncoderGuard = String(tail[encoderGuard.lowerBound...])
        let firstEnd = try XCTUnwrap(afterEncoderGuard.range(of: "encodeChunksAndLandmarks"))
        XCTAssertTrue(afterEncoderGuard[..<firstEnd.lowerBound].contains("if drawFrame.fills { frameInFlight.signal() }"))

        for signature in [
            "private func warmUpPipelines()",
            "private func useSigns(of scene: Map3DScene)",
            "private func makeSignAtlas(_ picture: String, device: MTLDevice)",
            "private func makeSunMap(device: MTLDevice, side: Int)",
        ] {
            let fnBody = try Self.body(of: signature, in: metal)
            XCTAssertTrue(
                fnBody.contains("guard !isAppAway, UIApplication.shared.applicationState != .background else"),
                "\(signature) must guard against inactive/background GPU commits"
            )
            if signature != "private func useSigns(of scene: Map3DScene)" {
                XCTAssertTrue(fnBody.contains("commitTracked(commands)"), "\(signature) must track submitted commands")
            }
        }

        let surfacesBody = try Self.body(of: "private static func makeSurfaces(", in: metal)
        XCTAssertTrue(surfacesBody.contains("UIApplication.shared.applicationState != .background"))
    }

    func testMap3DMetalViewTracksAndDrainsGPUCommandsWithoutRetainCycleOrLockDeadlock() throws {
        let metal = try Self.read("Map3DMetalView.swift")

        let commitBody = try Self.body(of: "private func commitTracked(_ commands: MTLCommandBuffer)", in: metal)
        XCTAssertTrue(commitBody.contains("commands.addCompletedHandler"))
        XCTAssertTrue(commitBody.contains("commands.commit()"))
        XCTAssertFalse(commitBody.contains("self."), "completion handler must not retain self")

        let drainBody = try Self.body(of: "private func drainSubmittedCommands()", in: metal)
        let clearRange = try XCTUnwrap(drainBody.range(of: "box.command = nil"))
        let waitRange = try XCTUnwrap(drainBody.range(of: "waitUntilCompleted()"))
        XCTAssertLessThan(
            clearRange.upperBound, waitRange.lowerBound,
            "waitUntilCompleted() must run after releasing the lock to avoid deadlocking the completion handler"
        )

        let appLeftBody = try Self.body(of: "@objc private func appLeft()", in: metal)
        let drainCall = try XCTUnwrap(appLeftBody.range(of: "drainSubmittedCommands()"))
        let releaseCall = try XCTUnwrap(appLeftBody.range(of: "releaseDrawables()"))
        XCTAssertTrue(appLeftBody.contains("isAppAway = true"))
        XCTAssertTrue(appLeftBody.contains("updatePace()"))
        XCTAssertLessThan(drainCall.upperBound, releaseCall.lowerBound, "drain in-flight GPU work before releaseDrawables()")
    }

    // MARK: - NEW B-2: Memory eviction & drawable release

    func testSceneStreamingEvictsMeshPackCacheOnMemoryWarning() throws {
        let streaming = try Self.read("Map3DSceneStreaming.swift")
        XCTAssertTrue(streaming.contains("import Map3DMeshData"))

        let memoryBody = try Self.body(of: "func memoryRunsShort()", in: streaming)
        XCTAssertTrue(memoryBody.contains("Map3DLandmarkPrototypes.evictCachedPrototypes()"))
        XCTAssertTrue(memoryBody.contains("Map3DCityKitPrototypes.evictCachedPrototypes()"))
        XCTAssertTrue(memoryBody.contains("Map3DCabModels.evictCachedModels()"))
        XCTAssertTrue(memoryBody.contains("Map3DMeshPack.evictCache()"))
    }

    func testMap3DMetalViewReleasesDrawablesWhenCoveredBackgroundedOrLowMemory() throws {
        let metal = try Self.read("Map3DMetalView.swift")

        let pacingBody = try Self.body(of: "func setFramePacing(", in: metal)
        XCTAssertTrue(pacingBody.contains("let becameHidden = hidden && !isCoveredWhole"))
        XCTAssertTrue(pacingBody.contains("if becameHidden && captures.isEmpty"))
        XCTAssertTrue(pacingBody.contains("releaseDrawables()"))

        let memoryBody = try Self.body(of: "@objc private func memoryRunsShort()", in: metal)
        XCTAssertTrue(memoryBody.contains("releaseDrawables()"))

        let appLeftBody = try Self.body(of: "@objc private func appLeft()", in: metal)
        XCTAssertTrue(appLeftBody.contains("releaseDrawables()"))
    }

    // MARK: - NEW B-1 / B-2 / B-3: Station cutaway Metal view

    func testStationCutawayMetalViewGuardsBackgroundDrainsGPUReleasesDrawablesAndDefersLabels() throws {
        let cutaway = try Self.read("Map3DStationCutawayView.swift")

        for notification in [
            "UIApplication.willResignActiveNotification",
            "UIApplication.didBecomeActiveNotification",
            "UIApplication.didEnterBackgroundNotification",
            "UIApplication.willEnterForegroundNotification",
            "UIApplication.didReceiveMemoryWarningNotification",
        ] {
            XCTAssertTrue(cutaway.contains(notification), "Map3DStationCutawayMetalView must observe \(notification)")
        }

        let deinitBody = try Self.body(of: "deinit {", in: cutaway)
        XCTAssertTrue(deinitBody.contains("NotificationCenter.default.removeObserver(self)"))

        let drawBody = try Self.body(of: "override func draw(_ rect: CGRect)", in: cutaway)
        XCTAssertTrue(
            drawBody.contains("!isStopped, !isAway, UIApplication.shared.applicationState != .background"),
            "Cutaway draw(_:) must guard against inactive/background GPU commits"
        )
        XCTAssertTrue(drawBody.contains("commitTracked(commands)"))
        XCTAssertTrue(drawBody.contains("Self.shouldUpdateLabels("))
        XCTAssertTrue(drawBody.contains("Task { @MainActor [weak self] in"))
        XCTAssertFalse(drawBody.contains("Task.detached"), "Deferred label delivery must use @MainActor Task, not Task.detached")

        let thresholdBody = try Self.body(of: "private static func shouldUpdateLabels(", in: cutaway)
        XCTAssertTrue(cutaway.contains("private static let labelMoveThreshold: Float = 0.5"))
        XCTAssertTrue(thresholdBody.contains("labelMoveThreshold"))

        let appLeftBody = try Self.body(of: "@objc private func appLeft()", in: cutaway)
        let drainCall = try XCTUnwrap(appLeftBody.range(of: "drainSubmittedCommands()"))
        let releaseCall = try XCTUnwrap(appLeftBody.range(of: "releaseDrawables()"))
        XCTAssertLessThan(drainCall.upperBound, releaseCall.lowerBound)

        let drainBody = try Self.body(of: "private func drainSubmittedCommands()", in: cutaway)
        XCTAssertTrue(drainBody.contains("waitUntilCompleted()"))

        let memoryBody = try Self.body(of: "@objc private func memoryRunsShort()", in: cutaway)
        XCTAssertTrue(memoryBody.contains("releaseDrawables()"))

        let stopBody = try Self.body(of: "func stop()", in: cutaway)
        XCTAssertTrue(stopBody.contains("pendingLabelsTask?.cancel()"))
        XCTAssertTrue(stopBody.contains("drainSubmittedCommands()"))
        XCTAssertTrue(stopBody.contains("releaseDrawables()"))
    }
}
