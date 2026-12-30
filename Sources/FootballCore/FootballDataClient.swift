import Foundation
import CryptoKit

actor FootballDataClient {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    enum Failure: Error { case http(Int), throttled }
    private struct Snapshot: Codable, Sendable {
        let received: Date
        let body: Data
    }
    struct Window: Codable {
        var starts: [Date] = []
        var blockedUntil: Date?

        mutating func delay(at now: Date) -> TimeInterval {
            starts.removeAll { now.timeIntervalSince($0) >= 60 }
            let minute = starts.count >= 10 ? starts[0].addingTimeInterval(60) : .distantPast
            let spacing = starts.last?.addingTimeInterval(1) ?? .distantPast
            return max(0, max(minute, spacing).timeIntervalSince(now))
        }
    }

    private let token: String
    private let directory: URL
    private let transport: Transport
    private var window: Window
    private var memory: [URL: Snapshot] = [:]
    private var pending: [URL: Task<Snapshot, Error>] = [:]

    init(token: String, directory: URL, transport: @escaping Transport = FootballDataClient.fetch) {
        self.token = token
        self.directory = directory
        self.transport = transport
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let previous = try? Data(contentsOf: directory.appendingPathComponent("request-window"))
        window = previous.flatMap { try? JSONDecoder().decode(Window.self, from: $0) } ?? Window()
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: SameOriginOnly(), delegateQueue: nil)
    static let fetch: Transport = { request in
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    private func url(for path: String, query: [URLQueryItem]) throws -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "api.football-data.org"
        parts.path = "/v4/" + path
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { throw URLError(.badURL) }
        return url
    }

    private func file(for url: URL) -> URL {
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hash)
    }

    private func snapshot(for url: URL) -> Snapshot? {
        if let snapshot = memory[url] { return snapshot }
        guard let data = try? Data(contentsOf: file(for: url)),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        remember(snapshot, for: url)
        return snapshot
    }

    private func remember(_ snapshot: Snapshot, for url: URL) {
        if memory.count >= 128 && memory[url] == nil,
           let oldest = memory.min(by: { $0.value.received < $1.value.received })?.key {
            memory.removeValue(forKey: oldest)
        }
        memory[url] = snapshot
    }

    func cached<T: Decodable & Sendable>(_ type: T.Type, path: String, query: [URLQueryItem]) -> T? {
        cachedWithReceipt(type, path: path, query: query)?.value
    }

    func cachedWithReceipt<T: Decodable & Sendable>(_ type: T.Type, path: String,
                                                      query: [URLQueryItem] = []) -> (value: T, received: Date)? {
        guard let url = try? url(for: path, query: query), let snapshot = snapshot(for: url),
              let value = try? Self.decode(type, snapshot.body) else { return nil }
        return (value, snapshot.received)
    }

    func read<T: Decodable & Sendable>(_ type: T.Type, path: String, query: [URLQueryItem] = [],
                                       ttl: TimeInterval, refresh: Bool = false) async throws -> T {
        try await readWithReceipt(type, path: path, query: query, ttl: ttl, refresh: refresh).value
    }

    func readWithReceipt<T: Decodable & Sendable>(_ type: T.Type, path: String, query: [URLQueryItem],
        ttl: TimeInterval, refresh: Bool = false) async throws -> (value: T, received: Date) {
        try Task.checkCancellation()
        let url = try url(for: path, query: query)
        let file = file(for: url)
        let cached = snapshot(for: url)
        if !refresh, let cached, Date().timeIntervalSince(cached.received) < ttl,
           let value = try? Self.decode(type, cached.body) { return (value, cached.received) }

        do {
            let task: Task<Snapshot, Error>
            if let existing = pending[url] {
                task = existing
            } else {
                // Independent requests can overlap after the shared rate gate.
                // Same-URL reads still join the one in-flight request.
                task = Task {
                    defer { pending[url] = nil }
                    try await reserve()
                    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
                    request.setValue(token, forHTTPHeaderField: "X-Auth-Token")
                    let (bytes, http) = try await transport(request)
                    if http.statusCode == 429 {
                        let reset = http.value(forHTTPHeaderField: "Retry-After") ?? http.value(forHTTPHeaderField: "X-RequestCounter-Reset")
                        window.blockedUntil = Date().addingTimeInterval(max(60, Double(reset ?? "") ?? 60))
                        try saveWindow()
                    }
                    guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
                    _ = try Self.decode(type, bytes)
                    let result = Snapshot(received: Date(), body: bytes)
                    remember(result, for: url)
                    try? JSONEncoder().encode(result).write(to: file, options: .atomic)
                    return result
                }
                pending[url] = task
            }
            let snapshot = try await task.value
            try Task.checkCancellation()
            return (try Self.decode(type, snapshot.body), snapshot.received)
        } catch {
            try Task.checkCancellation()
            if let cached { return (try Self.decode(type, cached.body), cached.received) }
            throw error
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ bytes: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: bytes)
    }

    private func reserve() async throws {
        while true {
            try Task.checkCancellation()
            let now = Date()
            if let until = window.blockedUntil, until > now { throw Failure.throttled }
            let wait = window.delay(at: now)
            if wait <= 0 {
                window.starts.append(now)
                try saveWindow()
                return
            }
            try await Task.sleep(for: .seconds(wait))
        }
    }

    private func saveWindow() throws {
        try JSONEncoder().encode(window).write(to: directory.appendingPathComponent("request-window"), options: .atomic)
    }
}

private final class SameOriginOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

