import Foundation
import UIKit

/// A piano keyboard from A0, a grand piano's lowest key, to C6 on black, eight white keys of it on screen at a time
/// (sixteen on a wide panel), edge to edge. Touch handling (multitouch,
/// glissando, scrolling) is `InstrumentTouchView`'s.
///
/// Where the keyboard is, is `position`: the index of the leftmost white key on screen (0 is A0, 23 is C4). `setPosition`
/// jumps there at once, as the panel's arrows do. With scrolling on, the keys slide under a finger, glide on when it
/// lets go and come to rest on a whole white key, reported through `positionSettled`. The C keys carry their octave's
/// name.
///
/// The keys start at the top of the bounds, under the chat's rounded edge (`topExtension`), and end above a black
/// margin; a pressed white key moves down and darkens, a pressed black key grows and loses its lip, as real keys dip.
final class PianoKeyboardView: InstrumentTouchView {
    private final class WhiteKeyView: UIView {
        private let gradient = CAGradientLayer()
        /// The octave name on a C key ("C4"); hidden on the others.
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.isUserInteractionEnabled = false
            self.clipsToBounds = true
            self.layer.cornerRadius = 8.0
            self.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            self.gradient.startPoint = CGPoint(x: 0.5, y: 0.0)
            self.gradient.endPoint = CGPoint(x: 0.5, y: 1.0)
            self.layer.addSublayer(self.gradient)
            self.label.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
            self.label.textColor = UIColor(white: 0.62, alpha: 1.0)
            self.label.isHidden = true
            self.addSubview(self.label)
            self.setPressed(false)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.gradient.frame = self.bounds
            CATransaction.commit()
            // Centred at the bottom of the key.
            let labelSize = self.label.sizeThatFits(CGSize(width: self.bounds.width, height: 30.0))
            let labelWidth = min(labelSize.width, self.bounds.width)
            self.label.frame = CGRect(x: floor((self.bounds.width - labelWidth) * 0.5), y: self.bounds.height - labelSize.height - 14.0, width: labelWidth, height: labelSize.height)
        }

