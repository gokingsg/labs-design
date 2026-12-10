import CoreGraphics
import Foundation
import ImageIO
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import UniformTypeIdentifiers
import XCTest

final class PC09LocalTests: XCTestCase {
  private var root: URL {
    (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
  }
  private struct Fixture: Decodable {
    let name: String
    let rgba: [UInt8]
    let colors: [PaletteColor]?
    let error: String?
  }
  func testGoldenPalette() throws {
    let fixtures = try JSONDecoder().decode(
      [Fixture].self,
      from: Data(contentsOf: root.appendingPathComponent("tests/fixtures/palette/fixtures.json")))
    XCTAssertEqual(fixtures.count, 6)
    for f in fixtures {
      if let error = f.error {
        XCTAssertThrowsError(try LocalPalette.extract(f.rgba), f.name) {
          XCTAssertEqual($0.localizedDescription, error)
        }
        continue
      }
      let actual = try LocalPalette.extract(f.rgba)
      let expected = try XCTUnwrap(f.colors)
      XCTAssertEqual(actual.count, expected.count, f.name)
      for (a, e) in zip(actual, expected) {
        XCTAssertEqual(a.hex, e.hex, f.name)
        XCTAssertEqual(a.role, e.role, f.name)
        XCTAssertEqual(a.synthetic, e.synthetic, f.name)
        XCTAssertEqual(a.weight, e.weight, accuracy: 1e-9, f.name)
      }
    }
  }
  private struct ReferenceFixture: Decodable {
    struct Input: Decodable {
      struct Image: Decodable {
        let url: String
      }
      let image: Image
      let project: String
    }
    let input: Input
    let key: String
  }

  func testReferenceKeyGoldenFixtures() throws {
    let url = root.appendingPathComponent("tests/fixtures/palette/reference-keys.json")
    let fixtures = try JSONDecoder().decode([ReferenceFixture].self, from: Data(contentsOf: url))
    XCTAssertEqual(fixtures.count, 5)
    for fixture in fixtures {
      XCTAssertEqual(
        PaletteReferenceKey.make(imageURL: fixture.input.image.url, project: fixture.input.project),
        fixture.key
      )
    }
  }

  func testPaletteValidation() throws {
    XCTAssertThrowsError(try LocalPalette.normalize([])) {
      XCTAssertEqual($0.localizedDescription, "色板必须恰好包含五种颜色。")
    }
    var colors = Array(
      repeating: PaletteColor(hex: "#aabbcc", role: "primary", weight: 0.5), count: 5)
    XCTAssertEqual(try LocalPalette.normalize(colors)[0].hex, "#AABBCC")
    colors[0].role = "other"
    XCTAssertThrowsError(try LocalPalette.normalize(colors)) {
      XCTAssertEqual($0.localizedDescription, "颜色角色必须是主色或辅助色。")
    }
    colors[0].role = "primary"
    colors[0].weight = 2
    XCTAssertThrowsError(try LocalPalette.normalize(colors)) {
      XCTAssertEqual($0.localizedDescription, "颜色占比无效。")
    }
    colors[0].weight = 0
    colors[0].hex = "#xyz"
    XCTAssertThrowsError(try LocalPalette.normalize(colors)) {
      XCTAssertEqual($0.localizedDescription, "颜色必须是 #RRGGBB 格式。")
    }
  }
  func testCatalogsAndRoundtrip() throws {
    let i = try RunnerCatalogs.illustrations()
    let s = try RunnerCatalogs.styles()
    XCTAssertEqual(i.characters.count, 16)
    XCTAssertEqual(i.assets.count, 121)
    XCTAssertEqual(s.assets.count, 271)
    XCTAssertEqual(
      try JSONValue.parse(Data(contentsOf: RunnerResources.url("illustrations/manifest.json"))),
      try JSONValue.parse(JSONEncoder().encode(i)))
    XCTAssertEqual(
      try JSONValue.parse(Data(contentsOf: RunnerResources.url("styles/manifest.json"))),
      try JSONValue.parse(JSONEncoder().encode(s)))
    let a = try XCTUnwrap(s.assets.first)
    XCTAssertTrue(s.filter(category: a["category"], search: a["name"].uppercased()).contains(a))
    let pose = try XCTUnwrap(i.assets.first)
    XCTAssertTrue(
      i.filter(
        characterId: pose["characterId"], kind: pose["kind"], action: pose["action"],
        view: pose["view"]
      ).contains(pose))
    XCTAssertThrowsError(try RunnerResources.url("../manifest.json"))
  }
  private func makePNG(bytes: [UInt8] = [100, 50, 25, 128, 20, 200, 60, 255]) throws -> Data {
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let image = CGImage(
      width: 2, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(
        rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let data = NSMutableData()
    let dst = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(dst))
    return data as Data
  }
  func testPNGUnpremultiply() throws {
    let p = try LocalImages.decode(makePNG())
    XCTAssertEqual(p.width, 2)
    XCTAssertEqual(p.height, 1)
    XCTAssertEqual(p.rgba[3], 128)
    XCTAssertEqual(Int(p.rgba[0]), 100, accuracy: 1)
    XCTAssertEqual(Int(p.rgba[1]), 50, accuracy: 1)
    XCTAssertEqual(Int(p.rgba[2]), 25, accuracy: 1)
    XCTAssertEqual(Array(p.rgba[4..<8]), [20, 200, 60, 255])
  }
  func testSVGAndJPEG() throws {
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="60" height="20" viewBox="0 0 60 20">
      <rect width="20" height="20" fill="#ff0000"/>
      <circle cx="30" cy="10" r="9" fill="#00ff00"/>
      <path d="M40 0 H60 V20 H40 Z" fill="#0000ff"/>
      </svg>
      """
    let p = try LocalImages.decode(LocalImages.svgToPNG(Data(svg.utf8)))
    XCTAssertEqual(p.width, 60)
    XCTAssertEqual(p.height, 20)
    for (x, color) in [(10, [255, 0, 0, 255]), (30, [0, 255, 0, 255]), (50, [0, 0, 255, 255])] {
      let offset = (10 * 60 + x) * 4
      XCTAssertEqual(Array(p.rgba[offset..<offset + 4]).map(Int.init), color)
    }
    let original = Data("无效图片".utf8)
    XCTAssertEqual(LocalImages.jpegOrOriginal(original), original)
    let jpeg = LocalImages.jpegOrOriginal(try makePNG())
    XCTAssertNotEqual(jpeg, try makePNG())
    XCTAssertEqual(try LocalImages.decode(jpeg).width, 2)
    let raw = Data(repeating: 255, count: 1700 * 2 * 4)
    let provider = CGDataProvider(data: raw as CFData)!
    let large = CGImage(
      width: 1700, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1700 * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(
        rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    let buffer = NSMutableData()
    let destination = CGImageDestinationCreateWithData(
      buffer, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, large, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    let reduced = try LocalImages.decode(LocalImages.jpegOrOriginal(buffer as Data))
    XCTAssertEqual(reduced.width, 1600)
    XCTAssertLessThanOrEqual(max(reduced.width, reduced.height), 1600)
  }
  func testPaletteNodeReadsBundledImage() async throws {
    let library = try RunnerCatalogs.illustrations()
    let path = try RunnerResources.url("illustrations/" + XCTUnwrap(library.assets.first)["path"])
      .path
    let input = PortInput(
      value: ["kind": "local", "path": .string(path)], sourceNode: "img", sourcePort: "image",
      mock: true)
    let node = GraphNode(id: "palette", position: .zero, data: NodeData(defId: "design.palette"))
    let context = RunContext(
      projectId: "p", historyDirectory: root, alpha: MockAlphaTransport(fixtures: [:]))
    let out = try await LocalNodeExecutor().run(
      node: node, inputs: ["image": [input]], context: context)
    XCTAssertEqual(out.status, .done)
    XCTAssertFalse(out.mock)
    XCTAssertEqual(out.resultType, .palette)
    let resultObject = try XCTUnwrap(out.result?.objectValue)
    XCTAssertEqual(
      Set(resultObject.keys), Set(["colors", "signature", "projectId", "method", "real", "module", "at"]))
    XCTAssertEqual(out.result?["colors"]?.arrayValue?.count, 5)
    XCTAssertEqual(
      out.result?["signature"], .string(PaletteReferenceKey.make(imageURL: path, project: "p")))
    XCTAssertEqual(out.result?["projectId"], "p")
    XCTAssertEqual(out.result?["method"], "local")
    XCTAssertEqual(out.result?["real"], true)
    XCTAssertEqual(out.result?["module"], "design.palette")
    let timestamp = try XCTUnwrap(out.result?["at"]?.stringValue)
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    XCTAssertNotNil(formatter.date(from: timestamp))
    // 参考 Weavy：色板以纯色堆叠图和色号文字两个端口输出（2026-12-10）。
    let colors = try XCTUnwrap(out.result?["colors"]?.arrayValue)
    let text = try XCTUnwrap(out.ports["text"]?.stringValue)
    XCTAssertEqual(text.components(separatedBy: "\n").count, 5)
    for (line, color) in zip(text.components(separatedBy: "\n"), colors) {
      let hex = try XCTUnwrap(color["hex"]?.stringValue), role = try XCTUnwrap(color["role"]?.stringValue)
      XCTAssertTrue(line.hasPrefix("\(hex) \(role) ") && line.hasSuffix("%"), line)
    }
    let image = try XCTUnwrap(out.ports["image"]?.stringValue)
    XCTAssertTrue(image.hasPrefix("data:image/png;base64,"))
    let png = try XCTUnwrap(Data(base64Encoded: String(image.dropFirst("data:image/png;base64,".count))))
    // 直接读 PNG 的首行像素（LocalImages.decode 为取色翻转了行序，不能用来判断上下）。
    let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
    let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    XCTAssertEqual(cg.width, 1000)
    XCTAssertEqual(cg.height, 1000)
    var top = [UInt8](repeating: 0, count: 4)
    let ctx = try XCTUnwrap(CGContext(
      data: &top, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // 1×1 上下文画整图的最上 1 像素行：图向下平移到只露出首行。
    ctx.draw(cg, in: CGRect(x: 0, y: -999, width: 1000, height: 1000))
    let first = try XCTUnwrap(colors.first?["hex"]?.stringValue)
    XCTAssertEqual(String(format: "#%02X%02X%02X", top[0], top[1], top[2]), first.uppercased(), "第一种颜色在最上面")
    XCTAssertEqual(out.notes, "本地五色提取；角色为建议，可手动调整。")
    let pixels = try LocalImages.decode(
      Data(contentsOf: URL(fileURLWithPath: path)), maxDimension: 256)
    XCTAssertLessThanOrEqual(max(pixels.width, pixels.height), 256)
  }
  func testPaletteImageSourcesAndFailures() async throws {
    let context = RunContext(
      projectId: "项目甲", historyDirectory: root, alpha: MockAlphaTransport(fixtures: [:]))
    let executor = LocalNodeExecutor()
    let palette = GraphNode(id: "palette", position: .zero, data: NodeData(defId: "design.palette"))
    func run(_ value: JSONValue) async throws -> NodeOutput {
      let input = PortInput(value: value, sourceNode: "input", sourcePort: "image", mock: false)
      return try await executor.run(node: palette, inputs: ["image": [input]], context: context)
    }
    let png = try makePNG()
    let jpeg = LocalImages.jpegOrOriginal(png)
    let webp = try XCTUnwrap(
      Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA"))
    for (mime, data) in [("png", png), ("jpeg", jpeg), ("webp", webp)] {
      let url = "data:image/\(mime);base64," + data.base64EncodedString()
      let output = try await run(.string(url))
      XCTAssertEqual(output.status, .done)
      XCTAssertEqual(
        output.result?["signature"],
        .string(PaletteReferenceKey.make(imageURL: url, project: "项目甲")))
      XCTAssertEqual(output.result?["colors"]?.arrayValue?.count, 5)
    }
    let legacyURL = "data:image/png;base64," + png.base64EncodedString()
    let legacy = GraphNode(
      id: "legacy", position: .zero,
      data: NodeData(defId: "io.image", params: ["value": .string(legacyURL)]))
    let legacyOutput = try await executor.run(node: legacy, inputs: [:], context: context)
    XCTAssertEqual(legacyOutput.result, .string(legacyURL))
    let legacyPalette = try await run(try XCTUnwrap(legacyOutput.result))
    XCTAssertEqual(legacyPalette.status, .done)
    let missing: JSONValue = ["kind": "local", "path": "/不存在/图片.png"]
    let invalid = try await run(missing)
    XCTAssertEqual(invalid.status, .error)
    XCTAssertEqual(
      invalid.notes, "无法读取图片像素（跨域限制或图片格式不支持），请下载 PNG/JPEG/WebP 后上传。")
    let malformed = try await run("data:image/png;base64,不是有效内容")
    XCTAssertEqual(malformed.notes, invalid.notes)
    let svg = try await run("data:image/svg+xml;base64,PHN2Zy8+")
    XCTAssertEqual(svg.notes, "请使用 PNG、JPEG 或 WebP 原图取色，不支持 SVG。")
    let svgFile = try await run(["kind": "local", "path": "/不存在/图片.SVG"])
    XCTAssertEqual(svgFile.notes, svg.notes)
    let transparentPNG = try makePNG(bytes: Array(repeating: 0, count: 8))
    let transparent = try await run(
      .string("data:image/png;base64," + transparentPNG.base64EncodedString()))
    XCTAssertEqual(transparent.notes, "图片没有可提取的可见颜色（可能完全透明）。")
    let disguisedSVG = "data:image/png;base64," + Data("<svg/>".utf8).base64EncodedString()
    let disguised = try await run(.string(disguisedSVG))
    XCTAssertEqual(disguised.notes, svg.notes)
    let remote = try await run(["kind": "file", "fileId": "abc", "workflowId": "", "historyId": "", "file": ""])
    XCTAssertEqual(remote.notes, LocalNodeExecutor.loginError, "没登录时提示去登录，不再说「调度器」")
    let web = try await run("https://example.invalid/image.png")
    XCTAssertEqual(web.notes, LocalNodeExecutor.webError)
  }

  /// 用户反馈（2026-12-10）：色板连 M1 候选图时报「需由调度器先下载到本地」。
  /// 现在 Alpha 生成的图先用已登录账号下载，再在本机取色；下载不到时说清楚原因。
  func testPaletteDownloadsAlphaGeneratedImage() async throws {
    let png = try makePNG()
    let transport = MockAlphaTransport(fixtures: [
      "wf-gen": ["files": .object(["file-1": .object(["base64": .string(png.base64EncodedString()), "mime": "image/png"])])]
    ])
    let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "项目甲"): ("wf-gen", .token("fixture"))])
    let context = RunContext(projectId: "项目甲", historyDirectory: root, alpha: transport, credentials: credentials)
    let palette = GraphNode(id: "palette", position: .zero, data: NodeData(defId: "design.palette"))
    func run(_ fileId: String) async throws -> NodeOutput {
      let ref: JSONValue = ["kind": "file", "fileId": .string(fileId), "workflowId": "wf-gen", "historyId": "", "file": ""]
      let input = PortInput(value: .array([ref]), sourceNode: "m1", sourcePort: "candidates", mock: false)
      return try await LocalNodeExecutor().run(node: palette, inputs: ["image": [input]], context: context)
    }
    let output = try await run("file-1")
    XCTAssertEqual(output.status, .done, output.notes ?? "")
    XCTAssertEqual(output.result?["colors"]?.arrayValue?.count, 5)
    let gone = try await run("file-gone")
    XCTAssertEqual(gone.status, .error)
    XCTAssertEqual(gone.notes, LocalNodeExecutor.downloadError)
  }

  func testLocalNodes() async throws {
    let context = RunContext(
      projectId: "p", historyDirectory: root, alpha: MockAlphaTransport(fixtures: [:]))
    let ex = LocalNodeExecutor()
    func node(_ id: String, _ params: [String: JSONValue] = [:]) -> GraphNode {
      GraphNode(id: id, position: .zero, data: NodeData(defId: id, params: params))
    }
    let brief = try await ex.run(
      node: node("io.brief", ["value": "内容", "text": "错误键"]), inputs: [:], context: context)
    XCTAssertEqual(brief.result, "内容")
    XCTAssertEqual(brief.ports["text"], "内容")
    XCTAssertEqual(brief.resultType, .text)
    XCTAssertFalse(brief.mock)
    let missing = try await ex.run(
      node: node("io.brief", ["text": "内容"]), inputs: [:], context: context)
    XCTAssertEqual(missing.notes, "输入节点未填写内容。")
    let image = try await ex.run(
      node: node("io.image", ["images": ["/tmp/a.png", "/tmp/b.png"]]), inputs: [:],
      context: context)
    XCTAssertEqual(
      image.result,
      [["kind": "local", "path": "/tmp/a.png"], ["kind": "local", "path": "/tmp/b.png"]])
    let oldImage = try await ex.run(
      node: node("io.image", ["value": "file:///tmp/legacy.png", "images": []]), inputs: [:],
      context: context)
    XCTAssertEqual(oldImage.result, ["kind": "local", "path": "/tmp/legacy.png"])
    let absentImage = try await ex.run(node: node("io.image"), inputs: [:], context: context)
    XCTAssertEqual(absentImage.notes, "输入节点未填写内容。")
    let up = PortInput(value: "上游", sourceNode: "n1", sourcePort: "image", mock: true)
    let inherited = try await ex.run(
      node: node("io.image"), inputs: ["image": [up]], context: context)
    XCTAssertEqual(inherited.result, "上游")
    XCTAssertFalse(inherited.mock)
    let result = try await ex.run(
      node: node("io.output"), inputs: ["result": [up]], context: context)
    XCTAssertEqual(result.notes, "最终结果(来源:n1)。")
    XCTAssertTrue(result.ports.isEmpty)
    XCTAssertEqual(result.resultType, .any)
    XCTAssertFalse(result.mock)
    let none = try await ex.run(node: node("io.output"), inputs: [:], context: context)
    XCTAssertEqual(none.notes, "输出节点没有连入任何结果。")
  }
}
