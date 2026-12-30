#if canImport(UIKit)
import UIKit

/// A single key. Draws itself in the system keyboard idiom and reports touches
/// to the controller; hit-testing is deliberately generous vertically because
/// thumbs land low.
///
/// On iOS 26+ the key face has the Liquid Glass look — translucent, with a
/// light rim and a soft top highlight — drawn statically rather than with a
/// live `UIGlassEffect` per key. Measured on an iPhone Air (Instruments,
/// Animation Hitches): ~33 live glass keys cost the render server 14–16
/// offscreen passes a frame, which put every frame on screen one refresh
/// later (commit to display 25 ms instead of 16.6 ms) — felt as a slight
/// delay on every key. The static face renders like a flat key. Older
/// systems keep the flat face.
public final class KeyButton: UIControl {
    public let key: Key
    private let label = UILabel()
    private let bg: UIView

    public var isShifted: Bool = false { didSet { updateTitle() } }

    /// A passing caption on the key — the space bar's "allaannarit" — drawn
    /// over the key's own (empty) label and faded away, as the system
    /// keyboard shows its name on the space bar when it appears.
    private var hintLabel: UILabel?

    /// The text shown on the key right now (after shift is applied).
    public var visibleText: String { key.shifted != nil ? key.displayLabel : label.text ?? "" }

    private var isSpecial: Bool { !key.isCharacter && key.action != .space }
    private let theme: KeyTheme
    /// The iOS 27 themes and those built on them: system symbols, solid-looking keys, no shrink.
    private var isIOS: Bool { theme == .ios || theme == .iosGlass || theme == .glow || theme == .erfalasorput || theme == .classic }
    /// Solid iOS 27 keys (the iOS 27 and Glow themes).
    private var isSolidIOS: Bool { theme == .ios || theme == .glow }
    /// The Glow theme's light: a coloured rim and halo over the key face.
    private var glow: UIView?
    /// Either keycap theme: keys that sink rather than shrink.
    private var isKeycaps: Bool { theme == .keycaps || theme == .deepKeycaps }

    /// The gap between keys: how far the face sits inside the control
    /// (see KeyMetrics).
    var faceInset = CGSize(width: 3, height: 5) {
        didSet { if faceInset != oldValue { setNeedsLayout() } }
    }

    public init(key: Key, theme: KeyTheme = .glass) {
        self.key = key
        if #unavailable(iOS 26.0), theme == .glass { self.theme = .flat } else { self.theme = theme }
        if self.theme == .glass {
            bg = GlassFace()
        } else if self.theme == .ios || self.theme == .iosGlass || self.theme == .glow
                    || self.theme == .erfalasorput {
            // one solid face, as on the system keyboard: no rim, no shadow
            // (the flag theme adds an outline, for the keys over the flag)
            let v = UIView()
            v.layer.cornerRadius = 8.5
            v.layer.cornerCurve = .continuous
            if self.theme == .erfalasorput { v.layer.borderWidth = 1.5 }
            bg = v
        } else if self.theme == .classic {
            bg = ClassicFace()
        } else if self.theme == .keycaps || self.theme == .deepKeycaps {
            let face = KeycapFace(depth: self.theme == .deepKeycaps ? KeycapFace.deepDepth : KeycapFace.depth)
            face.accent = key.action == .return
            bg = face
        } else {
            let v = UIView()
            v.layer.cornerRadius = 5
            v.layer.cornerCurve = .continuous
            v.layer.shadowColor = UIColor.black.cgColor
            v.layer.shadowOpacity = 0.28
            v.layer.shadowRadius = 0
            v.layer.shadowOffset = CGSize(width: 0, height: 1)
            bg = v
        }
        super.init(frame: .zero)

        bg.isUserInteractionEnabled = false
        addSubview(bg)
        if self.theme == .glow {
            let g = UIView()
            g.isUserInteractionEnabled = false
            g.layer.cornerRadius = 8.5
            g.layer.cornerCurve = .continuous
            g.layer.borderWidth = 1.5
            g.alpha = 0
            addSubview(g)
            glow = g
        }

        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.isUserInteractionEnabled = false
        addSubview(label)

        updateTitle()
        updateColors()
    }
    public required init?(coder: NSCoder) { fatalError("not used") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        // A small inset gives the visual gap between keys while the control
        // itself stays large, so near-misses still register.
        bg.frame = bounds.insetBy(dx: faceInset.width, dy: faceInset.height)
        // the large iPad return key runs down over the gap left in the row below
        if key.spansTwoRows { bg.frame.size.height += bounds.height }
        glow?.frame = bg.frame
        label.bounds = CGRect(origin: .zero, size: faceFrame.size)
        label.center = CGPoint(x: faceFrame.midX, y: faceFrame.midY)
        if let h = hintLabel, h.transform == .identity { h.frame = faceFrame }
        placeCorner()
    }

