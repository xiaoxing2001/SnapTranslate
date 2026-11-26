import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import WebKit

// MARK: - Configuration

struct AppConfig {
    var endpoint: String
    var model: String
    var targetLanguage: String
    var prompt: String
    /// 关闭模型的“思考”阶段。翻译不需要推理，而思考阶段会让首个输出字延迟数秒
    /// （实测 deepseek-flash：开启 6.6 秒才出第一个字，关闭 0.6 秒）。
    var disableThinking: Bool

    static let defaults = AppConfig(
        endpoint: "https://api.deepseek.com/v1/chat/completions",
        model: "deepseek-flash",
        targetLanguage: "简体中文",
        prompt: """
        You are a precise translation assistant. Translate all readable text in the image into {{targetLanguage}}.
        Preserve the original meaning, paragraph structure, lists, code, URLs, and technical terms.
        Return only the translation. Do not describe the image or add commentary.
        """,
        disableThinking: true
    )

    static func load() -> AppConfig {
        let defaults = UserDefaults.standard
        // 没保存过当前值时，回落到用户存下的“默认模板”，再回落到内置默认值
        let fallback = Self.loadDefaults()
        return AppConfig(
            endpoint: defaults.string(forKey: Keys.endpoint) ?? fallback.endpoint,
            model: defaults.string(forKey: Keys.model) ?? fallback.model,
            targetLanguage: defaults.string(forKey: Keys.targetLanguage) ?? fallback.targetLanguage,
            prompt: defaults.string(forKey: Keys.prompt) ?? fallback.prompt,
            disableThinking: defaults.object(forKey: Keys.disableThinking) as? Bool ?? fallback.disableThinking
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(endpoint, forKey: Keys.endpoint)
        defaults.set(model, forKey: Keys.model)
        defaults.set(targetLanguage, forKey: Keys.targetLanguage)
        defaults.set(prompt, forKey: Keys.prompt)
        defaults.set(disableThinking, forKey: Keys.disableThinking)
    }

    /// 把当前配置存成“默认模板”。下次启动或点「还原默认」时恢复成这份快照，
    /// 与 `save()` 保存的“当前生效配置”分开存放，互不覆盖。
    func saveAsDefaults() {
        let defaults = UserDefaults.standard
        defaults.set(endpoint, forKey: Keys.defaultEndpoint)
        defaults.set(model, forKey: Keys.defaultModel)
        defaults.set(targetLanguage, forKey: Keys.defaultTargetLanguage)
        defaults.set(prompt, forKey: Keys.defaultPrompt)
        defaults.set(disableThinking, forKey: Keys.defaultDisableThinking)
    }

    /// 是否保存过默认模板
    static var hasSavedDefaults: Bool {
        UserDefaults.standard.object(forKey: Keys.defaultEndpoint) != nil
    }

    /// 读取默认模板；没有保存过时返回内置默认值
    static func loadDefaults() -> AppConfig {
        guard hasSavedDefaults else { return Self.defaults }
        let defaults = UserDefaults.standard
        return AppConfig(
            endpoint: defaults.string(forKey: Keys.defaultEndpoint) ?? Self.defaults.endpoint,
            model: defaults.string(forKey: Keys.defaultModel) ?? Self.defaults.model,
            targetLanguage: defaults.string(forKey: Keys.defaultTargetLanguage) ?? Self.defaults.targetLanguage,
            prompt: defaults.string(forKey: Keys.defaultPrompt) ?? Self.defaults.prompt,
            disableThinking: defaults.object(forKey: Keys.defaultDisableThinking) as? Bool ?? true
        )
    }

    private enum Keys {
        static let endpoint = "SnapTranslate.endpoint"
        static let model = "SnapTranslate.model"
        static let targetLanguage = "SnapTranslate.targetLanguage"
        static let prompt = "SnapTranslate.prompt"
        static let disableThinking = "SnapTranslate.disableThinking"

        static let defaultEndpoint = "SnapTranslate.default.endpoint"
        static let defaultModel = "SnapTranslate.default.model"
        static let defaultTargetLanguage = "SnapTranslate.default.targetLanguage"
        static let defaultPrompt = "SnapTranslate.default.prompt"
        static let defaultDisableThinking = "SnapTranslate.default.disableThinking"
    }
}

// MARK: - Credentials

/// API Key 的本地存储。
///
/// 刻意不使用钥匙串：登录钥匙串按条目的 ACL 校验调用方身份，而本应用用本地
/// 自签名证书签名，指定要求会随重新构建变化，导致每次读取都要求输入登录钥匙串
/// 密码；换成数据保护钥匙串则需要 `keychain-access-groups` 这一受限权限，
/// 只有 Apple Developer ID 加描述文件才能取得，自签名会被系统直接杀掉进程。
///
/// 因此改用用户目录下的本地文件（权限 0600），与 `~/.aws/credentials`、
/// `gh auth` 等工具的做法一致：不再有钥匙串弹窗，代价是密钥以明文存放于本机。
enum CredentialStore {
    private static let fileName = "api-key"

    private static var directory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SnapTranslate", isDirectory: true)
    }

    private static var fileURL: URL {
        directory.appendingPathComponent(fileName)
    }

