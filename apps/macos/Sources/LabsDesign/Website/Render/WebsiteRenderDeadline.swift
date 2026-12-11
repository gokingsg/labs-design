import Foundation

// 来源：LabsWebCapture/Engine/CaptureDeadline.swift；WebKit 回调不保证响应取消。
@MainActor final class WebsiteRenderDeadline<Value> {
    private var pending: CheckedContinuation<Value, Error>?
    private var worker: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    func run(for duration: Duration, abort: @escaping @MainActor () -> Void,
             operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        let timeout = WebsiteError("站点渲染超时。")
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else { return continuation.resume(throwing: CancellationError()) }
                pending = continuation
                let deadline = ContinuousClock.now + duration
                worker = Task {
                    let result: Result<Value, Error>
                    do { result = .success(try await operation()) } catch { result = .failure(error) }
                    if ContinuousClock.now >= deadline { finish(.failure(timeout), abort: abort) }
                    else { finish(result) }
                }
                timer = Task {
                    do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                    finish(.failure(timeout), abort: abort)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError()), abort: abort) }
        }
    }

    private func finish(_ result: Result<Value, Error>, abort: (@MainActor () -> Void)? = nil) {
        guard let pending else { return }
        self.pending = nil
        timer?.cancel(); timer = nil
        if let abort { worker?.cancel(); abort() }
        worker = nil
        pending.resume(with: result)
    }
}
