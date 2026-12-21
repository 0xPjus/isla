import AppKit
import Combine

/// The countdown in the island. It's saved, so it survives Isla restarting (an update, for
/// example), and it's checked again when the Mac wakes up.
final class IslandTimer: ObservableObject {
    /// When it ends, while it's running.
    @Published private(set) var endDate: Date?
    /// Seconds left, while it's paused.
    @Published private(set) var pausedRemaining: Double?
    /// Its full length in seconds, with any time added.
    @Published private(set) var total: Double = 0

    /// Called with the timer's length when it reaches zero.
    var onFinish: ((Double) -> Void)?

    static let presets = [5, 10, 15, 25, 45, 60]

    private let saves: Bool
    private var fireTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    /// Keeps macOS from slowing Isla down in the background while the timer runs.
    private var activity: NSObjectProtocol?

    /// `saves` is false for the README pictures.
    init(saves: Bool = true) {
        self.saves = saves
        guard saves else { return }
        restore()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.schedule()
        }
    }

    /// Shows a timer that's already part of the way through, for the README pictures.
    func show(remaining: Double, of length: Double) {
        total = length
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(remaining)
    }

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isRunning: Bool { endDate != nil }

    func remaining(at date: Date = Date()) -> Double {
        if let end = endDate { return max(0, end.timeIntervalSince(date)) }
        return pausedRemaining ?? 0
    }

    /// From 0 (just started) to 1 (done).
    func progress(at date: Date = Date()) -> Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, 1 - remaining(at: date) / total))
    }

    /// The countdown changes exactly on these seconds.
    var tickAnchor: Date {
        endDate?.addingTimeInterval(-total) ?? Date()
    }

    /// "24:59". Rounded up, so a 25 minute timer starts at 25:00.
    static func text(_ remaining: Double) -> String {
        formatPlaybackTime(max(0, (remaining - 0.05).rounded(.up)))
    }

    func start(minutes: Int) {
        start(seconds: Double(minutes) * 60)
    }

    func start(seconds: Double) {
        total = seconds
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(total)
        schedule()
    }

    func add(minutes: Int) {
        guard isActive else { return }
        let extra = Double(minutes) * 60
        total += extra
        if let end = endDate {
            endDate = end.addingTimeInterval(extra)
        } else if let left = pausedRemaining {
            pausedRemaining = left + extra
        }
        schedule()
    }

    func togglePause() {
        if endDate != nil {
            pausedRemaining = remaining()
            endDate = nil
        } else if let left = pausedRemaining {
            pausedRemaining = nil
            endDate = Date().addingTimeInterval(left)
        }
        schedule()
    }

    func cancel() {
        endDate = nil
        pausedRemaining = nil
        total = 0
        schedule()
    }

    private func schedule() {
        fireTimer?.invalidate()
        fireTimer = nil
        save()
        guard let end = endDate else {
            if let activity = activity {
                ProcessInfo.processInfo.endActivity(activity)
                self.activity = nil
            }
            return
        }
        if activity == nil && saves {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Isla's timer is running"
            )
        }
        let timer = Timer(timeInterval: max(0.01, end.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            self?.finish()
        }
        RunLoop.main.add(timer, forMode: .common)
        fireTimer = timer
    }

    private func finish() {
        let length = total
        cancel()
        onFinish?(length)
    }

    // MARK: - Saving

    private func save() {
        guard saves else { return }
        let defaults = UserDefaults.standard
        defaults.set(endDate?.timeIntervalSince1970 ?? 0, forKey: "timerEnd")
        defaults.set(pausedRemaining ?? 0, forKey: "timerPaused")
        defaults.set(total, forKey: "timerTotal")
    }

    private func restore() {
        let defaults = UserDefaults.standard
        let length = defaults.double(forKey: "timerTotal")
        guard length > 0 else { return }
        let end = defaults.double(forKey: "timerEnd")
        let left = defaults.double(forKey: "timerPaused")
        if end > Date().timeIntervalSince1970 {
            total = length
            endDate = Date(timeIntervalSince1970: end)
        } else if left > 0 {
            total = length
            pausedRemaining = left
        }
        // One that ended while Isla was closed is forgotten.
        schedule()
    }
}
