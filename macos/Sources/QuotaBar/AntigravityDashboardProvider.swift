import Foundation
@preconcurrency import Darwin

/// Antigravity IDE / App / CLI 本地 dashboard 数据源。
///
/// Antigravity 在运行时会启动本地 language_server（Antigravity 2.x 桌面端会在
/// `~/.gemini/antigravity/daemon/*.json` 写入 `pid` / `httpPort` / `httpsPort` / `csrfToken`；
/// 旧版 IDE 或 `agy` CLI 进程则通过监听本地端口暴露 Connect-RPC / gRPC-Web 端点）。
/// 本 Provider 优先调用 `RetrieveUserQuotaSummary` 获取结构化的模型组配额摘要，
/// 并调用 `GetUserStatus` 补充订阅档位（以及可用的 `planStatus.planEnd` 周期边界）；
/// 摘要不可用时降级到 `GetUserStatus` 按模型标签聚合。
///
/// 端点参考：
/// - `POST /exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary`
///   Body: `{"forceRefresh":true}`
///   返回 `response.groups[]`（或顶层 `groups[]`），每个 group 包含 `displayName`、`description`
///   和 `buckets[]`，bucket 包含 `remainingFraction`、`resetTime`、`window`。
/// - `POST /exa.language_server_pb.LanguageServerService/GetUserStatus`
///   Body: `{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en"},"wrapper_data":{}}`
///   返回 `userStatus.cascadeModelConfigData.clientModelConfigs[].quotaInfo`、`userTier`、`planStatus`。
///
/// 注意：
/// - Antigravity 2.x 本地服务端校验 `X-Antigravity-Csrf-Token` / `X-Codeium-Csrf-Token`；
/// - 本地 `127.0.0.1` 请求显式禁用系统代理，避免 Clash/Surge 等全局代理劫持回环请求；
/// - agy CLI 启动的旧版本地服务端使用自签名 HTTPS 证书且可能不需要 CSRF token。
final class AntigravityDashboardProvider: QuotaProvider, @unchecked Sendable {
    enum ProcessMode: Sendable {
        case any
        case languageServer
        case cli
    }

    struct DaemonManifest: Equatable, Sendable {
        let pid: Int32
        let httpPort: Int?
        let httpsPort: Int?
        let connectPort: Int?
        let csrfToken: String
    }

    let id: String
    let kind: ProviderKind = .antigravity
    var displayName: String { kind.displayName }

    private let session: URLSession
    private let commandRunner: CommandRunning
    private let dateProvider: () -> Date
    private let processMode: ProcessMode
    private let daemonDirectoryURL: URL
    private let isProcessAlive: @Sendable (Int32) -> Bool

    init(
        id: String = "antigravity-dashboard",
        processMode: ProcessMode = .any,
        session: URLSession? = nil,
        commandRunner: CommandRunning = SystemCommandRunner(),
        dateProvider: @escaping () -> Date = Date.init,
        daemonDirectoryURL: URL = AntigravityDashboardProvider.defaultDaemonDirectoryURL(),
        isProcessAlive: (@Sendable (Int32) -> Bool)? = nil
    ) {
        self.id = id
        self.processMode = processMode
        // 本地 language_server 使用自签名证书，且回环地址不应经过系统代理。
        self.session = session ?? Self.makeTrustingSession()
        self.commandRunner = commandRunner
        self.dateProvider = dateProvider
        self.daemonDirectoryURL = daemonDirectoryURL
        self.isProcessAlive = isProcessAlive ?? Self.defaultIsProcessAlive
    }