    /// The area that counts as this key for touches, in its own coordinates:
    /// its bounds, and the row below too for a key two rows tall.
    public var touchBounds: CGRect {
        key.spansTwoRows ? CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * 2) : bounds
    }

    /// Where the label sits: the key face, or on a keycap its top (the side
    /// shows below it).
    private var faceFrame: CGRect {
        guard let face = bg as? KeycapFace else { return bg.frame }
        var f = bg.frame
        f.size.height -= face.depth
        return f
    }

    /// The label's colour: white on the blue keycap return key.
    private var labelTint: UIColor {
        if theme == .erfalasorput { return isSpecial ? .white : KeyboardColors.flagDarkRed }
        return isKeycaps && key.action == .return ? .white : .label
    }

    /// The language code in the space bar's bottom-right corner ("KL"), as
    /// the system keyboard shows "DA EN" or "IU".
    private var cornerLabel: UILabel?

    private func placeCorner() {
        guard let c = cornerLabel else { return }
        c.sizeToFit()
        c.frame.origin = CGPoint(x: faceFrame.maxX - c.bounds.width - 10,
                                 y: faceFrame.maxY - c.bounds.height - 5)
    }

    /// The system keyboard's arrival: the keyboard's name shows on the space
    /// bar, then shrinks away into the corner, leaving the language code.
    /// Starting to type skips to the end (`endHint`).
    public func showHint(_ text: String, settleTo code: String, hold: TimeInterval = 1.2) {
        let h = hintLabel ?? {
            let l = UILabel()
            l.textAlignment = .center
            l.font = .systemFont(ofSize: 15, weight: .regular)
            l.textColor = .secondaryLabel
            l.isUserInteractionEnabled = false
            addSubview(l)
            hintLabel = l
            return l
        }()
        let c = cornerLabel ?? {
            let l = UILabel()
            l.font = .systemFont(ofSize: 11, weight: .medium)
            l.textColor = .secondaryLabel
            l.isUserInteractionEnabled = false
            addSubview(l)
            cornerLabel = l
            return l
        }()
        c.text = code
        placeCorner()
        h.text = text
        h.frame = faceFrame
        h.layer.removeAllAnimations(); c.layer.removeAllAnimations()
        h.alpha = 0
        h.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        c.alpha = 0
        // toward the corner code's centre, shrinking to its size
        let dx = c.frame.midX - bg.frame.midX, dy = c.frame.midY - bg.frame.midY
        UIView.animate(withDuration: 0.25, delay: 0.1, options: [.curveEaseOut, .allowUserInteraction]) {
            h.alpha = 1
            h.transform = .identity
        } completion: { done in
            guard done else { return }
            UIView.animate(withDuration: 0.45, delay: hold, options: [.curveEaseInOut, .allowUserInteraction]) {
                h.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: 0.35, y: 0.35)
                h.alpha = 0
                c.alpha = 1
            }
        }
    }

    public func endHint() {
        guard let h = hintLabel, h.alpha > 0 || h.layer.animationKeys() != nil else { return }
        h.layer.removeAllAnimations()
        cornerLabel?.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            h.alpha = 0
            self.cornerLabel?.alpha = 1
        }
    }

    /// The system keyboard's symbols, for the iOS 27 theme.
    private var iosSymbol: String? {
        switch key.action {
        case .shift:        return isShifted ? "shift.fill" : "shift"
        case .capsLock:     return isShifted ? "capslock.fill" : "capslock"
        case .backspace:    return "delete.left"
        case .return:       return "return.left"
        case .nextKeyboard: return "globe"
        default:            return nil
        }
    }

    /// Shows another symbol for a moment (the clipboard key's check mark).
    private var flashedSymbol: String?
    func flash(symbol: String) {
        flashedSymbol = symbol
        updateTitle()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.flashedSymbol = nil
            self?.updateTitle()
        }
    }

    private func updateTitle() {
        label.numberOfLines = key.shifted == nil ? 1 : 2
        // "!" over "1": both characters, as on the large iPad keyboard
        if let up = key.shifted {
            let p = NSMutableParagraphStyle()
            p.alignment = .center
            p.lineSpacing = 1
            label.attributedText = NSAttributedString(string: up + "\n" + key.displayLabel, attributes: [
                .font: UIFont.systemFont(ofSize: 17, weight: .regular),
                .foregroundColor: labelTint, .paragraphStyle: p])
            return
        }
        if isIOS, let name = flashedSymbol ?? iosSymbol ?? key.symbol,
           let img = UIImage(systemName: name, withConfiguration:
                                UIImage.SymbolConfiguration(pointSize: 21, weight: .regular)) {
            let a = NSTextAttachment(image: img.withTintColor(labelTint, renderingMode: .alwaysOriginal))
            label.attributedText = NSAttributedString(attachment: a)
            return
        }
        if let name = flashedSymbol ?? key.symbol ?? (key.action == .capsLock ? (isShifted ? "capslock.fill" : "capslock") : nil),
           let img = UIImage(systemName: name, withConfiguration:
                                UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)) {
            let a = NSTextAttachment(image: img.withTintColor(labelTint, renderingMode: .alwaysOriginal))
            label.attributedText = NSAttributedString(attachment: a)
            return
        }
        var text = key.displayLabel
        if key.isCharacter, isShifted { text = text.uppercased() }
        label.text = text
        let big = key.isCharacter || key.action == .space
        label.font = .systemFont(ofSize: big ? 22 : (isIOS ? 18 : 16), weight: .regular)
    }

    private func updateColors() {
        label.textColor = labelTint
        if let face = bg as? GlassFace {
            face.apply(special: isSpecial, traits: traitCollection)
            return
        }
        if theme == .glow { bg.backgroundColor = KeyboardColors.glowKey; return }
        if theme == .classic {
            bg.backgroundColor = isSpecial ? KeyboardColors.classicSpecialKey : KeyboardColors.classicKey
            bg.layer.shadowColor = (isSpecial ? KeyboardColors.classicSpecialEdge : KeyboardColors.classicEdge)
                .resolvedColor(with: traitCollection).cgColor
            return
        }
        if theme == .erfalasorput {
            bg.backgroundColor = isSpecial ? KeyboardColors.flagSpecialKey : KeyboardColors.flagKey
            bg.layer.borderColor = (isSpecial ? UIColor.white : KeyboardColors.flagDarkRed).cgColor
            return
        }
        if isSolidIOS { bg.backgroundColor = KeyboardColors.iosKey; return }
        if theme == .iosGlass { bg.backgroundColor = KeyboardColors.iosGlassKey; return }
        if let face = bg as? KeycapFace { face.special = isSpecial; return }
        bg.backgroundColor = isSpecial ? KeyboardColors.specialKey : KeyboardColors.key
    }

    public override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateColors()
    }

    /// The Glow theme, after an RGB-backlit keyboard: a press switches on a
    /// coloured light under the key. The key stays dark, so the light shows
    /// in the gaps around it and on the edges of its neighbours (the
    /// panel's backlight), and the key itself gets a coloured rim and
    /// letter. Lifting the finger lets it all fade out slowly, so fast typing
    /// leaves a trail of lit keys.
    private weak var backlight: CALayer?

    private func light(_ g: UIView, on: Bool) {
        if on {
            let c = KeyboardColors.glowColors.randomElement() ?? .systemPurple
            g.layer.removeAllAnimations()
            g.layer.borderColor = c.withAlphaComponent(0.9).cgColor
            g.backgroundColor = c.withAlphaComponent(0.12)
            g.alpha = 1
            label.layer.removeAllAnimations()
            label.textColor = c.mixed(with: .white, 0.45)
            backlight?.removeFromSuperlayer()
            var host: UIView? = superview
            while let h = host, !(h is KeyboardPanel) { host = h.superview }
            if let panel = host as? KeyboardPanel {
                backlight = panel.backlight(around: convert(bg.frame, to: panel), color: c)
            }
        } else {
            UIView.animate(withDuration: 1.2, delay: 0.05,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                g.alpha = 0
            }
            UIView.transition(with: label, duration: 1.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.label.textColor = self.labelTint
            }
            if let l = backlight {
                backlight = nil
                CATransaction.begin()
                CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = l.opacity
                fade.toValue = 0
                fade.duration = 1.3
                fade.beginTime = CACurrentMediaTime() + 0.05
                fade.fillMode = .backwards
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                l.opacity = 0
                l.add(fade, forKey: "fade")
                CATransaction.commit()
            }
        }
    }

    public override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            if let g = glow { light(g, on: isHighlighted) }
            // Glass and flat keys press alike — a short dip, no bounce (a key
            // still wobbling after the finger has moved on reads as lag). A
            // fainter press on glass keys read as a slower one.
            UIView.animate(withDuration: isHighlighted ? 0.05 : 0.12,
                           delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                // iOS 27 keys darken without shrinking, as the system's do;
                // keycaps sink instead of shrinking.
                let s: CGFloat = self.isHighlighted && !self.isIOS && !self.isKeycaps ? 0.93 : 1.0
                self.bg.transform = CGAffineTransform(scaleX: s, y: s)
                self.label.transform = self.bg.transform
                if let face = self.bg as? KeycapFace {
                    face.setPressed(self.isHighlighted)
                    self.label.transform = self.isHighlighted
                        ? CGAffineTransform(translationX: 0, y: face.depth) : .identity
                } else if self.theme == .glow {
                    // the key keeps its colour: the glow is the press
                } else if self.theme == .classic {
                    self.bg.backgroundColor = self.isSpecial
                        ? (self.isHighlighted ? KeyboardColors.classicPressedSpecialKey : KeyboardColors.classicSpecialKey)
                        : (self.isHighlighted ? KeyboardColors.classicPressedKey : KeyboardColors.classicKey)
                } else if self.theme == .erfalasorput {
                    self.bg.backgroundColor = self.isSpecial
                        ? (self.isHighlighted ? KeyboardColors.flagPressedSpecialKey : KeyboardColors.flagSpecialKey)
                        : (self.isHighlighted ? KeyboardColors.flagPressedKey : KeyboardColors.flagKey)
                } else if self.theme == .ios {
                    self.bg.backgroundColor = self.isHighlighted ? KeyboardColors.iosPressedKey : KeyboardColors.iosKey
                } else if self.theme == .iosGlass {
                    self.bg.backgroundColor = self.isHighlighted ? KeyboardColors.iosGlassPressedKey : KeyboardColors.iosGlassKey
                } else if let face = self.bg as? GlassFace {
                    face.setPressed(self.isHighlighted)
                } else {
                    self.bg.backgroundColor = self.isHighlighted
                        ? KeyboardColors.pressedKey
                        : (self.isSpecial ? KeyboardColors.specialKey : KeyboardColors.key)
                }
            }
        }
    }
}

