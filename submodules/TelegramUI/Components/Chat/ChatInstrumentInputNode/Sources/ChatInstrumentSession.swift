import Foundation
import QuartzCore
import SwiftSignalKit

/// One played note: its MIDI pitch, when it began (seconds into the melody) and how long it sounded.
public struct InstrumentNote: Equatable {
    public var pitch: Int
    public var start: Double
    public var duration: Double

    public init(pitch: Int, start: Double, duration: Double) {
        self.pitch = pitch
        self.start = start
        self.duration = duration
    }
}

/// The melody being played into the composer. It belongs to the chat, not to the instrument panel, so it survives the
/// panel going away while the composer still holds the instrument's emoji; it is cleared once the emoji goes.
///
/// It moves through four phases. `ready`: nothing played yet. `recording`: from the first press, the melody's clock
/// runs and counts down from `maxDuration`. `paused`: the clock stops and the instrument is locked; `resume` goes on
/// from the same point, so a pause leaves no gap. `finished`: the clock ran out, nothing more can be added.
///
/// Times are passed in (seconds on any monotonic clock, `CACurrentMediaTime()` in the app), so the rules can be tested
/// without a clock.
public final class ChatInstrumentSession {
    public static let maxDuration: Double = 60.0
    /// A tap shorter than this still sounds as a note.
    public static let minNoteDuration: Double = 0.05

    public enum Phase: Equatable {
        case ready
        case recording
        case paused
        case finished
    }

    public struct State: Equatable {
        public var phase: Phase
        public var notes: [InstrumentNote]
        /// Whole seconds left on the melody's clock, as the composer shows them.
        public var remainingSeconds: Int

        public init(phase: Phase, notes: [InstrumentNote], remainingSeconds: Int) {
            self.phase = phase
            self.notes = notes
            self.remainingSeconds = remainingSeconds
        }
    }

    public private(set) var phase: Phase = .ready
    public private(set) var notes: [InstrumentNote] = []
    /// The melody's time already recorded in earlier stretches (before the last pause).
    private var recordedOffset: Double = 0.0
    /// When the stretch being recorded began, on the caller's clock; nil while not recording.
    private var segmentStart: Double?
    private var activeNotes: [Int: Int] = [:]
    private var nextToken: Int = 0
    private var finishTimer: SwiftSignalKit.Timer?

    /// Whether the user put the instrument away for the keyboard while its emoji is still the composer's text. The
    /// keyboard then stays until the user brings the instrument back; it resets once the emoji goes.
    public var isDismissedToKeyboard: Bool = false

    private let statePromise = ValuePromise<State>(State(phase: .ready, notes: [], remainingSeconds: Int(ChatInstrumentSession.maxDuration)), ignoreRepeated: true)
    public var stateSignal: Signal<State, NoError> {
        return self.statePromise.get()
    }
    public var notesSignal: Signal<[InstrumentNote], NoError> {
        return self.statePromise.get() |> map { $0.notes } |> distinctUntilChanged
    }

    public init() {
    }

    deinit {
        self.finishTimer?.invalidate()
    }

    /// The guitar chord a finger holds on the chord capsule, or nil for the open strings. The capsule sets it, the
    /// fretboard reads it for every pluck; it is not part of the melody (the notes carry the pitches played).
    public var heldGuitarChord: GuitarChord? {
        didSet {
            if self.heldGuitarChord != oldValue {
                self.heldGuitarChordPromise.set(self.heldGuitarChord)
            }
        }
    }
    private let heldGuitarChordPromise = ValuePromise<GuitarChord?>(nil, ignoreRepeated: true)
    public var heldGuitarChordSignal: Signal<GuitarChord?, NoError> {
        return self.heldGuitarChordPromise.get()
    }

    /// Where the piano keyboard is: the index of its leftmost white key, counting from A0 (0) to F5 (30), the last
    /// position that still shows eight keys up to C6. C4, middle C, is 23. The keyboard sets it when a scroll comes
    /// to rest, the panel's arrows move it an octave (seven white keys); the last one is remembered.
    public static let pianoPositionRange: ClosedRange<Int> = 0 ... 30
    public static let pianoPositionsPerOctave = 7
    // Renamed when the keyboard came to start at A0, so a position counted from C0 is not read as one from A0.
    private static let pianoPositionDefaultsKey = "ChatInstrumentPianoPositionFromA0"

