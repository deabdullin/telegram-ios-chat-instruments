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

    /// The panel lies across a wide screen (a phone in landscape): the piano shows twice the keys, the drum kit lies in
    /// a row, the strings keep their spacing in the middle.
    var isWideLayout: Bool = false {
        didSet {
            if self.isWideLayout != oldValue {
                self.setNeedsLayout()
            }
        }
    }

    /// The part of the bounds below `topExtension`.
    var playArea: CGRect {
        let bounds = self.bounds
        return CGRect(x: 0.0, y: self.topExtension, width: bounds.width, height: max(0.0, bounds.height - self.topExtension))
    }

    private var touchPitches: [ObjectIdentifier: Int] = [:]
    private var pitchTouchCounts: [Int: Int] = [:]

    /// Scroll mode: fingers keep the keys they pressed sounding instead of sliding onto the next ones, and the first
    /// finger to move sideways drags the surface (`scrollChanged` with each step's horizontal travel, then
    /// `scrollEnded` with the finger's speed in points per second as it lifts). `scrollTouchBegan` comes before any key
    /// under a new finger is looked up, so a surface still gliding can stop where it is first.
    var isScrollEnabled: Bool = false {
        didSet {
            if !self.isScrollEnabled {
                self.scrollTouch = nil
            }
        }
    }
    var scrollTouchBegan: (() -> Void)?
    var scrollChanged: ((CGFloat) -> Void)?
    var scrollEnded: ((CGFloat) -> Void)?
    private var scrollTouch: ObjectIdentifier?
    private var scrollStartX: [ObjectIdentifier: CGFloat] = [:]
    private var scrollLastX: CGFloat = 0.0
    /// Recent (time, x) samples of the scrolling finger, for its speed as it lifts.
    private var scrollSamples: [(time: Double, x: CGFloat)] = []
    private static let scrollSlop: CGFloat = 6.0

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
        if self.isScrollEnabled {
            self.scrollTouchBegan?()
        }
        for touch in touches {
            let location = touch.location(in: self)
            if self.isScrollEnabled {
                self.scrollStartX[ObjectIdentifier(touch)] = location.x
            }
            if let pitch = self.pitch(at: location) {
                self.touchPitches[ObjectIdentifier(touch)] = pitch
                self.press(pitch)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if self.isScrollEnabled {
                // The finger keeps its key; the first one to move sideways drags the surface.
                let x = touch.location(in: self).x
                if self.scrollTouch == nil, let startX = self.scrollStartX[id], abs(x - startX) >= InstrumentTouchView.scrollSlop {
                    self.scrollTouch = id
                    self.scrollLastX = startX
                    self.scrollSamples.removeAll()
                }
                if self.scrollTouch == id {
                    let delta = x - self.scrollLastX
                    self.scrollLastX = x
                    self.scrollSamples.append((touch.timestamp, x))
                    if self.scrollSamples.count > 6 {
                        self.scrollSamples.removeFirst(self.scrollSamples.count - 6)
                    }
                    if delta != 0.0 {
                        self.scrollChanged?(delta)
                    }
                }
                continue
            }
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
            let id = ObjectIdentifier(touch)
            self.scrollStartX.removeValue(forKey: id)
            if self.scrollTouch == id {
                self.scrollTouch = nil
                var velocity: CGFloat = 0.0
                // The speed over the last moment of the drag; a finger that stopped before lifting has none.
                if let last = self.scrollSamples.last, let first = self.scrollSamples.first(where: { last.time - $0.time < 0.1 }), last.time - first.time > 0.005, touch.timestamp - last.time < 0.05 {
                    velocity = (last.x - first.x) / CGFloat(last.time - first.time)
                }
                self.scrollSamples.removeAll()
                self.scrollEnded?(velocity)
            }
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
