import Foundation
import UIKit
import QuartzCore
import Display
import AsyncDisplayKit
import AccountContext
import ChatPresentationInterfaceState
import ChatInputNode
import SwiftSignalKit

/// The instrument panel shown in the keyboard's place while the composer holds an instrument's emoji
/// (`ChatInputMode.instrument`). It plays what is pressed and records it into the chat's `ChatInstrumentSession`.
public final class ChatInstrumentInputNode: ChatInputNode {
    public let kind: ChatInstrumentKind
    private let session: ChatInstrumentSession
    private let player: InstrumentAudioPlayer
    private let keyboardView: InstrumentTouchView
    /// A light tick on every press that plays.
    private let pressFeedback = UIImpactFeedbackGenerator(style: .light)
    /// Dims the instrument while paused or finished, when it takes no presses.
    private let lockOverlay = UIView()
    private var phaseDisposable: Disposable?
    private var pianoDisposable: Disposable?
    /// The chat ends in rounded corners that lie over the instrument: the playing surface reaches `cornerRadius` above
    /// the panel, under the chat's bottom edge, and a mask shows that strip only in the two corners, where the chat is
    /// rounded away. In the middle the chat covers it (and takes its touches: the strip is outside the node's bounds).
    private let surfaceMask = CAShapeLayer()
    private static let cornerRadius: CGFloat = 32.0

    /// Whether a panel this wide lies across the screen (a phone in landscape, or wider): the piano shows twice the
    /// keys, the drums lie in a row, and the piano's and guitar's capsules lie on their side above the input field.
    public static func isWideLayout(width: CGFloat) -> Bool {
        return width >= 560.0
    }

    /// The note each held key is playing (its session token and pitch), keyed by what the surface reports: a pitch
    /// for the piano and drums, a string number for the guitar.
    private var heldNotes: [Int: (token: Int, pitch: Int)] = [:]

    public init(context: AccountContext, kind: ChatInstrumentKind, session: ChatInstrumentSession) {
        self.kind = kind
        self.session = session
        self.player = InstrumentAudioPlayer(audioSession: context.sharedContext.mediaManager.audioSession, kind: kind)
        switch kind {
        case .drums:
            self.keyboardView = DrumPadsView()
        case .guitar:
            let guitarView = GuitarView()
            guitarView.heldChord = { [weak session] in
                return session?.heldGuitarChord
            }
            self.keyboardView = guitarView
        case .piano:
            PianoSampleBank.shared.preload()
            let pianoView = PianoKeyboardView(position: session.pianoPosition)
            // A scroll that comes to rest is where the keyboard is now; the arrows start from there.
            pianoView.positionSettled = { [weak session] position in
                session?.pianoPosition = position
            }
            self.keyboardView = pianoView
        }

        super.init()

        self.backgroundColor = .black
        self.view.addSubview(self.keyboardView)
        self.surfaceMask.fillColor = UIColor.white.cgColor
        self.keyboardView.layer.mask = self.surfaceMask
        self.keyboardView.topExtension = ChatInstrumentInputNode.cornerRadius

        self.lockOverlay.backgroundColor = UIColor(white: 0.0, alpha: 0.5)
        self.lockOverlay.isUserInteractionEnabled = false
        self.lockOverlay.alpha = 0.0
        self.keyboardView.addSubview(self.lockOverlay)
        
        self.phaseDisposable = (session.stateSignal
        |> map { $0.phase }
        |> distinctUntilChanged
        |> deliverOnMainQueue).startStrict(next: { [weak self] phase in
            self?.updateLock(phase: phase)
        })
        
        if let pianoView = self.keyboardView as? PianoKeyboardView {
            self.pianoDisposable = (combineLatest(session.pianoPositionSignal, session.pianoScrollUnlockedSignal)
            |> deliverOnMainQueue).startStrict(next: { [weak pianoView] position, isUnlocked in
                // An arrow's octave jump; a position the keyboard settled on itself is already where it is.
                pianoView?.setPosition(position)
                pianoView?.isScrollEnabled = isUnlocked
            })
        }

        self.keyboardView.keyDown = { [weak self] key in
            self?.keyDown(key: key)
        }
        self.keyboardView.keyUp = { [weak self] key in
            self?.keyUp(key: key)
        }
    }

    deinit {
        self.phaseDisposable?.dispose()
        self.pianoDisposable?.dispose()
    }
    
