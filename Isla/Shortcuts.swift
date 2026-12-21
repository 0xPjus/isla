import SwiftUI
import AppKit
import Carbon.HIToolbox
import Combine

/// What a keyboard shortcut can do.
enum ShortcutAction: String, CaseIterable, Identifiable, Codable {
    case open
    case playPause
    case next
    case previous
    case timer
    case shelf

    var id: String { rawValue }

    var label: String {
        switch self {
        case .open: return "Open or close the island"
        case .playPause: return "Play or pause"
        case .next: return "Next song"
        case .previous: return "Previous song"
        case .timer: return "Timer"
        case .shelf: return "File shelf"
        }
    }

    /// A number for the system to report back.
    var number: UInt32 { UInt32(ShortcutAction.allCases.firstIndex(of: self) ?? 0) + 1 }
}

/// A key with its modifiers.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    /// The raw value of `NSEvent.ModifierFlags`, with only Control, Option, Shift and Command.
    var modifiers: UInt
    /// The key as printed on the keyboard.
    var key: String

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// "⌃⌥I"
    var text: String {
        var result = ""
        if flags.contains(.control) { result += "\u{2303}" }
        if flags.contains(.option) { result += "\u{2325}" }
        if flags.contains(.shift) { result += "\u{21E7}" }
        if flags.contains(.command) { result += "\u{2318}" }
        return result + key
    }

    fileprivate var carbonModifiers: UInt32 {
        var result = 0
        if flags.contains(.control) { result |= controlKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.shift) { result |= shiftKey }
        if flags.contains(.command) { result |= cmdKey }
        return UInt32(result)
    }

    /// The shortcut someone just typed, or nil without Control, Option or Command.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }
        let special: [Int: String] = [
            kVK_LeftArrow: "\u{2190}", kVK_RightArrow: "\u{2192}", kVK_UpArrow: "\u{2191}", kVK_DownArrow: "\u{2193}",
            kVK_Space: "Space", kVK_Return: "\u{21A9}", kVK_Tab: "\u{21E5}",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        let name = special[Int(event.keyCode)] ?? (event.characters(byApplyingModifiers: []) ?? "").uppercased()
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        self.init(Int(event.keyCode), flags, name)
    }

    init(_ keyCode: Int, _ flags: NSEvent.ModifierFlags, _ key: String) {
        self.keyCode = UInt32(keyCode)
        self.modifiers = flags.rawValue
        self.key = key
    }
}

/// Shortcuts that work in any app. macOS hands them over directly, so Isla needs no permission
/// and never sees anything else you type.
final class ShortcutCenter: ObservableObject {
    @Published private(set) var shortcuts: [ShortcutAction: Shortcut]
    /// Shortcuts macOS refused, usually because another app has them.
    @Published private(set) var refused = Set<ShortcutAction>()

    var perform: ((ShortcutAction) -> Void)?

    var isEnabled = true {
        didSet { if isEnabled != oldValue { register() } }
    }

    private var isPaused = false
    private var registered: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private static let signature = OSType(fourCharCode("ISLA"))
    private static let defaultsKey = "shortcuts"

    static let standard: [ShortcutAction: Shortcut] = [
        .open: Shortcut(kVK_ANSI_I, [.control, .option], "I"),
        .playPause: Shortcut(kVK_ANSI_P, [.control, .option], "P"),
        .next: Shortcut(kVK_RightArrow, [.control, .option], "\u{2192}"),
        .previous: Shortcut(kVK_LeftArrow, [.control, .option], "\u{2190}"),
        .timer: Shortcut(kVK_ANSI_T, [.control, .option], "T"),
        .shelf: Shortcut(kVK_ANSI_S, [.control, .option], "S"),
    ]

