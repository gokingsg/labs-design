import CryptoKit
import Foundation
import LabsGraphCore
import LabsGraphRunner
import XCTest

final class PresentationPureTests: XCTestCase {
  private var root: URL {
    (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
  }

  func testSourceGoldenPureFunctions() throws {
    let url = root.appendingPathComponent("tests/fixtures/alpha/presentation/golden/pure.json")
    let golden = try JSONValue.parse(Data(contentsOf: url))
    XCTAssertEqual(.object(try PresentationResources.skeletons()), golden["skeletons"])
    let layouts = try PresentationResources.layouts()
    XCTAssertEqual(layouts.count, 52)
    XCTAssertEqual(.array(layouts.map { .object(["id": $0["id"] ?? .null, "example": $0["example"] ?? .null]) }), golden["layouts"])
    for example in try XCTUnwrap(golden["specs"]?.arrayValue) {
      XCTAssertEqual(PresentationPure.specFromFields(try XCTUnwrap(example["input"]?.objectValue)), example["output"])
    }
    for example in try XCTUnwrap(golden["pages"]?.arrayValue) {
      let input = try XCTUnwrap(example["input"]?.objectValue)
      let assets = try XCTUnwrap(input["assets"]?.objectValue)
      // 这些样例每页最多使用一个素材，不依赖字典枚举顺序。
      let entries = assets.keys.sorted().map { ($0, assets[$0]?.stringValue ?? "") }
      let css = try XCTUnwrap(input["themeCss"]?.stringValue)
      let html = try XCTUnwrap(input["html"]?.stringValue)
      let pageId = try XCTUnwrap(input["pageId"]?.stringValue)
      XCTAssertEqual(PresentationPure.pageAssetKeys(themeCss: css, html: html, pageId: pageId, keys: entries.map(\.0)), example["keys"]?.arrayValue?.compactMap(\.stringValue))
      XCTAssertEqual(PresentationPure.pageDocument(themeCss: css, html: html, title: try XCTUnwrap(input["title"]?.stringValue), assets: entries, pageId: pageId), example["output"]?.stringValue)
    }
    let selection = try XCTUnwrap(golden["selection"])
    let library = try XCTUnwrap(selection["library"]?.arrayValue?.compactMap(\.stringValue))
    let random = try XCTUnwrap(selection["random"]?.arrayValue?.compactMap(\.doubleValue))
    var index = 0
    let picked = PresentationPure.pickStyles(library) { defer { index += 1 }; return random[index] }
    XCTAssertEqual(picked, selection["output"]?.arrayValue?.compactMap(\.stringValue))
  }

  func testSourceGoldenValidation() throws {
    let url = root.appendingPathComponent("tests/fixtures/alpha/presentation/golden/pure.json")
    let golden = try JSONValue.parse(Data(contentsOf: url))
    for (name, validate) in [("style", PresentationPure.validateSlideStyle), ("deck", PresentationPure.validateDeck)] {
      for example in try XCTUnwrap(golden[name]?.arrayValue) {
        let input = try XCTUnwrap(example["input"]?.objectValue)
        if let error = example["error"]?.stringValue {
          XCTAssertThrowsError(try validate(input)) { XCTAssertEqual($0.localizedDescription, error) }
        } else {
          XCTAssertEqual(try validate(input), example["output"], "输入：\(input)")
        }
      }
    }
  }

  func testLargeAssetMatchesSourceGolden() throws {
    let url = root.appendingPathComponent("tests/fixtures/alpha/presentation/golden/pure.json")
    let golden = try JSONValue.parse(Data(contentsOf: url))
    for example in try XCTUnwrap(golden["large"]?.arrayValue) {
      let count = try XCTUnwrap(example["count"]?.doubleValue).rounded()
      let image = "data:image/png;base64," + String(repeating: "A", count: Int(count))
      let html = PresentationPure.pageDocument(themeCss: ".slide{background:var(--asset-hero)}", html: "<div class=\"slide\"></div>", title: "大图", assets: [("hero", image)], pageId: "cover")
      let hash = SHA256.hash(data: Data(html.utf8)).map { String(format: "%02x", $0) }.joined()
      XCTAssertEqual(hash, example["sha256"]?.stringValue)
      XCTAssertEqual(html.utf16.count, Int(try XCTUnwrap(example["length"]?.doubleValue)))
      XCTAssertEqual(html.contains(":root{"), example["hasVariable"]?.boolValue)
    }
  }

  func testLargeAssetUsesDirectReplacement() {
    let image = "data:image/png;base64," + String(repeating: "A", count: 1_900_000)
    let html = PresentationPure.pageDocument(themeCss: ".slide{background:var(--asset-hero)}", html: "<div class=\"slide\"></div>", title: "大图", assets: [("hero", image)], pageId: "cover")
    XCTAssertTrue(html.contains("background:url(\"" + image + "\")"))
    XCTAssertFalse(html.contains(":root{"))
  }
}
