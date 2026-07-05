import SwiftUI
import AppKit
import CoreAudio
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var controller: EQController
    @State private var showImportSheet = false
    @State private var showSavePrompt = false
    @State private var presetName = ""

    var body: some View {
        VStack(spacing: 12) {
            header
            curveView
            Divider()
            bandList
            footer
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 560)
    }

    private var header: some View {
        HStack {
            Text("MacEQ").font(.title2.bold())
            presetsMenu
            devicePicker
            Spacer()
            if let error = controller.errorMessage {
                Text(error).foregroundStyle(.red).font(.caption).lineLimit(2)
            }
            Toggle("Bypass", isOn: $controller.config.bypass)
                .toggleStyle(.switch)
            Button(controller.isRunning ? "Stop" : "Start") {
                controller.isRunning ? controller.stop() : controller.start()
            }
            .keyboardShortcut(.space, modifiers: [])
        }
        .sheet(isPresented: $showImportSheet) {
            ImportPresetSheet()
        }
        .alert("Save Preset", isPresented: $showSavePrompt) {
            TextField("Preset name", text: $presetName)
            Button("Save") {
                controller.savePreset(named: presetName)
                presetName = ""
            }
            Button("Cancel", role: .cancel) { presetName = "" }
        } message: {
            Text("Save the current EQ settings as a named preset.")
        }
    }

    private var devicePicker: some View {
        Picker("Output", selection: $controller.selectedDeviceID) {
            Text("System Default").tag(AudioDeviceID?.none)
            ForEach(controller.outputDevices) { device in
                Text(device.name).tag(AudioDeviceID?.some(device.id))
            }
        }
        .frame(maxWidth: 260)
        .onAppear { controller.refreshDevices() }
    }

    private var presetsMenu: some View {
        Menu("Presets") {
            if controller.presetNames.isEmpty {
                Text("No saved presets")
            } else {
                ForEach(controller.presetNames, id: \.self) { name in
                    Button(name) { controller.loadPreset(named: name) }
                }
                Divider()
                Menu("Delete") {
                    ForEach(controller.presetNames, id: \.self) { name in
                        Button(name, role: .destructive) {
                            controller.deletePreset(named: name)
                        }
                    }
                }
            }
            Divider()
            Button("Save Current as Preset…") { showSavePrompt = true }
            Button("Import (AutoEQ / EqualizerAPO)…") { showImportSheet = true }
        }
        .frame(width: 110)
    }

    private var curveView: some View {
        Canvas { context, size in
            let response = ResponseCurve.totalResponse(
                bands: controller.config.bands, sampleRate: 48000, points: 200)
            let dbRange = 24.0

            // Grid: 0 dB line
            let midY = size.height / 2
            context.stroke(
                Path { $0.move(to: CGPoint(x: 0, y: midY)); $0.addLine(to: CGPoint(x: size.width, y: midY)) },
                with: .color(.gray.opacity(0.4)), lineWidth: 1)

            // Frequency gridlines
            for f in [100.0, 1000.0, 10000.0] {
                let x = xPosition(freq: f, width: size.width)
                context.stroke(
                    Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                    with: .color(.gray.opacity(0.2)), lineWidth: 1)
                context.draw(
                    Text(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))").font(.caption2).foregroundColor(.gray),
                    at: CGPoint(x: x + 12, y: size.height - 8))
            }

            // Response curve
            var path = Path()
            for (i, point) in response.enumerated() {
                let x = xPosition(freq: point.freq, width: size.width)
                let y = midY - CGFloat(point.db / dbRange) * midY
                let clampedY = min(max(y, 0), size.height)
                if i == 0 { path.move(to: CGPoint(x: x, y: clampedY)) }
                else { path.addLine(to: CGPoint(x: x, y: clampedY)) }
            }
            context.stroke(path, with: .color(controller.config.bypass ? .gray : .accentColor), lineWidth: 2)

            // Band markers
            for band in controller.config.bands where band.enabled {
                let x = xPosition(freq: band.frequency, width: size.width)
                let y = midY - CGFloat(band.gain / dbRange) * midY
                context.fill(
                    Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)),
                    with: .color(.accentColor))
            }
        }
        .frame(height: 160)
        .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.15)))
    }

    private func xPosition(freq: Double, width: CGFloat) -> CGFloat {
        let logMin = log10(20.0), logMax = log10(20000.0)
        return CGFloat((log10(freq) - logMin) / (logMax - logMin)) * width
    }

    private var bandList: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach($controller.config.bands) { $band in
                    BandRow(band: $band) {
                        controller.removeBand(band.id)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Add Band") { controller.addBand() }
                .disabled(controller.config.bands.count >= EQEngine.maxBands)
            Button("Reset All") { controller.resetAll() }
            Spacer()
            Text("Output Gain")
            Slider(value: $controller.config.outputGain, in: -24...24, step: 0.5)
                .frame(width: 160)
            Text(String(format: "%+.1f dB", controller.config.outputGain))
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)
        }
    }
}

struct ImportPresetSheet: View {
    @EnvironmentObject var controller: EQController
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var name = ""
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Preset").font(.headline)
            Text("Paste AutoEQ / EqualizerAPO text (Preamp + Filter lines) or load a .txt file.")
                .font(.caption).foregroundStyle(.secondary)

            TextEditor(text: $text)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 200)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))

            HStack {
                Button("Load from File…") { openFile() }
                TextField("Save as preset (optional)", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            if failed {
                Text("Couldn't parse that — expected lines like: Filter 1: ON PK Fc 180 Hz Gain -3.3 dB Q 0.57")
                    .font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Import") {
                    if controller.importPresetText(text, saveAs: name.isEmpty ? nil : name) {
                        dismiss()
                    } else {
                        failed = true
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 480)
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let contents = try? String(contentsOf: url, encoding: .utf8) {
            text = contents
            if name.isEmpty {
                name = url.deletingPathExtension().lastPathComponent
            }
        }
    }
}

struct BandRow: View {
    @Binding var band: EQBand
    var onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: $band.enabled)
                .toggleStyle(.checkbox)
                .labelsHidden()

            Picker("", selection: $band.type) {
                ForEach(BandType.allCases) { type in
                    Text(type.rawValue).tag(type)
                }
            }
            .labelsHidden()
            .frame(width: 110)

            // Frequency (log slider)
            VStack(alignment: .leading, spacing: 2) {
                Text(freqLabel).font(.caption).monospacedDigit()
                Slider(value: logFrequency, in: log10(20)...log10(20000))
            }
            .frame(minWidth: 140)

            // Gain
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "%+.1f dB", band.gain)).font(.caption).monospacedDigit()
                Slider(value: $band.gain, in: -24...24)
            }
            .frame(minWidth: 120)
            .disabled(band.type == .lowPass || band.type == .highPass)
            .opacity(band.type == .lowPass || band.type == .highPass ? 0.4 : 1)

            // Q
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "Q %.2f", band.q)).font(.caption).monospacedDigit()
                Slider(value: $band.q, in: 0.1...10)
            }
            .frame(minWidth: 100)

            Button(role: .destructive) { onRemove() } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
        .opacity(band.enabled ? 1 : 0.5)
    }

    private var freqLabel: String {
        band.frequency >= 1000
            ? String(format: "%.2f kHz", band.frequency / 1000)
            : String(format: "%.0f Hz", band.frequency)
    }

    private var logFrequency: Binding<Double> {
        Binding(
            get: { log10(band.frequency) },
            set: { band.frequency = pow(10, $0) }
        )
    }
}
