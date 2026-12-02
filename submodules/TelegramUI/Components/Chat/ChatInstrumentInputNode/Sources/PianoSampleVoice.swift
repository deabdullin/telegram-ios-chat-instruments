import Foundation
import AVFoundation
import os
import AppBundle

/// The recorded grand piano notes the piano plays, decoded once and kept for the app's lifetime.
///
/// The recordings are a Steinway & Sons model B played mezzo-forte, from the University of Iowa Electronic Music
/// Studios' Musical Instrument Samples (theremin.music.uiowa.edu/MISpiano.html), which "may be downloaded and used for
/// any projects, without restrictions". There is one every three semitones, B0 to B5 (`InstrumentPiano<midi>.m4a` in
/// TelegramUI's resources): mono, from just before the hammer strikes, 3.5 s with a fade, levelled on the note's start.
/// Every other key plays the nearest one shifted, by a semitone at most (A0 by two: the set has no A0).
public final class PianoSampleBank {
    public static let shared = PianoSampleBank()

    static let rootPitches: [Int] = Array(stride(from: 23, through: 83, by: 3))

    private let lock = NSLock()
    private var tables: [[Float]] = []
    private var tableRate: Double = 44100.0
    private var isLoading = false
    private var completions: [() -> Void] = []

    public var isLoaded: Bool {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return !self.tables.isEmpty
    }

    /// Decodes the notes in the background, if not yet done; `completion` runs on the main queue once they are in.
    public func preload(completion: (() -> Void)? = nil) {
        self.lock.lock()
        if !self.tables.isEmpty {
            self.lock.unlock()
            if let completion {
                DispatchQueue.main.async(execute: completion)
            }
            return
        }
        if let completion {
            self.completions.append(completion)
        }
        if self.isLoading {
            self.lock.unlock()
            return
        }
        self.isLoading = true
        self.lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async {
            self.loadNow()
        }
    }

    /// Decodes the notes on the calling thread unless they are in already (for rendering a melody off the main thread).
    public func loadSynchronously() {
        if !self.isLoaded {
            self.loadNow()
        }
    }

    private func loadNow() {
        var tables: [[Float]] = []
        var rate: Double = 44100.0
        for pitch in PianoSampleBank.rootPitches {
            guard let path = getAppBundle().path(forResource: "InstrumentPiano\(pitch)", ofType: "m4a"), let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)) else {
                tables = []
                break
            }
            let format = file.processingFormat
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)), (try? file.read(into: buffer)) != nil, let data = buffer.floatChannelData else {
                tables = []
                break
            }
            rate = format.sampleRate
            tables.append(Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))))
        }
        self.lock.lock()
        if self.tables.isEmpty && tables.count == PianoSampleBank.rootPitches.count {
            self.tables = tables
            self.tableRate = rate
        }
        self.isLoading = false
        let completions = self.completions
        self.completions.removeAll()
        self.lock.unlock()
        DispatchQueue.main.async {
            for completion in completions {
                completion()
            }
        }
    }

    /// The decoded notes and their sample rate, or nil while they are not in.
    func snapshot() -> (tables: [[Float]], rate: Double)? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if self.tables.isEmpty {
            return nil
        }
        return (self.tables, self.tableRate)
    }
}

/// The piano played from the recorded notes: each key plays the nearest recording, resampled to its pitch, ringing
/// out as the recording does while held and damped over about a second once let go (as with the sustain pedal lightly
/// down). Polyphonic, mono Float samples at any sample rate, the same for playing live and for rendering the melody that
/// is sent. `noteOn`/`noteOff` may be called from any thread; they queue events that the next `render` applies.
public final class PianoSampleVoice: InstrumentVoice {
    private struct Voice {
        var pitch: Int
        var table: Int
        var position: Double
        var increment: Double
        var gain: Float
        var time: Double
        var releaseTime: Double?
        /// How fast the note dies once let go: the damper's slow fade, or a quick one when the key is struck again.
        var releaseConstant: Double
    }

    private enum Event {
        case on(pitch: Int, velocity: Double)
        case off(pitch: Int)
        case allOff
    }

    public let sampleRate: Double
    private let tables: [[Float]]
    private let tableRate: Double
    private var voices: [Voice] = []
    private var lock = os_unfair_lock()
    private var pendingEvents: [Event] = []

