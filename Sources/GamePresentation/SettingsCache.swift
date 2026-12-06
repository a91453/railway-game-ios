import Foundation

/// MOUNTAIN-FOLLOW-FPS (decision 1166): settings the screens read while
/// they draw (the line palette, the 3D look, the screen doors, the winter
/// decorations), kept after the first read until any setting changes.
///
/// Following a train on the 3D map at 10×, half the main thread went to
/// reading these from `UserDefaults` again and again, once a line colour,
/// once a scene key, once a frame (a Time Profiler run on the Simulator,
/// 2026-12-05). A value read here is the device's own setting, as
/// `UserDefaults` gives it; `UserDefaults.didChangeNotification` (posted
/// by every `set`, `@AppStorage` too) forgets them all, so the next read
/// takes the new one. Linux's Foundation posts no such notification, so a
/// test there that changes a setting calls `forget()` itself.
public final class SettingsCache: @unchecked Sendable {
    /// The cache of the app's own settings.
    public static let shared = SettingsCache(defaults: .standard)

    private let defaults: UserDefaults
    private let center: NotificationCenter
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    /// One more each time the values are forgotten, so a read that raced
    /// a change does not keep the value from before it.
    private var generation = 0
    private(set) var observer: NSObjectProtocol?

    public init(defaults: UserDefaults, center: NotificationCenter = .default) {
        self.defaults = defaults
        self.center = center
        observer = center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.forget()
        }
    }

    deinit {
        if let observer { center.removeObserver(observer) }
    }

    /// Forgets every value kept, so the next reads take the settings anew.
    public func forget() {
        lock.lock()
        values.removeAll(keepingCapacity: true)
        generation &+= 1
        lock.unlock()
    }

    /// `UserDefaults.string(forKey:)`, kept.
    public func string(forKey key: String) -> String? {
        value("s|" + key) { $0.string(forKey: key) }
    }

    /// The setting `key` as a Bool, or `fallback` when it was never set.
    public func bool(forKey key: String, default fallback: Bool) -> Bool {
        value("b|" + key) { ($0.object(forKey: key) as? Bool) ?? fallback }
    }

    private struct Box<T> {
        let value: T
    }

    private func value<T>(_ name: String, read: (UserDefaults) -> T) -> T {
        lock.lock()
        if let kept = values[name] as? Box<T> {
            lock.unlock()
            return kept.value
        }
        let seen = generation
        lock.unlock()
        let read = read(defaults)
        lock.lock()
        if generation == seen { values[name] = Box(value: read) }
        lock.unlock()
        return read
    }
}