    static func read() -> String? {
        guard let data = try? Data(contentsOf: fileURL),
              let value = String(data: data, encoding: .utf8)
        else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func write(_ value: String) throws {
        let fm = FileManager.default
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            try? fm.removeItem(at: fileURL)
            return
        }

        do {
            if !fm.fileExists(atPath: directory.path) {
                try fm.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            }

            let data = Data(trimmed.utf8)
            // 创建时就带上 0600，避免先以默认权限落盘再改权限的空窗期
            if fm.fileExists(atPath: fileURL.path) {
                try data.write(to: fileURL, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            } else {
                guard fm.createFile(
                    atPath: fileURL.path,
                    contents: data,
                    attributes: [.posixPermissions: 0o600]
                ) else {
                    throw AppError.storage("无法创建 \(fileURL.path)")
                }
            }
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.storage(error.localizedDescription)
        }
    }
}

// MARK: - Errors

enum AppError: LocalizedError {
    case invalidEndpoint
    case emptyAPIResponse
    case api(String)
    case screenCapturePermissionDenied
    case storage(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            "API 地址无效，请在设置中填写完整的 Chat Completions 地址。"
        case .emptyAPIResponse:
            "API 返回了空的翻译结果。"
        case let .api(message):
            message
        case .screenCapturePermissionDenied:
            """
            需要“屏幕录制”权限才能截图。

            请在“系统设置 → 隐私与安全性 → 屏幕录制”中勾选“截图翻译”。
            授予后必须退出并重新打开本应用，权限才会生效（这是 macOS 的限制）。

            如果列表里已经勾选了却仍然报错，说明列表里的条目属于旧版本的程序：\
            先取消勾选（或按 “−” 删掉），重新启动本应用，系统会再次询问并生成新条目。
            """
        case let .storage(message):
            "保存 API Key 失败：\(message)"
        }
    }
}

// MARK: - Timing

/// 轻量的分阶段计时。设置环境变量 `SNAP_TRANSLATE_PERF=1` 后才会输出，
/// 平时只有一次 `mach_absolute_time` 级别的开销。
final class PipelineTimer: @unchecked Sendable {
    static let shared = PipelineTimer()
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["SNAP_TRANSLATE_PERF"] != nil
    }

    private let lock = NSLock()
    private var marks: [(String, Double)] = []
    private var start: Double = 0

    func begin() {
        guard Self.isEnabled else { return }
        lock.lock()
        marks.removeAll()
        start = Self.now()
        lock.unlock()
    }

    func mark(_ label: String) {
        guard Self.isEnabled else { return }
        lock.lock()
        marks.append((label, Self.now()))
        lock.unlock()
    }

    func report(_ title: String = "PERF") {
        guard Self.isEnabled else { return }
        lock.lock()
        let snapshot = marks
        let origin = start
        marks.removeAll()
        lock.unlock()

        var previous = origin
        var lines: [String] = ["\(title) 总计 \(Self.ms(snapshot.last?.1 ?? origin, origin)) ms"]
        for (label, time) in snapshot {
            lines.append("  \(label): +\(Self.ms(time, previous)) ms (累计 \(Self.ms(time, origin)) ms)")
            previous = time
        }
        FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
    }

    private static func now() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
    }

    private static func ms(_ end: Double, _ begin: Double) -> String {
        String(format: "%.1f", end - begin)
    }
}

// MARK: - Translation API

