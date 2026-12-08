import Foundation
import LabsGraphCore

/// 平台执行结果的解析形状（server runGenerate / 各服务返回值的搬运结构，执行器与存档共用）。

public struct GenerateExecutionResult: Sendable {
    public struct Candidate: Sendable {
        public var id: String
        public var mime: String
        public var name: String
        public var size: Int?
        public var workflowId: String?
        public var title: String?
        public var provenance: JSONValue?
        public var firstPrompt: String?

        public init(id: String, mime: String, name: String, size: Int? = nil, workflowId: String? = nil,
                    title: String? = nil, provenance: JSONValue? = nil, firstPrompt: String? = nil) {
            self.id = id; self.mime = mime; self.name = name; self.size = size
            self.workflowId = workflowId; self.title = title; self.provenance = provenance; self.firstPrompt = firstPrompt
        }

        /// server runGenerate 的候选 → 对外 JSON（refineCandidates 之后的形状）。
        public var json: JSONValue {
            var object: [String: JSONValue] = [
                "id": .string(id),
                "mime": .string(mime),
                "name": .string(name),
                "size": size.map { JSONValue.number(Double($0)) } ?? .null,
                "workflowId": workflowId.map(JSONValue.string) ?? .null,
            ]
            if let title { object["title"] = .string(title) }
            if let provenance { object["provenance"] = provenance }
            if let firstPrompt { object["firstPrompt"] = .string(firstPrompt) }
            return .object(object)
        }
    }

    public var workflowId: String
    public var titles: [String]
    public var plan: JSONValue
    /// M2 的编辑提示词（runWorkflowM2 的 outputs.prompt）。
    public var prompt: String
    public var candidates: [Candidate]
    public var elapsedMs: Double?
    public var usage: JSONValue?
    public var requestId: String?
    /// 来自回放传输（必须传染到节点输出）。
    public var mock: Bool

    public init(workflowId: String, titles: [String], plan: JSONValue, prompt: String = "", candidates: [Candidate],
                elapsedMs: Double? = nil, usage: JSONValue? = nil, requestId: String? = nil, mock: Bool = false) {
        self.workflowId = workflowId; self.titles = titles; self.plan = plan; self.prompt = prompt
        self.candidates = candidates; self.elapsedMs = elapsedMs; self.usage = usage
        self.requestId = requestId; self.mock = mock
    }
}

/// executeSeparation：候选已经下载为字节（角色名定文件名）。
public struct SeparationExecutionResult: Sendable {
    public struct Candidate: Sendable {
        public var id: String
        public var mime: String
        public var name: String
        public var size: Int?
        public var workflowId: String?
        public var role: String
        public var file: String

        /// meta.candidates 条目。
        public var json: [String: JSONValue] {
            [
                "id": .string(id),
                "mime": .string(mime),
                "name": .string(name),
                "size": size.map { JSONValue.number(Double($0)) } ?? .null,
                "workflowId": workflowId.map(JSONValue.string) ?? .null,
                "role": .string(role),
                "file": .string(file),
            ]
        }
    }

    public var workflowId: String
    public var titles: [String]
    public var prompt: String
    public var candidates: [Candidate]
    public var elapsedMs: Double?
    public var usage: JSONValue?
    public var requestId: String?

    /// meta.json 里来自 result 的顶层字段（{...result}）。
    public var metaBase: [String: JSONValue] {
        [
            "workflowId": .string(workflowId),
            "titles": .array(titles.map(JSONValue.string)),
            "prompt": .string(prompt),
            "elapsedMs": elapsedMs.map(JSONValue.number) ?? .null,
            "usage": usage ?? .null,
            "requestId": requestId.map(JSONValue.string) ?? .null,
        ]
    }
}

public struct FusionExecutionResult: Sendable {
    public var workflowId: String
    public var titles: [String]
    public var prompt: String
    public var candidates: [GenerateExecutionResult.Candidate]
    public var elapsedMs: Double?
    public var usage: JSONValue?
    public var requestId: String?
}

public struct CreativeExecutionResult: Sendable {
    public var prompt: String?
    public var plan: String?
    public var raw: String
    public var reasoning: [JSONValue]
    public var elapsedMs: Double?
    public var usage: JSONValue?
    public var requestId: String?
}

public struct VectorizeExecutionResult: Sendable {
    public var id: String
    public var size: Int?
    public var mime: String
    public var workflowId: String
    public var titles: [String]
    public var elapsedMs: Double?
    public var usage: JSONValue?
    public var requestId: String?
}
