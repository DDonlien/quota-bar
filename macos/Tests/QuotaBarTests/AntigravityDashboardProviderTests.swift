import Foundation
import Testing
@testable import QuotaBar

@Suite("AntigravityDashboardProvider", .serialized)
struct AntigravityDashboardProviderTests {

    @Test("discovers live Antigravity 2.x daemon manifest, sends both CSRF headers without query param, parses all buckets and planEnd")
    func fetchesFromLiveDaemonManifest() async throws {
        let dir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // 写一个已退出进程的旧 manifest 和一个存活进程的新 manifest
        let deadJSON = #"{"pid":11111,"httpPort":61001,"httpsPort":61000,"csrfToken":"stale-token"}"#
        let liveJSON = #"{"pid":22222,"httpPort":62001,"httpsPort":62000,"lsVersion":"2.35.2","csrfToken":"live-csrf-token"}"#
        try Data(deadJSON.utf8).write(to: dir.appendingPathComponent("hub_61001.json"))
        try Data(liveJSON.utf8).write(to: dir.appendingPathComponent("hub_62001.json"))

        let now = ISO8601DateFormatter().date(from: "2026-12-01T08:00:00Z")!
        let capturedRequests = RequestRecorder()

        let session = Self.mockSession { request in
            capturedRequests.append(request)
            let path = request.url?.path ?? ""
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            if path.hasSuffix("RetrieveUserQuotaSummary") {
                let body: [String: Any] = [
                    "response": [
                        "groups": [
                            [
                                "displayName": "Gemini Models",
                                "buckets": [
                                    [
                                        "window": "five_hour",
                                        "remainingFraction": 0.72,
                                        "resetTime": "2026-12-01T11:30:00Z",
                                    ],
                                    [
                                        "window": "weekly",
                                        "remainingFraction": 0.85,
                                        "resetTime": "2026-12-06T08:00:00Z",
                                    ],
                                ],
                            ],
                        ],
                    ],
                ]
                return (response, try JSONSerialization.data(withJSONObject: body))
            }
            if path.hasSuffix("GetUserStatus") {
                let body: [String: Any] = [
                    "userStatus": [
                        "userTier": ["name": "Google AI Pro"],
                        "planStatus": [
                            "planEnd": "2026-12-25T00:00:00Z",
                            "planInfo": ["planName": "Pro"],
                        ],
                    ],
                ]
                return (response, try JSONSerialization.data(withJSONObject: body))
            }
            throw URLError(.fileDoesNotExist)
        }

        let provider = AntigravityDashboardProvider(
            id: "antigravity-rpc",
            processMode: .languageServer,
            session: session,
            commandRunner: FailingCommandRunner(),
            dateProvider: { now },
            daemonDirectoryURL: dir,
            isProcessAlive: { pid in pid == 22222 }
        )

        let snapshot = try await provider.fetchSnapshot(timeout: 5)
        #expect(snapshot.kind == .antigravity)
        #expect(snapshot.availability == .available)
        #expect(snapshot.subscriptionTier == "Pro")
        #expect(snapshot.quotas.count == 2)
        #expect(snapshot.quotas[0].title == "Gemini Models")
        #expect(snapshot.quotas[0].periodSeconds == TimeInterval(5 * 3600))
        #expect(snapshot.quotas[0].remainingFraction == 0.72)
        #expect(snapshot.quotas[1].periodSeconds == TimeInterval(7 * 86400))
        #expect(snapshot.quotas[1].remainingFraction == 0.85)
        #expect(snapshot.subscriptionExpiresAt == ISO8601DateFormatter().date(from: "2026-12-25T00:00:00Z"))
        #expect(snapshot.subscriptionExpiresAtSource == .appCache)

        let requests = capturedRequests.requests
        #expect(requests.count == 2)
        for req in requests {
            #expect(req.url?.scheme == "http")
            #expect(req.url?.port == 62001)
            #expect(req.url?.query == nil, "CSRF token 不应拼接在 URL query 中")
            #expect(req.value(forHTTPHeaderField: "X-Codeium-Csrf-Token") == "live-csrf-token")
            #expect(req.value(forHTTPHeaderField: "X-Antigravity-Csrf-Token") == "live-csrf-token")
            #expect(req.value(forHTTPHeaderField: "Connect-Protocol-Version") == "1")
        }
    }

    @Test("falls back to GetUserStatus model quotas when RetrieveUserQuotaSummary returns empty groups")
    func fallsBackToUserStatusWhenSummaryUnparseable() async throws {
        let dir = Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let liveJSON = #"{"pid":33333,"httpPort":63001,"csrfToken":"tok"}"#
        try Data(liveJSON.utf8).write(to: dir.appendingPathComponent("ls_33333.json"))

        let now = ISO8601DateFormatter().date(from: "2026-12-01T08:00:00Z")!
        let session = Self.mockSession { request in
            let path = request.url?.path ?? ""
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            if path.hasSuffix("RetrieveUserQuotaSummary") {
                return (response, Data(#"{"response":{"groups":[]}}"#.utf8))
            }
            let body: [String: Any] = [
                "userStatus": [
                    "userTier": ["name": "Google AI Ultra"],
                    "cascadeModelConfigData": [
                        "clientModelConfigs": [
                            [
                                "label": "Gemini 3 Pro",
                                "quotaInfo": [
                                    "remainingFraction": 0.6,
                                    "resetTime": "2026-12-01T13:00:00Z",
                                ],
                            ],
                        ],
                    ],
                ],
            ]
            return (response, try JSONSerialization.data(withJSONObject: body))
        }

        let provider = AntigravityDashboardProvider(
            id: "antigravity-rpc",
            processMode: .languageServer,
            session: session,
            commandRunner: FailingCommandRunner(),
            dateProvider: { now },
            daemonDirectoryURL: dir,
            isProcessAlive: { $0 == 33333 }
        )

        let snapshot = try await provider.fetchSnapshot(timeout: 5)
        #expect(snapshot.availability == .available)
        #expect(snapshot.subscriptionTier == "Ultra")
        #expect(snapshot.quotas.count == 1)
        #expect(snapshot.quotas[0].title == "Gemini Models")
        #expect(snapshot.quotas[0].remainingFraction == 0.6)
    }

    @Test("Antigravity no longer advertises broken embedded WebView authorization")
    func antigravityDoesNotOfferWebViewAuth() {
        #expect(ProviderKind.antigravity.webAuthorizationURL == nil)
        #expect(ProviderKind.antigravity.availableAuthRemediationTiers.isEmpty)
        #expect(SubscriptionExpirySources.sources(for: .antigravity).isEmpty)
    }

    // MARK: - Helpers

    private static func makeTempDirectory() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("quota-bar-antigravity-tests-\(UUID().uuidString)", isDirectory: true)
    }

    private static func mockSession(
        handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> URLSession {
        AntigravityMockURLProtocol.responseHandler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AntigravityMockURLProtocol.self]
        return URLSession(configuration: config)
    }
}

private struct FailingCommandRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String]) async throws -> CommandResult {
        Issue.record("命中存活 daemon manifest 时不应触发 shell 命令探测：\(executable) \(arguments)")
        return CommandResult(stdout: "", stderr: "", exitCode: 1)
    }
}

private final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _requests
    }
    func append(_ request: URLRequest) {
        lock.lock()
        defer { lock.unlock() }
        _requests.append(request)
    }
}

private final class AntigravityMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responseHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.responseHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