struct TranslationClient {
    /// 用户常常只填到 `.../v1` 这一层（OpenAI 兼容服务的 base URL），这里补全成完整路径。
    private func resolvedURL(from endpoint: String) -> URL? {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var url = URL(string: trimmed), url.scheme != nil, url.host != nil else { return nil }
        var path = url.path
        while path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/chat/completions") {
            url.appendPathComponent("chat/completions")
        }
        return url
    }

    func translate(
        imageData: Data,
        config: AppConfig,
        apiKey: String?,
        onPartial: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        guard let url = resolvedURL(from: config.endpoint) else {
            throw AppError.invalidEndpoint
        }

        let target = config.targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetLanguage = target.isEmpty ? "简体中文" : target
        let prompt = config.prompt.replacingOccurrences(of: "{{targetLanguage}}", with: targetLanguage)

        PipelineTimer.shared.mark("读取配置+Key")

        let imageURL = "data:image/png;base64,\(imageData.base64EncodedString())"
        var messages = [[String: Any]]()
        if !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            messages.append(["role": "system", "content": prompt])
        }
        messages.append([
            "role": "user",
            "content": [
                [
                    "type": "text",
                    "text": "Translate the text in this screenshot into \(targetLanguage).",
                ],
                [
                    "type": "image_url",
                    "image_url": ["url": imageURL, "detail": "high"],
                ],
            ],
        ])

        var body: [String: Any] = [
            "model": config.model,
            "messages": messages,
            "stream": onPartial != nil,
        ]
        if config.disableThinking {
            // 不同厂商关闭思考的参数各不相同，同时带上常见的两种写法；
            // 服务端不认识的多余字段通常会被忽略（严格校验的会返回 400，见下方降级处理）。
            body["thinking"] = ["type": "disabled"]
            body["reasoning_effort"] = "none"
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        PipelineTimer.shared.mark("base64 编码 + JSON 序列化 (\(imageData.count) 字节图片)")

        if let onPartial {
            return try await streamTranslate(
                request: request,
                fallbackBody: {
                    // 服务端严格校验不认识 thinking 字段时，去掉参数重试一次
                    var relaxed = body
                    relaxed.removeValue(forKey: "thinking")
                    relaxed.removeValue(forKey: "reasoning_effort")
                    var retry = request
                    retry.httpBody = try? JSONSerialization.data(withJSONObject: relaxed)
                    return retry
                },
                onPartial: onPartial
            )
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        PipelineTimer.shared.mark("网络请求往返")
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.api("API 返回无效响应。")
        }

        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        if !(200 ... 299).contains(httpResponse.statusCode) {
            let serverMessage = (object?["error"] as? [String: Any])?["message"] as? String
                ?? object?["message"] as? String
                ?? String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail: String
            if let serverMessage, !serverMessage.isEmpty {
                detail = serverMessage
            } else if httpResponse.statusCode == 404 {
                detail = "HTTP 404。请检查 API 地址是否完整，通常应为 `https://…/v1/chat/completions`。"
            } else if httpResponse.statusCode == 401 {
                detail = "HTTP 401。API Key 无效或未填写。"
            } else {
                detail = "HTTP \(httpResponse.statusCode)（服务端未返回错误详情）"
            }
            throw AppError.api("API 请求失败：\(detail)")
        }

        if let choices = object?["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let content = extractText(message["content"]) {
            return content
        }
        if let outputText = object?["output_text"] as? String, !outputText.isEmpty {
            return outputText
        }
        if let content = extractText(object?["content"]) {
            return content
        }
        throw AppError.emptyAPIResponse
    }

    /// 流式翻译：逐块解析 SSE，累积文本并通过 `onPartial` 回调实时输出。
    ///
    /// 实测该服务的首字节只有约 0.2 秒，而完整响应需要 5 秒以上，
    /// 时间几乎全花在逐字生成上，所以流式能把“看到第一个字”的等待从数秒降到亚秒级。
    private func streamTranslate(
        request: URLRequest,
        fallbackBody: (() -> URLRequest)? = nil,
        onPartial: @Sendable (String) -> Void
    ) async throws -> String {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        PipelineTimer.shared.mark("收到响应头（首字节前）")

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppError.api("API 返回无效响应。")
        }

        guard (200 ... 299).contains(httpResponse.statusCode) else {
            // 错误响应通常不是 SSE，整段读出来再解析
            var buffer = Data()
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count > 64 * 1024 { break }
            }
            let text = String(data: buffer, encoding: .utf8) ?? ""

            // 400 很可能是服务端不认识 thinking / reasoning_effort 参数，
            // 去掉这些参数重试一次，避免因为“加速开关”反而导致请求失败。
            if httpResponse.statusCode == 400, let fallbackBody {
                PipelineTimer.shared.mark("400 降级重试")
                return try await streamTranslate(
                    request: fallbackBody(),
                    fallbackBody: nil,
                    onPartial: onPartial
                )
            }

            if httpResponse.statusCode == 404 {
                throw AppError.api("API 请求失败：HTTP 404。请检查 API 地址是否完整，通常应为 `https://…/v1/chat/completions`。")
            }
            if httpResponse.statusCode == 401 {
                throw AppError.api("API 请求失败：HTTP 401。API Key 无效或未填写。")
            }
            throw AppError.api("API 请求失败：HTTP \(httpResponse.statusCode) \(text.prefix(300))")
        }

        var accumulated = ""
        var firstChunkLogged = false

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard !payload.isEmpty,
                  let data = payload.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }

            // 流式响应中错误也可能以 data 事件出现
            if let error = (object["error"] as? [String: Any])?["message"] as? String {
                throw AppError.api("API 请求失败：\(error)")
            }

            guard let choices = object["choices"] as? [[String: Any]],
                  let delta = choices.first?["delta"] as? [String: Any],
                  let piece = extractText(delta["content"]),
                  !piece.isEmpty
            else { continue }

            if !firstChunkLogged {
                PipelineTimer.shared.mark("首个文本块到达")
                firstChunkLogged = true
            }
            accumulated += piece
            onPartial(accumulated)
        }

        if accumulated.isEmpty {
            throw AppError.emptyAPIResponse
        }
        return accumulated
    }

    private func extractText(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        if let parts = value as? [[String: Any]] {
            let text = parts.compactMap { part -> String? in
                if let value = part["text"] as? String { return value }
                if let value = part["content"] as? String { return value }
                return nil
            }.joined()
            return text.isEmpty ? nil : text
        }
        return nil
    }
}

// MARK: - Global Shortcut

@MainActor
final class HotKeyManager {
    var onPress: (() -> Void)?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: OSType(0x5354_484B), id: 1)

    func register() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in manager.onPress?() }
                return noErr
            },
            1,
            &eventSpec,
            context,
            &handlerRef
        )
        RegisterEventHotKey(
            UInt32(kVK_F2),
            0,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

}

// MARK: - Application Menu

/// 菜单栏常驻 App（LSUIElement / .accessory）不会显示系统菜单栏，但 AppKit 仍然
/// 通过 NSApp.mainMenu 把 ⌘A、⌘C、⌘V、⌘X、⌘Z 这些编辑快捷键分发到响应链。
/// 没有 mainMenu 时这些事件没有接收者，文本框里的全选/复制/粘贴/撤销就会全部失效。
@MainActor
enum ApplicationMenu {
    static func install() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = makeAppMenu()
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        editMenuItem.submenu = makeEditMenu()
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private static func makeAppMenu() -> NSMenu {
        let menu = NSMenu(title: "截图翻译")
        menu.addItem(
            withTitle: "关于截图翻译",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "隐藏截图翻译",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "退出截图翻译",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        return menu
    }

    private static func makeEditMenu() -> NSMenu {
        let menu = NSMenu(title: "编辑")

        menu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = menu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]

        menu.addItem(.separator())
        menu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "删除", action: #selector(NSText.delete(_:)), keyEquivalent: "")

        menu.addItem(.separator())
        menu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        return menu
    }
}

