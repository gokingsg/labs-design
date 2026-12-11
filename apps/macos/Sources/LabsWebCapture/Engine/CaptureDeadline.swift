import Foundation

/// WebKit 回调（以及注入的序列化器）可能不响应 Task.cancel，不用结构化任务组等待它们退出。
@MainActor final class CaptureDeadline<Value> {
    private var continuation: CheckedContinuation<Value, Error>?
    private var worker: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    func run(for duration: Duration, failure: Error, abort: @escaping @MainActor () -> Void,
             operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(throwing: CaptureError.cancelled); return }
                self.continuation = continuation
                let deadline = ContinuousClock.now + duration
                worker = Task {
                    let result: Result<Value, Error>
                    do { result = .success(try await operation()) }
                    catch { result = .failure(error) }
                    guard self.continuation != nil else { return }
                    if ContinuousClock.now >= deadline {
                        self.finish(.failure(failure), abort: abort)
                    } else {
                        self.finish(result)
                    }
                }
                timer = Task {
                    do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                    self.finish(.failure(failure), abort: abort)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CaptureError.cancelled), abort: abort) }
        }
    }

    private func finish(_ result: Result<Value, Error>, abort: (@MainActor () -> Void)? = nil) {
        guard let continuation else { return }
        self.continuation = nil
        timer?.cancel(); timer = nil
        if let abort { worker?.cancel(); abort() }
        worker = nil
        continuation.resume(with: result)
    }
}
