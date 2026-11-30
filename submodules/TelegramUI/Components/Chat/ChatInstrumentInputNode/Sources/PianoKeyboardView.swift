import Foundation
import UIKit

/// One octave of piano keys, C to B, on black. Touch handling (multitouch, glissando) is `InstrumentTouchView`'s.
///
/// The keys start at the top of the bounds, under the chat's rounded edge (`topExtension`), and end above a black
/// margin; a pressed key goes down, darker and a little longer, as a real key dips.
final class PianoKeyboardView: InstrumentTouchView {
    private final class WhiteKeyView: UIView {
        private let gradient = CAGradientLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            self.isUserInteractionEnabled = false
            self.clipsToBounds = true
            self.layer.cornerRadius = 8.0
            self.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            self.gradient.startPoint = CGPoint(x: 0.5, y: 0.0)
            self.gradient.endPoint = CGPoint(x: 0.5, y: 1.0)
            self.layer.addSublayer(self.gradient)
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
        }

        func setPressed(_ pressed: Bool) {
            if pressed {
                self.gradient.colors = [UIColor(white: 0.86, alpha: 1.0).cgColor, UIColor(white: 0.70, alpha: 1.0).cgColor]
                self.gradient.locations = [0.0, 0.35]
            } else {
                self.gradient.colors = [UIColor(white: 0.90, alpha: 1.0).cgColor, UIColor(white: 0.95, alpha: 1.0).cgColor, UIColor(white: 0.87, alpha: 1.0).cgColor]
                self.gradient.locations = [0.0, 0.25, 1.0]
            }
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

    /// MIDI pitch of the octave's C.
    let basePitch: Int

    private static let whiteOffsets: [Int] = [0, 2, 4, 5, 7, 9, 11]
    /// Black keys sit on the boundary after these white keys (C#, D#, F#, G#, A#).
    private static let blackAfterWhite: [(whiteIndex: Int, offset: Int)] = [(0, 1), (1, 3), (3, 6), (4, 8), (5, 10)]
    /// Black margin on each side of the keys.
    private static let sideInset: CGFloat = 4.0
    private static let keyGap: CGFloat = 4.0
    /// How much longer a pressed key grows.
    private static let pressDepth: CGFloat = 4.0

    private var whiteKeyViews: [Int: WhiteKeyView] = [:]
    private var blackKeyViews: [Int: BlackKeyView] = [:]
    private var pressedPitches = Set<Int>()

    init(basePitch: Int = 60) {
        self.basePitch = basePitch

        super.init(frame: CGRect())

        self.backgroundColor = .black

        for offset in PianoKeyboardView.whiteOffsets {
            let view = WhiteKeyView()
            self.addSubview(view)
            self.whiteKeyViews[basePitch + offset] = view
        }
        for (_, offset) in PianoKeyboardView.blackAfterWhite {
            let view = BlackKeyView()
            self.addSubview(view)
            self.blackKeyViews[basePitch + offset] = view
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var keysWidth: CGFloat {
        return max(0.0, self.bounds.width - PianoKeyboardView.sideInset * 2.0)
    }

    private var whiteKeyWidth: CGFloat {
        return self.keysWidth / CGFloat(PianoKeyboardView.whiteOffsets.count)
    }

    /// A white key's length at rest: to the bottom, less the room a pressed key grows into.
    private var whiteKeyLength: CGFloat {
        return max(0.0, self.bounds.height - PianoKeyboardView.pressDepth)
    }

    private var blackKeyLength: CGFloat {
        return self.topExtension + floor(self.playArea.height * 0.58)
    }

    private func whiteKeyFrame(index: Int, pressed: Bool) -> CGRect {
        let width = self.whiteKeyWidth
        let x = PianoKeyboardView.sideInset + CGFloat(index) * width + PianoKeyboardView.keyGap * 0.5
        return CGRect(x: x, y: 0.0, width: width - PianoKeyboardView.keyGap, height: self.whiteKeyLength + (pressed ? PianoKeyboardView.pressDepth : 0.0))
    }

    private func blackKeyFrame(whiteIndex: Int, pressed: Bool) -> CGRect {
        let width = floor(self.whiteKeyWidth * 0.66)
        let centerX = PianoKeyboardView.sideInset + CGFloat(whiteIndex + 1) * self.whiteKeyWidth
        return CGRect(x: floor(centerX - width * 0.5), y: 0.0, width: width, height: self.blackKeyLength + (pressed ? PianoKeyboardView.pressDepth : 0.0))
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        for (index, offset) in PianoKeyboardView.whiteOffsets.enumerated() {
            let pitch = self.basePitch + offset
            self.whiteKeyViews[pitch]?.frame = self.whiteKeyFrame(index: index, pressed: self.pressedPitches.contains(pitch))
        }
        for (whiteIndex, offset) in PianoKeyboardView.blackAfterWhite {
            let pitch = self.basePitch + offset
            self.blackKeyViews[pitch]?.frame = self.blackKeyFrame(whiteIndex: whiteIndex, pressed: self.pressedPitches.contains(pitch))
        }
    }

    /// The key under a point: black keys lie over the white ones, so they win. The side margins play their edge key.
    override func pitch(at point: CGPoint) -> Int? {
        if point.y < 0.0 || point.y > self.bounds.height || point.x < 0.0 || point.x > self.bounds.width {
            return nil
        }
        for (whiteIndex, offset) in PianoKeyboardView.blackAfterWhite {
            if self.blackKeyFrame(whiteIndex: whiteIndex, pressed: false).contains(point) {
                return self.basePitch + offset
            }
        }
        let width = self.whiteKeyWidth
        if width <= 0.0 {
            return nil
        }
        let index = max(0, min(PianoKeyboardView.whiteOffsets.count - 1, Int((point.x - PianoKeyboardView.sideInset) / width)))
        return self.basePitch + PianoKeyboardView.whiteOffsets[index]
    }

    override func setHighlighted(_ highlighted: Bool, pitch: Int) {
        if highlighted {
            self.pressedPitches.insert(pitch)
        } else {
            self.pressedPitches.remove(pitch)
        }
        let apply = {
            if let index = PianoKeyboardView.whiteOffsets.firstIndex(of: pitch - self.basePitch), let view = self.whiteKeyViews[pitch] {
                view.setPressed(highlighted)
                view.frame = self.whiteKeyFrame(index: index, pressed: highlighted)
            } else if let entry = PianoKeyboardView.blackAfterWhite.first(where: { $0.offset == pitch - self.basePitch }), let view = self.blackKeyViews[pitch] {
                view.setPressed(highlighted)
                view.frame = self.blackKeyFrame(whiteIndex: entry.whiteIndex, pressed: highlighted)
                view.layoutIfNeeded()
            }
        }
        if highlighted {
            // A press shows at once; the key comes back up over a short moment.
            UIView.performWithoutAnimation(apply)
        } else {
            UIView.animate(withDuration: 0.12, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: apply)
        }
    }
}
