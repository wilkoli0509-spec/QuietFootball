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
              operation: () async throws -> Value) async {
        let request = UUID()
        requestID = request
        if clear { value = nil }
        isLoading = true
        errorMessage = nil
        defer { if requestID == request { isLoading = false } }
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
        } catch is CancellationError {
            // Navigation/date change cancels silently.
        } catch {
            guard requestID == request else { return }
            errorMessage = "暂时无法加载，请重试"
        }
    }
}
