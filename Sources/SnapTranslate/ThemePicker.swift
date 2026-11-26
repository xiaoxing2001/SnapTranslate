import AppKit
import Foundation

// MARK: - Panel background

/// 结果面板的背景：底层毛玻璃，上层主题色。
///
/// 窗口本身是透明的，由这个视图铺满整个窗口（含标题栏）绘制背景，
/// 这样不透明度和模糊才能同时作用于标题栏和内容区，看起来是一整块。
final class PanelBackgroundView: NSView {
    private let effectView = NSVisualEffectView()
    private let tintView = TintView()

    /// 主题背景色，不含透明度。可以是随系统外观变化的动态颜色。
    var fillColor: NSColor {
        get { tintView.color }
        set { tintView.color = newValue }
    }

    var fillOpacity: CGFloat {
        get { tintView.opacity }
        set { tintView.opacity = newValue }
    }

    var blursBehindWindow = false {
        didSet { effectView.isHidden = !blursBehindWindow }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        effectView.material = .popover
        effectView.blendingMode = .behindWindow
        // 面板常常不是 key window，默认的 followsWindowActiveState 会让模糊在失焦时变成灰底
        effectView.state = .active
        effectView.isHidden = true
        for view in [effectView, tintView] as [NSView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 用 updateLayer 而不是直接设 layer 颜色：外观变化时 AppKit 会重新调用它，
    /// 动态颜色（如跟随系统时的 windowBackgroundColor）因此能随浅色/深色自动更新。
    private final class TintView: NSView {
        var color: NSColor = .windowBackgroundColor {
            didSet { needsDisplay = true }
        }

        var opacity: CGFloat = 1 {
            didSet { needsDisplay = true }
        }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var wantsUpdateLayer: Bool { true }

        /// 必须在视图自己的外观下解析颜色。动态颜色一旦在别处套上 withAlphaComponent，
        /// 就会固定成当时的外观：系统切到深色后背景仍是浅灰，配上白字完全看不清。
        override func updateLayer() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor = color.withAlphaComponent(opacity).cgColor
            }
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }
    }
}

// MARK: - Theme swatch

/// 主题色块：用该主题的背景色和文字色画出「文A」预览，当前主题外加强调色描边。
final class ThemeSwatchButton: NSButton {
    let theme: RenderTheme
    /// 自定义主题的色块随用户选的颜色变化，由外部更新
    var palette: ThemePalette? {
        didSet { updateAppearance() }
    }

    var isCurrent = false {
        didSet { updateAppearance() }
    }