    static func defaultDaemonDirectoryURL() -> URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".gemini/antigravity/daemon", isDirectory: true)
    }

    private static func defaultIsProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    func fetchSnapshot(timeout: TimeInterval) async throws -> ProviderSnapshot {
        let fetchedAt = dateProvider()

        // 1. 解析本地端点：
        //    - `.languageServer` / `.any` 优先读取 `~/.gemini/antigravity/daemon/*.json`
        //      （Antigravity 2.x 不再把 --csrf_token 放进进程命令行，且二进制名改为 language_server），
        //      无可用 daemon manifest 时再回退到进程/端口探测；
        //    - `.cli` 先定位运行中的 agy 进程，若该 PID 对应了 daemon manifest 则直接复用其端口与 CSRF，
        //      否则走 lsof + ps 解析。
        var endpoints: [AntigravityEndpoint] = []
        if processMode != .cli {
            endpoints = discoverDaemonEndpoints()
        }

        if endpoints.isEmpty {
            let pid = try await findLanguageServerPID()
            guard let pid else {
                throw QuotaFetchError.sourceUnavailable(detail: missingProcessDetail)
            }
            let manifestEndpoints = discoverDaemonEndpoints(matchingPID: pid)
            if !manifestEndpoints.isEmpty {
                endpoints = manifestEndpoints
            } else {
                endpoints = try await resolveEndpoints(pid: pid)
            }
        }

        return try await fetchSnapshot(from: endpoints, fetchedAt: fetchedAt, timeout: timeout)
    }

    private func fetchSnapshot(
        from endpoints: [AntigravityEndpoint],
        fetchedAt: Date,
        timeout: TimeInterval
    ) async throws -> ProviderSnapshot {
        // 3. 优先 RetrieveUserQuotaSummary 拿结构化配额摘要
        var lastError: Error?
        var summaryData: Data?
        var workingEndpoint: AntigravityEndpoint?
        for endpoint in endpoints {
            do {
                summaryData = try await fetchQuotaSummary(endpoint: endpoint, timeout: timeout)
                workingEndpoint = endpoint
                break
            } catch {
                lastError = error
                continue
            }
        }

        // 4. 拿 GetUserStatus 用于 tier / planEnd / 降级额度；若上面已有可用端点则优先复用它
        let statusEndpoints: [AntigravityEndpoint] = {
            guard let workingEndpoint else { return endpoints }
            return [workingEndpoint] + endpoints.filter { $0 != workingEndpoint }
        }()
        var userStatusData: Data?
        for endpoint in statusEndpoints {
            do {
                userStatusData = try await fetchUserStatus(endpoint: endpoint, timeout: timeout)
                break
            } catch {
                lastError = error
                continue
            }
        }

        // 5. 解析：优先用摘要，摘要解析失败且 userStatus 可用时降级到 GetUserStatus
        if let summaryData {
            let tier = userStatusData.flatMap { Self.parseTier(from: $0) }
            let planEnd = userStatusData.flatMap { Self.parsePlanEnd(from: $0, relativeTo: fetchedAt) }
            do {
                return try await parseQuotaSummary(
                    data: summaryData,
                    fetchedAt: fetchedAt,
                    tier: tier,
                    planEnd: planEnd
                )
            } catch {
                lastError = error
            }
        }

        if let userStatusData {
            return try await parseUserStatusResponse(data: userStatusData, fetchedAt: fetchedAt)
        }

        throw lastError ?? QuotaFetchError.sourceUnavailable(detail: "所有端口都失败")
    }

    // MARK: - Antigravity 2.x Daemon Manifest 发现

    /// 扫描 `~/.gemini/antigravity/daemon/*.json`（如 `hub_*.json` / `ls_*.json`），
    /// 按修改时间倒序过滤出对应 PID 仍存活的本地服务端连接信息。
    func discoverDaemonEndpoints(matchingPID: Int32? = nil) -> [AntigravityEndpoint] {
        let manifests = loadLiveDaemonManifests(matchingPID: matchingPID)
        var endpoints: [AntigravityEndpoint] = []
        var seen: Set<AntigravityEndpoint> = []

        func appendUnique(_ endpoint: AntigravityEndpoint) {
            if seen.insert(endpoint).inserted {
                endpoints.append(endpoint)
            }
        }

        for manifest in manifests {
            let requiresCSRF = !manifest.csrfToken.isEmpty
            // Antigravity 2.x 本地连接默认走 httpPort（无自签名 TLS 握手开销），失败再回退 httpsPort
            if let httpPort = manifest.httpPort, httpPort > 0 {
                appendUnique(AntigravityEndpoint(
                    scheme: "http",
                    host: "127.0.0.1",
                    port: httpPort,
                    csrfToken: manifest.csrfToken,
                    requiresCSRF: requiresCSRF
                ))
            }
            if let httpsPort = manifest.httpsPort, httpsPort > 0 {
                appendUnique(AntigravityEndpoint(
                    scheme: "https",
                    host: "127.0.0.1",
                    port: httpsPort,
                    csrfToken: manifest.csrfToken,
                    requiresCSRF: requiresCSRF
                ))
            }
            if let connectPort = manifest.connectPort, connectPort > 0 {
                appendUnique(AntigravityEndpoint(
                    scheme: "https",
                    host: "127.0.0.1",
                    port: connectPort,
                    csrfToken: manifest.csrfToken,
                    requiresCSRF: requiresCSRF
                ))
                appendUnique(AntigravityEndpoint(
                    scheme: "http",
                    host: "127.0.0.1",
                    port: connectPort,
                    csrfToken: manifest.csrfToken,
                    requiresCSRF: requiresCSRF
                ))
            }
        }
        return endpoints
    }

    func loadLiveDaemonManifests(matchingPID: Int32? = nil) -> [DaemonManifest] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: daemonDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let jsonURLs = urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if lDate != rDate { return lDate > rDate }
                return lhs.lastPathComponent < rhs.lastPathComponent
            }

        var manifests: [DaemonManifest] = []
        for url in jsonURLs {
            guard let data = try? Data(contentsOf: url),
                  let manifest = Self.parseDaemonManifest(data: data)
            else { continue }
            if let matchingPID, manifest.pid != matchingPID { continue }
            guard isProcessAlive(manifest.pid) else { continue }
            manifests.append(manifest)
        }
        return manifests
    }

    static func parseDaemonManifest(data: Data) -> DaemonManifest? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        guard let pid = parseInt32(json["pid"]), pid > 0 else { return nil }
        let httpPort = parsePort(json["httpPort"] ?? json["http_port"])
        let httpsPort = parsePort(json["httpsPort"] ?? json["https_port"])
        let connectPort = parsePort(json["connectPort"] ?? json["connect_port"] ?? json["port"])
        guard httpPort != nil || httpsPort != nil || connectPort != nil else { return nil }
        let csrfToken = (json["csrfToken"] as? String)
            ?? (json["csrf_token"] as? String)
            ?? ""
        return DaemonManifest(
            pid: pid,
            httpPort: httpPort,
            httpsPort: httpsPort,
            connectPort: connectPort,
            csrfToken: csrfToken.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func parseInt32(_ value: Any?) -> Int32? {
        if let num = value as? NSNumber { return num.int32Value }
        if let s = value as? String { return Int32(s) }
        return nil
    }

    private static func parsePort(_ value: Any?) -> Int? {
        let port: Int?
        if let num = value as? NSNumber {
            port = num.intValue
        } else if let s = value as? String {
            port = Int(s)
        } else {
            port = nil
        }
        guard let port, port > 0 && port <= 65535 else { return nil }
        return port
    }

    // MARK: - 进程发现（兼容旧版 IDE 与 CLI）

    private func findLanguageServerPID() async throws -> Int32? {
        // 1. 先查找 language_server 进程（Antigravity 1.x IDE 与 2.x App）
        if processMode != .cli {
            let lsPatterns = [
                "pgrep -f 'Antigravity\\.app.*/language_server' | head -1",
                "pgrep -f language_server_macos | head -1",
                "pgrep -f '[\\/]bin[\\/]language_server' | head -1"
            ]
            for pattern in lsPatterns {
                let lsResult = try await commandRunner.run("/bin/sh", ["-c", pattern])
                let lsTrimmed = lsResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !lsTrimmed.isEmpty, let pid = Int32(lsTrimmed) {
                    return pid
                }
            }
        }

        // 2. 查找 agy CLI 进程（多种匹配方式，避免路径差异）
        guard processMode != .languageServer else { return nil }
        let agyPatterns = [
            "pgrep -x agy | head -1",
            "pgrep -f '[\\/]bin[\\/]agy' | head -1",
            "ps aux | grep -E '[a]gy$' | awk '{print $2}' | head -1",
            "ps aux | grep -E '[a]gy\\s' | awk '{print $2}' | head -1"
        ]
        for pattern in agyPatterns {
            let result = try await commandRunner.run(
                "/bin/sh",
                ["-c", pattern]
            )
            let trimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let pid = Int32(trimmed) {
                return pid
            }
        }

        return nil
    }

    private var missingProcessDetail: String {
        switch processMode {
        case .languageServer:
            return "Antigravity 未运行或未就绪（未找到 daemon 配置或 language_server 进程）"
        case .cli:
            return "Antigravity CLI 未运行（找不到 agy 进程）"
        case .any:
            return "Antigravity App/CLI 未运行或未就绪（未找到 daemon 配置、language_server 或 agy 进程）"
        }
    }

    // MARK: - 端点解析

    private func resolveEndpoints(pid: Int32) async throws -> [AntigravityEndpoint] {
        let lsofResult = try await commandRunner.run(
            "/usr/sbin/lsof",
            ["-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-p", String(pid)]
        )
        let lsofOutput = lsofResult.stdout

        let portRegex = try NSRegularExpression(pattern: "(?:127\\.0\\.0\\.1|\\[::1\\]|\\*):(\\d+)")
        let portRange = NSRange(lsofOutput.startIndex..., in: lsofOutput)
        let portMatches = portRegex.matches(in: lsofOutput, range: portRange)
        var seenPorts: Set<Int> = []
        let ports = portMatches.compactMap { match -> Int? in
            guard let r = Range(match.range(at: 1), in: lsofOutput),
                  let port = Int(lsofOutput[r]),
                  port > 0,
                  seenPorts.insert(port).inserted else { return nil }
            return port
        }
        guard !ports.isEmpty else {
            throw QuotaFetchError.sourceUnavailable(
                detail: "未找到 Antigravity language_server 监听端口"
            )
        }

        // 判断进程类型：IDE/App 需要 CSRF token，旧版 CLI 可能不需要
        let psResult = try await commandRunner.run(
            "/bin/ps",
            ["-p", String(pid), "-ww", "-o", "command="]
        )
        let commandLine = psResult.stdout
        let isCLI = Self.isCLIProcess(commandLine)

        let csrf: String
        if isCLI {
            csrf = ""
        } else {
            csrf = Self.extractCSRFToken(from: commandLine)
        }

        return ports.flatMap { portInt -> [AntigravityEndpoint] in
            return [
                AntigravityEndpoint(
                    scheme: "https",
                    host: "127.0.0.1",
                    port: portInt,
                    csrfToken: csrf,
                    requiresCSRF: !isCLI && !csrf.isEmpty
                ),
                AntigravityEndpoint(
                    scheme: "http",
                    host: "127.0.0.1",
                    port: portInt,
                    csrfToken: csrf,
                    requiresCSRF: !isCLI && !csrf.isEmpty
                )
            ]
        }
    }

    private static func extractCSRFToken(from commandLine: String) -> String {
        let patterns = [
            "csrf_token=([A-Za-z0-9_-]+)",
            "--csrf_token\\s+([A-Za-z0-9_-]+)"
        ]
        let range = NSRange(commandLine.startIndex..., in: commandLine)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: commandLine, range: range),
                  let r = Range(match.range(at: 1), in: commandLine) else { continue }
            return String(commandLine[r])
        }
        return ""
    }

    private static func isCLIProcess(_ commandLine: String) -> Bool {
        let lower = commandLine.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // agy CLI 的 command line 通常就是 "agy" 或包含 antigravity-cli
        if lower == "agy" || lower.contains("antigravity-cli") || lower.contains("antigravity_cli") {
            return true
        }
        // 如果包含 language_server 路径但不是 IDE/App 路径，也认为是 CLI
        if lower.contains("language_server") {
            let isIDE = lower.contains("antigravity ide.app") || lower.contains("antigravity.app")
            return !isIDE
        }
        return false
    }

    // MARK: - 网络请求

    private func fetchQuotaSummary(endpoint: AntigravityEndpoint, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(
            url: endpoint.url(path: "/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary"),
            timeoutInterval: timeout
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        if endpoint.requiresCSRF, !endpoint.csrfToken.isEmpty {
            request.setValue(endpoint.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
            request.setValue(endpoint.csrfToken, forHTTPHeaderField: "X-Antigravity-Csrf-Token")
        }
        request.httpBody = Data(#"{"forceRefresh":true}"#.utf8)

        return try await performRequest(request: request)
    }

    private func fetchUserStatus(endpoint: AntigravityEndpoint, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(
            url: endpoint.url(path: "/exa.language_server_pb.LanguageServerService/GetUserStatus"),
            timeoutInterval: timeout
        )
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        if endpoint.requiresCSRF, !endpoint.csrfToken.isEmpty {
            request.setValue(endpoint.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
            request.setValue(endpoint.csrfToken, forHTTPHeaderField: "X-Antigravity-Csrf-Token")
        }
        request.httpBody = Data(
            #"{"metadata":{"ideName":"antigravity","extensionName":"antigravity","locale":"en"},"wrapper_data":{}}"#.utf8
        )

        return try await performRequest(request: request)
    }

    private func performRequest(request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw QuotaFetchError.transient(detail: "Antigravity 返回非 HTTP 响应")
            }
            switch http.statusCode {
            case 200..<300:
                return data
            case 401, 403:
                throw QuotaFetchError.sourceUnavailable(
                    detail: "Antigravity csrf_token 无效（HTTP \(http.statusCode)），请重新启动 Antigravity"
                )
            default:
                let body = String(data: data, encoding: .utf8) ?? ""
                throw QuotaFetchError.transient(
                    detail: "Antigravity HTTP \(http.statusCode)：\(body.prefix(100))"
                )
            }
        } catch let error as QuotaFetchError {
            throw error
        } catch {
            throw QuotaFetchError.transient(detail: "Antigravity 网络错误：\(error.localizedDescription)")
        }
    }

    // MARK: - 解析 Quota Summary

    private func parseQuotaSummary(
        data: Data,
        fetchedAt: Date,
        tier: String?,
        planEnd: Date? = nil
    ) async throws -> ProviderSnapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QuotaFetchError.transient(detail: "Antigravity 配额摘要非 JSON")
        }
        let groups: [[String: Any]]? =
            ((json["response"] as? [String: Any])?["groups"] as? [[String: Any]])
            ?? (json["groups"] as? [[String: Any]])
        guard let groups else {
            throw QuotaFetchError.transient(detail: "Antigravity 配额摘要缺少 response.groups")
        }

        let effectiveTier = tier  // 推断失败时不猜测，UI 只显示 Antigravity
        let windows: [QuotaWindow] = groups.flatMap { group -> [QuotaWindow] in
            guard let displayName = group["displayName"] as? String,
                  let buckets = group["buckets"] as? [[String: Any]],
                  !buckets.isEmpty
            else {
                return []
            }
            return buckets.map { bucket in
                let fraction = Self.parseFraction(bucket["remainingFraction"])
                let resetTimeStr = bucket["resetTime"] as? String
                let resetsAt = resetTimeStr.flatMap { Self.parseISO8601($0) }
                let windowKind = (bucket["window"] as? String)
                    ?? (bucket["bucketId"] as? String)
                    ?? ""
                let basePeriod = Self.windowPeriodSeconds(windowKind)

                // 已知标准 window 类型（five_hour / weekly 等）优先用标准周期长度，
                // 避免周期快结束时 diff 很小把“周额度”误标成“小时额度”；未知类型再按 diff 推断。
                let periodSeconds: TimeInterval? = {
                    if let basePeriod { return basePeriod }
                    if let resetsAt {
                        let diff = resetsAt.timeIntervalSince(fetchedAt)
                        if diff > 0 { return diff }
                    }
                    return nil
                }()

                let refreshDesc = resetsAt.map { QuotaResetText.description(for: $0, relativeTo: fetchedAt) } ?? "重置时间未知"

                return QuotaWindow(
                    title: displayName,
                    remainingFraction: max(0, min(1, fraction)),
                    refreshDescription: refreshDesc,
                    resetsAt: resetsAt,
                    periodSeconds: periodSeconds,
                    // Antigravity 每个 group（Gemini / Other / All Models 等）= 1 个独立订阅组
                    subscriptionGroup: displayName
                )
            }
        }

        if windows.isEmpty {
            throw QuotaFetchError.transient(detail: "Antigravity 配额摘要为空")
        }

        return ProviderSnapshot(
            kind: .antigravity,
            subscriptionTier: effectiveTier,
            availability: .available,
            quotas: windows,
            monthlyPrice: await ProviderPricing.localizedMonthlyPrice(kind: .antigravity, tier: effectiveTier),
            subscriptionExpiresAt: planEnd,
            subscriptionExpiresAtSource: planEnd == nil ? nil : .appCache,
            subscriptionExpiresAtConfidence: planEnd == nil ? nil : .medium,
            fetchedAt: fetchedAt
        )
    }

    // MARK: - 解析 GetUserStatus

    private func parseUserStatusResponse(data: Data, fetchedAt: Date) async throws -> ProviderSnapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QuotaFetchError.transient(detail: "Antigravity 响应非 JSON")
        }
        guard let userStatus = json["userStatus"] as? [String: Any] else {
            throw QuotaFetchError.transient(detail: "Antigravity 响应缺 userStatus")
        }

        let tier = Self.parseTier(from: userStatus)
        let planEnd = Self.parsePlanEnd(from: userStatus, relativeTo: fetchedAt)

        var windows: [QuotaWindow] = []
        if let cascadeData = userStatus["cascadeModelConfigData"] as? [String: Any],
           let models = cascadeData["clientModelConfigs"] as? [[String: Any]]
        {
            // 按模型家族聚合；没有 remainingFraction 时按 0 处理（与 agy quota 一致）
            var geminiFraction: Double?
            var geminiResetsAt: Date?
            var claudeGPTFraction: Double?
            var claudeGPTResetsAt: Date?

            for model in models {
                guard let quotaInfo = model["quotaInfo"] as? [String: Any] else { continue }
                let fraction = Self.parseFraction(quotaInfo["remainingFraction"])
                let resetTimeStr = quotaInfo["resetTime"] as? String
                let resetsAt = resetTimeStr.flatMap { Self.parseISO8601($0) }
                let label = (model["label"] as? String) ?? ""

                let lower = label.lowercased()
                if lower.contains("gemini") {
                    geminiFraction = min(geminiFraction ?? 1.0, fraction)
                    geminiResetsAt = resetsAt ?? geminiResetsAt
                } else if lower.contains("claude") || lower.contains("gpt") {
                    claudeGPTFraction = min(claudeGPTFraction ?? 1.0, fraction)
                    claudeGPTResetsAt = resetsAt ?? claudeGPTResetsAt
                }
            }

            if geminiFraction != nil || geminiResetsAt != nil {
                let fraction = geminiFraction ?? 0.0
                let periodSeconds: TimeInterval? = geminiResetsAt.flatMap { r in
                    let diff = r.timeIntervalSince(fetchedAt)
                    return diff > 0 ? diff : nil
                }
                let refreshDesc = geminiResetsAt.map { QuotaResetText.description(for: $0, relativeTo: fetchedAt) } ?? "重置时间未知"
                windows.append(QuotaWindow(
                    title: "Gemini Models",
                    remainingFraction: max(0, min(1, fraction)),
                    refreshDescription: refreshDesc,
                    resetsAt: geminiResetsAt,
                    periodSeconds: periodSeconds,
                    // fallback 路径下，Antigravity 仍是 2 个独立订阅：Gemini + 其他（Claude/GPT）
                    subscriptionGroup: "Gemini"
                ))
            }

            if claudeGPTFraction != nil || claudeGPTResetsAt != nil {
                let fraction = claudeGPTFraction ?? 0.0
                let periodSeconds: TimeInterval? = claudeGPTResetsAt.flatMap { r in
                    let diff = r.timeIntervalSince(fetchedAt)
                    return diff > 0 ? diff : nil
                }
                let refreshDesc = claudeGPTResetsAt.map { QuotaResetText.description(for: $0, relativeTo: fetchedAt) } ?? "重置时间未知"
                windows.append(QuotaWindow(
                    title: "Claude and GPT models",
                    remainingFraction: max(0, min(1, fraction)),
                    refreshDescription: refreshDesc,
                    resetsAt: claudeGPTResetsAt,
                    periodSeconds: periodSeconds,
                    subscriptionGroup: "Other"
                ))
            }
        }

        if windows.isEmpty {
            throw QuotaFetchError.transient(
                detail: "Antigravity 响应里没有任何 model 配额（账号未登录或未激活？）"
            )
        }

        return ProviderSnapshot(
            kind: .antigravity,
            subscriptionTier: tier,
            availability: .available,
            quotas: windows,
            monthlyPrice: await ProviderPricing.localizedMonthlyPrice(kind: .antigravity, tier: tier),
            subscriptionExpiresAt: planEnd,
            subscriptionExpiresAtSource: planEnd == nil ? nil : .appCache,
            subscriptionExpiresAtConfidence: planEnd == nil ? nil : .medium,
            fetchedAt: fetchedAt
        )
    }

    // MARK: - 工具

    private static func parsePlanEnd(from data: Data, relativeTo now: Date) -> Date? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let userStatus = json["userStatus"] as? [String: Any]
        else {
            return nil
        }
        return parsePlanEnd(from: userStatus, relativeTo: now)
    }

    private static func parsePlanEnd(from userStatus: [String: Any], relativeTo now: Date) -> Date? {
        guard let planStatus = userStatus["planStatus"] as? [String: Any],
              let raw = planStatus["planEnd"] as? String,
              let date = parseISO8601(raw),
              date > now
        else {
            return nil
        }
        return date
    }

    private static func parseTier(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let userStatus = json["userStatus"] as? [String: Any]
        else {
            return nil
        }
        return parseTier(from: userStatus)
    }

    private static func parseTier(from userStatus: [String: Any]) -> String? {
        let planStatus = userStatus["planStatus"] as? [String: Any]
        let planInfo = planStatus?["planInfo"] as? [String: Any]
        let planName = planInfo?["planName"] as? String ?? ""
        let userTier = userStatus["userTier"] as? [String: Any]
        let userTierName = userTier?["name"] as? String ?? ""
        let teamsTier = planInfo?["teamsTier"] as? String ?? ""

        let lowerPlan = planName.lowercased()
        let lowerUserTier = userTierName.lowercased()

        // 1. userTier.name 中明确出现 Pro/Plus/Ultra 时优先采用
        //    description 经常包含升级引导（如 "upgrade to Pro"），不能作为直接证据。
        if let explicit = explicitTier(in: userTierName) {
            return explicit
        }

        // 2. 启发式：planInfo.planName 显示 "Pro" 但 userTier 是 Starter Quota 时，
        //    实际 Google AI 订阅往往是 Plus（$4.99），而不是 Antigravity 工作区层面的 Pro。
        //    因为 Starter Quota 通常对应 Free / Google AI Plus 用户的基础配额。
        if lowerPlan.contains("pro"),
           lowerUserTier.contains("starter")
        {
            return "Plus"
        }

        // 3. planInfo.planName
        if let tier = normalizedTierKeyword(planName) {
            return tier
        }

        // 4. userTier.name（清理后）
        let cleanedUserTier = userTierName
            .replacingOccurrences(of: "Antigravity ", with: "")
            .replacingOccurrences(of: "Antigravity", with: "")
            .trimmingCharacters(in: .whitespaces)
        if let tier = normalizedTierKeyword(cleanedUserTier) {
            return tier
        }

        // 5. teamsTier
        if !teamsTier.isEmpty {
            let cleanTier = teamsTier.replacingOccurrences(of: "TEAMS_TIER_", with: "")
            return normalizedTierKeyword(cleanTier) ?? cleanTier.capitalized
        }

        return nil
    }

    private static func explicitTier(in text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("ultra") { return "Ultra" }
        if lower.contains("pro") && !lower.contains("promo") { return "Pro" }
        if lower.contains("plus") { return "Plus" }
        return nil
    }

    private static func normalizedTierKeyword(_ text: String) -> String? {
        let lower = text.lowercased()
        if lower.contains("ultra") { return "Ultra" }
        if lower.contains("pro") { return "Pro" }
        if lower.contains("plus") { return "Plus" }
        return nil
    }

    private static func parseFraction(_ value: Any?) -> Double {
        if let num = value as? NSNumber { return num.doubleValue }
        if let d = value as? Double { return d }
        if let s = value as? String, let d = Double(s) { return d }
        return 0.0
    }

    private static func windowPeriodSeconds(_ window: String) -> TimeInterval? {
        let lower = window.lowercased()
        if lower.contains("five_hour") || lower.contains("five-hour") || lower.contains("5h") {
            return 5 * 3600
        }
        if lower.contains("weekly") || lower.contains("week") {
            return 7 * 86400
        }
        if lower.contains("daily") || lower.contains("day") {
            return 86400
        }
        if lower.contains("monthly") || lower.contains("month") {
            return 30 * 86400
        }
        return nil
    }

    private static func parseISO8601(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    private static func makeTrustingSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 30
        // 回环请求（127.0.0.1）直连本地 language_server，避免被系统代理拦截或转发
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config, delegate: TrustingURLSessionDelegate(), delegateQueue: nil)
    }
}

// MARK: - 端点模型

struct AntigravityEndpoint: Hashable, Sendable {
    let scheme: String
    let host: String
    let port: Int
    let csrfToken: String
    let requiresCSRF: Bool

    func url(path: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port
        components.path = path
        return components.url!
    }
}

// MARK: - 自签名证书信任

private final class TrustingURLSessionDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }
}

// MARK: - 命令运行抽象

protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult
}

struct CommandResult: Sendable {
    let stdout: String
    let stderr: String
    let exitCode: Int32
}

/// 默认实现：用 `Process` 跑命令（非 PTY，足够 pgrep/lsof/ps 这种一次性查询）。
struct SystemCommandRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        let result = try await TTYCommandRunner.runNonPTY(executable: executable, arguments: arguments, timeout: 5)
        return CommandResult(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
    }
}