    /// A wide panel (a phone in landscape) shows twice the keys, `pianoWideExtraKeys` more on each side of the eight the
    /// position names, so the position stays the same keys' middle. Its reach is narrower by as much at both ends.
    public static let pianoWideExtraKeys = 4
    public var isPianoWide: Bool = false {
        didSet {
            if self.isPianoWide != oldValue {
                // Back inside the narrower reach.
                let position = self.pianoPosition
                self.pianoPosition = position
                self.isPianoWidePromise.set(self.isPianoWide)
            }
        }
    }
    private let isPianoWidePromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    public var isPianoWideSignal: Signal<Bool, NoError> {
        return self.isPianoWidePromise.get()
    }
    /// The positions the keyboard can rest at now.
    public var pianoEffectivePositionRange: ClosedRange<Int> {
        let range = ChatInstrumentSession.pianoPositionRange
        if self.isPianoWide {
            return (range.lowerBound + ChatInstrumentSession.pianoWideExtraKeys) ... (range.upperBound - ChatInstrumentSession.pianoWideExtraKeys)
        }
        return range
    }

    public var pianoPosition: Int = ChatInstrumentSession.loadPianoPosition() {
        didSet {
            let range = self.pianoEffectivePositionRange
            let clamped = min(max(self.pianoPosition, range.lowerBound), range.upperBound)
            if clamped != self.pianoPosition {
                // Assigning inside didSet does not run didSet again.
                self.pianoPosition = clamped
            }
            if self.pianoPosition != oldValue {
                UserDefaults.standard.set(self.pianoPosition, forKey: ChatInstrumentSession.pianoPositionDefaultsKey)
                self.pianoPositionPromise.set(self.pianoPosition)
            }
        }
    }
    private lazy var pianoPositionPromise = ValuePromise<Int>(self.pianoPosition, ignoreRepeated: true)
    public var pianoPositionSignal: Signal<Int, NoError> {
        return self.pianoPositionPromise.get()
    }

    private static func loadPianoPosition() -> Int {
        guard let value = UserDefaults.standard.object(forKey: ChatInstrumentSession.pianoPositionDefaultsKey) as? Int, ChatInstrumentSession.pianoPositionRange.contains(value) else {
            return 23
        }
        return value
    }

    /// Whether the piano keyboard scrolls under a finger. Locked (the default), a finger sliding across the keys plays
    /// them; unlocked, it keeps its key sounding and drags the keyboard instead.
    public var isPianoScrollUnlocked: Bool = false {
        didSet {
            if self.isPianoScrollUnlocked != oldValue {
                self.pianoScrollUnlockedPromise.set(self.isPianoScrollUnlocked)
            }
        }
    }
    private let pianoScrollUnlockedPromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    public var pianoScrollUnlockedSignal: Signal<Bool, NoError> {
        return self.pianoScrollUnlockedPromise.get()
    }

    /// Whether the instrument takes presses now.
    public var isPlayable: Bool {
        switch self.phase {
        case .ready, .recording:
            return true
        case .paused, .finished:
            return false
        }
    }

    /// The melody's clock at `timestamp`.
    public func melodyTime(at timestamp: Double) -> Double {
        var time = self.recordedOffset
        if let segmentStart = self.segmentStart {
            time += max(0.0, timestamp - segmentStart)
        }
        return min(time, ChatInstrumentSession.maxDuration)
    }

    public func remainingTime(at timestamp: Double) -> Double {
        return max(0.0, ChatInstrumentSession.maxDuration - self.melodyTime(at: timestamp))
    }

