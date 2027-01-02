import Foundation
import GamePresentation
import XCTest

/// Decision 2595: guards `Map3DView.updateUIView(_:context:)` (and its
/// lifecycle hooks) against synchronously mutating `@Observable` UI state
/// during a SwiftUI view update pass, and tests the coalescing & cancellation
/// state machine in ``Map3DDeferredOverlaySync`` / ``Map3DDeferredTaskSlot``.
final class Map3DUpdateUIViewStateGuardTests: XCTestCase {
    // MARK: - Static source guards on Map3DViewRepresentable.swift

    func testUpdateUIViewAndHelpersDoNotMutateObservableStateSynchronously() throws {
        let source = try representableSource()
        let updateSignatures = [
            "func updateUIView(_ uiView: UIView, context: Context)",
            "private func setUp(_ view: Map3DMetalView, context: Context)",
            "private func takeModels(on view: Map3DMetalView, context: Context)",
            "private func showNewScene(on view: Map3DMetalView, context: Context)",
            "private func swapScene(to scene: Map3DScene,",
            "private func askFeed(in scene: Map3DScene, on view: Map3DMetalView, context: Context)",
            "private func showFollowed(on view: Map3DMetalView, context: Context)",
            "private func lookAtSight(on view: Map3DMetalView, context: Context)",
            "private func flyToDeparture(on view: Map3DMetalView, context: Context)",
            "private func updatePlace(on view: Map3DMetalView, context: Context,",
        ]
        let forbiddenDirectCalls = [
            "showHeading(",
            "updateCurrentPlace(",
            "updateCompassEdgeLabels(",
            "updateMiniMapCamera(",
            "marks.set(",
            "airportMarks.set(",
            "compass.turn",
            "compass.facesNorth",
            "currentPlace.place",
            "currentPlace.onFocusChange",
            "edgeLabels.labels",
            "miniMapCamera.update(",
        ]

        for signature in updateSignatures {
            let body = try functionBody(of: signature, in: source)
            for forbidden in forbiddenDirectCalls {
                XCTAssertFalse(
                    body.contains(forbidden),
                    "\(signature) must not call or mutate `\(forbidden)` synchronously during updateUIView (Decision 2595)"
                )
            }
        }

        let showNewScene = try functionBody(of: "private func showNewScene(on view: Map3DMetalView, context: Context)", in: source)
        XCTAssertTrue(showNewScene.contains("scheduleDeferredOverlaySync(.heading)"))

        let showFollowed = try functionBody(of: "private func showFollowed(on view: Map3DMetalView, context: Context)", in: source)
        XCTAssertTrue(showFollowed.contains("scheduleDeferredOverlaySync(.heading)"))

        let askFeed = try functionBody(of: "private func askFeed(in scene: Map3DScene, on view: Map3DMetalView, context: Context)", in: source)
        XCTAssertTrue(askFeed.contains("scheduleDeferredAirportAnchors("))

        let updatePlace = try functionBody(of: "private func updatePlace(on view: Map3DMetalView, context: Context,", in: source)
        XCTAssertTrue(updatePlace.contains("scheduleDeferredOverlaySync("))
        XCTAssertTrue(updatePlace.contains("forceCurrentPlace: needsForcePlace"))
        XCTAssertTrue(updatePlace.contains("forceEdgeLabels: needsForceEdge"))
        XCTAssertTrue(updatePlace.contains("forceMiniMapCamera: sceneChanged || isFirstScene"))

        let flyToDeparture = try functionBody(of: "private func flyToDeparture(on view: Map3DMetalView, context: Context)", in: source)
        let detachIndex = try XCTUnwrap(flyToDeparture.range(of: "view.onSteerCameraCleared = nil"))
        let flyIndex = try XCTUnwrap(flyToDeparture.range(of: "view.fly("))
        XCTAssertLessThan(detachIndex.lowerBound, flyIndex.lowerBound, "detach onSteerCameraCleared before view.fly runs clearSteering()")
        XCTAssertTrue(flyToDeparture.contains("scheduleDeferredSteeringCleared("))
    }

