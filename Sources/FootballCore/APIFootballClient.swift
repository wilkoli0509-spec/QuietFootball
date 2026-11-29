import Foundation
import CryptoKit

enum APIReadError: Error {
    case unavailable, quota, rateLimited
}

// The quota belongs to the key. This local counter guards one installation;
// the service remains authoritative when several devices share the same key.
actor APIFootballClient {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private struct Snapshot: Codable {
        let received: Date
        let body: Data
    }
    private struct Budget: Codable {
        var utcDay: Int
        var used: Int
        var blockedUntil: Date?
    }
    private let key: String
    private let directory: URL
    private let transport: Transport
    private let clock: @Sendable () -> Date
    private var budget: Budget
    private var memory = [String: Snapshot]()
    private var pending = [String: Task<Snapshot, Error>]()
    private var retryAfter = [String: Date]()

    init(key: String, directory: URL, clock: @escaping @Sendable () -> Date = { Date() },
         transport: @escaping Transport = APIFootballClient.fetch) {
        self.key = key
        self.directory = directory
        self.clock = clock
        self.transport = transport
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let saved = try? Data(contentsOf: directory.appendingPathComponent("budget"))
        budget = saved.flatMap { try? JSONDecoder().decode(Budget.self, from: $0) }
            ?? Budget(utcDay: -1, used: 0)
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    static let fetch: Transport = { request in
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIReadError.unavailable }
        return (data, http)
    }

    func rows<T: Decodable & Sendable>(_ type: T.Type, path: String, query: [String: String],
                                       expires: @Sendable (Date) -> Date) async throws -> [T] {
        try await snapshotRows(type, path: path, query: query, expires: expires).rows
    }

    func snapshotRows<T: Decodable & Sendable>(_ type: T.Type, path: String, query: [String: String],
                                               expires: @Sendable (Date) -> Date) async throws -> (rows: [T], received: Date) {
        try Task.checkCancellation()
        var url = URLComponents()
        url.scheme = "https"
        url.host = "v3.football.api-sports.io"
        url.path = "/" + path
        url.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
        guard let endpoint = url.url else { throw APIReadError.unavailable }
        let id = SHA256.hash(data: Data(endpoint.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = directory.appendingPathComponent(id)
        let decoder = JSONDecoder()
        let cached = memory[id] ?? (try? decoder.decode(Snapshot.self, from: Data(contentsOf: file)))
        if let cached, expires(cached.received) > clock(),
           let decoded = try? Self.decode(type, cached.body) {
            memory[id] = cached
            return (decoded, cached.received)
        }

        do {
            let task: Task<Snapshot, Error>
            if let existing = pending[id] {
                task = existing
            } else {
                let now = clock()
                if let next = retryAfter[id], next > now { throw APIReadError.unavailable }
                try reserve(now)
                var request = URLRequest(url: endpoint, timeoutInterval: 12)
                request.setValue(key, forHTTPHeaderField: "x-apisports-key")
                task = Task { [request] in
                    defer { pending[id] = nil }
                    do {
                        let (bytes, http) = try await transport(request)
                        if http.statusCode == 429 {
                            let seconds = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
                            budget.blockedUntil = clock().addingTimeInterval(max(60, seconds))
                            try persistBudget()
                        }
                        guard http.statusCode == 200 else { throw APIReadError.unavailable }
                        if http.value(forHTTPHeaderField: "x-ratelimit-requests-remaining") == "0" {
                            budget.used = 100
                            try persistBudget()
                        }
                        _ = try Self.decode(type, bytes)
                        let snapshot = Snapshot(received: clock(), body: bytes)
                        if memory.count >= 128 { memory.removeAll(keepingCapacity: true) }
                        memory[id] = snapshot
                        try? JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
                        return snapshot
                    } catch {
                        retryAfter[id] = clock().addingTimeInterval(60)
                        switch error {
                        case APIReadError.quota:
                            budget.used = 100
                            try persistBudget()
                        case APIReadError.rateLimited:
                            budget.blockedUntil = clock().addingTimeInterval(60)
                            try persistBudget()
                        default: break
                        }
                        throw error
                    }
                }
                pending[id] = task
            }
            let snapshot = try await task.value
            return (try Self.decode(type, snapshot.body), snapshot.received)
        } catch {
            if let cached { return (try Self.decode(type, cached.body), cached.received) }
            throw error
        }
    }

    private func reserve(_ now: Date) throws {
        let day = Int(now.timeIntervalSince1970 / 86_400)
        if day != budget.utcDay { budget = Budget(utcDay: day, used: 0) }
        guard budget.used < 100, (budget.blockedUntil ?? .distantPast) <= now else { throw APIReadError.quota }
        budget.used += 1
        try persistBudget()
    }

    private func persistBudget() throws {
        try JSONEncoder().encode(budget).write(to: directory.appendingPathComponent("budget"), options: .atomic)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ bytes: Data) throws -> [T] {
        try JSONDecoder().decode(APIEnvelope<T>.self, from: bytes).rows
    }
}

private struct APIEnvelope<Row: Decodable>: Decodable {
    enum Keys: String, CodingKey { case errors, response }
    let rows: [Row]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let messages = try? c.decode([String: String].self, forKey: .errors), !messages.isEmpty {
            if messages.keys.contains(where: { $0.lowercased() == "ratelimit" }) { throw APIReadError.rateLimited }
            if messages.values.contains(where: { $0.localizedCaseInsensitiveContains("day") && $0.localizedCaseInsensitiveContains("limit") }) {
                throw APIReadError.quota
            }
            throw APIReadError.unavailable
        }
        if let messages = try? c.decode([String].self, forKey: .errors), !messages.isEmpty {
            throw APIReadError.unavailable
        }
        rows = try c.decode([Row].self, forKey: .response)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
