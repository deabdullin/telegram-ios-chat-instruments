import Foundation
import os

/// A small synthesized drum kit. Each hit is a one-shot that rings out on its own; releasing the pad does not stop
/// it. Pitches are General MIDI drum numbers (`DrumSynth.Drum`); an unknown pitch plays nothing.
///
/// Like the piano synth, it plays the pads live and renders the melody that is sent, so both sound the same; its
/// noise is a seeded generator, so a render is the same every time.
public final class DrumSynth: InstrumentVoice {
    public enum Drum: Int, CaseIterable {
        case kick = 36
        case snare = 38
        case hiHat = 42
        case lowTom = 45
        case highTom = 48
        case crash = 49
        case ride = 51
        case crash2 = 57

        /// How long the hit sounds at most.
        var duration: Double {
            switch self {
            case .kick:
                return 0.7
            case .snare:
                return 0.45
            case .hiHat:
                return 0.18
            case .lowTom, .highTom:
                return 0.7
            case .crash, .crash2:
                return 2.6
            case .ride:
                return 2.2
            }
        }
    }

    private struct Voice {
        var drum: Drum
        var time: Double
        var gain: Double
        var phases: [Double]
        var highpassPrevious: Double
    }

    private enum Event {
        case on(pitch: Int, velocity: Double)
        case allOff
    }

    public let sampleRate: Double
    private let masterGain: Double = 0.42
    private var voices: [Voice] = []
    private var lock = os_unfair_lock()
    private var pendingEvents: [Event] = []
    private var noiseState: UInt32 = 0x9E3779B9

    /// Inharmonic partials of the metal cymbals, Hz.
    private static let crashPartials: [Double] = [411.0, 587.0, 846.0, 1243.0, 1597.0, 2207.0]
    private static let crash2Partials: [Double] = [353.0, 521.0, 777.0, 1131.0, 1489.0, 1985.0]
    private static let ridePartials: [Double] = [523.0, 741.0, 1053.0, 1471.0]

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
        // Drums ring out: the hit's own envelope ends it.
    }

    public func allNotesOff() {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(.allOff)
        os_unfair_lock_unlock(&self.lock)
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
                guard let drum = Drum(rawValue: pitch) else {
                    continue
                }
                // A hi-hat struck again chokes the one still ringing, as a real one does.
                if drum == .hiHat {
                    self.voices.removeAll(where: { $0.drum == .hiHat })
                }
                let partialCount: Int
                switch drum {
                case .crash:
                    partialCount = DrumSynth.crashPartials.count
                case .crash2:
                    partialCount = DrumSynth.crash2Partials.count
                case .ride:
                    partialCount = DrumSynth.ridePartials.count
                default:
                    partialCount = 2
                }
                self.voices.append(Voice(drum: drum, time: 0.0, gain: velocity, phases: [Double](repeating: 0.0, count: partialCount), highpassPrevious: 0.0))
                if self.voices.count > 24 {
                    self.voices.removeFirst(self.voices.count - 24)
                }
            case .allOff:
                self.voices.removeAll()
            }
        }
    }

    private func nextNoise() -> Double {
        // xorshift32: fast, and the same sequence on every render.
        var x = self.noiseState
        x ^= x << 13
        x ^= x >> 17
        x ^= x << 5
        self.noiseState = x
        return Double(x) / Double(UInt32.max) * 2.0 - 1.0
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
        let twoPi = 2.0 * Double.pi
        var voiceIndex = 0
        while voiceIndex < self.voices.count {
            var voice = self.voices[voiceIndex]
            let duration = voice.drum.duration
            var finished = false
            for i in 0 ..< frameCount {
                let t = voice.time
                if t >= duration {
                    finished = true
                    break
                }
                var sample: Double = 0.0
                switch voice.drum {
                case .kick:
                    // A sine falling from about 150 Hz to 50 Hz, with a short click at the strike.
                    let frequency = 50.0 + 100.0 * exp(-t * 30.0)
                    voice.phases[0] += frequency * timeStep
                    sample = sin(twoPi * voice.phases[0]) * exp(-t * 5.5)
                    if t < 0.004 {
                        sample += self.nextNoise() * 0.5 * (1.0 - t / 0.004)
                    }
                case .snare:
                    // A drum tone under a burst of bright noise (the snares).
                    voice.phases[0] += 185.0 * timeStep
                    let tone = sin(twoPi * voice.phases[0]) * exp(-t * 22.0) * 0.55
                    let noise = self.nextNoise()
                    let bright = noise - voice.highpassPrevious * 0.6
                    voice.highpassPrevious = noise
                    sample = tone + bright * exp(-t * 11.0) * 0.6
                case .lowTom, .highTom:
                    // A sine that settles from a little above its pitch.
                    let base = voice.drum == .lowTom ? 105.0 : 160.0
                    let frequency = base * (1.0 + 0.45 * exp(-t * 18.0))
                    voice.phases[0] += frequency * timeStep
                    sample = sin(twoPi * voice.phases[0]) * exp(-t * 6.5)
                    if t < 0.003 {
                        sample += self.nextNoise() * 0.3
                    }
                case .hiHat:
                    // High noise only, very short.
                    let noise = self.nextNoise()
                    let bright = noise - voice.highpassPrevious
                    voice.highpassPrevious = noise
                    sample = bright * exp(-t * 38.0) * 0.5
                case .crash, .crash2, .ride:
                    let partials: [Double]
                    let metalDecay: Double
                    let noiseDecay: Double
                    let noiseLevel: Double
                    switch voice.drum {
                    case .crash:
                        partials = DrumSynth.crashPartials
                        metalDecay = 1.6
                        noiseDecay = 2.4
                        noiseLevel = 0.55
                    case .crash2:
                        partials = DrumSynth.crash2Partials
                        metalDecay = 1.3
                        noiseDecay = 2.0
                        noiseLevel = 0.6
                    default:
                        partials = DrumSynth.ridePartials
                        metalDecay = 1.4
                        noiseDecay = 6.0
                        noiseLevel = 0.25
                    }
                    var metal: Double = 0.0
                    for p in 0 ..< partials.count {
                        voice.phases[p] += partials[p] * timeStep
                        if voice.phases[p] >= 1.0 {
                            voice.phases[p] -= 1.0
                        }
                        // A square-ish wave is richer than a sine, closer to struck metal.
                        let s = sin(twoPi * voice.phases[p])
                        metal += (s > 0.0 ? 1.0 : -1.0) * 0.35 + s * 0.65
                    }
                    metal /= Double(partials.count)
                    let noise = self.nextNoise()
                    let bright = noise - voice.highpassPrevious
                    voice.highpassPrevious = noise
                    var attack = 1.0
                    if t < 0.002 {
                        attack = t / 0.002
                    }
                    sample = (metal * exp(-t * metalDecay) * 0.7 + bright * exp(-t * noiseDecay) * noiseLevel) * attack
                }
                // Every hit fades out over its last 50 ms, so the cut at its duration is silent.
                let fade = min(1.0, (duration - t) / 0.05)
                buffer[i] += Float(sample * voice.gain * self.masterGain * fade)
                voice.time += timeStep
            }
            if finished {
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