    func testDeferredFlushUsesMainActorTaskNotDetachedAndCancelsOnDismantle() throws {
        let source = try representableSource()
        XCTAssertFalse(source.contains("Task.detached"), "Map3DViewRepresentable must not introduce Task.detached")
        XCTAssertFalse(source.contains("deinit {"), "Coordinator uses Map3DDeferredTaskSlot instead of accessing @MainActor state in deinit")

        let scheduleFlush = try functionBody(of: "private func scheduleDeferredFlush(for token: Map3DDeferredOverlaySync.Token)", in: source)
        XCTAssertTrue(scheduleFlush.contains("deferredOverlaySyncTask.replace"))
        XCTAssertTrue(scheduleFlush.contains("Task { @MainActor [weak self] in"))
        XCTAssertTrue(scheduleFlush.contains("guard let self, !Task.isCancelled else { return }"))
        XCTAssertTrue(scheduleFlush.contains("flushDeferredOverlaySync(token)"))

        let flush = try functionBody(of: "private func flushDeferredOverlaySync(_ token: Map3DDeferredOverlaySync.Token)", in: source)
        XCTAssertTrue(flush.contains("deferredOverlaySync.takeBatch(for: token)"))
        XCTAssertTrue(flush.contains("deferredOverlaySync.isAlive(for: token)"))
        XCTAssertTrue(flush.contains("showHeading()"))
        XCTAssertTrue(flush.contains("updateCurrentPlace(camera: camera, at: now, force: batch.forceCurrentPlace)"))
        XCTAssertTrue(flush.contains("updateCompassEdgeLabels(camera: camera, at: now, force: batch.forceEdgeLabels)"))
        XCTAssertTrue(flush.contains("updateMiniMapCamera(camera: camera, at: now, force: batch.forceMiniMapCamera)"))
        XCTAssertTrue(flush.contains("airportAnchors.marks.set(airportAnchors.anchors)"))

        let dismantle = try functionBody(of: "static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator)", in: source)
        XCTAssertTrue(dismantle.contains("coordinator.teardown()"))

        let teardown = try functionBody(of: "func teardown()", in: source)
        XCTAssertTrue(teardown.contains("deferredOverlaySync.cancelAll()"))
        XCTAssertTrue(teardown.contains("deferredOverlaySyncTask.cancel()"))
        XCTAssertTrue(teardown.contains("stopTurningNorth()"))

        let attach = try functionBody(of: "func attach(_ newView: Map3DMetalView?)", in: source)
        XCTAssertTrue(attach.contains("view = newView"))
        XCTAssertTrue(attach.contains("viewChangeTask.replace"))
        XCTAssertTrue(attach.contains("Task { @MainActor [weak self] in"))
        XCTAssertTrue(attach.contains("guard let self, !Task.isCancelled else { return }"))
        XCTAssertTrue(attach.contains("self.onViewChanged?(self.view)"))
    }

    func testNonUpdateUIViewPathsPreserveDirectSynchronousUpdates() throws {
        let source = try representableSource()

        let makeUIView = try functionBody(of: "func makeUIView(context: Context) -> UIView", in: source)
        XCTAssertTrue(makeUIView.contains("coordinator?.updateCurrentPlace(camera: camera, at: time)"))
        XCTAssertTrue(makeUIView.contains("coordinator?.updateCompassEdgeLabels(camera: camera, at: time)"))
        XCTAssertTrue(makeUIView.contains("coordinator?.updateMiniMapCamera(camera: camera, at: time)"))
        XCTAssertTrue(makeUIView.contains("view.landed = { [weak coordinator = context.coordinator] in coordinator?.showHeading() }"))

        let northStep = try functionBody(of: "@objc private func northStep(_ link: CADisplayLink)", in: source)
        XCTAssertTrue(northStep.contains("showHeading()"))
        XCTAssertTrue(northStep.contains("updateCompassEdgeLabels("))

        let rotate = try functionBody(of: "@objc func rotate(_ recognizer: UIRotationGestureRecognizer)", in: source)
        XCTAssertTrue(rotate.contains("showHeading()"))

        let step = try functionBody(of: "func step(_ step: KeyboardCameraStep)", in: source)
        XCTAssertTrue(step.contains("showHeading()"))
    }

    // MARK: - Behavioral tests for Map3DDeferredOverlaySync

