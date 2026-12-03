import Foundation
import UIKit

/// The guitar's fretboard: six vertical strings on black, low E on the left, over horizontal frets.
///
/// The "keys" it reports are string numbers (0, low E, to 5, high E). What a string sounds is decided by the chord a
/// finger holds on the chat's chord capsule (`heldChord`); with none held the strings ring open. A plucked string blurs
/// as it vibrates: translucent copies of its line bow left and right around it and settle as the note dies. Touch
/// handling (multitouch, strumming by sliding across the strings) is `InstrumentTouchView`'s.
final class GuitarView: InstrumentTouchView {
    private final class StringView: UIView {
        private let restLayer = CAGradientLayer()
        private let restMask = CAShapeLayer()
        private let blurLayers: [CAShapeLayer]
        /// Bow of each copy relative to the vibration amplitude: the copies spread over the string's swing.
        private static let blurOffsets: [CGFloat] = [-1.0, -0.55, 0.55, 1.0]
        let thickness: CGFloat
        let frequencyScale: CGFloat
        private var amplitude: CGFloat = 0.0
        private var phase: CGFloat = 0.0
        private var pluckTime: CFTimeInterval?

        init(thickness: CGFloat, frequencyScale: CGFloat) {
            self.thickness = thickness
            self.frequencyScale = frequencyScale
            self.blurLayers = StringView.blurOffsets.map { _ in CAShapeLayer() }

            super.init(frame: CGRect())

            self.isUserInteractionEnabled = false
            for layer in self.blurLayers {
                layer.fillColor = nil
                layer.strokeColor = UIColor(white: 0.78, alpha: 1.0).cgColor
                layer.lineWidth = thickness
                layer.lineCap = .butt
                layer.opacity = 0.0
                self.layer.addSublayer(layer)
            }
            // A round steel string: dark at its edges, a light line down the middle.
            self.restLayer.colors = [
                UIColor(white: 0.32, alpha: 1.0).cgColor,
                UIColor(white: 0.86, alpha: 1.0).cgColor,
                UIColor(white: 0.55, alpha: 1.0).cgColor,
                UIColor(white: 0.28, alpha: 1.0).cgColor
            ]
            self.restLayer.locations = [0.0, 0.42, 0.62, 1.0]
            self.restLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
            self.restLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
            self.restMask.fillColor = UIColor.white.cgColor
            self.restLayer.mask = self.restMask
            self.layer.addSublayer(self.restLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            self.updatePaths()
        }

        func pluck(at time: CFTimeInterval) {
            self.pluckTime = time
            self.phase = 0.0
        }

        var isVibrating: Bool {
            return self.pluckTime != nil
        }

        private var maxAmplitude: CGFloat {
            return max(1.0, min(self.bounds.width * 0.42, 10.0))
        }

        /// Advances the vibration to `time`; returns whether the string still moves.
        func update(time: CFTimeInterval) -> Bool {
            guard let pluckTime = self.pluckTime else {
                return false
            }
            let elapsed = time - pluckTime
            // The swing dies with the sound: about two seconds on the low E, faster on the thin strings.
            let decay = 1.1 / Double(self.frequencyScale)
            self.amplitude = self.maxAmplitude * CGFloat(exp(-elapsed / decay))
            // A visible shimmer, not the real frequency: the copies breathe a few times a second.
            self.phase = CGFloat(elapsed) * 2.0 * .pi * 7.0 * self.frequencyScale
            if self.amplitude < 0.25 {
                self.amplitude = 0.0
                self.pluckTime = nil
            }
            self.updatePaths()
            return self.pluckTime != nil
        }

        /// The string's centre line, bowed sideways by `offset` in the middle and still at both ends.
        private func bowedPath(offset: CGFloat) -> CGPath {
            let bounds = self.bounds
            let path = CGMutablePath()
            let midX = bounds.midX
            path.move(to: CGPoint(x: midX, y: 0.0))
            path.addQuadCurve(to: CGPoint(x: midX, y: bounds.height), control: CGPoint(x: midX + offset * 2.0, y: bounds.height * 0.5))
            return path
        }

        private func updatePaths() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let bounds = self.bounds
            for layer in self.blurLayers {
                layer.frame = bounds
            }
            let swing = self.amplitude * (0.75 + 0.25 * cos(self.phase))
            // The string itself barely moves: its gradient is a straight band, bowed through its mask.
            let restOffset = swing * 0.15 * sin(self.phase * 1.7)
            self.restLayer.frame = bounds
            self.restMask.frame = bounds
            self.restMask.path = self.bowedPath(offset: restOffset).copy(strokingWithWidth: self.thickness, lineCap: .butt, lineJoin: .round, miterLimit: 1.0)
            // The gradient runs across the string's own width, centred on it.
            let gradientWidth = max(1.0, bounds.width)
            let left = (bounds.midX - self.thickness * 0.5) / gradientWidth
            let right = (bounds.midX + self.thickness * 0.5) / gradientWidth
            self.restLayer.startPoint = CGPoint(x: left, y: 0.5)
            self.restLayer.endPoint = CGPoint(x: right, y: 0.5)
            let strength = Float(self.amplitude / self.maxAmplitude)
            for (index, layer) in self.blurLayers.enumerated() {
                let offset = StringView.blurOffsets[index]
                layer.path = self.bowedPath(offset: swing * offset)
                // The outer copies are the faintest: the string spends least time at the ends of its swing.
                layer.opacity = strength * (abs(offset) > 0.9 ? 0.22 : 0.38)
            }
            CATransaction.commit()
        }
    }

