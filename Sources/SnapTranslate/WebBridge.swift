import AppKit
import Foundation
import WebKit

// MARK: - Logging

/// 简单的诊断输出。设置 `SNAP_TRANSLATE_DEBUG=1` 时才输出，
/// 避免正式运行时往 stderr 打日志。
enum DebugLog {
    private static let isEnabled = ProcessInfo.processInfo.environment["SNAP_TRANSLATE_DEBUG"] != nil

    static func log(_ message: String) {
        guard isEnabled else { return }
        FileHandle.standardError.write(Data(("[SnapTranslate] " + message + "\n").utf8))
    }
}

// MARK: - CSS font mapping

/// 把用户选的字体族映射成 CSS font-family 值。
/// WebView 里不能用 NSFont，只能用系统字体名，所以这里维护一份对应关系。
enum CSSFont {
    static func family(for family: RenderFontFamily) -> String {
        switch family {
        case .system:
            return #"-apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif"#
        case .serif:
            return #"ui-serif, "Songti SC", "STSong", Georgia, serif"#
        case .rounded:
            return #"ui-rounded, "Yuanti SC", "Hiragino Maru Gothic ProN", sans-serif"#
        case .monospaced:
            return #"ui-monospace, "SF Mono", Menlo, "PingFang SC", monospace"#
        case .kaiti:
            return #""Kaiti SC", "STKaiti", "KaiTi", serif"#
        case .songti:
            return #""Songti SC", "STSong", "SimSun", serif"#
        case .fangsong:
            return #""STFangsong", "FangSong", "Songti SC", serif"#
        case .yuanti:
            return #""Yuanti SC", "STYuanti", "Hiragino Maru Gothic ProN", sans-serif"#
        case .heiti:
            return #""Heiti SC", "STHeiti", "PingFang SC", sans-serif"#
        case .libian:
            return #""Libian SC", "STLibian", "Kaiti SC", serif"#
        case .xingkai:
            return #""Xingkai SC", "STXingkai", "Kaiti SC", serif"#
        case .hannotate:
            return #""Hannotate SC", "HannotateSC-W5", "Kaiti SC", serif"#
        case .baoli:
            return #""Baoli SC", "STBaoli", "Songti SC", serif"#
        }
    }
}

// MARK: - CSS theme mapping

/// 把主题配色换算成页面的 CSS 变量。次要文字、代码底色、分隔线等都从文字色按透明度派生，
/// 这样任何自定义配色都能得到协调的整套颜色。背景本身由原生窗口绘制，页面保持透明。
enum CSSTheme {
    /// 返回 nil 表示跟随系统，页面按 prefers-color-scheme 使用内置配色
    static func variables(for palette: ThemePalette?) -> [String: String]? {
        guard let palette else { return nil }
        let text = palette.text
        let dark = palette.isDark
        return [
            "--text-color": text.css(),
            "--secondary-color": text.css(alpha: 0.68),
            "--tertiary-color": text.css(alpha: 0.38),
            "--code-bg": text.css(alpha: dark ? 0.12 : 0.08),
            "--rule-color": text.css(alpha: dark ? 0.2 : 0.16),
            "--link-color": palette.link.css(),
            "--quote-bar": text.css(alpha: 0.28),
        ]
    }
}

// MARK: - JS bridge

/// 承接页面发来的消息（加载完成、点击链接）。
/// `WKUserContentController` 会强引用 handler，所以这里用 weak 持有 owner，
/// 避免 ResultPanelController ↔ WKWebView 之间形成循环引用。
@MainActor
final class WebBridge: NSObject, WKScriptMessageHandler {
    private weak var owner: ResultPanelController?

    init(owner: ResultPanelController) {
        self.owner = owner
    }

    nonisolated func userContentController(
        _: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        let name = message.name
        let body = message.body
        Task { @MainActor in
            guard let owner else { return }
            switch name {
            case "ready":
                owner.pageDidBecomeReady()
            case "openLink":
                if let url = body as? String {
                    owner.openLink(url)
                }
            default:
                break
            }
        }
    }
}

// MARK: - Navigation

extension ResultPanelController: WKNavigationDelegate {
    /// 页面内的导航一律拦截：只允许初始加载，点击链接交给系统浏览器。
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let isInitialLoad = url.isFileURL
        if isInitialLoad {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func webView(_: WKWebView, didFinish _: WKNavigation!) {
        DebugLog.log("面板页面加载完成")
        pageDidBecomeReady()
    }

    func webView(_: WKWebView, didFail _: WKNavigation!, withError error: Error) {
        DebugLog.log("面板页面加载失败: \(error.localizedDescription)")
    }

    func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
        DebugLog.log("面板页面预加载失败: \(error.localizedDescription)")
    }
}
