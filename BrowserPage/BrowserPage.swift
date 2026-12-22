import AppKit
import UserNotifications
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
    static let autoCheckEnabled = "sync.autoCheckEnabled"
    static let checkIntervalMinutes = "sync.checkIntervalMinutes"
    static let keepInMenuBarOnClose = "app.keepInMenuBarOnClose"
    static let lastSyncTimestamp = "sync.lastSyncTimestamp"
    static let askedNotificationPermission = "notifications.asked"
}

private enum ReaderScheme {
    static let scheme = "etf-reader"
    static let origin = "etf-reader://app"
    static let indexURL = URL(string: "etf-reader://app/index.html")!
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

        let syncItem = NSMenuItem(
            title: "同步最新发言",
            action: #selector(BrowserPageApp.syncNow(_:)),
            keyEquivalent: "r"
        )
        syncItem.target = delegate
        fileMenu.addItem(syncItem)

        let fullSyncItem = NSMenuItem(
            title: "完整核对归档（检测编辑与下架）",
            action: #selector(BrowserPageApp.fullSyncNow(_:)),
            keyEquivalent: "r"
        )
        fullSyncItem.keyEquivalentModifierMask = [.command, .option]
        fullSyncItem.target = delegate
        fileMenu.addItem(fullSyncItem)

        fileMenu.addItem(.separator())

        let autoCheckMenuItem = NSMenuItem(title: "后台监控与通知", action: nil, keyEquivalent: "")
        let autoCheckSubmenu = NSMenu(title: "后台监控与通知")
        delegate.configureSyncPreferencesMenu(autoCheckSubmenu)
        autoCheckMenuItem.submenu = autoCheckSubmenu
        fileMenu.addItem(autoCheckMenuItem)

        fileMenu.addItem(.separator())

        let revealItem = NSMenuItem(
            title: "在访达中显示归档目录",
            action: #selector(BrowserPageApp.revealArchiveInFinder(_:)),
            keyEquivalent: "R"
        )
        revealItem.keyEquivalentModifierMask = [.command, .shift]
        revealItem.target = delegate
        fileMenu.addItem(revealItem)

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

