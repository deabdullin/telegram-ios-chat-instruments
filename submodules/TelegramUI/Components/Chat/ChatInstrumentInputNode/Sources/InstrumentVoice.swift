import Foundation
import ChatPresentationInterfaceState

/// An instrument's sound: polyphonic, mono Float samples at any sample rate. The same voice plays the instrument live
/// and renders the melody that is sent. `noteOn`/`noteOff` may be called from any thread; `render` applies them.
public protocol InstrumentVoice: AnyObject {
    var sampleRate: Double { get }
    var isSilent: Bool { get }

    func noteOn(pitch: Int, velocity: Double)
    func noteOff(pitch: Int)
    func allNotesOff()
    /// Renders `frameCount` mono samples into `buffer`, overwriting it.
    func render(into buffer: UnsafeMutablePointer<Float>, frameCount: Int)
}

public extension InstrumentVoice {
    func noteOn(pitch: Int) {
        self.noteOn(pitch: pitch, velocity: 0.85)
    }
}

public func makeInstrumentVoice(kind: ChatInstrumentKind, sampleRate: Double) -> InstrumentVoice {
    switch kind {
    case .piano:
        // The recorded grand piano; the synthesized one until its notes are decoded.
        return PianoSampleVoice(sampleRate: sampleRate) ?? InstrumentSynth(sampleRate: sampleRate)
    case .guitar:
        return GuitarSynth(sampleRate: sampleRate)
    case .drums:
        return DrumSynth(sampleRate: sampleRate)
    }
}

/// How long the melody keeps sounding after its last note ends: a piano note's release, a cymbal's ring.
public func instrumentReleaseTail(kind: ChatInstrumentKind) -> Double {
    switch kind {
    case .piano:
        return 1.2
    case .guitar:
        return 2.0
    case .drums:
        return 1.5
    }
}
