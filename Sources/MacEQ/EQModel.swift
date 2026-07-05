import Foundation
import AVFAudio

enum BandType: String, Codable, CaseIterable, Identifiable {
    case parametric = "Peaking"
    case lowShelf = "Low Shelf"
    case highShelf = "High Shelf"
    case lowPass = "Low Pass"
    case highPass = "High Pass"

    var id: String { rawValue }

    var avFilterType: AVAudioUnitEQFilterType {
        switch self {
        case .parametric: return .parametric
        case .lowShelf: return .lowShelf
        case .highShelf: return .highShelf
        case .lowPass: return .resonantLowPass
        case .highPass: return .resonantHighPass
        }
    }
}

struct EQBand: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: BandType = .parametric
    var frequency: Double = 1000 // Hz
    var gain: Double = 0        // dB, -24...+24
    var q: Double = 1.0         // 0.1...10 (bandwidth derived)
    var enabled: Bool = true
}

struct EQConfig: Codable {
    var bands: [EQBand]
    var bypass: Bool = false
    var outputGain: Double = 0 // dB

    static let defaultConfig = EQConfig(bands: [
        EQBand(type: .lowShelf, frequency: 80, gain: 0, q: 0.7),
        EQBand(type: .parametric, frequency: 250, gain: 0, q: 1.0),
        EQBand(type: .parametric, frequency: 1000, gain: 0, q: 1.0),
        EQBand(type: .parametric, frequency: 4000, gain: 0, q: 1.0),
        EQBand(type: .highShelf, frequency: 10000, gain: 0, q: 0.7),
    ])
}

enum EQStorage {
    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacEQ", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }

    static func load() -> EQConfig {
        guard let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(EQConfig.self, from: data)
        else { return .defaultConfig }
        return config
    }

    static func save(_ config: EQConfig) {
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