// MARK: - Settings UI

@MainActor
final class SettingsViewController: NSViewController {
    private let endpointField = NSTextField()
    private let modelField = NSTextField()
    private let targetField = NSTextField()
    private let apiKeyField = NSSecureTextField()
    private let promptView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let thinkingCheckbox = NSButton(
        checkboxWithTitle: "关闭模型思考（显著降低首字延迟）",
        target: nil,
        action: nil
    )
    private let saveAsDefaultCheckbox = NSButton(
        checkboxWithTitle: "将当前设置保存为默认（下次启动保持不变）",
        target: nil,
        action: nil
    )
    var onSave: (() -> Void)?

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        view = root

        let config = AppConfig.load()
        endpointField.stringValue = config.endpoint
        modelField.stringValue = config.model
        targetField.stringValue = config.targetLanguage
        apiKeyField.stringValue = CredentialStore.read() ?? ""
        for field in [endpointField, modelField, targetField, apiKeyField] {
            field.isEditable = true
            field.isSelectable = true
            field.allowsEditingTextAttributes = false
            field.usesSingleLineMode = true
            field.lineBreakMode = .byTruncatingTail
            field.menu = Self.editingMenu()
        }
        promptView.string = config.prompt
        promptView.font = .systemFont(ofSize: 13)
        promptView.isRichText = false
        promptView.isEditable = true
        promptView.isSelectable = true
        promptView.allowsUndo = true
        promptView.menu = Self.editingMenu()
        promptView.isVerticallyResizable = true
        promptView.isHorizontallyResizable = false
        promptView.autoresizingMask = [.width]
        promptView.textContainer?.widthTracksTextView = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        stack.addArrangedSubview(Self.sectionLabel("API 设置"))
        stack.addArrangedSubview(Self.row("API 地址", endpointField))
        stack.addArrangedSubview(Self.row("模型", modelField))
        stack.addArrangedSubview(Self.row("目标语言", targetField))
        stack.addArrangedSubview(Self.row("API Key", apiKeyField))

        thinkingCheckbox.state = config.disableThinking ? .on : .off
        thinkingCheckbox.toolTip = "关闭模型的思考阶段可以把首字延迟从数秒降到一秒内；"
            + "该参数会被不认识它的服务端忽略。"
        stack.addArrangedSubview(thinkingCheckbox)

        saveAsDefaultCheckbox.state = .on
        saveAsDefaultCheckbox.toolTip = "关闭时本次修改只在当前运行期间生效，下次启动恢复为上次存下的默认设置。"
        stack.addArrangedSubview(saveAsDefaultCheckbox)

        stack.addArrangedSubview(Self.sectionLabel("Prompt（支持 {{targetLanguage}}）"))

        let promptScroll = NSScrollView()
        promptScroll.borderType = .bezelBorder
        promptScroll.hasVerticalScroller = true
        promptScroll.translatesAutoresizingMaskIntoConstraints = false
        promptScroll.widthAnchor.constraint(equalToConstant: 500).isActive = true
        promptScroll.heightAnchor.constraint(equalToConstant: 170).isActive = true
        promptView.frame = NSRect(origin: .zero, size: NSSize(width: 500, height: 170))
        promptScroll.documentView = promptView
        stack.addArrangedSubview(promptScroll)

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let saveButton = NSButton(title: "保存", target: self, action: #selector(save))
        saveButton.keyEquivalent = "\r"
        let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancel))
        buttons.addArrangedSubview(saveButton)
        buttons.addArrangedSubview(cancelButton)
        buttons.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(buttons)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -20),
        ])
    }

    @objc private func save() {
        var config = AppConfig.load()
        config.endpoint = endpointField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.model = modelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.targetLanguage = targetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.prompt = promptView.string
        config.disableThinking = thinkingCheckbox.state == .on
        guard !config.endpoint.isEmpty, !config.model.isEmpty else {
            statusLabel.stringValue = "请填写 API 地址和模型。"
            return
        }
        do {
            config.save()
            // 勾选“保存为默认”时同时写一份默认模板，下次启动或还原时用它
            if saveAsDefaultCheckbox.state == .on {
                config.saveAsDefaults()
            }
            try CredentialStore.write(apiKeyField.stringValue)
            statusLabel.stringValue = saveAsDefaultCheckbox.state == .on ? "已保存为默认设置" : "已保存"
            onSave?()
        } catch {
            statusLabel.stringValue = error.localizedDescription
        }
    }

    @objc private func cancel() {
        view.window?.close()
    }

    private static func sectionLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: 13)
        return label
    }

    private static func row(_ title: String, _ field: NSTextField) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 70).isActive = true
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 420).isActive = true
        let row = NSStackView(views: [label, field])
        row.orientation = .horizontal
        row.spacing = 10
        return row
    }

    private static func editingMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        menu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        for item in menu.items {
            item.keyEquivalentModifierMask = [.command]
        }
        return menu
    }
}

// MARK: - Result UI

@MainActor
final class ResultPanelController: NSObject {
    private var panel: NSPanel?
    private var webView: WKWebView?
    private var contentView: NSView?
    private var backgroundView: PanelBackgroundView?
    private var markdown = ""
    private var showingRaw = false
    private var style = DisplayStyleStore.load()
    /// 页面是否已完成加载。加载完成前的渲染请求先缓存，避免丢失。
    private var isPageReady = false
    private var pendingRender: (() -> Void)?