/// The Classic key face: one solid colour standing on a crisp 2-point edge.
final class ClassicFace: UIView {
    private static let radius: CGFloat = 7

    init() {
        super.init(frame: .zero)
        layer.cornerRadius = Self.radius
        layer.cornerCurve = .continuous
        layer.shadowOpacity = 1
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 0, height: 2)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // spares Core Animation deriving the shape offscreen each frame
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.radius).cgPath
    }
}

/// The static Liquid Glass key face: a translucent fill, a light rim and a
/// highlight across the top, all plain layers (no blur, no backdrop sampling,
/// no offscreen pass), so it costs what a flat key costs to draw.
final class GlassFace: UIView {
    private let highlight = CAGradientLayer()
    private static let radius: CGFloat = 9

    init() {
        super.init(frame: .zero)
        layer.cornerRadius = Self.radius
        layer.cornerCurve = .continuous
        layer.borderWidth = 2.0 / 3            // a hairline rim on @3x
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 0, height: 1)
        highlight.cornerRadius = Self.radius
        highlight.cornerCurve = .continuous
        highlight.masksToBounds = true
        highlight.startPoint = CGPoint(x: 0.5, y: 0)
        highlight.endPoint = CGPoint(x: 0.5, y: 0.6)
        layer.addSublayer(highlight)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        highlight.frame = bounds
        // A shadow path spares Core Animation from deriving the shape
        // offscreen each frame.
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.radius).cgPath
        CATransaction.commit()
    }

    /// Function keys read a little darker than letter keys, as on the system
    /// keyboard.
    private var fill = UIColor.clear, pressedFill = UIColor.clear

    func apply(special: Bool, traits: UITraitCollection) {
        let dark = traits.userInterfaceStyle == .dark
        fill = dark
            ? UIColor(white: 1, alpha: special ? 0.09 : 0.17)
            : UIColor(white: 1, alpha: special ? 0.30 : 0.62)
        // As dark as a pressed flat key over the keyboard.
        pressedFill = dark ? UIColor(white: 1, alpha: 0.32) : UIColor(white: 0, alpha: 0.22)
        backgroundColor = fill
        layer.borderColor = UIColor(white: 1, alpha: dark ? 0.20 : 0.70).cgColor
        layer.shadowOpacity = dark ? 0.35 : 0.14
        highlight.colors = [UIColor(white: 1, alpha: dark ? 0.14 : 0.45).cgColor,
                            UIColor(white: 1, alpha: 0).cgColor]
    }

    func setPressed(_ on: Bool) { backgroundColor = on ? pressedFill : fill }
}
/// The Keycaps key face: a raised key whose side shows below its top, and
/// which sinks into the keyboard when pressed — the top slides down over the
/// side, as a real keycap does. Two plain views, each drawn once; a press
/// only moves the top (a transform), so it costs no more than a flat key:
/// no masks, no blur, no offscreen pass.
final class KeycapFace: UIView {
    static let radius: CGFloat = 7
    /// How far the key stands up, and so how far it sinks: Keycaps, and the
    /// taller Deep Keycaps.
    static let depth: CGFloat = 3
    static let deepDepth: CGFloat = 7
    let depth: CGFloat
    var special = false { didSet { top.special = special; refresh() } }
    var accent = false { didSet { top.accent = accent; refresh() } }
    private let side = UIView()
    private let top = KeycapTop()

