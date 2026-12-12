import AppKit
import CqlbCore

extension Config.Appearance.AccentColor {
    package var nsColor: NSColor {
        switch self {
        case .red:    return .systemRed
        case .orange: return .systemOrange
        case .green:  return .systemGreen
        case .blue:   return .systemBlue
        case .purple: return .systemPurple
        case .teal:   return .systemTeal
        }
    }
}

/// Rounded translucent backing for the panel. `content` hosts the highlight
/// and the candidate view, in a flipped (top-left origin) coordinate space.
package final class CandidatePanelView: NSView {
    private let content = FlippedView()
    private let highlight = HighlightView()
    private let candidates = CandidateView(frame: .zero)

    package var onSelect: ((Int) -> Void)? {
        get { candidates.onSelect }
        set { candidates.onSelect = newValue }
    }

    private var effectView: NSVisualEffectView?
    private var glassView: NSView?
    private let border = FlowingBorderView()

    private var cornerRadius: CGFloat = 14
    private var maskedSize: NSSize = .zero
    private var maskedRadius: CGFloat = -1
    private struct Style: Equatable {
        let accent: Config.Appearance.AccentColor
        let glow: Bool
        let appearance: NSAppearance.Name
        let panelRadius: CGFloat
        let itemRadius: CGFloat
    }
    private var style: Style?

    package override init(frame: NSRect) {
        super.init(frame: frame)
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        candidates.frame = content.bounds
        candidates.autoresizingMask = [.width, .height]
        content.addSubview(highlight)
        content.addSubview(candidates)

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.autoresizingMask = [.width, .height]
            glass.contentView = content
            addSubview(glass)
            glassView = glass
        } else {
            let vfx = NSVisualEffectView(frame: bounds)
            vfx.material = .menu
            vfx.blendingMode = .behindWindow
            vfx.state = .active
            vfx.autoresizingMask = [.width, .height]
            vfx.addSubview(content)
            addSubview(vfx)
            effectView = vfx
        }

        border.frame = bounds
        border.autoresizingMask = [.width, .height]
        addSubview(border)
        applyCornerRadius()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// SwiftUI may ask about several widths before choosing one. Measuring
    /// another proposal must not change the item frames on the live panel.
    package static func measure(state: EngineState, appearance: Config.Appearance,
                                maxWidth: CGFloat) -> NSSize {
        let probe = CandidateView(frame: .zero)
        probe.update(state: state, appearance: appearance, maxWidth: maxWidth)
        return probe.layout.size
    }

    /// Settings and the IMK panel use the same measurement, drawing and hit areas.
    @discardableResult
    package func update(state: EngineState, appearance: Config.Appearance,
                        maxWidth: CGFloat, animated: Bool = false) -> NSSize {
        let moved = candidates.update(state: state, appearance: appearance, maxWidth: maxWidth)
        let layout = candidates.layout
        // Setting the glass tint and rebuilding gradient layers both cause
        // extra compositing work, even when the colors haven't changed.
        let next = Style(accent: appearance.accentColor, glow: appearance.glow,
                         appearance: effectiveAppearance.name, panelRadius: layout.panelRadius,
                         itemRadius: layout.itemRadius)
        if style != next {
            style = next
            let accent = next.accent.nsColor
            configure(cornerRadius: next.panelRadius, accent: accent, glow: next.glow,
                      appearance: effectiveAppearance)
            highlight.configure(cornerRadius: next.itemRadius, accent: accent, glow: next.glow,
                                appearance: effectiveAppearance)
        }
        highlight.set(frame: layout.highlightRect, animated: animated && moved)
        return layout.size
    }

    private func configure(cornerRadius: CGFloat, accent: NSColor, glow: Bool, appearance: NSAppearance) {
        self.cornerRadius = cornerRadius
        applyCornerRadius()
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            // A faint accent tint on the glass ties the panel to the theme.
            glass.tintColor = glow ? accent.withAlphaComponent(0.10) : nil
        }
        border.configure(cornerRadius: cornerRadius, accent: accent, enabled: glow, appearance: appearance)
    }

    package func setAnimating(_ animating: Bool) {
        border.setAnimating(animating)
    }

    package override func layout() {
        super.layout()
        applyCornerRadius()
    }

    private func applyCornerRadius() {
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            if glass.cornerRadius != cornerRadius { glass.cornerRadius = cornerRadius }
            return
        }
        // The settings host starts at zero size until SwiftUI assigns a frame.
        guard let effectView, !bounds.isEmpty,
              bounds.size != maskedSize || cornerRadius != maskedRadius else { return }
        maskedSize = bounds.size
        maskedRadius = cornerRadius
        let radius = cornerRadius
        let image = NSImage(size: bounds.size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        effectView.maskImage = image
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension NSColor {
    /// The same color with its hue rotated by `degrees`. Resolve dynamic
    /// system colors under the intended appearance before calling.
    func hueShifted(by degrees: CGFloat) -> NSColor {
        guard let c = usingColorSpace(.sRGB) else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var shifted = (h + degrees / 360).truncatingRemainder(dividingBy: 1)
        if shifted < 0 { shifted += 1 }
        return NSColor(hue: shifted, saturation: s, brightness: b, alpha: a)
    }
}

// MARK: - Flowing border

/// A band of accent-colored light travelling around the panel's edge.
///
/// Structure: a conic gradient (mostly transparent, with two lit arcs)
/// rotates inside a layer whose mask is the panel's stroked outline, so only
/// the 1.5pt rim shows the moving light. The rotation runs only while the
/// panel is visible.
private final class FlowingBorderView: NSView {
    private let spinner = CAGradientLayer()
    private let outline = CAShapeLayer()
    private var radius: CGFloat = 14
    private var animating = false
    private var enabled = true

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        spinner.type = .conic
        spinner.startPoint = CGPoint(x: 0.5, y: 0.5)
        spinner.endPoint = CGPoint(x: 0.5, y: 0)
        spinner.locations = [0, 0.10, 0.18, 0.28, 0.42, 0.60, 0.72, 0.86, 1]
        outline.fillColor = nil
        outline.strokeColor = NSColor.black.cgColor
        outline.lineWidth = 1.5
        layer?.addSublayer(spinner)
        layer?.mask = outline
    }

    required init?(coder: NSCoder) { fatalError() }

    // Decorative only.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(cornerRadius: CGFloat, accent: NSColor, enabled: Bool, appearance: NSAppearance) {
        radius = cornerRadius
        self.enabled = enabled
        isHidden = !enabled
        updateAnimation()
        guard enabled else { return }
        appearance.performAsCurrentDrawingAppearance {
            let clear = accent.withAlphaComponent(0).cgColor
            let bright = (accent.blended(withFraction: 0.65, of: .white) ?? accent).cgColor
            spinner.colors = [
                clear,
                accent.cgColor,
                bright,
                accent.hueShifted(by: 45).cgColor,
                clear,
                clear,
                accent.hueShifted(by: -40).withAlphaComponent(0.8).cgColor,
                clear,
                clear,
            ]
        }
        needsLayout = true
    }

    func setAnimating(_ animating: Bool) {
        self.animating = animating
        updateAnimation()
    }

    override func layout() {
        super.layout()
        guard enabled else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = bounds
        outline.frame = b
        let inset = b.insetBy(dx: 0.75, dy: 0.75)
        // CGPath traps if the corner radius exceeds half the shorter side.
        let r = max(0, min(radius - 0.75, min(inset.width, inset.height) / 2 - 0.01))
        outline.path = CGPath(roundedRect: inset, cornerWidth: r, cornerHeight: r, transform: nil)
        // Square large enough to cover the panel at any rotation angle.
        let d = hypot(b.width, b.height)
        spinner.bounds = CGRect(x: 0, y: 0, width: d, height: d)
        spinner.position = CGPoint(x: b.midX, y: b.midY)
        CATransaction.commit()
    }

    private func updateAnimation() {
        let key = "spin"
        if animating && enabled {
            guard spinner.animation(forKey: key) == nil else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 4.5
            spin.repeatCount = .infinity
            spinner.add(spin, forKey: key)
        } else {
            spinner.removeAnimation(forKey: key)
        }
    }
}

