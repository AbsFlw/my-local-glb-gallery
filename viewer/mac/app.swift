// GLB 画廊 · macOS 原生外壳
// 用 WKWebView 加载内置 HTML，通过自定义 scheme "glbviewer://" 直接读磁盘上的 .glb，
// 因此不需要本地 http 服务器、不占端口，file:// 的 CORS 问题也一并绕过。
//
// 编译: bash viewer/mac/build-app.sh
// 用法: 双击 "GLB Viewer.app"，或 open -a "GLB Viewer" ~/某个资产目录
import Cocoa
import WebKit
import UniformTypeIdentifiers

let APP_SCHEME = "glbviewer"
let APP_HOST = "local"

// MARK: - 资产扫描

struct Asset {
    let name: String
    let relPath: String   // 相对 root，正斜杠
    let bytes: Int
    let hasForma: Bool
}

enum MIME {
    static func of(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs":   return "text/javascript; charset=utf-8"
        case "css":         return "text/css; charset=utf-8"
        case "json", "map": return "application/json; charset=utf-8"
        case "glb":         return "model/gltf-binary"
        case "gltf":        return "model/gltf+json"
        case "png":         return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp":        return "image/webp"
        case "ktx2":        return "image/ktx2"
        case "hdr":         return "image/vnd.radiance"
        case "forma":       return "text/plain; charset=utf-8"
        case "svg":         return "image/svg+xml"
        default:            return "application/octet-stream"
        }
    }
}

func scanAssets(root: URL) -> [Asset] {
    let fm = FileManager.default
    var out: [Asset] = []
    let basePath = root.standardizedFileURL.path

    func walk(_ dir: URL) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .nameKey, .fileSizeKey]
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                        options: [.skipsHiddenFiles]) else { return }
        for e in entries.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            let v = try? e.resourceValues(forKeys: Set(keys))
            if v?.isDirectory == true {
                walk(e)
            } else if e.pathExtension.lowercased() == "glb" {
                let full = e.standardizedFileURL.path
                guard full.hasPrefix(basePath) else { continue }
                var rel = String(full.dropFirst(basePath.count))
                if rel.hasPrefix("/") { rel.removeFirst() }
                let forma = (full as NSString).deletingPathExtension + ".forma"
                out.append(Asset(name: e.deletingPathExtension().lastPathComponent,
                                 relPath: rel,
                                 bytes: v?.fileSize ?? 0,
                                 hasForma: fm.fileExists(atPath: forma)))
            }
        }
    }
    // root 本身就是单个 .glb 文件
    if root.pathExtension.lowercased() == "glb" {
        let parent = root.deletingLastPathComponent()
        out.append(Asset(name: root.deletingPathExtension().lastPathComponent,
                         relPath: root.lastPathComponent,
                         bytes: (try? root.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0,
                         hasForma: fm.fileExists(atPath: (root.path as NSString).deletingPathExtension + ".forma")))
        _ = parent
        return out
    }
    walk(root)
    return out
}

func jsonEscape(_ s: String) -> String {
    var out = ""
    for c in s.unicodeScalars {
        switch c {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default:
            if c.value < 0x20 { out += String(format: "\\u%04x", c.value) }
            else { out.unicodeScalars.append(c) }
        }
    }
    return out
}

func manifestData(root: URL?, assets: [Asset]) -> Data {
    var parts: [String] = []
    for a in assets {
        parts.append("""
        {"name":"\(jsonEscape(a.name))","file":"\(jsonEscape(a.relPath))","bytes":\(a.bytes),"hasForma":\(a.hasForma)}
        """)
    }
    // 目录名作为分组：GameAssets/SimpleGeometryModels/Furniture/X.glb → group/subgroup
    let body = """
    {"generatedAt":"\(ISO8601DateFormatter().string(from: Date()))","count":\(assets.count),\
    "totalBytes":\(assets.reduce(0) { $0 + $1.bytes }),\
    "root":"\(jsonEscape(root?.path ?? ""))","app":true,\
    "items":[\(parts.joined(separator: ","))]}
    """
    return body.data(using: .utf8) ?? Data()
}