    init(depth: CGFloat) {
        self.depth = depth
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        side.layer.cornerRadius = Self.radius
        side.layer.cornerCurve = .continuous
        side.layer.shadowColor = UIColor.black.cgColor
        // a taller key casts a little more shadow
        side.layer.shadowRadius = depth > 4 ? 2 : 1
        side.layer.shadowOffset = CGSize(width: 0, height: depth > 4 ? 2 : 1)
        addSubview(side)
        addSubview(top)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        side.frame = bounds
        side.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.radius).cgPath
        // bounds and centre, not frame, so a press (a transform) survives layout
        let h = max(0, bounds.height - depth)
        top.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        top.center = CGPoint(x: bounds.midX, y: h / 2)
        CATransaction.commit()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        refresh()
    }

    private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }

    private func refresh() {
        side.backgroundColor = accent ? rgb(0, 82, 178) : dark ? rgb(38, 38, 41) : rgb(160, 163, 172)
        side.layer.shadowOpacity = Float(top.pressed ? 0.3 : 1) * (dark ? 0.45 : 0.2)
        top.setNeedsDisplay()
    }

    /// Call inside an animation block: the top slides down by `depth`.
    func setPressed(_ on: Bool) {
        top.transform = on ? CGAffineTransform(translationX: 0, y: depth) : .identity
        top.pressed = on
        refresh()
    }
}

