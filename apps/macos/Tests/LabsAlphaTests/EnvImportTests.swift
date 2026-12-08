import XCTest
import LabsAlpha

// 授权配置导入：解析规则照搬 shared/alpha-access.js 的 parseAlphaAccess。
// 令牌全部是满足格式正则的假字符串；导入后临时目录与 UserDefaults 不得残留明文。
final class EnvImportTests: XCTestCase {
    // 每个测试类用独立 service 名，避免并行执行时互相污染
    private let service = "io.insea.labs-design.alpha.tests.env-import"
    private var store: KeychainCredentialStore!
    private var tempDir: URL!

    private let fakeCanvasToken = "fakeTokenD.canvas-4336_0001"
    private let fakeFusionToken = "fakeTokenD.fusion-4076_0001"
    private let fakePresentationToken = "fakeTokenD.deckchat_00001"

    override func setUp() {
        super.setUp()
        store = KeychainCredentialStore(service: service)
        store.removeAll()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("pc04-env-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        store.removeAll()
        try? FileManager.default.removeItem(at: tempDir)
        store = nil
        tempDir = nil
        super.tearDown()
    }

    private func envText() -> String {
        """
        # 测试用假配置（不是真实凭证）
        ALPHA_4336_CANVAS_WORKFLOW_ID=28188
        ALPHA_4336_CANVAS_TOKEN=\(fakeCanvasToken)
        ALPHA_FUSION_WORKFLOW_ID=28243
        ALPHA_FUSION_TOKEN="\(fakeFusionToken)"
        ALPHA_PRESENTATION_TOKEN=\(fakePresentationToken)
        ALPHA_ILLUSTRATION_WORKFLOW_ID=28049
        ALPHA_ILLUSTRATION_TOKEN=
        UNKNOWN_KEY_OUTSIDE_TEMPLATE=whatever
        """
    }

    func testImportWritesKeychainAndReportsRoles() throws {
        let report = try AlphaEnvImport.import(envText(), into: store)

        XCTAssertEqual(report.imported.sorted(), ["4076/fusion", "4076/presentation", "4336/canvas"])
        // 项目 × 角色正确映射；引号被剥掉；presentation 用固定的 chatflow id 29458
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.workflowId, "28188")
        XCTAssertEqual(store.credential(role: "canvas", project: "4336")?.credential, .token(fakeCanvasToken))
        XCTAssertEqual(store.credential(role: "fusion", project: "4076")?.credential, .token(fakeFusionToken))
        XCTAssertEqual(store.credential(role: "presentation", project: "4076")?.workflowId, "29458")
        // 只有工作流 id、缺令牌的角色未导入，并给出中文原因
        XCTAssertNil(store.credential(role: "illustration", project: "4076"))
        XCTAssertTrue(report.skipped.contains(.init("ALPHA_ILLUSTRATION_TOKEN", "缺少令牌，该角色未导入")))
        XCTAssertTrue(report.skipped.contains(.init("ALPHA_ILLUSTRATION_TOKEN", "值为空，未导入")))
        XCTAssertTrue(report.skipped.contains(.init("UNKNOWN_KEY_OUTSIDE_TEMPLATE", "键不在模板中，已忽略")))
    }

    func testDuplicateKeyThrowsInvalidConfiguration() {
        let text = "ALPHA_CANVAS_TOKEN=\(fakeCanvasToken)\nALPHA_CANVAS_TOKEN=\(fakeCanvasToken)\n"
        XCTAssertThrowsError(try AlphaEnvImport.parseAlphaAccess(text)) { error in
            XCTAssertEqual(error as? AlphaEnvImport.ImportError, .invalidConfiguration)
        }
    }

    func testMalformedTokenAndWorkflowIdThrow() {
        XCTAssertThrowsError(try AlphaEnvImport.parseAlphaAccess("ALPHA_CANVAS_TOKEN=短\n"))
        XCTAssertThrowsError(try AlphaEnvImport.parseAlphaAccess("ALPHA_CANVAS_WORKFLOW_ID=不是数字\n"))
        XCTAssertThrowsError(try AlphaEnvImport.parseAlphaAccess("ALPHA_CANVAS_WORKFLOW_ID=1234567890123\n")) // 13 位，超 12
    }

    func testKeysOutsideTemplateAreIgnoredByParser() throws {
        let config = try AlphaEnvImport.parseAlphaAccess("SEA_WHATEVER=\(fakeCanvasToken)\nALPHA_DECK_WORKFLOW_ID=29769\n")
        XCTAssertEqual(config, ["ALPHA_DECK_WORKFLOW_ID": "29769"])
    }

    func testNoPlaintextResidueAfterImport() throws {
        // 模拟「导入授权配置」流程：env 读入内存 → 导入 Keychain → 删除临时文件。
        let envFile = tempDir.appendingPathComponent("node-canvas.env")
        try envText().write(to: envFile, atomically: true, encoding: .utf8)
        let text = try String(contentsOf: envFile, encoding: .utf8)
        let report = try AlphaEnvImport.import(text, into: store)
        try FileManager.default.removeItem(at: envFile)

        // 1) 临时目录里不存在任何令牌原文
        let leftovers = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
        for file in leftovers {
            let content = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            XCTAssertFalse(content.contains(fakeCanvasToken), "临时目录残留令牌明文：\(file.lastPathComponent)")
            XCTAssertFalse(content.contains(fakeFusionToken))
        }
        // 2) UserDefaults 没有令牌原文
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() {
            let haystack = "\(key)=\(value)"
            XCTAssertFalse(haystack.contains(fakeCanvasToken), "UserDefaults 残留令牌明文：\(key)")
            XCTAssertFalse(haystack.contains(fakeFusionToken))
        }
        // 3) 导入报告只含角色与键名，不含任何值
        let reportText = "\(report)"
        XCTAssertFalse(reportText.contains(fakeCanvasToken))
        XCTAssertFalse(reportText.contains(fakeFusionToken))
        XCTAssertFalse(reportText.contains(fakePresentationToken))
        // 4) 打码形式只允许前 4 位 + …
        XCTAssertEqual(AlphaSecret.masked(fakeCanvasToken), "fake…")
    }
}