    /// Paused or finished: the instrument is dimmed and ignores touches (no sound, no tick); held keys let go.
    private func updateLock(phase: ChatInstrumentSession.Phase) {
        let isLocked = phase == .paused || phase == .finished
        if isLocked {
            self.keyboardView.releaseAll()
        }
        self.keyboardView.isUserInteractionEnabled = !isLocked
        self.keyboardView.bringSubviewToFront(self.lockOverlay)
        UIView.animate(withDuration: 0.2, animations: {
            self.lockOverlay.alpha = isLocked ? 1.0 : 0.0
        })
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

    /// The pitch a key plays now: a guitar string sounds the selected chord's note on it, or nothing when muted.
    private func pitch(key: Int) -> Int? {
        if let guitarView = self.keyboardView as? GuitarView {
            return guitarView.soundingPitch(string: key)
        }
        return key
    }

    private func keyDown(key: Int) {
        guard self.session.isPlayable else {
            return
        }
        self.pressFeedback.impactOccurred(intensity: 0.6)
        self.pressFeedback.prepare()
        // A guitar string the held chord mutes still shakes, but sounds and records nothing.
        guard let pitch = self.pitch(key: key) else {
            return
        }
        let timestamp = CACurrentMediaTime()
        guard let token = self.session.noteBegan(pitch: pitch, timestamp: timestamp) else {
            return
        }
        self.heldNotes[key] = (token, pitch)
        self.player.noteOn(pitch: pitch)
    }

    private func keyUp(key: Int) {
        guard let (token, pitch) = self.heldNotes.removeValue(forKey: key) else {
            return
        }
        self.session.noteEnded(token: token, timestamp: CACurrentMediaTime())
        self.player.noteOff(pitch: pitch)
    }

    override public func updateLayout(width: CGFloat, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, standardInputHeight: CGFloat, inputHeight: CGFloat, maximumHeight: CGFloat, inputPanelHeight: CGFloat, transition: ContainedViewLayoutTransition, interfaceState: ChatPresentationInterfaceState, layoutMetrics: LayoutMetrics, deviceMetrics: DeviceMetrics, isVisible: Bool, isExpanded: Bool) -> (CGFloat, CGFloat) {
        let panelHeight = standardInputHeight
        let radius = ChatInstrumentInputNode.cornerRadius
        // The surface's height below the panel's top edge. The drum kit and the fretboard run to the bottom edge, as in
        // the design; the piano's keys stop well above it, leaving black under them.
        let surfaceHeight: CGFloat
        switch self.kind {
        case .drums, .guitar:
            surfaceHeight = panelHeight
        case .piano:
            surfaceHeight = max(0.0, panelHeight - bottomInset - 14.0)
        }
        // Edge to edge, under the side insets too: the screen's corners round the outer keys, strings and pads off.
        let isWide = ChatInstrumentInputNode.isWideLayout(width: width)
        self.keyboardView.isWideLayout = isWide
        if self.kind == .piano {
            self.session.isPianoWide = isWide
        }
        let surfaceWidth = width
        let surfaceFrame = CGRect(x: 0.0, y: -radius, width: surfaceWidth, height: surfaceHeight + radius)
        transition.updateFrame(view: self.keyboardView, frame: surfaceFrame)
        transition.updateFrame(view: self.lockOverlay, frame: CGRect(origin: CGPoint(), size: surfaceFrame.size))
        
        // Shown: everything below the panel's top edge, plus the two corner wedges above it (between each corner and a
        // quarter circle of the chat's radius).
        let maskPath = CGMutablePath()
        maskPath.addRect(CGRect(x: 0.0, y: radius, width: surfaceWidth, height: max(0.0, surfaceHeight)))
        let leftWedge = CGMutablePath()
        leftWedge.move(to: CGPoint(x: 0.0, y: radius))
        leftWedge.addLine(to: CGPoint(x: 0.0, y: 0.0))
        leftWedge.addArc(tangent1End: CGPoint(x: 0.0, y: radius), tangent2End: CGPoint(x: radius, y: radius), radius: radius)
        leftWedge.closeSubpath()
        maskPath.addPath(leftWedge)
        let mirror = CGAffineTransform(translationX: surfaceWidth, y: 0.0).scaledBy(x: -1.0, y: 1.0)
        maskPath.addPath(leftWedge, transform: mirror)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.surfaceMask.frame = CGRect(origin: CGPoint(), size: surfaceFrame.size)
        self.surfaceMask.path = maskPath
        CATransaction.commit()
        return (panelHeight, 0.0)
    }
}