    private let modeControl = NSSegmentedControl(
        labels: ["渲染", "原文"],
        trackingMode: .selectOne,
        target: nil,
        action: nil
    )
    private let familyPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let sizeLabel = NSTextField(labelWithString: "")
    private let spacingLabel = NSTextField(labelWithString: "")
    private let themeButton = NSButton(title: "", target: nil, action: nil)
    private lazy var themePicker = ThemePickerViewController(background: style.background)
    private lazy var themePopover: NSPopover = {
        let popover = NSPopover()
        popover.contentViewController = themePicker
        // semitransient：点颜色面板（另一个窗口）时不关闭，点结果面板本身才关闭
        popover.behavior = .semitransient
        popover.delegate = self
        return popover
    }()

    /// 弹出框在鼠标按下时就会关闭，随后按钮的 action 才触发；
    /// 记下关闭时间，避免“点按钮想关掉、结果又弹出来”。
    private var themePopoverClosedAt: Double = 0

    /// 面板只在第一次打开时创建并定位，之后复用同一个窗口，内容就地更新。
    func show(text: String, anchor: NSPoint? = nil) {
        markdown = text
        style = DisplayStyleStore.load()
        let isFirstShow = panel == nil
        if isFirstShow { buildPanel() }
        refreshControls()
        applyBackground()
        render()
        if isFirstShow { position(anchor: anchor) }
        NSApp.activate(ignoringOtherApps: true)        // orderFrontRegardless 不受激活状态限制，确保面板一定出现在最前。
        panel?.orderFrontRegardless()
    }

    /// 流式输出时增量更新。第一次有内容时创建并定位面板，之后只替换文本，
    /// 并且把视图固定在底部，让用户始终看到正在生成的最新内容。
    private var lastStreamRender: Double = 0
    private var isStreaming = false

    func beginStreaming(anchor: NSPoint? = nil) {
        isStreaming = true
        lastStreamRender = 0
        let isFirstShow = panel == nil
        if isFirstShow {
            buildPanel()
            refreshControls()
            applyBackground()
            // 只在第一次创建时定位。之后用户可能已经把窗口拖到别处，
            // 再次截图时必须原地更新内容，不能把窗口挪回去。
            position(anchor: anchor)
        }
        panel?.orderFrontRegardless()
        markdown = ""
        render()
    }

    /// 节流渲染：模型每秒可能推送数百个小片段，逐块重排会明显卡顿。
    func updateStreaming(text: String) {
        markdown = text
        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
        guard now - lastStreamRender >= 80 else { return }
        lastStreamRender = now
        render(keepAtBottom: true)
    }

    func finishStreaming(text: String) {
        markdown = text
        isStreaming = false
        render()
        NSApp.activate(ignoringOtherApps: true)
        panel?.orderFrontRegardless()
    }

    // MARK: - Panel construction

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "截图翻译"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hasShadow = true
        // 窗口本身透明，背景由 PanelBackgroundView 铺满整个窗口（含标题栏）绘制，
        // 主题色、不透明度和毛玻璃才能作用到标题栏，整个面板看起来是一块。
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.titlebarAppearsTransparent = true
        // 代码创建的窗口默认 isReleasedWhenClosed = true，close() 后还会被 ARC 释放一次，
        // 会导致过度释放崩溃（EXC_BAD_ACCESS in objc_release）。
        panel.isReleasedWhenClosed = false
        // 本应用是 .accessory 常驻菜单栏应用，无法保证成为前台应用。
        // NSPanel 默认会在失去激活时自动隐藏，面板刚显示就会被系统收回。
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.becomesKeyOnlyIfNeeded = false
        // 允许拖动面板的背景区域，而不只是标题栏
        panel.isMovableByWindowBackground = true
        panel.minSize = NSSize(width: 420, height: 260)

        let content = NSView()

        // 顶部工具栏：显示模式切换 + 外观控制
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.selectedSegment = 0
        modeControl.segmentStyle = .rounded
        modeControl.setWidth(52, forSegment: 0)
        modeControl.setWidth(52, forSegment: 1)
        modeControl.toolTip = "切换 Markdown 原文与渲染后的效果"

        familyPopup.addItems(withTitles: RenderFontFamily.allCases.map(\.displayName))
        familyPopup.target = self
        familyPopup.action = #selector(familyChanged)
        familyPopup.toolTip = "字体样式"
        familyPopup.controlSize = .small
        familyPopup.font = .systemFont(ofSize: 11)

