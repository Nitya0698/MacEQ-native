import Foundation

/// Simple lock-based stereo ring buffer (interleaved float32).
/// Lock contention is negligible at these block sizes; good enough and safe.
final class StereoRingBuffer {
    private var buffer: [Float]
    private var readIndex = 0
    private var writeIndex = 0
    private var available = 0
    private let capacity: Int
    private let lock = NSLock()

    /// capacity in frames (each frame = 2 floats, L R interleaved)
    init(capacityFrames: Int = 48000) {
        capacity = capacityFrames * 2
        buffer = [Float](repeating: 0, count: capacity)
    }

    /// Write interleaved stereo samples. Drops oldest data on overflow.
    func write(_ data: UnsafePointer<Float>, samples: Int) {
        lock.lock(); defer { lock.unlock() }
        for i in 0..<samples {
            buffer[writeIndex] = data[i]
            writeIndex = (writeIndex + 1) % capacity
            if available < capacity {
                available += 1
            } else {
                readIndex = (readIndex + 1) % capacity // overwrite oldest
            }
        }
    }

    /// Read into separate L/R channel buffers. Fills with silence on underrun.
    func read(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        lock.lock(); defer { lock.unlock() }
        for f in 0..<frames {
            if available >= 2 {
                left[f] = buffer[readIndex]
                readIndex = (readIndex + 1) % capacity
                right[f] = buffer[readIndex]
                readIndex = (readIndex + 1) % capacity
                available -= 2
            } else {
                left[f] = 0
                right[f] = 0
            }
        }
    }

    var availableFrames: Int {
        lock.lock(); defer { lock.unlock() }
        return available / 2
    }
}
