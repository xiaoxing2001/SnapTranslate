import AppKit
import Foundation

// MARK: - Display style

enum RenderFontFamily: String, CaseIterable {
    case system
    case serif
    case rounded
    case monospaced
    case kaiti
    case songti
    case fangsong
    case yuanti
    case heiti
    case libian
    case xingkai
    case hannotate
    case baoli

    var displayName: String {
        switch self {
        case .system: "系统默认"
        case .serif: "衬线体"
        case .rounded: "圆体"
        case .monospaced: "等宽"
        case .kaiti: "楷体"
        case .songti: "宋体"
        case .fangsong: "仿宋"
        case .yuanti: "圆体-简"
        case .heiti: "黑体"
        case .libian: "隶变"
        case .xingkai: "行楷"
        case .hannotate: "手札"
        case .baoli: "报隶"
        }
    }

    /// 系统中文字体的 PostScript 名。这些字体随 macOS 预装，
    /// 但不同系统版本可能有增减，解析失败时回落到系统字体（见 `MarkdownRenderer.font`）。
    var postScriptName: String? {
        switch self {
        case .system, .serif, .rounded, .monospaced: nil
        case .kaiti: "STKaitiSC-Regular"
        case .songti: "STSongti-SC-Regular"
        case .fangsong: "STFangsong"
        case .yuanti: "STYuanti-SC-Regular"
        case .heiti: "STHeitiSC-Light"
        case .libian: "STLibianSC-Regular"
        case .xingkai: "STXingkaiSC-Light"
        case .hannotate: "HannotateSC-W5"
        case .baoli: "STBaoliSC-Regular"
        }
    }
}

// MARK: - Theme

/// sRGB 颜色。以 `#RRGGBB` 持久化，同时能转换成 NSColor 和 CSS。
struct RGBColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    init?(hexString: String) {
        var text = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(value)
    }

    /// 颜色面板选出的颜色可能在任意色彩空间，统一换算到 sRGB
    init?(_ color: NSColor) {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", Self.byte(red), Self.byte(green), Self.byte(blue))
    }

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    func css(alpha: Double = 1) -> String {
        "rgba(\(Self.byte(red)), \(Self.byte(green)), \(Self.byte(blue)), \(alpha))"
    }

    /// WCAG 相对亮度
    var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    private static func byte(_ value: Double) -> Int {
        Int((min(max(value, 0), 1) * 255).rounded())
    }
}

struct ThemePalette: Equatable {
    var background: RGBColor
    var text: RGBColor
    var link: RGBColor

    /// 亮度低于约 0.179 时，白字比黑字对比度更高，按深色背景处理
    /// （窗口外观随之切到深色，工具栏控件才看得清）。
    var isDark: Bool { background.luminance < 0.179 }
}

enum RenderTheme: String, CaseIterable {
    case system
    case paper
    case sepia
    case eyeCare
    case mist
    case night
    case black
    case warmNight
    case midnight
    case custom

    var displayName: String {
        switch self {
        case .system: "跟随系统"
        case .paper: "白纸"
        case .sepia: "羊皮纸"
        case .eyeCare: "护眼绿"
        case .mist: "雾灰"
        case .night: "夜间"
        case .black: "纯黑"
        case .warmNight: "暖夜"
        case .midnight: "墨蓝"
        case .custom: "自定义"
        }
    }

    /// 预设配色。文字与背景的对比度都在 WCAG AA（4.5:1）以上。
    /// 跟随系统和自定义没有固定配色，返回 nil。
    var presetPalette: ThemePalette? {
        switch self {
        case .system, .custom: nil
        case .paper: ThemePalette(background: RGBColor(0xFFFFFF), text: RGBColor(0x1D1D1F), link: RGBColor(0x0A66C2))
        case .sepia: ThemePalette(background: RGBColor(0xF4ECD8), text: RGBColor(0x433422), link: RGBColor(0x9C5A1A))
        // 经典的“豆沙绿” RGB(199, 237, 204)
        case .eyeCare: ThemePalette(background: RGBColor(0xC7EDCC), text: RGBColor(0x1A1A1A), link: RGBColor(0x0B5FA5))
        case .mist: ThemePalette(background: RGBColor(0xE6E6E3), text: RGBColor(0x2A2A2A), link: RGBColor(0x1F5FA8))
        case .night: ThemePalette(background: RGBColor(0x1E1F22), text: RGBColor(0xD8D8D8), link: RGBColor(0x6CB4FF))
        case .black: ThemePalette(background: RGBColor(0x000000), text: RGBColor(0xC8C8C8), link: RGBColor(0x5AA9F8))
        // 深棕底配琥珀色字，夜里比冷白光刺激小
        case .warmNight: ThemePalette(background: RGBColor(0x1F1A14), text: RGBColor(0xDCC6A3), link: RGBColor(0xE4A15E))
        case .midnight: ThemePalette(background: RGBColor(0x002B36), text: RGBColor(0xA9B7B7), link: RGBColor(0x4AA8E8))
        }
    }
}