        func setPressed(_ pressed: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if pressed {
                self.gradient.colors = [UIColor(white: 0.86, alpha: 1.0).cgColor, UIColor(white: 0.70, alpha: 1.0).cgColor]
                self.gradient.locations = [0.0, 0.35]
            } else {
                self.gradient.colors = [UIColor(white: 0.90, alpha: 1.0).cgColor, UIColor(white: 0.95, alpha: 1.0).cgColor, UIColor(white: 0.87, alpha: 1.0).cgColor]
                self.gradient.locations = [0.0, 0.25, 1.0]
            }
            CATransaction.commit()
        }
    }

    private final class BlackKeyView: UIView {
        let face = UIView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.isUserInteractionEnabled = false
            self.backgroundColor = UIColor(white: 0.07, alpha: 1.0)
            self.layer.cornerRadius = 6.0
            self.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            self.face.isUserInteractionEnabled = false
            self.face.layer.cornerRadius = 4.0
            self.face.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            self.addSubview(self.face)
            self.setPressed(false)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        var isPressed = false

        func setPressed(_ pressed: Bool) {
            self.isPressed = pressed
            self.face.backgroundColor = pressed ? UIColor(white: 0.09, alpha: 1.0) : UIColor(white: 0.21, alpha: 1.0)
            self.setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let bounds = self.bounds
            // At rest the face stops short of the key's end, leaving its front lip; pressed, the lip is gone.
            let lip: CGFloat = self.isPressed ? 4.0 : 10.0
            self.face.frame = CGRect(x: 4.0, y: 0.0, width: max(0.0, bounds.width - 8.0), height: max(0.0, bounds.height - lip))
        }
    }

    /// Semitones above the octave's C of its seven white keys.
    private static let whiteOffsets: [Int] = [0, 2, 4, 5, 7, 9, 11]
    /// White keys from A0 to C6: A0 and B0, five octaves from C1, and C6.
    private static let whiteKeyCount = 2 + 5 * 7 + 1
    /// A0 counted in white keys from C0 (C0 D0 E0 F0 G0 A0).
    private static let firstWhiteFromC0 = 5
    private static let visibleWhiteKeyCount = 8
    /// C0's pitch; the keyboard itself starts at A0 (21).
    private static let lowestPitch = 12
    private static let keyGap: CGFloat = 2.0
    /// How far a pressed key dips.
    private static let pressDepth: CGFloat = 4.0

    /// Clips the keys to the view; the keyboard slides inside it.
    private let clipView = UIView()
    private let contentView = UIView()
    private var whiteKeyViews: [WhiteKeyView] = []
    /// Each black key with the white key it follows.
    private var blackKeyViews: [(whiteIndex: Int, view: BlackKeyView)] = []
    /// Pitches held down, which may lie off screen once the keyboard moved under a held key.
    private var pressedPitches = Set<Int>()

    /// Where the keyboard rests: the leftmost white key's index of the eight a narrow panel shows. A wide panel shows
    /// `wideExtraKeys` more on each side (`displayedLeft`), so the same keys stay in its middle.
    private(set) var position: Int
    /// How far the keyboard is slid, in points: `position` whole keys at rest, anything between while dragged.
    private var offset: CGFloat = 0.0
    private var isGliding = false
    private var laidOutKeyWidth: CGFloat = 0.0
    private var laidOutVisibleCount = 0

    var positionSettled: ((Int) -> Void)?

    static var maxPosition: Int {
        return PianoKeyboardView.whiteKeyCount - PianoKeyboardView.visibleWhiteKeyCount
    }

    private var visibleCount: Int {
        return PianoKeyboardView.visibleWhiteKeyCount + (self.isWideLayout ? ChatInstrumentSession.pianoWideExtraKeys * 2 : 0)
    }

    private var extraKeys: Int {
        return (self.visibleCount - PianoKeyboardView.visibleWhiteKeyCount) / 2
    }

    private var maxDisplayedLeft: Int {
        return PianoKeyboardView.whiteKeyCount - self.visibleCount
    }

    /// The leftmost white key on screen for a resting position.
    private func displayedLeft(_ position: Int) -> Int {
        return min(max(0, position - self.extraKeys), self.maxDisplayedLeft)
    }

    init(position: Int) {
        self.position = min(max(0, position), PianoKeyboardView.maxPosition)

        super.init(frame: CGRect())

        self.backgroundColor = .black

        self.clipView.clipsToBounds = true
        self.clipView.isUserInteractionEnabled = false
        self.addSubview(self.clipView)
        self.contentView.isUserInteractionEnabled = false
        self.clipView.addSubview(self.contentView)

        for index in 0 ..< PianoKeyboardView.whiteKeyCount {
            let view = WhiteKeyView()
            let fromC0 = index + PianoKeyboardView.firstWhiteFromC0
            if fromC0 % 7 == 0 {
                view.label.isHidden = false
                view.label.text = "C\(fromC0 / 7)"
            }
            self.contentView.addSubview(view)
            self.whiteKeyViews.append(view)
        }
        // Black keys lie over the white ones.
        for index in 0 ..< PianoKeyboardView.whiteKeyCount - 1 where PianoKeyboardView.hasBlackKey(afterWhite: index) {
            let view = BlackKeyView()
            self.contentView.addSubview(view)
            self.blackKeyViews.append((index, view))
        }

        self.scrollTouchBegan = { [weak self] in
            self?.stopGliding()
        }
        self.scrollChanged = { [weak self] delta in
            self?.drag(by: delta)
        }
        self.scrollEnded = { [weak self] velocity in
            self?.glide(velocity: velocity)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Keys

    private static func hasBlackKey(afterWhite index: Int) -> Bool {
        // C#, D#, F#, G#, A#: after C, D, F, G, A.
        return [0, 1, 3, 4, 5].contains((index + PianoKeyboardView.firstWhiteFromC0) % 7)
    }

    private static func whitePitch(_ index: Int) -> Int {
        let fromC0 = index + PianoKeyboardView.firstWhiteFromC0
        return PianoKeyboardView.lowestPitch + (fromC0 / 7) * 12 + PianoKeyboardView.whiteOffsets[fromC0 % 7]
    }

    private var whiteKeyWidth: CGFloat {
        return max(0.0, self.bounds.width) / CGFloat(self.visibleCount)
    }

    /// A white key's length at rest: to the bottom, less the room a pressed key dips into.
    private var whiteKeyLength: CGFloat {
        return max(0.0, self.bounds.height - PianoKeyboardView.pressDepth)
    }

    private var blackKeyLength: CGFloat {
        return self.topExtension + floor(self.playArea.height * 0.58)
    }

    /// In the content's space. The key reaches a dip's depth above the top, so a pressed key moving down shows no gap.
    private func whiteKeyFrame(index: Int) -> CGRect {
        let width = self.whiteKeyWidth
        return CGRect(x: CGFloat(index) * width + PianoKeyboardView.keyGap * 0.5, y: -PianoKeyboardView.pressDepth, width: width - PianoKeyboardView.keyGap, height: self.whiteKeyLength + PianoKeyboardView.pressDepth)
    }

    private func blackKeyFrame(afterWhite index: Int, pressed: Bool) -> CGRect {
        let width = floor(self.whiteKeyWidth * 0.66)
        let centerX = CGFloat(index + 1) * self.whiteKeyWidth
        return CGRect(x: floor(centerX - width * 0.5), y: 0.0, width: width, height: self.blackKeyLength + (pressed ? PianoKeyboardView.pressDepth : 0.0))
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = self.bounds
        let keyWidth = self.whiteKeyWidth
        self.clipView.frame = bounds
        if keyWidth != self.laidOutKeyWidth || self.visibleCount != self.laidOutVisibleCount {
            // A new width or key count: the keyboard stays on its resting keys.
            self.laidOutKeyWidth = keyWidth
            self.laidOutVisibleCount = self.visibleCount
            self.stopGliding()
            self.offset = CGFloat(self.displayedLeft(self.position)) * keyWidth
        }
        UIView.performWithoutAnimation {
            for (index, view) in self.whiteKeyViews.enumerated() {
                view.bounds = CGRect(origin: CGPoint(), size: self.whiteKeyFrame(index: index).size)
                view.center = CGPoint(x: self.whiteKeyFrame(index: index).midX, y: self.whiteKeyFrame(index: index).midY)
            }
            for (index, view) in self.blackKeyViews {
                view.frame = self.blackKeyFrame(afterWhite: index, pressed: self.pressedPitches.contains(PianoKeyboardView.whitePitch(index) + 1))
            }
        }
        if !self.isGliding {
            self.applyOffset()
        }
    }

    private var contentFrame: CGRect {
        return CGRect(x: -self.offset, y: 0.0, width: CGFloat(PianoKeyboardView.whiteKeyCount) * self.whiteKeyWidth, height: self.bounds.height)
    }

    private func applyOffset() {
        UIView.performWithoutAnimation {
            self.contentView.frame = self.contentFrame
        }
    }

    /// The key under a point: black keys lie over the white ones, so they win.
    override func pitch(at point: CGPoint) -> Int? {
        let bounds = self.bounds
        if point.y < 0.0 || point.y > bounds.height || point.x < 0.0 || point.x > bounds.width {
            return nil
        }
        let width = self.whiteKeyWidth
        if width <= 0.0 {
            return nil
        }
        let x = min(max(point.x, 0.0), bounds.width - 0.5) + self.offset
        let contentPoint = CGPoint(x: x, y: point.y)
        let whiteIndex = max(0, min(PianoKeyboardView.whiteKeyCount - 1, Int(x / width)))
        for index in [whiteIndex - 1, whiteIndex] where index >= 0 && index < PianoKeyboardView.whiteKeyCount - 1 && PianoKeyboardView.hasBlackKey(afterWhite: index) {
            if self.blackKeyFrame(afterWhite: index, pressed: false).contains(contentPoint) {
                return PianoKeyboardView.whitePitch(index) + 1
            }
        }
        return PianoKeyboardView.whitePitch(whiteIndex)
    }

    override func setHighlighted(_ highlighted: Bool, pitch: Int) {
        if highlighted {
            self.pressedPitches.insert(pitch)
        } else {
            self.pressedPitches.remove(pitch)
        }
        let apply = {
            if let index = self.whiteKeyViews.indices.first(where: { PianoKeyboardView.whitePitch($0) == pitch }) {
                // A white key just moves down: its shape stays, so its corners do not change as it goes.
                let view = self.whiteKeyViews[index]
                view.setPressed(highlighted)
                view.transform = highlighted ? CGAffineTransform(translationX: 0.0, y: PianoKeyboardView.pressDepth) : .identity
            } else if let entry = self.blackKeyViews.first(where: { PianoKeyboardView.whitePitch($0.whiteIndex) + 1 == pitch }) {
                entry.view.setPressed(highlighted)
                entry.view.frame = self.blackKeyFrame(afterWhite: entry.whiteIndex, pressed: highlighted)
                entry.view.layoutIfNeeded()
            }
        }
        if highlighted {
            // A press shows at once; the key comes back up over a short moment.
            UIView.performWithoutAnimation(apply)
        } else {
            UIView.animate(withDuration: 0.12, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: apply)
        }
    }

    // MARK: Position

    private var maxOffset: CGFloat {
        return CGFloat(self.maxDisplayedLeft) * self.whiteKeyWidth
    }

    /// Jumps to a resting key at once (the panel's arrows).
    func setPosition(_ position: Int) {
        let position = min(max(0, position), PianoKeyboardView.maxPosition)
        if position == self.position && !self.isGliding {
            return
        }
        self.contentView.layer.removeAllAnimations()
        self.isGliding = false
        self.position = position
        self.offset = CGFloat(self.displayedLeft(position)) * self.whiteKeyWidth
        self.applyOffset()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        self.settleIfLifted(event: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        self.settleIfLifted(event: event)
    }

    /// A finger that stopped the glide and lifted without dragging leaves the keyboard between keys: once the last
    /// finger is up, it comes to rest on the nearest one.
    private func settleIfLifted(event: UIEvent?) {
        let allLifted = event?.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true
        let width = self.whiteKeyWidth
        if allLifted && !self.isGliding && width > 0.0 && abs(self.offset - CGFloat(self.displayedLeft(self.position)) * width) > 0.5 {
            self.glide(velocity: 0.0)
        }
    }

    /// A finger landed while the keyboard glides: it stops where it is now on screen.
    private func stopGliding() {
        guard self.isGliding else {
            return
        }
        self.isGliding = false
        if let presentation = self.contentView.layer.presentation() {
            self.offset = min(max(0.0, -presentation.frame.minX), self.maxOffset)
        }
        self.contentView.layer.removeAllAnimations()
        self.applyOffset()
    }

    private func drag(by delta: CGFloat) {
        self.stopGliding()
        self.offset = min(max(0.0, self.offset - delta), self.maxOffset)
        self.applyOffset()
    }

    /// The finger let go: the keyboard glides on with its speed, slowing down, and rests on the nearest whole white key.
    private func glide(velocity: CGFloat) {
        let width = self.whiteKeyWidth
        guard width > 0.0 else {
            return
        }
        // About as far as a scroll view's normal deceleration carries.
        let projected = self.offset - velocity * 0.3
        let left = min(max(0, Int((projected / width).rounded())), self.maxDisplayedLeft)
        let position = left + self.extraKeys
        let target = CGFloat(left) * width
        let distance = abs(target - self.offset)
        self.position = position
        self.offset = target
        if distance < 0.5 {
            self.applyOffset()
        } else {
            self.isGliding = true
            let duration = min(0.6, max(0.25, Double(distance / max(abs(velocity), 400.0)) * 1.6))
            UIView.animate(withDuration: duration, delay: 0.0, options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState], animations: {
                self.contentView.frame = self.contentFrame
            }, completion: { [weak self] finished in
                if finished {
                    self?.isGliding = false
                }
            })
        }
        self.positionSettled?(position)
    }
}
