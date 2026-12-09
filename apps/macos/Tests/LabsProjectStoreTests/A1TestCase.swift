import Foundation
import XCTest
@testable import LabsProjectStore

class A1TestCase: XCTestCase {
    let fm = FileManager.default
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func sandbox() throws -> URL {
        let macos = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let root = macos.appendingPathComponent(".build/a1-tmp/\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    func url(_ root: URL, _ path: String) -> URL { root.appendingPathComponent(path) }
    func data(_ text: String) -> Data { Data(text.utf8) }
    func draft(_ text: String, name: String = "样稿", origin: AssetOrigin = .upload(filename: nil), mock: Bool = false) -> AssetDraft {
        AssetDraft(payload: .data(data(text)), mime: "text/html", suggestedName: name, origin: origin, mock: mock)
    }

    func fails<T>(_ code: ProjectStoreError.Code, _ expression: @autoclosure () throws -> T,
                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            XCTAssertEqual((error as? ProjectStoreError)?.code, code, String(describing: error), file: file, line: line)
        }
    }
}
