import Foundation
import UIKit
import Display

/// The playing surface of an instrument panel: any number of fingers, each pressing what is under it. A finger that
/// slides onto another key or pad presses that one (a glissando, a roll). Something held by two fingers sounds once
/// and stops when the last of them lifts. Subclasses lay out their keys or pads and say what is under a point.
class InstrumentTouchView: UIView {
    var keyDown: ((Int) -> Void)?
    var keyUp: ((Int) -> Void)?

    /// How far the surface reaches above the panel, under the chat's rounded bottom edge. Only its corners show; the
    /// layout keeps proportions to the area below it (`playArea`), which is what the panel shows.
    var topExtension: CGFloat = 0.0 {
        didSet {
            self.setNeedsLayout()
        }
    }

    /// The part of the bounds below `topExtension`.
    var playArea: CGRect {
        let bounds = self.bounds
        return CGRect(x: 0.0, y: self.topExtension, width: bounds.width, height: max(0.0, bounds.height - self.topExtension))
    }

    private var touchPitches: [ObjectIdentifier: Int] = [:]
    private var pitchTouchCounts: [Int: Int] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.isMultipleTouchEnabled = true
        self.isExclusiveTouch = false
        // A finger sliding across the surface plays: it must neither swipe back out of the chat nor drag the input
        // down. The surface reaches both screen edges, so the edge swipe goes too (`...Now` is the strict opt-out; the
        // plain flag keeps the edge swipe, and the first key sits in its zone).
        self.disablesInteractiveTransitionGestureRecognizerNow = {
            return true
        }
        self.disablesInteractiveKeyboardGestureRecognizer = true
        self.isAccessibilityElement = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// What is under a point, in the view's bounds; nil for nothing.
    func pitch(at point: CGPoint) -> Int? {
        return nil
    }

    /// Shows a key or pad pressed or released.
    func setHighlighted(_ highlighted: Bool, pitch: Int) {
    }

    private func press(_ pitch: Int) {
        let count = self.pitchTouchCounts[pitch] ?? 0
        self.pitchTouchCounts[pitch] = count + 1
        if count == 0 {
            self.setHighlighted(true, pitch: pitch)
            self.keyDown?(pitch)
        }
    }

    private func release(_ pitch: Int) {
        let count = self.pitchTouchCounts[pitch] ?? 0
        if count <= 1 {
            self.pitchTouchCounts.removeValue(forKey: pitch)
            if count == 1 {
                self.setHighlighted(false, pitch: pitch)
                self.keyUp?(pitch)
            }
        } else {
            self.pitchTouchCounts[pitch] = count - 1
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let pitch = self.pitch(at: touch.location(in: self)) {
                self.touchPitches[ObjectIdentifier(touch)] = pitch
                self.press(pitch)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let current = self.touchPitches[id]
            let updated = self.pitch(at: touch.location(in: self))
            if current == updated {
                continue
            }
            if let current {
                self.release(current)
            }
            if let updated {
                self.touchPitches[id] = updated
                self.press(updated)
            } else {
                self.touchPitches.removeValue(forKey: id)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.endTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        self.endTouches(touches)
    }

    private func endTouches(_ touches: Set<UITouch>) {
        for touch in touches {
            if let pitch = self.touchPitches.removeValue(forKey: ObjectIdentifier(touch)) {
                self.release(pitch)
            }
        }
    }

    /// Lifts everything, as when the panel goes away mid-chord.
    func releaseAll() {
        for pitch in Array(self.pitchTouchCounts.keys) {
            self.pitchTouchCounts[pitch] = 1
            self.release(pitch)
        }
        self.touchPitches.removeAll()
    }
}