    private let fretsLayer = CAShapeLayer()
    private let stringsContainer = UIView()
    private var stringViews: [StringView] = []
    private var displayLink: CADisplayLink?

    /// The chord held on the capsule, read at each pluck; nil rings the open strings.
    var heldChord: () -> GuitarChord? = { nil }

    /// How far in from each side the outer strings sit, as a fraction of the width (the design's margins).
    private static let sideInsetFraction: CGFloat = 0.125
    private static let fretCount = 5
    private static let maxWideStringSpacing: CGFloat = 62.0

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.backgroundColor = .black

        self.fretsLayer.fillColor = nil
        self.fretsLayer.strokeColor = UIColor(white: 0.2, alpha: 1.0).cgColor
        self.fretsLayer.lineWidth = 4.0
        self.layer.addSublayer(self.fretsLayer)

        self.stringsContainer.isUserInteractionEnabled = false
        self.addSubview(self.stringsContainer)
        for string in 0 ..< 6 {
            let thickness: CGFloat = [4.0, 3.6, 3.2, 2.8, 2.4, 2.0][string]
            let frequencyScale = CGFloat(pow(2.0, Double(GuitarChord.openStrings[string] - 40) / 24.0))
            let view = StringView(thickness: thickness, frequencyScale: frequencyScale)
            self.stringsContainer.addSubview(view)
            self.stringViews.append(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.displayLink?.invalidate()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            self.displayLink?.invalidate()
            self.displayLink = nil
        }
    }

    /// On a wide panel the strings keep about a phone's portrait spacing, gathered in the middle; the frets still run
    /// across the whole width.
    private var stringSpacing: CGFloat {
        let spacing = self.bounds.width * (1.0 - GuitarView.sideInsetFraction * 2.0) / 5.0
        return self.isWideLayout ? min(spacing, GuitarView.maxWideStringSpacing) : spacing
    }

    private func stringCenterX(_ string: Int) -> CGFloat {
        return floor(self.bounds.width * 0.5 - self.stringSpacing * 2.5) + CGFloat(string) * self.stringSpacing
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = self.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.fretsLayer.frame = bounds
        let frets = CGMutablePath()
        // Frets are spaced over the play area; one more sits under the chat's rounded edge, showing in its corners.
        let area = self.playArea
        let fretSpacing = area.height / CGFloat(GuitarView.fretCount)
        for index in 0 ... GuitarView.fretCount {
            let y = floor(area.minY + CGFloat(index) * fretSpacing - fretSpacing * 0.5)
            if y < 0.0 {
                continue
            }
            frets.move(to: CGPoint(x: 0.0, y: y))
            frets.addLine(to: CGPoint(x: bounds.width, y: y))
        }
        self.fretsLayer.path = frets
        CATransaction.commit()

        self.stringsContainer.frame = bounds
        let bandWidth = self.stringSpacing
        for (index, view) in self.stringViews.enumerated() {
            // Each string's view spans its band, so the swing has room.
            view.frame = CGRect(x: self.stringCenterX(index) - bandWidth * 0.5, y: 0.0, width: bandWidth, height: bounds.height)
        }
    }

    /// The string under a point: each string owns the band around it, the outer ones reach the edges.
    override func pitch(at point: CGPoint) -> Int? {
        if !self.bounds.contains(point) {
            return nil
        }
        let spacing = self.stringSpacing
        if spacing <= 0.0 {
            return nil
        }
        let index = Int(((point.x - self.stringCenterX(0)) / spacing).rounded())
        return max(0, min(5, index))
    }

    /// What a string plays now: the held chord's note on it (nil when the chord mutes it), or the open string.
    func soundingPitch(string: Int) -> Int? {
        guard string >= 0, string < 6 else {
            return nil
        }
        if let chord = self.heldChord() {
            return chord.pitch(string: string)
        }
        return GuitarChord.openStrings[string]
    }

    override func setHighlighted(_ highlighted: Bool, pitch: Int) {
        // A string vibrates when plucked and rings on after the finger leaves; one the held chord mutes shakes too, it
        // only stays silent.
        guard highlighted, pitch >= 0, pitch < self.stringViews.count else {
            return
        }
        self.stringViews[pitch].pluck(at: CACurrentMediaTime())
        self.startDisplayLinkIfNeeded()
    }

    private func startDisplayLinkIfNeeded() {
        if self.displayLink != nil || self.window == nil {
            return
        }
        let displayLink = CADisplayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.tick))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    fileprivate func displayLinkTick() {
        let time = CACurrentMediaTime()
        var anyMoving = false
        for view in self.stringViews where view.isVibrating {
            if view.update(time: time) {
                anyMoving = true
            }
        }
        if !anyMoving {
            self.displayLink?.invalidate()
            self.displayLink = nil
        }
    }

    /// Holds the view weakly, so the display link (which retains its target) does not keep the view alive.
    private final class DisplayLinkTarget: NSObject {
        weak var view: GuitarView?

        init(_ view: GuitarView) {
            self.view = view
        }

        @objc func tick() {
            self.view?.displayLinkTick()
        }
    }
}
