import Foundation
import UIKit

/// What the composer shows before the note strip once something was played: while recording, a blinking red dot and
/// the seconds left; when paused or finished, a round play/pause button for listening to the melody.
public final class InstrumentFieldStatusView: UIView {
    public enum Mode: Equatable {
        case recording(remainingSeconds: Int)
        case preview(isPlaying: Bool)
    }

    private let dotView = UIView()
    private let timeLabel = UILabel()
    private let playButton = UIButton(type: .custom)
    private let playIconView = UIImageView()

    public private(set) var mode: Mode?
    public var togglePreview: (() -> Void)?
    public var textColor: UIColor = .black {
        didSet {
            self.timeLabel.textColor = self.textColor
            self.playIconView.tintColor = self.textColor
        }
    }

    public static let dotSize: CGFloat = 10.0
    /// The leading square both modes share: the play button fills it, the dot is centred in it, so the two line up.
    public static let playButtonSize: CGFloat = 26.0
    private static let labelSpacing: CGFloat = 4.0

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.dotView.backgroundColor = UIColor(red: 1.0, green: 0.18, blue: 0.33, alpha: 1.0)
        self.dotView.layer.cornerRadius = InstrumentFieldStatusView.dotSize * 0.5
        self.dotView.isUserInteractionEnabled = false
        self.addSubview(self.dotView)

        self.timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 17.0, weight: .regular)
        self.timeLabel.isUserInteractionEnabled = false
        self.addSubview(self.timeLabel)

        self.playButton.backgroundColor = UIColor(white: 1.0, alpha: 0.6)
        self.playButton.layer.cornerRadius = InstrumentFieldStatusView.playButtonSize * 0.5
        self.playButton.addTarget(self, action: #selector(self.playPressed), for: .touchUpInside)
        // The whole button, icon included, is see-through: it sits in the field as a light control, not a solid one.
        self.playButton.alpha = 0.6
        self.addSubview(self.playButton)
        self.playIconView.contentMode = .center
        self.playIconView.isUserInteractionEnabled = false
        self.playButton.addSubview(self.playIconView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func playPressed() {
        self.togglePreview?()
    }

    /// Shows `mode` and returns the width it takes.
    @discardableResult
    public func update(mode: Mode) -> CGFloat {
        let previous = self.mode
        self.mode = mode
        switch mode {
        case let .recording(remainingSeconds):
            self.dotView.isHidden = false
            self.timeLabel.isHidden = false
            self.playButton.isHidden = true
            self.timeLabel.text = "\(remainingSeconds)"
            if case .recording = previous {
            } else {
                // Blinks as the voice recorder's dot does.
                let animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = 1.0
                animation.toValue = 0.15
                animation.duration = 0.6
                animation.autoreverses = true
                animation.repeatCount = .infinity
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                self.dotView.layer.add(animation, forKey: "blink")
            }
            self.accessibilityLabel = "\(remainingSeconds)"
        case let .preview(isPlaying):
            self.dotView.layer.removeAnimation(forKey: "blink")
            self.dotView.isHidden = true
            self.timeLabel.isHidden = true
            self.playButton.isHidden = false
            let configuration = UIImage.SymbolConfiguration(pointSize: 11.0, weight: .bold)
            self.playIconView.image = UIImage(systemName: isPlaying ? "pause.fill" : "play.fill", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
            self.playButton.accessibilityLabel = isPlaying ? "Pause" : "Play"
        }
        self.setNeedsLayout()
        return self.contentWidth
    }

    public var contentWidth: CGFloat {
        switch self.mode {
        case .recording:
            let labelWidth = ceil(self.timeLabel.sizeThatFits(CGSize(width: 100.0, height: 30.0)).width)
            return InstrumentFieldStatusView.playButtonSize + InstrumentFieldStatusView.labelSpacing + max(labelWidth, 20.0)
        case .preview:
            return InstrumentFieldStatusView.playButtonSize
        case .none:
            return 0.0
        }
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        let bounds = self.bounds
        let dotSize = InstrumentFieldStatusView.dotSize
        let buttonSize = InstrumentFieldStatusView.playButtonSize
        let slot = CGRect(x: 0.0, y: floor((bounds.height - buttonSize) * 0.5), width: buttonSize, height: buttonSize)
        self.dotView.frame = CGRect(x: slot.midX - dotSize * 0.5, y: slot.midY - dotSize * 0.5, width: dotSize, height: dotSize)
        let labelX = slot.maxX + InstrumentFieldStatusView.labelSpacing
        self.timeLabel.frame = CGRect(x: labelX, y: 0.0, width: max(0.0, bounds.width - labelX), height: bounds.height)
        self.playButton.frame = slot
        self.playIconView.frame = self.playButton.bounds
    }

    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Only the play button takes touches; the dot and the time let them through to the field.
        if !self.playButton.isHidden {
            return self.playButton.frame.insetBy(dx: -8.0, dy: -8.0).contains(point)
        }
        return false
    }
}
