import Foundation
import CoreAudio
import AudioToolbox
import Combine
import SwiftUI

/// Four bar heights from 0 to 1, updated about 30 times a second while the visualizer runs.
/// Kept apart from `AudioSpectrum` so only the bars redraw that often.
final class SpectrumLevels: ObservableObject {
    @Published var values: [CGFloat] = [0, 0, 0, 0]
}

/// Makes the music bars move with the real sound, like the iPhone's Dynamic Island.
///
/// It uses a Core Audio process tap (macOS 14.2 and later) on everything the Mac plays,
/// splits the sound into four frequency bands (bass, low mids, high mids, treble) and measures
/// how loud each one is. The sound is only measured in memory: nothing is recorded or saved.
/// The first time, macOS asks for "System Audio Recording" permission.
final class AudioSpectrum: ObservableObject {
    enum Status: Equatable {
        case off
        case running
        case failed(String)
    }

    @Published private(set) var status: Status = .off
    /// True while real sound is coming in. When false the bars fall back to their animation.
    @Published private(set) var isLive = false

    let levels = SpectrumLevels()
    /// 0.5 to 1.5, from Settings.
    var sensitivity: Double = 1.0

    private struct TapError: Error {
        let message: String
    }

    private var wanted = false
    private var stopWork: DispatchWorkItem?

    // Core Audio objects, only touched on the main thread.
    private let unknownID = AudioObjectID(kAudioObjectUnknown)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    // Analysis state, only touched on `queue`.
    private let queue = DispatchQueue(label: "io.github.0xpjus.Isla.spectrum", qos: .userInteractive)
    private var channelStride = 2
    private var mixStereo = true
    private var coefficient1: Float = 0.02
    private var coefficient2: Float = 0.1
    private var coefficient3: Float = 0.35
    private var low1: Float = 0
    private var low2: Float = 0
    private var low3: Float = 0
    private var bandEnergy: [Float] = [0, 0, 0, 0]
    private var framesInWindow = 0
    private var windowFrames = 1600
    private var peaks: [Float] = [0.001, 0.001, 0.001, 0.001]
    private var smoothed: [Float] = [0, 0, 0, 0]
    /// Starts "silent", so the bars only switch to the real sound once sound really arrives
    /// (without permission macOS delivers silence).
    private var silentWindows = 15
    private var gain: Float = 1

    /// Turns the visualizer on while music plays. Turning off waits a few seconds, so a short
    /// pause doesn't tear the audio tap down and rebuild it.
    func setWanted(_ want: Bool) {
        guard want != wanted else { return }
        wanted = want
        stopWork?.cancel()
        stopWork = nil
        if want {
            start()
        } else {
            let work = DispatchWorkItem { [weak self] in
                self?.stop()
            }
            stopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
        }
    }

