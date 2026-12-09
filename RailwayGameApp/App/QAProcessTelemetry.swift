#if DEBUG || QA_HARNESS
@preconcurrency import Darwin
import Foundation
import MachO
import os
import QuartzCore

// Decision 1251 (QA-COMMAND-HARNESS): low-overhead Darwin process telemetry
// for the in-app QA harness. Compiled exclusively under DEBUG or QA_HARNESS
// and stripped completely from standard Release archives.

/// Point-in-time memory reading from Darwin `task_vm_info` and
/// `os_proc_available_memory()`.
struct QAMemorySnapshot: Sendable {
    let physFootprintMB: Double
    let availableMB: Double?
    let internalMB: Double?
    let compressedMB: Double?
    let residentMB: Double?
}

/// Cumulative CPU and monotonic wall clock reading for step CPU% deltas.
struct QACPUTimeSnapshot: Sendable {
    let cpuSeconds: Double
    let wallSeconds: CFTimeInterval
}

/// Main Mach-O executable identity for offline symbolication (`atos -l`).
struct QABinaryImageInfo: Sendable {
    let uuid: String
    let slideHex: String
}

enum QAProcessTelemetry {
    private static let bytesPerMB = 1_048_576.0

    /// Build configuration label emitted in QA reports.
    static var buildConfiguration: String {
        #if DEBUG
        return "Debug"
        #else
        return "Release+QA_HARNESS"
        #endif
    }

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    static var deviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty {
            return simulated
        }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "iOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    static var physicalMemoryMB: Double {
        Double(ProcessInfo.processInfo.physicalMemory) / bytesPerMB
    }

    static var activeProcessorCount: Int {
        ProcessInfo.processInfo.activeProcessorCount
    }

    static func thermalStateName() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    static func iso8601Now() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }

    /// Reads Darwin `task_vm_info` (`phys_footprint`, `internal`, `compressed`,
    /// `resident_size`) plus `os_proc_available_memory()` Jetsam headroom.
    static func memorySnapshot() -> QAMemorySnapshot {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let availableBytes = os_proc_available_memory()
        let availableMB = availableBytes > 0 ? Double(availableBytes) / bytesPerMB : nil
        guard kr == KERN_SUCCESS else {
            return QAMemorySnapshot(
                physFootprintMB: 0,
                availableMB: availableMB,
                internalMB: nil,
                compressedMB: nil,
                residentMB: nil
            )
        }
        return QAMemorySnapshot(
            physFootprintMB: Double(info.phys_footprint) / bytesPerMB,
            availableMB: availableMB,
            internalMB: Double(info.internal) / bytesPerMB,
            compressedMB: Double(info.compressed) / bytesPerMB,
            residentMB: Double(info.resident_size) / bytesPerMB
        )
    }

    /// Reads cumulative process CPU time (live threads + terminated threads).
    static func cpuSnapshot() -> QACPUTimeSnapshot {
        var totalCPU = 0.0

        var basic = mach_task_basic_info_data_t()
        var basicCount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
        let basicKR = withUnsafeMutablePointer(to: &basic) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &basicCount)
            }
        }
        if basicKR == KERN_SUCCESS {
            totalCPU += timeValueSeconds(basic.user_time) + timeValueSeconds(basic.system_time)
        }

        var threadTimes = task_thread_times_info_data_t()
        var threadCount = mach_msg_type_number_t(MemoryLayout<task_thread_times_info_data_t>.size / MemoryLayout<natural_t>.size)
        let threadKR = withUnsafeMutablePointer(to: &threadTimes) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(threadCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_THREAD_TIMES_INFO), $0, &threadCount)
            }
        }
        if threadKR == KERN_SUCCESS {
            totalCPU += timeValueSeconds(threadTimes.user_time) + timeValueSeconds(threadTimes.system_time)
        }

        return QACPUTimeSnapshot(cpuSeconds: totalCPU, wallSeconds: CACurrentMediaTime())
    }

    /// Computes average process CPU percentage between two snapshots.
    static func cpuPercent(from start: QACPUTimeSnapshot, to end: QACPUTimeSnapshot) -> Double {
        let wallDelta = end.wallSeconds - start.wallSeconds
        guard wallDelta > 0.001 else { return 0 }
        let cpuDelta = max(0, end.cpuSeconds - start.cpuSeconds)
        return (cpuDelta / wallDelta) * 100.0
    }

    /// Extracts the main executable's Mach-O `LC_UUID` and ASLR slide for
    /// offline `atos` symbolication.
    static let binaryImageInfo: QABinaryImageInfo = {
        let count = _dyld_image_count()
        for index in 0..<count {
            guard let header = _dyld_get_image_header(index) else { continue }
            guard header.pointee.filetype == MH_EXECUTE else { continue }
            let slide = _dyld_get_image_vmaddr_slide(index)
            let slideHex = String(format: "0x%llx", UInt64(bitPattern: Int64(slide)))
            let uuid = extractUUID(from: header) ?? "unknown"
            return QABinaryImageInfo(uuid: uuid, slideHex: slideHex)
        }
        return QABinaryImageInfo(uuid: "unknown", slideHex: "0x0")
    }()

    private static func timeValueSeconds(_ value: time_value_t) -> Double {
        Double(value.seconds) + Double(value.microseconds) / 1_000_000.0
    }

    private static func extractUUID(from header: UnsafePointer<mach_header>) -> String? {
        let is64 = header.pointee.magic == MH_MAGIC_64 || header.pointee.magic == MH_CIGAM_64
        let headerSize = is64 ? MemoryLayout<mach_header_64>.size : MemoryLayout<mach_header>.size
        let commandCount = header.pointee.ncmds
        var cursor = UnsafeRawPointer(header).advanced(by: headerSize)
        for _ in 0..<commandCount {
            let cmd = cursor.assumingMemoryBound(to: load_command.self).pointee
            if cmd.cmd == LC_UUID {
                let uuidCmd = cursor.assumingMemoryBound(to: uuid_command.self).pointee
                let bytes = withUnsafeBytes(of: uuidCmd.uuid) { Array($0) }
                guard bytes.count == 16 else { return nil }
                return String(
                    format: "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
                    bytes[0], bytes[1], bytes[2], bytes[3],
                    bytes[4], bytes[5],
                    bytes[6], bytes[7],
                    bytes[8], bytes[9],
                    bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
                )
            }
            guard cmd.cmdsize > 0 else { break }
            cursor = cursor.advanced(by: Int(cmd.cmdsize))
        }
        return nil
    }
}
#endif
