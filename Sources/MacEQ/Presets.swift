import Foundation

/// Parsing for EqualizerAPO / AutoEQ style preset text, e.g.:
///   Preamp: -6.0 dB
///   Filter 1: ON PK Fc 180 Hz Gain -3.3 dB Q 0.57
enum PresetParser {
    static func parse(_ text: String) -> EQConfig? {
        var bands: [EQBand] = []
        var preamp = 0.0

        let preampRegex = try! NSRegularExpression(
            pattern: #"Preamp:\s*(-?[\d.]+)\s*dB"#, options: [.caseInsensitive])
        let filterRegex = try! NSRegularExpression(
            pattern: #"Filter\s*\d+\s*:\s*(ON|OFF)\s+(PK|LSC|HSC|LS|HS|LPQ?|HPQ?)\s+Fc\s+([\d.]+)\s*Hz(?:\s+Gain\s+(-?[\d.]+)\s*dB)?(?:\s+Q\s+([\d.]+))?"#,
            options: [.caseInsensitive])

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let range = NSRange(line.startIndex..., in: line)

            if let m = preampRegex.firstMatch(in: line, range: range),
               let r = Range(m.range(at: 1), in: line),
               let value = Double(line[r]) {
                preamp = value
                continue
            }

            if let m = filterRegex.firstMatch(in: line, range: range) {
                func group(_ i: Int) -> String? {
                    guard m.range(at: i).location != NSNotFound,
                          let r = Range(m.range(at: i), in: line) else { return nil }
                    return String(line[r])
                }
                guard let onOff = group(1),
                      let typeStr = group(2)?.uppercased(),
                      let freq = group(3).flatMap(Double.init) else { continue }

                let type: BandType
                switch typeStr {
                case "PK": type = .parametric
                case "LSC", "LS": type = .lowShelf
                case "HSC", "HS": type = .highShelf
                case "LP", "LPQ": type = .lowPass
                case "HP", "HPQ": type = .highPass
                default: continue
                }

                bands.append(EQBand(
                    type: type,
                    frequency: min(max(freq, 20), 20000),
                    gain: min(max(group(4).flatMap(Double.init) ?? 0, -24), 24),
                    q: min(max(group(5).flatMap(Double.init) ?? 0.7, 0.1), 10),
                    enabled: onOff.uppercased() == "ON"
                ))
            }
        }

        guard !bands.isEmpty else { return nil }
        return EQConfig(bands: Array(bands.prefix(EQEngine.maxBands)),
                        bypass: false,
                        outputGain: min(max(preamp, -24), 24))
    }
}

/// Named preset persistence — one JSON file per preset in
/// ~/Library/Application Support/MacEQ/Presets/
enum PresetStore {
    private static var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacEQ/Presets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func url(for name: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        return directory.appendingPathComponent("\(safe).json")
    }

    static func list() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return files.filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(5)) }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static func save(_ config: EQConfig, name: String) {
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: url(for: name), options: .atomic)
        }
    }

    static func load(name: String) -> EQConfig? {
        guard let data = try? Data(contentsOf: url(for: name)) else { return nil }
        return try? JSONDecoder().decode(EQConfig.self, from: data)
    }

    static func delete(name: String) {
        try? FileManager.default.removeItem(at: url(for: name))
    }
}