        let smaller = makeToolButton("A−", #selector(decreaseFontSize), "减小字号")
        let bigger = makeToolButton("A+", #selector(increaseFontSize), "增大字号")
        let tighter = makeToolButton("¶−", #selector(decreaseSpacing), "减小段落间距")
        let looser = makeToolButton("¶+", #selector(increaseSpacing), "增大段落间距")
        for label in [sizeLabel, spacingLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            label.textColor = .secondaryLabelColor
        }

        themeButton.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: "背景主题")
        if themeButton.image == nil { themeButton.title = "主题" }
        themeButton.target = self
        themeButton.action = #selector(toggleThemePicker)
        themeButton.bezelStyle = .inline
        themeButton.isBordered = false
        themeButton.toolTip = "背景主题：护眼、夜间、自定义颜色、透明度"
        themeButton.setContentHuggingPriority(.required, for: .horizontal)

        let toolbar = NSStackView(views: [
            modeControl, NSView(), themeButton, familyPopup,
            smaller, sizeLabel, bigger,
            tighter, spacingLabel, looser,
        ])
        toolbar.orientation = .horizontal
        toolbar.spacing = 6
        toolbar.alignment = .centerY
        toolbar.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        toolbar.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        // 内容区用 WKWebView：KaTeX 只输出 HTML/CSS，原生 NSTextView 无法排版，
        // 公式会退化成 Unicode 近似符号（\\mathcal、\\mathbb 这类根本没有对应字符）。
        let webView = buildWebView()
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.setValue(false, forKey: "drawsBackground")

        let backgroundView = PanelBackgroundView()
        backgroundView.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(backgroundView)
        content.addSubview(toolbar)
        content.addSubview(separator)
        content.addSubview(webView)
        panel.contentView = content
        self.panel = panel
        self.webView = webView
        self.contentView = content
        self.backgroundView = backgroundView

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: content.topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: content.bottomAnchor),

            toolbar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            // 内容区延伸到了标题栏下面，工具栏要从安全区（标题栏下沿）开始
            toolbar.topAnchor.constraint(equalTo: content.safeAreaLayoutGuide.topAnchor),

            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            separator.topAnchor.constraint(equalTo: toolbar.bottomAnchor),

            webView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            webView.topAnchor.constraint(equalTo: separator.bottomAnchor),
            webView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    /// 加载随应用打包的本地页面。资源缺失时退化为纯文本视图，
    /// 保证即使资源没打进 bundle 也不会白屏。
    private func buildWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.add(WebBridge(owner: self), name: "ready")
        controller.add(WebBridge(owner: self), name: "openLink")
        configuration.userContentController = controller
        configuration.suppressesIncrementalRendering = false

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        if webView.responds(to: Selector(("setAllowsMagnification:"))) {
            webView.allowsMagnification = true
        }

        if let pageURL = Self.resourceDirectory?.appendingPathComponent("panel.html") {
            let directory = Self.resourceDirectory!
            webView.loadFileURL(pageURL, allowingReadAccessTo: directory)
        } else {
            DebugLog.log("警告：未找到 KaTeX 资源目录，公式将无法渲染")
        }
        return webView
    }

    /// 资源目录：按应用打包后的实际位置逐一探测。
    /// 刻意不用 `Bundle.module`：它在资源包缺失时会直接 assert 崩溃，
    /// 而资源只是公式渲染的可选依赖，不应该让整个应用挂掉。
    private static var resourceDirectory: URL? {
        let bundleURL = Bundle.main.bundleURL
        let candidates: [URL] = [
            bundleURL.appendingPathComponent("Contents/Resources/katex"),
            bundleURL.appendingPathComponent("Contents/Resources/SnapTranslate_SnapTranslate.bundle/Contents/Resources/katex"),
            bundleURL.appendingPathComponent("SnapTranslate_SnapTranslate.bundle/Contents/Resources/katex"),
            bundleURL.appendingPathComponent("Contents/Resources/SnapTranslate_SnapTranslate.bundle/katex"),
            // `swift run` 直接跑可执行文件时的位置
            bundleURL.deletingLastPathComponent().appendingPathComponent("SnapTranslate_SnapTranslate.bundle/Contents/Resources/katex"),
        ]
        if let direct = Bundle.main.resourceURL?.appendingPathComponent("katex"),
           FileManager.default.fileExists(atPath: direct.appendingPathComponent("panel.html").path) {
            return direct
        }
        for candidate in candidates {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("panel.html").path) {
                return candidate
            }
        }
        return nil
    }

    private func makeToolButton(_ title: String, _ action: Selector, _ tooltip: String) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.toolTip = tooltip
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    /// 首次显示时，把面板放在截图位置的右上方，并保证不超出屏幕可见范围。
    private func position(anchor: NSPoint?) {
        guard let panel else { return }
        let point = anchor ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }

        let size = panel.frame.size
        let gap: CGFloat = 12
        var origin = NSPoint(x: point.x + gap, y: point.y + gap)

        // 右侧放不下就改到左边；上方放不下就改到下方
        if origin.x + size.width > visible.maxX {
            origin.x = point.x - size.width - gap
        }
        if origin.y + size.height > visible.maxY {
            origin.y = point.y - size.height - gap
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(origin)
    }

    // MARK: - Rendering

    /// 把当前内容推给 WebView 页面。KaTeX 负责公式，marked 负责 Markdown，
    /// 两者都在页面里的 JS 中完成，所以这里只是拼接参数发过去。
    private func render(keepAtBottom: Bool = false) {
        guard let webView, let styleString = stylePayloadJSON() else { return }

        let script = """
        window.render(\(jsString(markdown)), \(styleString), \(showingRaw ? "true" : "false"), \(keepAtBottom ? "true" : "false"));
        """

        guard isPageReady else {
            // 页面还在加载：先记下这次请求，等 ready 回调后再执行
            pendingRender = { [weak self] in self?.render(keepAtBottom: keepAtBottom) }
            return
        }
        webView.evaluateJavaScript(script) { _, error in
            if let error {
                DebugLog.log("渲染脚本执行失败: \(error.localizedDescription)")
            }
        }
    }

    /// 只更新页面样式而不重新渲染内容：切换主题时保留滚动位置，长译文不会跳回顶部。
    /// 页面未就绪时不必处理，加载完成后的 render() 会带上最新样式。
    private func applyPageStyle() {
        guard isPageReady, let webView, let styleString = stylePayloadJSON() else { return }
        webView.evaluateJavaScript("window.applyStyle(\(styleString));") { _, error in
            if let error {
                DebugLog.log("样式脚本执行失败: \(error.localizedDescription)")
            }
        }
    }

