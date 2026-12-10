import XCTest
import LabsCalendarCore

final class K1FileCalendarRepositoryTests: XCTestCase {
    private let owner = "林岚"

    func testRepositoryRulesAndReopen() throws {
        let root = try testRoot()
        let file = FileCalendarRepository(root: root)
        for repo in [InMemoryCalendarRepository() as any CalendarRepository, file] {
            XCTAssertEqual(try repo.load(), [])
            let a = try repo.save(draft("  A  "), owner: owner)
            let b = try repo.save(draft("B"), owner: owner)
            XCTAssertFalse(a.id.isEmpty)
            XCTAssertEqual(a.title, "A")
            XCTAssertEqual(a.owner, owner)
            XCTAssertEqual(a.order, 1)
            XCTAssertEqual(b.order, 2)
            XCTAssertNotNil(a.updatedAt)
            assertError(.notOwner, try repo.save(a, owner: "别人"))
            assertError(.notOwner, try repo.reorder(id: a.id, order: 3, owner: "别人"))
            assertError(.notOwner, try repo.delete(id: a.id, owner: "别人"))

            var update = a
            update.order = nil
            let current = try repo.save(update, owner: owner)
            XCTAssertEqual(current.order, a.order)
            XCTAssertNotEqual(current.updatedAt, a.updatedAt)
            assertError(.conflict, try repo.save(a, owner: owner))
            let moved = try repo.reorder(id: b.id, order: 0.5, owner: owner)
            XCTAssertNotEqual(moved.updatedAt, b.updatedAt)
            assertError(.conflict, try repo.save(b, owner: owner))
            XCTAssertEqual(try repo.load(), [moved, current])
            if repo === file {
                XCTAssertEqual(try FileCalendarRepository(root: root).load(), [moved, current])
            }
            try repo.delete(id: a.id, owner: owner)
            XCTAssertEqual(try repo.load(), [moved])
            assertError(.notFound, try repo.save(current, owner: owner))
            assertError(.notFound, try repo.reorder(id: a.id, order: 1, owner: owner))
            assertError(.notFound, try repo.delete(id: a.id, owner: owner))
            try repo.delete(id: b.id, owner: owner)
            XCTAssertEqual(try repo.load(), [])
        }
    }

    func testTwoInstancesSeeWritesAndRejectStaleVersion() throws {
        let root = try testRoot()
        let a = FileCalendarRepository(root: root)
        let b = FileCalendarRepository(root: root)
        let stale = try a.save(draft("原排期"), owner: owner)
        XCTAssertEqual(try b.load(), [stale])
        let changed = expectation(description: "另一个仓库收到通知，并可在回调中读取")
        let token = b.observe {
            if (try? b.load().first?.title) == "新排期" { changed.fulfill() }
        }
        defer { token.invalidate() }
        var edited = stale
        edited.title = "新排期"
        let updated = try a.save(edited, owner: owner)
        XCTAssertEqual(try b.load(), [updated])
        assertError(.conflict, try b.save(stale, owner: owner))
        wait(for: [changed], timeout: 2)
    }

    func testObservationDebouncesOwnWritesAndStopsOnCancellationOrRelease() throws {
        let root = try testRoot()
        let repo = FileCalendarRepository(root: root)
        XCTAssertEqual(try repo.load(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: eventsFile(root).deletingLastPathComponent().path))
        let changed = expectation(description: "连续写入合并为一次回调")
        changed.assertForOverFulfill = true
        let token = repo.observe { changed.fulfill() }
        defer { token.invalidate() }
        XCTAssertFalse(FileManager.default.fileExists(atPath: eventsFile(root).path))
        let item = try repo.save(draft("A"), owner: owner)
        _ = try repo.save(draft("B"), owner: owner)
        _ = try repo.reorder(id: item.id, order: 10, owner: owner)
        wait(for: [changed], timeout: 2)
        let unrelated = expectation(description: "非排期的目录事件不通知")
        unrelated.isInverted = true
        let unrelatedToken = repo.observe { unrelated.fulfill() }
        let cache = eventsFile(root).deletingLastPathComponent().appendingPathComponent("google-cache.json")
        try Data().write(to: cache)
        wait(for: [unrelated], timeout: 0.25)
        unrelatedToken.invalidate()
        token.invalidate()

        let unexpected = expectation(description: "取消和释放后均不回调")
        unexpected.isInverted = true
        let invalidated = repo.observe { unexpected.fulfill() }
        var released: CalendarObservation? = repo.observe { unexpected.fulfill() }
        XCTAssertNotNil(released)
        _ = try repo.save(draft("C"), owner: owner)
        invalidated.invalidate()
        released = nil
        try repo.delete(id: item.id, owner: owner)
        wait(for: [unexpected], timeout: 0.35)
    }