// MARK: - 自定义 scheme: 页面资源 + 磁盘资产

final class SchemeHandler: NSObject, WKURLSchemeHandler {
    var root: URL?
    private let webRoot: URL

    override init() {
        webRoot = Bundle.main.resourceURL!.appendingPathComponent("web", isDirectory: true)
        super.init()
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let path = url.path.isEmpty ? "/index.html" : url.path

        if path == "/" || path == "/index.html" {
            return sendFile(task, webRoot.appendingPathComponent("index.html"))
        }
        if path == "/manifest.json" {
            let assets = root.map { scanAssets(root: $0) } ?? []
            return send(task, mime: "application/json; charset=utf-8", data: manifestData(root: root, assets: assets))
        }
        if path.hasPrefix("/assets/") {
            guard let root else { return send(task, status: 404, mime: "text/plain", data: Data("no folder opened".utf8)) }
            let rel = String(path.dropFirst("/assets/".count))
            let target = root.appendingPathComponent(rel).standardizedFileURL
            // 防目录穿越
            guard target.path.hasPrefix(root.standardizedFileURL.path) else {
                return send(task, status: 403, mime: "text/plain", data: Data("forbidden".utf8))
            }
            return sendFile(task, target)
        }
        // 其余（vendor/*.js、图片等）从 .app 内资源读
        let rel = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let target = webRoot.appendingPathComponent(rel).standardizedFileURL
        guard target.path.hasPrefix(webRoot.path) else {
            return send(task, status: 403, mime: "text/plain", data: Data("forbidden".utf8))
        }
        sendFile(task, target)
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private func sendFile(_ task: WKURLSchemeTask, _ url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            return send(task, status: 404, mime: "text/plain", data: Data("404 \(url.lastPathComponent)".utf8))
        }
        send(task, mime: MIME.of(url.path), data: data)
    }

    private func send(_ task: WKURLSchemeTask, status: Int = 200, mime: String, data: Data) {
        guard let url = task.request.url,
              let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                         headerFields: ["Content-Type": mime,
                                                        "Content-Length": "\(data.count)",
                                                        "Access-Control-Allow-Origin": "*",
                                                        "Cache-Control": "no-store"]) else { return }
        task.didReceive(resp)
        task.didReceive(data)
        task.didFinish()
    }
}

// MARK: - 支持拖放目录 / glb 的 WebView

final class DropWebView: WKWebView {
    var onDrop: (([URL]) -> Void)?

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        urls(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let u = urls(from: sender)
        guard !u.isEmpty else { return false }
        onDrop?(u)
        return true
    }

    private func urls(from info: NSDraggingInfo) -> [URL] {
        let opts: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: opts) as? [URL]) ?? []
    }
}

// MARK: - App