    private func stylePayloadJSON() -> String? {
        let stylePayload: [String: Any] = [
            "fontSize": Double(style.fontSize),
            "fontFamily": CSSFont.family(for: style.fontFamily),
            "paragraphSpacing": Double(style.paragraphSpacing),
            "theme": CSSTheme.variables(for: style.background.palette) ?? NSNull(),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: stylePayload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 窗口一侧的主题：背景色、不透明度、毛玻璃，以及控件外观。
    /// 深色背景配浅色外观的话，工具栏的按钮和文字会看不清，所以外观跟着配色走。
    private func applyBackground() {
        guard let panel, let backgroundView else { return }
        let background = style.background
        if let palette = background.palette {
            panel.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
            backgroundView.fillColor = palette.background.nsColor
        } else {
            panel.appearance = nil
            backgroundView.fillColor = .windowBackgroundColor
        }
        backgroundView.fillOpacity = background.opacity
        backgroundView.blursBehindWindow = background.blur && background.opacity < 1
        // 透明度变化后窗口阴影要按新的不透明区域重新计算
        panel.invalidateShadow()
    }

    /// 把 Swift 字符串安全地嵌入 JS 代码
    private func jsString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              var text = String(data: data, encoding: .utf8)
        else { return "\"\"" }
        // JSONSerialization 对数组会输出 ["..."]，去掉方括号
        text.removeFirst()
        text.removeLast()
        return text
    }

    /// 页面加载完成后的回调，补上加载期间挂起的渲染
    func pageDidBecomeReady() {
        isPageReady = true
        let pending = pendingRender
        pendingRender = nil
        pending?()
    }

    func openLink(_ urlString: String) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else { return }
        NSWorkspace.shared.open(url)
    }

    private func refreshControls() {
        modeControl.selectedSegment = showingRaw ? 1 : 0
        sizeLabel.stringValue = "\(Int(style.fontSize.rounded()))"
        spacingLabel.stringValue = "\(Int(style.paragraphSpacing.rounded()))"
        if let index = RenderFontFamily.allCases.firstIndex(of: style.fontFamily) {
            familyPopup.selectItem(at: index)
        }
    }

    private func applyStyleChange() {
        DisplayStyleStore.save(style)
        refreshControls()
        render()
    }

    // MARK: - Actions

    @objc private func modeChanged() {
        showingRaw = modeControl.selectedSegment == 1
        render()
    }

    @objc private func familyChanged() {
        let index = familyPopup.indexOfSelectedItem
        guard RenderFontFamily.allCases.indices.contains(index) else { return }
        style.fontFamily = RenderFontFamily.allCases[index]
        applyStyleChange()
    }

    @objc private func decreaseFontSize() {
        style.fontSize = DisplayStyleStore.clamp(style.fontSize - 1, to: RenderStyle.fontSizeRange)
        applyStyleChange()
    }

    @objc private func increaseFontSize() {
        style.fontSize = DisplayStyleStore.clamp(style.fontSize + 1, to: RenderStyle.fontSizeRange)
        applyStyleChange()
    }

    @objc private func decreaseSpacing() {
        style.paragraphSpacing = DisplayStyleStore.clamp(
            style.paragraphSpacing - 2, to: RenderStyle.paragraphSpacingRange
        )
        applyStyleChange()
    }

    @objc private func increaseSpacing() {
        style.paragraphSpacing = DisplayStyleStore.clamp(
            style.paragraphSpacing + 2, to: RenderStyle.paragraphSpacingRange
        )
        applyStyleChange()
    }

    @objc private func toggleThemePicker() {
        if themePopover.isShown {
            themePopover.performClose(nil)
            return
        }
        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
        guard now - themePopoverClosedAt > 250 else { return }

        themePicker.update(background: style.background)
        themePicker.onChange = { [weak self] background in
            self?.backgroundDidChange(background)
        }
        // NSButton 是翻转坐标系，maxY 是下边缘
        let edge: NSRectEdge = themeButton.isFlipped ? .maxY : .minY
        themePopover.show(relativeTo: themeButton.bounds, of: themeButton, preferredEdge: edge)
    }

    private func backgroundDidChange(_ background: BackgroundStyle) {
        let paletteChanged = background.palette != style.background.palette
        style.background = background
        DisplayStyleStore.save(style)
        applyBackground()
        // 只调不透明度或毛玻璃时页面配色不变，不必通知页面
        if paletteChanged { applyPageStyle() }
    }

}

extension ResultPanelController: NSPopoverDelegate {
    func popoverWillClose(_: Notification) {
        themePopoverClosedAt = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
    }
}

