import Foundation
import UIKit

/// The drum kit: eight round pads on black, laid out as in the design. Cream pads are drums, bronze pads are cymbals.
/// Pads overlap and run past the edges; a touch goes to the topmost pad under it. Touch handling is
/// `InstrumentTouchView`'s.
final class DrumPadsView: InstrumentTouchView {
    private struct PadSpec {
        let drum: DrumSynth.Drum
        /// Centre as fractions of the view's width and height; radius as a fraction of its width, so pads stay round.
        let center: CGPoint
        let radius: CGFloat
        let isCymbal: Bool
        let hasRings: Bool
    }

    /// Bottom to top: later pads lie over earlier ones.
    private static let specs: [PadSpec] = [
        PadSpec(drum: .crash, center: CGPoint(x: 0.136, y: 0.061), radius: 0.185, isCymbal: true, hasRings: false),
        PadSpec(drum: .ride, center: CGPoint(x: 0.883, y: 0.361), radius: 0.174, isCymbal: true, hasRings: false),
        PadSpec(drum: .snare, center: CGPoint(x: 0.074, y: 0.510), radius: 0.133, isCymbal: false, hasRings: false),
        PadSpec(drum: .highTom, center: CGPoint(x: 0.324, y: 0.310), radius: 0.130, isCymbal: false, hasRings: false),
        PadSpec(drum: .lowTom, center: CGPoint(x: 0.617, y: 0.310), radius: 0.130, isCymbal: false, hasRings: false),
        PadSpec(drum: .hiHat, center: CGPoint(x: 0.807, y: 0.072), radius: 0.133, isCymbal: true, hasRings: true),
        PadSpec(drum: .kick, center: CGPoint(x: 0.457, y: 0.946), radius: 0.326, isCymbal: false, hasRings: false),
        PadSpec(drum: .crash2, center: CGPoint(x: 0.853, y: 0.841), radius: 0.266, isCymbal: true, hasRings: false)
    ]

    /// A wide panel (a phone in landscape): the same pads in a staggered row across the width. Centres are fractions of
    /// the width and height, radii fractions of the height, so the pads stay as round and as large as the panel's height
    /// allows instead of stretching with the width. Same drums; later pads lie over earlier ones.
    private static let wideSpecs: [PadSpec] = [
        PadSpec(drum: .crash, center: CGPoint(x: 0.075, y: 0.30), radius: 0.44, isCymbal: true, hasRings: false),
        PadSpec(drum: .ride, center: CGPoint(x: 0.835, y: 0.32), radius: 0.42, isCymbal: true, hasRings: false),
        PadSpec(drum: .snare, center: CGPoint(x: 0.215, y: 0.66), radius: 0.36, isCymbal: false, hasRings: false),
        PadSpec(drum: .highTom, center: CGPoint(x: 0.345, y: 0.32), radius: 0.33, isCymbal: false, hasRings: false),
        PadSpec(drum: .lowTom, center: CGPoint(x: 0.705, y: 0.62), radius: 0.33, isCymbal: false, hasRings: false),
        PadSpec(drum: .hiHat, center: CGPoint(x: 0.95, y: 0.74), radius: 0.36, isCymbal: true, hasRings: true),
        PadSpec(drum: .kick, center: CGPoint(x: 0.52, y: 0.56), radius: 0.52, isCymbal: false, hasRings: false),
        PadSpec(drum: .crash2, center: CGPoint(x: 0.06, y: 0.86), radius: 0.30, isCymbal: true, hasRings: false)
    ]

    private var currentSpecs: [PadSpec] {
        return self.isWideLayout ? DrumPadsView.wideSpecs : DrumPadsView.specs
    }

    private final class PadView: UIView {
        private let gradientLayer = CAGradientLayer()
        private let ringsLayer = CAShapeLayer()
        private let centerDotLayer = CAShapeLayer()
        private let highlightLayer = CALayer()
        let isCymbal: Bool
        let hasRings: Bool