    init() {
        if let data = UserDefaults.standard.data(forKey: ShortcutCenter.defaultsKey),
           let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            shortcuts = Dictionary(uniqueKeysWithValues: saved.compactMap { name, shortcut in
                ShortcutAction(rawValue: name).map { ($0, shortcut) }
            })
        } else {
            shortcuts = ShortcutCenter.standard
        }
    }

    func start() {
        guard handler == nil else { return }
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event = event, let context = context else { return OSStatus(eventNotHandledErr) }
                var hotKey = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey
                )
                guard status == noErr else { return status }
                let center = Unmanaged<ShortcutCenter>.fromOpaque(context).takeUnretainedValue()
                return center.pressed(hotKey) ? noErr : OSStatus(eventNotHandledErr)
            },
            1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        if status != noErr {
            NSLog("Isla: couldn't listen for shortcuts (%d)", status)
        }
        register()
    }

    private func pressed(_ hotKey: EventHotKeyID) -> Bool {
        guard hotKey.signature == ShortcutCenter.signature,
              let action = ShortcutAction.allCases.first(where: { $0.number == hotKey.id }) else { return false }
        perform?(action)
        return true
    }

    private func register() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        var failures = Set<ShortcutAction>()
        if isEnabled && !isPaused && handler != nil {
            for (action, shortcut) in shortcuts {
                var reference: EventHotKeyRef?
                let id = EventHotKeyID(signature: ShortcutCenter.signature, id: action.number)
                let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &reference)
                if status == noErr, let reference = reference {
                    registered.append(reference)
                } else {
                    failures.insert(action)
                }
            }
        }
        if refused != failures { refused = failures }
    }

    /// Changes a shortcut, or removes it (nil). A key can only do one thing, so it's taken away
    /// from any other action that had it.
    func set(_ shortcut: Shortcut?, for action: ShortcutAction) {
        var updated = shortcuts
        if let shortcut = shortcut {
            for (other, existing) in updated where other != action
                && existing.keyCode == shortcut.keyCode && existing.modifiers == shortcut.modifiers {
                updated[other] = nil
            }
        }
        updated[action] = shortcut
        shortcuts = updated
        save()
        register()
    }

    func reset() {
        shortcuts = ShortcutCenter.standard
        UserDefaults.standard.removeObject(forKey: ShortcutCenter.defaultsKey)
        register()
    }

    /// Lets go of the shortcuts while a new one is being typed.
    func pause(_ paused: Bool) {
        guard isPaused != paused else { return }
        isPaused = paused
        register()
    }

    private func save() {
        let named = Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(named) {
            UserDefaults.standard.set(data, forKey: ShortcutCenter.defaultsKey)
        }
    }
}

/// The shortcuts' page in Settings.
struct ShortcutSettingsPane: View {
    @ObservedObject var center: ShortcutCenter
    @ObservedObject var settings: AppSettings

    /// The action whose new shortcut is being typed.
    @State var recording: ShortcutAction?
    @State var monitor: Any?

    var body: some View {
        Form {
            Section {
                Toggle("Use keyboard shortcuts", isOn: $settings.shortcutsEnabled)
            } footer: {
                Text("They work in any app. Isla needs no permission for them and never sees anything else you type.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if settings.shortcutsEnabled {
                Section {
                    ForEach(ShortcutAction.allCases) { action in
                        row(action)
                    }
                } footer: {
                    Text("Click a shortcut, then press the new keys with Control, Option or Command. Press Escape to keep the old one.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button("Use the Standard Shortcuts", action: center.reset)
                        .disabled(center.shortcuts == ShortcutCenter.standard)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear(perform: stopRecording)
    }

    private func row(_ action: ShortcutAction) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(action.label)
                if center.refused.contains(action) {
                    Text("Another app is using these keys")
                        .font(.caption)
                        .foregroundStyle(Color.orange)
                }
            }
            Spacer()
            Button {
                if recording == action { stopRecording() } else { record(action) }
            } label: {
                Text(recording == action ? "Press keys…" : (center.shortcuts[action]?.text ?? "None"))
                    .foregroundStyle(center.shortcuts[action] == nil && recording != action ? Color.secondary : Color.primary)
                    .frame(minWidth: 78)
            }
            Button {
                stopRecording()
                center.set(nil, for: action)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .opacity(center.shortcuts[action] == nil ? 0 : 1)
            .help("Remove this shortcut")
        }
    }

    private func record(_ action: ShortcutAction) {
        stopRecording()
        recording = action
        center.pause(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                stopRecording()
            } else if let shortcut = Shortcut(event: event) {
                stopRecording()
                center.set(shortcut, for: action)
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        recording = nil
        center.pause(false)
    }
}
