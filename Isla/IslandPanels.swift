import SwiftUI
import AppKit

/// The extra panel in the open island, under the controls. One at a time.
enum PlayerPanel: Equatable {
    case none
    case sound
    case timer
    case shelf
}

extension Color {
    /// The timer's color, like on the iPhone.
    static let islandTimer = Color(red: 1.0, green: 0.62, blue: 0.04)
}

/// A rounded button with a short text.
struct IslandChip: View {
    let title: String
    var symbol: String? = nil
    var selected = false
    /// Stretches to share the row with its neighbors.
    var fills = false
    let action: () -> Void

    @State var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol = symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
            }
            .foregroundStyle(selected ? Color.black : Color.white.opacity(0.92))
            .fixedSize(horizontal: !fills, vertical: false)
            .padding(.horizontal, 10)
            .frame(maxWidth: fills ? .infinity : nil)
            .frame(height: 28)
            .background(Capsule().fill(selected ? Color.white : Color.white.opacity(hovering ? 0.2 : 0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(IslandButtonStyle())
        .onHover { hovering = $0 }
    }
}

/// A slider that reports every change while you drag.
struct LevelSlider: View {
    let value: Double
    let onChange: (Double) -> Void

    @State var dragValue: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let shown = min(1, max(0, dragValue ?? value))
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.16))
                Rectangle()
                    .fill(Color.white.opacity(0.95))
                    .frame(width: CGFloat(shown) * width)
            }
            .frame(height: dragValue == nil ? 7 : 10)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let fraction = Double(min(max(drag.location.x / width, 0), 1))
                        dragValue = fraction
                        onChange(fraction)
                    }
                    .onEnded { _ in dragValue = nil }
            )
        }
        .animation(.easeOut(duration: 0.15), value: dragValue == nil)
    }
}

/// The box around a panel: two rows on a slightly lighter background.
struct IslandPanelBox<Top: View, Bottom: View>: View {
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom

    var body: some View {
        VStack(spacing: 8) {
            top.frame(height: 26)
            bottom.frame(height: 28)
        }
        .padding(.horizontal, 12)
        .frame(height: IslandSizes.panel)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }
}

// MARK: - Sound

/// Volume, and every output to switch between: this Mac, AirPods, the monitor...
struct SoundPanel: View {
    @ObservedObject var audio: AudioOutputMonitor

