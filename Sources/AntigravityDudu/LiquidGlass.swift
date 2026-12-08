import AppKit
import Foundation

/// Apple Liquid Glass 容器封装：macOS 26+ 使用原生 `NSGlassEffectView`，低版本回退为高透毛玻璃 + 镜面高光描边
public final class LiquidGlassSurface {
    public let hostView: NSView
    public let contentView: NSView
    public let usesNativeLiquidGlass: Bool

    private let cornerRadiusCallback: (CGFloat) -> Void

    public init(
        cornerRadius: CGFloat,
        interactive: Bool = false,
        fallbackMaterial: NSVisualEffectView.Material = .popover,
        usesAutoLayoutContent: Bool = true
    ) {
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.clear.cgColor

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.tintColor = nil
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = interactive
            }
            glass.contentView = content
            if usesAutoLayoutContent {
                content.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    content.topAnchor.constraint(equalTo: glass.topAnchor),
                    content.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
                    content.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
                    content.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
                ])
            } else {
                content.frame = glass.bounds
                content.autoresizingMask = [.width, .height]
            }
            self.hostView = glass
            self.contentView = content
            self.usesNativeLiquidGlass = true
            self.cornerRadiusCallback = { radius in
                glass.cornerRadius = radius
            }
        } else {
            let fallback = FallbackGlassView()
            fallback.material = fallbackMaterial
            fallback.blendingMode = .behindWindow
            fallback.state = .active
            fallback.wantsLayer = true
            fallback.layer?.cornerRadius = cornerRadius
            fallback.layer?.masksToBounds = true
            fallback.layer?.borderWidth = 0.75
            fallback.updateSpecularBorder()
            fallback.addSubview(content)
            if usesAutoLayoutContent {
                content.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    content.topAnchor.constraint(equalTo: fallback.topAnchor),
                    content.bottomAnchor.constraint(equalTo: fallback.bottomAnchor),
                    content.leadingAnchor.constraint(equalTo: fallback.leadingAnchor),
                    content.trailingAnchor.constraint(equalTo: fallback.trailingAnchor),
                ])
            } else {
                content.frame = fallback.bounds
                content.autoresizingMask = [.width, .height]
            }
            self.hostView = fallback
            self.contentView = content
            self.usesNativeLiquidGlass = false
            self.cornerRadiusCallback = { radius in
                fallback.layer?.cornerRadius = radius
            }
        }
    }

    public func setCornerRadius(_ radius: CGFloat) {
        cornerRadiusCallback(radius)
    }
}

private final class FallbackGlassView: NSVisualEffectView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSpecularBorder()
    }

    func updateSpecularBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.borderColor = NSColor.white.withAlphaComponent(isDark ? 0.28 : 0.55).cgColor
        }
    }
}
