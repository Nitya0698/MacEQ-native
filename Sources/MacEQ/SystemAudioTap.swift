import Foundation
import CoreAudio
import AudioToolbox

enum TapError: LocalizedError {
    case osStatus(String, OSStatus)
    var errorDescription: String? {
        if case let .osStatus(op, status) = self {
            return "\(op) failed (OSStatus \(status))"
        }
        return nil
    }
}

/// Captures ALL system audio via a Core Audio process tap (macOS 14.2+).
/// The tap mutes the original output, so audio is only heard through our
/// EQ engine — no BlackHole / virtual driver needed.
final class SystemAudioTap {
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private let tapUUID = UUID()

    private(set) var sampleRate: Double = 48000
    private(set) var channelCount: Int = 2

    let ringBuffer: StereoRingBuffer

    init(ringBuffer: StereoRingBuffer) {
        self.ringBuffer = ringBuffer
    }

    func start() throws {
        // Global tap of all processes, excluding our own (prevents feedback loop).
        let ownProcess = try translatePIDToProcessObject(pid: ProcessInfo.processInfo.processIdentifier)
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [ownProcess])
        description.uuid = tapUUID
        description.name = "MacEQ System Tap"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped // mute original, we re-emit EQ'd audio

        var newTapID = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateProcessTap(description, &newTapID)
        guard status == noErr else { throw TapError.osStatus("AudioHardwareCreateProcessTap", status) }
        tapID = newTapID

        // Read the tap's stream format to learn the system sample rate.
        var formatAddress = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        status = AudioObjectGetPropertyData(tapID, &formatAddress, 0, nil, &size, &asbd)
        if status == noErr {
            sampleRate = asbd.mSampleRate
            channelCount = Int(asbd.mChannelsPerFrame)
        }

        // Wrap the tap in a private aggregate device so we can attach an IOProc.
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MacEQ Aggregate",
            kAudioAggregateDeviceUIDKey: "com.nitya.maceq.aggregate",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [Any](),
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUUID.uuidString,
                    kAudioSubTapDriftCompensationKey: true,
                ]
            ],
        ]

        var newAggregateID = AudioObjectID(kAudioObjectUnknown)
        status = AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &newAggregateID)
        guard status == noErr else {
            cleanupTap()
            throw TapError.osStatus("AudioHardwareCreateAggregateDevice", status)
        }
        aggregateID = newAggregateID

        // IOProc: receives tapped system audio, pushes it into the ring buffer.
        let ring = ringBuffer
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, nil) {
            _, inInputData, _, _, _ in
            let bufferList = UnsafeMutableAudioBufferListPointer(
                UnsafeMutablePointer(mutating: inInputData)
            )
            guard bufferList.count > 0 else { return }

            if bufferList.count == 1, bufferList[0].mNumberChannels >= 2 {
                // Interleaved stereo in a single buffer
                let buf = bufferList[0]
                guard let data = buf.mData?.assumingMemoryBound(to: Float.self) else { return }
                let totalSamples = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
                ring.write(data, samples: totalSamples)
            } else {
                // Deinterleaved: interleave L/R before writing
                let left = bufferList[0]
                let right = bufferList.count > 1 ? bufferList[1] : bufferList[0]
                guard let lPtr = left.mData?.assumingMemoryBound(to: Float.self),
                      let rPtr = right.mData?.assumingMemoryBound(to: Float.self) else { return }
                let frames = Int(left.mDataByteSize) / MemoryLayout<Float>.size
                var interleaved = [Float](repeating: 0, count: frames * 2)
                for f in 0..<frames {
                    interleaved[f * 2] = lPtr[f]
                    interleaved[f * 2 + 1] = rPtr[f]
                }
                interleaved.withUnsafeBufferPointer { p in
                    ring.write(p.baseAddress!, samples: frames * 2)
                }
            }
        }
        guard status == noErr, ioProcID != nil else {
            cleanup()
            throw TapError.osStatus("AudioDeviceCreateIOProcIDWithBlock", status)
        }

        status = AudioDeviceStart(aggregateID, ioProcID)
        guard status == noErr else {
            cleanup()
            throw TapError.osStatus("AudioDeviceStart", status)
        }
    }

    func stop() {
        cleanup()
    }

    private func cleanup() {
        if let ioProcID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            self.ioProcID = nil
        }
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        cleanupTap()
    }

    private func cleanupTap() {
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private func translatePIDToProcessObject(pid: pid_t) throws -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var processObject = AudioObjectID(kAudioObjectUnknown)
        var pidCopy = pid
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &pidCopy) { pidPtr in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                UInt32(MemoryLayout<pid_t>.size),
                pidPtr,
                &size,
                &processObject
            )
        }
        guard status == noErr else {
            throw TapError.osStatus("TranslatePIDToProcessObject", status)
        }
        return processObject
    }

    deinit {
        cleanup()
    }
}
