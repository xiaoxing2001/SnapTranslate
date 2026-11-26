# 截图翻译（SnapTranslate）

**中文** · [English](README.en.md)

> 按一个键，框住看不懂的文字，翻译直接浮在屏幕旁边。

一个 macOS 菜单栏小工具：**按 `F2` 框选屏幕上任意区域，应用把这块截图发给你配置的视觉大模型，翻译结果边生成边显示在悬浮窗里。**

不需要复制粘贴，不需要切换窗口。论文、报错信息、游戏界面、外文网页、图片里的文字——能截到的都能翻。

- 常驻菜单栏，不占 Dock，不弹主窗口
- 支持 Markdown（标题、列表、表格、代码块）和数学公式（KaTeX 渲染）
- 9 种背景配色 + 自定义颜色 + 毛玻璃，字号、段距、字体都能调
- 纯 Swift 编写，体积 1 MB 出头

**开源免费，但需要你自备一个大模型 API Key**（原因见下文）。

[下载最新版][download] · [从源码运行](#二从源码运行开发者) · [常见问题](#常见问题) · [TODO](#todo)

---

## 两种用法，选一条

| 你是 | 走这条路 |
| --- | --- |
| 只想用，不关心代码 | [**一、直接下载使用**](#一直接下载使用普通用户) |
| 想改代码、自己编译、参与开发 | [**二、从源码运行**](#二从源码运行开发者) |

---

## 一、直接下载使用（普通用户）

### 第 1 步：下载

打开 [Releases][download] 页面，下载最新版本的 `SnapTranslate-x.y.z-macos.zip`，解压得到「截图翻译.app」。

把「截图翻译.app」拖进「应用程序」文件夹。放在桌面也能用，只是习惯上放这里。

### 第 2 步：第一次打开（macOS 会拦一下，这是正常的）

双击后如果提示「无法打开，因为 Apple 无法验证此 App」——别慌，这不是病毒警告，只是因为这个项目**没有花钱买苹果的开发者签名**（一年 99 美元）。

绕过方法，二选一：

- **右键点「截图翻译.app」→ 选「打开」→ 在弹出的对话框里再点「打开」**
- 或者：打开「系统设置 → 隐私与安全性」，往下滚到「安全性」，点「仍要打开」

只需要做这一次，以后双击就能开。

打开后不会有任何窗口——看屏幕**右上角的菜单栏**，会出现一个「译」字。点它就能看到菜单。

### 第 3 步：允许「屏幕录制」权限

第一次按 `F2` 时，系统会问你要不要允许「截图翻译」录屏。允许它。

如果没弹窗、按了也没反应，手动去开：

> 系统设置 → 隐私与安全性 → **屏幕录制** → 打开「截图翻译」的开关

⚠️ **授权后必须退出应用再重新打开**，权限才会生效。这是 macOS 的老毛病，不是这个软件的 bug。

如果列表里开关已经打开、却还是提示没权限：那条多半是旧版本程序留下的，点「−」删掉它，重新启动应用，让系统重新登记一次。

### 第 4 步：填上你自己的 API（关键的一步）

这个软件本身不提供翻译服务，它像一个遥控器——**翻译是云端大模型做的，所以你得有自己的 API Key**。

**推荐用 DeepSeek**：国内可直连、价格低、注册就能用。

1. 打开 <https://platform.deepseek.com/usage> 注册或登录
2. 在「API Keys」里创建一个密钥，复制保存（`sk-` 开头，只显示一次）
3. 回到应用，点菜单栏的「译」→「设置…」，按下面的表填：

| 填什么 | 填什么值 | 说明 |
| --- | --- | --- |
| **API 地址** | `https://api.deepseek.com` | 写 `https://api.deepseek.com/v1` 也行，应用会自动补全路径 |
| **模型** | 控制台里支持**图片输入**的模型名 | ⚠️ 必须能看图，纯文本模型会失败。模型名会随版本更新，以控制台的模型列表为准 |
| **目标语言** | `简体中文` | 想翻成什么语言就填什么 |
| **API Key** | `sk-...` | 上一步复制的密钥 |

填完点「保存」。勾选「将当前设置保存为默认」，下次启动就不用重填。

> 下方的 **Prompt** 是发给模型的翻译指令，可以自己改。里面的 `{{targetLanguage}}` 会被自动替换成你填的目标语言。

**用别家的服务也行**：OpenAI、阿里云百炼、各类中转服务都可以，只要接口是 OpenAI 兼容的、模型支持图片输入。作者实测过阿里云 MaaS 上的 `deepseek-flash` 和 OpenAI 的 `gpt-4o` 系列。

### 第 5 步：开始用

按 `F2` → 鼠标变成十字 → 按住左键框选要翻译的区域 → 松开。

结果会出现在选区右上角的小窗里，一边生成一边显示。窗口可以随便拖；下次截图会直接在这个窗口里更新，位置不变。

悬浮窗顶部那排按钮是调外观的：渲染/原文切换、字号、段距、字体、背景主题。

### 卸载

退出应用 → 删掉「截图翻译.app」→ 再删掉 `~/Library/Application Support/SnapTranslate`（配置和 API Key 存在这里）。

---

## 二、从源码运行（开发者）

### 需要什么

- macOS 13 或更高
- Xcode，或只装命令行工具：`xcode-select --install`
- 不需要 CocoaPods、npm，也没有别的依赖

### 跑起来

```bash
git clone https://github.com/xiaoxing2001/SnapTranslate.git
cd SnapTranslate

swift build            # 编译
swift run SnapTranslate # 直接运行
```

首次编译需要一两分钟。运行后同样是菜单栏出现「译」字。

设环境变量 `SNAP_TRANSLATE_PERF=1` 可以看到分阶段耗时，方便排查「慢在哪」：

```bash
SNAP_TRANSLATE_PERF=1 swift run SnapTranslate
```

### 打包成能发给别人的 .app

```bash
scripts/build-app.sh                  # 本机架构
UNIVERSAL=1 scripts/build-app.sh      # Apple 芯片 + Intel 通用二进制
```

产物在 `dist/`：`截图翻译.app` 和一个 `SnapTranslate-x.y.z-macos.zip`。

脚本做的事就是编译、拷贝二进制和 Info.plist、把 KaTeX 资源打进包里、签名、压缩。默认用 ad-hoc 签名（`codesign -s -`），自己用足够了。

### 关于签名（想做到「双击就能开」必读）

macOS 对从网上下载的 App 有 Gatekeeper 检查，三种做法：

| 做法 | 代价 | 用户看到的 |
| --- | --- | --- |
| 不签名 / ad-hoc 签名 | 免费 | 第一次要右键 → 打开 |
| **Developer ID 签名 + 公证（notarize）** | 每年 99 美元 | **双击直接开，零提示** |
| 通过 Homebrew 等命令行渠道安装 | 免费 | 没有「下载隔离」标记，也不会被拦 |

如果以后拿到了苹果开发者账号，打包时这样指定证书即可：

```bash
SIGN_IDENTITY="Developer ID Application: 你的名字 (TEAMID)" scripts/build-app.sh
notarytool submit dist/SnapTranslate-x.y.z-macos.zip \
  --apple-id you@example.com --team-id TEAMID --password 应用专用密码 --wait
xcrun stapler staple dist/截图翻译.app
```

### 关于本地开发用的自签名证书

用 ad-hoc 签名时，每次重新编译二进制都会变，**屏幕录制权限会跟着失效**，得去系统设置里删掉旧条目重新授权。想避免这个麻烦，可以建一个本地自签名证书，让权限绑定到证书而不是二进制：

```bash
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout signing/key.pem -out signing/cert.pem -days 3650 \
  -config signing/cert.cnf

openssl pkcs12 -export -inkey signing/key.pem -in signing/cert.pem \
  -out signing/identity.p12 -passout pass:snaptranslate \
  -name "SnapTranslate Dev" \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1

security import signing/identity.p12 -k ~/Library/Keychains/login.keychain-db \
  -P snaptranslate -T /usr/bin/codesign
security add-trusted-cert -r trustRoot \
  -k ~/Library/Keychains/login.keychain-db signing/cert.pem
```

`-certpbe/-keypbe/-macalg` 不能省：OpenSSL 3 默认用 AES-256 导出 p12，macOS 的 `security import` 只认 SHA-1/3DES，否则会误报「密码错误」。

`signing/` 目录里有私钥，已经在 `.gitignore` 里排除，**绝对不要提交**。

### 项目结构

```
Sources/SnapTranslate/
├── main.swift              入口、配置、API 客户端、设置界面、结果面板
├── DisplayStyle.swift      字号 / 段距 / 字体 / 背景主题及持久化
├── ThemePicker.swift       主题选色面板、毛玻璃背景
├── WebBridge.swift         WKWebView 消息桥、字体与配色映射
└── Resources/katex/        KaTeX + marked + 字体（打包进 app）
    └── panel.html          结果面板：Markdown 解析与公式渲染
App/Info.plist              应用元信息（LSUIElement = 菜单栏应用）
scripts/build-app.sh        一键打包
```

<details>
<summary><b>技术细节：它是怎么工作的（点开）</b></summary>

**流程**：`F2` → `screencapture -i` 框选 → PNG 读成 base64 → 拼成 OpenAI 兼容的 `POST /v1/chat/completions` 请求 → SSE 流式解析 → 结果写进 `WKWebView`，用 marked 解析 Markdown、KaTeX 渲染公式。

**为什么用 WebView**：KaTeX 输出的是 HTML/CSS，原生 `NSTextView` 做不了数学排版（`\mathcal` 这类字体变体根本没有对应 Unicode 字符）。代价是体积多约 660 KB，文字选择的交互和原生控件略有差别。

**性能**（实测，阿里云 MaaS / deepseek-flash，瓶颈在网络往返）：

| 阶段 | 耗时 |
| --- | --- |
| 截图 + base64 + 拼 JSON | < 10 ms |
| 首个文本块 | 约 670 ms（关闭「思考」后） |
| Markdown / 公式渲染 | < 10 ms |

默认关闭模型的「思考」阶段，实测总耗时从约 11 秒降到约 1 秒——翻译不需要推理，推理只会拖慢首字。

**API 兼容性**：请求里带 `stream: true`；模型不支持流式（返回非 SSE）时会读完整响应再解析。关闭思考时会同时发 `thinking: {type:"disabled"}` 和 `reasoning_effort: "none"`，服务端不认识通常会忽略；如果严格校验返回 400，会自动去掉这两个参数重试一次。

**本地文件**：API Key 在 `~/Library/Application Support/SnapTranslate/api-key`（权限 `0600`，目录 `0700`）；其余配置在 `UserDefaults`（bundle id `com.snaptranslate.app`）。截图只短暂存在于系统临时目录，请求完成后立即删除。

**为什么不用钥匙串**：钥匙串按条目 ACL 校验调用方身份，本地自签名证书一旦重新构建身份就变，会反复弹「输入登录钥匙串密码」；改用数据保护钥匙串又需要 `keychain-access-groups` 权限，只有正式的 Developer ID + 描述文件才拿得到。

</details>

---

## 常见问题

**按 F2 没反应？**
MacBook 的 `F2` 默认是调屏幕亮度。按 `Fn + F2`，或者到「系统设置 → 键盘」勾选「将 F1、F2 等键用作标准功能键」。也可能是别的软件占用了这个快捷键。

**按了 F2，屏幕闪一下但没有窗口？**
多半是屏幕录制权限没生效：去系统设置里把开关关掉再打开，然后**退出应用并重新启动**。

**一直转圈或者报错？**
按顺序检查：API 地址对不对 → 模型名对不对 → 模型是否支持图片输入 → Key 有没有余额。错误信息会显示在悬浮窗里。

**翻译出来的公式是乱码 / 不显示？**
结果面板靠 KaTeX 渲染，如果是用旧的打包方式生成的 app，资源可能没打进去。用 `scripts/build-app.sh` 重新打包即可。

**能自定义快捷键吗？**
目前固定 `F2`，还不支持修改（欢迎 PR）。

**为什么截图发出去的是图片，不是本地 OCR？**
直接发原图给视觉模型，省掉本地 OCR 这一步，公式、表格、排版都能保留得更好，代码量也少得多。

**有 Windows / Linux 版吗？**
还没有，在计划里。这个应用大量依赖 AppKit 和 macOS 的截图、菜单栏机制，跨平台等于重写 UI 层和截图层，不是简单移植，详见下方 [TODO](#todo)。

---

## 隐私

- **截图只会发到你填的 API 地址**，应用没有别的任何网络请求（可以自己看代码，或者抓包）。
- **截图不落盘**：临时文件在请求完成后立即删除。
- **API Key 明文存在本地**，靠文件权限（只有你的账户能读）和磁盘加密保护。不用钥匙串的原因见上面的技术细节。如果你在共享电脑上使用，请留意这一点。
- 这是开源软件，代码都在这个仓库里，可以自己审。

---

## TODO

计划中的事，也欢迎你直接来认领：

- [ ] **Windows 版本** —— 目前 UI 层是 AppKit，截图走 macOS 自带的 `screencapture`，全局热键用 Carbon。要上 Windows，等于重写界面层、截图层和热键三块（可以用 WinUI / WPF + Win32 截图 API），翻译请求那部分逻辑是跨平台可复用的。
- [ ] **多窗口** —— 现在所有结果都复用一个悬浮窗（好处是位置固定、方便连续对照）。计划支持同时开多个独立窗口，每个窗口锁住一次翻译结果，方便把多段内容并排放着看。

---

## 参与贡献

欢迎 Issue 和 PR。提交前请确保 `swift build` 能通过。比较大的改动建议先开个 Issue 聊聊，避免白做。

---

## 许可证

[MIT](LICENSE) —— 可以自由使用、修改、分发、商用，保留版权声明即可。

打包进应用的第三方库（KaTeX、marked）都是 MIT，声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

---

## English

This app is also documented in English: **[README.en.md](README.en.md)**

[download]: https://github.com/xiaoxing2001/SnapTranslate/releases/latest
