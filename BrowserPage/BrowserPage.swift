import AppKit
import WebKit

private extension NSToolbarItem.Identifier {
    static let toggleSidebar = NSToolbarItem.Identifier("toggleSidebar")
    static let search = NSToolbarItem.Identifier("search")
    static let searchNavigation = NSToolbarItem.Identifier("searchNavigation")
    static let searchStatus = NSToolbarItem.Identifier("searchStatus")
    static let appearance = NSToolbarItem.Identifier("appearance")
    static let textSize = NSToolbarItem.Identifier("textSize")
    static let refresh = NSToolbarItem.Identifier("refresh")
}

private enum PreferenceKey {
    static let windowFrame = "ETFMainWindow"
    static let pageZoom = "reader.pageZoom"
    static let scrollY = "reader.scrollY"
    static let currentPostId = "reader.currentPostId"
    static let appearance = "reader.appearance"
}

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

        // 应用菜单
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "ETF拯救世界")
        let aboutItem = NSMenuItem(
            title: "关于 ETF拯救世界",
            action: #selector(BrowserPageApp.showAbout(_:)),
            keyEquivalent: ""
        )
        aboutItem.target = delegate
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "隐藏 ETF拯救世界",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        let hideOthersItem = appMenu.addItem(
            withTitle: "隐藏其他",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(
            withTitle: "全部显示",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "退出 ETF拯救世界",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 文件菜单
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let reloadItem = NSMenuItem(
            title: "刷新最新发言",
            action: #selector(BrowserPageApp.reloadArchive(_:)),
            keyEquivalent: "r"
        )
        reloadItem.target = delegate
        fileMenu.addItem(reloadItem)

        let revealItem = NSMenuItem(
            title: "在访达中显示数据文件",
            action: #selector(BrowserPageApp.revealArchiveInFinder(_:)),
            keyEquivalent: "R"
        )
        revealItem.keyEquivalentModifierMask = [.command, .shift]
        revealItem.target = delegate
        fileMenu.addItem(revealItem)

        fileMenu.addItem(.separator())

        let printItem = NSMenuItem(
            title: "打印 / 导出 PDF…",
            action: #selector(BrowserPageApp.printDocument(_:)),
            keyEquivalent: "p"
        )
        printItem.target = delegate
        fileMenu.addItem(printItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(
            withTitle: "关闭窗口",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 编辑菜单（支持标准复制/粘贴/全选/查找）
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())

        let findItem = NSMenuItem(
            title: "全文搜索…",
            action: #selector(BrowserPageApp.focusSearch(_:)),
            keyEquivalent: "f"
        )
        findItem.target = delegate
        editMenu.addItem(findItem)

        let findNextItem = NSMenuItem(
            title: "查找下一个",
            action: #selector(BrowserPageApp.findNext(_:)),
            keyEquivalent: "g"
        )
        findNextItem.target = delegate
        editMenu.addItem(findNextItem)

        let findPrevItem = NSMenuItem(
            title: "查找上一个",
            action: #selector(BrowserPageApp.findPrevious(_:)),
            keyEquivalent: "G"
        )
        findPrevItem.keyEquivalentModifierMask = [.command, .shift]
        findPrevItem.target = delegate
        editMenu.addItem(findPrevItem)

        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 显示菜单
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "显示")

        let sidebarItem = NSMenuItem(
            title: "切换目录侧边栏",
            action: #selector(BrowserPageApp.toggleSidebar(_:)),
            keyEquivalent: "s"
        )
        sidebarItem.keyEquivalentModifierMask = [.command, .option]
        sidebarItem.target = delegate
        viewMenu.addItem(sidebarItem)

        let toggleAllPostsItem = NSMenuItem(
            title: "展开 / 收起全部长文",
            action: #selector(BrowserPageApp.toggleAllPosts(_:)),
            keyEquivalent: "e"
        )
        toggleAllPostsItem.keyEquivalentModifierMask = [.command, .option]
        toggleAllPostsItem.target = delegate
        viewMenu.addItem(toggleAllPostsItem)

        let appearanceItem = NSMenuItem(
            title: "切换外观（跟随系统 / 深色 / 浅色）",
            action: #selector(BrowserPageApp.cycleAppearance(_:)),
            keyEquivalent: "t"
        )
        appearanceItem.keyEquivalentModifierMask = [.command, .option]
        appearanceItem.target = delegate
        viewMenu.addItem(appearanceItem)

        viewMenu.addItem(.separator())

        let zoomInItem = NSMenuItem(
            title: "放大字体",
            action: #selector(BrowserPageApp.zoomIn(_:)),
            keyEquivalent: "+"
        )
        zoomInItem.target = delegate
        viewMenu.addItem(zoomInItem)

        let zoomOutItem = NSMenuItem(
            title: "缩小字体",
            action: #selector(BrowserPageApp.zoomOut(_:)),
            keyEquivalent: "-"
        )
        zoomOutItem.target = delegate
        viewMenu.addItem(zoomOutItem)

        let zoomResetItem = NSMenuItem(
            title: "实际大小",
            action: #selector(BrowserPageApp.zoomReset(_:)),
            keyEquivalent: "0"
        )
        zoomResetItem.target = delegate
        viewMenu.addItem(zoomResetItem)

        viewMenu.addItem(.separator())

        let backToTopItem = NSMenuItem(
            title: "回到顶部",
            action: #selector(BrowserPageApp.scrollToTop(_:)),
            keyEquivalent: String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        )
        backToTopItem.target = delegate
        viewMenu.addItem(backToTopItem)

        viewMenu.addItem(.separator())
        let fullScreenItem = viewMenu.addItem(
            withTitle: "进入全屏幕",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f"
        )
        fullScreenItem.keyEquivalentModifierMask = [.command, .control]

        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 窗口菜单
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(
            withTitle: "最小化",
            action: #selector(NSWindow.miniaturize(_:)),
            keyEquivalent: "m"
        )
        windowMenu.addItem(
            withTitle: "缩放",
            action: #selector(NSWindow.performZoom(_:)),
            keyEquivalent: ""
        )
        windowMenu.addItem(.separator())
        windowMenu.addItem(
            withTitle: "前置全部窗口",
            action: #selector(NSApplication.arrangeInFront(_:)),
            keyEquivalent: ""
        )
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)
        NSApp.windowsMenu = windowMenu

        return mainMenu
    }
}

