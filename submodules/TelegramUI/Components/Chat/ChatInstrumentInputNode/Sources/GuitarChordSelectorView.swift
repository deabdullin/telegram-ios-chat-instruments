import Foundation
import UIKit
import Display
import ComponentFlow
import GlassBackgroundComponent

/// The guitar's chords: a vertical Liquid Glass capsule over the chat, beside the fretboard. A finger resting on a chord
/// holds it, and the strings sound that chord for as long as the finger stays; lifting it, or the list starting to
/// scroll, lets go and the strings ring open again. One chord at a time: a second finger on another chord is ignored.
/// The list scrolls with an ordinary swipe; the held chord shows under a blue glass lens.
public final class GuitarChordSelectorView: UIView {
    fileprivate final class ChordItemView: UIView {
        let chord: GuitarChord
        let label = UILabel()
        weak var owner: GuitarChordSelectorView?

        init(chord: GuitarChord) {
            self.chord = chord
            super.init(frame: CGRect())
            // A transparent fill so the item receives touches across its whole area, not only on the glyphs.
            self.backgroundColor = UIColor(white: 1.0, alpha: 0.001)
            self.label.text = chord.name
            self.label.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
            self.label.textAlignment = .center
            self.label.transform = CGAffineTransform(rotationAngle: .pi * 0.5)
            self.addSubview(self.label)
            self.isAccessibilityElement = true
            self.accessibilityLabel = chord.name
            self.accessibilityTraits = [.button]
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let bounds = self.bounds
            // Rotated, so its unrotated size is the item's swapped.
            self.label.bounds = CGRect(x: 0.0, y: 0.0, width: bounds.height, height: bounds.width)
            self.label.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            self.owner?.itemTouchBegan(self)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            self.owner?.itemTouchEnded(self)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            // The list started scrolling under the finger: that is a swipe, not a held chord.
            self.owner?.itemTouchEnded(self)
        }
    }

    private let backgroundView = GlassBackgroundView(frame: CGRect())
    private let lensView = GlassBackgroundView(frame: CGRect())
    private let scrollView = UIScrollView()
    private var itemViews: [ChordItemView] = []
    private weak var heldItem: ChordItemView?
    private let hapticFeedback = UIImpactFeedbackGenerator(style: .light)
    private var isDark = false

    /// Called with the chord a finger now holds, or nil when it lets go.
    public var heldChordChanged: ((GuitarChord?) -> Void)?

    public static let width: CGFloat = 44.0
    private static let itemLength: CGFloat = 52.0
    private static let verticalInset: CGFloat = 8.0
    /// The capsule shows six chords at a time; the rest scroll.
    public static let preferredHeight: CGFloat = GuitarChordSelectorView.itemLength * 6.0 + GuitarChordSelectorView.verticalInset * 2.0

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.disablesInteractiveTransitionGestureRecognizer = true
        self.disablesInteractiveKeyboardGestureRecognizer = true

        self.addSubview(self.backgroundView)

        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.delaysContentTouches = false
        self.scrollView.canCancelContentTouches = true
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.clipsToBounds = true
        self.addSubview(self.scrollView)

        self.lensView.isUserInteractionEnabled = false
        self.lensView.alpha = 0.0
        self.scrollView.addSubview(self.lensView)

        for chord in GuitarChord.all {
            let itemView = ChordItemView(chord: chord)
            itemView.owner = self
            self.scrollView.addSubview(itemView)
            self.itemViews.append(itemView)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Lets go of a held chord, as when the capsule goes away while a finger still rests on it.
    public func releaseHeldChord() {
        if self.heldItem != nil {
            self.heldItem = nil
            self.updateLens(animated: false)
            self.heldChordChanged?(nil)
        }
    }

    fileprivate func itemTouchBegan(_ item: ChordItemView) {
        if self.heldItem != nil {
            return
        }
        self.heldItem = item
        self.hapticFeedback.impactOccurred()
        self.updateLens(animated: false)
        self.heldChordChanged?(item.chord)
    }

    fileprivate func itemTouchEnded(_ item: ChordItemView) {
        guard self.heldItem === item else {
            return
        }
        self.heldItem = nil
        self.updateLens(animated: true)
        self.heldChordChanged?(nil)
    }

    private func updateLens(animated: Bool) {
        let textColor = self.isDark ? UIColor.white : UIColor.black
        for itemView in self.itemViews {
            itemView.label.textColor = textColor
        }
        if let heldItem = self.heldItem {
            // A clear glass lens over the held chord, as the tab bar marks its selected item.
            self.lensView.frame = heldItem.frame.insetBy(dx: 2.0, dy: 2.0)
            self.lensView.update(size: self.lensView.bounds.size, cornerRadius: (self.lensView.bounds.width) * 0.5, isDark: self.isDark, tintColor: .init(kind: .clear), isInteractive: true, transition: .immediate)
            self.lensView.alpha = 1.0
        } else if animated {
            UIView.animate(withDuration: 0.18, animations: {
                self.lensView.alpha = 0.0
            })
        } else {
            self.lensView.alpha = 0.0
        }
    }

    public func update(size: CGSize, isDark: Bool, transition: ComponentTransition) {
        self.isDark = isDark
        let bounds = CGRect(origin: CGPoint(), size: size)
        transition.setFrame(view: self.backgroundView, frame: bounds)
        self.backgroundView.update(size: size, cornerRadius: size.width * 0.5, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: transition)

        transition.setFrame(view: self.scrollView, frame: bounds)
        // The ends are rounded: keep the list's first and last items inside the straight part.
        self.scrollView.layer.cornerRadius = size.width * 0.5
        var y = GuitarChordSelectorView.verticalInset
        for itemView in self.itemViews {
            itemView.frame = CGRect(x: 0.0, y: y, width: size.width, height: GuitarChordSelectorView.itemLength)
            y += GuitarChordSelectorView.itemLength
        }
        self.scrollView.contentSize = CGSize(width: size.width, height: y + GuitarChordSelectorView.verticalInset)
        self.updateLens(animated: false)
    }
}