/// The top of a keycap: a soft vertical gradient and a light top edge.
final class KeycapTop: UIView {
    var special = false
    var accent = false
    var pressed = false { didSet { if pressed != oldValue { setNeedsDisplay() } } }

    init() {
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsDisplay()
    }

    private func gray(_ v: CGFloat) -> CGColor { UIColor(white: v / 255, alpha: 1).cgColor }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        let shape = UIBezierPath(roundedRect: bounds, cornerRadius: KeycapFace.radius)
        let (c0, c1): (CGColor, CGColor)
        if accent {
            c0 = UIColor(red: 28 / 255, green: 140 / 255, blue: 1, alpha: 1).cgColor
            c1 = UIColor(red: 10 / 255, green: 122 / 255, blue: 245 / 255, alpha: 1).cgColor
        } else if dark {
            (c0, c1) = special ? (gray(70), gray(62)) : (gray(80), gray(70))
        } else {
            (c0, c1) = special ? (gray(222), gray(212)) : (gray(255), gray(244))
        }
        ctx.saveGState()
        shape.addClip()
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c0, c1] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: bounds.height), options: [])
        }
        if pressed {
            UIColor(white: 0, alpha: dark ? 0.18 : 0.10).setFill()
            ctx.fill(bounds)
        }
        ctx.restoreGState()

        // the light caught along the top edge
        ctx.saveGState()
        let edge = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: KeycapFace.radius - 0.5)
        ctx.addPath(edge.cgPath)
        ctx.setLineWidth(1)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let a: CGFloat = accent ? 0.35 : dark ? 0.28 : 0.8
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [UIColor(white: 1, alpha: a).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray,
                              locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 6), options: [])
        }
        ctx.restoreGState()
    }
}
#endif

#if canImport(UIKit)
extension UIColor {
    /// This colour moved `amount` (0–1) of the way towards `other`.
    func mixed(with other: UIColor, _ amount: CGFloat) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount, alpha: a1 + (a2 - a1) * amount)
    }
}
#endif
