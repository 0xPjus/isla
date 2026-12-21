import SwiftUI
import AppKit

/// Short notifications: AirPods connected, charging, low battery, messages, song changes.
struct HUDView: View {
    let content: HUDContent
    let layout: IslandLayout
    let battery: BatteryLevels?
    let volume: Double?
    let artwork: NSImage?
    let artworkAccent: Color
    let barColor: Color
    let isPlaying: Bool
    /// The song playing now. The song preview reads it live, so a late artist update shows.
    let songInfo: NowPlayingInfo?
    let bars: BarEngine

    var body: some View {
        inner
            .frame(height: IslandSizes.hudBody)
            .padding(.horizontal, 18)
            .padding(.top, layout.contentTop)
            .padding(.bottom, IslandSizes.hudBottomPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var inner: some View {
        switch content {
        case let .airpods(name, symbol):
            airpods(name: name, symbol: symbol)
        case let .charging(percent):
            charging(percent: percent)
        case let .lowBattery(percent):
            lowBattery(percent: percent)
        case let .message(title, subtitle, symbol):
            message(title: title, subtitle: subtitle, symbol: symbol)
        case let .song(title, artist):
            song(title: songInfo?.title ?? title, artist: songInfo?.artist ?? artist)
        }
    }

    private func song(title: String, artist: String) -> some View {
        HStack(spacing: 12) {
            ArtworkView(image: artwork, size: 40, cornerRadius: 9, accent: artworkAccent, info: songInfo, bars: bars)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                if !artist.isEmpty {
                    Text(artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            LiveAudioBars(
                engine: bars,
                info: songInfo,
                color: barColor,
                barCount: 4,
                height: 16,
                barWidth: 3
            )
        }
    }

    private func airpods(name: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(Color.white)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text("Connected")
                        .foregroundStyle(Color.green)
                    if let volume = volume {
                        Text(verbatim: "· Volume \(Int((volume * 100).rounded()))%")
                            .foregroundStyle(Color.white.opacity(0.5))
                    }
                }
                .font(.system(size: 11, weight: .medium))
            }
            Spacer(minLength: 6)
            batteryRings
        }
        .animation(.easeOut(duration: 0.25), value: battery)
    }

    @ViewBuilder
    private var batteryRings: some View {
        if let battery = battery, !battery.isEmpty {
            HStack(spacing: 10) {
                if let left = battery.left {
                    BatteryRing(level: left, label: "L")
                }
                if let right = battery.right {
                    BatteryRing(level: right, label: "R")
                }
                if let caseLevel = battery.caseLevel {
                    BatteryRing(level: caseLevel, label: "Case")
                }
                if let main = battery.main {
                    BatteryRing(level: main, label: "Battery")
                }
            }
            .transition(.opacity)
        }
    }

    private func charging(percent: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.green)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("Charging")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text("Connected to power")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.5))
            }
            Spacer(minLength: 6)
            Text(verbatim: "\(percent)%")
                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.green)
            Image(systemName: batterySymbolName(percent: percent, charging: true))
                .font(.system(size: 22))
                .foregroundStyle(Color.green)
        }
    }

    private func lowBattery(percent: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "battery.25")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Color.red)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("Low battery")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text(verbatim: "\(percent)% left, plug in soon")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.5))
            }
            Spacer(minLength: 6)
            Text(verbatim: "\(percent)%")
                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color.red)
        }
    }

    private func message(title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            Spacer(minLength: 0)
        }
    }
}
