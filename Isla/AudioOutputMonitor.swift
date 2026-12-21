import AppKit
import CoreAudio
import AudioToolbox
import Combine

/// Builds a four-character Core Audio code such as "blue" as a number.
func fourCharCode(_ code: String) -> UInt32 {
    var result: UInt32 = 0
    for byte in code.utf8.prefix(4) {
        result = (result << 8) | UInt32(byte)
    }
    return result
}

/// The current sound output (speakers, AirPods, AirPlay...).
struct OutputDevice: Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transport: UInt32

    var isBluetooth: Bool {
        transport == fourCharCode("blue") || transport == fourCharCode("blea")
    }

    var isBuiltIn: Bool {
        transport == fourCharCode("bltn")
    }

    var isAirPlay: Bool {
        transport == fourCharCode("airp")
    }

    /// SF Symbol shown in the player for this output.
    var symbolName: String {
        if isBluetooth {
            return AudioOutputMonitor.headphoneSymbol(for: name)
        }
        if isBuiltIn {
            return name.lowercased().contains("headphone") ? "headphones" : "laptopcomputer"
        }
        if isAirPlay {
            return "airplayaudio"
        }
        if transport == fourCharCode("hdmi") || transport == fourCharCode("dprt") {
            return "display"
        }
        return "hifispeaker.fill"
    }
}

/// Watches the default sound output with Core Audio, which needs no permission. This is
/// how Isla notices AirPods connecting (they become the output).
final class AudioOutputMonitor: ObservableObject {
    @Published private(set) var current: OutputDevice?
    /// Every output you can switch to: speakers, AirPods, the monitor...
    @Published private(set) var devices: [OutputDevice] = []
    /// The output's volume from 0 to 1, or nil when it can't be set from the Mac.
    @Published private(set) var volume: Double?
    @Published private(set) var isMuted = false
    /// Devices whose volume is already being watched.
    private var watchedDevices = Set<AudioDeviceID>()
    /// Called with the previous and the new output.
    var onChange: ((OutputDevice?, OutputDevice?) -> Void)?

    private var listening = false

    /// Outputs that aren't really there, for the README pictures.
    static func sample(_ devices: [OutputDevice], current: Int) -> AudioOutputMonitor {
        let monitor = AudioOutputMonitor()
        monitor.devices = devices
        monitor.show(output: current, volume: 0.5)
        return monitor
    }

    func show(output: Int, volume: Double) {
        current = devices[output]
        self.volume = volume
    }

