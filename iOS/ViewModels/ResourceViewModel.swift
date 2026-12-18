import Foundation
import Combine

// Shared async state container. UUID prevents a slow, outdated response replacing a newer selection.
@MainActor
final class ResourceViewModel<Value>: ObservableObject {
    @Published private(set) var value: Value?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    private var requestID = UUID()
    func load(clear: Bool = false, cached: (() async -> Value?)? = nil,
              retryAfter: Duration? = nil, operation: () async throws -> Value) async {
        let request = UUID()
        requestID = request
        if clear { value = nil }
        isLoading = true
        errorMessage = nil
        // Offer a retry even while a shared provider request is waiting for its quota.
        // A late success can still populate the page unless a newer request superseded it.
        let watchdog = retryAfter.map { delay in
            Task { @MainActor in
                do { try await Task.sleep(for: delay) } catch { return }
                guard requestID == request else { return }
                isLoading = false
                errorMessage = "等待数据源超时，请重试"
            }
        }
        defer {
            watchdog?.cancel()
            if requestID == request { isLoading = false }
        }
        do {
            if let cached {
                let snapshot = await cached()
                try Task.checkCancellation()
                guard requestID == request else { return }
                if let snapshot { value = snapshot }
            }
            let result = try await operation()
            try Task.checkCancellation()
            guard requestID == request else { return }
            value = result
            errorMessage = nil
        } catch is CancellationError {
            // Navigation/date change cancels silently.
        } catch {
            guard requestID == request else { return }
            errorMessage = "暂时无法加载，请重试"
        }
    }
}
