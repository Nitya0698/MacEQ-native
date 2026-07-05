import Foundation

/// Computes the combined magnitude response (dB) of all bands for plotting.
/// Uses Audio EQ Cookbook biquad coefficients — close enough to
/// AVAudioUnitEQ's response for visualization purposes.
enum ResponseCurve {
    struct Biquad { var b0, b1, b2, a1, a2: Double }

    static func coefficients(for band: EQBand, sampleRate: Double) -> Biquad {
        let f0 = min(band.frequency, sampleRate / 2 * 0.95)
        let w0 = 2 * Double.pi * f0 / sampleRate
        let cosw = cos(w0), sinw = sin(w0)
        let q = max(0.05, band.q)
        let alpha = sinw / (2 * q)
        let bigA = pow(10, band.gain / 40)

        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0

        switch band.type {
        case .parametric:
            b0 = 1 + alpha * bigA
            b1 = -2 * cosw
            b2 = 1 - alpha * bigA
            a0 = 1 + alpha / bigA
            a1 = -2 * cosw
            a2 = 1 - alpha / bigA
        case .lowShelf:
            let sqrtA = sqrt(bigA)
            b0 = bigA * ((bigA + 1) - (bigA - 1) * cosw + 2 * sqrtA * alpha)
            b1 = 2 * bigA * ((bigA - 1) - (bigA + 1) * cosw)
            b2 = bigA * ((bigA + 1) - (bigA - 1) * cosw - 2 * sqrtA * alpha)
            a0 = (bigA + 1) + (bigA - 1) * cosw + 2 * sqrtA * alpha
            a1 = -2 * ((bigA - 1) + (bigA + 1) * cosw)
            a2 = (bigA + 1) + (bigA - 1) * cosw - 2 * sqrtA * alpha
        case .highShelf:
            let sqrtA = sqrt(bigA)
            b0 = bigA * ((bigA + 1) + (bigA - 1) * cosw + 2 * sqrtA * alpha)
            b1 = -2 * bigA * ((bigA - 1) + (bigA + 1) * cosw)
            b2 = bigA * ((bigA + 1) + (bigA - 1) * cosw - 2 * sqrtA * alpha)
            a0 = (bigA + 1) - (bigA - 1) * cosw + 2 * sqrtA * alpha
            a1 = 2 * ((bigA - 1) - (bigA + 1) * cosw)
            a2 = (bigA + 1) - (bigA - 1) * cosw - 2 * sqrtA * alpha
        case .lowPass:
            b0 = (1 - cosw) / 2
            b1 = 1 - cosw
            b2 = (1 - cosw) / 2
            a0 = 1 + alpha
            a1 = -2 * cosw
            a2 = 1 - alpha
        case .highPass:
            b0 = (1 + cosw) / 2
            b1 = -(1 + cosw)
            b2 = (1 + cosw) / 2
            a0 = 1 + alpha
            a1 = -2 * cosw
            a2 = 1 - alpha
        }

        return Biquad(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    static func magnitudeDB(biquad: Biquad, frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        let cw = cos(w), c2w = cos(2 * w)
        let sw = sin(w), s2w = sin(2 * w)
        let numRe = biquad.b0 + biquad.b1 * cw + biquad.b2 * c2w
        let numIm = -(biquad.b1 * sw + biquad.b2 * s2w)
        let denRe = 1 + biquad.a1 * cw + biquad.a2 * c2w
        let denIm = -(biquad.a1 * sw + biquad.a2 * s2w)
        let num = numRe * numRe + numIm * numIm
        let den = denRe * denRe + denIm * denIm
        guard den > 0 else { return 0 }
        return 10 * log10(num / den)
    }

    /// Total response in dB at `points` log-spaced frequencies from 20 Hz to 20 kHz.
    static func totalResponse(bands: [EQBand], sampleRate: Double, points: Int) -> [(freq: Double, db: Double)] {
        let active = bands.filter { $0.enabled }
        let biquads = active.map { coefficients(for: $0, sampleRate: sampleRate) }
        let logMin = log10(20.0), logMax = log10(20000.0)
        return (0..<points).map { i in
            let freq = pow(10, logMin + (logMax - logMin) * Double(i) / Double(points - 1))
            let db = biquads.reduce(0.0) { $0 + magnitudeDB(biquad: $1, frequency: freq, sampleRate: sampleRate) }
            return (freq, db)
        }
    }
}
