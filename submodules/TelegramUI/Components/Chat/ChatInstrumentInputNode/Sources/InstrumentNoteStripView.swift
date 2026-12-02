import Foundation
import UIKit

/// The melody drawn as a strip of dashes beside the instrument's emoji in the composer: each note a short bar, placed
/// left to right by when it began and as long as it sounded, higher for a higher pitch.
///
/// Time runs at `pointsPerSecond` until the melody would overflow the strip; then the whole melody is compressed to
/// fit, so it always shows from its first note to its last.
public final class InstrumentNoteStripView: UIView {
    private let shapeLayer = CAShapeLayer()
    /// The notes not yet heard while the melody plays back, drawn faded.
    private let upcomingLayer = CAShapeLayer()
    /// Seconds into the melody the playback has reached; notes beginning after it are faded. Nil draws all notes alike.
    private var playhead: Double?

    public var pointsPerSecond: CGFloat = 36.0
    public var barHeight: CGFloat = 3.0
    public var minimumBarWidth: CGFloat = 6.0
    /// The pitch range mapped bottom to top.
    public var pitchRange: ClosedRange<Int> = 60 ... 71

    private var notes: [InstrumentNote] = []

    public var color: UIColor = .black {
        didSet {
            self.shapeLayer.fillColor = self.color.cgColor
            self.upcomingLayer.fillColor = self.color.withAlphaComponent(0.3).cgColor
        }
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.isAccessibilityElement = false
        self.shapeLayer.fillColor = self.color.cgColor
        self.upcomingLayer.fillColor = self.color.withAlphaComponent(0.3).cgColor
        self.layer.addSublayer(self.shapeLayer)
        self.layer.addSublayer(self.upcomingLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func update(notes: [InstrumentNote], playhead: Double? = nil) {
        if self.notes == notes && self.playhead == playhead {
            return
        }
        self.notes = notes
        self.playhead = playhead
        self.updatePath()
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        self.shapeLayer.frame = self.bounds
        self.upcomingLayer.frame = self.bounds
        self.updatePath()
    }

    /// The pitches the notes span, widened to at least `minimumSpan` semitones around their middle and kept within
    /// `range`. For an instrument whose reach is too wide to map whole onto the strip's few points of height.
    public static func fittedPitchRange(notes: [InstrumentNote], within range: ClosedRange<Int>, minimumSpan: Int) -> ClosedRange<Int> {
        guard let lowest = notes.map({ $0.pitch }).min(), let highest = notes.map({ $0.pitch }).max() else {
            return range
        }
        var lower = lowest
        var upper = highest
        if upper - lower < minimumSpan {
            let missing = minimumSpan - (upper - lower)
            lower -= missing / 2
            upper += missing - missing / 2
        }
        if lower < range.lowerBound {
            upper += range.lowerBound - lower
            lower = range.lowerBound
        }
        if upper > range.upperBound {
            lower -= upper - range.upperBound
            upper = range.upperBound
        }
        return max(lower, range.lowerBound) ... max(min(upper, range.upperBound), max(lower, range.lowerBound))
    }

    /// The bars' frames in the view's bounds, exposed for tests and for anything that needs the strip's extent.
    public static func barFrames(notes: [InstrumentNote], size: CGSize, pointsPerSecond: CGFloat, barHeight: CGFloat, minimumBarWidth: CGFloat, pitchRange: ClosedRange<Int>) -> [CGRect] {
        if notes.isEmpty || size.width <= 0.0 || size.height <= 0.0 {
            return []
        }
        var duration: Double = 0.0
        for note in notes {
            duration = max(duration, note.start + note.duration)
        }
        var scale = pointsPerSecond
        let availableWidth = max(0.0, size.width - minimumBarWidth)
        if duration > 0.0 && CGFloat(duration) * scale > availableWidth {
            scale = availableWidth / CGFloat(duration)
        }
        let pitchSpan = CGFloat(max(1, pitchRange.upperBound - pitchRange.lowerBound))
        let verticalTravel = max(0.0, size.height - barHeight)

        var result: [CGRect] = []
        for note in notes {
            let clampedPitch = min(max(note.pitch, pitchRange.lowerBound), pitchRange.upperBound)
            let level = CGFloat(clampedPitch - pitchRange.lowerBound) / pitchSpan
            let y = verticalTravel * (1.0 - level)
            let x = CGFloat(note.start) * scale
            let width = max(minimumBarWidth, CGFloat(note.duration) * scale)
            result.append(CGRect(x: min(x, size.width - minimumBarWidth), y: y, width: min(width, size.width - x), height: barHeight))
        }
        return result
    }

    private func updatePath() {
        let frames = InstrumentNoteStripView.barFrames(notes: self.notes, size: self.bounds.size, pointsPerSecond: self.pointsPerSecond, barHeight: self.barHeight, minimumBarWidth: self.minimumBarWidth, pitchRange: self.pitchRange)
        let heard = CGMutablePath()
        let upcoming = CGMutablePath()
        for (index, frame) in frames.enumerated() where frame.width > 0.0 {
            let isUpcoming: Bool
            if let playhead = self.playhead, index < self.notes.count {
                isUpcoming = self.notes[index].start > playhead
            } else {
                isUpcoming = false
            }
            (isUpcoming ? upcoming : heard).addRoundedRect(in: frame, cornerWidth: min(frame.height, frame.width) * 0.5, cornerHeight: frame.height * 0.5)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.shapeLayer.path = heard
        self.upcomingLayer.path = upcoming
        CATransaction.commit()
    }
}
