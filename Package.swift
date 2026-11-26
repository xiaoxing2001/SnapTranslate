// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnapTranslate",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "SnapTranslate", targets: ["SnapTranslate"]),
    ],
    targets: [
        .executableTarget(
            name: "SnapTranslate",
            path: "Sources/SnapTranslate",
            // KaTeX 的 JS/CSS/字体随应用打包，由 WKWebView 加载渲染公式。
            resources: [.copy("Resources/katex")],
            // 纯 AppKit 应用，所有 UI 操作本来就发生在主线程。Swift 6 语言模式会把
            // `@MainActor` 的 @objc action 方法包上运行时执行器断言，AppKit 通过
            // sendAction: 调用这些方法时会触发 _checkExpectedExecutor 崩溃
            // （EXC_BREAKPOINT / EXC_BAD_ACCESS in SerialExecutor._isSameExecutor）。
            // 使用 Swift 5 语言模式保留并发检查的诊断能力，但不注入运行时断言。
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
