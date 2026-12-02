import Foundation
import AVFoundation
import SwiftSignalKit
import TelegramAudio
import ChatPresentationInterfaceState

/// Plays the recorded melody back in the composer before it is sent: rendered with the instrument's own voice (as the
/// message will sound), through Telegram's audio session. It can pause and go on, and reports where it is, so the note
/// strip can show the part already heard.
public final class InstrumentPreviewPlayer {
    public struct State: Equatable {
        public var isPlaying: Bool
        /// Seconds into the melody, or nil when it is not started (or played to its end).
        public var position: Double?

        public init(isPlaying: Bool, position: Double?) {
            self.isPlaying = isPlaying
            self.position = position
        }
    }

    private let audioSession: ManagedAudioSession
    private var sessionDisposable: Disposable?
    private var renderDisposable: Disposable?
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var buffer: AVAudioPCMBuffer?
    private var sampleRate: Double = 48000.0
    /// Where in the melody the scheduled buffer starts (a resumed play is scheduled from the paused point).
    private var scheduledOffset: Double = 0.0
    private var pausedPosition: Double?
    private var playToken = 0
    private var progressTimer: SwiftSignalKit.Timer?

    private let statePromise = ValuePromise<State>(State(isPlaying: false, position: nil), ignoreRepeated: true)
    public var stateSignal: Signal<State, NoError> {
        return self.statePromise.get()
    }

    public init(audioSession: ManagedAudioSession) {
        self.audioSession = audioSession
    }

    deinit {
        self.stop()
    }

    public var isPlaying: Bool {
        return self.playerNode?.isPlaying ?? false
    }

    /// Plays from the start, or goes on from a pause, or pauses when playing.
    public func toggle(notes: [InstrumentNote], kind: ChatInstrumentKind) {
        if self.isPlaying {
            self.pause()
        } else if let pausedPosition = self.pausedPosition, self.buffer != nil {
            self.play(from: pausedPosition)
        } else {
            self.start(notes: notes, kind: kind)
        }
    }

    /// Stops and forgets the rendered melody (it changed, or the composer moved on).
    public func stop() {
        self.playToken += 1
        self.renderDisposable?.dispose()
        self.renderDisposable = nil
        self.progressTimer?.invalidate()
        self.progressTimer = nil
        self.playerNode?.stop()
        self.engine?.stop()
        self.engine = nil
        self.playerNode = nil
        self.buffer = nil
        self.pausedPosition = nil
        self.sessionDisposable?.dispose()
        self.sessionDisposable = nil
        self.statePromise.set(State(isPlaying: false, position: nil))
    }

    private func start(notes: [InstrumentNote], kind: ChatInstrumentKind) {
        if notes.isEmpty {
            return
        }
        self.stop()
        let token = self.playToken
        self.statePromise.set(State(isPlaying: true, position: 0.0))
        self.sessionDisposable = self.audioSession.push(audioSessionType: .play(mixWithOthers: true), activate: { [weak self] _ in
            Queue.mainQueue().async {
                guard let self, self.playToken == token else {
                    return
                }
                self.prepareEngine(notes: notes, kind: kind, token: token)
            }
        }, deactivate: { [weak self] _ in
            return Signal { subscriber in
                Queue.mainQueue().async {
                    self?.stop()
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
        })
    }

    private func prepareEngine(notes: [InstrumentNote], kind: ChatInstrumentKind, token: Int) {
        let engine = AVAudioEngine()
        let outputFormat = engine.outputNode.inputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0.0 ? outputFormat.sampleRate : 48000.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return
        }
        let render: Signal<[Int16], NoError> = Signal { subscriber in
            subscriber.putNext(InstrumentMelodyRenderer.renderPCM(notes: notes, kind: kind, sampleRate: sampleRate))
            subscriber.putCompletion()
            return EmptyDisposable
        } |> runOn(Queue.concurrentDefaultQueue())
        self.renderDisposable = (render |> deliverOnMainQueue).startStrict(next: { [weak self] samples in
            guard let self, self.playToken == token, !samples.isEmpty else {
                return
            }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0] else {
                return
            }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            for i in 0 ..< samples.count {
                channel[i] = Float(samples[i]) / 32767.0
            }
            let playerNode = AVAudioPlayerNode()
            engine.attach(playerNode)
            engine.connect(playerNode, to: engine.mainMixerNode, format: format)
            engine.prepare()
            do {
                try engine.start()
            } catch {
                self.stop()
                return
            }
            self.engine = engine
            self.playerNode = playerNode
            self.buffer = buffer
            self.sampleRate = sampleRate
            self.play(from: 0.0)
        })
    }

    private func play(from position: Double) {
        guard let playerNode = self.playerNode, let buffer = self.buffer else {
            return
        }
        self.playToken += 1
        let token = self.playToken
        playerNode.stop()
        let startFrame = AVAudioFramePosition(position * self.sampleRate)
        let totalFrames = AVAudioFramePosition(buffer.frameLength)
        guard startFrame < totalFrames else {
            self.finishPlayback()
            return
        }
        let segment: AVAudioPCMBuffer
        if startFrame > 0, let slice = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(totalFrames - startFrame)), let source = buffer.floatChannelData?[0], let target = slice.floatChannelData?[0] {
            slice.frameLength = AVAudioFrameCount(totalFrames - startFrame)
            memcpy(target, source.advanced(by: Int(startFrame)), Int(slice.frameLength) * MemoryLayout<Float>.size)
            segment = slice
        } else {
            segment = buffer
        }
        self.scheduledOffset = position
        self.pausedPosition = nil
        playerNode.scheduleBuffer(segment, completionCallbackType: .dataPlayedBack, completionHandler: { [weak self] _ in
            Queue.mainQueue().async {
                guard let self, self.playToken == token else {
                    return
                }
                self.finishPlayback()
            }
        })
        playerNode.play()
        self.startProgressTimer()
        self.statePromise.set(State(isPlaying: true, position: position))
    }

    private func pause() {
        let position = self.currentPosition() ?? 0.0
        self.playToken += 1
        self.playerNode?.stop()
        self.progressTimer?.invalidate()
        self.progressTimer = nil
        self.pausedPosition = position
        self.statePromise.set(State(isPlaying: false, position: position))
    }

    private func finishPlayback() {
        self.progressTimer?.invalidate()
        self.progressTimer = nil
        self.pausedPosition = nil
        // Played to the end: back to the start, the rendered melody kept for the next play.
        self.statePromise.set(State(isPlaying: false, position: nil))
        self.playerNode?.stop()
    }

    private func currentPosition() -> Double? {
        guard let playerNode = self.playerNode, let nodeTime = playerNode.lastRenderTime, let playerTime = playerNode.playerTime(forNodeTime: nodeTime) else {
            return self.pausedPosition
        }
        return self.scheduledOffset + Double(playerTime.sampleTime) / playerTime.sampleRate
    }

    private func startProgressTimer() {
        self.progressTimer?.invalidate()
        let timer = SwiftSignalKit.Timer(timeout: 1.0 / 30.0, repeat: true, completion: { [weak self] in
            guard let self, self.isPlaying, let position = self.currentPosition() else {
                return
            }
            self.statePromise.set(State(isPlaying: true, position: max(0.0, position)))
        }, queue: Queue.mainQueue())
        self.progressTimer = timer
        timer.start()
    }
}