    init(theme: RenderTheme) {
        self.theme = theme
        palette = theme.presetPalette
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageAbove
        imageScaling = .scaleNone
        toolTip = theme.displayName
        setButtonType(.momentaryChange)
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateAppearance() {
        image = Self.swatchImage(palette: palette, isCurrent: isCurrent)
        attributedTitle = NSAttributedString(string: theme.displayName, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: isCurrent ? .semibold : .regular),
            .foregroundColor: isCurrent ? NSColor.labelColor : NSColor.secondaryLabelColor,
        ])
    }

    /// drawingHandler 在每次绘制时调用，强调色和分隔线颜色会按当时的系统外观解析
    private static func swatchImage(palette: ThemePalette?, isCurrent: Bool) -> NSImage {
        NSImage(size: NSSize(width: 56, height: 40), flipped: false) { rect in
            let swatch = rect.insetBy(dx: 4, dy: 4)
            let shape = NSBezierPath(roundedRect: swatch, xRadius: 7, yRadius: 7)

            if let palette {
                palette.background.nsColor.setFill()
                shape.fill()
                drawGlyph("文A", color: palette.text.nsColor, at: NSPoint(x: swatch.midX, y: swatch.midY))
            } else {
                // 跟随系统：左上浅色、右下深色的对角分割
                let light = NSColor.white
                let dark = NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1)
                NSGraphicsContext.saveGraphicsState()
                shape.addClip()
                light.setFill()
                swatch.fill()
                let lower = NSBezierPath()
                lower.move(to: NSPoint(x: swatch.maxX, y: swatch.maxY))
                lower.line(to: NSPoint(x: swatch.maxX, y: swatch.minY))
                lower.line(to: NSPoint(x: swatch.minX, y: swatch.minY))
                lower.close()
                dark.setFill()
                lower.fill()
                NSGraphicsContext.restoreGraphicsState()
                drawGlyph("文", color: dark, at: NSPoint(x: swatch.minX + swatch.width * 0.3, y: swatch.minY + swatch.height * 0.66))
                drawGlyph("A", color: light, at: NSPoint(x: swatch.minX + swatch.width * 0.72, y: swatch.minY + swatch.height * 0.32))
            }

            // 细边框，白色色块在浅色背景上也能看出轮廓
            NSColor.separatorColor.setStroke()
            shape.lineWidth = 1
            shape.stroke()

            if isCurrent {
                let ring = NSBezierPath(roundedRect: rect.insetBy(dx: 1.25, dy: 1.25), xRadius: 9.5, yRadius: 9.5)
                ring.lineWidth = 2.5
                NSColor.controlAccentColor.setStroke()
                ring.stroke()
            }
            return true
        }
    }

    private static func drawGlyph(_ text: String, color: NSColor, at center: NSPoint) {
        let string = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: color,
        ])
        let size = string.size()
        string.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
    }
}

// MARK: - Theme picker

/// 背景与配色的弹出面板：主题色块、自定义颜色、不透明度和毛玻璃开关。
/// 所有修改即时生效，通过 `onChange` 交给结果面板应用并保存。
@MainActor
final class ThemePickerViewController: NSViewController {
    var onChange: ((BackgroundStyle) -> Void)?
    private var background: BackgroundStyle

    private var swatches: [ThemeSwatchButton] = []
    private let backgroundWell = NSColorWell()
    private let textWell = NSColorWell()
    private let opacitySlider = NSSlider(
        value: 1,
        minValue: Double(BackgroundStyle.opacityRange.lowerBound),
        maxValue: Double(BackgroundStyle.opacityRange.upperBound),
        target: nil,
        action: nil
    )
    private let opacityLabel = NSTextField(labelWithString: "")
    private let blurCheckbox = NSButton(checkboxWithTitle: "毛玻璃", target: nil, action: nil)

    private static let swatchesPerRow = 5