final class AppController: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private var window: NSWindow!
    private var webView: DropWebView!
    private var handler: SchemeHandler!
    private var pendingSelection: String?

    private var root: URL?

    private func setRoot(_ url: URL, persist: Bool = true) {
        root = url
        handler.root = url
        // 只有"打开文件夹"这种显式操作才记为下次启动的默认目录
        if persist { UserDefaults.standard.set(url.path, forKey: "lastRoot") }
        window?.title = "GLB 画廊 — \(url.lastPathComponent)"
    }

    // 首次启动的默认目录：上次用过的 → 命令行参数 → .app 附近的 GameAssets → ~
    private func initialRoot() -> URL? {
        let fm = FileManager.default
        if let saved = UserDefaults.standard.string(forKey: "lastRoot"), fm.fileExists(atPath: saved) {
            return URL(fileURLWithPath: saved)
        }
        for arg in CommandLine.arguments.dropFirst() where !arg.hasPrefix("-") {
            if fm.fileExists(atPath: arg) { return URL(fileURLWithPath: arg) }
        }
        var dir = Bundle.main.bundleURL.deletingLastPathComponent()
        for _ in 0..<4 {
            for name in ["GameAssets", "assets", "Assets"] {
                let cand = dir.appendingPathComponent(name)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: cand.path, isDirectory: &isDir), isDir.boolValue { return cand }
            }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let cfg = WKWebViewConfiguration()
        handler = SchemeHandler()
        cfg.setURLSchemeHandler(handler, forURLScheme: APP_SCHEME)
        cfg.userContentController.add(self, name: "glbviewer")
        cfg.preferences.setValue(true, forKey: "developerExtrasEnabled")

        let frame = NSRect(x: 0, y: 0, width: 1320, height: 900)
        window = NSWindow(contentRect: frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "GLB 画廊"
        window.minSize = NSSize(width: 720, height: 480)
        window.center()
        window.setFrameAutosaveName("GLBViewerWindow")

        webView = DropWebView(frame: frame, configuration: cfg)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.onDrop = { [weak self] urls in self?.open(urls.first) }
        webView.navigationDelegate = self
        window.contentView = webView

        if let r = initialRoot() { setRoot(r, persist: false) }
        load()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func load() {
        let url = URL(string: "\(APP_SCHEME)://\(APP_HOST)/index.html")!
        webView.load(URLRequest(url: url))
    }

    private func reload() {
        if webView.url == nil { load() } else { webView.reload() }
    }

    // 支持 open -a "GLB Viewer" <目录|.glb>
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first else { return }
        open(first)
    }

    private func open(_ url: URL?) {
        guard let url else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            setRoot(url)
            reload()
        } else if url.pathExtension.lowercased() == "glb" {
            let name = url.deletingPathExtension().lastPathComponent
            let enc = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
            // 已在当前根目录里 → 只跳到该模型，不重新扫描
            if let root, url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path) {
                webView.evaluateJavaScript("location.hash = '#\(enc)'", completionHandler: nil)
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
                return
            }
            pendingSelection = url.deletingPathExtension().lastPathComponent
            setRoot(url.deletingLastPathComponent(), persist: false)
            reload()
        }
    }

    @objc private func openFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择资产文件夹"
        panel.prompt = "打开"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        var types: [UTType] = [.folder]
        if let glb = UTType(filenameExtension: "glb") { types.append(glb) }
        panel.allowedContentTypes = types
        if let root { panel.directoryURL = root }
        panel.begin { [weak self] resp in
            guard resp == .OK, let url = panel.url else { return }
            self?.open(url)
        }
    }

    // 页面 → 原生
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
        switch action {
        case "pickFolder": openFolder()
        case "reload": pendingSelection = nil; reload()
        case "reveal":
            if let root { NSWorkspace.shared.activateFileViewerSelecting([root]) }
        default: break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 GLB 画廊", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "打开文件夹…", action: #selector(openFolder), keyEquivalent: "o")
        appMenu.addItem(withTitle: "重新载入", action: #selector(reloadAction), keyEquivalent: "r")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 GLB 画廊", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editItem.submenu = edit

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let win = NSMenu(title: "窗口")
        win.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = win

        NSApp.mainMenu = main
        NSApp.windowsMenu = win
    }

    @objc private func reloadAction() { reload() }

    // 页面加载完 → 若来自 Finder 双击 .glb，定位到那个模型
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let sel = pendingSelection else { return }
        pendingSelection = nil
        let enc = sel.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? sel
        webView.evaluateJavaScript("location.hash = '#\(enc)'", completionHandler: nil)
    }
}

// MARK: - 自检模式（不启动 GUI，方便脚本/CI 验证扫描逻辑）

if CommandLine.arguments.contains("--selftest") {
    let target = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") } ?? "."
    let url = URL(fileURLWithPath: target).standardizedFileURL
    let assets = scanAssets(root: url)
    FileHandle.standardOutput.write(manifestData(root: url, assets: assets))
    print("")
    exit(assets.isEmpty ? 1 : 0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