    func testObservationDetectsReplacementFromAnotherProcess() throws {
        let root = try testRoot()
        let repo = FileCalendarRepository(root: root)
        let changed = expectation(description: "子进程替换文件后收到通知")
        let token = repo.observe { changed.fulfill() }
        defer { token.invalidate() }
        let staged = root.appendingPathComponent("staged.json")
        try writeFile([draft("外部更新", id: "c-external")], to: staged)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/mv")
        process.arguments = [staged.path, eventsFile(root).path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        wait(for: [changed], timeout: 2)
        XCTAssertEqual(try repo.load().map(\.title), ["外部更新"])
    }

    func testConcurrentWritersAcrossTwoInstances() throws {
        let root = try testRoot()
        let repos = [FileCalendarRepository(root: root), FileCalendarRepository(root: root)]
        let item = draft("同时保存")
        let owner = self.owner
        DispatchQueue.concurrentPerform(iterations: 200) { index in
            do { _ = try repos[index % repos.count].save(item, owner: owner) }
            catch { XCTFail("并发写入失败：\(error)") }
        }
        let events = try FileCalendarRepository(root: root).load()
        XCTAssertEqual(events.count, 200)
        XCTAssertEqual(Set(events.map(\.id)).count, 200)
        XCTAssertEqual(events.compactMap(\.order), (1...200).map(Double.init))
        let disk = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: eventsFile(root)))
        XCTAssertEqual(disk.events, events)
    }

    func testCorruptOrUnknownVersionIsPreservedUntilRestored() throws {
        let root = try testRoot()
        let repo = FileCalendarRepository(root: root)
        let item = try repo.save(draft("A"), owner: owner)
        let file = eventsFile(root)
        let original = try Data(contentsOf: file)
        let readError = CalendarStoreError.io("日历文件无法读取，已保留原文件。")
        for contents in ["{坏文件", #"{"version":2,"events":[],"importedLegacy":[]}"#] {
            let damaged = Data(contents.utf8)
            try damaged.write(to: file, options: .atomic)
            assertError(readError, try repo.load())
            assertError(readError, try repo.save(draft("B"), owner: owner))
            assertError(readError, try repo.reorder(id: item.id, order: 0, owner: owner))
            assertError(readError, try repo.delete(id: item.id, owner: owner))
            assertError(readError, try repo.importLegacy(from: []))
            XCTAssertEqual(try Data(contentsOf: file), damaged)
        }
        try original.write(to: file, options: .atomic)
        XCTAssertEqual(try repo.load(), [item])
        try repo.delete(id: item.id, owner: owner)
    }

    func testSymlinksAreRejectedIncludingDanglingLinks() throws {
        let fm = FileManager.default
        let root = try testRoot()
        let repo = FileCalendarRepository(root: root)
        let target = root.appendingPathComponent("outside", isDirectory: true)
        let file = eventsFile(root)
        let dir = file.deletingLastPathComponent()
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let outside = target.appendingPathComponent("events.json")
        try writeFile([], to: outside)
        let untouched = try Data(contentsOf: outside)
        try fm.createSymbolicLink(at: dir, withDestinationURL: target)
        assertIO(try repo.load())
        assertIO(try repo.save(draft("A"), owner: owner))
        try fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        for location in [outside, target.appendingPathComponent("nonexistent")] {
            try fm.createSymbolicLink(at: file, withDestinationURL: location)
            assertIO(try repo.load())
            assertIO(try repo.save(draft("A"), owner: owner))
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: file.path), location.path)
            try fm.removeItem(at: file)
        }
        let lock = dir.appendingPathComponent(".lock")
        try fm.removeItem(at: lock)
        try fm.createSymbolicLink(at: lock, withDestinationURL: outside)
        assertIO(try repo.save(draft("A"), owner: owner))
        XCTAssertEqual(try Data(contentsOf: outside), untouched)
    }

    func testLegacyImportIsReadOnlyAndIdempotentAcrossRestarts() throws {
        let root = try testRoot()
        let repo = FileCalendarRepository(root: root)
        let a = root.appendingPathComponent("browser/workspace.json")
        let b = root.appendingPathComponent("workspace.json")
        let missing = root.appendingPathComponent("missing/workspace.json")
        XCTAssertEqual(try repo.importLegacy(from: [missing]).sources, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: eventsFile(root).deletingLastPathComponent().path))
        try FileManager.default.createDirectory(at: a.deletingLastPathComponent(), withIntermediateDirectories: true)
        var original = draft("  原会议  ", id: "old-a")
        original.owner = "周宁"
        original.participants = ["林岚", "周宁", "林岚"]
        original.updatedAt = "2026-12-01T12:00:00.123Z"
        let first = try JSONEncoder().encode([original, draft("   ", id: "invalid")])
        let second = try JSONEncoder().encode([draft("重复", id: "old-a"), draft("排期 B", id: "old-b")])
        try Data("{\"events\":\(String(decoding: first, as: UTF8.self))}".utf8).write(to: a)
        try Data("{\"events\":\(String(decoding: second, as: UTF8.self))}".utf8).write(to: b)
        let originalA = try Data(contentsOf: a), originalB = try Data(contentsOf: b)
        let report = try repo.importLegacy(from: [a, missing, b, a])
        XCTAssertEqual([report.imported, report.skipped, report.sources], [2, 2, 2])
        let reopened = FileCalendarRepository(root: root)
        let imported = try reopened.load()
        XCTAssertEqual(imported.map(\.id), ["old-a", "old-b"])
        XCTAssertEqual(imported.map(\.title), ["原会议", "排期 B"])
        XCTAssertEqual(imported.map(\.order), [1, 2])
        XCTAssertEqual(imported.first?.owner, "周宁")
        XCTAssertEqual(imported.first?.participants, ["林岚"])
        XCTAssertEqual(imported.first?.updatedAt, original.updatedAt)
        let disk = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: eventsFile(root)))
        XCTAssertEqual(disk.importedLegacy, [a.path, b.path])
        let retry = try reopened.importLegacy(from: [a, b, missing])
        XCTAssertEqual([retry.imported, retry.skipped, retry.sources], [0, 0, 0])
        XCTAssertEqual(try Data(contentsOf: a), originalA)
        XCTAssertEqual(try Data(contentsOf: b), originalB)
    }

    func testBadLegacySourceDoesNotCommitAndUndecodableRowsAreSkippedOnRetry() throws {
        let root = try testRoot()
        let repo = FileCalendarRepository(root: root)
        let good = root.appendingPathComponent("first.json")
        let bad = root.appendingPathComponent("second.json")
        try writeFile([draft("原始顺序", id: "old-a")], to: good)
        try Data(#"{"events":false}"#.utf8).write(to: bad)
        assertIO(try repo.importLegacy(from: [good, bad]))
        XCTAssertEqual(try repo.load(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: eventsFile(root).path))

        let validRow = String(decoding: try JSONEncoder().encode(draft("可读条目", id: "old-b")), as: UTF8.self)
        let repaired = Data("{\"events\":[false,null,\(validRow)]}".utf8)
        try repaired.write(to: bad)
        let report = try repo.importLegacy(from: [good, bad])
        XCTAssertEqual([report.imported, report.skipped, report.sources], [2, 2, 2])
        XCTAssertEqual(try repo.load().map(\.id), ["old-a", "old-b"])
        XCTAssertEqual(try Data(contentsOf: bad), repaired)
    }

    func testSavePerformanceWithTwoThousandEvents() throws {
        let root = try testRoot()
        let file = eventsFile(root)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let items = (0..<2000).map { draft("排期 \($0)", id: "c-\($0)") }
        try writeFile(items, to: file)
        let repo = FileCalendarRepository(root: root)
        var edited = items[1500]
        edited.title = "更新排期"
        let start = DispatchTime.now().uptimeNanoseconds
        let result = try repo.save(edited, owner: owner)
        let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        print(String(format: "K1：2000 条排期的 Debug 保存耗时 %.2f ms", milliseconds))
        // 单次读盘、解码、写入都计入；阈值给 Debug 与 CI 文件系统波动留余量。
        XCTAssertLessThan(milliseconds, 100)
        let events = try repo.load()
        XCTAssertEqual(events.count, 2000)
        XCTAssertEqual(events[1500], result)
    }

    private struct Payload: Codable {
        var version = 1
        let events: [CalendarItem]
        var importedLegacy: [String]? = nil
    }

    private func writeFile(_ events: [CalendarItem], to file: URL) throws {
        try JSONEncoder().encode(Payload(events: events)).write(to: file)
    }

    private func testRoot() throws -> URL {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let root = package.appendingPathComponent(".build/k1-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func eventsFile(_ root: URL) -> URL { root.appendingPathComponent("calendar/events.json") }

    private func draft(_ title: String, id: String = "") -> CalendarItem {
        CalendarItem(id: id, title: title, url: "https://example.com/design", description: "设计排期",
                     start: "2026-12-07", end: "2026-12-08", color: "#cce3da", owner: owner)
    }

    private func assertError<T>(_ expected: CalendarStoreError, _ body: @autoclosure () throws -> T,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) {
            XCTAssertEqual($0 as? CalendarStoreError, expected, file: file, line: line)
        }
    }

    private func assertIO<T>(_ body: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) {
            guard case .io = $0 as? CalendarStoreError else { return XCTFail("应为文件错误：\($0)", file: file, line: line) }
        }
    }
}
