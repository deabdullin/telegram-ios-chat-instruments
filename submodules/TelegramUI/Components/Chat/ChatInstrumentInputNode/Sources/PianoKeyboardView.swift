import Foundation
import UIKit

/// One octave of piano keys, C to B. Touch handling (multitouch, glissando) is `InstrumentTouchView`'s.
final class PianoKeyboardView: InstrumentTouchView {
    /// MIDI pitch of the octave's C.
    let basePitch: Int

    private static let whiteOffsets: [Int] = [0, 2, 4, 5, 7, 9, 11]
    /// Black keys sit on the boundary after these white keys (C#, D#, F#, G#, A#).
    private static let blackAfterWhite: [(whiteIndex: Int, offset: Int)] = [(0, 1), (1, 3), (3, 6), (4, 8), (5, 10)]

    private var whiteKeyViews: [Int: UIView] = [:]
    private var blackKeyViews: [Int: UIView] = [:]
    private var blackKeyFaceViews: [Int: UIView] = [:]

    private let whiteColor = UIColor(white: 0.94, alpha: 1.0)
    private let whitePressedColor = UIColor(white: 0.72, alpha: 1.0)
    private let blackRimColor = UIColor(white: 0.08, alpha: 1.0)
    private let blackFaceColor = UIColor(white: 0.22, alpha: 1.0)
    private let blackFacePressedColor = UIColor(white: 0.1, alpha: 1.0)

    init(basePitch: Int = 60) {
        self.basePitch = basePitch

        super.init(frame: CGRect())

        self.backgroundColor = .black

        for offset in PianoKeyboardView.whiteOffsets {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = self.whiteColor
            view.layer.cornerRadius = 8.0
            view.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            self.addSubview(view)
            self.whiteKeyViews[basePitch + offset] = view
        }
        for (_, offset) in PianoKeyboardView.blackAfterWhite {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = self.blackRimColor
            view.layer.cornerRadius = 6.0
            view.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            let face = UIView()
            face.isUserInteractionEnabled = false
            face.backgroundColor = self.blackFaceColor
            face.layer.cornerRadius = 4.0
            face.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            view.addSubview(face)
            self.addSubview(view)
            self.blackKeyViews[basePitch + offset] = view
            self.blackKeyFaceViews[basePitch + offset] = face
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var whiteKeyWidth: CGFloat {
        return self.bounds.width / CGFloat(PianoKeyboardView.whiteOffsets.count)
    }

    private var blackKeySize: CGSize {
        return CGSize(width: floor(self.whiteKeyWidth * 0.74), height: floor(self.bounds.height * 0.6))
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let whiteWidth = self.whiteKeyWidth
        let gap: CGFloat = 2.0
        for (index, offset) in PianoKeyboardView.whiteOffsets.enumerated() {
            guard let view = self.whiteKeyViews[self.basePitch + offset] else {
                continue
            }
            view.frame = CGRect(x: CGFloat(index) * whiteWidth + gap * 0.5, y: 0.0, width: whiteWidth - gap, height: self.bounds.height)
        }
        let blackSize = self.blackKeySize
        for (whiteIndex, offset) in PianoKeyboardView.blackAfterWhite {
            guard let view = self.blackKeyViews[self.basePitch + offset], let face = self.blackKeyFaceViews[self.basePitch + offset] else {
                continue
            }
            let centerX = CGFloat(whiteIndex + 1) * whiteWidth
            view.frame = CGRect(x: floor(centerX - blackSize.width * 0.5), y: 0.0, width: blackSize.width, height: blackSize.height)
            face.frame = CGRect(x: 4.0, y: 0.0, width: blackSize.width - 8.0, height: blackSize.height - 12.0)
        }
    }

    /// The key under a point: black keys lie over the white ones, so they win.
    override func pitch(at point: CGPoint) -> Int? {
        if point.y < 0.0 || point.y > self.bounds.height || point.x < 0.0 || point.x > self.bounds.width {
            return nil
        }
        for (_, offset) in PianoKeyboardView.blackAfterWhite {
            if let view = self.blackKeyViews[self.basePitch + offset], view.frame.contains(point) {
                return self.basePitch + offset
            }
        }
        let index = max(0, min(PianoKeyboardView.whiteOffsets.count - 1, Int(point.x / self.whiteKeyWidth)))
        return self.basePitch + PianoKeyboardView.whiteOffsets[index]
    }

    override func setHighlighted(_ highlighted: Bool, pitch: Int) {
        if let view = self.whiteKeyViews[pitch] {
            view.backgroundColor = highlighted ? self.whitePressedColor : self.whiteColor
        } else if let face = self.blackKeyFaceViews[pitch] {
            face.backgroundColor = highlighted ? self.blackFacePressedColor : self.blackFaceColor
        }
    }
}
