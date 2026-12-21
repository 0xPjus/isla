import SwiftUI
import AppKit

/// Shown when the pointer rests on the island and nothing is playing:
/// clock, date, battery and quick buttons to open a music app.
struct IdleExpandedView: View {
    let layout: IslandLayout
    @ObservedObject var power: PowerMonitor
    var panel: PlayerPanel = .none
    let timer: IslandTimer
    let audio: AudioOutputMonitor
    @ObservedObject var settings: AppSettings
    let shelf: FileShelf
    @ObservedObject var history: ListeningHistory
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 10) {
            overview
                .frame(height: IslandSizes.expandedIdleBody)
            if panel == .sound {
                SoundPanel(audio: audio)
                    .transition(.opacity)
            } else if panel == .timer {
                TimerPanel(timer: timer, settings: settings)
                    .transition(.opacity)
            } else if panel == .shelf {
                ShelfPanel(shelf: shelf)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, layout.contentTop)
        .padding(.bottom, IslandSizes.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var overview: some View {
        HStack(alignment: .center, spacing: 14) {
            clock
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 7) {
                if power.hasBattery {
                    battery
                }
                HStack(spacing: 6) {
                    ForEach(Self.players, id: \.bundleID) { player in
                        playerButton(title: player.title, bundleID: player.bundleID)
                    }
                    if settings.timerEnabled {
                        TimerButton(timer: timer, isOpen: panel == .timer, size: 11.5, frameSize: 22, action: { actions.togglePanel(.timer) })
                    }
                    if settings.shelfEnabled {
                        ShelfButton(shelf: shelf, isOpen: panel == .shelf, size: 11.5, frameSize: 22, action: { actions.togglePanel(.shelf) })
                    }
                    if settings.soundPanelEnabled {
                        IslandIconButton(
                            systemName: "speaker.wave.2.fill",
                            size: 11,
                            color: Color.white.opacity(panel == .sound ? 1 : 0.6),
                            frameSize: 22,
                            action: { actions.togglePanel(.sound) }
                        )
                        .help("Volume and output")
                    }
                    IslandIconButton(
                        systemName: "gearshape.fill",
                        size: 11,
                        color: Color.white.opacity(0.6),
                        frameSize: 22,
                        action: actions.openSettings
                    )
                    .help("Isla settings")
                }
            }
        }
    }

    /// The date, and today's music once there's a minute of it.
    private func subtitle(at date: Date) -> String {
        let heard = history.todaySeconds
        guard settings.todayInIsland, heard >= 60 else { return Self.dateFormatter.string(from: date) }
        return "\(Self.shortDateFormatter.string(from: date)) · \(listeningTime(heard)) of music"
    }

    private var clock: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.timeFormatter.string(from: context.date))
                    .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.white)
                Text(subtitle(at: context.date))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
        }
    }

    private var battery: some View {
        HStack(spacing: 5) {
            Text(verbatim: "\(power.percent)%")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.85))
            Image(systemName: batterySymbolName(percent: power.percent, charging: power.isCharging))
                .font(.system(size: 15))
                .foregroundStyle(batteryColor)
        }
    }

    private var batteryColor: Color {
        if power.isCharging { return Color.green }
        if power.percent <= 20 { return Color.red }
        return Color.white.opacity(0.85)
    }

    private func playerButton(title: String, bundleID: String) -> some View {
        Button(action: { actions.openApp(bundleID) }) {
            if settings.appIconsInIsland, let icon = MenuBarSpace.appInfo(for: bundleID)?.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 22, height: 22)
            } else {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
        }
        .buttonStyle(IslandButtonStyle())
        .help("Open \(title)")
    }

    private struct Player {
        let title: String
        let bundleID: String
    }

    /// Music apps that are installed on this Mac.
    private static let players: [Player] = [
        Player(title: "Spotify", bundleID: "com.spotify.client"),
        Player(title: "Music", bundleID: "com.apple.Music"),
    ].filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        return formatter
    }()

    /// For when today's music shares the line.
    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter
    }()
}