    func start() {
        current = AudioOutputMonitor.defaultOutputDevice()
        refreshSound()
        guard !listening else { return }
        listening = true
        var address = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(kAudioHardwarePropertyDefaultOutputDevice),
            mScope: AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal),
            mElement: AudioObjectPropertyElement(0)
        )
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main
        ) { [weak self] _, _ in
            self?.outputChanged()
        }
        if status != 0 {
            NSLog("Isla: couldn't watch the sound output (%d)", status)
        }
        // Devices coming and going.
        var devicesAddress = AudioOutputMonitor.address(kAudioHardwarePropertyDevices)
        _ = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, DispatchQueue.main) { [weak self] _, _ in
            self?.refreshSound()
        }
    }

    private func outputChanged() {
        let old = current
        let new = AudioOutputMonitor.defaultOutputDevice()
        guard old != new else { return }
        current = new
        refreshSound()
        onChange?(old, new)
    }

    // MARK: - Volume and switching

    /// Reads the list of outputs and the current one's volume again.
    func refreshSound() {
        let list = AudioOutputMonitor.outputDevices()
        if devices != list { devices = list }
        readVolume()
        guard let device = current, !watchedDevices.contains(device.id) else { return }
        watchedDevices.insert(device.id)
        for selector in [AudioOutputMonitor.volumeSelector, kAudioDevicePropertyMute] {
            var address = AudioOutputMonitor.address(selector, scope: kAudioDevicePropertyScopeOutput)
            _ = AudioObjectAddPropertyListenerBlock(device.id, &address, DispatchQueue.main) { [weak self] _, _ in
                self?.readVolume()
            }
        }
    }

    private func readVolume() {
        var newVolume: Double?
        var newMuted = false
        if let device = current {
            if AudioOutputMonitor.canSet(device.id, AudioOutputMonitor.volumeSelector) {
                newVolume = AudioOutputMonitor.volume(of: device.id)
            }
            newMuted = AudioOutputMonitor.outputNumber(device.id, kAudioDevicePropertyMute) == 1
        }
        if volume != newVolume { volume = newVolume }
        if isMuted != newMuted { isMuted = newMuted }
    }

    func setVolume(_ value: Double) {
        guard let device = current, volume != nil else { return }
        let level = min(max(value, 0), 1)
        if isMuted && level > 0 { setMuted(false) }
        var number = Float32(level)
        var address = AudioOutputMonitor.address(AudioOutputMonitor.volumeSelector, scope: kAudioDevicePropertyScopeOutput)
        let status = AudioObjectSetPropertyData(device.id, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &number)
        if status == 0 { volume = level }
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    private func setMuted(_ muted: Bool) {
        guard let device = current, AudioOutputMonitor.canSet(device.id, kAudioDevicePropertyMute) else { return }
        var number = UInt32(muted ? 1 : 0)
        var address = AudioOutputMonitor.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        let status = AudioObjectSetPropertyData(device.id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &number)
        if status == 0 { isMuted = muted }
    }

    /// Makes this the Mac's sound output, like the Sound menu does.
    func select(_ device: OutputDevice) {
        guard device.uid != current?.uid else { return }
        var id = device.id
        var address = AudioOutputMonitor.address(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id)
        if status != 0 {
            NSLog("Isla: couldn't switch the sound output (%d)", status)
        }
    }

    /// kAudioHardwareServiceDeviceProperty_VirtualMainVolume ("vmvc"): one volume for all channels.
    private static let volumeSelector: AudioObjectPropertySelector = fourCharCode("vmvc")

    private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal)
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: AudioObjectPropertyElement(0))
    }

    private static func canSet(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = AudioOutputMonitor.address(selector, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(id, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(id, &address, &settable) == 0 && settable.boolValue
    }

    private static func outputNumber(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioOutputMonitor.address(selector, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == 0 ? value : nil
    }

    /// The outputs macOS lists in its own Sound menu.
    private static func outputDevices() -> [OutputDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioOutputMonitor.address(kAudioHardwarePropertyDevices)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == 0, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == 0 else { return [] }
        var result: [OutputDevice] = []
        for id in ids {
            var streams = AudioOutputMonitor.address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
            var streamSize = UInt32(0)
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == 0, streamSize > 0,
                  outputNumber(id, kAudioDevicePropertyDeviceCanBeDefaultDevice) != 0,
                  uint32Property(id, kAudioDevicePropertyIsHidden) != 1,
                  let name = stringProperty(id, AudioObjectPropertySelector(kAudioObjectPropertyName)),
                  let uid = stringProperty(id, AudioObjectPropertySelector(kAudioDevicePropertyDeviceUID)),
                  // Isla's own listening device for the music bars.
                  !uid.hasPrefix("io.github.0xpjus.Isla") else { continue }
            let transport = uint32Property(id, AudioObjectPropertySelector(kAudioDevicePropertyTransportType)) ?? 0
            result.append(OutputDevice(id: id, uid: uid, name: name, transport: transport))
        }
        // The Mac's own speakers first, then by name.
        return result.sorted { ($0.isBuiltIn ? 0 : 1, $0.name) < ($1.isBuiltIn ? 0 : 1, $1.name) }
    }

    static func defaultOutputDevice() -> OutputDevice? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(kAudioHardwarePropertyDefaultOutputDevice),
            mScope: AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal),
            mElement: AudioObjectPropertyElement(0)
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        guard status == 0, deviceID != 0 else { return nil }
        let name = stringProperty(deviceID, AudioObjectPropertySelector(kAudioObjectPropertyName)) ?? "Speakers"
        let uid = stringProperty(deviceID, AudioObjectPropertySelector(kAudioDevicePropertyDeviceUID)) ?? "\(deviceID)"
        let transport = uint32Property(deviceID, AudioObjectPropertySelector(kAudioDevicePropertyTransportType)) ?? 0
        return OutputDevice(id: deviceID, uid: uid, name: name, transport: transport)
    }

    /// Output volume from 0 to 1, when the device exposes one.
    static func volume(of deviceID: AudioDeviceID) -> Double? {
        var address = AudioObjectPropertyAddress(
            // kAudioHardwareServiceDeviceProperty_VirtualMainVolume ("vmvc").
            mSelector: fourCharCode("vmvc"),
            mScope: AudioObjectPropertyScope(kAudioDevicePropertyScopeOutput),
            mElement: AudioObjectPropertyElement(0)
        )
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
        guard status == 0 else { return nil }
        return Double(min(max(volume, 0), 1))
    }

    /// The best SF Symbol for headphones with this name.
    static func headphoneSymbol(for name: String) -> String {
        let lower = name.lowercased()
        let candidates: [String]
        if lower.contains("airpods max") {
            candidates = ["airpods.max", "airpodsmax", "headphones"]
        } else if lower.contains("airpods pro") {
            candidates = ["airpods.pro", "airpodspro", "airpods", "headphones"]
        } else if lower.contains("airpods") {
            candidates = ["airpods.gen3", "airpods", "headphones"]
        } else if lower.contains("beats") {
            candidates = ["beats.headphones", "headphones"]
        } else {
            candidates = ["headphones"]
        }
        for symbol in candidates where NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil {
            return symbol
        }
        return "headphones"
    }

    private static func stringProperty(_ deviceID: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal),
            mElement: AudioObjectPropertyElement(0)
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, pointer)
        }
        guard status == 0, let unmanaged = value else { return nil }
        return unmanaged.takeRetainedValue() as String
    }

    private static func uint32Property(_ deviceID: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal),
            mElement: AudioObjectPropertyElement(0)
        )
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return status == 0 ? value : nil
    }
}
