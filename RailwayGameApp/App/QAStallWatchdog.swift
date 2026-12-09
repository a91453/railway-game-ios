#if DEBUG || QA_HARNESS
@preconcurrency import Darwin
import Foundation
import GamePresentation
import QuartzCore

// Decision 1251 (QA-COMMAND-HARNESS) & Decision 1254: dedicated background
// main-thread stall watchdog. Pings the main queue every 25 ms; when
// responsiveness exceeds the configured hang threshold, continuously samples
// the main thread's arm64 call stack every 50 ms (capped cleanly, zero heap
// allocations while the main thread is suspended). Supports nested suspension
// so harness-induced work such as screenshot rendering never pollutes hang
// telemetry.

final class QAStallWatchdog: @unchecked Sendable {
    private static let pollIntervalSeconds: CFTimeInterval = 0.025
    private static let continuousSampleIntervalSeconds: CFTimeInterval = 0.050
    private static let maxSamplesPerHang = 20
    private static let maxFramesPerSample = 64

    private let lock = NSLock()
    private var running = false
    private var thresholdSeconds = 0.05
    private var runStart: CFTimeInterval = 0
    private var currentStepIndex = 0
    private var currentStepName = "init"
    private var pingAcked = true
    private var pingAckTime: CFTimeInterval = 0
    private var suspendCount = 0
    private var pingInvalidatedBySuspend = false
    private var events: [QAHangEvent] = []
    private var symbolCache: [UInt: String] = [:]

    private struct MainThreadTarget: Sendable {
        let thread: thread_act_t
        let stackTop: UInt
        let stackSize: UInt
    }

    @MainActor
    func start(thresholdMs: Double, runStart: CFTimeInterval) {
        let target: MainThreadTarget?
        #if arch(arm64)
        let main = pthread_self()
        target = MainThreadTarget(
            thread: pthread_mach_thread_np(main),
            stackTop: UInt(bitPattern: pthread_get_stackaddr_np(main)),
            stackSize: UInt(pthread_get_stacksize_np(main))
        )
        #else
        target = nil
        #endif

        let shouldStart: Bool = lock.withLock {
            guard !running else { return false }
            running = true
            thresholdSeconds = max(0.01, thresholdMs / 1_000.0)
            self.runStart = runStart
            currentStepIndex = 0
            currentStepName = "init"
            pingAcked = true
            pingAckTime = CACurrentMediaTime()
            suspendCount = 0
            pingInvalidatedBySuspend = false
            events = []
            return true
        }
        guard shouldStart else { return }

        let thread = Thread { [weak self] in
            self?.loop(target: target)
        }
        thread.name = "QAStallWatchdog"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func setStep(index: Int, name: String) {
        lock.withLock {
            currentStepIndex = index
            currentStepName = name
        }
    }

    /// Suspends hang detection and stack sampling (supports nested calls).
    /// Also invalidates any currently in-flight ping so harness-induced main
    /// thread work never generates synthetic hang events.
    func suspend() {
        lock.withLock {
            suspendCount += 1
            pingInvalidatedBySuspend = true
        }
    }

    /// Balances a previous ``suspend()`` call.
    func resume() {
        lock.withLock {
            if suspendCount > 0 {
                suspendCount -= 1
            }
        }
    }

    /// Executes `body` while hang detection is suspended.
    func withSuspended<T>(_ body: () throws -> T) rethrows -> T {
        suspend()
        defer { resume() }
        return try body()
    }

    /// Executes async `body` while hang detection is suspended, preserving
    /// caller actor isolation.
    func withSuspended<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> T
    ) async rethrows -> T {
        suspend()
        defer { resume() }
        return try await body()
    }

    func eventsForStep(index: Int) -> [QAHangEvent] {
        lock.withLock {
            events.filter { $0.stepIndex == index }
        }
    }

    func allEvents() -> [QAHangEvent] {
        lock.withLock { events }
    }

    func stop() -> [QAHangEvent] {
        lock.withLock {
            running = false
            return events
        }
    }