/// 结果面板的背景：配色主题、不透明度与毛玻璃
struct BackgroundStyle: Equatable {
    var theme: RenderTheme = .system
    var customBackground = RGBColor(0xFDF6E3)
    var customText = RGBColor(0x3C3C3C)
    var opacity: CGFloat = 1
    /// 不透明度低于 100% 时，模糊窗口背后的内容，避免透出的画面干扰阅读
    var blur = true

    static let opacityRange: ClosedRange<CGFloat> = 0.4 ... 1

    var customPalette: ThemePalette {
        var palette = ThemePalette(background: customBackground, text: customText, link: RGBColor(0x0A66C2))
        if palette.isDark { palette.link = RGBColor(0x6CB4FF) }
        return palette
    }

    /// 当前生效的配色。跟随系统时为 nil，窗口和页面各自按系统外观取色。
    var palette: ThemePalette? {
        theme == .custom ? customPalette : theme.presetPalette
    }
}

struct RenderStyle: Equatable {
    var fontSize: CGFloat = 15
    var paragraphSpacing: CGFloat = 4
    var fontFamily: RenderFontFamily = .system
    var background = BackgroundStyle()

    static let fontSizeRange: ClosedRange<CGFloat> = 11 ... 30
    static let paragraphSpacingRange: ClosedRange<CGFloat> = 0 ... 24
}

/// 显示样式的持久化。设置窗口和结果面板共用同一份数据，
/// 变更后通过通知让已打开的结果面板立即重新渲染。
enum DisplayStyleStore {
    static let didChange = Notification.Name("SnapTranslate.displayStyleDidChange")

    private enum Keys {
        static let fontSize = "SnapTranslate.display.fontSize"
        static let paragraphSpacing = "SnapTranslate.display.paragraphSpacing"
        static let fontFamily = "SnapTranslate.display.fontFamily"
        static let theme = "SnapTranslate.display.theme"
        static let customBackground = "SnapTranslate.display.customBackground"
        static let customText = "SnapTranslate.display.customText"
        static let backgroundOpacity = "SnapTranslate.display.backgroundOpacity"
        static let backgroundBlur = "SnapTranslate.display.backgroundBlur"
    }

    static func load() -> RenderStyle {
        let defaults = UserDefaults.standard
        var style = RenderStyle()
        if defaults.object(forKey: Keys.fontSize) != nil {
            style.fontSize = clamp(
                CGFloat(defaults.double(forKey: Keys.fontSize)),
                to: RenderStyle.fontSizeRange
            )
        }
        if defaults.object(forKey: Keys.paragraphSpacing) != nil {
            style.paragraphSpacing = clamp(
                CGFloat(defaults.double(forKey: Keys.paragraphSpacing)),
                to: RenderStyle.paragraphSpacingRange
            )
        }
        if let raw = defaults.string(forKey: Keys.fontFamily),
           let family = RenderFontFamily(rawValue: raw) {
            style.fontFamily = family
        }
        if let raw = defaults.string(forKey: Keys.theme),
           let theme = RenderTheme(rawValue: raw) {
            style.background.theme = theme
        }
        if let hex = defaults.string(forKey: Keys.customBackground),
           let color = RGBColor(hexString: hex) {
            style.background.customBackground = color
        }
        if let hex = defaults.string(forKey: Keys.customText),
           let color = RGBColor(hexString: hex) {
            style.background.customText = color
        }
        if defaults.object(forKey: Keys.backgroundOpacity) != nil {
            style.background.opacity = clamp(
                CGFloat(defaults.double(forKey: Keys.backgroundOpacity)),
                to: BackgroundStyle.opacityRange
            )
        }
        if let blur = defaults.object(forKey: Keys.backgroundBlur) as? Bool {
            style.background.blur = blur
        }
        return style
    }

    static func save(_ style: RenderStyle) {
        let defaults = UserDefaults.standard
        defaults.set(Double(style.fontSize), forKey: Keys.fontSize)
        defaults.set(Double(style.paragraphSpacing), forKey: Keys.paragraphSpacing)
        defaults.set(style.fontFamily.rawValue, forKey: Keys.fontFamily)
        defaults.set(style.background.theme.rawValue, forKey: Keys.theme)
        defaults.set(style.background.customBackground.hexString, forKey: Keys.customBackground)
        defaults.set(style.background.customText.hexString, forKey: Keys.customText)
        defaults.set(Double(style.background.opacity), forKey: Keys.backgroundOpacity)
        defaults.set(style.background.blur, forKey: Keys.backgroundBlur)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func clamp(_ value: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