// MARK: - App Delegate

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotKeyManager = HotKeyManager()
    private let resultPanel = ResultPanelController()
    private let client = TranslationClient()
    private var settingsWindow: NSWindow?
    private var isCapturing = false
    private var statusItem: NSStatusItem!

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.accessory)
        ApplicationMenu.install()
        setupMenuBar()
        hotKeyManager.onPress = { [weak self] in self?.captureAndTranslate() }
        hotKeyManager.register()

    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        openSettings()
        return true
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.isVisible = true
        if let button = statusItem.button {
            button.image = nil
            button.title = "译"
            button.font = .boldSystemFont(ofSize: 13)
            button.toolTip = "截图翻译（F2）"
            button.setAccessibilityLabel("截图翻译")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "截图翻译（F2）", action: #selector(captureAndTranslate), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "退出", action: #selector(terminate), keyEquivalent: "q"))
        for item in menu.items { item.target = self }
        statusItem.menu = menu
        statusItem.button?.title = "译"
    }

    @objc private func captureAndTranslate() {
        guard !isCapturing else { return }
        guard CGPreflightScreenCaptureAccess() else {
            requestScreenCapturePermission()
            return
        }
        startCapture()
    }

    /// 权限被拒绝时的处理。注意两个 macOS 行为，这也是“已授权却仍报没权限”的主要原因：
    /// 1. `CGRequestScreenCaptureAccess()` 第一次调用只负责弹出系统提示，本次调用永远返回 false，
    ///    它的返回值不能当作授权结果；而且在同一进程内，刚授予的权限依旧不会生效。
    /// 2. 授权是按代码签名匹配的。本应用是 ad-hoc 签名（`codesign -s -`），
    ///    指定要求就是可执行文件的 cdhash，每次重新构建/重新签名 cdhash 都会变，
    ///    系统设置里保留的是旧条目，当前程序对不上，于是一直显示没有权限。
    private func requestScreenCapturePermission() {
        _ = CGRequestScreenCaptureAccess()

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "需要“屏幕录制”权限"
        alert.informativeText = AppError.screenCapturePermissionDenied.localizedDescription
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "重新启动应用")
        alert.addButton(withTitle: "稍后")

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            openScreenRecordingSettings()
        case .alertSecondButtonReturn:
            relaunch()
        default:
            break
        }
    }

    private func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", path]
        try? process.run()
        NSApp.terminate(nil)
    }

    private func startCapture() {
        isCapturing = true
        PipelineTimer.shared.begin()
        PipelineTimer.shared.mark("按下 F2")
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("snap-translate-\(UUID().uuidString).png")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", "-t", "png", path.path]
        // 框选结束时从 terminationHandler 里读到的光标位置就是选区的一个角，
        // 用它作为结果面板的锚点，面板会出现在截图区域右上方。
        let delegateRef = WeakAppDelegate(self)
        process.terminationHandler = { process in
            let anchor = NSEvent.mouseLocation
            PipelineTimer.shared.mark("框选完成（screencapture 退出）")
            DispatchQueue.main.async {
                guard let self = delegateRef.value else { return }
                self.isCapturing = false
                guard process.terminationStatus == 0,
                      let data = try? Data(contentsOf: path), !data.isEmpty
                else {
                    try? FileManager.default.removeItem(at: path)
                    return
                }
                PipelineTimer.shared.mark("读取截图文件 (\(data.count) 字节)")
                self.send(imageData: data, temporaryFile: path, anchor: anchor)
            }
        }
        do {
            try process.run()
            PipelineTimer.shared.mark("screencapture 启动等待中")
        } catch {
            isCapturing = false
            resultPanel.show(text: error.localizedDescription)
        }
    }

    private func send(imageData: Data, temporaryFile: URL, anchor: NSPoint? = nil) {
        let config = AppConfig.load()
        let apiKey = CredentialStore.read()
        statusItem.button?.title = "…"

        // 先把面板摆出来，等第一个文本块到达时立刻可见，而不是等整段生成完
        resultPanel.beginStreaming(anchor: anchor)
        PipelineTimer.shared.mark("流式面板就绪")

        Task {
            do {
                let result = try await client.translate(
                    imageData: imageData,
                    config: config,
                    apiKey: apiKey,
                    onPartial: { partial in
                        Task { @MainActor in
                            self.resultPanel.updateStreaming(text: partial)
                        }
                    }
                )
                PipelineTimer.shared.mark("流式输出结束")
                await MainActor.run {
                    self.statusItem.button?.title = "译"
                    self.resultPanel.finishStreaming(text: result)
                    PipelineTimer.shared.mark("面板显示完成")
                    PipelineTimer.shared.report()
                }
            } catch {
                await MainActor.run {
                    self.statusItem.button?.title = "译"
                    self.resultPanel.show(text: error.localizedDescription, anchor: anchor)
                    PipelineTimer.shared.mark("面板显示完成（出错）")
                    PipelineTimer.shared.report()
                }
            }
            try? FileManager.default.removeItem(at: temporaryFile)
        }
    }

    @objc private func openSettings() {
        if settingsWindow?.isVisible != true {
            let controller = SettingsViewController()
            controller.onSave = { [weak self] in
                // 这里必须延迟到下一轮事件循环：onSave 是从 save() 内部同步调用的，
                // 此时设置窗口（以及持有它的 controller）正在执行自己的方法。
                // 立刻 close() 并置空会导致控制器在 save() 返回前就被销毁，
                // 之后访问视图成员即 use-after-free —— 崩溃表现为
                // EXC_BAD_ACCESS in objc_release（在自动释放池排空时暴露）。
                DispatchQueue.main.async {
                    self?.settingsWindow?.close()
                    self?.settingsWindow = nil
                }
            }
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            // 代码创建的窗口默认 isReleasedWhenClosed = true：close() 时 AppKit 会自己释放一次，
            // Swift 的 ARC 强引用（settingsWindow）之后还会再释放一次，导致过度释放并崩溃
            // （EXC_BAD_ACCESS in objc_release）。交给 ARC 管理，窗口对象只由 Swift 持有。
            window.isReleasedWhenClosed = false
            window.title = "截图翻译设置"
            window.contentViewController = controller
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func terminate() {
        NSApp.terminate(nil)
    }
}

private final class WeakAppDelegate: @unchecked Sendable {
    weak var value: AppDelegate?

    init(_ value: AppDelegate) {
        self.value = value
    }
}
