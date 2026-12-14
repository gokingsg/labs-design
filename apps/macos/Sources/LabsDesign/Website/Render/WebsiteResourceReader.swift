import Foundation
import WebKit

/// 仅在主线程调用 WebKit；停止后不得再向 WKURLSchemeTask 发送回调。
@MainActor final class WebsiteResourceReader {
    private var pending: [ObjectIdentifier: Task<Void, Never>] = [:]

    func read(_ files: WebsiteLocalFiles, path: String, for request: any WKURLSchemeTask,
              completion: @escaping @MainActor (Data?) -> Void) {
        let key = ObjectIdentifier(request)
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try files.read(path)
        }
        pending[key] = Task { [weak self] in
            let bytes = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.pending[key] = nil
            completion(bytes)
        }
    }

    func stop(_ request: any WKURLSchemeTask) {
        pending.removeValue(forKey: ObjectIdentifier(request))?.cancel()
    }

    func cancelAll() {
        for task in pending.values { task.cancel() }
        pending.removeAll()
    }
}
