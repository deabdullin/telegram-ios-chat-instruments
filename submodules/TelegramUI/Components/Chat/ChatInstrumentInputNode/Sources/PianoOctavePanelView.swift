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
///
/// The icons lie inside the glass and take no touches; one tap recognizer on the panel finds the item. So a finger lands
/// on the glass itself, the system's interactive glass swells and stretches under it, and the icons go with it, as in a
/// system glass panel. Buttons in or over the glass would take the touch and leave the glass still.
public final class PianoOctavePanelView: UIView {
    private final class ItemView: UIImageView {
        var activate: (() -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.isUserInteractionEnabled = false
            self.contentMode = .center
            self.isAccessibilityElement = true
            self.accessibilityTraits = [.button]
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func accessibilityActivate() -> Bool {
            guard let activate = self.activate, !self.accessibilityTraits.contains(.notEnabled) else {
                return false
            }
            activate()
            return true
        }
    }

    private let session: ChatInstrumentSession
    private let backgroundView = GlassBackgroundView(frame: CGRect())
    private let downItem = ItemView(frame: CGRect())
    private let upItem = ItemView(frame: CGRect())
    private let lockItem = ItemView(frame: CGRect())
    private let hapticFeedback = UIImpactFeedbackGenerator(style: .light)
    private var stateDisposable: Disposable?
    private var isDark = false
    private var isDownEnabled = true
    private var isUpEnabled = true

    public static let width: CGFloat = 44.0
    /// Lying on its side (a wide panel): the items run left to right, the lock last.
    private var isHorizontal = false
    private static let itemLength: CGFloat = 48.0
    public static let preferredHeight: CGFloat = PianoOctavePanelView.itemLength * 3.0

    public init(session: ChatInstrumentSession) {
        self.session = session

        super.init(frame: CGRect())

        self.disablesInteractiveTransitionGestureRecognizer = true
        self.disablesInteractiveKeyboardGestureRecognizer = true

        self.addSubview(self.backgroundView)
        for item in [self.downItem, self.upItem, self.lockItem] {
            self.backgroundView.contentView.addSubview(item)
        }
        self.downItem.accessibilityLabel = "Octave down"
        self.upItem.accessibilityLabel = "Octave up"
        self.downItem.activate = { [weak self] in
            self?.octaveDown()
        }
        self.upItem.activate = { [weak self] in
            self?.octaveUp()
        }
        self.lockItem.activate = { [weak self] in
            self?.toggleLock()
        }
        self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:))))

        self.stateDisposable = (combineLatest(session.pianoPositionSignal, session.pianoScrollUnlockedSignal, session.isPianoWideSignal)
        |> deliverOnMainQueue).startStrict(next: { [weak self] position, isUnlocked, _ in
            self?.updateItems(position: position, isUnlocked: isUnlocked)
        })
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.stateDisposable?.dispose()
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let location = recognizer.location(in: self)
        // The item whose band holds the tap; the capsule's rounded ends belong to the outer items.
        if self.isHorizontal ? location.x < self.upItem.frame.minX : location.y < self.upItem.frame.minY {
            self.octaveDown()
        } else if self.isHorizontal ? location.x < self.lockItem.frame.minX : location.y < self.lockItem.frame.minY {
            self.octaveUp()
        } else {
            self.toggleLock()
        }
    }

    private func octaveDown() {
        guard self.isDownEnabled else {
            return
        }
        self.hapticFeedback.impactOccurred()
        self.session.pianoPosition -= ChatInstrumentSession.pianoPositionsPerOctave
    }

    private func octaveUp() {
        guard self.isUpEnabled else {
            return
        }
        self.hapticFeedback.impactOccurred()
        self.session.pianoPosition += ChatInstrumentSession.pianoPositionsPerOctave
    }

    private func toggleLock() {
        self.hapticFeedback.impactOccurred()
        self.session.isPianoScrollUnlocked = !self.session.isPianoScrollUnlocked
    }

    private func updateItems(position: Int, isUnlocked: Bool) {
        let color: UIColor = self.isDark ? .white : .black
        let configuration = UIImage.SymbolConfiguration(pointSize: 20.0, weight: .medium)
        func image(_ name: String) -> UIImage? {
            return UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal)
        }
        self.downItem.image = image("chevron.left")
        self.upItem.image = image("chevron.right")
        self.lockItem.image = image(isUnlocked ? "lock.open.fill" : "lock.fill")
        self.lockItem.accessibilityLabel = isUnlocked ? "Unlocked" : "Locked"

        // At either end of the keyboard's reach the arrow that would go past it fades and stops working.
        let range = self.session.pianoEffectivePositionRange
        self.isDownEnabled = position > range.lowerBound
        self.isUpEnabled = position < range.upperBound
        self.downItem.alpha = self.isDownEnabled ? 1.0 : 0.3
        self.upItem.alpha = self.isUpEnabled ? 1.0 : 0.3
        let disabledTraits: UIAccessibilityTraits = [.button, .notEnabled]
        self.downItem.accessibilityTraits = self.isDownEnabled ? .button : disabledTraits
        self.upItem.accessibilityTraits = self.isUpEnabled ? .button : disabledTraits
    }

    public func update(size: CGSize, isDark: Bool, transition: ComponentTransition) {
        let darkChanged = self.isDark != isDark
        self.isDark = isDark
        let bounds = CGRect(origin: CGPoint(), size: size)
        transition.setFrame(view: self.backgroundView, frame: bounds)
        self.isHorizontal = size.width > size.height
        self.backgroundView.update(size: size, cornerRadius: min(size.width, size.height) * 0.5, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: transition)

        let items = [self.downItem, self.upItem, self.lockItem]
        if self.isHorizontal {
            let itemLength = min(PianoOctavePanelView.itemLength, size.width / 3.0)
            let left = floor((size.width - itemLength * 3.0) * 0.5)
            for (index, item) in items.enumerated() {
                item.frame = CGRect(x: left + CGFloat(index) * itemLength, y: 0.0, width: itemLength, height: size.height)
            }
        } else {
            let itemLength = min(PianoOctavePanelView.itemLength, size.height / 3.0)
            let top = floor((size.height - itemLength * 3.0) * 0.5)
            for (index, item) in items.enumerated() {
                item.frame = CGRect(x: 0.0, y: top + CGFloat(index) * itemLength, width: size.width, height: itemLength)
            }
        }
        if darkChanged {
            self.updateItems(position: self.session.pianoPosition, isUnlocked: self.session.isPianoScrollUnlocked)
        }
    }
}
