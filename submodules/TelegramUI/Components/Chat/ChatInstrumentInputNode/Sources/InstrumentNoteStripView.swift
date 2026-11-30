import Foundation
import UIKit

/// The melody drawn as a strip of dashes beside the instrument's emoji in the composer: each note a short bar, placed
/// left to right by when it began and as long as it sounded, higher for a higher pitch.
///
/// Time runs at `pointsPerSecond` until the melody would overflow the strip; then the whole melody is compressed to
/// fit, so it always shows from its first note to its last.
public final class InstrumentNoteStripView: UIView {
    private let shapeLayer = CAShapeLayer()

    public var pointsPerSecond: CGFloat = 36.0
    public var barHeight: CGFloat = 3.0
    public var minimumBarWidth: CGFloat = 6.0
    /// The pitch range mapped bottom to top.
    public var pitchRange: ClosedRange<Int> = 60 ... 71

    private var notes: [InstrumentNote] = []

    public var color: UIColor = .black {
        didSet {
            self.shapeLayer.fillColor = self.color.cgColor
        }
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.isAccessibilityElement = false
        self.shapeLayer.fillColor = self.color.cgColor
        self.layer.addSublayer(self.shapeLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func update(notes: [InstrumentNote]) {
        if self.notes == notes {
            return
        }
        self.notes = notes
        self.updatePath()
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        self.shapeLayer.frame = self.bounds
        self.updatePath()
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
        let path = CGMutablePath()
        for frame in frames where frame.width > 0.0 {
            path.addRoundedRect(in: frame, cornerWidth: min(frame.height, frame.width) * 0.5, cornerHeight: frame.height * 0.5)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.shapeLayer.path = path
        CATransaction.commit()
    }
}