// MARK: - Highlight

/// Gradient pill behind the highlighted candidate, with an optional glow.
///
/// The view's backing layer is unclipped and carries the glow (a layer
/// shadow, derived from the pill sublayer's shape); the gradient lives in a
/// clipped sublayer that tracks the view's bounds. Animating the view's
/// frame therefore slides and resizes pill and glow together.
private final class HighlightView: NSView {
    private let pill = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        pill.startPoint = CGPoint(x: 0, y: 0.5)
        pill.endPoint = CGPoint(x: 1, y: 0.5)
        pill.masksToBounds = true
        pill.cornerCurve = .continuous
        pill.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        pill.frame = bounds
        layer?.addSublayer(pill)
    }

    required init?(coder: NSCoder) { fatalError() }

    // Purely decorative: clicks go to the candidate view.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        pill.frame = bounds
    }

    func configure(cornerRadius: CGFloat, accent: NSColor, glow: Bool, appearance: NSAppearance) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        appearance.performAsCurrentDrawingAppearance {
            if glow {
                // Two-hue sweep: accent into its neighbouring hue.
                pill.colors = [accent.cgColor, accent.hueShifted(by: 38).cgColor]
            } else {
                let light = (accent.blended(withFraction: 0.18, of: .white) ?? accent).cgColor
                pill.colors = [light, accent.cgColor]
            }
            layer.shadowColor = accent.cgColor
        }
        pill.cornerRadius = cornerRadius
        layer.shadowOpacity = glow ? 0.65 : 0
        layer.shadowRadius = 7
        layer.shadowOffset = .zero
        CATransaction.commit()
    }

    func set(frame: NSRect, animated: Bool) {
        if isHidden != frame.isEmpty { isHidden = frame.isEmpty }
        guard !frame.isEmpty, self.frame != frame else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.08
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1.0)
                ctx.allowsImplicitAnimation = true
                self.animator().frame = frame
                self.pill.frame = CGRect(origin: .zero, size: frame.size)
            }
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.frame = frame
            pill.frame = CGRect(origin: .zero, size: frame.size)
            CATransaction.commit()
        }
    }
}
