import Foundation
import UIKit
import Display
import ComponentFlow
import GlassBackgroundComponent

/// The round Liquid Glass button over the chat, above the composer's right end, that drives the recording: pause while
/// recording, the note to go back to playing while paused.
public final class InstrumentControlButton: UIView {
    public enum Mode: Equatable {
        case pause
        case resume
    }

    private let backgroundView = GlassBackgroundView(frame: CGRect())
    private let iconView = UIImageView()
    public private(set) var mode: Mode = .pause
    public var action: ((Mode) -> Void)?

    public static let size: CGFloat = 44.0

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.addSubview(self.backgroundView)
        self.iconView.contentMode = .center
        self.iconView.isUserInteractionEnabled = false
        // Inside the glass, so the icon swells and stretches with it under a finger; it takes no touches, so the finger
        // still lands on the glass.
        self.backgroundView.contentView.addSubview(self.iconView)
        self.isAccessibilityElement = true
        self.accessibilityTraits = [.button]
        self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped)))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func tapped() {
        self.action?(self.mode)
    }

    public func update(mode: Mode, isDark: Bool, iconColor: UIColor) {
        self.mode = mode
        let size = CGSize(width: InstrumentControlButton.size, height: InstrumentControlButton.size)
        self.backgroundView.frame = CGRect(origin: CGPoint(), size: size)
        self.backgroundView.update(size: size, cornerRadius: size.width * 0.5, isDark: isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: .immediate)
        let configuration = UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold)
        self.iconView.image = UIImage(systemName: mode == .pause ? "pause.fill" : "music.note", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        self.iconView.tintColor = iconColor
        self.iconView.frame = CGRect(origin: CGPoint(), size: size)
        self.accessibilityLabel = mode == .pause ? "Pause" : "Resume"
    }
}
