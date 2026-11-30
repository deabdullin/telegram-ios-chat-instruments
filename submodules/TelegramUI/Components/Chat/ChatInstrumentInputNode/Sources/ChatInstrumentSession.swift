import Foundation
import SwiftSignalKit

/// One played note: its MIDI pitch, when it began (seconds from the melody's first press) and how long it sounded.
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
/// Times are passed in (seconds on any monotonic clock, `CACurrentMediaTime()` in the app), so the recording rules can
/// be tested without a clock: it begins at the first press, keeps pauses, and ends at `maxDuration`.
public final class ChatInstrumentSession {
    public static let maxDuration: Double = 60.0
    /// A tap shorter than this still sounds as a note.
    public static let minNoteDuration: Double = 0.05

    public private(set) var notes: [InstrumentNote] = []
    private var startTimestamp: Double?
    private var activeNotes: [Int: Int] = [:]
    private var nextToken: Int = 0

    private let notesPromise = ValuePromise<[InstrumentNote]>([], ignoreRepeated: true)
    public var notesSignal: Signal<[InstrumentNote], NoError> {
        return self.notesPromise.get()
    }

    public init() {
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

    /// Whether the melody has used up its time: no more notes can begin.
    public func isFull(at timestamp: Double) -> Bool {
        guard let startTimestamp = self.startTimestamp else {
            return false
        }
        return timestamp - startTimestamp >= ChatInstrumentSession.maxDuration
    }

    /// Records a note beginning, returning the token to end it with, or nil once the melody is full.
    public func noteBegan(pitch: Int, timestamp: Double) -> Int? {
        if self.isFull(at: timestamp) {
            return nil
        }
        let startTimestamp: Double
        if let current = self.startTimestamp {
            startTimestamp = current
        } else {
            startTimestamp = timestamp
            self.startTimestamp = timestamp
        }
        let token = self.nextToken
        self.nextToken += 1
        self.notes.append(InstrumentNote(pitch: pitch, start: max(0.0, timestamp - startTimestamp), duration: 0.0))
        self.activeNotes[token] = self.notes.count - 1
        self.notesPromise.set(self.notes)
        return token
    }

    /// Records the note's end. A note still held when the melody fills up ends at its limit.
    public func noteEnded(token: Int, timestamp: Double) {
        guard let index = self.activeNotes.removeValue(forKey: token), let startTimestamp = self.startTimestamp, index < self.notes.count else {
            return
        }
        let end = min(timestamp - startTimestamp, ChatInstrumentSession.maxDuration)
        var note = self.notes[index]
        note.duration = max(ChatInstrumentSession.minNoteDuration, end - note.start)
        if note.start + note.duration > ChatInstrumentSession.maxDuration {
            note.duration = max(0.0, ChatInstrumentSession.maxDuration - note.start)
        }
        self.notes[index] = note
        self.notesPromise.set(self.notes)
    }

    /// The melody's length: up to the end of its last note.
    public var duration: Double {
        var result: Double = 0.0
        for note in self.notes {
            result = max(result, note.start + note.duration)
        }
        return result
    }

    public func clear() {
        if self.notes.isEmpty && self.startTimestamp == nil && self.activeNotes.isEmpty {
            return
        }
        self.notes = []
        self.startTimestamp = nil
        self.activeNotes = [:]
        self.notesPromise.set(self.notes)
    }
}
