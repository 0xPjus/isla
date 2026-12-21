import SwiftUI

extension AppSettings {
    /// Every extra, on.
    func turnEverythingOn() {
        setFeatures(on: true)
    }

    /// Only the music. Your history, shelf and shortcuts are kept, only switched off.
    func keepItSimple() {
        setFeatures(on: false)
        lockScreenStyle = .bigArtwork
        lockScreenScale = 1
    }

    private func setFeatures(on: Bool) {
        tidyNames = on
        findCovers = on
        timerEnabled = on
        soundPanelEnabled = on
        shelfEnabled = on
        keepHistory = on
        todayInIsland = on
        shortcutsEnabled = on
        appIconsInIsland = on
    }

    private var features: [Bool] {
        [tidyNames, findCovers, timerEnabled, soundPanelEnabled, shelfEnabled, keepHistory, todayInIsland, shortcutsEnabled, appIconsInIsland]
    }

    var hasEverythingOn: Bool { features.allSatisfy { $0 } }

    var isSimple: Bool {
        !features.contains(true) && lockScreenStyle == .bigArtwork && lockScreenScale == 1
    }
}

/// One page with a switch for every extra, and a button to turn them all off.
struct FeaturesPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var router: SettingsRouter

    var body: some View {
        Form {
            Section("Songs") {
                feature("Tidy up song names", "Splits \u{201C}Artist - Song\u{201D} files into the song and its artist.", $settings.tidyNames)
                feature("Find missing covers", "Looks up the cover of songs that have none.", $settings.findCovers)
                feature("Listening history", "Counts what you listen to, for Your Music.", $settings.keepHistory, .yourMusic)
            }
            Section("Island") {
                feature("Volume and output", "The output icon opens a volume slider and your outputs.", $settings.soundPanelEnabled)
                feature("Timer", "A countdown next to the music.", $settings.timerEnabled, .timer)
                feature("File shelf", "Drop files on the island to keep them or AirDrop them.", $settings.shelfEnabled, .shelf)
                feature("Keyboard shortcuts", "Control the island and the music from any app.", $settings.shortcutsEnabled, .shortcuts)
            }
            Section("Looks") {
                look("Lock screen", settings.lockScreenPlayer ? settings.lockScreenStyle.label : "Off", .lockScreen)
                look("Songs without artwork", settings.missingArtwork.label, .music)
                feature("Narrower for long menus", "Makes room for the menus of apps like Xcode and Word.", $settings.makeRoomForMenus, .island)
            }
            Section("Open island when nothing plays") {
                feature("Today's listening time", "Shows next to the date.", $settings.todayInIsland)
                feature("App icons", "Icons for Spotify and Music. Off shows their names.", $settings.appIconsInIsland)
            }
            Section {
                HStack {
                    Button("Turn Everything On", action: settings.turnEverythingOn)
                        .disabled(settings.hasEverythingOn)
                    Button("Keep It Simple", action: settings.keepItSimple)
                        .disabled(settings.isSimple)
                    Spacer()
                }
            } footer: {
                Text("Keep It Simple switches these extras off, so the island is only about your music, and resets the lock screen to the big artwork. A running timer stops. Nothing is deleted: your listening history, the files on your shelf and your shortcuts are still there when you turn them on again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// A look with several choices, and the page to change it on.
    private func look(_ title: String, _ current: String, _ page: SettingsPane) -> some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 8)
            Text(current)
                .foregroundStyle(.secondary)
            Button("Change") { router.pane = page }
                .controlSize(.small)
        }
    }

    private func feature(_ title: String, _ detail: String, _ isOn: Binding<Bool>, _ page: SettingsPane? = nil) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let page = page, isOn.wrappedValue {
                Button("Options") { router.pane = page }
                    .controlSize(.small)
            }
            Toggle(title, isOn: isOn)
                .labelsHidden()
        }
    }
}
