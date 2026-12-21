import Foundation
import IOKit.ps
import Combine

/// Watches the battery: percentage, charging state, plug and unplug.
final class PowerMonitor: ObservableObject {
    @Published private(set) var percent = 100
    @Published private(set) var isCharging = false
    @Published private(set) var isOnAC = false
    @Published private(set) var hasBattery = false

    /// Called with the battery percentage when the charger is plugged in.
    var onPluggedIn: ((Int) -> Void)?
    /// Called once at 20% and once at 10% while on battery.
    var onLowBattery: ((Int) -> Void)?

    private var runLoopSource: CFRunLoopSource?
    private var started = false
    private var lastAlertLevel = 101

    func start() {
        guard !started else { return }
        started = true
        read(notify: false)

        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context = context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.read(notify: true)
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, CFRunLoopMode.commonModes)
        }
    }

    fileprivate func read(notify: Bool) {
        guard let infoRef = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return }
        guard let listRef = IOPSCopyPowerSourcesList(infoRef)?.takeRetainedValue() else { return }

        var foundBattery = false
        var newPercent = percent
        var newCharging = false
        var newOnAC = false
        for item in listRef as NSArray {
            guard let descriptionRef = IOPSGetPowerSourceDescription(infoRef, item as CFTypeRef)?.takeUnretainedValue(),
                  let description = descriptionRef as NSDictionary as? [String: Any] else { continue }
            guard (description["Type"] as? String) == "InternalBattery" else { continue }
            foundBattery = true
            let current = (description["Current Capacity"] as? NSNumber)?.intValue ?? 0
            let maximum = (description["Max Capacity"] as? NSNumber)?.intValue ?? 100
            newPercent = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : current
            newCharging = (description["Is Charging"] as? NSNumber)?.boolValue ?? false
            newOnAC = (description["Power Source State"] as? String) == "AC Power"
        }

        let wasOnAC = isOnAC
        if hasBattery != foundBattery { hasBattery = foundBattery }
        if percent != newPercent { percent = newPercent }
        if isCharging != newCharging { isCharging = newCharging }
        if isOnAC != newOnAC { isOnAC = newOnAC }

        guard foundBattery else { return }
        if !notify {
            // Don't alert right after launch for a level we were already at.
            lastAlertLevel = newPercent <= 10 ? 10 : (newPercent <= 20 ? 20 : 101)
            return
        }
        if newOnAC && !wasOnAC {
            onPluggedIn?(newPercent)
        }
        if newOnAC {
            lastAlertLevel = 101
        } else {
            for level in [20, 10] where newPercent <= level && lastAlertLevel > level {
                lastAlertLevel = level
                onLowBattery?(newPercent)
                break
            }
        }
    }
}