    func testCoalescesMultipleTargetsInOneTurnWithoutDroppingPartialFlags() {
        var sync = Map3DDeferredOverlaySync()
        XCTAssertTrue(sync.isEmpty)
        XCTAssertFalse(sync.isScheduled)

        let firstToken = sync.enqueue(.heading)
        XCTAssertNotNil(firstToken)
        XCTAssertTrue(sync.isScheduled)

        // Subsequent calls in the same frame merge flags without asking for another task.
        XCTAssertNil(sync.enqueue([.currentPlace, .miniMapCamera]))
        XCTAssertNil(sync.enqueue(.airportAnchors))
        XCTAssertNil(sync.enqueue(.edgeLabels, forceEdgeLabels: true))
        XCTAssertNil(sync.enqueue(.steeringCleared))

        let batch = sync.takeBatch(for: firstToken!)
        XCTAssertEqual(
            batch,
            Map3DDeferredOverlaySync.Batch(
                targets: [.heading, .currentPlace, .edgeLabels, .miniMapCamera, .airportAnchors, .steeringCleared],
                forceCurrentPlace: false,
                forceEdgeLabels: true,
                forceMiniMapCamera: false
            )
        )
        XCTAssertTrue(sync.isEmpty)
        XCTAssertFalse(sync.isScheduled)
        XCTAssertNil(sync.takeBatch(for: firstToken!), "second drain with same token is a no-op")
    }

    func testForceFlagsEscalateMonotonicallyAndNeverDowngrade() {
        var sync = Map3DDeferredOverlaySync()

        // First call forces currentPlace, second call does not force it.
        let token = sync.enqueue([.currentPlace, .miniMapCamera], forceCurrentPlace: true, forceMiniMapCamera: false)
        XCTAssertNotNil(token)
        XCTAssertNil(sync.enqueue([.currentPlace, .miniMapCamera], forceCurrentPlace: false, forceMiniMapCamera: true))
        // Passing forceEdgeLabels without `.edgeLabels` target must not leak the force bit.
        XCTAssertNil(sync.enqueue(.heading, forceEdgeLabels: true))

        let batch = sync.takeBatch(for: token!)
        XCTAssertEqual(
            batch,
            Map3DDeferredOverlaySync.Batch(
                targets: [.heading, .currentPlace, .miniMapCamera],
                forceCurrentPlace: true,
                forceEdgeLabels: false,
                forceMiniMapCamera: true
            )
        )
    }

    func testEmptyEnqueueDoesNotSchedule() {
        var sync = Map3DDeferredOverlaySync()
        XCTAssertNil(sync.enqueue([], forceCurrentPlace: true, forceEdgeLabels: true, forceMiniMapCamera: true))
        XCTAssertTrue(sync.isEmpty)
        XCTAssertFalse(sync.isScheduled)
        XCTAssertEqual(sync.flushSequence, 0)
        XCTAssertFalse(sync.forceCurrentPlace)
        XCTAssertFalse(sync.forceEdgeLabels)
        XCTAssertFalse(sync.forceMiniMapCamera)
    }

    func testCancelAllInvalidatesStaleTokenWithoutDisturbingLaterBatch() {
        var sync = Map3DDeferredOverlaySync()
        let stale = sync.enqueue([.heading, .currentPlace], forceCurrentPlace: true)!
        XCTAssertTrue(sync.isAlive(for: stale))

        sync.cancelAll()
        XCTAssertTrue(sync.isEmpty)
        XCTAssertFalse(sync.isScheduled)
        XCTAssertFalse(sync.isAlive(for: stale))
        XCTAssertNil(sync.takeBatch(for: stale))

        let fresh = sync.enqueue(.edgeLabels, forceEdgeLabels: true)!
        XCTAssertNotEqual(fresh, stale)
        XCTAssertTrue(sync.isAlive(for: fresh))
        // A late wake-up carrying the pre-cancel token must neither flush nor reset the fresh batch.
        XCTAssertNil(sync.takeBatch(for: stale))
        XCTAssertTrue(sync.isScheduled)
        XCTAssertEqual(
            sync.takeBatch(for: fresh),
            Map3DDeferredOverlaySync.Batch(targets: .edgeLabels, forceEdgeLabels: true)
        )
    }