    private static let maxVoices = 24
    /// The damper's fade constant: about a second to silence.
    private static let releaseConstant: Double = 0.25
    /// A key struck again cuts its previous note this fast, so the new strike does not click.
    private static let restrikeConstant: Double = 0.03
    private static let attackTime: Double = 0.002
    private static let masterGain: Float = 0.9

    init?(sampleRate: Double, bank: PianoSampleBank = .shared) {
        guard let snapshot = bank.snapshot() else {
            return nil
        }
        self.sampleRate = sampleRate
        self.tables = snapshot.tables
        self.tableRate = snapshot.rate
        self.voices.reserveCapacity(PianoSampleVoice.maxVoices + 4)
    }

    public var isSilent: Bool {
        return self.voices.isEmpty
    }

    public func noteOn(pitch: Int, velocity: Double) {
        self.enqueue(.on(pitch: pitch, velocity: velocity))
    }

    public func noteOff(pitch: Int) {
        self.enqueue(.off(pitch: pitch))
    }

    public func allNotesOff() {
        self.enqueue(.allOff)
    }

    private func enqueue(_ event: Event) {
        os_unfair_lock_lock(&self.lock)
        self.pendingEvents.append(event)
        os_unfair_lock_unlock(&self.lock)
    }

    /// The recording nearest to a pitch; on a tie, the one below (shifted up).
    private static func table(for pitch: Int) -> Int {
        var best = 0
        var bestDistance = Int.max
        for (index, root) in PianoSampleBank.rootPitches.enumerated() {
            let distance = abs(pitch - root)
            if distance < bestDistance || (distance == bestDistance && root < pitch) {
                best = index
                bestDistance = distance
            }
        }
        return best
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
                for i in 0 ..< self.voices.count where self.voices[i].pitch == pitch && (self.voices[i].releaseTime == nil || self.voices[i].releaseConstant > PianoSampleVoice.restrikeConstant) {
                    self.voices[i].releaseTime = self.voices[i].time
                    self.voices[i].releaseConstant = PianoSampleVoice.restrikeConstant
                }
                let table = PianoSampleVoice.table(for: pitch)
                let root = PianoSampleBank.rootPitches[table]
                let increment = pow(2.0, Double(pitch - root) / 12.0) * self.tableRate / self.sampleRate
                self.voices.append(Voice(pitch: pitch, table: table, position: 0.0, increment: increment, gain: Float(velocity), time: 0.0, releaseTime: nil, releaseConstant: PianoSampleVoice.releaseConstant))
                if self.voices.count > PianoSampleVoice.maxVoices {
                    self.voices.removeFirst(self.voices.count - PianoSampleVoice.maxVoices)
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

    public func render(into buffer: UnsafeMutablePointer<Float>, frameCount: Int) {
        self.applyPendingEvents()
        buffer.initialize(repeating: 0.0, count: frameCount)
        let timeStep = 1.0 / self.sampleRate

        var voiceIndex = 0
        while voiceIndex < self.voices.count {
            var voice = self.voices[voiceIndex]
            var finished = false
            self.tables[voice.table].withUnsafeBufferPointer { table in
                let count = table.count
                for i in 0 ..< frameCount {
                    let index = Int(voice.position)
                    if index + 1 >= count {
                        finished = true
                        break
                    }
                    var envelope: Double = 1.0
                    if voice.time < PianoSampleVoice.attackTime {
                        envelope = voice.time / PianoSampleVoice.attackTime
                    }
                    if let releaseTime = voice.releaseTime {
                        let sinceRelease = voice.time - releaseTime
                        envelope *= exp(-sinceRelease / voice.releaseConstant)
                        if envelope < 0.0005 {
                            finished = true
                            break
                        }
                    }
                    let fraction = Float(voice.position - Double(index))
                    let a = table[index]
                    let b = table[index + 1]
                    buffer[i] += (a + (b - a) * fraction) * voice.gain * Float(envelope)
                    voice.position += voice.increment
                    voice.time += timeStep
                }
            }
            if finished {
                self.voices.remove(at: voiceIndex)
            } else {
                self.voices[voiceIndex] = voice
                voiceIndex += 1
            }
        }

        // Several notes together can sum past full scale: a soft limiter rounds the peaks off instead of clipping.
        for i in 0 ..< frameCount {
            let x = max(-3.0, min(3.0, buffer[i] * PianoSampleVoice.masterGain))
            buffer[i] = x * (27.0 + x * x) / (27.0 + 9.0 * x * x)
        }
    }
}