    /// Records a note beginning, returning the token to end it with, or nil when the instrument takes no presses.
    public func noteBegan(pitch: Int, timestamp: Double) -> Int? {
        switch self.phase {
        case .ready:
            self.phase = .recording
            self.segmentStart = timestamp
            self.startFinishTimer()
        case .recording:
            break
        case .paused, .finished:
            return nil
        }
        if self.remainingTime(at: timestamp) <= 0.0 {
            self.finish(at: timestamp)
            return nil
        }
        let token = self.nextToken
        self.nextToken += 1
        self.notes.append(InstrumentNote(pitch: pitch, start: self.melodyTime(at: timestamp), duration: 0.0))
        self.activeNotes[token] = self.notes.count - 1
        self.publish(at: timestamp)
        return token
    }

    /// Records the note's end. A note still held when the clock stops ends there.
    public func noteEnded(token: Int, timestamp: Double) {
        guard let index = self.activeNotes.removeValue(forKey: token), index < self.notes.count else {
            return
        }
        self.endNote(index: index, at: self.melodyTime(at: timestamp))
        self.publish(at: timestamp)
    }

    private func endNote(index: Int, at end: Double) {
        var note = self.notes[index]
        note.duration = max(ChatInstrumentSession.minNoteDuration, end - note.start)
        if note.start + note.duration > ChatInstrumentSession.maxDuration {
            note.duration = max(0.0, ChatInstrumentSession.maxDuration - note.start)
        }
        self.notes[index] = note
    }

    /// Stops the clock: held notes end now, nothing more records until `resume`.
    public func pause(at timestamp: Double) {
        guard case .recording = self.phase else {
            return
        }
        self.stopClock(at: timestamp)
        self.phase = .paused
        self.publish(at: timestamp)
    }

    /// Goes on recording from where the pause stopped the clock.
    public func resume(at timestamp: Double) {
        guard case .paused = self.phase, self.recordedOffset < ChatInstrumentSession.maxDuration else {
            return
        }
        self.phase = .recording
        self.segmentStart = timestamp
        self.startFinishTimer()
        self.publish(at: timestamp)
    }

    /// The clock ran out: the melody is complete.
    public func finish(at timestamp: Double) {
        switch self.phase {
        case .recording:
            self.stopClock(at: timestamp)
        case .paused:
            break
        case .ready, .finished:
            return
        }
        self.phase = .finished
        self.publish(at: timestamp)
    }

    private func stopClock(at timestamp: Double) {
        let time = self.melodyTime(at: timestamp)
        for (_, index) in self.activeNotes where index < self.notes.count {
            self.endNote(index: index, at: time)
        }
        self.activeNotes.removeAll()
        self.recordedOffset = time
        self.segmentStart = nil
        self.finishTimer?.invalidate()
        self.finishTimer = nil
    }

    private func startFinishTimer() {
        self.finishTimer?.invalidate()
        // Ticks the countdown the composer shows and ends the melody when the clock runs out.
        let timer = SwiftSignalKit.Timer(timeout: 0.1, repeat: true, completion: { [weak self] in
            guard let self else {
                return
            }
            let timestamp = CACurrentMediaTime()
            if self.remainingTime(at: timestamp) <= 0.0 {
                self.finish(at: timestamp)
            } else {
                self.publish(at: timestamp)
            }
        }, queue: Queue.mainQueue())
        self.finishTimer = timer
        timer.start()
    }

    private func publish(at timestamp: Double) {
        let remaining = Int(ceil(self.remainingTime(at: timestamp)))
        self.statePromise.set(State(phase: self.phase, notes: self.notes, remainingSeconds: remaining))
    }

    /// The melody's length: up to the end of its last note.
    public var duration: Double {
        var result: Double = 0.0
        for note in self.notes {
            result = max(result, note.start + note.duration)
        }
        return result
    }

    /// Forgets the melody and starts over from `ready`.
    public func clear() {
        self.finishTimer?.invalidate()
        self.finishTimer = nil
        self.notes = []
        self.recordedOffset = 0.0
        self.segmentStart = nil
        self.activeNotes = [:]
        self.phase = .ready
        self.statePromise.set(State(phase: .ready, notes: [], remainingSeconds: Int(ChatInstrumentSession.maxDuration)))
    }
}