    /// Rebuilds the tap, for example after the sound output changed to AirPods.
    func restartIfRunning() {
        guard status == .running else { return }
        stop()
        if wanted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, self.wanted else { return }
                self.start()
            }
        }
    }

    func shutdown() {
        wanted = false
        stopWork?.cancel()
        stop()
    }

    // MARK: - Tap lifecycle

    private func start() {
        guard aggregateID == unknownID else { return }
        do {
            try createTap()
            status = .running
        } catch let error as TapError {
            stop()
            status = .failed(error.message)
            NSLog("Isla visualizer: %@", error.message)
        } catch {
            stop()
            status = .failed(error.localizedDescription)
        }
    }

    private func stop() {
        if let proc = procID {
            _ = AudioDeviceStop(aggregateID, proc)
            _ = AudioDeviceDestroyIOProcID(aggregateID, proc)
        }
        procID = nil
        if aggregateID != unknownID {
            _ = AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = unknownID
        }
        if tapID != unknownID {
            _ = AudioHardwareDestroyProcessTap(tapID)
            tapID = unknownID
        }
        if status != .off {
            status = .off
        }
        if isLive {
            isLive = false
        }
        levels.values = [0, 0, 0, 0]
    }

    private func createTap() throws {
        // Everything the Mac plays, mixed to stereo. Sound keeps playing normally.
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.muteBehavior = .unmuted

        var newTap = unknownID
        var status = AudioHardwareCreateProcessTap(description, &newTap)
        guard status == 0, newTap != unknownID else {
            throw TapError(message: "Couldn't create the audio tap (error \(status)).")
        }
        tapID = newTap

        var formatAddress = AudioObjectPropertyAddress(
            mSelector: AudioObjectPropertySelector(kAudioTapPropertyFormat),
            mScope: AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal),
            mElement: AudioObjectPropertyElement(0)
        )
        var format = AudioStreamBasicDescription()
        var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        status = AudioObjectGetPropertyData(tapID, &formatAddress, 0, nil, &formatSize, &format)
        guard status == 0 else {
            throw TapError(message: "Couldn't read the audio format (error \(status)).")
        }
        let isFloat = (format.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsFloat)) != 0
        guard format.mFormatID == AudioFormatID(kAudioFormatLinearPCM), isFloat, format.mBitsPerChannel == 32 else {
            throw TapError(message: "The system audio format isn't supported.")
        }
        configureAnalysis(for: format)

        guard let output = AudioOutputMonitor.defaultOutputDevice() else {
            throw TapError(message: "There's no sound output device.")
        }
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Isla Visualizer",
            kAudioAggregateDeviceUIDKey: "io.github.0xpjus.Isla.visualizer.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: output.uid],
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                ],
            ],
        ]
        var newAggregate = unknownID
        status = AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &newAggregate)
        guard status == 0, newAggregate != unknownID else {
            throw TapError(message: "Couldn't create the listening device (error \(status)).")
        }
        aggregateID = newAggregate

        var newProc: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&newProc, aggregateID, queue) { [weak self] _, inputData, _, _, _ in
            self?.analyze(inputData)
        }
        guard status == 0, let proc = newProc else {
            throw TapError(message: "Couldn't start listening (error \(status)).")
        }
        procID = proc

        status = AudioDeviceStart(aggregateID, proc)
        guard status == 0 else {
            throw TapError(message: "Couldn't start listening (error \(status)). Check System Audio Recording permission.")
        }
    }

    // MARK: - Analysis (on `queue`)

    /// One-pole low-pass coefficient for a cutoff frequency.
    private static func lowPass(_ cutoff: Float, sampleRate: Float) -> Float {
        1 - expf(-2 * Float.pi * cutoff / sampleRate)
    }

    private func configureAnalysis(for format: AudioStreamBasicDescription) {
        let channels = Int(max(1, format.mChannelsPerFrame))
        let nonInterleaved = (format.mFormatFlags & AudioFormatFlags(kAudioFormatFlagIsNonInterleaved)) != 0
        let sampleRate = Float(format.mSampleRate > 0 ? format.mSampleRate : 48_000)
        queue.sync {
            channelStride = nonInterleaved ? 1 : channels
            mixStereo = !nonInterleaved && channels >= 2
            // Bands: below ~180 Hz, 180 to 900 Hz, 900 to 3500 Hz, above 3500 Hz.
            coefficient1 = AudioSpectrum.lowPass(180, sampleRate: sampleRate)
            coefficient2 = AudioSpectrum.lowPass(900, sampleRate: sampleRate)
            coefficient3 = AudioSpectrum.lowPass(3500, sampleRate: sampleRate)
            windowFrames = max(256, Int(sampleRate / 30))
            low1 = 0
            low2 = 0
            low3 = 0
            bandEnergy = [0, 0, 0, 0]
            framesInWindow = 0
            peaks = [0.001, 0.001, 0.001, 0.001]
            smoothed = [0, 0, 0, 0]
            silentWindows = 15
        }
    }

    private func analyze(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard buffers.count > 0, let raw = buffers[0].mData else { return }
        let samples = raw.assumingMemoryBound(to: Float.self)
        let sampleCount = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
        let stride = max(channelStride, 1)
        let frames = sampleCount / stride
        guard frames > 0 else { return }
        gain = Float(sensitivity)

        let a1 = coefficient1
        let a2 = coefficient2
        let a3 = coefficient3
        var frame = 0
        while frame < frames {
            let base = frame * stride
            var x = samples[base]
            if mixStereo {
                x = (x + samples[base + 1]) * 0.5
            }
            low1 += a1 * (x - low1)
            low2 += a2 * (x - low2)
            low3 += a3 * (x - low3)
            let bass = low1
            let lowMid = low2 - low1
            let highMid = low3 - low2
            let treble = x - low3
            bandEnergy[0] += bass * bass
            bandEnergy[1] += lowMid * lowMid
            bandEnergy[2] += highMid * highMid
            bandEnergy[3] += treble * treble
            framesInWindow += 1
            if framesInWindow >= windowFrames {
                finishWindow()
            }
            frame += 1
        }
    }

    private func finishWindow() {
        let count = Float(max(framesInWindow, 1))
        var total: Float = 0
        var newLevels: [CGFloat] = [0, 0, 0, 0]
        for band in 0..<4 {
            let rms = (bandEnergy[band] / count).squareRoot()
            total += rms
            // Compress so quiet details still move the bars.
            let compressed = powf(rms, 0.6)
            // Each band adapts to its own recent maximum, so every bar keeps moving.
            peaks[band] = max(compressed, peaks[band] * 0.993, 0.002)
            var target = compressed / peaks[band] * gain
            if compressed < 0.004 {
                target = 0
            }
            target = min(1, target)
            // Rise fast, fall a bit slower, like the iPhone's bars.
            let speed: Float = target > smoothed[band] ? 0.6 : 0.22
            smoothed[band] += (target - smoothed[band]) * speed
            newLevels[band] = CGFloat(smoothed[band])
            bandEnergy[band] = 0
        }
        framesInWindow = 0
        silentWindows = total < 0.0006 ? silentWindows + 1 : 0
        let live = silentWindows < 15
        // Bass on the left, then the mids, treble on the right.
        let ordered: [CGFloat] = [newLevels[0], newLevels[1], newLevels[2], newLevels[3]]
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.status == .running else { return }
            self.levels.values = ordered
            if self.isLive != live {
                self.isLive = live
            }
        }
    }
}