    func testReentrantEnqueueDuringFlushPreservesCurrentGenerationAndSchedulesNextBatch() {
        var sync = Map3DDeferredOverlaySync()
        let token1 = sync.enqueue([.heading, .currentPlace])!
        let batch1 = sync.takeBatch(for: token1)
        XCTAssertEqual(batch1?.targets, [.heading, .currentPlace])

        // Re-entrant enqueue while batch1 is running schedules a new flush in the same generation.
        let token2 = sync.enqueue(.miniMapCamera, forceMiniMapCamera: true)!
        XCTAssertNotEqual(token2.flush, token1.flush)
        XCTAssertEqual(token2.generation, token1.generation)
        XCTAssertTrue(sync.isAlive(for: token1), "benign re-entrancy must not abort the active flush")

        // Teardown mid-flush invalidates both tokens immediately.
        sync.cancelAll()
        XCTAssertFalse(sync.isAlive(for: token1))
        XCTAssertFalse(sync.isAlive(for: token2))
        XCTAssertNil(sync.takeBatch(for: token2))
    }

    // MARK: - Behavioral tests for Map3DDeferredTaskSlot

    func testTaskSlotCancelsPreviousOnReplaceExplicitCancelAndDeinit() async {
        actor CancelCounter {
            var count = 0
            func record() { count += 1 }
        }
        let cancelled = CancelCounter()

        func makeWaitingTask() -> Task<Void, Never> {
            Task {
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    await cancelled.record()
                }
            }
        }

        do {
            let slot = Map3DDeferredTaskSlot()
            let firstTag = slot.replace { _ in makeWaitingTask() }
            XCTAssertTrue(slot.hasActiveTask)

            // Replacing cancels the first task.
            let secondTag = slot.replace { _ in makeWaitingTask() }
            XCTAssertNotEqual(firstTag, secondTag)
            // Clearing with a stale tag does not drop the newer task.
            slot.clear(ifTagMatches: firstTag)
            XCTAssertTrue(slot.hasActiveTask)

            // Explicit cancel cancels the second task.
            slot.cancel()
            XCTAssertFalse(slot.hasActiveTask)

            // A third task left stored is cancelled automatically on slot deinit.
            _ = slot.replace { _ in makeWaitingTask() }
            XCTAssertTrue(slot.hasActiveTask)
        }

        // Wait briefly for all three cancellation handlers to settle.
        for _ in 0..<50 {
            if await cancelled.count == 3 { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        let total = await cancelled.count
        XCTAssertEqual(total, 3, "replace, cancel(), and deinit must each cancel their stored task")
    }

    // MARK: - Helpers

    private func representableSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let raw = try String(
            contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DViewRepresentable.swift"),
            encoding: .utf8
        )
        return stripComments(from: raw)
    }

    private func stripComments(from source: String) -> String {
        var result = ""
        result.reserveCapacity(source.count)
        let chars = Array(source)
        var i = 0
        var blockDepth = 0
        var inLineComment = false
        var inString = false
        while i < chars.count {
            let ch = chars[i]
            let next: Character? = (i + 1 < chars.count) ? chars[i + 1] : nil
            if inLineComment {
                if ch == "\n" {
                    inLineComment = false
                    result.append(ch)
                }
                i += 1
                continue
            }
            if blockDepth > 0 {
                if ch == "/" && next == "*" {
                    blockDepth += 1
                    i += 2
                    continue
                }
                if ch == "*" && next == "/" {
                    blockDepth -= 1
                    i += 2
                    continue
                }
                if ch == "\n" { result.append(ch) }
                i += 1
                continue
            }
            if inString {
                result.append(ch)
                if ch == "\\" && next != nil {
                    result.append(next!)
                    i += 2
                    continue
                }
                if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }
            if ch == "/" && next == "/" {
                inLineComment = true
                i += 2
                continue
            }
            if ch == "/" && next == "*" {
                blockDepth = 1
                i += 2
                continue
            }
            if ch == "\"" {
                inString = true
            }
            result.append(ch)
            i += 1
        }
        return result
    }

    private func functionBody(of signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), "missing signature: \(signature)")
        let open = try XCTUnwrap(source[start.upperBound...].firstIndex(of: "{"), "missing opening brace for \(signature)")
        var depth = 0
        for index in source[open...].indices {
            if source[index] == "{" { depth += 1 }
            if source[index] == "}" { depth -= 1 }
            if depth == 0 {
                return String(source[source.index(after: open)..<index])
            }
        }
        XCTFail("missing closing brace for \(signature)")
        return ""
    }
}
