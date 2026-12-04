import Foundation

struct SyncChangeItem {
    let postId: String
    let title: String
    let kind: Kind

    enum Kind: String {
        case added = "新增"
        case changed = "更新"
        case unavailable = "已不可见"
    }
}

struct SyncResult {
    let addedCount: Int
    let changedCount: Int
    let unavailableCount: Int
    let totalCount: Int
    let firstSync: Bool
    let fullScan: Bool
    let targetPostId: String?
    let targetPostTitle: String?
    let observedAt: String
    let changes: [SyncChangeItem]

    var hasChanges: Bool {
        addedCount + changedCount + unavailableCount > 0
    }

    var summary: String {
        if firstSync {
            return "已建立同步基线，共 \(totalCount) 篇；后续新增或更新会提醒"
        }
        if !hasChanges {
            return fullScan ? "完整核对完成，已是最新（共 \(totalCount) 篇）" : "已是最新，共 \(totalCount) 篇"
        }
        var parts: [String] = []
        if addedCount > 0 { parts.append("新增 \(addedCount) 篇") }
        if changedCount > 0 { parts.append("更新 \(changedCount) 篇") }
        if unavailableCount > 0 { parts.append("已不可见 \(unavailableCount) 篇") }
        return parts.joined(separator: "，")
    }
}

struct RecentPostPreview {
    let id: String
    let title: String
    let createdAt: String
    let isUnavailable: Bool
}

struct ArchiveMetadata {
    let totalCount: Int
    let updatedAt: String
    let baselineComplete: Bool
    let isUsingPrivateStore: Bool
    let storageURL: URL
    let recentPosts: [RecentPostPreview]
}

enum ArchiveStoreError: LocalizedError {
    case missingBundledArchive
    case invalidArchive(String)
    case networkError(String)
    case invalidResponse(String)
    case sizeLimitExceeded(String)

    var errorDescription: String? {
        switch self {
        case .missingBundledArchive:
            return "未找到初始归档数据，请重新运行 build_app.sh"
        case .invalidArchive(let detail):
            return detail
        case .networkError(let detail):
            return detail
        case .invalidResponse(let detail):
            return detail
        case .sizeLimitExceeded(let detail):
            return detail
        }
    }
}

/// Manages the append-only Qieman post archive atomically in macOS Application Support,
/// with incremental sync and 24-hour full verification matching the Android/Python archive format.
final class ArchiveStore {
    typealias PageFetcher = (_ page: Int, _ pageSize: Int) throws -> Data

    static let authorName = "ETF拯救世界"
    static let spaceUserId = "793413"
    static let baselineKey = "macSyncBaselineComplete"
    static let fullScanAtKey = "macLastFullScanAt"
    static let fullPageSize = 100
    static let incrementalPageSize = 10
    static let fullScanIntervalSeconds: TimeInterval = 24 * 60 * 60
    static let maxPages = 1000
    static let maxPageBytes = 2 * 1024 * 1024
    static let maxArchiveBytes = 64 * 1024 * 1024

    let storageURL: URL
    private let bundledArchiveURL: URL?
    private let repositoryArchiveURL: URL?
    private let pageFetcher: PageFetcher
    private let lock = NSLock()
    private let nowProvider: () -> Date

