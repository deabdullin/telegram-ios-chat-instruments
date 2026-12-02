import Foundation
import AVFoundation
import SwiftSignalKit
import TelegramAudio
import ChatPresentationInterfaceState

/// Plays an instrument live through Telegram's audio session.
///
/// The session is taken when the panel appears (`activate`) rather than on the first key, since activation is
/// asynchronous and a key pressed before it would be silent. Keys pressed before the engine runs are not queued: a late
/// note sounds worse than a missing one.
public final class InstrumentAudioPlayer {
    private let audioSession: ManagedAudioSession
    private let kind: ChatInstrumentKind
    private var sessionDisposable: Disposable?
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var synth: InstrumentVoice?

    public init(audioSession: ManagedAudioSession, kind: ChatInstrumentKind) {
        self.audioSession = audioSession
        self.kind = kind
    }

    deinit {
        self.sessionDisposable?.dispose()
        self.stopEngine()
    }

    public func activate() {
        if self.sessionDisposable != nil {
            return
        }
        if self.kind == .piano && !PianoSampleBank.shared.isLoaded {
            // The engine may start before the recorded notes are in: it plays the synthesized piano meanwhile and
            // switches over once they are.
            PianoSampleBank.shared.preload(completion: { [weak self] in
                guard let self, self.engine != nil, !(self.synth is PianoSampleVoice) else {
                    return
                }
                self.stopEngine()
                self.startEngine()
            })
        }
        self.sessionDisposable = self.audioSession.push(audioSessionType: .play(mixWithOthers: true), activate: { [weak self] _ in
            Queue.mainQueue().async {
                self?.startEngine()
            }
        }, deactivate: { [weak self] _ in
            return Signal { subscriber in
                Queue.mainQueue().async {
                    self?.stopEngine()
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
        })
    }

    public func deactivate() {
        self.sessionDisposable?.dispose()
        self.sessionDisposable = nil
        self.stopEngine()
    }

    public func noteOn(pitch: Int) {
        self.synth?.noteOn(pitch: pitch)
    }

    public func noteOff(pitch: Int) {
        self.synth?.noteOff(pitch: pitch)
    }

    private func startEngine() {
        if self.engine != nil || self.sessionDisposable == nil {
            return
        }
        let engine = AVAudioEngine()
        let outputFormat = engine.outputNode.inputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0.0 ? outputFormat.sampleRate : 48000.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return
        }
        let synth = makeInstrumentVoice(kind: self.kind, sampleRate: sampleRate)
        let sourceNode = AVAudioSourceNode(format: format, renderBlock: { _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let first = buffers.first, let data = first.mData else {
                return noErr
            }
            let samples = data.assumingMemoryBound(to: Float.self)
            synth.render(into: samples, frameCount: Int(frameCount))
            for index in 1 ..< max(1, buffers.count) {
                if let other = buffers[index].mData {
                    memcpy(other, data, Int(first.mDataByteSize))
                }
            }
            return noErr
        })
        engine.attach(sourceNode)
        engine.connect(sourceNode, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return
        }
        self.engine = engine
        self.sourceNode = sourceNode
        self.synth = synth
    }

    private func stopEngine() {
        self.synth?.allNotesOff()
        self.engine?.stop()
        self.engine = nil
        self.sourceNode = nil
        self.synth = nil
    }
}