        init(isCymbal: Bool, hasRings: Bool) {
            self.isCymbal = isCymbal
            self.hasRings = hasRings

            super.init(frame: CGRect())

            self.isUserInteractionEnabled = false
            self.clipsToBounds = true

            if isCymbal {
                self.gradientLayer.type = .conic
                self.gradientLayer.colors = [
                    UIColor(red: 0.80, green: 0.55, blue: 0.36, alpha: 1.0).cgColor,
                    UIColor(red: 0.60, green: 0.38, blue: 0.25, alpha: 1.0).cgColor,
                    UIColor(red: 0.86, green: 0.61, blue: 0.41, alpha: 1.0).cgColor,
                    UIColor(red: 0.64, green: 0.41, blue: 0.27, alpha: 1.0).cgColor,
                    UIColor(red: 0.80, green: 0.55, blue: 0.36, alpha: 1.0).cgColor
                ]
                self.gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
                self.gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
            } else {
                self.gradientLayer.type = .radial
                self.gradientLayer.colors = [
                    UIColor(red: 0.90, green: 0.82, blue: 0.64, alpha: 1.0).cgColor,
                    UIColor(red: 0.98, green: 0.96, blue: 0.92, alpha: 1.0).cgColor,
                    UIColor(red: 0.94, green: 0.92, blue: 0.89, alpha: 1.0).cgColor
                ]
                self.gradientLayer.locations = [0.0, 0.55, 1.0]
                self.gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
                self.gradientLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
            }
            self.layer.addSublayer(self.gradientLayer)

            if hasRings {
                self.ringsLayer.fillColor = nil
                self.ringsLayer.strokeColor = UIColor(red: 0.45, green: 0.27, blue: 0.16, alpha: 0.35).cgColor
                self.ringsLayer.lineWidth = 1.0
                self.layer.addSublayer(self.ringsLayer)
            }
            if isCymbal {
                self.centerDotLayer.fillColor = UIColor.black.cgColor
                self.layer.addSublayer(self.centerDotLayer)
            }

            // A struck pad flashes: bronze lightens, but the near-white drum heads would not show a white flash, so they
            // darken instead.
            self.highlightLayer.backgroundColor = isCymbal ? UIColor.white.cgColor : UIColor(red: 0.45, green: 0.32, blue: 0.16, alpha: 1.0).cgColor
            self.highlightLayer.opacity = 0.0
            self.layer.addSublayer(self.highlightLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()

            let bounds = self.bounds
            self.layer.cornerRadius = bounds.width * 0.5
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.gradientLayer.frame = bounds
            self.highlightLayer.frame = bounds
            if self.hasRings {
                let path = CGMutablePath()
                let center = CGPoint(x: bounds.midX, y: bounds.midY)
                var radius = bounds.width * 0.5 * 0.92
                while radius > bounds.width * 0.14 {
                    path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2.0, height: radius * 2.0))
                    radius -= max(3.0, bounds.width * 0.035)
                }
                self.ringsLayer.frame = bounds
                self.ringsLayer.path = path
            }
            if self.isCymbal {
                let dotRadius = max(4.0, bounds.width * 0.085)
                self.centerDotLayer.frame = bounds
                self.centerDotLayer.path = CGPath(ellipseIn: CGRect(x: bounds.midX - dotRadius, y: bounds.midY - dotRadius, width: dotRadius * 2.0, height: dotRadius * 2.0), transform: nil)
            }
            CATransaction.commit()
        }

        func setHighlighted(_ highlighted: Bool) {
            if highlighted {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.highlightLayer.opacity = self.isCymbal ? 0.28 : 0.22
                self.layer.transform = CATransform3DMakeScale(0.96, 0.96, 1.0)
                CATransaction.commit()
            } else {
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.22)
                self.highlightLayer.opacity = 0.0
                self.layer.transform = CATransform3DIdentity
                CATransaction.commit()
            }
        }
    }

    private var padViews: [DrumSynth.Drum: PadView] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.backgroundColor = .black
        self.clipsToBounds = true

        for spec in DrumPadsView.specs {
            let padView = PadView(isCymbal: spec.isCymbal, hasRings: spec.hasRings)
            self.addSubview(padView)
            self.padViews[spec.drum] = padView
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// A pad's circle, placed by fractions of the play area (what the panel shows); pads near its top run on under
    /// the chat's rounded edge.
    private func padCircle(_ spec: PadSpec) -> (center: CGPoint, radius: CGFloat) {
        let area = self.playArea
        let radius = spec.radius * (self.isWideLayout ? area.height : area.width)
        return (CGPoint(x: area.minX + spec.center.x * area.width, y: area.minY + spec.center.y * area.height), radius)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        // Stacking follows the layout's order, below zero so the panel's lock overlay (a subview too) stays on top.
        let specs = self.currentSpecs
        for (index, spec) in specs.enumerated() {
            self.padViews[spec.drum]?.layer.zPosition = CGFloat(index - specs.count)
        }
        for spec in self.currentSpecs {
            guard let padView = self.padViews[spec.drum] else {
                continue
            }
            let (center, radius) = self.padCircle(spec)
            // Set through bounds and center, so the press scale (a transform) does not distort the frame.
            padView.bounds = CGRect(x: 0.0, y: 0.0, width: radius * 2.0, height: radius * 2.0)
            padView.center = center
        }
    }

    override func pitch(at point: CGPoint) -> Int? {
        if !self.bounds.contains(point) {
            return nil
        }
        for spec in self.currentSpecs.reversed() {
            let (center, radius) = self.padCircle(spec)
            let dx = point.x - center.x
            let dy = point.y - center.y
            if dx * dx + dy * dy <= radius * radius {
                return spec.drum.rawValue
            }
        }
        return nil
    }

    override func setHighlighted(_ highlighted: Bool, pitch: Int) {
        guard let drum = DrumSynth.Drum(rawValue: pitch), let padView = self.padViews[drum] else {
            return
        }
        padView.setHighlighted(highlighted)
    }
}