    private func loop(target: MainThreadTarget?) {
        let pollInterval = Self.pollIntervalSeconds
        #if arch(arm64)
        // Allocated once so zero heap allocation occurs while the main thread
        // is suspended (avoids colliding with the malloc lock).
        let stateBuffer = UnsafeMutablePointer<UInt64>.allocate(capacity: 34)
        let frameBuffer = UnsafeMutablePointer<UInt>.allocate(capacity: Self.maxFramesPerSample)
        defer {
            stateBuffer.deallocate()
            frameBuffer.deallocate()
        }
        #endif

        while true {
            let (isRunning, shouldPing): (Bool, Bool) = lock.withLock {
                guard running else { return (false, false) }
                guard suspendCount == 0 else { return (true, false) }
                pingAcked = false
                pingAckTime = 0
                pingInvalidatedBySuspend = false
                return (true, true)
            }
            guard isRunning else { break }
            guard shouldPing else {
                Thread.sleep(forTimeInterval: pollInterval)
                continue
            }

            let pingSentAt = CACurrentMediaTime()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let now = CACurrentMediaTime()
                self.lock.withLock {
                    self.pingAcked = true
                    self.pingAckTime = now
                }
            }

            var capturedSamples: [[UInt]] = []
            var sampleAttempts = 0
            var nextSampleAt: CFTimeInterval?

            while true {
                Thread.sleep(forTimeInterval: pollInterval)
                let (stillRunning, acked, ackTime, isSuspended, invalidated, threshold, stepIndex, stepName, start) = lock.withLock {
                    (running, pingAcked, pingAckTime, suspendCount > 0, pingInvalidatedBySuspend, thresholdSeconds, currentStepIndex, currentStepName, runStart)
                }

                let now = CACurrentMediaTime()
                if isSuspended || invalidated {
                    if acked { break }
                    if !stillRunning { return }
                    continue
                }

                if acked {
                    let duration = (ackTime > 0 ? ackTime : now) - pingSentAt
                    if duration >= threshold {
                        recordHang(
                            elapsedSeconds: max(0, pingSentAt - start),
                            stepIndex: stepIndex,
                            stepName: stepName,
                            durationMs: duration * 1_000.0,
                            sampleStacks: capturedSamples
                        )
                    }
                    break
                }

                if !stillRunning {
                    let duration = now - pingSentAt
                    if duration >= threshold {
                        recordHang(
                            elapsedSeconds: max(0, pingSentAt - start),
                            stepIndex: stepIndex,
                            stepName: stepName,
                            durationMs: duration * 1_000.0,
                            sampleStacks: capturedSamples
                        )
                    }
                    return
                }

                let dueAt = nextSampleAt ?? (pingSentAt + threshold)
                if sampleAttempts < Self.maxSamplesPerHang, now >= dueAt {
                    sampleAttempts += 1
                    var advanced = dueAt + Self.continuousSampleIntervalSeconds
                    while advanced <= now {
                        advanced += Self.continuousSampleIntervalSeconds
                    }
                    nextSampleAt = advanced
                    #if arch(arm64)
                    if let target {
                        let count = Self.sampleMainThread(
                            target,
                            state: stateBuffer,
                            frames: frameBuffer,
                            maxFrames: Self.maxFramesPerSample
                        )
                        if count > 0 {
                            capturedSamples.append(Array(UnsafeBufferPointer(start: frameBuffer, count: count)))
                        }
                    }
                    #endif
                }
            }
        }
    }

    private func recordHang(
        elapsedSeconds: Double,
        stepIndex: Int,
        stepName: String,
        durationMs: Double,
        sampleStacks: [[UInt]]
    ) {
        var hexSamples: [[String]] = []
        var frameSamples: [[String]] = []
        hexSamples.reserveCapacity(sampleStacks.count)
        frameSamples.reserveCapacity(sampleStacks.count)
        for addresses in sampleStacks {
            let hexAddresses = addresses.map { String(format: "0x%llx", UInt64($0)) }
            let frames = addresses.enumerated().map { idx, addr in
                symbolName(for: idx == 0 || addr == 0 ? addr : addr - 1)
            }
            hexSamples.append(hexAddresses)
            frameSamples.append(frames)
        }
        let primaryAddresses = hexSamples.first ?? []
        let primaryFrames = frameSamples.first ?? []
        let event = QAHangEvent(
            elapsedSeconds: elapsedSeconds,
            stepIndex: stepIndex,
            stepName: stepName,
            durationMs: durationMs,
            timestampISO8601: QAProcessTelemetry.iso8601Now(),
            callStackAddresses: primaryAddresses,
            symbolicatedFrames: primaryFrames,
            sampleCount: hexSamples.isEmpty ? nil : hexSamples.count,
            stackSamples: hexSamples.isEmpty ? nil : hexSamples,
            symbolicatedSamples: frameSamples.isEmpty ? nil : frameSamples
        )
        lock.withLock {
            events.append(event)
        }
    }

    private func symbolName(for address: UInt) -> String {
        if let cached = symbolCache[address] { return cached }
        var info = Dl_info()
        var text = String(format: "0x%llx", UInt64(address))
        if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 {
            let image = info.dli_fname
                .map { String(cString: $0) }
                .flatMap { $0.split(separator: "/").last.map(String.init) } ?? "?"
            if let symbol = info.dli_sname {
                text = "\(image) \(String(cString: symbol))"
            } else {
                let offset = address &- UInt(bitPattern: info.dli_fbase)
                text = "\(image) +0x\(String(offset, radix: 16))"
            }
        }
        symbolCache[address] = text
        return text
    }

    #if arch(arm64)
    /// Suspends the main thread briefly, copies PC, LR, and frame-pointer chain
    /// into pre-allocated `frames`, then immediately resumes it. Zero locks,
    /// zero heap allocations during suspension.
    private static func sampleMainThread(
        _ target: MainThreadTarget,
        state: UnsafeMutablePointer<UInt64>,
        frames: UnsafeMutablePointer<UInt>,
        maxFrames: Int
    ) -> Int {
        let mask: UInt = 0x0000_FFFF_FFFF_FFFF
        let bottom = target.stackTop &- target.stackSize
        let top = target.stackTop
        guard bottom < top, thread_suspend(target.thread) == KERN_SUCCESS else { return 0 }
        var stateCount = mach_msg_type_number_t(68)
        let kr = state.withMemoryRebound(to: natural_t.self, capacity: 68) {
            thread_get_state(target.thread, thread_state_flavor_t(6), $0, &stateCount)
        }
        var count = 0
        if kr == KERN_SUCCESS {
            frames[0] = UInt(state[32]) & mask
            frames[1] = UInt(state[30]) & mask
            count = 2
            var fp = UInt(state[29])
            while count < maxFrames, fp >= bottom, fp <= top &- 16, fp & 7 == 0 {
                guard let record = UnsafePointer<UInt>(bitPattern: fp) else { break }
                let next = record[0]
                let returnAddress = record[1] & mask
                guard returnAddress != 0 else { break }
                frames[count] = returnAddress
                count += 1
                guard next > fp else { break }
                fp = next
            }
        }
        thread_resume(target.thread)
        return count
    }
    #endif
}
#endif
