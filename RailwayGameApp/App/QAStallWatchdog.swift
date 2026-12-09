#if DEBUG || QA_HARNESS
@preconcurrency import Darwin
import Foundation
import GamePresentation
import QuartzCore

// Decision 1251 (QA-COMMAND-HARNESS): dedicated background main-thread stall
// watchdog. Pings the main queue every 25 ms; when responsiveness exceeds the
// configured hang threshold, captures the main thread's call stack safely
// without allocating while the main thread is suspended.

final class QAStallWatchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var running = false
    private var thresholdSeconds = 0.05
    private var runStart: CFTimeInterval = 0
    private var currentStepIndex = 0
    private var currentStepName = "init"
    private var pingAcked = true
    private var pingAckTime: CFTimeInterval = 0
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
        let pollInterval = 0.025
        #if arch(arm64)
        // Allocated once so zero heap allocation occurs while the main thread
        // is suspended (avoids colliding with the malloc lock).
        let stateBuffer = UnsafeMutablePointer<UInt64>.allocate(capacity: 34)
        let frameBuffer = UnsafeMutablePointer<UInt>.allocate(capacity: 64)
        defer {
            stateBuffer.deallocate()
            frameBuffer.deallocate()
        }
        #endif

        while lock.withLock({ running }) {
            let pingSentAt = CACurrentMediaTime()
            lock.withLock {
                pingAcked = false
                pingAckTime = 0
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let now = CACurrentMediaTime()
                self.lock.withLock {
                    self.pingAcked = true
                    self.pingAckTime = now
                }
            }

            var capturedStack: [UInt] = []
            var hangRecordedForPing = false

            while true {
                Thread.sleep(forTimeInterval: pollInterval)
                let (isRunning, acked, ackTime, threshold, stepIndex, stepName, start) = lock.withLock {
                    (running, pingAcked, pingAckTime, thresholdSeconds, currentStepIndex, currentStepName, runStart)
                }

                let now = CACurrentMediaTime()
                if acked {
                    let duration = (ackTime > 0 ? ackTime : now) - pingSentAt
                    if duration >= threshold {
                        recordHang(
                            elapsedSeconds: max(0, pingSentAt - start),
                            stepIndex: stepIndex,
                            stepName: stepName,
                            durationMs: duration * 1_000.0,
                            addresses: capturedStack
                        )
                    }
                    break
                }

                if !isRunning {
                    let duration = now - pingSentAt
                    if duration >= threshold {
                        recordHang(
                            elapsedSeconds: max(0, pingSentAt - start),
                            stepIndex: stepIndex,
                            stepName: stepName,
                            durationMs: duration * 1_000.0,
                            addresses: capturedStack
                        )
                    }
                    return
                }

                if !hangRecordedForPing, (now - pingSentAt) >= threshold {
                    hangRecordedForPing = true
                    #if arch(arm64)
                    if let target {
                        let count = Self.sampleMainThread(target, state: stateBuffer, frames: frameBuffer, maxFrames: 64)
                        if count > 0 {
                            capturedStack = Array(UnsafeBufferPointer(start: frameBuffer, count: count))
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
        addresses: [UInt]
    ) {
        let hexAddresses = addresses.map { String(format: "0x%llx", UInt64($0)) }
        let frames = addresses.enumerated().map { idx, addr in
            symbolName(for: idx == 0 || addr == 0 ? addr : addr - 1)
        }
        let event = QAHangEvent(
            elapsedSeconds: elapsedSeconds,
            stepIndex: stepIndex,
            stepName: stepName,
            durationMs: durationMs,
            timestampISO8601: QAProcessTelemetry.iso8601Now(),
            callStackAddresses: hexAddresses,
            symbolicatedFrames: frames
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
