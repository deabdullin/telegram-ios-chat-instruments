import Foundation
import UIKit
import Display
import ComponentFlow
import GlassBackgroundComponent

/// The guitar's chords: a vertical Liquid Glass capsule over the chat, beside the fretboard. A finger resting on a chord
/// holds it, and the strings sound that chord for as long as the finger stays; lifting it, or the list starting to
/// scroll, lets go and the strings ring open again. One chord at a time: a second finger on another chord is ignored.
/// The list scrolls with an ordinary swipe; the held chord shows under a blue glass lens.
///
/// Up to `maxPinnedCount` chords can be pulled out of the capsule to the left, into a column of glass circles beside it,
/// so a song's few chords sit together. A pinned chord leaves the capsule until it is dragged back onto it. In the
/// column a finger holds a chord as in the capsule and, sliding up or down, switches to the chord it reaches without
/// lifting; a sideways drag lifts the circle instead, to move it to another place or drop it back on the capsule. The
/// pinned chords are remembered between sessions.
///
/// The view's bounds are the capsule; the column and a dragged circle lie outside them, to the left.
///
/// Wider than tall (a wide panel), the capsule lies on its side above the input field: its chords run left to right,
/// upright, and it holds every chord, the pinned ones too. The column is not shown and nothing is pulled out; a finger
/// on a chord only holds it.
public final class GuitarChordSelectorView: UIView {
    fileprivate final class ChordItemView: UIView {
        let chord: GuitarChord
        let label = UILabel()
        weak var owner: GuitarChordSelectorView?
        var isHorizontal = false {
            didSet {
                self.setNeedsLayout()
            }
        }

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
            // Rotated in a vertical capsule, so its unrotated size is the item's swapped.
            self.label.bounds = self.isHorizontal ? CGRect(origin: CGPoint(), size: bounds.size) : CGRect(x: 0.0, y: 0.0, width: bounds.height, height: bounds.width)
            self.label.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            self.owner?.itemTouchBegan(self)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            self.owner?.itemTouchEnded(self)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            // The list started scrolling under the finger, or the chord is being pulled out: not a held chord.
            self.owner?.itemTouchEnded(self)
        }
    }

    /// A chord pulled out of the capsule: a glass circle with the chord's name, turned as the capsule's labels are.
    fileprivate final class PinnedChordView: UIView {
        let chord: GuitarChord
        let backgroundView = GlassBackgroundView(frame: CGRect())
        let label = UILabel()

        init(chord: GuitarChord) {
            self.chord = chord
            super.init(frame: CGRect(x: 0.0, y: 0.0, width: GuitarChordSelectorView.width, height: GuitarChordSelectorView.width))
            self.isUserInteractionEnabled = false
            self.addSubview(self.backgroundView)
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

        func update(isDark: Bool) {
            // Laid out in bounds, not frame: the circle is scaled by its transform while held or lifted.
            let size = CGSize(width: GuitarChordSelectorView.width, height: GuitarChordSelectorView.width)
            self.backgroundView.frame = CGRect(origin: CGPoint(), size: size)
            self.backgroundView.update(size: size, cornerRadius: size.width * 0.5, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: .immediate)
            self.label.textColor = isDark ? .white : .black
            self.label.bounds = CGRect(origin: CGPoint(), size: size)
            self.label.center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        }
    }

    /// Holds the pinned circles and takes their touches (the circles themselves take none), so one finger can slide
    /// from circle to circle. Only the circles take touches; the gaps between them pass through to the chat.
    fileprivate final class PinnedColumnView: UIView {
        weak var owner: GuitarChordSelectorView?

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            for subview in self.subviews where subview is PinnedChordView && !subview.isHidden {
                if subview.frame.insetBy(dx: -4.0, dy: -4.0).contains(point) {
                    return true
                }
            }
            return false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                self.owner?.columnTouchBegan(touch)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                self.owner?.columnTouchMoved(touch)
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                self.owner?.columnTouchEnded(touch, cancelled: false)
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                self.owner?.columnTouchEnded(touch, cancelled: true)
            }
        }
    }

    private enum ColumnTouchMode {
        /// Holding a pinned chord; sliding up or down switches to the one under the finger.
        case holding
        /// The circle is lifted and follows the finger.
        case lifted(PinnedChordView)
    }

    private let backgroundView = GlassBackgroundView(frame: CGRect())
    private let lensView = GlassBackgroundView(frame: CGRect())
    private let scrollView = UIScrollView()
    private let columnView = PinnedColumnView()
    private var itemViews: [ChordItemView] = []
    private var pinnedViews: [PinnedChordView] = []
    private weak var heldItem: ChordItemView?
    private weak var heldPinned: PinnedChordView?
    private let hapticFeedback = UIImpactFeedbackGenerator(style: .light)
    private var isDark = false
    private var isHorizontal = false

    /// A label's turn at rest: along a vertical capsule, upright in a horizontal one.
    private var restingLabelTransform: CGAffineTransform {
        return self.isHorizontal ? .identity : CGAffineTransform(rotationAngle: .pi * 0.5)
    }

    private var dragOutGesture: UIPanGestureRecognizer?
    /// The circle being pulled out of the capsule, and the capsule item it came from.
    private var dragOutView: PinnedChordView?
    private weak var dragOutItem: ChordItemView?

    private var columnTouch: UITouch?
    private var columnTouchStart = CGPoint()
    private var columnTouchMode: ColumnTouchMode?
    private var columnTouchSwitched = false
    /// Where a circle being dragged would go in the column, or nil while it would not (over the capsule, or no room).
    private var columnGapIndex: Int?

    /// Called with the chord a finger now holds, or nil when it lets go.
    public var heldChordChanged: ((GuitarChord?) -> Void)?

    public static let width: CGFloat = 44.0
    private static let itemLength: CGFloat = 52.0
    private static let verticalInset: CGFloat = 8.0
    /// The capsule shows six chords at a time; the rest scroll.
    public static let preferredHeight: CGFloat = GuitarChordSelectorView.itemLength * 6.0 + GuitarChordSelectorView.verticalInset * 2.0
    /// A horizontal capsule's length holding every chord.
    public static let preferredHorizontalLength: CGFloat = GuitarChordSelectorView.itemLength * CGFloat(GuitarChord.all.count) + GuitarChordSelectorView.verticalInset * 2.0
    public static let maxPinnedCount = 5
    private static let columnSpacing: CGFloat = 6.0
    /// The gap between the column and the capsule.
    private static let columnGap: CGFloat = 12.0
    private static let pinnedDefaultsKey = "ChatInstrumentPinnedGuitarChords"

    /// How far right of the capsule's left edge a dragged circle counts as dropped on the capsule.
    private static let returnThreshold: CGFloat = -6.0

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

        // The lens lies over the capsule, not in its list: it grows past the capsule's edges, as a tab bar's does
        // under a dragging finger. Below the list, so the chord's label stays on top.
        self.lensView.isUserInteractionEnabled = false
        self.lensView.alpha = 0.0
        self.insertSubview(self.lensView, belowSubview: self.scrollView)

        self.columnView.owner = self
        self.columnView.isMultipleTouchEnabled = false
        self.addSubview(self.columnView)

        for chord in GuitarChord.all {
            let itemView = ChordItemView(chord: chord)
            itemView.owner = self
            self.scrollView.addSubview(itemView)
            self.itemViews.append(itemView)
        }

        for chord in GuitarChordSelectorView.loadPinnedChords() {
            let pinnedView = PinnedChordView(chord: chord)
            self.columnView.addSubview(pinnedView)
            self.pinnedViews.append(pinnedView)
        }

        // A sideways swipe leftward from a chord pulls it out; the list scrolls only once that gesture has failed,
        // which happens as soon as the swipe goes up or down.
        let dragOutGesture = UIPanGestureRecognizer(target: self, action: #selector(self.dragOutGestureChanged(_:)))
        dragOutGesture.delegate = self
        dragOutGesture.maximumNumberOfTouches = 1
        // A chord stops sounding the moment its finger lifts, not once the gesture has given up.
        dragOutGesture.delaysTouchesEnded = false
        self.addGestureRecognizer(dragOutGesture)
        self.scrollView.panGestureRecognizer.require(toFail: dragOutGesture)
        self.dragOutGesture = dragOutGesture
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Persistence

    private static func loadPinnedChords() -> [GuitarChord] {
        guard let names = UserDefaults.standard.stringArray(forKey: GuitarChordSelectorView.pinnedDefaultsKey) else {
            return []
        }
        var result: [GuitarChord] = []
        for name in names {
            if let chord = GuitarChord.all.first(where: { $0.name == name }), !result.contains(chord) {
                result.append(chord)
            }
            if result.count == GuitarChordSelectorView.maxPinnedCount {
                break
            }
        }
        return result
    }

    private func savePinnedChords() {
        UserDefaults.standard.set(self.pinnedViews.map { $0.chord.name }, forKey: GuitarChordSelectorView.pinnedDefaultsKey)
    }

    private func isPinned(_ chord: GuitarChord) -> Bool {
        return self.pinnedViews.contains(where: { $0.chord == chord })
    }

    // MARK: Hit testing

    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if self.bounds.contains(point) {
            return true
        }
        // The column lies outside the capsule.
        if self.columnView.isHidden {
            return false
        }
        let columnPoint = self.convert(point, to: self.columnView)
        return self.columnView.point(inside: columnPoint, with: event)
    }

    // MARK: Holding

    /// Lets go of a held chord, as when the capsule goes away while a finger still rests on it.
    public func releaseHeldChord() {
        if self.heldItem != nil {
            self.heldItem = nil
            self.updateLens(animated: false)
            self.heldChordChanged?(nil)
        }
        if self.heldPinned != nil {
            self.setHeldPinned(nil)
        }
    }

    fileprivate func itemTouchBegan(_ item: ChordItemView) {
        if self.heldItem != nil || self.heldPinned != nil || self.dragOutView != nil {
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

    private func setHeldPinned(_ pinnedView: PinnedChordView?) {
        let previous = self.heldPinned
        if previous === pinnedView {
            return
        }
        self.heldPinned = pinnedView
        if let previous {
            UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                previous.transform = .identity
            })
        }
        if let pinnedView {
            // Swells as the capsule's lens does under a held chord.
            self.hapticFeedback.impactOccurred()
            UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                pinnedView.transform = CGAffineTransform(scaleX: 1.18, y: 1.18)
            })
        }
        self.heldChordChanged?(pinnedView?.chord)
    }

    private func updateLens(animated: Bool) {
        let textColor = self.isDark ? UIColor.white : UIColor.black
        for itemView in self.itemViews {
            itemView.label.textColor = textColor
        }
        let restingTransform = self.restingLabelTransform
        for itemView in self.itemViews where itemView !== self.heldItem && itemView.label.transform != restingTransform {
            UIView.animate(withDuration: animated ? 0.2 : 0.0, animations: {
                itemView.label.transform = restingTransform
            })
        }
        if let heldItem = self.heldItem {
            // A clear glass lens over the held chord, as the tab bar marks its item: it swells past the capsule's sides
            // while held, the label growing with it.
            let itemFrame = self.scrollView.convert(heldItem.frame, to: self)
            let restingFrame = itemFrame.insetBy(dx: 2.0, dy: 2.0)
            let grownFrame = self.isHorizontal ? itemFrame.insetBy(dx: -4.0, dy: -8.0) : itemFrame.insetBy(dx: -8.0, dy: -4.0)
            if self.lensView.alpha == 0.0 {
                self.lensView.frame = restingFrame
                self.lensView.update(size: restingFrame.size, cornerRadius: min(restingFrame.width, restingFrame.height) * 0.5, isDark: self.isDark, tintColor: .init(kind: .clear), isInteractive: true, transition: .immediate)
            }
            self.lensView.alpha = 1.0
            UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.lensView.frame = grownFrame
                heldItem.label.transform = restingTransform.scaledBy(x: 1.18, y: 1.18)
            })
            self.lensView.update(size: grownFrame.size, cornerRadius: min(grownFrame.width, grownFrame.height) * 0.5, isDark: self.isDark, tintColor: .init(kind: .clear), isInteractive: true, transition: .spring(duration: 0.3))
        } else if animated {
            UIView.animate(withDuration: 0.18, animations: {
                self.lensView.alpha = 0.0
            })
        } else {
            self.lensView.alpha = 0.0
        }
    }

    // MARK: Column geometry

    /// The column's slot `index` of `count`, in the column view's space: the column is as wide as a circle and as tall
    /// as the capsule, its circles stacked around the capsule's middle.
    private func columnSlotCenter(index: Int, count: Int) -> CGPoint {
        let step = GuitarChordSelectorView.width + GuitarChordSelectorView.columnSpacing
        let stackHeight = CGFloat(count) * GuitarChordSelectorView.width + CGFloat(max(0, count - 1)) * GuitarChordSelectorView.columnSpacing
        let top = floor((self.columnView.bounds.height - stackHeight) * 0.5)
        return CGPoint(x: GuitarChordSelectorView.width * 0.5, y: top + GuitarChordSelectorView.width * 0.5 + CGFloat(index) * step)
    }

    /// How many circles the column holds: five, or fewer when the capsule is too short for them.
    private var pinnedCapacity: Int {
        let step = GuitarChordSelectorView.width + GuitarChordSelectorView.columnSpacing
        let fitting = Int((self.bounds.height + GuitarChordSelectorView.columnSpacing) / step)
        return max(1, min(GuitarChordSelectorView.maxPinnedCount, fitting))
    }

    /// The slot nearest to `y` (the column's space) for a circle joining `count` others.
    private func columnInsertionIndex(y: CGFloat, count: Int) -> Int {
        var best = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for index in 0 ... count {
            let distance = abs(self.columnSlotCenter(index: index, count: count + 1).y - y)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    /// Places the column's circles, leaving the slot `columnGapIndex` free for the circle being dragged, if any.
    private func layoutColumn(excluding excluded: PinnedChordView?, animated: Bool) {
        let views = self.pinnedViews.filter { $0 !== excluded }
        let count = views.count + (self.columnGapIndex != nil ? 1 : 0)
        var slot = 0
        for view in views {
            if let gapIndex = self.columnGapIndex, slot == gapIndex {
                slot += 1
            }
            let center = self.columnSlotCenter(index: slot, count: count)
            if animated {
                UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                    view.center = center
                })
            } else {
                view.center = center
            }
            slot += 1
        }
    }

    /// Lays the capsule's chords out without the pinned ones.
    private func layoutItems(animated: Bool) {
        let width = self.bounds.width
        let height = self.bounds.height
        let isHorizontal = self.isHorizontal
        var y = GuitarChordSelectorView.verticalInset
        for itemView in self.itemViews {
            itemView.isHorizontal = isHorizontal
            // A horizontal capsule holds the pinned chords too.
            let isPinned = !isHorizontal && self.isPinned(itemView.chord)
            let frame = isHorizontal ? CGRect(x: y, y: 0.0, width: GuitarChordSelectorView.itemLength, height: height) : CGRect(x: 0.0, y: y, width: width, height: GuitarChordSelectorView.itemLength)
            if isPinned {
                itemView.isHidden = true
                itemView.frame = frame
                continue
            }
            if itemView.isHidden {
                itemView.isHidden = false
                itemView.frame = frame
                if animated {
                    itemView.alpha = 0.0
                    UIView.animate(withDuration: 0.25, delay: 0.1, options: [.allowUserInteraction], animations: {
                        itemView.alpha = 1.0
                    })
                }
            } else if animated {
                UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                    itemView.frame = frame
                })
            } else {
                itemView.frame = frame
            }
            y += GuitarChordSelectorView.itemLength
        }
        let length = y + GuitarChordSelectorView.verticalInset
        self.scrollView.contentSize = isHorizontal ? CGSize(width: length, height: height) : CGSize(width: width, height: length)
    }

    // MARK: Pulling a chord out of the capsule

    @objc private func dragOutGestureChanged(_ gesture: UIPanGestureRecognizer) {
        let location = gesture.location(in: self)
        switch gesture.state {
        case .began:
            guard let item = self.capsuleItem(at: gesture.location(in: self.scrollView)) else {
                gesture.isEnabled = false
                gesture.isEnabled = true
                return
            }
            self.dragOutBegan(item: item, location: location)
        case .changed:
            self.dragOutChanged(location: location)
        case .ended, .cancelled, .failed:
            self.dragOutEnded(location: location, completed: gesture.state == .ended)
        default:
            break
        }
    }

    private func dragOutBegan(item: ChordItemView, location: CGPoint) {
        self.releaseHeldChord()
        let circle = PinnedChordView(chord: item.chord)
        circle.update(isDark: self.isDark)
        circle.center = self.scrollView.convert(CGPoint(x: item.frame.midX, y: item.frame.midY), to: self)
        self.addSubview(circle)
        item.alpha = 0.0
        self.dragOutView = circle
        self.dragOutItem = item
        self.hapticFeedback.impactOccurred()
        UIView.animate(withDuration: 0.25, delay: 0.0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            circle.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
            circle.center = location
        })
    }

    private func dragOutChanged(location: CGPoint) {
        guard let circle = self.dragOutView else {
            return
        }
        circle.center = location
        self.updateColumnGap(forDragAt: location, joiningCount: self.pinnedViews.count, excluding: nil)
    }

    private func dragOutEnded(location: CGPoint, completed: Bool) {
        guard let circle = self.dragOutView else {
            return
        }
        self.dragOutView = nil
        let item = self.dragOutItem
        self.dragOutItem = nil
        if completed, let gapIndex = self.columnGapIndex {
            self.columnGapIndex = nil
            self.pin(circle: circle, at: gapIndex)
        } else {
            if location.x < GuitarChordSelectorView.returnThreshold && self.pinnedViews.count >= self.pinnedCapacity {
                // The column is full: the chord slips back into the capsule.
                self.hapticFeedback.impactOccurred()
            }
            self.columnGapIndex = nil
            self.layoutColumn(excluding: nil, animated: true)
            self.returnToCapsule(circle: circle, item: item)
        }
    }

    private func capsuleItem(at point: CGPoint) -> ChordItemView? {
        for itemView in self.itemViews where !itemView.isHidden && itemView.frame.contains(point) {
            return itemView
        }
        return nil
    }

    /// Opens a slot in the column under a circle dragged to `location` (the view's space), unless it is over the
    /// capsule or the column has no room.
    private func updateColumnGap(forDragAt location: CGPoint, joiningCount: Int, excluding excluded: PinnedChordView?) {
        var gapIndex: Int?
        if location.x < GuitarChordSelectorView.returnThreshold && joiningCount < self.pinnedCapacity {
            let columnPoint = self.convert(location, to: self.columnView)
            gapIndex = self.columnInsertionIndex(y: columnPoint.y, count: joiningCount)
        }
        if gapIndex != self.columnGapIndex {
            self.columnGapIndex = gapIndex
            self.layoutColumn(excluding: excluded, animated: true)
        }
    }

    private func pin(circle: PinnedChordView, at index: Int) {
        let center = self.convert(circle.center, to: self.columnView)
        circle.removeFromSuperview()
        circle.center = center
        self.columnView.addSubview(circle)
        let index = min(max(0, index), self.pinnedViews.count)
        self.pinnedViews.insert(circle, at: index)
        self.savePinnedChords()
        self.hapticFeedback.impactOccurred()
        self.layoutColumn(excluding: nil, animated: true)
        UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            circle.transform = .identity
        })
        // The chord leaves the capsule; its neighbours close the gap.
        self.layoutItems(animated: true)
        for itemView in self.itemViews where itemView.chord == circle.chord {
            itemView.alpha = 1.0
        }
    }

    /// Sends a dragged circle back into the capsule, to its chord's place there, and shows that chord again.
    private func returnToCapsule(circle: PinnedChordView, item: ChordItemView?) {
        self.layoutItems(animated: true)
        let target: ChordItemView? = item ?? self.itemViews.first(where: { $0.chord == circle.chord })
        var targetCenter = CGPoint(x: self.bounds.midX, y: self.bounds.midY)
        if let target {
            let itemCenter = self.scrollView.convert(CGPoint(x: target.frame.midX, y: target.frame.midY), to: self)
            // A chord scrolled out of sight goes to the capsule's nearer end.
            targetCenter = CGPoint(x: self.bounds.midX, y: min(max(itemCenter.y, GuitarChordSelectorView.width * 0.5), self.bounds.height - GuitarChordSelectorView.width * 0.5))
            target.alpha = 0.0
        }
        UIView.animate(withDuration: 0.3, delay: 0.0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            circle.center = targetCenter
            circle.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
            circle.alpha = 0.0
        }, completion: { _ in
            circle.removeFromSuperview()
        })
        if let target {
            UIView.animate(withDuration: 0.2, delay: 0.15, options: [.allowUserInteraction], animations: {
                target.alpha = 1.0
            })
        }
    }

    // MARK: The column's touches

    private func pinnedView(atColumnPoint point: CGPoint) -> PinnedChordView? {
        for view in self.pinnedViews where view.frame.insetBy(dx: -4.0, dy: -4.0).contains(point) {
            return view
        }
        return nil
    }

    fileprivate func columnTouchBegan(_ touch: UITouch) {
        if self.columnTouch != nil || self.heldItem != nil || self.dragOutView != nil {
            return
        }
        let point = touch.location(in: self.columnView)
        guard let view = self.pinnedView(atColumnPoint: point) else {
            return
        }
        self.columnTouch = touch
        self.columnTouchStart = point
        self.columnTouchMode = .holding
        self.columnTouchSwitched = false
        self.setHeldPinned(view)
    }

    fileprivate func columnTouchMoved(_ touch: UITouch) {
        guard touch === self.columnTouch, let mode = self.columnTouchMode else {
            return
        }
        let point = touch.location(in: self.columnView)
        switch mode {
        case .holding:
            let dx = point.x - self.columnTouchStart.x
            let dy = point.y - self.columnTouchStart.y
            if !self.columnTouchSwitched, abs(dx) > 12.0, abs(dx) > abs(dy) * 1.2, let view = self.heldPinned {
                // Sideways: lift the circle to move it, or to drop it back on the capsule.
                self.setHeldPinned(nil)
                self.columnTouchMode = .lifted(view)
                let center = self.columnView.convert(view.center, to: self)
                view.removeFromSuperview()
                view.center = center
                self.addSubview(view)
                self.hapticFeedback.impactOccurred()
                self.columnGapIndex = self.pinnedViews.firstIndex(where: { $0 === view })
                let location = touch.location(in: self)
                UIView.animate(withDuration: 0.25, delay: 0.0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                    view.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
                    view.center = location
                })
                return
            }
            // Up or down: the chord under the finger sounds; between circles the last one stays.
            if let view = self.pinnedView(atColumnPoint: point), view !== self.heldPinned {
                self.columnTouchSwitched = true
                self.setHeldPinned(view)
            }
        case let .lifted(view):
            let location = touch.location(in: self)
            view.center = location
            self.updateColumnGap(forDragAt: location, joiningCount: self.pinnedViews.count - 1, excluding: view)
        }
    }

    fileprivate func columnTouchEnded(_ touch: UITouch, cancelled: Bool) {
        guard touch === self.columnTouch, let mode = self.columnTouchMode else {
            return
        }
        self.columnTouch = nil
        self.columnTouchMode = nil
        switch mode {
        case .holding:
            self.setHeldPinned(nil)
        case let .lifted(view):
            let gapIndex = self.columnGapIndex
            self.columnGapIndex = nil
            self.pinnedViews.removeAll(where: { $0 === view })
            if let gapIndex, !cancelled {
                self.pin(circle: view, at: gapIndex)
            } else if cancelled {
                // Lost the touch: back to where it was.
                self.pin(circle: view, at: gapIndex ?? self.pinnedViews.count)
            } else {
                // Dropped on the capsule: the chord goes back there.
                self.savePinnedChords()
                self.hapticFeedback.impactOccurred()
                self.layoutColumn(excluding: nil, animated: true)
                self.returnToCapsule(circle: view, item: nil)
            }
        }
    }

    // MARK: Layout

    public func update(size: CGSize, isDark: Bool, transition: ComponentTransition) {
        self.isDark = isDark
        let isHorizontal = size.width > size.height
        if isHorizontal != self.isHorizontal {
            // Turning lets go of a held chord and ends a drag; the list starts again from its first chord.
            self.releaseHeldChord()
            if self.dragOutView != nil {
                self.dragOutEnded(location: CGPoint(x: size.width * 0.5, y: size.height * 0.5), completed: false)
            }
            self.isHorizontal = isHorizontal
            self.scrollView.contentOffset = CGPoint()
            self.scrollView.alwaysBounceVertical = !isHorizontal
            self.scrollView.alwaysBounceHorizontal = isHorizontal
            self.scrollView.showsHorizontalScrollIndicator = false
            for itemView in self.itemViews {
                itemView.label.transform = self.restingLabelTransform
            }
        }
        let bounds = CGRect(origin: CGPoint(), size: size)
        let cornerRadius = min(size.width, size.height) * 0.5
        transition.setFrame(view: self.backgroundView, frame: bounds)
        self.backgroundView.update(size: size, cornerRadius: cornerRadius, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: transition)

        transition.setFrame(view: self.scrollView, frame: bounds)
        // The ends are rounded: keep the list's first and last items inside the straight part.
        self.scrollView.layer.cornerRadius = cornerRadius
        self.layoutItems(animated: false)
        // Lying on its side, the capsule has no column: its chords are in the capsule.
        self.columnView.isHidden = isHorizontal

        self.columnView.frame = CGRect(x: -GuitarChordSelectorView.columnGap - GuitarChordSelectorView.width, y: 0.0, width: GuitarChordSelectorView.width, height: size.height)
        // A shorter capsule than before may no longer hold every pinned chord: the extra ones stay pinned but hidden.
        let capacity = self.pinnedCapacity
        for (index, view) in self.pinnedViews.enumerated() {
            view.update(isDark: isDark)
            view.isHidden = index >= capacity
        }
        if self.columnTouchMode == nil && self.dragOutView == nil {
            self.layoutColumn(excluding: nil, animated: false)
        }
        self.updateLens(animated: false)
    }
}

extension GuitarChordSelectorView: UIGestureRecognizerDelegate {
    // UIView's own method doubles as the delegate's, so it answers for every recognizer the view is asked about.
    override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === self.dragOutGesture, let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        if self.isHorizontal || self.columnTouch != nil || self.heldPinned != nil {
            return false
        }
        // Only a leftward swipe that starts on a chord in the capsule.
        guard self.bounds.contains(pan.location(in: self)), self.capsuleItem(at: pan.location(in: self.scrollView)) != nil else {
            return false
        }
        let velocity = pan.velocity(in: self)
        let translation = pan.translation(in: self)
        let dx = abs(velocity.x) > 1.0 ? velocity.x : translation.x
        let dy = abs(velocity.x) > 1.0 ? velocity.y : translation.y
        return dx < 0.0 && abs(dx) > abs(dy) * 1.2
    }
}
