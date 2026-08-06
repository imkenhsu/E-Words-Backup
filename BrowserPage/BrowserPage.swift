import AppKit
import WebKit

@main
struct BrowserPageMain {
    static func main() {
        let application = NSApplication.shared
        let delegate = BrowserPageApp()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.mainMenu = makeMainMenu(delegate: delegate)
        application.run()
    }

    private static func makeMainMenu(delegate: BrowserPageApp) -> NSMenu {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "ETF拯救世界")
        appMenu.addItem(
            withTitle: "退出 ETF拯救世界",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let reloadItem = NSMenuItem(
            title: "刷新最新发言",
            action: #selector(BrowserPageApp.reloadArchive(_:)),
            keyEquivalent: "r"
        )
        reloadItem.target = delegate
        fileMenu.addItem(reloadItem)
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        let minimizeItem = NSMenuItem(
            title: "最小化",
            action: #selector(NSWindow.miniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(minimizeItem)
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu
        return mainMenu
    }
}

final class BrowserPageApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true

        let contentView = NSView()
        contentView.addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            webView.topAnchor.constraint(equalTo: contentView.topAnchor),
            webView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        let refreshButton = NSButton(title: "刷新", target: self, action: #selector(reloadArchive(_:)))
        refreshButton.bezelStyle = .rounded
        refreshButton.font = .systemFont(ofSize: 13, weight: .semibold)
        refreshButton.toolTip = "刷新最新发言（⌘R）"
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(refreshButton)
        NSLayoutConstraint.activate([
            refreshButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            refreshButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18)
        ])

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "ETF拯救世界"
        window.contentView = contentView
        window.makeKeyAndOrderFront(nil)

        NSApp.activate(ignoringOtherApps: true)
        loadArchive()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc func reloadArchive(_ sender: Any?) {
        loadArchive()
    }

    private func loadArchive() {
        guard let archiveURL = latestArchiveURL() ?? Bundle.main.url(forResource: "qieman-post-details", withExtension: "html") else {
            showMissingArchiveAlert()
            return
        }
        webView.loadFileURL(archiveURL, allowingReadAccessTo: archiveURL.deletingLastPathComponent())
    }

    private func latestArchiveURL() -> URL? {
        let repositoryDirectory = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let archiveURL = repositoryDirectory.appendingPathComponent("output/qieman-post-details.html")
        return FileManager.default.fileExists(atPath: archiveURL.path) ? archiveURL : nil
    }

    private func showMissingArchiveAlert() {
        let alert = NSAlert()
        alert.messageText = "未找到离线发言数据"
        alert.informativeText = "请重新运行 build_app.sh，将最新抓取结果打包到应用中。"
        alert.addButton(withTitle: "退出")
        alert.runModal()
        NSApp.terminate(nil)
    }
}

extension BrowserPageApp: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        window.title = webView.title?.isEmpty == false ? webView.title! : "ETF拯救世界"
    }
}
