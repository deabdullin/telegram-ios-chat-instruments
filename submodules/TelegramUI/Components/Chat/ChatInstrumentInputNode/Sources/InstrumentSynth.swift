import Foundation
import os

/// A small piano voice, polyphonic, rendering mono Float samples at any sample rate.
///
/// The same synth plays the keys live (on the audio thread, at the output's rate) and renders the melody that is sent
/// (offline, at the voice encoder's 16 kHz), so the message sounds as it did while playing.
///
/// Each voice reads two single-cycle wavetables, a bright one (eight partials) and a mellow one (two), and moves from
/// bright to mellow as the note decays, the way a struck string loses its upper partials first. `noteOn`/`noteOff` may be
/// called from any thread; they queue events that the next `render` applies.
public final class InstrumentSynth: InstrumentVoice {
    private struct Voice {
        var pitch: Int
        var phaseIncrement: Double
        var phase: Double
        var time: Double
        var releaseTime: Double?
        var gain: Double
        var decay: Double
    }

    private enum Event {
        case on(pitch: Int, velocity: Double)
        case off(pitch: Int)
        case allOff
    }

    private static let tableSize = 2048
    private static let brightTable: [Float] = InstrumentSynth.makeTable(partials: [1.0, 0.55, 0.32, 0.2, 0.12, 0.08, 0.05, 0.03])
    private static let mellowTable: [Float] = InstrumentSynth.makeTable(partials: [1.0, 0.25])

    private static func makeTable(partials: [Double]) -> [Float] {
        var table = [Float](repeating: 0.0, count: InstrumentSynth.tableSize)
        var peak: Float = 0.0
        for i in 0 ..< InstrumentSynth.tableSize {
            let x = Double(i) / Double(InstrumentSynth.tableSize) * 2.0 * Double.pi
            var value: Double = 0.0
            for (index, amplitude) in partials.enumerated() {
                value += amplitude * sin(x * Double(index + 1))
            }
            table[i] = Float(value)
            peak = max(peak, abs(Float(value)))
        }
        if peak > 0.0 {
            for i in 0 ..< table.count {
                table[i] /= peak
            }
        }
        return table
    }

    public static func frequency(pitch: Int) -> Double {
        return 440.0 * pow(2.0, Double(pitch - 69) / 12.0)
    }

    public let sampleRate: Double
    private let attackTime: Double = 0.004
    /// How long a let-go note takes to die away: about a second, as with the sustain pedal lightly down, rather than
    /// the damper stopping it at once. The voice is dropped after twice this.
    private let releaseDuration: Double = 1.0
    private let masterGain: Double = 0.28

    private var voices: [Voice] = []
    private var lock = os_unfair_lock()
    private var pendingEvents: [Event] = []

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    public func noteOn(pitch: Int, velocity: Double) {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(.on(pitch: pitch, velocity: velocity))
        os_unfair_lock_unlock(&self.lock)
    }

    public func noteOff(pitch: Int) {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(.off(pitch: pitch))
        os_unfair_lock_unlock(&self.lock)
    }

    public func allNotesOff() {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(.allOff)
        os_unfair_lock_unlock(&self.lock)
    }

    /// Whether any voice still sounds (a released note rings out for its release).
    public var isSilent: Bool {
        return self.voices.isEmpty
    }

    private func applyPendingEvents() {
        // The audio thread never waits: if the main thread holds the lock, the events go with the next buffer.
        guard os_unfair_lock_trylock(&self.lock) else {
            return
        }
        let events = self.pendingEvents
        self.pendingEvents.removeAll(keepingCapacity: true)
        os_unfair_lock_unlock(&self.lock)

        for event in events {
            switch event {
            case let .on(pitch, velocity):
                // A key struck again restarts its string rather than stacking a second voice on it.
                self.voices.removeAll(where: { $0.pitch == pitch })
                let frequency = InstrumentSynth.frequency(pitch: pitch)
                // Lower strings ring longer.
                let decay = max(0.9, min(4.5, 3.3 - Double(pitch - 60) * 0.09))
                self.voices.append(Voice(pitch: pitch, phaseIncrement: frequency / self.sampleRate, phase: 0.0, time: 0.0, releaseTime: nil, gain: velocity, decay: decay))
                if self.voices.count > 16 {
                    self.voices.removeFirst(self.voices.count - 16)
                }
            case let .off(pitch):
                for i in 0 ..< self.voices.count where self.voices[i].pitch == pitch && self.voices[i].releaseTime == nil {
                    self.voices[i].releaseTime = self.voices[i].time
                }
            case .allOff:
                for i in 0 ..< self.voices.count where self.voices[i].releaseTime == nil {
                    self.voices[i].releaseTime = self.voices[i].time
                }
            }
        }
    }

    /// Renders `frameCount` mono samples into `buffer`, overwriting it.
    public func render(into buffer: UnsafeMutablePointer<Float>, frameCount: Int) {
        self.applyPendingEvents()

        for i in 0 ..< frameCount {
            buffer[i] = 0.0
        }
        if self.voices.isEmpty {
            return
        }

        let timeStep = 1.0 / self.sampleRate
        let tableSize = InstrumentSynth.tableSize
        let tableSizeDouble = Double(tableSize)
        InstrumentSynth.brightTable.withUnsafeBufferPointer { bright in
            InstrumentSynth.mellowTable.withUnsafeBufferPointer { mellow in
                var voiceIndex = 0
                while voiceIndex < self.voices.count {
                    var voice = self.voices[voiceIndex]
                    var finished = false
                    for i in 0 ..< frameCount {
                        var envelope = exp(-voice.time / voice.decay)
                        if voice.time < self.attackTime {
                            envelope *= voice.time / self.attackTime
                        }
                        if let releaseTime = voice.releaseTime {
                            let sinceRelease = voice.time - releaseTime
                            envelope *= exp(-sinceRelease / (self.releaseDuration * 0.25))
                            if sinceRelease > self.releaseDuration * 2.0 {
                                finished = true
                                break
                            }
                        }
                        if envelope < 0.00005 && voice.time > self.attackTime {
                            finished = true
                            break
                        }
                        let brightness = exp(-voice.time * 2.5)

                        let position = voice.phase * tableSizeDouble
                        let index0 = Int(position)
                        let fraction = Float(position - Double(index0))
                        let i0 = index0 & (tableSize - 1)
                        let i1 = (i0 + 1) & (tableSize - 1)
                        let brightSample = bright[i0] + (bright[i1] - bright[i0]) * fraction
                        let mellowSample = mellow[i0] + (mellow[i1] - mellow[i0]) * fraction
                        let sample = Double(brightSample) * brightness + Double(mellowSample) * (1.0 - brightness)

                        buffer[i] += Float(sample * envelope * voice.gain * self.masterGain)

                        voice.phase += voice.phaseIncrement
                        if voice.phase >= 1.0 {
                            voice.phase -= 1.0
                        }
                        voice.time += timeStep
                    }
                    if finished {
                        self.voices.remove(at: voiceIndex)
                    } else {
                        self.voices[voiceIndex] = voice
                        voiceIndex += 1
                    }
                }
            }
        }

        // A soft limit keeps chords from clipping.
        for i in 0 ..< frameCount {
            let value = buffer[i]
            if value > 1.0 || value < -1.0 {
                buffer[i] = tanh(value)
            }
        }
    }
}