    init(background: BackgroundStyle) {
        self.background = background
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 弹出前同步一次，面板里的状态可能已在别处变化
    func update(background: BackgroundStyle) {
        self.background = background
        if isViewLoaded { refresh() }
    }

    override func loadView() {
        let root = NSView()

        swatches = RenderTheme.allCases.map { theme in
            let swatch = ThemeSwatchButton(theme: theme)
            swatch.target = self
            swatch.action = #selector(themeChosen(_:))
            return swatch
        }
        let rows = stride(from: 0, to: swatches.count, by: Self.swatchesPerRow).map {
            Array(swatches[$0 ..< min($0 + Self.swatchesPerRow, swatches.count)]) as [NSView]
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 8
        grid.columnSpacing = 4

        for well in [backgroundWell, textWell] {
            well.target = self
            well.action = #selector(customColorChanged(_:))
            well.translatesAutoresizingMaskIntoConstraints = false
            well.widthAnchor.constraint(equalToConstant: 44).isActive = true
            well.heightAnchor.constraint(equalToConstant: 22).isActive = true
        }
        backgroundWell.toolTip = "自定义背景色"
        textWell.toolTip = "自定义文字色"
        let customRow = NSStackView(views: [
            Self.rowLabel("自定义"),
            Self.hintLabel("背景"), backgroundWell,
            Self.hintLabel("文字"), textWell,
        ])
        customRow.spacing = 6
        customRow.setCustomSpacing(12, after: backgroundWell)

        opacitySlider.target = self
        opacitySlider.action = #selector(opacityChanged)
        opacitySlider.isContinuous = true
        opacitySlider.controlSize = .small
        opacitySlider.translatesAutoresizingMaskIntoConstraints = false
        opacitySlider.widthAnchor.constraint(equalToConstant: 170).isActive = true
        opacityLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        opacityLabel.textColor = .secondaryLabelColor
        opacityLabel.alignment = .right
        opacityLabel.widthAnchor.constraint(equalToConstant: 36).isActive = true
        let opacityRow = NSStackView(views: [Self.rowLabel("不透明度"), opacitySlider, opacityLabel])
        opacityRow.spacing = 6

        blurCheckbox.target = self
        blurCheckbox.action = #selector(blurToggled)
        blurCheckbox.font = .systemFont(ofSize: 12)
        blurCheckbox.toolTip = "不透明度低于 100% 时，模糊面板背后的内容，减少干扰"
        let resetButton = NSButton(title: "恢复默认", target: self, action: #selector(resetToDefault))
        resetButton.bezelStyle = .inline
        resetButton.controlSize = .small
        resetButton.toolTip = "恢复为跟随系统、完全不透明；自定义颜色会保留"
        let footer = NSStackView(views: [Self.rowLabel(""), blurCheckbox, NSView(), resetButton])
        footer.spacing = 6

        let separator = NSBox()
        separator.boxType = .separator

        let stack = NSStackView(views: [
            Self.sectionLabel("背景主题"), grid, separator, customRow, opacityRow, footer,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.setCustomSpacing(6, after: stack.arrangedSubviews[0])
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            separator.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        view = root
        // 颜色面板只用来选不透明的颜色，透明度由滑块统一控制
        NSColorPanel.shared.showsAlpha = false
        refresh()
    }

    private func refresh() {
        for swatch in swatches {
            swatch.isCurrent = swatch.theme == background.theme
            if swatch.theme == .custom {
                swatch.palette = background.customPalette
            }
        }
        backgroundWell.color = background.customBackground.nsColor
        textWell.color = background.customText.nsColor
        opacitySlider.doubleValue = Double(background.opacity)
        opacityLabel.stringValue = "\(Int((background.opacity * 100).rounded()))%"
        blurCheckbox.state = background.blur ? .on : .off
        // 完全不透明时看不到背后的内容，模糊没有意义
        blurCheckbox.isEnabled = background.opacity < 1
    }

    private func commit() {
        refresh()
        onChange?(background)
    }

    // MARK: - Actions

    @objc private func themeChosen(_ sender: ThemeSwatchButton) {
        background.theme = sender.theme
        commit()
    }

    @objc private func customColorChanged(_ sender: NSColorWell) {
        guard let color = RGBColor(sender.color) else { return }
        if sender === backgroundWell {
            background.customBackground = color
        } else {
            background.customText = color
        }
        // 调整颜色即视为使用自定义主题，不需要再去点一次色块
        background.theme = .custom
        commit()
    }

    @objc private func opacityChanged() {
        // 吸附到整百分比，避免存下 0.8734 这样的值
        let value = (opacitySlider.doubleValue * 100).rounded() / 100
        background.opacity = DisplayStyleStore.clamp(CGFloat(value), to: BackgroundStyle.opacityRange)
        commit()
    }

    @objc private func blurToggled() {
        background.blur = blurCheckbox.state == .on
        commit()
    }

    @objc private func resetToDefault() {
        let defaults = BackgroundStyle()
        background.theme = defaults.theme
        background.opacity = defaults.opacity
        background.blur = defaults.blur
        commit()
    }

    // MARK: - Helpers

    private static func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        return label
    }

    /// 行首标签固定宽度，让各行的控件左边对齐
    private static func rowLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12)
        label.widthAnchor.constraint(equalToConstant: 52).isActive = true
        return label
    }

    private static func hintLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        return label
    }
}
