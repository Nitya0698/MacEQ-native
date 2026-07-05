import Foundation
import SwiftUI
import CoreAudio
import AVFAudio

/// Observable glue between the UI, the tap, and the EQ engine.
@MainActor
final class EQController: ObservableObject {
    @Published var config: EQConfig = EQStorage.load() {
        didSet {
            engine?.apply(config: config)
            scheduleSave()
        }
    }
    @Published var isRunning = false
    @Published var errorMessage: String?
    @Published var presetNames: [String] = PresetStore.list()
    @Published var outputDevices: [OutputDevice] = AudioDevices.outputDevices()
    @Published var selectedDeviceID: AudioDeviceID? {
        didSet {
            guard oldValue != selectedDeviceID else { return }
            if isRunning { restart() }
        }
    }

    private var configChangeObserver: NSObjectProtocol?

    private var tap: SystemAudioTap?
    private var engine: EQEngine?
    private var saveTask: Task<Void, Never>?

    func start() {
        guard !isRunning else { return }
        errorMessage = nil

        let ring = StereoRingBuffer(capacityFrames: 48000) // ~1s headroom
        let tap = SystemAudioTap(ringBuffer: ring)
        let engine = EQEngine(ringBuffer: ring)

        do {
            try tap.start()
            // Source format = tap rate (that's what's in the ring buffer);
            // the engine's mixer resamples to the DAC's rate automatically.
            try engine.start(sampleRate: tap.sampleRate,
                             outputDeviceID: selectedDeviceID)
            engine.apply(config: config)
            self.tap = tap
            self.engine = engine
            isRunning = true
            observeConfigChanges()
        } catch {
            tap.stop()
            engine.stop()
            errorMessage = error.localizedDescription
            isRunning = false
        }
    }

    func stop() {
        if let configChangeObserver {
            NotificationCenter.default.removeObserver(configChangeObserver)
            self.configChangeObserver = nil
        }
        engine?.stop()
        tap?.stop()
        engine = nil
        tap = nil
        isRunning = false
    }

    func restart() {
        stop()
        start()
    }

    func refreshDevices() {
        outputDevices = AudioDevices.outputDevices()
        // Selected device unplugged? Fall back to system default.
        if let selected = selectedDeviceID,
           !outputDevices.contains(where: { $0.id == selected }) {
            selectedDeviceID = nil
        }
    }

    /// Engine emits this when the device's format changes or it's unplugged;
    /// rebuild the graph so audio keeps flowing.
    private func observeConfigChanges() {
        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.refreshDevices()
                self.restart()
            }
        }
    }

    func addBand() {
        guard config.bands.count < EQEngine.maxBands else { return }
        config.bands.append(EQBand(type: .parametric, frequency: 1000, gain: 0, q: 1.0))
    }

    func removeBand(_ id: UUID) {
        config.bands.removeAll { $0.id == id }
    }

    func resetAll() {
        config = .defaultConfig
    }

    // MARK: - Presets

    /// Import EqualizerAPO / AutoEQ text. Returns false if nothing parseable.
    @discardableResult
    func importPresetText(_ text: String, saveAs name: String?) -> Bool {
        guard let parsed = PresetParser.parse(text) else {
            errorMessage = "Couldn't parse preset text"
            return false
        }
        errorMessage = nil
        config = parsed
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            savePreset(named: name)
        }
        return true
    }

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        PresetStore.save(config, name: trimmed)
        presetNames = PresetStore.list()
    }

    func loadPreset(named name: String) {
        guard let loaded = PresetStore.load(name: name) else { return }
        config = loaded
    }

    func deletePreset(named name: String) {
        PresetStore.delete(name: name)
        presetNames = PresetStore.list()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = config
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            EQStorage.save(snapshot)
        }
    }
}
