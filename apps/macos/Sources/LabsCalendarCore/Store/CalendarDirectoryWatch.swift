import Foundation

final class CalendarDirectoryWatch: @unchecked Sendable {
    private struct FileVersion: Equatable {
        let inode: UInt64
        let size: Int64
        let modified: Int
        let modifiedNanos: Int
        let changed: Int
        let changedNanos: Int

        init?(directory: Int32) {
            var info = stat()
            guard fstatat(directory, CalendarDisk.fileName, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
            inode = info.st_ino
            size = info.st_size
            modified = info.st_mtimespec.tv_sec
            modifiedNanos = info.st_mtimespec.tv_nsec
            changed = info.st_ctimespec.tv_sec
            changedNanos = info.st_ctimespec.tv_nsec
        }
    }

    private let source: DispatchSourceFileSystemObject
    private let timer: DispatchSourceTimer
    private let handlerLock = NSLock()
    private var handler: (@Sendable () -> Void)?
    // 只在监视队列中读写。
    private var version: FileVersion?

    /// 接管目录描述符；取消后由 Dispatch 在事件处理完成时关闭。
    init(directory: Int32, handler: @escaping @Sendable () -> Void) {
        let queue = DispatchQueue(label: "LabsCalendarCore.directoryWatch")
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: directory, eventMask: .write, queue: queue)
        timer = DispatchSource.makeTimerSource(queue: queue)
        version = FileVersion(directory: directory)
        self.handler = handler
        // 注册后再检查一次，补上取初始快照与开始监听之间的写入。
        source.setRegistrationHandler { [weak self] in self?.check(directory: directory) }
        source.setEventHandler { [weak self] in self?.check(directory: directory) }
        source.setCancelHandler { _ = close(directory) }
        timer.setEventHandler { [weak self] in self?.deliver() }
        timer.activate()
        source.activate()
    }

    func cancel() {
        handlerLock.withLock { handler = nil }
        source.cancel()
        timer.cancel()
    }

    private func check(directory: Int32) {
        let current = FileVersion(directory: directory)
        // .lock、临时文件和其它日历缓存的目录事件不算排期变更。
        guard current != version else { return }
        version = current
        timer.schedule(deadline: .now() + .milliseconds(100))
    }

    private func deliver() {
        // 不持锁调用，允许回调重新读写仓库或取消监听。
        let callback = handlerLock.withLock { handler }
        callback?()
    }
}
