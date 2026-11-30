import Foundation
import UIKit
import QuartzCore
import Display
import AsyncDisplayKit
import AccountContext
import ChatPresentationInterfaceState
import ChatInputNode

/// The instrument panel shown in the keyboard's place while the composer holds an instrument's emoji
/// (`ChatInputMode.instrument`). It plays what is pressed and records it into the chat's `ChatInstrumentSession`.
public final class ChatInstrumentInputNode: ChatInputNode {
    public let kind: ChatInstrumentKind
    private let session: ChatInstrumentSession
    private let player: InstrumentAudioPlayer
    private let keyboardView: InstrumentTouchView
    private let hapticFeedback = HapticFeedback()

    private var noteTokens: [Int: Int] = [:]

    public init(context: AccountContext, kind: ChatInstrumentKind, session: ChatInstrumentSession) {
        self.kind = kind
        self.session = session
        self.player = InstrumentAudioPlayer(audioSession: context.sharedContext.mediaManager.audioSession, kind: kind)
        switch kind {
        case .drums:
            self.keyboardView = DrumPadsView()
        case .piano, .guitar:
            self.keyboardView = PianoKeyboardView()
        }

        super.init()

        self.backgroundColor = .black
        self.view.addSubview(self.keyboardView)

        self.keyboardView.keyDown = { [weak self] pitch in
            self?.keyDown(pitch: pitch)
        }
        self.keyboardView.keyUp = { [weak self] pitch in
            self?.keyUp(pitch: pitch)
        }
    }

    override public func didEnterHierarchy() {
        super.didEnterHierarchy()
        self.player.activate()
    }

    override public func didExitHierarchy() {
        super.didExitHierarchy()
        self.keyboardView.releaseAll()
        self.player.deactivate()
    }

    private func keyDown(pitch: Int) {
        let timestamp = CACurrentMediaTime()
        guard let token = self.session.noteBegan(pitch: pitch, timestamp: timestamp) else {
            // The melody is full: the key neither sounds nor records, so it is plain that nothing more goes in.
            self.hapticFeedback.error()
            return
        }
        self.noteTokens[pitch] = token
        self.player.noteOn(pitch: pitch)
    }

    private func keyUp(pitch: Int) {
        guard let token = self.noteTokens.removeValue(forKey: pitch) else {
            return
        }
        self.session.noteEnded(token: token, timestamp: CACurrentMediaTime())
        self.player.noteOff(pitch: pitch)
    }

    override public func updateLayout(width: CGFloat, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, standardInputHeight: CGFloat, inputHeight: CGFloat, maximumHeight: CGFloat, inputPanelHeight: CGFloat, transition: ContainedViewLayoutTransition, interfaceState: ChatPresentationInterfaceState, layoutMetrics: LayoutMetrics, deviceMetrics: DeviceMetrics, isVisible: Bool, isExpanded: Bool) -> (CGFloat, CGFloat) {
        let panelHeight = standardInputHeight
        // The piano's keys stop above the home indicator, which keeps the panel's black; the drum kit's pads run to
        // the bottom edge, as in the design.
        let keysHeight: CGFloat
        switch self.kind {
        case .drums:
            keysHeight = panelHeight
        case .piano, .guitar:
            keysHeight = max(0.0, panelHeight - bottomInset)
        }
        let keysFrame = CGRect(x: leftInset, y: 0.0, width: width - leftInset - rightInset, height: keysHeight)
        transition.updateFrame(view: self.keyboardView, frame: keysFrame)
        return (panelHeight, 0.0)
    }
}