final class BrowserPageApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var searchToolbarItem: NSSearchToolbarItem?
    private var searchNavControl: NSSegmentedControl?
    private var searchStatusLabel: NSTextField?
    private var appearanceButton: NSButton?

    private var currentArchiveURL: URL?
    private var isUsingLiveArchive = false
    private var loadedFileModificationDate: Date?
    private var fileCheckTimer: Timer?
    private var searchDebounceTimer: Timer?
    private var pendingRestoreState: (scrollY: Double, postId: String?, searchQuery: String?)?
    private var currentSearchQuery = ""
    private var currentAppearance = "system"
    private var hasDetectedFileUpdate = false

    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        let userContentController = WKUserContentController()
        userContentController.add(self, name: "reader")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = userContentController
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        let savedZoom = defaults.double(forKey: PreferenceKey.pageZoom)
        webView.pageZoom = savedZoom >= 0.7 && savedZoom <= 2.0 ? savedZoom : 1.0

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 840),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 760, height: 520)
        window.title = "ETF拯救世界"
        window.toolbarStyle = .unified
        window.delegate = self
        window.contentView = webView

        let toolbar = NSToolbar(identifier: "ETFReaderToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar

        if !window.setFrameUsingName(PreferenceKey.windowFrame) {
            window.center()
        }
        window.setFrameAutosaveName(PreferenceKey.windowFrame)

        if let savedAppearance = defaults.string(forKey: PreferenceKey.appearance) {
            applyWindowAppearance(savedAppearance)
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        let savedScrollY = defaults.double(forKey: PreferenceKey.scrollY)
        let savedPostId = defaults.string(forKey: PreferenceKey.currentPostId)
        if savedScrollY > 0 || (savedPostId?.isEmpty == false) {
            pendingRestoreState = (savedScrollY, savedPostId, nil)
        }

        loadArchive()
        startFileMonitor()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        fileCheckTimer?.invalidate()
        searchDebounceTimer?.invalidate()
    }

    // MARK: - Actions

    @objc func reloadArchive(_ sender: Any?) {
        captureReadingState { [weak self] state in
            guard let self else { return }
            self.pendingRestoreState = (state.scrollY, state.postId, self.currentSearchQuery.isEmpty ? nil : self.currentSearchQuery)
            self.hasDetectedFileUpdate = false
            self.loadArchive()
        }
    }

    @objc func revealArchiveInFinder(_ sender: Any?) {
        guard let url = currentArchiveURL ?? latestArchiveURL() ?? Bundle.main.url(forResource: "qieman-post-details", withExtension: "html") else {
            NSSound.beep()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func printDocument(_ sender: Any?) {
        let printInfo = NSPrintInfo.shared
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = true
        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    @objc func showAbout(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1"
        let sourceText: String
        if let url = currentArchiveURL {
            sourceText = isUsingLiveArchive ? "实时目录：\(url.path)" : "应用内离线快照"
        } else {
            sourceText = "未加载"
        }
        let alert = NSAlert()
        alert.messageText = "ETF拯救世界（macOS \(version)）"
        alert.informativeText = """
        当前数据源：\(sourceText)

        常用快捷键：
        • ⌘F 全文搜索（⌘G / ⇧⌘G 跳转匹配）
        • ⌥⌘S 切换目录侧边栏
        • ⌥⌘T 切换深浅外观
        • ⌘+ / ⌘- / ⌘0 调节字号
        • ⌘R 刷新最新发言并保持当前阅读位置
        """
        alert.addButton(withTitle: "好的")
        alert.runModal()
    }

    @objc func focusSearch(_ sender: Any?) {
        if let searchItem = searchToolbarItem {
            searchItem.beginSearchInteraction()
            window.makeFirstResponder(searchItem.searchField)
        } else {
            webView.evaluateJavaScript("window.focusReaderSearch && window.focusReaderSearch();")
        }
    }

    @objc func findNext(_ sender: Any?) {
        webView.evaluateJavaScript("window.readerNextHit && window.readerNextHit();")
    }

    @objc func findPrevious(_ sender: Any?) {
        webView.evaluateJavaScript("window.readerPrevHit && window.readerPrevHit();")
    }

    @objc func handleSearchNavSegment(_ sender: NSSegmentedControl) {
        if sender.selectedSegment == 0 {
            findPrevious(sender)
        } else {
            findNext(sender)
        }
    }

    @objc func toggleSidebar(_ sender: Any?) {
        webView.evaluateJavaScript("window.toggleSidebar && window.toggleSidebar();")
    }

    @objc func toggleAllPosts(_ sender: Any?) {
        webView.evaluateJavaScript("window.toggleAllPosts && window.toggleAllPosts();")
    }

    @objc func cycleAppearance(_ sender: Any?) {
        webView.evaluateJavaScript("window.cycleAppearance && window.cycleAppearance();")
    }

    @objc func handleTextSizeSegment(_ sender: NSSegmentedControl) {
        if sender.selectedSegment == 0 {
            zoomOut(sender)
        } else {
            zoomIn(sender)
        }
    }

    @objc func zoomIn(_ sender: Any?) {
        setPageZoom(min(2.0, webView.pageZoom + 0.1))
    }

    @objc func zoomOut(_ sender: Any?) {
        setPageZoom(max(0.7, webView.pageZoom - 0.1))
    }

    @objc func zoomReset(_ sender: Any?) {
        setPageZoom(1.0)
    }

    @objc func scrollToTop(_ sender: Any?) {
        webView.evaluateJavaScript("window.scrollTo({ top: 0, behavior: 'smooth' });")
    }

    // MARK: - Archive Loading & File Monitoring

    private func loadArchive() {
        let liveURL = latestArchiveURL()
        isUsingLiveArchive = liveURL != nil
        guard let archiveURL = liveURL ?? Bundle.main.url(forResource: "qieman-post-details", withExtension: "html") else {
            showMissingArchiveAlert()
            return
        }
        currentArchiveURL = archiveURL
        loadedFileModificationDate = modificationDate(for: archiveURL)
        updateWindowSubtitle()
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

    private func modificationDate(for url: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attributes?[.modificationDate] as? Date
    }

    private func updateWindowSubtitle() {
        guard let url = currentArchiveURL else {
            window.subtitle = ""
            return
        }
        let sourceLabel = isUsingLiveArchive ? "实时目录" : "离线快照"
        if let modDate = modificationDate(for: url) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "MM-dd HH:mm"
            let timeText = formatter.string(from: modDate)
            window.subtitle = hasDetectedFileUpdate
                ? "\(sourceLabel) · 有新发言可刷新（⌘R）"
                : "\(sourceLabel) · 更新于 \(timeText)"
        } else {
            window.subtitle = sourceLabel
        }
    }

    private func startFileMonitor() {
        fileCheckTimer?.invalidate()
        fileCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.checkArchiveFileUpdated()
        }
    }

    private func checkArchiveFileUpdated() {
        guard isUsingLiveArchive, let url = currentArchiveURL, let previousDate = loadedFileModificationDate else {
            return
        }
        guard let latestDate = modificationDate(for: url), latestDate > previousDate else {
            return
        }
        if !hasDetectedFileUpdate {
            hasDetectedFileUpdate = true
            updateWindowSubtitle()
            webView.evaluateJavaScript("window.showUpdateBanner && window.showUpdateBanner();")
        }
    }

    private func setPageZoom(_ zoom: CGFloat) {
        let rounded = (zoom * 10).rounded() / 10
        webView.pageZoom = rounded
        defaults.set(Double(rounded), forKey: PreferenceKey.pageZoom)
    }

    private func applyWindowAppearance(_ mode: String) {
        currentAppearance = mode
        defaults.set(mode, forKey: PreferenceKey.appearance)
        switch mode {
        case "dark":
            window.appearance = NSAppearance(named: .darkAqua)
        case "light":
            window.appearance = NSAppearance(named: .aqua)
        default:
            window.appearance = nil
        }
        updateAppearanceButton()
    }

    private func updateAppearanceButton() {
        guard let button = appearanceButton else { return }
        let symbolName: String
        let tip: String
        switch currentAppearance {
        case "dark":
            symbolName = "moon.stars"
            tip = "当前外观：深色（点击切换，⌥⌘T）"
        case "light":
            symbolName = "sun.max"
            tip = "当前外观：浅色（点击切换，⌥⌘T）"
        default:
            symbolName = "circle.lefthalf.filled"
            tip = "当前外观：跟随系统（点击切换，⌥⌘T）"
        }
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tip)
        button.toolTip = tip
    }

    private func updateSearchUI(matchedPosts: Int, totalHits: Int, currentHit: Int, query: String) {
        let hasQuery = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !hasQuery {
            searchStatusLabel?.stringValue = ""
            searchStatusLabel?.isHidden = true
            searchNavControl?.isEnabled = false
            return
        }
        searchStatusLabel?.isHidden = false
        if totalHits > 0 {
            searchStatusLabel?.stringValue = "\(currentHit)/\(totalHits) 处 · \(matchedPosts) 篇"
            searchNavControl?.isEnabled = true
        } else if matchedPosts > 0 {
            searchStatusLabel?.stringValue = "\(matchedPosts) 篇"
            searchNavControl?.isEnabled = true
        } else {
            searchStatusLabel?.stringValue = "无匹配"
            searchNavControl?.isEnabled = false
        }
    }

    private func runSearchInWebView(_ query: String, jumpToFirst: Bool = false) {
        currentSearchQuery = query
        guard let data = try? JSONSerialization.data(withJSONObject: [query]),
              let arrayJSON = String(data: data, encoding: .utf8),
              arrayJSON.count >= 2 else { return }
        let quoted = String(arrayJSON.dropFirst().dropLast())
        let js = "window.readerSearch && window.readerSearch(\(quoted), { jump: \(jumpToFirst ? "true" : "false"), fromNative: true });"
        webView.evaluateJavaScript(js)
    }

    private func captureReadingState(completion: @escaping ((scrollY: Double, postId: String?)) -> Void) {
        webView.evaluateJavaScript("window.getReaderState ? window.getReaderState() : { scrollY: window.scrollY || 0 }") { [weak self] result, _ in
            var scrollY = 0.0
            var postId: String?
            if let dict = result as? [String: Any] {
                if let y = dict["scrollY"] as? Double {
                    scrollY = y
                } else if let y = dict["scrollY"] as? Int {
                    scrollY = Double(y)
                }
                if let id = dict["postId"] as? String, !id.isEmpty {
                    postId = id
                }
            }
            self?.defaults.set(scrollY, forKey: PreferenceKey.scrollY)
            self?.defaults.set(postId ?? "", forKey: PreferenceKey.currentPostId)
            completion((scrollY, postId))
        }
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

// MARK: - NSToolbarDelegate

extension BrowserPageApp: NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .toggleSidebar,
            .flexibleSpace,
            .search,
            .searchStatus,
            .searchNavigation,
            .flexibleSpace,
            .textSize,
            .appearance,
            .refresh
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .toggleSidebar:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let button = NSButton(
                image: NSImage(systemSymbolName: "sidebar.leading", accessibilityDescription: "切换目录")!,
                target: self,
                action: #selector(toggleSidebar(_:))
            )
            button.bezelStyle = .texturedRounded
            button.toolTip = "显示 / 隐藏目录侧边栏（⌥⌘S）"
            item.view = button
            item.label = "目录"
            return item

        case .search:
            let item = NSSearchToolbarItem(itemIdentifier: itemIdentifier)
            item.preferredWidthForSearchField = 280
            item.resignsFirstResponderWithCancel = true
            item.searchField.placeholderString = "全文搜索标题、正文或帖子 ID（⌘F）"
            item.searchField.delegate = self
            item.searchField.sendsSearchStringImmediately = false
            item.label = "搜索"
            searchToolbarItem = item
            return item

        case .searchStatus:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let label = NSTextField(labelWithString: "")
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.isHidden = true
            label.setContentHuggingPriority(.required, for: .horizontal)
            item.view = label
            item.label = "匹配数"
            searchStatusLabel = label
            return item

        case .searchNavigation:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let control = NSSegmentedControl(
                images: [
                    NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "上一个匹配")!,
                    NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "下一个匹配")!
                ],
                trackingMode: .momentary,
                target: self,
                action: #selector(handleSearchNavSegment(_:))
            )
            control.segmentStyle = .texturedRounded
            control.isEnabled = false
            control.setToolTip("上一个匹配（⇧⌘G）", forSegment: 0)
            control.setToolTip("下一个匹配（⌘G）", forSegment: 1)
            item.view = control
            item.label = "定位匹配"
            searchNavControl = control
            return item

        case .textSize:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let control = NSSegmentedControl(
                images: [
                    NSImage(systemSymbolName: "textformat.size.smaller", accessibilityDescription: "缩小字体")!,
                    NSImage(systemSymbolName: "textformat.size.larger", accessibilityDescription: "放大字体")!
                ],
                trackingMode: .momentary,
                target: self,
                action: #selector(handleTextSizeSegment(_:))
            )
            control.segmentStyle = .texturedRounded
            control.setToolTip("缩小字体（⌘-）", forSegment: 0)
            control.setToolTip("放大字体（⌘+）", forSegment: 1)
            item.view = control
            item.label = "字号"
            return item

        case .appearance:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let button = NSButton(
                image: NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: "切换外观")!,
                target: self,
                action: #selector(cycleAppearance(_:))
            )
            button.bezelStyle = .texturedRounded
            item.view = button
            item.label = "外观"
            appearanceButton = button
            updateAppearanceButton()
            return item

        case .refresh:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let button = NSButton(
                image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "刷新最新发言")!,
                target: self,
                action: #selector(reloadArchive(_:))
            )
            button.bezelStyle = .texturedRounded
            button.toolTip = "刷新最新发言（⌘R）"
            item.view = button
            item.label = "刷新"
            return item

        default:
            return nil
        }
    }
}

