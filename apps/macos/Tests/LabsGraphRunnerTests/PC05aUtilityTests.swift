import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// PC05a 工具层测试：凭证角色选择（server/projects.js）、JSStringify 与黄金签名/哈希向量。
final class PC05aUtilityTests: XCTestCase {
    private var root: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
    }

    // MARK: - RoleCredentials（server/projects.js role()）

    private func store(_ entries: [(role: String, workflow: String)]) -> InMemoryCredentialStore {
        var table: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        for entry in entries {
            table[InMemoryCredentialStore.key(role: entry.role, project: "4076")] = (entry.workflow, .token("t"))
        }
        return InMemoryCredentialStore(table)
    }

    func testGenerateRefinePreferCanvasUnified() {
        let store = store([("canvas", "wf-canvas"), ("generate", "wf-gen"), ("refine", "wf-ref")])
        let generate = RoleCredentials.resolve(role: "generate", project: "4076", store: store)
        XCTAssertEqual(generate?.workflowId, "wf-canvas")
        XCTAssertTrue(generate?.unified == true, "配了 canvas 统一工作流时 generate/refine 都改走它")
        let refine = RoleCredentials.resolve(role: "refine", project: "4076", store: store)
        XCTAssertEqual(refine?.workflowId, "wf-canvas")
        XCTAssertTrue(refine?.unified == true)
    }

    func testGenerateRefineFallBackToOwnEntries() {
        let store = store([("generate", "wf-gen"), ("refine", "wf-ref"), ("creative", "wf-cre")])
        XCTAssertEqual(RoleCredentials.resolve(role: "generate", project: "4076", store: store)?.workflowId, "wf-gen")
        XCTAssertEqual(RoleCredentials.resolve(role: "refine", project: "4076", store: store)?.unified, false)
        XCTAssertEqual(RoleCredentials.resolve(role: "creative", project: "4076", store: store)?.workflowId, "wf-cre")
        XCTAssertNil(RoleCredentials.resolve(role: "fusion", project: "4076", store: store), "取不到返回 nil，不伪造")
    }

    func testCredentialForWorkflowReverseLookup() {
        let store = store([("generate", "wf-gen"), ("vectorize", "wf-vec"), ("refine", "wf-gen")])
        // vectorize 的角色探测顺序在 generate 之前：同一 workflowId 命中先扫到的角色不重要，重要的是能反查。
        XCTAssertEqual(RoleCredentials.credentialForWorkflow("wf-vec", project: "4076", store: store)?.workflowId, "wf-vec")
        XCTAssertEqual(RoleCredentials.credentialForWorkflow("wf-gen", project: "4076", store: store)?.workflowId, "wf-gen")
        XCTAssertNil(RoleCredentials.credentialForWorkflow("wf-none", project: "4076", store: store))
        XCTAssertEqual(RoleCredentials.workflowRoles.last, "refine", "generate/refine 排在角色探测顺序最后（tokenForWorkflow）")
    }

    // MARK: - JSStringify 与黄金向量

    func testJSNumbers() {
        XCTAssertEqual(JSStringify.number(1), "1")
        XCTAssertEqual(JSStringify.number(1.5), "1.5")
        XCTAssertEqual(JSStringify.number(-0), "0")
        XCTAssertEqual(JSStringify.number(2_500_000_000), "2500000000")
        XCTAssertEqual(JSStringify.number(.nan), "null", "JSON.stringify 对 NaN 输出 null")
        XCTAssertEqual(JSStringify.number(.infinity), "null")
    }

    func testJSQuoting() {
        XCTAssertEqual(JSStringify.quoted("a\"b\\c\nd"), "\"a\\\"b\\\\c\\nd\"")
        XCTAssertEqual(JSStringify.quoted("同行"), "\"同行\"", "非 ASCII 原样输出")
        XCTAssertEqual(JSStringify.quoted("\u{0000}\u{001F}"), "\"\\u0000\\u001f\"")
    }

    func testJSTrimAndSlice() {
        XCTAssertEqual(JSStringify.trim("  需求 ﻿ "), "需求")
        XCTAssertEqual(JSStringify.trim("\u{2028}行\u{3000}"), "行")
        XCTAssertEqual(JSStringify.sliceUTF16("abcdef", 3), "abc")
        XCTAssertEqual(JSStringify.sliceUTF16("🎈x", 1).utf16.count, 1, "按 UTF-16 码元截断")
    }

    func testReferenceKeyAndHashVectors() throws {
        let url = root.appendingPathComponent("tests/fixtures/alpha/image/mock-golden/mock-golden.json")
        struct Vectors: Decodable {
            struct Signature: Decodable {
                let brief: String
                let designMode: String
                let variationKey: String
                let images: [String]
                let sources: [String]
                let references: String
                let signature: String
            }
            struct Hash: Decodable { let text: String; let hash: UInt32 }
            let signatureVectors: [Signature]
            let hashVectors: [Hash]
        }
        let golden = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        XCTAssertFalse(golden.signatureVectors.isEmpty)
        XCTAssertFalse(golden.hashVectors.isEmpty)
        for vector in golden.signatureVectors {
            let text = JSStringify.object([
                ("images", .array(vector.images.map(JSONValue.string))),
                ("sources", .array(vector.sources.map(JSONValue.string))),
            ])
            XCTAssertEqual(JSStringify.referenceKey(text), vector.references,
                           "referenceKey 与 creativeReferences.js 一致：\(vector.brief)")
            let signature = MockRunExecutor.creativeSignatureOrError(
                brief: vector.brief,
                params: ["designMode": .string(vector.designMode), "variationKey": .string(vector.variationKey)],
                images: vector.images.map(JSONValue.string),
                sources: vector.sources.map(JSONValue.string),
                projectId: "4076")
            XCTAssertEqual(signature, vector.signature,
                           "creativeCacheSignature 与 shared/creative.js 一致：\(vector.brief)")
        }
        for vector in golden.hashVectors {
            XCTAssertEqual(JSStringify.hashString(vector.text), vector.hash, "hashString 与 engine.js 一致：\(vector.text)")
        }
    }

    func testCreativeSignatureRejectsInvalidMode() {
        let signature = MockRunExecutor.creativeSignatureOrError(
            brief: "需求", params: ["designMode": "neon"], images: [], sources: [], projectId: "4076")
        XCTAssertNil(signature, "非法 designMode 按源抛错（normalizeDesignMode）")
        XCTAssertThrowsError(try CreativeContract.normalizeDesignMode("neon")) { error in
            XCTAssertEqual((error as? RunnerError)?.message, "创意设计模式无效，请选择 general 或 logo。")
        }
    }

    func testSummarize() {
        XCTAssertEqual(MockRunExecutor.summarize(nil), "∅")
        XCTAssertEqual(MockRunExecutor.summarize(.array([1, 2])), "[2 项]")
        XCTAssertEqual(MockRunExecutor.summarize(.string(String(repeating: "需", count: 61))),
                       String(repeating: "需", count: 60) + "…")
        XCTAssertEqual(MockRunExecutor.summarize(.object(["placeholder": .bool(true), "portType": "image"])),
                       "[image 占位]")
        XCTAssertEqual(MockRunExecutor.summarize(.object(["placeholder": .bool(true)])),
                       "[data 占位]")
        XCTAssertEqual(MockRunExecutor.summarize(.number(3.5)), "3.5")
        XCTAssertEqual(MockRunExecutor.summarize(.bool(true)), "true")
        // 对象按固定键序表（与网页构造序一致），60 个 UTF-16 码元截断。
        let value: JSONValue = .object(["module": "M1", "real": .bool(true), "plan": "方向 A"])
        XCTAssertTrue(MockRunExecutor.summarize(value).hasPrefix("{\"real\":true,\"module\":\"M1\""),
                      "值形状键序与网页构造序一致：\(MockRunExecutor.summarize(value))")
    }
}