        // 编辑菜单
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
            title: "切换外观（跟随系统 / 深色 / 浅色 / 墨水屏）",
            action: #selector(BrowserPageApp.cycleAppearance(_:)),
            keyEquivalent: "t"
        )
        appearanceItem.keyEquivalentModifierMask = [.command, .option]
        appearanceItem.target = delegate
        viewMenu.addItem(appearanceItem)

        let appearanceMenuItem = NSMenuItem(title: "外观主题", action: nil, keyEquivalent: "")
        let appearanceSubmenu = NSMenu(title: "外观主题")
        delegate.configureAppearanceMenu(appearanceSubmenu)
        appearanceMenuItem.submenu = appearanceSubmenu
        viewMenu.addItem(appearanceMenuItem)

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
    private let archiveStore = ArchiveStore()
    private let syncQueue = DispatchQueue(label: "com.zefeng.etf-salvation.sync", qos: .utility)
    private let defaults = UserDefaults.standard

    private var window: NSWindow!
    private var webView: WKWebView!
    private var statusItem: NSStatusItem?
    private var statusMenu = NSMenu()
    private var syncPreferencesMenu: NSMenu?
    private var viewAppearanceMenu: NSMenu?
    private var toolbarAppearanceMenu: NSMenu?

    private var sidebarToggleButton: NSButton?
    private var searchToolbarItem: NSSearchToolbarItem?
    private var searchNavControl: NSSegmentedControl?
    private var searchStatusLabel: NSTextField?
    private var appearanceToolbarItem: NSMenuToolbarItem?
    private var refreshButton: NSButton?

    private var backgroundSyncTimer: Timer?
    private var searchDebounceTimer: Timer?

    private var isSyncing = false
    private var hasPendingUnloadedUpdate = false
    private var unreadChangeCount = 0
    private var lastSyncStatusText: String?
    private var lastSyncErrorText: String?
    private var recentChanges: [SyncChangeItem] = []
    private var cachedMetadata: ArchiveMetadata?

    private var pendingRestoreState: (scrollY: Double, postId: String?)?
    private var pendingTargetPostId: String?
    private var currentSearchQuery = ""
    private var currentAppearance = "system"
    private var isQuitting = false

    private let supportedIntervals = [5, 10, 15, 30, 60]
    private let supportedAppearances: [(mode: String, title: String)] = [
        ("system", "跟随系统"),
        ("dark", "深色"),
        ("light", "浅色"),
        ("eink", "墨水屏")
    ]

    private var autoCheckEnabled: Bool {
        get {
            if defaults.object(forKey: PreferenceKey.autoCheckEnabled) == nil { return true }
            return defaults.bool(forKey: PreferenceKey.autoCheckEnabled)
        }
        set {
            defaults.set(newValue, forKey: PreferenceKey.autoCheckEnabled)
            rescheduleBackgroundSync()
            refreshMenus()
        }
    }

    private var checkIntervalMinutes: Int {
        get {
            let value = defaults.integer(forKey: PreferenceKey.checkIntervalMinutes)
            return supportedIntervals.contains(value) ? value : 15
        }
        set {
            defaults.set(newValue, forKey: PreferenceKey.checkIntervalMinutes)
            rescheduleBackgroundSync()
            refreshMenus()
        }
    }

    private var keepInMenuBarOnClose: Bool {
        get {
            if defaults.object(forKey: PreferenceKey.keepInMenuBarOnClose) == nil { return true }
            return defaults.bool(forKey: PreferenceKey.keepInMenuBarOnClose)
        }
        set {
            defaults.set(newValue, forKey: PreferenceKey.keepInMenuBarOnClose)
            refreshMenus()
        }
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupNotifications()
        setupWebViewAndWindow()
        setupStatusBarItem()
        refreshMetadataAndStatus()
        loadReader()
        rescheduleBackgroundSync()

        // Quiet startup sync if auto-check is enabled and enough time elapsed (or baseline not yet established).
        if autoCheckEnabled {
            let lastSync = defaults.double(forKey: PreferenceKey.lastSyncTimestamp)
            let intervalSec = Double(checkIntervalMinutes * 60)
            let baselineComplete = cachedMetadata?.baselineComplete ?? false
            let due = !baselineComplete || lastSync <= 0 || Date().timeIntervalSince1970 - lastSync >= intervalSec
            if due {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.performSync(forceFullScan: false, initiatedByUser: false)
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !keepInMenuBarOnClose
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isQuitting = true
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        backgroundSyncTimer?.invalidate()
        searchDebounceTimer?.invalidate()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
    }

    private func setupWebViewAndWindow() {
        let userContentController = WKUserContentController()
        userContentController.add(self, name: "reader")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = userContentController
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.setURLSchemeHandler(self, forURLScheme: ReaderScheme.scheme)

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

        let savedScrollY = defaults.double(forKey: PreferenceKey.scrollY)
        let savedPostId = defaults.string(forKey: PreferenceKey.currentPostId)
        if savedScrollY > 0 || (savedPostId?.isEmpty == false) {
            pendingRestoreState = (savedScrollY, savedPostId)
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func loadReader() {
        webView.load(URLRequest(url: ReaderScheme.indexURL))
    }

    // MARK: - Notifications

    private var canUseUserNotifications: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private func setupNotifications() {
        guard canUseUserNotifications else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        if !defaults.bool(forKey: PreferenceKey.askedNotificationPermission) {
            defaults.set(true, forKey: PreferenceKey.askedNotificationPermission)
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    private func sendUpdateNotification(for result: SyncResult) {
        guard canUseUserNotifications, !result.firstSync, result.hasChanges else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "ETF拯救世界"
            if let subtitle = result.targetPostTitle, !subtitle.isEmpty {
                content.subtitle = subtitle
            }
            content.body = result.summary
            content.sound = .default
            if let postId = result.targetPostId, !postId.isEmpty {
                content.userInfo = ["postId": postId]
            }
            let request = UNNotificationRequest(
                identifier: "qieman-update-\(result.observedAt)",
                content: content,
                trigger: nil
            )
            center.add(request, withCompletionHandler: nil)
        }
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        updateStatusBarBadge()
        item.menu = statusMenu
        rebuildStatusMenu()
    }

    private func updateStatusBarBadge() {
        guard let button = statusItem?.button else { return }
        let symbolName = unreadChangeCount > 0 ? "lifepreserver.fill" : "lifepreserver"
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "ETF拯救世界")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.title = unreadChangeCount > 0 ? " \(unreadChangeCount)" : ""
        button.toolTip = unreadChangeCount > 0
            ? "ETF拯救世界 · 有 \(unreadChangeCount) 条未读更新"
            : "ETF拯救世界 · 后台监控中"
        NSApp.dockTile.badgeLabel = unreadChangeCount > 0 ? "\(unreadChangeCount)" : nil
    }

    func configureAppearanceMenu(_ menu: NSMenu) {
        viewAppearanceMenu = menu
        populateAppearanceMenu(menu)
    }

    private func populateAppearanceMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        for option in supportedAppearances {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(selectAppearance(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = option.mode
            item.state = (option.mode == currentAppearance) ? .on : .off
            menu.addItem(item)
        }
    }

    func configureSyncPreferencesMenu(_ menu: NSMenu) {
        syncPreferencesMenu = menu
        populateSyncPreferencesMenu(menu)
    }

    private func populateSyncPreferencesMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let autoItem = NSMenuItem(
            title: "开启自动后台检查",
            action: #selector(toggleAutoCheck(_:)),
            keyEquivalent: ""
        )
        autoItem.target = self
        autoItem.state = autoCheckEnabled ? .on : .off
        menu.addItem(autoItem)

        let intervalParent = NSMenuItem(title: "检查频率（每 \(checkIntervalMinutes) 分钟）", action: nil, keyEquivalent: "")
        let intervalSubmenu = NSMenu(title: "检查频率")
        for minutes in supportedIntervals {
            let item = NSMenuItem(
                title: "每 \(minutes) 分钟",
                action: #selector(selectCheckInterval(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = minutes
            item.state = (minutes == checkIntervalMinutes) ? .on : .off
            intervalSubmenu.addItem(item)
        }
        intervalParent.submenu = intervalSubmenu
        menu.addItem(intervalParent)

        let keepItem = NSMenuItem(
            title: "关闭窗口时保持菜单栏后台监控",
            action: #selector(toggleKeepInMenuBar(_:)),
            keyEquivalent: ""
        )
        keepItem.target = self
        keepItem.state = keepInMenuBarOnClose ? .on : .off
        menu.addItem(keepItem)

        menu.addItem(.separator())

        let notifySettingsItem = NSMenuItem(
            title: "打开系统通知设置…",
            action: #selector(openNotificationSettings(_:)),
            keyEquivalent: ""
        )
        notifySettingsItem.target = self
        menu.addItem(notifySettingsItem)
    }

    private func rebuildStatusMenu() {
        statusMenu.removeAllItems()

        let headerTitle: String
        if isSyncing {
            headerTitle = "正在从且慢同步最新发言…"
        } else if let error = lastSyncErrorText, !error.isEmpty {
            headerTitle = "上次同步失败：\(error)"
        } else if let meta = cachedMetadata {
            let timePart = meta.updatedAt.isEmpty
                ? "离线快照"
                : "更新于 \(meta.updatedAt.replacingOccurrences(of: "T", with: " ").prefix(16))"
            headerTitle = "共 \(meta.totalCount) 篇 · \(timePart)"
        } else {
            headerTitle = "ETF拯救世界"
        }
        let headerItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        statusMenu.addItem(headerItem)

        statusMenu.addItem(.separator())

        let openWindowItem = NSMenuItem(
            title: unreadChangeCount > 0 ? "打开阅读器（\(unreadChangeCount) 条更新）" : "打开阅读器窗口",
            action: #selector(openMainWindowFromMenu(_:)),
            keyEquivalent: ""
        )
        openWindowItem.target = self
        statusMenu.addItem(openWindowItem)

        let syncMenuItem = NSMenuItem(
            title: isSyncing ? "同步中…" : "立即检查更新",
            action: #selector(syncNow(_:)),
            keyEquivalent: ""
        )
        syncMenuItem.target = self
        syncMenuItem.isEnabled = !isSyncing
        statusMenu.addItem(syncMenuItem)

        let fullSyncMenuItem = NSMenuItem(
            title: "完整核对归档（发现编辑/下架）",
            action: #selector(fullSyncNow(_:)),
            keyEquivalent: ""
        )
        fullSyncMenuItem.target = self
        fullSyncMenuItem.isEnabled = !isSyncing
        statusMenu.addItem(fullSyncMenuItem)

        if !recentChanges.isEmpty {
            statusMenu.addItem(.separator())
            let changesHeader = NSMenuItem(title: "最近变动", action: nil, keyEquivalent: "")
            changesHeader.isEnabled = false
            statusMenu.addItem(changesHeader)
            for change in recentChanges.prefix(5) {
                let title = "[\(change.kind.rawValue)] \(truncateMenuTitle(change.title))"
                let item = NSMenuItem(title: title, action: #selector(openPostFromMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = change.postId
                statusMenu.addItem(item)
            }
        }

        if let recent = cachedMetadata?.recentPosts, !recent.isEmpty {
            statusMenu.addItem(.separator())
            let recentHeader = NSMenuItem(title: "最新发言", action: nil, keyEquivalent: "")
            recentHeader.isEnabled = false
            statusMenu.addItem(recentHeader)
            for post in recent.prefix(5) {
                let prefix = post.isUnavailable ? "[已不可见] " : ""
                let item = NSMenuItem(
                    title: "\(prefix)\(truncateMenuTitle(post.title))",
                    action: #selector(openPostFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = post.id
                statusMenu.addItem(item)
            }
        }

        statusMenu.addItem(.separator())
        let prefsParent = NSMenuItem(title: "后台监控设置", action: nil, keyEquivalent: "")
        let prefsSub = NSMenu(title: "后台监控设置")
        populateSyncPreferencesMenu(prefsSub)
        prefsParent.submenu = prefsSub
        statusMenu.addItem(prefsParent)

        statusMenu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "退出 ETF拯救世界",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        statusMenu.addItem(quitItem)
    }

    private func refreshMenus() {
        if let menu = syncPreferencesMenu {
            populateSyncPreferencesMenu(menu)
        }
        rebuildStatusMenu()
    }

    private func truncateMenuTitle(_ text: String, maxLength: Int = 28) -> String {
        if text.count <= maxLength { return text }
        return String(text.prefix(maxLength)) + "…"
    }

    // MARK: - Sync Engine Coordination

    private func rescheduleBackgroundSync() {
        backgroundSyncTimer?.invalidate()
        backgroundSyncTimer = nil
        guard autoCheckEnabled else { return }
        let interval = TimeInterval(checkIntervalMinutes * 60)
        backgroundSyncTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.performSync(forceFullScan: false, initiatedByUser: false)
        }
    }

    private func performSync(forceFullScan: Bool, initiatedByUser: Bool) {
        guard !isSyncing else { return }
        isSyncing = true
        lastSyncErrorText = nil
        refreshButton?.isEnabled = false
        window.subtitle = forceFullScan ? "正在完整核对全部归档…" : "正在从且慢同步最新发言…"
        rebuildStatusMenu()

        syncQueue.async { [weak self] in
            guard let self else { return }
            do {
                let result = try self.archiveStore.sync(forceFullScan: forceFullScan)
                let metadata = try? self.archiveStore.readMetadata()
                DispatchQueue.main.async {
                    self.isSyncing = false
                    self.refreshButton?.isEnabled = true
                    self.cachedMetadata = metadata
                    self.lastSyncStatusText = result.summary
                    self.lastSyncErrorText = nil
                    self.defaults.set(Date().timeIntervalSince1970, forKey: PreferenceKey.lastSyncTimestamp)

                    if result.hasChanges && !result.firstSync {
                        self.recentChanges = Array((result.changes + self.recentChanges).prefix(10))
                        self.sendUpdateNotification(for: result)
                        if initiatedByUser {
                            self.reloadWebViewData(preservePosition: true, targetPostId: nil)
                        } else {
                            self.hasPendingUnloadedUpdate = true
                            self.unreadChangeCount += result.addedCount + result.changedCount + result.unavailableCount
                            self.updateStatusBarBadge()
                            if self.window.isVisible {
                                let bannerText = "\(result.summary)，点击载入最新内容"
                                self.showWebViewBanner(bannerText)
                            }
                        }
                    } else if initiatedByUser || result.firstSync {
                        self.reloadWebViewData(preservePosition: true, targetPostId: nil)
                    }

                    self.updateWindowSubtitle()
                    self.rebuildStatusMenu()
                }
            } catch {
                DispatchQueue.main.async {
                    self.isSyncing = false
                    self.refreshButton?.isEnabled = true
                    self.lastSyncErrorText = error.localizedDescription
                    self.updateWindowSubtitle()
                    self.rebuildStatusMenu()
                }
            }
        }
    }

    private func refreshMetadataAndStatus() {
        cachedMetadata = try? archiveStore.readMetadata()
        updateWindowSubtitle()
        rebuildStatusMenu()
    }

    private func updateWindowSubtitle() {
        if isSyncing {
            return
        }
        if let error = lastSyncErrorText, !error.isEmpty {
            window.subtitle = "同步失败：\(error)"
            return
        }
        if let status = lastSyncStatusText, !status.isEmpty {
            window.subtitle = status
            return
        }
        if let meta = cachedMetadata {
            let sourceText = meta.baselineComplete ? "已同步" : "初始快照"
            let timeText = meta.updatedAt.isEmpty
                ? ""
                : " · \(meta.updatedAt.replacingOccurrences(of: "T", with: " ").prefix(16))"
            window.subtitle = "共 \(meta.totalCount) 篇 · \(sourceText)\(timeText)"
        } else {
            window.subtitle = ""
        }
    }

    private func reloadWebViewData(preservePosition: Bool, targetPostId: String?) {
        hasPendingUnloadedUpdate = false
        unreadChangeCount = 0
        updateStatusBarBadge()
        var options: [String: Any] = ["preservePosition": preservePosition]
        if let postId = targetPostId, !postId.isEmpty {
            options["targetPostId"] = postId
        }
        if let data = try? JSONSerialization.data(withJSONObject: options),
           let json = String(data: data, encoding: .utf8) {
            webView.evaluateJavaScript("window.reloadArchiveData && window.reloadArchiveData(\(json));")
        }
    }

    private func showWebViewBanner(_ text: String) {
        guard let quoted = encodeJSString(text) else { return }
        webView.evaluateJavaScript("window.showUpdateBanner && window.showUpdateBanner(\(quoted));")
    }

    private func showMainWindow(jumpingToPostId postId: String? = nil) {
        if !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)

        if hasPendingUnloadedUpdate {
            reloadWebViewData(preservePosition: postId == nil, targetPostId: postId)
            return
        }

        unreadChangeCount = 0
        updateStatusBarBadge()
        rebuildStatusMenu()

        if let postId, !postId.isEmpty {
            scrollToPostInWebView(postId)
        }
    }

    private func scrollToPostInWebView(_ postId: String) {
        guard let quoted = encodeJSString(postId) else { return }
        let js = """
        (function(){
          const go = () => { window.scrollToPost && window.scrollToPost(\(quoted)); };
          if (window.readerReady) go();
          else window.addEventListener('reader-ready', go, { once: true });
        })();
        """
        webView.evaluateJavaScript(js)
    }

    // MARK: - Actions

    @objc func syncNow(_ sender: Any?) {
        performSync(forceFullScan: false, initiatedByUser: true)
    }

    @objc func fullSyncNow(_ sender: Any?) {
        performSync(forceFullScan: true, initiatedByUser: true)
    }

    @objc func toggleAutoCheck(_ sender: Any?) {
        autoCheckEnabled.toggle()
    }

    @objc func selectCheckInterval(_ sender: NSMenuItem) {
        let minutes = sender.tag
        if supportedIntervals.contains(minutes) {
            checkIntervalMinutes = minutes
        }
    }

    @objc func toggleKeepInMenuBar(_ sender: Any?) {
        keepInMenuBarOnClose.toggle()
    }

    @objc func openNotificationSettings(_ sender: Any?) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func openMainWindowFromMenu(_ sender: Any?) {
        showMainWindow()
    }

    @objc func openPostFromMenu(_ sender: NSMenuItem) {
        let postId = sender.representedObject as? String
        showMainWindow(jumpingToPostId: postId)
    }

    @objc func revealArchiveInFinder(_ sender: Any?) {
        let dirURL = archiveStore.storageDirectoryURL
        if FileManager.default.fileExists(atPath: archiveStore.storageURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([archiveStore.storageURL])
        } else if let meta = cachedMetadata, FileManager.default.fileExists(atPath: meta.storageURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([meta.storageURL])
        } else {
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dirURL)
        }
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
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2"
        let countText = cachedMetadata.map { "\($0.totalCount) 篇" } ?? "未知"
        let alert = NSAlert()
        alert.messageText = "ETF拯救世界（macOS \(version)）"
        alert.informativeText = """
        独立直连同步版 · 当前归档 \(countText)
        存储路径：\(archiveStore.storageURL.path)
        后台监控：\(autoCheckEnabled ? "开启（每 \(checkIntervalMinutes) 分钟）" : "已关闭")

        常用快捷键：
        • ⌘R 立即同步最新发言（⌥⌘R 完整核对编辑与下架）
        • ⌘F 全文搜索（⌘G / ⇧⌘G 跳转匹配）
        • ⌥⌘S 切换目录侧边栏 · ⌥⌘T 切换外观
        • ⌘+ / ⌘- / ⌘0 调节字号 · ⌘P 打印或导出 PDF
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

    @objc func selectAppearance(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? String,
              supportedAppearances.contains(where: { $0.mode == mode }) else { return }
        applyWindowAppearance(mode)
        if let quoted = encodeJSString(mode) {
            webView.evaluateJavaScript("window.setAppearance && window.setAppearance(\(quoted));")
        }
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

    // MARK: - Helpers

    private func setPageZoom(_ zoom: CGFloat) {
        let rounded = (zoom * 10).rounded() / 10
        webView.pageZoom = rounded
        defaults.set(Double(rounded), forKey: PreferenceKey.pageZoom)
    }

    private func applyWindowAppearance(_ mode: String) {
        let normalized = supportedAppearances.contains(where: { $0.mode == mode }) ? mode : "system"
        currentAppearance = normalized
        defaults.set(normalized, forKey: PreferenceKey.appearance)
        switch normalized {
        case "dark":
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = .windowBackgroundColor
        case "light":
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = .windowBackgroundColor
        case "eink":
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = NSColor(srgbRed: 0xEA / 255.0, green: 0xEA / 255.0, blue: 0xE4 / 255.0, alpha: 1.0)
        default:
            window.appearance = nil
            window.backgroundColor = .windowBackgroundColor
        }
        updateAppearanceUI()
    }

    private func updateAppearanceUI() {
        if let menu = viewAppearanceMenu {
            populateAppearanceMenu(menu)
        }
        if let menu = toolbarAppearanceMenu {
            populateAppearanceMenu(menu)
        }
        guard let item = appearanceToolbarItem else { return }
        let symbolName: String
        let fallbackSymbol: String
        let tip: String
        switch currentAppearance {
        case "dark":
            symbolName = "moon.stars"
            fallbackSymbol = "moon"
            tip = "当前外观：深色（点击选择，⌥⌘T 切换）"
        case "light":
            symbolName = "sun.max"
            fallbackSymbol = "sun.min"
            tip = "当前外观：浅色（点击选择，⌥⌘T 切换）"
        case "eink":
            symbolName = "text.book.closed"
            fallbackSymbol = "doc.plaintext"
            tip = "当前外观：墨水屏（点击选择，⌥⌘T 切换）"
        default:
            symbolName = "circle.lefthalf.filled"
            fallbackSymbol = "circle.lefthalf.filled"
            tip = "当前外观：跟随系统（点击选择，⌥⌘T 切换）"
        }
        item.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tip)
            ?? NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: tip)
        item.toolTip = tip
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
        guard let quoted = encodeJSString(query) else { return }
        let js = "window.readerSearch && window.readerSearch(\(quoted), { jump: \(jumpToFirst ? "true" : "false"), fromNative: true });"
        webView.evaluateJavaScript(js)
    }

    private func encodeJSString(_ value: String) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let arrayJSON = String(data: data, encoding: .utf8),
              arrayJSON.count >= 2 else { return nil }
        return String(arrayJSON.dropFirst().dropLast())
    }
}

// MARK: - WKURLSchemeHandler

extension BrowserPageApp: WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.scheme == ReaderScheme.scheme,
              url.host == "app" else {
            respond(task: urlSchemeTask, url: urlSchemeTask.request.url ?? ReaderScheme.indexURL, status: 404, mimeType: "text/plain", data: Data())
            return
        }

        let path = url.path
        if path == "/archive.json" {
            do {
                let data = try archiveStore.readRawData()
                respond(task: urlSchemeTask, url: url, status: 200, mimeType: "application/json; charset=utf-8", data: data)
            } catch {
                let errData = (error.localizedDescription).data(using: .utf8) ?? Data()
                respond(task: urlSchemeTask, url: url, status: 500, mimeType: "text/plain; charset=utf-8", data: errData)
            }
            return
        }

        let allowedAssets: [String: (name: String, ext: String, mime: String)] = [
            "/index.html": ("index", "html", "text/html; charset=utf-8"),
            "/reader.css": ("reader", "css", "text/css; charset=utf-8"),
            "/mac.css": ("mac", "css", "text/css; charset=utf-8"),
            "/reader.js": ("reader", "js", "text/javascript; charset=utf-8")
        ]

        guard let asset = allowedAssets[path],
              let fileURL = Bundle.main.url(forResource: asset.name, withExtension: asset.ext),
              let data = try? Data(contentsOf: fileURL) else {
            respond(task: urlSchemeTask, url: url, status: 404, mimeType: "text/plain; charset=utf-8", data: Data())
            return
        }

        respond(task: urlSchemeTask, url: url, status: 200, mimeType: asset.mime, data: data)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func respond(task: WKURLSchemeTask, url: URL, status: Int, mimeType: String, data: Data) {
        let headers = [
            "Content-Type": mimeType,
            "Content-Length": String(data.count),
            "Cache-Control": "no-store"
        ]
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension BrowserPageApp: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let postId = response.notification.request.content.userInfo["postId"] as? String
        DispatchQueue.main.async { [weak self] in
            self?.showMainWindow(jumpingToPostId: postId)
            completionHandler()
        }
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
            sidebarToggleButton = button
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
            let item = NSMenuToolbarItem(itemIdentifier: itemIdentifier)
            let menu = NSMenu(title: "外观")
            populateAppearanceMenu(menu)
            item.menu = menu
            item.showsIndicator = true
            item.label = "外观"
            appearanceToolbarItem = item
            toolbarAppearanceMenu = menu
            updateAppearanceUI()
            return item

        case .refresh:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let button = NSButton(
                image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "同步最新发言")!,
                target: self,
                action: #selector(syncNow(_:))
            )
            button.bezelStyle = .texturedRounded
            button.toolTip = "从且慢同步最新发言（⌘R）"
            item.view = button
            item.label = "同步"
            refreshButton = button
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
        if url.scheme == ReaderScheme.scheme {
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
        if let targetId = pendingTargetPostId {
            pendingTargetPostId = nil
            pendingRestoreState = nil
            scrollToPostInWebView(targetId)
        } else if let restore = pendingRestoreState {
            pendingRestoreState = nil
            var payload: [String: Any] = ["scrollY": restore.scrollY]
            if let postId = restore.postId, !postId.isEmpty {
                payload["postId"] = postId
            }
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let json = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.restoreReaderState && window.restoreReaderState(\(json));")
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
        case "sidebarState":
            let visible = body["visible"] as? Bool ?? false
            let narrow = body["narrow"] as? Bool ?? false
            if narrow {
                sidebarToggleButton?.toolTip = visible ? "收起目录抽屉（⌥⌘S）" : "打开目录抽屉（⌥⌘S）"
            } else {
                sidebarToggleButton?.toolTip = visible ? "隐藏目录侧边栏（⌥⌘S）" : "显示目录侧边栏（⌥⌘S）"
            }
        case "bannerReloaded":
            hasPendingUnloadedUpdate = false
            unreadChangeCount = 0
            updateStatusBarBadge()
            rebuildStatusMenu()
        default:
            break
        }
    }
}

// MARK: - NSWindowDelegate

extension BrowserPageApp: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if keepInMenuBarOnClose && !isQuitting {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if unreadChangeCount > 0 && !hasPendingUnloadedUpdate {
            unreadChangeCount = 0
            updateStatusBarBadge()
            rebuildStatusMenu()
        }
    }
}