// MARK: - NSSearchFieldDelegate

extension BrowserPageApp: NSSearchFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSSearchField else { return }
        let query = field.stringValue
        searchDebounceTimer?.invalidate()
        searchDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
            self?.runSearchInWebView(query, jumpToFirst: false)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let query = (control as? NSSearchField)?.stringValue ?? ""
            searchDebounceTimer?.invalidate()
            if query != currentSearchQuery {
                runSearchInWebView(query, jumpToFirst: true)
            } else if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                findPrevious(nil)
            } else {
                findNext(nil)
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if let field = control as? NSSearchField {
                field.stringValue = ""
            }
            searchDebounceTimer?.invalidate()
            runSearchInWebView("", jumpToFirst: false)
            window.makeFirstResponder(webView)
            return true
        }
        return false
    }
}

// MARK: - WKNavigationDelegate & WKUIDelegate

extension BrowserPageApp: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        if url.isFileURL {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.cancel)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        window.title = webView.title?.isEmpty == false ? webView.title! : "ETF拯救世界"
        webView.evaluateJavaScript("window.getAppearance ? window.getAppearance() : 'system'") { [weak self] value, _ in
            if let mode = value as? String {
                self?.applyWindowAppearance(mode)
            }
        }
        if let restore = pendingRestoreState {
            pendingRestoreState = nil
            var payload: [String: Any] = ["scrollY": restore.scrollY]
            if let postId = restore.postId, !postId.isEmpty {
                payload["postId"] = postId
            }
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let json = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.restoreReaderState && window.restoreReaderState(\(json));")
            }
            if let query = restore.searchQuery, !query.isEmpty {
                searchToolbarItem?.searchField.stringValue = query
                runSearchInWebView(query, jumpToFirst: false)
            }
        }
    }
}

// MARK: - WKScriptMessageHandler

extension BrowserPageApp: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "appearance":
            if let mode = body["mode"] as? String {
                applyWindowAppearance(mode)
            }
        case "searchStatus":
            let query = body["query"] as? String ?? ""
            let matchedPosts = body["matchedPosts"] as? Int ?? 0
            let totalHits = body["totalHits"] as? Int ?? 0
            let currentHit = body["currentHit"] as? Int ?? 0
            currentSearchQuery = query
            if let field = searchToolbarItem?.searchField, field.stringValue != query {
                field.stringValue = query
            }
            updateSearchUI(matchedPosts: matchedPosts, totalHits: totalHits, currentHit: currentHit, query: query)
        case "readingPosition":
            if let y = body["scrollY"] as? Double {
                defaults.set(y, forKey: PreferenceKey.scrollY)
            }
            if let postId = body["postId"] as? String {
                defaults.set(postId, forKey: PreferenceKey.currentPostId)
            }
        case "reload":
            reloadArchive(nil)
        default:
            break
        }
    }
}

// MARK: - NSWindowDelegate

extension BrowserPageApp: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        fileCheckTimer?.invalidate()
        searchDebounceTimer?.invalidate()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
    }
}
