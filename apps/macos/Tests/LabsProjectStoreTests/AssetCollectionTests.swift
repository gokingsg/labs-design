import Foundation
import CryptoKit
import ImageIO
import XCTest
@testable import LabsProjectStore

final class AssetCollectionTests: A1TestCase {
    private func image(_ type: String) throws -> Data {
        let rgba = Data(repeating: 180, count: 3 * 2 * 4)
        let provider = try XCTUnwrap(CGDataProvider(data: rgba as CFData))
        let image = try XCTUnwrap(CGImage(width: 3, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 3 * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let buffer = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(buffer, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return buffer as Data
    }

    func testImagesAndOriginAndDedupe() throws {
        let temp = try sandbox()
        let assets = try AssetCollection(root: temp)
        XCTAssertEqual(try assets.records(), [])
        let png = try image("public.png")
        let source = url(temp, "原图.png")
        try png.write(to: source)
        let input = AssetDraft(payload: .file(source), mime: "image/png", suggestedName: " .参考/图 ", origin: .upload(filename: "原图.png"), mock: false)
        let first = try assets.add(input, now: now)
        XCTAssertFalse(first.alreadyExisted)
        XCTAssertNotNil(first.record.id.range(of: "^ast_[0-9a-f]{16}$", options: .regularExpression))
        XCTAssertEqual(first.record.path, "素材/参考/参考图.png")
        XCTAssertEqual(first.record.sha256, SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined())
        XCTAssertEqual(first.record.width, 3)
        XCTAssertEqual(first.record.height, 2)
        XCTAssertEqual(first.record.bytes, png.count)
        XCTAssertEqual(try Data(contentsOf: source), png)
        XCTAssertTrue(try assets.add(input).alreadyExisted)
        var jpeg = input
        jpeg.payload = .data(try image("public.jpeg"))
        jpeg.mime = "image/jpeg"
        jpeg.origin = .canvasRun(projectID: "p", workflow: "主视觉", runID: "r", nodeID: "n")
        jpeg.mock = true
        let second = try assets.add(jpeg, now: now.addingTimeInterval(10)).record
        XCTAssertEqual(second.path, "素材/选用/参考图.jpg")
        XCTAssertEqual(second.width, 3)
        XCTAssertEqual(second.height, 2)
        XCTAssertTrue(second.mock)
        XCTAssertEqual(try assets.records().map(\.id), [second.id, first.record.id])
        jpeg.payload = .data(png)
        fails(.unsupportedType, try assets.add(jpeg))
        jpeg.payload = .data(data("假图片"))
        fails(.unsupportedType, try assets.add(jpeg))
        jpeg.payload = .data(png.prefix(32))
        jpeg.mime = "image/png"
        fails(.unsupportedType, try assets.add(jpeg))
        jpeg.payload = .data(Data(count: 15_000_001))
        fails(.tooLarge, try assets.add(jpeg))
        fails(.unreadable, try assets.add(draft("")))
        let big = url(temp, "体积测试")
        try Data().write(to: big)
        let handle = try FileHandle(forWritingTo: big)
        try handle.truncate(atOffset: 200_000_001)
        try handle.close()
        let oversized = AssetDraft(payload: .file(big), mime: "application/pdf", suggestedName: "文稿", origin: .upload(filename: nil), mock: false)
        fails(.tooLarge, try assets.add(oversized))
    }

    func testTrashRestoreAndPurge() throws {
        let temp = try sandbox()
        let assets = try AssetCollection(root: temp)
        let input = draft("甲", name: "海报")
        let first = try assets.add(input, now: now).record
        let file = try assets.fileURL(for: first)
        try assets.rename(id: first.id, to: " .活动/海报 ")
        try assets.setTags(id: first.id, ["活动", "品牌"])
        let edited = try XCTUnwrap(assets.record(id: first.id))
        XCTAssertEqual(edited.name, "活动海报")
        XCTAssertEqual(edited.tags, ["活动", "品牌"])
        XCTAssertEqual(edited.path, first.path)
        try assets.trash(id: first.id, now: now)
        XCTAssertEqual(try assets.records(), [])
        let trash = try XCTUnwrap(assets.records(includeTrashed: true).first)
        XCTAssertEqual(trash.trashedAt, now)
        XCTAssertFalse(fm.fileExists(atPath: file.path))
        let trashedFile = try assets.fileURL(for: trash)
        XCTAssertEqual(try StorePath(temp).relative(trashedFile), ".labs/trash/\(first.id).html")
        try data("被占用").write(to: file)
        let revived = try assets.add(input)
        XCTAssertTrue(revived.alreadyExisted)
        XCTAssertEqual(revived.record.id, first.id)
        XCTAssertNil(revived.record.trashedAt)
        XCTAssertEqual(revived.record.path, "素材/参考/海报 2.html")
        XCTAssertEqual(try Data(contentsOf: assets.fileURL(for: revived.record)), data("甲"))
        XCTAssertEqual(try Data(contentsOf: file), data("被占用"))
        try assets.trash(id: first.id, now: now)
        try assets.restore(id: first.id)
        XCTAssertNil(try assets.record(id: first.id)?.trashedAt)
        try assets.trash(id: first.id, now: now)
        let newer = try assets.add(draft("乙"), now: now).record
        let cutoff = now.addingTimeInterval(60)
        try assets.trash(id: newer.id, now: cutoff)
        XCTAssertEqual(try assets.purgeTrash(olderThan: cutoff), [first.id])
        XCTAssertFalse(fm.fileExists(atPath: trashedFile.path))
        XCTAssertEqual(try assets.records(includeTrashed: true).map(\.id), [newer.id])
    }

    func testRelocateChecksHashAndFindsNestedFolder() throws {
        let temp = try sandbox()
        let assets = try AssetCollection(root: temp)
        let original = try assets.add(draft("abcd")).record
        let file = try assets.fileURL(for: original)
        let output = url(temp, "产出/运行/子目录")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let moved = url(output, "改名.html")
        try fm.moveItem(at: file, to: moved)
        try data("1234").write(to: url(output, "冒名.html"))
        XCTAssertEqual(try assets.relocate(), [original.id])
        XCTAssertEqual(try assets.record(id: original.id)?.path, "产出/运行/子目录/改名.html")
        let destination = url(temp, "素材/再次改名.html")
        try fm.moveItem(at: moved, to: destination)
        let readOnly = try AssetCollection(root: temp, readOnly: true)
        XCTAssertEqual(try readOnly.fileURL(for: original).path, destination.path)
        XCTAssertEqual(try readOnly.record(id: original.id)?.path, "产出/运行/子目录/改名.html")
        XCTAssertEqual(try assets.fileURL(for: original).path, destination.path)
        XCTAssertEqual(try assets.record(id: original.id)?.path, "素材/再次改名.html")
    }

    func testBadPathsAndCorruptRegistry() throws {
        let temp = try sandbox()
        let root = url(temp, "集合")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let assets = try AssetCollection(root: root)
        let item = try assets.add(draft("内容")).record
        let registry = url(root, ProjectLayout.assetsFile)
        var bad = item
        bad.path = "../x"
        try StoreIO.encode([bad], to: registry)
        fails(.outsideRoot, try assets.fileURL(for: bad))
        fails(.outsideRoot, try assets.fileURL(for: item))
        bad.path = "素材/参考/跳转.html"
        try StoreIO.encode([bad], to: registry)
        let outside = url(temp, "其他.html")
        try data("不能更改").write(to: outside)
        try fm.createSymbolicLink(at: url(root, bad.path), withDestinationURL: outside)
        fails(.outsideRoot, try assets.fileURL(for: bad))
        fails(.outsideRoot, try assets.relocate())
        XCTAssertEqual(try Data(contentsOf: outside), data("不能更改"))
        let corrupt = data("{\"不是数组\":true}")
        try corrupt.write(to: registry)
        fails(.unreadable, try AssetCollection(root: root))
        fails(.unreadable, try assets.add(draft("不能覆盖")))
        XCTAssertEqual(try Data(contentsOf: registry), corrupt)
        try fm.removeItem(at: registry)
        try fm.createSymbolicLink(at: registry, withDestinationURL: url(temp, "不存在的集合.json"))
        fails(.outsideRoot, try assets.add(draft("不能创建")))
        XCTAssertFalse(fm.fileExists(atPath: url(temp, "不存在的集合.json").path))
    }

    func testTwentyConcurrentAddsAcrossHandles() async throws {
        let temp = try sandbox()
        let assets = try AssetCollection(root: temp)
        let secondHandle = try AssetCollection(root: temp)
        let ids = try await withThrowingTaskGroup(of: String.self, returning: Set<String>.self) { group in
            for index in 0..<20 {
                let handle = index.isMultiple(of: 4) ? secondHandle : assets
                let draft = draft("文稿 \(index)", name: "相同名称")
                group.addTask { try handle.add(draft).record.id }
            }
            var ids: Set<String> = []
            for try await id in group { ids.insert(id) }
            return ids
        }
        XCTAssertEqual(ids.count, 20)
        XCTAssertEqual(try assets.records().count, 20)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: url(temp, "素材/参考").path).count, 20)
        let registry = try StoreIO.decode([AssetRecord].self, at: url(temp, ProjectLayout.assetsFile))
        XCTAssertEqual(Set(registry.map(\.id)), ids)
    }
}
