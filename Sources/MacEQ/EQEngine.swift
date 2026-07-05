import Foundation
import AVFAudio
import CoreAudio
import AudioToolbox

/// Pulls tapped system audio from the ring buffer, runs it through
/// AVAudioUnitEQ (Apple's parametric EQ), and plays it to the default output.
final class EQEngine {
    static let maxBands = 16

    private let engine = AVAudioEngine()
    private let eqUnit = AVAudioUnitEQ(numberOfBands: EQEngine.maxBands)
    private var sourceNode: AVAudioSourceNode!
    private let ringBuffer: StereoRingBuffer

    init(ringBuffer: StereoRingBuffer) {
        self.ringBuffer = ringBuffer
    }

    func start(sampleRate: Double, outputDeviceID: AudioDeviceID? = nil) throws {
        // Route the engine's output to a specific device (e.g. an external DAC)
        // before starting. nil = system default output.
        if let outputDeviceID {
            try setOutputDevice(outputDeviceID)
        }

        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 2,
            interleaved: false
        )!

        let ring = ringBuffer
        sourceNode = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard ablPointer.count >= 2,
                  let left = ablPointer[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = ablPointer[1].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            ring.read(left: left, right: right, frames: Int(frameCount))
            return noErr
        }

        engine.attach(sourceNode)
        engine.attach(eqUnit)
        engine.connect(sourceNode, to: eqUnit, format: format)
        engine.connect(eqUnit, to: engine.mainMixerNode, format: format)

        try engine.start()
    }

    func stop() {
        engine.stop()
    }

    /// Point the engine's output unit at a specific hardware device.
    func setOutputDevice(_ deviceID: AudioDeviceID) throws {
        guard let audioUnit = engine.outputNode.audioUnit else {
            throw TapError.osStatus("outputNode.audioUnit unavailable", -1)
        }
        var id = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &id,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard status == noErr else {
            throw TapError.osStatus("SetOutputDevice", status)
        }
    }

    /// Push the current config into the AVAudioUnitEQ bands.
    func apply(config: EQConfig) {
        eqUnit.bypass = config.bypass
        eqUnit.globalGain = Float(config.outputGain)

        for (index, avBand) in eqUnit.bands.enumerated() {
            if index < config.bands.count {
                let band = config.bands[index]
                avBand.filterType = band.type.avFilterType
                avBand.frequency = Float(band.frequency)
                avBand.gain = Float(band.gain)
                avBand.bandwidth = Float(Self.qToBandwidth(band.q))
                avBand.bypass = !band.enabled
            } else {
                avBand.bypass = true
                avBand.gain = 0
            }
        }
    }

    /// Convert Q factor to bandwidth in octaves (what AVAudioUnitEQ expects).
    static func qToBandwidth(_ q: Double) -> Double {
        let clampedQ = max(0.05, q)
        return (2.0 / log(2.0)) * asinh(1.0 / (2.0 * clampedQ))
    }
}
