import Foundation
import UIKit
import Display
import ComponentFlow
import SwiftSignalKit
import GlassBackgroundComponent

/// The piano's panel over the chat, where the guitar keeps its chord capsule: a vertical Liquid Glass capsule with an
/// octave down and an octave up button and a lock. The arrows jump the keyboard an octave at once. Closed, the lock keeps
/// the keyboard where it is, so a finger sliding across the keys plays them; open, the keys scroll under a finger. It
/// reads and sets the session's position and lock, which the keyboard follows.
public final class PianoOctavePanelView: UIView {
    private let session: ChatInstrumentSession
    private let backgroundView = GlassBackgroundView(frame: CGRect())
    /// A clear glass lens under the pressed button, as the chord capsule marks a held chord and a tab bar its item: it
    /// swells past the capsule's sides while the finger is down.
    private let lensView = GlassBackgroundView(frame: CGRect())
    private let downButton = HighlightTrackingButton(type: .custom)
    private let upButton = HighlightTrackingButton(type: .custom)
    private let lockButton = HighlightTrackingButton(type: .custom)
    private let hapticFeedback = UIImpactFeedbackGenerator(style: .light)
    private var stateDisposable: Disposable?
    private var isDark = false

    public static let width: CGFloat = 44.0
    private static let itemLength: CGFloat = 48.0
    public static let preferredHeight: CGFloat = PianoOctavePanelView.itemLength * 3.0

    public init(session: ChatInstrumentSession) {
        self.session = session

        super.init(frame: CGRect())

        self.disablesInteractiveTransitionGestureRecognizer = true
        self.disablesInteractiveKeyboardGestureRecognizer = true

        self.addSubview(self.backgroundView)
        self.lensView.isUserInteractionEnabled = false
        self.lensView.alpha = 0.0
        self.addSubview(self.lensView)
        for button in [self.downButton, self.upButton, self.lockButton] {
            self.addSubview(button)
            button.highligthedChanged = { [weak self, weak button] highlighted in
                guard let self, let button else {
                    return
                }
                self.setPressed(highlighted ? button : nil)
            }
        }
        self.downButton.accessibilityLabel = "Octave down"
        self.upButton.accessibilityLabel = "Octave up"
        self.downButton.addTarget(self, action: #selector(self.downPressed), for: .touchUpInside)
        self.upButton.addTarget(self, action: #selector(self.upPressed), for: .touchUpInside)
        self.lockButton.addTarget(self, action: #selector(self.lockPressed), for: .touchUpInside)

        self.stateDisposable = (combineLatest(session.pianoPositionSignal, session.pianoScrollUnlockedSignal)
        |> deliverOnMainQueue).startStrict(next: { [weak self] position, isUnlocked in
            self?.updateButtons(position: position, isUnlocked: isUnlocked)
        })
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.stateDisposable?.dispose()
    }

    private weak var pressedButton: UIButton?

    /// Shows the press: the lens swells under the button and its icon grows, the capsule itself giving a little; both
    /// settle back when the finger lifts.
    private func setPressed(_ button: UIButton?) {
        if self.pressedButton === button {
            return
        }
        let previous = self.pressedButton
        self.pressedButton = button
        let spring: (@escaping () -> Void) -> Void = { animations in
            UIView.animate(withDuration: 0.35, delay: 0.0, usingSpringWithDamping: 0.65, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: animations)
        }
        if let previous {
            spring {
                previous.imageView?.transform = .identity
            }
        }
        if let button {
            let restingFrame = button.frame.insetBy(dx: 2.0, dy: 2.0)
            let grownFrame = button.frame.insetBy(dx: -8.0, dy: -4.0)
            if self.lensView.alpha == 0.0 {
                self.lensView.frame = restingFrame
                self.lensView.update(size: restingFrame.size, cornerRadius: min(restingFrame.width, restingFrame.height) * 0.5, isDark: self.isDark, tintColor: .init(kind: .clear), isInteractive: true, transition: .immediate)
            }
            self.lensView.alpha = 1.0
            spring {
                self.lensView.frame = grownFrame
                button.imageView?.transform = CGAffineTransform(scaleX: 1.18, y: 1.18)
                self.backgroundView.transform = CGAffineTransform(scaleX: 1.04, y: 1.02)
            }
            self.lensView.update(size: grownFrame.size, cornerRadius: min(grownFrame.width, grownFrame.height) * 0.5, isDark: self.isDark, tintColor: .init(kind: .clear), isInteractive: true, transition: .spring(duration: 0.35))
        } else {
            UIView.animate(withDuration: 0.2, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.lensView.alpha = 0.0
            })
            spring {
                self.backgroundView.transform = .identity
            }
        }
    }

    @objc private func downPressed() {
        self.hapticFeedback.impactOccurred()
        self.session.pianoPosition -= ChatInstrumentSession.pianoPositionsPerOctave
    }

    @objc private func upPressed() {
        self.hapticFeedback.impactOccurred()
        self.session.pianoPosition += ChatInstrumentSession.pianoPositionsPerOctave
    }

    @objc private func lockPressed() {
        self.hapticFeedback.impactOccurred()
        self.session.isPianoScrollUnlocked = !self.session.isPianoScrollUnlocked
    }

    private func updateButtons(position: Int, isUnlocked: Bool) {
        let color: UIColor = self.isDark ? .white : .black
        let configuration = UIImage.SymbolConfiguration(pointSize: 20.0, weight: .medium)
        func image(_ name: String) -> UIImage? {
            return UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal)
        }
        self.downButton.setImage(image("chevron.left"), for: .normal)
        self.upButton.setImage(image("chevron.right"), for: .normal)
        self.lockButton.setImage(image(isUnlocked ? "lock.open.fill" : "lock.fill"), for: .normal)
        self.lockButton.accessibilityLabel = isUnlocked ? "Unlocked" : "Locked"

        // At either end of the keyboard's reach the arrow that would go past it fades and stops working.
        let range = ChatInstrumentSession.pianoPositionRange
        self.downButton.isEnabled = position > range.lowerBound
        self.upButton.isEnabled = position < range.upperBound
        self.downButton.alpha = self.downButton.isEnabled ? 1.0 : 0.3
        self.upButton.alpha = self.upButton.isEnabled ? 1.0 : 0.3
    }

    public func update(size: CGSize, isDark: Bool, transition: ComponentTransition) {
        let darkChanged = self.isDark != isDark
        self.isDark = isDark
        let bounds = CGRect(origin: CGPoint(), size: size)
        // Bounds and position, not frame: the background is scaled while a button is pressed.
        transition.setBounds(view: self.backgroundView, bounds: bounds)
        transition.setPosition(view: self.backgroundView, position: CGPoint(x: bounds.midX, y: bounds.midY))
        self.backgroundView.update(size: size, cornerRadius: size.width * 0.5, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: transition)

        let itemLength = min(PianoOctavePanelView.itemLength, size.height / 3.0)
        let top = floor((size.height - itemLength * 3.0) * 0.5)
        for (index, button) in [self.downButton, self.upButton, self.lockButton].enumerated() {
            button.frame = CGRect(x: 0.0, y: top + CGFloat(index) * itemLength, width: size.width, height: itemLength)
        }
        if darkChanged {
            self.updateButtons(position: self.session.pianoPosition, isUnlocked: self.session.isPianoScrollUnlocked)
        }
    }
}
