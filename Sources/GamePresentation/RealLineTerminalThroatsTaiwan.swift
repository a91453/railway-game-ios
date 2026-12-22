// EXPERIMENT ONLY (not committed): the entries read from a file.
import Foundation

enum RealLineTerminalThroatsTaiwan {
    static let throats: [RealLineTerminalThroat] = {
        guard let path = ProcessInfo.processInfo.environment["THROATS_JSON"], let data = FileManager.default.contents(atPath: path),
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return list.map { entry in
            let form: RealLineTerminalThroat.Form = switch entry["form"] as? String {
            case "none": .scissors(tail: .none)
            case "tail": .scissors(tail: .single)
            case "past": .bothTracksRunOnPast
            default: .single
            }
            let tracks = (entry["tracks"] as? [[Any]] ?? []).map { t in
                RealLineTerminalThroat.PlatformTrack(
                    t[0] as? String ?? "", offset: (t[1] as? NSNumber)?.doubleValue ?? 0, level: (t[2] as? NSNumber)?.intValue ?? 0,
                    main: (t[3] as? NSNumber)?.intValue == 2 ? .second : .first
                )
            }
            return RealLineTerminalThroat(line: entry["line"] as? String ?? "", stop: entry["stop"] as? String ?? "", form: form, tracks: tracks)
        }
    }()

    static let profiles: [RealLineTrackProfile] = []
}