    var body: some View {
        IslandPanelBox {
            HStack(spacing: 8) {
                if let volume = audio.volume {
                    let level = audio.isMuted ? 0 : volume
                    IslandIconButton(
                        systemName: SoundPanel.symbol(for: level),
                        size: 13,
                        color: Color.white.opacity(0.85),
                        frameSize: 26,
                        action: audio.toggleMute
                    )
                    .help(audio.isMuted ? "Unmute" : "Mute")
                    LevelSlider(value: level, onChange: audio.setVolume)
                    Text(verbatim: "\(Int((level * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 36, alignment: .trailing)
                } else {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Change the volume on \(audio.current?.name ?? "the output") itself")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(Color.white.opacity(0.6))
        } bottom: {
            if audio.devices.count <= 3 {
                HStack(spacing: 6) {
                    chips(fill: true)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chips(fill: false)
                    }
                }
                .clipShape(Capsule())
            }
        }
    }

    private func chips(fill: Bool) -> some View {
        ForEach(audio.devices, id: \.uid) { device in
            IslandChip(
                title: device.name,
                symbol: device.symbolName,
                selected: device.uid == audio.current?.uid,
                fills: fill,
                action: { audio.select(device) }
            )
            .help("Play on \(device.name)")
        }
    }

    static func symbol(for level: Double) -> String {
        if level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

// MARK: - Timer

/// Redraws its content every second of the countdown.
struct Countdown<Content: View>: View {
    @ObservedObject var timer: IslandTimer
    /// The seconds left and the progress from 0 to 1.
    @ViewBuilder let content: (Double, Double) -> Content

    var body: some View {
        if timer.isRunning {
            TimelineView(.periodic(from: timer.tickAnchor, by: 1)) { context in
                content(timer.remaining(at: context.date), timer.progress(at: context.date))
            }
        } else {
            content(timer.remaining(), timer.progress())
        }
    }
}

/// The countdown in the small island.
struct CompactTimerBadge: View {
    @ObservedObject var timer: IslandTimer
    static let width: CGFloat = 40

    var body: some View {
        Countdown(timer: timer) { remaining, _ in
            Text(verbatim: IslandTimer.text(remaining))
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.islandTimer.opacity(timer.isRunning ? 1 : 0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(width: CompactTimerBadge.width, alignment: .trailing)
    }
}

/// The small island when a timer runs and no music plays.
struct CompactTimerView: View {
    @ObservedObject var timer: IslandTimer
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Countdown(timer: timer) { _, progress in
                ZStack {
                    Circle()
                        .stroke(Color.islandTimer.opacity(0.28), lineWidth: 2.4)
                    Circle()
                        .trim(from: 0, to: CGFloat(1 - progress))
                        .stroke(Color.islandTimer, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .frame(width: 13, height: 13)
            Spacer(minLength: 0)
            CompactTimerBadge(timer: timer)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// Opens the timer panel. Shows the time left while a timer runs.
struct TimerButton: View {
    @ObservedObject var timer: IslandTimer
    let isOpen: Bool
    var size: CGFloat = 13
    var frameSize: CGFloat = 30
    let action: () -> Void

    var body: some View {
        if timer.isActive {
            Button(action: action) {
                Countdown(timer: timer) { remaining, _ in
                    Text(verbatim: IslandTimer.text(remaining))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.islandTimer.opacity(timer.isRunning ? 1 : 0.6))
                        .fixedSize()
                }
                .padding(.horizontal, 5)
                .frame(height: frameSize)
            }
            .buttonStyle(IslandButtonStyle())
            .help("Timer")
        } else {
            IslandIconButton(
                systemName: "timer",
                size: size,
                color: Color.white.opacity(isOpen ? 1 : 0.6),
                frameSize: frameSize,
                action: action
            )
            .help("Timer")
        }
    }
}

/// Starts a timer, or shows the one that's running.
struct TimerPanel: View {
    @ObservedObject var timer: IslandTimer
    @ObservedObject var settings: AppSettings

    var body: some View {
        IslandPanelBox {
            if timer.isActive {
                Countdown(timer: timer) { remaining, progress in
                    HStack(spacing: 12) {
                        Text(verbatim: IslandTimer.text(remaining))
                            .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.islandTimer.opacity(timer.isRunning ? 1 : 0.6))
                            .fixedSize()
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.16))
                                Capsule().fill(Color.islandTimer)
                                    .frame(width: max(5, geometry.size.width * CGFloat(1 - progress)))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    Text("Timer")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text("minutes")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                    Spacer(minLength: 6)
                    pauseMusicToggle
                }
            }
        } bottom: {
            if timer.isActive {
                HStack(spacing: 6) {
                    IslandChip(title: timer.isRunning ? "Pause" : "Resume", action: timer.togglePause)
                    IslandChip(title: "+5 min", action: { timer.add(minutes: 5) })
                    IslandChip(title: "Cancel", action: timer.cancel)
                    Spacer(minLength: 6)
                    pauseMusicToggle
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(settings.timerMinutes, id: \.self) { minutes in
                        IslandChip(title: "\(minutes)", fills: true, action: { timer.start(minutes: minutes) })
                            .help("Start a \(minutes) minute timer")
                    }
                }
            }
        }
    }

    private var pauseMusicToggle: some View {
        Button {
            settings.timerPausesMusic.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: settings.timerPausesMusic ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(settings.timerPausesMusic ? Color.islandTimer : Color.white.opacity(0.5))
                Text("Pause music at the end")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .fixedSize()
            }
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandButtonStyle())
    }
}

/// The timer's page in Settings.
struct TimerSettingsPane: View {
    @ObservedObject var timer: IslandTimer
    @ObservedObject var settings: AppSettings

    @State var newMinutes = 30

    static let sounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]
    /// As many as fit in the island.
    static let mostTimes = 6

    var body: some View {
        Form {
            Section {
                Toggle("Timer in the island", isOn: $settings.timerEnabled)
                if settings.timerEnabled {
                    Toggle("Show the time left in the small island", isOn: $settings.timerInSmallIsland)
                }
            } footer: {
                Text("Start one here, from the timer button in the open island, or by right-clicking the island.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if settings.timerEnabled {
                startSection
                endSection
                timesSection
            }
        }
        .formStyle(.grouped)
    }

    private var startSection: some View {
        Section(timer.isActive ? "Running" : "Start a timer") {
            if timer.isActive {
                HStack(spacing: 10) {
                    Countdown(timer: timer) { remaining, _ in
                        Text(verbatim: IslandTimer.text(remaining))
                            .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(timer.isRunning ? Color.primary : Color.secondary)
                    }
                    Spacer()
                    Button(timer.isRunning ? "Pause" : "Resume", action: timer.togglePause)
                    Button("Add 5 Minutes") { timer.add(minutes: 5) }
                    Button("Cancel", role: .cancel, action: timer.cancel)
                }
            } else {
                HStack(spacing: 8) {
                    ForEach(settings.timerMinutes, id: \.self) { minutes in
                        Button {
                            timer.start(minutes: minutes)
                        } label: {
                            Text("\(minutes) min").frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private var endSection: some View {
        Section {
            Toggle("Pause the music", isOn: $settings.timerPausesMusic)
            Toggle("Play a sound", isOn: $settings.timerChime)
            if settings.timerChime {
                Picker("Sound", selection: $settings.timerSound) {
                    ForEach(TimerSettingsPane.sounds, id: \.self) { sound in
                        Text(sound).tag(sound)
                    }
                }
                .onChange(of: settings.timerSound) { _, sound in
                    NSSound(named: NSSound.Name(sound))?.play()
                }
            }
        } header: {
            Text("When it ends")
        } footer: {
            Text("Turn on \u{201C}Pause the music\u{201D} to fall asleep to a playlist. When Isla pauses your music it stays quiet, without the sound.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var timesSection: some View {
        Section {
            ForEach(settings.timerMinutes, id: \.self) { minutes in
                HStack {
                    Text(minutes == 1 ? "1 minute" : "\(minutes) minutes")
                    Spacer()
                    Button {
                        settings.timerMinutes.removeAll { $0 == minutes }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(settings.timerMinutes.count <= 1)
                    .help("Remove this time")
                }
            }
            if settings.timerMinutes.count < TimerSettingsPane.mostTimes {
                HStack {
                    TextField("Minutes", value: $newMinutes, format: .number)
                        .frame(maxWidth: 160)
                    Spacer()
                    Button("Add", action: addTime)
                        .disabled(!canAdd)
                }
            }
            Button("Use the Standard Times") { settings.timerMinutes = IslandTimer.presets }
                .disabled(settings.timerMinutes == IslandTimer.presets)
        } header: {
            Text("Times to choose from")
        } footer: {
            Text("Up to \(TimerSettingsPane.mostTimes) times, from 1 minute to 10 hours. Remove one to add another.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var canAdd: Bool {
        (1...600).contains(newMinutes) && !settings.timerMinutes.contains(newMinutes)
    }

    private func addTime() {
        guard canAdd else { return }
        settings.timerMinutes = (settings.timerMinutes + [newMinutes]).sorted()
    }
}