    init(
        storageURL: URL? = nil,
        bundledArchiveURL: URL? = nil,
        repositoryArchiveURL: URL? = nil,
        pageFetcher: PageFetcher? = nil,
        nowProvider: @escaping () -> Date = { Date() }
    ) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.storageURL = appSupport
                .appendingPathComponent("ETF拯救世界", isDirectory: true)
                .appendingPathComponent("archive.json")
        }
        self.bundledArchiveURL = bundledArchiveURL ?? Bundle.main.url(forResource: "qieman-post-archive", withExtension: "json")
        self.repositoryArchiveURL = repositoryArchiveURL ?? Self.defaultRepositoryArchiveURL()
        self.pageFetcher = pageFetcher ?? Self.defaultFetchPage
        self.nowProvider = nowProvider
    }

    static func defaultRepositoryArchiveURL() -> URL? {
        let repoDir = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = repoDir.appendingPathComponent("output/qieman-post-archive.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var storageDirectoryURL: URL {
        storageURL.deletingLastPathComponent()
    }

    /// Reads the current archive JSON bytes (from Application Support, seeding from live repo or bundled snapshot if needed).
    func readRawData() throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        return try readRawDataLocked()
    }

    func readMetadata() throws -> ArchiveMetadata {
        lock.lock()
        defer { lock.unlock() }
        let isPrivate = FileManager.default.fileExists(atPath: storageURL.path)
        let data = try readRawDataLocked()
        let archive = try parseAndValidateArchive(data)
        let postsDict = archive["posts"] as? [String: Any] ?? [:]
        let updatedAt = (archive["updatedAt"] as? String) ?? ""
        let baseline = (archive[Self.baselineKey] as? Bool) ?? false

        var previews: [RecentPostPreview] = []
        previews.reserveCapacity(postsDict.count)
        for (id, value) in postsDict {
            guard let record = value as? [String: Any],
                  let post = record["post"] as? [String: Any] else { continue }
            let createdAt = Self.cleanString(post["createdAt"])
            let visibility = (record["visibility"] as? String) ?? "active"
            previews.append(
                RecentPostPreview(
                    id: id,
                    title: Self.extractPostTitle(post, fallbackId: id),
                    createdAt: createdAt,
                    isUnavailable: visibility == "unavailable"
                )
            )
        }
        previews.sort { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id > rhs.id
        }

        return ArchiveMetadata(
            totalCount: postsDict.count,
            updatedAt: updatedAt,
            baselineComplete: baseline,
            isUsingPrivateStore: isPrivate,
            storageURL: isPrivate ? storageURL : (repositoryArchiveURL ?? bundledArchiveURL ?? storageURL),
            recentPosts: Array(previews.prefix(8))
        )
    }

    /// Performs incremental sync by default, or full verification scan when baseline is missing / >24h / forced.
    func sync(forceFullScan: Bool = false) throws -> SyncResult {
        lock.lock()
        defer { lock.unlock() }

        let existingData = try readRawDataLocked()
        var archive = try parseAndValidateArchive(existingData)
        let savedPosts = archive["posts"] as? [String: Any] ?? [:]

        let fullScan = forceFullScan || needsFullScan(archive)
        let pageSize = fullScan ? Self.fullPageSize : Self.incrementalPageSize

        var fetchedPosts: [String: [String: Any]] = [:]
        var fetchedOrder: [String] = []
        var complete = false
        var totalResponseBytes = 0

        for page in 1...Self.maxPages {
            let pageData = try pageFetcher(page, pageSize)
            totalResponseBytes += pageData.count
            if totalResponseBytes > Self.maxArchiveBytes {
                throw ArchiveStoreError.sizeLimitExceeded("同步数据超出安全大小限制")
            }

            let parsed: Any
            do {
                parsed = try JSONSerialization.jsonObject(with: pageData, options: [])
            } catch {
                throw ArchiveStoreError.invalidResponse("服务器返回了无效 JSON")
            }
            guard let postsArray = parsed as? [Any] else {
                throw ArchiveStoreError.invalidResponse("服务器未返回帖子列表")
            }
            if postsArray.count > pageSize {
                throw ArchiveStoreError.invalidResponse("服务器分页格式发生变化")
            }

            var overlap = false
            for element in postsArray {
                guard let post = element as? [String: Any] else {
                    throw ArchiveStoreError.invalidResponse("帖子条目格式不正确")
                }
                let id = try Self.validatePost(post)
                if fetchedPosts[id] != nil {
                    throw ArchiveStoreError.invalidResponse("分页结果重复，请稍后重新同步")
                }
                fetchedPosts[id] = post
                fetchedOrder.append(id)
                if !fullScan && savedPosts[id] != nil {
                    overlap = true
                    break
                }
            }

            if !fullScan && overlap {
                complete = true
                break
            }
            if postsArray.count < pageSize {
                complete = true
                break
            }
            Thread.sleep(forTimeInterval: 0.15)
        }

        if !complete || fetchedPosts.isEmpty {
            throw ArchiveStoreError.invalidResponse("未取得完整帖子列表，已保留原存档")
        }

        let now = nowProvider()
        let observedAt = Self.formatISO(now)
        let result = try merge(
            archive: &archive,
            currentPosts: fetchedPosts,
            orderedIds: fetchedOrder,
            observedAt: observedAt,
            fullScan: fullScan,
            now: now
        )

        let serialized = try JSONSerialization.data(withJSONObject: archive, options: [.sortedKeys])
        if serialized.count > Self.maxArchiveBytes {
            throw ArchiveStoreError.sizeLimitExceeded("存档超出安全大小限制")
        }

        try FileManager.default.createDirectory(at: storageDirectoryURL, withIntermediateDirectories: true)
        try serialized.write(to: storageURL, options: .atomic)

        return result
    }

    // MARK: - Internal Helpers

    private func readRawDataLocked() throws -> Data {
        let fm = FileManager.default
        if fm.fileExists(atPath: storageURL.path) {
            return try readLimitedData(from: storageURL)
        }
        // First run: seed from live repository archive if available, else bundled snapshot.
        let seedURL = repositoryArchiveURL ?? bundledArchiveURL
        guard let sourceURL = seedURL, fm.fileExists(atPath: sourceURL.path) else {
            throw ArchiveStoreError.missingBundledArchive
        }
        let data = try readLimitedData(from: sourceURL)
        _ = try parseAndValidateArchive(data)
        return data
    }

    private func readLimitedData(from url: URL) throws -> Data {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? Int,
           size > Self.maxArchiveBytes {
            throw ArchiveStoreError.sizeLimitExceeded("存档超出安全大小限制")
        }
        let data = try Data(contentsOf: url)
        if data.count > Self.maxArchiveBytes {
            throw ArchiveStoreError.sizeLimitExceeded("存档超出安全大小限制")
        }
        return data
    }

    private func needsFullScan(_ archive: [String: Any]) -> Bool {
        guard (archive[Self.baselineKey] as? Bool) == true else {
            return true
        }
        let lastFullScanMs = (archive[Self.fullScanAtKey] as? NSNumber)?.doubleValue ?? 0
        let nowMs = nowProvider().timeIntervalSince1970 * 1000.0
        if lastFullScanMs <= 0 || nowMs < lastFullScanMs {
            return true
        }
        return (nowMs - lastFullScanMs) >= Self.fullScanIntervalSeconds * 1000.0
    }

    func merge(
        archive: inout [String: Any],
        currentPosts: [String: [String: Any]],
        orderedIds: [String]? = nil,
        observedAt: String,
        fullScan: Bool,
        now: Date = Date()
    ) throws -> SyncResult {
        try Self.validateArchiveObject(archive)
        let idsToProcess = orderedIds ?? Array(currentPosts.keys)
        for id in idsToProcess {
            guard let post = currentPosts[id], try Self.validatePost(post) == id else {
                throw ArchiveStoreError.invalidArchive("同步帖子 ID 不匹配")
            }
        }

        let firstSync = !((archive[Self.baselineKey] as? Bool) ?? false)
        var savedPosts = archive["posts"] as? [String: Any] ?? [:]

        var addedCount = 0
        var changedCount = 0
        var unavailableCount = 0
        var addedTarget: (id: String, title: String)?
        var changedTarget: (id: String, title: String)?
        var unavailableTarget: (id: String, title: String)?
        var changes: [SyncChangeItem] = []

        for id in idsToProcess {
            guard let post = currentPosts[id] else { continue }
            let snapshot = Self.contentSnapshot(post)
            let title = Self.extractPostTitle(post, fallbackId: id)

            if var record = savedPosts[id] as? [String: Any] {
                var versions = record["contentVersions"] as? [[String: Any]] ?? []
                if versions.isEmpty, let existingPost = record["post"] as? [String: Any] {
                    let prevObserved = (record["lastSeenAt"] as? String) ?? observedAt
                    versions = [["observedAt": prevObserved, "content": Self.contentSnapshot(existingPost)]]
                }

                let lastContent = versions.last?["content"] ?? NSNull()
                let edited = !Self.sameJSON(lastContent, snapshot)
                if edited {
                    versions.append(["observedAt": observedAt, "content": snapshot])
                    changedCount += 1
                    if changedTarget == nil { changedTarget = (id, title) }
                    changes.append(SyncChangeItem(postId: id, title: title, kind: .changed))
                }

                record["contentVersions"] = versions
                record["post"] = post
                record["lastSeenAt"] = observedAt
                record["visibility"] = "active"
                record["missingCount"] = 0
                record["unavailableAt"] = NSNull()
                savedPosts[id] = record
            } else {
                let record: [String: Any] = [
                    "post": post,
                    "firstSeenAt": observedAt,
                    "lastSeenAt": observedAt,
                    "visibility": "active",
                    "missingCount": 0,
                    "unavailableAt": NSNull(),
                    "contentVersions": [["observedAt": observedAt, "content": snapshot]]
                ]
                savedPosts[id] = record
                addedCount += 1
                if addedTarget == nil { addedTarget = (id, title) }
                changes.append(SyncChangeItem(postId: id, title: title, kind: .added))
            }
        }

        if fullScan {
            for (id, value) in savedPosts {
                if currentPosts[id] != nil { continue }
                guard var record = value as? [String: Any] else { continue }
                let oldMissing = (record["missingCount"] as? Int) ?? 0
                let newMissing = min(oldMissing, Int.max - 1) + 1
                record["missingCount"] = newMissing
                let currentVisibility = (record["visibility"] as? String) ?? "active"
                if newMissing >= 2 && currentVisibility != "unavailable" {
                    record["visibility"] = "unavailable"
                    record["unavailableAt"] = observedAt
                    unavailableCount += 1
                    let title = (record["post"] as? [String: Any]).map { Self.extractPostTitle($0, fallbackId: id) } ?? "帖子 \(id)"
                    if unavailableTarget == nil { unavailableTarget = (id, title) }
                    changes.append(SyncChangeItem(postId: id, title: title, kind: .unavailable))
                }
                savedPosts[id] = record
            }
            archive["lastScanVisibleCount"] = currentPosts.count
            archive[Self.fullScanAtKey] = Int64(now.timeIntervalSince1970 * 1000.0)
        }

        archive["posts"] = savedPosts
        archive["updatedAt"] = observedAt
        archive[Self.baselineKey] = true

        let target = addedTarget ?? changedTarget ?? unavailableTarget
        return SyncResult(
            addedCount: addedCount,
            changedCount: changedCount,
            unavailableCount: unavailableCount,
            totalCount: savedPosts.count,
            firstSync: firstSync,
            fullScan: fullScan,
            targetPostId: target?.id,
            targetPostTitle: target?.title,
            observedAt: observedAt,
            changes: changes
        )
    }

    // MARK: - Networking

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static func defaultFetchPage(page: Int, pageSize: Int) throws -> Data {
        var components = URLComponents(string: "https://qieman.com/pmdj/v2/community/space/userCenterPost/list")!
        components.queryItems = [
            URLQueryItem(name: "pageNum", value: String(page)),
            URLQueryItem(name: "pageSize", value: String(pageSize)),
            URLQueryItem(name: "postType", value: "1"),
            URLQueryItem(name: "spaceUserId", value: spaceUserId)
        ]
        guard let url = components.url else {
            throw ArchiveStoreError.networkError("同步地址构建失败")
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X) ETFArchive/1.2", forHTTPHeaderField: "User-Agent")
        request.setValue("https://qieman.com/content/user-space?spaceUserId=\(spaceUserId)&tabKey=content", forHTTPHeaderField: "Referer")

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let semaphore = DispatchSemaphore(value: 0)
        var fetchedData: Data?
        var fetchedResponse: URLResponse?
        var fetchedError: Error?

        let task = session.dataTask(with: request) { data, response, error in
            fetchedData = data
            fetchedResponse = response
            fetchedError = error
            semaphore.signal()
        }
        task.resume()
        semaphore.wait()

        if let error = fetchedError {
            throw ArchiveStoreError.networkError("网络请求失败：\(error.localizedDescription)")
        }
        guard let http = fetchedResponse as? HTTPURLResponse else {
            throw ArchiveStoreError.networkError("未收到有效的 HTTP 响应")
        }
        guard http.statusCode == 200 else {
            throw ArchiveStoreError.networkError("同步失败，服务器状态 \(http.statusCode)")
        }
        if http.expectedContentLength > Int64(maxPageBytes) {
            throw ArchiveStoreError.sizeLimitExceeded("服务器响应超出安全大小限制")
        }
        guard let data = fetchedData else {
            throw ArchiveStoreError.invalidResponse("服务器返回空数据")
        }
        if data.count > maxPageBytes {
            throw ArchiveStoreError.sizeLimitExceeded("服务器响应超出安全大小限制")
        }
        return data
    }

    // MARK: - Validation & JSON Comparison

    private func parseAndValidateArchive(_ data: Data) throws -> [String: Any] {
        let obj: Any
        do {
            obj = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw ArchiveStoreError.invalidArchive("存档 JSON 格式损坏")
        }
        guard let archive = obj as? [String: Any] else {
            throw ArchiveStoreError.invalidArchive("存档格式不正确")
        }
        try Self.validateArchiveObject(archive)
        return archive
    }

    static func validateArchiveObject(_ archive: [String: Any]) throws {
        guard (archive["schemaVersion"] as? Int) == 1,
              (archive["author"] as? String) == authorName else {
            throw ArchiveStoreError.invalidArchive("存档版本或作者不匹配")
        }
        guard let posts = archive["posts"] as? [String: Any] else {
            throw ArchiveStoreError.invalidArchive("存档缺少帖子列表")
        }
        if let baseline = archive[baselineKey], !(baseline is Bool) {
            throw ArchiveStoreError.invalidArchive("存档同步状态损坏")
        }
        for (id, value) in posts {
            guard let record = value as? [String: Any],
                  let post = record["post"] as? [String: Any],
                  try validatePost(post) == id else {
                throw ArchiveStoreError.invalidArchive("存档帖子 ID 不匹配")
            }
            let visibility = (record["visibility"] as? String) ?? "active"
            if visibility != "active" && visibility != "unavailable" {
                throw ArchiveStoreError.invalidArchive("存档可见状态损坏")
            }
            if let missing = record["missingCount"] as? Int, missing < 0 {
                throw ArchiveStoreError.invalidArchive("存档缺失计数损坏")
            }
            if let versionsObj = record["contentVersions"] {
                guard let versions = versionsObj as? [[String: Any]] else {
                    throw ArchiveStoreError.invalidArchive("存档版本记录损坏")
                }
                for version in versions {
                    guard version["content"] is [String: Any] else {
                        throw ArchiveStoreError.invalidArchive("存档历史正文损坏")
                    }
                }
            }
        }
    }

    @discardableResult
    static func validatePost(_ post: [String: Any]) throws -> String {
        guard cleanString(post["userName"]) == authorName else {
            throw ArchiveStoreError.invalidResponse("帖子作者不匹配")
        }
        let id = stringId(post["id"])
        guard !id.isEmpty, id.count <= 20, id.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw ArchiveStoreError.invalidResponse("帖子 ID 无效")
        }
        guard let content = post["content"] as? [String: Any] else {
            throw ArchiveStoreError.invalidResponse("帖子正文格式不正确")
        }
        if let contents = content["contents"], !(contents is NSNull) {
            guard let blocks = contents as? [Any] else {
                throw ArchiveStoreError.invalidResponse("帖子正文列表格式不正确")
            }
            for item in blocks {
                guard let block = item as? [String: Any], optionalString(block["detail"]) else {
                    throw ArchiveStoreError.invalidResponse("帖子正文段落格式不正确")
                }
            }
        }
        guard optionalString(post["richContent"]), optionalString(post["modified"]) else {
            throw ArchiveStoreError.invalidResponse("帖子字段格式不正确")
        }
        if let images = content["images"], !(images is NSNull), !(images is [Any]) {
            throw ArchiveStoreError.invalidResponse("帖子图片列表格式不正确")
        }
        return id
    }

    private static func optionalString(_ value: Any?) -> Bool {
        value == nil || value is NSNull || value is String
    }

    private static func stringId(_ value: Any?) -> String {
        if let s = value as? String {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let num = value as? NSNumber {
            // Reject booleans bridged as NSNumber
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return "" }
            return num.stringValue
        }
        return ""
    }

    static func cleanString(_ value: Any?) -> String {
        guard let str = value as? String else { return "" }
        return str.replacingOccurrences(of: "\r", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractPostTitle(_ post: [String: Any], fallbackId: String) -> String {
        let title = cleanString(post["title"])
        if !title.isEmpty { return title }
        if let content = post["content"] as? [String: Any] {
            let contentTitle = cleanString(content["title"])
            if !contentTitle.isEmpty { return contentTitle }
            if let blocks = content["contents"] as? [[String: Any]] {
                for block in blocks {
                    let detail = cleanString(block["detail"])
                    if let first = detail.split(separator: "\n", maxSplits: 1).first {
                        let line = String(first).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !line.isEmpty {
                            return line.count > 40 ? String(line.prefix(40)) + "..." : line
                        }
                    }
                }
            }
        }
        let rich = cleanString(post["richContent"])
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !rich.isEmpty {
            return rich.count > 40 ? String(rich.prefix(40)) + "..." : rich
        }
        return "帖子 \(fallbackId)"
    }

    static func contentSnapshot(_ post: [String: Any]) -> [String: Any] {
        let content = post["content"] as? [String: Any] ?? [:]
        return [
            "title": post["title"] ?? NSNull(),
            "contentTitle": content["title"] ?? NSNull(),
            "contents": content["contents"] ?? NSNull(),
            "images": content["images"] ?? NSNull(),
            "richContent": post["richContent"] ?? NSNull()
        ]
    }

    static func sameJSON(_ lhs: Any, _ rhs: Any) -> Bool {
        if lhs is NSNull && rhs is NSNull { return true }
        if let a = lhs as? [String: Any], let b = rhs as? [String: Any] {
            guard a.count == b.count else { return false }
            for (k, v) in a {
                guard let bv = b[k], sameJSON(v, bv) else { return false }
            }
            return true
        }
        if let a = lhs as? [Any], let b = rhs as? [Any] {
            guard a.count == b.count else { return false }
            for (av, bv) in zip(a, b) {
                if !sameJSON(av, bv) { return false }
            }
            return true
        }
        if let a = lhs as? String, let b = rhs as? String { return a == b }
        if let a = lhs as? NSNumber, let b = rhs as? NSNumber {
            if (CFGetTypeID(a) == CFBooleanGetTypeID()) != (CFGetTypeID(b) == CFBooleanGetTypeID()) {
                return false
            }
            return a.isEqual(to: b)
        }
        return false
    }

    static func formatISO(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: date)
    }
}
