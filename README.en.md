# SnapTranslate

[中文](README.md) · **English**

> Press one key, frame the text you can't read, and the translation appears right next to it.

A tiny macOS menu bar app. **Press `F2`, drag to select any part of your screen, and the app sends that screenshot to a vision-capable LLM you configure. The translation streams into a floating panel as it is generated.**

No copy-paste, no switching windows. Papers, error messages, game UIs, foreign web pages, text inside images — if you can capture it, you can translate it.

- Lives in the menu bar. No Dock icon, no main window.
- Markdown support (headings, lists, tables, code blocks) and math rendering via KaTeX.
- 9 background themes, custom colors, frosted-glass blur, plus adjustable font size, paragraph spacing and font family.
- Pure Swift, roughly 1 MB.

**Open source and free — but you need to bring your own LLM API key** (explained below).

[Download the latest release][download] · [Build from source](#2-build-from-source-developers) · [FAQ](#faq)

---

## Two ways to use it

| You are | Take this path |
| --- | --- |
| Just want to use it | [**1. Download and run**](#1-download-and-run-regular-users) |
| Want to read, modify or build the code | [**2. Build from source**](#2-build-from-source-developers) |

---

## 1. Download and run (regular users)

### Step 1 — Download

Open the [Releases][download] page and download the latest `SnapTranslate-x.y.z-macos.zip`. Unzip it to get `截图翻译.app` (the app's display name is Chinese: "Screenshot Translate").

Drag it into your `Applications` folder — or anywhere else, it does not care.

### Step 2 — First launch (macOS will block it once; this is expected)

If you see *"Cannot be opened because Apple cannot check it for malicious software"*, don't panic. That is not a virus warning. It simply means this project **does not pay for an Apple Developer signature** (99 USD/year).

Get past it in either of these ways:

- **Right-click `截图翻译.app` → Open → then click "Open" again** in the dialog.
- Or: open **System Settings → Privacy & Security**, scroll down to *Security*, and click **Open Anyway**.

You only have to do this once. After that, a normal double-click works.

No window will appear after launch. Look at the **menu bar in the top-right corner** — a 「译」 ("translate") item shows up there. Click it for the menu.

### Step 3 — Grant Screen Recording permission

The first time you press `F2`, macOS asks whether the app may record your screen. Allow it.

If nothing pops up and `F2` does nothing, enable it manually:

> System Settings → Privacy & Security → **Screen Recording** → switch on「截图翻译」

⚠️ **After granting, quit the app and reopen it.** The permission does not take effect in the running process. This is a macOS quirk, not a bug in this app.

If the switch is already on but the app still says it lacks permission, that entry is probably left over from an older build. Remove it with the **−** button, relaunch the app, and let macOS register it again.

### Step 4 — Add your own API key (the crucial step)

The app does not provide translation itself. It is a remote control: **the translation is done by a cloud LLM, so you need your own API key.**

**DeepSeek is the recommended provider** — reachable from mainland China, cheap, and you can sign up in a minute.

1. Open <https://platform.deepseek.com/usage> and sign in or register.
2. Go to **API Keys**, create one, and copy it (`sk-...`, shown only once).
3. Back in the app, click 「译」 in the menu bar → **Settings…**, and fill in:

| Field | Value | Notes |
| --- | --- | --- |
| **API 地址** (API endpoint) | `https://api.deepseek.com` | `https://api.deepseek.com/v1` works too; the app fills in the rest of the path |
| **模型** (Model) | a model that accepts **image input** | ⚠️ It must be able to see images; text-only models fail. Model names change over time — use the model list in the console |
| **目标语言** (Target language) | `简体中文` | Whatever language you want the output in |
| **API Key** | `sk-...` | The key you copied above |

Click **Save**. Tick *"Set as default"* to keep these settings across launches.

> The **Prompt** field holds the instruction sent to the model and is fully editable. `{{targetLanguage}}` inside it is replaced with your target language at request time.

**Other providers work too.** OpenAI, Alibaba Cloud Model Studio, or any OpenAI-compatible relay — as long as the endpoint is OpenAI-compatible and the model accepts images. The author has tested `deepseek-flash` on Alibaba Cloud MaaS and OpenAI's `gpt-4o` family.

### Step 5 — Use it

Press `F2` → the cursor becomes a crosshair → drag to select the area to translate → release.

The result appears in a small panel at the top-right of your selection and streams in as it is generated. Drag the panel anywhere; the next capture updates the same panel in place, without moving it.

The toolbar at the top of the panel controls appearance: rendered text vs. original, font size, paragraph spacing, font family, and background theme.

### Uninstalling

Quit the app → delete `截图翻译.app` → delete `~/Library/Application Support/SnapTranslate` (settings and API key live there).

---

## 2. Build from source (developers)

### Requirements

- macOS 13 or later
- Xcode, or just the Command Line Tools: `xcode-select --install`
- No CocoaPods, no npm, no other dependencies

### Run it

```bash
git clone https://github.com/xiaoxing2001/SnapTranslate.git
cd SnapTranslate

swift build             # compile
swift run SnapTranslate # run
```

The first build takes a minute or two. When it runs, the same 「译」 item appears in the menu bar.

Set `SNAP_TRANSLATE_PERF=1` to print per-stage timings, which helps you find out where the latency is:

```bash
SNAP_TRANSLATE_PERF=1 swift run SnapTranslate
```

### Package a distributable .app

```bash
scripts/build-app.sh                  # native architecture
UNIVERSAL=1 scripts/build-app.sh      # Apple silicon + Intel universal binary
```

Output lands in `dist/`: `截图翻译.app` plus a `SnapTranslate-x.y.z-macos.zip`.

The script compiles, copies the binary and `Info.plist`, bundles the KaTeX resources, signs, and zips. It uses an ad-hoc signature (`codesign -s -`) by default, which is fine for personal use.

### Signing (read this if you want "double-click and it just works")

macOS Gatekeeper checks apps downloaded from the internet. There are three options:

| Approach | Cost | What users see |
| --- | --- | --- |
| Unsigned / ad-hoc | Free | Must right-click → Open on first launch |
| **Developer ID + notarization** | 99 USD/year | **Double-click, zero prompts** |
| Install via Homebrew or another CLI channel | Free | No download quarantine flag, so no block |

If you later get an Apple Developer account, point the script at your certificate:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-app.sh
notarytool submit dist/SnapTranslate-x.y.z-macos.zip \
  --apple-id you@example.com --team-id TEAMID --password APP_SPECIFIC_PASSWORD --wait
xcrun stapler staple dist/截图翻译.app
```

### Local self-signed certificate (optional)

With ad-hoc signing, every rebuild changes the binary's identity, so **Screen Recording permission is lost each time** and you have to re-grant it. To avoid that, create a local self-signed certificate and bind the permission to the certificate instead of the binary:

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

Do not drop `-certpbe/-keypbe/-macalg`: OpenSSL 3 exports p12 with AES-256 by default, while macOS `security import` only understands SHA-1/3DES and will otherwise report a bogus "wrong password".

The `signing/` directory holds a private key. It is already excluded in `.gitignore` — **never commit it**.

### Project layout

```
Sources/SnapTranslate/
├── main.swift              Entry point, config, API client, settings UI, result panel
├── DisplayStyle.swift      Font size / spacing / family / background theme + persistence
├── ThemePicker.swift       Theme color popover, frosted-glass panel background
├── WebBridge.swift         WKWebView message bridge, CSS font & color mapping
└── Resources/katex/        KaTeX + marked + fonts (bundled into the app)
    └── panel.html          Result panel: Markdown parsing and math rendering
App/Info.plist              App metadata (LSUIElement = menu bar app)
scripts/build-app.sh        One-command packaging
```

<details>
<summary><b>How it works (click to expand)</b></summary>

**Flow**: `F2` → `screencapture -i` for the selection → PNG read and base64-encoded → assembled into an OpenAI-compatible `POST /v1/chat/completions` request → SSE streamed and parsed → rendered into a `WKWebView` with marked for Markdown and KaTeX for math.

**Why a WebView**: KaTeX emits HTML/CSS, and a native `NSTextView` cannot lay out mathematics (`\mathcal` and friends have no Unicode equivalent at all). The cost is roughly 660 KB of extra bundle size, and text selection behaves slightly differently from a native control.

**Performance** (measured with Alibaba Cloud MaaS / deepseek-flash; the bottleneck is network round-trip):

| Stage | Time |
| --- | --- |
| Capture + base64 + JSON assembly | < 10 ms |
| First content chunk | ~670 ms (with "thinking" disabled) |
| Markdown / math rendering | < 10 ms |

The model's "thinking" phase is off by default: measured end-to-end time drops from ~11 s to ~1 s. Translation needs no reasoning, and reasoning only delays the first token.

**API compatibility**: requests set `stream: true`; if the model does not stream (returns a non-SSE body), the response is read in full and then parsed. With thinking disabled, the request also sends `thinking: {"type":"disabled"}` and `reasoning_effort: "none"`. Servers that do not know these fields usually ignore them; if a strict server rejects them with a 400, the app retries once without them.

**Local files**: the API key lives at `~/Library/Application Support/SnapTranslate/api-key` (file mode `0600`, directory `0700`); everything else is in `UserDefaults` (bundle id `com.snaptranslate.app`). Screenshots exist only briefly in the system temp directory and are deleted as soon as the request finishes.

**Why not the Keychain**: the Keychain validates the caller against per-item ACLs, and a local self-signed identity changes on every rebuild, which triggers endless "enter your login keychain password" prompts. Using the data-protection keychain instead requires the restricted `keychain-access-groups` entitlement, available only with a real Developer ID and provisioning profile.

</details>

---

## FAQ

**Pressing F2 does nothing.**
On MacBooks, `F2` adjusts screen brightness by default. Press `Fn + F2`, or enable *"Use F1, F2, etc. keys as standard function keys"* in System Settings → Keyboard. Another app may also have claimed the shortcut.

**F2 flashes the screen but no panel appears.**
The Screen Recording permission has not taken effect. Switch it off and on in System Settings, then **quit and relaunch the app**.

**It spins forever or shows an error.**
Check in order: endpoint URL → model name → whether the model accepts images → whether your key has credit. Error messages are shown inside the panel.

**Math shows up as garbage or not at all.**
The panel renders math with KaTeX; an app built with an older packaging step may be missing the bundled resources. Repackage with `scripts/build-app.sh`.

**Can I change the shortcut?**
`F2` is currently hard-coded (PRs welcome).

**Why send the image instead of running OCR locally?**
Sending the original image preserves formulas, tables and layout far better, removes an entire OCR dependency, and keeps the code small.

**Is there a Windows or Linux build?**
Not yet — it is on the roadmap. This app leans heavily on AppKit, macOS `screencapture` and Carbon hotkeys; porting it means rewriting the UI, capture and hotkey layers. See [TODO](#todo).

---

## Privacy

- **Screenshots go only to the API endpoint you configure.** The app makes no other network requests — read the code, or capture the traffic yourself.
- **Screenshots are not persisted**: the temp file is deleted as soon as the request completes.
- **The API key is stored in plaintext locally**, protected by file permissions (only your user can read it) and disk encryption. The reasoning is in the technical notes above. Keep that in mind on a shared machine.
- This is open source; the entire implementation is in this repository for you to audit.

---

## TODO

Planned work — feel free to claim any of it:

- [ ] **Windows version** — the UI layer is AppKit, capture uses macOS `screencapture`, and the global hotkey uses Carbon. A Windows build means rewriting the UI layer, the capture layer and the hotkey layer (WinUI/WPF plus a Win32 capture API would work); the request/streaming logic is portable as-is.
- [ ] **Multiple windows** — today every result reuses one floating panel, which keeps its position and makes back-to-back comparisons easy. The plan is to allow several independent windows, each pinned to one translation, so different passages can sit side by side.

---

## Contributing

Issues and pull requests are welcome. Please make sure `swift build` passes before submitting. For larger changes, open an issue first so we can agree on the approach.

---

## License

[MIT](LICENSE) — use it, modify it, redistribute it, sell it; just keep the copyright notice.

The bundled third-party libraries (KaTeX, marked) are MIT as well; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

[download]: https://github.com/xiaoxing2001/SnapTranslate/releases/latest
