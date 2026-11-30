import Foundation
import os

/// A plucked steel string (Karplus–Strong): each note is a delay line one period long, filled with a burst of noise and
/// fed back through a two-tap average, which rings at the line's pitch and loses its upper partials first, as a
/// plucked string does. Polyphonic, mono Float samples at any rate. A plucked string rings out; releasing it does not
/// stop it. Noise is seeded, so a sent melody renders as it played.
public final class GuitarSynth: InstrumentVoice {
    private struct Voice {
        var pitch: Int
        var buffer: [Float]
        var position: Int
        var feedback: Float
        /// First-order allpass that adds the period's fractional sample, so high strings are in tune.
        var allpassCoefficient: Float
        var allpassInput: Float
        var allpassOutput: Float
        var time: Double
        var gain: Float
    }

    private enum Event {
        case on(pitch: Int, velocity: Double)
        case allOff
    }

    public let sampleRate: Double
    private let masterGain: Float = 0.34
    private let maxDuration: Double = 4.5
    private var voices: [Voice] = []
    private var lock = os_unfair_lock()
    private var pendingEvents: [Event] = []
    private var noiseState: UInt32 = 0x2545F491

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    public var isSilent: Bool {
        return self.voices.isEmpty
    }

    public func noteOn(pitch: Int, velocity: Double) {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(.on(pitch: pitch, velocity: velocity))
        os_unfair_lock_unlock(&self.lock)
    }

    public func noteOff(pitch: Int) {
        // A plucked string rings out on its own.
    }

    public func allNotesOff() {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(.allOff)
        os_unfair_lock_unlock(&self.lock)
    }

    private func nextNoise() -> Float {
        var x = self.noiseState
        x ^= x << 13
        x ^= x >> 17
        x ^= x << 5
        self.noiseState = x
        return Float(Double(x) / Double(UInt32.max) * 2.0 - 1.0)
    }

    private func applyPendingEvents() {
        guard os_unfair_lock_trylock(&self.lock) else {
            return
        }
        let events = self.pendingEvents
        self.pendingEvents.removeAll(keepingCapacity: true)
        os_unfair_lock_unlock(&self.lock)

        for event in events {
            switch event {
            case let .on(pitch, velocity):
                let frequency = 440.0 * pow(2.0, Double(pitch - 69) / 12.0)
                // The loop's delay is the line, less half a sample (the two-tap average reads the next, newer sample),
                // plus the allpass's fraction.
                let period = self.sampleRate / frequency + 0.5
                var length = Int(period.rounded(.down))
                var fraction = period - Double(length)
                // Keep the allpass's delay in 0.1...1.1, where its phase is near linear.
                if fraction < 0.1 {
                    length -= 1
                    fraction += 1.0
                }
                length = max(2, length)
                let allpassCoefficient = Float((1.0 - fraction) / (1.0 + fraction))
                // A softer pick for the noise burst: one pass of a lowpass takes the hiss off.
                var buffer = [Float](repeating: 0.0, count: length)
                var previous: Float = 0.0
                for i in 0 ..< length {
                    let noise = self.nextNoise()
                    previous = previous * 0.45 + noise * 0.55
                    buffer[i] = previous
                }
                // Lower strings ring longer: about 3.5 s at E2, 1.6 s at the top of the neck.
                let t60 = max(1.6, min(3.5, 3.5 - Double(pitch - 40) * 0.06))
                let feedback = Float(pow(0.001, 1.0 / (t60 * frequency)))
                // A string plucked again restarts rather than doubling.
                self.voices.removeAll(where: { $0.pitch == pitch })
                self.voices.append(Voice(pitch: pitch, buffer: buffer, position: 0, feedback: feedback, allpassCoefficient: allpassCoefficient, allpassInput: 0.0, allpassOutput: 0.0, time: 0.0, gain: Float(velocity)))
                if self.voices.count > 12 {
                    self.voices.removeFirst(self.voices.count - 12)
                }
            case .allOff:
                self.voices.removeAll()
            }
        }
    }

    public func render(into buffer: UnsafeMutablePointer<Float>, frameCount: Int) {
        self.applyPendingEvents()

        for i in 0 ..< frameCount {
            buffer[i] = 0.0
        }
        if self.voices.isEmpty {
            return
        }

        let timeStep = 1.0 / self.sampleRate
        var voiceIndex = 0
        while voiceIndex < self.voices.count {
            var voice = self.voices[voiceIndex]
            let length = voice.buffer.count
            var peak: Float = 0.0
            voice.buffer.withUnsafeMutableBufferPointer { line in
                for i in 0 ..< frameCount {
                    let current = line[voice.position]
                    let nextPosition = voice.position + 1 == length ? 0 : voice.position + 1
                    let averaged = (current + line[nextPosition]) * 0.5 * voice.feedback
                    let tuned = voice.allpassCoefficient * averaged + voice.allpassInput - voice.allpassCoefficient * voice.allpassOutput
                    voice.allpassInput = averaged
                    voice.allpassOutput = tuned
                    line[voice.position] = tuned
                    voice.position = nextPosition
                    var fade: Float = 1.0
                    let remaining = self.maxDuration - voice.time
                    if remaining < 0.05 {
                        fade = Float(max(0.0, remaining / 0.05))
                    }
                    buffer[i] += current * voice.gain * self.masterGain * fade
                    peak = max(peak, abs(current))
                    voice.time += timeStep
                }
            }
            if voice.time >= self.maxDuration || peak < 0.0002 {
                self.voices.remove(at: voiceIndex)
            } else {
                self.voices[voiceIndex] = voice
                voiceIndex += 1
            }
        }

        for i in 0 ..< frameCount {
            let value = buffer[i]
            if value > 1.0 || value < -1.0 {
                buffer[i] = tanh(value)
            }
        }
    }
}
